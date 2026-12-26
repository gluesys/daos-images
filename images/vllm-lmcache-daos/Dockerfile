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
ARG LMCACHE_DAOS_REF=unknown
# python3.12: vLLM wheels are cp38-abi3 but LMCache's are cp312
RUN dnf -y install python3.12 python3.12-pip python3.12-devel gcc-c++ git && dnf clean all \
 && python3.12 -m pip install --no-cache-dir --upgrade pip
# the two wheels together are ~7 GB (torch/cuda libs ride along); a single layer
RUN python3.12 -m pip install --no-cache-dir "vllm==${VLLM_VERSION}" "lmcache==${LMCACHE_VERSION}"
# flashinfer 의 JIT 경로가 `which nvcc` 로 CUDA 를 찾는다. which 가 없으면
# FileNotFoundError 로 엔진 기동이 통째로 실패한다(cxl2 실측).
RUN dnf -y install which && dnf clean all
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
      io.gluesys.vllm="${VLLM_VERSION}" io.gluesys.lmcache="${LMCACHE_VERSION}" io.gluesys.lmcache-daos="${LMCACHE_DAOS_REF}"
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
