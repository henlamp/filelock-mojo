"""Verify real atomic publication, contention, killed writers and bounded reads."""

from __future__ import annotations

import hashlib
import json
import os
import signal
import subprocess
import tempfile
import time
from pathlib import Path

from _support import (
    BUILD,
    MOJO,
    REPORTS,
    ROOT,
    build_test,
    reject,
    run,
    source_hash,
    write_report,
)


def main():
    worker = build_test("integration/atomic_worker.mojo", BUILD / "atomic-worker")
    driver = build_test("integration/atomic_contracts.mojo", BUILD / "atomic-contracts")
    with tempfile.TemporaryDirectory(prefix="atomic-check-", dir=BUILD) as folder:
        work = Path(folder)
        fifo = work / "data.fifo"
        os.mkfifo(fifo)
        directory = work / "directory"
        directory.mkdir()
        run(
            [
                MOJO,
                "run",
                "--Werror",
                "-I",
                ROOT / "src",
                ROOT / "tests/unit/binary_contracts.mojo",
                work / "binary.ckpt",
                fifo,
                directory,
            ],
            "binary-contracts",
        )
        assert (work / "binary.ckpt").read_bytes() == b"\x00\xff\x80\x03\x2a\x00"
        assert not list(work.glob("binary.ckpt.tmp-*"))
        a, b = work / "cwd-a", work / "cwd-b"
        a.mkdir()
        b.mkdir()
        run(
            [
                MOJO,
                "run",
                "--Werror",
                "-I",
                ROOT / "src",
                ROOT / "tests/unit/path_contracts.mojo",
                a,
                b,
            ],
            "path-contracts",
        )
        assert (a / "value.txt").read_text() == "sample"
        assert (a / "marker.lock").is_file() and not list(b.iterdir())
        assert not list(a.glob("*.tmp-*")) and not (a / "discard.txt").exists()
        reject("reject_mapped_view_lifetime.mojo", "origin")
        target = work / "checkpoint with spaces.txt"
        values = [
            f"writer={i}; héllø 世界\n" + (str(i) + ";") * 4096 for i in range(48)
        ]
        initial = "previous complete checkpoint\n"
        run([driver, "prepare", target, directory], "atomic-native-boundaries")
        marker = target.with_name(target.name + ".lock")
        inode = marker.stat().st_ino
        assert target.read_text() == initial and target.stat().st_mode & 0o777 == 0o600
        child = subprocess.Popen(
            [driver, "writers", worker, target],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            start_new_session=True,
        )
        observed = set()
        try:
            deadline = time.monotonic() + 180
            while child.poll() is None:
                # An independent reader deliberately ignores the advisory lock.
                current = target.read_text()
                assert current in {initial, *values}
                observed.add(hashlib.sha256(current.encode()).hexdigest())
                if time.monotonic() > deadline:
                    raise TimeoutError("Native writer batch timed out")
            stdout, stderr = child.communicate(timeout=10)
            assert child.returncode == 0 and stdout.strip() == "WRITERS 48", (
                stdout,
                stderr,
            )
        finally:
            if child.poll() is None:
                os.killpg(child.pid, signal.SIGKILL)
                child.communicate(timeout=10)
        assert observed and target.read_text() in values
        recovery = json.loads(
            run(
                [driver, "kill", worker, target], "atomic-native-kill", timeout=60
            ).splitlines()[-1]
        )
        orphans = recovery["orphan_temporaries_after_kill"]
        assert target.read_text() == "recovered" and marker.stat().st_ino == inode
        report = {
            "status": "passed",
            "source_sha256": source_hash("filelock_mojo"),
            "writers": len(values),
            "concurrent_reader_complete_files": True,
            "observed_versions": len(observed),
            "killed_writer_preserved_previous": True,
            "orphan_temporaries_after_kill": orphans,
            "recovery": True,
            "stable_marker_inode": True,
            "failed_rename_cleanup": True,
            "bounded_utf8_reads": True,
            "nonregular_read_rejection": True,
            "private_permissions": True,
            "durability": "file synced; directory/power-loss durability not promised",
        }
        write_report(REPORTS / "atomic-verification.json", report)
        print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
