#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""verify_asar.py — 校验 resfile 里的 app.asar 与 manifest 一致（只读）。

用法：python3 scripts/verify_asar.py [--manifest vendor/asar/v1.21.2-1/manifest.json] [--baseline]
  - 默认对照 manifest 的 local_build.result（打补丁后的当前构建）；没有 local_build.result 时退回 m['asar']。
  - --baseline 对照上游 pristine（m['asar']，需要一份未打补丁的 asar）。
r74 起校验（fix T3）：size + sha256 + md5、文件数、必需路径、companions、files_changed_vs_upstream 的
  size/upstream_size/delta、extension_patches 的文件 size/sha256、patches 与 replay_order 一致性。
退出码：0 通过；1 不一致；2 解析失败。
"""
import argparse
import hashlib
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import patch_asar as pa  # noqa: E402


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def lookup(header, inner):
    node = header
    for part in inner.split('/'):
        node = node['files'][part]
    return node


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--manifest', default=os.path.join(ROOT, 'vendor/asar/v1.21.2-1/manifest.json'))
    ap.add_argument('--baseline', action='store_true', help='对照上游 pristine（m["asar"]）而不是 local_build.result')
    args = ap.parse_args()
    m = json.load(open(args.manifest, encoding='utf-8'))
    lb = m.get('local_build', {})
    if args.baseline or not lb.get('result'):
        expect = m['asar']
        base_name = 'upstream(pristine)'
    else:
        expect = lb['result']
        base_name = 'local_build.result'
    asar = os.path.join(ROOT, expect['path'])
    ok = True
    size = os.path.getsize(asar)
    sha = sha256_file(asar)
    print('asar:', asar)
    print('  base  :', base_name)
    print('  size  :', size, 'OK' if size == expect['size'] else 'MISMATCH expected %d' % expect['size'])
    ok = ok and size == expect['size']
    print('  sha256:', sha, 'OK' if sha == expect['sha256'] else 'MISMATCH expected %s' % expect['sha256'])
    ok = ok and sha == expect['sha256']
    try:
        raw, header, data_start = pa.parse_asar(asar)
        md5 = hashlib.md5(raw).hexdigest()
        if 'md5' in expect:
            print('  md5   :', md5, 'OK' if md5 == expect['md5'] else 'MISMATCH expected %s' % expect['md5'])
            ok = ok and md5 == expect['md5']
        files = pa.collect_files(header)
        n = len(files)
        print('  files :', n, 'OK' if n == m['asar']['files'] else 'MISMATCH expected %d' % m['asar']['files'])
        ok = ok and n == m['asar']['files']
        pkg = lookup(header, 'package.json')
        off, sz = int(pkg['offset']), pkg['size']
        pkg_json = json.loads(raw[data_start + off:data_start + off + sz].decode('utf-8'))
        print('  version:', pkg_json.get('version'))
        for required in ['index.js', 'main/app.js', 'render/index.html']:
            try:
                lookup(header, required)
                print('  has', required)
            except KeyError:
                print('  MISSING', required)
                ok = False
        nodes = [p for p, _ in files if p.endswith('.node')]
        print('  .node files:', len(nodes))
    except Exception as e:
        print('  parse failed:', e)
        ok = False
    for c in m.get('runtime_companions', []):
        p = os.path.join(ROOT, c['path'])
        exists = os.path.exists(p)
        print('  companion', c['path'], 'OK' if exists else 'MISSING')
        ok = ok and exists
    if not args.baseline and lb.get('result'):
        # files_changed_vs_upstream: size / upstream_size / delta 自洽
        try:
            for f in lb['result'].get('files_changed_vs_upstream', []):
                node = lookup(header, f['file'])
                actual = int(node['size'])
                good_size = actual == f.get('size')
                good_delta = True
                if 'upstream_size' in f:
                    good_delta = (actual - f['upstream_size']) == f.get('delta')
                print('  changed', f['file'], 'size=%d' % actual,
                      'OK' if (good_size and good_delta) else 'MISMATCH',
                      '(delta=%s)' % f.get('delta'))
                ok = ok and good_size and good_delta
        except Exception as e:
            print('  files_changed check failed:', e)
            ok = False
        # 扩展补丁目标文件（extensions/bilibili/page.js 等）size/sha256
        for e in lb.get('extension_patches') or []:
            if not isinstance(e, dict):
                print('  extension_patches legacy entry (not verified):', str(e)[:80])
                continue
            fp = os.path.join(ROOT, e.get('file', ''))
            if not os.path.exists(fp):
                print('  extension MISSING', e.get('file'))
                ok = False
                continue
            fsize = os.path.getsize(fp)
            fsha = sha256_file(fp)
            good = (fsize == e.get('size') and fsha == e.get('sha256'))
            print('  extension', e.get('file'), 'size=%d' % fsize, 'OK' if good else 'MISMATCH')
            ok = ok and good
        # patches 与 replay_order 一致
        names = set(p.split(' (')[0].strip() for p in lb.get('patches', []))
        ro = set(lb.get('replay_order', []))
        if names != ro:
            print('  patches/replay_order MISMATCH: only_patches=%s only_replay=%s' %
                  (sorted(names - ro), sorted(ro - names)))
            ok = False
        else:
            print('  replay_order: %d patches OK' % len(ro))
    print('RESULT:', 'PASS' if ok else 'FAIL')
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
