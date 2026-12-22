#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "vena_live_frame_rate_policy.h"

static int parse_i64(const char *text, int64_t *value) {
    char *end = NULL;
    long long parsed;

    if (strcmp(text, "no_frame") == 0) {
        *value = VENA_LIVE_FRAME_RATE_NO_PREVIOUS;
        return 1;
    }
    errno = 0;
    parsed = strtoll(text, &end, 10);
    if (errno != 0 || end == text || *end != '\0') {
        return 0;
    }
    *value = (int64_t)parsed;
    return 1;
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
        perror("open frame-rate corpus");
        return 2;
    }
    if (fgets(line, sizeof(line), fixture) == NULL
            || strcmp(line, "id,last_uptime_ns,now_uptime_ns,expected\n") != 0) {
        fprintf(stderr, "invalid frame-rate corpus header\n");
        fclose(fixture);
        return 2;
    }
    while (fgets(line, sizeof(line), fixture) != NULL) {
        char id[64];
        char last_text[32];
        char now_text[32];
        char expected_text[16];
        int64_t last_uptime_ns;
        int64_t now_uptime_ns;
        int expected;
        int actual;
        int fields;

        line[strcspn(line, "\r\n")] = '\0';
        if (line[0] == '\0') {
            continue;
        }
        fields = sscanf(line, "%63[^,],%31[^,],%31[^,],%15s",
                id, last_text, now_text, expected_text);
        if (fields != 4 || !parse_i64(last_text, &last_uptime_ns)
                || !parse_i64(now_text, &now_uptime_ns)) {
            fprintf(stderr, "invalid frame-rate case at line %zu\n", cases + 2);
            fclose(fixture);
            return 2;
        }
        if (strcmp(expected_text, "allow") == 0) {
            expected = 1;
        } else if (strcmp(expected_text, "deny") == 0) {
            expected = 0;
        } else {
            fprintf(stderr, "invalid expected value at line %zu\n", cases + 2);
            fclose(fixture);
            return 2;
        }
        actual = vena_live_frame_rate_can_publish(last_uptime_ns, now_uptime_ns);
        if (actual != expected) {
            fprintf(stderr, "FAIL %s: expected %s, got %s\n", id,
                    expected ? "allow" : "deny", actual ? "allow" : "deny");
            fclose(fixture);
            return 1;
        }
        printf("PASS %s\n", id);
        cases++;
    }
    fclose(fixture);
    if (vena_live_frame_rate_maximum_fps() != 1) {
        fprintf(stderr, "FAIL maximum FPS: expected 1, got %u\n",
                (unsigned)vena_live_frame_rate_maximum_fps());
        return 1;
    }
    printf("PASS maximum FPS is 1\n");
    printf("SUMMARY %zu frame-rate cases passed\n", cases);
    return cases == 13 ? 0 : 2;
}
