// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import window from '@ohos.window';
import Want from '@ohos.app.ability.Want';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import { Configuration } from '@ohos.app.ability.Configuration';

import { WebAbility, QuickBarTasks, QB_PARAM_ACTION } from 'web_engine';

export default class EntryAbility extends WebAbility {
  onConfigurationUpdate(config: Configuration) {
    super.onConfigurationUpdate(config);
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam) {
    super.onCreate(want, launchParam);
    // feat(quickbar-task): 清理旧版 addQuickTask 分组；shortcuts 静态快捷方式接管 Dock 右键菜单。
    try {
      QuickBarTasks.init(this.context);
    } catch (e) {
      console.warn('[quickBarTask] init failed: ' + JSON.stringify(e));
    }
    // 冷启动也可能带着快捷方式动作（应用没在跑时点 Dock 快捷项走 onCreate 而非 onNewWant）
    this.consumeQuickBarWant(want);
  }

  // feat(quickbar-task): 点击 Dock 右键快捷方式 → 系统拉起本 Ability 并带 want.parameters.qbAction
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam) {
    super.onNewWant(want, launchParam);
    this.consumeQuickBarWant(want);
  }

  private consumeQuickBarWant(want: Want): void {
    try {
      const p = want.parameters;
      if (p === undefined || p === null) {
        return;
      }
      const action = p[QB_PARAM_ACTION];
      if (action !== undefined && action !== null) {
        QuickBarTasks.handleAction(String(action));
      }
    } catch (e) {
      console.warn('[quickBarTask] consume want failed: ' + JSON.stringify(e));
    }
  }

  async onDestroy(): Promise<void> {
    await super.onDestroy();
  }

  onWindowStageCreate(windowStage: window.WindowStage) {
    super.onWindowStageCreate(windowStage);
  }

  onWindowStageDestroy() {
    super.onWindowStageDestroy();
  }

  onForeground() {
    super.onForeground();
  }

  onBackground() {
    super.onBackground();
  }
  protected isAppEntry(): boolean {
    return true;
  }

};
