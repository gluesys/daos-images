# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Gluesys Co., Ltd.
#
# vllm-lmcache-daos: vLLM + LMCache + the lmcache-daos connector on top of the
# stock DAOS 2.8 client. This is the serving image for the Kubernetes reference
# deployment (daos-operator #25): LMCache's remote backend is a DAOS container
# reached through libdaos/libdfs (ctypes), so the pod needs the daos_agent
# sidecar and nothing else -- no dfuse, no PV, no GDS.
#
# Built on daos-client (EL9) rather than on lmcache/vllm-openai (Ubuntu) so the
# DAOS client comes from the same RPMs every other image here uses; vLLM and
# LMCache are plain manylinux wheels and do not care about the distribution.
# The build context must hold the connector source at src/ --
# scripts/fetch-lmcache-daos.sh puts it there.
ARG IMAGE_NSP=daos
ARG IMAGE_TAG=dev
FROM ${IMAGE_NSP}/daos-client:${IMAGE_TAG}
ARG VLLM_VERSION=0.32.0
ARG LMCACHE_VERSION=0.5.6
ARG NIXL_VERSION=1.5.0
ARG LMCACHE_DAOS_REF=unknown
# python3.12: vLLM wheels are cp38-abi3 but LMCache's are cp312
RUN dnf -y install python3.12 python3.12-pip python3.12-devel gcc-c++ git && dnf clean all \
 && python3.12 -m pip install --no-cache-dir --upgrade pip
# the two wheels together are ~7 GB (torch/cuda libs ride along); a single layer
RUN python3.12 -m pip install --no-cache-dir "vllm==${VLLM_VERSION}" "lmcache==${LMCACHE_VERSION}"
# flashinfer 의 JIT 경로가 `which nvcc` 로 CUDA 를 찾는다. which 가 없으면
# FileNotFoundError 로 엔진 기동이 통째로 실패한다(cxl2 실측).
RUN dnf -y install which && dnf clean all
# PD 분리에서 prefill -> decode 로 KV 를 바로 보내는 NixlConnector 용. 판은 vLLM 이 정한 것을 따른다
# (vLLM requirements/kv_connectors.txt). nixl 메타패키지는 cu12·cu13 휠을 둘 다 끌어오므로 torch 와
# 같은 cu13 만 넣는다.
# 휠에 든 libibverbs·libmlx5·libnl 은 이 이미지의 것(libfabric 이 쓴다)과 한 프로세스에 두 벌 올라와
# 종료할 때 libnl-route 에서 segfault 가 난다. 시스템 것으로 묶어 한 벌만 쓴다. 넷을 함께 묶어야 한다:
# libmlx5 를 빼면 IBVERBS_PRIVATE 판이 어긋나 UCX 의 mlx5 모듈이 조용히 빠지고 RDMA 가 느린 길로
# 간다. 그래서 UCX 의 IB 모듈이 모두 올라오는지와 종료 코드를 빌드에서 확인한다.
COPY nixl-check.py /opt/nixl-check.py
RUN python3.12 -m pip install --no-cache-dir --no-deps "nixl==${NIXL_VERSION}" "nixl-cu13==${NIXL_VERSION}" \
 && cd "$(python3.12 -c 'import nixl_cu13, os; print(os.path.dirname(os.path.dirname(nixl_cu13.__file__)))')/nixl_cu13.libs" \
 && for l in libibverbs.so.1 libmlx5.so.1 libnl-3.so.200 libnl-route-3.so.200; do \
      set -- "${l%%.so*}"-*.so*; \
      [ $# = 1 ] && [ -f "$1" ] && [ -e "/usr/lib64/$l" ] || { echo "nixl wheel layout changed: $l -> $*"; exit 1; }; \
      ln -sf "/usr/lib64/$l" "$1" || exit 1; \
    done \
 && python3.12 /opt/nixl-check.py
# LMCache 수정 패치(patches/lmcache-<버전>-*.patch). 0.5.5 는 vLLM 0.30 의 fused K/V
# 배치에서 청크 토큰 절반만 저장·복원해 hit 응답이 틀린다(fused-kv.patch). 0.5.6 도
# 같다(vLLM 0.32, 같은 패치).
# 다른 LMCACHE_VERSION 은 해당 버전 패치가 없으면 그대로 둔다.
COPY patches /opt/lmcache-patches
RUN dnf -y install patch && dnf clean all \
 && lc=$(python3.12 -c 'import lmcache, os; print(os.path.dirname(os.path.dirname(lmcache.__file__)))') \
 && for p in /opt/lmcache-patches/lmcache-${LMCACHE_VERSION}-*.patch; do \
      [ -e "$p" ] || continue; echo "applying $p"; patch -d "$lc" -p1 --forward < "$p" || exit 1; \
    done
COPY src /opt/lmcache-daos
RUN python3.12 -m pip install --no-cache-dir /opt/lmcache-daos \
 && python3.12 -c "import vllm, lmcache, lmcache_daos; print('vllm', vllm.__version__, 'lmcache', lmcache.__version__, 'lmcache_daos', getattr(lmcache_daos, '__version__', '?'))" \
 && python3.12 -c "import lmcache.integration.vllm.lmcache_connector_v1" \
 && python3.12 -c "import lmcache_daos.connector"
LABEL org.opencontainers.image.title="vllm-lmcache-daos" \
      org.opencontainers.image.description="vLLM + LMCache with the DAOS remote connector, stock DAOS 2.8 client" \
      org.opencontainers.image.licenses="Apache-2.0" \
      io.gluesys.vllm="${VLLM_VERSION}" io.gluesys.lmcache="${LMCACHE_VERSION}" io.gluesys.nixl="${NIXL_VERSION}" io.gluesys.lmcache-daos="${LMCACHE_DAOS_REF}"
# lmcache-daos: hashes must be stable across processes (README, "PYTHONHASHSEED=0")
ENV PYTHONHASHSEED=0 \
    DAOS_AGENT_DRPC_DIR=/var/run/daos_agent \
    HF_HOME=/data/hf_cache
# LMCache(stats.lmcache.ai)와 vLLM(stats.vllm.ai)은 기본으로 사용 통계를 밖으로 보낸다.
# 이 이미지는 꺼 둔다. 다시 켜려면 파드 env 에서 세 값을 함께 바꾼다
# (LMCACHE_TRACK_USAGE=true, DO_NOT_TRACK=0, VLLM_NO_USAGE_STATS=0).
ENV LMCACHE_TRACK_USAGE=false \
    DO_NOT_TRACK=1 \
    VLLM_NO_USAGE_STATS=1
# 판을 올려 스위치 이름이 바뀌면 조용히 다시 켜지므로 빌드에서 확인한다.
RUN python3.12 -c "from vllm.usage.usage_lib import is_usage_stats_enabled as v; from lmcache.usage_telemetry.identity import is_usage_tracking_enabled as l; assert not v() and not l(), (v(), l()); print('usage stats: off')"
ENTRYPOINT ["/usr/local/bin/python3.12", "-m", "vllm.entrypoints.openai.api_server"]
