# health_score：动态健康评分与自适应并发

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `scripts/health_score.py` × 滑窗四因子评分（限流、真失败、验收首过/返工、额度）与 `effective_cap` 阶梯收缩/回弹 | 本文件覆盖 |
| 总开关 `FAC_DYN_PICK=off` × 所有入口退回静态顺序与 `base_cap`、`throttled=False` | 本文件覆盖 |
| 同一次限流 × `cooldown/`、`near-limit/`、`cost.jsonl(fail_kind=quota)` 三账本按 120 秒窗口去重；按具体引擎名归桶隔离（同家族独立账号不连坐，`effective_cap` 同口径） | 本文件覆盖 |
| 异族长冷却（≥30 分钟或 95% 且重置还久）× 审验临时退回同家新会话，短冷却/恢复切回，开关可关 | 本文件覆盖 |
| 同家族多账号独立额度 × `has_alternative` / `balance_family_engine` 兄弟切换（同收费档、非 `-fast`、差 ≥5 点、单账号理由不换；过 85% 未硬阻断时只准切向用量严格更低的兄弟，3 账号相等/更高不反换，硬阻断兜底仍可让开；双方无 `--quota` 且点名健康时保留原点名/热引擎吃满 KV 前缀缓存） | 本文件覆盖 |
| 全冷却放宽兜底 × 按 `engine_block_line` 返回的 `until` 选最早恢复那批（60 秒并列宽容仍按原档位，在役 `capped`/`near` 候选仍优先于任何冷却引擎） | 本文件覆盖 |
| 动态并发全路径 × `fac plan`、`fac next --job`、泵试放与点名预检统一 `min(static_cap, effective_cap)` | 本文件覆盖 |
| 真机多家工人真实额度与长期限流波动 | 替身盖不住；要真机长窗口复验 |

## 怎么到这里

`scripts/health_score.py` 只读账本、不改账：扫当前项目与 `<FAC_HOME>/dispatch/projects` 登记项目的 `cost.jsonl`、`accepts.tsv`，以及 `<FAC_HOME>/cooldown/`、`near-limit/`、`quota/`。滑动窗口缺省 6 小时（`FAC_DYN_WINDOW_S`）；四项因子权重 `throttle 0.30 / fail 0.30 / first_pass 0.25 / quota 0.15`，样本不足时该项中性不扣分，没有样本时各家中性相等。

`effective_cap(engine, base_cap, ...)` 在窗口内高频限流（独立事件 ≥2 次且限流率 ≥25%）时按阶梯收缩（`6→3→2→1`，最低 1；未设静态基础上限给临时保护上限 `FAC_DYN_THROTTLE_CAP` 缺省 2），连续 3 次成功且限流率退回阈值以下、或冷却已过且无新限流后回弹到 `base_cap`。`scripts/placing.py`、`scripts/quota.py`、`scripts/fac`（`fac next` 点名预检、`fac accept` 同家闸）与泵试放共用这一上限和长冷却判断；`scripts/report.py` 与看板显示同一份健康分与 `effective_cap/static_cap`。同一次限流会同时落到 cooldown、near-limit 与 cost 三本账，按同引擎 120 秒窗口取各账本条数最大值算独立事件数。限流事件按具体引擎名归桶与查询（不按家族连坐）：`cooldown/`、`near-limit/`、`cost.jsonl(fail_kind=quota)` 都记在引擎自己名下，`report()` / `effective_cap()` 也只读该引擎自己的桶，同家族兄弟账号不因一家限流被连坐降分或收缩并发上限。

审验角色在异族全部长冷却（`cooling`/`quota95` 且剩余 ≥ `FAC_LONG_COOLDOWN_S` 缺省 1800 秒）时临时退回作者家族新会话并在 note 注明；短冷却不退，异族恢复立刻切回；`FAC_LONG_COOLDOWN_FALLBACK=off` 或 `no_single_fallback` 禁止回退。同家族切换按具体引擎名排除被点名账号，不整家封杀；只选同收费档、非 `-fast` 的兄弟，额度差 ≥5 个百分点（精确比较）才换；理由含“单账号/只用这个账号/仅此账号”不换；验收有未长冷却异族时只选异族，单家族或异族全长冷却才允许同家姐妹。点名账号过 85% 但未硬阻断时，均衡只能换去用量严格更低的兄弟：3 账号场景里 `pi2 86.4% / pi 94.8%` 不得反换到 `pi`，相等也不换；反向 `pi 94.8% → pi2 86.4%` 可换，若 `pi 96%` 已硬阻断则照常让开给 `pi2 88%`。点名账号健康且双方都查不到可量化额度时，`balance_family_engine` 不再按近期派工次数切走，`select_engine` 的 `stays_hot` 也在双方同缺 `--quota` 时保留热引擎，让同项目在免费池或无 `--quota` 订阅池上连续吃满 KV 前缀缓存；热引擎一旦忙（`capped`）、刚限流 `near`、冷却、健康分落差 ≥ `HEALTH_DEMOTE_DIFF`、过 `FAC_AFFINITY_TTL` 窗口、`FAC_AFFINITY_TTL<=0` 或额度超 85%/领先 ≥5 个百分点，立刻按硬约束让步切走、0 等待。全冷却放宽兜底（`live` 为空）按 `engine_block_line` 的恢复时刻 `until` 只留最早恢复的一批（`until <= earliest + 60` 秒并列宽容，同批仍按免费/订阅/按量原档位与健康分决胜），20 分钟冷却胜过 5 小时/2 天冷却；存在非冷却在役 `capped`/`near` 候选时仍压过任何冷却引擎。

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
# 异族长冷却退回同家新会话，短冷却不退
H2="$VF_PROJECT/_tmp/hs-home2"; mkdir -p "$H2/cooldown"
FAC_HOME="$H2" FAC_ENGINES='ja jb jc' python3 - "$FACTORY_ROOT" "$ROOT_T" "$H2" > "$VF_EV/hs-fb.txt" 2>&1 <<'PY'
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
grep -q '^short jb False' "$VF_EV/hs-fb.txt"
# 同家族多账号：fam1 冷却时作者活可切到同家独立额度的 fam2
mkdir -p "$HOME_T/engines"
for e in fam1 fam2; do printf '#!/usr/bin/env bash\n# 同一家：famA\nexit 0\n' > "$HOME_T/engines/$e"; chmod +x "$HOME_T/engines/$e"; done
echo "$(( $(date +%s) + 900 )) 额度用完" > "$HOME_T/cooldown/fam1"
alt="$(FAC_HOME="$HOME_T" FAC_ENGINES='fam1 fam2' python3 "$FACTORY_ROOT/scripts/quota.py" alt --root "$ROOT_T" --role 作者 --engine fam1 2>/dev/null)"
[ "$alt" = fam2 ]
```

全量回归在 `./fac selfcheck --only pick`（动态评分、并发收缩、长冷却回退、兄弟切换、三账去重、动态并发全路径；含 `pi2 86.4%` 不反换 `pi 94.8%`、反向低用量可切换、按具体引擎名隔离限流、无额度保缓存与硬约束让步、全冷却最早恢复）和 `--only cli_health`（`schema: 2` 接入健康分/有效并发），同项目软亲和与效率回归在 `--only eff_cache`。

## 容易看错的地方

- `FAC_DYN_PICK=off` 要所有入口一致：`effective_cap`、`report()`、`detail()`、`health_score.py` CLI、`quota`/`placing` 都返回原 `base_cap` 且 `throttled=False`，别只关一处；`HEALTH_DEMOTE_DIFF` 常量由 `health_score` 一处定义，`quota` 共用而不是另写一份。
- 动态上限永远不超过静态基础上限（`min(static_cap, effective_cap)`）；未设静态上限又高频限流时才会出现临时保护上限 2，可用 `FAC_DYN_THROTTLE_CAP` 调。
- 同一次限流的三个账本按同引擎 120 秒窗口取各账本最大值合并为 1 次，不是把三账相加；同一账本里的两条真实记录仍算 2 次；限流事件按具体引擎名隔离，同家族独立账号不连坐、`effective_cap` 各算各的。
- `rc=75/129/130/143`（没派出去、用户主动停）不算真失败；样本不足（限流事件 <2 或首过样本 <3）该项中性不扣分，恢复要看连续成功 3 次或冷却已过且无新限流。
- 异族回退只在审验角色且异族全部处于长冷却（≥ `FAC_LONG_COOLDOWN_S`，或 95% 停派且重置还那么久）时发生；短冷却不退，异族恢复立刻切回；`FAC_LONG_COOLDOWN_FALLBACK=off` 和 `no_single_fallback` 都禁止，`fac accept` 要读同一口径（`quota.py long-cooled`）。
- 同家族兄弟切换只按具体引擎名排除，不能整家封杀；只切同收费档、非 `-fast` 兄弟，额度差 ≥5 个百分点，理由含“单账号/只用这个账号/仅此账号”不换；验收有未长冷却异族时只选异族。过 85% 未硬阻断时还要防反换：只能去用量严格更低的账号，相等/更高都留原账号；硬阻断（如 ≥95% 停派）不受这个限制。双方都查不到 `--quota` 时点名健康账号不切走、热引擎续留保 KV 前缀缓存，但忙/限流/冷却/不健康/过期/关亲和仍立刻让步；全冷却兜底只选最早恢复的那批（60 秒并列宽容），在役 `capped`/`near` 优先于任何冷却引擎。
