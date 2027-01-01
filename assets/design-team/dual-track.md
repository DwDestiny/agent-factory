# 双轨协同与做题总流程（Dual Track）

> 宿主无关协作卡：任何主幕僚宿主（Claude Code / Antigravity / Codex 等）都照这份派专业设计子代理与工厂工人。入口：方案设计第 5～6 步 `references/plan/design.md`；打磨与定稿 `assets/ui/polish.md`。

## 两种模式：`greenfield` 与 `host-extend`
| 模式 | 适用 | 必须做 | 硬禁 |
|---|---|---|---|
| `greenfield` | 绿地新产品，没有既有宿主设计系统 | 按下方双轨从 0 冻结自己的 `tokens.json`/`tokens.css` 与关键页样板 | — |
| `host-extend` | 在已有成熟设计系统的宿主产品里新增模块/页面 | 先登记宿主基线令牌与官方品牌组件：`.factory/ui-host.json` 或 `.factory/design/<模块>/host.json`（`{"mode":"host-extend","host_tokens":["宿主/tokens.css"],"brand_allow":["宿主/BrandLockup.tsx"]}`），再继承宿主壳层与设计系统 | 严禁重定义宿主 `:root` 令牌、手画山寨品牌 SVG、绕开宿主 `PageHeader`/内容列/基础控件自造副本 |

`host-extend` 的硬拦截由 `fac ui gate tokens` 执行：重定义宿主既有 `--*` 变量报 `host-token-override`；`hand-drawn-brand` 检测 `<svg>` 起始标签属性（含 JSX `{...}` 表达式里的 `=>`/比较符不截断）、`<title>` 品牌词（`brand|logo|lockup|wordmark|brandmark`），以及文件名/组件名命中品牌线索（如 `Logo.tsx`、`BrandMark.vue`、`*logo*.jsx`）的内联 `<svg>`；`brand_allow` 白名单文件放行。纯增量业务语义变量（如 `--mod-card-gap`）与 `var(--宿主令牌)` 引用放行。配置 `mode` 只允许 `greenfield`/`host-extend`：省略 `mode` 才默认 `greenfield`，显式写 `""`、`null`、非字符串或非法枚举值均退 2 并列出合法值；顶层键只允许 `mode`/`host_tokens`/`brand_allow`/`module_dirs`（`hostTokens` 拼错即退 2）。生效模式为 `host-extend`（来自 `.factory/ui-host.json`、`.factory/design/<模块>/host.json`、`.factory/ui.tsv` 的 `mode=host-extend` 或命令行 `--mode host-extend`）时，必须提供有效 `host_tokens`：未写、空串 `""`、空列表 `[]` 或未传 `--host-tokens` 都报错并点名缺 `host_tokens` 与配置来源退 2；`host_tokens` 路径缺失、目录、读不了、空/无 `--*` 定义或字段类型错同样 fail-closed 退 2；`.factory/ui-host.json` 或 `host.json` 是断链/悬空软链接也报错点名路径退 2。`module_dirs` 非空时，`host-token-override` 与 `hand-drawn-brand` 只扫描列出的业务模块目录（路径相对项目根，必须存在、是目录且不越出项目根，否则退 2）；省略或空则扫描全项目并排除宿主令牌文件自身。

## 两条轨道怎么分
| 轨道 | 谁来做 | 负责 | 禁止 |
|---|---|---|---|
| 设计轨 | 主幕僚（最强模型）带专业设计子代理团队 | 信息架构、交互流转、视觉与设计系统、可机检令牌、6 态矩阵、关键页高保真样板、Mock 契约、按需视觉盲比与终审放行 | 不写后端业务逻辑与基础设施代码 |
| 工程轨 | 工厂工人团队（大规模并行） | 后端 API、数据库、鉴权、性能、单测、集成测试；严格照冻结令牌与高保真样板接业务数据与前端接线；只采证（`fac ui shots` + 截图/manifest/measure），严禁自评 `VERIFIED` 或自判优雅 | 严禁私造野色值/野字体、严禁擅改冻结布局与交互层级、严禁自判优雅或自行盖章放行 |

**非阻塞委派**：主幕僚定好核心基调、表达方式与跨屏全局规格后，将具体页面制作、动效、双语看板与视觉自测拆给地盘零重叠的并行设计/制作子代理在后台推进；主控不等待，继续推进其他核心研发链路。

专业设计子代理团队 4 张卡（派子代理时把对应卡内容交给它）：
- 信息架构与交互设计师：`assets/design-team/ia-interaction.md`
- 视觉与设计系统专家：`assets/design-team/visual-system.md`
- 极端用户与视觉挑刺师：`assets/design-team/ui-critic.md`
- 本协作卡（双轨总流程）：`assets/design-team/dual-track.md`

## 前置输入（Step 0：三段式前置门禁）
- **0A 定核心与基调**：按 `assets/ui/direction.md` 先写清本页 3 秒价值主张、情绪基调与克制边界；基调未定不许画版面。
- **0B 定表达方式与跨屏衔接机制（不限于类比，可选影像/视频/艺术风格/装置等）**：从五大表达载体（物理/机械类比、摄影/AI 生图、短片/交互动态影像、艺术与平面流派、数据雕塑/可操作沙箱）中选主副手段；Page（对外展示页）按需选用跨屏/跨板块的传送带、机械臂接力、一镜到底或共享元素等连续交互链路，App Screen（工作台/后台/工具屏）写清任务流与跨页跳转接缝、允许静态分割线，不要求连续镜头。
- **0C 获确认后再展开逐屏详设与冻结包**：核心与表达方式经确认后，才逐屏写焦点、数据对应、跨屏交接点、招牌互动与概念图（每页两三个拉得开的方向），再冻结令牌、高保真样板与 Mock 契约。
- 新做页面走 0A→0B→0C；改版页面复用既有方向（已有定稿页/组件库/冻结令牌），换风格或换布局才重走前置门禁。
- `host-extend`（在已有成熟产品壳里加新功能）：先登记宿主基线令牌与官方品牌组件，先继承宿主壳层与设计系统，再确定模块内表达；不另造第二套样式体系。
- 固定输入：业务图 `map.md`、页面清单与页卡 `assets/ui/page-card.md`、产品定位与人群。

## 五步做题总流程
### Step 1 并发出初稿
- 主幕僚（最强模型）在 Wave-0 并发派 `ia-interaction` + `visual-system`，互不等待，输入已定核心基调、表达方式与跨屏规格（导演稿与概念图）、业务图 `map.md`、页面清单、产品定位与人群；具体页面制作、动效、双语看板与视觉自测拆给地盘零重叠的并行设计/制作子代理在后台推进，不阻塞主控主链路。
- `ia-interaction` 交页面信息层级、操作反馈链、6 态完整矩阵（正常/空/加载/出错/极长文本或超大数据/移动端窄屏）、Mock 接口字段清单。
- `visual-system` 交 `tokens.json`/`tokens.css` 初稿与关键页可运行高保真样板（脱敏样例数据、`fac ui shots` 可跑并产 `manifest.json`/`measure.json`）。

### Step 2 独立挑刺与量数
- 派 `ui-critic` 在独立上下文中按 7 类极端用户 + 反“AI 塑料感”清单逐屏挑刺（不看设计师辩护）。
- 机器量数：`fac ui shots` 同时产 `manifest.json` 与 `measure.json`（核对意见用 `fac ui check`），核对重叠、截断、对比度、没对齐、横向溢出、控制台报错、点击区域、破图、占位残渣；桌面 ≥1280px、移动 ≤430px 双宽。
- 第 8 项 Host Parity（`host-extend`）：宿主现有核心页与新模块页同宽并排，核对 Logo 几何、页头高度与左边线、正文水平边距、主/次按钮高度与圆角、容器边框与信息密度（细则见 `assets/design-team/ui-critic.md`）；任一项脱档定为阻断。
- 设计师按修改单与量数改到零卡点；0 条缺陷不等于交白卷——对抗审查必须完成全部 6 维实证打分、`Q1–Q10` 逐题作答、所有 `in_scope` 目标覆盖，由 `scripts/ui/ux.py` 机算通过（总分 ≥ 85、单维 ≥ 75%、0 票否决、0 阻断/中 finding、新鲜 `target_digest`）。没进步时回主幕僚裁，不空转。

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
├── host.json        # 仅 host-extend：{"mode":"host-extend","host_tokens":[...],"brand_allow":[...],"module_dirs":[...]}；也可放 .factory/ui-host.json，非法 mode/键/路径或断链软链接退 2
├── goal-trace.json  # 体验标准 goal-trace：对齐业务泳道目标与术语表（assets/ux-standard/goal-trace.md），`fac ui gate freeze` 强核验
├── ux-review.json   # 设计期对抗审查报告：6 维评分、V1–V10 否决、Q1–Q10、目标覆盖与 target_digest（assets/ux-standard/review-schema.md、adversarial.md），`fac ui gate freeze` 强核验
└── golden/          # 关键页可运行高保真样板（Golden Reference）：主场景首页 + ≥1 二级页/详情或弹窗 + ≤430px 窄屏边界，可打开实现 + 脱敏样例数据 + 状态开关 + 双宽截图与量数证据
```
体验标准单一真源：`assets/ux-standard/README.md`；设计轨必交 `goal-trace.json` 与 `ux-review.json`，详见 `assets/ux-standard/{goal-trace,adversarial,review-schema}.md`。
缺任一件不得进入工程轨；样板与 `tokens.json`/`tokens.css` 是定稿基准；`host-extend` 的 `host.json` 须登记宿主令牌与官方品牌白名单（`host_tokens`/`brand_allow`/`module_dirs` 值为字符串或列表；`host_tokens` 必须非空有效，`module_dirs` 非空时只扫这些相对项目根且不越出项目根的已存在目录）。

### Step 4 工程轨 100% 并行开发
- 后端工人按冻结的 Mock 接口契约写 API、数据库、鉴权、性能与测试。
- 前端工人按冻结的 `tokens.json`/`tokens.css`、`states.md`、`golden/` 样板接真实数据与页面接线。
- 工人只采证：改完跑 `fac ui shots` 交截图、`manifest.json` 与 `measure.json`，按修改单改；严禁自评 `VERIFIED` 或自判优雅，放行等强审美模型终审。
- 两条线按契约同时开工，互不等待；前端不得私改冻结布局/交互层级或引入野色值；后端发现 Mock 做不到，交改动申请给主幕僚裁，不自行改契约。

### Step 5 机器量数 + 强审美模型终审放行（盲比按需）
- 本仓当前直接可用：`fac ui shots`（产 `manifest.json` / `measure.json`）、`fac ui check`（核对意见）、`fac ui pair`（盲比）。
- 机器量数：`fac ui shots`（`manifest.json` 与 `measure.json`；核对意见用 `fac ui check`），桌面与移动双宽；硬护栏只拦 100% 客观故障（整页横向溢出、无省略号截断、大块重叠、对比度 `<2:1`、窄屏点击区 `<16px`、破图、`lorem ipsum`/`[object Object]` 客观占位漏出、控制台/页面报错），`TODO:`/`FIXME:` 与独立渲染值 `undefined`/`NaN` 等量数 `level:"改善"` 只提醒交终审。强审美模型按 `assets/design-team/ui-critic.md` 6 条标准独立上下文一次终审。
- 视觉盲比（按需触发）：仅方向二选一、大改版或结论有争议时，设计子代理（独立上下文）用 `fac ui pair` 对照冻结样板，新旧同屏同状态、左右随机、正反各判一次，一致才算赢；赢的屏多于输的才留，否则退回上一版。
- 机器量数零卡点、强审美模型终审通过（盲比启用时亦通过）、冻结包与验收证据齐备后放行；自动化冻结/令牌/证据硬门禁已由 `scripts/ui/gate.py` 生效（`FAC_UI_DESIGN=off` 可关），纯后端/CLI 项目 `FAC_UI=no` 放行。
