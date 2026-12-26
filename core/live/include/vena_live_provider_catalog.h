#ifndef VENA_LIVE_PROVIDER_CATALOG_H
#define VENA_LIVE_PROVIDER_CATALOG_H

#include <stddef.h>
#include <stdint.h>

typedef enum vena_live_provider_id {
    VENA_LIVE_PROVIDER_INVALID = 0,
    VENA_LIVE_PROVIDER_GEMINI = 1,
    VENA_LIVE_PROVIDER_OPENAI = 2,
    VENA_LIVE_PROVIDER_QWEN = 3
} vena_live_provider_id;

enum {
    VENA_LIVE_CAP_AUDIO_INPUT = UINT32_C(1) << 0,
    VENA_LIVE_CAP_AUDIO_OUTPUT = UINT32_C(1) << 1,
    VENA_LIVE_CAP_TEXT_OUTPUT = UINT32_C(1) << 2,
    VENA_LIVE_CAP_VIDEO_INPUT = UINT32_C(1) << 3
};

enum {
    VENA_LIVE_PROVIDER_REQUIRES_API_KEY = UINT32_C(1) << 0,
    VENA_LIVE_PROVIDER_REQUIRES_REGION = UINT32_C(1) << 1,
    VENA_LIVE_PROVIDER_REQUIRES_WORKSPACE = UINT32_C(1) << 2,
    VENA_LIVE_PROVIDER_REQUIRES_SHORT_LIVED_CREDENTIAL = UINT32_C(1) << 3,
    VENA_LIVE_PROVIDER_REQUIRES_SECURE_BROKER = UINT32_C(1) << 4
};

enum {
    VENA_LIVE_RUNTIME_HAS_API_KEY = UINT32_C(1) << 0,
    VENA_LIVE_RUNTIME_HAS_BROKER = UINT32_C(1) << 1,
    VENA_LIVE_RUNTIME_HAS_REGION = UINT32_C(1) << 2,
    VENA_LIVE_RUNTIME_HAS_WORKSPACE = UINT32_C(1) << 3
};

typedef enum vena_live_start_status {
    VENA_LIVE_START_READY = 1,
    VENA_LIVE_START_INVALID_PROVIDER = 2,
    VENA_LIVE_START_MODEL_MISMATCH = 3,
    VENA_LIVE_START_API_KEY_REQUIRED = 4,
    VENA_LIVE_START_BROKER_REQUIRED = 5,
    VENA_LIVE_START_REGION_REQUIRED = 6,
    VENA_LIVE_START_WORKSPACE_REQUIRED = 7
} vena_live_start_status;

typedef struct vena_live_provider_descriptor {
    int32_t provider_id;
    const char *provider_key;
    const char *display_name;
    const char *fixed_model_id;
    uint32_t capabilities;
    uint32_t required_fields;
} vena_live_provider_descriptor;

size_t vena_live_provider_count(void);
int32_t vena_live_provider_id_at(size_t index);
int32_t vena_live_provider_get(int32_t provider_id, vena_live_provider_descriptor *output);
int32_t vena_live_provider_model_supported(
    int32_t provider_id, const uint8_t *model_id_utf8, size_t model_id_length);
int32_t vena_live_provider_for_model(
    const uint8_t *model_id_utf8, size_t model_id_length);
int32_t vena_live_provider_check_start(
    int32_t provider_id,
    const uint8_t *model_id_utf8,
    size_t model_id_length,
    uint32_t runtime_facts);

#endif
