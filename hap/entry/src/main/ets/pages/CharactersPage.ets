import { hilog } from '@kit.PerformanceAnalysisKit';
import { DeviceFp } from '../core/DeviceFp.ets';
// 我的角色（对应 Android「我的角色」页）：官方 character/list 卡片网格（头像/等级/元素/命座）
import { CharacterListResult, OfficialCharacter, elementName, fetchCharacterList } from '../core/Characters';
import { CookieStore } from '../store/CookieStore';
import { MiyouApi } from '../core/MiyouApi';

@Component
export struct CharactersPage {
  /** 由宿主 Index 传入：当前页签是否为本页（本页被选中时才拉取数据）。 */
  @Prop @Watch('onActive') active: boolean = false;
  @State loading: boolean = false;
  @State errorText: string = '';
  @State chars: Array<OfficialCharacter> = [];
  @State loadedOnce: boolean = false;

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
        await CookieStore.shared().ensureFreshTokens(true);
      } catch (e) {
        hilog.error(0xC0DE, 'CharPage', 'refresh threw');
      }
      const deviceId: string = CookieStore.deviceId();
      const deviceFp: string = CookieStore.deviceFp();
      let uid: string = CookieStore.roleUid() ?? '';
      let region: string = CookieStore.roleRegion() ?? '';
      try {
        const stokenCookie: string = CookieStore.stokenCookieStr();
        if (stokenCookie.length > 0) {
          const byStoken = await MiyouApi.fetchRolesByStokenResult(stokenCookie, deviceId, deviceFp);
          if (byStoken.roles.length > 0) {
            uid = byStoken.roles[0].uid;
            region = byStoken.roles[0].region;
          }
        }
        if (uid.length === 0) {
          const byCookie = await MiyouApi.fetchRolesResult(CookieStore.fullCookie(), deviceId);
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
      const cookie: string = CookieStore.recordCookieStr();
      const r: CharacterListResult = await fetchCharacterList(cookie, deviceId, deviceFp, uid, region, '');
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
        .fontSize(12).opacity(0.7)
      Text(c.constellation > 0 ? (c.constellation + '命') : ' ')
        .fontSize(11).opacity(0.55)
    }
    .width('100%')
    .padding(12)
    .borderRadius(16)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack() {
      Column() {
        Row() {
          Text('我的角色').fontSize(22).fontWeight(FontWeight.Bold).layoutWeight(1)
          if (this.chars.length > 0) {
            Text('共 ' + this.chars.length + ' 名角色').fontSize(13).opacity(0.6)
          }
        }
        .width('94%')
        .padding({ top: 12, bottom: 8 })

        if (this.loading) {
          Column({ space: 8 }) {
            LoadingProgress().width(40).height(40)
            Text('正在获取角色数据…').fontSize(14).opacity(0.7)
          }.width('100%').margin({ top: 80 })
        } else if (this.errorText.length > 0) {
          Column({ space: 10 }) {
            Text(this.errorText).fontSize(14).opacity(0.8).textAlign(TextAlign.Center)
            Button('重试').onClick(() => this.load())
          }.width('90%').margin({ top: 80 })
        } else if (this.chars.length === 0) {
          Text('暂无展示角色').fontSize(14).opacity(0.6).margin({ top: 80 })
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
    }
    .width('100%')
    .height('100%')
  }
}