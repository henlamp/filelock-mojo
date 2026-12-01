"""Real kernel and multi-process checks, including bidirectional Python interop."""

from __future__ import annotations

import hashlib
import importlib.metadata
import json
import os
import platform
import resource
import signal
import subprocess
import tempfile
import time
from pathlib import Path

from _support import (
    BUILD,
    MOJO,
    PACKAGES,
    REPORTS,
    ROOT,
    build_test,
    reject,
    source_hash,
    write_report,
)
from _support import run as checked_run
from filelock import FileLock, Timeout

WORKER = BUILD / "filelock-worker"
LIVE: list[subprocess.Popen] = []


def run(args, label, timeout=20):
    return checked_run(args, label, timeout=timeout)


def start(mode, lock, *args):
    p = subprocess.Popen(
        [str(WORKER), mode, str(lock), *[str(x) for x in args]],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        start_new_session=True,
    )
    LIVE.append(p)
    return p


def finish(p, timeout=10):
    stdout, stderr = p.communicate(timeout=timeout)
    if p.returncode:
        raise RuntimeError(f"worker failed: {stdout} {stderr}")
    return stdout.strip()


def ready(p, marker):
    deadline = time.monotonic() + 5
    while not marker.exists():
        if p.poll() is not None:
            raise RuntimeError("holder exited before ready: " + str(p.communicate()))
        if time.monotonic() > deadline:
            raise TimeoutError("holder readiness timed out")
        time.sleep(0.005)


def kill(p):
    if p.poll() is None:
        os.killpg(p.pid, signal.SIGKILL)
    p.communicate(timeout=5)


def low_fd_limit():
    _, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
    limit = 128 if hard == resource.RLIM_INFINITY else min(128, hard)
    resource.setrlimit(resource.RLIMIT_NOFILE, (limit, hard))


def main():
    BUILD.mkdir(exist_ok=True)
    PACKAGES.mkdir(exist_ok=True)
    report = {
        "mojo": run([MOJO, "--version"], "filelock-version"),
        "python_filelock": importlib.metadata.version("filelock"),
        "platform": platform.platform(),
        "scope": "native process tests on the recorded host; remote filesystems unverified",
        "checks": {},
    }
    checks = report["checks"]
    for folder, source, binary in (
        ("integration", "filelock_worker", "filelock-worker"),
        ("unit", "filelock_contracts", "filelock-contracts"),
        ("unit", "readwrite_contracts", "readwrite-contracts"),
        ("unit", "held_guard_contracts", "held-guard-contracts"),
        ("integration", "process_contracts", "process-contracts"),
        ("integration", "exclusion_contracts", "exclusion-contracts"),
        ("integration", "system_contracts", "system-contracts"),
    ):
        build_test(f"{folder}/{source}.mojo", BUILD / binary)
    try:
        with tempfile.TemporaryDirectory(prefix="filelock-mojo-") as tmp:
            folder = Path(tmp)
            lock = folder / "coordination.lock"
            checks["native_contracts"] = run(
                [BUILD / "filelock-contracts", folder / "contracts.lock"],
                "filelock-contracts",
            )
            checks["readwrite_contracts"] = run(
                [BUILD / "readwrite-contracts", folder / "readwrite.lock"],
                "readwrite-contracts",
            )
            checks["held_guard_contracts"] = run(
                [BUILD / "held-guard-contracts", folder / "held-guard.lock"],
                "held-guard-contracts",
            )
            run(
                [BUILD / "exclusion-contracts", WORKER, folder, lock],
                "native-exclusion",
            )
            checks["readwrite_native_process_exclusion"] = "passed"
            checks["shared_readers_exclude_writers"] = "passed"
            checks["exclusive_writer_excludes_readers"] = "passed"
            checks.update(
                json.loads(run([BUILD / "system-contracts", folder], "native-system"))
            )
            marker = folder / "held.ready"
            with FileLock(lock, timeout=0):
                assert finish(start("try", lock)) == "BLOCKED"
                timed = finish(start("timeout", lock)).split()
                assert timed[0] == "TIMEOUT" and 0.10 <= float(timed[1]) <= 3, timed
                checks["timeout_seconds"] = float(timed[1])
                result = subprocess.run(
                    [str(WORKER), "many_attempts", str(lock)],
                    capture_output=True,
                    text=True,
                    preexec_fn=low_fd_limit,
                    timeout=10,
                    check=False,
                )
                assert (
                    result.returncode == 0 and result.stdout.strip() == "NO_FD_LEAK"
                ), (result.stdout, result.stderr)
                checks["contended_attempts_under_128_fd_limit"] = 2000
                result = subprocess.run(
                    [str(WORKER), "many_guard_attempts", str(lock)],
                    capture_output=True,
                    text=True,
                    preexec_fn=low_fd_limit,
                    timeout=10,
                    check=False,
                )
                assert (
                    result.returncode == 0
                    and result.stdout.strip() == "NO_GUARD_FD_LEAK"
                ), (result.stdout, result.stderr)
                checks["contended_guard_attempts_under_128_fd_limit"] = 2000
            assert finish(start("try", lock)) == "ACQUIRED"
            checks["python_holder_mojo_contender"] = "passed"
            with FileLock(lock, timeout=0):
                wait_ready = folder / "unbounded.ready"
                waiter = start("wait_default", lock, wait_ready)
                ready(waiter, wait_ready)
                time.sleep(0.05)
                assert waiter.poll() is None, (
                    "Unbounded contender must wait for the holder"
                )
            assert finish(waiter) == "ACQUIRED_AFTER_WAIT"
            checks["unbounded_wait_then_acquire"] = "passed"
            holder = start("hold", lock, marker)
            ready(holder, marker)
            try:
                with FileLock(lock, timeout=0):
                    pass
            except Timeout:
                pass
            else:
                raise AssertionError("Python acquired while native holder was live")
            kill(holder)
            with FileLock(lock, timeout=1):
                pass
            checks["mojo_holder_python_contender_and_kill_cleanup"] = "passed"

            native = json.loads(
                run(
                    [BUILD / "process-contracts", WORKER, folder, lock, 1, 4],
                    "native-process-contracts",
                    timeout=120,
                ).splitlines()[-1]
            )
            assert native == {
                "protected_updates": 480,
                "process_runs": 4,
                "unlocked_negative_control": 1,
            }
            actual = int((folder / "native-counter.txt").read_text())
            lost = int((folder / "native-racy.txt").read_text())
            assert actual == native["protected_updates"] == 480
            assert lost == native["unlocked_negative_control"] == 1
            checks["four_native_workers"] = {
                "increments_per_worker": 120,
                "expected": 480,
                "actual": actual,
            }
            checks["unlocked_negative_control"] = {
                "expected_without_race": 2,
                "observed_lost_update": lost,
            }

            # Exec closes the descriptor even though the replacement process lives on.
            marker = folder / "exec.ready"
            holder = start("exec", lock, marker)
            ready(holder, marker)
            with FileLock(lock, timeout=1):
                assert holder.poll() is None, (
                    "exec process exited instead of remaining alive"
                )
            kill(holder)
            checks["close_on_exec"] = "passed"
            checks["fork_owner_and_child_destructor"] = finish(
                start("fork_check", lock)
            )
            assert checks["fork_owner_and_child_destructor"] == "FORK_OWNER_PRESERVED"

            package = PACKAGES / "filelock_mojo.mojoc"
            run(
                [
                    MOJO,
                    "precompile",
                    "--Werror",
                    ROOT / "src/filelock_mojo",
                    "-o",
                    package,
                ],
                "filelock-package",
                120,
            )
            # Source fixtures are separate from packages, preventing stale adjacent imports.
            sample = folder / "cache.txt"
            checks["compiled_package_example"] = run(
                [
                    MOJO,
                    "run",
                    "--Werror",
                    "-I",
                    PACKAGES,
                    ROOT / "examples/locked_cache.mojo",
                    sample,
                ],
                "filelock-package-example",
                120,
            )
            assert (
                sample.read_text()
                == "Generated while holding a native inter-process lock.\n"
            )
            report["package_sha256"] = hashlib.sha256(package.read_bytes()).hexdigest()
        for fixture, expected in [
            ("reject_filelock_copy.mojo", "copy"),
            ("reject_filelock_guard_lifetime.mojo", "origin"),
            ("reject_readwrite_copy.mojo", "copy"),
            ("reject_held_guard_copy.mojo", "copy"),
            ("reject_held_guard_lifetime.mojo", "origin"),
            ("reject_readwrite_guard_lifetime.mojo", "origin"),
        ]:
            reject(fixture, expected, timeout=60)
        checks["copy_and_guard_lifetime_compile_rejections"] = "passed"
        report["source_sha256"] = source_hash("filelock_mojo")
        report["test_harness_sha256"] = hashlib.sha256(
            Path(__file__).read_bytes()
        ).hexdigest()
        report["test_source_sha256"] = hashlib.sha256(
            b"".join(
                path.read_bytes() for path in sorted((ROOT / "tests").rglob("*.mojo"))
            )
        ).hexdigest()
        write_report(REPORTS / "filelock-verification.json", report)
        print(json.dumps(report, indent=2))
    finally:
        for p in LIVE:
            if p.poll() is None:
                kill(p)


if __name__ == "__main__":
    main()
