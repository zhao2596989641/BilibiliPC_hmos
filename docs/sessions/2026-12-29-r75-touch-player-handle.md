# r75 · 触控模式右侧栏小把手跟随播放器控制栏显隐

- 时间：2026-12-29 22:0x
- 基线：r74 `1.21.2.3133`（主人反馈 r74 使用基本无大问题，仅右侧栏小把手问题）
- 版本：**r75 = `1.21.2.3134` / versionCode `102103134`**（release，待主人平板验证）

## 1. 现象与根因

- 现象（主人截图）：播放页右侧栏左边缘的小把手（`>` 箭头）在触控点击视频显隐控制栏时不会跟着出现/消失；鼠标操作时它会跟随鼠标移动（`isMouseActive`）与清晰度/进度条等一起出现。
- 根因（对照 asar 内 `render/assets/player.38376ca7.js` / `lib/core.js` / `player.92c27cff.css`）：
  - 把手元素 class = `app_player--toggle-btn btn-toggle-panel`，Vue `v-show` 条件为 `!isScreenMini && !isResizeMini && (isMouseActive || 按钮hover)`；`isMouseActive` 只由 `.app_player` 的 `mousemove` 事件置真（1s 后自动落回 false）。触控点击不会产生这条鼠标移动链（v5 还屏蔽了触控兼容 hover 事件），所以把手不显示。
  - 触控点击显隐控制栏走 `bpc-ctl toggle` → `configStore.ctrl` Show/Hide → `ctrlStore.isCtrlHidden()` → core 监听器把 `data-ctrl-hidden="true|false"` 写到 `.bpx-player-container`（`lib/core.js` 中 `this.container.setAttribute("data-ctrl-hidden", this.ctrlStore.ctrlHidden.toString())`）。
- 方案：不改 B 站 JS / 不碰 Vue 状态；在触控模式（`html.bpc-touch-input`）用 CSS 把 `.btn-toggle-panel` 的显示绑定到 `.bpx-player-container[data-ctrl-hidden="false"]`：控制栏可见 → 把手 `display:flex !important; visibility:visible !important`；控制栏隐藏（或默认）→ `display:none !important`。鼠标模式（无 `bpc-touch-input`）继续走原本的 hover/isMouseActive 逻辑，不受影响。
- 作用域：`:not(.screen_mini):not(.play_local):not(.player-float)`，只覆盖普通播放页右侧栏；迷你/本地播放/悬浮窗保持原状；选择器用 `:has()`（Chromium 144 已支持，项目现有 CSS 也在用）。

## 2. 改动

- 新 asar 补丁：`patches/fixes/2026-12-29-r75-player-handle`（preload，replace 旧→新：r69 注入的 `st.textContent` 增加两条 CSS 规则）；追加进 manifest `replay_order`（**82 补丁**）。
- 无 ArkTS/壳层改动。
- manifest：`result` 更新为 82 补丁 · size 79,348,552 B · md5 `41c6ed02e959e51032c0c5e7dd6cd67d` · sha256 `72743b2f6b2a1eb07bebbb9261b1957861e009fa0b31fd517fd5e0af419cd586`；`files_changed_vs_upstream` preload 261,084 B（delta 225,730）；note 追加 r75。
- `AppScope/app.json5`：`1.21.2.3134` / `102103134`。

## 3. 构建与产物

- `python3 scripts/build-signed.py --product default --build-mode release` → **BUILD SUCCESSFUL in 42 s 701 ms**（2026-12-29 22:06）。
- asar：82 补丁，md5 `41c6ed02e959e51032c0c5e7dd6cd67d` / sha256 `72743b2f6b2a1eb07bebbb9261b1957861e009fa0b31fd517fd5e0af419cd586` / 79,348,552 B；`verify_asar.py` PASS；preload 261,084 B / app.js 997,522 B；`node --check` PASS。
- 产物（已复制 Download）：
  - `哔哩哔哩-1.21.2.3134-signed.hap`：309,210,514 B / sha256 `f80dad454719a01de12c44eaf0e7cd402fd97c89a37dc406357fc0423326c6aa`
  - `哔哩哔哩-1.21.2.3134-unsigned.hap`：307,587,027 B / sha256 `ae9639dd611f0fd3b9885ebe5719aa03971aa9b1485ddf7000bcf87d93ac0c5f`
  - HAP 内 versionCode=102103134 / versionName=1.21.2.3134；HAP 内 asar md5 与 manifest 一致。
- 未上传 GitCode 发行版（待主人验后放行）。

## 4. 待主人验证

- 播放页（普通 PC 播放页，右侧有合集/推荐侧栏时）触控点一下视频区域：控制栏（进度条/清晰度等）出现时右侧 `>` 小把手同时出现；再点一下控制栏隐藏时把手同时消失；进入/退出全屏、暂停/播放、切集后同样跟随。
- 鼠标操作保持原样（移动鼠标时一起出现、静止后按原逻辑隐藏）；平板普通模式/自由多窗均看一下。
- 小把手本身能否正常点击（展开/收起右侧栏）也顺手确认。
