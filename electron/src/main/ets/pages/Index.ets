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
  @LocalStorageProp('statusBarHeight') statusBarHeight: number = 0;
  // feat(pad-immersive-bg, 2026-12-27 / r57): 主题底色（WebAbility startupBackgroundColor 写入，深色 #17181A / 浅色 #FFFFFF）
  @LocalStorageProp('initialBackgroundColor') initialBackgroundColor: string = '#FFFFFF';
  // feat(pad-safe v1, 2026-12-28 / r58): 沉浸式布局 + 页面上下 padding 避让（状态栏/底部导航条）；视频全屏时归 0
  @StorageProp('bpcSafeTopPx') safeTopPx: number = 0;
  @StorageProp('bpcSafeBottomPx') safeBottomPx: number = 0;
  @StorageProp('bpcFsActive') fsActive: boolean = false;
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
      .backgroundColor(this.initialBackgroundColor)
      .width('100%')
      .height('100%')
      // feat(pad-safe v1, 2026-12-28 / r58): 沉浸式布局下 Row 铺满整窗（背景铺满状态栏/导航条区域），上下 padding 避让
      .padding({
        top: this.getPadTop(),
        bottom: this.getPadBottom(),
      })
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
  }
  getStatusBarHeight(): number {
    return this.getUIContext().px2vp(this.statusBarHeight);
  }
  getPadTop(): number {
    return this.getUIContext().px2vp(this.fsActive ? 0 : this.safeTopPx);
  }
  getPadBottom(): number {
    return this.getUIContext().px2vp(this.fsActive ? 0 : this.safeBottomPx);
  }
}
