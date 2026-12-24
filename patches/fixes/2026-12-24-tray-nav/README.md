# feat(tray-nav v1) — goToPage 补 4 个页面 case（2026-12-24）

## 为什么
- 旧壳托盘菜单用 `openMainWindowPage$` 发 `{page:"MinePage"}` / `{page:"MineWatchLaterPage"}` 等；
- 新壳上游 v1.21.2-1 的 `render/assets/index.458ec876.js` 中 `events/goToPage` switch 只支持 RecommendPage / DynamicPage / SpacePage / SettingsPage / SearchPage / SearchFocus / DownloadPage / GameCenterPage / MyGamePage / HomeHotsPage / HomeLivePage，缺少这 4 个 page，点了托盘菜单不会跳转。

## 做法
- 在 `case"RecommendPage"` 前插入：
  - `case"MinePage":s.push({name:"MineHistory"});return;`
  - `case"MineWatchLaterPage":s.push({name:"MineWatchLater"});return;`
  - `case"MineFavoritePage":s.push({name:"MineFavorite"});return;`
  - `case"MessagePage":s.push({name:"Message"});return;`
- 路由名 `MineHistory` / `MineWatchLater` / `MineFavorite` / `Message` 均存在于新壳前端路由表（已 grep 确认）。
- 只改 1 个文件（`render/assets/index.458ec876.js`，+225 B）；替换锚点唯一。

## 验证
- 托盘点「历史记录」→ 主窗进历史页；「稍后再看」→ 稍后再看页；「个人主页」→ 空间页；「设置」→ 设置页。
