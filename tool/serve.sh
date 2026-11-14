#!/usr/bin/env bash
# 启动本地服务（浏览器界面）。数据存在 data/studio.db。
set -euo pipefail

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export HOME="$BASE/.home"
export PUB_CACHE="$BASE/.home/.pub-cache"
export STUDIO_DB="${STUDIO_DB:-$BASE/data/studio.db}"
export STUDIO_DOCS_DIR="$BASE/docs"
export PORT="${PORT:-8080}"

mkdir -p "$(dirname "$STUDIO_DB")"
cd "$BASE/packages/server"

echo "数据库：$STUDIO_DB"
echo "首访会被自动建表 + 灌入示例影棚/套餐/充值档次"
echo

exec "$BASE/.toolchain/dart-sdk/bin/dart" run bin/server.dart
