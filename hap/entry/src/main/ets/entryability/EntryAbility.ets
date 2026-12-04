import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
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
