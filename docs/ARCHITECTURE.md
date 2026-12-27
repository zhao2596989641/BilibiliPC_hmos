# ARCHITECTURE · 架构、壳策略与 so 管控

> 配套文档：[PLAN.md](PLAN.md)（路线）、[DECISIONS.md](DECISIONS.md)（决策）、[TASKS.md](TASKS.md)（待办）。
> **实施进度（2026-12-27 r45）**：Phase 0–4 已完成，项目处于维护期（r45 起 deviceTypes = 2in1 + tablet）；实际代码落点为 `electron`（entry）+ `web_engine`（HAR）+ `account_quick_login`（HAR），功能直接落在 `web_engine/src/main/ets/adapter/`、`ability/`、`application/` 等目录（未另拆 `features/*`）；app.asar 当前 v1.21.2-1 + 37 个可重放补丁（`f6192e9f…` / 79,206,817 B）；壳层部分特性参考自旧壳（旧壳工程壳框架源自 5-Super-Rookie-5；鸿蒙特性为本项目作者开发，见 README §六 鸣谢）。本文是架构基线，历史计划与最终实现的差异以 STATUS/sessions 为准。

## 一、分层

```
应用层（L1）  app.asar：上游 B 站 PC Electron 应用（main / preload / render）
                 │ 尽量不改；必须的补丁集中在 patches/ 并自动断言
运行时（L2）  CPF Electron v40：libelectron.so（Chromium 144 + Node 24.11.1）、libadapter.so、libffmpeg.so
                 │ 默认预编译；版本/哈希 manifest 管理；需改内核才源码构建
壳层（L3）     CPF 官方 ohos_hap：electron(entry HAP) + web_engine(HAR) + libadapter 绑定
                 │ 官方文件尽量零改动；我们的改动走 patches/ 可重放
功能层（L4）   features/ 独立 ArkTS 模块：接续/碰一碰、AVSession、托盘、小窗、深色、三键、截图、剪贴板…
```

## 二、壳策略：官方 v40 壳为基线，薄壳 + 独立功能模块

1. **基线锁定**：CPF v40 发布包里的 `ohos_hap`（或 `v40.1.0-openharmony` 分支）作为唯一底座；记录来源 commit + sha256。
2. **官方文件尽量零改动**：壳核心文件（Window/Ability/事件分发）只做最小补丁；我们的功能放 `features/` 并在一个注册点接入。
3. **补丁可重放**：所有对官方文件的改动放到 `shell/patches/` 或等价目录，用脚本把官方壳 + 补丁重放到新工程；升级 CPF 46/48 时自动重打。
4. **旧壳只参考**：旧壳 134 文件 / 430 处 fix/feat 补丁不整体迁移；先做分类表：
   - 业务必需：媒体会话、小窗、三键、深色开屏、接续/分享、截图、剪贴板、托盘、应用分身 → 按新架构重写为独立模块；
   - 平台适配：窗口事件、display 事件、focusable、尺寸上报 → 先看官方 v40 是否已实现；未实现再补，优先用 `NativeContext` 新接口（v40 有 `PowerMonitor`、`AcquireUniqueId`、NodeWindowManager 等 67 项）；
   - 历史绕过：早显、warmshow、sM、guard 重载 → 丢弃，在正确层重做（见 §五）。
5. **模块清单（计划）**：`electron`（entry，官方基线）、`web_engine`（HAR，官方基线）、`features/*`（接续/碰一碰、AVSession、托盘、小窗、主题/深色、窗口控制/三键、截图/剪贴板/分享）；是否拆 `account_quick_login` 待 Phase 0 看官方壳结构。

## 三、应用层（app.asar）策略

- **上游优先**：跟随 `msojocs/bilibili-linux` 最新 release 的 asar；当前 v1.21.2-1（上游原包 `33e69726…`；已叠 37 个补丁 `f6192e9f…` / 79,206,817 B，截至 r44，见 manifest）。
- **少 patch**：能在 preload / 壳 / Electron main 外部实现的，不改混淆的 `main/app.js`；必须改的用小而明确的补丁集。
- **工具与验证**：实际工具：`patches/apply_patch.py`（按 patch.json 重放）、`tools/patch_asar.py`、`tools/read_asar.py`、`scripts/verify_asar.py`（文件/哈希/补丁断言）、`scripts/fetch-asar.sh`；未沿用旧名 `verify_patches.py`/`verify_hap.py`。
- **旧 asar 补丁取舍**：先盘点旧 asar 的 7 个补丁文件与 `fix(...)` 标记，列出“必须保留 / 可外移 / 可丢弃”清单，Phase 3 收敛。

## 四、so 库管控

| 库 | 来源 | 管控 |
|---|---|---|
| `libelectron.so` | CPF Electron v40（Chromium 144 + Node） | 版本锁定；manifest 记来源、大小、sha256；需要改内核时用 CPF-Chromium v144 + CPF-Electron v40 源码构建 |
| `libadapter.so` | CPF Electron v40 OHOS 适配 | 同上；与壳的 NativeContext 接口版本绑定 |
| `libffmpeg.so` | CPF Electron v40 | 同上 |
| `libc++_shared.so` 等 | 工具链/CPF 包 | 记录来源与哈希 |

- **不进 Git LFS**：新项目不把大 so/asar 放进 LFS（旧仓配额 1.6/2.0 GiB 接近上限）；用 `vendor/cpf/v40/manifest.json` + 下载脚本/本地缓存。
- **源码构建路径（按需）**：Linux x86_64（Ubuntu 22.04，磁盘 >200GB，内存 >32GB，DevEco/command-line-tools 6.0.2.640）按 CPF 文档编译 Chromium 144 + Electron v40；成本高，仅在确实需要修改内核行为时启用。
- **现实边界**：不修改 so 时，壳/JS 层可控；要“真正掌控”内核（解码器、音频会话、后台调度）必须走源码构建 + 复现构建记录。

## 五、平台限制与已知问题对策

CPF 官方文档明确：
- `window.hide()` / `window.minimize()` 隐藏窗口**无法通知 Chromium 页面进入后台**，`backgroundThrottling` 机制无法生效；
- `--disable-renderer-backgrounding` **鸿蒙不支持**；Electron 在后台时自动进入能效模式；
- 新内核（v34.8.6 / v40）有 `OH_AudioRenderer_SetIndependentAudioSessionStrategy`，旧内核没有。

对策（替代旧 preload guard 兜底，按根因分层）：
1. **壳显式上报前后台/可见性**：利用 v40 的 `windowVisibilityChange`、`onForeground/onBackground`、`PowerMonitor`（OnSuspend/OnResume），让主进程知道真实状态；
2. **主进程统一暂停/恢复**：切后台/隐藏时按策略暂停（或保持音频播放但正确恢复），回前台后显式恢复播放状态；音频流用独立会话策略；
3. **播放健康看护**：在新架构下重新定义卡死判据（currentTime 不动 + buffered 覆盖 + paused 状态等），watchdog 只作最后兜底，不做主路径；
4. **诊断体系**：日志/探针走壳侧统一通道（renderer console 不进 hilog），新项目重写。

## 六、回归验收清单（草案；核心链路 2026-12-23~26 已多轮真机验证，逐项勾选未维护，记录见 STATUS/sessions）

- [ ] 冷启动：启动→主界面可见→**可交互（界面出来到能用）** 时间有基线记录
- [ ] 登录/首页/搜索/历史/收藏
- [ ] 点视频：播放窗出现、音频/视频正常、弹幕/控制条
- [ ] 暂停→等几分钟→恢复（网络正常；含切后台/最小化/失焦场景）
- [ ] 后台/前台切换（`onBackground/onForeground`、windowVisibilityChange）
- [ ] 全屏、小窗（B 站 608×570 小窗）、置顶、多窗
- [ ] 深色/浅色/跟随系统 + 开屏首帧
- [ ] 托盘、关窗行为、三键隐藏
- [ ] 碰一碰/接续/分享、系统播控（AVSession）
- [ ] 应用分身多账号（若保留）
- [ ] 日志与探针完整性（每个关键路径都能取证）
