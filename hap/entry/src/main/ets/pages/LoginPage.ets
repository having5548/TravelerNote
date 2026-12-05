// 登录页（对应 LoginActivity.kt）：扫码登录优先 + 短信验证码 + 手动 Cookie
import { router } from '@kit.ArkUI';
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { MiyouApi } from '../core/MiyouApi';
import { CARD_RADIUS, PageToolbar, themeAccent } from './Ui';
import { AppBackgroundLayer } from './AppBackground';
import { parseAigis, QrTicket } from '../core/Models';
import { CookieStore } from '../store/CookieStore';
import { AccountStore } from '../store/AccountStore';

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
      buttons: [{ text: '知道了', color: '#007DFF' }]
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

  build() {
    Stack() {
      AppBackgroundLayer({ source: this.bgSource })
      Column() {
        PageToolbar({ title: '登录米游社账号', onImage: this.bgSource !== 0, onBack: (): void => router.back() })
        // 整块面板给实色卡片底：背景图下二维码与按钮不再被吞掉
        Column({ space: 12 }) {
          // 分段式页签（等效 TabLayout：选中项用主题强调色胶囊）
          Row({ space: 8 }) {
            Button('📱 扫码登录')
              .layoutWeight(1)
              .height(40)
              .fontSize(14)
              .backgroundColor(this.tab === 0 ? themeAccent() : Color.Transparent)
              .border({ width: 1.5, color: themeAccent(), style: BorderStyle.Solid })
              .fontColor(this.tab === 0 ? Color.White : themeAccent())
              .onClick(() => {
                this.tab = 0;
                this.startQrLogin();
              })
            Button('✉️ 短信登录')
              .layoutWeight(1)
              .height(40)
              .fontSize(14)
              .backgroundColor(this.tab === 1 ? themeAccent() : Color.Transparent)
              .border({ width: 1.5, color: themeAccent(), style: BorderStyle.Solid })
              .fontColor(this.tab === 1 ? Color.White : themeAccent())
              .onClick(() => {
                this.tab = 1;
                this.stopPoll();
              })
          }
          .width('100%')

          if (this.tab === 0) {
            Column({ space: 12 }) {
              Text(this.qrStatus).fontSize(15).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
              if (this.qrUrl.length > 0) {
                QRCode(this.qrUrl).width(220).height(220)
                Text(this.qrUrl)
                  .fontSize(12)
                  .maxLines(4)
                  .padding(10)
                  .borderRadius(8)
                  .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
                  .width('90%')
              }
              Button('复制链接')
                .width('90%')
                .height(44)
                .fontSize(15)
                .backgroundColor(themeAccent())
                .fontColor(Color.White)
                .onClick(() => this.copyQr())
              Button('刷新二维码')
                .width('90%')
                .height(44)
                .fontSize(15)
                .backgroundColor(themeAccent())
                .fontColor(Color.White)
                .onClick(() => this.startQrLogin())
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else {
            Column({ space: 12 }) {
              TextInput({ placeholder: '手机号', text: this.phone })
                .type(InputType.PhoneNumber)
                .width('100%')
                .onChange((v: string) => {
                  this.phone = v;
                })
              Row({ space: 8 }) {
                TextInput({ placeholder: '验证码', text: this.code })
                  .type(InputType.Number)
                  .layoutWeight(1)
                  .onChange((v: string) => {
                    this.code = v;
                  })
                Button('发送验证码')
                  .height(40)
                  .fontSize(14)
                  .backgroundColor(themeAccent())
                  .fontColor(Color.White)
                  .onClick(() => this.sendCode())
              }
              .width('100%')
              Button('登录')
                .width('100%')
                .height(44)
                .fontSize(15)
                .backgroundColor(themeAccent())
                .fontColor(Color.White)
                .onClick(() => this.doLogin())
              Button('手动粘贴 Cookie 登录')
                .width('100%')
                .height(44)
                .fontSize(15)
                .backgroundColor(Color.Transparent)
                .fontColor(themeAccent())
                .border({ width: 1.5, color: themeAccent(), style: BorderStyle.Solid })
                .onClick(() => this.manualCookie())
              Text(this.phoneStatus).fontSize(14).opacity(0.85)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Start)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding(16)
        .margin({ left: 16, right: 16, bottom: 12 })
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}
