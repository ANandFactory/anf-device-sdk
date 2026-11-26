#ifndef ANF_ACK_H
#define ANF_ACK_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include "anf/protocol.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    ANF_MSG_UNKNOWN = 0,
    ANF_MSG_RESUME,
    ANF_MSG_SOFT_ACK,
    ANF_MSG_DURABLE_ACK,
    ANF_MSG_ERROR,
} anf_msg_type_t;

typedef struct {
    uint64_t seqs[ANF_DURABLE_ACK_BATCH_MAX];
    size_t   count;
} anf_durable_ack_t;

typedef struct {
    char error[64];
    char reason[128];
} anf_error_msg_t;

anf_msg_type_t anf_msg_type(const char *json, size_t len);

bool anf_durable_ack_parse(const char *json, size_t json_len,
                           anf_durable_ack_t *ack);

bool anf_error_parse(const char *json, size_t json_len,
                     anf_error_msg_t *err);

#ifdef __cplusplus
}
#endif

#endif
