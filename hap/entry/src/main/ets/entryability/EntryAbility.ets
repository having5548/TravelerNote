import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { CookieStore } from '../store/CookieStore';
import { AccountStore } from '../store/AccountStore';
import { SettingsStore } from '../store/SettingsStore';
import { GachaStore } from '../store/GachaStore';
import { BackgroundEngine } from '../store/BackgroundEngine';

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
    // 恢复外观设置：暗夜模式在启动时生效，主题色发布到 AppStorage 供各页面取用
    try {
      const s = SettingsStore.shared();
      if (s !== null) {
        const night = s.getNightMode();
        const ctx = this.context.getApplicationContext();
        if (night === 1) {
          ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
        } else if (night === 2) {
          ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
        } else {
          ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
        }
        AppStorage.setOrCreate('theme_accent', s.getThemeAccent());
      }
    } catch (e) {
      hilog.error(0x0000, TAG, 'restore appearance failed: ' + JSON.stringify(e));
    }
  }

  onDestroy(): void {
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(0x0000, TAG, 'loadContent failed: ' + JSON.stringify(err));
        return;
      }
    });
  }

  onWindowStageDestroy(): void {
  }

  onForeground(): void {
  }

  onBackground(): void {
  }
}
