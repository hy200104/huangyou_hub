#!/usr/bin/env bash
# 防止 OCI 把实例判定为「空闲」而回收。
# crontab: */10 * * * * /opt/studio/heartbeat.sh
set -euo pipefail
PORT="${PORT:-8080}"

# 1) 打一次本地请求（产生少量网络流量）
curl -s -o /dev/null --max-time 5 "http://127.0.0.1:${PORT}/login" || true

# 2) 占用一点 CPU（几十毫秒级，不会影响营业）
python3 - <<'PY' 2>/dev/null || true
import time
t = time.time()
x = 0
while time.time() - t < 0.2:
    x += 1
PY
