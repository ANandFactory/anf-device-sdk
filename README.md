# AnandFactory Device SDK

C library for AnandFactory media engine integration on embedded devices.

## Targets

| Platform | Framework | Integration |
|----------|-----------|-------------|
| ESP32-S3 (OmiGlass) | Arduino / PlatformIO | Copy to `lib/` |
| nRF5340 (Omi CV1) | Zephyr / NCS | CMake module |
| Any MCU | Bare-metal | Link as static library |

## Architecture

```
include/anf/
  protocol.h    Constants — codecs, media types, limits, keepalive
  frame.h       v2 binary frame encode/decode + CRC32
  session.h     Session token request/response
  hello.h       HELLO/RESUME handshake
  ack.h         durable_ack, soft_ack, error message parsing
  anf.h         Master include

src/
  frame.c       Frame codec + CRC32-IEEE (1KB table)
  session.c     Session JSON build/parse
  hello.c       HELLO build, RESUME parse
  ack.c         Server message dispatch and parsing
  json_util.c   Minimal JSON parser (no external dependency)
```

## Design

- **Pure C99**, no dynamic allocation in core
- **No OS/network calls** — transport is provided by the caller
- **Zero external dependencies** — includes its own JSON parser and CRC32
- Both ESP32 and nRF5340 are little-endian, matching the wire format

## Usage

### PlatformIO (ESP32)

Copy or symlink into your project's `lib/` directory:

```ini
; platformio.ini
lib_deps =
    anf-device-sdk=symlink://../anf-device-sdk
```

### CMake (Zephyr / host tests)

```cmake
add_subdirectory(path/to/anf-device-sdk)
target_link_libraries(app PRIVATE anf_device_sdk)
```

### Encode a frame

```c
#include <anf/anf.h>

anf_frame_header_t hdr = {
    .chunk_seq    = next_seq++,
    .root_at      = millis_since_epoch(),
    .media_type   = ANF_MEDIA_AUDIO,
    .codec        = ANF_CODEC_OPUS_FS320,
    .sample_rate  = 16000,
    .channels     = 1,
    .duration_ms  = 20,
    .live_ordinal = frame_counter++,
};

uint8_t buf[ANF_HEADER_MIN + 160];
size_t n = anf_frame_encode(buf, sizeof(buf), &hdr, opus_data, opus_len);
// send buf[0..n] as binary WebSocket message
```

### Parse server messages

```c
anf_msg_type_t type = anf_msg_type(json, json_len);
switch (type) {
case ANF_MSG_RESUME: {
    anf_resume_t r;
    anf_resume_parse(json, json_len, &r);
    next_seq = r.watermark + 1;
    break;
}
case ANF_MSG_DURABLE_ACK: {
    anf_durable_ack_t ack;
    anf_durable_ack_parse(json, json_len, &ack);
    for (size_t i = 0; i < ack.count; i++)
        if (ack.seqs[i] > safe_seq) safe_seq = ack.seqs[i];
    break;
}
case ANF_MSG_ERROR: {
    anf_error_msg_t err;
    anf_error_parse(json, json_len, &err);
    // handle err.error, err.reason
    break;
}
}
```

## Tests

```bash
cc -Wall -Wextra -Werror -std=c99 -Iinclude -Isrc \
    src/*.c tests/test_frame.c -o test && ./test
```

## Mobile SDKs

### Android (Kotlin)

```kotlin
// Default UUIDs (works with any ANF-firmware device)
val relay = BleRelay(context, anfDevice)
relay.start(serialNumber)

// Custom UUIDs for a different device
val config = AnfBleConfig(
    service = UUID.fromString("your-service-uuid"),
    audioData = UUID.fromString("your-audio-uuid"),
    // ...
)
```

### iOS (Swift)

```swift
// Default UUIDs
let client = AnfBleClient()

// Custom UUIDs
let config = AnfBleConfig(
    service: CBUUID(string: "your-service-uuid"),
    audioData: CBUUID(string: "your-audio-uuid")
)
let client = AnfBleClient(config: config)
```

## Protocol Reference

See `docs/media-api-spec.md` for the full AnandFactory media engine API specification.
