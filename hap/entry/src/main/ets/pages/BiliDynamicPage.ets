// B 站动态列表（对应 BiliDynamicWeb.kt 的原生渲染层，数据来自 core/BiliDynamic.ets）
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BiliDynamic } from '../core/BiliDynamic';

interface DynItem {
  id: string;
  pubMs: number;
  text: string;
  kind: string;
  isVideo: boolean;
  bvid: string;
  meta: string;
  webUrl: string;
}

@Entry
@Component
struct BiliDynamicPage {
  @State items: DynItem[] = [];
  @State statusText: string = '加载中…';

  aboutToAppear(): void {
    this.load();
  }

  async load(): Promise<void> {
    try {
      const r = await BiliDynamic.fetch();
      const out: DynItem[] = [];
      const list = r.items;
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        out.push({
          id: it.id,
          pubMs: it.pubMs,
          text: it.text,
          kind: it.isVideo ? '视频' : it.kind,
          isVideo: it.isVideo,
          bvid: it.bvid,
          meta: it.meta,
          webUrl: it.webUrl
        });
      }
      this.items = out;
      this.statusText = r.ok ? '' : ('加载失败：' + r.message);
    } catch (e) {
      this.statusText = '加载失败：网络错误';
    }
  }

  fmtTime(ms: number): string {
    if (ms <= 0) {
      return '';
    }
    const d = new Date(ms);
    const p = (n: number): string => n < 10 ? '0' + n : '' + n;
    return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + ' ' + p(d.getHours()) + ':' + p(d.getMinutes());
  }

  openUrl(url: string): void {
    if (url.length === 0) {
      return;
    }
    try {
      (getContext(this) as common.UIAbilityContext).openLink(url);
    } catch (e) {
    }
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        Text('B 站动态').fontSize(22).fontWeight(FontWeight.Bold).layoutWeight(1)
        Button('刷新').onClick(() => this.load())
        Button('返回').onClick(() => router.back())
      }
      .width('94%')
      .padding({ top: 12, bottom: 8 })
      if (this.statusText.length > 0) {
        Text(this.statusText).fontSize(14).opacity(0.7).padding(8)
      }
      List({ space: 10 }) {
        ForEach(this.items, (it: DynItem) => {
          ListItem() {
            Column({ space: 6 }) {
              Row() {
                Text(it.kind).fontSize(12).opacity(0.7)
                Text(this.fmtTime(it.pubMs)).fontSize(12).opacity(0.5).margin({ left: 10 })
              }
              .width('100%')
              Text(it.text).fontSize(14).width('100%').maxLines(6)
              if (it.meta.length > 0) {
                Text(it.meta).fontSize(12).opacity(0.6)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('94%')
            .padding(14)
            .borderRadius(12)
            .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
            .onClick(() => this.openUrl(it.webUrl))
          }
        })
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }
}
