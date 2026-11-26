#ifndef ANF_FRAME_H
#define ANF_FRAME_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint64_t chunk_seq;
    int64_t  root_at;
    int64_t  relay_at;
    uint8_t  media_type;
    uint8_t  codec;
    uint16_t sample_rate;
    uint8_t  channels;
    uint16_t duration_ms;
    uint32_t live_ordinal;
    uint8_t  flags;
    float    geo_lat;
    float    geo_lng;
} anf_frame_header_t;

size_t anf_frame_encode(uint8_t *buf, size_t buf_size,
                        const anf_frame_header_t *hdr,
                        const uint8_t *data, size_t data_len);

bool anf_frame_decode(const uint8_t *buf, size_t buf_len,
                      anf_frame_header_t *hdr,
                      const uint8_t **data_ptr, size_t *data_len);

uint32_t anf_crc32(const uint8_t *data, size_t len);

#ifdef __cplusplus
}
#endif

#endif
