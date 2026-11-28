package com.anandfactory.anfsdk

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32

object AnfProtocol {
    const val FRAME_VERSION: Byte = 2
    const val HEADER_MIN = 41
    const val HEADER_GEO = 49

    const val MEDIA_AUDIO: Byte = 0
    const val MEDIA_VIDEO: Byte = 1

    const val CODEC_OPUS: Byte = 0
    const val CODEC_OPUS_FS320: Byte = 1
    const val CODEC_PCM16: Byte = 2
    const val CODEC_PCM8: Byte = 3
    const val CODEC_MULAW16: Byte = 4
    const val CODEC_AAC: Byte = 5
    const val CODEC_LC3: Byte = 6
    const val CODEC_H264: Byte = 16
    const val CODEC_H265: Byte = 17
    const val CODEC_MJPEG: Byte = 18

    const val FLAG_BACKFILL: Byte = 0x01
    const val FLAG_HAS_GEO: Byte = 0x02

    const val LANE_AUDIO = 0
    const val LANE_VIDEO = 10

    fun crc32(data: ByteArray): Long {
        val crc = CRC32()
        crc.update(data)
        return crc.value
    }

    fun encodeFrame(
        chunkSeq: Long,
        rootAt: Long,
        mediaType: Byte,
        codec: Byte,
        sampleRate: Int = 16000,
        channels: Byte = 1,
        durationMs: Int = 60,
        liveOrdinal: Long = 0,
        flags: Byte = 0,
        payload: ByteArray
    ): ByteArray {
        val buf = ByteBuffer.allocate(HEADER_MIN + payload.size)
            .order(ByteOrder.LITTLE_ENDIAN)

        buf.put(FRAME_VERSION)                // 0
        buf.putInt(0)                         // 1-4: CRC placeholder
        buf.putLong(chunkSeq)                 // 5-12
        buf.putLong(rootAt)                   // 13-20
        buf.putLong(0L)                       // 21-28: relay_at
        buf.put(mediaType)                    // 29
        buf.put(codec)                        // 30
        buf.putShort(sampleRate.toShort())    // 31-32
        buf.put(channels)                     // 33
        buf.putShort(durationMs.toShort())    // 34-35
        buf.putInt(liveOrdinal.toInt())       // 36-39
        buf.put(flags)                        // 40
        buf.put(payload)

        val bytes = buf.array()
        val crc = CRC32()
        crc.update(bytes, 5, bytes.size - 5)
        ByteBuffer.wrap(bytes, 1, 4).order(ByteOrder.LITTLE_ENDIAN)
            .putInt(crc.value.toInt())

        return bytes
    }

    fun buildSessionRequest(deviceSerial: String): String {
        return """{"service":"media","device_serial":"$deviceSerial"}"""
    }

    fun buildHello(
        rootId: String,
        safeSeq: Long = 0,
        freeHeap: Long = 0,
        freePsram: Long = 0,
        suppressSoftAck: Boolean = true
    ): String {
        return """{"root_id":"$rootId","safe_seq":$safeSeq,"free_heap":$freeHeap,"free_psram":$freePsram,"suppress_soft_ack":$suppressSoftAck}"""
    }
}
