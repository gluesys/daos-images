#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
#
# il-bundle.sh <dest>: copy libioil/libpil4dfs, mercury's NA plugin, the rdma-core
# providers and every non-glibc library they load into <dest>/lib, and point
# their RUNPATH at the bundle. The bundle is mounted at /opt/daos-il in
# application containers whose image is not ours, so it must not rely on
# /usr/lib64 there, and LD_LIBRARY_PATH would leak into the application
# (libfabric for NCCL/UCX). glibc itself is never copied: the application's
# loader and libc must match it (il-check verifies that per image).
set -euo pipefail
DEST=${1:?usage: il-bundle.sh <dest>}
MOUNT=/opt/daos-il   # where daos-operator mounts the bundle; RUNPATH names it
mkdir -p "$DEST/lib/mercury" "$DEST/lib/libibverbs" "$DEST/bin" "$DEST/active"
# active/ is written by il-check as the application's user, whoever that is. 0777 and
# *not* sticky: in a sticky world-writable directory the kernel (fs.protected_symlinks)
# refuses to follow a symlink owned by another user, e.g. root following uid 1000's.
chmod 0777 "$DEST/active"
cp -L /usr/lib64/libioil.so /usr/lib64/libpil4dfs.so "$DEST/lib/"
cp -L /usr/lib64/mercury/libna_plugin_ofi.so "$DEST/lib/mercury/"
cp -L /usr/lib64/libibverbs/*-rdmav*.so "$DEST/lib/libibverbs/"
# Dependencies, to a fixed point (ldd already resolves transitively).
glibc='/(libc|libm|libpthread|libdl|librt|libresolv|libutil|ld-linux[^/]*)\.so'
for f in "$DEST"/lib/*.so "$DEST"/lib/mercury/*.so "$DEST"/lib/libibverbs/*.so; do
	ldd "$f" | awk '/=> \//{print $3}'
done | sort -u | grep -v -E "$glibc" | while read -r dep; do
	[ -e "$DEST/lib/$(basename "$dep")" ] || cp -L "$dep" "$DEST/lib/"
done
for f in "$DEST"/lib/*.so*; do patchelf --set-rpath "$MOUNT/lib" "$f"; done
for f in "$DEST"/lib/mercury/*.so "$DEST"/lib/libibverbs/*.so; do patchelf --set-rpath "$MOUNT/lib" "$f"; done
# Every dependency must resolve (built at /opt/daos-il, so RUNPATH is live here).
missing=$(for f in "$DEST"/lib/*.so* "$DEST"/lib/mercury/*.so "$DEST"/lib/libibverbs/*.so; do
	LD_LIBRARY_PATH= ldd "$f" | grep 'not found' || true; done)
[ -z "$missing" ] || { echo "il-bundle: unresolved: $missing" >&2; exit 1; }
du -sh "$DEST"
