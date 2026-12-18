#!/usr/bin/env python3
"""工人动态健康评分与自适应并发（0.12.0-beta.5 轨道 2）。

只看账本，不改账、不派活：
  - 样本来源：当前项目和 <FAC_HOME>/dispatch/projects 登记的项目下 _tmp/factory/cost.jsonl、
    _tmp/factory/accepts.tsv，以及 <FAC_HOME>/cooldown/、<FAC_HOME>/near-limit/、<FAC_HOME>/quota/。
  - 滑动窗口缺省近 6 小时（FAC_DYN_WINDOW_S=21600）。
  - 4 项因子：限流频次、真失败率、作为作者的首次验收通过率（兼算返工率）、额度余量；
    样本不足时中性不罚分，没有样本时所有引擎中性相等（既有静态顺序不变）。
  - 自适应并发上限 effective_cap(engine, base_cap, ...)：窗口内高频限流时按阶梯收缩
    （6 -> 3 -> 2 -> 1，最低保留 1），未设基础上限的给临时保护上限（FAC_DYN_THROTTLE_CAP 缺省 2）；
    恢复稳定后回弹到原 base_cap。
  - 总开关 FAC_DYN_PICK=off：effective_cap、report/CLI 的 effective_cap 都原样等于 base_cap，
    throttled=False，不做收缩也不改排序。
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
HEALTH_DEMOTE_DIFF = 15.0       # 健康分差到这个数，选人时明显的劣者排到后面
THROTTLE_MIN_COUNT = 2          # 窗口内限流至少这么多次
THROTTLE_RATE = 0.25            # 且限流率至少这么高
RECOVER_STREAK = 3              # 最近连续成功这么多次且限流率退回阈值以下，算恢复
THROTTLE_DEDUP_S = 120.0        # 同一次限流会同时写 cooldown/、near-limit/、cost.jsonl(fail_kind=quota)：相近时间窗合并成 1 次独立事件
IGNORE_RC = (75, 129, 130, 143) # 没派出去（75）、用户主动停（129/130/143）：不算真失败
WEIGHTS = {"throttle": 0.30, "fail": 0.30, "first_pass": 0.25, "quota": 0.15}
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


def _scan_cost(path, since, now, runs, branch_authors):
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        return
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
        t = _epoch(d.get("t", d.get("ts")))
        if t is None or t > now + 60:
            continue
        eng = str(d.get("engine") or "").strip()
        if not eng:
            continue
        row = {"ts": t, "engine": eng, "role": str(d.get("role") or ""), "rc": _rc(d.get("rc")),
               "br": str(d.get("br") or ""), "job": str(d.get("job") or ""), "fail_kind": str(d.get("fail_kind") or "")}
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
        runs.setdefault(eng, []).append(row)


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
                        "env": cols[5].strip() if len(cols) > 5 else ""})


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
        throttle.setdefault(_family(n), []).append({"ts": float(mt), "kind": "cooldown", "until": float(until), "engine": n})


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
            throttle.setdefault(_family(n), []).append({"ts": float(ts), "kind": "near", "until": 0.0, "engine": n})


def build_snapshot(root=None, now=None, win_s=None):
    """把窗口内的账本聚成一份只读快照：每家的 cost 收工行、首次验收通过样本、限流事件。"""
    now = time.time() if now is None else float(now)
    win = window_s() if win_s is None else float(win_s)
    since = now - win
    runs = {}
    accepts = []
    branch_authors = {}
    for r in _project_roots(root):
        fd = os.path.join(r, "_tmp", "factory")
        _scan_cost(os.path.join(fd, "cost.jsonl"), since, now, runs, branch_authors)
        _scan_accepts(os.path.join(fd, "accepts.tsv"), since, now, accepts)
    throttle = {}
    _scan_cooldowns(since, now, throttle)
    _scan_near_limit(since, now, throttle)
    for eng, rows in runs.items():
        for row in rows:
            if row["fail_kind"] == "quota":
                throttle.setdefault(_family(eng), []).append({"ts": row["ts"], "kind": "fail_kind", "until": 0.0, "engine": eng})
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
    fam = _family(engine)
    rows = sorted(snap.get("runs", {}).get(engine, []), key=lambda r: r["ts"])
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
    events = sorted(snap.get("throttle", {}).get(fam, []), key=lambda e: e["ts"])
    throttle_count = _throttle_event_count(events)
    attempts = max(done_n, throttle_count)
    total = attempts
    throttle_rate = (float(throttle_count) / total) if total else (1.0 if throttle_count else 0.0)
    cool_events = [e for e in events if e["kind"] == "cooldown"]
    active_cool = any(e["until"] > now for e in cool_events)
    expired = [e for e in cool_events if 0 < e["until"] <= now]
    new_after = False
    if expired and not active_cool:
        latest = max(e["until"] for e in expired)
        new_after = any(e["kind"] != "cooldown" and e["ts"] > latest for e in events)
    cool_passed_clean = bool(expired) and not active_cool and not new_after
    high = throttle_count >= THROTTLE_MIN_COUNT and throttle_rate >= THROTTLE_RATE
    stable = (streak >= RECOVER_STREAK and throttle_rate < THROTTLE_RATE) or cool_passed_clean
    fp = snap.get("first_pass", {}).get(engine) or [0, 0]
    return {"rows": rows, "done_n": done_n, "fail_n": fail_n, "fail_rate": fail_rate, "streak": streak,
            "events": events, "throttle_count": throttle_count, "throttle_rate": throttle_rate,
            "active_cool": active_cool, "cool_passed_clean": cool_passed_clean,
            "high": high, "stable": stable, "first_pass": (int(fp[0]), int(fp[1]))}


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
    eff = base_cap
    if not on:
        eff = base_cap   # 总开关关掉：和 effective_cap() 同一口径，原样返回 base_cap
    elif st["stable"]:
        eff = base_cap
    elif st["high"]:
        if base_cap is None:
            eff = throttle_cap()
        else:
            cap = int(base_cap)
            if cap > 1:
                level = 1 if st["throttle_count"] < 4 else (2 if st["throttle_count"] < 6 else 3)
                eff = max(1, min(cap, _shrink_step(cap, level)))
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
    return {"engine": engine, "family": _family(engine), "score": round(score, 1), "factors": factors,
            "base_cap": base_cap, "effective_cap": eff, "throttled": bool(on and st["high"] and not st["stable"]),
            "stable": st["stable"], "throttle_count": st["throttle_count"],
            "throttle_rate": round(st["throttle_rate"], 3), "success_streak": st["streak"],
            "demote_reason": "；".join(reasons)}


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
