// fix(back-key v4, 2026-12-27 / r52): 系统返回请求文件桥（ArkTS → app.js）。
// r51 只写 UIAbilityContext.cacheDir/filesDir（/data/storage/el2/base/haps/electron/{cache,files}），
// 而 app.js 轮询的是应用级 /data/storage/el2/base/{cache,files}；两边路径不一致 → 文件桥永远看不到请求。
// 与 AutoStartFile/SystemThemeFile 一致：ability 级 + application 级 4 个路径都写（去重）；
// 日志打印 ok 数量与各路径，便于平板日志验证。
import fs from '@ohos.file.fs';
import common from '@ohos.app.ability.common';
import LogUtil from './LogUtil';

const TAG: string = 'BackRequest';
const FILE_NAME: string = '.bpc-back-req';

export class BackRequestFile {
  static write(ctx: common.Context | undefined): boolean {
    if (ctx === undefined) {
      LogUtil.warn(TAG, 'write ' + FILE_NAME + ' skipped: ctx undefined');
      return false;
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
    const failed: string[] = [];
    for (let i = 0; i < paths.length; i++) {
      try {
        const f = fs.openSync(paths[i], fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        fs.writeSync(f.fd, 'back');
        fs.closeSync(f);
        ok++;
      } catch (eW) {
        failed.push(paths[i]);
      }
    }
    LogUtil.info(TAG, 'write ' + FILE_NAME + ': ok=' + ok + '/' + paths.length +
      ' paths=[' + paths.join(', ') + ']' +
      (failed.length > 0 ? (' failed=[' + failed.join(', ') + ']') : ''));
    return ok > 0;
  }
}
