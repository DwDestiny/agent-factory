#!/usr/bin/env python3
"""验收人写着“与本改动无关”的跳过地图行和本次改动文件对不对得上：规则只在这一份，scripts/fac 的 hold_skips 和验收 skill 的 ctl check-skip 都调它。

Input:  hold <验收工作树> <被验的提交> <基准分支> <无关行文件>；check-skip <factory 工作树> <verdict 文件> [基准提交]。
Output: hold 一行一条、五列用单元分隔符隔开（pool 名 / single 名 原行 标签 hit、nomap、nofiles、nc 明细），读不了无关行文件退非零、fac 照旧逐条挂；
        check-skip 冲突一行一条打在标准输出，跳过行为无/空、无交叠退 0，命中冲突、参数或文件非法退 1（原因在标准错误）。
Pos: 纯标准库，不导入调度和业务层；地图条目、行名切分、路径边界这几个判断只写在这里。"""
import fnmatch
import os
import re
import subprocess
import sys

REL_RE = re.compile(r"^(.+?)[：:]\s*与本改动无关[。．.！!～~\s]*$")   # 行名：原因。原因就是“与本改动无关”这一个写法（句末带个句号也算），带着别的话的不算
SEP = "｜|：:×（("
TOKEN_RE = re.compile(r"(?<![A-Za-z0-9_/-])((?:\./)?[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.*?+-]+)+|(?:\./)?[A-Za-z0-9_.-]+\.[A-Za-z0-9]+)")
GLOB_RE = re.compile(r"[*?[]")
FEATDIR = ".agents/skills/verify-factory/features"
MARK = "跳过的地图行："

def cut(s):
    """行名里的功能名：第一个分隔符以前的（下单｜小程序入口、下单：小程序入口 都对到“下单”）。"""
    return re.split("[" + SEP + "]", s, 1)[0].strip()

def row_name(row):
    """一行跳过行的行名和功能名：写着“行名：与本改动无关”取行名，没这么写的整行就是行名。"""
    m = REL_RE.match(row)
    name = m.group(1).strip() if m else row
    return name, cut(name)

def bounded(text, p):
    """text 里写到 p 这个路径：前后不能再接路径里的字符（a 不算写在 scripts/fac 里）；行首、行尾两头没有字符，算写到了。"""
    return re.search(r"(?<![A-Za-z0-9_./-])" + re.escape(p) + r"(?![A-Za-z0-9_./-])", text) is not None

def map_hit(text, f):
    """地图条目正文 text 有没有列到改动文件 f：文件本身；地图写了它上两级起的目录（带斜杠）也算列着。"""
    parts = f.split("/")
    return any(bounded(text, x) for x in [f] + ["/".join(parts[:i]) + "/" for i in range(2, len(parts))])

def load_entries(text, d, norm):
    """功能地图一份 README 摊成一项一项：(功能名, 说明页路径列表, README 那一行)。链接行、表格行、没写成链接直接写了 .md 路径的都认。
    norm 把相对 d 的路径归一成仓库相对路径，归不出来（绝对路径、跳出仓库）给空串。"""
    ents = []
    for line in text.split("\n"):
        links = re.findall(r"\[([^\]]+)\]\(([^)\s]+)\)", line)
        plain = [p for p in (norm(os.path.join(d, x)) for x in re.findall(r"[\w./-]+\.md\b", line)) if p]
        for name, target in links:
            if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target) or target.startswith("#"):
                continue
            first = norm(os.path.join(d, target.split("#")[0]))
            if first:
                ents.append((name.strip(), [first] + plain, line))
        if not links:
            nm = re.sub(r"^[\s|*\-+•\d.]+", "", line).strip().rstrip("|").strip()
            if nm and not line.lstrip().startswith("#"):
                ents.append((nm, plain, line))
    return ents

def map_cands(ents, name, feat, read, empty_hits):
    """地图里对得上这一行的条目：功能名一样；或第一个分隔符前面的功能名一样；或行名原样写在那一行、它指向的说明里。
    行名是空的（行里只写了“：与本改动无关”）：hold 一向照“对得上所有条目”算（empty_hits），check-skip 一向不算。"""
    on = bool(name) or empty_hits
    return [e for e in ents if e[0] == name or (feat and cut(e[0]) == feat)
            or (on and name in e[2]) or (on and any(name in read(p) for p in e[1]))]

def skip_rows(path):
    """verdict 的「跳过的地图行：」段，一行一条：段里接着写的空行、缩进行、列表行都算，遇到顶格的别的内容就完。读不了抛 OSError。"""
    with open(path, encoding="utf-8", errors="replace") as fh:
        vlines = fh.read().splitlines()
    start = next((i for i, l in enumerate(vlines) if l.startswith(MARK)), None)
    if start is None:
        return []
    sec = [vlines[start][len(MARK):]]
    for line in vlines[start + 1:]:   # 段里接着写的空行、缩进行、列表行都算，遇到顶格的别的内容就完
        if line.strip() and not re.match(r"^[ \t]", line) and not re.match(r"^[-*][ \t]", line):
            break
        sec.append(line)
    return [t for t in (re.sub(r"^[-*][ \t]*", "", raw.strip()).strip() for raw in sec) if t]

def git(root, *args):
    p = subprocess.run(["git", "-C", root] + list(args), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return p.returncode, p.stdout.decode("utf-8", "replace")

zfiles = lambda text: [x for x in text.split("\0") if x]

def diff_files(root, *args):
    rc, out = git(root, "diff", "--name-only", "-z", *args)
    return rc, zfiles(out)

emit = lambda *f: print("\x1f".join(f))

def repo_path(path):
    """归一成仓库相对路径；绝对路径、跳出仓库的给空串。"""
    p = "" if os.path.isabs(path) else os.path.normpath(path).replace(os.sep, "/")
    return "" if p == ".." or p.startswith("../") else p

def tokens(line):
    """跳过行里点名的仓内相对路径和裸文件名：{path 归一后的, rooted 是不是 ./ 开头, raw 原样写法}，重复的只留一个。"""
    got, seen = [], set()
    for raw in (m.group(1) for m in TOKEN_RE.finditer(line)):
        rooted = raw.startswith("./")
        norm = (raw[2:] if rooted else raw).rstrip("./")
        if norm and (norm, rooted) not in seen:
            seen.add((norm, rooted))
            got.append({"path": norm, "rooted": rooted, "raw": raw})
    return got

def explicit_hit(cand, path):
    """行内引用的这个写法有没有点到改动文件：带通配符按通配配；带斜杠的、./ 开头的按路径（写目录就连下面的一起算）；其余按裸文件名。"""
    pat = cand["path"]
    if GLOB_RE.search(pat):
        return fnmatch.fnmatchcase(path, pat)
    if "/" in pat or cand["rooted"]:
        return path == pat or path.startswith(pat.rstrip("/") + "/")
    return os.path.basename(path) == pat

def project_base(root):
    """基准分支名：环境变量 FAC_BASE，没有就读 .factory/config 的 FAC_BASE；写了 origin/xxx 的取 xxx。"""
    v = (os.environ.get("FAC_BASE") or "").strip()
    try:
        with open(os.path.join(root, ".factory", "config"), encoding="utf-8", errors="replace") as fh:
            kv = [s.split("=", 1) for s in (l.strip() for l in fh) if s and not s.startswith("#") and "=" in s]
    except OSError:
        kv = []
    v = v or next((val.strip().strip('"').strip("'") for k, val in kv if k.strip() == "FAC_BASE"), "")
    return v[7:] if v.startswith("origin/") else v

def changed_files(root, basearg, fail):
    """本次改动碰到的文件和一句范围说明。给了基准就按基准比；没给依次试 FAC_BASE、beta、main，取第一个和 HEAD 有共同祖先的；
    无共同祖先或已在主线尖端回退 HEAD^，无父提交降级 diff-tree --root。工作区、索引、未跟踪的一并算进。"""
    rc, out = git(root, "rev-parse", "HEAD")
    head = out.strip() if rc == 0 else ""
    if basearg:
        rc, committed = diff_files(root, basearg + "...HEAD")
        display = basearg + "...HEAD"
        if rc != 0:
            rc, committed = diff_files(root, basearg, "HEAD")
            display = basearg + "..HEAD"
        if rc != 0:
            fail("基准提交读不了或 diff 取不出：" + basearg)
    else:
        committed, chosen, display = [], "", "工作区（尚无提交）"
        if head:
            fb = project_base(root)
            cand = (["origin/" + fb, fb] if fb else []) + ["origin/beta", "origin/main", "beta", "main"]
            for ref in dict.fromkeys(cand):
                if git(root, "rev-parse", "--verify", "-q", ref + "^{commit}")[0] != 0:
                    continue
                mrc, mbout = git(root, "merge-base", ref, "HEAD")
                mb = mbout.strip()
                if mrc == 0 and mb and mb != head:
                    chosen = ref
                break   # 第一个存在的基线无共同祖先、或 HEAD 已在主线尖端：按约定回退 HEAD^
            display = "HEAD^...HEAD（基线无共同祖先或已在主线尖端，回退最后一个提交）"
        if chosen:
            rc, committed = diff_files(root, chosen + "...HEAD")
            if rc != 0:
                fail("基准提交读不了或 diff 取不出：" + chosen)
            display = chosen + "...HEAD"
        elif head:
            rc, committed = diff_files(root, "HEAD^...HEAD")
            if rc != 0:
                rc, out = git(root, "diff-tree", "--root", "--no-commit-id", "--name-only", "-r", "-z", "HEAD")
                committed = zfiles(out) if rc == 0 else []
                display = "HEAD（根提交）" if rc == 0 else "HEAD（提交读不出）"
    extra = []
    for args in (("diff", "--name-only", "-z"), ("diff", "--name-only", "-z", "--cached"), ("ls-files", "-z", "--others", "--exclude-standard")):
        rc, out = git(root, *args)
        extra += zfiles(out) if rc == 0 else []   # 工作区、索引、未跟踪的一并算
    files = sorted(set(committed + extra))
    return files, "范围 %s，改动 %d 个文件" % (display, len(files))

def hold(wt, sha, base, relf):
    """没走到的地图行里原因写着“与本改动无关”的，逐行给出能不能并进汇总：pool 能；single 不能，标签说为什么（hit 点名改动碰到的文件）。"""
    with open(relf, encoding="utf-8") as fh:
        rows = [x.strip() for x in fh.read().split("\n") if x.strip()]
    rc, files = diff_files(wt, "origin/%s...%s" % (base, sha))
    if rc != 0:
        files = None   # 改动看不清
    # 功能地图：每个验收 skill 的 features/README.md，从被验的那个提交里读（地图跟着改动一起改）
    rc, out = git(wt, "ls-tree", "-r", "--name-only", sha, "--", ".agents/skills", ".claude/skills")
    readmes = [x for x in out.split("\n") if x.endswith("/features/README.md")] if rc == 0 else []
    docs = {}
    def read(p):
        if p not in docs:
            docs[p] = git(wt, "show", "%s:%s" % (sha, p))[1]
        return docs[p]
    ents = []
    for r in readmes:
        rc, text = git(wt, "show", "%s:%s" % (sha, r))
        if rc == 0:
            ents += load_entries(text, os.path.dirname(r), os.path.normpath)
    for row in rows:
        name, feat = row_name(row)
        cands = map_cands(ents, name, feat, read, True) if files is not None and readmes else []
        tag = "nofiles" if files is None else "nomap" if not readmes else "nc" if not cands else ""
        if tag:   # 改动看不清、地图读不到、地图里对不上这一行：不并进汇总，照旧逐条挂
            emit("single", name, row, tag, "")
            continue
        text = "\n".join(e[2] + "\n" + "\n".join(read(p) for p in e[1]) for e in cands)
        hits = [f for f in files if map_hit(text, f)]
        if hits:
            emit("single", name, row, "hit", "、".join(hits[:5]) + ("等 %d 个" % len(hits) if len(hits) > 5 else ""))
        else:
            emit("pool", name, "", "", "")

def check_skip(root, vf, basearg):
    """只读交叉核对：verdict 里标“与本改动无关”的跳过行点名的仓内文件、地图行、地图页说明正文，是不是其实被本次改动碰到了。"""
    def fail(msg):
        print("check-skip 没过：" + msg, file=sys.stderr)
        sys.exit(1)
    if not os.path.isfile(vf):
        fail("verdict 文件不在：" + vf)
    if git(root, "rev-parse", "--git-dir")[0] != 0:
        fail("不是 git 工作树：" + root)
    files, scope = changed_files(root, basearg, fail)
    try:
        rows = skip_rows(vf)
    except OSError:
        fail("verdict 文件读不了：" + vf)
    if not rows or "".join(rows) == "无":
        print("check-skip（%s）：跳过的地图行为无/空，退出 0" % scope)
        return 0
    cache = {}
    def read(p):   # 地图页从工作树里读，读不到当空
        if p not in cache:
            try:
                with open(os.path.join(root, p), encoding="utf-8", errors="replace") as fh:
                    cache[p] = fh.read()
            except OSError:
                cache[p] = ""
        return cache[p]
    ents = load_entries(read(repo_path(os.path.join(FEATDIR, "README.md"))), FEATDIR, repo_path)
    conflicts, seen_out = [], set()
    def clash(key, msg):
        if key not in seen_out:
            seen_out.add(key)
            conflicts.append(msg)
    for row in rows:
        if "无关" not in row:
            continue
        cands = tokens(row)
        for cand in cands:
            for f in files:
                if explicit_hit(cand, f):
                    clash((row, f, "path", cand["path"]), "冲突：跳过行「%s」标着与本改动无关，但本次改动碰到了 %s（行内引用 %s）" % (row, f, cand["raw"]))
        row_entries = list(ents)
        for cand in cands:   # 行里写了地图文件名（cli-health.md）：地图页本身也算这一行指向的条目
            if cand["path"].endswith(".md"):
                target = repo_path(os.path.join(FEATDIR, os.path.basename(cand["path"])))
                if target and os.path.isfile(os.path.join(root, target)) and not any(e[1][:1] == [target] for e in row_entries):
                    row_entries.append((os.path.basename(target), [target], ""))
        name, feat = row_name(row)
        for e in map_cands(row_entries, name, feat, read, False):
            text = e[2] + "\n" + "\n".join(read(p) for p in e[1])
            mapname = e[1][0] if e[1] else "（地图页读不出）"
            for f in files:
                if f in e[1] or map_hit(text, f):
                    clash((row, f, "map", mapname), "冲突：跳过行「%s」标着与本改动无关，但功能地图 %s（%s）涉及本次改动文件 %s" % (row, mapname, e[0] or mapname, f))
    for msg in conflicts:
        print(msg)
    sys.stdout.flush()
    if conflicts:
        print("check-skip（%s）：发现跳过行命中本次改动文件（见上），退出 1" % scope, file=sys.stderr)
        return 1
    print("check-skip（%s）：跳过行与本次改动文件无交叠，退出 0" % scope)
    return 0

def main(argv):
    if len(argv) == 5 and argv[0] == "hold":
        hold(*argv[1:])
        return 0
    if len(argv) in (3, 4) and argv[0] == "check-skip":
        return check_skip(argv[1], argv[2], argv[3] if len(argv) == 4 else "")
    print("用法：skip_check.py hold <验收工作树> <被验的提交> <基准分支> <无关行文件>；skip_check.py check-skip <factory 工作树> <verdict 文件> [基准提交]", file=sys.stderr)
    return 2

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
