#!/usr/bin/env python3
"""厂况页：一页看清工厂现在怎么样。

Input:  在册项目（dispatch.read_projects）、项目队列/泵状态/占用账/费用记录/合并记录、
        本机 ~/.config/factory/probe/ 的只读探测缓存。
Output: 自带样式的静态 HTML（默认 ~/.config/factory/board/index.html，原子替换），或本机 HTTP 服务。
Pos:    `fac board` 的入口；数据来源只读现有文件，不为这一页连远程、不新造采样。视图层在 scripts/board_ui.py。
"""
import argparse
import hashlib
import hmac
import html
import http.server
import json
import math
import os
import re
import shutil
import socketserver
import stat
import statistics
import subprocess
import sys
import tempfile
import threading
import time
import unicodedata
from datetime import datetime, timezone
from urllib.parse import parse_qs, urlsplit

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import dispatch  # noqa: E402
import quota as quota_mod  # noqa: E402   # scripts/quota.py：冷却文件名的统一过滤（is_cooldown_file / cooldown_engines）
import placing  # noqa: E402
import places as places_mod  # noqa: E402
import pump  # noqa: E402
try:   # scripts/report.py：统一复盘口径；隔离夹具没拷它时优雅降级
    import report as report_mod  # noqa: E402
except ImportError:  # pragma: no cover
    report_mod = None
import board_ui  # noqa: E402

STALE_S = 30
DEFAULT_PORT = 8790
COOKIE_NAME = "fac_board"
COOKIE_MAX_AGE = 31536000
KEY_MIN_LEN = 24
COOLDOWN_MAX_S = 691200
QUOTA_MARKERS = ("quota-exhausted.txt", "ratelimit.txt", "cooldown")
JUDGE_ROLES = ("审查", "验收")
NOT_STARTED_RCS = (2, 73, 74, 75, 77, 125, 126, 127)
MAX_API_DAYS = 365.0
MAX_SERIES_BUCKETS = 62
# 出口白名单：只放页面真正展示的字段，conn/root 等本机内部信息一律不出站
RUNNING_PUBLIC_KEYS = ("project", "job", "role", "engine", "place", "place_type", "cpu", "since")
WAITING_PUBLIC_KEYS = ("project", "job", "role", "engine", "why", "since", "kind")


def _public_rows(rows, keys):
    out = []
    for r in rows or []:
        if isinstance(r, dict):
            out.append({k: r.get(k) for k in keys})
    return out


def _public_live_rows(data):
    return (_public_rows(data.get("running"), RUNNING_PUBLIC_KEYS),
            _public_rows(data.get("waiting"), WAITING_PUBLIC_KEYS))


def _clamp_days(days):
    try:
        d = float(days)
    except (TypeError, ValueError):
        return 7.0
    if not math.isfinite(d) or d <= 0:
        return 7.0
    return min(d, MAX_API_DAYS)


def _downsample_snapshot(snap):
    """series 桶太多时按等宽合并，最多保留 MAX_SERIES_BUCKETS 个桶（避免海量 SVG rect 卡死页面）。"""
    if not isinstance(snap, dict):
        return snap
    series = snap.get("series")
    if not isinstance(series, dict):
        return snap
    buckets = series.get("buckets")
    if not isinstance(buckets, list) or len(buckets) <= MAX_SERIES_BUCKETS:
        return snap
    group = int(math.ceil(len(buckets) / float(MAX_SERIES_BUCKETS)))
    merged = []
    for i in range(0, len(buckets), group):
        chunk = [b for b in buckets[i:i + group] if isinstance(b, dict)]
        if not chunk:
            continue
        item = {"t0": chunk[0].get("t0"), "done": 0, "fail_ext": 0, "fail_work": 0, "merged": 0}
        concs, fps = [], []
        for b in chunk:
            for k in ("done", "fail_ext", "fail_work", "merged"):
                try:
                    item[k] += float(b.get(k) or 0)
                except (TypeError, ValueError):
                    pass
            if b.get("conc") is not None:
                try:
                    concs.append(float(b.get("conc")))
                except (TypeError, ValueError):
                    pass
            if b.get("first_pass_pct") is not None:
                try:
                    fps.append(float(b.get("first_pass_pct")))
                except (TypeError, ValueError):
                    pass
        item["conc"] = int(max(concs)) if concs else None
        item["first_pass_pct"] = round(sum(fps) / len(fps), 1) if fps else None
        for k in ("done", "fail_ext", "fail_work", "merged"):
            if abs(item[k] - round(item[k])) < 1e-9:
                item[k] = int(round(item[k]))
        merged.append(item)
    out = dict(snap)
    out["series"] = dict(series)
    out["series"]["buckets"] = merged[:MAX_SERIES_BUCKETS]
    return out


def fac_home():
    return pump.fac_home()


def default_out():
    return os.path.join(fac_home(), "board", "index.html")


def clean_text(value, limit=None):
    """所有从文件来的文字进页面前都过这里：去 ANSI、去控制字符、压空白、按需截断（和终端输出共用 placing.safe_text）。"""
    s = placing.safe_text(value, keep_newlines=False)
    s = " ".join(s.split())
    if limit and len(s) > limit:
        s = s[:limit] + "…"
    return s


def esc(value, limit=None):
    return html.escape(clean_text(value, limit), quote=True)


def _pending_issues_value(value):
    """待确认工厂 Bug 草稿数：只收非负整数，坏值当 0。"""
    if isinstance(value, bool):
        return 0
    try:
        n = int(value or 0)
    except (TypeError, ValueError, OverflowError):
        return 0
    return n if n > 0 else 0


def _read_patrol_alerts(fac_home):
    """安全读取巡检告警与待确认 Issue 草稿数（只读）：返回 (alerts, pending_issues)。
    alerts.json 坏 JSON/缺文件/坏条目都静默忽略；只取 level=="high"，字段经 clean_text 截断清洗。
    issue-drafts 只统计 status=="draft" 的 *.json 数量，绝不把草稿正文、路径、机器名带出去。"""
    alerts, pending = [], 0
    patrol_dir = os.path.join(str(fac_home or ""), "patrol")
    doc = None
    try:
        with open(os.path.join(patrol_dir, "alerts.json"), encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError, UnicodeDecodeError, TypeError):
        doc = None
    items = doc.get("alerts") if isinstance(doc, dict) else doc
    if isinstance(items, list):
        for a in items:
            if not isinstance(a, dict) or a.get("level") != "high":
                continue
            ts = None
            for key in ("ts", "since", "time", "at"):
                v = a.get(key)
                if v is None:
                    continue
                ts = parse_iso(v)
                if ts is None and isinstance(v, str):
                    try:
                        ts = float(v)
                    except (TypeError, ValueError, OverflowError):
                        ts = None
                if ts is not None:
                    break
            try:
                raw_title = a.get("title") if isinstance(a.get("title"), str) else ""
                raw_detail = a.get("detail") if isinstance(a.get("detail"), str) else ""
                raw_action = a.get("action") if isinstance(a.get("action"), str) else ""
                raw_message = a.get("message") if isinstance(a.get("message"), str) else ""
                title = clean_text(raw_title, 160)
                detail = clean_text(raw_detail, 160)
                message = clean_text(raw_message, 320)
                if not title:
                    # 兼容老格式：只有 message（常见是“标题：详情”），没有就退回 kind/巡检
                    head, sep, tail = message.partition("：")
                    if sep and head.strip():
                        title = clean_text(head, 160)
                        detail = detail or clean_text(tail, 160)
                    else:
                        title = clean_text(raw_message, 160) or clean_text(a.get("kind") or "巡检", 60)
                if not detail and message and message != title:
                    detail = clean_text(message, 160)
                why_text = title
                if detail and detail != title:
                    why_text = title + "：" + detail
                alert = {
                    "project": clean_text(a.get("project") or "全部项目", 60),
                    "job": clean_text(a.get("kind") or "巡检", 40),
                    "why": "巡检：" + clean_text(why_text, 160),
                    "since": ts,
                    "source": "patrol",
                }
                action = clean_text(raw_action, 240)
                if action:
                    alert["action"] = action
                alerts.append(alert)
            except Exception:
                continue
    drafts_dir = os.path.join(patrol_dir, "issue-drafts")
    try:
        names = sorted(os.listdir(drafts_dir))
    except OSError:
        names = []
    for name in names:
        if not name.endswith(".json"):
            continue
        path = os.path.join(drafts_dir, name)
        try:
            if os.path.islink(path) or not os.path.isfile(path):
                continue
            with open(path, encoding="utf-8") as f:
                d = json.load(f)
        except (OSError, ValueError, UnicodeDecodeError):
            continue
        if isinstance(d, dict) and d.get("status") == "draft":
            pending += 1
    return alerts, pending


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
    return role or ""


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
        if str(d.get("ph") or "end") == "start":
            continue   # 开工行不是派工结果；只数收工行（老格式没有 ph 就是收工行）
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
        raw_rc = d.get("rc")
        rc = None
        if not isinstance(raw_rc, bool):
            try:
                rc = int(raw_rc)
            except (TypeError, ValueError):
                try:
                    v = float(raw_rc)
                    if math.isfinite(v) and v == int(v):
                        rc = int(v)
                except (TypeError, ValueError):
                    rc = None
        rc_ok = rc == 0
        out.append({"project": clean_text(os.path.basename(root)), "root": root, "t": t,
                    "job": job, "engine": engine, "role": role, "host": host,
                    "wall_s": wall, "rc": rc, "rc_ok": rc_ok})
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


def read_running_samples():
    """调度室采的在跑件数 running.tsv：(Unix 秒, 件数)。读不到/写坏了就当没有采样。"""
    try:
        return dispatch.read_running_rows(dispatch.running_path())
    except Exception:
        return []


def quota_marker_fresh(root, job, engine, start):
    """这一轮输出目录里有没有新鲜的额度标志（和 pump.read_outcome 同一判断：非 0 退出且有本轮写的标记）。"""
    if not job or not engine:
        return False
    base = os.path.join(root, "_tmp", "factory", job, "out-" + engine)
    dirs = [base]
    try:
        old = os.path.join(base, "old")
        names = sorted(os.listdir(old))
    except OSError:
        names = []
    for name in names[-8:]:
        p = os.path.join(old, name)
        if os.path.isdir(p):
            dirs.append(p)
    for d in dirs:
        for marker in QUOTA_MARKERS:
            p = os.path.join(d, marker)
            try:
                mt = os.path.getmtime(p)
            except OSError:
                continue
            if mt >= start - 1:
                return True
    return False


def _verdict_from_stdout(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return ""
    val = ""
    for line in text.splitlines():
        m = re.search(r"结论\s*[：:]\s*([A-Za-z_]+|判不了)", line)
        if m:
            val = m.group(1)
        else:
            words = re.findall(r"\b(NOT_VERIFIED|INCONCLUSIVE|VERIFIED)\b", line)
            if words:
                w = words[-1]
                if w == "VERIFIED":
                    val = "YES"
                elif w == "NOT_VERIFIED":
                    val = "NO"
                else:
                    val = "INCONCLUSIVE"
    return val.strip().upper() if val.strip() not in ("判不了",) else val.strip()


def judge_failed(root, job, engine, role):
    """审查、验收给出不通过的结论：既是做成了（查出了问题），也单独算“验收没过”。"""
    if role not in JUDGE_ROLES and not (job.endswith("-验收") or job.endswith("-审查")):
        return False
    p = os.path.join(root, "_tmp", "factory", job, "accept.tsv")
    try:
        with open(p, encoding="utf-8", errors="replace") as f:
            lines = [x.strip() for x in f if x.strip()]
        if lines:
            parts = lines[-1].split("\t")
            if len(parts) >= 6:
                v = parts[5].strip().upper()
                if v in ("VERIFIED", "YES"):
                    return False
                if v in ("NOT_VERIFIED", "INCONCLUSIVE", "NO"):
                    return True
    except OSError:
        pass
    base = os.path.join(root, "_tmp", "factory", job, "out-" + engine)
    cands = [os.path.join(base, "stdout.txt")]
    try:
        old = os.path.join(base, "old")
        names = sorted(os.listdir(old), key=lambda n: os.path.getmtime(os.path.join(old, n)), reverse=True)
        cands += [os.path.join(old, n, "stdout.txt") for n in names[:8]]
    except OSError:
        pass
    for path in cands:
        v = _verdict_from_stdout(path)
        if v:
            if v in ("NO", "NOT_VERIFIED", "INCONCLUSIVE", "判不了"):
                return True
            if v in ("YES", "VERIFIED"):
                return False
    return False


def classify_cost(c):
    """把一条 cost 记录分成 done / failed / skip，并给没做成的原因。"""
    rc = c.get("rc")
    if rc == 0:
        return "done", ""
    if rc == 64:
        return "skip", "转进队列"
    if c.get("quota"):
        return "skip", "额度用完"
    if rc is None:
        return "failed", "原因没记"
    if rc == 1:
        return "failed", "工人报错退出"
    if rc == 124:
        return "failed", "超时"
    if rc in (129, 130, 143) or 128 <= rc <= 159:
        return "failed", "中途停掉"
    if rc in NOT_STARTED_RCS:
        return "failed", "没起来"
    return "failed", "其他"


def annotate_costs(costs):
    cache = {}
    for c in costs:
        start = c["t"] - c["wall_s"]
        c["quota"] = bool(c.get("rc") not in (None, 0) and
                          quota_marker_fresh(c["root"], c["job"], c["engine"], start))
        cls, reason = classify_cost(c)
        c["cls"] = cls
        c["reason"] = reason
        c["judge_fail"] = False
        if cls == "done":
            key = (c["root"], c["job"], c["engine"], c["role"])
            if key not in cache:
                cache[key] = judge_failed(c["root"], c["job"], c["engine"], c["role"])
            c["judge_fail"] = cache[key]
    return costs


def read_cooldown(name, now):
    """~/.config/factory/cooldown/<工人>：一行“<恢复 epoch> <原因>”，和 scripts/fac 的 cooling() 同一口径。"""
    try:
        with open(os.path.join(fac_home(), "cooldown", name), encoding="utf-8", errors="replace") as f:
            line = f.readline().strip()
    except OSError:
        return None
    parts = line.split()
    if not parts:
        return None
    until = placing.read_uint_text(line, 1, None)
    if until is None:
        return None
    if now < until < now + COOLDOWN_MAX_S:
        return {"until": float(until), "reason": placing.safe_text(" ".join(parts[1:]), False) or "额度用完"}
    return None


def format_cooldown(until, reason="", now=None):
    """冷却恢复时刻：当天 HH:MM，跨本地日期 MM-DD HH:MM（原因）；和 scripts/report.py 同一口径。"""
    if report_mod is not None:
        try:
            return report_mod.format_cooldown(until, reason, now)
        except Exception:
            pass
    nw = time.time() if now is None else float(now)
    try:
        ts = float(until)
        if local_day(ts) == local_day(nw):
            return time.strftime("%H:%M", time.localtime(ts))
        base = time.strftime("%m-%d %H:%M", time.localtime(ts))
    except (TypeError, ValueError, OverflowError, OSError):
        return ""
    why = clean_text(reason)
    return base + ("（{}）".format(why) if why else "")


def report_snapshot(roots=None, days=7.0, now=None, project=None, ver=None, compare=None, tz="local"):
    """同源快照：和 fac report --json 用 scripts/report.py 同一个 snapshot()，看板数据 API 直接从这儿取。"""
    if report_mod is None:
        return {"schema": 2, "days": days, "project_names": [], "projects": [], "by_project": [],
                "engines": [], "by_engine": [],
                "scope": {"mode": "days", "days": days, "ver": ver or "", "tz": "UTC"},
                "delta": {"baseline_label": "", "merged": None, "first_pass_pct": None,
                          "median_wall_s": None, "waste_pct": None, "cache_hit_pct": None},
                "series": {"granularity": "day", "buckets": []},
                "efficiency": {"cache": {"n": 0, "hit_pct_med": None, "hit_pct_weighted": None,
                                         "avg_net_input": None, "est_cost_usd_avg": None, "by_mode": {}},
                               "incremental": {"ci_total": 0, "ci_incr": 0, "ci_saved_s": 0,
                                               "accept_total": 0, "accept_incr": 0, "escaped_n": 0,
                                               "escaped_pct": 0.0, "breakers_open": []}},
                "quality_loop": {"top_rework": [], "blocked_by_gate": [], "bypass_by_gate": [],
                                 "weeds_open": 0, "grades": {}},
                "quality": {"ux": {"design_modules": 0, "design_passed": 0, "design_invalid": 0,
                                    "design_avg_score": None,
                                    "product_score": "", "product_verdict": ""}},
                "versions": [], "compare": None,
                "overview": {"total": 0, "total_dispatch": 0, "done": 0, "completion_rate": None,
                             "failed": 0, "fail_kinds": {}, "fail_kind": {},
                             "merged": 0, "bypass": 0, "bypass_true": 0, "hold_resolved": 0,
                             "waste_wall_s": {"total": 0, "external": 0, "quality": 0, "by_kind": {}},
                             "first_pass": {"n": 0, "passed": 0, "pct": None, "rework_rounds": 0},
                             "wall": {"n": 0, "avg_s": None, "median_s": None, "p80_s": None, "sum_s": 0.0},
                             "handoff": {"n": 0, "avg_s": None, "median_s": None, "p80_s": None},
                             "review_ratio": None}}
    if roots is None:
        roots = read_projects_safe()
    days = _clamp_days(days)
    snap = report_mod.snapshot(roots, now=now, days=days, project=project, ver=ver, compare=compare, tz=tz)
    return _downsample_snapshot(snap)


def snapshot(roots=None, days=7.0, now=None, project=None, ver=None, compare=None, tz="local"):
    return report_snapshot(roots=roots, days=days, now=now, project=project, ver=ver, compare=compare, tz=tz)


collect_report = report_snapshot
report_data = report_snapshot
stats_snapshot = report_snapshot


def enabled_engines():
    """和 scripts/fac 的 engines() 同一套：FAC_ENGINES（环境或本机 config）优先，其次是可执行的启动脚本。
    FAC_ENGINES 里只有 none（大小写无关）就是全关：直接返回空，绝不回退去扫 engines/，也不把 none 当引擎名。"""
    val = (os.environ.get("FAC_ENGINES") or "").strip()
    if not val:
        try:
            with open(os.path.join(fac_home(), "config"), encoding="utf-8", errors="replace") as f:
                for line in f:
                    k, sep, v = line.rstrip("\n").partition("=")
                    if sep and k.strip() == "FAC_ENGINES":
                        val = v.strip()
                        break
        except OSError:
            pass
    if val:
        return sorted({x for x in val.replace(",", " ").split() if x and x.lower() != "none"})
    names = set()
    for d, need_cmd in ((os.path.join(fac_home(), "engines"), False),
                        (os.path.join(HERE, "engines"), True)):
        try:
            entries = os.listdir(d)
        except OSError:
            continue
        for n in entries:
            p = os.path.join(d, n)
            if not (os.path.isfile(p) and os.access(p, os.X_OK)):
                continue
            if need_cmd and not shutil.which(n):
                continue
            names.add(n)
    return sorted(names)


def engine_script_present(name):
    """这家工人的启动脚本还在不在（和 fac 的 engine() 同一套查找顺序）。"""
    if not name or name == "—":
        return False
    for d in (os.path.join(fac_home(), "engines"), os.path.join(HERE, "engines")):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return True
    return False


def local_branches(root):
    try:
        p = subprocess.run(["git", "-C", root, "for-each-ref", "--format=%(refname:short)", "refs/heads/"],
                           capture_output=True, text=True, timeout=2)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if p.returncode != 0:
        return None
    return [x.strip() for x in p.stdout.splitlines() if x.strip()]


def read_job_branches(root):
    """派工账里每件活用过的分支键（老记录没有就查不到，按 factory-<活名> 兜底）。"""
    out = {}
    path = os.path.join(root, "_tmp", "factory", "tally.jsonl")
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
        job = clean_text(d.get("job"))
        br = clean_text(d.get("br")).replace("/", "-")
        if job and br:
            out.setdefault(job, set()).add(br)
    return out


def count_unmerged(root, p_costs, p_landed):
    """写代码的活做成了、对应分支还没合也没清掉的件数；读不了本地分支返回 None（页面留空）。"""
    jobs = {c["job"] for c in p_costs
            if c.get("cls") == "done" and c.get("role") in ("", "作者", "写代码") and c.get("job")}
    if not jobs:
        return 0
    branches = local_branches(root)
    if branches is None:
        return None
    landed_keys = {str(l.get("branch") or "").replace("/", "-") for l in p_landed}
    keys = {b.replace("/", "-") for b in branches}
    job_br = read_job_branches(root)
    n = 0
    for job in jobs:
        j = job.replace("/", "-")
        cands = {job, j, "factory-" + j} | job_br.get(job, set())
        if any(k in cands and k not in landed_keys for k in keys):
            n += 1
    return n


def bucket_max_conc(intervals, t0, t1):
    """一个小时内同时在跑的最高值：按开始、结束时刻扫一遍，不是取整点那一刻。"""
    initial = 0
    deltas = {}
    for a, b in intervals:
        if b <= t0 or a >= t1:
            continue
        aa = max(a, t0)
        bb = min(b, t1)
        if bb <= aa:
            continue
        if aa <= t0 < bb:
            initial += 1
        if aa > t0:
            deltas[aa] = deltas.get(aa, 0) + 1
        if bb < t1:
            deltas[bb] = deltas.get(bb, 0) - 1
    cur = initial
    best = initial
    for when in sorted(deltas):
        cur += deltas[when]
        if cur > best:
            best = cur
    return best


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
            if placing.parse_uint(parts[0]) is None or placing.parse_uint(parts[1]) is None:
                continue
        except (OSError, ValueError, IndexError):
            continue
        until = placing.parse_uint(parts[0], None)
        if until is None or not 0 < until < 10 ** 10:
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


def machine_key(name, typ=""):
    """机器表的归一键：占用账和登记里“local/本机”两种写法都是主控机。"""
    n = str(name or "")
    if typ == "local" or n in ("local", "本机"):
        return "local"
    return n


def probe_cpu(name, conn="", typ=""):
    """只读探测缓存里的总核数；不创建目录、不探测、不连远程。"""
    home = fac_home()
    probe = os.path.join(home, "probe")
    if not os.path.isdir(probe):
        return None
    names = [str(name or "")]
    if typ == "local" or names[0] in ("local", "本机"):
        names = []
        for n in (str(name or ""), "本机", "local"):
            if n and n not in names:
                names.append(n)
    candidates = []
    for base in names:
        key = base.replace("/", "_")
        if typ and typ not in places_mod.TYPES:
            key += "__" + str(typ)
            if conn:
                key += "__" + re.sub(r"[^A-Za-z0-9_.-]+", "_", str(conn))
        one = [os.path.join(probe, key)]
        if not typ:
            try:
                one += [os.path.join(probe, n) for n in sorted(os.listdir(probe))
                        if n.startswith(key + "__")]
            except OSError:
                pass
        for path in one:
            if path not in candidates:
                candidates.append(path)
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


def collect(now=None, days=7.0, project=None, ver=None, compare=None, with_report=True):
    now = float(now if now is not None else time.time())
    roots = read_projects_safe()
    if project:
        roots = [r for r in roots if os.path.basename(os.path.normpath(r)) == project]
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
                    deps = why[4:].strip()
                    if deps.endswith("先做完"):
                        deps = deps[:-3].strip()
                    why = "等 " + "、".join(
                        x + ("（在跑）" if x in fl else "") for x in deps.split("、") if x) + " 先做完"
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

    patrol_alerts, pending_issues = _read_patrol_alerts(fac_home())
    have_alert = {(a.get("project"), a.get("job"), a.get("why")) for a in alerts}
    for pa in patrol_alerts:
        key = (pa.get("project"), pa.get("job"), pa.get("why"))
        if key in have_alert:
            continue
        have_alert.add(key)
        alerts.append(pa)

    annotate_costs(costs)

    # 正在跑：标着保留、进程已经没了的占用不算在跑（和 pump.active_project_leases 同一判断）
    all_running = []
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
        all_running.append({"project": proj or "—", "job": job or "—",
                            "role": clean_text(x.get("role")), "engine": clean_text(x.get("engine")),
                            "place": clean_text(x.get("place")), "place_type": clean_text(x.get("place_type")),
                            "conn": clean_text(x.get("conn")), "cpu": cpu, "since": ts})
    # 按项目看时只把本项目的占用记录交出去；机器池那边仍按全机占用算（表头标“全机占用”）
    running = [r for r in all_running if r["project"] == project] if project else all_running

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

    # 机器名字和总核数：登记表 + 占用账；总核数只读缓存。本机在两边可能一个叫 local、一个叫 本机，先归一再汇总
    registered = {}
    try:
        for p in places_mod.read_places():
            key = machine_key(p.get("name"), p.get("type"))
            if key not in registered or p.get("type") == "local":
                registered[key] = p
    except Exception:
        registered = {}
    rows_by_machine = {}
    for r in all_running:
        if not r["place"]:
            continue
        rows_by_machine.setdefault(machine_key(r["place"], r.get("place_type")), []).append(r)
    machine_names = set(registered)
    machine_names.update(rows_by_machine)
    machine_names.add("local")
    machines = []
    for name in sorted(machine_names, key=lambda n: (0 if n == "local" else 1, n)):
        p = registered.get(name) or {}
        rows = rows_by_machine.get(name, [])
        used = sum(r["cpu"] for r in rows)
        typ = p.get("type") or (rows[0]["place_type"] if rows else "")
        conn = p.get("conn") or (rows[0]["conn"] if rows else "")
        probe_name = p.get("name") or name
        total = probe_cpu(probe_name, conn, typ)
        if total is None and rows:
            total = probe_cpu(probe_name, rows[0]["conn"], rows[0]["place_type"])
        rtyp = "local" if (name == "local" or typ == "local") else (typ or "host")
        reserve = None
        if total:
            try:
                reserve = placing.place_reserve(rtyp, {"cpu": total})[0]
            except Exception:
                reserve = 1.0 if (rtyp == "local" and total > 1.5) else (total * 0.1 if total >= 2 else 0.0)
        machines.append({"name": name, "display": "本机" if name == "local" else name,
                         "running": len(rows), "used": used, "total": total,
                         "type": rtyp, "reserve": reserve,
                         "over": bool(total and used > total + 1e-9)})

    # 汇总
    today_done = sum(1 for c in costs if c["cls"] == "done" and local_day(c["t"]) == today)
    today_merged = sum(1 for l in landed if local_day(l["t"]) == today)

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
    window_start = hour_floor - 23 * 3600.0
    samples = read_running_samples()
    samples24 = [(t, n) for t, n in samples if window_start <= t <= now + 1]
    use_samples = bool(samples24)
    failed_reasons = {}
    judge_fail_total = 0
    for i in range(23, -1, -1):
        t0 = hour_floor - i * 3600.0
        t1 = t0 + 3600.0
        in_bucket = [c for c in costs if t0 <= c["t"] < t1 and c["t"] <= now + 1]
        done = sum(1 for c in in_bucket if c["cls"] == "done")
        failed = sum(1 for c in in_bucket if c["cls"] == "failed")
        jf = sum(1 for c in in_bucket if c["cls"] == "done" and c.get("judge_fail"))
        judge_fail_total += jf
        for c in in_bucket:
            if c["cls"] == "failed":
                r = c.get("reason") or "原因没记"
                failed_reasons[r] = failed_reasons.get(r, 0) + 1
        if use_samples:
            vals = [n for t, n in samples24 if t0 <= t < t1]
            conc = max(vals) if vals else None
        else:
            conc = bucket_max_conc(intervals, t0, t1)
        buckets.append({"t0": t0, "t1": t1, "done": done, "failed": failed, "conc": conc})
    conc_vals = [b["conc"] for b in buckets if b.get("conc") is not None]
    charts = {"buckets": buckets,
              "done_total": sum(b["done"] for b in buckets),
              "failed_total": sum(b["failed"] for b in buckets),
              "max_conc": max(conc_vals or [0]),
              "judge_fail_total": judge_fail_total,
              "failed_reasons": failed_reasons,
              "conc_source": "sample" if use_samples else "cost",
              "sample_start": samples24[0][0] if samples24 else None,
              "window_start": window_start}

    cut24 = now - 86400.0
    merged24 = sum(1 for l in landed if cut24 <= l["t"] <= now + 1)
    summary = {"running": len(running), "waiting": len(waiting),
               "done24": charts["done_total"], "merged24": merged24,
               "failed24": charts["failed_total"],
               "judge_fail24": judge_fail_total,
               "failed_reasons": failed_reasons,
               "today_done": today_done, "today_merged": today_merged, "now": now}

    # 近 7 天按项目 / 按工人
    def summarize(rows):
        kept = [r for r in rows if r.get("cls") in ("done", "failed")]
        total = len(kept)
        done = sum(1 for r in kept if r.get("cls") == "done")
        vals = [r["wall_s"] for r in kept]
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
        unmerged = count_unmerged(info.get("root", ""), info.get("costs", []), info.get("landed", []))
        project_table.append({"name": pname, "done": done, "total": total,
                              "merged": merged, "unmerged": unmerged,
                              "rate": rate, "median": med})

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
    wnames.update(enabled_engines())
    wnames.update(quota_mod.cooldown_engines())
    wnames.discard("")
    worker_table = []
    enabled = set(enabled_engines())
    for eng in wnames:
        rows = [c for c in costs if (c["engine"] or "—") == eng and cut7 <= c["t"] <= now + 1]
        done, total, rate, med = summarize(rows)
        cool = read_cooldown(eng, now)
        cool_text = format_cooldown(cool["until"], cool["reason"], now) if cool else ""
        cool_cross = bool(cool and local_day(cool["until"]) != local_day(now))
        disabled = eng not in enabled or not engine_script_present(eng)
        status = "已停用" if disabled else ("额度用完" if cool else "能接活")
        worker_table.append({"name": eng, "done": done, "total": total,
                             "merged": merged_by_engine.get(eng, 0), "rate": rate, "median": med,
                             "cooldown_until": cool["until"] if cool else None,
                             "cooldown_reason": cool["reason"] if cool else "",
                             "cooldown_text": cool_text, "cooldown_cross_day": cool_cross,
                             "status": status})
    worker_table.sort(key=lambda r: (-r["total"], r["name"]))

    alerts.sort(key=lambda a: (a["project"], a["job"]))
    snap = {}
    cache_modes = {}
    if with_report:
        try:
            snap = report_snapshot(roots=roots, days=days, now=now, project=project, ver=ver, compare=compare)
        except Exception:
            snap = report_snapshot(roots=[], days=days, now=now, project=project, ver=ver, compare=compare)
        try:
            cache_modes = cache_modes_for(roots, now, days, ver or "")
        except Exception:
            cache_modes = {}
    return {"now": now, "summary": summary, "alerts": alerts, "machines": machines,
            "pending_issues": pending_issues,
            "running": running, "waiting": waiting, "charts": charts,
            "project_table": project_table, "worker_table": worker_table,
            "project_unmerged": {r["name"]: r["unmerged"] for r in project_table},
            "cache_modes": cache_modes,
            "report": snap, "overview": snap.get("overview") or {},
            "engines": snap.get("engines") or [], "by_project": snap.get("by_project") or [],
            "has_projects": bool(roots), "disp_alive": bool(alive),
            "machines_full": bool(project)}


def cache_modes_for(roots, now, days=7.0, ver=""):
    """E1 冷热模式耗时：只读 metrics-cache.jsonl，按时间窗聚合每种 mode 的命中与耗时；缺文件返回空。"""
    try:
        days = float(days)
    except (TypeError, ValueError):
        days = 7.0
    t0 = float(now) - days * 86400.0
    t1 = float(now) + 1.0
    groups = {}
    for root in roots or []:
        path = os.path.join(root, "_tmp", "factory", "metrics-cache.jsonl")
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
            ts = parse_iso(d.get("ts", d.get("t")))
            if ts is None or not (t0 <= ts <= t1):
                continue
            if ver and str(d.get("ver") or "") not in ("", ver):
                continue
            mode = clean_text(d.get("mode") or "cold", 40) or "cold"
            try:
                inp = float(d.get("input_tokens", d.get("net_input_tokens", 0)) or 0)
                read = float(d.get("cache_read_tokens", d.get("cached_input_tokens", 0)) or 0)
                write = float(d.get("cache_write_tokens", d.get("cache_creation_tokens", 0)) or 0)
            except (TypeError, ValueError):
                inp = read = write = 0.0
            total = inp + read + write
            try:
                wall = float(d.get("wall_s"))
                if not math.isfinite(wall) or wall < 0:
                    wall = None
            except (TypeError, ValueError):
                wall = None
            groups.setdefault(mode, []).append({"inp": max(0.0, inp), "read": max(0.0, read),
                                                "total": max(0.0, total), "wall": wall})
    out = {}
    for mode, rows in sorted(groups.items()):
        n = len(rows)
        tot = sum(r["total"] for r in rows)
        rd = sum(r["read"] for r in rows)
        walls = [r["wall"] for r in rows if r["wall"] is not None]
        out[mode] = {"n": n,
                     "avg_wall_s": round(sum(walls) / len(walls), 1) if walls else None,
                     "hit_pct_weighted": round(100.0 * rd / tot, 1) if tot else None,
                     "avg_net_input": round(sum(r["inp"] for r in rows) / n, 1) if n else None}
    return out


# ---------- HTML / 数据承载 ----------

def _live_from(data):
    running, waiting = _public_live_rows(data)
    return {"now": data.get("now"), "summary": data.get("summary") or {},
            "alerts": data.get("alerts") or [], "machines": data.get("machines") or [],
            "pending_issues": _pending_issues_value(data.get("pending_issues")),
            "running": running, "waiting": waiting,
            "disp_alive": bool(data.get("disp_alive")),
            "machines_full": bool(data.get("machines_full")),
            "project_unmerged": data.get("project_unmerged") or {}}


def _markdown_of(snap):
    if report_mod is not None and hasattr(report_mod, "render_markdown"):
        try:
            return report_mod.render_markdown(snap)
        except Exception:
            return ""
    return ""


def _compare_snaps(a, b, la, lb):
    if report_mod is None or not hasattr(report_mod, "_compare_block"):
        return None
    try:
        return report_mod._compare_block(a, b, la, lb, "versions")
    except Exception:
        return None


def render(data):
    """兼容入口：把 collect() 的结果渲染成新五层看板页面。"""
    snap = data.get("report") or report_snapshot(roots=read_projects_safe(), days=7.0, now=data.get("now"))
    live = _live_from(data)
    cm = data.get("cache_modes") or {}
    md = _markdown_of(snap)
    payload = {
        "mode": "static", "schema": 2, "now": data.get("now") or snap.get("now"),
        "project_names": snap.get("project_names") or [],
        "versions": snap.get("versions") or [],
        "snapshots": {"1": snap, "7": snap, "30": snap},
        "version_snapshots": {}, "version_compares": {},
        "project_snapshots": {}, "project_version_snapshots": {}, "project_version_compares": {},
        "compare_prev": {}, "markdowns": {"all:7": md},
        "cache_modes": {"7": cm}, "live": live,
        "project_live": {}, "empty_snapshot": report_snapshot(roots=[], days=30, now=data.get("now")),
    }
    return board_ui.render_page(snap, live, payload, extra={"cache_modes": cm},
                                compare_default=snap.get("compare"),
                                hidden_compare=not bool(snap.get("compare")))


def build_static_page(now=None):
    """--out / 静态首屏：预置 1d/7d/30d、最近 5 个版本与全项目快照，离线可切、可对比、可导出。"""
    now = float(now if now is not None else time.time())
    data = collect(now=now)
    roots = read_projects_safe()
    snap7 = data["report"]
    snapshots = {"7": snap7}
    snapshots["1"] = report_snapshot(roots=roots, days=1, now=now)
    snapshots["30"] = report_snapshot(roots=roots, days=30, now=now)
    pnames = list(snap7.get("project_names") or [])
    versions = list(snap7.get("versions") or [])[-5:]
    vmap = {}
    for v in versions:
        try:
            vmap[v] = report_snapshot(roots=roots, days=30, now=now, ver=v)
        except Exception:
            continue
    vcompares = {}
    for va in versions:
        for vb in versions:
            if va == vb or va not in vmap or vb not in vmap:
                continue
            blk = _compare_snaps(vmap[va], vmap[vb], va, vb)
            if blk:
                vcompares[va + ".." + vb] = blk
    p_snaps = {}
    if len(pnames) == 1:
        p_snaps[pnames[0]] = snapshots
    else:
        for p in pnames:
            try:
                p_snaps[p] = {"1": report_snapshot(roots=roots, days=1, now=now, project=p),
                              "7": report_snapshot(roots=roots, days=7, now=now, project=p),
                              "30": report_snapshot(roots=roots, days=30, now=now, project=p)}
            except Exception:
                pass
    # 项目×版本稀疏预计算：只算这个项目真有记录的版本，不再按项目×版本总数设上限、也不让前端回退到全项目汇总
    pv_snaps = {}
    project_versions = {}
    for p in pnames:
        pv_list = []
        for dkey in ("1", "7", "30"):
            for v in (((p_snaps.get(p) or {}).get(dkey) or {}).get("versions") or []):
                if v and v not in pv_list:
                    pv_list.append(v)
        pv_list = pv_list[-5:]
        if not pv_list:
            continue
        project_versions[p] = pv_list
        for v in pv_list:
            try:
                pv_snaps.setdefault(p, {})[v] = report_snapshot(
                    roots=roots, days=30, now=now, ver=v, project=p)
            except Exception:
                pass
    # 项目×版本对比：只用本项目数据，口径与 /api/data?project=p&compare=vA..vB 同源
    project_version_compares = {}
    for p, pv_list in project_versions.items():
        by_ver = pv_snaps.get(p) or {}
        blocks = {}
        for va in pv_list:
            for vb in pv_list:
                if va == vb or va not in by_ver or vb not in by_ver:
                    continue
                blk = _compare_snaps(by_ver[va], by_ver[vb], va, vb)
                if blk:
                    blocks[va + ".." + vb] = blk
        if blocks:
            project_version_compares[p] = blocks
    project_live = {}
    for p in pnames:
        try:
            pl = collect(now=now, project=p, with_report=False)
            pl_running, pl_waiting = _public_live_rows(pl)
            project_live[p] = {"summary": pl.get("summary") or {},
                               "alerts": pl.get("alerts") or [],
                               "running": pl_running, "waiting": pl_waiting}
        except Exception:
            pass
    prev_blocks = {}
    for key, days in (("1", 1.0), ("7", 7.0), ("30", 30.0)):
        try:
            full = report_snapshot(roots=roots, days=days, now=now, compare="prev")
            if full.get("compare"):
                prev_blocks[key] = full["compare"]
        except Exception:
            pass
    project_prev = {}
    for p in pnames:
        blocks = {}
        for key, days in (("1", 1.0), ("7", 7.0), ("30", 30.0)):
            try:
                full = report_snapshot(roots=roots, days=days, now=now, project=p, compare="prev")
                if full.get("compare"):
                    blocks[key] = full["compare"]
            except Exception:
                pass
        if blocks:
            project_prev[p] = blocks
    markdowns = {}
    for key, snap in snapshots.items():
        markdowns["all:" + key] = _markdown_of(snap)
    for p, by_day in p_snaps.items():
        for key, snap in by_day.items():
            markdowns["proj:" + p + ":" + key] = _markdown_of(snap)
    for v, snap in vmap.items():
        markdowns["ver:" + v] = _markdown_of(snap)
    for p, by_ver in pv_snaps.items():
        for v, snap in by_ver.items():
            markdowns["proj:" + p + ":ver:" + v] = _markdown_of(snap)
    cache_modes = {}
    for key, days in (("1", 1.0), ("7", 7.0), ("30", 30.0)):
        try:
            cache_modes[key] = cache_modes_for(roots, now, days)
        except Exception:
            cache_modes[key] = {}
    live = _live_from(data)
    payload = {
        "mode": "static", "schema": 2, "now": now,
        "project_names": pnames, "versions": versions,
        "snapshots": snapshots, "version_snapshots": vmap,
        "version_compares": vcompares, "project_snapshots": p_snaps,
        "project_version_snapshots": pv_snaps,
        "project_version_compares": project_version_compares, "compare_prev": prev_blocks,
        "project_compare_prev": project_prev,
        "markdowns": markdowns, "cache_modes": cache_modes, "live": live,
        "project_live": project_live, "empty_snapshot": report_snapshot(roots=[], days=30, now=now),
    }
    cmp_default = None
    if len(versions) >= 2:
        cmp_default = vcompares.get(versions[-2] + ".." + versions[-1])
    if cmp_default is None:
        cmp_default = prev_blocks.get("7")
    page = board_ui.render_page(snap7, live, payload,
                                extra={"cache_modes": cache_modes.get("7", {})},
                                compare_default=cmp_default, hidden_compare=True)
    return page, data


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


def generate(out_path=None, now=None, serve=False):
    now = float(now if now is not None else time.time())
    if serve:
        data = collect(now=now)
        snap = data.get("report") or report_snapshot(roots=read_projects_safe(), days=7.0, now=now)
        live = _live_from(data)
        cm = data.get("cache_modes") or {}
        payload = {
            "mode": "serve", "schema": 2, "now": now,
            "project_names": snap.get("project_names") or [],
            "versions": snap.get("versions") or [],
            "snapshots": {"7": snap},
            "version_snapshots": {}, "version_compares": {},
            "project_snapshots": {}, "project_version_snapshots": {}, "project_version_compares": {},
            "compare_prev": {}, "markdowns": {"all:7": _markdown_of(snap)},
            "cache_modes": {"7": cm}, "live": live,
        }
        page = board_ui.render_page(snap, live, payload, extra={"cache_modes": cm},
                                    compare_default=None, hidden_compare=True)
    else:
        page, data = build_static_page(now=now)
    if out_path:
        write_atomic(out_path, page)
    return page, data


class PageCache:
    def __init__(self, out_path=None, serve=False):
        self.out_path = out_path
        self.serve = serve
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
            if self.serve:
                page, _data = generate(self.out_path, now=now, serve=True)
            else:
                page, _data = generate(self.out_path, now=now)
            self.page = page.encode("utf-8")
            self.ts = time.time()
            return self.page


def read_key_file(path):
    """读钥匙文件：权限必须正好 600、一行至少 24 个字符；错误里不放钥匙本身。"""
    try:
        st = os.stat(path)
    except OSError as e:
        return None, "钥匙文件读不到：{}（{}）".format(path, e)
    mode = stat.S_IMODE(st.st_mode)
    if mode != 0o600:
        return None, "钥匙文件权限是 {:03o}，要是 600（只有本人能读写）：chmod 600 {}".format(mode, path)
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            key = f.readline().rstrip("\r\n").strip()
    except OSError as e:
        return None, "钥匙文件读不到：{}（{}）".format(path, e)
    if len(key) < KEY_MIN_LEN:
        return None, "钥匙太短：{} 个字符，至少要 {} 个字符。换一串长一点的写进 {} 里".format(
            len(key), KEY_MIN_LEN, path)
    return key, ""


def redact_key(text):
    return re.sub(r"([?&]k=)[^&\s\"']*", r"\1***", str(text))


def api_payload(now=None, days=7.0, project="", ver="", compare=""):
    """只读 JSON 接口数据：核心复盘字段来自 report.snapshot（与 fac report --json 同源），再带实时段。"""
    now = float(now if now is not None else time.time())
    days = _clamp_days(days)
    data = collect(now=now, days=days, project=project or None, ver=ver or None, compare=compare or None)
    snap = data.get("report") or report_snapshot(roots=read_projects_safe(), days=days, now=now,
                                                 project=project or None, ver=ver or None,
                                                 compare=compare or None)
    out = dict(snap)
    out["schema"] = 2
    out["now"] = data.get("now", now)
    out["days"] = days
    running, waiting = _public_live_rows(data)
    for k in ("summary", "alerts", "machines", "pending_issues", "disp_alive",
              "machines_full", "charts", "project_unmerged", "cache_modes"):
        out[k] = data.get(k)
    out["running"] = running
    out["waiting"] = waiting
    out["markdown"] = _markdown_of(snap)
    return out


class BoardHandler(http.server.BaseHTTPRequestHandler):
    server_version = "fac-board"

    def log_message(self, fmt, *args):
        try:
            msg = fmt % args
        except Exception:
            msg = str(fmt)
        msg = redact_key(msg)
        try:
            sys.stderr.write("{} - - [{}] {}\n".format(
                self.client_address[0], self.log_date_time_string(), msg))
            sys.stderr.flush()
        except Exception:
            pass

    def _secure(self, status, ctype, length, extra=()):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(length))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Robots-Tag", "noindex")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Content-Security-Policy",
                         "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
                         "img-src data:; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'")
        for k, v in extra:
            self.send_header(k, v)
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

    def _cookie_digest(self):
        raw = self.headers.get("Cookie", "") or ""
        for part in raw.split(";"):
            k, sep, v = part.strip().partition("=")
            if sep and k.strip() == COOKIE_NAME:
                return v.strip()
        return ""

    def _cookie_ok(self):
        expected = getattr(self.server, "key_digest", "") or ""
        got = self._cookie_digest()
        if not expected or not got:
            return False
        return hmac.compare_digest(got.encode("utf-8"), expected.encode("utf-8"))

    def _key_auth(self, parts, head=False):
        """钥匙开着时：没开返回 True；处理掉（302/404）返回 None；有 cookie 放行返回 True。"""
        key = getattr(self.server, "key", None)
        if key is None:
            return True
        qs = parse_qs(parts.query, keep_blank_values=True)
        if "k" in qs:
            provided = (qs.get("k") or [""])[0]
            if parts.path == "/" and hmac.compare_digest(provided.encode("utf-8"), key.encode("utf-8")):
                cookie = "{}={}; Max-Age={}; Path=/; HttpOnly; Secure; SameSite=Lax".format(
                    COOKIE_NAME, self.server.key_digest, COOKIE_MAX_AGE)
                self._secure(302, "text/plain; charset=utf-8", 0,
                             [("Location", "/"), ("Set-Cookie", cookie)])
                return None
            self._not_found(head)
            return None
        if not self._cookie_ok():
            self._not_found(head)
            return None
        return True

    def _respond(self, head=False):
        parts = urlsplit(self.path)
        path = parts.path
        if path == "/health":
            body = b"ok\n"
            self._secure(200, "text/plain; charset=utf-8", len(body))
            if not head:
                self.wfile.write(body)
            return
        if self._key_auth(parts, head) is None:
            return
        if path == "/":
            body = self.server.cache.get()
            self._secure(200, "text/html; charset=utf-8", len(body))
            if not head:
                self.wfile.write(body)
            return
        if path == "/api/data":
            self._api_data(parts, head)
            return
        self._not_found(head)

    def _api_data(self, parts, head=False):
        qs = parse_qs(parts.query, keep_blank_values=True)
        def one(name, default=""):
            v = (qs.get(name) or [default])[0]
            return clean_text(v, 200)
        days_raw = one("days", "7") or "7"
        try:
            days = float(days_raw)
            if not math.isfinite(days) or days <= 0:
                days = 7.0
            elif days > MAX_API_DAYS:
                days = MAX_API_DAYS
        except (TypeError, ValueError):
            days = 7.0
        project = one("project", "")
        ver = one("ver", "")
        compare = one("compare", "")
        try:
            payload = api_payload(days=days, project=project, ver=ver, compare=compare)
        except ValueError as e:
            body = (clean_text(str(e)) or "bad request").encode("utf-8") + b"\n"
            self._secure(400, "text/plain; charset=utf-8", len(body))
            if not head:
                self.wfile.write(body)
            return
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self._secure(200, "application/json; charset=utf-8", len(body))
        if not head:
            self.wfile.write(body)

    def _method_guard(self, head=False):
        parts = urlsplit(self.path)
        if parts.path == "/health":
            self._method_not_allowed(head)
            return
        key = getattr(self.server, "key", None)
        if key is not None:
            qs = parse_qs(parts.query, keep_blank_values=True)
            if "k" in qs:
                provided = (qs.get("k") or [""])[0]
                if not hmac.compare_digest(provided.encode("utf-8"), key.encode("utf-8")):
                    self._not_found(head)
                    return
            elif not self._cookie_ok():
                self._not_found(head)
                return
        self._method_not_allowed(head)

    def do_GET(self):
        self._respond(False)

    def do_HEAD(self):
        self._respond(True)

    def do_POST(self):
        self._method_guard(False)

    def do_PUT(self):
        self._method_guard(False)

    def do_DELETE(self):
        self._method_guard(False)

    def do_PATCH(self):
        self._method_guard(False)

    def do_OPTIONS(self):
        self._method_guard(False)


class BoardServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, addr, handler, cache, key=None):
        self.cache = cache
        self.key = key
        self.key_digest = hashlib.sha256(key.encode("utf-8")).hexdigest() if key else ""
        super().__init__(addr, handler)


def make_server(port, out_path=None, key=None):
    port = int(port)
    cache = PageCache(out_path, serve=True)
    return BoardServer(("127.0.0.1", port), BoardHandler, cache, key=key)


def remote_shell(env=None):
    """按任务书口径判断：有 SSH_CONNECTION、又没有桌面环境，才算工厂在远程机器上。"""
    env = os.environ if env is None else env
    if not env.get("SSH_CONNECTION"):
        return False
    return not any(env.get(k) for k in ("DISPLAY", "WAYLAND_DISPLAY", "XDG_CURRENT_DESKTOP", "DESKTOP_SESSION"))


def serve_open_hint(port):
    if remote_shell():
        return ("工厂在远程机器上：自己看先 ssh -L {p}:127.0.0.1:{p} <这台机器的 ssh 名>，"
                "再开 http://127.0.0.1:{p}/；手机或常看用已有的隧道或反向代理，"
                "出公网先跟用户说清并带 --key-file。").format(p=int(port))
    return "工厂就在这台机器上：浏览器直接打开上面的地址；要出公网先跟用户说清并带 --key-file。"


def main(argv):
    ap = argparse.ArgumentParser(
        description="厂况页：fac board [--out 文件] | --serve [端口] [--key-file 文件]",
        epilog="""打开方式：
  --serve 永远只监听 127.0.0.1，不许改成 0.0.0.0。智能体先判断工厂装在哪：就在用户面前的电脑，直接打开 http://127.0.0.1:端口；远程 shell（有 SSH_CONNECTION、没有桌面）才需要穿透。穿透由用户自己的智能体按用户手上有什么选：自己看用 ssh -L；要手机看、常看用用户已有的隧道或反向代理。仓库不带任何通道配置。出公网必须带 --key-file；页面有项目名和活名，开之前先跟用户说清。""",
        formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=None, help="HTML 输出文件")
    ap.add_argument("--serve", nargs="?", const=DEFAULT_PORT, type=int, default=None,
                    help="只在本机 127.0.0.1 开服务，默认端口 %d" % DEFAULT_PORT)
    ap.add_argument("--key-file", default=None, help="公网访问用的钥匙文件（一行至少 24 个字符，权限 600）")
    args = ap.parse_args(argv)
    if args.serve is not None:
        if args.serve < 0 or args.serve > 65535:
            print("端口要写 0 到 65535", file=sys.stderr)
            return 2
        key = None
        if args.key_file:
            key, err = read_key_file(args.key_file)
            if err:
                print(err, file=sys.stderr)
                return 2
        out_path = args.out or default_out()
        srv = make_server(args.serve, out_path, key=key)
        host, port = srv.server_address
        print("http://{}:{}/".format(host, port), flush=True)
        print(serve_open_hint(port), flush=True)
        try:
            srv.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            srv.server_close()
        return 0
    if args.key_file:
        print("--key-file 只在 --serve 时用", file=sys.stderr)
        return 2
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
