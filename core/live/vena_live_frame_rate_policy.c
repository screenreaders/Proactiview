#include "vena_live_frame_rate_policy.h"

#define VENA_LIVE_FRAME_INTERVAL_NS INT64_C(1000000000)

uint32_t vena_live_frame_rate_maximum_fps(void) {
    return UINT32_C(1);
}

int32_t vena_live_frame_rate_can_publish(int64_t last_uptime_ns, int64_t now_uptime_ns) {
    if (now_uptime_ns < 0) {
        return 0;
    }
    if (last_uptime_ns == VENA_LIVE_FRAME_RATE_NO_PREVIOUS) {
        return 1;
    }
    if (last_uptime_ns < 0 || now_uptime_ns < last_uptime_ns) {
        return 0;
    }
    return now_uptime_ns - last_uptime_ns >= VENA_LIVE_FRAME_INTERVAL_NS ? 1 : 0;
}
