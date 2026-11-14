#!/usr/bin/env bash
# 部署后清 Cloudflare 边缘缓存，避免发版后 60 秒内用户看到旧页面。
#
#   CF_API_TOKEN=xxx ./deploy/cf-purge.sh          # 清整个站点
#   CF_API_TOKEN=xxx ./deploy/cf-purge.sh /admin   # 只清某个 URL
#
# 没设 CF_API_TOKEN 时静默跳过（本地开发、无网环境不受影响）。
set -uo pipefail

ZONE_NAME="${ZONE_NAME:-huangyou.win}"
API="https://api.cloudflare.com/client/v4"

if [[ -z "${CF_API_TOKEN:-}" ]]; then
  echo "  （未设置 CF_API_TOKEN，跳过清缓存）"
  exit 0
fi

auth=(-H "Authorization: Bearer $CF_API_TOKEN" -H "Content-Type: application/json")
ZONE_ID=$(curl -s "${auth[@]}" "$API/zones?name=$ZONE_NAME" \
  | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['result'][0]['id'] if d.get('result') else '')")

if [[ -z "$ZONE_ID" ]]; then
  echo "  ⚠️ 拿不到 zone，跳过清缓存"
  exit 0
fi

if [[ -n "${1:-}" ]]; then
  BODY="{\"files\":[\"https://$ZONE_NAME$1\"]}"
  WHAT="$1"
else
  BODY='{"purge_everything":true}'
  WHAT="整站"
fi

r=$(curl -s -X POST "${auth[@]}" "$API/zones/$ZONE_ID/purge_cache" -d "$BODY")
echo "  清缓存 $WHAT → $(echo "$r" | python3 -c "import json,sys; d=json.load(sys.stdin); print('✓' if d['success'] else '✗ '+str(d.get('errors')))")"
