# r73 审计报告核实（主对话只读复核）

- 日期：2026-12-29
- 复核对象：`docs/reports/2026-12-29-r73-code-audit.md`（提交 `28e5087`）
- 当前基线：`HEAD ce0ba46`（工作区干净；r72 构建 `1.21.2.3132` 待主人平板验证；r73 报告之后没有业务代码改动）
- 方法：逐条对照实际源码（ArkTS / 补丁源码）、解包后的最终 `bili-preload.js` 与 `main/app.js`、`verify_asar.py`（PASS，md5 `a45c8dc9…`、79,341,922 B）、对当前 asar 做内存态重放与反向重放（不写盘）、MCP 华为文档（窗口模式 / `shiftAppWindowFocus` / errorcode-window）。**本复核只读，没有改业务代码、没有改 asar/manifest、没有升版本或构建。**

## 0. 总结论

- r73 报告的**主体结论成立**：A 类大多数、B 类疑点、C/D/T 类绝大多数经核实为真；T1/T2/T4 已用实际数据复核确认。
- **有 1 条误报必须撤销：C3**（“鸿蒙设置扩展的 `addListener` 分支不可达”）。`biliBridgePc.addListener` 实际存在且可用，只是名字在上游 preload 里是 `\x` 转义混淆写法，直接 grep `addListener` 得到 0 次会误判。**不要删这个分支。**
- 另有 4 处表述需要修正：A1 的“其它窗口推进 ack”说法不准确；B6 对 MCP 约束的引文有偏差（MCP 只要求 `showWindow()` 成功并执行完毕，未提 `loadContent()`）；D5 写的 `backup_and_replace` 在 `patch_asar.py` 中并不存在（需先抽 helper）；B1 的“r72 新回归”需补充背景——`unMaximize` 自 r63 起就无条件 `recover()`，r72 只是新增了“进入全屏也 invoke `window/setFullScreen(true)`”，是否重新走入该路径取决于 Electron fullscreen 状态是否因此变 true，仍需 r72 真机日志确认。
- 建议顺序：**B1（等真机日志或直接加低风险守卫）→ A1/A2 → A3 → A4/A5 → T1/T2/T3 → C1/C2/C7 → D1/D2/D3/D5**；C3 撤销；D4 单独立项。

---

## 1. 必须先纠正的判断

### 1.1 C3 是误报：`biliBridgePc.addListener` 存在且可达

- 报告依据是“`/tmp/bili-preload-r72.js` 的 `contextBridge.exposeInMainWorld` 段；全文搜 `addListener` 为 0 次”。
- 实际解包当前 asar 的 `main/assets/bili-preload.js`，末尾暴露 `biliBridgePc` 的代码是混淆字符串，转义还原后为：

  ```text
  'biliBridgePc', { callNative:C, callNativeSync:D, once:F, addListener:G,
                    removeAllListeners:H, onMessage:I, sendToHost:J,
                    injectReportObserver:L, initDevModleSettings:N }
  ```

  对应源码里的 `'\x61\x64\x64\x4c\x69\x73\x74\x65\x6e\x65\x72'` 就是 `addListener`（`G` 内部是 `ipcRenderer.addListener(channel, cb)`）。直接 grep 字面量 `addListener` 看不到它，才会误判为 0 次。
- 主进程侧 `patches/fixes/2026-12-29-harmony-window-mode/new.txt` 的 `__wmBroadcast()` 用
  `wc["send"]("bpc/harmony-window-mode-changed", { "data": __wmSnapshot() })` 发给主窗；扩展页
  `patches/extensions/2026-12-29-harmony-settings/new.txt` 的 `window.biliBridgePc.addListener("bpc/harmony-window-mode-changed", ...)` 与 `norm(r)`（取 `r.data`）正好对上。
- **结论：C3 删除建议撤销**；这条实时同步链路是通的，保留。

### 1.2 A1 的“不能由其它窗口推进该命令的 ack”说法不准确

- `lastExecId` 是 preload 里每个窗口各自的局部变量，`/media/commands` 请求是每个窗口独立发起、独立带 `ack`；服务端 `respondCommands()` 每次返回完整 `recentCommands` 数组。**其它窗口推进自己的 `lastExecId` 不会影响主窗的 `lastExecId`，也不会让主窗丢失命令。**
- A1 真正的问题只有两个：① 服务端 `target` 恒为全局 `lastActiveIid`（最后一个上报媒体状态的播放窗 iid），主窗被排除在外；② 主窗收到 `target !== IID` 时只推进 `lastExecId`、不执行 `nav:`。
- 最小修复（只改 preload 即可，不必改 ArkTS）：在 `execCommand` 的 target 分支之前，先判断 `nav:` 且当前页是 `index.html`，命中就执行；非主窗不执行，各自推进自己的 `lastExecId` 无碍。若要保持协议洁净，也可以给每条 command 加 `targetIid`，`nav:` 不带 target 或带主窗 iid。

### 1.3 B6 的 MCP 引文要修正

- MCP `alliance/document/cn/harmonyos-references/arkts-apis-window-f` 原文是：`shiftAppWindowFocus` 的**目标窗口需确保具有获得焦点的能力……并确保调用 showWindow()成功且执行完毕**。**没有**“必须先完成 `loadContent()`”这句约束。
- 但 B6 的实际风险仍成立：`addProxy`（`WebAbility.ets:262`）早于 `loadContent`（约 678 行）；`showWindow()`/`activateWindow()` 可能在目标 Ability 尚未完成 `showWindow` 时调 `raiseWindowToFront()`，`shiftAppWindowFocus` 可能失败或未生效。建议按“`showWindow()` 完成 + 内容已加载（或 WINDOW_SHOWN）”做门控，而不是引用不存在的官方约束。

### 1.4 D5 的“直接复用 `backup_and_replace`”需改口

- `tools/patch_asar.py` 只有 `parse_asar` / `node_get` / `collect_files` / `build_asar` 和 `main()`，**没有 `backup_and_replace` 函数**；“备份 + `os.replace`”是写在 `main()` 里的内联代码。
- 重复确实存在；要做的是**先抽出一个公共 helper**（例如 `backup_and_replace(asar_path, new_raw, raw_md5)`），再让 `apply_patch.py` 复用，而不是“直接可复用”。

---

## 2. 逐项核实结果

### 2.1 A 类（运行时问题）

| 条目 | 结论 | 复核依据 / 修正 |
|---|---|---|
| A1 `nav:` 送不到主窗 | **成立** | `MediaSessionAdapter.handleMediaStatus` 在 `isShellWin` 处提前 return，主窗 iid 从不写入 `lastActiveIid`；`navigateToPage` 入队 `nav:`；`respondCommands` 恒带 `target: lastActiveIid`（播放窗）；主窗 `target!==IID` 只推进 `lastExecId`；播放窗执行 `nav:` 时 pathname 非 `index.html` 不做事。见上 §1.2 修正。 |
| A2 `__bpcPipRecover` 只覆盖 embedded 分支 | **成立（代码缺口）** | `patches/fixes/2026-12-29-pip-recover-event/new.txt` 的 `handleIsWindowVisible` 只在 `if (aI) { ... if (__bpcArg === "__bpcPipRecover") ... }` 内处理；非 embedded 分支只 `return !isWindowHide`。多窗口/自由多窗下播放窗是独立窗口，此标记被丢弃。实际症状需真机复现（报告已注明）。更好修法见 §3.2。 |
| A3 `harmony-window-mode` 状态机 | **成立** | 快速切回时 `__wmApply()` 因 `eff === __wmRuntimeMode()` 返回 `same`，但第一次 `switchMode` 仍在途；它完成后 `cur !== __wmLastCur` 分支会把当前平台显式覆盖值写成 `cur`（旧 runtime 方向）。`set` handler 丢弃 `r.success===false`，恒返回顶层 `success:true`；失败后不重试。冷启动残留 `PadModeFile` 可触发同样回写。 |
| A4 置前竞态 + `bpcFocusedWindowId` | **成立** | `activateWindow` 发起 `restore()` 后固定 120ms 调一次 `raiseWindowToFront`；`raiseWindowToFront` 在 `!target` / `MINIMIZE` / `focusedId<=0` 时直接 return，只有 `shiftAppWindowFocus` reject 才 200ms 重试。`bpcFocusedWindowId` 只在 `windowStageEvent ACTIVE`（285-290）与 `windowEvent WINDOW_ACTIVE`（400-406）写入，无初始化播种、`onWindowStageDestroy` 不清。 |
| A5 窗口销毁后定时器/重试链 | **成立** | `onWindowStageDestroy` 只 `clearInterval(fsReqTimer/decorTimer)` + `display.off`；800/2000ms、`scheduleViewportNudge`、`WINDOW_SHOWN` 250/900ms、display change 250/900ms、`syncPadNormalState` 350/520/900/1070ms、fs 桥 350/400ms 重试链均未清，`fsReqGen` 也未自增。 |
| A6 v4/v5 contextmenu 优先级与误吞 | **成立** | 最终 preload 中 v5 晚 prepend、先执行；v5 `blockTouchContextMenu` 对触屏（输入框除外）`preventDefault + stopImmediatePropagation`；v4 的 contextmenu 监听无输入框豁免、无鼠标排除（仅看 800ms 内 `touchmove > 2`）。触屏长按输入框抖动 >2px、或触控后 800ms 内真实鼠标右键会被 v4 吞。 |
| A7 v5 `pickSelectedVideo` 仍按 paused 加权 | **成立** | `touch-mobile-v5.js:446` 仍是 `score = ix * iy + (v.paused ? 0 : 1e7)`；selected-pip.js 的 r71 修复已去掉该加权并改用 `.app_selected--shown`。 |
| A8 `onMainDblClick` 时间戳当布尔 | **成立** | `touch-mobile-v5.js:668` `if (clickSuppressUntil || ...)`。r68 的 click 捕获监听先于 v5 执行并 `stopImmediatePropagation`，v5 `onMainClick` 没机会清 `clickSuppressUntil`；之后仍带 `.bpc-longpress-hover` 的卡片内 dblclick 被吞，直到点卡片外 `onMainDown` 清 0。 |
| A9 pip 监听/定时器、tap timer 未清理 | **成立** | `onPipEnter` 每次加匿名 `pause` 监听；未收到 leave 再 enter 会覆盖 `pipState` 并泄漏旧 `setInterval`；`onMainDown`/v4 `onDown` 清 press.timer 但不清 `selTapTimer`/`tapTimer`，320ms 内长按仍会触发单击 toggle。 |
| A10 四个文件桥写盘 fd 泄漏 | **成立** | `PadModeFile` / `BackRequestFile` / `AutoStartFile` / `SystemThemeFile` 都是同一 try 内 `openSync → writeSync → closeSync`；`writeSync` 抛错时 fd 未关。 |
| A11 `.bpc-fs-req` 单槽覆盖丢请求 | **成立，且比报告更严重** | 单文件时间戳覆盖即会丢 window A 的请求；另外 `handleSetFullScreen` 写临时文件名 `__fsReqPath + ".tmp-" + process.pid`，**同进程多窗口用同一个 tmp 名**，并发写还可能互相覆盖/rename ENOENT。建议按 wid 分文件或追加行队列，并让 tmp 名带 wid+随机/时间戳。 |

### 2.2 B 类（高风险待验证）

| 条目 | 结论 | 复核依据 / 修正 |
|---|---|---|
| B1 平板普通模式 `unMaximize → recover()` | **代码路径成立；是否 r72 新回归需 r72 真机日志** | `unMaximize` 只跳过 `FLOATING`；平板普通模式主窗是 `FULL_SCREEN`，不会命中跳过 → `recover()`。MCP《window-mode-overview》：`recover()` 用于全屏/分屏窗口，自由窗口状态下恢复到 `FLOATING`；`FULL_SCREEN` 是非自由窗口下主窗启动默认态。需补充：r63 起 `unMaximize` 就无条件 `recover()`，r72 新增的是“进入全屏也 invoke `setFullScreen(true)`”，若这使 Electron 的 fullscreen 状态由 false 变 true，退出时才会重新走 `UnMaximize`。修法（报告建议方向对）：`applyPadTopRect(windowClass, id, false)` 之后加 `if (this.ctxAdapter.isPadNormalModel()) return;`；`setFullscreen` 里 `maximize` 也加 `status !== FULL_SCREEN` 守卫（与 fs 桥一致）。 |
| B2 fs 桥与 Electron `setFullScreen` 双路径并发 | **可能，需 r72 日志** | 同一请求先 `win.setFullScreen` 再 100ms 轮询 fs 桥；`setFullscreen` 无条件 `maximize`，fs 桥见 `status !== FULL_SCREEN` 再 `maximize`；退出路径也可能重复 `recover`。建议给 `setFullscreen` 加 `status === FULL_SCREEN` 早退（只保留 `applyPadTopRect`），让 fs 桥/Electron 任一路先到都成为幂等 no-op；真机看 `[fs-bridge] maximize failed` / `recover failed ...1300001`。 |
| B3 2in1 冷启动无 `.bpc-pad-mode` 首写 | **成立** | `onWindowStageCreate` 的 `PadModeFile.write` 在 `deviceInfo.deviceType === 'tablet'` 内（214-224）；另有 793-813 的观察器也包在 `deviceInfo.deviceType == 'tablet'` 内；`syncPadNormalState` 只由 `windowStatusChange` / tablet 观察器调用。2in1 上文件缺失时 app.js `__wmReadPad()` 返回 null → 轮询 return，`set` 时 `__wmApply` 返回 `pad-unknown`——鸿蒙设置在 2in1 上不生效。修法：去掉 tablet 门控（2in1 写 0），并在 `onCreate`/`onWindowStageCreate` 首写一次。 |
| B4 fs 桥 `reqT < fsReqStartAt - 2000` 丢慢加载首请求 | **成立（低概率）** | `startFsReqBridge` 在 `loadContent` 回调里才调（`WebAbility.ets:714-718`），`fsReqStartAt = Date.now()`；过滤在 1175。若 loadContent 超过 2s 且期间产生请求会丢。更稳做法：用 Ability 创建时间/会话 epoch 而不是“开始监听前 2s”，或在文件里写 boot/session id。 |
| B5 全局 `bpcPadFs` 跨窗口/跨模式残留 | **成立** | `AppWindowAdapter` 443 行写全局 `AppStorage.bpcPadFs`；`syncPadNormalState`（1258-1310）在离开普通模式时未清该值；`onWindowStageCreate` 656 行每个新窗口都会重置全局 0（多窗口下会改到别的窗口共享值）；页面 `getPadTop()` 在 `padNormal===1` 时直接读全局 `padFs`。 |
| B6 `shiftAppWindowFocus` 时机 | **风险成立，引文见 §1.3** | 需要 `showWindow()` 完成；`addProxy` 早于 `loadContent`。建议加 `contentLoaded` 标记或把置前挂到 `WINDOW_SHOWN` / `showWindow` 的 Promise 之后。 |
| B7 selected-pip pause guard 覆盖/时长 | **低风险，代码事实成立** | guard 装在所有 `index.html` 主世界，仅当 `document.pictureInPictureElement === this` 且 8s 内；只抑制页面 JS `pause()`，不影响系统 PiP 原生暂停按钮。需真机确认 `visibleChange false` 是否总在 8s 内到达；若超时再调窗口。 |
| B8 直播页 DOM 选择器 | **真机项** | `attachLiveDoc` 给命中的 doc 打 `__bpcT5LiveAttached` 并停止改投；`attachLiveFrame` 每次固定按 `.pc-live-main iframe` → `iframe[src*="/blanc/"]` → 任意 iframe 选择，首个若是非播放器 iframe 则不会自动改投到播放器。建议先验证 iframe 内存在 `video` 再打标，或优先 `iframe[src*="/blanc/"]`；真机日志确认 `live iframe attached <pathname>`。 |
| B9 r72 桥日志未确认 | **真机项** | 当前只有 r71 日志（15:01–15:04），r72 包待主人验证；`process.getBuiltinModule('fs')` 在 Electron 40 / Node 24 可用，仍需日志确认 `fs-req wid=…` 与 `[fs-bridge] start … sysId=…` 及 wid 一致。 |

### 2.3 C 类（死代码）

| 条目 | 结论 | 复核依据 / 修正 |
|---|---|---|
| C1 页面 `getStatusBarHeight` | **成立** | 全仓（排除 build）仅 `Index.ets:92`、`NodeHandleWindow.ets:198` 两处定义；对应页面的 `statusBarHeight` 字段只被死方法使用；`WebWindow`/`WebNodeHandleWindow` 仍消费 LocalStorage key，`WebAbility` 的写入不要删。 |
| C2 v5 `fireCardHover` | **成立** | 最终 preload 只有 1 次命中（定义本身，约 938 行）；r69 的 `touch5-r69-card-hover` 已删除 `openCardHover/closeCardHover` 里的两处调用。 |
| C3 扩展 `addListener` 分支 | **❌ 不成立（误报）** | 见 §1.1：`biliBridgePc` 暴露对象里有 `addListener`（混淆转义），勿删。 |
| C4 v4 死变量/死条件/选择器 | **成立（选择器假设未从 asar 验证）** | `styleInjected` 仅写不读；`lastCtlAt` 仅写不读；`g.cancel` 初始 false 且无 true 赋值（372/427 恒定通过）；v5 先注册 `mousemove` 的 `suppressTouchHover` 且 `stopImmediatePropagation`，v4 的 `mousemove` 兼容分支对触屏不可达。r68 `.video_card--more .more_dropdown` 依赖 B 站 DOM 结构，asar 内无法验证，但第二个 `.more_dropdown` 兜底，不影响功能。 |
| C5 contextIsolation 下兜底分支 | **成立（事实），建议保留并注释** | 最终 app.js 确认 `"contextIsolation": !![]`（true）；`window.biliPlayer` 在 preload 隔离世界不可见（`biliBridgePc` 是 `exposeInMainWorld` 给页面主世界的，preload 自己也看不见）。分支成本极低，作为降级兜底保留并加注释更稳；要删就三个一起删干净。 |
| C6 `__arkwid`/`ARK_WID` 从未生效 | **成立** | 全仓源码只有 media-bridge 的读取和 ShareMetaService 两处注释；没有任何 ArkTS/主进程代码给窗口 URL 追加 `__arkwid`；`ShareMetaService` 自己也标注 awid 恒 -1。 |
| C7 工具死代码 | **成立** | `verify_asar.py:58` `res` 赋值后未读；`patch_asar.py:41` `PAD3` 未引用；`read_asar.py:17` `import os` 未使用。 |
| C8/T4 `pad-ui-pip-v2/v3` 被跳过 | **成立** | v1 `pad-ui-pip.js` 已内含 `exitFullscreen` 与 `disablePictureInPicture` 两处文本，重放时 v2/v3 `new in text` 命中 SKIP。 |
| C9 v5 只写字段 `p.doc`/`pipState.t0`/`liveG.x` | **成立（低）** | `p.doc` 只赋值；`pipState.t0`、`liveG.x` 无读取（`p.t0`/`g.t0` 是其他对象自己的字段，别混淆）。 |

### 2.4 D 类（重复代码）

| 条目 | 结论 | 说明 |
|---|---|---|
| D1 四份写盘逻辑 | **成立** | 四个类的路径去重 + open/write/close + 计数完全同构；抽 `AppBridgeFile.write(...)` 同时修 A10。注意保留 AutoStart/SystemTheme 的 `lastWritten` 去重语义。 |
| D2 矩形公式三处 | **成立** | `applyPadWindowRect` / `applyPadTopRect` / `onPadWindowStageCreate` 在 deltas=0 时等价（已代入验证）；抽纯函数 `computePadContentRect`。 |
| D3 抖动与 `scheduleViewportNudge` | **成立** | 350/520/900/1070 正好等于 `scheduleViewportNudge(win,350)` + `scheduleViewportNudge(win,900)`（各 170ms 间隔恢复）。替换时注意保持先 350 后 900。 |
| D4 preload 大量重复 | **成立，但范围大** | 建议先抽 `getPort`、`touchGet`（含 sendCmd/flush）、HUD 三个纯 helper；卡片状态机合并需回归长按/双击/菜单。r68 `fromTouch` 确实缺 `pointerType==='mouse'` 排除（`touch-mobile-v5-r68.js:48-53`），应统一到 v5 的实现。 |
| D5 补丁工具重复 | **部分成立** | 读取/幂等/锚点校验、备份替换、`parse_asar` 三份确实重复；但 `patch_asar.py` 无 `backup_and_replace` 函数（见 §1.4），需先抽取再复用。 |
| D6 `avoidAreaChange` 监听重复 | **成立（可选）** | `WebAbility.ets` 两处注册（约 528-599 与 1338-1372）；当前设备 `isSystemModePc=true` 后者跳过，其它形态需验证。低优先。 |

### 2.5 T 类（工具链/manifest）

| 条目 | 结论 | 复核依据 / 修正 |
|---|---|---|
| T1 `apply_patch.py` 对已打补丁 asar 非幂等 | **实测成立** | 在内存里对当前 asar 按 `replay_order` 重放：4 个 append/prepend 会重复写入（`2026-12-23-media-bridge`、`2026-12-23-theme`、`2026-12-27-player-touch-gestures-v2`、`2026-12-28-touch-mobile-v5`），随后 `2026-12-28-visible-change-sync` 在 app.js 因 anchor=0 失败。与报告完全一致。建议加块标记/起点 sha256 校验；不要直接重跑旧补丁。 |
| T2 manifest 3 个 delta 错 | **成立** | 反向重放得：`Settings.b61bdda0.js` 上游 128,063、当前 128,870 → 807（manifest 536）；`index.8e510a75.css` 上游 37,565、当前 38,399 → 834（manifest 363）。preload 原始反向因 4 个 prepend 块还原不完整，但会话记录给出 79,417（+44,063）→ 上游 35,354，正确 delta 221,965，manifest 87,224 错。建议脚本按 `size - upstream_size` 自动生成。 |
| T3 `verify_asar.py`/`fetch-asar.sh` 漏扩展 | **成立** | `verify_asar.py` 只查 size/sha256、文件数、3 个路径、companions；不查 md5、不查 `files_changed_vs_upstream` 的 size/delta、不查扩展 `page.js`。`fetch-asar.sh` 用上游 `extensions` 整目录覆盖，之后 `verify_asar.py` 仍 PASS。建议 manifest 存扩展文件 size/sha256，verify 校验，fetch 自动重放或显式失败。 |
| T4 同 C8 | **成立** | — |
| T5 补丁工具小问题 | **成立** | `apply_patch.py`/`patch_asar.py` 的临时文件写在 asar 同目录（`asar + '.tmp-apply'` / `'.tmp-patch'`），SIGKILL 可残留 79MB；`apply_extension_patch.py:37` 直接 `open(target,'w').write` 非原子；`apply_patch.py` docstring 仍说备份在 asar 同目录（实际 `/tmp/bpc-backups`）；`patch_asar.py` docstring 也未说明默认 `/tmp`；manifest `note` 停在 r70（已核实末尾为 r70 文字）。 |

### 2.6 E 类（已核对无问题部分）

- `verify_asar.py` 本机复核 PASS：79,341,922 B / sha256 `8eb23e87…` / 7,842 文件 / 7 个 `.node` / 4 个 companion；md5 实测 `a45c8dc9…` 与 manifest 一致。
- manifest `patches` / `replay_order` / 磁盘 75 个补丁目录三者集合完全一致、无重复、无缺失（脚本核对）。
- `files_changed_vs_upstream` 11 个文件 size 与实际一致；仅 3 个 delta 错（T2）。
- `AbilityManager.getProxy`、`display.on/off`、`shiftAppWindowFocus` 存在性、`process.getBuiltinModule` 等 E 项结论与源码一致（未逐行复跑系统调用）。

---

## 3. 更好的解决方案（按模块）

### 3.1 A1 `nav:`（只改 preload 的最小修补）

在 `media-bridge-snippet.js` 的 commands 轮询回调里，对 `id > lastExecId` 的每条命令先做：

```js
if (cmd.indexOf('nav:') === 0 && String(location.pathname || '').indexOf('index.html') >= 0) {
  execCommand(item);                // 主窗执行，不依赖 target
} else if (!target || target === IID) {
  execCommand(item);                // 其它命令保持既有 target 过滤
}
lastExecId = item.id;
```

这样无需改 ArkTS 的 `lastActiveIid` 协议；非主窗仍只推进自己的 `lastExecId`。若后续想让媒体命令也严格按窗口路由，再引入每条 command 的 `targetIid`。

### 3.2 A2 非 embedded 分支也要补两个事件

不要在非 embedded 分支直接 return。建议（复用主进程已有的 `eventsService.sendEventToWindow`；app.js 里 `window/visibleChange` 对独立 BrowserWindow 就是用它发的）：

```js
// 伪代码（改在 handleIsWindowVisible 的非 embedded 分支）
const win = this.getSenderWindow(aH);
const vis = !this.utilsService.isWindowHide(win);
if (vis && __bpcArg === '__bpcPipRecover') {
  this.eventsService.sendEventToWindow(win, 'window/visibleChange', { data: true });
  this.eventsService.sendEventToWindow(win, 'window/playerWindowRecover', { data: null });
}
aH.returnValue = vis;
```

embedded 分支逻辑保持不动；验证场景要覆盖自由多窗/电脑模式下的独立播放窗 PiP 返回。

### 3.3 B1/B2 统一原生状态权威 + 状态守卫

- `unMaximize`：保留 `applyPadTopRect(windowClass, id, false)`（必须先把 `bpcPadFs` 置 0、恢复顶部避让），随后 `if (this.ctxAdapter.isPadNormalModel()) return;`，与 fs 桥 `if (isPad) return;` 同口径。
- `setFullscreen`：`maximize(ENTER_IMMERSIVE)` 前加 `if (status !== window.WindowStatusType.FULL_SCREEN)` 守卫（与 fs 桥一致）；平板普通模式本来已是 `FULL_SCREEN`，不会重复 maximize / 触发 1300001。
- 若求彻底：让 fs 桥成为唯一原生全屏执行者，Electron `win.setFullScreen` 只负责 Electron 内部状态；两路都靠 `getWindowStatus()` 幂等，保留哪一路都不会互相打架。

### 3.4 A3 状态机重写要点

- 用“期望状态 + 在途代数”驱动，不再用 `__wmLastPad/__wmLastCur` 事件比较：
  - 每次 tick 读 `pad`，算 `eff = __wmEffective(pad)`；若 `switching` 在途则等待；若 `eff === runtimeMode()` 直接收敛；
  - `switchMode` 完成后才更新 `lastPad/lastCur`；`r.success === false`（busy/error）时保留期望状态，按 300/600ms 回退重试或回滚，不能静默；
  - `set` handler 返回 `success: r.success !== false`，并把 `result` 透传；
  - 冷启动 `__wmReadPad()` 在 ArkTS 首写前可能读到旧值：app.js 可以在文件 mtime/内容中带 bootId，或 ArkTS 在 `onCreate` 里先写一次（见 B3）。

### 3.5 A4/A5 焦点与定时器

- A4：`activateWindow` 中 `restore().then(() => this.raiseWindowToFront(id))`；`showAbility().then(...)` 同样；`raiseWindowToFront` 失败重试时重新从 `AppStorage` 读最新焦点 id（并使用 `windowStage.getMainWindowSync().isFocused()` 做一次播种/兜底）。`WebAbility` 监听 `WINDOW_ACTIVE`/`ACTIVE` 时写 id，`INACTIVE`/`onWindowStageDestroy` 时若当前值属于本窗口则清 0（或用 `window.getLastWindow` 之类的真实焦点查询）。
- A5：在 `WebAbility` 内加 `private destroyed = false` 和 `private timeouts: Array<number>`（或 `Set<number>`），统一封装 `setTimeout`；`onWindowStageDestroy` 里 `destroyed = true`、清全部 timeout、`fsReqGen++`；每个 toast 回调入口先判 `destroyed`。D3 合并后定时器数量还会减半。

### 3.6 A10/D1 文件桥 helper

抽 `web_engine/src/main/ets/utils/AppBridgeFile.ets`：

```ets
static writeAppFile(ctx, name, content, opts?): boolean {
  // 路径去重（ability + application 的 cache/files）
  // try { fd = openSync(...); writeSync(fd, content); } finally { if (fd >= 0) closeSync(fd); }
  // lastWritten 去重（仅需要时）
}
```

四个类只保留“内容/业务逻辑/日志前缀”。同时解决 A10 与 D1。

### 3.7 T 类工具链

- T1：append/prepend 补丁 `new.txt` 首行加稳定块标记（如 `// ===== BPC-PATCH:<dir-name> =====`）；`apply_patch` 检测到标记但整块 `new` 不在文本中时，报“已应用但被后续补丁改写，请从 pristine 重放”，不再重复写入。再加 `--FROM-PRISTINE` / 起点 `sha256` 校验（对照 manifest `local_build.upstream_sha256`），从根上避免半途落盘的重复注入（当前每个补丁单独 `os.replace`，无整体回滚）。
- T2：manifest 的 delta 用 `size - upstream_size` 重算；`verify_asar.py` 校验 `delta === size - 已知上游大小`（若 manifest 存 upstream_size 最稳）。
- T3：`extension_patches` 改为对象数组（`dir` + `file` + `size` + `sha256`）；`verify_asar.py` 校验扩展文件哈希/大小并补 md5、`files_changed_vs_upstream` 校验；`fetch-asar.sh` 复制完上游后自动按 manifest 调 `apply_extension_patch.py`（失败即退出），或至少打印“需手动重放”。
- T5：临时文件放 `/tmp`（或 `TMPDIR`）+ `try/finally` 清理；`apply_extension_patch.py` 用临时文件 + 读回校验 + `os.replace`；统一 docstring 与 `note`。

---

## 4. 建议执行顺序（供主人定方向）

1. **先等/看 r72 真机日志**（主人还没验 r72），重点确认 B1/B2/B4/B5/B9；若确认 B1，先加 `unMaximize`/`setFullscreen` 状态守卫（低风险、与 fs 桥一致）。
2. **A1**（纯 preload 小改，立即可做）+ **A2**（非 embedded 分支补两个事件）——报告优先级一致。
3. **A3**（状态机重写，修改面集中）→ **A4/A5**（焦点播种/清理 + timer 统一清理）。
4. **T1/T2/T3**（工具链/manifest；即使暂不动运行时也该先修，避免下次 fetch/replay/审计误判）+ **T5**。
5. **C 类**：先做 C1/C2/C7（纯删除、零风险）；C3 撤销；C4/C5/C6/C9 按需清理（C5 建议保留并注释）。
6. **D 类**：D1/D2/D3/D5 随对应修复一起做（A10 跟 D1、A5 跟 D3）；D4 单独立项，需完整触控回归；D6 可选。

## 5. 额外发现（报告未列，复核时顺带看到）

- **A11 的临时文件 race**：`__fsTmp = __fsReqPath + ".tmp-" + process.pid` 同进程多窗口同名，应带 wid/时间戳；否则并发写可能互相覆盖，比“100ms 单槽覆盖”更早丢请求。
- **（更正）原 §5 所记 v5 `repaintVideo` 重复行是误记**：r74 动手前复查最终 preload 仅 1 处 `var vd = v.style.display;`，未做任何改动。
- **A4 的 `raiseWindowToFront` 初次调用只在 `activateWindow` 的 120ms 定时器里**（`showWindow` 非 hidden 分支也会调一次）；若 `restore()` 超过 120ms，两个入口都可能在 MINIMIZE 状态下 return，需按 §3.5 挂 Promise。

## 6. 本复核未改动

没有改任何业务代码、asar、manifest、版本号或文档（除本复核报告外）；`verify_asar.py` 仍 PASS，asar md5 仍为 `a45c8dc9…`。

## 7. 补充（2026-12-29 20:33）

- 主人反馈 **r72 核验通过**（“r72 没啥问题”）：r72 全屏/窗口状态同步、跨窗口置前等项真机通过。B1 所疑“r72 普通模式 `unMaximize → recover()` 回归”未复现，降级为**防御性一致性加固**（仍建议与 fs 桥同口径加 `isPadNormalModel()` 早退 + `setFullscreen` 状态守卫）；B2/B9 真机项随之无可见问题。B3（2in1 首写）/B4/B5/A1/A2/A3/A4/A5/T1–T5/C/D 仍按正文处理。r72 已验通过，发行版是否上传待主人放行。

## 8. 落地（2026-12-29 21:0x）

- r74（`1.21.2.3133` / `102103133`，asar 81 补丁，已出包待主人验）已按本复核报告修复：A1–A11 中可代码修复项、B1/B2/B3/B4/B5/B6 守卫与配套、C1/C2/C4/C7/C8/C9、D1/D2/D3/D5/D4-fromTouch、T1–T5；C3 保持不动（误报）；D4 大重构/D6 合并/C5/C6/B7 按 §4 保留或另开轮。详见 `docs/sessions/2026-12-29-r74-audit-fixes.md`。
