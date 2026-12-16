#!/usr/bin/env python3
"""CI 汇总：自检拆到几台机器上跑，每一份都过了没有。
用法：python3 scripts/ci-ok.py jobs [作业表.json] [--workflow <check.yml>]
        作业表是 gh run view <运行号> --json jobs 的输出，不给文件读标准输入；哪几份从 check.yml 的矩阵读
      python3 scripts/ci-ok.py verdict
        标准输入是 gh run list --json conclusion 的输出，打 success、有一趟红的，或者什么都不打（没跑完）
Pos: .github/workflows/check.yml 最后的汇总作业 ci-ok 调 jobs；scripts/release 调 verdict。
jobs：每一份都要有、都要 success。少一份、还在跑、被取消、没过、跳过都退出 1，逐份说原因；作业表读不懂也退出 1（汇总宁可红，不许蒙成绿）。
verdict：有一趟红的不认；没有红的、有绿过一趟就认（同一个提交绿过一次就认）；都还在跑的不算绿。
给假数据就能在本地验（自检“等 CI”那节），不用真跑 GitHub。"""
import json, os, re, sys

RED = {"failure": "没过", "cancelled": "被取消", "timed_out": "超时", "skipped": "跳过（没跑）", "startup_failure": "起不来"}
RUNNING = {"in_progress": "还在跑", "queued": "还在排队", "waiting": "还在等", "requested": "还没起", "pending": "还没起"}

def die(msg):
    print("ci-ok：" + msg, file=sys.stderr)
    sys.exit(1 if mode == "jobs" else 2)

def expected(text):
    """矩阵 include 里写了哪几份：- {os: ubuntu-latest, part: 1/3} 这种，或者 os、part 各占一行。输出 [(系统, 第几份)]，按写的顺序"""
    pat = r"-\s*(?:\{\s*)?os:\s*([\w-]+)\s*,?\s*\n?\s*part:\s*([0-9]+/[0-9]+)\s*\}?"
    out = re.findall(pat, text)
    if not out or len(set(out)) != len(out):
        die("check.yml 的矩阵里读不出有哪几份自检（要写 - {os: 系统, part: 第几份/共几份}），或者同一份写了两遍")
    return out

def jobs_mode(argv):
    wf = None
    if len(argv) == 2 and argv[0] == "--workflow":
        wf, src = argv[1], None
    elif len(argv) == 1 and not argv[0].startswith("-"):
        src = argv[0]
    elif not argv:
        src = None
    else:
        die("用法：ci-ok.py jobs [作业表.json] [--workflow <check.yml>]")
    if wf is None:
        wf = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".github", "workflows", "check.yml")
    try:
        text = open(wf, encoding="utf-8").read()
    except OSError as e:
        die("读不到工作流 %s（%s）" % (wf, e.strerror or e))
    raw = open(src, encoding="utf-8").read() if src else sys.stdin.read()
    try:
        doc = json.loads(raw)
        table = doc["jobs"] if isinstance(doc, dict) else doc
        if not isinstance(table, list):
            raise TypeError
    except (OSError, ValueError, KeyError, TypeError):
        die("作业表读不懂（要 gh run view <运行号> --json jobs 的输出）：汇总算没过")
    parts = expected(text)
    bad = []
    for os_, part in parts:
        hit = [j for j in table if isinstance(j, dict) and j.get("name") == "selfcheck (%s, %s)" % (os_, part)]
        if not hit:
            bad.append("%s %s：这一趟里没有（没跑，或者矩阵少了这一份）" % (os_, part))
            continue
        st, con = hit[0].get("status"), hit[0].get("conclusion")
        if st != "completed":
            bad.append("%s %s：%s（%s）" % (os_, part, RUNNING.get(st, "还没跑完"), st or "没有状态"))
        elif con != "success":
            bad.append("%s %s：%s" % (os_, part, RED.get(con, con or "没有结论")))
    for line in bad:
        print("  没过 自检 " + line)
    if bad:
        print("== ci-ok：没过，%d 份里有 %d 份不过" % (len(parts), len(bad)))
        sys.exit(1)
    print("== ci-ok：%d 份自检全过" % len(parts))

def verdict_mode():
    raw = sys.stdin.read()
    try:
        runs = json.loads(raw) if raw.strip() else []
        if not isinstance(runs, list):
            raise TypeError
        cons = [r.get("conclusion") if isinstance(r, dict) else r for r in runs]
    except (ValueError, TypeError, AttributeError):
        die("运行清单读不懂（要 gh run list --json conclusion 的输出）")
    cons = [c for c in cons if c is not None]
    if any(c in ("failure", "timed_out", "startup_failure") for c in cons):
        print("有一趟红的")
    elif "success" in cons:
        print("success")

mode = sys.argv[1] if len(sys.argv) > 1 else ""
if mode == "jobs":
    jobs_mode(sys.argv[2:])
elif mode == "verdict":
    verdict_mode()
else:
    mode = "jobs"
    die("用法：ci-ok.py jobs [作业表.json] [--workflow <check.yml>]，或者 ci-ok.py verdict")
