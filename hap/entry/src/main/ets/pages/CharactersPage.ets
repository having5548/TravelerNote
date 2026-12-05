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
import { CARD_RADIUS, PageHeading, themeAccent } from './Ui';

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
  @State loading: boolean = false;
  @State errorText: string = '';
  @State chars: Array<OfficialCharacter> = [];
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

  @Builder
  charCard(c: OfficialCharacter) {
    Column({ space: 4 }) {
      Image(c.image)
        .width(64)
        .height(64)
        .borderRadius(32)
        .objectFit(ImageFit.Cover)
        .backgroundColor('#33888888')
      Text(c.name).fontSize(14).fontWeight(FontWeight.Medium).maxLines(1)
      Text('Lv.' + c.level + (elementName(c.element).length > 0 ? ' · ' + elementName(c.element) : ''))
        .fontSize(12).opacity(0.75)
      Text(c.constellation > 0 ? (c.constellation + '命') : ' ')
        .fontSize(11).opacity(0.75)
    }
    .width('100%')
    .padding(12)
    .borderRadius(16)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {
      this.openChar(c);
    })
  }

  build() {
    Stack() {
      Column() {
        PageHeading({
          title: '我的角色',
          trailing: this.chars.length > 0 ? ('共 ' + this.chars.length + ' 名角色') : '',
          onImage: this.bgSource !== 0,
          widthPct: '94%'
        })

        if (this.loading) {
          Column({ space: 8 }) {
            LoadingProgress().width(40).height(40)
            Text('正在获取角色数据…').fontSize(14).opacity(0.8)
          }.width('100%').margin({ top: 80 })
        } else if (this.errorText.length > 0) {
          Column({ space: 10 }) {
            Text(this.errorText).fontSize(14).opacity(0.9).textAlign(TextAlign.Center)
            Button('重试').onClick(() => this.load())
          }.width('90%').margin({ top: 80 })
        } else if (this.chars.length === 0) {
          Text('暂无展示角色').fontSize(14).opacity(0.8).margin({ top: 80 })
        } else {
          Scroll() {
            Grid() {
              ForEach(this.chars, (c: OfficialCharacter) => {
                GridItem() {
                  this.charCard(c)
                }
              }, (c: OfficialCharacter) => c.id.toString())
            }
            .columnsTemplate('1fr 1fr 1fr')
            .columnsGap(8)
            .rowsGap(8)
            .width('94%')
          }
          .scrollBar(BarState.Auto)
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')

      // 角色详情浮层：封面点击关闭，内容可长按复制
      if (this.panelVisible) {
        Column() {
          Column({ space: 12 }) {
            Row() {
              Text(this.panelTitle).fontSize(18).fontWeight(FontWeight.Bold).layoutWeight(1)
              Text('关闭')
                .fontSize(14)
                .fontColor(themeAccent())
                .padding({ left: 8, right: 4, top: 4, bottom: 4 })
                .onClick(() => {
                  this.panelVisible = false;
                })
            }
            .width('100%')

            Scroll() {
              Text(this.panelBody)
                .fontSize(14)
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
            }
            .scrollBar(BarState.Auto)
            .layoutWeight(1)
            .align(Alignment.TopStart)
          }
          .width('92%')
          .height('74%')
          .padding(20)
          .borderRadius(CARD_RADIUS)
          .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#66000000')
        .onClick(() => {
          this.panelVisible = false;
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
