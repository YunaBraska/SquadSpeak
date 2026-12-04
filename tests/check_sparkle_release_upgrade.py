#!/usr/bin/env python3
"""Install the original Sparkle ZIP on a disposable hosted Mac and verify its profile."""

import argparse
import functools
import hashlib
import http.server
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import threading


def run(*arguments):
    result = subprocess.run(list(map(str, arguments)), text=True, capture_output=True, timeout=160)
    if result.returncode:
        raise RuntimeError(f"{arguments[0]} exited {result.returncode}\n{result.stdout}{result.stderr}")
    return result.stdout + result.stderr


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def metadata(app):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())


def trusted(app):
    run("codesign", "--verify", "--deep", "--strict", app)
    run("xcrun", "stapler", "validate", app)
    identity = run("codesign", "--display", "--verbose=4", app)
    return {key: value for line in identity.splitlines() if "=" in line
            for key, value in [line.split("=", 1)]}


def launch(app, reports, stage):
    stdout = reports / f"{stage}-launch.txt"
    stderr = reports / f"{stage}-stderr.txt"
    run("open", "-nW", "--stdout", stdout, "--stderr", stderr, app, "--args", "--smoke-test")
    require(any("UI smoke: complete" in path.read_text(errors="replace") for path in (stdout, stderr) if path.exists()),
            f"{stage} app did not finish its smoke journey")


def verify_language(app, stage):
    executable = app / "Contents/MacOS" / metadata(app)["CFBundleExecutable"]
    help_text = run(executable, "--help")
    require("Alternative Datei für Audioprofile." in help_text, f"{stage} app did not load the saved language")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", required=True, type=Path)
    parser.add_argument("--candidate-dir", required=True, type=Path)
    parser.add_argument("--report-dir", required=True, type=Path)
    args = parser.parse_args()
    require(os.environ.get("GITHUB_ACTIONS") == "true" and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted",
            "The real bundle upgrade may run only on a disposable GitHub-hosted runner")
    reports = args.report_dir.resolve()
    reports.mkdir(parents=True, exist_ok=True)
    candidate = args.candidate_dir.resolve()
    archive = candidate / "squadspeak-macos-arm64.zip"
    feed = "appcast-macos-arm64.xml"
    with tempfile.TemporaryDirectory(prefix="squadspeak-signed-upgrade-") as temporary:
        root = Path(temporary)
        run("ditto", "-x", "-k", args.baseline.resolve(), root / "installed")
        run("ditto", "-x", "-k", archive, root / "expected")
        app = root / "installed/squadspeak.app"
        expected = root / "expected/squadspeak.app"
        baseline = metadata(app)
        target = metadata(expected)
        require(baseline["CFBundleIdentifier"] == target["CFBundleIdentifier"], "Bundle identity changed")
        require(baseline["SUPublicEDKey"] == target["SUPublicEDKey"], "The updater signing key changed")
        baseline_identity = trusted(app)
        target_identity = trusted(expected)
        require(baseline_identity["TeamIdentifier"] == target_identity["TeamIdentifier"] != "not set",
                "The Apple signing team changed")
        version = target["CFBundleVersion"]
        require(tuple(map(int, version.split("."))) > tuple(map(int, baseline["CFBundleVersion"].split("."))),
                "The candidate is not newer than the installed release")

        frameworks = app / "Contents/Frameworks"
        sparkle = frameworks / "Sparkle.framework/Versions/Current"
        helpers = ("Autoupdate", "Updater.app/Contents/MacOS/Updater",
                   "XPCServices/Installer.xpc/Contents/MacOS/Installer",
                   "XPCServices/Downloader.xpc/Contents/MacOS/Downloader")
        # 2026.11.16 shipped with all four modes wrong. Recover the disposable
        # installation, without re-signing or modifying any signed bytes.
        require(baseline["CFBundleShortVersionString"] == "2026.11.16", "Unexpected recovery baseline")
        for name in helpers:
            helper = sparkle / name
            mode = helper.stat().st_mode & 0o777
            require(helper.is_file() and mode == 0o644, f"Expected broken helper: {name}")
            # Sparkle checks owner, group and other execute bits, not just
            # whether the user running this probe can execute the file.
            helper.chmod(mode | 0o111)
            target_helper = expected / "Contents/Frameworks/Sparkle.framework/Versions/Current" / name
            require(target_helper.stat().st_mode & 0o111 == 0o111, f"Candidate helper is not executable: {name}")
        require(trusted(app)["CDHash"] == baseline_identity["CDHash"], "Repair invalidated the original signature")

        # Use the product's actual profile location, not --settings-file. A
        # changed default storage path must make this regression fail.
        profile_root = Path.home() / "Library/Preferences/SquadSpeak"
        require(not profile_root.exists(), "Expected a fresh runner without a SquadSpeak profile")
        launch(app, reports, "first-start")
        profiles = list(profile_root.rglob("audio.ini.session.json"))
        require(len(profiles) == 1, "The baseline did not create its default session profile")
        preferences = profiles[0]
        saved = {"userName": "Release QA", "muted": True, "language": "de", "theme": "dark"}
        initial = json.loads(preferences.read_text())
        initial.update(saved, animatedAvatars=False)
        initial.pop("avatarAnimation", None)
        preferences.write_text(json.dumps(initial), encoding="utf-8")
        launch(app, reports, "before")
        verify_language(app, "before")

        driver = root / "driver.app/Contents/MacOS/probe"
        driver.parent.mkdir(parents=True)
        (driver.parent.parent / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "app.squadspeak.release-upgrade-probe", "CFBundleExecutable": "probe",
            "CFBundlePackageType": "APPL", "CFBundleVersion": "1"}))
        run("xcrun", "clang++", "-fobjc-arc", "-framework", "Cocoa", "-framework", "Sparkle",
            "-F", frameworks, "-Wl,-rpath," + str(frameworks),
            Path(__file__).with_name("sparkle_replacement_fixture.mm"), "-o", driver)
        result = reports / "sparkle-result.json"
        handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=candidate)
        with http.server.ThreadingHTTPServer(("127.0.0.1", 8765), handler) as server:
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            try:
                (reports / "sparkle.txt").write_text(run(driver, app, f"http://127.0.0.1:8765/{feed}", result), encoding="utf-8")
            finally:
                server.shutdown()
                thread.join()
        event = json.loads(result.read_text())
        if event["event"] != "installed":
            logs = subprocess.run(["/usr/bin/log", "show", "--last", "3m", "--style", "compact", "--predicate",
                                   'process IN {"Autoupdate", "Updater", "probe"} OR '
                                   '(process == "amfid" AND eventMessage CONTAINS "Autoupdate")'],
                                  text=True, capture_output=True, timeout=30)
            (reports / "installer.txt").write_text(logs.stdout[-24000:] + logs.stderr, encoding="utf-8")
            raise RuntimeError(f"Sparkle did not install: {event}")
        require(metadata(app)["CFBundleVersion"] == version and trusted(app)["CDHash"] == target_identity["CDHash"],
                "The installed app is not the unchanged signed candidate")
        launch(app, reports, "after")
        verify_language(app, "after")
        restored = json.loads(preferences.read_text())
        for key in ("userName", "muted", "language", "theme"):
            require(restored.get(key) == saved[key], f"Saved preference changed: {key}")
        require(restored.get("avatarAnimation", "off") == "off" and
                (restored.get("avatarAnimation") == "off" or restored.get("animatedAvatars") is False),
                "Legacy avatar preference changed")
        with archive.open("rb") as source:
            archive_hash = hashlib.file_digest(source, "sha256").hexdigest()
        proof = {"from": baseline["CFBundleVersion"], "to": version, "candidate_sha256": archive_hash,
                 "sparkle_install": "passed", "launch_services": "passed", "saved_preferences": "passed"}
        (reports / "result.json").write_text(json.dumps(proof, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(proof))


if __name__ == "__main__":
    main()
