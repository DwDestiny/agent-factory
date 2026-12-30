#!/usr/bin/env python3
"""工人自己的毛病（scripts/enginefault.py）：认故障、记全厂冷却和恢复试用。

输出目录里的 engine-fault.txt 是启动脚本给的明说（一行“<种类> <原话>”）；没有就从 stderr、relay.log、退出码和开工痕迹认常见的。
状态放 <本机配置>/engine-faults/<家>.json；拦派工仍写同一套 cooldown/<家>（“<恢复时刻> <原因>”），fac next、泵、调度室看的是同一份。
"""
import fcntl
import importlib.util
import json
import os
import re
import sys
import time
from functools import lru_cache

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import places  # noqa: E402
import placing  # noqa: E402

DOWN = "下架"
AUTH = "登录失效"
UPSTREAM = "上游故障"
STARTUP = "起不来"
TIMEOUT_ZERO = "timeout_zero"
KINDS = (DOWN, AUTH, UPSTREAM, STARTUP)
FAULT_KINDS = KINDS + (TIMEOUT_ZERO,)
SEVERE = (DOWN, AUTH)

WINDOW_S = 600          # 10 分钟内在不同的活上倒 2 次
BASE_COOLDOWN_S = 900   # 上游故障、起不来先歇 15 分钟
MAX_COOLDOWN_S = 14400  # 再倒翻倍，最多 4 小时
TIMEOUT_COOLDOWN_S = 300  # 同一引擎连续 2 次超时零产出：短冷却 5 分钟暂避，换别家
SEVERE_COOLDOWN_S = 86400
TRIAL_S = 4 * 3600      # 试用一件最长这么久（任务书最长 3 小时，留收尾余量）
TRIAL_GRACE_S = 60      # 刚登记试用的宽限：这段时间里进程/租约还没落盘不算僵尸
WAKE_DEDUPE_S = 3600


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def state_dir():
    return os.path.join(fac_home(), "engine-faults")


def safe_name(name):
    return re.sub(r"[^A-Za-z0-9._-]", "_", name or "unknown")


def state_path(family):
    return os.path.join(state_dir(), safe_name(family) + ".json")


def cooldown_path(name):
    return os.path.join(fac_home(), "cooldown", safe_name(name))


def now():
    return time.time()


def read_text(path, limit=200000):
    try:
        with open(path, "rb") as f:
            return f.read(limit).decode("utf-8", "replace")
    except OSError:
        return ""


def compact(text, limit=180):
    text = " ".join(placing.safe_text(text or "").split())
    text = re.sub(r"sk-[A-Za-z0-9_-]{8,}", "sk-…", text)
    text = re.sub(r"(?i)\b(api[\s_-]?key|token|authorization|bearer)([=:\s]+)[^\s,;]+", r"\1\2…", text)
    return text[:limit]


def atomic_write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def default_state(family):
    return {"family": family, "failures": [], "strikes": 0, "until": 0, "kind": "", "reason": "", "trial": None, "login_warned": False, "healed_at": 0}


def read_state(family):
    st = default_state(family)
    try:
        with open(state_path(family), encoding="utf-8") as f:
            got = json.load(f)
        if isinstance(got, dict):
            st.update(got)
    except (OSError, ValueError):
        pass
    if not isinstance(st.get("failures"), list):
        st["failures"] = []
    if not isinstance(st.get("trial"), (dict, type(None))):
        st["trial"] = None
    return st


def write_state(family, st):
    atomic_write(state_path(family), json.dumps(st, ensure_ascii=False, sort_keys=True) + "\n")


def update_state(family, fn):
    """拿全机这一家的锁改状态。fn(state) 的返回值原样交回。"""
    os.makedirs(state_dir(), exist_ok=True)
    lockp = os.path.join(state_dir(), safe_name(family) + ".lock")
    with open(lockp, "a+", encoding="utf-8") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        st = read_state(family)
        out = fn(st)
        write_state(family, st)
        return out


def read_cooldown(name, at=None):
    at = at or now()
    text = read_text(cooldown_path(name), 1000)
    t = placing.read_uint_text(text, 1, None)
    if t is None:
        return None
    row = text.split(None, 1)
    if at < t < at + 691200:
        return {"until": t, "reason": row[1].strip() if len(row) > 1 else ""}
    return None


def explicit_fault(outdir, since=0):
    """启动脚本明说的 engine-fault.txt。第一行“<种类> <原话>”，种类只认固定的四个；每轮开工前 fac/runner 会清掉上一轮的。"""
    path = os.path.join(outdir, "engine-fault.txt")
    line = ""
    for x in read_text(path, 4000).splitlines():
        if x.strip():
            line = x.strip()
            break
    if not line:
        return None
    parts = line.split(None, 1)
    kind = parts[0]
    if kind not in FAULT_KINDS:
        return None
    detail = parts[1].strip() if len(parts) > 1 else ""
    return {"kind": kind, "detail": compact(detail or kind), "source": "engine-fault.txt", "explicit": True}


def first_matching_line(text, pat):
    r = re.compile(pat, re.I)
    for line in (text or "").splitlines():
        if r.search(line):
            return compact(line, 180)
    m = r.search(text or "")
    return compact(m.group(0) if m else "", 180)


def worker_started(outdir):
    """工人脚本是不是真的起来过：它照约定会写 stdout/stderr；opencode 还会写 raw.ndjson。本机工人一个字不写也有 rc；
    远程驱动没派出去/拉不回来时有 driver-*.log 和 envfail，不靠这条猜。"""
    for name in ("stdout.txt", "stderr.txt", "raw.ndjson", "steps", "notes.md", "relay.log"):
        if os.path.exists(os.path.join(outdir, name)):
            return True
    if os.path.exists(os.path.join(outdir, "rc")):
        return not any(os.path.exists(os.path.join(outdir, x)) for x in ("driver-start.log", "driver-pull.log", "driver-push.log"))
    return False


def activity_seen(outdir):
    """有没有真动手或说出原因的一步：报告、错误输出、步数、notes、opencode 的非空事件流。空壳 stdout/stderr 不算。"""
    for name in ("stdout.txt", "stderr.txt", "steps", "notes.md", "raw.ndjson"):
        try:
            if os.path.getsize(os.path.join(outdir, name)) > 0:
                return True
        except OSError:
            pass
    return False


_TB_FILE_RE = re.compile(r'^\s*File\s+"[^"]*",\s*line\s+\d+(?:,\s*in\s+.*)?$')
_TB_CARET_RE = re.compile(r'^\s*[\^~]+\s*$')


def _strip_traceback_source(text):
    """去掉 Python traceback 的 File 引用行和紧跟的至多 1 行缩进源码及可选 caret 行，
    免得源码里的 502 被当成上游 502 故障；不吞后续带缩进的真实错误/状态码行。"""
    out = []
    lines = (text or "").splitlines()
    i = 0
    while i < len(lines):
        line = lines[i]
        if _TB_FILE_RE.match(line):
            i += 1
            if i < len(lines) and lines[i][:1] in (" ", "\t") and not _TB_FILE_RE.match(lines[i]):
                i += 1
            if i < len(lines) and _TB_CARET_RE.match(lines[i]):
                i += 1
            continue
        out.append(line)
        i += 1
    return "\n".join(out)


_TIMEOUT_RE = re.compile(
    r"(?i)(?:request\s+timed\s+out|APITimeoutError|ReadTimeout|"
    r"timed\s+out\s+after(?:\s+\d+(?:\.\d+)?\s*(?:ms|milliseconds?|s|secs?|seconds?|m|mins?|minutes?))?)"
)
_TIMEOUT_DISCUSS_RE = re.compile(
    r"(?i)(?:修复|处理|测试|评审|讨论|文档|说明|注释|用例|通过|改了|提到|新增|补充|覆盖|验证|"
    r"\bfix(?:ed|es)?\b|\bhandl(?:e|ed|ing)\b|\btests?\b|\bassert\b|\bpytest\b|"
    r"\bdocs?\b|\breadme\b|\bcomments?\b|\bmentions?\b|\bdiscuss(?:ed|es|ing)?\b|\breview\b|\bcoverage\b)"
)
_TIMEOUT_CODE_RE = re.compile(r"^\s*(?:#|//|/\*|\*|raise\s|return\s|def\s|class\s|print\s*\(|assert\s)")
_TIMEOUT_STRONG_RE = re.compile(
    r"(?i)(?:^|[\s:：.])(?:[A-Za-z_][A-Za-z0-9_.]*\.)?(?:APITimeoutError|ReadTimeout|TimeoutError|Error|Exception)\s*:|"
    r"^Traceback\b|^\s*E\s+\w|(?:HTTP|status)\s*[45]\d\d"
)

_BILLING_FAULT_RE = re.compile(r"(?i)\b(?:wallet_required|payment_required|insufficient_balance|billing_error)\b|付费钱包|(?:\bHTTP(?:/\d(?:\.\d)?)?|\bstatus(?:\s*_?code)?|\b(?:API\s*)?Error(?:\s+code)?)\s*[:=\-]?\s*402\b|\b402\s+payment\s+required\b")

_ENGINE_CLASSIFY = None


def _engine_classify():
    """懒加载同仓 scripts/engines/engine-classify.py（文件名带连字符，用 importlib）。"""
    global _ENGINE_CLASSIFY
    if _ENGINE_CLASSIFY is None:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "engines", "engine-classify.py")
        try:
            spec = importlib.util.spec_from_file_location("fac_engine_classify", path)
            if spec is None or spec.loader is None:
                return None
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)
        except Exception:
            return None
        _ENGINE_CLASSIFY = mod
    return _ENGINE_CLASSIFY


def _classify_billing_hit(blob):
    """计费判定单一真源：逐文件流复用 engine-classify._billing_hit(blob)。"""
    mod = _engine_classify()
    fn = getattr(mod, "_billing_hit", None) if mod is not None else None
    if not callable(fn):
        return ""
    try:
        return fn(blob or "") or ""
    except Exception:
        return ""


def _zero_output(outdir):
    """stdout 没写出有效报告（缺失、空或只有空白）：算零产出。"""
    p = os.path.join(outdir, "stdout.txt")
    try:
        with open(p, "rb") as f:
            data = f.read(65536)
    except OSError:
        return True
    return not data.strip()


def _timeout_fault_line(text):
    """真实超时报错语境：排除 traceback 源码行与评审/报告里的正常讨论。"""
    for line in _strip_traceback_source(text).splitlines():
        line = (line or "").strip()
        if not line or not _TIMEOUT_RE.search(line):
            continue
        if _TIMEOUT_CODE_RE.match(line):
            continue
        if _TIMEOUT_DISCUSS_RE.search(line) and not _TIMEOUT_STRONG_RE.search(line):
            continue
        if re.search(r"(?i)timed\s+out\s+after\b", line):
            if not (re.search(r"(?i)timed\s+out\s+after\s+\d", line)
                    or re.search(r"(?i)(?:\berror\b|\bexception\b|\bfailed\b|\baborted\b|HTTP\s*[45]\d\d|超时)", line)):
                continue
        return line
    return ""


_FENCE_OPEN_RE = re.compile(r"^[ \t]*(`{3,}|~{3,})")
_FENCE_MARK_RE = re.compile(r"(?m)^([ \t]*)(?:`{3,}|~{3,})")
_DIFF_META_RE = re.compile(
    r"^(?:diff\s+--git\s|index\s+[0-9a-f]+\.\.[0-9a-f]+|@@\s+-\d+|---\s+[ab]/|\+\+\+\s+[ab]/)"
)
_DIFF_LINE_RE = re.compile(
    r"^[+-](?:\s|$|(?:return|const|let|var|if|elif|else|for|while|def|class|function|async|"
    r"try|catch|throw|raise|assert|import|export|location|try_files|error_page|proxy_pass|"
    r"upstream|server_name|listen|rewrite|add_header)\b)"
)
_FAULT_CODE_LINE_RE = re.compile(
    r"^\s*(?:#|//|/\*|\*|"
    r"(?:raise|return|def|class|assert|import|from|const|let|var|function|async\s+function|"
    r"export|throw|yield|package|func|type|interface|struct|enum)\b|"
    r"(?:print|console\.\w+|expect|describe|it|test)\s*\(|"
    r"(?:>\s*)?(?:E\s+)?(?:AssertionError\b|assert\b))"
)
_NGINX_CFG_RE = re.compile(
    r"(?i)^\s*(?:try_files|error_page|proxy_pass|fastcgi_pass|uwsgi_pass|location(?!\s*:)|"
    r"server_name|listen|rewrite|add_header|proxy_set_header|upstream\s+[A-Za-z0-9_.-]+\s*\{)\b"
)
_NGINX_EQ_STATUS_RE = re.compile(r"(?:^|\s)=[45]\d\d(?:\s*;|\b)")
_GREP_CODE_LINE_RE = re.compile(r"^\s*(?:[A-Za-z0-9_./-]+\.[A-Za-z0-9]+:\d+:\s*|\d+\s*\|\s+)")
_TEST_LINE_RE = re.compile(
    r"(?i)(?:^\s*(?:PASS|FAIL|OK|SKIP|SKIPPED|PASSED|FAILED)\s+\S|"
    r"^\s*(?:[A-Za-z0-9_./-]+::)?test_[A-Za-z0-9_]+(?:\s*\([^)]*\))?(?:\s*(?:\.\.\.|[:\-]|PASS|PASSED|FAIL|FAILED|OK|SKIP|SKIPPED|\[\s*\d+%\])|\s*$)|"
    r"^\s*(?:✓|✔|✅|×|✗|ok\s+\d+|not\s+ok\s+\d+)\s+|"
    r"\b(?:PASS|PASSED)\s*$)"
)
_CODE_STATUS_EXPR_RE = re.compile(
    r"(?i)(?:\.(?:status|sendStatus|code|statusCode)\s*\(\s*[45]\d\d\s*\)|"
    r"\bstatus(?:_?code|Code)?\s*===?\s*[45]\d\d\b|"
    r"\bsend_error\s*\(\s*[45]\d\d\s*\)|"
    r"\.(?:toBe|toEqual|toMatch)\s*\([^)\n]{0,120}\b[45]\d\d\b)"
)
_MD_ITEM_OR_CODE_RE = re.compile(r"^\s*(?:[-*+>]\s|`{1,3}|~~~)")
_FAULT_DISCUSS_RE = re.compile(
    r"(?i)(?:修复|处理|测试|评审|讨论|文档|说明|注释|用例|通过|改了|提到|新增|补充|覆盖|验证|期望|预期|断言|模拟|示例|"
    r"(?<![A-Za-z0-9_-])(?:fix(?:ed|es)?|handl(?:e|ed|ing)|tests?|assert(?:ion)?|pytest|vitest|jest|mocha|spec|"
    r"mock(?:ed|ing)?|stub(?:bed)?|expect(?:ed|s)?|docs?|readme|comments?|mentions?|"
    r"discuss(?:ed|es|ing)?|review|coverage|passed|passing|example|sample)(?![A-Za-z0-9_-]))"
)
_REPORT_DONE_CN_RE = re.compile(
    r"已(?:修复|修完|修好|改好|更新|解决|验证|补齐|覆盖)|修复了|测试(?:通过|全过|全绿)"
)
_REPORT_DONE_EN_RE = re.compile(
    r"(?i)(?<![A-Za-z0-9_-])(?:fixed|resolved|verified|passed|all\s+tests?\s+passed)(?![A-Za-z0-9_-])"
)
_NEGATED_DONE_EN_RE = re.compile(
    r"(?i)\b(?:not|never|cannot|can't|couldn't|could\s+not|unable\s+to|fail(?:ed|s)?\s+to)"
    r"\s+(?:be\s+)?(?:fixed|resolved|verified|passed)\b"
)
_HEAD_REPORT_TAIL_EN_RE = re.compile(
    r"(?i)(?:\bfixed\b|\ball\s+tests?\s+passed\b|\b(?:updated|resolved|verified)\s*[.。!！]?$)"
)
_TS_PREFIX_RE = re.compile(
    r"^(?:\s*(?:\[\d{4}-\d{2}-\d{2}[^\]]*\]|"
    r"\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?))+"
)
_LOG_PREFIX_RE = re.compile(
    r"^(?:\s*(?:\[\d{4}-\d{2}-\d{2}[^\]]*\]|"
    r"\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?|"
    r"\[(?:ERROR|ERR|FATAL|WARN|WARNING|CRITICAL)\]|"
    r"(?:ERROR|ERR|FATAL)\s*[:：]?\s*))+",
    re.I,
)
_STRONG_FAULT_HEAD_RE = re.compile(
    r"(?i)^(?:"
    r"\[(?:ERROR|ERR|FATAL|CRITICAL)\]\s*|"
    r"HTTP(?:/\d(?:\.\d)?)?\s*[:=]?\s*[45]\d\d\b|"
    r"(?:[A-Za-z_][A-Za-z0-9_.]*\.)?[A-Za-z_]\w*(?:Error|Exception|Fault)\b\s*[:(]|"
    r"(?:API\s+)?(?:Error|Exception|Fatal|Failed|ERR)\b\s*[:：(\-]|"
    r"status(?:_?code)?\s*[:=]\s*[45]\d\d\b|"
    r"[45]\d\d\s+(?:not\s+found|unauthorized|forbidden|bad\s+gateway|service\s+unavailable|"
    r"gateway\s+time[\s-]?out|internal\s+server\s+error|model[_ -]?not[_ -]?found)|"
    r"\{\s*['\"]?(?:error|errors|status|code|type|message)['\"]?\s*:|"
    r"(?:模型出错|错误|报错|异常|失败|故障)\s*[:：]"
    r")"
)
_RELAY_RECORD_RE = re.compile(r"(?i)^line=\S+\s+(?:status=\d{3}\b|error=[A-Za-z_]\w*)")
_RELAY_STATUS_404_RE = re.compile(r"(?i)\bstatus=404\b")
_JSON_FIELD_LINE_RE = re.compile(r'^\s*["\'][A-Za-z0-9_.-]+["\']\s*:\s*')
_HTTP_HEADER_LINE_RE = re.compile(r"^[A-Za-z][A-Za-z0-9-]*:\s*")

_MODEL_NOT_FOUND_RE = re.compile(r"(?i)\bmodel[_ -]?not[_ -]?found(?:error|exception)?\b")
_HTTP_404_CTX_RE = re.compile(
    r"(?i)(?:\bHTTP(?:/\d(?:\.\d)?)?|\bstatus(?:\s*_?code)?|\b(?:API\s*)?error(?:\s+code)?)\s*[:=\-]?\s*404\b"
    r"|[\"'](?:status|status_code|statusCode|code)[\"']\s*:\s*[\"']?404[\"']?(?=\s*[,}\]]|$)"
    r"|\b404\s+(?:not\s+found|model|error|status\b|client\s+error|模型|不存在)"
    r"|\b404\s*[:：\-]"
)
_HTTP_404_HEADER_RE = re.compile(
    r"(?i)(?:\bHTTP(?:/\d(?:\.\d)?)?\s*[:=]?\s*404\b|"
    r"\bstatus(?:\s*_?code)?\s*[:=]\s*404\b|"
    r"\b(?:API\s*)?error(?:\s+code)?\s*[:=\-]?\s*404\b|"
    r"^\s*404\s+(?:not\s+found|error|client\s+error)\b|"
    r"[\"'](?:status|status_code|statusCode|code)[\"']\s*:\s*[\"']?404[\"']?(?=\s*[,}\]]|$))"
)
_MODEL_WORD_RE = re.compile(r"(?i)\bmodels?\b|模型")
_NOT_FOUND_WORD_RE = re.compile(r"(?i)\b(?:not[\s_]+found(?:[_ ]error)?|does\s+not\s+exist)\b|不存在")
_MODEL_COLON_RE = re.compile(r"(?i)\bmodel\s*:\s*\S+")

_AUTH_401_CTX_RE = re.compile(
    r"(?i)(?:\bHTTP(?:/\d(?:\.\d)?)?|\bstatus(?:\s*_?code)?|\b(?:API\s*)?error(?:\s+code)?)\s*[:=\-]?\s*401\b"
    r"|[\"'](?:status|status_code|statusCode|code)[\"']\s*:\s*[\"']?401[\"']?(?=\s*[,}\]]|$)"
    r"|\b401\s+(?:unauthorized|authentication|invalid|error|status\b|client\s+error|登录|未授权)"
    r"|\b401\s*[:：\-]\s*(?:unauthorized|invalid|auth|token|登录|未授权)"
)
_AUTH_STRONG_RE = re.compile(
    r"(?i)\binvalid[\s_-]*(?:api[\s_-]*)?key\b"
    r"|\bauthentication[\s_-]*(?:failed|error|required|invalid|expired)\b"
    r"|\b(?:failed|invalid)[\s_-]+authentication\b"
    r"|\bAuthenticationError\b"
    r"|\btoken[\s_-]*expired\b|\bexpired[\s_-]*token\b"
    r"|\binvalid[\s_-]+(?:auth|bearer|oauth|access|refresh|api|jwt|session|id)[\s_-]+token\b"
    r"|\b(?:auth|bearer|oauth|access|refresh|api|jwt|session|id)[\s_-]+token[\s_-]+invalid\b"
    r"|\blogin[\s_-]*required\b|\bnot[\s_-]*logged[\s_-]*in\b"
    r"|未登录|登录失效|登录已过期"
)
_AUTH_UNAUTH_RE = re.compile(r"(?i)\bunauthorized(?:error|exception)?\b")
_AUTH_403_CTX_RE = re.compile(
    r"(?i)(?:\bHTTP(?:/\d(?:\.\d)?)?|\bstatus(?:\s*_?code)?|\b(?:API\s*)?error(?:\s+code)?)\s*[:=\-]?\s*403\b"
    r"|[\"'](?:status|status_code|statusCode|code)[\"']\s*:\s*[\"']?403[\"']?(?=\s*[,}\]]|$)"
    r"|\b403\s+(?:forbidden|access\s+denied|permission|error|status\b|client\s+error)"
    r"|\b403\s*[:：\-]\s*(?:forbidden|access|permission|denied)"
)
_AUTH_403_STRONG_RE = re.compile(
    r"(?i)\bpermission[\s_-]*denied\b[^\n]{0,160}?\b(?:api|model|provider|account)\b"
    r"|\b(?:ForbiddenError|AccessDeniedError)\b"
)
_AUTH_FORBIDDEN_RE = re.compile(r"(?i)\b(?:forbidden|access[\s_-]*denied)\b")
_JSON_STATUS_PROP_RE = re.compile(
    r"(?i)[\"'](?:status|status_code|statusCode|code)[\"']\s*:\s*[\"']?[45]\d\d[\"']?(?=\s*[,}\]]|$)"
)
_JSON_ERROR_STRUCT_RE = re.compile(r"(?i)[\"'](?:error|errors|message|detail)[\"']\s*:")
_HTTP_ERROR_PREFIX_RE = re.compile(
    r"(?i)^(?:HTTP(?:/\d(?:\.\d)?)?\s*[:=]?\s*[45]\d\d\b|"
    r"(?:API\s+)?(?:Error|Exception|Fatal|Failed|ERR)\b|"
    r"status(?:_?code)?\s*[:=]\s*[45]\d\d\b|"
    r"[45]\d\d\s+(?:unauthorized|forbidden|not\s+found|bad\s+gateway|service\s+unavailable|"
    r"internal\s+server\s+error|gateway\s+time[\s-]?out)\b)"
)

_UPSTREAM_5XX_CTX_RE = re.compile(
    r"(?i)(?:\bHTTP(?:/\d(?:\.\d)?)?|\bstatus(?:\s*_?code)?|\b(?:API\s*)?error(?:\s+code)?)\s*[:=\-]?\s*5\d\d\b"
    r"|[\"'](?:status|status_code|statusCode|code)[\"']\s*:\s*[\"']?5\d\d[\"']?(?=\s*[,}\]]|$)"
    r"|\b5\d\d\s+(?:bad\s+gateway|service\s+unavailable|gateway\s+time[\s-]?out|"
    r"internal\s+server\s+error|server\s+error|insufficient\s+storage|not\s+implemented|"
    r"loop\s+detected|upstream|overloaded|origin\b|web\s+server|"
    r"cloudflare|a\s+timeout\s+occurred|timeout\b|error\b)"
)
_UPSTREAM_PHRASE_RE = re.compile(
    r"(?i)\bbad[\s_-]*gateway(?:error|exception)?\b"
    r"|\bgateway[\s_-]*time[\s_-]?out(?:error|exception)?\b"
    r"|\bservice[\s_-]*unavailable(?:error|exception)?\b"
    r"|\binternal[\s_-]*server[\s_-]*error(?:exception)?\b"
    r"|\b(?:this\s+|the\s+)?model[\s_-]*is[\s_-]*(?:currently[\s_-]*)?unavailable\b"
    r"|\btemporarily[\s_-]*unavailable\b"
    r"|\boverloaded[_ -]?error\b"
    r"|\b(?:server|model|api|service|system)\s+(?:is\s+)?overloaded\b"
    r"|^\s*overloaded\b"
    r"|\b(?:model|server|engine)[\s_-]*(?:is[\s_-]*)?busy\b"
    r"|\bcapacity[\s_-]*exceeded\b"
    r"|\bcould[\s_-]*not[\s_-]*complete[\s_-]*this[\s_-]*request\b"
    r"|\bupstream[\s_-]*(?:connect[\s_-]*error|request[\s_-]*timeout|timed[\s_-]*out|error|unavailable|disconnect|reset)\b"
    r"|\ball\s+upstream\s+lines\s+failed\b"
)
_CONNECT_FAULT_RE = re.compile(
    r"(?i)\bconnection[\s_-]*(?:refused|reset|timed?[\s_-]*out)(?:error|exception)?\b"
    r"|\bcould[\s_-]*not[\s_-]*connect\b"
    r"|\bnetwork[\s_-]*unreachable\b"
    r"|\btemporary[\s_-]*failure[\s_-]*in[\s_-]*name[\s_-]*resolution\b"
    r"|\bname[\s_-]*or[\s_-]*service[\s_-]*not[\s_-]*known\b"
    r"|\b(?:econnrefused|etimedout|gaierror)\b"
    r"|\bline=\S+\s+error=(?:gaierror|TimeoutError|URLError|SSLError|RemoteDisconnected|BadStatusLine|ConnectionError|ConnectionAbortedError)\b"
    r"|连不上"
)
_STARTUP_FAULT_RE = re.compile(
    r"(?i)\bcommand[\s_-]*not[\s_-]*found\b"
    r"|\bno[\s_-]*such[\s_-]*file[\s_-]*or[\s_-]*directory\b"
    r"|起不来"
)


def _strip_fenced_blocks(text):
    """O(N) 逐行状态机剥掉闭合 Markdown 代码块；未闭合围栏原样保留。"""
    out = []
    buf = None
    fence = ""
    for line in (text or "").split("\n"):
        if buf is not None:
            buf.append(line)
            if line.strip(" \t") == fence:
                out.append("")
                buf = None
                fence = ""
            continue
        m = _FENCE_OPEN_RE.match(line)
        if m:
            buf = [line]
            fence = m.group(1)
            continue
        out.append(line)
    if buf is not None:
        out.extend(buf)
    return "\n".join(out)


def _clean_fault_text(text):
    """剥掉闭合 Markdown 代码块与 Python traceback 源码行，避免把工具回显的源码/配置当成上游故障。"""
    return _strip_traceback_source(_strip_fenced_blocks(text or ""))


@lru_cache(maxsize=4096)
def _is_noise_line(line):
    """排除 diff、源码、Nginx 配置、单测通过/断言输出、Markdown 列表/行内代码等非 CLI 真实错误行。"""
    s = (line or "").strip()
    if not s or _TB_FILE_RE.match(line) or _TB_CARET_RE.match(line):
        return True
    if _DIFF_META_RE.match(line) or _DIFF_LINE_RE.match(line):
        return True
    if _FAULT_CODE_LINE_RE.match(line) or _NGINX_CFG_RE.match(line) or _NGINX_EQ_STATUS_RE.search(line):
        return True
    m = _GREP_CODE_LINE_RE.match(line)
    if m:
        rest = line[m.end():].lstrip()
        if not (_STRONG_FAULT_HEAD_RE.match(rest) or _STARTUP_FAULT_RE.match(rest)):
            return True
    if _MD_ITEM_OR_CODE_RE.match(line):
        return True
    if _TEST_LINE_RE.search(s):
        return True
    if _CODE_STATUS_EXPR_RE.search(s):
        return True
    return False


@lru_cache(maxsize=4096)
def _relay_record_line(line):
    """取去掉时间戳/日志前缀后的结构化 relay 记录行；不是 relay 记录返回空串。"""
    s = (line or "").strip()
    if not s:
        return ""
    no_ts = _TS_PREFIX_RE.sub("", s).lstrip()
    body = _LOG_PREFIX_RE.sub("", s).lstrip()
    if _RELAY_RECORD_RE.match(no_ts):
        return no_ts
    if _RELAY_RECORD_RE.match(body):
        return body
    return ""


def _relay_has_404(text):
    for raw in (text or "").splitlines():
        rec = _relay_record_line(raw)
        if rec and _RELAY_STATUS_404_RE.search(rec):
            return True
    return False


def _is_discussion_line(line):
    """排除无强协议错误头的评审/汇报/文档/单测讨论行；保留结构化 relay 记录与否定校验报错。"""
    s = (line or "").strip()
    if not s:
        return True
    no_ts = _TS_PREFIX_RE.sub("", s).lstrip()
    body = _LOG_PREFIX_RE.sub("", s).lstrip()
    if _relay_record_line(s):
        return False
    if _REPORT_DONE_CN_RE.search(s):
        return True
    strong_head = bool(_STRONG_FAULT_HEAD_RE.match(no_ts) or _STRONG_FAULT_HEAD_RE.match(body))
    if not _NEGATED_DONE_EN_RE.search(s):
        if strong_head:
            if _HEAD_REPORT_TAIL_EN_RE.search(s):
                return True
        elif _REPORT_DONE_EN_RE.search(s):
            return True
    if _FAULT_DISCUSS_RE.search(s) and not strong_head:
        return True
    return False


def _isolated_json_status(line):
    """单行孤立 JSON/JS status/code 属性不算真实 HTTP 错误，除非带协议错误头或错误结构。"""
    s = (line or "").strip()
    if not _JSON_STATUS_PROP_RE.search(s):
        return False
    no_ts = _TS_PREFIX_RE.sub("", s).lstrip()
    body = _LOG_PREFIX_RE.sub("", s).lstrip()
    if _HTTP_ERROR_PREFIX_RE.match(no_ts) or _HTTP_ERROR_PREFIX_RE.match(body):
        return False
    if _JSON_ERROR_STRUCT_RE.search(s):
        return False
    if "{" in s and "}" in s:
        return False
    return True


def _match_down_stream(lines, relay_404=False):
    """逐行（或同一相邻 API 404 错误块内）识别模型下架，绝不跨无关日志行拼接。"""
    n = len(lines)
    for i, raw in enumerate(lines):
        if _is_noise_line(raw) or _is_discussion_line(raw):
            continue
        line = raw.strip()
        if _MODEL_NOT_FOUND_RE.search(line):
            return line
        if _HTTP_404_CTX_RE.search(line) and _MODEL_WORD_RE.search(line) and _NOT_FOUND_WORD_RE.search(line):
            return line
        if relay_404 and _MODEL_WORD_RE.search(line) and _NOT_FOUND_WORD_RE.search(line):
            no_ts = _TS_PREFIX_RE.sub("", line).lstrip()
            body = _LOG_PREFIX_RE.sub("", line).lstrip()
            if _STRONG_FAULT_HEAD_RE.match(no_ts) or _STRONG_FAULT_HEAD_RE.match(body):
                return line
        if _HTTP_404_HEADER_RE.search(line):
            is_http_resp = bool(re.match(r"(?i)^HTTP(?:/\d(?:\.\d)?)?\s+404\b", _TS_PREFIX_RE.sub("", line).lstrip()))
            in_json = "{" in line
            blank_skipped = False
            header_lines = 0
            body_lines = 0
            saw_not_found = False
            saw_model = False
            for j in range(i + 1, min(n, i + 28)):
                nxt_raw = lines[j]
                nxt = nxt_raw.strip()
                if not nxt:
                    if is_http_resp and not in_json and not blank_skipped and j + 1 < n and lines[j + 1].lstrip().startswith("{"):
                        blank_skipped = True
                        continue
                    break
                if is_http_resp and not in_json and not blank_skipped and _HTTP_HEADER_LINE_RE.match(nxt) and header_lines < 20:
                    header_lines += 1
                    continue
                if _is_noise_line(nxt_raw):
                    break
                if "{" in nxt:
                    in_json = True
                json_field = bool(in_json and _JSON_FIELD_LINE_RE.match(nxt))
                if not json_field and _is_discussion_line(nxt_raw):
                    break
                if json_field and (_REPORT_DONE_CN_RE.search(nxt) or (not _NEGATED_DONE_EN_RE.search(nxt) and _HEAD_REPORT_TAIL_EN_RE.search(nxt))):
                    break
                has_model = bool(_MODEL_WORD_RE.search(nxt) or _MODEL_COLON_RE.search(nxt))
                has_not_found = bool(_NOT_FOUND_WORD_RE.search(nxt))
                if _MODEL_NOT_FOUND_RE.search(nxt) or (has_model and (has_not_found or (in_json and saw_not_found))) or (in_json and has_not_found and saw_model):
                    return "{} {}".format(line, nxt)
                if in_json:
                    if has_model:
                        saw_model = True
                    if has_not_found:
                        saw_not_found = True
                if nxt in ("{", "}", "},") or json_field:
                    body_lines += 1
                    if body_lines >= 8:
                        break
                    continue
                body_lines += 1
                if body_lines >= 2:
                    break
    return ""


def _match_auth_stream(lines):
    """逐行识别真实 401/403 登录或鉴权失效，排除代码/diff/单测/讨论行与孤立单词。"""
    for raw in lines:
        if _is_noise_line(raw) or _is_discussion_line(raw):
            continue
        line = raw.strip()
        no_ts = _TS_PREFIX_RE.sub("", line).lstrip()
        body = _LOG_PREFIX_RE.sub("", line).lstrip()
        if (_AUTH_401_CTX_RE.search(line) and not _isolated_json_status(line)) or _AUTH_STRONG_RE.search(line):
            return line
        if _AUTH_UNAUTH_RE.search(line) and (
            _STRONG_FAULT_HEAD_RE.match(no_ts)
            or _STRONG_FAULT_HEAD_RE.match(body)
            or re.match(r"(?i)^unauthorized\b", body)
            or re.search(r"(?i)\b(?:error|failed|denied|api|token|key|auth)\b", body)
        ):
            return line
    for raw in lines:
        if _is_noise_line(raw) or _is_discussion_line(raw):
            continue
        line = raw.strip()
        no_ts = _TS_PREFIX_RE.sub("", line).lstrip()
        body = _LOG_PREFIX_RE.sub("", line).lstrip()
        if (_AUTH_403_CTX_RE.search(line) and not _isolated_json_status(line)) or _AUTH_403_STRONG_RE.search(line):
            return line
        if _AUTH_FORBIDDEN_RE.search(line) and (
            _STRONG_FAULT_HEAD_RE.match(no_ts)
            or _STRONG_FAULT_HEAD_RE.match(body)
            or re.match(r"(?i)^(?:forbidden|access[\s_-]*denied)\b", body)
        ):
            return line
    return ""


def _match_upstream_stream(lines):
    """逐行识别真实上游 5xx / 忙 / 过载 / 不可用报错，避免裸三位数字、孤立 upstream 词或业务码误伤。"""
    for raw in lines:
        if _is_noise_line(raw) or _is_discussion_line(raw):
            continue
        line = raw.strip()
        if (_UPSTREAM_5XX_CTX_RE.search(line) and not _isolated_json_status(line)) or _UPSTREAM_PHRASE_RE.search(line):
            return line
    return ""


def _match_regex_stream(lines, pat):
    for raw in lines:
        if _is_noise_line(raw) or _is_discussion_line(raw):
            continue
        line = raw.strip()
        if pat.search(line):
            return line
    return ""


def infer_fault(outdir, rc=None, started=0):
    """没写 engine-fault.txt 时认常见的。认不出返回 None；机器、场所的事不在这里猜。"""
    if not outdir:
        return None
    if read_text(os.path.join(outdir, "envfail"), 1000).strip():
        return None   # fac 已经认下机器/远程/收尾的环境失败，照旧换场所
    try:
        if rc is not None and not isinstance(rc, bool) and int(rc) == 0:
            return None
    except (TypeError, ValueError):
        pass
    blobs = []
    blob_names = []
    for name in ("stderr.txt", "relay.log", "driver-remote.log"):
        t = read_text(os.path.join(outdir, name))
        if not t:
            continue
        blobs.append(t)
        blob_names.append(name)
    cleaned_texts = [_clean_fault_text(t) for t in blobs]
    billing_hit = ""
    for ct in cleaned_texts:
        billing_hit = _classify_billing_hit(_FENCE_MARK_RE.sub(r"\1", ct))
        if billing_hit:
            break
    cleaned_streams = [ct.splitlines() for ct in cleaned_texts]
    relay_404 = any(name == "relay.log" and _relay_has_404(ct) for name, ct in zip(blob_names, cleaned_texts))
    text = _strip_traceback_source("\n".join(blobs))
    def hit_line(kind, detail):
        return {"kind": kind, "detail": compact(detail), "source": "stderr/relay", "explicit": False}
    for name, lines in zip(blob_names, cleaned_streams):
        m = _match_down_stream(lines, relay_404=(name == "stderr.txt" and relay_404))
        if m:
            return hit_line(DOWN, m)
    for lines in cleaned_streams:
        m = _match_auth_stream(lines)
        if m:
            return hit_line(AUTH, m)
    if billing_hit:
        return {"kind": UPSTREAM, "detail": compact(billing_hit), "source": "stderr/relay", "explicit": False}
    for lines in cleaned_streams:
        m = _match_upstream_stream(lines)
        if m:
            return hit_line(UPSTREAM, m)
    if _zero_output(outdir):
        tz_text = text
        raw = read_text(os.path.join(outdir, "raw.ndjson"))
        if raw:
            tz_text = tz_text + "\n" + raw
        tz_hit = _timeout_fault_line(tz_text)
        if tz_hit:
            return {"kind": TIMEOUT_ZERO, "detail": compact(tz_hit), "source": "stderr/relay", "explicit": False}
    for lines in cleaned_streams:
        m = _match_regex_stream(lines, _CONNECT_FAULT_RE)
        if m:
            return hit_line(UPSTREAM, m)
    for lines in cleaned_streams:
        m = _match_regex_stream(lines, _STARTUP_FAULT_RE)
        if m:
            return hit_line(STARTUP, m)
    try:
        nonzero = rc is not None and int(rc) != 0
    except (TypeError, ValueError):
        nonzero = False
    if nonzero and worker_started(outdir) and not activity_seen(outdir):
        try:
            rc_mtime = os.path.getmtime(os.path.join(outdir, "rc"))
        except OSError:
            rc_mtime = now()
        marks = []
        for name in ("stdout.txt", "stderr.txt", "raw.ndjson", "relay.log"):
            try:
                marks.append(os.path.getmtime(os.path.join(outdir, name)))
            except OSError:
                pass
        began = min(marks) if marks else float(started or rc_mtime)
        try:
            quick_s = float(os.environ.get("FAC_ENGINE_QUICK_S", "120"))
        except ValueError:
            quick_s = 120.0
        if rc_mtime - began <= quick_s:
            return {"kind": STARTUP, "detail": "一步没干就退出（rc={}）".format(rc), "source": "quick-exit", "explicit": False}
    return None


def classify(outdir, rc=None, started=0):
    """先信启动脚本明说的，再用常见特征推。返回 None 就是认不出，照旧按环境失败。"""
    return explicit_fault(outdir, started) or infer_fault(outdir, rc, started)


def active_fault_cooling(family, at=None):
    """这家因工人故障还在歇的冷却行。只认 engine-faults 侧账记着的，免得把同一家的额度冷却当成全家的工人故障。"""
    at = at or now()
    st = read_state(family)
    try:
        until = float(st.get("until") or 0)
    except (TypeError, ValueError):
        until = 0
    if until > at:
        return {"until": until, "kind": st.get("kind") or UPSTREAM, "reason": st.get("reason") or ""}
    return None


def cooling_clock(ts, at=None):
    """冷却恢复时刻：跨过当天本地日期显示 MM-DD HH:MM，当天保持 HH:MM。"""
    at = time.time() if at is None else at
    lt = time.localtime(ts)
    ln = time.localtime(at)
    if (lt.tm_year, lt.tm_mon, lt.tm_mday) != (ln.tm_year, ln.tm_mon, ln.tm_mday):
        return time.strftime("%m-%d %H:%M", lt)
    return time.strftime("%H:%M", lt)


def fault_cooling_text(family, at=None):
    at = time.time() if at is None else at
    cool = active_fault_cooling(family, at)
    if not cool:
        return ""
    why = compact(cool.get("reason") or "", 100)
    return "到 {} 恢复（{}{}）".format(cooling_clock(cool["until"], at), cool.get("kind") or UPSTREAM, "：{}".format(why) if why else "")


def _trial_grace_s():
    raw = os.environ.get("FAC_ENGINE_TRIAL_GRACE_S", "")
    if raw == "":
        return float(TRIAL_GRACE_S)
    try:
        v = float(raw)
        return v if v >= 0 else 0.0
    except ValueError:
        return float(TRIAL_GRACE_S)


def _pid_alive(pid):
    try:
        p = int(pid)
    except (TypeError, ValueError):
        return False
    if p <= 1:
        return False
    try:
        os.kill(p, 0)
        return True
    except OSError:
        return False


def _proc_cmdline(pid):
    try:
        with open("/proc/{}/cmdline".format(int(pid)), "rb") as f:
            raw = f.read(8192)
        return raw.replace(b"\x00", b" ").decode("utf-8", "replace").strip()
    except (OSError, ValueError, TypeError):
        pass
    try:
        import subprocess
        p = subprocess.run(["ps", "-o", "command=", "-p", str(int(pid))], capture_output=True, text=True, timeout=3)
        return (p.stdout or "").strip()
    except Exception:
        return ""


def _trial_lease_active(fac, tr):
    job = str(tr.get("job") or "")
    engine = str(tr.get("engine") or "")
    d = os.path.join(fac, "leases")
    try:
        names = os.listdir(d)
    except OSError:
        return False
    for name in names:
        if name.startswith(".") or name == "queue" or name.endswith(".tmp"):
            continue
        path = os.path.join(d, name)
        try:
            if not os.path.isfile(path):
                continue
        except OSError:
            continue
        row = placing.read_json_line(path)
        if not isinstance(row, dict):
            continue
        if job and str(row.get("job") or "") != job:
            continue
        if engine and str(row.get("engine") or "") != engine:
            continue
        if not job and not engine:
            continue
        if row.get("lost") or row.get("held"):
            return True
        pid = row.get("pid")
        start = row.get("proc_start") or ""
        if start:
            try:
                if placing.process_alive(pid, start):
                    return True
            except Exception:
                pass
        elif _pid_alive(pid):
            return True
    return False


def _trial_running_active(fac, tr):
    job = str(tr.get("job") or "")
    engine = str(tr.get("engine") or "")
    d = os.path.join(fac, "running")
    try:
        names = os.listdir(d)
    except OSError:
        return False
    for name in names:
        if name.startswith("."):
            continue
        path = os.path.join(d, name)
        try:
            if not os.path.isfile(path):
                continue
        except OSError:
            continue
        m = re.match(r"(\d+)", name)
        pid = int(m.group(1)) if m else 0
        if not pid:
            pid = placing.read_uint_text(read_text(path, 200), 1, 0) or 0
        if not _pid_alive(pid):
            continue
        text = _proc_cmdline(pid)
        if not text:
            return True   # 读不到命令行：保守当它还在跑，不清试用
        if job and job not in text:
            if "fac" in text and re.search(r"\brun\b", text):
                continue   # 明明白白是别的活
            return True
        if engine and engine not in text:
            if "fac" in text and re.search(r"\brun\b", text):
                continue
            return True
        return True
    return False


def _trial_has_activity(tr):
    fac = fac_home()
    return _trial_lease_active(fac, tr) or _trial_running_active(fac, tr)


def _clear_zombie_trial(family, tr):
    def clr(st):
        cur = st.get("trial") or {}
        if not cur:
            return
        same = (str(cur.get("job") or "") == str(tr.get("job") or "") and
                str(cur.get("engine") or "") == str(tr.get("engine") or "") and
                str(cur.get("started")) == str(tr.get("started")))
        if same:
            st["trial"] = None
    try:
        update_state(family, clr)
    except Exception:
        pass


def trial_active(family, at=None):
    at = at or now()
    st = read_state(family)
    tr = st.get("trial") or {}
    try:
        began = float(tr.get("started") or 0)
    except (TypeError, ValueError):
        began = 0
    try:
        limit = float(os.environ.get("FAC_ENGINE_TRIAL_S", TRIAL_S))
    except ValueError:
        limit = TRIAL_S
    if not (tr and began and at - began <= limit):
        return None
    if at - began <= _trial_grace_s():
        return tr
    if _trial_has_activity(tr):
        return tr
    _clear_zombie_trial(family, tr)
    return None


def healed_at(family):
    """这家最近一次试用成功的时刻；这以前倒在它手上的旧账不再挡派。"""
    try:
        return float(read_state(family).get("healed_at") or 0)
    except (TypeError, ValueError):
        return 0.0


def needs_trial(family, at=None):
    """歇过还没试成：冷却文件或侧账还在、当下已过点，才需要只放一件试。"""
    at = at or now()
    st = read_state(family)
    try:
        strikes = int(st.get("strikes") or 0)
    except (TypeError, ValueError):
        strikes = 0
    if strikes <= 0:
        return False
    cool = active_fault_cooling(family, at)
    return not cool


def start_trial(family, job, engine, root=""):
    """给这家登记唯一一件试用。返回 False 是已经有一件在试。"""
    if not needs_trial(family):
        return True
    if trial_active(family):
        return False
    def put(st):
        tr = st.get("trial") or {}
        try:
            began = float(tr.get("started") or 0)
        except (TypeError, ValueError):
            began = 0
        if tr and now() - began <= TRIAL_S:
            return False
        st["trial"] = {"job": job, "engine": engine, "root": root, "started": now()}
        return True
    return bool(update_state(family, put))


def release_trial(family, job=""):
    def rel(st):
        tr = st.get("trial") or {}
        if tr and (not job or tr.get("job") == job):
            st["trial"] = None
    update_state(family, rel)


def record_success(family, job="", engine=""):
    """歇够以后那一件试成了：清掉这家的工人故障账。额度 cooldown 不是这里写的，和侧账时刻对不上就不动。"""
    def win(st):
        tr = st.get("trial") or {}
        if tr and job and tr.get("job") != job:
            return False
        until = 0
        try:
            until = int(float(st.get("until") or 0))
        except (TypeError, ValueError):
            pass
        st.update({"failures": [], "strikes": 0, "until": 0, "kind": "", "reason": "", "trial": None, "login_warned": False, "healed_at": now()})
        try:
            t = placing.read_uint(cooldown_path(family), 1, None)
            if t is not None and t == until:
                os.unlink(cooldown_path(family))
        except OSError:
            pass
        return True
    return bool(update_state(family, win))


def _billing_fault_detail(detail, explicit=False):
    text = detail or ""
    if re.match(r"(?i)^\s*(?:>\s*)?(?:E\s+)?(?:AssertionError\b|assert\b)", text):
        return False
    if _BILLING_FAULT_RE.search(text):
        return True
    if explicit and re.search(r"(?i)\b402\b|计费|付费", text):
        return True
    return False


def record_failure(family, engine, job, kind, detail, at=None, explicit=False):
    """记一次工人故障。达到规矩就写 cooldown/<家>；返回这次有没有新起/加重冷却、要不要叫登录。"""
    at = at or now()
    detail = compact(detail or kind)
    def rec(st):
        rows = []
        for x in st.get("failures") or []:
            try:
                if at - float(x.get("t", 0)) <= WINDOW_S:
                    rows.append(x)
            except (TypeError, ValueError, AttributeError):
                continue
        dup = any(x.get("job") == job and x.get("engine") == engine and x.get("kind") == kind and at - float(x.get("t", 0)) < 20 for x in rows)
        if kind == TIMEOUT_ZERO or not dup:
            rows.append({"t": at, "job": job, "engine": engine, "kind": kind, "detail": detail})
        st["failures"] = rows[-30:]
        jobs = {x.get("job") for x in rows if x.get("kind") in KINDS}
        tz_same_engine = [x for x in rows if x.get("kind") == TIMEOUT_ZERO and x.get("engine") == engine]
        try:
            strikes = int(st.get("strikes") or 0)
        except (TypeError, ValueError):
            strikes = 0
        try:
            old_until = float(st.get("until") or 0)
        except (TypeError, ValueError):
            old_until = 0
        active = old_until > at
        trial = bool((st.get("trial") or {}).get("job") == job)
        st["trial"] = None
        cooled = False
        new_episode = False
        timeout_trip = kind == TIMEOUT_ZERO and len(tz_same_engine) >= 2
        billing_fault = kind == UPSTREAM and _billing_fault_detail(detail, explicit)
        detail_out = detail
        if active:
            cooled = True   # 已经歇着了：开打前已在跑的那些倒了照换工人，同一波上游故障不反复加重
            if kind in SEVERE:
                until = int(max(old_until, at + SEVERE_COOLDOWN_S))   # 但下架、登录失效一认出来就是 24 小时，哪怕它是在冷却前已经开跑的
                strikes = max(1, strikes)
                st.update({"until": until, "strikes": strikes, "kind": kind, "reason": detail})
                old_cd = read_cooldown(family, at)
                file_until = max(until, int((old_cd or {}).get("until") or 0))
                atomic_write(cooldown_path(family), "{} {}：{}\n".format(file_until, kind, detail or "工人故障"))
        elif timeout_trip or (kind == TIMEOUT_ZERO and (trial or strikes > 0)):
            # 同一引擎短窗口内连续 2 次超时零产出（或试用/复歇时又超时零产出）：短冷却熔断换家
            strikes = strikes + 1 if (trial or strikes > 0) else 1
            until = int(at + TIMEOUT_COOLDOWN_S)
            detail_out = "连续超时零产出暂避" + ("（{}）".format(detail) if detail and detail != kind else "")
            st.update({"until": until, "strikes": strikes, "kind": TIMEOUT_ZERO, "reason": detail_out})
            old_cd = read_cooldown(family, at)
            file_until = max(until, int((old_cd or {}).get("until") or 0))
            why = "{}：{}".format(TIMEOUT_ZERO, detail_out)
            if old_cd and old_cd.get("until", 0) > until and old_cd.get("reason") and old_cd.get("reason") != why:
                why = "{}；{}".format(old_cd["reason"], why)
            atomic_write(cooldown_path(family), "{} {}\n".format(file_until, why))
            cooled = True
            new_episode = True
        elif billing_fault or kind in SEVERE or trial or strikes > 0 or len(jobs) >= 2:
            if billing_fault:
                secs = 1800
                strikes = max(1, strikes)
            elif kind in SEVERE:
                secs = SEVERE_COOLDOWN_S
                strikes = max(1, strikes)
            else:
                strikes = strikes + 1 if (trial or strikes > 0) else 1
                secs = min(BASE_COOLDOWN_S * (2 ** max(0, strikes - 1)), MAX_COOLDOWN_S)
            until = int(at + secs)
            st.update({"until": until, "strikes": strikes, "kind": kind, "reason": detail})
            old_cd = read_cooldown(family, at)   # 同一套文件里可能先有额度冷却：写到晚的那个时刻，早的那份不丢
            file_until = max(until, int((old_cd or {}).get("until") or 0))
            why = "{}：{}".format(kind, detail or "工人故障")
            if old_cd and old_cd.get("until", 0) > until and old_cd.get("reason") and old_cd.get("reason") != why:
                why = "{}；{}".format(old_cd["reason"], why)
            atomic_write(cooldown_path(family), "{} {}\n".format(file_until, why))
            cooled = True
            new_episode = True
        login_notify = False
        if kind == AUTH and cooled and not st.get("login_warned"):
            st["login_warned"] = True
            login_notify = True
        return {"cooled": cooled, "new_episode": new_episode, "until": int(float(st.get("until") or 0)), "strikes": int(st.get("strikes") or 0),
                "jobs": sorted(x for x in jobs if x), "login_notify": login_notify, "kind": kind, "detail": detail_out}
    return update_state(family, rec)


def family_of(engine):
    return places.family(engine or "") or (engine or "")


def block_reason(engine, at=None):
    """这家因工人故障现在不能派的原因（试用中也算不能派第二件）。额度的事不在这里。"""
    at = now() if not at else at
    fam = family_of(engine)
    cool = active_fault_cooling(fam, at)
    if cool:
        return "{} {}，到 {} 再试".format(fam, cool.get("kind") or UPSTREAM, cooling_clock(cool["until"], at))
    tr = trial_active(fam, at)
    if tr:
        return "{} 歇够了正拿 {} 试跑，成了才恢复".format(fam, tr.get("job") or "一件活")
    return ""


def resting_families(at=None, pending=False):
    """全机登记过的、因工人故障现在不能派的家：{家: 状态}。pending=True 把“歇够待试”也算进去（状态页用）；选人不能用 pending，不然永远没有那件试。"""
    at = at or now()
    out = {}
    try:
        names = [x for x in os.listdir(state_dir()) if x.endswith(".json")]
    except OSError:
        names = []
    for fn in names:
        fam = fn[:-5]
        if not fam:
            continue
        st = read_state(fam)
        cool = active_fault_cooling(fam, at)
        tr = trial_active(fam, at)
        try:
            strikes = int(st.get("strikes") or 0)
        except (TypeError, ValueError):
            strikes = 0
        if cool or tr or (pending and strikes and needs_trial(fam, at)):
            out[fam] = {"state": st, "cooling": cool, "trial": tr}
    return out


def status_rows(at=None):
    """fac dispatch status 用的人话：哪家在歇、为什么、到几点；歇够试跑的也写清。"""
    at = at or now()
    rows = []
    for fam, x in sorted(resting_families(at, pending=True).items()):
        st = x["state"]
        cool = x.get("cooling")
        tr = x.get("trial")
        kind = placing.safe_text(st.get("kind") or (cool or {}).get("kind") or UPSTREAM, False)
        why = compact(st.get("reason") or (cool or {}).get("reason") or "", 100)
        fam = placing.safe_text(fam, False)
        if cool:
            rows.append("歇着：{}，{}{}，到 {}".format(fam, kind, "（{}）".format(why) if why else "", cooling_clock(cool["until"], at)))
        elif tr:
            rows.append("歇够试跑：{}，{}，{} 正在试，成了清掉".format(fam, kind, placing.safe_text(tr.get("job") or "一件活", False)))
        else:
            rows.append("歇够待试：{}，{}，下一件只放一件试，成了清掉".format(fam, kind))
    return rows


def main(argv):
    if len(argv) >= 2 and argv[1] == "trial-active":
        eng = argv[2] if len(argv) > 2 else ""
        return 0 if trial_active(family_of(eng)) else 1
    if len(argv) >= 2 and argv[1] == "fault-cooling":
        fam = family_of(argv[2] if len(argv) > 2 else "")
        text = fault_cooling_text(fam)
        if text:
            print(text)
            return 0
        return 1
    if len(argv) >= 2 and argv[1] == "block-reason":
        print(block_reason(argv[2] if len(argv) > 2 else ""))
        return 0
    if len(argv) >= 2 and argv[1] == "status":
        for row in status_rows():
            print(row)
        return 0
    print("用法：enginefault.py trial-active <工人>｜fault-cooling <工人>｜block-reason <工人>｜status", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
