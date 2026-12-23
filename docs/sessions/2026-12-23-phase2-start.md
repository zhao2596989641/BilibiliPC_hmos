# 2026-12-23 会话记录：Phase 1 收尾 + Phase 2 启动（P2-X 清单 / P2-0 IS_OHOS）

> 线：主对话｜Phase 1 ✅ Go（暂停恢复/前后台待验收）；Phase 2 开始。

## 一、Phase 1 收尾

- 主人 2026-12-23 反馈：启动、登录（修复后立即刷新）、首页、点视频、播放、全屏、小窗均正常；暂停几分钟后恢复、切后台/回前台留待后续验收。
- 移除诊断 preload，仅保留 `fix(window-replace v1)`：asar 79,070,019 B / md5 `6eba83c9…` / sha256 `a763634a…`；signed HAP 310,008,342 B。
- 写 Phase 1 Go/No-Go 报告：`docs/reports/PHASE1-GoNoGo.md`（结论 GO，不回退 v37）。
- 待验收项记入 `docs/TASKS.md` §八：P1-A 暂停恢复、P1-B 前后台。

## 二、Phase 2 启动

### P2-X 旧壳补丁分类与 v40 差距（`docs/reports/PHASE2-shell-feature-inventory.md`）

- 旧壳 `fix/feat/perf` 标记 477 处（旧文档写 430 是早期值）；粗略分布：`MediaSessionAdapter` 92、`WebAbility` 60、`AppWindowAdapter` 57、`ContinuationShareAdapter` 42、`ShareMetaService` 30、`Index.ets` 29、`StatusBarManager` 23、`SystemFloatingWindowAdapter` 16、`SubWindowAdapter` 10 等。
- web_engine ets/ts 文件：v40 官方 140 vs 旧壳 134；仅 v40 有 21 个（ContinueAbility、HideKeeperContext、AutoUpdater/Battery/EtsBridge/Geolocation/NativeMessaging/NetConnection/Ocr/PowerMonitor/ScreenlockMonitor 等适配器 + AbilityIdController）；仅旧壳有 15 个（MediaSessionAdapter、ContinuationShareAdapter、ShareMetaService、PasteBoardApadter、PopupWindowAdapter、QuickBarProgress/QuickBarTasks、ScreenshotAdapter、BaseWindowAdapter、CommandLineAdapter、PopupWindowManager、MessageBox 及 bind）。
- v40 官方已有：ShareAdapter、ContinueAbility、SystemFloatingWindow、StatusBar、Tray、SubWindow、Display、权限、通知、打印等；**无 AVSession/MediaSession、QuickBar、截图/剪贴板适配器、弹窗管理**。
- Phase 2 顺序：P2-0 IS_OHOS → P2-1 AVSession（最高）→ P2-2 接续/分享 → P2-3 剪贴板/截图/快捷栏/弹窗 → P2-4 窗口/三键/托盘/主题/开屏 → P2-5 其余（应用分身/下载通知/广告屏蔽/自愈）。

### P2-0 IS_OHOS 注入（已构建，待验证）

- 补丁：`patches/features/2026-12-23-is-ohos-inject/`（`index.js` 的 `app/getInitInfo` 兜底：`IS_LINUX:!0` → `IS_LINUX:!1,...,IS_OHOS:!0`；`platform:"linux"` → `platform:"ohos"`）。
- 通用补丁工具：`patches/apply_patch.py <补丁目录> [asar]`（`patch.json` + `old.txt`/`new.txt`，幂等、带校验/备份；备份必须移出 resfile）。旧的 fix 目录已改为 `patch.json` + `tools/` 通用应用。
- 当前 asar：md5 `ebedae32f110bca6b3938f1722adb49e` / sha256 `9800f1f333900b0e819c2e10f587959486939e4448310c74ed6d4e3af41619dd` / 79,070,029 B（上游 + fix + is-ohos）。
- 当前 signed HAP：310,008,333 B；HAP 内 asar sha 已核对一致。
- 待主人验证：启动/登录/首页/播放/全屏/小窗无回归；观察三键/主题/托盘/阴影等是否有变化；有异常导出 hilog。

## 三、下一步

- 等主人验证 P2-0 后：开始 P2-1 AVSession（对比旧 `MediaSessionAdapter.ets` 与 v40 壳接口，出移植方案并实现）。
