#!/usr/bin/env bash
# 一条命令把系统部署到远程 Linux 服务器。
#
# 用法：
#   ./tool/deploy.sh root@171.80.8.181
#   ./tool/deploy.sh ubuntu@1.2.3.4 --key ~/.ssh/id_ed25519 --domain studio.example.com
#
# 参数：
#   --key <路径>     用指定私钥登录（推荐）
#   --domain <域名>  一并配置 Caddy 自动 HTTPS
#   --port <端口>    SSH 端口，默认 22
#   --timezone <时区> 默认 Asia/Shanghai
set -euo pipefail

TARGET="${1:-}"
[[ -n "$TARGET" ]] || { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
shift

KEY=""; DOMAIN=""; SSH_PORT=22; TONE="Asia/Shanghai"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --key) KEY="$2"; shift 2 ;;
    --domain) DOMAIN="$2"; shift 2 ;;
    --port) SSH_PORT="$2"; shift 2 ;;
    --timezone) TONE="$2"; shift 2 ;;
    *) echo "未知参数：$1"; exit 1 ;;
  esac
done

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=15
        -o "UserKnownHostsFile=${HOME}/known_hosts")
[[ -n "$KEY" ]] && COMMON+=(-i "$KEY")
SSH_OPTS=(-p "$SSH_PORT" "${COMMON[@]}")
SCP_OPTS=(-P "$SSH_PORT" "${COMMON[@]}")   # scp 的端口是 -P，-p 是保留时间戳

echo "== 1/5 检查连通性 =="
ssh "${SSH_OPTS[@]}" "$TARGET" 'echo "  已连接：$(hostname) / $(. /etc/os-release && echo $PRETTY_NAME) / $(uname -m)"'

echo "== 2/5 打包（排除工具链与依赖缓存）=="
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
COPYFILE_DISABLE=1 tar --no-xattrs -czf "$TMP/studio-app.tgz" -C "$BASE" \
  --exclude='.git' --exclude='.toolchain' --exclude='.home' --exclude='.dart_tool' \
  --exclude='backups-local' --exclude='data' --exclude='packages/*/.dart_tool' \
  --exclude='webapp/node_modules' --exclude='webapp/scripts' \
  --exclude='.DS_Store' --exclude='*.log' .
echo "  包大小：$(du -h "$TMP/studio-app.tgz" | cut -f1)"

echo "== 3/5 上传 =="
scp "${SCP_OPTS[@]}" "$TMP/studio-app.tgz" "$TARGET:/tmp/studio-app.tgz"

echo "== 4/5 远端安装（会编译 AOT，1 核机器约 2~4 分钟）=="
ssh "${SSH_OPTS[@]}" "$TARGET" "sudo rm -rf /tmp/studio-app && mkdir -p /tmp/studio-app && \
  sudo tar xzf /tmp/studio-app.tgz -C /tmp/studio-app && \
  sudo DOMAIN='$DOMAIN' TIMEZONE='$TONE' bash /tmp/studio-app/deploy/install.sh /tmp/studio-app"

echo "== 5/5 自检 =="
ssh "${SSH_OPTS[@]}" "$TARGET" 'systemctl is-active studio && curl -s -o /dev/null -w "  本机 HTTP → %{http_code}\n" http://127.0.0.1:8080/login || true'

cat <<TIP

部署完成。

# 有 CF_API_TOKEN 就顺手清边缘缓存，否则发版后最多 60 秒用户看到旧页面
"$(dirname "$0")/../deploy/cf-purge.sh" 2>/dev/null || true

  打开：http://$(echo "$TARGET" | cut -d@ -f2):8080
  ${DOMAIN:+HTTPS：https://$DOMAIN}
  首次会要求设置管理员密码。

  常用命令：
    ssh $TARGET 'journalctl -u studio -f'      # 看日志
    ssh $TARGET 'systemctl restart studio'     # 重启
    ssh $TARGET 'sudo /opt/studio/backup.sh'   # 手动备份
TIP
