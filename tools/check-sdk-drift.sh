#!/usr/bin/env bash
# Drift detection: anf-device-sdk ↔ anandfactory-sdk (Go platform)
# Compares API endpoints, frame format, codec constants, and WS paths.
set -euo pipefail

DEVICE_SDK="${1:-.local/anf-device-sdk}"
PLATFORM_SDK="${2:-.local/anandfactory-sdk}"
DRIFT=0

red()   { printf "\033[31m%s\033[0m\n" "$1"; }
green() { printf "\033[32m%s\033[0m\n" "$1"; }
dim()   { printf "\033[90m%s\033[0m\n" "$1"; }

check() {
    local label="$1" device_val="$2" platform_val="$3"
    if [ "$device_val" = "$platform_val" ]; then
        green "  ✓ $label"
    else
        red "  ✗ $label"
        dim "    device-sdk: $device_val"
        dim "    platform:   $platform_val"
        DRIFT=1
    fi
}

echo "═══ SDK Drift Check ═══"
echo ""

# ── 1. Frame format ──
echo "── Frame Wire Format ──"

# Frame version — extract the last number after '='
dev_ver=$(grep -m1 'frameVersion' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfFrameCodec.swift" 2>/dev/null | sed 's/.*= *//' | grep -oE '^[0-9]+')
plat_ver=$(grep -m1 'frameVersion' "$PLATFORM_SDK/stream/frame.go" 2>/dev/null | sed 's/.*= *//' | grep -oE '^[0-9]+')
check "Frame version" "$dev_ver" "$plat_ver"

# Min header size
dev_hdr=$(grep -m1 'headerMin' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfFrameCodec.swift" 2>/dev/null | sed 's/.*= *//' | grep -oE '^[0-9]+')
plat_hdr=$(grep -m1 'minHeaderSize' "$PLATFORM_SDK/stream/frame.go" 2>/dev/null | sed 's/.*= *//' | grep -oE '^[0-9]+')
check "Header size" "$dev_hdr" "$plat_hdr"

# Backfill flag
dev_bf=$(grep -m1 'flagBackfill' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfFrameCodec.swift" 2>/dev/null | grep -oE '0x[0-9a-fA-F]+' | head -1)
plat_bf=$(grep -m1 'FlagBackfill' "$PLATFORM_SDK/stream/frame.go" 2>/dev/null | grep -oE '0x[0-9a-fA-F]+' | head -1)
check "Backfill flag" "$dev_bf" "$plat_bf"

echo ""

# ── 2. Media/Codec constants ──
echo "── Media & Codec Constants ──"

# Extract from Go SDK — values after '='
val_after_eq() { sed 's/.*= *//' | grep -oE '^[0-9]+'; }

plat_audio=$(grep -m1 'MediaAudio' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)
plat_video=$(grep -m1 'MediaVideo' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)
plat_opus=$(grep -m1 'CodecOpus ' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)
plat_mjpeg=$(grep -m1 'CodecMJPEG' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)
plat_h264=$(grep -m1 'CodecH264 ' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)
plat_h265=$(grep -m1 'CodecH265' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)
plat_aac=$(grep -m1 'CodecAAC' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)
plat_lc3=$(grep -m1 'CodecLC3' "$PLATFORM_SDK/stream/frame.go" | val_after_eq)

# Extract from Swift SDK (AnfProtocol.swift has typed enums like "case audio = 0")
dev_audio=$(grep -m1 'case audio' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)
dev_video=$(grep -m1 'case video' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)
dev_opus=$(grep -m1 'case opus ' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)
dev_mjpeg=$(grep -m1 'case mjpeg' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)
dev_h264=$(grep -m1 'case h264' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)
dev_h265=$(grep -m1 'case h265' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)
dev_aac=$(grep -m1 'case aac' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)
dev_lc3=$(grep -m1 'case lc3' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfProtocol.swift" | val_after_eq)

check "MediaAudio"  "$dev_audio" "$plat_audio"
check "MediaVideo"  "$dev_video" "$plat_video"
check "CodecOpus"   "$dev_opus"  "$plat_opus"
check "CodecMJPEG"  "$dev_mjpeg" "$plat_mjpeg"
check "CodecH264"   "$dev_h264"  "$plat_h264"
check "CodecH265"   "$dev_h265"  "$plat_h265"
check "CodecAAC"    "$dev_aac"   "$plat_aac"
check "CodecLC3"    "$dev_lc3"   "$plat_lc3"

echo ""

# ── 3. API endpoints ──
echo "── API Endpoints ──"

extract_endpoints_swift() {
    grep -oE '"/api/v[0-9]+/[a-z/_]+"' "$1" | sort -u | tr -d '"'
}
extract_endpoints_go() {
    grep -oE '"/api/v[0-9]+/[a-z/_]+"' "$1" | sort -u | tr -d '"'
}

dev_endpoints=$(extract_endpoints_swift "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfDevice.swift")
plat_endpoints=$(extract_endpoints_go "$PLATFORM_SDK/device/device.go")

# Endpoints in platform but not device SDK
missing_in_device=""
for ep in $plat_endpoints; do
    if ! echo "$dev_endpoints" | grep -qF "$ep"; then
        missing_in_device="$missing_in_device $ep"
    fi
done

# Endpoints in device SDK but not platform
extra_in_device=""
for ep in $dev_endpoints; do
    if ! echo "$plat_endpoints" | grep -qF "$ep"; then
        extra_in_device="$extra_in_device $ep"
    fi
done

if [ -z "$missing_in_device" ]; then
    green "  ✓ All platform device/ endpoints covered"
else
    red "  ✗ Missing from anf-device-sdk:"
    for ep in $missing_in_device; do
        dim "    - $ep"
    done
    DRIFT=1
fi

if [ -n "$extra_in_device" ]; then
    dim "  ℹ Extra in anf-device-sdk (not in Go device/):"
    for ep in $extra_in_device; do
        dim "    + $ep"
    done
fi

echo ""

# ── 4. WebSocket path ──
echo "── WebSocket Ingest Path ──"

# Canonical path: /v1/vault/ingest/{rootID} — rootID in path for Caddy origin routing
dev_ws_has_rootid=$(grep -c 'vault/ingest.*rootId\|vault/ingest/.*root' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfDevice.swift" 2>/dev/null || true)
plat_ws_has_rootid=$(grep -c 'vault/ingest/.*rootID\|vault/ingest/.*root' "$PLATFORM_SDK/device/device.go" 2>/dev/null || true)
if [ "$dev_ws_has_rootid" = "0" ] && [ "$plat_ws_has_rootid" != "0" ]; then
    red "  ✗ WS path missing /{rootID} suffix"
    dim "    device-sdk: /v1/vault/ingest (no rootID in path)"
    dim "    platform:   /v1/vault/ingest/{rootID} (needed for Caddy uri_hash lb)"
    DRIFT=1
else
    green "  ✓ WS ingest path"
fi

echo ""

# ── 5. HELLO handshake fields ──
echo "── HELLO Handshake Fields ──"

# Go helloMsg fields: uid, root_id, relay_id, lane, safe_seq, suppress_soft_ack
plat_hello=$(grep -A10 'type helloMsg' "$PLATFORM_SDK/stream/conn.go" | grep -oE 'json:"[a-z_]+"' | sed 's/json:"//;s/"//' | sort | tr '\n' ',' | sed 's/,$//')
dim "  Platform HELLO: $plat_hello"
dim "  Device HELLO:   root_id, safe_seq, suppress_soft_ack"

for field in uid relay_id lane; do
    dev_has=$(grep -c "$field" "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfFrameCodec.swift" 2>/dev/null || true)
    if [ "$dev_has" = "0" ]; then
        red "  ✗ HELLO missing: $field"
        DRIFT=1
    else
        green "  ✓ HELLO has $field"
    fi
done

echo ""

# ── 6. API parity (Transcribe, Invoke, Export) ──
echo "── API Feature Parity ──"

# transcripts() queries existing transcripts; Transcribe() does live STT — different APIs
dev_has_transcribe=$(grep -c 'func.*transcribe\|services/transcribe' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfDevice.swift" 2>/dev/null || true)
plat_has_transcribe=$(grep -c 'func.*Transcribe' "$PLATFORM_SDK/device/device.go" || true)
if [ "$dev_has_transcribe" = "0" ] && [ "$plat_has_transcribe" != "0" ]; then
    red "  ✗ Transcribe API (live STT) — in platform, missing from device SDK"
    DRIFT=1
else
    green "  ✓ Transcribe API (live STT)"
fi

dev_has_invoke=$(grep -c 'func.*[Ii]nvoke\|services/invoke' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfDevice.swift" 2>/dev/null || true)
plat_has_invoke=$(grep -c 'func.*Invoke' "$PLATFORM_SDK/device/device.go" || true)
if [ "$dev_has_invoke" = "0" ] && [ "$plat_has_invoke" != "0" ]; then
    red "  ✗ Invoke API — in platform, missing from device SDK"
    DRIFT=1
else
    green "  ✓ Invoke API"
fi

dev_has_export=$(grep -c 'func.*[Ee]xport[CS]\|media.*export' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfDevice.swift" 2>/dev/null || true)
plat_has_export=$(grep -c 'ExportCreate' "$PLATFORM_SDK/device/device.go" || true)
if [ "$dev_has_export" = "0" ] && [ "$plat_has_export" != "0" ]; then
    red "  ✗ Export API — in platform, missing from device SDK"
    DRIFT=1
else
    green "  ✓ Export API"
fi

echo ""

# ── 7. Video frame validation ──
echo "── Video Frame Validation ──"

dev_has_validate=$(grep -c 'ValidateVideoFrame\|validateVideoFrame\|hasNALStartCode\|NAL.*start' "$DEVICE_SDK/swift/Sources/AnfDeviceSDK/AnfFrameCodec.swift" 2>/dev/null || true)
plat_has_validate=$(grep -c 'ValidateVideoFrame' "$PLATFORM_SDK/stream/frame.go" 2>/dev/null || true)
if [ "$dev_has_validate" = "0" ] && [ "$plat_has_validate" != "0" ]; then
    red "  ✗ ValidateVideoFrame — in platform, missing from device SDK"
    dim "    H264/H265 NAL start code + MJPEG SOI marker validation on Send()"
    DRIFT=1
else
    green "  ✓ ValidateVideoFrame"
fi

echo ""

# ── Summary ──
if [ "$DRIFT" = "0" ]; then
    green "═══ Zero drift ═══"
else
    red "═══ Drift detected — fix anf-device-sdk ═══"
fi

exit $DRIFT
