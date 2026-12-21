"""Exercise the desktop CI log check with QtTest's text output."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class ContractLogTests(unittest.TestCase):
    def check_log(self, text, *flags, **env):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / "test details.log"
            log.write_text(text, encoding="utf-8")
            clean = {k: v for k, v in os.environ.items() if not k.startswith(("SQUAD_SHOWCASE_", "SQUAD_TEST_OFFICE_"))}
            return subprocess.run([sys.executable, Path(__file__).with_name("check_contracts.py"), *flags, log],
                                  env={**clean, **env}, capture_output=True, text=True, timeout=10)

    def test_only_named_capture_cases_can_require_a_separate_device_run(self):
        for name in ("CapturesAndCanRestart", "TransmitsWithPlaybackAndMute"):
            with self.subTest(name=name):
                line = f"SKIP   : audio_controls::DirectChannelControls::test_iosAudioSession{name}() Requires an explicit capture run"
                self.assertEqual(self.check_log(line, SQUADSPEAK_TEST_INPUT="absent").returncode, 0)
                self.assertEqual(self.check_log(line, SQUADSPEAK_TEST_INPUT="present").returncode, 1)
        other = "SKIP   : audio_controls::DirectChannelControls::test_voice() Requires an explicit capture run"
        self.assertEqual(self.check_log(other).returncode, 1)

    def test_device_and_unknown_skips_stay_fatal(self):
        for reason in ("Requires device audio", "Requires an isolated Mumble server", "Requires a supporter host"):
            with self.subTest(reason=reason):
                result = self.check_log("SKIP   : audio_controls::DirectChannelControls::test_voice() " + reason, "--store")
                self.assertEqual(result.returncode, 1)
                self.assertIn("test_voice", result.stderr)

    def test_store_limit_only_applies_in_the_store_build(self):
        text = "SKIP   : ChannelTests::officeMovesAndEditsSendOnlyOneDeltaOverTls(with-pets) Requires a supporter host"
        self.assertEqual(self.check_log(text).returncode, 1)
        self.assertEqual(self.check_log(text, "--store").returncode, 0)

    def test_optional_external_service_becomes_required_when_configured(self):
        text = "SKIP   : audio_controls::DirectChannelControls::test_directExternalLounge(Mumble) Requires an isolated external voice server"
        self.assertEqual(self.check_log(text).returncode, 0)
        self.assertEqual(self.check_log(text, SQUAD_SHOWCASE_MUMBLE_ENDPOINT="localhost").returncode, 1)

    def test_opt_in_does_not_hide_another_skip(self):
        text = "SKIP   : ChannelTests::officeVisiblePicturesUseABoundedLocalCache() Requires explicit access to NASA"
        self.assertEqual(self.check_log(text).returncode, 0)
        self.assertEqual(self.check_log(text, SQUAD_TEST_OFFICE_ONLINE="1").returncode, 1)
        self.assertEqual(self.check_log(text + "\nSKIP   : ChannelTests::audio() No output").returncode, 1)

    def test_empty_report_is_not_evidence(self):
        self.assertEqual(self.check_log("").returncode, 1)


if __name__ == "__main__":
    unittest.main()
