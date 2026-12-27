#!/usr/bin/env python3
# Input: [仓库根目录] [--selftest]。Output: 绕过边界闸的旧写法，一行一条（文件:行、哪条规则、怎么改），退出 1。
# Pos: 自检“文字”一段跑它（scripts/selfcheck.sh）。边界闸的三个入口都在 scripts/placing.py：
#      safe_text（给人看的文字去控制字符，换行保留）、read_uint（从文件读数只收非负整数）、
#      guard_path/guard_remove（删和拷回取真路径，只碰本项目 _tmp/.factory 或工厂自己的远程目录，在用的、看不清的留着）。
#      新写的代码绕开这三个函数就红；老代码里一时改不了的逐条列在 scripts/boundary.allow（按文件、规则、那一行的指纹认），
#      名单只许减：名单里的这一行已经不命中了也红，提醒删。
import hashlib, re, shutil, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ALLOW = "boundary.allow"
SKIP = {".git", "_tmp", "_ref", "node_modules", "__pycache__", "images"}

RULES = [   # 编号、正则、怎么改
    ("raw-delete", re.compile(r"(?<![\w-])rm\s+-[A-Za-z]*r[A-Za-z]*\b[^\n]*(?:\$wt|\$out|\$FD|\$ev|\$w\b|\$nd|\$jt|_tmp|\.factory|worktree|deliver|evidence|wt-|out-|\$src|\$R\b)"),
     "删项目 _tmp/.factory/工作树/out 的目录走 safe_rm_rf（fac）或 placing.guard_remove；取真路径，不在里面的不删"),
    ("raw-worktree", re.compile(r"\bworktree\s+remove\b"),
     "删工作树走 safe_worktree_rm（fac）或 placing.guard_remove，先过边界闸"),
    ("raw-rmtree", re.compile(r"\bshutil\.rmtree\b"),
     "删目录走 placing.guard_remove（或 fac 的 safe_rm_rf），自己 mktemp 的临时目录例外"),
    ("raw-unlink", re.compile(r"\bos\.(?:unlink|remove|rmdir)\([^\n]*(?:_tmp|out-|evidence|deliver|factory|wt-|worktree)"),
     "删项目里的东西走 placing.guard_remove，先核真路径、在不在用"),
    ("raw-num", re.compile(r"\$\(\([^)\n]*\$\(cat\b|\[[^\]]*\s-(?:gt|lt|ge|le)\s+[^\]]*\$\(cat\b|\b(?:int|float)\(\s*(?:open|read_text)\("),
     "从文件读出来的数走 placing.read_uint（fac 里 read_uint），只收非负整数，写坏的当没有"),
    ("raw-esc", re.compile(r"\\x1b|\\033"),
     "给人看的文字走 placing.safe_text（fac 里 safe_text），去掉控制字符和转义序列；只有边界闸自己的实现里写正则"),
]
RULE = {r[0]: r for r in RULES}
ENT = re.compile(r"^(\S+?):(\d+):([a-z0-9-]+):([0-9a-f]{8})\s+(\S.*)$")


def fingerprint(code):
    return hashlib.sha1(code.strip().encode("utf-8")).hexdigest()[:8]


def in_scope(p, root):
    rel = p.relative_to(root).as_posix()
    if set(p.relative_to(root).parts) & SKIP:
        return False
    if rel.startswith("scripts/selfcheck"):
        return False
    if p.name in (ALLOW, "boundary.py"):
        return False
    if rel == "scripts/fac" or (rel.startswith("scripts/") and p.suffix in (".py", ".sh")):
        return True
    if rel.startswith("scripts/") and p.suffix == "":
        try:
            head = p.open("rb").readline(200).decode("latin-1")
        except OSError:
            return False
        return head.startswith("#!") and bool(re.search(r"\b(ba|da|z|k|a)?sh\b|python", head))
    return False


def scan(root):
    out = []
    for p in sorted(root.rglob("*")):
        if not p.is_file() or not in_scope(p, root):
            continue
        rel = p.relative_to(root).as_posix()
        try:
            lines = p.read_text(encoding="utf-8").split("\n")
        except (OSError, UnicodeDecodeError):
            continue
        for i, l in enumerate(lines, 1):
            if l.lstrip().startswith("#"):
                continue
            for rid, rx, _ in RULES:
                if rx.search(l):
                    out.append((rel, i, rid, l))
    return out


def check(root, allow=None, quiet=False):
    bad, hits = [], scan(root)
    ap = Path(allow) if allow else HERE / ALLOW
    txt = ap.read_text(encoding="utf-8") if ap.exists() else ""
    ent = txt.split("\n")
    groups = {}
    for n, raw in enumerate(ent, 1):
        if not raw.strip() or raw.startswith("#"):
            continue
        m = ENT.match(raw)
        if not m:
            bad.append("%s:%d 写法不对（文件:行:规则:指纹 理由）：%s" % (ap.name, n, raw))
            continue
        groups.setdefault((m.group(1), m.group(3), m.group(4)), []).append((n, int(m.group(2))))
    keep = set()
    for (path, rid, fp), es in groups.items():
        live = [k for k, h in enumerate(hits) if h[0] == path and h[2] == rid and fingerprint(h[3]) == fp]
        took = set()
        for _, n, k in sorted((abs(line - hits[k][1]), n, k) for n, line in es for k in live):
            if n not in took and k not in keep:
                took.add(n)
                keep.add(k)
        bad += ["名单里的这一行已经不命中了，删掉：%s" % ent[n - 1] for n, _ in es if n not in took]
    for k, (rel, i, rid, l) in enumerate(hits):
        if k in keep:
            continue
        bad.append("%s:%d [%s] %s\n    改不了的，带理由写进 %s：%s:%d:%s:%s 理由" % (rel, i, rid, RULE[rid][2], ALLOW, rel, i, rid, fingerprint(l)))
    cap = re.search(r"^# 上限：(\d+)", txt, re.M)
    n_ent = sum(1 for r in ent if r.strip() and not r.startswith("#"))
    if not cap:
        bad.append("%s 缺“# 上限：N”这一行（只许减靠它硬拦）" % ALLOW)
    elif n_ent > int(cap.group(1)):
        bad.append("%s 有 %d 条，超过上限 %s：名单只许减，新坑先改代码" % (ALLOW, n_ent, cap.group(1)))
    elif n_ent < int(cap.group(1)) and not quiet:
        print("%s 只剩 %d 条，把“# 上限：%s”改成 %d" % (ALLOW, n_ent, cap.group(1), n_ent))
    if bad and not quiet:
        print("\n".join(bad))
    return bad


def selftest(src_root):
    """负向核对：往临时副本里插一条绕开边界闸的新写法就红，报错里写明怎么改；原样不插要绿；名单一条只放行一处。"""
    d = Path(tempfile.mkdtemp(prefix="boundary-"))
    try:
        shutil.copytree(Path(src_root) / "scripts", d / "scripts", ignore=shutil.ignore_patterns("__pycache__", "selfcheck"))
        base = check(d, quiet=True)
        if base:
            print("不插就红，负向核对做不了：%s" % base[0])
            return 1
        # 三条规则各插一条：删目录、从文件读数、控制字符直出
        probes = [("raw-rmtree", "\ndef f(p):\n    import shutil\n    shutil.rmtree(p)\n"),
                  ("raw-num", "\nx=$(( $(cat /tmp/n) ))\n"),
                  ("raw-esc", '\nS = "\\x1b[31m"\n')]
        for rid, add in probes:
            p = d / "scripts" / "fac"
            orig = p.read_text(encoding="utf-8")
            p.write_text(orig + add, encoding="utf-8")
            bad = check(d, quiet=True)
            p.write_text(orig, encoding="utf-8")
            if len(bad) != 1 or "[%s]" % rid not in bad[0] or RULE[rid][2].split("（")[0] not in bad[0]:
                print("插了 %s 没红，或者报错里没写怎么改：%s" % (rid, bad))
                return 1
        # 名单只放行一处，照抄一行还要红
        p = d / "scripts" / "fac"; orig = p.read_text(encoding="utf-8")
        add = "\nrm -rf \"$wt/_tmp/evidence\"\n"
        p.write_text(orig + add, encoding="utf-8")
        at = orig.count("\n") + 2
        hit = add.strip("\n")
        ent = "scripts/fac:%d:raw-delete:%s 负向核对用" % (at, fingerprint(hit))
        base_allow = (Path(src_root) / "scripts" / ALLOW).read_text(encoding="utf-8")
        base_allow = re.sub(r"^# 上限：(\d+)", lambda m: "# 上限：%d" % (int(m.group(1)) + 1), base_allow, flags=re.M)
        al = d / "a.allow"; al.write_text(base_allow.rstrip("\n") + "\n" + ent + "\n", encoding="utf-8")
        if check(d, al, quiet=True):
            print("名单里写了一条还红：%s" % check(d, al, quiet=True))
            return 1
        p.write_text(orig + add + add, encoding="utf-8")
        bad = check(d, al, quiet=True)
        if len(bad) != 1:
            print("名单里一条放行了好几处（照抄名单里的行就绕过去了）：%s" % bad)
            return 1
        return 0
    finally:
        shutil.rmtree(d, ignore_errors=True)


def main(argv):
    root, do_st = None, False
    for a in argv:
        if a == "--selftest":
            do_st = True
        else:
            root = Path(a).resolve()
    if do_st:
        return selftest(root or HERE.parent)
    root = root or HERE.parent
    return 1 if check(root) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
