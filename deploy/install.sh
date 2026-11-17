#!/usr/bin/env bash
# 在 Ubuntu 22.04/24.04 上把影棚营业系统装成 systemd 服务。
#
# 用法（在服务器上执行，先把整个 studio-app 目录传上来）：
#   sudo bash deploy/install.sh /path/to/studio-app
#
# 可选环境变量：
#   DOMAIN=studio.example.com   一并配置 Caddy 自动 HTTPS
set -euo pipefail

APP_SRC="${1:?用法: sudo bash deploy/install.sh <studio-app 目录>}"
DOMAIN="${DOMAIN:-}"
DART_VERSION="${DART_VERSION:-3.14.0}"
INSTALL_DIR=/opt/studio
DATA_DIR=/var/lib/studio

[[ $EUID -eq 0 ]] || { echo "请用 sudo 运行"; exit 1; }

TIMEZONE="${TIMEZONE:-Asia/Shanghai}"

echo "== 0/8 设置时区（$TIMEZONE）=="
if command -v timedatectl >/dev/null; then
  timedatectl set-timezone "$TIMEZONE" && echo "   当前时间：$(date)"
else
  ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
  echo "   当前时间：$(date)"
fi

echo "== 1/8 建用户与目录 =="
id -u studio &>/dev/null || useradd --system --home "$INSTALL_DIR" --shell /usr/sbin/nologin studio
mkdir -p "$INSTALL_DIR" "$DATA_DIR"
chown -R studio:studio "$INSTALL_DIR" "$DATA_DIR"

echo "== 2/8 确保有 swap（小内存机器编译 Dart 必需）=="
MEM_MB=$(free -m | awk '/^Mem:/{print $2}')
# 只要系统已有任何 swap 就不要再建，否则会重复占掉几个 GB 磁盘
HAS_SWAP=$(swapon --show --noheadings | wc -l)
if [[ "$MEM_MB" -lt 2400 ]] && [[ "$HAS_SWAP" -eq 0 ]]; then
  echo "   物理内存 ${MEM_MB}MB，创建 2GB swap"
  fallocate -l 2G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=2048
  chmod 600 /swapfile
  mkswap /swapfile >/dev/null
  swapon /swapfile
  grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
else
  echo "   内存 ${MEM_MB}MB，已有 swap ${HAS_SWAP} 个，无需新建"
fi

echo "== 3/8 安装基础依赖 =="
MISSING=""
for bin in unzip curl sqlite3; do
  command -v "$bin" >/dev/null 2>&1 || MISSING="$MISSING $bin"
done
if [[ -n "$MISSING" ]]; then
  echo "   缺少:$MISSING，开始安装"
  apt-get update -y -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq$MISSING ca-certificates libsqlite3-0
else
  echo "   unzip / curl / sqlite3 都已存在"
fi
# 运行时库：Dart 的 sqlite3 包需要 libsqlite3.so.0
dpkg -s libsqlite3-0 >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y -qq libsqlite3-0

echo "== 3.5/8 安装 Dart SDK =="
ARCH=$(uname -m)
case "$ARCH" in
  x86_64) DART_ARCH=x64 ;;
  aarch64|arm64) DART_ARCH=arm64 ;;
  *) echo "不支持的架构: $ARCH"; exit 1 ;;
esac
if [[ ! -x /opt/dart-sdk/bin/dart ]]; then
  # 国内机器直连 googleapis 只有几百 KB/s，先走腾讯 flutter 镜像（约 20 MB/s），失败再回落官方源
  SDK_PATH="dart-archive/channels/${DART_VERSION}/release/latest/sdk/dartsdk-linux-${DART_ARCH}-release.zip"
  OK=0
  for BASE in "${DART_MIRROR:-https://storage.flutter-io.cn}" "https://storage.googleapis.com"; do
    echo "   下载 $BASE/$SDK_PATH"
    if curl -fsSL --retry 2 --connect-timeout 15 -o /tmp/dart.zip "$BASE/$SDK_PATH"; then
      OK=1; break
    fi
  done
  [[ "$OK" == "1" ]] || { echo "❌ Dart SDK 下载失败"; exit 1; }
  unzip -q -o /tmp/dart.zip -d /opt
  rm -f /tmp/dart.zip
fi
DART=/opt/dart-sdk/bin/dart
"$DART" --version

echo "== 4/8 编译服务端（AOT，单文件） =="
rm -rf "$INSTALL_DIR/src"
cp -r "$APP_SRC" "$INSTALL_DIR/src"
cd "$INSTALL_DIR/src/packages/server"
export HOME=/tmp/dart-home && mkdir -p "$HOME"
"$DART" pub get
# 编译到临时文件再原子替换：
# 直接覆盖正在运行的二进制会报 "Text file busy"，
# 而 mv 是原子操作，老进程继续用旧 inode，不中断服务。
"$DART" compile exe bin/server.dart -o "$INSTALL_DIR/studio-server.new"
chmod 750 "$INSTALL_DIR/studio-server.new"
mv -f "$INSTALL_DIR/studio-server.new" "$INSTALL_DIR/studio-server"

echo "== 5/8 放置资源 =="
mkdir -p "$INSTALL_DIR/docs/migrations"
cp "$APP_SRC/docs/schema.sql" "$APP_SRC/docs/seed.sql" "$INSTALL_DIR/docs/"
# 定时任务：每日备份（含图片）+ 每 5 分钟健康自检
install -m 755 "$APP_SRC/deploy/backup.sh" /usr/local/bin/studio-backup
install -m 755 "$APP_SRC/deploy/healthcheck.sh" /usr/local/bin/studio-healthcheck
install -m 755 "$APP_SRC/deploy/reset-admin-password.sh" /usr/local/bin/studio-reset-password
touch /var/log/studio-health.log
# crontab -l 在没有任何任务时返回非零，配合 set -e 会中断安装，必须吞掉
{ crontab -l 2>/dev/null | grep -v 'studio-backup\|studio-healthcheck' || true; } > /tmp/studio-cron.txt
echo '30 3 * * * /usr/local/bin/studio-backup >> /var/log/studio-backup.log 2>&1' >> /tmp/studio-cron.txt
echo '*/5 * * * * /usr/local/bin/studio-healthcheck' >> /tmp/studio-cron.txt
crontab /tmp/studio-cron.txt
rm -f /tmp/studio-cron.txt
echo "   cron: 备份 03:30 / 自检每 5 分钟"

# 图片上传目录（影棚封面等）
mkdir -p "$INSTALL_DIR/uploads"
chown -R studio:studio "$INSTALL_DIR/uploads" 2>/dev/null || true

# 前端产物（React SPA），由同一进程托管在 /app/
if [[ -d "$APP_SRC/webapp/dist" ]]; then
  rm -rf "$INSTALL_DIR/webapp"
  mkdir -p "$INSTALL_DIR/webapp"
  cp -r "$APP_SRC/webapp/dist/." "$INSTALL_DIR/webapp/"
  echo "   前端产物：$(ls "$INSTALL_DIR/webapp" | tr '\n' ' ')"
else
  echo "   ⚠️ 未找到 webapp/dist，前端将不可用（先执行 webapp 构建）"
fi

if compgen -G "$APP_SRC/docs/migrations/*.sql" > /dev/null; then
  cp "$APP_SRC"/docs/migrations/*.sql "$INSTALL_DIR/docs/migrations/"
  echo "   迁移文件：$(ls "$INSTALL_DIR/docs/migrations" | wc -l) 个"
fi
chown -R studio:studio "$INSTALL_DIR"
chmod 750 "$INSTALL_DIR/studio-server"

echo "== 6/8 注册 systemd =="
install -m 644 "$APP_SRC/deploy/studio.service" /etc/systemd/system/studio.service
systemctl daemon-reload
systemctl enable studio
# enable --now 对「已在运行」的服务不会重启，升级时一定要显式 restart
systemctl restart studio
sleep 2
systemctl is-active studio

echo "== 7/8 备份定时任务 =="
install -m 755 "$APP_SRC/deploy/backup.sh" /opt/studio/backup.sh
cat >/etc/cron.d/studio-backup <<CRON
30 3 * * * root /opt/studio/backup.sh >> /var/log/studio-backup.log 2>&1
*/10 * * * * root /opt/studio/heartbeat.sh >> /dev/null 2>&1
CRON
install -m 755 "$APP_SRC/deploy/heartbeat.sh" /opt/studio/heartbeat.sh

if [[ -n "$DOMAIN" ]]; then
  echo "== 8/8 配置 Caddy HTTPS ($DOMAIN) =="
  if ! command -v caddy &>/dev/null; then
    apt-get update -y && apt-get install -y debian-keyring debian-archive-keyring apt-transport-https curl gnupg
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
    apt-get update -y && apt-get install -y caddy
  fi
  sed "s/studio\.example\.com/$DOMAIN/" "$APP_SRC/deploy/Caddyfile" > /etc/caddy/Caddyfile
  systemctl reload caddy || systemctl restart caddy
else
  echo "== 8/8 跳过 HTTPS（未指定 DOMAIN）=="
  echo "   ⚠️ 没有 HTTPS 就不要直接暴露到公网，先只用 SSH 隧道访问："
  echo "   ssh -L 8080:127.0.0.1:8080 user@服务器"
fi

echo
echo "完成。"
echo "  状态： systemctl status studio"
echo "  日志： journalctl -u studio -f"
echo "  数据： $DATA_DIR/studio.db"
echo
echo "首次打开会要求设置管理员密码。"
