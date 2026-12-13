// 首次引导 / 免责声明（对应 OnboardingActivity.kt）：必须手打同意语才能继续；review 模式只读
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { SettingsStore } from '../store/SettingsStore';
import { FormCaption, PageShell, PageToolbar, PrimaryButton, SandCard, SectionHead, TextAction } from './Ui';
import {
  F_BODY,
  F_CAPTION,
  F_FIELD,
  F_OPTION_TITLE,
  RADIUS_FIELD,
  RADIUS_FULL,
  W_SEMIBOLD,
  accent,
  avoidBottom,
  bodyText,
  ink,
  paper,
  tertiary,
  well,
  withAlpha
} from './Theme';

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

  /** 条款卡：正文 16pt、暖灰正文色，行高按 body 1.45 留出呼吸。 */
  @Builder
  termsCard() {
    Text(DISCLAIMER)
      .fontSize(F_BODY)
      .lineHeight(23)
      .fontColor(bodyText())
      .width('100%')
  }

  /** 同意语输入区：表单小标题 + 需手打的同意语 + 沙井底输入框。 */
  @Builder
  agreeForm() {
    Column({ space: 10 }) {
      FormCaption({ text: '请手动输入以下文字以继续（无标点）：' })
      Text(AGREE_PHRASE)
        .fontSize(F_OPTION_TITLE)
        .fontWeight(W_SEMIBOLD)
        .fontColor(ink())
        .width('100%')
      // $$ 双向绑定：输入内容始终与 this.input 同步，避免输入法提交事件丢失
      TextInput({ placeholder: '在此输入同意语', text: this.input })
        .width('100%')
        .height(44)
        .fontSize(F_FIELD)
        .fontColor(ink())
        .placeholderColor(tertiary())
        .backgroundColor(well())
        .borderRadius(RADIUS_FIELD)
        .onChange((v: string) => {
          this.input = v;
          this.ok = this.isMatched(v);
        })
      if (this.input.length > 0 && !this.ok) {
        // 紧急提示不引入状态色：钴蓝字 + 钴蓝 10% 底
        Text('输入不一致，请逐字核对后重新输入')
          .fontSize(F_CAPTION)
          .fontColor(accent())
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(RADIUS_FULL)
          .backgroundColor(withAlpha(accent(), '1A'))
      }
    }
    .width('100%')
  }

  @Builder
  onboardingContent() {
    SectionHead({ title: '条款' })
    SandCard() {
      this.termsCard();
    }

    if (!this.review) {
      SectionHead({ title: '确认' })
      SandCard() {
        this.agreeForm();
      }

      Row({ space: 12 }) {
        Row() {
          PrimaryButton({
            label: '同意并继续',
            active: this.ok,
            onTap: () => {
              this.agree();
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)

        Row() {
          TextAction({
            label: '不同意并退出',
            onTap: () => {
              this.disagree();
            }
          })
        }
        .height(44)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .margin({ top: 14 })
    }

    Column()
      .width('100%')
      .height(avoidBottom())
  }

  build() {
    Column() {
      PageToolbar({
        title: this.review ? '免责声明' : '欢迎使用旅行者便签',
        showBack: this.review,
        onBack: (): void => router.back()
      })
      Column() {
        PageShell() {
          this.onboardingContent();
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(paper())
  }
}
