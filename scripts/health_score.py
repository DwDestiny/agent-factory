#!/usr/bin/env python3
"""工人动态健康评分与自适应并发（0.12.0-beta.5 轨道 2）。

只看账本，不改账、不派活：
  - 样本来源：当前项目和 <FAC_HOME>/dispatch/projects 登记的项目下 _tmp/factory/cost.jsonl、
    _tmp/factory/accepts.tsv，以及 <FAC_HOME>/cooldown/、<FAC_HOME>/near-limit/、<FAC_HOME>/quota/。
  - 滑动窗口缺省近 6 小时（FAC_DYN_WINDOW_S=21600）。
  - 4 项因子：限流频次、真失败率、作为作者的首次验收通过率（兼算返工率）、额度余量；
    样本不足时中性不罚分，没有样本时所有引擎中性相等（既有静态顺序不变）。
  - 限流事件按引擎名归桶、按引擎名查询（不按家族连坐）：同家族两家独立引擎各算各的。
  - 自适应并发上限 effective_cap(engine, base_cap, ...)：窗口内高频限流时按阶梯收缩
    （6 -> 3 -> 2 -> 1，最低保留 1），未设基础上限的给临时保护上限（FAC_DYN_THROTTLE_CAP 缺省 2）；
    恢复稳定后回弹到原 base_cap。
  - 总开关 FAC_DYN_PICK=off：effective_cap、report/CLI 的 effective_cap 都原样等于 base_cap，
    throttled=False，不做收缩也不改排序。
  - 同角色净耗时平手裁决 role_speed_tiebreak：只看同一角色近 24h 的 rc==0 样本，按
    max(0, wall_s - queued_s) 取中位数；样本 <5 中性，仅作健康分差 <8 时的同档平手裁决（权重 <=0.10），
    不进入主健康分，也绝不压过首过率与分角色有效率。
  - 单点场所避让 place_fault_avoid：同一 (engine, host) 近 6h 连续 >=2 次 env/engine_fault/auth/crash
    故障且该引擎在其他场所正常时，只标记避让这个场所，不拆分主健康分、不连坐该引擎在其他健康机器的派工；
    独立 6h 扫描窗，不受 FAC_DYN_WINDOW_S 调短影响；host 兼容 target_label（local / type:name）与裸名。
"""
import datetime
import json
import math
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
try:
    import places  # noqa: E402
except ImportError:   # pragma: no cover
    places = None
try:
    import placing  # noqa: E402
except ImportError:   # pragma: no cover
    placing = None

DEFAULT_WINDOW_S = 21600.0      # 近 6 小时
DEFAULT_THROTTLE_CAP = 2        # 未设基础上限、窗口内高频限流时的临时保护上限
DEFAULT_FREE_WINDOW_S = 86400.0 # 分角色有效率看近 24 小时
DEFAULT_FREE_MIN_SAMPLES = 5    # 少于 5 笔样本不按有效率降权（冷启动不吃罚）
DEFAULT_FREE_MIN_SUCCESS = 0.65 # 有效率低于 65% 才降权
TAIL_RUNS = 8                   # 尾部突发：只看最近这么几笔运行
HEALTH_DEMOTE_DIFF = 15.0       # 健康分差到这个数，选人时明显的劣者排到后面
THROTTLE_MIN_COUNT = 2          # 窗口内限流至少这么多次
THROTTLE_RATE = 0.25            # 且限流率至少这么高
RECOVER_STREAK = 3              # 最近连续成功这么多次且限流率退回阈值以下，算恢复
THROTTLE_DEDUP_S = 120.0        # 同一次限流会同时写 cooldown/、near-limit/、cost.jsonl(fail_kind=quota)：相近时间窗合并成 1 次独立事件
IGNORE_RC = (75, 129, 130, 143) # 没派出去（75）、用户主动停（129/130/143）：不算真失败
WEIGHTS = {"throttle": 0.30, "fail": 0.30, "first_pass": 0.25, "quota": 0.15}
ROLE_SPEED_WINDOW_S = 86400.0    # 同角色净耗时看近 24 小时
ROLE_SPEED_MIN_SAMPLES = 5       # 少于 5 笔样本保持中性
ROLE_SPEED_TIE_DIFF = 8.0        # 健康分差 <8 才用速度平手裁决
ROLE_SPEED_WEIGHT = 0.10         # 速度因子权重上限（只做平手裁决，不压过首过率/分角色有效率）
PLACE_FAULT_WINDOW_S = 21600.0   # 单点场所避让看近 6 小时
PLACE_FAULT_KINDS = ("env", "engine_fault", "auth", "crash")
PLACE_FAULT_MIN_CONSECUTIVE = 2
OFF_VALUES = ("off", "0", "false", "no", "关", "关掉")


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def _cfg(key):
    v = os.environ.get(key)
    if v is not None and str(v).strip() != "":
        return str(v).strip()
    try:
        with open(os.path.join(fac_home(), "config"), encoding="utf-8") as f:
            for line in f:
                k, sep, val = line.rstrip("\n").partition("=")
                if sep and k.strip() == key:
                    return val.strip()
    except OSError:
        pass
    return ""


def enabled():
    """FAC_DYN_PICK=off 一键退回静态顺序和固定并发上限。"""
    return _cfg("FAC_DYN_PICK").strip().lower() not in OFF_VALUES


def window_s():
    raw = _cfg("FAC_DYN_WINDOW_S")
    try:
        x = float(raw)
    except (TypeError, ValueError):
        return DEFAULT_WINDOW_S
    if not math.isfinite(x) or x <= 0:
        return DEFAULT_WINDOW_S
    return x


def free_window_s():
    """FAC_FREE_WINDOW_S：分角色近期有效率看多久的账（缺省 24 小时）；非法值退回默认。"""
    raw = _cfg("FAC_FREE_WINDOW_S")
    try:
        x = float(raw)
    except (TypeError, ValueError):
        return DEFAULT_FREE_WINDOW_S
    if not math.isfinite(x) or x <= 0:
        return DEFAULT_FREE_WINDOW_S
    return x


def free_min_samples():
    """FAC_FREE_MIN_SAMPLES：少于这么多样本不降权（缺省 5）；非法值退回默认。"""
    raw = _cfg("FAC_FREE_MIN_SAMPLES")
    try:
        x = int(float(raw))
    except (TypeError, ValueError):
        return DEFAULT_FREE_MIN_SAMPLES
    return x if x >= 1 else DEFAULT_FREE_MIN_SAMPLES


def free_min_success():
    """FAC_FREE_MIN_SUCCESS：分角色有效率低于它就降权（缺省 0.65）；非法值退回默认。"""
    raw = _cfg("FAC_FREE_MIN_SUCCESS")
    try:
        x = float(raw)
    except (TypeError, ValueError):
        return DEFAULT_FREE_MIN_SUCCESS
    if not math.isfinite(x) or x <= 0 or x > 1.0:
        return DEFAULT_FREE_MIN_SUCCESS
    return x


def recover_streak():
    """FAC_DYN_RECOVER_STREAK：冷却到期后每连续成功这么多次升一档（缺省 RECOVER_STREAK=3）。"""
    raw = _cfg("FAC_DYN_RECOVER_STREAK")
    try:
        x = int(float(raw))
    except (TypeError, ValueError):
        return RECOVER_STREAK
    return x if x >= 1 else RECOVER_STREAK


def role_bucket(role):
    """角色归哪个有效率桶：作者写代码，审查/验收/走查都是判定别人的话。其余角色没有账，返回空串。"""
    r = str(role or "").strip()
    if r == "作者":
        return "author"
    if r in ("审查", "验收", "走查"):
        return "judge"
    return ""


def throttle_cap():
    raw = _cfg("FAC_DYN_THROTTLE_CAP")
    try:
        x = int(float(raw))
    except (TypeError, ValueError):
        return DEFAULT_THROTTLE_CAP
    return x if x >= 1 else DEFAULT_THROTTLE_CAP


def _family(engine):
    if places is not None and engine:
        try:
            return places.family(engine) or engine
        except Exception:
            pass
    return engine or ""


def _num(v):
    if isinstance(v, bool):
        return None
    try:
        x = float(v)
    except (TypeError, ValueError):
        return None
    return x if math.isfinite(x) else None


def _rc(v):
    x = _num(v)
    if x is None:
        return None
    return int(x)


def _epoch(v):
    """ISO 时间串或纪秒 -> 纪秒；认不出返回 None。"""
    if isinstance(v, bool) or v is None:
        return None
    if isinstance(v, (int, float)):
        x = float(v)
        return x if math.isfinite(x) and x > 0 else None
    s = str(v).strip()
    if not s:
        return None
    try:
        x = float(s)
        if math.isfinite(x) and x > 0:
            return x
    except ValueError:
        pass
    ss = s[:-1] + "+00:00" if s.endswith(("Z", "z")) else s
    try:
        d = datetime.datetime.fromisoformat(ss)
    except ValueError:
        return None
    if d.tzinfo is None:
        return d.timestamp()
    return d.timestamp()


def _project_roots(root):
    roots = []

    def add(p):
        if not p:
            return
        try:
            r = os.path.realpath(os.path.abspath(os.path.expanduser(str(p))))
        except OSError:
            return
        if os.path.isdir(r) and r not in roots:
            roots.append(r)

    add(root if root not in (None, "") else os.getcwd())
    try:
        with open(os.path.join(fac_home(), "dispatch", "projects"), encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#"):
                    add(line)
    except OSError:
        pass
    return roots


def _scan_cost(path, since, now, rows_out, branch_authors):
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        return
    seq = 0
    for line in lines:
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if not isinstance(d, dict) or d.get("ph", "end") != "end":
            continue
        seq += 1   # 单调序号：同一时刻的几笔按文件顺序分先后（阶梯恢复要按“锚点之后”严格切开）
        t = _epoch(d.get("t", d.get("ts")))
        if t is None or t > now + 60:
            continue
        eng = str(d.get("engine") or "").strip()
        if not eng:
            continue
        row = {"ts": t, "engine": eng, "role": str(d.get("role") or ""), "rc": _rc(d.get("rc")),
               "br": str(d.get("br") or ""), "job": str(d.get("job") or ""), "fail_kind": str(d.get("fail_kind") or ""),
               "seq": seq, "round": str(d.get("round") or ""),
               "wall_s": _num(d.get("wall_s")), "queued_s": _num(d.get("queued_s")),
               "host": str(d.get("host") or d.get("place") or "").strip()}
        if row["role"] == "作者":
            keys = []
            if row["br"]:
                keys.append(row["br"])
            if row["job"]:
                keys.append(row["job"])
                keys.append("factory-" + row["job"])
            for k in keys:
                prev = branch_authors.get(k)
                if prev is None or t >= prev[0]:
                    branch_authors[k] = (t, eng)
        if t < since:
            continue
        rows_out.append(row)


def _scan_accepts(path, since, now, accepts):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return
    for line in lines:
        if not line.strip():
            continue
        cols = line.rstrip("\n").split("\t")
        if len(cols) < 5:
            continue
        t = _epoch(cols[0])
        if t is None or t < since or t > now + 60:
            continue
        branch = cols[2].strip()
        if not branch:
            continue
        accepts.append({"ts": t, "branch": branch, "verdict": cols[4].strip(),
                        "env": cols[5].strip() if len(cols) > 5 else "",
                        "engine": cols[3].strip() if len(cols) > 3 else "",
                        "job": cols[6].strip() if len(cols) > 6 else ""})


def _scan_reviews(path, now):
    """reviews.tsv：分支、时刻、活、判定、patch-id、commit、轮次令牌（老记录没有轮次）。只读有用的几列。"""
    out = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return out
    for line in lines:
        if not line.strip():
            continue
        cols = line.rstrip("\n").split("\t")
        if len(cols) < 4:
            continue
        t = _epoch(cols[1])
        if t is None or t > now + 60:
            continue
        out.append({"ts": t, "job": cols[2].strip(), "verdict": cols[3].strip(),
                    "round": cols[6].strip() if len(cols) > 6 else ""})
    return out


def _valid_attempt(row):
    """分角色有效率的有效尝试：没派出去（非限流的 75）、用户主动停、环境失败都不算一次。
    rc=75 但 fail_kind=quota（中途限流失败）照算一次尝试、且不算成功——限流就是真发生了的不顺。"""
    rc = row.get("rc")
    if rc is None:
        return False
    fk = str(row.get("fail_kind") or "")
    if fk in ("stopped", "env"):
        return False
    if rc in (129, 130, 143):
        return False
    if rc == 75 and fk != "quota":
        return False
    return True


def _bump(buckets, engine, ok):
    pair = buckets.setdefault(engine, [0, 0])
    pair[1] += 1
    if ok:
        pair[0] += 1


def _scan_judge(fd, role_since, now, cost_rows, buckets):
    """分角色有效率里的审验桶（审查/验收/走查合一）：和 scripts/report.py 同口径、零双计。
    accepts.tsv 的每一行是验收人真给过的一个判定，先各算 1 次；cost.jsonl 里同一笔验收/走查再遇到就标记已消费，
    不因为“验收人写了一行收工账”把一个样本数成两个。审查按 reviews.tsv 的 YES/NO 认。"""
    accs = []
    _scan_accepts(os.path.join(fd, "accepts.tsv"), role_since, now, accs)
    for a in accs:
        eng = a.get("engine") or ""
        if not eng:
            continue
        _bump(buckets, eng, a["verdict"] in ("VERIFIED", "NOT_VERIFIED") and a["env"] not in ("环境失败", "没结论"))
    reviews = _scan_reviews(os.path.join(fd, "reviews.tsv"), now)
    rev_by_key, rev_by_job = {}, {}
    for r in reviews:
        if r["round"]:
            rev_by_key[(r["job"], r["round"])] = r["verdict"]
        rev_by_job.setdefault(r["job"], []).append((r["ts"], r["verdict"]))
    used = set()
    for row in sorted(cost_rows, key=lambda r: (r["ts"], r.get("seq") or 0)):
        if row["ts"] < role_since or not _valid_attempt(row):
            continue
        if row["role"] == "审查":
            ok = row["rc"] == 0
            if ok:
                verdict = None
                if row.get("round"):
                    verdict = rev_by_key.get((row["job"], row["round"]))
                else:
                    hits = [x for x in rev_by_job.get(row["job"], []) if abs(x[0] - row["ts"]) <= 300]
                    verdict = hits[-1][1] if hits else None
                if verdict is not None and verdict not in ("YES", "NO"):
                    ok = False   # 审了但判不了（判不了/没结论）：这一轮不算成功
            _bump(buckets, row["engine"], ok)
        elif row["role"] in ("验收", "走查"):
            hit = None
            for i, a in enumerate(accs):
                if i in used or (a.get("engine") or "") != row["engine"]:
                    continue
                if abs(a["ts"] - row["ts"]) > 300:
                    continue
                if a.get("job") and row["job"] and a["job"] != row["job"]:
                    continue
                hit = i
                break
            if hit is not None:
                used.add(hit)   # 同一笔验收在 accepts.tsv 已经算过：不双计
                continue
            _bump(buckets, row["engine"], row["rc"] == 0)


def _scan_cooldowns(since, now, throttle):
    d = os.path.join(fac_home(), "cooldown")
    try:
        names = os.listdir(d)
    except OSError:
        return
    for n in names:
        if n.startswith(".") or n.endswith((".tmp", ".lock")):
            continue
        p = os.path.join(d, n)
        if not os.path.isfile(p):
            continue
        until = None
        if placing is not None:
            until = placing.read_uint(p, 1, None)
        if until is None:
            try:
                with open(p, encoding="utf-8", errors="replace") as f:
                    first = f.readline().split()
                if first and first[0].isdigit():
                    until = int(first[0])
            except OSError:
                continue
        if not until:
            continue
        try:
            mt = os.path.getmtime(p)
        except OSError:
            mt = float(until)
        in_window = (since <= mt <= now + 300) or until > now
        if not in_window:
            continue
        throttle.setdefault(n, []).append({"ts": float(mt), "kind": "cooldown", "until": float(until), "engine": n})


def _scan_near_limit(since, now, throttle):
    d = os.path.join(fac_home(), "near-limit")
    try:
        names = os.listdir(d)
    except OSError:
        return
    for n in names:
        if n.startswith(".") or n.endswith((".tmp", ".lock")):
            continue
        p = os.path.join(d, n)
        if not os.path.isfile(p):
            continue
        ts = None
        if placing is not None:
            ts = placing.read_uint(p, 1, None)
        if ts is None:
            try:
                with open(p, encoding="utf-8", errors="replace") as f:
                    first = f.readline().split()
                if first and first[0].isdigit():
                    ts = int(first[0])
            except OSError:
                ts = None
        if ts is None:
            try:
                ts = os.path.getmtime(p)
            except OSError:
                continue
        if since <= ts <= now + 300:
            throttle.setdefault(n, []).append({"ts": float(ts), "kind": "near", "until": 0.0, "engine": n})


def build_snapshot(root=None, now=None, win_s=None):
    """把窗口内的账本聚成一份只读快照：每家的 cost 收工行、首次验收通过样本、限流事件、分角色有效率。
    一趟扫完：健康分的 4 因子看 win 窗口，分角色有效率看更长的 free_window_s（缺省 24 小时），各按各的 since 分流。"""
    now = time.time() if now is None else float(now)
    win = window_s() if win_s is None else float(win_s)
    since = now - win
    free_win = free_window_s()
    role_since = now - free_win
    speed_since = now - ROLE_SPEED_WINDOW_S
    place_since = now - PLACE_FAULT_WINDOW_S
    scan_since = min(since, role_since, speed_since, place_since)
    runs = {}
    speed_rows = {}
    place_rows = {}
    accepts = []
    branch_authors = {}
    roles = {"author": {}, "judge": {}}
    for r in _project_roots(root):
        fd = os.path.join(r, "_tmp", "factory")
        rows = []
        _scan_cost(os.path.join(fd, "cost.jsonl"), scan_since, now, rows, branch_authors)
        _scan_accepts(os.path.join(fd, "accepts.tsv"), scan_since, now, accepts)
        for row in rows:
            if row["ts"] >= since:
                runs.setdefault(row["engine"], []).append(row)
            if row["ts"] >= speed_since:
                speed_rows.setdefault(row["engine"], []).append(row)
            if row["ts"] >= place_since:
                place_rows.setdefault(row["engine"], []).append(row)
            # 作者桶只认作者行的有效尝试；判定桶在 _scan_judge 里按 accepts/reviews/cost 三本账合并（零双计）
            if row["ts"] >= role_since and row["role"] == "作者" and _valid_attempt(row):
                _bump(roles["author"], row["engine"], row["rc"] == 0)
        _scan_judge(fd, role_since, now, rows, roles["judge"])
    throttle = {}
    _scan_cooldowns(since, now, throttle)
    _scan_near_limit(since, now, throttle)
    for eng, rows in runs.items():
        for row in rows:
            if row["fail_kind"] == "quota":
                throttle.setdefault(eng, []).append({"ts": row["ts"], "kind": "fail_kind", "until": 0.0, "engine": eng})
    first = {}
    for a in sorted(accepts, key=lambda x: x["ts"]):
        if a["env"] in ("环境失败", "没结论") or a["verdict"] in ("INCONCLUSIVE", "没结论", "环境失败"):
            continue
        if a["branch"] in first:
            continue
        first[a["branch"]] = a["verdict"]
    first_pass = {}
    for br, verdict in first.items():
        row = branch_authors.get(br)
        if not row:
            continue
        eng = row[1]
        pair = first_pass.setdefault(eng, [0, 0])
        pair[1] += 1
        if verdict == "VERIFIED":
            pair[0] += 1
    return {"now": now, "since": since, "window_s": win, "roots": _project_roots(root),
            "free_window_s": free_win, "role_since": role_since, "roles": roles,
            "speed_window_s": ROLE_SPEED_WINDOW_S, "speed_since": speed_since, "speed_rows": speed_rows,
            "place_window_s": PLACE_FAULT_WINDOW_S, "place_since": place_since, "place_rows": place_rows,
            "runs": runs, "throttle": throttle, "first_pass": first_pass}


def _quota_factor(engine, now):
    s = None
    try:
        import quota
        q = quota.read_quota(engine, now)
        s = quota.quota_summary(q, now) if q else None
    except Exception:
        s = None
    if not s:
        return {"score": 100.0, "max_used": None, "neutral": True, "weight": WEIGHTS["quota"]}
    used = max(0.0, min(100.0, float(s.get("max_used") or 0.0)))
    return {"score": round(max(0.0, 100.0 - used), 1), "max_used": round(used, 1), "neutral": False, "weight": WEIGHTS["quota"]}


def _shrink_step(cap, level):
    cur = int(cap)
    for _ in range(max(1, level)):
        if cur <= 1:
            return 1
        if cur == 6:
            cur = 3
        elif cur == 5:
            cur = 3
        elif cur == 4:
            cur = 2
        elif cur == 3:
            cur = 2
        elif cur == 2:
            cur = 1
        else:
            cur = max(1, cur // 2)
    return cur


def _throttle_event_count(events):
    """同一次限流会同时落到 cooldown/、near-limit/ 与 cost.jsonl(fail_kind=quota) 几个账本；
    同一引擎在 THROTTLE_DEDUP_S 相近时间窗里，几个账本记的是同一笔，按各账本条数最大值算独立事件数
    （同一账本里两条真实记录仍算 2 次），绝不把 1 次限流算成 2～3 次。"""
    by_eng = {}
    for e in events or []:
        by_eng.setdefault(str(e.get("engine") or ""), []).append(e)
    total = 0
    for evs in by_eng.values():
        cluster = {}
        anchor = None
        for e in sorted(evs, key=lambda x: float(x.get("ts") or 0.0)):
            ts = float(e.get("ts") or 0.0)
            if anchor is None or ts - anchor > THROTTLE_DEDUP_S:
                if cluster:
                    total += max(cluster.values())
                cluster = {}
                anchor = ts
            kind = str(e.get("kind") or "")
            cluster[kind] = cluster.get(kind, 0) + 1
        if cluster:
            total += max(cluster.values())
    return total


def _stats(engine, snap, now):
    rows = sorted(snap.get("runs", {}).get(engine, []), key=lambda r: (r["ts"], r.get("seq") or 0))
    considered = [r for r in rows if r["rc"] is not None and r["rc"] not in IGNORE_RC]
    done_n = len(considered)
    fail_n = sum(1 for r in considered if r["rc"] != 0)
    fail_rate = (float(fail_n) / done_n) if done_n else None
    streak = 0
    for r in reversed(considered):
        if r["rc"] == 0:
            streak += 1
        else:
            break
    events = sorted(snap.get("throttle", {}).get(engine, []), key=lambda e: e["ts"])
    throttle_count = _throttle_event_count(events)
    attempts = max(done_n, throttle_count)
    total = attempts
    throttle_rate = (float(throttle_count) / total) if total else (1.0 if throttle_count else 0.0)
    cool_events = [e for e in events if e["kind"] == "cooldown"]
    active_cool = any(e["until"] > now for e in cool_events)
    high = throttle_count >= THROTTLE_MIN_COUNT and throttle_rate >= THROTTLE_RATE
    fp = snap.get("first_pass", {}).get(engine) or [0, 0]
    return {"rows": rows, "considered": considered, "done_n": done_n, "fail_n": fail_n, "fail_rate": fail_rate,
            "streak": streak, "events": events, "throttle_count": throttle_count, "throttle_rate": throttle_rate,
            "active_cool": active_cool, "high": high, "first_pass": (int(fp[0]), int(fp[1]))}


def _cap_ladder(base_cap):
    """并发上限阶梯：从基础上限一路缩到 1（6 -> [6, 3, 2, 1]，4 -> [4, 2, 1]）；没设基础上限时给临时保护梯队。"""
    try:
        cap = None if base_cap is None else int(base_cap)
    except (TypeError, ValueError):
        cap = None
    if cap is None or cap < 1:
        tcap = max(1, throttle_cap())
        return [None, tcap * 2, tcap]
    out = [cap]
    cur = cap
    while cur > 1:
        nxt = _shrink_step(cur, 1)
        if nxt >= cur:
            nxt = max(1, cur - 1)   # 兜住认不出的上限（非 2..6 的奇数值也给个单调递减）
        out.append(nxt)
        cur = nxt
    return out


def _ladder_levels(st, now, ladder):
    """这一家该缩到第几档、已经赚回几档（纯按账本算，不看钟点，反复算结果一样）。
    1) 冷却没到期：不缩也不弹，等它自然到期；
    2) 全窗限流够密，或最近 TAIL_RUNS 笔运行里突发够密：从 idx 起步（1/2/3 档）；
    3) 锚点（最后一笔 quota 失败、最后一次 near、最后一次已到期冷却）之后：
       整轮限流波已经补齐 raw*recover_streak 次连续成功 → 这波算恢复完（后面普通 worker 失败不再误缩）；
       否则按尾部连续成功数 // recover_streak 逐档赚回。冷却刚到期 0 笔成功就保持收缩上限试跑。"""
    th = st["throttle_count"]
    if th < THROTTLE_MIN_COUNT:
        return 0, 0
    considered = st["considered"]
    tail = considered[-TAIL_RUNS:]
    tail_start = tail[0]["ts"] if tail else now
    tail_th = _throttle_event_count([e for e in st["events"] if e["ts"] >= tail_start])
    tail_rate = (float(tail_th) / max(min(len(considered), TAIL_RUNS), tail_th)) if tail_th else 0.0
    window_high = th >= THROTTLE_MIN_COUNT and st["throttle_rate"] >= THROTTLE_RATE
    tail_high = tail_th >= THROTTLE_MIN_COUNT and tail_rate >= THROTTLE_RATE
    if not (window_high or tail_high):
        return 0, 0
    eff_th = th if window_high else tail_th
    idx = 1 if eff_th < 4 else (2 if eff_th < 6 else 3)
    raw = min(idx, len(ladder) - 1)
    if raw <= 0:
        return 0, 0
    if any(e["kind"] == "cooldown" and e["until"] > now for e in st["events"]):
        return raw, 0   # 冷却没到期：一档也不赚回来，保持收缩上限等它到期
    last_q = None
    for r in st["rows"]:
        if r["fail_kind"] == "quota":
            pos = (r["ts"], r.get("seq") or 0)
            if last_q is None or pos > last_q:
                last_q = pos
    post_anchor = 0.0
    for e in st["events"]:
        if e["kind"] == "near":
            post_anchor = max(post_anchor, float(e["ts"] or 0.0))
        elif e["kind"] == "cooldown" and 0 < float(e["until"] or 0.0) <= now:
            post_anchor = max(post_anchor, float(e["until"] or 0.0))
    post = []
    for r in considered:
        if r["ts"] <= post_anchor:
            continue
        if last_q is not None and (r["ts"], r.get("seq") or 0) <= last_q:
            continue
        post.append(r)
    need = max(1, raw * recover_streak())
    streak = best = 0
    for r in post:
        if r["rc"] == 0:
            streak += 1
            best = max(best, streak)
        else:
            streak = 0
    if best >= need:
        return raw, raw   # 这一波已经完全恢复：后面偶发一笔普通失败不重新缩容
    return raw, (streak // recover_streak() if streak else 0)


def _base_cap_of(engine):
    if placing is not None:
        try:
            # 静态基础上限；用 placing.static_cap_limit 避免 cap_limit() 回头调用 effective_cap() 递归
            fn = getattr(placing, "static_cap_limit", None) or placing.cap_limit
            return fn(engine)
        except Exception:
            return None
    return None


def _engine_row(engine, snap, now, base_cap=None, has_base=True):
    st = _stats(engine, snap, now)
    if not has_base:
        base_cap = _base_cap_of(engine)
    done_n, fail_n = st["done_n"], st["fail_n"]
    if st["throttle_count"] < THROTTLE_MIN_COUNT:
        # 样本不足（少于限流判定门槛）时这一项中性：一两次冷却/限流事件不把没样本的引擎打成劣者
        th_score = 100.0
    else:
        th_score = max(0.0, 100.0 - 25.0 * st["throttle_count"] - 100.0 * st["throttle_rate"])
    fail_score = 100.0 if not done_n else max(0.0, 100.0 - 100.0 * (st["fail_n"] / done_n))
    passed, fp_n = st["first_pass"]
    fp_rate = (float(passed) / fp_n) if fp_n else None
    if fp_n < 3:
        fp_score = 100.0
        fp_neutral = True
    else:
        fp_score = 100.0 * fp_rate
        fp_neutral = False
    qf = _quota_factor(engine, now)
    factors = {
        "throttle": {"score": round(th_score, 1), "count": st["throttle_count"], "rate": round(st["throttle_rate"], 3),
                     "weight": WEIGHTS["throttle"], "neutral": st["throttle_count"] < THROTTLE_MIN_COUNT},
        "fail": {"score": round(fail_score, 1), "failures": fail_n, "n": done_n,
                 "rate": (round(st["fail_rate"], 3) if st["fail_rate"] is not None else None),
                 "weight": WEIGHTS["fail"], "neutral": done_n == 0},
        "first_pass": {"score": round(fp_score, 1), "passed": passed, "n": fp_n,
                       "rate": (round(fp_rate, 3) if fp_rate is not None else None),
                       "rework_rate": (round(1.0 - fp_rate, 3) if fp_rate is not None else None),
                       "weight": WEIGHTS["first_pass"], "neutral": fp_neutral},
        "quota": qf,
    }
    score = sum(float(factors[k]["score"]) * WEIGHTS[k] for k in WEIGHTS) / sum(WEIGHTS.values())
    on = enabled()
    ladder = _cap_ladder(base_cap)
    raw_level, earned = (0, 0) if not on else _ladder_levels(st, now, ladder)
    eff_level = max(0, raw_level - earned)
    eff = base_cap if not on else ladder[eff_level]
    reasons = []
    if st["throttle_count"] > 0:
        if st["high"]:
            reasons.append("限流频繁（{} 次，限流率 {:.0f}%）".format(st["throttle_count"], st["throttle_rate"] * 100.0))
        else:
            reasons.append("近期限流 {} 次".format(st["throttle_count"]))
    if fail_n > 0:
        reasons.append("失败率 {:.0f}%（{}/{}）".format(st["fail_rate"] * 100.0, fail_n, done_n))
    if not fp_neutral and fp_rate < 0.5:
        reasons.append("首过率 {:.0f}%（{}/{}）".format(fp_rate * 100.0, passed, fp_n))
    if not qf["neutral"] and (qf.get("max_used") or 0) >= 50.0:
        reasons.append("额度已用 {:.0f}%".format(qf["max_used"]))
    rates = {}
    for bucket in ("author", "judge"):
        pair = ((snap.get("roles") or {}).get(bucket) or {}).get(engine) or [0, 0]
        n = int(pair[1])
        rates[bucket] = {"ok": int(pair[0]), "n": n, "rate": (round(float(pair[0]) / n, 3) if n else None)}
    return {"engine": engine, "family": _family(engine), "score": round(score, 1), "factors": factors,
            "base_cap": base_cap, "effective_cap": eff,
            "throttled": bool(on and eff_level > 0 and eff != base_cap),
            "cap_level": eff_level, "cap_ladder": ladder, "throttle_count": st["throttle_count"],
            "throttle_rate": round(st["throttle_rate"], 3), "success_streak": st["streak"],
            "role_rates": rates, "demote_reason": "；".join(reasons)}


def role_effectiveness(engine, role, *, root=None, now=None, snapshot=None):
    """这一家在某个角色上的近期有效率：样本够、低于门槛才建议降权（demote=True），其余一律中性不动。
    免费池靠它把“同一件事老是做砸”的免费家排到后面；作者看写作成功率，审查看判定成功率（和 report.py 同口径）。"""
    out = {"bucket": "", "ok": 0, "n": 0, "rate": None, "min_samples": free_min_samples(),
           "min_success": free_min_success(), "neutral": True, "demote": False}
    bucket = role_bucket(role)
    out["bucket"] = bucket
    if not bucket or not engine or not enabled():
        return out
    now = time.time() if now is None else float(now)
    snap = snapshot if isinstance(snapshot, dict) else build_snapshot(root=root, now=now)
    pair = ((snap.get("roles") or {}).get(bucket) or {}).get(engine) or [0, 0]
    ok, n = int(pair[0]), int(pair[1])
    out["ok"], out["n"] = ok, n
    if n < out["min_samples"]:
        return out   # 冷启动：样本不够不降权
    rate = float(ok) / n
    out["rate"] = round(rate, 3)
    out["neutral"] = False
    out["demote"] = rate < out["min_success"]
    return out


def _median(vals):
    xs = sorted(float(x) for x in vals)
    n = len(xs)
    if not n:
        return None
    mid = n // 2
    if n % 2:
        return xs[mid]
    return (xs[mid - 1] + xs[mid]) / 2.0


def role_speed_tiebreak(engine, role, *, root=None, now=None, snapshot=None):
    """同一角色近 24h rc==0 样本的净耗时中位数（max(0, wall_s - queued_s)）。
    仅作者/审查/验收分角色统计；样本 <5 或 FAC_DYN_PICK=off 时中性；只作健康分差 <8 的同档平手裁决，
    不进入主健康分，权重上限 ROLE_SPEED_WEIGHT=0.10。返回 {role, n, median_s, neutral, min_samples, window_s, weight, tie_diff}。"""
    r = str(role or "").strip()
    out = {"role": r, "n": 0, "median_s": None, "neutral": True,
           "min_samples": ROLE_SPEED_MIN_SAMPLES, "window_s": ROLE_SPEED_WINDOW_S,
           "weight": ROLE_SPEED_WEIGHT, "tie_diff": ROLE_SPEED_TIE_DIFF}
    if r not in ("作者", "审查", "验收") or not engine or not enabled():
        return out
    now = time.time() if now is None else float(now)
    snap = snapshot if isinstance(snapshot, dict) else build_snapshot(root=root, now=now)
    rows = (snap.get("speed_rows") or {}).get(engine)
    if rows is None:
        rows = (snap.get("runs") or {}).get(engine, [])
    win = snap.get("speed_window_s") or ROLE_SPEED_WINDOW_S
    since = now - float(win)
    vals = []
    for row in rows:
        if row.get("role") != r or row.get("rc") != 0:
            continue
        t = row.get("ts")
        if t is not None:
            try:
                if float(t) < since:
                    continue
            except (TypeError, ValueError):
                continue
        wall = _num(row.get("wall_s"))
        if wall is None:
            continue
        queued = _num(row.get("queued_s"))
        if queued is None:
            queued = 0.0
        vals.append(max(0.0, wall - queued))
    out["n"] = len(vals)
    if vals:
        out["median_s"] = round(_median(vals), 3)
    out["neutral"] = len(vals) < ROLE_SPEED_MIN_SAMPLES
    return out


def _norm_host(h):
    h = str(h or "").strip()
    return "local" if h in ("本机", "local") else h


def _host_aliases(h):
    """场所 host 的匹配别名：本机/本机名归一 local；插件标签 type:name 同时认裸名 name。
    既有 SSH 场所的裸名保持不变。"""
    raw = str(h or "").strip()
    if not raw:
        return set()
    norm = _norm_host(raw)
    out = {norm}
    if ":" in norm:
        name = norm.split(":", 1)[1].strip()
        if name:
            out.add(name)
    return out


def place_fault_avoid(engine, host, *, root=None, now=None, snapshot=None):
    """单点场所避让：同一 (engine, host) 近 6h 连续 >=2 次非额度故障（env/engine_fault/auth/crash），
    且该引擎在其他场所近 6h 有 rc==0 的正常样本时，返回避让这个场所的标记。
    只标记 (engine, host) 这一处，不拆分主健康分、不连坐该引擎在其他健康机器的派工；
    host 兼容 target_label（local / type:name）与裸名；近 6h 用独立 place_rows 扫描窗，不受 FAC_DYN_WINDOW_S 调短影响；
    FAC_DYN_PICK=off 一律中性不避让。返回 {avoid, engine, host, consecutive, fault_kind, other_ok, neutral, window_s, reason}。"""
    out = {"avoid": False, "engine": str(engine or ""), "host": str(host or ""),
           "consecutive": 0, "fault_kind": "", "other_ok": False, "neutral": True,
           "window_s": PLACE_FAULT_WINDOW_S, "reason": ""}
    if not engine or not host or not enabled():
        return out
    now = time.time() if now is None else float(now)
    snap = snapshot if isinstance(snapshot, dict) else build_snapshot(root=root, now=now)
    since = now - PLACE_FAULT_WINDOW_S
    bucket = snap.get("place_rows") if isinstance(snap.get("place_rows"), dict) else (snap.get("runs") or {})
    rows = bucket.get(engine, [])
    eng_rows = []
    for row in rows:
        t = row.get("ts")
        if t is not None:
            try:
                if float(t) < since:
                    continue
            except (TypeError, ValueError):
                continue
        eng_rows.append(row)
    eng_rows.sort(key=lambda r: (r.get("ts") or 0.0, r.get("seq") or 0))
    target = _host_aliases(host)
    same = [r for r in eng_rows if _host_aliases(r.get("host")) & target]
    streak = 0
    last_kind = ""
    for row in same:
        fk = str(row.get("fail_kind") or "")
        if fk in PLACE_FAULT_KINDS:
            streak += 1
            last_kind = fk
        else:
            streak = 0
            last_kind = ""
    other_ok = any(bool(_host_aliases(r.get("host"))) and not (_host_aliases(r.get("host")) & target)
                   and r.get("rc") == 0 for r in eng_rows)
    out["consecutive"] = streak
    out["fault_kind"] = last_kind
    out["other_ok"] = other_ok
    if streak >= PLACE_FAULT_MIN_CONSECUTIVE and other_ok:
        out["avoid"] = True
        out["neutral"] = False
        out["reason"] = "同一工人在 {} 近 {:.0f} 小时连续 {} 次 {} 故障，且该工人在其他场所正常：避让这处".format(
            host, PLACE_FAULT_WINDOW_S / 3600.0, streak, last_kind)
    return out


def report(root=None, engines=None, now=None, snapshot=None):
    """每家一行透明明细：得分、各因子、有效并发上限、降权原因。返回 {engine: row}。"""
    now = time.time() if now is None else float(now)
    snap = snapshot if isinstance(snapshot, dict) else build_snapshot(root=root, now=now)
    names = list(engines) if engines is not None else sorted(set(snap.get("runs", {})) | set(snap.get("first_pass", {})))
    out = {}
    for e in names:
        if not e:
            continue
        out[e] = _engine_row(e, snap, now, has_base=False)
    return out


def detail(engine, root=None, now=None, snapshot=None):
    now = time.time() if now is None else float(now)
    snap = snapshot if isinstance(snapshot, dict) else build_snapshot(root=root, now=now)
    return _engine_row(engine, snap, now, has_base=False)


health_report = report
scores = report
engine_health = detail


def effective_cap(engine, base_cap, root=None, now=None, snapshot=None):
    """自适应并发上限：FAC_DYN_PICK=off 原样返回 base_cap；高频限流按阶梯收缩，恢复稳定后回弹。"""
    if not enabled():
        return base_cap
    try:
        now = time.time() if now is None else float(now)
        snap = snapshot if isinstance(snapshot, dict) else build_snapshot(root=root, now=now)
        row = _engine_row(engine, snap, now, base_cap=base_cap, has_base=True)
        return row.get("effective_cap", base_cap)
    except Exception:
        return base_cap


def main(argv):
    import argparse
    ap = argparse.ArgumentParser(description="工人动态健康评分（只读账本）")
    ap.add_argument("--root", default=".")
    ap.add_argument("--engine", default="")
    ap.add_argument("--now", default="")
    ap.add_argument("--window", default="")
    a = ap.parse_args(argv)
    try:
        now = float(a.now) if a.now else time.time()
    except ValueError:
        now = time.time()
    try:
        win = float(a.window) if a.window else None
    except ValueError:
        win = None
    snap = build_snapshot(root=a.root, now=now, win_s=win)
    engines = [a.engine] if a.engine else list(sorted(set(snap.get("runs", {})) | set(snap.get("first_pass", {}))))
    rep = report(root=a.root, engines=engines, now=now, snapshot=snap)
    print(json.dumps(rep, ensure_ascii=False, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
