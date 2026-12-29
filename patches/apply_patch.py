#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""apply_patch.py — 单个 asar 文本补丁应用器（支持 replace / append / prepend / ops 多段 replace）。

用法：
  python3 patches/apply_patch.py <补丁目录> [app.asar 路径]
补丁目录需包含 patch.json：
  replace（默认，省略 mode）:
    {"inner": "main/app.js", "old": "old.txt", "new": "new.txt", "desc": "..."}
  append/prepend:
    {"mode": "append", "inner": "main/assets/bili-preload.js", "new": "new.txt", "desc": "..."}
    可选 "marker": "唯一标记文本"（用于识别“已应用但被后续补丁改写”）
  ops（多段 replace，一个补丁里做多处独立替换）:
    {"inner": "...", "ops": [{"old": "o1.txt", "new": "n1.txt"}, ...], "desc": "..."}

行为/边界（fix T1/T5 / r74）：
  - 幂等仅针对单个补丁：new 已在文件中 → 跳过。
  - append/prepend 若 marker（缺省取 new 首行，长度 ≥ 12）已在文本中、但整段 new 不在 →
    说明该补丁已被后续补丁改写；报错并提示用 patches/replay_all.py 从 pristine 重放，不重复注入。
  - 对已打补丁的 asar 追加新修改：新建补丁目录（old/new 取当前文本），在 manifest.replay_order 追加；
    不要直接重跑旧补丁。全量重放用 patches/replay_all.py（要求当前 asar == 上游 pristine）。
  - 备份默认 /tmp/bpc-backups（BPC_BACKUP_DIR 可改）；临时文件默认项目根 .bpc-tmp/（BPC_TMP_DIR 可改，
    与 asar 同文件系统以支持原子 os.replace；不在 resfile 下，避免中断残留 79MB 临时文件被构建打包）。
"""
import hashlib
import json
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import patch_asar as pa  # noqa: E402


def _read(pdir, name):
    return open(os.path.join(pdir, name), encoding='utf-8').read()


def load_patch(pdir):
    meta = json.load(open(os.path.join(pdir, 'patch.json'), encoding='utf-8'))
    inner = meta['inner']
    desc = meta.get('desc', '')
    if 'ops' in meta:
        ops = []
        for o in meta['ops']:
            ops.append((_read(pdir, o.get('old', 'old.txt')), _read(pdir, o.get('new', 'new.txt'))))
        return {'meta': meta, 'inner': inner, 'desc': desc, 'mode': 'ops', 'ops': ops}
    new = _read(pdir, meta.get('new', 'new.txt'))
    mode = meta.get('mode', 'replace')
    if mode not in ('replace', 'append', 'prepend'):
        raise ValueError('unsupported mode=%r (need replace/append/prepend/ops)' % (mode,))
    if mode in ('append', 'prepend'):
        return {'meta': meta, 'inner': inner, 'desc': desc, 'mode': mode, 'new': new,
                'marker': meta.get('marker')}
    old = _read(pdir, meta.get('old', 'old.txt'))
    return {'meta': meta, 'inner': inner, 'desc': desc, 'mode': 'replace', 'old': old, 'new': new}


def apply_spec_to_text(text, spec):
    """把补丁 spec 应用到 text。返回 (new_text, applied)。已应用返回 (text, False)；锚点失败抛 ValueError。"""
    mode = spec['mode']
    if mode == 'ops':
        ops = spec['ops']
        if all(new in text for _, new in ops):
            return text, False
        cur = text
        for idx, (old, new) in enumerate(ops):
            c = cur.count(old)
            if c != 1:
                raise ValueError('ops[%d] anchor count=%d (need 1)' % (idx, c))
            cur = cur.replace(old, new, 1)
        return cur, True
    if mode == 'replace':
        if spec['new'] in text:
            return text, False
        c = text.count(spec['old'])
        if c != 1:
            msg = 'anchor count=%d (need 1)' % (c,)
            if c == 0 and spec['old'] in spec['new']:
                msg += ' [old is substring of new: 可能已套过旧版 new，请确认后从 pristine 重放]'
            raise ValueError(msg)
        return text.replace(spec['old'], spec['new'], 1), True
    # append / prepend
    new = spec['new']
    if new in text:
        return text, False
    marker = spec.get('marker')
    if not marker:
        first_line = next((l.strip() for l in new.splitlines() if l.strip()), '')
        marker = first_line if len(first_line) >= 12 else ''
    if marker and marker in text:
        raise ValueError('already applied but block was modified by later patches; '
                         'use patches/replay_all.py to replay from pristine instead of re-applying')
    return (new + text if mode == 'prepend' else text + new), True


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    pdir = sys.argv[1]
    if not os.path.isabs(pdir) and not os.path.isdir(pdir):
        pdir = os.path.join(ROOT, pdir)
    asar = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        ROOT, 'web_engine/src/main/resources/resfile/resources/app.asar')
    spec = load_patch(pdir)
    raw, header, ds = pa.parse_asar(asar)
    node = pa.node_get(header, spec['inner'])
    off, size = int(node['offset']), node['size']
    text = raw[ds + off: ds + off + size].decode('utf-8')
    try:
        new_text, applied = apply_spec_to_text(text, spec)
    except ValueError as e:
        print('ERROR: %s in %s' % (e, spec['inner']))
        return 1
    if not applied:
        print('already applied (%s) -> %s' % (spec['inner'], asar))
        return 0
    new_data = new_text.encode('utf-8')
    ordered = pa.collect_files(header)
    data_map = {}
    orig = {}
    target = '/' + spec['inner'].strip('/')
    for path, n in ordered:
        o, s = int(n['offset']), n['size']
        orig[path] = raw[ds + o: ds + o + s]
        data_map[path] = new_data if path == target else orig[path]
    new_raw = pa.build_asar(header, ordered, data_map)
    tmp = pa.make_tmp_path(asar)
    try:
        with open(tmp, 'wb') as f:
            f.write(new_raw)
        chk_raw, chk_h, chk_ds = pa.parse_asar(tmp)
        tn = pa.node_get(chk_h, spec['inner'])
        got = chk_raw[chk_ds + int(tn['offset']): chk_ds + int(tn['offset']) + tn['size']]
        ok = got == new_data
        others = [(p, n) for p, n in pa.collect_files(chk_h) if p != target]
        for p, n in random.sample(others, min(3, len(others))):
            c2 = chk_raw[chk_ds + int(n['offset']): chk_ds + int(n['offset']) + n['size']]
            if c2 != orig[p]:
                ok = False
                print('sample mismatch', p)
        if not ok:
            print('verify failed, asar untouched')
            return 1
        pa.backup_and_replace(asar, tmp, hashlib.md5(raw).hexdigest())
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)
    print('applied %s -> %s' % (spec['inner'], asar))
    print('  new md5=%s sha256=%s size=%d' % (
        hashlib.md5(new_raw).hexdigest(), hashlib.sha256(new_raw).hexdigest(), len(new_raw)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
