# health_score：动态健康评分与自适应并发

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `scripts/health_score.py` × 滑窗四因子评分（限流、真失败、验收首过/返工、额度）与 `effective_cap` 阶梯收缩/回弹 | 本文件覆盖 |
| `scripts/health_score.py` × 分角色近期有效率（`role_bucket`/`role_effectiveness`，author 与 judge 两桶，缺省 24 小时 / ≥5 笔 / <65% 才降权）驱动 `FAC_PICK_MODE=efficiency` 的免费池分流、体量/返工路由与 `FAC_PREFER` 劣化让路守卫 | 本文件覆盖 |
| `scripts/health_score.py` × 同角色净耗时平手裁决（`role_speed_tiebreak`，仅作者/审查/验收近 24h `rc==0` 样本的 `max(0, wall_s - queued_s)` 中位数；<5 笔中性、健康分差 <8 才用、权重上限 0.10、不进主健康分）接入 `quota.py` 同档平手排序 | 本文件覆盖 |
| `scripts/health_score.py` × 单点场所避让（`place_fault_avoid`，同一 `(engine, host)` 近 6h 连续 ≥2 次 `env/engine_fault`（兼容 `auth/crash`）且该引擎在其他场所正常时只避让这处，不拆主健康分、不连坐其他健康机；host 按 `target_label` 口径（`local` / `type:name` / 场所名）并兼容裸名，6h 窗口独立于 `FAC_DYN_WINDOW_S`）接入 `placing.py` 候选场所筛选，全部命中时优雅回退 | 本文件覆盖 |
| `scripts/quota.py` × 可配警示线/停派线（`FAC_QUOTA_WARN_PCT` 缺省 85 只警示降权、`FAC_QUOTA_STOP_PCT` 缺省 95 硬停派，非法值回退 `(85, 95)`） | 本文件覆盖 |
| 总开关 `FAC_DYN_PICK=off` × 所有入口退回静态顺序与 `base_cap`、`throttled=False` | 本文件覆盖 |
| 同一次限流 × `cooldown/`、`near-limit/`、`cost.jsonl(fail_kind=quota)` 三账本按 120 秒窗口去重；按具体引擎名归桶隔离（同家族独立账号不连坐，`effective_cap` 同口径） | 本文件覆盖 |
| 异族审验调度 × 默认 `FAC_CROSS_FAMILY=prefer`（异族立即可用优先异族；短/长冷却、95% 停派、并发满、近限流、试跑锁、放置满时 0 秒退回健康同家并带 `PREFER_FALLBACK_NOTE` / `FAC_CROSS_FAMILY_FALLBACK=1`；点名审验 `#200` 不回退作者家）；`FAC_CROSS_FAMILY=strict` 保留原等待纪律（异族长冷却 ≥30 分钟或 95% 且重置还久才退回同家新会话，短冷却等它，`FAC_LONG_COOLDOWN_FALLBACK=off` 可关） | 本文件覆盖 |
| 同家族多账号独立额度 × `has_alternative` / `balance_family_engine` 兄弟切换（同收费档、非 `-fast`、差 ≥5 点、单账号理由不换；过警示线（缺省 85%）未硬阻断时只准切向用量严格更低的兄弟，3 账号相等/更高不反换，硬阻断兜底仍可让开；双方无 `--quota` 且点名健康时保留原点名/热引擎吃满 KV 前缀缓存） | 本文件覆盖 |
| 全冷却放宽兜底 × 按 `engine_block_line` 返回的 `until` 选最早恢复那批（60 秒并列宽容仍按原档位，在役 `capped`/`near` 候选仍优先于任何冷却引擎） | 本文件覆盖 |
| 动态并发全路径 × `fac plan`、`fac next --job`、泵试放与点名预检统一 `min(static_cap, effective_cap)` | 本文件覆盖 |
| `scripts/engines/opencode-run.py` × 免费额度按 UTC 当日连续耗尽阶梯冷却：按 `FAC_ENGINE`（安全 basename，非法退回 `opencode`）记 `$FAC_HOME/free-streak/<eng>`（不放进 `cooldown/`），3 列 `YYYY-MM-DD <count> <last_until>` 兼容老 2 列；跑通不清零当日累计、只另写 `free-streak/<eng>.ok` 单飞通过标记；`cooldown/` 排除 `*.free-streak`/`*.solo-trial` 不现幽灵工人 | 本文件覆盖 |
| `scripts/quota.py` × 免费引擎解冻后首件同步原子单飞占位 `claim_free_solo`（`*.solo-trial` + flock），并发只放 1 件进免费家 | 本文件覆盖 |
| 非额度冷却不计入免费当日限流 × `scripts/quota.py` `_cooldown_is_non_quota`：`cooldown/<eng>` 的原因是工人故障（按 `enginefault` 落盘的「<kind>：」前缀认：上游故障/下架/登录失效/起不来/超时）或 402/钱包/手动冷却（按整词认）时，`write_cooldown` 只记 `last_until`、不累加 `free-streak/<eng>` 当日计数，`_sync_free_cooldown_streak` 读到这类文件也不数；真的额度限流照旧累计、照旧触发 `FAC_FREE_DAY_TRIP` 降居 | 本文件覆盖 |
| HTTP 402 计费/余额分流 × `scripts/engines/engine-relay.py` `is_billing_fault`：`status == 402` 或正文带 `wallet_required`/`billing_error`/`payment_required`/`insufficient_balance` 记成 `kind: billing`（「付费钱包余额不足或需绑定钱包（HTTP 402），非免费日额度」，`retry_after 0`），不写进额度冷却；`scripts/engines/engine-classify.py` 在 `FAC_CLASSIFY_RC=0` 时，带件数的完工行（`10 passed`、`3 succeeded`、`all tests passed`、`VERIFIED`/`PASS` 回执头或汇报句）出现后，流里再带的 402 判 `other`、不冷却这家；只有不带件数的进度句（`tests passed`）不算完工；状态文件不是 dict（坏 JSON、list）当没给、不抛 Traceback | 本文件覆盖 |
| `scripts/enginefault.py` × 逐行/逐块语义判定（`#250`）：`_clean_fault_text` 用 O(N) 状态机剥掉闭合的 Markdown 围栏、diff 元信息与代码/单测行，Nginx 配置 `try_files /$1 =404;`、代码或单测输出里的 404/401/403/5xx 不再封 24h/401 故障；HTTP 404 响应头阶段逐行消费合法头字段（认 Cloudflare `Report-To`/`NEL`、`Location:`、`X-Cache: PASS`），并承接 Anthropic 多行 pretty JSON 的 `not_found_error` + `"message": "model: ..."`；`_CODE_STATUS_EXPR_RE`/`_AUTH_403_STRONG_RE` 带长度上限，200 KB 日志不再 O(N²) ReDoS；孤立缩进的 JSON 状态行（如 `  "status": 401,`）要有错误对象上下文才算，`client.go:142: HTTP 502` 这类真实报错前缀照旧算；`relay.log` 的 `status=404` 佐证 `stderr.txt` 的强错误头下架，不影响上面这条 402 分流 | 本文件覆盖 |
| 真机多家工人真实额度与长期限流波动 | 替身盖不住；要真机长窗口复验 |

## 怎么到这里

`scripts/health_score.py` 只读账本、不改账：扫当前项目与 `<FAC_HOME>/dispatch/projects` 登记项目的 `cost.jsonl`、`accepts.tsv`，以及 `<FAC_HOME>/cooldown/`、`near-limit/`、`quota/`。滑动窗口缺省 6 小时（`FAC_DYN_WINDOW_S`）；四项因子权重 `throttle 0.30 / fail 0.30 / first_pass 0.25 / quota 0.15`，样本不足时该项中性不扣分，没有样本时各家中性相等。

`effective_cap(engine, base_cap, ...)` 在窗口内高频限流（独立事件 ≥2 次且限流率 ≥25%）时按阶梯收缩（`6→3→2→1`，最低 1；未设静态基础上限给临时保护梯队 `[None, FAC_DYN_THROTTLE_CAP*2, FAC_DYN_THROTTLE_CAP]`，缺省 `[None, 4, 2]`）。尾部突发单独算一份：「最近 8 笔运行起点以来的独立限流数」够多（≥2 笔且尾部限流率 ≥25%）也触发收缩，短时突发不会被长窗口稀释掉。**回弹纯按账本、不看钟点**：锚点（`cost.jsonl` 最后一笔 `fail_kind=quota`、最后一次 `near`、最后一次已到期 `cooldown` 的 `until`）之后的连续成功每 `FAC_DYN_RECOVER_STREAK`（缺省 3）次升一档（`1→2→3→6`）；`post_rows` 里曾达到 `raw_level × recover_streak` 次连续成功就把整轮限流波算恢复完，之后偶发一笔普通 `fail_kind=worker` 不重新缩容；冷却没到期时一档也不赚回（保持收缩上限等它到期），冷却刚到期、到期后 0 笔成功时同样保持收缩上限试跑，不再按「冷却已过」秒弹满。`scripts/placing.py`、`scripts/quota.py`、`scripts/fac`（`fac next` 点名预检、`fac accept` 同家闸）与泵试放共用这一上限和长冷却判断；`scripts/report.py` 与看板显示同一份健康分与 `effective_cap/static_cap`。同一次限流会同时落到 cooldown、near-limit 与 cost 三本账，按同引擎 120 秒窗口取各账本条数最大值算独立事件数。限流事件按具体引擎名归桶与查询（不按家族连坐）：`cooldown/`、`near-limit/`、`cost.jsonl(fail_kind=quota)` 都记在引擎自己名下，`report()` / `effective_cap()` 也只读该引擎自己的桶，同家族兄弟账号不因一家限流被连坐降分或收缩并发上限。

分角色有效率（`role_bucket(角色)`：作者→`author`，审查/验收/走查→`judge`，其余角色无账）：`role_effectiveness(engine, role, ...)` 返回 `{bucket, ok, n, rate, min_samples, min_success, neutral, demote}`，样本 `n < FAC_FREE_MIN_SAMPLES`（缺省 5）时 `neutral=True, demote=False`，`n` 够了但 `ok/n < FAC_FREE_MIN_SUCCESS`（缺省 0.65）才 `demote=True`；`FAC_DYN_PICK=off` 时一律中性。有效尝试的过滤与遛账一致：排除 `rc is None`、`fail_kind in ("stopped","env")`、`rc in (129,130,143)`，以及 `rc == 75 且 fail_kind != "quota"`（没派出去不算一次）；`rc == 75` 且 `fail_kind == "quota"`（中途限流失败）**计入分母且不算成功**。`author` 桶只数 `role == "作者"` 的收工行、`rc == 0` 算成功；`judge` 桶与 `scripts/report.py` 同口径、零双计：`accepts.tsv` 每行算 1 次（第 5/6 列是“环境失败/没结论”不算成功），同项目 `cost.jsonl` 里同一笔验收/走查命中未消费的 `accepts` 行时标记已消费不双计；`审查` 的 `rc == 0` 还要 `reviews.tsv` 判 `YES`/`NO` 才算成功（无 `reviews.tsv` 时回退按 `rc == 0`）。`_engine_row` 的 `role_rates` 把这个桶的 `ok/n/rate` 一起带出来。

额度两条线可配：`quota_thresholds()` 读 `FAC_QUOTA_WARN_PCT`（缺省 85）与 `FAC_QUOTA_STOP_PCT`（缺省 95），非有限浮点、`warn >= stop`、越界一律回退 `(85.0, 95.0)`。**警示线从不硬拦**：`quota_block_line` / `quota_block_reason` 只在 100% 与 `>= stop` 时返回拦截（类别都是 `quota95`），`>= warn` 一律返回 `("", 0, "")`，`priority` 真假都一样；`report_line` 在 `>= warn` 时加一句「警示：额度已用 X%（≥85% 同档降权，未停派）」，`select_engine` 选中一家 `warn <= max_used < stop` 的引擎时向 stderr 追加同一句非阻断提示。降权只发生在同档内：`订阅` 家族代表先挑没过警示线的账号，跨家族 `demote` 变 3 级（`>= warn` 为 2、`>= SUB_DEMOTE_PCT` 为 1、其余 0，先判高的那条线），`免费`/`按量` 档内同样加 `warn_demote`，`FAC_PREFER` 命中的过线账号先让开（别家还在就派别家，只剩它照旧选中不饿死）；同样在动态健康分开启（非 `FAC_DYN_PICK=off`）、非紧急单（`priority=False`）且存在其他可用候选时，若 `FAC_PREFER` 点名引擎健康分落后当前可用最优候选 `>= HEALTH_DEMOTE_DIFF` 且存在健康替代，或在 `FAC_PICK_MODE=efficiency` 下命中当前角色桶 `role_effectiveness()` 降权门槛且存在未降权替代，也会记录让路原因并让给后续候选（`FAC_DYN_PICK=off`、紧急单或无健康替代时照旧兜底选出，绝不空派），软亲和 `tied` 也要求两边 `warn_demote` 相同。`FAC_PICK_MODE=efficiency|cost`（缺省 `efficiency`，只有 `cost` 才改）：efficiency 下免费分 3 桶（有效率差 / 达标小活 / 达标但作者大活或返工）、订阅分 2 桶（健康 / 降级），严格按 `[免费达标, 订阅健康, 免费体量暂留, 订阅降级, 免费有效率差, 按量]` 选，按量永远垫底、订阅全冷时回退免费不烧按量；作者活 `预估：N 行` 超过 `FAC_FREE_MAX_LINES`（缺省 300）或返工（`类型：返工` / `rework` / `# 返工` / `<!-- 以下原任务书 -->` / `rounds >= 1`）时优先升给健康订阅，订阅原作者返工仍保留会话亲和。`cost` 模式退回纯 `[免费, 订阅, 按量]`，只是 85% 一样改成警示不硬拦。免费引擎同一 UTC 日累计限流达到 `FAC_FREE_DAY_TRIP`（缺省 2，非正数/非法值回退 2）时，只在 efficiency 模式下且存在健康订阅（`sub_healthy` 非空）时从 `free_front` 降入 `free_bad` 排在健康订阅之后；无健康订阅、跨 UTC 日或 cost 模式不降级，仍可兜底选出。`quota.write_cooldown` 给收费为免费的引擎写冷却时累加 `$FAC_HOME/free-streak/<eng>` 同一当日计数并记下 `last_until = until`（付费不记）；检查/选人路径（`free_day_tripped`、冷却检查、`select_engine`）还会调 `_sync_free_cooldown_streak` 把 `cooldown/<eng>` 的有效未来 `until` 幂等同步进 `free-streak/<eng>`（3 列 `YYYY-MM-DD <count> <last_until>`，兼容老 2 列；同 `until` 重复读取不双计，跨 UTC 日从 1 重新数），所以 `fac` 直接落盘的冷却也算数。

同角色净耗时平手裁决 `role_speed_tiebreak(engine, role, ...)`：只在 `作者`/`审查`/`验收` 同一角色内部统计近 24 小时 `rc == 0` 样本的净耗时 `max(0, wall_s - queued_s)` 中位数（`{role, n, median_s, neutral, min_samples, window_s, weight, tie_diff}`）；样本 `< 5` 保持中性（`neutral=True`），`FAC_DYN_PICK=off` 一律中性。它不进入四因子主健康分，权重上限 `ROLE_SPEED_WEIGHT=0.10`，只在 `quota.py` 同档平手排序里使用：先按健康分降序锚定，每轮取剩余最高分 `top_s`，只把 `top_s - score < 8` 的候选归入本轮平手带并在带内按净耗时中位数（样本 `>= 5`）做轻权重平手排序，带外 `top_s - score >= 8` 的低分严格排在本带之后、绝不靠速度反超（避免两两比较器非传递）；不跨分角色有效率/首过率桶。

单点场所避让 `place_fault_avoid(engine, host, ...)`：同一 `(engine, host)` 近 6 小时连续出现 `>= 2` 次非额度故障（`fail_kind in ("env","engine_fault","auth","crash")`，与 `scripts/fac:cost_fail_kind` 真实落盘口径一致，成功/额度失败会打断连续），且该引擎在其他场所近 6 小时有 `rc == 0` 正常样本时，返回 `{avoid: True, consecutive, fault_kind, other_ok, ...}`；只标记这一处故障机，不拆分主健康分，也不连坐该引擎在其他健康机器的派工。`scripts/placing.py` 在 `base_context` 里复用同一份已构建的健康快照（`ctx["health_snapshot"]`），对候选场所按 `target_label` 同一 host 口径（`local` → `"local"`、插件类型 → `"<type>:<name>"`、`host`/`shared` → 场所名）避让，`health_score.py` 同时兼容匹配规范化标签与裸名（既有 SSH 场所裸名照旧）：还有别的健康场所可放时剔掉故障机，所有候选都命中时保持原样优雅回退不堵死；近 6 小时避让用独立 `place_rows` 扫描窗（复用 24h 扫盘一次读取），不受 `FAC_DYN_WINDOW_S` 调短影响；`FAC_DYN_PICK=off` 时两项全部中性关闭。

审验角色默认 `FAC_CROSS_FAMILY=prefer`（读法：环境变量 > 项目 `.factory/config` > 本机配置 > `prefer`；`strict`/`严格`/`wait`/`等` 归一为 `strict`，`prefer` 及空串为 `prefer`，其余非空非法值回退 `prefer` 并向 stderr 提示一次、stdout 不污染）：异族立即可用就优先派异族；异族全部暂不可用（短/长冷却、95% 停派、并发满、近限流、试跑锁、放置满等）且未禁同家回退时，0 秒退回作者家族里健康且立即可用的同家独立新会话，note 带 `PREFER_FALLBACK_NOTE`，泵启动该活时传 `FAC_CROSS_FAMILY_FALLBACK=1`，`fac accept` 同家闸放行并记「同家验收」（同家替补跳过并发满与额度停派引擎）。点名审验（任务书写了 `引擎：` 且带非空理由；只写 `引擎：enga` 没写理由与 `pump.parse_brief` 同口径按未点名算，`has_alternative` 的 `pinned_judge` 同口径）按 `#200` 绝不回退作者家（单家族机器除外）；`FAC_CROSS_FAMILY=strict` 保留原等待纪律：只在异族全部长冷却（`cooling`/`quota95` 且剩余 ≥ `FAC_LONG_COOLDOWN_S` 缺省 1800 秒）时临时退回作者家族新会话并带 `LONG_COOLDOWN_NOTE`，短冷却不退、异族恢复立刻切回，`FAC_LONG_COOLDOWN_FALLBACK=off` 或 `no_single_fallback` 禁止回退。同家族切换按具体引擎名排除被点名账号，不整家封杀；只选同收费档、非 `-fast` 的兄弟，额度差 ≥5 个百分点（精确比较）才换；理由含“单账号/只用这个账号/仅此账号”不换；验收有未长冷却异族时只选异族，单家族或异族全长冷却才允许同家姐妹。点名账号过警示线（缺省 85%）但未硬阻断时，均衡只能换去用量严格更低的兄弟：3 账号场景里 `pi2 86.4% / pi 94.8%` 不得反换到 `pi`，相等也不换；反向 `pi 94.8% → pi2 86.4%` 可换，若 `pi 96%` 已硬阻断则照常让开给 `pi2 88%`。点名账号健康且双方都查不到可量化额度时，`balance_family_engine` 不再按近期派工次数切走，`select_engine` 的 `stays_hot` 也在双方同缺 `--quota` 时保留热引擎，让同项目在免费池或无 `--quota` 订阅池上连续吃满 KV 前缀缓存；热引擎一旦忙（`capped`）、刚限流 `near`、冷却、健康分落差 ≥ `HEALTH_DEMOTE_DIFF`、过 `FAC_AFFINITY_TTL` 窗口、`FAC_AFFINITY_TTL<=0` 或额度过警示线（缺省 85%）/领先 ≥5 个百分点，立刻按硬约束让步切走、0 等待。全冷却放宽兜底（`live` 为空）按 `engine_block_line` 的恢复时刻 `until` 只留最早恢复的一批（`until <= earliest + 60` 秒并列宽容，同批仍按免费/订阅/按量原档位与健康分决胜），20 分钟冷却胜过 5 小时/2 天冷却；存在非冷却在役 `capped`/`near` 候选时仍压过任何冷却引擎。

## 怎么操作

照 `../SKILL.md` 的“启动”后，用独立临时项目与 `FAC_HOME` 直接测模块行为：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
ROOT_T="$VF_PROJECT/_tmp/hs-proj"; HOME_T="$VF_PROJECT/_tmp/hs-home"
rm -rf "$ROOT_T" "$HOME_T"; mkdir -p "$ROOT_T/_tmp/factory" "$HOME_T/cooldown" "$HOME_T/near-limit"
FAC_HOME="$HOME_T" python3 - "$FACTORY_ROOT" "$ROOT_T" "$HOME_T" > "$VF_EV/hs.txt" 2>&1 <<'PY'
import json, os, sys, time
H, root, home = sys.argv[1:4]
sys.path.insert(0, os.path.join(H, "scripts"))
import health_score
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = os.path.join(root, "_tmp", "factory", "cost.jsonl")
def add(rc, n, t0, fk=""):
    with open(cost, "a", encoding="utf-8") as f:
        for i in range(n):
            d = {"t": iso(t0 + i), "job": "j%d-%d" % (int(t0), i), "engine": "devin", "role": "作者", "rc": rc, "br": "b-%d-%d" % (int(t0), i)}
            if fk: d["fail_kind"] = fk
            f.write(json.dumps(d) + "\n")
add(1, 2, now - 300, "quota")
print("cap1", health_score.effective_cap("devin", 6, root=root, now=now))
add(1, 2, now - 250, "quota")
print("cap2", health_score.effective_cap("devin", 6, root=root, now=now))
add(1, 2, now - 200, "quota")
print("cap3", health_score.effective_cap("devin", 6, root=root, now=now))
add(0, 20, now - 100)
print("rebound", health_score.effective_cap("devin", 6, root=root, now=now))
os.environ["FAC_DYN_PICK"] = "off"
print("off", health_score.effective_cap("devin", 6, root=root, now=now))
os.environ.pop("FAC_DYN_PICK", None)
# 同一次限流三账本只算 1 次（cooldown/near-limit/cost 同窗）
r2 = os.path.join(root, "tri"); os.makedirs(os.path.join(r2, "_tmp", "factory"))
with open(os.path.join(r2, "_tmp", "factory", "cost.jsonl"), "w", encoding="utf-8") as f:
    f.write(json.dumps({"t": iso(now - 5), "job": "q1", "engine": "h1", "role": "作者", "rc": 75, "fail_kind": "quota", "br": "qb"}) + "\n")
open(os.path.join(home, "near-limit", "h1"), "w").write("%d 最近限流\n" % int(now - 4))
open(os.path.join(home, "cooldown", "h1"), "w").write("%d 额度用完\n" % int(now + 1800))
r = health_score.report(root=r2, engines=["h1"], now=now)["h1"]
print("dedup", r["throttle_count"], health_score.effective_cap("h1", 6, root=r2, now=now), r["factors"]["throttle"]["neutral"])
PY
grep -q '^cap1 3' "$VF_EV/hs.txt"
grep -q '^cap2 2' "$VF_EV/hs.txt"
grep -q '^cap3 1' "$VF_EV/hs.txt"
grep -q '^rebound 6' "$VF_EV/hs.txt"
grep -q '^off 6' "$VF_EV/hs.txt"
grep -q '^dedup 1 6 True' "$VF_EV/hs.txt"
# strict：异族长冷却退回同家新会话，短冷却不退
H2="$VF_PROJECT/_tmp/hs-home2"; mkdir -p "$H2/cooldown"
FAC_HOME="$H2" FAC_ENGINES='ja jb jc' FAC_CROSS_FAMILY=strict python3 - "$FACTORY_ROOT" "$ROOT_T" "$H2" > "$VF_EV/hs-fb.txt" 2>&1 <<'PY'
import os, sys, time
H, root, home = sys.argv[1:4]
sys.path.insert(0, os.path.join(H, "scripts"))
import quota
now = time.time()
def cool(names, sec):
    for n in names:
        open(os.path.join(home, "cooldown", n), "w").write("%d 额度用完\n" % int(now + sec))
cool(["jb", "jc"], 3600)
r = quota.select_engine(root, "验收", authors=["ja"])
print("long", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
cool(["jb", "jc"], 300)
r = quota.select_engine(root, "验收", authors=["ja"])
print("short", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
PY
grep -q '^long ja True' "$VF_EV/hs-fb.txt"
grep -q '^short  False' "$VF_EV/hs-fb.txt"
# 默认 prefer：短冷却 300s 也 0 秒退回同家并带 PREFER_FALLBACK_NOTE
FAC_HOME="$H2" FAC_ENGINES='ja jb jc' python3 - "$FACTORY_ROOT" "$ROOT_T" "$H2" >> "$VF_EV/hs-fb.txt" 2>&1 <<'PY'
import os, sys
H, root, home = sys.argv[1:4]
sys.path.insert(0, os.path.join(H, "scripts"))
import quota
r = quota.select_engine(root, "验收", authors=["ja"])
print("prefer_short", r.get("engine"), quota.PREFER_FALLBACK_NOTE in (r.get("note") or ""))
PY
grep -q '^prefer_short ja True' "$VF_EV/hs-fb.txt"
# 同家族多账号：fam1 冷却时作者活可切到同家独立额度的 fam2
mkdir -p "$HOME_T/engines"
for e in fam1 fam2; do printf '#!/usr/bin/env bash\n# 同一家：famA\nexit 0\n' > "$HOME_T/engines/$e"; chmod +x "$HOME_T/engines/$e"; done
echo "$(( $(date +%s) + 900 )) 额度用完" > "$HOME_T/cooldown/fam1"
alt="$(FAC_HOME="$HOME_T" FAC_ENGINES='fam1 fam2' python3 "$FACTORY_ROOT/scripts/quota.py" alt --root "$ROOT_T" --role 作者 --engine fam1 2>/dev/null)"
[ "$alt" = fam2 ]
```

全量回归在 `./fac selfcheck --only pick`（动态评分、并发收缩、长冷却回退、兄弟切换、三账去重、动态并发全路径；含 `pi2 86.4%` 不反换 `pi 94.8%`、反向低用量可切换、按具体引擎名隔离限流、无额度保缓存与硬约束让步、全冷却最早恢复；`#13c`/`#27`/`#42` 覆盖 85% 只警示降权与可配阈值回退，`#43` 覆盖 `FAC_PICK_MODE` 与分角色有效率、体量/返工路由，`#16`/`#44` 覆盖尾部突发与阶梯回弹，`#45` 覆盖新增机器级配置键，`#46`–`#48` 覆盖 `FAC_PREFER` 动态健康分/分角色有效率守卫与兜底保护，`#52` 覆盖点名审验与裸 `引擎：` 未点名同口径，`#53`/`#54` 覆盖免费日累计降级与非法 `FAC_CROSS_FAMILY` 告警，`#55` 覆盖其他免费引擎落盘冷却同步，`#56` 覆盖同角色净耗时平手裁决（含 3 家同档传递性）与单点场所避让（真实 `env/engine_fault`、自命名 local/插件 `target_label` 避让、SSH 裸名、6h 独立窗口））和 `--only cli_health`（`schema: 2` 接入健康分/有效并发），同项目软亲和与效率回归在 `--only eff_cache`；非额度冷却不计入免费当日限流在 `--only pick`，`#250` `enginefault.py` 逐行判定的正反向与 200 KB 性能回归在 `--only pstep`，`engine-classify.py` 的 `rc=0` 完工行保护在 `--only engines`。

## 容易看错的地方

- 同角色净耗时只在同角色、健康分差 `< 8` 时做同档平手裁决，样本 `< 5` 中性，绝不进主健康分或压过验收首过率/分角色有效率；健康分差 `>= 8` 时速度再快也不能反超，同档排序用锚定高分带保证严格传递性（3 家同档时低分引擎绝不插到高分前面）。单点场所避让只看 `(engine, host)` 近 6h 连续 `env/engine_fault/auth/crash`，该引擎在其他场所正常才避让这一处，不连坐其他健康机器；host 按 `target_label` 口径并兼容裸名，6h 窗口独立于 `FAC_DYN_WINDOW_S`；所有候选都命中时照旧选一处，绝不堵死。`FAC_DYN_PICK=off` 两项都完全中性关闭。
- `FAC_DYN_PICK=off` 要所有入口一致：`effective_cap`、`report()`、`detail()`、`health_score.py` CLI、`quota`/`placing` 都返回原 `base_cap` 且 `throttled=False`，别只关一处；分角色有效率也一律中性（`demote=False`、`n=0`，免费池不再按账本沉底），小活与新活仍按原收费档顺序（免费先）；体量/返工路由只看任务书头部（`预估：`/`类型：返工`），不受 `FAC_DYN_PICK` 影响，要整条退回纯成本排序用 `FAC_PICK_MODE=cost`。`HEALTH_DEMOTE_DIFF` 常量由 `health_score` 一处定义，`quota` 共用而不是另写一份。
- 动态上限永远不超过静态基础上限（`min(static_cap, effective_cap)`）；未设静态上限又高频限流时才会出现临时保护上限 2，可用 `FAC_DYN_THROTTLE_CAP` 调。
- 同一次限流的三个账本按同引擎 120 秒窗口取各账本最大值合并为 1 次，不是把三账相加；同一账本里的两条真实记录仍算 2 次；限流事件按具体引擎名隔离，同家族独立账号不连坐、`effective_cap` 各算各的。
- `rc=75/129/130/143`（没派出去、用户主动停）不算真失败；样本不足（限流事件 <2 或首过样本 <3）该项中性不扣分。回弹只看账本上锚点之后的连续成功（每 `FAC_DYN_RECOVER_STREAK` 次升一档），冷却已过但到期后 0 笔成功时**保持收缩上限试跑、不秒弹满**；整轮限流波按 `raw_level × recover_streak` 次连续成功算恢复完，之后偶发普通失败不重新缩容。
- 分角色有效率里 `rc=75` 但不带 `fail_kind=quota` 的算没派出去、不进分母；带 `fail_kind=quota` 的中途限流**进分母且不算成功**。冷启动（`n < FAC_FREE_MIN_SAMPLES` 缺省 5）不降权，别把只跑过两三次的新免费家打成劣者。
- 85% 只是警示线：`quota_block_line` 到 `>= stop`（缺省 95）才拦，`>= warn` 一律放行，连标了优先/最前也不变；拦截类别仍是 `quota95`，下游 `pinned_wait`/`long-cooled`/patrol 一处都不用改。
- 异族回退默认按 `FAC_CROSS_FAMILY=prefer`：审验角色只要没有异族立即可用（短/长冷却、95% 停派、并发满、近限流、试跑锁、放置满）就 0 秒退回健康同家并带 `PREFER_FALLBACK_NOTE` / `FAC_CROSS_FAMILY_FALLBACK=1`，异族恢复立刻优先异族；点名审验按 `#200` 绝不回退作者家（单家族机器除外），高风险合并仍需用户原话红线。`FAC_CROSS_FAMILY=strict` 才回到旧纪律——仅异族全长冷却（≥ `FAC_LONG_COOLDOWN_S`，或 95% 停派且重置还那么久）才退回同家并带 `LONG_COOLDOWN_NOTE`，短冷却不退；`FAC_LONG_COOLDOWN_FALLBACK=off`、`no_single_fallback` 与 `FAC_CROSS_FAMILY=strict` 下短冷却都禁止回退，`fac accept` 要读同一口径（`quota.py long-cooled` / `cross-family-mode`）。
- 同家族兄弟切换只按具体引擎名排除，不能整家封杀；只切同收费档、非 `-fast` 兄弟，额度差 ≥5 个百分点，理由含“单账号/只用这个账号/仅此账号”不换；验收有未长冷却异族时只选异族。过警示线（缺省 85%）未硬阻断时还要防反换：只能去用量严格更低的账号，相等/更高都留原账号；硬阻断（如 ≥95% 停派）不受这个限制。双方都查不到 `--quota` 时点名健康账号不切走、热引擎续留保 KV 前缀缓存，但忙/限流/冷却/不健康/过期/关亲和仍立刻让步；全冷却兜底只选最早恢复的那批（60 秒并列宽容），在役 `capped`/`near` 优先于任何冷却引擎。
- `opencode` 免费额度耗尽且无明确恢复时刻时按 UTC 当日连续耗尽次数阶梯冷却：缺省 `1h→3h→6h`（`FAC_OPENCODE_FREE_BACKOFF_S` 可配，次数超出阶梯长度按最后一档），原因写“UTC 当日第几次、几小时后重试”；跨 UTC 日从 1h 重新数，任一件跑通**不清零**当日累计（只另写 `$FAC_HOME/free-streak/<eng>.ok` 首试通过标记），显式恢复时刻优先于阶梯；`quota.write_cooldown` 写免费引擎时也累加同一当日计数并记 `last_until`，供 `free_day_tripped()` 判断当日是否用坏；`quota.py` 的 `_sync_free_cooldown_streak()` 在检查/选人时把 `cooldown/<eng>` 的有效未来 `until` 幂等同步进 `free-streak/<eng>`（3 列 `YYYY-MM-DD <count> <last_until>`，兼容老 2 列；同 `until` 不双计）。计数是全机共用一份：`FAC_FREE_STREAK_FILE` 优先，否则 `$FAC_HOME/free-streak/<eng>`（`eng` 取 `FAC_ENGINE` 的安全 basename，`opencode-ember` 等包装引擎各记各的，非法值退回 `opencode`；`free-streak/` 目录下，读改写用 flock 串起来，跨不同 outdir 累计）——**不放 `cooldown/`**：那里的文件名就是工人名，放进去会被当成一台叫 `opencode.free-streak` 的幽灵工人；`is_cooldown_file()` 统一排除 `*.free-streak`、`*.solo-trial`、隐藏文件、`*.tmp`/`*.log`/`recovered.log`，`quota.py`/`dispatch.py`/`report.py`/`board.py` 扫这个目录都走它。
- 额度期间定时重探异家恢复（`quota_wait`）：等某家恢复时每 `FAC_QUOTA_ALT_CHECK_S`（缺省 60 秒）探一次别家，有别家能接就交回泵换人（`exit 75`，零惩罚改派）；点名「只有那家能做」（`quota_only_that`）时不切；`quota_switch<=1` 防乒乓；退 75 交回泵后验收不记 `INCONCLUSIVE`。
- 免费引擎（无实时 `--quota` 窗口）解冻后的首件单飞：`claim_free_solo()` 在选人返回引擎前同步原子占位——`cooldown/<引擎>.solo-trial` 记 `{thawed, claimed_at, ttl, job}`，检查与写入在同一把 flock（`.solo-trial.lock`）里做完。**解冻后过多久才来首件都算首试，一律当场占位**（迟到 10 分钟后 4 件并发到达也只放 1 件进免费家，其余 `claim_free_solo` 返回 False 改派别家）；TTL（`FAC_FREE_SOLO_TTL_S` 缺省 180 秒）只管一份占位最长占多久，不限制“解冻后多久内来的才算首件”。首件成功、换了新解冻点（新冷却）或超 TTL 都当场清掉旧占位。回归在 `./fac selfcheck --only pick`（2d 系列）与 `--only engine`（阶梯退避）。
