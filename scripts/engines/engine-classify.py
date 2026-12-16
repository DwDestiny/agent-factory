#!/usr/bin/env python3
# 把工人输出和转发状态归成 rate/quota/other：输出 <类>\t<秒>\t<恢复epoch>\t<原因>。只看末尾，避免报告里提到这个词就误判。
import json, os, re, sys

def tail(p, n=65536):
    try:
        with open(p, "rb") as f:
            f.seek(0, os.SEEK_END); sz = f.tell(); f.seek(max(0, sz-n)); return f.read().decode("utf-8", "replace")
    except OSError: return ""

def num(x):
    try: return int(x)
    except (TypeError, ValueError): return 0

def main():
    text = "\n".join(tail(p) for p in sys.argv[1:3])
    state = {}
    if len(sys.argv) > 3:
        try: state = json.load(open(sys.argv[3], encoding="utf-8"))
        except (OSError, ValueError): state = {}
    low = text.lower()
    kind = "other"
    if re.search(r"quota|insufficient|credit|balance|billing|额度|余额|exceeded", low): kind = "quota"
    elif re.search(r"rate.?limit|429|too many requests|try again|限流", low): kind = "rate"
    if state.get("kind") in ("rate", "quota"): kind = state["kind"]
    sec = num(state.get("retry_after"))
    reset = num(state.get("reset"))
    if not sec:
        m = re.search(r"retry[- ]after\s*[:=]?\s*(\d+)", low)
        if m: sec = int(m.group(1))
    if not sec:
        m = re.search(r"(\d+)\s*(?:秒|seconds?)", low)
        if m: sec = int(m.group(1))
    reason = (state.get("reason") or ("额度用完" if kind == "quota" else "限流")).replace("\n", " ")[:120]
    if kind == "other": print("other\t0\t0\t")
    else: print("%s\t%d\t%d\t%s" % (kind, sec, reset, reason))
    return 0
if __name__ == "__main__": sys.exit(main())
