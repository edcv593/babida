#!/bin/sh
# 巴比达/神卓互联 内网穿透 客户端容器入口脚本
#
# 用法（三选一）：
#   1) docker-compose.yml 里填 SHENZHUO_USER / SHENZHUO_PASS（推荐）
#   2) 命令行参数：  docker run ... <账号> <密码>
#   3) 环境文件：    --env-file .env
#
# 官方 Linux 版启动方式为：./shenzhuo 账号 密码
# 官方 systemd 的 ExecStop 用 kill -2(SIGINT) 收尾，这里同样把 SIGTERM 转成 SIGINT 转发给子进程。

set -eu

BIN="${SHENZHUO_BIN:-/opt/shenzhuo/shenzhuo}"
WORKDIR="${SHENZHUO_HOME:-/usr/local/shenzhuo}"
RESTART="${SHENZHUO_RESTART:-1}"
RESTART_DELAY="${SHENZHUO_RESTART_DELAY:-10}"

usage() {
    cat <<'EOF'
巴比达 / 神卓互联 内网穿透 客户端（容器版）

用法:
  # 推荐：编辑 docker-compose.yml 里的 SHENZHUO_USER / SHENZHUO_PASS
  docker compose up -d

  # 或环境变量
  docker run -d --name babida --restart unless-stopped --network host \
    -v babida-data:/usr/local/shenzhuo \
    -e SHENZHUO_USER=你的账号 -e SHENZHUO_PASS=你的密码 \
    ghcr.io/<owner>/babida:latest

  # 或位置参数（等价于官方 ./shenzhuo 账号 密码）
  docker run ... ghcr.io/<owner>/babida:latest 账号 密码

环境变量:
  SHENZHUO_USER           登录账号（手机号/账号）
  SHENZHUO_PASS           登录密码（也接受 SHENZHUO_PASSWORD）
  SHENZHUO_RESTART        1=进程异常退出后自动重启（默认 1），0=退出即结束
  SHENZHUO_RESTART_DELAY  重启间隔秒数（默认 10）
  SHENZHUO_HOME           工作目录/持久化目录（默认 /usr/local/shenzhuo）

注意:
  1. 控制台里创建/修改映射后，需要重启容器才生效：docker restart babida
  2. 建议 --network host，这样控制台里映射 127.0.0.1:端口 才能直达宿主机服务
  3. 若宿主/Docker 配了 HTTP_PROXY 等代理变量，必须清空（compose 已内置），
     否则 Go 客户端会把登录请求发给代理，报 dial tcp 0.0.0.0:7500
EOF
}

case "${1:-}" in
    -h|--help|help)
        usage
        exit 0
        ;;
esac

USER_ARG="${SHENZHUO_USER:-}"
PASS_ARG="${SHENZHUO_PASS:-${SHENZHUO_PASSWORD:-}}"

# 位置参数优先：<账号> <密码>
if [ "$#" -ge 2 ]; then
    USER_ARG="$1"
    PASS_ARG="$2"
    shift 2
fi

if [ "$#" -gt 0 ]; then
    echo "[entrypoint] 无法识别的多余参数: $*" >&2
    usage >&2
    exit 2
fi

# ---- 代理变量检测 -----------------------------------------------------------
# 客户端是 Go 程序，net/http 会自动读取 HTTP_PROXY/HTTPS_PROXY/ALL_PROXY。
# 宿主或 Docker 守护进程配了代理时会被自动注入，导致登录请求被发到代理上，
# 典型报错：dial tcp 0.0.0.0:7500: connect: connection refused -> 登录服务器没成功
PROXY_SEEN=""
if [ -n "${HTTP_PROXY:-}" ];  then PROXY_SEEN="$PROXY_SEEN HTTP_PROXY=${HTTP_PROXY}"; fi
if [ -n "${HTTPS_PROXY:-}" ]; then PROXY_SEEN="$PROXY_SEEN HTTPS_PROXY=${HTTPS_PROXY}"; fi
if [ -n "${http_proxy:-}" ];  then PROXY_SEEN="$PROXY_SEEN http_proxy=${http_proxy}"; fi
if [ -n "${https_proxy:-}" ]; then PROXY_SEEN="$PROXY_SEEN https_proxy=${https_proxy}"; fi
if [ -n "${ALL_PROXY:-}" ];   then PROXY_SEEN="$PROXY_SEEN ALL_PROXY=${ALL_PROXY}"; fi
if [ -n "${all_proxy:-}" ];   then PROXY_SEEN="$PROXY_SEEN all_proxy=${all_proxy}"; fi
if [ -n "$PROXY_SEEN" ]; then
    echo "[entrypoint] ⚠️  检测到代理变量:$PROXY_SEEN" >&2
    echo "[entrypoint] ⚠️  Go 客户端会走该代理，通常导致『登录服务器没成功』" >&2
    echo "[entrypoint] ⚠️  请在 compose 中把它们置空：HTTP_PROXY= HTTPS_PROXY= ALL_PROXY=" >&2
fi

# ---- 缺少账号密码：明确报错并保持等待 ---------------------------------------
# 不直接 exit，避免配合 restart:unless-stopped 造成每 10 秒重启刷日志。
if [ -z "$USER_ARG" ] || [ -z "$PASS_ARG" ]; then
    cat >&2 <<'EOF'

[entrypoint] ❌ 未配置账号或密码

  请编辑 docker-compose.yml，填这两行：

      SHENZHUO_USER: "你的神卓账号"
      SHENZHUO_PASS: "你的密码"

  保存后执行：

      docker compose up -d --force-recreate
      docker compose logs -f

  容器现在保持等待状态，不会反复重启。

EOF
    while : ; do sleep 3600; done
fi

if [ ! -x "$BIN" ]; then
    echo "[entrypoint] 找不到可执行文件: $BIN" >&2
    exit 1
fi

mkdir -p "$WORKDIR" 2>/dev/null || true
cd "$WORKDIR" 2>/dev/null || { echo "[entrypoint] 无法进入工作目录 $WORKDIR" >&2; exit 1; }

echo "[entrypoint] 巴比达客户端版本: ${SHENZHUO_VERSION:-unknown}"
echo "[entrypoint] 工作目录: $WORKDIR"
echo "[entrypoint] 登录账号: $USER_ARG"
echo "[entrypoint] 自动重启: $RESTART (间隔 ${RESTART_DELAY}s)"

child_pid=""
stopping=0
on_signal() {
    stopping=1
    echo "[entrypoint] 收到停止信号，向客户端转发 SIGINT ..." >&2
    if [ -n "$child_pid" ] && kill -0 "$child_pid" 2>/dev/null; then
        kill -INT "$child_pid" 2>/dev/null || true
    fi
}
trap on_signal TERM INT

while : ; do
    if [ "$stopping" = "1" ]; then exit 0; fi

    "$BIN" "$USER_ARG" "$PASS_ARG" &
    child_pid=$!

    rc=0
    wait "$child_pid" || rc=$?

    # 被 docker stop / 服务管理器要求退出：不要再重启
    if [ "$stopping" = "1" ]; then
        echo "[entrypoint] 已收到停止信号，容器退出。"
        exit 0
    fi

    if [ "$rc" -eq 0 ]; then
        echo "[entrypoint] 客户端正常退出 (rc=0)，容器结束。"
        exit 0
    fi

    echo "[entrypoint] 客户端异常退出 (rc=$rc)。" >&2
    if [ "$RESTART" = "0" ]; then
        exit "$rc"
    fi

    echo "[entrypoint] ${RESTART_DELAY}s 后重启 ..." >&2
    # 用后台 sleep + wait，保证收到停止信号时能立即响应
    sleep "$RESTART_DELAY" &
    sleep_pid=$!
    wait "$sleep_pid" || true
done
