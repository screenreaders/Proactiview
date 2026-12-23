from pathlib import Path
import unittest

SOURCE = Path(__file__).parents[1] / "Apple/Sources/App/AppModel.swift"


class IOSModelRefreshContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        text = SOURCE.read_text()
        cls.body = text.split("    func refreshLiveModels() async {", 1)[1].split("\n    }", 1)[0]

    def test_refresh_rejects_stale_request_and_tracks_loading_owner(self):
        self.assertIn("liveModelsRefreshGeneration", self.body)
        self.assertIn("generation == liveModelsRefreshGeneration", self.body)
        self.assertIn("keyStore.readAll()", self.body)
        self.assertIn("currentKeys == keys", self.body)
        self.assertIn("isLoadingLiveModels = false", self.body)

    def test_changed_key_clears_stale_models_and_loading_state(self):
        guard = "guard currentKeys == keys else {"
        self.assertIn(guard, self.body)
        stale_key_branch = self.body.split(guard, 1)[1].split("\n            }", 1)[0]
        self.assertIn("liveModels = []", stale_key_branch)
        self.assertIn("isLoadingLiveModels = false", stale_key_branch)

    def test_settings_entry_refreshes_live_models(self):
        root_view = (SOURCE.parent / "RootView.swift").read_text()
        settings_view = root_view.split("private struct SettingsView:", 1)[1]
        settings_task = settings_view.split("        .task {", 1)[1].split("        .onChange(of: draft)", 1)[0]
        self.assertIn("await model.refreshLiveModels()", settings_task)

    def test_successful_keyring_import_supersedes_old_model_refresh(self):
        app_model = SOURCE.read_text()
        method = app_model.split(
            "    func testAndSaveAPIKeys(from data: Data, appending: Bool) async throws -> Int {", 1
        )[1].split("\n    }", 1)[0]
        write = method.split("keyStore.replaceAllIfUnchanged", 1)[1]
        self.assertIn("liveModelsRefreshGeneration = UUID()", write)
        self.assertIn("isLoadingLiveModels = false", write)
        self.assertLess(
            write.index("liveModelsRefreshGeneration = UUID()"),
            write.index("await applyLiveModels(commonModels)"),
        )
        tests = (SOURCE.parents[2] / "Tests/AppModelAPIKeyValidationTests.swift").read_text()
        self.assertIn("testKeyImportSupersedesOlderRefreshAndPreservesImportedModels", tests)

    def test_video_model_filter_comes_from_shared_live_core(self):
        catalog = (SOURCE.parent.parent / "Services/GeminiLiveModelCatalog.swift").read_text()
        core_header = (SOURCE.parents[3] / "core/live/include/module.modulemap").read_text()
        self.assertIn("import VenaLiveCore", catalog)
        self.assertIn("vena_live_video_model_supports", catalog)
        self.assertIn("vena_live_video_model_policy.h", core_header)

    def test_model_picker_displays_catalog_label_and_selects_catalog_id(self):
        root_view = (SOURCE.parent / "RootView.swift").read_text()
        settings_view = root_view.split("private struct SettingsView:", 1)[1]
        picker = settings_view.split(
            'Picker(L("settings.live_model"), selection: $draft.liveModelName) {', 1
        )[1].split(".disabled(model.liveModels.isEmpty)", 1)[0]
        self.assertIn("Text(item.displayName)", picker)
        self.assertIn(".tag(item.id)", picker)
        self.assertNotIn("item.name", picker)

    def test_refreshes_the_intersection_for_the_complete_failover_keyring(self):
        self.assertIn("fetchCommonModels(for: keys)", self.body)
        self.assertIn("currentKeys == keys", self.body)

    def test_key_import_intersects_cached_or_refreshed_existing_models_with_new_keys(self):
        app_model = SOURCE.read_text()
        method = app_model.split(
            "    func testAndSaveAPIKeys(from data: Data, appending: Bool) async throws -> Int {", 1
        )[1].split("\n    }", 1)[0]

        self.assertIn("fetchCommonModels(for: importedKeys)", method)
        self.assertIn("if liveModelsAPIKeySnapshot == Set(existingKeys)", method)
        self.assertIn("existingModels = liveModels", method)
        self.assertIn("fetchCommonModels(for: existingKeys)", method)
        self.assertIn("Set(importedModels.map(\\.id))", method)
        self.assertIn("existingModels.filter { importedModelIDs.contains($0.id) }", method)
        self.assertNotIn("fetchCommonModels(for: candidates)", method)

    def test_refresh_failure_preserves_models_only_for_the_same_key_ring(self):
        app_model = SOURCE.read_text()
        refresh = app_model.split("func refreshLiveModels() async {", 1)[1].split(
            "func startConversation(", 1
        )[0]
        fetch_error = refresh.split("models = try await fetchCommonModels(for: keys)", 1)[1].split(
            "guard generation == liveModelsRefreshGeneration else { return }", 1
        )[1].split("guard generation == liveModelsRefreshGeneration else { return }", 1)[0]
        self.assertIn("liveModelsAPIKeySnapshot = nil", fetch_error)
        self.assertNotIn("liveModelsAPIKeySnapshot = nil", refresh.split(
            "let keys: [String]", 1
        )[1].split("do {", 1)[0])

    def test_keychain_read_failure_invalidates_the_cached_model_snapshot(self):
        app_model = SOURCE.read_text()
        refresh = app_model.split("func refreshLiveModels() async {", 1)[1].split(
            "func startConversation(", 1
        )[0]
        keychain_error = refresh.split("keys = try keyStore.readAll()", 1)[1].split(
            "guard !keys.isEmpty else {", 1
        )[0]
        self.assertIn("liveModelsAPIKeySnapshot = nil", keychain_error)
        self.assertIn("liveModels = []", keychain_error)

    def test_diagnostic_promotes_only_when_key_ring_is_unchanged(self):
        app_model = SOURCE.read_text()
        diagnostic = app_model.split("    func runGeminiConnectionDiagnostic() async {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("if !keys.indices.contains(activeKeyIndex)", diagnostic)
        self.assertIn("keyStore.promoteIfUnchanged(", diagnostic)
        self.assertIn("expected: keys", diagnostic)
        self.assertIn("acceptedKey: keys[activeKeyIndex]", diagnostic)
        self.assertNotIn("keyStore.promote(index:", diagnostic)

    def test_keychain_read_failure_is_not_reported_as_empty_catalog(self):
        app_model = SOURCE.read_text()
        refresh = app_model.split("    func refreshLiveModels() async {", 1)[1].split("\n    }", 1)[0]
        self.assertNotIn("(try? keyStore.readAll().first) == key", refresh)
        self.assertIn("presentedError = error.localizedDescription", refresh)

    def test_successful_key_validation_invalidates_older_inflight_saves(self):
        app_model = SOURCE.read_text()
        method = app_model.split("    func testAndSaveAPIKeys(from data: Data, appending: Bool) async throws -> Int {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("apiKeyValidationGeneration", app_model)
        self.assertIn("generation == apiKeyValidationGeneration", method)

    def test_normal_live_connection_promotes_the_key_that_succeeded(self):
        app_model = SOURCE.read_text()
        handler = app_model.split("    private func handle(_ event: GeminiLiveTransport.Event) async {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("case let .apiKeyActivated(index):", handler)
        self.assertIn("guard let activeKeys = activeConnectionAPIKeys, activeKeys.indices.contains(index)", handler)
        self.assertIn("keyStore.promoteIfUnchanged(", handler)
        self.assertIn("expected: activeKeys", handler)
        self.assertIn("acceptedKey: activeKeys[index]", handler)
        self.assertNotIn("keyStore.promote(index:", handler)

    def test_empty_keyring_is_a_valid_expected_snapshot_for_first_import(self):
        store = (SOURCE.parents[1] / "Services/APIKeyStore.swift").read_text()
        tests = (SOURCE.parents[2] / "Tests/AppModelAPIKeyValidationTests.swift").read_text()
        self.assertIn("Self.normalizeExpected(expected)", store)
        normalizer = store.split("private static func normalizeExpected", 1)[1].split("func add(", 1)[0]
        self.assertIn("guard !keys.isEmpty else { return [] }", normalizer)
        self.assertIn("XCTAssertTrue(try store.replaceAllIfUnchanged(expected: [], replacement: initial))", tests)

    def test_key_ring_compare_and_write_have_no_main_actor_suspension(self):
        app_model = SOURCE.read_text()
        self.assertIn("@MainActor\nfinal class AppModel", app_model)
        method = app_model.split(
            "    func testAndSaveAPIKeys(from data: Data, appending: Bool) async throws -> Int {", 1
        )[1].split("\n    }", 1)[0]
        commit = method.split("guard generation == apiKeyValidationGeneration", 1)[1].split(
            "keyStore.replaceAllIfUnchanged", 1
        )[0]
        self.assertNotIn("await ", commit)
        self.assertIn("keyStore.replaceAllIfUnchanged(expected: existingKeys, replacement: candidates)", method)
        self.assertIn("await applyLiveModels(commonModels)", method)
        self.assertIn("testExternalKeyRingChangeDuringValidationDoesNotGetOverwritten", (SOURCE.parents[2] / "Tests/AppModelAPIKeyValidationTests.swift").read_text())
