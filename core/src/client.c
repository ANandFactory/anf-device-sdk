#include "anf/client.h"
#include "anf/activate.h"
#include <string.h>
#include <stdio.h>
#include <stdlib.h>

#define WIFI_TIMEOUT_MS    10000
#define STATS_INTERVAL_MS  30000
#define MIN_RECONNECT_MS   5000

static void emit(anf_client_t *c, anf_event_type_t ev, void *data)
{
    if (c->event_cb)
        c->event_cb(c, ev, data, c->event_user_data);
}

static void set_state(anf_client_t *c, anf_state_t s)
{
    if (c->state == s) return;
    c->state = s;
    emit(c, ANF_EVENT_STATE_CHANGED, &s);
}

const char *anf_state_name(anf_state_t state)
{
    switch (state) {
    case ANF_STATE_IDLE:               return "IDLE";
    case ANF_STATE_WIFI_CONNECTING:    return "WIFI_CONNECTING";
    case ANF_STATE_WIFI_CONNECTED:     return "WIFI_CONNECTED";
    case ANF_STATE_SESSION_REQUESTING: return "SESSION_REQUESTING";
    case ANF_STATE_WS_CONNECTING:      return "WS_CONNECTING";
    case ANF_STATE_HANDSHAKE:          return "HANDSHAKE";
    case ANF_STATE_STREAMING:          return "STREAMING";
    case ANF_STATE_ERROR:              return "ERROR";
    default:                           return "UNKNOWN";
    }
}

/* ------------------------------------------------------------------ */
/*  Init / Configure                                                  */
/* ------------------------------------------------------------------ */

void anf_client_init(anf_client_t *c, const anf_port_t *port)
{
    memset(c, 0, sizeof(*c));
    c->port = *port;
    c->state = ANF_STATE_IDLE;
    c->reconnect_interval_ms = 15000;
    c->wifi_reset_threshold = 3;
}

void anf_client_configure(anf_client_t *c, const anf_client_config_t *cfg)
{
    if (cfg->device_serial)
        strncpy(c->device_serial, cfg->device_serial, sizeof(c->device_serial) - 1);
    if (cfg->org_token)
        strncpy(c->org_token, cfg->org_token, sizeof(c->org_token) - 1);
    if (cfg->device_token)
        strncpy(c->device_token, cfg->device_token, sizeof(c->device_token) - 1);
    if (cfg->wifi_ssid)
        strncpy(c->wifi_ssid, cfg->wifi_ssid, sizeof(c->wifi_ssid) - 1);
    if (cfg->wifi_pass)
        strncpy(c->wifi_pass, cfg->wifi_pass, sizeof(c->wifi_pass) - 1);
    if (cfg->session_url)
        strncpy(c->session_url, cfg->session_url, sizeof(c->session_url) - 1);
    if (cfg->ws_host)
        strncpy(c->ws_host, cfg->ws_host, sizeof(c->ws_host) - 1);
    if (cfg->ws_port)
        c->ws_port = cfg->ws_port;
    if (cfg->reconnect_interval_ms)
        c->reconnect_interval_ms = cfg->reconnect_interval_ms;
    if (cfg->wifi_reset_threshold)
        c->wifi_reset_threshold = cfg->wifi_reset_threshold;
    c->wifi_managed = cfg->wifi_managed_externally;
}

void anf_client_set_callback(anf_client_t *c, anf_event_cb_t cb, void *ud)
{
    c->event_cb = cb;
    c->event_user_data = ud;
}

/* ------------------------------------------------------------------ */
/*  Session token                                                     */
/* ------------------------------------------------------------------ */

static bool request_session(anf_client_t *c)
{
    set_state(c, ANF_STATE_SESSION_REQUESTING);

    char body[256];
    size_t body_len;
    char auth[256];

    if (c->device_token[0]) {
        body_len = anf_device_session_build_request(body, sizeof(body), "media");
        snprintf(auth, sizeof(auth), "Bearer %s", c->device_token);
    } else {
        body_len = anf_session_build_request(body, sizeof(body),
                                              c->device_serial, NULL);
        snprintf(auth, sizeof(auth), "Bearer %s", c->org_token);
    }
    if (body_len == 0) return false;

    char resp[1024];
    int code = c->port.http_post(c->session_url, auth, body, body_len,
                                  resp, sizeof(resp), c->port.ctx);
    if (code != 200) return false;

    anf_session_t session;
    if (!anf_session_parse_response(resp, strlen(resp), &session))
        return false;

    strncpy(c->session_token, session.token, sizeof(c->session_token) - 1);

    if (session.endpoint[0]) {
        const char *host = session.endpoint;
        if (strncmp(host, "https://", 8) == 0) host += 8;
        else if (strncmp(host, "http://", 7) == 0) host += 7;
        const char *colon = strchr(host, ':');
        const char *slash = strchr(host, '/');
        if (colon && (!slash || colon < slash)) {
            size_t hlen = (size_t)(colon - host);
            if (hlen < sizeof(c->ws_host)) {
                memcpy(c->ws_host, host, hlen);
                c->ws_host[hlen] = '\0';
            }
            c->ws_port = (uint16_t)atoi(colon + 1);
        } else {
            size_t hlen = slash ? (size_t)(slash - host) : strlen(host);
            if (hlen < sizeof(c->ws_host)) {
                memcpy(c->ws_host, host, hlen);
                c->ws_host[hlen] = '\0';
            }
            c->ws_port = (strstr(session.endpoint, "https://") == session.endpoint) ? 443 : 80;
        }
    }

    emit(c, ANF_EVENT_SESSION_OK, &session);
    return true;
}

/* ------------------------------------------------------------------ */
/*  WebSocket                                                         */
/* ------------------------------------------------------------------ */

static void send_hello(anf_client_t *c)
{
    anf_hello_params_t params = {0};
    params.root_id = c->device_serial;
    params.safe_seq = c->safe_seq;
    params.free_heap = c->port.free_heap ? c->port.free_heap(c->port.ctx) : 0;
    params.free_psram = c->port.free_psram ? c->port.free_psram(c->port.ctx) : 0;
    params.suppress_soft_ack = true;

    char hello[256];
    size_t n = anf_hello_build(hello, sizeof(hello), &params);
    if (n > 0)
        c->port.ws_send_txt(hello, n, c->port.ctx);

    set_state(c, ANF_STATE_HANDSHAKE);
}

static void handle_server_msg(anf_client_t *c, uint8_t *data, size_t len)
{
    anf_msg_type_t type = anf_msg_type((const char *)data, len);

    switch (type) {
    case ANF_MSG_RESUME: {
        anf_resume_t resume;
        if (anf_resume_parse((const char *)data, len, &resume)) {
            if (resume.watermark > 0 && resume.watermark > c->safe_seq)
                c->chunk_seq = resume.watermark + 1;
            c->audio_sent = 0;
            c->video_sent = 0;
            c->ws_fail_count = 0;
            set_state(c, ANF_STATE_STREAMING);
            emit(c, ANF_EVENT_RESUME, &resume);
        }
        break;
    }
    case ANF_MSG_DURABLE_ACK: {
        anf_durable_ack_t ack;
        if (anf_durable_ack_parse((const char *)data, len, &ack)) {
            for (size_t i = 0; i < ack.count; i++) {
                if (ack.seqs[i] > c->safe_seq)
                    c->safe_seq = ack.seqs[i];
            }
            emit(c, ANF_EVENT_DURABLE_ACK, &ack);
        }
        break;
    }
    case ANF_MSG_ERROR: {
        anf_error_msg_t err;
        if (anf_error_parse((const char *)data, len, &err)) {
            emit(c, ANF_EVENT_ERROR, &err);
            if (strcmp(err.error, "clock_not_synced") != 0)
                set_state(c, ANF_STATE_ERROR);
        } else {
            set_state(c, ANF_STATE_ERROR);
        }
        break;
    }
    case ANF_MSG_SOFT_ACK:
        break;
    default:
        break;
    }
}

static void ws_event_handler(anf_ws_event_t event,
                             uint8_t *data, size_t len,
                             void *user_data)
{
    anf_client_t *c = (anf_client_t *)user_data;

    switch (event) {
    case ANF_WS_EVENT_CONNECTED:
        send_hello(c);
        emit(c, ANF_EVENT_CONNECTED, NULL);
        break;
    case ANF_WS_EVENT_DISCONNECTED:
        if (c->state >= ANF_STATE_WS_CONNECTING)
            set_state(c, ANF_STATE_WIFI_CONNECTED);
        emit(c, ANF_EVENT_DISCONNECTED, NULL);
        break;
    case ANF_WS_EVENT_TEXT:
        handle_server_msg(c, data, len);
        break;
    case ANF_WS_EVENT_ERROR:
        set_state(c, ANF_STATE_ERROR);
        break;
    default:
        break;
    }
}

static void connect_ws(anf_client_t *c)
{
    char path[384];
    snprintf(path, sizeof(path), "/v1/vault/ingest?token=%s", c->session_token);

    set_state(c, ANF_STATE_WS_CONNECTING);

    c->port.ws_disconnect(c->port.ctx);
    if (c->port.delay_ms) c->port.delay_ms(200, c->port.ctx);

    c->port.ws_set_handler(ws_event_handler, c, c->port.ctx);
    c->port.ws_connect(c->ws_host, c->ws_port, path, c->port.ctx);

    if (c->port.ws_set_heartbeat)
        c->port.ws_set_heartbeat(ANF_CLIENT_PING_MS, ANF_CLIENT_PONG_TIMEOUT_MS,
                                  ANF_CLIENT_MAX_MISSED_PONG, c->port.ctx);
}

/* ------------------------------------------------------------------ */
/*  Start / Stop / Loop                                               */
/* ------------------------------------------------------------------ */

int anf_client_start(anf_client_t *c)
{
    if (c->device_serial[0] == '\0' || c->org_token[0] == '\0')
        return -1;
    if (c->state >= ANF_STATE_WIFI_CONNECTING)
        return 0;

    uint32_t now = c->port.millis(c->port.ctx);
    if (c->last_reconnect_ms > 0 && (now - c->last_reconnect_ms) < MIN_RECONNECT_MS)
        return -2;

    if (!c->frame_buf) {
        c->frame_buf_size = ANF_MAX_FRAME_BUF;
        c->frame_buf = (uint8_t *)c->port.alloc(c->frame_buf_size, c->port.ctx);
        if (!c->frame_buf) return -3;
    }

    if (c->wifi_managed) {
        set_state(c, ANF_STATE_WIFI_CONNECTED);
    } else {
        set_state(c, ANF_STATE_WIFI_CONNECTING);
        c->wifi_connect_start_ms = now;
        c->port.wifi_connect(c->wifi_ssid, c->wifi_pass, WIFI_TIMEOUT_MS, c->port.ctx);
    }
    return 0;
}

void anf_client_stop(anf_client_t *c)
{
    if (c->state >= ANF_STATE_WS_CONNECTING)
        c->port.ws_disconnect(c->port.ctx);

    if (!c->wifi_managed && c->port.wifi_disconnect)
        c->port.wifi_disconnect(c->port.ctx);

    c->audio_sent = 0;
    c->video_sent = 0;
    c->session_token[0] = '\0';
    set_state(c, ANF_STATE_IDLE);
}

void anf_client_loop(anf_client_t *c)
{
    uint32_t now = c->port.millis(c->port.ctx);

    switch (c->state) {
    case ANF_STATE_IDLE:
        break;

    case ANF_STATE_WIFI_CONNECTING:
        if (c->port.wifi_is_connected(c->port.ctx)) {
            if (c->port.wifi_set_sleep)
                c->port.wifi_set_sleep(false, c->port.ctx);
            set_state(c, ANF_STATE_WIFI_CONNECTED);
            if (request_session(c)) {
                if (c->port.delay_ms) c->port.delay_ms(500, c->port.ctx);
                connect_ws(c);
            } else {
                set_state(c, ANF_STATE_WIFI_CONNECTED);
                c->last_reconnect_ms = now;
            }
        } else if (now - c->wifi_connect_start_ms > WIFI_TIMEOUT_MS) {
            if (c->port.wifi_disconnect)
                c->port.wifi_disconnect(c->port.ctx);
            set_state(c, ANF_STATE_IDLE);
            c->last_reconnect_ms = now;
        }
        break;

    case ANF_STATE_WIFI_CONNECTED:
        if (!c->wifi_managed && !c->port.wifi_is_connected(c->port.ctx)) {
            set_state(c, ANF_STATE_IDLE);
            c->last_reconnect_ms = now;
            break;
        }
        if (c->session_token[0] == '\0' ||
            now - c->last_reconnect_ms > c->reconnect_interval_ms) {

            if (c->ws_fail_count >= c->wifi_reset_threshold) {
                c->ws_fail_count = 0;
                c->session_token[0] = '\0';
                if (!c->wifi_managed) {
                    c->port.wifi_disconnect(c->port.ctx);
                    if (c->port.delay_ms) c->port.delay_ms(2000, c->port.ctx);
                }
                set_state(c, ANF_STATE_IDLE);
                c->last_reconnect_ms = now;
            } else if (c->session_token[0] != '\0') {
                c->ws_fail_count++;
                c->last_reconnect_ms = now;
                connect_ws(c);
            } else {
                c->last_reconnect_ms = now;
                if (request_session(c)) {
                    connect_ws(c);
                } else {
                    set_state(c, ANF_STATE_IDLE);
                }
            }
        }
        break;

    case ANF_STATE_SESSION_REQUESTING:
        break;

    case ANF_STATE_WS_CONNECTING:
    case ANF_STATE_HANDSHAKE:
    case ANF_STATE_STREAMING:
        if (!c->wifi_managed && !c->port.wifi_is_connected(c->port.ctx)) {
            c->port.ws_disconnect(c->port.ctx);
            set_state(c, ANF_STATE_IDLE);
            c->last_reconnect_ms = now;
            break;
        }
        c->port.ws_loop(c->port.ctx);

        if (c->state == ANF_STATE_STREAMING &&
            now - c->last_stats_ms > STATS_INTERVAL_MS) {
            c->last_stats_ms = now;
        }
        break;

    case ANF_STATE_ERROR:
        c->port.ws_disconnect(c->port.ctx);
        set_state(c, ANF_STATE_IDLE);
        c->last_reconnect_ms = now;
        break;
    }
}

/* ------------------------------------------------------------------ */
/*  Send                                                              */
/* ------------------------------------------------------------------ */

bool anf_client_send_audio(anf_client_t *c,
                           uint8_t *data, size_t len,
                           uint16_t sample_rate, uint8_t codec,
                           uint32_t duration_ms)
{
    if (c->state != ANF_STATE_STREAMING || !c->frame_buf || len == 0)
        return false;

    anf_frame_header_t hdr = {0};
    hdr.chunk_seq    = c->chunk_seq;
    hdr.root_at      = (int64_t)c->port.millis(c->port.ctx) + c->epoch_offset_ms;
    hdr.media_type   = ANF_MEDIA_AUDIO;
    hdr.codec        = codec;
    hdr.sample_rate  = sample_rate;
    hdr.channels     = 1;
    hdr.duration_ms  = (uint16_t)duration_ms;
    hdr.live_ordinal = c->live_ordinal;

    size_t n = anf_frame_encode(c->frame_buf, c->frame_buf_size, &hdr, data, len);
    if (n == 0) return false;

    bool ok = c->port.ws_send_bin(c->frame_buf, n, c->port.ctx);
    if (ok) {
        c->chunk_seq++;
        c->live_ordinal++;
        c->audio_sent++;
    }
    return ok;
}

bool anf_client_send_video(anf_client_t *c,
                           uint8_t *data, size_t len,
                           uint8_t codec)
{
    if (c->state != ANF_STATE_STREAMING || !c->frame_buf || len == 0)
        return false;
    if (len + ANF_HEADER_GEO > c->frame_buf_size)
        return false;

    anf_frame_header_t hdr = {0};
    hdr.chunk_seq    = c->chunk_seq;
    hdr.root_at      = (int64_t)c->port.millis(c->port.ctx) + c->epoch_offset_ms;
    hdr.media_type   = ANF_MEDIA_VIDEO;
    hdr.codec        = codec;
    hdr.live_ordinal = c->live_ordinal;

    size_t n = anf_frame_encode(c->frame_buf, c->frame_buf_size, &hdr, data, len);
    if (n == 0) return false;

    bool ok = c->port.ws_send_bin(c->frame_buf, n, c->port.ctx);
    if (ok) {
        c->chunk_seq++;
        c->live_ordinal++;
        c->video_sent++;
    }
    return ok;
}

anf_state_t anf_client_get_state(const anf_client_t *c)
{
    return c->state;
}

bool anf_client_is_streaming(const anf_client_t *c)
{
    return c->state == ANF_STATE_STREAMING;
}

void anf_client_set_epoch(anf_client_t *c, int64_t unix_epoch_ms)
{
    c->epoch_offset_ms = unix_epoch_ms - (int64_t)c->port.millis(c->port.ctx);
}
