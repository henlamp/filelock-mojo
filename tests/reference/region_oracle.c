/* Independent system ABI and cross-process region locking reference. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#if defined(__APPLE__)
_Static_assert(sizeof(struct stat) <= 256 && offsetof(struct stat, st_mode) == 4 && sizeof(mode_t) == 2, "Darwin stat layout");
_Static_assert(sizeof(struct flock) == 24, "Darwin flock size");
_Static_assert(offsetof(struct flock, l_start) == 0 && offsetof(struct flock, l_len) == 8 &&
               offsetof(struct flock, l_pid) == 16 && offsetof(struct flock, l_type) == 20 &&
               offsetof(struct flock, l_whence) == 22, "Darwin flock layout");
_Static_assert(F_OFD_SETLK == 90 && F_RDLCK == 1 && F_WRLCK == 3 && F_UNLCK == 2, "Darwin constants");
#elif defined(__linux__)
#if defined(__aarch64__)
_Static_assert(sizeof(struct stat) <= 256 && offsetof(struct stat, st_mode) == 16 && sizeof(mode_t) == 4, "Linux ARM stat layout");
#else
_Static_assert(sizeof(struct stat) <= 256 && offsetof(struct stat, st_mode) == 24 && sizeof(mode_t) == 4, "Linux x86-64 stat layout");
#endif
_Static_assert(sizeof(struct flock) == 32, "Linux flock size");
_Static_assert(offsetof(struct flock, l_type) == 0 && offsetof(struct flock, l_whence) == 2 &&
               offsetof(struct flock, l_start) == 8 && offsetof(struct flock, l_len) == 16 &&
               offsetof(struct flock, l_pid) == 24, "Linux flock layout");
_Static_assert(F_OFD_SETLK == 37 && F_RDLCK == 0 && F_WRLCK == 1 && F_UNLCK == 2, "Linux constants");
#else
#error Unsupported target
#endif
_Static_assert(S_IFMT == 0170000 && S_IFREG == 0100000, "File type constants");

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    int fd = open(argv[1], O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (fd < 0) return 2;
    struct flock lock = {.l_type = F_WRLCK, .l_whence = SEEK_SET, .l_start = 64, .l_len = 64};
    if (fcntl(fd, F_OFD_SETLK, &lock) < 0) return 3;
    FILE *ready = fopen(argv[2], "w");
    if (!ready) return 4;
    fclose(ready);
    (void)getchar();
    close(fd);
    return 0;
}
