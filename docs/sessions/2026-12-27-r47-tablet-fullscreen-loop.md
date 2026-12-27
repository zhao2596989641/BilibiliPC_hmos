# 2026-12-27 · r47 修平板全屏视频抽搐（showWindow 不再乱调 showAbility）+ 搜索页抽搐待日志

> 基线：r46 `a400698`（1.21.2.3106 / 102103106，release 构建；signed 309,020,384 B）。主人已把 r46 release 装到平板（HUAWEI MatePad Pro，UDID `59LYD25814200552`）测试。

## 1. 平板全屏抽搐（已定位、已修、待验）

- 现象（主人 19:4x）：「不停的放大然后回归正常，再放大再正常，以极快的速度放大再恢复」；日志 `/tmp/pad-hilog.txt`（12.3 MB，19:40–19:42，平板流式抓取）+ `logs/HUAWEI MatePad Pro-1798371445-hilog.txt`（7.7 KB，只够到尾巴的网络日志）。
- 日志铁证（19:42:14–19:42:38，24 秒）：
  - Chromium `SetWindowState` **2↔4 抖 20 轮**（2->4 x20 / 4->2 x19）；`OnWindowStatusChange` FULL_SCREEN(1)↔MINIMIZE(3) 同步抖。
  - 每轮：`(WindowController) One Time fullscreen!` → `SetWindowState 3->4` → `AppWindowAdapter.setFullscreen` → `windowClass.maximize(ENTER_IMMERSIVE)`（WMSLayoutPc 回 `MaximizeWithOptions: The device is not supported`，Promise 仍 resolve）→ `AppWindowAdapter::Activate/Show` → `showWindow()` → **`context.showAbility()`** → SceneBoard `[id:1086]requestSceneSession, callerPersistentId:1086` → `session is already active` → `getFocusedSceneSession id:1086` → **`SCBMain: minimize`** → WINDOW_HIDDEN/MINIMIZE → Chromium `SetWindowState 4->2` → 系统以 `ReasonMessage_DesktopIcon` 重发 onNewWant → `WebAbility.onNewWant` → `restore window for desktop icon relaunch` → kSecondInstance → Electron restore/show → `SetWindowState 2->4` → 又 `Activate` → 又 `showAbility` → 又 minimize …… 死循环。
  - 关键：**平板（自由多窗关）窗口默认 FULL_SCREEN；对当前焦点 scene 自己调 `showAbility()` 会被 SceneBoard 当成「再次唤起」→ 直接 minimize**。2in1 上同调用是 no-op，所以 PC 上一直没暴露。
- 修（`AppWindowAdapter.showWindow`，r47）：`const wasHiddenByElectron = this.hiddenByElectron.delete(id)`；**只有 `wasHiddenByElectron === true`（即窗口是被 Electron `hideWindow`→`hideAbility` 隐藏的）才调 `context.showAbility()`**；否则打 `showWindow: not hidden by Electron (status=…), skip showAbility` 返回（最小化由 `activateWindow` 的 `restore()` 负责，原注释已说明 showAbility 对 MINIMIZE 无效）。`onWindowShown(id)` 照旧先调。
- 版本：`AppScope/app.json5` → `1.21.2.3107` / `102103107`（r47）。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release` → BUILD SUCCESSFUL in 1 min 7 s 309 ms。
  - **signed HAP 309,020,120 B / sha256 `7a8167c26fad2ee4ec1506617f2d93b793c2ebb00f29fbd399fabf4ffe883134`**
  - **unsigned HAP 307,401,195 B / sha256 `d9a6e7580df76587c22001d85c2c01f208960a6756c12f874c75e4e9b40f81ce`**
  - module.json：`buildMode: release` / `debug: false` / `1.21.2.3107` / `102103107` / deviceTypes `["2in1","tablet"]`；asar 不变 `f6192e9f…` / 79,206,817 B。
  - 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3107-{signed,unsigned}.hap` + `构建说明.md` r47 段。
- 待主人平板安装验收（`hdc -t 59LYD25814200552 install -r …/哔哩哔哩-1.21.2.3107-signed.hap`）：全屏视频是否还抽；顺带看 2in1 回归（托盘/播控唤起隐藏窗仍要正常，因为 showAbility 只留 hideAbility 路径）。
- 风险提示：PC 上「对可见窗口 focus/raise」若以前依赖 showAbility，现在会被跳过（2in1 上原为 no-op）；需要主人验收托盘/播控/全屏各一次。

## 2. 搜索页固定时间抽搐（疑似屏蔽广告，待日志）

- 主人 19:5x：「搜索页会固定时间抽搐一下，感觉像是屏蔽广告的问题，可能那个卡片会突然出现，然后紧接着被屏蔽掉」。
- 主人用 `tools/gather-logs.sh` 导出的 `logs/export-20261227-195149/` **是空的**：全部内容是 `[Fail]ExecuteCommand need connect-key? please confirm a device by help info`（hdc 有 2 个目标：`127.0.0.1:36975` 本机 + `59LYD25814200552` 平板，脚本没带 `-t`）。
- 代码里先找到可疑点（preload adblock，`app.asar` 内 `__bili_adblock_off` 附近）：
  - 搜索页广告：`.video-list-item` 内 `picture_ad`/`video_ad` 标记（`.picture-ad-card`、`.bili-video-card__stats__ad-icon`、`.bili-video-card__info--author-rcmd`、`.danmaku-icon`、PINK_SEL）+ CSS `:has()` + MutationObserver + **每 5 秒 `setInterval(() => { injectCss; verifyDoc }, 5000)`**；
  - `verifyDoc`：对 `[data-bili-ad-hidden="1"]` 元素，若里面已找不到广告标记 → 还原（removeProperty('display') + removeAttribute）→ 下一步扫描若还命中就再藏 → **可能呈现「突然出现→又被藏」的 5 秒周期抽搐**。
  - 待日志确认（`probe('adblock','hidden=…&page=search')` / `[adblock]` 行 / 还原后重新隐藏的节奏）。

## 3. 待办

- 主人重抓搜索页抽搐日志（带 -t；见回复里的命令），定位后修（预计动 preload adblock：verifyDoc/还原逻辑或改 CSS-only）。
- r47 平板验收通过后：与 r46 一样先不传，等主人说上传（届时 tag `v1.21.2.3107` + 发行版 `1.21.2.3107（r47）`）。
