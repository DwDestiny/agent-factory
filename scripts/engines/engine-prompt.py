#!/usr/bin/env python3
# 把安全规则头里任务书还没有的行补到任务书前面；已经有工厂的常设规则时不重复整份。
import sys

def read(p):
    with open(p, encoding="utf-8", errors="replace") as f: return f.read()

def main():
    if len(sys.argv) != 4: return 2
    safety, brief, out = sys.argv[1:]
    base = read(brief)
    extra = []
    for line in read(safety).splitlines():
        if line.strip() and line not in base and line not in extra: extra.append(line)
    lines = [line for line in read(safety).splitlines() if line.strip()]
    if len(extra) == len(lines):
        text = read(safety).rstrip() + "\n\n" + base
    elif extra:
        text = "# 工人安全规则（启动脚本补充）\n" + "\n".join(extra) + "\n\n" + base
    else:
        text = base
    with open(out, "w", encoding="utf-8") as f: f.write(text)
    return 0
if __name__ == "__main__": sys.exit(main())
