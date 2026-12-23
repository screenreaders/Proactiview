from __future__ import annotations

import re
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "app/src/main/java/pl/proactivelive/app"
RES = ROOT / "app/src/main/res"


class AndroidDynamicLiveModelContractTests(unittest.TestCase):
    def test_settings_query_and_select_the_common_live_model_catalog(self) -> None:
        main = (APP / "MainActivity.java").read_text(encoding="utf-8")
        start = main.index("private void chooseLiveModel(Button button)")
        end = main.index("\n    private ", start + 1)
        chooser = main[start:end]
        picker_start = main.index("private void showLiveModelPicker(")
        picker_end = main.index("\n    private ", picker_start + 1)
        picker = main[picker_start:picker_end]
        save_start = main.index("private void saveLiveModelSelection(")
        save_end = main.index("\n    private ", save_start + 1)
        save = main[save_start:save_end]
        self.assertTrue("keys.readAll()" in chooser, "Catalog load must use the encrypted keyring")
        self.assertTrue("fetchCommonModels(keySnapshot)" in chooser, "Catalog load must query the common model intersection")
        self.assertTrue("keySnapshot.equals(keys.readAll())" in chooser, "Discard a catalog response after keyring changes")
        self.assertTrue("setSingleChoiceItems(rows, selectedIndex" in picker, "Catalog results must be selectable")
        self.assertTrue("saveLiveModelSelection(button, keySnapshot, models.get(which), uiGeneration)" in picker,
                        "Selecting a row must persist the model ID")
        self.assertTrue("editor -> editor.putString(LIVE_MODEL_PREFERENCE, model.id())" in save,
                        "Persist the selected model ID only while the keyring snapshot still matches")
        self.assertTrue("model.displayName() + \" (\" + model.id() + \")\"" in picker,
                        "The picker must expose the provider display name and stable model ID")
        self.assertTrue("liveModelButton.setEnabled(keys.hasKey())" in main,
                        "Do not offer catalog lookup before a key has been stored")

    def test_selected_model_flows_from_settings_to_the_production_websocket_setup(self) -> None:
        main = (APP / "MainActivity.java").read_text(encoding="utf-8")
        service = (APP / "CallService.java").read_text(encoding="utf-8")
        active = (APP / "ActiveCall.java").read_text(encoding="utf-8")
        live = (APP / "GeminiLive.java").read_text(encoding="utf-8")
        self.assertTrue(re.search(r"preferences\.getString\(\s*LIVE_MODEL_PREFERENCE", main),
                        "MainActivity must read the selected model preference")
        self.assertTrue("apiKeys, liveModelId, instruction" in main, "MainActivity must pass the selected model to CallService")
        self.assertTrue("List<String> keys, String liveModelId" in service, "CallService must accept the selected model")
        self.assertTrue("liveModelId, instruction" in service, "CallService must pass the model to ActiveCall")
        self.assertTrue("new GeminiLive(liveModelId" in active, "ActiveCall must pass the model to GeminiLive")
        self.assertTrue("setup(modelId, instruction, voiceName, handle, seedHistory)" in live,
                        "The production WebSocket callback must use the selected model")
        self.assertTrue('"models/" + modelId' in live, "The setup payload must contain the selected model ID")

    def test_importing_a_replacement_keyring_resets_model_in_the_same_preferences_commit(self) -> None:
        main = (APP / "MainActivity.java").read_text(encoding="utf-8")
        store = (APP / "ApiKeyStore.java").read_text(encoding="utf-8")
        self.assertTrue("replaceAllIfUnchanged(List<String> expected, List<String> replacement," in store,
                        "ApiKeyStore must support mutation in the keyring transaction")
        self.assertTrue("editor.putString(LIVE_MODEL_PREFERENCE, GeminiAPIKeyValidator.REQUIRED_MODEL_ID)" in main,
                        "A changed keyring must reset the selected model")
        self.assertTrue("replaceAllIfUnchanged(existing, candidates," in main,
                        "Imported keyrings must use the atomic replacement overload")
        self.assertTrue("if (updateKey) {\n                        editor.putString(LIVE_MODEL_PREFERENCE" in main,
                        "Changing the single key must reset the model atomically")
        self.assertTrue("if (key != null) {\n                editor.putString(LIVE_MODEL_PREFERENCE" in main,
                        "Restoring a backup key must reset the model atomically")

    def test_model_picker_strings_exist_in_every_android_locale_with_matching_placeholders(self) -> None:
        resources = [RES / "values/strings.xml", *sorted(RES.glob("values-*/strings.xml"))]
        self.assertEqual(14, len(resources))
        required = {
            "settings_live_model",
            "settings_live_model_info",
            "settings_live_model_selected",
            "settings_live_model_loading",
            "settings_live_model_empty",
            "settings_live_model_error",
        }
        placeholder_sets: dict[str, set[str]] = {}
        for path in resources:
            root = ET.parse(path).getroot()
            values = {item.attrib.get("name"): item.text or "" for item in root if item.tag == "string"}
            self.assertTrue(required.issubset(values), f"Missing model strings in {path}")
            for name in required:
                placeholders = set(re.findall(r"%(?:\d+\$)?[a-zA-Z]", values[name]))
                if name in placeholder_sets:
                    self.assertEqual(placeholder_sets[name], placeholders, f"Placeholder drift in {path}:{name}")
                else:
                    placeholder_sets[name] = placeholders


if __name__ == "__main__":
    unittest.main()
