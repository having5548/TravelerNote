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
  CARD_PADDING,
  CARD_RADIUS,
  CARD_TITLE_SIZE,
  ON_IMAGE_BAR,
  PageHeading,
  TITLE_SIZE,
  avoidBottom,
  avoidTop,
  themeAccent,
  withAlpha
} from './Ui';
import { DailyNote, LunaAward, LunaResignInfo, LunaSignResult } from '../core/Models';

/** 洞天宝钱接口只给初始上限 300，升级洞天仙力后真实上限更高（对齐 Android HOME_COIN_BASE_CAP）。 */
const HOME_COIN_BASE_CAP: number = 300;

/** 实时便签四张卡的固定属性（索引 0..3：树脂 / 宝钱 / 派遣 / 委托）。 */
const NOTE_TITLES: Array<string> = ['原粹树脂', '洞天宝钱', '探索派遣', '每日委托'];
const NOTE_TINTS: Array<string> = ['#3D7BFF', '#E8A23A', '#8B5CF6', '#22A06B'];

function noteTitle(idx: number): string {
  return NOTE_TITLES[idx];
}

function noteTint(idx: number): string {
  return NOTE_TINTS[idx];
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
      promptAction.showDialog({ title: '补签', message: why, buttons: [{ text: '知道了', color: '#007DFF' }] })
        .catch(() => {
        });
      return;
    }
    if (info.coinCost > 0 && info.coinCount > 0 && info.coinCount < info.coinCost) {
      promptAction.showDialog({
        title: '补签',
        message: '米游币不足：需要 ' + info.coinCost + '，当前 ' + info.coinCount,
        buttons: [{ text: '知道了', color: '#007DFF' }]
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
      buttons: [{ text: '取消', color: '#666666' }, { text: '补签', color: '#007DFF' }]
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
    promptAction.showDialog({ title: '补签', message: text, buttons: [{ text: '关闭', color: '#007DFF' }] })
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

  /** 单日签到格子：今天高亮、已签填色、未签留白（对齐 Android CalendarVH 配色）。 */
  @Builder
  calendarCell(day: number, award: LunaAward | null, done: boolean, isToday: boolean) {
    Column({ space: 1 }) {
      Text(day.toString())
        .fontSize(10)
        .fontColor(isToday ? themeAccent() : (done ? '#99000000' : undefined))
      if (award !== null && award.icon.length > 0) {
        Image(award.icon)
          .width(24)
          .height(24)
          .objectFit(ImageFit.Contain)
          .opacity(done || isToday ? 1 : 0.7)
      } else {
        Text('·').fontSize(16).opacity(0.5)
      }
      Text(award !== null && award.cnt > 0 ? ('×' + award.cnt) : ' ')
        .fontSize(10)
        .maxLines(1)
        .opacity(0.75)
    }
    .layoutWeight(1)
    .padding({ top: 4, bottom: 4 })
    .borderRadius(10)
    .backgroundColor(isToday ? '#33' + themeAccent().replace('#', '')
      : (done ? '#22888888' : '#11888888'))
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
    Column({ space: 4 }) {
      ForEach(this.calendarRows(), (row: number) => {
        if (row * 7 < this.calendarAwards.length) {
          Row({ space: 4 }) {
            ForEach([0, 1, 2, 3, 4, 5, 6], (col: number) => {
              if (row * 7 + col < this.calendarAwards.length) {
                this.calendarCell(row * 7 + col + 1, this.calendarAwards[row * 7 + col],
                  row * 7 + col + 1 <= this.signedDays,
                  (row * 7 + col) === (this.signToday ? Math.max(0, this.signedDays - 1) : this.signedDays))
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

  /** 实时便签的一条：圆形色底图标 + 名称 / 数值 / 补充说明（对齐 Android item_note.xml）。
   *  注意：ArkUI 的 @Builder 按值传参时状态变化不会刷新内容，所以这里只传固定索引，
   *  名称/数值/说明全部在 builder 体内直接读 @State。 */
  noteValue(idx: number): string {
    if (idx === 0) {
      return this.resinValue;
    }
    if (idx === 1) {
      return this.coinValue;
    }
    if (idx === 2) {
      return this.expedValue;
    }
    return this.taskValue;
  }

  noteExtra(idx: number): string {
    if (idx === 0) {
      return this.resinExtra;
    }
    if (idx === 1) {
      return this.coinExtra;
    }
    if (idx === 2) {
      return this.expedExtra;
    }
    return '';
  }

  @Builder
  noteCard(idx: number) {
    Row({ space: 16 }) {
      Stack() {
        Circle().width(44).height(44).fill(withAlpha(noteTint(idx), '26'))
        Image(noteIcon(idx)).width(24).height(24).fillColor(noteTint(idx))
      }
      Column({ space: 2 }) {
        Text(noteTitle(idx)).fontSize(13).opacity(0.8)
        Text(this.noteValue(idx)).fontSize(20).fontWeight(FontWeight.Bold)
        if (this.noteExtra(idx).length > 0) {
          Text(this.noteExtra(idx)).fontSize(12).opacity(0.8).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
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
        // 实时便签：一行一个信息点（对齐 Android item_note.xml 的一卡一条排版）
        Text('实时便签').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold)
        this.noteCard(0)
        this.noteCard(1)
        this.noteCard(2)
        this.noteCard(3)
        // 旅行日历（对齐 Android item_calendar.xml：标题 + 摘要 + 7 列格子 + 说明 + 补签行）
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Image($r('app.media.ic_calendar'))
              .width(22)
              .height(22)
              .fillColor(themeAccent())
            Text('旅行日历').fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold)
          }
          .width('100%')

          Text(this.calendarSummary).fontSize(12).opacity(0.75)
            .width('100%').textAlign(TextAlign.Start)

          if (this.calendarAwards.length > 0) {
            this.calendarGrid()
            Text('按本月签到次数依次领取，格子里的图标就是当天奖励')
              .fontSize(10)
              .opacity(0.75)
              .width('100%')
          }

          if (this.resignHint.length > 0) {
            Row({ space: 8 }) {
              Text(this.resignHint).fontSize(11).opacity(0.7).layoutWeight(1)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              Button('补签')
                .fontSize(12)
                .height(30)
                .padding({ left: 16, right: 16 })
                .enabled(this.resignEnabled)
                .opacity(this.resignEnabled ? 1 : 0.4)
                .onClick(() => this.resignLunaReward())
            }
            .width('100%')
            .margin({ top: 4 })
          }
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
      Text('›').fontSize(18).opacity(0.7)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 14, bottom: 14 })
    .onClick(() => onTap())
  }

  @Builder
  moreTab() {
    Scroll() {
      Column({ space: 12 }) {
        PageHeading({ title: '更多', onImage: this.bgSource !== 0 })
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
            .fontSize(13).opacity(0.85).width('100%')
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
                    .fontSize(12)
                    .opacity(0.85)
                    .fontColor(id === this.activeId ? themeAccent() : undefined)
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
                .backgroundColor(id === this.activeId ? withAlpha(themeAccent(), '26') : '#0D888888')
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
        .fillColor(this.bgSource !== 0 ? (this.currentIndex === idx ? '#FF8AB4F8' : '#E6FFFFFF') : (this.currentIndex === idx ? themeAccent() : $r('sys.color.ohos_id_color_text_secondary')))
      Text(label).fontSize(11)
        .fontColor(this.bgSource !== 0 ? (this.currentIndex === idx ? '#FF8AB4F8' : '#E6FFFFFF') : (this.currentIndex === idx ? themeAccent() : $r('sys.color.ohos_id_color_text_secondary')))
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
        .backgroundColor(this.bgSource === 0 ? $r('sys.color.ohos_id_color_sub_background') : ON_IMAGE_BAR)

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
        .barBackgroundColor(this.bgSource === 0 ? $r('sys.color.ohos_id_color_sub_background') : '#E6101014')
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