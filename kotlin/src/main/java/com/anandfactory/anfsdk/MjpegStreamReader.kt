package com.anandfactory.anfsdk

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.wifi.WifiManager
import android.os.PowerManager
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.io.BufferedInputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI

class MjpegStreamReader(context: Context) {
    private var job: Job? = null
    private var currentUrl: String? = null
    private val wifiLock: WifiManager.WifiLock =
        (context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "AnfDeviceSDK:mjpeg")
    private val wakeLock: PowerManager.WakeLock =
        (context.applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "AnfDeviceSDK:mjpeg")

    private val _frame = MutableStateFlow<Bitmap?>(null)
    val frame: StateFlow<Bitmap?> = _frame

    private val _fps = MutableStateFlow(0f)
    val fps: StateFlow<Float> = _fps

    var onJpegFrame: ((ByteArray) -> Unit)? = null

    fun start(url: String, scope: CoroutineScope) {
        if (url == currentUrl && job?.isActive == true) return
        stop()
        currentUrl = url
        job = scope.launch(Dispatchers.IO) {
            try { wifiLock.acquire() } catch (_: Exception) {}
            try { wakeLock.acquire(4 * 60 * 60 * 1000L) } catch (_: Exception) {}
            var frameCount = 0
            var lastFpsTime = System.currentTimeMillis()
            try { while (isActive) {
                try {
                    val uri = URI(url)
                    val host = uri.host
                    val port = if (uri.port > 0) uri.port else 80
                    val path = if (uri.path.isNullOrEmpty()) "/" else uri.path

                    val sock = Socket()
                    sock.soTimeout = 30000
                    sock.tcpNoDelay = true
                    sock.connect(InetSocketAddress(host, port), 5000)

                    val out: OutputStream = sock.getOutputStream()
                    val reqStr = "GET $path HTTP/1.0\r\nHost: $host\r\n\r\n"
                    out.write(reqStr.toByteArray())
                    out.flush()

                    val stream = BufferedInputStream(sock.getInputStream(), 65536)

                    skipHttpHeaders(stream)

                    val buf = ByteArray(65536)

                    while (isActive && !sock.isClosed) {
                        if (!readUntilBoundary(stream)) break
                        val len = readJpegFrame(stream, buf) ?: break
                        if (len > 0) {
                            val bmp = BitmapFactory.decodeByteArray(buf, 0, len)
                            if (bmp != null) {
                                _frame.value = bmp
                                onJpegFrame?.invoke(buf.copyOf(len))
                                frameCount++
                                val now = System.currentTimeMillis()
                                val elapsed = now - lastFpsTime
                                if (elapsed >= 1000) {
                                    _fps.value = frameCount * 1000f / elapsed
                                    frameCount = 0
                                    lastFpsTime = now
                                }
                            }
                        }
                    }
                    try { sock.close() } catch (_: Exception) {}
                } catch (_: Exception) {
                    delay(2000)
                }
            } } finally {
                if (wifiLock.isHeld) wifiLock.release()
                if (wakeLock.isHeld) wakeLock.release()
            }
        }
    }

    fun stop() {
        job?.cancel()
        job = null
        currentUrl = null
        _fps.value = 0f
    }

    private fun skipHttpHeaders(stream: BufferedInputStream) {
        var cr = 0
        while (true) {
            val b = stream.read()
            if (b == -1) return
            if (b == '\r'.code) {
                cr++
            } else if (b == '\n'.code && cr >= 1) {
                cr++
                if (cr >= 4) return
            } else {
                cr = 0
            }
        }
    }

    private fun readUntilBoundary(stream: BufferedInputStream): Boolean {
        val marker = "--frame\r\n".toByteArray()
        var matched = 0
        while (true) {
            val b = stream.read()
            if (b == -1) return false
            if (b.toByte() == marker[matched]) {
                matched++
                if (matched == marker.size) return true
            } else {
                matched = 0
            }
        }
    }

    private fun readJpegFrame(stream: BufferedInputStream, buf: ByteArray): Int? {
        val headerBuf = StringBuilder()
        var contentLength = -1
        while (true) {
            val line = readLine(stream) ?: return null
            if (line.isEmpty()) break
            if (line.startsWith("Content-Length:", ignoreCase = true)) {
                contentLength = line.substringAfter(":").trim().toIntOrNull() ?: -1
            }
        }
        if (contentLength <= 0 || contentLength > buf.size) return null

        var read = 0
        while (read < contentLength) {
            val n = stream.read(buf, read, contentLength - read)
            if (n == -1) return null
            read += n
        }
        return contentLength
    }

    private fun readLine(stream: BufferedInputStream): String? {
        val sb = StringBuilder()
        while (true) {
            val b = stream.read()
            if (b == -1) return null
            if (b == '\n'.code) return sb.toString().trimEnd('\r')
            sb.append(b.toChar())
        }
    }
}
