import Foundation

public enum UploaderState: String, Sendable {
    case idle, connecting, streaming, paused, error
}

public final class RelayUploader {

    private let store: FrameStore
    private let device: AnfDevice
    private let rootId: String
    private let queue = DispatchQueue(label: "com.anandfactory.anfsdk.relayuploader")

    public private(set) var state: UploaderState = .idle {
        didSet { onStateChange?(state) }
    }
    public var onStateChange: ((UploaderState) -> Void)?

    private var wsTask: URLSessionWebSocketTask?
    private var running = false
    private var relaySeq: Int64 = 0
    private var backoffSec: TimeInterval = 1.0
    private var _framesUploaded: Int64 = 0
    public var framesUploaded: Int64 { _framesUploaded }

    private let semaphore = DispatchSemaphore(value: 0)

    public init(store: FrameStore, device: AnfDevice, rootId: String) {
        self.store = store
        self.device = device
        self.rootId = rootId
    }

    public func start() {
        guard !running else { return }
        running = true
        queue.async { [weak self] in self?.uploadLoop() }
    }

    public func stop() {
        running = false
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        semaphore.signal()
        state = .idle
    }

    public func notifyNewFrames() {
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
        var sessionError: Error?

        device.mediaStreamSession { result in
            switch result {
            case .success(let (url, token)):
                wsURL = url
                sessionToken = token
            case .failure(let err):
                sessionError = err
            }
            group.leave()
        }

        group.wait()

        guard running, let url = wsURL, let token = sessionToken, sessionError == nil else {
            state = .error
            return
        }

        guard let wsEndpoint = URL(string: "\(url)?token=\(token)") else {
            state = .error
            return
        }

        let session = URLSession(configuration: .default)
        let task = session.webSocketTask(with: wsEndpoint)
        wsTask = task
        task.resume()

        let helloSem = DispatchSemaphore(value: 0)
        var serverWatermark: Int64 = 0
        var connected = false

        let hello = #"{"root_id":"\#(rootId)","safe_seq":0,"suppress_soft_ack":true}"#
        task.send(.string(hello)) { _ in }

        listenForMessages(task: task) { [weak self] message in
            guard let self = self else { return }
            switch message {
            case .string(let text):
                if text.contains("\"type\":\"resume\"") {
                    if let range = text.range(of: "\"watermark\"\\s*:\\s*(\\d+)", options: .regularExpression) {
                        let numStr = text[range].components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? "0"
                        serverWatermark = Int64(numStr) ?? 0
                    }
                    self.relaySeq = serverWatermark + 1
                    self.backoffSec = 1.0
                    connected = true
                    helloSem.signal()
                } else if text.contains("\"type\":\"durable_ack\"") {
                    self.handleDurableAck(text)
                }
            default:
                break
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
                let flags = isBackfill ? (f.flags | 0x01) : f.flags

                var header = AnfFrameHeader()
                header.chunkSeq = UInt64(bitPattern: relaySeq)
                relaySeq += 1
                header.rootAt = f.rootAt
                header.relayAt = now
                header.mediaType = AnfMediaType(rawValue: f.mediaType) ?? .audio
                header.codec = AnfCodec(rawValue: f.codec) ?? .opus
                header.sampleRate = UInt16(clamping: f.sampleRate)
                header.channels = f.channels
                header.durationMs = UInt16(clamping: f.durationMs)
                header.liveOrdinal = UInt32(clamping: f.liveOrdinal)
                header.flags = flags

                guard let encoded = AnfFrame.encode(header: header, payload: f.payload) else { continue }

                let sendSem = DispatchSemaphore(value: 0)
                var sendFailed = false
                task.send(.data(encoded)) { error in
                    if error != nil { sendFailed = true }
                    sendSem.signal()
                }
                sendSem.wait()

                if sendFailed {
                    connected = false
                    break
                }

                sentSeqs.append(f.seq)
                _framesUploaded += 1
            }

            if !sentSeqs.isEmpty {
                store.markSent(seqs: sentSeqs)
            }
        }

        task.cancel(with: .goingAway, reason: nil)
    }

    // MARK: - WS receive loop

    private func listenForMessages(task: URLSessionWebSocketTask, handler: @escaping (URLSessionWebSocketTask.Message) -> Void) {
        task.receive { [weak self] result in
            guard let self = self, self.running else { return }
            switch result {
            case .success(let msg):
                handler(msg)
                self.listenForMessages(task: task, handler: handler)
            case .failure:
                break
            }
        }
    }

    private func handleDurableAck(_ text: String) {
        guard let range = text.range(of: "\"safe\"\\s*:\\s*\\[([\\d,\\s]+)\\]", options: .regularExpression) else { return }
        let inner = text[range]
        guard let bracketStart = inner.firstIndex(of: "["),
              let bracketEnd = inner.firstIndex(of: "]") else { return }
        let nums = inner[inner.index(after: bracketStart)..<bracketEnd]
        let seqs = nums.split(separator: ",").compactMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
        if !seqs.isEmpty {
            store.markAcked(seqs: seqs)
        }
    }
}
