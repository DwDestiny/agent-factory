# 验收

**测试通过只说明代码照作者想的跑；验收通过才说明用户真能用**。由没写代码的智能体验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | 写“作者工作树：”后 `fac add`；补“短验收：是”；判错换家 | `references/acceptance-verify.md` |
| 只改文档/版本号 | land 认定后自记回执；改智能体行为不算 | `scripts/receiptid.py` |
| 没有验收手段 | `fac verifier`，项目负责人派 | `references/acceptance-build.md` |
| 地图旧了 | 巡园带上 | `references/acceptance-maintain.md` |
| 完整测试 | 大版本发版前、结束任务前、用户说完整测试时 `fac fulltest` | `scripts/fulltest.py` |

带界面改动核设计冻结包与`fac ui`证据。

## 完整测试
`fac fulltest` 核 skill/地图/账户（有界面缺账户拦），任务书带 `FAC_INCR_ACCEPT=off` 和地图，`--dry-run` 只落盘，默认入队；`check` 核令牌、`体检：0`、证据和四维，记 `_tmp/factory/fulltest.tsv`；正式版 `fac ready` 要 HEAD VERIFIED（`FAC_NO_FULLTEST=理由` 记 `bypass.tsv`），`--beta` 只提醒。

## fac accept 怎么核
机器核 verdict、证据目录、令牌、体检退出码、冲突、跳过的地图行、`must-real.txt`（“发版前：”转本版清单、`fac ready` 拦）。样板见 `.factory/config` 的 `FAC_SAMPLES`；第 3 次验收写共同前提（`references/bug-fix.md`）。环境失败只认 fac 写的和 `load.txt`，退 75 不算。
