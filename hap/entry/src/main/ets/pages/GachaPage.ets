// 祈愿分析（对应 GachaActivity.kt）：总抽数/平均/UP平均/五星记录/比例/垫抽
import { router } from '@kit.ArkUI';
import { GachaStore } from '../store/GachaStore';
import { GachaPools } from '../store/GachaPools';
import { GachaRecord } from '../core/Gacha';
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
  @State statusText: string = '';
  records: GachaRecord[] = [];

  aboutToAppear(): void {
    this.load();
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
      this.statusText = '';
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
