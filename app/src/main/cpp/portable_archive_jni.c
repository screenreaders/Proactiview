#include <jni.h>
#include <stdint.h>

#include "vena_archive_policy.h"
#include "vena_live_api_key_failover_policy.h"
#include "vena_live_video_model_policy.h"

JNIEXPORT jint JNICALL
Java_pl_proactivelive_app_PortableArchiveNative_nativeValidateConversationBytes(
        JNIEnv *env,
        jclass class_type,
        jbyteArray uuid_bytes,
        jlong updated_at_ms) {
    jbyte raw_id[16];

    (void)class_type;
    if (uuid_bytes == NULL || (*env)->GetArrayLength(env, uuid_bytes) != 16) {
        return (jint)VENA_ARCHIVE_INVALID_ARGUMENT;
    }
    (*env)->GetByteArrayRegion(env, uuid_bytes, 0, 16, raw_id);
    if ((*env)->ExceptionCheck(env)) {
        return (jint)VENA_ARCHIVE_INVALID_ARGUMENT;
    }

    return (jint)vena_archive_validate_conversation(
            (const uint8_t *)raw_id,
            sizeof(raw_id),
            (int64_t)updated_at_ms);
}

JNIEXPORT jint JNICALL
Java_pl_proactivelive_app_PortableArchiveNative_nativeValidateConversations(
        JNIEnv *env,
        jclass class_type,
        jbyteArray packed_uuid_bytes,
        jlongArray updated_at_ms) {
    jsize uuid_length;
    jsize date_count;
    jbyte *uuid_data = NULL;
    jlong *date_data = NULL;
    int32_t result;

    (void)class_type;
    if (packed_uuid_bytes == NULL || updated_at_ms == NULL) {
        return (jint)VENA_ARCHIVE_INVALID_ARGUMENT;
    }
    uuid_length = (*env)->GetArrayLength(env, packed_uuid_bytes);
    date_count = (*env)->GetArrayLength(env, updated_at_ms);
    if ((int64_t)date_count * 16 != (int64_t)uuid_length) {
        return (jint)VENA_ARCHIVE_INVALID_ARGUMENT;
    }
    if (date_count == 0) {
        return (jint)vena_archive_validate_conversations(NULL, 0, NULL, 0);
    }

    uuid_data = (*env)->GetByteArrayElements(env, packed_uuid_bytes, NULL);
    if (uuid_data == NULL) {
        return (jint)VENA_ARCHIVE_INVALID_ARGUMENT;
    }
    date_data = (*env)->GetLongArrayElements(env, updated_at_ms, NULL);
    if (date_data == NULL) {
        (*env)->ReleaseByteArrayElements(env, packed_uuid_bytes, uuid_data, JNI_ABORT);
        return (jint)VENA_ARCHIVE_INVALID_ARGUMENT;
    }

    result = vena_archive_validate_conversations(
            (const uint8_t *)uuid_data,
            (size_t)uuid_length,
            (const int64_t *)date_data,
            (size_t)date_count);
    (*env)->ReleaseLongArrayElements(env, updated_at_ms, date_data, JNI_ABORT);
    (*env)->ReleaseByteArrayElements(env, packed_uuid_bytes, uuid_data, JNI_ABORT);
    return (jint)result;
}

static jboolean validate_byte_string(
        JNIEnv *env,
        jbyteArray bytes,
        int32_t (*policy)(const uint8_t *, size_t)) {
    jsize length;
    jbyte *elements;
    int32_t result;

    if (bytes == NULL) {
        return JNI_FALSE;
    }
    length = (*env)->GetArrayLength(env, bytes);
    if (length == 0) {
        return policy(NULL, 0) == 1 ? JNI_TRUE : JNI_FALSE;
    }
    elements = (*env)->GetByteArrayElements(env, bytes, NULL);
    if (elements == NULL) {
        return JNI_FALSE;
    }
    result = policy((const uint8_t *)elements, (size_t)length);
    (*env)->ReleaseByteArrayElements(env, bytes, elements, JNI_ABORT);
    return result == 1 ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL
Java_pl_proactivelive_app_PortableArchiveNative_nativeIsSupportedLanguage(
        JNIEnv *env,
        jclass class_type,
        jbyteArray language_utf8) {
    (void)class_type;
    return validate_byte_string(env, language_utf8, vena_archive_language_supported);
}

JNIEXPORT jboolean JNICALL
Java_pl_proactivelive_app_PortableArchiveNative_nativeIsValidApiKey(
        JNIEnv *env,
        jclass class_type,
        jbyteArray api_key_utf8) {
    (void)class_type;
    return validate_byte_string(env, api_key_utf8, vena_archive_api_key_valid);
}

JNIEXPORT jboolean JNICALL
Java_pl_proactivelive_app_PortableArchiveNative_nativeIsValidVoiceIdentifier(
        JNIEnv *env,
        jclass class_type,
        jbyteArray voice_utf8) {
    (void)class_type;
    return validate_byte_string(env, voice_utf8, vena_archive_voice_identifier_valid);
}

JNIEXPORT jboolean JNICALL
Java_pl_proactivelive_app_PortableArchiveNative_nativeIsSupportedLiveVideoModel(
        JNIEnv *env,
        jclass class_type,
        jbyteArray model_id_utf8) {
    (void)class_type;
    return validate_byte_string(env, model_id_utf8, vena_live_video_model_supports);
}

JNIEXPORT jint JNICALL
Java_pl_proactivelive_app_PortableArchiveNative_nativeLiveAPIKeyFailoverDecision(
        JNIEnv *env,
        jclass class_type,
        jboolean status_present,
        jint status_code,
        jboolean setup_complete,
        jboolean is_resuming,
        jboolean has_next_key) {
    (void)env;
    (void)class_type;
    return (jint)vena_live_api_key_failover_decision(
            status_present == JNI_TRUE ? 1 : 0,
            (int32_t)status_code,
            setup_complete == JNI_TRUE ? 1 : 0,
            is_resuming == JNI_TRUE ? 1 : 0,
            has_next_key == JNI_TRUE ? 1 : 0);
}
