// 祈愿分析（对应 GachaActivity.kt）：总抽数/平均/UP平均/五星记录/比例/垫抽
import { router } from '@kit.ArkUI';
import { GachaStore } from '../store/GachaStore';
import { GachaPools } from '../store/GachaPools';
import { GachaRecord, GachaApi, GachaProgress, GachaAuthKey } from '../core/Gacha';
import { CookieStore } from '../store/CookieStore';
import { common } from '@kit.AbilityKit';
import { CARD_PADDING, CARD_RADIUS, CARD_TITLE_SIZE, PageToolbar, avoidBottom } from './Ui';

interface PoolStat {
  label: string;
  total: number;
  avgText: string;
  upAvgText: string;
  pityText: string;
  upCount: number;
  lostCount: number;
  fiveList: string[];
}

@Entry
@Component
struct GachaPage {
  @State stats: PoolStat[] = [];
  @State totalPulls: number = 0;
  @State statusText: string = '加载中…';
  @State refreshing: boolean = false;
  records: GachaRecord[] = [];

  aboutToAppear(): void {
    this.load();
    this.fetchRecords();
  }

  /** 联网拉取祈愿记录（stoken 换 authkey → 逐池翻页 → 落库 → 重新统计）。 */
  async fetchRecords(): Promise<void> {
    const ctx = getContext(this) as common.Context;
    const stokenCookie: string = CookieStore.stokenCookieStr();
    if (stokenCookie.length === 0) {
      this.statusText = '未登录，请先在「更多 → 登录」添加账号';
      return;
    }
    this.refreshing = true;
    try {
      const uid: string = CookieStore.roleUid() ?? '';
      const region: string = CookieStore.roleRegion() ?? (uid.length > 0 && uid.startsWith('1') || uid.startsWith('2') || uid.startsWith('5') ? 'cn_gi01' : 'cn_gi01');
      const deviceId: string = CookieStore.deviceId();
      const deviceFp: string = CookieStore.deviceFp();
      const key: GachaAuthKey | null = await GachaApi.requestAuthKey(stokenCookie, deviceId, deviceFp, uid, region);
      if (key === null) {
        this.statusText = '获取 authkey 失败（登录状态可能已过期，请重新登录）';
        this.refreshing = false;
        return;
      }
      const existing: GachaRecord[] = GachaStore.load(ctx);
      const known: Set<string> = new Set<string>();
      for (let i = 0; i < existing.length; i++) {
        known.add(existing[i].id);
      }
      const result = await GachaApi.fetch(key, known.size > 0, known,
        (pr: GachaProgress) => {
          this.statusText = '正在拉取 ' + GachaApi.typeName(pr.type) +
            ' 第 ' + pr.page + ' 页…（' + pr.totalFetched + ' 条）';
        });
      if (result.error !== null && result.records.length === 0) {
        this.statusText = result.error === GachaApi.AUTH_EXPIRED
          ? '拉取失败：登录状态已过期，请重新登录'
          : '拉取失败：' + result.error;
        this.refreshing = false;
        return;
      }
      if (result.records.length > 0) {
        const merged: GachaRecord[] = existing.concat(result.records);
        GachaStore.save(ctx, merged);
      }
      this.refreshing = false;
      this.load();
      if (result.error !== null) {
        this.statusText = '部分卡池拉取失败：' + result.error;
      }
    } catch (e) {
      this.refreshing = false;
      this.statusText = '拉取失败：网络错误';
    }
  }

  load(): void {
    try {
      this.records = GachaStore.load(getContext(this) as common.Context);
      const pools = GachaPools.pools(this.records);
      const names: Record<number, string> = {
        301: '角色活动祈愿', 302: '武器活动祈愿', 200: '常驻祈愿', 500: '集录祈愿', 100: '新手祈愿'
      };
      const out: PoolStat[] = [];
      let total = 0;
      for (let i = 0; i < pools.length; i++) {
        const p = pools[i];
        total = total + p.total;
        const five: string[] = [];
        for (let j = 0; j < p.fiveStars.length; j++) {
          const f = p.fiveStars[j];
          const name: string = f.record.name.length > 0 ? f.record.name : '未知物品';
          const tag: string = f.verdict === 1 ? 'UP' : (f.hard ? '歪·垫底' : '歪');
          five.push(name + '（' + f.pity + ' 抽，' + tag + '）');
        }
        out.push({
          label: names[p.groupType] ?? ('卡池 ' + p.groupType),
          total: p.total,
          avgText: p.avgPity !== undefined && p.avgPity !== null ? ('平均 ' + p.avgPity.toFixed(1) + ' 抽') : '平均 --',
          upAvgText: p.upAvg !== undefined && p.upAvg !== null ? ('UP 平均 ' + p.upAvg.toFixed(1) + ' 抽') : 'UP 平均 --',
          pityText: '当前垫 ' + p.pity + ' 抽（四星垫 ' + p.fourPity + '）',
          upCount: p.upCount,
          lostCount: p.lostCount,
          fiveList: five
        });
      }
      this.stats = out;
      this.totalPulls = total;
      this.statusText = pools.length === 0 ? '暂无记录，尝试联网拉取…' : '';
    } catch (e) {
      this.statusText = '记录加载失败或暂无数据';
    }
  }

  @Builder
  poolCard(p: PoolStat) {
    Column({ space: 6 }) {
      Row() {
        Text(p.label).fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Bold).layoutWeight(1)
        Text(p.total + ' 抽').fontSize(14).opacity(0.8)
      }
      .width('100%')
      Text(p.avgText + ' · ' + p.upAvgText).fontSize(13).opacity(0.85)
      Text(p.pityText).fontSize(13).opacity(0.85)
      Text('UP 命中 ' + p.upCount + ' 次 / 歪 ' + p.lostCount + ' 次').fontSize(13).opacity(0.85)
      ForEach(p.fiveList, (line: string) => {
        Text(line).fontSize(13).width('100%')
      })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(CARD_PADDING)
    .borderRadius(CARD_RADIUS)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
  }

  build() {
    Column() {
      PageToolbar({ title: '祈愿分析', onBack: (): void => router.back() })
      if (this.totalPulls > 0) {
        Text('总抽数：' + this.totalPulls).fontSize(CARD_TITLE_SIZE).fontWeight(FontWeight.Medium)
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: 4 })
      }
      Scroll() {
        Column({ space: 16 }) {
          if (this.statusText.length > 0) {
            Text(this.statusText).fontSize(14).opacity(0.7)
          }
          ForEach(this.stats, (p: PoolStat) => {
            this.poolCard(p)
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 24 + avoidBottom() })
        .constraintSize({ minHeight: '100%' })
      }
      .scrollBar(BarState.Auto)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
  }
}
