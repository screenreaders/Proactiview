#include "vena_archive_policy.h"

#include <stdio.h>
#include <string.h>

static int expect_result(const char *name, int32_t actual, int32_t expected) {
    if (actual != expected) {
        fprintf(stderr, "FAIL %s: expected %d, received %d\n", name, expected, actual);
        return 1;
    }
    printf("PASS %s\n", name);
    return 0;
}

int main(void) {
    const uint8_t regular_id[16] = {
        0x10, 0x23, 0x45, 0x67, 0x89, 0xab, 0x4c, 0xde,
        0x80, 0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde
    };
    const uint8_t zero_id[16] = {0};
    int failures = 0;

    failures += expect_result("accept valid conversation",
        vena_archive_validate_conversation(regular_id, sizeof(regular_id), 0), VENA_ARCHIVE_VALID);
    failures += expect_result("reject zero conversation UUID",
        vena_archive_validate_conversation(zero_id, sizeof(zero_id), 0), VENA_ARCHIVE_INVALID_CONVERSATION_ID);
    failures += expect_result("accept lower supported date",
        vena_archive_validate_conversation(regular_id, sizeof(regular_id), -62135596800000LL), VENA_ARCHIVE_VALID);
    failures += expect_result("accept upper supported date",
        vena_archive_validate_conversation(regular_id, sizeof(regular_id), 253402300799999LL), VENA_ARCHIVE_VALID);
    failures += expect_result("reject date below supported range",
        vena_archive_validate_conversation(regular_id, sizeof(regular_id), -62135596800001LL), VENA_ARCHIVE_INVALID_CONVERSATION_DATE);
    failures += expect_result("reject date above supported range",
        vena_archive_validate_conversation(regular_id, sizeof(regular_id), 253402300800000LL), VENA_ARCHIVE_INVALID_CONVERSATION_DATE);
    failures += expect_result("reject malformed UUID byte length",
        vena_archive_validate_conversation(regular_id, sizeof(regular_id) - 1, 0), VENA_ARCHIVE_INVALID_ARGUMENT);
    failures += expect_result("reject missing UUID bytes",
        vena_archive_validate_conversation(NULL, sizeof(regular_id), 0), VENA_ARCHIVE_INVALID_ARGUMENT);

    {
        const int64_t valid_date[] = {0};
        const int64_t duplicate_dates[] = {0, 1};
        const int64_t too_early[] = {-62135596800001LL};
        uint8_t duplicate_ids[32];
        uint8_t zero_batch_id[16] = {0};
        memcpy(duplicate_ids, regular_id, sizeof(regular_id));
        memcpy(duplicate_ids + sizeof(regular_id), regular_id, sizeof(regular_id));
        failures += expect_result("accept empty conversation batch",
            vena_archive_validate_conversations(NULL, 0, NULL, 0), VENA_ARCHIVE_VALID);
        failures += expect_result("accept valid conversation batch",
            vena_archive_validate_conversations(regular_id, sizeof(regular_id), valid_date, 1), VENA_ARCHIVE_VALID);
        failures += expect_result("reject duplicate IDs in conversation batch",
            vena_archive_validate_conversations(duplicate_ids, sizeof(duplicate_ids), duplicate_dates, 2),
            VENA_ARCHIVE_DUPLICATE_CONVERSATION_ID);
        failures += expect_result("reject zero UUID in conversation batch",
            vena_archive_validate_conversations(zero_batch_id, sizeof(zero_batch_id), valid_date, 1),
            VENA_ARCHIVE_INVALID_CONVERSATION_ID);
        failures += expect_result("reject out-of-range date in conversation batch",
            vena_archive_validate_conversations(regular_id, sizeof(regular_id), too_early, 1),
            VENA_ARCHIVE_INVALID_CONVERSATION_DATE);
        failures += expect_result("reject mismatched conversation batch lengths",
            vena_archive_validate_conversations(regular_id, sizeof(regular_id) - 1, valid_date, 1),
            VENA_ARCHIVE_INVALID_ARGUMENT);
    }

    {
        const uint8_t english[] = {'e', 'n'};
        const uint8_t simplified_chinese[] = {'z', 'h', '-', 'H', 'a', 'n', 's'};
        const uint8_t unsupported[] = {'x', 'x'};
        const uint8_t embedded_nul[] = {'e', 'n', 0, 'x'};
        const uint8_t valid_key[] = {'a', 'B', '9', '.', '_', '~', '-'};
        const uint8_t invalid_key[] = {'b', 'a', 'd', '@', 'k', 'e', 'y'};
        const uint8_t non_ascii_key[] = {0xc3, 0xa9};
        const uint8_t valid_voice[] = {'K', 'o', 'r', 'e'};
        const uint8_t leading_space_voice[] = {' ', 'K'};
        const uint8_t control_voice[] = {'K', '\n'};
        const uint8_t c1_control_voice[] = {0xc2, 0x80};
        const uint8_t invalid_utf8_voice[] = {0xc0, 0xaf};
        uint8_t emoji_at_limit[512];
        uint8_t emoji_over_limit[516];
        const uint8_t emoji_bytes[] = {0xf0, 0x9f, 0x98, 0x80};
        for (size_t index = 0; index < 128; ++index) {
            memcpy(&emoji_at_limit[index * sizeof(emoji_bytes)], emoji_bytes, sizeof(emoji_bytes));
        }
        memcpy(emoji_over_limit, emoji_at_limit, sizeof(emoji_at_limit));
        memcpy(&emoji_over_limit[sizeof(emoji_at_limit)], emoji_bytes, sizeof(emoji_bytes));

        failures += expect_result("allow empty voice identifier",
            vena_archive_voice_identifier_valid(NULL, 0), 1);
        failures += expect_result("accept valid voice identifier",
            vena_archive_voice_identifier_valid(valid_voice, sizeof(valid_voice)), 1);
        failures += expect_result("reject leading space in voice identifier",
            vena_archive_voice_identifier_valid(leading_space_voice, sizeof(leading_space_voice)), 0);
        failures += expect_result("reject control character in voice identifier",
            vena_archive_voice_identifier_valid(control_voice, sizeof(control_voice)), 0);
        failures += expect_result("reject C1 control in voice identifier",
            vena_archive_voice_identifier_valid(c1_control_voice, sizeof(c1_control_voice)), 0);
        failures += expect_result("accept 256 UTF-16-unit voice identifier",
            vena_archive_voice_identifier_valid(emoji_at_limit, sizeof(emoji_at_limit)), 1);
        failures += expect_result("reject voice identifier above 256 UTF-16 units",
            vena_archive_voice_identifier_valid(emoji_over_limit, sizeof(emoji_over_limit)), 0);
        failures += expect_result("reject invalid UTF-8 voice identifier",
            vena_archive_voice_identifier_valid(invalid_utf8_voice, sizeof(invalid_utf8_voice)), 0);

        failures += expect_result("accept English archive language",
            vena_archive_language_supported(english, sizeof(english)), 1);
        failures += expect_result("accept regional base archive language",
            vena_archive_language_supported(simplified_chinese, sizeof(simplified_chinese)), 1);
        {
            static const char *const supported_languages[] = {
                "ar", "bn", "de", "en", "es", "fr", "hi", "id", "ja", "pl", "pt", "ru", "ur", "zh-Hans"
            };
            for (size_t index = 0;
                    index < sizeof(supported_languages) / sizeof(supported_languages[0]);
                    ++index) {
                const char *language = supported_languages[index];
                failures += expect_result("accept supported archive language",
                    vena_archive_language_supported((const uint8_t *)language, strlen(language)), 1);
            }
        }
        failures += expect_result("reject unsupported archive language",
            vena_archive_language_supported(unsupported, sizeof(unsupported)), 0);
        failures += expect_result("reject embedded NUL in archive language",
            vena_archive_language_supported(embedded_nul, sizeof(embedded_nul)), 0);
        failures += expect_result("allow absent Gemini API key",
            vena_archive_api_key_valid(NULL, 0), 1);
        failures += expect_result("accept allowed Gemini API key characters",
            vena_archive_api_key_valid(valid_key, sizeof(valid_key)), 1);
        failures += expect_result("reject invalid Gemini API key character",
            vena_archive_api_key_valid(invalid_key, sizeof(invalid_key)), 0);
        failures += expect_result("reject non-ASCII Gemini API key bytes",
            vena_archive_api_key_valid(non_ascii_key, sizeof(non_ascii_key)), 0);
    }

    return failures == 0 ? 0 : 1;
}
