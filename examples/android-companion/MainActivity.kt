// Minimal companion app — BLE relay + recordings list.
// Distilled from OmiGlass Android app. Replace constants and BLE UUIDs for your device.

package com.example.anfcompanion

import android.Manifest
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import com.anandfactory.anfsdk.*

// --- Replace these for your product ---
const val DEVICE_NAME = "My Device"       // BLE advertised name
const val ORG_TOKEN   = "your-org-token"  // from platform.anandfactory.com
const val PLATFORM_URL = "https://platform.anandfactory.com"

class MainActivity : ComponentActivity() {

    private lateinit var anfDevice: AnfDevice
    private var bleRelay: BleRelay? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // 1. Init platform client
        anfDevice = AnfDevice(PLATFORM_URL, ORG_TOKEN)

        // 2. BLE scan + connect (requires BLUETOOTH_SCAN, BLUETOOTH_CONNECT permissions)
        //    In production, use a proper permission flow. This is the minimal path.
        val scanner = Ble.scanner(this)
        scanner.startScan { device ->
            if (device.name == DEVICE_NAME) {
                scanner.stopScan()
                onDeviceFound(device.address)
            }
        }
    }

    private fun onDeviceFound(address: String) {
        Log.i("ANF", "Found device: $address")

        // 3. Connect BLE and start relay
        //    BleRelay handles: BLE connect → read audio frames → FrameStore → RelayUploader
        bleRelay = BleRelay(this, anfDevice)
        bleRelay?.start(address)

        // 4. List recordings from platform
        Thread {
            try {
                val devices = anfDevice.listDevices()
                if (devices.isNotEmpty()) {
                    val rootID = devices.first().rootId
                    val recordings = anfDevice.listRecordings(rootID)
                    recordings.forEach { rec ->
                        Log.i("ANF", "Recording: ${rec.id} duration=${rec.durationMs}ms")

                        // Get HLS URL for playback (use ExoPlayer)
                        val hlsUrl = anfDevice.hlsPlaylistURL(rootID, rec.startMs, rec.endMs)
                        Log.i("ANF", "  HLS: $hlsUrl")
                    }
                }
            } catch (e: Exception) {
                Log.e("ANF", "Platform error: ${e.message}")
            }
        }.start()
    }

    override fun onDestroy() {
        bleRelay?.stop()
        super.onDestroy()
    }
}

// --- Custom BLE UUIDs (optional) ---
// If your firmware uses different UUIDs, pass a BleConfig:
//
//   val config = BleConfig(
//       service   = UUID.fromString("your-service-uuid"),
//       audioData = UUID.fromString("your-audio-characteristic-uuid"),
//       audioCodec = UUID.fromString("your-codec-characteristic-uuid"),
//   )
//   val relay = BleRelay(context, anfDevice, config)
