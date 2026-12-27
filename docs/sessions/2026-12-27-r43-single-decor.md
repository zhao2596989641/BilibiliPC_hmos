# 2026-12-27 · r43 单窗口模式系统三键位置对齐（single-decor v1）

> 基线：r42 `ae7903c` + tag `v1.21.2.3102`（versionName `1.21.2.3102` / `102103102`；signed HAP 310,548,886 B / sha256 `10ce5494…`；asar `6c4253d7…` / 79,203,059 B / 30 补丁）。
> 主人 12:03 日志：`logs/This PC-1798344188-hilog.txt`（2026-12-27 12:01:47–12:03:07，pid 34283，r42 1.21.2.3102 安装包）；现象：**设置为单窗口模式后打开视频或直播，右上角系统三键仍停在首页位置（偏低），而视频页/直播页标题上栏明显比首页偏上**；附截图（标题栏 1879×90：网页 X/返回/前进、图钉/菜单中心 y≈44，系统三键中心 y≈69.5，明显偏下）。

## 1. 日志实证

- `12:02:03.795 (ConfigController) Set window mode: single, from: mainWindow` → `12:02:03.861 (WindowHostService) Window mode switched: multi -> single, duration: 64ms`。
- 单窗口模式不是新建 OHOS 窗口：`12:02:03.840 Player view created!` / `Player view preloaded!`；打开视频（`12:02:07.751 Open player window: {"bvid":"BV1MuSgzDERu",...}`）后主窗还是 `browser1`（系统窗口 219），播放页 `ShareMeta --> page sub ... rect=515,283,2092x1396` 与主窗同区域；播放窗 preload 上报 `wid=219`（`miniMode&...player.html...&wid=219`）。
- 打开直播：`12:02:30.908 Open live room, roomId: 8385390` → `12:02:30.944 Live room view created!`，主窗仍 `browser1`、系统窗口 219；直播页 preload `wid=219`（`12:02:32.219 miniMode&...live.bilibili.com/desktop/8385390...&wid=219`）。
- **壳层日志里主窗 decorHeight 始终是 75**：`12:01:48.060 winbtn: decorHeight 37 -> 75 (win=browser1)`；打开视频/直播后没有按页面调整的记录；`12:02:31.180` / `12:02:33.180` 仍是 `decorHeight 74 -> 75 (win=browser1)`。
- 页面侧 CSS 实证：`render/assets/player.92c27cff.css` 的 `.app_player--header { height: 48px }`；首页 `render/assets/App.8939fb51.css` 的 `.header_slot { height: 74px }`。主窗系统三键按 75 布局（中心约 37.5），视频/直播页头 48px（中心约 24），因此相差约 13.5vp；截图放大后正好是约 25px 的视觉差。
- 新发现（同类根因，一并兼容）：`12:02:31.180 winbtn: max/min/close=000 (win=browser1, mini=true, ctrl=false, sysId=219)`——单窗口模式的播放小窗（`isPlayerViewMini`，主窗收缩为 mini）经播放页 preload 上报 `mini=1&wid=219`，壳层把主窗当普通小窗处理；随后直播页 `mini=0&wid=219` 才清掉。原 `targetH` 对主窗固定 75、右边距固定 22，主窗小窗头（55）也会错位。

## 2. 修复（single-decor v1）

1. **新增第 31 个 asar 补丁 `patches/fixes/2026-12-27-single-decor`**（replace，`main/assets/bili-preload.js`）：主窗 preload 复用 Electron 主进程已有的 `window/mainCoveredChange` 事件（`app.js emitMainCoveredChange`：`{covered, surface}`，只发给 mainWindow，不发给 surface 页面），监听后 `probe('singleSurface', 'covered=..&surface=..&wid=' + HWID)`。不需要改 app.js（单窗口 show/hide 本来就会发该事件：show → `covered:true,surface:"playerWindow"|"liveRoomWindow"|"universalWindow"`；hide(toMain) → `covered:false,surface:null`）。
2. **`MediaSessionAdapter` `/probe` 路由**：解析 `event=singleSurface` → `AppStorage.biliSingleSurfaceWid = wid` / `biliSingleSurface = surface`（covered=0 且 wid 匹配时清空）；日志 `singleSurface <- covered=.. surface=.. wid=..`。
3. **`WebAbility`**：
   - 新增 `singleMainSurface(winId)`：仅主窗（browser1）且 `biliSingleSurfaceWid === this.windowSystemId` 时返回当前 surface；
   - `applySystemButtons` 新增 `decorHeightSig` 单独签名（按钮可见性状态 111 不变时也会改高度）：`targetH = mini ? 55 : ((winId === browser1 && surf === '') ? 75 : 48)`；
   - `decorRightMargin`：`mini ? 12`；主窗无 surface 22 / 有 surface 17；其余窗口 17；
   - 效果：单窗口视频/直播/universal 显示时主窗 **decorHeight 75→48、右边距 22→17**（与独立播放窗/直播窗 48/17 对齐，视频页头中心 24）；回首页恢复 75/22；主窗小窗（single-window mini player）55/12。
4. 计时：主窗 decorTimer 1s；事件到达后 ≤1s 内对齐（与 miniMode 同路径）；`applyDecorButtonColor` 的 styleSig 含右边距，17/22 变化时自动 `setDecorButtonStyle`。

## 3. 产物与验证

- 版本：`AppScope/app.json5` → **versionName `1.21.2.3103` / versionCode `102103103`**（D-016 规则：3102→3103 小版本 +1）。
- 构建 `python3 scripts/build-signed.py`：BUILD SUCCESSFUL in 40 s 137 ms；模板已恢复。
- asar：**md5 `aad30f63b1ad65c30b34a3331aae8f96` / sha256 `d034339539310a25b484aec03b0555ec2979a9419d9ce06cc30cab4a18c8ffba` / 79,204,060 B**（31 补丁）；`verify_asar.py` PASS；HAP 内 asar md5 一致。
- signed HAP **310,566,772 B / sha256 `6a639b759ae2576632e947f5df91c73895d40ddb6267af621e7d906fb6d328a6`**；unsigned HAP **308,930,786 B / sha256 `f5debf74de1af0a266068c9f20f8566c77c95cc138d017db45d74e2ade3c2857`**。
- HAP 核对：`module.json` versionName `1.21.2.3103` / versionCode `102103103`；`ets/modules.abc` 含 `singleSurface` / `decorHeightSig`；asar 内 preload 含 `window/mainCoveredChange` / `singleSurface`。
- 已复制到 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3103-{signed,unsigned}.hap`；`构建说明.md` 更新。
- 日志验收关键字：打开视频 → `MediaSession --> probe: event=singleSurface...` / `MediaSession --> singleSurface <- covered=1 surface=playerWindow wid=219` → `WebAbility --> winbtn: decorHeight 75 -> 48 (win=browser1, mini=false, single=playerWindow)` → `WebAbility --> decor button -> ... margin=17 (win=browser1, mini=false)`；打开直播同理 `surface=liveRoomWindow`；回首页 → `covered=0` → `decorHeight 48 -> 75` → `margin=22`。主窗小窗：`mini=true` → 55/12；退出小窗回 48。
- 待主人验收：① 单窗口模式开视频/直播，右上角三键与标题栏其他图标垂直/水平对齐；② 返回首页恢复；③ 非单窗口（多窗口）播放窗/直播窗 48/17 不变；④ 单窗口小窗（player mini）三键只留关闭且位置对齐。

## 4. 发布

- GitCode 发行版 `v1.21.2.3103` 标题按主人规则写 **`1.21.2.3103（r43）`**（与现有 `1.21.2.3101（r40）` / `1.21.2.3102（r42）` 一致；不再带「哔哩哔哩 鸿蒙 PC」前缀）；附件 `哔哩哔哩-1.21.2.3103-signed.hap`（310,566,772 B，asset id 498439）/ `哔哩哔哩-1.21.2.3103-unsigned.hap`（308,930,786 B，asset id 498440），已上传并在 API `assets` 中 `type=attach`。
- 匿名 Range 下载实测：signed 302→206 `Content-Range bytes 0-0/310566772`；unsigned 302→206 `bytes 0-0/308930786`（与本地字节一致）。发行版页：`https://gitcode.com/zhao2596989641/BilibiliPC_hmos/releases/tag/v1.21.2.3103`。上传耗时约 8.5~9.3 分钟/2 个并发（单个 0.5~0.6MB/s）；一次成功，无重试。
