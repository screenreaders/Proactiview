#include <jni.h>

#include "vena_live_frame_rate_policy.h"

JNIEXPORT jint JNICALL Java_pl_proactivelive_app_PortableLiveFrameRateNative_nativeMaximumFramesPerSecond(
    JNIEnv *env,
    jclass type
) {
    (void)env;
    (void)type;
    return (jint)vena_live_frame_rate_maximum_fps();
}

JNIEXPORT jboolean JNICALL Java_pl_proactivelive_app_PortableLiveFrameRateNative_nativeCanPublish(
    JNIEnv *env,
    jclass type,
    jlong last_frame_uptime_ns,
    jlong now_uptime_ns
) {
    (void)env;
    (void)type;
    return vena_live_frame_rate_can_publish(
        (int64_t)last_frame_uptime_ns,
        (int64_t)now_uptime_ns
    ) != 0 ? JNI_TRUE : JNI_FALSE;
}
