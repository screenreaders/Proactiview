#ifndef VENA_ARCHIVE_POLICY_H
#define VENA_ARCHIVE_POLICY_H

#include <stddef.h>
#include <stdint.h>

typedef enum vena_archive_validation_result {
    VENA_ARCHIVE_VALID = 0,
    VENA_ARCHIVE_INVALID_ARGUMENT = 1,
    VENA_ARCHIVE_INVALID_CONVERSATION_ID = 2,
    VENA_ARCHIVE_INVALID_CONVERSATION_DATE = 3,
    VENA_ARCHIVE_DUPLICATE_CONVERSATION_ID = 4
} vena_archive_validation_result;

/* Shared deterministic rule for one already-parsed archive conversation. */
int32_t vena_archive_validate_conversation(
    const uint8_t *uuid_bytes,
    size_t uuid_length,
    int64_t updated_at_ms);

/* Validates a packed array of 16-byte UUIDs and parallel millisecond timestamps. */
int32_t vena_archive_validate_conversations(
    const uint8_t *uuid_bytes,
    size_t uuid_bytes_length,
    const int64_t *updated_at_ms,
    size_t conversation_count);

/* Shared settings checks. Empty API keys are allowed for keyless archives. */
int32_t vena_archive_language_supported(const uint8_t *language_utf8, size_t language_length);
int32_t vena_archive_api_key_valid(const uint8_t *api_key_utf8, size_t api_key_length);
int32_t vena_archive_voice_identifier_valid(const uint8_t *voice_utf8, size_t voice_length);

#endif
