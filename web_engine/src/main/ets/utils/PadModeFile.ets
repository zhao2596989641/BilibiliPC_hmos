// feat(harmony-window-mode v1, 2026-12-29 / r70): 平板平台模式落盘文件桥（ArkTS → app.js）。
// 复用与 pad-top / 三键避让 / 搜索框 / pad-ui 相同的判断源 AppStorage.bpcPadNormal（WebAbility 内由
// ContextAdapter.isPadNormalModel() 算出）：1=平板普通模式，0=自由多窗/电脑模式。
// app.js 每 120ms 读取应用级 cache 的 .bpc-pad-mode，按「鸿蒙设置」（普通模式/自由多窗·电脑模式各自
// 单窗口/多窗口/跟随软件设置）计算有效 windowMode，平台切换后立即生效。
// 与 BackRequestFile 一致：ability 级 + application 级 cache/files 4 路径都写（去重）。
import fs from '@ohos.file.fs';
import common from '@ohos.app.ability.common';
import LogUtil from './LogUtil';

const TAG: string = 'PadMode';
const FILE_NAME: string = '.bpc-pad-mode';

export class PadModeFile {
  static write(ctx: common.Context | undefined, padNormal: number): boolean {
    if (ctx === undefined) {
      LogUtil.warn(TAG, 'write ' + FILE_NAME + ' skipped: ctx undefined');
      return false;
    }
    const value: string = padNormal === 1 ? '1' : '0';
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
    for (let i = 0; i < paths.length; i++) {
      try {
        const f = fs.openSync(paths[i], fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        fs.writeSync(f.fd, value);
        fs.closeSync(f);
        ok++;
      } catch (eW) {
      }
    }
    LogUtil.info(TAG, 'write ' + FILE_NAME + ': value=' + value + ' ok=' + ok + '/' + paths.length);
    return ok > 0;
  }
}
