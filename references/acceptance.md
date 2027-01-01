# 验收

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | 写“作者工作树：”后 `fac add`；补“短验收：是”；判错换家 | `references/acceptance-verify.md` |
| 只改文档/版本号 | land 认定后自记回执；改智能体行为不算 | `scripts/receiptid.py` |
| 没有验收手段 | `fac verifier`，项目负责人派 | `references/acceptance-build.md` |
| 地图旧了 | 巡园带上 | `references/acceptance-maintain.md` |
| 完整测试 | 大版本/结束任务/用户要求时 `fac fulltest [--tier ...]` | `scripts/fulltest.py` |

带界面改动核设计冻结包与`fac ui`证据。

## 完整测试
`fac fulltest [--tier auto|L1|L2|L3]` 核 skill/地图/账户，`--dry-run` 只落盘；`check` 核令牌、`体检：0`、证据、四维与 `must-walk.json`，记 `fulltest.tsv`；`fac accept` 共用机核降级；正式版 `fac ready` 要 HEAD VERIFIED（`FAC_NO_FULLTEST=理由` 记 `bypass.tsv`），`--beta` 走分级硬闸（非文档/无回执直推拦，纯文档放行并提醒补 L3）。含 `.factory/design/` 的界面项目交付前须附 `_tmp/evidence/ux-review.json`（`FAC_UI=no` 按 `--cli-mode` 精简核验），且水位线自动对含设计包的界面仓启用。

## fac accept 怎么核
机器核 verdict、证据目录、令牌、体检退出码、冲突、跳过的地图行、`must-real.txt`；`must-real.txt` 每行挂条件，行首“发版前：”转本版清单，`fac ready` 拦。样板见 `.factory/config` 的 `FAC_SAMPLES`；第 3 次验收写共同前提（`references/bug-fix.md`）。环境失败只认 fac 写的和 `load.txt`，退 75 不算。
