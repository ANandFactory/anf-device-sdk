#ifndef ANF_SESSION_H
#define ANF_SESSION_H

#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ANF_TOKEN_MAX   128
#define ANF_URL_MAX     256
#define ANF_SERIAL_MAX  32
#define ANF_ID_MAX      64

typedef struct {
    char token[ANF_TOKEN_MAX];
    char ws_stream[ANF_URL_MAX];
    char endpoint[ANF_URL_MAX];
    char device_id[ANF_ID_MAX];
    char device_serial[ANF_SERIAL_MAX];
} anf_session_t;

size_t anf_session_build_request(char *buf, size_t buf_size,
                                 const char *device_serial,
                                 const char *product_id);

bool anf_session_parse_response(const char *json, size_t json_len,
                                anf_session_t *session);

#ifdef __cplusplus
}
#endif

#endif
