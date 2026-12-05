// 首次引导 / 免责声明（对应 OnboardingActivity.kt）：必须手打同意语才能继续；review 模式只读
import { router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { SettingsStore } from '../store/SettingsStore';
import { PageToolbar } from './Ui';

const AGREE_PHRASE = '我同意上述条款';

const DISCLAIMER =
  '免责声明与隐私政策\n\n' +
  '一、本应用为第三方非官方工具，与米哈游（miHoYo / HoYoverse）没有任何隶属或合作关系。\n' +
  '二、本应用的部分功能需要您提供自己的米游社账号登录凭证（Cookie / stoken）。这些凭证仅保存在本机本地存储中，仅用于访问米游社官方接口完成签到、查询便签、祈愿记录等您本人账号的数据，不会上传到任何第三方服务器。\n' +
  '三、您应自行承担使用本应用的一切风险。若因使用本应用导致账号被处罚、凭证失效或数据异常，开发者不承担任何责任。请自行评估账号安全风险。\n' +
  '四、本应用不收集、不上传任何个人隐私数据；网络请求仅发生在您的设备与米哈游 / 哔哩哔哩官方服务器之间。\n' +
  '五、本应用源码遵循 GPL-3.0-or-later 协议开源，仅供学习交流使用。\n' +
  '六、若您不同意上述条款，请立即停止使用并卸载本应用。';

interface ReviewParams {
  review?: boolean;
}

@Entry
@Component
struct OnboardingPage {
  @State input: string = '';
  @State ok: boolean = false;
  @State review: boolean = false;

  aboutToAppear(): void {
    const params = (router.getParams() ?? null) as ReviewParams | null;
    if (params !== null) {
      this.review = params.review === true;
    }
  }

  isMatched(s: string): boolean {
    const strip = (x: string): string => x.replace(/[\s\u3000]+/g, '');
    return strip(s) === strip(AGREE_PHRASE);
  }

  agree(): void {
    if (!this.ok) {
      return;
    }
    SettingsStore.onboardingDone = true;
    router.replaceUrl({ url: 'pages/Index' });
  }

  disagree(): void {
    (getContext(this) as common.UIAbilityContext).terminateSelf();
  }

  build() {
    Column() {
      PageToolbar({
        title: this.review ? '免责声明' : '欢迎使用旅行者便签',
        showBack: this.review,
        onBack: (): void => router.back()
      })
      Scroll() {
        Text(DISCLAIMER)
          .fontSize(14)
          .lineHeight(22)
          .padding(14)
          .width('94%')
      }
      .scrollBar(BarState.Auto)
      .layoutWeight(1)
      if (!this.review) {
        Column({ space: 10 }) {
          Text('请手动输入以下文字以继续（无标点）：').fontSize(14)
          Text(AGREE_PHRASE).fontSize(14).fontWeight(FontWeight.Medium)
          // $$ 双向绑定：输入内容始终与 this.input 同步，避免输入法提交事件丢失
          TextInput({ placeholder: '在此输入同意语', text: this.input })
            .width('94%')
            .onChange((v: string) => {
              this.input = v;
              this.ok = this.isMatched(v);
            })
          if (this.input.length > 0 && !this.ok) {
            Text('输入不一致，请逐字核对后重新输入').fontSize(13).fontColor(Color.Red)
          }
          Row({ space: 12 }) {
            Button('不同意并退出')
              .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
              .fontColor(Color.Gray)
              .onClick(() => this.disagree())
            Button('同意并继续')
              .enabled(this.ok)
              .onClick(() => this.agree())
          }
        }
        .padding({ bottom: 20 })
        .width('100%')
      } else {
        // 只读查看模式：顶部工具栏已带返回箭头
      }
    }
    .width('100%')
    .height('100%')
  }
}
