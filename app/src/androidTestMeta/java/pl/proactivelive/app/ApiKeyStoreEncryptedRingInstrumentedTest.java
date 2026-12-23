package pl.proactivelive.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.content.ContextWrapper;
import android.content.SharedPreferences;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

import org.junit.Test;
import org.junit.runner.RunWith;

@RunWith(AndroidJUnit4.class)
public final class ApiKeyStoreEncryptedRingInstrumentedTest {
    @Test
    public void storesRingEncryptedAndPromotesAcceptedKey() throws Exception {
        Context target = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String preferenceName = "api_key_test_" + UUID.randomUUID();
        Context isolated = new ContextWrapper(target) {
            @Override
            public SharedPreferences getSharedPreferences(String name, int mode) {
                return target.getSharedPreferences(preferenceName, mode);
            }
        };
        ApiKeyStore store = new ApiKeyStore(isolated);
        SharedPreferences preferences = store.preferences();
        try {
            List<String> initial = List.of("synthetic_store_alpha", "synthetic_store_beta");
            assertTrue(store.replaceAllIfUnchanged(List.of(), initial));
            assertEquals(initial, store.readAll());
            String ciphertext = preferences.getString("keyring_ciphertext", "");
            assertFalse(ciphertext.contains("synthetic_store_alpha"));
            assertFalse(ciphertext.contains("synthetic_store_beta"));

            assertTrue(store.promoteIfUnchanged(initial, "synthetic_store_beta"));
            assertEquals(List.of("synthetic_store_beta", "synthetic_store_alpha"), store.readAll());
        } finally {
            preferences.edit().clear().commit();
        }
    }

    @Test
    public void conditionalKeyringWritesRejectStaleSnapshots() throws Exception {
        Context target = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String preferenceName = "api_key_cas_test_" + UUID.randomUUID();
        Context isolated = new ContextWrapper(target) {
            @Override
            public SharedPreferences getSharedPreferences(String name, int mode) {
                return target.getSharedPreferences(preferenceName, mode);
            }
        };
        ApiKeyStore store = new ApiKeyStore(isolated);
        SharedPreferences preferences = store.preferences();
        List<String> initial = List.of("synthetic_cas_alpha", "synthetic_cas_beta", "synthetic_cas_gamma");
        List<String> imported = List.of("synthetic_cas_new", "synthetic_cas_beta", "synthetic_cas_gamma");
        try {
            assertTrue(store.replaceAllIfUnchanged(List.of(), initial));
            assertTrue(store.replaceAllIfUnchanged(initial, imported));
            assertFalse(store.promoteIfUnchanged(initial, "synthetic_cas_beta"));
            assertEquals(imported, store.readAll());
            assertTrue(store.promoteIfUnchanged(imported, "synthetic_cas_gamma"));
            assertEquals(List.of("synthetic_cas_gamma", "synthetic_cas_new", "synthetic_cas_beta"),
                    store.readAll());
        } finally {
            preferences.edit().clear().commit();
        }
    }

    @Test
    public void concurrentImportsWithTheSameSnapshotHaveExactlyOneWinner() throws Exception {
        Context target = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String preferenceName = "api_key_race_test_" + UUID.randomUUID();
        Context isolated = new ContextWrapper(target) {
            @Override
            public SharedPreferences getSharedPreferences(String name, int mode) {
                return target.getSharedPreferences(preferenceName, mode);
            }
        };
        ApiKeyStore firstStore = new ApiKeyStore(isolated);
        ApiKeyStore secondStore = new ApiKeyStore(isolated);
        SharedPreferences preferences = firstStore.preferences();
        List<String> snapshot = List.of("synthetic_race_old");
        List<String> firstCandidate = List.of("synthetic_race_first");
        List<String> secondCandidate = List.of("synthetic_race_second");
        ExecutorService workers = Executors.newFixedThreadPool(2);
        CountDownLatch ready = new CountDownLatch(2);
        CountDownLatch start = new CountDownLatch(1);
        try {
            assertTrue(firstStore.replaceAllIfUnchanged(List.of(), snapshot));
            Future<Boolean> first = workers.submit(() -> {
                ready.countDown();
                if (!start.await(5, TimeUnit.SECONDS)) return false;
                return firstStore.replaceAllIfUnchanged(snapshot, firstCandidate);
            });
            Future<Boolean> second = workers.submit(() -> {
                ready.countDown();
                if (!start.await(5, TimeUnit.SECONDS)) return false;
                return secondStore.replaceAllIfUnchanged(snapshot, secondCandidate);
            });
            assertTrue(ready.await(5, TimeUnit.SECONDS));
            start.countDown();
            boolean firstWon = first.get(10, TimeUnit.SECONDS);
            boolean secondWon = second.get(10, TimeUnit.SECONDS);
            assertTrue(firstWon ^ secondWon);
            List<String> stored = firstStore.readAll();
            assertTrue(stored.equals(firstCandidate) || stored.equals(secondCandidate));
        } finally {
            start.countDown();
            workers.shutdownNow();
            preferences.edit().clear().commit();
        }
    }

    @Test
    public void replaceAllIfUnchangedCommitsPreferenceMutationOnlyForMatchingKeyringSnapshot() throws Exception {
        Context target = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String preferenceName = "api_key_model_transaction_" + UUID.randomUUID();
        Context isolated = new ContextWrapper(target) {
            @Override
            public SharedPreferences getSharedPreferences(String name, int mode) {
                return target.getSharedPreferences(preferenceName, mode);
            }
        };
        ApiKeyStore store = new ApiKeyStore(isolated);
        SharedPreferences preferences = store.preferences();
        List<String> initial = List.of("synthetic_model_initial");
        List<String> replacement = List.of("synthetic_model_replacement");
        try {
            assertTrue(store.replaceAllIfUnchanged(List.of(), initial));
            assertTrue(preferences.edit().putString("live_model_id", "old-model").commit());
            assertTrue(store.replaceAllIfUnchanged(initial, replacement,
                    editor -> editor.putString("live_model_id", "gemini-4-live")));
            assertEquals(replacement, store.readAll());
            assertEquals("gemini-4-live", preferences.getString("live_model_id", null));
            assertFalse(store.replaceAllIfUnchanged(initial, List.of("synthetic_model_stale"),
                    editor -> editor.putString("live_model_id", "stale-model")));
            assertEquals("gemini-4-live", preferences.getString("live_model_id", null));
        } finally {
            preferences.edit().clear().commit();
        }
    }

    @Test
    public void updateAndCommitRejectsStaleKeyringSnapshot() throws Exception {
        Context target = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String preferenceName = "api_key_update_race_test_" + UUID.randomUUID();
        Context isolated = new ContextWrapper(target) {
            @Override
            public SharedPreferences getSharedPreferences(String name, int mode) {
                return target.getSharedPreferences(preferenceName, mode);
            }
        };
        ApiKeyStore store = new ApiKeyStore(isolated);
        SharedPreferences preferences = store.preferences();
        List<String> snapshot = List.of("synthetic_update_old_primary", "synthetic_update_second");
        List<String> concurrentReplacement = List.of("synthetic_update_new_primary", "synthetic_update_second");
        try {
            assertTrue(store.replaceAllIfUnchanged(List.of(), snapshot));
            assertTrue(store.replaceAllIfUnchanged(snapshot, concurrentReplacement));
            assertFalse(store.updateAndCommit(snapshot, snapshot.get(0), editor ->
                    editor.putString("test_setting", "stale")));
            assertEquals(concurrentReplacement, store.readAll());
            assertEquals(null, preferences.getString("test_setting", null));
        } finally {
            preferences.edit().clear().commit();
        }
    }

    @Test
    public void updateAndCommitPersistsUnrelatedSettingsWithEncryptedKeyring() throws Exception {
        Context target = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String preferenceName = "api_key_update_test_" + UUID.randomUUID();
        Context isolated = new ContextWrapper(target) {
            @Override
            public SharedPreferences getSharedPreferences(String name, int mode) {
                return target.getSharedPreferences(preferenceName, mode);
            }
        };
        ApiKeyStore store = new ApiKeyStore(isolated);
        SharedPreferences preferences = store.preferences();
        List<String> initial = List.of("synthetic_update_initial", "synthetic_update_secondary");
        try {
            assertTrue(store.replaceAllIfUnchanged(List.of(), initial));
            assertTrue(store.updateAndCommit(initial, "synthetic_update_primary",
                    editor -> editor.putString("test_setting", "saved")));
            assertEquals(List.of("synthetic_update_primary", "synthetic_update_secondary"), store.readAll());
            String ciphertext = preferences.getString("keyring_ciphertext", "");
            assertFalse(ciphertext.contains("synthetic_update_primary"));
            assertFalse(ciphertext.contains("synthetic_update_secondary"));
            assertEquals("saved", preferences.getString("test_setting", null));
        } finally {
            preferences.edit().clear().commit();
        }
    }
}
