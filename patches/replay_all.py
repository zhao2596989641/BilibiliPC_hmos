#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""replay_all.py — 从上游 pristine asar 全量重放 manifest.replay_order 并校验最终摘要。

用法：
  python3 patches/replay_all.py [--manifest path] [asar path] [--write]
缺省：manifest = vendor/asar/v1.21.2-1/manifest.json；asar = web_engine/.../app.asar。
行为（fix T1）：
  - 先校验当前 asar sha256 == manifest.local_build.upstream_sha256（必须是 pristine），
    否则拒绝（报错退出），避免在已打补丁的 asar 上重复注入/半途落盘。
  - 在内存里按 replay_order 逐个应用补丁（支持 replace/append/prepend/ops）；
    任一锚点不符即报错退出（不写盘）。
  - 校验结果 sha256 == manifest.local_build.result.sha256；带 --write 才原子替换（先备份到 /tmp）。
"""
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import patch_asar as pa  # noqa: E402
import apply_patch as ap  # noqa: E402


def main():
    args = sys.argv[1:]
    manifest = os.path.join(ROOT, 'vendor/asar/v1.21.2-1/manifest.json')
    asar = os.path.join(ROOT, 'web_engine/src/main/resources/resfile/resources/app.asar')
    write = '--write' in args
    rest = [a for a in args if a != '--write']
    i = 0
    while i < len(rest):
        if rest[i] == '--manifest' and i + 1 < len(rest):
            manifest = rest[i + 1]; i += 2
        else:
            asar = rest[i]; i += 1
    m = json.load(open(manifest, encoding='utf-8'))
    lb = m['local_build']
    raw, header, ds = pa.parse_asar(asar)
    sha = hashlib.sha256(raw).hexdigest()
    if sha != lb['upstream_sha256']:
        print('ERROR: asar is not pristine (sha256=%s, expect upstream=%s).' % (sha, lb['upstream_sha256']))
        print('       fetch upstream first (scripts/fetch-asar.sh) or use a pristine copy.')
        return 1
    texts = {}
    inners = set()
    specs = []
    for pdir in lb['replay_order']:
        full = os.path.join(ROOT, pdir)
        spec = ap.load_patch(full)
        specs.append((pdir, spec))
        inners.add(spec['inner'])
    for inner in inners:
        node = pa.node_get(header, inner)
        off, size = int(node['offset']), node['size']
        texts[inner] = raw[ds + off: ds + off + size].decode('utf-8')
    applied = 0
    skipped = 0
    for pdir, spec in specs:
        inner = spec['inner']
        try:
            new_text, did = ap.apply_spec_to_text(texts[inner], spec)
        except ValueError as e:
            print('ERROR: %s: %s' % (pdir, e))
            return 1
        if did:
            applied += 1
            texts[inner] = new_text
        else:
            skipped += 1
    ordered = pa.collect_files(header)
    data_map = {}
    for path, n in ordered:
        off, size = int(n['offset']), n['size']
        key = path.lstrip('/')
        if key in texts:
            data_map[path] = texts[key].encode('utf-8')
        else:
            data_map[path] = raw[ds + off: ds + off + size]
    new_raw = pa.build_asar(header, ordered, data_map)
    new_sha = hashlib.sha256(new_raw).hexdigest()
    print('replayed %d applied, %d skipped; size=%d sha256=%s' % (applied, skipped, len(new_raw), new_sha))
    if new_sha != lb['result']['sha256']:
        print('ERROR: result sha256 mismatch (expect %s)' % lb['result']['sha256'])
        return 1
    print('RESULT: PASS (matches manifest.local_build.result.sha256)')
    if write:
        tmp = pa.make_tmp_path(asar)
        try:
            open(tmp, 'wb').write(new_raw)
            pa.backup_and_replace(asar, tmp, hashlib.md5(raw).hexdigest())
        finally:
            if os.path.exists(tmp):
                os.remove(tmp)
        print('written:', asar)
    return 0


if __name__ == '__main__':
    sys.exit(main())
