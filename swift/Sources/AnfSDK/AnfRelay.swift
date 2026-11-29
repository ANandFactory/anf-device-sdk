import Foundation

enum RelayState: String {
    case idle, starting, serverListening, deviceConnected, uploading, error
}

struct RelayStats {
    let state: RelayState
    let deviceRootId: String?
    let framesReceived: Int64
    let framesUploaded: Int64
    let framesPending: Int
    let uploaderState: UploaderState

    init(
        state: RelayState = .idle, deviceRootId: String? = nil,
        framesReceived: Int64 = 0, framesUploaded: Int64 = 0,
        framesPending: Int = 0, uploaderState: UploaderState = .idle
    ) {
        self.state = state
        self.deviceRootId = deviceRootId
        self.framesReceived = framesReceived
        self.framesUploaded = framesUploaded
        self.framesPending = framesPending
        self.uploaderState = uploaderState
    }
}

final class AnfRelay {

    private let device: AnfDevice
    private let port: UInt16

    private(set) var state: RelayState = .idle
    var onStateChange: ((RelayStats) -> Void)?

    private var store: FrameStore?
    private var server: RelayServer?
    private var uploader: RelayUploader?

    init(device: AnfDevice, port: UInt16 = RelayServer.defaultPort) {
        self.device = device
        self.port = port
    }

    func start() {
        guard state == .idle else { return }

        state = .starting
        emitStats()

        let frameStore = FrameStore()
        store = frameStore

        let relayServer = RelayServer(store: frameStore, port: port)

        relayServer.onDeviceConnected = { [weak self] rootId in
            guard let self = self else { return }
            self.state = .deviceConnected
            self.startUploader(rootId: rootId)
            self.emitStats()
        }

        relayServer.onDeviceDisconnected = { [weak self] in
            guard let self = self else { return }
            self.state = .serverListening
            self.emitStats()
        }

        relayServer.onFrameReceived = { [weak self] in
            guard let self = self else { return }
            self.uploader?.notifyNewFrames()
            self.emitStats()
        }

        server = relayServer

        do {
            try relayServer.start()
            state = .serverListening
            emitStats()
        } catch {
            state = .error
            emitStats()
        }
    }

    func stop() {
        uploader?.stop()
        uploader = nil
        server?.stop()
        server = nil
        store?.close()
        store = nil
        state = .idle
        emitStats()
    }

    func stats() -> RelayStats {
        RelayStats(
            state: state,
            deviceRootId: server?.deviceRootId,
            framesReceived: server?.totalFramesReceived ?? 0,
            framesUploaded: uploader?.framesUploaded ?? 0,
            framesPending: store?.pendingCount() ?? 0,
            uploaderState: uploader?.state ?? .idle
        )
    }

    private func startUploader(rootId: String) {
        uploader?.stop()
        guard let frameStore = store else { return }

        let ul = RelayUploader(store: frameStore, device: device, rootId: rootId)
        ul.onStateChange = { [weak self] uploaderState in
            guard let self = self else { return }
            if uploaderState == .streaming { self.state = .uploading }
            self.emitStats()
        }
        uploader = ul
        ul.start()
    }

    private func emitStats() {
        onStateChange?(stats())
    }
}
