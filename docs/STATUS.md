# STATUS · bilibili_PC 当前状态（唯一真相源）

> 最后更新：**2026-12-28 23:0x**（**r69 r68 平板反馈四项修复**（待主人平板验证）：asar **61 补丁** `f767c7fd…`/79,318,466 B（verify_asar PASS）；版本 `1.21.2.3129`/`102103129` release；signed HAP **309,173,753 B**（`c5f6a334…`）/unsigned **307,542,476 B**（`5e4df39d…`）；已复制 Download；未上传发行版。① 自由多窗顶部仍留 82px：`Index`/`NodeHandleWindow.getPadTop()` 非平板普通模式回退 LocalStorage `statusBarHeight`（启动 82 不更新）→ 改非普通模式 return 0；② PiP 返回仍无画面/反暂停：PiP 期间主窗 hide 发 `visibleChange {data:false}` → B 站 `Sa()` 把 store.isVisible 置 false，返回后主窗 show 未触发同步 → r68 只补 visibleChange true 不足；修 `handleIsWindowVisible(event,__bpcArg)` 收到 `__bpcPipRecover` 时向 surface 补发 `window/playerWindowRecover`，preload `leavepictureinpicture` 发标记（0/150/450ms）；③ 卡片长按仍触发 hover 自动播放：v5/r68 长按都派发 wrap mouseenter → 触发 B 站 inline-player 预览（600ms）；修两处去掉 wrap mouseenter（只留 `.more_dropdown` mouseenter），r69 CSS 显示 `.bili-watch-later` + 隐藏 `.bili-video-card__mask`；④ 清晰度/倍速二级菜单不弹：v5 触控 hover 屏蔽吞掉控制区兼容 mouseenter（B 站 hover 菜单靠 mouseenter 开）→ `suppressTouchHover` 对播放器控制区放行 + r69 click 兜底合成 mouseenter/点外 mouseleave。见 `docs/sessions/2026-12-28-r69-touch5-card-ctrl-pip-freemulti.md`）
> 历史：**2026-12-28 22:0x**（**r68 自由多窗/普通模式切换 + PiP 反暂停 + 卡片长按菜单 + 精选搜索框**（待主人平板验证）：asar **56 补丁** `c9625c69…`/79,310,493 B（verify_asar PASS）；版本 `1.21.2.3128`/`102103128` release；signed HAP **309,165,325 B**（`d25441e6…`）/unsigned **307,534,519 B**（`1bac9809…`）；已复制 Download；未上传发行版。① 自由多窗 ↔ 普通模式：r67 日志 21:41:04 进入 FLOATING(4) 时系统 density 2.125→1.8，Chromium 更新 display scale 但不重算现有窗口 viewport（仍 774×581，应 913×685→溢出；回普通模式仍 1556×978，应 1318×828→紧缩）；同时 `bpcPadNormal` 仍 1（根 padding 82、pad=1 不还原）。修复：`WebAbility.windowStatusChange`/`window_pcmode_switch_status` 观察 → `syncPadNormalState`（AppStorage.bpcPadNormal、立即 applyPadWindowRect/applySystemButtons/applyDecorButtonColor）；`applyPadWindowRect` 自由多窗也复位整窗（padTopInset=0）；FLOATING↔非 FLOATING 切换后 350/520/900/1070ms `nudge -1,0 / 0,0` 1px 抖动触发 OnBoundsChanged 按新 scale 重算 viewport；② PiP 返回：B 站 player `Player_Play` 中 `Ue.value || le.pause()` 的 `isVisible` 缓存 false（单窗口 surface 恢复时 CPF 未补发 visibleChange）→ CPF `main/app.js` `handleIsWindowVisible` 在 surface 可见时同步 `sendToSurface(..., window/visibleChange, true)`（新补丁 `visible-change-sync`），r67 preload 的 pip leave 触发 `window/isVisible` 后恢复播放即可保持；③ 卡片长按 420ms 直接打开 `.more_dropdown` 三点菜单（`touch-mobile-v5-r68` 派发 mouseenter、吞掉释放首击、点外 mouseleave 收起）；④ 精选页搜索框 `right:92px`（小窗按钮左右各 30px）；首页仍 28px，激活态居中覆盖；见 `docs/sessions/2026-12-28-r68-freemulti-pip-cardmenu.md`）
> 历史：**2026-12-23 17:4x**（P2-1 第三轮验收：窗口 id 映射生效前 preload 在预热窗拿不到 `getWindowId()` 而回退到 Electron id=2，`bpcTargetWindow=browser2` 不存在 → 系统新建 Ability 并弹出残留实例键 `browser4` → 重复窗口 id → **最小化点卡片闪退**。第四轮修复：wid 未解析保持 0（不再用 eid 顶替）+ 视频挂钩/可见/聚焦时重查 + ArkTS 与 onAcceptWant 双重校验目标窗口必须存在/活跃；新包 **待验收**） **2026-12-26 22:2x r40**：版本号定 `1.21.2.3101` 并发布；**2026-12-27 00:0x r41**：最小化关窗修复（纯 ArkTS，未改版本）；**2026-12-27 00:2x**：许可证改 MITNC-1.0；**2026-12-27 00:3x r42**：升版 `1.21.2.3102` 并发布。
> 修改规则：动过工程/版本/决策后立即更新本文件；过程细节放 `sessions/`。
> **收尾与版本记录（时间线）**：2026-12-26 21:34 主人决定「先改到这里」，当时构建 **r38**（HAP 310,539,737 B；asar `6c4253d7…` / 79,203,059 B，30 补丁；r34–r36 修复后主人反馈「看起来没啥问题了」，未逐项复验；后续可选优化暂缓，清单见 `TASKS.md` §十一）。 **2026-12-26 22:1x r39 终审完成 → 项目转入维护期**（只做 bug 修复/安全/上游跟进；可选 backlog 见 TASKS §十一）。 2026-12-26 22:2x r40：版本号定为 1.21.2.3101 并发布 signed/unsigned 双包。 2026-12-27 00:0x r41：最小化窗口系统叉号关不掉修复（min-close v1），壳层补 hideAbility；待主人验收。 2026-12-27 12:1x r43：单窗口模式系统三键位置对齐（single-decor v1），已发布 1.21.2.3103。 **2026-12-27 00:3x r42**：升版 `1.21.2.3102` / `102103102`（含 r41 min-close fix），signed/unsigned 双包发布到 Download 与 GitCode 发行版；`v1.21.2.3101` 发行版补 r40 旧包；许可证 MITNC-1.0；待主人验收。 2026-12-27 15:4x r44：登录窗三键只留关闭 + 网页三键源头隐藏 + 开机自启动只读（1.21.2.3104）；待主人验收。

## 一、当前阶段

**Phase 0 ✅ 完成**。**Phase 1 ✅ Go**（2026-12-23）：上游 v1.21.2-1 asar + `fix(window-replace v1)`；真机验证 **启动、登录（立即刷新）、首页、点视频、播放、全屏、小窗** 通过；**暂停几分钟恢复 / 前后台切换未专项复验**（2026-12-26 收尾后暂缓，不阻塞）。7 个 `.node` 静态检查：全为 N-API、无 OHOS/arm64 版本但条件加载（启动未见异常）。报告：[PHASE1-GoNoGo.md](reports/PHASE1-GoNoGo.md)。**Phase 2（壳功能重建）已完成**（后续细节见 §四/§五/sessions）：P2-X 旧壳 477 处补丁分类清单完成（`docs/reports/PHASE2-shell-feature-inventory.md`）；P2-0 `feat(is-ohos v1)` 主人回归通过；**P2-1 AVSession/媒体播控** 按“精简重建”落地（新 ArkTS `MediaSessionAdapter.ets` + preload 媒体桥 + `window/sendKey`/`bpc/windowId` IPC）。第一轮验收：标题/进度/播放暂停/上一集下一集/±15s/拖条/hover/回归 **通过**。第二轮验收：**封面显示通过**、其他正常；但**播放窗最小化时点卡片仍唤起主窗**（非最小化正常）、**关播放窗未释放播控**。第三轮（窗口 id 映射 + bpcTargetWindow 实例路由 + 最小化 restore）验收：**最小化点卡片闪退** → 日志定位为预热播放窗 preload 早于 Ability 创建、`getWindowId()` 返回 -1 后回退 Electron id=2 → `bpcTargetWindow=browser2` 不存在 → 系统新建 Ability 并弹出残留实例键 `browser4` → 重复窗口 id → `NodeWindowManager::HandleContentLoaded` abort。**第四轮修复已构建，**主人验收通过**（最小化点卡片正常唤起播放窗、关播放窗释放播控 OK；2026-12-23 18:0x）——**P2-1 完结**。**P2-4 开始**（后续第五/六/九/十四/十五轮验收，见 §四/sessions）：优先主题跟随系统 + 深色开屏（详见 `docs/sessions/2026-12-23-p2-4-theme-splash.md`）。冷启动慢、首个播放页黑屏十余秒两项记入 Phase 3 优化专题待办（`docs/TASKS.md` P3-0a/P3-0b）；主人观察安装新版后启动约 **5s**（比上次 8.3s 快），"仅安装后首次"假设不成立。

## 二、核心事实

| 项 | 值 |
|---|---|
| 项目目录 | `/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC` |
| 包名 bundleName | `com.lyldeer.bilibiliPC`（不冲突；旧项目为 `com.bilibili.ohos_electron`） |
| 应用显示名 | `哔哩哔哩` |
| vendor | `lyldeer`（开发厂商名称，关于页面展示；可改） |
| 设备类型 | **`2in1` + `tablet`**（2026-12-27 r45 起；electron/main、electron/ohosTest、web_engine、account_quick_login 的 module.json5 均已配置） |
| 版本 | **`1.21.2.3114` / versionCode `102103114`**（… → r48 3108 → r49 3109 → r50 3110 → r51 3111 → r52 3112 → r53 3113 → r54 3114） |
| SDK | compile 26.0.1 / target 26.0.0 / compatible 6.0.0(20)（沿用旧工程） |
| 目标内核 | CPF Electron **v40**：分支 `v40.1.0-openharmony` / 发布包 `v40.0.1`；Electron 40.1.0 / Chromium 144.0.7559.76 / Node 24.11.1 |
| 回退内核 | CPF Electron **v37**：分支 `v37.2.0-openharmony`（Chromium 138，官方标“维护中”） |
| 应用层 | `msojocs/bilibili-linux` **v1.21.2-1**（上游原包 79,069,690 B / 7,842 文件 / sha256 `33e69726…`）；当前已按 `local_build.replay_order` 打 37 个补丁（md5 `f6192e9f…` / 79,206,817 B），见 `vendor/asar/v1.21.2-1/manifest.json`（r44 新增 6 个补丁） |
| 壳基线 | CPF v40 发布包内官方 `ohos_hap` **为基线导入**（electron / web_engine / account_quick_login），之后按轮次叠加本地壳改动（r30–r43，见 sessions/当前构建行）；so 在 `electron/libs/`（不入库，见 `vendor/cpf/v40/manifest.json`） |
| 发布包校验 | `v40.0.1.20261028.2-release.zip` 385,446,137 B；sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac` |
| 构建（signed，Phase 1，历史） | `devecocli build --product default --build-mode debug` 成功（55.7s）；`electron-default-signed.hap` **310,008,674 B**（sha256 待记）；HAP 内 `resources/resfile/resources/app.asar` sha256 = `33e69726…`；`hap-sign-tool verify-app` 通过 |
| 签名 | 主人 2026-12-22 在 DevEco 自动签名；**r38 起 signingConfigs 不入库**（仓库 `build-profile.json5` 无签名；本机 `build-profile.signing.json5` 被 gitignore，`python3 scripts/build-signed.py` 临时合并构建后恢复；材料在 `~/.ohos/config/default_bilibili_PC*.{p12,p7b,cer}`，不入库；见 PLAYBOOK §五） |
| 签名构建（历史，Phase 0 默认 app 包；当前见「当前构建」行） | `electron-default-signed.hap` 220,399,091 B（sha256 `6685aae3…`）；`hap-sign-tool verify-app` → `hap verify successed!`；profile: debug / bundle-name `com.lyldeer.bilibiliPC` |
| 设备验证 | Phase 0：✅ 默认 app 启动/加载网页正常。Phase 1（v1.21.2-1 asar）：✅ 启动/登录（修复后立即刷新）/首页/播放/全屏/小窗。Phase 2：P2-0 `feat(is-ohos v1)` 回归通过（2026-12-23）；P2-1 第一轮：标题/进度/控制/hover/回归通过；第二轮：封面通过，最小化点卡片拉主窗、关播放窗未释放播控；第三轮：最小化点卡片**闪退**；第四轮：修复后**主人验收通过**（最小化点卡片唤起播放窗、关播放窗释放播控均 OK）✅；P2-4 主题/开屏第一轮：启动页深色 ✅、跟随系统 ❌、视频页启动页 logo ❌（第二轮已修待验收）；P2-4 主题/开屏第二轮：系统深浅色跟随 ✅；视频页启动页 logo 仍在 ❌（第三轮改为 OPTIONAL_SHOW 待验收）；P2-4 主题/开屏第三轮：系统深浅色跟随 ✅；播放页应用图标启动页仍在 ❌；开屏序列怪/偶发 30s 冷启动 → 第四轮修复待验收；P2-4 主题/开屏第四轮：✅ 主人 12-24 12:48 验收通过；P2-4b/c/d 第五轮已验收通过；2026-12-24~26 后续轮次（托盘/直播/性能/审查/播控/托盘三项/预览卡片等）见 sessions 与 LOGBOOK；主人 2026-12-26 21:1x 反馈 r34–r36 包「看起来没啥问题了」（未逐项复验） |
| r40 发布（旧，2026-12-26 22:2x；GitCode 发行版 v1.21.2.3101 已补附件）：版本号定名 + 发布，2026-12-26 22:2x） | **versionName `1.21.2.3101` / versionCode `102103101`**；resfile `app.asar` = 上游 v1.21.2-1 + 30 补丁（asar 与 r36–r39 相同）；**md5 `6c4253d77a3d52c50633ed3347285a9b` / sha256 `3cfe64f7…` / 79,203,059 B**；r40 仅改 `AppScope/app.json5` 版本字段 + 文档（无壳/asar 改动）；signed HAP **310,538,766 B**（sha256 `f6c2b15f9f435e9d919bfa3eade7f6341109b0687fcbff8c3999fb47bf1cdbb0`）；unsigned HAP **308,917,834 B**（sha256 `bae179a5ee08b0d9b8345a9dc9c8627d51d22f2c309d3769c2f03b8de5175a7d`）；已发布 `Download/com.lyldeer.dshdesktop/Bilibili-PC/`；见 `docs/sessions/2026-12-26-r40-version-release.md` |
| 当前构建（r69：r68 平板反馈四项修复，2026-12-28，待主人平板验） | **versionName `1.21.2.3129` / versionCode `102103129`**；内容 = r68 + ① `getPadTop()` 非平板普通模式返回 0（修自由多窗顶部 82px 空白）；② `main/app.js` `handleIsWindowVisible` 第 2 参 `__bpcPipRecover` → 可见时向 surface 补发 `window/playerWindowRecover` + preload `leavepictureinpicture` 发标记（修 PiP 返回无画面/反暂停）；③ v5/r68 卡片长按去掉 wrap `mouseenter`（防 hover 自动播放）+ r69 CSS 显示稍后再看/隐藏统计遮罩；④ v5 `suppressTouchHover` 对播放器控制区放行 hover 兼容事件 + click 兜底合成 mouseenter/点外 mouseleave（修清晰度/倍速二级菜单）；asar md5 `f767c7fd7e396849dcfb2487c67037b1` / sha256 `8f110911413934f629cc43899a90426b3a4a8f99d81a2f4c715987a16d871ba0` / 79,318,466 B / 61 补丁；**signed HAP 309,173,753 B**（sha256 `c5f6a334ab97292f472599c304a76ce13c87f2fb79e3baaa913072338f8ce848`）/unsigned **307,542,476 B**（sha256 `5e4df39dfd489cfd53f0838bb36f72fe7fecc9c7dc31a4d88d135fd2a5d2748e`）；见 `docs/sessions/2026-12-28-r69-touch5-card-ctrl-pip-freemulti.md` |
| 当前构建（r54：触屏适配·视频页触屏手势，2026-12-27，待主人平板验） | **versionName `1.21.2.3114` / versionCode `102103114`**；内容 = r53 + 视频页触屏手势（core.js `__bpc_touch_mode` → B 站 onlyTouchMode；preload touch-gestures：视频区竖滑左半屏亮度 `/touch?type=brightness` → `AppWindowAdapter.setWindowBrightness`，右半屏系统音量 `/touch?type=volume` → `AppStorage.bpcTouchVolLevel` → 页面 `AVVolumePanel`（隐藏系统条）+ HUD；tap/横滑/双指走 B 站 Hammer）；asar md5 `a2eecff8bd859e7a4e287148c438a199` / sha256 `4725b65ef2c473ead5f2c576ec5fb79d4a5753b8b9ab68ca35faf6f03cd485e8` / 79,230,545 B / 44 补丁；**signed HAP 309,064,321 B**（sha256 `03c7f8138eb4a8af61fbd3d128ac4c5ae535570b46cc6693002a780993a6811c`）/unsigned **307,438,915 B**（sha256 `aff877699fb43aee1d6781cac4c631b60c0a93ee6003d8b04409ddb5f1ea6afa`）；见 `docs/sessions/2026-12-27-r54-touch-gestures.md` |
| r53 历史发布（返回一次触发 + 页内浮层关闭，2026-12-27，主人 22:11 确认无问题；GitCode 发行版 v1.21.2.3113（latest）已上传 signed/unsigned） | **versionName `1.21.2.3113` / versionCode `102103113`**；内容 = r52 + app.js 42 补丁 `2026-12-27-back-overlay-once`（只轮询应用级 cache 单路径 + 命中删 cache/files + 启动清残留；主窗无 surface 先 `executeJavaScript` 关消息侧栏/二级页/alert/确认框/搜索面板/菜单浮层，无浮层才 `navigationHistory.goBack`，仍无历史才 `minimize`；多窗口非主窗无历史 `close`）；asar md5 `77fa74d5d1f2064c71a17f085d472d47` / sha256 `0c0bd19ae7fa7a648434d0cb91d35a025e9ef4f6e89aa53dc42468194daed783` / 79,215,665 B / 42 补丁；**signed HAP 309,041,728 B**（sha256 `3a3b64d7bff942628a8b48fe05931e0f87350bae4dc5c48031bf9aa163eb84eb`）/unsigned **307,412,355 B**（sha256 `ee8e458dd7c09ed13817515b59e24d372dbf3583986fd4b5c2429e5cefd7c29a`）；见 `docs/sessions/2026-12-27-r53-back-once-overlay.md` |
| r52 历史构建（系统返回文件桥 v2，2026-12-27，已被 r53 取代，未上传发行版） | **versionName `1.21.2.3112` / versionCode `102103112`**；内容 = r51 + 返回文件桥修复（`BackRequestFile` 写 ability 级+application 级 4 路径；app.js 41 补丁 v2：单窗口 surface→`closeBySurface` 回主页面 / 主窗 `navigationHistory.goBack` / 无历史 `minimize` 回桌面 / `[back]` 日志）；asar md5 `cf5db990bebfd372e75a57cead29fd39` / sha256 `838af12fa3cb590e10f9ecb423cea8a49b008aefe8b93817f1b4156234952e92` / 79,210,929 B / 41 补丁；**signed HAP 309,030,082 B**（sha256 `add8a763701b78c6992ef34c882a27b44c1c0723fe787a0e16ab1d0f6daddf11`）/unsigned **307,407,619 B**（sha256 `382c968708def6db68111e9bfeb51c713c91275a2da2c67562cbc095b109b926`）；见 `docs/sessions/2026-12-27-r52-back-file-bridge-v2.md` |
| r51 历史构建（系统返回文件桥 v1，2026-12-27，未上传发行版） | **versionName `1.21.2.3111` / versionCode `102103111`**；内容 = r50 + 系统返回改 `.bpc-back-req` 文件桥（app.js 80ms 轮询 → webContents 历史后退）；asar md5 `2892047b818f856a2f79eed59a57d0e8` / 79,209,397 B / 40 补丁；**signed HAP 309,032,728 B**（`3cdac7388407252b0aa55644faeb03c294012ea2786613261f099f9177d0ce5a`）/unsigned **307,404,971 B**（`0c265e4140878e1fd20740c366f3d0823cba9f1d0d335e3d06cebb5921d44abd`）；见 `docs/sessions/2026-12-27-r51-back-file-bridge.md`、**`docs/HANDOVER-2026-12-27.md`** |
| r42 历史发布（2026-12-27 00:3x；GitCode 发行版 v1.21.2.3102 已上传 signed/unsigned） | **versionName `1.21.2.3102` / versionCode `102103102`**；内容 = r41 最小化窗口系统叉号关不掉修复 min-close v1（`MediaSessionAdapter.knownPlayerWindows` + `WebAbility.onPrepareToTerminate` 延迟 200ms 调 `AppWindowAdapter.hideIfMinimized`→`hideWindow`→`hideAbility`）+ 许可证 MITNC-1.0（r40 版本规则）；asar = 上游 v1.21.2-1 + 30 补丁（不变）：**md5 `6c4253d77a3d52c50633ed3347285a9b` / sha256 `3cfe64f7d498b89e641a065458925207a634c6756f5c91d9d92dfe7fd0cf7fc9` / 79,203,059 B**；signed HAP **310,548,886 B**（sha256 `10ce5494e520ef59c41e211e041b82fb418403876436b27af53a4f844bf92f69`）；unsigned HAP **308,924,098 B**（sha256 `bf36610da1e9da475e276ebff069271318f88655c796522d8b45327cf49adcb7`）；发布：`Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3102-{signed,unsigned}.hap` + GitCode tag/发行版 `v1.21.2.3102`（附件同名）；见 `docs/sessions/2026-12-27-r42-version-release.md` |
| r41 历史构建（min-close v1，未单独发布） | versionName `1.21.2.3101` / versionCode `102103101`；asar 不变 `6c4253d7…`/79,203,059 B；signed HAP 310,548,887 B（sha256 `7b57c9e8…`）、unsigned 308,924,098 B（`4d145880…`）；已被 r42 升版覆盖，见 `docs/sessions/2026-12-27-r41-min-close.md` |
| git | 本地 `main` 已推送远端 `gitcode`：`git@gitcode.com:zhao2596989641/BilibiliPC_hmos.git` |
| 旧仓库 | `../bilibili-electron-HarmonyOS`（根迁移提交 `c3b0b5a`，已推 gitcode；旧内容完整保留） |

## 三、已定方向（摘要，详见 DECISIONS / PLAN）

1. **方案 1**：Electron 应用 + CPF v40 + 以官方 v40 壳为基线的薄壳重建；不采用 ArkWeb（无法对接 CPF 内核、且等于另起炉灶）。
2. **不照搬旧壳 430 处 `fix/feat` 补丁**：按“业务必需 / 平台适配 / 历史绕过（丢弃）”分类后，只在新壳上重写必需功能。
3. **app.asar 尽量少 patch**：优先外移到 preload / 壳；必须 patch 的走补丁工具 + 断言验证。
4. **so 管控**：锁定版本 + manifest（来源/大小/sha256）；默认用 CPF 预编译 so，需要改内核时才从 CPF 源码构建；**so 不进 Git LFS**（旧仓配额已 1.6/2.0 GiB）。
5. **许可与上游**：仓库自有内容按根 `LICENSE` 的 **MIT + NO CLAUDE License（MITNC-1.0，SPDX `LicenseRef-MITNC-1.0`）** 授权（2026-12-27 由 MIT 改；对 Anthropic, PBC 及其关联方/代表/相关自动化系统不授予任何权利）；上游 `msojocs/bilibili-linux`（MIT）、`5-Super-Rookie-5/bilibili-electron-HarmonyOS`（MIT，旧壳工程壳来源——仅工程壳；鸿蒙特性功能为本项目作者开发）与 CPF/Electron/Chromium 等第三方仍保留各自原许可，MIT 文本见 `LICENSES/`（msojocs、5superrookie5 两份）、`NOTICE.md`；应用层一切以 `msojocs/bilibili-linux` 为上游，壳层以 CPF 官方 v40 为基线 + 旧壳/新写特性，详见 README §六 鸣谢（2026-12-27 更正：此前「不涉及 5-Super-Rookie-5」表述有误）。
6. **签名**：由主人在 DevEco 中用自动签名完成（新包名需新签名，旧证书不通用）。
7. **平台限制显式处理**：OHOS `window.hide()/minimize()` 不通知 Chromium、`--disable-renderer-backgrounding` 不支持；后台/前台状态在壳与主进程里显式同步，不靠 preload guard 兜底。

## 四、待主人协助 / 待验收

- [x] **2026-12-26 收尾**：主人决定「先改到这里」；r37/r38 已构建待安装验收；更早的逐项待验收（如 P1 暂停恢复）暂缓，不再阻塞收尾。
- [x] **DevEco 自动签名**：已完成（2026-12-22 21:25）；
- [x] **真机安装启动**：已完成（2026-12-23）；
- [x] **登录后状态不刷新**：已修复（`fix(window-replace v1)`），主人 2026-12-23 验证通过；
- [~] **暂缓（2026-12-26 主人先改到这里）P1**：暂停几分钟后恢复播放、切后台/回前台（未专项复验；不阻塞收尾）。
- [x] **P2-1 第一轮验收（2026-12-23 主人）**：标题/进度显示正确；播放/暂停、上一集/下一集、±15s、拖条正常；点卡片能拉起应用（但拉的是主窗）；hover 预览不串台；启动/登录/首页/播放/全屏/小窗回归正常。
- [x] **P2-1 第二轮验收（2026-12-23 主人）**：封面显示正常；标题/进度/控制/hover/回归无问题；**播放窗在前台（非最小化，无论焦点）点卡片可唤起播放窗**；**最小化时点卡片唤起主窗**（未过）；**关播放窗未释放播控**（未过，主人：量力而行）。
- [x] **P2-1 第三轮验收（2026-12-23 主人）**：最小化播放窗后点播控卡片 → **应用闪退**（SIGABRT；日志 `logs/cppcrash-com.lyldeer.bilibiliPC-20020387-20261223171412760.log` + `logs/This PC-1798017279-hilog.txt`）。根因：预热窗 preload 早于 Ability 创建，`getWindowId()` 返回 -1 → v3 回退 `eid=2` 当 wid → `bpcTargetWindow=browser2` 不存在 → 系统新建 Ability 并弹出残留实例键 `browser4` → 重复窗口 id → `NodeWindowManager::HandleContentLoaded` abort。
- [x] **P2-1 第四轮验收（2026-12-23 主人）**：**通过**——播放窗最小化后点播控卡片正常唤起播放窗（不闪退）；关闭播放窗释放播控中心内容 OK；其余无回归。原待验收项：① 播放窗**最小化**后点播控卡片 → 播放窗恢复/前置、**不闪退**；非最小化（焦点/非焦点）仍正常；② 关闭播放窗 → 播控中心内容释放（卡片消失/清空），重开播放窗/视频后恢复；③ 封面/标题/进度/控制/hover/回归无退化。当前 HAP **310,154,713 B**（asar md5 `4d6145567c23f59c764f1e7af1aa7301` / sha256 `d431faaebd843b1a6ba1fe180ed0ce5fc5af8c5cfa916cba79548157009e21ad` / 79,104,304 B）。日志关键字见 session §11.5（应看到 `wid=…->4`、`setLaunchAbility ok (playerWid=4, known=true, …)`、`onAcceptWant -> bpcTargetWindow browser4`，**不应再出现**新的 `WebAbility onCreate` / `get unique id: browser4` / `Ability already created`）。
- [x] **P2-4 主题/开屏 第一轮验收（2026-12-23 20:36 主人）**：**部分通过**——① 启动页**确实是深色了** ✅；② 软件内「跟随系统」颜色模式**不生效** ❌（→ 第二轮修）；③ 视频页刚启动时有「鸿蒙默认的开屏 logo」❌（→ 第二轮修）；其余暂无问题。日志 `logs/This PC-1798029353-hilog.txt`。
- [x] **P2-4 主题/开屏 第二轮验收（2026-12-23 21:33 主人）**：**系统深浅色跟随已通过** ✅（probe：`theme=startup win=player … shell=dark … rawSys=dark`；hilog `applied dark window=main` / `persisted MainWindowTheme=system`）；**播放页仍有开屏 logo** ❌（→ 第三轮修：`startWindowType` 改 `OPTIONAL_SHOW`）。日志 `logs/This PC-1798032718-hilog.txt`。
- [x] **P2-4 主题/开屏 第三轮验收（2026-12-23 22:17 主人）**：**部分通过**——系统深浅色跟随已通过 ✅；**播放页仍有开屏 logo** ❌（粉色圆角矩形应用图标，即 `module.json5` 的 `startWindowIcon`）；开屏序列仍怪（启动页→长黑→白闪→网页大 logo→首页）；有一次冷启动 30+ 秒。日志 `logs/This PC-1798035267-hilog.txt`、`This PC-1798035083-hilog.txt`。
- [x] **P2-4 主题/开屏 第四轮验收（2026-12-24 12:48 主人）**：**通过**——「看起来没什么大问题了」；播放页不再有粉色应用图标、开屏序列/白闪修复通过。P2-4a 完结。
- [x] **第五轮验收（2026-12-24 18:56 主人）**：通过——「看起来没啥大问题」（三键/托盘/关窗/预热包整体验收通过）。
- [x] **第六轮验收（2026-12-24 19:53 主人）**：开屏末尾大 logo、全屏悬停标题栏/任务栏 **通过**；未读系统通知暂缓验收（没人发消息）。
- [x] **第九轮验收（2026-12-24 20:4x 主人）**：**通过**——「系统三键验收完毕，没啥问题」；系统三键 + 小窗关闭 × 跟随播放控件显隐 完结（P2-4b2 done）。
- [x] **第十一轮验收（2026-12-24 22:0x 主人）**：广告屏蔽 v4（播放页相关推荐上方广告修复）**通过**；下载进度圆环通知、QuickBarProgress 同包未提出异议。
- [x] **第十二轮验收（2026-12-24 22:2x 主人）**：P2-2 碰一碰/分享/接续 **通过**（「碰一碰没问题」）；直播页首次点击不出窗口另开第十三轮修复。
- [x] **第十三轮验收（2026-12-24 22:3x 主人）**：直播窗首点即出、碰一碰直播正常不串味，**通过**。
- [x] **（历史，已由后续轮次覆盖）第十四轮（2026-12-24 22:4x）**：托盘图标换旧壳高清单色版（tray_white/tray_black）；托盘右键菜单去掉「退出应用」；P2-3 四项说明已给（剪贴板/截图不需要，弹窗 v40 DialogAdapter 已有，快捷栏仅缺 QuickBarTasks）。当前 HAP **310,514,013 B**（asar md5 `ec5e93c5…` / sha256 `3caa2f0b…` / 79,177,490 B）。
- [x] **（历史，已由后续轮次覆盖）第十五轮（2026-12-24 23:0x）**：快捷栏（Dock 图标）右键「首页/动态/历史记录/稍后再看」；托盘菜单顶部三项随播放窗/直播窗显隐（最小化也算，关闭后消失）；「静音/取消静音」双向生效。当前 HAP **310,528,615 B**（asar md5 `83e8be81…` / sha256 `f9ce7771…` / 79,178,464 B）。
- [x] **（历史，已由后续轮次覆盖）第十六轮（2026-12-24 23:1x）**：关闭播放窗后托盘三项消失（播控中心 hidden 判定 + preload forceClose gone）；直播页 show 后 400ms 再 loadURL + did-fail-load 重试/日志。当前 HAP **310,534,235 B**（asar md5 `e4536a60…` / sha256 `d5c56f45…` / 79,180,353 B）。
- [x] **（历史，已由后续轮次覆盖）第十七轮（2026-12-25 00:3x）**：冷启动托盘右键不再先出现播放三项（默认 2 组 5/2），开播放/直播窗后 ≤1s 出现、关窗 ≤5s 消失，偶发残留修复。当前 HAP **310,533,717 B**（asar md5 `e4536a60…` / 79,180,353 B）。
- [x] **快捷栏右键验收（2026-12-25 00:30 主人）**：通过（「右键快捷栏没问题，验收完毕」）；直播页加载慢归明日性能优化专项。
- 安装命令（同签名覆盖安装即可）：
  ```bash
  hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
  ```
  验证后如异常，导出 hilog 到 `codes/bilibili_PC/logs/`，并告知现象与时间点。

已确认（2026-12-21）：应用显示名 `哔哩哔哩`；vendor `lyldeer`；版本 `0.0.1` / versionCode `1000000`；应用分身保留（appClone / maxCount 5）；签名用 DevEco 自动签名；（2026-12-27 更正：曾写「不涉及 5-Super-Rookie-5 项目内容」，实为旧壳工程壳源自该仓库（仅工程壳；旧壳鸿蒙特性为本项目作者开发）→ 已改在 README §六 鸣谢与 NOTICE 承认并附 MIT 原文）。（许可证：2026-12-21 曾与 linux 上游一致为 MIT；**2026-12-27 起仓库自有内容改为 MITNC-1.0**，见 `LICENSE`、DECISIONS D-017；上游仍为 MIT。）

## 五、Phase 0（✅ 完成）与 Phase 1（✅ Go）

Phase 0 全部通过：
- [x] 下载校验 CPF v40 发布包（sha256 `5268fe3c…`）；官方 `ohos_hap` 导入；
- [x] bundleName `com.lyldeer.bilibiliPC` / 显示名 `哔哩哔哩` / `deviceTypes ["2in1"]`；
- [x] DevEco 自动签名 + signed HAP 构建（220,399,091 B，`verify-app` 通过）；
- [x] 真机安装启动通过（默认 app 加载 `https://cn.bing.com`）。

Phase 1（✅ Go，2026-12-23）：
- [x] 下载校验上游 `bilibili-asar-v1.21.2-1.tar.gz`（63,174,485 B，sha256 `337acdf7…`）；
- [x] 上游 `app.asar` + 配套资源放入 resfile；默认 app 归档到 `vendor/cpf/v40/default-app/`；
- [x] 真机：启动/首页/点视频/播放/全屏/小窗通过；登录后状态不刷新已修复（`fix(window-replace v1)`，同 URL 改 `reload()`）；
- [x] `.node` 静态检查（7 个 N-API，条件加载，无 OHOS/arm64 版本；启动日志无加载报错）；
- [x] Phase 1 Go/No-Go 报告：[docs/reports/PHASE1-GoNoGo.md](reports/PHASE1-GoNoGo.md)；
- [ ] 待验收：暂停几分钟恢复、切后台/回前台（主人后续测）。

Phase 2（开始）：
- [x] P2-X 旧壳 **477** 处补丁分类迁移表 + 官方 v40 壳差距清单：[docs/reports/PHASE2-shell-feature-inventory.md](reports/PHASE2-shell-feature-inventory.md)；
- [x] P2-0 `feat(is-ohos v1)`：已打并构建；主人 2026-12-23 回归通过（启动/登录/首页/播放/全屏/小窗无回归；三键/主题/托盘/阴影未见异常）；
- [x] P2-1 AVSession/媒体播控：**精简重建**已落地并**验收通过**（2026-12-23 第四轮：最小化点卡片唤起播放窗、关播放窗释放播控均 OK）；第一轮通过主要播控能力，第二轮封面通过、卡片最小化/关窗释放未过，第三轮最小化点卡片闪退（已定位并修），**第四轮验收通过**——新 `web_engine/src/main/ets/adapter/MediaSessionAdapter.ets`（AVSession 会话/命令/元数据/封面 + 本地 HTTP 媒体桥 keep-alive/长轮询；封面 `api:` 源调 view/live 接口取图；`resolveWindowKey` 把系统窗口 id 映射成 `browserN`；`isKnownWindowKey` 校验目标窗口存在后才写 `bpcTargetWindow`；卡片 want 带 `bpcLaunchTarget=player`+`bpcTargetWindow=browserN`；`onWindowHidden/onWindowShown` 关窗释放/重开恢复）；`patches/features/2026-12-23-media-bridge/`（preload 追加 32,707 B v4 桥段，状态带 `wid`/`eid`，wid 未解析保持 0，视频挂钩/可见/聚焦时重查）；`patches/features/2026-12-23-sendkey/`（index.js 末尾 `window/sendKey` + `bpc/windowId` 返回 `{eid,wid}`）；`AppWindowAdapter` hideWindow/closeWindow/showWindow 通知转译层 + `activateWindow` 最小化先 `restore`；`WebAbility.onNewWant` 识别 `bpcLaunchTarget=player`；`WebAbilityStage.onAcceptWant` 识别 `bpcTargetWindow` 且仅当该窗口键活跃时返回实例键；`GlobalThisHelper.hasActiveBrowserId` / `StringStack.contains` 新增；`patches/apply_patch.py` 新增 append 模式；详见 `docs/sessions/2026-12-23-p2-1-avsession.md` §十一；
- [x] P2-2 接续/分享：已移植 ContinuationShareAdapter + ShareMetaService；碰一碰/分享/接续主人 2026-12-24 第十二轮验收通过（见 sessions / LOGBOOK）；
- [x] P2-3 快捷栏（QuickBarTasks 右键导航）已实现并经 2026-12-25 快捷栏右键验收；剪贴板/截图主人确认不需要；弹窗用 v40 DialogAdapter；
- [x] P2-4 窗口/三键/托盘/主题/深色开屏/preload 注入：第五/六/九/十四/十五轮已验收通过（细节见 sessions 与 LOGBOOK）；
- [~] P2-5 应用分身保留（未专项验收）；下载通知（第十一轮）、广告屏蔽 v4（第十一轮）验收通过；

## 六、Phase 4 · 性能优化（2026-12-25 起；历史过程记录，r29/r30 已完成主要项，2026-12-26 收尾后剩余可选项暂缓）

- [x] 方案 v1 + bug 对话审查 + 回复/v2：`share/2026-12-25-perf-plan-v1-{lead,review-bug,reply-lead}.md`（共享目录，主人不传话）。
- [x] **E0 冷启动空档修复**（2026-12-25 12:34 构建，待验收）：preload 的 `ipcRenderer.sendSync('bili/bridgePortInfo')` 无主进程 handler → 阻塞渲染进程 5.2~5.7s（三份日志实证；`/index.html`→首个 `/assets/*` 空 6.14s）；已删除该同步 IPC；加 `[mb-t]` 尾段打点（http/portinfo/agent + `bridgeport ...&tailms=`）；新增 `tools/perf-report.py`。预期冷启动 10.9~12.3s → ~5.5~6.5s。
  - asar **79,181,218 B** / md5 `7fda65b621bd35c024f9e186f85db211` / sha256 `b8ceb1c1c8017b390f21000d06a7a03ffe7c19cd984f7f06e43218fdf372ef91`；preload **131,493 B**；HAP **310,532,852 B** / sha256 `9db595afaf02ead5ac2647140f24a59773021cf05725c3165b793bb01689a4fd`；备份 `/tmp/bpc-backups/app.asar.bak-e4536a60`。
- [ ] 待做（v2 计划）：M1 perf-report 已完成；M2 打点（player/live 阶段）→ O1–O3 降频/日志清理 → O4 本地服务器缓存（P2，~1s）→ O5 启动期清理 → E1 直播加载专项 → E2–E5。
- 验收（E0）：冷启动 3 次导日志；`preload end→bridgeport probe` <0.1s、`[mb-t] tailms` <50ms、`appspawn→splashReady` ~5.5~6.5s。
- [x] **E0 验证（2026-12-25 12:4x 主人 4 份日志）**：`preload end→bridgeport` 5.66/5.23/5.57s → 28/30/29/30ms；`[mb-t] tailms` 7~9ms；`appspawn→splashReady` 6.06/6.19/6.38s（12:38 那份无 splashReady 上报）；数据见 `share/2026-12-25-perf-e0-data-lead.md`。
- [x] **tray-state v4（2026-12-25 12:52 构建，待验收）**：`hasPlayerWindow` 对 `player.html` 要求 URL 带 query（排除预载空白页）；`onPageReport` 诊断日志快照旧值。asar 不变 `7fda65b6`；HAP **310,539,744 B** / sha256 `bc746921…`。
- [~] **直播加载慢探查**：`share/2026-12-25-perf-live-load-v1-lead.md`（待 bug 对话审查）；实测 Open→playing 6.16s/5.74s；方向 D1 400ms→150ms、D2 gamepad tracker、D3 打点、D4 只打点。
- [x] **直播加载 v1 回复+实施（2026-12-25 14:06 build r27）**：live-show v2（250ms + promise 重试 + did-start-loading 看门狗）、`[perf]` nav/res/video 打点、ShareMeta live prefetch 延后 2.5s、修复 player-show 补丁从未生效；asar `73c31b77…` / 79,185,343 B；preload 134,413 B；HAP **310,542,484 B**（sha256 `39426706…`）待验收；回复 `share/2026-12-25-perf-live-load-v1-reply-lead.md`。
- [ ] 待做：D2 gamepad view 延后（17 处空安全审计）；E6 Node compile cache（等 bug 给 patch）；E7 预热窗延后；O4/O1–O3/O5。
- [x] **build r28（2026-12-25 18:51）**：全屏修复（preload `fullscreenchange`→`window/setFullScreen false`；app.js `handleSetFullScreen` 700/1500/2600 三级复验；ArkTS unMaximize 重试/日志、setBounds 全屏小矩形先 recover）；Ctrl+W 关非主窗（before-input-event）；perf nav load/viewing hook 修正；ERR_ABORTED 过滤；ShareMeta live timer 去重；E6 Node compile cache（prepend index.js）。asar `6f10d063…`/79,190,172 B；preload 136,832 B；HAP **310,554,384 B**（sha256 `323df98d…`）。回复 `share/2026-12-25-perf-live-load-v2-lead.md`。
- [ ] 待做：D2 gamepad view 延后；等 bug 对 v2 的复核；E6 首启/二次冷启读数；新包验收（全屏/取消全屏/Ctrl+W/[perf]）。
- [x] **r28 验收（2026-12-25 19:2x，主人「现在看起来没啥问题了」）**：全屏/退全屏、Ctrl+W 关窗、[perf] 打点、E6 compile cache 通过；Phase 4 剩余：O1–O3（perf-p1）、O4（perf-server）、O5（perf-cleanup）、D2（perf-d2）、E7（perf-e7）、E2–E5（perf-other）、M2 player 打点/M3（perf-measure）。
- [x] **build r29（2026-12-25 19:49，Phase 4 收尾批）**：O1 LogDecorator（METHOD_LOG_ENABLED=false+safeStringify）；O2 decor timer 1000/500ms+401 失败记忆；O3 preload 降频（miniMode sig、checkUnread 2s、diagnose 60s、深扫 5s、winBtn 1.5s）；theme 文件 stat 缓存；E7 预热窗延后 1200ms + splashReady 260→100ms；O4（/assets immutable、ETag/304、去日志、异步读）；D2 gamepad view 延后创建 + 6 处空安全；O5 bili-helper/watchAppLog OHOS 跳过。asar `553617ab…`/79,193,840 B；preload 138,591 B；HAP **310,564,078 B**（sha256 `5d5816f7…`）。交接 `share/2026-12-25-perf-phase4-batch2-lead.md`。
- [ ] 待：bug 对话通篇复核 r29；主人验收新包（冷启动两次、E6 读数、缓存命中、直播窗、`[perf]` 日志）。
