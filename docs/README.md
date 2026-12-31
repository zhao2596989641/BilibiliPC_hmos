# docs/ · bilibili_PC 文档中枢

> 本目录是 `bilibili_PC` 全新项目的文档体系（2026-12-21 新写，不继承旧仓库文档正文；旧文档仍在 `../../bilibili-electron-HarmonyOS/docs/` 可查）。

> 📌 **r84（2026-12-31，1.21.2.3142 修复包）**：精选页触控修复——双击暂停/播放不再漏出下一视频声音（bpc-ctl 容器级派发 + core.js 按 target 过滤）；单击改为切换右下角「标题」按钮（状态同步）。详见 [sessions/2026-12-31-r84-selected-touch.md](sessions/2026-12-31-r84-selected-touch.md)。

> 📌 **r83（2026-12-31，1.21.2.3142）**：更新器下载保护（重试/Range 续传/大小+SHA-256 校验/429 降级/错误弹窗）、自动检查更新开关、状态栏沉浸与图标反色、插件设置卡片 UI + 深浅色跟随；本地构建完成待验；GitCode 测试 Release `v1.21.2.3142`（299 B 占位 signed）；GitHub 已推 main+tag，Release 待 PAT/网页创建。详见 `status.md` 与 `sessions/2026-12-31-r83-update-protect-settings.md`。

## 文件职责

| 文件 | 职责 |
|---|---|
| [STATUS.md](STATUS.md) | **当前状态唯一真相源**：阶段 / 基线 / 已定事项 / 待确认 / 阻塞 / 下一步 |
| [PLAN.md](PLAN.md) | 方向、选型依据、架构总览、分阶段路线与验收标准 |
| [ARCHITECTURE.md](ARCHITECTURE.md) | 分层架构、壳与 app.asar 策略、so 管控、平台限制对策、回归清单 |
| [DECISIONS.md](DECISIONS.md) | 已定决策（ADR 形式，只追加/标记废弃） |
| [TASKS.md](TASKS.md) | 待办清单（含待主人确认项、Phase 0~4） |
| [UPSTREAM.md](UPSTREAM.md) | 上游版本、链接、校验信息与更新 SOP |
| [PLAYBOOK.md](PLAYBOOK.md) | 环境、红线、踩坑速查（精简版；完整历史见旧仓） |
| LOGBOOK.md / HANDOVER-*.md | 工作日志与交接文档：**仅本地保存、不入库**（`.gitignore` 忽略；历史提交里仍有旧版本） |
| [sessions/](sessions/) | 每轮详细记录（如 `2026-12-21-project-init.md`、`2026-12-27-r43-single-decor.md`） |
| [reports/](reports/) | 专题报告（PHASE1-GoNoGo、PHASE2-shell-feature-inventory、r38-permissions 等） |
| [../NOTICE.md](../NOTICE.md) / [../LICENSES/](../LICENSES/) | 第三方组件声明与上游许可原文（msojocs bilibili-linux、5-Super-Rookie-5 壳等） |

## 接手顺序

0. **新对话先读 HANDOVER-2026-12-29.md**（项目总交接：主人原则 / 文档日志规范 / 每轮 SOP / 环境命令 / 当前状态与待办；**仅本地保存、不入库**）；专项交接见 HANDOVER-2026-12-28-pad-top.md、HANDOVER-2026-12-28-r68.md（同样本地）；最新只读审计 [reports/2026-12-29-r73-code-audit.md](reports/2026-12-29-r73-code-audit.md)；
1. 读 [STATUS.md](STATUS.md) → 确认当前阶段、待确认项、下一步；
2. 读 [TASKS.md](TASKS.md) → 看哪些任务可做、依赖什么；
3. 涉及方案/边界的改动先看 [DECISIONS.md](DECISIONS.md) 与 [ARCHITECTURE.md](ARCHITECTURE.md)；
4. 动手前后更新 STATUS / TASKS / LOGBOOK（LOGBOOK 仅本地），并在 `sessions/` 留一轮记录。

## 当前状态（2026-12-31，r82 1.21.2.3141 正式 Release 已上传核验（signed+unsigned，latest）；r78/r77/r76/r75 已验通过）

最新构建 **r82**：1.21.2.3141 / 102103141（含 r79 通知接入、r81 更新流程恢复/公共下载目录/在文件夹中显示、r82 版本比较加固）；asar 87 补丁 `53270a9b…` / 79,374,600 B；signed HAP 309,238,495 B（asset `514961`）、unsigned 307,616,389 B（asset `514962`）；GitCode 发行版 `v1.21.2.3141`（latest，tag → `403520c`）附件由主人网页上传，匿名 Range 302→206 已核验；`.bpc-update-current` 测试钩子按主人要求暂留、下个版本移除；`v1.21.2.3140` 空 Release 已撤回。

### 历史（r81/r80/r79，2026-12-30）

#### 当前状态（2026-12-31，r82 1.21.2.3141 Release 已创建 latest、附件待主人网页上传；r78/r77/r76/r75 已验通过）

最新构建 **r82**：1.21.2.3141 / 102103141（含 r79 通知接入、r81 更新流程恢复/公共下载目录/在文件夹中显示、r82 版本比较加固）；asar 87 补丁 `53270a9b…` / 79,374,600 B；signed HAP 309,238,495 B、unsigned 307,616,389 B；GitCode 发行版 `v1.21.2.3141`（latest，tag `v1.21.2.3141` → `403520c`）已创建，附件（signed/unsigned）待主人网页手动上传；`v1.21.2.3140` 空 Release 已撤回。

### 历史（r81/r80/r79，2026-12-30）

#### 当前状态（2026-12-31，r81 1.21.2.3140 已构建/测试 Release 3141 已上传，待真机验证；r78/r77/r76/r75 已验通过）

最新构建 **r81**：1.21.2.3140 / 102103140（恢复上游更新流程：检查→日志弹窗→用户点「立即更新」才下载→下载完只显示「立即安装」+「在文件夹中显示」→用户点「立即安装」才打开并退出；下载目录公共 `Download/com.lyldeer.bilibiliPC`，先 `requestDirectoryPermission` 申请权限；弹窗新增灰色「在文件夹中显示」按钮走 `system/showItemInPath`）；asar 87 补丁 `b5f9c6c0…` / 79,372,847 B；本地 signed HAP 309,240,248 B、unsigned 307,614,636 B（未上传大包）；GitCode 测试 Release `v1.21.2.3141`（latest）仅 424 B 文本占位 `哔哩哔哩-1.21.2.3141-signed.hap`（asset `514905`）；`v1.21.2.3139` 测试 Release 已撤回。

### 历史（r80/r79，2026-12-30）

#### 当前状态（2026-12-31，r80 测试版 1.21.2.3139 已构建/测试 Release 已上传，待用 3138 验证检查更新；r78/r77/r76/r75 已验通过）

最新构建 **r80 测试版**：1.21.2.3139 / 102103139（仅版本号 +1，代码与 r79 相同）；本地 asar 86 补丁 `09cb20cf…` / 79,370,290 B；本地 signed HAP 309,234,612 B、unsigned 307,612,079 B（未上传大包）；GitCode 发行版 `v1.21.2.3139`（latest，tag `e17dda3`）只上传 341 B 文本占位文件 `哔哩哔哩-1.21.2.3139-signed.hap`（asset `514838`，非真实 HAP），用于已安装 1.21.2.3138 验证「检查更新→自动下载→自动打开」；`v1.21.2.3138` 发行版已撤回（无附件，tag 已删）。

### 历史（r79，2026-12-30）

#### 当前状态（2026-12-30，r79 最新构建 1.21.2.3138 待真机验证；r78/r77/r76/r75 已验通过）

当前构建 **r79**：1.21.2.3138 / 102103138（release，**已出包待主人真机验证；未上传发行版**）；① 消息通知接入鸿蒙——补全 CPF `NotificationAdapter` 的 `CheckNotificationEnabled`/`RequestNotificationPermission` 绑定；原生三类系统通知（每周必看/关注UP主更新/主播开播）显式走 `SERVICE_INFORMATION` 服务提醒渠道（默认 OTHER_TYPES 不弹窗），app.js 不再依赖 AB 开关；② 检查更新改走 GitCode 公开 Release（4 段版本号比较、选 signed HAP、自动下载到 B 站客户端下载目录、下载完自动 `shell.openPath` 打开；复用原 UpdateService 事件与前端更新弹窗）；asar 86 补丁 `78b71a6f…` / 79,370,280 B（verify_asar PASS）；扩展补丁 2 条不变；signed HAP 309,234,623 B（`1099ca3c…`）、unsigned 307,612,069 B（`b3b5d9a3…`）；已复制 Download；见 [sessions/2026-12-30-r79-notify-update.md](sessions/2026-12-30-r79-notify-update.md)；当前真相以 [STATUS.md](STATUS.md) 为准。

### 历史

#### 当前状态（2026-12-29，r78 最新构建 1.21.2.3137 已验通过；r77/r76/r75 已验通过）

当前构建 **r78**：1.21.2.3137 / 102103137（release，**主人 2026-12-29 23:5x 反馈「OK啦，辛苦鲸鲸啦，没啥问题了」核验通过**）；热门（综合热门/每周必看/入站必刷/排行榜）、动态、收藏等页面 BiliVideoCard 卡片长按显示「稍后再看」——preload 补丁 `patches/fixes/2026-12-29-r78-card-longpress`：CSS 通用 `.bili-video-card.bpc-longpress-hover` 显示 `.bili-watch-later`/隐藏遮罩，`cardAt` 回退匹配 `.bili-video-card`（须含 `.bili-watch-later`；无 `.video_card--more` 不弹三点菜单）；asar 84 补丁 `f14ee0cf…` / 79,350,072 B（verify_asar PASS；preload 262,421 B / delta 227,067）；扩展补丁 2 条不变；signed HAP 309,208,668 B（`afce96fa…`）、unsigned 307,588,873 B（`47b31a68…`）；已复制 Download；GitCode 发行版 `v1.21.2.3137`（latest）已上传（2026-12-29 23:59–12-30 00:05）：tag `v1.21.2.3137` → `2e0ed8a`；release `1.21.2.3137（r78）`、`release_status: latest`（`/releases/latest?type=latest` 复核 = `v1.21.2.3137`）；附件 signed 309,208,668 B（asset `510577`）/ unsigned 307,588,873 B（asset `510581`），匿名 Range 302→206 校验一致；见 [sessions/2026-12-29-r78-card-longpress.md](sessions/2026-12-29-r78-card-longpress.md)；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r77**：1.21.2.3136 / 102103136（release，**主人 2026-12-29 23:2x 反馈「OK，没啥问题了」核验通过**）；冷启动隐藏 input 唤醒输入法修正——`render/assets/index.458ec876.js` 主界面入口 `mc()` 的离屏隐藏 input 启动 `focus()`/200ms `blur()` 会触发虚拟键盘；补丁 `patches/fixes/2026-12-29-r77-startup-ime` 保留 focus/blur 时序，加 `readOnly=!0` + `inputmode="none"` 抑制；asar 83 补丁 `5c7be749…` / 79,348,735 B（verify_asar PASS；index.458ec876.js 534,114 B / delta +408）；扩展补丁 2 条不变；signed HAP 309,210,004 B（`c38d962a…`）、unsigned 307,587,536 B（`3c71000d…`）；已复制 Download；GitCode 发行版 `v1.21.2.3136` 已上传后按主人指示撤回（2026-12-29 23:4x：删除 signed/unsigned 附件 + 删除 tag `v1.21.2.3136`；release 查询 404；`latest` 恢复 `v1.21.2.3121` 并补回 latest 标记）；见 [sessions/2026-12-29-r77-startup-ime.md](sessions/2026-12-29-r77-startup-ime.md)；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r76**：1.21.2.3135 / 102103135（release，**主人 2026-12-29 22:5x 反馈「可以了」核验通过**）；播放页顶栏「扩展功能/弹幕时间轴」图标改 `currentColor` 跟随播放页主题、`.text` 显式继承字体/颜色、图标右距 4px、`.extension` 左距 10px 与箭头组左间距对齐；扩展补丁 `bilibili.css`（extension_patches 2 条）；asar 82 补丁 `41c6ed02…` / 79,348,552 B（verify_asar PASS，未变）；signed HAP 309,210,187 B（`0b1753aa…`）、unsigned 307,587,353 B（`e5a57424…`）；已复制 Download；发行版未上传；见 [sessions/2026-12-29-r76-player-header-buttons.md](sessions/2026-12-29-r76-player-header-buttons.md)；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r75**：1.21.2.3134 / 102103134（release，**随 r76 包验证通过**）；触控模式右侧栏小把手 `.btn-toggle-panel` 改为与控制栏 `data-ctrl-hidden` 同步显隐（`html.bpc-touch-input` 下控制栏可见即显示，鼠标模式不变）；1 个 preload 新补丁（总 82 补丁），asar `41c6ed02…` / 79,348,552 B（verify_asar PASS）；signed HAP 309,210,514 B（`f80dad45…`）、unsigned 307,587,027 B（`ae9639dd…`）；已复制 Download；发行版未上传（最新已上传 `v1.21.2.3121` latest）；见 [sessions/2026-12-29-r75-touch-player-handle.md](sessions/2026-12-29-r75-touch-player-handle.md)；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r74**：1.21.2.3133 / 102103133（release，**待主人平板验**）；r73 审计项修复批（A/B/C/D/T；C3 误报未动）：ArkTS 全屏/焦点/定时器/文件桥/按窗口 bpcPadFs 修复与 AppBridgeFile/PadRectUtil 复用；asar 8 新补丁（nav 主窗、PiP recover 多窗口、harmony-window-mode 状态机、fs-req 按窗口分文件、触控 A6–A9/B8/C2/C4/C9/D4-fromTouch）；工具链 T1–T5（apply_patch ops/marker + replay_all.py、verify_asar 扩展/哈希/delta、manifest 修正、pad-ui-pip v2/v3 移出）；signed HAP 309,211,266 B（`fc11f589…`）、unsigned 307,586,274 B（`53f7fe11…`）；asar `4cf99f3b…` / 79,347,799 B / 81 补丁（verify_asar PASS）；已复制 Download；发行版未上传（最新已上传 `v1.21.2.3121` latest）；见 [sessions/2026-12-29-r74-audit-fixes.md](sessions/2026-12-29-r74-audit-fixes.md)；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r72**：1.21.2.3132 / 102103132（release）；全屏/窗口状态同步（.bpc-fs-req 原生全屏文件桥，修回桌面/系统三键还原后退出/进入全屏与窗口不同步）+ 跨窗口打开内容自动置前（shiftAppWindowFocus + show 后补 focus）；signed HAP 309,201,635 B（`8c0c421b…`）、unsigned 307,579,521 B（`3187ee94…`）；asar `a45c8dc9…` / 79,341,922 B / 75 补丁 + 扩展 page.js 外部补丁；**主人 2026-12-29 20:33 反馈核验通过**，发行版未上传（最新已上传 `v1.21.2.3121` latest）；当前真相以 [STATUS.md](STATUS.md) 为准。

> r73 审计报告主对话复核：见 [reports/2026-12-29-r73-code-audit-review.md](reports/2026-12-29-r73-code-audit-review.md)（C3 为误报勿删；A1/B6/D5 表述修正；T1/T2/T4 实测确认；r72 已验通过，B1 回归未复现）。

当前构建 **r71**：1.21.2.3131 / 102103131（release）；r70 平板反馈三项修复（精选页 PiP 暂停时选当前激活视频；普通↔自由多窗 DPI 变化后播放/直播/外链窗视口重算；平板普通模式多窗口视频页返回回主页）+ 插件设置默认打开“鸿蒙设置”；signed HAP 309,201,377 B（`2b1c096f…`）、unsigned 307,571,586 B（`e10bd7a9…`）；asar `6df26aeb…` / 79,340,179 B / 68 补丁 + 扩展 page.js 外部补丁；待平板验证，发行版未上传（最新已上传 `v1.21.2.3121` latest）；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r70**：1.21.2.3130 / 102103130（release）；精选页小窗 Chromium 原生 PiP + 插件设置“鸿蒙设置”（普通模式/自由多窗·电脑模式窗口行为 单窗口/多窗口/跟随软件设置）+ 原生设置页同步；signed HAP 309,190,320 B（`b91a4249…`）、unsigned 307,566,259 B（`36d7642e…`）；asar `463f36ea…` / 79,336,788 B / 67 补丁 + 扩展 page.js 外部补丁；待平板验证，发行版未上传（最新已上传 `v1.21.2.3121` latest）；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r69**：1.21.2.3129 / 102103129（release）；r68 平板反馈四项修复（自由多窗顶部空白、PiP 返回无视频/反暂停、卡片长按 hover 自动播放、清晰度/倍速二级菜单）；signed HAP 309,173,753 B（`c5f6a334…`）、unsigned 307,542,476 B（`5e4df39d…`）；asar `f767c7fd…` / 79,318,466 B / 61 补丁；待平板验证，发行版未上传（最新已上传 `v1.21.2.3121` latest）；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r65**：1.21.2.3125 / 102103125（release）；顶部避让已通过平板实测（根容器 padding + 原生内容矩形 size 1758；全屏标志 `AppStorage.bpcPadFs`）；signed HAP 309,094,350 B（`57ec3901…`）、unsigned 307,466,231 B（`05e8d587…`）；asar `52b25866…` / 79,245,921 B / 50 补丁。**完结交接见 [HANDOVER-2026-12-28-pad-top.md](HANDOVER-2026-12-28-pad-top.md)**；发行版未上传（最新已上传 `v1.21.2.3121` latest）；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r65**：1.21.2.3125 / 102103125（release）；顶部避让：页面根容器 Stack padding-top 重新启用（bpcPadNormal/bpcSafeTopPx/bpcPadFs 全局标志，视频全屏归 0）+ r64 原生内容矩形（size 2800×1758）；signed HAP 309,094,350 B（`57ec3901…`）、unsigned 307,466,231 B（`05e8d587…`）；asar `52b25866…` / 79,245,921 B / 50 补丁。**专项交接见 [HANDOVER-2026-12-28-pad-top.md](HANDOVER-2026-12-28-pad-top.md)**；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r64**：1.21.2.3124 / 102103124（release）；顶部避让 r63 修正（`padTopInset()` 状态栏高度 + 视频全屏独立标志 `AppStorage.bpcPadFs_<xcomponentId>`；windowSizeChange/windowRectChange/WINDOW_SHOWN 回调带 inset；`applyPadWindowRect` 去 status 参数；`AppWindowAdapter` setFullscreen/unMaximize 切标志）；signed HAP 309,088,997 B（`6f0de04c…`）、unsigned 307,463,391 B（`527627c9…`）；asar `52b25866…` / 79,245,921 B / 50 补丁。**专项交接见 [HANDOVER-2026-12-28-pad-top.md](HANDOVER-2026-12-28-pad-top.md)**；当前真相以 [STATUS.md](STATUS.md) 为准。

当前构建 **r51**：1.21.2.3111 / 102103111（release）；系统返回改**文件桥**（.bpc-back-req → app.js 轮询 → webContents 历史后退）；signed HAP 309,032,728 B（`3cdac738…`）、unsigned 307,404,971 B（`0c265e41…`）；asar `2892047b…` / 79,209,397 B / 40 补丁。**交接文档见 [HANDOVER-2026-12-27.md](HANDOVER-2026-12-27.md)**；当前真相以 [STATUS.md](STATUS.md) 为准。
