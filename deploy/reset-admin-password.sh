#!/usr/bin/env bash
# 应急：重置管理员密码（忘记密码时用 SSH 跑这个）
# 用法： bash reset-admin-password.sh [新密码]
set -euo pipefail

DB="${STUDIO_DB:-/var/lib/studio/studio.db}"
PASS="${1:-}"

if [[ -z "$PASS" ]]; then
  read -r -s -p "输入新密码（至少 6 位）: " PASS; echo
fi
if [[ ${#PASS} -lt 6 ]]; then
  echo "密码太短（至少 6 位）"; exit 1
fi

HASH=$(PASS="$PASS" python3 - <<'PY'
import base64, hashlib, os, secrets
pw = os.environ['PASS'].encode()
salt = secrets.token_bytes(16)
it = 120000
h = hashlib.pbkdf2_hmac('sha256', pw, salt, it)
b64 = lambda b: base64.urlsafe_b64encode(b).decode().rstrip('=')
print(f"pbkdf2${it}${b64(salt)}${b64(h)}")
PY
)

sqlite3 "$DB" "UPDATE staff SET pin_hash='$HASH', updated_at=datetime('now','+8 hours') WHERE role='owner';"
sqlite3 "$DB" "DELETE FROM app_session;"

echo "✅ 管理员密码已重置，所有登录会话已失效"
echo "   用新密码登录 https://huangyou.win/admin/login"
