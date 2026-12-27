#!/usr/bin/env python3
"""自检分片：从 sc_shards 的表（标准输入）按估计秒数均匀分成 n 份。
用法：partition.py --dir <自检节目录> --check；partition.py --dir <目录> --part i/n；partition.py --dir <目录> --all n。
同一输入永远分出同一结果；校验失败、参数错都退出 2。"""
import os, sys

INTERNAL = {"common.sh", "run.sh", "schedproj.sh", "relayfix.sh", "pstep_lib.sh"}   # 不是独立节的公共件/被 source 的夹具

def die(msg):
    print("自检分片表不对：" + msg, file=sys.stderr)
    sys.exit(2)

def rows(inp):
    out = []
    for no, line in enumerate(inp.splitlines(), 1):
        if not line.strip():
            continue
        c = line.split("\t")
        if len(c) == 2:
            c.append("")   # 估计秒数可以不写：当 0
        if len(c) != 3:
            die("第 %d 行不是 3 栏" % no)
        rid, secs, est = c
        if not rid or any(ch.isspace() for ch in rid):
            die("第 %d 行编号不对：%s" % (no, rid))
        if est and not est.isdigit():
            die("第 %d 行估计秒数不是整数：%s" % (no, est))
        files = secs.split()
        own = [x[1:] if x.startswith("+") else x for x in files]
        rep = [x for x in files if not x.startswith("+")]
        if len(rep) != 1:
            die("第 %d 行要有正好一节报结果，现在是 %d 节" % (no, len(rep)))
        out.append({"id": rid, "files": files, "own": own, "report": rep[0], "est": int(est or 0), "no": no})
    if not out:
        die("是空的")
    return out

def validate(rs, directory):
    seen = {}
    for r in rs:
        if r["report"] in seen:
            die("%s 在第 %s 行和第 %s 行都报结果" % (r["report"], seen[r["report"]], r["no"]))
        seen[r["report"]] = r["no"]
        for f in r["own"]:
            if not os.path.isfile(os.path.join(directory, f)):
                die("第 %d 行写的 %s 不在" % (r["no"], f))
    accounted = {f for r in rs for f in r["own"]}
    for f in sorted(x for x in os.listdir(directory) if x.endswith(".sh")):
        if f not in accounted and f not in INTERNAL:
            die("%s 在目录里，分片表没有它（漏了一节）" % f)

def partition(rs, n):
    loads = [0] * n
    parts = [[] for _ in range(n)]
    #  longest-processing-time：长的先放；同重按表里的固定顺序，空载相同放小编号，结果不看出题机器和字典序
    for r in sorted(rs, key=lambda x: (-x["est"], x["no"])):
        p = min(range(n), key=lambda i: (loads[i], i))
        parts[p].append(r)
        loads[p] += r["est"]
    return [[r["id"] for r in sorted(p, key=lambda x: x["no"])] for p in parts]

def main():
    args = sys.argv[1:]
    directory = None
    mode = None
    value = None
    i = 0
    while i < len(args):
        if args[i] == "--dir" and i + 1 < len(args):
            directory = args[i + 1]; i += 2
        elif args[i] in ("--check", "--part", "--all") and i + (0 if args[i] == "--check" else 1) < len(args):
            mode = args[i]
            value = None if mode == "--check" else args[i + 1]
            i += 1 if mode == "--check" else 2
        else:
            die("不认识的参数：" + args[i])
    if not directory or not mode:
        die("用法：partition.py --dir <自检节目录> (--check|--part i/n|--all n)")
    rs = rows(sys.stdin.read())
    validate(rs, directory)
    if mode == "--check":
        print("自检分片表：每节正好一次")
        return
    try:
        if mode == "--all":
            n = int(value); part_no = None
        else:
            a, b = value.split("/", 1); part_no, n = int(a), int(b)
        if n < 1 or (part_no is not None and not 1 <= part_no <= n):
            raise ValueError
    except ValueError:
        die("--part 写 i/n（1 ≤ i ≤ n），--all 写 1 或更大的整数")
    parts = partition(rs, n)
    if mode == "--all":
        for k, p in enumerate(parts, 1):
            print("%d\t%s" % (k, " ".join(p)))
    else:
        print("\n".join(parts[part_no - 1]))

if __name__ == "__main__":
    main()
