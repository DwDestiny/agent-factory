#!/usr/bin/env python3
# 把工人输出和转发状态归成 rate/quota/上游故障/timeout_zero/other：输出 <类>\t<秒>\t<恢复epoch>\t<原因>。只看末尾，避免报告里提到这个词就误判。
import calendar, datetime, json, os, re, sys, time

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


def main():
    now = int(time.time())
    text = "\n".join(tail(p) for p in sys.argv[1:3])
    state = {}
    if len(sys.argv) > 3:
        try: state = json.load(open(sys.argv[3], encoding="utf-8"))
        except (OSError, ValueError): state = {}
    low = text.lower()
    scrub = _scrub_paths(low)
    strong_quota = "|".join((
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
    ))
    kind = "other"
    hit_line = ""
    if re.search(strong_quota, scrub): kind = "quota"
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
    if kind == "上游故障": reason = hit_line or "上游可重试故障"
    elif kind == "timeout_zero": reason = hit_line or "单次请求超时零产出"
    else: reason = (state.get("reason") or ("额度用完" if kind == "quota" else "限流")).replace("\n", " ")[:120]
    if kind == "other": print("other\t0\t0\t")
    elif kind in ("上游故障", "timeout_zero"): print("%s\t0\t0\t%s" % (kind, reason))
    else: print("%s\t%d\t%d\t%s" % (kind, sec, reset, reason))
    return 0
if __name__ == "__main__": sys.exit(main())
