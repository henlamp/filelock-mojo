# Validation

Run `uv run python tools/check_all.py` with Mojo 1.2.0 on each target platform.
The [earlier macOS/Linux checks](https://github.com/henlamp/filelock-mojo/actions/runs/38909416942)
cover their recorded sources, compilers and fresh Pixi consumers.

Checks exercise contention, Python parity, fork/exec, atomic writes, mapped
reads, killed writers and native C range-lock interoperability.
Executable examples and installed consumers are checked separately.
Exact source identities, compiler versions and reports: [CI artifacts](https://github.com/henlamp/filelock-mojo/actions/workflows/checks.yml).
