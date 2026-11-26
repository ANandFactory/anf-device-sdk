#ifndef ANF_TEST_VECTORS_H
#define ANF_TEST_VECTORS_H

/*
 * Golden byte vectors for protocol conformance.
 *
 * Every platform (C, Swift, Kotlin, TypeScript) must produce identical
 * output for these inputs. When the protocol changes, update these
 * vectors FIRST — CI breaks on any platform that's out of sync.
 */

#include <stdint.h>
#include <stddef.h>

/* --- Frame encode: audio, Opus, 16kHz, 60ms, no geo --- */

static const uint8_t TV_AUDIO_FRAME_INPUT[] = {
    0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02, 0x03, 0x04
};

/* Header fields for TV_AUDIO_FRAME */
#define TV_AUDIO_CHUNK_SEQ     42
#define TV_AUDIO_ROOT_AT       1000000
#define TV_AUDIO_RELAY_AT      0
#define TV_AUDIO_MEDIA_TYPE    0   /* ANF_MEDIA_AUDIO */
#define TV_AUDIO_CODEC         0   /* ANF_CODEC_OPUS */
#define TV_AUDIO_SAMPLE_RATE   16000
#define TV_AUDIO_CHANNELS      1
#define TV_AUDIO_DURATION_MS   60
#define TV_AUDIO_LIVE_ORDINAL  7
#define TV_AUDIO_FLAGS         0

/* Expected encoded frame (41 header + 8 payload = 49 bytes) */
static const size_t TV_AUDIO_FRAME_EXPECTED_LEN = 49;

/* --- Frame encode: video, MJPEG, no geo --- */

static const uint8_t TV_VIDEO_FRAME_INPUT[] = {
    0xFF, 0xD8, 0xFF, 0xE0
};

#define TV_VIDEO_CHUNK_SEQ     100
#define TV_VIDEO_ROOT_AT       2000000
#define TV_VIDEO_MEDIA_TYPE    1   /* ANF_MEDIA_VIDEO */
#define TV_VIDEO_CODEC         18  /* ANF_CODEC_MJPEG */
#define TV_VIDEO_LIVE_ORDINAL  50

static const size_t TV_VIDEO_FRAME_EXPECTED_LEN = 45;

/* --- Session request JSON --- */

#define TV_SESSION_SERIAL "OMI-TEST123"
static const char TV_SESSION_REQUEST_EXPECTED[] =
    "{\"service\":\"media\",\"device_serial\":\"OMI-TEST123\"}";

/* --- HELLO JSON --- */

#define TV_HELLO_ROOT_ID  "OMI-TEST123"
#define TV_HELLO_SAFE_SEQ 42
#define TV_HELLO_HEAP     65536
#define TV_HELLO_PSRAM    4194304

/* --- CRC32 --- */

static const uint8_t TV_CRC32_INPUT[] = "hello";
#define TV_CRC32_INPUT_LEN  5
#define TV_CRC32_EXPECTED   0x3610A686

#endif
