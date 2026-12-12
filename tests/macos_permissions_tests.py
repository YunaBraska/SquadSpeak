"""Exercise the package capability gate with real macOS code signatures."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest


class MacBundleFixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="squadspeak-permissions-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.repo = Path(__file__).resolve().parents[1]
        self.app = self.root / "Fixture.app"
        (self.app / "Contents/MacOS").mkdir(parents=True)
        self.metadata = {"CFBundleExecutable": "fixture", "CFBundlePackageType": "APPL",
                         "CFBundleIdentifier": "app.squadspeak.permissions-fixture",
                         "NSMicrophoneUsageDescription": "Microphone package contract."}
        self.entitlements = plistlib.loads((self.repo / "scripts/macos.entitlements").read_bytes())
        subprocess.run(["xcrun", "clang", "-x", "c", "-", "-o",
                        str(self.app / "Contents/MacOS/fixture")],
                       input="int main(void) { return 0; }", text=True, check=True,
                       capture_output=True, timeout=30)

    def sign(self, entitlements, runtime=True):
        (self.app / "Contents/Info.plist").write_bytes(plistlib.dumps(self.metadata))
        command = ["codesign", "--force", "--sign", "-", "--timestamp=none"]
        if runtime:
            command += ["--options", "runtime"]
        if entitlements is not None:
            path = self.root / "capabilities.plist"
            path.write_bytes(plistlib.dumps(entitlements))
            command += ["--entitlements", str(path)]
        subprocess.run(command + [str(self.app)], check=True, capture_output=True, timeout=15)

    def check(self, success):
        report = self.root / "report.json"
        result = subprocess.run([sys.executable, str(self.repo / "tests/check_macos_bundle.py"),
                                 str(self.app), "--minimum-system", "13.0", "--architecture",
                                 os.uname().machine, "--report", str(report), "--permissions-only"],
                                text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0 if success else 1, result.stdout + result.stderr)
        return json.loads(report.read_text())["errors"]


class MacPermissionsTests(MacBundleFixture):
    def test_valid_ad_hoc_and_hardened_packages_pass(self):
        for runtime in (False, True):
            with self.subTest(runtime=runtime):
                self.sign(self.entitlements, runtime)
                self.assertEqual(self.check(True), [])

    def test_valid_signature_without_entitlements_is_rejected(self):
        self.sign(None)
        errors = self.check(False)
        self.assertEqual({item["key"] for item in errors}, set(self.entitlements))

    def test_disabled_missing_and_wrong_type_capabilities_are_rejected(self):
        for key in self.entitlements:
            for value in (None, False, "true", 1):
                with self.subTest(key=key, value=value):
                    values = dict(self.entitlements)
                    if value is None:
                        del values[key]
                    else:
                        values[key] = value
                    self.sign(values)
                    self.assertEqual(self.check(False), [{"check": "required_entitlement", "key": key}])

    def test_missing_or_invalid_microphone_usage_is_rejected(self):
        for usage in (None, " ", False):
            with self.subTest(usage=usage):
                self.metadata.pop("NSMicrophoneUsageDescription", None)
                if usage is not None:
                    self.metadata["NSMicrophoneUsageDescription"] = usage
                self.sign(self.entitlements)
                self.assertEqual(self.check(False), [{"check": "microphone_usage_description"}])

    def test_modified_signed_bundle_is_rejected(self):
        self.sign(self.entitlements)
        self.metadata["NSMicrophoneUsageDescription"] = "Modified after signing."
        (self.app / "Contents/Info.plist").write_bytes(plistlib.dumps(self.metadata))
        self.assertIn("signature", [item["check"] for item in self.check(False)])


class MacUpdaterTests(MacBundleFixture):
    # Use the pinned framework, real code signatures and the public package
    # checker. A valid signature alone does not preserve executable modes.
    def setUp(self):
        super().setUp()
        self.framework = self.app / "Contents/Frameworks/Sparkle.framework"
        shutil.copytree(sparkle_source / "Sparkle.framework", self.framework, symlinks=True)
        self.sign(self.entitlements)
        self.helpers = [self.framework / "Versions/Current" / relative for relative in (
            "Autoupdate", "Updater.app/Contents/MacOS/Updater",
            "XPCServices/Installer.xpc/Contents/MacOS/Installer",
            "XPCServices/Downloader.xpc/Contents/MacOS/Downloader")]

    def test_installer_helpers_must_be_executable_even_with_valid_signatures(self):
        self.assertEqual(self.check(True), [])
        for helper in self.helpers:
            with self.subTest(helper=helper.name):
                mode = helper.stat().st_mode
                try:
                    helper.chmod(0o644)
                    errors = self.check(False)
                    self.assertIn({"check": "updater_executable", "path":
                                   str(helper.relative_to(self.app))}, errors)
                    self.assertNotIn("signature", [error["check"] for error in errors])
                finally:
                    helper.chmod(mode)
        self.assertEqual(self.check(True), [])

    def test_missing_installer_is_rejected(self):
        self.helpers[0].unlink()
        self.sign(self.entitlements)
        self.assertIn({"check": "updater_executable", "path":
                       str(self.helpers[0].relative_to(self.app))}, self.check(False))

    def test_cmake_install_and_archive_preserve_helpers_and_symlinks(self):
        # Execute the actual installation rule, without rebuilding Qt or
        # substituting a second copy command in the test.
        rules = re.findall(r'install\(DIRECTORY "\$\{sparkle_SOURCE_DIR\}/Sparkle.framework"[^)]*\)',
                           (self.repo / "CMakeLists.txt").read_text())
        self.assertEqual(len(rules), 1)
        project = self.root / "package"
        project.mkdir()
        (project / "CMakeLists.txt").write_text(
            'cmake_minimum_required(VERSION 3.24)\nproject(UpdaterPackage NONE)\n' + rules[0] + '\n')
        build = self.root / "build"
        install = self.root / "install"
        for command in (["cmake", "-S", str(project), "-B", str(build),
                         "-Dsparkle_SOURCE_DIR=" + str(sparkle_source)],
                        ["cmake", "--install", str(build), "--prefix", str(install)]):
            subprocess.run(command, check=True, capture_output=True, timeout=30)
        archive = self.root / "package.zip"
        unpacked = self.root / "unpacked"
        subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent",
                        str(install / "squadspeak.app"), str(archive)], check=True, timeout=30)
        subprocess.run(["ditto", "-x", "-k", str(archive), str(unpacked)], check=True, timeout=30)
        for stage in (install, unpacked):
            framework = stage / "squadspeak.app/Contents/Frameworks/Sparkle.framework"
            self.assertTrue((framework / "Versions/Current").is_symlink())
            for helper in self.helpers:
                relative = helper.relative_to(self.framework)
                self.assertTrue(os.access(framework / relative, os.X_OK), str(framework / relative))

    def test_isolated_test_apps_cannot_follow_the_production_feed(self):
        self.metadata.update(SUPublicEDKey="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
                             SUFeedURL="https://example.invalid/production.xml",
                             SUEnableAutomaticChecks=True)
        self.sign(self.entitlements)
        # Run the real preparation CLI in an isolated project, never the
        # developer's existing A/B profiles or stored identities.
        project = self.root / "source"
        (project / "tests").mkdir(parents=True)
        script = project / "tests/prepare_two_apps.py"
        shutil.copyfile(self.repo / "tests/prepare_two_apps.py", script)
        profile = project / "build/two-app-test/A/audio.ini.session.json"
        profile.parent.mkdir(parents=True)
        profile.write_text('{"userName":"Keep me"}\n')
        prepared = subprocess.run([sys.executable, str(script), str(self.app), "--sign-identity", "-"],
                                  check=True, capture_output=True, text=True, timeout=30)
        destination = Path(prepared.stdout.strip())
        self.addCleanup(shutil.rmtree, destination)
        for tag in ("A", "B"):
            app = destination / ("SquadSpeak " + tag + ".app")
            metadata = plistlib.loads((app / "Contents/Info.plist").read_bytes())
            self.assertEqual(metadata["CFBundleIdentifier"], "app.squadspeak.test." + tag.lower())
            self.assertNotIn("SUPublicEDKey", metadata)
            self.assertNotIn("SUFeedURL", metadata)
            for helper in self.helpers:
                self.assertTrue(os.access(app / helper.relative_to(self.app), os.X_OK))
        self.assertEqual(json.loads(profile.read_text()), {"userName": "Keep me"})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--sparkle", type=Path)
    args, remaining = parser.parse_known_args()
    sparkle_source = args.sparkle.resolve(strict=True) if args.sparkle else None
    if sparkle_source is None:
        del MacUpdaterTests
    unittest.main(argv=[sys.argv[0]] + remaining)
