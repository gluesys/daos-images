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
RUN dnf -y --allowerasing install daos-client-${DAOS_VERSION}* daos-devel-${DAOS_VERSION}* mercury-libfabric fuse3 python3 libuuid-devel \
 && rpm -q --qf '%{VERSION}\n' libfabric | grep -qx '1\.22\.0' \
 && dnf clean all && mkdir -p /var/run/daos_agent
# Interception bundle (/opt/daos-il): libioil/libpil4dfs and everything they load, with
# RUNPATH /opt/daos-il/lib, for daos-operator to inject into application pods whose
# image is not ours (daos-operator doc/plans/2026-11-19-client-interception.md).
# Build tools stay in this layer's dnf transaction and are removed with it.
COPY il/ /tmp/il/
RUN dnf -y --enablerepo=crb install gcc glibc-static patchelf \
 && mkdir -p /opt/daos-il/bin \
 && gcc -O2 -static -o /opt/daos-il/bin/il-check /tmp/il/il-check.c \
 && gcc -O2 -o /opt/daos-il/bin/il-test /tmp/il/il-test.c \
 && /tmp/il/il-bundle.sh /opt/daos-il \
 && dnf -y remove gcc glibc-static patchelf && dnf clean all && rm -rf /tmp/il
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["sleep", "infinity"]
