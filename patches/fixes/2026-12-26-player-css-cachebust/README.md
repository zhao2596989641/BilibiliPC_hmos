# 2026-12-26-player-css-cachebust

`render/player.html` 里 `player.92c27cff.css` 的 href 追加 `?v=r31`。

- 原因：r30 的 O4 给带 hash 的 `/assets/*` 设了 `Cache-Control: public, max-age=31536000, immutable`；
  r31 的 `2026-12-26-player-light-letterbox` 改写了 `player.92c27cff.css` 内容但文件名不变 →
  已缓存过 r30 版本 css 的设备（主人刚装过 r30）不会重新请求，黑边补丁就不生效。
- 静态服务器 `s=(e.url||"").split("?")[0]` 会忽略查询串照常命中文件；浏览器缓存键含查询串 → 新 URL 重新拉取。
- 以后凡是改写带 hash 的 asset 内容，都需要类似 cache-bust（或改名）。
