// 登录页（对应 LoginActivity.kt）：扫码登录优先 + 短信验证码 + 手动 Cookie
import { router } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { MiyouApi } from '../core/MiyouApi';
import {
  CheckMark,
  FormCaption,
  PageShell,
  PageToolbar,
  PrimaryButton,
  SandCard,
  SectionHead,
  TextAction
} from './Ui';
import { AppBackgroundLayer } from './AppBackground';
import { parseAigis, QrTicket } from '../core/Models';
import { CookieStore } from '../store/CookieStore';
import { AccountStore } from '../store/AccountStore';
import {
  CARD_PAD,
  F_BODY,
  F_CAPTION,
  F_FIELD,
  F_OPTION_DESC,
  F_OPTION_TITLE,
  F_ROW_SUB,
  RADIUS_FIELD,
  W_SEMIBOLD,
  accent,
  avoidBottom,
  bodyText,
  ink,
  paper,
  paperScrim,
  secondary,
  tertiary,
  well
} from './Theme';

interface LoginParams {
  addAccount?: boolean;
}


interface QrStatus {
  status: string;
  stoken: string;
  mid: string;
  stuid: string;
}

@Entry
@Component
struct LoginPage {
  @State tab: number = 0;
  @State qrStatus: string = '正在获取二维码…';
  @State qrUrl: string = '';
  @State phone: string = '';
  @State code: string = '';
  @State phoneStatus: string = '';
  @State captchaWaiting: boolean = false;
  @StorageProp('captcha_validate') @Watch('onCaptchaResult') captchaValidate: string = '';
  @StorageProp('bg_source') bgSource: number = 0;
  private ticket: QrTicket | null = null;
  private pollTimer: number = -1;
  private actionType: string = '';
  private aigisValue: string = '';
  private addAccount: boolean = false;
  private waitingResolve: ((v: string) => void) | null = null;

  aboutToAppear(): void {
    const params = router.getParams() as LoginParams | null;
    if (params !== null && params !== undefined) {
      this.addAccount = params.addAccount === true;
    }
    this.startQrLogin();
  }

  onPageHide(): void {
    this.stopPoll();
  }

  onCaptchaResult(): void {
    if (!this.captchaWaiting) {
      return;
    }
    this.captchaWaiting = false;
    const v: string = this.captchaValidate;
    const cb = this.waitingResolve;
    this.waitingResolve = null;
    if (cb !== null) {
      cb(v);
    }
  }

  private waitForCaptcha(): Promise<string> {
    this.captchaWaiting = true;
    AppStorage.setOrCreate('captcha_validate', '');
    return new Promise<string>((resolve) => {
      this.waitingResolve = resolve;
      router.pushUrl({ url: 'pages/CaptchaPage' });
    });
  }

  stopPoll(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  async startQrLogin(): Promise<void> {
    this.stopPoll();
    this.qrStatus = '正在获取二维码…';
    try {
      const deviceId: string = CookieStore.deviceId();
      const deviceFp: string = CookieStore.deviceFp();
      const t = await MiyouApi.createQrLogin(deviceId, deviceFp, CookieStore.deviceName(), CookieStore.deviceModel());
      if (t === null || t.url.length === 0 || t.ticket.length === 0) {
        this.qrStatus = '网络错误，请重试';
        return;
      }
      this.ticket = t;
      this.qrUrl = t.url;
      this.qrStatus = '请使用米游社 App 扫码登录（复制链接到其他设备打开也可）';
      const deadline: number = Date.now() + 120000;
      let last: string = '';
      this.pollTimer = setInterval(async () => {
        if (this.ticket === null || Date.now() > deadline) {
          this.stopPoll();
          this.qrStatus = '二维码已过期，请重新进入本页';
          return;
        }
        try {
          const st = await MiyouApi.queryQrLogin(this.ticket.ticket, deviceId, deviceFp,
            CookieStore.deviceName(), CookieStore.deviceModel());
          if (st !== null && st.status !== last) {
            last = st.status;
            if (st.status === 'Scanned') {
              this.qrStatus = '已扫码，请在手机上确认';
            } else if (st.status === 'Confirmed') {
              this.stopPoll();
              this.qrStatus = '登录成功';
              if (st.stoken.length > 0 && st.mid.length > 0) {
                await this.onLoginTokens(st.stoken, st.mid, st.stuid);
              }
            }
          }
        } catch (e) {
        }
      }, 1500);
    } catch (e) {
      this.qrStatus = '网络错误，请重试';
    }
  }

  copyQr(): void {
    try {
      const data = pasteboard.getSystemPasteboard();
      data.setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.qrUrl));
      promptAction.showToast({ message: '链接已复制' });
    } catch (e) {
    }
  }

  async resolveAigis(aigisRaw: string): Promise<string | null> {
    const info = parseAigis(aigisRaw);
    if (info === null) {
      return null;
    }
    const validate: string = await this.waitForCaptcha();
    if (validate.length === 0) {
      return null;
    }
    return info.sessionId + ';' + validate;
  }

  async sendCode(): Promise<void> {
    const p: string = this.phone.trim();
    if (!/^1\d{10}$/.test(p)) {
      this.phoneStatus = '手机号格式不正确';
      return;
    }
    this.phoneStatus = '发送中…';
    try {
      let resp = await MiyouApi.sendSmsCaptcha(p, this.aigisValue, CookieStore.deviceId(), CookieStore.deviceFp(),
        CookieStore.deviceName(), CookieStore.deviceModel());
      if (resp.sent === null && resp.aigis !== null && resp.aigis.length > 0) {
        const newAigis = await this.resolveAigis(resp.aigis);
        if (newAigis === null) {
          this.phoneStatus = '人机验证未完成';
          return;
        }
        this.aigisValue = newAigis;
        resp = await MiyouApi.sendSmsCaptcha(p, this.aigisValue, CookieStore.deviceId(), CookieStore.deviceFp(),
          CookieStore.deviceName(), CookieStore.deviceModel());
      }
      if (resp.sent !== null) {
        this.actionType = resp.sent.actionType;
        this.phoneStatus = '验证码已发送';
      } else {
        this.phoneStatus = '验证码发送失败';
      }
    } catch (e) {
      this.phoneStatus = '网络错误';
    }
  }

  async doLogin(): Promise<void> {
    const p: string = this.phone.trim();
    const c: string = this.code.trim();
    if (!/^1\d{10}$/.test(p) || c.length === 0 || this.actionType.length === 0) {
      this.phoneStatus = '手机号或验证码不正确';
      return;
    }
    this.phoneStatus = '登录中…';
    try {
      let resp = await MiyouApi.loginBySmsCaptcha(p, c, this.actionType, this.aigisValue, CookieStore.deviceId(),
        CookieStore.deviceFp(), CookieStore.deviceName(), CookieStore.deviceModel());
      if (resp.tokens === null && resp.aigis !== null && resp.aigis.length > 0) {
        const newAigis = await this.resolveAigis(resp.aigis);
        if (newAigis === null) {
          this.phoneStatus = '人机验证未完成';
          return;
        }
        this.aigisValue = newAigis;
        resp = await MiyouApi.loginBySmsCaptcha(p, c, this.actionType, this.aigisValue, CookieStore.deviceId(),
          CookieStore.deviceFp(), CookieStore.deviceName(), CookieStore.deviceModel());
      }
      if (resp.tokens !== null && resp.tokens.stoken.length > 0) {
        await this.onLoginTokens(resp.tokens.stoken, resp.tokens.mid, resp.tokens.stuid);
      } else {
        this.phoneStatus = '登录失败';
      }
    } catch (e) {
      this.phoneStatus = '网络错误';
    }
  }

  manualCookie(): void {
    // 简化：弹出输入框填写原始 Cookie 字符串
    promptAction.showDialog({
      title: '手动 Cookie：请使用「设置 → 添加账号」流程或联系开发者补充输入入口',
      buttons: [{ text: '知道了', color: accent() }]
    }).catch(() => {
    });
  }

  async onLoginTokens(stoken: string, mid: string, stuid: string): Promise<void> {
    try {
      if (this.addAccount) {
        AccountStore.createActive();
      }
      CookieStore.saveLoginTokens(stoken, mid, stuid);
      await CookieStore.normalize();
    } catch (e) {
    }
    router.replaceUrl({ url: 'pages/Index' });
  }

  /* ---------------- 登录方式：Option Selector Card ---------------- */

  /** 两种登录方式各占一行：22vp 钴蓝图标 + semibold 标题 + 两行描述 + 选中行 18vp 钴蓝勾。 */
  @Builder
  modeCard() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Image($r('app.media.ic_open'))
          .width(22)
          .height(22)
          .fillColor(accent())
        Column({ space: 2 }) {
          Text('扫码登录')
            .fontSize(F_OPTION_TITLE)
            .fontWeight(W_SEMIBOLD)
            .fontColor(ink())
          Text('用米游社 App 扫描二维码，复制链接到其他设备打开也可')
            .fontSize(F_OPTION_DESC)
            .fontColor(secondary())
            .maxLines(2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // 选中行才出钴蓝勾；未选行留同宽空位，标题列对齐
        Row() {
          if (this.tab === 0) {
            CheckMark({ checked: true })
          }
        }
        .width(23)
        .height(23)
        .flexShrink(0)
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .onClick(() => {
        this.tab = 0;
        this.startQrLogin();
      })

      Row({ space: 12 }) {
        Image($r('app.media.ic_key'))
          .width(22)
          .height(22)
          .fillColor(accent())
        Column({ space: 2 }) {
          Text('短信登录')
            .fontSize(F_OPTION_TITLE)
            .fontWeight(W_SEMIBOLD)
            .fontColor(ink())
          Text('手机号 + 短信验证码，必要时先完成人机验证')
            .fontSize(F_OPTION_DESC)
            .fontColor(secondary())
            .maxLines(2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row() {
          if (this.tab === 1) {
            CheckMark({ checked: true })
          }
        }
        .width(23)
        .height(23)
        .flexShrink(0)
      }
      .width('100%')
      .constraintSize({ minHeight: 44 })
      .onClick(() => {
        this.tab = 1;
        this.stopPoll();
      })
    }
    .width('100%')
  }

  /** 扫码卡：状态文案 + 二维码 + 链接井 + 主操作（复制链接）/ 次操作（刷新二维码）。 */
  @Builder
  qrCard() {
    Column({ space: 12 }) {
      Text(this.qrStatus)
        .fontSize(F_BODY)
        .fontColor(bodyText())
        .textAlign(TextAlign.Center)
        .width('100%')
      if (this.qrUrl.length > 0) {
        QRCode(this.qrUrl)
          .width(220)
          .height(220)
        Text(this.qrUrl)
          .fontSize(F_CAPTION)
          .fontColor(secondary())
          .maxLines(4)
          .padding(CARD_PAD)
          .borderRadius(RADIUS_FIELD)
          .backgroundColor(well())
          .width('100%')
      }
      Row({ space: 12 }) {
        Row() {
          PrimaryButton({
            label: '复制链接',
            onTap: () => {
              this.copyQr();
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)

        TextAction({
          label: '刷新二维码',
          onTap: () => {
            this.startQrLogin();
          }
        })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  /** 短信卡：手机号 / 验证码输入（沙井底、11pt 圆角）+ 主操作（登录）+ 次操作（手动粘贴 Cookie）。 */
  @Builder
  smsCard() {
    Column({ space: 12 }) {
      TextInput({ placeholder: '手机号', text: this.phone })
        .type(InputType.PhoneNumber)
        .width('100%')
        .height(44)
        .fontSize(F_FIELD)
        .fontColor(ink())
        .placeholderColor(tertiary())
        .backgroundColor(well())
        .borderRadius(RADIUS_FIELD)
        .onChange((v: string) => {
          this.phone = v;
        })
      Row({ space: 8 }) {
        TextInput({ placeholder: '验证码', text: this.code })
          .type(InputType.Number)
          .layoutWeight(1)
          .height(44)
          .fontSize(F_FIELD)
          .fontColor(ink())
          .placeholderColor(tertiary())
          .backgroundColor(well())
          .borderRadius(RADIUS_FIELD)
          .onChange((v: string) => {
            this.code = v;
          })
        PrimaryButton({
          label: '发送验证码',
          onTap: () => {
            this.sendCode();
          }
        })
      }
      .width('100%')

      Row({ space: 12 }) {
        Row() {
          PrimaryButton({
            label: '登录',
            onTap: () => {
              this.doLogin();
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)

        TextAction({
          label: '手动粘贴 Cookie 登录',
          onTap: () => {
            this.manualCookie();
          }
        })
      }
      .width('100%')

      Text(this.phoneStatus)
        .fontSize(F_ROW_SUB)
        .fontColor(secondary())
        .width('100%')
    }
    .width('100%')
  }

  @Builder
  loginContent() {
    SectionHead({ title: '登录方式' })
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.modeCard();
    }

    if (this.tab === 0) {
      SectionHead({ title: '扫码登录' })
      SandCard({ onImage: this.bgSource !== 0 }) {
        this.qrCard();
      }
    } else {
      SectionHead({ title: '短信登录' })
      FormCaption({ text: '手机号与验证码' })
      SandCard({ onImage: this.bgSource !== 0 }) {
        this.smsCard();
      }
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
          PageToolbar({ title: '登录米游社账号', onImage: this.bgSource !== 0, onBack: (): void => router.back() })
        }
        .width('100%')
        .backgroundColor(this.bgSource !== 0 ? paperScrim() : paper())

        Column() {
          PageShell({ onImage: this.bgSource !== 0 }) {
            this.loginContent();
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
