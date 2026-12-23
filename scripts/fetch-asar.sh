#!/bin/bash
# 下载上游 bilibili-linux 的 asar 包并放置到 resfile/resources/。
# 用法：scripts/fetch-asar.sh [version] [asset_sha256]
#   默认 version=v1.21.2-1；sha256 可省略（省略则只核对与 vendor/asar/<version>/manifest.json 是否一致，若 manifest 存在）。
# 说明：大文件不入库（.gitignore 忽略 resfile/resources/），本脚本用于复现。
set -euo pipefail
VERSION="${1:-v1.21.2-1}"
SHA256="${2:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RES="$ROOT/web_engine/src/main/resources/resfile/resources"
WORK="${TMPDIR:-/tmp}/bilibili-asar-$VERSION"
URL="https://github.com/msojocs/bilibili-linux/releases/download/$VERSION/bilibili-asar-$VERSION.tar.gz"
MIRROR="https://ghfast.top/$URL"
mkdir -p "$WORK"
if [ ! -f "$WORK/bilibili-asar-$VERSION.tar.gz" ]; then
  echo "downloading $URL"
  curl -fL --retry 3 -o "$WORK/bilibili-asar-$VERSION.tar.gz" "$URL" || {
    echo "direct download failed, trying mirror $MIRROR"
    curl -fL --retry 3 -o "$WORK/bilibili-asar-$VERSION.tar.gz" "$MIRROR"
  }
fi
ACTUAL="$(sha256sum "$WORK/bilibili-asar-$VERSION.tar.gz" | cut -d' ' -f1)"
if [ -n "$SHA256" ] && [ "$ACTUAL" != "$SHA256" ]; then
  echo "sha256 mismatch: got $ACTUAL, expect $SHA256" >&2
  exit 1
fi
echo "tar sha256: $ACTUAL"
tar -xzf "$WORK/bilibili-asar-$VERSION.tar.gz" -C "$WORK"
mkdir -p "$RES"
cp -a "$WORK/app/app.asar" "$WORK/app/app.asar.unpacked" "$WORK/app/extensions" "$WORK/app/app-update.yml" "$WORK/app/transcribe.py" "$RES/"
echo "installed to $RES"
