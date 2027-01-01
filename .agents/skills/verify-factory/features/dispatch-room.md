# 调度室：全厂一个常驻循环，按份额派活

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac dispatch run` 前台起、`join` 登记、两个项目的排队活都派出去 | 本文件覆盖 |
| 本机命令行 × `fac pump` 在调度室跑着时只等叫醒 | 本文件覆盖 |
| 本机命令行 × `share` 改份额、`status` 看谁在等什么 | 本文件覆盖 |
| systemd 用户服务 × `on`、`off`、重启、登出后还在 | 要真机，替身验不出 |
| `fac update --drain` 等在跑的做完再更新 | 派一件慢活，`fac update --drain`：等的时候不派新活，做完才更新、撤掉暂停标记；到点没空说清没更新，标记也撤 |
| 本机命令行 × 单拍多发：`FAC_DISPATCH_STEP_MAX`（默认 3，钳位 1..8；越界、写坏的值往 stderr 提示一行，同一个原值一进程只提一次，合法值和空值不出声）与项目份额槽位 `min(step_max, max(1, share_cap - running))`（`project_share_cap` 显式传入的 `step_max` 同口径钳位 1..8，传 0、负数、超大绕不过边界）；`WATCHED_FILES` 纳入 `health_score.py`，被盯脚本改动后本轮结束退出等重启 | `scripts/selfcheck/dloop.sh` 覆盖 |
| 本机命令行 × 默认 2 轮护栏自动返工：`FAC_AUTO_REWORK=2`（0\|1\|2、off/false/on/true，设 0 关闭，上限 2）与 `scripts/pump_rework.py` 五道硬护栏（拒 `block=True`/阻断级与契约越界敏感问题、护栏①对空/半坏/无明确 `FAIL` 的 `plan` fail-closed、护栏②拦正文「阻断」、护栏③ `fail_sig` 只哈希 FAIL 步且防空串/伪造绕过、同错连犯两轮升级、护栏④锁死原地盘并按 `before_head..HEAD` 禁删改断言或新增 skip/xfail（整文件逐行识别长多行断言改写、测试函数早退 `return` 与词界 `skip`）、护栏⑤审计无条件直写 `.factory/pump/events.jsonl`，任一不过升级主控 AI） | `scripts/selfcheck/pump_b.sh`、`scripts/selfcheck/dloop.sh` 覆盖 |
| 本机命令行 × 瞬态等待与摘录：`scripts/pump.py` 对跨仓占核/暂满等瞬态放不下不停泵（超阈值只温和通知一次），`stuck_key` 不含实时容量/负载数字，`quota_hold` 按 `out-<实际引擎>` 记真实选中引擎；`scripts/brief_context.py` 为审查/走查 r2+ 与验收 r2+/同提交已有审查时注入上轮 `[阻断]`/`[中]` findings 与结论摘录（脱敏 ≤2500 B） | `scripts/selfcheck/pump.sh`、`scripts/selfcheck/pump_b.sh` 覆盖 |
| 任务书注入 × `scripts/pump.py`（`goal_trace_context`/`launch`/`gen_brief`）与 `scripts/brief_context.py`（`goal_trace_summary`）：派发作者/审查/验收/走查任务书时按需在末尾注入「## 设计目标链路与术语表（来自 .factory/design/*/goal-trace.json）」摘要（只列 `in_scope` 目标与术语表、脱敏限长 2000 字节）；任务书写了 `需要：界面验收` 或项目已接入界面设计（`.factory/design/`、`.factory/ui.tsv`、`.factory/ui-host.json` 或 `FAC_UI_DESIGN=on`）即注入，`FAC_UI=no/off/false/0` 时零输出，已有该标题不重复注入 | `scripts/selfcheck/flow.sh`、`scripts/selfcheck/pump_b.sh` 覆盖 |
| 泵收口与试放短路 × `40b88f57`：`pump_round` 在 `finalize_finished`、掉落检查 `conclude`、清理旧挂起与 `launch_ci` 后、进 `dispatch` 前补一次 `save_state()`；同轮账号并发满用 `_cached_placement` 短路，收窄候选不读不记；护栏② `_norm_rel_path` 保留点目录并配合 `_has_dotdot` 拒 `..` 穿越 | `scripts/selfcheck/pump.sh`、`scripts/selfcheck/pump_b.sh` 覆盖 |
| CI 等待与引擎扫描 × `67eedbb0`：`CI_WAIT_S` 默认 `3600` 秒，严格大于 `check.yml` 最长 `timeout-minutes×60+600`（当前双平台分片 35 分钟，下限 2700 秒）；`scripts/fac` 的 `ciwait` 等待上限优先级 `FAC_CI_MIN > FAC_CI_WAIT_S > FAC_CI_WAIT > 30`（分钟优先；正整数秒向上取整至少 1 分钟，0 或非数字退回下一档），`scripts/places.py` 的 `PROJECT_KEYS` 已登录 `FAC_CI_MIN`/`FAC_CI_WAIT_S`/`FAC_CI_WAIT`；`scripts/fac`、`scripts/proto_store.py`、`scripts/places.py` 扫描 `engines/` 统一只认普通文件，`__pycache__` 这类可执行目录不当工人 | `scripts/selfcheck/pump_b.sh`、`scripts/selfcheck/cli_health.sh` 覆盖 |
| 本机命令行 × `fac stop` 清理 `quota-wait`：`scripts/stop_job.py` 同步停掉等额度的睡眠进程树、删登记并记 `stopped.kind=quota_wait`；兼容 7 列旧格式（无 `proc_start`）与按 `<活名>@*` 文件名兜底 | `scripts/selfcheck/cli_health.sh` 覆盖 |
| 拆活分析 × `scripts/flow.py`：`fac split --graph` 检出长度 ≥3 的线性串行依赖链时输出「长串行链·Wave 0 契约先行」提示，建议先拆 Wave 0 纯契约件并链接 `assets/examples/split-parallel-contracts.md` | `scripts/selfcheck/flow.sh` 覆盖 |

## 怎么到这里

`ctl setup` 的假家目录里放两个假项目，各自 `fac init`、写 `.factory/goal.md`，`fac dispatch join`，再往各自 `.factory/queue/<活名>/brief.md` 放任务书（头部“角色：”“类型：”“资源：”）。调度室用前台方式 `fac dispatch run`，日志落文件。**不碰真 `~/.config/factory`，不在验收机上 `fac dispatch on`**：它装的是真的用户服务。

第二个假项目若复用“已开工老项目”夹具，必须按 `ctl setup` 同口径补齐 `_tmp/factory/landed.tsv` 与 `_tmp/factory/receipts/` 里与之匹配的回执，再真跑一遍 `fac start`；缺了回执/账本就过不了 P6，`fac add` 退 `78` 且调度室不派。

## 怎么操作

1. 两个项目各排两件 → 起 `run` → 两边的 `_tmp/factory/<活名>/out-<工人>/rc` 都出现，各派一次。
2. 活在跑时杀掉 `run` 再起 → 活照样做完，`tally.jsonl` 里每件只有一行。
3. `fac dispatch share <项目> 2` → `fac dispatch status` 显示新权重；位子紧时两边在用核数按 2:1 走。
4. 调度室跑着时 `fac pump` → 打出没读的 `叫醒：` 行就退；没活没事件说“队列空了”。
5. 一个项目的队列里放一份写错的任务书 → 只挂起那件，另一个项目照派。

## 容易看错的地方

- `40b88f57` 的收口即落盘不是重复存盘：`finalize_finished` 末尾、`launch_ci` 各分支本来就各自落盘；`pump_round` 在进 `dispatch` 前再 `save_state()`，多保的是 `conclude`、`prune_suspended` 清旧挂起/清 `stop`、`forget_events` 清叫醒去重等不自行落盘的改动。调度室单步时限掐在 `dispatch` 里时，本轮已收的作者活、新起的 `-ci` 与清掉的旧挂起不丢。
- 同轮账号并发满短路只记“评过全部候选”的试放：第一家试出账号并发满后，`round_capfull` 让同轮别件同家直接拿 `_cached_placement` 的留队原因，不再逐件起 `placing`；核不够/内存不够按件算，不短路。任务书写 `场所：`、环境写 `FAC_HOST`，或 `FAC_LOCAL_RUN=on` 收窄候选范围时，不读这份缓存也不记入，免得把一处满员误当这家工人处处满员。
- 护栏②地盘路径归一的边界很窄：`_norm_rel_path` 只把反斜杠当斜杠、剥字面 `./` 与前导 `/`，不剥 `.factory/`/`.agents/`/`.github/` 的前导点；`_in_territory` 先经 `_has_dotdot` 拒绝含 `..` 段的路径，再折叠多余的 `//` 和 `/./` 比对原地盘。
- `67eedbb0` 的 `CI_WAIT_S=3600` 是默认值，`FAC_CI_WAIT_S` 仍可改；`scripts/fac` 的 `ciwait` 等待上限按 `FAC_CI_MIN > FAC_CI_WAIT_S > FAC_CI_WAIT > 30` 取值（`FAC_CI_MIN` 单位分钟，`FAC_CI_WAIT_S`/`FAC_CI_WAIT` 单位秒并向上取整至少 1 分钟，0 或非数字退回下一档），`scripts/places.py` 的 `PROJECT_KEYS` 已登录 `FAC_CI_MIN`/`FAC_CI_WAIT_S`/`FAC_CI_WAIT` 可直接写进项目配置；它要罩住双平台 CI 35 分钟单分片超时与 macOS 排队余量。`engines/` 扫描三处同口径只认普通文件且可执行：`scripts/fac` 用 `[ -f ]`，`scripts/proto_store.py`/`scripts/places.py` 用 `os.path.isfile`，`engines/__pycache__` 这种目录即使可执行也不算工人。
- 任务书注入的设计目标链路摘要由 `scripts/brief_context.py` 的 `goal_trace_summary` 只读扫描 `.factory/design/*/goal-trace.json`（`v == 1` 且有 `goals`，先 `root` 后 `wt`，坏 JSON 静默跳过），输出模块/来源、`in_scope` 目标行和术语表，经脱敏并限长 2000 字节；`scripts/pump.py` 的 `goal_trace_context` 在 `FAC_UI=no/off/false/0` 时零输出，`launch`/`gen_brief` 发现任务书已有该标题时不重复拼。
- `FAC_AUTO_REWORK` 缺省为 2 轮（不是关闭）；设 0/off/false 才回到手动返工，>2 钳位 2，写坏值告警退回 2。单拍上限 `FAC_DISPATCH_STEP_MAX` 只钳 1..8，写坏按默认 3；越界、写坏都往 stderr 提示一行（同一个原值一进程只提一次，换了新值照提）；`project_share_cap` 显式传入的 `step_max` 同口径钳位 1..8，传 0、负数、超大绕不过边界。
- 调度室只给忙的项目走步子；空闲项目没有日志是正常的。
- 同一台机器只许一个：第二个 `run` 退 2，说“已有调度室在跑”。
- 停掉调度室不会停掉它派出去的活。
- 叫醒事件由 `fac pump` 打出来以后才算读过；再起一次不重打。
- 旧的宽度刹车（按积压、按一次过比例限速）已经取消，不再按它拦新活；`state.json` 里旧的降宽快照在队列为空时不展示。一屏体检和 `dispatch status` 的新口径见 [cli-health](cli-health.md)。
- 在 `0.14.0+` 下第二个假项目同样需要先完成 `fac start`（或复用 `ctl setup` 同口径的已开工老项目夹具：补齐验收 skill、`.factory/goal.md`、`.factory/versions.md`、`_tmp/factory/landed.tsv`、`_tmp/factory/receipts/` 匹配回执与交付账本后真跑一遍 `fac start`），否则 `fac add` 退 `78`（P6 拦截）且调度室不派。
- 队列扫描只认 `.factory/queue/<活名>/brief.md`（`pump.py` 的 `scan_queue` 与 `dispatch.py` 的 `queue_entries` 同一口径）：目录里没有 `brief.md` 的非空旁支文件——`fac proto task.dispatch` 双写的 `meta.json`、审验附件 `accept.md`/`review.md`——静默跳过，不报错、不删文件、不当挂起件。`fac add` 先在泵目录核过才进队列，没过的不留空壳目录；出队（`dequeue`）只删 `brief.md` 再试 `rmdir`，附件还在就目录原样留着。
- 死 `held` 租约的自动结案分两类，口径不一样：调度室每起一次 `scripts/fac held-recover` 先往 `driver-recover.log` 追加 `--- held-recover attempt <第几次> <UTC> ---` 分隔标记（`placing.mark_held_attempt`），因为它只把这份追加日志的 `tail -n 20` 抄进 `recover.log`，当次输出不足 20 行时上一轮的输出还留在里面。①无头死租约：本机工作树不存在，且 `held_pull_log_text(..., latest=False)` 汇总全部相关拉回日志后能明确确认远程工作目录也不在/没有头可取，才自动结案释放保留登记；②只读角色（审查/调研）：连续 `>=2` 次拉回失败，且 `held_pull_log_text(..., latest=True)` 只切最近一次 `--- held-recover attempt ... ---` 以后的日志段，明确命中 rsync 退出 23 或远程工作目录缺失/没有头可取，才自动结案；单纯连接超时或没返回绝不误放。两类结案都在 `recover.log` 写审计行。红线：本机工作树路径还在（哪怕只是空目录）一律不结案，日志读不出或没明确命中一律保留；结案释放登记，没标 idle 的连它计着的核数、内存一起放掉。
