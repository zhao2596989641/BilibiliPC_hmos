// feat(theme-system v3, 2026-12-23): 把系统深浅色写入应用级缓存文件，供 Electron preload 读取。
// 背景：OHOS Chromium 的 prefers-color-scheme（matchMedia）与 Electron nativeTheme.shouldUseDarkColors
// 在本机实测都不可靠（系统深色时仍可能给出 light），导致「跟随系统」不生效。壳层的
// UIAbilityContext.config.colorMode 是准确的系统色，因此由壳层落盘、preload 同步读取。

import fs from '@ohos.file.fs';
import common from '@ohos.app.ability.common';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import LogUtil from './LogUtil';

const TAG: string = 'SystemThemeFile';
const FILE_NAME: string = '.bpc-system-theme.json';

export class SystemThemeFile {
  private static lastWritten: string = '';

  // 将 colorMode（0=dark, 1=light, -1=未设置）映射成 dark/light 后写入；未知值不覆盖旧文件。
  static writeByMode(ctx: common.Context | undefined, colorMode: ConfigurationConstant.ColorMode | undefined): void {
    if (ctx === undefined || colorMode === undefined) {
      return;
    }
    let theme: string = '';
    if (colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      theme = 'dark';
    } else if (colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      theme = 'light';
    } else {
      return;
    }
    SystemThemeFile.writeTheme(ctx, theme, colorMode);
  }

  static writeTheme(ctx: common.Context, theme: string, colorMode: number): void {
    // fix(touch-gestures v1, 2026-12-27 / r54): 主题文件附带 deviceType，供 preload 判定是否平板
    // （只给 tablet 开启播放页触摸模式/手势；2in1 键鼠保持桌面行为）。
    let devType: string = '';
    try {
      devType = deviceInfo.deviceType;
    } catch (eDev) {
    }
    const content: string = JSON.stringify({ system: theme, colorMode: Number(colorMode), deviceType: devType });
    if (content === SystemThemeFile.lastWritten) {
      return;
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
    for (let i = 0; i < paths.length; i++) {
      try {
        const file = fs.openSync(paths[i], fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
        fs.writeSync(file.fd, content);
        fs.closeSync(file);
        ok++;
      } catch (e3) {
      }
    }
    if (ok > 0) {
      SystemThemeFile.lastWritten = content;
      LogUtil.info(TAG, 'system theme written: ' + theme + ' device=' + devType + ' (' + ok + ' paths)');
    } else {
      LogUtil.warn(TAG, 'system theme write failed: ' + theme);
    }
  }
}
