# fix(live-show v2, 2026-12-25) — 直播窗创建/加载加固 + 计时日志

v1（2026-12-24）：上游 `createOrFocusLiveRoomWindow` 新建窗口 `show:false` 且不调用 `show()`，CPF v40 的
ArkTS 窗口延迟到 `show()` 才创建 → `ready-to-show` 永不触发 → 第一次点击不出窗口。补丁：创建后立刻
`show()/showInactive()`，再 `setTimeout(loadURL, 400)` 规避「窗口未就绪时首载不提交」。

v2（2026-12-25，bug 对话审查 D1/M2）：
- `show()` 后固定 400ms → **250ms**（日志实测 `createWindow`→`OhosWindow Show` 145ms，留 ~100ms 余量）；
- `loadURL()` 返回 Promise：`catch` → 重试（≤2 次，每次 800ms）；`did-fail-load`（非 -3）也走同一重试；
- **看门狗**：首次 load 后 2s 仍没见 `did-start-loading` → 重试一次（防「首载没提交」的旧病）；
- 重试前检查 `windowOpenedUrls.liveRoomWindow === W`（复用窗已换 URL 时旧闭包不重载旧 URL）与 `isDestroyed`；
- 新增计时日志（M2）：`live-room did-start-loading:` / `live-room dom-ready:`（`did-finish-load`/`did-fail-load` 已有）。
- 旧的 `Live room window created!`（WindowFactory）日志保留不变。
