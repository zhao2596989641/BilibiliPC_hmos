#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build-signed.py — 带本地签名构建 HAP（r38：签名配置不再入库）。

仓库里的 build-profile.json5 不含 signingConfigs；本机签名材料放在被 .gitignore 忽略的
build-profile.signing.json5（格式 {"signingConfigs":[...]}，从 DevEco 自动签名后的
build-profile.json5 里拷贝出来）。本脚本：
  1. 读取模板 build-profile.json5 + 本地签名文件，临时合并写回 build-profile.json5；
  2. 调 devecocli build（参数原样透传；默认 --product default --build-mode debug）；
  3. finally 恢复 build-profile.json5 原内容（构建中途失败/被打断也不把签名材料留在模板里）。

用法：
  python3 scripts/build-signed.py                         # default/debug
  python3 scripts/build-signed.py --product default --build-mode release
"""
import hashlib
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROFILE = os.path.join(ROOT, 'build-profile.json5')
SIGNING = os.path.join(ROOT, 'build-profile.signing.json5')
DEVECO = os.path.expanduser('~/.deveco/bin/devecocli')
DEFAULT_ARGS = ['--product', 'default', '--build-mode', 'debug']


def find_signed_hap():
    base = os.path.join(ROOT, 'electron', 'build', 'default', 'outputs', 'default')
    if not os.path.isdir(base):
        return None
    cands = [os.path.join(base, n) for n in os.listdir(base) if n.endswith('-signed.hap')]
    cands.sort(key=lambda p: os.path.getmtime(p), reverse=True)
    return cands[0] if cands else None


def main():
    if not os.path.exists(SIGNING):
        print(f'[build-signed] 缺少本地签名文件: {SIGNING}\n'
              f'请把 DevEco 自动签名写进 build-profile.json5 的 signingConfigs 数组拷到该文件 '
              f'（格式 {{"signingConfigs":[...]}}），该文件不入库。', file=sys.stderr)
        return 2
    orig = open(PROFILE, encoding='utf-8').read()
    try:
        prof = json.loads(orig)
        sign = json.loads(open(SIGNING, encoding='utf-8').read())
        configs = sign.get('signingConfigs') or []
        if not configs:
            print('[build-signed] build-profile.signing.json5 里没有 signingConfigs', file=sys.stderr)
            return 2
        name = configs[0].get('name', 'default')
        args = sys.argv[1:] or DEFAULT_ARGS
        product = 'default'
        for i, a in enumerate(args):
            if a == '--product' and i + 1 < len(args):
                product = args[i + 1]
        prof['app']['signingConfigs'] = configs
        for prod in prof['app'].get('products', []):
            if prod.get('name') == product:
                prod['signingConfig'] = name
        open(PROFILE, 'w', encoding='utf-8').write(json.dumps(prof, ensure_ascii=False, indent=2) + '\n')
    except Exception as e:
        open(PROFILE, 'w', encoding='utf-8').write(orig)
        print(f'[build-signed] 合并签名配置失败: {e}', file=sys.stderr)
        return 2

    env = os.environ.copy()
    env.setdefault('HOME', os.path.expanduser('~'))
    env.pop('NODE_OPTIONS', None)
    hb = os.path.expanduser('~/.harmonybrew/bin')
    if os.path.isdir(hb) and hb not in env.get('PATH', '').split(':'):
        env['PATH'] = hb + ':' + env.get('PATH', '')
    try:
        cmd = ['node', DEVECO, 'build'] + (sys.argv[1:] or DEFAULT_ARGS)
        print('[build-signed] ' + ' '.join(cmd))
        rc = subprocess.call(cmd, env=env)
    finally:
        open(PROFILE, 'w', encoding='utf-8').write(orig)
        print('[build-signed] 已恢复 build-profile.json5 模板（不含签名配置）')
    if rc == 0:
        hap = find_signed_hap()
        if hap:
            h = hashlib.sha256(open(hap, 'rb').read()).hexdigest()
            print(f'[build-signed] {hap}\n[build-signed] size={os.path.getsize(hap)} sha256={h}')
    return rc


if __name__ == '__main__':
    sys.exit(main())
