#!/usr/bin/env python3
"""工厂自身故障判定、强制脱敏、指纹去重与授权上报（fac issue-report / start 首次向导）。

Input:  错误文本、来源、命令（classify / record_candidate）；CLI 子命令 list/show/send/dismiss/mode/record。
Output: <FAC_HOME>/patrol/issue-drafts/<fp12>.json 与 <fp12>.md、ledger.jsonl；授权档位 ask（默认）/auto/off 与 gh/预填 URL 双通道。
Pos:    scripts/start.py 首次向导读写档位；scripts/patrol.py 与 fac issue-report 复用公共接口。
        二次复扫走 scripts/sanitize.py 引擎并额外核对私有机器名/地址，任何命中一律 fail-closed 熔断为本地草稿。
"""
import calendar
import contextlib
import fcntl
import getpass
import hashlib
import json
import os
import platform
import posixpath
import re
import shutil
import socket
import subprocess
import sys
import time
from urllib.parse import parse_qsl, quote, unquote, urlsplit

HERE = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(HERE)
sys.path.insert(0, HERE)
try:
    import sanitize  # scripts/sanitize.py：二次复扫的扫描引擎
except Exception:
    sanitize = None

MODES = ("ask", "auto", "off")
DEFAULT_MODE = "ask"
DEFAULT_REPO = "DwDestiny/agent-factory"
DEFAULT_DAILY_CAP = 3
MAX_URL_LEN = 3500
FP_STRICT_RE = re.compile(r"^[0-9a-f]{12}$")
SAFE_TOKEN_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_.-]{0,79}$")
TRACEBACK_FRAME_RE = re.compile(
    r'^[ \t]*File\s+["\']([^"\']+)["\']\s*,\s*line\s+(\d+)'
    r'(?:,\s*in\s+([A-Za-z_][A-Za-z0-9_.<>-]{0,79}))?', re.M)
SHELL_ERROR_LINE_RE = re.compile(
    r'^[ \t]*(?P<path>(?:[A-Za-z]:[\\/])?[^\n:]+?)\s*:\s*'
    r'(?:line\s+)?(?P<line>\d+)\s*:', re.M)
ERROR_TYPE_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_.]*(?:Error|Exception|Warning|Interrupt))\b", re.M)
NETWORK_TIMEOUT_RE = re.compile(
    r"(?i)(?:"
    r"\b(?:ReadTimeout|ConnectTimeout|ConnectionTimeout|SocketTimeout|GatewayTimeout|"
    r"TimeoutError|TimeoutException)(?:Error|Exception)?\b|"
    r"\bETIMEDOUT\b|\bECONNREFUSED\b|\bECONNRESET\b|\bENOTFOUND\b|"
    r"\b504\s+Gateway\s+Timeout\b|\bGateway\s+Timeout\b|"
    r"\b(?:upstream|connection|request|read|socket|connect|command)\s+timed?\s*out\b|"
    r"\btimeout\s+expired\b|"
    r"temporary failure in name resolution|could not resolve host|"
    r"网络超时|连接超时|请求超时)")
EXCLUDE_PATTERNS = [
    ("third_party_rate_limit", re.compile(
        r"(?i)rate[_ -]?limit|quota (?:exhausted|exceeded)|model unavailable|overloaded|"
        r"too many requests|auth(?:entication)? expired|限流|额度耗尽")),
    ("third_party_rate_limit", re.compile(
        r"(?i)(?:http|status|code|error|返回|响应)\s*[:=]?\s*429\b|\b429\s*(?:too many|rate|limit|quota)\b")),
    ("review_or_acceptance", re.compile(r"NOT_VERIFIED|(?:审查|验收|review|verdict|结论)[^\n]{0,30}\bNO\b|^NO$", re.M)),
    ("project_test_or_build", re.compile(
        r"(?i)\bpytest\b|\bunittest\b|Ran \d+ tests?\b|=== FAILURES ===|\bnpm (?:test|run)\b|npm ERR!|"
        r"\bmvn\b|\bgradle\b|\btsc\b|error TS\d+|BUILD FAILURE|COMPILATION ERROR|\bgo test\b|^--- FAIL:|\bFAILED\s+\S+::")),
    ("merge_conflict", re.compile(r"(?i)合并冲突|CONFLICT \(|automatic merge failed|merge conflict|<<<<<<< ")),
    ("brief_rejected", re.compile(
        r"任务书[^\n]{0,30}(?:校验|拒收|不通过|不合格|失败)|brief[^\n]{0,30}(?:reject|invalid|validation)")),
]
EMAIL_RE = re.compile(r"(?<![\w.+-])[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}(?![\w.-])")
IPV4_RE = re.compile(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])")
IPV6_RE = re.compile(
    r"(?<![\w:])(?:[0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}(?![\w:])|"
    r"(?<![\w:])(?:[0-9A-Fa-f]{1,4}:){1,7}:(?:[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4})*)?(?![\w:])")
TOKEN_RE = re.compile(
    r"(?<![A-Za-z0-9])(?:github_pat_[A-Za-z0-9_]{8,}|gh[pousr]_[A-Za-z0-9]{8,}|"
    r"glpat-[A-Za-z0-9_-]{8,}|npm_[A-Za-z0-9_]{8,}|sk_(?:live|test)_[A-Za-z0-9]{8,}|"
    r"sk-[A-Za-z0-9_-]{8,}|AKIA[0-9A-Z]{12,}|xox[baprs]-[A-Za-z0-9-]{8,}|"
    r"AIza[0-9A-Za-z_-]{12,}|[A-Za-z0-9_+/=-]{32,})(?![A-Za-z0-9])")
URL_CRED_RE = re.compile(r"[A-Za-z][A-Za-z0-9+.-]*://[^\s/@:]+:[^\s/@]+@[^\s]+")
URL_ANY_RE = re.compile(r"[A-Za-z][A-Za-z0-9+.-]*://[^\s]+")
SECRET_ASSIGN_RE = re.compile(
    r"(?i)((?:aws_)?(?:api[_-]?key|apikey|api[_-]?token|access[_-]?key|secret(?:[_-]?access)?[_-]?key|"
    r"auth[_-]?token|access[_-]?token|refresh[_-]?token|client[_-]?secret|private[_-]?key|"
    r"token|secret|password|passwd)\s*[:=]\s*)([\"']?)([^\s\"'`<>]+)\2")
_PATH_SEG = r"[^\s/\\\"'`<>|,;:()\[\]{}，。；：、（）【】「」《》]"
ABSOLUTE_PATH_RE = re.compile(
    r"(?<![A-Za-z0-9_./\\<>])/(?:%s+/)*%s+" % (_PATH_SEG, _PATH_SEG))
WIN_PATH_RE = re.compile(
    r"[A-Za-z]:[\\/](?:%s+[\\/])*%s+" % (_PATH_SEG, _PATH_SEG))
HOME_PATH_RE = re.compile(
    r"\$(?:\{HOME\}|HOME)(?:/%s+)+/?" % _PATH_SEG)
DOMAIN_RE = re.compile(
    r"(?<![\w@.-])(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,24}(?![\w-])")
FILE_TLDS = set(
    "py pyw sh bash zsh js mjs cjs ts tsx json jsonl md txt yml yaml toml ini cfg conf log html htm css "
    "go rb rs java c h cc cpp hpp cs php lua pl r swift kt kts scala dart vue svelte xml svg png jpg "
    "jpeg gif webp exe dll so bin lock tsv csv sql whl zip tar gz tgz pdf doc docx xls xlsx map".split())
FAC_SUBCOMMANDS = set(
    "start add pump list show mode record send dismiss ready sync goal init selfcheck repo next wt accept "
    "receipt land review form report board status issue-report align verifier agents factory doctor help".split())


def _resolve_home(home=None):
    if home:
        return os.path.abspath(os.path.expanduser(str(home)))
    return os.path.expanduser(os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.join("~", ".config"), "factory"))


def _now_iso():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def _config_path(home):
    return os.path.join(home, "config")


def _read_config_lines(home):
    try:
        with open(_config_path(home), encoding="utf-8") as f:
            return f.read().splitlines()
    except OSError:
        return []


def _config_mode(home):
    value = None
    for line in _read_config_lines(home):
        m = re.match(r"^\s*(?:export\s+)?FAC_AUTO_ISSUE\s*=\s*(.*?)\s*$", line)
        if m:
            value = m.group(1).strip().strip("\"'").lower()
    return value


def get_mode(fac_home=None):
    """当前授权档位：环境变量 FAC_AUTO_ISSUE 优先，其次 <FAC_HOME>/config，缺省 ask。"""
    home = _resolve_home(fac_home)
    env = (os.environ.get("FAC_AUTO_ISSUE") or "").strip().lower()
    if env in MODES:
        return env
    cfg = _config_mode(home)
    return cfg if cfg in MODES else DEFAULT_MODE


def is_mode_configured(fac_home=None):
    """环境变量或本机 config 至少有一个合法三档值才算已配置；非法值按未配置处理。"""
    home = _resolve_home(fac_home)
    env = (os.environ.get("FAC_AUTO_ISSUE") or "").strip().lower()
    if env in MODES:
        return True
    return _config_mode(home) in MODES


def invalid_mode_value(fac_home=None):
    """返回第一个非法档位原始值（没有则空串），供 CLI/start 给清晰提示。"""
    home = _resolve_home(fac_home)
    env = (os.environ.get("FAC_AUTO_ISSUE") or "").strip()
    if env and env.lower() not in MODES:
        return env
    cfg = _config_mode(home)
    if cfg and cfg not in MODES:
        return cfg
    return ""


def set_mode(mode, fac_home=None):
    """仅更新或追加 FAC_AUTO_ISSUE=<mode>，原子写并保留其他配置行。"""
    if mode not in MODES:
        raise ValueError("授权档位只能是 ask、auto、off（收到：%s）" % mode)
    home = _resolve_home(fac_home)
    path = _config_path(home)
    out, replaced = [], False
    for line in _read_config_lines(home):
        if re.match(r"^\s*(?:export\s+)?FAC_AUTO_ISSUE\s*=", line):
            if not replaced:
                out.append("FAC_AUTO_ISSUE=%s" % mode)
                replaced = True
        else:
            out.append(line)
    if not replaced:
        out.append("FAC_AUTO_ISSUE=%s" % mode)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "%s.tmp.%d.%d" % (path, os.getpid(), time.time_ns())
    with open(tmp, "w", encoding="utf-8") as f:
        f.write("\n".join(out).rstrip("\n") + "\n")
    os.replace(tmp, path)
    return mode


def _drafts_dir(fac_home=None):
    return os.path.join(_resolve_home(fac_home), "patrol", "issue-drafts")


def _normalize_fp(fp):
    s = str(fp or "").strip()
    if s.startswith("fac-fp:"):
        s = s[len("fac-fp:"):]
    return s if FP_STRICT_RE.match(s) else ""


def _draft_path(fp, home):
    if not isinstance(fp, str) or not FP_STRICT_RE.match(fp):
        raise ValueError("非法指纹：%r（必须是 12 位小写十六进制）" % (fp,))
    return os.path.join(_drafts_dir(home), "%s.json" % fp)


def _ledger_path(home):
    return os.path.join(_drafts_dir(home), "ledger.jsonl")


@contextlib.contextmanager
def _drafts_lock(home):
    """全机文件锁：包住读账本、查重、核日限、提交、落草稿与记账的整个临界区。"""
    d = _drafts_dir(home)
    os.makedirs(d, exist_ok=True)
    lock_path = os.path.join(d, "lock")
    fd = os.open(lock_path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def _read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _atomic_write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "%s.tmp.%d.%d" % (path, os.getpid(), time.time_ns())
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def _write_json(path, data):
    _atomic_write(path, json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n")


def _write_text(path, text):
    _atomic_write(path, text)


def _append_ledger(home, record):
    os.makedirs(_drafts_dir(home), exist_ok=True)
    row = dict(record)
    row.setdefault("ts", time.time())
    row.setdefault("t", _now_iso())
    with open(_ledger_path(home), "a", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")


def _read_ledger(home):
    rows = []
    try:
        with open(_ledger_path(home), encoding="utf-8") as f:
            for line in f:
                try:
                    row = json.loads(line.strip()) if line.strip() else None
                except ValueError:
                    row = None
                if isinstance(row, dict):
                    rows.append(row)
    except OSError:
        pass
    return rows


def _row_ts(row):
    try:
        return float(row.get("ts"))
    except (TypeError, ValueError):
        pass
    t = row.get("t")
    if isinstance(t, str) and t:
        try:
            return float(calendar.timegm(time.strptime(t, "%Y-%m-%dT%H:%M:%SZ")))
        except (ValueError, OverflowError):
            return 0.0
    return 0.0


def daily_cap():
    raw = (os.environ.get("FAC_AUTO_ISSUE_DAILY_CAP") or "").strip()
    try:
        n = int(raw) if raw else DEFAULT_DAILY_CAP
    except ValueError:
        n = DEFAULT_DAILY_CAP
    return n if n >= 0 else DEFAULT_DAILY_CAP


def sent_24h(fac_home=None):
    cutoff = time.time() - 86400
    return sum(1 for row in _read_ledger(_resolve_home(fac_home))
               if row.get("action") == "sent" and _row_ts(row) >= cutoff)


def upstream_repo():
    return (os.environ.get("FAC_UPSTREAM_REPO") or "").strip() or DEFAULT_REPO


def _skill_dir():
    """工厂安装根：优先运行时 FAC_SKILL_DIR（测试/便携注入），否则脚本所在仓库根。"""
    raw = (os.environ.get("FAC_SKILL_DIR") or "").strip()
    if raw:
        p = os.path.realpath(os.path.expanduser(raw))
        if os.path.isdir(os.path.join(p, "scripts")):
            return p
        if os.path.basename(p) == "scripts" and os.path.isdir(p):
            return os.path.dirname(p)
        return p
    return os.path.realpath(SKILL_DIR)


def _scripts_root():
    return os.path.realpath(os.path.join(_skill_dir(), "scripts"))


def _looks_absolute_path(raw):
    s = str(raw or "").strip()
    return (s.startswith("/") or s.startswith("~/") or s.startswith("~\\")
            or bool(re.match(r"^[A-Za-z]:[\\/]", s)) or s.startswith("\\\\"))


def _normalize_script(path, allow_relative=True):
    """严格白名单：只认位于工厂 scripts/ 下（或 SKILL_DIR/fac）且真实存在的路径。

    绝对路径不做任何剥前缀：不在工厂安装目录内的用户同名脚本一律不认。
    返回规范化相对路径 scripts/<rel> 或 fac；不认返回空串。
    """
    s = str(path or "").strip()
    if not s:
        return ""
    root = os.path.realpath(_skill_dir())
    scripts_root = os.path.realpath(os.path.join(root, "scripts"))
    scripts_slash = scripts_root.rstrip("/") + "/"
    fac_root = os.path.realpath(os.path.join(root, "fac"))
    if _looks_absolute_path(s):
        cand_raw = os.path.expanduser(s) if s.startswith("~/") else s
        cand = os.path.realpath(os.path.normpath(cand_raw))
        if cand == fac_root and os.path.isfile(cand):
            return "fac"
        if not cand.startswith(scripts_slash) or not os.path.isfile(cand):
            return ""
        rel = os.path.relpath(cand, scripts_root).replace(os.sep, "/")
        if not rel or rel.startswith("../") or rel == "..":
            return ""
        return "scripts/" + rel
    if not allow_relative:
        return ""
    raw = s.replace("\\", "/")
    norm = posixpath.normpath(raw)
    while norm.startswith("./"):
        norm = norm[2:]
    if norm == "fac":
        return "fac" if os.path.isfile(fac_root) else ""
    if not norm.startswith("scripts/"):
        return ""
    rel = norm[len("scripts/"):]
    if not rel or rel == ".." or rel.startswith("../") or "/../" in "/" + rel + "/":
        return ""
    cand = os.path.realpath(os.path.join(scripts_root, rel))
    if not cand.startswith(scripts_slash) or not os.path.isfile(cand):
        return ""
    rel_real = os.path.relpath(cand, scripts_root).replace(os.sep, "/")
    if not rel_real or rel_real.startswith("../") or rel_real == "..":
        return ""
    return "scripts/" + rel_real


def _frame_entry(rel, line="", func=""):
    out = rel
    if line:
        out += ":" + str(line)
    if func and re.match(r"^[A-Za-z_][A-Za-z0-9_.<>-]{0,79}$", func):
        out += " in " + func
    return out


def _sanitize_frame(frame):
    s = str(frame or "").strip()
    m = re.match(
        r"^((?:scripts/[A-Za-z0-9_][A-Za-z0-9_./-]*|fac))(?::(\d+))?"
        r"(?: in ([A-Za-z_][A-Za-z0-9_.<>-]{0,79}))?$", s)
    if not m:
        return ""
    rel = _normalize_script(m.group(1))
    if not rel:
        return ""
    return _frame_entry(rel, m.group(2) or "", m.group(3) or "")


def _factory_frames(error_text, extra_text="", source="", cmd=""):
    """只从标准栈帧头 / shell 报错行头取工厂帧；不扫源码行、异常正文或自由文本。"""
    frames = []
    text = error_text or ""
    if extra_text:
        text += "\n" + str(extra_text)
    trace_paths = []
    abs_user_frames = []
    abs_factory = []
    rel_factory = []
    for m in TRACEBACK_FRAME_RE.finditer(text):
        rawpath = m.group(1)
        trace_paths.append(rawpath)
        if _looks_absolute_path(rawpath):
            rel = _normalize_script(rawpath)
            if rel:
                cand = _frame_entry(rel, m.group(2), m.group(3) or "")
                if cand not in abs_factory:
                    abs_factory.append(cand)
            else:
                abs_user_frames.append(rawpath)
        else:
            rel = _normalize_script(rawpath)
            if rel:
                cand = _frame_entry(rel, m.group(2), m.group(3) or "")
                if cand not in rel_factory:
                    rel_factory.append(cand)
    frames.extend(abs_factory)
    if not abs_user_frames:
        frames.extend(rel_factory)
    saw_path_ref = bool(trace_paths)
    for m in SHELL_ERROR_LINE_RE.finditer(text):
        rawpath = m.group("path").strip().strip("\"'")
        if not rawpath or rawpath.startswith("File "):
            continue
        if not ("/" in rawpath or rawpath in ("fac", "./fac")):
            continue
        saw_path_ref = True
        if _looks_absolute_path(rawpath):
            rel = _normalize_script(rawpath)
        elif not abs_user_frames:
            rel = _normalize_script(rawpath)
        else:
            rel = ""
        if rel:
            cand = _frame_entry(rel, m.group("line"))
            if cand not in frames:
                frames.append(cand)
    # source/cmd 只在错误文本里完全没有任何路径引用时，才认整值就是工厂脚本路径；
    # 绝不从自由文本里正则搜 scripts/...，也不拿它覆盖用户绝对路径帧。
    if not saw_path_ref:
        for raw in (source, cmd):
            token = str(raw or "").strip().strip("\"'")
            if not token:
                continue
            rel = _normalize_script(token)
            if rel:
                cand = _frame_entry(rel)
                if cand not in frames:
                    frames.append(cand)
    seen, out = set(), []
    for frame in frames:
        if frame not in seen:
            seen.add(frame)
            out.append(frame)
    return out


def _extract_error_type(text):
    m = ERROR_TYPE_RE.search(text or "")
    if not m:
        return ""
    val = m.group(1)
    return val if SAFE_TOKEN_RE.match(val) else ""


def _classify_excluded(text, source, cmd, frames=(), error_type=""):
    blob = "\n".join(x for x in (text, source, cmd) if x)
    for name, rx in EXCLUDE_PATTERNS:
        if rx.search(blob):
            return name
    if NETWORK_TIMEOUT_RE.search(blob):
        if (source or "").strip().lower() == "upstream":
            return "network_timeout"
        if frames and not re.search(r"(?i)timeout|connection|network|socket", error_type or ""):
            return ""
        return "network_timeout"
    return ""


def classify(error_text, source="", cmd="", extra=None):
    """白名单判定：只有 agent-factory 自身内部故障才是 is_factory_bug=True。"""
    text = error_text or ""
    extra_text = ""
    if isinstance(extra, dict):
        for k in ("detail", "stderr", "error", "text", "frames"):
            if isinstance(extra.get(k), str):
                extra_text += "\n" + extra[k]
    base = {"is_factory_bug": False, "reason": "not_factory_bug", "category": "",
            "kind": "", "error_type": "", "frames": [], "normalized_frames": "", "fingerprint": ""}
    frames = _factory_frames(text, extra_text, source=source, cmd=cmd)
    error_type = _extract_error_type(text)
    excluded = _classify_excluded(text, source, cmd, frames=frames, error_type=error_type)
    if excluded:
        base["excluded"] = excluded
        return base
    category = ""
    if frames and ("Traceback" in text or "traceback" in text.lower() or re.search(r'File\s+["\']', text)):
        category = "python_traceback"
    if not category:
        markers = []
        if re.search(r"unbound variable", text, re.I):
            markers.append("bash_unbound_variable")
        if re.search(r"syntax error", text, re.I):
            markers.append("bash_syntax_error")
        if re.search(r"command not found", text, re.I):
            markers.append("bash_command_not_found")
        if markers and frames:
            category = markers[0]
            error_type = markers[0]
    if not category:
        crash = re.search(r"(?i)崩溃|循环异常|\bcrash|\bassert(?:ion)?\b|内部断言|loop (?:error|exception)", text)
        if crash and any(re.search(r"(?i)(?:^|/)(?:dispatch|pump|patrol)\.py(?::|$)", f) for f in frames):
            category = "loop_crash"
    if not category:
        return base
    if category in ("bash_unbound_variable", "bash_syntax_error", "bash_command_not_found"):
        error_type = category
    kind = error_type or category
    normalized = "|".join(frames)
    fp = hashlib.sha256((kind + "|" + normalized)[:512].encode("utf-8")).hexdigest()[:12]
    base.update({"is_factory_bug": True, "reason": "factory_bug", "category": category, "kind": kind,
                 "error_type": error_type or kind, "frames": frames, "normalized_frames": normalized,
                 "fingerprint": fp})
    return base


# ---------- 脱敏流水线 ----------

def _place_values(home):
    names = []
    for fn in ("places", "hosts"):
        try:
            with open(os.path.join(home, fn), encoding="utf-8", errors="replace") as f:
                lines = f.read().splitlines()
        except OSError:
            continue
        for line in lines:
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            parts = s.split()
            if not parts:
                continue
            names.append(parts[0])
            if fn == "hosts":
                continue
            if len(parts) >= 3:
                conn = parts[2]
                names.append(conn)
                for cand in re.split(r"[/@:]", conn):
                    if cand and cand not in ("ssh", "http", "https", "git"):
                        names.append(cand)
            for tok in parts[3:]:
                if tok.startswith("-"):
                    continue
                val = tok.split("=", 1)[1].strip("\"'") if "=" in tok else tok
                if not val:
                    continue
                names.append(val)
                if any(ch in val for ch in "@./:"):
                    for cand in re.split(r"[/@:]", val):
                        if cand and cand not in ("ssh", "http", "https", "git"):
                            names.append(cand)
    return names


def _private_values(home):
    names = []
    paths = [home, os.path.expanduser("~"), os.environ.get("HOME") or ""]
    try:
        with open(os.path.join(home, "dispatch", "projects"), encoding="utf-8", errors="replace") as f:
            for line in f:
                root = line.strip()
                if not root or root.startswith("#"):
                    continue
                paths.append(root)
                base = os.path.basename(root.rstrip("/"))
                if base:
                    names.append(base)
    except OSError:
        pass
    names.extend(_place_values(home))
    for key in ("USER", "LOGNAME"):
        v = (os.environ.get(key) or "").strip()
        if v:
            names.append(v)
    try:
        names.append(getpass.getuser())
    except Exception:
        pass
    try:
        host = socket.gethostname()
        if host:
            names.extend([host, host.split(".")[0]])
    except OSError:
        pass
    uniq, seen = [], set()
    for v in sorted((x for x in names if x), key=len, reverse=True):
        if v not in seen:
            seen.add(v)
            uniq.append(v)
    return {"paths": [p for p in dict.fromkeys(paths) if p], "names": uniq}


def _name_pattern(name):
    return re.compile(r"(?<![\w.-])%s(?![\w.-])" % re.escape(name))


def _name_hit(text, name):
    if not name:
        return False
    if len(name) <= 8:
        return bool(_name_pattern(name).search(text or ""))
    return name in (text or "")


def _replace_name(text, name, repl):
    if not name:
        return text
    if len(name) <= 8:
        return _name_pattern(name).sub(repl, text)
    return text.replace(name, repl)


def _strip_report_skeleton(text):
    """去掉报告固定模板骨架，避免把 fac/factory/agent 等固定词当私有项目名。"""
    s = str(text or "")
    s = re.sub(r"<!--\s*fac-fp:[0-9a-f]{12}\s*-->", "", s)
    s = re.sub(r"-\s*agent-factory\s*版本：", "", s)
    s = s.replace(DEFAULT_REPO, "")
    s = s.replace("agent-factory", "")
    s = re.sub(r"fac-fp:[0-9a-f]{12}", "", s)
    s = s.replace("[fac-bug]", "")
    for literal in (
            "## 工厂自身故障（自动脱敏上报）", "工厂自身故障（自动脱敏上报）",
            "- 指纹：", "- 发生次数：", "- 版本：", "- 平台：", "- Python：",
            "- Bash：", "- 子命令：", "- 错误类型：", "- 内部堆栈：",
            "- 无相对堆栈帧", "- 状态：", "- 拦截原因：", "- 预填链接：", "- 回执："):
        s = s.replace(literal, "")
    try:
        names = set(os.listdir(_scripts_root()))
    except OSError:
        names = set()

    def _drop_factory_script(m):
        rel = m.group(1)
        top = rel.split("/", 1)[0]
        return " " if top in names else m.group(0)

    s = re.sub(r"scripts/([A-Za-z0-9_][A-Za-z0-9_./-]*)", _drop_factory_script, s)
    s = re.sub(r"(?<![\w.-])fac(?=:\d)", "", s)
    return s


def _private_name_hits(text, names):
    for name in names:
        if _name_hit(text, name):
            return True
    return False


def _redact_text(text, priv):
    """强制字段清洗：整段绝对路径 -> <PATH>；项目名/机器名/地址/邮箱/URL/Token -> <REDACTED>。"""
    if not text:
        return ""
    s = str(text)
    s = URL_CRED_RE.sub("<REDACTED>", s)
    s = URL_ANY_RE.sub("<REDACTED>", s)
    # 第一步：先整段替换完整绝对路径（含 $HOME/... 和中文/Unicode 目录名），不先剥前缀
    s = HOME_PATH_RE.sub("<PATH>", s)
    s = WIN_PATH_RE.sub("<PATH>", s)
    s = ABSOLUTE_PATH_RE.sub("<PATH>", s)
    for p in sorted((x for x in priv.get("paths", []) if x), key=len, reverse=True):
        if p in s:
            s = s.replace(p, "<PATH>")
    # 第二步：再处理单独出现的裸 $HOME
    s = re.sub(r"\$(?:\{HOME\}|HOME)(?![A-Za-z0-9_])", "<PATH>", s)
    s = SECRET_ASSIGN_RE.sub(lambda m: m.group(1) + m.group(2) + "<REDACTED>" + m.group(2), s)
    s = TOKEN_RE.sub("<REDACTED>", s)
    s = EMAIL_RE.sub("<REDACTED>", s)
    s = IPV4_RE.sub("<REDACTED>", s)
    s = IPV6_RE.sub("<REDACTED>", s)
    for name in priv.get("names", []):
        s = _replace_name(s, name, "<REDACTED>")
    return DOMAIN_RE.sub(
        lambda m: m.group(0) if m.group(0).rsplit(".", 1)[-1].lower() in FILE_TLDS else "<REDACTED>", s)


def _rescan(title, body, priv, home):
    """二次复扫 fail-closed：sanitize.py 引擎 + 私有机器名/地址、$HOME 变量、邮箱/IP/任何残留绝对路径。"""
    full = str(title or "") + "\n" + str(body or "")
    dynamic = _strip_report_skeleton(full)
    reasons = []
    if sanitize is not None:
        findings = []
        try:
            sanitize._scan_bytes("issue-draft.md", full.encode("utf-8"), findings)
        except Exception:
            try:
                for idx, line in enumerate(full.splitlines(), 1):
                    sanitize._scan_text("issue-draft.md", idx, line, findings, False, False)
            except Exception:
                findings = [("issue-draft.md", 0, "scan_error")]
        for _, _, kind in findings:
            item = "sanitize:" + str(kind)
            if item not in reasons:
                reasons.append(item)
    else:
        reasons.append("sanitize_unavailable")
    if "$HOME" in full or "${HOME}" in full:
        reasons.append("home_variable")
    if any(p and p in full for p in priv.get("paths", [])):
        reasons.append("private_path")
    if any(marker in full for marker in ("/home/", "/Users/", "/tmp/", "/var/", "/opt/")):
        reasons.append("home_path")
    if "<PATH>/" in full or "<PATH>/" in dynamic:
        reasons.append("path_fragment")
    if ABSOLUTE_PATH_RE.search(full) or WIN_PATH_RE.search(full):
        reasons.append("absolute_path")
    if EMAIL_RE.search(full):
        reasons.append("email")
    if IPV4_RE.search(full) or IPV6_RE.search(full):
        reasons.append("ip_address")
    if TOKEN_RE.search(full):
        reasons.append("token")
    if _private_name_hits(dynamic, priv.get("names", [])):
        reasons.append("private_value")
    if _private_name_hits(dynamic, _place_values(home)):
        reasons.append("private_place")
    return list(dict.fromkeys(reasons))


def _rescan_url(url, priv, home):
    if not url:
        return []
    raw = str(url)
    try:
        decoded = unquote(raw)
    except Exception:
        decoded = raw
    try:
        vals = "\n".join(v for _, v in parse_qsl(urlsplit(raw).query, keep_blank_values=True))
    except Exception:
        vals = decoded
    reasons = list(_rescan("", vals, priv, home)) if vals else []
    stripped_decoded = _strip_report_skeleton(decoded)
    if "$HOME" in decoded or "${HOME}" in decoded:
        reasons.append("home_variable")
    if any(marker in decoded for marker in ("/home/", "/Users/", "/tmp/", "/var/", "/opt/")):
        reasons.append("home_path")
    if "<PATH>/" in decoded or "<PATH>/" in stripped_decoded:
        reasons.append("path_fragment")
    if ABSOLUTE_PATH_RE.search(decoded) or WIN_PATH_RE.search(decoded):
        reasons.append("absolute_path")
    if any(p and p in decoded for p in priv.get("paths", [])):
        reasons.append("private_path")
    if _private_name_hits(stripped_decoded, priv.get("names", [])):
        reasons.append("private_value")
    if _private_name_hits(stripped_decoded, _place_values(home)):
        reasons.append("private_place")
    return list(dict.fromkeys(reasons))


def _fac_version():
    try:
        with open(os.path.join(_skill_dir(), "SKILL.md"), encoding="utf-8") as f:
            m = re.search(r"^> ([0-9][^ ]*) ", f.read(), re.M)
        return m.group(1) if m else "unknown"
    except OSError:
        return "unknown"


def _bash_version():
    try:
        p = subprocess.run(["bash", "--version"], capture_output=True, text=True,
                           errors="replace", timeout=2)
        m = re.search(r"version\s+([^\s]+)", (p.stdout or "").splitlines()[0] if p.stdout else "")
        return m.group(1) if m else "unknown"
    except (OSError, subprocess.SubprocessError, IndexError):
        return "unknown"


def _safe_subcommand(cmd, source, frames, priv):
    """只输出白名单/短 token 的工厂子命令名，不从任意参数里抄业务文本。"""
    raw = str(cmd or "").strip()
    toks = raw.split()
    if toks:
        first = toks[0].strip("\"'").replace("\\", "/")
        if os.path.basename(first) in ("fac", "fac.sh"):
            if len(toks) > 1:
                sub = toks[1].strip("\"'")
                if sub in FAC_SUBCOMMANDS:
                    return _redact_text("fac " + sub, priv)[:60]
            return "fac"
        for tok in toks:
            rel = _normalize_script(tok.strip("\"'"))
            if rel:
                return os.path.basename(rel)
    if frames:
        base = frames[0].split(":", 1)[0].split(" in ", 1)[0]
        rel = _normalize_script(base)
        if rel:
            return os.path.basename(rel)
    rel = _normalize_script(str(source or "").strip())
    if rel:
        return os.path.basename(rel)
    return "unknown"


def _build_report(cls, error_text, source, cmd, priv, occurrences=1):
    """外发标题/正文只保留结构化白名单字段，绝不带原始错误文本或源码摘录。"""
    frames = []
    for frame in (cls.get("frames") or [])[:30]:
        safe = _sanitize_frame(frame)
        if safe and safe not in frames:
            frames.append(safe)
    error_type = str(cls.get("error_type") or cls.get("kind") or "UnknownError")
    if not SAFE_TOKEN_RE.match(error_type):
        error_type = "UnknownError"
    error_type = _redact_text(error_type, priv)[:80]
    version = _redact_text(_fac_version(), priv)[:40] or "unknown"
    osname = _redact_text("%s %s" % (platform.system(), platform.machine()), priv)[:80]
    pyver = _redact_text(platform.python_version(), priv)[:40]
    bashver = _redact_text(_bash_version(), priv)[:40]
    subcmd = _safe_subcommand(cmd, source, frames, priv)
    fp = str(cls.get("fingerprint") or "")
    if not FP_STRICT_RE.match(fp):
        fp = "0" * 12
    try:
        occ = max(1, int(occurrences))
    except (TypeError, ValueError):
        occ = 1
    title = _redact_text(
        "[fac-bug] %s @ %s [fac-fp:%s]" % (error_type, frames[0] if frames else subcmd, fp), priv)[:200]
    lines = [
        "<!-- fac-fp:%s -->" % fp, "## 工厂自身故障（自动脱敏上报）", "",
        "- 指纹：fac-fp:%s" % fp,
        "- 发生次数：%d" % occ,
        "- agent-factory 版本：%s" % version,
        "- 平台：%s" % osname,
        "- Python：%s" % pyver,
        "- Bash：%s" % bashver,
        "- 子命令：%s" % subcmd,
        "- 错误类型：%s" % error_type,
        "- 内部堆栈：",
    ]
    lines += ["  - %s" % frame for frame in frames[:30]] if frames else ["  - 无相对堆栈帧"]
    body = "\n".join(lines)
    summary = _redact_text("%s @ %s" % (error_type, frames[0] if frames else subcmd), priv)[:200]
    return {"title": title, "body": body, "summary": summary, "version": version,
            "platform": osname, "python": pyver, "bash": bashver, "subcommand": subcmd,
            "error_type": error_type}


def _prefill_url(repo, title, body):
    base = "https://github.com/%s/issues/new?template=bug_report.yml" % repo

    def build(t, b):
        return "%s&title=%s&body=%s" % (base, quote(t, safe=""), quote(b, safe=""))

    url = build(title, body)
    if len(url) <= MAX_URL_LEN:
        return url
    suffix = "\n…（正文已截断，完整内容见本地草稿）"
    lo, hi, best = 0, len(body), ""
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = build(title, body[:mid] + suffix)
        if len(cand) <= MAX_URL_LEN:
            best, lo = cand, mid + 1
        else:
            hi = mid - 1
    if best:
        return best
    lo, hi, best = 0, len(title), ""
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = build(title[:mid], "")
        if len(cand) <= MAX_URL_LEN:
            best, lo = cand, mid + 1
        else:
            hi = mid - 1
    return best or base[:MAX_URL_LEN]


def _draft_md(draft):
    lines = ["# %s" % draft.get("title", ""), "",
             "- 状态：%s" % draft.get("status", ""),
             "- 指纹：%s" % draft.get("fingerprint", "")]
    if draft.get("block_reason"):
        lines.append("- 拦截原因：%s" % ", ".join(draft["block_reason"]))
    if draft.get("url"):
        lines.append("- 预填链接：%s" % draft["url"])
    if draft.get("receipt"):
        lines.append("- 回执：%s" % json.dumps(draft["receipt"], ensure_ascii=False, sort_keys=True))
    return "\n".join(lines + ["", draft.get("body", ""), ""])


def _missing_draft(fp):
    return {"status": "not_found", "fp": fp, "reason": "草稿损坏或不存在",
            "message": "草稿损坏或不存在"}


def _load_draft(fp, home):
    """严格读取 <fp>.json：损坏、非 dict、缺 fp/title/body 一律返回 None。"""
    if not isinstance(fp, str) or not FP_STRICT_RE.match(fp):
        return None
    path = os.path.join(_drafts_dir(home), "%s.json" % fp)
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    data_fp = data.get("fp")
    if not isinstance(data_fp, str) or not FP_STRICT_RE.match(data_fp) or data_fp != fp:
        return None
    for key in ("title", "body"):
        if key not in data or not isinstance(data[key], str):
            return None
    return data


def _save_draft(draft, home):
    if not isinstance(draft, dict):
        return ""
    fp = draft.get("fp")
    if not isinstance(fp, str) or not FP_STRICT_RE.match(fp):
        return ""
    for key in ("title", "body"):
        if key not in draft or not isinstance(draft[key], str):
            return ""
    path = _draft_path(fp, home)
    _write_json(path, draft)
    _write_text(os.path.join(_drafts_dir(home), "%s.md" % fp), _draft_md(draft))
    return path


def _body_with_occurrences(body, n):
    text = str(body or "")
    if re.search(r"^- 发生次数：\d+$", text, re.M):
        return re.sub(r"^- 发生次数：\d+$", "- 发生次数：%d" % int(n), text, count=1, flags=re.M)
    return text


def _outgoing_reasons(draft, home):
    priv = _private_values(home)
    reasons = _rescan(draft.get("title", ""), draft.get("body", ""), priv, home)
    if not reasons and draft.get("url"):
        reasons = _rescan_url(draft["url"], priv, home)
    return list(dict.fromkeys(reasons))


def _run_gh(args, timeout=20):
    try:
        p = subprocess.run(["gh"] + list(args), capture_output=True, text=True,
                           errors="replace", timeout=timeout)
        return p.returncode, p.stdout or "", p.stderr or ""
    except (OSError, subprocess.SubprocessError):
        return 127, "", ""


def _submit_draft(draft, home, repo, dry_run=False):
    fp = draft["fp"]
    url = draft.get("url") or _prefill_url(repo, draft.get("title", ""), draft.get("body", ""))
    reasons = _outgoing_reasons(draft, home)
    if reasons:
        draft["status"] = "blocked_sensitive"
        draft["block_reason"] = reasons
        draft["url"] = ""
        draft["updated_at"] = _now_iso()
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "blocked_sensitive",
                              "mode": get_mode(home), "reasons": reasons})
        return {"status": "blocked_sensitive", "fp": fp, "mode": get_mode(home),
                "reason": "blocked_sensitive", "block_reason": reasons, "url": ""}
    draft["url"] = url
    if dry_run:
        return {"status": "dry_run", "fp": fp, "url": url, "title": draft.get("title", ""),
                "body": draft.get("body", ""), "mode": get_mode(home)}
    if not shutil.which("gh"):
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "draft", "mode": "send", "degraded": "gh_not_found"})
        return {"status": "draft", "fp": fp, "url": url, "degraded": True, "reason": "gh_not_found",
                "message": "没有 gh：用预填 GitHub URL 手动提交"}
    rc, out, _ = _run_gh(["auth", "status"], timeout=10)
    if rc != 0:
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "draft", "mode": "send", "degraded": "gh_not_authenticated"})
        return {"status": "draft", "fp": fp, "url": url, "degraded": True, "reason": "gh_not_authenticated",
                "message": "gh 未登录：用预填 GitHub URL 手动提交"}
    rc, out, _ = _run_gh(["issue", "list", "-R", repo, "--state", "open",
                          "--search", "fac-fp:%s" % fp, "--json", "number,url"], timeout=20)
    query_failed = rc != 0
    existing = []
    if not query_failed:
        try:
            parsed = json.loads(out or "")
        except (ValueError, TypeError):
            query_failed = True
            parsed = None
        if not query_failed:
            if not isinstance(parsed, list):
                query_failed = True
            else:
                existing = [
                    x for x in parsed
                    if isinstance(x, dict)
                    and (x.get("number") is not None
                         or (isinstance(x.get("url"), str) and x.get("url").strip()))
                ]
    if query_failed:
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "draft", "mode": "send", "degraded": "gh_list_failed"})
        return {"status": "draft", "fp": fp, "url": url, "degraded": True, "reason": "gh_list_failed",
                "message": "gh 查询失败：用预填 GitHub URL 手动提交"}
    if existing:
        first = existing[0]
        draft["receipt"] = {"duplicate": True, "number": first.get("number"),
                            "url": first.get("url", ""), "remote": True}
        draft["updated_at"] = _now_iso()
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "duplicate", "mode": "send",
                              "remote": True, "url": first.get("url", ""), "number": first.get("number")})
        return {"status": "duplicate", "fp": fp, "remote": True, "number": first.get("number"),
                "url": first.get("url", ""), "existing_status": "open"}
    rc, out, _ = _run_gh(["issue", "create", "-R", repo, "--title", draft.get("title", ""),
                          "--body", draft.get("body", ""), "--label", "bug,auto-report"], timeout=30)
    if rc != 0:
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "draft", "mode": "send",
                              "degraded": "gh_create_failed", "rc": rc})
        return {"status": "draft", "fp": fp, "url": url, "degraded": True, "reason": "gh_create_failed",
                "message": "gh 创建 Issue 失败：用预填 GitHub URL 手动提交"}
    issue_url = ""
    for line in (out or "").strip().splitlines():
        line = line.strip()
        if line.startswith("http://") or line.startswith("https://"):
            issue_url = line
    draft["status"] = "sent"
    draft["updated_at"] = _now_iso()
    draft["receipt"] = {"sent": True, "url": issue_url, "repo": repo, "method": "gh"}
    if issue_url:
        draft["url"] = issue_url
    _save_draft(draft, home)
    _append_ledger(home, {"fp": fp, "action": "sent", "mode": "send", "repo": repo, "url": issue_url})
    return {"status": "sent", "fp": fp, "url": issue_url or url, "receipt": draft["receipt"]}


def _record_candidate_locked(error_text, source, cmd, cls, home, auto_submit):
    mode = get_mode(home)
    if auto_submit is True and mode != "off":
        mode = "auto"
    elif auto_submit is False and mode == "auto":
        mode = "ask"
    fp = cls["fingerprint"]
    marker = "fac-fp:%s" % fp
    existing = _load_draft(fp, home) or {}
    if existing:
        existing["occurrences"] = int(existing.get("occurrences") or 1) + 1
        existing["updated_at"] = _now_iso()
        existing["body"] = _body_with_occurrences(existing.get("body", ""), existing["occurrences"])
        if existing.get("status") == "draft":
            repo = existing.get("repo") or upstream_repo()
            if existing.get("url"):
                existing["url"] = _prefill_url(repo, existing.get("title", ""), existing.get("body", ""))
            reasons = _outgoing_reasons(existing, home)
            if reasons:
                existing["status"] = "blocked_sensitive"
                existing["block_reason"] = reasons
                existing["url"] = ""
        _save_draft(existing, home)
        _append_ledger(home, {"fp": fp, "action": "duplicate", "mode": mode,
                              "existing_status": existing.get("status", ""),
                              "occurrences": existing["occurrences"]})
        if existing.get("status") == "blocked_sensitive":
            return {"status": "blocked_sensitive", "fp": fp, "fingerprint": marker, "duplicate": True,
                    "occurrences": existing["occurrences"], "block_reason": existing.get("block_reason", []), "url": ""}
        return {"status": "duplicate", "fp": fp, "fingerprint": marker,
                "existing_status": existing.get("status", ""), "occurrences": existing["occurrences"],
                "url": "" if existing.get("status") == "dismissed" else existing.get("url", "")}
    priv = _private_values(home)
    built = _build_report(cls, error_text, source, cmd, priv, occurrences=1)
    reasons = _rescan(built["title"], built["body"], priv, home)
    repo = upstream_repo()
    draft = {
        "fp": fp, "fingerprint": marker, "status": "draft", "created_at": _now_iso(),
        "updated_at": _now_iso(), "occurrences": 1, "category": cls.get("category", ""),
        "kind": cls.get("kind", ""), "error_type": cls.get("error_type", ""),
        "frames": cls.get("frames", []), "normalized_frames": cls.get("normalized_frames", ""),
        "repo": repo, "mode": mode, "title": built["title"], "body": built["body"],
        "summary": built["summary"], "version": built["version"], "platform": built["platform"],
        "python": built["python"], "bash": built.get("bash", ""), "subcommand": built["subcommand"],
        "url": "", "receipt": {},
    }
    if reasons:
        draft.update({"status": "blocked_sensitive", "block_reason": reasons, "url": ""})
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "blocked_sensitive", "mode": mode, "reasons": reasons})
        return {"status": "blocked_sensitive", "fp": fp, "fingerprint": marker, "mode": mode,
                "reason": "blocked_sensitive", "block_reason": reasons, "url": "", "occurrences": 1}
    url = _prefill_url(repo, built["title"], built["body"]) if mode in ("ask", "auto") else ""
    if url:
        url_reasons = _rescan_url(url, priv, home)
        if url_reasons:
            reasons = list(dict.fromkeys(url_reasons))
            draft.update({"status": "blocked_sensitive", "block_reason": reasons, "url": ""})
            _save_draft(draft, home)
            _append_ledger(home, {"fp": fp, "action": "blocked_sensitive", "mode": mode, "reasons": reasons})
            return {"status": "blocked_sensitive", "fp": fp, "fingerprint": marker, "mode": mode,
                    "reason": "blocked_sensitive", "block_reason": reasons, "url": "", "occurrences": 1}
    draft["url"] = url
    _save_draft(draft, home)
    _append_ledger(home, {"fp": fp, "action": "draft", "mode": mode, "repo": repo})
    if mode == "off":
        out = {"status": "draft", "fp": fp, "fingerprint": marker, "mode": "off",
               "url": "", "occurrences": 1, "draft_path": _draft_path(fp, home)}
    elif mode == "ask":
        out = {"status": "draft", "fp": fp, "fingerprint": marker, "mode": "ask",
               "url": url, "occurrences": 1, "draft_path": _draft_path(fp, home)}
    else:
        cap, used = daily_cap(), sent_24h(home)
        if used >= cap:
            _append_ledger(home, {"fp": fp, "action": "rate_limited", "mode": "auto",
                                  "sent_24h": used, "daily_cap": cap})
            out = {"status": "rate_limited", "fp": fp, "fingerprint": marker, "mode": "auto",
                   "url": url, "occurrences": 1, "sent_24h": used, "daily_cap": cap,
                   "draft_path": _draft_path(fp, home)}
        else:
            out = _submit_draft(draft, home, repo)
            if out.get("status") == "draft" and out.get("url"):
                saved = _load_draft(fp, home) or draft
                saved["updated_at"] = _now_iso()
                _save_draft(saved, home)
            out.setdefault("mode", "auto")
            out.setdefault("occurrences", 1)
            out.setdefault("fingerprint", marker)
    return out


def record_candidate(error_text, source="", cmd="", extra=None, fac_home=None, auto_submit=None):
    home = _resolve_home(fac_home)
    cls = classify(error_text, source=source, cmd=cmd, extra=extra)
    if not cls.get("is_factory_bug"):
        return {"status": "not_factory_bug", "reason": "not_factory_bug",
                "is_factory_bug": False, "excluded": cls.get("excluded", "")}
    with _drafts_lock(home):
        return _record_candidate_locked(error_text, source, cmd, cls, home, auto_submit)


def _invalid_fp_result(raw):
    msg = "参数错误：fp 必须是 12 位小写十六进制（可带 fac-fp: 前缀），收到：%s" % (raw or "（空）")
    return {"status": "invalid_fp", "fp": raw, "reason": "invalid_fp", "message": msg}


def send_draft(fp, fac_home=None, dry_run=False):
    home = _resolve_home(fac_home)
    raw = str(fp or "").strip()
    norm = _normalize_fp(raw)
    if not norm:
        return _invalid_fp_result(raw)
    fp = norm
    with _drafts_lock(home):
        draft = _load_draft(fp, home)
        if not draft:
            return _missing_draft(fp)
        status = draft.get("status", "draft")
        if status == "blocked_sensitive":
            return {"status": "blocked_sensitive", "fp": fp,
                    "block_reason": draft.get("block_reason", []), "url": ""}
        if status == "dismissed":
            return {"status": "dismissed", "fp": fp, "url": ""}
        if status == "sent":
            return {"status": "sent", "fp": fp, "already_sent": True,
                    "url": draft.get("url", ""), "receipt": draft.get("receipt", {})}
        repo = upstream_repo()
        if draft.get("repo") and not (os.environ.get("FAC_UPSTREAM_REPO") or "").strip():
            repo = draft["repo"]
        result = _submit_draft(draft, home, repo, dry_run=dry_run)
        if result.get("status") == "draft" and result.get("url"):
            saved = _load_draft(fp, home) or draft
            saved["updated_at"] = _now_iso()
            _save_draft(saved, home)
        return result


def dismiss_draft(fp, fac_home=None):
    home = _resolve_home(fac_home)
    raw = str(fp or "").strip()
    norm = _normalize_fp(raw)
    if not norm:
        return _invalid_fp_result(raw)
    fp = norm
    with _drafts_lock(home):
        draft = _load_draft(fp, home)
        if not draft:
            return _missing_draft(fp)
        draft["status"] = "dismissed"
        draft["updated_at"] = _now_iso()
        _save_draft(draft, home)
        _append_ledger(home, {"fp": fp, "action": "dismissed"})
        return {"status": "dismissed", "fp": fp}


def list_drafts(fac_home=None):
    home = _resolve_home(fac_home)
    d = _drafts_dir(home)
    out = []
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return out
    for name in names:
        if name.endswith(".json") and name != "ledger.json":
            data = _load_draft(name[:-5], home)
            if data:
                out.append(data)
    out.sort(key=lambda x: (x.get("created_at", ""), x.get("fp", "")))
    return out


def summary(fac_home=None):
    home = _resolve_home(fac_home)
    drafts = list_drafts(home)
    return {"mode": get_mode(home), "pending": sum(1 for d in drafts if d.get("status") == "draft"),
            "sent_24h": sent_24h(home), "daily_cap": daily_cap(), "drafts": drafts}


HELP = """用法：
  python3 scripts/issue_report.py [--json] list
  python3 scripts/issue_report.py [--json] show <fp>
  python3 scripts/issue_report.py [--json] send <fp> [--dry-run]
  python3 scripts/issue_report.py [--json] dismiss <fp>
  python3 scripts/issue_report.py [--json] mode [ask|auto|off]
  python3 scripts/issue_report.py [--json] record --source <来源> [--cmd <命令>] [--error <文本> | 从标准输入读]
  python3 scripts/issue_report.py --help

说明：只上报 agent-factory 自身内部故障；业务单测/构建失败、审查 NO、验收 NOT_VERIFIED、
      合并冲突、任务书拒收、第三方限流/网络超时一律 not_factory_bug。
      强制脱敏后交 scripts/sanitize.py 二次复扫，任一命中 fail-closed 熔断为本地草稿。
      授权档位：ask（默认：草稿 + 预填 URL，send 提交）/ auto（过闸后自动 gh 开单）/ off（只留本地草稿）。
      存储：<FAC_HOME>/patrol/issue-drafts/<fp>.json|.md 与 ledger.jsonl；目标仓默认 DwDestiny/agent-factory
      （FAC_UPSTREAM_REPO 可覆写）；全机 24h 上限 FAC_AUTO_ISSUE_DAILY_CAP（默认 3）。
exit：0 成功/生成草稿，1 未找到/参数错误，2 敏感熔断或非法档位。"""


def _print_result(result, as_json=False):
    if as_json:
        print(json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True))
        return
    if "drafts" in result:
        print("授权档位：%s；待确认草稿：%s；近 24h 已提交：%s/%s" % (
            result.get("mode"), result.get("pending"), result.get("sent_24h"), result.get("daily_cap")))
        for d in result.get("drafts", []):
            print("  %s  %s  %s" % (d.get("fp"), d.get("status"), d.get("title", "")))
        return
    bits = [result.get("status", "")]
    if result.get("fp"):
        bits.append("fp=" + result["fp"])
    if result.get("url"):
        bits.append("url=" + result["url"])
    if result.get("block_reason"):
        bits.append("拦截原因=" + ",".join(result["block_reason"]))
    if result.get("reason") and result.get("reason") != result.get("status"):
        bits.append("原因=" + str(result["reason"]))
    if result.get("message"):
        bits.append(str(result["message"]))
    print(" ".join(bits))


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    as_json = "--json" in argv
    if as_json:
        argv = [x for x in argv if x != "--json"]
    if not argv or argv[0] in ("-h", "--help", "help"):
        print(HELP)
        return 0
    cmd, rest = argv[0], argv[1:]
    try:
        if cmd == "mode":
            if rest:
                if rest[0] not in MODES:
                    print("非法授权档位：%s（只能是 ask、auto、off）" % rest[0], file=sys.stderr)
                    return 2
                set_mode(rest[0])
            out = {"mode": get_mode(), "configured": is_mode_configured()}
            bad = invalid_mode_value()
            if as_json:
                print(json.dumps(out, ensure_ascii=False, sort_keys=True))
            else:
                print("授权档位：%s（%s）" % (out["mode"], "已设置" if out["configured"] else "缺省"))
                if bad:
                    print("提示：忽略非法授权档位值 %s（合法值 ask/auto/off），按未配置处理" % bad,
                          file=sys.stderr)
            return 0
        if cmd == "list":
            _print_result(summary(), as_json=as_json)
            return 0
        if cmd == "show":
            if not rest:
                print("用法：issue_report.py show <fp>", file=sys.stderr)
                return 1
            raw_fp = rest[0].strip()
            fp = _normalize_fp(raw_fp)
            if not fp:
                res = _invalid_fp_result(raw_fp)
                if as_json:
                    print(json.dumps(res, ensure_ascii=False, sort_keys=True))
                else:
                    print(res["message"], file=sys.stderr)
                return 2
            draft = _load_draft(fp, _resolve_home(None))
            if not draft:
                res = _missing_draft(fp)
                if as_json:
                    print(json.dumps(res, ensure_ascii=False, sort_keys=True))
                else:
                    print("%s：%s" % (res["message"], raw_fp), file=sys.stderr)
                return 1
            print(json.dumps(draft, ensure_ascii=False, indent=2, sort_keys=True) if as_json else _draft_md(draft))
            return 0
        if cmd == "send":
            if not rest:
                print("用法：issue_report.py send <fp> [--dry-run]", file=sys.stderr)
                return 1
            dry = "--dry-run" in rest
            args = [x for x in rest if x != "--dry-run"]
            raw_fp = (args[0] if args else "").strip()
            if not _normalize_fp(raw_fp):
                res = _invalid_fp_result(raw_fp)
                if as_json:
                    print(json.dumps(res, ensure_ascii=False, sort_keys=True))
                else:
                    print(res["message"], file=sys.stderr)
                return 2
            result = send_draft(raw_fp, dry_run=dry)
            _print_result(result, as_json=as_json)
            if result.get("status") in ("not_found", "blocked_sensitive", "dismissed", "invalid_fp"):
                return 1 if result.get("status") == "not_found" else 2
            return 0
        if cmd == "dismiss":
            if not rest:
                print("用法：issue_report.py dismiss <fp>", file=sys.stderr)
                return 1
            raw_fp = rest[0].strip()
            if not _normalize_fp(raw_fp):
                res = _invalid_fp_result(raw_fp)
                if as_json:
                    print(json.dumps(res, ensure_ascii=False, sort_keys=True))
                else:
                    print(res["message"], file=sys.stderr)
                return 2
            result = dismiss_draft(raw_fp)
            _print_result(result, as_json=as_json)
            return 0 if result.get("status") == "dismissed" else 1
        if cmd == "record":
            source, cmdtxt, err = "", "", ""
            i = 0
            while i < len(rest):
                x = rest[i]
                if x == "--source" and i + 1 < len(rest):
                    source = rest[i + 1]; i += 2
                elif x == "--cmd" and i + 1 < len(rest):
                    cmdtxt = rest[i + 1]; i += 2
                elif x in ("--error", "--error-text", "--text") and i + 1 < len(rest):
                    err = rest[i + 1]; i += 2
                elif x.startswith("--source="):
                    source = x.split("=", 1)[1]; i += 1
                elif x.startswith("--cmd="):
                    cmdtxt = x.split("=", 1)[1]; i += 1
                else:
                    i += 1
            if not err and not sys.stdin.isatty():
                try:
                    err = sys.stdin.read()
                except OSError:
                    err = ""
            if not err.strip():
                print("record 要 --error <文本> 或从标准输入给错误文本", file=sys.stderr)
                return 1
            result = record_candidate(err, source=source, cmd=cmdtxt)
            _print_result(result, as_json=as_json)
            return 2 if result.get("status") == "blocked_sensitive" else 0
        print("不认识的子命令：%s（--help 看用法）" % cmd, file=sys.stderr)
        return 1
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 2
    except OSError as e:
        print("issue_report 失败：%s" % e, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
