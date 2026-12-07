# Annona

**盯油价，也盯开奖。** 一个常驻 macOS 菜单栏的油价看板 + 彩票开奖与追号比对工具。

> 拉丁语 *annona* —— 古罗马的粮价管理体系。罗马专设 `praefectus annonae` 掌管全城的粮食供应与价格稳定。
> 两千年前那个官职盯的是面包价格，今天这个 App 盯的是两件日常小事：加的那箱油什么时候变，关注的号码有没有开奖。

---

## 范围：油价 + 彩票追号

它曾经是「生活行情看板」——油价、金价、汇率、LPR 一起看。后来砍掉了金价、汇率和 LPR，把精力放在能把细节做深的地方：
油价的调价窗口、全国对比、成本测算、提醒，以及彩票开奖结果与本机追号比对。

彩票部分是 **2026-12-02** 加入的**独立追号分页**（双色球 / 大乐透），入口在首页彩票卡的「全部」或右键菜单「彩票追号…」。
首页只有两张卡：**油价卡**（四标号 + 调价窗口 + 全国横向对比 + 免责与数据日期）和 **彩票追号卡**（两彩种最新开奖与自己的追号/中奖状态）。
全国对比与免责都是油价的一部分，收在同一张卡里，不单独占段落；彩票的完整管理（添加、删除、启停、历史比对）仍在分页里。
这一页只做「看官方开奖结果 + 比对我的号码」，不提供购彩入口，也不做号码预测。

---

## 现在能跑什么

- **菜单栏常驻**：默认显示 `92# ¥8.02`，也可切成 18pt 单色 Logo；启动先渲染本地缓存，再联网刷新
- 左键开面板、右键给立即刷新 / 设置 / 彩票追号 / 退出（无 Dock 图标时必须有地方能关掉它）
- 开机自动启动（设置页开关，用 `SMAppService`）；需要 macOS 15+
- 面板高度随内容自适应：放得下就把窗口拉到正好装下、不滚动；只有内容超过屏幕安全高度才滚动（自建 `NSStatusItem + NSPopover`，不用 `MenuBarExtra`——它的窗口高度首次显示后就定死）
- **31 个省级行政区**，按七大地理分区选择（不再只有北上广几个）
- **四个标号**：92# / 95# / 98# / 0# 柴油，带涨跌
- **可定制**：设置页按「数据与显示 / 菜单栏 / 提醒与启动 / 我的车 / 软件更新 / 关于」分类，数据类目下钻后再逐项设置；油价标号（92/95/98/0/调价）与彩票彩种（双色球/大乐透）都能单独开关，隐藏后首页、菜单栏轮播、自动核对一起停止；还可选 1–3 个菜单栏轮播项与间隔，或切换成单色 Logo 图标，配置持久化
- **调价日提醒**：可选开启，调价生效当天提醒一次（需系统通知授权）
- **彩票追号**：首页卡片直接看两彩种最新开奖与追号中奖状态；分页管理单式号码、每期自动核对（可选提醒）
- **最近 100 期开奖记录**：彩票页「最近开奖」右侧进入，按期号 / 开奖日期 / 开奖号码 / 一等奖展示；列头固定、懒加载、支持彩种切换，空数据与异常都有明确提示
- **自动更新**：开启「启动时自动检查」后，每次启动都会在数据首刷完成并延迟 3 秒后查一次；发现新版后自动下载、校验并安装，完成后重启（设置页可关，失败保留下载页兜底）
- **调价窗口**：距下次调价还有几天、下次是哪天、上次调了多少
- **全国横向对比**：本省 92# 在全国 31 省中排第几高、比最低/最高省差多少
- **历史曲线**：近期调价的真实价格走势，界面标注数据源实际返回的次数（不是模拟的）
- **调价历史**：近 10 次调价的日期与结果（涨/跌/搁浅）
- **加油成本测算**：按你的油箱容量和百公里油耗，算加满一箱多少钱、每公里油费、本次调价省了多少
- 六态状态机：`live / delayed / closed / nochange / stale / unavailable`
- 数据日期可见，源滞后一天以上探针会报错

---

## 构建与运行

需要 macOS 15+ 与 Xcode 命令行工具。

```bash
# 1. 编译
swift build

# 2. 打包成 .app 并 ad-hoc 签名
./scripts/build-app.sh release

# 顺带产出 dmg + zip 到 outputs/（发版用）
ANNONA_MAKE_DMG=1 ./scripts/build-app.sh release

# 3. 运行
open build/Annona.app
```

启动后**没有 Dock 图标**，图标在菜单栏右侧。

### 发版

一条命令搞定（检查 → 测试 → 打 tag → 构建 → 推送 → 建 Release）：

```bash
./scripts/release.sh 0.5.0
```

它会：校验分支/工作区/gh 登录/tag 冲突 → 跑单元测试 → 打 `v0.5.0` tag
→ 构建并**挂载验证** dmg（版本号 + Applications 软链）→ 推送 main 与 tag
→ `gh release create` 上传产物。任何一步失败就停，不会带病继续。

```bash
./scripts/release.sh 0.5.0 --dry-run          # 只检查，不改任何东西
./scripts/release.sh 0.5.0 --notes-file n.md  # 用自定义 Release Notes
./scripts/release.sh 0.5.0 --disable-sandbox  # 受限环境（SwiftPM 沙箱起不来）
```

> **续跑**：如果 tag 推上去了但 Release 没建成（例如 gh 未授权），
> 只要 tag 仍指向当前 HEAD，重跑同一条命令即可，会跳过建 tag 继续发。

版本号也**自动来自 git tag**，不用手改 `Info.plist`：

| Info.plist 键 | 来源 |
|---|---|
| `CFBundleShortVersionString` | 最近一个 tag（`v0.1.0` → `0.1.0`） |
| `CFBundleVersion` | 提交数，单调递增（Apple 对构建号的要求） |

需要临时指定时：

```bash
ANNONA_VERSION=0.2.0-rc1 ANNONA_BUILD=120 ./scripts/build-app.sh release
```

版本是在**打包时注入 App Bundle 的副本**，源文件 `Resources/Info.plist` 里的版本只是占位——
这样可以避免「忘了改版本号就发版」。

### 首次运行被 Gatekeeper 拦了？

本项目未做公证（公证需要每年 $99 的 Apple Developer Program）。如果双击提示「无法验证开发者」：

```
系统设置 → 隐私与安全性 → 滚动到底部 → 点「仍要打开」→ 输入密码
```

⚠️ `Control + 点按 → 打开` 这个老办法**从 macOS 15 Sequoia 起已被 Apple 移除**，现在只能走上面的路径，
且「仍要打开」按钮只在尝试打开后的 1 小时内可见。

### 自动更新怎么装

设置页「软件更新」的「启动时自动检查」和「发现新版自动安装」默认开启：每次启动都会在首屏油价刷新完成后再延迟 3 秒检查一次，避免抢网络；发现新版就自动下载、校验并安装，然后重启。关掉自动安装后只提示，由用户点「安装 vX」走同一条链路。

安全链：GitHub API 提供的资产 `sha256` → 下载后校验哈希与大小 → 包内版本 / Bundle ID / `codesign --verify` → 原子替换 → 落盘复核。任何一步失败都保留旧版；旧版留在同目录 `Annona.previous.app`，下次启动确认新版本正常后清理。失败时设置页显示具体原因，并保留「打开下载页」入口。

限制：只识别 zip 资产；安装目标是当前运行的 `.app`，所在目录必须可写（本机 `/Applications` 对 admin 组可写）；未公证 + ad-hoc 签名，只有全部校验通过后才移除下载隔离属性。不引入 Sparkle，因此不需要维护 EdDSA 密钥或 appcast。

### 彩票追号的数据边界

开奖数据取自两个**官方前端接口**：中国福彩网 `findDrawNotice`（双色球）与中国体彩网 `getHistoryPageListV1.qry?gameNo=85`（大乐透）。这是本项目唯一一处 robots 例外——福彩 robots 写有 `Disallow: /*?*`，而该接口是站点自己前端调用的公开 JSON，无需 key、无需登录，且奖级金额只能从这里拿到；判定过程见 `docs/数据源实测.md`。

中奖判定只算「命中几个号、属于哪个奖级」，**金额直接取当期接口值**：双色球一/二等奖浮动、福运奖随奖池启停（≥15 亿启动、开奖后 <3 亿停止，有滞回）；大乐透 2026-02 起奖级合并为 7 级，奖池 ≥8 亿时三至七等奖上调。本地硬编码金额在奖池变化时必然算错。2026 年规则调整前的期次标为「未核对」，不用新规则回算。

追号只支持**单式**，号码与核对记录存在本机 UserDefaults；不提供购彩、下单、兑奖或号码预测服务，也不暗示中奖概率。自动核对每 20 分钟一次，只在 App 运行时生效；按「接口最新已发布期号」而非日历推算触发，休市与开奖延迟不会错位。彩票页底部常驻免责声明：非兑奖凭证、结果以官方公告为准、理性购彩。

历史记录取官方接口单页上限 **100 期**，只展示已开奖期次；100 期列表单独缓存，只在打开「开奖记录」时拉取，不影响首页的最近 5 期与追号比对。

### 开发用命令行

```bash
# 单元测试（解析契约：油价/日历/全国榜/彩票/格式化，含 fixture）
swift test --disable-sandbox

# 跑所有数据源并把结果打到 stdout（CI 每周自动跑，失败开 issue）
.build/debug/Annona --probe
# 只跑价格备源，验证主源故障时的补位能力
.build/debug/Annona --probe-fallback
# 打印调价日历主备源合并结果（含完整性检查）
.build/debug/Annona --probe-calendar
# 强制只走价格备源（诊断 App 的降级链路）
ANNONA_FALLBACK_ONLY=1 .build/debug/Annona --dump-label
# 强制只走调价日历备源
ANNONA_CALENDAR_FALLBACK_ONLY=1 .build/debug/Annona --probe-calendar
# 更新链路只读探针：真实下载 + sha256/版本/签名校验，不安装
.build/debug/Annona --probe-update
# 安装演练：真实包在临时目录跑完整替换与备份，不动 /Applications
.build/debug/Annona --probe-install
# 彩票接口只读探针：两个官方开奖接口的最新期号、号码、奖级金额
.build/debug/Annona --probe-lottery
# 程序化打开彩票分页，验证弹层高度
.build/debug/Annona --show-lottery
# 离屏渲染最近 100 期页面（先拉真实 100 期数据）
.build/debug/Annona --render-lottery-history

# 打印菜单栏文案与全部指标（含涨跌、数据日期、序列长度）
.build/debug/Annona --dump-label

# 把面板和详情页离屏渲染成 PNG，不需要点菜单栏
.build/debug/Annona --render-panel
# → /tmp/annona-panel.png、annona-detail-fuel.png、annona-detail-event.png、
#   annona-settings.png、annona-settings-data.png、annona-lottery.png
```

`--render-panel` 是验证 UI 改动的主要手段：点开菜单栏需要「辅助功能」授权，自动化环境往往拿不到。

---

## 项目结构

```
Sources/Annona/
  App/AnnonaApp.swift          @main、启动流程与自检 CLI
  App/StatusBarController.swift NSStatusItem + NSPopover（菜单栏与弹出面板）
  Core/
    Model.swift                Quote / MetricSpec / 六态状态机 / 数字格式化
    MetricCatalog.swift        5 个指标的静态元数据
    Province.swift             31 个省级行政区（七大分区）
    NationRank.swift           本省在全国的排名
    Providers.swift            QuoteProvider 协议 + MockProvider
    Provider/
      OilProvider.swift        搜油价：省级价格卡 + 历史调价表 + 全国 31 省表（主源）
      AbapiOilProvider.swift   今日油价：省级价格卡（A 级备源，主源失败时补位）
      FuelCalendar.swift       搜油价：调价日历
    AppState.swift             数据聚合、刷新调度、轮播
    UpdateChecker.swift        检查更新、自动安装状态机与开关
    UpdateInstaller.swift      资产下载、sha256/版本/签名校验、原子替换与回滚
    Probe.swift                CLI 探针
    PanelRenderer.swift        离屏渲染工具
    Lottery/
      LotteryModel.swift       开奖 / 追号单 / 中奖结果模型与校验
      LotteryProviders.swift   双色球、大乐透官方接口与解析
      LotteryRules.swift       按生效期号版本化的中奖判定（金额取接口值）
      ChaseStore.swift         追号单与比对记录的本地持久化
      LotteryState.swift       拉取、增量比对、通知、轮询
  Design/Tokens.swift          设计令牌（与 design/tokens.json 对应）
  Resources/MenuBarLogo.png    菜单栏 18pt 单色 Template Logo
  UI/
    OverviewPanel.swift        面板与油价卡（含全国对比、免责与数据日期）
    DetailView.swift           详情页、历史曲线、成本测算、调价历史
    SettingsView.swift         设置页（面板内分页）
    NationRankView.swift       全国排名详情
    ProvincePicker.swift       省份选择
    SafePanelContent.swift     面板安全区适配
    LotteryView.swift          彩票追号分页（完整管理）
    LotteryHistoryView.swift   最近 100 期开奖记录（长列表 / 列头固定）
    LotteryHomeCard.swift      首页的开奖与追号卡片
Resources/Annona.icns          App 图标
Resources/Info.plist           LSUIElement = true（隐藏 Dock 图标）
scripts/build-app.sh           打包 .app + ad-hoc 签名（ANNONA_MAKE_DMG=1 出 dmg/zip）
scripts/release.sh             一键发版：检查→测试→打tag→构建→推送→建 Release
```

## 文档

| 文件 | 内容 |
|---|---|
| `docs/进度.md` | 每一轮的实现记录、踩过的坑、修复过的缺陷 |
| `docs/数据源实测.md` | 每个数据源的实测响应、robots 状态、已知问题 |
| `docs/生活行情看板-产品与技术方案.md` | 早期多指标方案；架构与风险清单仍可参考 |
| `docs/指标体系规格.md` | 历史指标口径（含已暂停的金价汇率条目），当前范围以 README 为准 |
| `docs/UI设计规范.md` | 色彩、字体、尺寸总表、组件、状态、无障碍 |
| `docs/边界与兜底规范.md` | 空态、文本溢出、屏幕适配、配置健壮性 |
| `docs/开源与分发方案.md` | 许可证、签名、开发者账号、开源配套 |
| `docs/命名决策.md` | 为什么叫 Annona（以及 7 个被排除的名字） |
| `design/styleguide.html` | 可视化设计规范，浏览器直接打开 |

## 数据源纪律（硬约束）

**所有数据源必须同时满足：公开、免费、无需 API Key、可直接访问。**

理由和判定清单见 [`CONTRIBUTING.md`](CONTRIBUTING.md)，实测记录见 [`docs/数据源实测.md`](docs/数据源实测.md)。

当前主源在 `soyoujia.cn`（`robots.txt` 为 `Allow: /`）。

**A 级备选源（价格）**：`youjia.abapi.cn`（`Allow: /`，有 sitemap），主源失败时自动补位四个标号价格。
两者逐省核对一致（同源发改委公告）。备源无涨跌幅与静态历史，且「更新时间」是刷新时刻而非生效日——
这些口径差异已处理：涨跌显示「—」，数据日期由调价日历推导，来源明确标注为「备用源」。

**A 级备选源（调价日历）**：两个独立站点互补——
`ttyjw.com/tiaozheng/` 提供历史调价与幅度（元/吨），`xiaoxiongyouhao.com/fprice/` 提供下次调价日期与倒计时。
两者合并后与主源同构（`上次结果 + 下次窗口` 齐全），任一单活也能尽力补全，缺的部分留空不编造。

## 数据来源与免责

- 油价：各省发改委发布的最高零售价，经搜油价（`soyoujia.cn`）汇总
- 调价窗口：搜油价的调价日历
- 彩票开奖：中国福彩网（双色球）、中国体彩网（大乐透）官方接口；期号、号码、奖级金额均以其公告为准

**数据仅供参考，以发改委正式公告与加油站实际标价为准。彩票结果以官方开奖公告为准；本项目不提供购彩、下单、兑奖或号码预测服务，结果不构成购彩建议或兑奖凭证。理性购彩，量力而行。本项目仅供个人学习使用。**
