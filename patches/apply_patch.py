#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""apply_patch.py — 通用 asar 文本补丁应用器（幂等）。

用法：
  python3 patches/apply_patch.py <补丁目录> [app.asar 路径]
补丁目录需包含：
  patch.json:
    replace 模式（默认，省略 mode）:
      {"inner": "main/app.js", "old": "old.txt", "new": "new.txt", "desc": "..."}
    append 模式:
      {"mode": "append", "inner": "main/assets/bili-preload.js", "new": "new.txt", "desc": "..."}
    prepend 模式:
      {"mode": "prepend", "inner": "main/assets/bili-preload.js", "new": "new.txt", "desc": "..."}
  old.txt   ：要替换的原文（仅 replace 模式；必须恰好出现 1 次；append/prepend 模式可不存在）
  new.txt   ：replace=替换后的文本 / append=按 UTF-8 字节追加到 inner 末尾 / prepend=前置到 inner 开头
默认 asar：web_engine/src/main/resources/resfile/resources/app.asar
已打过（new 已在文件中）→ 提示并正常退出（幂等）。
成功后会在 asar 同目录生成 `<asar>.bak-<md5前8>` 备份：**必须立即移出 resfile**（否则会被打进 HAP）。
"""
import hashlib
import json
import os
import random
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import patch_asar as pa  # noqa: E402


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    pdir = sys.argv[1]
    if not os.path.isabs(pdir) and not os.path.isdir(pdir):
        pdir = os.path.join(ROOT, pdir)
    asar = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        ROOT, 'web_engine/src/main/resources/resfile/resources/app.asar')
    meta = json.load(open(os.path.join(pdir, 'patch.json'), encoding='utf-8'))
    mode = meta.get('mode', 'replace')
    if mode not in ('replace', 'append', 'prepend'):
        print('ERROR: unsupported mode=%r (need replace/append/prepend)' % (mode,))
        return 1
    inner = meta['inner']
    new = open(os.path.join(pdir, meta.get('new', 'new.txt')), encoding='utf-8').read()
    raw, header, ds = pa.parse_asar(asar)
    node = pa.node_get(header, inner)
    off, size = int(node['offset']), node['size']
    data = raw[ds + off: ds + off + size]
    text = data.decode('utf-8')
    if new in text:
        print('already applied (%s) -> %s' % (inner, asar))
        return 0
    if mode == 'append':
        # append：new 文本按 UTF-8 字节追加到 inner 文件末尾（old.txt 不参与）。
        new_data = data + new.encode('utf-8')
    elif mode == 'prepend':
        # prepend：new 文本按 UTF-8 字节前置到 inner 文件开头（old.txt 不参与）。
        # 用于必须在原文件执行前生效的 hook（如 contextBridge.exposeInMainWorld 包装）。
        new_data = new.encode('utf-8') + data
    else:
        old = open(os.path.join(pdir, meta.get('old', 'old.txt')), encoding='utf-8').read()
        c = text.count(old)
        if c != 1:
            print('ERROR: anchor count=%d (need 1) in %s' % (c, inner))
            if c == 0 and old in new:
                print('  hint: 该补丁 old 是 new 的子串（old⊂new）：若 asar 里已套过旧版 new，'
                      '直接改 new 会 anchor=0 —— 先确认 patch 版本/回滚旧 new 再重放。')
            return 1
        new_data = text.replace(old, new, 1).encode('utf-8')
    ordered = pa.collect_files(header)
    data_map = {}
    orig = {}
    target = '/' + inner.strip('/')
    for path, n in ordered:
        o, s = int(n['offset']), n['size']
        orig[path] = raw[ds + o: ds + o + s]
        data_map[path] = new_data if path == target else orig[path]
    new_raw = pa.build_asar(header, ordered, data_map)
    tmp = asar + '.tmp-apply'
    open(tmp, 'wb').write(new_raw)
    chk_raw, chk_h, chk_ds = pa.parse_asar(tmp)
    tn = pa.node_get(chk_h, inner)
    got = chk_raw[chk_ds + int(tn['offset']): chk_ds + int(tn['offset']) + tn['size']]
    ok = got == new_data
    others = [(p, n) for p, n in pa.collect_files(chk_h) if p != target]
    for p, n in random.sample(others, min(3, len(others))):
        c2 = chk_raw[chk_ds + int(n['offset']): chk_ds + int(n['offset']) + n['size']]
        if c2 != orig[p]:
            ok = False
            print('sample mismatch', p)
    if not ok:
        os.remove(tmp)
        print('verify failed, asar untouched')
        return 1
    # fix(apply-patch v2, 2026-12-25): 备份默认写到 /tmp/bpc-backups（可用环境变量 BPC_BACKUP_DIR 改），
    # 不再落在 resfile/resources/ 里（忘移就会把 79MB 的 .bak 打进 HAP）。
    bak_dir = os.environ.get('BPC_BACKUP_DIR', '/tmp/bpc-backups')
    try:
        os.makedirs(bak_dir, exist_ok=True)
    except Exception:
        bak_dir = os.path.dirname(asar)
    bak = os.path.join(bak_dir, os.path.basename(asar) + '.bak-' + hashlib.md5(raw).hexdigest()[:8])
    if not os.path.exists(bak):
        shutil.copy2(asar, bak)
    os.replace(tmp, asar)
    print('applied %s -> %s' % (inner, asar))
    print('  new md5=%s sha256=%s size=%d' % (hashlib.md5(new_raw).hexdigest(), hashlib.sha256(new_raw).hexdigest(), len(new_raw)))
    print('  backup=%s' % bak)
    return 0


if __name__ == '__main__':
    sys.exit(main())
