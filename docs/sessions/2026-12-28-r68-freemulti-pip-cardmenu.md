# r68 自由多窗/普通模式切换 + PiP 恢复反暂停 + 卡片长按菜单 + 精选搜索框（2026-12-28 22:0x，待平板验证）

> 版本：`1.21.2.3128` / `102103128`（release）
> 新补丁：`patches/fixes/2026-12-28-visible-change-sync`（app.asar `main/app.js`）；`patches/features/2026-12-28-touch-mobile-v5-r68`（preload 前置）
> 壳层改动：`web_engine/src/main/ets/ability/WebAbility.ets`（padNormal 实时同步 + 1px 视口刷新）
> asar：56 补丁，md5 `c9625c6911f559866dfc4a0494ea56dc` / 79,310,493 B（verify PASS）
> HAP：signed 309,165,325 B sha256 `d25441e6…`；unsigned 307,534,519 B `1bac9809…`；已复制 Download；未上传发行版

## 1. 主人反馈（21:48，r67 日志 `/tmp/pad-hilog.txt`）

1. 长按视频卡片应**直接跳出右下角三点菜单**，不是只显示三点。
2. 精选页搜索框稍微靠右：与小窗按钮左右两侧间距相等（左边搜索框、右边软件边界）。
3. 小窗还原大窗口仍无视频（已复现）。
4. 自由多窗 ↔ 普通模式切换出现元素溢出或紧缩（已复现）。
5. 软件启动后切到自由多窗，平板模式特殊优化未还原（上方避让、搜索框位置等），置顶/小窗形式等也要注意。

## 2. 日志证据与根因

### 2.1 自由多窗 ↔ 普通模式：密度变化 + bpcPadNormal 不更新
- 21:41:04.688 `windowStatus=4`（FLOATING，自由多窗），window 1644×1233；21:41:04.862 `WMSAttribute: IsSystemDensityChanged ... lastDensity=2.125, systemDpi=1.8` → 系统把密度切成 1.8。
- Chromium `OhosScreen::ConvertDisplay` 21:41:04.857 更新到 `scale=1.8`，但现有窗口 viewport 不重算：21:41:04.885 仍 `viewPortWidth: 774 viewPortHeight: 581`（1644/2.125）；正确应为 913×685。→ 元素溢出。
- 切回普通模式：21:41:26.341 window 2800×1758，21:41:26.632 scale 回 2.125，但 21:41:26.635 仍 `viewPortWidth: 1556 viewPortHeight: 978`（2800/1.8）；正确应 1318×828。→ 元素紧缩。之后只有再次发生 window bounds 变化（如 21:41:11.639 的 1644×1233@1.8 → 914×686）才会按新 scale 重算。
- 同时 `AppStorage.bpcPadNormal` 是启动时 1，模式切换后没有更新 → 页面根 padding 仍 82、`/touch state pad` 仍 1 → 搜索框 28px、置顶/分割线隐藏、系统三键隐藏、网页三键隐藏、小窗改 PiP 等平板优化全部不还原（`applyPadWindowRect` 因 isPadNormalModel false 早退，但页面侧不知道）。
- 修复：
  - `WebAbility.windowStatusChange` 记录 `lastWindowStatus`；FLOATING ↔ 非 FLOATING 切换时调 `syncPadNormalState(data, true)`；settings `window_pcmode_switch_status` 观察回调也调 `syncPadNormalState(win, true)`。
  - `syncPadNormalState` 写 `AppStorage.bpcPadNormal`（0/1），立即 `applyPadWindowRect` + `applySystemButtons` + `applyDecorButtonColor`；根 padding（`@StorageProp`）、`/touch pad`（pad-ui 轮询/ resize）、系统三键随之切换。
  - `applyPadWindowRect` 去掉非普通模式早退（仅非平板跳过）：自由多窗用 `padTopInset=0` 复位整窗矩形，避免残留 top=82。
  - 切换后 350/520/900/1070ms 做 `applyPadWindowRect(win,-1,0)` → `(0,0)` 两次 1px 抖动：触发 Chromium `OnBoundsChanged` 按新 scale 重算 viewport（r68 日志验证路径：1644×1233@1.8 的再次 bounds 变化得到 914×686；2800×1758@2.125 得到 1318×828）。日志 `[pad-top] padNormal sync=`、`applyRect … nudge=-1,0` / `nudge=0,0`。
- 备注：这是 CPF Chromium 不更新既有窗口 scale 的绕过；若以后系统在**没有 windowStatus 变化**时单独改 DPI（设置里调显示大小），还需补 display 变化监听（当前未覆盖，主人如遇到另开）。

### 2.2 PiP 还原仍暂停/无画面
- r67 日志 21:39:11.874 `pip leave bg=1 resume=1 recentPause=1 paused=true … appVis=true`；21:39:12.154~13.232 多次 `video.play()`，21:39:12.538/12.922/13.231 仍 `paused=true`（但 currentTime 在推进）。
- 21:39:15.4 起用户多次 `[touch] doubletap playPause`，MediaSession 偶发 `state=playing` 后立刻 `paused`。B 站 player 代码：`le.on(Player_Play, ()=>{ Ue.value && cid ? ... : le.pause(); Ti() || le.pause(); })`，`Ue` 是 B 站 store 的 `isVisible`（由 `window/visibleChange` 更新），`Ti()` 读 `ds("window/isVisible")`。单窗口 surface 场景下 CPF 在 PiP 恢复后未向 player surface 补发 `window/visibleChange=true` → `Ue.value=false` → 每次播放立刻 `le.pause()`。
- 修复（`2026-12-28-visible-change-sync`，`main/app.js`）：`handleIsWindowVisible` 对 embedded surface 调用 `isSurfaceShown` 得到可见时，同步 `this.hostService.sendToSurface(surface, "window/visibleChange", true)` 再返回。r67 preload 的 `pip leave`/`videoSnap` 会调 `window/isVisible`（`ipcRenderer.sendSync`）触发它，B 站收到 visibleChange 后 `Ue=true`，随后 r67 的 `video.play()` 重试即可保持播放。另 r67 的 `repaintVideo` + 主世界 pause 屏蔽保留。
- 若仍不行，下一步在 preload 里先 `ipc.sendSync('window/isVisible')` 后等 100ms 再 `video.play()`（当前顺序已基本如此：leave 的 videoSnap 会触发 → 150ms + 100ms 后 play）。

### 2.3 卡片长按菜单
- 首页 `Sc` = `MoreDropdown`（index.51f804df.js）：`isHover="" showMenu=""`（Vue Boolean prop 空串为 true）。`Se()` 点击 root 在 isHover 时**不切换**；`Ke()` mouseenter 才 `ke.value=true` 打开菜单。所以 r67 只加 `.bpc-longpress-hover` 显示三点，长按没打开菜单。
- 修复（`touch-mobile-v5-r68.js`，preload 前置，先于 v5 注册监听）：长按 420ms 对卡片的 `.video_card--more .more_dropdown` 派发合成 `mouseenter`（`__bpcAllow`）+ 给卡片加 `bpc-longpress-hover` + 派发 `.bili-video-card__image--wrap` mouseenter（稍后再看）；释放后的首个 touch click 在 window capture 先吞（即使落点正好在刚弹出的菜单项上）；点菜单外关闭（派发 `.more_dropdown` mouseleave）；新一次 pointerdown 清除残留 click 抑制，保证菜单项可点。
- 未修改 v5 主体；r68 脚本在 v5 之前执行，click 监听先注册。

### 2.4 精选页搜索框
- `.app_header--wrapper{padding:0 40px}`；`.right-mini{margin-right:-10px}`、宽 32px → 小窗按钮距右边界 30px。左右等距 → 搜索框 right = 30 + 32 + 30 = 92px。
- `touch-mobile-v5-r68.js` 注入 CSS：
  - `html.bpc-pad-ui:not(.bpc-pad-home) .header_search:not(.search_active) .header_search--input{right:92px!important}`
  - `html.bpc-pad-ui .header_search.search_active .header_search--input{right:calc(50% - 247px)!important}`（修 v5 首页规则误压激活态居中的问题）
  - 首页仍由 v5 的 right:28px 控制。

## 3. 构建与产物
- asar 56 补丁；verify PASS；preload node --check PASS（/tmp/bili-preload-r68.js，240,577 B，r68 script 在最前）；HAP 内 asar md5 `c9625c69…`。
- 构建：21:59–22:01，BUILD SUCCESSFUL in 2 min 722 ms。
- signed HAP 309,165,325 B sha256 `d25441e62d201a7b08632dbf05eb8f2ae290bcbd8cd73582183d9e55880b8f09`；unsigned 307,534,519 B `1bac98090f9e04424bb26c2bcbaa0d40c9c0c5f2c925c09d078880af394e7957`；已复制 `~/Download/.../哔哩哔哩-1.21.2.3128-{signed,unsigned}.hap`；未上传发行版。

## 4. 验证重点（主人平板）
1. 自由多窗 ↔ 普通模式：无溢出/紧缩；自由多窗下顶部 82 避让消失、搜索框回默认、系统三键/置顶/网页三键/原小窗恢复；切回普通模式全部平板优化恢复。日志 `[pad-top] padNormal sync=0/1`、`nudge`、Chromium viewport 914×686 / 1318×828。
2. PiP 退桌面返回：有画面且继续播放（`pip leave … paused=true` 后 `pip resume final paused=false`；B 站不再反暂停）。
3. 卡片长按：直接弹出三点菜单（`card longpress menu open`），菜单项可点、外部点击收起、稍后再看可见。
4. 精选页搜索框与小窗按钮左右间距相等（约 30px），首页仍 28px，搜索激活态居中。
