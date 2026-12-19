// Transport port template for adding a new MCU platform.
// Implement these callbacks for your chip's WiFi/HTTP/WebSocket stack.
// See esp32/anf_esp32.cpp and zephyr/anf_zephyr.c for working implementations.

#include <anf/client.h>

// --- WiFi (skip if your platform manages WiFi externally) ---

static int my_wifi_connect(const char *ssid, const char *pass,
                           uint32_t timeout_ms, void *ctx)
{
    // Connect to WiFi. Return 0 on success, -1 on failure.
    // Set wifi_managed_externally=true in config to skip these callbacks.
    return -1; // TODO
}

static bool my_wifi_is_connected(void *ctx)
{
    return false; // TODO
}

static void my_wifi_disconnect(void *ctx)
{
    // TODO
}

// --- HTTP (one POST to get a session token) ---

static int my_http_post(const char *url, const char *auth_header,
                        const char *body, size_t body_len,
                        char *resp, size_t resp_size, void *ctx)
{
    // POST body to url with Authorization header.
    // Write response JSON into resp. Return HTTP status code (200 = ok).
    return -1; // TODO
}

// --- WebSocket (persistent connection for streaming) ---

static int my_ws_connect(const char *host, uint16_t port,
                         const char *path, void *ctx)
{
    // Open wss://host:port/path. Return 0 on success.
    return -1; // TODO
}

static void my_ws_disconnect(void *ctx)
{
    // TODO
}

static bool my_ws_is_connected(void *ctx)
{
    return false; // TODO
}

static bool my_ws_send_bin(const uint8_t *data, size_t len, void *ctx)
{
    // Send binary WebSocket frame (audio/video data). Return true on success.
    return false; // TODO
}

static bool my_ws_send_txt(const char *text, size_t len, void *ctx)
{
    // Send text WebSocket frame (HELLO/RESUME handshake). Return true on success.
    return false; // TODO
}

static void my_ws_loop(void *ctx)
{
    // Poll for incoming WebSocket messages. Call the handler set by ws_set_handler
    // for each received message (ANF_WS_EVENT_TEXT for server acks/errors,
    // ANF_WS_EVENT_DISCONNECTED on close).
    // TODO
}

static anf_ws_handler_t ws_handler = NULL;
static void *ws_user_data = NULL;

static void my_ws_set_handler(anf_ws_handler_t handler, void *user_data,
                              void *ctx)
{
    ws_handler = handler;
    ws_user_data = user_data;
}

static void my_ws_set_heartbeat(uint32_t ping_ms, uint32_t pong_timeout_ms,
                                uint8_t max_missed, void *ctx)
{
    // Configure WebSocket ping/pong keepalive. Optional but recommended.
    // TODO
}

// --- Utilities ---

static uint32_t my_millis(void *ctx)
{
    return 0; // TODO: return ms since boot
}

static void my_delay_ms(uint32_t ms, void *ctx)
{
    // TODO: sleep for ms
}

// --- Init ---

void my_platform_port_init(anf_port_t *port)
{
    memset(port, 0, sizeof(*port));

    port->wifi_connect      = my_wifi_connect;
    port->wifi_is_connected = my_wifi_is_connected;
    port->wifi_disconnect   = my_wifi_disconnect;

    port->http_post         = my_http_post;

    port->ws_connect        = my_ws_connect;
    port->ws_disconnect     = my_ws_disconnect;
    port->ws_is_connected   = my_ws_is_connected;
    port->ws_send_bin       = my_ws_send_bin;
    port->ws_send_txt       = my_ws_send_txt;
    port->ws_loop           = my_ws_loop;
    port->ws_set_handler    = my_ws_set_handler;
    port->ws_set_heartbeat  = my_ws_set_heartbeat;

    port->millis            = my_millis;
    port->delay_ms          = my_delay_ms;
}
