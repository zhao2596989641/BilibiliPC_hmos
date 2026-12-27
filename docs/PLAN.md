# PLAN · 方向、选型与路线图

> 2026-12-21 定稿（主人确认方案 1）。
> **执行进度（2026-12-26）**：Phase 0–3 完成，Phase 4 性能优化主要项（r29/r30）完成；当前收尾构建 r38；用时/验收记录见 STATUS/TASKS/LOGBOOK，后续可选优化已暂缓。下文保留 2026-12-21 的原始路线作为背景。
> 目标：在最新上游基础上**基本重构整个软件**，根治旧版缝补丁带来的问题，打造一个**能掌控 so 库**、长期可维护的哔哩哔哩鸿蒙 PC 客户端。宗旨：**尽可能复刻哔哩哔哩 Windows 端（Electron）的表现，不另起炉灶**；鸿蒙特色小功能（碰一碰、接续等）作为增量。

## 一、选型结论

### 1.1 采用方案 1：Electron 应用 + CPF 最新内核 + 以官方壳为基线重建

| 层 | 选型 | 说明 |
|---|---|---|
| 应用层 | 上游 `msojocs/bilibili-linux` 的 `app.asar` | 与 Windows 端同源（B 站 PC 客户端是 Electron 应用）；尽量少 patch |
| 运行时 | CPF Electron **v40**（Electron 40 / Chromium 144 / Node 24.11.1） | CPF 当前最新；v37（Chromium 138，官方维护中）作回退候选 |
| 壳 | CPF v40 官方 `ohos_hap` 为基线 + 独立功能模块 | 官方壳 140 个 ets / 613KB / 0 自定义补丁，67 项 NativeContext 已实现；不沿用旧壳 430 处补丁 |
| 系统 | HarmonyOS（2in1 + tablet；r45 加平板） | 平台限制显式处理 |

### 1.2 方案 2（ArkWeb 做前端 + CPF 内核）不可行 / 不选

1. **技术不成立**：ArkWeb 是 HarmonyOS 系统 Web 组件（`@kit.ArkWeb`），鸿蒙官方 FAQ 明确「当前 HarmonyOS 暂不支持第三方 WebView 内核，系统默认使用优化过的安全内核实现」。CPF 的 `libelectron.so` / `libadapter.so` 是 Electron 运行时，只能由 Electron 的 `ohos_hap` 壳（XComponent + web_engine）加载，不能塞进 ArkWeb。
2. **违背宗旨**：B 站 PC 客户端是 Electron 应用，`main/app.js` 里有 212 个 IpcInvoke 注册、29 处 BrowserWindow、190 处 webContents、32 处 Tray、23 处 protocol、43 处 session，以及本地服务、preload 桥、播放器 core.js 下发等。用 ArkWeb 必须把这些全部用 ArkTS 重写 = 另起炉灶，无法复刻 Windows 表现。
3. **不可控**：ArkWeb 的内核随系统更新，不能锁定 144，也不能改 so。
4. 备选含义：若未来 CPF 停止维护，可考虑用 ArkWeb + HarmonyOS 原生重做，但那是另一个产品方向，不是本项目当前路线。

### 1.3 为什么不是继续在旧壳上改

- 旧壳 134 文件 / 825KB / **430 处 `fix(`/`feat(` 自制补丁**，其中大量是历史绕过（早显、warmshow、sM、guard reload 等）——正是“诱发 bug 的因素”。
- 旧壳与 CPF v40 官方壳差异大：84 个共有文件内容不同；`NativeContext` 旧壳 44 / 我们 HEAD 60 / v40 67；`SetSystemWindowLimits` 从 `WindowLimits` 驼峰字段改成 `WinLimits` 下划线字段。
- 因此“重新搭建”= **以官方 v40 壳为干净底座 + 只加必需功能**，不是从零手写 CPF OHOS 移植，也不是在旧壳上继续叠补丁。

## 二、架构分层

```
L4 鸿蒙特色功能层（独立 ArkTS 模块）：碰一碰/接续/分享、AVSession、托盘、小窗、深色主题、三键隐藏等
L3 壳层：CPF 官方 v40 ohos_hap（electron entry + web_engine HAR）+ 我们的最小适配
L2 运行时：CPF Electron v40（libelectron.so / libadapter.so / libffmpeg.so）
L1 应用层：上游 app.asar（B 站 PC Electron 应用，尽量少 patch）
```

## 三、分阶段路线与验收

### Phase 0 · 最小可启动（1~2 天）
- 下载 CPF v40 发布包（校验大小/sha256），解压出官方 `ohos_hap`；
- 导入新工程（替换占位模块），改 bundleName `com.lyldeer.bilibiliPC`、deviceTypes `["2in1"]`，处理签名；
- 用 CPF 默认 app 跑通：构建成功 → 安装 → 启动 → 主窗口显示。
- **验收**：`electron-default-signed.hap` 能装能开；记录 SDK/命令/耗时/问题；形成 v40 基线 manifest。

### Phase 1 · 播放链路 Go/No-Go（2~4 天）
- 用 B 站 `app.asar`（实际采用 v1.21.2-1；原计划优先旧仓当前 v1.21.1-1 或届时最新上游）替换默认 app，只做最小运行；
- 验证：启动 → 登录 → 首页 → 点视频 → 播放 → 暂停 → 等几分钟 → 恢复 → 切后台/回前台 → 全屏 → 小窗；
- 验证 7 个 `.node` 原生模块在 Node 24 下能否加载。
- **Go/No-Go**：若 v40 有阻塞级问题，改用 v37.2.0（官方维护中）做同样 spike 再决定。
- **验收**：Go/No-Go 报告 + 关键日志/探针证据。

### Phase 2 · 壳功能迁移（独立模块，按优先级）
- P0：窗口/三键/主题/深色开屏/preload 注入/托盘/小窗/全屏；
- P1：AVSession/后台音频/后台暂停恢复/前后台状态同步；
- P2：碰一碰/接续分享/截图/剪贴板/快捷栏等鸿蒙特有小功能。
- **原则**：每个功能独立模块 + 可开关 + 单独验收；不修改官方壳核心文件（必须改的走 `patches/` 可重放）。
- **验收**：功能清单逐项通过；回归清单全过。

### Phase 3 · 应用层收敛与稳定性
- 清理旧 asar 补丁：能外移到 preload/壳的外移；必须保留的收敛为小而可验证的补丁集；
- 建立回归清单与自检脚本；排查/修复冷启动「界面出来到能用」慢、播放加载慢、暂停恢复卡死、白屏等问题（根因优先）。
- **验收**：补丁清单/断言全绿；回归清单通过。

### Phase 4 · 内核掌控（按需）
- 仅在需要修改内核（解码器、音频会话、后台调度等）时，在 Linux x86_64 构建机按 CPF 文档编译 CPF-Chromium v144 + Electron v40（磁盘 >200GB、内存 >32GB、DevEco command-line-tools 6.0.2.640）；
- 平时使用预编译 so + manifest 校验 + 版本锁定。
- **验收**：可复现的构建记录与 so manifest。

## 四、非目标 / 不做的事

- 不把旧壳 430 处补丁整体搬过来；
- 不用 ArkWeb + CPF 内核这种不存在的组合；
- 不在新项目里继续“层层补丁打旧 asar”；
- 不删除旧仓库与旧项目（保留回退与参考）；
- 不把 so 塞进 Git LFS。

## 五、风险与回退

| 风险 | 应对 |
|---|---|
| v40 最新但官方 README 只列 34/37 维护中，路线图 46/48/49/51 无 40 | 视 v40 为起点/过渡；壳薄、模块化、补丁可重放；v37 回退候选；Phase 1 先 spike 再投入 |
| Chromium 132→144 行为差异（播放器/MSE/硬解/DRM） | Phase 1 播放链路优先验证；失败先查回退 |
| 新包名签名/权限问题 | Phase 0 处理签名；权限清单按 CPF 官方 + 我们功能逐步加 |
| 壳重建工作量大 | 从官方壳起步，只迁移必需功能；旧壳仅参考 |
| LFS 配额（旧仓 1.6/2.0 GiB） | 新仓 so/大文件用 manifest + 外部下载；不重复上传大文件到 LFS |
