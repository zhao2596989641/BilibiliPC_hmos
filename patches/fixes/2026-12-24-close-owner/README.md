# fix(close-owner v3) — 全屏关窗 + close-watchdog（2026-12-24）

## 为什么
- 新上游 v1.21.2-1 的播放页 `window/willClose` 全屏分支会等 `window/leaveFullScreen` 再调 `window/forceClose`；
  但 CPF 移植层 `setFullScreen(false)` **不回发原生 `leave-full-screen` 事件**（旧壳 docs/reference/bugfix-handoff.md §十一 实测），
  于是全屏关窗会挂死（`Start close window` 后静默）。
- 上游 `handleMainWindowClose` 默认只 hide 到托盘，「关闭即退出」设置不生效（另见 `sendkey/new.txt` 的 quit-by-close-main）。

## 做法（main/app.js close 处理器，非主窗）
- `isFullScreen()` → `setFullScreen(false)`；0ms 后补发 `window/leaveFullScreen` + `window/fullScreenChange{data:false}`。
- 主窗不碰（主窗页面可以合法拒绝关闭，如登录弹窗）。
- 非主窗 1200ms close-watchdog：窗口仍 `isVisible()` 且未销毁 → `hide()` + `isHidden=true`，日志 `close-watchdog:`；
  放在 `catchCloseWinIds` 分支之前，覆盖页面全屏挂死/裸页。
- 只改 `main/app.js` 1 个文件（+918 B）；锚点唯一。

## 验证
- 播放窗全屏点 ×：一次就关；日志 `close-fs: was fullscreen, leave sent, playerWindow`，随后 `Player window closed!`。
- 若页面异常不调 forceClose：约 1.2s 后日志 `close-watchdog: playerWindow no forceClose in 1200ms, took over`，窗口隐藏。
- 非全屏关播放窗：不出现 close-fs，行为不变。
- 主窗关闭：不触发 close-fs/close-watchdog。
