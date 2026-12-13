// 游戏资讯（公告分区，对应 Android 资讯页）：分类 chips + 分组列表 + 公告正文详情
import { Announcement, AnnouncementGroup, NewsNotice, fetchAnnouncementContents } from '../core/Announcement';
import { NewsAct, NewsCardPool, PoolItem, fetchActCalendar } from '../core/ActCalendar';
import { CookieStore } from '../store/CookieStore';
import { noticeHtmlBuild } from './NoticeHtml';
import { webview } from '@kit.ArkWeb';
import { Chip, ListRow, PageHeading, PageShell, PrimaryButton, SandCard, SectionHead, TextAction } from './Ui';
import {
  CARD_PAD,
  F_BODY,
  F_CAPTION,
  F_CARD_TITLE,
  F_ROW_LABEL,
  F_ROW_SUB,
  MARGIN,
  RADIUS_BAR,
  RADIUS_FULL,
  SECTION_GAP,
  W_SEMIBOLD,
  accent,
  accentSoft,
  avoidTop,
  bodyText,
  hairline,
  ink,
  paper,
  secondary,
  well
} from './Theme';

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

  /** 分类胶囊：只传固定索引，选中态在 builder 体内读 @State filter。 */
  @Builder
  chip(label: string, index: number) {
    Row() {
      Chip({
        label: label,
        selected: this.filter === index,
        onTap: () => {
          this.filter = index;
        }
      })
    }
    .height(44)
    .alignItems(VerticalAlign.Center)
    // 胶囊本体 32pt，外层行把热区补到 44pt；两处回调写入同一个值，行为不变
    .onClick(() => {
      this.filter = index;
    })
  }

  /** 公告行：标题 + 活动时间 + 标签 + 「查看详情」文字动作（只有该动作可点）。 */
  @Builder
  noticeCard(n: NewsNotice) {
    ListRow({
      label: n.title,
      sub: this.isActivityNotice(n)
        ? ('活动时间：' + this.fmtTime(n.startMs) + ' ~ ' + this.fmtTime(n.endMs)) : '',
      trailing: n.tagLabel.length > 0 ? n.tagLabel : n.typeLabel,
      compact: !this.isActivityNotice(n),
      showChevron: false,
      actionLabel: '查看详情',
      onAction: () => {
        this.openDetail(n);
      }
    })
  }

  /** 活动卡：沙卡容器。 */
  @Builder
  actCard(a: NewsAct) {
    Column() {
      SandCard({ onImage: this.bgSource !== 0 }) {
        this.actBody(a);
      }
    }
    .width('100%')
    .margin({ bottom: 12 })
  }

  @Builder
  actBody(a: NewsAct) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(a.name)
          .fontSize(F_ROW_LABEL)
          .fontColor(ink())
          .layoutWeight(1)
        Text(this.phaseLabel(a.startMs, a.endMs))
          .fontSize(F_CAPTION)
          .fontWeight(W_SEMIBOLD)
          .fontColor(this.phaseLabel(a.startMs, a.endMs) === '进行中' ? accent() : secondary())
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .borderRadius(RADIUS_FULL)
          .backgroundColor(this.phaseLabel(a.startMs, a.endMs) === '进行中' ? accentSoft() : well())
      }
      .width('100%')

      Text('活动时间：' + this.fmtShort(a.startMs) + ' ~ ' + this.fmtShort(a.endMs))
        .fontSize(F_ROW_SUB)
        .fontColor(secondary())
        .width('100%')
      if (a.countdownSeconds > 0) {
        Text(this.countdownText(a.countdownSeconds))
          .fontSize(F_ROW_SUB)
          .fontColor(secondary())
          .width('100%')
      }
      if (a.rewards.length > 0) {
        Text('奖励：' + a.rewards.join('、'))
          .fontSize(F_ROW_SUB)
          .fontColor(secondary())
          .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  /** 卡池卡：沙卡容器。 */
  @Builder
  poolCard(p: NewsCardPool) {
    Column() {
      SandCard({ onImage: this.bgSource !== 0 }) {
        this.poolBody(p);
      }
    }
    .width('100%')
    .margin({ bottom: 12 })
  }

  @Builder
  poolBody(p: NewsCardPool) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(p.versionName.length > 0 ? (p.versionName + ' · ' + p.poolName) : p.poolName)
          .fontSize(F_ROW_LABEL)
          .fontColor(ink())
          .layoutWeight(1)
        Text(p.poolStatus === 1 ? '未开始' : '进行中')
          .fontSize(F_CAPTION)
          .fontWeight(W_SEMIBOLD)
          .fontColor(p.poolStatus === 1 ? secondary() : accent())
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .borderRadius(RADIUS_FULL)
          .backgroundColor(p.poolStatus === 1 ? well() : accentSoft())
      }
      .width('100%')

      Text('卡池类型：' + this.poolTypeLabel(p.poolType) + ' · ' + this.fmtShort(p.startMs) + ' ~ ' + this.fmtShort(p.endMs))
        .fontSize(F_ROW_SUB)
        .fontColor(secondary())
        .width('100%')
      if (p.countdownSeconds > 0) {
        Text(this.countdownText(p.countdownSeconds))
          .fontSize(F_ROW_SUB)
          .fontColor(secondary())
          .width('100%')
      }
      ForEach(p.items, (it: PoolItem) => {
        Row({ space: 8 }) {
          if (it.icon.length > 0) {
            Image(it.icon)
              .width(36)
              .height(36)
              .borderRadius(RADIUS_BAR)
              .objectFit(ImageFit.Cover)
          }
          Text(it.name)
            .fontSize(F_ROW_SUB)
            .fontColor(bodyText())
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }, (it: PoolItem) => it.name)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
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
  body() {
    if (this.loading) {
      Column({ space: 8 }) {
        LoadingProgress()
          .width(36)
          .height(36)
          .color(secondary())
        Text('正在获取公告…')
          .fontSize(F_BODY)
          .fontColor(secondary())
      }
      .width('100%')
      .margin({ top: 60 })
    } else if (this.errorText.length > 0 && this.groups.length === 0) {
      Column({ space: 10 }) {
        Text(this.errorText)
          .fontSize(F_BODY)
          .fontColor(bodyText())
          .textAlign(TextAlign.Center)
        PrimaryButton({
          label: '重试',
          onTap: () => {
            this.load();
          }
        })
      }
      .width('100%')
      .margin({ top: 60 })
    } else if (this.filter === 1) {
      SectionHead({ title: '游戏进行活动', count: this.activeActs().length.toString() })
      if (this.activeActs().length === 0) {
        Text('暂无进行中的活动')
          .fontSize(F_ROW_SUB)
          .fontColor(secondary())
          .width('100%')
          .margin({ top: SECTION_GAP })
      } else {
        ForEach(this.activeActs(), (a: NewsAct) => {
          this.actCard(a)
        }, (a: NewsAct) => a.id.toString())
      }
    } else if (this.filter === 2) {
      SectionHead({ title: '当前进行卡池', count: this.activePools().length.toString() })
      if (this.activePools().length === 0) {
        Text('暂无进行中的卡池')
          .fontSize(F_ROW_SUB)
          .fontColor(secondary())
          .width('100%')
          .margin({ top: SECTION_GAP })
      } else {
        ForEach(this.activePools(), (pl: NewsCardPool) => {
          this.poolCard(pl)
        }, (pl: NewsCardPool) => pl.poolId.toString())
      }
    } else {
      if (this.filter === 0) {
        ForEach(this.groups, (g: AnnouncementGroup) => {
          Column() {
            SectionHead({
              title: g.typeLabel.length > 0 ? g.typeLabel : '公告',
              count: g.notices.length.toString()
            })
            SandCard({ onImage: this.bgSource !== 0, padded: false }) {
              ForEach(g.notices, (n: NewsNotice, idx: number) => {
                Column() {
                  if (idx > 0) {
                    Divider()
                      .strokeWidth(1)
                      .color(hairline())
                      .margin({ left: CARD_PAD, right: CARD_PAD })
                  }
                  this.noticeCard(n)
                }
                .width('100%')
              }, (n: NewsNotice) => n.annId.toString())
            }
          }
          .width('100%')
        }, (g: AnnouncementGroup) => g.typeId.toString())
      } else {
        SectionHead({
          title: this.filter === 3 ? '千星奇域活动' : '其他公告',
          count: this.filteredNotices(this.filter === 3).length.toString()
        })
        if (this.filteredNotices(this.filter === 3).length === 0) {
          Text('暂无相关公告')
            .fontSize(F_ROW_SUB)
            .fontColor(secondary())
            .width('100%')
            .margin({ top: SECTION_GAP })
        } else {
          SandCard({ onImage: this.bgSource !== 0, padded: false }) {
            ForEach(this.filteredNotices(this.filter === 3), (n: NewsNotice, idx: number) => {
              Column() {
                if (idx > 0) {
                  Divider()
                    .strokeWidth(1)
                    .color(hairline())
                    .margin({ left: CARD_PAD, right: CARD_PAD })
                }
                this.noticeCard(n)
              }
              .width('100%')
            }, (n: NewsNotice) => n.annId.toString())
          }
        }
      }
    }
  }

  /** 大标题（放进 PageShell 内容列，才能吃到左右 20vp 页边距）。 */
  @Builder
  newsHeading() {
    PageHeading({ title: '游戏资讯', onImage: this.bgSource !== 0 })
  }

  /** 标题之下的全部内容：横向分类胶囊 + 当前分区。 */
  @Builder
  newsContent() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(FILTER_LABELS, (label: string, index: number) => {
          this.chip(label, index)
        }, (label: string) => label)
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .padding({ bottom: 8 })

    this.body()
  }

  build() {
    Stack() {
      Column() {
        PageShell({ onImage: this.bgSource !== 0 }) {
          this.newsHeading();
          this.newsContent();
        }
      }
      .width('100%')
      .height('100%')

      // 公告详情覆盖层
      if (this.detail !== null) {
        Column() {
          Row({ space: 12 }) {
            Text('公告详情')
              .fontSize(F_CARD_TITLE)
              .fontWeight(W_SEMIBOLD)
              .fontColor(ink())
              .layoutWeight(1)
            Row() {
              TextAction({
                label: '关闭',
                onTap: () => {
                  this.detail = null;
                }
              })
            }
            .height(44)
            .alignItems(VerticalAlign.Center)
            // 文字动作热区补到 44pt；两处回调写入同一个值，行为不变
            .onClick(() => {
              this.detail = null;
            })
          }
          .width('100%')
          .padding({ left: MARGIN, right: MARGIN, top: 8 + avoidTop(), bottom: 8 })

          if (this.detailLoading) {
            LoadingProgress()
              .width(36)
              .height(36)
              .color(secondary())
              .margin({ top: 60 })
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
        .backgroundColor(paper())
      }
    }
    .width('100%')
    .height('100%')
  }
}
