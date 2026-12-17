# 开工

`fac start [--json] [--小活]` 一次一步：从头核 M1…P6，已过的跳过，停在第一个没过的，只说这步做什么、敲哪条命令、过的样子。能自动做的直接做（忽略 `_tmp`、生成 `.factory/config` 草稿、装快捷命令）；重跑幂等，断了接着来。结果写 `.factory/start.json`；手写不算：便宜的每次重核，贵的 M2、P6 看指纹和 7 天有效期（`~/.config/factory/start/`）。

| 编号 | 做什么 | 过了的样子 |
|---|---|---|
| M1 | 工具齐 | git、python3、代码平台登录、署名逐个真跑 |
| M2 | 工人能用 | 至少一家真回一句话；只有一家也过，提示可装免费的 opencode（不用登录）；没有 / 装了没登录分开说 |
| P1 | 仓库接好 | 主线在远端、`.factory/config` 合法、`_tmp` 忽略、CI 有没有写明 |
| P2 | 提示词不打架 | 有 `fac align --check` 才查，通过 |
| P3 | 目标 | `fac goal` 通过，且“用户点头”里有原话；小活一档一句话也行 |
| P4 | 这一版做什么 | `.factory/versions.md` 有一行“在做” |
| P5 | 验收手段 | `.agents/skills/verify-*` 过 `verify-check.sh` |
| P6 | 试跑一件 | 自动派一件最小的真活，写、审、验、CI 走完；走不通停在断的那步 |

小活一档：`fac start --小活`，只核 M1 M2 P1 P3，只许一件在跑，不许发版。

拆活入队照 `fac split` 分波，见 `references/feature.md`。

`fac add`、直接往队列放、泵收活三处同一个函数核：没过的项目只放行开工自己要的活（建验收 skill、P6 试跑），别的不收，退出码 78，说清差哪步，也不自动登记进调度室。开工这几步不能写理由绕过，只认用户原话（`fac start --user <原话>` 或 `fac add <活名> --user <原话>`，记进 `bypass.tsv`）；`FAC_URGENT` 照旧能走。老项目（这一版之前有 landed 记录）第一次碰到自动核一遍，缺的只提示不拦，`0.12.0` 正式版起拦。模板与样子：`assets/templates/goal.md` / `assets/examples/goal.md`；`assets/templates/plan/versions.md` / `assets/examples/versions.md`。其余见 `assets/templates/`、`assets/examples/`。跳步：`fac stage skip <步骤> <理由>`。
## 第一道审查：清楚了吗
防干了很久做出来不是用户要的。新项目、换方向、开一批新活时做；单个小活不用。有 `.factory/plan/` 的，`goal.md` 从里面抄，问过的不重问。读完用户的话照模板写 `.factory/goal.md`，问法照 `references/plan/rules.md` 第 2 条；照模板三节戳它：**走一遍**、**走歪一遍**、**换家复述**；对不上就改。复述对得上、用户点了头、`fac goal` 通过才算过。接手老项目先看主线绿不绿、没合的分支、台账；没合的先收口。
