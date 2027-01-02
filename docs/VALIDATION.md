# Tests

Run the suite from the checkout with Mojo 1.3.0:

```sh
uv run --locked python tools/check_all.py
```

The suite covers process contention, Python interop, fork and exec, byte-range locks against a C oracle, mapped reads and interrupted atomic writes. It also runs the documentation examples and checks installed consumers.

Reports go to `.build/reports`. [macOS and Linux run history](https://github.com/henlamp/filelock-mojo/actions/workflows/checks.yml)
