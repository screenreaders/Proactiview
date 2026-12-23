from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
CORE_HEADER = ROOT / "core/archive/include"
CORE_SOURCE = ROOT / "core/archive/vena_archive_policy.c"
LIVE_CORE_HEADER = ROOT / "core/live/include"
LIVE_CORE_SOURCE = ROOT / "core/live/vena_live_api_key_failover_policy.c"
LIVE_VIDEO_MODEL_SOURCE = ROOT / "core/live/vena_live_video_model_policy.c"
CORE_TEST = ROOT / "core/archive/tests/test_archive_policy.c"
JNI_SOURCE = ROOT / "app/src/main/cpp/portable_archive_jni.c"
JAVA_BINDING = ROOT / "app/src/main/java/pl/proactivelive/app/PortableArchiveNative.java"


class SharedArchivePolicyTests(unittest.TestCase):
    def test_c_policy_boundary_corpus(self) -> None:
        compiler = shutil.which("cc")
        if compiler is None:
            self.skipTest("No C compiler is available")
        with tempfile.TemporaryDirectory(prefix="vena-archive-c-") as temp_dir:
            executable = Path(temp_dir) / "archive-policy-tests"
            subprocess.run(
                [
                    compiler,
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-fsanitize=address,undefined",
                    "-fno-omit-frame-pointer",
                    "-I",
                    str(CORE_HEADER),
                    str(CORE_TEST),
                    str(CORE_SOURCE),
                    "-o",
                    str(executable),
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            result = subprocess.run([str(executable)], check=True, capture_output=True, text=True)
            self.assertIn("PASS accept valid conversation", result.stdout)
            self.assertIn("PASS reject zero conversation UUID", result.stdout)
            self.assertIn("PASS accept lower supported date", result.stdout)
            self.assertIn("PASS accept upper supported date", result.stdout)
            self.assertIn("PASS reject date below supported range", result.stdout)
            self.assertIn("PASS reject date above supported range", result.stdout)
            self.assertIn("PASS reject malformed UUID byte length", result.stdout)
            self.assertIn("PASS reject missing UUID bytes", result.stdout)
            self.assertEqual(result.stdout.count("PASS accept supported archive language\n"), 14)
            self.assertIn("PASS reject unsupported archive language", result.stdout)
            self.assertIn("PASS reject embedded NUL in archive language", result.stdout)
            self.assertIn("PASS allow absent Gemini API key", result.stdout)
            self.assertIn("PASS accept allowed Gemini API key characters", result.stdout)
            self.assertIn("PASS reject invalid Gemini API key character", result.stdout)
            self.assertIn("PASS reject non-ASCII Gemini API key bytes", result.stdout)
            self.assertIn("PASS allow empty voice identifier", result.stdout)
            self.assertIn("PASS accept valid voice identifier", result.stdout)
            self.assertIn("PASS reject leading space in voice identifier", result.stdout)
            self.assertIn("PASS reject control character in voice identifier", result.stdout)
            self.assertIn("PASS reject C1 control in voice identifier", result.stdout)
            self.assertIn("PASS accept 256 UTF-16-unit voice identifier", result.stdout)
            self.assertIn("PASS reject voice identifier above 256 UTF-16 units", result.stdout)
            self.assertIn("PASS reject invalid UTF-8 voice identifier", result.stdout)

    def test_android_jni_binding_calls_the_same_c_policy(self) -> None:
        compiler = shutil.which("cc")
        javac = shutil.which("javac")
        java = shutil.which("java")
        if compiler is None or javac is None or java is None:
            self.skipTest("C compiler and JDK are required for host JNI verification")

        java_home_text = os.environ.get("JAVA_HOME")
        java_home = Path(java_home_text) if java_home_text else Path(javac).resolve().parent.parent
        platform_include = "darwin" if sys.platform == "darwin" else "linux"
        harness = r'''package pl.proactivelive.app;
import java.util.UUID;
public final class PortableArchiveNativeHostTest {
    private static void expect(String name, int actual, int expected) {
        if (actual != expected) throw new AssertionError(name + ": expected " + expected + ", got " + actual);
        System.out.println("PASS " + name);
    }
    private static void expectBoolean(String name, boolean actual, boolean expected) {
        if (actual != expected) throw new AssertionError(name + ": expected " + expected + ", got " + actual);
        System.out.println("PASS " + name);
    }
    public static void main(String[] args) {
        UUID regular = UUID.fromString("10234567-89ab-4cde-8012-3456789abcde");
        UUID zero = UUID.fromString("00000000-0000-0000-0000-000000000000");
        expect("valid archive conversation", PortableArchiveNative.validateConversation(regular, 0), PortableArchiveNative.VALID);
        expect("reject zero UUID", PortableArchiveNative.validateConversation(zero, 0), PortableArchiveNative.INVALID_CONVERSATION_ID);
        expect("accept empty conversation batch", PortableArchiveNative.validateConversations(new UUID[0], new long[0]), PortableArchiveNative.VALID);
        expect("accept valid conversation batch", PortableArchiveNative.validateConversations(new UUID[] {regular}, new long[] {0}), PortableArchiveNative.VALID);
        expect("reject duplicate IDs in batch", PortableArchiveNative.validateConversations(new UUID[] {regular, regular}, new long[] {0, 1}), PortableArchiveNative.DUPLICATE_CONVERSATION_ID);
        expect("reject zero UUID in batch", PortableArchiveNative.validateConversations(new UUID[] {zero}, new long[] {0}), PortableArchiveNative.INVALID_CONVERSATION_ID);
        expect("reject invalid date in batch", PortableArchiveNative.validateConversations(new UUID[] {regular}, new long[] {-62135596800001L}), PortableArchiveNative.INVALID_CONVERSATION_DATE);
        expect("accept lower date bound", PortableArchiveNative.validateConversation(regular, -62135596800000L), PortableArchiveNative.VALID);
        expect("accept upper date bound", PortableArchiveNative.validateConversation(regular, 253402300799999L), PortableArchiveNative.VALID);
        expect("reject date below range", PortableArchiveNative.validateConversation(regular, -62135596800001L), PortableArchiveNative.INVALID_CONVERSATION_DATE);
        expect("reject date above range", PortableArchiveNative.validateConversation(regular, 253402300800000L), PortableArchiveNative.INVALID_CONVERSATION_DATE);
        expect("reject null UUID", PortableArchiveNative.validateConversation(null, 0), PortableArchiveNative.INVALID_ARGUMENT);
        String[] supportedLanguages = {"ar", "bn", "de", "en", "es", "fr", "hi", "id", "ja", "pl", "pt", "ru", "ur", "zh-Hans"};
        for (String language : supportedLanguages) {
            expectBoolean("accept archive language " + language, PortableArchiveNative.isSupportedLanguageCode(language), true);
        }
        expectBoolean("reject unsupported archive language", PortableArchiveNative.isSupportedLanguageCode("pt-BR"), false);
        expectBoolean("reject embedded NUL in archive language", PortableArchiveNative.isSupportedLanguageCode(new String(new char[] {'e', 'n', (char) 0, 'x'})), false);
        expectBoolean("allow empty setting language", PortableArchiveNative.supportsLanguage(""), true);
        expectBoolean("allow absent Gemini API key", PortableArchiveNative.isValidApiKey(null), true);
        expectBoolean("accept allowed Gemini API key characters", PortableArchiveNative.isValidApiKey("aB9._~-"), true);
        expectBoolean("reject invalid Gemini API key character", PortableArchiveNative.isValidApiKey("bad@key"), false);
        expectBoolean("reject non-ASCII Gemini API key", PortableArchiveNative.isValidApiKey("é"), false);
        expectBoolean("allow empty voice identifier", PortableArchiveNative.isValidVoiceIdentifier(""), true);
        expectBoolean("accept valid voice identifier", PortableArchiveNative.isValidVoiceIdentifier("Kore"), true);
        expectBoolean("reject leading space in voice identifier", PortableArchiveNative.isValidVoiceIdentifier(" Kore"), false);
        expectBoolean("reject control character in voice identifier", PortableArchiveNative.isValidVoiceIdentifier(new String(new char[] {'K', (char) 10})), false);
        expectBoolean("reject C1 control in voice identifier", PortableArchiveNative.isValidVoiceIdentifier(new String(new char[] {(char) 0x80})), false);
        StringBuilder voiceAtLimit = new StringBuilder();
        for (int i = 0; i < 128; i++) voiceAtLimit.append("😀");
        expectBoolean("accept 256 UTF-16-unit voice identifier", PortableArchiveNative.isValidVoiceIdentifier(voiceAtLimit.toString()), true);
        voiceAtLimit.append("😀");
        expectBoolean("reject voice identifier above 256 UTF-16 units", PortableArchiveNative.isValidVoiceIdentifier(voiceAtLimit.toString()), false);
        expectBoolean("reject unpaired UTF-16 surrogate", PortableArchiveNative.isValidVoiceIdentifier(new String(new char[] {(char) 0xd800})), false);
        expectBoolean("accept Unicode voice identifier", PortableArchiveNative.isValidVoiceIdentifier("音声"), true);
    }
}'''
        with tempfile.TemporaryDirectory(prefix="vena-archive-jni-") as temp_dir:
            temp = Path(temp_dir)
            classes = temp / "classes"
            classes.mkdir()
            harness_path = temp / "PortableArchiveNativeHostTest.java"
            harness_path.write_text(harness, encoding="utf-8")
            shared_library = temp / "libvena_archive.so"
            subprocess.run(
                [
                    compiler,
                    "-std=c11",
                    "-Wall",
                    "-Wextra",
                    "-Werror",
                    "-shared",
                    "-fPIC",
                    "-I",
                    str(CORE_HEADER),
                    "-I",
                    str(LIVE_CORE_HEADER),
                    "-I",
                    str(java_home / "include"),
                    "-I",
                    str(java_home / "include" / platform_include),
                    str(JNI_SOURCE),
                    str(CORE_SOURCE),
                    str(LIVE_CORE_SOURCE),
                    str(LIVE_VIDEO_MODEL_SOURCE),
                    "-o",
                    str(shared_library),
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            subprocess.run(
                [javac, "-d", str(classes), str(JAVA_BINDING), str(harness_path)],
                check=True,
                capture_output=True,
                text=True,
            )
            result = subprocess.run(
                [java, f"-Djava.library.path={temp}", "-cp", str(classes),
                 "pl.proactivelive.app.PortableArchiveNativeHostTest"],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("PASS valid archive conversation", result.stdout)
            self.assertIn("PASS reject zero UUID", result.stdout)
            self.assertIn("PASS accept empty conversation batch", result.stdout)
            self.assertIn("PASS accept valid conversation batch", result.stdout)
            self.assertIn("PASS reject duplicate IDs in batch", result.stdout)
            self.assertIn("PASS reject zero UUID in batch", result.stdout)
            self.assertIn("PASS reject invalid date in batch", result.stdout)
            self.assertIn("PASS accept lower date bound", result.stdout)
            self.assertIn("PASS accept upper date bound", result.stdout)
            self.assertIn("PASS reject date below range", result.stdout)
            self.assertIn("PASS reject date above range", result.stdout)
            self.assertIn("PASS reject null UUID", result.stdout)
            self.assertIn("PASS accept archive language en", result.stdout)
            self.assertIn("PASS accept archive language zh-Hans", result.stdout)
            self.assertEqual(result.stdout.count("PASS accept archive language "), 14)
            self.assertIn("PASS reject unsupported archive language", result.stdout)
            self.assertIn("PASS reject embedded NUL in archive language", result.stdout)
            self.assertIn("PASS allow empty setting language", result.stdout)
            self.assertIn("PASS allow absent Gemini API key", result.stdout)
            self.assertIn("PASS accept allowed Gemini API key characters", result.stdout)
            self.assertIn("PASS reject invalid Gemini API key character", result.stdout)
            self.assertIn("PASS reject non-ASCII Gemini API key", result.stdout)
            self.assertIn("PASS allow empty voice identifier", result.stdout)
            self.assertIn("PASS accept valid voice identifier", result.stdout)
            self.assertIn("PASS reject leading space in voice identifier", result.stdout)
            self.assertIn("PASS reject control character in voice identifier", result.stdout)
            self.assertIn("PASS reject C1 control in voice identifier", result.stdout)
            self.assertIn("PASS accept 256 UTF-16-unit voice identifier", result.stdout)
            self.assertIn("PASS reject voice identifier above 256 UTF-16 units", result.stdout)
            self.assertIn("PASS reject unpaired UTF-16 surrogate", result.stdout)
            self.assertIn("PASS accept Unicode voice identifier", result.stdout)


if __name__ == "__main__":
    unittest.main()
