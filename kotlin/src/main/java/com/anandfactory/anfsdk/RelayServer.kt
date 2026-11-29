package com.anandfactory.anfsdk

import org.java_websocket.WebSocket
import org.java_websocket.handshake.ClientHandshake
import org.java_websocket.server.WebSocketServer
import java.net.InetSocketAddress
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicLong

class RelayServer(
    private val store: FrameStore,
    private val port: Int = DEFAULT_PORT,
    private val onDeviceConnected: ((rootId: String) -> Unit)? = null,
    private val onDeviceDisconnected: (() -> Unit)? = null,
    private val onFrameReceived: (() -> Unit)? = null
) : WebSocketServer(InetSocketAddress(port)) {

    companion object {
        const val DEFAULT_PORT = 10401
        private const val ACK_BATCH_SIZE = 100
        private const val ACK_INTERVAL_MS = 2000L
    }

    @Volatile var deviceRootId: String? = null
        private set
    @Volatile var deviceConnection: WebSocket? = null
        private set

    private val pendingAcks = mutableListOf<Long>()
    private var lastAckTime = 0L
    private val framesReceived = AtomicLong(0)

    val isDeviceConnected get() = deviceConnection?.isOpen == true
    val totalFramesReceived get() = framesReceived.get()

    override fun onOpen(conn: WebSocket, handshake: ClientHandshake) {
        if (deviceConnection != null && deviceConnection?.isOpen == true) {
            conn.close(4001, "another device already connected")
            return
        }
        deviceConnection = conn
    }

    override fun onMessage(conn: WebSocket, message: String) {
        if (conn != deviceConnection) return

        if (message.contains("\"root_id\"")) {
            handleHello(conn, message)
        }
    }

    override fun onMessage(conn: WebSocket, message: ByteBuffer) {
        if (conn != deviceConnection) return

        val data = ByteArray(message.remaining())
        message.get(data)

        val frame = AnfFrameCodec.decode(data) ?: return

        val rootId = deviceRootId ?: return

        store.insertFrame(
            rootId = rootId,
            deviceSeq = frame.chunkSeq,
            mediaType = frame.mediaType,
            codec = frame.codec,
            sampleRate = frame.sampleRate,
            channels = frame.channels,
            durationMs = frame.durationMs,
            rootAt = frame.rootAt,
            liveOrdinal = frame.liveOrdinal,
            flags = frame.flags,
            geoLat = frame.geoLat,
            geoLng = frame.geoLng,
            payload = frame.payload
        )

        framesReceived.incrementAndGet()

        synchronized(pendingAcks) {
            pendingAcks.add(frame.chunkSeq)
            val now = System.currentTimeMillis()
            if (pendingAcks.size >= ACK_BATCH_SIZE || now - lastAckTime >= ACK_INTERVAL_MS) {
                sendDurableAck(conn, pendingAcks.toList())
                pendingAcks.clear()
                lastAckTime = now
            }
        }

        onFrameReceived?.invoke()
    }

    override fun onClose(conn: WebSocket, code: Int, reason: String, remote: Boolean) {
        if (conn == deviceConnection) {
            flushPendingAcks()
            deviceConnection = null
            val rootId = deviceRootId
            deviceRootId = null
            onDeviceDisconnected?.invoke()
        }
    }

    override fun onError(conn: WebSocket?, ex: Exception) {
        // Connection errors handled by onClose
    }

    override fun onStart() {}

    fun stopServer() {
        flushPendingAcks()
        try { stop(1000) } catch (_: Exception) {}
    }

    private fun handleHello(conn: WebSocket, json: String) {
        val rootId = extractJsonString(json, "root_id") ?: return
        val safeSeq = extractJsonLong(json, "safe_seq")

        deviceRootId = rootId

        val watermark = store.highWatermark(rootId)

        val resume = """{"type":"resume","watermark":$watermark,"holding_key":"relay","data_token":""}"""
        conn.send(resume)

        onDeviceConnected?.invoke(rootId)
    }

    private fun sendDurableAck(conn: WebSocket, seqs: List<Long>) {
        if (seqs.isEmpty() || !conn.isOpen) return
        val seqStr = seqs.joinToString(",")
        conn.send("""{"type":"durable_ack","safe":[$seqStr]}""")
    }

    private fun flushPendingAcks() {
        val conn = deviceConnection ?: return
        synchronized(pendingAcks) {
            if (pendingAcks.isNotEmpty()) {
                sendDurableAck(conn, pendingAcks.toList())
                pendingAcks.clear()
            }
        }
    }

    private fun extractJsonString(json: String, key: String): String? {
        val pattern = "\"$key\"\\s*:\\s*\"([^\"]*)\""
        return Regex(pattern).find(json)?.groupValues?.get(1)
    }

    private fun extractJsonLong(json: String, key: String): Long {
        val pattern = "\"$key\"\\s*:\\s*(\\d+)"
        return Regex(pattern).find(json)?.groupValues?.get(1)?.toLongOrNull() ?: 0
    }
}
