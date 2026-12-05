// 设置页（对应 Android SettingsActivity + activity_settings.xml）：
// 账户卡 / 主题颜色 / 暗夜模式 / 软件背景 / 验证 / 清除缓存 / 免责声明 / 版本号
import { router } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { bundleManager } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { AccountStore, AccountRefresher } from '../store/AccountStore';
import { CookieStore } from '../store/CookieStore';
import { SettingsStore } from '../store/SettingsStore';
import { AppBackgroundLayer } from './AppBackground';
import { PageToolbar, themeAccent, avoidBottom } from './Ui';

/** 主题强调色板：Blue/Teal/Purple/Rose/Orange/Green（与 Android 六套色板对应）。 */
const ACCENT_COLORS: Array<string> = ['#5B6CF0', '#00897B', '#8E24AA', '#E91E63', '#F57C00', '#43A047'];

@Entry
@Component
struct SettingsPage {
  @State version: string = '';
  @State accountIds: string[] = [];
  @State activeId: string = '';
  @State cacheSizeText: string = '';
  @State accent: number = SettingsStore.ACCENT_AUTO;
  @State nightMode: number = 0;
  @State bgSource: number = 0;
  @State seamlessCaptcha: boolean = false;
  @State refreshingText: string = '刷新凭证';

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
    this.renderAccounts();
    this.renderCacheSize();
  }

  settings(): SettingsStore | null {
    return SettingsStore.shared();
  }

  renderAccounts(): void {
    try {
      this.accountIds = AccountStore.ids();
      this.activeId = AccountStore.activeId() ?? '';
    } catch (e) {
      this.accountIds = [];
    }
  }

  accountLabel(id: string): string {
    try {
      const label: string = AccountStore.label(id);
      return label.length > 0 ? label : id;
    } catch (e) {
      return id;
    }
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
  }

  setSeamless(v: boolean): void {
    const s = this.settings();
    if (s !== null) {
      s.setSeamlessCaptcha(v);
    }
    this.seamlessCaptcha = v;
  }

  async refreshCredentials(): Promise<void> {
    this.refreshingText = '刷新中…';
    try {
      const ctx = getContext(this).getApplicationContext() as common.Context;
      const count = await AccountRefresher.refreshAll(ctx);
      promptAction.showToast({ message: '已刷新 ' + count + ' 个账号的凭证' });
    } catch (e) {
      promptAction.showToast({ message: '刷新失败' });
    } finally {
      this.refreshingText = '刷新凭证';
    }
    this.renderAccounts();
  }

  logout(): void {
    try {
      CookieStore.clear();
      promptAction.showToast({ message: '当前账号凭证已清除' });
      this.renderAccounts();
    } catch (e) {
    }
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

  @Builder
  section(title: string) {
    Text(title).fontSize(16).fontWeight(FontWeight.Bold)
      .width('100%').margin({ top: 6 })
  }

  @Builder
  pickRow(label: string, selected: boolean, onTap: () => void) {
    Text(label)
      .fontSize(13)
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(16)
      .backgroundColor(selected ? themeAccent() : $r('sys.color.ohos_id_color_card_bg'))
      .fontColor(selected ? Color.White : undefined)
      .maxLines(1)
      .onClick(() => onTap())
  }

  build() {
    Stack() {
      AppBackgroundLayer({ source: this.bgSource })
      Column() {
        PageToolbar({ title: '设置', onBack: (): void => router.back() })

        Scroll() {
          Column({ space: 10 }) {
            // 账户卡
            Column({ space: 8 }) {
              this.section('账户')
              Text('当前账号：' + (this.activeId.length > 0 ? this.accountLabel(this.activeId) : '未登录') +
                (CookieStore.roleUid() !== null ? '（UID ' + CookieStore.roleUid() + '）' : ''))
                .fontSize(14).opacity(0.8)
              Row({ space: 8 }) {
                Button(this.refreshingText).fontSize(13).onClick(() => this.refreshCredentials())
                Button('添加账号').fontSize(13).onClick(() => {
                  router.pushUrl({ url: 'pages/LoginPage', params: { addAccount: true } });
                })
                Button('退出登录').fontSize(13).backgroundColor($r('sys.color.ohos_id_color_card_bg'))
                  .fontColor(Color.Gray).onClick(() => this.logout())
              }
              ForEach(this.accountIds, (id: string) => {
                Row() {
                  Text((id === this.activeId ? '✓ ' : '') + this.accountLabel(id))
                    .fontSize(14)
                    .layoutWeight(1)
                  Text(id === this.activeId ? '当前账号' : '切换')
                    .fontSize(13)
                    .opacity(0.7)
                    .onClick(() => {
                      try {
                        AccountStore.setActive(id);
                        this.renderAccounts();
                      } catch (e) {
                      }
                    })
                }
                .width('100%')
                .padding(8)
              }, (id: string) => id)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor($r('sys.color.ohos_id_color_card_bg'))

            // 外观卡
            Column({ space: 10 }) {
              this.section('外观')
              Text('主题颜色').fontSize(14).opacity(0.8)
              Row({ space: 12 }) {
                // 跟随系统
                Column({ space: 2 }) {
                  Text('A')
                    .fontSize(13)
                    .textAlign(TextAlign.Center)
                    .width(28).height(28)
                    .borderRadius(14)
                    .backgroundColor(this.accent === SettingsStore.ACCENT_AUTO ? '#999999' : '#CCCCCC')
                    .border({ width: this.accent === SettingsStore.ACCENT_AUTO ? 2 : 0, color: this.accentColor() })
                    .fontColor(this.accent === SettingsStore.ACCENT_AUTO ? Color.White : undefined)
                    .onClick(() => this.setAccent(SettingsStore.ACCENT_AUTO))
                  Text('自动').fontSize(10).opacity(0.6)
                }
                ForEach(ACCENT_COLORS, (c: string, i: number) => {
                  Column({ space: 2 }) {
                    Circle()
                      .width(28).height(28)
                      .fill(c)
                      .stroke(this.accent === i ? Color.White : c)
                      .strokeWidth(this.accent === i ? 2 : 0)
                      .onClick(() => this.setAccent(i))
                    Text(' ').fontSize(10)
                  }
                }, (c: string) => c)
              }
              Row({ space: 8 }) {
                Text('暗夜模式').fontSize(14).opacity(0.8).width(84)
                ForEach([0, 1, 2], (nv: number) => {
                  Text(['跟随系统', '浅色', '深色'][nv])
                    .fontSize(13)
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(16)
                    .backgroundColor(this.nightMode === nv ? themeAccent() : $r('sys.color.ohos_id_color_card_bg'))
                    .fontColor(this.nightMode === nv ? Color.White : undefined)
                    .onClick((): void => this.setNightMode(nv))
                }, (nv: number) => 'night' + nv + '-' + (this.nightMode === nv ? '1' : '0'))
              }
              .width('100%')
              Row({ space: 8 }) {
                Text('软件背景').fontSize(14).opacity(0.8).width(84)
                ForEach([0, 1, 2], (bv: number) => {
                  Text(['无', '每日随机图', '必应每日图'][bv])
                    .fontSize(13)
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(16)
                    .backgroundColor(this.bgSource === bv ? themeAccent() : $r('sys.color.ohos_id_color_card_bg'))
                    .fontColor(this.bgSource === bv ? Color.White : undefined)
                    .onClick((): void => this.setBgSource(bv))
                }, (bv: number) => 'bg' + bv + '-' + (this.bgSource === bv ? '1' : '0'))
              }
              .width('100%')
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor($r('sys.color.ohos_id_color_card_bg'))

            // 验证卡
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('无感验证').fontSize(15)
                Text('开启后优先尝试无感人机验证（未配置打码接口时回退网页验证）')
                  .fontSize(12).opacity(0.6)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              // $$ 双向绑定：视觉状态以 @State 为唯一事实源，点击立即切换
              Toggle({ type: ToggleType.Switch, isOn: $$this.seamlessCaptcha })
                .selectedColor(themeAccent())
                .onChange((on: boolean) => this.setSeamless(on))
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor($r('sys.color.ohos_id_color_card_bg'))

            // 清除缓存
            Row() {
              Text('清除缓存').fontSize(15).layoutWeight(1)
              Text(this.cacheSizeText).fontSize(13).opacity(0.7)
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
            .onClick(() => this.clearCache())

            // 关于
            Column({ space: 6 }) {
              Text('关于').fontSize(16).fontWeight(FontWeight.Bold)
              Text('旅行者便签 · 鸿蒙版').fontSize(14)
              Text('版本 ' + (this.version.length > 0 ? this.version : '未知')).fontSize(13).opacity(0.7)
              Text('本应用为第三方非官方工具，与米哈游无隶属关系。').fontSize(12).opacity(0.6)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
          }
          .width('94%')
          .padding({ bottom: 16 + avoidBottom() })
          .constraintSize({ minHeight: '100%' })
        }
        .scrollBar(BarState.Auto)
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}