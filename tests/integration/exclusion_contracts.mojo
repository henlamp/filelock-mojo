# SPDX-License-Identifier: MIT
"""Native inter-process read/write and shared/exclusive exclusion."""
from std.sys import argv
from std.testing import assert_true, assert_equal
from filelock_mojo import FileLock, ReadWriteLock
from process_contracts import Workers


def main() raises:
    var args = argv()
    assert_equal(len(args), 4, "WORKER DIRECTORY LOCK")
    var executable = args[1]
    var root = args[2]
    var path = args[3]
    var rw = ReadWriteLock(path)
    var workers = Workers()
    for i in range(2):
        var marker = root + "/rw-reader-" + String(i) + ".ready"
        workers.spawn(executable, ["rw_read_hold", path, marker])
        workers.ready(i, marker)
    assert_true(rw.try_acquire_read())
    rw.release()
    assert_true(not rw.try_acquire_write())
    workers.stop(0)
    assert_true(not rw.try_acquire_write())
    workers.stop(1)
    assert_true(rw.try_acquire_write())
    rw.release()
    var marker = root + "/rw-writer.ready"
    workers.spawn(executable, ["rw_write_hold", path, marker])
    workers.ready(2, marker)
    assert_true(not rw.try_acquire_read())
    assert_true(not rw.try_acquire_write())
    workers.stop(2)

    var shared = FileLock(path, mode=.shared)
    var exclusive = FileLock(path)
    for i in range(2):
        marker = root + "/reader-" + String(i) + ".ready"
        workers.spawn(executable, ["shared_hold", path, marker])
        workers.ready(3 + i, marker)
    assert_true(shared.try_acquire())
    shared.release()
    assert_true(not exclusive.try_acquire())
    workers.stop(3)
    assert_true(not exclusive.try_acquire())
    workers.stop(4)
    assert_true(exclusive.try_acquire())
    exclusive.release()
    marker = root + "/exclusive.ready"
    workers.spawn(executable, ["hold", path, marker])
    workers.ready(5, marker)
    assert_true(not shared.try_acquire())
    workers.stop(5)
    print("PASS native inter-process exclusion and killed-holder recovery")
