#!/usr/bin/env python3
"""受控会话复用（E4 同件返工续接 / fork 洁净基座 / E5 温工位，默认关闭）。

Input:  FAC_HOME/sessions.json（本模块管理：会话、熔断、一次过基线）；--root 指向的项目 .factory/config 或环境变量（环境变量优先）
        FAC_SESSION_REUSE=rework|fork|warm|off（缺省 rework；warm 只有显式写 warm 才生效）、
        FAC_SESSION_TTL_S（缺省 1200 秒 = 20 分钟）、FAC_SESSION_MAX_CTX（缺省 0.55）、
        FAC_SESSION_MAX_ERRORS（缺省 2）、FAC_SESSION_WARM_MAX_JOBS（缺省 3）、
        FAC_SESSION_CTX_TOKENS（估算上下文窗口，缺省 200000）。
Output: decide() 返回 {"action": cold|resume|fork|warm, "mode": cold|rework_resume|fork_warm|warm_pool,
        "reason", "env": {FAC_SESSION_FILE/FORK/SAVE/FAC_SESSION_MODE/FAC_CACHE_MODE}}；
        三条硬熔断：TTL 超时、上下文填充 > 55%、质量熔断（同一会话连错 2 轮，或同项目最近 10 件
        一次过率较基线跌超 5 个百分点）；命中一律退回 cold 并写原因。审查、验收、跨项目、第 3 轮起禁用。
Pos:    scripts/pump.py 派作者（含同件返工）前调 decide、收尾调 record_session / record_outcome；
        scripts/engines/engine-lib.sh 按 env 传 --session/--fork/--resume；命令行只做检查与调试。
"""
import argparse
import fcntl
import json
import os
import re
import statistics
import sys
import time

MODES = ("rework", "fork", "warm", "off")
CACHE_MODES = ("rework_resume", "fork_warm", "warm_pool", "cold")
DEFAULT_MODE = "rework"
DEFAULT_TTL_S = 1200.0       # 20 分钟
DEFAULT_MAX_CTX = 0.55       # 上下文填充 55%
DEFAULT_MAX_ERRORS = 2       # 同一会话连错 2 轮
DEFAULT_WARM_JOBS = 3        # 温工位最多接 3 件
QUALITY_WINDOW = 10          # 最近 10 件一次过率
QUALITY_DROP = 0.05          # 跌破基线 > 5 个百分点
CTX_DEFAULT_TOKENS = 200000


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def registry_path():
    return os.path.join(fac_home(), "sessions.json")


def _num(v, default=None):
    if isinstance(v, bool):
        return default
    try:
        n = float(v)
    except (TypeError, ValueError):
        return default
    if n != n or n < 0:
        return default
    return n


def _read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return {}
    return d if isinstance(d, dict) else {}


def _atomic_write(path, obj):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = "{}.{}.tmp".format(path, os.getpid())
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(obj, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, path)


class _Locked(object):
    def __init__(self, path):
        self.path = path
        self.fd = None

    def __enter__(self):
        os.makedirs(os.path.dirname(self.path) or ".", exist_ok=True)
        self.fd = os.open(self.path + ".lock", os.O_RDWR | os.O_CREAT, 0o600)
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        return self

    def __exit__(self, *exc):
        try:
            if self.fd is not None:
                fcntl.flock(self.fd, fcntl.LOCK_UN)
        finally:
            if self.fd is not None:
                os.close(self.fd)
        return False


def _project_key(root):
    return os.path.basename(os.path.abspath(root or ".")) or "project"


def _root_real(root):
    try:
        return os.path.realpath(os.path.abspath(root or "."))
    except OSError:
        return os.path.abspath(root or ".")


def _config_value(root, key):
    """环境变量优先，其次项目 .factory/config（每行 KEY=VALUE，# 开头不算）。"""
    v = (os.environ.get(key) or "").strip()
    if v:
        return v
    try:
        with open(os.path.join(root, ".factory", "config"), encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, _, val = s.partition("=")
                if k.strip() == key:
                    return val.strip()
    except (OSError, UnicodeDecodeError):
        pass
    return ""


def effective_mode(root="."):
    """当前开关：off / rework / fork / warm；缺省 rework（E5 warm 只有显式配置才开）。"""
    v = (_config_value(root, "FAC_SESSION_REUSE") or DEFAULT_MODE).strip().lower()
    if v in ("off", "0", "no", "false", "disable", "disabled"):
        return "off"
    if v in MODES:
        return v
    return DEFAULT_MODE


def ttl_s(root="."):
    n = _num(_config_value(root, "FAC_SESSION_TTL_S"), DEFAULT_TTL_S)
    return DEFAULT_TTL_S if n is None else n


def max_ctx(root="."):
    n = _num(_config_value(root, "FAC_SESSION_MAX_CTX"), DEFAULT_MAX_CTX)
    return DEFAULT_MAX_CTX if n is None else n


def max_errors(root="."):
    n = _num(_config_value(root, "FAC_SESSION_MAX_ERRORS"), DEFAULT_MAX_ERRORS)
    return int(DEFAULT_MAX_ERRORS if n is None else n)


def warm_max_jobs(root="."):
    n = _num(_config_value(root, "FAC_SESSION_WARM_MAX_JOBS"), DEFAULT_WARM_JOBS)
    return int(DEFAULT_WARM_JOBS if n is None else n)


def sessions_dir(root):
    return os.path.join(os.path.abspath(root), "_tmp", "factory", "sessions")


def _safe_name(text):
    s = "".join(ch if (ch.isalnum() or ch in "-_.") else "-" for ch in str(text or "x"))
    return s.strip(".-")[:80] or "x"


def new_session_path(root, job="", thing="", round_no=1):
    return os.path.join(sessions_dir(root), "{}-r{}-{}.jsonl".format(_safe_name(thing or job), int(round_no or 1), os.getpid()))


def fork_base_path(root):
    return os.path.join(sessions_dir(root), "fork-base-{}.jsonl".format(_safe_name(_project_key(root))))


_SESSION_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:-]{7,127}$")


def _is_session_id(text):
    return bool(isinstance(text, str) and _SESSION_ID_RE.match(text) and not text.startswith("."))


def _is_claude_engine(engine):
    return str(engine or "").strip().lower().split("-")[0] == "claude"


def _valid_session_file(path):
    """真实会话文件：非空、非软链，首行是合法 JSONL session header（type=session）。"""
    try:
        if not path or os.path.islink(path) or not os.path.isfile(path) or os.path.getsize(path) <= 0:
            return False
        with open(path, encoding="utf-8", errors="replace") as f:
            line = f.readline().strip()
        if not line:
            return False
        d = json.loads(line)
        return isinstance(d, dict) and d.get("type") == "session"
    except (OSError, ValueError, UnicodeDecodeError):
        return False


def _claude_file_id(path):
    """从会话文件首行取 claude 会话 ID；读不到返回空串。"""
    try:
        if not path or os.path.islink(path) or not os.path.isfile(path) or os.path.getsize(path) <= 0:
            return ""
        with open(path, encoding="utf-8", errors="replace") as f:
            line = f.readline().strip()
        d = json.loads(line)
        if not isinstance(d, dict):
            return ""
        for k in ("sessionId", "session_id", "id"):
            v = d.get(k)
            if isinstance(v, str) and _is_session_id(v.strip()):
                return v.strip()
    except (OSError, ValueError, UnicodeDecodeError):
        return ""
    return ""


def _ref_aliases(ref, engine):
    out = {ref}
    if _is_claude_engine(engine) and ref:
        hid = _claude_file_id(ref)
        if hid:
            out.add(hid)
    return out


def _inside_out(path, out):
    try:
        if not path or not out or os.path.islink(path):
            return False
        rp, ro = os.path.realpath(path), os.path.realpath(out)
        return rp != ro and rp.startswith(ro.rstrip(os.sep) + os.sep)
    except OSError:
        return False


def _usage_tokens(d):
    if not isinstance(d, dict):
        return None, None
    # 显式占比最优先
    for k in ("context_pct", "context_ratio", "ctx_pct", "context_used_pct", "usage_pct"):
        v = _num(d.get(k))
        if v is not None:
            return (v / 100.0 if v > 1.0 else v), None
    for sub in ("usage", "context", "tokens", "stats"):
        v = d.get(sub)
        if isinstance(v, dict):
            r, _ = _usage_tokens(v)
            if r is not None:
                return r, None
    def pick(keys):
        for k in keys:
            v = _num(d.get(k))
            if v is not None:
                return v
        return None
    used = pick(("context_tokens", "context_used", "total_tokens", "prompt_tokens", "input_tokens", "inputTokens", "input"))
    if used is None:
        return None, None
    inp = pick(("input_tokens", "inputTokens", "input", "prompt_tokens")) or 0.0
    read = pick(("cache_read_tokens", "cache_read_input_tokens", "cacheRead", "cache_read", "cached_tokens")) or 0.0
    write = pick(("cache_write_tokens", "cache_creation_input_tokens", "cacheWrite", "cache_write")) or 0.0
    if inp + read + write > used:
        used = inp + read + write
    window = pick(("context_window", "context_limit", "max_context", "max_context_tokens", "max_input_tokens",
                   "max_tokens", "window", "context_size"))
    if not window:
        window = _num(os.environ.get("FAC_SESSION_CTX_TOKENS"), CTX_DEFAULT_TOKENS) or CTX_DEFAULT_TOKENS
    return max(0.0, float(used) / max(1.0, float(window))), window


def context_ratio(outdir="", usage_path=""):
    """上轮 usage.json 的输入/上下文占比（0~1）；读不到返回 None。"""
    p = usage_path or (os.path.join(outdir, "usage.json") if outdir else "")
    if not p or not os.path.isfile(p):
        return None
    try:
        with open(p, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return None
    if isinstance(d, list):
        for x in reversed(d):
            r, _ = _usage_tokens(x)
            if r is not None:
                return r
        return None
    r, _ = _usage_tokens(d)
    return r


def _find_latest_usage(root, thing="", job=""):
    fd = os.path.join(os.path.abspath(root), "_tmp", "factory")
    names = [n for n in (thing, job) if n]
    best = ""
    best_m = -1.0
    for n in names:
        base = os.path.join(fd, n)
        if not os.path.isdir(base):
            continue
        try:
            outs = [x for x in os.listdir(base) if x.startswith("out-")]
        except OSError:
            outs = []
        for o in outs:
            p = os.path.join(base, o, "usage.json")
            try:
                m = os.path.getmtime(p)
            except OSError:
                continue
            if m > best_m:
                best, best_m = p, m
    return best


def _find_out_session(root, thing="", job=""):
    fd = os.path.join(os.path.abspath(root), "_tmp", "factory")
    best, best_m = "", -1.0
    for n in [x for x in (thing, job) if x]:
        base = os.path.join(fd, n)
        if not os.path.isdir(base):
            continue
        try:
            outs = [x for x in os.listdir(base) if x.startswith("out-")]
        except OSError:
            outs = []
        for o in outs:
            out = os.path.join(base, o)
            p = os.path.join(out, "session_path")
            if not _inside_out(p, out) or not os.path.isfile(p):
                continue
            try:
                with open(p, encoding="utf-8") as f:
                    sp = (f.read().strip().splitlines() or [""])[0].strip()
            except (OSError, UnicodeDecodeError):
                sp = ""
            if sp and os.path.isabs(sp) and _inside_out(sp, out) and os.path.isfile(sp):
                try:
                    m = os.path.getmtime(p)
                except OSError:
                    continue
                if m > best_m:
                    best, best_m = sp, m
    return best


def _empty_project():
    return {"sessions": {}, "warm_pool": [], "history": [], "quality_circuit": {},
            "fork_base": {}, "baseline_pct": None}


def _project(reg, root):
    name = _project_key(root)
    p = reg.setdefault("projects", {}).setdefault(name, _empty_project())
    for k, d in (("sessions", {}), ("warm_pool", []), ("history", []), ("quality_circuit", {}), ("fork_base", {})):
        p.setdefault(k, d)
    p.setdefault("baseline_pct", None)
    p["root"] = _root_real(root)
    return p


def load_registry():
    reg = _read_json(registry_path())
    if not isinstance(reg.get("projects"), dict):
        reg["projects"] = {}
    return reg


def _evaluate(sess, now, root, mode_name=""):
    if not isinstance(sess, dict):
        return False, "会话记录坏了"
    path = str(sess.get("path") or "")
    is_file = bool(path) and not os.path.islink(path) and os.path.isfile(path)
    is_id = bool(path) and not os.path.exists(path) and _is_claude_engine(sess.get("engine")) and _is_session_id(path)
    if not path or not (is_file or is_id):
        return False, "会话文件不存在"
    if sess.get("role") and sess.get("role") != "作者":
        return False, "只有作者会话能复用（审查/验收/跨项目禁用）"
    if sess.get("project_root") and sess.get("project_root") != _root_real(root):
        return False, "跨项目禁止复用"
    last = _num(sess.get("last_used"), 0.0) or _num(sess.get("ts"), 0.0) or 0.0
    if now - last > ttl_s(root):
        return False, "会话空闲超过 TTL（{} 秒）".format(int(ttl_s(root)))
    errs = max(int(sess.get("consecutive_errors") or 0), int(sess.get("errors") or 0))
    if errs >= max_errors(root):
        return False, "同一会话连错 {} 轮，质量熔断退回 cold".format(errs)
    ctx = _num(sess.get("ctx_ratio"))
    if ctx is None or ctx <= 0:
        usage = _find_latest_usage(root, sess.get("thing", ""), sess.get("job", ""))
        if usage:
            c2 = context_ratio(usage_path=usage)
            if c2 is not None:
                ctx = c2
    if ctx is not None and ctx > max_ctx(root):
        return False, "上下文填充 {:.0f}% 超过 {:.0f}%，熔断退回 cold".format(ctx * 100.0, max_ctx(root) * 100.0)
    if sess.get("degraded") or sess.get("circuit"):
        return False, str(sess.get("circuit_reason") or "会话已标记回退 cold")
    if mode_name == "warm" and int(sess.get("jobs_used") or 0) >= warm_max_jobs(root):
        return False, "温工位已接满 {} 件，销毁会话".format(warm_max_jobs(root))
    return True, ""


def _accepts_history(root):
    """从项目 _tmp/factory/accepts.tsv 还原按分支的首次一次过结果（老系统账本也能触发质量熔断）。"""
    path = os.path.join(os.path.abspath(root), "_tmp", "factory", "accepts.tsv")
    out, seen = [], set()
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return out
    for line in lines:
        cols = line.rstrip("\n").split("\t")
        if len(cols) < 5 or not cols[2] or cols[2] in seen:
            continue
        if len(cols) > 5 and cols[5] == "环境失败":
            continue
        seen.add(cols[2])
        out.append({"ok": cols[4] == "VERIFIED", "mode": "cold", "job": cols[2]})
    return out


def _quality_tripped(proj, root, now):
    qc = proj.get("quality_circuit") or {}
    if isinstance(qc, dict) and qc.get("tripped"):
        return True, str(qc.get("reason") or "质量熔断")
    hist = [h for h in proj.get("history") or [] if isinstance(h, dict) and "ok" in h]
    base_pct = _num(proj.get("baseline_pct"))
    if base_pct is not None and base_pct > 1.0:
        base_pct = base_pct / 100.0
    min_len = QUALITY_WINDOW if base_pct is not None else QUALITY_WINDOW + 1
    if len(hist) < min_len:
        alt = _accepts_history(root)
        if len(alt) > len(hist):
            hist = alt
    if len(hist) < min_len:
        return False, ""
    recent = hist[-QUALITY_WINDOW:]
    older = hist[:-QUALITY_WINDOW]
    if base_pct is None:
        cold = [1.0 if h.get("ok") else 0.0 for h in older if h.get("mode") in (None, "", "cold", "prefix_warm")]
        vals = cold if len(cold) >= 3 else [1.0 if h.get("ok") else 0.0 for h in older]
        if not vals:
            return False, ""
        base_pct = sum(vals) / len(vals)
    recent_pct = sum(1 for h in recent if h.get("ok")) / float(len(recent))
    if base_pct - recent_pct > QUALITY_DROP + 1e-9:
        reason = "同项目最近 {} 件一次过率 {:.0f}% 较基线 {:.0f}% 跌超 {:.0f} 个百分点，质量熔断退回 cold".format(
            QUALITY_WINDOW, recent_pct * 100.0, base_pct * 100.0, QUALITY_DROP * 100.0)
        return True, reason
    return False, ""


def ensure_fork_base(root, now=None):
    """返回项目已有且合法的洁净基座会话文件；没有就不造假的，返回空串。"""
    path = fork_base_path(root)
    return path if _valid_session_file(path) else ""


def _cold(reason, save_path="", mode_name="cold"):
    env = {}
    if save_path:
        env["FAC_SESSION_SAVE"] = save_path
        env["FAC_SESSION_MODE"] = "cold"
    return {"action": "cold", "mode": mode_name, "reason": reason, "cache_mode": "cold", "env": env}


def decide(root=".", job="", role="作者", engine="", thing="", round_no=1, rework=False,
           usage_path="", outdir="", now=None, mode_name=None, small=False):
    """决定这一次派活用哪种会话：返回 action=cold|resume|fork|warm；off 恒为 cold。"""
    now = time.time() if now is None else float(now)
    mode_name = (mode_name or effective_mode(root)).strip().lower()
    if mode_name not in MODES:
        mode_name = DEFAULT_MODE
    if mode_name == "off":
        return _cold("FAC_SESSION_REUSE=off：完全关闭，100% 退回冷启动 E1")
    if role and role != "作者":
        return _cold("角色 {} 禁止会话复用（审查/验收/跨项目禁用）".format(role))
    thing = thing or job
    round_no = int(round_no or 1)
    with _Locked(registry_path()):
        reg = load_registry()
        proj = _project(reg, root)
        tripped, why = _quality_tripped(proj, root, now)
        if tripped:
            if not proj.get("quality_circuit"):
                proj["quality_circuit"] = {"tripped": True, "reason": why, "ts": now}
                _atomic_write(registry_path(), reg)
            return _cold(why)
        is_rework = bool(rework or round_no > 1 or thing in (proj.get("sessions") or {}))
        if is_rework and round_no >= 3:
            save3 = new_session_path(root, job, thing, round_no)
            os.makedirs(os.path.dirname(save3), exist_ok=True)
            return _cold("同件返工第 {} 轮强制冷启动（防前序错误假设）".format(round_no), save3)
        # 同件会话候选
        cands = []
        if is_rework:
            for sid, s in (proj.get("sessions") or {}).items():
                if not isinstance(s, dict):
                    continue
                if (s.get("thing") == thing or s.get("job") == job or s.get("thing") == job) and (not engine or s.get("engine") == engine):
                    cands.append((sid, s))
            cands.sort(key=lambda kv: _num(kv[1].get("last_used"), _num(kv[1].get("ts"), 0.0)) or 0.0, reverse=True)
        chosen, why_not = None, ""
        for sid, s in cands:
            ok, why = _evaluate(s, now, root, mode_name)
            if ok:
                # 上轮 usage 文件实时占比再看一眼（显式 usage 路径优先）
                ctx = context_ratio(outdir=outdir, usage_path=usage_path)
                if ctx is not None and ctx > max_ctx(root):
                    why_not = "上轮上下文填充 {:.0f}% 超过 {:.0f}%".format(ctx * 100.0, max_ctx(root) * 100.0)
                    s["ctx_ratio"] = ctx
                    s["degraded"] = True
                    s["circuit_reason"] = why_not
                else:
                    chosen = (sid, s)
                    break
            else:
                why_not = why
        if chosen and is_rework:
            sid, s = chosen
            s["last_used"] = now
            s["reuse_count"] = int(s.get("reuse_count") or 0) + 1
            mode_out = "warm_pool" if mode_name == "warm" else "rework_resume"
            save = s.get("path") or new_session_path(root, job, thing, round_no)
            env = {"FAC_SESSION_FILE": s.get("path", ""), "FAC_SESSION_SAVE": save,
                   "FAC_SESSION_MODE": mode_out, "FAC_SESSION_REUSE": mode_name, "FAC_CACHE_MODE": mode_out}
            _atomic_write(registry_path(), reg)
            return {"action": "resume", "mode": mode_out, "reason": "同件返工续接（{}）".format(sid),
                    "cache_mode": mode_out, "session": sid, "env": env}
        # fork 模式：仅项目已有真实成功产出且仍新鲜的洁净基座会话文件才分叉；没有就退回冷启动，不写假基座
        if mode_name == "fork":
            fb = proj.get("fork_base") or {}
            base = ""
            fb_path = ""
            if isinstance(fb, dict) and fb.get("path"):
                fb_path = str(fb.get("path") or "")
                ts = _num(fb.get("ts"), 0.0) or 0.0
                if _valid_session_file(fb_path) and (not ts or now - ts <= ttl_s(root)):
                    base = fb_path
            if not base:
                p = fork_base_path(root)
                if p != fb_path and _valid_session_file(p):
                    try:
                        ts = os.path.getmtime(p)
                    except OSError:
                        ts = now
                    if now - ts <= ttl_s(root):
                        base = p
            if not base:
                save = new_session_path(root, job, thing, round_no)
                os.makedirs(os.path.dirname(save), exist_ok=True)
                _atomic_write(registry_path(), reg)
                return _cold("无已初始化洁净基座，退回冷启动", save_path=save)
            _base_alias = _ref_aliases(base, engine)
            for _sid, _s in (proj.get("sessions") or {}).items():
                if not isinstance(_s, dict):
                    continue
                _p = str(_s.get("path") or "")
                same = bool(_p and _p in _base_alias)
                if not same and _p and base:
                    try:
                        same = os.path.exists(_p) and os.path.exists(base) and os.path.realpath(_p) == os.path.realpath(base)
                    except OSError:
                        same = False
                if not same:
                    continue
                _errs = max(int(_s.get("consecutive_errors") or 0), int(_s.get("errors") or 0))
                if _errs >= max_errors(root) or _s.get("degraded") or _s.get("circuit"):
                    _atomic_write(registry_path(), reg)
                    return _cold(str(_s.get("circuit_reason") or "同一会话连错 {} 轮，质量熔断退回 cold".format(_errs)))
            proj["fork_base"] = {"path": base, "ts": now}
            env = {"FAC_SESSION_FORK": base, "FAC_SESSION_MODE": "fork_warm",
                   "FAC_SESSION_REUSE": mode_name, "FAC_CACHE_MODE": "fork_warm"}
            _atomic_write(registry_path(), reg)
            return {"action": "fork", "mode": "fork_warm", "reason": "基于项目洁净基座 --fork 分叉",
                    "cache_mode": "fork_warm", "env": env}
        # warm 模式（E5，默认关闭，仅显式 warm 才进入）：从同项目温工位池里拿一个
        if mode_name == "warm" and (not is_rework or not cands):
            for sid in list(proj.get("warm_pool") or []):
                s = (proj.get("sessions") or {}).get(sid)
                if not isinstance(s, dict):
                    continue
                ok, why = _evaluate(s, now, root, "warm")
                if ok:
                    s["last_used"] = now
                    s["jobs_used"] = int(s.get("jobs_used") or 0) + 1
                    s["job"] = job
                    s["thing"] = thing
                    mode_out = "warm_pool"
                    env = {"FAC_SESSION_FILE": s.get("path", ""), "FAC_SESSION_SAVE": s.get("path", ""),
                           "FAC_SESSION_MODE": mode_out, "FAC_SESSION_REUSE": mode_name, "FAC_CACHE_MODE": mode_out}
                    _atomic_write(registry_path(), reg)
                    return {"action": "warm", "mode": mode_out, "reason": "E5 同项目温工位复用（第 {} 件）".format(s["jobs_used"]),
                            "cache_mode": mode_out, "session": sid, "env": env}
            reason = "E5 温工位池空，先冷启动并保存会话"
        elif mode_name == "warm" and why_not:
            reason = why_not
        elif mode_name == "fork" and is_rework and why_not:
            reason = why_not
        elif mode_name == "rework" and is_rework and why_not:
            reason = why_not
        else:
            reason = "无可复用会话，冷启动"
        save = new_session_path(root, job, thing, round_no)
        os.makedirs(os.path.dirname(save), exist_ok=True)
        _atomic_write(registry_path(), reg)
        return _cold(reason, save_path=save)


def _session_id(path, job="", thing=""):
    return "{}:{}:{}".format(_safe_name(thing or job), _safe_name(os.path.basename(path or "s")), int(time.time()))[:160]


def record_session(root=".", job="", thing="", role="作者", engine="", path="", outdir="", mode_name="",
                   ok=True, usage_path="", now=None, count_error=True):
    """工人收尾登记/更新一条会话记录：路径、上下文占比、连错计数、温工位池。返回记录。"""
    now = time.time() if now is None else float(now)
    thing = thing or job
    if role and role != "作者":
        return {}
    path = path or _find_out_session(root, thing, job)
    is_file = bool(path) and not os.path.islink(path) and os.path.isfile(path)
    is_id = bool(path) and _is_claude_engine(engine) and _is_session_id(path)
    if not path or not (is_file or is_id):
        return {}
    ctx = context_ratio(outdir=outdir, usage_path=usage_path)
    if ctx is None:
        ctx = context_ratio(usage_path=_find_latest_usage(root, thing, job))
    with _Locked(registry_path()):
        reg = load_registry()
        proj = _project(reg, root)
        sess = None
        sid = ""
        for k, s in (proj.get("sessions") or {}).items():
            if isinstance(s, dict) and s.get("path") == path:
                sid, sess = k, s
                break
        if sess is None:
            sid = _session_id(path, job, thing)
            sess = {"sid": sid, "path": path, "created": now, "reuse_count": 0, "jobs_used": 0, "consecutive_errors": 0}
            proj.setdefault("sessions", {})[sid] = sess
        sess.update({"job": job, "thing": thing, "role": role or "作者", "engine": engine or sess.get("engine", ""),
                     "project": _project_key(root), "project_root": _root_real(root),
                     "last_used": now, "last_seen": now})
        if ctx is not None:
            sess["ctx_ratio"] = ctx
        if ok:
            sess["consecutive_errors"] = 0
            sess["ok"] = True
            if mode_name in ("warm_pool", "warm") or effective_mode(root) == "warm":
                sess["jobs_used"] = max(int(sess.get("jobs_used") or 0), 1)
                pool = proj.setdefault("warm_pool", [])
                if sid not in pool and int(sess.get("jobs_used") or 0) < warm_max_jobs(root):
                    pool.append(sid)
        elif count_error:
            sess["consecutive_errors"] = int(sess.get("consecutive_errors") or 0) + 1
            sess["ok"] = False
            if sess["consecutive_errors"] >= max_errors(root):
                sess["degraded"] = True
                sess["circuit_reason"] = "同一会话连错 {} 轮，质量熔断退回 cold".format(sess["consecutive_errors"])
            if sid in (proj.get("warm_pool") or []):
                proj["warm_pool"] = [x for x in proj["warm_pool"] if x != sid]
        if int(sess.get("jobs_used") or 0) >= warm_max_jobs(root) and sid in (proj.get("warm_pool") or []):
            proj["warm_pool"] = [x for x in proj["warm_pool"] if x != sid]
        _atomic_write(registry_path(), reg)
        return dict(sess)


def record_outcome(root=".", job="", ok=True, mode_name="cold", now=None, baseline_pct=None,
                   session_ref="", thing="", engine="", count_error=True):
    """记一件活的一次过结果，供质量熔断按最近 10 件与基线比较；失败时带 session_ref 的也记到对应会话连错上。"""
    now = time.time() if now is None else float(now)
    with _Locked(registry_path()):
        reg = load_registry()
        proj = _project(reg, root)
        if baseline_pct is not None:
            proj["baseline_pct"] = float(baseline_pct)
        proj.setdefault("history", []).append({"ts": now, "job": job, "ok": bool(ok), "mode": mode_name})
        # 只留最近 200 条，表不会越攒越大
        proj["history"] = proj["history"][-200:]
        if not ok and count_error and str(session_ref or "").strip():
            ref = str(session_ref).strip()
            aliases = _ref_aliases(ref, engine)
            sess = None
            sid = ""
            for k, sv in (proj.get("sessions") or {}).items():
                if not isinstance(sv, dict):
                    continue
                sp = str(sv.get("path") or "")
                same = sp in aliases or str(sv.get("sid") or "") in aliases or str(sv.get("session_id") or "") in aliases
                if not same and sp and ref:
                    try:
                        same = os.path.exists(sp) and os.path.exists(ref) and os.path.realpath(sp) == os.path.realpath(ref)
                    except OSError:
                        same = False
                if same:
                    sid, sess = k, sv
                    break
            is_file = bool(ref) and not os.path.islink(ref) and os.path.isfile(ref)
            is_id = _is_claude_engine(engine) and _is_session_id(ref)
            if sess is None and (is_file or is_id):
                sid = _session_id(ref, job, thing or job)
                sess = {"sid": sid, "path": ref, "created": now, "reuse_count": 0, "jobs_used": 0, "consecutive_errors": 0}
                proj.setdefault("sessions", {})[sid] = sess
            if sess is not None:
                sess.update({"job": job, "thing": thing or job, "role": "作者",
                             "engine": engine or sess.get("engine", ""),
                             "project": _project_key(root), "project_root": _root_real(root),
                             "last_used": now, "last_seen": now, "ok": False})
                sess["consecutive_errors"] = int(sess.get("consecutive_errors") or 0) + 1
                if sess["consecutive_errors"] >= max_errors(root):
                    sess["degraded"] = True
                    sess["circuit_reason"] = "同一会话连错 {} 轮，质量熔断退回 cold".format(sess["consecutive_errors"])
                if sid in (proj.get("warm_pool") or []):
                    proj["warm_pool"] = [x for x in proj["warm_pool"] if x != sid]
        tripped, why = _quality_tripped(proj, root, now)
        if tripped and not (proj.get("quality_circuit") or {}).get("tripped"):
            proj["quality_circuit"] = {"tripped": True, "reason": why, "ts": now}
        _atomic_write(registry_path(), reg)
        return tripped, why


def reset_quality(root="."):
    with _Locked(registry_path()):
        reg = load_registry()
        proj = _project(reg, root)
        proj["quality_circuit"] = {}
        proj["baseline_pct"] = None
        proj["history"] = []
        _atomic_write(registry_path(), reg)
    return True


def status(root=".", now=None):
    mode = effective_mode(root)
    tripped, why = _quality_tripped(_project(load_registry(), root), root, time.time() if now is None else now)
    return {"effective_mode": mode, "default_mode": DEFAULT_MODE, "warm_enabled": mode == "warm",
            "warm_default_off": True, "ttl_s": ttl_s(root), "max_ctx": max_ctx(root), "max_errors": max_errors(root),
            "warm_max_jobs": warm_max_jobs(root), "quality_tripped": bool(tripped), "quality_reason": why,
            "registry": registry_path(), "root": _root_real(root)}


def _print_dec(d, as_json):
    if as_json:
        print(json.dumps(d, ensure_ascii=False, sort_keys=True))
        return
    print("action={} mode={} reason={}".format(d.get("action", ""), d.get("mode", ""), d.get("reason", "")))
    for k, v in sorted((d.get("env") or {}).items()):
        print("{}={}".format(k, v))


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    ap = argparse.ArgumentParser(prog="session_reuse.py",
                                 description="受控会话复用 E4/E5：缺省 rework（仅同件返工）且 warm 默认严格关闭；off 恒回冷启动")
    sub = ap.add_subparsers(dest="cmd")
    sp = sub.add_parser("status", help="看当前开关、warm 是否开启、TTL/上下文/质量熔断")
    sp.add_argument("--root", default=".")
    sp.add_argument("--json", action="store_true")
    sp = sub.add_parser("mode", help="只打印当前有效模式（off/rework/fork/warm）")
    sp.add_argument("--root", default=".")
    dp = sub.add_parser("decide", help="决定这次活是否复用会话（cold|resume|fork|warm）")
    dp.add_argument("--root", default=".")
    dp.add_argument("--job", default="")
    dp.add_argument("--thing", default="")
    dp.add_argument("--role", default="作者")
    dp.add_argument("--engine", default="")
    dp.add_argument("--round", type=int, default=1)
    dp.add_argument("--rework", action="store_true")
    dp.add_argument("--usage", default="")
    dp.add_argument("--outdir", default="")
    dp.add_argument("--now", type=float, default=None)
    dp.add_argument("--mode", default="")
    dp.add_argument("--json", action="store_true")
    rp = sub.add_parser("record", help="工人收尾登记/更新会话记录")
    rp.add_argument("--root", default=".")
    rp.add_argument("--job", default="")
    rp.add_argument("--thing", default="")
    rp.add_argument("--role", default="作者")
    rp.add_argument("--engine", default="")
    rp.add_argument("--path", default="")
    rp.add_argument("--outdir", default="")
    rp.add_argument("--usage", default="")
    rp.add_argument("--mode", default="")
    rp.add_argument("--ok", dest="ok", action="store_true", default=True)
    rp.add_argument("--fail", dest="ok", action="store_false")
    rp.add_argument("--now", type=float, default=None)
    rp.add_argument("--json", action="store_true")
    op = sub.add_parser("outcome", help="记一次验收一次过结果，供质量熔断")
    op.add_argument("--root", default=".")
    op.add_argument("--job", default="")
    op.add_argument("--ok", dest="ok", action="store_true", default=True)
    op.add_argument("--fail", dest="ok", action="store_false")
    op.add_argument("--mode", default="cold")
    op.add_argument("--now", type=float, default=None)
    op.add_argument("--baseline", type=float, default=None)
    op.add_argument("--json", action="store_true")
    xp = sub.add_parser("reset", help="清掉质量熔断与基线")
    xp.add_argument("--root", default=".")
    bp = sub.add_parser("base", help="准备/查看 fork 洁净基座路径")
    bp.add_argument("--root", default=".")
    ap.add_argument("--help-extra", action="store_true", help=argparse.SUPPRESS)
    if not argv:
        ap.print_help()
        return 0
    a = ap.parse_args(argv)
    if a.cmd == "status":
        st = status(a.root)
        if a.json:
            print(json.dumps(st, ensure_ascii=False, sort_keys=True))
        else:
            print("模式：{}（warm 默认关闭；E5 只有显式 FAC_SESSION_REUSE=warm 才开）".format(st["effective_mode"]))
            print("TTL {} 秒；上下文上限 {:.0%}；同一会话连错上限 {}；温工位最多 {} 件".format(
                int(st["ttl_s"]), st["max_ctx"], st["max_errors"], st["warm_max_jobs"]))
            if st["quality_tripped"]:
                print("质量熔断：{}".format(st["quality_reason"]))
        return 0
    if a.cmd == "mode":
        print(effective_mode(a.root))
        return 0
    if a.cmd == "decide":
        d = decide(a.root, job=a.job, role=a.role, engine=a.engine, thing=a.thing, round_no=a.round,
                   rework=a.rework, usage_path=a.usage, outdir=a.outdir, now=a.now, mode_name=a.mode or None)
        _print_dec(d, a.json)
        return 0
    if a.cmd == "record":
        rec = record_session(a.root, job=a.job, thing=a.thing, role=a.role, engine=a.engine, path=a.path,
                             outdir=a.outdir, mode_name=a.mode, ok=a.ok, usage_path=a.usage, now=a.now)
        print(json.dumps(rec, ensure_ascii=False, sort_keys=True))
        return 0 if rec else 1
    if a.cmd == "outcome":
        tripped, why = record_outcome(a.root, job=a.job, ok=a.ok, mode_name=a.mode, now=a.now, baseline_pct=a.baseline)
        print(json.dumps({"quality_tripped": bool(tripped), "reason": why}, ensure_ascii=False, sort_keys=True))
        return 0
    if a.cmd == "reset":
        reset_quality(a.root)
        print("ok")
        return 0
    if a.cmd == "base":
        print(ensure_fork_base(a.root))
        return 0
    ap.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main())
