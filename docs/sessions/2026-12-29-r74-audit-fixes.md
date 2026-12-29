# r74 · r73 审计项修复批（A/B/C/D/T，剔除 C3 误报）

- 时间：2026-12-29 20:33–21:0x
- 基线：r72 `1.21.2.3132`（主人 20:33 反馈核验通过）；r73 审计报告主对话复核见 `docs/reports/2026-12-29-r73-code-audit-review.md`（提交 `c32f0d7`）
- 版本：**r74 = `1.21.2.3133` / versionCode `102103133`**（release，待主人平板验证）
- 本批不含 C3（`biliBridgePc.addListener` 是误报，未删）；D4 大重构与 D6 监听合并按复核报告另开轮，其余已确认项均已处理。

## 1. 改动（按审计类别）

### ArkTS 壳层
- `web_engine/src/main/ets/adapter/AppWindowAdapter.ets`
  - **B1**：`unMaximize` 在 `applyPadTopRect(false)` 后 `if (ctxAdapter.isPadNormalModel()) return;`（与 fs 桥 `if (isPad) return;` 同口径，平板普通模式不再 `recover()` 成自由悬浮窗）。
  - **B2**：`setFullscreen` 在 `maximize(ENTER_IMMERSIVE)` 前检查 `getWindowStatus() === FULL_SCREEN` 则跳过（避免重复 maximize / 1300001）。
  - **A4**：`activateWindow` 去掉固定 120ms 定时器，改为 `restore().then(...)` 后再 `showWindow + raiseWindowToFront`；`showWindow` 的 `showAbility().then` / 失败 `restore().then` 也补 raise。
  - **B6**：`raiseWindowToFront` 先看 `WebProxy.isContentReady()`，未就绪记入 `pendingRaiseIds`，由 `notifyContentReady(wid)` 在 WebAbility loadContent 完成后再 raise。
  - **B5**：`applyPadTopRect` 通过 `WebProxy.setPadFsState(full)` 写本窗口 LocalStorage 的 `bpcPadFs`（不再写全局 AppStorage）。
  - **D2**：矩形公式改 `computePadContentRect`。
- `web_engine/src/main/ets/ability/WebAbility.ets`
  - **A4**：`getMainWindow` 回调里 `data.isFocused()` 播种 `bpcFocusedWindowId`；`windowStageEvent INACTIVE` 清本窗口焦点记录；`onWindowStageDestroy` 清 `bpcFocusedWindowId`（若仍是本窗口）并清 `contentLoaded`。
  - **A5**：新增 `scheduleTimeout/clearAllTimeouts` 登记所有 timeout（800/2000、nudge、fs 重试、min-close、syncPadNormalState 抖动）；`onWindowStageDestroy` 置 `destroyed=true`、`fsReqGen++`、统一清理。
  - **B4**：`fsReqStartAt` 提升到 `onWindowStageCreate` 开始设置（不再放 loadContent 回调），过滤条件改为 `reqT < fsReqStartAt`（去掉 -2000ms 窗口）。
  - **A11**：`pollFsReq` 改读按窗口分文件 `/data/storage/el2/base/cache/.bpc-fs-req-<windowSystemId>`；`applyFsReqNative` 入口检查 `destroyed`。
  - **B3**：`PadModeFile.write` 去掉 `deviceType === 'tablet'` 门控（2in1/其它形态首写 0）；tablet 的 `updateWindowPcmodeSwitchStatus` 仍保留。
  - **B5**：`bpcPadFs` 改本窗口 LocalStorage（`this.pageStorage.setOrCreate`）；`padTopInset` 读 `this.padFsFull`；`syncPadNormalState` 离开普通模式/模式切换时 `setPadFsState(false)`。
  - **D2/D3**：`applyPadWindowRect`/`onPadWindowStageCreate` 用 `computePadContentRect`；`syncPadNormalState` 的 350/520/900/1070ms 改两次 `scheduleViewportNudge(350/900)`。
- `web_engine/src/main/ets/interface/WebProxy.ets`：新增可选 `isContentReady()` / `setPadFsState(full)`。
- `electron/src/main/ets/pages/Index.ets`、`NodeHandleWindow.ets`：**C1** 删 `getStatusBarHeight()` 和页面 `statusBarHeight` 字段；`bpcPadFs` 改 `@LocalStorageProp('bpcPadFs')`。
- **A10/D1** 新增 `web_engine/src/main/ets/utils/AppBridgeFile.ets`；`PadModeFile/BackRequestFile/AutoStartFile/SystemThemeFile` 改用它（路径去重 + `try/finally` 关 fd）。
- **D2** 新增 `web_engine/src/main/ets/utils/PadRectUtil.ets`（`computePadContentRect`）。

### asar / preload 补丁（8 个新目录，追加在 manifest `replay_order` 末尾；旧补丁不动，从 pristine 全链条可重放）
- `patches/fixes/2026-12-29-r74-nav-main`（**A1**）：`nav:` 命令不再受 `target` 过滤，`index.html` 主窗收到就执行；其它窗口只推进自己的 `lastExecId`。
- `patches/fixes/2026-12-29-r74-pip-recover-multi`（**A2**）：`handleIsWindowVisible` 非 embedded 分支在可见且 `__bpcPipRecover` 时，向 `getSenderWindow` 发送 `window/visibleChange {data:true}` + `window/playerWindowRecover {data:null}`（用 `eventsService.sendEventToWindow`）。
- `patches/fixes/2026-12-29-r74-harmony-pad-stale` + `-harmony-wm-state`（**A3**）：`__wmReadPad` 忽略 mtime 早于 `__wmBootAt-3s` 的上一会话残留；状态机改为在途目标/完成后更新 `__wmLastCur`/busy-error 退避重试（400ms 起×2 上限 4s）/`set` 返回真实 `success`/区分自身切换与外部软件设置变化。
- `patches/fixes/2026-12-29-r74-fs-req-per-window`（**A11**）：app.js 写 `.bpc-fs-req-<wid>`，tmp 名 `.tmp-<单调时间戳>`。
- `patches/fixes/2026-12-29-r74-v5-touch`（**A7/A8/A9/B8/C2/C9**）：精选选视频去 paused 加权+优先 `.app_selected--shown`；dblclick 时间戳用 `&& Date.now()<=clickSuppressUntil`；onMainDown 清 `selTapTimer`；PiP pause 监听具名并 leave/重入清理 + 清定时器；live iframe 优先 `/blanc/` 且无 video 不标记；删 `fireCardHover`、`p.doc`、`liveG.x`。
- `patches/fixes/2026-12-29-r74-v4-touch`（**A6/A9/C4**）：contextmenu 只处理触屏并豁免输入框/可编辑元素；onDown 清 `tapTimer`；删 `styleInjected`/`lastCtlAt`/`g.cancel`/`mousemove` 兼容分支。
- `patches/fixes/2026-12-29-r74-r68-touch`（**D4/C4**）：r68 `fromTouch` 补 `pointerType==='mouse'` 排除；`moreMenu` 只用 `.more_dropdown` 选择器。

### 工具链 / manifest（T / C7 / C8 / D5）
- `patches/apply_patch.py`：支持 `ops` 多段 replace；append/prepend 可选 `marker`（缺省取 new 首行≥12 字符）发现“已应用但被后续改写”即报错；临时文件移 `.bpc-tmp/`（与 asar 同文件系统）；备份仍 `/tmp/bpc-backups`。
- 新增 `patches/replay_all.py`：仅当当前 asar sha256 == manifest.upstream_sha256 才全量重放 `replay_order`，校验结果 sha256 == result.sha256，`--write` 才原子替换。
- `tools/patch_asar.py`：抽出 `make_tmp_path` / `backup_and_replace`；删 `PAD3`（C7）；临时文件默认项目根 `.bpc-tmp/`（已加 `.gitignore`）。
- `scripts/verify_asar.py`：改用 `patch_asar.parse_asar`；补 md5、`files_changed_vs_upstream` 的 size/upstream_size/delta、`extension_patches` 的 size/sha256、`patches` 与 `replay_order` 一致性校验；删死变量 `res`（C7）。
- `patches/apply_extension_patch.py`：临时文件 + 读回校验 + `os.replace` 原子写（T5）。
- `scripts/fetch-asar.sh`：重装上游 extensions 后按 manifest `extension_patches` 自动重放（T3）。
- `tools/read_asar.py`：复用 `patch_asar.parse_asar`，去掉未用 `import os`（C7/D5）。
- `vendor/asar/v1.21.2-1/manifest.json`：**T2** 修正 3 个 delta（preload 221,965 / Settings 807 / index.css 834）并补 `upstream_size`；**T3** `extension_patches` 改对象（dir/file/size/sha256）；**T4** 移除 `pad-ui-pip-v2/v3`（v1 已含其文本，恒 SKIP；目录保留并加 NOTE.md）；追加 8 个 r74 补丁（81 个）；更新 result 与 note。
- `patches/features/2026-12-23-theme/README.md`：备份/临时文件说明同步（T5）。

## 2. 构建与产物

- 首次构建失败（ArkTS 编译）：`PadRectSource` 结构类型不被允许（3 处）→ 改为 `window.WindowProperties`；`AppBridgeFile` 把 `fs.openSync` 返回值当 number → 改 `fs.File` + `finally closeSync`；修正后重建。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release` → **BUILD SUCCESSFUL in 59 s 613 ms**（2026-12-29 20:58）。
- 应用层：asar **81 补丁** → md5 `4cf99f3be198c0fc7d1af4fd7f87a2a6` / sha256 `c662fbbd144c6d744b7cd30e00a08c31d965f497a7bcdf53ec8c9f9426ef3383` / 79,347,799 B；`verify_asar.py` **PASS**（size/sha256/md5/7,842 文件/7 `.node`/4 companion/changed 11 文件/extension page.js/replay_order 81 全过）；app.js 997,522 B / preload 260,331 B；`node --check` 双 PASS。
- 扩展 `page.js`：8,569,349 B / sha256 `58825676b8100f5c6e152a60b2a60a482c0603dafde8f8763e73d7c6e724db16`（未变，verify 已验）。
- 产物（已复制 Download）：
  - `哔哩哔哩-1.21.2.3133-signed.hap`：309,211,266 B / sha256 `fc11f5891670852b846a05b3839d856994be4023d9c732ffc0d26c14e0f4eecb`
  - `哔哩哔哩-1.21.2.3133-unsigned.hap`：307,586,274 B / sha256 `53f7fe117a60d0cd6384c9d06d8de7d78f776a5a07417b5af330dc87297893e2`
  - HAP 内 `module.json` versionCode=102103133 / versionName=1.21.2.3133；HAP 内 app.asar md5/大小与 manifest 一致。
- 追加验证：用 r72 asar 备份 + 临时 manifest 只含 8 个 r74 补丁跑 `replay_all.py` → 8 applied / 0 skipped，结果 sha256 与 r74 一致；`replay_all.py` 对非 pristine asar 正确拒绝；`apply_patch.py` 重跑旧补丁正确 skip/报错（不重复注入）。
- **未上传 GitCode 发行版**（待主人放行；主人 12-28 明确「先不上传 release」）。

## 3. 主人验证清单（r74）

> 隐藏 bug 居多，正常用一遍 + 下面薄点即可；有异常抓完整 hilog（不过滤 W/E）。
1. 基础回归：冷启动、登录、首页/播放、全屏/退出、小窗/PiP、返回、普通↔自由多窗、系统三键、顶部避让、触控手势、2in1 冷启动。
2. **A1**：先播视频（或让播放窗上报过状态），再用快捷栏/托盘「首页/动态/历史/稍后再看」→ 主窗应跳转（以前丢命令）。
3. **A2**：自由多窗/电脑模式/平板普通多窗口：播放窗进 PiP 再返回 → 有画面且不反暂停。
4. **A4/B6**：主窗点视频→播放窗置前；播放页点 UP 主→主窗置前；直播窗/外链窗同理；关闭再开/最小化唤起仍能置前。日志 `[raise] shift focus ok …`。
5. **B1/B2**：平板普通模式进/退视频全屏、回桌面再返回、系统三键还原后再进全屏：窗口不缩成自由窗、无 `recover failed 1300001`；自由多窗同理。
6. **A3/B3/B4**：鸿蒙设置页快速切 普通↔自由多窗、单/多/跟随、原生设置页改窗口模式；2in1 冷启动后鸿蒙设置应生效（不再依赖 `.bpc-pad-mode` 首次写入时机）。日志 `[harmony-wm]`。
7. **A11/B4/B5**：平板普通多窗口/切模式/全屏进出后顶部避让正常，无残留/空白；日志 `[fs-bridge]`、`fs-req wid=…`、`[pad-top] padNormal sync=`。
8. **A6/A7/A8/A9/B8**：精选页暂停后点小窗/双击/长按选当前视频；长按释放后立即双击不被吞；长按/单击定时器不误触发；直播 iframe 竖滑亮度音量/双击暂停；触控长按输入框能弹粘贴/光标菜单；触控后 800ms 内鼠标右键不被误吞；卡片长按菜单/稍后再看/点外收起。
9. **C3 保留**：鸿蒙设置页修改后，（主窗）原生设置页下拉与扩展页应实时同步；如不实时请记录。
10. 关注日志关键字：`[harmony-wm]`、`[fs-bridge]`、`[raise]`、`[pad-top]`、`[bpc] pip recover event -> window`、`fs-req wid=`。

## 4. 未做/保留项（已在复核报告 §4 约定）
- **D4 大重构**（preload getPort/touchGet/HUD/卡片状态机合并）：影响面大，需完整触控回归，另开轮；本轮只做其中行为修正（r68 fromTouch / moreMenu）。
- **D6** `avoidAreaChange` 监听合并：中风险/可选，暂不动（当前 isSystemModePc 设备只走其中一组）。
- **C5** 隔离世界兜底分支：保留（成本极低，防未来 contextIsolation 变化）。
- **C6** `__arkwid`/`ARK_WID`：保留为兼容占位（协议字段 `awid` 仍被 share 链路接收），未删。
- **B7** selected-pip 8s pause guard：未改，真机观察即可。
- 复核报告 §5 曾记“v5 repaintVideo 有重复 `var vd` 行”——本轮复查最终 preload 仅 1 处，**该条为误记已撤销，未做改动**（复核报告已更正）。
