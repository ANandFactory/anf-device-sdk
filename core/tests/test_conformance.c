#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#include "anf/frame.h"
#include "anf/session.h"
#include "anf/hello.h"
#include "anf/protocol.h"
#include "test_vectors.h"

static int tests_run = 0;
static int tests_passed = 0;

#define ASSERT(cond, msg) do { \
    tests_run++; \
    if (!(cond)) { \
        printf("FAIL: %s (line %d)\n", msg, __LINE__); \
    } else { \
        tests_passed++; \
    } \
} while(0)

static void test_crc32(void)
{
    uint32_t crc = anf_crc32(TV_CRC32_INPUT, TV_CRC32_INPUT_LEN);
    ASSERT(crc == TV_CRC32_EXPECTED,
           "CRC32('hello') should match expected value");
}

static void test_audio_frame_encode(void)
{
    uint8_t buf[256];
    anf_frame_header_t hdr = {0};
    hdr.chunk_seq    = TV_AUDIO_CHUNK_SEQ;
    hdr.root_at      = TV_AUDIO_ROOT_AT;
    hdr.relay_at     = TV_AUDIO_RELAY_AT;
    hdr.media_type   = TV_AUDIO_MEDIA_TYPE;
    hdr.codec        = TV_AUDIO_CODEC;
    hdr.sample_rate  = TV_AUDIO_SAMPLE_RATE;
    hdr.channels     = TV_AUDIO_CHANNELS;
    hdr.duration_ms  = TV_AUDIO_DURATION_MS;
    hdr.live_ordinal = TV_AUDIO_LIVE_ORDINAL;
    hdr.flags        = TV_AUDIO_FLAGS;

    size_t n = anf_frame_encode(buf, sizeof(buf), &hdr,
                                 TV_AUDIO_FRAME_INPUT,
                                 sizeof(TV_AUDIO_FRAME_INPUT));

    ASSERT(n == TV_AUDIO_FRAME_EXPECTED_LEN,
           "Audio frame length should be 49");
    ASSERT(buf[0] == ANF_FRAME_VERSION,
           "Frame version byte");
    ASSERT(buf[29] == ANF_MEDIA_AUDIO,
           "Media type byte = audio");
    ASSERT(buf[30] == ANF_CODEC_OPUS,
           "Codec byte = opus");

    /* Round-trip decode */
    anf_frame_header_t dec = {0};
    const uint8_t *data_ptr;
    size_t data_len;
    bool ok = anf_frame_decode(buf, n, &dec, &data_ptr, &data_len);
    ASSERT(ok, "Decode should succeed");
    ASSERT(dec.chunk_seq == TV_AUDIO_CHUNK_SEQ, "Decoded chunk_seq");
    ASSERT(dec.root_at == TV_AUDIO_ROOT_AT, "Decoded root_at");
    ASSERT(dec.media_type == ANF_MEDIA_AUDIO, "Decoded media_type");
    ASSERT(dec.codec == ANF_CODEC_OPUS, "Decoded codec");
    ASSERT(dec.sample_rate == TV_AUDIO_SAMPLE_RATE, "Decoded sample_rate");
    ASSERT(dec.duration_ms == TV_AUDIO_DURATION_MS, "Decoded duration_ms");
    ASSERT(dec.live_ordinal == TV_AUDIO_LIVE_ORDINAL, "Decoded live_ordinal");
    ASSERT(data_len == sizeof(TV_AUDIO_FRAME_INPUT), "Decoded payload length");
    ASSERT(memcmp(data_ptr, TV_AUDIO_FRAME_INPUT, data_len) == 0,
           "Decoded payload matches");
}

static void test_video_frame_encode(void)
{
    uint8_t buf[256];
    anf_frame_header_t hdr = {0};
    hdr.chunk_seq    = TV_VIDEO_CHUNK_SEQ;
    hdr.root_at      = TV_VIDEO_ROOT_AT;
    hdr.media_type   = TV_VIDEO_MEDIA_TYPE;
    hdr.codec        = TV_VIDEO_CODEC;
    hdr.live_ordinal = TV_VIDEO_LIVE_ORDINAL;

    size_t n = anf_frame_encode(buf, sizeof(buf), &hdr,
                                 TV_VIDEO_FRAME_INPUT,
                                 sizeof(TV_VIDEO_FRAME_INPUT));

    ASSERT(n == TV_VIDEO_FRAME_EXPECTED_LEN,
           "Video frame length should be 45");
    ASSERT(buf[29] == ANF_MEDIA_VIDEO, "Media type = video");
    ASSERT(buf[30] == ANF_CODEC_MJPEG, "Codec = mjpeg");
}

static void test_session_request(void)
{
    char buf[256];
    size_t n = anf_session_build_request(buf, sizeof(buf),
                                          TV_SESSION_SERIAL, NULL);
    ASSERT(n > 0, "Session request should produce output");
    ASSERT(strcmp(buf, TV_SESSION_REQUEST_EXPECTED) == 0,
           "Session request JSON matches expected");
}

static void test_hello_build(void)
{
    anf_hello_params_t params = {0};
    params.root_id = TV_HELLO_ROOT_ID;
    params.safe_seq = TV_HELLO_SAFE_SEQ;
    params.free_heap = TV_HELLO_HEAP;
    params.free_psram = TV_HELLO_PSRAM;
    params.suppress_soft_ack = true;

    char buf[512];
    size_t n = anf_hello_build(buf, sizeof(buf), &params);
    ASSERT(n > 0, "HELLO should produce output");
    ASSERT(strstr(buf, "\"root_id\":\"OMI-TEST123\"") != NULL,
           "HELLO contains root_id");
    ASSERT(strstr(buf, "\"safe_seq\":42") != NULL,
           "HELLO contains safe_seq");
    ASSERT(strstr(buf, "\"suppress_soft_ack\":true") != NULL,
           "HELLO contains suppress_soft_ack");
}

static void test_frame_crc_tamper(void)
{
    uint8_t buf[256];
    anf_frame_header_t hdr = {0};
    hdr.chunk_seq = 1;
    hdr.media_type = ANF_MEDIA_AUDIO;
    uint8_t payload[] = {0x01, 0x02};

    size_t n = anf_frame_encode(buf, sizeof(buf), &hdr, payload, 2);
    ASSERT(n > 0, "Encode for tamper test");

    buf[10] ^= 0xFF;

    anf_frame_header_t dec;
    const uint8_t *dp;
    size_t dl;
    bool ok = anf_frame_decode(buf, n, &dec, &dp, &dl);
    ASSERT(!ok, "Decode should fail after CRC tamper");
}

int main(void)
{
    printf("ANF SDK conformance tests\n");
    printf("=========================\n\n");

    test_crc32();
    test_audio_frame_encode();
    test_video_frame_encode();
    test_session_request();
    test_hello_build();
    test_frame_crc_tamper();

    printf("\n%d/%d tests passed\n", tests_passed, tests_run);
    return (tests_passed == tests_run) ? 0 : 1;
}
