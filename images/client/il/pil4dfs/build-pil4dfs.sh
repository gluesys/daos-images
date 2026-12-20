#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
#
# build-pil4dfs.sh <out.so>: rebuild libpil4dfs.so from the DAOS source of the
# installed client RPMs with the patches next to this script, against the
# installed daos-devel. Only the four pil4dfs sources are compiled; everything
# else (libdaos, libdfs, libgurt...) stays the RPM's. The result exports the
# RPM's libpil4dfs.so symbols plus ADDED_SYMBOLS and needs the same libraries.
#
# The source tarball is the upstream release tag the RPM was built from
# (daos-client 2.8.0-6 = v2.8.0 = v2.8.0-rc5, commit 5a25364936), pinned by
# sha256. DAOS_SRC_URL may point at a mirror of the same file.
#
# Client RPMs from the exastor/daos fork (release ".exastor.") already carry these changes in
# their own libpil4dfs.so: that library is used as it is, nothing is rebuilt, and the build
# fails if it lacks the calls the patches add (an older fork build).
set -euo pipefail
OUT=${1:?usage: build-pil4dfs.sh <out.so>}
HERE=$(cd "$(dirname "$0")" && pwd)
# the calls the patches add to the RPM's exported symbols (0003, 0005)
ADDED_SYMBOLS="fchownat linkat mknodat syscall"

release=$(rpm -q --qf '%{RELEASE}\n' daos-client)
case "$release" in
*.exastor.*)
	exported=$(nm -D --defined-only /usr/lib64/libpil4dfs.so | awk '{print $3}')
	for s in $ADDED_SYMBOLS; do
		grep -qx "$s" <<<"$exported" || {
			echo "build-pil4dfs: daos-client-$release libpil4dfs.so does not export $s" >&2
			exit 1
		}
	done
	echo "build-pil4dfs: daos-client-$release carries the patches, using its libpil4dfs.so"
	cp /usr/lib64/libpil4dfs.so "$OUT"
	ls -l "$OUT"
	exit 0
	;;
esac
DAOS_SRC_TAG=${DAOS_SRC_TAG:-v2.8.0}
DAOS_SRC_URL=${DAOS_SRC_URL:-https://github.com/daos-stack/daos/archive/refs/tags/$DAOS_SRC_TAG.tar.gz}
DAOS_SRC_SHA256=${DAOS_SRC_SHA256:-92c4faf4d07bd450ac77bcc4aa26908223a3c7f1ebb65f1ccabbb1e172b928ca}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 3 -o "$work/src.tar.gz" "$DAOS_SRC_URL"
echo "$DAOS_SRC_SHA256  $work/src.tar.gz" | sha256sum -c -
tar -xzf "$work/src.tar.gz" -C "$work" --strip-components=1 \
	--wildcards '*/src/include' '*/src/client/dfuse' '*/src/client/dfs' '*/src/gurt'
cd "$work"
for p in "$HERE"/*.patch; do
	echo "applying $(basename "$p")"
	patch -p1 --no-backup-if-mismatch < "$p"
done

src=src/client/dfuse/pil4dfs
cflags=(-O2 -g -fPIC -D_GNU_SOURCE -Wall -Wno-unused
	-Isrc/include -Isrc/client/dfs -Isrc/client/dfuse -I$src -Isrc/gurt)
for f in int_dfs dfs_dcache aio hook; do
	gcc "${cflags[@]}" -c "$src/$f.c" -o "$work/$f.o"
done
gcc -shared -o "$OUT" "$work"/int_dfs.o "$work"/dfs_dcache.o "$work"/aio.o "$work"/hook.o \
	-lpthread -ldaos -ldfs -lduns -lgurt -ldl -lcapstone -ldaos_common

# Same exported symbols as the RPM's library plus the calls the patches add
# (0003, 0005): a source/RPM mismatch shows up here.
want=$({ nm -D --defined-only /usr/lib64/libpil4dfs.so | awk '{print $3}'; printf '%s\n' $ADDED_SYMBOLS; } | sort | sha256sum)
got=$(nm -D --defined-only "$OUT" | awk '{print $3}' | sort | sha256sum)
[ "$want" = "$got" ] || {
	echo "build-pil4dfs: exported symbols differ from the RPM's plus $ADDED_SYMBOLS" >&2
	diff <({ nm -D --defined-only /usr/lib64/libpil4dfs.so | awk '{print $3}'; printf '%s\n' $ADDED_SYMBOLS; } | sort) \
		<(nm -D --defined-only "$OUT" | awk '{print $3}' | sort) >&2 || true
	exit 1
}
ls -l "$OUT"
