# 体验标准总纲（单一真源）

> 一切 UI、UX 与文案必须服务泳道图目标。脱离目标的装饰与解释均为噪音。

## 1. 六维 100 分制

| 维度 | 分值 | 审什么 |
|---|---|---|
| D1_goal 目标与泳道对齐 | 18 | 角色/交接/异常闭环；禁门面自嗨功能；正式交付物不混入过程自白/讨论稿标记 |
| D2_flow 链路清晰度与任务复杂度 | 16 | 3 秒看懂下一步；核心作业区不被侧栏挤窄；说不清用途的控件删掉；大量空项折叠汇总；先目的后例子；列表↔详情/深链返回保留上下文 |
| D3_copy 文案人味、常识术语与零冗余 | 16 | 行业正名不自造玄幻词；终端屏零工程黑话/裸枚举/协议码/ISO 时间戳；专业通识不硬译；清掉保姆式小字/自问自答/设问腔/警报腔/客服腔/造场景；标题名词短语+主谓宾陈述句；报错说清怎么了+下一步 |
| D4_ux 交互体验与边界防呆 6 态 | 15 | 6 态全有出路；不可逆动作二次确认且终态锁只读；未保存草稿防误丢；未输入默认 0 不满屏报红；慢操作分阶段进度；401 会话过期引导；权限守住；上传流式/受控临时目录 |
| D5_visual 视觉层级、克制优雅与宿主一致 | 15 | 呼吸留白；主次克制；反 AI 塑料感；Page vs App Screen 双标分流；首页/二级页/弹窗/授权页与 host-extend 同框对齐；深色模式官方 Logo 保原色；反填充三分法 |
| D6_reality 成品真可用性与防假通 | 20 | 设计期核 Mock 5 态契约与样板零死链；交工期核路由可达防 tree-shake；零假成功；实网协议/响应头/嵌套结构与真库零漂移；跨页数值/单位/版本号/状态灯自洽；DOM 程序化实测+真实截屏；权限/上传穷举 |

## 2. 放行硬线

由 `scripts/ui/ux.py` 确定性重算，按模式分列：

**UI 模式**（默认）：

- 总分 ≥ `FAC_UX_MIN_SCORE`（默认 85）
- 六维（`D1_goal:18 / D2_flow:16 / D3_copy:16 / D4_ux:15 / D5_visual:15 / D6_reality:20`）单维得分率均 ≥ 75%
- `vetos == []` 且 `veto_triggered == false`
- 0 条阻断/中危 finding（推荐规范填 `阻断`/`中`/`轻`；内核同时兼容识别 `中危`/`高`/`严重`/`blocker`/`critical`/`high`/`medium`/`major` 为不放行级别，不区分大小写，命中任一即计入阻断/中危 finding 并拦截；`轻`/`低`/`minor`/`low`/`建议` 放行）
- 本期目标全覆盖（`goals_missing == []` 且 `goals_checked` 非空）：`design` 阶段（以及 `product` 阶段显式传入 `--trace <goal-trace.json>` 时）由 `ux.py` 确定性核对 `goal-trace.json` 全部 `in_scope` 目标的 `id`，设计期 `goal-trace.json` 必填且至少包含 1 条 `in_scope != false` 的目标，漏掉任一 `in_scope` 目标即判 FAIL 并报 `目标未检查：<id>`；`product` 阶段（含纯 CLI 精简模式）未传 `--trace` 时按回执自身的 `goals_checked` / `goals_missing` 自查字段核验（`goals_checked` 为空或 `goals_missing` 非空仍拦）
- 必答 `Q1`–`Q10` 全部非空作答

**CLI/API 精简模式**（`--cli-mode`）：

- 总分 ≥ `FAC_UX_MIN_SCORE`（默认 85）
- 三维（`D1_goal:35 / D2_flow:35 / D3_copy:30`）单维得分率均 ≥ 75%
- 0 否决（`vetos == []` 且 `veto_triggered == false`）
- 0 条阻断/中危 finding（同上，`轻`/`低`/`minor`/`low`/`建议` 放行）
- 目标全覆盖（`goals_missing == []` 且 `goals_checked` 非空）：`product` 阶段显式传入 `--trace <goal-trace.json>` 时由 `ux.py` 确定性核对 `goal-trace.json` 全部 `in_scope` 目标；未传 `--trace`（含纯 CLI 精简模式）时按回执自身的 `goals_checked` / `goals_missing` 自查字段核验（`goals_checked` 为空或 `goals_missing` 非空仍拦）
- 必答 `Q1/Q2/Q3/Q8/Q9` 全部非空作答

任一不满足即 FAIL。

**旁路开关**：`FAC_UI=no` 或 `FAC_UI_DESIGN=off` 时，**仅对结构合法的 `stage == "design"` 回执默认旁路放行（返回 `ok=true` 并带 `bypass` 说明，传 `--no-bypass` 可强制严检）**；缺文件、坏 JSON、`stage == "product"` 及 `--cli-mode` 精简模式在任何情况下都不旁路。

## 3. 三环节共用标尺矩阵

| | 环节 1 设计前置 | 环节 2 设计后对抗审查 | 环节 3 交工前成品终验 |
|---|---|---|---|
| 产物 | `goal-trace.json` | `ux-review.json` stage=design | `ux-review.json` stage=product |
| 审什么 | 目标→交接→入口→验收地图、术语一词一义、6 态文案与出路、host-extend 约束 | D1–D6 全维 + V1–V10 + Q1–Q10 | 真可用性、假通、路由可达、实网/真库零漂移、DOM 实测 |
| 不重复 | — | 不重做 goal-trace | 不重做设计期契约 |

## 4. 分流规则

- **Page**（对外展示页）：大留白、营销层级，按 D5 Page 标准。
- **App Screen**（工具工作台）：密度优先，按 D5 App Screen 标准；不以展示页大留白误杀工具台。
- **CLI/API（`FAC_UI=no`）**：跳过界面冻结闸；仅在交工终验跑精简版 `D1_goal:35 / D2_flow:35 / D3_copy:30`。

Page 与 App Screen 双标分流：不一刀切否定已确认的柔和风格，也不以展示页标准误杀工具台。