# fix(live-show v1, 2026-12-24) — 直播窗首次点击不出窗口

根因（2026-12-24 22:20 日志 `This PC-1798122040-hilog.txt`）：
- CPF v40 的 ArkTS 窗口（`AppWindowAdapter.createWindow`）延迟到 Electron `show()` 时才创建；
  日志：`Open live room`(22:18:47.830) → `Live room window created!`(47.877) → 无 `AppWindowAdapter#createWindow`；
  用户再点一次（22:18:54.865）→ `V.show()` → `AppWindowAdapter#createWindow`(54.888) → `WebAbilityStage#onAcceptWant`(54.897) → 窗口出现(55.039)。
- 上游 `createOrFocusLiveRoomWindow` 新建窗口用 `show:false`，且不调用 `show()`，依赖 CPF 原生 `ready-to-show → show`；
  但没有 ArkTS 窗口/表面（XComponent）时页面无法首帧绘制 → `ready-to-show` 永不触发 → 死锁（第一次点击无窗口）。
  旧壳 `fix(win-show-early)` 解决过同样观感（点直播 1.5s 无反应）；新壳走 app.js 补丁：创建后立刻 show。

补丁：`createOrFocusLiveRoomWindow` 新建分支在 `a3["loadURL"](W)` 后立即 `(inactive ? a3["showInactive"]() : a3["show"]())`，
触发 ArkTS 窗口创建并立即显示（窗口底色为 startWindowBackgroundColor，随后加载直播页）。
