#!/usr/bin/env bash
# 把「临时隧道」换成「固定域名的正式隧道」。
#
# 用法（在服务器上执行）：
#   sudo bash setup-named-tunnel.sh <TUNNEL_TOKEN> <域名>
#
# TUNNEL_TOKEN 从 Cloudflare 控制台复制：
#   Zero Trust → Networks → Tunnels → Create a tunnel → Cloudflared
#   建完后页面会给一条命令，形如：
#     cloudflared service install eyJhIjoi...（很长一串）
#   那串就是 token。
set -euo pipefail

TOKEN="${1:-}"; DOMAIN="${2:-}"
[[ -n "$TOKEN" && -n "$DOMAIN" ]] || {
  echo "用法: sudo bash setup-named-tunnel.sh <TUNNEL_TOKEN> <域名>"
  exit 1
}
[[ $EUID -eq 0 ]] || { echo "请用 sudo 运行"; exit 1; }

echo "== 1/5 安装 cloudflared =="
if ! command -v cloudflared >/dev/null; then
  curl -fsSL --max-time 120 -o /usr/local/bin/cloudflared \
    https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
  chmod +x /usr/local/bin/cloudflared
fi
cloudflared --version

echo "== 2/5 停掉临时隧道（避免两个入口并存）=="
systemctl disable --now studio-tunnel 2>/dev/null || true

echo "== 3/5 安装为系统服务（token 已内嵌，开机自启）=="
cloudflared service install "$TOKEN"
systemctl enable cloudflared
systemctl restart cloudflared
sleep 6
systemctl is-active cloudflared

echo "== 4/5 等待域名生效 =="
for i in $(seq 1 20); do
  CODE=$(curl -s -o /dev/null -m 10 -w "%{http_code}" "https://$DOMAIN/login" || true)
  if [[ "$CODE" =~ ^(200|302)$ ]]; then
    echo "   ✅ https://$DOMAIN 已可用（HTTP $CODE）"
    break
  fi
  printf "   第 %s/20 次：%s\n" "$i" "${CODE:-无响应}"
  sleep 6
done

echo "== 5/5 开启安全 Cookie（有 HTTPS 之后才敢开）=="
sqlite3 /var/lib/studio/studio.db \
  "UPDATE app_config SET value='1' WHERE key='cookie_secure';" || true
systemctl restart studio
sleep 2
systemctl is-active studio

echo
echo "完成。"
echo "  正式地址：https://$DOMAIN"
echo "  二维码：  https://$DOMAIN/qr.svg （会自动编码新域名，无需重新生成）"
echo
echo "  注意：Cloudflare 控制台里这条隧道的 Public Hostname 必须配成"
echo "        Service = http://127.0.0.1:8080，否则会 502。"
