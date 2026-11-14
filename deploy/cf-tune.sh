#!/usr/bin/env bash
# 一键优化 Cloudflare 缓存与传输设置（huangyou.win）
#
#   CF_API_TOKEN=xxx ./deploy/cf-tune.sh            # 应用
#   CF_API_TOKEN=xxx ./deploy/cf-tune.sh --dry-run  # 只看现状，不改
#
# Token 权限：Zone → Zone Settings:Edit、Zone → Cache Rules:Edit、Zone → Zone:Read
set -uo pipefail

ZONE_NAME="${ZONE_NAME:-huangyou.win}"
API="https://api.cloudflare.com/client/v4"
DRY=0
[[ "${1:-}" == "--dry-run" ]] && DRY=1

: "${CF_API_TOKEN:?请先设置 CF_API_TOKEN 环境变量}"
auth=(-H "Authorization: Bearer $CF_API_TOKEN" -H "Content-Type: application/json")

j() { python3 -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1" 2>/dev/null; }

echo "=== 1. 读取 zone ==="
ZONE_ID=$(curl -s "${auth[@]}" "$API/zones?name=$ZONE_NAME" | j "d['result'][0]['id'] if d.get('result') else ''")
if [[ -z "$ZONE_ID" ]]; then
  echo "  ❌ 拿不到 zone（检查 token 权限）"
  curl -s "${auth[@]}" "$API/zones?name=$ZONE_NAME" | head -c 300; echo
  exit 1
fi
echo "  zone_id = $ZONE_ID"

get_setting() { curl -s "${auth[@]}" "$API/zones/$ZONE_ID/settings/$1" | j "d['result']['value']"; }
put_setting() {
  local key="$1" val="$2"
  if [[ $DRY == 1 ]]; then
    printf "  %-22s 现状 %-12s → 目标 %s\n" "$key" "$(get_setting "$key")" "$val"
    return
  fi
  local r
  r=$(curl -s -X PATCH "${auth[@]}" "$API/zones/$ZONE_ID/settings/$key" -d "{\"value\":$val}")
  printf "  %-22s %-12s → %s %s\n" "$key" "$(get_setting "$key")" "$val" \
    "$(echo "$r" | j "'✓' if d['success'] else '✗ '+str(d.get('errors'))")"
}

echo
echo "=== 2. 传输与压缩 ==="
put_setting brotli '"on"'
put_setting http3 '"on"'
put_setting "0rtt" '"on"'
put_setting early_hints '"on"'
put_setting rocket_loader '"off"'

echo
echo "=== 3. 浏览器缓存 TTL（0 = 尊重源站头）==="
put_setting browser_cache_ttl 0

echo
echo "=== 4. Tiered Cache（边缘节点共享缓存）==="
if [[ $DRY == 1 ]]; then
  echo "  现状: $(curl -s "${auth[@]}" "$API/zones/$ZONE_ID/argo/tiered_caching" | j "d['result']['value']")"
else
  r=$(curl -s -X PATCH "${auth[@]}" "$API/zones/$ZONE_ID/argo/tiered_caching" -d '{"value":"on"}')
  echo "  tiered_caching → $(echo "$r" | j "'on ✓' if d['success'] else '✗ '+str(d.get('errors'))")"
fi

echo
echo "=== 5. Cache Rules ==="
RULES='{
  "rules": [
    {
      "description": "静态资源长缓存：字体/上传图/品牌图",
      "expression": "(starts_with(http.request.uri.path, \"/fonts/\") or starts_with(http.request.uri.path, \"/uploads/\") or starts_with(http.request.uri.path, \"/brand/\"))",
      "action": "set_cache_settings",
      "action_parameters": {
        "cache": true,
        "edge_ttl": { "mode": "override_origin", "default": 31536000 },
        "browser_ttl": { "mode": "override_origin", "default": 31536000 }
      }
    },
    {
      "description": "SPA 页面边缘缓存 60 秒（排除接口与动态页）",
      "expression": "not starts_with(http.request.uri.path, \"/api/\") and not starts_with(http.request.uri.path, \"/intake\") and not starts_with(http.request.uri.path, \"/admin/login\") and not starts_with(http.request.uri.path, \"/logout\") and not starts_with(http.request.uri.path, \"/qr.svg\") and not starts_with(http.request.uri.path, \"/uploads/\") and not starts_with(http.request.uri.path, \"/fonts/\") and not starts_with(http.request.uri.path, \"/brand/\") and not starts_with(http.request.uri.path, \"/main.\") and not starts_with(http.request.uri.path, \"/chunk.\") and not starts_with(http.request.uri.path, \"/favicon\") and not starts_with(http.request.uri.path, \"/apple-touch-icon\") and not starts_with(http.request.uri.path, \"/icon-\")",
      "action": "set_cache_settings",
      "action_parameters": {
        "cache": true,
        "edge_ttl": { "mode": "override_origin", "default": 60 },
        "browser_ttl": { "mode": "override_origin", "default": 0 }
      }
    }
  ]
}'

if [[ $DRY == 1 ]]; then
  echo "  将写入 2 条规则："
  echo "    ① /fonts/ /uploads/ /brand/       边缘 1 年 + 浏览器 1 年"
  echo "    ② text/html（非 /intake、/admin/login、/api）  边缘 60 秒"
else
  r=$(curl -s -X PUT "${auth[@]}" \
    "$API/zones/$ZONE_ID/rulesets/phases/http_request_cache_settings/entrypoint" \
    -d "$RULES")
  echo "  写入结果: $(echo "$r" | j "'✓ '+str(len(d['result']['rules']))+' 条生效' if d['success'] else '✗ '+str(d.get('errors'))")"
fi

echo
echo "=== 6. 验证（从本机访问线上）==="
for p in / /fonts/harmonyos.css /brand/mark-gold.png; do
  h=$(curl -s -m 20 -o /dev/null -D- "https://$ZONE_NAME$p" 2>/dev/null)
  cf=$(echo "$h" | grep -i 'cf-cache-status' | tr -d '\r' | awk '{print $2}')
  cc=$(echo "$h" | grep -i '^cache-control' | tr -d '\r' | cut -d' ' -f2-)
  printf "  %-26s cf:%-8s %s\n" "$p" "${cf:-无}" "${cc:0:46}"
done
echo
echo "完成。HTML 首次仍会回源，第二次起应命中（cf-cache-status: HIT）。"
