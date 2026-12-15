# 验收

**测试通过说明代码照作者想的在跑；验收通过说明用户真能用**。由没写代码的智能体来验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | `fac accept`，看过证据再 `fac receipt` | `references/acceptance-verify.md` |
| 项目还没有验收手段 | `fac verifier`，由项目负责人的会话派 | `references/acceptance-build.md` |
| 功能地图旧了 | 巡园时带上 | `references/acceptance-maintain.md` |

## fac accept 怎么核
verdict 的写法见 `references/acceptance-verify.md`「交什么」。只收带这一轮令牌的 verdict；体检不是 0 或没写、同一轮两种结论，都不算过并说明；跳过的地图行照收，每行挂成合并前条件；`must-real.txt` 不论结论都挂，标“发版前：”的合并时不拦、转进本版清单，`fac ready` 拦。verdict 找两处：证据目录和被验收的工作树 `_tmp/evidence/`。
受控样板（脱敏的真数据）在 `.factory/config` 写 `FAC_SAMPLES=<路径>`，验收任务书头部列出；同一分支第 3 次验收先写共同前提（`references/bug-fix.md`）。
环境失败只认 fac 写下的原因和执行机的负载（`load.txt` 记是哪台机器），工人自己退 75 不算。
