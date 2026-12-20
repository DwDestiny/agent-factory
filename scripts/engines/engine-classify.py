#!/usr/bin/env python3
# 把工人输出和转发状态归成 rate/quota/other：输出 <类>\t<秒>\t<恢复epoch>\t<原因>。只看末尾，避免报告里提到这个词就误判。
import calendar, json, os, re, sys, time

def tail(p, n=65536):
    try:
        with open(p, "rb") as f:
            f.seek(0, os.SEEK_END); sz = f.tell(); f.seek(max(0, sz-n)); return f.read().decode("utf-8", "replace")
    except OSError: return ""

def num(x):
    try: return int(x)
    except (TypeError, ValueError): return 0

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

def _iso_z_epoch(text):
    m = re.search(r"(?<!\d)(\d{4}-\d{2}-\d{2})[Tt](\d{2}:\d{2})(?::(\d{2}))?(?:\s*(?:UTC|\+00:?00|\+0000|Z|z)\b|([+-]\d{2}):?(\d{2}))", text)
    if not m: return 0
    s = "%s %s:%s" % (m.group(1), m.group(2), m.group(3) or "00")
    try:
        ep = calendar.timegm(time.strptime(s, "%Y-%m-%d %H:%M:%S"))
    except ValueError: return 0
    if m.group(4):
        try:
            sign = -1 if m.group(4).startswith("-") else 1
            off = sign * (abs(int(m.group(4))) * 3600 + int(m.group(5) or 0) * 60)
            ep -= off
        except ValueError: pass
    return ep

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
    if re.search(strong_quota, scrub): kind = "quota"
    if re.search(r"rate.?limit|429|too many requests|try again|限流", scrub) and not re.search(strong_quota, scrub): kind = "rate"
    if state.get("kind") in ("rate", "quota"): kind = state["kind"]
    sec = num(state.get("retry_after"))
    reset = num(state.get("reset"))
    if not sec:
        m = re.search(r"retry[- ]after\s*[:=]?\s*(\d+)", low)
        if m: sec = int(m.group(1))
    abs_reset = 0
    for ep in (_iso_z_epoch(text), _local_abs_epoch(text), _at_utc_epoch(text, now)):
        if ep > now: abs_reset = ep; break
    if not sec:
        m = re.search(r"reset(?:s)?\s+(?:in|after)\s+([^\n(;!?]{1,120})", low)
        if m: sec = _parse_en_units(m.group(1))
    if not sec: sec = _rel_cn_sec(text)
    if not sec:
        m = re.search(r"(\d+)\s*(?:秒|seconds?)", low)
        if m: sec = int(m.group(1))
    if abs_reset:
        reset = abs_reset; sec = max(60, abs_reset - now)
    elif sec > 0:
        if reset <= now: reset = now + sec
    if kind == "other" and (abs_reset or sec > 0):
        if re.search(r"reset(?:s)?\s+(?:in|at|after)\b|恢复|重置", scrub):
            kind = "quota"
    reason = (state.get("reason") or ("额度用完" if kind == "quota" else "限流")).replace("\n", " ")[:120]
    if kind == "other": print("other\t0\t0\t")
    else: print("%s\t%d\t%d\t%s" % (kind, sec, reset, reason))
    return 0
if __name__ == "__main__": sys.exit(main())
