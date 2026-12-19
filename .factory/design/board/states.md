# 厂况与复盘看板（`board`）信息架构、交互状态与接口契约

> 定稿 · 2026-12-19 · 维护：信息架构与交互设计师（IA & Interaction）· 适用版本：`0.12.0-beta.7`（DU3 双轨 UI 试点）

---

## 0. 模块定位、入口、场景编号与走查角色

### 0.1 页面与运行模式清单

`board` 为单页渐进增强应用：服务端直出完整首屏 HTML（关闭 JS 仍可阅读核心静态内容），启用 JS 后支持零刷新筛选、对比、排序、主题切换与复盘导出。不新增方案外子页面。

| 入口 / 路径 | 运行模式 | 用途 | 鉴权与安全边界 |
|---|---|---|---|
| `GET /` | `--serve` 本机/隧道服务 | 看板主页面（仅监听 `127.0.0.1`，默认端口 `8790`） | 未配 `--key-file` 仅本机可访；配 `--key-file` 时需有效 `fac_board` Cookie，否则返回 `404` |
| `GET /?k=<密钥>` | `--serve --key-file` | 首次凭钥匙换取会话 Cookie | 核验通过发 `Set-Cookie`（`HttpOnly; Secure; SameSite=Lax; Max-Age=31536000; Path=/`）并 `302` 跳 `/`；失败返回 `404`，日志脱敏 `?k=***` |
| `GET\|HEAD /api/data` | `--serve` 服务只读接口 | 按 `days`/`project`/`ver`/`compare` 返回 `schema: 2` 复盘快照与实时段 | 与 `/` 同级 `_key_auth()` 鉴权；强制 `Cache-Control: no-store`、`Referrer-Policy: no-referrer`、`X-Robots-Tag: noindex`、`X-Content-Type-Options: nosniff`；非 GET/HEAD 授权后返回 `405`、未授权返回 `404` |
| `GET\|HEAD /health` | `--serve` 健康探针 | 存活检查 | 免鉴权，仅返回纯文本 `ok\n`，零业务数据 |
| `fac board --out <文件>` | 离线静态单文件 | 内嵌 `<script type="application/json" id="board-data">`（转义 `</` 为 `<\/`），无外网 CDN | 只读快照，零网络请求；双击离线可切窗口、筛选、对比与导出 |

### 0.2 业务场景编号与走查角色（对齐 `ui-critic.md` 7 类极端用户）

| 场景编号 | 场景名称 | 核心目标与退出条件 |
|---|---|---|
| **S1** | 30 秒日常巡厂 | 打开看板不滚或轻滚即判断：调度室是否在线、有无阻塞告警需要人工插手、机器是否超配、当前谁在跑/卡在等什么、哪家引擎冷却或限流收缩 |
| **S2** | 3 分钟定期与版本复盘 | 切换 `近 24 小时 / 近 7 天 / 近 30 天 / 按版本`，下钻单项目，开启 `版本对比` 读取自动判定结论（`净提效 / 基本持平 / 发现退化 / 样本不足`），一键导出复盘 `.md` 或复制视图 `JSON` |
| **S3** | 离线归档与外部分享 | 脱离服务双击打开 `--out` 静态 HTML，无外网、无控制台报错完成窗口切换、单项目下钻、版本对比、主题切换与复盘导出 |

| 走查编号 | 角色与场景 | 极端用户视角 | 核心验证任务 | 走查路径 | 使用数据态 |
|---|---|---|---|---|---|
| **P1** | 新建工厂维护者（S1/S3） | 首次使用 | 不看文档，明确下一步怎么注册项目与派工 | 打开空厂首页，按页面指引复制初始化命令 | 空态（首次无数据） |
| **P2** | 值班主控（S1） | 高频赶时间（≤10 秒） | 首屏一眼说出调度室状态、合并吞吐、一次过率与待处理告警 | 打开首页不滚动，扫顶栏 + 第一层 + 第二层告警条 | 正常态 |
| **P3** | 长期运行维护者（S2） | 大数据量 | 60+ 条排队、20+ 告警、长项目名/长分支名下不截断、不卡顿、可找全 | 切 `近 30 天`，展开折叠列表、排序工人表、查看长分支 | 极长文本与超大数据态 |
| **P4** | 移动巡检主控（S1/S2） | 单手手机（≤430px） | 单手切时间窗、筛单项目、复制告警处置命令，0 整页横向溢出 | `390×844` 视口单手操作顶栏、告警条与堆叠卡片 | 移动端窄屏态 |
| **P5** | 弱视/强光环境巡检者（S1） | 户外弱视 | 切换浅/深主题，不靠颜色单传意也能分辨超配、冷却、退化与熔断 | 点击主题切换，核对所有状态徽标文字与对比度 | 正常态（浅/深双主题） |
| **P6** | 远程隧道用户（S1/S2） | 出错回退 | 断网、接口慢/超时、参数冲突 `400`、网关 `401` 或钥匙失效 `404` 时保留现场并可恢复 | 依次触发五类异常，验证错误提示与重试/抢救导出 | 加载态、出错态、无权限态 |
| **P7** | 安全审计者（S1/S3） | 越权与注入探测 | 未授权访问 `--key-file` 服务零信息泄露；账本含 `<script>` 与控制字符无 XSS；未配单价不伪造 `$0` | 无 Cookie 调 `/` 与 `/api/data`；注入恶意活名与 `</script>` | 正常态、无权限态 |

---

## 1. 页面信息层级

### 1.1 布局骨架与层级划分

页面主容器最大宽度 `1240px`（桌面左右留白 `24px`），采用“固定控制顶栏 + 自上而下五层决策流”结构：**先定局 → 再处置 → 查根因 → 调工人 → 看长期效率**。

#### A. 吸顶控制顶栏（Sticky Control Bar）
- **左侧身份与运行态锚点**：调度室在线/离线状态脉动点 + 标题 `工厂复盘与实时看板` + 文字状态（`调度室在线` / `调度室离线`）+ 静态模式徽标（仅 `--out` 模式展示 `离线快照`）。
- **右侧控制组**：
  1. 时间窗分段控制器：`近 24 小时` / `近 7 天`（默认）/ `近 30 天` / `按版本`；仅在选中 `按版本` 时展示版本下拉框 `#ver-select`。
  2. 项目筛选下拉框 `#project-filter`（默认 `全部项目`）。
  3. `版本对比` 开关 `#compare-toggle`；勾选后在顶栏展开 `基线`（`#compare-base`）与 `目标`（`#compare-target`）选择器，并在主内容区顶部展开对比面板。
  4. 导出操作组：`导出复盘 .md`（主动作按钮）、`复制 JSON`（次动作按钮）。
  5. 浅/深主题切换按钮 `#theme-toggle`（显式切换 `data-theme="light" | "dark"`）。
  6. 数据时间锚点：`更新于 YYYY-MM-DD HH:MM`（浏览器本地时区；自动刷新异常时此处挂内联重试按钮）。

#### B. 首屏焦点（桌面 `1440×900` 第一眼必见，不滚屏即可定局）
1. **顶栏全局状态与筛选上下文**：调度室是否在线、当前查看的时间窗/版本与项目范围。
2. **（条件置顶）版本对比决策面板 `#compare-panel`**：仅在开启 `版本对比` 时展开于第一层上方，展示自动结论徽标（`净提效` / `基本持平` / `发现退化` / `样本不足`）、`基线 → 目标` 标签与 4 张核心变化速览卡（`合并吞吐`、`一次过率`、`单件中位耗时`、`失败浪费占比`）。
3. **第一层 · 5 张北极星 KPI 决策卡（`data-layer="1"`，严格锁定以下 5 卡顺序）**：
   - **卡 1 `吞吐与合并`（`#kpi-throughput`）**：主数字 `{done} 件`；Delta 徽标为上期合并数增减（向上为正向）；辅文 `总派工 {total} · 合并 {merged} 件 · 完成率 {completion_rate}`。
   - **卡 2 `验收一次过率`（`#kpi-first-pass`）**：主数字 `{first_pass.pct}%`（无样本为 `—`）；Delta 徽标为百分点变化（向上为正向）；辅文 `{passed} / {n} 件首轮通过 · 返工 {rework_rounds} 轮（剔除环境失败/没结论）`。
   - **卡 3 `交付节拍 P50`（`#kpi-pace`）**：主数字单件中位耗时 `wall.median_s`；Delta 徽标为耗时秒数变化（向下为正向）；辅文 `交接等待 中位 {median} / P80 {p80}（{n} 次）· 审验工时比 {review_ratio}`。
   - **卡 4 `失败浪费 & 真绕闸`（`#kpi-waste`）**：主数字 `{waste_pct}% · 真绕闸 {bypass_true} 次`；Delta 徽标为浪费占比百分点变化（向下为正向）；辅文 `失败浪费 {total} 秒（外部 {external} / 质量 {quality}）· 条件兑现 {hold_resolved} 次`（严禁把条件兑现混入真绕闸）。
   - **卡 5 `缓存命中 & 增量省时`（`#kpi-cache`）**：主数字加权缓存命中率 `hit_pct_weighted`；Delta 徽标为命中率百分点变化（向上为正向）；辅文 `增量省时 {ci_saved_s} · ${est_cost_usd_avg}/件`（未配本机 `pricing.json` 时自动显示 `净输入 {avg_net_input} Token`，绝不显示 `$0`）。
   - *说明*：现网 `scripts/board_ui.py` 的 CSR `kpisHtml()` 将卡 3 与卡 4 对调，冻结定稿严格以本节及方案文档顺序（1 吞吐 → 2 一次过率 → 3 交付节拍 → 4 失败浪费 → 5 缓存省时）为准。
4. **第二层顶条 · 阻断告警条 `#alert-bar`**：
   - 有告警：置顶砖红框 `要你处理（N 条）`，逐条展示 `[项目 · 活名]`、红字原因、已停时长、`复制处置提示` 按钮与推荐只读命令（额度类为 `fac dispatch status`，其余为 `fac health --full`）。
   - 无告警：折叠为单行绿条 `没有要你处理的 · 0 条告警 · 工厂当前没有阻断项`。

#### C. 次级信息（巡厂排查与根因定位主体）
1. **第二层主体 · 实时厂况（`data-layer="2"`）**：
   - 一句总述：`现在 {running} 件在跑，{waiting} 件在等。近 24 小时做成 {done24} 件，合了 {merged24} 件。`
   - 左栏（桌面 40%）：`机器资源池`——`local` 统一显示为 `本机` 且固定排第一；每机展示已占核/总核水平进度条 + 保留阈值虚线刻度；已占核 > 总核时进度条切危险态（正好占满不标红）；按项目筛选时副标题强制标明 `全机占用 · 占核 / 总核`，不冒充单项目占用。
   - 右栏（桌面 60%）：`在跑与排队`——按项目分组行展示（无独立“项目”列），组内先列在跑（按开始最早排序）后列排队（按等待最早排序）；每条含角色徽标（`作者 / 审查 / 验收 / 巡园`）、动作说明、引擎、机器与时长/等待原因；默认展开前 20 条。
2. **第三层 · 趋势与根因诊断（`data-layer="3"`）**：
   - 左栏（桌面约 60%）：两张纯 SVG 趋势图（禁用 SVG `<text>`，坐标轴用 HTML 渲染并由浏览器换算本地时区；热区 `<rect class="hit" tabindex="0">` 支持鼠标与键盘 `Tab` 触发防溢出悬浮提示）：
     - `24h` 粒度（`granularity="hour"`）：图 1 `每小时做完几件（浅色是没做成的）` 堆叠柱 + 图 2 `同时在跑几件 · 按做完的算` 折线与末点圆点。
     - `7d / 30d / 按版本` 粒度（`granularity="day"`）：图 1 `每日产出（柱：完成 / 外部失败 / 质量失败）` 堆叠柱 + 图 2 `日一次过率折线`。
   - 右栏（桌面约 40%）：
     - `失败浪费 6 桶（外部不可控 vs 质量/超时）`：6 行横向占比条，按两组配色区分外部不可控（`限流`、`引擎故障`、`环境`）与质量/超时（`超时`、`工人`、`被停`），附次数、浪费工时及真绕闸/条件兑现拆分说明。
     - `返工热点与质量闭环`：Top 5 返工分支（`项目 / 分支 · N 轮 · 作者 引擎`）、`闸门拦截 Top 3`、`真绕闸按闸`（有则显）、`园丁待拔根` 条数、`要求 / 效率 / 规矩` 三维度合格率徽标。
3. **第四层 · 工人效能与动态调度矩阵（`data-layer="4"`）**：
   - 12 维表格 `#worker-table`：`引擎`、`家族`、`状态（本地时区冷却）`、`健康分`（数值 + 0–100 小进度条）、`并发（有效/静态）`（有效 < 静态或 `throttled=true` 挂 `收缩` 琥珀徽标）、`完成 / 合并`、`跑成率`、`失败拆解`（6 桶紧凑计数）、`一次过率`、`审验有效率`、`中位耗时`、`缓存命中 / Token`（配单价时副行显 `$/件`）。
   - 7 列可点击表头排序（`引擎`、`健康分`、`完成 / 合并`、`跑成率`、`一次过率`、`中位耗时`、`缓存命中 / Token`），带 `▲ / ▼` 与 `aria-sort`。

#### D. 折叠与底部明细（不占首屏，按需下钻）
1. **超量实时条目折叠**：`在跑与排队` 第 21 条起折叠进 `<details><summary>还有 N 行，点开看</summary>...</details>`；告警超 5 条与机器超 10 台（超大数据态规则）同样进 `<details>` 折叠。
2. **版本对比详细指标表**：折叠在 `版本对比` 开关内，展示 7 维完整指标对照表（合并吞吐、一次通过率、单件中位耗时、失败浪费占比、缓存命中率、增量省时、全量兜底漏检率）与自动判定理由列表。
3. **第五层 · 项目对比与效率北极星（`data-layer="5"`）**：
   - 左栏：`项目健康表`（9 列 `#project-table`：`项目`、`派工`、`完成率`、`合并`、`没合`、`一次过率`、`返工最多分支`、`待拔根`、`增量熔断`）；点击项目名直接切换顶栏筛选，再次点击取消；非 git 仓库的 `没合` 单元格留空不填 `0`。
   - 右栏：`E1/E2/E3 效率北极星`：E1 前缀缓存冷热模式明细（命中率、中位、件数、耗时、净输入及参考单价状态）+ E2/E3 增量 CI/验收命中占比、累计省时、全量兜底漏检次数与占比、熔断器开关徽标（`关` / `开（项目列表）`）。

### 1.2 统一叫法表（Glossary）

全页 UI 文案、`fac report` 命令行输出与导出 Markdown 严格执行“一个意思一个词”。

| 类别 | 规范叫法（冻结） | 适用位置 | 禁止使用的旧词/同义混用 |
|---|---|---|---|
| 页面标题 | `工厂复盘与实时看板`（移动端窄屏短标题 `厂况看板`） | 顶栏 `.brand`、`<title>` | 仪表盘、监控台、Dashboard |
| 调度室状态 | `调度室在线` / `调度室离线` | 顶栏脉动状态 | 运行中、失联、Down |
| 静态标识 | `离线快照` | `--out` 静态模式顶栏徽标 | 静态模式、Demo、缓存版 |
| 时间窗控件 | `近 24 小时`、`近 7 天`、`近 30 天`、`按版本`（移动端窄屏简标 `24h`、`7d`、`30d`、`版本`） | 顶栏 `.seg` | 今天、本周、本月、最近一日 |
| 筛选与对比 | `全部项目`、`最近版本`、`版本对比`、`基线`、`目标`、`上期` | 顶栏控件与对比区 | 所有仓库、基准版、对比上周期 |
| 操作按钮 | `导出复盘 .md`、`复制 JSON`、`浅色主题` / `深色主题`、`复制处置提示`、`立即重试`、`清除筛选` | 顶栏、告警条、异常横幅、空态 | 下载报告、导出数据、切夜间、刷新 |
| 5 张 KPI 标题 | `吞吐与合并`、`验收一次过率`、`交付节拍 P50`、`失败浪费 & 真绕闸`、`缓存命中 & 增量省时` | 第一层 5 张 KPI 卡 | 今天做完、通过率、平均耗时、绕闸数 |
| 对比判定结论 | `净提效`、`基本持平`、`发现退化`、`样本不足` | 版本对比面板 `.verdict` | 变好了、持平、变差、数据不够 |
| 引擎状态 | `能接活`（`active`）、`限流收缩`（`throttled`）、`额度用完，到 <本地时间> 恢复`（`cooling`）、`已停用`（`disabled`） | 第四层引擎状态列 | 空闲、可用、限速中、冷却中、下线 |
| 动态并发标记 | `收缩`（`effective_cap < static_cap` 或 `throttled=true`） | 第四层并发列徽标 | 降级、降权中 |
| 失败 6 桶 | 外部不可控：`限流`、`引擎故障`、`环境`；质量/超时：`超时`、`工人`、`被停` | 第三层 6 桶条、第四层失败拆解 | 配额、模型挂了、强杀、执行错 |
| 绕闸口径 | `真绕闸`（`bypass_true`）、`条件兑现`（`hold_resolved`，单独展示绝不混算） | 第一层卡 4、第三层 6 桶底注 | 绕闸总数、跳过检查 |
| 角色徽标与动作 | 徽标：`作者` / `审查` / `验收` / `巡园`；动作列：`作者` 译为 `写代码`，其余同名 | 第二层在跑与排队 | 开发者、Review、QA、Bot |
| 机器池副标题 | 全部项目时：`占核 / 总核`；单项目筛选时：`全机占用 · 占核 / 总核`；本机名统一显示 `本机` | 第二层机器资源池 | local、主机占用、CPU 使用率 |
| 质量闭环项 | `返工热点`、`闸门拦截 Top 3`、`真绕闸按闸`、`园丁待拔根`、`要求 / 效率 / 规矩` | 第三层质量闭环卡 | 失败分支、杂草、打分 |
| 工人表 12 列短表头 | `引擎`、`家族`、`状态（本地时区冷却）`、`健康分`、`并发（有效/静态）`、`完成 / 合并`、`跑成率`、`失败拆解`、`一次过率`、`审验有效率`、`中位耗时`、`缓存命中 / Token` | 第四层 `#worker-table` | 做成、做完几件、合了几件、做成的占多少、中间那件用了多久 |
| 项目表 9 列短表头 | `项目`、`派工`、`完成率`、`合并`、`没合`、`一次过率`、`返工最多分支`、`待拔根`、`增量熔断` | 第五层 `#project-table` | 未合并、分支数、健康度 |
| 熔断器状态 | `关`（正常）、`开`（熔断触发，全厂卡附项目名：`开（gamma-web）`） | 第五层项目表与效率卡 | 正常、已熔断、Tripped |
| 空值与缺单价 | 无有效样本/缺数值统一用全角破折号 `—`；未配置本机单价显示 `未配置本机单价`（KPI/引擎副行改显 `净输入 N Token`）；非 git 仓 `没合` 留空 | 全页表格与 KPI | `N/A`、`null`、`NaN`、`$0/件` |

---

## 2. 操作反馈链

每条操作链都遵循“用户动作 → 立即反馈 → 成功落点 → 异常/等待/无权限出口与数据保留”，严禁“点了没反应”或“只能整页硬刷”。

### 2.1 项目筛选（顶栏 `#project-filter` 或项目表 `.project-link`）

1. **触发动作**：用户在顶栏选择某项目（如 `alpha-service`），或在第五层项目健康表点击项目名按钮（再次点击同一项目名视为取消筛选，切回 `全部项目`）。
2. **立即反馈**：
   - 顶栏 `#project-filter` 值立即同步，项目表中被选中行高亮激活态（`aria-pressed="true"`）。
   - `--serve` 模式：若前序 `/api/data` 请求仍在途，用 `AbortController.abort()` 中止旧请求，递增请求序号 `reqSeq` 发起新请求 `GET /api/data?...&project=alpha-service`；超过 `300ms` 未回包时顶栏呈现轻量忙态、内容区置 `aria-busy="true"` 并保留旧视图防跳屏。
   - 离线静态模式：同步从内嵌 `payload.project_snapshots`（或 `project_version_snapshots`）与 `payload.project_live` 取数，0ms 即时重绘。
3. **成功落点**：
   - 5 层内容与当前导出 Markdown 同步切为该项目口径；仅项目筛选生效，已选时间窗/版本、对比开关、工人表排序、浅/深主题与在跑队列 `<details>` 展开态全部保留。
   - 第二层 `在跑与排队` 与 `alerts` 严格仅含该项目记录，绝不泄漏其他项目；`机器资源池` 仍显示物理机真实占核，副标题切换为 `全机占用 · 占核 / 总核`。
   - 调用 `history.replaceState` 更新 URL `?project=alpha-service`（`file://` 下 `try/catch` 静默保护）；若该项目在当前窗口 0 记录，进入“筛选无结果”空态并给出 `查看全部项目` / `切到近 30 天` 按钮，绝不拿全项目数据顶包。
4. **失败 / 超时 / 无权限出口**：保留切换前的已渲染快照，但保留下拉框当前选中值并展示顶部可操作错误条（带 `重试` 与 `切回全部项目` 按钮）；鉴权失效走 2.7 链路。

### 2.2 时间窗与版本对比切换

#### A. 时间窗切换（`近 24 小时` / `近 7 天` / `近 30 天` / `按版本` + `#ver-select`）
1. **触发动作**：点击分段控制器按钮，或在 `按版本` 模式下更改 `#ver-select`。
2. **立即反馈**：
   - 被点按钮立即高亮 `.on`（`aria-pressed="true"`）；若点 `按版本`：
     - 有可用版本列表：立即显示 `#ver-select`，默认选中最新版本 `versions[versions.length - 1]` 并加载该版本全量数据。
     - 版本列表为空（`versions.length === 0`）：不切走原时间窗，弹出 Toast `当前还没有带版本号的派工记录`，保持原选中态。
   - `--serve` 模式带 `AbortController` 发起 `/api/data?days=...` 或 `/api/data?ver=...`；静态模式本地即时查表。
3. **成功落点**：
   - 5 张 KPI、趋势图（`days=1` 切小时粒度柱+并发线；`7d/30d/按版本` 切日粒度柱+一次过率折线）、失败 6 桶、质量闭环、工人矩阵、项目表与效率北极星全量同步重绘。
   - 同步更新 URL `?days=1|7|30` 或 `?ver=<版本号>`；所有时间戳按浏览器本地时区重新格式化。
4. **失败 / 等待出口**：`>300ms` 显忙态、`>1s` 显耗时提示与 `取消` 按钮；失败保留旧视图，提供 `重试` 或 `回退至近 7 天`。

#### B. 版本对比切换（`#compare-toggle`、`#compare-base`、`#compare-target`）
1. **触发动作**：勾选/取消顶栏 `版本对比`，或在展开后修改 `基线` / `目标` 下拉框。
2. **立即反馈与参数防呆**：
   - **关闭开关**：立即隐藏 `#compare-selects` 与 `#compare-panel`，清空 `state.compare` 与 URL `compare` 参数，不丢其他筛选。
   - **开启开关**：
     - 存在 `≥ 2` 个版本：默认选中 `versions[n-2]..versions[n-1]`。
     - 仅有 `0` 或 `1` 个版本且当前为时间窗模式（`24h/7d/30d`）：默认选中 `prev`（对比上一等长窗口）。
     - **互斥防呆**：若当前处于 `按版本` 模式（`state.ver !== ""`）且版本数 `< 2`，前端**禁止**发出会导致后端 `400` 的 `ver=...&compare=prev` 请求；改为展开 `#compare-panel` 并展示明确引导 `当前仅有不足 2 个版本，无法做版本间对比；若要对比上期，请切回时间窗`，附一键按钮 `切回近 7 天并对比上期`。
     - 若用户手动将 `基线` 与 `目标` 设为同一版本号：允许展示对照结果（变化为 `0`），并在面板顶部附柔和提示 `当前基线与目标版本相同，可更换任一侧版本查看差异`。
3. **成功落点**：在第一层 KPI 上方展开 `#compare-panel`，展示判定结论徽标（`净提效 / 基本持平 / 发现退化 / 样本不足`）、4 张核心速览卡、7 维对照表与判定依据清单；同步 URL `?compare=...`。
4. **失败 / 离线缺组合出口**：
   - 后端返回 `400`：展示可读原因并提供 `改为对比上期` / `关闭版本对比` 按钮。
   - 离线静态模式下某项目×版本对比块缺失：面板显示 `离线快照未包含项目 <name> 的 <vA>..<vB> 对照，可切回全部项目查看或运行 fac report --compare <vA>..<vB>`，附按钮 `切回全部项目对比`。

### 2.3 浅/深主题切换（顶栏 `#theme-toggle`）

1. **初始化与触发动作**：
   - 首次加载优先读 `localStorage.getItem('fac_board_theme')`（仅接受 `light` / `dark`）；若无值或读取抛异常（离线 `file://` 或隐私受限），按 `window.matchMedia('(prefers-color-scheme: dark)').matches` 初始化。
   - 用户点击 `#theme-toggle` 手动切换浅色/深色。
2. **立即反馈**：
   - `<html data-theme="light|dark">` 立即切换，CSS 自定义属性（含画布、卡片、文字、状态徽标、SVG 柱线颜色）无闪屏重绘。
   - 按钮文本与无障碍属性同步更新（浅色态显示 `深色` 且 `aria-pressed="false"`，深色态显示 `浅色` 且 `aria-pressed="true"`），弹轻 Toast `已切换为深色主题` / `已切换为浅色主题`。
3. **成功落点**：尝试写入 `localStorage.setItem('fac_board_theme', theme)` 持久化；**零网络请求**，完全保留当前筛选、版本对比、排序、滚动位置与 `<details>` 展开态。未手动覆盖时，监听 `matchMedia('(prefers-color-scheme: dark)')` 变化自动跟随系统。
4. **异常兜底**：若 `localStorage` 不可用（`SecurityError` / 配额满），捕获异常并静默降级为当前会话内存态，绝不产生控制台报错或中断切换。

### 2.4 60s 静默刷新（仅 `--serve` 模式）

1. **触发条件**：`payload.mode === "serve"`，每 `60,000 ms` 触发一次；当 `document.visibilityState !== "visible"` 或焦点位于 `INPUT / SELECT / TEXTAREA` 时跳过本次刷新以免打断交互。
2. **立即反馈**：静默后台拉取 `GET /api/data?<当前查询串>`，**不显示骨架、不灰屏、不打断用户阅读**。
3. **成功落点**：
   - 局部重绘 5 层内容与对比面板，保留当前所有筛选条件、工人表排序、`<details>` 展开索引与视口滚动位置。
   - 顶栏 `更新于 HH:MM` 刷新为最新本地时刻；若此前存在自动刷新失败提示，自动清除并恢复正常计数。
   - 标签页从不可见切回可见且距上次成功超过 `60s` 时，立即补刷一次。
4. **失败 / 鉴权失效出口**：
   - 单次网络错误、超时或 `5xx`：不清空当前数据，将顶栏时间戳改为弱预警态 `自动刷新失败 · 上次 HH:MM · 重试`（可点击立即重试）。
   - 连续失败 3 次：自动暂停定时器避免无效刷请求，顶栏显 `自动刷新已暂停 · 点此重试`；用户点重试成功后恢复 60s 周期。
   - 返回 `401 / 403` 或 `serve` 模式 `/api/data` 返回 `404`：立即停止定时器并转入 2.7 鉴权失效处理链。

### 2.5 导出 Markdown / JSON 与复制处置命令

1. **导出复盘 `.md`（`#export-md`）**：
   - **立即反馈**：按钮置短时忙态并读取当前视图对应同口径 Markdown（`serve` 取 `state.markdown`，`static` 按 `markdownKey()` 取 `payload.markdowns[key]`）。
   - **空内容拦截**：若当前视图无复盘数据（如首次空厂或筛选无结果），不下载空文件，弹 Toast `当前视图暂无可导出的复盘内容，请切换时间窗或清除筛选`。
   - **成功落点**：创建 UTF-8 `Blob` 触发浏览器下载 `factory-report-<scope>-<YYYYMMDD-HHMM>.md`，释放 `ObjectURL` 后弹 Toast `已导出复盘 .md`。
   - **降级出口**：若下载被浏览器/沙箱阻止，自动降级复制到剪贴板并弹 Toast `浏览器限制下载，已复制复盘 Markdown`；若剪贴板也不可用，打开内联只读复制弹层（`<dialog>`，含全选文本框与关闭按钮）。
2. **复制 JSON（`#copy-json`）**：
   - **立即反馈**：组装当前筛选范围的快照对象（`state.snap` 附加 `live` 精简段），序列化为 2 空格缩进 JSON。
   - **成功落点**：优先 `navigator.clipboard.writeText`，非安全上下文回退隐藏 `textarea` + `execCommand('copy')`，弹 Toast `已复制当前视图 JSON`。
   - **降级出口**：剪贴板全失败时自动降级触发 `.json` 文件下载并弹 Toast `无法写入剪贴板，已转为下载 JSON 文件`。
3. **告警行 `复制处置提示`（`[data-copy]`）**：点击立即复制对应命令（`fac health --full` 或 `fac dispatch status`），弹 Toast `已复制处置提示：<命令>`；失败时选中相邻 `<code>` 文本方便手动复制。

### 2.6 离线静态模式（`fac board --out <文件>`）

1. **入口与识别**：`<body data-mode="static">` 且内嵌 `board-data` 的 `mode === "static"`。
2. **立即反馈**：
   - 顶栏显示 `离线快照` 徽标与快照生成时刻（本地时区），不启动 60s 自动刷新定时器。
   - 全程 **0 网络请求**（不调 `/api/data`，不加载外网字体/脚本/图片），在无网环境双击 `file://` 打开 0 控制台报错。
3. **成功落点**：
   - 完整支持：`近 24 小时 / 近 7 天 / 近 30 天`、最近 5 个版本切换、单项目下钻（`project_snapshots` / `project_version_snapshots` / `project_live`）、全厂及单项目版本对比（`version_compares` / `project_version_compares` / `compare_prev` / `project_compare_prev`）、工人表排序、浅/深主题切换、导出 `.md` 与复制 `JSON`。
4. **边界与损坏出口**：
   - 项目×版本或对比组合无预计算记录：渲染带 `empty: true` 的空态提示 `项目 <name> 在版本 <ver> 没有记录（离线快照不以全项目替代）`，给出 `查看全部项目` / `切回近 7 天` 按钮。
   - `#board-data` 解析失败或缺失：页面保留服务端直出的静态 HTML 可读，隐藏依赖 JS 数据包的动态切换报错，顶部展示提示条 `离线数据包损坏，当前为只读静态视图，请重新运行 fac board --out 生成`。

### 2.7 鉴权 / 401 与隐匿 404 处理

1. **首次开启（`--key-file` 安全红线）**：
   - 有效 `GET /?k=<密钥>` → 服务端下发 `fac_board` Cookie（`HttpOnly; Secure; SameSite=Lax`）并 `302` 跳 `/`（地址栏无明文 `?k=`）。
   - 未带 Cookie、Cookie 错/过期、错钥匙、或对 `/api/data` 直接带 `?k=` → 服务端一律返回纯文本 `404 not found\n`（绝不暴露看板标题、字段或任何业务信息）。
2. **页面已打开后，`/api/data` 发生鉴权失效**：
   - **触发条件**：① 外部反向代理 / 隧道认证网关（如 OAuth / BasicAuth / Zero-Trust 代理）会话过期返回 HTTP `401 Unauthorized` 或 `403 Forbidden`；② 本机 `--key-file` 轮换或浏览器清掉 `fac_board` Cookie，导致 `serve` 模式下 `/api/data` 返回隐匿 HTTP `404`。
   - **立即反馈**：
     - 立即停止 60s 自动刷新定时器，防止后台持续报错刷日志。
     - **保留当前已渲染的最后一次有效数据（只读冻结）**，绝不清空画面。
     - 顶栏下方展示醒目警示横幅（`role="alert"`）：
       - HTTP `401` / `403`：`访问认证已失效（HTTP 401/403），当前展示为上次缓存数据。请重新通过网关登录后刷新页面。`
       - `serve` 模式 `/api/data` 返 `404`：`访问钥匙或登录 Cookie 已失效，当前展示为上次缓存数据。请使用带钥匙链接重新打开看板，或确认服务已正常启动。`
   - **恢复出口与安全约束**：
     - 横幅提供两个按钮：`重新加载页面`（触发完整页加载以重新认证）与 `导出当前快照 JSON`（允许用户在跳出重登前保存当前现场）。
     - 严禁在前端页面弹窗索要或在 `localStorage` 中保存明文钥匙。

### 2.8 辅助微交互（表格排序与 SVG 热区提示）

- **工人表排序**：点击可排序表头按钮，首次点击按数值列默认降序（`健康分`/`完成`/`跑成率`/`一次过率`/`缓存命中`）或文字/耗时列默认升序（`引擎`/`中位耗时`），再次点击翻转方向；表头即时更新 `▲ / ▼` 与 `aria-sort="ascending|descending"`，仅局部重绘 `#workers-slot` 并重跑本地时区格式化，不发网络请求。
- **SVG 趋势图热区**：鼠标悬浮、移动或键盘 `Tab` 聚焦热区（`Enter` / `Space` 切换）时，显示 `#tip` 提示气泡（时间自动转为浏览器本地时区，精确读出做完/没做成件数、同时在跑件数或一次过率）；气泡坐标自动夹紧在视口左右 `8px`、顶部 `8px` 以内防溢出；失焦或点空白关闭。

---

## 3. 6 态完整矩阵

下表覆盖看板全部 6 种界面状态；每个状态均写明触发条件、各区域可见表现与明确出路，可供 `visual-system` 制作样板与 `ui-critic` 逐态验收。

| 状态 | 触发条件 | 顶栏与全局反馈 | 第一层（KPI）与对比区 | 第二、三层（实时与趋势根因） | 第四、五层（工人、项目与效率） | 明确用户出路（不许死路） |
|---|---|---|---|---|---|---|
| **正常态** | 有在册项目与有效账本数据（含真实长尾：部分告警、超配机器、跨天冷却、未配单价 `null`、非 git 仓 `unmerged: null`） | 绿点 `调度室在线`（离线则红点 `调度室离线`）；全套筛选/对比/导出/主题切换可用；`更新于 YYYY-MM-DD HH:MM` 按本地时区显示 | 5 张 KPI 按固定顺序满载展示（主数字 + 上期 Delta 徽标 + 一句口径注解）；真绕闸与条件兑现分拆清晰；对比面板默认收起，开启后显结论徽标与 7 维表 | 有告警置顶砖红条 + 命令复制，无告警收单行绿条；本机排首位，超配切红条并留保留阈值虚线；在跑排队按项目分组展前 20 条；双 SVG 图本地时区刻度与可 Tab 热区；6 桶条分外部/质量两色 | 工人矩阵 12 维可排序，冷却按本地时区显 `MM-DD HH:MM（原因）`，收缩挂琥珀徽标；项目表点名下钻，非 git 仓 `没合` 留空；效率卡展示 E1 冷热与 E2/E3 省时、漏检、熔断 | 任意切窗/项目/版本对比/排序/切换浅深主题/导出 `.md` 与复制 `JSON` |
| **空态（子态 A：首次空厂无数据）** | `project_names` 为空或全厂 0 条账本记录且无在跑/排队 | 顶栏完整可用；项目下拉仅含 `全部项目`；`按版本` 点击弹提示 `当前还没有带版本号的派工记录`；主题切换仍可用 | 不呈现满屏孤立 `0` 与 `—`，在第一层渲染结构化空厂引导卡：`工厂还没有派工与复盘记录`，列出 2 步上手命令（`fac init` 与 `fac add <活名>`）及一键复制按钮 | 告警条显单行绿条；机器池显示本机基础状态或 `还没有登记远程机器`；在跑排队显 `没有在跑或等着的活`；趋势区保留空坐标轴骨架 + 文案 `近 7 天还没有收工记录，派工收工后此处自动绘制产出与一次过率曲线`；6 桶全 0；质量闭环各项显 `无记录` | 工人表显 `还没有引擎记录，配置 FAC_ENGINES 并完成派工后展示`；项目表显 `还没有在册项目，运行 fac dispatch add 登记项目`；效率卡显 `缓存与增量账本暂无记录` | 一键复制初始化命令；点击 `导出复盘 .md` 明确提示暂无复盘内容而不下载空文件 |
| **空态（子态 B：筛选/时间窗无结果）** | 工厂有数据，但当前 `project` × `days/ver` 组合下 `overview.total === 0`（含离线静态包稀疏缺失） | 顶栏保留当前选中的项目/窗口/版本，方便用户一眼看出为何为空 | 第一层顶部置醒目空结果提示条：`项目 gamma-web 在近 24 小时没有收工记录（不以全项目汇总替代）`，下方附快捷恢复按钮；5 张 KPI 统一显 `0` / `—` 且不伪造正负 Delta | 若该项目无实时任务，在跑排队显 `本项目当前没有在跑或等着的活`；机器资源池保持全机核数并在副标题标明 `全机占用 · 占核 / 总核`；趋势图显 `该筛选条件下暂无收工记录` | 工人矩阵显 `该筛选条件下没有引擎收工记录`；项目健康表保留当前筛选项目行（或全厂行供切换）并高亮已选状态；效率卡各项显示 `暂无记录` | 提示条直接提供一键出路：`切到近 30 天`、`查看全部项目`、`清除版本筛选` |
| **加载态** | `--serve` 下切换筛选/时间窗/对比，或带查询参数首屏补拉 `/api/data` | `<300ms` 无闪烁；`300ms～1s` 顶栏呈现轻加载指示并禁用重复提交；`>1s` 顶栏下方出现耗时状态条 `正在汇总账本数据（已等待 N 秒）…` | 已有数据时保留旧视图并置 `aria-busy="true"`（微降透明度，0 布局跳动）；首次无旧数据进入时显示 5 张等高 KPI 骨架块 | 保留旧数据防闪屏（首次无数据时展示机器/排队两栏骨架与双图矩形骨架）；前序未完成请求被 `AbortController` 自动取消，保证新操作不被慢响应覆盖 | 工人表与项目表保留旧行微弱忙态（首次进入展示 4 行表格骨架）；排序/导出等待本次数据落位 | `>1s` 耗时条提供 `取消` 按钮（中止请求并回退控件到上一次有效筛选）；`>10s` 自动超时转入出错态并可一键重试 |
| **出错态** | 断网/服务停机、参数校验 `400`、服务端 `500`/坏 JSON、超时 `>10s`、无权限 `401/403` 或 `serve` 下 `/api/data` 返 `404`、静态包损坏 | 顶栏下方弹出醒目警示横幅（`role="alert"`），明确标出错误类别与原因；60s 静默刷新单次失败仅在顶栏时间戳旁挂弱预警，连续 3 次或鉴权失效暂停轮询 | **严格保留最后一次有效快照（只读留底）**，不清空屏幕、不重置用户已选条件；首次加载即失败时在第一层渲染完整错误回退卡 | 保留上次有效实时/趋势数据并在顶部横幅提示当前为缓存快照；单项目损坏 JSON/坏行由后端自动跳过，不引发整页崩溃 | 保留上次有效工人/项目/效率数据；用户仍可阅读旧数据并导出当前快照 JSON 避免现场丢失 | 按错误类型给精准出口：断网/超时/500 → `立即重试` + `切到近 24 小时`；`400` → `重置为默认近 7 天`；`401/403/404` → `重新加载页面` + `导出当前快照 JSON`；静态包损坏 → 复制 `fac board --out` 重建命令 |
| **极长文本或超大数据态** | 项目名 ≥60 字、分支/活名 ≥80 字、告警原因 ≥120 字；派工 `10,000+`、Token `1,000,000+`；告警 ≥20 条、在跑排队 ≥100 条、机器 ≥20 台、引擎 ≥15 家、项目 ≥30 个、90+ 天桶 | `<select>` 设最大宽度与省略号防撑破顶栏；状态文字 `white-space: nowrap` 不错行 | KPI 大数字强制 `tabular-nums`，超长组合值安全折行不压 Delta 徽标；副文 `overflow-wrap: anywhere` 不越界 | 告警超过 5 条默认折叠其余至 `<details>`；机器超过 10 台默认展前 10 台（`本机` 与超配机器强制置顶）其余进 `<details>`；在跑排队前 20 条展开、其余进 `<details>`；趋势图 X 轴锁 3–5 稀疏刻度，柱宽 ≥1px，Tooltip 夹紧视口 | 工人表与项目表长分支名/项目名启用 `overflow-wrap: anywhere` 或带完整 `title` 的省略号（严禁无省略硬裁切）；项目超 20 行折叠其余进 `<details>`；全量渲染保持 `<500ms` | 所有折叠块均带明确计数摘要（如 `还有 42 行，点开看`），刷新保持展开态；截断文本悬浮或点开可见完整值；支持一键单项目过滤缩小数据集 |
| **移动端窄屏态（≤430px）** | 视口宽度 `≤430px`（验收基准 `390×844`），单手拇指操作 | 整页横向溢出严格为 `0`；顶栏收敛为 2 行紧凑区（总高 `≤110px`）：第 1 行状态点 + 短标题 `厂况看板` + 主题切换 + `更多`（收拢版本对比/导出/更新时间）；第 2 行紧凑时间窗 `24h/7d/30d/版本` + 项目筛选；主触控目标 `≥36px～44px`（严禁 `<24px`），间距 `≥8px` | 5 张 KPI 切 2 列紧凑网格（第 5 张跨 2 列避免落单）；对比面板 4 张速览卡切 2×2 网格，7 维明细表切堆叠键值对行 | 机器池与在跑排队切单列上下排布；在跑排队走 `table.stack` 卡片化行；告警条命令自动换行、复制按钮独立成块易点；双 SVG 图单列堆叠，X 轴仅留首/中/尾 3 个短刻度，点击热区弹 Tooltip、点空白关闭 | **12 列工人矩阵与 9 列项目健康表切垂直卡片堆叠视图**（主名 + 关键态置首行，核心指标 2 列网格，失败 6 桶等长细项可展开），彻底消灭 390px 宽表横向拖动与 `clipped` 警告；效率北极星单列紧凑排版 | 单手 2 步内可完成切时间窗、筛单项目、看告警、复制处置命令、切浅深主题与导出复盘；不靠横向滚动找操作按钮 |

---

## 4. `/api/data` 与静态内嵌数据的 Mock 接口字段契约

本契约严格以 `scripts/board.py`（`api_payload` / `build_static_page`）与 `scripts/report.py`（`snapshot`）真实输出为准，不造方案外字段。

### 4.1 `/api/data` 请求参数契约

| 参数名 | 位置 | 类型 | 必填 | 可空 | 默认值 / 合法范围 | 说明与校验规则 |
|---|---|---|---|---|---|---|
| `days` | Query | `number` | 否 | 否 | 默认 `7`；看板常用 `1` / `7` / `30` | 非数字、非有限数或 `≤0` 时后端自动兜底 `7.0`；`days <= 2` 时 `series.granularity="hour"`，否则 `"day"` |
| `project` | Query | `string` | 否 | 是 | `""`（全部项目） | 清洗控制字符并截断 200 字符；匹配注册项目目录名；不存在时返回空快照（不回退全部项目） |
| `ver` | Query | `string` | 否 | 是 | `""` | 指定版本号（按账本 `ver` 列过滤，时间窗自动扩展为该版本全量） |
| `compare` | Query | `string` | 否 | 是 | `""`；合法值 `prev` 或 `<vA>..<vB>` | **`ver` 非空且 `compare=prev` 为互斥非法组合**，后端返回 `HTTP 400 text/plain` |

### 4.2 `/api/data` 响应字段清单（`schema: 2` 复盘 + 实时段）

> 权限与来源说明：全部字段均为本机/在册项目账本只读聚合，经 `--serve` 鉴权通过后返回；文本字段出站前统一去 ANSI 与控制字符；所有浮点数字遇 NaN/Inf 兜底 `null` 或 `0`。

| 字段路径 | 类型 | 必填 | 可空 | 脱敏示例值 | 数据量级 | 来源 / 权限 | 对应状态 |
|---|---|---|---|---|---|---|---|
| `schema` | `integer` | 是 | 否 | `2` | 常量 `2` | `report.snapshot` | 全态 |
| `days` | `number` | 是 | 否 | `7` | `1`～`365` | 请求参数 | 全态 |
| `from` / `to` | `string` (ISO UTC) | 是 | 否 | `"2026-12-12T02:00:00Z"` | 20 字符（按版本模式 `from=""`） | 计算窗口 | 全态 |
| `now` | `number` (Unix 秒) | 是 | 否 | `1797645600` | 10 位时间戳 | 服务端采集时刻 | 全态 |
| `scope` | `object` | 是 | 否 | `{"mode":"days","days":7,"ver":"","tz":"UTC+08:00"}` | 4 键 | `report.snapshot` | 全态 |
| `project_names` | `string[]` | 是 | 否 | `["alpha-service","beta-cli","gamma-web"]` | `0`～`50` 项 | `dispatch.read_projects` | 正常/空态/大数据 |
| `versions` | `string[]` | 是 | 否 | `["0.12.0-beta.5","0.12.0-beta.6"]` | `0`～`50` 项 | `cost/accepts/landed` 汇总去重 | 正常/空态 |
| `overview.total` | `integer` | 是 | 否 | `56` | `0`～`100,000` | `cost.jsonl` 收工行（同 `total_dispatch`） | 全态（0 触发空态） |
| `overview.done` | `integer` | 是 | 否 | `48` | `0`～`total` | `cost.jsonl` `rc=0` 行 | 全态 |
| `overview.completion_rate` | `number` | 是 | 是 | `85.7` | `0.0`～`100.0` | `done / total * 100`；`total=0` 为 `null` | 正常/空态 |
| `overview.failed` | `integer` | 是 | 否 | `8` | `0`～`total` | 6 类 `fail_kinds` 之和 | 正常/空态 |
| `overview.fail_kinds` | `Record<FailKind, int>` | 是 | 否 | `{"quota":2,"engine_fault":0,"timeout":2,"stopped":1,"env":1,"worker":2}` | 固定 6 键 | `cost.jsonl` 结构化 `fail_kind` 或 `rc` 兜底 | 正常/空态 |
| `overview.merged` | `integer` | 是 | 否 | `15` | `0`～`50,000` | `landed.tsv` | 全态 |
| `overview.bypass_true` | `integer` | 是 | 否 | `1` | `0`～`5,000` | `bypass.tsv`（`$2 !~ /^条件/`，同 `overview.bypass`） | 全态 |
| `overview.hold_resolved` | `integer` | 是 | 否 | `64` | `0`～`50,000` | `bypass.tsv`（`$2 ~ /^条件/`） | 全态 |
| `overview.waste_wall_s` | `object` | 是 | 否 | `{"total":3600,"external":600,"quality":3000,"by_kind":{...}}` | 3 数 + 6 键映射 | 失败行 `wall_s` 汇总 | 全态 |
| `overview.first_pass` | `object` | 是 | 否 | `{"n":15,"passed":12,"pct":80.0,"rework_rounds":6}` | `pct` 在 `n=0` 时为 `null` | `accepts.tsv` 剔除 `环境失败`/`没结论` | 正常/空态 |
| `overview.wall` | `object` | 是 | 否 | `{"n":56,"avg_s":892.9,"median_s":740,"p80_s":1320,"sum_s":50000}` | 无样本时均值为 `null`、`sum_s=0` | `cost.jsonl` `wall_s` | 正常/空态 |
| `overview.handoff` | `object` | 是 | 否 | `{"n":18,"avg_s":310.5,"median_s":24,"p80_s":145,"sum_s":5589}` | 无样本时为 `null` | `cost.jsonl` 作者收工到同分支下次开工 | 正常/空态 |
| `overview.review_ratio` | `number` | 是 | 是 | `0.86` | `0.0`～`20.0` | 审验工时 / 作者工时；无作者工时为 `null` | 正常/空态 |
| `delta` | `object` | 是 | 否 | `{"baseline_label":"前 7 天","merged":"+4","first_pass_pct":"+7.3","median_wall_s":"-120","waste_pct":"-3.2","cache_hit_pct":"+3.6"}` | 6 键；无基线或 `ver` 模式下各变化量为 `null` | 当前窗口 vs 上一等长窗口 | 正常/空态 |
| `series.granularity` | `"hour" \| "day"` | 是 | 否 | `"day"` | 2 枚举 | 按 `days <= 2` 判定 | 全态 |
| `series.buckets[]` | `object[]` | 是 | 否 | `{"t0":1797552000,"done":6,"fail_ext":0,"fail_work":0,"merged":2,"conc":3,"first_pass_pct":100.0}` | `1`～`4000` 桶（`first_pass_pct` 可空） | `cost`/`landed`/`accepts`/`metrics.jsonl` | 正常/空态/大数据 |
| `efficiency.cache` | `object` | 是 | 否 | `{"n":42,"hit_pct_med":95.4,"hit_pct_weighted":95.1,"avg_net_input":86450,"est_cost_usd_avg":null,"by_mode":{...}}` | `est_cost_usd_avg` 未配本机单价必为 `null` | `metrics-cache.jsonl` + 可选本机 `pricing.json` | 正常/空态 |
| `efficiency.incremental` | `object` | 是 | 否 | `{"ci_total":20,"ci_incr":14,"ci_saved_s":11400,"accept_total":15,"accept_incr":10,"escaped_n":0,"escaped_pct":0.0,"breakers_open":["gamma-web"]}` | 8 键 | `metrics-incremental.jsonl` + `incr-breaker.json` | 正常/空态 |
| `quality_loop` | `object` | 是 | 否 | `top_rework`(Top 5)、`blocked_by_gate[]`、`bypass_by_gate[]`、`weeds_open`、`grades`（要求/效率/规矩） | 列表 `0`～`50` 项 | `accepts`/`blocked`/`bypass`/`grades`/`weeds.md` | 正常/空态 |
| `engines[]` | `object[]` | 是 | 否 | 含 `engine`/`family`/`status`/`health_score`/`static_cap`/`effective_cap`/`throttled`/`total`/`done`/`merged`/`rate`/`fail_kinds`/`first_pass`/`judge_valid`/`median_s`/`cache_hit_pct`/`avg_net_input`/`est_cost_usd_avg`/`cooldown_until`/`cooldown_reason`/`cooldown_text` | `0`～`30` 家（同 `by_engine`） | `cost`/`accepts`/`health_score`/`cooldown`/`pricing` | 正常/空态/大数据 |
| `projects[]` | `object[]` | 是 | 否 | 含 `project`/`total`/`done`/`completion_rate`/`merged`/`bypass_true`/`hold_resolved`/`breaker_open`/`weeds_open`/`first_pass`/`top_rework_branch`/`top_rework_count` | `0`～`50` 个（同 `by_project`） | 各项目账本聚合 | 正常/空态/大数据 |
| `compare` | `object` | 是 | 是 | 含 `mode`/`baseline_label`/`target_label`/`baseline`/`target`/`delta`/`metrics[]`/`verdict`/`reasons[]` | 未开启对比时为 `null` | `report._compare_block` | 正常/空态 |
| `disp_alive` | `boolean` | 是 | 否 | `true` | 布尔 | `dispatch.dispatch_alive()` | 实时段 |
| `machines_full` | `boolean` | 是 | 否 | `false`（单项目筛选时为 `true`） | 布尔 | `bool(project)` | 实时段 |
| `summary` | `object` | 是 | 否 | `{"running":3,"waiting":2,"done24":9,"merged24":3,"failed24":1,"judge_fail24":1,"failed_reasons":{"超时":1},"today_done":6,"today_merged":2,"now":1797645600}` | 10 键 | 实时汇总 | 实时段 |
| `alerts[]` | `object[]` | 是 | 否 | `[{"project":"beta-cli","job":"b1-legacy-sync","why":"停着：等人工确认接口版本","since":1797642000}]` | `0`～`200` 条（`since` 可空） | 调度室存活/`state.json`/`quota-wait`/`held` | 正常/空态/大数据 |
| `machines[]` | `object[]` | 是 | 否 | `[{"name":"local","display":"本机","running":1,"used":2,"total":8,"type":"local","reserve":1,"over":false}]` | `1`～`50` 台（`total`/`reserve` 可空） | `places` + `leases` + 只读 `probe` 缓存 | 正常/空态/大数据 |
| `running[]` | `object[]` | 是 | 否 | `[{"project":"alpha-service","job":"a1-report-schema","role":"作者","engine":"eng-a","place":"local","place_type":"local","cpu":2,"since":1797645000}]` | `0`～`200` 条 | `placing.active_leases`（剔除失效 ghost） | 正常/空态/大数据 |
| `waiting[]` | `object[]` | 是 | 否 | `[{"project":"beta-cli","job":"b2-exit-code-fix","role":"作者","engine":"eng-b","why":"等 eng-b 额度恢复","since":1797644700,"kind":"quota"}]` | `0`～`500` 条 | `queue`/`state.json`/`quota-wait` | 正常/空态/大数据 |
| `project_unmerged` | `Record<string, int\|null>` | 是 | 否 | `{"alpha-service":2,"beta-cli":null,"gamma-web":1}` | 与项目数同（非 git 仓为 `null`） | 本地 `git for-each-ref` 对照 `landed.tsv` | 正常/空态 |
| `cache_modes` | `Record<string, object>` | 是 | 否 | `{"cold":{"n":10,"avg_wall_s":980.0,"hit_pct_weighted":72.4,"avg_net_input":168000},"warm":{"n":32,"avg_wall_s":665.0,"hit_pct_weighted":97.8,"avg_net_input":60965}}` | `0`～`10` 种模式 | `board.cache_modes_for` | 正常/空态 |
| `markdown` | `string` | 是 | 否 | `"# 复盘：最近 7 天\n..."` | `0`～`200 KB` | `report.render_markdown(snap)` | 正常/空态 |

### 4.3 静态内嵌 `#board-data` 额外包装字段（`--out` 离线与首屏共享）

| 字段名 | 类型 | 必填 | 可空 | 说明 |
|---|---|---|---|---|
| `mode` | `"static" \| "serve"` | 是 | 否 | 决定前端走本地查表还是 `/api/data` + 60s 轮询 |
| `schema` / `now` / `project_names` / `versions` | 同上 | 是 | 否 | `static` 模式下 `versions` 预置最近 5 个版本 |
| `snapshots` | `Record<"1"\|"7"\|"30", Snapshot>` | 是 | 否 | `static` 必含 `1/7/30` 三档；`serve` 首屏仅含 `"7"` |
| `version_snapshots` | `Record<ver, Snapshot>` | 是 | 否 | `static` 预置最近 5 个版本全厂快照 |
| `version_compares` | `Record<"vA..vB", CompareBlock>` | 是 | 否 | `static` 预置最近 5 个版本两两对照 |
| `project_snapshots` | `Record<proj, Record<"1"\|"7"\|"30", Snapshot>>` | 是 | 否 | `static` 预置单项目 3 档时间窗快照 |
| `project_version_snapshots` | `Record<proj, Record<ver, Snapshot>>` | 是 | 否 | `static` 稀疏预置（仅含该项目真实有记录的版本） |
| `project_version_compares` | `Record<proj, Record<"vA..vB", CompareBlock>>` | 是 | 否 | `static` 预置单项目版本对照 |
| `compare_prev` / `project_compare_prev` | `Record` | 是 | 否 | `static` 预置全厂及单项目 `1d/7d/30d` 环比对照 |
| `markdowns` | `Record<string, string>` | 是 | 否 | 键格式：`all:<d>`、`proj:<p>:<d>`、`ver:<v>`、`proj:<p>:ver:<v>` |
| `cache_modes` | `Record<"1"\|"7"\|"30", CacheModes>` | 是 | 否 | 按时间窗分桶的 E1 冷热耗时汇总 |
| `live` / `project_live` | `object` / `Record<proj, LiveSubset>` | 是 | 否 | 全厂及按项目拆分实时段（`summary/alerts/running/waiting`） |
| `empty_snapshot` | `Snapshot` | 是 | 否 | `static` 模式无记录组合的空快照骨架，前端附加 `empty: true` 与 `empty_hint` |

### 4.4 脱敏真实样例（Normal 完整 `/api/data?days=7&compare=0.12.0-beta.5..0.12.0-beta.6`）

```json
{
  "schema": 2,
  "days": 7,
  "from": "2026-12-12T02:00:00Z",
  "to": "2026-12-19T02:00:00Z",
  "now": 1797645600,
  "scope": { "mode": "days", "days": 7, "ver": "", "tz": "UTC+08:00" },
  "project_names": ["alpha-service", "beta-cli", "gamma-web"],
  "versions": ["0.12.0-beta.5", "0.12.0-beta.6"],
  "overview": {
    "total": 56,
    "total_dispatch": 56,
    "done": 48,
    "completion_rate": 85.7,
    "failed": 8,
    "fail_kinds": { "quota": 2, "engine_fault": 0, "timeout": 2, "stopped": 1, "env": 1, "worker": 2 },
    "merged": 15,
    "bypass": 1,
    "bypass_true": 1,
    "hold_resolved": 64,
    "waste_wall_s": {
      "total": 3600,
      "external": 600,
      "quality": 3000,
      "by_kind": { "quota": 180, "engine_fault": 0, "timeout": 1800, "stopped": 240, "env": 420, "worker": 960 }
    },
    "first_pass": { "n": 15, "passed": 12, "pct": 80.0, "rework_rounds": 6 },
    "wall": { "n": 56, "avg_s": 892.9, "median_s": 740, "p80_s": 1320, "sum_s": 50000 },
    "handoff": { "n": 18, "avg_s": 310.5, "median_s": 24, "p80_s": 145, "sum_s": 5589 },
    "review_ratio": 0.86
  },
  "delta": {
    "baseline_label": "前 7 天",
    "merged": "+4",
    "first_pass_pct": "+7.3",
    "median_wall_s": "-120",
    "waste_pct": "-3.2",
    "cache_hit_pct": "+3.6"
  },
  "series": {
    "granularity": "day",
    "buckets": [
      { "t0": 1797033600, "done": 5, "fail_ext": 0, "fail_work": 1, "merged": 2, "conc": 2, "first_pass_pct": 100.0 },
      { "t0": 1797120000, "done": 7, "fail_ext": 1, "fail_work": 0, "merged": 2, "conc": 3, "first_pass_pct": 66.7 },
      { "t0": 1797206400, "done": 6, "fail_ext": 0, "fail_work": 1, "merged": 1, "conc": 2, "first_pass_pct": null },
      { "t0": 1797292800, "done": 8, "fail_ext": 1, "fail_work": 1, "merged": 3, "conc": 4, "first_pass_pct": 75.0 },
      { "t0": 1797379200, "done": 9, "fail_ext": 0, "fail_work": 1, "merged": 3, "conc": 4, "first_pass_pct": 100.0 },
      { "t0": 1797465600, "done": 7, "fail_ext": 1, "fail_work": 1, "merged": 2, "conc": 3, "first_pass_pct": 66.7 },
      { "t0": 1797552000, "done": 6, "fail_ext": 0, "fail_work": 0, "merged": 2, "conc": 3, "first_pass_pct": 100.0 }
    ]
  },
  "efficiency": {
    "cache": {
      "n": 42,
      "hit_pct_med": 95.4,
      "hit_pct_weighted": 95.1,
      "avg_net_input": 86450,
      "est_cost_usd_avg": null,
      "by_mode": {
        "cold": { "n": 10, "hit_pct_med": 70.2, "hit_pct_weighted": 72.4, "avg_net_input": 168000, "est_cost_usd_avg": null },
        "warm": { "n": 32, "hit_pct_med": 98.1, "hit_pct_weighted": 97.8, "avg_net_input": 60965, "est_cost_usd_avg": null }
      }
    },
    "incremental": {
      "ci_total": 20,
      "ci_incr": 14,
      "ci_saved_s": 11400,
      "accept_total": 15,
      "accept_incr": 10,
      "escaped_n": 0,
      "escaped_pct": 0.0,
      "breakers_open": ["gamma-web"]
    }
  },
  "quality_loop": {
    "top_rework": [
      { "project": "gamma-web", "branch": "factory-gamma-web-export-streaming-pagination-fix", "rounds": 3, "author_engine": "eng-b" },
      { "project": "alpha-service", "branch": "factory-alpha-service-ledger-replay", "rounds": 2, "author_engine": "eng-a" },
      { "project": "beta-cli", "branch": "factory-beta-cli-timeout-retry", "rounds": 1, "author_engine": "eng-b" }
    ],
    "blocked_by_gate": [
      { "gate": "验收", "count": 4 },
      { "gate": "自检", "count": 2 }
    ],
    "bypass_by_gate": [
      { "gate": "复审", "count": 1 }
    ],
    "weeds_open": 3,
    "grades": {
      "要求": { "pass": 11, "fail": 1 },
      "效率": { "pass": 10, "fail": 2 },
      "规矩": { "pass": 12, "fail": 0 }
    }
  },
  "engines": [
    {
      "engine": "eng-a",
      "family": "fam-a",
      "status": "active",
      "health_score": 91.5,
      "static_cap": 6,
      "effective_cap": 6,
      "throttled": false,
      "total": 36,
      "done": 33,
      "merged": 11,
      "rate": 91.7,
      "fail_kinds": { "quota": 0, "engine_fault": 0, "timeout": 1, "stopped": 0, "env": 1, "worker": 1 },
      "first_pass": { "n": 10, "passed": 9, "pct": 90.0 },
      "judge_valid": { "n": 14, "valid": 14, "pct": 100.0 },
      "median_s": 620,
      "avg_s": 760.5,
      "cache_hit_pct": 96.8,
      "avg_net_input": 74200,
      "est_cost_usd_avg": null,
      "cooldown_until": null,
      "cooldown_reason": "",
      "cooldown_text": ""
    },
    {
      "engine": "eng-b",
      "family": "fam-b",
      "status": "cooling",
      "health_score": 58.0,
      "static_cap": 4,
      "effective_cap": 2,
      "throttled": true,
      "total": 20,
      "done": 15,
      "merged": 4,
      "rate": 75.0,
      "fail_kinds": { "quota": 2, "engine_fault": 0, "timeout": 1, "stopped": 1, "env": 0, "worker": 1 },
      "first_pass": { "n": 5, "passed": 3, "pct": 60.0 },
      "judge_valid": { "n": 8, "valid": 7, "pct": 87.5 },
      "median_s": 980,
      "avg_s": 1131.1,
      "cache_hit_pct": 91.2,
      "avg_net_input": 108500,
      "est_cost_usd_avg": null,
      "cooldown_until": 1797847200,
      "cooldown_reason": "周额度冷却",
      "cooldown_text": "12-21 10:00（周额度冷却）"
    }
  ],
  "projects": [
    {
      "project": "alpha-service",
      "total": 32,
      "done": 28,
      "completion_rate": 87.5,
      "merged": 9,
      "bypass_true": 1,
      "hold_resolved": 41,
      "breaker_open": false,
      "weeds_open": 2,
      "first_pass": { "n": 9, "passed": 8, "pct": 88.9 },
      "top_rework_branch": "factory-alpha-service-ledger-replay",
      "top_rework_count": 2
    },
    {
      "project": "beta-cli",
      "total": 15,
      "done": 13,
      "completion_rate": 86.7,
      "merged": 4,
      "bypass_true": 0,
      "hold_resolved": 14,
      "breaker_open": false,
      "weeds_open": 1,
      "first_pass": { "n": 4, "passed": 3, "pct": 75.0 },
      "top_rework_branch": "factory-beta-cli-timeout-retry",
      "top_rework_count": 1
    },
    {
      "project": "gamma-web",
      "total": 9,
      "done": 7,
      "completion_rate": 77.8,
      "merged": 2,
      "bypass_true": 0,
      "hold_resolved": 9,
      "breaker_open": true,
      "weeds_open": 0,
      "first_pass": { "n": 2, "passed": 1, "pct": 50.0 },
      "top_rework_branch": "factory-gamma-web-export-streaming-pagination-fix",
      "top_rework_count": 3
    }
  ],
  "compare": {
    "mode": "versions",
    "baseline_label": "0.12.0-beta.5",
    "target_label": "0.12.0-beta.6",
    "baseline": {
      "label": "0.12.0-beta.5",
      "total": 46,
      "done": 38,
      "merged": 11,
      "first_pass_pct": 72.7,
      "median_wall_s": 860,
      "waste_pct": 10.4,
      "cache_hit_pct": 91.5,
      "escaped_pct": 0.0,
      "escaped_n": 0,
      "ci_incr": 8,
      "ci_saved_s": 6400
    },
    "target": {
      "label": "0.12.0-beta.6",
      "total": 56,
      "done": 48,
      "merged": 15,
      "first_pass_pct": 80.0,
      "median_wall_s": 740,
      "waste_pct": 7.2,
      "cache_hit_pct": 95.1,
      "escaped_pct": 0.0,
      "escaped_n": 0,
      "ci_incr": 14,
      "ci_saved_s": 11400
    },
    "delta": {
      "total": "+10",
      "done": "+10",
      "merged": "+4",
      "first_pass_pct": "+7.3",
      "median_wall_s": "-120",
      "waste_pct": "-3.2",
      "cache_hit_pct": "+3.6",
      "escaped_pct": "0",
      "ci_saved_s": "+5000"
    },
    "metrics": [
      { "metric": "merged", "label": "合并吞吐", "baseline": 11, "target": 15, "delta": "+4" },
      { "metric": "first_pass_pct", "label": "一次通过率", "baseline": 72.7, "target": 80.0, "delta": "+7.3" },
      { "metric": "median_wall_s", "label": "单件中位耗时", "baseline": 860, "target": 740, "delta": "-120" },
      { "metric": "waste_pct", "label": "失败浪费占比", "baseline": 10.4, "target": 7.2, "delta": "-3.2" },
      { "metric": "cache_hit_pct", "label": "缓存命中率", "baseline": 91.5, "target": 95.1, "delta": "+3.6" },
      { "metric": "ci_saved_s", "label": "增量省时", "baseline": 6400, "target": 11400, "delta": "+5000" },
      { "metric": "escaped_pct", "label": "全量兜底漏检率", "baseline": 0.0, "target": 0.0, "delta": "0" }
    ],
    "verdict": "净提效",
    "reasons": [
      "合并吞吐上升（11→15）",
      "单件中位耗时下降 14.0%（≥5%）",
      "一次通过率持平或上升",
      "失败浪费占比下降",
      "缓存命中率或增量省时上升"
    ]
  },
  "disp_alive": true,
  "machines_full": false,
  "summary": {
    "running": 3,
    "waiting": 2,
    "done24": 9,
    "merged24": 3,
    "failed24": 1,
    "judge_fail24": 1,
    "failed_reasons": { "超时": 1 },
    "today_done": 6,
    "today_merged": 2,
    "now": 1797645600
  },
  "alerts": [
    {
      "project": "beta-cli",
      "job": "b1-legacy-sync",
      "why": "停着：等人工确认接口版本",
      "since": 1797642000
    }
  ],
  "machines": [
    { "name": "local", "display": "本机", "running": 1, "used": 2, "total": 8, "type": "local", "reserve": 1, "over": false },
    { "name": "worker-node-01", "display": "worker-node-01", "running": 2, "used": 5, "total": 4, "type": "host", "reserve": 0.4, "over": true },
    { "name": "worker-node-02", "display": "worker-node-02", "running": 0, "used": 0, "total": null, "type": "host", "reserve": null, "over": false }
  ],
  "running": [
    { "project": "alpha-service", "job": "a1-report-schema", "role": "作者", "engine": "eng-a", "place": "local", "place_type": "local", "cpu": 2, "since": 1797645000 },
    { "project": "gamma-web", "job": "g4-table-stack-layout", "role": "验收", "engine": "eng-a", "place": "worker-node-01", "place_type": "host", "cpu": 3, "since": 1797644400 },
    { "project": "alpha-service", "job": "a2-cache-metrics", "role": "审查", "engine": "eng-b", "place": "worker-node-01", "place_type": "host", "cpu": 2, "since": 1797645240 }
  ],
  "waiting": [
    { "project": "beta-cli", "job": "b2-exit-code-fix", "role": "作者", "engine": "eng-b", "why": "等 eng-b 额度恢复", "since": 1797644700, "kind": "quota" },
    { "project": "gamma-web", "job": "g5-export-md", "role": "作者", "engine": "", "why": "等 g4-table-stack-layout（在跑）先做完", "since": 1797644200, "kind": "queue" }
  ],
  "project_unmerged": { "alpha-service": 2, "beta-cli": null, "gamma-web": 1 },
  "cache_modes": {
    "cold": { "n": 10, "avg_wall_s": 980.0, "hit_pct_weighted": 72.4, "avg_net_input": 168000 },
    "warm": { "n": 32, "avg_wall_s": 665.0, "hit_pct_weighted": 97.8, "avg_net_input": 60965 }
  },
  "markdown": "# 工厂复盘：最近 7 天（UTC+08:00）\n\n- 项目：alpha-service、beta-cli、gamma-web\n- 总派工 56 件，有效完成 48 件（85.7%），合并 15 件，真绕闸 1 次（条件兑现 64 次）\n- 验收一次过率 80.0%（12/15），单件中位耗时 12.3 分，失败浪费 7.2%\n"
}
```

### 4.5 五种 Mock 状态契约（供高保真样板状态开关与端到端测试）

高保真样板（`.factory/design/board/golden/`）须提供状态切换开关（URL 参数 `?mock=<状态>` 或样板调试条，正式生产页不暴露调试条），覆盖以下五种接口状态：

| 状态名（开关值） | HTTP 状态 / 时延 | 返回体契约 | 期望前端行为与核验点 |
|---|---|---|---|
| **正常（`normal`）** | `200 OK` / `<120ms` | 4.4 完整脱敏 JSON（含超配机器、跨天冷却、`null` 单价、非 git 仓 `unmerged: null`、折线空点 `first_pass_pct: null`） | 五层全量渲染，数字口径一致，本地时区生效，0 重叠/0 溢出/0 控制台错 |
| **空（`empty` 与 `empty_filter`）** | `200 OK` / `<100ms` | `empty`：`project_names: []`、`overview.total: 0`、`engines: []`、`projects: []`、`alerts: []`、`running: []`、`waiting: []`；`empty_filter`：项目列表非空但选中 `gamma-web` 在 `days=1` 下 `overview.total: 0` | `empty` 展示首厂上手引导卡与命令复制；`empty_filter` 展示筛选无结果提示与一键 `切到近 30 天` / `查看全部项目` 按钮，且 `machines_full=true` 标注 `全机占用` |
| **出错（`error_400` / `error_500` / `error_net`）** | `400 text/plain` / `500 text/plain` / 网络抛 `TypeError` | `400` 示例：`--ver 不能和 --compare prev 一起写：要看版本间对比请改用 --compare <vA>..<vB>\n`；`500` 示例：`internal error\n`；`error_net` 模拟断连 | 保留最后一次有效快照只读留底；顶部显 `role="alert"` 可读中文横幅；按错类给 `立即重试` / `重置默认视图` / `导出当前快照 JSON` 出口 |
| **慢（`loading_slow` 与 `timeout`）** | `200 OK` 延迟 `1800ms`；`timeout` 延迟 `>10000ms` | `loading_slow` 在 `1800ms` 后返回 `normal` 快照；`timeout` 触发客户端 `AbortController` 超时 | `<300ms` 无闪烁；`300ms` 顶栏显忙态、内容区 `aria-busy="true"` 保留旧视图；`>1000ms` 显耗时提示与 `取消` 按钮；连续切窗时旧请求被中止不倒灌；`>10s` 转出错态可一键重试 |
| **无权限（`unauth_401` 与 `unauth_404`）** | `401 Unauthorized`（外部网关）/ `404 Not Found`（`--key-file` 隐匿拒绝） | `unauth_401` 返回 `401` 空体或网关错误页；`unauth_404` 返回 `404 text/plain` `not found\n`（零业务数据泄露） | 立即停 60s 静默轮询；保留上次有效快照只读；顶部警示横幅明确区分网关认证失效（`401`）与钥匙 Cookie 失效（`serve` 下 `/api/data` 返 `404`），给 `重新加载页面` 与 `导出当前快照 JSON` 两个出口；绝不在页面弹窗索要明文钥匙 |

---

## 5. 现网代码差异清单与冻结治理

基于对 `scripts/board.py`、`scripts/board_ui.py` 与 `scripts/report.py` 的逐行核对，工程轨按本冻结契约施工时需同步修正以下 4 项现网偏差：

1. **KPI 卡序对齐**：修正 `board_ui.py` 客户端 `kpisHtml()` 第 3、4 卡顺序，与服务端 `_kpis()` 及本契约 1.1 节一致（卡 3 为 `交付节拍 P50`，卡 4 为 `失败浪费 & 真绕闸`）。
2. **显式浅/深主题开关**：在顶栏补齐 `#theme-toggle` 按钮与 `data-theme="light|dark"` 双主题变量切换（兼容系统 `prefers-color-scheme` 与 `file://` 无 `localStorage` 降级）。
3. **请求健壮性与错误/鉴权出口**：为 `loadAndRender()` 补齐 `AbortController` 防竞态、`<300ms` 防闪烁与 `>1s` 耗时提示、全部分支错误处理（`400/500/超时/断网/401/403/serve 404`）及 `ver + compare=prev` 前端防呆拦截，消除 `.catch()` 静默吞错。
4. **窄屏宽表与超长列表收敛**：在 `≤759px`（含 `≤430px`）将 12 列 `#worker-table` 与 9 列 `#project-table` 升级为垂直堆叠行卡，对超 5 条告警、超 10 台机器、超 20 个项目增加 `<details>` 折叠，保证 `fac ui shots` 量数 0 重叠、0 整页横向溢出、0 无省略硬截断。

> **冻结变更约束**：本契约冻结后，若需增删字段、改动命名或调整交互层级，须先交主幕僚评审，同步更新 `.factory/design/board/states.md` 与 `.factory/ui.tsv` 后再进入工程实现。

---

### 自检回执（对照 `ia-interaction.md`）
- [x] 已覆盖场景编号（S1–S3）、7 类走查人（P1–P7）、五层信息层级、统一叫法表、7+1 条完整操作反馈链、6 态完整矩阵与 Mock 接口契约。
- [x] 6 态关键字全部显式命中 `freeze.py` 机检规则（`正常`、`空态`、`加载`、`出错`、`超长`/`大数据`、`移动`/`窄屏`），空/错/慢/无权限均有可见反馈与明确出路。
- [x] 字段与脱敏样例严格按 `board.py` + `report.py` 真实形状取样并完成数学自洽校验，保留长分支名、`null` 单价、非 git 仓 `null` 与跨天冷却。
- [x] 全文严格脱敏（仅使用 `alpha-service` / `beta-cli` / `gamma-web`、`eng-a` / `eng-b`、`local` / `worker-node-01` / `worker-node-02`），无真实私名与私人机器名。