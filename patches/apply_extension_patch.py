#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""apply_extension_patch.py — 对 resfile 下的扩展文本文件（extensions/bilibili/page.js 等，非 asar）打补丁（幂等）。

用法：python3 patches/apply_extension_patch.py <补丁目录> [目标文件覆盖]
补丁目录 patch.json:
  {"file": "web_engine/.../extensions/bilibili/page.js", "old": "old.txt", "new": "new.txt", "desc": "..."}
注意：extensions 目录来自上游 app 包（.gitignore 忽略、不入库），fetch-asar.sh 重装后需按 manifest
local_build.extension_patches 重新运行本脚本；本脚本不创建备份（原文件可由上游包重新获得）。
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    pdir = sys.argv[1]
    if not os.path.isabs(pdir) and not os.path.isdir(pdir):
        pdir = os.path.join(ROOT, pdir)
    meta = json.load(open(os.path.join(pdir, 'patch.json'), encoding='utf-8'))
    target = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, meta['file'])
    new = open(os.path.join(pdir, meta.get('new', 'new.txt')), encoding='utf-8').read()
    old = open(os.path.join(pdir, meta.get('old', 'old.txt')), encoding='utf-8').read()
    txt = open(target, encoding='utf-8').read()
    if new in txt:
        print('already applied -> ' + target)
        return 0
    c = txt.count(old)
    if c != 1:
        print('ERROR: anchor count=%d (need 1) in %s' % (c, target))
        return 1
    out = txt.replace(old, new, 1)
    # fix(r74 / T5): 临时文件 + 读回校验 + os.replace 原子替换，避免中途失败把 8.5MB page.js 截断。
    tmp = target + '.tmp-' + str(os.getpid())
    try:
        with open(tmp, 'w', encoding='utf-8') as f:
            f.write(out)
        back = open(tmp, encoding='utf-8').read()
        if back != out:
            print('ERROR: verify failed after temp write -> ' + target)
            return 1
        os.replace(tmp, target)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)
    print('applied %s -> %s (%d B)' % (pdir, target, len(out.encode('utf-8'))))
    return 0


if __name__ == '__main__':
    sys.exit(main())
