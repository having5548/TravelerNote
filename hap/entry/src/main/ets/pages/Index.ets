// 首页（对应 Android MainActivity + activity_main.xml）：
// 底部四页签：首页 / 我的角色 / 游戏资讯 / 更多；账号管理卡在「更多」。
import { router, promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AccountStore, AccountRefresher } from '../store/AccountStore';
import { DeviceFp } from '../core/DeviceFp.ets';
import { MiyouApi } from '../core/MiyouApi';
import { CookieStore } from '../store/CookieStore';
import { CharactersPage } from './CharactersPage';
import { NewsPage } from './NewsPage';
import { AppBackgroundLayer } from './AppBackground';
import { SettingsStore } from '../store/SettingsStore';
import { CaptchaSolver } from '../core/CaptchaSolver';
import { CARD_PADDING, CARD_RADIUS, CARD_TITLE_SIZE, TITLE_SIZE, avoidBottom, avoidTop, themeAccent } from './Ui';

/** 树脂/宝钱回满时间：与 Android resinFullText 同口径（绝对时刻 + 相对剩余）。 */
function resinFullText(seconds: number): string {
  if (seconds <= 0) {
    return '　已回满';
  }
  const full: Date = new Date(Date.now() + seconds * 1000);
  const hh: string = full.getHours() < 10 ? '0' + full.getHours() : '' + full.getHours();
  const mm: string = full.getMinutes() < 10 ? '0' + full.getMinutes() : '' + full.getMinutes();
  const h: number = Math.floor(seconds / 3600);
  const m: number = Math.floor((seconds % 3600) / 60);
  const human: string = h > 0 ? h + '小时' + m + '分' : m + '分钟';
  return '　回满于 ' + hh + ':' + mm + '（约' + human + '后）';
}

@Entry
@Component
struct Index {
  @State currentIndex: number = 0;
  @State signText: string = '点击刷新查询今日签到状态';
  @State communityText: string = '社区签到状态：加载中…';
  @State communitySigned: boolean | null = null;
  @State coinText: string = '米游币：--';
  @State resinText: string = '树脂：--';
  @State resinCoinText: string = '洞天宝钱：--';
  @State expedText: string = '派遣：--';
  @State dailyText: string = '委托：--';
  @State calendarText: string = '旅行日历：--';
  @State signToday: boolean = false;
  @State signedDays: number = 0;
  @State refreshText: string = '刷新';
  @State bgSource: number = 0;
  @State accountIds: string[] = [];
  @State activeId: string = '';
  @State refreshingText: string = '刷新凭证';

  aboutToAppear(): void {
    // 首启未同意免责声明时，强制先进入引导页（同意后写标记再回首页）
    if (!SettingsStore.onboardingDone) {
      router.replaceUrl({ url: 'pages/OnboardingPage' });
      return;
    }
    this.bgSource = SettingsStore.shared() === null ? 0 : (SettingsStore.shared() as SettingsStore).getBackgroundSource();
    this.renderAccounts();
    this.refreshHome();
  }

  onPageShow(): void {
    // 从设置页返回时让背景来源实时生效
    this.bgSource = SettingsStore.shared() === null ? 0 : (SettingsStore.shared() as SettingsStore).getBackgroundSource();
    this.renderAccounts();
  }

  async refreshHome(): Promise<void> {
    this.refreshText = '刷新中…';
    try {
      // cookie_token 有效期短，先静默续期（2 小时节流），再查数据
      try {
        await DeviceFp.ensure(CookieStore.shared());
        await CookieStore.shared().ensureFreshTokens();
      } catch (e) {
      }
      const deviceId: string = CookieStore.deviceId();
      const deviceFp: string = CookieStore.deviceFp();

      // 角色：先 stoken 通道，再 cookie 通道
      let uid: string = CookieStore.roleUid() ?? '';
      let region: string = CookieStore.roleRegion() ?? '';
      try {
        const stokenCookie: string = CookieStore.stokenCookieStr();
        if (stokenCookie.length > 0) {
          const byStoken = await MiyouApi.fetchRolesByStokenResult(stokenCookie, deviceId, deviceFp);
          if (byStoken.roles.length > 0) {
            uid = byStoken.roles[0].uid;
            region = byStoken.roles[0].region;
          }
        }
        if (uid.length === 0) {
          const byCookie = await MiyouApi.fetchRolesResult(CookieStore.fullCookie(), deviceId);
          if (byCookie.roles.length > 0) {
            uid = byCookie.roles[0].uid;
            region = byCookie.roles[0].region;
          }
        }
        if (uid.length > 0) {
          CookieStore.saveRole(uid, region, '');
        }
      } catch (e) {
      }

      // 游戏签到状态
      const lunaCookie: string = CookieStore.lunaCookieFor(uid, region);
      try {
        const info = await MiyouApi.fetchLunaInfo(lunaCookie, deviceId, uid, region);
        if (info.message.length > 0) {
          this.signText = '状态查询失败：' + info.message;
        } else if (info.isSign) {
          this.signToday = true;
          this.signedDays = info.totalSignDay;
          this.signText = '今日已签到（连续 ' + info.totalSignDay + ' 天）';
        } else if (info.firstBind) {
          this.signText = '需先在游戏内手动签到一次';
        } else {
          this.signToday = false;
          this.signedDays = info.totalSignDay;
          this.signText = '今日尚未签到，本月已签 ' + info.totalSignDay + ' 天';
        }
      } catch (e) {
        this.signText = '签到状态查询失败';
      }

      // 社区签到：只读状态 + 手动签到按钮（社区签到只允许手动触发）
      try {
        const signed: boolean | null = await MiyouApi.fetchBbsSignedToday(CookieStore.fullCookie());
        this.communitySigned = signed;
        this.communityText = signed === null ? '状态未知' : (signed ? '今日已签' : '今日未签');
      } catch (e) {
        this.communitySigned = null;
        this.communityText = '获取失败';
      }

      // 米游币
      try {
        const m = await MiyouApi.fetchBbsMissions(CookieStore.fullCookie(), deviceId);
        this.coinText = m === null ? '米游币：未知' :
          ('米游币：今日 ' + m.todayGot + ' / ' + m.todayCanGet + '（总 ' + m.totalPoints + '）');
      } catch (e) {
        this.coinText = '米游币：获取失败';
      }

      // 实时便签：树脂 / 洞天宝钱 / 派遣 / 委托
      try {
        const stokenCookie: string = CookieStore.stokenCookieStr();
        const resp = await MiyouApi.fetchWidgetResin(CookieStore.stokenCookieStr(), deviceId, deviceFp);
        if (resp.note !== null) {
          this.resinText = '原粹树脂 ' + resp.note.currentResin + ' / ' + resp.note.maxResin +
            resinFullText(resp.note.resinRecoveryTime);
          this.resinCoinText = '洞天宝钱 ' + resp.note.currentHomeCoin + ' / ' + resp.note.maxHomeCoin;
          const exps = resp.note.expeditions;
          if (exps.length > 0) {
            const done = exps.filter((e) => e.status === 'Ongoing' ? false : true).length;
            this.expedText = '派遣：' + done + ' / ' + exps.length + ' 已完成';
          } else {
            this.expedText = '派遣：暂无数据';
          }
          this.dailyText = '委托：' + resp.note.finishedTaskNum + ' / ' + resp.note.totalTaskNum;
        } else {
          this.resinText = '树脂：未获取（需 stoken 登录）';
        }
      } catch (e) {
        this.resinText = '树脂：获取失败';
      }

      // 旅行日历（与 Android 同口径：本月签到进度 + 今日可领奖励），不是活动日历
      try {
        const home = await MiyouApi.fetchLunaHome(lunaCookie, deviceId);
        const awards = home.awards;
        const index: number = this.signToday ? Math.max(0, this.signedDays - 1) : this.signedDays;
        const today = index < awards.length ? awards[index] : null;
        if (today === null) {
          this.calendarText = awards.length === 0
            ? '旅行日历：暂未获取到本月签到奖励'
            : ('旅行日历：本月已签 ' + this.signedDays + ' 天');
        } else {
          this.calendarText = '旅行日历：本月已签 ' + this.signedDays + ' 天 · ' +
            (this.signToday ? '今日已领 ' : '今日可领 ') + today.name + ' ×' + today.cnt;
        }
      } catch (e) {
        this.calendarText = '旅行日历：获取失败';
      }
    } finally {
      this.refreshText = '刷新';
    }
  }

  /** 社区签到：仅由用户在首页手动点击触发，绝不自动调用。 */
  async signCommunity(): Promise<void> {
    try {
      let r = await MiyouApi.signIn(CookieStore.fullCookie(), CookieStore.deviceId(), CookieStore.deviceFp());
      if (r.needCaptcha) {
        const challenge = await this.resolveCommunityCaptcha();
        if (challenge !== null && challenge.length > 0) {
          r = await MiyouApi.signInWithChallenge(CookieStore.fullCookie(),
            CookieStore.deviceId(), CookieStore.deviceFp(), challenge);
        }
      }
      if (r.ok && !r.alreadySigned) {
        this.communitySigned = true;
        this.communityText = '手动签到成功';
      } else if (r.alreadySigned) {
        this.communitySigned = true;
        this.communityText = '今日已签';
      } else {
        // 统一成单前缀：剥掉 API 可能自带的前缀，空消息给兜底文案
        let msg: string = (r.message === undefined || r.message === null) ? '' : r.message;
        for (const prefix of ['手动签到失败：', '签到失败：', '签到失败:', '打卡失败：']) {
          while (msg.indexOf(prefix) === 0) {
            msg = msg.substring(prefix.length);
          }
        }
        if (msg.length === 0) {
          msg = '请稍后重试';
        }
        this.communityText = '签到失败：' + msg;
      }
    } catch (e) {
      this.communityText = '手动签到失败：网络错误';
    }
  }

  /**
   * 社区签到 1034 的极验流程：无感打码优先，拿不到弹网页手验；
   * 结果交给 verifyVerification 换 x-rpc-challenge，换不到退回极验 challenge。
   */
  async resolveCommunityCaptcha(): Promise<string> {
    const cookie = CookieStore.fullCookie();
    const deviceId = CookieStore.deviceId();
    const deviceFp = CookieStore.deviceFp();
    const gc = await MiyouApi.createVerification(cookie, deviceId, deviceFp);
    if (gc === null || gc.gt.length === 0) {
      return '';
    }
    // 1) 无感打码（配置了打码服务才可用）
    let validate = '';
    let geetestChallenge = gc.challenge;
    let seccode = '';
    try {
      const settings = SettingsStore.shared() as SettingsStore;
      const solved = await CaptchaSolver.solve(settings, gc.gt, gc.challenge);
      if (solved !== null) {
        geetestChallenge = solved.challenge;
        validate = solved.validate;
        seccode = solved.validate + '|jordan';
      }
    } catch (e) {
    }
    // 2) 网页手动验证
    if (validate.length === 0) {
      AppStorage.setOrCreate('captcha_validate', '');
      router.pushUrl({
        url: 'pages/CaptchaPage',
        params: { gt: gc.gt, challenge: gc.challenge, riskType: '', sessionId: '' }
      });
      // 等待 CaptchaPage 回传（最长 5 分钟）
      let waited = 0;
      while (waited < 300000) {
        await new Promise<void>(res => setTimeout(res, 500));
        waited += 500;
        const v = AppStorage.get<string>('captcha_validate');
        if (v !== undefined && v.length > 0) {
          validate = v;
          break;
        }
        // 用户从验证页返回且无结果 → 放弃
        if (waited >= 3000 && v === '' ) {
          break;
        }
      }
      if (validate.length === 0) {
        return '';
      }
      try {
        const obj = JSON.parse(validate) as Record<string, string>;
        geetestChallenge = obj['challenge'] !== undefined ? obj['challenge'] : geetestChallenge;
        validate = obj['validate'] !== undefined ? obj['validate'] : '';
        seccode = obj['seccode'] !== undefined ? obj['seccode'] : (validate + '|jordan');
      } catch (e) {
        return '';
      }
    }
    const pass = await MiyouApi.verifyVerification(cookie, deviceId, deviceFp,
      geetestChallenge, validate, seccode);
    return pass !== null && pass.challenge.length > 0 ? pass.challenge : geetestChallenge;
  }

  renderAccounts(): void {
    try {
      this.accountIds = AccountStore.ids();
      this.activeId = AccountStore.activeId() ?? '';
    } catch (e) {
      this.accountIds = [];
      this.activeId = '';
    }
  }

  /** 账号摘要：标签已含 UID 时不重复追加。 */
  activeSummary(): string {
    if (this.activeId.length === 0) {
      return '当前账号：未登录';
    }
    const label: string = this.accountLabel(this.activeId);
    const uid = CookieStore.roleUid();
    if (uid === null || label.indexOf(uid) >= 0) {
      return '当前账号：' + label;
    }
    return '当前账号：' + label + '（UID ' + uid + '）';
  }

  accountLabel(id: string): string {
    try {
      const label: string = AccountStore.label(id);
      return label.length > 0 ? label : id;
    } catch (e) {
      return id;
    }
  }

  switchAccount(id: string): void {
    try {
      AccountStore.setActive(id);
      this.renderAccounts();
      promptAction.showToast({ message: '已切换到 ' + this.accountLabel(id) });
      this.refreshHome();
    } catch (e) {
    }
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

  openPage(name: string): void {
    if (name === 'gacha') {
      router.pushUrl({ url: 'pages/GachaPage' });
    } else if (name === 'login') {
      router.pushUrl({ url: 'pages/LoginPage' });
    } else if (name === 'settings') {
      router.pushUrl({ url: 'pages/SettingsPage' });
    } else if (name === 'review') {
      router.pushUrl({ url: 'pages/OnboardingPage', params: { review: true } });
    }
  }



  @Builder
  card2(title: string, body1: string, body2: string) {
    Column({ space: 6 }) {
      Text(title).fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold)
        .width('100%')
      Text(body1).fontSize(14).opacity(0.85)
      Text(body2).fontSize(14).opacity(0.85)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(CARD_PADDING)
    .borderRadius(CARD_RADIUS)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
  }

  @Builder
  card(title: string, body: string, badge: string) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(title).fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold).layoutWeight(1)
        if (badge.length > 0) {
          Text(badge)
            .fontSize(11)
            .fontColor(themeAccent())
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .borderRadius(10)
            .border({ width: 1, color: themeAccent() })
        }
      }
      .width('100%')
      Text(body).fontSize(14).opacity(0.85)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(CARD_PADDING)
    .borderRadius(CARD_RADIUS)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
  }

  @Builder
  homeTab() {
    Scroll() {
      Column({ space: 12 }) {
        // 游戏签到卡（含「自动」徽章：定时签到由后台调度承担；顶栏已有刷新/签到按钮）
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Text('游戏签到').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold).layoutWeight(1)
            Text('自动')
              .fontSize(11)
              .fontColor(themeAccent())
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .borderRadius(10)
              .border({ width: 1, color: themeAccent() })
            // 刷新小图标按钮（原顶栏「刷新」移入卡片标题行）
            Text(this.refreshText === '刷新' ? '↻' : '…')
              .fontSize(18)
              .width(32)
              .flexShrink(0)
              .height(32)
              .textAlign(TextAlign.Center)
              .opacity(0.8)
              .onClick(() => this.refreshHome())
          }
          .width('100%')
          Text(this.signText).fontSize(14).opacity(0.85)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(CARD_PADDING)
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))

        // 社区签到行：只展示状态 + 手动签到按钮（绝不自动调用）
        Row({ space: 8 }) {
          Text('社区签到').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold)
          Text(this.communityText)
            .fontSize(13)
            .opacity(0.7)
            .layoutWeight(1)
            .textAlign(TextAlign.End)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 8, right: 8 })
          Button('手动签到').fontSize(12).height(32).onClick(() => this.signCommunity())
        }
        .width('100%')
        .padding(CARD_PADDING)
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))

        // 米游币行
        Column({ space: 6 }) {
          Text('米游币').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold)
          Text(this.coinText).fontSize(14).opacity(0.85)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(CARD_PADDING)
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
        // 实时便签（树脂 / 洞天宝钱 / 派遣 / 委托 同卡）
        Column({ space: 6 }) {
          Text('实时便签').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold)
          Text(this.resinText + '　' + this.resinCoinText).fontSize(14).opacity(0.85)
          Text(this.expedText + '　' + this.dailyText).fontSize(14).opacity(0.85)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(CARD_PADDING)
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
        // 旅行日历摘要
        Column({ space: 6 }) {
          Text('旅行日历').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold)
          Text(this.calendarText).fontSize(14).opacity(0.85)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(CARD_PADDING)
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
      }
      .width('92%')
      .constraintSize({ minHeight: '100%' })
    }
    .scrollBar(BarState.Auto)
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  menuRow(label: string, onTap: () => void) {
    Row() {
      Text(label).fontSize(CARD_TITLE_SIZE).layoutWeight(1)
      Text('›').fontSize(18).opacity(0.5)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 14, bottom: 14 })
    .onClick(() => onTap())
  }

  @Builder
  moreTab() {
    Scroll() {
      Column({ space: 12 }) {
        Text('更多').fontSize(TITLE_SIZE).fontWeight(FontWeight.Bold)
          .width('100%')
          .padding({ top: 12, bottom: 4 })
        // 账号管理卡（原设置内的账户面板 + 登录/添加账号合并，双栏）
        Column({ space: 10 }) {
          Row() {
            Text('账号管理').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold).layoutWeight(1)
            Text(this.refreshingText).fontSize(13).fontColor(themeAccent())
              .padding({ left: 8, right: 8 })
              .onClick(() => this.refreshCredentials())
          }
          .width('100%')
          Text(this.activeSummary())
            .fontSize(13).opacity(0.75).width('100%')
          // 双栏：左半已有账号，右半新增登录
          Row({ space: 10 }) {
            Column({ space: 8 }) {
              ForEach(this.accountIds, (id: string) => {
                Row({ space: 6 }) {
                  Text((id === this.activeId ? '✓ ' : '') + this.accountLabel(id))
                    .fontSize(13)
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(id === this.activeId ? '当前' : '切换')
                    .fontSize(11)
                    .opacity(0.7)
                    .flexShrink(0)
                    .onClick(() => {
                      if (id !== this.activeId) {
                        this.switchAccount(id);
                      }
                    })
                }
                .width('100%')
                .padding({ left: 10, right: 10, top: 9, bottom: 9 })
                .borderRadius(10)
                .backgroundColor(id === this.activeId ? '#1AFFFFFF' : '#0DFFFFFF')
              }, (id: string) => id + (id === this.activeId ? '_on' : '_off'))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Column({ space: 8 }) {
              Button('添加账号').fontSize(13).width('100%')
                .onClick(() => this.openPage('login'))
              Button('退出登录').fontSize(13).width('100%')
                .backgroundColor(Color.Transparent)
                .fontColor('#B3261E')
                .border({ width: 1, color: '#40B3261E' })
                .onClick(() => this.logout())
            }
            .width('38%')
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(CARD_PADDING)
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))

        // 菜单卡
        Column() {
          this.menuRow('祈愿分析', (): void => this.openPage('gacha'))
          this.menuRow('设置', (): void => this.openPage('settings'))
          this.menuRow('免责声明（查看）', (): void => this.openPage('review'))
        }
        .width('100%')
        .padding(8)
        .borderRadius(CARD_RADIUS)
        .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
      }
      .padding({ left: 16, right: 16 })
      .constraintSize({ minHeight: '100%' })
    }
    .scrollBar(BarState.Auto)
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  tabItem(icon: Resource, label: string, idx: number) {
    Column({ space: 2 }) {
      Image(icon).width(24).height(24)
        .fillColor(this.bgSource !== 0 ? (this.currentIndex === idx ? '#FF8AB4F8' : Color.White) : (this.currentIndex === idx ? themeAccent() : '#99000000'))
      Text(label).fontSize(11)
        .fontColor(this.bgSource !== 0 ? (this.currentIndex === idx ? '#FF8AB4F8' : Color.White) : (this.currentIndex === idx ? themeAccent() : undefined))
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 + avoidBottom() })
  }

  build() {
    Stack() {
      // 软件背景（设置里选择后生效：0 无 / 1 每日随机 / 2 必应每日一图）
      AppBackgroundLayer({ source: this.bgSource })

      Column() {
        Row({ space: 12 }) {
          Text('旅行者便签')
            .fontSize(TITLE_SIZE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.bgSource === 0 ? undefined : Color.White)
            .shadow(this.bgSource === 0 ? undefined : { radius: 4, color: '#80000000', offsetX: 0, offsetY: 1 })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12 + avoidTop(), bottom: 4 })
        .backgroundColor(this.bgSource === 0 ? $r('sys.color.ohos_id_color_sub_background') : Color.Transparent)

        Tabs({ barPosition: BarPosition.End, index: this.currentIndex }) {
          TabContent() {
            this.homeTab()
          }
                    .tabBar(this.tabItem($r('app.media.ic_home'), '首页', 0))
          TabContent() {
            CharactersPage({ active: this.currentIndex === 1 })
          }
                    .tabBar(this.tabItem($r('app.media.ic_characters'), '我的角色', 1))
          TabContent() {
            NewsPage({ active: this.currentIndex === 2 })
          }
                    .tabBar(this.tabItem($r('app.media.ic_news'), '游戏资讯', 2))
          TabContent() {
            this.moreTab()
          }
                    .tabBar(this.tabItem($r('app.media.ic_more'), '更多', 3))
        }
        .onChange((index: number) => {
          this.currentIndex = index;
        })
        .barBackgroundColor(this.bgSource === 0 ? undefined : '#AA101014')
        .layoutWeight(1)
        // 底栏铺满到屏幕底，导航条避让放在 tabItem 内容里
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}