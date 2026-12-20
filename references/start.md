# 开工

`fac start [--json] [--小活]` 一次一步、重跑幂等；停哪步照做。结果由 `scripts/start.py` 管。

| 编号 | 做什么 | 过了的样子 |
|---|---|---|
| M1 | 工具齐 | git、python3、平台登录、署名真跑 |
| M2 | 工人能用 | 至少一家真回话；只一家也过并提示免费 opencode |
| P1 | 仓库接好 | 主线在远端、配置合法、`_tmp` 忽略、CI 写明 |
| P2 | 提示词不打架 | 有 `fac align --check` 才查 |
| P3 | 目标 | `fac goal` 过且“用户点头”有原话；小活一句话 |
| P4 | 这一版做什么 | `.factory/versions.md` 一行“在做” |
| P5 | 验收手段 | `.agents/skills/verify-*` 过 `verify-check.sh` |
| P6 | 试跑一件 | 自动派最小真活到审、验、CI 走完 |

有 `.github/workflows/` 时 `fac ci init` 建 CI Skill/预算；推前/改工作流 `fac ci precheck && fac ci check`（`assets/commands/factory-ci.md`）。

`--小活` 只核 M1 M2 P1 P3，只许一件、不发版。拆活照 `fac split`。开工闸 `scripts/start.py` 只认用户原话（`--user <原话>`，记 `bypass.tsv`）和 `FAC_URGENT`；老项目先提示，`0.13.0` 起拦。模板：`assets/templates/goal.md` / `assets/examples/goal.md`、`assets/templates/plan/versions.md` / `assets/examples/versions.md`。

## 第一道审查：清楚了吗
新项目/换方向/开新活做，小活不做。有 `.factory/plan/` 抄 `goal.md`，问法照 `references/plan/rules.md` 第 2 条；照模板戳走一遍/走歪一遍/换家复述，对不上就改；对得上、用户点头、`fac goal` 过才算过。老项目先看主线、没合分支、台账。
