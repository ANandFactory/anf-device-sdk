#include "anf/activate.h"
#include "json_util.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

size_t anf_activate_build_request(char *buf, size_t buf_size,
                                  const char *serial,
                                  const char *activation_code)
{
    if (!serial || !serial[0])
        return 0;

    int n;
    if (activation_code && activation_code[0]) {
        n = snprintf(buf, buf_size,
                     "{\"serial\":\"%s\",\"activation_code\":\"%s\"}",
                     serial, activation_code);
    } else {
        n = snprintf(buf, buf_size,
                     "{\"serial\":\"%s\"}", serial);
    }
    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}

bool anf_activate_parse_response(const char *json, size_t json_len,
                                 anf_activate_result_t *result)
{
    memset(result, 0, sizeof(*result));

    if (anf_json_get_str(json, json_len, "device_token",
                         result->device_token, sizeof(result->device_token)) < 0)
        return false;

    anf_json_get_str(json, json_len, "recovery_key",
                     result->recovery_key, sizeof(result->recovery_key));

    const char *dev = anf_json_find_key(json, json_len, "device");
    if (dev) {
        const char *obj = dev;
        while (*obj && *obj != '{') obj++;
        if (*obj == '{') {
            int depth = 1;
            const char *end = obj + 1;
            while (*end && depth > 0) {
                if (*end == '{') depth++;
                else if (*end == '}') depth--;
                end++;
            }
            size_t dev_len = (size_t)(end - obj);
            anf_json_get_str(obj, dev_len, "id",
                             result->device_id, sizeof(result->device_id));
            anf_json_get_str(obj, dev_len, "serial",
                             result->serial, sizeof(result->serial));
            anf_json_get_str(obj, dev_len, "product_id",
                             result->product_id, sizeof(result->product_id));
            anf_json_get_str(obj, dev_len, "status",
                             result->status, sizeof(result->status));
        }
    }

    return true;
}

size_t anf_recover_build_request(char *buf, size_t buf_size,
                                 const char *serial,
                                 const char *recovery_key)
{
    if (!serial || !serial[0] || !recovery_key || !recovery_key[0])
        return 0;

    int n = snprintf(buf, buf_size,
                     "{\"serial\":\"%s\",\"recovery_key\":\"%s\"}",
                     serial, recovery_key);
    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}

bool anf_recover_parse_response(const char *json, size_t json_len,
                                anf_recover_result_t *result)
{
    memset(result, 0, sizeof(*result));

    if (anf_json_get_str(json, json_len, "device_token",
                         result->device_token, sizeof(result->device_token)) < 0)
        return false;

    const char *dev = anf_json_find_key(json, json_len, "device");
    if (dev) {
        const char *obj = dev;
        while (*obj && *obj != '{') obj++;
        if (*obj == '{') {
            int depth = 1;
            const char *end = obj + 1;
            while (*end && depth > 0) {
                if (*end == '{') depth++;
                else if (*end == '}') depth--;
                end++;
            }
            size_t dev_len = (size_t)(end - obj);
            anf_json_get_str(obj, dev_len, "id",
                             result->device_id, sizeof(result->device_id));
            anf_json_get_str(obj, dev_len, "serial",
                             result->serial, sizeof(result->serial));
        }
    }

    return true;
}

size_t anf_device_session_build_request(char *buf, size_t buf_size,
                                        const char *service)
{
    if (!service || !service[0])
        return 0;

    int n = snprintf(buf, buf_size, "{\"service\":\"%s\"}", service);
    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}

size_t anf_device_session_build_request_v2(char *buf, size_t buf_size,
                                           const char *service,
                                           const char *firmware_version)
{
    if (!service || !service[0])
        return 0;

    int n;
    if (firmware_version && firmware_version[0]) {
        n = snprintf(buf, buf_size,
                     "{\"service\":\"%s\",\"firmware_version\":\"%s\"}",
                     service, firmware_version);
    } else {
        n = snprintf(buf, buf_size, "{\"service\":\"%s\"}", service);
    }
    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}

bool anf_device_session_parse_response(const char *json, size_t json_len,
                                       anf_device_session_t *session)
{
    memset(session, 0, sizeof(*session));

    if (anf_json_get_str(json, json_len, "session_token",
                         session->session_token, sizeof(session->session_token)) < 0)
        return false;

    anf_json_get_str(json, json_len, "endpoint",
                     session->endpoint, sizeof(session->endpoint));
    anf_json_get_str(json, json_len, "service",
                     session->service, sizeof(session->service));
    anf_json_get_str(json, json_len, "expires_at",
                     session->expires_at, sizeof(session->expires_at));

    return true;
}

/* ------------------------------------------------------------------ */
/*  Firmware OTA                                                      */
/* ------------------------------------------------------------------ */

size_t anf_firmware_check_build_request(char *buf, size_t buf_size,
                                        const char *firmware_version)
{
    if (!firmware_version || !firmware_version[0])
        return 0;

    int n = snprintf(buf, buf_size,
                     "{\"firmware_version\":\"%s\"}", firmware_version);
    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}

static void parse_firmware_info(const char *json, size_t json_len,
                                anf_firmware_info_t *info)
{
    anf_json_get_str(json, json_len, "id", info->id, sizeof(info->id));
    anf_json_get_str(json, json_len, "version", info->version, sizeof(info->version));
    anf_json_get_str(json, json_len, "channel", info->channel, sizeof(info->channel));
    anf_json_get_str(json, json_len, "hash", info->hash, sizeof(info->hash));
    anf_json_get_str(json, json_len, "release_notes",
                     info->release_notes, sizeof(info->release_notes));
    anf_json_get_str(json, json_len, "download_url",
                     info->download_url, sizeof(info->download_url));

    char size_str[20] = {0};
    if (anf_json_get_str(json, json_len, "size", size_str, sizeof(size_str)) >= 0)
        info->size = atol(size_str);
}

bool anf_firmware_check_parse_response(const char *json, size_t json_len,
                                       anf_firmware_check_result_t *result)
{
    memset(result, 0, sizeof(*result));

    char up_str[8] = {0};
    if (anf_json_get_str(json, json_len, "up_to_date", up_str, sizeof(up_str)) >= 0)
        result->up_to_date = (up_str[0] == 't');

    anf_json_get_str(json, json_len, "current_version",
                     result->current_version, sizeof(result->current_version));

    char blocked_str[8] = {0};
    if (anf_json_get_str(json, json_len, "update_blocked", blocked_str, sizeof(blocked_str)) >= 0)
        result->update_blocked = (blocked_str[0] == 't');

    anf_json_get_str(json, json_len, "blocked_version",
                     result->blocked_version, sizeof(result->blocked_version));

    anf_json_get_str(json, json_len, "blocked_reasons",
                     result->blocked_reasons, sizeof(result->blocked_reasons));

    const char *avail = strstr(json, "\"available\"");
    if (avail) {
        const char *obj = strchr(avail, '{');
        if (obj) {
            int depth = 1;
            const char *end = obj + 1;
            while (depth > 0 && end < json + json_len) {
                if (*end == '{') depth++;
                else if (*end == '}') depth--;
                end++;
            }
            result->has_available = true;
            parse_firmware_info(obj, (size_t)(end - obj), &result->available);
        }
    }

    return true;
}

size_t anf_firmware_report_build_request(char *buf, size_t buf_size,
                                         const char *firmware_version_id,
                                         const char *status,
                                         const char *error_message)
{
    if (!firmware_version_id || !status)
        return 0;

    int n;
    if (error_message && error_message[0]) {
        n = snprintf(buf, buf_size,
                     "{\"firmware_version_id\":\"%s\",\"status\":\"%s\",\"error_message\":\"%s\"}",
                     firmware_version_id, status, error_message);
    } else {
        n = snprintf(buf, buf_size,
                     "{\"firmware_version_id\":\"%s\",\"status\":\"%s\"}",
                     firmware_version_id, status);
    }
    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}
