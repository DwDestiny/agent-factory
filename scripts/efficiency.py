#!/usr/bin/env python3
# 效率这一块（E1）：同项目软亲和的热表、缓存用量埋点、7 天效率基线报表。只用标准库，不 import 别的脚本（quota.py、placing.py 要 import 它，反过来就绕成环了）。
# Input（命令行）：record-cache … ｜ affinity get|record … ｜ report --eff [天数] [--json] [--root <项目根>]
# Pos: scripts/quota.py 选人、scripts/placing.py 选机读热表（硬约束走完以后，同等可用里平手优先；热的那家忙就立刻派别家，不等）；
#      scripts/engines/engine-lib.sh 工人收尾调 record-cache；fac dispatch report --eff（scripts/dispatch.py）调 report；自检在 scripts/selfcheck/eff_cache.sh
import argparse
import fcntl
import json
import math
import os
import sys
import time
from contextlib import contextmanager

DEFAULT_TTL = 900.0   # 软亲和的有效窗口（秒）：15 分钟，模型服务前缀缓存的热窗
DAY_S = 86400.0
MODES = ("cold", "prefix_warm", "rework_resume", "fork_warm", "warm_pool")
TAIL_BYTES = 2 << 20   # raw.ndjson 只从末尾读这么多找末条用量：整份事件可以很大，前面几条用不上

# 用量三项各家写法不一。输入：input_tokens / inputTokens / input；缓存读：snake_case 的 cache_read_input_tokens（Anthropic）、camelCase 的 cacheRead，
# 以及 opencode-run.py 写进 usage.json 的 cache.read；缓存写：cache_creation_input_tokens（Anthropic）/ cacheWrite
INPUT_KEYS = ("input_tokens", "inputTokens", "input", "prompt_tokens", "promptTokens")
READ_KEYS = ("cache_read_tokens", "cache_read_input_tokens", "cacheRead", "cacheReadTokens", "cache_read", "cached_tokens",
             "prompt_cache_hit_tokens", "promptCacheHitTokens")
WRITE_KEYS = ("cache_write_tokens", "cache_creation_input_tokens", "cache_creation_tokens", "cacheWrite", "cacheWriteTokens", "cache_write")
NESTED = (("usage", ()), ("tokens", ()), ("message", ()), ("cache", ("read", "write")))   # 用量常套在这一层里；cache 里的键叫 read / write


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def ttl():
    """软亲和的有效窗口（秒）：FAC_AFFINITY_TTL，缺省 900。0 或负数是关：不记也不认；写坏的按缺省"""
    v = (os.environ.get("FAC_AFFINITY_TTL") or "").strip()
    try:
        n = float(v) if v else DEFAULT_TTL
    except ValueError:
        return DEFAULT_TTL
    return DEFAULT_TTL if n != n else n


def _num(v, default=None):
    """非负的数才算数（bool、负数、字符串里不是数的、NaN 都不算）"""
    if isinstance(v, bool):
        return default
    try:
        n = float(v)
    except (TypeError, ValueError):
        return default
    if n != n or n < 0:
        return default
    return n


def _iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))


def _epoch(s):
    """tally、cost 那种 ISO 串 → 纪秒；本来就是数的原样；认不出返回 None"""
    n = _num(s)
    if n is not None:
        return n
    try:
        return time.mktime(time.strptime(str(s)[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone
    except (ValueError, TypeError, OverflowError):
        return None


def _read_json(path):
    """整份读进来；不存在、坏 JSON、不是字典都当空表，不报错"""
    try:
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return {}
    return d if isinstance(d, dict) else {}


def _atomic_write(path, text):
    """临时文件加改名：读的人要么读到旧的整份、要么读到新的整份，不会读到半截"""
    tmp = "{}.{}.tmp".format(path, os.getpid())
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


@contextmanager
def _locked(path):
    """同一把文件锁里读、改、写：两个人同时来也是一前一后，后到的整份换上去"""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd = os.open(path + ".lock", os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def affinity_path():
    return os.path.join(fac_home(), "affinity.json")


def record_affinity(project, engine, host, ts=None):
    """派工选定 (engine, host) 以后记一笔：这个项目刚在这一处跑过。关着、没给项目名不记；写不了就算了（亲和只是加分，不能因为它派不出活）。返回记没记上"""
    window = ttl()
    if window <= 0 or not project:
        return False
    row = {"engine": engine or "", "host": host or "", "ts": time.time() if ts is None else float(ts)}
    path = affinity_path()
    try:
        with _locked(path):
            now = time.time()
            data = _read_json(path)
            data = {k: v for k, v in data.items() if isinstance(v, dict) and now - _num(v.get("ts"), 0) <= window}   # 过期的顺手清掉，表不会越攒越大
            data[project] = row
            _atomic_write(path, json.dumps(data, ensure_ascii=False, sort_keys=True) + "\n")
    except (OSError, ValueError, TypeError, OverflowError):
        return False
    return True


def get_affinity(project, ttl_s=None, now=None):
    """这个项目在有效窗口里最后一次用的那处：{"engine","host","ts"}。没有、过期、关着、表读不了都是 {}（调用方当没有热的那家，照常挑）"""
    try:
        window = ttl() if ttl_s is None else float(ttl_s)
    except (TypeError, ValueError):
        window = ttl()
    if window <= 0 or window != window or not project:
        return {}
    row = _read_json(affinity_path()).get(project)
    ts = _num(row.get("ts")) if isinstance(row, dict) else None
    if ts is None:
        return {}
    now = time.time() if now is None else float(now)
    if now - ts > window:
        return {}
    return {"engine": str(row.get("engine") or ""), "host": str(row.get("host") or ""), "ts": ts}


# ── 缓存用量埋点 ──

def _sources(d, extra=(), depth=0):
    """这条记录里找键的几处：它自己，和套着用量的那一两层"""
    out = [(d, extra)]
    if depth >= 3:
        return out
    for key, more in NESTED:
        v = d.get(key)
        if isinstance(v, dict):
            out += _sources(v, more, depth + 1)
    return out


def usage_tokens(d):
    """一条用量记录里的三项：输入、缓存读、缓存写的 token 数。平铺的键、camelCase 和 snake_case、套在 usage/tokens/cache/message 里的都认（键见上面几张表）；
    少一项记 0。一项键都没有的不算用量记录，返回 None"""
    if not isinstance(d, dict):
        return None
    srcs = _sources(d)
    got = []
    for keys in (INPUT_KEYS, READ_KEYS, WRITE_KEYS):
        val = None
        for s, extra in srcs:
            for k in keys + extra:
                if k in s and _num(s[k]) is not None:
                    val = _num(s[k])
                    break
            if val is not None:
                break
        got.append(val)
    if all(v is None for v in got):
        return None
    return tuple(0.0 if v is None else v for v in got)


def last_usage(outdir):
    """输出目录里的末条用量：先看 usage.json（一份汇总，或一串里的末条），没有再从 raw.ndjson 末尾往回找末条像用量的。读不到、坏 JSON 都是 (0, 0, 0)，不报错"""
    p = os.path.join(outdir, "usage.json")
    try:
        with open(p, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        d = None
    row = None
    if isinstance(d, list):
        for x in reversed(d):
            if usage_tokens(x) is not None:
                row = x
                break
    elif d is not None:
        row = d
    got = usage_tokens(row) if row is not None else None
    if got is not None:
        return got
    p = os.path.join(outdir, "raw.ndjson")
    try:
        size = os.path.getsize(p)
        with open(p, "rb") as f:
            f.seek(max(0, size - TAIL_BYTES))
            tail = f.read().decode("utf-8", "replace")
    except OSError:
        return (0.0, 0.0, 0.0)
    if size > TAIL_BYTES:
        tail = tail.partition("\n")[2]   # 头上被截了半行的那条不要
    for line in reversed(tail.splitlines()):
        try:
            d = json.loads(line)
        except ValueError:
            continue
        got = usage_tokens(d)
        if got is not None:
            return got
    return (0.0, 0.0, 0.0)


def hit_pct(read, total):
    return round(read / max(1, total) * 100, 1)


def metrics_cache_path(root):
    return os.path.join(root, "_tmp", "factory", "metrics-cache.jsonl")


def record_cache(root, project, job, role, engine, host, outdir, mode="cold", wall_s=None, ts=None):
    """一件活收尾记一行缓存用量：<项目根>/_tmp/factory/metrics-cache.jsonl，一行一条 JSON。写不上返回 False，说不说由调用方定"""
    inp, read, write = last_usage(outdir)
    now = time.time() if ts is None else float(ts)
    # 会话复用引擎在输出目录留了 session_mode（rework_resume/fork_warm/warm_pool）：以它为准，fac 统一收口也记得对
    try:
        with open(os.path.join(outdir or "", "session_mode"), encoding="utf-8") as f:
            sm = f.read().strip().splitlines()[0].strip() if f else ""
    except (OSError, IndexError):
        sm = ""
    if sm in ("rework_resume", "fork_warm", "warm_pool"):
        mode = sm
    row = {"ts": now, "t": _iso(now), "project": project or os.path.basename(os.path.abspath(root)), "job": job or "", "role": role or "",
           "engine": engine or "", "host": host or "", "mode": mode if mode in MODES else "cold", "wall_s": _num(wall_s),
           "input_tokens": int(inp), "cache_read_tokens": int(read), "cache_write_tokens": int(write),
           "cache_hit_pct": hit_pct(read, inp + read + write)}
    path = metrics_cache_path(root)
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a", encoding="utf-8") as f:
            f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    except OSError:
        return False
    return True


# ── 7 天效率基线报表 ──

def _pct_rank(vals, q):
    """最近秩的分位（和 scripts/metrics.py 的 quantile 同一个算法）：空的返回 None"""
    v = sorted(x for x in vals if x is not None)
    if not v:
        return None
    return v[max(0, min(len(v) - 1, int(math.ceil(q * len(v))) - 1))]


def _jsonl_window(path, since, now):
    """jsonl 里窗口内的行（按 ts：纪秒或 ISO 串）。坏行、不是字典的跳过并数一笔：报表不因为一行坏的就崩"""
    out, bad = [], 0
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return [], 0
    for line in lines:
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            bad += 1
            continue
        if not isinstance(d, dict):
            bad += 1
            continue
        t = _epoch(d.get("ts", d.get("t")))
        if t is None:
            continue
        if since <= t <= now + 60:
            out.append(d)
    return out, bad


def _accepts_window(path, since, now):
    """accepts.tsv 窗口内的行：<时间> <版本> <分支> <引擎> <结论> [<环境失败>]。列数不够的、时间认不出的跳过并数一笔"""
    out, bad = [], 0
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return [], 0
    for line in lines:
        if not line.strip():
            continue
        cols = line.rstrip("\n").split("\t")
        t = _epoch(cols[0])
        if len(cols) < 5 or t is None:
            bad += 1
            continue
        if since <= t <= now + 60:
            out.append(cols)
    return out, bad


def first_pass(rows):
    """单件验收一次过：按分支分组，第一件非环境失败的结论算第一次（和 scripts/flow.py 的 _recent_first_pass 同一个口径，只是先按窗口筛过）。
    返回 (过了几件, 一共几件)"""
    first, order = {}, []
    for cols in rows:
        branch, verdict = cols[2], cols[4]
        envfail = len(cols) > 5 and cols[5] == "环境失败"
        if not branch or envfail or branch in first:
            continue
        first[branch] = verdict
        order.append(branch)
    return sum(1 for b in order if first.get(b) == "VERIFIED"), len(order)


def _ratio(a, b):
    return round(a / b, 2) if b else None


def summarize(root, days=7.0, now=None):
    """一个项目近 N 天的 5 项：端到端单件耗时 P50/P90、小时吞吐量、一次验收通过率、缓存命中率（cold 对 prefix_warm）、增量 CI / 验收节省时长"""
    now = time.time() if now is None else now
    since = now - float(days) * DAY_S
    fd = os.path.join(root, "_tmp", "factory")
    project = os.path.basename(os.path.abspath(root))
    tally, bad = _jsonl_window(os.path.join(fd, "tally.jsonl"), since, now)
    cache, b2 = _jsonl_window(metrics_cache_path(root), since, now)
    incr, b3 = _jsonl_window(os.path.join(fd, "metrics-incremental.jsonl"), since, now)
    accepts, b4 = _accepts_window(os.path.join(fd, "accepts.tsv"), since, now)
    bad += b2 + b3 + b4
    # 1. 端到端：一件活从第一次开工（tally 的开工行，不分角色）到最后一次收尾（metrics-cache 的收尾行）多久
    start, end = {}, {}
    for d in tally:
        j = d.get("job")
        t = _epoch(d.get("t", d.get("ts")))
        if j and t is not None and (j not in start or t < start[j]):
            start[j] = t
    for d in cache:
        j = d.get("job")
        t = _epoch(d.get("ts"))
        if j and t is not None and (j not in end or t > end[j]):
            end[j] = t
    spans = [end[j] - start[j] for j in start if j in end and end[j] >= start[j]]
    # 2. 吞吐：窗口里过验收的分支数 / 有活动的小时数（开工行、验收行、收尾行落在哪些小时）
    hours = set()
    for d in tally:
        t = _epoch(d.get("t", d.get("ts")))
        if t is not None:
            hours.add(int(t // 3600))
    for d in cache:
        t = _epoch(d.get("ts"))
        if t is not None:
            hours.add(int(t // 3600))
    for cols in accepts:
        hours.add(int(_epoch(cols[0]) // 3600))
    passed = len({cols[2] for cols in accepts if cols[4] == "VERIFIED" and cols[2] and not (len(cols) > 5 and cols[5] == "环境失败")})   # 环境失败的那一行不算过
    fp_ok, fp_n = first_pass(accepts)
    # 4. 缓存命中：缓存读的 token / 总输入 token（输入 + 缓存读 + 缓存写），分 cold 和 prefix_warm
    def cache_of(mode):
        rows = [d for d in cache if mode == "all" or d.get("mode") == mode]
        inp = sum(_num(d.get("input_tokens"), 0) for d in rows)
        read = sum(_num(d.get("cache_read_tokens"), 0) for d in rows)
        write = sum(_num(d.get("cache_write_tokens"), 0) for d in rows)
        return {"n": len(rows), "input_tokens": int(inp), "cache_read_tokens": int(read), "cache_write_tokens": int(write),
                "total_tokens": int(inp + read + write), "hit_pct": hit_pct(read, inp + read + write)}
    # 5. 增量 CI / 验收省了多少：显式 est_saved_s 优先；历史缺字段的 incremental 记录若同窗口有 full
    # 样本，按 max(0, full_p50 - wall_s) 优雅兜底估算；full 行省时为 0
    full_walls = [_num(d.get("wall_s")) for d in incr if d.get("mode") == "full" and _num(d.get("wall_s")) is not None]
    full_p50 = _pct_rank(full_walls, 0.5)
    saved = []
    for d in incr:
        if "est_saved_s" in d:
            saved.append(_num(d.get("est_saved_s"), 0))
        elif d.get("mode") == "incremental" and full_p50 is not None:
            saved.append(max(0.0, float(full_p50) - (_num(d.get("wall_s"), 0) or 0.0)))
        else:
            saved.append(0)
    incr_path = os.path.join(fd, "metrics-incremental.jsonl")
    incremental = None
    if os.path.isfile(incr_path) and incr:
        incremental = {"n": len(incr), "saved_s": int(sum(saved)), "avg_s": round(sum(saved) / len(incr), 1),
                       "full": sum(1 for d in incr if d.get("mode") == "full"),
                       "escaped_at_full": sum(1 for d in incr if d.get("escaped_at_full") is True)}
    return {"project": project, "root": os.path.abspath(root), "from": _iso(since), "to": _iso(now), "bad_rows": bad,
            "e2e": {"n": len(spans), "p50_s": _pct_rank(spans, 0.5), "p90_s": _pct_rank(spans, 0.9)},
            "throughput": {"passed": passed, "active_hours": len(hours), "per_hour": _ratio(passed, len(hours))},
            "first_pass": {"passed": fp_ok, "n": fp_n, "pct": round(fp_ok / fp_n * 100, 1) if fp_n else None},
            "cache": {m: cache_of(m) for m in MODES + ("all",)},
            "incremental": incremental}


def _fmt_min(sec):
    return "暂无样本" if sec is None else "{:.1f} 分".format(sec / 60.0)


def report_text(rep):
    e, th, fp, ca, inc = rep["e2e"], rep["throughput"], rep["first_pass"], rep["cache"], rep["incremental"]
    lines = ["·{}：".format(rep["project"]),
             "  端到端单件耗时：P50 {}，P90 {}（{} 件）".format(_fmt_min(e["p50_s"]), _fmt_min(e["p90_s"]), e["n"])]
    if th["per_hour"] is None:
        lines.append("  小时吞吐量：暂无样本（通过 {} 件，活跃 {} 小时）".format(th["passed"], th["active_hours"]))
    else:
        lines.append("  小时吞吐量：{} 件/小时（通过 {} 件，活跃 {} 小时）".format(th["per_hour"], th["passed"], th["active_hours"]))
    lines.append("  单件一次验收通过率：{}".format("暂无样本" if fp["pct"] is None else "{:.1f}%（{} 件里 {} 件一次过）".format(fp["pct"], fp["n"], fp["passed"])))
    cache_line = "  缓存命中率：合计 {}（{} 件）；cold {}（{} 件）；prefix_warm {}（{} 件）".format(
        _pct(ca["all"]), ca["all"]["n"], _pct(ca["cold"]), ca["cold"]["n"], _pct(ca["prefix_warm"]), ca["prefix_warm"]["n"])
    for m in MODES:
        if m in ("cold", "prefix_warm"):
            continue
        if ca.get(m, {}).get("n", 0) > 0 or m == "all":
            cache_line += "；{} {}（{} 件）".format(m, _pct(ca[m]), ca[m]["n"])
    lines.append(cache_line)
    if inc is None:
        lines.append("  增量 CI / 验收节省时长：暂无增量样本")
    else:
        lines.append("  增量 CI / 验收节省时长：共 {:.0f} 分（{} 趟，均 {:.1f} 分；全量兜底抓到漏检 {} 趟）".format(inc["saved_s"] / 60.0, inc["n"], inc["avg_s"] / 60.0, inc["escaped_at_full"]))
    if rep["bad_rows"]:
        lines.append("  （坏行 {} 条已跳过）".format(rep["bad_rows"]))
    return lines


def _pct(c):
    return "暂无样本" if not c["n"] else "{:.1f}%".format(c["hit_pct"])


def cmd_report_eff(argv, fallback_root=""):
    """fac dispatch report --eff [天数] [--json] [--root <项目根>]：已登记的项目各出一份近 N 天（缺省 7）的效率基线。参数不对退 2；样本空、行坏都不崩"""
    def days(s):
        try:
            n = float(s)
        except ValueError:
            n = 0.0
        if not (n > 0) or n != n:
            raise argparse.ArgumentTypeError("天数是个大于 0 的数：{} 认不出".format(s))
        return n
    ap = argparse.ArgumentParser(prog="fac dispatch report --eff", description="效率基线：近 N 天的端到端耗时、吞吐、一次过、缓存命中、增量节省")
    ap.add_argument("days", nargs="?", type=days, default=7.0, help="看最近几天（缺省 7）")
    ap.add_argument("--json", action="store_true", help="输出结构化 JSON")
    ap.add_argument("--root", default="", help="只看这个项目根（缺省：调度室登记过的每个项目）")
    ap.add_argument("--eff", action="store_true", help="fac dispatch report --eff 带进来的；直接调本脚本可以不写")
    a = ap.parse_args(argv)
    roots = []
    if a.root:
        roots = [a.root]
    else:
        import dispatch  # 只在这一个子命令里要（读登记的项目）；它也 import 本脚本，放到函数里免得绕成环
        reg = dispatch.read_projects()
        roots = list(reg) if reg else ([fallback_root] if fallback_root else [])
    seen, projs, gone = set(), [], []
    for r in roots:
        real = os.path.realpath(os.path.abspath(os.path.expanduser(r)))
        if real in seen:
            continue
        seen.add(real)
        if not os.path.isdir(real):
            gone.append(r)
            continue
        projs.append(summarize(real, a.days))
    if not seen:
        print("没有可看的项目：调度室没登记项目（fac dispatch join <项目根>），也没给 --root <项目根>", file=sys.stderr)
        return 2
    head = "效率基线：最近 {:g} 天（{} 起，到 {}）".format(a.days, projs[0]["from"] if projs else _iso(time.time() - a.days * DAY_S), projs[0]["to"] if projs else _iso(time.time()))
    if a.json:
        print(json.dumps({"days": a.days, "from": projs[0]["from"] if projs else None, "to": projs[0]["to"] if projs else None,
                          "projects": projs, "missing": gone}, ensure_ascii=False, indent=2))
        return 0
    print(head)
    for rep in projs:
        for line in report_text(rep):
            print(line)
    for r in gone:
        print("·{}：目录不在了，跳过".format(r))
    return 0


def cmd_record_cache(argv):
    """record-cache：一件活收尾调一次。用量从输出目录里读，读不到记 0；写不上退 1（调用方 engine-lib.sh 不看它）"""
    ap = argparse.ArgumentParser(prog="efficiency.py record-cache", description="记一行缓存用量到 <项目根>/_tmp/factory/metrics-cache.jsonl")
    ap.add_argument("--root", required=True)
    ap.add_argument("--project", default="")
    ap.add_argument("--job", default="")
    ap.add_argument("--role", default="")
    ap.add_argument("--engine", default="")
    ap.add_argument("--host", default="")
    ap.add_argument("--out", required=True, help="工人的输出目录（里面有 usage.json 或 raw.ndjson）")
    ap.add_argument("--mode", default="cold", choices=MODES)
    ap.add_argument("--wall-s", default=None)
    a = ap.parse_args(argv)
    ok = record_cache(a.root, a.project, a.job, a.role, a.engine, a.host, a.out, a.mode, a.wall_s)
    if not ok:
        print("缓存用量没记上：{} 写不了".format(metrics_cache_path(a.root)), file=sys.stderr)
        return 1
    return 0


def cmd_affinity(argv):
    """affinity get --project <p>：打出这个项目现在热的那处（没有就打 {}）；affinity record --project <p> --engine <e> --host <h>：记一笔（关着就退 1）"""
    ap = argparse.ArgumentParser(prog="efficiency.py affinity")
    sub = ap.add_subparsers(dest="op")
    g = sub.add_parser("get")
    g.add_argument("--project", required=True)
    r = sub.add_parser("record")
    r.add_argument("--project", required=True)
    r.add_argument("--engine", default="")
    r.add_argument("--host", default="")
    a = ap.parse_args(argv)
    if a.op == "record":
        return 0 if record_affinity(a.project, a.engine, a.host) else 1
    print(json.dumps(get_affinity(a.project), ensure_ascii=False, sort_keys=True))
    return 0


def main(argv):
    if not argv:
        print("用法：efficiency.py record-cache --root <项目根> … --out <输出目录> ｜ efficiency.py affinity get|record … ｜ efficiency.py report --eff [天数] [--json] [--root <项目根>]", file=sys.stderr)
        return 2
    if argv[0] == "record-cache":
        return cmd_record_cache(argv[1:])
    if argv[0] == "affinity":
        return cmd_affinity(argv[1:])
    if argv[0] == "report":
        return cmd_report_eff(argv[1:])
    print("不认识的子命令：{}。用法：efficiency.py record-cache … ｜ affinity get|record … ｜ report --eff [天数] [--json] [--root <项目根>]".format(argv[0]), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
