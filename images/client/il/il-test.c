// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Gluesys Co., Ltd.
//
// il-test <library>: a dynamically linked program that il-check runs in the
// application's image with <library> preloaded. Exit 0 only if the image's
// dynamic loader and glibc loaded it: a library the loader cannot open is
// "ignored" with a warning and the program still starts, so starting alone
// proves nothing.
#include <dlfcn.h>
#include <stddef.h>

int main(int argc, char **argv)
{
	if (argc != 2)
		return 2;
	return dlopen(argv[1], RTLD_LAZY | RTLD_NOLOAD) != NULL ? 0 : 1;
}
