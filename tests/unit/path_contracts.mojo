# SPDX-FileCopyrightText: 2026 henlamp
# SPDX-License-Identifier: MIT
from std.sys import argv
from std.ffi import c_int, external_call
from std.testing import assert_equal, assert_true
from filelock_mojo import AtomicWriter, FileLock, locked_read


def change_directory(var path: String) raises:
    if external_call["chdir", c_int](path.as_c_string_span()) != 0:
        raise Error("chdir failed")


def main() raises:
    var args = argv()
    change_directory(args[1])
    var marker = FileLock("marker.lock")
    marker.acquire()
    marker.release()
    var writer = AtomicWriter("value.txt")
    writer.write(String("sample").as_bytes())
    var flags = external_call["fcntl", c_int, num_fixed_args=2](
        writer._temporary._fd, c_int(1)
    )
    assert_true(flags >= 0 and (flags & 1) != 0)
    change_directory(args[2])
    writer.publish(durable=True)
    (writer^).__deinit__()
    assert_equal(locked_read(String(args[1], "/value.txt")), "sample")
    marker.acquire()
    marker.release()
    change_directory(args[1])
    var discard = AtomicWriter("discard.txt")
    discard.write(String("discarded").as_bytes())
    change_directory(args[2])
    (discard^).__deinit__()
