#include "json_util.h"
#include <string.h>
#include <stdlib.h>

const char *anf_json_find_key(const char *json, size_t json_len,
                              const char *key)
{
    size_t key_len = strlen(key);
    char pattern[128];
    if (key_len + 4 > sizeof(pattern)) return NULL;

    pattern[0] = '"';
    memcpy(&pattern[1], key, key_len);
    pattern[key_len + 1] = '"';
    pattern[key_len + 2] = '\0';

    const char *end = json + json_len;
    const char *p = json;
    while (p < end) {
        const char *found = (const char *)memmem(p, (size_t)(end - p),
                                                  pattern, key_len + 2);
        if (!found) return NULL;

        const char *after = found + key_len + 2;
        while (after < end && (*after == ' ' || *after == '\t' ||
               *after == '\n' || *after == '\r'))
            after++;
        if (after < end && *after == ':') return after + 1;

        p = found + 1;
    }
    return NULL;
}

int anf_json_get_str(const char *json, size_t json_len,
                     const char *key, char *out, size_t out_size)
{
    const char *val = anf_json_find_key(json, json_len, key);
    if (!val) return -1;

    const char *end = json + json_len;
    while (val < end && (*val == ' ' || *val == '\t')) val++;
    if (val >= end || *val != '"') return -1;
    val++;

    size_t i = 0;
    while (val < end && *val != '"') {
        if (*val == '\\' && val + 1 < end) {
            val++;
            if (*val == 'n')      { if (i < out_size - 1) out[i++] = '\n'; }
            else if (*val == 't') { if (i < out_size - 1) out[i++] = '\t'; }
            else if (*val == '"') { if (i < out_size - 1) out[i++] = '"'; }
            else if (*val == '\\'){ if (i < out_size - 1) out[i++] = '\\'; }
            else                  { if (i < out_size - 1) out[i++] = *val; }
        } else {
            if (i < out_size - 1) out[i++] = *val;
        }
        val++;
    }
    out[i] = '\0';
    return (int)i;
}

bool anf_json_get_u64(const char *json, size_t json_len,
                      const char *key, uint64_t *out)
{
    const char *val = anf_json_find_key(json, json_len, key);
    if (!val) return false;

    const char *end = json + json_len;
    while (val < end && (*val == ' ' || *val == '\t')) val++;

    uint64_t result = 0;
    bool found_digit = false;
    while (val < end && *val >= '0' && *val <= '9') {
        result = result * 10 + (uint64_t)(*val - '0');
        found_digit = true;
        val++;
    }
    if (!found_digit) return false;
    *out = result;
    return true;
}

int anf_json_get_u64_array(const char *json, size_t json_len,
                           const char *key,
                           uint64_t *out, size_t max_count)
{
    const char *val = anf_json_find_key(json, json_len, key);
    if (!val) return -1;

    const char *end = json + json_len;
    while (val < end && *val != '[') val++;
    if (val >= end) return -1;
    val++;

    size_t count = 0;
    while (val < end && *val != ']') {
        while (val < end && (*val == ' ' || *val == ',' ||
               *val == '\t' || *val == '\n' || *val == '\r'))
            val++;
        if (val >= end || *val == ']') break;

        uint64_t n = 0;
        bool found = false;
        while (val < end && *val >= '0' && *val <= '9') {
            n = n * 10 + (uint64_t)(*val - '0');
            found = true;
            val++;
        }
        if (found && count < max_count) {
            out[count++] = n;
        }
    }
    return (int)count;
}

bool anf_json_get_bool(const char *json, size_t json_len,
                       const char *key, bool *out)
{
    const char *val = anf_json_find_key(json, json_len, key);
    if (!val) return false;

    const char *end = json + json_len;
    while (val < end && (*val == ' ' || *val == '\t')) val++;

    if (end - val >= 4 && memcmp(val, "true", 4) == 0) {
        *out = true;
        return true;
    }
    if (end - val >= 5 && memcmp(val, "false", 5) == 0) {
        *out = false;
        return true;
    }
    return false;
}
