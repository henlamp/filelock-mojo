# SPDX-License-Identifier: MIT
"""Native atomic writer scheduling; Python independently observes files."""
from std.os import listdir, stat
from std.os.path import basename, dirname
from std.sys import argv
from std.testing import assert_equal, assert_true
from std.time import perf_counter, sleep
from filelock_mojo import atomic_write, locked_read
from process_contracts import Workers


def initial() -> String:
    return "previous complete checkpoint\n"


def payload(index: Int) -> String:
    return String(
        "writer=", index, "; héllø 世界\n", (String(index) + ";") * 4096
    )


def temporaries(target: String) raises -> Int:
    var count = 0
    var prefix = basename(target) + ".tmp-"
    for name in listdir(dirname(target)):
        if name.startswith(prefix):
            count += 1
    return count


def prepare(target: String, directory: String) raises:
    atomic_write(target, initial())
    assert_equal(stat(target).st_mode & 0o777, 0o600)
    assert_equal(locked_read(target, initial().byte_length()), initial())
    for limit in [1, -1]:
        var rejected = False
        try:
            _ = locked_read(target, limit)
        except:
            rejected = True
        assert_true(rejected)
    for bad in ["", directory]:
        var rejected = False
        try:
            atomic_write(bad, "never published")
        except:
            rejected = True
        assert_true(rejected)
    for name in listdir(dirname(target)):
        assert_true(".tmp-" not in name, "failed publication left a temporary")


def write_batch(executable: String, target: String) raises:
    for batch in range(6):
        var workers = Workers()
        for i in range(8):
            workers.spawn(executable, ["write", target, payload(batch * 8 + i)])
        workers.join(30)
    print("WRITERS 48")


def kill_recover(executable: String, target: String) raises:
    atomic_write(target, initial())
    var inode = stat(target + ".lock").st_ino
    var workers = Workers()
    workers.spawn(executable, ["large", target, ""])
    var deadline = perf_counter() + 30
    while temporaries(target) == 0:
        if workers.children[0].poll().has_exited() or perf_counter() > deadline:
            raise Error("Writer never reached its private temporary")
        sleep(0.001)
    workers.stop(0)
    with open(target, "r") as stream:
        assert_equal(stream.read(), initial())
    var orphans = temporaries(target)
    atomic_write(target, "recovered")
    assert_equal(locked_read(target, 9), "recovered")
    assert_equal(stat(target + ".lock").st_ino, inode)
    print('{"orphan_temporaries_after_kill":', orphans, "}")


def main() raises:
    var args = argv()
    assert_true(len(args) >= 4)
    if args[1] == "prepare":
        prepare(args[2], args[3])
    elif args[1] == "writers":
        write_batch(args[2], args[3])
    elif args[1] == "kill":
        kill_recover(args[2], args[3])
    else:
        raise Error("Unknown atomic test mode")
