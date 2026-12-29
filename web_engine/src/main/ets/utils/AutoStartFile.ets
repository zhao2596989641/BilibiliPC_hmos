// feat(autostart-detect v1, 2026-12-27): 把系统「开机自启动」开关状态落盘给 Electron preload（设置页只读显示）。
// 背景：设置页「开机自动启动」开关在 OHOS 上 setLoginItemSettings 无效（Electron API 不接系统开关）→
// 主人要求按钮置灰、只读检测：系统开了就打勾，没开就不打勾。
// 查询规范（MCP《@ohos.app.ability.autoStartupManager (开机自启管理能力)》）：
//   · Stage 模型；autoStartupManager.getAutoStartupStatusForSelf(): Promise<boolean>（API 21+，2in1 支持）；
//   · 先 isAutoStartupSupported()（API 26+）检查设备能力；不支持/失败时不写、保留旧值；
//   · 事件驱动、不轮询：① Stage onCreate（进程启动）② 任一 Ability onForeground（回到前台，
//     例如去系统设置改完开关切回应用）。
// 落盘：<cacheDir|filesDir>/.bpc-autostart.json（{"autoStartup":true|false}），preload 同步读取。

import { autoStartupManager } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { BusinessError } from '@kit.BasicServicesKit';
import common from '@ohos.app.ability.common';
import LogUtil from './LogUtil';
import { AppBridgeFile } from './AppBridgeFile';

const TAG: string = 'AutoStartFile';
const FILE_NAME: string = '.bpc-autostart.json';

export class AutoStartFile {
  private static lastWritten: string = '';
  private static querying: boolean = false;

  static refresh(ctx: common.Context | undefined): void {
    if (ctx === undefined || AutoStartFile.querying) {
      return;
    }
    try {
      if (deviceInfo.sdkApiVersion < 21) {
        return;
      }
      if (deviceInfo.sdkApiVersion >= 26) {
        try {
          if (!autoStartupManager.isAutoStartupSupported()) {
            return;
          }
        } catch (eSup) {
        }
      }
      AutoStartFile.querying = true;
      autoStartupManager.getAutoStartupStatusForSelf().then((enabled: boolean) => {
        AutoStartFile.querying = false;
        AutoStartFile.write(ctx, enabled);
      }).catch((err: BusinessError) => {
        AutoStartFile.querying = false;
        LogUtil.warn(TAG, 'getAutoStartupStatusForSelf failed: ' + JSON.stringify(err));
      });
    } catch (e) {
      AutoStartFile.querying = false;
      LogUtil.warn(TAG, 'refresh failed: ' + JSON.stringify(e));
    }
  }

  private static write(ctx: common.Context, enabled: boolean): void {
    const content: string = JSON.stringify({ autoStartup: enabled });
    if (content === AutoStartFile.lastWritten) {
      return;
    }
    const res = AppBridgeFile.write(ctx, FILE_NAME, content);
    if (res.ok > 0) {
      AutoStartFile.lastWritten = content;
      LogUtil.info(TAG, 'auto startup state written: ' + enabled + ' (' + res.ok + ' paths)');
    } else {
      LogUtil.warn(TAG, 'auto startup state write failed: ' + enabled);
    }
  }
}
