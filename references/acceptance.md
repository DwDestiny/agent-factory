# 验收

**测试通过说明代码照作者想的在跑；验收通过说明用户真能用**。由没写代码的智能体验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | `fac accept`，看过证据再 `fac receipt` | `references/acceptance-verify.md` |
| 项目还没有验收手段 | `fac verifier`，由项目负责人的会话派 | `references/acceptance-build.md` |
| 功能地图旧了 | 巡园时带上 | `references/acceptance-maintain.md` |

## fac accept 怎么核
verdict 写法见 `references/acceptance-verify.md`「交什么」。证据一律写工作树 `_tmp/evidence/`，`fac accept` 收尾搬进证据目录。三种结果分别说：没拉回（先再取一次，写明哪台、原因、怎么取）；拉回来了但没有这一轮的 verdict；verdict 轮次不对。只收带这一轮令牌的 verdict；体检不为 0 或没写、同一轮两种结论都不算过；跳过的地图行照收并挂合并前条件；`must-real.txt` 不论结论都挂，标“发版前：”合并时不拦、转进本版清单，`fac ready` 拦。
受控样板在 `.factory/config` 写 `FAC_SAMPLES=<路径>`；同分支第 3 次验收先写共同前提（`references/bug-fix.md`）。
环境失败只认 fac 写的和 `load.txt` 的执行机负载；工人退 75 不算。
