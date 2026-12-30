---
name: factory
description: 工厂：定义业务、梳理业务、方案设计（可跳过），主幕僚带工人开发、验收、合并、发版。用户说“工厂模式”“开工厂”“用工厂推进”“定义业务”“梳理业务”“画业务图”“值不值得做”“方案设计”“验收一下”“审查一下”“看 PR”“给项目建验收 skill”“完整测试”或 /factory、$factory 时用。
---

# 工厂模式

> 0.16.0-beta.1 · 2026-12-29 · 通用方法，不含项目

**先让一件可信，再让多件并行**：真用过留证据。`fac` 即 `scripts/fac`，`/factory` 先跑 `fac start`。

| 步骤 | 快捷命令 | 读 |
|---|---|---|
| 1 定义业务 | `/factory-define` | `references/plan/define.md` |
| 可选 必要性 | `/factory-worth` | `references/plan/worth.md` |
| 2 梳理业务 | `/factory-map` | `references/plan/map.md` |
| 3 方案设计 | `/factory-design` | `references/plan/design.md` |
| 4 开发 | `/factory` | 下面流程 |
| 每版发前 | `/factory-trial` | `references/trial.md` |

前四行读 `references/plan/rules.md`；Codex 用 `$factory` 加步骤。先 `fac health`；有活有空免拍板就派。

读：references/start.md|references/feature.md|references/acceptance.md|references/review.md|references/bug-fix.md|references/dispatch.md|references/integrate.md|references/release.md|references/overnight.md|references/learn.md|references/issue.md。

## 一条线
目标→①清楚了吗→排版本→定形状→②做法对吗→写→验收→合并→发版前体验→修→③拿得出手吗→发版。三道审见 `references/start.md`、`feature.md`、`release.md`。**排版本**：照 `.factory/goal.md`，**先跟老板对齐**再定结论/版本表/拆活（`references/replan.md`）。**完整测试**：`fac fulltest` 见 `references/acceptance.md`。

## 谁做什么（三层决策边界）
- **工厂服务/脚本**：确定性的事自己做完——调度单拍多发、五道护栏内的局部返工（`FAC_AUTO_REWORK` 默认 2 轮，设 0 关）、交卷后照跑全套跨家审查+验收+CI；越界/连错/非明确 FAIL 立刻停下记审计并升级叫醒主控 AI。
- **主幕僚（主控 AI）**：定目标/方案/拆分/任务书、派工、核证据、合并、发版、复盘；接管脚本升级来的技术难题，不写代码不跑全量；一个项目一个主控会话持续迭代。工人：第二家作者审验换家；额度用完等不降级；只一家同家新会话验收标“同家验收”；数据/权限/钱/对外接口合并前要用户原话。
- **用户本人**：只管产品表现/质量/方向/钱/数据权限对外红线；技术报错、返工单、护栏升级由主控 AI 消化，不甩给用户；提问≠授权，传话照抄原话。
完整权责矩阵、自动返工五道护栏与汇报红线见 `assets/examples/decision-boundaries.md`。

## 十条原则（`references/principles.md`）
1先问该不该做；2没验收不合；3开工前写停止线；4同处错两次换层；5小而独立，主线常绿；6让对的路最省力；7没消息不等于进展；8答应过的就是关卡；9哪里最慢补哪里；10教训要升层。项目 `.factory/`、机器 `~/.config/factory/`。

## 命令
```
fac agents [use <工人…>]
fac demo [--fast|--no-open|--out|--json]
fac proto
fac issue <草稿> [--send]
fac health [--holds|--full|--json|--drop]
fac hook stop|status|install|heartbeat|watchdog|claim|unclaim
fac init | resources | places | cap
fac start [--json] [--小活] [--status] [--user <原话>]
fac wt <名字>
fac plan <活名> <引擎> <角色>
fac factory [local --ack <原话> | rm]
fac add <活名>
fac pump [分钟]
fac types
fac split [--graph|--check-batch]
fac report [--all|--days N|--json|--period|--ver|--compare|--md]
fac ui <子命令>…  双轨见 assets/design-team/dual-track.md
fac dispatch
fac patrol [--once|--fix|--json]
fac adopt [--patch [--dry-run]|--done [--force --reason <理由>]|--summary-all|--json]
fac issue-report [list|show|send|dismiss|mode]
fac board [--out|--serve]
fac watch [静|总分]
fac stop <活名> [--drop]
fac stage [skip <步骤> <理由>]
fac commands [--rm]
fac goal
fac repo
fac trial [版本]
fac fulltest [--ver|--account|--engine|--dry-run]|check|status
fac ready <外人审活名> [--beta]
fac verifier <引擎>
fac receipt <作者工作树> <验收活名> | --user <原话>
fac hold <树或分支> <条件>|--release <条件>|--done <逐条>
fac ci <工作树>
fac ci audit|init|precheck|check
fac check <命令…>
fac land <工作树> <标题> <正文文件>（--batch 攒批）
fac tidy [--yes]
fac weeds | sweep | swept
fac said | stats | gates | skills [天数]
fac update [stable|beta] [--drain]
fac selfcheck
```
任务书放 `_tmp/factory/<活名>/brief.md`（头：角色/时限），`fac add` 入队。`FAC_LOCAL_RUN=on`/`FAC_HOST`/`FAC_PLACE_DENY` 控场所，急修 `FAC_URGENT`，绕闸记 `bypass.tsv`，见 `scripts/places/README.md`。
CI：`fac ci init` 建 CI Skill/预算；推前/改工作流 `fac ci precheck && fac ci check`(`assets/commands/factory-ci.md`)。