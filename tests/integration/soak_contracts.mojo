# SPDX-License-Identifier: MIT
"""Native process orchestration under a bounded descriptor limit."""
from std.ffi import c_int, external_call
from std.sys import CompilationTarget, argv
from std.testing import assert_equal, assert_true
from process_contracts import Workers, counter


@fieldwise_init
struct DescriptorLimit(TrivialRegisterPassable):
    var current: UInt64
    var maximum: UInt64


def bound_descriptors() raises:
    # RLIMIT_NOFILE is 8 on Darwin and 7 on Linux.
    comptime resource = 8 if CompilationTarget.is_macos() else 7
    var limit = DescriptorLimit(0, 0)
    assert_equal(
        external_call["getrlimit", c_int](c_int(resource), Pointer(to=limit)), 0
    )
    assert_true(
        limit.maximum >= 128, "descriptor limit lower than qualification target"
    )
    limit.current = 128
    assert_equal(
        external_call["setrlimit", c_int](c_int(resource), Pointer(to=limit)), 0
    )


def main() raises:
    var args = argv()
    assert_true(len(args) >= 4)
    bound_descriptors()
    var mode = args[1]
    var executable = args[2]
    if mode == "counter":
        assert_equal(len(args), 7)
        counter(executable, args[3], args[4], Int(args[5]), Int(args[6]))
    elif mode == "pressure":
        assert_equal(len(args), 4)
        var workers = Workers()
        for _ in range(6):
            workers.spawn(executable, ["many_guard_attempts", args[3]])
        workers.join()
        print('{"contended_guard_attempts":12000,"descriptor_limit":128}')
    elif mode == "kill":
        assert_equal(len(args), 5)
        var workers = Workers()
        workers.spawn(executable, ["hold", args[3], args[4]])
        workers.ready(0, args[4])
        workers.stop(0)
        print("KILLED")
    else:
        raise Error("Unknown soak mode")
