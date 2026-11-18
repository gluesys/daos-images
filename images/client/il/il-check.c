// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Gluesys Co., Ltd.
//
// il-check: runs in the *application's* image (an init container), statically
// linked so it needs nothing from that image. It starts the bundled il-test,
// a dynamically linked program, with the interception library preloaded. If
// that works -- the image has a glibc new enough for the bundle -- the library
// is linked into <bundle>/active/, which is where the application's LD_PRELOAD
// points. Otherwise nothing is linked: the application's LD_PRELOAD names a
// missing file, which glibc ignores with a one-line warning, and I/O stays on
// dfuse. A wrong library is fatal to every process (S0b: glibc 2.31 -> rc 1,
// musl -> rc 127), a missing one is not; that asymmetry is the whole design.
//
// usage: il-check <bundle dir> <libioil|libpil4dfs>
// exit status is always 0 so the pod starts either way; the verdict goes to
// stdout and /dev/termination-log.
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

#define CHECK_TIMEOUT 30

static void verdict(const char *msg)
{
	FILE *f;

	printf("daos-il: %s\n", msg);
	f = fopen("/dev/termination-log", "w");
	if (f != NULL) {
		fprintf(f, "%s\n", msg);
		fclose(f);
	}
}

int main(int argc, char **argv)
{
	char lib[PATH_MAX], test[PATH_MAX], active[PATH_MAX], link_to[PATH_MAX];
	char preload[PATH_MAX + 16], msg[PATH_MAX + 64];
	int status;
	pid_t pid;
	int waited;

	if (argc != 3 || strchr(argv[2], '/') != NULL) {
		fprintf(stderr, "usage: il-check <bundle dir> <library name>\n");
		return 0;
	}
	snprintf(lib, sizeof(lib), "%s/lib/%s.so", argv[1], argv[2]);
	snprintf(test, sizeof(test), "%s/bin/il-test", argv[1]);
	snprintf(active, sizeof(active), "%s/active", argv[1]);
	snprintf(link_to, sizeof(link_to), "%s/%s.so", active, argv[2]);
	/*
	 * A link left by an earlier run (a restarted pod keeps its emptyDir) must
	 * not outlive a failing check: remove it first, and give up if we cannot.
	 */
	if (unlink(link_to) != 0 && errno != ENOENT) {
		verdict("skipped/check-failed stale link");
		return 0;
	}
	if (access(lib, R_OK) != 0) {
		snprintf(msg, sizeof(msg), "skipped/no-library %s", argv[2]);
		verdict(msg);
		return 0;
	}

	pid = fork();
	if (pid < 0) {
		verdict("skipped/check-failed fork");
		return 0;
	}
	if (pid == 0) {
		char *args[] = {test, lib, NULL};

		/*
		 * Run with this container's environment -- the application's image ENV
		 * plus the variables daos-operator copies from the application container
		 * -- so LD_LIBRARY_PATH and friends pick libraries the way they will in
		 * the application, and only LD_PRELOAD replaced.
		 */
		unsetenv("LD_PRELOAD");
		snprintf(preload, sizeof(preload), "%s", lib);
		setenv("LD_PRELOAD", preload, 1);
		/* il-test exits before any DAOS I/O; keep the library quiet. */
		setenv("D_IL_REPORT", "0", 1);
		execve(test, args, environ);
		_exit(errno == ENOENT ? 126 : 127);
	}
	for (waited = 0; waited < CHECK_TIMEOUT * 10; waited++) {
		pid_t r = waitpid(pid, &status, WNOHANG);

		if (r == pid)
			break;
		usleep(100000);
	}
	if (waited == CHECK_TIMEOUT * 10) {
		kill(pid, SIGKILL);
		waitpid(pid, &status, 0);
		verdict("skipped/image-incompatible timeout");
		return 0;
	}
	if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
		snprintf(msg, sizeof(msg), "skipped/image-incompatible status %d", status);
		verdict(msg);
		return 0;
	}
	if (mkdir(active, 0777) != 0 && errno != EEXIST) {
		verdict("skipped/check-failed mkdir");
		return 0;
	}
	/*
	 * A symlink: a hard link to the root-owned library is refused to a non-root
	 * user (fs.protected_hardlinks). The bundle's RUNPATH is absolute
	 * (/opt/daos-il/lib), so $ORIGIN of the link does not matter.
	 */
	if (symlink(lib, link_to) != 0) {
		verdict("skipped/check-failed link");
		return 0;
	}
	snprintf(msg, sizeof(msg), "injected/%s", argv[2]);
	verdict(msg);
	return 0;
}
