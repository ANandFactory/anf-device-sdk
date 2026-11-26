#include <stdio.h>
#include <string.h>
#include <assert.h>
#include <stdlib.h>
#include "anf/anf.h"

static int tests_run = 0;
static int tests_passed = 0;

#define TEST(name) do { \
    tests_run++; \
    printf("  %-50s", name); \
    } while(0)

#define PASS() do { tests_passed++; printf("PASS\n"); } while(0)
#define FAIL(msg) do { printf("FAIL: %s\n", msg); } while(0)

static void test_crc32_known(void)
{
    TEST("crc32: known vector");
    const uint8_t data[] = "123456789";
    uint32_t crc = anf_crc32(data, 9);
    if (crc == 0xCBF43926) PASS();
    else { char m[64]; snprintf(m, sizeof(m), "got 0x%08X", crc); FAIL(m); }
}

static void test_crc32_empty(void)
{
    TEST("crc32: empty input");
    uint32_t crc = anf_crc32(NULL, 0);
    if (crc == 0x00000000) PASS();
    else FAIL("non-zero for empty");
}

static void test_frame_roundtrip(void)
{
    TEST("frame: encode/decode roundtrip");

    anf_frame_header_t hdr = {
        .chunk_seq = 12345,
        .root_at = 1732600000000LL,
        .relay_at = 0,
        .media_type = ANF_MEDIA_AUDIO,
        .codec = ANF_CODEC_OPUS_FS320,
        .sample_rate = 16000,
        .channels = 1,
        .duration_ms = 20,
        .live_ordinal = 42,
        .flags = 0,
    };

    uint8_t payload[] = {0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02, 0x03, 0x04};
    uint8_t buf[256];

    size_t n = anf_frame_encode(buf, sizeof(buf), &hdr, payload, sizeof(payload));
    if (n != ANF_HEADER_MIN + sizeof(payload)) { FAIL("wrong size"); return; }

    anf_frame_header_t dec;
    const uint8_t *dp;
    size_t dl;
    if (!anf_frame_decode(buf, n, &dec, &dp, &dl)) { FAIL("decode failed"); return; }

    if (dec.chunk_seq != 12345) { FAIL("chunk_seq"); return; }
    if (dec.root_at != 1732600000000LL) { FAIL("root_at"); return; }
    if (dec.media_type != ANF_MEDIA_AUDIO) { FAIL("media_type"); return; }
    if (dec.codec != ANF_CODEC_OPUS_FS320) { FAIL("codec"); return; }
    if (dec.sample_rate != 16000) { FAIL("sample_rate"); return; }
    if (dec.channels != 1) { FAIL("channels"); return; }
    if (dec.duration_ms != 20) { FAIL("duration_ms"); return; }
    if (dec.live_ordinal != 42) { FAIL("live_ordinal"); return; }
    if (dl != sizeof(payload)) { FAIL("data_len"); return; }
    if (memcmp(dp, payload, dl) != 0) { FAIL("payload mismatch"); return; }

    PASS();
}

static void test_frame_geo(void)
{
    TEST("frame: geo flag roundtrip");

    anf_frame_header_t hdr = {
        .chunk_seq = 99,
        .root_at = 1000000,
        .media_type = ANF_MEDIA_VIDEO,
        .codec = ANF_CODEC_MJPEG,
        .sample_rate = 640,
        .channels = 0,
        .duration_ms = 333,
        .live_ordinal = 1,
        .flags = ANF_FLAG_HAS_GEO,
        .geo_lat = 37.7749f,
        .geo_lng = -122.4194f,
    };

    uint8_t payload[] = {0xFF, 0xD8, 0xFF};
    uint8_t buf[256];

    size_t n = anf_frame_encode(buf, sizeof(buf), &hdr, payload, sizeof(payload));
    if (n != ANF_HEADER_GEO + sizeof(payload)) { FAIL("wrong size"); return; }

    anf_frame_header_t dec;
    const uint8_t *dp;
    size_t dl;
    if (!anf_frame_decode(buf, n, &dec, &dp, &dl)) { FAIL("decode failed"); return; }

    if (!(dec.flags & ANF_FLAG_HAS_GEO)) { FAIL("geo flag missing"); return; }
    float lat_diff = dec.geo_lat - 37.7749f;
    if (lat_diff < -0.001f || lat_diff > 0.001f) { FAIL("geo_lat"); return; }
    float lng_diff = dec.geo_lng - (-122.4194f);
    if (lng_diff < -0.001f || lng_diff > 0.001f) { FAIL("geo_lng"); return; }

    PASS();
}

static void test_frame_bad_crc(void)
{
    TEST("frame: reject bad CRC");

    anf_frame_header_t hdr = {
        .chunk_seq = 1,
        .media_type = ANF_MEDIA_AUDIO,
        .codec = ANF_CODEC_OPUS_FS320,
    };
    uint8_t payload[] = {0x00};
    uint8_t buf[256];

    size_t n = anf_frame_encode(buf, sizeof(buf), &hdr, payload, 1);
    buf[10] ^= 0xFF;

    anf_frame_header_t dec;
    const uint8_t *dp;
    size_t dl;
    if (anf_frame_decode(buf, n, &dec, &dp, &dl))
        FAIL("should have rejected");
    else
        PASS();
}

static void test_frame_truncated(void)
{
    TEST("frame: reject truncated");

    uint8_t buf[20] = {ANF_FRAME_VERSION};
    anf_frame_header_t dec;
    const uint8_t *dp;
    size_t dl;
    if (anf_frame_decode(buf, 20, &dec, &dp, &dl))
        FAIL("should have rejected");
    else
        PASS();
}

static void test_session_build_request(void)
{
    TEST("session: build request with serial");

    char buf[256];
    size_t n = anf_session_build_request(buf, sizeof(buf),
                                          "OMI-G8D722N32RL2", NULL);
    if (n == 0) { FAIL("returned 0"); return; }
    if (!strstr(buf, "\"device_serial\":\"OMI-G8D722N32RL2\""))
        { FAIL("missing serial"); return; }
    if (!strstr(buf, "\"service\":\"media\""))
        { FAIL("missing service"); return; }
    PASS();
}

static void test_session_parse_response(void)
{
    TEST("session: parse response");

    const char *json =
        "{\"service\":\"media\","
        "\"session_token\":\"anf_sess_abc123\","
        "\"ws_stream\":\"wss://media.anandfactory.com/stream\","
        "\"media_endpoint\":\"https://media.anandfactory.com\","
        "\"device\":{\"id\":\"dev-uuid\",\"serial\":\"OMI-TEST\"}}";

    anf_session_t s;
    if (!anf_session_parse_response(json, strlen(json), &s))
        { FAIL("parse failed"); return; }
    if (strcmp(s.token, "anf_sess_abc123") != 0)
        { FAIL("token"); return; }
    if (strcmp(s.ws_stream, "wss://media.anandfactory.com/stream") != 0)
        { FAIL("ws_stream"); return; }
    PASS();
}

static void test_hello_build(void)
{
    TEST("hello: build JSON");

    anf_hello_params_t p = {
        .root_id = "OMI-TEST123",
        .safe_seq = 62756,
        .free_heap = 100000,
        .free_psram = 200000,
        .suppress_soft_ack = true,
    };

    char buf[512];
    size_t n = anf_hello_build(buf, sizeof(buf), &p);
    if (n == 0) { FAIL("returned 0"); return; }
    if (!strstr(buf, "\"root_id\":\"OMI-TEST123\""))
        { FAIL("missing root_id"); return; }
    if (!strstr(buf, "\"safe_seq\":62756"))
        { FAIL("missing safe_seq"); return; }
    if (!strstr(buf, "\"suppress_soft_ack\":true"))
        { FAIL("missing suppress_soft_ack"); return; }
    PASS();
}

static void test_resume_parse(void)
{
    TEST("resume: parse JSON");

    const char *json =
        "{\"type\":\"resume\","
        "\"watermark\":62756,"
        "\"holding_key\":\"2f4e528812ab93cd\","
        "\"data_token\":\"\","
        "\"tcp_addr\":\"\","
        "\"udp_addr\":\"\"}";

    anf_resume_t r;
    if (!anf_resume_parse(json, strlen(json), &r))
        { FAIL("parse failed"); return; }
    if (r.watermark != 62756)
        { FAIL("watermark"); return; }
    if (strcmp(r.holding_key, "2f4e528812ab93cd") != 0)
        { FAIL("holding_key"); return; }
    PASS();
}

static void test_durable_ack_parse(void)
{
    TEST("durable_ack: parse JSON");

    const char *json =
        "{\"type\":\"durable_ack\",\"safe\":[100,101,102,103]}";

    anf_durable_ack_t ack;
    if (!anf_durable_ack_parse(json, strlen(json), &ack))
        { FAIL("parse failed"); return; }
    if (ack.count != 4)
        { char m[32]; snprintf(m, sizeof(m), "count=%zu", ack.count); FAIL(m); return; }
    if (ack.seqs[0] != 100 || ack.seqs[3] != 103)
        { FAIL("seq values"); return; }
    PASS();
}

static void test_msg_type(void)
{
    TEST("msg_type: dispatch");

    const char *resume = "{\"type\":\"resume\",\"watermark\":0}";
    const char *soft   = "{\"type\":\"soft_ack\",\"chunk_seq\":1}";
    const char *dur    = "{\"type\":\"durable_ack\",\"safe\":[]}";
    const char *err    = "{\"type\":\"error\",\"error\":\"limit_exceeded\"}";
    const char *bare   = "{\"error\":\"root_id required\"}";

    if (anf_msg_type(resume, strlen(resume)) != ANF_MSG_RESUME)
        { FAIL("resume"); return; }
    if (anf_msg_type(soft, strlen(soft)) != ANF_MSG_SOFT_ACK)
        { FAIL("soft_ack"); return; }
    if (anf_msg_type(dur, strlen(dur)) != ANF_MSG_DURABLE_ACK)
        { FAIL("durable_ack"); return; }
    if (anf_msg_type(err, strlen(err)) != ANF_MSG_ERROR)
        { FAIL("error"); return; }
    if (anf_msg_type(bare, strlen(bare)) != ANF_MSG_ERROR)
        { FAIL("bare error"); return; }
    PASS();
}

static void test_error_parse(void)
{
    TEST("error: parse JSON");

    const char *json =
        "{\"type\":\"error\",\"error\":\"limit_exceeded\","
        "\"reason\":\"daily audio limit reached\"}";

    anf_error_msg_t err;
    if (!anf_error_parse(json, strlen(json), &err))
        { FAIL("parse failed"); return; }
    if (strcmp(err.error, "limit_exceeded") != 0)
        { FAIL("error field"); return; }
    if (strcmp(err.reason, "daily audio limit reached") != 0)
        { FAIL("reason field"); return; }
    PASS();
}

int main(void)
{
    printf("anf-device-sdk tests\n");
    printf("====================\n\n");

    test_crc32_known();
    test_crc32_empty();
    test_frame_roundtrip();
    test_frame_geo();
    test_frame_bad_crc();
    test_frame_truncated();
    test_session_build_request();
    test_session_parse_response();
    test_hello_build();
    test_resume_parse();
    test_durable_ack_parse();
    test_msg_type();
    test_error_parse();

    printf("\n%d/%d tests passed\n", tests_passed, tests_run);
    return (tests_passed == tests_run) ? 0 : 1;
}
