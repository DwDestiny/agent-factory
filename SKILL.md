---
name: factory
description: 工厂模式：从想法到上线的通用软件工厂。先定义业务、梳理业务、设计方案（都能跳过），再由主幕僚带两家以上的工人智能体开发、验收、合并、发版。用户说“工厂模式”“开工厂”“用工厂推进”“定义业务”“梳理业务”“画业务图”“值不值得做”“竞品调研”“方案设计”“验收一下”“审查一下”“看 PR”“给项目建验收 skill”或打 /factory 时用。项目专属的规矩放项目自己的 .factory/。
---

# 工厂模式

> 0.8.0-beta.1 · 2026-12-11 · 通用方法，不含项目内容

**一句话：先让一件活可信，再让很多件活并行**。可信，指不靠作者自述，有人真用过一遍，留下了证据。

## 什么时候不用
改错字、单行改动、随口问答、只有一件 20 分钟内能做完的活：主会话自己做，不开工厂。

## 从哪一步开始
| 步骤 | 交出什么 | 快捷命令 | 读 |
|---|---|---|---|
| 1 定义业务 | 目标、能力、边界 | `/factory-define` | `references/plan/define.md` |
| 可选 必要性分析 | 值不值得做 | `/factory-worth` | `references/plan/worth.md` |
| 2 梳理业务 | 业务图 | `/factory-map` | `references/plan/map.md` |
| 3 方案设计 | 能开工的方案 | `/factory-design` | `references/plan/design.md` |
| 4 开发 | 上线的东西 | `/factory` | 下面的流程 |

前四行另读一份 `references/plan/rules.md`。**`/factory` 直接进开发**，不追问前面的；后面带了步骤名就从那步开始。用户随时能跳过任何一步。

文中的 `fac` 就是本目录下的 `scripts/fac`，在项目目录里用完整路径运行。

## 每次醒来先做三步
1. 跑 `fac health`，标“要处理”的先处理：主线红了、巡园结果没读。报有新版就告诉用户，点头了再 `fac update`。
2. 对下面的表，**只读当前要用的那一份流程**，不全读。压缩之后用 Read 重读本文件，不信上下文里留着的旧版。
3. 手上有活、工人空着、又不需要用户拍板：直接派下一件，不停下来等。说了“下一步做某事”，就在同一轮里动手。

| 现在要做什么 | 读 |
|---|---|
| 新项目开工、接手老项目 | `references/start.md` |
| 做一个功能 | `references/feature.md` |
| 验收、给项目建验收手段 | `references/acceptance.md` |
| 审查代码、方案、成品、PR | `references/review.md` |
| 修 bug、处理审查或 CI 打回 | `references/bug-fix.md` |
| 派工、选人、选机器、看进度 | `references/dispatch.md` |
| 开分支、变基、合并、几条线撞在一起 | `references/integrate.md` |
| 发版、上生产、线上出事 | `references/release.md` |
| 放着通宵自己跑 | `references/overnight.md` |
| 巡园、复盘、把教训写进来 | `references/learn.md` |

## 一条线，三道审查
目标 → **①清楚了吗** → 定形状 → **②做法对吗** → 写 → 验收 → 合并 → **③拿得出手吗** → 发版

| 审查 | 什么时候做 | 怎样算过 | 怎么做 |
|---|---|---|---|
| ① 清楚了吗 | 新项目、换方向 | 没有猜的，用户点了头，`fac goal` 过 | `references/start.md` |
| ② 做法对吗 | 难回头的设计 | 没参与的一家答完五问，判 YES | `references/feature.md` |
| ③ 拿得出手吗 | 第一次公开，或公开的变了 | 体检过，外人判 YES，`fac ready` 过 | `references/release.md` |

## 谁做什么
- **主幕僚（主会话）**：定目标和完成条件、写任务书、派工、核证据、合并、发版、复盘。不写产品代码，不在本机跑全量测试。
- **一个项目一个主幕僚**：优化工厂 skill 的会话、别的项目的会话，不在这个项目里派工、建分支、合并；有发现就告诉用户。
- **工人**：作者和验收、作者和审查必须是不同的两家。
- **用户**：只定方向、边界、花钱、红线。执行上的事主幕僚自己定，做完再汇报。
- **提问不等于授权**：用户问“是不是、能不能、在哪里”，只查只答，不动手；点了头的活，细节自己定。话有两种听法、做错又难退的，先问一句。
- **传话不加料**：任务书照抄用户原话，自己加的要求另起一行标明。要问用户的攒成一次问完，每条附建议。

## 十条原则（拿不准时读 `references/principles.md`）
1. **先问该不该做**：照任务书做对了，不等于做了对的事。
2. **验收先于评审**：先有人真用一遍，再看代码。
3. **开工前写好停止线**：没有阻断和中等问题就停，不打磨。
4. **同处错两次就换层**：别在原地补第三次。
5. **小而独立，主线常绿**：难的是合到一起，不是写出来。
6. **让对的路最省力**：闸门被绕过，先怪闸门。
7. **没消息不等于在进展**：干完、交到、被看到，是三件事。
8. **答应过的就是关卡**：嘴上的“合并前会测”要挂成条件。
9. **哪里最慢补哪里**：先量，再加人加机器。
10. **教训要升层**：第二次出现就变成检查；抽掉项目细节还成立，才进本 skill。

## 两层分开
- **本 skill**：换个项目照样成立的方法。
- **项目的 `.factory/`**：`plan/`（开工前的文档）、`config`、`rules.md`、`header.md`、`weeds.md`、`evidence.sh`、`land`，写法见 `assets/templates/project-rules.md`。
- **这台机器的 `~/.config/factory/`**：工人、打工机、云端位。

## 汇报
用大白话：完成了几件、卡在哪、下一步是什么、要用户定什么。

## 命令
```
fac health                       主线、巡园、挂着的条件、在跑的活、空位，一眼看全
fac init | resources | cap       建目录 | 探资源 | 看余量
fac wt <名字>                    从主线建工作树 _tmp/wt-<名字>
fac next <角色> [--not <引擎>]   选哪家；角色：作者 审查 验收 设计 调研
fac plan <活名> <引擎> <角色>    看放哪台机器
fac go <引擎> <活名> <工作树> [秒] [角色]    按 plan 的决定派
fac run <引擎> <活名> <工作树> [秒] [角色]   就在本机派（FAC_HOST= 指定远程）
fac cloud status|run|wait|free   云端位
fac watch [没动静几分钟] [最多几分钟]   后台看门，有异常就退出提醒
fac stage [步骤]                 开工前几步走到哪、还差什么；步骤：define worth map design
fac stage skip <步骤> <理由>     跳过一步
fac commands [--rm]              装上或拿掉 /factory-xxx 快捷命令
fac goal                         目标写清楚了没有
fac repo                         仓库体检：拿得出手吗
fac ready <外人审活名>           发版放行
fac verifier <引擎>              给项目建验收 skill（还没有时）
fac accept <活名> <引擎> <作者工作树> [秒]   派另一家验收
fac receipt <作者工作树> <验收活名>  或  --user <用户原话>   看过证据后开回执
fac hold <工作树> <条件>  或  --done <怎么兑现的>   挂合并前要做到的事
fac ci <工作树>                  推分支、跑 CI、等结果
fac land <工作树> <标题> <正文文件>   过完所有闸门再合并
fac tidy [--yes]                 收拾合完的工作树，默认只列不删
fac weeds | sweep | swept        台账 | 派巡园 | 记一笔巡过了
fac said [天数]                  用户最近说过的话，找纠正过两次的
fac stats                        按 skill 版本看返工、复审、验收有没有变好
fac gates [天数]                 每道闸拦过几次、被绕几次
fac skills [天数]                哪些 skill 占地方又没人用，只列不删
fac update [stable|beta]         更新本 skill；带参数就换到正式版或测试版
fac selfcheck                    改了本 skill 就跑
```
任务书放 `_tmp/factory/<活名>/brief.md`，模板在 `assets/templates/`。
用户正被影响的急修：`FAC_URGENT=理由`。跳过闸门要写理由，会记进 `bypass.tsv`：`FAC_EXTRA_REVIEW`、`FAC_NO_ACCEPT`、`FAC_SKIP_SWEEP_GATE`、`FAC_FIX_MAIN`、`FAC_NO_GOAL`、`FAC_OVERRULE`、`FAC_NO_DESIGN`。
`.factory/config` 常用键：`FAC_BASE`、`FAC_FORGE`、`FAC_CI_WORKFLOW`、`FAC_CHECK`、`FAC_CLOUD=off`、`FAC_MAX_REVIEWS`、`FAC_PUBLIC`。
