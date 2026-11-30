# SPDX-FileCopyrightText: 2026 henlamp
# SPDX-License-Identifier: MIT
"""Atomic publication and bounded reads under a stable process lock."""
from std.collections import Array, ImmSpan, List, Span
from std.ffi import c_int, c_ssize_t, external_call
from std.memory import Pointer
from std.origin import MutUntrackedOrigin
from std.sys import CompilationTarget
from .locking import (
    FileLock,
    _errno,
    _pid,
    _valid_path,
    _O_CLOEXEC,
    _O_NONBLOCK,
    _EINTR,
)


def _validate_data_path(path: String) raises:
    if not _valid_path(path):
        raise Error("Atomic file path must not be empty or contain NUL")


def _path_bytes(path: String) raises -> List[UInt8]:
    _validate_data_path(path)
    var data = List[UInt8](length=path.byte_length() + 1, fill=0)
    var i = 0
    for byte in path.bytes():
        data[i] = byte
        i += 1
    return data^


def _require_regular(fd: c_int) raises:
    # fstat operates on the opened descriptor, not a separately resolved path.
    # The native C oracle checks the supported 64-bit stat layouts.
    var record = Array[UInt64, 32](fill=0)
    var rc: c_int
    comptime if CompilationTarget.is_macos() and not CompilationTarget.is_arm():
        rc = external_call["fstat$INODE64", c_int](fd, record.unsafe_ptr())
    else:
        rc = external_call["fstat", c_int](fd, record.unsafe_ptr())
    if rc != 0:
        raise Error(String("Cannot inspect opened file: errno=", _errno()))
    var mode: UInt64
    comptime if CompilationTarget.is_macos():
        mode = (record[0] >> 32) & 0xFFFF
    elif CompilationTarget.is_arm():
        mode = record[2] & 0xFFFFFFFF
    else:
        mode = record[3] & 0xFFFFFFFF
    if (mode & 0o170000) != 0o100000:
        raise Error("Locked readers require a regular file")


struct _Temporary(Movable):
    var _name: List[UInt8]
    var _fd: c_int
    var _created: Bool
    var _owner: Int

    def __init__(out self, path: String) raises:
        self._name = _path_bytes(String(path, ".tmp-XXXXXX"))
        self._fd = -1
        self._created = False
        self._owner = _pid()
        self._fd = external_call["mkstemp", c_int](self._name.unsafe_ptr())
        if self._fd < 0:
            raise Error(
                String("Cannot create atomic temporary: errno=", _errno())
            )
        self._created = True
        if (
            external_call["fcntl", c_int, num_fixed_args=2](
                self._fd, c_int(2), c_int(1)
            )
            < 0
        ):
            var cause = _errno()
            _ = external_call["close", c_int](self._fd)
            self._fd = -1
            if external_call["unlink", c_int](self._name.unsafe_ptr()) == 0:
                self._created = False
            raise Error(String("Cannot set close-on-exec: errno=", cause))

    def __deinit__(deinit self):
        if self._fd >= 0:
            _ = external_call["close", c_int](self._fd)
        if self._created and self._owner == _pid():
            _ = external_call["unlink", c_int](self._name.unsafe_ptr())

    def _check_open(self) raises:
        if self._fd < 0 or self._owner != _pid():
            raise Error(
                "Atomic temporary is closed or belongs to another process"
            )

    def write(mut self, bytes: ImmSpan[UInt8, _]) raises:
        self._check_open()
        var offset = 0
        while offset < len(bytes):
            var count = external_call["write", c_ssize_t](
                self._fd,
                bytes.unsafe_ptr().unsafe_offset(offset),
                len(bytes) - offset,
            )
            if count < 0 and _errno() == _EINTR:
                continue
            if count <= 0:
                var cause = _errno()
                _ = external_call["close", c_int](self._fd)
                self._fd = -1
                raise Error(
                    String("Cannot write atomic temporary: errno=", cause)
                )
            offset += Int(count)

    def publish(mut self, path: String, replace: Bool) raises:
        self._check_open()
        if external_call["fsync", c_int](self._fd) != 0:
            raise Error(
                String("Cannot sync atomic temporary: errno=", _errno())
            )
        var fd = self._fd
        self._fd = -1
        if external_call["close", c_int](fd) != 0:
            raise Error(
                String("Cannot close atomic temporary: errno=", _errno())
            )
        var destination = _path_bytes(path)
        var status: c_int
        if replace:
            status = external_call["rename", c_int](
                self._name.unsafe_ptr(), destination.unsafe_ptr()
            )
        else:
            status = external_call["link", c_int](
                self._name.unsafe_ptr(), destination.unsafe_ptr()
            )
        if status != 0:
            raise Error(String("Cannot publish atomic file: errno=", _errno()))
        if replace:
            self._created = False
        elif external_call["unlink", c_int](self._name.unsafe_ptr()) == 0:
            self._created = False


def _sync_parent(path: String) raises:
    var parent = _path_bytes(path)
    var slash = -1
    for i in range(len(parent) - 1):
        if parent[i] == 47:
            slash = i
    if slash < 0:
        parent = _path_bytes(".")
    else:
        parent[max(1, slash)] = 0
    var fd = external_call["open", c_int, num_fixed_args=2](
        parent.unsafe_ptr(), c_int(_O_CLOEXEC)
    )
    if fd < 0:
        raise Error(
            String("File published; cannot open parent: errno=", _errno())
        )
    var rc = external_call["fsync", c_int](fd)
    var cause = _errno()
    _ = external_call["close", c_int](fd)
    if rc != 0:
        raise Error(String("File published; cannot sync parent: errno=", cause))


struct AtomicWriter(Movable):
    """Stream bytes into a private temporary while holding the marker lock.

    Destruction without publication discards the temporary. Publication is
    single-use. A directory sync failure happens after publication.
    """

    var _path: String
    var _lock: FileLock
    var _temporary: _Temporary

    def __init__(out self, path: String, timeout: Float64 = 5) raises:
        """Acquire the exclusive marker and create a private temporary."""
        _validate_data_path(path)
        self._path = path
        self._lock = FileLock(String(path, ".lock"), timeout=timeout)
        self._lock.acquire()
        self._temporary = _Temporary(path)

    def write(mut self, bytes: ImmSpan[UInt8, _]) raises:
        """Append bytes, handling partial writes and interrupted syscalls."""
        self._temporary.write(bytes)

    def publish(
        mut self, *, replace: Bool = True, durable: Bool = False
    ) raises:
        """Publish once; optionally refuse replacement and sync the parent."""
        self._temporary.publish(self._path, replace)
        if durable:
            _sync_parent(self._path)


def atomic_write_bytes(
    path: String,
    content: ImmSpan[UInt8, _],
    timeout: Float64 = 5,
    *,
    replace: Bool = True,
    durable: Bool = False,
) raises:
    """Atomically publish arbitrary bytes with optional no-replace semantics."""
    var writer = AtomicWriter(path, timeout)
    writer.write(content)
    writer.publish(replace=replace, durable=durable)


struct LockedReader(Movable):
    """Stream a snapshot under the shared cooperating-process lock."""

    var _lock: FileLock
    var _fd: c_int
    var _owner: Int

    def __init__(out self, path: String, timeout: Float64 = 5) raises:
        """Acquire the shared marker and open the local data file."""
        var name = _path_bytes(path)
        self._lock = FileLock(
            String(path, ".lock"), mode=.shared, timeout=timeout
        )
        self._lock.acquire()
        self._owner = _pid()
        self._fd = external_call["open", c_int, num_fixed_args=2](
            name.unsafe_ptr(), c_int(_O_CLOEXEC | _O_NONBLOCK)
        )
        if self._fd < 0:
            raise Error(String("Cannot open atomic file: errno=", _errno()))
        try:
            _require_regular(self._fd)
        except e:
            _ = external_call["close", c_int](self._fd)
            self._fd = -1
            raise e^

    def __deinit__(deinit self):
        if self._fd >= 0:
            _ = external_call["close", c_int](self._fd)

    def _check_owner(self) raises:
        if self._owner != _pid():
            raise Error("Reader belongs to another process")

    def read_into(
        mut self, destination: Span[mut=True, UInt8, _]
    ) raises -> Int:
        """Read up to the span's length; zero indicates EOF or an empty span."""
        self._check_owner()
        if len(destination) == 0:
            return 0
        while True:
            var count = external_call["read", c_ssize_t](
                self._fd, destination.unsafe_ptr(), len(destination)
            )
            if count < 0 and _errno() == _EINTR:
                continue
            if count < 0:
                raise Error(String("Cannot read atomic file: errno=", _errno()))
            return Int(count)


def locked_read_bytes(
    path: String, max_bytes: Int = 1048576, timeout: Float64 = 5
) raises -> List[UInt8]:
    """Return owned bytes, rejecting files larger than the explicit limit."""
    if max_bytes < 0 or max_bytes > 67108864:
        raise Error("Atomic read limit must be between zero and 64 MiB")
    var reader = LockedReader(path, timeout)
    var buffer = List[UInt8](length=min(max_bytes + 1, 65536), fill=0)
    var result = List[UInt8]()
    while True:
        var remaining = max_bytes - len(result)
        var count = reader.read_into(
            Span(buffer)[: min(len(buffer), remaining + 1)]
        )
        if count == 0:
            return result^
        if count > remaining:
            raise Error("Atomic file exceeds read limit")
        for i in range(count):
            result.append(buffer[i])


struct MappedFile(Movable):
    """Read-only mapping of a stable local file, holding the shared marker.

    All mutators must honor the marker; truncating a mapped inode externally
    can invalidate memory. The view borrows this move-only owner.
    """

    var _reader: LockedReader
    var _address: Int
    var _size: Int

    def __init__(
        out self, path: String, max_bytes: Int, timeout: Float64 = 5
    ) raises:
        """Open and map at most max_bytes without copying; empty files are valid.
        """
        if max_bytes < 0:
            raise Error("Mapping size limit cannot be negative")
        self._reader = LockedReader(path, timeout)
        self._address = 0
        self._size = 0
        var end = external_call["lseek", Int64](
            self._reader._fd, Int64(0), c_int(2)
        )
        if end < 0 or end > Int64(max_bytes):
            raise Error(
                "Mapping file must be seekable and within the size limit"
            )
        if end == 0:
            return
        var pointer = external_call["mmap", Pointer[UInt8, MutUntrackedOrigin]](
            Int(0),
            Int(end),
            c_int(1),
            c_int(2),
            self._reader._fd,
            Int64(0),
        )
        if Int(pointer) == -1:
            raise Error(String("Cannot map file: errno=", _errno()))
        self._address = Int(pointer)
        self._size = Int(end)

    def __deinit__(deinit self):
        """Unmap storage before releasing the shared reader."""
        if self._size:
            _ = external_call["munmap", c_int](
                Pointer[UInt8, MutUntrackedOrigin](
                    unsafe_from_address=self._address
                ),
                self._size,
            )

    def view(self) raises -> ImmSpan[UInt8, origin_of(self)]:
        """Borrow immutable bytes until the mapping is destroyed or moved."""
        self._reader._check_owner()
        if not self._size:
            return ImmSpan[UInt8, origin_of(self)]()
        return ImmSpan(
            unsafe_ptr=Pointer[UInt8, origin_of(self)](
                unsafe_from_address=self._address
            ),
            length=self._size,
        )


def atomic_write(path: String, content: String, timeout: Float64 = 5) raises:
    """Replace UTF-8 text under path+'.lock'; publication is one atomic rename.

    A pre-publication failure preserves the previous file. A killed writer may
    leave an unreferenced temporary; other writers never reuse it. The lock marker
    must not be deleted. Publication replaces permissions with mode 0600.
    """
    atomic_write_bytes(path, content.as_bytes(), timeout)


def locked_read(
    path: String, max_bytes: Int = 1048576, timeout: Float64 = 5
) raises -> String:
    """Read bounded UTF-8 text under the matching shared lock.

    Cooperating writers use atomic_write. A read beyond max_bytes fails; returned
    text owns its storage. Limits must be between zero and 64 MiB.
    """
    var data = locked_read_bytes(path, max_bytes, timeout)
    return String(from_utf8=ImmSpan(data))
