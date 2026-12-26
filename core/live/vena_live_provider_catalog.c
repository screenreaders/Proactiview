#include "include/vena_live_provider_catalog.h"
#include "include/vena_live_video_model_policy.h"

#include <string.h>

#define LIVE_CAPABILITIES \
    (VENA_LIVE_CAP_AUDIO_INPUT \
        | VENA_LIVE_CAP_AUDIO_OUTPUT \
        | VENA_LIVE_CAP_TEXT_OUTPUT \
        | VENA_LIVE_CAP_VIDEO_INPUT)

static const vena_live_provider_descriptor PROVIDERS[] = {
    {
        VENA_LIVE_PROVIDER_GEMINI,
        "gemini",
        "Gemini",
        "",
        LIVE_CAPABILITIES,
        VENA_LIVE_PROVIDER_REQUIRES_API_KEY
    },
    {
        VENA_LIVE_PROVIDER_OPENAI,
        "openai",
        "OpenAI",
        "gpt-live-1.2",
        LIVE_CAPABILITIES,
        VENA_LIVE_PROVIDER_REQUIRES_API_KEY
    },
    {
        VENA_LIVE_PROVIDER_QWEN,
        "qwen",
        "Alibaba Qwen",
        "qwen3.8-omni-flash-realtime",
        LIVE_CAPABILITIES,
        VENA_LIVE_PROVIDER_REQUIRES_API_KEY
            | VENA_LIVE_PROVIDER_REQUIRES_REGION
            | VENA_LIVE_PROVIDER_REQUIRES_WORKSPACE
            | VENA_LIVE_PROVIDER_REQUIRES_SHORT_LIVED_CREDENTIAL
            | VENA_LIVE_PROVIDER_REQUIRES_SECURE_BROKER
    }
};

static const vena_live_provider_descriptor *find_provider(int32_t provider_id) {
    for (size_t index = 0; index < sizeof(PROVIDERS) / sizeof(PROVIDERS[0]); index++) {
        if (PROVIDERS[index].provider_id == provider_id) return &PROVIDERS[index];
    }
    return NULL;
}

static int32_t exact_bytes_equal(
    const uint8_t *value, size_t value_length, const char *expected) {
    size_t expected_length = strlen(expected);
    return value != NULL
        && value_length == expected_length
        && memcmp(value, expected, expected_length) == 0;
}

size_t vena_live_provider_count(void) {
    return sizeof(PROVIDERS) / sizeof(PROVIDERS[0]);
}

int32_t vena_live_provider_id_at(size_t index) {
    if (index >= vena_live_provider_count()) return VENA_LIVE_PROVIDER_INVALID;
    return PROVIDERS[index].provider_id;
}

int32_t vena_live_provider_get(int32_t provider_id, vena_live_provider_descriptor *output) {
    const vena_live_provider_descriptor *provider = find_provider(provider_id);
    if (provider == NULL || output == NULL) return 0;
    *output = *provider;
    return 1;
}

int32_t vena_live_provider_model_supported(
    int32_t provider_id, const uint8_t *model_id_utf8, size_t model_id_length) {
    if (provider_id == VENA_LIVE_PROVIDER_GEMINI) {
        return vena_live_video_model_supports(model_id_utf8, model_id_length);
    }
    const vena_live_provider_descriptor *provider = find_provider(provider_id);
    if (provider == NULL || provider->fixed_model_id[0] == '\0') return 0;
    return exact_bytes_equal(model_id_utf8, model_id_length, provider->fixed_model_id);
}

int32_t vena_live_provider_for_model(
    const uint8_t *model_id_utf8, size_t model_id_length) {
    if (model_id_utf8 == NULL || model_id_length == 0) return VENA_LIVE_PROVIDER_INVALID;

    int32_t match = VENA_LIVE_PROVIDER_INVALID;
    for (size_t index = 0; index < vena_live_provider_count(); index++) {
        const int32_t provider_id = vena_live_provider_id_at(index);
        if (!vena_live_provider_model_supported(provider_id, model_id_utf8, model_id_length)) {
            continue;
        }
        if (match != VENA_LIVE_PROVIDER_INVALID) return VENA_LIVE_PROVIDER_INVALID;
        match = provider_id;
    }
    return match;
}

int32_t vena_live_provider_check_start(
    int32_t provider_id,
    const uint8_t *model_id_utf8,
    size_t model_id_length,
    uint32_t runtime_facts) {
    const vena_live_provider_descriptor *provider = find_provider(provider_id);
    if (provider == NULL) return VENA_LIVE_START_INVALID_PROVIDER;
    if (!vena_live_provider_model_supported(provider_id, model_id_utf8, model_id_length)) {
        return VENA_LIVE_START_MODEL_MISMATCH;
    }

    if (provider_id == VENA_LIVE_PROVIDER_GEMINI) {
        return (runtime_facts & VENA_LIVE_RUNTIME_HAS_API_KEY) != 0
            ? VENA_LIVE_START_READY
            : VENA_LIVE_START_API_KEY_REQUIRED;
    }

    if (provider_id == VENA_LIVE_PROVIDER_OPENAI) {
        return (runtime_facts & VENA_LIVE_RUNTIME_HAS_API_KEY) != 0
            ? VENA_LIVE_START_READY
            : VENA_LIVE_START_API_KEY_REQUIRED;
    }

    if (provider_id == VENA_LIVE_PROVIDER_QWEN) {
        if ((runtime_facts & VENA_LIVE_RUNTIME_HAS_REGION) == 0) {
            return VENA_LIVE_START_REGION_REQUIRED;
        }
        if ((runtime_facts & VENA_LIVE_RUNTIME_HAS_WORKSPACE) == 0) {
            return VENA_LIVE_START_WORKSPACE_REQUIRED;
        }
    }

    if ((runtime_facts & VENA_LIVE_RUNTIME_HAS_BROKER) == 0) {
        return VENA_LIVE_START_BROKER_REQUIRED;
    }
    return VENA_LIVE_START_READY;
}
