#ifndef VENA_LIVE_API_KEY_FAILOVER_POLICY_H
#define VENA_LIVE_API_KEY_FAILOVER_POLICY_H

#include <stdint.h>

typedef enum vena_live_api_key_failover_result {
    VENA_LIVE_API_KEY_FAILOVER_NONE = 0,
    VENA_LIVE_API_KEY_FAILOVER_TRY_NEXT = 1,
    VENA_LIVE_API_KEY_FAILOVER_EXHAUSTED = 2
} vena_live_api_key_failover_result;

/* Deterministic handshake policy; never rotates after setup or while resuming. */
int32_t vena_live_api_key_failover_decision(
    int32_t status_present,
    int32_t status_code,
    int32_t setup_complete,
    int32_t is_resuming,
    int32_t has_next_key);

#endif
