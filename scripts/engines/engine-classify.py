#!/usr/bin/env python3
# 把工人输出和转发状态归成 rate/quota/上游故障/timeout_zero/other：输出 <类>\t<秒>\t<恢复epoch>\t<原因>。只看末尾，避免报告里提到这个词就误判。
import ast, bisect, calendar, datetime, json, os, re, sys, time

def tail(p, n=65536):
    try:
        with open(p, "rb") as f:
            f.seek(0, os.SEEK_END); sz = f.tell(); f.seek(max(0, sz-n)); return f.read().decode("utf-8", "replace")
    except OSError: return ""

def num(x):
    try: return int(x)
    except (TypeError, ValueError): return 0

_MONTHS = {"jan":1,"feb":2,"mar":3,"apr":4,"may":5,"jun":6,"jul":7,"aug":8,"sep":9,"oct":10,"nov":11,"dec":12}

def _refills_utc_epoch(text, now):
    # UTC 字样可以不带（refills at Dec 29, 18:09）：不带就按 UTC 算
    m = re.search(r"(?i)(?:refills|resets)\s+at\s+([A-Za-z]{3,})\s+(\d{1,2}),?\s+(\d{1,2}):(\d{2})(?:\s*UTC)?", text)
    if not m: return 0
    mon = _MONTHS.get(m.group(1)[:3].lower())
    if not mon: return 0
    day = int(m.group(2)); hh = int(m.group(3)); mm = int(m.group(4))
    for y in (time.gmtime(now).tm_year, time.gmtime(now).tm_year + 1):
        try:
            ep = calendar.timegm((y, mon, day, hh, mm, 0, 0, 0, 0))
        except (ValueError, OverflowError):
            return 0
        if ep > now:
            return ep
    return 0

def _unit_sec(unit):
    u = unit.lower()
    if u.startswith("day") or u == "d": return 86400
    if u.startswith("hour") or u.startswith("hr") or u == "h": return 3600
    if u.startswith("min") or u == "m": return 60
    return 1

_EN_UNIT = re.compile(r"(?i)(\d+)\s*(days?|hours?|hrs?|minutes?|mins?|seconds?|secs?|[dhms])\b")
_CN_UNIT = re.compile(r"(\d+)\s*(天|日|小时|个小时|时|分钟|分|秒)")

def _parse_en_units(text):
    total = 0; hit = False
    for m in _EN_UNIT.finditer(text):
        total += int(m.group(1)) * _unit_sec(m.group(2)); hit = True
    return total if hit else 0

def _parse_cn_units(text):
    total = 0; hit = False
    for m in _CN_UNIT.finditer(text):
        n = int(m.group(1)); u = m.group(2)
        if u in ("天", "日"): mult = 86400
        elif u in ("小时", "个小时", "时"): mult = 3600
        elif u in ("分钟", "分"): mult = 60
        else: mult = 1
        total += n * mult; hit = True
    return total if hit else 0

_ISO_RE = re.compile(r"(?<!\d)(\d{4}-\d{2}-\d{2})[Tt](\d{2}:\d{2})(?::(\d{2})(?:\.\d+)?)?(?:\s*(UTC|[Zz]|[+-]\d{2}:?\d{2}))?")

def _iso_z_epoch(text):
    # 带 Z/UTC 或 ±HH:MM 偏移的按真实偏移换算成 UTC（+08:00 减 8 小时，绝不按 UTC 算错 8 小时）；没写时区按 UTC
    m = _ISO_RE.search(text)
    if not m: return 0
    s = "%sT%s:%s" % (m.group(1), m.group(2), m.group(3) or "00")
    tz = (m.group(4) or "UTC").upper()
    if tz in ("UTC", "Z"): tz = "+00:00"
    elif len(tz) == 5: tz = tz[:3] + ":" + tz[3:]
    try:
        return int(datetime.datetime.fromisoformat(s + tz).timestamp())
    except ValueError: return 0

def _local_abs_epoch(text):
    for m in re.finditer(r"(?<!\d)(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2})(?::(\d{2}))?", text):
        lo = max(0, m.start() - 40); hi = min(len(text), m.end() + 40)
        ctx = text[lo:hi].lower()
        if not re.search(r"恢复|重置|reset", ctx): continue
        s = "%s %s:%s" % (m.group(1), m.group(2), m.group(3) or "00")
        try: return int(time.mktime(time.strptime(s, "%Y-%m-%d %H:%M:%S")))
        except (ValueError, OverflowError): pass
    return 0

def _at_utc_epoch(text, now):
    m = re.search(r"(?:\(\s*at\s+|\b(?:resets?|reset)\s+(?:at\s+)?)(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s*(?:\(\s*)?UTC\b", text, re.I)
    if not m: return 0
    hh = int(m.group(1)); mm = int(m.group(2) or 0)
    ap = (m.group(3) or "").lower()
    if ap == "pm" and hh < 12: hh += 12
    if ap == "am" and hh == 12: hh = 0
    g = time.gmtime(now)
    try:
        ep = calendar.timegm((g.tm_year, g.tm_mon, g.tm_mday, hh, mm, 0, 0, 0, 0))
    except (ValueError, OverflowError): return 0
    if ep <= now: ep += 86400
    return ep

# 429 里这些字样算长窗口额度耗尽（不是普通短限流）；转发（engine-relay）从这里导入，不另抄一份
LONG_QUOTA_KEYWORDS = ("weekly_credit_limit", "monthly_credit_limit", "daily_credit_limit",
    "model_daily_limit", "7-day allowance", "weekly usage quota", "daily limit reached",
    "daily quota exceeded", "daily free request allowance", "weekly usage quota has been exhausted")

def reset_from_text(text, now):
    """正文里的恢复时刻和等待秒数 → (sec, reset)。转发和本脚本共用这一份：
    带时区偏移的 ISO 按真实偏移换算 UTC，只认未来的绝对时刻。"""
    sec = 0; reset = 0
    for ep in (_iso_z_epoch(text), _refills_utc_epoch(text, now), _at_utc_epoch(text, now), _local_abs_epoch(text)):
        if ep > now and (reset == 0 or ep < reset):
            reset = ep; sec = ep - now
    m = re.search(r"in about\s+(\d+)\s*(days?|hours?|hrs?|minutes?|mins?|seconds?|secs?)", text, re.I)
    if m:
        s2 = int(m.group(1)) * _unit_sec(m.group(2))
        if s2 > 0 and (sec == 0 or s2 < sec): sec = s2
    m = re.search(r"retry[- ]?after\s*[:=]?\s*(\d+)", text, re.I)
    if m:
        s2 = int(m.group(1))
        if s2 > 0 and sec == 0: sec = s2
    m = re.search(r"(?:refills?|resets?)\s+(?:in|after)\s+(\d+)\s*(days?|hours?|hrs?|minutes?|mins?|seconds?|secs?|[dhms])", text, re.I)
    if m:
        s2 = int(m.group(1)) * _unit_sec(m.group(2))
        if s2 > 0 and sec == 0: sec = s2
    if reset <= now and sec > 0: reset = now + sec
    if reset > now and sec > reset - now: sec = reset - now
    return sec, reset

def _rel_cn_sec(text):
    pats = (r"(?:恢复|重置|冷却|等待|还需|需要|还有)\s*[:：]?\s*((?:\d+\s*(?:天|日|小时|个小时|时|分钟|分|秒)\s*)+)",
            r"((?:\d+\s*(?:天|日|小时|个小时|时|分钟|分|秒)\s*)+)(?:后|之后|以后|恢复|重置)",
            r"(\d+\s*(?:小时|个小时|时)(?:\s*\d+\s*(?:分钟|分))?)")
    for pat in pats:
        m = re.search(pat, text)
        if m:
            sec = _parse_cn_units(m.group(1))
            if sec > 0: return sec
    return 0

_PATH_EXT = (r"jsonl|json|yaml|yml|toml|html?|tsx|jsx|mjs|cjs|py|js|ts|sh|bash|zsh|log|txt|md|ini|cfg|conf|env|go|rs|java|cpp|hpp|rb|php|sql|csv|tsv|xml|css|lock|c|h")

def _scrub_paths(text):
    """去掉真正的文件路径（绝对路径 /a/b、~/x、带代码或日志后缀的相对路径 a/b.py[:12]），
    不碰「额度/余额不足」「balance/quota」这类中英文并列斜杠短语。"""
    text = re.sub(r"(?<![\w/:.-])~[\w.-]*/(?:[\w.-]+/)*[\w.-]*", " ", text)
    text = re.sub(r"(?<![\w/:.-])/(?:[\w.-]+/)+[\w.-]*", " ", text)
    text = re.sub(r"(?<![\w./-])(?:[A-Za-z0-9_.-]+/)+[A-Za-z0-9_.-]+\.(?:" + _PATH_EXT + r")(?![A-Za-z0-9_])(?::\d+)?", " ", text)
    return text

_TB_FILE_RE = re.compile(r'^\s*File\s+"[^"]*",\s*line\s+\d+(?:,\s*in\s+.*)?$')
_TB_CARET_RE = re.compile(r'^\s*[\^~]+\s*$')
_UPSTREAM_RE = re.compile(
    r"(?i)(?:the\s+model\s+could\s+not\s+complete\s+this\s+request|"
    r"overloaded[_ -]?error|service[_ -]?unavailable|upstream\s+connect\s+error|bad\s+gateway)"
)
_TIMEOUT_RE = re.compile(
    r"(?i)(?:request\s+timed\s+out|APITimeoutError|ReadTimeout|"
    r"timed\s+out\s+after(?:\s+\d+(?:\.\d+)?\s*(?:ms|milliseconds?|s|secs?|seconds?|m|mins?|minutes?))?)"
)
_DISCUSS_RE = re.compile(
    r"(?i)(?:修复|处理|测试|评审|讨论|文档|说明|注释|用例|通过|改了|提到|新增|补充|覆盖|验证|"
    r"\bfix(?:ed|es)?\b|\bhandl(?:e|ed|ing)\b|\btests?\b|\bassert\b|\bpytest\b|"
    r"\bdocs?\b|\breadme\b|\bcomments?\b|\bmentions?\b|\bdiscuss(?:ed|es|ing)?\b|\breview\b|\bcoverage\b)"
)
_CODE_LINE_RE = re.compile(r"^\s*(?:#|//|/\*|\*|raise\s|return\s|def\s|class\s|print\s*\(|assert\s)")
_STRONG_ERR_RE = re.compile(
    r"(?i)(?:^|[\s:：.])(?:[A-Za-z_][A-Za-z0-9_.]*\.)?(?:APITimeoutError|ReadTimeout|TimeoutError|Error|Exception)\s*:|"
    r"^Traceback\b|^\s*E\s+\w|(?:HTTP|status)\s*[45]\d\d"
)


def _strip_traceback_source(text):
    """去掉 Python traceback 的 File 引用行和紧跟的至多 1 行缩进源码及可选 caret 行，
    免得源码里的超时/网关字样被当成真实报错；不吞后续缩进的真实错误行。"""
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


def _compact(s, limit=120):
    return " ".join((s or "").split())[:limit]


def _error_line(line):
    line = (line or "").strip()
    if not line or _TB_FILE_RE.match(line) or _TB_CARET_RE.match(line):
        return False
    if _CODE_LINE_RE.match(line):
        return False
    if _DISCUSS_RE.search(line) and not _STRONG_ERR_RE.search(line):
        return False
    return True


def _upstream_hit(text):
    for line in _strip_traceback_source(text).splitlines():
        if _UPSTREAM_RE.search(line) and _error_line(line):
            return _compact(line)
    return ""


def _timeout_hit(text):
    for line in _strip_traceback_source(text).splitlines():
        if not _TIMEOUT_RE.search(line) or not _error_line(line):
            continue
        if re.search(r"(?i)timed\s+out\s+after\b", line):
            if not (re.search(r"(?i)timed\s+out\s+after\s+\d", line)
                    or re.search(r"(?i)(?:\berror\b|\bexception\b|\bfailed\b|\baborted\b|HTTP\s*[45]\d\d|超时)", line)):
                continue
        return _compact(line)
    return ""


_BILLING_RE = re.compile(r"(?i)\b(?:wallet_required|billing_error|payment_required|insufficient_balance)\b")
_BILLING_HTTP_RE = re.compile(
    r"(?i)(?:\bHTTP(?:/\d(?:\.\d)?)?|\bstatus(?:\s*_?code)?|\b(?:API\s*)?Error(?:\s+code)?)\s*[:=\-]?\s*402\b"
    r"|\b402\s+(?:payment\s+required|status\s+code|client\s+error)\b"
)
_BILLING_MSG_RE = re.compile(r"(?i)\b(?:payment\s+required|insufficient\s+balance)\b")
_BILLING_CJK_RE = re.compile(r"[\u4e00-\u9fff，。；：！？（）【】「」]")
_EN_POSTFIX_DONE_RE = re.compile(
    r"(?i)\b(?:fixed|updated|resolved|verified|passed|handled|covered|tested|implemented|refactored)\b"
)
_CJK_REPORT_RE = re.compile(
    r"已(?:修复|修完|修好|改好|更新|解决|验证|补齐|覆盖)|改好了|"
    r"我(?:已)?(?:修复|修完|修好|改好|处理)|修复了|修完了|修好了|处理了|"
    r"测试(?:全过|通过|全绿)|全部(?:测试)?通过|任务报告\s*[:：]|(?:其余|功能)正常|现在\s*(?:判|归)|不再写\s*cooldown|"
    r"回滚|挂了|改判|(?<!文档)说明|复述|判据|总结"
)
_EN_COMPLETION_RE = re.compile(
    r"(?i)(?:all\s+tests?\s+passed|tests?\s+passed|"
    r"(?:is|are|was|were)\s+now\s+(?:classified|mapped|treated|handled|returned))"
)
_EN_REPORT_START_RE = re.compile(
    r"(?im)^\s*(?:(?:I|We)\s+(?:have\s+|just\s+)?)?(?:fixed|updated|resolved|verified|summary|report|changes)\b"
)
_REPORT_VERB_RE = re.compile(
    r"(?i)(?:修复|修完|改好|处理了|\bfixed\b|\bupdated\b|\bresolved\b|\bverified\b)"
)
_STREAM_COMPLETION_RE = re.compile(
    r"(?i)(?:测试(?:全过|通过|全绿)|全部(?:测试)?通过|任务报告\s*[:：]|(?:其余|功能)正常|"
    r"已(?:修复|修完|修好|改好|更新|解决|验证|补齐|覆盖)|改好了|"
    r"all\s+tests?\s+passed|tests?\s+passed|总结|判据)"
)
# 汇报句词表只有这一份，各处判断都从这里取，别再各自拼一套（拼法差一个，同一行字在两处结论就相反）：
#   _REPORT_ANY_RES     行里任意位置命中就算汇报
#   _REPORT_START_RES   只认行首（“Fixed …”“Summary:”这类报告开头的句式，词在句中不算）
#   _REPORT_LOOSE_RES   只有 _line_is_report(loose=True) 用：最宽，行首词表放宽到任意位置，再多认句中的 done 类分词
_REPORT_ANY_RES = (_STREAM_COMPLETION_RE, _CJK_REPORT_RE, _EN_COMPLETION_RE, _REPORT_VERB_RE)
_REPORT_START_RES = (_EN_REPORT_START_RE,)
_REPORT_LOOSE_RES = (_EN_POSTFIX_DONE_RE,)
_PROGRESS_ONLY_RE = re.compile(r"(?i)(?:tests?\s+passed|测试通过|全部(?:测试)?通过|测试(?:全过|全绿))[。.!！]?")
_COUNTED_DONE_RE = re.compile(r"\b\d+\s+(?:tests?\s+)?(?:passed|succeeded)\b", re.I)
_RECEIPT_HEAD_RE = re.compile(r"^\s*(?:VERIFIED|PASS)\b")
_ERR_START_RE = re.compile(
    r"(?i)^\s*(?:"
    r"(?:[A-Za-z_][\w.]*\.)?[A-Za-z_]\w*(?:Error|Exception|Fault)\b"
    r"|(?:API\s+)?Error\b|(?:Exception|Fatal|Failed|ERR)\b"
    r"|HTTP(?:/\d(?:\.\d)?)?\s*[:=]?\s*402\b"
    r"|status(?:_?code)?\s*[:=]\s*402\b"
    r"|402(?:\s+(?:payment\s+required|status\s+code|client\s+error)\b|\s*[:=\-])"
    r"|错误\s*[:：]?|报错\s*[:：]?|异常\s*[:：]?|失败\s*[:：]?|故障\s*[:：]?"
    r")"
)
_LOG_PREFIX_RE = re.compile(
    r"^(?:\s*(?:\[\d{4}-\d{2}-\d{2}[^\]]*\]|"
    r"\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?|"
    r"\[(?:ERROR|ERR|FATAL|WARN|WARNING|INFO|CRITICAL)\]|"
    r"(?:ERROR|ERR|FATAL)\s+(?=HTTP\b|status\b|402\b|\{)))+",
    re.I,
)
_FENCE_BLOCK_RE = re.compile(r"(?m)^[ \t]*(`{3,}|~{3,})[^\n]*\n[\s\S]*?^[ \t]*\1[ \t]*$")
_JSON_SUFFIX_RE = re.compile(r"""^[\s.,;:!?\-–—_ '"`()\[\]]*$""")
_HTTP_KV_HEADER_RE = re.compile(
    r"(?i)^(?:content-type|content-length|transfer-encoding|connection|date|server|"
    r"cache-control|location|retry-after|vary|etag|expires|last-modified|accept-ranges|"
    r"www-authenticate|proxy-authenticate|set-cookie|host|x-[a-z0-9-]+|"
    r"access-control-[a-z0-9-]+)\s*:"
)
_MD_ITEM_RE = re.compile(r"^(?:[-*+>]\s|\d+[.)]\s)")
_BILLING_WRAP_KEYS = ("error", "errors", "data", "body", "response", "detail", "details", "cause")
_BILLING_STATUS_KEYS = ("status", "status_code", "statusCode", "code")
_BILLING_TOKEN_KEYS = ("code", "type", "error", "error_code", "errorCode", "reason", "title")
_BILLING_MSG_KEYS = ("message", "msg", "detail")
_BILLING_ROLES = ("assistant", "user", "system")
_BILLING_TYPES = ("assistant", "user", "system", "session", "result", "tool_use", "tool_result")


def _strip_fences(text):
    return _FENCE_BLOCK_RE.sub("", text or "")


def _clean_text(text):
    return _strip_fences(_strip_traceback_source(text or ""))


def _iter_dict_spans(text):
    """单趟字符栈扫所有平衡 {...}，按 (start, -end) 返回最外层优先的 span。"""
    spans = []
    stack = []
    quote = ""
    esc = False
    text = text or ""
    for i, ch in enumerate(text):
        if stack:
            if esc:
                esc = False
                continue
            if quote:
                if ch == "\\":
                    esc = True
                elif ch == quote:
                    quote = ""
                continue
            if ch in ("'", '"'):
                prev = text[i - 1] if i else ""
                nxt = text[i + 1] if i + 1 < len(text) else ""
                if not (ch == "'" and prev.isalnum() and nxt.isalnum()):
                    quote = ch
                continue
        if ch == "{":
            stack.append(i)
        elif ch == "}" and stack:
            start = stack.pop()
            spans.append((start, i + 1))
            if not stack:
                quote = ""; esc = False
    spans.sort(key=lambda sp: (sp[0], -sp[1]))
    return spans


def _parse_dict(raw):
    try:
        obj = json.loads(raw)
        if isinstance(obj, dict):
            return obj
    except (TypeError, ValueError):
        pass
    try:
        obj = ast.literal_eval(raw)
        if isinstance(obj, dict):
            return obj
    except (ValueError, SyntaxError, TypeError, MemoryError, RecursionError):
        pass
    return None


def _dict_has_billing(obj, has_402_header=False, _depth=0):
    if _depth > 20:
        return False
    if isinstance(obj, list):
        return any(_dict_has_billing(x, has_402_header, _depth + 1) for x in obj if isinstance(x, (dict, list)))
    if not isinstance(obj, dict):
        return False
    if _depth == 0:
        role = obj.get("role")
        if isinstance(role, str) and role.lower() in _BILLING_ROLES:
            return False
        typ = obj.get("type")
        if isinstance(typ, str) and typ.lower() in _BILLING_TYPES:
            return False
    for k in _BILLING_STATUS_KEYS:
        if k in obj:
            v = obj.get(k)
            if not isinstance(v, bool) and (v == 402 or (isinstance(v, str) and v.strip() == "402")):
                return True
    for k in _BILLING_TOKEN_KEYS:
        v = obj.get(k)
        if isinstance(v, str) and _BILLING_RE.search(v):
            return True
    for k in _BILLING_MSG_KEYS:
        v = obj.get(k)
        if isinstance(v, str) and (_BILLING_RE.search(v) or _BILLING_MSG_RE.search(v)):
            if not (_CJK_REPORT_RE.search(v) or _EN_COMPLETION_RE.search(v) or _EN_REPORT_START_RE.search(v)):
                return True
    for k in _BILLING_WRAP_KEYS:
        if k in obj:
            v = obj.get(k)
            if isinstance(v, (dict, list)) and _dict_has_billing(v, has_402_header, _depth + 1):
                return True
    return bool(has_402_header)


def _outermost_dict_spans(text):
    chosen = []
    for start, end in _iter_dict_spans(text):
        if any(s <= start and end <= e for s, e, _o, _r in chosen):
            continue
        raw = text[start:end]
        obj = _parse_dict(raw)
        if isinstance(obj, dict):
            chosen.append((start, end, obj, raw))
    return chosen


def _mask_spans(text, entries):
    chars = list(text or "")
    for start, end, _obj, _raw in entries:
        for i in range(start, end):
            if chars[i] != "\n":
                chars[i] = " "
    return "".join(chars)


def _outer_without_spans(text):
    spans = _outermost_dict_spans(text)
    return _mask_spans(text, [x for x in spans if _dict_has_billing(x[2], has_402_header=True)])


def _line_is_report(s, loose=False):
    """这一行是不是工人汇报句。s 先 strip 过。
    缺省：_REPORT_ANY_RES 在行里任意位置命中，或 _REPORT_START_RES 在行首命中。
    loose=True：行首词表放宽到任意位置，再加 _REPORT_LOOSE_RES（_line_has_report_verb 用，最宽）。"""
    if any(r.search(s) for r in _REPORT_ANY_RES):
        return True
    if any((r.search(s) if loose else r.match(s)) for r in _REPORT_START_RES):
        return True
    return loose and any(r.search(s) for r in _REPORT_LOOSE_RES)


def _is_progress_only_line(line):
    """进度句：整行只有一句不带数、不带对象的“tests passed / 测试通过”。
    进度句和完工句的分界（rc=0 严格模式 _exception_blocking_line 按这个分）：
      进度句 = 整行就是 _PROGRESS_ONLY_RE，没有件数、没有 VERIFIED/PASS 回执头 —— 测试跑了一轮不等于活干完了，后面的 402 照算上游故障；
      完工句 = 带件数（10 passed / 10 tests passed / 3 succeeded）、all tests passed、VERIFIED/PASS 回执头，或词表里的汇报句 —— 工人交了完工的话。
    为什么带不带数字结论相反：模式 3 的老契约是“tests passed/进度句 + HTTP 402 仍判上游故障”（自检 f1tests402），
    新契约是“rc=0 + 10 passed/all tests passed/VERIFIED/PASS + 402 判 other”（试跑里 CLI 退 0 还报 402 的真完工不该冷却这家）。
    两条都要，只能按“有没有件数/回执头”分。"""
    s = (line or "").strip()
    return bool(s and _PROGRESS_ONLY_RE.fullmatch(s))


def _is_report_colon_line(line):
    s = (line or "").strip()
    if not s or not s.endswith((":", "：")):
        return False
    return _line_is_report(s)


def _is_direct_report_line(line):
    s = (line or "").strip()
    if not s:
        return False
    if _is_report_colon_line(s):
        return True
    if re.search(r"错误示例|错误例子", s):
        return True
    if _is_progress_only_line(s):
        return False
    return _line_is_report(s)


def _line_has_report_verb(line):
    s = (line or "").strip()
    if not s:
        return False
    if re.search(r"错误示例|错误例子", s):
        return True
    return _line_is_report(s, loose=True)


def _exception_blocking_line(line):
    """模式 3（FAC_CLASSIFY_RC=0）里，这一行是工人的汇报/完工句就不按上游故障拦。
    取舍：完工句在整份流里任何位置出现都算——CLI 退 0 说明工人自己收了尾，此后流里再有 402（比如最后一次请求）不冷却这家，
    判 other；同样的文字在 rc≠0 下不走这条，照判上游故障。认的是“退 0 + 有完工的话”，不按完工句在 402 前后分。"""
    s = (line or "").strip()
    if not s:
        return False
    if _is_report_colon_line(s):
        return True
    if _is_progress_only_line(s):
        return False
    if re.search(r"错误示例|错误例子", s):
        return True
    if _line_is_report(s):
        return True
    if _COUNTED_DONE_RE.search(s) or _RECEIPT_HEAD_RE.match(s):
        return True
    if ((_is_valid_json_header(s) or _ERR_START_RE.search(_LOG_PREFIX_RE.sub("", s).lstrip()))
            and _line_has_report_verb(s)):
        return True
    return False


def _outer_is_completion_report(outer):
    for line in (outer or "").splitlines():
        if _CODE_LINE_RE.match(line):
            continue
        if _is_direct_report_line(line):
            return True
    return False


def _prev_nonempty_line(lines, idx):
    for j in range(idx - 1, -1, -1):
        ln = (lines[j] if j < len(lines) else "").strip()
        if ln:
            return ln
    return ""


def _is_report_context_line(line):
    line = (line or "").strip()
    return bool(line and _line_is_report(line))


def _prev_is_report_colon(lines, idx):
    return _is_report_colon_line(_prev_nonempty_line(lines, idx))


def _has_completion_after(lines):
    return any(_is_report_context_line(ln) for ln in lines if (ln or "").strip())


def _is_valid_json_header(prefix):
    p = (prefix or "").strip()
    if not p:
        return False
    if _MD_ITEM_RE.match(p) or p.startswith(("`", "|")) or "`" in p:
        return False
    q = _LOG_PREFIX_RE.sub("", p).lstrip()
    q = re.sub(r"^<\s*", "", q)
    if (_CJK_REPORT_RE.search(q) or _REPORT_VERB_RE.search(q)
            or _EN_POSTFIX_DONE_RE.search(q) or _EN_REPORT_START_RE.search(q)
            or re.search(r"错误示例|错误例子", q)):
        return False
    if re.search(r"[\u4e00-\u9fff]", q):
        return bool(re.search(r"错误|报错|异常|失败|故障", q))
    if re.match(r"(?:[A-Za-z_][\w.]*\.)?[A-Za-z_]\w*(?:Error|Exception|Fault)\b", q, re.I):
        return True
    if re.match(r"(?:API\s+)?Error\b|(?:Exception|Fatal|Failed|ERR)\b", q, re.I):
        return True
    if re.match(r"HTTP(?:/\d(?:\.\d)?)?\s*[:=]?\s*402\b", q, re.I):
        return True
    if re.match(r"status(?:_?code)?\s*[:=]\s*402\b", q, re.I):
        return True
    if re.match(r"402(?:\s+(?:payment\s+required|status\s+code|client\s+error)\b|\s*[:=\-])", q, re.I):
        return True
    return False


def _line_starts(text):
    return [0] + [m.end() for m in re.finditer("\n", text or "")]


def _line_index_at(text, pos, starts=None):
    starts = starts if starts is not None else _line_starts(text)
    return max(0, bisect.bisect_right(starts, pos) - 1)


def _find_error_header_above_info(text, line_start):
    lines = text.splitlines()
    starts = _line_starts(text)
    j = _line_index_at(text, line_start, starts) - 1
    while j >= 0:
        ln = lines[j].strip() if j < len(lines) else ""
        if not ln:
            j -= 1
            continue
        if _is_valid_json_header(ln):
            return ln, j
        if _HTTP_KV_HEADER_RE.match(ln):
            j -= 1
            continue
        return "", -1
    return "", -1


def _find_error_header_above(text, line_start):
    return _find_error_header_above_info(text, line_start)[0]


def _bare_json_context_ok(text, spans):
    masked = _mask_spans(text, spans)
    for orig, rem in zip(text.splitlines(), masked.splitlines()):
        if not orig.strip():
            continue
        if _CODE_LINE_RE.match(orig):
            continue
        rem_s = rem.strip()
        if not rem_s or _JSON_SUFFIX_RE.fullmatch(rem_s):
            continue
        if _is_valid_json_header(orig.strip()) or _HTTP_KV_HEADER_RE.match(orig.strip()):
            continue
        if _is_direct_report_line(orig):
            return False
        # 失败语境（模式 2）允许前序进度/测试通过日志；汇报/完成句仍在上面的 report 检查里拦住
    return True


def _compact_billing(head_and_body, raw_body=""):
    s = " ".join((head_and_body or "").split())
    raw = raw_body or head_and_body or ""
    if len(s) <= 120:
        return s
    m = _BILLING_RE.search(raw)
    suffix = " [%s]" % m.group(0) if m else ""
    limit = max(1, 120 - len(suffix))
    return s[:limit].rstrip() + suffix


def _is_markdown_item(line):
    s = (line or "").strip()
    return bool(_MD_ITEM_RE.match(s) or s.startswith("`") or s.startswith("~~~"))


def _billing_hit(text):
    """4 层确定性结构管线：脱壳 → 平衡花括号解析 → 逐块上下文核验 → 非 JSON 402 行。"""
    s = _clean_text(text)
    if not s.strip():
        return ""
    outer = _outer_without_spans(s)
    lines = s.splitlines()
    starts = _line_starts(s)
    spans = _outermost_dict_spans(s)
    for start, end, obj, raw in spans:
        line_start = s.rfind("\n", 0, start) + 1
        line_end = s.find("\n", end)
        if line_end < 0:
            line_end = len(s)
        prefix = s[line_start:start]
        suffix = s[end:line_end]
        if not _JSON_SUFFIX_RE.fullmatch(suffix):
            continue
        pstrip = prefix.strip()
        hdr_line = ""
        hdr_idx = -1
        has_402_header = False
        if pstrip:
            if not _is_valid_json_header(pstrip):
                continue
            hdr_line = pstrip
            hdr_idx = _line_index_at(s, line_start, starts)
            has_402_header = bool(_BILLING_HTTP_RE.search(pstrip))
        else:
            hdr_line, hdr_idx = _find_error_header_above_info(s, line_start)
            if hdr_line:
                has_402_header = bool(_BILLING_HTTP_RE.search(hdr_line))
            elif not _bare_json_context_ok(s, spans):
                continue
        if not _dict_has_billing(obj, has_402_header=has_402_header):
            continue
        if hdr_line:
            if _prev_is_report_colon(lines, hdr_idx) or _has_completion_after(s[line_end:].splitlines()):
                continue
        elif _outer_is_completion_report(outer):
            continue
        head = pstrip or hdr_line
        display = (head + " " + raw).strip() if head else raw
        return _compact_billing(display, raw_body=raw)
    outer_lines = outer.splitlines()
    for idx, line in enumerate(outer_lines):
        if _CODE_LINE_RE.match(line) or _is_markdown_item(line):
            continue
        stripped = line.strip()
        if not stripped:
            continue
        if stripped.startswith("|"):
            continue
        body = _LOG_PREFIX_RE.sub("", stripped).lstrip()
        if not _ERR_START_RE.search(body):
            continue
        if not (_BILLING_HTTP_RE.search(line)
                or (_BILLING_RE.search(line) and (_ERR_START_RE.search(body) or _STRONG_ERR_RE.search(line)))):
            continue
        if _prev_is_report_colon(outer_lines, idx) or _has_completion_after(outer_lines[idx + 1:]):
            continue
        if _BILLING_CJK_RE.search(line):
            if not re.search(r"错误|报错|异常|失败|故障|余额(?:已)?不足|欠费", line):
                continue
            if (_STREAM_COMPLETION_RE.search(line) or _CJK_REPORT_RE.search(line)
                    or _REPORT_VERB_RE.search(line) or re.search(r"错误示例|错误例子", line)):
                continue
            if not (_ERR_START_RE.search(body) or _BILLING_HTTP_RE.search(line)):
                continue
            return _compact_billing(stripped, stripped)
        if (_STREAM_COMPLETION_RE.search(line) or _EN_COMPLETION_RE.search(line)
                or _EN_REPORT_START_RE.search(line) or _REPORT_VERB_RE.search(line)):
            continue
        if (_EN_POSTFIX_DONE_RE.search(line)
                and not re.search(r"(?i)\b(?:failed|failure|exception|traceback|crash(?:ed)?)\b", line)):
            continue
        return _compact_billing(stripped, stripped)
    return ""



def _raw_line_allowed(orig, rem):
    stripped = (orig or "").strip()
    if not stripped:
        return True
    rem_s = (rem or "").strip()
    if not rem_s or _JSON_SUFFIX_RE.fullmatch(rem_s):
        return True
    if (_TB_FILE_RE.match(stripped) or _TB_CARET_RE.match(stripped)
            or re.match(r"(?i)^Traceback\b", stripped)):
        return True
    if _HTTP_KV_HEADER_RE.match(rem_s):
        return True
    q = _LOG_PREFIX_RE.sub("", rem_s).lstrip()
    if re.search(r"[\u4e00-\u9fff]", q):
        ok = bool(_ERR_START_RE.search(q))
    else:
        ok = bool(_is_valid_json_header(rem_s) or _ERR_START_RE.search(q))
    return bool(ok and not _line_has_report_verb(rem_s))


def _billing_hit_rc0(text):
    """模式 3（FAC_CLASSIFY_RC=0）：整份流只有纯原始错误响应才判上游故障；
    仅允许非冒号汇报的前序行 + 末尾显式 HTTP/SDK 协议错误头 + 计费 JSON/dict 这一种特例。"""
    s = _clean_text(text)
    if not s.strip():
        return ""
    spans = _outermost_dict_spans(s)
    masked = _mask_spans(s, spans)
    lines = s.split("\n")
    mlines = masked.split("\n")
    bad = []
    for idx, (orig, rem) in enumerate(zip(lines, mlines)):
        if not orig.strip():
            continue
        if not _raw_line_allowed(orig, rem):
            bad.append((idx, orig.strip()))
    if not bad:
        return _billing_hit(s)
    for _idx, line in bad:
        if _exception_blocking_line(line):
            return ""
    tail = "\n".join(lines[bad[-1][0] + 1:])
    if not tail.strip():
        return ""
    t_spans = _outermost_dict_spans(tail)
    t_masked = _mask_spans(tail, t_spans)
    t_lines = tail.split("\n")
    tm_lines = t_masked.split("\n")
    has_header = False
    for orig, rem in zip(t_lines, tm_lines):
        if not orig.strip():
            continue
        if not _raw_line_allowed(orig, rem):
            return ""
        rem_s = rem.strip()
        if rem_s and _BILLING_HTTP_RE.search(rem_s):
            q = _LOG_PREFIX_RE.sub("", rem_s).lstrip()
            if _is_valid_json_header(rem_s) or _ERR_START_RE.search(q):
                has_header = True
    if not has_header:
        return ""
    if not any(_dict_has_billing(obj, has_402_header=True) for _st, _en, obj, _raw in t_spans):
        return ""
    return _billing_hit(tail)


_STRONG_QUOTA_RE = re.compile("|".join((
    r"quota\b[^.\n]{0,40}\b(?:exhausted|exceeded|reached|used\s+up)",
    r"\b(?:exhausted|exceeded|reached)\b[^.\n]{0,40}\bquota\b",
    r"\bquota\b\s+(?:has\s+been\s+|is\s+|was\s+)?(?:exhausted|exceeded|used\s+up)",
    r"\binsufficient\s+(?:credits?|balance|quota|funds)\b",
    r"\bcredit\s+balance\s+(?:is\s+)?(?:too\s+)?low\b",
    r"\b(?:balance|credits?|quota|funds)(?:\s*/\s*(?:balance|credits?|quota|funds))*\s+(?:is\s+)?(?:too\s+)?low\b",
    r"\b(?:usage|rate|weekly|daily|monthly|hourly|current)\s+limit\s+(?:has\s+been\s+)?(?:reached|exceeded|hit|exhausted)\b",
    r"\breached\b[^.\n]{0,40}\blimit\b",
    r"\blimit\b[^.\n]{0,30}\b(?:reached|exceeded|exhausted)\b",
    r"\bhit\s+(?:your|the)\s+(?:usage\s+)?limit\b",
    r"\bmodel_daily_limit\b[^\n]{0,80}\b(?:reached|exceeded|exhausted|error|429)\b",
    r"\b(?:reached|exceeded|exhausted|error|429)\b[^\n]{0,80}\bmodel_daily_limit\b",
    r'"(?:code|type)"\s*:\s*"model_daily_limit"',
    r"\bweekly_credit_limit\b",
    r"\bmonthly_credit_limit\b",
    r"\bdaily_credit_limit\b",
    r"\b7-day allowance\b",
    r"\bweekly usage quota\b",
    r"\bdaily limit reached\b",
    r"\bdaily quota exceeded\b",
    r"\brefills?\s+at\b",
    r"\brefills?\s+in\s+(?:about\s+)?\d+",
    r"\bdaily\s+free\s+(?:request\s+)?allowance\b[^\n]{0,80}\b(?:exhausted|exceeded|used\s+up|reached|depleted)\b",
    r"\b(?:exhausted|exceeded|used\s+up|reached|depleted)\b[^\n]{0,80}\bdaily\s+free\s+(?:request\s+)?allowance\b",
    r"\bdaily\s+free\s+(?:request\s+)?allowance\b[^\n]{0,80}\b(?:0\s+(?:\w+\s+)?remaining|no\b[^\n]{0,40}\bremaining)\b",
    r"\bexceeded\s+(?:your|the|a)\s+(?:current\s+|weekly\s+|daily\s+|monthly\s+|usage\s+)?(?:quota|limit|credits?)\b",
    r"\breset(?:s)?\s+in\s+\d+",
    r"(?:额度|余额)(?:\s*[/／]\s*(?:额度|余额))?\s*(?:已)?\s*(?:用完|不足|耗尽)",
    r"使用上限",
    r"(?:达到|超出|超过|已达|突破)[^\n。.;；]{0,20}(?:上限|限额|额度)",
    r"(?:上限|限额|额度)[^\n。.;；]{0,10}(?:已|已经)?(?:用完|不足|耗尽|达到|超出)",
)))


def _quota_text(text):
    """给 strong_quota 用的文本：先剥闭合围栏与计费 JSON 块，再 scrub 路径；跳过计费/汇报行和没有额度错误语境的讨论行。
    真实 429 错误正文带 review/docs/fixed/test 等常见词时，只要本行命中额度错误码/限额/重置语境就保留。"""
    s = _clean_text(text)
    spans = _outermost_dict_spans(s)
    s = _mask_spans(s, [x for x in spans if _dict_has_billing(x[2])])
    out = []
    for line in _scrub_paths(s.lower()).splitlines():
        if (_BILLING_RE.search(line) or _BILLING_HTTP_RE.search(line)
                or _CJK_REPORT_RE.search(line) or _EN_COMPLETION_RE.search(line)):
            continue
        if _DISCUSS_RE.search(line) and not _STRONG_QUOTA_RE.search(line):
            continue
        out.append(line)
    return "\n".join(out)


def main():
    now = int(time.time())
    streams = [tail(p) for p in sys.argv[1:3]]
    text = "\n".join(streams)
    state = {}
    if len(sys.argv) > 3:
        try:
            with open(sys.argv[3], encoding="utf-8") as f:
                state = json.load(f)
        except (OSError, ValueError):
            state = {}
        # 状态文件坏了不是工人的错，也不是上游故障：list/null/数字、坏 JSON 一律当没给，照常按流判，不崩
        if not isinstance(state, dict):
            state = {}
    low = text.lower()
    scrub = _scrub_paths(low)
    quota_text = "\n".join(_quota_text(s) for s in streams)
    kind = "other"
    hit_line = ""
    billing_hit = ""
    combined = "\n".join(x for x in streams if x)
    strict_rc0 = os.environ.get("FAC_CLASSIFY_RC", "").strip() == "0"
    if combined.strip():
        billing_hit = _billing_hit_rc0(combined) if strict_rc0 else _billing_hit(combined)
    billing = state.get("kind") == "billing" or bool(billing_hit)
    if billing:
        kind = "上游故障"; hit_line = billing_hit
    else:
        if _STRONG_QUOTA_RE.search(quota_text): kind = "quota"
        if kind == "other":
            up = _upstream_hit(text)
            if up: kind = "上游故障"; hit_line = up
        if kind == "other":
            tz = _timeout_hit(text)
            if tz: kind = "timeout_zero"; hit_line = tz
        if kind == "other" and re.search(r"rate.?limit|429|too many requests|try again|限流", scrub): kind = "rate"
        if state.get("kind") in ("rate", "quota"): kind = state["kind"]
    sec = num(state.get("retry_after"))
    reset = num(state.get("reset"))
    if not sec:
        m = re.search(r"retry[- ]after\s*[:=]?\s*(\d+)", low)
        if m: sec = int(m.group(1))
    abs_reset = 0
    for ep in (_iso_z_epoch(text), _local_abs_epoch(text), _at_utc_epoch(text, now), _refills_utc_epoch(text, now)):
        if ep > now: abs_reset = ep; break
    if not sec:
        m = re.search(r"(?:refills?|resets?)\s+(?:in|after)\s+([^\n(;!?]{1,120})", low)
        if m: sec = _parse_en_units(m.group(1))
    if not sec: sec = _rel_cn_sec(text)
    if not sec:
        m = re.search(r"(\d+)\s*(?:秒|seconds?)", low)
        if m: sec = int(m.group(1))
    if abs_reset:
        reset = abs_reset; sec = max(60, abs_reset - now)
    elif sec > 0:
        if reset <= now: reset = now + sec
    if not sec:
        m = re.search(r"in about\s+([^\n(;!?]{1,60})", low)
        if m:
            s2 = _parse_en_units(m.group(1))
            if s2 > 0:
                sec = s2
                if reset <= now: reset = now + sec
    if kind == "other" and (abs_reset or sec > 0):
        if re.search(r"(?:refills?|resets?)\s+(?:in|at|after)\b|恢复|重置", scrub):
            kind = "quota"
    if kind == "上游故障":
        if billing:
            reason = (state.get("reason") if state.get("kind") == "billing" else "") or hit_line or "付费钱包余额不足或需绑定钱包（HTTP 402），非免费日额度"
            if not re.search(r"(?i)wallet_required|payment_required|insufficient_balance|billing|付费钱包", reason):
                reason = "%s（HTTP 402 付费钱包）" % reason[:104]
        else:
            reason = hit_line or "上游可重试故障"
    elif kind == "timeout_zero": reason = hit_line or "单次请求超时零产出"
    else: reason = (state.get("reason") or ("额度用完" if kind == "quota" else "限流")).replace("\n", " ")[:120]
    if kind == "other": print("other\t0\t0\t")
    elif kind in ("上游故障", "timeout_zero"): print("%s\t0\t0\t%s" % (kind, reason))
    else: print("%s\t%d\t%d\t%s" % (kind, sec, reset, reason))
    return 0
if __name__ == "__main__": sys.exit(main())
