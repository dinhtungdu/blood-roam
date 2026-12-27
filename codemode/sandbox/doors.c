// Takes away what the script program could reach: files, the network, other programs. What stays is reading its
// input and writing its output, which are open already. Scripts can't ask for more anyway. This is for the day a script
// finds a mistake in QuickJS: Pi runs it inside WebAssembly, and here it is machine code.
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <unistd.h>

#ifdef __APPLE__
#include <sandbox.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int shut(void) {
    char *why = NULL;
    if (sandbox_init("(version 1)(deny default)", 0, &why) == 0) return 0;
    if (why) sandbox_free_error(why);
    return -1;
}
#endif

#ifdef __linux__
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <sys/prctl.h>
#include <sys/syscall.h>

#if defined(__x86_64__)
#define ARCH AUDIT_ARCH_X86_64
#elif defined(__aarch64__)
#define ARCH AUDIT_ARCH_AARCH64
#endif

#define LOAD(field) BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, field))
#define ALLOW(call) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_##call, 0, 1), BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)

// Any other system call fails with "not permitted".
static int shut(void) {
    struct sock_filter rules[] = {
        LOAD(arch),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, ARCH, 1, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        LOAD(nr),
        ALLOW(read), ALLOW(write), ALLOW(writev), ALLOW(close), ALLOW(ppoll),
#ifdef SYS_poll
        ALLOW(poll),
#endif
        ALLOW(mmap), ALLOW(munmap), ALLOW(mremap), ALLOW(madvise), ALLOW(mprotect), ALLOW(brk),
        ALLOW(futex), ALLOW(sched_yield), ALLOW(restart_syscall),
        ALLOW(clock_gettime), ALLOW(getpid), ALLOW(getppid), ALLOW(gettid),
        ALLOW(rt_sigaction), ALLOW(rt_sigprocmask), ALLOW(rt_sigreturn), ALLOW(sigaltstack),
        ALLOW(exit), ALLOW(exit_group),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | EPERM),
    };
    struct sock_fprog all = { sizeof(rules) / sizeof(rules[0]), rules };
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) return -1;
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &all);
}
#endif

int32_t cm_shut(void) {
    // Files the agent had open and passed on by mistake.
    for (int fd = 3; fd < 256; fd++) close(fd);
    struct rlimit none = { 0, 0 };
    setrlimit(RLIMIT_CORE, &none);
    return shut();
}

// For the test: how many doors are still open.
int32_t cm_try_doors(void) {
    int open_doors = 0;
    int fd = open("/etc/passwd", O_RDONLY);
    if (fd >= 0) { fprintf(stderr, "it can read a file\n"); open_doors++; }
    fd = open("/tmp/codemode-door", O_WRONLY | O_CREAT, 0600);
    if (fd >= 0) { fprintf(stderr, "it can write a file\n"); open_doors++; }
    // On a Mac a socket can be made, but not connected.
    struct sockaddr_storage nobody = { 0 };
    nobody.ss_family = AF_INET;
    ((unsigned char *)&nobody)[3] = 9;
    ((unsigned char *)&nobody)[4] = 127;
    ((unsigned char *)&nobody)[7] = 1;
    fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd >= 0 && (connect(fd, (struct sockaddr *)&nobody, 16) == 0 || errno != EPERM)) { fprintf(stderr, "it can reach the network\n"); open_doors++; }
    pid_t pid = fork();
    if (pid == 0) _exit(0);
    if (pid > 0) { fprintf(stderr, "it can start a program\n"); open_doors++; }
    return open_doors;
}
