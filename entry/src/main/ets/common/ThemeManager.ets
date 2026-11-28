import { common, Configuration, ConfigurationConstant, EnvironmentCallback } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ThemeMode } from '../logic/Model';

/**
 * 全局主题管理：把用户偏好（跟随系统/浅色/深色）落到 ApplicationContext.setColorMode，
 * 资源限定词（resources/base 与 resources/dark 的 color.json）随之自动刷新全 UI。
 *
 * 与设计文档 5.2 对应：所有颜色都走 `$r('app.color.*')`，组件里不写死色值，
 * 因此切换深色只需要一次 setColorMode。
 */
export class ThemeManager {
  private static appContext: common.ApplicationContext | null = null;
  private static mainWindow: window.Window | null = null;
  private static effectiveDark: boolean | null = null;

  static init(appContext: common.ApplicationContext, mainWindow: window.Window | null): void {
    ThemeManager.appContext = appContext;
    ThemeManager.mainWindow = mainWindow;
    try {
      const envCallback: EnvironmentCallback = {
        onConfigurationUpdated: (config: Configuration) => {
          hilog.info(0x0001, 'PureScanTheme', 'config colorMode=%{public}d', config.colorMode ?? -1);
          ThemeManager.onEffectiveModeChanged(config);
        },
        onMemoryLevel: () => {
        }
      };
      appContext.on('environment', envCallback);
    } catch (_e) {
      // Non-fatal
    }
  }

  static applyMode(mode: ThemeMode): void {
    const colorMode = mode === 'light'
      ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      : mode === 'dark'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    try {
      ThemeManager.appContext?.setColorMode(colorMode);
    } catch (_e) {
      // Non-fatal
    }
    if (mode === 'light') {
      ThemeManager.effectiveDark = false;
      ThemeManager.applyChrome(false);
    } else if (mode === 'dark') {
      ThemeManager.effectiveDark = true;
      ThemeManager.applyChrome(true);
    } else {
      ThemeManager.effectiveDark = null;
      ThemeManager.restoreChrome();
    }
  }

  private static onEffectiveModeChanged(config: Configuration): void {
    if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      ThemeManager.effectiveDark = true;
      ThemeManager.applyChrome(true);
    } else if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      ThemeManager.effectiveDark = false;
      ThemeManager.applyChrome(false);
    } else {
      ThemeManager.restoreChrome();
    }
  }

  /** 按当前生效主题恢复窗口与系统栏。 */
  static restoreChrome(): void {
    ThemeManager.applyChrome(ThemeManager.resolveDark());
  }

  private static resolveDark(): boolean {
    if (ThemeManager.effectiveDark !== null) return ThemeManager.effectiveDark;
    const rm = ThemeManager.appContext?.resourceManager;
    if (rm) {
      try {
        const argb = rm.getColorSync($r('app.color.bg_primary'));
        return ThemeManager.toHex(argb) !== '#F4F4F5';
      } catch (_e) {
        // fall through
      }
    }
    return false;
  }

  private static applyChrome(dark: boolean): void {
    const win = ThemeManager.mainWindow;
    if (!win) return;
    const bg = dark ? '#09090B' : '#F4F4F5';
    const fg = dark ? '#FAFAFA' : '#09090B';
    try {
      win.setWindowBackgroundColor(bg);
      win.setWindowSystemBarProperties({
        statusBarColor: bg,
        statusBarContentColor: fg,
        navigationBarColor: bg,
        navigationBarContentColor: fg
      }).catch(() => {});
    } catch (_e) {
      // Non-fatal
    }
  }

  /** 扫描画布沉浸：窗口与系统栏钉成深色，退出后恢复。 */
  static setScanImmersive(active: boolean): void {
    const win = ThemeManager.mainWindow;
    if (!win) return;
    try {
      if (active) {
        win.setWindowBackgroundColor('#0E0E11');
        win.setWindowSystemBarProperties({
          statusBarColor: '#0E0E11',
          statusBarContentColor: '#FAFAFA',
          navigationBarColor: '#0E0E11',
          navigationBarContentColor: '#FAFAFA'
        }).catch(() => {});
        return;
      }
      ThemeManager.restoreChrome();
    } catch (_e) {
      // Non-fatal
    }
  }

  /** 保险箱防截屏 / 多任务模糊。 */
  static async setPrivacyMode(enabled: boolean): Promise<void> {
    const win = ThemeManager.mainWindow;
    if (!win) return;
    try {
      await win.setWindowPrivacyMode(enabled);
    } catch (_e) {
      // 部分设备 / PC 窗口不支持隐私模式，静默降级
    }
  }

  private static toHex(argb: number): string {
    return '#' + (argb & 0xFFFFFF).toString(16).padStart(6, '0').toUpperCase();
  }
}
