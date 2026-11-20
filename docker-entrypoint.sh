#!/bin/sh
# 巴比达/神卓互联 内网穿透 客户端容器入口脚本
#
# 用法（三选一）：
#   1) 命令行参数：  docker run ... <账号> <密码>
#   2) 环境变量：    -e SHENZHUO_USER=账号 -e SHENZHUO_PASS=密码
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
  docker run -d --name babida --restart unless-stopped --network host \
    -v babida-data:/usr/local/shenzhuo \
    -e SHENZHUO_USER=你的账号 -e SHENZHUO_PASS=你的密码 \
    ghcr.io/<owner>/babida:latest

  # 或直接用位置参数（等价于官方 ./shenzhuo 账号 密码）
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
  3. 密码请放在 .env 文件里（chmod 600），不要写在 docker-compose.yml 里提交到仓库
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

if [ -z "$USER_ARG" ] || [ -z "$PASS_ARG" ]; then
    echo "[entrypoint] 缺少账号或密码。" >&2
    echo "[entrypoint] 用 -e SHENZHUO_USER=... -e SHENZHUO_PASS=... 或命令行参数传入。" >&2
    usage >&2
    exit 2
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
    [ "$stopping" = "1" ] && exit 0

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
