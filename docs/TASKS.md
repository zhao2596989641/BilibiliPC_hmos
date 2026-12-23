# TASKS · 待办与验收

> 状态：`[ ]` 未开始 / `[~]` 进行中 / `[x]` 已完成 / `[?]` 待主人确认。
> 每条尽量带验收判据；完成后在 LOGBOOK 记一笔。

## 一、待主人确认（Phase 0 前）

- [x] **应用显示名**：`哔哩哔哩`（已确认）
- [x] **vendor**：`lyldeer`（已确认；含义：开发厂商名称，≤255 字节、可缺省，用于“关于”页等展示）
- [x] **版本号**：`versionName 0.0.1` / `versionCode 1000000`（已确认；versionCode 保持 1000000）
- [x] **应用分身**：保留 `multiAppMode: appClone / maxCount 5`
- [x] **签名**：由主人在 DevEco 中使用自动签名（新包名需新签名材料）
- [x] **许可证**：与 linux 上游一致（MIT，Copyright (c) 2022 msojocs）；不涉及 5-Super-Rookie-5 项目内容，一切基于 linux 上游
- [x] **新 git 远端**：已添加 gitcode remote 并推送 `main`（`git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git`）

## 二、已完成（2026-12-21）

- [x] 方向决策：方案 1（Electron + CPF v40 + 官方壳基线），写入 PLAN / DECISIONS
- [x] 旧仓库迁移：根内容 + `.git` 迁入 `codes/bilibili-electron-HarmonyOS`，路径/冲突处理完成，提交 `c3b0b5a` 并推送 gitcode
- [x] 新项目骨架：`codes/bilibili_PC`（AppScope、build-profile、hvigor、oh-package、electron/web_engine 占位、2in1）
- [x] 新项目文档体系：README、NOTICE、LICENSE、docs/*（STATUS/PLAN/ARCHITECTURE/DECISIONS/TASKS/UPSTREAM/PLAYBOOK/LOGBOOK/sessions）
- [x] 本地 `git init -b main` + 初始提交（待远端）
- [x] 主人确认字段：显示名 `哔哩哔哩`、vendor `lyldeer`、版本 `0.0.1`/`1000000`、保留分身、DevEco 自动签名、LICENSE 与 linux 上游一致

## 三、Phase 0 · 最小可启动

- [x] P0-1 下载 CPF v40 发布包 `v40.0.1.20261028.2-release.zip`（385,446,137B），sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac`
- [x] P0-2 解压并检查 `ohos_hap`：electron / web_engine / account_quick_login + 资源 + 3 个 so；版本 `Electron/40.1.0`、`Chrome/144.0.7559.76`（已核对二进制字符串）
- [x] P0-3 官方 `ohos_hap` 已导入 `bilibili_PC`（electron / web_engine / account_quick_login；官方文件零改动，仅改本项目需要字段）
- [x] P0-4a bundleName → `com.lyldeer.bilibiliPC`、deviceTypes → `["2in1"]`（4 个 module.json5）；`EntryAbility_label` → 哔哩哔哩
- [x] P0-4b DevEco 自动签名（主人 2026-12-22 完成；签名材料在 `~/.ohos/config/`，不入库）
- [x] P0-5 默认 app 构建成功（signed HAP 220,399,091 B；`hap-sign-tool verify-app` 通过；HAP 内包名/版本/2in1/so/默认 app 已核对）；**真机安装启动待主人**
- [x] P0-6 记录 Phase 0（session + UPSTREAM/LOGBOOK）+ so manifest（`vendor/cpf/v40/manifest.json`：来源/sha256/大小）
- [x] P0-7 签名后 HAP 复核完成；真机安装启动 + 主窗口验证通过（2026-12-23 主人确认能正常加载网页）
- **验收**：官方壳 + 默认 app 在设备上能构建、安装、启动。

## 四、Phase 1 · 播放链路 Go/No-Go

- [x] P1-1 取上游最新 B 站 asar：最新 release 为 **v1.21.2-1**（2026-12-17）；`bilibili-asar-v1.21.2-1.tar.gz`（63,174,485 B，sha256 `337acdf7…`）已下载校验；asar 79,069,690 B / 7,842 文件 / sha256 `33e69726…` / version 1.21.2
- [x] P1-2 用上游 `app.asar`（v1.21.2-1，未打补丁）替换默认 app；signed HAP 构建成功（310,008,674 B；HAP 内 asar sha 一致）
- [x] P1-3a 真机验证：启动、首页、点视频/播放正常（2026-12-23 主人反馈）
- [x] P1-3b 登录后登录状态不刷新：根因=`webContents.loadURL(同 URL)` 不重载；已打 `fix(window-replace v1)`（同 URL 改 `reload()`）；主人 2026-12-23 验证通过
- [x] P1-4a 全屏、小窗：主人 2026-12-23 验证通过
- [ ] P1-4b 暂停几分钟→恢复；切后台/回前台：**待验收**（主人后续测）
- [x] P1-5 静态检查 7 个 `.node`：全部 N-API；win-x64 / mac-universal / linux-x64 ELF，无 OHOS-arm64；启动路径不加载（仅在 IS_WIN / IS_MAC / mouse/keyboard 访问时 require）；真机日志未见加载报错
- [x] P1-6 Go/No-Go 报告（Go）：[docs/reports/PHASE1-GoNoGo.md](reports/PHASE1-GoNoGo.md)；v40 无阻塞问题，不需要回退 v37
- **验收**：播放链路通过或明确阻塞点 + 回退方案。

## 五、Phase 2 · 壳功能重建（2026-12-23 开始）

- [x] P2-X 旧壳 477 处补丁分类迁移表 + v40 官方壳差距清单 → `docs/reports/PHASE2-shell-feature-inventory.md`
- [x] P2-0 `feat(is-ohos v1)`：index.js `app/getInitInfo` 注入 IS_OHOS/platform=ohos；主人 2026-12-23 回归通过（启动/登录/首页/播放/全屏/小窗无回归；三键/主题/托盘/阴影未见异常）
- [~] P2-1 AVSession/媒体播控（**精简重建**，待真机验收）：
  - [x] P2-1a ArkTS：新建 `web_engine/src/main/ets/adapter/MediaSessionAdapter.ets`（AVSession 会话/命令/元数据/封面 + 本地 HTTP 媒体桥 keep-alive/长轮询，40,438 B）；`AdapterModule` 绑定 + `WebAbility.onWindowStageCreate` 启动（start 幂等）
  - [x] P2-1b preload 桥：`patches/features/2026-12-23-media-bridge/`（28,106 B 精简桥段，append 模式；状态上报/命令长轮询/探针，不含旧壳 guard/warm-show/share/quickbar 等）；`patches/features/2026-12-23-sendkey/`（index.js 末尾 `window/sendKey` IPC）；`patches/apply_patch.py` 支持 append
  - [x] P2-1c 应用两补丁并构建：asar md5 `af78193b…` / sha256 `48e48056…` / 79,098,737 B；signed HAP 310,122,696 B（第一轮验收包；相对上游仅 3 文件变）
  - [x] P2-1e 第二轮修复（2026-12-23，验收结果：封面 ✅、最小化点卡片 ❌、关播放窗释放 ❌）：封面 → 壳层 `api:` 源（view/live 接口取图 → 下载解码 PixelMap）；卡片点击 → want 带 `bpcLaunchTarget=player`，`WebAbility.onNewWant` 调 `focusPlayerWindowOnLaunch()` 并跳过 second-instance；关闭播放窗 → `AppWindowAdapter.hideWindow/closeWindow` 通知 `onWindowHidden` 销毁 AVSession、`showWindow` 通知 `onWindowShown` 重新接纳；preload 状态带 `wid`（新 IPC `bpc/windowId`）；asar md5 `ac2e161f…` / sha256 `9101157f…` / 79,100,486 B；HAP 310,144,656 B（sha256 `d5a01018…`）
  - [x] P2-1f 第三轮修复（2026-12-23，待验收）：根因=**三个窗口 id 不同源**（Electron `win.id`=2 / CPF 窗口键 `browser4` / OHOS 系统窗口 id=611），v2 把 Electron id 当 ArkTS 窗口键 → `activateWindow(2)`/`restore(2)` 找不到窗口、`onWindowHidden(4)` 对不上；且卡片启动 want 未指定实例键，播放窗最小化时 `onAcceptWant` 回退到最后活跃的主窗 → 拉主窗。修复：① `bpc/windowId` 返回 `{eid, wid}`，`wid=BrowserWindow.getWindowId()`（OHOS 系统窗口 id）；preload v3 状态带 `wid`+`eid`；② `MediaSessionAdapter.resolveWindowKey` 用 `AbilityManager.getWindowIdByOriginWindow` 把 611→browser4→4；③ launch want 带 `bpcTargetWindow=browserN`，`WebAbilityStage.onAcceptWant` 直接返回该实例键（不动 cacheUniqueId 队列）；④ `AppWindowAdapter.activateWindow` 检测 `MINIMIZE` 先 `restore`；`focusPlayerWindowOnLaunch` 延迟 150/450ms 兜底聚焦；⑤ `onWindowHidden` 兜底再映射。asar md5 `7b0290b5c146ab3d23af83460bca3118` / sha256 `ac54f02459320d3d91b02a1db843197bd7e7a2f9a2042283ac5fefdcc4ab6db3` / 79,102,085 B；HAP **310,160,668 B（sha256 `8cae3da2f79d68bddb0b42f5089c17ddd497d7733cb0ef2622bf3cf328cf11f2`）
  - [ ] P2-1d 主人真机验收（第三轮：最小化点卡片唤起播放窗、关播放窗释放播控、重开恢复、无回归；已过：标题/进度/控制/hover/回归/封面/非最小化点卡片）
  - 说明：旧壳 `MediaSessionAdapter` 里混着的下载通知/碰一碰/快捷栏/托盘/开屏/主题/迷你控制等**未搬**，后续任务按需加路由与钩子；应用分身端口分段（23333 + appIndex*10）已带入但尚不分身验证
- [ ] P2-2 接续/分享/碰一碰（先验证 v40 自带 ShareAdapter + ContinueAbility；再补旧壳 share-card/share-rect/ShareMetaService 定制）
- [ ] P2-3 剪贴板/截图/快捷栏/弹窗（旧壳 PasteBoardApadter/ScreenshotAdapter/QuickBar*/PopupWindow*/MessageBox）
- [ ] P2-4 窗口/三键/托盘/主题/深色开屏/preload 注入（v40 已有基础：全屏/小窗已验证；补托盘菜单、关窗行为、主题三态、深色开屏、三键配色；**丢弃 win-show-early/warmshow/guard 等历史绕过**）
- [ ] P2-5 应用分身/下载通知/广告屏蔽/播放自愈（与 Phase 3 收敛一起；前后台先用 v40 `windowVisibilityChange` + `PowerMonitor`）
- **验收**：每项功能独立模块/补丁 + 开关 + 手测通过；官方壳核心文件尽量不改（必须改的走 `patches/` 可重放）。

## 六、Phase 3 · 应用层收敛与稳定性

- [ ] P3-1 盘点旧 asar 补丁（7 文件 + fix/feat 标记）→ 必须保留 / 可外移 / 可丢弃清单
- [ ] P3-0a **优化专题：冷启动慢**（旧壳就有）——2026-12-23 日志时间线：16:19:58 进程启动 → 16:20:06.4 `WebAbilityStage onCreate`（≈8.3s）→ 16:20:08.5 `loadURL index.html` → 16:20:14.8 首页 preload 首报（≈6.2s）→ 16:20:20.8 首页 video 就绪；**主人观察安装新包后这次启动约 5s（仍不算快，但比 8.3s 快）→ 冷启动时长波动大，不能归因为"首次安装"**；优化专题里做分段打点与缓存/预热评估（先记录，不在功能期动）
- [ ] P3-0b **优化专题：首个播放页黑屏十余秒**——2026-12-23 日志：16:20:15.7 预热播放窗（Upstream "Player window created!"）加载 player.html（renderer 启动）→ 16:20:25.4 点首个视频 `createWindow(browser4)`、窗口 25.9s 可见但黑屏 → 16:20:38.4 播放窗 preload 才首次上报、16:20:40.4 视频元素出现；**不一定是安装后首次**（主人：新版安装后启动约 5s，较上次快；需记录首次点视频耗时与复现条件）——可能首启渲染/预热窗挂接或 V8 缓存冷；待打点确认；旧壳 `fix(player-nav v1)`（复用预热窗先导航）可参考
- [ ] P3-2 新项目重写/精简 asar 工具链（patch_asar / verify_patches / verify_hap）
- [ ] P3-3 回归清单实机跑通；定位并修复冷启动“界面出来到能用”慢、播放加载慢/卡死、守卫重载白屏等（优先根因）
- [ ] P3-4 建立可重复的构建/校验/日志收集流程
- **验收**：补丁集小且断言全绿；回归清单通过。

## 七、Phase 4 · 内核掌控（按需）

- [ ] P4-1 记录 CPF 源码构建环境要求与步骤（Linux x86_64，200GB+，32GB+ RAM，command-line-tools 6.0.2.640）
- [ ] P4-2 仅在需要修改内核时启动构建；产出可复现构建记录
- [ ] P4-3 建立内核版本升级机制（v40 → v46/48/49/51）

## 八、待验收（不阻塞后续开发）

- [ ] P1-A 暂停几分钟后恢复播放
- [ ] P1-B 切后台 / 回前台（主窗/播放窗）
- [x] P2-A（第一轮已过）系统播控中心：标题/进度显示、播放/暂停、上一集/下一集、±15s、拖条、hover 不串台（2026-12-23 主人）
- [x] P2-A2a（第二轮已过）封面显示；非最小化（焦点/非焦点）时点播控卡片唤起播放窗（2026-12-23 主人）
- [ ] P2-A2b（第三轮待验收）播放窗**最小化**时点播控卡片唤起播放窗；关闭播放窗释放播控内容；重开恢复
- [ ] P2-B 换视频/切集后元数据刷新（复核）；直播页封面/标题表现记录；番剧（无 bvid）封面暂不支持

## 九、阻塞 / 风险

- 2026-12-23：Phase 1 **Go**（暂停恢复/前后台待验收）；Phase 2：P2-0 IS_OHOS 回归通过；P2-1 第一轮通过主要播控、第二轮封面通过但最小化点卡片/关窗释放未过、第三轮修复已构建待验收；性能两项（冷启动、首个播放页黑屏）入 P3 待办；暂无阻塞。
