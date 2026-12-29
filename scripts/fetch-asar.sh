#!/bin/bash
# 下载上游 bilibili-linux 的 asar 包并放置到 resfile/resources/。
# 用法：scripts/fetch-asar.sh [version] [asset_sha256]
#   默认 version=v1.21.2-1；第 2 参数 asset_sha256 可省略：
#   - 给了：只核对下载的 tar.gz 的 sha256；
#   - 省略且 vendor/asar/<version>/manifest.json 存在：默认核对 tar.gz 的 asset_sha256 与解包后 app.asar 的 asar.sha256（fix(T-M5)）。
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
MANIFEST="$ROOT/vendor/asar/$VERSION/manifest.json"
if [ -z "$SHA256" ] && [ -f "$MANIFEST" ]; then
  # fix(T-M5, 2026-12-26 / r37): 默认按 manifest 校验 tar 与解包后的 app.asar（原来省略参数只 echo、不校验）
  EXPECT_TAR="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1],encoding="utf-8")).get("asset_sha256",""))' "$MANIFEST")"
  EXPECT_ASAR="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1],encoding="utf-8")).get("asar",{}).get("sha256",""))' "$MANIFEST")"
  if [ -n "$EXPECT_TAR" ] && [ "$ACTUAL" != "$EXPECT_TAR" ]; then
    echo "manifest asset_sha256 mismatch: got $ACTUAL, expect $EXPECT_TAR" >&2
    exit 1
  fi
  ASAR_ACTUAL="$(sha256sum "$WORK/app/app.asar" | cut -d' ' -f1)"
  if [ -n "$EXPECT_ASAR" ] && [ "$ASAR_ACTUAL" != "$EXPECT_ASAR" ]; then
    echo "manifest asar.sha256 mismatch: got $ASAR_ACTUAL, expect $EXPECT_ASAR" >&2
    exit 1
  fi
  echo "manifest verify ok (tar + app.asar)"
fi
mkdir -p "$RES"
cp -a "$WORK/app/app.asar" "$WORK/app/app.asar.unpacked" "$WORK/app/extensions" "$WORK/app/app-update.yml" "$WORK/app/transcribe.py" "$RES/"
echo "installed to $RES"

# fix(r74 / T3): 上游 extensions 覆盖后按 manifest.local_build.extension_patches 自动重放扩展补丁
if [ -f "$MANIFEST" ]; then
  python3 - "$MANIFEST" "$ROOT" <<'PY'
import json, os, subprocess, sys
manifest, root = sys.argv[1], sys.argv[2]
m = json.load(open(manifest, encoding='utf-8'))
for e in (m.get('local_build') or {}).get('extension_patches') or []:
    d = e.get('dir') if isinstance(e, dict) else str(e).split(' (')[0].strip()
    if not d:
        continue
    print('apply extension patch:', d)
    rc = subprocess.call([sys.executable, os.path.join(root, 'patches/apply_extension_patch.py'), d], cwd=root)
    if rc != 0:
        sys.exit('ERROR: extension patch failed: ' + d)
PY
fi
echo "installed to $RES"
