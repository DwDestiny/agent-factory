# impact 增量 CI 与 autocheck 增量验收

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `python3 scripts/impact.py plan --root <项目> --wt <工作树>` 输出增量/全量清单 | 本文件覆盖 |
| 本机命令行 × `python3 scripts/impact.py chains|emit-chains`：L1/L2/L3 定档、跨仓 `topology.json` 与 `extra_signals`/`graph` 前向接缝 | 本文件覆盖 |
| 本机命令行 × 非核心小改动单件 CI 只跑命中分片、核心/跨平台/超 12 文件/开关全量 | 本文件覆盖 |
| 本机命令行 × `FAC_INCR_CI=off` 与 `FAC_INCR_ACCEPT=off` 解耦 | 本文件覆盖 |
| 本机命令行 × 单件验收首轮/第 2 轮增量聚焦、第 3 轮全量、审满 `FAC_MAX_REVIEWS` 轮审查 SKIP | 本文件覆盖 |
| 本机命令行 × 漏检账本 `_tmp/factory/metrics-incremental.jsonl` 与熔断器 `.factory/pump/incr-breaker.json` | 本文件覆盖 |
| 本机命令行 × 重跑归档：重跑 CI 前把上一轮非空 `result.json`/`ci.log`/`check.log` 归档进 `out-ci/old/<时间戳>-<原名>`，当前 `result.json` 只反映新一轮；归档路径异常降级不崩、仍清当前日志 | 本文件覆盖 |
| 本机命令行 × `ci.log` 落盘不变量：远端 GitHub CI 的 FAIL/ENV 落非空 `out-ci/ci.log`（失败作业名、退出状态、关键失败行摘录（`没过 `/`没过：`/`没过:`、`-- ac <模式> --` 转储块头、`##[error]`、Traceback 与末行异常、非零失败计数等）+ 末尾日志；整份日志 <= CI_LOG_LINES（100 行）时原样全留（含摘录段，不比旧版看得少），超 100 行时按作业轮转摘录失败行 + 末 CI_TAIL_LINES（30）行并附省略提示，未命中时回退末 100 行），`result.json` 与 `why/notes` 附 `ci.log` 路径；本地增量 CI 与 `FAC_CHECK` 失败只留 `check.log`，不写空 `ci.log`、也不指向它 | 本文件覆盖 |
| 真 GitHub 工作流上的增量 CI 与真发版全量 | 替身盖不住，要真仓库/CI 复验 |

## 怎么到这里

影响面引擎在 `scripts/impact.py`：读作者工作树的 `git diff --name-only <基线>...HEAD`、项目映射 `.factory/impact.json`（`core_full_paths`、`cross_platform_paths`、`max_incremental_files`、`rules`、`incremental_cmd`）和作者 `_tmp/evidence/impact.json`（只能加面，不能减底线），算出 `mode`、`tests`、`features`、`most_likely_to_break`。泵的 CI 道用默认 `switch_key="FAC_INCR_CI"` 调 `compute_plan`；单件验收的 `pump.accept_focus` 用 `switch_key="FAC_INCR_ACCEPT"` 调另一份，两个开关互不牵连。重启、验收首轮/返工分级、审满 SKIP 由 `scripts/pump.py` 的 `plan_checks` / `gen_brief` / `finalize_one` 负责。

## 怎么操作

```bash
[ -n "${FACTORY_ROOT:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
# 直接看一版影响面清单（JSON）
python3 "$FACTORY_ROOT/scripts/impact.py" plan --root . --wt . > "$VF_EV/impact.json"
python3 -m json.tool "$VF_EV/impact.json" >/dev/null
# 熔断器状态 / 人工恢复
python3 "$FACTORY_ROOT/scripts/impact.py" breaker-status --root .
python3 "$FACTORY_ROOT/scripts/impact.py" breaker-reset --root .
```

- 首轮验收任务书要含 `## 增量验收范围（仅单件首轮，合批/发版仍跑全量走查）`、命中功能地图条目、作者高风险点、1 条相邻回归路径；第 2 轮聚焦上一轮失败/阻断项 ∪ 本轮新改动影响面；第 3 轮自动扩回完整单件全量验收并写明原因。
- `FAC_INCR_CI=off` 只让 CI 退回全量（清单 `reason` 含 `FAC_INCR_CI=off`），单件验收仍走增量；`FAC_INCR_ACCEPT=off` 只让验收退回全量验收文案，增量 CI 仍走增量。这两个键和 `FAC_ACCEPT_MIN_TMO` 都可以写在项目 `.factory/config`。
- 没有 `result.json` 的审查/验收任务书也要能从内嵌的 `## 作者交付摘要（自动摘录，供远程沙箱直读）` 看到作者判定/报告摘录；摘录 ≤1200 字符、过 `safe_text` 且不含密钥。
- 验收收尾在 `_tmp/factory/metrics-incremental.jsonl` 记 `kind=accept`、`job`、`sha`、`mode`、`round`、`wall_s`、`result`；CI 增量在同文件记 `kind=ci` 等。
- 审满 `FAC_MAX_REVIEWS` 轮且无手写 review 时 `plan_checks` 把审查标 `SKIP`（原因“已审满上限，由独立验收复验上一轮阻断项”），不把队列卡死。
- 每次重跑 CI 前先调 `_archive_old_ci`：`_tmp/factory/<活名>-ci/out-ci/` 里上一轮非空的 `result.json`、`ci.log`、`check.log` 原样归档到 `out-ci/old/<UTC时间戳>-<原名>`（同秒冲突加序号、不覆盖已有归档），随后清掉当前路径；归档失败只跳过，不阻断新一轮，当前日志照常清理。验收和复盘只看当前 `result.json`，历史轮去 `out-ci/old/`。
- `ci.log` 只在真正走了远端 GitHub CI 且结果是 `FAIL`/`ENV` 时由 `pump.ci_write_failure_log` 落盘，必须非空，内容含失败作业名、退出状态、关键失败行摘录（`没过 `/`没过：`/`没过:`、`-- ac <模式> --` 转储块头、`##[error]`、Traceback 与 `ValueError:` 这类末行异常、`=== 10 failed, 30 passed ===` 这类非零失败计数；自检通过行 `  过 …` 描述里带这些字样不算，`FAIL: 0 failed`、`##[error] 0 errors` 这类零计数汇总也不算）与末尾日志：短日志（<=100 行）整份原样保留；超 100 行时摘录预算 `CI_LOG_LINES - CI_TAIL_LINES`（70）行按 GHA 作业轮转保留各失败作业的代表行 + 末 `CI_TAIL_LINES`（30）行，并附「...（另有 N 行失败摘录省略）」；未命中任何失败标记时回退末 100 行，`result.json` 的 `log` 与 `why`/`notes` 都附相对路径；本地增量 CI、`FAC_CHECK` 失败由 `check.log` 留证，不得写 0 字节 `ci.log`、不得让 `why`/`notes` 指向 `ci.log`（正反用例在 `--only autocheck` 的 `ci_log`/`ci_local_log`/`ci_fail_excerpt`/`ci_fail_markers`）。

完整回归：`./fac selfcheck --only autocheck` 与 `./fac selfcheck --only ci`（以及 `eff_cache` 里的效率报表），重跑归档的正反用例在 `./fac selfcheck --only pump`（46c：旧 `result.json`/`ci.log`/`check.log` 完整归档、当前只认第二轮、`out-ci/old` 路径异常降级）。负向核对：去掉增量分支/解耦/摘要/时限保底/审满 SKIP、不归档旧轮、写空 `ci.log` 或让本地 CI 指向 `ci.log` 时对应断言变红；把 `_ci_is_failure_line` 撤成恒假、不剥 GHA 前缀、去掉零计数排除、多作业不轮转或不写省略提示时 `ci_fail_markers` 变红。

## 容易看错的地方

- 两个开关是两个名字的同一套 `setting` 查找（环境变量优先于项目 `.factory/config`）；写 `FAC_INCR_CI=off` 不能让 `accept_focus` 变全量，写 `FAC_INCR_ACCEPT=off` 也不能让 `compute_plan` 默认调用变全量。
- 核心文件、跨平台文件、超过 `max_incremental_files`（缺省 12）、推不出必测节、坏映射、熔断跳着、请求全量，任一条都全量；作者只能往清单里加，不能删底线。
- 全量抓到失败时，若这个提交之前增量放过（指标账里有 `mode=incremental`、`result=PASS`），会记一条 `escaped_at_full` 并按最近 20 件漏检比例/连续漏检熔断；熔断后要人工 `breaker-reset`，别让代码偷偷跳过。
- 审查/验收已判 `FAIL` 时 CI 这道会 `SKIP` 早停；`FAC_INCR_ACCEPT=off` 的验收任务书只写全量原因，不含增量验收段，但判据、作者摘要、改动文件仍必须完整在内嵌正文里。
- 重跑 CI 会先归档旧 `result.json`/`ci.log`/`check.log` 并把当前路径清掉：只看到当前 `result.json` 是 PASS 不能说明上一轮没红，排查历史失败要去 `out-ci/old/`；`out-ci/old` 被同名文件占住时归档降级跳过，但当前日志仍会被清掉、不会崩。
- `ci.log` 非空只承诺远端 GitHub CI 的 `FAIL`/`ENV`；本地增量 CI 和 `FAC_CHECK` 失败没有 `ci.log` 是设计如此（只看 `check.log`），别为了补日志写一个空 `ci.log` 或在 `why/notes` 里挂假路径。
