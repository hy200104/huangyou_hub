#!/usr/bin/env bash
# 把服务器上的最新数据库备份拉到本地（异地留一份，防止服务器被回收后数据全丢）
#
#   ./deploy/pull-backup.sh root@171.80.8.181
#
# 备份含真实客户数据，落在 backups-local/（已在 .gitignore 里排除，不会进仓库）
set -uo pipefail

TARGET="${1:-}"
[[ -z "$TARGET" ]] && { echo "用法: ./deploy/pull-backup.sh root@IP"; exit 1; }

BASE="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$BASE/backups-local"
mkdir -p "$DEST"

LATEST=$(ssh "$TARGET" 'ls -t /var/lib/studio/backups/*.db.gz 2>/dev/null | head -1')
if [[ -z "$LATEST" ]]; then
  echo "服务器上还没有备份文件"
  exit 1
fi

scp "$TARGET:$LATEST" "$DEST/" >/dev/null 2>&1 && \
  echo "已下载: $(basename "$LATEST") → backups-local/（本地共 $(ls -1 "$DEST" | wc -l | tr -d ' ') 份）" || \
  { echo "下载失败"; exit 1; }

# 本地只留最近 30 份
ls -t "$DEST"/*.db.gz 2>/dev/null | tail -n +31 | xargs -r rm -f
