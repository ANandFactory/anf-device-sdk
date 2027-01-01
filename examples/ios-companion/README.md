# iOS Companion App Example

Minimal iOS app that connects to an ANF-firmware device over BLE,
relays audio to the platform, and lists recordings.

## What it shows

1. CoreBluetooth scan → connect to your device
2. BleRelay streams audio frames to the platform via phone's WiFi
3. AnfDevice.listRecordings() fetches recordings from the platform
4. HLS playback via AVPlayer

## Setup

1. Replace `deviceName` with your BLE advertised name
2. Replace `orgToken` with your platform org token
3. Replace BLE UUIDs if your firmware uses custom ones (see `BleConfig`)
4. Add `NSBluetoothAlwaysUsageDescription` to Info.plist
5. Build and run on a physical iOS device

## Key files

```
ContentView.swift   — scan, connect, start relay, list recordings
AnfDeviceSDK (imported):
  BleRelay.swift    — BLE→FrameStore→RelayUploader pipeline
  AnfDevice.swift   — platform API (recordings, HLS, shares)
  FrameStore.swift  — SQLite durable delivery queue
```

## Reference

This example is distilled from the OmiGlass iOS app (`omiglass/apps/ios/`).
For a full product with settings UI, video preview, and transport toggle, see that repo.
