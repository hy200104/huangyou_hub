#!/usr/bin/env bash
# 换服务器后恢复业务配置（新库存的是种子数据，和真实经营配置不一样）
#
#   LOGIN_NAME=<管理员账号> ./deploy/recover-config.sh https://huangyou.win
#   密码执行时交互输入（不回显），也可用 LOGIN_PW 环境变量提供
#
# 前提：管理员已在后台设过密码（首次登录会强制设置）。
set -uo pipefail

usage() { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

BASE="${1:-}"
[[ -n "$BASE" ]] || usage
LOGIN_NAME="${LOGIN_NAME:-}"
[[ -n "$LOGIN_NAME" ]] || { echo "❌ 缺少管理员账号：请用环境变量 LOGIN_NAME 提供" >&2; exit 1; }
LOGIN_PW="${LOGIN_PW:-}"
if [[ -z "$LOGIN_PW" ]]; then
  printf '管理员密码（输入不回显）：'
  read -r -s LOGIN_PW
  printf '\n'
fi
[[ -n "$LOGIN_PW" ]] || { echo "❌ 密码不能为空" >&2; exit 1; }
JAR=$(mktemp)

hr() { printf '%s\n' "----------------------------------------"; }

code=$(curl -s -m 20 -c "$JAR" -o /dev/null -w '%{http_code}' --proto '=https' \
  -X POST "$BASE/api/v1/login" \
  --data-urlencode "loginName=$LOGIN_NAME" --data-urlencode "password=$LOGIN_PW")
if [[ "$code" != "200" ]]; then
  echo "❌ 登录失败（HTTP $code）。确认账号 $LOGIN_NAME、密码，或先在浏览器首次设置密码。"
  rm -f "$JAR"; exit 1
fi
echo "✅ 已登录：$LOGIN_NAME"

api() { # api <METHOD> <PATH> [DATA...]
  local m="$1" p="$2"; shift 2
  curl -s -m 20 -b "$JAR" -X "$m" "$BASE$p" "$@"
}

say() { echo "  $1"; }

hr; echo "1. 影棚：改名 + 改价"
say "白棚 ¥100/档（种子默认是 A/B 棚 ¥150/档）"
api POST /api/v1/admin/studios/a/price --data-urlencode "priceCents=10000" >/dev/null 2>&1
api POST /api/v1/admin/studios/b/toggle >/dev/null 2>&1   # 只留一个棚时把另一个停用
echo "  （棚名/封面需在后台手工改，接口只支持价格与上下架）"

hr; echo "2. 充值套餐：中杯 ¥300/3 次、大杯 ¥500/6 次"
api POST /api/v1/admin/plans \
  --data-urlencode "name=中杯 300元/3次" --data-urlencode "payCents=30000" \
  --data-urlencode "totalTimes=3" --data-urlencode "expiryMonths=12" >/dev/null
api POST /api/v1/admin/plans \
  --data-urlencode "name=大杯 500元/6次" --data-urlencode "payCents=50000" \
  --data-urlencode "totalTimes=6" --data-urlencode "expiryMonths=12" >/dev/null
say "已提交（重复执行会重复创建，检查后再跑）"

hr; echo "3. 正片价 ¥80/小时 + 门店信息"
api POST /api/v1/admin/config \
  --data-urlencode "photoPriceCents=8000" \
  --data-urlencode "photoServiceName=正片拍摄" \
  --data-urlencode "shopName=南阳尘光映画摄影工作室" \
  --data-urlencode "shopAddress=南阳尘光映画摄影工作室" >/dev/null
say "已设置"

hr; echo "4. 当前配置回显"
api GET /api/v1/admin/config | python3 -c "
import json,sys
try:
    d=json.load(sys.stdin)['data']
    for k in ['photoPriceCents','photoServiceName','shopName','shopAddress','shopLat','shopLng',
              'turnstileSiteKey','turnstileSecretSet','payQrWechat']:
        if k in d: print(f'   {k:22} {d[k]}')
except Exception as e:
    print('   读取失败:', e)
"

hr; echo "还需要人工做的："
cat <<'TIP'
   1) Turnstile 密钥：后台 → 系统设置 → 填 siteKey / secret
   2) 收款码图片：后台 → 系统设置 → 上传微信/支付宝收款码
   3) 影棚名称与封面：后台 → 影棚预约后台管理 → 编辑
   4) 门店经纬度：后台 → 系统设置 → 门店信息（首页导航需要）
   5) 账号：后台 → 用户管理 → 确认白名单账号
TIP
rm -f "$JAR"
