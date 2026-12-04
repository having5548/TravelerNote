// 设置页（对应 SettingsActivity.kt）：账户管理/免责声明入口/清除缓存/关于卡/GitHub/版本号
import { router } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { bundleManager } from '@kit.AbilityKit';
import fs from '@ohos.file.fs';
import { AccountStore } from '../store/AccountStore';
import { CookieStore } from '../store/CookieStore';

@Entry
@Component
struct SettingsPage {
  @State version: string = '';
  @State accountIds: string[] = [];
  @State activeId: string = '';
  @State cacheSizeText: string = '';

  aboutToAppear(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.version = info.versionName;
    } catch (e) {
      this.version = '';
    }
    this.renderAccounts();
    this.renderCacheSize();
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

  openGitHub(): void {
    try {
      (getContext(this) as common.UIAbilityContext).openLink('https://github.com/having5548');
    } catch (e) {
    }
  }

  logout(): void {
    try {
      CookieStore.clear();
      promptAction.showToast({ message: '当前账号凭证已清除' });
      this.renderAccounts();
    } catch (e) {
    }
  }

  @Builder
  row(title: string, value: string, action: () => void) {
    Row() {
      Text(title).fontSize(15).layoutWeight(1)
      Text(value).fontSize(13).opacity(0.7)
    }
    .width('100%')
    .padding(14)
    .borderRadius(12)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
    .onClick(() => action())
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        Text('设置').fontSize(22).fontWeight(FontWeight.Bold).layoutWeight(1)
        Button('返回').onClick(() => router.back())
      }
      .width('94%')
      .padding({ top: 12, bottom: 8 })
      Scroll() {
        Column({ space: 12 }) {
          Column({ space: 8 }) {
            Text('账户管理').fontSize(16).fontWeight(FontWeight.Bold)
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
            })
            Row({ space: 8 }) {
              Button('添加账号').onClick(() => {
                router.pushUrl({ url: 'pages/LoginPage', params: { addAccount: true } });
              })
              Button('退出登录').backgroundColor('#888888').onClick(() => this.logout())
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(14)
          .borderRadius(12)
          .backgroundColor($r('sys.color.ohos_id_color_card_bg'))

          this.row('免责声明（查看）', '', () => {
            router.pushUrl({ url: 'pages/OnboardingPage', params: { review: true } });
          })
          this.row('清除缓存', this.cacheSizeText, () => this.clearCache())
          this.row('GitHub', 'having5548', () => this.openGitHub())

          Column({ space: 6 }) {
            Text('关于').fontSize(16).fontWeight(FontWeight.Bold)
            Text('旅行者便签 · 鸿蒙版').fontSize(14)
            Text('版本 ' + (this.version.length > 0 ? this.version : '未知')).fontSize(13).opacity(0.7)
            Text('本应用为第三方非官方工具，与米哈游无隶属关系。').fontSize(12).opacity(0.6)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(14)
          .borderRadius(12)
          .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
        }
        .width('94%')
        .constraintSize({ minHeight: '100%' })
      }
      .scrollBar(BarState.Auto)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }
}
