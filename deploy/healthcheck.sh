#!/usr/bin/env bash
# 每 5 分钟自检：服务没响应就重启并记日志
set -uo pipefail
LOG=/var/log/studio-health.log
URL="http://127.0.0.1:8080/api/v1/health"

code=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$URL" 2>/dev/null || echo 000)
if [[ "$code" == "200" ]]; then
  exit 0
fi

echo "$(date -Iseconds) 健康检查失败 code=$code，尝试重启" >> "$LOG"
systemctl restart studio
sleep 3
code2=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$URL" 2>/dev/null || echo 000)
echo "$(date -Iseconds) 重启后 code=$code2" >> "$LOG"
