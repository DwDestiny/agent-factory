# 结构化回执契约

> 工具入口：`scripts/ui/ux.py` 可用快捷命令 `fac ui ux <子命令>` 调用（等价 `python3 scripts/ui/ux.py <子命令>`）。

## 1. goal-trace.json v1

顶层字段（对应 `scripts/ui/ux.py` 的 `validate_goal_trace`）：

- `v`：整数 `1`。
- `module`：非空字符串。
- `source`：`"map.md"` 或 `"goal.md"`。
- `goals`：非空对象数组。每项必须为对象，含：
  - `id`：唯一非空字符串；
  - `system`、`role`、`action`、`handoff`：均为非空字符串；
  - `in_scope`：布尔值，默认 `true`；
  - 凡 `in_scope != false`，必带非空字符串数组 `entry_pages` 与 `feature_maps`。
- `glossary`（可选）：`{字符串: 字符串}` 字典，术语→定义，一词一义。

注意：6 态清单写在同目录 `states.md`（覆盖正常/空态/加载/出错/超长大数据/≤430px 窄屏 6 态），不是 `goal-trace.json` 的字段；`goals_missing` 属于 `ux-review.json`，不在 `goal-trace.json` 里。

最小合法示例：

```json
{
  "v": 1,
  "module": "board",
  "source": "map.md",
  "goals": [
    {
      "id": "G1",
      "system": "web",
      "role": "主管",
      "action": "查看未跟进",
      "handoff": "名单交回主管",
      "in_scope": true,
      "entry_pages": ["/board"],
      "feature_maps": ["/board 未跟进列表"]
    }
  ],
  "glossary": {"跟进": "对客户的回访动作"}
}
```

## 2. ux-review.json v1

字段（对应 `scripts/ui/ux.py` 的 `evaluate_review`）：

- `v`：整数 `1`。
- `stage`：`"design"` 或 `"product"`。
- `dimensions`：**JSON 对象**（不是数组），每个键映射到 `{"max": <权重整数>, "score": <0..max 数值>, "evidence": "<非空实证字符串>"}`：
  - UI 模式（默认，6 维）：`D1_goal` (18)、`D2_flow` (16)、`D3_copy` (16)、`D4_ux` (15)、`D5_visual` (15)、`D6_reality` (20)；
  - CLI 精简模式（命令行 `--cli-mode` 开关触发，3 维）：`D1_goal` (35)、`D2_flow` (35)、`D3_copy` (30)。
- `vetos`：合法否决码列表（空列表 `[]` 才通过）。
- `veto_triggered`：`false`（通过时必须为 `false`）。
- `findings`：对象列表（推荐规范填 `阻断`/`中`/`轻`，`低` 是 `轻` 的别名；`轻`/`低` 级允许，阻断/中危级须为 0 条）。内核同时兼容识别 `中危`/`高`/`严重`/`blocker`/`critical`/`high`/`medium`/`major` 为不放行级别（不区分大小写，命中任一即计入阻断/中危 finding 并拦截），`轻`/`低`/`minor`/`low`/`建议` 放行。
- `goals_checked`：非空目标 ID 字符串列表（如 `["G1"]`），对应 `goal-trace.json` 的 `goals[].id`；设计期须覆盖 `goal-trace.json` 中全部 `in_scope` 目标。
- `goals_missing`：`[]`（本期目标须全覆盖）。
- `questions_answered`：**JSON 对象**（键为 `Q1`–`Q10` 或 CLI 的 `Q1`/`Q2`/`Q3`/`Q8`/`Q9`，值为非空字符串或 `{"answer": "<非空串>"}`），或 `[{"id": "Q1", "answer": "<非空串>"}, ...]` 对象数组（**不能是纯字符串数组**）。
- `stage == "design"`：必带 64 位十六进制 `target_digest`（`[0-9a-fA-F]{64}`，不区分大小写，如 `"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"`）。摘要口径对齐 `scripts/ui/ux.py` 实装：覆盖整模块目录普通文件与内部软链，仅排除顶层 `ux-review.json`、`.git`、`__pycache__`、`.DS_Store`（软链断链或指向模块外判失败）。
- `stage == "product"`：必带 7–40 位十六进制 `head_sha` 与非空字符串 `round`（如 `"r1-a1b2c3d4"`，**必须是字符串，不能是数字**）。

CLI 精简模式由命令行 `--cli-mode` 开关触发，而不是靠 JSON 内写 `mode`。

### UI 模式最小合法示例

> 注意：下方 `target_digest` 的 `0123...cdef` 仅为 64 位十六进制格式占位符，不是真实摘要。实际核验前必须先跑 `python3 "$UX_PY" digest .factory/design/<模块名> --root . --json`（或快捷命令 `fac ui ux digest .factory/design/<模块名> --root . --json`）取真实 `digest` 填入，否则带 `--mod-dir` 实跑必报 `STALE_DIGEST`！

```json
{
  "v": 1,
  "stage": "design",
  "target_digest": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
  "dimensions": {
    "D1_goal": {"max": 18, "score": 17, "evidence": "角色与交接闭环完整"},
    "D2_flow": {"max": 16, "score": 15, "evidence": "3 秒看懂下一步"},
    "D3_copy": {"max": 16, "score": 15, "evidence": "术语全站同步"},
    "D4_ux": {"max": 15, "score": 14, "evidence": "6 态全有出路"},
    "D5_visual": {"max": 15, "score": 14, "evidence": "与宿主同框对齐"},
    "D6_reality": {"max": 20, "score": 19, "evidence": "无假成功，路由可达"}
  },
  "vetos": [],
  "veto_triggered": false,
  "findings": [],
  "goals_checked": ["G1"],
  "goals_missing": [],
  "questions_answered": {
    "Q1": "主管第一眼看到未跟进名单",
    "Q2": "能，主按钮直达筛选",
    "Q3": "空态引导去建客户，出错可重试，窄屏切列表",
    "Q4": "删除需二次确认，终态只读",
    "Q5": "术语含 aria-label 与回执已同步",
    "Q6": "Mock 5 态契约无死链",
    "Q7": "路由可达，无 tree-shake 丢页",
    "Q8": "已核真实请求与刷新持久",
    "Q9": "跨页数值与状态灯自洽",
    "Q10": "已做 DOM 程序化实测与真实截屏"
  }
}
```

### CLI 模式最小合法示例（`--cli-mode`，精简版 D1:35 D2:35 D3:30）

```json
{
  "v": 1,
  "stage": "product",
  "head_sha": "a1b2c3d4",
  "round": "r1-a1b2c3d4",
  "dimensions": {
    "D1_goal": {"max": 35, "score": 33, "evidence": "命令输出对齐泳道目标"},
    "D2_flow": {"max": 35, "score": 32, "evidence": "子命令与参数清晰"},
    "D3_copy": {"max": 30, "score": 28, "evidence": "终端提示零工程黑话"}
  },
  "vetos": [],
  "veto_triggered": false,
  "findings": [],
  "goals_checked": ["G1"],
  "goals_missing": [],
  "questions_answered": {
    "Q1": "用户第一眼知道要跑哪个子命令",
    "Q2": "能，帮助与报错给出下一步",
    "Q3": "空输出、加载提示、出错重试与窄终端各有出路",
    "Q8": "已核真实请求与落盘持久",
    "Q9": "跨命令数值、单位与版本号自洽"
  }
}
```

## 3. 核验语义

- `scripts/ui/ux.py` **完全忽略** JSON 内自填的 `total_score`、`pass`、`verdict`，一律按 `dimensions` 重算总分与单维得分率。
- `FAC_UX_MIN_SCORE`（或命令行 `--min-score`）：默认 `85`，仅允许提档（`85..100`）；低于 `85` 自动告警并钳位为 `85`（只能提档，不能降档）。
- `findings` 级别：推荐规范填 `阻断`/`中`/`轻`（`低` 映射为 `轻`）；内核同时兼容识别 `中危`/`高`/`严重`/`blocker`/`critical`/`high`/`medium`/`major` 为不放行级别（不区分大小写），`轻`/`低`/`minor`/`low`/`建议` 放行。
- `stage == "design"`：
  - 校验 `target_digest` 为 64 位十六进制（不区分大小写 `[0-9a-fA-F]{64}`），并**强制对模块目录重算 `digest` 并比对相等**；不一致或缺有效设计模块目录即报 `STALE_DIGEST` 判 FAIL（`--expect-digest` 为额外约束，不能替代实算摘要）。
  - 同目录或 `--mod-dir` 下的 `goal-trace.json` 为必填且须至少包含 1 条 `in_scope != false` 的目标；`ux-review.json` 不仅要满足 `goals_missing == []` 且 `goals_checked` 非空，还必须让 `goals_checked` **覆盖 `goal-trace.json` 中全部 `in_scope` 目标的 `id`**，漏掉任一 `in_scope` 目标均判 FAIL（报 `目标未检查：<id>`）。
- `stage == "product"`：始终校验 `head_sha`（7–40 位十六进制）与 `round`（非空字符串）格式；未传 `--expect-sha` 且在 git 仓库内时**默认与当前 git `HEAD` 比对**，传入 `--expect-sha` / `--expect-round` 时强核与期望提交/轮次一致。
