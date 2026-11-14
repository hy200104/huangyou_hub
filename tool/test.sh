#!/usr/bin/env bash
# 一键跑全部测试。Dart SDK 装在工作区内，不需要系统权限。
set -euo pipefail

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export HOME="$BASE/.home"
export PUB_CACHE="$BASE/.home/.pub-cache"
DART="$BASE/.toolchain/dart-sdk/bin/dart"

if [[ ! -x "$DART" ]]; then
  echo "找不到 Dart SDK：$DART"
  echo "重新安装："
  echo "  mkdir -p $BASE/.toolchain && cd $BASE/.toolchain"
  echo "  curl -L -o dart.zip https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-macos-$(uname -m | sed 's/x86_64/x64/')-release.zip"
  echo "  unzip -q dart.zip && rm dart.zip"
  exit 1
fi

mkdir -p "$HOME"
echo "Dart: $("$DART" --version)"
echo

for pkg in domain data_local server; do
  echo "───── packages/$pkg ─────"
  cd "$BASE/packages/$pkg"
  [[ -d .dart_tool ]] || "$DART" pub get >/dev/null
  "$DART" analyze
  "$DART" test
  echo
done

echo "✅ 全部通过"
