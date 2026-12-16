#!/usr/bin/env python3
"""厂况页：一页看清工厂现在怎么样。

Input:  在册项目（dispatch.read_projects）、项目队列/泵状态/占用账/费用记录/合并记录、
        本机 ~/.config/factory/probe/ 的只读探测缓存。
Output: 自带样式的静态 HTML（默认 ~/.config/factory/board/index.html，原子替换），或本机 HTTP 服务。
Pos:    `fac board` 的入口；数据来源只读现有文件，不为这一页连远程、不新造采样。
"""
import argparse
import html
import http.server
import json
import math
import os
import re
import socketserver
import statistics
import sys
import tempfile
import threading
import time
import unicodedata
from datetime import datetime, timezone
from urllib.parse import urlsplit

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import dispatch  # noqa: E402
import placing  # noqa: E402
import places as places_mod  # noqa: E402
import pump  # noqa: E402

STALE_S = 30
DEFAULT_PORT = 8790
ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


def fac_home():
    return pump.fac_home()


def default_out():
    return os.path.join(fac_home(), "board", "index.html")


def clean_text(value, limit=None):
    """所有从文件来的文字进页面前都过这里：去 ANSI、去控制字符、压空白、按需截断。"""
    s = ANSI_RE.sub("", str(value if value is not None else ""))
    s = "".join(" " if c in "\r\n\t" else c for c in s)
    s = "".join(c for c in s if unicodedata.category(c)[0] != "C" and c.isprintable())
    s = " ".join(s.split())
    if limit and len(s) > limit:
        s = s[:limit] + "…"
    return s


def esc(value, limit=None):
    return html.escape(clean_text(value, limit), quote=True)


def parse_iso(value):
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        try:
            return float(value)
        except (ValueError, OverflowError):
            return None
    if not isinstance(value, str):
        return None
    s = value.strip()
    if not s:
        return None
    try:
        if s.endswith("Z"):
            s = s[:-1] + "+00:00"
        dt = datetime.fromisoformat(s)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.timestamp()
    except (ValueError, OverflowError, OSError):
        return None


def iso_utc(ts):
    try:
        return datetime.fromtimestamp(float(ts), timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    except (ValueError, OverflowError, OSError):
        return ""


def local_day(ts):
    try:
        return time.strftime("%Y-%m-%d", time.localtime(float(ts)))
    except (ValueError, OverflowError, OSError):
        return ""


def fmt_duration(seconds):
    try:
        sec = int(max(0.0, float(seconds)))
    except (TypeError, ValueError):
        return "—"
    if sec < 60:
        return "{} 秒".format(sec)
    if sec < 3600:
        return "{} 分钟".format(sec // 60)
    if sec < 86400:
        h, m = sec // 3600, (sec % 3600) // 60
        return "{} 小时{}".format(h, " {} 分钟".format(m) if m else "")
    d, h = sec // 86400, (sec % 86400) // 3600
    return "{} 天{}".format(d, " {} 小时".format(h) if h else "")


def fmt_num(x):
    try:
        v = float(x)
    except (TypeError, ValueError):
        return "0"
    if v == int(v):
        return str(int(v))
    return ("%.2f" % v).rstrip("0").rstrip(".")


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError, UnicodeDecodeError):
        return {}


def read_lines(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.readlines()
    except OSError:
        return []


def read_projects_safe():
    roots = []
    try:
        raw = dispatch.read_projects()
    except Exception:
        raw = []
    for r in raw:
        try:
            if r and os.path.isdir(r):
                roots.append(r)
        except OSError:
            continue
    return roots


def read_state(root):
    return read_json(os.path.join(root, ".factory", "pump", "state.json"))


def brief_role(root, job):
    path = os.path.join(root, ".factory", "queue", job, "brief.md")
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for _ in range(40):
                line = f.readline()
                if not line:
                    break
                m = re.match(r"^\s*角色\s*[:：]\s*(\S+)", line)
                if m:
                    return clean_text(m.group(1), 30)
                if not line.strip():
                    break
    except OSError:
        pass
    return ""


def role_text(role):
    role = clean_text(role, 30)
    if role == "作者":
        return "写代码"
    return role or "—"


def read_costs(root):
    out = []
    path = os.path.join(root, "_tmp", "factory", "cost.jsonl")
    for line in read_lines(path):
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except (ValueError, TypeError):
            continue
        if not isinstance(d, dict):
            continue
        t = parse_iso(d.get("t"))
        if t is None:
            continue
        job = clean_text(d.get("job"))
        engine = clean_text(d.get("engine"))
        role = clean_text(d.get("role"))
        host = clean_text(d.get("host"))
        if not job:
            continue
        try:
            wall = float(d.get("wall_s") or 0)
            if not math.isfinite(wall) or wall < 0:
                wall = 0.0
        except (TypeError, ValueError):
            wall = 0.0
        raw_rc = d.get("rc", 1)
        try:
            rc_ok = int(raw_rc) == 0
        except (TypeError, ValueError):
            rc_ok = str(raw_rc).strip() == "0"
        out.append({"project": clean_text(os.path.basename(root)), "root": root, "t": t,
                    "job": job, "engine": engine, "role": role, "host": host,
                    "wall_s": wall, "rc_ok": rc_ok})
    return out


def read_landed(root):
    out = []
    path = os.path.join(root, "_tmp", "factory", "landed.tsv")
    for line in read_lines(path):
        line = line.rstrip("\r\n")
        if not line.strip():
            continue
        parts = line.split("\t")
        if len(parts) < 3:
            continue
        t = parse_iso(parts[0])
        branch = clean_text(parts[2])
        if t is None or not branch:
            continue
        out.append({"project": clean_text(os.path.basename(root)), "root": root,
                    "t": t, "branch": branch})
    return out


def read_quota_waits(root):
    """返回 (在等的, 没人等了的)。坏行跳过，不拖垮整页。"""
    alive_rows, dead_rows = [], []
    d = os.path.join(root, "_tmp", "factory", "quota-wait")
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return alive_rows, dead_rows
    for name in names:
        if name.startswith("."):
            continue
        p = os.path.join(d, name)
        if not os.path.isfile(p):
            continue
        try:
            with open(p, encoding="utf-8", errors="replace") as f:
                parts = f.read().rstrip("\n").split("\t")
            if len(parts) < 4:
                continue
            int(parts[0])
            int(parts[1])
        except (OSError, ValueError, IndexError):
            continue
        try:
            until = int(parts[0])
            if not 0 < until < 10 ** 10:
                continue
        except (TypeError, ValueError):
            continue
        job = clean_text(parts[3]) or clean_text(name.split("@")[0])
        engine = clean_text(parts[2])
        try:
            mtime = os.path.getmtime(p)
        except OSError:
            mtime = 0.0
        row = {"project": clean_text(os.path.basename(root)), "root": root,
               "job": job, "engine": engine, "since": mtime}
        try:
            alive = placing.quota_row_alive(parts)
        except Exception:
            alive = False
        (alive_rows if alive else dead_rows).append(row)
    return alive_rows, dead_rows


def probe_cpu(name, conn="", typ=""):
    """只读探测缓存里的总核数；不创建目录、不探测、不连远程。"""
    home = fac_home()
    probe = os.path.join(home, "probe")
    if not os.path.isdir(probe):
        return None
    key = str(name or "").replace("/", "_")
    if typ and typ not in places_mod.TYPES:
        key += "__" + str(typ)
        if conn:
            key += "__" + re.sub(r"[^A-Za-z0-9_.-]+", "_", str(conn))
    candidates = [os.path.join(probe, key)]
    if not typ:
        try:
            candidates += [os.path.join(probe, n) for n in sorted(os.listdir(probe))
                           if n.startswith(key + "__")]
        except OSError:
            pass
    for path in candidates:
        try:
            with open(path, encoding="utf-8") as f:
                d = json.load(f)
        except (OSError, ValueError, UnicodeDecodeError):
            continue
        if not isinstance(d, dict):
            continue
        facts = d.get("facts")
        if not isinstance(facts, dict):
            facts = {}
            for part in ("static", "dynamic"):
                if isinstance(d.get(part), dict):
                    facts.update(d[part])
        cpu = facts.get("cpu")
        try:
            v = float(cpu)
            if math.isfinite(v) and v > 0:
                return v
        except (TypeError, ValueError):
            continue
    return None


def collect(now=None):
    now = float(now if now is not None else time.time())
    roots = read_projects_safe()
    weights = {}
    try:
        weights = dispatch.read_shares()
    except Exception:
        weights = {}
    today = local_day(now)
    cut7 = now - 7 * 86400

    costs, landed = [], []
    per_project = {}
    alerts = []
    waiting_rows = []

    alive = None
    try:
        alive = dispatch.dispatch_alive()
    except Exception:
        alive = None
    if roots and not alive:
        since = None
        try:
            parts = open(dispatch.alive_path(), encoding="utf-8").read().split()
            if len(parts) >= 3:
                since = float(parts[2])
        except (OSError, ValueError, UnicodeDecodeError):
            since = None
        alerts.append({"project": "全部项目", "job": "调度室",
                       "why": "调度室没在跑", "since": since})

    for root in roots:
        proj = clean_text(os.path.basename(root))
        try:
            q = dispatch.queue_entries(root)
        except Exception:
            q = []
        try:
            psum = dispatch.project_summary(root, weights)
        except Exception:
            psum = {}
        try:
            held_lines = [str(x).strip() for x in dispatch.held(root)]
        except Exception:
            held_lines = []
        st = read_state(root)
        sus = st.get("suspended") if isinstance(st.get("suspended"), dict) else {}
        wai = st.get("waiting") if isinstance(st.get("waiting"), dict) else {}
        fl = st.get("inflight") if isinstance(st.get("inflight"), dict) else {}

        p_costs = read_costs(root)
        p_landed = read_landed(root)
        costs += p_costs
        landed += p_landed
        per_project[proj] = {"name": proj, "root": root, "costs": p_costs,
                             "landed": p_landed, "queued": psum.get("queued", len(q))}

        # 停着的、排着的
        for name, mt in q:
            n = clean_text(name)
            if isinstance(sus.get(name), dict):
                why = clean_text(sus[name].get("reason") or "没写原因") or "没写原因"
                alerts.append({"project": proj, "job": n, "why": "停着：" + why, "since": mt})
            why = ""
            if isinstance(sus.get(name), dict):
                why = clean_text(sus[name].get("reason") or "没写原因") or "没写原因"
            elif wai.get(name) and name not in fl:
                why = clean_text(wai.get(name))
                if why.startswith("等依赖 "):
                    why = "等 " + "、".join(
                        x + ("（在跑）" if x in fl else "") for x in why[4:].split("、") if x) + " 先做完"
            elif name in fl:
                continue
            waiting_rows.append({"project": proj, "root": root, "job": n,
                                 "role": brief_role(root, name), "why": why or "排着",
                                 "since": mt, "kind": "queue"})
        try:
            aq, dq = read_quota_waits(root)
        except Exception:
            aq, dq = [], []
        for row in aq:
            waiting_rows = [w for w in waiting_rows
                            if not (w["project"] == proj and w["job"] == row["job"] and w["kind"] == "queue")]
            waiting_rows.append({"project": proj, "root": root, "job": row["job"],
                                 "role": "", "engine": row["engine"],
                                 "why": "等 {} 额度恢复".format(row["engine"] or "工人"),
                                 "since": row["since"], "kind": "quota"})
        for row in dq:
            alerts.append({"project": proj, "job": row["job"],
                           "why": "等额度没人等了（{} 额度用完）".format(row["engine"] or "工人"),
                           "since": row["since"]})
        # 直接读文件漏了（比如以后文件格式变了）时，用 dispatch.held 的文字兜底
        have = {(a["project"], a["job"], a["why"].split("：", 1)[0]) for a in alerts}
        for line in held_lines:
            if line.startswith("等额度的 ") and "没人等了" in line:
                rest = line[len("等额度的 "):]
                job = rest.split(" 没人等了", 1)[0].strip()
                if (proj, clean_text(job), "等额度") not in have and (proj, clean_text(job), "等额度没人等了") not in have:
                    if not any(a["project"] == proj and a["job"] == clean_text(job) for a in alerts):
                        alerts.append({"project": proj, "job": clean_text(job),
                                       "why": "等额度没人等了", "since": None})
            elif line.startswith("停着："):
                rest = line[len("停着："):]
                if "，" in rest:
                    job, why = rest.split("，", 1)
                    if not any(a["project"] == proj and a["job"] == clean_text(job) for a in alerts):
                        alerts.append({"project": proj, "job": clean_text(job),
                                       "why": "停着：" + clean_text(why), "since": None})

    # 正在跑：标着保留、进程已经没了的占用不算在跑（和 pump.active_project_leases 同一判断）
    running = []
    try:
        raw_leases = placing.read_leases()
        leases = placing.active_leases(raw_leases)
    except Exception:
        leases = []
    for x in leases:
        if not isinstance(x, dict):
            continue
        try:
            alive_proc = placing.process_alive(x.get("pid", 0), x.get("proc_start", ""))
        except Exception:
            alive_proc = False
        if x.get("held") and not alive_proc:
            continue
        job = clean_text(x.get("job"))
        proj = clean_text(x.get("project"))
        if not job and not proj:
            continue
        try:
            cpu = float(x.get("cpu") or 0)
            if not math.isfinite(cpu) or cpu < 0:
                cpu = 0.0
        except (TypeError, ValueError):
            cpu = 0.0
        try:
            ts = float(x.get("ts") or 0)
            if not math.isfinite(ts) or ts <= 0:
                ts = now
        except (TypeError, ValueError):
            ts = now
        running.append({"project": proj or "—", "job": job or "—",
                        "role": clean_text(x.get("role")), "engine": clean_text(x.get("engine")),
                        "place": clean_text(x.get("place")), "place_type": clean_text(x.get("place_type")),
                        "conn": clean_text(x.get("conn")), "cpu": cpu, "since": ts})

    # 同一件既在队列里又有活进程时，不在“在等”里重复列
    running_keys = {(r["project"], r["job"]) for r in running}
    waiting = []
    seen_wait = set()
    for r in waiting_rows:
        key = (r["project"], r["job"])
        if key in running_keys or key in seen_wait:
            continue
        seen_wait.add(key)
        waiting.append(r)

    # 机器名字和总核数：登记表 + 占用账；总核数只读缓存
    registered = {}
    try:
        for p in places_mod.read_places():
            registered[p.get("name")] = p
    except Exception:
        registered = {}
    machine_names = set(registered)
    machine_names.update(r["place"] for r in running if r["place"])
    machines = []
    for name in sorted(machine_names):
        p = registered.get(name) or {}
        rows = [r for r in running if r["place"] == name]
        used = sum(r["cpu"] for r in rows)
        typ = p.get("type") or (rows[0]["place_type"] if rows else "")
        conn = p.get("conn") or (rows[0]["conn"] if rows else "")
        total = probe_cpu(name, conn, typ)
        if total is None and rows:
            total = probe_cpu(name, rows[0]["conn"], rows[0]["place_type"])
        machines.append({"name": name, "display": "本机" if name == "local" else name,
                         "running": len(rows), "used": used, "total": total})

    # 汇总
    today_done = sum(1 for c in costs if c["rc_ok"] and local_day(c["t"]) == today)
    today_merged = sum(1 for l in landed if local_day(l["t"]) == today)
    summary = {"running": len(running), "waiting": len(waiting),
               "today_done": today_done, "today_merged": today_merged, "now": now}

    # 近 24 小时：当前小时往前 24 个整点桶
    hour_floor = math.floor(now / 3600.0) * 3600.0
    buckets = []
    intervals = []
    for c in costs:
        if c["t"] <= now + 1 and c["wall_s"] > 0:
            intervals.append((c["t"] - c["wall_s"], c["t"]))
    for r in running:
        if r["since"] <= now + 1:
            # 在跑到现在还没停：当前时刻要算进去（用 now+1 当右端，避免 sample < end 把现在漏掉）
            intervals.append((r["since"], now + 1.0))
    for i in range(23, -1, -1):
        t0 = hour_floor - i * 3600.0
        t1 = t0 + 3600.0
        in_bucket = [c for c in costs if t0 <= c["t"] < t1 and c["t"] <= now + 1]
        done = sum(1 for c in in_bucket if c["rc_ok"])
        failed = len(in_bucket) - done
        sample = min(t1, now)
        conc = sum(1 for a, b in intervals if a <= sample < b)
        buckets.append({"t0": t0, "t1": t1, "done": done, "failed": failed, "conc": conc})
    charts = {"buckets": buckets,
              "done_total": sum(b["done"] for b in buckets),
              "failed_total": sum(b["failed"] for b in buckets),
              "max_conc": max([b["conc"] for b in buckets] or [0])}

    # 近 7 天按项目 / 按工人
    def summarize(rows):
        total = len(rows)
        done = sum(1 for r in rows if r["rc_ok"])
        vals = [r["wall_s"] for r in rows]
        med = statistics.median(vals) if vals else None
        rate = "件数太少" if total < 5 else "{:.0f}%".format(100.0 * done / total)
        return done, total, rate, med

    pnames = set(per_project)
    pnames.update(c["project"] for c in costs)
    pnames.update(r["project"] for r in running if r["project"] and r["project"] != "—")
    pnames.update(r["project"] for r in waiting if r["project"] and r["project"] != "—")
    project_table = []
    for pname in sorted(pnames):
        info = per_project.get(pname) or {"costs": [], "landed": []}
        rows = [c for c in info.get("costs", []) if cut7 <= c["t"] <= now + 1]
        done, total, rate, med = summarize(rows)
        merged = sum(1 for l in info.get("landed", []) if cut7 <= l["t"] <= now + 1)
        project_table.append({"name": pname, "done": done, "total": total,
                              "merged": merged, "rate": rate, "median": med})

    # 每个项目里 landed 的分支键对回活的记录，再归到工人
    merged_by_engine = {}
    for pname, info in per_project.items():
        p_costs = info.get("costs", [])
        for l in info.get("landed", []):
            if not (cut7 <= l["t"] <= now + 1):
                continue
            key = l["branch"]
            bare = key[len("factory-"):] if key.startswith("factory-") else ""
            cands = [c for c in p_costs if c["job"] == key or "factory-" + c["job"] == key
                     or (bare and c["job"] == bare)]
            if not cands:
                continue
            best = max(cands, key=lambda c: c["t"])
            eng = best.get("engine") or "—"
            merged_by_engine[eng] = merged_by_engine.get(eng, 0) + 1

    wnames = set(c["engine"] or "—" for c in costs if cut7 <= c["t"] <= now + 1)
    wnames.update(merged_by_engine)
    worker_table = []
    for eng in wnames:
        rows = [c for c in costs if (c["engine"] or "—") == eng and cut7 <= c["t"] <= now + 1]
        done, total, rate, med = summarize(rows)
        worker_table.append({"name": eng, "done": done, "total": total,
                             "merged": merged_by_engine.get(eng, 0), "rate": rate, "median": med})
    worker_table.sort(key=lambda r: (-r["total"], r["name"]))

    alerts.sort(key=lambda a: (a["project"], a["job"]))
    return {"now": now, "summary": summary, "alerts": alerts, "machines": machines,
            "running": running, "waiting": waiting, "charts": charts,
            "project_table": project_table, "worker_table": worker_table,
            "has_projects": bool(roots), "disp_alive": bool(alive)}


# ---------- HTML ----------

CSS = """
:root{color-scheme:light dark;--bg:#fff;--ink:#161616;--muted:#6b6b6b;--line:#e8e8e8;--soft:#b8b8b8;--accent:#b43a1e;--bar-light:#cfcfcf;--bar-light-accent:#e6b3a6}
@media (prefers-color-scheme:dark){:root{--bg:#101010;--ink:#ededed;--muted:#9a9a9a;--line:#282828;--soft:#565656;--accent:#f08a68;--bar-light:#4a4a4a;--bar-light-accent:#6f3d30}}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--ink);font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Hiragino Sans GB","Microsoft YaHei",sans-serif;font-size:16px;line-height:1.5;font-variant-numeric:tabular-nums}
main{max-width:1080px;margin:0 auto;padding:34px 20px 64px}
head,header{display:block}
h1{font-size:1.7rem;line-height:1.35;font-weight:600;letter-spacing:-.01em;margin:0 0 .35rem}
h2{font-size:1.05rem;font-weight:600;margin:2.2rem 0 .7rem}
h3{font-size:.95rem;font-weight:600;margin:1.2rem 0 .45rem;color:var(--muted)}
p{margin:.35rem 0}
.num{color:var(--accent);font-weight:600}
.updated{font-size:.82rem;color:var(--muted)}
.muted{color:var(--muted)}
.small{font-size:.85rem}
.alerts{margin:.2rem 0 0;padding:0;list-style:none}
.alerts li{padding:.28rem 0;overflow-wrap:anywhere}
.alerts li .why{color:var(--accent)}
.alerts .none{color:var(--muted)}
table{width:100%;border-collapse:collapse;font-size:.92rem}
th{font-weight:500;color:var(--muted);text-align:left;padding:.2rem .7rem .35rem 0;white-space:nowrap}
td{text-align:left;vertical-align:top;padding:.46rem .7rem .46rem 0;overflow-wrap:anywhere}
tr+tr>td{border-top:1px solid var(--line)}
tr.group-row>td{border-top:1px solid var(--line);color:var(--muted);font-size:.82rem;padding-top:.62rem}
tr.group-row:first-child>td{border-top:0}
td.time{white-space:nowrap}
.meter{display:inline-block;width:104px;height:5px;background:var(--line);vertical-align:middle;margin-left:.55rem;overflow:hidden}
.meter span{display:block;height:100%;background:var(--ink)}
.meter.over span{background:var(--accent)}
.charts{max-width:760px}
.chart{margin:.15rem 0 .65rem}
.chart svg{display:block;width:100%;height:auto;overflow:visible}
.chart text{fill:var(--muted);font-size:8px;font-family:inherit}
.chart .bar-done{fill:var(--ink)}
.chart .bar-done.now{fill:var(--accent)}
.chart .bar-fail{fill:var(--bar-light)}
.chart .bar-fail.now{fill:var(--bar-light-accent)}
.chart .conc{fill:none;stroke:var(--ink);stroke-width:1.2;vector-effect:non-scaling-stroke}
.chart .conc-now{fill:var(--accent);stroke:none}
.chart .hit{fill:transparent;cursor:pointer}
.chart .grid{stroke:var(--line);stroke-width:.6;vector-effect:non-scaling-stroke}
.tip{position:fixed;z-index:9;max-width:300px;padding:.38rem .55rem;background:var(--bg);color:var(--ink);border:1px solid var(--line);font-size:.8rem;line-height:1.4;pointer-events:none;display:none;white-space:normal;overflow-wrap:anywhere}
.tip.show{display:block}
details{margin-top:.55rem}
summary{cursor:pointer;color:var(--muted);font-size:.88rem}
details table{margin-top:.4rem}
ul.plain{margin:.2rem 0;padding-left:1.1rem}
@media (max-width:620px){
 main{padding:24px 16px 48px}
 h1{font-size:1.4rem}
 th{white-space:normal;font-size:.8rem;padding-right:.35rem}
 td{padding-right:.35rem;font-size:.86rem}
 table.stack,table.stack tbody,table.stack tr,table.stack td{display:block;width:100%}
 table.stack thead{display:none}
 table.stack tr{padding:.52rem 0}
 table.stack tr+tr{border-top:1px solid var(--line)}
 table.stack td{border:0!important;padding:0;display:inline;margin-right:.7em}
 table.stack td::before{content:attr(data-label) "：";color:var(--muted)}
 table.stack td.time::before{content:none}
 table.stack td.job{display:block;font-weight:600;margin:0 0 .1rem}
 table.stack td.job::before{content:none}
 table.stack tr.group-row{padding:.45rem 0 0}
 table.stack tr.group-row td{display:block;font-size:.8rem;color:var(--muted)}
 table.stack tr.group-row td::before{content:none}
 .meter{width:84px}
}
"""

JS = r"""
(function(){
  function pad(n){return n<10?'0'+n:''+n;}
  function fmtDate(s,kind){
    var d=new Date(s); if(isNaN(d.getTime()))return s;
    var y=d.getFullYear(),m=pad(d.getMonth()+1),day=pad(d.getDate()),hh=pad(d.getHours()),mm=pad(d.getMinutes());
    if(kind==='hour')return hh+':'+mm;
    if(kind==='day')return m+'-'+day+' '+hh+':'+mm;
    if(kind==='time')return y+'-'+m+'-'+day+' '+hh+':'+mm;
    return y+'-'+m+'-'+day+' '+hh+':'+mm;
  }
  function localize(root){
    (root||document).querySelectorAll('time[data-utc]').forEach(function(el){
      var s=el.getAttribute('data-utc'); if(!s)return;
      el.textContent=fmtDate(s,el.getAttribute('data-kind')||'time');
      el.removeAttribute('title');
    });
    (root||document).querySelectorAll('[data-utc-label]').forEach(function(el){
      var s=el.getAttribute('data-utc-label'); if(!s)return;
      el.textContent=fmtDate(s,el.getAttribute('data-kind')||'hour');
    });
  }
  function tipText(el){
    var kind=el.getAttribute('data-kind');
    var s=el.getAttribute('data-utc')||'';
    if(kind==='bar')return fmtDate(s,'day')+' 做完 '+el.getAttribute('data-done')+' 件，没做成 '+el.getAttribute('data-fail')+' 件';
    if(kind==='line')return fmtDate(s,'day')+' 同时在跑 '+el.getAttribute('data-conc')+' 件';
    return s;
  }
  var tip=document.getElementById('tip');
  function showTip(el,x,y){
    if(!tip)return;
    tip.textContent=tipText(el); tip.classList.add('show');
    var w=tip.offsetWidth||220,h=tip.offsetHeight||40;
    var left=Math.max(8,Math.min((window.innerWidth||390)-w-8,x+10));
    var top=y-h-12; if(top<8)top=y+14;
    tip.style.left=left+'px'; tip.style.top=top+'px';
  }
  function hideTip(){if(tip)tip.classList.remove('show');}
  document.querySelectorAll('.chart .hit').forEach(function(el){
    el.addEventListener('mouseenter',function(e){showTip(el,e.clientX,e.clientY);});
    el.addEventListener('mousemove',function(e){showTip(el,e.clientX,e.clientY);});
    el.addEventListener('mouseleave',hideTip);
    el.addEventListener('click',function(e){e.preventDefault();showTip(el,e.clientX,e.clientY);});
    el.addEventListener('keydown',function(e){if(e.key==='Enter'||e.key===' '){e.preventDefault();showTip(el,el.getBoundingClientRect().left,el.getBoundingClientRect().top);}});
  });
  document.addEventListener('click',function(e){if(!e.target.classList||!e.target.classList.contains('hit'))hideTip();});
  localize(document);
  var timer=null;
  function schedule(){
    if(timer){clearTimeout(timer);timer=null;}
    if(document.visibilityState==='visible'){
      timer=setTimeout(function(){ if(document.visibilityState==='visible')location.reload(); },60000);
    }
  }
  document.addEventListener('visibilitychange',schedule);
  schedule();
})();
"""


def _time_el(ts, kind="time", fallback_kind=None):
    s = iso_utc(ts)
    if kind == "hour":
        txt = time.strftime("%H:%M UTC", time.gmtime(ts))
    elif kind == "day":
        txt = time.strftime("%m-%d %H:%M UTC", time.gmtime(ts))
    else:
        txt = time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(ts))
    return '<time data-utc="{}" data-kind="{}">{}</time>'.format(esc(s), esc(kind), esc(txt))


def _render_alerts(data):
    alerts = data.get("alerts") or []
    if not alerts:
        return '<p class="muted">没有要你处理的</p>'
    out = ['<ul class="alerts">']
    now = data["now"]
    for a in alerts:
        dur = fmt_duration(now - a["since"]) if a.get("since") else "—"
        out.append('<li>{} · {} · <span class="why">{}</span> · 已停 {}</li>'.format(
            esc(a.get("project")), esc(a.get("job")), esc(a.get("why")), esc(dur)))
    out.append("</ul>")
    return "".join(out)


def _render_machines(data):
    machines = data.get("machines") or []
    if not machines:
        return '<p class="muted">还没有登记机器。</p>'
    out = ['<table><thead><tr><th>机器</th><th>在跑</th><th>占核</th></tr></thead><tbody>']
    for m in machines:
        used = fmt_num(m["used"])
        total = m.get("total")
        if total:
            ratio = min(100.0, max(0.0, m["used"] * 100.0 / total))
            over = m["used"] > total + 1e-9
            cell = '{} / {} 核<span class="meter{}"><span style="width:{:.1f}%"></span></span>'.format(
                esc(used), esc(fmt_num(total)), " over" if over else "", ratio)
        else:
            cell = '{} 核'.format(esc(used))
        out.append('<tr><td>{}</td><td>{}</td><td>{}</td></tr>'.format(
            esc(m.get("display") or m.get("name")), esc(m.get("running", 0)), cell))
    out.append("</tbody></table>")
    return "".join(out)


def _render_jobs(data):
    running = data.get("running") or []
    waiting = data.get("waiting") or []
    rows = []
    order = []
    by_proj = {}
    for r in running:
        by_proj.setdefault(r["project"], []).append(("run", r))
        if r["project"] not in order:
            order.append(r["project"])
    for r in waiting:
        by_proj.setdefault(r["project"], []).append(("wait", r))
        if r["project"] not in order:
            order.append(r["project"])
    # 项目归在一起：运行中的按开始早晚，等着的按等了多久
    now = data["now"]
    for pname in sorted(order):
        items = by_proj[pname]
        items.sort(key=lambda x: (0 if x[0] == "run" else 1,
                                  x[1]["since"] if x[0] == "run" else -x[1]["since"]))
        for kind, r in items:
            if kind == "run":
                when = fmt_duration(now - r["since"])
                rows.append({"project": pname, "job": r["job"],
                             "role": role_text(r.get("role")),
                             "engine": r.get("engine") or "—",
                             "place": "本机" if r.get("place") == "local" else (r.get("place") or "—"),
                             "last": "已跑 " + when})
            else:
                when = fmt_duration(now - r["since"]) if r.get("since") else "—"
                who = (r.get("engine") or "—") if r.get("kind") == "quota" else "—"
                rows.append({"project": pname, "job": r["job"],
                             "role": role_text(r.get("role")),
                             "engine": who, "place": "—",
                             "last": "等：{} · 已等 {}".format(r.get("why") or "排着", when)})
    if not rows:
        return '<p class="muted">没有在跑或等着的活。</p>'

    def table_for(sub_rows, include_group=True):
        out = ['<table class="stack"><thead><tr><th>活</th><th>项目</th><th>做什么</th>'
               '<th>谁在做</th><th>在哪台</th><th>多久了 / 等什么</th></tr></thead><tbody>']
        cur = None
        for r in sub_rows:
            if include_group and r["project"] != cur:
                cur = r["project"]
                n_run = sum(1 for x in rows if x["project"] == cur and x["last"].startswith("已跑 "))
                n_wait = sum(1 for x in rows if x["project"] == cur and x["last"].startswith("等："))
                out.append('<tr class="group-row"><td colspan="6">{} · {} 件在跑，{} 件在等</td></tr>'.format(
                    esc(cur), n_run, n_wait))
            out.append(
                '<tr>'
                '<td class="job" data-label="活">{}</td>'
                '<td data-label="项目">{}</td>'
                '<td data-label="做什么">{}</td>'
                '<td data-label="谁在做">{}</td>'
                '<td data-label="在哪台">{}</td>'
                '<td class="time" data-label="">{}</td>'
                '</tr>'.format(esc(r["job"]), esc(r["project"]), esc(r["role"]),
                               esc(r["engine"]), esc(r["place"]), esc(r["last"])))
        out.append("</tbody></table>")
        return "".join(out)

    first, rest = rows[:20], rows[20:]
    out = [table_for(first)]
    if rest:
        out.append('<details><summary>还有 {} 行，点开看</summary>{}</details>'.format(
            len(rest), table_for(rest, include_group=False)))
    return "".join(out)


def _svg_bar_chart(data):
    buckets = data["charts"]["buckets"]
    max_total = max([b["done"] + b["failed"] for b in buckets] or [0])
    ytop = max(1, max_total)
    W, H = 360.0, 112.0
    left, right, top, bottom = 26.0, 6.0, 8.0, 20.0
    pw, ph = W - left - right, H - top - bottom
    slot = pw / 24.0
    bw = max(2.0, slot - 2.2)
    out = ['<svg viewBox="0 0 360 112" role="img" aria-label="近 24 小时每小时做完的件数和同时在跑件数">']
    # y grid + ticks
    for frac in (0.0, 0.5, 1.0):
        val = int(round(ytop * frac))
        y = top + ph * (1 - frac)
        out.append('<line class="grid" x1="{}" y1="{:.1f}" x2="{}" y2="{:.1f}"/>'.format(
            fmt_num(left), y, fmt_num(W - right), y))
        out.append('<text x="{}" y="{:.1f}" text-anchor="end">{}</text>'.format(
            fmt_num(left - 3), y + 2.5, val))
    for i, b in enumerate(buckets):
        x = left + i * slot + (slot - bw) / 2.0
        done, failed = b["done"], b["failed"]
        total = done + failed
        h_total = ph * total / ytop
        h_fail = ph * failed / ytop
        h_done = ph * done / ytop
        y_base = top + ph
        now_cls = " now" if i == 23 else ""
        if failed:
            out.append('<rect class="bar-fail{}" x="{:.2f}" y="{:.2f}" width="{:.2f}" height="{:.2f}"/>'.format(
                now_cls, x, y_base - h_total, bw, h_fail))
        if done:
            out.append('<rect class="bar-done{}" x="{:.2f}" y="{:.2f}" width="{:.2f}" height="{:.2f}"/>'.format(
                now_cls, x, y_base - h_done, bw, h_done))
        iso = iso_utc(b["t0"])
        fallback = "{} UTC 做完 {} 件，没做成 {} 件".format(
            time.strftime("%m-%d %H:%M", time.gmtime(b["t0"])), done, failed)
        out.append('<rect class="hit" x="{:.2f}" y="{:.2f}" width="{:.2f}" height="{:.2f}" tabindex="0" '
                   'data-kind="bar" data-utc="{}" data-done="{}" data-fail="{}"><title>{}</title></rect>'.format(
                       left + i * slot, top, slot, ph, esc(iso), done, failed, esc(fallback)))
    out.append("</svg>")
    return "".join(out)


def _svg_line_chart(data):
    buckets = data["charts"]["buckets"]
    max_conc = max([b["conc"] for b in buckets] or [0])
    ytop = max(1, max_conc)
    W, H = 360.0, 100.0
    left, right, top, bottom = 26.0, 6.0, 8.0, 20.0
    pw, ph = W - left - right, H - top - bottom
    slot = pw / 24.0
    out = ['<svg viewBox="0 0 360 100" role="img" aria-label="近 24 小时同时在跑的件数">']
    for frac in (0.0, 0.5, 1.0):
        val = int(round(ytop * frac))
        y = top + ph * (1 - frac)
        out.append('<line class="grid" x1="{}" y1="{:.1f}" x2="{}" y2="{:.1f}"/>'.format(
            fmt_num(left), y, fmt_num(W - right), y))
        out.append('<text x="{}" y="{:.1f}" text-anchor="end">{}</text>'.format(
            fmt_num(left - 3), y + 2.5, val))
    pts = []
    for i, b in enumerate(buckets):
        x = left + (i + 0.5) * slot
        y = top + ph * (1 - b["conc"] / ytop)
        pts.append("{:.2f},{:.2f}".format(x, y))
    out.append('<polyline class="conc" points="{}"/>'.format(" ".join(pts)))
    # current point accent
    if buckets:
        b = buckets[-1]
        x = left + 23.5 * slot
        y = top + ph * (1 - b["conc"] / ytop)
        out.append('<circle class="conc-now" cx="{:.2f}" cy="{:.2f}" r="2.4"/>'.format(x, y))
    # x labels shared
    for i in (0, 6, 12, 18, 23):
        b = buckets[i]
        x = left + (i + 0.5) * slot
        iso = iso_utc(b["t0"])
        fb = time.strftime("%H:00 UTC", time.gmtime(b["t0"]))
        out.append('<text x="{:.2f}" y="{:.1f}" text-anchor="{}" data-utc-label="{}" data-kind="hour">{}</text>'.format(
            x, H - 5, "start" if i == 0 else ("end" if i == 23 else "middle"), esc(iso), esc(fb)))
    for i, b in enumerate(buckets):
        iso = iso_utc(b["t0"])
        fb = "{} UTC 同时在跑 {} 件".format(time.strftime("%m-%d %H:%M", time.gmtime(b["t0"])), b["conc"])
        out.append('<rect class="hit" x="{:.2f}" y="{:.2f}" width="{:.2f}" height="{:.2f}" tabindex="0" '
                   'data-kind="line" data-utc="{}" data-conc="{}"><title>{}</title></rect>'.format(
                       left + i * slot, top, slot, ph, esc(iso), b["conc"], esc(fb)))
    out.append("</svg>")
    return "".join(out)


def _render_charts(data):
    charts = data["charts"]
    done = charts["done_total"]
    failed = charts["failed_total"]
    maxc = charts["max_conc"]
    if done or failed or maxc:
        concl = "最近 24 小时做完 {} 件，没做成 {} 件；最多同时有 {} 件在跑。".format(done, failed, maxc)
    else:
        concl = "最近 24 小时还没有做完的记录。"
    return ('<p class="small">{}</p>'
            '<div class="chart">{}</div>'
            '<div class="chart">{}</div>').format(esc(concl), _svg_bar_chart(data), _svg_line_chart(data))


def _render_week_table(rows, first_col):
    out = ['<table><thead><tr><th>{}</th><th>做完几件</th><th>合了几件</th>'
           '<th>做成的占多少</th><th>中间那件用了多久</th></tr></thead><tbody>'.format(esc(first_col))]
    for r in rows:
        med = fmt_duration(r["median"]) if r.get("median") is not None else "—"
        out.append('<tr><td>{}</td><td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>'.format(
            esc(r["name"]), esc(r["done"]), esc(r["merged"]),
            esc(r["rate"]), esc(med)))
    if not rows:
        out.append('<tr><td colspan="5" class="muted">还没有记录。</td></tr>')
    out.append("</tbody></table>")
    return "".join(out)


def render(data):
    s = data["summary"]
    now = data["now"]
    running, waiting = s["running"], s["waiting"]
    headline = ('现在 <span class="num">{}</span> 件在跑，<span class="num">{}</span> 件在等。'
                '今天做完 <span class="num">{}</span> 件，合了 <span class="num">{}</span> 件。').format(
                    running, waiting, s["today_done"], s["today_merged"])
    return (
        '<!doctype html>\n<html lang="zh-CN">\n<head>\n'
        '<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        '<meta name="robots" content="noindex">\n'
        '<title>厂况</title>\n<style>{}</style>\n</head>\n<body>\n<main>\n'
        '<h1>{}</h1>\n'
        '<p class="updated small">更新于 {}</p>\n'
        '<h2>要处理</h2>\n{}\n'
        '<h2>机器</h2>\n{}\n'
        '<h2>在跑和在等</h2>\n{}\n'
        '<h2>近 24 小时</h2>\n{}\n'
        '<h2>近 7 天</h2>\n'
        '<h3>按项目</h3>\n{}\n'
        '<h3>按工人</h3>\n{}\n'
        '</main>\n<div id="tip" class="tip" role="status"></div>\n'
        '<script>{}</script>\n</body>\n</html>\n'
    ).format(CSS, headline, _time_el(now, "time"), _render_alerts(data),
             _render_machines(data), _render_jobs(data), _render_charts(data),
             _render_week_table(data["project_table"], "项目"),
             _render_week_table(data["worker_table"], "工人"), JS)


def write_atomic(path, text):
    directory = os.path.dirname(os.path.abspath(path))
    os.makedirs(directory, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="." + os.path.basename(path) + ".", suffix=".tmp", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def generate(out_path=None, now=None):
    data = collect(now=now)
    page = render(data)
    if out_path:
        write_atomic(out_path, page)
    return page, data


class PageCache:
    def __init__(self, out_path=None):
        self.out_path = out_path
        self.lock = threading.Lock()
        self.page = None
        self.ts = 0.0

    def get(self):
        now = time.time()
        if self.page is not None and now - self.ts <= STALE_S:
            return self.page
        with self.lock:
            now = time.time()
            if self.page is not None and now - self.ts <= STALE_S:
                return self.page
            page, _data = generate(self.out_path, now=now)
            self.page = page.encode("utf-8")
            self.ts = time.time()
            return self.page


class BoardHandler(http.server.BaseHTTPRequestHandler):
    server_version = "fac-board"

    def log_message(self, fmt, *args):
        return

    def _secure(self, status, ctype, length):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(length))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Robots-Tag", "noindex")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()

    def _not_found(self, head=False):
        body = b"not found\n"
        self._secure(404, "text/plain; charset=utf-8", len(body))
        if not head:
            self.wfile.write(body)

    def _method_not_allowed(self, head=False):
        body = b"method not allowed\n"
        self._secure(405, "text/plain; charset=utf-8", len(body))
        if not head:
            self.wfile.write(body)

    def _respond(self, head=False):
        path = urlsplit(self.path).path
        if path == "/":
            body = self.server.cache.get()
            self._secure(200, "text/html; charset=utf-8", len(body))
            if not head:
                self.wfile.write(body)
            return
        if path == "/health":
            body = b'{"ok":true}\n'
            self._secure(200, "application/json; charset=utf-8", len(body))
            if not head:
                self.wfile.write(body)
            return
        self._not_found(head)

    def do_GET(self):
        self._respond(False)

    def do_HEAD(self):
        self._respond(True)

    def do_POST(self):
        self._method_not_allowed(False)

    def do_PUT(self):
        self._method_not_allowed(False)

    def do_DELETE(self):
        self._method_not_allowed(False)

    def do_PATCH(self):
        self._method_not_allowed(False)

    def do_OPTIONS(self):
        self._method_not_allowed(False)


class BoardServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, addr, handler, cache):
        self.cache = cache
        super().__init__(addr, handler)


def make_server(port, out_path=None):
    port = int(port)
    cache = PageCache(out_path)
    return BoardServer(("127.0.0.1", port), BoardHandler, cache)


def main(argv):
    ap = argparse.ArgumentParser(description="厂况页：fac board [--out 文件] | --serve [端口]")
    ap.add_argument("--out", default=None, help="HTML 输出文件")
    ap.add_argument("--serve", nargs="?", const=DEFAULT_PORT, type=int, default=None,
                    help="只在本机 127.0.0.1 开服务，默认端口 %d" % DEFAULT_PORT)
    args = ap.parse_args(argv)
    if args.serve is not None:
        if args.serve < 0 or args.serve > 65535:
            print("端口要写 0 到 65535", file=sys.stderr)
            return 2
        out_path = args.out or default_out()
        srv = make_server(args.serve, out_path)
        host, port = srv.server_address
        print("http://{}:{}/".format(host, port), flush=True)
        try:
            srv.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            srv.server_close()
        return 0
    out_path = args.out or default_out()
    try:
        generate(out_path)
    except OSError as e:
        print("写不了厂况页：{}".format(e), file=sys.stderr)
        return 1
    print(out_path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
