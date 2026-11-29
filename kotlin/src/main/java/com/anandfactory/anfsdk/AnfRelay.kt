package com.anandfactory.anfsdk

import android.content.Context

enum class RelayState { IDLE, STARTING, SERVER_LISTENING, DEVICE_CONNECTED, UPLOADING, ERROR }

data class RelayStats(
    val state: RelayState = RelayState.IDLE,
    val deviceRootId: String? = null,
    val framesReceived: Long = 0,
    val framesUploaded: Long = 0,
    val framesPending: Int = 0,
    val uploaderState: RelayUploader.UploaderState = RelayUploader.UploaderState.IDLE
)

class AnfRelay(
    private val context: Context,
    private val device: AnfDevice,
    private val port: Int = RelayServer.DEFAULT_PORT
) {
    @Volatile var state = RelayState.IDLE
        private set

    private var store: FrameStore? = null
    private var server: RelayServer? = null
    private var uploader: RelayUploader? = null

    @Volatile var onStateChange: ((RelayStats) -> Unit)? = null

    fun start() {
        if (state != RelayState.IDLE) return

        state = RelayState.STARTING
        emitStats()

        val frameStore = FrameStore(context)
        store = frameStore

        val relayServer = RelayServer(
            store = frameStore,
            port = port,
            onDeviceConnected = { rootId ->
                state = RelayState.DEVICE_CONNECTED
                startUploader(rootId)
                emitStats()
            },
            onDeviceDisconnected = {
                state = RelayState.SERVER_LISTENING
                emitStats()
            },
            onFrameReceived = {
                uploader?.notifyNewFrames()
                emitStats()
            }
        )
        server = relayServer

        try {
            relayServer.start()
            state = RelayState.SERVER_LISTENING
            emitStats()
        } catch (e: Exception) {
            state = RelayState.ERROR
            emitStats()
        }
    }

    fun stop() {
        uploader?.stop()
        uploader = null
        server?.stopServer()
        server = null
        store?.close()
        store = null
        state = RelayState.IDLE
        emitStats()
    }

    fun stats(): RelayStats {
        return RelayStats(
            state = state,
            deviceRootId = server?.deviceRootId,
            framesReceived = server?.totalFramesReceived ?: 0,
            framesUploaded = uploader?.framesUploaded?.get() ?: 0,
            framesPending = store?.pendingCount() ?: 0,
            uploaderState = uploader?.state ?: RelayUploader.UploaderState.IDLE
        )
    }

    private fun startUploader(rootId: String) {
        uploader?.stop()
        val frameStore = store ?: return
        val ul = RelayUploader(
            store = frameStore,
            device = device,
            rootId = rootId,
            onStateChange = { state ->
                if (state == RelayUploader.UploaderState.STREAMING) {
                    this.state = RelayState.UPLOADING
                }
                emitStats()
            }
        )
        uploader = ul
        ul.start()
    }

    private fun emitStats() {
        onStateChange?.invoke(stats())
    }
}
