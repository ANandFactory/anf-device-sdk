import Foundation

public struct AnfDecodedFrame {
    public let chunkSeq: UInt64
    public let rootAt: Int64
    public let relayAt: Int64
    public let mediaType: UInt8
    public let codec: UInt8
    public let sampleRate: UInt16
    public let channels: UInt8
    public let durationMs: UInt16
    public let liveOrdinal: UInt32
    public let flags: UInt8
    public let geoLat: Float
    public let geoLng: Float
    public let payload: Data
}

public enum AnfFrameCodec {
    public static let frameVersion: UInt8 = 2
    public static let headerMin = 41
    public static let headerGeo = 49
    public static let flagBackfill: UInt8 = 0x01
    public static let flagHasGeo: UInt8 = 0x02

    public static func decode(_ data: Data) -> AnfDecodedFrame? {
        guard data.count >= headerMin else { return nil }

        var offset = 0
        let version = data[offset]; offset += 1
        guard version == frameVersion else { return nil }

        let expectedCrc = data.readUInt32LE(at: offset); offset += 4

        var crc: UInt32 = 0
        data.withUnsafeBytes { ptr in
            let base = ptr.baseAddress!.assumingMemoryBound(to: UInt8.self)
            crc = Self.crc32(base + 5, count: data.count - 5)
        }
        guard crc == expectedCrc else { return nil }

        let chunkSeq = data.readUInt64LE(at: offset); offset += 8
        let rootAt = Int64(bitPattern: data.readUInt64LE(at: offset)); offset += 8
        let relayAt = Int64(bitPattern: data.readUInt64LE(at: offset)); offset += 8
        let mediaType = data[offset]; offset += 1
        let codec = data[offset]; offset += 1
        let sampleRate = data.readUInt16LE(at: offset); offset += 2
        let channels = data[offset]; offset += 1
        let durationMs = data.readUInt16LE(at: offset); offset += 2
        let liveOrdinal = data.readUInt32LE(at: offset); offset += 4
        let flags = data[offset]; offset += 1

        var headerSize = headerMin
        var geoLat: Float = 0
        var geoLng: Float = 0
        if (flags & flagHasGeo) != 0 {
            guard data.count >= headerGeo else { return nil }
            geoLat = data.readFloatLE(at: offset); offset += 4
            geoLng = data.readFloatLE(at: offset); offset += 4
            headerSize = headerGeo
        }

        let payload = data.subdata(in: headerSize..<data.count)

        return AnfDecodedFrame(
            chunkSeq: chunkSeq, rootAt: rootAt, relayAt: relayAt,
            mediaType: mediaType, codec: codec, sampleRate: sampleRate,
            channels: channels, durationMs: durationMs,
            liveOrdinal: liveOrdinal, flags: flags,
            geoLat: geoLat, geoLng: geoLng, payload: payload
        )
    }

    public static func encode(
        chunkSeq: UInt64, rootAt: Int64, relayAt: Int64 = 0,
        mediaType: UInt8, codec: UInt8,
        sampleRate: UInt16 = 16000, channels: UInt8 = 1,
        durationMs: UInt16 = 60, liveOrdinal: UInt32 = 0,
        flags: UInt8 = 0, payload: Data
    ) -> Data {
        var buf = Data(count: headerMin + payload.count)

        buf[0] = frameVersion
        // bytes 1-4: CRC placeholder
        buf.writeUInt64LE(chunkSeq, at: 5)
        buf.writeUInt64LE(UInt64(bitPattern: rootAt), at: 13)
        buf.writeUInt64LE(UInt64(bitPattern: relayAt), at: 21)
        buf[29] = mediaType
        buf[30] = codec
        buf.writeUInt16LE(sampleRate, at: 31)
        buf[33] = channels
        buf.writeUInt16LE(durationMs, at: 34)
        buf.writeUInt32LE(liveOrdinal, at: 36)
        buf[40] = flags
        buf.replaceSubrange(headerMin..<headerMin + payload.count, with: payload)

        buf.withUnsafeBytes { ptr in
            let base = ptr.baseAddress!.assumingMemoryBound(to: UInt8.self)
            let c = Self.crc32(base + 5, count: buf.count - 5)
            buf.writeUInt32LE(c, at: 1)
        }

        return buf
    }

    public static func buildHello(
        rootId: String,
        safeSeq: Int64 = 0,
        uid: String = "",
        relayId: String = "",
        lane: Int = 0,
        suppressSoftAck: Bool = true
    ) -> String {
        var parts = [#""root_id":"\#(rootId)""#, #""safe_seq":\#(safeSeq)"#]
        if !uid.isEmpty { parts.append(#""uid":"\#(uid)""#) }
        if !relayId.isEmpty { parts.append(#""relay_id":"\#(relayId)""#) }
        if lane != 0 { parts.append(#""lane":\#(lane)"#) }
        if suppressSoftAck { parts.append(#""suppress_soft_ack":true"#) }
        return "{\(parts.joined(separator: ","))}"
    }

    // MARK: - Video Frame Validation

    public static func validateVideoFrame(mediaType: UInt8, codec: UInt8, data: Data) -> String? {
        guard mediaType == 1 else { return nil } // video only
        switch codec {
        case 16, 17: // H264, H265
            if data.count >= 4, data[0] == 0, data[1] == 0, data[2] == 0, data[3] == 1 { return nil }
            if data.count >= 3, data[0] == 0, data[1] == 0, data[2] == 1 { return nil }
            return "h264/h265 frame must start with NAL start code (00 00 00 01 or 00 00 01)"
        case 18: // MJPEG
            if data.count >= 2, data[0] == 0xFF, data[1] == 0xD8 { return nil }
            return "mjpeg frame must start with JPEG SOI marker (FF D8)"
        default:
            return nil
        }
    }

    // MARK: - CRC32

    private static let crc32Table: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                if c & 1 != 0 {
                    c = 0xEDB88320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            table[i] = c
        }
        return table
    }()

    static func crc32(_ ptr: UnsafePointer<UInt8>, count: Int) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for i in 0..<count {
            let idx = Int((crc ^ UInt32(ptr[i])) & 0xFF)
            crc = crc32Table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

// MARK: - Data extensions for LE read/write

private extension Data {
    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | UInt16(self[offset+1]) << 8
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset]) | UInt32(self[offset+1]) << 8 |
        UInt32(self[offset+2]) << 16 | UInt32(self[offset+3]) << 24
    }

    func readUInt64LE(at offset: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(self[offset+i]) << (i * 8) }
        return v
    }

    func readFloatLE(at offset: Int) -> Float {
        Float(bitPattern: readUInt32LE(at: offset))
    }

    mutating func writeUInt16LE(_ v: UInt16, at offset: Int) {
        self[offset] = UInt8(v & 0xFF)
        self[offset+1] = UInt8(v >> 8)
    }

    mutating func writeUInt32LE(_ v: UInt32, at offset: Int) {
        self[offset] = UInt8(v & 0xFF)
        self[offset+1] = UInt8((v >> 8) & 0xFF)
        self[offset+2] = UInt8((v >> 16) & 0xFF)
        self[offset+3] = UInt8((v >> 24) & 0xFF)
    }

    mutating func writeUInt64LE(_ v: UInt64, at offset: Int) {
        for i in 0..<8 { self[offset+i] = UInt8((v >> (i * 8)) & 0xFF) }
    }
}
