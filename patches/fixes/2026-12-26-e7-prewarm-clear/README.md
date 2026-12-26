# e7-prewarm-clear —— 退出时清掉预热窗 timer

- 配套 `2026-12-25-e7-prewarm`（新版把 timer 存到 `global.__bpcPrewarmTimer`，回调带
  `playerWindow / isAppQuited / isAppSlept` 守卫）。
- 本补丁：在 `before-quit` 处理器开头 `clearTimeout(global.__bpcPrewarmTimer)`，避免退出流程里 1.2s
  到点前又建一个预热播放窗（守卫其实已挡住，这是双保险）。
