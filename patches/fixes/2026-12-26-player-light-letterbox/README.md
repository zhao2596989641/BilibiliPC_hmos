# 2026-12-26-player-light-letterbox

fix(player-letterbox-black v1)：浅色主题下播放窗/全屏的视频上下留白（letterbox）压成黑底。

- 上游浅色皮肤规则：`html.bili_light .bpx-player-video-wrap video{background:rgba(255,255,255,.92)}`
  （`render/assets/player.92c27cff.css`），视频元素自带 92% 白底 → 视频比例与容器不符时上下留白露白。
- 修法：向 `render/assets/player.92c27cff.css` 末尾追加（append 模式）：
  ```css
  html.bili_light .bpx-player-video-wrap,
  html.bili_light .bpx-player-video-wrap video,
  html.bili_light video.bpx-player-video{background-color:#000!important}
  ```
- 只压视频区（wrap + video 元素）；页面/侧栏/卡片仍浅色。
- 旧壳 `feat(theme-fix2)`（2026-10-17）同款规则（旧壳还多了全屏容器链选择器，本版上游已无那套容器类名）。
- 注意：文件名带 hash；上游升版需更新 inner 路径（本工程锁 v1.21.2-1）。
