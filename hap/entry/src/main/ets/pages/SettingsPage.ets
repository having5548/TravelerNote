// 设置页（对应 Android SettingsActivity + activity_settings.xml）：
// 主题颜色 / 暗夜模式 / 软件背景 / 验证 / 清除缓存 / 免责声明 / 版本号（账户卡已移至「更多」页）
import { router } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { bundleManager } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { SettingsStore } from '../store/SettingsStore';
import { AppBackgroundLayer } from './AppBackground';
import { CheckMark, ListRow, PageShell, PageToolbar, SandCard, SectionHead } from './Ui';
import {
  F_CARD_TITLE,
  F_CHART_LABEL,
  F_OPTION_DESC,
  F_OPTION_TITLE,
  F_ROW_SUB,
  ON_ACCENT,
  W_BOLD,
  W_SEMIBOLD,
  accent,
  avoidBottom,
  ink,
  paper,
  paperScrim,
  secondary
} from './Theme';

/** 主题强调色板：Blue/Teal/Purple/Rose/Orange/Green（与 Android 六套色板对应）。 */
const ACCENT_COLORS: Array<string> = ['#5B6CF0', '#00897B', '#8E24AA', '#E91E63', '#F57C00', '#43A047'];

/** 色板名称（仅用于展示，索引与 ACCENT_COLORS 一一对应）。 */
const ACCENT_NAMES: Array<string> = ['蓝', '青', '紫', '玫', '橙', '绿'];

/** 暗夜模式选项（索引即 night_mode 取值：0=跟随系统 1=浅色 2=深色）。 */
const NIGHT_TITLES: Array<string> = ['跟随系统', '浅色', '深色'];
const NIGHT_DESCS: Array<string> = [
  '按系统外观自动切换浅色或深色',
  '始终使用亚麻纸色的浅色外观',
  '始终使用深色外观'
];

/** 软件背景选项（索引即 bg_source 取值：0=无 1=每日随机图 2=必应每日图）。 */
const BG_TITLES: Array<string> = ['无', '每日随机图', '必应每日图'];
const BG_DESCS: Array<string> = [
  '只铺纸色，不显示任何背景图',
  '每次打开随机换一张背景图',
  '使用必应每日一图作为背景'
];

@Entry
@Component
struct SettingsPage {
  @State version: string = '';
  @State cacheSizeText: string = '';
  @State accent: number = SettingsStore.ACCENT_AUTO;
  @State nightMode: number = 0;
  @State bgSource: number = 0;
  @State seamlessCaptcha: boolean = false;

  aboutToAppear(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.version = info.versionName;
    } catch (e) {
      this.version = '';
    }
    const s = SettingsStore.shared();
    if (s !== null) {
      const st: SettingsStore = s as SettingsStore;
      this.accent = st.getThemeAccent();
      this.nightMode = st.getNightMode();
      hilog.info(0xC0DE, 'Night', 'load pref=%{public}d', this.nightMode);
      this.bgSource = st.getBackgroundSource();
      this.seamlessCaptcha = st.getSeamlessCaptcha();
    }
    this.renderCacheSize();
  }

  settings(): SettingsStore | null {
    return SettingsStore.shared();
  }

  setAccent(v: number): void {
    const s = this.settings();
    if (s !== null) {
      s.setThemeAccent(v);
    }
    this.accent = v;
    AppStorage.setOrCreate('theme_accent', v);
  }

  /** 当前主题强调色（ACCENT_AUTO 回落 Blue）。 */
  accentColor(): string {
    return SettingsStore.accentColor(this.accent);
  }

  setNightMode(v: number): void {
    const s = this.settings();
    if (s !== null) {
      s.setNightMode(v);
    }
    this.nightMode = v;
    try {
      const ctx = getContext(this).getApplicationContext() as common.ApplicationContext;
      hilog.info(0xC0DE, 'Night', 'set v=%{public}d', v);
      if (v === 1) {
        ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else if (v === 2) {
        ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else {
        ctx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (e) {
      hilog.error(0xC0DE, 'Night', 'setColorMode failed: ' + JSON.stringify(e));
    }
  }

  setBgSource(v: number): void {
    const s = this.settings();
    if (s !== null) {
      s.setBackgroundSource(v);
    }
    this.bgSource = v;
    AppStorage.setOrCreate('bg_source', v);
  }

  setSeamless(v: boolean): void {
    const s = this.settings();
    if (s !== null) {
      s.setSeamlessCaptcha(v);
    }
    this.seamlessCaptcha = v;
  }

  cacheDirs(): string[] {
    const cacheDir: string = getContext(this).cacheDir;
    return [cacheDir + '/img', cacheDir + '/last_crash.txt'];
  }

  cacheSize(): number {
    let total = 0;
    try {
      for (const d of this.cacheDirs()) {
        const st = fs.statSync(d);
        if (st.isDirectory()) {
          const names = fs.listFileSync(d);
          for (const n of names) {
            try {
              total = total + fs.statSync(d + '/' + n).size;
            } catch (e) {
            }
          }
        } else {
          total = total + st.size;
        }
      }
    } catch (e) {
    }
    return total;
  }

  humanSize(bytes: number): string {
    if (bytes >= 1048576) {
      return (bytes / 1048576).toFixed(1) + ' MB';
    }
    if (bytes >= 1024) {
      return (bytes / 1024).toFixed(1) + ' KB';
    }
    return bytes + ' B';
  }

  renderCacheSize(): void {
    this.cacheSizeText = this.humanSize(this.cacheSize());
  }

  clearCache(): void {
    try {
      for (const d of this.cacheDirs()) {
        const st = fs.statSync(d);
        if (st.isDirectory()) {
          const names = fs.listFileSync(d);
          for (const n of names) {
            try {
              fs.unlinkSync(d + '/' + n);
            } catch (e) {
            }
          }
        } else {
          fs.unlinkSync(d);
        }
      }
    } catch (e) {
    }
    this.renderCacheSize();
    promptAction.showToast({ message: '缓存已清除' });
  }

  /* ---------------- 外观：主题色 / 暗夜模式 / 软件背景 ---------------- */

  /**
   * 主题色卡：色板一行（44vp 热区），当前色打白勾。
   * 注意：@Builder 按值传参不参与差分刷新，所以这里只传固定索引，
   * 是否选中一律在 builder 体内直接读 this.accent。
   */
  @Builder
  accentCard() {
    Column({ space: 12 }) {
      Text('主题颜色')
        .fontSize(F_OPTION_TITLE)
        .fontWeight(W_SEMIBOLD)
        .fontColor(ink())
        .width('100%')
      Text('跟随系统，或从六套色板里选一个作为可点元素的强调色')
        .fontSize(F_OPTION_DESC)
        .fontColor(secondary())
        .maxLines(2)
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        // 跟随系统：圆内显示当前生效的强调色
        Column({ space: 4 }) {
          Stack() {
            Circle()
              .width(28)
              .height(28)
              .fill(this.accentColor())
            if (this.accent === SettingsStore.ACCENT_AUTO) {
              Text('✓')
                .fontSize(14)
                .fontWeight(W_BOLD)
                .fontColor(ON_ACCENT)
            }
          }
          .width(44)
          .height(44)

          Text('自动')
            .fontSize(F_CHART_LABEL)
            .fontColor(this.accent === SettingsStore.ACCENT_AUTO ? ink() : secondary())
        }
        .margin({ right: 12, bottom: 8 })
        .onClick(() => this.setAccent(SettingsStore.ACCENT_AUTO))

        ForEach(ACCENT_COLORS, (c: string, i: number) => {
          Column({ space: 4 }) {
            Stack() {
              Circle()
                .width(28)
                .height(28)
                .fill(c)
              if (this.accent === i) {
                Text('✓')
                  .fontSize(14)
                  .fontWeight(W_BOLD)
                  .fontColor(ON_ACCENT)
              }
            }
            .width(44)
            .height(44)

            Text(ACCENT_NAMES[i])
              .fontSize(F_CHART_LABEL)
              .fontColor(this.accent === i ? ink() : secondary())
          }
          .margin({ right: 12, bottom: 8 })
          .onClick(() => this.setAccent(i))
        }, (c: string, i: number) => c + '-' + i + (this.accent === i ? '-on' : '-off'))
      }
      .width('100%')
    }
    .width('100%')
  }

  /**
   * 暗夜模式选项行：22vp 钴蓝图标 + semibold 标题 + 两行描述 + 选中行钴蓝勾。
   * 只传固定索引，选中态在 builder 体内读 this.nightMode。
   */
  @Builder
  nightRow(idx: number) {
    Row({ space: 12 }) {
      Image($r('app.media.ic_calendar'))
        .width(22)
        .height(22)
        .fillColor(accent())
      Column({ space: 2 }) {
        Text(NIGHT_TITLES[idx])
          .fontSize(F_OPTION_TITLE)
          .fontWeight(W_SEMIBOLD)
          .fontColor(ink())
        Text(NIGHT_DESCS[idx])
          .fontSize(F_OPTION_DESC)
          .fontColor(secondary())
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row() {
        if (this.nightMode === idx) {
          CheckMark({ checked: true })
        }
      }
      .width(23)
      .height(23)
      .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
    .onClick((): void => this.setNightMode(idx))
  }

  @Builder
  nightCard() {
    Column({ space: 10 }) {
      Text('暗夜模式')
        .fontSize(F_OPTION_TITLE)
        .fontWeight(W_SEMIBOLD)
        .fontColor(ink())
        .width('100%')
      ForEach([0, 1, 2], (nv: number) => {
        this.nightRow(nv)
      }, (nv: number) => 'night' + nv + '-' + (this.nightMode === nv ? '1' : '0'))
    }
    .width('100%')
  }

  /** 软件背景选项行：同上，只传固定索引，选中态在体内读 this.bgSource。 */
  @Builder
  bgRow(idx: number) {
    Row({ space: 12 }) {
      Image($r('app.media.ic_import'))
        .width(22)
        .height(22)
        .fillColor(accent())
      Column({ space: 2 }) {
        Text(BG_TITLES[idx])
          .fontSize(F_OPTION_TITLE)
          .fontWeight(W_SEMIBOLD)
          .fontColor(ink())
        Text(BG_DESCS[idx])
          .fontSize(F_OPTION_DESC)
          .fontColor(secondary())
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row() {
        if (this.bgSource === idx) {
          CheckMark({ checked: true })
        }
      }
      .width(23)
      .height(23)
      .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
    .onClick((): void => this.setBgSource(idx))
  }

  @Builder
  bgCard() {
    Column({ space: 10 }) {
      Text('软件背景')
        .fontSize(F_OPTION_TITLE)
        .fontWeight(W_SEMIBOLD)
        .fontColor(ink())
        .width('100%')
      ForEach([0, 1, 2], (bv: number) => {
        this.bgRow(bv)
      }, (bv: number) => 'bg' + bv + '-' + (this.bgSource === bv ? '1' : '0'))
    }
    .width('100%')
  }

  /* ---------------- 验证 / 存储 / 关于 ---------------- */

  /** 无感验证行：保留 $$ 双向绑定，视觉状态以 @State 为唯一事实源，点击立即切换。 */
  @Builder
  verifyCard() {
    Row({ space: 12 }) {
      Image($r('app.media.ic_task'))
        .width(22)
        .height(22)
        .fillColor(accent())
      Column({ space: 2 }) {
        Text('无感验证')
          .fontSize(F_OPTION_TITLE)
          .fontWeight(W_SEMIBOLD)
          .fontColor(ink())
        Text('开启后优先尝试无感人机验证（未配置打码接口时回退网页验证）')
          .fontSize(F_OPTION_DESC)
          .fontColor(secondary())
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: $$this.seamlessCaptcha })
        .selectedColor(accent())
        .onChange((on: boolean) => this.setSeamless(on))
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
  }

  @Builder
  storageCard() {
    ListRow({
      icon: $r('app.media.ic_sync'),
      label: '清除缓存',
      sub: '',
      trailing: this.cacheSizeText,
      strongTrailing: true,
      showChevron: false,
      onTap: () => {
        this.clearCache();
      }
    })
  }

  @Builder
  aboutCard() {
    Column({ space: 6 }) {
      Text('旅行者便签 · 鸿蒙版')
        .fontSize(F_CARD_TITLE)
        .fontWeight(W_SEMIBOLD)
        .fontColor(ink())
        .width('100%')
      Text('版本 ' + (this.version.length > 0 ? this.version : '未知'))
        .fontSize(F_ROW_SUB)
        .fontColor(secondary())
        .width('100%')
      Text('本应用为第三方非官方工具，与米哈游无隶属关系。')
        .fontSize(F_ROW_SUB)
        .fontColor(secondary())
        .width('100%')
    }
    .width('100%')
  }

  @Builder
  settingsContent() {
    SectionHead({ title: '外观' })
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.accentCard();
    }
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.nightCard();
    }
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.bgCard();
    }

    SectionHead({ title: '验证' })
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.verifyCard();
    }

    SectionHead({ title: '存储' })
    SandCard({ onImage: this.bgSource !== 0, padded: false }) {
      this.storageCard();
    }

    SectionHead({ title: '关于' })
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.aboutCard();
    }

    Column()
      .width('100%')
      .height(avoidBottom())
  }

  build() {
    Stack() {
      AppBackgroundLayer({ source: this.bgSource })
      Column() {
        Row() {
          PageToolbar({ title: '设置', onImage: this.bgSource !== 0, onBack: (): void => router.back() })
        }
        .width('100%')
        .backgroundColor(this.bgSource !== 0 ? paperScrim() : paper())

        Column() {
          PageShell({ onImage: this.bgSource !== 0 }) {
            this.settingsContent();
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}
