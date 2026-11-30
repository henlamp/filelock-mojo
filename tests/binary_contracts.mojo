# SPDX-FileCopyrightText: 2026 henlamp
# SPDX-License-Identifier: MIT
from std.collections import List, ImmSpan, Span
from std.sys import argv
from std.testing import assert_equal, assert_true
from std.ffi import c_int, external_call
from std.memory import Pointer
from filelock_mojo import (
    AtomicWriter,
    FileLock,
    LockedReader,
    MappedFile,
    atomic_write,
    atomic_write_bytes,
    locked_read,
    locked_read_bytes,
)


def main() raises:
    var path = argv()[1]
    var first: List[UInt8] = [0, 255, 128, 3]
    var second: List[UInt8] = [42, 0]
    atomic_write_bytes(path, ImmSpan(first), replace=False, durable=True)
    assert_equal(locked_read_bytes(path, 4), first)
    var rejected = False
    try:
        atomic_write_bytes(path, ImmSpan(second), replace=False)
    except:
        rejected = True
    assert_true(rejected)
    assert_equal(locked_read_bytes(path, 4), first)
    rejected = False
    try:
        _ = locked_read_bytes(path, 3)
    except:
        rejected = True
    assert_true(rejected)
    _publish(path, ImmSpan(first), ImmSpan(second))
    var expected: List[UInt8] = [0, 255, 128, 3, 42, 0]
    assert_equal(locked_read_bytes(path, 6), expected)
    _mapped(path, ImmSpan(expected))
    _discard(path, ImmSpan(second))
    assert_equal(locked_read_bytes(path, 6), expected)
    var reader = LockedReader(path)
    var buffer = List[UInt8](length=6, fill=0)
    assert_equal(reader.read_into(Span(buffer)), 6)
    assert_equal(buffer, expected)
    assert_equal(reader.read_into(Span(buffer)), 0)
    var empty_path = String(path, ".empty")
    var empty = List[UInt8]()
    atomic_write_bytes(empty_path, ImmSpan(empty))
    _mapped(empty_path, ImmSpan(empty))
    rejected = False
    try:
        _ = MappedFile(path, 5)
    except:
        rejected = True
    assert_true(rejected)
    _text_contract(String(path, ".text"))
    _mapping_fork_contract(path)
    for i in range(2, len(argv())):
        _reject_special(String(argv()[i]))


def _reject_special(path: String) raises:
    for _ in range(8):
        var rejected = False
        try:
            _ = LockedReader(path, timeout=0)
        except e:
            rejected = "regular file" in String(e)
        assert_true(rejected)
        rejected = False
        try:
            _ = MappedFile(path, 1024, timeout=0)
        except e:
            rejected = "regular file" in String(e)
        assert_true(rejected)
        var marker = FileLock(String(path, ".lock"), timeout=0)
        assert_true(marker.try_acquire())
        marker.release()


def _text_contract(path: String) raises:
    atomic_write(path, "ä🙂")
    assert_equal(locked_read(path, 6), "ä🙂")
    for limit in range(6):
        var rejected = False
        try:
            _ = locked_read(path, limit)
        except e:
            rejected = "exceeds read limit" in String(e)
        assert_true(rejected)
    var invalid: List[UInt8] = [255]
    atomic_write_bytes(path, ImmSpan(invalid))
    var rejected = False
    try:
        _ = locked_read(path, 1)
    except e:
        rejected = "UTF-8" in String(e)
    assert_true(rejected)


def _mapping_fork_contract(path: String) raises:
    var mapped = MappedFile(path, 6)
    var child = external_call["fork", c_int]()
    if child < 0:
        raise Error("fork failed")
    if child == 0:
        var rejected = False
        try:
            _ = mapped.view()
        except e:
            rejected = "another process" in String(e)
        (mapped^).__deinit__()
        external_call["_exit", NoneType](c_int(0 if rejected else 1))
        return
    var status: c_int = -1
    assert_equal(
        external_call["waitpid", c_int](child, Pointer(to=status), c_int(0)),
        child,
    )
    assert_equal(status, 0)
    assert_equal(len(mapped.view()), 6)


def _publish(
    path: String, first: ImmSpan[UInt8, _], second: ImmSpan[UInt8, _]
) raises:
    var writer = AtomicWriter(path)
    writer.write(first)
    writer.write(second)
    writer.publish()


def _discard(path: String, bytes: ImmSpan[UInt8, _]) raises:
    var writer = AtomicWriter(path)
    writer.write(bytes)


def _mapped(path: String, expected: ImmSpan[UInt8, _]) raises:
    var mapped = MappedFile(path, len(expected))
    var view = mapped.view()
    assert_equal(len(view), len(expected))
    for i in range(len(view)):
        assert_equal(view[i], expected[i])
