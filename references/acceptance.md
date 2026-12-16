# 验收

**测试通过说明代码照作者想的在跑；验收通过说明用户真能用**。由没写代码的智能体验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | 验收任务书写“作者工作树：”后 `fac add`；后补几行写“短验收：是”；判错换一家重验 | `references/acceptance-verify.md` |
| 只改文档/版本号 | land 认定后自己记回执；改智能体行为的不算 | `scripts/receiptid.py` |
| 项目还没有验收手段 | `fac verifier`，由项目负责人的会话派 | `references/acceptance-build.md` |
| 功能地图旧了 | 巡园时带上 | `references/acceptance-maintain.md` |

<<<<<<< HEAD
## fac accept 怎么核
verdict 写法见 `references/acceptance-verify.md`「交什么」；证据放工作树 `_tmp/evidence/`，收尾搬进证据目录。没拉回、没有本轮 verdict、轮次不对分开说。跳过地图行、`must-real.txt` 都挂条件，“发版前：”转本版清单，`fac ready` 拦。
=======
## 验收怎么核
verdict 照 `references/acceptance-verify.md`，证据放工作树 `_tmp/evidence/`，收尾搬进证据目录。没拉回、没有本轮 verdict、轮次不对分开说。只收本轮令牌；体检非 0 或没写、同轮两种结论都不算过；跳过地图行、`must-real.txt` 都挂条件，“发版前：”转本版清单，`fac ready` 拦。
>>>>>>> factory/b8status
受控样板在 `.factory/config` 写 `FAC_SAMPLES=<路径>`；同分支第 3 次验收先写共同前提（`references/bug-fix.md`）。
环境失败只认 fac 写的和 `load.txt` 的执行机负载；工人退 75 不算。
