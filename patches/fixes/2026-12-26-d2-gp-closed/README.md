# d2-gp-closed —— gp view 关闭时按运行时值销毁

- 原：`registerLiveRoomWindowEvents()` 开头 `{liveRoomWindow: X, liveRoomGpView: Y} = this["configService"]` ——
  r29 `d2-gp-create` 把 liveRoomGpView 置 null 后，Y 在注册时恒为 null；`closed` 里的
  `Y["webContents"]["close"]()/destroy()` 永远 TypeError 被 catch 吞掉（延迟创建的 `__gv` 不会回填闭包变量）。
- 新：`closed` 里 `const __gpv = this["configService"]["liveRoomGpView"]`，判空后 close/destroy，再置 null。
- 依据：bug 对话全篇审查 P-H4 / 主对话二次审查确认。
