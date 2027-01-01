import Foundation

public enum UploaderState: String {
    case idle, connecting, streaming, paused, error
}

final class RelayUploader {

    private let store: FrameStore
    private let device: AnfDevice
    private let rootId: String
    private let queue = DispatchQueue(label: "com.anandfactory.anfsdk.relayuploader")

    private(set) var state: UploaderState = .idle {
        didSet { onStateChange?(state) }
    }
    var onStateChange: ((UploaderState) -> Void)?

    private var wsTask: URLSessionWebSocketTask?
    private var running = false
    private var relaySeq: Int64 = 0
    private var backoffSec: TimeInterval = 1.0
    private var _framesUploaded: Int64 = 0
    var framesUploaded: Int64 { _framesUploaded }

    private let semaphore = DispatchSemaphore(value: 0)

    init(store: FrameStore, device: AnfDevice, rootId: String) {
        self.store = store
        self.device = device
        self.rootId = rootId
    }

    func start() {
        guard !running else { return }
        running = true
        queue.async { [weak self] in self?.uploadLoop() }
    }

    func stop() {
        running = false
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        semaphore.signal()
        state = .idle
    }

    func notifyNewFrames() {
        semaphore.signal()
    }

    // MARK: - Upload loop

    private func uploadLoop() {
        while running {
            connectAndStream()
            if !running { break }
            state = .paused
            Thread.sleep(forTimeInterval: backoffSec)
            backoffSec = min(backoffSec * 2, 60)
        }
    }

    private func connectAndStream() {
        state = .connecting

        let group = DispatchGroup()
        group.enter()

        var wsURL: String?
        var sessionToken: String?
        var sessionError: String?

        NSLog("[Relay] Connecting to platform for rootId=%@", rootId)

        device.mediaStreamSession(rootID: rootId) { result in
            switch result {
            case .success(let (url, token)):
                wsURL = url
                sessionToken = token
            case .failure(let err):
                sessionError = err.localizedDescription
            }
            group.leave()
        }

        group.wait()

        guard running, let url = wsURL, let token = sessionToken,
              let endpoint = URL(string: "\(url)?token=\(token)") else {
            NSLog("[Relay] Session failed: %@", sessionError ?? "unknown")
            state = .error
            return
        }
        NSLog("[Relay] WebSocket connecting: %@", url)

        let session = URLSession(configuration: .default)
        let task = session.webSocketTask(with: endpoint)
        wsTask = task
        task.resume()

        let helloSem = DispatchSemaphore(value: 0)
        var serverWatermark: Int64 = 0
        var connected = false

        let hello = AnfFrameCodec.buildHello(rootId: rootId)
        task.send(.string(hello)) { _ in }

        listenForMessages(task: task) { [weak self] msg in
            guard let self = self else { return }
            if case .string(let text) = msg {
                if text.contains("\"type\":\"resume\"") {
                    if let r = text.range(of: "\"watermark\"\\s*:\\s*(\\d+)", options: .regularExpression) {
                        let numStr = text[r].components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? "0"
                        serverWatermark = Int64(numStr) ?? 0
                    }
                    self.relaySeq = serverWatermark + 1
                    NSLog("[Relay] Connected! Server watermark=%lld, starting from seq=%lld", serverWatermark, self.relaySeq)
                    self.backoffSec = 1.0
                    connected = true
                    helloSem.signal()
                } else if text.contains("\"type\":\"durable_ack\"") {
                    self.handleDurableAck(text)
                }
            }
        }

        let timeout = helloSem.wait(timeout: .now() + 15)
        if timeout == .timedOut || !connected {
            task.cancel(with: .goingAway, reason: nil)
            return
        }

        state = .streaming

        while running && connected {
            let frames = store.pendingFrames(limit: 50)
            if frames.isEmpty {
                _ = semaphore.wait(timeout: .now() + 2)
                if !running { break }
                continue
            }

            var sentSeqs: [Int64] = []
            for f in frames {
                guard running, connected else { break }

                let now = Int64(Date().timeIntervalSince1970 * 1000)
                let isBackfill = (now - f.rootAt) > 30000
                let flags = isBackfill ? (f.flags | AnfFrameCodec.flagBackfill) : f.flags

                let seq = UInt64(bitPattern: relaySeq)
                relaySeq += 1

                let encoded = AnfFrameCodec.encode(
                    chunkSeq: seq, rootAt: f.rootAt, relayAt: now,
                    mediaType: f.mediaType, codec: f.codec,
                    sampleRate: UInt16(clamping: f.sampleRate),
                    channels: f.channels,
                    durationMs: UInt16(clamping: f.durationMs),
                    liveOrdinal: UInt32(clamping: f.liveOrdinal),
                    flags: flags, payload: f.payload
                )

                let sendSem = DispatchSemaphore(value: 0)
                var sendFailed = false
                task.send(.data(encoded)) { error in
                    if error != nil { sendFailed = true }
                    sendSem.signal()
                }
                sendSem.wait()

                if sendFailed { connected = false; break }

                sentSeqs.append(f.seq)
                _framesUploaded += 1
                if _framesUploaded % 50 == 0 {
                    NSLog("[Relay] Uploaded %lld frames total, batch=%d", _framesUploaded, sentSeqs.count)
                }
            }

            if !sentSeqs.isEmpty {
                store.markSent(seqs: sentSeqs)
            }
        }

        task.cancel(with: .goingAway, reason: nil)
    }

    // MARK: - WS receive

    private func listenForMessages(task: URLSessionWebSocketTask, handler: @escaping (URLSessionWebSocketTask.Message) -> Void) {
        task.receive { [weak self] result in
            guard let self = self, self.running else { return }
            if case .success(let msg) = result {
                handler(msg)
                self.listenForMessages(task: task, handler: handler)
            }
        }
    }

    private func handleDurableAck(_ text: String) {
        guard let range = text.range(of: "\"safe\"\\s*:\\s*\\[([\\d,\\s]+)\\]", options: .regularExpression) else { return }
        let inner = text[range]
        guard let start = inner.firstIndex(of: "["), let end = inner.firstIndex(of: "]") else { return }
        let seqs = inner[inner.index(after: start)..<end]
            .split(separator: ",")
            .compactMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
        if !seqs.isEmpty { store.markAcked(seqs: seqs) }
    }
}
