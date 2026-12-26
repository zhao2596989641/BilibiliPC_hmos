# 2026-12-26-o5-applog-entry

`watchAppLogChange()` 入口 OHOS 直接 return（一行 guard），不再往 `watchAppLogFile` 传 4 个名字各打一条
`watchAppLog skipped (ohos)`。配合 `2026-12-25-o5-applog`（watchAppLogFile 里的 early return，仍保留兜底）。
