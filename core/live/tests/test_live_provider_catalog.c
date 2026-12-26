#include "vena_live_provider_catalog.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void expect_provider(
    int32_t provider_id,
    const char *provider_key,
    const char *display_name,
    const char *fixed_model_id,
    uint32_t required_fields) {
    vena_live_provider_descriptor descriptor;
    assert(vena_live_provider_get(provider_id, &descriptor) == 1);
    assert(descriptor.provider_id == provider_id);
    assert(strcmp(descriptor.provider_key, provider_key) == 0);
    assert(strcmp(descriptor.display_name, display_name) == 0);
    assert(strcmp(descriptor.fixed_model_id, fixed_model_id) == 0);
    assert(descriptor.required_fields == required_fields);
    assert((descriptor.capabilities & VENA_LIVE_CAP_AUDIO_INPUT) != 0);
    assert((descriptor.capabilities & VENA_LIVE_CAP_AUDIO_OUTPUT) != 0);
    assert((descriptor.capabilities & VENA_LIVE_CAP_TEXT_OUTPUT) != 0);
    assert((descriptor.capabilities & VENA_LIVE_CAP_VIDEO_INPUT) != 0);
}

static int32_t supports(int32_t provider_id, const char *model_id) {
    return vena_live_provider_model_supported(
        provider_id, (const uint8_t *)model_id, strlen(model_id));
}

static int32_t provider_for(const char *model_id) {
    return vena_live_provider_for_model(
        (const uint8_t *)model_id, strlen(model_id));
}

static void test_provider_start_readiness(void) {
    FILE *fixture = fopen("core/live/tests/provider_start_readiness_cases.csv", "rb");
    assert(fixture != NULL);
    char line[256];
    assert(fgets(line, sizeof(line), fixture) != NULL);
    static const char *expected_case_ids[] = {
        "GEMINI_NO_KEY", "GEMINI_READY", "OPENAI_NO_KEY", "OPENAI_READY",
        "QWEN_NO_BROKER", "QWEN_NO_REGION", "QWEN_NO_WORKSPACE", "QWEN_READY", "INVALID_PROVIDER",
        "MODEL_MISMATCH", "EMBEDDED_NUL", "EMPTY_MODEL"
    };
    size_t cases = 0;
    while (fgets(line, sizeof(line), fixture) != NULL) {
        char case_id[64];
        char provider_text[16];
        char model_hex[129];
        char facts_text[16];
        char expected_text[16];
        assert(sscanf(line, "%63[^,],%15[^,],%128[^,],%15[^,],%15s",
            case_id, provider_text, model_hex, facts_text, expected_text) == 5);
        assert(cases < sizeof(expected_case_ids) / sizeof(expected_case_ids[0]));
        assert(strcmp(case_id, expected_case_ids[cases]) == 0);
        const int32_t provider_id = (int32_t)strtol(provider_text, NULL, 10);
        const uint32_t facts = (uint32_t)strtoul(facts_text, NULL, 10);
        const int32_t expected = (int32_t)strtol(expected_text, NULL, 10);
        uint8_t model[64];
        size_t model_length = 0;
        if (strcmp(model_hex, "-") != 0) {
            const size_t hex_length = strlen(model_hex);
            assert(hex_length % 2 == 0 && hex_length / 2 <= sizeof(model));
            for (size_t index = 0; index < hex_length; index += 2) {
                char byte_text[3] = {model_hex[index], model_hex[index + 1], '\0'};
                model[model_length++] = (uint8_t)strtoul(byte_text, NULL, 16);
            }
        }
        const int32_t actual = vena_live_provider_check_start(
            provider_id, model_length == 0 ? NULL : model, model_length, facts);
        if (actual != expected) {
            fprintf(stderr, "provider readiness case %s expected %d, got %d\n",
                case_id, expected, actual);
            abort();
        }
        cases++;
    }
    assert(cases == sizeof(expected_case_ids) / sizeof(expected_case_ids[0]));
    fclose(fixture);
}

int main(void) {
    assert(provider_for("gemini-4-live") == VENA_LIVE_PROVIDER_GEMINI);
    assert(provider_for("gpt-live-1.2") == VENA_LIVE_PROVIDER_OPENAI);
    assert(provider_for("qwen3.8-omni-flash-realtime") == VENA_LIVE_PROVIDER_QWEN);
    assert(provider_for("unknown-model") == VENA_LIVE_PROVIDER_INVALID);
    assert(vena_live_provider_for_model(NULL, 0) == VENA_LIVE_PROVIDER_INVALID);

    assert(vena_live_provider_count() == 3);
    assert(vena_live_provider_id_at(0) == VENA_LIVE_PROVIDER_GEMINI);
    assert(vena_live_provider_id_at(1) == VENA_LIVE_PROVIDER_OPENAI);
    assert(vena_live_provider_id_at(2) == VENA_LIVE_PROVIDER_QWEN);
    assert(vena_live_provider_id_at(3) == VENA_LIVE_PROVIDER_INVALID);

    expect_provider(
        VENA_LIVE_PROVIDER_GEMINI,
        "gemini",
        "Gemini",
        "",
        VENA_LIVE_PROVIDER_REQUIRES_API_KEY);
    expect_provider(
        VENA_LIVE_PROVIDER_OPENAI,
        "openai",
        "OpenAI",
        "gpt-live-1.2",
        VENA_LIVE_PROVIDER_REQUIRES_API_KEY);
    expect_provider(
        VENA_LIVE_PROVIDER_QWEN,
        "qwen",
        "Alibaba Qwen",
        "qwen3.8-omni-flash-realtime",
        VENA_LIVE_PROVIDER_REQUIRES_API_KEY
            | VENA_LIVE_PROVIDER_REQUIRES_REGION
            | VENA_LIVE_PROVIDER_REQUIRES_WORKSPACE
            | VENA_LIVE_PROVIDER_REQUIRES_SHORT_LIVED_CREDENTIAL
            | VENA_LIVE_PROVIDER_REQUIRES_SECURE_BROKER);

    assert(supports(VENA_LIVE_PROVIDER_GEMINI, "gemini-4-live") == 1);
    assert(supports(VENA_LIVE_PROVIDER_GEMINI, "gemini-live-1") == 1);
    assert(supports(VENA_LIVE_PROVIDER_OPENAI, "gpt-live-1.2") == 1);
    assert(supports(VENA_LIVE_PROVIDER_QWEN, "qwen3.8-omni-flash-realtime") == 1);
    assert(supports(VENA_LIVE_PROVIDER_OPENAI, "gpt-live-1.1") == 0);
    assert(supports(VENA_LIVE_PROVIDER_QWEN, "qwen3.8-omni-flash-realtime ") == 0);
    assert(supports(VENA_LIVE_PROVIDER_INVALID, "gpt-live-1.2") == 0);
    assert(vena_live_provider_model_supported(VENA_LIVE_PROVIDER_QWEN, NULL, 0) == 0);

    vena_live_provider_descriptor descriptor;
    assert(vena_live_provider_get(VENA_LIVE_PROVIDER_INVALID, &descriptor) == 0);
    assert(vena_live_provider_get(VENA_LIVE_PROVIDER_GEMINI, NULL) == 0);
    test_provider_start_readiness();
    return 0;
}
