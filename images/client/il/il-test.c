// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Gluesys Co., Ltd.
//
// il-test: a dynamically linked no-op. il-check runs it in the application's
// image with the interception library preloaded; exit 0 means the image's
// dynamic loader and glibc can load the bundle.
int main(void)
{
	return 0;
}
