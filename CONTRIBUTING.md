# Contributing

Develop on `development` and submit focused pull requests to `main`.

```sh
uv sync --locked
uv run python tools/check_all.py
```

Behavior changes need an independent reference or regression test and updated
public API documentation. See [validation](docs/VALIDATION.md).

Build packages with `tools/release.py`. Published tags and artifacts are immutable;
increment both recipe build fields for a rebuild of the same version.
`python tools/release.py community --output DIR` exports a pinned community recipe.
Community builds start at zero; use `--build-number N` for subsequent rebuilds.
