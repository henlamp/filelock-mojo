# Validation

Run `uv run python tools/check_all.py` with Mojo 1.3.0 on each target platform.
The [earlier macOS/Linux checks](https://github.com/henlamp/filelock-mojo/actions/runs/38909416942)
cover their recorded sources and fresh Pixi consumers. Earlier development source
`b95088f` passed both native platforms with Mojo 1.2.0, including fresh packages.

Checks exercise contention, Python parity, fork/exec, atomic writes, mapped
reads, killed writers and native C range-lock interoperability.
Executable examples and installed consumers are checked separately.
Native contracts live in `tests/unit`, process tests in `tests/integration`,
the C oracle in `tests/reference` and negative compiler cases in `tests/compile_fail`.
Reports are generated in `.build/reports`; failed stages remain visible.
Exact source identities, compiler versions and reports: [CI artifacts](https://github.com/henlamp/filelock-mojo/actions/workflows/checks.yml).
