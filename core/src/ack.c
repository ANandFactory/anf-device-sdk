#include "anf/ack.h"
#include "json_util.h"
#include <string.h>

anf_msg_type_t anf_msg_type(const char *json, size_t len)
{
    char type[16] = {0};
    if (anf_json_get_str(json, len, "type", type, sizeof(type)) < 0) {
        if (anf_json_find_key(json, len, "error"))
            return ANF_MSG_ERROR;
        return ANF_MSG_UNKNOWN;
    }

    if (strcmp(type, "resume") == 0)      return ANF_MSG_RESUME;
    if (strcmp(type, "soft_ack") == 0)     return ANF_MSG_SOFT_ACK;
    if (strcmp(type, "durable_ack") == 0)  return ANF_MSG_DURABLE_ACK;
    if (strcmp(type, "error") == 0)        return ANF_MSG_ERROR;
    return ANF_MSG_UNKNOWN;
}

bool anf_durable_ack_parse(const char *json, size_t json_len,
                           anf_durable_ack_t *ack)
{
    memset(ack, 0, sizeof(*ack));

    int n = anf_json_get_u64_array(json, json_len, "safe",
                                   ack->seqs, ANF_DURABLE_ACK_BATCH_MAX);
    if (n < 0)
        return false;
    ack->count = (size_t)n;
    return true;
}

bool anf_error_parse(const char *json, size_t json_len,
                     anf_error_msg_t *err)
{
    memset(err, 0, sizeof(*err));

    anf_json_get_str(json, json_len, "error",
                     err->error, sizeof(err->error));
    anf_json_get_str(json, json_len, "reason",
                     err->reason, sizeof(err->reason));

    return err->error[0] != '\0';
}
