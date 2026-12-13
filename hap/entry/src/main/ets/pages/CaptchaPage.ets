// 极验验证码承载页（对应 CaptchaActivity.kt）：Web 内嵌 geetest，结果回传 AppStorage
import { router } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { PageToolbar } from './Ui';
import { F_CAPTION, MARGIN, avoidBottom, paper, secondary } from './Theme';

interface CaptchaParams {
  gt?: string;
  challenge?: string;
  riskType?: string;
  sessionId?: string;
}

class CaptchaBridge {
  page: CaptchaPage | null = null;

  onResult(validate: string): void {
    if (this.page !== null) {
      this.page.finishWith(validate);
    }
  }

  onClose(): void {
    if (this.page !== null) {
      this.page.finishWith('');
    }
  }
}

@Entry
@Component
struct CaptchaPage {
  controller: webview.WebviewController = new webview.WebviewController();
  bridge: CaptchaBridge = new CaptchaBridge();
  private gt: string = '';
  private challenge: string = '';
  private riskType: string = '';
  private sessionId: string = '';
  private html: string = '';

  aboutToAppear(): void {
    const params = router.getParams() as CaptchaParams | null;
    if (params !== null && params !== undefined) {
      this.gt = params.gt ?? '';
      this.challenge = params.challenge ?? '';
      this.riskType = params.riskType ?? '';
      this.sessionId = params.sessionId ?? '';
    }
    this.bridge.page = this;
    this.html = this.buildHtml();
  }

  finishWith(validate: string): void {
    AppStorage.setOrCreate('captcha_validate', validate);
    router.back();
  }

  buildHtml(): string {
    const esc = (s: string): string => s.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
    const isV4: boolean = this.challenge.length === 0;
    let script: string;
    if (isV4) {
      script = 'window.initGeetest4({captchaId:\'' + esc(this.gt) + '\',riskType:\'' + esc(this.riskType) +
        '\',product:\'popup\',nextWidth:\'280px\',lang:\'zho\',https:true,protocol:\'https\'},function(c){' +
        'c.appendTo(\'#box\');c.onSuccess(function(){done(c.getValidate());});c.onClose(cancelIfUnsolved);});';
    } else {
      script = 'window.initGeetest({gt:\'' + esc(this.gt) + '\',challenge:\'' + esc(this.challenge) +
        '\',offline:false,new_captcha:true,product:\'popup\',width:\'280px\',https:true},function(c){' +
        'c.appendTo(\'#box\');c.onSuccess(function(){var r=(c.getValidate&&c.getValidate())||{};' +
        'done({challenge:r.geetest_challenge||r.challenge||\'' + esc(this.challenge) +
        '\',validate:r.geetest_validate||r.validate||\'\',' +
        'seccode:r.geetest_seccode||(r.geetest_validate?r.geetest_validate+\'|jordan\':\'\')});});' +
        'c.onClose(cancelIfUnsolved);});';
    }
    return '<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">' +
      '<style>body{margin:0;padding:20px 12px;background:#fff}#box{margin:0 auto;max-width:320px}</style></head><body>' +
      '<div id="box"></div>' +
      '<script src="https://static.geetest.com/static/js/gt.0.4.9.js"></script>' +
      '<script src="https://static.geetest.com/v4/gt4.js"></script>' +
      '<script>var succeeded=false;var reported=false;' +
      'function report(o){if(reported)return;reported=true;if(window.Android){Android.onResult(JSON.stringify(o));}}' +
      'function done(o){succeeded=true;report(o);}' +
      'function cancelIfUnsolved(){setTimeout(function(){if(!succeeded&&!reported){reported=true;if(window.Android){Android.onClose();}}},1200);}' +
      script +
      '</script></body></html>';
  }

  build() {
    Column() {
      // 顶部工具栏保持原位置与语义：左上角返回 = 放弃验证（回传空 validate）
      PageToolbar({
        title: '人机验证',
        onBack: (): void => this.finishWith('')
      })
      Text('完成验证后自动返回；点左上角箭头可放弃')
        .fontSize(F_CAPTION)
        .fontColor(secondary())
        .width('100%')
        .padding({ left: MARGIN, right: MARGIN, bottom: 8 })

      Web({ src: 'about:blank', controller: this.controller })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .mixedMode(MixedMode.All)
        .javaScriptProxy({
          object: this.bridge,
          name: 'Android',
          methodList: ['onResult', 'onClose'],
          controller: this.controller
        })
        .onControllerAttached(() => {
          this.controller.loadData(this.html, 'text/html', 'UTF-8', 'https://www.miyoushe.com/');
        })
        .layoutWeight(1)

      Column()
        .width('100%')
        .height(avoidBottom())
    }
    .width('100%')
    .height('100%')
    .backgroundColor(paper())
  }
}
