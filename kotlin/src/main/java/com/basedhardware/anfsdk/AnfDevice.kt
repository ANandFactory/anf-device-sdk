package com.basedhardware.anfsdk

import com.google.gson.Gson
import com.google.gson.annotations.SerializedName
import java.net.HttpURLConnection
import java.net.URL

data class ActivateResult(
    @SerializedName("device_token") val deviceToken: String,
    @SerializedName("recovery_key") val recoveryKey: String,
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
            activationCode: String = ""
        ): ActivateResult {
            val body = mutableMapOf("serial" to serial)
            if (activationCode.isNotEmpty()) body["activation_code"] = activationCode

            val data = post(cleanURL(baseURL) + "/api/v1/devices/activate", body, null)
            return Gson().fromJson(data, ActivateResult::class.java)
        }

        fun recover(
            baseURL: String,
            serial: String,
            recoveryKey: String
        ): RecoverResult {
            val body = mapOf("serial" to serial, "recovery_key" to recoveryKey)
            val data = post(cleanURL(baseURL) + "/api/v1/devices/recover", body, null)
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

    fun session(service: String): DeviceSession {
        val body = mapOf("service" to service)
        val data = post(cleanURL(baseURL) + "/api/v1/devices/sessions", body, token)
        return gson.fromJson(data, DeviceSession::class.java)
    }

    fun mediaStreamSession(): Pair<String, String> {
        val sess = session("media")
        val ws = sess.endpoint
            .replace("https://", "wss://")
            .replace("http://", "ws://") + "/stream"
        return Pair(ws, sess.sessionToken)
    }

    private fun post(url: String, body: Map<String, String>, token: String?): String =
        Companion.post(url, body, token)
}
