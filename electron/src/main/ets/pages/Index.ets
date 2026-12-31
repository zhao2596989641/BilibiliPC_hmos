// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import { WebWindow } from 'web_engine';
import CustomChildProcess from '../process/CustomChildProcess';
import { KeyCode } from '@kit.InputKit';
import { uiObserver } from '@kit.ArkUI';
import { NativeContext } from 'web_engine/src/main/ets/interface/CommonInterface';
import JsBindingUtils from 'web_engine/src/main/ets/utils/JsBindingUtils';
import { CommandType, ContextType } from 'web_engine/src/main/ets/common/Constants';
import { common } from '@kit.AbilityKit';
import { AVVolumePanel } from '@kit.AudioKit';
import { BackRequestFile } from 'web_engine/src/main/ets/utils/BackRequestFile';
 

CustomChildProcess.toString();
let storage = LocalStorage.getShared();
@Entry(storage)
@Component
struct Index {
  @LocalStorageLink('xcomponentId') xComponentId: string = '';
  // fix(pad-top v4, 2026-12-28 / r65): 同 NodeHandleWindow —— 平板普通模式根容器 padding-top=状态栏高度（视频全屏归 0）。
  @StorageProp('bpcPadNormal') padNormal: number = 0;
  // feat(status-immersive v1, r83): 状态栏沉浸（1=隐藏状态栏并取消顶部避让）
  @StorageProp('bpcStatusImmersive') statusImmersive: number = 0;
  @StorageProp('bpcSafeTopPx') safeTopPx: number = 0;
  @LocalStorageProp('bpcPadFs') padFs: number = 0;
  // feat(theme-system): 根容器底色（首帧主题色，铺满状态栏区域）。
  @LocalStorageProp('initialBackgroundColor') initialBackgroundColor: string = '#FFFFFF';
  // feat(touch-gestures v1, 2026-12-27 / r54): 系统媒体音量（隐藏系统音量条，网页 HUD 反馈）。
  @StorageProp('bpcTouchVolLevel') touchVolLevel: number = 50;
  @StorageProp('bpcTouchVolReady') touchVolReady: boolean = false;
  @State density: number = 0;
  private nativeContext: NativeContext =
    JsBindingUtils.getNativeContext(ContextType.kMainProcess);
 
  aboutToAppear(): void {
    uiObserver.on('densityUpdate', this.getUIContext(), (info: uiObserver.DensityInfo) => {
      this.density = info.density;
    });
  }
 
  aboutToDisappear(): void {
    uiObserver.off('densityUpdate', this.getUIContext());
  }

  onBackPress(): boolean {
    // fix(back-key v4, 2026-12-27 / r52): 系统返回 → BackRequestFile 写 .bpc-back-req（ability 级 + application 级 4 路径，
    // app.js 轮询应用级 /data/storage/el2/base/{cache,files}/.bpc-back-req）。r51 只写 haps/electron 路径 → 文件桥空转。
    try {
      let ctx: common.UIAbilityContext | undefined = undefined;
      try {
        ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      } catch (eCtx) {
      }
      BackRequestFile.write(ctx);
    } catch (eB) {
    }
    return true;
  }
  
  build() {
    Stack() {
      Row() {
        WebWindow()
      }.onKeyEvent((event?: KeyEvent) => {
        if (event) {
          if (event.type == KeyType.Down && event.keyCode == KeyCode.KEYCODE_ESCAPE) {
            event.stopPropagation();
          }
        }
      })
      .width('100%')
      .height('100%')
      if (this.touchVolReady) {
        AVVolumePanel({
          volumeLevel: this.touchVolLevel,
          volumeParameter: { position: { x: -1, y: -1 } }
        })
          .width(1)
          .height(1)
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    // fix(pad-top v1, 2026-12-28 / r62): 根容器背景铺满整窗（状态栏区域透出主题底色）。
    // fix(pad-top v4, 2026-12-28 / r65): 平板普通模式根容器 padding-top=状态栏高度（视频全屏归 0）。
    .backgroundColor(this.initialBackgroundColor)
    .padding({ top: this.getPadTop() })
  }
  getPadTop(): number {
    try {
      if (this.padNormal === 1) {
        if (this.padFs === 1 || this.statusImmersive === 1) {
          return 0;
        }
        return this.getUIContext().px2vp(this.safeTopPx);
      }
    } catch (ePad0) {
    }
    // fix(pad-r69 v1, 2026-12-29): 非平板普通模式（自由多窗/2in1/电脑模式）不再回退 LocalStorage
    // statusBarHeight（启动时的 82px）——否则切自由多窗后根 padding 仍留 82px 顶部空白；与 NodeHandleWindow 一致。
    return 0;
  }
}
