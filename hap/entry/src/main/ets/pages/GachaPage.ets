import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import fs from '@ohos.file.fs';
import { util } from '@kit.ArkTS';
import { GachaStore, parseUigf, buildUigf, GachaImportResult } from '../store/GachaStore';
import { GachaPools, GachaPool, PoolFive } from '../store/GachaPools';
import { FiveVerdict, PityModel } from '../store/GachaPity';
import { GachaIcons } from '../store/GachaIcons';
import { GachaRecord, GachaApi, GachaProgress, GachaAuthKey, GachaFetchResult } from '../core/Gacha';
import { CookieStore } from '../store/CookieStore';
import { Chip, PageShell, PageToolbar, SandCard, SectionHead, TextAction, avoidBottom } from './Ui';
import {
  F_ACTION,
  F_BODY,
  F_CAPTION,
  F_CARD_TITLE,
  F_CHART_LABEL,
  F_COUNT_PILL,
  F_OPTION_DESC,
  F_ROW_LABEL,
  F_ROW_SUB,
  F_STAT,
  MARGIN,
  ON_ACCENT,
  RADIUS_BAR,
  RADIUS_CARD,
  RADIUS_FIELD,
  RADIUS_FULL,
  W_BOLD,
  W_SEMIBOLD,
  accent,
  accentRest,
  accentSoft,
  bodyText,
  card,
  ink,
  paper,
  secondary,
  tertiary,
  well
} from './Theme';

const TAB_STATS: number = 0;
const TAB_RATIO: number = 1;
const TAB_FORECAST: number = 2;

function intPull(n: number): string {
  return n.toString() + ' 抽';
}

function decPull(n: number): string {
  return n.toFixed(2) + ' 抽';
}

function pctText(count: number, total: number): string {
  let p: number = total <= 0 ? 0 : count * 100.0 / total;
  return count.toString() + ' · ' + p.toFixed(1) + '%';
}

function poolTypeName(type: number): string {
  return GachaApi.typeName(type);
}

function readUriText(uri: string): string {
  let file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
  try {
    let stat = fs.statSync(file.fd);
    let buf: ArrayBuffer = new ArrayBuffer(stat.size);
    let readLen: number = fs.readSync(file.fd, buf);
    return new util.TextDecoder().decodeToString(new Uint8Array(buf.slice(0, readLen)));
  } finally {
    fs.closeSync(file);
  }
}

@CustomDialog
struct StokenDialog {
  controller?: CustomDialogController;
  input: string = '';
  onOk: (raw: string) => void = () => {};

  build() {
    Column({ space: 16 }) {
      Text($r('app.string.gacha_stoken_paste_title'))
        .fontSize(F_CARD_TITLE)
        .fontWeight(W_BOLD)
        .fontColor(ink())
        .width('100%')
      TextArea({ text: this.input, placeholder: $r('app.string.gacha_stoken_paste_hint') })
        .height(110)
        .fontSize(F_BODY)
        .fontColor(ink())
        .placeholderColor(tertiary())
        .backgroundColor(well())
        .borderRadius(RADIUS_FIELD)
        .onChange((value: string) => {
          this.input = value;
        })
      Row({ space: 8 }) {
        Text($r('app.string.gacha_dialog_cancel'))
          .fontSize(F_ACTION)
          .fontWeight(W_SEMIBOLD)
          .fontColor(secondary())
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .height(44)
          .onClick(() => {
            this.controller?.close();
          })
        Text($r('app.string.gacha_dialog_ok'))
          .fontSize(F_ACTION)
          .fontWeight(W_SEMIBOLD)
          .fontColor(accent())
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .height(44)
          .onClick(() => {
            let raw: string = this.input.trim();
            this.controller?.close();
            this.onOk(raw);
          })
      }
      .width('100%')
    }
    .padding(MARGIN)
    .backgroundColor(card())
    .borderRadius(RADIUS_CARD)
  }
}

@Entry
@Component
struct GachaPage {
  @State records: Array<GachaRecord> = [];
  @State pools: Array<GachaPool> = [];
  @State tabOf: Array<number> = [];
  @State renderSeq: number = 1;
  @State statusText: string = '';
  @State busy: boolean = false;
  @State menuAlpha: number = 0;
  @State fabRotate: number = 0;

  private stokenDialog: CustomDialogController = new CustomDialogController({
    builder: StokenDialog({
      onOk: (raw: string) => {
        this.onStokenPasted(raw);
      }
    }),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: true
  });

  aboutToAppear(): void {
    this.records = GachaStore.load(this.context());
    this.render();
  }

  private context(): common.UIAbilityContext {
    return getContext(this) as common.UIAbilityContext;
  }

  private status(text: string): void {
    this.statusText = text;
  }

  private render(): void {
    let nextPools: Array<GachaPool> = this.records.length === 0 ? [] : GachaPools.pools(this.records);
    let nextTabs: Array<number> = [];
    for (let i = 0; i < nextPools.length; i++) {
      nextTabs.push(TAB_STATS);
    }
    this.pools = nextPools;
    this.tabOf = nextTabs;
    this.renderSeq = this.renderSeq + 1;
  }

  private totalText(): string {
    if (this.records.length === 0) {
      return '还没有抽卡记录';
    }
    let five: number = 0;
    for (let i = 0; i < this.pools.length; i++) {
      five += this.pools[i].fiveStars.length;
    }
    return '共 ' + this.records.length.toString() + ' 抽 · 五星 ' + five.toString() + ' 个';
  }

  private avgText(): string {
    if (this.records.length === 0) {
      return '点右下角 +，选择 SToken / UIGF / 全量更新导入';
    }
    let sum: number = 0;
    let count: number = 0;
    for (let i = 0; i < this.pools.length; i++) {
      let fives: Array<PoolFive> = this.pools[i].fiveStars;
      for (let j = 0; j < fives.length; j++) {
        sum += fives[j].pity;
        count++;
      }
    }
    if (count === 0) {
      return '';
    }
    return '平均出金 ' + (sum / count).toFixed(1) + ' 抽';
  }

  private switchTab(index: number, tab: number): void {
    let next: Array<number> = [];
    for (let i = 0; i < this.tabOf.length; i++) {
      next.push(i === index ? tab : this.tabOf[i]);
    }
    this.tabOf = next;
    this.renderSeq = this.renderSeq + 1;
  }

  private uiIcon(name: string): string {
    return GachaIcons.url(this.context(), name);
  }

  private openMenu(): void {
    animateTo({ duration: 160, curve: Curve.EaseOut }, () => {
      this.menuAlpha = 1;
      this.fabRotate = 45;
    });
  }

  private closeMenu(): void {
    animateTo({ duration: 120, curve: Curve.EaseIn }, () => {
      this.menuAlpha = 0;
      this.fabRotate = 0;
    });
  }

  private onStokenPasted(raw: string): void {
    let uid: string | null = CookieStore.roleUid();
    if (uid === null) {
      return;
    }
    let cookie: string | null = this.buildCookie(raw, uid);
    if (cookie === null) {
      this.status('导入失败：没从输入里认出 SToken');
      return;
    }
    this.refreshWithCookie(cookie, true);
  }

  private buildCookie(raw: string, uid: string): string | null {
    let text: string = raw.trim();
    if (text.length === 0) {
      return null;
    }
    let pairs: Map<string, string> = new Map<string, string>();
    let parts: Array<string> = text.split(/[;\r\n]+/);
    for (let i = 0; i < parts.length; i++) {
      let part: string = parts[i].trim();
      let eq: number = part.indexOf('=');
      if (eq > 0) {
        let key: string = part.substring(0, eq).trim();
        let value: string = part.substring(eq + 1).trim();
        if (key.length > 0 && value.length > 0) {
          pairs.set(key, value);
        }
      }
    }
    let bare: string | null = text.indexOf('=') < 0 && text.indexOf(';') < 0 ? text : null;
    let token: string | null = pairs.has('stoken') ? pairs.get('stoken')! : bare;
    if (token === null || token.length === 0) {
      return null;
    }
    let stuid: string = this.firstOf(pairs, ['stuid', 'ltuid_v2', 'account_id_v2'], uid);
    let mid: string = this.firstOf(pairs, ['mid', 'ltmid_v2', 'account_mid_v2'], stuid);
    return 'stoken=' + token + '; stuid=' + stuid + '; mid=' + mid;
  }

  private firstOf(pairs: Map<string, string>, keys: Array<string>, fallback: string): string {
    for (let i = 0; i < keys.length; i++) {
      let value: string | undefined = pairs.get(keys[i]);
      if (value !== undefined && value.length > 0) {
        return value;
      }
    }
    return fallback;
  }

  private refresh(incremental: boolean): void {
    if (this.busy) {
      return;
    }
    let uid: string | null = CookieStore.roleUid();
    let region: string | null = CookieStore.roleRegion();
    if (uid === null || region === null) {
      this.status('导入失败：还没取到角色信息，请先回首页刷新一次');
      return;
    }
    let cookie: string = CookieStore.stokenCookieStr();
    if (cookie.length === 0) {
      this.stokenDialog.open();
      return;
    }
    this.refreshWithCookie(cookie, incremental);
  }

  private async refreshWithCookie(cookie: string, incremental: boolean): Promise<void> {
    let uid: string | null = CookieStore.roleUid();
    let region: string | null = CookieStore.roleRegion();
    if (uid === null || region === null) {
      this.status('导入失败：还没取到角色信息，请先回首页刷新一次');
      return;
    }
    this.busy = true;
    this.status(incremental ? '正在增量刷新：只取比本地更新的记录'
      : '正在全量更新：从最新一直翻到最早，会比较久');
    let known: Set<string> = new Set<string>();
    for (let i = 0; i < this.records.length; i++) {
      known.add(this.records[i].id);
    }
    let key: GachaAuthKey | null = await GachaApi.requestAuthKey(cookie,
      CookieStore.deviceId(), CookieStore.deviceFp(), uid, region);
    if (key === null) {
      this.busy = false;
      this.status('导入失败：换取 authkey 失败（SToken 失效或该账号不支持）');
      return;
    }
    let result: GachaFetchResult = await GachaApi.fetch(key, incremental, known,
      (progress: GachaProgress) => {
        this.status(progress.poolName + ' · 第 ' + progress.page.toString() + ' 页 · 已取 ' +
          progress.totalFetched.toString() + ' 条');
      });
    this.busy = false;
    let reason: string | null = null;
    if (result.error === GachaApi.RATE_LIMITED) {
      reason = '读取太频繁，被风控拦下了。过几分钟再点一次（已拿到的记录会保留）';
    } else if (result.error === GachaApi.AUTH_EXPIRED) {
      reason = '认证已过期（authkey 失效），请重新获取 SToken';
    } else if (result.error !== null) {
      reason = result.error;
    }
    if (result.records.length === 0 && reason !== null) {
      this.status('导入失败：' + reason);
      return;
    }
    this.records = GachaStore.merge(this.records, result.records);
    GachaStore.save(this.context(), this.records);
    this.render();
    this.status('已导入 ' + result.records.length.toString() + ' 条记录' +
      (reason !== null ? ' · ' + reason : ''));
  }

  private async importUigf(): Promise<void> {
    try {
      let options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['JSON|.json'];
      let viewPicker = new picker.DocumentViewPicker(this.context());
      let uris: Array<string> = await viewPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      let text: string = readUriText(uris[0]);
      if (text.trim().length === 0) {
        this.status('导入失败：读不到文件内容');
        return;
      }
      let parsed: GachaImportResult = parseUigf(text);
      if (parsed.error !== null && parsed.records.length === 0) {
        this.status('导入失败：' + parsed.error);
        return;
      }
      this.records = GachaStore.merge(this.records, parsed.records);
      GachaStore.save(this.context(), this.records);
      this.render();
      this.status('已导入 ' + parsed.records.length.toString() + ' 条记录' +
        (parsed.error !== null ? ' · ' + parsed.error : ''));
    } catch (e) {
      this.status('导入失败：读不到文件内容');
    }
  }

  private async exportUigf(): Promise<void> {
    if (this.records.length === 0) {
      this.status('还没有记录可导出');
      return;
    }
    let uid: string = CookieStore.roleUid() ?? 'unknown';
    let snapshot: Array<GachaRecord> = [];
    for (let i = 0; i < this.records.length; i++) {
      snapshot.push(this.records[i]);
    }
    let text: string = buildUigf(snapshot, Math.floor(Date.now() / 1000));
    try {
      let options = new picker.DocumentSaveOptions();
      options.newFileNames = ['UIGF_' + uid + '.json'];
      options.fileSuffixChoices = ['JSON|.json'];
      let viewPicker = new picker.DocumentViewPicker(this.context());
      let uris: Array<string> = await viewPicker.save(options);
      if (uris.length === 0) {
        return;
      }
      let file = fs.openSync(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      let written: number = fs.writeSync(file.fd, text);
      fs.closeSync(file);
      if (written >= 0) {
        this.status('已导出 ' + snapshot.length.toString() + ' 条记录');
      } else {
        this.status('导出失败：写不进选中的位置');
      }
    } catch (e) {
      this.status('导出失败：写不进选中的位置');
    }
  }

  private clearAll(): void {
    this.records = [];
    GachaStore.save(this.context(), this.records);
    this.render();
    this.status('已清空');
  }

  /* ---------------- 展示 ---------------- */

  /** 统计格：13pt 说明在上，26pt 粗体数值在下（沙井底）。 */
  @Builder
  statCell(title: ResourceStr, value: string) {
    Column() {
      Text(title)
        .fontSize(F_CAPTION)
        .fontColor(secondary())
      Text(value)
        .fontSize(F_STAT)
        .fontWeight(W_BOLD)
        .fontColor(ink())
        .margin({ top: 3 })
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .backgroundColor(well())
    .borderRadius(RADIUS_FIELD)
  }

  /** 计数胶囊：沙井底 + 次要色。 */
  @Builder
  pill(text: string) {
    Text(text)
      .fontSize(F_COUNT_PILL)
      .fontWeight(W_SEMIBOLD)
      .fontColor(secondary())
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .backgroundColor(well())
      .borderRadius(RADIUS_FULL)
      .margin({ left: 6 })
  }

  /** 标记胶囊：普通 = 沙井底 + 次要色；紧急（保底）= 钴蓝字 + 钴蓝软底，不引入其他状态色。 */
  @Builder
  badge(text: ResourceStr, urgent: boolean) {
    Text(text)
      .fontSize(F_CAPTION)
      .fontWeight(W_SEMIBOLD)
      .fontColor(urgent ? accent() : secondary())
      .backgroundColor(urgent ? accentSoft() : well())
      .borderRadius(RADIUS_FULL)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .margin({ left: 6 })
  }

  /** 比例条：5vp 圆角柱，非当前用强调色 22%，底轨沙井色。 */
  @Builder
  ratioRow(title: ResourceStr, count: number, total: number) {
    Column() {
      Row() {
        Text(title)
          .fontSize(F_OPTION_DESC)
          .fontColor(ink())
          .layoutWeight(1)
        Text(pctText(count, total))
          .fontSize(F_CHART_LABEL)
          .fontColor(tertiary())
      }
      .width('100%')

      Row() {
        if (count > 0 && total > 0) {
          Row()
            .layoutWeight(Math.max(1, count))
            .height(6)
            .backgroundColor(accentRest())
        }
        if (total - count > 0) {
          Row()
            .layoutWeight(total - count)
            .height(6)
        }
      }
      .width('100%')
      .height(6)
      .margin({ top: 6 })
      .borderRadius(RADIUS_BAR)
      .backgroundColor(well())
      .clip(true)
    }
    .width('100%')
    .margin({ top: 10 })
  }

  /** 五星记录行：头像 + 名称 + 标记胶囊 + 尾部抽数（保底行沙井底）。 */
  @Builder
  fiveRow(five: PoolFive) {
    Row() {
      if (this.uiIcon(five.record.name).length > 0) {
        Image(this.uiIcon(five.record.name))
          .width(36)
          .height(36)
          .borderRadius(RADIUS_FULL)
          .objectFit(ImageFit.Cover)
      } else {
        Image($r('app.media.ic_gacha'))
          .width(36)
          .height(36)
          .fillColor(secondary())
      }
      Text(five.record.name.length > 0 ? five.record.name
        : (five.record.itemId.length > 0 ? five.record.itemId : '未知物品'))
        .fontSize(F_ROW_LABEL)
        .fontColor(ink())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .margin({ left: 12 })
      if (five.verdict === FiveVerdict.UP) {
        this.badge($r('app.string.gacha_five_up'), false)
      }
      if (five.verdict === FiveVerdict.LOST) {
        this.badge($r('app.string.gacha_five_lost'), false)
      }
      if (five.hard) {
        this.badge($r('app.string.gacha_five_hard'), true)
      }
      Text(intPull(five.pity))
        .fontSize(F_ROW_LABEL)
        .fontWeight(W_SEMIBOLD)
        .fontColor(ink())
        .margin({ left: 8 })
    }
    .width('100%')
    .padding(8)
    .margin({ top: 4 })
    .borderRadius(RADIUS_FIELD)
    .backgroundColor(five.hard ? well() : Color.Transparent)
  }

  @Builder
  statsPane(pool: GachaPool) {
    Column() {
      Row({ space: 8 }) {
        this.statCell($r('app.string.gacha_stat_avg_five'),
          pool.avgPity === null ? '—' : decPull(pool.avgPity))
        this.statCell($r('app.string.gacha_stat_avg_up'),
          pool.upAvg === null ? '—' : decPull(pool.upAvg))
      }
      .width('100%')

      Row({ space: 8 }) {
        this.statCell($r('app.string.gacha_stat_worst'),
          pool.worst === null ? '—' : intPull(pool.worst))
        this.statCell($r('app.string.gacha_stat_best'),
          pool.best === null ? '—' : intPull(pool.best))
      }
      .width('100%')
      .margin({ top: 8 })

      if (pool.fiveStars.length > 0) {
        Text('五星记录 · ' + pool.fiveStars.length.toString())
          .fontSize(F_CAPTION)
          .fontColor(secondary())
          .width('100%')
          .margin({ top: 14 })
        ForEach(pool.fiveStars.slice(0, 60), (five: PoolFive) => {
          this.fiveRow(five)
        }, (five: PoolFive) => five.record.id + '_' + five.pity.toString())
      }
    }
    .width('100%')
  }

  @Builder
  ratioPane(pool: GachaPool) {
    Column() {
      this.ratioRow($r('app.string.gacha_ratio_five'), pool.fiveStars.length, pool.total)
      this.ratioRow($r('app.string.gacha_ratio_four'), pool.fourCount, pool.total)
      this.ratioRow($r('app.string.gacha_ratio_three'), pool.threeCount, pool.total)
      if (pool.groupType === GachaPools.CHARACTER || pool.groupType === 302) {
        this.ratioRow($r('app.string.gacha_ratio_up'), pool.upCount, pool.fiveStars.length)
        this.ratioRow($r('app.string.gacha_ratio_lost'), pool.lostCount, pool.fiveStars.length)
      }
    }
    .width('100%')
  }

  @Builder
  forecastPane(pool: GachaPool) {
    Column() {
      Row({ space: 8 }) {
        this.statCell($r('app.string.gacha_stat_remaining'), intPull(pool.forecast.remaining))
        this.statCell($r('app.string.gacha_stat_expected'), decPull(pool.forecast.expected))
      }
      .width('100%')

      Row({ space: 8 }) {
        this.statCell($r('app.string.gacha_stat_within10'),
          (pool.forecast.within10 * 100).toFixed(1) + '%')
        Column().layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 8 })

      Text('这一段里已经垫了 ' + pool.pity.toString() + ' 抽，下一抽的出金概率 ' +
        (PityModel.rateAt(pool.groupType, pool.pity + 1) * 100).toFixed(1) + '%')
        .fontSize(F_ROW_SUB)
        .fontColor(secondary())
        .width('100%')
        .margin({ top: 12 })
    }
    .width('100%')
  }

  /** 视图切换胶囊：选中 = 强调色实心 + 白字。 */
  @Builder
  tabButton(index: number, tab: number, text: string) {
    Chip({
      label: text,
      selected: this.tabOf.length > index && this.tabOf[index] === tab,
      onTap: () => {
        this.switchTab(index, tab);
      }
    })
  }

  /** 单个卡池分区：规则标题（卡池名 + 抽数胶囊）+ 沙卡（数值 / 标记 / 视图胶囊 / 内容面板）。 */
  @Builder
  poolCard(pool: GachaPool, index: number) {
    SectionHead({
      title: poolTypeName(pool.groupType),
      count: pool.total.toString() + ' 抽'
    })
    SandCard() {
      Row() {
        Text(pool.total.toString())
          .fontSize(F_STAT)
          .fontWeight(W_BOLD)
          .fontColor(ink())
        Text($r('app.string.gacha_unit_pull'))
          .fontSize(F_BODY)
          .fontColor(secondary())
          .padding({ left: 6, bottom: 3 })
        Blank()
        ForEach(pool.upFive.slice(0, 3), (name: string) => {
          if (this.uiIcon(name).length > 0) {
            Image(this.uiIcon(name))
              .width(30)
              .height(30)
              .borderRadius(RADIUS_FULL)
              .objectFit(ImageFit.Cover)
              .margin({ left: 6 })
          } else {
            Image($r('app.media.ic_gacha'))
              .width(30)
              .height(30)
              .fillColor(secondary())
              .margin({ left: 6 })
          }
        }, (name: string) => name)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      if (pool.latest) {
        Row() {
          this.pill('已垫 ' + pool.pity.toString() + ' 抽')
          this.pill('四星已垫 ' + pool.fourPity.toString())
        }
        .width('100%')
        .margin({ top: 10 })
      }

      Text(pool.startDate + ' - ' + pool.endDate)
        .fontSize(F_CAPTION)
        .fontColor(tertiary())
        .width('100%')
        .margin({ top: 8 })

      Row({ space: 8 }) {
        this.tabButton(index, TAB_STATS, '统计')
        this.tabButton(index, TAB_RATIO, '比例')
        this.tabButton(index, TAB_FORECAST, '预测')
      }
      .width('100%')
      .margin({ top: 14 })

      Column() {
        if (this.tabOf.length > index && this.tabOf[index] === TAB_RATIO) {
          this.ratioPane(pool)
        } else if (this.tabOf.length > index && this.tabOf[index] === TAB_FORECAST) {
          this.forecastPane(pool)
        } else {
          this.statsPane(pool)
        }
      }
      .width('100%')
      .margin({ top: 14 })
    }
  }

  @Builder
  menuItem(icon: Resource, text: ResourceStr, action: () => void) {
    Row() {
      Image(icon)
        .width(18)
        .height(18)
        .fillColor(accent())
      Text(text)
        .fontSize(F_OPTION_DESC)
        .fontColor(ink())
        .margin({ left: 12 })
    }
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor(card())
    .borderRadius(RADIUS_FIELD)
    .onClick(() => {
      this.closeMenu();
      action();
    })
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        PageToolbar({
          title: '祈愿分析',
          showBack: true,
          onBack: () => {
            router.back();
          }
        })

        Column() {
          PageShell() {
            SectionHead({ title: '总览' })
            SandCard() {
              Column({ space: 6 }) {
                Text(this.totalText())
                  .fontSize(F_CARD_TITLE)
                  .fontWeight(W_BOLD)
                  .fontColor(ink())
                  .width('100%')
                Text(this.avgText())
                  .fontSize(F_BODY)
                  .fontColor(bodyText())
                  .width('100%')
                Text($r('app.string.gacha_subtitle'))
                  .fontSize(F_CAPTION)
                  .fontColor(secondary())
                  .width('100%')
                if (this.statusText.length > 0) {
                  Text(this.statusText)
                    .fontSize(F_ROW_SUB)
                    .fontColor(secondary())
                    .width('100%')
                    .margin({ top: 6 })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
            }

            ForEach(this.pools, (pool: GachaPool, index: number) => {
              this.poolCard(pool, index)
            }, (pool: GachaPool, index: number) => pool.groupType.toString() + '_' +
              (this.tabOf.length > index ? this.tabOf[index].toString() : '0') + '_' +
              this.renderSeq.toString())

            Row() {
              TextAction({
                label: '清空数据',
                onTap: () => {
                  this.clearAll();
                }
              })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .margin({ top: 16, bottom: 96 })
          }
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(paper())

      if (this.menuAlpha > 0) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Black)
          .opacity(0.2 * this.menuAlpha)
          .onClick(() => {
            this.closeMenu();
          })
      }

      Column({ space: 12 }) {
        this.menuItem($r('app.media.ic_key'), $r('app.string.gacha_fab_stoken'), () => {
          this.refresh(true);
        })
        this.menuItem($r('app.media.ic_import'), $r('app.string.gacha_fab_uigf'), () => {
          this.importUigf();
        })
        this.menuItem($r('app.media.ic_open'), $r('app.string.gacha_fab_export'), () => {
          this.exportUigf();
        })
        this.menuItem($r('app.media.ic_sync'), $r('app.string.gacha_fab_full'), () => {
          this.refresh(false);
        })
      }
      .alignItems(HorizontalAlign.End)
      .margin({ right: 16, bottom: 84 + avoidBottom() })
      .opacity(this.menuAlpha)
      .translate({ y: (1 - this.menuAlpha) * 18 })
      .hitTestBehavior(this.menuAlpha > 0 ? HitTestMode.Default : HitTestMode.None)

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_add'))
          .width(24)
          .height(24)
          .fillColor(ON_ACCENT)
          .rotate({ angle: this.fabRotate })
      }
      .width(56)
      .height(56)
      .backgroundColor(accent())
      .margin({ right: 16, bottom: 16 + avoidBottom() })
      .enabled(!this.busy)
      .onClick(() => {
        if (this.menuAlpha > 0) {
          this.closeMenu();
        } else {
          this.openMenu();
        }
      })
    }
    .width('100%')
    .height('100%')
  }
}
