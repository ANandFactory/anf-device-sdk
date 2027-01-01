# AnandFactory Device SDK

SDK for streaming audio and video from hardware devices to the AnandFactory platform. Covers the full consumer journey: device firmware streams media via WiFi, companion app relays via BLE, platform stores and plays back via HLS.

**Working examples:** The [`examples/`](examples/) directory has buildable starter projects for each layer — ESP32 firmware, Android app, iOS app, and a new-platform port template. Copy one to your product repo and modify.

## What You Get

| Layer | What it does | Language |
|-------|-------------|----------|
| **C core** | Frame codec, session auth, HELLO/RESUME handshake, durable ack — pure C99, zero alloc, no OS deps | C |
| **ESP32 wrapper** | WiFi, HTTP, WebSocket transport for ESP32-S3 via Arduino | C++ |
| **Zephyr wrapper** | Same transport for nRF/Zephyr devices | C |
| **Client** | Full state machine: WiFi connect → session token → WebSocket → HELLO → stream → reconnect | C |
| **Swift SDK** | BLE relay, durable frame store, platform API (recordings, HLS, shares), MJPEG preview | Swift |
| **Kotlin SDK** | Mirror of Swift SDK — same classes, same API | Kotlin |

One firmware call streams audio. One mobile call starts a BLE relay. The platform handles storage, transcoding, and HLS playback.

## Developer Workflow

Checklist for bringing up a new product from scratch.

### Step 1: Choose your transport

| Mode | How it works | When to use |
|------|-------------|-------------|
| **WiFi direct** | Device connects WiFi → streams to platform | Device has WiFi, always-on streaming |
| **BLE relay** | Device sends over BLE → phone relays to platform | Device is power-constrained, intermittent |
| **Both** | WiFi when available, BLE relay as fallback | Maximum reliability |

### Step 2: Firmware — stream media

Add the SDK to your PlatformIO project and call 5 functions:

```c
#include <anf/client.h>
#include <anf_esp32.h>

anf_port_t port;
anf_client_t client;

// 1. Init transport (ESP32 provides WiFi, HTTP, WebSocket)
anf_esp32_port_init(&port);

// 2. Init client
anf_client_init(&client, &port);
anf_client_set_callback(&client, on_event, NULL);

// 3. Configure credentials
anf_client_config_t cfg = ANF_CLIENT_CONFIG_DEFAULTS;
cfg.device_serial = "MY-DEVICE-001";
cfg.org_token     = "your-org-token";
cfg.wifi_ssid     = "WiFi";
cfg.wifi_pass     = "password";
cfg.session_url   = "https://platform.anandfactory.com/api/v1/devices/sessions";
cfg.ws_host       = "platform.anandfactory.com";
cfg.ws_port       = 443;
anf_client_configure(&client, &cfg);

// 4. Start — connects WiFi → gets session → opens WebSocket → HELLO
anf_client_start(&client);

// 5. In your main loop: drive state machine + send media
while (true) {
    anf_client_loop(&client);
    if (anf_client_is_streaming(&client)) {
        anf_client_send_audio(&client, opus_data, len, 16000, ANF_CODEC_OPUS, 20);
        anf_client_send_video(&client, jpeg_data, jpeg_len, ANF_CODEC_MJPEG);
    }
}
```

**Working example:** [`examples/esp32-audio/`](examples/esp32-audio/) — complete PlatformIO project that streams a test tone.

### Step 3: Companion app — BLE relay + recordings

```kotlin
// Android — 3 lines to relay audio from device to platform
val anfDevice = AnfDevice(platformURL, orgToken)
val relay = BleRelay(context, anfDevice)
relay.start(deviceAddress)

// List recordings
val recordings = anfDevice.listRecordings(rootID)
val hlsUrl = anfDevice.hlsPlaylistURL(rootID, rec.startMs, rec.endMs)
// Play with ExoPlayer (Android) or AVPlayer (iOS)
```

```swift
// iOS — same API
let device = AnfDevice(baseURL: platformURL, token: orgToken)
let relay = BleRelay(device: device)
relay.start(serial: deviceSerial)
```

**Working examples:** [`examples/android-companion/`](examples/android-companion/) and [`examples/ios-companion/`](examples/ios-companion/)

### Step 4: Test on hardware

Build firmware, flash to device, verify audio/video appears on the platform.

```bash
# ESP32 (PlatformIO)
pio run -t upload && pio device monitor

# Run all tests (C + Swift)
make test

# Run C core tests only
make test-c

# Check drift against platform SDK
make check
```

## Client State Machine

The `anf_client` manages the full connection lifecycle automatically:

```
IDLE → WIFI_CONNECTING → WIFI_CONNECTED → SESSION_REQUESTING
                                                ↓
ERROR ← ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ STREAMING ← HANDSHAKE ← WS_CONNECTING
                                     ↓
                              (auto-reconnect on disconnect)
```

| State | What happens |
|-------|-------------|
| `WIFI_CONNECTING` | Calls `port.wifi_connect()` with configured SSID/password |
| `SESSION_REQUESTING` | HTTP POST to session URL, receives WebSocket token |
| `WS_CONNECTING` | Opens WSS connection to platform |
| `HANDSHAKE` | Sends HELLO (new session) or RESUME (reconnect with watermark) |
| `STREAMING` | Ready to send. Call `anf_client_send_audio()`/`anf_client_send_video()` |
| `ERROR` | Waits `reconnect_interval_ms` then retries from WiFi check |

Events are delivered via the callback registered with `anf_client_set_callback()`.

## Configuration Reference

```c
typedef struct {
    const char *device_serial;         // Device identity (required)
    const char *org_token;             // Platform org token (required)
    const char *device_token;          // Per-device token (optional, overrides org_token)
    const char *wifi_ssid;             // WiFi SSID
    const char *wifi_pass;             // WiFi password
    const char *session_url;           // Session endpoint URL
    const char *ws_host;               // WebSocket host
    uint16_t    ws_port;               // WebSocket port (default: 443)
    bool        wifi_managed_externally; // true if Zephyr/RTOS manages WiFi
    uint16_t    reconnect_interval_ms; // Delay between reconnect attempts (default: 15000)
    uint8_t     wifi_reset_threshold;  // WiFi failures before full reset (default: 3)
} anf_client_config_t;
```

Use `ANF_CLIENT_CONFIG_DEFAULTS` to initialize with sane defaults, then override what you need.

## Durable Delivery

The SDK guarantees no data loss across disconnects:

1. **Sequence numbers** — every frame gets a monotonic `chunk_seq`
2. **Server acks** — platform sends `durable_ack` confirming persisted frames
3. **RESUME** — on reconnect, server sends watermark; client resends from there
4. **FrameStore** (mobile) — SQLite queue persists frames across app restarts

Firmware doesn't need to implement durability — the client handles RESUME automatically. Mobile apps get FrameStore for free via `BleRelay`.

## Mobile SDK Architecture

Both Swift and Kotlin SDKs share the same architecture:

```
BLE Device ──BLE──→ BleRelay ──→ FrameStore ──→ RelayUploader ──→ Platform
                                  (SQLite)       (WebSocket)

Platform ──→ AnfDevice.listRecordings() ──→ HLS URL ──→ AVPlayer/ExoPlayer
```

| Class | What it does |
|-------|-------------|
| `BleRelay` | Connects to device over BLE, reads audio frames, pipes to FrameStore + RelayUploader |
| `FrameStore` | SQLite durable queue — survives app kills, drains on reconnect |
| `RelayUploader` | WebSocket connection to platform, sends frames with sequence numbers |
| `AnfDevice` | Platform API client — list devices, list recordings, get HLS URLs, create shares |
| `MjpegStreamReader` | Reads MJPEG stream from device's local HTTP server for live video preview |
| `RelayServer` | Local WebSocket server on the phone — device connects directly over WiFi |
| `AnfFrameCodec` | Frame encode/decode matching the C core |

### Custom BLE UUIDs

If your device uses different BLE service/characteristic UUIDs:

```kotlin
// Android
val config = BleConfig(
    service   = UUID.fromString("your-service-uuid"),
    audioData = UUID.fromString("your-audio-characteristic-uuid"),
    audioCodec = UUID.fromString("your-codec-characteristic-uuid"),
)
val relay = BleRelay(context, anfDevice, config)
```

```swift
// iOS
let config = BleConfig(
    service: CBUUID(string: "your-service-uuid"),
    audioData: CBUUID(string: "your-audio-characteristic-uuid")
)
let client = BleClient(config: config)
```

## Adding a New MCU Platform

The C core is platform-agnostic. To add support for a new MCU (STM32, RP2040, etc.), implement the `anf_port_t` transport callbacks.

**Template:** [`examples/new-platform/port_template.c`](examples/new-platform/port_template.c) — all callbacks documented with TODOs.

**Working references:** `esp32/anf_esp32.cpp` (Arduino) and `zephyr/anf_zephyr.c` (Zephyr RTOS).

The 4 callback groups you need to implement:

| Group | Callbacks | Notes |
|-------|-----------|-------|
| **WiFi** | `wifi_connect`, `wifi_is_connected`, `wifi_disconnect` | Set `wifi_managed_externally=true` to skip |
| **HTTP** | `http_post` | One POST to get a session token |
| **WebSocket** | `ws_connect`, `ws_disconnect`, `ws_is_connected`, `ws_send_bin`, `ws_send_txt`, `ws_loop`, `ws_set_handler`, `ws_set_heartbeat` | Persistent connection for streaming |
| **Utilities** | `millis`, `delay_ms` | Timing |

Once your port is implemented, usage is identical:

```c
anf_port_t port;
my_platform_port_init(&port);        // your implementation
anf_client_init(&client, &port);     // same from here on
anf_client_configure(&client, &cfg);
anf_client_start(&client);
```

## Troubleshooting

### Device connects but no audio appears on platform

Check timestamps. The platform rejects frames with `root_at` before 2020 (`clock_not_synced` error). ESP32 has no RTC — call `anf_client_set_epoch()` after WiFi connects. Use SNTP (`esp_sntp_init("pool.ntp.org")`) for auto-stream-on-boot devices.

### WebSocket disconnects after 30 seconds

The platform expects ping/pong keepalive. The client sends pings automatically via `ws_set_heartbeat()`. Make sure your WebSocket library calls the handler with `ANF_WS_EVENT_PONG` when it receives a pong.

### BLE relay shows 0 frames uploaded

Check that BLE notifications are enabled on the audio data characteristic. Android requires explicit `writeDescriptor()` for CCCD — and only one GATT operation at a time (queue them). See playbook rule #7.

### ESP32 enters download mode when opening serial

ESP32-S3 USB-CDC is software-emulated. Opening the port with DTR asserted pulls GPIO0 low → ROM download mode. Set `DTR=false` before opening. If stuck, unplug and replug the USB cable.

### RESUME sends duplicate frames

Expected behavior. On reconnect, the server sends the watermark (last persisted sequence). The client resends from `watermark + 1`. The platform deduplicates by sequence number — no data corruption.

### Mobile app doesn't find BLE device

1. Check device is advertising (LED indicator, serial log)
2. Check BLE permissions (Android: `BLUETOOTH_SCAN` + `BLUETOOTH_CONNECT`, iOS: `NSBluetoothAlwaysUsageDescription`)
3. Check device name or UUID matches your scan filter
4. On Android after firmware reflash: force disconnect → fresh scan → reconnect (GATT cache is stale)

## Design

- **Pure C99 core**, no dynamic allocation — frame codec + protocol run on any MCU
- **No OS/network calls in core** — transport provided by caller via `anf_port_t`
- **Zero external dependencies** — includes its own JSON parser and CRC32
- **Little-endian wire format** — matches ESP32 and nRF5340 natively

## Directory Structure

```
anf-device-sdk/
├── Makefile                        # make test, make check, make mirror
├── Package.swift                   # Swift Package Manager (AnfDeviceSDK)
├── library.json                    # PlatformIO library manifest
├── CMakeLists.txt                  # CMake build (Zephyr / host tests)
├── examples/                       # working starter projects
│   ├── esp32-audio/                   # PlatformIO — stream audio to platform
│   ├── android-companion/             # Kotlin — BLE relay + recordings
│   ├── ios-companion/                 # Swift — BLE relay + recordings
│   └── new-platform/                  # C port template for new MCUs
├── include/anf/                    # public C headers
│   ├── anf.h                          # master include
│   ├── client.h                       # anf_client API, anf_port_t, config
│   ├── protocol.h                     # constants — codecs, media types, limits
│   ├── frame.h                        # v2 binary frame encode/decode + CRC32
│   ├── session.h                      # session token request/response
│   ├── hello.h                        # HELLO/RESUME handshake
│   ├── ack.h                          # durable_ack, soft_ack, error parsing
│   └── activate.h                     # device activation
├── src/                            # C core implementation
│   ├── client.c                       # state machine, reconnect, send
│   ├── frame.c                        # frame codec + CRC32-IEEE
│   ├── session.c                      # session JSON build/parse
│   ├── hello.c                        # HELLO build, RESUME parse
│   ├── ack.c                          # server message dispatch
│   ├── json_util.c                    # minimal JSON parser (no deps)
│   └── activate.c                     # device activation
├── core/                           # SPM-compatible C source (symlinks to include/ + src/)
├── esp32/                          # ESP32-S3 transport wrapper
│   ├── anf_esp32.h                    # anf_esp32_port_init()
│   └── anf_esp32.cpp                  # WiFi, HTTP, WebSocket via Arduino
├── zephyr/                         # Zephyr RTOS transport wrapper
│   └── anf_zephyr.c                   # WiFi, HTTP, WebSocket via Zephyr APIs
├── swift/                          # iOS SDK
│   └── Sources/AnfDeviceSDK/
│       ├── AnfDevice.swift               # platform API (devices, recordings, HLS, shares)
│       ├── BleRelay.swift                # BLE → FrameStore → RelayUploader
│       ├── FrameStore.swift              # SQLite durable delivery queue
│       ├── RelayUploader.swift           # WebSocket uploader
│       ├── RelayServer.swift             # local relay server (device → phone WiFi)
│       ├── MjpegStreamReader.swift       # live MJPEG preview from device LAN
│       ├── AnfFrameCodec.swift           # frame encode/decode
│       ├── AnfProtocol.swift             # protocol constants
│       └── AnfRelay.swift                # relay coordinator
├── kotlin/                         # Android SDK (mirrors Swift)
│   └── src/main/java/com/anandfactory/anfsdk/
│       ├── AnfDevice.kt                  # (same structure as Swift)
│       ├── BleRelay.kt
│       ├── FrameStore.kt
│       ├── RelayUploader.kt
│       ├── RelayServer.kt
│       ├── MjpegStreamReader.kt
│       ├── AnfFrameCodec.kt
│       ├── AnfProtocol.kt
│       └── AnfRelay.kt
├── tools/
│   └── check-sdk-drift.sh           # 20-point drift check vs platform SDK
├── tests/
│   ├── test_frame.c                  # unit tests (frame, session, hello, ack)
│   └── test_conformance.c            # conformance tests
└── docs/
    └── media-api-spec.md            # ANF media engine API specification
```

## Protocol Reference

See [`docs/media-api-spec.md`](docs/media-api-spec.md) for the full AnandFactory media engine API specification.
