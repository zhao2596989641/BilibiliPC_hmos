# 2026-12-27 · r53 系统返回：一次只触发一次 + 页内浮层（消息侧栏等）优先关闭

> 基线：r52 `d6f62b3`（1.21.2.3112 / 102103112；asar `cf5db990…` / 79,210,929 B / 41 补丁）。
> 主人 22:0x 反馈（r52 平板实测，单窗口模式）：**① 系统返回能用了，但会返回两次；② 消息侧栏那类内容按返回没用，直接退到桌面**。新日志 `/tmp/pad-hilog.txt`（30,668,521 B，12-27 21:46:26 结束；安装 versionName `1.21.2.3112` / versionCode `102103112`；单窗口 `Window mode: single`、wid 1126）。

## 1. 日志证据

### ① 一次返回触发两次（每次按下都有两条 [back] request）

```
21:45:13.498 BackRequest --> write .bpc-back-req: ok=4/4 paths=[haps/electron/cache, haps/electron/files, /data/storage/el2/base/cache, /data/storage/el2/base/files]
21:45:13.498 router user onBackPress return true
21:45:13.532 [back] request path=/data/storage/el2/base/cache/.bpc-back-req shown=playerWindow
21:45:13.534 [back] closeShown surface=playerWindow
21:45:13.612 [back] request path=/data/storage/el2/base/files/.bpc-back-req shown=
21:45:13.613 [back] no history window=1 -> minimize
```
- 21:45:50.400 cache `goBack ok window=1` → 21:45:50.403 files `goBack ok window=1`（同一次按下退了两次）；
- 21:45:51.448 cache `no history -> minimize` → 21:45:51.451 files `no history -> minimize`（同一次按下 minimize 两次）；
- 21:46:20.243 cache `goBack ok` → 21:46:20.248 files `no history -> minimize`（第二份标记在 history 已退到底后再执行 → 直接回桌面）。
- 根因：r52 的 `BackRequestFile` 同时写 **application 级 cache 与 files 两份**，r52 app.js 同时轮询这两条路径，每命中一份就独立执行一次动作（surface 分支 return 后下一 tick 又处理 files；主窗分支不 return，同 tick 处理两份，间隔 1–4ms）。
- 修法（r53）：app.js **只轮询 `/data/storage/el2/base/cache/.bpc-back-req` 一个触发源**；命中后把应用级 cache+files 两份都删掉；启动时先清理两份残留（防止上次崩溃残留导致启动即返回）。

### ② 消息侧栏等页内浮层不产生浏览器历史 → 被当成「根页面」直接 minimize

- 日志 21:46:13 / 21:46:16 两次：
```
21:46:13.593 ... page main ... url=https://bilipc.bilibili.com/index.html#/page/home/recommends
21:46:16.182 [back] request path=/data/storage/el2/base/cache/.bpc-back-req shown=
21:46:16.183 [back] no history window=1 -> minimize
```
- 页面 URL 一直是 home/recommends；消息侧栏（`AppSidebar` → `Message` 组件 `.message-panel`）是**页内浮层**，不 push 路由；r52 在无历史时直接 `minimize()` → 用户看到「点返回直接退到桌面」。
- B站前端源码核对（`render/assets/index.458ec876.js`）：
  - 消息浮层 teleport 到 body：`.message-panel-container > .message-panel`，内部二级页（会话/系统通知/子列表）有 `.back` 返回箭头；侧栏消息按钮 `.app_sidebar .settings-item.message` 点击可切换 `visible`；点击浮层外（body click）也会关闭；
  - 其他可关闭浮层：`.base_alert`（`.base_alert--close`）、`.vui_dialog--wrapper`（`.vui_dialog--close`）、`.search-panel.visible`、`.app_sidebar-more-popover`、`.base_popover`、`.header-more-menu--panel`、`.selected_video--upmenu`。
- 修法（r53）：主窗无 surface 时，返回先 `webContents.executeJavaScript(...)` 探测并关闭页内浮层，返回非空字符串即当作「已返回上一级」；**没有浮层才 `navigationHistory.goBack()`**；仍无历史才 `minimize()` 回桌面：
  - 消息浮层二级页：点 `.message-panel-container .back` → `overlay closed message-subpage`（只退到消息列表，不关面板）；
  - 消息浮层本身：点 `.app_sidebar .settings-item.message`（或 `.more-item.message` / `.app_space .message-btn`）→ `overlay closed message-panel`；若不可用则对 body 派发 click；
  - `.base_alert` → 点关闭；`.vui_dialog--wrapper` → 点 `.vui_dialog--close`；`.search-panel.visible` → blur + body click；其余 popover → body click；
  - `vis()` 会跳过带 `-leave-` 过渡类的节点（避免消息面板 300ms 退场动画期间连按两次返回把它重新点开；连按第二次会按「已关闭」继续走 history/minimize）；
  - 浮层探测用 350ms 超时兜底，异常/超时则照常 goBack/minimize；日志 `[back] overlay closed <name>` / `overlay probe failed`。
  - 多窗口预备：非主窗无历史时改为 `win.close()`（不再 minimize）；主人后续会测多窗口。

## 2. 版本与产物

- 版本：**1.21.2.3113 / versionCode 102103113**。
- asar：**md5 `77fa74d5d1f2064c71a17f085d472d47` / sha256 `0c0bd19ae7fa7a648434d0cb91d35a025e9ef4f6e89aa53dc42468194daed783` / 79,215,665 B / 42 补丁**（新增 `patches/fixes/2026-12-27-back-overlay-once`，替换 r52 返回轮询块；`verify_asar.py` PASS；app.js 979,178 B，含 `__bpcReqPath`、`-leave-`、`message-panel-container .back`、`overlay closed`）。
- 备份：`/tmp/bpc-backups/app.asar.bak-cf5db990`（r52 asar）。
- 首轮构建 22:00（3m3.650s，asar 9ae65bd2…）后补 leave 过滤，从 r52 备份重建 asar 并二次构建 **22:03 BUILD SUCCESSFUL in 39 s 109 ms**。
- **signed HAP 309,041,728 B / sha256 `3a3b64d7bff942628a8b48fe05931e0f87350bae4dc5c48031bf9aa163eb84eb`**
- **unsigned HAP 307,412,355 B / sha256 `ee8e458dd7c09ed13817515b59e24d372dbf3583986fd4b5c2429e5cefd7c29a`**
- HAP 核对：`module.json` versionName `1.21.2.3113` / versionCode `102103113`；HAP 内 asar md5 `77fa74d5…`；`ets/modules.abc` 含 `BackRequestFile`。
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3113-{signed,unsigned}.hap` + 构建说明 r53 段；**未上传 GitCode 发行版（待主人平板验）**。

## 3. 平板验收预期（单窗口）

- 设置/搜索/动态/用户空间等 `goBack ok` 日志 **一次按下一行**（不再两行、不再跟 minimize）。
- 视频/直播 surface 返回：只出现 `closeShown surface=playerWindow` → `singleSurface covered=0`，不再紧跟 `no history -> minimize`。
- 首页打开消息侧栏按返回：`[back] overlay closed message-panel`，侧栏收起、留在首页；在消息会话/系统通知二级页按返回：`overlay closed message-subpage`，回消息列表；再按返回关面板；面板关闭后在首页根再按返回才 `no history -> minimize` 回桌面。
- 其他浮层（确认框/搜索面板/更多菜单/视频菜单等）应先关闭；若还有「按返回直接桌面」的浮层，导出 hilog 看最后一行 `[back] request` 后有没有 `overlay closed`，把页面与浮层名称告诉本鲸鱼娘再扩选择器。
