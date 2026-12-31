import Foundation

public final class BleRelay {

    private let device: AnfDevice
    public private(set) var state: RelayState = .idle
    public var onStateChange: ((RelayStats) -> Void)?

    private var store: FrameStore?
    private var uploader: RelayUploader?
    private var rootId: String?
    private var seq: Int64 = 0
    private var _framesReceived: Int64 = 0
    private let lock = NSLock()

    public init(device: AnfDevice) {
        self.device = device
    }

    public func start(serial: String) {
        guard state == .idle else { return }

        let rid = serial.isEmpty ? "BLE-\(UUID().uuidString.prefix(8))" : serial
        rootId = rid

        state = .starting
        emitStats()

        let frameStore = FrameStore()
        store = frameStore

        frameStore.purgeStale()
        frameStore.purgeAcked()
        seq = frameStore.highWatermark(rootId: rid) + 1

        state = .deviceConnected
        emitStats()

        let ul = RelayUploader(store: frameStore, device: device, rootId: rid)
        ul.onStateChange = { [weak self] uploaderState in
            guard let self = self else { return }
            if uploaderState == .streaming { self.state = .uploading }
            self.emitStats()
        }
        uploader = ul
        ul.start()
    }

    public func stop() {
        uploader?.stop()
        uploader = nil
        store?.close()
        store = nil
        rootId = nil
        state = .idle
        emitStats()
    }

    public func feedAudio(opusPayload: Data) {
        guard let s = store, let rid = rootId else { return }
        lock.lock()
        let seqVal = seq
        seq += 1
        lock.unlock()
        s.insertFrame(
            rootId: rid, deviceSeq: seqVal,
            mediaType: 0, codec: 0,
            sampleRate: 16000, channels: 1,
            durationMs: 60,
            rootAt: Int64(Date().timeIntervalSince1970 * 1000),
            liveOrdinal: 0, flags: 0,
            geoLat: 0, geoLng: 0,
            payload: opusPayload
        )
        lock.lock()
        _framesReceived += 1
        let count = _framesReceived
        lock.unlock()
        if count % 50 == 0 {
            NSLog("[BleRelay] Audio frame #%lld, payload=%d bytes, seq=%lld", count, opusPayload.count, seqVal)
        }
        uploader?.notifyNewFrames()
    }

    public func feedVideo(jpegPayload: Data) {
        guard let s = store, let rid = rootId else { return }
        lock.lock()
        let seqVal = seq
        seq += 1
        lock.unlock()
        s.insertFrame(
            rootId: rid, deviceSeq: seqVal,
            mediaType: 1, codec: 18,
            sampleRate: 0, channels: 0,
            durationMs: 0,
            rootAt: Int64(Date().timeIntervalSince1970 * 1000),
            liveOrdinal: 0, flags: 0,
            geoLat: 0, geoLng: 0,
            payload: jpegPayload
        )
        lock.lock()
        _framesReceived += 1
        lock.unlock()
        uploader?.notifyNewFrames()
    }

    public func stats() -> RelayStats {
        RelayStats(
            state: state,
            deviceRootId: rootId,
            framesReceived: _framesReceived,
            framesUploaded: uploader?.framesUploaded ?? 0,
            framesPending: store?.pendingCount() ?? 0,
            uploaderState: uploader?.state ?? .idle
        )
    }

    private func emitStats() {
        onStateChange?(stats())
    }
}
