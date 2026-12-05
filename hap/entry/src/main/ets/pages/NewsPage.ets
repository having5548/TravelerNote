// 游戏资讯（公告分区，对应 Android 资讯页）：分类 chips + 分组列表 + 公告正文详情
import { Announcement, AnnouncementGroup, NewsNotice, fetchAnnouncementContents } from '../core/Announcement';
import { themeAccent } from './Ui';

/** 资讯分类：0 游戏公告 / 1 游戏进行活动 / 2 当前进行卡池 / 3 千星奇域活动 / 4 其他。 */
const FILTER_LABELS: Array<string> = ['游戏公告', '游戏进行活动', '当前进行卡池', '千星奇域活动', '其他'];

@Component
export struct NewsPage {
  @Prop @Watch('onActive') active: boolean = false;
  @State filter: number = 0;
  @State loading: boolean = false;
  @State errorText: string = '';
  @State groups: Array<AnnouncementGroup> = [];
  @State detail: NewsNotice | null = null;
  @State detailHtml: string = '';
  @State detailLoading: boolean = false;
  @State loadedOnce: boolean = false;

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
        const hit = n.title.indexOf('千星奇域') >= 0 || n.subtitle.indexOf('千星奇域') >= 0;
        if (qiandeng === hit) {
          out.push(n);
        }
      }
    }
    return out;
  }

  async openDetail(n: NewsNotice): Promise<void> {
    this.detail = n;
    this.detailHtml = '';
    this.detailLoading = true;
    try {
      const map = await fetchAnnouncementContents('cn_gf01');
      const html = map.get(n.annId);
      if (html !== undefined && html.length > 0) {
        this.detailHtml = html;
      } else if (n.content.length > 0) {
        this.detailHtml = n.content;
      } else {
        this.detailHtml = '<p>暂无正文内容。</p>';
      }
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
          .fontSize(12).opacity(0.65).width('100%')
      }
      Row() {
        Text(n.tagLabel.length > 0 ? n.tagLabel : n.typeLabel).fontSize(11).opacity(0.5).layoutWeight(1)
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
  sectionHeader(label: string, count: number) {
    Text(label + ' ' + count).fontSize(16).fontWeight(FontWeight.Bold)
      .margin({ top: 4, bottom: 8 })
  }

  @Builder
  body() {
    if (this.loading) {
      Column({ space: 8 }) {
        LoadingProgress().width(36).height(36)
        Text('正在获取公告…').fontSize(14).opacity(0.7)
      }.width('100%').margin({ top: 60 })
    } else if (this.errorText.length > 0 && this.groups.length === 0) {
      Column({ space: 10 }) {
        Text(this.errorText).fontSize(14).opacity(0.8).textAlign(TextAlign.Center)
        Button('重试').onClick(() => this.load())
      }.width('90%').margin({ top: 60 })
    } else if (this.filter === 1 || this.filter === 2) {
      Column({ space: 6 }) {
        Text(this.filter === 1 ? '「游戏进行活动」数据本版未接入' : '「当前进行卡池」数据本版未接入')
          .fontSize(14).opacity(0.6)
        Text('可查看「游戏公告」了解最新活动信息').fontSize(12).opacity(0.45)
      }.width('100%').margin({ top: 60 }).alignItems(HorizontalAlign.Center)
    } else {
      if (this.filter === 0) {
        ForEach(this.groups, (g: AnnouncementGroup) => {
          if (g.typeId === 1 || g.typeId === 2) {
            Column({ space: 0 }) {
              this.sectionHeader(g.typeId === 1 ? '活动公告' : '游戏公告', g.notices.length)
              ForEach(g.notices, (n: NewsNotice) => {
                this.noticeCard(n)
              }, (n: NewsNotice) => n.annId.toString())
            }
            .width('94%')
          }
        }, (g: AnnouncementGroup) => g.typeId.toString())
      } else {
        Column({ space: 0 }) {
          this.sectionHeader(this.filter === 3 ? '千星奇域活动' : '其他公告', this.filteredNotices(this.filter === 3).length)
          if (this.filteredNotices(this.filter === 3).length === 0) {
            Text('暂无相关公告').fontSize(13).opacity(0.5).margin({ top: 30 })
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
        Text('游戏资讯').fontSize(22).fontWeight(FontWeight.Bold)
          .width('100%').padding({ left: 16, right: 16, top: 12, bottom: 8 })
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
            Scroll() {
              RichText(this.detailHtml)
                .width('96%')
            }
            .scrollBar(BarState.Auto)
            .layoutWeight(1)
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