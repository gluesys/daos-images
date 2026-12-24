#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
#
# Put the lmcache-daos source into images/vllm-lmcache-daos/src for the image
# build (git is public on GitHub; a local checkout works too).
#   scripts/fetch-lmcache-daos.sh [ref]                      # clone gluesys/lmcache-daos at <ref>
#                                                            # (branch, tag or full commit ID)
#   LMD_SRC=~/src/Flexa/lmcache-daos scripts/fetch-lmcache-daos.sh   # local tree (HEAD)
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dest="$here/images/vllm-lmcache-daos/src"
# the commit the source came from, for the image label and tag (the .git goes away)
stamp="$here/images/vllm-lmcache-daos/src.commit"
ref="${1:-${LMD_REF:-main}}"
repo="${LMD_REPO:-https://github.com/gluesys/lmcache-daos.git}"
rm -rf "$dest" "$stamp"; mkdir -p "$dest"
if [ -n "${LMD_SRC:-}" ]; then
  test -d "$LMD_SRC/.git" || { echo "LMD_SRC=$LMD_SRC is not a git checkout" >&2; exit 1; }
  git -C "$LMD_SRC" archive --format=tar "${LMD_SRC_REF:-HEAD}" | tar -x -C "$dest"
  git -C "$LMD_SRC" rev-parse "${LMD_SRC_REF:-HEAD}^{commit}" > "$stamp"
  echo "lmcache-daos source from $LMD_SRC @ $(git -C "$LMD_SRC" rev-parse --short "${LMD_SRC_REF:-HEAD}")"
else
  git clone -q --depth 1 --branch "$ref" "$repo" "$dest" 2>/dev/null || {
    # --branch also takes tags but not commit IDs; fetch the commit itself
    rm -rf "$dest"; mkdir -p "$dest"
    git -C "$dest" init -q
    git -C "$dest" remote add origin "$repo"
    git -C "$dest" fetch -q --depth 1 origin "$ref"
    git -C "$dest" checkout -q FETCH_HEAD
  }
  git -C "$dest" rev-parse HEAD > "$stamp"
  echo "lmcache-daos source from $repo @ $(git -C "$dest" rev-parse --short HEAD) ($ref)"
  rm -rf "$dest/.git"
fi
test -f "$dest/pyproject.toml" || { echo "no pyproject.toml under $dest" >&2; exit 1; }
