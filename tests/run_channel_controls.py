"""Run the desktop Qt Quick journeys, isolating concurrent offscreen windows."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import subprocess
import sys


def main(command):
    root = Path(os.environ["SQUAD_TEST_ARTIFACTS"])

    def run(folder, cases):
        folder.mkdir(exist_ok=True)
        return subprocess.call(
            [*command, *cases, "-o", f"{folder}/channel-controls.xml,junitxml",
             "-o", f"{folder}/channel-controls-timing.xml,xml", "-o", "-,txt"],
            env={**os.environ, "SQUAD_TEST_ARTIFACTS": str(folder)})

    # Real windows compete for focus. Only the software/offscreen fixture
    # has independent windows and clipboards in each process.
    workers = min(4, int(os.environ.get("CTEST_PARALLEL_LEVEL", "").strip() or 1))
    if workers < 2 or os.environ.get("QT_QPA_PLATFORM") != "offscreen":
        return run(root, [])

    listing = subprocess.run([*command, "-functions"], stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, check=True)
    # Retain all data rows of each function, including future test cases.
    cases = sorted(re.findall(r"^([\w:]+::\w+)\(\)\r?$", listing.stdout, re.MULTILINE))
    if not cases or len(set(cases)) != len(cases):
        sys.exit(f"Invalid Qt Quick test inventory:\n{listing.stdout}")
    workers = min(workers, len(cases))
    # The lobby matrix takes about a quarter of the entire suite. Keep its
    # data rows together without queuing a full shard of other tests behind it.
    matrix = "DirectChannelControls::test_arcadeLobbyAndPlay"
    groups = []
    if workers >= 3 and matrix in cases:
        cases.remove(matrix)
        groups.append([matrix])
    remaining = workers - len(groups)
    groups.extend(cases[i::remaining] for i in range(remaining))
    with ThreadPoolExecutor(max_workers=workers) as pool:
        results = [pool.submit(run, root / f"channel-{i}", group) for i, group in enumerate(groups)]
    return int(any(job.result() for job in results))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
