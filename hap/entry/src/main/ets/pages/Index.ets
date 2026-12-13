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
import {
  CheckMark,
  InsetHairline,
  ListRow,
  PageHeading,
  PageShell,
  PrimaryButton,
  SandCard,
  SectionHead,
  TextAction,
  avoidBottom
} from './Ui';
import {
  F_BODY,
  F_CAPTION,
  F_CHART_LABEL,
  F_ROW_LABEL,
  F_ROW_SUB,
  RADIUS_FIELD,
  W_BOLD,
  W_REGULAR,
  W_SEMIBOLD,
  accent,
  bodyText,
  cardOnImage,
  ink,
  paper,
  secondary,
  tertiary,
  well,
  withAlpha
} from './Theme';
import { DailyNote, LunaAward, LunaResignInfo, LunaSignResult } from '../core/Models';

/** 洞天宝钱接口只给初始上限 300，升级洞天仙力后真实上限更高（对齐 Android HOME_COIN_BASE_CAP）。 */
const HOME_COIN_BASE_CAP: number = 300;

/** 实时便签四张卡的固定属性（索引 0..3：树脂 / 宝钱 / 派遣 / 委托）。 */
const NOTE_TITLES: Array<string> = ['原粹树脂', '洞天宝钱', '探索派遣', '每日委托'];

function noteTitle(idx: number): string {
  return NOTE_TITLES[idx];
}

function noteIcon(idx: number): Resource {
  if (idx === 0) {
    return $r('app.media.ic_resin');
  }
  if (idx === 1) {
    return $r('app.media.ic_coin');
  }
  if (idx === 2) {
    return $r('app.media.ic_expedition');
  }
  return $r('app.media.ic_task');
}

/** 树脂/宝钱回满时间：与 Android resinFullText 同口径（绝对时刻 + 相对剩余）。 */
function resinFullText(seconds: number): string {
  if (seconds <= 0) {
    return '已回满';
  }
  const full: Date = new Date(Date.now() + seconds * 1000);
  const hh: string = full.getHours() < 10 ? '0' + full.getHours() : '' + full.getHours();
  const mm: string = full.getMinutes() < 10 ? '0' + full.getMinutes() : '' + full.getMinutes();
  const h: number = Math.floor(seconds / 3600);
  const m: number = Math.floor((seconds % 3600) / 60);
  const human: string = h > 0 ? h + '小时' + m + '分' : m + '分钟';
  return '回满于 ' + hh + ':' + mm + '（约' + human + '后）';
}

/** 网页手验回传的极验三件套（补签重试用）。 */
class CaptchaPass {
  challenge: string;
  validate: string;
  seccode: string;

  constructor(challenge: string, validate: string, seccode: string) {
    this.challenge = challenge;
    this.validate = validate;
    this.seccode = seccode;
  }
}

@Entry
@Component
struct Index {
  @State currentIndex: number = 0;
  @State signText: string = '点击刷新查询今日签到状态';
  @State communityText: string = '社区签到状态：加载中…';
  @State communitySigned: boolean | null = null;
  @State coinText: string = '米游币：--';
  @State resinValue: string = '--';
  @State resinExtra: string = '';
  @State coinValue: string = '--';
  @State coinExtra: string = '';
  @State expedValue: string = '--';
  @State expedExtra: string = '';
  @State taskValue: string = '--';
  @State calendarSummary: string = '旅行日历：--';
  @State calendarAwards: Array<LunaAward> = [];
  @State resignHint: string = '';
  @State resignEnabled: boolean = false;
  @State signToday: boolean = false;
  @State signedDays: number = 0;
  private resignInfo: LunaResignInfo | null = null;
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
    this.syncBgSource();
    this.renderAccounts();
    this.refreshHome();
  }

  onPageShow(): void {
    // 从设置页返回时让背景来源实时生效
    this.syncBgSource();
    this.renderAccounts();
  }

  /** 背景来源既供本页渲染，也发布给子页（我的角色/游戏资讯）决定标题是否加深色底衬。 */
  syncBgSource(): void {
    this.bgSource = SettingsStore.shared() === null ? 0 : (SettingsStore.shared() as SettingsStore).getBackgroundSource();
    AppStorage.setOrCreate('bg_source', this.bgSource);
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
          const n: DailyNote = resp.note;
          this.resinValue = n.currentResin + ' / ' + n.maxResin;
          this.resinExtra = resinFullText(n.resinRecoveryTime);
          // 洞天宝钱的 max_home_coin 只给初始上限 300，升级洞天后真实上限更高；
          // 未满时接口还可能回 0 秒恢复时间，所以只认算术，不拿 0 当「已回满」。
          const coinCapKnown: boolean = n.maxHomeCoin > HOME_COIN_BASE_CAP;
          this.coinValue = coinCapKnown ? (n.currentHomeCoin + ' / ' + n.maxHomeCoin) : ('' + n.currentHomeCoin);
          if (!coinCapKnown) {
            this.coinExtra = '';
          } else if (n.currentHomeCoin >= n.maxHomeCoin) {
            this.coinExtra = '已回满';
          } else {
            this.coinExtra = n.homeCoinRecoveryTime > 0 ? resinFullText(n.homeCoinRecoveryTime) : '';
          }
          this.expedValue = n.currentExpeditionNum + ' / ' + n.maxExpeditionNum;
          this.expedExtra = n.currentExpeditionNum <= 0 ? '已完成' : '进行中';
          this.taskValue = n.finishedTaskNum + ' / ' + n.totalTaskNum;
        } else {
          this.resinValue = '--';
          this.resinExtra = resp.message.length > 0 ? resp.message : '实时便签获取失败';
        }
      } catch (e) {
        this.resinValue = '--';
        this.resinExtra = '实时便签获取失败';
      }

      // 旅行日历（与 Android MainActivity.kt:922-957 同口径：本月签到进度 + 逐日奖励格子 + 补签）
      try {
        const home = await MiyouApi.fetchLunaHome(lunaCookie, deviceId);
        const awards: Array<LunaAward> = home.awards;
        this.calendarAwards = awards;
        const todayIndex: number = this.signToday ? Math.max(0, this.signedDays - 1) : this.signedDays;
        const today: LunaAward | null = todayIndex < awards.length ? awards[todayIndex] : null;
        if (today === null) {
          this.calendarSummary = awards.length === 0
            ? (home.message.length === 0 ? '暂未获取到本月签到奖励'
              : '暂未获取到本月签到奖励（' + home.message + '）')
            : ('本月已签 ' + this.signedDays + ' 天');
        } else if (this.signToday) {
          this.calendarSummary = '本月已签 ' + this.signedDays + ' 天 · 今日已领 ' + today.name + ' ×' + today.cnt;
        } else {
          this.calendarSummary = '本月已签 ' + this.signedDays + ' 天 · 今日可领 ' + today.name + ' ×' + today.cnt;
        }
      } catch (e) {
        this.calendarAwards = [];
        this.calendarSummary = '暂未获取到本月签到奖励';
      }

      // 补签信息（只读）：本月漏签天数与每次消耗的米游币；hint 四态与 Android 一致
      if (uid.length > 0) {
        try {
          const resign: LunaResignInfo = await MiyouApi.fetchLunaResignInfo(lunaCookie, deviceId, uid, region);
          this.resignInfo = resign;
          this.resignEnabled = resign.message.length === 0 && resign.canResign;
          if (resign.message.length > 0) {
            this.resignHint = '补签信息暂时查不到';
          } else if (resign.missedDays <= 0) {
            this.resignHint = '本月没有漏签，不用补';
          } else if (resign.coinCost <= 0) {
            this.resignHint = '本月漏签 ' + resign.missedDays + ' 天 · 可用补签卡';
          } else {
            this.resignHint = '本月漏签 ' + resign.missedDays + ' 天 · 补一次 ' + resign.coinCost + ' 米游币';
          }
        } catch (e) {
          this.resignInfo = null;
          this.resignEnabled = false;
          this.resignHint = '补签信息暂时查不到';
        }
      } else {
        this.resignInfo = null;
        this.resignEnabled = false;
        this.resignHint = '';
      }
    } finally {
      this.refreshText = '刷新';
    }
  }

  /** 点「补签」：先按 resign_info 算清代价让用户确认，再发 /event/luna/resign（对齐 Android resignLunaReward）。 */
  resignLunaReward(): void {
    const info: LunaResignInfo | null = this.resignInfo;
    if (info === null || !info.canResign) {
      const why: string = info === null ? '补签信息暂时查不到'
        : (info.missedDays <= 0 ? '本月没有漏签，不用补' : '今日补签次数已用完');
      promptAction.showDialog({ title: '补签', message: why, buttons: [{ text: '知道了', color: accent() }] })
        .catch(() => {
        });
      return;
    }
    if (info.coinCost > 0 && info.coinCount > 0 && info.coinCount < info.coinCost) {
      promptAction.showDialog({
        title: '补签',
        message: '米游币不足：需要 ' + info.coinCost + '，当前 ' + info.coinCount,
        buttons: [{ text: '知道了', color: accent() }]
      }).catch(() => {
      });
      return;
    }
    const message: string = info.coinCost > 0
      ? ('本月漏签 ' + info.missedDays + ' 天。补签一次消耗 ' + info.coinCost + ' 米游币（当前 ' + info.coinCount +
        '），确定补吗？')
      : ('本月漏签 ' + info.missedDays + ' 天，确定使用补签卡补一次吗？');
    promptAction.showDialog({
      title: '补签',
      message: message,
      buttons: [{ text: '取消', color: secondary() }, { text: '补签', color: accent() }]
    }).then((res) => {
      if (res.index === 1) {
        this.doResignLuna();
      }
    }).catch(() => {
    });
  }

  /** 执行补签：遇到极验先无感打码，失败再拉网页手验，最后弹出结果并刷新首页。 */
  async doResignLuna(): Promise<void> {
    promptAction.showToast({ message: '正在补签…' });
    let result: LunaSignResult | null = null;
    try {
      const uid: string = CookieStore.roleUid() ?? '';
      const region: string = CookieStore.roleRegion() ?? '';
      if (uid.length === 0) {
        result = null;
      } else {
        const cookie: string = CookieStore.lunaCookieFor(uid, region);
        const deviceId: string = CookieStore.deviceId();
        let r: LunaSignResult = await MiyouApi.resignLuna(cookie, deviceId, uid, region);
        if (r.needCaptcha) {
          const pass: CaptchaPass | null = await this.solveCaptchaPass(r.gt, r.challenge);
          if (pass !== null) {
            r = await MiyouApi.resignLuna(cookie, deviceId, uid, region, pass.challenge, pass.validate, pass.seccode);
          }
        }
        result = r;
      }
    } catch (e) {
      result = null;
    }
    let text: string;
    if (result === null) {
      text = '网络错误';
    } else if (result.ok && result.already) {
      text = '这次补签没有生效（今日已签或没有可补的日期）';
    } else if (result.ok) {
      text = '补签成功，奖励会发到游戏内邮件';
    } else {
      text = '补签失败：' + result.message;
    }
    promptAction.showDialog({ title: '补签', message: text, buttons: [{ text: '关闭', color: accent() }] })
      .catch(() => {
      });
    // 成功要更新漏签天数/日历/米游币，失败也要拿最新状态
    this.refreshHome();
  }

  /** 极验：先无感打码，拿不到就弹网页手验；返回 null 表示用户放弃。 */
  async solveCaptchaPass(gt: string, challenge: string): Promise<CaptchaPass | null> {
    if (gt.length === 0) {
      return null;
    }
    try {
      const settings = SettingsStore.shared() as SettingsStore;
      const solved = await CaptchaSolver.solve(settings, gt, challenge);
      if (solved !== null) {
        return new CaptchaPass(solved.challenge, solved.validate, solved.validate + '|jordan');
      }
    } catch (e) {
    }
    AppStorage.setOrCreate('captcha_validate', '');
    router.pushUrl({
      url: 'pages/CaptchaPage',
      params: { gt: gt, challenge: challenge, riskType: '', sessionId: '' }
    });
    let waited = 0;
    while (waited < 300000) {
      await new Promise<void>(res => setTimeout(res, 500));
      waited += 500;
      const v = AppStorage.get<string>('captcha_validate');
      if (v !== undefined && v.length > 0) {
        try {
          const obj = JSON.parse(v) as Record<string, string>;
          const ch: string = obj['challenge'] !== undefined && obj['challenge'].length > 0
            ? obj['challenge'] : challenge;
          const va: string = obj['validate'] !== undefined ? obj['validate'] : '';
          const sc: string = obj['seccode'] !== undefined ? obj['seccode'] : (va + '|jordan');
          if (va.length === 0) {
            return null;
          }
          return new CaptchaPass(ch, va, sc);
        } catch (e) {
          return null;
        }
      }
      if (waited >= 3000 && v === '') {
        return null;
      }
    }
    return null;
  }

  /** 该格是否已签（按本月累计签到天数）。 */
  isDoneIndex(index: number): boolean {
    return index + 1 <= this.signedDays;
  }

  /** 该格是否是今天可领/已领的那一格。 */
  isTodayIndex(index: number): boolean {
    return index === (this.signToday ? Math.max(0, this.signedDays - 1) : this.signedDays);
  }

  /**
   * 单日签到格子：今天钴蓝软底、已签沙井底、未签透明（无状态色，只有「当前」用钴蓝）。
   * 注意：@Builder 按值传参不参与差分刷新，所以这里只传固定索引，
   * 是否已签/是否今天/奖励内容全部在 builder 体内直接读 @State。
   */
  @Builder
  calendarCell(index: number) {
    Column({ space: 2 }) {
      Text((index + 1).toString())
        .fontSize(F_CHART_LABEL)
        .fontWeight(this.isTodayIndex(index) ? W_BOLD : W_REGULAR)
        .fontColor(this.isTodayIndex(index) ? accent()
          : (this.isDoneIndex(index) ? ink() : tertiary()))
      if (index < this.calendarAwards.length && this.calendarAwards[index].icon.length > 0) {
        Image(this.calendarAwards[index].icon)
          .width(24)
          .height(24)
          .objectFit(ImageFit.Contain)
          .opacity(this.isDoneIndex(index) || this.isTodayIndex(index) ? 1 : 0.55)
      } else {
        Text('·').fontSize(F_BODY).fontColor(tertiary())
      }
      Text(index < this.calendarAwards.length && this.calendarAwards[index].cnt > 0
        ? ('×' + this.calendarAwards[index].cnt) : ' ')
        .fontSize(F_CHART_LABEL)
        .fontColor(secondary())
        .maxLines(1)
    }
    .layoutWeight(1)
    .padding({ top: 6, bottom: 6 })
    .borderRadius(RADIUS_FIELD)
    .backgroundColor(this.isTodayIndex(index) ? withAlpha(accent(), '1A')
      : (this.isDoneIndex(index) ? well() : Color.Transparent))
  }

  /** 格子行号数组：按奖励天数动态算行数，避免写死。 */
  calendarRows(): Array<number> {
    const rows: number = Math.ceil(this.calendarAwards.length / 7);
    const out: Array<number> = [];
    for (let i = 0; i < rows; i++) {
      out.push(i);
    }
    return out;
  }

  /** 本月奖励格子：7 列一行，按签到进度高亮（对齐 Android item_calendar_day + COLUMNS=7）。 */
  @Builder
  calendarGrid() {
    Column({ space: 6 }) {
      ForEach(this.calendarRows(), (row: number) => {
        if (row * 7 < this.calendarAwards.length) {
          Row({ space: 6 }) {
            ForEach([0, 1, 2, 3, 4, 5, 6], (col: number) => {
              if (row * 7 + col < this.calendarAwards.length) {
                this.calendarCell(row * 7 + col)
              } else {
                Row().layoutWeight(1)
              }
            }, (col: number) => 'c' + row + '-' + col)
          }
          .width('100%')
        }
      }, (row: number) => 'r' + row)
    }
    .width('100%')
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



  /* ---------------- 首页 ---------------- */

  /** 签到卡：游戏签到（后台自动） / 社区签到（只能手动） / 米游币。 */
  @Builder
  signCard() {
    ListRow({
      icon: $r('app.media.ic_task'),
      label: '游戏签到',
      sub: '自动 · ' + this.signText,
      trailing: this.signToday ? '已签' : '未签',
      strongTrailing: true,
      showChevron: false
    })
    InsetHairline()
    ListRow({
      icon: $r('app.media.ic_news'),
      label: '社区签到',
      sub: this.communityText,
      actionLabel: '手动签到',
      showChevron: false,
      onAction: () => {
        this.signCommunity();
      }
    })
    InsetHairline()
    ListRow({
      icon: $r('app.media.ic_coin'),
      label: '米游币',
      sub: this.coinText,
      showChevron: false
    })
  }

  /** 实时便签卡：一行一个信息点（图标槽 + 名称/补充 + 数值）。 */
  @Builder
  notesCard() {
    ListRow({
      icon: noteIcon(0),
      label: noteTitle(0),
      sub: this.resinExtra,
      trailing: this.resinValue,
      strongTrailing: true,
      showChevron: false
    })
    InsetHairline()
    ListRow({
      icon: noteIcon(1),
      label: noteTitle(1),
      sub: this.coinExtra,
      trailing: this.coinValue,
      strongTrailing: true,
      showChevron: false
    })
    InsetHairline()
    ListRow({
      icon: noteIcon(2),
      label: noteTitle(2),
      sub: this.expedExtra,
      trailing: this.expedValue,
      strongTrailing: true,
      showChevron: false
    })
    InsetHairline()
    ListRow({
      icon: noteIcon(3),
      label: noteTitle(3),
      sub: '',
      trailing: this.taskValue,
      strongTrailing: true,
      showChevron: false
    })
  }

  /** 旅行日历卡：摘要 + 7 列奖励格子 + 说明 + 补签行。 */
  @Builder
  calendarCard() {
    Column({ space: 10 }) {
      Text(this.calendarSummary)
        .fontSize(F_BODY)
        .fontColor(bodyText())
        .width('100%')
      if (this.calendarAwards.length > 0) {
        this.calendarGrid()
        Text('按本月签到次数依次领取，格子里的图标就是当天奖励')
          .fontSize(F_CAPTION)
          .fontColor(secondary())
          .width('100%')
      }
      if (this.resignHint.length > 0) {
        Row({ space: 8 }) {
          Text(this.resignHint)
            .fontSize(F_ROW_SUB)
            .fontColor(secondary())
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          TextAction({
            label: '补签',
            onTap: () => {
              this.resignLunaReward();
            }
          })
            .opacity(this.resignEnabled ? 1 : 0.4)
        }
        .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  homeContent() {
    SectionHead({
      title: '今日签到',
      action: this.refreshText,
      onAction: () => {
        this.refreshHome();
      }
    })
    SandCard({ onImage: this.bgSource !== 0, padded: false }) {
      this.signCard();
    }

    SectionHead({ title: '实时便签' })
    SandCard({ onImage: this.bgSource !== 0, padded: false }) {
      this.notesCard();
    }

    SectionHead({ title: '旅行日历' })
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.calendarCard();
    }
  }

  @Builder
  homeTab() {
    PageShell({ onImage: this.bgSource !== 0 }) {
      this.homeHeading();
      this.homeContent();
    }
  }

  @Builder
  homeHeading() {
    PageHeading({ title: '旅行者便签', onImage: this.bgSource !== 0 })
  }

  /* ---------------- 更多 ---------------- */

  /** 账号卡：当前账号 + 已有账号（点行切换，当前行钴蓝勾）+ 添加/退出。 */
  @Builder
  accountCard() {
    Column({ space: 10 }) {
      Text(this.activeSummary())
        .fontSize(F_BODY)
        .fontColor(bodyText())
        .width('100%')

      ForEach(this.accountIds, (id: string) => {
        Row({ space: 12 }) {
          Text(this.accountLabel(id))
            .fontSize(F_ROW_LABEL)
            .fontColor(ink())
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          CheckMark({ checked: id === this.activeId })
        }
        .width('100%')
        .height(50)
        .padding({ left: 12, right: 12 })
        .borderRadius(RADIUS_FIELD)
        .backgroundColor(id === this.activeId ? withAlpha(accent(), '1A') : well())
        .onClick(() => {
          if (id !== this.activeId) {
            this.switchAccount(id);
          }
        })
      }, (id: string) => id + (id === this.activeId ? '_on' : '_off'))

      Row({ space: 12 }) {
        Row() {
          PrimaryButton({
            label: '添加账号',
            onTap: () => {
              this.openPage('login');
            }
          })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)

        TextAction({
          label: '退出登录',
          onTap: () => {
            this.logout();
          }
        })
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  menuCard() {
    ListRow({
      icon: $r('app.media.ic_gacha'),
      label: '祈愿分析',
      sub: '按卡池查看抽卡记录与保底',
      onTap: () => {
        this.openPage('gacha');
      }
    })
    InsetHairline()
    ListRow({
      icon: $r('app.media.ic_settings'),
      label: '设置',
      sub: '主题、背景与账号',
      onTap: () => {
        this.openPage('settings');
      }
    })
    InsetHairline()
    ListRow({
      icon: $r('app.media.ic_info'),
      label: '免责声明',
      sub: '查看条款',
      onTap: () => {
        this.openPage('review');
      }
    })
  }

  @Builder
  moreContent() {
    SectionHead({
      title: '账号',
      action: this.refreshingText,
      onAction: () => {
        this.refreshCredentials();
      }
    })
    SandCard({ onImage: this.bgSource !== 0 }) {
      this.accountCard();
    }

    SectionHead({ title: '菜单' })
    SandCard({ onImage: this.bgSource !== 0, padded: false }) {
      this.menuCard();
    }
  }

  @Builder
  moreTab() {
    PageShell({ onImage: this.bgSource !== 0 }) {
      this.moreHeading();
      this.moreContent();
    }
  }

  @Builder
  moreHeading() {
    PageHeading({ title: '更多', onImage: this.bgSource !== 0 })
  }

  /* ---------------- 底栏 ---------------- */

  @Builder
  tabItem(icon: Resource, label: string, idx: number) {
    Column({ space: 3 }) {
      Image(icon).width(24).height(24)
        .fillColor(this.currentIndex === idx ? accent() : secondary())
      Text(label)
        .fontSize(F_CAPTION)
        .fontWeight(this.currentIndex === idx ? W_SEMIBOLD : W_REGULAR)
        .fontColor(this.currentIndex === idx ? accent() : secondary())
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 + avoidBottom() })
  }

  build() {
    Stack() {
      // 软件背景（设置里选择后生效：0 无 / 1 每日随机 / 2 必应每日一图）
      AppBackgroundLayer({ source: this.bgSource })

      Column() {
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
        .barBackgroundColor(this.bgSource !== 0 ? cardOnImage() : paper())
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}
