package com.basedhardware.anfsdk

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32

object AnfProtocol {
    const val FRAME_VERSION: Byte = 1
    const val HEADER_SIZE = 41

    const val MEDIA_AUDIO: Byte = 0
    const val MEDIA_VIDEO: Byte = 1

    const val CODEC_OPUS: Byte = 0
    const val CODEC_PCM8: Byte = 1
    const val CODEC_PCM16: Byte = 2
    const val CODEC_MULAW: Byte = 10
    const val CODEC_MJPEG: Byte = 18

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
        payload: ByteArray
    ): ByteArray {
        val buf = ByteBuffer.allocate(HEADER_SIZE + payload.size)
            .order(ByteOrder.BIG_ENDIAN)

        buf.put(FRAME_VERSION)
        buf.putLong(chunkSeq)                 // 1-8
        buf.putLong(rootAt)                   // 9-16
        buf.putLong(0L)                       // relay_at 17-24
        buf.putInt(0)                         // CRC placeholder 25-28
        buf.put(mediaType)                    // 29
        buf.put(codec)                        // 30
        buf.putShort(sampleRate.toShort())    // 31-32
        buf.put(channels)                     // 33
        buf.putShort(durationMs.toShort())    // 34-35
        buf.putInt(liveOrdinal.toInt())       // 36-39
        buf.put(0)                            // flags 40
        buf.put(payload)

        val bytes = buf.array()
        val crc = CRC32()
        crc.update(bytes, 29, bytes.size - 29)
        ByteBuffer.wrap(bytes, 25, 4).order(ByteOrder.BIG_ENDIAN)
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
        return """{"type":"HELLO","root_id":"$rootId","safe_seq":$safeSeq,"free_heap":$freeHeap,"free_psram":$freePsram,"suppress_soft_ack":$suppressSoftAck}"""
    }
}
