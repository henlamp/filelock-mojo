"""Bounded native contention, descriptor pressure and repeated process cleanup."""

from __future__ import annotations

import hashlib
import importlib.metadata
import json
import tempfile
import time
from pathlib import Path

from _support import BUILD, REPORTS, ROOT, build_test, run, source_hash, write_report
from filelock import FileLock


def main():
    executable = build_test(
        "integration/filelock_worker.mojo", BUILD / "lock-soak-worker", timeout=300
    )
    driver = build_test(
        "integration/soak_contracts.mojo", BUILD / "lock-soak", timeout=300
    )
    started = time.monotonic()
    rounds, workers_per_round = 12, 6
    expected = rounds * workers_per_round * 120
    with tempfile.TemporaryDirectory(prefix="mojo-lock-soak-") as directory:
        root = Path(directory)
        lock = root / "shared.lock"
        native = json.loads(
            run(
                [driver, "counter", executable, root, lock, rounds, workers_per_round],
                "lock-soak-native",
                timeout=300,
            ).splitlines()[-1]
        )
        assert native == {
            "protected_updates": expected,
            "process_runs": rounds * workers_per_round,
            "unlocked_negative_control": 1,
        }
        assert int((root / "native-counter.txt").read_text()) == expected
        assert int((root / "native-racy.txt").read_text()) == 1
        # The independent Python implementation still owns the contested marker.
        with FileLock(lock, timeout=2):
            pressure = json.loads(
                run(
                    [driver, "pressure", executable, lock],
                    "lock-soak-pressure",
                    timeout=120,
                ).splitlines()[-1]
            )
        assert pressure == {"contended_guard_attempts": 12000, "descriptor_limit": 128}
        for index in range(8):
            assert (
                run(
                    [driver, "kill", executable, lock, root / f"ready-{index}"],
                    "lock-soak-kill",
                    timeout=30,
                )
                == "KILLED"
            )
            with FileLock(lock, timeout=2):
                pass
    report = {
        "status": "passed",
        "protected_updates": expected,
        "process_runs": rounds * workers_per_round,
        "contended_guard_attempts": 12000,
        "descriptor_limit": 128,
        "killed_holders": 8,
        "seconds": time.monotonic() - started,
        "python_filelock": importlib.metadata.version("filelock"),
        "source_sha256": source_hash("filelock_mojo"),
        "driver_sha256": hashlib.sha256(
            (ROOT / "tests/integration/soak_contracts.mojo").read_bytes()
        ).hexdigest(),
        "counter_driver_sha256": hashlib.sha256(
            (ROOT / "tests/integration/process_contracts.mojo").read_bytes()
        ).hexdigest(),
        "worker_sha256": hashlib.sha256(
            (ROOT / "tests/integration/filelock_worker.mojo").read_bytes()
        ).hexdigest(),
    }
    write_report(REPORTS / "lock-soak-verification.json", report)
    print(json.dumps(report))


if __name__ == "__main__":
    main()
