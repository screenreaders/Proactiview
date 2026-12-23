package pl.proactivelive.app;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import org.json.JSONArray;
import org.json.JSONException;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.List;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

final class ApiKeyStore {
    @FunctionalInterface
    interface PreferenceMutation {
        void apply(SharedPreferences.Editor editor);
    }

    private static final String PROVIDER = "AndroidKeyStore";
    private static final String LEGACY_ALIAS = "gemini_api_key";
    private static final String RING_ALIAS = "gemini_api_keys";
    private static final String CIPHER = "AES/GCM/NoPadding";
    private static final String VALUE = "ciphertext";
    private static final String IV = "iv";
    private static final String RING_VALUE = "keyring_ciphertext";
    private static final String RING_IV = "keyring_iv";
    // Serialize keyring read/modify/write transactions across all store instances in this process.
    private static final Object LOCK = new Object();

    private final SharedPreferences preferences;

    ApiKeyStore(Context context) {
        preferences = context.getSharedPreferences("private_settings", Context.MODE_PRIVATE);
    }

    SharedPreferences preferences() {
        return preferences;
    }

    boolean hasKey() {
        return preferences.contains(RING_VALUE) || preferences.contains(VALUE);
    }

    String read() throws GeneralSecurityException, IOException {
        List<String> keys = readAll();
        return keys.isEmpty() ? null : keys.get(0);
    }

    List<String> readAll() throws GeneralSecurityException, IOException {
        synchronized (LOCK) {
            if (preferences.contains(RING_VALUE)) {
                String plaintext = decrypt(RING_ALIAS, RING_IV, RING_VALUE);
                try {
                    JSONArray stored = new JSONArray(plaintext);
                    List<String> keys = new ArrayList<>(stored.length());
                    for (int index = 0; index < stored.length(); index++) keys.add(stored.getString(index));
                    return GeminiAPIKeyFileParser.normalize(keys);
                } catch (JSONException | IllegalArgumentException error) {
                    throw new GeneralSecurityException("Stored API key set is invalid", error);
                }
            }
            if (!preferences.contains(VALUE)) return List.of();
            String legacy = decrypt(LEGACY_ALIAS, IV, VALUE);
            try {
                return GeminiAPIKeyFileParser.normalize(List.of(legacy));
            } catch (IllegalArgumentException error) {
                throw new GeneralSecurityException("Stored API key is invalid", error);
            }
        }
    }

    boolean replaceAllIfUnchanged(List<String> expected, List<String> replacement)
            throws GeneralSecurityException, IOException {
        return replaceAllIfUnchanged(expected, replacement, editor -> { });
    }

    boolean replaceAllIfUnchanged(List<String> expected, List<String> replacement, PreferenceMutation mutation)
            throws GeneralSecurityException, IOException {
        List<String> expectedKeys = normalizeOrEmpty(expected);
        List<String> replacementKeys = normalizeOrEmpty(replacement);
        synchronized (LOCK) {
            if (!readAll().equals(expectedKeys)) return false;
            SharedPreferences.Editor editor = preferences.edit();
            mutation.apply(editor);
            writeAll(editor, replacementKeys);
            return editor.commit();
        }
    }

    boolean promoteIfUnchanged(List<String> expected, String acceptedKey)
            throws GeneralSecurityException, IOException {
        List<String> expectedKeys = normalizeOrEmpty(expected);
        synchronized (LOCK) {
            List<String> current = readAll();
            if (!current.equals(expectedKeys)) return false;
            List<String> promoted = withPromoted(current, acceptedKey);
            if (promoted.equals(current)) return current.contains(acceptedKey);
            SharedPreferences.Editor editor = preferences.edit();
            writeAll(editor, promoted);
            return editor.commit();
        }
    }

    boolean updateAndCommit(List<String> expected, String value, PreferenceMutation mutation)
            throws GeneralSecurityException, IOException {
        List<String> expectedKeys = normalizeOrEmpty(expected);
        synchronized (LOCK) {
            List<String> current = readAll();
            if (!current.equals(expectedKeys)) return false;
            List<String> updated = withPrimary(current, value);
            SharedPreferences.Editor editor = preferences.edit();
            mutation.apply(editor);
            writeAll(editor, updated);
            return editor.commit();
        }
    }

    private void writeAll(SharedPreferences.Editor editor, List<String> values)
            throws GeneralSecurityException, IOException {
        if (values.isEmpty()) {
            editor.remove(RING_IV).remove(RING_VALUE).remove(IV).remove(VALUE);
            return;
        }
        List<String> keys = GeminiAPIKeyFileParser.normalize(values);
        JSONArray json = new JSONArray();
        for (String value : keys) json.put(value);
        EncryptedValue encrypted = encrypt(RING_ALIAS, json.toString());
        editor.putString(RING_IV, encrypted.iv())
                .putString(RING_VALUE, encrypted.value())
                .remove(IV).remove(VALUE);
    }

    private static List<String> normalizeOrEmpty(List<String> values) {
        return values == null || values.isEmpty()
                ? List.of()
                : GeminiAPIKeyFileParser.normalize(values);
    }


    private String decrypt(String alias, String ivName, String valueName)
            throws GeneralSecurityException, IOException {
        KeyStore store = loadKeyStore();
        SecretKey key = (SecretKey) store.getKey(alias, null);
        if (key == null) throw new GeneralSecurityException("Key unavailable");
        Cipher cipher = Cipher.getInstance(CIPHER);
        cipher.init(Cipher.DECRYPT_MODE, key,
                new GCMParameterSpec(128, Base64.decode(preferences.getString(ivName, ""), Base64.DEFAULT)));
        byte[] plain = cipher.doFinal(Base64.decode(preferences.getString(valueName, ""), Base64.DEFAULT));
        return new String(plain, StandardCharsets.UTF_8);
    }

    private EncryptedValue encrypt(String alias, String value) throws GeneralSecurityException, IOException {
        KeyStore store = loadKeyStore();
        SecretKey key = (SecretKey) store.getKey(alias, null);
        Cipher cipher = Cipher.getInstance(CIPHER);
        if (key == null) key = generateKey(alias);
        try {
            cipher.init(Cipher.ENCRYPT_MODE, key);
        } catch (java.security.InvalidKeyException error) {
            store.deleteEntry(alias);
            cipher.init(Cipher.ENCRYPT_MODE, generateKey(alias));
        }
        byte[] encrypted = cipher.doFinal(value.getBytes(StandardCharsets.UTF_8));
        return new EncryptedValue(Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP),
                Base64.encodeToString(encrypted, Base64.NO_WRAP));
    }

    private KeyStore loadKeyStore() throws GeneralSecurityException, IOException {
        KeyStore store = KeyStore.getInstance(PROVIDER);
        store.load(null);
        return store;
    }

    private SecretKey generateKey(String alias) throws GeneralSecurityException {
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER);
        generator.init(new KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build());
        return generator.generateKey();
    }

    static List<String> withPrimary(List<String> stored, String primary) {
        if (primary == null || primary.trim().isEmpty()) return List.of();
        String normalizedPrimary = GeminiAPIKeyFileParser.normalize(List.of(primary)).get(0);
        List<String> current = stored == null || stored.isEmpty()
                ? List.of()
                : GeminiAPIKeyFileParser.normalize(stored);
        List<String> updated = new ArrayList<>();
        updated.add(normalizedPrimary);
        if (current.isEmpty()) return List.copyOf(updated);
        if (current.contains(normalizedPrimary)) {
            for (String value : current) {
                if (!value.equals(normalizedPrimary)) updated.add(value);
            }
        } else {
            updated.addAll(current.subList(1, current.size()));
        }
        return GeminiAPIKeyFileParser.normalize(updated);
    }

    static List<String> withPromoted(List<String> stored, String key) {
        if (stored == null || stored.isEmpty()) return List.of();
        List<String> current = GeminiAPIKeyFileParser.normalize(stored);
        if (key == null) return current;
        String normalizedKey = GeminiAPIKeyFileParser.normalize(List.of(key)).get(0);
        if (!current.contains(normalizedKey)) return current;
        return withPrimary(current, normalizedKey);
    }

    private record EncryptedValue(String iv, String value) {}
}
