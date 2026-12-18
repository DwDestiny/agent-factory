#!/usr/bin/env python3
"""厂况页：一页看清工厂现在怎么样。

Input:  在册项目（dispatch.read_projects）、项目队列/泵状态/占用账/费用记录/合并记录、
        本机 ~/.config/factory/probe/ 的只读探测缓存。
Output: 自带样式的静态 HTML（默认 ~/.config/factory/board/index.html，原子替换），或本机 HTTP 服务。
Pos:    `fac board` 的入口；数据来源只读现有文件，不为这一页连远程、不新造采样。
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
import placing  # noqa: E402
import places as places_mod  # noqa: E402
import pump  # noqa: E402
try:   # scripts/report.py：统一复盘口径；隔离夹具没拷它时优雅降级
    import report as report_mod  # noqa: E402
except ImportError:  # pragma: no cover
    report_mod = None

STALE_S = 30
DEFAULT_PORT = 8790
COOKIE_NAME = "fac_board"
COOKIE_MAX_AGE = 31536000
KEY_MIN_LEN = 24
COOLDOWN_MAX_S = 691200
QUOTA_MARKERS = ("quota-exhausted.txt", "ratelimit.txt", "cooldown")
JUDGE_ROLES = ("审查", "验收")
NOT_STARTED_RCS = (2, 73, 74, 75, 77, 125, 126, 127)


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


def report_snapshot(roots=None, days=7.0, now=None, project=None):
    """同源快照：和 fac report --json 用 scripts/report.py 同一个 snapshot()，看板数据 API 直接从这儿取。"""
    if report_mod is None:
        return {"days": days, "project_names": [], "projects": [], "by_project": [],
                "engines": [], "by_engine": [],
                "overview": {"total": 0, "total_dispatch": 0, "done": 0, "completion_rate": None,
                             "failed": 0, "fail_kinds": {}, "fail_kind": {},
                             "merged": 0, "bypass": 0, "first_pass": {"n": 0, "passed": 0, "pct": None},
                             "wall": {"n": 0, "avg_s": None, "median_s": None},
                             "handoff": {"n": 0, "avg_s": None, "median_s": None}}}
    if roots is None:
        roots = read_projects_safe()
    return report_mod.snapshot(roots, now=now, days=days, project=project)


def snapshot(roots=None, days=7.0, now=None, project=None):
    return report_snapshot(roots=roots, days=days, now=now, project=project)


collect_report = report_snapshot
report_data = report_snapshot
stats_snapshot = report_snapshot


def enabled_engines():
    """和 scripts/fac 的 engines() 同一套：FAC_ENGINES（环境或本机 config）优先，其次是可执行的启动脚本。"""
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
        return sorted({x for x in val.replace(",", " ").split() if x})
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

    annotate_costs(costs)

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
    for r in running:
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
        machines.append({"name": name, "display": "本机" if name == "local" else name,
                         "running": len(rows), "used": used, "total": total})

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
    try:
        for n in os.listdir(os.path.join(fac_home(), "cooldown")):
            if os.path.isfile(os.path.join(fac_home(), "cooldown", n)):
                wnames.add(n)
    except OSError:
        pass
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
    try:
        snap = report_snapshot(roots=roots, days=7.0, now=now)
    except Exception:
        snap = report_snapshot(roots=[], days=7.0, now=now)
    return {"now": now, "summary": summary, "alerts": alerts, "machines": machines,
            "running": running, "waiting": waiting, "charts": charts,
            "project_table": project_table, "worker_table": worker_table,
            "report": snap, "overview": snap.get("overview") or {},
            "engines": snap.get("engines") or [], "by_project": snap.get("by_project") or [],
            "has_projects": bool(roots), "disp_alive": bool(alive)}


# ---------- HTML ----------

CSS = """
:root{color-scheme:light dark;--bg:#fff;--ink:#161616;--muted:#6b6b6b;--line:#e8e8e8;--soft:#b8b8b8;--accent:#b43a1e;--bar-done:#6b8fa8;--bar-fail:#efc0aa}
@media (prefers-color-scheme:dark){:root{--bg:#101010;--ink:#ededed;--muted:#9a9a9a;--line:#282828;--soft:#565656;--accent:#f08a68;--bar-done:#5d86a3;--bar-fail:#c18a70}}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--ink);font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Hiragino Sans GB","Microsoft YaHei",sans-serif;font-size:16px;line-height:1.5;font-variant-numeric:tabular-nums}
main{max-width:1080px;margin:0 auto;padding:34px 20px 64px}
head,header{display:block}
h1{font-size:1.7rem;line-height:1.35;font-weight:600;letter-spacing:-.01em;margin:0 0 .35rem}
h2{font-size:1.05rem;font-weight:600;margin:2.2rem 0 .7rem}
h3{font-size:.95rem;font-weight:600;margin:1.2rem 0 .45rem;color:var(--muted)}
p{margin:.35rem 0}
.num{color:inherit;font-weight:inherit}
.updated{font-size:.82rem;color:var(--muted)}
.muted{color:var(--muted)}
.small{font-size:.85rem}
.why{color:var(--accent)}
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
.charts{max-width:100%}
.chart{margin:.25rem 0 .8rem;max-width:100%}
.chart-title{font-size:.85rem;color:var(--muted);margin:0 0 .28rem;line-height:1.3}
.chart-body{display:flex;align-items:stretch;gap:6px}
.y-axis{position:relative;width:26px;height:118px;flex:0 0 26px;font-size:12px;color:var(--muted);line-height:1.2}
.y-axis span{position:absolute;right:0;white-space:nowrap}
.y-axis span.top{top:0}
.y-axis span.mid{top:50%;transform:translateY(-50%)}
.y-axis span.bottom{bottom:0}
.chart-plot{position:relative;flex:1;min-width:0;height:118px}
.chart svg{display:block;width:100%;height:118px;overflow:visible}
.chart .bar-done{fill:var(--bar-done)}
.chart .bar-fail{fill:var(--bar-fail)}
.chart .conc{fill:none;stroke:var(--bar-done);stroke-width:2;vector-effect:non-scaling-stroke}
.conc-dot{position:absolute;width:5px;height:5px;border-radius:50%;background:var(--bar-done);transform:translate(-50%,-50%);pointer-events:none}
.chart .hit{fill:transparent;cursor:pointer}
.chart .hit:focus{outline:none}
.chart .grid{stroke:var(--line);stroke-width:1;vector-effect:non-scaling-stroke}
.x-axis{position:relative;height:17px;margin-left:32px;font-size:12px;color:var(--muted);line-height:1.2}
.x-axis span{position:absolute;top:0;white-space:nowrap}
.tip{position:fixed;z-index:9;max-width:300px;padding:.38rem .55rem;background:var(--bg);color:var(--ink);border:1px solid var(--line);font-size:.8rem;line-height:1.4;pointer-events:none;display:none;white-space:normal;overflow-wrap:anywhere}
.tip.show{display:block}
details{margin-top:.55rem}
summary{cursor:pointer;color:var(--muted);font-size:.88rem}
details table{margin-top:.4rem}
ul.plain{margin:.2rem 0;padding-left:1.1rem}
@media (max-width:620px){
 main{padding:24px 16px 48px}
 h1{font-size:1.4rem}
 th{white-space:nowrap;font-size:.78rem;padding-right:.35rem}
 td{padding-right:.35rem;font-size:.86rem}
 table.stack,table.stack tbody,table.stack tr,table.stack td{display:block;width:100%}
 table.stack thead{display:none}
 table.stack tr{padding:.52rem 0}
 table.stack tr+tr{border-top:1px solid var(--line)}
 table.stack td{border:0!important;padding:0;display:inline;margin-right:.7em}
 table.stack td::before{content:attr(data-label) "：";color:var(--muted)}
 table.stack td.empty{display:none}
 table.stack td.time::before{content:none}
 table.stack td.job{display:block;font-weight:600;margin:0 0 .1rem}
 table.stack td.job::before{content:none}
 table.stack tr.group-row{padding:.45rem 0 0}
 table.stack tr.group-row td{display:block;font-size:.8rem;color:var(--muted)}
 table.stack tr.group-row td::before{content:none}
 .meter{width:84px}
 .y-axis{width:24px;flex-basis:24px}
 .x-axis{margin-left:30px}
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
    if(kind==='line'){var c=el.getAttribute('data-conc');return fmtDate(s,'day')+(c===''?' 没有采样记录':' 同时在跑 '+c+' 件');}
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
                             "role": role_text(r.get("role")) or "—",
                             "engine": r.get("engine") or "—",
                             "place": "本机" if r.get("place") == "local" else (r.get("place") or "—"),
                             "last": "已跑 " + when, "state": "run"})
            else:
                age = (now - r["since"]) if r.get("since") else None
                when = fmt_duration(age) if age is not None else "—"
                why = (r.get("why") or "").strip()
                if not why or why == "排着":
                    if age is not None and age > 300:
                        why = "排了 {} 分钟，原因没记".format(int(age // 60))
                    else:
                        why = "刚排上，马上派"
                prefix = "" if why.startswith("等") else "等："
                who = (r.get("engine") or "") if r.get("kind") == "quota" else (r.get("engine") or "")
                rows.append({"project": pname, "job": r["job"],
                             "role": role_text(r.get("role")),
                             "engine": who, "place": "",
                             "last": "{}{} · 已等 {}".format(prefix, why, when), "state": "wait"})
    if not rows:
        return '<p class="muted">没有在跑或等着的活。</p>'

    def cell(label, value, cls=""):
        value = value or ""
        c = " " + cls if cls else ""
        if not value:
            return '<td class="empty{}" data-label=""></td>'.format(c)
        return '<td class="{}" data-label="{}">{}</td>'.format(cls.strip(), esc(label), esc(value)) if cls else \
            '<td data-label="{}">{}</td>'.format(esc(label), esc(value))

    def table_for(sub_rows, include_group=True):
        out = ['<table class="stack"><thead><tr><th>活</th><th>做什么</th>'
               '<th>谁在做</th><th>在哪台</th><th>多久了 / 等什么</th></tr></thead><tbody>']
        cur = None
        for r in sub_rows:
            if include_group and r["project"] != cur:
                cur = r["project"]
                n_run = sum(1 for x in rows if x["project"] == cur and x["state"] == "run")
                n_wait = sum(1 for x in rows if x["project"] == cur and x["state"] == "wait")
                out.append('<tr class="group-row"><td colspan="5">{} · {} 件在跑，{} 件在等</td></tr>'.format(
                    esc(cur), n_run, n_wait))
            out.append('<tr>'
                       '<td class="job" data-label="活">{}</td>'
                       '{}'
                       '{}'
                       '{}'
                       '{}'
                       '</tr>'.format(esc(r["job"]),
                                      cell("做什么", r["role"]),
                                      cell("谁在做", r["engine"]),
                                      cell("在哪台", r["place"]),
                                      '<td class="time" data-label="">{}</td>'.format(esc(r["last"]))))
        out.append("</tbody></table>")
        return "".join(out)

    first, rest = rows[:20], rows[20:]
    out = [table_for(first)]
    if rest:
        out.append('<details><summary>还有 {} 行，点开看</summary>{}</details>'.format(
            len(rest), table_for(rest, include_group=False)))
    return "".join(out)


def _y_axis(ytop):
    mid = ytop / 2.0
    def f(v):
        if abs(v - round(v)) < 1e-9:
            return str(int(round(v)))
        return fmt_num(v)
    return ('<div class="y-axis"><span class="top">{}</span><span class="mid">{}</span>'
            '<span class="bottom">0</span></div>').format(esc(f(ytop)), esc(f(mid)))


def _x_labels(buckets):
    out = ['<div class="x-axis">']
    for i in (0, 6, 12, 18, 23):
        if i >= len(buckets):
            continue
        b = buckets[i]
        x = (i + 0.5) * 100.0 / 24.0
        if i == 0:
            left = max(0.0, x)
            tr = "translateX(0)"
        elif i == 23:
            left = min(100.0, x + 2.0)
            tr = "translateX(-100%)"
        else:
            left = x
            tr = "translateX(-50%)"
        iso = iso_utc(b["t0"])
        fb = time.strftime("%H:00 UTC", time.gmtime(b["t0"]))
        out.append('<span style="left:{:.2f}%;transform:{}" data-utc-label="{}" data-kind="hour">{}</span>'.format(
            left, tr, esc(iso), esc(fb)))
    out.append("</div>")
    return "".join(out)


def _svg_bar_chart(data):
    buckets = data["charts"]["buckets"]
    max_total = max([b["done"] + b["failed"] for b in buckets] or [0])
    ytop = max(2, max_total)
    W, H = 240.0, 100.0
    slot = W / 24.0
    bw = max(2.0, slot * 0.72)
    out = ['<svg viewBox="0 0 240 100" preserveAspectRatio="none" role="img" aria-label="近 24 小时每小时做完的件数和没做成的件数">']
    for frac in (0.0, 0.5, 1.0):
        y = H * frac
        out.append('<line class="grid" x1="0" y1="{:.3f}" x2="240" y2="{:.3f}"/>'.format(y, y))
    for i, b in enumerate(buckets):
        x = i * slot + (slot - bw) / 2.0
        done, failed = b["done"], b["failed"]
        total = done + failed
        h_total = H * total / ytop
        h_fail = H * failed / ytop
        h_done = H * done / ytop
        y_base = H
        if failed:
            out.append('<rect class="bar-fail" x="{:.3f}" y="{:.3f}" width="{:.3f}" height="{:.3f}"/>'.format(
                x, y_base - h_total, bw, h_fail))
        if done:
            out.append('<rect class="bar-done" x="{:.3f}" y="{:.3f}" width="{:.3f}" height="{:.3f}"/>'.format(
                x, y_base - h_done, bw, h_done))
        iso = iso_utc(b["t0"])
        fallback = "{} UTC 做完 {} 件，没做成 {} 件".format(
            time.strftime("%m-%d %H:%M", time.gmtime(b["t0"])), done, failed)
        out.append('<rect class="hit" x="{:.3f}" y="0" width="{:.3f}" height="100" tabindex="0" '
                   'data-kind="bar" data-utc="{}" data-done="{}" data-fail="{}"><title>{}</title></rect>'.format(
                       i * slot, slot, esc(iso), done, failed, esc(fallback)))
    out.append("</svg>")
    return "".join(out)


def _svg_line_chart(data):
    buckets = data["charts"]["buckets"]
    vals = [b["conc"] for b in buckets if b.get("conc") is not None]
    ytop = max(2, max(vals or [0]))
    W, H = 240.0, 100.0
    slot = W / 24.0
    out = ['<svg viewBox="0 0 240 100" preserveAspectRatio="none" role="img" aria-label="近 24 小时同时在跑的件数">']
    for frac in (0.0, 0.5, 1.0):
        y = H * frac
        out.append('<line class="grid" x1="0" y1="{:.3f}" x2="240" y2="{:.3f}"/>'.format(y, y))

    def point(i, value):
        return ((i + 0.5) * slot, H * (1.0 - value / ytop))

    segments = []
    cur = []
    for i, b in enumerate(buckets):
        v = b.get("conc")
        if v is None:
            if cur:
                segments.append(cur)
                cur = []
            continue
        cur.append((i,)+ point(i, v))
    if cur:
        segments.append(cur)
    for seg in segments:
        if len(seg) == 1:
            _i, x, y = seg[0]
            x0, x1 = max(0.0, x - slot * 0.25), min(W, x + slot * 0.25)
            out.append('<line class="conc" x1="{:.3f}" y1="{:.3f}" x2="{:.3f}" y2="{:.3f}"/>'.format(x0, y, x1, y))
        else:
            pts = " ".join("{:.3f},{:.3f}".format(x, y) for _i, x, y in seg)
            out.append('<polyline class="conc" points="{}"/>'.format(pts))
    dot = ""
    for i in range(len(buckets) - 1, -1, -1):
        v = buckets[i].get("conc")
        if v is None:
            continue
        x, y = point(i, v)
        dot = '<span class="conc-dot" style="left:{:.4f}%;top:{:.4f}%"></span>'.format(x * 100.0 / W, y)
        break
    for i, b in enumerate(buckets):
        iso = iso_utc(b["t0"])
        conc = b.get("conc")
        if conc is None:
            fb = "{} UTC 没有采样记录".format(time.strftime("%m-%d %H:%M", time.gmtime(b["t0"])))
            conc_txt = ""
        else:
            fb = "{} UTC 同时在跑 {} 件".format(time.strftime("%m-%d %H:%M", time.gmtime(b["t0"])), conc)
            conc_txt = str(conc)
        out.append('<rect class="hit" x="{:.3f}" y="0" width="{:.3f}" height="100" tabindex="0" '
                   'data-kind="line" data-utc="{}" data-conc="{}"><title>{}</title></rect>'.format(
                       i * slot, slot, esc(iso), esc(conc_txt), esc(fb)))
    out.append("</svg>")
    if dot:
        out.append(dot)
    return "".join(out)


def _render_charts(data):
    charts = data["charts"]
    done = charts["done_total"]
    failed = charts["failed_total"]
    maxc = charts["max_conc"]
    judge_fail = charts.get("judge_fail_total", 0)
    merged = data.get("summary", {}).get("merged24", 0)
    if done or failed or maxc:
        concl = "近 24 小时做成 {} 件，合了 {} 件，验收没过 {} 件；最多同时有 {} 件在跑。".format(
            done, merged, judge_fail, maxc)
    else:
        concl = "最近 24 小时还没有做完的记录。"
    reasons = charts.get("failed_reasons") or {}
    if failed:
        order = ["超时", "中途停掉", "没起来", "工人报错退出", "其他", "原因没记"]
        parts = []
        for k in order:
            if reasons.get(k):
                parts.append("{} {}".format(k, reasons[k]))
        for k in sorted(reasons):
            if k not in order and reasons[k]:
                parts.append("{} {}".format(k, reasons[k]))
        fail_line = "没做成 {} 件：{}。".format(failed, "、".join(parts))
    else:
        fail_line = "没做成 0 件。"
    bar_top = max(2, max([b["done"] + b["failed"] for b in charts["buckets"]] or [0]))
    line_vals = [b["conc"] for b in charts["buckets"] if b.get("conc") is not None]
    line_top = max(2, max(line_vals or [0]))
    xlabels = _x_labels(charts["buckets"])
    line_title = "同时在跑几件"
    if charts.get("conc_source") == "cost":
        line_title += " · 按做完的算"
    elif charts.get("sample_start") and charts.get("window_start") and charts["sample_start"] > charts["window_start"] + 1:
        line_title += " · 从 {} 起有记录".format(_time_el(charts["sample_start"], "hour"))
    return ('<p class="small">{}</p>\n'
            '<div class="charts">\n'
            '<div class="chart"><div class="chart-title">每小时做完几件（浅色是没做成的）</div>'
            '<div class="chart-body">{}<div class="chart-plot">{}</div></div>{}</div>\n'
            '<div class="chart"><div class="chart-title">{}</div>'
            '<div class="chart-body">{}<div class="chart-plot">{}</div></div>{}</div>\n'
            '</div>\n'
            '<p class="small">{}</p>').format(
                esc(concl), _y_axis(bar_top), _svg_bar_chart(data), xlabels,
                line_title, _y_axis(line_top), _svg_line_chart(data), xlabels, esc(fail_line))


def _render_week_table(rows, first_col, kind="project"):
    if kind == "worker":
        out = ['<table><thead><tr><th>工人</th><th>现在</th><th>做成</th><th>合了</th>'
               '<th>做成率</th><th>通常多久</th></tr></thead><tbody>']
    else:
        out = ['<table><thead><tr><th>{}</th><th>做成</th><th>合了</th><th>没合</th>'
               '<th>做成率</th><th>通常多久</th></tr></thead><tbody>'.format(esc(first_col))]
    for r in rows:
        med = fmt_duration(r["median"]) if r.get("median") is not None else "—"
        if kind == "worker":
            if r.get("status") == "已停用":
                now_html = '<td class="muted">已停用</td>'
            elif r.get("cooldown_until"):
                until = float(r["cooldown_until"])
                if r.get("cooldown_cross_day"):
                    # 跨天：直接给 MM-DD HH:MM（原因），服务端时区的日期不会和浏览器差一天
                    txt = r.get("cooldown_text") or format_cooldown(
                        until, r.get("cooldown_reason") or "", r.get("cooldown_now") or time.time())
                    now_txt = '<span data-until="{}" data-utc="{}" data-kind="day">{}</span>'.format(
                        esc(int(until)), esc(iso_utc(until)), esc(txt))
                else:
                    # 当天：文字放 <time> 里由浏览器按当地时区换成 HH:MM；服务端先给本机时区的 HH:MM 兜底
                    try:
                        fb = time.strftime("%H:%M", time.localtime(until))
                    except (ValueError, OverflowError, OSError):
                        fb = ""
                    now_txt = '<time data-until="{}" data-utc="{}" data-kind="hour">{}</time>'.format(
                        esc(int(until)), esc(iso_utc(until)), esc(fb or "%02d:%02d" % (int(until) // 3600 % 24, int(until) % 3600 // 60)))
                now_cell = '额度用完，到 {} 恢复'.format(now_txt)
                now_html = '<td class="why">{}</td>'.format(now_cell)
            else:
                now_html = '<td>能接活</td>'
            out.append('<tr><td>{}</td>{}<td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>'.format(
                esc(r["name"]), now_html, esc(r["done"]), esc(r["merged"]),
                esc(r["rate"]), esc(med)))
        else:
            um = r.get("unmerged")
            um_txt = "" if um is None else str(um)
            out.append('<tr><td>{}</td><td>{}</td><td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>'.format(
                esc(r["name"]), esc(r["done"]), esc(r["merged"]), esc(um_txt),
                esc(r["rate"]), esc(med)))
    if not rows:
        out.append('<tr><td colspan="6" class="muted">还没有记录。</td></tr>')
    out.append("</tbody></table>")
    return "".join(out)


def render(data):
    s = data["summary"]
    now = data["now"]
    headline = '现在 {} 件在跑，{} 件在等。近 24 小时做成 {} 件，合了 {} 件。'.format(
        s["running"], s["waiting"], s.get("done24", 0), s.get("merged24", 0))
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
    ).format(CSS, esc(headline), _time_el(now, "time"), _render_alerts(data),
             _render_machines(data), _render_jobs(data), _render_charts(data),
             _render_week_table(data["project_table"], "项目", "project"),
             _render_week_table(data["worker_table"], "工人", "worker"), JS)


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
        self._not_found(head)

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
    cache = PageCache(out_path)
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
