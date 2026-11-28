import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { preferences } from '@kit.ArkData';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { ThemeManager } from '../common/ThemeManager';
import { ThemeMode } from '../logic/Model';
import { AppStore } from '../services/AppStore';

const DOMAIN = 0x0001;

/** preferences 里持久化的设置快照（只取首帧需要读的字段）。 */
interface PersistedSettings {
  themeMode?: ThemeMode;
}

/**
 * 应用入口。
 *
 * 负责四件事：
 *  1. 首帧前同步读主题，避免「先白后黑」；
 *  2. 把窗口尺寸 / 安全区 / 断点同步给 AppStore（三栏工作台靠它切换）；
 *  3. 接住外部唤起：桌面快捷方式 / 服务卡片（menuCode）、文件管理器「用净扫打开」PDF/图片（want.uri）；
 *  4. 前后台切换时按应用锁设置自动锁定保险箱。
 */
export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private store: AppStore = AppStore.getInstance();

  private readSavedTheme(): ThemeMode {
    try {
      const prefs = preferences.getPreferencesSync(this.context, { name: AppConstants.PREFS_NAME });
      const raw = prefs.getSync('settings_json', '') as string;
      if (raw && raw.length > 2) {
        const parsed = JSON.parse(raw) as PersistedSettings;
        if (parsed.themeMode === 'light' || parsed.themeMode === 'dark' || parsed.themeMode === 'system') {
          return parsed.themeMode;
        }
      }
    } catch (_e) {
      // 首次启动或读失败：跟随系统
    }
    return 'system';
  }

  /** 解析外部唤起参数，暂存到 store，等首屏就绪后由 Index 消费。 */
  private intake(want: Want): void {
    try {
      const params = want.parameters;
      if (params) {
        const code = params['menuCode'];
        if (typeof code === 'string' && code.length > 0) {
          this.store.setPendingMenuCode(code);
        }
      }
      if (want.uri && want.uri.length > 0) {
        this.store.setPendingExternalUri(want.uri);
        hilog.info(DOMAIN, 'PureScanAbility', 'external uri: %{public}s', want.uri);
      }
    } catch (e) {
      hilog.warn(DOMAIN, 'PureScanAbility', 'intake failed: %{public}s', JSON.stringify(e));
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.intake(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.intake(want);
  }

  private density(): number {
    try {
      const d = display.getDefaultDisplaySync();
      return d.densityPixels > 0 ? d.densityPixels : 2;
    } catch (_e) {
      return 2;
    }
  }

  private updateLayout(win: window.Window): void {
    try {
      const density = this.density();
      const rect = win.getWindowProperties().windowRect;
      let top = 0;
      let bottom = 0;
      try {
        top = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height / density;
      } catch (_e) {
        // PC 窗口没有状态栏
      }
      try {
        bottom = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height / density;
      } catch (_e) {
        // 三键导航由系统处理
      }
      this.store.updateWindowLayout(rect.width / density, rect.height / density, top, bottom);
      hilog.debug(DOMAIN, 'PureScanAbility', 'layout %{public}d x %{public}d vp, safe top=%{public}s bottom=%{public}s',
        this.store.windowWidthVp, this.store.windowHeightVp, `${top}`, `${bottom}`);
    } catch (e) {
      hilog.warn(DOMAIN, 'PureScanAbility', 'updateLayout failed: %{public}s', JSON.stringify(e));
    }
  }

  /** 2in1 / 平板给窗口最小尺寸，避免被拖到手机宽度以下破版。 */
  private applyWindowLimits(win: window.Window): void {
    const type: string = deviceInfo.deviceType;
    if (type !== '2in1' && type !== 'tablet') return;
    try {
      const density = this.density();
      win.setWindowLimits({
        minWidth: Math.round(360 * density),
        minHeight: Math.round(520 * density)
      }).catch(() => {});
    } catch (_e) {
      // Non-fatal
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    try {
      ThemeManager.init(this.context.getApplicationContext(), windowStage.getMainWindowSync());
    } catch (_e) {
      // Non-fatal
    }
    // 首帧前定主题
    ThemeManager.applyMode(this.readSavedTheme());

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'PureScanAbility', 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'PureScanAbility', 'content loaded');
      try {
        const win = windowStage.getMainWindowSync();
        this.mainWindow = win;
        ThemeManager.init(this.context.getApplicationContext(), win);
        this.applyWindowLimits(win);
        this.updateLayout(win);
        win.on('windowSizeChange', () => {
          this.updateLayout(win);
        });
        win.on('avoidAreaChange', () => {
          this.updateLayout(win);
        });
      } catch (e) {
        hilog.warn(DOMAIN, 'PureScanAbility', 'window hooks failed: %{public}s', JSON.stringify(e));
      }
      // 数据初始化与首屏并行：Index 会在 initialized 前显示品牌加载态
      this.store.init(this.context).then(() => {
        hilog.info(DOMAIN, 'PureScanAbility', 'store initialized');
      }).catch((e: Error) => {
        hilog.error(DOMAIN, 'PureScanAbility', 'store init failed: %{public}s', e.message);
      });
    });
  }

  onForeground(): void {
    // 回到前台：如果后台期间没有上锁，保险箱保持解锁；应用锁超时策略由 onBackground 处理
  }

  onBackground(): void {
    this.store.lockVaultOnBackground();
  }

  onWindowStageDestroy(): void {
    this.mainWindow = null;
  }
}
