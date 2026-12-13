import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window, display } from '@kit.ArkUI';
import { ConfigurationConstant, Configuration } from '@kit.AbilityKit';
import { CookieStore } from '../store/CookieStore';
import { AccountStore } from '../store/AccountStore';
import { SettingsStore } from '../store/SettingsStore';
import { GachaStore } from '../store/GachaStore';
import { BackgroundEngine } from '../store/BackgroundEngine';
import { publishDark } from '../pages/Theme';

const TAG = 'TravelerNote';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'onCreate');
    // 各 store 的静态注入（对应 Android 端各 store 的 context 构造）
    try {
      CookieStore.initialize(this.context);
      AccountStore.initialize(this.context);
      SettingsStore.initialize(this.context);
      GachaStore.initialize(this.context);
      BackgroundEngine.initialize(this.context);
    } catch (e) {
      hilog.error(0x0000, TAG, 'store init failed: ' + JSON.stringify(e));
    }
    try {
      const s = SettingsStore.shared();
      if (s !== null) {
        AppStorage.setOrCreate('theme_accent', s.getThemeAccent());
      }
      // 明暗态发布给 UI 层（主题强调色与资源限定词共用）
      const night0: number = s === null ? 0 : s.getNightMode();
      publishDark(night0, this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (e) {
    }
  }

  onDestroy(): void {
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // 暗夜模式必须在窗口就绪后应用；onCreate 阶段调用会被忽略导致与设置页显示不一致
    try {
      const s = SettingsStore.shared();
      const ctx = this.context.getApplicationContext();
      const night = s === null ? 0 : s.getNightMode();
      hilog.info(0x0000, TAG, 'restore night=%{public}d', night);
      if (night === 1) {
        ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else if (night === 2) {
        ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else {
        ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
      publishDark(night, this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (e) {
      hilog.error(0x0000, TAG, 'restore appearance failed: ' + JSON.stringify(e));
    }
    windowStage.loadContent('pages/Index', async (err) => {
      if (err.code) {
        hilog.error(0x0000, TAG, 'loadContent failed: ' + JSON.stringify(err));
        return;
      }
      // 沉浸式：内容延伸到状态栏与导航条，安全区尺寸交给页面自行避让
      try {
        const win = await windowStage.getMainWindow();
        await win.setWindowLayoutFullScreen(true);
        // getWindowAvoidArea 返回像素，padding 用 vp，必须除以屏幕密度换算
        const density = display.getDefaultDisplaySync().densityPixels;
        const top = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height / density;
        const bottom = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height / density;
        AppStorage.setOrCreate('avoid_top', top);
        AppStorage.setOrCreate('avoid_bottom', bottom);
        hilog.info(0x0000, TAG, 'avoid top=%{public}f bottom=%{public}f density=%{public}f', top, bottom, density);
      } catch (e) {
        hilog.error(0x0000, TAG, 'immersive failed: ' + JSON.stringify(e));
      }
    });
  }

  onWindowStageDestroy(): void {
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    try {
      const s = SettingsStore.shared();
      const night: number = s === null ? 0 : s.getNightMode();
      publishDark(night, newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (e) {
    }
  }

  onForeground(): void {
  }

  onBackground(): void {
  }
}
