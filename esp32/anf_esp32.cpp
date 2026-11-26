#include "anf_esp32.h"

#include <Arduino.h>
#include <WiFi.h>
#include <HTTPClient.h>
#include <WebSocketsClient.h>
#include <esp_heap_caps.h>
#include <lwip/sockets.h>

typedef struct {
    WebSocketsClient ws;
    WiFiClient       http_client;
    anf_ws_handler_t ws_handler;
    void            *ws_user_data;
} esp32_ctx_t;

static esp32_ctx_t g_ctx;

static void ws_event_bridge(WStype_t type, uint8_t *payload, size_t length)
{
    if (!g_ctx.ws_handler) return;

    anf_ws_event_t ev;
    switch (type) {
    case WStype_CONNECTED:    ev = ANF_WS_EVENT_CONNECTED; break;
    case WStype_DISCONNECTED: ev = ANF_WS_EVENT_DISCONNECTED; break;
    case WStype_TEXT:          ev = ANF_WS_EVENT_TEXT; break;
    case WStype_BIN:           ev = ANF_WS_EVENT_BIN; break;
    case WStype_ERROR:         ev = ANF_WS_EVENT_ERROR; break;
    case WStype_PING:          ev = ANF_WS_EVENT_PING; break;
    case WStype_PONG:          ev = ANF_WS_EVENT_PONG; break;
    default: return;
    }
    g_ctx.ws_handler(ev, payload, length, g_ctx.ws_user_data);
}

/* ---- WiFi ---- */

static int esp32_wifi_connect(const char *ssid, const char *pass,
                              uint32_t timeout_ms, void *ctx)
{
    (void)ctx; (void)timeout_ms;
    WiFi.mode(WIFI_STA);
    WiFi.begin(ssid, pass);
    return 0;
}

static bool esp32_wifi_is_connected(void *ctx)
{
    (void)ctx;
    return WiFi.status() == WL_CONNECTED;
}

static void esp32_wifi_disconnect(void *ctx)
{
    (void)ctx;
    WiFi.disconnect(true);
    WiFi.mode(WIFI_OFF);
}

static void esp32_wifi_set_sleep(bool enable, void *ctx)
{
    (void)ctx;
    WiFi.setSleep(enable);
}

/* ---- HTTP ---- */

static int esp32_http_post(const char *url, const char *auth,
                           const char *body, size_t body_len,
                           char *resp, size_t resp_size, void *ctx)
{
    (void)ctx;
    g_ctx.http_client.stop();
    g_ctx.http_client.setTimeout(5);

    HTTPClient http;
    http.begin(g_ctx.http_client, url);
    http.addHeader("Content-Type", "application/json");
    if (auth && auth[0])
        http.addHeader("Authorization", auth);
    http.setTimeout(5000);

    int code = http.POST((uint8_t *)body, body_len);

    if (code == 200 && resp && resp_size > 0) {
        String response = http.getString();
        size_t copy = response.length();
        if (copy >= resp_size) copy = resp_size - 1;
        memcpy(resp, response.c_str(), copy);
        resp[copy] = '\0';
    }

    http.end();
    return code;
}

/* ---- WebSocket ---- */

static int esp32_ws_connect(const char *host, uint16_t port,
                            const char *path, void *ctx)
{
    (void)ctx;
    g_ctx.ws.begin(host, port, path);
    g_ctx.ws.onEvent(ws_event_bridge);
    g_ctx.ws.setReconnectInterval(0);
    return 0;
}

static void esp32_ws_disconnect(void *ctx)
{
    (void)ctx;
    g_ctx.ws.disconnect();
}

static bool esp32_ws_is_connected(void *ctx)
{
    (void)ctx;
    return g_ctx.ws.isConnected();
}

static bool esp32_ws_send_bin(const uint8_t *data, size_t len, void *ctx)
{
    (void)ctx;
    return g_ctx.ws.sendBIN(data, len);
}

static bool esp32_ws_send_txt(const char *text, size_t len, void *ctx)
{
    (void)ctx;
    return g_ctx.ws.sendTXT((const uint8_t *)text, len);
}

static void esp32_ws_loop(void *ctx)
{
    (void)ctx;
    g_ctx.ws.loop();
}

static void esp32_ws_set_handler(anf_ws_handler_t handler, void *user_data,
                                 void *ctx)
{
    (void)ctx;
    g_ctx.ws_handler = handler;
    g_ctx.ws_user_data = user_data;
}

static void esp32_ws_set_heartbeat(uint32_t ping_ms, uint32_t pong_timeout_ms,
                                   uint8_t max_missed, void *ctx)
{
    (void)ctx;
    g_ctx.ws.enableHeartbeat(ping_ms, pong_timeout_ms, max_missed);
}

/* ---- Platform ---- */

static uint32_t esp32_millis(void *ctx)
{
    (void)ctx;
    return millis();
}

static void esp32_delay_ms(uint32_t ms, void *ctx)
{
    (void)ctx;
    delay(ms);
}

static void *esp32_alloc(size_t size, void *ctx)
{
    (void)ctx;
    void *p = ps_malloc(size);
    if (!p) p = malloc(size);
    return p;
}

static void esp32_free(void *ptr, void *ctx)
{
    (void)ctx;
    free(ptr);
}

static uint32_t esp32_free_heap(void *ctx)
{
    (void)ctx;
    return (uint32_t)esp_get_free_heap_size();
}

static uint32_t esp32_free_psram(void *ctx)
{
    (void)ctx;
    return (uint32_t)heap_caps_get_free_size(MALLOC_CAP_SPIRAM);
}

/* ---- Init ---- */

void anf_esp32_port_init(anf_port_t *port)
{
    memset(port, 0, sizeof(*port));
    g_ctx.ws_handler   = NULL;
    g_ctx.ws_user_data = NULL;

    port->wifi_connect      = esp32_wifi_connect;
    port->wifi_is_connected = esp32_wifi_is_connected;
    port->wifi_disconnect   = esp32_wifi_disconnect;
    port->wifi_set_sleep    = esp32_wifi_set_sleep;

    port->http_post         = esp32_http_post;

    port->ws_connect        = esp32_ws_connect;
    port->ws_disconnect     = esp32_ws_disconnect;
    port->ws_is_connected   = esp32_ws_is_connected;
    port->ws_send_bin       = esp32_ws_send_bin;
    port->ws_send_txt       = esp32_ws_send_txt;
    port->ws_loop           = esp32_ws_loop;
    port->ws_set_handler    = esp32_ws_set_handler;
    port->ws_set_heartbeat  = esp32_ws_set_heartbeat;

    port->millis            = esp32_millis;
    port->delay_ms          = esp32_delay_ms;
    port->alloc             = esp32_alloc;
    port->free              = esp32_free;
    port->free_heap         = esp32_free_heap;
    port->free_psram        = esp32_free_psram;

    port->ctx               = &g_ctx;
}
