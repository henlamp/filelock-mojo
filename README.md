# FileLock Mojo

Unix file locks, atomic writes and bounded reads for Mojo on macOS and Linux.

## Install

```sh
pixi init filelock-demo -c https://repo.prefix.dev/modular-community -c https://conda.modular.com/max -c conda-forge
cd filelock-demo
pixi add filelock-mojo
```

## Use

Save this program as `example.mojo`.

```mojo
from filelock_mojo import atomic_write, locked_read

def main() raises:
    atomic_write("checkpoint.txt", "step=42\n")
    print(locked_read("checkpoint.txt", max_bytes=4096))
```

```sh
pixi run mojo run example.mojo
```

Use a stable lock marker in a trusted local directory. Keep the marker file in place while cooperating processes use it.

## More

[Locking and file I/O](docs/libraries/filelock-mojo.md) · [Platforms and limits](docs/COMPATIBILITY.md) · [Tests](docs/VALIDATION.md)

[MIT](LICENSE). Inspired by [Python filelock](https://github.com/tox-dev/filelock). [Third-party notices](THIRD_PARTY_NOTICES.md)

MAX® and Mojo® are trademarks of Modular, Inc. used under license.
