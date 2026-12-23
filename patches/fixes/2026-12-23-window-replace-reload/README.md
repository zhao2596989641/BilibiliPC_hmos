# fix(window-replace v1) — 登录后主窗状态不刷新（2026-12-23）

## 现象

用上游 v1.21.2-1 `app.asar`（未打补丁）+ CPF v40 官方壳：启动/首页/播放正常；**首次登录完成后主窗口登录状态不刷新，退出重开才显示已登录**。

## 证据（`[pcdiag]` 诊断 preload + hilog，日志 `logs/This PC-1798010912-hilog.txt`）

- 主进程：`AuthService › Login success!` → `EventsService › Login successful!`（`emitUserLogin` + `emitUserInfoChange`）。
- preload 取证（2026-12-23 15:28:01）：
  - `renderer addListener auth/userInfoChange`（主窗注册了监听）；
  - `event auth/userInfoChange args=[{"data":{"isLogin":true,...}}]`（主窗收到事件）；
  - `callNative window/replace [{"url":"https://bilipc.bilibili.com/index.html#/page/home/recommends"}]`（渲染层调用了刷新）；
  - `window/replace resolved {}`（主进程 handler 正常返回，无异常）；
  - 之后主窗**没有** `/index.html` 重新请求，也没有 `=====loadURL`（该日志只在 `BrowserWindow.prototype.loadURL` 钩子上）。
- 结论：事件链路、渲染层回调、IPC 调用都正常；卡在主进程 `WindowService.replaceWindowUrl(sender, url)` 里的
  `sender.loadURL(url)` —— CPF v40/OHOS 下 `webContents.loadURL(与当前相同的 URL，含 hash)` **不触发重载**（同文档导航/被当 no-op），所以页面不重新初始化，登录状态不刷新。`webContents.loadURL` 不带 `=====loadURL` 日志，容易误判为「没调用」。

## 修复（最小补丁，仅改 `main/app.js` 一个函数）

`main/app.js` 的 `WindowService.replaceWindowUrl`：

- 旧：同源 → `U["loadURL"](V)`；
- 新：同源时先比较 `U["getURL"]() === V`：
  - 相等 → `U["reload"]()`（`webContents.reload()`，CPF 文档标注支持）；
  - 不等 → 仍 `U["loadURL"](V)`。
- 同时加一行 `[bpc] replaceWindowUrl same=... cur=... new=...` 日志（`this["log"]["info"]`，WindowService logger），便于后续取证。
- 文件：`old.txt`（原文）、`new.txt`（替换后）；通用应用脚本 `../apply_patch.py`（`patch.json` + `old.txt`/`new.txt`；幂等，带校验与备份）。
- 影响面：所有调用 `window/replace` 的地方（主窗登录/登出刷新、播放窗恢复 `t=` 参数等）；不同 URL 仍走 `loadURL`，同 URL 改 `reload()`。

## 当前构建

- 上游原 asar 备份：`/tmp/app.asar.upstream-v1.21.2-1`（sha256 `33e69726…`）。
- 已打补丁的 asar：`main/app.js`（fix）+ `main/assets/bili-preload.js`（诊断前置块，`patches/diag/2026-12-23-preload-login-diag.js`）→ md5 `7274fe62…` / sha256 `2b7348ff…` / 79,072,745 B。
- signed HAP：`electron/build/default/outputs/default/electron-default-signed.hap` 310,013,810 B（HAP 内 asar sha 一致）。

## 验证结果（2026-12-23 主人反馈）

✅ 修复生效：启动、登录（登录后主窗立即刷新为已登录）、首页、点视频、播放、全屏、小窗均正常；暂停恢复/前后台留待后续验收。

当前正式构建：上游 asar + **仅本补丁**（诊断 preload 已移除）→ asar 79,070,019 B / md5 `6eba83c9eb5fe4dfca9dcb47b85a450b` / sha256 `a763634a706e94b0afc144a4543e4a410091666d2dd7fc7cfb891b96bbc0d5b9`；signed HAP 310,008,342 B。

## 验证步骤（历史）

```bash
hdc uninstall com.lyldeer.bilibiliPC
hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
```

启动 → 登录 → 主窗口应立即刷新为已登录（无需重启）。若仍不刷新，导出 hilog，查 `[bpc] replaceWindowUrl` 与 `[pcdiag]` 行。

## 待办

- 验证通过后：决定是否保留 preload 诊断（建议移除，只保留 main fix）；重新构建正式 HAP；更新 `vendor/asar` manifest（补丁清单）与 `docs/`。
