# 开工

`fac start [--json] [--小活] [--status]` 一次一步、重跑幂等；停哪步照做（`scripts/start.py`）；`--status` 只读，看开工与规划四步进度，代替 `fac start`。
`fac start` 报出【可选增强待确认】（缺 codegraph）时，主控须先向用户确认；本机全局配置：获用户授权后跑 `fac start --setup-codegraph` 一次配齐 CLI/全局 MCP/索引，暂不用跑 `fac start --decline-codegraph`。

| 编号 | 做什么 | 过了的样子 |
|---|---|---|
| M1 | 工具齐 | git、python3、平台登录、署名真跑 |
| M2 | 工人能用 | 至少一家真回话；只一家也过（提示免费 opencode） |
| P1 | 仓库接好 | 主线在远端、配置合法、`_tmp` 忽略、CI 写明 |
| P2 | 提示词不打架 | 有 `fac align --check` 才查 |
| P3 | 目标 | `fac goal` 过且“用户点头”有原话；小活一句 |
| P4 | 这一版做什么 | `.factory/versions.md` 一行“在做” |
| P5 | 验收手段 | `.agents/skills/verify-*` 过 `verify-check.sh` |
| P6 | 试跑一件 | 自动派最小真活到审、验、CI 走完 |

`--小活` 只核 M1 M2 P1 P3，限一件不发版；拆活照 `fac split`。开工闸只认用户原话 `--user <原话>`（记 `bypass.tsv`）和 `FAC_URGENT`，老项目已拦。模板 `assets/templates/goal.md`/`assets/examples/goal.md`、`assets/templates/plan/versions.md`/`assets/examples/versions.md`。

## 第一道审查：清楚吗
新项目/换方向/新活做，小活不做。有 `.factory/plan/` 抄 `goal.md`，问法照 `references/plan/rules.md` 第 2 条；照模板戳/走歪/换家复述一遍，不对就改；对得上、用户点头、`fac goal` 过才过。老项目看主线、未合分支、台账。
