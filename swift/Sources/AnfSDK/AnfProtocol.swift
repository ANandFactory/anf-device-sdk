import Foundation
import AnfCore

public enum AnfMediaType: UInt8 {
    case audio = 0
    case video = 1
}

public enum AnfCodec: UInt8 {
    case opus = 0
    case opusFS320 = 1
    case pcm16 = 2
    case pcm8 = 3
    case mulaw16 = 4
    case aac = 5
    case lc3 = 6
    case h264 = 16
    case h265 = 17
    case mjpeg = 18
}

public struct AnfFrameHeader {
    public var chunkSeq: UInt64 = 0
    public var rootAt: Int64 = 0
    public var relayAt: Int64 = 0
    public var mediaType: AnfMediaType = .audio
    public var codec: AnfCodec = .opus
    public var sampleRate: UInt16 = 16000
    public var channels: UInt8 = 1
    public var durationMs: UInt16 = 60
    public var liveOrdinal: UInt32 = 0
    public var flags: UInt8 = 0

    public init() {}
}

public enum AnfFrame {
    public static func encode(header: AnfFrameHeader, payload: Data) -> Data? {
        var hdr = anf_frame_header_t()
        hdr.chunk_seq = header.chunkSeq
        hdr.root_at = header.rootAt
        hdr.relay_at = header.relayAt
        hdr.media_type = header.mediaType.rawValue
        hdr.codec = header.codec.rawValue
        hdr.sample_rate = header.sampleRate
        hdr.channels = header.channels
        hdr.duration_ms = header.durationMs
        hdr.live_ordinal = header.liveOrdinal
        hdr.flags = header.flags

        var buf = [UInt8](repeating: 0, count: 41 + payload.count + 16)
        let n = payload.withUnsafeBytes { payloadPtr -> Int in
            guard let base = payloadPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return anf_frame_encode(&buf, buf.count, &hdr, base, payload.count)
        }
        guard n > 0 else { return nil }
        return Data(buf.prefix(n))
    }

    public static func decode(_ data: Data) -> (header: AnfFrameHeader, payload: Data)? {
        var hdr = anf_frame_header_t()
        var dataPtr: UnsafePointer<UInt8>?
        var dataLen: Int = 0

        let ok = data.withUnsafeBytes { rawPtr -> Bool in
            guard let base = rawPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            return anf_frame_decode(base, data.count, &hdr, &dataPtr, &dataLen)
        }
        guard ok, let ptr = dataPtr else { return nil }

        var header = AnfFrameHeader()
        header.chunkSeq = hdr.chunk_seq
        header.rootAt = hdr.root_at
        header.relayAt = hdr.relay_at
        header.mediaType = AnfMediaType(rawValue: hdr.media_type) ?? .audio
        header.codec = AnfCodec(rawValue: hdr.codec) ?? .opus
        header.sampleRate = hdr.sample_rate
        header.channels = hdr.channels
        header.durationMs = hdr.duration_ms
        header.liveOrdinal = hdr.live_ordinal
        header.flags = hdr.flags

        return (header, Data(bytes: ptr, count: dataLen))
    }
}

public enum AnfSession {
    public static func buildRequest(deviceSerial: String) -> String? {
        var buf = [CChar](repeating: 0, count: 256)
        let n = anf_session_build_request(&buf, buf.count, deviceSerial, nil)
        guard n > 0 else { return nil }
        return String(cString: buf)
    }
}

public enum AnfCRC32 {
    public static func compute(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return anf_crc32(base, data.count)
        }
    }
}
