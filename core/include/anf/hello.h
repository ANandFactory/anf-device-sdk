#ifndef ANF_HELLO_H
#define ANF_HELLO_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ANF_HELLO_KEY_MAX   65
#define ANF_HELLO_TOKEN_MAX 128
#define ANF_HELLO_ADDR_MAX  64

typedef struct {
    const char *root_id;
    uint64_t    safe_seq;
    uint32_t    free_heap;
    uint32_t    free_psram;
    bool        suppress_soft_ack;
} anf_hello_params_t;

typedef struct {
    uint64_t watermark;
    char     holding_key[ANF_HELLO_KEY_MAX];
    char     data_token[ANF_HELLO_TOKEN_MAX];
    char     tcp_addr[ANF_HELLO_ADDR_MAX];
    char     udp_addr[ANF_HELLO_ADDR_MAX];
} anf_resume_t;

size_t anf_hello_build(char *buf, size_t buf_size,
                       const anf_hello_params_t *params);

bool anf_resume_parse(const char *json, size_t json_len,
                      anf_resume_t *resume);

#ifdef __cplusplus
}
#endif

#endif
