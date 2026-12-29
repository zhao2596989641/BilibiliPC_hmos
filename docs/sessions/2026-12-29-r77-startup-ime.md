# r77 · 冷启动隐藏 input 抓焦点唤醒输入法修正

- 时间：2026-12-29 23:1x
- 基线：r76 `1.21.2.3135`（主人 2026-12-29 22:5x 反馈「可以了」核验通过；r75 触控小把手随 r76 一起通过）
- 版本：**r77 = `1.21.2.3136` / versionCode `102103136`**（release，待主人平板验证）
- 触发：主人反馈「平板端（应该不只是平板端，只是平板有虚拟键盘能体现出来）冷启动软件的时候，在启动过程中会唤醒输入法一次，然后紧接着过了半秒输入法消失」，并导出 hilog（`/tmp/pad-hilog.txt`，2.1 MB）。

## 1. 日志核实（主人导出 `/tmp/pad-hilog.txt`）

- 时间线（冷启动这一次）：
  - `22:53:41.167` 旧实例（pid 39108）`WINDOW_DESTROYED` / `ability stage on destroy`；
  - `22:53:41.394` 新进程 pid 42953 / uid 20020449 起来；`22:53:49.912` 窗口 `bilibiliPC0`（id 472）获焦；`22:53:50.108` 页面 `view: page/23 show`；
  - `22:53:50.109` `AceKeyboard: PageChangeCloseKB`；`22:53:50.113` `WinFocusMove end, root/secure_field onBlur, Stack/secure_field onFocus` → `window switch needKB=0` → `WMSKeyboard: id: 472, isNeedKeyboard: 0` → `RequestInputMethodCloseKeyboard ... hostWindowId: 472`；
  - `22:53:50.114` `inputmethod_service/ImsaKit`: `OnRemoteRequest code = 8, callingPid 42953` → `RequestHideInput,isFocusTriggered/windowId/displayId/userId:0/472/0/-1`（应用主动请求关闭输入法）；
  - 日志在 `22:53:50.608` 结束（此时 Electron 主进程刚跑 `检查更新已接管`，render 主包 JS 尚未执行），因此输入法「弹出」的那半秒没落在这次 dump 区间内；但 `22:53:50.114` 的 `RequestHideInput` 与「约半秒后输入法消失」的收尾一致。
- 另：`inputmethod_service` 全日志只有 `22:53:49`/`22:53:50` 的两次 `RequestHideInput`（sceneboard 与 app），无 `RequestShowInput` 记录；`libadapter.so` 的 `InputMethodOHOSAdapter::AttachTextInput/ShowTextInput` 由 web 引擎在可编辑节点获焦时经 `IMFAdapter.ets`（`attach(true, textConfig)` + `showTextInput`）调用，不额外打 `ImsaKit` 日志。故定位主要靠启动期唯一会主动 focus 的代码。

## 2. 根因

- `render/assets/index.458ec876.js` 主界面入口 `mc()`（`window.biliBridgePc.callNativeSync("app/mainProcessReady")` 后执行，冷启动只跑一次）里有一段上游启动代码：

  ```js
  const o = document.createElement("input");
  o.style.position = "fixed";
  o.style.left = "-1000px";
  document.body.append(o);
  o.focus();
  setTimeout(() => o.blur(), 200);
  ```

  即「创建离屏隐藏 input → 启动时 `focus()` → 200ms 后 `blur()`」。桌面端（键鼠）聚焦文本输入框不会弹任何东西；在平板等带虚拟键盘设备上，`focus()` 文本 input 会触发 Web 引擎的输入法挂载/弹出，`blur()` 后输入法消失 → 与主人描述「启动过程中唤醒输入法一次、约半秒后消失」完全吻合（`mc()` 只在主窗冷启动跑，所以只在冷启动出现）。
- 该隐藏 input 变量 `o` 在包内无任何后续引用（仅此处 `append/focus/blur`），聚焦仅持续 200ms；上游意图是启动时抓一下焦点（保留该行为以免影响键盘焦点语义）。

## 3. 修法

- 新增 asar 补丁 `patches/fixes/2026-12-29-r77-startup-ime`（`inner: render/assets/index.458ec876.js`）：
  - 保留原 `append → focus() → setTimeout(blur, 200)` 时序不动；
  - 在 `focus()` 之前给隐藏 input 加 `readOnly=!0` + `o.setAttribute("inputmode","none")`，并加一行 `/*bpc(r77): ...*/` 说明。
- 依据：`inputmode="none"` 是 W3C 标准（ArkWeb 文档：`none` 不应出现键盘），Chromium/OHOS web 引擎据此把 TextInputMode 置 NONE、不向输入法请求弹键盘；`readonly` 让 Blink 侧文本输入状态非可编辑，双重保险；保留 `focus()` 以不改变上游启动抓焦点行为与 `blur` 时机。
- 未改：`extensions/bilibili/page.js`、`bilibili.css`（扩展补丁 2 条不变）、其它 82 个 asar 补丁、ArkTS 壳层。
- 备选（若真机仍弹）：直接删掉 `o.focus(),setTimeout(()=>o.blur(),200)` 或把该隐藏 input 换成非文本元素（如 button），本鲸鱼娘先按最小改动验证。

## 4. 产物 / 验证

- asar：**83 补丁** md5 `5c7be749988245844d09e87c5f5f7047` / sha256 `dba5f7856d2c058d15763b2a43eeeb5e09bb79978f1b773643fe2743b5c55827` / 79,348,735 B；`verify_asar.py` PASS；`index.458ec876.js` 534,114 B（upstream 533,706，delta +408）；`node --check`（导出为 .mjs）语法通过。
- 版本 `1.21.2.3136` / `102103136`；构建 `python3 scripts/build-signed.py --product default --build-mode release`，BUILD SUCCESSFUL in 1 min 12 s 288 ms。
- signed HAP 309,210,004 B，sha256 `c38d962a06ca0305564d39be53a971b4ef4f9d31b730726aba7d17dd8b064f3b`；unsigned HAP 307,587,536 B，sha256 `3c71000de1d2d92af6d0307f39f4b0d8b4da9d8a9084893dae7982ea52bdcb35`；已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3136-{signed,unsigned}.hap`。
- HAP 内 `module.json` 版本 102103136/1.21.2.3136；HAP 内 asar md5 一致；HAP 内 asar 的 `index.458ec876.js` 含 `bpc(r77)` 标记与 `o.setAttribute("inputmode","none")`。
- 未上传发行版（最新仍是 v1.21.2.3121）。
- 待主人验证：
  - 冷启动（彻底结束后台重开）不再唤醒/闪现输入法；
  - 进入主页后点搜索框、登录框等输入法仍正常弹出与输入；
  - 键盘快捷键（B/G 切窗等）、鼠标/触控正常。
- 备注：本次日志在 render 主包执行前就结束了，若真机仍能复现，请再抓一次覆盖完整启动过程的 hilog（从点图标前开始到进入主页后 3s），关键词：`inputmethod_service`、`ImsaKit`、`RequestHideInput`、`WMSKeyboard`、`AceKeyboard`。

## 5. 主人验证

- 2026-12-29 23:2x 主人反馈「OK，没啥问题了，平板端算是基本适配完毕了，可以上传发行版了」→ r77（含 r76/r75）核验通过；放行上传 GitCode 发行版。

## 6. 发行版上传（2026-12-29 23:2x–23:39）

- 主人 23:2x 放行「可以上传发行版了」并询问之前是否给过上传 key：确认 2026-12-27 旧会话（seq 27378）主人发过 GitCode PAT（「哦sorry，我忘了给你token了，稍等」之后），本次从旧会话记录中取回使用，**未写入仓库/文档/日志**（临时文件已清理）。
- tag `v1.21.2.3136` → `0ae8cd3`（已 push gitcode）；release `1.21.2.3136（r77）`（`release_status: latest`，`prerelease: false`，body 为 r62–r77 平板适配合集说明）；API `GET /releases/latest?type=latest` 复核 = `v1.21.2.3136`。
- 上传：GET `upload_url`（access_token）→ OBS 预签名 PUT（带返回 headers，curl `-T`）：signed 309,210,004 B 275s 一次成功（HTTP 200）；unsigned 307,587,536 B 252s 一次成功（HTTP 200）；asset id 分别 `510462` / `510474`。
- 匿名 Range 校验：`releases/download/v1.21.2.3136/<name>` → 302 → 206，`Content-Range: bytes 0-0/309210004` / `bytes 0-0/307587536`，与本地大小一致。

## 7. 发行版撤回（2026-12-29 23:4x）

- 主人 23:4x 发现热门/动态/收藏卡片长按稍后再看未适配（→ r78），指示「发行版先撤掉吧」。
- 操作：DELETE 附件 `510462`(signed)/`510474`(unsigned)（均 HTTP 204）→ DELETE tag `v1.21.2.3136`（HTTP 200；GitCode 无 release-only DELETE，405）→ `GET /releases/v1.21.2.3136` 404；`/releases/latest` 回退 `v1.21.2.3121`（PATCH 补回 `release_status: latest`）；本地 tag 已删、远端 tag 已无。当前 latest 仍为 `v1.21.2.3121`。
