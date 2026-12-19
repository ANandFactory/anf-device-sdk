// Minimal ESP32 audio streaming example using AnandFactory Device SDK.
// Streams a 440Hz sine tone to the ANF platform over WiFi.
// Replace credentials and add your real mic/codec to build a product.

#include <Arduino.h>
#include <anf/client.h>
#include <anf_esp32.h>
#include <math.h>
#include <time.h>

static anf_client_t client;

// --- Configuration (replace with your values) ---
#define WIFI_SSID       "YourWiFi"
#define WIFI_PASS       "YourPassword"
#define DEVICE_SERIAL   "EXAMPLE-001"
#define ORG_TOKEN       "your-org-token-from-platform"
#define SESSION_URL     "https://platform.anandfactory.com/api/v1/devices/sessions"
#define WS_HOST         "platform.anandfactory.com"

// --- Event callback ---
static void on_event(anf_client_t *c, anf_event_type_t event,
                     void *event_data, void *user_data)
{
    (void)c; (void)user_data;
    switch (event) {
    case ANF_EVENT_STATE_CHANGED:
        Serial.printf("[anf] %s\n",
                      anf_state_name(*(anf_state_t *)event_data));
        break;
    case ANF_EVENT_RESUME: {
        anf_resume_t *r = (anf_resume_t *)event_data;
        Serial.printf("[anf] STREAMING — watermark=%llu\n",
                      (unsigned long long)r->watermark);
        break;
    }
    case ANF_EVENT_ERROR: {
        anf_error_msg_t *e = (anf_error_msg_t *)event_data;
        Serial.printf("[anf] Error: %s — %s\n", e->error, e->reason);
        break;
    }
    default: break;
    }
}

// --- Generate a 440Hz test tone (replace with real mic + opus encoder) ---
static uint8_t tone_buf[320];

static void generate_test_tone(uint32_t frame_num)
{
    for (int i = 0; i < 160; i++) {
        float t = (float)(frame_num * 160 + i) / 16000.0f;
        int16_t sample = (int16_t)(sinf(2.0f * M_PI * 440.0f * t) * 8000.0f);
        tone_buf[i * 2]     = sample & 0xFF;
        tone_buf[i * 2 + 1] = (sample >> 8) & 0xFF;
    }
}

// --- Main ---
void setup()
{
    Serial.begin(115200);
    delay(2000);
    Serial.println("ANF Device SDK — ESP32 Audio Example");

    // 1. Init client with ESP32 transport
    anf_port_t port;
    anf_esp32_port_init(&port);
    anf_client_init(&client, &port);
    anf_client_set_callback(&client, on_event, NULL);

    // 2. Configure credentials
    anf_client_config_t cfg = ANF_CLIENT_CONFIG_DEFAULTS;
    cfg.device_serial = DEVICE_SERIAL;
    cfg.org_token     = ORG_TOKEN;
    cfg.wifi_ssid     = WIFI_SSID;
    cfg.wifi_pass     = WIFI_PASS;
    cfg.session_url   = SESSION_URL;
    cfg.ws_host       = WS_HOST;
    cfg.ws_port       = 443;
    anf_client_configure(&client, &cfg);

    // 3. Sync time (frames need real timestamps)
    configTime(0, 0, "pool.ntp.org");
    struct tm tm;
    if (getLocalTime(&tm, 10000)) {
        struct timeval tv;
        gettimeofday(&tv, NULL);
        int64_t epoch_ms = (int64_t)tv.tv_sec * 1000 + tv.tv_usec / 1000;
        anf_client_set_epoch(&client, epoch_ms);
        Serial.printf("Time synced: %lld\n", (long long)epoch_ms);
    }

    // 4. Start — connects WiFi → gets session → opens WebSocket → HELLO
    anf_client_start(&client);
}

static uint32_t frame_num = 0;
static uint32_t last_send = 0;

void loop()
{
    // Drive the client state machine
    anf_client_loop(&client);

    // Send audio at 50 fps (20ms frames) when streaming
    if (anf_client_is_streaming(&client) && millis() - last_send >= 20) {
        last_send = millis();
        generate_test_tone(frame_num++);

        // In a real product: encode with Opus, then send.
        // Raw PCM is sent here as ANF_CODEC_PCM_S16LE for simplicity.
        anf_client_send_audio(&client, tone_buf, sizeof(tone_buf),
                              16000, ANF_CODEC_PCM_S16LE, 20);
    }
}
