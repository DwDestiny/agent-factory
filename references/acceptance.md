# 验收

**测试通过，说明代码照作者想的在跑；验收通过，说明用户真能用**。所以由没写这份代码的智能体来验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | `fac accept`，看过证据再 `fac receipt` | `references/acceptance-verify.md`（自动拼进任务书） |
| 项目还没有验收手段 | `fac verifier`，由项目负责人的会话派 | `references/acceptance-build.md`（同上） |
| 功能地图旧了 | 巡园时带上 | `references/acceptance-maintain.md` |

## fac accept 怎么核
verdict 的写法见 `references/acceptance-verify.md`「交什么」。fac 只收带这一轮令牌的 verdict，上一轮留下的不算；体检退出码不是 0 或没写，VERIFIED 降成 INCONCLUSIVE 并说为什么；没走到的地图行照收，但每行挂成合并前条件，`must-real.txt` 不论结论是什么都挂。verdict 找两处：证据目录（绝对路径写在任务书头部）和被验收的工作树 `_tmp/evidence/`。
同一轮出现两种结论不放行，取最差的（NOT_VERIFIED > INCONCLUSIVE > VERIFIED），并说明“结论冲突”：同一份 verdict 里写了两个结论词，或顶层和证据子目录里带同一令牌的 verdict 不一样（报告正文里的 `verdict：` 也一样查）。
