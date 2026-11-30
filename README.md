# Annona

**只盯油价。** 一个常驻 macOS 菜单栏的成品油价格看板。

> 拉丁语 *annona* —— 古罗马的粮价管理体系。罗马专设 `praefectus annonae` 掌管全城的粮食供应与价格稳定。
> 两千年前那个官职盯着罗马人的面包价格，这个 App 只盯一件事：你加的那箱油，什么时候会变、变成多少。

---

## 为什么只做油价

它曾经是个「生活行情看板」——油价、金价、汇率、LPR 一起看。后来砍到只剩油价。

理由很简单：**金价和汇率各自都能单独做成一个产品，混在一起的结果是每个都停在"能看"的层面。**
而油价这一块，光是我能想到还没做的就有全国横向对比、调价窗口预测、加油成本测算、历史分位、调价提醒——
这些才是能把它做到"好用"的地方。摊子铺开就永远做不深。

多指标版本完整保留在 git 提交 `1f8bd90`。

---

## 现在能跑什么

- **菜单栏常驻**，标题显示 `92# ¥8.02`，数据在启动 1 秒内就位（本地缓存先渲染，再联网刷新）
- 左键开面板、右键给刷新/设置/退出（无 Dock 图标时必须有地方能关掉它）
- 开机自动启动（设置页开关，用 `SMAppService`）；需要 macOS 15+
- 面板高度随内容自适应（自建 `NSStatusItem + NSPopover`，不用 `MenuBarExtra`——它的窗口高度首次显示后就定死）
- **31 个省级行政区**，按七大地理分区选择（不再只有北上广几个）
- **四个标号**：92# / 95# / 98# / 0# 柴油，带涨跌
- **调价窗口**：距下次调价还有几天、下次是哪天、上次调了多少
- **全国横向对比**：本省 92# 在全国 31 省中排第几高、比最低/最高省差多少
- **历史曲线**：近 7 次调价的真实价格走势（不是模拟的）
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

# 3. 运行
open build/Annona.app
```

启动后**没有 Dock 图标**，图标在菜单栏右侧。

### 发版

版本号**自动来自 git tag**，不用手改 `Info.plist`：

```bash
git tag v0.1.0
./scripts/build-app.sh release      # → 0.1.0 (构建号)
```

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

### 开发用命令行

```bash
# 跑所有数据源并把结果打到 stdout（CI 每周自动跑，失败开 issue）
.build/debug/Annona --probe

# 打印菜单栏文案与全部指标（含涨跌、数据日期、序列长度）
.build/debug/Annona --dump-label

# 把面板和详情页离屏渲染成 PNG，不需要点菜单栏
.build/debug/Annona --render-panel
# → /tmp/annona-panel.png、annona-detail-fuel.png、annona-detail-event.png
```

`--render-panel` 是验证 UI 改动的主要手段：点开菜单栏需要「辅助功能」授权，自动化环境往往拿不到。

---

## 项目结构

```
Sources/Annona/
  App/AnnonaApp.swift          @main、设置窗口
  App/StatusBarController.swift NSStatusItem + NSPopover（菜单栏与弹出面板）
  Core/
    Model.swift                Quote / MetricSpec / 六态状态机 / 数字格式化
    MetricCatalog.swift        5 个指标的静态元数据
    Province.swift             31 个省级行政区（七大分区）
    NationRank.swift           本省在全国的排名
    Providers.swift            QuoteProvider 协议 + MockProvider
    Provider/
      OilProvider.swift        搜油价：省级价格卡 + 历史调价表 + 全国 31 省表
      FuelCalendar.swift       搜油价：调价日历
    AppState.swift             数据聚合、刷新调度、轮播
    Probe.swift                CLI 探针
    PanelRenderer.swift        离屏渲染工具
  Design/Tokens.swift          设计令牌（与 design/tokens.json 对应）
  UI/
    OverviewPanel.swift        面板、油价卡、全国对比卡
    DetailView.swift           详情页、历史曲线、成本测算、调价历史
Resources/Info.plist           LSUIElement = true（隐藏 Dock 图标）
scripts/build-app.sh           打包 .app + ad-hoc 签名
```

## 文档

| 文件 | 内容 |
|---|---|
| `docs/进度.md` | 每一轮的实现记录、踩过的坑、修复过的缺陷 |
| `docs/数据源实测.md` | 每个数据源的实测响应、robots 状态、已知问题 |
| `docs/生活行情看板-产品与技术方案.md` | 产品定位与技术架构（多指标时期撰写，收敛后仍可参考架构部分） |
| `docs/指标体系规格.md` | 指标口径（含已暂停的金价汇率条目） |
| `docs/UI设计规范.md` | 色彩、字体、尺寸总表、组件、状态、无障碍 |
| `docs/边界与兜底规范.md` | 空态、文本溢出、屏幕适配、配置健壮性 |
| `docs/开源与分发方案.md` | 许可证、签名、开发者账号、开源配套 |
| `docs/命名决策.md` | 为什么叫 Annona（以及 7 个被排除的名字） |
| `design/styleguide.html` | 可视化设计规范，浏览器直接打开 |

## 数据源纪律（硬约束）

**所有数据源必须同时满足：公开、免费、无需 API Key、可直接访问。**

理由和判定清单见 [`CONTRIBUTING.md`](CONTRIBUTING.md)，实测记录见 [`docs/数据源实测.md`](docs/数据源实测.md)。

当前用的两个源都在 `soyoujia.cn`（`robots.txt` 为 `Allow: /`），
价格与江苏省发改委 2026 年第 21 号公告逐项核对一致。

**汽车之家已被移除**：它的油价页滞后一整轮调价，而 `dateTime` 字段却写当天日期——
「日期新、价格旧」比单纯的数据陈旧更难发现。详见 `docs/数据源实测.md`。

## 数据来源与免责

- 油价：各省发改委发布的最高零售价，经搜油价（`soyoujia.cn`）汇总
- 调价窗口：搜油价的调价日历

**数据仅供参考，以发改委正式公告与加油站实际标价为准。本项目仅供个人学习使用。**
