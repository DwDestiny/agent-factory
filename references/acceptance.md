# 验收

**测试通过说明代码照作者想的在跑；验收通过说明用户真能用**。由没写代码的智能体验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | 任务书写“作者工作树：”后 `fac add`；后补写“短验收：是”；判错换一家 | `references/acceptance-verify.md` |
| 只改文档/版本号 | land 认定后自己记回执；改智能体行为不算 | `scripts/receiptid.py` |
| 项目没有验收手段 | `fac verifier`，项目负责人会话派 | `references/acceptance-build.md` |
| 功能地图旧了 | 巡园时带上 | `references/acceptance-maintain.md` |

## fac accept 怎么核
验收核验全由 `scripts/fac` 的 `accept`/`round_result` 机器做：verdict、证据目录、令牌、体检退出码、冲突、跳过的地图行、`must-real.txt`（“发版前：”转本版清单、`fac ready` 拦）。受控样板写 `.factory/config` 的 `FAC_SAMPLES=<路径>`；同分支第 3 次验收先写共同前提（`references/bug-fix.md`）。环境失败只认 fac 写的和 `load.txt` 负载，工人退 75 不算。
