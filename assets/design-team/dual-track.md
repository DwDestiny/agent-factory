# 双轨协同与做题总流程（Dual Track）

> 宿主无关协作卡：任何主幕僚宿主（Claude Code / Antigravity / Codex 等）都照这份派专业设计子代理与工厂工人。入口：方案设计第 5～6 步 `references/plan/design.md`；打磨与定稿 `assets/ui/polish.md`。

## 两条轨道怎么分
| 轨道 | 谁来做 | 负责 | 禁止 |
|---|---|---|---|
| 设计轨 | 主幕僚（最强模型）带专业设计子代理团队 | 信息架构、交互流转、视觉与设计系统、可机检令牌、6 态矩阵、关键页高保真样板、Mock 契约、视觉盲比与终审放行 | 不写后端业务逻辑与基础设施代码 |
| 工程轨 | 工厂工人团队（大规模并行） | 后端 API、数据库、鉴权、性能、单测、集成测试；严格照冻结令牌与高保真样板接业务数据与前端接线 | 严禁私造野色值/野字体、严禁擅改冻结布局与交互层级 |

专业设计子代理团队 4 张卡（派子代理时把对应卡内容交给它）：
- 信息架构与交互设计师：`assets/design-team/ia-interaction.md`
- 视觉与设计系统专家：`assets/design-team/visual-system.md`
- 极端用户与视觉挑刺师：`assets/design-team/ui-critic.md`
- 本协作卡（双轨总流程）：`assets/design-team/dual-track.md`

## 前置输入（Step 0：先定方向）
- 先定视觉方向：导演稿与概念图 `assets/ui/direction.md`（每页两三个拉得开的方向），用户或盲比选定后才进下面五步。
- 新做页面先选方向；改版页面复用既有方向（已有定稿页/组件库/冻结令牌），换风格或换布局才重选。
- 固定输入：业务图 `map.md`、页面清单与页卡 `assets/ui/page-card.md`、产品定位与人群。

## 五步做题总流程
### Step 1 并发出初稿
- 主幕僚（最强模型）在 Wave-0 并发派 `ia-interaction` + `visual-system`，互不等待，输入已定方向（导演稿与概念图）、业务图 `map.md`、页面清单、产品定位与人群。
- `ia-interaction` 交页面信息层级、操作反馈链、6 态完整矩阵（正常/空/加载/出错/极长文本或超大数据/移动端窄屏）、Mock 接口字段清单。
- `visual-system` 交 `tokens.json`/`tokens.css` 初稿与关键页可运行高保真样板（脱敏样例数据、`fac ui shots` 可跑并产 `manifest.json`/`measure.json`）。

### Step 2 独立挑刺与量数
- 派 `ui-critic` 在独立上下文中按 7 类极端用户 + 反“AI 塑料感”清单逐屏挑刺（不看设计师辩护）。
- 机器量数：`fac ui shots` 同时产 `manifest.json` 与 `measure.json`（核对意见用 `fac ui check`），核对重叠、截断、对比度、没对齐、横向溢出、控制台报错、点击区域；桌面 ≥1280px、移动 ≤430px 双宽。
- 设计师按修改单与量数改到零卡点；评的人交空单也算过。没进步时回主幕僚裁，不空转。

### Step 3 冻结
主幕僚把定稿落盘，并写下冻结记录与 Mock 契约：
- 写 `.factory/design/<模块>/`（目录结构契约见下）。
- 写 `.factory/ui.tsv`：模块/页面、状态、定稿人、日期、令牌与样板路径、量数与挑刺证据、定稿标记。
- 冻结 Mock 接口契约：每个接口字段、类型、必有与否、可空、脱敏样例；附正常、空、出错、慢、没权限五种样例与状态开关；冻结后就是接口契约。
- 冻结后变更（改名/拆并字段/换类型/改布局或令牌）必须回主幕僚评审：小的改 Mock 并在接缝转换、更新冻结包后重截；大的回方案改页并重走相关走查人。

### `.factory/design/<模块>/` 目录结构契约
```
.factory/design/<模块>/
├── tokens.json      # 可机检设计令牌：中性色阶、语义色、字体栈与 tabular-nums、字阶、间距、圆角、边框、阴影、浅/深双主题变量、断点
├── tokens.css       # 与 tokens.json 同名的 CSS 变量（浅/深主题 + 断点），页面只引用这些变量
├── states.md        # 页面信息层级、操作反馈链、6 态完整矩阵、Mock 接口字段契约与五种样例
└── golden/          # 关键页可运行高保真样板（Golden Reference）：可打开实现 + 脱敏样例数据 + 状态开关 + 双宽截图与量数证据
```
缺任一件不得进入工程轨；样板与 `tokens.json`/`tokens.css` 是定稿基准。

### Step 4 工程轨 100% 并行开发
- 后端工人按冻结的 Mock 接口契约写 API、数据库、鉴权、性能与测试。
- 前端工人按冻结的 `tokens.json`/`tokens.css`、`states.md`、`golden/` 样板接真实数据与页面接线。
- 两条线按契约同时开工，互不等待；前端不得私改冻结布局/交互层级或引入野色值；后端发现 Mock 做不到，交改动申请给主幕僚裁，不自行改契约。

### Step 5 机器量数 + 视觉盲比终审放行
- 本仓当前直接可用：`fac ui shots`（产 `manifest.json` / `measure.json`）、`fac ui check`（核对意见）、`fac ui pair`（盲比）。
- 机器量数：`fac ui shots`（`manifest.json` 与 `measure.json`；核对意见用 `fac ui check`），桌面与移动双宽，0 重叠、0 横向溢出、0 控制台报错、对比度与点击区域合规。
- 设计子代理（独立上下文）对照冻结样板做视觉盲比：`fac ui pair`，新旧同屏同状态、左右随机、正反各判一次，一致才算赢；赢的屏多于输的才留，否则退回上一版。
- 机器量数与盲比通过、冻结包与验收证据齐备后放行（自动化冻结/令牌/证据硬门禁与 `FAC_UI_DESIGN=off` 随同版 `DU2`（`scripts/ui/gate.py`）合入后生效；未合入前由主幕僚按上述清单人工核对；纯后端/CLI 项目 `FAC_UI=no` 放行）。
