# 2026-12-28 · r61 · HDR 适配第 1 轮：诊断 + 显示 HDR 能力桥接

> 版本：`1.21.2.3121` / `102103121`（r61，release 构建）
> 触发：主人 09:2x「现在开始做 HDR 的适配，一定要参考 MCP 的华为文档……不遵守规范极易出现花屏，一定要参考鸿蒙文档和 CPF 的 electron 源仓库办事，有问题及时联系我」。

## 一、调研结论（MCP + CPF 源仓库 + 设备日志）

### 1. 设备端现状（r49/r50/r59 平板日志，已装 102103117）
- B 站网页侧能力探测**已经通过**：`Player capabilities: {"HEVC":true,"HEVC_HDR10":true,"HEVC_DolbyVision":false,"HEVC_8K":true,"HEVC_8K_MSE":true,"AV1":true,"EC3DolbyATMOS":false,"FLAC":true,"supportedQualityList":[120,116,80,64,32,16]}` —— 即 MSE 已支持 HEVC Main10/HDR10（`HEVC:true`、`HEVC_HDR10:true`），无需改网页能力探测（**严禁 monkey-patch `MediaSource.isTypeSupported` 假报能力**，会直接花屏/黑屏）。HDR 画质（125 HDR 真彩 / 126 杜比视界）需大会员 + HDR 片源才出现在画质列表。
- Chromium 启动/显示变化时持续报：`ConvertOhosDisplayColorSpace [HDRVivid] unsupported colorspace: 0`（`ui/ozone/platform/ohos/host/ohos_screen.cc:284`）→ 每次 `ConvertDisplay` 一条，说明传进原生 `OhosDisplay.colorSpaces` 的值只有 `0`（UNKNOWN）。
- 日志还有 `OhosVideoDecoder` 未打印（未播 HEVC HDR 片源时正常）；`getBrightnessInfo` 无显式日志（旧代码只在 catch 里写 error）。

### 2. CPF Chromium 源码（`https://gitcode.com/CPF-Chromium/chromium` 分支 `v144-openharmony`，对应 CPF Electron v40.1.0-openharmony / Chromium 144.0.7559.76）
- `ui/ozone/platform/ohos/host/ohos_screen.cc`：
  - `base::FeatureList::IsEnabled(features::kEnableOhosHdr)` 控制 HDR：注册 `ContextAdapter` 亮度回调、`ConvertDisplay` 里当 `SdkApi() >= 22` 时：
    - `gfx::ColorSpace color_space = ConvertOhosDisplayColorSpace(ohos_display.colorSpaces);`
    - `ConvertOhosDisplayColorSpace`：`BT2020_HLG(9)` → `gfx::ColorSpace::CreateHLG()`；`BT2020_PQ(10)` → `CreateHDR10()`；其余值 warning `[HDRVivid] unsupported colorspace: N`（我们的 0 就是这条）。
    - 当 `color_space.IsHDR()` 才 `DisplayColorSpaces.SetOutputColorSpaceAndFormat(kHDR, …, kRGBA_1010102)`、`SetSDRMaxLuminanceNits(brightness_info.sdrNits)`、`SetHDRMaxLuminanceRelative(brightness_info.currentHeadroom)`，然后 `dst_display.SetColorSpaces(...)`。
  - 亮度：`screenAdapter.GetDisplayBrightnessInfo(id, info)` → `OhosDisplayAdapter.GetDisplayBrightnessInfo`（ArkTS 绑定 → 我们 shell 的 `DisplayAdapter.getBrightnessInfo` → `display.getBrightnessInfo(displayId)`）。
  - **结论：`display.colorSpaces` 是 Chromium 判定「屏幕是否 HDR」的唯一来源**；本机它只有 `[0]` → Chromium 认为屏幕 SDR → HDR 视频不会走 HDR 输出（只会 SDR 渲染/映射）。
- `ohos/adapter/screen/screen_adapter.cc` `ConvertDisplay` 只读取 `baseDisplay` 的字段：`id, name, alive, state, refreshRate, rotation, width, height, densityDPI, orientation, densityPixels, scaledDensity, xDPI, yDPI, colorSpaces`（数组逐项 `As<OhosDisplayColorSpace>()` = `napi_get_value_int32`）——所以 ArkTS `DisplayAdapter` 可以给 Chromium 传一份字段齐全的普通对象。
- `ohos/adapter/screen/screen_adapter.h` `OhosDisplayColorSpace` 数值与 `colorSpaceManager.ColorSpace` 完全一致：`UNKNOWN=0 … BT2020_HLG=9, BT2020_PQ=10`。
- 视频解码路径：`media/gpu/ohos/ohos_video_decoder.cc` 用 `decoder_config_.color_space_info().ToGfxColorSpace()` 给输出帧设 `color_space`；`decoder_config_.hdr_metadata()` 存在时 `frame->set_hdr_metadata()`；帧颜色空间来自 MSE/fMP4 的 colr 信息（B 站 HDR10 片源带 BT2020/PQ）。
- `ui/ozone/platform/ohos/common/ohos_util.cc` 有 `UpdateOhNativeWindow`（`OH_NativeWindow_SetColorSpace`/SET_FORMAT RGBA_1010102/BT2020_PQ_FULL），但目前搜遍 OHOS 相关目录未见调用点（疑为 CPF 视频/合成路径预留；需实机验证是否影响 HDR 输出）。
- CPF shell 基线（`CPF-Electron/Electron` `ohos/app/ohos_hap`）无 HDR 相关 ArkTS 代码（grep `hdr` 无结果）；`WebWindowNode` 的 XComponent 是 `TypedNode.createNode(uiContext,"XComponent",{type:SURFACE})`（ArkUI NDK 创建的 XComponent），MCP《XComponent》明确 `hdrBrightness` **不支持 ArkUI NDK 接口创建的 XComponent**，且默认亮度 1.0（按当前允许最高 HDR 亮度显示）→ 不需要也不可调 `hdrBrightness`。

### 3. MCP 华为文档依据
- `@ohos.display (屏幕属性)`：`Display.colorSpaces: Array<colorSpaceManager.ColorSpace>`（支持的色域类型）、`Display.hdrFormats: Array<hdrCapability.HDRFormat>`（支持的 HDR 格式）；`display.getBrightnessInfo(displayId)`（API 22+，返回 `currentHeadroom/maxHeadroom/sdrNits`，不支持 HDR 时 headroom 为默认值）。`BrightnessInfo` 文档默认值：`currentHeadroom=1.0`、`maxHeadroom=1.0`、`sdrNits=500.0`。
- `@ohos.graphics.hdrCapability`：`HDRFormat` 枚举：`NONE=0, VIDEO_HLG=1, VIDEO_HDR10=2, VIDEO_HDR_VIVID=3, IMAGE_*…, VIDEO_AIHDR=8`。
- `@ohos.graphics.colorSpaceManager`：`BT2020_HLG=9`、`BT2020_PQ=10`（Full）。
- `XComponent.hdrBrightness`（API 20+/24+）：仅 `XComponentType.SURFACE` 生效、不支持 ArkUI NDK 创建；`AIHDR` 需先查 `Display.hdrFormats` 含 `VIDEO_AIHDR`。
- 开发指导《HDR Vivid 视频播放/录制》：HDR 链路要颜色空间与元数据按序配置（颜色空间→元数据）、Surface 模式由解码器输出到 `OHNativeWindow`；`AVPlayer`/`AVCodec` 播放 HDR 时由系统合成器处理送显。**不能伪造能力**。

### 4. 结论与策略（不造假、按文档能力查询）
- 目标：B 站 HDR 真彩（125，HEVC Main10 HDR10，无需 DRM；杜比视界 126 依赖 DRM/Widevine，本工程未接，暂不做）。
- 唯一缺的桥：`display.colorSpaces` 未上报 HDR 色域 → 按华为文档的 `Display.hdrFormats` 能力查询补齐（`VIDEO_HDR10 → BT2020_PQ(10)`、`VIDEO_HLG/VIDEO_HDR_VIVID → BT2020_HLG(9)`），让 CPF 的 `DisplayColorSpaces` 走 HDR 输出。
- 安全兜底：只在 `hdrFormats` 明确声明对应 HDR 格式时补；不伪造 `isTypeSupported`；`getBrightnessInfo` 失败回退文档默认值（避免 -1 造成负亮度/负 headroom）。

## 二、r61 改动

### 1. `web_engine/src/main/ets/adapter/DisplayAdapter.ets`
- 新增 `ChromiumDisplayBase` 接口（原生 `ScreenAdapter::ConvertDisplay` 读取的全部字段，`colorSpaces: Array<number>`）；`CompleteDisplay.baseDisplay` 改为 `Object | undefined`。
- 新增 `buildDisplayForChromium(d: display.Display): Object`：
  - 读 `d.colorSpaces`（转 number 数组）与 `d.hdrFormats`（转 number 数组）；
  - 派生：`hdrFormats` 含 2（VIDEO_HDR10）→ 加 `10`（BT2020_PQ）；含 1（VIDEO_HLG）或 3（VIDEO_HDR_VIVID）→ 加 `9`（BT2020_HLG）；
  - 若派生值已存在/无需补 → 原样返回 `d`（不克隆，零风险）；需要补时把 derived 放在最前 + 原 raw 数组 → 返回 `ChromiumDisplayBase` 普通对象（`state`/`orientation` 枚举转 number，其余字段照抄 display.Display）；
  - 日志（每次签名变化打印一次）：`[hdr] display id=0 rawColorSpaces=[0] hdrFormats=[..] added=[10] merged=[10,0] bridged=1`。
- `getPrimaryDisplay` / `getALLDisplays` 的 `baseDisplay` 统一走 `buildDisplayForChromium`。
- `getBrightnessInfo`：
  - 正常结果日志：`[hdr] brightnessInfo displayId=0 currentHeadroom=… maxHeadroom=… sdrNits=…`；
  - 修复 `!displayBrightnessInfo` 分支不回调导致 CPF promise 死等（改为回调默认值）；
  - `invalidBrightnessInfo` 从 `-1/-1/-1` 改为文档默认值 `1.0/1.0/500.0`（防负值传给 `SetSDRMaxLuminanceNits/SetHDRMaxLuminanceRelative` 造成异常）。

### 2. 新增 preload 前置补丁 `patches/features/2026-12-28-hdr-capability-log`（`hdr-log.js`）
- 所有页面 DOMContentLoaded + 600ms 后打一次 `[hdr]` 日志：`MediaSource.isTypeSupported` 对 `hev1.1.6.L120.90`（HEVC main）、`hev1.1.6.L153.B0`（HEVC main10）、`hev1.05.4.L150.90`（HDR10）、`dvhe.05.07`（Dolby Vision）、`av01.0.08M.10`（AV1 10bit）的探测结果 + `video.canPlayType(hev1…)` + path + UA。只打日志，不改任何行为。

### 3. 版本 / asar / 产物
- 版本 `1.21.2.3121` / `102103121`。
- asar：md5 `ebb0d6bf1ac9916da05ef167e2e073a3` / sha256 `11c7aec681ff747bed133779870659e52ce0ef2a3fd3cd071270b8f9c637ced7` / 79,239,511 B / **48 补丁**（r60 47 + hdr-capability-log）；`verify_asar` PASS；preload `node --check` PASS。
- 构建：`python3 scripts/build-signed.py --product default --build-mode release`（2026-12-28 09:57，BUILD SUCCESSFUL in 6 min 29 s 723 ms；一次通过，无 ArkTS error）。
- signed HAP：309,076,012 B / sha256 `c658c9eca33c8d0df3b538d5545c8a295c22b51a9f3995b37cdebb165c3407dd`
- unsigned HAP：307,451,801 B / sha256 `3c582e3c38925330fc52c56618cce58557858d88fb8adf15432256322c86cb18`
- 已复制 `~/Download/com.lyldeer.dshdesktop/Bilibili-PC/哔哩哔哩-1.21.2.3121-{signed,unsigned}.hap`。
- **GitCode 发行版（2026-12-28 10:36–10:40 已上传）**：tag `v1.21.2.3121`（指向 `fc9253c`）；release `1.21.2.3121（r61）`，`release_status: latest`（`GET /releases/latest?type=latest` 复核 = `v1.21.2.3121`）；附件 `哔哩哔哩-1.21.2.3121-signed.hap`（asset id `502109`，309,076,012 B，PUT 239s 一次成功）。**unsigned 包**：10:40 起上传时上行网速掉到 ~0.1 MB/s，主人指示先停（已 kill 后台脚本），unsigned 已放到主人桌面（`~/Desktop/哔哩哔哩-1.21.2.3121-unsigned.hap`，307,451,801 B，sha256 `3c582e3c…` 一致）由主人手动上传；发行版当前只含 signed 附件。

## 三、待主人平板验证（HDR）

1. 装 r61（`hdc -t 59LYD25814200552 install -r "哔哩哔哩-1.21.2.3121-signed.hap"`，**先卸旧或直接覆盖**）。
2. 用**大会员账号**打开一部支持 HDR 真彩的 B 站视频（番剧/电影/演示片），进播放页（非全屏即可），看画质菜单是否出现 **HDR 真彩**（或 1080P 高码率/HDR）；选上播放。
3. 看画面：正常应更亮/更通透且不发灰不过曝；**如花屏/绿屏/黑屏/严重偏色：立刻退出视频并告诉我**（可先卸载 r61 回 r60/或装回 r55）。
4. 导出 hilog，关注：
   - `[hdr] display id=0 rawColorSpaces=[…] hdrFormats=[…] added=[…] merged=[…] bridged=1`
     - 若 `hdrFormats=[0]` 或空 → 平板系统未上报 HDR 能力，桥接无从下手（需换方案/等 CPF）；
     - 若 `bridged=1` 且 `merged` 含 10 → 已把 HDR10 色域递给 Chromium。
   - Chromium 是否**不再**报 `ConvertOhosDisplayColorSpace [HDRVivid] unsupported colorspace: 0`（应消失，或被 HDR 色域命中直接 return）。
   - `[hdr] brightnessInfo displayId=0 currentHeadroom=… maxHeadroom=… sdrNits=…`（成功）或 `[hdr] getBrightnessInfo failed, use defaults`（失败回退）。
   - `[hdr] mse HEVC_main=1 HEVC_main10=1 HEVC_HDR10=1 HEVC_DV=? AV1_10bit=? …`（preload 自检）。
   - 播放 HDR 时搜 `VideoDecoder`/`HDRVivid`/`ConvertOhosDisplayColorSpace`/`OhosVideoDecoder`/`hdr_metadata`；若 Chromium 合成器报 RGBA_1010102/EGL 错误，说明 EGL/GPU HDR 输出不支持 → 需回退桥接。
5. 全屏播放 HDR 也顺带看一下；普通 SDR 视频回归（颜色不能变）。

## 四、风险 / 回退

- **花屏风险点**：`DisplayColorSpaces` 设 HDR 后 Chromium 会要求 RGBA_1010102 输出缓冲/EGL 10bit；若平板 GPU/EGL 路径不支持或 CPF 的 `UpdateOhNativeWindow` 色彩空间设置缺失 → 可能绿屏/过曝/花屏。这在实机才能确认；出现即回退：把 `DisplayAdapter.buildDisplayForChromium` 临时改为直接 `return d`（不桥接）重出包。
- `bridged=1` 也可能让**非 HDR 的 SDR 页面**仍走 HDR display color space 输出（Chromium 按 content color usage 选择 SDR/HDR 输出格式；display 有 HDR 输出色域后 SDR 内容仍用默认 sRGB 输出，不应变）；若 SDR 颜色变灰/异常，同样说明需回退。
- 杜比视界（126）未做（需 DRM/Widevine/EME，本工程未接；CPF 有 Wiseplay 桥但 B 站未用）。
- 若设备 `display.hdrFormats` 实际为 `[0]`：说明系统 DisplayManager 没给该平板报 HDR 能力；此时不能瞎填（会花屏），需要换其他探测途径或等 CPF 修复（可把日志发给 CPF/华为）。

## 五、后续（下一轮 HDR）

- 若桥接后 Chromium 不报 unsupported colorspace 但画面仍不对：查 CPF 的 `UpdateOhNativeWindow`（`OH_NativeWindow_SetColorSpace`/RGBA_1010102）调用路径、XComponent 表面色彩空间、`hdr_metadata`（静态元数据 mdcv/clli 在 MSE 下是否解析）等；必要时给 CPF 提 issue/找 CPF 修复。
- 若 HDR 正常：再考虑 `XComponent.hdrBrightness`（NDK XComponent 不支持，跳过）、杜比视界/DRM（暂不做）、亮度手势与 HDR 亮度的联动（当前竖滑 setWindowBrightness 调 window 亮度，HDR 下可能只影响 SDR 部分——MCP 提示 HDR 下系统亮度影响 HDR/SDR 映射）。
