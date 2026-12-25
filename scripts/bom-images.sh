#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
#
# The "images" section of a published DAOS BOM (bom/<name>.json): the four role
# images of one train build, each with the digest its push returned, so that a tag pushed
# again later shows.
#
# usage: bom-images.sh <image namespace> <tag> <daos-images commit> <digest dir>
# <digest dir>/<role>.digest holds what "podman push --digestfile" wrote for that role.
set -eu

[ $# -eq 4 ] || { echo "usage: $0 <image namespace> <tag> <daos-images commit> <digest dir>" >&2; exit 2; }
nsp=$1; tag=$2; sha=$3; dir=$4

hex() { # <value> <length>: lower-case hex of exactly that length
  case "$1" in *[!0-9a-f]*|"") return 1 ;; esac
  [ "${#1}" -eq "$2" ]
}
hex "$sha" 40 || { echo "not a commit ID: $sha" >&2; exit 1; }
# the values go into JSON as they are: nothing that would need escaping
case "$nsp$tag" in *[!A-Za-z0-9._/:-]*) echo "unexpected character in $nsp or $tag" >&2; exit 1 ;; esac

printf '{"sourceSha":"%s","tag":"%s"' "$sha" "$tag"
for r in server agent admin client; do
  d=$(cat "$dir/$r.digest") || { echo "no digest for daos-$r" >&2; exit 1; }
  case "$d" in sha256:*) ;; *) echo "daos-$r: not a sha256 digest: $d" >&2; exit 1 ;; esac
  hex "${d#sha256:}" 64 || { echo "daos-$r: not a sha256 digest: $d" >&2; exit 1; }
  printf ',"%s":{"image":"%s/daos-%s","digest":"%s"}' "$r" "$nsp" "$r" "$d"
done
printf '}\n'
