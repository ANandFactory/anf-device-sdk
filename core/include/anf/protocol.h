#ifndef ANF_PROTOCOL_H
#define ANF_PROTOCOL_H

#define ANF_FRAME_VERSION 2

#define ANF_MEDIA_AUDIO 0
#define ANF_MEDIA_VIDEO 1

#define ANF_CODEC_OPUS        0
#define ANF_CODEC_OPUS_FS320  1
#define ANF_CODEC_PCM16       2
#define ANF_CODEC_PCM8        3
#define ANF_CODEC_MULAW16     4
#define ANF_CODEC_AAC         5
#define ANF_CODEC_LC3         6
#define ANF_CODEC_H264       16
#define ANF_CODEC_H265       17
#define ANF_CODEC_MJPEG      18

#define ANF_FLAG_BACKFILL (1 << 0)
#define ANF_FLAG_HAS_GEO (1 << 1)

#define ANF_HEADER_MIN      41
#define ANF_HEADER_GEO      49
#define ANF_MAX_FRAME_SIZE  (16 * 1024 * 1024)

#define ANF_SESSION_TTL_SEC         3600
#define ANF_DATA_TOKEN_TTL_SEC      300
#define ANF_MAX_TCP_FRAME           (256 * 1024)
#define ANF_DURABLE_ACK_BATCH_MAX   100
#define ANF_SEGMENT_FLUSH_BYTES     (4 * 1024 * 1024)
#define ANF_SEGMENT_FLUSH_SEC       300

#define ANF_SERVER_PING_SEC         30
#define ANF_READ_TIMEOUT_SEC        90
#define ANF_CLIENT_PING_MS          15000
#define ANF_CLIENT_PONG_TIMEOUT_MS  10000
#define ANF_CLIENT_MAX_MISSED_PONG  2

#define ANF_LANE_AUDIO  0
#define ANF_LANE_VIDEO  10

#define ANF_ROOT_WEARABLE    0
#define ANF_ROOT_PHONE_MIC   1
#define ANF_ROOT_DESKTOP_MIC 2

#endif
