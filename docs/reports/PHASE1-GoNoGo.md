# Phase 1 · 播放链路 Go/No-Go 报告（2026-12-23）

> 结论：**GO**。CPF Electron v40（Electron 40.1.0 / Chromium 144.0.7559.76 / Node 24.11.1）+ 官方 v40 `ohos_hap` 壳 + 上游 B 站 `app.asar` v1.21.2-1 可以正常启动、登录、首页、点视频、播放、全屏、小窗。无需回退 v37。保留 2 项待主人验收：暂停几分钟恢复、切后台/回前台。

## 一、验证矩阵（真机，HarmonyOS PC 2in1）

| 项 | 结果 | 证据/备注 |
|---|---|---|
| 安装、启动、主窗显示 | ✅ | 主人 2026-12-23 反馈；HAP 310,008,342 B（fix 版） |
| 登录（扫码/网页） | ✅ | 首次登录后主窗**立即刷新**为已登录（`fix(window-replace v1)` 修复后） |
| 首页/推荐流加载 | ✅ | 主人反馈；日志有 `Activate page: HomeRecommends` |
| 点视频进入播放窗 | ✅ | 主人反馈 |
| 播放（音画） | ✅ | 主人反馈 |
| 全屏 | ✅ | 主人反馈 |
| 小窗 | ✅ | 主人反馈 |
| 暂停几分钟→恢复 | ⏳ 待验收 | 主人后续测（重点观察旧仓已知的“暂停后恢复卡死”） |
| 切后台/回前台 | ⏳ 待验收 | 同上 |
| 7 个 `.node` 原生模块 | ✅ 静态 | 全部 N-API；win-x64/mac-universal/linux-x64 ELF，无 OHOS/arm64；仅在 IS_WIN/IS_MAC 或 mouse/keyboard 访问时 require；启动日志未见加载报错 |

## 二、当前基线

| 项 | 值 |
|---|---|
| 壳 | CPF v40 官方 `ohos_hap`（electron / web_engine / account_quick_login），官方零改动；仅改 bundleName `com.lyldeer.bilibiliPC`、显示名 `哔哩哔哩`、deviceTypes `2in1`、SDK 字段、EntryAbility label |
| 内核 | libelectron.so 186,990,528 B（Chrome/144.0.7559.76、Electron/40.1.0）、libadapter 7,807,136 B、libffmpeg 2,206,464 B；来源/哈希 `vendor/cpf/v40/manifest.json` |
| 应用层 | `msojocs/bilibili-linux` v1.21.2-1 上游 `app.asar`：79,069,690 B / 7,842 文件 / sha256 `33e69726…`（原始）；当前构建 = 原始 + `fix(window-replace v1)` → 79,070,019 B / md5 `6eba83c9…` / sha256 `a763634a…`；记录 `vendor/asar/v1.21.2-1/manifest.json` `local_build` |
| 补丁 | 仅 1 个：`patches/fixes/2026-12-23-window-replace-reload/`（`WindowService.replaceWindowUrl` 同 URL → `webContents.reload()`；用 `patches/apply_patch.py` 应用） |
| 配套资源 | resfile/resources 下 `app.asar`、`app.asar.unpacked`、`extensions`、`app-update.yml`、`transcribe.py`（不入库，由 `scripts/fetch-asar.sh` 复现） |
| 签名 | DevEco 自动签名（`build-profile.json5` signingConfigs；材料在 `~/.ohos/config/` 不入库） |
| 构建 | `devecocli build --product default --build-mode debug`；HAP `electron/build/default/outputs/default/electron-default-signed.hap` 310,008,342 B |

## 三、发现并修复的问题（1 个）

**登录后主窗状态不刷新（需重启才显示）**：根因 = CPF v40/OHOS 下 `webContents.loadURL(与当前相同的 URL，含 hash)` 不触发重载；上游 `WindowService.replaceWindowUrl` 在同源时直接 `loadURL(V)`（V 来自 `location.href`，与当前 URL 相同）→ 页面不重载。
修复：同 URL 时改调 `U.reload()`（`webContents.reload()`，CPF 文档标注支持）。详见 `docs/sessions/2026-12-23-phase1-login-refresh-issue.md`、`patches/fixes/2026-12-23-window-replace-reload/README.md`。

## 四、已知风险 / 后续观察

1. **暂停恢复/前后台**（待验收）：CPF 文档明确 OHOS 上 `window.hide()/minimize()` 不通知 Chromium、`--disable-renderer-backgrounding` 不支持、后台自动进入能效模式。旧仓已知“暂停几分钟后恢复卡死”。若复现，按 Phase 2 计划在壳层（前后台/可见性事件、`PowerMonitor`）+ 主进程显式暂停/恢复处理，而不是先加 preload guard。
2. **`IS_OHOS` 未注入渲染层**：上游 `index.js` 的 `app/getInitInfo` 兜底仍返回 `IS_LINUX: true`、无 `IS_OHOS`；主进程 `main/app.js` 的 `IS_OHOS` 由 `process.platform.match(/(harmony|ohos)/i)` 得 true。旧仓有 `feat(is-ohos v1)` 补丁激活上游 OHOS 适配（三键/托盘/阴影/CSS 等）。Phase 2 评估是否加入（可能作为 P2-P0 的第一项）。
3. **`.node` 无 OHOS/arm64 版本**：若后续功能路径触发 `@nut-tree/nut-js`（mouse/keyboard）会加载失败；Phase 2 注意规避/替换。
4. **签名/构建**：`electron/libs` 的 so 与 `resfile/resources` 上游运行资源均不入库；换机/新 clone 需按 `vendor/*/manifest.json` 还原。

## 五、决策

- v40 通过 Go/No-Go，**不回退 v37**。
- Phase 1 保留 2 项待验收（暂停恢复、前后台），不阻塞 Phase 2 开发。
- Phase 2 从「旧壳补丁分类迁移表（P2-X）」+「`IS_OHOS` 注入评估」开始。
