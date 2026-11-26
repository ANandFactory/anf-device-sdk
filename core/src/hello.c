#include "anf/hello.h"
#include "json_util.h"
#include <stdio.h>
#include <string.h>

size_t anf_hello_build(char *buf, size_t buf_size,
                       const anf_hello_params_t *params)
{
    int n = snprintf(buf, buf_size,
        "{"
        "\"uid\":\"\","
        "\"root_id\":\"%s\","
        "\"relay_id\":\"\","
        "\"lane\":0,"
        "\"safe_seq\":%llu,"
        "\"free_heap\":%u,"
        "\"free_psram\":%u,"
        "\"suppress_soft_ack\":%s,"
        "\"transport\":\"\""
        "}",
        params->root_id ? params->root_id : "",
        (unsigned long long)params->safe_seq,
        (unsigned)params->free_heap,
        (unsigned)params->free_psram,
        params->suppress_soft_ack ? "true" : "false");

    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}

bool anf_resume_parse(const char *json, size_t json_len,
                      anf_resume_t *resume)
{
    memset(resume, 0, sizeof(*resume));

    char type[16] = {0};
    anf_json_get_str(json, json_len, "type", type, sizeof(type));
    if (strcmp(type, "resume") != 0)
        return false;

    anf_json_get_u64(json, json_len, "watermark", &resume->watermark);

    anf_json_get_str(json, json_len, "holding_key",
                     resume->holding_key, sizeof(resume->holding_key));

    anf_json_get_str(json, json_len, "data_token",
                     resume->data_token, sizeof(resume->data_token));

    anf_json_get_str(json, json_len, "tcp_addr",
                     resume->tcp_addr, sizeof(resume->tcp_addr));

    anf_json_get_str(json, json_len, "udp_addr",
                     resume->udp_addr, sizeof(resume->udp_addr));

    return true;
}
