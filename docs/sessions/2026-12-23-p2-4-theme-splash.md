# 2026-12-23 · P2-4 主题跟随系统 + 深色开屏（第一轮）

> 状态：**已构建，待主人真机验收**（2026-12-23 18:1x）。P2-1 已于同日第四轮验收通过并完结。
> 本文件记录「跟随系统主题」和「开屏白闪」的根因、改动、验收判据与日志关键字。

## 1. 现象与根因（三层白）

主人要求：**先把主题跟随系统、开屏白色晃眼解决**（P2-4 优先项，晚上长时间看视频时验证）。

| 层 | 现状（上游 v1.21.2-1 + 官方 v40 壳基线） | 结果 |
|---|---|---|
| OS startWindow | `color.json` 仅 base `#FFFFFF`，无 `dark/` 资源；EntryAbility 只有 `startWindowIcon/Background`，无 `start_window` profile | 系统深色时启动窗白底 |
| ArkUI 首帧 | `WebAbility` 未把系统 colorMode 同步给 nativeTheme；未给页面传初始底色；`NodeHandleWindow.initStyle.backgroundColor='ffffffff'` | 深色系统下页面默认白，`setBackgroundColor(1,0xFFFFFFFF)` 白色 |
| 网页首帧 | `index.js` 的 `app/getTheme` **硬编码 `"bili_light"`**（无参数）；`index.html` 用 `"dark"===callNativeSync("app/getTheme")` 决定加 `bili_dark` → 永远假；`player.html` 同理被带偏 | 主窗 HTML 首帧浅色，splash 白 |
| 「跟随系统」 | 上游 `appInfoStore.systemTheme` 来自主进程 `configService.isSystemDarkTheme`（`nativeTheme.shouldUseDarkColors`）。壳层原先只在 `onConfigurationUpdate` 调 `NativeThemeAdapter.setSystemNativeTheme(config.colorMode)`，冷启动未同步 → 首帧/启动期 `shouldUseDarkColors` 可能不对 | `MainWindowTheme=system` 时可能算成 light |
| 持久化 | 上游 `MainWindowTheme/PlayerWindowTheme` 存 electron-store（加密）；旧壳在 OHOS 上实测不落盘 | 重启后可能回默认 light/dark |

另外确认：上游 v1.21.2-1 的 Vue `App` 自己 `watch(appTheme)` 并调用 `OT()` 切换 `html.bili_dark/bili_light`（不是没有运行时切换），所以主窗在 Vue 挂载后能变；但**首帧/启动窗/网页 splash 首帧**仍白。旧壳「preload 主题补丁」仍然需要，因为要抢在首帧前解析出正确主题 + 持久化 + SystemTheme 用 `matchMedia`。

## 2. 方案

### 2.1 壳层（ArkTS / 资源）

- **深色 startWindow 资源**：新增 `electron/src/main/resources/dark/element/color.json`：
  `start_window_background = #17181A`（B 站深色）。
- **startWindow profile**：新增 `electron/src/main/resources/base/profile/start_window.json`：
  ```json
  {
    "startWindowType": "REQUIRED_SHOW",
    "startWindowColorModeType": "FOLLOW_SYSTEM",
    "startWindowBackgroundImage": "$media:bilibili",
    "startWindowBackgroundColor": "$color:start_window_background",
    "startWindowBackgroundImageFit": "ScaleDown"
  }
  ```
  `electron/src/main/module.json5` 的 `EntryAbility` / `BrowserAbility` / `StatelessAbility` 加
  `"startWindow": "$profile:start_window"`。深色下显示「深底 + 粉色 B 站 wordmark」（与旧壳开屏一致），浅色下白底 + logo。
- **`web_engine/src/main/ets/ability/WebAbility.ets`**
  - 新增 `syncStartupSystemTheme(phase)`：读 `this.context.config?.colorMode`，有效（非 NOT_SET）时
    `AppStorage.setOrCreate('systemColorMode', mode)` + `this.nativeThemeAdapter?.setSystemNativeTheme(mode)`。
    在 `onCreate` 和 `onWindowStageCreate`（`loadContent` 前）各调用一次（双保险，幂等）；`onConfigurationUpdate`
    也加入 `AppStorage` 同步（`setSystemNativeTheme` 原有）。
  - 新增 `startupBackgroundColor()`：`useDarkMode` 优先，否则看系统 `colorMode`/`nativeThemeAdapter.isDarkMode()`；
    返回 `#17181A`（深）或 `#FFFFFF`（浅）。
  - `para` 新增 `initialBackgroundColor`；`getMainWindow` 回调拿到主窗后立即 `setWindowBackgroundColor(bootBg)`
    （旧壳经验：`onWindowStageCreate` 同步 set 会报 1300002，这里放到拿到 `window` 后）。
- **`web_engine/src/main/ets/application/WebAbilityStage.ets`**：`onConfigurationUpdate` 同步
  `AppStorage['systemColorMode']`。
- **`electron/src/main/ets/pages/NodeHandleWindow.ets`**：新增
  `@LocalStorageProp('initialBackgroundColor')`，`aboutToAppear` 在注册 `updateStyle` 前用启动底色铺
  `initStyle` / `backgroundColor_`（Electron 之后推来的 `setBackgroundColor` 仍会覆盖，最终以应用主题为准）。

### 2.2 渲染层/主进程（asar 新补丁 `patches/features/2026-12-23-theme`）

- `patches/apply_patch.py` 新增 **`"mode": "prepend"`**（把 `new` 文本前置到 inner 文件开头；用于抢在 upstream 的
  `contextBridge.exposeInMainWorld` hook 之前包装）。
- `theme-snippet.js`（11,356 B）前置到 `main/assets/bili-preload.js` 最前，IIFE 内包装
  `contextBridge.exposeInMainWorld`；最终调用链：**本片段 → upstream isWin hook → 原生 `sendSync`**。
  - `app/getTheme`（`index.html` / `player.html` 首帧内联脚本调用）：
    - 无 key / `MainWindowTheme` → 解析主窗实际主题（dark/light）；
    - `PlayerWindowTheme` → 解析播放窗实际主题（`followMain` → 主窗实际主题）；
    - 优先级：`localStorage['bili.theme.*']` > 明文文件 `.bilibili-electron-theme.json`（`os.homedir()` / `os.tmpdir()`）>
      主进程 `config/getTheme`；`system` 用 `matchMedia('(prefers-color-scheme: dark)')`。
  - `config/getTheme`：`SystemTheme` → `matchMedia`（绕开可能未同步的 nativeTheme）；`MainWindowTheme` /
    `PlayerWindowTheme` → localStorage/文件优先，否则透传主进程 store。
  - `config/setTheme`（invoke）：先写 localStorage + 明文 JSON 文件（写盘前重读，避免预热播放窗旧快照覆盖），
    主进程完成/失败都在本窗重新上色（主窗改主窗、播放窗改播放窗）。
  - `ipcRenderer.on('config/themeChange')`：其它窗口改主题或系统主题变化时重新解析并切换 `html.bili_dark/bili_light`。
- `patches/features/2026-12-23-sendkey/new.txt` 末尾加 `bpc/log` IPC（`ipcMain.on('bpc/log')` →
  `console.log('[bpc-renderer] ' + msg)`），供主题桥输出诊断到 hilog。
- 说明：上游 `index.js` 的 `app/getTheme` 硬编码仍保留（不改它，避免依赖主进程 store 的读取），由 preload 前置拦截。

## 3. 构建产物（2026-12-23 18:1x）

- asar：`web_engine/src/main/resources/resfile/resources/app.asar`
  - 大小 **79,115,981 B**；md5 **6655d44a2ded302f39881a02d79c1ab0**；
    sha256 **99f4a21dc78bf0ed9a5720ef987e4f559acdad208d12fa3ad84b51d529ceb937**。
  - 相对上游仍仅 3 个文件变化：
    - `index.js` 3,136,283 B（+1,899：is-ohos + sendkey + bpc/windowId + bpc/log）
    - `main/app.js` 959,808 B（+461：window-replace）
    - `main/assets/bili-preload.js` 79,417 B（+44,063：theme 前置 11,356 B + media-bridge v4 追加 32,707 B）
  - 重放顺序：从基线 `app.asar.bak-ebedae32` 依次 `2026-12-23-media-bridge` → `2026-12-23-sendkey` → `2026-12-23-theme`。
- HAP：`electron/build/default/outputs/default/electron-default-signed.hap`
  - 大小 **310,177,596 B**；sha256 **ad3b729e4448959ccc213ff2345ac2175cccbb8d02ac233c79ee323ece25660f**；
    HAP 内 asar md5 已核对一致、无 `.bak`。
- 构建：`devecocli build --product default --build-mode debug` → BUILD SUCCESSFUL（23.3s），仅既有的 deprecated/异常处理
  warning，无新增 error。
- 备份：`/tmp/bpc-backups/` 中基础基线 `app.asar.bak-ebedae32` 仍保留；新增暂态备份
  `bak-5a521508.theme2`（media-bridge 后）、`bak-f512561f.theme`（sendkey 后）。resfile 无 `.bak`。

## 4. 未做 / 已知限制

- startWindow 的深色仅跟随**系统**（`FOLLOW_SYSTEM`）：系统浅色 + B 站手动选「深色」时，启动窗仍是白底
  （网页首帧会由 preload 解析为深色；如后续要连启动窗也跟随应用内主题，需要把 preload 写入的主题文件同步到
  `WebAbilityStage` 的 `ApplicationContext.setColorMode` + `FOLLOW_APPLICATION`，旧壳曾尝试但只靠它未完全解决）。
- 「三键配色 / 托盘菜单 / 关窗行为 / 其它 preload 注入」尚未开始（P2-4 后续）。
- 旧壳 `feat(decor-theme)` 的 `probe?event=theme-decor` 三键上报本次未搬（本片段没有 `biliDecorNotify`）。
- 不照搬旧壳 `win-show-early` / `warmshow` / `guard reload` 等绕过。

## 5. 真机验收清单（主人）

安装：
```bash
hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
```

1. **系统深色 + 主窗主题「跟随系统」冷启动**：开屏应为深底 + B 站 logo，不再白屏晃眼；进入首页应直接是深色
   （不先闪一下浅色）。若之前主窗主题不是「跟随系统」，先在设置里选一次「跟随系统」再杀掉重开。
2. **系统浅色**：开屏/首页应为浅色，不出现深底残留。
3. **运行时切换系统深浅色**（可选）：保持主窗在前台，在系统设置里切换深浅色，B 站主窗应跟随（可能需要一两秒）。
4. **应用内切换**：设置 → 窗口 → 主窗主题：`浅色` / `深色` / `跟随系统` 立即生效；**重启后保持**（本次新增
   localStorage + 明文文件持久化；若之前设置未持久化，需重新选一次）。
5. **播放窗**：打开视频，播放窗首帧按 `PlayerWindowTheme`（深色/跟随主窗/浅色）显示，不应白闪；播放/播控无回归。
6. **稳定性**：冷启动、登录、首页、点视频、全屏/小窗、关闭播放窗均无闪退/卡顿回归。
7. 验收通过请在 `docs/STATUS.md` 勾选，并把结论告知本鲸鱼娘。

## 6. 日志关键字（hilog）

- 主题桥（渲染层 → 主进程）：
  - `[bpc-renderer] [theme] startup window=main sys=dark ... appGetTheme=MainWindowTheme:dark`
  - `[bpc-renderer] [theme] setTheme MainWindowTheme=... window=main sys=... resolved=...`
  - `[bpc-renderer] [theme] applied dark window=main`
  - `[bpc-renderer] [theme] persisted MainWindowTheme=... -> /data/storage/.../.bilibili-electron-theme.json`
- 壳层：
  - `startup system colorMode synced (onCreate): 0`（0=dark，1=light）
  - `startup system colorMode synced (onWindowStageCreate): 0`
  - `startup window background: #17181A`（或 `#FFFFFF`）
  - `startup system colorMode unavailable ...`（若出现说明启动物理时序上还没拿到系统色，但 preload 的 matchMedia + 窗口底色仍应兜住；把日志给本鲸鱼娘）
- 主进程（上游）：若同步生效，可能看到 `NativeTheme updated, shouldUseDarkColors:true`；未出现不代表失败（由 preload 兜底）。

## 7. 待办

- 等主人第 1 轮真机验收。
- 之后继续 P2-4：三键配色、托盘菜单、关窗行为、其它 preload 注入；P2-4 完成后进入 P2-2/P2-3/P2-5。

---

## 8. 第二轮（2026-12-23 20:4x–21:0x）：主人第一轮反馈修复

主人第一轮实测（20:36，日志 `logs/This PC-1798029353-hilog.txt`，19:11–20:35，pid 47852）：
1. **启动页确实是深色了**（startWindow 深色资源 OK）；
2. **软件内「跟随系统」的颜色模式不生效**；
3. **视频页刚启动时有个「鸿蒙默认的开屏 logo」**（要求去掉）。

### 8.1 根因（日志实证）

- 日志无 `[bpc-renderer]`（当时主进程 `console.log` 在 hilog 不可见，不能据此判断 preload 没跑）；
  `bpc/log` 改走 `electron-log` 后可见。
- 日志里 `startup system colorMode synced (onCreate): 0`（=DARK，壳层知道系统是深色）、
  `NativeThemeAdapter#getSystemNativeTheme() out => 0` 正常；但**所有历史 hilog 里都没有
  `NativeTheme updated, shouldUseDarkColors:` 行**（electron-log 的 `(ConfigController) › Set theme: …`
  能进 hilog，说明该通道没问题）→ Electron `nativeTheme.shouldUseDarkColors` 在 OHOS 上没跟着系统变。
- 旧壳经验明确写过「matchMedia（鸿蒙链路不可靠）」；上游 `appInfoStore` 的 `SystemTheme` 依赖
  `configService.isSystemDarkTheme`（来自 `nativeTheme.shouldUseDarkColors`）。两处都不可靠 →
  `MainWindowTheme=system` 时 `appTheme=light` → 软件内不跟随。
- 视频页走 `EntryAbility` + `StartOptions.startWindowBackgroundColor`（`AppWindowAdapter.createWindow`）；
  `StartOptions` 未传 `startWindowIcon` → 系统按 `module.json5` 的 `startWindowIcon: $media:app_icon`
  显示**系统启动页图标**（即主人看到的「鸿蒙默认开屏 logo」）。`StartOptions.hideStartWindow`（API 20+，
  仅 2in1/自由多窗）可以隐藏它。
- 另：`setWindowBackgroundColor` 在 `getMainWindow` 回调里仍报 `1300002`（uiContent 未就绪），当前由
  startWindow + NodeHandleWindow 首帧底色兜底（本轮未再动）。

### 8.2 改动

1. **壳层系统色落盘（权威源）**：新增 `web_engine/src/main/ets/utils/SystemThemeFile.ets`，把
   `ConfigurationConstant.ColorMode`（0=dark / 1=light，NOT_SET 不覆盖）写到
   `cacheDir` / `filesDir` / app 级 cacheDir / filesDir 下的 `.bpc-system-theme.json`（`{system, colorMode}`）。
   `WebAbilityStage.onCreate`（`runTaskAsync` 前）、`WebAbility.syncStartupSystemTheme`、两处
   `onConfigurationUpdate` 都调用；日志 `startup system colorMode (stage): n` / `system theme written: dark (N paths)`。
2. **preload 主题桥 v3（`theme-snippet.js` 11,356 → 17,511 B）**：
   - 系统深浅色改读壳层文件（homedir/tmpdir/$HOME + 硬编码 `/data/storage/el2/base/{cache,files}`），
     400ms 节流；缺失时回退 `bpc/systemTheme`（nativeTheme）→ `matchMedia` → light。
   - 每秒轮询壳层文件；系统色变化 → 重新上色 + `ipc.send('bpc/systemThemeChanged', {system})`。
   - `matchMedia` change 事件兜底重上色。
   - 诊断：`bpc/log`（electron-log）+ `GET http://127.0.0.1:23333/probe?theme=…`（ArkTS `MediaSession --> probe: theme=…`）；
     startup 诊断含 `win/appGet/shell/file/mq/rawSys/lsMain/fileMain/lsPlayer/filePlayer`。
3. **主进程 IPC（sendkey `new.txt` 1,889 → 2,995 B）**：
   - `bpc/log` 改用 `electron-log`（hilog 可见，`[bpc-renderer] [theme] …`）。
   - `bpc/systemTheme`（sendSync）→ `nativeTheme.shouldUseDarkColors ? 'dark' : 'light'`。
   - `bpc/systemThemeChanged`（send）→ 更新 `global.biliApp.configService.isSystemDarkTheme` +
     `global.biliApp.eventsService.emitAppThemeChange('SystemTheme')` → 广播 `config/themeChange`，
     Vue `appInfoStore` 清缓存重读 `SystemTheme`，整页重上色。
4. **视频页启动页 logo**：`AppWindowAdapter.createWindow` 的 `StartOptions` 加 `hideStartWindow: true`
   （仅影响 Electron 通过 `startAbility` 新建的窗口；主窗冷启动的启动器 startWindow 不受影响）。
5. **深色底统一**：`NativeThemeAdapter.DARK_BACKGROUND_COLOR` `#FF3D3D3D` → `#FF17181A`（动态窗口底色）。

### 8.3 构建产物（2026-12-23 20:57）

- asar：**79,123,802 B**；md5 **d6c80fe0d7c2f44738bed54d51c6a4e0**；
  sha256 **6cb7e8720179c440c4459cb5a10513231b84e4f526eb2664c9e0862979e2854d**。
  - `index.js` 3,137,949 B（+3,565 vs 上游：is-ohos + sendkey + windowId + bpc/log + systemTheme×2）
  - `main/app.js` 959,808 B（+461）
  - `main/assets/bili-preload.js` 85,572 B（+50,218：theme v3 17,511 + media-bridge v4 32,707）
- HAP：`electron-default-signed.hap` **310,193,541 B**；
  sha256 **05d977abacdc2ec57ba71ad5b3435dfc3433a3f22a4c38acd17e2174c25d3208**；
  HAP 内 asar md5 一致、无 `.bak`。
- 重放：从 `app.asar.bak-ebedae32` 基线依次 media-bridge → sendkey → theme；`devecocli build` 1m33s 成功
  （首轮因 `fs.openSync` 返回 `File` 而非 fd 编译失败，改 `file.fd` 后通过）。
- Node 冒烟：`test-theme.js`、`test-theme-shell.js` 全 PASS（壳层 dark 文件覆盖 matchMedia=light；
  文件切 light 后 `bpc/systemThemeChanged` 发出、class 切 `bili_light`）。
- 备份：`/tmp/bpc-backups/app.asar.bak-6655d44a`（第一轮包）、`bak-ebedae32`（基线）。

### 8.4 第二轮验收判据（主人）

1. **软件内跟随系统**：系统深色 + 设置里主窗主题选「跟随系统」（若之前已选则不用动）→ 主窗/设置页应立即为深色；
   播放窗 `followMain` 跟随。也可在应用运行时切一次系统深浅色 → 1–2 秒内应用跟随（应看到 hilog
   `MediaSession --> probe: theme=syschange=…`、`[bpc-renderer] [theme] applied …`）。
2. **视频页启动**：点视频打开播放窗，**不应再出现系统启动页 logo**（直接出现深色/对应主题背景的窗口）。
   冷启动主程序的深色启动页（带 B 站 logo）保留。
3. 回归：主窗浅色/深色/跟随系统切换即时生效、重启保持；播放窗 `跟随主窗/深色/浅色` 正常；无闪退/白闪。

日志关键字（hilog）：
- `MediaSession --> probe: theme=startup win=main appGet=MainWindowTheme:dark shell=dark file=/data/storage/…/.bpc-system-theme.json mq=0 rawSys=…`
- `MediaSession --> probe: theme=syschange=light mq=0`
- `[bpc-renderer] [theme] setTheme …` / `applied …`（electron-log，tag Electron）
- `[bpc-main] systemThemeChanged -> dark`
- `WebAbilityStage --> startup system colorMode (stage): 0`（0=dark）
- `SystemThemeFile --> system theme written: dark (N paths)`

---

## 9. 第三轮（2026-12-23 21:3x）：视频页启动 logo 仍在 —— `startWindowType` 强制的根因

主人第二轮验收（21:33，日志 `logs/This PC-1798032718-hilog.txt`）：
- **系统深浅色跟随已经好了** ✅（probe：`theme=startup win=player appGet=PlayerWindowTheme:dark shell=dark file=/data/storage/el2/base/cache/.bpc-system-theme.json mq=0 rawSys=dark`；
  hilog 有 `[bpc-renderer] [theme] applied dark window=main`、`persisted MainWindowTheme=system`、`setTheme … resolved=dark`）；
- **播放页还是有开屏 logo** ❌（已导出日志）。

### 9.1 根因（MCP 文档）

MCP `launch-page-config`（StartWindow 标签）：
> `startWindowType`：标识当前 UIAbility 组件启动页的显示方式。当前仅支持在 PC/2in1 设备或平板设备的自由多窗模式下使用。
> - `REQUIRED_SHOW`：强制显示启动页。**不受 Ability 管理服务（即 StartOptions 中 hideStartWindow 字段）的影响**。
> - `REQUIRED_HIDE`：强制隐藏启动页。不受 hideStartWindow 影响。
> - `OPTIONAL_SHOW`：可选显示，默认行为为显示启动页，如果 StartOptions 中 `hideStartWindow` 设置隐藏启动页，则隐藏启动页。
> - 未配置默认 `REQUIRED_SHOW`（从 API 20 开始支持该字段）。

我们第一轮从旧壳抄来的 `electron/src/main/resources/base/profile/start_window.json` 写的是
`"startWindowType": "REQUIRED_SHOW"` → 所以第二轮的 `StartOptions.hideStartWindow: true` 被系统无视，
视频窗（EntryAbility + startAbility）仍然显示启动页 logo。日志也吻合：21:31:22.697 `onAcceptWant` →
22.741 `WebAbility onCreate` → 22.768 `onWindowStageCreate` → 22.793 stage ACTIVE → 22.859 WINDOW_VISIBLE
→ 22.867 `OhosWindow Show`，中间没有 splash 隐藏记录（系统按强制显示处理）。

### 9.2 修复（本轮仅资源 + 一处兜底，无 asar 改动）

- `electron/src/main/resources/base/profile/start_window.json`：`startWindowType`
  `REQUIRED_SHOW` → **`OPTIONAL_SHOW`**。语义：
  - 冷启动主程序（启动器拉起 EntryAbility，无 hideStartWindow）→ 默认显示启动页（深色底 + B 站 logo，保留）；
  - 视频窗等动态窗口（`AppWindowAdapter.createWindow` 传 `hideStartWindow: true`）→ 隐藏启动页；
  - `hideStartWindow` 在 2in1 / 自由多窗 Tablet 生效（StartOptions 文档约束），与 `startWindowType` 支持范围一致。
- `web_engine/src/main/ets/utils/LaunchHelper.ets`：`16000067` 回退分支（无状态栏项时重建 `fallbackOptions`）
  补上 `hideStartWindow: options.hideStartWindow`，避免回退后丢字段。

### 9.3 构建产物（2026-12-23 21:38）

- HAP：`electron-default-signed.hap` **310,193,468 B**；
  sha256 **29d7334c973bbd0708947e15052b45490dfd9c372384dde760d16c4490a1ef04**；
  HAP 内 asar 仍 `d6c80fe0d7c2f44738bed54d51c6a4e0`（79,123,802 B）、`start_window.json` 已是 `OPTIONAL_SHOW`、无 `.bak`。
- `devecocli build` 2m41s 成功（ArkTS 重编译 + 资源打包）。
- 备份/工作树：仅 `start_window.json`、`LaunchHelper.ets` 与文档改动。

### 9.4 验收判据（第三轮）

1. 冷启动主程序：启动页仍为深色底 + B 站 logo（`OPTIONAL_SHOW` 默认显示，与之前一致）。
2. 点视频打开播放窗：**不再出现启动页 logo**（窗口直接出现，内容加载中显示窗口底色 `#17181A`）。
3. 若仍出现：请告知是哪种 logo（B 站 wordmark 还是粉色应用图标）并导日志；必要时改用
   `StartOptions.startWindowIcon` 传透明 PixelMap 的双保险方案。

---

## 10. 第四轮（2026-12-23 22:4x）：播放页 logo / 开屏序列 / 30s 冷启动

主人第三轮验收（22:17，截图 + 日志 `logs/This PC-1798035267-hilog.txt`、`This PC-1798035083-hilog.txt`）：
1. **系统深浅色跟随已通过**（上一轮）；播放页仍有开屏 logo——**粉色圆角矩形应用图标**（`app_icon` / `startIcon`），
   不是 B 站 wordmark。主人怀疑是 `StartOptions.startWindowIcon`，并提示「之前修过」。
2. 冷启动序列怪：**深底 B 站 wordmark（增强启动页）→ 漫长黑屏 → 突然白一下 → 网页里的大 B 站 wordmark → 首页**。
3. 有一次冷启动花了 30+ 秒。

### 10.1 播放页 logo 根因与修法

- 第三轮把 `start_window.json` 的 `startWindowType` 改成了 `OPTIONAL_SHOW`，并给 `AppWindowAdapter.createWindow` 的
  `StartOptions` 加了 `hideStartWindow: true`；但主人实测播放窗仍显示**应用图标**。
- 对照旧壳 `AppWindowAdapter.createWindow`（`codes/bilibili-electron-HarmonyOS`）：旧壳对非主窗的做法是
  **给 `StartOptions.startWindowIcon` 传一个全透明的 PixelMap**（`new ArrayBuffer(0)` + `createPixelMap`），
  并配合 `StartupVisibility.STARTUP_HIDE`；主窗才用 B 站 logo。旧壳日志/交接里这是「播放窗启动页」的既有修法。
- 本轮按旧壳思路：`AppWindowAdapter.createWindow` 里 `param.window_id !== ConfigData.DEFAULT_WINDOW_ID` 时，
  用 `image.createPixelMapSync(new ArrayBuffer(64*64*4), {size:{width:64,height:64}, pixelFormat: RGBA_8888})`
  生成全透明 64×64 PixelMap，赋给 `options.startWindowIcon`；保留 `hideStartWindow: true` + `OPTIONAL_SHOW` 作为
  另外两层保险。日志：`AppWindowAdapter --> startWindowIcon transparent set for browserN`（失败则 warn 并退回无图标）。
- 说明：`StartOptions.startWindowIcon` 文档约束为 2in1 / 自由多窗 Tablet、仅 `UIAbilityContext.startAbility` 生效；
  我们的播放窗正是 `startAbility` 动态创建，设备是 Tablet 自由多窗，满足。

### 10.2 开屏序列：白闪 / 黑屏 / 网页大 logo

| 现象 | 根因 | 本轮修法 |
|---|---|---|
| 突然白一下 | 主进程 `ConfigService` 初始 `isSystemDarkTheme` 来自 `nativeTheme.shouldUseDarkColors`（OHOS 不可靠，实测为 false）；主窗 BrowserWindow `backgroundColor` 因此取 `#FFFFFF`，show 时 `AppWindowAdapter#setBackgroundColor(1,4294967295)` 白色 | `sendkey/new.txt` 开头新增 **main-system-theme v4**：index.js 末尾（`main/app.js` 已 require、`bootstrapBiliApp` 尚未执行时）同步读壳层 `.bpc-system-theme.json`，把 `nativeTheme.themeSource` 设为 `dark/light`，让 ConfigService 初始值正确；`bpc/systemThemeChanged` 同步更新 `themeSource`。日志 `[bpc-main] startup systemTheme=dark nativeTheme=true` |
| 漫长黑屏 | 增强启动页消失后、网页内容出现前，NodeHandleWindow 只有 `#17181A` 底色；正常约 6.2s，偶发 19s+ | 新增 **ArkUI splash overlay**：`NodeHandleWindow` 在主窗（`showSplashOverlay=true`）且 `AppStorage.bpcSplashReady=false` 时，用 `Image($r('app.media.bilibili'))` + `initialBackgroundColor` 盖一层与 startWindow 同款的 wordmark；页面就绪后隐藏 |
| 网页大 B 站 wordmark | `render/index.html` 的 `#bili-splash`（400px SVG）在网页 JS 加载期间显示，与 ArkTS 启动页重复 | 上述 overlay 不透明地盖住网页（含 `#bili-splash`）；preload 媒体桥用 `MutationObserver` 等 `#bili-splash` 被移除 → `GET /probe?event=splashReady` → `MediaSessionAdapter` 置 `AppStorage.bpcSplashReady=true` → overlay 消失，直接露首页。overlay 只在主窗启用；30s 兜底自动撤掉，不会永久挡住 |

- `NodeHandleWindow` 新增 `@LocalStorageProp('showSplashOverlay')`、`@StorageProp('bpcSplashReady')`、
  `@State splashFallbackDone`（30s 兜底）、`splashFallbackTimer`；overlay 用 `Stack` 覆盖在 `WebNodeHandleWindow` 之上，
  `hitTestBehavior(HitTestMode.None)`，不拦截输入。
- `WebAbility.onWindowStageCreate`：主窗（`xcomponentId === browser1`）把 `bpcSplashReady` 重置为 false，并把
  `showSplashOverlay` 放入 `para`。
- `MediaSessionAdapter` `/probe`：识别 `event=splashReady` → `AppStorage.setOrCreate('bpcSplashReady', true)`，
  日志 `splashReady received -> hide ArkUI splash overlay`。
- `media-bridge-snippet.js`：新增 `watchSplashReady()`（仅 `index.html`，DOMContentLoaded 后挂 MutationObserver），
  启动段调用；同时新增 `[media-bridge] preload end` 计时日志（见 10.3）。

### 10.3 30s 冷启动分析（日志 `This PC-1798035267-hilog.txt`，pid 33165）

| 时间 | 事件 | 耗时 |
|---|---|---|
| 22:13:26.026 | appspawn / 进程启动 | — |
| 22:13:31.689 | `WebAbilityStage onCreate` | +5.7s |
| 22:13:31.994 | `RunBrowser`（Electron 启动） | +0.3s |
| 22:13:35.831 | `Bilibili server is running on https://localhost:3031` | +3.8s |
| 22:13:36.453 | `loadURL index.html` | +0.6s |
| 22:13:36.550 | Renderer 子进程启动 | +0.1s |
| 22:13:42.662 | 首条 `getLoginItemSettings`（preload 已开始） | +6.1s（HTML 加载） |
| 22:13:42.701 | DEP0180 后 **整进程无任何日志 19.3s** | — |
| 22:14:02.026 | ArkTS 主线程恢复，Ace `FeatureManager` 警告集中出现 | +19.3s |
| 22:14:06.071 | media bridge `probe: hello`（preload 完成） | +4.0s |
| 22:14:06.781 | `OhosWindow Show`（Electron 窗口显示） | +0.7s |
| 22:14:07.540+ | 首页资源 / 下载服务 / 首页元素 | ~+1s |

- 同会话另一次冷启动（`This PC-1798035083-hilog.txt`，22:07:33–22:07:43）全程约 10s，没有 19s 静默；
  说明这次 30s+ 是**偶发卡顿**，不是每次启动的固定耗时。
- 19.3s 静默期间进程内所有线程（ArkTS 主线程、Electron 主线程、renderer preload）均无日志，
  随后 ArkTS 主线程的 Ace `FeatureManager` 警告集中爆发；从日志无法确定是系统调度冻结、渲染进程启动慢还是
  某同步 IPC 等待，但**不是主题桥/媒体桥自身逻辑**（preload 尚未走到 media-bridge；theme 的 1s 轮询在 JS
  单线程下也不可能在同步 preload 执行期间运行）。
- 本轮加打点（下次复现可定位）：
  - theme preload 最前：`[bpc-renderer] [theme] preload start`（`bpc/log`）；
  - media-bridge 最前：`[bpc-renderer] [media-bridge] preload end`；
  - 主进程 index.js 启动：`[bpc-main] startup systemTheme=… nativeTheme=…`；
  - 页面首帧：已有 `[bpc-renderer] [theme] startup win=main …`；
  - 网页 splash 移除：`MediaSession --> probe: event=splashReady&…` + `splashReady received -> hide ArkUI splash overlay`。
- 若复现：导出 hilog 到 `logs/`，看上述 5 条时间戳即可判断卡在「壳启动 / preload 中段 / HTML 加载 / 网页初始化」哪一段。

### 10.4 构建产物（2026-12-23 22:42）

- asar：**79,127,835 B**；md5 **7c86d4956aa0b827530aab1b25431efe**；
  sha256 **0626df25ec23b4f3799a09e68774735c10642f97ea21e34f55f949ad1e1ca7e1**。
  - `index.js` 3,140,050 B（+5,666 vs 上游：is-ohos + sendkey + windowId + bpc/log + systemTheme×2 + main-system-theme v4）
  - `main/app.js` 959,808 B（+461）
  - `main/assets/bili-preload.js` 87,504 B（+52,150：theme v3 17,759 + media-bridge 34,391）
- HAP：`electron-default-signed.hap` **310,205,163 B**；
  sha256 **2ad74a2ab674d2ca4159eadd8a771e0fad5dbb87a5a30d0b03ccc4c40c88ab2b**；
  HAP 内 asar md5 一致、无 `.bak`；`devecocli build` 1m20s 成功。
- 重放：从基线 `ebedae32` 依次 media-bridge → sendkey → theme；`/tmp/bpc-backups/app.asar.bak-d6c80fe0`（第三轮包）。
- Node 冒烟：`test-theme.js`、`test-theme-shell.js` 仍全 PASS。

### 10.5 验收判据（第四轮）

1. **播放页**：点视频打开播放窗，**不再出现粉色应用图标**（窗口直接以深色/主题底色出现，加载后播放页）。
   日志应出现 `AppWindowAdapter --> startWindowIcon transparent set for browser4`（或 browserN）。
2. **冷启动序列**：增强启动页 wordmark → **同一款 ArkUI overlay wordmark（不再有长黑屏、白闪、网页大 logo）** → 首页。
   日志应出现 `[bpc-main] startup systemTheme=dark nativeTheme=true`、`[bpc-renderer] [theme] preload start`、
   `[bpc-renderer] [media-bridge] preload end`、`probe: event=splashReady`、`splashReady received -> hide ArkUI splash overlay`。
3. **回归**：系统深浅色跟随、应用内主题切换/持久化、播放窗首帧主题、播控/播放/全屏/小窗无回归。
4. **30s 复现**：如再遇到，导出 hilog；按 10.3 的 5 条时间戳判断卡点。
