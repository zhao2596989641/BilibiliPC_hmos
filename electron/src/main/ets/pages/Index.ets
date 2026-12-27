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
import fs from '@ohos.file.fs';
import { common } from '@kit.AbilityKit';
 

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
    // fix(back-key v3, 2026-12-27 / r51): 系统返回 → 写「返回请求」标记文件给 Electron 主进程（app.js 每 80ms 轮询），
    // 由主进程对聚焦窗口做 webContents 历史后退（canGoBack 才退）。
    // 不用 nativeContext.OnBackToLastPage（CPF OhosToplevelWindow::OnBackToLastPage → IDC_BACK 未处理 → Minimize 回桌面）；
    // 也不用 kSecondInstance（CPF execute_command_singleton 只 restore window，不会给 app.js 传 argv/second-instance）。
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const dirs: string[] = [ctx.cacheDir, ctx.filesDir];
      for (let i = 0; i < dirs.length; i++) {
        try {
          const reqPath = dirs[i] + '/.bpc-back-req';
          const f = fs.openSync(reqPath, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
          fs.writeSync(f.fd, 'back');
          fs.closeSync(f);
        } catch (eW) {
        }
      }
    } catch (eB) {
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
