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
 

CustomChildProcess.toString();
let storage = LocalStorage.getShared();
@Entry(storage)
@Component
struct Index {
  @LocalStorageLink('xcomponentId') xComponentId: string = '';
  @LocalStorageProp('statusBarHeight') statusBarHeight: number = 0;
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
    // fix(back-key v2, 2026-12-27 / r50): 系统返回 → 交给 Electron 做网页历史后退（webContents.goBack）。
    // 不再调 nativeContext.OnBackToLastPage：CPF 的 OhosToplevelWindow::OnBackToLastPage() 走
    // delegate()->OnBackToLastPage() → widget ExecuteCommand(IDC_BACK)，Electron 不处理 → 返回 false →
    // 直接 Minimize()（回桌面）。改走 kSecondInstance 自定义参数 --bpc-back，主进程 app.js 拦截 → 当前
    // 聚焦窗口 webContents 历史后退（canGoBack 才退）。
    try {
      this.nativeContext.ExecuteCommand(CommandType.kSecondInstance, {
        user_data: JSON.stringify({ argv: ['electron', '--bpc-back'], workingDirectory: '' })
      });
    } catch (eBack) {
    }
    return true;
  }
  
  build() {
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
    .padding({
      top: this.getStatusBarHeight(),
    })
  }
  getStatusBarHeight(): number {
    return this.getUIContext().px2vp(this.statusBarHeight);
  }
}
