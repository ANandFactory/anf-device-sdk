package com.anandfactory.anfsdk

import android.content.Context
import java.util.UUID
import java.util.concurrent.atomic.AtomicLong

class BleRelay(
    private val context: Context,
    private val device: AnfDevice
) {
    @Volatile var state = RelayState.IDLE
        private set

    private var store: FrameStore? = null
    private var uploader: RelayUploader? = null
    private var rootId: String? = null
    private val seq = AtomicLong(0)
    private val _framesReceived = AtomicLong(0)

    @Volatile var onStateChange: ((RelayStats) -> Unit)? = null

    fun start(serial: String) {
        if (state != RelayState.IDLE) return

        val rid = serial.ifEmpty { "BLE-${UUID.randomUUID().toString().take(8)}" }
        rootId = rid

        state = RelayState.STARTING
        emitStats()

        val frameStore = FrameStore(context)
        store = frameStore

        frameStore.purgeStale()
        frameStore.purgeAcked()
        seq.set(frameStore.highWatermark(rid) + 1)

        state = RelayState.DEVICE_CONNECTED
        emitStats()

        val ul = RelayUploader(
            store = frameStore,
            device = device,
            rootId = rid,
            onStateChange = { s ->
                if (s == RelayUploader.UploaderState.STREAMING) {
                    state = RelayState.UPLOADING
                }
                emitStats()
            }
        )
        uploader = ul
        ul.start()
    }

    fun stop() {
        uploader?.stop()
        uploader = null
        store?.close()
        store = null
        rootId = null
        state = RelayState.IDLE
        emitStats()
    }

    fun feedAudio(opusPayload: ByteArray) {
        val s = store ?: return
        val rid = rootId ?: return
        val seqVal = seq.get()
        s.insertFrame(
            rootId = rid,
            deviceSeq = seq.getAndIncrement(),
            mediaType = AnfProtocol.MEDIA_AUDIO,
            codec = AnfProtocol.CODEC_OPUS,
            sampleRate = 16000,
            channels = 1,
            durationMs = 60,
            rootAt = System.currentTimeMillis(),
            liveOrdinal = 0,
            flags = 0,
            geoLat = 0f,
            geoLng = 0f,
            payload = opusPayload
        )
        _framesReceived.incrementAndGet()
        uploader?.notifyNewFrames()
    }

    fun feedVideo(jpegPayload: ByteArray) {
        val s = store ?: return
        val rid = rootId ?: return
        s.insertFrame(
            rootId = rid,
            deviceSeq = seq.getAndIncrement(),
            mediaType = AnfProtocol.MEDIA_VIDEO,
            codec = AnfProtocol.CODEC_MJPEG,
            sampleRate = 0,
            channels = 0,
            durationMs = 0,
            rootAt = System.currentTimeMillis(),
            liveOrdinal = 0,
            flags = 0,
            geoLat = 0f,
            geoLng = 0f,
            payload = jpegPayload
        )
        _framesReceived.incrementAndGet()
        uploader?.notifyNewFrames()
    }

    fun stats(): RelayStats {
        return RelayStats(
            state = state,
            deviceRootId = rootId,
            framesReceived = _framesReceived.get(),
            framesUploaded = uploader?.framesUploaded?.get() ?: 0,
            framesPending = store?.pendingCount() ?: 0,
            uploaderState = uploader?.state ?: RelayUploader.UploaderState.IDLE
        )
    }

    private fun emitStats() {
        onStateChange?.invoke(stats())
    }
}
