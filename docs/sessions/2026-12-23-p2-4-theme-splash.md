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
