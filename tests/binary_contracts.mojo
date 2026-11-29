# SPDX-FileCopyrightText: 2026 henlamp
# SPDX-License-Identifier: MIT
from std.collections import List, ImmSpan, Span
from std.sys import argv
from std.testing import assert_equal, assert_true
from filelock_mojo import (
    AtomicWriter,
    LockedReader,
    MappedFile,
    atomic_write_bytes,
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
