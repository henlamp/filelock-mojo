# Compatibility

The development source API targets FileLock on Mojo 1.2.0, macOS ARM64
and Linux x86-64. The compiler version is an exact dependency. A `.mojoc`
artifact belongs to the compiler that built it; another compiler needs a rebuild
and its own acceptance run.

## FileLock

The contract covers local Unix kernel locks with fixed shared/exclusive modes,
finite/nonblocking/indefinite acquisition, per-owner recursion, move-only owners,
lazy/eager borrowed guards and selectable read/write ownership. Guards own one
recursion level and borrow the owner. Direct operations raise LockError with a
condition and errno; context boundaries use Error as documented.

A lock marker has a stable inode in a trusted directory. Do not unlink or replace
it while clients may hold it. An owner belongs to one process and is not used
concurrently across threads. New owners are required after fork. Normal owner
cleanup unlocks explicitly; abrupt termination releases a lock only once all
inherited descriptors close. Child cleanup must not unlock the parent's lock.
Filesystem calls and scheduling have no
real-time deadline guarantee. Windows, leases, cross-host exclusion, async
cancellation and fairness are outside this contract.

Atomic text publication uses a unique private temporary and atomic rename
under the destination marker lock. Readers require a regular file and enforce caller byte limits.
Binary publication supports optional directory sync; hardware/filesystem durability
is not guaranteed. Directory-sync errors are reported after publication. The
read-only mapping requires a trusted local file and cooperating mutators.
Acquire fresh mappings after fork; inherited mapping views are not valid for use.

`region_lock` uses open-file-description locks rather than process-owned
POSIX record locks. Overlapping ranges conflict according to their modes;
disjoint ranges do not. A zero length extends to EOF. All peers must use the
same marker inode and region-lock domain, not whole-file `flock`. Kernels or
filesystems without OFD support fail explicitly.

## Compatibility

Patch releases fix documented behavior without changing signatures, ownership,
error categories or accepted inputs. Minor releases add compatible public APIs;
during 0.x development, breaking changes require a new minor version and
migration instructions. Within 0.1.x, the reviewed contract remains compatible.
Security fixes may require a compatibility change; publish its impact and migration instructions. Undocumented
implementation details and internal symbols carry no compatibility promise.

`tests/api` records public declarations and exports. `check_api.py` rejects drift;
baseline changes require a compatibility review.
