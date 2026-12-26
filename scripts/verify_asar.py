#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""verify_asar.py — 校验 resfile 里的 app.asar 与 manifest 一致（只读）。

用法：python3 scripts/verify_asar.py [--manifest vendor/asar/v1.21.2-1/manifest.json] [--baseline]
  - 默认对照 manifest 的 local_build.result（打补丁后的当前构建）；没有 local_build.result 时退回 m['asar']。
  - --baseline 对照上游 pristine（m['asar']，需要一份未打补丁的 asar）。
退出码：0 通过；1 不一致；2 解析失败。
"""
import argparse, hashlib, json, os, struct, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()

def parse_asar(path):
    """asar: [0:4]=4, [4:8]=header_buf_len, [8:12]=payload, [12:16]=json_len, [16:16+json_len]=JSON, pad 到 4 对齐, data。
    数据区起点 = 8 + header_buf_len（= 16 + json_len + pad）；fix(tools t-h1, 2026-12-25): 原来写 16+json_len，少算对齐。"""
    raw = open(path, 'rb').read()
    header_buf_len = struct.unpack('<I', raw[4:8])[0]
    json_len = struct.unpack('<I', raw[12:16])[0]
    header = json.loads(raw[16:16 + json_len].decode('utf-8'))
    data_start = 8 + header_buf_len
    return raw, header, data_start

def count_files(node):
    n = 0
    for k, v in node.get('files', {}).items():
        if 'files' in v:
            n += count_files(v)
        else:
            n += 1
    return n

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
    if args.baseline or not m.get('local_build', {}).get('result'):
        expect = m['asar']
        base_name = 'upstream(pristine)'
    else:
        expect = m['local_build']['result']
        base_name = 'local_build.result'
    res = os.path.join(ROOT, 'web_engine/src/main/resources/resfile/resources')
    asar = os.path.join(ROOT, expect['path'])
    ok = True
    size = os.path.getsize(asar)
    sha = sha256_file(asar)
    print('asar:', asar)
    print('  base  :', base_name)
    print('  size  :', size, 'OK' if size == expect['size'] else 'MISMATCH expected %d' % expect['size'])
    print('  sha256:', sha, 'OK' if sha == expect['sha256'] else 'MISMATCH expected %s' % expect['sha256'])
    ok = ok and size == expect['size'] and sha == expect['sha256']
    try:
        raw, header, data_start = parse_asar(asar)
        n = count_files(header)
        print('  files :', n, 'OK' if n == m['asar']['files'] else 'MISMATCH expected %d' % m['asar']['files'])
        ok = ok and n == m['asar']['files']
        pkg = lookup(header, 'package.json')
        off, sz = int(pkg['offset']), int(pkg['size'])
        pkg_json = json.loads(raw[data_start + off:data_start + off + sz].decode('utf-8'))
        print('  version:', pkg_json.get('version'))
        for required in ['index.js', 'main/app.js', 'render/index.html']:
            try:
                lookup(header, required)
                print('  has', required)
            except KeyError:
                print('  MISSING', required)
                ok = False
        nodes = []
        def walk(node, prefix=''):
            for k, v in node.get('files', {}).items():
                p = prefix + k
                if 'files' in v:
                    walk(v, p + '/')
                elif p.endswith('.node'):
                    nodes.append(p)
        walk(header)
        print('  .node files:', len(nodes))
    except Exception as e:
        print('  parse failed:', e)
        ok = False
    for c in m.get('runtime_companions', []):
        p = os.path.join(ROOT, c['path'])
        exists = os.path.exists(p)
        print('  companion', c['path'], 'OK' if exists else 'MISSING')
        ok = ok and exists
    print('RESULT:', 'PASS' if ok else 'FAIL')
    return 0 if ok else 1

if __name__ == '__main__':
    sys.exit(main())
