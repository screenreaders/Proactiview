#ifndef VENA_LIVE_FRAME_RATE_POLICY_H
#define VENA_LIVE_FRAME_RATE_POLICY_H

#include <stdint.h>

#define VENA_LIVE_FRAME_RATE_NO_PREVIOUS INT64_MIN

uint32_t vena_live_frame_rate_maximum_fps(void);
int32_t vena_live_frame_rate_can_publish(int64_t last_uptime_ns, int64_t now_uptime_ns);

#endif
