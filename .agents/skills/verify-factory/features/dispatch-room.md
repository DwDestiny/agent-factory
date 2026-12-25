# 调度室：全厂一个常驻循环，按份额派活

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac dispatch run` 前台起、`join` 登记、两个项目的排队活都派出去 | 本文件覆盖 |
| 本机命令行 × `fac pump` 在调度室跑着时只等叫醒 | 本文件覆盖 |
| 本机命令行 × `share` 改份额、`status` 看谁在等什么 | 本文件覆盖 |
| systemd 用户服务 × `on`、`off`、重启、登出后还在 | 要真机，替身验不出 |
| `fac update --drain` 等在跑的做完再更新 | 派一件慢活，`fac update --drain`：等的时候不派新活，做完才更新、撤掉暂停标记；到点没空说清没更新，标记也撤 |

## 怎么到这里

`ctl setup` 的假家目录里放两个假项目，各自 `fac init`、写 `.factory/goal.md`，`fac dispatch join`，再往各自 `.factory/queue/<活名>/brief.md` 放任务书（头部“角色：”“类型：”“资源：”）。调度室用前台方式 `fac dispatch run`，日志落文件。**不碰真 `~/.config/factory`，不在验收机上 `fac dispatch on`**：它装的是真的用户服务。

## 怎么操作

1. 两个项目各排两件 → 起 `run` → 两边的 `_tmp/factory/<活名>/out-<工人>/rc` 都出现，各派一次。
2. 活在跑时杀掉 `run` 再起 → 活照样做完，`tally.jsonl` 里每件只有一行。
3. `fac dispatch share <项目> 2` → `fac dispatch status` 显示新权重；位子紧时两边在用核数按 2:1 走。
4. 调度室跑着时 `fac pump` → 打出没读的 `叫醒：` 行就退；没活没事件说“队列空了”。
5. 一个项目的队列里放一份写错的任务书 → 只挂起那件，另一个项目照派。

## 容易看错的地方

- 调度室只给忙的项目走步子；空闲项目没有日志是正常的。
- 同一台机器只许一个：第二个 `run` 退 2，说“已有调度室在跑”。
- 停掉调度室不会停掉它派出去的活。
- 叫醒事件由 `fac pump` 打出来以后才算读过；再起一次不重打。
- 旧的宽度刹车（按积压、按一次过比例限速）已经取消，不再按它拦新活；`state.json` 里旧的降宽快照在队列为空时不展示。一屏体检和 `dispatch status` 的新口径见 [cli-health](cli-health.md)。
- 在 `0.14.0+` 下第二个假项目同样需要先完成 `fac start`（或复用 `ctl setup` 同口径的已开工老项目夹具：补齐验收 skill、`.factory/goal.md`、`.factory/versions.md`、交付账本与匹配回执后真跑一遍 `fac start`），否则 `fac add` 退 `78` 且调度室不派。
