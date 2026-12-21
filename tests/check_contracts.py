"""Fail on missing desktop coverage, keeping explicit preconditions in Qt's reports."""
import argparse
import os
from pathlib import Path
import re
import sys


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--store", action="store_true")
    parser.add_argument("reports", type=Path, nargs="+")
    args = parser.parse_args()
    optional = set()
    if "SQUAD_TEST_OFFICE_ONLINE" not in os.environ:
        optional.update({
            "ChannelTests::officeVisiblePicturesUseABoundedLocalCache() Requires explicit access to NASA",
            "ChannelTests::officeOnlineSourcesProvideDaylightAndIdleTv() Requires explicit access to weather and NASA",
        })
    controls = "audio_controls::DirectChannelControls::test_"
    # The capture journeys explicitly require an input device. Keep them
    # mandatory on runners with a configured microphone, including Linux CI.
    if os.getenv("SQUADSPEAK_TEST_INPUT") != "present":
        optional.update({
            f"{controls}iosAudioSessionCapturesAndCanRestart() Requires an explicit capture run",
            f"{controls}iosAudioSessionTransmitsWithPlaybackAndMute() Requires an explicit capture run",
        })
    for service in ("TeamSpeak", "Mumble"):
        if not os.getenv(f"SQUAD_SHOWCASE_{service.upper()}_ENDPOINT"):
            optional.add(f"{controls}directExternalLounge({service}) Requires an isolated external voice server")
            if service == "Mumble":
                for device in ("booth", "pad"):
                    optional.add(f"{controls}studioPhoneLiveMumbleReturnsFromTheServer({device}) Requires an isolated Mumble server")

    failed = False
    for report in args.reports:
        log = report.read_text(encoding="utf-8", errors="replace")
        if not log.strip():
            print(f"Empty test report: {report}", file=sys.stderr)
            failed = True
        for line in log.splitlines():
            match = re.match(r"^\s*SKIP\s*:\s*(.*)", line)
            if not match:
                continue
            case = match[1]
            supporter_feature = (
                args.store
                and case.startswith(("ChannelTests::office", "ChannelTests::buildersShareEightPetsAndKeepConcurrentEditsAcrossRestart()", controls + "studio"))
                and case.endswith(") Requires a supporter host")
            )
            if case in optional or supporter_feature:
                print(f"Not applicable: {case}")
            else:
                print(f"Missing required coverage in {report.name}: {case}", file=sys.stderr)
                failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
