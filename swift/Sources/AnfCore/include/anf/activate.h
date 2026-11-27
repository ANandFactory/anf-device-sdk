#ifndef ANF_ACTIVATE_H
#define ANF_ACTIVATE_H

#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ANF_DEVICE_TOKEN_MAX  128
#define ANF_RECOVERY_KEY_MAX  128

typedef struct {
    char device_token[ANF_DEVICE_TOKEN_MAX];
    char recovery_key[ANF_RECOVERY_KEY_MAX];
    char device_id[64];
    char serial[32];
    char product_id[64];
    char status[16];
} anf_activate_result_t;

typedef struct {
    char device_token[ANF_DEVICE_TOKEN_MAX];
    char device_id[64];
    char serial[32];
} anf_recover_result_t;

typedef struct {
    char session_token[128];
    char endpoint[256];
    char service[32];
    char expires_at[32];
} anf_device_session_t;

size_t anf_activate_build_request(char *buf, size_t buf_size,
                                  const char *serial,
                                  const char *activation_code);

bool anf_activate_parse_response(const char *json, size_t json_len,
                                 anf_activate_result_t *result);

size_t anf_recover_build_request(char *buf, size_t buf_size,
                                 const char *serial,
                                 const char *recovery_key);

bool anf_recover_parse_response(const char *json, size_t json_len,
                                anf_recover_result_t *result);

size_t anf_device_session_build_request(char *buf, size_t buf_size,
                                        const char *service);

size_t anf_device_session_build_request_v2(char *buf, size_t buf_size,
                                           const char *service,
                                           const char *firmware_version);

bool anf_device_session_parse_response(const char *json, size_t json_len,
                                       anf_device_session_t *session);

/* Firmware OTA */

typedef struct {
    char id[64];
    char version[32];
    char channel[16];
    char hash[128];
    long size;
    char release_notes[256];
    char download_url[512];
} anf_firmware_info_t;

typedef struct {
    bool up_to_date;
    char current_version[32];
    bool has_available;
    anf_firmware_info_t available;
    bool update_blocked;
    char blocked_reasons[512];
    char blocked_version[32];
} anf_firmware_check_result_t;

size_t anf_firmware_check_build_request(char *buf, size_t buf_size,
                                        const char *firmware_version);

bool anf_firmware_check_parse_response(const char *json, size_t json_len,
                                       anf_firmware_check_result_t *result);

size_t anf_firmware_report_build_request(char *buf, size_t buf_size,
                                         const char *firmware_version_id,
                                         const char *status,
                                         const char *error_message);

#ifdef __cplusplus
}
#endif

#endif
