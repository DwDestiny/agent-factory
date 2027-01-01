# 方案设计

要答的：做哪几个系统、长什么样、怎么搭。没业务图先问角色和主流程，写进“先这么假设”。

## 怎么做
1. **推功能**：重走场景，逐问“靠什么办成”，填角色功能表。指不回场景的删；没功能接住写“人工办”。第一版只放少了它主场景走不通的。
2. **划系统**：谁管数据、谁在用、会不会一起改，三样一致的功能归一堆。**默认只做一个系统**，要拆说理由；每堆先看现成：现有/买或开源/自己写。
   **全用现成的就够了**：第 5 步写“怎么设置、谁怎么用”，第 7 步跳过，施工单写买、配、试、推开，做完即止。
3. **写 `.factory/goal.md` 初稿**：“给谁用、现在怎么办、怎么算成、不做什么”抄前面，“走一遍”抄主场景，“走歪了”抄出错场景，其余第 8 步补。
4. **列依赖**：域名、服务、账号、审批，谁办、几天、多少钱。**办得慢的现在申请**，花钱先问。
5. **前端和交互方案**：有界面先定方向：每页一卡（`assets/ui/page-card.md`）配导演稿与概念图（`assets/ui/direction.md`），新做先选、改版复用；成熟壳加新功能走 `host-extend`，复用宿主设计系统与组件库、不另造第二套样式；主幕僚带 `assets/design-team/` 子代理照 `assets/design-team/dual-track.md` 出 `.factory/design/` 冻结包与 Mock 契约，审美不交给纯代码工人；新做页照 `assets/ui/polish.md` 做真页面加 Mock 定稿，再拆后端。
6. **挑刺**：换一家（有界面用 `assets/design-team/ui-critic.md`）扮页卡“走查的人”纸面走一遍，这批人用到发版。每条写在哪步、看见什么、怎么办不成，照 `references/review.md` 定级；没卡点停，两次没进步想原因；改到业务流程回改 `map.md`。设计期须落 `.factory/design/<模块>/goal-trace.json` 并过 `/factory-ux` 对抗审查（`ux-review.json` 达标后方可 `fac ui gate freeze` 冻结与派前端开发）。
7. **搭架构**：盘点系统、机器、账号归属与可用性；定每块职责、数据以谁为准、依赖谁、坏了怎么办、上线退回。**第 5 步数据拿不拿得到、多慢，逐个过**；难回头过第二道审查（`references/feature.md`）。
   **并行解耦四项自查**：① **Wave-0 契约先行**：数据/接口/UI 令牌/目录边界先冻结；② **消灭热点神文件**：一功能一文件/目录，分文件注册；新源码 ≤600 行、单向依赖禁成环；③ **垂直切片优先**：公共入口注册抽末端薄接线件；④ `fac repo --arch` 核查热点文件与耦合。
8. **出施工单、排版本**：拆成可合并几件，首件是主场景最薄一条走通；用 `fac split --graph` 校验并行波次与热点冲突。按 `assets/templates/plan/versions.md` 写范围表（缺省 `.factory/versions.md`）分进几版。新需求照 `references/replan.md` 重评。

## 交什么
`design.md`，模板 `assets/templates/plan/design.md`，示例 `assets/examples/design.md`；.factory/goal.md；.factory/versions.md。

## 怎样算过
- 主场景每一步都有功能或人接住。
- 挑刺没剩阻断和中等问题；过第二道审查的判了 YES。
- 照 `references/start.md` 开工。
