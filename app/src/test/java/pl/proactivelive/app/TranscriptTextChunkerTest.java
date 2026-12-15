package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.util.List;
import org.junit.Test;

public final class TranscriptTextChunkerTest {
    @Test
    public void emitsACompleteSentenceAndKeepsTheNextPartialSentence() {
        TranscriptTextChunker chunker = new TranscriptTextChunker();

        assertEquals(List.of("Hello, world."), chunker.append("Hello, world. Next"));
        assertEquals(List.of("Next question?"), chunker.append(" question?"));
        assertTrue(chunker.finishTurn().isEmpty());
    }

    @Test
    public void flushesLongStreamingTextAtAWordBoundary() {
        TranscriptTextChunker chunker = new TranscriptTextChunker();
        String text = "word ".repeat(30).trim();

        List<String> spoken = chunker.append(text);
        assertTrue(spoken.size() >= 1);
        spoken.addAll(chunker.finishTurn());

        assertEquals(text, String.join(" ", spoken));
    }

    @Test
    public void finishTurnFlushesRemainingTextAndClearDiscardsInterruptedText() {
        TranscriptTextChunker chunker = new TranscriptTextChunker();
        assertTrue(chunker.append("unfinished answer").isEmpty());
        assertEquals(List.of("unfinished answer"), chunker.finishTurn());

        assertTrue(chunker.append("stale partial").isEmpty());
        chunker.clear();
        assertEquals(List.of("fresh answer."), chunker.append("fresh answer."));
        assertTrue(chunker.finishTurn().isEmpty());
    }
}
