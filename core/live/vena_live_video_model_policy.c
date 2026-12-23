#include "include/vena_live_video_model_policy.h"

#include <string.h>

int32_t vena_live_video_model_supports(const uint8_t *model_id_utf8, size_t model_id_length) {
    static const char *const supported_models[] = {
        "gemini-live-1",
        "gemini-4-live"
    };
    if (model_id_utf8 == NULL || model_id_length == 0) return 0;
    for (size_t index = 0; index < sizeof(supported_models) / sizeof(supported_models[0]); index++) {
        size_t expected_length = strlen(supported_models[index]);
        if (model_id_length == expected_length
                && memcmp(model_id_utf8, supported_models[index], expected_length) == 0) return 1;
    }
    return 0;
}
