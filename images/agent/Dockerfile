# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
#
# daos-agent: per-node agent that clients talk to over a UNIX socket.
ARG IMAGE_NSP=daos
ARG IMAGE_TAG=dev
FROM ${IMAGE_NSP}/daos-base:${IMAGE_TAG}
ARG DAOS_VERSION=2.8.0
RUN dnf -y --allowerasing install daos-client-${DAOS_VERSION}* mercury-libfabric \
 && rpm -q --qf '%{VERSION}\n' libfabric | grep -qx '1\.22\.0' \
 && dnf clean all && mkdir -p /var/run/daos_agent /etc/daos/certs /var/log/daos
# daos_agent names a client's UID and groups through libc NSS (getpwuid_r, getgrouplist) to
# build its credential, and a container knows only its own /etc/passwd. sssd-client is the NSS
# module alone (no daemon): with the host's /var/lib/sss/pipes mounted, the agent asks the host's
# sssd and knows the accounts the host knows (LDAP, AD). Local files first; with no socket there
# the module answers "unavailable" at once and lookups behave as before.
RUN dnf -y install sssd-client && dnf clean all \
 && sed -i -E 's/^(passwd|group):.*/\1:     files sss/' /etc/nsswitch.conf \
 && grep -qx 'passwd:     files sss' /etc/nsswitch.conf && grep -qx 'group:     files sss' /etc/nsswitch.conf \
 && test -e /usr/lib64/libnss_sss.so.2 && getent passwd root >/dev/null && mkdir -p /var/lib/sss/pipes
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh
VOLUME ["/var/run/daos_agent", "/etc/daos"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
