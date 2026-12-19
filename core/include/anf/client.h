#ifndef ANF_CLIENT_H
#define ANF_CLIENT_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#include "anf/protocol.h"
#include "anf/frame.h"
#include "anf/session.h"
#include "anf/hello.h"
#include "anf/ack.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ------------------------------------------------------------------ */
/*  Port — platform-specific transport the caller provides            */
/* ------------------------------------------------------------------ */

typedef enum {
    ANF_WS_EVENT_CONNECTED,
    ANF_WS_EVENT_DISCONNECTED,
    ANF_WS_EVENT_TEXT,
    ANF_WS_EVENT_BIN,
    ANF_WS_EVENT_ERROR,
    ANF_WS_EVENT_PING,
    ANF_WS_EVENT_PONG,
} anf_ws_event_t;

typedef void (*anf_ws_handler_t)(anf_ws_event_t event,
                                 uint8_t *data, size_t len,
                                 void *user_data);

typedef struct {
    /* WiFi (NULL if WiFi is managed externally, e.g. Zephyr) */
    int  (*wifi_connect)(const char *ssid, const char *pass,
                         uint32_t timeout_ms, void *ctx);
    bool (*wifi_is_connected)(void *ctx);
    void (*wifi_disconnect)(void *ctx);
    void (*wifi_set_sleep)(bool enable, void *ctx);

    /* HTTP — for session token request */
    int (*http_post)(const char *url, const char *auth_header,
                     const char *body, size_t body_len,
                     char *resp, size_t resp_size, void *ctx);

    /* WebSocket */
    int  (*ws_connect)(const char *host, uint16_t port,
                       const char *path, void *ctx);
    void (*ws_disconnect)(void *ctx);
    bool (*ws_is_connected)(void *ctx);
    bool (*ws_send_bin)(const uint8_t *data, size_t len, void *ctx);
    bool (*ws_send_txt)(const char *text, size_t len, void *ctx);
    void (*ws_loop)(void *ctx);
    void (*ws_set_handler)(anf_ws_handler_t handler, void *user_data,
                           void *ctx);
    void (*ws_set_heartbeat)(uint32_t ping_ms, uint32_t pong_timeout_ms,
                             uint8_t max_missed, void *ctx);

    /* Platform utilities */
    uint32_t (*millis)(void *ctx);
    void     (*delay_ms)(uint32_t ms, void *ctx);
    void     (*log)(const char *fmt, void *ctx, ...);
    void    *(*alloc)(size_t size, void *ctx);
    void     (*free)(void *ptr, void *ctx);
    uint32_t (*free_heap)(void *ctx);
    uint32_t (*free_psram)(void *ctx);

    void *ctx;
} anf_port_t;

/* ------------------------------------------------------------------ */
/*  Client state                                                      */
/* ------------------------------------------------------------------ */

typedef enum {
    ANF_STATE_IDLE = 0,
    ANF_STATE_WIFI_CONNECTING,
    ANF_STATE_WIFI_CONNECTED,
    ANF_STATE_SESSION_REQUESTING,
    ANF_STATE_WS_CONNECTING,
    ANF_STATE_HANDSHAKE,
    ANF_STATE_STREAMING,
    ANF_STATE_ERROR,
} anf_state_t;

typedef enum {
    ANF_EVENT_STATE_CHANGED,
    ANF_EVENT_CONNECTED,
    ANF_EVENT_DISCONNECTED,
    ANF_EVENT_SESSION_OK,
    ANF_EVENT_RESUME,
    ANF_EVENT_DURABLE_ACK,
    ANF_EVENT_ERROR,
} anf_event_type_t;

typedef struct anf_client anf_client_t;

typedef void (*anf_event_cb_t)(anf_client_t *client, anf_event_type_t event,
                               void *event_data, void *user_data);

/* ------------------------------------------------------------------ */
/*  Configuration                                                     */
/* ------------------------------------------------------------------ */

typedef struct {
    const char *device_serial;
    const char *org_token;
    const char *device_token;
    const char *wifi_ssid;
    const char *wifi_pass;
    const char *session_url;
    const char *ws_host;
    uint16_t    ws_port;
    bool        wifi_managed_externally;
    uint16_t    reconnect_interval_ms;
    uint8_t     wifi_reset_threshold;
} anf_client_config_t;

#define ANF_CLIENT_CONFIG_DEFAULTS { \
    .device_serial = NULL,           \
    .org_token = NULL,               \
    .device_token = NULL,            \
    .wifi_ssid = NULL,               \
    .wifi_pass = NULL,               \
    .session_url = NULL,             \
    .ws_host = NULL,                 \
    .ws_port = 443,                  \
    .wifi_managed_externally = false, \
    .reconnect_interval_ms = 15000,  \
    .wifi_reset_threshold = 3,       \
}

/* ------------------------------------------------------------------ */
/*  Client — opaque, allocated by caller                              */
/* ------------------------------------------------------------------ */

#define ANF_MAX_CRED_LEN  128
#define ANF_MAX_URL_LEN   256
#define ANF_MAX_HOST_LEN  128
#define ANF_MAX_FRAME_BUF (ANF_HEADER_GEO + 32768)

struct anf_client {
    anf_state_t  state;
    anf_port_t   port;

    char device_serial[ANF_MAX_CRED_LEN];
    char org_token[ANF_MAX_CRED_LEN];
    char device_token[ANF_MAX_CRED_LEN];
    char wifi_ssid[64];
    char wifi_pass[128];
    char session_url[ANF_MAX_URL_LEN];
    char ws_host[ANF_MAX_HOST_LEN];
    uint16_t ws_port;
    bool wifi_managed;

    char session_token[ANF_MAX_CRED_LEN];

    uint64_t chunk_seq;
    uint32_t live_ordinal;
    uint64_t safe_seq;

    uint32_t audio_sent;
    uint32_t video_sent;

    uint32_t last_reconnect_ms;
    uint32_t wifi_connect_start_ms;
    uint32_t last_stats_ms;
    uint16_t reconnect_interval_ms;
    uint8_t  ws_fail_count;
    uint8_t  wifi_reset_threshold;

    int64_t  epoch_offset_ms;

    uint8_t *frame_buf;
    size_t   frame_buf_size;

    anf_event_cb_t event_cb;
    void          *event_user_data;
};

/* ------------------------------------------------------------------ */
/*  API                                                               */
/* ------------------------------------------------------------------ */

void anf_client_init(anf_client_t *client, const anf_port_t *port);

void anf_client_configure(anf_client_t *client,
                          const anf_client_config_t *config);

void anf_client_set_callback(anf_client_t *client,
                             anf_event_cb_t cb, void *user_data);

int  anf_client_start(anf_client_t *client);
void anf_client_stop(anf_client_t *client);
void anf_client_loop(anf_client_t *client);

bool anf_client_send_audio(anf_client_t *client,
                           uint8_t *data, size_t len,
                           uint16_t sample_rate, uint8_t codec,
                           uint32_t duration_ms);

bool anf_client_send_video(anf_client_t *client,
                           uint8_t *data, size_t len,
                           uint8_t codec);

anf_state_t anf_client_get_state(const anf_client_t *client);
bool        anf_client_is_streaming(const anf_client_t *client);

const char *anf_state_name(anf_state_t state);

void anf_client_set_epoch(anf_client_t *client, int64_t unix_epoch_ms);

#ifdef __cplusplus
}
#endif

#endif
