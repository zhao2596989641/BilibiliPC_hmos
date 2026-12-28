# r71 · r70 平板反馈三项修复 + 插件设置默认“鸿蒙设置”

- 时间：2026-12-29 00:0x–00:1x
- 基线：r70 HEAD `892fd05`；asar 67 补丁 `463f36ea…`/79,336,788 B；versionName 1.21.2.3130
- 日志：`/tmp/pad-hilog.txt`（12-28 20:41–23:48，159,477 行，含 r70 会话 23:47–23:48）
- 产物：r71 = `1.21.2.3131` / `102103131`；asar **68 补丁** `6df26aebf8e1a0954b191d4e5f570381` / sha256 `470acee6c8563a647e0a281924912a003fda4fce85faebd14c15d7b7d0d915ed` / 79,340,179 B（verify_asar PASS）；signed HAP 309,201,377 B（`2b1c096f…`）/ unsigned 307,571,586 B（`e10bd7a9…`）；已复制 Download；**未上传 GitCode 发行版（待平板验证）**

## 1. 精选页暂停后开小窗变成上一个视频

- 日志：23:47:41.198 `selected doubletap playPause`（暂停当前视频）→ 23:47:42.053 `[pad-ui] selected mini -> pip` → `pip enter ok`（进入 PiP 的视频是上一个）。
- 根因：`selected-pip v1` 的 `pickVideo()` 首选 `.app_container--selected .app_selected--item-active video`，但 B 站 `SelectedItem` 里的 `app_selected--item-active` 是 **mousemove/touch 触发的 1 秒 hover 类**（`dn` throttle 200ms 置 true，`Qn` mouseleave 清零），不是当前激活项；触控滑动切换后该类会残留在上一个 item 上。真正的激活项由 `activeId === info.cid` 计算，落在 `.app_selected--player.app_selected--shown` 上。旧逻辑第二兜底又会优先返回 `!paused` 的可见 video，在“暂停当前视频”时也可能选到相邻项。
- 修复（`patches/features/2026-12-29-selected-pip` v2）：
  1. 首选 `.app_selected--item .app_selected--player.app_selected--shown video`（及 `.app_selected--item.app_selected--shown video`）；
  2. 兜底按视口内可见面积最大的 item 取 video（不按 paused 抢选）；
  3. 再兜底所有 video 中可见面积最大者；最后才退回 `.app_selected--item-active video`。
- 离线模拟（Node + 假 DOM：上一个 item 残留 item-active、当前 item 有 shown、当前 paused）：旧逻辑选 prev，新逻辑选 cur。

## 2. 普通模式→自由多窗 DPI 变化后，同视频不重载导致视频页右侧/下侧空白（含直播/外链预防）

- r70 日志证据（普通模式切自由多窗，设置“自由多窗/电脑模式=多窗口”）：
  - 23:48:25.490 `[harmony-wm] switchMode single -> multi keepSoftware=1 (pad-change)`；`switchMode` 里 `reopenSurfaces` 预加载播放窗：23:48:25.496 创建 Chromium `browser17`（Electron BrowserWindow 1088x662），25.521 `OnBoundsChanged browser17 old 1088x662 → new 2313x1408`（scale 仍 **2.125**），25.548 viewport **1090x664**；
  - 25.727 主窗 `OnBoundsChanged 2800x1840 → 1644x1233`，25.734 `ConvertDisplay scale=1.8`；r68 的 1px 抖动只作用于主窗 `browser1`（774x581→913x686 重算成功）；
  - 27.491 点击同一视频 `Open player window BV1HB1ZzaExE`，**同一个 URL 不重载**；27.555 播放窗 WebAbility 才启动（`padNormal=0 top=0 win=browser17`），27.642 `ConvertDisplay scale=1.8`，但 27.849 `SynchronizeVisualProperties` 仍是 **1090x664** → 右侧/下侧空白；
  - 该窗口 27.7–28.4 没有收到 bounds 变化；r68 nudge 依赖本窗口 `windowStatusChange` FLOATING↔非，但新 Ability 启动后没有触发；直到 23:48:37.7 重新显示另一个视频（窗口 status 3→4）才由 r68 nudge 在 38.085 触发 `OnBoundsChanged 2312x1408` → viewport **1285x783** 正常。
  - 播放窗/直播窗/外链窗都走 `new BrowserWindow → AppWindowAdapter.createWindow → EntryAbility(WebAbility)`，所以统一在 ArkTS WebAbility 修。
- 修复（`WebAbility.ets`，pad-r71 v1）：
  1. 每个 WebAbility 实例注册 `display.on('change')`（`onDisplayChangeForViewport`），display scale 变化后 250/900ms 对**自身窗口** `applyPadWindowRect(win, -1, 0)` → +170ms 还原（触发 `OnBoundsChanged` 按新 scale 重算 viewport）；`onWindowStageDestroy` 时 `display.off` 清理。
  2. 非主窗（`xcomponentId !== ConfigData.DEFAULT_WINDOW_ID`，即播放窗/直播窗/外链窗）在 `windowStage.loadContent` 成功回调后 700/1500ms、以及 `windowEvent` 的 `WINDOW_SHOWN` 时 250/900ms 各做一轮 1px 视口抖动（`scheduleViewportNudge`）。覆盖“Chromium 窗口在旧 scale 建好、HarmonyOS Ability 稍后才启动/显示”的时序：新 Ability 启动时无 windowStatusChange，r68 nudge 不会触发。
  3. 主窗仍走 r68 的 `windowStatusChange` + `window_pcmode_switch_status` 观察器（350/520/900/1070ms），不重复加启动抖动；主窗额外获得 display change 的 250/900ms 抖动作为兜底。
- 离线验证：日志路径与 r68 主窗已验证的 1px 抖动机制一致（37.7 那次 38.085 的 OnBoundsChanged 后 viewport 正是 1285x783）；ArkTS 编译（CompileArkTS）通过。

## 3. 平板普通模式多窗口：视频页侧滑返回回桌面而非主页

- 日志：23:48:05.351 `WMSLife Hide: Window hide [id:252]`（普通模式多窗口打开播放窗时主窗隐藏）→ 23:48:08.708 `[back] request shown=` → `[back] no history window=3 -> close non-main window` → `Player window closed!` → 23:48:08.989 `App deactivated!`（无主窗，回桌面）；23:48:10.528 才 `Focus on mainWindow!`（主人手动回桌面/点图标）。
- 根因：多窗口模式 `configService.shownSurface` 为空，返回桥走“非主窗无历史 → close 非主窗”分支；普通模式多窗口的主窗在打开播放窗时被隐藏，close 后没有逻辑 show 主窗。
- 修复（新补丁 `patches/fixes/2026-12-29-back-pad-multi-main`，改 back 文件桥 IIFE 的非主窗分支）：
  - 关闭前读应用级 `/data/storage/el2/base/cache/.bpc-pad-mode`（与 r70 窗口行为引擎同一文件）；仅当 `=1`（平板普通模式）时，`__w.close()` 后 150ms 调 `windowHostService.showMain()`（不存在时回退 `mainWindow.restore()/show()/focus()`）；
  - 自由多窗/电脑模式（0）保持原行为（close 子窗即可）；单窗口 surface 模式仍走原 `closeBySurface(shownSurface,{hideMain:false})` 分支，不受影响。
  - 日志新增 `[back] showMain after close non-main window=<id>`。
- 风险：若 `__w.close()` 因 B 站 catchClose 被阻止，150ms 后仍会 showMain（影响很小）；后续真机验证若时序不够可改挂 `closed` 事件。

## 4. 插件设置默认打开“鸿蒙设置”

- `patches/extensions/2026-12-29-harmony-settings/new.txt` 与 `web_engine/src/main/resources/resfile/resources/extensions/bilibili/page.js`：Tabs `gp` 的 `defaultActiveKey:"1"` → `"0"`（key 0 = r70 新增的“鸿蒙设置”页），漫游设置（key 1）仍可点击切换。
- 补丁脚本为幂等外部文本补丁；fetch-asar 重装上游扩展后需重新 `python3 patches/apply_extension_patch.py patches/extensions/2026-12-29-harmony-settings`（manifest `extension_patches` 已记录）。

## 5. 修改文件/补丁/版本

- 壳层：`web_engine/src/main/ets/ability/WebAbility.ets`（display change + scheduleViewportNudge + 非主窗 loadContent/WINDOW_SHOWN 抖动；r71）
- asar 修改：`patches/features/2026-12-29-selected-pip`（v2，preload 前置，先从 asar 移除 r70 v1 再重新前置 v2）；新补丁 `patches/fixes/2026-12-29-back-pad-multi-main`（app.js 替换）
- 扩展补丁：`patches/extensions/2026-12-29-harmony-settings`（new.txt 默认 tab 0）
- manifest：补丁 67→68（selected-pip desc 更新 + back-pad-multi-main 追加、replay_order 追加）；extension_patches desc；result size/md5/sha256；files_changed（app.js 993,333 B / preload 256,900 B）；note 追加 r71
- `AppScope/app.json5`：1.21.2.3131 / 102103131
- 文档：本 session、STATUS/TASKS/LOGBOOK/DECISIONS/README/HANDOVER-2026-12-27、Download 构建说明

## 6. 待主人平板验证

1. 精选页：播放当前视频→双击暂停→点右上小窗→PiP 应为**当前暂停的视频**；上下滑切到下一个视频后再暂停开小窗也不应选到上一个。日志 `[pad-ui] selected mini -> pip` / `pip enter ok`。
2. 普通模式（多窗口）→ 自由多窗（系统）→ 直接点**同一个**视频：视频页应铺满窗口，无右侧/下侧空白；直播页、外链页同样检查。日志：非主窗 `[pad-top] viewport nudge scheduled win=browserN`、`[pad-top] applyRect … nudge=-1,0 win=browserN`，随后 Chromium `SynchronizeVisualProperties` 出现按 1.8 换算的 viewport（如 1285x783）；`[pad-top] display change id=0 -> nudge win=…`。
3. 平板普通模式 + 多窗口：视频页无历史侧滑返回 → 应回到主窗（主页），而不是桌面；日志 `[back] no history window=… -> close non-main window` → `[back] showMain after close non-main window=…`。
4. 插件设置：打开默认激活“鸿蒙设置”页；切到“漫游设置”等其它 tab 仍正常。
5. 回归 r70：鸿蒙设置修改/平台切换/跟随软件设置、精选页 PiP 再点退出、原生设置页同步、切模式不弹隐藏窗；r69/r66 等。
