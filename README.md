# Annona

**每天扫一眼生活行情。** 一个常驻 macOS 菜单栏、可下钻、可自定义的生活数据看板。

> 拉丁语 *annona* —— 古罗马的粮价管理体系。罗马专设 `praefectus annonae` 掌管全城的粮食供应与价格稳定。
> 两千年前那个官职盯着罗马人的面包价格，这个 App 盯着你的油价、金价、汇率和 LPR。职责是同一件事。

---

## 现在能跑什么

这是 **W1 骨架**，数据是本地模拟的（`MockProvider`），但结构、状态机、视觉规范已按最终形态落地：

- 菜单栏常驻，标题显示 `92# 7.98`，最多 3 个指标轮播（默认 4 秒交叉切换，hover 暂停）
- 点击展开 340pt 面板：分组卡片（能源 / 贵金属 / 金融）+ 指标行
- 点击任意行下钻到详情：大数字、走势图、调价窗口卡、数据来源
- 六态状态机：`live / delayed / closed / nochange / stale / unavailable`
- 派生指标：金饰溢价 = 金店足金 − 上金所 Au99.99
- 面板每次打开强制刷新，不受缓存 TTL 限制
- 空态、文本截断、面板滚动（13 项全开时）都已处理

**还没做**（按里程碑）：真实数据源（W2）、实时曲线与历史库（W3）、拖拽自定义（W5）、通知。

---

## 构建与运行

需要 macOS 14+ 与 Xcode 命令行工具。

```bash
# 1. 编译
swift build

# 2. 打包成 .app 并 ad-hoc 签名
./scripts/build-app.sh release

# 3. 运行
open build/Annona.app
```

启动后**没有 Dock 图标**，图标在菜单栏右侧。

### 首次运行被 Gatekeeper 拦了？

本项目未做公证（公证需要每年 $99 的 Apple Developer Program）。如果双击提示「无法验证开发者」：

```
系统设置 → 隐私与安全性 → 滚动到底部 → 点「仍要打开」→ 输入密码
```

⚠️ 注意：`Control + 点按 → 打开` 这个老办法**从 macOS 15 Sequoia 起已被 Apple 移除**，现在只能走上面的路径，且「仍要打开」按钮只在你尝试打开后的 1 小时内可见。

---

## 项目结构

```
Sources/Annona/
  App/AnnonaApp.swift        @main、MenuBarExtra、设置窗口
  Core/
    Model.swift              Quote / MetricSpec / 六态状态机 / 数字格式化
    MetricCatalog.swift      13 个指标的静态元数据（与 docs/指标体系规格.md 对应）
    Providers.swift          QuoteProvider 协议 + W1 用的 MockProvider
    AppState.swift           数据聚合、刷新调度、轮播
  Design/Tokens.swift        设计令牌（与 design/tokens.json 对应）
  UI/
    OverviewPanel.swift      面板、分组卡、指标行、空态
    DetailView.swift         详情页、走势图
Resources/Info.plist         LSUIElement = true（隐藏 Dock 图标）
scripts/build-app.sh         打包 .app + ad-hoc 签名
```

## 文档

| 文件 | 内容 |
|---|---|
| `docs/生活行情看板-产品与技术方案.md` | 产品定位、指标体系、技术架构、里程碑、风险 |
| `docs/指标体系规格.md` | **指标口径的唯一权威**。涨跌基准、交易时段、单位换算、六态定义 |
| `docs/UI设计规范.md` | 色彩、字体、尺寸总表、组件、状态、无障碍 |
| `docs/边界与兜底规范.md` | 空态、文本溢出、高度溢出、屏幕自适应、配置健壮性 |
| `docs/开源与分发方案.md` | 许可证、签名、开发者账号、开源配套 |
| `docs/命名决策.md` | 为什么叫 Annona（以及 7 个被排除的名字） |
| `design/styleguide.html` | 可视化设计规范，浏览器直接打开 |

## 数据源纪律（硬约束）

**所有数据源必须同时满足：公开、免费、无需 API Key、可直接访问。**

这一条不可协商，理由和判定清单见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。当前实测通过的数据源记录在 [`docs/数据源实测.md`](docs/数据源实测.md)。

**代价要说清楚**：因为不接受需要 key 或需要逆向的接口，下面两项差异化指标暂时没有数据源——

- **金饰溢价**（需要品牌金店每日挂牌价，只有 JS 渲染页）
- **积存金报价**（六家银行里只有建行有公开页，且是 SPA + WAF）

宁可少两个指标，不要一堆每周都要修的数据源。

## 数据来源与免责

当前为模拟数据。正式版本的数据来源与授权情况见 `docs/指标体系规格.md`，其中：

- 油价：省级最高零售价，来自国家发改委 / 各省发改委公告
- 金价：上海黄金交易所 Au99.99
- 汇率：中国外汇交易中心人民币中间价
- LPR：全国银行间同业拆借中心

**本项目仅供个人学习使用，不构成任何投资建议。所有数据以官方发布为准。**

## 许可证

Apache-2.0
