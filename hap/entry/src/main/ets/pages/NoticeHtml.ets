// 公告正文 HTML 包装（ArkTS 移植自 Android ui/NoticeHtml.kt）：
// 图片自适应宽度、rem 字号放大到手机可读、深色模式把正文里的深色字反色。
import { SettingsStore } from '../store/SettingsStore';

export function noticeIsNight(): boolean {
  try {
    const mode = (SettingsStore.shared() as SettingsStore).getNightMode();
    if (mode === 2) {
      return true;
    }
    if (mode === 1) {
      return false;
    }
  } catch (e) {
  }
  return false;
}

function stripVerticalAlignStyle(html: string): string {
  try {
    return html.replace(new RegExp('\\s*style="[^"]*vertical-align:middle;[^"]*"', 'g'), '');
  } catch (e) {
    return html;
  }
}

function expandRem(html: string): string {
  try {
    return html.replace(new RegExp('[0-9]+\\.[0-9]+rem', 'g'), (m: string) => 'calc(' + m + ' * 10)');
  } catch (e) {
    return html;
  }
}

export function noticeHtmlBuild(night: boolean, title: string, subtitle: string,
  banner: string, content: string): string {
  let body = expandRem(stripVerticalAlignStyle(content));
  if (night) {
    const reverts: string[][] = [
      ['color:rgba(0,0,0,1)', 'color:rgba(255,255,255,1)'],
      ['color:rgba(17,17,17,1)', 'color:rgba(238,238,238,1)'],
      ['color:rgba(51,51,51,1)', 'color:rgba(204,204,204,1)'],
      ['color:rgba(57,59,64,1)', 'color:rgba(198,196,191,1)'],
      ['color:rgba(73,73,73,1)', 'color:rgba(182,182,182,1)'],
      ['color:rgba(85,85,85,1)', 'color:rgba(170,170,170,1)'],
      ['background-color: rgb(255, 215, 185)', 'background-color: rgb(0,40,70)'],
      ['background-color: rgb(254, 245, 231)', 'background-color: rgb(1,40,70)'],
      ['background-color:rgb(244, 244, 245)', 'background-color:rgba(11, 11, 10)']
    ];
    for (let i = 0; i < reverts.length; i++) {
      body = body.split(reverts[i][0]).join(reverts[i][1]);
    }
  }
  const textColor = night ? 'rgba(255,255,255,1)' : 'rgba(0,0,0,1)';
  const bgColor = night ? '#121212' : '#FFFFFF';
  const titleHtml = title.length === 0 ? '' : '<h3>' + title + '</h3>';
  const subHtml = subtitle.length === 0 ? '' : '<div class="sub">' + subtitle + '</div>';
  const bannerHtml = banner.length === 0 ? '' : '<img src="' + banner + '"/>';
  return '<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">' +
    '<style>body{margin:0;padding:14px;font-size:15px;line-height:1.7;color:' + textColor +
    ';background-color:' + bgColor + ';font-family:sans-serif;word-break:break-word;}' +
    'img{border:none;vertical-align:middle;width:100%;height:auto;}' +
    '.sub{opacity:.7;font-size:13px;margin-bottom:10px;}' +
    'table{width:100% !important;}</style></head><body>' +
    titleHtml + subHtml + bannerHtml + '<br>' + body + '</body></html>';
}
