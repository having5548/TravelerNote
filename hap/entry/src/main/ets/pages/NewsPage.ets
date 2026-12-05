// 游戏资讯（公告分区，对应 Android 资讯页）：分类 chips + 分组列表 + 公告正文详情
import { Announcement, AnnouncementGroup, NewsNotice, fetchAnnouncementContents } from '../core/Announcement';
import { NewsAct, NewsCardPool, PoolItem, fetchActCalendar } from '../core/ActCalendar';
import { CookieStore } from '../store/CookieStore';
import { noticeHtmlBuild } from './NoticeHtml';
import { webview } from '@kit.ArkWeb';
import { PageHeading, themeAccent } from './Ui';

/** 资讯分类：0 游戏公告 / 1 游戏进行活动 / 2 当前进行卡池 / 3 千星奇域活动 / 4 其他。 */
const FILTER_LABELS: Array<string> = ['游戏公告', '游戏进行活动', '当前进行卡池', '千星奇域活动', '其他'];

@Component
export struct NewsPage {
  @Prop @Watch('onActive') active: boolean = false;
  /** 主页背景图状态（Index 发布到 AppStorage）：有图时标题需加深色底衬。 */
  @StorageProp('bg_source') bgSource: number = 0;
  @State filter: number = 0;
  @State loading: boolean = false;
  @State errorText: string = '';
  @State groups: Array<AnnouncementGroup> = [];
  @State detail: NewsNotice | null = null;
  @State detailHtml: string = '';
  @State detailLoading: boolean = false;
  @State loadedOnce: boolean = false;
  detailController: WebviewController = new webview.WebviewController();
  @State acts: Array<NewsAct> = [];
  @State pools: Array<NewsCardPool> = [];

  onActive(): void {
    if (this.active && !this.loadedOnce) {
      this.load();
    }
  }

  aboutToAppear(): void {
    if (this.active) {
      this.load();
    }
  }

  async load(): Promise<void> {
    this.loading = true;
    this.errorText = '';
    try {
      const r = await Announcement.fetch();
      if (!r.ok && r.groups.length === 0) {
        this.errorText = r.message.length > 0 ? ('公告获取失败：' + r.message) : '公告获取失败';
      } else {
        this.groups = r.groups;
        this.loadedOnce = true;
      }
    } catch (e) {
      this.errorText = '网络错误，请点击重试';
    } finally {
      this.loading = false;
    }
    this.loadCalendar();
  }

  /** 活动/卡池数据（观测枢 act_calendar），失败不阻塞公告展示。 */
  async loadCalendar(): Promise<void> {
    try {
      const uid: string = CookieStore.roleUid() ?? '';
      const region: string = CookieStore.roleRegion() ?? 'cn_gi01';
      const r = await fetchActCalendar(CookieStore.fullCookie(),
        CookieStore.deviceId(), CookieStore.deviceFp(), uid, region);
      if (r.ok) {
        this.acts = r.acts;
        this.pools = r.pools;
      }
    } catch (e) {
    }
  }

  /** type == 1 且有起止时间才算「活动公告」（与 Android 口径一致）。 */
  isActivityNotice(n: NewsNotice): boolean {
    return n.type === 1 && n.startMs > 0 && n.endMs > 0;
  }

  fmtTime(ms: number): string {
    if (ms <= 0) {
      return '';
    }
    const d = new Date(ms);
    const p = (v: number): string => v < 10 ? ('0' + v) : v.toString();
    return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + ' ' + p(d.getHours()) + ':' + p(d.getMinutes());
  }

  /** 当前胶囊对应的公告条目（千星奇域/其他按内容归组，与 Android renderFilteredNotices 一致）。 */
  filteredNotices(qiandeng: boolean): Array<NewsNotice> {
    const out: Array<NewsNotice> = [];
    for (const g of this.groups) {
      for (const n of g.notices) {
        const text = n.title + n.subtitle;
        const hit = text.indexOf('千星奇域') >= 0 || text.indexOf('奇域') >= 0 ||
          text.indexOf('奇匠') >= 0 || text.indexOf('沙箱') >= 0 ||
          text.indexOf('颂愿') >= 0 || text.indexOf('纪游') >= 0;
        if (qiandeng === hit) {
          out.push(n);
        }
      }
    }
    return out;
  }

  /** 只保留已开始未结束的活动，按结束时间升序（对应 Android renderActs）。 */
  activeActs(): Array<NewsAct> {
    const now = Date.now();
    const list: Array<NewsAct> = [];
    for (let i = 0; i < this.acts.length; i++) {
      const a = this.acts[i];
      const notEnded = a.endMs === 0 || a.endMs > now;
      const started = a.startMs === 0 || a.startMs <= now;
      if (notEnded && started) {
        list.push(a);
      }
    }
    list.sort((a, b) => (a.endMs === 0 ? Number.MAX_SAFE_INTEGER : a.endMs) - (b.endMs === 0 ? Number.MAX_SAFE_INTEGER : b.endMs));
    return list;
  }

  /** 优先服务端 pool_status，退回时间窗（对应 Android renderPools）。 */
  activePools(): Array<NewsCardPool> {
    const now = Date.now();
    const list: Array<NewsCardPool> = [];
    for (let i = 0; i < this.pools.length; i++) {
      const pl = this.pools[i];
      let server: boolean | null = null;
      if (pl.poolStatus === 2) {
        server = true;
      } else if (pl.poolStatus === 1) {
        server = false;
      }
      const keep = server !== null ? server : ((pl.endMs === 0 || pl.endMs > now) && (pl.startMs === 0 || pl.startMs <= now));
      if (keep) {
        list.push(pl);
      }
    }
    list.sort((a, b) => (a.endMs === 0 ? Number.MAX_SAFE_INTEGER : a.endMs) - (b.endMs === 0 ? Number.MAX_SAFE_INTEGER : b.endMs));
    return list;
  }

  phaseLabel(startMs: number, endMs: number): string {
    const now = Date.now();
    if (startMs > 0 && startMs > now) {
      return '未开始';
    }
    if (endMs > 0 && endMs < now) {
      return '已结束';
    }
    return '进行中';
  }

  countdownText(seconds: number): string {
    if (seconds <= 0) {
      return '';
    }
    const d = Math.floor(seconds / 86400);
    const h = Math.floor((seconds % 86400) / 3600);
    if (d > 0) {
      return '剩余 ' + d + ' 天 ' + h + ' 小时';
    }
    const m = Math.floor((seconds % 3600) / 60);
    return '剩余 ' + h + ' 小时 ' + m + ' 分钟';
  }

  fmtShort(ms: number): string {
    if (ms <= 0) {
      return '--';
    }
    const d = new Date(ms);
    const p = (v: number): string => v < 10 ? ('0' + v) : v.toString();
    return (d.getMonth() + 1) + '/' + p(d.getDate()) + ' ' + p(d.getHours()) + ':' + p(d.getMinutes());
  }

  async openDetail(n: NewsNotice): Promise<void> {
    this.detail = n;
    this.detailHtml = '';
    this.detailLoading = true;
    try {
      const map = await fetchAnnouncementContents('cn_gf01');
      const html = map.get(n.annId);
      let raw = html !== undefined && html.length > 0 ? html : n.content;
      if (raw.length === 0) {
        raw = '<p>暂无正文内容。</p>';
      }
      this.detailHtml = noticeHtmlBuild(false, n.title, n.subtitle, n.banner, raw);
    } catch (e) {
      this.detailHtml = '<p>正文加载失败。</p>';
    } finally {
      this.detailLoading = false;
    }
  }

  @Builder
  chip(label: string, index: number) {
    Text(label)
      .fontSize(13)
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(16)
      .backgroundColor(this.filter === index ? themeAccent() : $r('sys.color.ohos_id_color_card_bg'))
      .fontColor(this.filter === index ? Color.White : undefined)
      .onClick(() => {
        this.filter = index;
      })
  }

  @Builder
  noticeCard(n: NewsNotice) {
    Column({ space: 6 }) {
      Text(n.title).fontSize(15).fontWeight(FontWeight.Medium).width('100%')
      if (this.isActivityNotice(n)) {
        Text('活动时间：' + this.fmtTime(n.startMs) + ' ~ ' + this.fmtTime(n.endMs))
          .fontSize(12).opacity(0.8).width('100%')
      }
      Row() {
        Text(n.tagLabel.length > 0 ? n.tagLabel : n.typeLabel).fontSize(11).opacity(0.8).layoutWeight(1)
        Text('查看详情').fontSize(12).fontColor(themeAccent()).onClick(() => this.openDetail(n))
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
    .margin({ bottom: 8 })
  }

  @Builder
  actCard(a: NewsAct) {
    Column({ space: 6 }) {
      Row() {
        Text(a.name).fontSize(15).fontWeight(FontWeight.Medium).layoutWeight(1)
        Text(this.phaseLabel(a.startMs, a.endMs)).fontSize(12).fontColor(themeAccent())
      }
      .width('100%')
      Text('活动时间：' + this.fmtShort(a.startMs) + ' ~ ' + this.fmtShort(a.endMs))
        .fontSize(12).opacity(0.7).width('100%')
      if (a.countdownSeconds > 0) {
        Text(this.countdownText(a.countdownSeconds)).fontSize(12).opacity(0.7).width('100%')
      }
      if (a.rewards.length > 0) {
        Text('奖励：' + a.rewards.join('、')).fontSize(12).opacity(0.7).width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
    .margin({ bottom: 8 })
  }

  @Builder
  poolCard(p: NewsCardPool) {
    Column({ space: 6 }) {
      Row() {
        Text(p.versionName.length > 0 ? (p.versionName + ' · ' + p.poolName) : p.poolName)
          .fontSize(15).fontWeight(FontWeight.Medium).layoutWeight(1)
        Text(p.poolStatus === 1 ? '未开始' : '进行中').fontSize(12).fontColor(themeAccent())
      }
      .width('100%')
      Text('卡池类型：' + this.poolTypeLabel(p.poolType) + ' · ' + this.fmtShort(p.startMs) + ' ~ ' + this.fmtShort(p.endMs))
        .fontSize(12).opacity(0.7).width('100%')
      if (p.countdownSeconds > 0) {
        Text(this.countdownText(p.countdownSeconds)).fontSize(12).opacity(0.7).width('100%')
      }
      ForEach(p.items, (it: PoolItem) => {
        Row({ space: 8 }) {
          if (it.icon.length > 0) {
            Image(it.icon).width(36).height(36).borderRadius(6).objectFit(ImageFit.Cover)
          }
          Text(it.name).fontSize(13).layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }, (it: PoolItem) => it.name)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
    .margin({ bottom: 8 })
  }

  poolTypeLabel(t: number): string {
    if (t === 1) {
      return '角色活动祈愿';
    }
    if (t === 2) {
      return '武器活动祈愿';
    }
    if (t === 3) {
      return '集录祈愿';
    }
    return '祈愿';
  }

  @Builder
  sectionHeader(label: string, count: number) {
    Text(label + ' ' + count).fontSize(16).fontWeight(FontWeight.Bold)
      .margin({ top: 4, bottom: 8 })
  }

  @Builder
  body() {
    if (this.loading) {
      Column({ space: 8 }) {
        LoadingProgress().width(36).height(36)
        Text('正在获取公告…').fontSize(14).opacity(0.8)
      }.width('100%').margin({ top: 60 })
    } else if (this.errorText.length > 0 && this.groups.length === 0) {
      Column({ space: 10 }) {
        Text(this.errorText).fontSize(14).opacity(0.9).textAlign(TextAlign.Center)
        Button('重试').onClick(() => this.load())
      }.width('90%').margin({ top: 60 })
    } else if (this.filter === 1) {
      Column({ space: 0 }) {
        this.sectionHeader('游戏进行活动', this.activeActs().length)
        if (this.activeActs().length === 0) {
          Text('暂无进行中的活动').fontSize(13).opacity(0.8).margin({ top: 30 })
        } else {
          ForEach(this.activeActs(), (a: NewsAct) => {
            this.actCard(a)
          }, (a: NewsAct) => a.id.toString())
        }
      }
      .width('94%')
      .alignItems(HorizontalAlign.Start)
    } else if (this.filter === 2) {
      Column({ space: 0 }) {
        this.sectionHeader('当前进行卡池', this.activePools().length)
        if (this.activePools().length === 0) {
          Text('暂无进行中的卡池').fontSize(13).opacity(0.8).margin({ top: 30 })
        } else {
          ForEach(this.activePools(), (pl: NewsCardPool) => {
            this.poolCard(pl)
          }, (pl: NewsCardPool) => pl.poolId.toString())
        }
      }
      .width('94%')
      .alignItems(HorizontalAlign.Start)
    } else {
      if (this.filter === 0) {
        ForEach(this.groups, (g: AnnouncementGroup) => {
          Column({ space: 0 }) {
            this.sectionHeader(g.typeLabel.length > 0 ? g.typeLabel : '公告', g.notices.length)
            ForEach(g.notices, (n: NewsNotice) => {
              this.noticeCard(n)
            }, (n: NewsNotice) => n.annId.toString())
          }
          .width('94%')
        }, (g: AnnouncementGroup) => g.typeId.toString())
      } else {
        Column({ space: 0 }) {
          this.sectionHeader(this.filter === 3 ? '千星奇域活动' : '其他公告', this.filteredNotices(this.filter === 3).length)
          if (this.filteredNotices(this.filter === 3).length === 0) {
            Text('暂无相关公告').fontSize(13).opacity(0.8).margin({ top: 30 })
          } else {
            ForEach(this.filteredNotices(this.filter === 3), (n: NewsNotice) => {
              this.noticeCard(n)
            }, (n: NewsNotice) => n.annId.toString())
          }
        }
        .width('94%')
        .alignItems(HorizontalAlign.Start)
      }
    }
  }

  build() {
    Stack() {
      Column() {
        PageHeading({ title: '游戏资讯', onImage: this.bgSource !== 0, widthPct: '100%' })
        Scroll() {
          Row({ space: 8 }) {
            ForEach(FILTER_LABELS, (label: string, index: number) => {
              this.chip(label, index)
            }, (label: string) => label)
          }
          .padding({ left: 12, right: 12 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .padding({ bottom: 8 })

        Scroll() {
          Column() {
            this.body()
          }
          .width('100%')
          .constraintSize({ minHeight: '100%' })
        }
        .scrollBar(BarState.Auto)
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')

      // 公告详情覆盖层
      if (this.detail !== null) {
        Column() {
          Row({ space: 12 }) {
            Text('公告详情').fontSize(16).fontWeight(FontWeight.Bold).layoutWeight(1)
            Button('关闭').onClick(() => {
              this.detail = null;
            })
          }
          .width('100%')
          .padding(12)
          if (this.detailLoading) {
            LoadingProgress().width(36).height(36).margin({ top: 60 })
          } else {
            Web({ src: this.detailHtml.length > 0
              ? 'data:text/html;charset=utf-8,' + encodeURIComponent(this.detailHtml)
              : 'about:blank', controller: this.detailController })
              .width('100%')
              .layoutWeight(1)
              .backgroundColor(Color.White)
              .onControllerAttached(() => {
              })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('sys.color.ohos_id_color_sub_background'))
      }
    }
    .width('100%')
    .height('100%')
  }
}