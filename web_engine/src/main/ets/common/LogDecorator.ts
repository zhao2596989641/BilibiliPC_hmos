// Copyright (c) 2024 Huawei Device Co., Ltd. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import LogUtil from '../utils/LogUtil';

const TAG: string = 'LogMethodCall';

// perf(o1, 2026-12-25): 方法级调用日志开关（移植旧壳 perf(p1) 同款）。
// 背景：LogMethodCall 每次调用 = 2 次 JSON.stringify + 2 条 hilog（实测 3.5 分钟 2320 条，占总量 ~9.4%；
// 冷启动 7 秒内 134 条）。默认关；排查 adapter 调用时序时临时改 true。
const METHOD_LOG_ENABLED: boolean = false;

// perf(o1): 循环引用/超长对象防护。原实现 JSON.stringify 遇循环引用（如 window/proxy 对象作参数）会抛
// TypeError（旧壳实测 84 次 JsEnv "the stack without line info"），且超长输出刷爆 hilog。截断到 512 字符。
const MAX_LOG_LEN: number = 512;

const safeStringify = (obj: Object | undefined | null): string => {
  try {
    const s: string = JSON.stringify(obj);
    if (s === undefined) {
      return 'undefined';
    }
    if (s.length > MAX_LOG_LEN) {
      return s.substring(0, MAX_LOG_LEN) + `...(${s.length} chars)`;
    }
    return s;
  } catch (err) {
    return `[unserializable: ${(err as Error).name}]`;
  }
};

/**
 * Method log decorator
 */
const LogMethod = (
  target: Object,
  methodName: string,
  propertyDescriptor: PropertyDescriptor): PropertyDescriptor => {
  const method = propertyDescriptor.value;

  propertyDescriptor.value = function (...args: object[]) {
    if (!METHOD_LOG_ENABLED) {
      return method.apply(this, args);
    }
    const params = args.map((a: Object) => safeStringify(a)).join();
    LogUtil.info(TAG, `${target.constructor.name}#${methodName}(${params}) in `);

    const result = method.apply(this, args);
    const r = safeStringify(result);

    LogUtil.info(TAG, `${target.constructor.name}#${methodName}(${params}) out => ${r}`);
    return result;
  };

  return propertyDescriptor;
};

/**
 * Class decorator to log all methods
 */
export const LogAll = (target: ObjectConstructor) => {
  Reflect.ownKeys(target.prototype).forEach(propertyKey => {
    let propertyDescriptor: PropertyDescriptor = Object.getOwnPropertyDescriptor(target.prototype, propertyKey);
    const method = propertyDescriptor.value;

    if (method) {
      propertyDescriptor.value = function (...args: object[]) {
        if (!METHOD_LOG_ENABLED) {
          return method.apply(this, args);
        }
        const params = args.map((a: Object) => safeStringify(a)).join();
        LogUtil.info(TAG, `${target.name}#${propertyKey.toString()}(${params}) in `);

        const result = method.apply(this, args);
        const r = safeStringify(result);

        LogUtil.info(TAG, `${target.name}#${propertyKey.toString()}(${params}) out => ${r}`);
        return result;
      };

      Object.defineProperty(target.prototype, propertyKey, propertyDescriptor);
    }
  });
};

export default LogMethod;
