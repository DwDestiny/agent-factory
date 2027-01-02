# 开工

`fac start [--json] [--小活] [--status]` 一次一步,幂等;照停步做(`scripts/start.py`);`--status` 只读开工/规划进度,替代 `fac start`
`fac start` 报【可选增强待确认】(缺 codegraph)先问用户;授权后 `fac start --setup-codegraph` 配 CLI/全局 MCP/索引,暂不跑 `fac start --decline-codegraph`

- M1 工具:git/python3/平台登录/署名真跑
- M2 工人:至少一家真回话;只一家过(提示免费 opencode)
- P1 仓库:主线远端/配置合法/`_tmp` 忽略/CI 写明
- P2 提示词:有 `fac align --check` 才查
- P3 目标:`fac goal` 过且"用户点头"有原话;小活一句
- P4 版本:`.factory/versions.md` 一行"在做"
- P5 验收:`.agents/skills/verify-*` 过 `verify-check.sh`
- P6 试跑:自动派最小真活走审/验/CI

`--小活` 只核 M1 M2 P1 P3,限一件不发版;拆活照 `fac split`.开工闸只认用户原话 `--user <原话>`(记 `bypass.tsv`)和 `FAC_URGENT`,老项目已拦;见 `assets/templates/goal.md`/`assets/examples/goal.md`,`assets/templates/plan/versions.md`/`assets/examples/versions.md`
## 第一道审查
新项目/换向/新活做,小活不做.有 `.factory/plan/` 抄 `goal.md`,问法照 `references/plan/rules.md` 第 2 条;模板戳/走歪/换家复述,错就改;对得上/用户点头/`fac goal` 过才过;老项目看主线/未合分支/台账
