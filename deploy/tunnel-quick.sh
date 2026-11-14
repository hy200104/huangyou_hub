#!/usr/bin/env bash
# 零配置快速隧道：5 分钟把本机服务变成 https 地址（不需要账号/域名）。
# 用途：给老板演示、临时远程看账。
# 缺点：地址每次都变，无 SLA，不能长期用。
set -euo pipefail

PORT="${PORT:-8080}"
BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

command -v cloudflared >/dev/null || {
  echo "先安装 cloudflared："
  echo "  macOS:  brew install cloudflared"
  echo "  Linux:  curl -L https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -o /usr/local/bin/cloudflared && chmod +x /usr/local/bin/cloudflared"
  exit 1
}

echo "1) 启动本地服务（后台）"
PORT="$PORT" "$BASE/tool/serve.sh" &
SERVER_PID=$!
trap 'kill $SERVER_PID 2>/dev/null || true' EXIT

sleep 6
echo "2) 建立隧道……地址稍后打印在下面"
echo

exec cloudflared tunnel --url "http://127.0.0.1:$PORT"
