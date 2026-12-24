# feat(tray-menu v1) — 托盘菜单 12 项 + 退出（2026-12-24）

## 为什么
- 新壳上游 v1.21.2-1 的 `TrayMenuService.createApplicationTray` 只有 4 项（设置 / 意见反馈 / 官网），且 `IS_OHOS` 下没有「退出应用」。
- 旧壳（v1.20 时代）的托盘菜单是 12 项三组（播放 / 暂停、小窗播放、静音 / 取消静音 ｜ 首页、动态、历史记录、稍后再看、个人主页 ｜ 设置、官网），主人要求补齐功能。

## 做法
- `main/app.js` 的 `TrayMenuService.createApplicationTray` 里，把 4 项菜单数组替换为旧壳 12 项 + 退出应用：
  - 媒体组：`播放 / 暂停`、`小窗播放`、`静音 / 取消静音`（沿用旧壳 `webContents.getAllWebContents()` + `executeJavaScript` / `setAudioMuted` 实现；静音打 `tray-mute:` 日志）
  - 导航组：`首页`（RecommendPage）、`动态`（DynamicPage）、`历史记录`（MinePage）、`稍后再看`（MineWatchLaterPage）、`个人主页`（SpacePage）
  - 设置组：`设置`（SettingsPage）、`官网`
  - 退出组：`退出应用`（`app.quit()`）
- 菜单项之间用 `{type:"separator"}` 分组；ArkTS `StatusBarManager.buildGroupMenus` 会把分隔符转成系统分组横线。
- 上游 `Tray` 的 click 回调通过 CPF 的 `commandId` → `rightMenuClick` 回到 Electron；旧壳验证过这条链路，新壳待真机确认。
- 同时修复 `StatusBarManager`：`moduleName` `entry` → `electron`、separator 分组、菜单签名去重（不在本补丁内，见 `web_engine/src/main/ets/adapter/StatusBarManager.ets`）。

## 依赖
- 历史记录/稍后再看需要 `render/assets/index.458ec876.js` 的 `goToPage` 支持 `MinePage` / `MineWatchLaterPage` → 见 `patches/fixes/2026-12-24-tray-nav`。

## 验证
- 右键 App 托盘图标：12+1 项菜单，3~4 组；点首页/动态/历史/稍后再看/个人主页/设置切换主窗页面；点播放/暂停、小窗、静音生效；点退出应用优雅退出。
- 日志：`updateStatusBarMenu: N group(s), sizes=...`、`rightMenuClickCallback is called. menuCode: <id>`、`tray-mute: muted=.., contents=.., hit=..`。
