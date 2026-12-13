// 旅行工具页签：内嵌米游社官方旅行工具网页（对应 Android 端 ToolsWeb.kt）
import { webview } from '@kit.ArkWeb';
import { ApiConst } from '../core/ApiConst';
import { CookieStore } from '../store/CookieStore';
import { PageHeading } from './Ui';
import { accent, hairline, paper } from './Theme';

const TOOLBOX_URL = 'https://webstatic.mihoyo.com/bbs/event/e20200511toolbox/index.html?game_biz=ys_cn';

const SDK_SHIM = '(function(){' +
  'window.MiHoYoJSInterface={postMessage:function(arg){}};' +
  'window.miHoYoGameJSSDK={openInBrowser:function(url){},openInWebview:function(url){location.href=url}};' +
  'window.mhyWebBridge=window.mhyWebBridge||function(){};' +
  '})();';

/** 供宿主 Index 查询网页回退状态（返回键优先网页后退）。 */
export class ToolsBridge {
  static controller: webview.WebviewController | null = null;

  static canBack(): boolean {
    try {
      return ToolsBridge.controller !== null && ToolsBridge.controller.accessStep(-1);
    } catch (e) {
      return false;
    }
  }

  static back(): void {
    try {
      if (ToolsBridge.controller !== null) {
        ToolsBridge.controller.backward();
      }
    } catch (e) {
    }
  }

  static reload(): void {
    try {
      if (ToolsBridge.controller !== null) {
        ToolsBridge.controller.loadUrl(TOOLBOX_URL);
      }
    } catch (e) {
    }
  }
}

@Component
export struct ToolsPage {
  controller: webview.WebviewController = new webview.WebviewController();
  @State progress: number = 0;
  @State showProgress: boolean = false;

  aboutToAppear(): void {
    // 每次进入页签都重新加载入口页
    ToolsBridge.reload();
  }

  /** 把应用缓存的登录凭证写进网页 cookie（对应 Kotlin injectCookies）。 */
  injectCookies(url: string): void {
    try {
      const parts: string[] = [];
      const uid: string = CookieStore.accountId() ?? CookieStore.ltuid() ?? CookieStore.stuid() ?? '';
      const add = (k: string, v: string): void => {
        if (v && v.length > 0) {
          parts.push(k + '=' + v);
        }
      };
      add('account_id', uid);
      add('account_id_v2', uid);
      add('cookie_token', CookieStore.cookieToken() ?? '');
      add('ltuid', CookieStore.ltuid() ?? '');
      add('ltuid_v2', CookieStore.ltuid() ?? '');
      add('ltoken', CookieStore.ltoken() ?? '');
      add('ltoken_v2', CookieStore.ltoken() ?? '');
      add('stuid', CookieStore.stuid() ?? '');
      add('stoken', CookieStore.stoken() ?? '');
      add('mid', CookieStore.mid() ?? '');
      add('account_mid_v2', CookieStore.mid() ?? '');
      add('ltmid_v2', CookieStore.mid() ?? '');
      if (parts.length === 0) {
        return;
      }
      // ArkWeb 的 configCookie 只按 URL 的 host 落 cookie；工具页会向
      // webstatic / bbs.mihoyo.com 与 miyoushe.com 两族域发请求，逐 host 注入。
      const hosts: string[] = [
        'https://webstatic.mihoyo.com/',
        'https://bbs.mihoyo.com/',
        'https://api-takumi.mihoyo.com/',
        'https://www.miyoushe.com/',
        'https://m.miyoushe.com/'
      ];
      const jar = webview.WebCookieManager;
      for (let i = 0; i < hosts.length; i++) {
        jar.configCookie(hosts[i], parts.join('; '));
      }
    } catch (e) {
    }
  }

  build() {
    Column() {
      // 标题区：纸色大标题，无底色横幅
      PageHeading({ title: '旅行工具', widthPct: '100%' })

      // 网页容器：只换外层容器与进度条配色，Web 的加载 / 注入逻辑保持原样
      Stack({ alignContent: Alignment.Top }) {
        Web({ src: TOOLBOX_URL, controller: this.controller })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .fileAccess(true)
          .mixedMode(MixedMode.All)
          .width('100%')
          .height('100%')
          .onControllerAttached(() => {
            // 必须伪装成安卓米游社 App，暴露 HarmonyOS 标识会触发风控
            let ua: string = ApiConst.UA_WEB_CURRENT;
            if (!ua || ua.length === 0) {
              ua = 'Mozilla/5.0 (Linux; Android 12; Unspecified Device) AppleWebKit/537.36 ' +
                '(KHTML, like Gecko) Version/4.0 Chrome/103.0.5060.129 Mobile Safari/537.36 miHoYoBBS/2.57.1';
            }
            this.controller.setCustomUserAgent(ua);
            ToolsBridge.controller = this.controller;
            this.injectCookies(TOOLBOX_URL);
            this.controller.loadUrl(TOOLBOX_URL);
          })
          .onPageBegin(() => {
            this.injectCookies(TOOLBOX_URL);
            try {
              this.controller.runJavaScript(SDK_SHIM);
            } catch (e) {
            }
          })
          .onProgressChange((ev: OnProgressChangeEvent) => {
            const newProgress: number = ev.newProgress;
            this.progress = newProgress;
            this.showProgress = newProgress < 100;
          })
        if (this.showProgress) {
          Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(3)
            .color(accent())
            .backgroundColor(hairline())
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(paper())
  }
}
