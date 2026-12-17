# 开工

`fac start [--json] [--小活]` 一次一步：从头核 M1…P6，已过的跳过，停在第一个没过的，说清做什么、敲哪条命令、过的样子。能自动做的直接做（忽略 `_tmp`、生成 `.factory/config` 草稿、装快捷命令）；重跑幂等，结果写 `.factory/start.json`；便宜的每次重核，M2、P6 看指纹和 7 天有效期（`~/.config/factory/start/`）。

| 编号 | 做什么 | 过了的样子 |
|---|---|---|
| M1 | 工具齐 | git、python3、代码平台登录、署名逐个真跑 |
| M2 | 工人能用 | 至少一家真回一句话；只有一家也过，提示可装免费的 opencode；没装 / 没登录分开说 |
| P1 | 仓库接好 | 主线在远端、`.factory/config` 合法、`_tmp` 忽略、CI 有没有写明 |
| P2 | 提示词不打架 | 有 `fac align --check` 才查，通过 |
| P3 | 目标 | `fac goal` 通过，且“用户点头”里有原话；小活一档一句话也行 |
| P4 | 这一版做什么 | `.factory/versions.md` 有一行“在做” |
| P5 | 验收手段 | `.agents/skills/verify-*` 过 `verify-check.sh` |
| P6 | 试跑一件 | 自动派一件最小的真活，写、审、验、CI 走完；走不通停在那步 |

小活一档：`fac start --小活`，只核 M1 M2 P1 P3，只许一件在跑，不许发版。

拆活入队照 `fac split` 分波，见 `references/feature.md`。

`fac add`、直接放队列、泵收活三处同函数核：没过的项目只放行建验收 skill 与 P6 试跑，其余退 78、不登记调度室。开工步只认用户原话（`fac start --user` / `fac add --user`，记 `bypass.tsv`）；`FAC_URGENT` 照走。老项目首遇仅提示，`0.12.0` 正式版起拦。示例：`assets/examples/goal.md`、`assets/examples/versions.md`。跳步：`fac stage skip <步> <理由>`。
## 第一道审查：清楚了吗
防干了很久做出来不是用户要的。新项目、换方向、开一批新活时做；单个小活不用。有 `.factory/plan/` 的，`goal.md` 从里面抄，问过的不重问。照模板写 `.factory/goal.md`，问法照 `references/plan/rules.md` 第 2 条；照模板三节戳它：**走一遍**、**走歪一遍**、**换家复述**；对不上就改。复述对得上、用户点头、`fac goal` 通过才算过。接手老项目先看主线、没合的分支、台账。
