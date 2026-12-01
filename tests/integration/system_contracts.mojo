# SPDX-License-Identifier: MIT
"""Compare lock markers with independent POSIX filesystem and kernel calls."""
from std.ffi import c_int, external_call
from std.os import stat
from std.sys import CompilationTarget, argv
from std.testing import assert_equal, assert_true
from filelock_mojo import FileLock, LockMode
from process_contracts import write


def read_text(path: String) raises -> String:
    with open(path, "r") as stream:
        return stream.read()


def acquire_marker(path: String, mode: LockMode = .exclusive) raises:
    var lock = FileLock(path, mode=mode)
    assert_true(lock.try_acquire())
    lock.release()


def marker_error(path: String, errno: Int = 0) raises:
    var rejected = False
    try:
        var lock = FileLock(path)
        _ = lock.try_acquire()
    except e:
        rejected = e.kind == .system and (errno == 0 or e.errno == errno)
    assert_true(rejected, "unexpected marker error: " + path)


def kernel_errno() -> Int:
    comptime if CompilationTarget.is_macos():
        return Int(
            external_call[
                "__error", Pointer[c_int, MutUntrackedOrigin]
            ]().unsafe_load()
        )
    else:
        return Int(
            external_call[
                "__errno_location", Pointer[c_int, MutUntrackedOrigin]
            ]().unsafe_load()
        )


def fifo_result(var path: String, shared: Bool) raises -> String:
    # Independent POSIX oracle; no filelock_mojo implementation constants.
    comptime nonblocking = 4 if CompilationTarget.is_macos() else 2048
    var fd = external_call["open", c_int, num_fixed_args=2](
        path.as_c_string_span(), c_int(nonblocking | (0 if shared else 2))
    )
    assert_true(fd >= 0, "raw FIFO open failed")
    var result = external_call["flock", c_int](
        fd, c_int((1 if shared else 2) | 4)
    )
    var expected = kernel_errno() if result != 0 else 0
    _ = external_call["close", c_int](fd)
    var observed = 0
    var acquired = False
    var lock = FileLock(
        path, mode=LockMode.shared if shared else LockMode.exclusive
    )
    try:
        acquired = lock.try_acquire()
        if acquired:
            lock.release()
    except e:
        # A contention result is not equivalent to a kernel system error.
        if not (e.kind == .system):
            raise Error("Native FIFO lock did not match raw kernel result")
        observed = e.errno
    assert_equal(observed, expected)
    assert_equal(acquired, expected == 0)
    return (
        '"acquired"' if expected
        == 0 else '{"kernel_errno":' + String(expected) + "}"
    )


def main() raises:
    var root = argv()[1]
    var readonly = root + "/read-only-marker.lock"
    write(readonly, "retain")
    assert_equal(
        external_call["chmod", c_int](
            readonly.as_c_string_span(), c_int(0o400)
        ),
        0,
    )
    acquire_marker(readonly, .shared)
    assert_equal(read_text(readonly), "retain")
    var fifo = root + "/fifo-marker.lock"
    assert_equal(
        external_call["mkfifo", c_int](fifo.as_c_string_span(), c_int(0o600)), 0
    )
    var shared = fifo_result(fifo, True)
    var exclusive = fifo_result(fifo, False)

    var persistent = root + "/persistent.lock"
    write(persistent, "keep these bytes")
    var inode = stat(persistent).st_ino
    acquire_marker(persistent)
    assert_equal(read_text(persistent), "keep these bytes")
    assert_equal(stat(persistent).st_ino, inode)
    var fresh = root + "/private-mode.lock"
    acquire_marker(fresh)
    assert_equal(stat(fresh).st_mode & 0o777, 0o600)
    var symlink = root + "/symlink.lock"
    assert_equal(
        external_call["symlink", c_int](
            persistent.as_c_string_span(), symlink.as_c_string_span()
        ),
        0,
    )
    marker_error(symlink)
    assert_equal(read_text(persistent), "keep these bytes")
    marker_error(root + "/missing/lock", 2)
    print(
        '{"shared_read_only_marker":"passed",'
        ' "fifo_open_without_peer":{"shared_try":'
        + shared
        + ',"try":'
        + exclusive
        + '}, "persistent_marker_identity_and_contents":"passed",'
        ' "private_creation_mode":"0600",'
        ' "symlink_final_component_rejection":"passed",'
        ' "filesystem_error_is_not_contention":"passed"}'
    )
