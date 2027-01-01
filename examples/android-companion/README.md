# Android Companion App Example

Minimal Android app that connects to an ANF-firmware device over BLE,
relays audio to the platform, and lists recordings.

## What it shows

1. BLE scan → connect to your device
2. BleRelay streams audio frames to the platform via phone's WiFi
3. AnfDevice.listRecordings() fetches recordings from the platform
4. HLS playback via ExoPlayer

## Setup

1. Replace `DEVICE_NAME` with your BLE advertised name
2. Replace `ORG_TOKEN` with your platform org token
3. Replace BLE UUIDs if your firmware uses custom ones (see `Ble.kt` for defaults)
4. Build and run on a physical Android device (BLE doesn't work on emulator)

## Key files

```
MainActivity.kt     — scan, connect, start relay, list recordings
AnfDeviceSDK (imported):
  BleRelay.kt       — BLE→FrameStore→RelayUploader pipeline
  AnfDevice.kt      — platform API (recordings, HLS, shares)
  FrameStore.kt     — SQLite durable delivery queue
```

## Reference

This example is distilled from the OmiGlass Android app (`omiglass/apps/android/`).
For a full product with settings UI, video preview, and transport toggle, see that repo.
