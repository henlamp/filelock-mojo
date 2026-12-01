"""Run the complete source and compiled-package acceptance suite."""

from __future__ import annotations

import argparse
import hashlib
import platform
import sys
import time

from _support import (
    MOJO,
    PACKAGE_NAME,
    REPORTS,
    ROOT,
    archive_reports,
    run,
    source_hash,
    source_manifest,
    verification_manifest,
    write_report,
)

CHECKS = [
    "check_release.py",
    "check_api.py",
    "check_filelock.py",
    "check_atomic.py",
    "check_lock_soak.py",
    "check_regions.py",
    "check_docs.py",
]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--report", default="local")
    args = parser.parse_args()
    if not args.report.replace("-", "").replace("_", "").isalnum():
        raise ValueError("Report label must be alphanumeric")
    started = time.perf_counter()
    verified_inputs = verification_manifest()
    commands = {
        "lint": [sys.executable, "-m", "ruff", "check", ROOT / "tools"],
        "python-format": [
            sys.executable,
            "-m",
            "ruff",
            "format",
            "--check",
            ROOT / "tools",
        ],
        **{script: [sys.executable, ROOT / "tools" / script] for script in CHECKS},
    }
    report = {
        "status": "running",
        "platform": platform.platform(),
        "machine": platform.machine(),
        "checks": {},
        "verified_inputs": verified_inputs,
        "packages": {
            PACKAGE_NAME: {
                "source_sha256": source_hash(PACKAGE_NAME),
                "files": source_manifest(PACKAGE_NAME),
            }
        },
    }
    destination = REPORTS / ("acceptance-" + args.report + ".json")
    archive_reports(destination)
    try:
        write_report(destination, report)
        report["mojo"] = run([MOJO, "--version"], "all-version")
        for name, command in commands.items():
            print(f"Running {name}", flush=True)
            stamp = time.perf_counter()
            report["checks"][name] = {"status": "running"}
            write_report(destination, report)
            output = run(command, args.report + "-" + name, timeout=1800)
            report["checks"][name] = {
                "status": "passed",
                "seconds": time.perf_counter() - stamp,
                "stdout_sha256": hashlib.sha256(output.encode()).hexdigest(),
            }
            print(output, flush=True)
        if verification_manifest() != verified_inputs:
            raise RuntimeError(
                "Source, tests or configuration changed while checks were running"
            )
        report["status"] = "passed"
    except Exception as error:
        report["status"] = "failed"
        report["error"] = str(error)
        for result in report["checks"].values():
            if result["status"] == "running":
                result["status"] = "failed"
        raise
    finally:
        report["seconds"] = time.perf_counter() - started
        write_report(destination, report)
    print(f"Acceptance report: {destination}", flush=True)


if __name__ == "__main__":
    main()
