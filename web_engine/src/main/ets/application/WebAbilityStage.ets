// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import AbilityStage from '@ohos.app.ability.AbilityStage';
import Inject from '../common/InjectModule';
import JsBindingUtils from '../utils/JsBindingUtils';
import LogUtil from '../utils/LogUtil';
import Want from '@ohos.app.ability.Want';
import { CommandType, ConfigData, ContextType } from '../common/Constants';
import { ConfigurationConstant, Configuration, AbilityConstant } from '@kit.AbilityKit';
import { NativeThemeAdapter } from '../adapter/NativeThemeAdapter'
import lazy { CommonDependencyProvider } from '../common/CommonDependencyProvider';
import lazy { GlobalThisHelper } from '../utils/GlobalThisHelper';
import lazy { NativeContext, BrowserCloseResponse, TrayExitResponse } from '../interface/CommonInterface';
import AbilityIdController from '../utils/AbilityIdController';
import LogMethod from '../common/LogDecorator';
// feat(theme-system v3): 系统深浅色落盘给 Electron preload（preload 首帧读取）
import { SystemThemeFile } from '../utils/SystemThemeFile';
import { AutoStartFile } from '../utils/AutoStartFile';
import { MediaSessionAdapter } from '../adapter/MediaSessionAdapter';
import { ContinuationShareAdapter } from '../adapter/ContinuationShareAdapter';

const DELAYED_TIME = 0;
const TAG: string = 'WebAbilityStage';

export class WebAbilityStage extends AbilityStage {
  private nativeContext: NativeContext | undefined = undefined;
  private nativeThemeAdapter: NativeThemeAdapter | undefined;
  private static SLEEP_INTERVAL_MS = 10;
  private static MAXIMUM_NUM_OF_SLEEP_CYCLES = 250;
  @LogMethod
  onCreate(): void {
    LogUtil.info(TAG, '[ohoswindow] in WebAbilityStage onCreate.');
    // feat(theme-system v3): Electron 启动前先把系统深浅色落盘，preload 首帧即可读到
    try {
      const stageMode = this.context.config?.colorMode;
      SystemThemeFile.writeByMode(this.context, stageMode);
      LogUtil.info(TAG, 'startup system colorMode (stage): ' + JSON.stringify(stageMode));
    } catch (eStageTheme) {
      LogUtil.warn(TAG, 'write system theme file failed (stage): ' + JSON.stringify(eStageTheme));
    }
    // feat(autostart-detect v1, 2026-12-27): 启动即查一次系统「开机自启动」开关 → 落盘给 preload（设置页只读勾选）
    try {
      AutoStartFile.refresh(this.context);
    } catch (eAutoStart) {
      LogUtil.warn(TAG, 'auto startup refresh failed (stage): ' + JSON.stringify(eAutoStart));
    }
    this.runTaskAsync();
  }

  @LogMethod
  onAcceptWant(want: Want): string {
    LogUtil.info(TAG, '[ohoswindow] in WebAbilityStage onAcceptWant, want is ' + JSON.stringify(want));
    let instanceKey = want.parameters?.instanceKey;
    if (typeof instanceKey === 'string' && /^browser\d+$/.test(instanceKey)) {
      // createWindow 的 want 同时带 xcomponentId，新 Ability 的 onCreate 会直接采用它，
      // 不需要也不该把同一个键再塞进 AbilityIdController 的实例键队列：cacheUniqueId 入队的键
      // 没有合法消费者（带 xcomponentId 的 Ability 不走 getUniqueId），会残留在队列里；
      // 之后任何不带 xcomponentId 的新 Ability 调用 getUniqueId() 都会弹出这个旧键，造成
      // 两个 Ability 共用同一窗口键，NodeWindowManager::HandleContentLoaded 可能直接 abort
      // （2026-12-23 17:14:12 闪退即此路径）。仅在没有 xcomponentId 时才缓存配对的实例键。
      let xcomponentId = want.parameters?.['xcomponentId'];
      if (typeof xcomponentId === 'string' && xcomponentId.length > 0) {
        return instanceKey;
      }
      return AbilityIdController.cacheUniqueId(instanceKey);
    }
    // feat(avsession): 播控卡片唤播——媒体适配器指定目标窗口键（bpcTargetWindow=browserN）时
    // 直接返回它作为实例键：系统会把 onNewWant 交给播放窗对应的 Ability 并前置它的窗口，
    // 而不是按"最后活跃窗口"落到主窗实例（第二轮播放窗最小化时卡片拉起主窗的根因）。
    // 这里不调用 cacheUniqueId：不往 AbilityIdController 的实例键队列塞东西。
    let bpcTargetWindow = want.parameters?.['bpcTargetWindow'];
    if (typeof bpcTargetWindow === 'string' && /^browser\d+$/.test(bpcTargetWindow)) {
      // 仅当该窗口键确实属于已创建的活跃 Ability 时才作为实例键返回；
      // 否则回退默认路径（绝不返回不存在的键：系统会新建 Ability，并可能因
      // AbilityIdController 队列残留旧键导致窗口 id 撞车、崩溃）。
      if (GlobalThisHelper.hasActiveBrowserId(bpcTargetWindow)) {
        LogUtil.info(TAG, `[ohoswindow] onAcceptWant -> bpcTargetWindow ${bpcTargetWindow}`);
        return bpcTargetWindow;
      }
      LogUtil.warn(TAG,
        `[ohoswindow] onAcceptWant bpcTargetWindow ${bpcTargetWindow} not active -> fallback`);
    }

    if (GlobalThisHelper.isLaunched()) {
      if (want && want.parameters) {
        if (want.parameters["appId"] !== undefined) {
          let appId = want.parameters['appId'] as string;
          let xcomponentId = GlobalThisHelper.getWebappWindow(appId);
          if (xcomponentId !== '') {
            return xcomponentId;
          }
        }
      }
      let lastActiveBrowserId = GlobalThisHelper.getLastActiveBrowserId();
      if (lastActiveBrowserId !== undefined) {
        return lastActiveBrowserId;
      }
      let widgetId = this.nativeContext?.GetLastActiveWidgetId();
      if (widgetId) {
        return ConfigData.WINDOW_PREFIX + widgetId;
      }
    }
    return AbilityIdController.acquireUniqueId();
  }

  onConfigurationUpdate(config: Configuration) {
    if (config.colorMode !== undefined) {
      AppStorage.setOrCreate('systemColorMode', config.colorMode);
      // feat(theme-system v3): 落盘 + 通知 nativeTheme
      try {
        SystemThemeFile.writeByMode(this.context, config.colorMode);
      } catch (eStageTheme2) {
        LogUtil.warn(TAG, 'write system theme file failed (stage configUpdate): ' + JSON.stringify(eStageTheme2));
      }
    }
    this.nativeThemeAdapter?.setSystemNativeTheme(config.colorMode);
  }

  @LogMethod
  async onPrepareTerminationAsync(): Promise<AbilityConstant.PrepareTermination> {
    LogUtil.info(TAG, "ability stage prepare to quit async and app exit");
    if (!this.nativeContext) {
      this.nativeContext = JsBindingUtils.getNativeContext(ContextType.kMainProcess);
    }
    if (GlobalThisHelper.isLaunched()) {
      this.nativeContext?.ExecuteCommand(
        CommandType.kTrayQuitRequest, { is_sync: false });

      let trayResponse: TrayExitResponse = TrayExitResponse.kUndetermined;
      let trayCnt = 0;
      for (let i = 0; i < WebAbilityStage.MAXIMUM_NUM_OF_SLEEP_CYCLES; i++) {
        trayCnt++;
        await this.sleep(WebAbilityStage.SLEEP_INTERVAL_MS);
        trayResponse = this.nativeContext.GetTrayExitResponse();
        if (trayResponse !== TrayExitResponse.kUndetermined) {
          break;
        }
      }
      LogUtil.info(TAG, `tray quit response: ${trayResponse}, checks: ${trayCnt}`);
      if (trayResponse !== TrayExitResponse.kAllowed) {
        return AbilityConstant.PrepareTermination.CANCEL;
      }

      this.nativeContext?.ExecuteCommand(
        CommandType.kAppExit, { is_sync: false });
    } else {
      return AbilityConstant.PrepareTermination.TERMINATE_IMMEDIATELY;
    }
    let response: BrowserCloseResponse = BrowserCloseResponse.kUndetermined;
    let cnt = 0;
    for (let i = 0; i < WebAbilityStage.MAXIMUM_NUM_OF_SLEEP_CYCLES; i++) {
      cnt++;
      await this.sleep(WebAbilityStage.SLEEP_INTERVAL_MS);
      response = this.nativeContext.GetAppCloseResponse();
      if (response !== BrowserCloseResponse.kUndetermined) {
        break;
      }
    }
    LogUtil.info(TAG, "ability stage prepare to quit async done response:" + response + " cnt:" + cnt);
    if (response === BrowserCloseResponse.kClosingContinue || response === BrowserCloseResponse.kClosed) {
      return AbilityConstant.PrepareTermination.TERMINATE_IMMEDIATELY;
    }
    return AbilityConstant.PrepareTermination.CANCEL;
  }

  sleep(delay: number) {
    return new Promise<void>((resolve) => setTimeout(resolve, delay));
  }

  onDestroy(): void {
    LogUtil.info(TAG, "ability stage on destroy");
    // fix(S-M12, 2026-12-26 / r37): 进程退出/Stage 销毁时清理两个常驻适配器（删 timer/关 bridge socket/注销分享监听），
    // 原 stop() 全仓 0 调用
    try {
      Inject.getOrCreate(MediaSessionAdapter).stop();
    } catch (eStopMedia) {
      LogUtil.warn(TAG, 'MediaSessionAdapter.stop failed: ' + JSON.stringify(eStopMedia));
    }
    try {
      Inject.getOrCreate(ContinuationShareAdapter).stop();
    } catch (eStopShare) {
      LogUtil.warn(TAG, 'ContinuationShareAdapter.stop failed: ' + JSON.stringify(eStopShare));
    }
  }

  private runTaskAsync() {
    setTimeout(() => {
      // see https://wiki.huawei.com/domains/21385/wiki/40123/WIKI202311072298113 section 2.1
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      JsBindingUtils.initNativeContext(ContextType.kMainProcess);
      this.nativeContext = JsBindingUtils.getNativeContext(ContextType.kMainProcess);
      if (!GlobalThisHelper.isLaunched()) {
        let appContext = this.context.getApplicationContext();
        GlobalThisHelper.appInit(new CommonDependencyProvider(appContext));
      }
      import('../jsbindings/JsBindingMethod').then((ns:ESObject) => {
        ns.JsBindingMethod.bind();
        this.nativeThemeAdapter = Inject.get(NativeThemeAdapter);
        JsBindingUtils.SetContextPaths();
      }).catch(()=>{
        LogUtil.error(TAG, 'runTaskAsync: import JsBindingMethod failed');
      });
    }, DELAYED_TIME)
  }
}
