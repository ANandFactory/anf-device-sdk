package com.anandfactory.anfsdk

import org.java_websocket.client.WebSocketClient
import org.java_websocket.handshake.ServerHandshake
import java.net.URI
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

class RelayUploader(
    private val store: FrameStore,
    private val device: AnfDevice,
    private val rootId: String,
    private val onStateChange: ((UploaderState) -> Unit)? = null
) {
    enum class UploaderState { IDLE, CONNECTING, STREAMING, PAUSED, ERROR }

    @Volatile var state = UploaderState.IDLE
        private set(value) {
            field = value
            onStateChange?.invoke(value)
        }

    private var wsClient: WebSocketClient? = null
    private val running = AtomicBoolean(false)
    private val uploadThread = Thread { uploadLoop() }.apply { isDaemon = true }
    private var relaySeq = AtomicLong(0)
    private var backoffMs = 1000L
    val framesUploaded = AtomicLong(0)

    fun start() {
        if (running.getAndSet(true)) return
        uploadThread.start()
    }

    fun stop() {
        running.set(false)
        wsClient?.close()
        try { uploadThread.join(3000) } catch (_: Exception) {}
        state = UploaderState.IDLE
    }

    fun notifyNewFrames() {
        synchronized(this) { (this as Object).notifyAll() }
    }

    private fun uploadLoop() {
        while (running.get()) {
            try {
                connectAndStream()
            } catch (e: Exception) {
                state = UploaderState.ERROR
            }

            if (!running.get()) break

            state = UploaderState.PAUSED
            try { Thread.sleep(backoffMs) } catch (_: InterruptedException) { break }
            backoffMs = (backoffMs * 2).coerceAtMost(60000)
        }
    }

    private fun connectAndStream() {
        state = UploaderState.CONNECTING

        val (wsUrl, sessionToken) = try {
            device.mediaStreamSession()
        } catch (e: Exception) {
            throw e
        }

        val uri = URI(wsUrl + "?token=$sessionToken")
        android.util.Log.d("RelayUploader", "WS connect: $wsUrl")
        val latch = java.util.concurrent.CountDownLatch(1)
        var serverWatermark = 0L
        var connected = false

        wsClient = object : WebSocketClient(uri) {
            override fun onOpen(handshake: ServerHandshake) {
                val hello = AnfProtocol.buildHello(rootId, safeSeq = 0, suppressSoftAck = true)
                android.util.Log.d("RelayUploader", "WS open for $rootId")
                send(hello)
            }

            override fun onMessage(message: String) {
                if (message.contains("\"type\":\"resume\"")) {
                    val wmMatch = Regex("\"watermark\"\\s*:\\s*(\\d+)").find(message)
                    serverWatermark = wmMatch?.groupValues?.get(1)?.toLongOrNull() ?: 0
                    relaySeq.set(serverWatermark + 1)
                    android.util.Log.d("RelayUploader", "resume watermark=$serverWatermark")
                    connected = true
                    backoffMs = 1000
                    latch.countDown()
                } else if (message.contains("\"type\":\"durable_ack\"")) {
                    android.util.Log.d("RelayUploader", "durable_ack: ${message.take(120)}")
                    val seqsMatch = Regex("\"safe\"\\s*:\\s*\\[([\\d,\\s]+)]").find(message)
                    val seqs = seqsMatch?.groupValues?.get(1)
                        ?.split(",")
                        ?.mapNotNull { it.trim().toLongOrNull() }
                        ?: emptyList()
                    if (seqs.isNotEmpty()) {
                        store.markAcked(seqs)
                    }
                } else {
                    android.util.Log.d("RelayUploader", "WS: ${message.take(100)}")
                }
            }

            override fun onMessage(message: ByteBuffer) {
                android.util.Log.d("RelayUploader", "WS binary: ${message.remaining()} bytes")
            }

            override fun onClose(code: Int, reason: String, remote: Boolean) {
                android.util.Log.d("RelayUploader", "WS closed: code=$code reason=$reason")
                connected = false
                latch.countDown()
            }

            override fun onError(ex: Exception) {
                android.util.Log.e("RelayUploader", "WS error: ${ex.message}", ex)
                connected = false
                latch.countDown()
            }
        }

        wsClient?.connectBlocking(10, java.util.concurrent.TimeUnit.SECONDS)
        latch.await(15, java.util.concurrent.TimeUnit.SECONDS)

        if (!connected) {
            wsClient?.close()
            return
        }

        state = UploaderState.STREAMING

        while (running.get() && connected) {
            val frames = store.pendingFrames(50)
            if (frames.isEmpty()) {
                synchronized(this) {
                    try { (this as Object).wait(2000) } catch (_: InterruptedException) {}
                }
                if (!running.get()) break
                continue
            }
            if (frames.size > 0 && framesUploaded.get() % 200 == 0L)
                android.util.Log.d("RelayUploader", "uploaded ${framesUploaded.get()} frames")

            val sentSeqs = mutableListOf<Long>()
            for (f in frames) {
                if (!connected || !running.get()) break

                val now = System.currentTimeMillis()
                val isBackfill = (now - f.rootAt) > 30000
                val flags = if (isBackfill) {
                    (f.flags.toInt() or AnfProtocol.FLAG_BACKFILL.toInt()).toByte()
                } else f.flags

                val encoded = AnfProtocol.encodeFrame(
                    chunkSeq = relaySeq.getAndIncrement(),
                    rootAt = f.rootAt,
                    mediaType = f.mediaType,
                    codec = f.codec,
                    sampleRate = f.sampleRate,
                    channels = f.channels,
                    durationMs = f.durationMs,
                    liveOrdinal = f.liveOrdinal,
                    flags = flags,
                    payload = f.payload
                ).also { bytes ->
                    ByteBuffer.wrap(bytes, 21, 8).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                        .putLong(now)
                    val crc = java.util.zip.CRC32()
                    crc.update(bytes, 5, bytes.size - 5)
                    ByteBuffer.wrap(bytes, 1, 4).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                        .putInt(crc.value.toInt())
                }

                try {
                    wsClient?.send(encoded)
                    sentSeqs.add(f.seq)
                    framesUploaded.incrementAndGet()
                } catch (e: Exception) {
                    android.util.Log.e("RelayUploader", "send error: ${e.message}")
                    break
                }
            }

            if (sentSeqs.isNotEmpty()) {
                store.markSent(sentSeqs)
            }
        }

        wsClient?.close()
    }
}
