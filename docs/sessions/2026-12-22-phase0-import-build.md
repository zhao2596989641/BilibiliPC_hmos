# 2026-12-22 会话记录：Phase 0 · 导入 CPF v40 官方壳 + 未签名构建成功

> 线：主对话（Phase 0）｜结果：官方壳导入、配置适配、unsigned HAP 构建成功；签名与真机启动待主人协助。

## 一、下载与校验

- CPF v40 发布包：`https://gitcode.com/CPF-Electron/Electron/releases/download/v40.0.1/v40.0.1.20261028.2-release.zip`
- 大小：385,446,137 B（与远端 `Content-Length` 一致）
- sha256：`5268fe3c994ec2ce48a999fd6b5029d9cb0e409b07c0395e2a6072e50cb3e1ac`
- 包内只有 `libelectron_144.tar.gz`；解压到 `/tmp/v40rel/`，得到 `/tmp/v40rel/libelectron/ohos_hap/`（208 MB）。
- 版本核对：`libelectron.so` 内含 `Chrome/144.0.7559.76`、`Electron/40.1.0`（python bytes find 命中）。
- 官方壳目录：`AppScope/`、`electron/`（188 MB，含 3 个 so）、`web_engine/`（19 MB，含 resfile 与默认 app）、`account_quick_login/`（74 KB）、`docs/huawei-quick-login.md`、根构建配置。

## 二、导入与适配（新项目 `bilibili_PC`）

- 用官方目录替换原占位的 `electron/`、`web_engine/`，新增 `account_quick_login/`；原占位 README 重写为当前说明。
- **保留我们的** `AppScope/app.json5` 与 `AppScope/resources`：bundleName `com.lyldeer.bilibiliPC`、vendor `lyldeer`、versionName `0.0.1`、versionCode `1000000`、label `哔哩哔哩`、`multiAppMode: appClone / maxCount 5`。
- 根 `build-profile.json5`：官方结构（signingConfig `default`、兼容 6.0.0(20)）+ `compileSdkVersion 26.0.1` / `targetSdkVersion 26.0.0`；模块：`account_quick_login`、`electron`、`web_engine`。
- `deviceTypes` 全部改成仅 `["2in1"]`：`electron/src/main/module.json5`、`electron/src/ohosTest/module.json5`、`web_engine/src/main/module.json5`、`account_quick_login/src/main/module.json5`。
- `electron/src/main/resources/{base,zh_CN,en_US}/element/string.json` 的 `EntryAbility_label` 改为 `哔哩哔哩`；其余官方文案暂不动。
- 官方 `docs/huawei-quick-login.md` 归档到 `docs/reference/cpf/huawei-quick-login.md`，不覆盖我们的 docs。
- `electron/libs/arm64-v8a/`：`libelectron.so` 186,990,528 B（sha256 `3afb8387…`）、`libadapter.so` 7,807,136 B（`d6ab5617…`）、`libffmpeg.so` 2,206,464 B（`9e1d6a49…`）；**被 electron/.gitignore 的 `/libs` 忽略，不入库**；来源/哈希记录在 `vendor/cpf/v40/manifest.json`。
- 默认 app（来自官方 release，未改）：`web_engine/src/main/resources/resfile/resources/app/main.js`，创建 800×600 窗口、设置 Tray、`loadURL('https://cn.bing.com')`。

## 三、构建

命令（在 `codes/bilibili_PC`）：

```bash
export PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH
export HOME=/storage/Users/currentUser
unset NODE_OPTIONS
node /storage/Users/currentUser/.deveco/bin/devecocli build --product default --build-mode debug
```

结果：

- `BUILD SUCCESSFUL in 1 min 23 s 672 ms`（58 tasks executed）。
- 自动生成 `oh_modules/`（不入库）、`web_engine/BuildProfile.ets`（构建生成，已加入 .gitignore）、各模块 `oh-package-lock.json5`（入库）。
- 产物：`electron/build/default/outputs/default/electron-default-unsigned.hap`：**218,784,484 B（约 209 MiB）**；另有 `.../app/electron-default.hap`。
- 无签名：hvigor 提示 `Will skip sign 'hos_hap' / 'app'. No signingConfigs profile is configured`。
- 仅 ArkTS 弃用/告警（官方壳的 deprecated API 等），无 error。
- HAP 内核对（python zipfile）：
  - `module.json`：`bundleName=com.lyldeer.bilibiliPC`、`versionName=0.0.1`、`versionCode=1000000`、`vendor=lyldeer`、module `electron`（type entry）、`deviceTypes=['2in1']`；
  - `libs/arm64-v8a/libelectron.so`、`libadapter.so`、`libffmpeg.so` 存在；
  - `resources/resfile/resources/app/{main.js,package.json,electron_white.png}` 存在。

## 四、阻塞 / 待主人协助

1. **签名**：`devecocli signature generate --product default` 输出 `Failed to automatically generate signatures.Run devecocli auth login to sign in.`；`devecocli auth status` = `Not logged in`。需主人：
   - 方案 A（原计划）：用 DevEco 打开 `codes/bilibili_PC` → 自动生成签名（写回 build-profile.json5 与 `~/.ohos/config`）；
   - 方案 B：在系统终端执行 `devecocli auth login` 登录后告诉我，我执行 `devecocli signature generate --product default` 并重新构建签名 HAP。
2. **真机安装/启动**：DSH 沙箱内 `hdc list targets` 为空，旧仓 PLAYBOOK 也注明 hdc 需用户域权限/系统终端；需主人连接设备后在 DevEco Run 或系统终端 `devecocli run` / `hdc install` 运行（或告诉我设备已连接并可用的命令）。
3. 待签名后：重新构建 signed HAP，复核签名/大小；真机启动确认主窗口显示（默认 app 加载 `https://cn.bing.com`，需要网络；若设备网络不可用，窗口应仍出现但页面报错，可再换本地页验证）。

## 五、未改动的项 / 注意

- 官方壳文件未加任何自定义补丁；仅改 bundleName/label/deviceTypes/SDK/签名配置（待补）与本项目文档。
- `electron/oh-package-lock.json5`、`web_engine/oh-package-lock.json5` 由 ohpm 生成，已纳入版本管理；`oh_modules/`、`build/`、`.hvigor/`、`electron/libs/` 均不入库。
- 旧的占位模块目录已备份在 `/tmp/bili_PC_placeholder/`（临时，可删）。


## 六、签名与 signed 构建（2026-12-22 21:25~21:31）

- 主人在 DevEco 中完成自动签名：`build-profile.json5` 新增 `signingConfigs[default]`（`type: HarmonyOS`、`signAlg: SHA256withECDSA`、`keyAlias: debugKey`、`certpath/profile/storeFile` 指向 `/storage/Users/currentUser/.ohos/config/default_bilibili_PCBRpFHT3H-clNAk-ZaQ1Ce4Icw1zv_FZWquFkpLc-fYc.{cer,p7b,p12}`）。签名材料不入库；`storePassword/keyPassword` 是 DevEco 加密串，随项目提交（与旧仓库做法一致）。
- 重新构建：`devecocli build --product default --build-mode debug` → `BUILD SUCCESSFUL in 16 s 424 ms`（增量，50 executed / 8 up-to-date），`SignHap` 1.6s、`SignApp` 0.5s。
- 产物：`electron/build/default/outputs/default/electron-default-signed.hap`，**220,399,091 B**，sha256 `6685aae3c34da9faca47148baca5673e6a64b00481157d6619fcf3bf49baf950`。
- 校验：
  - `hap-sign-tool verify-app -inFile <signed.hap> -outCertChain /tmp/p0_certchain.cer -outProfile /tmp/p0_profile.p7b` → `hap verify successed!` / `verify-app success`；
  - profile：`bundle-name = com.lyldeer.bilibiliPC`、`type = debug`、`developer-id = 70086000305045415`；证书 subject `C=CN, O=赵书炜, OU=1210752670952902657, CN=赵书炜(…),Development`，issuer Huawei CBG Developer Relations CA G2；
  - HAP 内 `module.json`：bundleName `com.lyldeer.bilibiliPC`、versionName `0.0.1`、versionCode `1000000`、vendor `lyldeer`、debug `true`、module `electron`、deviceTypes `['2in1']`；3 个 so 与默认 app 均在。
- 主人自行安装（已给命令）：
  ```bash
  hdc install -r "/storage/Users/currentUser/Documents/codes/bilibili_hmos/codes/bilibili_PC/electron/build/default/outputs/default/electron-default-signed.hap"
  ```
  可选启动：`hdc shell aa start -a EntryAbility -b com.lyldeer.bilibiliPC`。


## 七、Phase 0 收尾（2026-12-23）

- 主人 2026-12-23 反馈：`hdc install -r` 安装成功，应用启动正常，默认 app 能正常加载 `https://cn.bing.com`。
- Phase 0 验收全部通过：官方 v40 壳 + 默认 app 能构建、签名、安装、启动、加载网页。
- 下一步：Phase 1（用上游 B 站 `app.asar` 替换默认 app，跑播放链路 Go/No-Go）。
