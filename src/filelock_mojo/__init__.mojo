# SPDX-FileCopyrightText: 2026 henlamp
# SPDX-License-Identifier: MIT

"""Native kernel-backed inter-process locks for Mojo 1.1."""
from .locking import (
    FileLock,
    ScopedFileLock,
    HeldFileLock,
    LockMode,
    LockError,
    LockErrorKind,
    region_lock,
)
from .readwrite import ReadWriteLock
from .atomic import (
    AtomicWriter,
    LockedReader,
    MappedFile,
    atomic_write,
    atomic_write_bytes,
    locked_read,
    locked_read_bytes,
)
