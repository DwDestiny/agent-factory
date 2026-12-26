#!/usr/bin/env python3
"""监控：调度室每 5 分钟采一次样、每小时往 dispatch/metrics.jsonl 写一行；fac dispatch report 打成人能读的（0.12 方案 3.7）。

只读账：占用账 leases/、各项目的 cost.jsonl / landed.tsv / bypass.tsv / accepts.tsv / ready.tsv、泵的 state.json、队列。不派活、不改账、不起子进程
（report 现算“做完没人接的”才跑几条 git 查询）。采样出错只往 metrics.jsonl 记一行（一小时最多一行），不抛给调度室；FAC_METRICS=off 整个关掉。
文件超 5MB 轮转成 metrics.jsonl.1（只留一份）。间隔：FAC_METRICS_SAMPLE_S（缺省 300）、FAC_METRICS_HOUR_S（缺省 3600），自检调小。

cost.jsonl 的行：老格式没有 ph，就是收工行；新格式一轮一对，"ph":"start" 开工、"ph":"end" 收工，带 round（轮次令牌）、br（分支键）、type（类型）、batch（批次号）。
读它只数收工行：end_rows()。

metrics.jsonl 一行（一小时一件，t 是这一小时的末尾）：
{"t","from","to","occ":{"used","total","pct","unknown_places"},"places":{场所:{"used","jobs","total","type}},"projects":{项目:{"running","queued","held","ready"}},
 "done":{"n","med_s","p80_s","sum_s"},"review_ratio","landed","bypass","bypass_true","hold_resolved","handoff":{"n","med_s","p80_s","max_s"},"first_pass":{"n","pct"},"inconclusive"}
出错的行只有 {"t","error"}。最近一次采样在 metrics.last.json（占用率近两小时、在跑的件、排队等位的件和原因），report 的三张单子从它出。
"""
import json
import math
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dispatch  # noqa: E402  （dispatch 只在函数里 import 这边，不成环）
try:   # scripts/report.py：统一复盘纯函数；隔离夹具没拷它时用下面的同口径回退
    import report as report_mod  # noqa: E402
except ImportError:  # pragma: no cover
    report_mod = None

SAMPLE_S = 300.0
HOUR_S = 3600.0
MAX_BYTES = 5 * 1024 * 1024
OCC = {"low": 40.0, "ok": (60.0, 80.0), "high": 85.0}   # 百分数：低于 40% 要处理；目标 60～80%；高于 85% 持续 2 小时报出来
HANDOFF_P80_S = 600.0        # 交接等待 p80 目标 10 分以内
HANDOFF_RED_S = 3600.0       # 单个超过 60 分：叫醒并标红
WAIT_MASTER_MAX = 3          # 等主控处理的件数，每项目上限
FIRST_PASS = (0.30, 0.50)    # 单件验收一次过：低于 30% 要处理，目标 50% 以上
FIRST_PASS_N = 20
REVIEW_RATIO = 0.5           # 审验工时 / 作者工时
MERGES_PER_HOUR = 4
JUDGE_ROLES = ("验收", "审查")
LONG_RUN_S = 5400            # 跑了超过 90 分钟
QUEUE_WAIT_S = 900           # 排了超过 15 分钟还没派
UNPICKED_S = 1800            # 做完超过 30 分钟没人接
MUST = "【要处理】"


def enabled():
    return os.environ.get("FAC_METRICS", "") != "off"


def metrics_path():
    return os.path.join(dispatch.dispatch_dir(), "metrics.jsonl")


def last_path():
    return os.path.join(dispatch.dispatch_dir(), "metrics.last.json")


def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))


def jsonl(path):
    out = []
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                try:
                    d = json.loads(line)
                except ValueError:
                    continue
                if isinstance(d, dict):
                    out.append(d)
    except OSError:
        pass
    return out


def end_rows(path):
    """cost.jsonl 的收工行：没有 ph 的老格式照认，ph=start 的开工行不数。"""
    return [d for d in jsonl(path) if d.get("ph", "end") == "end"]


def tsv(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return [l.rstrip("\n").split("\t") for l in f if l.strip()]
    except OSError:
        return []


def epoch(s):
    """'YYYY-MM-DDTHH:MM:SSZ' → epoch；认不出返回 None。"""
    try:
        return time.mktime(time.strptime(str(s)[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone
    except (ValueError, TypeError, OverflowError):
        return None


def num(x, default=None):
    try:
        return float(x)
    except (TypeError, ValueError):
        return default


def quantile(vals, q):
    """最近秩：q=0.5 是中位。空的返回 None。"""
    v = sorted(x for x in vals if x is not None)
    if not v:
        return None
    return v[max(0, min(len(v) - 1, int(math.ceil(q * len(v))) - 1))]


def ratio(a, b):
    return (a / b) if b else None


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def pump_state(root):
    st = read_json(os.path.join(root, ".factory", "pump", "state.json"))
    return st if isinstance(st, dict) else {}


def fd_dir(root):
    return os.path.join(root, "_tmp", "factory")


def ready_count(root):
    """等主控处理的件数：.factory/queue/ready.tsv 的行（验收审查双 YES，等主控合）。"""
    return sum(1 for r in tsv(os.path.join(root, ".factory", "queue", "ready.tsv")) if r and epoch(r[0]) is not None)


def collect(roots, info, now):
    """此刻的样子：各场所在用核数、各项目的件数、在跑的件（带开工时间）、排队等位的件和原因（调度室一步回的 waiting）。"""
    import placing
    places, projects, running, waiting = {}, {}, [], []
    try:
        leases = placing.active_leases(placing.read_leases())
    except Exception:
        leases = []
    for x in leases:
        if x.get("kind") == "build":
            continue
        name = str(x.get("place") or "?")
        p = places.setdefault(name, {"used": 0.0, "jobs": 0, "total": None, "type": str(x.get("place_type") or "")})
        p["used"] += num(x.get("cpu"), 0.0)
        p["jobs"] += 1
    for p in places.values():   # 总核数只有本机在账上（os.cpu_count）；远程场所的总核数占用账里没有，记 None
        if p["type"] == "local" and os.cpu_count():
            p["total"] = float(os.cpu_count())
    for r in roots:
        name = dispatch.proj_name(r)
        s = dispatch.project_summary(r, {})
        projects[name] = {"running": s["running"], "queued": s["queued"], "held": len(dispatch.held(r)), "ready": ready_count(r)}
        for job, i in (pump_state(r).get("inflight") or {}).items():
            if isinstance(i, dict):
                running.append({"project": name, "job": job, "started": num(i.get("started"), 0.0), "role": str(i.get("role") or "")})
        for w in ((info.get(r) or {}).get("waiting") or []):
            if isinstance(w, dict):
                waiting.append({"project": name, "job": str(w.get("job") or ""), "why": str(w.get("why") or "没写原因"), "since": num(w.get("since"), 0.0)})
    known = [p for p in places.values() if p.get("total")]
    total = sum(p["total"] for p in known)
    used = sum(p["used"] for p in known)
    occ = {"used": round(used, 2), "total": round(total, 2), "pct": (round(100.0 * used / total, 1) if total else None),
           "unknown_places": sorted(n for n, p in places.items() if not p.get("total"))}
    return {"occ": occ, "places": places, "projects": projects, "running": running, "waiting": waiting}


def _accept_skipped(cols):
    """和第 6 列备注（以及老误写在第 5 列的环境失败）同一口径；短行防御性跳过。"""
    if report_mod is not None:
        try:
            return report_mod.accept_skipped(cols)
        except Exception:
            pass
    if not isinstance(cols, (list, tuple)) or len(cols) < 5:
        return True
    if cols[4] in ("环境失败", "没结论"):
        return True
    return len(cols) > 5 and cols[5] in ("环境失败", "没结论")


def handoff_gaps(rows, t0, t1):
    """交接等待：作者收工（rc=0）到同一分支（br）下一步开工的秒数，按“下一步开工”落在这一小时里的算。老格式的行没有 br，算不进来。"""
    if report_mod is not None:
        try:
            return report_mod.handoff_gaps(rows, t0, t1)
        except Exception:
            pass
    starts = []
    for d in rows:
        ts = epoch(d.get("t")) if d.get("ph") == "start" and d.get("br") else None
        if ts is not None:
            starts.append((ts, d["br"]))
    starts.sort()
    gaps, first = [], {}
    for ts, br in starts:   # 每个分支的开工时间排好，找“收工以后的第一回”
        first.setdefault(br, []).append(ts)
    for d in rows:
        if d.get("ph") != "end" or d.get("role") != "作者" or d.get("rc") != 0 or not d.get("br"):
            continue
        nxt = first.get(d["br"], [])
        te = epoch(d.get("t"))
        if te is None:
            continue
        nxt = [ts for ts in nxt if ts > te]
        if nxt and t0 < nxt[0] <= t1:
            gaps.append(nxt[0] - te)
    return gaps


def _positive_env_int(name, default):
    raw = (os.environ.get(name) or "").strip()
    if not raw:
        return default
    try:
        n = int(raw)
    except ValueError:
        return default
    return n if n > 0 else default


def _size_row_oversized(d, max_lines, max_files):
    """metrics-size.jsonl 一行是否超标：优先认落盘时的 oversized，缺字段按阈值现算（兼容老行）。"""
    ov = d.get("oversized")
    if isinstance(ov, bool):
        return ov
    lv = num(d.get("lines"), None)
    if lv is None:
        lv = (num(d.get("insertions"), 0) or 0) + (num(d.get("deletions"), 0) or 0)
    files = num(d.get("files"), 0) or 0
    ml = num(d.get("max_lines"), max_lines) or max_lines
    mf = num(d.get("max_files"), max_files) or max_files
    return lv > ml or files > mf


def aggregate(roots, t0, t1):
    """t0～t1 这一段账上发生了什么（含窗口内实改体量 oversized 计数）。"""
    done_w, author_s, judge_s, gaps, landed, bypass, bypass_true, hold_resolved, inconclusive = [], 0.0, 0.0, [], 0, 0, 0, 0, 0
    oversized = 0
    size_max_lines = _positive_env_int("FAC_MAX_DIFF_LINES", 1200)
    size_max_files = _positive_env_int("FAC_MAX_DIFF_FILES", 12)
    first = {}
    acc_rows = []
    for r in roots:
        rows = jsonl(os.path.join(fd_dir(r), "cost.jsonl"))
        for d in rows:
            t = epoch(d.get("t"))
            if t is None or not (t0 < t <= t1) or d.get("ph", "end") != "end":
                continue
            w = num(d.get("wall_s"), 0.0)
            done_w.append(w)
            if d.get("role") == "作者":
                author_s += w
            elif d.get("role") in JUDGE_ROLES:
                judge_s += w
        gaps += handoff_gaps(rows, t0, t1)
        size_by_branch = {}
        for seq_idx, d in enumerate(jsonl(os.path.join(fd_dir(r), "metrics-size.jsonl"))):
            t = epoch(d.get("t", d.get("ts")))
            if t is None or not (t0 < t <= t1):
                continue
            br_key = str(d.get("br") or "").strip().replace("/", "-")
            if br_key:
                skey = ("br", br_key)
            else:
                job = str(d.get("job") or "").strip()
                skey = ("job", job) if job else ("idx", seq_idx)
            rn = max(0, int(num(d.get("round"), 0) or 0))
            rank = (t, rn, seq_idx)
            cur = size_by_branch.get(skey)
            if cur is None or rank >= cur[0]:
                size_by_branch[skey] = (rank, d)
        for _rank, d in size_by_branch.values():
            if _size_row_oversized(d, size_max_lines, size_max_files):
                oversized += 1
        for name in ("landed.tsv", "bypass.tsv"):
            for x in tsv(os.path.join(fd_dir(r), name)):
                t = epoch(x[0]) if x and x[0] else None
                if t is not None and t0 < t <= t1:
                    if name == "landed.tsv":
                        landed += 1
                    elif len(x) > 1 and str(x[1]).strip().startswith("条件"):
                        hold_resolved += 1   # 条件已兑现/转去发版前的条件兑现版；和 scripts/report.py 同口径
                    else:
                        bypass += 1
                        bypass_true += 1   # 真绕闸（和 scripts/fac、scripts/report.py 同口径）
        for x in tsv(os.path.join(fd_dir(r), "accepts.tsv")):
            acc_rows.append(x)
            if _accept_skipped(x):
                continue
            t = epoch(x[0]) if x and x[0] else None
            if t is not None:
                first.setdefault(x[2], (t, x[4]))   # 每个分支只看第一次有效验收
                if t0 < t <= t1 and x[4] == "INCONCLUSIVE":
                    inconclusive += 1
    if report_mod is not None:
        try:
            fp = report_mod.first_pass(acc_rows, limit=FIRST_PASS_N)
            fp_row = {"n": fp["n"], "pct": fp["pct"]}
        except Exception:
            fp_row = None
    else:
        fp_row = None
    if fp_row is None:
        recent = [v for _k, v in sorted(first.items(), key=lambda kv: kv[1][0])[-FIRST_PASS_N:]]
        fp_row = {"n": len(recent), "pct": (round(100.0 * sum(1 for _t, v in recent if v == "VERIFIED") / len(recent), 1) if recent else None)}
    return {"done": {"n": len(done_w), "med_s": quantile(done_w, 0.5), "p80_s": quantile(done_w, 0.8), "sum_s": round(sum(done_w), 1)},
            "review_ratio": ratio(judge_s, author_s), "landed": landed, "bypass": bypass,
            "bypass_true": bypass_true, "hold_resolved": hold_resolved,
            "handoff": {"n": len(gaps), "med_s": quantile(gaps, 0.5), "p80_s": quantile(gaps, 0.8), "max_s": max(gaps) if gaps else None},
            "first_pass": fp_row,
            "inconclusive": inconclusive,
            "oversized": oversized}


def append_row(row):
    path = metrics_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    try:
        if os.path.getsize(path) > MAX_BYTES:
            os.replace(path, path + ".1")
    except OSError:
        pass
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")


def error_row(e):
    """采样出错只记一行，一小时最多一行：坏账不该把文件刷满。"""
    try:
        rows = jsonl(metrics_path())
        last = epoch(rows[-1].get("t")) if rows else None
        if rows and rows[-1].get("error") and last is not None and time.time() - last < HOUR_S:
            return
        append_row({"t": iso(time.time()), "error": "{}: {}".format(type(e).__name__, e)[:300]})
    except Exception:
        pass


def tick(roots, info, now=None):
    """调度室每轮叫一次（FAC_METRICS=off 不采）。到了采样间隔才真采；离上一行满一小时写一行。自己不抛。"""
    try:
        if not enabled():
            return
        now = time.time() if now is None else now
        sample_s = float(os.environ.get("FAC_METRICS_SAMPLE_S", SAMPLE_S))
        hour_s = float(os.environ.get("FAC_METRICS_HOUR_S", HOUR_S))
        last = read_json(last_path())
        if last.get("row_to") is None:   # 刚起（或快照没了）：上一行的末尾从账上找，别把停机前那一小时再算一遍
            rows = [d for d in jsonl(metrics_path()) if d.get("to") is not None]
            last["row_to"] = num(rows[-1]["to"]) if rows else None
        lt = num(last.get("t"))
        if lt is not None and now - lt < min(sample_s, hour_s):
            return
        prev = num(last.get("row_to"))
        snap = collect(roots, info, now)
        hist = [x for x in (last.get("occ_hist") or []) if isinstance(x, list) and len(x) == 2 and now - num(x[0], 0.0) <= 2 * hour_s]
        hist.append([now, snap["occ"]["pct"]])
        snap.update({"t": now, "row_to": prev, "occ_hist": hist})
        if prev is None or now - prev >= hour_s:
            t0 = prev if prev is not None and now - prev <= 2 * hour_s else now - hour_s
            row = dict(aggregate(roots, t0, now))
            row.update({"t": iso(now), "from": t0, "to": now, "occ": snap["occ"], "places": snap["places"], "projects": snap["projects"]})
            append_row(row)
            snap["row_to"] = now
        dispatch.atomic_write(last_path(), json.dumps(snap, ensure_ascii=False))
    except Exception as e:
        error_row(e)


def git(root, *args):
    """只读的 git 查询，10 秒不回就当没有。"""
    try:
        p = subprocess.run(["git", "-C", root] + list(args), capture_output=True, text=True, timeout=10)
        return p.stdout.strip() if p.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def brkey(wt):
    b = git(wt, "symbolic-ref", "-q", "--short", "HEAD") or "detached"
    return b.replace("/", "-")


def unpicked(roots, now):
    """做完超过 30 分钟没人接的：作者做完了（泵的 author_done）、没在跑、工作树里还有没合的提交。
    压成一个提交合掉的，分支上的提交还在主线上找不到，但 landed.tsv 记了这条分支：不算。"""
    out = []
    for r in roots:
        st = pump_state(r)
        base = git(r, "symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD").replace("origin/", "") or "main"
        landed = {}
        for x in tsv(os.path.join(fd_dir(r), "landed.tsv")):
            if len(x) > 2 and epoch(x[0]) is not None:
                landed[x[2]] = max(landed.get(x[2], 0.0), epoch(x[0]))
        for job, t in (st.get("author_done") or {}).items():
            td = num(t)
            if td is None or now - td < UNPICKED_S or job in (st.get("inflight") or {}):
                continue
            wt = os.path.join(r, "_tmp", "wt-" + job)
            if not os.path.isdir(wt):
                continue   # 工作树收掉了：合过了
            n = git(wt, "rev-list", "--count", base + "..HEAD")
            if n.isdigit() and int(n) > 0 and landed.get(brkey(wt), 0.0) < td:
                out.append((dispatch.proj_name(r), job, int(n), int((now - td) // 60)))
    return out


def fmt_min(sec):
    if sec is None:
        return "—"
    return "{:g} 分".format(math.ceil(sec / 60)) if sec < 5400 else "{:g} 小时 {:g} 分".format(int(sec // 3600), int(sec % 3600 // 60))


def cmd_report(args):
    """fac dispatch report [小时]：默认最近 1 小时。有【要处理】的退出 1（和 fac health 一样，脚本里好判）。"""
    hours = 1.0
    if args:
        hours = num(args[0])
        if hours is None or hours <= 0:
            print("小时是个大于 0 的数：{} 认不出".format(args[0]), file=sys.stderr)
            return 2
    now = time.time()
    rows = [d for d in jsonl(metrics_path()) if not d.get("error") and num(d.get("to")) is not None and now - num(d["to"]) <= hours * HOUR_S + 60]
    errs = [d for d in jsonl(metrics_path()) if d.get("error") and num(d.get("to")) is None and (epoch(d.get("t")) or 0) > now - hours * HOUR_S]
    snap = read_json(last_path())
    bad = []
    print("最近 {:g} 小时（{} 起，{} 行小时记录）：账在 {}".format(hours, iso(now - hours * HOUR_S), len(rows), metrics_path()))
    if errs:
        print("采样出错过 {} 次，最近一次：{}".format(len(errs), errs[-1].get("error")))
        bad.append("采样出错")
    if not rows:
        print("这一段还没有小时记录（调度室刚起，或 FAC_METRICS=off）：有在跑的活的话等一小时再看，先看下面三张单子")
    last = rows[-1] if rows else {}
    projs = last.get("projects") or {}
    queue_empty_s = None   # 队列全空持续了多久
    for d in rows:
        if d.get("projects") and all(num(p.get("queued")) == 0 for p in d["projects"].values()):
            queue_empty_s = now - num(d.get("from"), now)
    occ = last.get("occ") or snap.get("occ") or {}
    pct = occ.get("pct")
    if pct is None:
        print("工位占用率：量不到（账上只有本机的总核数{}）  目标 60～80%".format("，远程场所 {}".format("、".join(occ.get("unknown_places") or [])) if occ.get("unknown_places") else ""))
    else:
        note = ""
        if pct < OCC["low"]:
            note = "  " + MUST + ("队列是空的：叫醒主控补活" if queue_empty_s is not None else "队列里有活：查场所被排除、冷却")
            bad.append("占用率低")
        elif pct < OCC["ok"][0]:
            note = "  偏低（不到 60%）"
        elif pct > OCC["ok"][1]:
            note = "  偏高（超过 80%）"
        hist = [(num(x[0], 0.0), num(x[1])) for x in (snap.get("occ_hist") or []) if isinstance(x, list) and len(x) == 2]
        recent = [(t, p) for t, p in hist if now - t <= 2 * HOUR_S]
        if len(recent) >= 2 and now - recent[0][0] >= 1.8 * HOUR_S and all(p is not None and p > OCC["high"] for _t, p in recent):
            note += "  注意：高于 85% 持续 2 小时，报出来，不再加宽"
        print("工位占用率：{:.0f}%（在用 {:g} / {:g} 核）  目标 60～80%{}".format(pct, num(occ.get("used"), 0.0), num(occ.get("total"), 0.0), note))
    for name, p in sorted(projs.items()):
        extra = []
        if num(p.get("ready"), 0.0) > WAIT_MASTER_MAX:
            extra.append("  " + MUST + "等主控处理的超过 {} 件：先合、先裁这几件，到了这个数泵会停放新活".format(WAIT_MASTER_MAX))
            bad.append("等主控处理·" + name)
        if num(p.get("queued")) == 0 and queue_empty_s is not None and queue_empty_s >= 1800:
            extra.append("  注意：队列空了 {}，版本表里还有没开工的就补活".format(fmt_min(queue_empty_s)))
        print("·{}：在跑 {:g}，排队 {:g}，停着 {:g}，等主控处理 {:g}{}".format(name, num(p.get("running"), 0.0), num(p.get("queued"), 0.0), num(p.get("held"), 0.0), num(p.get("ready"), 0.0), "".join(extra)))
    h = last.get("handoff") or {}
    if h.get("n"):
        note = ""
        if num(h.get("max_s"), 0.0) > HANDOFF_RED_S:
            note = "  " + MUST + "有一件交接等了 {}：标红，叫醒主控接".format(fmt_min(h["max_s"]))
            bad.append("交接等待")
        elif num(h.get("p80_s"), 0.0) > HANDOFF_P80_S:
            note = "  " + MUST + "查主控哪一步接得慢：看这个项目 ready.tsv 里等最久的那件"
            bad.append("交接等待")
        print("交接等待：中位 {}，p80 {}（{} 件）  目标 p80 10 分以内，单个不超过 60 分{}".format(fmt_min(h.get("med_s")), fmt_min(h.get("p80_s")), h["n"], note))
    fp = last.get("first_pass") or {}
    if fp.get("n"):
        p = num(fp.get("pct"))
        note = ""
        if p < 100 * FIRST_PASS[0]:
            note = "  " + MUST + "不限宽，先查任务书质量与自验，必要时唤醒园丁（fac sweep）补规范"
            bad.append("一次过")
        elif p < 100 * FIRST_PASS[1]:
            note = "  低于目标"
        print("单件验收一次过：{:.0f}%（最近 {} 件）  目标 50% 以上{}".format(p, fp["n"], note))
    else:
        print("单件验收一次过：这一段没有验收记录  目标 50% 以上")
    rr = num(last.get("review_ratio"))
    note = ""
    if rr is not None and rr > REVIEW_RATIO:
        note = "  " + MUST + "看是返工多还是验收范围宽"
        bad.append("审验比")
    print("审验工时 / 作者工时：{}  目标 0.5 以内{}".format("{:.2f}".format(rr) if rr is not None else "这一段没有作者工时", note))
    inc = sum(int(num(d.get("inconclusive"), 0.0)) for d in rows)
    note = ""
    if inc:
        note = "  " + MUST + "泵按环境失败自动重派一次；同一场所连着两次就查那处"
        bad.append("没交结论")
    print("验收没交出结论：{} 次  目标 0{}".format(inc, note))
    done = last.get("done") or {}
    print("这一小时收工：{} 件，时长中位 {}，p80 {}".format(int(num(done.get("n"), 0.0)), fmt_min(done.get("med_s")), fmt_min(done.get("p80_s"))))
    merges = sum(int(num(d.get("landed"), 0.0)) for d in rows) / hours
    note = ""
    if rows and merges < MERGES_PER_HOUR:
        note = "  " + MUST + "连续两天没升：回头看卡在哪一段（先看交接等待、等主控处理）"
        bad.append("合并数")
    print("每小时合并：{:.1f} 件，绕闸 {} 次  目标每小时 4 件以上{}".format(merges, sum(int(num(d.get("bypass"), 0.0)) for d in rows), note))
    if last:
        print("各场所：{}".format("；".join("{} 在用 {:g} 核 / {} 件 / 共 {}".format(n, num(p.get("used"), 0.0), int(num(p.get("jobs"), 0.0)), "{:g} 核".format(p["total"]) if p.get("total") else "总核数账上没有") for n, p in sorted((last.get("places") or {}).items())) or "占用账是空的"))
    long_run = [x for x in (snap.get("running") or []) if now - num(x.get("started"), now) > LONG_RUN_S]
    print("跑了超过 90 分钟的：{}".format("没有" if not long_run else ""))
    for x in long_run:
        print("  {} / {}（{}）：跑了 {}".format(x.get("project"), x.get("job"), x.get("role"), fmt_min(now - num(x.get("started"), now))))
    stuck = [x for x in (snap.get("waiting") or []) if now - num(x.get("since"), now) > QUEUE_WAIT_S]
    print("排了超过 15 分钟还没派的：{}".format("没有" if not stuck else ""))
    for x in stuck:
        print("  {} / {}：等了 {}，{}".format(x.get("project"), x.get("job"), fmt_min(now - num(x.get("since"), now)), x.get("why")))
    roots = [r for r in dispatch.read_projects() if os.path.isdir(r)]
    try:
        un = unpicked(roots, now)
    except Exception as e:
        un = []
        print("做完没人接的：没算出来（{}），下面这张单子不可信".format(str(e)[:120]))
    print("做完超过 30 分钟没人接的：{}".format("没有" if not un else ""))
    for proj, job, n, mins in un:
        print("  {} / {}：{} 分钟前做完，分支上还有 {} 个提交没合；做完没人接{}".format(proj, job, mins, n, "  " + MUST + "派验收或排进批次"))
    print("{}{}".format("要处理 {} 项".format(len(set(bad))) if bad else "都在目标内", "：" + "、".join(sorted(set(bad))) if bad else ""))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(cmd_report(sys.argv[1:]))
