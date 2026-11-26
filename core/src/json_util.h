#ifndef ANF_JSON_UTIL_H
#define ANF_JSON_UTIL_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

int  anf_json_get_str(const char *json, size_t json_len,
                      const char *key, char *out, size_t out_size);

bool anf_json_get_u64(const char *json, size_t json_len,
                      const char *key, uint64_t *out);

int  anf_json_get_u64_array(const char *json, size_t json_len,
                            const char *key,
                            uint64_t *out, size_t max_count);

bool anf_json_get_bool(const char *json, size_t json_len,
                       const char *key, bool *out);

const char *anf_json_find_key(const char *json, size_t json_len,
                              const char *key);

#endif
