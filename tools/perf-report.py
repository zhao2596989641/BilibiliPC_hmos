#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""perf-report.py — 从 hilog 导出（This PC-*.txt / hilog-full.txt）生成冷启动分段 & 噪音统计。

用法：
  python3 tools/perf-report.py logs/"This PC-1798129476-hilog.txt" [更多日志 ...]
  python3 tools/perf-report.py --json logs/*.txt > /tmp/perf.json

分段口径（全用日志里已有的标记，不改代码）：
  appspawn_isolate（起点）→ onAcceptWant → onCreate → onWindowStageCreate
  → [bpc-main] startup systemTheme（Electron 主 JS ready）
  → loadURL index.html → [Bilibili] /index.html → [theme] preload start
  → [media-bridge] preload end → [mb-t] 尾段打点 → media bridge conn opened id=1
  → 首个 /assets/* → [theme] startup win=main → probe: event=splashReady

只读脚本，不写文件（除 stdout）。
"""
import json
import re
import sys

TS_RE = re.compile(r'^(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\.(\d{3})')
MARKERS = [
    ('appspawn', re.compile(r'appspawn_isolate')),
    # fix(perf-report, 2026-12-25): r29 O1 把 LogDecorator 的方法日志关了（WebAbilityStage#onAcceptWant 不再输出），
    # 改用 WebAbilityStage 的显式日志 `[ohoswindow] in WebAbilityStage onAcceptWant, want is ...`。
    ('onAcceptWant', re.compile(r'WebAbilityStage onAcceptWant')),
    ('onCreate', re.compile(r'WebAbility --> \[ohoswindow\] in WebAbility onCreate')),
    ('stageCreate', re.compile(r'in WebAbility onWindowStageCreate')),
    ('mainJS', re.compile(r'\[bpc-main\] startup systemTheme')),
    ('loadURL-index', re.compile(r'loadURL: https://bilipc\.bilibili\.com/index\.html')),
    ('index-served', re.compile(r'\[Bilibili\] /index\.html')),
    ('preload-start', re.compile(r'\[theme\] preload start')),
    ('preload-end', re.compile(r'\[media-bridge\] preload end')),
    ('bridgeport', re.compile(r'probe: event=bridgeport')),
    ('conn1', re.compile(r'media bridge conn opened id=1,')),
    ('first-asset', re.compile(r'\[Bilibili\] /assets/')),
    ('theme-main', re.compile(r'\[theme\] startup win=main')),
    ('splashReady', re.compile(r'probe: event=splashReady')),
]
NOISE_PATTERNS = [
    ('setDecorButtonStyle failed', r'setDecorButtonStyle failed'),
    ('OnSetDecorButtonStyle', r'OnSetDecorButtonStyle'),
    ('probe miniMode', r'probe: event=miniMode'),
    ('LogMethodCall', r'LogMethodCall -->'),
    ('FeatureManager', r'FeatureManager get config failed'),
    ('fs.Stats DEP0180', r'DEP0180'),
]
# fix(perf-report, 2026-12-25): r29/r30 之后以下噪音「预期为 0」——0 表示已修（不是没采到）：
#   setDecorButtonStyle failed / OnSetDecorButtonStyle：r30 主窗 margin 改 ≤22（401 根因）后不再出现
#   LogMethodCall：r29 O1 关了装饰器日志
#   probe miniMode：r29 O3 降频后应大幅减少（不是 0）
NOISE_EXPECT_ZERO = ('setDecorButtonStyle failed', 'OnSetDecorButtonStyle', 'LogMethodCall')


def parse_ts(line):
    m = TS_RE.match(line)
    if not m:
        return None
    mo, dd, hh, mm, ss, ms = m.groups()
    return (int(mo), int(dd), int(hh), int(mm), int(ss), int(ms))


def ts_sec(t):
    # 以（月,日,时,分,秒.毫秒）合成一个可比较的秒数（同一天内有效；跨天用大偏移）
    mo, dd, hh, mm, ss, ms = t
    return ((mo * 31 + dd) * 24 + hh) * 3600 + mm * 60 + ss + ms / 1000.0


def analyze(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        lines = f.read().splitlines()
    marks = {}
    for ln in lines:
        t = parse_ts(ln)
        if t is None:
            continue
        for name, rx in MARKERS:
            if name in marks:
                continue
            if rx.search(ln):
                marks[name] = t
        if 'tailms' in ln and 'mb-t-tailms' not in marks:
            mt = re.search(r'tailms=(\d+)', ln)
            if mt:
                marks['mb-t-tailms'] = int(mt.group(1))
    # 启动序列只取前面那一段：以首个 appspawn 为基准
    base_t = marks.get('appspawn')
    launches = sum(1 for ln in lines if 'appspawn_isolate' in ln)
    out = {'file': path, 'marks': {}, 'deltas': {}, 'launches': launches}
    for name, _ in MARKERS:
        if name in marks:
            out['marks'][name] = '%02d-%02d %02d:%02d:%02d.%03d' % marks[name]
            if base_t is not None:
                out['deltas'][name] = round(ts_sec(marks[name]) - ts_sec(base_t), 3)
    if 'mb-t-tailms' in marks:
        out['mb_t_tailms'] = marks['mb-t-tailms']
    # 噪音统计
    noise = {}
    for name, pat in NOISE_PATTERNS:
        rx = re.compile(pat)
        noise[name] = sum(1 for ln in lines if rx.search(ln))
    out['noise'] = noise
    out['lines'] = len(lines)
    # [mb-t] 行（只列前 12 条）
    mbt = [ln.strip()[-120:] for ln in lines if '[mb-t]' in ln][:12]
    out['mb_t_lines'] = mbt
    return out


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    as_json = '--json' in sys.argv
    if not args:
        print(__doc__)
        return 1
    reports = [analyze(p) for p in args]
    if as_json:
        print(json.dumps(reports, ensure_ascii=False, indent=2))
        return 0
    for r in reports:
        print('=' * 78)
        print(r['file'], f"({r['lines']} lines)")
        for name, _ in MARKERS:
            if name in r['deltas']:
                print('  %-14s +%7.3fs   %s' % (name, r['deltas'][name], r['marks'][name]))
        if 'mb_t_tailms' in r:
            print('  mb-t tailms    %d ms' % r['mb_t_tailms'])
        if r.get('launches', 1) > 1:
            print('  [warn] 日志里有 %d 次 appspawn（多启动）：marks 只取首次出现，分段可能混' % r['launches'])
        print('  noise:', ', '.join('%s=%d%s' % (k, v, '(预期0)' if k in NOISE_EXPECT_ZERO else '')
                                   for k, v in r['noise'].items() if v))
        if r['mb_t_lines']:
            print('  [mb-t] lines:')
            for ln in r['mb_t_lines'][:8]:
                print('    ', ln)
    return 0


if __name__ == '__main__':
    sys.exit(main())
