// 软件背景层（对应 Android net/BackgroundEngine.kt 的来源部分）：0=无 1=每日随机图片 2=必应每日一图
import http from '@ohos.net.http';

const BING_API = 'https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=1&mkt=zh-CN';
const RANDOM_URL = 'https://t.alcy.cc/mp';

/** 会话内缓存已解析的必应图片地址（AppStorage 供各页面共享）。 */
class BgBridge {
  static resolvedBing: string = '';

  static urlFor(source: number): string {
    if (source === 1) {
      return RANDOM_URL;
    }
    if (source === 2) {
      return BgBridge.resolvedBing;
    }
    return '';
  }

  static async resolveBing(): Promise<void> {
    if (BgBridge.resolvedBing.length > 0) {
      return;
    }
    try {
      const client = http.createHttp();
      const resp = await client.request(BING_API, { method: http.RequestMethod.GET, connectTimeout: 8000, readTimeout: 8000 });
      client.destroy();
      if (resp.responseCode !== 200 || typeof resp.result !== 'string') {
        return;
      }
      const m = (resp.result as string).match(/"url":"(.*?)"/);
      if (m !== null && m.length > 1) {
        const u = m[1].replace(/\\/g, '');
        BgBridge.resolvedBing = u.startsWith('http') ? u : ('https://www.bing.com' + u);
      }
    } catch (e) {
    }
  }
}

@Component
export struct AppBackgroundLayer {
  /** 0=无 1=每日随机图片 2=必应每日一图 */
  @Prop @Watch('onSource') source: number = 0;
  @State imgUrl: string = '';

  aboutToAppear(): void {
    this.onSource();
  }

  async onSource(): Promise<void> {
    if (this.source === 2) {
      await BgBridge.resolveBing();
    }
    this.imgUrl = BgBridge.urlFor(this.source);
  }

  build() {
    Stack() {
      if (this.imgUrl.length > 0) {
        Image(this.imgUrl)
          .objectFit(ImageFit.Cover)
          .width('100%')
          .height('100%')
          .autoResize(true)
          .draggable(false)
        // 雾面遮罩：背景图再亮也要压到前景卡片/文字可读（50% 黑）
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#80000000')
      }
    }
    .width('100%')
    .height('100%')
  }
}