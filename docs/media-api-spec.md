# AnandFactory Media Engine — Device API Specification

Version: 2026-11-26 | For: C SDK development (cross-device: ESP32, nRF5340, future)

---

## 1. Session Token API

### POST /api/v1/services/sessions

Creates a time-limited session token for media ingest.

**Auth:** `Authorization: Bearer <org_token>` or `Bearer <station_token>`
Requires `services.session` capability on the token.

**Request:**
```json
{
  "service": "media",
  "device_serial": "OMI-G8D722N32RL2"
}
```

| Field | Type | Required | Notes |
|-------|------|----------|-------|
| `service` | string | yes | `"media"` for media ingest |
| `device_serial` | string | yes* | Device serial (e.g. `OMI-xxx`). Required if no `program_id` |
| `program_id` | string | yes* | UUID. Required if no `device_serial` |
| `station_id` | string | no | Auto-set for station tokens |

**Response (200):**
```json
{
  "service": "media",
  "session_token": "anf_sess_90faf0996d2c40dd7cb4fe77574a1400ecce6582b30bac69548e92dd6c40ee44",
  "endpoint": "https://media.anandfactory.com",
  "expires_at": "2026-11-26T07:24:16Z",
  "media_endpoint": "https://media.anandfactory.com",
  "ws_stream": "wss://media.anandfactory.com/stream",
  "device": { "id": "uuid", "serial": "OMI-G8D722N32RL2" },
  "station": { "id": "uuid", "location": "..." }
}
```

| Field | Type | Notes |
|-------|------|-------|
| `session_token` | string | `anf_sess_` + 64 hex chars (32 random bytes). Use as Bearer token for media engine |
| `expires_at` | string | ISO 8601. TTL = 1 hour |
| `ws_stream` | string | Full WebSocket URL for streaming |

**Error responses:**
- `401` — invalid/expired org token
- `429` — rate limit exceeded (per-device, per-product, per-org)

---

## 2. WebSocket Media Streaming Protocol

### Connection

**URL:** `GET /stream`
**Auth:** `Authorization: Bearer anf_sess_...` header, or `?token=anf_sess_...` query param.

WebSocket upgrade. Binary + text frames.

### Handshake

#### Step 1 — Client sends HELLO (JSON text frame)

```json
{
  "uid": "",
  "root_id": "OMI-G8D722N32RL2",
  "relay_id": "",
  "lane": 0,
  "safe_seq": 62756,
  "free_heap": 7842688,
  "free_psram": 7791648,
  "suppress_soft_ack": true,
  "transport": ""
}
```

| Field | Type | Required | Notes |
|-------|------|----------|-------|
| `uid` | string | no | Firebase UID (empty for direct device connections) |
| `root_id` | string | **yes** | Device serial. Primary identifier for all data routing |
| `relay_id` | string | no | App/relay instance ID |
| `lane` | int | yes | `0` = audio, `10` = video. Device typically sends `0` (server auto-routes video frames to lane 10) |
| `safe_seq` | uint64 | yes | Last `chunk_seq` the device received a `durable_ack` for. Server resumes from here. Set `0` on first connect |
| `free_heap` | uint32 | no | Device free heap bytes (diagnostic) |
| `free_psram` | uint32 | no | Device free PSRAM bytes (diagnostic) |
| `suppress_soft_ack` | bool | no | If `true`, server skips per-frame `soft_ack` messages. Recommended for bandwidth-constrained devices |
| `transport` | string | no | `""` = WS only. `"tcp"`, `"udp"`, or `"both"` = request dedicated data ports (server returns addresses + one-time token in RESUME) |

#### Step 2 — Server sends RESUME (JSON text frame)

```json
{
  "type": "resume",
  "watermark": 62756,
  "holding_key": "2f4e528812ab93cd...",
  "data_token": "",
  "tcp_addr": "",
  "udp_addr": ""
}
```

| Field | Type | Notes |
|-------|------|-------|
| `type` | string | Always `"resume"` |
| `watermark` | uint64 | Highest `chunk_seq` durably stored. Device should resume sending from `watermark + 1` |
| `holding_key` | string | 32-hex session key for this connection |
| `data_token` | string | One-time auth token for TCP/UDP transport (only if `transport` was requested) |
| `tcp_addr` | string | TCP listener address e.g. `":9461"` (only if transport requested) |
| `udp_addr` | string | UDP listener address e.g. `":9462"` (only if transport requested) |

#### Step 3 — Client sends binary frames

After RESUME, client sends **binary WebSocket messages**. Each message is exactly one v2 binary frame.

---

## 3. V2 Binary Frame Format

All multi-byte fields are **little-endian**.

```
Offset  Size  Field           Description
------  ----  -----           -----------
0       1     version         Always 2
1       4     crc32           CRC32-IEEE of bytes [5..end]
5       8     chunk_seq       Monotonic per-device sequence number (uint64)
13      8     root_at         Device timestamp in milliseconds since Unix epoch (int64)
21      8     relay_at        Relay timestamp in ms (int64). 0 if direct
29      1     media_type      0 = audio, 1 = video
30      1     codec           See codec table below
31      2     sample_rate     Audio: Hz (e.g. 16000). Video: width hint
33      1     channels        Audio: channel count (1=mono). Video: 0
34      2     duration_ms     Duration of this frame in milliseconds
36      4     live_ordinal    Monotonic frame counter (uint32) for live ordering
40      1     flags_byte      Bit 0: backfill (re-sent offline data)
                              Bit 1: has geo (8 more bytes follow)
41      4     geo_lat         (optional, only if flags bit 1) float32 latitude
45      4     geo_lng         (optional, only if flags bit 1) float32 longitude
41/49   N     data            Raw media payload
```

**Minimum header size:** 41 bytes (no geo).
**Maximum frame size:** 16 MB (16,777,216 bytes).

**CRC32 calculation:** IEEE CRC32 over all bytes from offset 5 to end of frame (everything after the CRC field itself).

### Codec Table

| Value | Name | Media | Notes |
|-------|------|-------|-------|
| 0 | opus | audio | Standard Opus, 160-sample frames, 16 kHz |
| 1 | opus_fs320 | audio | Opus 320-sample frames, 16 kHz |
| 2 | pcm16 | audio | Signed 16-bit PCM, 160-sample frames, 16 kHz |
| 3 | pcm8 | audio | Signed 16-bit PCM, 160-sample frames, 8 kHz |
| 4 | mulaw16 | audio | mu-law, 160-sample frames, 16 kHz |
| 5 | aac | audio | AAC, 160-sample frames, 16 kHz |
| 6 | lc3 | audio | LC3 (Bluetooth LE Audio), 160-sample frames, 16 kHz |
| 16 | h264 | video | H.264 Annex B NAL units |
| 17 | h265 | video | H.265 Annex B NAL units |
| 18 | mjpeg | video | Individual JPEG frames |

### Media Type Constants

| Value | Name |
|-------|------|
| 0 | audio |
| 1 | video |

### Lane Routing

The server routes frames to lanes based on `media_type`:
- `media_type=0` (audio) → lane 0
- `media_type=1` (video) → lane 10

The device connects on `lane=0` in HELLO. The server auto-claims lane 10 for video. Both lanes share the same WebSocket connection — the device sends audio and video interleaved on the same connection.

---

## 4. Server-to-Client Messages

All server messages are JSON **text** WebSocket frames with a `type` field.

### 4.1 soft_ack

Sent immediately after each binary frame is buffered in memory. Skipped if `suppress_soft_ack=true` in HELLO.

```json
{ "type": "soft_ack", "chunk_seq": 12345 }
```

### 4.2 durable_ack

Sent after a segment is flushed to GCS (persistent storage). Batched: delivered every 200ms, max 100 `chunk_seq` values per message. A single segment flush may produce multiple `durable_ack` messages.

```json
{ "type": "durable_ack", "safe": [12340, 12341, 12342, 12343] }
```

The device should track the highest `safe` value and pass it as `safe_seq` on reconnect.

### 4.3 error

Sent when usage limits are exceeded. The server closes the connection after sending this.

```json
{ "type": "error", "error": "limit_exceeded", "reason": "daily audio limit reached" }
```

### 4.4 Handshake errors (before RESUME)

If HELLO validation fails, the server sends a plain JSON error and closes:

```json
{ "error": "root_id required" }
{ "error": "lane_claim_failed", "detail": "..." }
{ "error": "limit_exceeded", "reason": "..." }
```

---

## 5. TCP Data Transport (Optional)

For devices that want lower overhead than WebSocket framing after the initial handshake.

### Connection

1. Connect to TCP port from `resume.tcp_addr` (default `:9461`)
2. Send auth: `[4 bytes: token_length, big-endian uint32] [token_bytes]`
   - `data_token` from RESUME, UTF-8 encoded
3. Send frames: `[4 bytes: frame_length, big-endian uint32] [v2 binary frame]`
   - Repeat for each frame

### Constraints

| Parameter | Value |
|-----------|-------|
| Max frame size | 256 KB |
| Token TTL | 5 minutes (must connect within 5 min of RESUME) |
| Read timeout | 60 seconds per frame |

---

## 6. UDP Data Transport (Optional)

Lowest latency. Best for small audio frames where occasional packet loss is acceptable.

### Protocol

**First datagram (auth):**
```
[1 byte: 0xFF magic] [32 bytes: token hex, ASCII] [v2 binary frame]
```

Registers the source IP:port → session mapping.

**Subsequent datagrams:**
```
[v2 binary frame]
```

Pure binary, zero overhead. Server authenticates by source IP:port.

**NAT rebind:** If the device's NAT mapping changes, re-send the token datagram to re-register.

### Constraints

| Parameter | Value |
|-----------|-------|
| Max datagram | 65,507 bytes (UDP max) |
| Token TTL | 5 minutes |

---

## 7. Connection Lifecycle & Keepalive

### Server Pings
- Server sends WebSocket PING every **30 seconds**
- Device must respond with PONG (most WebSocket libraries do this automatically)

### Timeouts
- **Read timeout:** 90 seconds. Reset on every received message and PONG. If no data for 90s, server closes.
- Device should send data or respond to pings within 90s to stay connected.

### Recommended Client Keepalive
- Send WebSocket PING every 15 seconds (keeps NAT mappings alive)
- Pong timeout: 10 seconds
- Disconnect after 2 missed pongs

### Reconnect Behavior
- On disconnect, reconnect with a new HELLO
- Set `safe_seq` to the highest `chunk_seq` from the last `durable_ack` received
- Server responds with `watermark` — resume sending from `watermark + 1`
- Server automatically closes any stale connection for the same `root_id`

### Segment Flush Triggers

Data is buffered in memory and flushed to persistent storage (GCS) when:
- Buffered data reaches **4 MB**, or
- Segment age reaches **5 minutes**

After flush, `durable_ack` messages are delivered within ~200ms.

---

## 8. Device Identity

| Field | Description | Example |
|-------|-------------|---------|
| `root_id` | Device serial number. Primary key for all media data | `OMI-G8D722N32RL2` |
| `uid` | Firebase user ID. Optional for direct device connections | `""` |
| `relay_id` | App instance relaying data. Empty for direct connections | `""` |

### RootType (in WAL, not in wire frame)
| Value | Name |
|-------|------|
| 0 | Wearable |
| 1 | PhoneMic |
| 2 | DesktopMic |

---

## 9. Rate Limits & Constraints

| Parameter | Value |
|-----------|-------|
| Session token TTL | 1 hour |
| Max WS message size | 16 MB + 4 KB |
| Max TCP frame size | 256 KB |
| Max UDP datagram | 65,507 bytes |
| WS read timeout | 90 seconds |
| Server ping interval | 30 seconds |
| Segment flush size | 4 MB |
| Segment flush age | 5 minutes |
| Durable ack batch interval | 200 ms |
| Durable ack max per message | 100 entries |
| Data token TTL (TCP/UDP) | 5 minutes |

Usage metering is per-device with limits enforced per-frame. Limits are checked from a cached in-memory flag (no DB hit on hot path), refreshed every 30 seconds.

---

## 10. Health Check

### GET /health

No auth required.

```json
{ "status": "ok", "version": "0.1.0", "service": "anandfactory-media" }
```

---

## 11. Typical Client Flow (C SDK)

```
1. POST /api/v1/services/sessions  →  get session_token + ws_stream URL
2. Connect WebSocket to ws_stream with Bearer session_token
3. Send HELLO JSON with root_id, lane=0, safe_seq, suppress_soft_ack=true
4. Receive RESUME JSON → note watermark
5. Loop:
   a. Encode audio/video frame
   b. Build v2 binary frame (41+ bytes, LE, CRC32)
   c. Send as binary WebSocket message
   d. Receive durable_ack messages → track highest safe value
   e. On disconnect: reconnect with safe_seq = highest durable_ack value
6. Respond to server PINGs (automatic in most WS libraries)
7. Before session expires (1 hour): request new session token
```

### chunk_seq Management

- `chunk_seq` is a monotonic per-device counter
- Device assigns `chunk_seq` to each frame before sending
- Persist the highest `durable_ack`'d `chunk_seq` to flash/NVS
- On reconnect, pass as `safe_seq` in HELLO
- Skip re-sending frames with `chunk_seq <= watermark` from RESUME

### Backfill

If the device has offline-buffered data, set `flags_byte` bit 0 (backfill) on those frames. The server treats them identically but marks them for downstream processing.

---

## 12. Endpoints Summary

### Authenticated (Bearer session_token)

| Method | Path | Description |
|--------|------|-------------|
| GET | `/stream` | WebSocket media ingest |
| GET | `/media/:root_id/entries` | Query stored entries |
| GET | `/media/:root_id/head` | Latest entry metadata |
| GET | `/media/:root_id/download` | Download media |
| GET | `/media/:root_id/stream` | HTTP streaming |
| POST | `/media/:root_id/upload` | HTTP file upload |
| POST | `/media/:root_id/shares` | Create share link |
| GET | `/media/:root_id/hls/playlist.m3u8` | HLS playlist |
| GET | `/status/:root_id` | Device status |
| GET | `/devices` | List devices |
| GET | `/health` | Health check (no auth) |
| GET | `/metrics` | Prometheus metrics (no auth) |

### Share Links (no auth — token in URL)

| Method | Path | Description |
|--------|------|-------------|
| GET | `/share/:token` | Share landing page |
| GET | `/share/:token/listen/:format` | Audio playback |
| GET | `/share/:token/view` | Video viewer |
| GET | `/share/:token/download/:format` | Download |
| GET | `/share/:token/playlist.m3u8` | HLS playlist |
| GET | `/share/:token/ll/part/:id` | LL-HLS partial segment |
