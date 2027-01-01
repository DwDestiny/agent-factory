#!/usr/bin/env python3
"""一键复盘：把各项目的 cost.jsonl / accepts.tsv / landed.tsv / bypass.tsv 汇成同一套口径。

Input:  fac report [--days N] [--period day|week|month] [--ver <版本号>] [--compare prev|<vA>..<vB>]
                    [--md] [--tz local|utc] [--project <名>] [--all] [--json] [--root <dir>]；
        也供 scripts/board.py、scripts/metrics.py、scripts/audit.py 复用这里的纯函数。
Output: 人能看的复盘（排版走 scripts/cli_ui.py，非 TTY 无 ANSI，文字走 placing.safe_text）、稳定 JSON（schema: 2）或 Markdown。
Pos:    scripts/fac 顶层 report) 直接调它；看板与监控读数同源，避免报表与看板数字打架。
"""
import json
import math
import os
import re
import statistics
import subprocess
import sys
import time
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
try:   # 软导入：老夹具只拷部分脚本时也能出静态快照，读数和冷却降级到内建清洗/解析
    import placing  # noqa: E402
except ImportError:  # pragma: no cover
    placing = None

try:
    import cli_ui  # noqa: E402
except ImportError:  # pragma: no cover
    cli_ui = None

try:   # scripts/quota.py：冷却文件名的统一过滤；老夹具没拷它时退回同样的规则
    import quota as quota_mod  # noqa: E402
except ImportError:  # pragma: no cover
    quota_mod = None

FAIL_KINDS = ("quota", "engine_fault", "time" + "out", "stopped", "env", "worker")
TIMEOUT_KIND = "time" + "out"
EXTERNAL_KINDS = ("quota", "engine_fault", "env")
QUALITY_KINDS = (TIMEOUT_KIND, "worker", "stopped")
JUDGE_ROLES = ("验收", "审查")
GRADE_DIMS = ("要求", "效率", "规矩")
ENV_REMARKS = ("环境失败", "没结论")
DAY_S = 86400.0
KIND_BUCKETS = ("arch", "dev", "review", "test", "debug")   # 5 维工种完成件数（调研/设计、作者、审查、验收、返工）
MAX_RANGE_DAYS = 366.0   # 自定义起止窗口最多看一年，再长就是拿错参数了
COOLDOWN_MAX_S = 691200
PERIOD_DAYS = {"day": 1.0, "week": 7.0, "month": 30.0}


def clean(value):
    """给人看/进 JSON 的文字统一洗一遍：去控制字符、压空白（和终端输出共用 placing.safe_text）。"""
    raw = value if value is not None else ""
    if placing is not None:
        raw = placing.safe_text(raw, False)
    else:
        raw = str(raw)
        raw = "".join(ch for ch in raw if ch >= " " or ch in "\n\t")
    return " ".join(str(raw).split())


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def epoch(value):
    """ISO-8601 时间（Z 或 ±HH:MM 时区偏移）或纪秒转 UTC epoch；无时区按 UTC；认不出返回 None。"""
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        try:
            v = float(value)
            return v if math.isfinite(v) else None
        except (ValueError, OverflowError):
            return None
    if not isinstance(value, str):
        return None
    s = value.strip()
    if not s:
        return None
    if s[-1] in ("Z", "z"):
        s = s[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(s)
    except (ValueError, TypeError):
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    try:
        return dt.timestamp()
    except (ValueError, OverflowError, OSError):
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


def _num_or_none(value):
    return num(value, None)


def _mean(values):
    v = [float(x) for x in values if x is not None]
    return (sum(v) / len(v)) if v else None


def _clean_num(value, digits=1):
    if value is None:
        return None
    v = round(float(value), digits)
    if abs(v - round(v)) < 1e-9:
        return int(round(v))
    return v


def _signed(value, digits=1):
    """带正负号的变化量文字（整数不带小数点，其余保留一位）；没有基线时返回 None。"""
    if value is None:
        return None
    v = round(float(value), digits)
    if abs(v) < (0.5 * 10 ** (-digits) if digits > 0 else 0.5):
        return "0"
    if abs(v - round(v)) < 0.05:
        d = int(round(v))
        return "%+d" % d
    return "%+.1f" % v


def normalize_tz(value):
    s = str(value or "local").strip().lower()
    if s in ("utc", "utc+00:00", "utc-00:00", "gmt", "z"):
        return "utc"
    if s in ("local", "localtime", ""):
        return "local"
    return None


def tz_label(tz="local", now=None):
    """标题/scope 里的时区标注：UTC 或 UTC+08:00 这样的偏移；本地偏移跟着当前时刻。"""
    if normalize_tz(tz) == "utc":
        return "UTC"
    now = time.time() if now is None else float(now)
    off = 0
    try:
        off = int(time.localtime(now).tm_gmtoff)
    except (AttributeError, ValueError, OverflowError, OSError):
        z = time.strftime("%z", time.localtime(now))
        if len(z) == 5 and z[0] in "+-" :
            try:
                off = (int(z[1:3]) * 3600 + int(z[3:5]) * 60) * (1 if z[0] == "+" else -1)
            except ValueError:
                off = 0
    if off == 0:
        return "UTC"
    sign = "+" if off > 0 else "-"
    a = abs(off)
    return "UTC{}{:02d}:{:02d}".format(sign, a // 3600, (a % 3600) // 60)


def _version_key(value):
    parts = re.split(r"(\d+)", str(value or ""))
    out = []
    for part in parts:
        if part.isdigit():
            out.append((0, int(part)))
        elif part:
            out.append((1, part))
    return out


def _jsonl_window(path, t0, t1):
    out = []
    for d in jsonl_rows(path):
        t = epoch(d.get("ts", d.get("t")))
        if t is None:
            continue
        if t0 <= t <= t1:
            out.append(d)
    return out


DIFF_MAX_LINES_DEFAULT = 1200
DIFF_MAX_FILES_DEFAULT = 12


def _diff_positive_int_env(name, default):
    raw = (os.environ.get(name) or "").strip()
    if not raw:
        return default
    try:
        n = int(raw)
    except ValueError:
        return default
    return n if n > 0 else default


def _diff_size_items(rows, project=""):
    """metrics-size.jsonl 的窗口行 → (t, row, files, lines, oversized, project)；缺字段按当前阈值现算。"""
    max_lines = _diff_positive_int_env("FAC_MAX_DIFF_LINES", DIFF_MAX_LINES_DEFAULT)
    max_files = _diff_positive_int_env("FAC_MAX_DIFF_FILES", DIFF_MAX_FILES_DEFAULT)
    items = []
    for d in rows or []:
        if not isinstance(d, dict):
            continue
        t = epoch(d.get("t", d.get("ts")))
        if t is None:
            continue
        files = max(0, int(num(d.get("files"), 0) or 0))
        ins = max(0, int(num(d.get("insertions"), 0) or 0))
        dels = max(0, int(num(d.get("deletions"), 0) or 0))
        lv = num(d.get("lines"), None)
        lines = int(lv) if lv is not None else ins + dels
        ov = d.get("oversized")
        if isinstance(ov, bool):
            oversized = ov
        else:
            ml = num(d.get("max_lines"), max_lines)
            mf = num(d.get("max_files"), max_files)
            oversized = lines > int(ml or 0) or files > int(mf or 0)
        items.append((t, d, files, lines, oversized, project))
    return items


def _dedup_diff_size_items(items):
    """按 (项目, 归一化分支名) 去重（取每条分支最终一轮，按 (t, round, 行序) 决胜）；
    缺分支名时退回活名，皆空退回行序。避免同一条分支多轮返工被重复算成多件超标包。"""
    best = {}
    for seq_idx, item in enumerate(items or []):
        t, d = item[0], item[1]
        proj = item[5] if len(item) > 5 else ""
        br_key = normalize_branch_key(d.get("br"))
        if br_key:
            key = (proj, "br", br_key)
        else:
            job = str(d.get("job") or "").strip()
            key = (proj, "job", job) if job else (proj, "idx", seq_idx)
        rn = max(0, int(num(d.get("round"), 0) or 0))
        rank = (t, rn, seq_idx)
        cur = best.get(key)
        if cur is None or rank >= cur[0]:
            best[key] = (rank, item)
    return [v[1] for v in best.values()]


def _diff_size_summary_items(items):
    raw_n = len(items or [])
    deduped = _dedup_diff_size_items(items)
    vals = [x[3] for x in deduped]
    oversized_items = [x for x in deduped if x[4]]
    recent = sorted(oversized_items, key=lambda x: (x[0], str(x[1].get("job") or "")), reverse=True)[:5]
    oversized_jobs = [{"job": str(x[1].get("job") or ""), "files": x[2], "lines": x[3]} for x in recent]
    n = len(deduped)
    med = None
    if vals:
        med = statistics.median(vals)
        med = int(med) if float(med).is_integer() else round(float(med), 1)
    return {"n": n, "raw_n": raw_n, "med_lines": med, "p90_lines": _quantile(vals, 0.9),
            "oversized_n": len(oversized_items),
            "oversized_pct": round(100.0 * len(oversized_items) / n, 1) if n else None,
            "oversized_jobs": oversized_jobs}


def _diff_size_summary(rows, project=""):
    return _diff_size_summary_items(_diff_size_items(rows, project=project))


def _diff_size_text(ds):
    ds = ds or {}
    n = ds.get("n") or 0
    if not n:
        return "实改体量：无样本"
    pct = ds.get("oversized_pct")
    return "实改体量：{} 件，中位 {} 行，P90 {} 行，超标 {} 件（{}）".format(
        n, ds.get("med_lines"), ds.get("p90_lines"), ds.get("oversized_n", 0),
        "—" if pct is None else "{:.1f}%".format(pct))


def read_pricing():
    """本机可选单价参考：<FAC_HOME>/pricing.json，按引擎写每百万 Token 的 input/cache_read/cache_write/output。
    文件不存在或格式不对就返回空表；公开仓库不写死任何模型价格。"""
    try:
        with open(os.path.join(fac_home(), "pricing.json"), encoding="utf-8") as f:
            raw = json.load(f)
    except (OSError, ValueError, UnicodeDecodeError):
        return {}
    if not isinstance(raw, dict):
        return {}
    if isinstance(raw.get("engines"), dict):
        raw = raw["engines"]
    out = {}
    for eng, p in raw.items():
        if not isinstance(eng, str) or not isinstance(p, dict):
            continue
        if not any(k in p for k in ("input", "cache_read", "cache_write", "output")):
            continue
        price = {}
        for k in ("input", "cache_read", "cache_write", "output"):
            v = num(p.get(k), None)
            price[k] = v if v is not None and v >= 0 else 0.0
        out[eng] = price
    return out


def _cache_tokens(row):
    inp = num(row.get("input_tokens", row.get("net_input_tokens", 0)), 0) or 0
    read = num(row.get("cache_read_tokens", row.get("cached_input_tokens", 0)), 0) or 0
    write = num(row.get("cache_write_tokens", row.get("cache_creation_tokens", 0)), 0) or 0
    out = num(row.get("output_tokens", row.get("completion_tokens", row.get("output", 0))), 0) or 0
    return max(0.0, float(inp)), max(0.0, float(read)), max(0.0, float(write)), max(0.0, float(out))


def _cache_hit_of(row):
    v = num(row.get("cache_hit_pct"), None)
    if v is not None:
        return round(v, 1)
    inp, read, write, _out = _cache_tokens(row)
    total = inp + read + write
    return round(100.0 * read / total, 1) if total else 0.0


def _cache_row_cost(row, price):
    if not isinstance(price, dict):
        return None
    inp, read, write, out = _cache_tokens(row)
    return (inp * float(price.get("input", 0.0)) + read * float(price.get("cache_read", 0.0)) +
            write * float(price.get("cache_write", 0.0)) + out * float(price.get("output", 0.0))) / 1000000.0


def _cache_summary(rows, pricing=None, with_by_mode=False):
    rows = [r for r in rows if isinstance(r, dict)]
    pricing = pricing or {}
    pcts, ins, costs = [], [], []
    read_sum = total = 0.0
    for r in rows:
        inp, read, write, _out = _cache_tokens(r)
        total += inp + read + write
        read_sum += read
        ins.append(inp)
        pcts.append(_cache_hit_of(r))
        eng = str(r.get("engine") or "")
        if eng and eng in pricing:
            c = _cache_row_cost(r, pricing[eng])
            if c is not None:
                costs.append(c)
    n = len(rows)
    if total:
        hit_weighted = round(100.0 * read_sum / total, 1)
    elif pcts:
        hit_weighted = round(sum(pcts) / len(pcts), 1)
    else:
        hit_weighted = None
    out = {
        "n": n,
        "hit_pct_med": round(float(statistics.median(pcts)), 1) if pcts else None,
        "hit_pct_weighted": hit_weighted,
        "avg_net_input": _clean_num(sum(ins) / n, 1) if n else None,
        "est_cost_usd_avg": round(sum(costs) / len(costs), 6) if costs else None,
    }
    if with_by_mode:
        groups = {}
        for r in rows:
            mode = str(r.get("mode") or "cold")
            groups.setdefault(mode, []).append(r)
        out["by_mode"] = {mode: _cache_summary(rs, pricing, False) for mode, rs in sorted(groups.items())}
    return out


def _incr_summary(rows, breakers=None):
    ci_total = ci_incr = accept_total = accept_incr = escaped = 0
    saved = 0.0
    for d in rows:
        if not isinstance(d, dict):
            continue
        kind = str(d.get("kind") or "")
        mode = str(d.get("mode") or "full")
        if kind == "accept":
            accept_total += 1
            if mode == "incremental":
                accept_incr += 1
        else:
            ci_total += 1
            if mode == "incremental":
                ci_incr += 1
        if mode == "incremental":
            saved += num(d.get("est_saved_s"), 0) or 0.0
        if d.get("escaped_at_full") is True or str(d.get("escaped_at_full") or "").lower() == "true":
            escaped += 1
    return {
        "ci_total": ci_total, "ci_incr": ci_incr, "ci_saved_s": _clean_num(saved, 1),
        "accept_total": accept_total, "accept_incr": accept_incr,
        "escaped_n": escaped,
        "escaped_pct": round(100.0 * escaped / ci_incr, 1) if ci_incr else (100.0 if escaped else 0.0),
        "breakers_open": list(breakers or []),
    }


def _empty_grades():
    return {d: {"pass": 0, "fail": 0} for d in GRADE_DIMS}


def _strip_ver_filter(rows, ver):
    if not ver:
        return rows
    return [c for c in rows if len(c) > 1 and str(c[1]).strip() == ver]


def _strip_job_suffix(job):
    """活名去掉验收/审查/CI 的尾巴，回落到同一个活的基名。"""
    s = str(job or "").strip()
    for suf in ("-验收", "-审查", "-ci"):
        if s.endswith(suf) and len(s) > len(suf):
            return s[:-len(suf)]
    return s


def _job_ver_map(rows_all):
    """cost.jsonl 建 job → ver、去后缀活基名 → ver 的映射（同名活出现在多个版本记成集合，不硬归）。"""
    by_job, by_base = {}, {}
    for r in rows_all:
        job = str(r.get("job") or "").strip()
        v = str(r.get("ver") or "").strip()
        if not job or not v:
            continue
        by_job.setdefault(job, set()).add(v)
        base = _strip_job_suffix(job)
        if base:
            by_base.setdefault(base, set()).add(v)
    return by_job, by_base


def _row_ver_set(row, vmap):
    by_job, by_base = vmap
    job = str(row.get("job") or "").strip()
    if not job:
        return set()
    if job in by_job:
        return by_job[job]
    base = _strip_job_suffix(job)
    return by_base.get(job) or by_base.get(base) or set()


def _filter_rows_by_ver(rows, ver, vmap):
    """metrics-cache / metrics-incremental 按 cost.jsonl 的版本归属过滤；归不到本版本的行不混入。"""
    if not ver:
        return list(rows)
    return [d for d in rows if _row_ver_set(d, vmap) == {ver}]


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
            "type": clean(raw.get("type")),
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


def _quantile(vals, q):
    v = sorted(x for x in vals if x is not None)
    if not v:
        return None
    return v[max(0, min(len(v) - 1, int(math.ceil(q * len(v))) - 1))]


def stat_block(vals):
    v = [float(x) for x in vals if x is not None]
    if not v:
        return {"n": 0, "avg_s": None, "median_s": None, "med_s": None, "p80_s": None, "sum_s": 0.0}
    med = round(float(statistics.median(v)), 1)
    p80 = _quantile(v, 0.8)
    return {"n": len(v), "avg_s": round(sum(v) / len(v), 1), "median_s": med, "med_s": med,
            "p80_s": round(float(p80), 1) if p80 is not None else None,
            "sum_s": round(sum(v), 1)}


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
    if placing is not None:
        until = placing.parse_uint(parts[0], None)
    else:
        try:
            n = int(parts[0])
            until = n if n >= 0 else None
        except (TypeError, ValueError):
            until = None
    if until is None:
        return None
    if not (now < until < now + COOLDOWN_MAX_S):
        return None
    reason = clean(parts[1]) if len(parts) > 1 else "额度用完"
    return {"until": float(until), "reason": reason or "额度用完"}


def format_cooldown(until, reason="", now=None, tz="local"):
    """冷却恢复时刻：当天只显示 HH:MM；跨天显示 MM-DD HH:MM（原因）。tz=utc 时按 UTC 切日期。"""
    if now is None:
        now = time.time()
    try:
        ts = float(until)
        nw = float(now)
    except (TypeError, ValueError, OverflowError):
        return ""
    conv = time.gmtime if normalize_tz(tz) == "utc" else time.localtime
    try:
        same_day = time.strftime("%Y-%m-%d", conv(ts)) == time.strftime("%Y-%m-%d", conv(nw))
        if same_day:
            return time.strftime("%H:%M", conv(ts))
        base = time.strftime("%m-%d %H:%M", conv(ts))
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


def _landed_entries(fd):
    """landed.tsv 全量（6 列格式不变，只读）：时间认不出的不要；分支名归一化，返工轮次照第 4 列整数。"""
    out = []
    for cols in tsv_rows(os.path.join(fd, "landed.tsv")):
        if not cols or not cols[0]:
            continue
        t = epoch(cols[0])
        if t is None:
            continue
        br = clean(cols[2]) if len(cols) > 2 else ""
        out.append({"t": t, "ver": clean(cols[1]) if len(cols) > 1 else "",
                    "branch": br, "key": normalize_branch_key(br),
                    "reviews": int(num(cols[3], 0) or 0) if len(cols) > 3 else 0})
    out.sort(key=lambda x: (x["t"], x["branch"]))
    return out


def _generation_start(land_times, key, t):
    """这条分支这一代从哪算起：同一条分支上一次合进主线的时刻；第一条是 0。"""
    prev = 0.0
    for x in land_times.get(key) or []:
        if x < t:
            prev = x
        else:
            break
    return prev


def _land_times(landed):
    times = {}
    for lr in landed:
        times.setdefault(lr["key"], []).append(lr["t"])
    for v in times.values():
        v.sort()
    return times


def _generation_bounds(landed):
    """每条 landed 记录的归属窗口：(上一代合入, 本代合入]，同一分支互不相交；同一时刻两条时后者为空窗。"""
    bounds = {}
    by_key = {}
    for lr in landed:
        by_key.setdefault(lr["key"], []).append(lr)
    for rows in by_key.values():
        prev = 0.0
        for lr in sorted(rows, key=lambda x: x["t"]):
            bounds[id(lr)] = (prev, lr["t"])
            prev = lr["t"]
    return bounds


def _mark_legacy_rework(rows, landed):
    """老 cost 行没写 type 时：同一 (项目, 分支) 在本代此前已经有过作者收工行，就按返工算（写进 legacy_rework）。
    “本代”同样从这条分支上一次合进主线算起，同名分支历史复用不会把上一代的作者行算进来。"""
    times = _land_times(landed)
    last = {}
    for r in sorted(rows, key=lambda x: x["t"]):
        if r.get("ph") == "start" or (r.get("role") or "") not in ("作者", ""):
            continue
        key = normalize_branch_key(r.get("br"))
        if not key:
            continue
        gen = _generation_start(times, key, r["t"])
        seen = last.get((r.get("root") or r.get("project"), key))
        r["legacy_rework"] = bool(seen is not None and seen > gen)
        last[(r.get("root") or r.get("project"), key)] = r["t"]


def _kind_of(row):
    """一件成功收工的活归到哪一维工种：arch / dev / review / test / debug；认不出来就不算。"""
    role = row.get("role") or ""
    job = str(row.get("job") or "")
    if role in ("调研", "设计"):
        return "arch"
    if role == "审查" or job.endswith("-审查"):
        return "review"
    if role in ("验收", "走查", "CI") or job.endswith(("-验收", "-走查", "-ci")):
        return "test"
    if role in ("作者", ""):
        if str(row.get("type") or "").startswith(("返工", "急修")) or row.get("legacy_rework"):
            return "debug"
        return "dev"
    return ""


def _deliveries(project, rows_all, tally_rows, size_rows, acc_rows, landed, landed_rows, maps):
    """逐笔交付明细：按归一化分支名 + 同分支互不相交的半开区间 (上一代合入, 本代合入] 把每笔账只归唯一一代。
    只出账上的字段（jobId、作者引擎、行数、验收轮次），不带绝对路径和凭据。"""
    times = _land_times(landed)
    bounds = _generation_bounds(landed)
    out = []
    for lr in landed_rows:
        key = lr["key"]
        lo, hi = bounds.get(id(lr)) or (_generation_start(times, key, lr["t"]), lr["t"])
        job, eng, wall, seen_t = "", "", 0.0, None
        author_rows = []
        for r in rows_all:
            if r.get("ph") == "start" or (r.get("role") or "") not in ("作者", ""):
                continue
            if normalize_branch_key(r.get("br")) != key or not (lo < r["t"] <= hi):
                continue
            author_rows.append(r)
            wall += r.get("wall_s") or 0.0
            if seen_t is None or r["t"] >= seen_t:
                seen_t, job, eng = r["t"], r.get("job") or job, r.get("engine") or eng
        for d in tally_rows:
            if str(d.get("role") or "") != "作者" or normalize_branch_key(d.get("br")) != key:
                continue
            t = epoch(d.get("t"))
            if t is None or not (lo < t <= hi):
                continue
            if seen_t is None or t >= seen_t:
                seen_t, job, eng = t, clean(d.get("job")) or job, clean(d.get("engine")) or eng
        lines_added = lines_deleted = files_changed = None
        size_t = None
        for d in size_rows:
            if normalize_branch_key(d.get("br")) != key and (not job or str(d.get("job") or "") != job):
                continue
            t = epoch(d.get("ts", d.get("t")))
            if t is None or not (lo < t <= hi):
                continue
            if size_t is None or t >= size_t:
                size_t = t
                files_changed = int(num(d.get("files"), 0) or 0)
                lines_added = int(num(d.get("insertions"), 0) or 0)
                lines_deleted = int(num(d.get("deletions"), 0) or 0)
        verdicts = []
        for cols in acc_rows:
            if accept_skipped(cols) or normalize_branch_key(cols[2] if len(cols) > 2 else "") != key:
                continue
            t = epoch(cols[0]) if cols and cols[0] else None
            if t is None or not (lo < t <= hi):
                continue
            verdicts.append((t, cols[4] if len(cols) > 4 else ""))
        first_pass = None
        if verdicts:
            verdicts.sort(key=lambda x: x[0])
            first_pass = verdicts[0][1] == "VERIFIED"
            rework = sum(1 for _t, v in verdicts if v != "VERIFIED")
        elif author_rows:
            done = [r for r in author_rows if r.get("rc") == 0]
            typed = sum(1 for r in done
                        if str(r.get("type") or "").startswith(("返工", "急修")) or r.get("legacy_rework"))
            rework = max(typed, max(0, len(done) - 1))
        else:
            rework = max(0, int(lr.get("reviews") or 0) - 1)   # 无验收也无作者记录：扣掉首轮的审验轮数
        out.append({"project": project, "branch": lr["branch"], "jobId": job,
                    "workerId": eng or resolve_author_engine({"branch": lr["branch"], "job": job}, maps),
                    "mergedAt": iso(lr["t"]), "merged_t": lr["t"], "ver": lr["ver"],
                    "linesAdded": lines_added, "linesDeleted": lines_deleted,
                    "filesChanged": files_changed, "reworkCount": rework,
                    "firstPass": first_pass, "wallSeconds": round(float(wall), 1)})
    return out


def _ux_module():
    ui_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ui")
    if ui_dir not in sys.path:
        sys.path.insert(0, ui_dir)
    try:
        import ux as _ux  # noqa: E402
        return _ux
    except Exception:
        return None


def _read_json_object(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else None
    except (OSError, ValueError, UnicodeDecodeError):
        return None


def _numeric_dim_scores(dims):
    if not isinstance(dims, dict) or not dims:
        return []
    out = []
    for item in dims.values():
        if not isinstance(item, dict):
            return []
        score = item.get("score")
        if isinstance(score, bool) or not isinstance(score, (int, float)):
            return []
        out.append(score)
    return out


def _is_finite_num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)


def _ux_dims_scores(dims):
    """校验 dimensions：每维 score/max 均为有限非布尔数值且 0 <= score <= max；不合法返回 []。"""
    if not isinstance(dims, dict) or not dims:
        return []
    out = []
    for item in dims.values():
        if not isinstance(item, dict):
            return []
        score = item.get("score")
        max_score = item.get("max")
        if not _is_finite_num(score) or not _is_finite_num(max_score):
            return []
        if max_score < 0 or score < 0 or score > max_score:
            return []
        out.append(score)
    return out


_UX_STRUCT_RE = re.compile(
    r"(读取/解析 review 失败|review 必须是 JSON 对象|v 必须为 1|stage 必须|stage 参数|"
    r"dimensions 必须是对象|缺少维度|必须是对象|的 max 必须为|的 score 必须是数值|的 score 超出范围|"
    r"必须是列表|未知 veto 码|severity 非法或缺失|缺少必答题|goal-trace:|目标未检查|trace_path 不存在|"
    r"target_digest 必须|head_sha 必须|round 必须)"
)


def _ux_eval_struct_bad(r):
    if not isinstance(r, dict):
        return True
    for reason in (r.get("reasons") or []):
        if _UX_STRUCT_RE.search(str(reason)):
            return True
    return False


def _strictly_inside_root(root_real, path):
    try:
        real = os.path.realpath(path)
        return real != root_real and os.path.commonpath([root_real, real]) == root_real
    except (OSError, ValueError, TypeError):
        return False


def _product_score_from_review(evdir, root, ux):
    """从 fulltest.tsv 证据目录里的 ux-review.json 安全读取成品分（8/11 列旧记录回退）。"""
    ev = str(evdir or "").strip()
    if not ev:
        return ""
    if not os.path.isabs(ev) and not os.path.isdir(ev):
        candidate = os.path.join(root, ev)
        if os.path.isdir(candidate):
            ev = candidate
    review_path = os.path.join(ev, "ux-review.json")
    data = _read_json_object(review_path)
    if data is None:
        return ""
    raw_vals = _ux_dims_scores(data.get("dimensions"))
    if not raw_vals or sum(raw_vals) < 0 or sum(raw_vals) > 100:
        return ""
    raw_total = data.get("total_score")
    if _is_finite_num(raw_total) and (raw_total < 0 or raw_total > 100):
        return ""
    score = None
    if ux is not None:
        try:
            r = ux.evaluate_review(review_path=review_path, root=root, stage="product",
                                   respect_bypass=False)
        except Exception:
            r = None
        if isinstance(r, dict):
            if _ux_eval_struct_bad(r):
                return ""
            vals = _ux_dims_scores(r.get("dimensions"))
            sc = r.get("total_score")
            if vals and _is_finite_num(sc) and 0 <= sc <= 100:
                score = sc
    if not _is_finite_num(score):
        vals = _ux_dims_scores(data.get("dimensions"))
        if vals and 0 <= sum(vals) <= 100:
            score = sum(vals)
        else:
            return ""
    if not _is_finite_num(score) or score < 0 or score > 100:
        return ""
    return str(score)


def _ux_summary(root):
    """只读汇总项目体验分：设计期 ux-review.json 分数 + fulltest.tsv 第 12 列成品分（旧记录回退证据目录）。
    设计目录/模块目录是软链或越界、维度分/总分越界/结构非法的一律记 design_invalid，绝不拉偏均分。"""
    out = {
        "design_modules": 0,
        "design_passed": 0,
        "design_invalid": 0,
        "design_scores": [],
        "design_avg_score": None,
        "product_score": "",
        "product_verdict": "",
    }
    try:
        root_real = os.path.realpath(os.fspath(root))
    except (TypeError, ValueError, OSError):
        root_real = os.path.realpath(str(root))
    design = os.path.join(root, ".factory", "design")
    design_bad = os.path.islink(design) or not _strictly_inside_root(root_real, design)
    try:
        modules = sorted(name for name in os.listdir(design)
                         if not name.startswith(".") and os.path.isdir(os.path.join(design, name)))
    except OSError:
        modules = []
    out["design_modules"] = len(modules)
    ux = _ux_module()
    scores = []
    passed = 0
    invalid = 1 if (design_bad and not modules) else 0
    for name in modules:
        mod_dir = os.path.join(design, name)
        if design_bad or os.path.islink(mod_dir) or not _strictly_inside_root(root_real, mod_dir):
            invalid += 1
            continue
        review_path = os.path.join(mod_dir, "ux-review.json")
        trace_path = os.path.join(mod_dir, "goal-trace.json")
        if not os.path.isfile(review_path):
            continue
        data = _read_json_object(review_path)
        if data is None:
            invalid += 1
            continue
        raw_vals = _ux_dims_scores(data.get("dimensions"))
        raw_total = data.get("total_score")
        if not raw_vals or sum(raw_vals) < 0 or sum(raw_vals) > 100:
            invalid += 1
            continue
        if _is_finite_num(raw_total) and (raw_total < 0 or raw_total > 100):
            invalid += 1
            continue
        if ux is None:
            score = sum(raw_vals)
            if score < 0 or score > 100:
                invalid += 1
                continue
            scores.append(score)
            continue
        expected = getattr(ux, "UI_DIMENSIONS", None)
        dims = data.get("dimensions")
        if isinstance(expected, dict) and expected:
            if not isinstance(dims, dict) or set(dims.keys()) != set(expected.keys()):
                invalid += 1
                continue
            if any((not isinstance(dims.get(k), dict)) or dims[k].get("max") != w
                   for k, w in expected.items()):
                invalid += 1
                continue
        r = None
        try:
            r = ux.evaluate_review(review_path=review_path, root=root, stage="design",
                                   mod_dir=mod_dir, trace_path=trace_path,
                                   respect_bypass=False)
        except Exception:
            r = None
        if not isinstance(r, dict) or _ux_eval_struct_bad(r):
            invalid += 1
            continue
        r_vals = _ux_dims_scores(r.get("dimensions"))
        score = r.get("total_score")
        if not r_vals or not _is_finite_num(score) or score < 0 or score > 100:
            invalid += 1
            continue
        scores.append(score)
        if r.get("ok"):
            passed += 1
    out["design_scores"] = scores
    out["design_passed"] = passed
    out["design_invalid"] = invalid
    sc = [s for s in scores if _is_finite_num(s)]
    out["design_avg_score"] = (sum(sc) / len(sc)) if sc else None

    # fulltest.tsv 末尾非空行
    tsv = os.path.join(root, "_tmp", "factory", "fulltest.tsv")
    try:
        with open(tsv, encoding="utf-8", errors="replace") as f:
            lines = [ln.rstrip("\n") for ln in f if ln.strip()]
    except OSError:
        lines = []
    if lines:
        cols = lines[-1].split("\t")
        prod = str(cols[11]).strip() if len(cols) >= 12 else ""
        if prod:
            out["product_score"] = prod
        else:
            evdir = str(cols[7]).strip() if len(cols) >= 8 else ""
            out["product_score"] = _product_score_from_review(evdir, root, ux)
        if out["product_score"] and len(cols) >= 5:
            out["product_verdict"] = str(cols[4]).strip()
    return out

def project_snapshot(root, t0, t1, now, tz="local", ver=""):
    """一个项目的窗口快照：只读账本，不改文件。"""
    fd = os.path.join(root, "_tmp", "factory")
    name = clean(os.path.basename(os.path.normpath(root)))
    rows_all = read_cost_rows(root)
    rows = [r for r in rows_all if (not ver or r.get("ver") == ver)]
    ends = [r for r in rows if r.get("ph") != "start"]
    inwin = [r for r in ends if t0 <= r["t"] <= t1]
    maps = author_engine_maps(root, rows)
    landed = _landed_entries(fd)
    acc_all = read_accept_rows(root)
    acc_raw = _strip_ver_filter(acc_all, ver)
    entries = first_acceptances(acc_raw, since=t0, until=t1)
    for e in entries:
        e["project"] = name
        e["root"] = root
        e["author_engine"] = resolve_author_engine(e, maps)

    rework = {}
    judge_rows = []
    for cols in acc_raw:
        if len(cols) < 5:
            continue
        t = epoch(cols[0]) if cols and cols[0] else None
        if t is None or not (t0 <= t <= t1):
            continue
        skipped = accept_skipped(cols)
        judge_rows.append({"engine": clean(cols[3]) if len(cols) > 3 else "",
                           "valid": not skipped,
                           "verdict": cols[4] if len(cols) > 4 else ""})
        if skipped:
            continue
        br = cols[2] if len(cols) > 2 else ""
        if not br:
            continue
        if cols[4] != "VERIFIED":
            rework[br] = rework.get(br, 0) + 1
    top_branch, top_count = None, 0
    for br, n in sorted(rework.items(), key=lambda kv: (-kv[1], kv[0])):
        top_branch, top_count = br, n
        break

    landed_rows = [lr for lr in landed if t0 <= lr["t"] <= t1 and (not ver or lr["ver"] == ver)]

    bypass_true = hold_resolved = 0
    bypass_by_gate, blocked_by_gate = {}, {}
    for cols in tsv_rows(os.path.join(fd, "bypass.tsv")):
        if not cols or not cols[0]:
            continue
        t = epoch(cols[0])
        if t is None or not (t0 <= t <= t1):
            continue
        gate = clean(cols[1]) if len(cols) > 1 else ""
        if gate.startswith("条件"):
            hold_resolved += 1
        else:
            bypass_true += 1
            if gate:
                bypass_by_gate[gate] = bypass_by_gate.get(gate, 0) + 1
    for cols in tsv_rows(os.path.join(fd, "blocked.tsv")):
        if not cols or not cols[0]:
            continue
        t = epoch(cols[0])
        if t is None or not (t0 <= t <= t1):
            continue
        gate = clean(cols[1]) if len(cols) > 1 else ""
        if gate:
            blocked_by_gate[gate] = blocked_by_gate.get(gate, 0) + 1

    grades = _empty_grades()
    for cols in tsv_rows(os.path.join(fd, "grades.tsv")):
        if len(cols) < 6:
            continue
        dim = cols[4].strip() if len(cols) > 4 else ""
        mark = cols[5].strip() if len(cols) > 5 else ""
        if dim not in grades or mark not in ("过", "不过"):
            continue
        t = epoch(cols[0])
        if t is not None:
            if ver and str(cols[1]).strip() != ver:
                continue
            if not (t0 <= t <= t1):
                continue
        elif ver and str(cols[1]).strip() not in ("", ver):
            continue
        grades[dim]["pass" if mark == "过" else "fail"] += 1

    weeds_open = 0
    try:
        with open(os.path.join(root, ".factory", "weeds.md"), encoding="utf-8", errors="replace") as f:
            for line in f:
                if "待拔根" in line:
                    weeds_open += 1
    except OSError:
        pass

    breaker_open = False
    try:
        with open(os.path.join(root, ".factory", "pump", "incr-breaker.json"), encoding="utf-8") as f:
            br = json.load(f)
        breaker_open = bool(isinstance(br, dict) and br.get("tripped"))
    except (OSError, ValueError, UnicodeDecodeError):
        breaker_open = False

    cache_rows = _jsonl_window(os.path.join(fd, "metrics-cache.jsonl"), t0, t1)
    incr_rows = _jsonl_window(os.path.join(fd, "metrics-incremental.jsonl"), t0, t1)
    size_rows = _jsonl_window(os.path.join(fd, "metrics-size.jsonl"), t0, t1)
    if ver:
        vmap = _job_ver_map(rows_all)
        cache_rows = _filter_rows_by_ver(cache_rows, ver, vmap)
        incr_rows = _filter_rows_by_ver(incr_rows, ver, vmap)
        size_rows = _filter_rows_by_ver(size_rows, ver, vmap)

    versions = set()
    for r in rows_all:
        if r.get("ver"):
            versions.add(r["ver"])
    for cols in acc_all:
        if len(cols) > 1 and str(cols[1]).strip():
            versions.add(clean(cols[1]))
    for lr in landed:
        if lr["ver"]:
            versions.add(lr["ver"])

    _mark_legacy_rework(rows, landed)
    size_all = _jsonl_window(os.path.join(fd, "metrics-size.jsonl"), 0.0, float("inf"))
    deliveries = _deliveries(name, rows, jsonl_rows(os.path.join(fd, "tally.jsonl")), size_all,
                             acc_raw, landed, landed_rows, maps)

    return {
        "name": name, "project": name, "root": root,
        "rows": rows, "costs": inwin, "accepts": acc_raw,
        "accept_entries": entries, "author_map": maps,
        "judge_rows": judge_rows,
        "landed": len(landed_rows), "landed_rows": landed_rows, "landed_all": landed,
        "deliveries": deliveries,
        "bypass": bypass_true, "bypass_true": bypass_true, "hold_resolved": hold_resolved,
        "bypass_by_gate": bypass_by_gate, "blocked_by_gate": blocked_by_gate,
        "handoff_gaps": handoff_gaps(rows, t0, t1),
        "rework": rework, "top_rework_branch": top_branch, "top_rework_count": top_count,
        "weeds_open": weeds_open, "grades": grades, "breaker_open": breaker_open,
        "cache_rows": cache_rows,
        "incr_rows": incr_rows,
        "diff_size_rows": size_rows,
        "diff_size": _diff_size_summary(size_rows, project=root),
        "versions_seen": sorted(versions, key=_version_key),
        "ux": _ux_summary(root),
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
    for n in _cooldown_engines():
        names.add(clean(n))
    names.discard("")
    return sorted(names)


def _cooldown_engines():
    """cooldown/ 里的工人名：recovered.log、隐藏文件、.tmp/.log、*.solo-trial、*.free-streak 和软链接都不算（和 quota.cooldown_engines 同一口径）。"""
    if quota_mod is not None:
        return quota_mod.cooldown_engines()
    d = os.path.join(fac_home(), "cooldown")
    try:
        names = os.listdir(d)
    except OSError:
        return []
    out = []
    for n in sorted(names):
        if (n == "recovered.log" or n.startswith(".") or ".tmp" in n or n.endswith(".log")
                or n.endswith(".solo-trial") or n.endswith(".free-streak")):
            continue
        p = os.path.join(d, n)
        if os.path.isfile(p) and not os.path.islink(p):
            out.append(n)
    return out


def _enabled_engine_set():
    """当前启用的工人名：FAC_ENGINES（环境或本机 config）优先；没配时看本机 engines 目录；都没有时不当停用。"""
    import shutil
    explicit = False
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
        explicit = True
        # 显式写 none（大小写无关）就是一家工人都不启用：不把 "none" 当引擎名，也不回退去扫目录
        # （扫描会把本机装过的都算启用，和“全停”正好相反）。混着写时只认真名字，其余照旧。
        real = sorted({x for x in val.replace(",", " ").split() if x and x.lower() != "none"})
        return real if real else set(), explicit
    names = set()
    for d, need_cmd in ((os.path.join(fac_home(), "engines"), False), (os.path.join(HERE, "engines"), True)):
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
    return sorted(names), explicit


def _engine_script_present(name):
    if not name:
        return False
    for d in (os.path.join(fac_home(), "engines"), os.path.join(HERE, "engines")):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return True
    return False


def _analyze_core(roots, now, t0, t1, tz="local", ver="", pricing=None):
    """一份窗口/版本快照的核心聚合：项目、总览、引擎、项目行、效率、质量闭环。"""
    tz = normalize_tz(tz) or "local"
    if pricing is None:
        pricing = read_pricing()
    ps = [project_snapshot(r, t0, t1, now, tz=tz, ver=ver) for r in roots]

    all_costs = [r for p in ps for r in p["costs"]]
    total = len(all_costs)
    done = sum(1 for r in all_costs if r.get("rc") == 0)
    buckets = dict((k, 0) for k in FAIL_KINDS)
    waste_kind = dict((k, 0.0) for k in FAIL_KINDS)
    author_s = judge_s = 0.0
    for r in all_costs:
        fk = r.get("fail_kind") or ""
        if fk in buckets:
            buckets[fk] += 1
        wall = r.get("wall_s") or 0.0
        if r.get("role") == "作者":
            author_s += wall
        elif r.get("role") in JUDGE_ROLES:
            judge_s += wall
        if r.get("rc") != 0 and fk in waste_kind:
            waste_kind[fk] += wall
    merged = sum(p["landed"] for p in ps)
    bypass_true = sum(p["bypass_true"] for p in ps)
    hold_resolved = sum(p["hold_resolved"] for p in ps)
    first_entries = [e for p in ps for e in p["accept_entries"]]
    fp = dict(first_pass_stats(first_entries, entries=True))
    fp["rework_rounds"] = sum(sum(p["rework"].values()) for p in ps)
    walls = [r.get("wall_s") for r in all_costs]
    gaps = [g for p in ps for g in p["handoff_gaps"]]
    wall_stat = stat_block(walls)
    handoff_stat = stat_block(gaps)
    waste_external = sum(waste_kind[k] for k in EXTERNAL_KINDS)
    waste_quality = sum(waste_kind[k] for k in QUALITY_KINDS)
    waste_total = waste_external + waste_quality
    overview = {
        "total": total, "total_dispatch": total,
        "done": done, "completion_rate": pct(done, total), "rate": pct(done, total),
        "failed": sum(buckets.values()),
        "fail_kind": buckets, "fail_kinds": buckets, "fail_kind_buckets": buckets,
        "merged": merged, "bypass": bypass_true,
        "bypass_true": bypass_true, "hold_resolved": hold_resolved,
        "waste_wall_s": {
            "total": _clean_num(waste_total, 1),
            "external": _clean_num(waste_external, 1),
            "quality": _clean_num(waste_quality, 1),
            "by_kind": {k: _clean_num(waste_kind[k], 1) for k in FAIL_KINDS},
        },
        "first_pass": fp,
        "wall": wall_stat, "handoff": handoff_stat,
        "avg_wall_s": wall_stat["avg_s"], "median_wall_s": wall_stat["median_s"],
        "avg_handoff_s": handoff_stat["avg_s"], "median_handoff_s": handoff_stat["median_s"],
        "review_ratio": round(judge_s / author_s, 2) if author_s > 0 else None,
    }

    merged_by_engine = {}
    for p in ps:
        for lr in p["landed_rows"]:
            eng = resolve_author_engine({"branch": lr.get("branch"), "job": ""}, p["author_map"])
            lr["author_engine"] = eng
            if eng:
                merged_by_engine[eng] = merged_by_engine.get(eng, 0) + 1

    names = _engine_names(ps, None, now)
    # 动态健康分与并发：软导入，模块缺失、关开关或算不出来时退回静态上限
    hs_mod = None
    hs_rows = {}
    placing_mod = None
    places_mod = None
    try:
        import health_score as hs_mod  # noqa: F401
    except Exception:
        hs_mod = None
    try:
        import placing as placing_mod  # noqa: F401
    except Exception:
        placing_mod = None
    try:
        import places as places_mod  # noqa: F401
    except Exception:
        places_mod = None
    if hs_mod is not None:
        try:
            hs_root = ps[0]["root"] if len(ps) == 1 else None
            hs_rows = hs_mod.report(root=hs_root, engines=names, now=now) or {}
        except Exception:
            hs_rows = {}
    hs_on = bool(hs_mod is not None and getattr(hs_mod, "enabled", lambda: True)())
    enabled_names, explicit_enabled = _enabled_engine_set()
    home_engines_present = False
    try:
        home_engines_present = any(os.path.isfile(os.path.join(fac_home(), "engines", n)) and
                                   os.access(os.path.join(fac_home(), "engines", n), os.X_OK)
                                   for n in os.listdir(os.path.join(fac_home(), "engines")))
    except OSError:
        pass

    all_cache_rows = [d for p in ps for d in p["cache_rows"]]
    all_incr_rows = [d for p in ps for d in p["incr_rows"]]
    breakers_open = sorted(p["name"] for p in ps if p.get("breaker_open"))
    cache_block = _cache_summary(all_cache_rows, pricing, True)
    incr_block = _incr_summary(all_incr_rows, breakers_open)
    size_items = [item for p in ps for item in _diff_size_items(p["diff_size_rows"], project=p["root"])]
    dedup_size_items = _dedup_diff_size_items(size_items)
    diff_size_block = _diff_size_summary_items(size_items)
    reminders = []
    if diff_size_block["oversized_n"] > 0:
        overs = [x for x in dedup_size_items if x[4]]
        heavy = max(overs, key=lambda x: (x[3], x[2], x[0]))
        reminders.append("实改体量超标 {} 件，最重件 {}（{} 文件 / {} 行）；巨石任务推高返工，先用 fac split --graph 拆小".format(
            diff_size_block["oversized_n"], str(heavy[1].get("job") or ""), heavy[2], heavy[3]))

    all_judge = [j for p in ps for j in p["judge_rows"]]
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
        ekind = dict((k, 0) for k in KIND_BUCKETS)   # 5 维工种完成件数：只看窗口内的成功收工行
        for r in erows:
            if r.get("rc") != 0:
                continue
            kind = _kind_of(r)
            if kind:
                ekind[kind] += 1
        cool = cooldown_info(eng, now)
        cool_text = format_cooldown(cool["until"], cool["reason"], now, tz) if cool else ""
        wstat = stat_block([r.get("wall_s") for r in erows])
        hrow = hs_rows.get(eng) if isinstance(hs_rows, dict) else None
        if not isinstance(hrow, dict):
            hrow = {}
        static_cap = None
        if placing_mod is not None:
            try:
                static_cap = placing_mod.static_cap_limit(eng)
            except Exception:
                static_cap = None
        if static_cap is None:
            static_cap = hrow.get("base_cap")
        effective_cap = hrow.get("effective_cap") if hs_on else static_cap
        if effective_cap is None:
            effective_cap = static_cap
        throttled = bool(hs_on and hrow.get("throttled"))
        family = ""
        if places_mod is not None:
            try:
                family = places_mod.family(eng) or ""
            except Exception:
                family = ""
        if not family:
            family = hrow.get("family") or eng
        disabled = (eng not in enabled_names) if explicit_enabled else (home_engines_present and not _engine_script_present(eng))
        if disabled:
            status = "disabled"
        elif cool:
            status = "cooling"
        elif throttled:
            status = "throttled"
        else:
            status = "active"
        jrows = [j for j in all_judge if j.get("engine") == eng]
        jvalid = sum(1 for j in jrows if j.get("valid"))
        judge_valid = {"n": len(jrows), "valid": jvalid,
                       "pct": round(100.0 * jvalid / len(jrows), 1) if jrows else None}
        ecache = _cache_summary([d for d in all_cache_rows if str(d.get("engine") or "") == eng], pricing, False)
        engine_rows.append({
            "engine": eng, "name": eng,
            "family": family, "status": status,
            "health_score": hrow.get("score") if hrow else None,
            "static_cap": static_cap, "effective_cap": effective_cap,
            "throttled": throttled,
            "total": len(erows), "done": edone, "by_kind": ekind,
            "rate": pct(edone, len(erows)), "success_rate": pct(edone, len(erows)),
            "merged": merged_by_engine.get(eng, 0),
            "quota": eb["quota"], "engine_fault": eb["engine_fault"], "timeout": eb[TIMEOUT_KIND],
            "stopped": eb["stopped"], "env": eb["env"], "worker": eb["worker"],
            "fail_kinds": eb, "fail_kind": eb,
            "median_s": wstat["median_s"], "med_s": wstat["median_s"],
            "avg_s": wstat["avg_s"],
            "first_pass": efp, "judge_valid": judge_valid,
            "cache_hit_pct": ecache.get("hit_pct_weighted"),
            "avg_net_input": ecache.get("avg_net_input"),
            "est_cost_usd_avg": ecache.get("est_cost_usd_avg"),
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
            "merged": p["landed"], "bypass": p["bypass_true"],
            "bypass_true": p["bypass_true"], "hold_resolved": p["hold_resolved"],
            "breaker_open": bool(p.get("breaker_open")),
            "weeds_open": int(p.get("weeds_open") or 0),
            "first_pass": fp_p,
            "top_rework_branch": p["top_rework_branch"],
            "top_rework_count": p["top_rework_count"],
            "top_rework": ({"branch": p["top_rework_branch"], "count": p["top_rework_count"]}
                           if p["top_rework_branch"] else None),
            "diff_size": p.get("diff_size") or _diff_size_summary([]),
        })

    # 质量闭环：Top 5 返工分支、按闸名统计拦闸/真绕闸、待拔根、三档打分
    top_rework = []
    blocked_total, bypass_total = {}, {}
    grades = _empty_grades()
    weeds_open = 0
    for p in ps:
        weeds_open += int(p.get("weeds_open") or 0)
        for gate, n in (p.get("blocked_by_gate") or {}).items():
            blocked_total[gate] = blocked_total.get(gate, 0) + n
        for gate, n in (p.get("bypass_by_gate") or {}).items():
            bypass_total[gate] = bypass_total.get(gate, 0) + n
        for dim in GRADE_DIMS:
            g = (p.get("grades") or {}).get(dim) or {}
            grades[dim]["pass"] += int(g.get("pass") or 0)
            grades[dim]["fail"] += int(g.get("fail") or 0)
        for br, rounds in (p.get("rework") or {}).items():
            eng = resolve_author_engine({"branch": br, "job": ""}, p["author_map"])
            top_rework.append({"project": p["name"], "branch": br, "rounds": int(rounds),
                               "author_engine": eng})
    top_rework.sort(key=lambda x: (-x["rounds"], x["project"], x["branch"]))
    quality_loop = {
        "top_rework": top_rework[:5],
        "blocked_by_gate": [{"gate": g, "count": n} for g, n in sorted(blocked_total.items(), key=lambda kv: (-kv[1], kv[0]))],
        "bypass_by_gate": [{"gate": g, "count": n} for g, n in sorted(bypass_total.items(), key=lambda kv: (-kv[1], kv[0]))],
        "weeds_open": weeds_open,
        "grades": grades,
    }
    ux_scores = []
    ux_design_modules = 0
    ux_design_passed = 0
    ux_design_invalid = 0
    ux_product_score = ""
    ux_product_verdict = ""
    for p in ps:
        u = p.get("ux") or {}
        ux_design_modules += int(u.get("design_modules") or 0)
        ux_design_passed += int(u.get("design_passed") or 0)
        ux_design_invalid += int(u.get("design_invalid") or 0)
        for s in (u.get("design_scores") or []):
            if isinstance(s, (int, float)):
                ux_scores.append(s)
        if not ux_product_score and u.get("product_score"):
            ux_product_score = u.get("product_score")
        if not ux_product_verdict and u.get("product_verdict"):
            ux_product_verdict = u.get("product_verdict")
    ux_agg = {
        "design_modules": ux_design_modules,
        "design_passed": ux_design_passed,
        "design_invalid": ux_design_invalid,
        "design_avg_score": (sum(ux_scores) / len(ux_scores)) if ux_scores else None,
        "product_score": ux_product_score,
        "product_verdict": ux_product_verdict,
    }
    versions = sorted({v for p in ps for v in (p.get("versions_seen") or []) if v}, key=_version_key)
    # 逐笔交付明细：几个项目的合起来按合入时间倒序（新的在上）；merged_t 只用来排序，不往外输出
    deliveries = []
    for p in ps:
        for d in p.get("deliveries") or []:
            item = dict(d)
            item.pop("merged_t", None)
            deliveries.append((d.get("merged_t") or 0.0, item))
    deliveries.sort(key=lambda x: -x[0])
    return {
        "projects_data": ps, "overview": overview,
        "engines": engine_rows, "projects": project_rows,
        "deliveries": [x[1] for x in deliveries],
        "cache_rows": all_cache_rows, "incr_rows": all_incr_rows,
        "efficiency": {"cache": cache_block, "incremental": incr_block},
        "diff_size": diff_size_block, "reminders": reminders,
        "quality_loop": quality_loop, "versions": versions,
        "quality": {"ux": ux_agg},
        "first_entries": first_entries,
    }


def _core_metrics(core):
    ov = core.get("overview") or {}
    eff = core.get("efficiency") or {}
    wall = ov.get("wall") or {}
    waste = ov.get("waste_wall_s") or {}
    wall_sum = num(wall.get("sum_s"), None)
    waste_total = num(waste.get("total"), None)
    waste_pct = round(100.0 * waste_total / wall_sum, 1) if wall_sum and waste_total is not None else None
    fp = ov.get("first_pass") or {}
    cache = eff.get("cache") or {}
    incr = eff.get("incremental") or {}
    return {
        "total": ov.get("total"), "done": ov.get("done"), "merged": ov.get("merged"),
        "first_pass_pct": fp.get("pct"), "median_wall_s": wall.get("median_s"),
        "waste_pct": waste_pct, "cache_hit_pct": cache.get("hit_pct_weighted"),
        "escaped_pct": incr.get("escaped_pct"), "escaped_n": incr.get("escaped_n"),
        "ci_incr": incr.get("ci_incr"), "ci_saved_s": incr.get("ci_saved_s"),
    }


def _summary_block(core, label=""):
    m = _core_metrics(core)
    out = {"label": label}
    out.update(m)
    out["overview"] = core.get("overview")
    out["efficiency"] = core.get("efficiency")
    return out


def _compare_verdict(base, target):
    b_done = num(base.get("done"), 0) or 0
    t_done = num(target.get("done"), 0) or 0
    if b_done < 5 or t_done < 5:
        return "样本不足", ["有效完成件数不足 5（基线 {} / 目标 {}）".format(int(b_done), int(t_done))]
    degrade = []
    bfp, tfp = base.get("first_pass_pct"), target.get("first_pass_pct")
    if bfp is not None and tfp is not None and (bfp - tfp) > 5.0:
        degrade.append("单件一次通过率下降 {:.1f} 个百分点（>5）".format(bfp - tfp))
    bw, tw = base.get("median_wall_s"), target.get("median_wall_s")
    if bw is not None and tw is not None and bw > 0 and (tw - bw) / bw > 0.10:
        degrade.append("单件中位耗时上升 {:.1f}%（>10%）".format(100.0 * (tw - bw) / bw))
    te = target.get("escaped_pct")
    ten = num(target.get("escaped_n"), 0) or 0
    tci = target.get("ci_incr")
    if te is not None and te > 5.0:
        degrade.append("全量兜底漏检率 {:.1f}%（>5%）".format(te))
    elif ten > 0 and (tci is None or num(tci, 0) == 0):
        degrade.append("全量兜底漏检 {} 次且没有增量样本（漏检率 >5%）".format(int(ten)))
    bwp, twp = base.get("waste_pct"), target.get("waste_pct")
    if bwp is not None and twp is not None and (twp - bwp) > 5.0:
        degrade.append("失败浪费工时占比上升 {:.1f} 个百分点（>5）".format(twp - bwp))
    if degrade:
        return "发现退化", degrade
    positives = []
    bm, tm = num(base.get("merged"), 0) or 0, num(target.get("merged"), 0) or 0
    if tm > bm:
        positives.append("合并吞吐上升（{}→{}）".format(int(bm), int(tm)))
    if bw is not None and tw is not None and bw > 0 and (bw - tw) / bw >= 0.05:
        positives.append("单件中位耗时下降 {:.1f}%（≥5%）".format(100.0 * (bw - tw) / bw))
    if bfp is not None and tfp is not None and tfp >= bfp:
        positives.append("一次通过率持平或上升")
    if bwp is not None and twp is not None and twp < bwp:
        positives.append("失败浪费占比下降")
    bc, tc = base.get("cache_hit_pct"), target.get("cache_hit_pct")
    bs, ts = base.get("ci_saved_s"), target.get("ci_saved_s")
    if (bc is not None and tc is not None and tc > bc) or (bs is not None and ts is not None and ts > bs):
        positives.append("缓存命中率或增量省时上升")
    if len(positives) >= 2:
        return "净提效", positives
    return "基本持平", positives or ["未达到净提效（少于两条正向改善）且未触发退化阈值"]


def _compare_block(base_core, target_core, base_label, target_label, mode):
    base = _summary_block(base_core, base_label)
    target = _summary_block(target_core, target_label)
    verdict, reasons = _compare_verdict(base, target)
    delta = {}
    for key in ("total", "done", "merged", "first_pass_pct", "median_wall_s", "waste_pct",
                "cache_hit_pct", "escaped_pct", "ci_saved_s"):
        b, t = base.get(key), target.get(key)
        if b is None or t is None:
            delta[key] = None
        elif isinstance(b, (int, float)) and isinstance(t, (int, float)):
            d = t - b
            delta[key] = _signed(d, 1) if key in ("first_pass_pct", "waste_pct", "cache_hit_pct", "escaped_pct") else _signed(d, 1)
        else:
            delta[key] = None
    rows = []
    for key, label in (("merged", "合并吞吐"), ("first_pass_pct", "一次通过率"),
                       ("median_wall_s", "单件中位耗时"), ("waste_pct", "失败浪费占比"),
                       ("cache_hit_pct", "缓存命中率"), ("ci_saved_s", "增量省时"),
                       ("escaped_pct", "全量兜底漏检率")):
        rows.append({"metric": key, "label": label, "baseline": base.get(key),
                     "target": target.get(key), "delta": delta.get(key)})
    return {
        "mode": mode, "baseline_label": base_label, "target_label": target_label,
        "baseline": base, "target": target,
        "baseline_summary": base, "target_summary": target,
        "delta": delta, "table": rows, "metrics": rows, "delta_table": rows,
        "verdict": verdict, "conclusion": verdict, "reasons": reasons,
    }


def _series_block(ps, now, t0, t1, days, tz="local"):
    granularity = "hour" if float(days) <= 2 else "day"
    gran = 3600.0 if granularity == "hour" else 86400.0
    times = []
    for p in ps:
        times.extend(r["t"] for r in p["costs"])
        times.extend(e["t"] for e in p["accept_entries"] if e.get("t") is not None)
        times.extend(l["t"] for l in p["landed_rows"])
    if t0 > 0:
        start = math.floor(t0 / gran) * gran
    else:
        start = math.floor(min(times) / gran) * gran if times else math.floor(now / gran) * gran
    end = math.floor((now + 1.0) / gran) * gran
    if end < start:
        end = start
    n = int((end - start) // gran) + 1
    if n > 4000:
        n = 4000
        start = end - (n - 1) * gran
    buckets = []
    for i in range(n):
        buckets.append({"t0": int(start + i * gran), "done": 0, "fail_ext": 0, "fail_work": 0,
                        "merged": 0, "conc": 0, "first_pass_pct": None})
    fp_counts = [[0, 0] for _ in range(n)]
    intervals = []

    def idx_of(t):
        if t is None:
            return None
        i = int((float(t) - start) // gran)
        return i if 0 <= i < n else None

    for p in ps:
        for r in p["costs"]:
            i = idx_of(r["t"])
            if i is None:
                continue
            if r.get("rc") == 0:
                buckets[i]["done"] += 1
            else:
                fk = r.get("fail_kind") or ""
                if fk in EXTERNAL_KINDS:
                    buckets[i]["fail_ext"] += 1
                elif fk in QUALITY_KINDS:
                    buckets[i]["fail_work"] += 1
            wall = r.get("wall_s") or 0.0
            if wall > 0:
                intervals.append((r["t"] - wall, r["t"]))
        for l in p["landed_rows"]:
            i = idx_of(l["t"])
            if i is not None:
                buckets[i]["merged"] += 1
        for e in p["accept_entries"]:
            i = idx_of(e.get("t"))
            if i is None:
                continue
            fp_counts[i][1] += 1
            if e.get("verdict") == "VERIFIED":
                fp_counts[i][0] += 1
    for i in range(n):
        passed, total = fp_counts[i]
        if total:
            buckets[i]["first_pass_pct"] = round(100.0 * passed / total, 1)
    # 并发：优先取 dispatch/metrics.jsonl 的小时态，再按 cost.jsonl 的 wall_s 区间推算
    samples = {}
    for row in jsonl_rows(os.path.join(fac_home(), "dispatch", "metrics.jsonl")):
        if row.get("error"):
            continue
        t = epoch(row.get("t"))
        if t is None:
            t = num(row.get("to"), None)
        i = idx_of(t)
        if i is None:
            continue
        val = num(row.get("conc"), None)
        if val is None:
            projs = row.get("projects")
            if isinstance(projs, dict):
                val = sum(num(v.get("running"), 0) or 0 for v in projs.values() if isinstance(v, dict))
        if val is not None:
            samples.setdefault(i, []).append(val)
    for i, b in enumerate(buckets):
        if i in samples:
            b["conc"] = int(round(max(samples[i])))
            continue
        b0 = float(b["t0"])
        b1 = b0 + gran
        events = []
        for a, e in intervals:
            aa, ee = max(a, b0), min(e, b1)
            if aa < ee:
                events.append((aa, 1))
                events.append((ee, -1))
        cur = best = 0
        for _t, d in sorted(events, key=lambda x: (x[0], -x[1])):
            cur += d
            if cur > best:
                best = cur
        b["conc"] = int(best)
    return {"granularity": granularity, "buckets": buckets}


def _range_window(from_ts, to_ts):
    """自定义起止窗口：两个一起给、都有、from < to、跨度不超过 MAX_RANGE_DAYS；认不出就抛 ValueError。没给返回 None。"""
    if from_ts is None and to_ts is None:
        return None
    if from_ts is None or to_ts is None:
        raise ValueError("from_ts 和 to_ts 要一起给：只给一头，窗口的另一头不知道")
    a, b = epoch(from_ts), epoch(to_ts)
    if a is None or b is None:
        raise ValueError("认不出 from_ts / to_ts：写 ISO-8601（2026-01-02T03:04:05）或 epoch 秒")
    if a >= b:
        raise ValueError("from_ts 要早于 to_ts：现在 from_ts={}、to_ts={}".format(iso(a), iso(b)))
    if b - a > MAX_RANGE_DAYS * DAY_S:
        raise ValueError("窗口跨度超过 {:g} 天：现在 {:g} 天".format(MAX_RANGE_DAYS, (b - a) / DAY_S))
    return a, b


def snapshot(roots, now=None, days=7.0, project=None, period=None, ver=None, tz="local", compare=None,
             from_ts=None, to_ts=None):
    """统一复盘快照：fac report --json 与 board 数据 API 共用这一份（schema: 2，向后兼容）。
    from_ts / to_ts 给自定义起止窗口（ISO-8601 或 epoch 秒）；不给时照旧看 days / period / ver。"""
    now = time.time() if now is None else float(now)
    window = _range_window(from_ts, to_ts)
    try:
        days = float(days)
    except (TypeError, ValueError):
        days = 7.0
    if days <= 0 or not math.isfinite(days):
        days = 7.0
    tz_norm = normalize_tz(tz)
    if tz_norm is None:
        tz_norm = "local"
    if ver is not None:
        ver = clean(ver)
    if ver and str(compare or "").strip() == "prev":
        raise ValueError("--ver 不能和 --compare prev 一起写：要看版本间对比请改用 --compare <vA>..<vB>")
    mode = "ver" if ver else ("period" if period else "days")
    t1 = now + 1.0
    t0 = 0.0 if mode == "ver" else now - days * DAY_S
    if window:
        t0, t1 = window
        if not ver:
            mode = "range"
        days = (t1 - t0) / DAY_S   # delta 和曲线照这个窗口的等长做，不再用 days 参数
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
    pricing = read_pricing()
    core = _analyze_core(clean_roots, now, t0, t1, tz=tz_norm, ver=ver or "", pricing=pricing)
    ov = core["overview"]

    # delta：相对上一等长窗口
    delta = {"baseline_label": "", "merged": None, "first_pass_pct": None,
             "median_wall_s": None, "waste_pct": None, "cache_hit_pct": None}
    prev_core = None
    if mode != "ver":
        span = days * DAY_S
        prev_core = _analyze_core(clean_roots, now, t0 - span, t0, tz=tz_norm, ver=ver or "", pricing=pricing)
        base_m = _core_metrics(prev_core)
        cur_m = _core_metrics(core)
        delta = {"baseline_label": "前 {:g} 天".format(days)}
        for key in ("merged", "first_pass_pct", "median_wall_s", "waste_pct", "cache_hit_pct"):
            b, t = base_m.get(key), cur_m.get(key)
            delta[key] = _signed(t - b, 1) if (b is not None and t is not None) else None

    compare_block = None
    if compare:
        if compare == "prev":
            if prev_core is None:
                prev_core = _analyze_core(clean_roots, now, t0 - days * DAY_S, t0, tz=tz_norm, ver=ver or "", pricing=pricing)
            compare_block = _compare_block(prev_core, core, "前 {:g} 天".format(days), "本窗口", "prev")
        elif ".." in str(compare):
            va, vb = [x.strip() for x in str(compare).split("..", 1)]
            base_core = _analyze_core(clean_roots, now, 0.0, t1, tz=tz_norm, ver=va, pricing=pricing)
            tgt_core = _analyze_core(clean_roots, now, 0.0, t1, tz=tz_norm, ver=vb, pricing=pricing)
            compare_block = _compare_block(base_core, tgt_core, va, vb, "versions")

    series = _series_block(core["projects_data"], t1 if window else now, t0, t1, days, tz_norm)
    return {
        "schema": 2,
        "days": days, "from": iso(t0) if t0 > 0 else "", "to": iso(t1 if window else now), "now": now,
        "scope": {"mode": mode, "days": days, "ver": ver or "", "tz": tz_label(tz_norm, now)},
        "project_names": [p["name"] for p in core["projects"]],
        "projects": core["projects"], "by_project": core["projects"],
        "engines": core["engines"], "by_engine": core["engines"],
        "deliveries": core["deliveries"],
        "overview": ov,
        "delta": delta,
        "series": series,
        "efficiency": core["efficiency"],
        "diff_size": core["diff_size"],
        "reminders": core.get("reminders") or [],
        "quality_loop": core["quality_loop"],
        "quality": core.get("quality") or {"ux": {}},
        "versions": core["versions"],
        "compare": compare_block,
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


def _ux_field(obj):
    if not isinstance(obj, dict):
        return {}
    for key in ("quality", "quality_loop"):
        blk = obj.get(key)
        if isinstance(blk, dict) and isinstance(blk.get("ux"), dict):
            ux = blk.get("ux") or {}
            if ux:
                return ux
    return {}


def _ux_text_line(ux):
    if not isinstance(ux, dict) or not ux:
        return ""
    try:
        dm = int(ux.get("design_modules") or 0)
        dp = int(ux.get("design_passed") or 0)
        di = int(ux.get("design_invalid") or 0)
    except (TypeError, ValueError):
        dm = dp = di = 0
    prod = str(ux.get("product_score") or "").strip()
    if dm <= 0 and not prod:
        return ""
    avg = ux.get("design_avg_score")
    avg_txt = ("%.1f" % float(avg)) if _is_finite_num(avg) else "—"
    verdict = str(ux.get("product_verdict") or "").strip()
    line = "体验分：设计均分 {}，设计通过 {}/{}，异常 {} 个".format(avg_txt, dp, dm, di)
    if prod:
        line += "；成品体验分 {}".format(prod)
        if verdict:
            line += "（{}）".format(verdict)
    elif verdict:
        line += "；成品结论 {}".format(verdict)
    return line


def render_text(rep):
    ov = rep.get("overview") or {}
    sc = rep.get("scope") or {}
    lines = []
    names = "、".join(rep.get("project_names") or []) or "（没有项目）"
    tz = sc.get("tz") or "UTC"
    scope_txt = "版本 {}".format(sc.get("ver")) if sc.get("mode") == "ver" else "最近 {:g} 天".format(rep.get("days") or 0)
    lines.append("{}：{}（{} 起，到 {}），时区：{}，项目：{}".format(
        _section("复盘"), scope_txt, rep.get("from") or "", rep.get("to") or "", tz, names))
    lines.append("{}".format(_section("总览")))
    if ov.get("total"):
        lines.append("总派工：{} 件（只计收工行）；有效完成：{} 件（{}）".format(
            ov.get("total"), ov.get("done"),
            "—" if ov.get("completion_rate") is None else "{:.1f}%".format(ov.get("completion_rate"))))
        fk = ov.get("fail_kinds") or {}
        lines.append("失败分桶：限流 {}、引擎故障 {}、超时 {}、被停 {}、环境 {}、工人 {}".format(
            fk.get("quota", 0), fk.get("engine_fault", 0), fk.get(TIMEOUT_KIND, 0),
            fk.get("stopped", 0), fk.get("env", 0), fk.get("worker", 0)))
        lines.append("合并：{} 件；真绕闸：{} 次；条件兑现：{} 次".format(
            ov.get("merged", 0), ov.get("bypass_true", ov.get("bypass", 0)), ov.get("hold_resolved", 0)))
        fp = ov.get("first_pass") or {}
        if fp.get("n"):
            lines.append("单件验收一次过：{}%（{} 件里 {} 件；返工轮次 {}；已剔除环境失败/没结论）".format(
                fp.get("pct"), fp.get("n"), fp.get("passed"), fp.get("rework_rounds", 0)))
        else:
            lines.append("单件验收一次过：暂无有效样本（已剔除环境失败/没结论）")
        wall = ov.get("wall") or {}
        ho = ov.get("handoff") or {}
        lines.append("单件耗时：平均 {}，中位 {}，P80 {}（{} 件）；交接耗时：平均 {}，中位 {}，P80 {}（{} 次）".format(
            fmt_sec(wall.get("avg_s")), fmt_sec(wall.get("median_s")), fmt_sec(wall.get("p80_s")), wall.get("n", 0),
            fmt_sec(ho.get("avg_s")), fmt_sec(ho.get("median_s")), fmt_sec(ho.get("p80_s")), ho.get("n", 0)))
        waste = ov.get("waste_wall_s") or {}
        lines.append("失败浪费工时：{} 秒（外部不可控 {} 秒，质量/超时 {} 秒）；审验工时比：{}".format(
            waste.get("total", 0), waste.get("external", 0), waste.get("quality", 0),
            "—" if ov.get("review_ratio") is None else "{:.2f}".format(ov.get("review_ratio"))))
    else:
        lines.append("这一段还没有收工记录。")
    lines.append(_diff_size_text(rep.get("diff_size")))
    ux_line = _ux_text_line(_ux_field(rep))
    if ux_line:
        lines.append(ux_line)
    for r in rep.get("reminders") or []:
        lines.append("提醒：{}".format(clean(str(r))))
    cmp_blk = rep.get("compare")
    if isinstance(cmp_blk, dict):
        lines.append("{}".format(_section("对比")))
        lines.append("对比结论：{}（基线 {}，目标 {}）".format(
            cmp_blk.get("verdict") or "—", cmp_blk.get("baseline_label") or "—", cmp_blk.get("target_label") or "—"))
        for r in cmp_blk.get("metrics") or []:
            lines.append("  {}：{} → {}（{}）".format(r.get("label") or r.get("metric"), r.get("baseline"),
                                                     r.get("target"), r.get("delta")))
    lines.append("{}".format(_section("按引擎")))
    erows = []
    for e in rep.get("engines") or []:
        fp = e.get("first_pass") or {}
        jv = e.get("judge_valid") or {}
        erows.append([e.get("engine") or "", str(e.get("total", 0)),
                      "—" if e.get("rate") is None else "{:.1f}%".format(e.get("rate")),
                      str(e.get("quota", 0)), str(e.get("engine_fault", 0)), str(e.get(TIMEOUT_KIND, 0)),
                      fmt_sec(e.get("median_s")),
                      "—" if not fp.get("n") else "{:.1f}%（{}/{}）".format(fp.get("pct"), fp.get("passed"), fp.get("n")),
                      "—" if not jv.get("n") else "{:.1f}%".format(jv.get("pct")),
                      e.get("status") or "active",
                      e.get("cooldown_text") or "—"])
    if erows:
        lines.append(_table(["引擎", "件数", "跑成率", "限流", "故障", "超时", "中位耗时", "验收一次过",
                             "审验有效", "状态", "冷却"], erows))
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
                      str(p.get("bypass_true", p.get("bypass", 0))),
                      str(p.get("hold_resolved", 0)),
                      "—" if not fp.get("n") else "{:.1f}%（{}/{}）".format(fp.get("pct"), fp.get("passed"), fp.get("n")),
                      p.get("top_rework_branch") or "—"])
    if prows:
        lines.append(_table(["项目", "派工", "完成率", "合并", "真绕闸", "条件兑现", "验收一次过", "返工最多分支"], prows))
    else:
        lines.append("没有项目记录。")
    return "\n".join(lines)


def _md_esc(value):
    if value is None:
        return "—"
    return (clean(str(value)).replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;"))


def _md_cell(value):
    if value is None:
        return "—"
    return _md_esc(value).replace("|", "／")


def _md_sec(value):
    if value is None:
        return "—"
    try:
        return fmt_sec(float(value))
    except (TypeError, ValueError):
        return "—"


def render_markdown(snap):
    """把统一快照渲染成干净的 Markdown 复盘（纯函数：只看 snap，不读环境、不写文件）。"""
    snap = snap if isinstance(snap, dict) else {}
    ov = snap.get("overview") or {}
    sc = snap.get("scope") or {}
    tz = sc.get("tz") or "UTC"
    days = snap.get("days") or 0
    mode = sc.get("mode") or "days"
    scope_txt = "版本 {}".format(sc.get("ver")) if mode == "ver" else "最近 {:g} 天".format(days)
    if mode == "period":
        scope_txt = "周期复盘（{:g} 天）".format(days)
    names = _md_esc("、".join(snap.get("project_names") or []) or "（没有项目）")
    fp = ov.get("first_pass") or {}
    wall = ov.get("wall") or {}
    ho = ov.get("handoff") or {}
    waste = ov.get("waste_wall_s") or {}
    out = []
    out.append("# 工厂复盘报告（{} · 时区 {}）".format(_md_esc(scope_txt), _md_esc(tz)))
    out.append("")
    out.append("> 时间范围：{} ～ {} ｜ 时区：{} ｜ 项目：{}".format(
        _md_esc(snap.get("from") or "—"), _md_esc(snap.get("to") or "—"), _md_esc(tz), names))
    out.append("")
    out.append("## 结论摘要")
    out.append("")
    out.append("- 吞吐：总派工 {} 件，有效完成 {} 件，合并 {} 件".format(
        ov.get("total", 0), ov.get("done", 0), ov.get("merged", 0)))
    out.append("- 真绕闸：{} 次；条件兑现：{} 次".format(
        ov.get("bypass_true", ov.get("bypass", 0)), ov.get("hold_resolved", 0)))
    out.append("- 一次过率（一次通过率）：{}".format(
        "—（暂无有效样本）" if not fp.get("n") else
        "{}%（{}/{}）".format(fp.get("pct"), fp.get("passed"), fp.get("n"))))
    if isinstance(snap.get("compare"), dict):
        out.append("- 对比结论：{}".format(_md_esc(snap["compare"].get("verdict") or "—")))
    out.append("- " + _diff_size_text(snap.get("diff_size")))
    for r in snap.get("reminders") or []:
        out.append("- 复盘提醒：{}".format(_md_esc(r)))
    ux_line = _ux_text_line(_ux_field(snap))
    if ux_line:
        out.append("- {}".format(_md_esc(ux_line)))
    out.append("")
    out.append("| 指标 | 数值 |")
    out.append("|---|---|")
    out.append("| 总派工（吞吐） | {} 件 |".format(_md_cell(ov.get("total", 0))))
    out.append("| 有效完成（完成率） | {} 件（{}） |".format(
        _md_cell(ov.get("done", 0)),
        "—" if ov.get("completion_rate") is None else "{:.1f}%".format(ov.get("completion_rate"))))
    out.append("| 合并（吞吐） | {} 件 |".format(_md_cell(ov.get("merged", 0))))
    out.append("| 真绕闸 | {} 次 |".format(_md_cell(ov.get("bypass_true", ov.get("bypass", 0)))))
    out.append("| 条件兑现 | {} 次 |".format(_md_cell(ov.get("hold_resolved", 0))))
    out.append("| 单件验收一次过率（一次通过率） | {} |".format(
        "—（暂无有效样本）" if not fp.get("n") else
        "{}%（{}/{}；返工轮次 {}）".format(fp.get("pct"), fp.get("passed"), fp.get("n"), fp.get("rework_rounds", 0))))
    out.append("| 单件耗时中位 / P80 | {} / {}（{} 件） |".format(
        _md_sec(wall.get("median_s")), _md_sec(wall.get("p80_s")), _md_cell(wall.get("n", 0))))
    out.append("| 交接等待中位 / P80 | {} / {}（{} 次） |".format(
        _md_sec(ho.get("median_s")), _md_sec(ho.get("p80_s")), _md_cell(ho.get("n", 0))))
    out.append("| 失败浪费工时 | {} 秒（外部 {} 秒 / 质量 {} 秒） |".format(
        _md_cell(waste.get("total", 0)), _md_cell(waste.get("external", 0)), _md_cell(waste.get("quality", 0))))
    out.append("| 审验工时比（审查+验收 / 作者） | {} |".format(
        "—" if ov.get("review_ratio") is None else "{:.2f}".format(ov.get("review_ratio"))))
    out.append("")
    delta = snap.get("delta") or {}
    if delta.get("baseline_label"):
        out.append("### 上期对比（{}）".format(_md_esc(delta.get("baseline_label"))))
        out.append("")
        out.append("- 合并：{}；一次通过率：{} 个百分点；单件中位耗时：{} 秒；失败浪费占比：{} 个百分点；缓存命中率：{} 个百分点".format(
            _md_cell(delta.get("merged")), _md_cell(delta.get("first_pass_pct")),
            _md_cell(delta.get("median_wall_s")), _md_cell(delta.get("waste_pct")),
            _md_cell(delta.get("cache_hit_pct"))))
        out.append("")
    cmp_blk = snap.get("compare")
    if isinstance(cmp_blk, dict):
        out.append("## 对比结论")
        out.append("")
        out.append("- 对比结论：{}".format(_md_esc(cmp_blk.get("verdict") or "—")))
        out.append("- 基线：{}；目标：{}".format(_md_esc(cmp_blk.get("baseline_label") or "—"),
                                             _md_esc(cmp_blk.get("target_label") or "—")))
        for reason in cmp_blk.get("reasons") or []:
            out.append("  - {}".format(_md_esc(reason)))
        out.append("")
        out.append("| 指标 | 基线 | 目标 | 变化 |")
        out.append("|---|---|---|---|")
        for r in cmp_blk.get("metrics") or []:
            out.append("| {} | {} | {} | {} |".format(
                _md_cell(r.get("label") or r.get("metric")), _md_cell(r.get("baseline")),
                _md_cell(r.get("target")), _md_cell(r.get("delta"))))
        out.append("")
    fk = ov.get("fail_kinds") or {}
    out.append("## 失败浪费（6 桶）")
    out.append("")
    out.append("- 限流 {}、引擎故障 {}、超时 {}、被停 {}、环境 {}、工人 {}".format(
        fk.get("quota", 0), fk.get("engine_fault", 0), fk.get(TIMEOUT_KIND, 0),
        fk.get("stopped", 0), fk.get("env", 0), fk.get("worker", 0)))
    by_kind = waste.get("by_kind") or {}
    if by_kind:
        out.append("- 失败浪费工时（秒）：" + "、".join(
            "{} {}".format(_md_esc(k), by_kind.get(k, 0)) for k in FAIL_KINDS))
    out.append("")
    out.append("## 工人效能矩阵")
    out.append("")
    engines = snap.get("engines") or []
    if engines:
        out.append("| 引擎 | 家族 | 状态 | 健康分 | 并发（有效/静态） | 完成/合并 | 一次过率 | 审验有效率 | 中位耗时 | 缓存命中 | 净输入 | 估算费用/件 | 冷却 |")
        out.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
        for e in engines:
            efp = e.get("first_pass") or {}
            jv = e.get("judge_valid") or {}
            cost = e.get("est_cost_usd_avg")
            out.append("| {} | {} | {} | {} | {}/{} | {}/{} | {} | {} | {} | {} | {} | {} | {} |".format(
                _md_cell(e.get("engine")), _md_cell(e.get("family")), _md_cell(e.get("status")),
                _md_cell(e.get("health_score")),
                _md_cell(e.get("effective_cap")), _md_cell(e.get("static_cap")),
                _md_cell(e.get("done", 0)), _md_cell(e.get("merged", 0)),
                "—" if not efp.get("n") else "{:.1f}%（{}/{}）".format(efp.get("pct"), efp.get("passed"), efp.get("n")),
                "—" if not jv.get("n") else "{:.1f}%（{}/{}）".format(jv.get("pct"), jv.get("valid"), jv.get("n")),
                _md_sec(e.get("median_s")),
                "—" if e.get("cache_hit_pct") is None else "{:.1f}%".format(e.get("cache_hit_pct")),
                _md_cell(e.get("avg_net_input")),
                "—" if cost is None else "${:.4f}".format(cost),
                _md_cell(e.get("cooldown_text") or "—")))
    else:
        out.append("还没有引擎记录。")
    out.append("")
    out.append("## 项目明细")
    out.append("")
    projects = snap.get("projects") or []
    if projects:
        out.append("| 项目 | 派工 | 完成率 | 合并 | 真绕闸 | 条件兑现 | 一次过率 | 返工最多分支 | 待拔根 | 增量熔断 |")
        out.append("|---|---|---|---|---|---|---|---|---|---|")
        for p in projects:
            pfp = p.get("first_pass") or {}
            out.append("| {} | {} | {} | {} | {} | {} | {} | {} | {} | {} |".format(
                _md_cell(p.get("project")), _md_cell(p.get("total", 0)),
                "—" if p.get("completion_rate") is None else "{:.1f}%".format(p.get("completion_rate")),
                _md_cell(p.get("merged", 0)), _md_cell(p.get("bypass_true", p.get("bypass", 0))),
                _md_cell(p.get("hold_resolved", 0)),
                "—" if not pfp.get("n") else "{:.1f}%（{}/{}）".format(pfp.get("pct"), pfp.get("passed"), pfp.get("n")),
                _md_cell(p.get("top_rework_branch") or "—"), _md_cell(p.get("weeds_open", 0)),
                "开" if p.get("breaker_open") else "关"))
    else:
        out.append("没有项目记录。")
    out.append("")
    ql = snap.get("quality_loop") or {}
    out.append("## 质量闭环")
    out.append("")
    top = ql.get("top_rework") or []
    if top:
        out.append("- 返工热点 Top {}：{}".format(
            len(top), "；".join("{} / {}（{} 轮，{}）".format(
                _md_esc(x.get("project")), _md_esc(x.get("branch")), x.get("rounds"),
                _md_esc(x.get("author_engine") or "—")) for x in top)))
    else:
        out.append("- 返工热点：无")
    bg = ql.get("blocked_by_gate") or []
    if bg:
        out.append("- 拦闸按闸名：" + "、".join("{} {}".format(_md_esc(x.get("gate")), x.get("count")) for x in bg))
    byg = ql.get("bypass_by_gate") or []
    if byg:
        out.append("- 真绕闸按闸名：" + "、".join("{} {}".format(_md_esc(x.get("gate")), x.get("count")) for x in byg))
    out.append("- 待拔根：{} 条".format(_md_cell(ql.get("weeds_open", 0))))
    grades = ql.get("grades") or {}
    out.append("- 过程打分：" + "、".join(
        "{} 过 {}/不过 {}".format(dim, (grades.get(dim) or {}).get("pass", 0), (grades.get(dim) or {}).get("fail", 0))
        for dim in GRADE_DIMS))
    out.append("")
    eff = snap.get("efficiency") or {}
    cache = eff.get("cache") or {}
    incr = eff.get("incremental") or {}
    out.append("## 效率北极星")
    out.append("")
    out.append("- 前缀缓存命中（加权）：{}（中位 {}，{} 件；平均净输入 {}；估算费用/件 {}）".format(
        "—" if cache.get("hit_pct_weighted") is None else "{:.1f}%".format(cache.get("hit_pct_weighted")),
        "—" if cache.get("hit_pct_med") is None else "{:.1f}%".format(cache.get("hit_pct_med")),
        _md_cell(cache.get("n", 0)), _md_cell(cache.get("avg_net_input")),
        "—" if cache.get("est_cost_usd_avg") is None else "${:.4f}".format(cache.get("est_cost_usd_avg"))))
    out.append("- 增量 CI / 验收：CI {}/{} 趟增量，验收 {}/{} 次增量，估算省时 {} 秒；全量兜底漏检 {} 次（{}%）；熔断器开：{}".format(
        incr.get("ci_incr", 0), incr.get("ci_total", 0), incr.get("accept_incr", 0), incr.get("accept_total", 0),
        _md_cell(incr.get("ci_saved_s", 0)), incr.get("escaped_n", 0), _md_cell(incr.get("escaped_pct", 0)),
        "、".join(_md_esc(x) for x in (incr.get("breakers_open") or [])) or "无"))
    out.append("")
    return "\n".join(out)


def parse_args(argv):
    opts = {"days": 7.0, "days_explicit": False, "project": "", "all": False, "json": False,
            "root": "", "period": "", "ver": "", "compare": "", "md": False, "tz": "local"}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            raise SystemExit("usage")
        if a in ("--all",):
            opts["all"] = True
        elif a in ("--json",):
            opts["json"] = True
        elif a in ("--md",):
            opts["md"] = True
        elif a in ("--days", "--project", "--root", "--period", "--ver", "--compare", "--tz"):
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
                opts["days_explicit"] = True
            elif a == "--project":
                if not val.strip():
                    raise ValueError("--project 后面要写项目名")
                opts["project"] = val.strip()
            elif a == "--root":
                opts["root"] = val
            elif a == "--period":
                p = val.strip().lower()
                if p not in PERIOD_DAYS:
                    raise ValueError("--period 只收 day|week|month：{} 认不出".format(val))
                opts["period"] = p
            elif a == "--ver":
                if not clean(val):
                    raise ValueError("--ver 后面要写版本号")
                opts["ver"] = clean(val)
            elif a == "--compare":
                c = val.strip()
                if c != "prev":
                    parts = c.split("..")
                    if len(parts) != 2 or not parts[0].strip() or not parts[1].strip():
                        raise ValueError("--compare 只收 prev 或 <版本A>..<版本B>：{} 认不出".format(val))
                    c = parts[0].strip() + ".." + parts[1].strip()
                opts["compare"] = c
            else:
                if normalize_tz(val) is None:
                    raise ValueError("--tz 只收 local|utc：{} 认不出".format(val))
                opts["tz"] = val.strip().lower()
        elif a.startswith("--days=") or a.startswith("--project=") or a.startswith("--root=") \
                or a.startswith("--period=") or a.startswith("--ver=") or a.startswith("--compare=") \
                or a.startswith("--tz="):
            key, val = a.split("=", 1)
            argv = argv[:i] + [key, val] + argv[i + 1:]
            continue
        else:
            raise ValueError("不认识的参数：{}。用法：fac report [--days N] [--project <名>] [--all] [--json] [--root <dir>] [--period day|week|month] [--ver <版本号>] [--compare prev|<vA>..<vB>] [--md] [--tz local|utc]".format(a))
        i += 1
    if opts["period"] and opts["days_explicit"]:
        raise ValueError("--period 和 --days 不能同时写")
    if opts["period"]:
        opts["days"] = PERIOD_DAYS[opts["period"]]
    if opts["md"] and opts["json"]:
        raise ValueError("--md 和 --json 不能同时写")
    if opts["ver"] and opts["compare"] == "prev":
        raise ValueError("--ver 不能和 --compare prev 一起写：要看版本间对比请改用 --compare <vA>..<vB>")
    return opts

def main(argv):
    try:
        opts = parse_args(argv)
    except SystemExit:
        print("用法：fac report [--days N] [--project <名>] [--all] [--json] [--root <dir>] [--period day|week|month] [--ver <版本号>] [--compare prev|<vA>..<vB>] [--md] [--tz local|utc]")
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
    try:
        snap = snapshot(roots, days=opts["days"], project=None, period=opts["period"] or None,
                        ver=opts["ver"] or None, tz=opts["tz"], compare=opts["compare"] or None)
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 2
    if opts["md"]:
        print(render_markdown(snap))
    elif opts["json"]:
        print(json.dumps(snap, ensure_ascii=False, sort_keys=True, indent=2))
    else:
        print(render_text(snap))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
