"""Validate OFD range semantics against the platform's C ABI and kernel."""

import subprocess
import tempfile
import time
from pathlib import Path

from _support import BUILD, MOJO, ROOT, run


def main():
    BUILD.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="regions-", dir=BUILD) as directory:
        work = Path(directory)
        worker = work / "regions"
        oracle = work / "oracle"
        marker = work / "marker"
        ready = work / "ready"
        run(
            [
                "cc",
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                ROOT / "tests/region_oracle.c",
                "-o",
                oracle,
            ],
            "region-abi",
        )
        run(
            [
                MOJO,
                "build",
                "--Werror",
                "-I",
                ROOT / "src",
                ROOT / "tests/region_contracts.mojo",
                "-o",
                worker,
            ],
            "region-build",
        )
        run([worker, marker], "region-owners")
        with subprocess.Popen([oracle, marker, ready], stdin=subprocess.PIPE) as holder:
            try:
                deadline = time.monotonic() + 5
                while not ready.exists():
                    if holder.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("Native C oracle did not acquire its range")
                    time.sleep(0.005)
                for start, length, expected in [
                    (0, 64, "ACQUIRED"),
                    (128, 1, "ACQUIRED"),
                    (32, 64, "CONTENDED"),
                    (64, 64, "CONTENDED"),
                    (0, 0, "CONTENDED"),
                ]:
                    for mode in ("shared", "exclusive"):
                        assert (
                            run(
                                [worker, marker, start, length, mode],
                                "region-interoperability",
                            )
                            == expected
                        )
            finally:
                holder.kill()
                holder.wait(timeout=5)
        assert (
            run([worker, marker, 64, 64, "exclusive"], "region-kill-release")
            == "ACQUIRED"
        )
    print(
        "PASS: native C ABI, independent owners, overlapping/disjoint regions and killed-holder recovery"
    )


if __name__ == "__main__":
    main()
