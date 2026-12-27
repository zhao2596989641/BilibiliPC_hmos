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
import fs from '@ohos.file.fs';
import common from '@ohos.app.ability.common';
import LogUtil from './LogUtil';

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
    const paths: string[] = [];
    const pushPath = (p: string): void => {
      if (p.length > 0 && paths.indexOf(p) < 0) {
        paths.push(p);
      }
    };
    try {
      pushPath(ctx.cacheDir + '/' + FILE_NAME);
    } catch (e0) {
    }
    try {
      pushPath(ctx.filesDir + '/' + FILE_NAME);
    } catch (e1) {
    }
    try {
      const appCtx = ctx.getApplicationContext();
      if (appCtx) {
        pushPath(appCtx.cacheDir + '/' + FILE_NAME);
        pushPath(appCtx.filesDir + '/' + FILE_NAME);
      }
    } catch (e2) {
    }
    let ok: number = 0;
    for (let i = 0; i < paths.length; i++) {
      try {
        const file = fs.openSync(paths[i], fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        fs.writeSync(file.fd, content);
        fs.closeSync(file);
        ok++;
      } catch (e3) {
      }
    }
    if (ok > 0) {
      AutoStartFile.lastWritten = content;
      LogUtil.info(TAG, 'auto startup state written: ' + enabled + ' (' + ok + ' paths)');
    } else {
      LogUtil.warn(TAG, 'auto startup state write failed: ' + enabled);
    }
  }
}
