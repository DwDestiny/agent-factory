# 验收

**测试通过，说明代码照作者想的在跑；验收通过，说明用户真能用**。所以由没写这份代码的智能体来验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | `fac accept`，看过证据再 `fac receipt` | `references/acceptance-verify.md` |
| 项目还没有验收手段 | `fac verifier`，由项目负责人的会话派 | `references/acceptance-build.md` |
| 功能地图旧了 | 巡园时带上 | `references/acceptance-maintain.md` |

## fac accept 怎么核
verdict 的写法见 `references/acceptance-verify.md`「交什么」。只收带这一轮令牌的 verdict；体检退出码不是 0 或没写，VERIFIED 降成 INCONCLUSIVE 并说为什么；同一轮出现两种结论不放行，取最差的（NOT_VERIFIED > INCONCLUSIVE > VERIFIED）并说明“结论冲突”；没走到的地图行照收，但每行挂成合并前条件，`must-real.txt` 不论结论是什么都挂。verdict 找两处：证据目录和被验收的工作树 `_tmp/evidence/`。
受控样板（脱敏的真数据）在 `.factory/config` 写 `FAC_SAMPLES=<项目根相对或绝对路径>`，验收任务书头部列出；同一分支第 3 次验收先写共同前提才派（`references/bug-fix.md`「第 3 轮还不过」）。
