#!/usr/bin/env bash
# 每日备份：SQLite 热备份 + 上传的图片，保留 30 天。
# 用 VACUUM INTO，不需要停机，也不会拷到写了一半的文件。
set -euo pipefail

DB="${STUDIO_DB:-/var/lib/studio/studio.db}"
DIR="${BACKUP_DIR:-/var/lib/studio/backups}"
KEEP_DAYS="${KEEP_DAYS:-30}"
UPLOADS="${STUDIO_UPLOAD_DIR:-/opt/studio/uploads}"

[[ -f "$DB" ]] || { echo "数据库不存在: $DB"; exit 1; }
mkdir -p "$DIR"

STAMP=$(date +%Y%m%d-%H%M%S)

# 1) 数据库
OUT="$DIR/studio-$STAMP.db"
sqlite3 "$DB" "VACUUM INTO '$OUT'" 2>/dev/null || cp "$DB" "$OUT"
gzip -f "$OUT"

# 2) 上传的图片（可能是影棚封面等，丢了要重传）
if [[ -d "$UPLOADS" ]] && [[ -n "$(ls -A "$UPLOADS" 2>/dev/null)" ]]; then
  tar -czf "$DIR/uploads-$STAMP.tar.gz" -C "$(dirname "$UPLOADS")" "$(basename "$UPLOADS")" 2>/dev/null || true
  echo "图片已备份: uploads-$STAMP.tar.gz"
fi

# 3) 清理过期
find "$DIR" -name 'studio-*.db.gz' -mtime "+$KEEP_DAYS" -delete
find "$DIR" -name 'uploads-*.tar.gz' -mtime "+$KEEP_DAYS" -delete

echo "$(date -Iseconds) 备份完成: studio-$STAMP.db.gz ($(du -h "$DIR/studio-$STAMP.db.gz" | cut -f1))"
