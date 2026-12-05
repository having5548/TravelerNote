# 旅行者便签 · TravelerNote

米游社登录 + 原神签到 + 实时便签 + 祈愿分析工具，一套代码逻辑覆盖三个平台：

| 平台 | 产物 | 要求 |
| --- | --- | --- |
| Android | `TravelerNote-v<版本>.apk` | Android 11（API 30）及以上 |
| HarmonyOS | `TravelerNote-hap-<版本>-signed.hap` | HarmonyOS 5.0.0(12) 及以上 |
| 手表 | `traveler-note-watch` 快应用（rpk） | REDMI Watch 5 / Vela，需 AstroBox 安装 |

> **游戏签到（原神 luna）是自动的**：打开 App 就跑，奖励通过游戏内邮件发放。
> **社区（论坛）签到是手动的**：只在首页点「社区签到」按钮时执行，**绝不会自动触发**；
> 自动流程只调用只读接口查询今日是否已签。

> ⚠️ **本项目是非官方第三方工具**：与米哈游 / 上海米哈游影铁科技有限公司及其关联公司
> **没有任何关系，也未获得任何形式的授权、认可或支持**。「米游社」「原神」等名称、商标、
> 游戏素材及相关接口的权利均归米哈游所有，本项目仅出于个人学习与技术研究目的而使用。
> 自动签到可能违反米哈游的服务条款并带来账号风险，**使用后果由使用者自行承担**。

## 功能

### 首页

- 打开 App 自动执行原神游戏每日签到；已签到 / 首次绑定 / 需要验证都会在状态行说明
- 「社区签到」按钮：**手动**执行米游社社区（论坛）签到，按钮下显示今日是否已完成
- 「米游币」卡片：今日已得 / 还能得多少，任务全部完成时给出提示
- **实时便签**：原粹树脂（回满时刻 + 剩余时间）、洞天宝钱、探索派遣、每日委托，一行一个信息点
- **旅行日历**：按"本月第 N 次签到"列出每天能领的奖励（图标 + 数量），已领取 / 今日 / 未领取三种状态可辨
- **补签**：本月漏签时显示漏签天数与消耗米游币数量，确认后补签（花米游币）

### 我的角色

- 走米游社官方 `character/list` 接口，不再依赖任何第三方角色库
- 三列网格卡片：圆形头像 + 名字 + 等级·元素 + 命之座；点开详情面板看武器、天赋、圣遗物与面板属性
- 元素字段兼容官方新格式（接口已从数字改为 `Cryo`/`Hydro` 等英文名，两端都做了归一化）
- 风控（retcode 5003）与人机验证（1034）有明确文案，不会只显示"获取失败"

### 游戏资讯

- 五个分类页签：游戏公告 / 游戏进行活动 / 当前进行卡池 / 千星奇域活动 / 其他
- 活动条目显示起止时间与剩余天数，卡池条目按类型（角色 / 武器）分组
- 公告正文在应用内 WebView 打开，已适配背景与主题色；拦截"打开 App / 下载安装包"的跳转

### 祈愿分析

- 四种导入方式：**SToken 增量刷新**（只取比本地新的记录）、**全量更新**、**UIGF 导入**、**UIGF 导出**（标准 UIGF v4.0.0）
- 按卡池分组统计：总抽数、五星数、平均出金抽数、UP 平均抽数、最非 / 最欧
- 每张卡池卡显示**已垫 N 抽 / 四星已垫 N**、卡池起止日期、五星记录（UP / 歪 / 保底标记）
- 概率预测：硬保底、期望剩余抽数、10 抽内出金概率（按官方基础概率与软保底曲线推算）
- UP 判定对齐胡桃工具箱：常驻五星名单内记「歪」，UP 平均按大保底周期口径累计
- 五星物品图标随卡池轮换，物品图标来自米游社观测枢静态资源

### 更多

- **旅行工具**（仅 Android）：应用内内嵌米游社官方工具箱网页，不新开 Activity、不跳浏览器；
  UA 伪装成米游社 App、注入已缓存 Cookie 与 `MiHoYoJSInterface` 桥，战绩 / 祈愿 / 通行证页面无需二次登录
- **手表同步**（仅 Android）：把实时便签推给手表，手表打开应用自动来取
- **设置**：主题强调色（6 色；Android 另有「跟随壁纸」动态取色，鸿蒙回落到蓝色）、暗夜模式、
  软件背景（无 / 每日随机图 / 必应每日一图）、背景材质（磨砂 / 亚克力，各自可调程度，仅 Android）、
  无感验证、清除缓存、账号管理
- **免责声明**：设置内独立只读页

> 鸿蒙版「更多」目前只有 祈愿分析 / 设置 / 免责声明 三个入口，旅行工具与手表同步尚未挂出。

### 首次启动

- 引导页展示完整免责声明与隐私政策，**必须手动输入同意语**才能继续（鸿蒙版同意语为「我同意上述条款」，安卓版为完整长句）
- 不同意直接退出应用

### 通用

- 全面屏 / 状态栏沉浸；底部导航与顶栏在背景图下自动提高对比度（鸿蒙版随背景切换文字与图标配色）
- 平板适配（宽屏单列，仅 Android，见 `res/values-sw600dp`）
- release 包开启 R8 混淆与资源裁剪（Android）；鸿蒙端混淆开关见 `hap/entry/build-profile.json5`

## 双端差异

| 能力 | Android | HarmonyOS |
| --- | --- | --- |
| 首页签到 / 便签 / 日历 / 补签 | ✅ | ✅ |
| 我的角色（官方接口） | ✅ | ✅ |
| 游戏资讯（公告 / 活动 / 卡池） | ✅ | ✅ |
| 祈愿分析（SToken / UIGF） | ✅ | ✅ |
| 旅行工具（内嵌网页） | ✅ | 页面组件已移植，暂未挂入口 |
| 手表同步 | ✅ | ❌ |
| 背景材质（磨砂 / 亚克力可调） | ✅ | 仅背景图 + 遮罩 |
| 无感验证（打码接口） | ✅ | ✅ |

## 登录与凭证

- **扫码登录**：passport `createQRLogin` 生成二维码（本地渲染），轮询 `queryQRLoginStatus` 直到确认，取得 stoken。
- **手机号登录**：RSA 加密手机号 → `createLoginCaptcha` 发短信 → `loginByMobileCaptcha` 登录。
- **人机验证（AIGIS）**：接口返回 `x-rpc-aigis` 时弹网页完成极验，回传 `session_id;base64(validate)` 后重试。
- **签到验证码**：`signLuna` 返回 `data.success == 1` 视为需要验证；先尝试「无感验证」（设置里开启并配置 **https** 打码接口），
  失败或未配置则弹网页手动完成，再带 `x-rpc-challenge / x-rpc-validate / x-rpc-seccode` 重试。
- **游戏签到（自动）**：`event/luna/sign`，打开 App 即执行；`event/luna/info` 的 `is_sign` / `first_bind` 决定后续动作。
- **社区签到（手动）**：`apihub/app/api/signIn`（gids=2）；遇 1034 走 `misc/api/createVerification` → 极验 →
  `misc/api/verifyVerification` 换 challenge 后重试。今日是否已签用只读接口 `getUserMissionsState`（mission 58）判断。
- **签到奖励日历**：`event/luna/home` 返回本月每天奖励（`icon/name/cnt`），配合 `total_sign_day` / `is_sign` 标出进度。
- **补签**：`event/luna/resign_info` 查漏签天数与消耗，`event/luna/resign` 提交（消耗米游币）。
- 凭证归一化：`stoken → cookie_token / ltoken`，存于应用私有存储（Android SharedPreferences / 鸿蒙 Preferences，均已排除备份）。
- **多账号**：每账号独立凭证、设备指纹全局共用；老单账号数据自动迁移。
- **战绩（深境螺旋 / 幻想真境剧诗）**：`api-takumi-record` 的 `spiralAbyss` / `role_combat`；
  DS 用 X4 盐 Gen2，参与签名的 query 按字母序重排。设备指纹按
  [Snap.Hutao](https://github.com/DGP-Studio/Snap.Hutao)（MIT）的流程处理：先本地随机 13 位 hex，
  再经 `public-data-api/device-fp/api/getFp` 注册并缓存 7 天 —— 未经注册的指纹容易被风控判为异常环境并返回 `retcode 5003`。
- **接口版本号很关键**：`x-rpc-app_version` 等常量（BBS 2.106.2 / record 2.95.1 等）与官方客户端不一致会直接 5003。

## 手表同步（Android）

- 手机端通过小米穿戴互联（Wearable SDK）应答手表的取数请求，**手机不主动推送**：
  手表打开应用、点右上角刷新，或距上次同步超过 4 小时时会自动来取最新数据
- 单条消息携带最多 **5 个账号**（v3 协议，同时保留 v2 顶层字段兼容旧手表端）；全程只读，绝不触发签到
- 三种保活方式：**磁贴（无感）** / **常驻通知** / **Shizuku 守护**（服务被杀后由看门狗以 shell 权限拉起）
- 自检面板直接列出前台服务、通知权限、电池优化白名单、精确闹钟、Shizuku 授权、最近同步等状态
- 手表端是 Vela JS 快应用（`watchapp/`），包名与签名必须与手机端一致才能配对

## 构建与签名

### Android

环境要求：**JDK 17**（AGP 8.5.2 不支持 JDK 21+）、Android SDK（`platforms/android-34`、`build-tools/34.0.0`）、Gradle 8.7（仓库内已含 wrapper）。

签名信息从仓库根目录的 `keystore.properties` 读取（**该文件不入库**，需自行创建；缺失时 release 退回"不签名"构建，便于在没有密钥的机器上做编译检查）：

```properties
storeFile=release.keystore
storePassword=<口令>
keyAlias=traveler
keyPassword=<口令>
```

```powershell
$env:JAVA_HOME = "C:\Program Files\Java\jdk-17.0.4.1"
"sdk.dir=C:/Android/Sdk" | Out-File -Encoding ascii local.properties
.\gradlew.bat assembleRelease --console=plain
```

打包完成后 `copyReleaseApkToRepo` 会自动把签名包复制到**工作区根目录（项目目录的上一级）的 `apk-release/`**：

| 位置 | 说明 |
| --- | --- |
| `app/build/outputs/apk/release/app-release.apk` | Gradle 原始产物（已签名、已混淆裁剪） |
| `../apk-release/app-release.apk` | 自动复制出来的分发用 APK |
| `../apk-release/TravelerNote-v<版本>.apk` | 带版本号的历史留存包（每个版本都留，脚本不删除任何旧包） |

### HarmonyOS

需要 DevEco Studio 或命令行工具（`hvigorw`）与 HarmonyOS SDK。构建：

```powershell
cd hap
hvigorw assembleHap --mode module -p product=default --no-daemon
```

未签名的 HAP 在 `hap/entry/build/default/outputs/default/entry-default-unsigned.hap`，用 `hap-sign-tool` 本地签名：

```powershell
java -jar <sdk>/default/openharmony/toolchains/lib/hap-sign-tool.jar sign-app `
  -mode localSign -keyAlias app -keyPwd <口令> `
  -keystoreFile hap/sign/sign.p12 -keystorePwd <口令> `
  -appCertFile hap/sign/app-cert.pem -profileFile hap/sign/tn-debug.p7b `
  -signAlg SHA256withECDSA `
  -inFile hap/entry/build/default/outputs/default/entry-default-unsigned.hap `
  -outFile hap/sign/TravelerNote-<版本>-signed.hap
```

安装到真机：`hdc install -r hap/sign/TravelerNote-<版本>-signed.hap`。
`hap/sign/` 整个目录不入库（`.gitignore` 已排除），签名材料需自行准备。

### 手表端

```powershell
cd watchapp
npm install
npm run build     # node scripts/prebuild.js && aiot build
npm run release   # 产出 rpk，用 AstroBox 安装到手表
```

`scripts/prebuild.js` 会把 `src/manifest.json` 的版本号与构建时间写进 `src/common/buildinfo.js`，设置页显示的版本号由此而来。

### 发版流程

1. 双端同步改版本号：Android `app/build.gradle.kts` 的 `versionCode` / `versionName`，鸿蒙 `hap/AppScope/app.json5` 的同名字段
2. 在 `update.md` 顶部新增该版本段落
3. 分别构建、签名、装机自测
4. 提交 → 打 tag `v<版本>` → `git push origin main` 与 `git push origin v<版本>`
5. 建 GitHub Release，**同时上传 APK 与已签名 HAP**

## 安全与隐私

- 凭证保存在应用私有目录，`allowBackup=false`，已从备份 / 迁移规则中排除
- Android 全局禁用明文流量（`usesCleartextTraffic=false`），因此**打码接口只支持 https**；设置页对非 https 地址直接报错
- 不包含统计、广告或崩溃上报 SDK。网络请求只发生在你的设备与下列服务器之间：米哈游官方接口（`*.mihoyo.com` / `*.miyoushe.com`）、
  背景图来源（每日随机图 `t.alcy.cc`、必应每日一图 `www.bing.com`）、以及你自行配置的打码接口
- 角色数据来自米游社官方接口；祈愿物品图标取自米游社观测枢静态资源
- 接口地址与盐以 base64 形式落盘，仅提高静态扫描成本，**不等于加密**，反编译后可直接还原
- Android release 启用 `minifyEnabled` + `shrinkResources`，规则见 `app/proguard-rules.pro`，并移除所有 `android.util.Log` 输出

## 目录结构

```
app/                        Android 端（Kotlin + Material 3，包名 com.traveler.miyou）
  src/main/java/com/traveler/miyou/
    net/                    DS 签名、接口常量、HTTP、RSA、模型与解析、API、无感验证、背景图、图片缓存
    store/                  凭证与设备标识、账号、设置、祈愿记录与统计
    ui/                     主页、登录、验证码 WebView、设置、祈愿分析、工具页、手表同步、引导页
    watch/                  手表同步：Wearable 通道、前台保活服务、磁贴、Shizuku 守护、看门狗
  src/main/res/             布局、矢量图标、主题、自适应图标、sw600dp 平板资源、values-night

hap/                        HarmonyOS 端（ArkTS / ArkUI，bundleName 同为 com.traveler.miyou）
  entry/src/main/ets/
    core/                   与 Android net/ 一一对应的接口层（DS、API、模型、角色、祈愿、资讯、日历）
    store/                  凭证、账号、设置、祈愿记录与统计
    pages/                  首页、我的角色、游戏资讯、祈愿分析、登录、设置、引导、验证码、工具页、背景层
    entryability/           入口 Ability：主题色、暗夜模式、全屏与避让区

watchapp/                   手表端（Vela JS 快应用，REDMI Watch 5）
  src/pages/index/          便签主页面（多账号、离线缓存、本地树脂推算）
  src/pages/settings/       手表设置（默认账号、刷新间隔）
  scripts/prebuild.js       把版本号与构建时间写进 buildinfo.js

update.md                   更新日志（每个版本的变更）
LICENSE                     GPL-3.0 全文
```

## 免责声明

- 本项目为**非官方**第三方工具，与米哈游 / 上海米哈游影铁科技有限公司及其关联公司**无任何关联**，
  未获得任何形式的授权、认可或支持。「米游社」「原神」等名称、商标、游戏素材及相关接口的权利均归米哈游所有。
- 本项目仅供**个人学习与技术研究**使用；**禁止**任何商业用途、二次售卖、代练代签牟利或大规模自动化操作。
- 自动签到、自动完成社区任务等行为**可能违反米哈游的服务条款**，可能导致账号被限制、冻结或封禁。
  **请自行评估风险，一切后果由使用者自行承担**；作者不对任何账号损失、数据丢失或封禁负责。
- 应用不会收集或上传你的账号密码，登录凭证仅保存在本机应用私有目录中。
- 若本项目无意中侵犯了你的权益，请通过 Issue 联系，核实后会立即删除相关内容或下架本仓库。
- **下载、安装或使用本项目（包括 Release 中的 APK / HAP / rpk）即表示你已阅读、理解并同意上述全部内容。**
  如果你不同意，请不要使用。

## 许可证

本项目基于 **GNU General Public License v3.0** 发布，许可证全文见 [LICENSE](LICENSE)。

```
Copyright (C) 2026 having5548

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.
```

GPL-3.0 授予你对**代码**自由使用、修改与再分发的权利，但**不免除**上面「免责声明」中的
使用限制与风险提示。再分发（包括修改后发布）时请保留版权声明、许可证全文与本免责声明，
并同样以 GPL-3.0 开放源代码。
