from std.collections import ImmSpan
from filelock_mojo import MappedFile


def escaped(path: String) raises -> ImmSpan[UInt8, origin_of(path)]:
    var mapped = MappedFile(path, 128)
    return mapped.view()


def main() raises:
    var path = String("checkpoint")
    _ = escaped(path)
