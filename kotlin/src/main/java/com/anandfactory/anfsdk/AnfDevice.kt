package com.anandfactory.anfsdk

import com.google.gson.Gson
import com.google.gson.annotations.SerializedName
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL

data class ActivateResult(
    val status: String,
    val device: DeviceInfo
)

data class BindResult(
    val status: String,
    @SerializedName("device_token") val deviceToken: String,
    @SerializedName("recovery_key") val recoveryKey: String,
    @SerializedName("bind_id") val bindId: String,
    val device: DeviceInfo
)

data class RecoverResult(
    @SerializedName("device_token") val deviceToken: String,
    val device: DeviceInfo
)

data class DeviceInfo(
    val id: String = "",
    val serial: String = "",
    @SerializedName("product_id") val productId: String = "",
    val status: String = ""
)

data class DeviceSession(
    @SerializedName("session_token") val sessionToken: String,
    val endpoint: String = "",
    val service: String = "",
    @SerializedName("expires_at") val expiresAt: String = ""
)

sealed class AnfDeviceError : Exception() {
    data class HttpError(val statusCode: Int, override val message: String) : AnfDeviceError()
    data class NetworkError(override val cause: Throwable) : AnfDeviceError()
    data class ParseError(override val message: String) : AnfDeviceError()
    class AlreadyActivated : AnfDeviceError() {
        override val message = "Device already activated (409)"
    }
}

class AnfDevice(
    val baseURL: String,
    var token: String,
    var serial: String = ""
) {
    private val gson = Gson()

    companion object {
        fun activate(
            baseURL: String,
            serial: String,
            activationCode: String = "",
            token: String? = null
        ): ActivateResult {
            val body = mutableMapOf("serial" to serial)
            if (activationCode.isNotEmpty()) body["activation_code"] = activationCode

            val data = post(cleanURL(baseURL) + "/api/v1/devices/activate", body, token)
            return Gson().fromJson(data, ActivateResult::class.java)
        }

        fun bind(
            baseURL: String,
            serial: String,
            bindId: String,
            token: String
        ): BindResult {
            val body = mapOf("serial" to serial, "bind_id" to bindId)
            val data = post(cleanURL(baseURL) + "/api/v1/devices/bind", body, token)
            return Gson().fromJson(data, BindResult::class.java)
        }

        fun unbind(
            baseURL: String,
            serial: String,
            token: String
        ) {
            val body = mapOf("serial" to serial)
            post(cleanURL(baseURL) + "/api/v1/devices/unbind", body, token)
        }

        fun recover(
            baseURL: String,
            serial: String,
            recoveryKey: String,
            token: String
        ): RecoverResult {
            val body = mapOf("serial" to serial, "recovery_key" to recoveryKey)
            val data = post(cleanURL(baseURL) + "/api/v1/devices/recover", body, token)
            return Gson().fromJson(data, RecoverResult::class.java)
        }

        private fun cleanURL(url: String) = url.trimEnd('/')

        private fun post(url: String, body: Map<String, String>, token: String?): String {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.requestMethod = "POST"
            conn.setRequestProperty("Content-Type", "application/json")
            token?.let { conn.setRequestProperty("Authorization", "Bearer $it") }
            conn.doOutput = true
            conn.connectTimeout = 30000
            conn.readTimeout = 30000

            conn.outputStream.use { it.write(Gson().toJson(body).toByteArray()) }

            val code = conn.responseCode
            if (code == 409) throw AnfDeviceError.AlreadyActivated()

            val stream = if (code >= 400) conn.errorStream else conn.inputStream
            val text = stream.bufferedReader().readText()

            if (code >= 400) {
                val errMsg = try {
                    Gson().fromJson(text, Map::class.java)?.get("error")?.toString() ?: ""
                } catch (_: Exception) { "" }
                throw AnfDeviceError.HttpError(code, errMsg)
            }
            return text
        }
    }

    fun session(service: String, firmwareVersion: String = ""): DeviceSession {
        val body = mutableMapOf("service" to service)
        if (firmwareVersion.isNotEmpty()) body["firmware_version"] = firmwareVersion
        val data = post(cleanURL(baseURL) + "/api/v1/devices/sessions", body, token)
        return gson.fromJson(data, DeviceSession::class.java)
    }

    fun mediaStreamSession(): Pair<String, String> {
        val sess = session("media")
        val ws = sess.endpoint
            .replace("https://", "wss://")
            .replace("http://", "ws://") + "/v1/vault/ingest"
        return Pair(ws, sess.sessionToken)
    }

    // --- Devices ---

    data class DeviceRoot(
        val id: String = "",
        @SerializedName("root_id") val rootId: String = "",
        @SerializedName("high_watermark") val highWatermark: Long = 0
    )

    fun listDevices(): List<DeviceRoot> {
        val sess = session("media")
        val data = get("${cleanURL(baseURL)}/api/v1/services/vault/devices", sess.sessionToken)
        @Suppress("UNCHECKED_CAST")
        val parsed = gson.fromJson(data, Map::class.java) as? Map<String, Any> ?: emptyMap()
        @Suppress("UNCHECKED_CAST")
        val list = parsed["devices"] as? List<Map<String, Any>> ?: emptyList()
        return list.map { m ->
            DeviceRoot(
                id = m["root_id"]?.toString() ?: "",
                rootId = m["root_id"]?.toString() ?: "",
                highWatermark = (m["watermark"] as? Number)?.toLong() ?: 0
            )
        }
    }

    // --- Media Entries ---

    data class MediaEntry(
        val lsn: Long = 0,
        @SerializedName("media_type") val mediaType: String = "",
        val codec: String = "",
        @SerializedName("duration_ms") val durationMs: Long = 0,
        @SerializedName("start_ts") val startTs: Long = 0,
        @SerializedName("end_ts") val endTs: Long = 0,
        @SerializedName("byte_size") val byteSize: Long = 0
    )

    fun listEntries(
        rootID: String,
        fromMs: Long? = null,
        toMs: Long? = null,
        limit: Int? = null,
        afterLsn: Long? = null,
        lanes: String? = null
    ): List<MediaEntry> {
        val sess = session("media")
        val params = mutableListOf("root_id=$rootID")
        fromMs?.let { params.add("from=$it") }
        toMs?.let { params.add("to=$it") }
        limit?.let { params.add("limit=$it") }
        afterLsn?.let { params.add("after_lsn=$it") }
        lanes?.let { params.add("lanes=$it") }
        val query = "?" + params.joinToString("&")
        val url = "${cleanURL(baseURL)}/api/v1/services/vault/entries$query"
        val data = get(url, sess.sessionToken)
        @Suppress("UNCHECKED_CAST")
        val parsed = gson.fromJson(data, Map::class.java) as? Map<String, Any> ?: emptyMap()
        @Suppress("UNCHECKED_CAST")
        val list = parsed["entries"] as? List<Map<String, Any>> ?: emptyList()
        return list.map { m ->
            MediaEntry(
                lsn = (m["lsn"] as? Number)?.toLong() ?: 0,
                mediaType = m["media_type"]?.toString() ?: "",
                codec = m["codec"]?.toString() ?: "",
                durationMs = (m["duration_ms"] as? Number)?.toLong() ?: 0,
                startTs = (m["start_ts"] as? Number)?.toLong() ?: 0,
                endTs = (m["end_ts"] as? Number)?.toLong() ?: 0,
                byteSize = (m["byte_size"] as? Number)?.toLong() ?: 0
            )
        }
    }

    // --- Recordings ---

    data class MediaRecording(
        @SerializedName("recording_id") val recordingId: String = "",
        @SerializedName("device_id") val deviceId: String = "",
        val status: String = "",
        @SerializedName("start_ms") val startMs: Long = 0,
        @SerializedName("end_ms") val endMs: Long = 0,
        @SerializedName("duration_ms") val durationMs: Long = 0,
        @SerializedName("entry_count") val entryCount: Int = 0,
        @SerializedName("lsn_start") val lsnStart: Long = 0,
        @SerializedName("lsn_end") val lsnEnd: Long = 0,
        val lanes: List<Int> = emptyList(),
        @SerializedName("play_url") val playUrl: String = ""
    ) {
        val mediaType: String get() = when {
            lanes.contains(0) && lanes.contains(10) -> "all"
            lanes.contains(10) -> "video"
            else -> "audio"
        }
    }

    fun listRecordings(
        rootID: String,
        status: String? = null,
        limit: Int? = null
    ): List<MediaRecording> {
        val sess = session("media")
        val params = mutableListOf("root_id=$rootID")
        status?.let { params.add("status=$it") }
        limit?.let { params.add("limit=$it") }
        val query = "?" + params.joinToString("&")
        val url = "${cleanURL(baseURL)}/api/v1/services/media/recordings$query"
        val data = get(url, sess.sessionToken)
        @Suppress("UNCHECKED_CAST")
        val parsed = gson.fromJson(data, Map::class.java) as? Map<String, Any> ?: emptyMap()
        @Suppress("UNCHECKED_CAST")
        val list = parsed["recordings"] as? List<Map<String, Any>> ?: emptyList()
        return list.map { m ->
            @Suppress("UNCHECKED_CAST")
            val lanesRaw = m["lanes"] as? List<Number> ?: emptyList()
            MediaRecording(
                recordingId = m["recording_id"]?.toString() ?: "",
                deviceId = m["device_id"]?.toString() ?: "",
                status = m["status"]?.toString() ?: "",
                startMs = (m["start_ms"] as? Number)?.toLong() ?: 0,
                endMs = (m["end_ms"] as? Number)?.toLong() ?: 0,
                durationMs = (m["duration_ms"] as? Number)?.toLong() ?: 0,
                entryCount = (m["entry_count"] as? Number)?.toInt() ?: 0,
                lsnStart = (m["lsn_start"] as? Number)?.toLong() ?: 0,
                lsnEnd = (m["lsn_end"] as? Number)?.toLong() ?: 0,
                lanes = lanesRaw.map { it.toInt() },
                playUrl = m["play_url"]?.toString() ?: ""
            )
        }
    }

    data class RecordingEvent(
        val type: String,
        val recording: MediaRecording
    )

    fun streamRecordings(
        deviceId: String,
        onEvent: (RecordingEvent) -> Unit,
        onError: (Exception) -> Unit
    ): Thread {
        val thread = Thread {
            try {
                val url = "${cleanURL(baseURL)}/api/v1/services/media/recordings/events?device=$deviceId"
                val conn = URL(url).openConnection() as HttpURLConnection
                conn.requestMethod = "GET"
                conn.setRequestProperty("Authorization", "Bearer $token")
                conn.setRequestProperty("Accept", "text/event-stream")
                conn.connectTimeout = 30000
                conn.readTimeout = 0

                val reader = BufferedReader(InputStreamReader(conn.inputStream))
                var eventType = ""
                var dataBuffer = StringBuilder()

                while (!Thread.currentThread().isInterrupted) {
                    val line = reader.readLine() ?: break
                    when {
                        line.startsWith("event:") -> eventType = line.removePrefix("event:").trim()
                        line.startsWith("data:") -> dataBuffer.append(line.removePrefix("data:").trim())
                        line.isEmpty() && dataBuffer.isNotEmpty() -> {
                            val json = dataBuffer.toString()
                            dataBuffer = StringBuilder()
                            try {
                                @Suppress("UNCHECKED_CAST")
                                val m = gson.fromJson(json, Map::class.java) as Map<String, Any>
                                val lanesRaw = (m["lanes"] as? List<*>)?.mapNotNull { (it as? Number)?.toInt() } ?: emptyList()
                                val rec = MediaRecording(
                                    recordingId = m["recording_id"]?.toString() ?: "",
                                    deviceId = m["device_id"]?.toString() ?: "",
                                    status = m["status"]?.toString() ?: "",
                                    startMs = (m["start_ms"] as? Number)?.toLong() ?: 0,
                                    endMs = (m["end_ms"] as? Number)?.toLong() ?: 0,
                                    durationMs = (m["duration_ms"] as? Number)?.toLong() ?: 0,
                                    entryCount = (m["entry_count"] as? Number)?.toInt() ?: 0,
                                    lsnStart = (m["lsn_start"] as? Number)?.toLong() ?: 0,
                                    lsnEnd = (m["lsn_end"] as? Number)?.toLong() ?: 0,
                                    lanes = lanesRaw,
                                    playUrl = ""
                                )
                                onEvent(RecordingEvent(eventType, rec))
                            } catch (_: Exception) {}
                            eventType = ""
                        }
                    }
                }
                reader.close()
                conn.disconnect()
            } catch (e: Exception) {
                if (!Thread.currentThread().isInterrupted) onError(e)
            }
        }
        thread.isDaemon = true
        thread.start()
        return thread
    }

    // --- Transcripts ---

    fun transcripts(rootID: String, fromMs: Long, toMs: Long): List<Map<String, Any>> {
        val sess = session("media")
        val url = "${cleanURL(baseURL)}/api/v1/services/media/transcripts?root_id=$rootID&from=$fromMs&to=$toMs"
        val data = get(url, sess.sessionToken)
        @Suppress("UNCHECKED_CAST")
        val parsed = gson.fromJson(data, Map::class.java) as? Map<String, Any> ?: emptyMap()
        @Suppress("UNCHECKED_CAST")
        return parsed["transcripts"] as? List<Map<String, Any>> ?: emptyList()
    }

    // --- Playback ---

    fun hlsPlaylistURL(rootID: String, fromMs: Long, toMs: Long): String {
        val sess = session("media")
        return "${cleanURL(baseURL)}/api/v1/services/media/hls/playlist?root_id=$rootID&from=$fromMs&to=$toMs&token=${sess.sessionToken}"
    }

    // --- Share ---

    data class ShareResult(val id: String, @SerializedName("share_url") val shareURL: String,
                           @SerializedName("expires_at") val expiresAt: String)

    fun createShare(rootID: String, scope: String = "full", expiresIn: Int = 86400,
                    fromMs: Long? = null, toMs: Long? = null): ShareResult {
        val sess = session("media")
        val url = "${cleanURL(baseURL)}/api/v1/services/vault/shares?root_id=$rootID"
        val body = mutableMapOf<String, Any>("scope" to scope, "expires_in" to expiresIn)
        if (scope == "range" && fromMs != null && toMs != null) {
            body["from_ms"] = fromMs
            body["to_ms"] = toMs
        }
        val json = Gson().toJson(body)
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = "POST"
        conn.setRequestProperty("Content-Type", "application/json")
        conn.setRequestProperty("Authorization", "Bearer ${sess.sessionToken}")
        conn.doOutput = true
        conn.connectTimeout = 30000
        conn.readTimeout = 30000
        conn.outputStream.use { it.write(json.toByteArray()) }
        val code = conn.responseCode
        val stream = if (code >= 400) conn.errorStream else conn.inputStream
        val text = stream.bufferedReader().readText()
        if (code >= 400) {
            val errMsg = try { Gson().fromJson(text, Map::class.java)?.get("error")?.toString() ?: "" }
                         catch (_: Exception) { "" }
            throw AnfDeviceError.HttpError(code, errMsg)
        }
        return gson.fromJson(text, ShareResult::class.java)
    }

    // --- Firmware OTA ---

    data class FirmwareInfo(val id: String = "", val version: String = "", val channel: String = "",
                            val hash: String = "", val size: Long = 0,
                            @SerializedName("release_notes") val releaseNotes: String = "",
                            @SerializedName("download_url") val downloadURL: String = "")

    data class FirmwareCheckResult(@SerializedName("up_to_date") val upToDate: Boolean = true,
                                   @SerializedName("current_version") val currentVersion: String = "",
                                   val available: FirmwareInfo? = null,
                                   @SerializedName("update_blocked") val updateBlocked: Boolean = false,
                                   @SerializedName("blocked_reasons") val blockedReasons: List<String> = emptyList(),
                                   @SerializedName("blocked_version") val blockedVersion: String = "",
                                   val compatibility: Map<String, Any> = emptyMap())

    data class FirmwareListResult(@SerializedName("current_version") val currentVersion: String = "",
                                  val firmware: List<FirmwareInfo> = emptyList())

    fun checkFirmware(currentVersion: String): FirmwareCheckResult {
        val body = mapOf("firmware_version" to currentVersion)
        val data = post(cleanURL(baseURL) + "/api/v1/devices/firmware/check", body, token)
        return gson.fromJson(data, FirmwareCheckResult::class.java)
    }

    fun listFirmware(): FirmwareListResult {
        val data = get(cleanURL(baseURL) + "/api/v1/devices/firmware", token)
        return gson.fromJson(data, FirmwareListResult::class.java)
    }

    fun downloadFirmwareURL(firmwareID: String): String {
        return cleanURL(baseURL) + "/api/v1/devices/firmware/$firmwareID/download"
    }

    fun downloadDeviceFirmwareURL(firmwareID: String): String {
        return cleanURL(baseURL) + "/api/v1/devices/firmware/$firmwareID/download?token=$token"
    }

    fun reportFirmwareUpdate(firmwareVersionID: String, status: String, errorMessage: String = "") {
        val body = mapOf("firmware_version_id" to firmwareVersionID, "status" to status, "error_message" to errorMessage)
        post(cleanURL(baseURL) + "/api/v1/devices/firmware/report", body, token)
    }

    // --- Private helpers ---

    private fun post(url: String, body: Map<String, String>, token: String?): String =
        Companion.post(url, body, token)

    private fun postAuth(url: String, body: Map<String, String>, token: String): String =
        Companion.post(url, body, token)

    private fun get(url: String, token: String): String {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = "GET"
        conn.setRequestProperty("Authorization", "Bearer $token")
        conn.connectTimeout = 30000
        conn.readTimeout = 30000

        val code = conn.responseCode
        val stream = if (code >= 400) conn.errorStream else conn.inputStream
        val text = stream.bufferedReader().readText()

        if (code >= 400) {
            val errMsg = try { Gson().fromJson(text, Map::class.java)?.get("error")?.toString() ?: "" }
                         catch (_: Exception) { "" }
            throw AnfDeviceError.HttpError(code, errMsg)
        }
        return text
    }
}
