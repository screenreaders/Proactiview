#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "vena_live_api_key_failover_policy.h"

static int expected_result(const char *text) {
    if (strcmp(text, "none") == 0) return VENA_LIVE_API_KEY_FAILOVER_NONE;
    if (strcmp(text, "try_next") == 0) return VENA_LIVE_API_KEY_FAILOVER_TRY_NEXT;
    if (strcmp(text, "exhausted") == 0) return VENA_LIVE_API_KEY_FAILOVER_EXHAUSTED;
    return -1;
}

int main(int argc, char **argv) {
    FILE *fixture;
    char line[256];
    size_t cases = 0;

    if (argc != 2) {
        fprintf(stderr, "usage: %s CASES.csv\n", argv[0]);
        return 2;
    }
    fixture = fopen(argv[1], "r");
    if (fixture == NULL) {
        perror("open API-key failover corpus");
        return 2;
    }
    if (fgets(line, sizeof(line), fixture) == NULL
            || strcmp(line, "id,status_present,status_code,setup_complete,is_resuming,has_next_key,expected\n") != 0) {
        fprintf(stderr, "invalid API-key failover corpus header\n");
        fclose(fixture);
        return 2;
    }
    while (fgets(line, sizeof(line), fixture) != NULL) {
        char id[64];
        char expected_text[16];
        int status_present;
        int status_code;
        int setup_complete;
        int is_resuming;
        int has_next_key;
        int expected;
        int actual;
        int fields;

        line[strcspn(line, "\r\n")] = '\0';
        if (line[0] == '\0') continue;
        fields = sscanf(line, "%63[^,],%d,%d,%d,%d,%d,%15s", id, &status_present,
                &status_code, &setup_complete, &is_resuming, &has_next_key, expected_text);
        if (fields != 7 || (expected = expected_result(expected_text)) < 0) {
            fprintf(stderr, "invalid API-key failover case at line %zu\n", cases + 2);
            fclose(fixture);
            return 2;
        }
        actual = vena_live_api_key_failover_decision(status_present, status_code,
                setup_complete, is_resuming, has_next_key);
        if (actual != expected) {
            fprintf(stderr, "FAIL %s: expected %s, got %d\n", id, expected_text, actual);
            fclose(fixture);
            return 1;
        }
        printf("PASS %s\n", id);
        cases++;
    }
    fclose(fixture);
    printf("SUMMARY %zu API-key failover cases passed\n", cases);
    return cases == 10 ? 0 : 2;
}
