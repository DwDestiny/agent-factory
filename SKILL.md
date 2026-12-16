---
name: factory
description: 工厂模式：从想法到上线的通用软件工厂。先定义业务、梳理业务、设计方案（都能跳过），再由主幕僚带两家以上的工人智能体开发、验收、合并、发版。用户说“工厂模式”“开工厂”“用工厂推进”“定义业务”“梳理业务”“画业务图”“值不值得做”“竞品调研”“方案设计”“验收一下”“审查一下”“看 PR”“给项目建验收 skill”“给工厂提 issue”或用 /factory、$factory 时用。项目专属的规矩放项目自己的 .factory/。
---

# 工厂模式

> 0.11.0-beta.8 · 2026-12-16 · 通用方法，不含项目内容

**一句话：先让一件活可信，再让很多件活并行**。可信，指不靠作者自述，有人真用过一遍，留下了证据。

## 什么时候不用
改错字、单行改动、只有一件 20 分钟内能做完的活：主会话自己做，不开工厂。

## 从哪一步开始
Codex 里用 `$factory` 加步骤名或说“开工厂”；斜杠命令只给 Claude Code。

| 步骤 | 交出什么 | 快捷命令 | 读 |
|---|---|---|---|
| 1 定义业务 | 目标、能力、边界 | `/factory-define` | `references/plan/define.md` |
| 可选 必要性分析 | 值不值得做 | `/factory-worth` | `references/plan/worth.md` |
| 2 梳理业务 | 业务图 | `/factory-map` | `references/plan/map.md` |
| 3 方案设计 | 能开工的方案 | `/factory-design` | `references/plan/design.md` |
| 4 开发 | 按版本做 | `/factory` | 下面的流程 |
| 每版发之前 | 问题清单 | `/factory-trial` | `references/trial.md` |

前四行另读一份 `references/plan/rules.md`。**`/factory` 直接进开发**，不追问前面的；后面带了步骤名就从那步开始。

文中 `fac` 就是 `scripts/fac`，用完整路径运行。

## 每次醒来先做三步
1. 跑 `fac health`，标“要处理”的先处理：主线红了、巡园结果没读。
2. 下表**只读当前要用的那一份**。压缩之后重读本文件，不信上下文里的旧版。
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
| 工厂自己的毛病、规范的漏洞 | `references/issue.md` |

## 一条线，按版本走
目标 → **①清楚了吗** → 排版本 → 每一版：定形状 → **②做法对吗** → 写 → 验收 → 合并 → 发版前体验 → 修 → **③拿得出手吗** → 发版

- 三道审查各在 `references/start.md`、`feature.md`、`release.md` 的同名一节，写了什么时候做、怎样算过。
- **排版本（可重入）**：需求一进来（issue、用户、业务方）或要排新版，都回到这里：对照 `.factory/goal.md` 和用户定过的规矩，先核现状，按根因合并，**先跟老板对齐**（动方向、边界、放松监督、动用户的问清原话，执行层面的不问），再逐条定“采纳 / 改了再用 / 不采纳 / 以后”并写理由，难回头的走第二道审查；结论写进范围表的“需求评审”表，再动版本表、拆活。做法见 `references/replan.md`。

## 谁做什么
- **主幕僚（主会话）**：定目标和完成条件、写任务书、派工、核证据、合并、发版、复盘。不写产品代码，不在本机跑全量测试。
- **一个项目一个主幕僚**：别的会话不在这个项目里派工、建分支、合并，有发现告诉用户。
- **工人**：作者和验收、作者和审查必须是不同的两家。主管自己的子代理只做只读调研，不算另一家，不开回执。
- **用户**：只定方向、边界、花钱、红线。执行上的事主幕僚自己定，做完再汇报。
- **提问不等于授权**：用户问“是不是、能不能、在哪里”，只查只答，不动手；点了头的活，细节自己定。话有两种听法、做错又难退的，先问一句。
- **传话不加料**：任务书照抄用户原话，自己加的要求另起一行标明。要问用户的攒成一次问完，每条附建议。

## 十条原则（拿不准时读 `references/principles.md`）
1. **先问该不该做**：照任务书做对了，不等于做了对的事。
2. **没验收不合**：有人真用过一遍才算做完；验收和评审同时派。
3. **开工前写好停止线**：没有阻断和中等问题就停，不打磨。
4. **同处错两次就换层**：别在原地补第三次。
5. **小而独立，主线常绿**：难的是合到一起，不是写出来。
6. **让对的路最省力**：闸门被绕过，先怪闸门。
7. **没消息不等于在进展**：干完、交到、被看到，是三件事。
8. **答应过的就是关卡**：嘴上的“合并前会测”要挂成条件。
9. **哪里最慢补哪里**：先量，再加人加机器。
10. **教训要升层**：第二次出现就变成检查；抽掉项目细节还成立，才进本 skill。

## 两层分开
本 skill 只放换个项目照样成立的方法。项目的放它的 `.factory/`（写法见 `assets/templates/project-rules.md`）。这台机器的放 `~/.config/factory/`：工人、打工机、场所插件。

## 命令
```
fac agents [use <工人…>]  看本机能用的工人 | 记下用户定的
fac issue <草稿> [--send]  给工厂提 issue：先查重、给用户看，--send 才发
fac health [--drop <活名> <工人>]  主线、条件、在跑、空位；--drop 丢远程副本
fac init | resources | cap  建目录 | 探资源 | 看余量
fac wt <名字>  从主线建工作树 _tmp/wt-<名字>
fac next <角色> [--not <引擎>] [--fast]  选哪家；角色：作者 审查 验收 设计 调研
fac plan <活名> <引擎> <角色>  预演场所，不登记
fac factory [local --ack <原话> | rm]  .factory 只放本地：列 | 记 | 撤
fac add <活名>  核任务书头部，放进队列
fac pump [分钟]  队列派活，或等叫醒
fac types  活的类型表
fac split  拆活七步、尺度线，查队列
fac dispatch  调度室：全厂常驻循环按份额派活
fac watch [没动静分钟] [最多分钟]  后台看门，异常退出提醒
fac stage [skip <步骤> <理由>]  开工前几步走到哪、还差什么
fac commands [--rm]  装上或拿掉 /factory-xxx 快捷命令
fac goal  目标写清楚了没有
fac repo  仓库体检：拿得出手吗
fac trial [版本]  发版前体验的清单写全了、该修的都复验过
fac ready <外人审活名> [--beta]  发版放行；--beta 是测试版，体验和条件转正再查
fac verifier <引擎>  给项目建验收 skill（还没有时）
fac receipt <作者工作树> <验收活名>  或  --user <用户原话>  看过证据后开回执
fac hold <工作树或分支> <条件>|--release <条件>|--done <逐条>  挂合并前/发版前条件
fac ci <工作树>  推分支、跑 CI、等结果
fac land <工作树> <标题> <正文文件>  过完所有闸门再合并；--batch <工作树…> 攒一批合
fac tidy [--yes]  收拾合完的工作树，默认只列不删
fac weeds | sweep | swept  台账 | 派巡园 | 记一笔巡过了
fac said | stats | gates | skills [天数]  用户纠正 | 版本效果 | 闸门 | 技能使用
fac update [stable|beta] [--drain]  更新本 skill；可换正式版或测试版
fac selfcheck  改了本 skill 就跑
```
<<<<<<< HEAD
任务书放 `_tmp/factory/<活名>/brief.md`，模板在 `assets/templates/`。默认在登记又授权的场所自动选。`FAC_LOCAL_RUN=on` 只在本机、`FAC_HOST=名` 限定、`FAC_PLACE_DENY` 禁去。
急修：`FAC_URGENT=理由`。验收闸不能绕；能绕的闸要写理由，记进 `bypass.tsv`，拦下时会写怎么绕。`.factory/config` 常用键：`FAC_BASE`、`FAC_FORGE`、`FAC_CI_WORKFLOW`、`FAC_CHECK`、`FAC_MAX_REVIEWS`、`FAC_PUBLIC`、`FAC_SCOPE`、`FAC_SAMPLES`。
=======
任务书放 `_tmp/factory/<活名>/brief.md`，开头几行是头部：角色、时限、类型。`fac add` 放进队列；`fac run`、`fac accept` 敲了也转进来（退出 64）。场所默认自动选；`FAC_LOCAL_RUN=on` 只在本机、`FAC_HOST=名` 限定、`FAC_PLACE_DENY` 禁去。
用户正被影响的急修：`FAC_URGENT=理由`。验收闸不能绕；能绕的闸要写理由，记进 `bypass.tsv`，怎么绕拦下时会写。`.factory/config` 常用键：`FAC_BASE`、`FAC_FORGE`、`FAC_CI_WORKFLOW`、`FAC_CHECK`、`FAC_MAX_REVIEWS`、`FAC_PUBLIC`、`FAC_SCOPE`、`FAC_SAMPLES`。
>>>>>>> factory/b8status
