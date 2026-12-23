#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "vena_live_video_model_policy.h"

static int decode_hex(const char *text, uint8_t *output, size_t capacity, size_t *length) {
    size_t input_length = strlen(text);
    if (input_length % 2 != 0 || input_length / 2 > capacity) return 0;
    for (size_t index = 0; index < input_length; index += 2) {
        char pair[3] = {text[index], text[index + 1], '\0'};
        char *end = NULL;
        unsigned long value = strtoul(pair, &end, 16);
        if (end != pair + 2 || value > 255) return 0;
        output[index / 2] = (uint8_t)value;
    }
    *length = input_length / 2;
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    FILE *file = fopen(argv[1], "rb");
    if (file == NULL) return 2;
    char line[512];
    if (fgets(line, sizeof(line), file) == NULL
            || strcmp(line, "case,id_hex,expected\n") != 0) {
        fclose(file);
        return 2;
    }
    size_t count = 0;
    while (fgets(line, sizeof(line), file) != NULL) {
        line[strcspn(line, "\r\n")] = '\0';
        char *first_comma = strchr(line, ',');
        if (first_comma == NULL) {
            fclose(file);
            return 2;
        }
        *first_comma = '\0';
        char *hex = first_comma + 1;
        char *second_comma = strchr(hex, ',');
        if (second_comma == NULL) {
            fclose(file);
            return 2;
        }
        *second_comma = '\0';
        int expected = atoi(second_comma + 1);
        uint8_t bytes[128];
        size_t length = 0;
        if (strcmp(hex, "-") != 0 && !decode_hex(hex, bytes, sizeof(bytes), &length)) {
            fclose(file);
            return 2;
        }
        int32_t actual = vena_live_video_model_supports(bytes, length);
        if (actual != expected) {
            fprintf(stderr, "FAIL %s expected=%d actual=%d\n", line, expected, actual);
            fclose(file);
            return 1;
        }
        printf("PASS %s\n", line);
        count++;
    }
    fclose(file);
    if (vena_live_video_model_supports(NULL, 0) != 0) return 1;
    printf("SUMMARY %zu live video model cases passed\n", count);
    return count == 8 ? 0 : 1;
}
