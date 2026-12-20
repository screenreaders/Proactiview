#ifndef VENA_TRANSCRIPT_CHUNKER_H
#define VENA_TRANSCRIPT_CHUNKER_H

#include <stddef.h>
#include <stdint.h>

typedef enum vena_transcript_chunk_result {
    VENA_TRANSCRIPT_CHUNK_INVALID_ARGUMENT = -1,
    VENA_TRANSCRIPT_CHUNK_WAIT = 0,
    VENA_TRANSCRIPT_CHUNK_READY = 1
} vena_transcript_chunk_result;

/* Returns byte offsets into valid UTF-8 input; max/min thresholds count UTF-16 units. */
int32_t vena_transcript_chunk_next(
    const uint8_t *pending_utf8,
    size_t pending_length,
    int32_t finishing,
    size_t *chunk_start,
    size_t *chunk_end,
    size_t *consumed_length);

#endif
