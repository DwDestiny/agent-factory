# 验收

**测试通过，说明代码照作者想的在跑；验收通过，说明用户真能用**。所以由没写这份代码的智能体来验。

| 要做什么 | 工厂里 | 守则 |
|---|---|---|
| 验一件改动 | `fac accept`，看过证据再 `fac receipt` | `references/acceptance-verify.md`（自动拼进任务书） |
| 项目还没有验收手段 | `fac verifier`，由项目负责人的会话派 | `references/acceptance-build.md`（同上） |
| 功能地图旧了 | 巡园时带上 | `references/acceptance-maintain.md` |

项目的验收手段放项目仓库的 `.agents/skills/verify-<项目>/`，再做一个 `.claude/skills/` 下的软链接。建好、改过都跑 `scripts/verify-check.sh <目录>`。

## 不开工厂，只想验收一下
- 没写过这份代码：照 `references/acceptance-verify.md` 验，证据放项目的 `_tmp/evidence/`。
- 自己写的：派没参与的子代理或工人。派不出去，就说清“这是作者自己走的，不算验收”。

## 谁来验
- 默认智能体验，用户不用管。
- 只有用户能做的（本人账号、真设备、拿主意的体验），一次列清，合并前要兑现的挂 `fac hold`。
- 用户自己用过、说了行，也算：`fac receipt <工作树> --user <原话>`。

## 判定
- **VERIFIED**：每个场景都真跑过，都对，都有证据。
- **NOT_VERIFIED**：有一个场景不对。
- **INCONCLUSIVE**：没跑成，或证据说明不了。**不算过**。
