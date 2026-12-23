#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""apply.py — 应用 bili_PC fix(window-replace v1) 到 app.asar（幂等）。

用法：python3 patches/fixes/2026-12-23-window-replace-reload/apply.py [app.asar 路径]
默认目标：web_engine/src/main/resources/resfile/resources/app.asar
效果：把 main/app.js 的 WindowService.replaceWindowUrl 中
      `U["loadURL"](V)` 改为：同 URL（getURL() === V）时 `U["reload"]()`，否则仍 loadURL。
原因：CPF v40/OHOS 下 webContents.loadURL(同 URL，含 hash) 不触发重载 → 登录成功后
      主窗口状态不刷新（详见 README.md）。
注意：本脚本只打 main/app.js；诊断 preload（patches/diag/...）另用 tools/patch_asar.py 打。
"""
import hashlib
import os
import random
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import patch_asar as pa  # noqa: E402

OLD = open(os.path.join(HERE, 'old.txt'), encoding='utf-8').read()
NEW = open(os.path.join(HERE, 'new.txt'), encoding='utf-8').read()


def main():
    asar = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        ROOT, 'web_engine/src/main/resources/resfile/resources/app.asar')
    raw, header, ds = pa.parse_asar(asar)
    node = pa.node_get(header, 'main/app.js')
    off, size = int(node['offset']), node['size']
    data = raw[ds + off: ds + off + size]
    text = data.decode('utf-8')
    if NEW in text:
        print('already applied (main/app.js has fix) ->', asar)
        return 0
    if text.count(OLD) != 1:
        print('ERROR: anchor not found exactly once (count=%d)' % text.count(OLD))
        return 1
    new_data = text.replace(OLD, NEW, 1).encode('utf-8')
    ordered = pa.collect_files(header)
    data_map = {}
    orig = {}
    for path, n in ordered:
        o, s = int(n['offset']), n['size']
        orig[path] = raw[ds + o: ds + o + s]
        data_map[path] = new_data if path == '/main/app.js' else orig[path]
    new_raw = pa.build_asar(header, ordered, data_map)
    tmp = asar + '.tmp-apply'
    with open(tmp, 'wb') as f:
        f.write(new_raw)
    chk_raw, chk_h, chk_ds = pa.parse_asar(tmp)
    tn = pa.node_get(chk_h, 'main/app.js')
    got = chk_raw[chk_ds + int(tn['offset']): chk_ds + int(tn['offset']) + tn['size']]
    ok = got == new_data
    # 抽查 3 个未改文件
    others = [(p, n) for p, n in pa.collect_files(chk_h) if p != '/main/app.js']
    for p, n in random.sample(others, min(3, len(others))):
        c = chk_raw[chk_ds + int(n['offset']): chk_ds + int(n['offset']) + n['size']]
        if c != orig[p]:
            ok = False
            print('sample mismatch', p)
    if not ok:
        os.remove(tmp)
        print('verify failed, asar untouched')
        return 1
    bak = asar + '.bak-' + hashlib.md5(raw).hexdigest()[:8]
    if not os.path.exists(bak):
        shutil.copy2(asar, bak)
    os.replace(tmp, asar)
    print('applied. new md5 =', hashlib.md5(new_raw).hexdigest(), '| backup =', bak)
    print('REMINDER: move/delete %s (must not stay in resfile; it would be packed into HAP)' % bak)
    return 0


if __name__ == '__main__':
    sys.exit(main())
