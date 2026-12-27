# UPSTREAM · 上游版本与跟进

> 最后核对：2026-12-22（已下载 v40 发布包并导入官方壳；sha256/二进制版本实测）；2026-12-27 r44 复核（当前 asar 37 补丁 / 79,206,817 B / md5 `f6192e9f…`，见 STATUS 当前构建行）。
> 旧仓库的 `UPSTREAM.md`（完整历史）在 `../../bilibili-electron-HarmonyOS/docs/UPSTREAM.md`。

## 一、CPF Electron（鸿蒙化 Electron 运行时 + 官方壳）

| 项 | 值 |
|---|---|
| 仓库 | https://gitcode.com/CPF-Electron/Electron |
| 目标分支 | `v40.1.0-openharmony`（commit `4e01cb80fa7ec80fdc3829a549a7ea08180d4bf6`，2026-12-15 实测） |
| 最新 tag | `v40.0.1`（另有 `v34.8.6`、`v37.2.0`、`v37.2.1`） |
| 目标版本 | **Electron 40 / Chromium 144 / Node 24.11.1**（v40 分支 README；DEPS: chromium 144.0.7559.96，node v24.11.1） |
| 发布包 | `https://gitcode.com/CPF-Electron/Electron/releases/download/v40.0.1/v40.0.1.20261028.2-release.zip`（385,446,137 B；sha256 `5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac`；包内 `libelectron_144.tar.gz`） |
| 已导入（2026-12-22） | `ohos_hap` 208 MB：electron（含 3 个 so，libs 不入库）、web_engine（19 MB，含默认示例 app：加载 `https://cn.bing.com`）、account_quick_login；so 哈希见 `vendor/cpf/v40/manifest.json` |
| 发布包内二进制（2026-12-15 实测） | `libelectron.so` 186,990,528 B（`Chrome/144.0.7559.76`、`Electron/40.1.0`）；`libadapter.so` 7,807,136 B；`libffmpeg.so` 2,206,464 B |
| 回退分支 | `v37.2.0-openharmony`（commit `29c4fc913d1d039e8c1837e5020191f350f43cd9`；Electron 37 / Chromium 138，官方标注维护中） |
| 版本现状 | **没有 41 / 42**；主仓 README 的版本说明只列 Electron34 / Electron37「维护中」；v40 分支存在且有发布包 |
| 2027 路线图 | Q1 46.x / M160；Q2 48.x / M168；Q3 49.x / M172；Q4 51.x / M180（跳过 47/50；原文注明“仅披露年度规划，不构成承诺”） |
| 许可 | MIT（Electron 上游许可，Copyright Electron contributors / GitHub Inc.） |
| 官方壳 | `ohos_hap`（在发布包/分支内）：140 个 ets/ts 文件约 613KB，**0 处我们痕迹**，实现 67 项 NativeContext |

### 关键接口事实（换壳时对照）
- v40 发布包 `web_engine/.../CommonInterface.ts` 的 `NativeContext` 共 **67** 项；我们旧壳 44 项、旧 HEAD 新壳 60 项。
- 相对旧 HEAD 新壳：v40 新增 8 项（`AcquireUniqueId`、`OnAbilityCreated`、`OnAbilityDestroyed`、`OnWindowCreated`、`OnWindowClosed`、`OnContentLoaded`、`OnContentUnloaded`、`PowerMonitor`）；多 `openFile`；`SetSystemWindowLimits` 类型从 `WindowLimits`（驼峰）改为 `WinLimits`（`max_height/max_width/min_height/min_width`）。
- CPF 文档平台差异：`window.hide()/minimize()` 无法通知 Chromium ⇒ `backgroundThrottling` 不生效；`--disable-renderer-backgrounding` 不支持（后台自动进入能效模式）。

## 二、bilibili-linux（B 站 PC 客户端上游）

| 项 | 值 |
|---|---|
| 仓库 | https://github.com/msojocs/bilibili-linux （MIT） |
| 最新 release | **`v1.21.2-1`**（2026-12-17 发布；`bilibili-asar-v1.21.2-1.tar.gz` 63,174,485 B，sha256 `337acdf75746b35f5c292ea5e64faf9b0e14aa1a3d007a70162625491bc68de2`） |
| 旧仓基线 | `v1.21.1-1`（2026-12-12；asar `3f9b4b39`，70/70 断言） |
| 新项目采用 | v1.21.2-1 的上游 `app.asar`（上游原包 **79,069,690 B / 7,842 文件 / sha256 `33e69726ef2b09bab6464ffd6183b2eb1b7544f383eb63f6b1bab43c04d1177a` / md5 `d044af22…` / package.json version 1.21.2**）；**截至 r44（2026-12-27）已叠 37 个补丁**（`vendor/asar/v1.21.2-1/manifest.json` 的 `local_build.replay_order` / `patches`），当前 asar **79,206,817 B / md5 `f6192e9f0107db0d65a3e17559ff5990` / sha256 `eeeaf70c5843b2c64bb6b91aeac08ba126f0ed8c0098c92b9f53444a7fe0e567`**，见 `docs/STATUS.md` 当前构建行；配套 `app.asar.unpacked`（25 文件 1,970,889 B）、`extensions`（4 文件 8,603,391 B）、`app-update.yml`、`transcribe.py`。上游 tar 内 `app-asar.sha256` 写 560ca77c… 与实际不一致（上游校验文件未更新），以实测为准 |
| 早期壳来源（参考/致谢） | [`5-Super-Rookie-5/bilibili-electron-HarmonyOS`](https://github.com/5-Super-Rookie-5/bilibili-electron-HarmonyOS)（MIT，Copyright (c) 2025 5superrookie5，停更 `27dd60f`）—— 旧壳的工程壳来源（仅工程壳框架；碰一碰/分享/接续、托盘、快捷栏等鸿蒙特性均为本项目作者开发），见 README §六 鸣谢 / NOTICE |
| 下载经验 | GitHub 直连很慢/易截断（本次 17MB/63MB 截断），用 `https://ghfast.top/<github-url>` 镜像秒下；sha256 与 GitHub API digest 一致 |
| 网络 | 直连 GitHub 可用；镜像可用 `https://ghfast.top/` 前缀 |

## 三、HarmonyOS 平台文档（关键结论）

- ArkWeb 是系统 Web 组件（`@kit.ArkWeb`），**不支持第三方 WebView 内核**（官方 FAQ `arkweb-kit-faq-0003`）⇒ 不能把 CPF 内核塞进 ArkWeb。
- `deviceTypes` 包含 `2in1` 且不包含 `phone` 时，系统判定为 PC 应用（多窗文档）。
- bundleName 规则：点号分隔至少三段，每段仅字母/数字/下划线，首段字母开头，非首段数字/字母开头，段尾数字/字母；7~128 字节（`app-configuration-file`）。`com.lyldeer.bilibiliPC` 合法。

## 四、更新 SOP（草案）

1. 查 `CPF-Electron/Electron` 分支/标签与发布包；
2. 下载发布包并记录 sha256 + 二进制版本串（`strings libelectron.so | grep -E 'Chrome/|Electron/'`）；
3. 对比 `ohos_hap` 的 `CommonInterface.ts` 与本次基线；
4. Phase 1 用新 asar 做播放链路验证；通过后更新本文件与 STATUS。
