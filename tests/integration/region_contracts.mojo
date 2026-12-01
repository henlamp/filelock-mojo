# SPDX-FileCopyrightText: 2026 henlamp
# SPDX-License-Identifier: MIT
from std.sys import argv
from std.testing import assert_true
from filelock_mojo import region_lock, LockErrorKind, LockMode


def main() raises:
    var path = String(argv()[1])
    if len(argv()) > 2:
        var lock = region_lock(
            path,
            Int(String(argv()[2])),
            Int(String(argv()[3])),
            mode=LockMode.shared if argv()[4] == "shared" else LockMode.exclusive,
        )
        print("ACQUIRED" if lock.try_acquire() else "CONTENDED")
        return
    var left = region_lock(path, 0, 64)
    var right = region_lock(path, 64, 64)
    var overlap = region_lock(path, 32, 64)
    assert_true(left.try_acquire())
    assert_true(right.try_acquire())
    assert_true(not overlap.try_acquire())
    left.release()
    assert_true(not overlap.try_acquire())
    right.release()
    assert_true(overlap.try_acquire())
    overlap.release()
    var a = region_lock(path, 0, 0, mode=.shared)
    var b = region_lock(path, 96, 16, mode=.shared)
    var writer = region_lock(path, 96, 16)
    assert_true(a.try_acquire())
    assert_true(b.try_acquire())
    assert_true(not writer.try_acquire())
    a.release()
    assert_true(not writer.try_acquire())
    b.release()
    assert_true(writer.try_acquire())
    writer.release()
    var rejected = False
    try:
        _ = region_lock(path, -1, 2)
    except e:
        assert_true(e.kind == LockErrorKind.invalid_range)
        rejected = True
    assert_true(rejected)
