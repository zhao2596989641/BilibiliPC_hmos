# r38 · web_engine module.json5 权限声明审计与修正（2026-12-26）

> 对照 `web_engine/src/main/module.json5`（HAR，构建时 requestPermissions 合并入 entry module.json）。
> 结论：**本次不删除任何能力权限**（很多权限是 CPF/Electron/Chromium 原生层使用，ArkTS 侧 grep 不到不代表没人用，删除必须逐项真机验证）；
> 仅修正错误的声明元数据，避免系统忽略/解析异常；待主人后续按需确认可删项。

## 1. 本次修正（都在 `web_engine/src/main/module.json5`）

| 问题 | 修正 |
|---|---|
| 6 处 `usedScene.abilities` 写不存在的 `FormAbility`（DOWNLOAD/DOCUMENTS/DESKTOP 目录、LOCATION、APPROXIMATELY_LOCATION、ACCESS_BLUETOOTH） | 改为 entry 实际存在的能力：`EntryAbility`、`BrowserAbility`、`StatelessAbility`、`TaskManagerAbility`、`HideKeeperAbility`、`StatusBarEntryAbility`、`BrowserEmbeddedAbility`（见 `electron/src/main/module.json5`） |
| 4 个 user_grant 权限只有 reason 没有 usedScene（MICROPHONE、CAMERA、READ_PASTEBOARD、DISTRIBUTED_DATASYNC；ACCESS_BLUETOOTH 原已有但 abilities 错） | 补 `usedScene`（上述 7 个能力，`when: "inuse"`）；BLUETOOTH 保留 `when:"always"` 只改 abilities |
| `definePermissions` 里声明 `ohos.permission.LOCK_WINDOW_CURSOR`（系统权限，不能由应用定义；编译后 HAP 的 module.json 本就没带上） | 删除整个 `definePermissions` 块；`requestPermissions` 里的 `LOCK_WINDOW_CURSOR` 保留（留给 CPF 指针锁，若确认不用再删） |
| 其余权限声明（INTERNET、GET_NETWORK_INFO、ACCESS_CERT_MANAGER、PRINT、ACCESS_BIOMETRIC、SYSTEM_FLOAT_WINDOW、FILE_ACCESS_PERSIST、PREPARE_APP_TERMINATE、GYROSCOPE、ACCELEROMETER、SET_ABILITY_INSTANCE_INFO、GET_FILE_ICON、PRIVACY_WINDOW、SET_WINDOW_TRANSPARENT、CUSTOM_SCREEN_CAPTURE） | 未动；按功能归类见 §2 |

验证：r38 构建后解包 HAP `module.json` 核对——`FormAbility` 0 处；MICROPHONE/CAMERA/READ_PASTEBOARD/DISTRIBUTED_DATASYNC/LOCATION/BLUETOOTH 的 usedScene 均为真实 ability 列表；`definePermissions` 仅剩 entry 模块自带的 `ohos.permission.kernel.ALLOW_WRITABLE_CODE_MEMORY`。

## 2. 保留理由（26 项）

| 权限 | 用途/保留理由 | 备注 |
|---|---|---|
| INTERNET / GET_NETWORK_INFO | B 站页面/媒体/更新网络访问；`GeolocationAdapter` 等检测网络 | 必需 |
| READ_WRITE_DOWNLOAD_DIRECTORY / DOCUMENTS_DIRECTORY / DESKTOP_DIRECTORY | 下载、上传、文件选择、快捷方式/导出 | `usedScene.abilities` 本次改为真实能力 |
| LOCATION / APPROXIMATELY_LOCATION | 网页定位/推荐（GeolocationAdapter） | 本次修 usedScene；如确认不用可后续与主人确认删 |
| ACCESS_CERT_MANAGER | `CertManagerAdapter` 证书安装/读取 | 保留 |
| MICROPHONE / CAMERA | WebRTC（直播/投稿/语音等）与 CPF 原生媒体 | 本次补 usedScene；如不用可后续评估 |
| PRINT | `PrintAdapter` 打印 | 保留 |
| READ_PASTEBOARD | 网页/壳剪贴板读取 | 本次补 usedScene |
| ACCESS_BIOMETRIC | 用户认证/指纹（`UserAuthAdapter` 等） | 保留 |
| SYSTEM_FLOAT_WINDOW | 小窗/悬浮相关窗口能力 | 保留（CPF 窗口类型可能依赖） |
| DISTRIBUTED_DATASYNC | 跨端续传（当前 `ENABLE_FILE_CONTINUATION=false`，仅数据续传走 Want） | 本次补 usedScene；若确定不再做文件续传可删（需真机确认） |
| ACCESS_BLUETOOTH | 蓝牙设备（`BluetoothAdapter`/手柄等） | 本次修 usedScene |
| FILE_ACCESS_PERSIST | `PermissionManagerAdapter` 持久化文件 URI 授权 | 保留 |
| PREPARE_APP_TERMINATE | `WebAbilityStage.onPrepareTerminationAsync` 托盘退出/关窗确认 | 必需 |
| GYROSCOPE / ACCELEROMETER | 传感器/体感/网页 DeviceMotion | 若后续确认无相关功能可删 |
| SET_ABILITY_INSTANCE_INFO | 多窗口 Ability 实例键（`AbilityIdController`/browserN） | 保留（窗口路由依赖） |
| GET_FILE_ICON | 文件/Dock 图标 | 保留 |
| PRIVACY_WINDOW | 窗口隐私模式（防截屏/录屏） | 保留 |
| SET_WINDOW_TRANSPARENT | 透明窗口/开屏 | 保留 |
| CUSTOM_SCREEN_CAPTURE | 截屏/截图能力 | 保留（若确认不用可删） |
| LOCK_WINDOW_CURSOR | CPF 指针锁（如全屏视频/游戏鼠标锁定） | request 保留、definePermissions 删除 |

> 说明：上述“可后续评估删”的项，本次不删——删除可能影响 CPF 原生层或 B 站页面 Web API，必须在真机跑过下载/上传/定位/直播/手柄/续传后再定。
