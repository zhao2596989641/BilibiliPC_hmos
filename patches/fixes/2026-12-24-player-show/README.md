# fix(player-show v1, 2026-12-24) — 播放窗冷创建不再等 ready-to-show

CPF v40 的 ArkTS 窗口延迟到 `show()` 才创建；上游 `createOrFocusPlayerWindow(R=true)` 新建窗口时
注册 `once("ready-to-show", () => show())`，在没有 ArkTS 窗口/表面时 `ready-to-show` 不触发 → 死锁。
通常有预热窗复用（`T.show()` 立即触发）掩盖了问题；但预热窗被销毁后（如切换账号/重建）冷创建会卡住。
补丁：把 `once("ready-to-show", () => a4[...]())` 改为立即调用 `a4[...]()`（即 show()）。
