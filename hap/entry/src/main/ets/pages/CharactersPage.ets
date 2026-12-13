import { DeviceFp } from '../core/DeviceFp.ets';
// 我的角色（对应 Android「我的角色」页）：官方 character/list 卡片网格 + 点击看详情面板
// （详情内容与 Android MainActivity.showCharPanel 同构：等级/稀有度/元素/命座/好感/武器/天赋/面板/圣遗物）
import {
  CharacterDetail,
  CharacterDetailResult,
  CharacterListResult,
  OfficialCharacter,
  RelicProperty,
  elementName,
  fetchCharacterDetail,
  fetchCharacterList
} from '../core/Characters';
import { CookieStore } from '../store/CookieStore';
import { MiyouApi } from '../core/MiyouApi';
import { PageHeading, PrimaryButton, SandCard, SectionHead, TextAction, avoidBottom } from './Ui';
import {
  CARD_PAD,
  F_BODY,
  F_CARD_TITLE,
  F_ROW_SUB,
  HEAD_RULE_GAP,
  HEAD_TO_CARD,
  RADIUS_CARD,
  RADIUS_FULL,
  W_BOLD,
  W_SEMIBOLD,
  MARGIN,
  CONTENT_MAX_WIDTH,
  bodyText,
  card,
  ink,
  isWide,
  paper,
  paperScrim,
  publishWidth,
  secondary,
  tertiary,
  well
} from './Theme';

/** 角色卡最小宽度（vp）：低于它就减列。固定 3 列时手机上每卡文字宽仅 70–100vp，
 * 「梦见月瑞希」「Lv.90 · 水」会被省略号吃掉（对齐 Android MIN_CARD_WIDTH_DP）。 */
const MIN_CARD_WIDTH_VP: number = 112;

/** 按网格实测宽度算列数：1–5 列。 */
function colsForWidth(widthVp: number): number {
  if (widthVp <= 0) {
    return 3;
  }
  const n: number = Math.floor((widthVp + HEAD_RULE_GAP) / (MIN_CARD_WIDTH_VP + HEAD_RULE_GAP));
  return Math.max(1, Math.min(5, n));
}

/** 列数 → Grid 的 columnsTemplate（等宽列）。 */
function columnTemplate(cols: number): string {
  const parts: string[] = [];
  for (let i = 0; i < cols; i++) {
    parts.push('1fr');
  }
  return parts.join(' ');
}

/** 数值去掉多余小数（对齐 Android trimNum：四舍五入到 1 位，整数不带 .0）。 */
function trimNum(v: number): string {
  const rounded: number = Math.round(v * 10) / 10;
  if (rounded === Math.floor(rounded)) {
    return Math.round(rounded).toString();
  }
  return rounded.toString();
}

/** 哪些是百分比词条：逐项枚举（28 元素精通是点数，不能按区间判定）。 */
function percentLike(type: number): boolean {
  if (type === 3 || type === 6 || type === 9 || type === 11) {
    return true;
  }
  if (type >= 20 && type <= 27) {
    return true;
  }
  if (type === 29 || type === 30 || type === 80 || type === 81) {
    return true;
  }
  if (type >= 40 && type <= 47) {
    return true;
  }
  return type >= 50 && type <= 56;
}

/** 面板属性单位换算（对齐 Android fmtPanel）。 */
function fmtPanel(value: string, type: number): string {
  const v: number = parseFloat(value);
  if (isNaN(v)) {
    return value.length > 0 ? value : '-';
  }
  if (!percentLike(type)) {
    return trimNum(v);
  }
  return trimNum(v <= 1 ? v * 100 : v) + '%';
}

/** 圣遗物词条换算：自带 '%' 的原样返回（对齐 Android fmtRelicValue）。 */
function fmtRelicValue(p: RelicProperty): string {
  if (p.value.indexOf('%') >= 0) {
    return p.value;
  }
  const v: number = parseFloat(p.value);
  if (isNaN(v)) {
    return p.value;
  }
  if (!percentLike(p.type)) {
    return trimNum(v);
  }
  return trimNum(v <= 1 ? v * 100 : v) + '%';
}

/** 拼角色详情纯文本：段落顺序与 Android showCharPanel 完全一致。 */
function buildCharDetail(c: OfficialCharacter, d: CharacterDetail | null): string {
  let s: string = '等级：' + c.level;
  if (c.rarity > 0) {
    s = s + '\n稀有度：（' + c.rarity + '★）';
  }
  const el: string = elementName(c.element);
  if (el.length > 0) {
    s = s + '\n元素：' + el;
  }
  s = s + '\n命之座：' + c.constellation;
  if (c.fetter > 0) {
    s = s + '\n好感度：' + c.fetter;
  }
  if (c.weaponName.length > 0) {
    s = s + '\n\n武器：' + c.weaponName + ' Lv.' + c.weaponLevel;
    if (c.weaponRarity > 0) {
      s = s + '  （' + c.weaponRarity + '★）';
    }
    if (c.weaponAffix > 1) {
      s = s + '  ' + c.weaponAffix + '精';
    }
  }
  if (d === null) {
    return s + '\n\n面板、圣遗物与天赋加载中…';
  }
  if (d.skills.length > 0) {
    s = s + '\n\n天赋：';
    for (let i = 0; i < d.skills.length; i++) {
      s = s + '\n· ' + d.skills[i].name + ' Lv.' + d.skills[i].level;
    }
  }
  if (d.properties.length > 0) {
    s = s + '\n\n面板：';
    for (let i = 0; i < d.properties.length; i++) {
      const p = d.properties[i];
      s = s + '\n· ' + p.name + ' ' + fmtPanel(p.total, p.type);
      const add: number = parseFloat(p.add);
      if (!isNaN(add) && add > 0) {
        s = s + '（' + fmtPanel(p.base, p.type) + '+' + fmtPanel(p.add, p.type) + '）';
      }
    }
  }
  s = s + '\n\n圣遗物：';
  if (d.relics.length === 0) {
    const names: Array<string> = [];
    for (let i = 0; i < c.reliquaryNames.length; i++) {
      const n: string = c.reliquaryNames[i];
      if (n.length > 0 && names.indexOf(n) < 0) {
        names.push(n);
      }
    }
    if (names.length === 0) {
      s = s + '未装备圣遗物';
    } else {
      for (let i = 0; i < names.length; i++) {
        s = s + '\n· ' + names[i];
      }
    }
    return s;
  }
  for (let i = 0; i < d.relics.length; i++) {
    const r = d.relics[i];
    s = s + '\n· ' + (r.posName.length > 0 ? r.posName : '圣遗物');
    if (r.setName.length > 0) {
      s = s + '  ' + r.setName;
      if (r.rarity > 0) {
        s = s + '（' + r.rarity + '★）';
      }
    } else if (r.rarity > 0) {
      s = s + '（' + r.rarity + '★）';
    }
    if (r.level > 0) {
      s = s + '  +' + r.level;
    }
    if (r.main !== null) {
      s = s + '\n      ' + r.main.name + '  ' + fmtRelicValue(r.main);
    }
    for (let j = 0; j < r.subs.length; j++) {
      s = s + '\n      ' + r.subs[j].name + '  ' + fmtRelicValue(r.subs[j]);
    }
  }
  return s;
}

@Component
export struct CharactersPage {
  /** 由宿主 Index 传入：当前页签是否为本页（本页被选中时才拉取数据）。 */
  @Prop @Watch('onActive') active: boolean = false;
  /** 主页背景图状态（Index 发布到 AppStorage）：有图时标题需加深色底衬。 */
  @StorageProp('bg_source') bgSource: number = 0;
  @StorageProp('is_wide') wide: boolean = false;
  @State loading: boolean = false;
  @State errorText: string = '';
  @State chars: Array<OfficialCharacter> = [];
  /** 角色卡列数：按网格实测宽度算，每卡至少 MIN_CARD_WIDTH_VP，避免窄卡把名字截成省略号。 */
  @State gridCols: number = 3;
  @State loadedOnce: boolean = false;
  // 角色详情浮层（点击卡片打开）
  @State panelVisible: boolean = false;
  @State panelTitle: string = '';
  @State panelBody: string = '';
  private details: Map<number, CharacterDetail> = new Map<number, CharacterDetail>();
  private cookie: string = '';
  private deviceId: string = '';
  private deviceFp: string = '';
  private uid: string = '';
  private region: string = '';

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
      // cookie_token 短效，先静默续期再查（-100 的主要根因）
      try {
        await DeviceFp.ensure(CookieStore.shared());
        await CookieStore.shared().ensureFreshTokens();
      } catch (e) {
      }
      this.deviceId = CookieStore.deviceId();
      this.deviceFp = CookieStore.deviceFp();
      let uid: string = CookieStore.roleUid() ?? '';
      let region: string = CookieStore.roleRegion() ?? '';
      try {
        const stokenCookie: string = CookieStore.stokenCookieStr();
        if (stokenCookie.length > 0) {
          const byStoken = await MiyouApi.fetchRolesByStokenResult(stokenCookie, this.deviceId, this.deviceFp);
          if (byStoken.roles.length > 0) {
            uid = byStoken.roles[0].uid;
            region = byStoken.roles[0].region;
          }
        }
        if (uid.length === 0) {
          const byCookie = await MiyouApi.fetchRolesResult(CookieStore.fullCookie(), this.deviceId);
          if (byCookie.roles.length > 0) {
            uid = byCookie.roles[0].uid;
            region = byCookie.roles[0].region;
          }
        }
      } catch (e) {
      }
      if (uid.length === 0) {
        this.errorText = '尚未绑定游戏角色，请先在登录页添加账号';
        this.chars = [];
        return;
      }
      this.uid = uid;
      this.region = region;
      this.cookie = CookieStore.recordCookieStr();
      const r: CharacterListResult = await fetchCharacterList(this.cookie, this.deviceId, this.deviceFp,
        uid, region, '');
      if (!r.ok) {
        this.errorText = r.message.length > 0 ? ('查询失败：' + r.message) : '查询失败';
        this.chars = [];
        return;
      }
      this.chars = r.characters;
      this.loadedOnce = true;
    } catch (e) {
      this.errorText = '网络错误，请点击重试';
    } finally {
      this.loading = false;
    }
  }

  /** 点击角色卡：已缓存详情直接展示，否则先开浮层再补拉面板/圣遗物/天赋。 */
  async openChar(c: OfficialCharacter): Promise<void> {
    this.panelTitle = c.name + ' · Lv.' + c.level;
    this.panelVisible = true;
    const cached: CharacterDetail | undefined = this.details.get(c.id);
    if (cached !== undefined) {
      this.panelBody = buildCharDetail(c, cached);
      return;
    }
    this.panelBody = buildCharDetail(c, null);
    if (this.cookie.length === 0) {
      this.panelBody = buildCharDetail(c, null) + '\n\n（还没有取到登录凭证，请先回首页刷新一次）';
      return;
    }
    try {
      const ids: Array<number> = [c.id];
      const res: CharacterDetailResult = await fetchCharacterDetail(this.cookie, this.deviceId, this.deviceFp,
        this.uid, this.region, ids, '');
      if (!res.ok) {
        const why: string = res.message.length > 0 ? ('：' + res.message) : '';
        this.panelBody = buildCharDetail(c, null) +
          '\n\n（详情获取失败 retcode=' + res.retcode + why + '）';
        return;
      }
      const d: CharacterDetail | undefined = res.details.get(c.id);
      if (d !== undefined) {
        this.details.set(c.id, d);
      }
      this.panelBody = buildCharDetail(c, d === undefined ? null : d);
    } catch (e) {
      this.panelBody = buildCharDetail(c, null) + '\n\n（详情获取失败，请稍后重试）';
    }
  }

  /** 角色卡：沙卡 + 圆形头像 + 名称 / 等级元素 / 命座；整卡可点开详情。 */
  @Builder
  charCard(c: OfficialCharacter) {
    Column() {
      SandCard({ onImage: this.bgSource !== 0 }) {
        Column({ space: 4 }) {
          Image(c.image)
            .width(64)
            .height(64)
            .borderRadius(RADIUS_FULL)
            .objectFit(ImageFit.Cover)
            .backgroundColor(well())
          // 窄卡先缩字号再省略，保证「梦见月瑞希」「Lv.90 · 水」整行可读
          Text(c.name)
            .fontSize(F_CARD_TITLE)
            .minFontSize(F_ROW_SUB)
            .maxFontSize(F_CARD_TITLE)
            .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
            .fontWeight(W_SEMIBOLD)
            .fontColor(ink())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('Lv.' + c.level + (elementName(c.element).length > 0 ? ' · ' + elementName(c.element) : ''))
            .fontSize(F_ROW_SUB)
            .minFontSize(11)
            .maxFontSize(F_ROW_SUB)
            .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
            .fontColor(secondary())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(c.constellation > 0 ? (c.constellation + '命') : ' ')
            .fontSize(F_ROW_SUB)
            .fontColor(tertiary())
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%')
    .onClick(() => {
      this.openChar(c);
    })
  }

  build() {
    Stack() {
      Column() {
        Column() {
          PageHeading({
            title: '我的角色',
            trailing: this.chars.length > 0 ? ('共 ' + this.chars.length + ' 名角色') : '',
            onImage: this.bgSource !== 0
          })
          SectionHead({
            title: '角色列表',
            count: this.chars.length > 0 ? (this.chars.length + ' 名') : ''
          })

          Scroll() {
            if (this.loading) {
              SandCard({ onImage: this.bgSource !== 0 }) {
                Column({ space: 8 }) {
                  LoadingProgress()
                    .width(40)
                    .height(40)
                    .color(secondary())
                  Text('正在获取角色数据…')
                    .fontSize(F_BODY)
                    .fontColor(secondary())
                }
                .width('100%')
                .padding({ top: 40, bottom: 40 })
              }
            } else if (this.errorText.length > 0) {
              SandCard({ onImage: this.bgSource !== 0 }) {
                Column({ space: 12 }) {
                  Text(this.errorText)
                    .fontSize(F_BODY)
                    .fontColor(bodyText())
                    .textAlign(TextAlign.Center)
                    .width('100%')
                  PrimaryButton({
                    label: '重试',
                    onTap: () => {
                      this.load();
                    }
                  })
                }
                .width('100%')
                .padding({ top: 24, bottom: 24 })
              }
            } else if (this.chars.length === 0) {
              SandCard({ onImage: this.bgSource !== 0 }) {
                Text('暂无展示角色')
                  .fontSize(F_BODY)
                  .fontColor(secondary())
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 40, bottom: 40 })
              }
            } else {
              Grid() {
                ForEach(this.chars, (c: OfficialCharacter) => {
                  GridItem() {
                    this.charCard(c)
                  }
                }, (c: OfficialCharacter) => c.id.toString())
              }
              .columnsTemplate(columnTemplate(this.gridCols))
              .columnsGap(HEAD_RULE_GAP)
              .rowsGap(HEAD_RULE_GAP)
              .width('100%')
              .onAreaChange((_old: Area, area: Area) => {
                const cols = colsForWidth(area.width as number);
                if (cols !== this.gridCols) {
                  this.gridCols = cols;
                }
              })
            }
          }
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
          .layoutWeight(1)
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: this.wide ? CONTENT_MAX_WIDTH : 99999 })
        .padding({ left: MARGIN, right: MARGIN, bottom: avoidBottom() })
        .onAreaChange((_old: Area, area: Area) => {
          publishWidth(area.width as number);
        })
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(this.bgSource !== 0 ? paperScrim() : paper())

      // 角色详情浮层：封面点击关闭，内容可长按复制
      if (this.panelVisible) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Black)
            .opacity(0.4)

          Column({ space: HEAD_TO_CARD }) {
            Row() {
              Text(this.panelTitle)
                .fontSize(F_CARD_TITLE)
                .fontWeight(W_BOLD)
                .fontColor(ink())
                .layoutWeight(1)
              TextAction({
                label: '关闭',
                onTap: () => {
                  this.panelVisible = false;
                }
              })
            }
            .width('100%')

            Scroll() {
              Text(this.panelBody)
                .fontSize(F_BODY)
                .fontColor(bodyText())
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
            }
            .scrollBar(BarState.Auto)
            .layoutWeight(1)
            .align(Alignment.TopStart)
          }
          .width('92%')
          .constraintSize({ maxWidth: this.wide ? CONTENT_MAX_WIDTH : 99999 })
          .height('74%')
          .padding(CARD_PAD)
          .borderRadius(RADIUS_CARD)
          .backgroundColor(card())
        }
        .width('100%')
        .height('100%')
        .onClick(() => {
          this.panelVisible = false;
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
