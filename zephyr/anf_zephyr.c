/*
 * ANF Device SDK — Zephyr RTOS port stub
 *
 * Wire up: Zephyr net_mgmt (WiFi), HTTP client, WebSocket client.
 * This file compiles but all transport functions return error / false
 * until a real Zephyr board is available to implement against.
 */

#include "anf_zephyr.h"
#include <string.h>

#ifdef CONFIG_SOC_SERIES_NRF53X

#include <zephyr/kernel.h>
#include <zephyr/net/net_mgmt.h>
#include <zephyr/net/wifi_mgmt.h>

static int zephyr_wifi_connect(const char *ssid, const char *pass,
                               uint32_t timeout_ms, void *ctx)
{
    (void)ctx; (void)ssid; (void)pass; (void)timeout_ms;
    /* TODO: net_mgmt(NET_REQUEST_WIFI_CONNECT, ...) */
    return -1;
}

static bool zephyr_wifi_is_connected(void *ctx)
{
    (void)ctx;
    return false;
}

static void zephyr_wifi_disconnect(void *ctx)
{
    (void)ctx;
}

static int zephyr_http_post(const char *url, const char *auth,
                            const char *body, size_t body_len,
                            char *resp, size_t resp_size, void *ctx)
{
    (void)ctx; (void)url; (void)auth; (void)body; (void)body_len;
    (void)resp; (void)resp_size;
    return -1;
}

static int zephyr_ws_connect(const char *host, uint16_t port,
                             const char *path, void *ctx)
{
    (void)ctx; (void)host; (void)port; (void)path;
    return -1;
}

static void zephyr_ws_disconnect(void *ctx) { (void)ctx; }
static bool zephyr_ws_is_connected(void *ctx) { (void)ctx; return false; }
static bool zephyr_ws_send_bin(const uint8_t *d, size_t l, void *ctx) { (void)ctx; (void)d; (void)l; return false; }
static bool zephyr_ws_send_txt(const char *t, size_t l, void *ctx) { (void)ctx; (void)t; (void)l; return false; }
static void zephyr_ws_loop(void *ctx) { (void)ctx; }
static void zephyr_ws_set_handler(anf_ws_handler_t h, void *ud, void *ctx) { (void)ctx; (void)h; (void)ud; }

static uint32_t zephyr_millis(void *ctx)
{
    (void)ctx;
    return (uint32_t)(k_uptime_get() & 0xFFFFFFFF);
}

static void zephyr_delay_ms(uint32_t ms, void *ctx)
{
    (void)ctx;
    k_msleep((int32_t)ms);
}

static void *zephyr_alloc(size_t size, void *ctx)
{
    (void)ctx;
    return k_malloc(size);
}

static void zephyr_free(void *ptr, void *ctx)
{
    (void)ctx;
    k_free(ptr);
}

static uint32_t zephyr_free_heap(void *ctx) { (void)ctx; return 0; }
static uint32_t zephyr_free_psram(void *ctx) { (void)ctx; return 0; }

void anf_zephyr_port_init(anf_port_t *port)
{
    memset(port, 0, sizeof(*port));

    port->wifi_connect      = zephyr_wifi_connect;
    port->wifi_is_connected = zephyr_wifi_is_connected;
    port->wifi_disconnect   = zephyr_wifi_disconnect;

    port->http_post         = zephyr_http_post;

    port->ws_connect        = zephyr_ws_connect;
    port->ws_disconnect     = zephyr_ws_disconnect;
    port->ws_is_connected   = zephyr_ws_is_connected;
    port->ws_send_bin       = zephyr_ws_send_bin;
    port->ws_send_txt       = zephyr_ws_send_txt;
    port->ws_loop           = zephyr_ws_loop;
    port->ws_set_handler    = zephyr_ws_set_handler;

    port->millis            = zephyr_millis;
    port->delay_ms          = zephyr_delay_ms;
    port->alloc             = zephyr_alloc;
    port->free              = zephyr_free;
    port->free_heap         = zephyr_free_heap;
    port->free_psram        = zephyr_free_psram;
}

#endif /* CONFIG_SOC_SERIES_NRF53X */
