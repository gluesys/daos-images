<!-- SPDX-License-Identifier: Apache-2.0 -->
<!-- Copyright 2026 Gluesys Co., Ltd. -->

# daos-images

DAOS 2.8 컨테이너 이미지 4종(`daos-server`, `daos-agent`, `daos-client`, `daos-admin`)과
S3 게이트웨이 이미지(`versitygw-daos`), 에어갭 번들 스크립트.
`exastor/daos-operator` 와 `exastor/daos-csi` 가 소비한다.

이 저장소가 지키는 규칙(모든 exastor K8s 저장소 공통):
1. **CRD 가 유일한 관리 API** — 이미지는 설정을 env/ConfigMap 에서만 받는다.
2. **두 번째 SSoT 를 만들지 않는다** — 상태는 DAOS MS DB 와 메트릭에서 읽는다.
3. **파괴적 작업 자동화 금지** — `storage format`/wipe 는 엔트리포인트가 절대 실행하지 않는다.
4. **upstream-first** — 패치는 먼저 daos-stack 으로.

## 빌드
```bash
make all                 # base + 4 roles, 태그 = 2.8.0-YYYYMMDD
make admin IMAGE_TAG=dev # 하나만
# 다른 DAOS RPM 저장소: DAOS_REPO_URL 은 .repo 파일 URL 이거나 서명 없는 RPM 저장소의 base URL
make all DAOS_VERSION=2.8.1 DAOS_REPO_URL=<base URL> IMAGE_TAG=2.8.1-exastor-dev
make save                # 에어갭 tar + sha256 + load 스크립트
```

### daos-client 의 인터셉션 묶음 (`/opt/daos-il`)
`daos-client` 에는 daos-operator 가 앱 파드에 주입하는 묶음이 들어 있다(daos-operator `doc/plans/2026-11-19-client-interception.md`).
- `lib/`: `libioil.so`·`libpil4dfs.so` 와 이들이 쓰는 비 glibc 라이브러리, `lib/mercury/libna_plugin_ofi.so`, `lib/libibverbs/*-rdmav*.so`. RUNPATH 는 `/opt/daos-il/lib` 고정이라 앱 컨테이너의 같은 경로에 마운트해야 한다. glibc 는 넣지 않는다(앱 이미지의 것을 쓴다, glibc 2.34 이상 필요).
- `bin/il-check`(정적): 앱 이미지 안에서, 그 컨테이너의 환경(`LD_LIBRARY_PATH` 등) 그대로 `bin/il-test` 를 라이브러리를 preload 해 실행한다. il-test 는 라이브러리가 실제로 올라왔는지(`dlopen RTLD_NOLOAD`) 확인한다. 되면 `active/<lib>.so` 링크를 만들고, 안 되면 이전 링크도 지운다. 낮은 glibc·musl 이미지는 링크가 없어 앱이 dfuse 로 그대로 돈다. 한계: 앱 바이너리가 다른 동적 로더(`PT_INTERP`)를 쓰면 il-test 결과와 다를 수 있다.
- exastor/daos 포크 RPM(release 에 `.exastor.`)은 아래 패치를 이미 담고 있어 RPM 의 `libpil4dfs.so` 를 그대로 쓴다(`fchownat`·`linkat`·`mknodat`·`syscall` 을 내보내지 않는 옛 포크 빌드면 빌드 실패). 그 밖의 경우:
  `libpil4dfs.so` 는 RPM 것이 아니라 같은 소스 태그(v2.8.0, sha256 고정)를 `il/pil4dfs/*.patch` 로 고쳐 다시 빌드한 것이다(`/usr/lib64` 것도 교체, 적용 목록은 `/opt/daos-il/PATCHES`). 내보내는 심볼이 RPM 것에 `0003`·`0005` 가 더하는 `fchownat`·`linkat`·`mknodat`·`syscall` 을 합친 것과 다르면 빌드가 실패한다. 빌드 때 github.com 에서 소스를 받으므로 막힌 망에서는 `make client DAOS_SRC_URL=<같은 tarball 사본 URL>` 로 가리킨다(sha256 은 그대로 검사).
  - `0001`: dash 리다이렉션 I/O error, 외부 명령 리다이렉션 멈춤(상류 daos-stack/daos#19582).
  - `0002`: fork 된 자식(subshell, 외부 명령, Python multiprocessing)이 만든 파일이 부모나 다른 자식의 파일과 같은 객체가 되던 것(아직 상류 미제출).
  - `0003`: pil4dfs 로 연 디렉터리 fd 를 쓰는 `fchownat`·`linkat`·`mknodat` 가 커널로 가서 EBADF 를 내던 것. 경로를 dfuse 마운트의 절대 경로로 바꿔 dfuse 로 넘긴다(GNU tar 풀기의 소유자 설정, exastor/daos #14 결함 B, 아직 상류 미제출).
  - `0004`: `fchmodat(..., AT_SYMLINK_NOFOLLOW)` 가 심볼릭 링크를 따라가 대상을 바꾸거나 대상이 없으면 ENOENT 를 내던 것. Linux 처럼 EOPNOTSUPP 를 낸다(compat 모드 tar 의 심볼릭 링크 오류, #14 결함 C, 아직 상류 미제출).
  - `0005`: RHEL 9.8 GNU tar(CVE-2025-45582 수정판)가 `syscall(SYS_openat2)` 로 파일을 열어 기본 모드는 EBADF 로 아무것도 풀지 못하고, compat 모드는 상위 디렉터리 항목이 없는 아카이브에서 ENOENT 를 내던 것. DFS 대상의 openat2 는 ENOSYS 로 돌려 호출자가 `openat()` 으로 다시 풀게 한다(#14 결함 A·D, 아직 상류 미제출).
  - RPM 이 이 수정을 담으면 패치를 지우고 RPM 것을 쓴다.
- 앱 컨테이너 환경: `LD_PRELOAD=/opt/daos-il/active/libioil.so`, `NA_PLUGIN_PATH=/opt/daos-il/lib/mercury`, `IBV_DRIVERS=/opt/daos-il/lib/libibverbs/libmlx5`(rdma-core 가 `-rdmav*.so` 를 붙인다).

### versitygw-daos (S3 게이트웨이)
네이티브 DAOS 백엔드를 가진 Versity S3 게이트웨이다(버킷 1개 = 풀 안의 DFS 컨테이너 1개, libdfs 직결).
소스는 **다른 저장소**(`exastor/versitygw`, 기본 ref `feature/daos-backend`)라 4종과 빌드 주기가 다르고,
`daos-client` 를 다시 만들지 않는다.
```bash
make versitygw IMAGE_NSP=$REGISTRY IMAGE_TAG=2.8.0-20260914   # 발행된 client 위에 빌드
make versitygw VGW_SRC=~/src/Flexa/versitygw                  # 로컬 체크아웃으로
make push-versitygw IMAGE_TAG=2.8.0-20260923
```
`scripts/fetch-versitygw.sh` 가 소스를 빌드 컨텍스트(`images/versitygw/src`, git 미추적)로 가져오므로
자격증명이 이미지에 들어가지 않는다. 빌드는 Go 툴체인을 sha256 고정해 내려받고
`CGO_ENABLED=1 go build -tags daos` 로 `-ldfs -ldaos -lgurt -luuid` 를 링크한다.
쿠버네티스에서는 `daos-operator` 의 `S3Service` CRD 가 이 이미지를 띄운다(ADR-004).

### vllm-lmcache-daos (vLLM + LMCache + DAOS 커넥터)
daos-operator #25 참조 배포용 서빙 이미지. `daos-client` 위에 python3.12 와 **vLLM·LMCache wheel**, 그리고
`lmcache-daos` 커넥터(순수 파이썬, ctypes 로 libdaos/libdfs)를 얹는다. 파드는 daos_agent 소켓만 있으면 되고
dfuse·PV·GDS 는 필요 없다. Ubuntu 기반 `lmcache/vllm-openai` 대신 EL9 를 쓰는 이유는 DAOS 클라이언트를
다른 이미지와 같은 RPM 에서 가져오기 위해서다(wheel 은 배포판을 가리지 않는다).
```bash
make vllm-lmcache IMAGE_NSP=$REGISTRY IMAGE_TAG=2.8.0-20261006-g41c3647d VLLM_VERSION=0.30.0 LMCACHE_VERSION=0.5.5 LMD_REF=v0.3.0
make vllm-lmcache IMAGE_NSP=$REGISTRY IMAGE_TAG=2.8.0-20261006-g41c3647d \
  LMD_SRC=~/src/Flexa/lmcache-daos LMD_SRC_REF=origin/main      # 로컬 체크아웃의 특정 ref 로
docker tag $REGISTRY/vllm-lmcache-daos:2.8.0-20261006-g41c3647d $REGISTRY/vllm-lmcache-daos:0.30.0-0.5.5-$(date +%Y%m%d)
make push-vllm-lmcache IMAGE_NSP=$REGISTRY IMAGE_TAG=0.30.0-0.5.5-$(date +%Y%m%d)
```
`IMAGE_TAG` 는 베이스(`daos-client`) 태그이자 결과 이미지의 첫 태그다. 배포용 태그
`0.30.0-0.5.5-YYYYMMDD` 는 위처럼 다시 붙인다. **베이스는 libfabric 을 DAOS 저장소 1.22.0 으로 고정한
client(41c3647 이후, `2.8.0-20261006-g41c3647d`)를 쓴다.** 그 전 베이스(`2.8.0-20260914`)는 Rocky AppStream
의 libfabric 2.3.1 이 들어 있어, 다른 스레드가 I/O 중일 때 이벤트 큐를 만들면 verbs 공급자에서 segfault 가
난다(lmcache-daos rank 가드·nixl-daos 처럼 이벤트 큐를 여럿 쓰는 경로가 해당).

**CI 빌드(포크 이미지 세트).** `images-exastor` 잡이 같은 잡에서 만든 포크 `daos-client` 위에 이 이미지도
만든다. 핀은 `.gitlab-ci.yml` 의 `LMD_REF`(lmcache-daos 커밋)·`VLLM_VERSION`·`LMCACHE_VERSION` 이고, 태그는
`<포크 태그>-vllm<vLLM>-lmc<LMCache>-lmd<커밋 8자>`(예: `2.8.2-exastor-YYYYMMDD-g<sha>-vllm0.32.0-lmc0.5.6-lmd5dce1356`)
이며 main 에서만 프로젝트 레지스트리에 올린다. 러너에 GPU 가 없어 잡은 판 고정·LMCache 패치 적용·libdaos/libdfs
로드까지만 확인한다. needle·비정렬 길이 같은 서빙 회귀는 GPU 노드에서 따로 돌린다. `LMD_REF` 에는 브랜치·태그·
커밋 ID 를 모두 쓸 수 있다(`scripts/fetch-lmcache-daos.sh`). 아래 표는 손으로 붙인 옛 태그다.

**NIXL**(`NIXL_VERSION`, 기본 1.5.0 = vLLM 0.32 가 지정한 판)이 들어 있어 PD 분리에서 `NixlConnector` 를 쓸 수
있다. `MultiConnector` 에 `NixlConnector` 와 `DaosMPConnector` 를 함께 넣으면 이번 요청의 KV 는 prefill 에서
decode 로 바로 가고, 재사용할 KV 는 DAOS 에 남는다. 휠에 든 RDMA 라이브러리 넷(libibverbs·libmlx5·libnl 둘)은
이미지의 것으로 묶었고, 빌드가 `nixl-check.py` 로 UCX 의 IB 모듈 로드와 정상 종료를 확인한다. vLLM 판을
올릴 때 vLLM 의 `requirements/kv_connectors.txt` 에서 nixl 판도 같이 맞춘다.

`PYTHONHASHSEED=0`(lmcache-daos 요구)과 `DAOS_AGENT_DRPC_DIR` 이 기본 env 다.

LMCache 와 vLLM 의 외부 사용 통계 전송은 이미지에서 꺼 둔다(`LMCACHE_TRACK_USAGE=false`, `DO_NOT_TRACK=1`,
`VLLM_NO_USAGE_STATS=1`). 빌드가 두 라이브러리에서 실제로 꺼졌는지 확인한다. 보내려면 파드 env 에서
`LMCACHE_TRACK_USAGE=true`, `DO_NOT_TRACK=0`, `VLLM_NO_USAGE_STATS=0` 으로 함께 바꾼다.

| 태그 | 베이스 / libfabric | lmcache-daos | 비고 |
|---|---|---|---|
| `0.30.0-0.5.5-20260926` | 2.8.0-20260914 / 2.3.1 | e40c1fa | 첫 태그(torch cu13, sm_86 포함) |
| `0.30.0-0.5.5-20260927` | 2.8.0-20260914 / 2.3.1 | e40c1fa | `which` 추가(flashinfer CUDA 경로 탐색) |
| `0.30.0-0.5.5-20261020` | 2.8.0-20260914 / **2.3.1** | 1111741 | plugin 경로 대상 지정·MP `guard_oclass`. libfabric 때문에 쓰지 않는다 |
| `0.30.0-0.5.5-20261021` | 2.8.0-20261006-g41c3647d / **1.22.0-5** | 1111741 | libfabric 고정 |
| `0.30.0-0.5.5-20261021.2` | 2.8.0-20261006-g41c3647d / **1.22.0-5** | d76c6d5 | rank 가드 장애 중 재배치(`DAOS_RANK_GUARD_RELOCATE`) 포함. 같은 날 두 번째 빌드라 `.2`. **LMCache KV 절반 복사 버그 있음(아래)** |
| `0.30.0-0.5.5-20261025` | 2.8.0-20261006-g41c3647d / **1.22.0-5** | d76c6d5 | LMCache fused K/V 패치(`patches/lmcache-0.5.5-fused-kv.patch`) |
| `0.30.0-0.5.5-20261025.2` | 2.8.0-20261006-g41c3647d / **1.22.0-5** | 313e5d7 | fused K/V 패치 + 재배치 예산·공간 기준 축출(S3-FIFO 기본)·CacheGen 저장 수정 |
| `0.30.0-0.5.5-20261028` | 2.8.0-20261006-g41c3647d / **1.22.0-5** | c4dcae1 | 현재. 20261025.2 + 재사용 통계(`DAOS_REUSE_STATS`, tiering 판단용). daos-operator 차트 예시가 가리키는 태그 |

**LMCache 0.5.5 패치.** vLLM 0.30 은 레이어마다 K·V 를 한 축에 붙인 `[블록, 블록 크기, head, 2×head_dim]`
배치를 쓴다. LMCache 0.5.5 의 `VLLMPagedMemGPUConnectorV2` 는 이 배치를 인식하지만 메모리 객체를
`[2, 레이어, 토큰, head×head_dim]` 로 만든다. 복사 커널은 첫 면에 토큰당 두 배 값을 채우다 토큰 절반에서
멈춘다. 그래서 256 토큰 청크마다 앞 128 토큰만 저장·복원되고, 나머지 토큰에는 GPU 블록에 남아 있던 다른
요청의 KV 가 쓰인다. 패치는 fused 배치일 때 커널에 넘기는 객체를 `[1, 레이어, 토큰, 2×head×head_dim]` 로 본다.
레인 A needle 시험(문서 40개, 같은 질문 두 번)에서 cache hit 정답률이 55 % → 97.5 %(LMCache 없음과 같음)가
되고, hit TTFT 는 그대로다. LMCache 0.5.6(vLLM 0.32)도 같은 결함이 있어 같은 패치를
`patches/lmcache-0.5.6-fused-kv.patch` 로 둔다. Dockerfile 은 `patches/lmcache-<LMCACHE_VERSION>-*.patch` 만 적용한다.
공식 배포는 RPM 만 존재하므로(packages.daos.io) 이미지는 v2.8 EL9 RPM 을 설치해 만든다.
GPU-direct 초안(`theodore/b_cufile`)은 이미지에 넣지 않는다.

## 레지스트리
`registry.gitlab.gluesys.com/exastor/daos-images/daos-{base,server,agent,client,admin}:<tag>`,
`.../versitygw-daos:<tag>`.
CI 는 main 에서 두 벌을 올린다: `images` 는 상류 RPM(packages.daos.io, 태그 `2.8.0-<날짜>-g<sha>`, 외부 공개용),
`images-exastor` 는 exastor/daos 포크의 el9 stable RPM(ADR-005 개정 2, 태그 `<포크 버전>-exastor-<날짜>-g<sha>`, 사내 전용).
포크 저장소 URL 은 프로젝트 CI 변수 `EXASTOR_DAOS_REPO_URL` 이다(없으면 잡이 실패한다).
`images-exastor` 는 같은 잡에서 그 client 위에 `versitygw-daos` 도 만든다. 소스는 `.gitlab-ci.yml` 의 `VGW_REF`
(exastor/versitygw 커밋이나 태그)이고, 태그는 `<포크 태그>-vgw<커밋 앞 8자>` 다. FlexA 의 versitygw RPM 과 같은 소스를
쓰기 위한 것이다(ADR-005 개정 2 의 5단계). 잡 토큰으로 소스를 받으므로 exastor/versitygw 의 잡 토큰 허용 목록에
이 프로젝트가 있어야 한다.
**빌드 트레인(`images-bom`).** 포크의 주간 트레인 판이 stable 에 게시되면 exastor/daos 가 이 저장소 main 에
변수 `BOM_NAME`(`exastor-<DAOS 버전>-r<N>`)·`TRAIN_TAG`·`DAOS_SOURCE_SHA`·`DAOS_STABLE_DIR` 로 파이프라인을 띄운다.
그 파이프라인에서는 `images-bom` 만 돈다: `latest` 대신 그 옆의 스냅숏 디렉터리 `DAOS_STABLE_DIR` 를 저장소로 쓰고(빌드 중에
`latest` 가 바뀌어도 영향이 없다), 그 `SOURCE_SHA` 가 `DAOS_SOURCE_SHA` 와 같은지 빌드 전과 push 직전에 확인하고(다르면 실패), server·agent·admin·client
를 태그 `<BOM_NAME>-g<이 저장소 커밋 앞 8자>` 로 올린 뒤 산출물 `bom-images.json` 을 낸다. 이 파일이 게시 BOM 의
`images` 절이다(`sourceSha`, `tag`, 역할별 `image`·`digest`; digest 는 push 가 돌려준 값이라 같은 태그를 다시 올리면
드러난다). versitygw·vLLM 이미지는 여기서 만들지 않는다(트레인이 이 잡을 기다리므로). exastor/daos 가 산출물을 읽으려면
이 프로젝트의 잡 토큰 허용 목록에 exastor/daos 가 있어야 한다. MR 에서는 `.gitlab-ci.yml` 이나 `scripts/bom-images.sh` 가
바뀔 때 가짜 이름(`r999`)으로 빌드와 JSON 생성만 확인하고 올리지 않는다.
첫 push 2026-09-14, 태그 `2.8.0-20260914`. GitLab API 가 알려주는 prefix 에는 `:80` 이 붙어 있지만
실제 레지스트리는 443 TLS 로 동작하므로 호스트명만 쓴다.
```bash
make login GITLAB_TOKEN=<pat> GITLAB_USER=<user> DOCKER="sudo docker"
make push IMAGE_TAG=2.8.0-20260914 DOCKER="sudo docker"
```

## 실행 계약 (Phase 0)
서버는 `--privileged --network host` 와 hugepages/vfio/sysfs 마운트가 필요하다(ADR-002).
설정 파일이 마운트되지 않으면 엔트리포인트가 환경변수에서 YAML 을 렌더링한다:
`DAOS_MS_REPLICAS`(서버; agent 는 `DAOS_ACCESS_POINTS`), `DAOS_FABRIC_IFACE`, `DAOS_BDEV_LIST`(필수),
`DAOS_PROVIDER`, `DAOS_TARGETS`, `DAOS_SCM_SIZE_GB`, `DAOS_NR_HUGEPAGES`, `DAOS_ALLOW_INSECURE`.
Week-3 수동 기동 절차는 `compose/` 를 본다.

agent 는 클라이언트 UID 와 그룹의 이름을 libc NSS 로 찾아 인증 정보를 만든다. 이미지에는 `sssd-client`
(NSS 모듈만, 데몬 없음)가 들어 있고 `passwd`·`group` 은 `files sss` 순서다. 호스트의
`/var/lib/sss/pipes` 를 읽기 전용으로 마운트하면 호스트 sssd 가 아는 계정(LDAP·AD)을 agent 도 안다.
마운트하지 않거나 소켓이 없으면 조회는 곧바로 로컬 파일만으로 끝난다(전과 같은 동작).

## SBOM
`make sbom` 이 syft 로 이미지별 SPDX JSON 을 `sbom/` 에 만든다(git 에는 넣지 않음). 산출물은 GitLab
Generic Package `daos-images-sbom/<tag>/` 에 올린다(첫 업로드 2026-09-14, 태그 2.8.0-20260914, 5개).
2.8 EL9 RPM 이 번들한 주요 버전: daos 2.8.0-6.el9, mercury 2.4.1-3, libfabric 1.22.0-5(DAOS 저장소, Rocky AppStream 의 2.3.1 은 제외 — images/Dockerfile.base 주석), daos-spdk 26.01-2, argobots 1.2-4.

## 아직 검증되지 않은 것
- 렌더링된 `daos_server.yml` 이 2.8 스키마와 정확히 맞는지 (실기동 로그로 확인)
- 인증서 생성/배포 — operator 의 Secret 이 맡는다
- 이미지 서명(cosign) — Phase 2

## 관련
ADR: `exastor/daos-operator/doc/adr/`. 사업·기술 배경: FlexA Hub 문서 `c82997c1-c66a-4728-ba21-24aeb2562535`.
