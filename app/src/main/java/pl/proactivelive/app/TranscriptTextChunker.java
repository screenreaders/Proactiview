package pl.proactivelive.app;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Buffers streamed transcript fragments into short, speakable units. */
final class TranscriptTextChunker {
    private static final int MAX_PENDING_CHARS = 100;
    private static final int MIN_SPLIT_CHARS = 40;
    private final StringBuilder pending = new StringBuilder();

    List<String> append(String fragment) {
        if (fragment == null || fragment.isEmpty()) return Collections.emptyList();
        pending.append(fragment);
        return drain(false);
    }

    List<String> finishTurn() {
        return drain(true);
    }

    void clear() {
        pending.setLength(0);
    }

    private List<String> drain(boolean finishing) {
        List<String> ready = new ArrayList<>();
        while (pending.length() > 0) {
            int boundary = sentenceBoundary();
            if (boundary >= 0) {
                int end = boundary + 1;
                while (end < pending.length() && Character.isWhitespace(pending.charAt(end))) end++;
                emit(ready, end);
                continue;
            }
            if (pending.length() > MAX_PENDING_CHARS) {
                int split = lastWhitespaceAtOrBefore(MAX_PENDING_CHARS);
                if (split >= MIN_SPLIT_CHARS) {
                    emit(ready, split);
                    continue;
                }
            }
            if (finishing) emit(ready, pending.length());
            break;
        }
        return ready;
    }

    private int sentenceBoundary() {
        for (int i = 0; i < pending.length(); i++) {
            char value = pending.charAt(i);
            if (value == '\n' || value == '.' || value == '?' || value == '!' || value == '。'
                    || value == '？' || value == '！' || value == '؟' || value == '؛') {
                return i;
            }
        }
        return -1;
    }

    private int lastWhitespaceAtOrBefore(int limit) {
        for (int i = Math.min(limit, pending.length() - 1); i >= 0; i--) {
            if (Character.isWhitespace(pending.charAt(i))) return i;
        }
        return -1;
    }

    private void emit(List<String> ready, int end) {
        String chunk = trimWhitespace(pending.substring(0, end));
        if (!chunk.isEmpty()) ready.add(chunk);
        pending.delete(0, end);
        while (pending.length() > 0 && Character.isWhitespace(pending.charAt(0))) pending.deleteCharAt(0);
    }

    private static String trimWhitespace(String value) {
        int start = 0;
        int end = value.length();
        while (start < end && Character.isWhitespace(value.charAt(start))) start++;
        while (end > start && Character.isWhitespace(value.charAt(end - 1))) end--;
        return value.substring(start, end);
    }
}
