# 2026-12-23 会话记录：Phase 1 · 登录后状态不刷新（排查中）

> 线：主对话（Phase 1）｜现象：启动/首页/播放正常；**首次登录完成后主窗口登录状态不刷新，退出重开才显示已登录**。

## 一、证据（主人导出的 hilog：`logs/This PC-1798009927-hilog.txt`）

时间线（主进程 Electron 日志）：

- 15:10:17.827 主窗口 `loadURL https://bilipc.bilibili.com/index.html`；15:10:17.838 `Main window created!`
- 15:10:19.604 预创建播放窗（`player.html`）；15:10:19.733 `AuthService › Login status: false`
- 15:10:27.868 `PopLoginService › Pop login at start!` → 登录窗创建（`render/login.html`，preload `bili-inject.js`）
- 15:10:41.093 `AuthService › Login status true, updating cookies!`
- 15:10:41.117 `Get user info!`；15:10:41.428 `Login success!`
- 15:10:41.471 `EventsService › Login successful!`（`emitUserLogin()`：发 `auth/userLogin` + `auth/userLoginChange`）
- 15:10:41.474 播放窗创建（`userLoginChange$` 订阅者）；15:10:41.485 `Player window created!`
- 15:10:44.419 / 15:10:48.794 / .949 / 15:10:49.094 `AuthController › Request login!`（主窗口 UI 仍显示未登录，用户再点登录；主进程 store 已是 isLogin=true，故不再弹登录窗）
- 15:10:45~49 用户切到 Settings / HomeRecommends / MineHistory 等页面
- 15:10:53.065 `App deactivated!`；日志至 15:11:50 结束

**推断**：主进程登录成功并 `emitUserLogin()` + `emitUserInfoChange(X)`；渲染层 `App.vue` 的 `auth/userInfoChange` 处理逻辑（上游代码）是：

```js
ue("auth/userInfoChange", ({data:{isLogin:y}}) => {
  if (y !== i.value.isLogin) {
    if (!f) { let w = location.href;
      ["HomeRecommends","Selected","Settings"].every(D => g.route.name !== D) && (w = `${location.origin}/index.html`);
      Ae("window/replace", {url: w});
    }
  } else a();
})
```

若事件到达且 `isLogin` 变化，应调用 `window/replace` → 主进程 `replaceWindowUrl` → `webContents.loadURL` → 主窗口重新请求 `/index.html`（本地服务器会打 `[Index][Bilibili] /index.html`）。**日志里登录后没有任何 `/index.html` 再请求，也没有 `=====loadURL`（仅 BrowserWindow.prototype.loadURL 有该日志），说明 reload 没发生。**

## 二、已排查的代码路径（asm 分析）

- 主进程 `emitUserLogin()`：`log "Login successful!"` → `sendEventToAllWindows("auth/userLogin")` → `sendEventToAllWindows("auth/userLoginChange", {data:true})`；随后 `emitUserInfoChange(X)` → `sendEventToAllWindows("auth/userInfoChange", {data:X})`。`sendEventToAllWindows` 在 `isAppReady` 为真时遍历 `BrowserWindow.getAllWindows()` 逐个 `webContents.send`（主启动日志有大量由 `isAppReady` 门控的 `Updating cookies!` → 为真）。
- 渲染层 `biliBridgePc` 由 preload（`main/assets/bili-preload.js`）暴露：`addListener(e,f)` 内 `ipcRenderer.addListener(e, (h,...i) => E(f,i))`，`E` 里 `try { f(...i) } catch {}` **静默吞异常**。
- `window/replace` 在主进程由 `WindowController.handleReplaceWindow` → `WindowService.replaceWindowUrl(sender,url)`：同源则 `sender.loadURL(url)`；`webContents.loadURL` **不在** `=====loadURL` 钩子（钩子只在 `BrowserWindow.prototype.loadURL`）里，所以即使 reload 成功也不会有 `=====loadURL` 日志，但会有 `/index.html` 请求。
- 旧仓（v1.21.1-1）同位置代码一致（`App.27001beb.js` 同样逻辑），旧 preload 也同结构；旧文档无登录刷新问题记录。
- 结论暂不确定：需要区分「事件未送达 / 到达但回调抛异常（被 E 吞）/ 回调执行但 `window/replace` 未发出或主进程没 reload」。

## 三、诊断构建（当前）

- 在 `main/assets/bili-preload.js` 头部插入取证代码（源：`patches/diag/2026-12-23-preload-login-diag.js`），通过包装 `contextBridge.exposeInMainWorld` 记录：
  1. 渲染层注册 `biliBridgePc.addListener('auth/userInfoChange' | 'auth/userLoginChange' | 'auth/userLogin')`；
  2. 事件送达（打印 payload 截断）；
  3. 渲染层回调抛异常（原 `E` 会吞掉，现在会捕获并上报）；
  4. `callNative('window/replace' | 'auth/getUserInfo' | 'auth/requestLogin')` 的调用与 resolve/reject。
  日志走既有 `app/logRenderMsg`（`{type:'info'|'error', msg:'[pcdiag] ...'}`），落在主进程日志（`(renderer)` scope 或类似）。
- asar 补丁：`tools/patch_asar.py`（从旧仓复制）+ `tools/read_asar.py`；上游原包备份 `/tmp/app.asar.upstream-v1.21.2-1`（sha256 `33e69726…`）；诊断 asar md5 `a002c1863c2e5561cbe7bcd058170964` / sha256 `a2452612…`，大小 79,072,284 B。
- 诊断 signed HAP：`electron/build/default/outputs/default/electron-default-signed.hap`，310,014,271 B，HAP 内 asar sha 与诊断 asar 一致。
- 注意：旧仓脚本的 `.bak-*` 会落进 resfile 被 HAP 打包，本次已立即移到 `/tmp/`；后续每次 patch 后都要确认 resfile 无 `.bak`。

## 四、待主人复现

```bash
hdc uninstall com.lyldeer.bilibiliPC          # 清掉已登录数据，才能复现“首次登录”
hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
```

启动 → 登录（扫码/网页）→ 观察登录后主窗是否仍显示未登录 → **不要重启**，直接导出 hilog（与上次同法；或 `sh tools/gather-logs.sh --start` 先开抓再登录，`--stop` 停止打包）→ 把日志给本鲸鱼娘。

## 五、后续（拿到日志后）

- 根据 `[pcdiag]` 行定位卡在哪一环：
  - 无 `renderer addListener` → 注册没发生（setup 提前异常等）；
  - 有注册无 `event` → 主→渲染事件未送达；
  - 有 `event` 无 `window/replace` 且无异常 → 条件/状态问题（`i.value.isLogin` 等）；
  - 有 `window/replace` 且 resolved 但无 `/index.html` → 主进程 `replaceWindowUrl` 问题（考虑改用 `BrowserWindow.loadURL` 或强制 reload）。
- 修复方式优先「不污染上游 asar」：可放 preload 补丁（`patches/`）或壳层；若必须改 asar，记录到补丁清单并加断言。


## 六、诊断结果（2026-12-23 15:28 新日志：`logs/This PC-1798010912-hilog.txt`）

`[pcdiag]` 行（主进程日志 `(RenderProcess)` scope）：

```
15:27:43.321 diag preload installed url=https://bilipc.bilibili.com/index.html
15:27:44.737 renderer addListener auth/userInfoChange
15:27:46.608 renderer addListener auth/userInfoChange        ← 主窗有 2 个监听（App 实例×2？）
15:27:46.792 diag preload installed url=https://bilipc.bilibili.com/player.html
15:27:47.925 renderer addListener auth/userInfoChange        ← 播放窗
15:28:01.678/679/683 event auth/userInfoChange args=[{"data":{"isLogin":true,...}}]  ← 主窗×2 + 播放窗
15:28:01.680 callNative window/replace [{"url":"https://bilipc.bilibili.com/index.html#/page/home/recommends"}]
15:28:01.692 window/replace resolved {}                      ← 主进程 handler 正常返回，无异常
15:28:12.966+ callNative auth/requestLogin ...               ← 主窗 UI 仍未刷新，用户再点登录
```

⇒ **事件送达正常、渲染层回调没抛异常、`window/replace` 确实调用且主进程返回成功**。
但主进程没有再次请求 `/index.html`（本地服务器日志无记录）→ 页面没重载。

`WindowService.replaceWindowUrl(U, V)`：`if (W.origin === X.origin) { U["loadURL"](V); ... }`；
当前 URL 与 V 完全相同（含 hash `#/page/home/recommends`）→ CPF v40/OHOS 下
`webContents.loadURL(与当前相同的 URL)` 不触发重载（同文档导航/no-op），因此 Vue 应用不会重新初始化。

## 七、修复：fix(window-replace v1)（2026-12-23）

- 改 `main/app.js` 的 `WindowService.replaceWindowUrl`：同源时比较 `U["getURL"]() === V`，**相等则 `U["reload"]()`**，否则仍 `U["loadURL"](V)`；并加 `[bpc] replaceWindowUrl same=... cur=... new=...` 日志。
- 补丁文件与说明：`patches/fixes/2026-12-23-window-replace-reload/{README.md,old.txt,new.txt,apply.py}`。
- 当前 asar = 上游 v1.21.2-1 + main/app.js fix + preload 诊断块；md5 `7274fe6264e323c6b94627b4e8059924` / sha256 `2b7348fffa6bd9713fe5d2f5f24e2739540f06d597a40f1e07a49bbc2eee6993` / 79,072,745 B。
- signed HAP：`electron/build/default/outputs/default/electron-default-signed.hap`，310,013,810 B。
- 待主人安装验证（先 `hdc uninstall com.lyldeer.bilibiliPC` 清登录数据，再 `hdc install -r`，登录后主窗应立即显示已登录）。验证通过后：移除诊断 preload、保留 fix、更新 manifest、收尾 Phase 1。
