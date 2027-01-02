# filelock-mojo

Unix file locks, atomic writes and bounded reads for Mojo. Supports shared and
exclusive locks, binary streaming, mapped reads and byte-range locks.

## Install

```sh
pixi init my-project
cd my-project
pixi workspace channel add https://repo.prefix.dev/modular-community https://conda.modular.com/max
pixi add filelock-mojo
```

## Example

Save as `example.mojo`:

```mojo
from filelock_mojo import atomic_write, locked_read

def main() raises:
    atomic_write("checkpoint.txt", "step=42\n")
    print(locked_read("checkpoint.txt", max_bytes=4096))
```

```sh
pixi run mojo run example.mojo
```

Use the same lock marker in every cooperating process. Never unlink or replace
an active marker, or share an owner across threads. Locks are intended for
trusted local filesystems, not Windows or distributed locking.

Version 0.2.2 targets Mojo 1.3.0 on macOS ARM64 and Linux x86-64.

[API](docs/libraries/filelock-mojo.md) · [Compatibility](docs/COMPATIBILITY.md) ·
[Tests](docs/VALIDATION.md).

[MIT](LICENSE). Inspired by Python filelock; see [third-party notices](THIRD_PARTY_NOTICES.md).

MAX® and Mojo® are trademarks of Modular, Inc. used under license.
