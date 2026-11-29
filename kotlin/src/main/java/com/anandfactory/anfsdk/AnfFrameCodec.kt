package com.anandfactory.anfsdk

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32

data class DecodedFrame(
    val chunkSeq: Long,
    val rootAt: Long,
    val relayAt: Long,
    val mediaType: Byte,
    val codec: Byte,
    val sampleRate: Int,
    val channels: Byte,
    val durationMs: Int,
    val liveOrdinal: Long,
    val flags: Byte,
    val geoLat: Float,
    val geoLng: Float,
    val payload: ByteArray
) {
    val isAudio get() = mediaType == AnfProtocol.MEDIA_AUDIO
    val isVideo get() = mediaType == AnfProtocol.MEDIA_VIDEO
    val hasGeo get() = (flags.toInt() and AnfProtocol.FLAG_HAS_GEO.toInt()) != 0
    val isBackfill get() = (flags.toInt() and AnfProtocol.FLAG_BACKFILL.toInt()) != 0
}

object AnfFrameCodec {

    fun decode(data: ByteArray): DecodedFrame? {
        if (data.size < AnfProtocol.HEADER_MIN) return null

        val buf = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)

        val version = buf.get()
        if (version != AnfProtocol.FRAME_VERSION) return null

        val expectedCrc = buf.getInt().toLong() and 0xFFFFFFFFL
        val crc = CRC32()
        crc.update(data, 5, data.size - 5)
        if (crc.value != expectedCrc) return null

        val chunkSeq = buf.getLong()
        val rootAt = buf.getLong()
        val relayAt = buf.getLong()
        val mediaType = buf.get()
        val codec = buf.get()
        val sampleRate = buf.getShort().toInt() and 0xFFFF
        val channels = buf.get()
        val durationMs = buf.getShort().toInt() and 0xFFFF
        val liveOrdinal = buf.getInt().toLong() and 0xFFFFFFFFL
        val flags = buf.get()

        var headerSize = AnfProtocol.HEADER_MIN
        var geoLat = 0f
        var geoLng = 0f
        if ((flags.toInt() and AnfProtocol.FLAG_HAS_GEO.toInt()) != 0) {
            if (data.size < AnfProtocol.HEADER_GEO) return null
            geoLat = buf.getFloat()
            geoLng = buf.getFloat()
            headerSize = AnfProtocol.HEADER_GEO
        }

        val payload = data.copyOfRange(headerSize, data.size)

        return DecodedFrame(
            chunkSeq = chunkSeq,
            rootAt = rootAt,
            relayAt = relayAt,
            mediaType = mediaType,
            codec = codec,
            sampleRate = sampleRate,
            channels = channels,
            durationMs = durationMs,
            liveOrdinal = liveOrdinal,
            flags = flags,
            geoLat = geoLat,
            geoLng = geoLng,
            payload = payload
        )
    }

    fun encode(frame: DecodedFrame, relayAt: Long = 0): ByteArray {
        return AnfProtocol.encodeFrame(
            chunkSeq = frame.chunkSeq,
            rootAt = frame.rootAt,
            mediaType = frame.mediaType,
            codec = frame.codec,
            sampleRate = frame.sampleRate,
            channels = frame.channels,
            durationMs = frame.durationMs,
            liveOrdinal = frame.liveOrdinal,
            flags = frame.flags,
            payload = frame.payload
        ).also { bytes ->
            if (relayAt != 0L) {
                ByteBuffer.wrap(bytes, 21, 8).order(ByteOrder.LITTLE_ENDIAN)
                    .putLong(relayAt)
                val crc = CRC32()
                crc.update(bytes, 5, bytes.size - 5)
                ByteBuffer.wrap(bytes, 1, 4).order(ByteOrder.LITTLE_ENDIAN)
                    .putInt(crc.value.toInt())
            }
        }
    }
}
