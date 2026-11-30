#
# 巴比达 / 神卓互联 内网穿透 Linux 客户端 —— 非官方 Docker 镜像
#
# 官方只提供 Windows 安装包和 Linux 裸二进制（https://www.shenzhuohl.com/download.html），
# 没有官方镜像。本 Dockerfile 在构建时从官方下载地址取二进制，包成一个可长期运行的容器。
#
# 构建（x86_64）：
#   docker build -t babida:9.4.1 .
# 指定版本：
#   docker build --build-arg SHENZHUO_VERSION=9.4.1 -t babida:9.4.1 .
#
# 说明（已实测核实，2026-11 下载 9.4.1/x86_64 版本）：
#   该二进制是 **静态链接** 的 ELF64 x86_64 可执行文件（无 PT_INTERP、不依赖 libc.so.6），
#   所以 alpine/musl 也能跑；这里仍用 debian-slim，纯粹为了少踩兼容坑（体积差 ~60MB）。
#   ca-certificates 保留：静态链接的 TLS 实现通常仍会读 /etc/ssl/certs。
#
# 2026-11-30 更新：官方换了 CDN 域名。
#   旧：https://download.shenzhuohl.com/down/chuantou/linux        （已失效，curl 返回 000）
#   新：https://nas1314.shenzhuo.net:8091/cdnfile/download/chuantou/linux
#   现在按「新 → 旧」顺序自动回退，任一可用即可构建。

ARG DEBIAN_VERSION=bookworm

# ---------- 阶段 1：下载并校验官方二进制 ----------
FROM --platform=$BUILDPLATFORM debian:${DEBIAN_VERSION}-slim AS fetch

ARG TARGETARCH
ARG SHENZHUO_VERSION=9.4.1
# 可选：显式指定，取值 x86_64 / arm_64 / arm_32；留空则按 TARGETARCH 自动映射
ARG SHENZHUO_ARCH=
# 可选：二进制 sha256 校验（留空则跳过）
ARG SHENZHUO_SHA256=
# 下载源：主源 + 备用源，按顺序尝试
ARG SHENZHUO_BASE_URL=https://nas1314.shenzhuo.net:8091/cdnfile/download/chuantou/linux
ARG SHENZHUO_FALLBACK_BASE_URL=https://download.shenzhuohl.com/down/chuantou/linux

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl coreutils file; \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    arch="${SHENZHUO_ARCH}"; \
    if [ -z "$arch" ]; then \
      case "${TARGETARCH:-amd64}" in \
        amd64) arch=x86_64 ;; \
        arm64) arch=arm_64 ;; \
        arm)   arch=arm_32 ;; \
        *) echo "ERROR: 不支持的 TARGETARCH=${TARGETARCH}, 请用 --build-arg SHENZHUO_ARCH=x86_64|arm_64|arm_32 指定" >&2; exit 1 ;; \
      esac; \
    fi; \
    case "$arch" in \
      x86_64|arm_64|arm_32) ;; \
      *) echo "ERROR: SHENZHUO_ARCH 只能是 x86_64 / arm_64 / arm_32，收到: $arch" >&2; exit 1 ;; \
    esac; \
    ok=0; \
    for base in "$SHENZHUO_BASE_URL" "$SHENZHUO_FALLBACK_BASE_URL"; do \
      url="${base}/${SHENZHUO_VERSION}/${arch}/shenzhuo"; \
      echo "尝试下载: $url"; \
      if curl -fL --retry 3 --retry-delay 3 --retry-all-errors \
             --connect-timeout 20 --max-time 600 \
             -o /tmp/shenzhuo "$url"; then \
        size=$(wc -c < /tmp/shenzhuo); \
        echo "大小: ${size} 字节"; \
        if [ "$size" -gt 100000 ]; then ok=1; break; fi; \
        echo "WARN: 内容过小，可能是 404 页面，换下一个源"; \
      else \
        echo "WARN: 该源下载失败，换下一个源"; \
      fi; \
    done; \
    [ "$ok" = "1" ] || { \
      echo "ERROR: 所有下载源均失败。" >&2; \
      echo "  请到 https://www.shenzhuohl.com/download.html 核对最新版本号与 CDN 地址，" >&2; \
      echo "  再通过 --build-arg SHENZHUO_VERSION=... / SHENZHUO_BASE_URL=... 覆盖。" >&2; \
      exit 1; \
    }; \
    magic=$(head -c 4 /tmp/shenzhuo | od -An -tx1 | tr -d ' \n'); \
    [ "$magic" = "7f454c46" ] || { echo "ERROR: 不是 ELF 可执行文件 (magic=$magic)" >&2; file /tmp/shenzhuo || true; exit 1; }; \
    file /tmp/shenzhuo; \
    if [ -n "${SHENZHUO_SHA256}" ]; then \
      echo "${SHENZHUO_SHA256}  /tmp/shenzhuo" > /tmp/shenzhuo.sha256; \
      sha256sum -c /tmp/shenzhuo.sha256; \
    fi; \
    chmod 0755 /tmp/shenzhuo

# ---------- 阶段 2：运行镜像 ----------
FROM debian:${DEBIAN_VERSION}-slim

ARG SHENZHUO_VERSION=9.4.1
ARG VCS_REF=unknown
ARG SOURCE_URL=https://www.shenzhuohl.com/download.html

LABEL org.opencontainers.image.title="babida-shenzhuo-tunnel" \
      org.opencontainers.image.description="非官方镜像：巴比达/神卓互联 内网穿透 Linux 客户端（WanGooe Tunnel）" \
      org.opencontainers.image.version="${SHENZHUO_VERSION}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.source="${SOURCE_URL}" \
      org.opencontainers.image.licenses="Proprietary" \
      org.opencontainers.image.vendor="unofficial packaging, client binary (c) 江苏神卓网络科技有限公司"

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates tini; \
    rm -rf /var/lib/apt/lists/*; \
    mkdir -p /opt/shenzhuo /usr/local/shenzhuo; \
    ln -sf /opt/shenzhuo/shenzhuo /usr/local/bin/shenzhuo

COPY --from=fetch /tmp/shenzhuo /opt/shenzhuo/shenzhuo
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

RUN set -eux; \
    chmod 0755 /opt/shenzhuo/shenzhuo /usr/local/bin/docker-entrypoint.sh

ENV SHENZHUO_BIN=/opt/shenzhuo/shenzhuo \
    SHENZHUO_HOME=/usr/local/shenzhuo \
    SHENZHUO_VERSION=${SHENZHUO_VERSION} \
    SHENZHUO_RESTART=1 \
    SHENZHUO_RESTART_DELAY=10 \
    SHENZHUO_USER="" \
    SHENZHUO_PASS="" \
    HOME=/usr/local/shenzhuo

WORKDIR /usr/local/shenzhuo
VOLUME ["/usr/local/shenzhuo"]

# 客户端是主动外连型（出站到神卓服务器），不监听端口，所以没有 EXPOSE / HEALTHCHECK。
# 需要看状态时：docker logs -f babida
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/docker-entrypoint.sh"]
