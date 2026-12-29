from filelock_mojo import FileLock

def main() raises:
    var owner = FileLock("unused.lock",timeout=0)
    var hold = owner.acquire_guard()
    var copy = hold
    print(hold.is_active(),copy.is_active())
