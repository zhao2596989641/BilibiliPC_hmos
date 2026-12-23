# Phase 2 · 壳功能重建：旧壳补丁分类与官方 v40 差距清单（P2-X，2026-12-23）

> 目的：以 **CPF v40 官方 `ohos_hap`（当前零改动）** 为基线，盘点旧壳（`../bilibili-electron-HarmonyOS`）134 个 ets/ts 文件里的 **477 处 `fix/feat/perf` 标记** 与旧 asar 补丁，按「业务必需 / 平台适配 / 历史绕过（丢弃）/ 废弃」分类，决定 Phase 2 重建顺序。**不直接搬旧壳**。

## 一、文件级差距（web_engine/src/main/ets）

| 项 | v40 官方 | 旧壳 |
|---|---|---|
| 文件数 | **140** | 134 |
| 仅 v40 有（21） | `ability/ContinueAbility`、`ability/HideKeeperContext`、`adapter/AutoUpdaterAdapter`、`BatteryAdapter`、`EtsBridgeAdapter`、`GeolocationAdapter`、`NativeMessagingAdapter`、`NetConnectionAdapter`、`OcrAdapter`、`PowerMonitorAdapter`、`ScreenlockMonitorAdapter`、`utils/AbilityIdController` 等 | — |
| 仅旧壳有（15） | — | `adapter/MediaSessionAdapter`(86KB/92 处)、`ContinuationShareAdapter`(30KB/42)、`utils/ShareMetaService`(60KB/30)、`PasteBoardApadter`(9.4KB)、`PopupWindowAdapter`(12KB)、`QuickBarProgress`(9.3KB)、`QuickBarTasks`(5.3KB)、`ScreenshotAdapter`、`BaseWindowAdapter`、`CommandLineAdapter`、`PopupWindowManager`、`MessageBox` 及对应 bind |
| 旧壳大幅改动（旧→v40） | — | `WebAbility` 60KB→26KB（60 处标记）、`AppWindowAdapter` 73KB→40KB（57）、`StatusBarManager` 24KB→8.6KB（23）、`WebWindow` 12.5KB→6.7KB、`WebAbilityStage` 11.5KB→5.8KB、`SystemFloatingWindowAdapter` 20KB→16KB（16）、`SubWindowAdapter` 17KB→28KB（v40 反而更大） |

**结论**：v40 官方壳已包含：Share（`ShareAdapter` 6.3KB）、应用接续（`ContinueAbility` 12KB）、SystemFloatingWindow、StatusBar、Tray、SubWindow、Display、权限、通知、打印等；**没有** AVSession/媒体播控、QuickBar、截图/剪贴板适配器、弹窗管理、旧壳那套窗口/托盘/状态栏定制。

## 二、旧壳标记按功能归类（477 处）

| 类别 | 旧壳标记（示例） | 旧壳位置 | v40 现状 | 归类 | Phase 2 优先级 |
|---|---|---|---|---|---|
| **媒体播控 / AVSession** | `avsession-v3`(10)、`avcover`(11)、`avsession`、`mediaSession`、`live-center`(7)、`media-bridge`（asar preload） | `MediaSessionAdapter.ets`(92 标记)、`WebAbility.ets`、`index.js`、`bili-preload.js` | **无 AVSession**（0 文件） | **业务必需** | **P2-1（最高，先做）** |
| **接续 / 分享 / 碰一碰** | `share-card`(16)、`share-rect`(11)、`share-v2..v5`、`share-b2`、`share-thumb-cleanup`、`share-window`、`share-coord`、`share-prefetch-throttle`、`share-shortlink-cap`、`share-v5-note` | `ContinuationShareAdapter`(42)、`ShareMetaService`(30)、`ShareAdapter`、`AppWindowAdapter`、`StatusBarManager` | v40 有 `ShareAdapter` + `ContinueAbility`，但旧壳的 share-card/share-rect/ShareMetaService 深度定制没有 | 业务必需（先验证 v40 原生能力，再补定制） | P2-2 |
| **剪贴板 / 截图 / 快捷栏 / 弹窗** | `quickbar`(5+4+3+5+…)、`ctrlw`(4+3)、`shortcut`(2)、`popup`、`messagebox` | `PasteBoardApadter`、`ScreenshotAdapter`、`QuickBarProgress`/`QuickBarTasks`、`PopupWindowAdapter`/`PopupWindowManager`/`MessageBox` | v40 无对应文件（pasteboard 1 文件、screenshot 1 文件，仅基础） | 业务必需（鸿蒙特色） | P2-3 |
| **窗口 / 三键 / 托盘 / 状态栏** | `win-show-early`(10)、`fs-exit`(9)、`tray-size`(7)、`tray-menu-dedupe`(5)、`tray-state`、`tray-hd`(4)、`tray-mono`、`decor-theme`(7)、`decor-mini`(7)、`player-center`(6)、`mini-ctrl`(4)、`mini-v1`(3)、`pipparent`(3+3)、`close-scope`(5)、`focusable`(3) | `AppWindowAdapter`、`WebWindow`、`StatusBarManager`、`SubWindowAdapter`、`WebAbility`、`WebAbilityStage` | v40 官方已有基础窗口/托盘/状态栏/子窗；旧壳大量是修官方 bug 与调优 | **混合**：业务必需（托盘菜单/三键/关窗行为/深色开屏）+ 平台适配（窗口事件/焦点/尺寸）+ 历史绕过（`win-show-early` 早显 = 应丢弃，旧仓已验证早显是白屏/卡顿诱因） | P2-0 部分（先评估 IS_OHOS）+ P2-4 |
| **主题 / 开屏** | `splash-v3/v5/v6`(8)、`splash-white`(4)、`splash-appmode`(6)、`splash-main-show`(4)、`splash-main-logo`(2)、`theme-*`（asar preload：`feat(theme-persist)`、`fix(theme-race v1)`、`fix(theme-system)`、`feat(decor-theme v1)`、`fix(splash-v4)`） | 壳层 `Index.ets`(29)、`WebAbility`；asar 的 `index.html`、`bili-preload.js` | 官方无开屏定制；上游 asar 无我们 theme 补丁 | 业务必需（体验） | P2-4 |
| **应用分身 / 下载通知 / 广告屏蔽 / 懒渲染 / 播放自愈** | `appclone`(7)、`dlnotify-v1..v6`(7+6+5+3+3+2)、`quickbar-*`、`renderLimit`、`guard v13~v16`、`v11-nudge`、`fix(close-owner)`、`fix(close-watchdog-pause)`、`fix(blank-diag)` 等（多为 asar 补丁） | 壳层 + asar（旧仓 `tools/verify_patches.py` 70 条断言） | 上游 asar 无这些补丁 | 业务必需（部分已过时：`renderLimit` 上游已移除；`guard` 类属历史绕过，应在新架构用壳/主进程显式状态替代） | P2-5（应用层收敛，Phase 3 再细做） |
| **平台适配 / so 绑定 / 崩溃修复** | `so-bindings`(17)、`so-migrate`(8)、`so-subwindow`(6)、`cppcrash-1`(6)、`boot-smooth`(6)、`boot-min`(4)、`p3`/`n27-fix`/`n26-fix`、`no-uri-log`(4)、`flash-v1`(3)、`upstream-compile`(2) | 壳层多处 | v40 官方壳已自带 `EtsBridgeAdapter`/`PowerMonitorAdapter` 等；旧 so 绑定问题针对旧 libelectron，不再需要 | **平台适配 / 历史包袱**：v40 下先不迁，遇问题再针对性补 | 按需（不预置） |
| **历史绕过（应丢弃）** | `win-show-early`（早显）、`warmshow`、`sM` 别名、`guard reload`（preload 强杀重载）、`mini-reset-startup`、`player-emit-diag`、`openFile` 临时补丁等 | 旧壳 + 旧 asar | — | **丢弃**（旧仓已验证是 bug 诱因） | — |

> 注：旧壳标记总数为 **477**（2026-12-23 实测，此前文档写的 430 是早期值）；旧 asar 侧 70 条断言（`../bilibili-electron-HarmonyOS/tools/verify_patches.py`）是 Phase 3 应用层收敛的输入。

## 三、Phase 2 顺序（建议）

1. **P2-0 · IS_OHOS 注入**（1 行补丁，立即可做）：上游 `index.js` 的 `app/getInitInfo` 兜底 `IS_LINUX:!0`、`platform:"linux"` → `IS_LINUX:!1,IS_OHOS:!0,platform:"ohos"`（旧仓 `feat(is-ohos v1)` 同款）。主进程 `main/app.js` 的 `IS_OHOS` 已由 `process.platform.match(/(harmony|ohos)/i)` 得 true；渲染层现在拿不到 `IS_OHOS` → 上游 OHOS 分支不生效（三键/托盘/阴影/CSS 等）。先加它并真机确认无回归。
2. **P2-1 · AVSession/媒体播控**：移植旧壳 `MediaSessionAdapter.ets`（86KB）+ 在 v40 壳的 AdapterModule/WebAbility/CommonInterface 接入，适配 v40 NativeContext 67 项与 `SetSystemWindowLimits` 类型变化；系统播控中心（上一集/下一集）、封面/状态同步、后台音频。**不搬旧壳其余 60 处 WebAbility 补丁**。
3. **P2-2 · 接续/分享**：先验证 v40 自带 `ShareAdapter`/`ContinueAbility` 是否已满足；再按需补旧壳的 share-card/share-rect/ShareMetaService 定制（碰一碰/隔空传送）。
4. **P2-3 · 剪贴板/截图/快捷栏/弹窗**：按旧壳文件移植并按 v40 接口适配。
5. **P2-4 · 窗口/三键/托盘/主题/开屏**：先真机确认 v40 官方已有能力（全屏/小窗已验证可用）；再补旧壳业务必需项（托盘菜单、关窗行为、主题三态、深色开屏、三键配色）。**丢弃 `win-show-early`/warmshow/guard 等历史绕过**。
6. **P2-5 · preload 注入 / 应用分身 / 下载通知 / 广告屏蔽**：Phase 3 应用层收敛一起做；播放卡顿自愈在新架构下先靠壳/主进程显式前后台与 `PowerMonitor`，不先搬 guard。

## 四、后续第一步（已开始）

- [x] P2-0 `feat(is-ohos v1)`：`patches/features/2026-12-23-is-ohos-inject/`，已应用并构建；主人 2026-12-23 回归通过。
- [~] P2-1 AVSession：已按“精简重建”落地（新 `MediaSessionAdapter.ets` + preload 媒体桥 + `window/sendKey`），已构建待真机验收；详见 `docs/sessions/2026-12-23-p2-1-avsession.md`。
