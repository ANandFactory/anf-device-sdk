import Foundation
import Network

public final class RelayServer {

    public static let defaultPort: UInt16 = 10401

    private let store: FrameStore
    private let port: UInt16
    private let queue = DispatchQueue(label: "com.anandfactory.anfsdk.relayserver")
    private var listener: NWListener?
    private var deviceConn: NWConnection?

    public private(set) var deviceRootId: String?
    public var isDeviceConnected: Bool { deviceConn?.state == .ready }

    private var pendingAcks: [Int64] = []
    private var lastAckTime: TimeInterval = 0
    private var _framesReceived: Int64 = 0
    public var totalFramesReceived: Int64 { _framesReceived }

    public var onDeviceConnected: ((String) -> Void)?
    public var onDeviceDisconnected: (() -> Void)?
    public var onFrameReceived: (() -> Void)?

    public init(store: FrameStore, port: UInt16 = defaultPort) {
        self.store = store
        self.port = port
    }

    public func start() throws {
        let params = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)

        let nwPort = NWEndpoint.Port(rawValue: port)!
        let l = try NWListener(using: params, on: nwPort)

        l.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.listener = nil }
        }

        l.newConnectionHandler = { [weak self] conn in
            self?.handleNewConnection(conn)
        }

        l.start(queue: queue)
        listener = l
    }

    public func stop() {
        flushPendingAcks()
        deviceConn?.cancel()
        deviceConn = nil
        listener?.cancel()
        listener = nil
        deviceRootId = nil
    }

    // MARK: - Connection

    private func handleNewConnection(_ conn: NWConnection) {
        if let existing = deviceConn, existing.state == .ready {
            conn.cancel()
            return
        }

        deviceConn = conn
        conn.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.handleDisconnect() }
            if case .cancelled = state { self?.handleDisconnect() }
        }
        conn.start(queue: queue)
        receiveMessage(conn)
    }

    private func handleDisconnect() {
        flushPendingAcks()
        deviceConn = nil
        deviceRootId = nil
        onDeviceDisconnected?()
    }

    private func receiveMessage(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] content, context, _, error in
            guard let self = self, error == nil, let content = content else { return }

            let isText = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                .flatMap { $0 as? NWProtocolWebSocket.Metadata }
                .map { $0.opcode == .text } ?? false

            if isText {
                self.handleTextMessage(conn, data: content)
            } else {
                self.handleBinaryMessage(conn, data: content)
            }

            self.receiveMessage(conn)
        }
    }

    private func handleTextMessage(_ conn: NWConnection, data: Data) {
        guard conn === deviceConn,
              let json = String(data: data, encoding: .utf8),
              json.contains("\"root_id\"") else { return }
        handleHello(conn, json: json)
    }

    private func handleBinaryMessage(_ conn: NWConnection, data: Data) {
        guard conn === deviceConn, let frame = AnfFrameCodec.decode(data) else { return }
        guard let rootId = deviceRootId else { return }

        store.insertFrame(
            rootId: rootId,
            deviceSeq: Int64(bitPattern: frame.chunkSeq),
            mediaType: frame.mediaType,
            codec: frame.codec,
            sampleRate: Int32(frame.sampleRate),
            channels: frame.channels,
            durationMs: Int32(frame.durationMs),
            rootAt: frame.rootAt,
            liveOrdinal: Int64(frame.liveOrdinal),
            flags: frame.flags,
            geoLat: frame.geoLat,
            geoLng: frame.geoLng,
            payload: frame.payload
        )

        _framesReceived += 1

        pendingAcks.append(Int64(bitPattern: frame.chunkSeq))
        let now = Date().timeIntervalSince1970
        if pendingAcks.count >= 100 || now - lastAckTime >= 2.0 {
            sendDurableAck(conn, seqs: pendingAcks)
            pendingAcks.removeAll()
            lastAckTime = now
        }

        onFrameReceived?()
    }

    // MARK: - Protocol

    private func handleHello(_ conn: NWConnection, json: String) {
        guard let rootId = extractJsonString(json, key: "root_id") else { return }
        deviceRootId = rootId

        let watermark = store.highWatermark(rootId: rootId)
        let resume = #"{"type":"resume","watermark":\#(watermark),"holding_key":"relay","data_token":""}"#
        sendText(conn, text: resume)
        onDeviceConnected?(rootId)
    }

    private func sendDurableAck(_ conn: NWConnection, seqs: [Int64]) {
        guard !seqs.isEmpty, conn.state == .ready else { return }
        let seqStr = seqs.map { String($0) }.joined(separator: ",")
        sendText(conn, text: #"{"type":"durable_ack","safe":[\#(seqStr)]}"#)
    }

    private func sendText(_ conn: NWConnection, text: String) {
        guard let data = text.data(using: .utf8) else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "text", metadata: [meta])
        conn.send(content: data, contentContext: ctx, completion: .idempotent)
    }

    private func flushPendingAcks() {
        guard let conn = deviceConn, !pendingAcks.isEmpty else { return }
        sendDurableAck(conn, seqs: pendingAcks)
        pendingAcks.removeAll()
    }

    private func extractJsonString(_ json: String, key: String) -> String? {
        guard let range = json.range(of: "\"\(key)\"\\s*:\\s*\"([^\"]*)\"", options: .regularExpression) else { return nil }
        let match = json[range]
        guard let valStart = match.range(of: ":\"")?.upperBound,
              let valEnd = match[valStart...].range(of: "\"")?.lowerBound else { return nil }
        return String(match[valStart..<valEnd])
    }
}
