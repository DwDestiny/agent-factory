# 0.12 工厂分析、复盘数据与新一代看板设计方案

> v0.1 · 2026-12-18 · 维护：主控（版本归属与需求评审见 `.factory/versions.md`）

## 1. 目标与设计原则

本方案在 `0.12.0-beta.5` 已落地的统一复盘底座（`scripts/report.py`、结构化 `fail_kind`、`accepts.tsv` 7 列化与跨天冷却）之上，补齐工厂的**复盘分析能力**与**新一代交互式看板**，服务两个高频日常场景：

1. **30 秒日常巡厂**：打开看板或运行一条命令，立刻看清现在卡在哪、谁在空转、哪家工人正在限流或掉健康分、要不要人插手。
2. **3 分钟定期与版本复盘**：按日、按周、按月或按版本号拉出完整报表，把“改完后到底变快、变稳、变省了没有”直接用对照数据算出来，并一键导出结构化复盘文档。

五条不可妥协的设计原则：

1. **单一事实源**：`fac report`、`fac board` 与调度室指标共读 `scripts/report.py` 同一套纯聚合函数，杜绝命令行和网页数字打架。
2. **结论先于明细**：先给“变好还是变坏”的决策指标与变化箭头，再展开失败浪费、返工热点、工人矩阵和项目明细，避免铺满文字墙。
3. **只读零副作用、离线全功能**：看板只读现有账本与探测缓存，绝不为刷新页面去连远程机器或触发新采样；静态导出（`--out`）的单个 HTML 文件不依赖任何外网 CDN，离线打开也能切换窗口、筛选项目和导出复盘。
4. **安全红线不变**：`--serve` 永远只监听 `127.0.0.1`；出公网必须带 `--key-file`（600 权限、至少 24 字符、`HttpOnly; Secure; SameSite=Lax` Cookie、未授权一律 404）；所有账本文字入页面前强制转义并去控制字符；私密单价与本机信息只留本机配置，绝不进公开仓库。
5. **本地时区无歧义**：所有时间戳存储用 UTC，看板端一律由浏览器换算成用户当地时区显示（包括跨天冷却恢复时刻），CLI 默认按运行环境本地时区显示并显式标注时区偏移，消灭跨时区错位误读。

---

## 2. 现有问题与口径修复清单

基于 `0.12.0-beta.5` 线上实跑与代码核对，先修掉当前分析与看板的四类硬伤：

| 现状问题 | 线上实测影响 | 本方案修复方式 |
|---|---|---|
| `bypass.tsv` 未区分真绕闸与条件兑现 | `fac hold --done` 写入的 `条件已兑现`/`条件转去发版前` 被算作绕闸，单日误报 70+ 次绕闸，淹没真实风险 | 沿用 `scripts/fac` 口径拆成两列：`bypass_true`（`$2 !~ /^条件/`）与 `hold_resolved`（`$2 ~ /^条件/`），同步修正 `report.py` 与 `metrics.py` 的 `metrics.jsonl` 记账 |
| 跨天冷却在服务端 UTC 与用户本地时区错位 | 服务端跑 UTC 时输出 `12-23 01:58`，与括号内上游提示的东八区 `09:58` 相差 8 小时 | 看板跨天冷却同样带 `data-utc`，由前端按浏览器时区拼装 `MM-DD HH:MM（原因）`；CLI 显式标时区或支持 `--tz local\|utc` |
| 数据散落多份账本，看板看不见质量、动态健康与效率北极星 | 现有 `board.py` 仅展示 6 段静态表格，缺失失败 6 桶、一次过率、返工热点、动态并发上限、缓存命中率与增量省时 | 在 `report.py` 汇总全部既有账本，向 CLI 和看板输出统一的 `schema: 2` 快照与版本/周期对照数据 |
| 看板无交互筛选、无版本对比、无复盘导出且单文件超 1800 行 | 无法在看板切 24h/7d/30d、下钻单项目或导出复盘，代码耦合在单一 `board.py` 难以演进 | 将视图渲染拆入独立模块 `scripts/board_ui.py`，提供同源只读 `/api/data` 与静态内嵌 JSON 双模式，前端原生 JS 实现零刷新交互与一键导出 |

---

## 3. 统一数据底座与 Schema 2 契约

### 3.1 账本来源全景（全部只读复用，不破坏既有文件格式）

| 账本 / 数据源 | 路径 | 抽取核心指标 | 容错兜底 |
|---|---|---|---|
| 派工成本流水 | `<proj>/_tmp/factory/cost.jsonl` | 收工总件数、有效完成率、6 类 `fail_kind` 计数与浪费工时、单件耗时（P50/P80/均值）、交接等待、按版本（`ver`）分组、角色占比（`review_ratio`） | 跳过 `ph="start"` 开工行；缺 `fail_kind` 老行按 `rc` 兜底；坏行跳过 |
| 验收流水 | `<proj>/_tmp/factory/accepts.tsv` | 单件首轮验收一次通过率、各分支返工轮次、审验引擎有效率（总验收中非环境失败占比） | 严格剔除 `环境失败`/`没结论`；兼容老 5/6 列与新 7 列 |
| 合并台账 | `<proj>/_tmp/factory/landed.tsv` | 合并件数、按版本分布、单件平均审验/作者轮次、合并分支关联的真绕闸数 | 缺列按空串或 0 兜底 |
| 绕闸与拦闸台账 | `<proj>/_tmp/factory/bypass.tsv`、`blocked.tsv` | 真绕闸次数与按闸名分布、条件兑现/转发版前次数、各道质量闸拦截频次 | 严格按第 2 列 `^条件` 拆分 |
| 缓存与 Token 账本 | `<proj>/_tmp/factory/metrics-cache.jsonl` | 前缀缓存命中率（P50/加权）、每件净输入/缓存读/写 Token、`cold` 与各温模式耗时对比 | 文件不存在时返回空块，面板优雅降级 |
| 增量验证账本与熔断器 | `<proj>/_tmp/factory/metrics-incremental.jsonl`、`.factory/pump/incr-breaker.json` | 增量 CI / 增量验收命中占比、累计估算省时、全量兜底漏检率（`escaped_at_full`）、熔断器状态 | 同上 |
| 巡园自进化台账 | `<proj>/_tmp/factory/grades.tsv`、`.factory/weeds.md` | 过程抽查三维度（要求/效率/规矩）合格率、台账中 `待拔根` 条目数 | 同上 |
| 工人动态健康与冷却 | `scripts/health_score.py`、`<FAC_HOME>/cooldown/`、`<FAC_HOME>/quota/` | 滑动窗口健康分（0～100）、静态/动态有效并发上限、是否处于限流收缩、冷却恢复 epoch 与原因、额度余量 | 软导入 `health_score`，缺失或关开关时退回静态展示 |
| 调度室实时与小时态 | `<FAC_HOME>/dispatch/metrics.jsonl`、`leases/`、`probe/`、各项目 `state.json` | 实时在跑/排队/告警、机器核数占用与保留阈值、小时级并发曲线与质检开销比 | 损坏 JSON 单文件跳过，不影响其余项目 |
| 本机单价参考（可选） | `<FAC_HOME>/pricing.json`（仅本机，绝不入仓） | 按引擎估算单件参考费用（`$/件`）与区间总费用 | 文件不存在或引擎未登记时完全不显示金额，仅显示 Token |

> **说明（`pricing.json` 边界）**：公开仓库不内置任何模型价格表。若用户需要查看参考美元费用，可在本机 `~/.config/factory/pricing.json` 按需填写各引擎每百万 Token 的 `input`、`cache_read`、`cache_write`、`output` 参考价；未配置时所有界面自动展示净 Token 指标，不出现错误或 `$0` 误导。

### 3.2 `scripts/report.py` 扩展契约（`schema: 2`，100% 向后兼容）

保留 `0.12.0-beta.5` 的全部既有顶层键（`days`、`from`、`to`、`now`、`project_names`、`overview`、`engines`/`by_engine`、`projects`/`by_project`），向后兼容新增以下结构化字段：

```json
{
  "schema": 2,
  "scope": { "mode": "days|period|ver", "days": 7, "ver": "", "tz": "UTC+08:00" },
  "overview": {
    "total": 83,
    "done": 69,
    "completion_rate": 83.1,
    "merged": 12,
    "bypass_true": 1,
    "hold_resolved": 71,
    "bypass": 1,
    "fail_kinds": { "quota": 0, "engine_fault": 0, "timeout": 2, "stopped": 0, "env": 6, "worker": 6 },
    "waste_wall_s": { "total": 4200, "external": 1200, "quality": 3000, "by_kind": {} },
    "first_pass": { "n": 9, "passed": 7, "pct": 77.8, "rework_rounds": 4 },
    "wall": { "n": 83, "avg_s": 1224, "median_s": 990, "p80_s": 1680 },
    "handoff": { "n": 17, "avg_s": 858, "median_s": 17, "p80_s": 120 },
    "review_ratio": 1.15
  },
  "delta": {
    "baseline_label": "前 7 天",
    "merged": "+4",
    "first_pass_pct": "+6.2",
    "median_wall_s": "-180",
    "waste_pct": "-4.5",
    "cache_hit_pct": "+3.1"
  },
  "series": {
    "granularity": "hour|day",
    "buckets": [
      { "t0": 1797500000, "done": 5, "fail_ext": 1, "fail_work": 0, "merged": 2, "conc": 3, "first_pass_pct": 80.0 }
    ]
  },
  "efficiency": {
    "cache": { "n": 40, "hit_pct_med": 96.4, "hit_pct_weighted": 97.1, "avg_net_input": 84000, "est_cost_usd_avg": null, "by_mode": {} },
    "incremental": { "ci_total": 18, "ci_incr": 12, "ci_saved_s": 9600, "accept_total": 15, "accept_incr": 10, "escaped_n": 0, "escaped_pct": 0.0, "breakers_open": [] }
  },
  "quality_loop": {
    "top_rework": [ { "project": "demo", "branch": "factory-x", "rounds": 3, "author_engine": "eng-a" } ],
    "blocked_by_gate": [ { "gate": "验收", "count": 4 } ],
    "bypass_by_gate": [ { "gate": "复审", "count": 1 } ],
    "weeds_open": 3,
    "grades": { "要求": { "pass": 8, "fail": 1 }, "效率": { "pass": 7, "fail": 2 }, "规矩": { "pass": 9, "fail": 0 } }
  },
  "engines": [
    {
      "engine": "eng-a",
      "family": "fam-a",
      "status": "active|throttled|cooling|disabled",
      "health_score": 88.5,
      "static_cap": 6,
      "effective_cap": 6,
      "throttled": false,
      "total": 27,
      "done": 27,
      "merged": 8,
      "rate": 100.0,
      "fail_kinds": {},
      "first_pass": { "n": 5, "passed": 4, "pct": 80.0 },
      "judge_valid": { "n": 12, "valid": 12, "pct": 100.0 },
      "median_s": 660,
      "cache_hit_pct": 97.5,
      "avg_net_input": 78000,
      "est_cost_usd_avg": null,
      "cooldown_until": null,
      "cooldown_reason": "",
      "cooldown_text": ""
    }
  ],
  "versions": ["0.12.0-beta.4", "0.12.0-beta.5"],
  "compare": null
}
```

> **口径变更注意**：`overview.bypass` 修正为等于 `overview.bypass_true`（不再把 `hold --done` 条件行混入），同时保留 `overview.hold_resolved` 单独汇报，避免任何历史脚本继续把条件兑现误当绕闸。

---

## 4. CLI 复盘命令升级（扩展 `fac report`）

不新增平行子命令，直接在现有 `fac report` 上扩展复盘、对照与导出能力，保持既有调用方式 100% 兼容：

| 用法 | 作用 | 典型场景 |
|---|---|---|
| `fac report` | 默认最近 7 天当前项目复盘（走 `cli_ui` 紧凑排版） | 项目日常速查 |
| `fac report --all --period day\|week\|month` | 全厂按天 / 周 / 月复盘（`--period` 与 `--days` 互斥） | 每日晨检、每周复盘 |
| `fac report --all --ver <版本号>` | 按账本 `ver` 列汇总单个版本的完整交付、质量与效率 | 发版前/发版后验收 |
| `fac report --all --compare prev` | 与上一个等长窗口自动对照，输出核心指标增减与 `净提效/持平/退化` 结论 | 周环比复盘 |
| `fac report --all --compare <vA>..<vB>` | 两个版本并排对照（吞吐、一次过率、单件 P50、浪费占比、缓存命中、增量省时） | 验证版本优化是否真实提效 |
| `fac report --all --period week --md` | 输出干净的 Markdown 复盘报告（含结论摘要、KPI 对比表、失败浪费、工人矩阵、项目热点、待处理动作） | 一键贴入周报、PR 或群聊 |
| `fac report --all --json` | 输出稳定的 `schema: 2` JSON（与看板 `/api/data` 同构） | 外部脚本或二次分析 |
| `fac report --tz local\|utc` | 显式控制输出时区（默认 `local`，标题注明时区如 `UTC+08:00`） | 远程 UTC 服务器消除时差误解 |

### 4.1 复盘结论自动判定规则（CLI 与看板共用）

在 `--compare` 对照与看板版本对比中，按以下确定性规则生成结论徽标（不做主观编造）：

- **样本不足**：任一侧有效完成件数 `< 5` 时标记 `样本不足（继续观察）`，不做优劣定论。
- **发现退化**：满足任一条即判红——① 单件一次通过率下降 `> 5` 个百分点；② 单件中位耗时上升 `> 10%`；③ 全量兜底漏检率 `> 5%`；④ 失败浪费工时占比上升 `> 5` 个百分点。
- **净提效**：未触发退化，且满足至少两条正向改善——合并吞吐上升、单件中位耗时下降 `≥ 5%`、一次通过率持平或上升、失败浪费占比下降、缓存命中率或增量省时上升。
- **基本持平**：其余情形标记 `基本持平`。

---

## 5. 新一代交互式看板 UI 设计

### 5.1 视觉定位与色彩排版规范

- **美学风格**：**克制工程遥测台（Clean Editorial Telemetry）**——拒绝花哨拟物、玻璃拟态与大面积高饱和背景，靠清晰的层级间距、轻边框卡片、精细等宽数字与高对比排版让数据自己说话。
- **字体系统**：全部采用系统无衬线字体栈（`-apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", "Hiragino Sans GB", "Microsoft YaHei", sans-serif`），所有数字、时间、百分比、版本号强制 `font-variant-numeric: tabular-nums` 垂直对齐；命令与分支名用系统等宽字体。
- **设计令牌（浅色默认 + 自动适配 `prefers-color-scheme: dark`）**：

| 令牌用途 | 浅色模式 | 深色模式 | 使用规则 |
|---|---|---|---|
| 页面画布 `--bg` | `#FAF9F7`（暖宣纸白） | `#111214`（深岩炭） | 页面主背景，长时间阅读不刺眼 |
| 卡片表面 `--surface` | `#FFFFFF` | `#191B1F` | KPI 卡、图表卡、表格容器，1px 轻边无重阴影 |
| 次级底色 `--surface-2` | `#F3F2EE` | `#22252B` | 表头、分段控制器底槽、折叠条 |
| 主文字 `--ink` | `#18181B` | `#F3F4F6` | 标题、KPI 大数字、主名称 |
| 辅文字 `--muted` | `#646873` | `#9CA3AF` | 标签、单位、时间戳、次级说明 |
| 细分隔线 `--line` | `#E6E4DF` | `#2A2E37` | 卡片边框与行分隔 |
| 正常/提效 `--ok` | `#15803D`（底 `#ECFDF3`） | `#4ADE80`（底 `#0D2818`） | 一次过率达标、正向 Delta、能接活、熔断正常 |
| 预警/冷却 `--warn` | `#B45309`（底 `#FEF3C7`） | `#FBBF24`（底 `#2D220B`） | 冷却恢复、降权收缩、样本不足、待拔根偏高 |
| 阻断/故障 `--err` | `#B91C1C`（底 `#FEF2F2`） | `#F87171`（底 `#311316`） | 告警卡点、退化提示、失败浪费、超配红条 |
| 活跃/进度 `--info` | `#1D4ED8`（底 `#EFF6FF`） | `#60A5FA`（底 `#13233E`） | 在跑任务、选中标签、主趋势折线 |

### 5.2 五层自上而下信息架构

页面最大宽度 `1240px`（居中，左右留白 `24px`），从上到下按“先定局 → 再处置 → 查根因 → 调工人 → 看长期效率”展开：

```text
┌────────────────────────────────────────────────────────────────────────────┐
│ [● 调度室在线] 工厂复盘与实时看板   [24h|7d|30d|按版本] [全部项目 ▾] [对比] [导出MD] [JSON] │
├────────────────────────────────────────────────────────────────────────────┤
│ 第一层 · 5 张北极星 KPI 决策卡（大数字 + 上期对比 Delta 徽标 + 一句口径注解）      │
│ [吞吐与合并]  [验收一次过率]  [交付节拍 P50]  [失败浪费 & 真绕闸]  [缓存命中 & 省时] │
├────────────────────────────────────────────────────────────────────────────┤
│ 第二层 · 实时厂况（Live Operations）                                         │
│ ┌─ 要你处理（有则置顶砖红条 + 处置命令；无则折叠单行绿条）───────────────────┐ │
│ ├─ 机器资源池（40% 宽：真实占核/总核 + 保留阈值刻度）─┬─ 在跑与排队（60% 宽）─┤ │
├────────────────────────────────────────────────────────────────────────────┤
│ 第三层 · 趋势与根因诊断（Trends & Root Cause）                               │
│ ┌─ 主趋势图（24h 柱+并发线 / 7d-30d 日产出+一次过折线）─────────────────────┐ │
│ ├─ 失败浪费 6 桶条（外部限流故障 vs 工人超时，附浪费工时）─┬─ 返工热点 & 园丁闭环 ─┤ │
├────────────────────────────────────────────────────────────────────────────┤
│ 第四层 · 工人效能与动态调度矩阵（Worker Matrix）                              │
│ 引擎 | 状态(本地时区冷却) | 健康分 & 动态上限 | 完成/合并 | 失败拆解 | 一次过/审验 | P50 | 缓存/Token │
├────────────────────────────────────────────────────────────────────────────┤
│ 第五层 · 项目对比 & 效率北极星（Projects & Efficiency North Star）           │
│ ┌─ 按项目健康表（点击行直接下钻筛选）──────┬─ E1 缓存冷热对比 & E2/E3 增量省时/漏检 ─┐ │
└────────────────────────────────────────────────────────────────────────────┘
```

各层交互与信息约束：

1. **顶栏（Sticky Control Bar）**：
   - 随滚动吸顶，高度 `56px`，移动端自动折成两行；
   - 切换时间窗（`24h / 7d / 30d / 按版本`）或项目筛选时，无需整页刷新即可重绘全部卡片与图表，同时同步更新 URL 查询参数（如 `?days=7&project=demo`），方便直接分享链接；
   - 点击 `版本对比` 展开精简对照条（选择 `基线版本` vs `目标版本`），紧接顶栏下方展开版本 Delta 面板与自动结论标签；
   - 点击 `导出复盘 .md` 立刻生成与 `fac report --md` 同口径的 Markdown 文件触发浏览器下载（或一键复制到剪贴板）；点击 `复制 JSON` 导出当前视图快照。
2. **第一层 · 5 张 KPI 决策卡**：
   - 桌面 5 列等宽网格（`≥1100px`），平板 3+2（`760px～1099px`），手机 2 列紧凑网格（`<760px`），每张卡不超过 3 行文字：指标名、主数字（`1.65rem` 半粗）、上期对比徽标 + 一句辅助数据；
   - “失败浪费 & 真绕闸”卡明确分开展示“失败工时占比”与“真绕闸 N 次”，并将“条件兑现 M 次”放进弱化辅助说明，彻底杜绝假警报。
3. **第二层 · 实时厂况**：
   - 机器池每台机器画双段水平进度条：已占核（主色）+ 保留阈值虚线刻度；超配时进度条切 `--err`；
   - 在跑与排队默认展示前 20 条（按项目分组），超出收进 `<details>`；每条带清晰小徽标区分 `作者 / 审查 / 验收 / 巡园`，排队条目突出等待原因。
4. **第三层 · 趋势与根因**：
   - 纯 SVG 手绘图表（不引入 ECharts/Chart.js），含网格线、Y 轴刻度、浏览器本地时区 X 轴刻度、键盘 `Tab` 可聚焦热区与防溢出的悬浮 Tooltip；
   - 失败浪费条按“外部不可控（限流 + 引擎故障 + 环境）”与“质量/超时（超时 + 工人 + 被停）”两组配色堆叠，一目了然该调调度还是该改任务书；
   - 返工热点卡列 Top 5 返工分支；右侧同卡展示 `blocked.tsv` 拦截 Top 3、`.factory/weeds.md` 待拔根条数与 `grades.tsv` 三维度合格率，形成质量闭环。
5. **第四层 · 工人效能与动态调度矩阵**：
   - 每家引擎一行，展示：`健康分（0～100 小进度条）`、`并发（有效上限/静态上限，被收缩时挂琥珀徽标）`、`状态（冷却跨天自动按浏览器时区显示 MM-DD HH:MM（原因））`、`作者一次过率` 与 `审验有效率` 双质量列、以及 `缓存命中率 / 每件净输入 Token（或估算 $/件）`；
   - 支持点击表头按完成数、健康分、一次过率、中位耗时前端即时排序。
6. **第五层 · 项目对比与效率北极星**：
   - 项目表每行展示派工、完成率、合并、未合、一次过率、返工最多分支、增量熔断状态；点击项目名即切换顶栏项目筛选，再次点击取消；
   - 效率北极星卡直接对齐 `.factory/plan/efficiency-0.12.md` 五项指标：展示冷启 vs 温模式命中率与耗时、增量 CI/验收触发率、累计省时、全量兜底漏检率（`escaped_at_full`）以及熔断器开/关状态。

### 5.3 双模式运行与自动刷新机制

| 运行模式 | 数据承载方式 | 交互能力 | 适用场景 |
|---|---|---|---|
| `--serve` 本机/隧道服务 | 首屏服务端直出完整 HTML（无 JS 也能看核心静态内容）+ 新增只读 JSON 接口 `/api/data?days=...&project=...&ver=...&compare=...` | 完整交互（任意时间窗、项目下钻、版本对比、导出 MD/JSON）；页面可见且用户未在操作时每 60 秒静默拉 `/api/data` 局部刷新（不闪屏、不丢当前筛选态） | 日常后台常驻 `factory-board.service` |
| `--out <文件>` 静态导出 | 在 HTML 尾部内嵌转义安全的 `<script type="application/json" id="board-data">`（含 24h / 7d / 30d 与最近 5 个版本预计算快照） | 离线双击打开即可切换 24h / 7d / 30d、单项目筛选、版本对比与导出 MD/JSON，无报错 | 离线归档、发给他人评审 |

> **安全约束**：`/api/data` 走与 `/` 完全相同的 `_key_auth()` 鉴权、`Cache-Control: no-store`、`Referrer-Policy: no-referrer`、`X-Robots-Tag: noindex`、`X-Content-Type-Options: nosniff` 和 GET/HEAD 白名单；静态内嵌 JSON 强制转义 `</` 为 `<\/` 防止 `</script>` 注入。

---

## 6. 模块边界与分期拆活（排入 `0.12.0-beta.6`）

将落地工作拆成两件边界清晰、可先后或配合推进的施工件（具体进度以 `.factory/versions.md` 为准）：

| 件 | 地盘（文件边界） | 核心交付 | 独立验收硬门禁 |
|---|---|---|---|
| **A1 复盘分析与版本对比引擎** | `scripts/report.py`、`scripts/metrics.py`（仅修 `bypass.tsv` 过滤口径）、`scripts/selfcheck/cli_health.sh`（或独立复盘自检节） | ① 修复 `bypass.tsv` 真绕闸 vs `^条件` 口径（`report.py` + `metrics.py`）；② `schema: 2` 统一快照（整合 `cost`/`accepts`/`landed`/`bypass`/`blocked`/`metrics-cache`/`metrics-incremental`/`grades`/`weeds`/`health_score`/可选 `pricing.json`）；③ 扩展 `fac report` 支持 `--period`、`--ver`、`--compare prev\|vA..vB`、`--md`、`--tz` 及净提效/退化自动判定；④ 补足负向与跨时区自检用例 | 既有 `fac report` 全部自检零破坏；`bypass.tsv` 含 50 条 `条件已兑现` + 1 条真绕闸时 `bypass_true=1` 且 `hold_resolved=50`；`--compare` 准确检出退化与提效；`--md` 与 `--json` 口径逐项一致 |
| **A2 新一代交互式看板 UI** | `scripts/board.py`（路由、采集、鉴权、`/api/data` 与缓存）、新文件 `scripts/board_ui.py`（CSS/HTML/SVG/内联 JS 渲染层）、`scripts/selfcheck/board.sh`、`.agents/skills/verify-factory/features/board.md`（若需刷新） | ① 从 `board.py` 剥离渲染层至 `board_ui.py`，控制单文件体量；② 实现五层信息架构、浅色/深色双主题、纯 SVG 趋势图与失败浪费条、工人健康与动态并发矩阵、效率北极星与版本对比视图；③ 实现 `/api/data`（与 `/` 同级安全鉴权）与 `--out` 静态内嵌离线双模式、60s 静默刷新不丢筛选态、一键导出 Markdown/JSON；④ 跨天冷却全走浏览器本地时区渲染 | `board.sh` 全部安全/XSS/鉴权/跨平台测试全绿；`fac ui shots`（含 `measure.json`）+ `fac ui check` 在桌面 `1440×900` 与移动 `390×844`、浅色与深色模式下均满足 0 元素重叠、0 横向溢出、0 控制台错误、对比度达标；`fac report --all --days 7 --json` 与 `/api/data?days=7` 核心数字 100% 一致 |

---

## 7. 验收与效果核对标准

`A1`、`A2` 合入 `0.12.0-beta.6` 后，用真实在册项目数据完成四项实测验证才算闭环：

1. **口径零分歧**：同时间窗口下，对比 `fac report --all --days 7 --json` 与看板 `/api/data?days=7`，总派工、有效完成、合并数、真绕闸、条件兑现、一次通过率、各引擎失败分桶与中位耗时完全一致。
2. **时区零错位**：在 UTC 环境下运行服务、在东八区（或指定 `TZ`）浏览器打开，跨天冷却恢复时刻与图表 X 轴均精确按本地时区显示。
3. **离线与大样本稳健**：在 0 条记录空厂、单项目损坏 JSON、以及上千条历史记录三个场景下，页面渲染耗时 `< 500ms`、无未捕获 JS 错误、静态 `--out` 脱离服务双击打开仍可正常切换与导出。
4. **视觉真机把关**：通过 `fac ui shots`（产出 `manifest.json` + `measure.json`）与 `fac ui check` 留下桌面/移动、浅色/深色截图与量数回执，确保信息密度舒适、可读性强、无截断重叠。
