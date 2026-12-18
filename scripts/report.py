#!/usr/bin/env python3
"""一键复盘：把各项目的 cost.jsonl / accepts.tsv / landed.tsv / bypass.tsv 汇成同一套口径。

Input:  fac report [--days N] [--project <名>] [--all] [--json] [--root <dir>]；
        也供 scripts/board.py、scripts/metrics.py、scripts/audit.py 复用这里的纯函数。
Output: 人能看的复盘（排版走 scripts/cli_ui.py，非 TTY 无 ANSI，文字走 placing.safe_text），或稳定 JSON。
Pos:    scripts/fac 顶层 report) 直接调它；看板与监控读数同源，避免报表与看板数字打架。
"""
import json
import math
import os
import statistics
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import placing  # noqa: E402

try:
    import cli_ui  # noqa: E402
except ImportError:  # pragma: no cover
    cli_ui = None

FAIL_KINDS = ("quota", "engine_fault", "time" + "out", "stopped", "env", "worker")
TIMEOUT_KIND = "time" + "out"
ENV_REMARKS = ("环境失败", "没结论")
DAY_S = 86400.0
COOLDOWN_MAX_S = 691200


def clean(value):
    """给人看/进 JSON 的文字统一洗一遍：去控制字符、压空白（和终端输出共用 placing.safe_text）。"""
    return " ".join(placing.safe_text(value if value is not None else "", False).split())


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def epoch(value):
    """ISO 时间或纪秒转 epoch；认不出返回 None。"""
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        try:
            v = float(value)
            return v if math.isfinite(v) else None
        except (ValueError, OverflowError):
            return None
    try:
        return time.mktime(time.strptime(str(value)[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone
    except (ValueError, TypeError, OverflowError):
        return None


def iso(t):
    try:
        return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(float(t)))
    except (ValueError, OverflowError, OSError):
        return ""


def num(value, default=None):
    if isinstance(value, bool):
        return default
    try:
        v = float(value)
    except (TypeError, ValueError, OverflowError):
        return default
    return v if math.isfinite(v) else default


def int_rc(value):
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, int):
        return value
    n = num(value)
    if n is None or n != int(n):
        return None
    return int(n)


def tsv_rows(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return [line.rstrip("\n").split("\t") for line in f if line.strip()]
    except OSError:
        return []


def jsonl_rows(path):
    out = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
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


def fail_kind_of(raw):
    """收工行的结构化失败类别；老行没有 fail_kind 时按 rc 兜底（够不着文件标记）。"""
    rc = int_rc(raw.get("rc"))
    if rc == 0:
        return ""
    fk = raw.get("fail_kind")
    if isinstance(fk, str) and fk in FAIL_KINDS:
        return fk
    if rc is None:
        return ""
    if rc == 124:
        return TIMEOUT_KIND
    if rc in (129, 130, 143):
        return "stopped"
    if rc == 75:
        return "env"
    return "worker"


def normalize_cost(raw, root=""):
    """一条 cost.jsonl 行 → 统一形状；时间认不出的不要。"""
    t = epoch(raw.get("t"))
    if t is None:
        return None
    job = clean(raw.get("job"))
    if not job:
        return None
    wall = num(raw.get("wall_s"), 0.0)
    if wall is None or wall < 0:
        wall = 0.0
    ph = raw.get("ph")
    ph = str(ph) if ph else "end"
    hc = int_rc(raw.get("host_cores"))
    if hc is not None and hc < 0:
        hc = None
    return {"root": root, "project": clean(os.path.basename(root)) if root else "",
            "t": t, "job": job, "engine": clean(raw.get("engine")),
            "role": clean(raw.get("role")), "host": clean(raw.get("host")),
            "wall_s": wall, "rc": int_rc(raw.get("rc")), "ph": ph,
            "br": clean(raw.get("br")), "fail_kind": fail_kind_of(raw),
            "host_cores": hc, "ver": clean(raw.get("ver"))}


def read_cost_rows(root):
    path = os.path.join(root, "_tmp", "factory", "cost.jsonl")
    out = []
    for raw in jsonl_rows(path):
        r = normalize_cost(raw, root)
        if r is not None:
            out.append(r)
    return out


def read_accept_rows(root):
    return tsv_rows(os.path.join(root, "_tmp", "factory", "accepts.tsv"))


def accept_skipped(cols):
    """环境失败/没结论行不算有效验收轮次；短行防御性跳过。老误写在第 5 列的“环境失败”也认。"""
    if not isinstance(cols, (list, tuple)) or len(cols) < 5:
        return True
    if cols[4] in ENV_REMARKS:
        return True
    if len(cols) > 5 and cols[5] in ENV_REMARKS:
        return True
    return False


def accept_entry(cols):
    return {"t": epoch(cols[0]) if cols and cols[0] else None,
            "ver": cols[1] if len(cols) > 1 else "",
            "branch": cols[2] if len(cols) > 2 else "",
            "engine": clean(cols[3]) if len(cols) > 3 else "",
            "verdict": cols[4] if len(cols) > 4 else "",
            "remark": cols[5] if len(cols) > 5 else "",
            "job": clean(cols[6]) if len(cols) > 6 else ""}


def first_acceptances(rows, since=None, until=None):
    """每个分支只取第一次有效验收（环境失败/没结论不算），返回按首次验收顺序的明细。"""
    first, order = {}, []
    for cols in rows:
        if accept_skipped(cols):
            continue
        branch = cols[2] if len(cols) > 2 else ""
        if not branch or branch in first:
            continue
        e = accept_entry(cols)
        if e["t"] is None:
            continue
        first[branch] = e
        order.append(branch)
    items = []
    for branch in order:
        e = first[branch]
        if since is not None and e["t"] < since:
            continue
        if until is not None and e["t"] > until:
            continue
        items.append(e)
    return items


def first_pass_stats(rows_or_entries, limit=None, since=None, until=None, entries=False):
    """单件验收一次过：strict 剔除环境失败/没结论；返回 {n, passed, pct}。"""
    if entries:
        items = [e for e in rows_or_entries if isinstance(e, dict) and e.get("t") is not None]
        if since is not None:
            items = [e for e in items if e["t"] >= since]
        if until is not None:
            items = [e for e in items if e["t"] <= until]
    else:
        items = first_acceptances(rows_or_entries, since=since, until=until)
    if limit is not None and len(items) > limit:
        items = sorted(items, key=lambda e: e.get("t") or 0.0)[-int(limit):]
    n = len(items)
    passed = sum(1 for e in items if e.get("verdict") == "VERIFIED")
    pct = round(100.0 * passed / n, 1) if n else None
    return {"n": n, "passed": passed, "pct": pct}


def first_pass(rows, limit=None, since=None, until=None):
    return first_pass_stats(rows, limit=limit, since=since, until=until)


def handoff_gaps(rows, t0, t1):
    """交接等待：作者收工（rc=0）到同一分支下一步开工的秒数（下一步开工落在 t0～t1 的才算）。"""
    starts = []
    for d in rows:
        if d.get("ph") == "start" and d.get("br"):
            ts = epoch(d.get("t"))
            if ts is not None:
                starts.append((ts, str(d.get("br"))))
    starts.sort()
    by_br = {}
    for ts, br in starts:
        by_br.setdefault(br, []).append(ts)
    gaps = []
    for d in rows:
        if d.get("ph") != "end" or d.get("role") != "作者" or d.get("rc") != 0 or not d.get("br"):
            continue
        te = epoch(d.get("t"))
        if te is None:
            continue
        nxt = [ts for ts in by_br.get(str(d.get("br")), []) if ts > te]
        if nxt and t0 < nxt[0] <= t1:
            gaps.append(nxt[0] - te)
    return gaps


def stat_block(vals):
    v = [float(x) for x in vals if x is not None]
    if not v:
        return {"n": 0, "avg_s": None, "median_s": None, "med_s": None}
    med = round(float(statistics.median(v)), 1)
    return {"n": len(v), "avg_s": round(sum(v) / len(v), 1), "median_s": med, "med_s": med}


def pct(a, b):
    return round(100.0 * a / b, 1) if b else None


def count_tsv_window(path, t0, t1):
    n = 0
    for cols in tsv_rows(path):
        if not cols or not cols[0]:
            continue
        t = epoch(cols[0])
        if t is not None and t0 <= t <= t1:
            n += 1
    return n


def cooldown_info(engine, now):
    """~/.config/factory/cooldown/<工人>：一行“<恢复 epoch> <原因>”，和 fac cooling() / board.read_cooldown 同口径。"""
    if not engine:
        return None
    try:
        with open(os.path.join(fac_home(), "cooldown", engine), encoding="utf-8", errors="replace") as f:
            line = f.readline().strip()
    except OSError:
        return None
    parts = line.split(None, 1)
    if not parts:
        return None
    until = placing.parse_uint(parts[0], None)
    if until is None:
        return None
    if not (now < until < now + COOLDOWN_MAX_S):
        return None
    reason = clean(parts[1]) if len(parts) > 1 else "额度用完"
    return {"until": float(until), "reason": reason or "额度用完"}


def format_cooldown(until, reason="", now=None):
    """冷却恢复时刻：当天只显示 HH:MM；跨本地日期显示 MM-DD HH:MM（原因）。"""
    if now is None:
        now = time.time()
    try:
        ts = float(until)
        nw = float(now)
    except (TypeError, ValueError, OverflowError):
        return ""
    try:
        same_day = time.strftime("%Y-%m-%d", time.localtime(ts)) == time.strftime("%Y-%m-%d", time.localtime(nw))
        if same_day:
            return time.strftime("%H:%M", time.localtime(ts))
        base = time.strftime("%m-%d %H:%M", time.localtime(ts))
    except (ValueError, OverflowError, OSError):
        return ""
    why = clean(reason)
    return base + ("（{}）".format(why) if why else "")


def normalize_branch_key(value):
    s = str(value or "").strip()
    return s.replace("/", "-")


def author_engine_maps(root, cost_rows=None):
    """分支/活名 → 作者引擎：优先 tally.jsonl（有 br、job），再看 cost 收工行的作者记录。"""
    by_branch, by_job = {}, {}

    def put(mp, key, eng):
        if key and eng:
            mp[str(key).strip()] = eng

    tally = jsonl_rows(os.path.join(root, "_tmp", "factory", "tally.jsonl"))
    for d in tally:
        if str(d.get("role") or "") != "作者":
            continue
        eng = clean(d.get("engine"))
        if not eng:
            continue
        put(by_branch, d.get("br"), eng)
        put(by_branch, normalize_branch_key(d.get("br")), eng)
        put(by_job, d.get("job"), eng)
    if cost_rows is None:
        cost_rows = read_cost_rows(root)
    for r in cost_rows:
        if r.get("ph") == "start" or r.get("role") != "作者" or not r.get("engine"):
            continue
        put(by_branch, r.get("br"), r["engine"])
        put(by_branch, normalize_branch_key(r.get("br")), r["engine"])
        put(by_job, r.get("job"), r["engine"])
    return {"branch": by_branch, "job": by_job}


def resolve_author_engine(entry, maps):
    br = str(entry.get("branch") or "")
    job = str(entry.get("job") or "")
    cands = [br, normalize_branch_key(br)]
    if br.startswith("factory-"):
        cands.append(br[len("factory-"):])
    if br.startswith("factory/"):
        cands.append(br[len("factory/"):])
    cands.append(job)
    thing = job
    for suf in ("-验收", "-审查", "-accept", "-review"):
        if thing.endswith(suf):
            thing = thing[:-len(suf)]
            break
    if thing and thing != job:
        cands.append(thing)
    for key in cands:
        if key and key in maps["branch"]:
            return maps["branch"][key]
    for key in cands:
        if key and key in maps["job"]:
            return maps["job"][key]
    return ""


def project_snapshot(root, t0, t1, now):
    """一个项目的窗口快照：只读账本，不改文件。"""
    fd = os.path.join(root, "_tmp", "factory")
    name = clean(os.path.basename(os.path.normpath(root)))
    rows = read_cost_rows(root)
    ends = [r for r in rows if r.get("ph") != "start"]
    inwin = [r for r in ends if t0 <= r["t"] <= t1]
    maps = author_engine_maps(root, rows)
    acc_raw = read_accept_rows(root)
    entries = first_acceptances(acc_raw, since=t0, until=t1)
    for e in entries:
        e["project"] = name
        e["root"] = root
        e["author_engine"] = resolve_author_engine(e, maps)
    rework = {}
    for cols in acc_raw:
        if accept_skipped(cols):
            continue
        t = epoch(cols[0]) if cols and cols[0] else None
        if t is None or not (t0 <= t <= t1):
            continue
        br = cols[2] if len(cols) > 2 else ""
        if not br:
            continue
        if len(cols) > 4 and cols[4] != "VERIFIED":
            rework[br] = rework.get(br, 0) + 1
    top_branch, top_count = None, 0
    for br, n in sorted(rework.items(), key=lambda kv: (-kv[1], kv[0])):
        top_branch, top_count = br, n
        break
    return {
        "name": name, "project": name, "root": root,
        "rows": rows, "costs": inwin, "accepts": acc_raw,
        "accept_entries": entries, "author_map": maps,
        "landed": count_tsv_window(os.path.join(fd, "landed.tsv"), t0, t1),
        "bypass": count_tsv_window(os.path.join(fd, "bypass.tsv"), t0, t1),
        "handoff_gaps": handoff_gaps(rows, t0, t1),
        "rework": rework, "top_rework_branch": top_branch, "top_rework_count": top_count,
    }


def _engine_names(projects, acc_raw_by_project, now):
    names = set()
    for p in projects:
        for r in p["costs"]:
            if r.get("engine"):
                names.add(r["engine"])
        for e in p["accept_entries"]:
            if e.get("engine"):
                names.add(e["engine"])
            if e.get("author_engine"):
                names.add(e["author_engine"])
    for p in projects:
        for cols in p["accepts"]:
            if accept_skipped(cols):
                continue
            t = epoch(cols[0]) if cols and cols[0] else None
            if t is None:
                continue
            if len(cols) > 3 and cols[3]:
                names.add(clean(cols[3]))
    try:
        for n in os.listdir(os.path.join(fac_home(), "cooldown")):
            if os.path.isfile(os.path.join(fac_home(), "cooldown", n)):
                names.add(clean(n))
    except OSError:
        pass
    names.discard("")
    return sorted(names)


def snapshot(roots, now=None, days=7.0, project=None):
    """统一复盘快照：fac report --json 与 board 数据 API 共用这一份。"""
    now = time.time() if now is None else float(now)
    try:
        days = float(days)
    except (TypeError, ValueError):
        days = 7.0
    if days <= 0 or not math.isfinite(days):
        days = 7.0
    t0 = now - days * DAY_S
    t1 = now + 1.0
    if roots is None:
        roots = registered_roots()
    seen, clean_roots = set(), []
    for r in roots or []:
        if not r:
            continue
        real = os.path.realpath(os.path.abspath(os.path.expanduser(str(r))))
        if real in seen or not os.path.isdir(real):
            continue
        seen.add(real)
        clean_roots.append(real)
    if project:
        clean_roots = [r for r in clean_roots if os.path.basename(os.path.normpath(r)) == project]
    clean_roots.sort(key=lambda r: (os.path.basename(os.path.normpath(r)), r))
    ps = [project_snapshot(r, t0, t1, now) for r in clean_roots]

    all_costs = [r for p in ps for r in p["costs"]]
    total = len(all_costs)
    done = sum(1 for r in all_costs if r.get("rc") == 0)
    buckets = dict((k, 0) for k in FAIL_KINDS)
    for r in all_costs:
        fk = r.get("fail_kind") or ""
        if fk in buckets:
            buckets[fk] += 1
    merged = sum(p["landed"] for p in ps)
    bypass = sum(p["bypass"] for p in ps)
    first_entries = [e for p in ps for e in p["accept_entries"]]
    fp = first_pass_stats(first_entries, entries=True)
    walls = [r.get("wall_s") for r in all_costs]
    gaps = [g for p in ps for g in p["handoff_gaps"]]
    wall_stat = stat_block(walls)
    handoff_stat = stat_block(gaps)
    overview = {
        "total": total, "total_dispatch": total,
        "done": done, "completion_rate": pct(done, total), "rate": pct(done, total),
        "failed": sum(buckets.values()),
        "fail_kind": buckets, "fail_kinds": buckets, "fail_kind_buckets": buckets,
        "merged": merged, "bypass": bypass,
        "first_pass": fp,
        "wall": wall_stat, "handoff": handoff_stat,
        "avg_wall_s": wall_stat["avg_s"], "median_wall_s": wall_stat["median_s"],
        "avg_handoff_s": handoff_stat["avg_s"], "median_handoff_s": handoff_stat["median_s"],
    }

    names = _engine_names(ps, None, now)
    engine_rows = []
    for eng in names:
        erows = [r for r in all_costs if r.get("engine") == eng]
        edone = sum(1 for r in erows if r.get("rc") == 0)
        eb = dict((k, 0) for k in FAIL_KINDS)
        for r in erows:
            fk = r.get("fail_kind") or ""
            if fk in eb:
                eb[fk] += 1
        eentries = [e for e in first_entries if e.get("author_engine") == eng]
        efp = first_pass_stats(eentries, entries=True)
        cool = cooldown_info(eng, now)
        cool_text = format_cooldown(cool["until"], cool["reason"], now) if cool else ""
        wstat = stat_block([r.get("wall_s") for r in erows])
        engine_rows.append({
            "engine": eng, "name": eng,
            "total": len(erows), "done": edone,
            "rate": pct(edone, len(erows)), "success_rate": pct(edone, len(erows)),
            "quota": eb["quota"], "engine_fault": eb["engine_fault"], "timeout": eb[TIMEOUT_KIND],
            "stopped": eb["stopped"], "env": eb["env"], "worker": eb["worker"],
            "fail_kinds": eb, "fail_kind": eb,
            "median_s": wstat["median_s"], "med_s": wstat["median_s"],
            "avg_s": wstat["avg_s"],
            "first_pass": efp,
            "cooldown_until": cool["until"] if cool else None,
            "cooldown_reason": cool["reason"] if cool else "",
            "cooldown_text": cool_text,
        })

    project_rows = []
    for p in ps:
        done_p = sum(1 for r in p["costs"] if r.get("rc") == 0)
        total_p = len(p["costs"])
        fp_p = first_pass_stats(p["accept_entries"], entries=True)
        project_rows.append({
            "project": p["name"], "name": p["name"],
            "total": total_p, "total_dispatch": total_p,
            "done": done_p, "completion_rate": pct(done_p, total_p), "rate": pct(done_p, total_p),
            "merged": p["landed"], "bypass": p["bypass"],
            "first_pass": fp_p,
            "top_rework_branch": p["top_rework_branch"],
            "top_rework_count": p["top_rework_count"],
            "top_rework": ({"branch": p["top_rework_branch"], "count": p["top_rework_count"]}
                           if p["top_rework_branch"] else None),
        })

    return {
        "days": days, "from": iso(t0), "to": iso(now), "now": now,
        "project_names": [p["name"] for p in ps],
        "projects": project_rows, "by_project": project_rows,
        "engines": engine_rows, "by_engine": engine_rows,
        "overview": overview,
    }


build_report = snapshot


def registered_roots():
    try:
        import dispatch  # 延迟导入：report 顶层不依赖 dispatch，避免和它互相 import 成环
        return [r for r in dispatch.read_projects() if os.path.isdir(r)]
    except Exception:
        pass
    path = os.path.join(fac_home(), "dispatch", "projects")
    roots = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.strip()
                if s and not s.startswith("#") and os.path.isdir(s):
                    roots.append(s)
    except OSError:
        pass
    return roots


def current_root():
    try:
        p = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
                           capture_output=True, text=True, timeout=5)
        if p.returncode == 0:
            gd = p.stdout.strip()
            if gd:
                if gd.endswith("/.git") or gd.endswith(os.sep + ".git"):
                    return gd[:-4].rstrip("/")
                parent = os.path.dirname(gd)
                return parent if parent else gd
    except (OSError, subprocess.SubprocessError):
        pass
    return os.getcwd()


def fmt_sec(sec):
    if sec is None:
        return "—"
    try:
        v = float(sec)
    except (TypeError, ValueError):
        return "—"
    if v < 60:
        return "{:g} 秒".format(round(v, 1))
    if v < 3600:
        return "{:g} 分".format(round(v / 60.0, 1))
    return "{:g} 小时 {:g} 分".format(int(v // 3600), int((v % 3600) // 60))


def _section(title):
    return cli_ui.section(title) if cli_ui is not None else "【" + clean(title) + "】"


def _table(headers, rows, width=120):
    safe_rows = [[clean(c) for c in r] for r in rows]
    safe_headers = [clean(h) for h in headers]
    if cli_ui is not None:
        return cli_ui.table(safe_headers, safe_rows, width)
    cols = len(safe_headers)
    lines = ["  ".join(safe_headers)]
    lines += ["  ".join(r + [""] * (cols - len(r))) for r in safe_rows]
    return "\n".join(lines)


def render_text(rep):
    ov = rep.get("overview") or {}
    lines = []
    names = "、".join(rep.get("project_names") or []) or "（没有项目）"
    lines.append("{}：最近 {:g} 天（{} 起，到 {}），项目：{}".format(
        _section("复盘"), rep.get("days") or 0, rep.get("from") or "", rep.get("to") or "", names))
    lines.append("{}".format(_section("总览")))
    if ov.get("total"):
        lines.append("总派工：{} 件（只计收工行）；有效完成：{} 件（{}）".format(
            ov.get("total"), ov.get("done"),
            "—" if ov.get("completion_rate") is None else "{:.1f}%".format(ov.get("completion_rate"))))
        fk = ov.get("fail_kinds") or {}
        lines.append("失败分桶：限流 {}、引擎故障 {}、超时 {}、被停 {}、环境 {}、工人 {}".format(
            fk.get("quota", 0), fk.get("engine_fault", 0), fk.get(TIMEOUT_KIND, 0),
            fk.get("stopped", 0), fk.get("env", 0), fk.get("worker", 0)))
        lines.append("合并：{} 件；绕闸：{} 次".format(ov.get("merged", 0), ov.get("bypass", 0)))
        fp = ov.get("first_pass") or {}
        if fp.get("n"):
            lines.append("单件验收一次过：{}%（{} 件里 {} 件；已剔除环境失败/没结论）".format(
                fp.get("pct"), fp.get("n"), fp.get("passed")))
        else:
            lines.append("单件验收一次过：暂无有效样本（已剔除环境失败/没结论）")
        wall = ov.get("wall") or {}
        ho = ov.get("handoff") or {}
        lines.append("单件耗时：平均 {}，中位 {}（{} 件）；交接耗时：平均 {}，中位 {}（{} 次）".format(
            fmt_sec(wall.get("avg_s")), fmt_sec(wall.get("median_s")), wall.get("n", 0),
            fmt_sec(ho.get("avg_s")), fmt_sec(ho.get("median_s")), ho.get("n", 0)))
    else:
        lines.append("这一段还没有收工记录。")
    lines.append("{}".format(_section("按引擎")))
    erows = []
    for e in rep.get("engines") or []:
        fp = e.get("first_pass") or {}
        erows.append([e.get("engine") or "", str(e.get("total", 0)),
                      "—" if e.get("rate") is None else "{:.1f}%".format(e.get("rate")),
                      str(e.get("quota", 0)), str(e.get("engine_fault", 0)), str(e.get(TIMEOUT_KIND, 0)),
                      fmt_sec(e.get("median_s")),
                      "—" if not fp.get("n") else "{:.1f}%（{}/{}）".format(fp.get("pct"), fp.get("passed"), fp.get("n")),
                      e.get("cooldown_text") or "—"])
    if erows:
        lines.append(_table(["引擎", "件数", "跑成率", "限流", "故障", "超时", "中位耗时", "验收一次过", "冷却"], erows))
    else:
        lines.append("还没有引擎记录。")
    lines.append("{}".format(_section("按项目")))
    prows = []
    for p in rep.get("projects") or []:
        fp = p.get("first_pass") or {}
        prows.append([p.get("project") or "",
                      str(p.get("total_dispatch", p.get("total", 0))),
                      "—" if p.get("completion_rate") is None else "{:.1f}%".format(p.get("completion_rate")),
                      str(p.get("merged", 0)),
                      "—" if not fp.get("n") else "{:.1f}%（{}/{}）".format(fp.get("pct"), fp.get("passed"), fp.get("n")),
                      p.get("top_rework_branch") or "—"])
    if prows:
        lines.append(_table(["项目", "派工", "完成率", "合并", "验收一次过", "返工最多分支"], prows))
    else:
        lines.append("没有项目记录。")
    return "\n".join(lines)


def parse_args(argv):
    opts = {"days": 7.0, "project": "", "all": False, "json": False, "root": ""}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            raise SystemExit("usage")
        if a in ("--all",):
            opts["all"] = True
        elif a in ("--json",):
            opts["json"] = True
        elif a in ("--days", "--project", "--root"):
            if i + 1 >= len(argv):
                raise ValueError("{} 后面要跟一个值".format(a))
            i += 1
            val = argv[i]
            if a == "--days":
                try:
                    d = float(val)
                except ValueError:
                    d = 0.0
                if not (d > 0) or not math.isfinite(d):
                    raise ValueError("天数是个大于 0 的数：{} 认不出".format(val))
                opts["days"] = d
            elif a == "--project":
                if not val.strip():
                    raise ValueError("--project 后面要写项目名")
                opts["project"] = val.strip()
            else:
                opts["root"] = val
        elif a.startswith("--days=") or a.startswith("--project=") or a.startswith("--root="):
            key, val = a.split("=", 1)
            argv = argv[:i] + [key, val] + argv[i + 1:]
            continue
        else:
            raise ValueError("不认识的参数：{}。用法：fac report [--days N] [--project <名>] [--all] [--json] [--root <dir>]".format(a))
        i += 1
    return opts


def main(argv):
    try:
        opts = parse_args(argv)
    except SystemExit:
        print("用法：fac report [--days N] [--project <名>] [--all] [--json] [--root <dir>]")
        return 0
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 2
    roots = []
    if opts["root"]:
        roots.append(opts["root"])
    if opts["all"] or opts["project"]:
        roots += registered_roots()
    if not roots and not opts["all"] and not opts["project"]:
        roots = [current_root()]
    if opts["project"]:
        roots = [r for r in roots if os.path.isdir(r)
                 and os.path.basename(os.path.normpath(os.path.realpath(r))) == opts["project"]]
        if not roots:
            print("没有这个项目：{}".format(opts["project"]), file=sys.stderr)
            return 2
    snap = snapshot(roots, days=opts["days"], project=None)
    if opts["json"]:
        print(json.dumps(snap, ensure_ascii=False, sort_keys=True, indent=2))
    else:
        print(render_text(snap))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
