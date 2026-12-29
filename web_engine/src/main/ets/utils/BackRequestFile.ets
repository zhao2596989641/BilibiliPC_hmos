// fix(back-key v4, 2026-12-27 / r52): 系统返回请求文件桥（ArkTS → app.js）。
// r51 只写 UIAbilityContext.cacheDir/filesDir（/data/storage/el2/base/haps/electron/{cache,files}），
// 而 app.js 轮询的是应用级 /data/storage/el2/base/{cache,files}；两边路径不一致 → 文件桥永远看不到请求。
// 与 AutoStartFile/SystemThemeFile 一致：ability 级 + application 级 4 个路径都写（去重）；
// fix(r74, 2026-12-29): 写盘逻辑改走 AppBridgeFile（统一 4 路径去重 + try/finally 关 fd）。
import common from '@ohos.app.ability.common';
import LogUtil from './LogUtil';
import { AppBridgeFile } from './AppBridgeFile';

const TAG: string = 'BackRequest';
const FILE_NAME: string = '.bpc-back-req';

export class BackRequestFile {
  static write(ctx: common.Context | undefined): boolean {
    if (ctx === undefined) {
      LogUtil.warn(TAG, 'write ' + FILE_NAME + ' skipped: ctx undefined');
      return false;
    }
    const res = AppBridgeFile.write(ctx, FILE_NAME, 'back');
    LogUtil.info(TAG, 'write ' + FILE_NAME + ': ok=' + res.ok + '/' + res.paths.length +
      ' paths=[' + res.paths.join(', ') + ']' +
      (res.failed.length > 0 ? (' failed=[' + res.failed.join(', ') + ']') : ''));
    return res.ok > 0;
  }
}
