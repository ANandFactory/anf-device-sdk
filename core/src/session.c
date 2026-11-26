#include "anf/session.h"
#include "json_util.h"
#include <stdio.h>
#include <string.h>

size_t anf_session_build_request(char *buf, size_t buf_size,
                                 const char *device_serial,
                                 const char *product_id)
{
    int n;
    if (device_serial && device_serial[0]) {
        n = snprintf(buf, buf_size,
                     "{\"service\":\"media\",\"device_serial\":\"%s\"}",
                     device_serial);
    } else if (product_id && product_id[0]) {
        n = snprintf(buf, buf_size,
                     "{\"service\":\"media\",\"program_id\":\"%s\"}",
                     product_id);
    } else {
        return 0;
    }
    if (n < 0 || (size_t)n >= buf_size)
        return 0;
    return (size_t)n;
}

bool anf_session_parse_response(const char *json, size_t json_len,
                                anf_session_t *session)
{
    memset(session, 0, sizeof(*session));

    if (anf_json_get_str(json, json_len, "session_token",
                         session->token, sizeof(session->token)) < 0)
        return false;

    anf_json_get_str(json, json_len, "ws_stream",
                     session->ws_stream, sizeof(session->ws_stream));

    anf_json_get_str(json, json_len, "media_endpoint",
                     session->endpoint, sizeof(session->endpoint));
    if (!session->endpoint[0])
        anf_json_get_str(json, json_len, "endpoint",
                         session->endpoint, sizeof(session->endpoint));

    anf_json_get_str(json, json_len, "id",
                     session->device_id, sizeof(session->device_id));
    anf_json_get_str(json, json_len, "serial",
                     session->device_serial, sizeof(session->device_serial));

    return true;
}
