// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import common from '@ohos.app.ability.common';
import { Container, interfaces, ContainerModule } from 'inversify';
import { MODULE_TYPE } from "./ModuleType";
import { Dependency, DependencyProvider } from '../interface/Dependency';

export default class InjectModule {
  private static container = new Container({ defaultScope: "Singleton" });
  private static dependency: Dependency;
  private static isInject: boolean = false;

  static inject(provider: DependencyProvider) {
    if (InjectModule.isInject) {
      return;
    }

    try {
      InjectModule.dependency = provider.createDependency();
      InjectModule.container.bind<common.Context>(MODULE_TYPE.Context).toDynamicValue(
        () => {
          return InjectModule.dependency.getContext();
        });
      InjectModule.container.load(InjectModule.dependency.getCommonModule(),
                                  InjectModule.dependency.getAdapterModule());
      InjectModule.isInject = true;
    } catch(err) {
      throw new Error('inject Module failed: ' + JSON.stringify(err));
    }
  }

  static get<T>(serviceIdentifier: interfaces.ServiceIdentifier<T>): T {
    return InjectModule.container.get<T>(serviceIdentifier);
  }

  static getOrCreate<T>(serviceIdentifier: interfaces.ServiceIdentifier<T>): T {
    // fix(inject-getorcreate v1, 2026-12-26): 原实现在 finally 里 return —— 覆盖 try/catch 的返回与异常，
    // 且每次调用都多做一次 container.get。改成常规 try/catch 后统一返回。
    try {
      return InjectModule.container.get<T>(serviceIdentifier);
    } catch (err) {
      const loadMode = new ContainerModule((bind:interfaces.Bind) => {
        bind(serviceIdentifier).toSelf()
      });
      InjectModule.container.load(loadMode);
      return InjectModule.container.get<T>(serviceIdentifier);
    }
  }

  static destroy() {
    InjectModule.container.unbindAll();
  }
}
