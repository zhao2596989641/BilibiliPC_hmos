# Electron 144 OHOS 一键登录接入帮助

适用范围：本仓库提供的 OHOS Electron 通用扩展。入口为主进程 `BrowserWindow.showHuaweiQuickLogin()`；上游标准 Electron 不包含此接口。

仓库仅提供登录能力，不预置已开通服务的应用包名、`client_id`、调试账号或签名凭据。接入方须按本文配置自己的应用，并在自己的签名、账号和设备上完成验证。

## 1. 功能与使用流程

1. 应用调用接口，打开华为账号一键登录窗口。
2. 组件预授权，获取并显示脱敏手机号。
3. 用户阅读并同意协议，点击登录。
4. Account Kit 根据账号状态决定是否显示安全增强验证或短信验证码页面；需要验证时由用户输入验证码并确认。
5. 登录结果通过 ArkTS、原生适配层返回 Electron Promise，登录窗口关闭。

`status: true` 表示本次 Account Kit 授权成功且收到授权码。应用仍需使用自己的服务端完成凭证校验、账号绑定及业务会话建立；本实现不包含业务服务端。

应用可以在自己的登录按钮中调用该接口，完成协议和系统验证后，在测试页面仅显示脱敏结果，例如：

```json
{"status":true,"errorCode":"","authCodePresent":true}
```

这里的 `authCodePresent` 是验证页面生成的布尔值，不是 API 原始返回字段。

## 2. 接入前配置

### 应用身份与签名

接入方先在华为开发者平台为自己的应用申请相应账号能力。本能力使用 `quickLoginAnonymousPhone` 预授权和一键登录按钮，需确认申请范围覆盖该场景；开发者资质及开通条件以[华为账号一键登录官方说明](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/account-quick-login-overview)为准。

以下各项必须对应接入方同一个已经开通服务的应用：

| 配置 | 接入方需要设置的值或位置 |
| --- | --- |
| 包名 | 自己的应用包名，位于 `AppScope/app.json5` 的 `app.bundleName` |
| 客户端标识 | 自己的 Account Kit 客户端标识，在 `electron/src/main/module.json5` 的 `module.metadata` 数组中增加 `name: "client_id"` 的条目 |
| 签名 | 本机 `build-profile.json5` 中配置的证书、Profile、密钥库 |
| Profile | 包名、应用标识、开发证书及允许调试的设备须与实际安装条件匹配 |
| 账号能力 | 支持 `quickLoginAnonymousPhone` 预授权及一键登录 |
| 运行环境 | 设备可使用 Account Kit，已登录符合条件的华为账号，网络可用 |

配置步骤：

1. 在自己的华为开发者应用中确认包名和 Account Kit 客户端标识，申请账号一键登录能力并完成应用签名指纹配置。
2. 修改 `AppScope/app.json5` 的包名，保留该文件中的其他应用设置。
3. 在 `electron/src/main/module.json5` 现有 `module.metadata` 数组中追加以下条目；不要覆盖已有的 Electron 元数据：

```json5
{
  "name": "client_id",
  "value": "<YOUR_ACCOUNT_KIT_CLIENT_ID>"
}
```

4. 通过 DevEco Studio 为自己的应用配置匹配的证书、Profile 和密钥库。Profile 应包含自己的调试设备及应用所需的权限授权；如使用已有签名，在本机 `build-profile.json5` 中配置实际路径和参数。
5. 配置应用自己的协议地址和展示内容，随后构建、安装、验证。

占位符必须替换为真实应用配置；仓库默认应用身份不代表已获得账号能力授权。证书、密钥库、密码及授权凭证不放入通用能力的源码提交。

本仓库源码保留原有系统权限，通用能力不会为某个登录签名删除这些声明。调试 Profile 可能不具备全部权限授权，例如工程中的下列权限需要与接入方的 Profile 和目标系统核对：

```text
ohos.permission.READ_PASTEBOARD
ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY
ohos.permission.READ_WRITE_DOCUMENTS_DIRECTORY
ohos.permission.READ_WRITE_DESKTOP_DIRECTORY
ohos.permission.SYSTEM_FLOAT_WINDOW
ohos.permission.FILE_ACCESS_PERSIST
```

应优先使用具备所需授权的 Profile。若仅验证登录，可在接入方独立的测试副本中移除本次不需要、又未获授权的声明；不要将这种裁剪作为通用修复提交。权限裁剪后的登录测试结果不代表相关桌面、目录或剪贴板功能已经验证。

### 页面与模块

- 根 `build-profile.json5` 注册 `account_quick_login` 模块。
- `electron/oh-package.json5` 依赖 `account_quick_login` 和 `web_engine`。
- `electron/src/main/resources/base/profile/main_pages.json` 注册 `pages/Login`、`pages/WebPage`。
- `account_quick_login` 提供登录组件；`web_engine` 提供窗口管理、结果接口与原生绑定。
- ArkTS/HAP 与 `libelectron.so`、`libadapter.so` 应来自同一套迁移代码。

## 3. 主进程 API

```javascript
const result = await window.showHuaweiQuickLogin({
  width: 600,
  height: 600
});
```

`window` 是已创建且尚未销毁的 `BrowserWindow`。建议在窗口内容加载完成、用户点击登录按钮后调用。

| 参数 | 类型 | 默认行为 |
| --- | --- | --- |
| `x`、`y` | number，可选 | 未指定的坐标按父窗口位置和尺寸计算；登录窗小于父窗时居中 |
| `width`、`height` | number，可选 | 各为 600；非正数回退至默认值 |

坐标和尺寸使用 Electron 逻辑单位；原生桥接按主显示器缩放转换为物理窗口矩形。调用方无需再次乘缩放倍数。

### 最小调用封装

以下代码放在主进程。通过现有、受控的 IPC 或菜单处理程序调用 `requestHuaweiLogin(mainWindow)`。

```javascript
let loginPending = false;

async function requestHuaweiLogin(mainWindow) {
  if (!mainWindow || mainWindow.isDestroyed()) {
    return { status: false, errorCode: 'WINDOW_UNAVAILABLE' };
  }
  if (typeof mainWindow.showHuaweiQuickLogin !== 'function') {
    return { status: false, errorCode: 'API_UNAVAILABLE' };
  }
  if (loginPending) {
    return { status: false, errorCode: 'LOGIN_IN_PROGRESS' };
  }

  loginPending = true;
  try {
    const result = await mainWindow.showHuaweiQuickLogin({
      width: 600,
      height: 600
    });

    if (!result.status) {
      // 按 errorCode 展示提示、允许重试或切换其他登录方式。
      return result;
    }

    // 在主进程的业务层将 result.authCode 交给自己的服务端。
    // 服务端完成账号与会话处理后，再向页面返回业务登录结果。
    console.info('Huawei authorization succeeded', {
      authCodePresent: Boolean(result.authCode)
    });
    return result;
  } finally {
    loginPending = false;
  }
}
```

示例中的 `WINDOW_UNAVAILABLE`、`API_UNAVAILABLE` 是调用封装的错误码。API 的普通业务失败通过 `{ status: false, errorCode, errorMessage }` 返回；调用层仍应处理 JavaScript 异常。

同一时间只发起一次登录。当前适配层对同一所有者的再次调用会复用现有窗口，不能据此假定新的 Promise 会收到原请求的结果；调用方必须使用等待状态防止重复调用。其他窗口并发请求会返回 `LOGIN_IN_PROGRESS`。

完整流程原生等待上限为 5 分钟；预授权等待上限为 5 秒。关闭所属 Electron 窗口会触发登录窗口清理。当前没有向 JavaScript 暴露独立的关闭登录接口。

### 返回值

| 字段 | 说明 |
| --- | --- |
| `status` | 必有，是否授权成功 |
| `resultSchemaVersion` | ArkTS 结果当前为 1；桥接自身生成的错误可能不含此字段 |
| `authCode` | 成功时的授权码，供业务服务端处理 |
| `openId`、`unionId` | Account Kit 返回的账号标识 |
| `idToken` | Account Kit 返回的身份令牌 |
| `anonymousPhone` | 预授权获得的脱敏手机号 |
| `errorCode`、`errorMessage` | 失败或取消原因；系统错误码按字符串传递 |
| `providerData` | 可选扩展信息，当前包含 provider、resultVersion、capabilityVersion |

除 `status` 外均应按可缺省字段处理，特别是原生桥接产生的错误结果。不要把完整授权码、令牌或返回对象打印到日志，也不要把返回对象直接并入应用配置对象。

## 4. 验证码输入与界面定制

短信验证码页面由 Account Kit 提供。组件设置 `verifyPhoneNumber: true`，具体是否出现验证页面取决于系统和账号状态；不应为了强制出现页面而连续重试。相关场景见[华为一键登录服务端接口说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/account-api-get-user-info-quicklogin-by-code)。

此次迁移针对验证码交互保留了以下行为：

- 登录窗口使用 `TYPE_DIALOG`，系统验证期间保持窗口可见、可触摸、可聚焦。
- `Login.ets` 不再按 `accountUeaActive` 对整个宿主根节点设置 `opacity(0)` 或 `enabled(false)`，确保验证码控件的宿主交互路径不被禁用。
- 防重复提交由登录按钮控制器和主进程等待状态处理。
- 终态回调统一清理登录窗口；后续登录创建新请求。

如需定制展示内容，修改 `electron/src/main/ets/pages/Login.ets` 中的 `appName`、`appDescription`、`appIcon`。应用自己的用户服务协议和隐私协议地址在 `QuickLoginButtonComponent.ets` 的 `USER_SERVICE_PROTOCOL`、`PRIVACY_PROTOCOL` 中配置；当前两者为空，需要接入方填写实际地址。华为账号用户认证协议单独处理。

## 5. 构建、安装与排查

原生代码变化后，在远端源码根目录使用项目已有工具链运行：

```bash
./build.sh -t electron
```

原生成功后同步动态库、Electron 可执行文件、PAK、快照及语言资源，再构建 HAP。只改 ArkTS 页面时无需重复原生编译。开发机路径因接入环境不同而异，以下构建命令需按本机 DevEco Studio 安装目录填写：

```powershell
$deveco = '<YOUR_DEVECO_STUDIO_DIRECTORY>'
$env:JAVA_HOME = Join-Path $deveco 'jbr'
$env:DEVECO_SDK_HOME = Join-Path $deveco 'sdk'
# 从本地 ohos_hap 工程根目录执行；也可使用 DevEco Studio 的构建操作。
& (Join-Path $deveco 'tools\node\node.exe') `
  (Join-Path $deveco 'tools\hvigor\bin\hvigorw.js') `
  --mode module -p module=electron@default -p buildMode=debug assembleHap --no-daemon
```

先通过工程的依赖管理工具安装/同步依赖，确认 HAR 模块已经解析；签名后的默认产物位于 `electron/build/default/outputs/default/electron-default-signed.hap`。不同 DevEco 版本的 Hvigor 入口可能不同，以接入方安装版本为准。执行前核对工程目录、设备、包名、签名与 HAP 路径。

手工安装时用实际 HDC 路径和 Windows 反斜杠绝对路径：

```powershell
$hdc = '<YOUR_HDC_EXE>'
$device = '<YOUR_DEVICE_ID>'
$bundle = '<YOUR_BUNDLE_NAME>'
$hap = '<ABSOLUTE_PATH_TO_SIGNED_HAP>'
& $hdc list targets
& $hdc -t $device install -r $hap
& $hdc -t $device shell aa start -a EntryAbility -b $bundle
```

以输出 `install bundle successfully` 为安装成功依据，HDC 退出码为 0 本身不足以证明成功。

| 现象或错误 | 排查方式 |
| --- | --- |
| `showHuaweiQuickLogin is not a function` | 确认使用包含该扩展的 OHOS Electron 动态库，并核对已安装 HAP 是否为最新包 |
| `BRIDGE_UNAVAILABLE` | 核对原生与 ArkTS 版本、模块初始化及 `AppWindow.ShowHuaweiQuickLogin` 绑定 |
| `PREAUTH_TIMEOUT` | 预授权超过 5 秒；检查账号、网络及系统授权流程，结束后由用户重新发起 |
| `ANONYMOUS_PHONE_UNAVAILABLE` | 未获得脱敏手机号，检查账号能力并提供其他登录方式 |
| `LOGIN_CANCELLED` / 系统取消码 | 用户或窗口生命周期结束了授权，恢复应用页面 |
| `ALTERNATIVE_LOGIN_REQUESTED` | 用户选择其他方式登录，应用切换至自己的登录流程 |
| `LOGIN_IN_PROGRESS` | 等待已有请求完成，避免重复点击 |
| `LOGIN_TIMEOUT` | 全流程超过 5 分钟，登录窗口会被关闭 |
| `1005300001` | 尚未接受协议；组件会显示协议确认，不直接当作流程完成 |
| `1001500001`、`1001502002`、`1001502014` | 结合错误原文检查证书指纹、应用授权、scope 和能力开通情况 |
| `9568267 install entry already exist` | 同包名已存在不同 entry 模块；确认目标应用及数据处置后卸载冲突包再安装 |
| `9568332 install sign info inconsistent` | 同包名已安装应用签名/身份不同，核对签名，不能直接覆盖升级 |
| `9568289 grant request permissions failed` | 依据输出的 PermissionName 检查 Profile 与权限声明；登录专用测试包可移除测试不需要且未获授权的声明 |
| 验证码输入无响应 | 检查宿主 enabled/opacity、窗口焦点和触摸状态，确认没有另一终端安装或启动同标识程序 |

卸载默认会清除应用数据。多个测试项目使用相同包名时，应协调设备操作，避免测试中途被覆盖。

排查日志优先搜索 `[QuickLogin]`、`ownerWindowId`、`credential callback`、`terminal callback`、`resolving Promise`。成功链路应出现 Account Kit 凭证回调、ArkTS 终态回调、原生回调及 Electron Promise 成功结果。

## 6. 接入方验证清单

配置完成后，接入方应记录测试日期、设备、系统版本、应用身份、构建版本和实际结果，至少验证：

| 验证项 | 通过依据 |
| --- | --- |
| 构建与签名 | 原生和 HAP 构建成功，签名/Profile/包名/客户端标识对应自己的应用 |
| 安装与启动 | 设备明确报告安装成功，应用正常启动 |
| 登录入口 | 从应用按钮进入一键登录页，正确显示脱敏手机号 |
| 协议处理 | 未勾选时可确认协议，取消后应用可继续操作 |
| 验证码输入 | 使用会触发短信验证的账号，实际验证焦点、数字输入、删除及提交；不记录验证码明文 |
| 授权成功 | Account Kit 回调成功，`authCode` 存在，Electron 收到 `status: true` |
| 取消与重入 | 取消、返回或关闭后可重新发起；重复点击不会创建多个未完成的请求 |
| 异常反馈 | 网络不可用、账号未登录或授权未配置时，应用展示可理解的提示 |
| 业务登录 | 自己的服务端完成凭证校验、账号绑定及业务会话建立 |

若当前账号未触发短信页，应记录“短信验证码输入未验证”，选择满足系统验证条件的账号继续验证。不得用普通输入框或模拟验证码代替 Account Kit 真实验证结果。

本能力迁移时已使用独立测试配置验证真实短信验证码输入、Account Kit 授权成功及 Electron Promise 回传。该结果仅证明通用链路在测试环境中通过，不能替代各接入方对自身应用身份、权限、设备和业务服务端的验证；测试身份、签名及测试入口均不随通用能力提交。
