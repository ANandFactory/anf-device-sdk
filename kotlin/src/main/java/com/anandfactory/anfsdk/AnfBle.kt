package com.anandfactory.anfsdk

import java.util.UUID

data class AnfBleConfig(
    val service:      UUID = AnfBleUUID.SERVICE,
    val audioData:    UUID = AnfBleUUID.AUDIO_DATA,
    val audioCodec:   UUID = AnfBleUUID.AUDIO_CODEC,
    val photoData:    UUID = AnfBleUUID.PHOTO_DATA,
    val photoControl: UUID = AnfBleUUID.PHOTO_CONTROL,
    val streamMode:   UUID = AnfBleUUID.STREAM_MODE,
    val deviceCmd:    UUID = AnfBleUUID.DEVICE_CMD,
    val deviceStatus: UUID = AnfBleUUID.DEVICE_STATUS,
)

object AnfBleUUID {
    val SERVICE:       UUID = UUID.fromString("19B10000-E8F2-537E-4F6C-D104768A1214")
    val AUDIO_DATA:    UUID = UUID.fromString("19B10001-E8F2-537E-4F6C-D104768A1214")
    val AUDIO_CODEC:   UUID = UUID.fromString("19B10002-E8F2-537E-4F6C-D104768A1214")
    val PHOTO_DATA:    UUID = UUID.fromString("19B10005-E8F2-537E-4F6C-D104768A1214")
    val PHOTO_CONTROL: UUID = UUID.fromString("19B10006-E8F2-537E-4F6C-D104768A1214")
    val STREAM_MODE:   UUID = UUID.fromString("19B10007-E8F2-537E-4F6C-D104768A1214")
    val DEVICE_CMD:    UUID = UUID.fromString("19B10008-E8F2-537E-4F6C-D104768A1214")
    val DEVICE_STATUS: UUID = UUID.fromString("19B10009-E8F2-537E-4F6C-D104768A1214")

    val BATTERY_SERVICE: UUID = UUID.fromString("0000180F-0000-1000-8000-00805F9B34FB")
    val BATTERY_LEVEL:   UUID = UUID.fromString("00002A19-0000-1000-8000-00805F9B34FB")
    val DEVICE_INFO:     UUID = UUID.fromString("0000180A-0000-1000-8000-00805F9B34FB")
    val FIRMWARE_REV:    UUID = UUID.fromString("00002A26-0000-1000-8000-00805F9B34FB")
    val SERIAL_NUMBER:   UUID = UUID.fromString("00002A25-0000-1000-8000-00805F9B34FB")

    val CCC_DESCRIPTOR: UUID = UUID.fromString("00002902-0000-1000-8000-00805F9B34FB")
}

enum class AnfStreamMode(val value: Int) {
    OFF(0), AUDIO(1), VIDEO(2), ALL(3);

    companion object {
        fun fromValue(v: Int) = entries.firstOrNull { it.value == v } ?: OFF
    }
}
