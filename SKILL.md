---
name: factory
description: 通用软件工厂：定义业务、梳理业务、方案设计（可跳过），主幕僚带工人开发、验收、合并、发版。用户说“工厂模式”“开工厂”“用工厂推进”“定义业务”“梳理业务”“画业务图”“值不值得做”“方案设计”“验收一下”“审查一下”“看 PR”“给项目建验收 skill”或 /factory、$factory 时用。
---

# 工厂模式

> 0.12.0-beta.3 · 2026-12-18 · 通用方法，不含项目内容

**先让一件活可信，再让很多件活并行**：不靠作者自述，有人真用过、留证据。改错字、单行、20 分钟内完的活主会话自己做。`fac` 即 `scripts/fac`；`/factory` 先跑 `fac start`。

| 步骤 | 快捷命令 | 读 |
|---|---|---|
| 1 定义业务 | `/factory-define` | `references/plan/define.md` |
| 可选 必要性 | `/factory-worth` | `references/plan/worth.md` |
| 2 梳理业务 | `/factory-map` | `references/plan/map.md` |
| 3 方案设计 | `/factory-design` | `references/plan/design.md` |
| 4 开发 | `/factory` | 下面流程 |
| 每版发之前 | `/factory-trial` | `references/trial.md` |

前四行另读 `references/plan/rules.md`；Codex 用 `$factory` 加步骤名。每次先 `fac health` 处理“要处理”；只读当前那份，压缩后重读；有活、工人空着、不用拍板直接派。

按需读：references/start.md 开工 | references/feature.md 功能 | references/acceptance.md 验收 | references/review.md 审查 | references/bug-fix.md 修 bug | references/dispatch.md 派工 | references/integrate.md 合并 | references/release.md 发版 | references/overnight.md 通宵 | references/learn.md 教训 | references/issue.md 毛病。

## 一条线
目标 → ①清楚了吗 → 排版本 → 每版：定形状 → ②做法对吗 → 写 → 验收 → 合并 → 发版前体验 → 修 → ③拿得出手吗 → 发版。三道审见 `references/start.md`、`feature.md`、`release.md` 同名节。**排版本（可重入）**：对照 `.factory/goal.md`，**先跟老板对齐**（动方向/边界/监督/用户东西的问清原话，执行层面不问），再逐条定结论写理由；难回头过第二道审查；结论写“需求评审”表再动版本表、拆活，见 `references/replan.md`。

## 谁做什么
- **主幕僚**：定目标、写任务书、派工、核证据、合并、发版、复盘；不写产品代码、不跑全量测试；一个项目一个。
- **工人**：有第二家能用时作者和验收、审查换家；额度用完等不降级；只有一家用同家新会话验收标“同家验收”；数据、权限、钱、对外接口合并前要用户原话。
- **用户**：只定方向、边界、花钱、红线；执行上的事主幕僚定。提问不等于授权，点头后细节自己定，难回头先问；传话照抄原话，自己加的要求标明。

## 十条原则（拿不准读 `references/principles.md`）
1 先问该不该做；2 没验收不合；3 开工前写停止线；4 同处错两次换层；5 小而独立，主线常绿；6 让对的路最省力；7 没消息不等于在进展；8 答应过的就是关卡；9 哪里最慢补哪里；10 教训要升层。本 skill 只放通用方法；项目放 `.factory/`（`assets/templates/project-rules.md`），机器的放 `~/.config/factory/`。

## 命令
```
fac agents [use <工人…>]
fac issue <草稿> [--send]
fac health [--holds [分支]|--full|--json|--drop <活名> <工人>]  一屏状态；--holds 展开
fac hook stop|status|install  叫醒监听与 Stop 钩子
fac init | resources | cap
fac start [--json] [--小活] [--user <原话>]
fac wt <名字>
fac plan <活名> <引擎> <角色>
fac factory [local --ack <原话> | rm]
fac add <活名>
fac pump [分钟]
fac types
fac split
fac dispatch
fac board [--out 文件] [--serve [端口] [--key-file 文件]]
fac watch [没动静分钟] [最多分钟]
fac stage [skip <步骤> <理由>]
fac commands [--rm]
fac goal
fac repo
fac trial [版本]
fac ready <外人审活名> [--beta]
fac verifier <引擎>
fac receipt <作者工作树> <验收活名> | --user <原话>
fac hold <树或分支> <条件>|--release <条件>|--done <逐条>
fac ci <工作树>
fac check <命令…>
fac land <工作树> <标题> <正文文件>（--batch 攒批）
fac tidy [--yes]
fac weeds | sweep | swept
fac said | stats | gates | skills [天数]
fac update [stable|beta] [--drain]
fac selfcheck
```
任务书放 `_tmp/factory/<活名>/brief.md`，头部：角色、时限、类型；`fac add` 放队列（`fac run`/`fac accept` 也转，退 64）。场所自动选；`FAC_LOCAL_RUN=on` 仅本机、`FAC_HOST=名` 限定、`FAC_PLACE_DENY` 禁去。急修 `FAC_URGENT=理由`；验收闸不能绕，能绕的写理由记 `bypass.tsv`。`.factory/config` 键：`FAC_BASE`、`FAC_FORGE`、`FAC_CI_WORKFLOW`、`FAC_CHECK`、`FAC_MAX_REVIEWS`、`FAC_PUBLIC`、`FAC_SCOPE`、`FAC_SAMPLES`。
