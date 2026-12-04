// 首页（对应 MainActivity.kt + activity_main.xml）：游戏签到卡、社区签到只读、公告、旅行日历摘要
import { router } from '@kit.ArkUI';
import { MiyouApi } from '../core/MiyouApi';
import { Announcement } from '../core/Announcement';
import { CookieStore } from '../store/CookieStore';
import { ToolsPage, ToolsBridge } from './ToolsPage';

@Entry
@Component
struct Index {
  @State currentIndex: number = 0;
  @State signText: string = '点击下方按钮进行游戏签到';
  @State communityText: string = '社区签到状态：加载中…';
  @State resinText: string = '树脂：--';
  @State coinText: string = '洞天宝钱：--';
  @State expedText: string = '派遣：--';
  @State dailyText: string = '委托：--';
  @State calendarText: string = '旅行日历：--';
  @State notices: string[] = [];
  @State refreshText: string = '刷新';

  aboutToAppear(): void {
    this.refreshHome();
  }

  async refreshHome(): Promise<void> {
    this.refreshText = '刷新中…';
    try {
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
          this.signText = '今日已签到（连续 ' + info.totalSignDay + ' 天）';
        } else if (info.firstBind) {
          this.signText = '需先在游戏内手动签到一次';
        } else {
          this.signText = '今日尚未签到，本月已签 ' + info.totalSignDay + ' 天';
        }
      } catch (e) {
        this.signText = '签到状态查询失败';
      }

      // 社区签到：只读展示（仅手动）
      try {
        const signed: boolean | null = await MiyouApi.fetchBbsSignedToday(CookieStore.fullCookie());
        this.communityText = signed === null ? '社区签到状态：未知（仅支持手动签到）'
          : (signed ? '社区签到：今日已签（仅手动）' : '社区签到：今日未签（仅支持手动签到）');
      } catch (e) {
        this.communityText = '社区签到状态：获取失败（仅手动）';
      }

      // 实时便签：树脂 / 洞天宝钱 / 派遣 / 委托
      try {
        const stokenCookie: string = CookieStore.stokenCookieStr();
        const resp = await MiyouApi.fetchWidgetResin(stokenCookie, deviceId, deviceFp);
        if (resp.note !== null) {
          this.resinText = '树脂：' + resp.note.currentResin + ' / ' + resp.note.maxResin;
          this.coinText = '洞天宝钱：' + resp.note.currentHomeCoin + ' / ' + resp.note.maxHomeCoin;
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

      // 旅行日历摘要（本月签到奖励）
      try {
        const home = await MiyouApi.fetchLunaHome(lunaCookie, deviceId);
        const signed: number = home.awards.length;
        const todayAward: string = signed > 0 ? home.awards[signed - 1].name : '无';
        this.calendarText = '旅行日历：本月已签 ' + signed + ' 天，今日奖励：' + todayAward;
      } catch (e) {
        this.calendarText = '旅行日历：获取失败';
      }

      // 公告
      try {
        const ann = await Announcement.fetch();
        const titles: string[] = [];
        const groups = ann.groups;
        for (let i = 0; i < groups.length; i++) {
          const list = groups[i].notices;
          for (let j = 0; j < list.length && j < 5; j++) {
            titles.push(groups[i].typeLabel + ' · ' + list[j].title);
          }
        }
        this.notices = titles.slice(0, 15);
      } catch (e) {
        this.notices = [];
      }
    } finally {
      this.refreshText = '刷新';
    }
  }

  async signGame(): Promise<void> {
    try {
      const uid: string = CookieStore.roleUid() ?? '';
      const region: string = CookieStore.roleRegion() ?? '';
      const r = await MiyouApi.signLuna(CookieStore.lunaCookieFor(uid, region), CookieStore.deviceId(), uid, region);
      if (r.ok && !r.already) {
        this.signText = '签到成功，奖励将通过游戏内邮件发放';
      } else if (r.already) {
        this.signText = '今日已签到';
      } else {
        this.signText = '签到失败：' + r.message;
      }
    } catch (e) {
      this.signText = '签到失败：网络错误';
    }
  }

  openPage(name: string): void {
    if (name === 'gacha') {
      router.pushUrl({ url: 'pages/GachaPage' });
    } else if (name === 'login') {
      router.pushUrl({ url: 'pages/LoginPage' });
    } else if (name === 'settings') {
      router.pushUrl({ url: 'pages/SettingsPage' });
    } else if (name === 'bili') {
      router.pushUrl({ url: 'pages/BiliDynamicPage' });
    } else if (name === 'review') {
      router.pushUrl({ url: 'pages/OnboardingPage', params: { review: true } });
    }
  }

  onBackPress(): boolean {
    // 旅行工具页签：优先网页后退
    if (this.currentIndex === 1 && ToolsBridge.canBack()) {
      ToolsBridge.back();
      return true;
    }
    return false;
  }

  @Builder
  card(title: string, body: string) {
    Column({ space: 6 }) {
      Text(title).fontSize(16).fontWeight(FontWeight.Bold)
      Text(body).fontSize(14).opacity(0.85)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(14)
    .borderRadius(12)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
  }

  build() {
    Column() {
      Text('旅行者便签')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .padding(12)
      Tabs({ barPosition: BarPosition.End, index: this.currentIndex }) {
        TabContent() {
          Scroll() {
            Column({ space: 12 }) {
              Row({ space: 12 }) {
                Button(this.refreshText).onClick(() => this.refreshHome())
                Button('游戏签到').onClick(() => this.signGame())
              }
              this.card('游戏签到', this.signText)
              this.card('社区签到（只读）', this.communityText)
              this.card('实时便签', this.resinText + '　' + this.coinText)
              this.card('派遣与委托', this.expedText + '　' + this.dailyText)
              this.card('旅行日历', this.calendarText)
              Column({ space: 6 }) {
                Text('公告').fontSize(16).fontWeight(FontWeight.Bold)
                if (this.notices.length === 0) {
                  Text('暂无公告').fontSize(14).opacity(0.6)
                } else {
                  ForEach(this.notices, (n: string) => {
                    Text(n).fontSize(14).width('100%')
                  })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
              .padding(14)
              .borderRadius(12)
              .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
            }
            .width('92%')
            .constraintSize({ minHeight: '100%' })
          }
          .scrollBar(BarState.Auto)
          .width('100%')
          .layoutWeight(1)
        }
        .tabBar('首页')
        TabContent() {
          ToolsPage()
        }
        .tabBar('旅行工具')
        TabContent() {
          Scroll() {
            Column({ space: 10 }) {
              Text('更多').fontSize(18).fontWeight(FontWeight.Bold).margin({ top: 12 })
              Button('祈愿分析').width('90%').onClick(() => this.openPage('gacha'))
              Button('登录 / 添加账号').width('90%').onClick(() => this.openPage('login'))
              Button('B 站动态').width('90%').onClick(() => this.openPage('bili'))
              Button('设置').width('90%').onClick(() => this.openPage('settings'))
              Button('免责声明（查看）').width('90%').onClick(() => this.openPage('review'))
            }
            .width('100%')
            .constraintSize({ minHeight: '100%' })
          }
          .scrollBar(BarState.Auto)
          .width('100%')
          .layoutWeight(1)
        }
        .tabBar('更多')
      }
      .onChange((index: number) => {
        this.currentIndex = index;
        if (index === 1) {
          ToolsBridge.reload();
        }
      })
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }
}
