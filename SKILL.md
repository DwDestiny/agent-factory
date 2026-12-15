---
name: factory
description: 工厂模式：从想法到上线的通用软件工厂。先定义业务、梳理业务、设计方案（都能跳过），再由主幕僚带两家以上的工人智能体开发、验收、合并、发版。用户说“工厂模式”“开工厂”“用工厂推进”“定义业务”“梳理业务”“画业务图”“值不值得做”“竞品调研”“方案设计”“验收一下”“审查一下”“看 PR”“给项目建验收 skill”“给工厂提 issue”或用 /factory、$factory 时用。---

# 工厂模式

> 0.11.0-beta.1 · 2026-12-15 · 通用方法，不含项目内容

**一句话：先让一件活可信，再让很多件活并行**。可信指有人真用过一遍、留下证据。

## 什么时候不用
改错字、单行、只有一件 20 分钟内能做完的活：主会话自己做，不开工厂。

## 从哪一步开始
Codex 用 `$factory` 加步骤名或说“开工厂”；斜杠命令只给 Claude Code。

| 步骤 | 交出什么 | 快捷命令 | 读 |
|---|---|---|---|
| 1 定义业务 | 目标、能力、边界 | `/factory-define` | `references/plan/define.md` |
| 可选 必要性分析 | 值不值得做 | `/factory-worth` | `references/plan/worth.md` |
| 2 梳理业务 | 业务图 | `/factory-map` | `references/plan/map.md` |
| 3 方案设计 | 能开工的方案 | `/factory-design` | `references/plan/design.md` |
| 4 开发 | 按版本做 | `/factory` | 下面的流程 |
| 每版发之前 | 问题清单 | `/factory-trial` | `references/trial.md` |

前四行另读 `references/plan/rules.md`。**`/factory` 直接进开发**，不追问前面的；带步骤名从那步开始。

文中 `fac` 就是 `scripts/fac`，在项目目录里用完整路径运行。

## 每次醒来先做三步
1. 跑 `fac health`，标“要处理”的先处理：主线红、巡园没读。
2. 下表**只读当前要用的那一份**；压缩后重读本文件，不信旧上下文。
3. 有活、工人空着、又不用用户拍板：直接派下一件，不停等；说了“下一步做某事”，同轮动手。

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

- 三道审查各在 `references/start.md`、`feature.md`、`release.md` 的同名一节。
- 有“新做”的页见界面：`references/plan/design.md` 第 5 步、`assets/ui/polish.md`。
- **排版本（可重入）**：需求进或排新版回到这里：对照 `.factory/goal.md` 和用户定过的规矩，先核现状、按根因合并，**先跟老板对齐**（动方向、边界、放松监督、动用户问原话，执行不问），再定“采纳/改了再用/不采纳/以后”写理由，难回头走第二道审查；结论写进范围表“需求评审”，再动版本表、拆活。见 `references/replan.md`。

## 谁做什么
- **主幕僚（主会话）**：定目标、完成条件、任务书、派工、核证据、合并、发版、复盘；不写产品代码，不在本机跑全量测试。
- **一个项目一个主幕僚**：别的会话不在项目里派工、建分支、合并。
- **工人**：作者和验收、作者和审查必须是不同两家。主管的子代理只做只读调研，不算另一家，不开回执。
- **用户**：只定方向、边界、花钱、红线；执行上的事主幕僚定，做完说。
- **提问不等于授权**：用户问“是不是、能不能、在哪里”，只查只答不动手；点了头的活细节自己定。话有两种听法、做错难退的，先问一句。
- **传话不加料**：任务书照抄原话，自己加的要求另起一行。要问用户的攒一次问完，每条附建议。

## 十条原则（拿不准时读 `references/principles.md`）
1. **先问该不该做**：照任务书做对了，不等于做了对的事。
2. **没验收不合**：有人真用过一遍才算完；验收和评审同时派。
3. **开工前写好停止线**：没有阻断和中就停，不打磨。
4. **同处错两次就换层**：别原地补第三次。
5. **小而独立，主线常绿**：难的是合到一起，不是写出来。
6. **让对的路最省力**：闸门被绕过，先怪闸门。
7. **没消息不等于进展**：干完、交到、被看到是三件事。
8. **答应过的就是关卡**：嘴上的“合并前会测”要挂成条件。
9. **哪里最慢补哪里**：先量，再加人加机。
10. **教训要升层**：第二次出现就变成检查；抽掉项目细节还成立，才进本 skill。

## 两层分开
本 skill 只放通用方法；项目的放 `.factory/`（见 `assets/templates/project-rules.md`），机器的放 `~/.config/factory/`：工人、机器、插件。

## 命令
```
fac agents [use <工人…>]  看本机能用的工人 | 记下用户定的
fac issue <草稿> [--send]  给工厂提 issue：先查重、给用户看，--send 才发
fac health [--drop <活名> <工人>]  主线、巡园、合并前/发版前条件、在跑的活、空位，看全；--drop 丢掉远程没拉回的那份
fac init | resources | cap  建目录 | 探资源 | 看余量
fac wt <名字>  从主线建工作树 _tmp/wt-<名字>
fac next <角色> [--not <引擎>] [--fast]  选哪家；角色：作者 审查 验收 设计 调研
fac plan <活名> <引擎> <角色>  预演场所，不登记
fac go  run 别名（参数同 run）
fac run <引擎> <活名> <工作树> [秒] [角色]  选场所并等结果，打印放哪、为什么
fac pump [分钟]  队列派活，或等叫醒
fac dispatch  调度室：全厂常驻循环按份额派活
fac watch [没动静分钟] [最多分钟]  后台看门，异常退出提醒
fac stage [skip <步骤> <理由>]  开工前几步走到哪、还差什么；skip 跳过一步
fac commands [--rm]  装上或拿掉 /factory-xxx 快捷命令
fac goal  目标写清楚了没有
fac repo  仓库体检：拿得出手吗
fac trial [版本]  发版前体验的清单写全了、该修的都复验过
fac ready <外人审活名> [--beta]  发版放行；--beta 是测试版，体验和条件转正再查
fac verifier <引擎>  给项目建验收 skill（还没有时）
fac accept <活名> <引擎> <作者工作树> [秒]  派另一家验收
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
任务书放 `_tmp/factory/<活名>/brief.md`，模板在 `assets/templates/`。默认选登记又授权的场所。`FAC_LOCAL_RUN=on` 只在本机、`FAC_HOST=名` 限定、`FAC_PLACE_DENY` 禁去。
正被影响的急修：`FAC_URGENT=理由`。绕闸要写理由，记进 `bypass.tsv`；绕法拦下时会写。`.factory/config` 常用键：`FAC_BASE`、`FAC_FORGE`、`FAC_CI_WORKFLOW`、`FAC_CHECK`、`FAC_MAX_REVIEWS`、`FAC_PUBLIC`、`FAC_SCOPE`、`FAC_SAMPLES`。
