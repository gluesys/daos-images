# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
#
# daos-client: libdaos/libdfs/dfuse + daos CLI. Base for CSI node plugin,
# lmcache-daos and the NIXL plugin runtime. Talks to daos-agent via
# /var/run/daos_agent (mount from the agent container or host).
ARG IMAGE_NSP=daos
ARG IMAGE_TAG=dev
FROM ${IMAGE_NSP}/daos-base:${IMAGE_TAG}
ARG DAOS_VERSION=2.8.0
# DAOS_REPO_STAMP: identifies the repository snapshot (the fork lane's SOURCE_SHA), so a new
# snapshot behind the same URL and version is installed instead of a cached layer.
ARG DAOS_REPO_STAMP=
RUN echo "DAOS repository snapshot: ${DAOS_REPO_STAMP:-unspecified}" \
 && dnf -y --allowerasing install daos-client-${DAOS_VERSION}* daos-devel-${DAOS_VERSION}* mercury-libfabric fuse3 python3 libuuid-devel \
 && rpm -q --qf '%{VERSION}\n' libfabric | grep -qx '1\.22\.0' \
 && dnf clean all && mkdir -p /var/run/daos_agent
# Interception bundle (/opt/daos-il): libioil/libpil4dfs and everything they load, with
# RUNPATH /opt/daos-il/lib, for daos-operator to inject into application pods whose
# image is not ours (daos-operator doc/plans/2026-11-19-client-interception.md).
# libpil4dfs.so is rebuilt from the RPM's source tag with il/pil4dfs/*.patch (shell
# redirections, daos-stack/daos#19582; files created by forked children sharing one
# object) and replaces the RPM's copy, so the bundle and this image load the same library.
# Client RPMs from the exastor/daos fork already carry the patches: their library is kept
# (build-pil4dfs.sh checks it).
# Build tools stay in this layer's dnf transaction and are removed with it.
# DAOS_SRC_URL: a copy of the source tarball where github.com is not reachable.
ARG DAOS_SRC_URL=
COPY il/ /tmp/il/
# --nobest: CRB can carry a glibc-static whose glibc-devel needs a glibc that BaseOS on the mirror
# has not got yet (2026-12-22: 2.34-290.el9_9.3). dnf then picks the newest glibc, glibc-devel and
# glibc-static that go together, upgrading glibc in the same transaction if it must.
RUN dnf -y --enablerepo=crb --nobest install gcc glibc-static patchelf patch binutils boost-devel capstone-devel libaio-devel \
 && DAOS_SRC_URL="$DAOS_SRC_URL" /tmp/il/pil4dfs/build-pil4dfs.sh /tmp/il/libpil4dfs.so \
 && install -m 0755 /tmp/il/libpil4dfs.so /usr/lib64/libpil4dfs.so \
 && mkdir -p /opt/daos-il/bin \
 && gcc -O2 -static -o /opt/daos-il/bin/il-check /tmp/il/il-check.c \
 && gcc -O2 -o /opt/daos-il/bin/il-test /tmp/il/il-test.c \
 && /tmp/il/il-bundle.sh /opt/daos-il \
 && (cd /tmp/il/pil4dfs && ls *.patch) > /opt/daos-il/PATCHES \
 && dnf -y remove gcc glibc-static patchelf patch binutils boost-devel capstone-devel libaio-devel \
 && dnf clean all && rm -rf /tmp/il
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["sleep", "infinity"]
