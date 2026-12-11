#!/usr/bin/env bash
# suno-proxy.sh — 为 Suno 官方 MCP / API 调用注入精准代理环境变量。
#
# 设计目标：
#   - 只代理 suno.com 相关域名，内网（qihoo.net 等）一律直连。
#   - 自动检测 ShadowsocksX-NG 的 privoxy(1087) / ss-local(1086) 是否就绪。
#   - 未就绪时给出清晰提示并退出，不静默失败。
#
# 用法：
#   scripts/suno-proxy.sh <command> [args...]
#   例：scripts/suno-proxy.sh pi mcp login suno
#       scripts/suno-proxy.sh curl -s https://api.suno.com/health
#
# 也可作为库被 source：eval "$(scripts/suno-proxy.sh --env)" 注入当前 shell。

set -euo pipefail

# ── 代理端点（ShadowsocksX-NG 默认）──────────────────────────────
PRIVOXY_HTTP="http://127.0.0.1:1087"   # HTTP 代理（privoxy → ss-local）
SS_SOCKS5="socks5://127.0.0.1:1086"    # SOCKS5（ss-local 直接）

# ── 内网直连名单（不走代理）──────────────────────────────────────
# 这些域名/网段即使设置了 HTTPS_PROXY 也直连，避免误代理内网服务。
NO_PROXY_LIST="localhost,127.0.0.1,::1,.qihoo.net,.corp.qihoo.net,seaf.qihoo.net,geelib.qihoo.net,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"

# ── 检测代理端口是否监听 ─────────────────────────────────────────
port_listening() {
  local port="$1"
  # 优先用 nc，退回 /dev/tcp
  if command -v nc >/dev/null 2>&1; then
    nc -z -G 1 127.0.0.1 "$port" >/dev/null 2>&1 && return 0
  fi
  (exec 3<>"/dev/tcp/127.0.0.1/$port") >/dev/null 2>&1 && { exec 3>&- 3<&-; return 0; }
  return 1
}

check_proxy_ready() {
  if port_listening 1087; then
    echo "privoxy:1087"
    return 0
  fi
  if port_listening 1086; then
    echo "ss-local:1086"
    return 0
  fi
  return 1
}

# ── 注入环境变量 ─────────────────────────────────────────────────
apply_env() {
  export HTTPS_PROXY="$PRIVOXY_HTTP"
  export HTTP_PROXY="$PRIVOXY_HTTP"
  export ALL_PROXY="$PRIVOXY_HTTP"
  export NO_PROXY="$NO_PROXY_LIST"
  export no_proxy="$NO_PROXY_LIST"
}

# ── 主逻辑 ───────────────────────────────────────────────────────
main() {
  # 库模式：输出 export 语句供 eval
  if [[ "${1:-}" == "--env" ]]; then
    apply_env
    env | grep -E '^(HTTPS?_PROXY|ALL_PROXY|NO_PROXY|no_proxy)=' | sed 's/^/export /'
    return 0
  fi

  if [[ $# -eq 0 ]]; then
    echo "用法: scripts/suno-proxy.sh <command> [args...]" >&2
    echo "  或: eval \"\$(scripts/suno-proxy.sh --env)\"" >&2
    exit 2
  fi

  # 检测代理就绪
  local ready
  if ready=$(check_proxy_ready); then
    echo "[suno-proxy] 代理就绪 (${ready})，注入精准代理环境变量" >&2
  else
    echo "[suno-proxy] 错误：未检测到 Shadowsocks 代理（privoxy:1087 / ss-local:1086 均未监听）。" >&2
    echo "[suno-proxy] 请先打开 ShadowsocksX-NG，确认节点连接成功后重试。" >&2
    exit 3
  fi

  apply_env
  exec "$@"
}

main "$@"