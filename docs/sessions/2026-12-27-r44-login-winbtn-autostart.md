# 2026-12-27 · r44 登录窗三键 + 网页三键源头隐藏 + 设置页「开机自动启动」只读检测

> 基线：r43（commit `c5d241f`，之后 `937702e` 文档）— versionName `1.21.2.3103` / `102103103`；asar `aad30f63…` / 79,204,060 B / 31 补丁；signed HAP 310,566,772 B。
> 主人 15:1x–15:3x 三条（附登录窗截图）：
> ① 登录界面只保留系统三键的关闭键，原本 Electron（网页）自带关闭按钮隐藏/删掉；
> ② Electron 网页自绘三键偶尔还会闪一下 → 直接把原有资源隔离/删掉（**前端元素保留占位**）；
> ③ 设置里「开机自动启动」按钮置灰、只检测状态（系统开了打勾、没开不打勾）；**不要等重启才检测、也不要轮询**（详情见 MCP）。
> r44 产物：**asar md5 `f6192e9f0107db0d65a3e17559ff5990` / sha256 `eeeaf70c…` / 79,206,817 B / 37 补丁**；**signed HAP 310,569,797 B（sha256 `af11251ac871308c5a4a6319fbcdca59470592da62d9eba6aaf79f205e251863`）、unsigned HAP 308,944,148 B（sha256 `31fdc3cd1b2847ebb2d4aad96553e3201484c9905eec5750d17a51509a4a7933`）**；版本 `1.21.2.3104` / `102103104`。

## 1. 三个问题的做法

### ① 登录窗：系统三键只留关闭 + 网页自带关闭按钮隐藏

- **壳层**：`WebBaseAbility` 新增 `protected windowTitle`（`setWindowTitle(title)` 记录，Electron `AppWindowAdapter.setTitle` → `proxy.setWindowTitle` 一路进来）+ 可重写钩子 `onWindowTitleChanged(title)`；`WebAbility` 重写钩子：标题到达即 `applySystemButtons`（不等 decorTimer）；`isLoginWindow()` 精确匹配标题 **`登录-哔哩哔哩`**（`render/login.html` 的 `<title>`；旧日志 12-23 实证 `setTitle("登录-哔哩哔哩", 6)` 带有效窗口键）。
  - `applySystemButtons`：`wantMax = !mini && !loginWin`、`wantMin = !mini && !loginWin`、`wantClose` 不变 → 登录窗 `stateKey=001`；日志加 `login=` 字段。
- **网页侧**：新 asar 补丁 `patches/fixes/2026-12-27-login-close-css`（append `render/assets/login.db7a533c.css`）：`.close-button{visibility:hidden!important}`（元素保留占位；登录页 JS 仍会 `style.display="flex"`，但 `visibility` 隐藏它，`!important` 压过 inline）。
- 登录窗 decorHeight 仍按非主窗 48（右距 17），系统关闭 × 落在页面 32px 头部带内。

### ② 网页自绘三键「偶尔闪」→ 源头 CSS 隐藏（不再靠 preload 注入）

- 原 `injectWinBtnHideCss()`（preload 注入 `<style>`）在解析早期可能慢一拍 → 偶尔闪出。
- 新 asar 补丁 `patches/fixes/2026-12-27-web-winbtn-css`（append `render/assets/index.8e510a75.css`，**主窗/播放窗/universal 三页共用**，链接顺序最前、首帧即生效）：
  ```
  .app_header--right-btns,.right-window-btns,.min-window-btn,.max-window-btn,.close-window-btn{visibility:hidden!important}
  .app_video--dragbar-right .ico_close{visibility:hidden!important}
  ```
  与 preload 注入同一组选择器；元素/DOM 全保留 → 占位宽度不变；preload 注入保留作双保险。
- 未动前端 JS 元素、未删资源文件（只隐藏）。

### ③ 设置页「开机自动启动」：置灰 + 只读检测系统开关（事件驱动，不轮询）

MCP《@ohos.app.ability.autoStartupManager (开机自启管理能力)》：`import { autoStartupManager } from '@kit.AbilityKit'`；`getAutoStartupStatusForSelf(): Promise<boolean>`（API 21+，2in1 支持）；先 `isAutoStartupSupported()`（API 26+）。设备 `const.ohos.apiversion=26`（`param get`），支持。

- **壳层新文件 `web_engine/src/main/ets/utils/AutoStartFile.ets`**：`AutoStartFile.refresh(ctx)` → 查设备 API 版本（<21 跳过；>=26 先 `isAutoStartupSupported()`）→ `getAutoStartupStatusForSelf()` → 把 `{"autoStartup":true|false}` 写 `<cacheDir|filesDir>/…` 与 app 级 cache/files（同 SystemThemeFile 多处写，内容未变不重写；失败不覆盖）。
- **触发（事件驱动、无轮询）**：`WebAbilityStage.onCreate`（进程启动）一次；`WebAbility.onForeground()`（回前台——去系统设置改完开关切回应用就会触发）。
- **preload 拦截**（2 个新补丁 replace `main/assets/bili-preload.js`，锚在 theme snippet 的 callNativeSync/callNative 包装内）：
  - `config/getIsAppOpenAtLogin` → 读 `.bpc-autostart.json`（候选路径同系统主题文件：homedir/tmpdir/HOME + `/data/storage/el2/base/{cache,files}`），返回布尔；读不到回退原 IPC（app.js `getLoginItemSettings`）。
  - `config/setIsAppOpenAtLogin` → 直接 `Promise.resolve()` 吞掉（只读；开关只能在系统设置改）。
- **设置页**（2 个新补丁 replace `render/assets/Settings.b61bdda0.js`）：
  - 「开机自动启动」`v-checkbox` 加 `disabled:!0` → 置灰不可点（`vui_checkbox--disabled` 有现成灰样式；checked 状态仍按 `modelValue` 显示勾）。
  - `B=ref(getIsAppOpenAtLogin())` 改为 IIFE：注册 `useIpcListener("window/focusChange", …)`（获焦后延迟 400ms 重读，覆盖「切回应用」）+ `onActivated` 重读（每次进入设置页）。
- 为什么不是「重启后才对」：文件在 Stage 启动/回前台时刷新，页面在获焦/激活时重读 → 不重启也能更新；无定时器轮询。

## 2. asar 补丁（31 → 37，`replay_order` 末尾 6 个）

| # | 补丁目录 | 文件 | 模式 | 作用 |
|---|---|---|---|---|
| 32 | `fixes/2026-12-27-web-winbtn-css` | `render/assets/index.8e510a75.css` | append | 源头隐藏网页三键（三页共用 CSS） |
| 33 | `fixes/2026-12-27-login-close-css` | `render/assets/login.db7a533c.css` | append | 隐藏登录页 `.close-button` |
| 34 | `fixes/2026-12-27-settings-autostart-disabled` | `render/assets/Settings.b61bdda0.js` | replace | `v-checkbox` 加 `disabled:!0` |
| 35 | `fixes/2026-12-27-settings-autostart-refresh` | 同上 | replace | `B` 改 IIFE（focusChange+onActivated 重读） |
| 36 | `fixes/2026-12-27-autostart-preload-get` | `main/assets/bili-preload.js` | replace | 拦截 `config/getIsAppOpenAtLogin` 读文件 |
| 37 | `fixes/2026-12-27-autostart-preload-set` | 同上 | replace | 吞掉 `config/setIsAppOpenAtLogin` |

manifest（`vendor/asar/v1.21.2-1/manifest.json`）：replay_order/patches 37/37；result size/sha256/md5 更新；`files_changed_vs_upstream` 更新 bili-preload.js、新增 Settings.js / index.8e510a75.css / login.db7a533c.css；note 追加 r44。`python3 scripts/verify_asar.py` **PASS**（7842 文件、7 个 .node、companion OK）。

## 3. ArkTS 改动清单

- 新增 `web_engine/src/main/ets/utils/AutoStartFile.ets`（查询 + 落盘）。
- `ability/WebBaseAbility.ets`：`windowTitle` 字段 + `setWindowTitle` 记录 + `onWindowTitleChanged` 钩子。
- `ability/WebAbility.ets`：`onForeground()` 刷新开机自启状态；`isLoginWindow()` / `onWindowTitleChanged()`；`applySystemButtons` 登录窗只留 close（日志加 `login=`）。
- `application/WebAbilityStage.ets`：`onCreate` 调 `AutoStartFile.refresh(this.context)`。
- `AppScope/app.json5`：`versionName 1.21.2.3104` / `versionCode 102103104`（注释同步）。

## 4. 构建与验证

- `python3 scripts/build-signed.py`：BUILD SUCCESSFUL in 25 s 962 ms；模板已恢复。
- 版本（HAP module.json 核对）：`1.21.2.3104` / `102103104`；asar md5 `f6192e9f…` 一致；`ets/modules.abc` 含 `isLoginWindow` / `AutoStartFile` / `getAutoStartupStatusForSelf` / `bpc-autostart`。
- 发布：复制到 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3104-{signed,unsigned}.hap`，`构建说明.md` 追加 r44 段。GitCode 发行版/标签未在本轮推（主人未要求；如需按之前流程补 v1.21.2.3104）。
- 真机验收关键字：
  - 登录窗日志：`winbtn: max/min/close=001 (win=browserN, mini=false, ctrl=true, login=true, sysId=…)`；登录页无网页 ×。
  - 网页三键：主窗/播放窗/universal 加载即不可见（不再闪），占位不变。
  - 设置页：开机自动启动灰、勾=系统开启；`AutoStartFile --> auto startup state written: true/false (N paths)`；切到系统设置改开关→切回应用→（聚焦 400ms 内）勾选态更新；无轮询（无周期日志）。
