#include "include/vena_live_api_key_failover_policy.h"

int32_t vena_live_api_key_failover_decision(
    int32_t status_present,
    int32_t status_code,
    int32_t setup_complete,
    int32_t is_resuming,
    int32_t has_next_key) {
    if (status_present != 1 || status_code != 402 || setup_complete != 0 || is_resuming != 0) {
        return VENA_LIVE_API_KEY_FAILOVER_NONE;
    }
    if (has_next_key == 1) return VENA_LIVE_API_KEY_FAILOVER_TRY_NEXT;
    if (has_next_key == 0) return VENA_LIVE_API_KEY_FAILOVER_EXHAUSTED;
    return VENA_LIVE_API_KEY_FAILOVER_NONE;
}
