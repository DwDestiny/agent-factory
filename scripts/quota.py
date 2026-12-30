#!/usr/bin/env python3
"""收费方式、额度、选人和作者组：fac next、泵、fac agents、fac dispatch status 共用这一份。

收费：启动脚本开头一行“# 收费：免费|订阅|按量”（和“# 用的命令：”同一种读法），没标按订阅；
      本机 ~/.config/factory/config（或环境变量）的 FAC_COST_<家> 盖过。
额度：启动脚本 --quota，20 秒内打一行 JSON {"plan":...,"windows":[{"name","used_pct","resets_at"}],"left_usd":...}，
      查不了退 3；泵每 10 分钟查一次，存 ~/.config/factory/quota/<家>.json，超过 30 分钟不算数。
选人：避开作者家、在歇的、并发满的 → 免费先（几家免费轮着来，不同模型优先岔开）→ 订阅按家族和
      归一化近期负载均衡穿插（同家族选最宽裕代表，健康无 quota 不饿死；最宽裕代表用到 70% 时排到
      健康无 quota 订阅家族之后）→ 按量最后；任何窗口用过 85%（FAC_QUOTA_WARN_PCT）只警示 +
      同档降权（同一档里让给更宽裕的），到 95%（FAC_QUOTA_STOP_PCT）或 100% 才停派；
      查不到额度的按最近派过的件数排。FAC_PREFER 点名的仍最先，过警示线或在动态健康分/分角色有效率明显劣化且有健康替代时让开（只剩它或全劣化照旧兜底）。
      FAC_PICK_MODE=efficiency（缺省）按分角色有效率与体量/返工把作者活优先升给健康订阅，cost 是纯成本排序。
作者：写过同一条分支的工人记成一组；“改动作者：”可以写空格隔开的几家，没写的从 tally 记录和 out-* 找全。
"""
import contextlib
import datetime
import fcntl
import json
import math
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import places  # noqa: E402
import placing  # noqa: E402
import enginefault  # noqa: E402
try:   # scripts/efficiency.py：同项目软亲和的热表。老自检夹具只拷了部分脚本时没有它：软亲和配置当关掉，照常选人，不崩
    import efficiency  # noqa: E402
except ImportError:   # pragma: no cover
    efficiency = None
try:   # scripts/health_score.py：工人动态健康评分与自适应并发。老自检夹具只拷了部分脚本时没有它：当关掉，静态选人和固定并发照旧，不崩
    import health_score  # noqa: E402
except ImportError:   # pragma: no cover
    health_score = None

COSTS = ("免费", "订阅", "按量")
COST_RE = re.compile(r"^#\s*收费[：:]\s*(免费|订阅|按量)\s*$")
QUOTA_JSON_KEYS_RE = re.compile(r"^[A-Za-z0-9_ .:+-]+$")
QUOTA_TTL = 30 * 60          # 过期 30 分钟不算数
QUOTA_REFRESH = 10 * 60      # 泵每 10 分钟查一次
QUERY_WAIT = 20              # 启动脚本 --quota 最多 20 秒
JUDGE_ROLES = ("审查", "验收", "走查")
HIGH_PCT = 85.0
STOP_PCT = 95.0
SUB_DEMOTE_PCT = 70.0
FAMILY_BALANCE_DIFF = 5.0
BLOCKED_CLI_KEYS = ("YCP_BLOCKED_HARNESSES", "FAC_BLOCKED_CLIS")   # 本机 CLI 策略护栏：这些 CLI 一律不碰（和 places 同一套口径）
NONE_ENGINE = "none"   # FAC_ENGINES 里的全关哨兵词：不是引擎名，全关时零回退
SINGLE_ACCOUNT_REASONS = ("单账号", "只用这个账号", "仅此账号")
# 收工记录里这些失败类别是环境/额度/上游故障，不是工人自己写出来的：不算作者
UPSTREAM_FAIL_KINDS = ("env", "quota", "rate", "engine_fault", "engine-fault", "upstream")
LONG_COOLDOWN_S = 1800         # 异族均长冷却（缺省 30 分钟）才临时退回同家新会话审验
LONG_COOLDOWN_NOTE = "异族均长冷却，临时退回同家新会话审验（异族恢复后自动切回）"
PREFER_FALLBACK_NOTE = "异族暂不可用，按 FAC_CROSS_FAMILY=prefer 启用同家独立新会话审验"
RECOVERED_LOG = "recovered.log"
PROBE_COOLDOWN_S = 300.0       # 过期冷却每引擎最小探测间隔（秒）
FREE_SOLO_TTL_S = 180.0
RECOVERED_KEEP = 50
_PROBE_LAST = {}
HEALTH_DEMOTE_DIFF = health_score.HEALTH_DEMOTE_DIFF if health_score is not None else float("inf")   # 和 health_score 共用一个常量（没有 health_score 时用不上）


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def _cfg(key):
    v = (os.environ.get(key) or "").strip()
    if v:
        return v
    try:
        with open(os.path.join(fac_home(), "config"), encoding="utf-8") as f:
            for line in f:
                k, sep, val = line.rstrip("\n").partition("=")
                if sep and k.strip() == key:
                    return val.strip()
    except OSError:
        pass
    return ""


def quota_thresholds():
    """额度两条线：警示线（只提示 + 同档降权，不停派）与停派线；非法/越界一律回退 (85.0, 95.0)。
    85% 从不硬拦：唯一的目的就是让同档里更宽裕的那家先上，以及提醒主控该看一眼账。"""
    raw_w = _cfg("FAC_QUOTA_WARN_PCT")
    raw_s = _cfg("FAC_QUOTA_STOP_PCT")
    try:
        warn = float(raw_w) if raw_w else HIGH_PCT
    except (TypeError, ValueError):
        warn = HIGH_PCT
    try:
        stop = float(raw_s) if raw_s else STOP_PCT
    except (TypeError, ValueError):
        stop = STOP_PCT
    if not (math.isfinite(warn) and math.isfinite(stop)) or not (0.0 < warn < stop <= 100.0):
        return HIGH_PCT, STOP_PCT
    return warn, stop


def warn_pct():
    return quota_thresholds()[0]


def stop_pct():
    return quota_thresholds()[1]


def pick_mode():
    """FAC_PICK_MODE=efficiency|cost（缺省 efficiency）：效率优先先保稳态，cost 是纯成本排序。"""
    return "cost" if (_cfg("FAC_PICK_MODE") or "").strip().lower() == "cost" else "efficiency"


_CROSS_FAMILY_WARNED = set()


def cross_family_mode(root=None):
    """异族审验模式：FAC_CROSS_FAMILY=prefer|strict（缺省 prefer）。
    读法：环境变量 > 项目 .factory/config（只认项目能写的键）> 本机 config（_cfg）> prefer；
    归一化小写后 strict/严格/wait/等 算 strict，prefer 算 prefer，其余（含空串、非法值）一律 prefer；
    非空非法值在 stderr 提示一次（同值同进程只打一行），不污染标准输出。"""
    raw = (os.environ.get("FAC_CROSS_FAMILY") or "").strip()
    if not raw and root:
        for k, v in places._read_config_kv(os.path.join(root, ".factory", "config"), allow=places.project_key):
            if k == "FAC_CROSS_FAMILY":
                raw = (v or "").strip()
                break
    if not raw:
        raw = (_cfg("FAC_CROSS_FAMILY") or "").strip()
    low = raw.lower()
    if low in ("strict", "严格", "wait", "等"):
        return "strict"
    if raw and low != "prefer" and raw not in _CROSS_FAMILY_WARNED:
        _CROSS_FAMILY_WARNED.add(raw)
        print("FAC_CROSS_FAMILY={} 不是有效取值（只认 prefer|strict），按 prefer 处理".format(raw), file=sys.stderr)
    return "prefer"


def is_same_family_fallback_note(note):
    """这条 note 是不是 select_engine 显式给出的同家回退（长冷却或 prefer 模式）。"""
    return bool(note) and (LONG_COOLDOWN_NOTE in note or PREFER_FALLBACK_NOTE in note)


def free_max_lines():
    """FAC_FREE_MAX_LINES：免费池接的作者活最多这么多行（缺省 300）；超了优先升给健康订阅。"""
    raw = _cfg("FAC_FREE_MAX_LINES")
    try:
        n = int(float(raw))
    except (TypeError, ValueError):
        return 300
    return n if n >= 1 else 300


def engine_script(engine):
    if not engine:
        return None
    for d in (fac_home(), HERE):
        p = os.path.join(d, "engines", engine)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return None


def _header_marker(path, rx):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f.read(4000).splitlines():
                m = rx.match(line)
                if m:
                    return m.group(1)
    except OSError:
        pass
    return ""


def cost_of(engine):
    """收费方式：FAC_COST_<家> 最优先，其次启动脚本头部的“# 收费：”，没标按订阅。"""
    eng = engine or ""
    fam = places.family(eng) if eng else ""
    for name in (eng, fam):
        if not name:
            continue
        v = _cfg("FAC_COST_" + name.upper().replace("-", "_"))
        if v in COSTS:
            return v
    p = engine_script(eng)
    if p:
        m = _header_marker(p, COST_RE)
        if m in COSTS:
            return m
    return "订阅"


def quota_path(engine):
    return os.path.join(fac_home(), "quota", str(engine) + ".json")


def quota_hist_path(engine):
    return os.path.join(fac_home(), "quota", str(engine) + ".history")


def quota_last_path(engine):
    return os.path.join(fac_home(), "quota", str(engine) + ".last")


def parse_iso(ts):
    if not isinstance(ts, str) or not ts.strip():
        return None
    s = ts.strip()
    if s.endswith("Z") or s.endswith("z"):
        s = s[:-1] + "+00:00"
    try:
        d = datetime.datetime.fromisoformat(s)
    except ValueError:
        return None
    if d.tzinfo is None:
        return d.timestamp()
    return d.timestamp()


def _finite_num(v):
    if isinstance(v, bool):
        return None
    try:
        x = float(v)
    except (TypeError, ValueError):
        return None
    if not math.isfinite(x):
        return None
    return x


def _safe_text(x):
    s = str(x or "")
    s = re.sub(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}", "…", s)
    s = re.sub(r"sk-[A-Za-z0-9_-]{8,}", "…", s)
    return s


def validate_quota(obj):
    """收接口约定那一份 JSON；结构不对当查不到。plan、name 里的邮箱/密钥字样也遮掉，不打印出去。"""
    if not isinstance(obj, dict):
        return None
    plan = obj.get("plan")
    if not isinstance(plan, str) or not plan.strip():
        return None
    wins = obj.get("windows")
    if not isinstance(wins, list):
        return None
    out = {"plan": _safe_text(plan.strip()), "windows": []}
    if "left_usd" in obj and obj.get("left_usd") is not None:
        x = _finite_num(obj.get("left_usd"))
        if x is None:
            return None
        out["left_usd"] = x
    for w in wins:
        if not isinstance(w, dict):
            return None
        name = w.get("name")
        used = _finite_num(w.get("used_pct"))
        reset = parse_iso(w.get("resets_at"))
        if not isinstance(name, str) or not name.strip() or used is None or reset is None:
            return None
        if used < 0:
            return None
        item = {"name": _safe_text(name.strip()), "used_pct": used, "resets_at": w.get("resets_at")}
        for k in ("window_s", "length_s", "duration_s"):
            if k in w and _finite_num(w.get(k)) is not None:
                item[k] = _finite_num(w.get(k))
        out["windows"].append(item)
    return out


def read_quota(engine, now=None, max_age=QUOTA_TTL):
    """读这一家的额度文件，过期或坏的一律当查不到。仅同收费档的同家族账号才回退读取额度文件；跨计费档（免费/订阅/按量）绝不互相回退。"""
    now = time.time() if now is None else now
    names = []
    if engine:
        names.append(engine)
        fam = places.family(engine)
        if fam and fam != engine and cost_of(engine) == cost_of(fam):
            names.append(fam)
    for name in names:
        p = quota_path(name)
        try:
            st = os.stat(p)
        except OSError:
            continue
        try:
            with open(p, encoding="utf-8") as f:
                obj = json.load(f)
        except (OSError, ValueError):
            return None
        meta_ts = None
        if isinstance(obj, dict):
            for k in ("checked_at", "queried_at", "ts"):
                x = _finite_num(obj.get(k))
                if x is not None and x > 0:
                    meta_ts = x
                    break
        ts = meta_ts if meta_ts is not None else st.st_mtime
        if now - ts > max_age or ts - now > 300:
            return None
        return validate_quota(obj)
    return None


def _win_duration(w):
    for k in ("window_s", "length_s", "duration_s"):
        x = _finite_num(w.get(k))
        if x and x > 0:
            return x
    name = (w.get("name") or "").strip().lower()
    cn = {"一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10}
    m = re.search(r"([0-9]+(?:\.[0-9]+)?)\s*(秒|分钟|小时|天|周|月|年|second|sec|minute|min|hour|hr|day|week|month|year|s|m|h|d|w)", name)
    num, unit = (None, "")
    if m:
        num, unit = float(m.group(1)), m.group(2)
    else:
        m2 = re.search(r"([一二两三四五六七八九十]+)\s*(秒|分钟|小时|天|周|月|年)", name)
        if m2:
            txt = m2.group(1)
            if len(txt) == 1:
                num = cn.get(txt)
            elif txt.startswith("十"):
                num = 10 + cn.get(txt[1:], 0)
            elif "十" in txt:
                a, b = txt.split("十", 1)
                num = cn.get(a, 1) * 10 + (cn.get(b, 0) if b else 0)
            unit = m2.group(2)
    if num is not None:
        if unit in ("秒", "second", "sec", "s"):
            return num
        if unit in ("分钟", "minute", "min"):
            return num * 60.0
        if unit in ("小时", "hour", "hr", "h"):
            return num * 3600.0
        if unit in ("天", "day", "d"):
            return num * 86400.0
        if unit in ("周", "week", "w"):
            return num * 7 * 86400.0
        if unit in ("月", "month"):
            return num * 30 * 86400.0
        if unit in ("年", "year"):
            return num * 365 * 86400.0
    if any(x in name for x in ("周", "week")):
        return 7 * 86400.0
    if any(x in name for x in ("月", "month")):
        return 30 * 86400.0
    if any(x in name for x in ("天", "day")):
        return 86400.0
    if any(x in name for x in ("小时", "hour", "hr")):
        return 3600.0
    if any(x in name for x in ("分钟", "minute")):
        return 60.0
    return None


def quota_windows(q, now=None):
    """把窗口折成 (name, used_pct, resets_ts, total_s, remaining_s, score)；score 越小越紧。"""
    now = time.time() if now is None else now
    out = []
    if not q:
        return out
    for w in q.get("windows") or []:
        reset = parse_iso(w.get("resets_at"))
        if reset is None:
            continue
        used = max(0.0, float(w.get("used_pct") or 0.0))
        expired = reset <= now   # 缓存里的重置时刻已经过了：这窗口已经归零，不能拿旧快照继续挡派活
        eff = 0.0 if expired else used
        remain_pct = max(0.0, 100.0 - eff)
        total = _win_duration(w)
        remain_s = max(0.0, reset - now)
        if total and total > 0:
            time_ratio = max(remain_s, 1.0) / total
        else:
            time_ratio = 1.0
        score = (remain_pct / 100.0) / max(time_ratio, 1e-6)
        out.append({"name": w.get("name") or "", "used_pct": used, "effective_used": eff, "expired": expired,
                    "reset": reset, "total": total, "remain_s": remain_s, "time_ratio": time_ratio, "score": score})
    return out


def quota_summary(q, now=None):
    now = time.time() if now is None else now
    ws = quota_windows(q, now)
    if not ws:
        return None
    return {"max_used": max(w["effective_used"] for w in ws), "score": min(w["score"] for w in ws), "windows": ws}


def exhausted_windows(q, now=None):
    """用到 100% 且还没到重置时刻的窗口：这类引擎一律停派（标了优先也一样），类别沿用既有的 "quota95"。"""
    now = time.time() if now is None else now
    return [w for w in quota_windows(q, now) if (not w["expired"]) and w["used_pct"] >= 100.0]


def quota_exhausted_until(q, now=None):
    """任一未过期窗口用到 100%：返回最晚那个窗口的重置时刻（停派到此为止）；没有返回 0。"""
    ws = exhausted_windows(q, now)
    return max(w["reset"] for w in ws) if ws else 0


def quota_block_reason(q, priority=False, treat_85=False):
    """额度是不是挡住这家：100% 一律停派；停派线（缺省 95%）停派；警示线（缺省 85%）只提示、降权，从不硬拦。"""
    s = quota_summary(q)
    if not s:
        return ""
    if exhausted_windows(q):
        return "额度用完 100%，停派"
    if s["max_used"] >= stop_pct():
        return "额度用过 {}%，停派".format(_fmt_pct(stop_pct()))
    return ""


def _atomic_write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp-" + str(os.getpid())
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def _kill_group(proc):
    try:
        os.killpg(proc.pid, 9)
    except OSError:
        try:
            proc.kill()
        except OSError:
            pass
    try:
        proc.wait(timeout=2)
    except Exception:
        pass


def _blocked_cli_names():
    """YCP_BLOCKED_HARNESSES / FAC_BLOCKED_CLIS 里的本机 CLI 名：逗号、空格分隔，写成路径只比末段，不分大小写。"""
    names = set()
    for key in BLOCKED_CLI_KEYS:
        for x in re.split(r"[,\s]+", (os.environ.get(key) or "").strip()):
            x = x.strip().strip("'\"")
            if x:
                names.add(os.path.basename(x).lower())
    return names


def blocked_local_cli(engine):
    """这家工人命中的本机 CLI 是否被策略挡住（YCP_BLOCKED_HARNESSES / FAC_BLOCKED_CLIS）。
    places.resolve_blocked_local_harness() 有了就先用它（W1-A 并进来后全仓同一处判断）；没有就按同一套口径
    读环境变量：CLI 取 places.cli_of()（“# 用的命令：”优先），只比命令名，路径和软链写法归一成末段。
    名单没配就是不拦；名单配了、CLI 解析崩了按引擎名兜底（拿不准就不碰本机 CLI）。"""
    fn = getattr(places, "resolve_blocked_local_harness", None)
    if callable(fn):
        try:
            r = fn(engine=engine or "")
            if r is not None:
                return bool(r)
        except Exception:   # 新接口口径不同（参数个数/返回结构）：不赌，回到下面按环境变量查
            pass
    names = _blocked_cli_names()
    if not names:
        return False
    try:
        cli = places.cli_of(engine or "")
    except Exception:
        cli = engine or ""
    return os.path.basename(str(cli or "")).strip().strip("'\"").lower() in names


def _query_engine_result(engine, wait_s=None):
    """叫启动脚本 --quota，返回 (状态, 额度)：ok=退出 0 且 JSON 合法；no_interface=没写 --quota 或按约定退 3；
    failed=超时、其它非零、坏 JSON 或结构不对；blocked=命中的本机 CLI 被策略挡住（不执行、不读它的家目录）。
    不打印它的输出。"""
    script = engine_script(engine)
    if not script:
        return "no_interface", None
    if blocked_local_cli(engine):
        return "blocked", None   # 前置短路：--quota 子进程和 ~/.<cli> 一概不碰
    try:
        with open(script, encoding="utf-8", errors="replace") as f:
            body = f.read(200000)
    except OSError:
        return "failed", None
    if "--quota" not in body:
        return "no_interface", None
    if wait_s is None:
        try:
            wait_s = float(os.environ.get("FAC_QUOTA_TIMEOUT", "20"))
        except ValueError:
            wait_s = QUERY_WAIT
    if wait_s <= 0:
        wait_s = QUERY_WAIT
    env = dict(os.environ)
    proc = None
    try:
        proc = subprocess.Popen([script, "--quota"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, env=env, start_new_session=True)
        try:
            out, _ = proc.communicate(timeout=wait_s)
        except subprocess.TimeoutExpired:
            _kill_group(proc)
            return "failed", None
        if proc.returncode == 3:
            return "no_interface", None
        if proc.returncode != 0:
            return "failed", None
        txt = (out or b"").decode("utf-8", "replace").strip()
        if not txt or "\n" in txt:
            return "failed", None
        obj = json.loads(txt)
    except (OSError, ValueError, Exception):
        if proc is not None and proc.poll() is None:
            _kill_group(proc)
        return "failed", None
    q = validate_quota(obj)
    if q is None:
        return "failed", None
    return "ok", q


def query_engine(engine, wait_s=None):
    """叫启动脚本 --quota；查不了（没实现、非零、超时、坏 JSON）返回 None。不打印它的输出。"""
    status, q = _query_engine_result(engine, wait_s)
    return q if status == "ok" else None


def _append_hist(engine, q, ts):
    try:
        row = {"t": ts, "windows": [{"name": w["name"], "used_pct": w["used_pct"], "resets_at": w["resets_at"]} for w in q.get("windows") or []]}
        p = quota_hist_path(engine)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        lines = []
        try:
            with open(p, encoding="utf-8") as f:
                lines = f.read().splitlines()[-120:]
        except OSError:
            pass
        lines.append(json.dumps(row, ensure_ascii=False, separators=(",", ":")))
        _atomic_write(p, "\n".join(lines[-120:]) + "\n")
    except OSError:
        pass


def refresh_engine(engine, now=None, force=False):
    """到 10 分钟才查；成功写 quota/<engine>.json，失败不影响派活。"""
    now = time.time() if now is None else now
    try:
        interval = float(os.environ.get("FAC_QUOTA_REFRESH_S", str(QUOTA_REFRESH)))
    except ValueError:
        interval = float(QUOTA_REFRESH)
    if interval < 0:
        interval = float(QUOTA_REFRESH)
    last = quota_last_path(engine)
    if not force:
        try:
            fresh_last = now - os.path.getmtime(last) < interval
        except OSError:
            fresh_last = False
        qp = quota_path(engine)
        if fresh_last:
            try:
                # 额度结果文件被换成旧的（过期）：仍当作该查了，不能因为上次尝试还新就不查
                if now - os.path.getmtime(qp) <= interval:
                    return read_quota(engine, now)
            except OSError:
                return read_quota(engine, now)
    p = None
    try:
        p = engine_script(engine)
        if p:
            try:
                with open(p, encoding="utf-8", errors="replace") as f:
                    if "--quota" not in f.read(200000):
                        p = None
            except OSError:
                p = None
    except OSError:
        p = None
    if p:
        q = query_engine(engine)
        if q is not None:
            _persist_quota(engine, q, now)
        else:
            _touch_quota_last(engine, now)
    else:
        _touch_quota_last(engine, now)
    return read_quota(engine, now)


def query_quota(engine, wait_s=None):
    return query_engine(engine, wait_s)


def refresh_quota(engine, now=None, force=False):
    return refresh_engine(engine, now, force)


def cooldown_path(engine):
    return os.path.join(fac_home(), "cooldown", str(engine))


def is_cooldown_file(name):
    """cooldown/ 里哪些条目是某家的冷却文件：跳过 recovered.log、隐藏文件、*.tmp/含 .tmp 的临时文件、
    免费单飞占位 *.solo-trial、免费额度阶梯计数 *.free-streak / 首试通过标记 *.ok（它不是工人；现在存在 free-streak/，这里再拦一道）。
    quota.py、dispatch.py、report.py、board.py 扫这个目录时统一用它，别把日志/占位/计数当工人列出来。"""
    if not isinstance(name, str) or not name:
        return False
    return not (name == RECOVERED_LOG or name.startswith(".") or ".tmp" in name or name.endswith(".log")
                or name.endswith(".solo-trial") or name.endswith(".free-streak") or name.endswith(".ok"))


def cooldown_engines():
    """cooldown/ 目录里的引擎名（只留 is_cooldown_file 认的文件，按名字排序）。"""
    d = os.path.join(fac_home(), "cooldown")
    try:
        names = os.listdir(d)
    except OSError:
        return []
    out = []
    for n in sorted(names):
        if not is_cooldown_file(n):
            continue
        p = os.path.join(d, n)
        try:
            if os.path.isfile(p) and not os.path.islink(p):
                out.append(n)
        except OSError:
            continue
    return out


def _cool_reason(reason):
    s = re.sub(r"[\t\r\n]+", " ", str(reason or "")).strip()
    return s or "额度用完"


def _bad_cooldown_engine(engine):
    return (not isinstance(engine, str) or not re.match(r"^[A-Za-z0-9][A-Za-z0-9._-]*$", engine)
            or ".." in engine or engine == RECOVERED_LOG)


def parse_cooldown_until(spec, now=None):
    """冷却到什么时候：30m/6h/2d/纯整数秒/Unix epoch/ISO 时间；认不出返回 None。"""
    now = time.time() if now is None else float(now)
    s = str(spec or "").strip()
    if not s:
        return None
    m = re.match(r"^(\d+)\s*([smhdw]?)$", s, re.I)
    if m:
        n = int(m.group(1))
        if n <= 0:
            return None
        u = m.group(2).lower()
        if not u:
            return n if n >= 1000000000 else int(now + n)
        mult = {"s": 1, "m": 60, "h": 3600, "d": 86400, "w": 604800}[u]
        return int(now + n * mult)
    m = re.match(r"^(\d+)\s*(秒|分钟|分|小时|时|天|周)$", s)
    if m:
        n = int(m.group(1))
        if n <= 0:
            return None
        mult = {"秒": 1, "分钟": 60, "分": 60, "小时": 3600, "时": 3600, "天": 86400, "周": 604800}[m.group(2)]
        return int(now + n * mult)
    ts = parse_iso(s)
    if ts is not None:
        return int(ts)
    return None


def _free_day_trip_threshold():
    """FAC_FREE_DAY_TRIP：同一 UTC 日免费引擎累计限流到几次算用坏（缺省 2）；非法值回退 2。"""
    raw = (_cfg("FAC_FREE_DAY_TRIP") or "").strip()
    try:
        n = int(raw)
    except (TypeError, ValueError):
        return 2
    return n if n >= 1 else 2


def _free_day_count_path(engine):
    return os.path.join(fac_home(), "free-streak", str(engine))


def _free_day_utc(now):
    return time.strftime("%Y-%m-%d", time.gmtime(now))


def _free_day_state(engine):
    """读 free-streak/<eng>：返回 (日期, 次数, last_until)；老 2 列格式没有 last_until 时返回空串。"""
    if not engine or _bad_cooldown_engine(str(engine)):
        return "", 0, ""
    try:
        with open(_free_day_count_path(engine), encoding="utf-8", errors="replace") as f:
            parts = f.read().split()
        if len(parts) >= 2:
            return parts[0], max(0, int(parts[1])), (parts[2] if len(parts) >= 3 else "")
    except (OSError, ValueError):
        pass
    return "", 0, ""


def _free_day_count(engine, now):
    day, count, _last = _free_day_state(engine)
    return count if day and day == _free_day_utc(now) else 0


@contextlib.contextmanager
def _free_day_lock(engine):
    """免费当日计数的读改写锁（和文件同目录的隐藏 .lock，flock 串行）；拿不到锁 yield False。"""
    lock = None
    try:
        path = _free_day_count_path(engine)
        d = os.path.dirname(path)
        os.makedirs(d, exist_ok=True)
        lock = open(os.path.join(d, "." + os.path.basename(path) + ".lock"), "a+", encoding="utf-8")
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
    except OSError:
        if lock is not None:
            try:
                lock.close()
            except OSError:
                pass
        lock = None
    try:
        yield lock is not None
    finally:
        if lock is not None:
            try:
                fcntl.flock(lock.fileno(), fcntl.LOCK_UN)
            except OSError:
                pass
            try:
                lock.close()
            except OSError:
                pass


def _cooldown_row(engine, now):
    """读 cooldown/<eng>：返回 (until, reason)；兼容只有时间戳的 1 列旧文件（reason 空）。
    until 为 0 表示无效/过期。"""
    try:
        with open(cooldown_path(engine), encoding="utf-8", errors="replace") as f:
            row = f.read().split(None, 1)
        t = int(float(row[0]))
        reason = row[1].strip() if len(row) > 1 else ""
    except (OSError, ValueError, IndexError, OverflowError):
        return 0, ""
    if not (now < t < now + 691200):
        return 0, ""
    return t, reason


def _valid_cooldown_until(engine, now):
    until, _ = _cooldown_row(engine, now)
    return until


# cooldown/<eng> 的原因里哪些不是“免费额度限流”：免费日计数（free-streak/<eng>）只数真的限流，工人故障、手动冷却不数。
# 按写方的格式认，不按裸子串认：
#  - enginefault.record_failure 落盘是「<kind>：<详情>」（kind 取 enginefault.FAULT_KINDS 全集：下架/登录失效/上游故障/起不来/timeout_zero），
#    只认这个前缀。接在更早那份原因后面的「<旧原因>；<kind>：<详情>」不由这里定：那时 until 取的是旧的那份，算不算早由旧原因记过了。
#  - 其余几个标识按整词认（402、timeout、manual 前后不挨着字母数字）：裸子串会把详情里的时间戳（…1734983402）当成非额度，
#    真的限流反而不计数。
_FAULT_KIND_PREFIXES = tuple(k + "：" for k in enginefault.FAULT_KINDS)
_NON_QUOTA_TOKEN_RE = re.compile(
    r"(?i)(?<![0-9a-z_])(?:402|timeout|manual)(?![0-9a-z_])"
    r"|engine[_-]fault|billing|wallet|payment[_\s]required|超时|手动"
)


def _cooldown_is_non_quota(reason):
    """这份冷却的原因是不是工人故障/手动冷却（不是免费额度限流）。
    落盘时（write_cooldown）和读到别人直接写的文件时（_sync_free_cooldown_streak）都走这一个判断，两条路口径一致。"""
    s = (reason or "").strip()
    if not s:
        return False
    return s.startswith(_FAULT_KIND_PREFIXES) or bool(_NON_QUOTA_TOKEN_RE.search(s))


def _sync_free_cooldown_streak(engine, now=None):
    """免费引擎落盘 cooldown/<eng> 后，把 free-streak/<eng> 同步成 3 列并幂等计数：
    fac 直接写 cooldown、opencode-run.py 或 write_cooldown 写的都算；同一 until 重复读取绝不双计；
    兼容老 2 列 YYYY-MM-DD <count>，跨 UTC 日从 1 重新数。"""
    now = time.time() if now is None else float(now)
    if not engine or _bad_cooldown_engine(str(engine)):
        return 0
    until, reason = _cooldown_row(engine, now)
    if not until:
        return 0
    if cost_of(engine) != "免费":
        return 0
    if _cooldown_is_non_quota(reason):
        return _free_day_count(engine, now)
    day_now = _free_day_utc(now)
    with _free_day_lock(engine) as locked:
        if not locked:
            return _free_day_count(engine, now)
        day, count, last_until = _free_day_state(engine)
        if last_until == str(until):
            return count if day == day_now else 0
        n = count + 1 if day == day_now else 1
        try:
            _atomic_write(_free_day_count_path(engine), "%s %d %d\n" % (day_now, n, until))
        except OSError:
            return count if day == day_now else 0
        return n


def free_day_tripped(engine, now=None):
    """这个免费引擎今天（UTC）累计限流次数到门槛了吗？阈值 FAC_FREE_DAY_TRIP 缺省 2，非法值回退 2。
    读之前先按 cooldown/<eng> 幂等同步一次，fac 直接落盘的冷却也算数。"""
    now = time.time() if now is None else float(now)
    _sync_free_cooldown_streak(engine, now)
    return _free_day_count(engine, now) >= _free_day_trip_threshold()


def _bump_free_day_count(engine, now, until=None):
    if not engine or _bad_cooldown_engine(str(engine)):
        return 0
    day_now = _free_day_utc(now)
    with _free_day_lock(engine) as locked:
        if not locked:
            return 0
        day, count, _last = _free_day_state(engine)
        n = count + 1 if day == day_now else 1
        text = "%s %d" % (day_now, n)
        if until is not None:
            text += " %d" % int(until)
        try:
            _atomic_write(_free_day_count_path(engine), text + "\n")
        except OSError:
            return 0
        return n


def _mark_free_day_until(engine, now, until):
    """write_cooldown(count_free=False) 用：不累加计数，只记 last_until 防后续同步把它当新限流。"""
    if not engine or _bad_cooldown_engine(str(engine)):
        return 0
    day_now = _free_day_utc(now)
    until_i = int(until)
    with _free_day_lock(engine) as locked:
        if not locked:
            return 0
        day, count, last_until = _free_day_state(engine)
        if last_until == str(until_i):
            return count if day == day_now else 0
        n = count if day == day_now else 0
        try:
            _atomic_write(_free_day_count_path(engine), "%s %d %d\n" % (day_now, n, until_i))
        except OSError:
            return 0
        return n


def write_cooldown(engine, until, reason="", count_free=True):
    until_i = int(until)
    why = _cool_reason(reason)
    _atomic_write(cooldown_path(engine), "%d %s\n" % (until_i, why))
    if cost_of(engine) == "免费":
        now = time.time()
        # 原因是工人故障/手动冷却的也不数（和 _sync_free_cooldown_streak 同一判断）：只记 last_until，防止之后读到这份文件时当成新限流
        if count_free and not _cooldown_is_non_quota(why):
            _bump_free_day_count(engine, now, until_i)
        else:
            _mark_free_day_until(engine, now, until_i)
    _drop_solo_trial(engine)


def _read_recovered_lines():
    p = os.path.join(fac_home(), "cooldown", RECOVERED_LOG)
    try:
        with open(p, encoding="utf-8", errors="replace") as f:
            return p, f.read().splitlines()
    except OSError:
        return p, []


def _append_recovered(engine, reason, now):
    p, lines = _read_recovered_lines()
    iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now))
    lines.append("%s\t%s\t%s" % (iso, engine, _cool_reason(reason)))
    _atomic_write(p, "\n".join(lines[-RECOVERED_KEEP:]) + "\n")


def recent_recovered(now=None, window_s=3600):
    now = time.time() if now is None else float(now)
    _p, lines = _read_recovered_lines()
    out = []
    for line in reversed(lines[-RECOVERED_KEEP:]):
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        ts = parse_iso(parts[0])
        if ts is None or not (0 <= now - ts <= window_s):
            continue
        eng = parts[1].strip()
        if eng and eng not in out:
            out.append(eng)
    return out


def _free_solo_ttl():
    raw = (_cfg("FAC_FREE_SOLO_TTL_S") or "").strip()
    try:
        x = float(raw) if raw else float(FREE_SOLO_TTL_S)
    except (TypeError, ValueError):
        return float(FREE_SOLO_TTL_S)
    return x if math.isfinite(x) and x > 0 else float(FREE_SOLO_TTL_S)


def _solo_trial_path(engine):
    return os.path.join(fac_home(), "cooldown", str(engine) + ".solo-trial")


@contextlib.contextmanager
def _solo_trial_lock():
    """单飞占位的读写锁：多进程同时选人/探测时，检查与写入在同一把锁里做完。"""
    lf = None
    try:
        d = os.path.join(fac_home(), "cooldown")
        os.makedirs(d, exist_ok=True)
        lf = open(os.path.join(d, ".solo-trial.lock"), "a+", encoding="utf-8")
        fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
    except OSError:
        if lf is not None:
            try:
                lf.close()
            except OSError:
                pass
        lf = None
    try:
        yield
    finally:
        if lf is not None:
            try:
                fcntl.flock(lf.fileno(), fcntl.LOCK_UN)
            except OSError:
                pass
            try:
                lf.close()
            except OSError:
                pass


def _read_solo_trial_unlocked(engine):
    try:
        with open(_solo_trial_path(engine), encoding="utf-8", errors="replace") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    try:
        thawed = float(data.get("thawed"))
        claimed_at = float(data.get("claimed_at"))
        ttl = float(data.get("ttl"))
    except (TypeError, ValueError):
        return None
    if not (math.isfinite(thawed) and math.isfinite(claimed_at) and math.isfinite(ttl)):
        return None
    return {"thawed": thawed, "claimed_at": claimed_at, "ttl": ttl, "job": str(data.get("job") or "")}


def _drop_solo_trial_unlocked(engine):
    try:
        os.unlink(_solo_trial_path(engine))
    except OSError:
        pass


def _drop_solo_trial(engine):
    if not engine:
        return
    if not os.path.exists(_solo_trial_path(engine)):
        return
    with _solo_trial_lock():
        _drop_solo_trial_unlocked(engine)


def release_free_solo(engine, job=""):
    """释放己方刚写下、还没真正起进程的免费单飞占位；job 非空时只删这个活自己的占位，绝不误删别的活的。"""
    if not engine:
        return False
    p = _solo_trial_path(engine)
    with _solo_trial_lock():
        if not os.path.exists(p):
            return False
        if job:
            try:
                with open(p, encoding="utf-8", errors="replace") as f:
                    data = json.load(f)
            except (OSError, ValueError):
                return False
            if not isinstance(data, dict) or str(data.get("job") or "") != str(job):
                return False
        try:
            os.unlink(p)
        except OSError:
            return False
        return True


def _solo_trial_active_unlocked(engine, thawed, now, ttl, succeeded):
    """返回仍有效的同步占位 (claimed_at, 到期时刻)；成功、换了新解冻点、超 TTL 或文件坏了都当场清掉。"""
    p = _solo_trial_path(engine)
    data = _read_solo_trial_unlocked(engine)
    if data is None:
        if os.path.exists(p):
            _drop_solo_trial_unlocked(engine)
        return 0.0, 0.0
    stored_ttl = data["ttl"] if data["ttl"] > 0 else ttl
    end = data["claimed_at"] + stored_ttl
    if succeeded or abs(data["thawed"] - float(thawed)) > 2.0 or end <= now:
        _drop_solo_trial_unlocked(engine)
        return 0.0, 0.0
    return data["claimed_at"], end


def claim_free_solo(root, engine, now=None, job=""):
    """选人返回引擎前同步原子占位（返回 True 放行，False 表示已有一件在解冻首试，改派别家）。
    只在免费、无实时 --quota 窗口、解冻后还没跑通过首件时占位：解冻后过多久才来首件都算首试，一律当场占位；
    TTL 只管一份占位最长占多久，不限制“解冻后多久内来的才算首件”。首件成功或超 TTL 或新冷却会清掉旧占位。"""
    now = time.time() if now is None else float(now)
    if not engine:
        return True
    if not _free_without_quota_window(engine, now):
        return True
    ttl = _free_solo_ttl()
    with _solo_trial_lock():
        thawed = _thawed_at(engine, now)
        if not thawed:
            _drop_solo_trial_unlocked(engine)
            return True
        succeeded = _free_trial_succeeded_since(root, engine, thawed)
        active_at, active_end = _solo_trial_active_unlocked(engine, thawed, now, ttl, succeeded)
        if succeeded:
            return True
        if active_at > 0 and active_end > now:
            return False
        for x in _free_trial_active_starts(root, engine, thawed):
            if x + ttl > now:
                return False
        data = {"thawed": thawed, "claimed_at": now, "ttl": ttl, "job": str(job or "")}
        try:
            _atomic_write(_solo_trial_path(engine),
                          json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
        except OSError:
            return True
        return True


def _free_without_quota_window(engine, now=None):
    """免费且没有实时余量窗口：opencode 这种只报套餐、windows 为空，或压根查不了 --quota 的免费引擎。"""
    if cost_of(engine) != "免费":
        return False
    q = read_quota(engine, now)
    return not (isinstance(q, dict) and q.get("windows"))


def _thawed_at(engine, now):
    """这家额度冷却最近是哪一刻到期的。冷却文件还没被探测清掉时看文件里的到点；清掉后看 recovered.log。"""
    try:
        with open(cooldown_path(engine), encoding="utf-8", errors="replace") as f:
            row = f.read().split(None, 1)
        until = float(row[0])
        if until <= now:
            return until
        return 0.0
    except (OSError, ValueError, IndexError, OverflowError):
        pass
    _p, lines = _read_recovered_lines()
    for line in reversed(lines[-RECOVERED_KEEP:]):
        parts = line.split("\t")
        if len(parts) < 2 or parts[1].strip() != engine:
            continue
        ts = parse_iso(parts[0])
        if ts is not None and ts <= now:
            return float(ts)
    return 0.0


def _row_start_ts(row, keys):
    for k in keys:
        try:
            x = float(row.get(k) or 0)
        except (TypeError, ValueError):
            x = 0.0
        if x > 0:
            return x
    return 0.0


def _inflight_active(info):
    if info.get("launching"):
        return True
    try:
        pid = int(info.get("pid") or 0)
    except (TypeError, ValueError):
        pid = 0
    if pid <= 1:
        return False
    try:
        return bool(placing.process_alive(pid, info.get("proc_start", "")))
    except Exception:
        return False


def _free_trial_active_starts(root, engine, thawed):
    """解冻以后还活着/占着的免费引擎件，返回它们的开始时刻（没有时刻的按解冻点算，宁可多拦）。
    泵的 inflight 盖开工到登记占用之间，租约盖本机各项目；两边都看。"""
    starts = []
    if root:
        try:
            with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as f:
                st = json.load(f)
        except (OSError, ValueError):
            st = {}
        rows = (st.get("inflight") or {}) if isinstance(st, dict) else {}
        for info in rows.values():
            if not isinstance(info, dict) or info.get("engine") != engine:
                continue
            if not _inflight_active(info):
                continue
            ts = _row_start_ts(info, ("started", "ts"))
            if ts <= 0 or ts >= thawed - 2.0:
                starts.append(ts if ts > 0 else thawed)
    try:
        leases = placing.active_leases(placing.read_leases())
    except Exception:
        leases = []
    for row in leases:
        if row.get("engine") != engine:
            continue
        ts = _row_start_ts(row, ("ts", "started"))
        if ts <= 0 or ts >= thawed - 2.0:
            starts.append(ts if ts > 0 else thawed)
    return starts


def _free_streak_ok_path(engine):
    return os.path.join(fac_home(), "free-streak", str(engine) + ".ok")


def note_free_solo_ok(engine, now=None):
    """记下全机共享的免费首试通过时刻（原子写 <FAC_HOME>/free-streak/<engine>.ok）。
    写新冷却后旧标记早于新解冻点，按 >= thawed - 2.0 自然失效。"""
    if not engine or _bad_cooldown_engine(str(engine)):
        return False
    now = time.time() if now is None else float(now)
    try:
        _atomic_write(_free_streak_ok_path(engine), str(now) + "\n")
        return True
    except OSError:
        return False


def _free_streak_ok_since(engine, thawed):
    try:
        with open(_free_streak_ok_path(engine), encoding="utf-8", errors="replace") as f:
            raw = f.read().strip().split()
        if not raw:
            return False
        ts = float(raw[0])
    except (OSError, ValueError, IndexError):
        return False
    return math.isfinite(ts) and ts >= float(thawed) - 2.0


def _free_trial_project_roots(root):
    roots, seen = [], set()

    def add(p):
        p = str(p or "").strip()
        if not p or p.startswith("#"):
            return
        try:
            rp = os.path.realpath(p)
        except OSError:
            return
        if rp in seen or not os.path.isdir(rp):
            return
        seen.add(rp)
        roots.append(rp)

    add(root)
    try:
        with open(os.path.join(fac_home(), "dispatch", "projects"), encoding="utf-8", errors="replace") as f:
            for line in f:
                add(line)
    except OSError:
        pass
    return roots


def _free_trial_succeeded_in_root(root, engine, thawed):
    base = os.path.join(root, "_tmp", "factory")
    try:
        jobs = os.listdir(base)
    except OSError:
        return False
    for job in jobs:
        if job == "start-m2":
            continue   # 开工 M2 探针不是真派工，它的 out-*/rc=0 不能冒充免费首试跑通
        outdir = os.path.join(base, job, "out-" + str(engine or ""))
        cands = [outdir]
        try:
            old = os.path.join(outdir, "old")
            for name in os.listdir(old):
                cands.append(os.path.join(old, name))
        except OSError:
            pass
        for d in cands:
            p = os.path.join(d, "rc")
            try:
                stt = os.stat(p)
                if stt.st_mtime < thawed - 2.0:
                    continue
                with open(p, encoding="utf-8", errors="replace") as f:
                    raw = f.read().strip()
                if raw and int(float(raw)) == 0:
                    return True
            except (OSError, ValueError):
                continue
    return False


def _free_trial_succeeded_since(root, engine, thawed):
    """解冻后的首件试跑是不是已经正常跑通（out-<eng>/rc 写着 0，且是解冻后落盘的）。
    除当前项目外，还认全机共享通过标记 free-streak/<eng>.ok 与 dispatch/projects 登记的其他项目根。
    跑通一件就把单飞窗口收掉，后面恢复平时的并发；读不到、看不出算没跑通（拦截类缺省算拦）。"""
    if not engine:
        return False
    if _free_streak_ok_since(engine, thawed):
        return True
    for r in _free_trial_project_roots(root):
        if _free_trial_succeeded_in_root(r, engine, thawed):
            return True
    return False


def _free_solo_block(root, engine, now=None):
    """免费引擎解冻后的首件单飞试跑：首件还在跑、又没跑通也没过 TTL 时，第二件先不选这家。
    同时认选人时同步写的 .solo-trial 占位与泵 inflight + 租约，忙机还没落盘也不放第二件进来；
    首件一成功（out-<eng>/rc=0）、过 TTL 或写了新冷却就清掉旧占位，立刻恢复并发。
    解冻后过多久才来的首件都算首试（和 claim_free_solo 同一口径）。"""
    now = time.time() if now is None else float(now)
    if not _free_without_quota_window(engine, now):
        return "", 0
    thawed = _thawed_at(engine, now)
    if not thawed:
        _drop_solo_trial(engine)
        return "", 0
    ttl = _free_solo_ttl()
    succeeded = _free_trial_succeeded_since(root, engine, thawed)
    with _solo_trial_lock():
        active_at, active_end = _solo_trial_active_unlocked(engine, thawed, now, ttl, succeeded)
    if succeeded:
        return "", 0
    windows = []
    if active_at > 0 and active_end > now:
        windows.append((active_at, active_end))
    starts = _free_trial_active_starts(root, engine, thawed)
    # 解冻以后起来、这份占位还没过 TTL 的那件首试；跑通过一件的上面已经放行，不会把恢复并发的件当首试
    for x in starts:
        if x + ttl > now:
            windows.append((x, x + ttl))
    if not windows:
        return "", 0
    start, end = min(windows, key=lambda pair: pair[0])
    return ("{} 先不选：免费额度刚恢复，已有一件在单飞试跑，成了才恢复并发".format(engine),
            int(max(end, start + 1.0)))


def _touch_quota_last(engine, now):
    try:
        last = quota_last_path(engine)
        os.makedirs(os.path.dirname(last), exist_ok=True)
        with open(last, "a", encoding="utf-8"):
            pass
        os.utime(last, (now, now))
    except OSError:
        pass


def _persist_quota(engine, q, now):
    try:
        _atomic_write(quota_path(engine), json.dumps(q, ensure_ascii=False, separators=(",", ":")) + "\n")
        _append_hist(engine, q, now)
    except OSError:
        pass
    _touch_quota_last(engine, now)


def _probe_wait_s():
    raw = os.environ.get("FAC_QUOTA_TIMEOUT", "")
    try:
        x = float(raw) if raw else float(QUERY_WAIT)
    except (TypeError, ValueError):
        x = float(QUERY_WAIT)
    if x <= 0:
        x = float(QUERY_WAIT)
    return min(x, 5.0)


def probe_expired_cooldowns(now=None):
    """扫描到期的 cooldown/<引擎>：无接口（没 --quota 或退 3）到期复工；有接口的查一次，<95% 复工、
    仍 95%+ 续冷；超时/非 0 非 3/坏 JSON 只续冷不删冷却不记复工；每引擎至少隔 300 秒。"""
    now = time.time() if now is None else float(now)
    cd = os.path.join(fac_home(), "cooldown")
    try:
        names = sorted(os.listdir(cd))
    except OSError:
        return []
    out = []
    for name in names:
        if not is_cooldown_file(name):
            continue
        p = os.path.join(cd, name)
        if not os.path.isfile(p) or os.path.islink(p):
            continue
        try:
            with open(p, encoding="utf-8", errors="replace") as f:
                raw = f.read()
            parts = raw.split(None, 1)
            until = int(float(parts[0]))
        except (OSError, ValueError, IndexError, OverflowError):
            continue
        if until > now:
            continue
        key = (fac_home(), name)
        last = _PROBE_LAST.get(key)
        if last is not None and now - last < PROBE_COOLDOWN_S:
            continue
        _PROBE_LAST[key] = now
        reason = _cool_reason(parts[1] if len(parts) > 1 else "")
        # 三种结局分开：ok=查到额度；no_interface=没 --quota 或按约定退 3（到点就复工）；
        # failed=超时、非 0 非 3、坏 JSON（查询本身故障：绝不删冷却、绝不记复工，只续冷等下个周期）
        status, q = _query_engine_result(name, wait_s=_probe_wait_s())
        if status == "blocked":
            continue   # 本机 CLI 被策略挡住：不查、不撤冷却，等策略放开
        if status == "failed":
            until = int(now + PROBE_COOLDOWN_S)
            try:
                write_cooldown(name, until, reason, count_free=False)
            except OSError:
                pass
            out.append({"engine": name, "action": "probe_failed", "until": until, "reason": reason})
            continue
        if status == "ok":
            _persist_quota(name, q, now)
            _line, new_until, kind = quota_block_line(name, q, priority=True, now=now)
            if kind == "quota95":
                until = max(int(new_until) if new_until and new_until > now else 0, int(now + PROBE_COOLDOWN_S))
                try:
                    write_cooldown(name, until, reason)
                except OSError:
                    pass
                out.append({"engine": name, "action": "renewed", "until": until, "reason": reason})
                continue
        try:
            os.unlink(p)
        except OSError:
            pass
        try:
            _append_recovered(name, reason, now)
        except OSError:
            pass
        out.append({"engine": name, "action": "recovered", "until": 0, "reason": reason})
    return out


def _split_engine_names(raw):
    """按逗号/空格拆、去重；“none”是全关哨兵词，不是引擎名，混排时过滤掉。"""
    out = []
    for x in (raw or "").replace(",", " ").split():
        if x and x.lower() != NONE_ENGINE and x not in out:
            out.append(x)
    return out


def list_engines():
    """和 fac 的 engines() 同一份候选。FAC_ENGINES 定了（哪怕是空的）就只按它来，空或只有 none 就是一家都没装；
    环境变量没设时回退读本机 config（$FAC_HOME/config 的 FAC_ENGINES，非空才按它来）。
    none 全关时直接返回空列表，绝不回退去扫 engines/ 目录，也不把 none 当引擎名。"""
    if "FAC_ENGINES" in os.environ:
        return _split_engine_names(os.environ.get("FAC_ENGINES") or "")
    forced_cfg = _cfg("FAC_ENGINES")
    if forced_cfg:
        return _split_engine_names(forced_cfg)
    names = []
    for d, need_cmd in ((os.path.join(fac_home(), "engines"), False), (os.path.join(HERE, "engines"), True)):
        try:
            for n in sorted(os.listdir(d)):
                p = os.path.join(d, n)
                if not os.path.isfile(p) or not os.access(p, os.X_OK):
                    continue
                if need_cmd and not shutil.which(n):
                    continue
                if n not in names:
                    names.append(n)
        except OSError:
            pass
    return sorted(names)


def refresh_due(root=None):
    """泵每轮顺手查该查的（每 10 分钟一次）；查不到的照旧不影响派活。"""
    names = list_engines()
    for n in names:
        try:
            refresh_engine(n)
        except Exception:
            pass


def _cooling_clock(ts, now=None):
    """冷却恢复时刻：统一复用 enginefault.cooling_clock（跨过当天本地日期 MM-DD HH:MM，当天 HH:MM）。"""
    return enginefault.cooling_clock(ts, now)


def _cooling_text(engine, now=None):
    now = time.time() if now is None else now
    _sync_free_cooldown_streak(engine, now)
    try:
        with open(os.path.join(fac_home(), "cooldown", engine), encoding="utf-8") as f:
            row = f.read().split(None, 1)
        t = int(row[0])
        if now < t < now + 691200:
            why = row[1].strip() if len(row) > 1 else "额度用完"
            return "到 {} 恢复（{}）".format(_cooling_clock(t, now), why)
    except (OSError, ValueError, IndexError):
        pass
    fam = places.family(engine) if engine else ""
    if fam and fam != engine:
        try:
            ft = enginefault.active_fault_cooling(fam, now)
        except Exception:
            ft = None
        if ft:
            why = enginefault.compact(ft.get("reason") or "", 100)
            return "到 {} 恢复（{}{}）".format(_cooling_clock(ft["until"], now), ft.get("kind") or "上游故障", "：{}".format(why) if why else "")
    return ""


def _trial_active(engine):
    try:
        return bool(enginefault.trial_active(places.family(engine)))
    except Exception:
        return False


def near_limit_reason(engine, now=None):
    now = time.time() if now is None else now
    try:
        win = float(os.environ.get("FAC_NEAR_LIMIT_S", "1800"))
    except ValueError:
        win = 1800.0
    try:
        with open(os.path.join(fac_home(), "near-limit", engine), encoding="utf-8") as f:
            row = f.read().split()
        t = float(row[0])
        if now - win < t <= now + 300:
            return "最近一次限流，额度快用完，先让别家"
    except (OSError, ValueError, IndexError):
        pass
    return ""


def _fmt_reset(ts):
    return time.strftime("%H:%M", time.localtime(ts)) if ts else ""


def quota_reset_for(q, threshold, now=None):
    """这一家用到过 threshold 的窗口里，最早几点重置；查不到返回 0。"""
    ws = quota_windows(q, now)
    hits = [w["reset"] for w in ws if w["effective_used"] >= threshold]
    return min(hits) if hits else 0


def quota_block_line(engine, q, priority=False, now=None):
    """额度挡住这家时的一行原因（含几点重置）：(话, 恢复时刻, 类别)。不挡返回 ("", 0, "")。
    只有 100% 与停派线（缺省 95%）硬拦（标了优先/最前也一样，类别都是 "quota95"，下游 pinned_wait/long-cooled/patrol 都认）；
    警示线（缺省 85%）到停派线之间一律放行、照常派工——只由 select_engine 同档降权、report_line 打一行提示。
    窗口过了重置时刻按归零算。"""
    now = time.time() if now is None else now
    s = quota_summary(q, now)
    if not s:
        return "", 0, ""
    ex = exhausted_windows(q, now)
    if ex:
        until = max(w["reset"] for w in ex)
        names = "、".join(sorted({w["name"] for w in ex if w["name"]})) or "额度"
        at = "，{} 重置".format(_fmt_reset(until)) if until else ""
        return "{}：{} 已用 100%，额度用完，停派{}".format(engine, names, at), until, "quota95"
    stop = stop_pct()
    if s["max_used"] >= stop:
        until = quota_reset_for(q, stop, now)
        at = "，{} 重置".format(_fmt_reset(until)) if until else ""
        return "{}：额度用过 {}%，停派，等 {} 的额度恢复{}".format(engine, _fmt_pct(stop), engine, at), until, "quota95"
    return "", 0, ""


def _cooling_until(engine, now=None):
    now = time.time() if now is None else now
    try:
        with open(os.path.join(fac_home(), "cooldown", engine), encoding="utf-8") as f:
            row = f.read().split(None, 1)
        t = int(row[0])
        if now < t < now + 691200:
            return t
    except (OSError, ValueError, IndexError):
        pass
    fam = places.family(engine) if engine else ""
    if fam and fam != engine:
        try:
            ft = enginefault.active_fault_cooling(fam, now)
        except Exception:
            ft = None
        if ft:
            return int(ft.get("until") or 0)
    return 0


def engine_block_line(root, engine, role="", priority=False, author_fams=(), exclude_fams=(), capped=None, capped_why=None, now=None,
                      skip_soft=False):
    """一家现在为什么不能派：所有入口（fac next、泵的叫醒、dispatch status）共用这一处生成的话。
    返回 (整行, 类别, 恢复时刻)。能派返回 ("", "", 0)。
    按 cooling → trial → near → capped → solo → 额度 只报头一条；skip_soft=True 跳过近限流 near 这条软提醒，
    只拿来复核软提醒底下还压着什么硬阻塞（见 soft_only）。"""
    now = time.time() if now is None else now
    fam = places.family(engine)
    if role in JUDGE_ROLES and fam in author_fams:
        return "{}：写过这条分支，不能验自己的".format(engine), "author", 0
    if exclude_fams and fam in exclude_fams:
        return "{}：工人故障，这一件不能派它".format(engine), "fault", 0
    cw = _cooling_text(engine, now)
    if cw:
        _drop_solo_trial(engine)
        return "{} 先不选：{}".format(engine, cw), "cooling", _cooling_until(engine, now)
    if _trial_active(engine):
        return "{} 先不选：工人故障歇够后已有一件在试，成了才恢复".format(engine), "trial", 0
    nl = "" if skip_soft else near_limit_reason(engine, now)
    if nl:
        return "{} 先不选：{}".format(engine, nl), "near", 0
    if capped and engine in capped:
        why = (capped_why or {}).get(engine) or "同时上限满了（账号并发）"
        return "{} 先不选：{}".format(engine, why), "capped", 0
    solo, solo_until = _free_solo_block(root, engine, now)
    if solo:
        return solo, "solo", solo_until
    q = read_quota(engine, now)
    line, until, kind = quota_block_line(engine, q, priority=priority, now=now)
    if line:
        return line, kind, until
    return "", "", 0


SOFT_KINDS = ("near", "quota85")   # 软提醒：照常派工、只降权，不当硬阻塞（警示线不停派，名字跟 QUOTA_STALL_KINDS 同一套）


def soft_only(root, engine, line, kind, role="", priority=False, capped=None, capped_why=None, now=None):
    """engine_block_line 报的这一行是不是“只剩软提醒”（near / quota85，底下零硬阻塞）。
    它按次序只报头一条，软提醒排在 capped / solo / 额度前面，光看头一条会漏掉压在后面的硬阻塞：
    跳过软提醒再走一遍完整判定，底下压着 cooling / trial / capped / solo / quota95 哪个都算硬阻塞。
    select_engine 的 prefer 同家兜底与 has_alternative 共用这一处，别各写一遍。"""
    if not line or kind not in SOFT_KINDS:
        return False
    return not engine_block_line(root, engine, role=role, priority=priority, capped=capped,
                                 capped_why=capped_why, now=now, skip_soft=True)[0]


def _long_cooldown_s():
    raw = (_cfg("FAC_LONG_COOLDOWN_S") or "").strip()
    try:
        x = float(raw)
    except (TypeError, ValueError):
        return float(LONG_COOLDOWN_S)
    return x if math.isfinite(x) and x > 0 else float(LONG_COOLDOWN_S)


def _long_cooldown_fallback_on():
    v = (_cfg("FAC_LONG_COOLDOWN_FALLBACK") or "").strip().lower()
    return v not in ("off", "0", "false", "no", "关")


def _dyn_snapshot(root, now):
    if health_score is None:
        return None
    try:
        if not health_score.enabled():
            return None
        return health_score.build_snapshot(root=root, now=now)
    except Exception:
        return None


def _static_cap_of(engine):
    """静态账号并发上限：唯一真源在 placing.static_cap_limit（FAC_CAP_<工人> > WORKER_CAPS > 启动脚本头部
    “# 账号并发上限：N”）。都没有或非法返回 None。"""
    try:
        cap = placing.static_cap_limit(engine)
    except Exception:
        return None
    if cap is None:
        return None
    try:
        return int(cap)
    except (TypeError, ValueError):
        return None


def _dyn_caps(root, now=None, engines=None, snapshot=None):
    """把静态并发满和动态收缩后满的引擎并在一起：返回 (capped 列表, 动态阻塞原因表)。"""
    now = time.time() if now is None else now
    try:
        capped = list(placing.cap_full_engines())
    except Exception:
        capped = []
    reasons = {}
    try:
        leases = placing.active_leases(placing.read_leases())
    except Exception:
        leases = []
    names = list(engines) if engines is not None else list_engines()
    # 静态账号并发上限也照活跃租约数当场核（含启动脚本头部的“账号并发上限”）：满了在选人阶段就标 capped，
    # 让出给同家族空闲姐妹账号，不给 placing 拒放再回队的裂脑机会。
    for g in names:
        cap = _static_cap_of(g)
        if cap is None:
            continue
        try:
            running = placing.cap_count(g, leases)
        except Exception:
            running = 0
        if running >= cap and g not in capped:
            capped.append(g)
    if health_score is None:
        return capped, reasons
    try:
        if not health_score.enabled():
            return capped, reasons
        snap = snapshot if isinstance(snapshot, dict) else health_score.build_snapshot(root=root, now=now)
        for g in names:
            try:
                base = placing.static_cap_limit(g) if hasattr(placing, "static_cap_limit") else placing.cap_limit(g)
            except Exception:
                base = None
            eff = health_score.effective_cap(g, base, root=root, now=now, snapshot=snap)
            if eff is None:
                continue
            # 统一口径：动态并发上限永远不超过静态基础上限（min(static_cap, effective_cap)）
            try:
                eff = int(eff)
                if base is not None:
                    eff = min(int(base), eff)
            except (TypeError, ValueError):
                continue
            try:
                running = placing.cap_count(g, leases)
            except Exception:
                running = 0
            if running >= eff:
                why = "最近频繁限流，动态并发上限暂缩至 {}（在跑 {} 件）".format(eff, running)
                if g not in capped:
                    capped.append(g)
                if base is None or eff < int(base):
                    reasons[g] = why
    except Exception:
        pass
    return capped, reasons


def _health_rows(root, engines, now, snapshot=None):
    if health_score is None or not engines:
        return {}
    try:
        if not health_score.enabled():
            return {}
        return health_score.report(root=root, engines=list(engines), now=now, snapshot=snapshot)
    except Exception:
        return {}


QUOTA_STALL_KINDS = ("quota95", "quota85", "cooling", "near", "solo")
ONLY_THAT = "只有那家能做"   # 引擎行理由里写了它：真用完、在歇也等这一家，不换别家


def only_that(reason):
    """任务书引擎行的理由是不是“只有那家能做”。"""
    return ONLY_THAT in (reason or "")


def pinned_wait(root, role, engine, reason, now=None):
    """任务书点名“只有那家能做”的这一家现在要不要留着等它：到 95%、真在歇、或并发满了（含动态收缩）才等，
    返回 (话, 恢复时刻)；不用等（或没点名单家）返回 ("", 0)。fac next --job 的预览和泵派工前（pump.dispatch_one）
    都问这一处，两边说的才一样。"""
    if not engine or not only_that(reason):
        return "", 0
    now = time.time() if now is None else now
    capped, capped_why = _dyn_caps(root, now=now, engines=list_engines())
    line, kind, until = engine_block_line(root, engine, role=role, priority=True, capped=capped,
                                          capped_why=capped_why, now=now)
    if kind in ("quota95", "cooling", "capped") and line:
        return line, until
    return "", 0


def avoided_engine(root, engine):
    """这个项目的地址在 FAC_AVOID 里排掉了这家（带 @主机名的只对 origin 在那儿的项目生效）。泵和 fac next 同一个看法。"""
    ohost = _origin_host(root)
    for p in os.environ.get("FAC_AVOID", "").split():
        name, sep, host = p.partition("@")
        if sep and (not ohost or host.lower() != ohost):
            continue
        if places.avoid_matches(name, engine):   # 带档名只管它自己，不退到前缀那家（和 FAC_PREFER 同一个判法）
            return True
    return False


def wait_line(line):
    """等额度的一行话：泵的留队原因、fac next 的预览、泵自己常驻时打的那行都用这一个写法。"""
    return "{}：{}".format(WAIT_WHY, line)


WAIT_WHY = "等额度恢复"


def unavailable_reasons(root, role="", typ="", priority=False, job_thing="", authors=(), exclude_fams=(), now=None):
    """逐家说清为什么现在派不了（fac next 的 stderr、泵的叫醒、fac dispatch status 用同一批话）。
    返回 {"installed": [...], "items": [{engine, line, kind, until}], "lines": [...]}。"""
    now = time.time() if now is None else now
    installed = list_engines()
    author_fams = set()
    for x in authors or []:
        f = places.family(x)
        if f:
            author_fams.add(f)
    exfams = set()
    for x in exclude_fams or ():
        f = places.family(x) if not isinstance(x, (list, tuple, set)) else ""
        if f:
            exfams.add(f)
        elif isinstance(x, (list, tuple, set)):
            for y in x:
                fy = places.family(y)
                if fy:
                    exfams.add(fy)
    capped, capped_why = _dyn_caps(root, now=now, engines=installed)
    items = []
    for g in installed:
        line, kind, until = engine_block_line(root, g, role=role, priority=priority, author_fams=author_fams,
                                              exclude_fams=exfams, capped=capped, capped_why=capped_why, now=now)
        if line:
            items.append({"engine": g, "line": line, "kind": kind, "until": until})
    return {"installed": installed, "items": items, "lines": [x["line"] for x in items]}


def authors_for_job(root, role, job="", brief="", st=None):
    """这件活（审查/验收）要避开的作者那组：改动作者、tally/out-*/泵状态里查全，和泵里 author_names 同一份。"""
    if role not in JUDGE_ROLES:
        return []
    meta = _brief_meta(brief) if brief else {}
    raw = []
    for x in (meta.get("author") or "").split():
        if x and x not in raw:
            raw.append(x)
    if st is None:
        try:
            with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as fh:
                st = json.load(fh)
        except (OSError, ValueError):
            st = {}
    for x in collect_authors(root, thing=_thing_of(job) if job else "", st=st if isinstance(st, dict) else {}, judge_job=job or ""):
        if x and x not in raw:
            raw.append(x)
    return raw


def _origin_host(root):
    if not root:
        return ""
    try:
        p = subprocess.run(["git", "-C", root, "remote", "get-url", "origin"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    u = (p.stdout or "").strip()
    u = re.sub(r"^[A-Za-z][A-Za-z0-9+.-]*://", "", u)
    u = re.sub(r"^[^/@]*@", "", u)
    return re.split(r"[:/]", u, 1)[0].lower()


def _host_matches(value, ohost):
    if "@" not in value:
        return True
    host = value.rsplit("@", 1)[1].lower()
    return bool(ohost) and host == ohost


def _tally_rows(root, tail=None):
    path = os.path.join(root, "_tmp", "factory", "tally.jsonl") if root else ""
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        return []
    if tail is not None:
        lines = lines[-tail:]
    rows = []
    for line in lines:
        try:
            r = json.loads(line)
        except ValueError:
            continue
        if isinstance(r, dict) and r.get("stall_min") is None:
            rows.append(r)
    return rows


def recent_counts(root, role):
    role_rows = [r for r in _tally_rows(root, 400) if r.get("role") == role][-24:]
    all_rows = _tally_rows(root, 60)
    counts = {}

    def one(eng, rows):
        fam = places.family(eng) if eng else ""
        exact = bool(places.same_family_marker(eng)) if eng else False
        n = 0
        for r in rows:
            e = r.get("engine") or ""
            if not e:
                continue
            if exact:
                if e == eng:
                    n += 1
            else:
                if e == fam or re.match(r"^" + re.escape(fam) + r"(-[a-z]+)?$", e):
                    n += 1
        return n

    return {eng: (one(eng, role_rows), one(eng, all_rows)) for eng in list_engines()}


def rework_return_reason(reason):
    """理由本身说明这是返工回原作者，不是用户显式点名。"""
    r = reason or ""
    return ("回原作者" in r) or ("返工" in r and "原作者" in r)


def _fmt_pct(x):
    s = "{:.1f}".format(float(x))
    return s[:-2] if s.endswith(".0") else s


def _family_recent_counts(root, role):
    role_rows = [r for r in _tally_rows(root, 400) if r.get("role") == role][-24:]
    all_rows = _tally_rows(root, 60)
    counts = {}
    for idx, rows in ((0, role_rows), (1, all_rows)):
        for r in rows:
            e = r.get("engine") or ""
            if not e:
                continue
            fam = places.family(e) or e
            pair = counts.setdefault(fam, [0, 0])
            pair[idx] += 1
    return {fam: (pair[0], pair[1]) for fam, pair in counts.items()}


def balance_family_engine(root, role, named, reason="", priority=False, now=None):
    """点名同一家族里更宽裕的兄弟账号：没有显式锁定单账号，且兄弟明显更好时替派并给出说明。"""
    now = time.time() if now is None else now
    out = {"engine": named or "", "note": "", "why": ""}
    if not named:
        return out
    if any(k in (reason or "") for k in SINGLE_ACCOUNT_REASONS):
        return out
    fam = places.family(named)
    if not fam:
        return out
    capped, capped_why = _dyn_caps(root, now=now, engines=list(dict.fromkeys(list_engines() + ([named] if named else []))))
    named_cost = cost_of(named)
    named_fast = named.endswith("-fast")
    sibs = [
        g for g in list_engines()
        if g != named and places.family(g) == fam
        and cost_of(g) == named_cost
        and (named_fast or not g.endswith("-fast"))
    ]
    if not sibs:
        return out
    counts = recent_counts(root, role)
    avail = []
    for g in sibs:
        if avoided_engine(root, g):
            continue
        line, _kind, _until = engine_block_line(root, g, role=role, priority=priority, capped=capped, capped_why=capped_why, now=now)
        if line:
            continue
        q = read_quota(g, now)
        a, b = counts.get(g, (0, 0))
        avail.append({"engine": g, "summary": quota_summary(q, now), "a": a, "b": b})
    if not avail:
        return out
    known = [x for x in avail if x["summary"]]
    if known:
        known.sort(key=lambda x: (-x["summary"]["score"], x["summary"]["max_used"], x["a"], x["b"], x["engine"]))
        best = known[0]
    else:
        avail.sort(key=lambda x: (x["a"], x["b"], x["engine"]))
        best = avail[0]
    named_s = quota_summary(read_quota(named, now), now)
    named_line, named_kind, _until = engine_block_line(root, named, role=role, priority=priority, capped=capped, capped_why=capped_why, now=now)
    named_bad = bool(named_line) and named_kind in ("cooling", "near", "capped", "quota85", "quota95", "trial")
    na, nb = counts.get(named, (0, 0))
    switch = bool(named_bad)
    if not switch and named_s and named_s["max_used"] >= warn_pct():
        # 过警示线未硬阻断：只能切给用量严格更低的兄弟；用量相等或更高时留在原账号，避免把 pi2(86.4%) 反换到 pi(94.8%)。
        # best 额度查不到时沿用原规则（没有更低证据，仍让开高占比的点名账号）。
        switch = (not best["summary"]) or best["summary"]["max_used"] < named_s["max_used"]
    if not switch and named_s and best["summary"]:
        switch = round(named_s["max_used"] - best["summary"]["max_used"], 6) >= FAMILY_BALANCE_DIFF
    # 点名账号健康且双方都查不到可量化额度：保留原账号吃满 KV 前缀缓存，不再按近期派工次数乒乓切走
    if not switch:
        return out
    if named_s and best["summary"]:
        note = "同家族均衡：{} 已用 {}% → 改派 {}（已用 {}%）".format(
            named, _fmt_pct(named_s["max_used"]), best["engine"], _fmt_pct(best["summary"]["max_used"]))
    elif named_s:
        note = "同家族均衡：{} 已用 {}% → 改派 {}（额度查不到）".format(
            named, _fmt_pct(named_s["max_used"]), best["engine"])
    elif best["summary"]:
        note = "同家族均衡：{} 额度查不到 → 改派 {}（已用 {}%）".format(
            named, best["engine"], _fmt_pct(best["summary"]["max_used"]))
    else:
        note = "同家族均衡：{} 近期派工 {} 次 → 改派 {}（{} 次）".format(named, na, best["engine"], best["a"])
    return {"engine": best["engine"], "note": note, "why": note}


def _last_free_family(root):
    rows = _tally_rows(root, 400)
    for r in reversed(rows):
        e = r.get("engine") or ""
        if e and cost_of(e) == "免费":
            return places.family(e)
    return ""


def free_failed_families(root, thing):
    out = set()
    if not root or not thing:
        return out
    p = os.path.join(root, "_tmp", "factory", thing, "free-failed")
    try:
        with open(p, encoding="utf-8") as f:
            for line in f:
                for x in line.split():
                    if x:
                        out.add(places.family(x))
    except OSError:
        pass
    return out


def mark_free_failure(root, thing, engines):
    """免费的做砸一次（不是工人自己的毛病，或验收没过）：记下来，下一次同一件活升给订阅的。"""
    if not root or not thing:
        return []
    fams = []
    for e in engines or []:
        if e and cost_of(e) == "免费":
            f = places.family(e)
            if f not in fams:
                fams.append(f)
    if not fams:
        return []
    p = os.path.join(root, "_tmp", "factory", thing, "free-failed")
    try:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        old = []
        try:
            with open(p, encoding="utf-8") as f:
                old = f.read().split()
        except OSError:
            pass
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(sorted(set(old) | set(fams))) + "\n")
    except OSError:
        pass
    return fams


def _thing_of(job):
    for suf in ("-审查", "-验收", "-accept", "-review"):
        if job.endswith(suf):
            return job[: -len(suf)]
    return job


def _branch_key_from_wt(wt):
    if not wt:
        return ""
    try:
        p = subprocess.run(["git", "-C", wt, "symbolic-ref", "-q", "--short", "HEAD"], capture_output=True, text=True, timeout=5)
        b = (p.stdout or "").strip()
        if b:
            return b.replace("/", "-")
        p = subprocess.run(["git", "-C", wt, "rev-parse", "--abbrev-ref", "HEAD"], capture_output=True, text=True, timeout=5)
        b = (p.stdout or "").strip()
        if b:
            return b.replace("/", "-")
    except (OSError, subprocess.TimeoutExpired):
        pass
    return ""


def _is_judge_dir(root, j):
    """这个 _tmp/factory/<j> 目录是不是验收/审查目录（里面的 out-* 是验收/审查人的，不能当作者）。"""
    if not root or not j:
        return False
    base = os.path.join(root, "_tmp", "factory", j)
    if os.path.isfile(os.path.join(base, "accept.tsv")):
        return True
    try:
        if any(n.startswith("evidence-") for n in os.listdir(base)):
            return True
    except OSError:
        pass
    for bp in (os.path.join(base, "brief.md"), os.path.join(root, ".factory", "queue", j, "brief.md")):
        if os.path.isfile(bp):
            if (_brief_meta(bp).get("role") or "") in JUDGE_ROLES:
                return True
    return False


def _author_rc(row):
    v = row.get("rc") if isinstance(row, dict) else None
    if isinstance(v, bool) or v is None:
        return None
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return None


def _nonempty_file(path):
    try:
        return os.path.getsize(path) > 0
    except OSError:
        return False


# out-<eng>（含 old/*）里这些只是元数据/记账文件：零改动试探会带它们，不单独算实跑痕迹
_PROBE_META_FILES = {
    "round", "placement.json", "placement.txt", "placement.err", "place", "envfail", "cooldown",
    "ratelimit.txt", "quota-exhausted.txt", "engine-fault.txt", "not-sent",
    "stderr.txt", "raw.ndjson", "usage.json", "trajectory.json", "cpu_s",
    "elapsed_s", "session_id", "model.txt", "quota.txt", "relay.log", "load.txt",
    "evidence.sync", "deliver", "result.json", "stall.key", "stall.log",
    "handover.md", "placement.log", "form-collect.log", "fstep", "heartbeat",
    "remote-sweep.txt", "image-relay.log",
}

# 和 fac 的 cost_fail_kind 同一套：这几个标记出现在某一轮目录的顶层，说明那一轮是环境/额度/上游故障，不是工人自己跑出来的
_FAULT_MARKER_FILES = ("engine-fault.txt", "envfail", "quota-exhausted.txt", "cooldown")


def _tree_fault_marker(base):
    """这一轮目录的顶层有没有这一轮自己的环境/额度/上游故障标记（只看这一轮，不拿 old/ 里别的轮的）。"""
    return any(os.path.exists(os.path.join(base, fn)) for fn in _FAULT_MARKER_FILES)


def _round_dirs(old):
    """out-<eng>/old/ 下每一轮的历史目录（直接子目录，一轮一个；不跟随软链接）。"""
    try:
        names = sorted(os.listdir(old))
    except OSError:
        return []
    out = []
    for n in names:
        p = os.path.join(old, n)
        if os.path.isdir(p) and not os.path.islink(p):
            out.append(p)
    return out


def _round_verdict(base, skip_old=False):
    """只看一轮目录本身（顶层这一轮不伸进 old/*）是实跑、试探还是看不出：
    - "real"：rc/worker-rc 是 0，或有非空有效输出（stdout.txt/notes.md/steps 或其它非元数据文件）；
      非 0 非 75 的失败（worker/timeout/stopped）没有故障标记，或真留了输出或改动，都算实跑；
    - "probe"：没有实跑痕迹，只看得到 not-sent 或 rc==75；或 rc 非 0 非 75 且这一轮自己带着环境/额度/上游
      故障标记（engine-fault.txt、envfail、quota-exhausted.txt、cooldown）而一个字的输出都没有；
    - "none"：目录不在，或既没有实跑痕迹也没有 75/not-sent 凭据。"""
    if not os.path.isdir(base):
        return "none"
    root = os.path.normpath(base)
    marker = False
    failed_rc = False
    for dp, dirs, files in os.walk(base):
        dirs.sort()
        if skip_old and os.path.normpath(dp) == root:
            dirs[:] = [d for d in dirs if d != "old"]   # old/<round> 各自单独判，不混进顶层这一轮
        for fn in sorted(files):
            p = os.path.join(dp, fn)
            if fn == "not-sent":
                marker = True
                continue
            if fn in ("rc", "worker-rc", "remote.rc"):
                v = placing.read_uint(p, 1, None)
                if v is not None:
                    if v == 75:
                        marker = True
                    elif v != 0:
                        failed_rc = True   # 先记着：看完整轮有没有实跑输出/改动再定
                    else:
                        return "real"
                continue
            if fn in _PROBE_META_FILES or fn.startswith(("snapshot-", "driver-", "fac-wip-")):
                continue
            if _nonempty_file(p):
                return "real"
    if failed_rc and _tree_fault_marker(base):
        # 真 fac run 退出时总会写 rc（非 75）：这一轮带着上游/环境/额度标记又零输出，是故障轮，不是工人写出来的
        return "probe"
    return "real" if failed_rc else ("probe" if marker else "none")


def _probe_tree_verdict(base):
    """看一个 out-<eng> 目录（连同 old/*）是实跑、试探还是看不出：顶层这一轮和 old/<round> 每一轮各自独立判，
    任何一轮是实跑就是实跑；每一轮都只是试探/上游故障（没有实跑痕迹）才判试探。
    详细判定见 _round_verdict。"""
    if not os.path.isdir(base):
        return "none"
    verdict = "none"
    roots = [base] + _round_dirs(os.path.join(base, "old"))
    for i, rd in enumerate(roots):
        v = _round_verdict(rd, skip_old=(i == 0))
        if v == "real":
            return "real"
        if v == "probe":
            verdict = "probe"
    return verdict


def _old_has_real_trace(old):
    """out-<eng>/old/ 里有旧轮实跑留下的东西（每一轮各自判，不是只有 not-sent 或 rc=75 的空壳）。"""
    return any(_round_verdict(p) == "real" for p in _round_dirs(old))


def _out_probe_only(outdir):
    """out-<eng>（连同 old/*）只有 not-sent 或 rc=75 的空壳、没有实跑痕迹：判为零改动试探。"""
    return _probe_tree_verdict(outdir) == "probe"


def _engine_out_verdict(root, jobs, engine):
    """某引擎在这些活上的 out-<eng> 合起来是实跑、纯试探还是看不出；任何一件实跑就算实跑。"""
    verdict = "none"
    for j in sorted(jobs or ()):
        v = _probe_tree_verdict(os.path.join(root, "_tmp", "factory", j, "out-" + str(engine or "")))
        if v == "real":
            return "real"
        if v == "probe":
            verdict = "probe"
    return verdict


def collect_authors(root, thing="", br="", wt="", extra="", st=None, judge_job=""):
    """写过这条分支的工人一组：改动作者（空格隔开）、tally/cost 里这条分支/这件活的作者记录、out-* 目录、泵状态。
    只有 rc=75 / not-sent 的零改动试探不算作者；同一引擎只要有一笔真跑过（非 75、rc=0 或留了输出）仍计入。
    真 tally.jsonl 不带 rc、泵也会在开工前把引擎写进 state.json：都要看 out-<eng>（含 old/*）有没有实跑痕迹再定。"""
    out = []

    def add(x):
        x = (x or "").strip()
        if x and x not in out:
            out.append(x)

    explicit = [x for x in (extra or "").split() if x]
    if explicit:
        # 任务书/命令行明写了改动作者：照写的算，不再拿 out-* 反推（验收人自己的输出目录也会在 out-* 里）
        for x in explicit:
            add(x)
        return out
    # 验收/审查活名没有 -验收/-审查 后缀时（如 a1），_thing_of(job)==job；它自己不是作者活，不能把它的 out-* 当作者
    if judge_job and thing == judge_job:
        thing = ""
    if wt and not br:
        br = _branch_key_from_wt(wt)
    wt_job = ""
    if wt:
        wbase = os.path.basename(os.path.normpath(wt))
        if wbase.startswith("wt-") and not wbase.startswith("wt-acc-"):
            wt_job = wbase[3:]
    if thing and not br:
        # 先看这件活自己的工作树实际在哪个分支；没有工作树时按 factory/<活名> 查 tally
        wtc = os.path.join(root, "_tmp", "wt-" + thing)
        if os.path.exists(os.path.join(wtc, ".git")):
            br = _branch_key_from_wt(wtc)
        if not br:
            br = "factory-" + thing
    jobs = set()
    author_jobs = set()
    order = []
    seen = {}

    def mark(eng, kind):
        eng = (eng or "").strip()
        if not eng:
            return
        if eng not in seen:
            seen[eng] = {"real": False, "probe": False, "unknown": False}
            order.append(eng)
        if kind in ("real", "probe", "unknown"):
            seen[eng][kind] = True

    real_ledger = set()   # tally/cost 里明确非 75 的实跑记录（state.json 预写的作者要拿这个或 out-<eng> 实跑痕迹兜底）

    def mark_row(row):
        rc = _author_rc(row)
        eng = (row.get("engine") or "").strip() if isinstance(row, dict) else ""
        fk = row.get("fail_kind") if isinstance(row, dict) else None
        fk = fk.strip().lower() if isinstance(fk, str) else ""
        is_probe = (rc == 75) or bool(row.get("not_sent")) or bool(row.get("not-sent"))
        if rc == 0:
            if eng:
                real_ledger.add(eng)
            mark(eng, "real")
        elif fk in UPSTREAM_FAIL_KINDS:
            # 环境/额度/限流/上游故障：这一笔不是工人自己写出来的，不算作者（out-<eng> 有实跑痕迹仍可翻案）
            mark(eng, "probe")
        elif is_probe:
            mark(row.get("engine"), "probe")
        elif rc is not None:
            # 真正的 worker/timeout/stopped 失败：工人真跑过，照旧算作者
            if eng:
                real_ledger.add(eng)
            mark(eng, "real")
        else:
            mark(row.get("engine"), "unknown")   # 真 tally 不带 rc：先记着，等 out-<eng> 判定

    for row in _tally_rows(root):
        if row.get("role") != "作者":
            continue
        rb = row.get("br") or ""
        rj = row.get("job") or ""
        hit = False
        if br and rb == br:
            hit = True
        if thing and (rj == thing or _thing_of(rj) == thing):
            hit = True
        if hit:
            mark_row(row)
            if rj:
                jobs.add(rj)
                author_jobs.add(rj)
    try:
        with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), encoding="utf-8") as f:
            cost_lines = f.read().splitlines()
    except OSError:
        cost_lines = []
    for line in cost_lines:
        line = line.strip()
        if not line:
            continue
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if not isinstance(row, dict) or row.get("ph", "end") != "end" or row.get("role") != "作者":
            continue
        rb = row.get("br") or ""
        rj = row.get("job") or ""
        hit = False
        if br and rb == br:
            hit = True
        if thing and (rj == thing or _thing_of(rj) == thing):
            hit = True
        if hit:
            mark_row(row)
            if rj:
                jobs.add(rj)
                author_jobs.add(rj)
    for cand_j in (thing, wt_job):
        if cand_j and cand_j != judge_job and not _is_judge_dir(root, cand_j):
            jobs.add(cand_j)
    for j in sorted(jobs):
        if j not in author_jobs and (j == judge_job or _is_judge_dir(root, j)):
            continue
        base = os.path.join(root, "_tmp", "factory", j)
        try:
            names = sorted(os.listdir(base))
        except OSError:
            names = []
        for n in names:
            if n.startswith("out-") and os.path.isdir(os.path.join(base, n)):
                outdir = os.path.join(base, n)
                v = _probe_tree_verdict(outdir)
                mark(n[4:], v if v in ("real", "probe") else "unknown")
    for eng in order:
        s = seen[eng]
        # 实跑痕迹算作者；没有 rc 的老记录只有在没有任何试探凭据（out-<eng>/old 里的 75/not-sent）时才算
        if s["real"] or (s["unknown"] and not s["probe"]):
            add(eng)
    state_list = []
    if st:
        state_list = list((st.get("author_engines") or {}).get(thing, []) or [])
        if thing:
            ae = (st.get("author_engine") or {}).get(thing, "")
            if ae:
                state_list.append(ae)
    # 只有已有 _tmp/factory 的真实工厂项目才拿 out-<eng>（含 old/*）和 tally/cost 实跑记录筛 state 预写引擎；
    # 没有 _tmp/factory 的纯内存状态夹具（如选人自检的临时 root）照旧保留 state_list 里的引擎
    has_fd = os.path.isdir(os.path.join(root, "_tmp", "factory"))
    for x in state_list:
        x = (x or "").strip()
        if not x or x in out:
            continue
        if has_fd:
            # 泵在开工前就写 state：同样要拿 out-<eng>（含 old/*）判定；out 不是实跑（只有试探或干脆没有 out）
            # 且 tally/cost 也没有这笔引擎非 75 的实跑记录时不算作者，免得泵预写 state 后 fac run 落 out 前就误封
            verdict = _engine_out_verdict(root, jobs | ({thing} if thing else set()), x)
            if verdict != "real" and x not in real_ledger:
                continue
        add(x)
    return out

def select_engine(root, role, typ="", nots=(), fast=False, priority=False, job_thing="", demote_free=(), no_single_fallback=False, authors=(), exclude_engines=(), *, estimate_lines=None, rework=False):
    """选人的唯一函数（fac next 和泵都调它）。返回 {"engine":..., "note":..., "why":...}; 选不出 engine 为空。
    nots 是别的排除（故障等），authors 是审查/验收要避开的作者那组；exclude_engines 只按具体引擎名排除
    （不连带同一家的姐妹账号——额度冷却按各自名字算）；原因话由 engine_block_line 统一生成。
    estimate_lines/rework 只在 FAC_PICK_MODE=efficiency 时用：大活与返工作者优先升给健康订阅，免费只接小活与新活。"""
    all_names = list_engines()
    ex_set = {str(x).strip() for x in exclude_engines or () if str(x).strip()}
    notfams = set()
    for x in nots or []:
        if not x:
            continue
        f = places.family(x)
        if f:
            notfams.add(f)
    authfams = set()
    for x in authors or []:
        if not x:
            continue
        f = places.family(x)
        if f:
            authfams.add(f)
    blockfams = set(notfams) | authfams
    cand = [g for g in all_names if places.family(g) not in blockfams and g not in blockfams and g not in ex_set]
    eff_authfams = set(authfams)
    # 审验点名按 #200 单家族机器照旧允许同家新会话；no_single_fallback 只拦多家族回退作者家
    if not cand and authfams and not (notfams - authfams) and (not no_single_fallback or role in JUDGE_ROLES):
        fams = {places.family(g) for g in all_names}
        if len(fams) == 1:
            cand = [g for g in all_names if g not in ex_set]
            eff_authfams = set()   # 只启用这一家、分支作者组（含历轮别家作者）盖住了它：照旧同家新会话，不报“不能验自己的”
    ohost = _origin_host(root)
    avoid_vals = [p for p in os.environ.get("FAC_AVOID", "").split() if _host_matches(p, ohost)]
    avoid_entries = [p.rsplit("@", 1)[0] for p in avoid_vals]
    def is_avoided(g):
        return any(places.avoid_matches(e, g) for e in avoid_entries)
    av = [g for g in cand if is_avoided(g)]
    msg = []
    if av:
        q = [g for g in cand if g not in av]
        if q:
            cand = q
            msg.append("这个项目不自动选：{}（FAC_AVOID 定的）".format(" ".join(av)))
        else:
            msg.append("FAC_AVOID 说不选{}，可是没有别家了，照旧选".format(" ".join(av)))
    if fast:
        q = []
        for g in list_engines():
            f = places.family(g) + "-fast"
            if any(places.avoid_matches(e, f) for e in avoid_entries) or places.family(f) in blockfams:
                continue
            if f in q or f in ex_set or not engine_script(f):
                continue
            q.append(f)
        if q:
            cand = q
        else:
            msg.append("没有能用的快速档，照常选")
            fast = False
    now = time.time()
    for g in all_names:
        _sync_free_cooldown_streak(g, now)
    warn, stop = quota_thresholds()
    snap = _dyn_snapshot(root, now)
    capped, capped_why = _dyn_caps(root, now, engines=all_names, snapshot=snap)
    fallback_note = ""
    # 异族审验（审查/验收/走查）：FAC_CROSS_FAMILY=prefer（缺省）下，异族立即可用就优先派异族；
    # 没有任何异族立即可用（短/长冷却、95%/100% 停派、并发满、近限流、试跑锁、单飞、故障冷却，或被排除完）
    # 且没禁同家回退时，0 秒退回作者家族里立即可用的同家新会话并注明 PREFER_FALLBACK_NOTE；
    # 作者家一家干净的都没有、只剩近限流 near / 警示线 quota85 软提醒（照常派工、只降权）的也在役，照样退回，
    # 软提醒底下还压着并发满 / 单飞 / 停派线 / 用尽的照硬阻塞算；
    # strict 保留原有长冷却（≥30m）才退回、短冷却一律返回空引擎带 until 等待的纪律。
    # prefer 下即便 cand 已被 exclude_engines 排除完（non_author 为空）也要能退回作者家的健康同家新会话。
    if role in JUDGE_ROLES and authfams and (cand or (cross_family_mode(root) == "prefer" and not no_single_fallback)):
        non_author = [g for g in cand if places.family(g) not in authfams and g not in authfams]
        long_s = _long_cooldown_s()
        waits = []   # (engine, kind, until, line)：真在等时间（冷却/额度）且能说出恢复时刻的那几家
        any_non_author_avail = False
        for g in non_author:
            line, kind, until = engine_block_line(root, g, role=role, priority=priority, capped=capped,
                                                  capped_why=capped_why, now=now)
            if not line:
                any_non_author_avail = True
            if line and kind in ("cooling", "quota95") and until and until > now:
                waits.append((g, kind, until, line))
        all_waiting = bool(non_author) and len(waits) == len(non_author)
        all_long = all_waiting and all((until - now) >= long_s - 1.0 for _g, _k, until, _line in waits)

        def waiting_result():
            # 全部非作者异族都在冷却/额度等待：不切回作者家族，也不把还在歇的异族放宽强派；
            # 返回空引擎并带上最早恢复的那家及恢复时刻，让上层等或换别处
            g0, kind0, until0, line0 = min(waits, key=lambda x: x[2])
            clock0 = enginefault.cooling_clock(until0, now)
            what = "冷却至" if kind0 == "cooling" else "额度恢复至"
            wmsg = "{}，等 {} {} {}".format(line0, g0, what, clock0)
            msg.append(wmsg)
            return {"engine": "", "note": "", "why": "\n".join(msg), "stderr": msg, "kinds": {}, "until": until0}

        def author_fallback_available(soft=False):
            # 作者家里能立即接活的同家新会话。soft=True（prefer）下只剩软提醒 near/quota85 的也算在役：
            # 先要完全没挡的 clean，一家都没有才退回只剩软提醒的；cooling/quota95/capped/trial/solo/fault
            # 这些硬阻塞不管哪条路都不进。near 排在 capped / solo / 额度前面、只报头一条，所以软提醒底下
            # 还压着并发满 / 单飞 / 停派线 / 用尽的照硬阻塞算（soft_only 跳过软提醒再走一遍完整判定），
            # 免得 cand 换成它、放宽那一步又派出去，或到最后才被单飞拦下、丢了恢复时刻（空引擎没 until）。
            clean, soft_ok = [], []
            for g in all_names:
                if g in ex_set:
                    continue
                if not (places.family(g) in authfams or g in authfams):
                    continue
                if places.family(g) in notfams or is_avoided(g):
                    continue
                line, kind, _until = engine_block_line(root, g, role="", priority=priority, capped=capped,
                                                        capped_why=capped_why, now=now)
                if not line:
                    clean.append(g)
                elif soft and soft_only(root, g, line, kind, priority=priority, capped=capped,
                                        capped_why=capped_why, now=now):
                    soft_ok.append(g)
            return clean or soft_ok

        cf_mode = cross_family_mode(root)
        if cf_mode == "strict":
            if all_waiting and not (all_long and _long_cooldown_fallback_on() and not no_single_fallback):
                return waiting_result()
            if all_long and _long_cooldown_fallback_on() and not no_single_fallback:
                author_avail = author_fallback_available()
                if author_avail:
                    cand = author_avail
                    eff_authfams = set()
                    fallback_note = LONG_COOLDOWN_NOTE
                    msg.append("{}：{}".format(fallback_note, " ".join(author_avail)))
        else:   # prefer（缺省）
            has_other_family = any(places.family(g) not in authfams for g in all_names)
            if not any_non_author_avail and has_other_family:
                if no_single_fallback:
                    if all_waiting:
                        return waiting_result()
                else:
                    author_avail = author_fallback_available(soft=True)
                    if author_avail:
                        cand = author_avail
                        eff_authfams = set()
                        fallback_note = PREFER_FALLBACK_NOTE
                        msg.append("{}：{}".format(fallback_note, " ".join(author_avail)))
                    elif all_waiting:
                        return waiting_result()
    ok = []
    why_by = {}
    kind_by = {}
    until_by = {}
    # 作者那组不派，也要逐家说清（不能验自己的）
    for g in all_names:
        if role in JUDGE_ROLES and places.family(g) in eff_authfams:
            line, kind, until = engine_block_line(root, g, role=role, priority=priority, author_fams=eff_authfams,
                                                   capped=capped, capped_why=capped_why, now=now)
            if line:
                why_by[g] = line
                kind_by[g] = kind
                until_by[g] = until
                msg.append(line)
    for g in cand:
        if g in why_by:
            continue
        line, kind, until = engine_block_line(root, g, role=role, priority=priority, capped=capped,
                                               capped_why=capped_why, now=now)
        if line:
            why_by[g] = line
            kind_by[g] = kind
            until_by[g] = until
        else:
            ok.append(g)
    for g in cand:
        if g in why_by and why_by[g] not in msg:
            msg.append(why_by[g])
    strict_ok = set(ok)   # 硬约束全过的这几家。下面没得选时还会放宽冷却、并发满再给一个：放宽来的不算“可用”，软亲和不认
    if not ok:
        solo_waits = [until_by.get(g, 0) for g in cand
                      if kind_by.get(g) == "solo" and until_by.get(g, 0) > now]
        q = []
        for g in cand:
            if _trial_active(g):
                continue
            if kind_by.get(g) == "solo":
                continue
            # 95%/100% 停派，不拿额度兜底（100% 用尽的绝不当成还有额度放出来）；冷却/最近限流/并发满照之前的额度兜底可以给一个
            qq = read_quota(g, now)
            s = quota_summary(qq, now)
            if quota_exhausted_until(qq, now):
                continue
            if s and s["max_used"] >= stop_pct():
                continue   # 停派线（缺省 95%）硬拦；警示线（缺省 85%）不拦，照常兜底派工
            q.append(g)
        # 放宽兜底：有非冷却候选（capped/near 等在役引擎）时只留它们，别让还在 cooling 的引擎（哪怕免费）
        # 压过并发暂满的引擎；全部都在冷却时优先最早恢复的那批（60 秒并列宽容，同批仍按原档位决胜），
        # 避免 5 小时冷却的免费引擎压过 20 分钟恢复的订阅引擎
        live = [x for x in q if kind_by.get(x) != "cooling"]
        if live:
            q = live
        elif q and solo_waits:
            # 有未避开的短 solo 候选在等首件试跑：绝不回退去派恢复更晚的 cooling 引擎，
            # 直接留空交由泵按 WAIT_STALL_KINDS 留队短等 solo_until
            solo_until = min(solo_waits)
            q = [x for x in q if kind_by.get(x) != "cooling" or (until_by.get(x, 0) > now and until_by[x] <= solo_until)]
        elif q:
            earliest = min((until_by.get(x, 0) for x in q if until_by.get(x, 0) > now), default=0)
            if earliest > 0:
                q = [x for x in q if until_by.get(x, 0) > now and until_by[x] <= earliest + 60]
        ok = q
    if not ok:
        return {"engine": "", "note": fallback_note, "why": "\n".join(msg), "stderr": msg, "kinds": kind_by}
    health_rows = _health_rows(root, ok, now, snapshot=snap)
    scores = {g: float(health_rows[g]["score"]) for g in ok if g in health_rows}

    def bad_in(tier_engines):
        if not scores or not tier_engines:
            return set()
        mx = max(scores.get(g, 100.0) for g in tier_engines)
        return {g for g in tier_engines if mx - scores.get(g, 100.0) >= HEALTH_DEMOTE_DIFF}

    def note_with_fb(note):
        return "{}：{}".format(fallback_note, note) if fallback_note else note

    mode = pick_mode()
    dyn_on = bool(health_score is not None and health_score.enabled())
    speeds = {}
    if dyn_on and role in ("作者", "审查", "验收"):
        for g in ok:
            try:
                speeds[g] = health_score.role_speed_tiebreak(g, role, root=root, now=now, snapshot=snap)
            except Exception:
                speeds[g] = {}

    def _speed_median(g):
        row = speeds.get(g) or {}
        if not row or row.get("neutral") or row.get("median_s") is None:
            return None
        try:
            return float(row["median_s"])
        except (TypeError, ValueError):
            return None

    def _tie_sort(items, primary_key, name_key):
        if not items or not dyn_on or not speeds:
            return sorted(items, key=lambda x: (primary_key(x), name_key(x)))
        base = sorted(items, key=lambda x: (primary_key(x), name_key(x)))
        out = []
        i = 0
        while i < len(base):
            j = i + 1
            k = primary_key(base[i])
            while j < len(base) and primary_key(base[j]) == k:
                j += 1
            block = base[i:j]
            # 锚定高分带：先按健康分降序（同分保留原名次），每轮取剩余最高分 top_s，只把
            # top_s - score < 8 的归入本轮平手带；带内仅按同角色净耗时中位数（样本>=5）轻权重
            # 平手排序，带外低分严格排在本带之后，绝不因速度反超高分（避免两两比较器非传递）。
            tie_diff = float(getattr(health_score, "ROLE_SPEED_TIE_DIFF", 8.0)) if health_score is not None else 8.0
            anchored = sorted(block, key=lambda x: (-float(scores.get(name_key(x), 100.0)), name_key(x)))
            while anchored:
                top_s = float(scores.get(name_key(anchored[0]), 100.0))
                band = [x for x in anchored if top_s - float(scores.get(name_key(x), 100.0)) < tie_diff]
                rest = [x for x in anchored if top_s - float(scores.get(name_key(x), 100.0)) >= tie_diff]
                band.sort(key=lambda x: (0, _speed_median(name_key(x))) if _speed_median(name_key(x)) is not None else (1, 0.0))
                out.extend(band)
                anchored = rest
            i = j
        return out

    counts = recent_counts(root, role)
    free_failed = set()
    if job_thing:
        free_failed |= free_failed_families(root, job_thing)
    for x in demote_free or []:
        free_failed.add(places.family(x))
    def fam_count(g):
        a, b = counts.get(g, (0, 0))
        return a, b
    roles = {}
    if dyn_on and mode == "efficiency" and not fast:
        for g in ok:
            try:
                roles[g] = health_score.role_effectiveness(g, role, root=root, now=now, snapshot=snap)
            except Exception:
                roles[g] = {}

    def eff_bad(g):
        return bool((roles.get(g) or {}).get("demote"))

    # FAC_PREFER 仍最先，但额度过警示线（非优先/最前）或动态健康分/分角色有效率明显劣化且有健康替代时让开
    if not fast:
        bad_ok = bad_in(ok) if dyn_on else set()
        mx_score = max((scores.get(g, 100.0) for g in ok), default=100.0) if scores else 100.0
        for p in os.environ.get("FAC_PREFER", "").split():
            if "=" not in p:
                continue
            k, q = p.split("=", 1)
            if not (k == role or (typ and k == typ)):
                continue
            if not _host_matches(q, ohost):
                continue
            entry = q.rsplit("@", 1)[0]
            if not entry:
                continue
            if engine_script(entry):
                fam = places.family(entry)
                targets = ([entry] if entry in ok else []) + [g for g in ok if g != entry and places.family(g) == fam]
            else:
                targets = [entry] if entry in ok else []
            for target in targets:
                tq = read_quota(target, now)
                s = quota_summary(tq, now)
                if s and s["max_used"] >= warn_pct() and not priority:
                    msg.append("{} 额度已用 {}%（过 {}% 警示线），{} 先不选：让别家".format(
                        target, _fmt_pct(s["max_used"]), _fmt_pct(warn_pct()), k))
                    continue
                if dyn_on and not priority and len(ok) > 1:
                    if target in bad_ok and any(g != target and g not in bad_ok for g in ok):
                        tscore = scores.get(target, 100.0)
                        diff = round(mx_score - tscore, 1)
                        msg.append("{} 健康分 {}（落后最优 {} 分 ≥ {}），{} 先不选：让别家".format(
                            target, _fmt_pct(tscore), _fmt_pct(diff), _fmt_pct(HEALTH_DEMOTE_DIFF), k))
                        continue
                    if mode == "efficiency" and eff_bad(target) and any(g != target and not eff_bad(g) for g in ok):
                        reff = roles.get(target) or {}
                        rate_pct = (reff.get("rate") or 0.0) * 100.0
                        min_pct = (reff.get("min_success") or 0.0) * 100.0
                        msg.append("{} {}有效率 {}%（{}/{}，低于 {}% 底线），{} 先不选：让别家".format(
                            target, role, _fmt_pct(rate_pct), reff.get("ok", 0), reff.get("n", 0), _fmt_pct(min_pct), k))
                        continue
                if not claim_free_solo(root, target, now=now, job=job_thing):
                    line, until = _free_solo_block(root, target, now)
                    if not line:
                        line = "{} 先不选：免费额度刚恢复，已有一件在单飞试跑，成了才恢复并发".format(target)
                    why_by[target] = line
                    kind_by[target] = "solo"
                    until_by[target] = until
                    msg.append(line)
                    ok = [x for x in ok if x != target]
                    continue
                a, b = fam_count(target)
                note = note_with_fb("{}   （{} 优先给它，FAC_PREFER 定的）".format(target, k))
                res = {"engine": target, "note": note, "why": note, "stderr": msg}
                if target in health_rows:
                    res["health"] = health_rows[target]
                if roles.get(target):
                    res["role_effectiveness"] = roles[target]
                if speeds.get(target):
                    res["role_speed"] = speeds[target]
                return res
    tiers = {"免费": [], "订阅": [], "按量": []}
    for g in ok:
        tiers[cost_of(g)].append(g)
    last_free = _last_free_family(root)
    def free_key(g):
        a, b = fam_count(g)
        fam = places.family(g)
        failed = 0 if fam not in free_failed and g not in free_failed else 1
        same = 1 if last_free and fam == last_free else 0
        return (failed, a, b, same, g)
    bad_free = bad_in(tiers["免费"])
    tiers["免费"].sort(key=lambda g: (free_key(g)[0], 1 if g in bad_free else 0, free_key(g)))
    healthy_free = [g for g in tiers["免费"] if places.family(g) not in free_failed and g not in free_failed]
    by_fam = {}
    for g in tiers["订阅"]:
        q = read_quota(g, now)
        s = quota_summary(q, now)
        a, b = fam_count(g)
        row = {"engine": g, "s": s, "a": a, "b": b, "fam": places.family(g) or g}
        by_fam.setdefault(row["fam"], []).append(row)
    fcounts = _family_recent_counts(root, role)
    fam_order = []
    sub_max = max((scores.get(g, 100.0) for g in tiers["订阅"]), default=100.0)
    for fam, rows in by_fam.items():
        known_rows = [x for x in rows if x["s"]]
        if known_rows:
            # 同家族代表先挑没过警示线的账号：85% 以后那家只做同档降权，别当代表
            known_rows = _tie_sort(known_rows, lambda x: (0 if x["s"]["max_used"] < warn else 1, -x["s"]["score"],
                                                         x["s"]["max_used"], x["a"], x["b"]), lambda x: x["engine"])
            rep = known_rows[0]
        else:
            rows = _tie_sort(rows, lambda x: (x["a"], x["b"]), lambda x: x["engine"])
            rep = rows[0]
        weight = 0.0
        for x in rows:
            if x["s"]:
                weight += max(0.01, (100.0 - x["s"]["max_used"]) / 100.0)
            else:
                weight += 1.0
        if weight <= 0:
            weight = 0.01
        fa, fb = fcounts.get(fam, (0, 0))
        demote = 0
        if rep["s"] and not priority:
            # 同档降权 3 级：过警示线（缺省 85%）最靠后，过 70% 次之，其余在前；先判高的那条线
            if rep["s"]["max_used"] >= warn:
                demote = 2
            elif rep["s"]["max_used"] >= SUB_DEMOTE_PCT:
                demote = 1
        fam_score = max(scores.get(x["engine"], 100.0) for x in rows) if scores else 100.0
        health_bad = 1 if (scores and sub_max - fam_score >= HEALTH_DEMOTE_DIFF) else 0
        load = fa / weight
        load_all = fb / weight
        known_rank = 0 if rep["s"] else 1
        score_key = -rep["s"]["score"] if rep["s"] else 0.0
        used_key = rep["s"]["max_used"] if rep["s"] else 0.0
        fam_order.append((demote, health_bad, load, load_all, known_rank, score_key, used_key, fa, fb, rep["engine"], rep))
    fam_order = _tie_sort(fam_order, lambda x: x[:-2], lambda x: x[-1]["engine"])
    tiers["订阅"] = [x[-1]["engine"] for x in fam_order]
    bad_sub_fam = {x[-1]["fam"]: x[1] for x in fam_order}
    bad_pay = bad_in(tiers["按量"])

    def warn_demote(g):
        """过警示线（缺省 85%、未到停派线）同档降权：同档里更宽裕的先上；标了优先/最前不降。"""
        if priority:
            return 0
        s = quota_summary(read_quota(g, now), now)
        return 1 if (s and s["max_used"] >= warn) else 0

    tiers["免费"] = _tie_sort(tiers["免费"],
                             lambda g: (free_key(g)[0], warn_demote(g), 1 if g in bad_free else 0, free_key(g)[:-1]),
                             lambda g: g)
    tiers["按量"] = _tie_sort(tiers["按量"],
                             lambda g: (1 if g in bad_pay else 0, warn_demote(g), fam_count(g)[0], fam_count(g)[1]),
                             lambda g: g)
    tiers["_eff"] = {}

    is_rework = bool(rework) or str(typ or "").strip().startswith("返工") \
        or str(typ or "").strip().lower().startswith("rework")
    try:
        est = int(estimate_lines) if estimate_lines is not None else None
    except (TypeError, ValueError):
        est = None
    prefer_sub_for_author = bool(role == "作者" and ((est is not None and est > free_max_lines()) or is_rework))
    order_groups = None
    if mode == "efficiency":
        # 效率优先：先稳态、再省钱，按量永远最后兜底。免费分三桶——达标的先上（小活/新活），
        # 免费池有效性差的整桶沉到最后与按量之前；订阅分健康/降级两桶，健康订阅接大活与返工。
        # 免费引擎同一 UTC 日累计限流到 FAC_FREE_DAY_TRIP 次且存在健康订阅时也沉到 free_bad（无健康订阅仍可兜底）。
        # 订阅全冷时按 free_size_held 回退免费（不烧按量），按量只在免费与订阅都接不了时才轮到。
        bad_fams = set(free_failed)
        sub_healthy, sub_degraded = [], []
        for g in tiers["订阅"]:
            if g in strict_ok and not eff_bad(g):
                sub_healthy.append(g)
            else:
                sub_degraded.append(g)
        free_front, free_held, free_bad = [], [], []
        for g in tiers["免费"]:
            fam = places.family(g)
            if fam in bad_fams or g in bad_fams or eff_bad(g):
                free_bad.append(g)
            elif prefer_sub_for_author:
                free_held.append(g)
            elif free_day_tripped(g, now) and sub_healthy:
                free_bad.append(g)
            else:
                free_front.append(g)
        order_groups = [free_front, sub_healthy, free_held, sub_degraded, free_bad, tiers["按量"]]
    else:
        order = ["免费", "订阅", "按量"]
        if free_failed and not healthy_free:
            order = ["订阅", "免费", "按量"]
    # 同项目软亲和（scripts/efficiency.py 的热表，FAC_AFFINITY_TTL 缺省 15 分钟）：硬约束都走完了才轮到它，只在同等可用里平手优先。
    # 作者活、这家 15 分钟内刚跑过同一项目、自己就排在头一档（同收费、额度没降权、免费档没失败过、此刻空闲）、均衡规则也不要求从它挪走，才换成它；
    # 它忙着、冷却、过停派线（缺省 95%）、被避开，上面就不在 strict_ok 里，照排序派别家，不等
    aff_ttl_min = int(max(1, round(efficiency.ttl() / 60))) if efficiency is not None else 15
    hot = efficiency.get_affinity(os.path.basename(os.path.abspath(root))) if efficiency is not None and role == "作者" and not fast else {}
    he = hot.get("engine") if hot.get("engine") in strict_ok else ""
    demoted = {x[-1]["fam"]: x[0] for x in fam_order}

    def health_bad_engine(g):
        if g in bad_free or g in bad_pay:
            return True
        return bool(bad_sub_fam.get(places.family(g) or g, 0))

    def stays_hot(a, b):
        """均衡规则不要求从热的那家 a 挪到排在最前的 b 才留它（和 balance_family_engine 同一把尺）：两家都查得到额度时，a 比之多用不满 5 个百分点；
        都查不到时保留热引擎 a 吃满 KV 前缀缓存（不再按近期件数乒乓）；一边有一边没有照留"""
        sa, sb = quota_summary(read_quota(a, now), now), quota_summary(read_quota(b, now), now)
        if sa and sb:
            return round(sa["max_used"] - sb["max_used"], 6) < FAMILY_BALANCE_DIFF
        if not sa and not sb:
            return True
        return True
    def warn_note(g):
        """警示线（缺省 85%）到停派线之间：照常派工，只在 stderr 留一句“主控该看一眼账”，绝不阻断。"""
        w, sp = quota_thresholds()
        s = quota_summary(read_quota(g, now), now)
        if s and w <= s["max_used"] < sp:
            msg.append("警示：{} 额度已用 {}%（过 {}% 警示线，同档降权后照常派工）".format(
                g, _fmt_pct(s["max_used"]), _fmt_pct(w)))

    if order_groups is None:
        order_groups = [tiers[t] for t in order]
    solo_blocked = set()
    for group in order_groups:
        if not group:
            continue
        tier = cost_of(group[0])
        g = group[0]
        tied = bool(he) and he in group
        if tied and tier == "免费":
            tied = free_key(he)[0] == free_key(g)[0] and warn_demote(he) == warn_demote(g)
            if tied and order_groups is not None and mode == "efficiency":
                tied = eff_bad(he) == eff_bad(g)   # 免费池有效率达标/不达标不同桶，不跨桶平手替换
        if tied and tier == "订阅":
            tied = demoted.get(places.family(he) or he, 0) == demoted.get(places.family(g) or g, 0)
            if tied and mode == "efficiency":
                tied = eff_bad(he) == eff_bad(g)
        if tied:
            tied = health_bad_engine(he) == health_bad_engine(g)
        if tied:
            tied = stays_hot(he, g)
        if tied:
            g = he
        for g in [g] + [x for x in group if x != g]:
            if g in solo_blocked:
                continue
            if not claim_free_solo(root, g, now=now, job=job_thing):
                solo_blocked.add(g)
                line, until = _free_solo_block(root, g, now)
                if not line:
                    line = "{} 先不选：免费额度刚恢复，已有一件在单飞试跑，成了才恢复并发".format(g)
                why_by[g] = line
                kind_by[g] = "solo"
                until_by[g] = until
                msg.append(line)
                continue
            a, b = fam_count(g)
            note = note_with_fb("{}   （最近的{}里派过 {} 次，各角色合计 {} 次；收费：{}{}）".format(
                g, role, a, b, cost_of(g), "；同项目 {} 分钟内刚在这家跑过，平手优先".format(aff_ttl_min) if tied else ""))
            res = {"engine": g, "note": note, "why": note, "stderr": msg}
            if g in health_rows:
                res["health"] = health_rows[g]
            if roles.get(g):
                res["role_effectiveness"] = roles[g]
            if speeds.get(g):
                res["role_speed"] = speeds[g]
            warn_note(g)
            return res
    return {"engine": "", "note": "", "why": note_with_fb(""), "stderr": msg}


def quota_eta_line(engine, w, now, hist):
    """按现在的用法哪天用完：有两次样本用差值，不然按窗口已经过了多少时间算。"""
    used = float(w["used_pct"])
    remain = max(0.0, 100.0 - used)
    rate = None
    name = w["name"]
    pts = []
    for row in hist:
        for x in row.get("windows") or []:
            if x.get("name") == name:
                t = _finite_num(row.get("t"))
                u = _finite_num(x.get("used_pct"))
                if t is not None and u is not None:
                    pts.append((t, u))
    if len(pts) >= 2:
        pts.sort()
        t0, u0 = pts[-2]
        t1, u1 = pts[-1]
        if t1 > t0:
            rate = (u1 - u0) / (t1 - t0)
    if rate is None:
        total = w.get("total")
        reset = w.get("reset")
        if total and reset:
            elapsed = total - max(0.0, reset - now)
            if elapsed > 60 and used > 0:
                rate = used / elapsed
    if rate is None or rate <= 0:
        return "按现在的用法用不完"
    if remain <= 0:
        return "现在已经用完"
    secs = remain / rate
    if secs > 365 * 86400:
        return "按现在的用法一年内用不完"
    eta = now + secs
    return "按现在的用法约 {} 用完".format(time.strftime("%m-%d %H:%M", time.localtime(eta)))


def _read_hist(engine):
    out = []
    try:
        with open(quota_hist_path(engine), encoding="utf-8") as f:
            for line in f.read().splitlines()[-120:]:
                try:
                    r = json.loads(line)
                except ValueError:
                    continue
                if isinstance(r, dict):
                    out.append(r)
    except OSError:
        pass
    return out


def _note_exhausted_cooldown(engine, until, reason, now=None):
    """展示时顺手把“额度用到 100%，等到重置”记进冷却账（和 fac run 收工写 cooldown 是同一份）：
    fac agents / fac dispatch status 的状态列据此标“冷却中”，不会把用尽的引擎标成“可用”；已有更晚的冷却不动。写不了不影响展示。"""
    now = time.time() if now is None else now
    if not engine or not until or until <= now or _bad_cooldown_engine(engine):
        return
    try:
        with open(cooldown_path(engine), encoding="utf-8") as f:
            old = int(float(f.read().split(None, 1)[0] or 0))
    except (OSError, ValueError, IndexError):
        old = 0
    if old >= until:
        return   # 已经在歇到更晚：不拿额度重置把长冷却改短
    try:
        write_cooldown(engine, until, reason)
    except OSError:
        pass


def report_line(engine, now=None):
    """一家一行：收费方式、每个窗口用了多少、几点重置、按现在的用法哪天用完。"""
    now = time.time() if now is None else now
    cost = cost_of(engine)
    q = read_quota(engine, now)
    parts = ["收费：{}".format(cost)]
    if not q:
        parts.append("额度：查不到")
        return "；".join(parts)
    if q.get("plan"):
        parts.append("套餐：{}".format(q["plan"]))
    ws = quota_windows(q, now)
    if not ws:
        parts.append("额度：无窗口")
    else:
        hist = _read_hist(engine)
        for w in ws:
            reset = time.strftime("%m-%d %H:%M", time.localtime(w["reset"]))
            parts.append("{} 已用 {:.1f}%，{} 重置，{}".format(w["name"], w["used_pct"], reset, quota_eta_line(engine, w, now, hist)))
    if "left_usd" in q:
        parts.append("余额 ${:.2f}".format(q["left_usd"]))
    ex = exhausted_windows(q, now)
    warn, stop = quota_thresholds()
    s = quota_summary(q, now)
    if ex:
        until = max(w["reset"] for w in ex)
        names = "、".join(sorted({w["name"] for w in ex if w["name"]})) or "额度"
        parts.append("额度用完 100%，停派{}".format("，{} 重置".format(_fmt_reset(until)) if until else ""))
        _note_exhausted_cooldown(engine, until, "{} 已用 100%，额度用完".format(names), now)
    elif s and s["max_used"] >= stop:
        until = quota_reset_for(q, stop, now)
        parts.append("额度已用 {:.1f}%（≥{}% 停派，等额度恢复{}）".format(
            s["max_used"], _fmt_pct(stop), "，{} 重置".format(_fmt_reset(until)) if until else ""))
    elif s and s["max_used"] >= warn:
        parts.append("警示：额度已用 {:.1f}%（≥{}% 同档降权，未停派）".format(s["max_used"], _fmt_pct(warn)))
    return "；".join(parts)


def _estimate_lines(value):
    """“预估：35 分 300 行”里的行数：认 flow.parse_estimate，认不出再退回正则。没写返回 None。"""
    text = (value or "").strip()
    if not text:
        return None
    try:
        import flow   # scripts/flow.py 和查任务书写法的是同一处，能不另写就不另写
        _m, lines, _why = flow.parse_estimate(text)
        if lines is not None:
            return int(lines)
    except Exception:
        pass
    m = re.search(r"(\d+)\s*行", text)
    return int(m.group(1)) if m else None


def _brief_meta(path):
    meta = {"engine": "", "reason": "", "type": "", "priority": False, "author": "", "role": "",
            "estimate_lines": None, "rework": False}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read(6000)
    except OSError:
        return meta
    lines = text.splitlines()
    if "<!-- 以下原任务书 -->" in text:
        meta["rework"] = True
    for i, line in enumerate(lines[:30]):
        if i >= 12 and not line.strip():
            break
        if line.startswith("角色："):
            meta["role"] = line[3:].strip().split()[0] if line[3:].strip() else ""
        elif line.startswith("类型："):
            meta["type"] = re.split(r"[\s。，,；;（(]", line[3:].strip())[0]
            if meta["type"].startswith("返工"):
                meta["rework"] = True
        elif line.startswith("预估："):
            meta["estimate_lines"] = _estimate_lines(line[3:])
        elif line.strip().lower().startswith("rework") or line.strip() == "# 返工":
            meta["rework"] = True
        elif line.startswith("引擎："):
            parts = line[3:].strip().split()
            if parts:
                meta["engine"] = parts[0]
                meta["reason"] = " ".join(parts[1:])
        elif line.startswith("改动作者："):
            meta["author"] = line[5:].strip()
        elif line.startswith("最前："):
            meta["priority"] = line[3:].strip() == "是"
        elif line.startswith("优先："):
            meta["priority"] = True
    return meta


def has_alternative(root, role, engine, brief="", wt="", job="", typ="", priority=False, extra_nots=()):
    """有别家能接这家活的额度吗？只按具体引擎名排除 engine 本身（同一家姐妹账号额度独立、未冷却照旧可替）；
    理由写“只有那家能做”的不换。候选还要经 engine_block_line 核一遍：冷却（含工人故障冷却）、100% 与
    停派线（缺省 95%）、并发满都不算能立即接活，返回空串，免得把另一家同样在歇的当替代者反复退 75；
    警示线（缺省 85%）只让同档排序降权、从不当成“接不了”。
    未点名审验遵循 FAC_CROSS_FAMILY=prefer|strict（默认 prefer 下异族暂不可用 0 秒回退健康同家，作者家只剩
    近限流 near 软提醒的也在役）；这条同家兜底里 near/quota85 只算软提醒，与 select_engine 同口径放行，
    免得 select_engine 刚放宽派出的同家候选在这里被弹回、又退 75；软提醒底下还压着并发满 / 单飞 / 停派线的
    不算只剩软提醒，照样弹回；
    点名审验（任务书写了 引擎：且带非空理由）按 #200 绝不回退作者家（单家族机器除外）；只写引擎名没写理由的按未点名算。"""
    meta = _brief_meta(brief) if brief else {}
    if "只有那家能做" in (meta.get("reason") or ""):
        return ""
    pinned_judge = bool(role in JUDGE_ROLES and meta.get("engine") and (meta.get("reason") or "").strip())
    auths = []
    if role in JUDGE_ROLES:
        extra = (meta.get("author") or "") + " " + (os.environ.get("FAC_AUTHOR") or "")
        auths = collect_authors(root, thing=_thing_of(job) if job else "", wt=wt, extra=extra, judge_job=job or "")
    nots = [x for x in (extra_nots or []) if x]
    res = select_engine(root, role, typ=typ or meta.get("type", ""), nots=nots, authors=auths,
                        priority=priority or meta.get("priority", False),
                        job_thing=_thing_of(job) if job else "", exclude_engines=[engine],
                        no_single_fallback=pinned_judge,
                        estimate_lines=meta.get("estimate_lines"), rework=meta.get("rework", False))
    alt = res.get("engine") or ""
    if not alt or alt == engine:
        return ""
    now = time.time()
    capped, capped_why = _dyn_caps(root, now=now, engines=list_engines())
    prio = priority or meta.get("priority", False)
    line, kind, _until = engine_block_line(root, alt, role=role, priority=prio, capped=capped, capped_why=capped_why, now=now)
    authfams = {places.family(x) for x in auths if x} if role in JUDGE_ROLES else set()
    # 未点名 prefer 的同家兜底（select_engine 已带 PREFER_FALLBACK_NOTE 放宽派出的）才认软提醒，且得是只剩软提醒
    # （底下零硬阻塞，与 author_fallback_available 同一把尺 soft_only）；异族替派、strict、点名审验照旧：有 line 就不算能接
    same_family_soft = bool(places.family(alt) in authfams and not pinned_judge and cross_family_mode(root) != "strict"
                            and soft_only(root, alt, line, kind, role=role, priority=prio, capped=capped,
                                          capped_why=capped_why, now=now))
    if line and not same_family_soft:
        return ""
    if role in JUDGE_ROLES:
        if places.family(alt) in authfams:
            fams = {places.family(g) for g in list_engines() if g}
            if pinned_judge:
                if len(fams) > 1:
                    return ""   # 点名审验即使在 prefer 下也绝不把作者家族塞给审验（单家族机器除外）
            elif cross_family_mode(root) != "strict":
                return alt   # 未点名 prefer：select_engine 给出的健康同家候选直接放行
            elif len(fams) > 1 and not _long_cooldown_fallback_on():
                return ""   # strict：同家替派只在单家族或异族全长冷却允许同家审验时发生
    return alt


def _print_msg(msg):
    for m in msg or []:
        if m:
            print(m, file=sys.stderr)


def main(argv):
    import argparse
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd")
    p = sub.add_parser("next")
    p.add_argument("--root", default="")
    p.add_argument("--role", required=True)
    p.add_argument("--not", dest="nots", action="append", default=[])
    p.add_argument("--fast", action="store_true")
    p.add_argument("--type", default="")
    p.add_argument("--priority", action="store_true")
    p.add_argument("--front", action="store_true")
    p.add_argument("--job", default="")
    p.add_argument("--brief", default="")
    p.add_argument("--no-fallback", action="store_true")
    p = sub.add_parser("report")
    p.add_argument("--engine", required=True)
    p.add_argument("--root", default="")
    p = sub.add_parser("cost")
    p.add_argument("--engine", required=True)
    p = sub.add_parser("query")
    p.add_argument("--engine", required=True)
    p.add_argument("--force", action="store_true")
    p = sub.add_parser("refresh")
    p.add_argument("--root", default="")
    p = sub.add_parser("authors")
    p.add_argument("--root", required=True)
    p.add_argument("--job", default="")
    p.add_argument("--thing", default="")
    p.add_argument("--br", default="")
    p.add_argument("--wt", default="")
    p.add_argument("--extra", default="")
    p.add_argument("--judge", default="")
    p = sub.add_parser("long-cooled")   # fac accept 问异族：是不是只因长冷却（冷却/95% 长重置）不能派，复用同一阈值和开关
    p.add_argument("--root", default="")
    p.add_argument("--engine", required=True)
    p.add_argument("--role", default="验收")
    p.add_argument("--priority", action="store_true")
    p = sub.add_parser("cross-family-mode")
    p.add_argument("--root", default="")
    p = sub.add_parser("is-blocked")
    p.add_argument("--root", required=True)
    p.add_argument("--engine", required=True)
    p.add_argument("--role", default="")
    p.add_argument("--priority", action="store_true")
    p = sub.add_parser("alt")
    p.add_argument("--root", required=True)
    p.add_argument("--role", required=True)
    p.add_argument("--engine", required=True)
    p.add_argument("--brief", default="")
    p.add_argument("--wt", default="")
    p.add_argument("--job", default="")
    p.add_argument("--type", default="")
    p.add_argument("--priority", action="store_true")
    p.add_argument("--front", action="store_true")
    p.add_argument("--author", default="")
    p = sub.add_parser("mark-free-fail")
    p.add_argument("--root", required=True)
    p.add_argument("--thing", required=True)
    p.add_argument("--engine", action="append", default=[])
    p = sub.add_parser("cooldown")
    p.add_argument("engine")
    p.add_argument("duration")
    p.add_argument("reason", nargs="?", default="")
    p = sub.add_parser("resume")
    p.add_argument("engine")
    args = ap.parse_args(argv)
    if args.cmd == "next":
        bpath = args.brief
        if not bpath and args.job and args.root:
            for cand in (os.path.join(args.root, ".factory", "queue", args.job, "brief.md"),
                         os.path.join(args.root, "_tmp", "factory", args.job, "brief.md")):
                if os.path.isfile(cand):
                    bpath = cand
                    break
        meta = _brief_meta(bpath) if bpath else {}
        prio = bool(args.priority or args.front or meta.get("priority"))
        typ = args.type or meta.get("type", "")
        thing = _thing_of(args.job) if args.job else ""
        authors = authors_for_job(args.root, args.role, job=args.job or "", brief=bpath or "")
        # 任务书点名“只有那家能做”：泵照派的也是这一家（pump.choose_engine），它到 95% 或在歇就留着等，不换别家。
        # 预览照泵的判断走（quota.pinned_wait）：不给别家、标准输出不打别家、退出码同“现在没有能派的”。
        # 验收/审查点名的又是作者那家、或被 FAC_AVOID 排掉的，泵不认这个点名、照常选别家，预览也一样
        named = meta.get("engine") or ""
        reason = meta.get("reason") or ""
        authfams = {places.family(x) for x in authors or [] if x}
        notfams = {places.family(x) for x in (args.nots or []) if x}
        named_ok = bool(named) and not avoided_engine(args.root, named) \
            and places.family(named) not in notfams and named not in (args.nots or ()) \
            and not (args.role in JUDGE_ROLES and places.family(named) in authfams)
        if named and only_that(reason) and named_ok:
            line, _until = pinned_wait(args.root, args.role, named, reason, now=time.time())
            if line:
                print(wait_line(line), file=sys.stderr)
                return 2
            if not claim_free_solo(args.root, named, job=args.job or ""):
                line2, _kind2, _until2 = engine_block_line(args.root, named, role=args.role, priority=True)
                if line2:
                    print(wait_line(line2), file=sys.stderr)
                return 2
            print("{}   （点名：{}）".format(named, reason))
            return 0
        no_fb = args.no_fallback
        if named and reason.strip() and named_ok:
            now = time.time()
            capped, capped_why = _dyn_caps(args.root, now=now, engines=list_engines())
            line, kind, _until = engine_block_line(args.root, named, role=args.role, priority=prio,
                                                   author_fams=authfams, capped=capped, capped_why=capped_why, now=now)
            hard = bool(line) and kind not in ("near", "quota85")
            bal = {"engine": named, "note": "", "why": ""}
            if not rework_return_reason(reason):
                bal = balance_family_engine(args.root, args.role, named, reason=reason, priority=prio, now=now)
            bal_eng = bal.get("engine") or ""
            final = bal_eng if bal_eng and bal_eng != named else named
            if not hard:
                if not claim_free_solo(args.root, final, now=now, job=args.job or ""):
                    line2, _kind2, _until2 = engine_block_line(args.root, final, role=args.role, priority=prio)
                    if line2:
                        print(wait_line(line2), file=sys.stderr)
                    return 2
                if bal_eng and bal_eng != named:
                    print("{}   （{}）".format(bal_eng, bal.get("note")))
                else:
                    print("{}   （点名：{}）".format(named, reason))
                return 0
            if bal_eng and bal_eng != named:
                if not claim_free_solo(args.root, bal_eng, now=now, job=args.job or ""):
                    line2, _kind2, _until2 = engine_block_line(args.root, bal_eng, role=args.role, priority=prio)
                    if line2:
                        print(wait_line(line2), file=sys.stderr)
                    return 2
                print("{}   （{}）".format(bal_eng, bal.get("note")))
                return 0
            # 点名的硬挡了、又没有合规的同家族兄弟：兜底别跳去同家族的按量档或 -fast 变体
            if not rework_return_reason(reason) and places.family(named):
                args.nots = list(args.nots or []) + [named]
                no_fb = True
        res = select_engine(args.root, args.role, typ=typ, nots=args.nots, fast=args.fast,
                            priority=prio, job_thing=thing, no_single_fallback=no_fb, authors=authors,
                            estimate_lines=meta.get("estimate_lines"), rework=meta.get("rework", False))
        _print_msg(res.get("stderr"))
        if not res.get("engine"):
            if not list_engines():
                print("没有可选的工人。装一家，或看 {}".format(os.path.join(HERE, "engines", "README.md")), file=sys.stderr)
            return 2
        print(res["note"])
        return 0
    if args.cmd == "report":
        print(report_line(args.engine))
        return 0
    if args.cmd == "cost":
        print(cost_of(args.engine))
        return 0
    if args.cmd == "query":
        q = refresh_engine(args.engine, force=args.force)
        if q is None:
            return 3
        print(json.dumps(q, ensure_ascii=False, separators=(",", ":")))
        return 0
    if args.cmd == "refresh":
        refresh_due(args.root)
        return 0
    if args.cmd == "authors":
        job = args.job
        thing = args.thing or (_thing_of(job) if job else "")
        print(" ".join(collect_authors(args.root, thing=thing, br=args.br, wt=args.wt, extra=args.extra, judge_job=args.judge)))
        return 0
    if args.cmd == "cross-family-mode":
        print(cross_family_mode(args.root))
        return 0
    if args.cmd == "is-blocked":
        now = time.time()
        capped, capped_why = _dyn_caps(args.root, now=now, engines=list_engines())
        line, _kind, _until = engine_block_line(args.root, args.engine, role=args.role, priority=args.priority,
                                                capped=capped, capped_why=capped_why, now=now)
        return 0 if line else 1
    if args.cmd == "long-cooled":
        if not _long_cooldown_fallback_on():
            return 1
        now = time.time()
        capped, capped_why = _dyn_caps(args.root, now=now, engines=list_engines())
        line, kind, until = engine_block_line(args.root, args.engine, role=args.role, priority=args.priority,
                                              capped=capped, capped_why=capped_why, now=now)
        if line and kind in ("cooling", "quota95") and until and (until - now) >= _long_cooldown_s() - 1.0:
            return 0
        return 1
    if args.cmd == "alt":
        prio = bool(args.priority or args.front)
        alt = has_alternative(args.root, args.role, args.engine, brief=args.brief, wt=args.wt, job=args.job,
                              typ=args.type, priority=prio, extra_nots=[x for x in args.author.split() if x])
        if alt:
            print(alt)
            return 0
        return 1
    if args.cmd == "mark-free-fail":
        mark_free_failure(args.root, args.thing, args.engine)
        return 0
    if args.cmd == "cooldown":
        if _bad_cooldown_engine(args.engine):
            print("引擎名不合法：{}".format(args.engine), file=sys.stderr)
            return 2
        until = parse_cooldown_until(args.duration, now=time.time())
        if until is None:
            print("冷却时长或时间不合法：{}（支持 30m、6h、2d、纯整数秒、Unix epoch 或 ISO 时间）".format(args.duration), file=sys.stderr)
            return 2
        try:
            write_cooldown(args.engine, until, args.reason)
        except OSError as e:
            print("写入冷却文件失败：{}".format(e), file=sys.stderr)
            return 1
        return 0
    if args.cmd == "resume":
        if _bad_cooldown_engine(args.engine):
            print("引擎名不合法：{}".format(args.engine), file=sys.stderr)
            return 2
        try:
            os.unlink(cooldown_path(args.engine))
        except FileNotFoundError:
            pass
        except OSError as e:
            print("删除冷却文件失败：{}".format(e), file=sys.stderr)
            return 1
        return 0
    ap.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
