#include "include/vena_archive_policy.h"

#include <string.h>
#include <stdlib.h>

#define VENA_MIN_CONVERSATION_DATE_MS INT64_C(-62135596800000)
#define VENA_MAX_CONVERSATION_DATE_MS INT64_C(253402300799999)
#define VENA_UUID_BYTE_LENGTH ((size_t)16)

static int32_t decode_utf8_scalar(
    const uint8_t *text,
    size_t length,
    size_t *offset,
    uint32_t *scalar) {
    uint8_t first;
    uint8_t second;
    uint8_t third;
    uint8_t fourth;
    size_t remaining;

    if (text == NULL || offset == NULL || scalar == NULL || *offset >= length) {
        return 0;
    }
    remaining = length - *offset;
    first = text[*offset];
    if (first <= 0x7f) {
        *scalar = first;
        *offset += 1;
        return 1;
    }
    if (first >= 0xc2 && first <= 0xdf && remaining >= 2) {
        second = text[*offset + 1];
        if ((second & 0xc0) != 0x80) return 0;
        *scalar = ((uint32_t)(first & 0x1f) << 6) | (uint32_t)(second & 0x3f);
        *offset += 2;
        return 1;
    }
    if (first >= 0xe0 && first <= 0xef && remaining >= 3) {
        second = text[*offset + 1];
        third = text[*offset + 2];
        if ((second & 0xc0) != 0x80 || (third & 0xc0) != 0x80
                || (first == 0xe0 && second < 0xa0)
                || (first == 0xed && second >= 0xa0)) return 0;
        *scalar = ((uint32_t)(first & 0x0f) << 12)
            | ((uint32_t)(second & 0x3f) << 6)
            | (uint32_t)(third & 0x3f);
        *offset += 3;
        return 1;
    }
    if (first >= 0xf0 && first <= 0xf4 && remaining >= 4) {
        second = text[*offset + 1];
        third = text[*offset + 2];
        fourth = text[*offset + 3];
        if ((second & 0xc0) != 0x80 || (third & 0xc0) != 0x80 || (fourth & 0xc0) != 0x80
                || (first == 0xf0 && second < 0x90)
                || (first == 0xf4 && second > 0x8f)) return 0;
        *scalar = ((uint32_t)(first & 0x07) << 18)
            | ((uint32_t)(second & 0x3f) << 12)
            | ((uint32_t)(third & 0x3f) << 6)
            | (uint32_t)(fourth & 0x3f);
        *offset += 4;
        return 1;
    }
    return 0;
}

int32_t vena_archive_validate_conversation(
    const uint8_t *uuid_bytes,
    size_t uuid_length,
    int64_t updated_at_ms) {
    size_t index;
    uint8_t aggregate = 0;

    if (uuid_bytes == NULL || uuid_length != VENA_UUID_BYTE_LENGTH) {
        return VENA_ARCHIVE_INVALID_ARGUMENT;
    }

    for (index = 0; index < VENA_UUID_BYTE_LENGTH; ++index) {
        aggregate |= uuid_bytes[index];
    }
    if (aggregate == 0) {
        return VENA_ARCHIVE_INVALID_CONVERSATION_ID;
    }

    if (updated_at_ms < VENA_MIN_CONVERSATION_DATE_MS
            || updated_at_ms > VENA_MAX_CONVERSATION_DATE_MS) {
        return VENA_ARCHIVE_INVALID_CONVERSATION_DATE;
    }

    return VENA_ARCHIVE_VALID;
}

static uint64_t hash_conversation_id(const uint8_t *uuid_bytes) {
    uint64_t hash = UINT64_C(1469598103934665603);
    size_t index;
    for (index = 0; index < VENA_UUID_BYTE_LENGTH; ++index) {
        hash ^= uuid_bytes[index];
        hash *= UINT64_C(1099511628211);
    }
    return hash;
}

int32_t vena_archive_validate_conversations(
    const uint8_t *uuid_bytes,
    size_t uuid_bytes_length,
    const int64_t *updated_at_ms,
    size_t conversation_count) {
    size_t table_capacity = 1;
    size_t target_capacity;
    size_t *table;
    size_t index;

    if (conversation_count == 0) {
        return uuid_bytes_length == 0 ? VENA_ARCHIVE_VALID : VENA_ARCHIVE_INVALID_ARGUMENT;
    }
    if (uuid_bytes == NULL || updated_at_ms == NULL
            || conversation_count > SIZE_MAX / VENA_UUID_BYTE_LENGTH
            || uuid_bytes_length != conversation_count * VENA_UUID_BYTE_LENGTH
            || conversation_count > SIZE_MAX / 2) {
        return VENA_ARCHIVE_INVALID_ARGUMENT;
    }

    target_capacity = conversation_count * 2;
    while (table_capacity < target_capacity) {
        if (table_capacity > SIZE_MAX / 2) return VENA_ARCHIVE_INVALID_ARGUMENT;
        table_capacity *= 2;
    }
    if (table_capacity > SIZE_MAX / sizeof(*table)) return VENA_ARCHIVE_INVALID_ARGUMENT;
    table = (size_t *)calloc(table_capacity, sizeof(*table));
    if (table == NULL) return VENA_ARCHIVE_INVALID_ARGUMENT;

    for (index = 0; index < conversation_count; ++index) {
        const uint8_t *current_id = uuid_bytes + index * VENA_UUID_BYTE_LENGTH;
        int32_t result = vena_archive_validate_conversation(
            current_id, VENA_UUID_BYTE_LENGTH, updated_at_ms[index]);
        size_t slot;

        if (result != VENA_ARCHIVE_VALID) {
            free(table);
            return result;
        }
        slot = (size_t)hash_conversation_id(current_id) & (table_capacity - 1);
        while (table[slot] != 0) {
            size_t previous_index = table[slot] - 1;
            const uint8_t *previous_id = uuid_bytes + previous_index * VENA_UUID_BYTE_LENGTH;
            if (memcmp(current_id, previous_id, VENA_UUID_BYTE_LENGTH) == 0) {
                free(table);
                return VENA_ARCHIVE_DUPLICATE_CONVERSATION_ID;
            }
            slot = (slot + 1) & (table_capacity - 1);
        }
        table[slot] = index + 1;
    }

    free(table);
    return VENA_ARCHIVE_VALID;
}

int32_t vena_archive_language_supported(const uint8_t *language_utf8, size_t language_length) {
    static const char *const supported_languages[] = {
        "ar", "bn", "de", "en", "es", "fr", "hi", "id", "ja", "pl", "pt", "ru", "ur", "zh-Hans"
    };
    size_t index;

    if (language_utf8 == NULL || language_length == 0) {
        return 0;
    }
    for (index = 0; index < sizeof(supported_languages) / sizeof(supported_languages[0]); ++index) {
        const char *candidate = supported_languages[index];
        size_t candidate_length = strlen(candidate);
        if (language_length == candidate_length
                && memcmp(language_utf8, candidate, candidate_length) == 0) {
            return 1;
        }
    }
    return 0;
}

int32_t vena_archive_api_key_valid(const uint8_t *api_key_utf8, size_t api_key_length) {
    size_t index;

    if (api_key_length == 0) {
        return 1;
    }
    if (api_key_utf8 == NULL) {
        return 0;
    }
    for (index = 0; index < api_key_length; ++index) {
        uint8_t value = api_key_utf8[index];
        int allowed = (value >= 'A' && value <= 'Z')
            || (value >= 'a' && value <= 'z')
            || (value >= '0' && value <= '9')
            || value == '.' || value == '_' || value == '~' || value == '-';
        if (!allowed) {
            return 0;
        }
    }
    return 1;
}

int32_t vena_archive_voice_identifier_valid(const uint8_t *voice_utf8, size_t voice_length) {
    size_t offset = 0;
    size_t utf16_units = 0;
    size_t scalar_count = 0;
    uint32_t first_scalar = 0;
    uint32_t last_scalar = 0;

    if (voice_length == 0) {
        return 1;
    }
    if (voice_utf8 == NULL) {
        return 0;
    }
    while (offset < voice_length) {
        uint32_t scalar;
        size_t scalar_units;
        if (!decode_utf8_scalar(voice_utf8, voice_length, &offset, &scalar)) {
            return 0;
        }
        if (scalar <= 0x1f || (scalar >= 0x7f && scalar <= 0x9f)) {
            return 0;
        }
        if (scalar_count == 0) {
            first_scalar = scalar;
        }
        last_scalar = scalar;
        scalar_units = scalar > 0xffff ? 2 : 1;
        utf16_units += scalar_units;
        if (utf16_units > 256) {
            return 0;
        }
        ++scalar_count;
    }
    return scalar_count == 0 || (first_scalar > 0x20 && last_scalar > 0x20);
}
