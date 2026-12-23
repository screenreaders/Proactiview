import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
JAVA = ROOT / "app/src/main/java/pl/proactivelive/app"


def method_body(source: str, marker: str) -> str:
    start = source.index(marker)
    opening = source.index("{", start)
    depth = 0
    for index in range(opening, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                return source[opening + 1:index]
    raise AssertionError(f"unclosed method body: {marker}")


class AndroidMultiAPIKeyImportContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.main = (JAVA / "MainActivity.java").read_text(encoding="utf-8")
        cls.service = (JAVA / "CallService.java").read_text(encoding="utf-8")
        cls.active = (JAVA / "ActiveCall.java").read_text(encoding="utf-8")
        cls.live = (JAVA / "GeminiLive.java").read_text(encoding="utf-8")
        cls.store = (JAVA / "ApiKeyStore.java").read_text(encoding="utf-8")
        cls.validator = (JAVA / "GeminiAPIKeyValidator.java").read_text(encoding="utf-8")
        cls.importer = (JAVA / "GeminiAPIKeyImport.java").read_text(encoding="utf-8")

    def test_import_labels_and_status_are_localized_in_all_14_resource_sets(self):
        resource_sets = sorted((ROOT / "app/src/main/res").glob("values*/strings.xml"))
        self.assertEqual(14, len(resource_sets))
        required = ("key_import_file", "key_importing", "key_import_help", "key_imported", "key_import_failed")
        for path in resource_sets:
            text = path.read_text(encoding="utf-8")
            for name in required:
                self.assertIn(f'<string name="{name}">', text, path.as_posix())

    def test_api_key_file_import_is_available_from_welcome_and_settings(self):
        welcome = method_body(self.main, "private void showWelcome(")
        settings = method_body(self.main, "private void showSettings(")
        for body in (welcome, settings):
            self.assertIn("R.string.key_import_file", body)
            self.assertIn("R.string.key_import_help", body)
            self.assertIn("pickApiKeys", body)

    def test_import_helper_parses_validates_all_and_merges_before_storage(self):
        prepare = method_body(self.importer, "static List<String> prepare(")
        self.assertIn("GeminiAPIKeyFileParser.parse(bytes)", prepare)
        self.assertIn("GeminiAPIKeyFileParser.normalize(candidates)", prepare)
        self.assertIn("validator.validateAll(imported)", prepare)
        self.assertLess(prepare.index("validator.validateAll(imported)"), prepare.index("return normalizedCandidates"))

    def test_all_android_keyring_writes_use_the_atomic_store_api(self):
        self.assertIn("keys.updateAndCommit(expectedKeyRing.keys(), value, mutation)", self.main)
        self.assertIn("keys.updateAndCommit(List.of(), value", self.main)
        self.assertRegex(self.main, r"keys\.replaceAllIfUnchanged\(existing,\s*candidates,\s*\w+\s*->")
        self.assertIn("apiKeyStore.promoteIfUnchanged(callAPIKeys, acceptedKey)", self.active)
        self.assertNotRegex(self.main, r"\bkeys\.(?:update|promote|replaceAll)\(")
        self.assertNotRegex(self.active, r"apiKeyStore\.(?:update|promote|replaceAll)\(")

    def test_settings_import_stores_only_after_validation_with_atomic_snapshot_check(self):
        handler = method_body(self.main, "private void importApiKeyFile(")
        self.assertIn("GeminiAPIKeyImport.prepare", handler)
        self.assertIn("keys.readAll()", handler)
        self.assertRegex(handler, r"keys\.replaceAllIfUnchanged\(existing,\s*candidates,\s*\w+\s*->")
        self.assertNotIn("if (!keys.readAll().equals(existing))", handler)
        self.assertNotIn("editorValue.commit()", handler)
        self.assertIn("R.string.key_import_failed", handler)
        validation_index = handler.index("GeminiAPIKeyImport.prepare")
        store_index = handler.index("keys.replaceAllIfUnchanged(existing, candidates,")
        self.assertLess(validation_index, store_index)

    def test_backup_key_import_validates_before_atomic_snapshot_write(self):
        backup = method_body(self.main, "private void importBackup(")
        self.assertIn("keys.readAll()", backup)
        self.assertIn("newGeminiAPIKeyValidator().validateAll(List.of(key))", backup)
        self.assertIn("keys.updateAndCommit(expectedKeys, key, mutation)", backup)
        self.assertLess(backup.index("newGeminiAPIKeyValidator().validateAll(List.of(key))"),
                        backup.index("keys.updateAndCommit(expectedKeys, key, mutation)"))
        self.assertIn("history.importConversations(backup.conversations())", backup)
        self.assertLess(backup.index("keys.updateAndCommit(expectedKeys, key, mutation)"),
                        backup.index("history.importConversations(backup.conversations())"))

    def test_production_call_path_passes_complete_keyring_to_live_transport(self):
        connect = method_body(self.main, "private void connect(")
        start_call = method_body(self.main, "private void startCall(")
        begin = method_body(self.service, "ActiveCall begin(")
        start = method_body(self.active, "void start(List<String> keys)")
        self.assertIn("load(keys::readAll", connect)
        self.assertIn("startCall(apiKeys", connect)
        self.assertIn("callService.begin(\n                apiKeys", start_call)
        self.assertIn("call.start(keys)", begin)
        self.assertIn("gemini.start(apiKeys)", start)

    def test_android_import_requires_the_model_used_by_live_transport(self):
        setup = method_body(self.live, "static JSONObject setup(String modelId,")
        default_setup = method_body(self.live, "static JSONObject setup(String instruction,")
        validator = method_body(self.validator, "private void validateOne(")
        self.assertIn('static final String REQUIRED_MODEL_ID = "gemini-4-live";', self.validator)
        self.assertIn("PortableArchiveNative.isSupportedLiveVideoModel(modelId)", setup)
        self.assertIn("models/\" + modelId", self.live)
        self.assertIn("GeminiAPIKeyValidator.REQUIRED_MODEL_ID", default_setup)
        self.assertIn("REQUIRED_MODEL_ID.equals(modelId)", validator)

    def test_shared_failover_and_successful_key_promotion_are_wired(self):
        failure_marker = "public void onFailure(WebSocket webSocket"
        failure_start = self.live.rindex(failure_marker)
        failure = method_body(self.live[failure_start:], failure_marker)
        accepted = method_body(self.active, "public void onApiKeyAccepted(int index)")
        self.assertIn("PortableArchiveNative.liveAPIKeyFailoverDecision", failure)
        self.assertIn("activeAPIKeyIndex++", failure)
        self.assertIn("apiKeyStore.promoteIfUnchanged(callAPIKeys, acceptedKey)", accepted)
        self.assertNotIn("apiKeyStore.readAll()", accepted)
        self.assertNotIn("apiKeyStore.promote(editor", accepted)
        self.assertIn("synchronized (LOCK)", self.store)
        self.assertIn("replaceAllIfUnchanged", self.store)
        self.assertIn("promoteIfUnchanged", self.store)


if __name__ == "__main__":
    unittest.main()
