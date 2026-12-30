#!/usr/bin/env bash
# agent-factory 项目入队硬检查（.factory/brief-check.sh）
# 拦截本仓历史高频返工项：判据缺箭头、判据依赖“作者报告”、判据用远端无分支的 origin/<branch> 两点 diff、改主桶文稿未写 gates_hard 复验、
# 判据里 --only 引用了不存在的自检节名（新35）；判据节别名、→ 两侧空格容错与空判据拦截与 scripts/forms.py 同口径（新18/41/45）；
# 判据调本仓脚本的样子和真实 CLI 对不上（新92）；时限不够跑点名的长自检节（新78）；发版活正文点名不存在的仓内路径（新68）；主桶余量不足只提醒不拦（新26）；
# 发版/体验文档活正文引用的提交（「提交 <sha>」「commit(s) <sha> [<sha>…]」不分大小写、链接 /commit/<sha>）不在目标工作树 HEAD 祖先链里（新115）；主桶余量 < 500 B 提醒先做零信息损失精简（新113）；
# 新68/新115 的围栏只跳过程序/命令代码块（sh/bash/python/json…），CHANGELOG 草稿放进 markdown/无语言围栏照查；
# 新68/新115/新113 看正文和地盘、不看判据，任务书没有判据节也照查；地盘点名自检节脚本提醒实测校准估时（新97）。
set -eu
brief="${1:-}"
role="${3:-${FAC_ROLE:-}}"
[ -n "$brief" ] && [ -f "$brief" ] || exit 0
case "$role" in
  作者|返工) ;;
  *) exit 0 ;;
esac
script_dir="$(cd "$(dirname "$0")" && pwd -P)"
if [ -n "${FAC_PROJECT_ROOT:-}" ] && [ -f "$FAC_PROJECT_ROOT/scripts/selfcheck/common.sh" ]; then
  proj_root="$FAC_PROJECT_ROOT"
else
  proj_root="$(cd "$script_dir/.." && pwd -P)"
fi

python3 - "$brief" "$proj_root" <<'PY'
import difflib, fnmatch, os, re, subprocess, sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
root = sys.argv[2]   # 项目根：判据里的路径/节名核验、发版活的提交祖先链核验、主桶余量统计都用它
errs = []
warns = []

def _territory_buckets(territory):
    touches_main = False
    touches_plan = False
    for raw in territory.split():
        tok = raw.strip("\"'`“”‘’（）()[]<>，,、;；")
        while tok.startswith("./"):
            tok = tok[2:]
        if not tok:
            continue
        base = tok.rstrip("/")
        if base in ("references", "assets/templates") or tok in ("references/*", "references/**", "assets/templates/*", "assets/templates/**"):
            touches_main = True
            touches_plan = True
            continue
        is_plan = False
        for root in ("references", "assets/templates"):
            if tok == root + "/plan" or tok.startswith(root + "/plan/") or fnmatch.fnmatchcase(tok, root + "/plan*"):
                is_plan = True
                break
        if is_plan:
            touches_plan = True
            continue
        if tok == "SKILL.md":
            touches_main = True
            continue
        for root in ("references", "assets/templates"):
            if tok == root or tok.startswith(root + "/"):
                touches_main = True
                break
    return touches_main, touches_plan

# 解析头部 地盘：
territory = ""
limit_min = None   # 头部 时限：<N> 分钟（新78 用）
named_tree = ""    # 头部 工作树：<路径>（新115 用：引用的提交在这棵树里核）
for line in text.splitlines():
    s = line.strip()
    if not s:
        break
    mlim = re.match(r"^时限[：:]\s*([0-9]+(?:\.[0-9]+)?)\s*分钟", s)
    if mlim and limit_min is None:
        limit_min = float(mlim.group(1))
    if s.startswith("地盘：") or s.startswith("地盘:"):
        territory = s.split("：", 1)[-1] if "：" in s else s.split(":", 1)[-1]
    if s.startswith("工作树：") or s.startswith("工作树:"):
        named_tree = (s.split("：", 1)[-1] if "：" in s else s.split(":", 1)[-1]).strip().strip("\"'` ")

# 切出判据节：与 forms.py 同口径（## 判据 / 完成判据 / 验收判据 / 完成/验收判据，以及
# ## 验收标准 / ## 完成标准 / ## 交付标准，带括号/冒号/说明后缀都认；到下一个 ^## 标题为止；跳过围栏代码块）。
# 判据行写法也与 forms.py 同口径：→ 两侧允许 0 个或多个水平空白；空判据节必拦。
CRITERION_RE = re.compile(r"^(?:- )?A([1-9][0-9]*) \[(测试|接口|界面|实机|人看)\] +(\S(?:.*?\S)?)[ \t]*→[ \t]*(\S(?:.*?\S)?)[ \t]*$")
CRITERION_LIKE_RE = re.compile(r"^(?:-\s*)?A([1-9][0-9]*)(?=$|[\s\[（(：:])")
CRITERIA_SECTION_RE = re.compile(r"^##\s+(?:(?:(?:完成[/／]?验收|完成|验收)\s*)?判据|(?:完成|验收|交付)(?:[/／](?:完成|验收|交付))*\s*标准)(?:$|[（(\s：:])")
FENCE_RE = re.compile(r"^[ \t]*(?:```|~~~)")
VALID_KINDS = {"测试", "接口", "界面", "实机", "人看"}
lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
sections = []
st = {"in": False, "fence": False, "title": "", "line": 0, "valid": 0, "err0": 0, "lines": []}
fence_of = []   # 每一行是不是在围栏代码块里
code_fenced = []   # 每一行是不是在程序/命令代码块里（开栏语言标签在 CODE_LANGS 白名单里，不分大小写）。发版活 新68/新115 只跳这种：
                   # markdown/md/txt/text、无语言标签、不认识的标签一律当正文照查（返工 F1：CHANGELOG 草稿常放进 markdown 或无语言围栏，以前整块跳过放行；查不出算拦）
CODE_LANGS = {"sh", "bash", "zsh", "shell", "console", "python", "py", "js", "javascript", "ts", "typescript", "json", "yaml", "yml",
              "toml", "go", "rust", "sql", "diff", "patch", "c", "cpp", "java", "ruby", "php", "makefile", "dockerfile"}
_open_lang = ""
for _l in lines:
    if FENCE_RE.match(_l):
        if not st["fence"]:   # 开栏行：语言标签是围栏符后面第一个词
            _mf = re.match(r"^[ \t]*(?:```+|~~~+)[ \t]*([^\s`]+)", _l)
            _open_lang = _mf.group(1).lower() if _mf else ""
        fence_of.append(True)
        code_fenced.append(_open_lang in CODE_LANGS)
        st["fence"] = not st["fence"]
        continue
    fence_of.append(st["fence"])
    code_fenced.append(st["fence"] and _open_lang in CODE_LANGS)
st["fence"] = False
def close_section():
    if not st["in"]:
        return
    if st["valid"] == 0 and len(errs) == st["err0"]:
        errs.append("第 %d 行 判据节「%s」没有任何有效判据行（空判据）：要写 - A<数字> [测试|接口|界面|实机|人看] 怎么做 → 期望（例：- A1 [测试] python3 -c \"print(1)\" → 退出 0）" % (st["line"], st["title"]))
    sections.append("\n".join(st["lines"]))
    st["in"] = False
for lineno, line in enumerate(lines, 1):
    if FENCE_RE.match(line):
        st["fence"] = not st["fence"]
        continue
    if st["fence"]:
        continue
    if re.match(r"^##\s", line):
        close_section()
        msec = CRITERIA_SECTION_RE.match(line)
        if msec:
            st.update({"in": True, "title": line.strip().lstrip("#").strip(), "line": lineno,
                       "valid": 0, "err0": len(errs), "lines": []})
        continue
    if not st["in"]:
        continue
    st["lines"].append(line)
    if CRITERION_RE.match(line):
        st["valid"] += 1
        continue
    m = CRITERION_LIKE_RE.match(line)
    if not m:
        continue
    aid = "A" + m.group(1)
    s = line.strip()
    km = re.search(r"\[([^\]]+)\]", s)
    if km and km.group(1) not in VALID_KINDS:
        errs.append("判据验法 [{}] 不在五类（测试/接口/界面/实机/人看）内，请改成 [测试] 等：{}".format(km.group(1), s[:90]))
    elif "→" not in s and "->" not in s:
        errs.append("判据行缺少「→」分隔（测试命令 → 期望结果）：{}".format(s[:90]))
    elif "→" in s:
        mb = re.match(r"^(?:-\s*)?A[1-9][0-9]*\s*\[[^\]]*\](.*)$", s)
        how, sep, expect = (mb.group(1) if mb else "").partition("→")
        if not sep:
            errs.append("判据行写法不合规（要写 - A<数字> [测试|接口|界面|实机|人看] 怎么做 → 期望）：{}".format(s[:90]))
        elif not how.strip():
            errs.append("判据行空做法（→ 前面要写怎么做）：{}".format(s[:90]))
        elif not expect.strip():
            errs.append("判据行空期望（→ 后面要写期望看到什么）：{}".format(s[:90]))
        else:
            errs.append("判据行写法不合规（要写 - A<数字> [测试|接口|界面|实机|人看] 怎么做 → 期望）：{}".format(s[:90]))
    else:
        errs.append("判据行写法不合规（须用「→」分隔；`->` 不算）：{}".format(s[:90]))
close_section()
crit_body = "\n".join(sections)
# 新56：判据里显式引用的本仓 scripts/、.agents/skills/、references/ 具体文件路径必须真实存在
# （不限扩展名，无扩展名脚本也查；./ 前缀规范化后同查；目录、通配符/花括号路径跳过）；
# 作者活本轮要新建的文件可以用 地盘： 声明豁免（支持目录前缀与 fnmatch 通配，含 /*、/**）。
# 只认裸仓内相对路径；_tmp/、/tmp/ 等示例里的同形路径因前面带 / 不匹配。查不出时按拦截类缺省算拦。
def check_paths(body, path_re, lead):
    territory_tokens = []
    for tok in re.split(r"\s+", territory.strip()):
        tok = tok.strip("\"'`“”‘’（）()[]<>，,、;；")
        if tok:
            territory_tokens.append(tok)
    def _strip_dot_slash(p):
        while p.startswith("./"):
            p = p[2:]
        return p
    def in_territory(path):
        path = _strip_dot_slash(path)
        for tok in territory_tokens:
            t = _strip_dot_slash(tok)
            base = t.rstrip("/")
            if base.endswith("/**"):
                base = base[:-3].rstrip("/")
            elif base.endswith("/*"):
                base = base[:-2].rstrip("/")
            if base and (path == base or path.startswith(base + "/")):
                return True
            if t and fnmatch.fnmatchcase(path, t.rstrip("/") or t):
                return True
        return False
    missing_paths = []
    seen_paths = set()
    for match in path_re.finditer(body):
        raw = match.group(1)
        if any(c in raw for c in "*?["):
            continue
        end = match.end()
        if end < len(body) and body[end] in "*?[{":
            continue
        rel = _strip_dot_slash(raw).rstrip(".,;:")
        if not rel or rel.endswith("/"):
            continue
        if rel in seen_paths:
            continue
        seen_paths.add(rel)
        full = os.path.join(root, *rel.split("/"))
        if os.path.isdir(full) or os.path.isfile(full) or in_territory(rel):
            continue
        missing_paths.append(rel)
    if missing_paths:
        errs.append(lead + "：{}；改成真实存在的路径。本轮要新建它，必须把该文件或所在目录写进 地盘：".format("、".join(missing_paths)))
path_re = re.compile(r"(?<![A-Za-z0-9_./-])((?:\./)?(?:scripts|\.agents/skills|references)/[A-Za-z0-9_./*?\[\]-]+)")

if crit_body:
    if "作者报告" in crit_body:
        errs.append("判据中不得以「作者报告」为验收入口：请改成直接跑命令或查代码/证据")
    if re.search(r"git\s+diff\b[^\n]*origin/[A-Za-z0-9._/-]+", crit_body):
        errs.append("判据中避免写 `git diff origin/<分支>`（远程裸仓常无该追踪分支）；请改写 `<起点提交>..HEAD` 或 `git log`")
    touches_main, _touches_plan = _territory_buckets(territory)
    if touches_main:
        if "gates_hard" not in crit_body and "gates_hard" not in text:
            errs.append("地盘触及主桶文字（SKILL.md / references/ / assets/templates/）：请在判据里明确跑 `--only gates_hard` 核对 38,000 字节预算")
    # 新35：判据里 selfcheck --only <节名/编号> 必须是真实分片表里的节（作者活与返工活都走这里）
    common = os.path.join(root, "scripts", "selfcheck", "common.sh")
    table = ""
    if os.path.isfile(common):
        try:
            pr = subprocess.run(["bash", "-c", '. "$1" >/dev/null 2>&1; sc_shards', "_", common],
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5)
            if pr.returncode == 0:
                table = pr.stdout
        except (OSError, subprocess.SubprocessError, ValueError):
            table = ""
    sections = []
    for line in table.splitlines():
        cols = line.split("\t")
        if len(cols) < 2:
            continue
        rid = cols[0].strip()
        reps = [x for x in cols[1].split() if not x.startswith("+")]
        if not rid or not reps:
            continue
        est = int(cols[2]) if len(cols) > 2 and cols[2].strip().isdigit() else 0
        f = reps[0]
        stem = f[:-3] if f.endswith(".sh") else f
        name = stem
        try:
            with open(os.path.join(root, "scripts", "selfcheck", f), encoding="utf-8", errors="replace") as fh:
                mm = re.search(r'(?m)^echo "== (.*)"\s*$', fh.read())
                if mm:
                    name = mm.group(1)
        except OSError:
            pass
        sections.append({"id": rid, "stem": stem, "name": name, "est": est})
    def only_tokens(body):
        return []
    def only_section(tok):
        return None
    if sections:
        exact = {}
        for sec in sections:
            for label in (sec["id"], sec["stem"], sec["name"]):
                exact.setdefault(label, sec)
        all_labels = []
        for sec in sections:
            for lab in (sec["stem"], sec["name"]):
                if lab and lab not in all_labels:
                    all_labels.append(lab)
        only_re = re.compile(r"selfcheck(?:\.sh)?\s+--only(?:\s+|=)")
        trail = "\"'`.,;:!?，。；：！？、）)]}>”’"
        def only_tokens(body):
            out = []
            pos = 0
            while True:
                mm = only_re.search(body, pos)
                if not mm:
                    break
                i, n = mm.end(), len(body)
                while i < n and body[i] in " \t":
                    i += 1
                if i >= n or body[i] in "\r\n":
                    out.append("")
                    pos = max(i, mm.end())
                    continue
                ch = body[i]
                if ch in "\"'`“”":
                    close = {"“": "”", "”": "”"}.get(ch, ch)
                    j = i + 1
                    while j < n and body[j] not in (close, "\r", "\n"):
                        j += 1
                    raw = body[i + 1:j]
                    pos = j + 1 if j < n and body[j] == close else j
                else:
                    j = i
                    while j < n and not body[j].isspace() and body[j] != "→":
                        j += 1
                    raw = body[i:j]
                    pos = j
                tok = raw.strip()
                while tok and tok[0] in "\"'`“”‘’（(":
                    tok = tok[1:].lstrip()
                while tok and tok[-1] in trail:
                    tok = tok[:-1].rstrip()
                out.append(tok)
            return out
        for val in only_tokens(crit_body):
            tok = val.strip()
            if not tok:
                errs.append("判据里 `selfcheck --only` 后面没写自检节名（--only 只能写编号、节文件名或节名）；相近的合法节名：{}".format(
                    "、".join([sec["stem"] for sec in sections[:5]])))
                continue
            if re.search(r"[,，]", tok):
                parts = [x.strip() for x in re.split(r"[,，]", tok) if x.strip()]
                if len(parts) > 1:
                    sug = " && ./fac selfcheck ".join("--only " + p for p in parts)
                    errs.append("判据里 `selfcheck --only {}` 不能逗号拼多节（真实 CLI 把整段当一节，会退 2 没有这一节）；拆成 `{}` 分两次跑".format(
                        tok, sug))
                else:
                    errs.append("判据里 `selfcheck --only {}` 后面多了逗号（--only 只能写一节，真实 CLI 会退 2 没有这一节）；去掉逗号".format(tok))
                continue
            if tok in exact:
                continue
            cand = [sec for sec in sections if sec["name"].startswith(tok)]
            if len(cand) == 1:
                continue
            if len(cand) > 1:
                errs.append("判据里 `selfcheck --only {}` 不止一节对得上：{}；写全名、节名或编号".format(
                    tok, "、".join(sec["name"] for sec in cand[:6])))
                continue
            pref = [sec["stem"] for sec in sections if sec["stem"].startswith(tok)]
            close = difflib.get_close_matches(tok, all_labels, n=4, cutoff=0.3)
            sug = []
            for x in pref + close:
                if x not in sug:
                    sug.append(x)
            if not sug:
                sug = [sec["stem"] for sec in sections[:5]]
            errs.append("判据里 `selfcheck --only {}` 不在真实自检节表里（--only 只能写编号、节文件名或节名）；相近的合法节名：{}".format(
                tok, "、".join(sug[:5])))
        # 新27：判据点名的节估时 >=240 秒容易撞 worker 时限/300 秒片：只提醒不拦。写法照验收规矩——先单跑新用例，整节只跑 1 遍；长期慢就拆片
        def only_section(tok):
            sec = exact.get(tok)
            if sec:
                return sec
            cand = [x for x in sections if x["name"].startswith(tok)]
            return cand[0] if len(cand) == 1 else None
        for val in only_tokens(crit_body):
            tok = val.strip()
            if not tok or re.search(r"[,，]", tok):
                continue
            sec = only_section(tok)
            if sec and sec["est"] >= 240:
                msg = "判据点名的自检节 %s 分片表估时 %d 秒（>=240）：先单跑新用例，整节只跑 1 遍；仍超预算就考虑拆片" % (sec["name"], sec["est"])
                if msg not in warns:
                    warns.append(msg)
    # 新56：判据里显式引用的本仓路径必须真实存在（check_paths 与下面发版活 新68 共用，定义在外层）
    check_paths(crit_body, path_re, "判据引用的仓库路径不存在")
    # 新26（plan 桶）：地盘动 plan 桶而 plan 桶余量不足 500 B：只提醒不拦。算法和 text.sh 同一份数据
    _touches_main, touches_plan = _territory_buckets(territory)
    if touches_plan:
        pfiles = []
        for sub in ("references/plan", "assets/templates/plan"):
            d = os.path.join(root, sub)
            if os.path.isdir(d):
                pfiles += [os.path.join(d, fn) for fn in os.listdir(d) if fn.endswith(".md")]
        ptotal = sum(os.path.getsize(x) for x in pfiles if os.path.isfile(x))
        pleft = 16000 - ptotal
        if pleft < 500:
            warns.append("plan 桶文字（references/plan/ + assets/templates/plan/）现在 %d / 16000 字节，只剩 %d B，这份任务书的地盘又动了它：先删后加、别调额度，改完跑 --only text" % (ptotal, max(0, pleft)))
    # 新92：判据里调本仓脚本，命令行要和真实 CLI 对得上。只认 python3/python 直接带起的调用；脚本后面紧跟的不是选项、不是路径样子、
    # 也不是分隔符的，当是在说这个脚本、不是在调它，不管。只拦已知的几种错写，别的一律放。
    TERM = "&|;；→<>`\"'"
    def cmd_tokens(line, end):
        """脚本名后面到这条命令结束（遇 && || | ; → 重定向 反引号 引号 为止）的词"""
        seg, i, n = [], end, len(line)
        while True:
            while i < n and line[i] in " \t":
                i += 1
            if i >= n or line[i] in TERM or re.match(r"[0-9]*[<>]", line[i:]):
                break
            j = i
            while j < n and not line[j].isspace() and line[j] not in TERM:
                j += 1
            seg.append(line[i:j].strip("\"'"))
            i = j
        return seg
    def pathish(t):
        return t.startswith(("-", ".", "$", "/")) or "/" in t or t.endswith((".sh", ".py"))
    pfx = r"\"?(?:\$[A-Za-z_{(][^\"\s/]*/)?(?:\./)?"
    for line in crit_body.split("\n"):
        for m in re.finditer(r"(?:python3|python)\s+" + pfx + r"scripts/portability\.py(?![\w./-])", line):
            toks = cmd_tokens(line, m.end())
            if toks and not pathish(toks[0]):
                continue
            pos, k = [], 0
            while k < len(toks):
                if toks[k] in ("--only", "--selftest"):
                    k += 2; continue
                if not toks[k].startswith("-"):
                    pos.append(toks[k])
                k += 1
            def _isfile(t):
                t = t.rstrip("/")
                while t.startswith("./"):
                    t = t[2:]
                return (t.endswith((".sh", ".py")) or "$" not in t[:1]) and os.path.isfile(os.path.join(root, *t.split("/")))   # 解析得出的仓内文件；带 $ 变量的看不出，不算
            files = [t for t in pos if t.endswith((".sh", ".py")) or _isfile(t)]
            why = ("把文件当成了仓库根目录（%s）" % "、".join(files)) if files else \
                  ("位置参数给了 %d 个（%s），它只收一个仓库根目录，单查哪几个文件要写 --only" % (len(pos), " ".join(pos))) if len(pos) >= 2 else ""
            if why and not any(w.endswith(why) for w in errs):
                errs.append("判据里 scripts/portability.py 的参数不对：%s。它收 [仓库根目录] [--only 相对路径…]，写成：python3 scripts/portability.py . --only <相对路径>" % why)
        for m in re.finditer(r"(?:python3|python)\s+" + pfx + r"scripts/(orphans|boundary|repo-check)\.py(?![\w./-])", line):
            if not cmd_tokens(line, m.end()) and "scripts/%s.py 缺仓库根目录" % m.group(1) not in "".join(errs):
                errs.append("判据里 scripts/%s.py 缺仓库根目录（后面直接是 && ; → 或行尾）：补上仓库根 .，写成：python3 scripts/%s.py ." % (m.group(1), m.group(1)))
        for m in re.finditer(r"(?:python3|python)\s+" + pfx + r"(?:scripts/)?selfcheck/partition\.py(?![\w./-])", line):
            toks = cmd_tokens(line, m.end())
            if toks and not pathish(toks[0]):
                continue
            if re.search(r"(?<!\|)\|(?!\|)", line) or "<" in line or "-h" in toks or "--help" in toks:
                continue
            if not any("partition.py" in w for w in errs):
                errs.append("判据里裸调 scripts/selfcheck/partition.py（没从管道喂分片表，也没带 --help）：它从标准输入读 sc_shards 的表。写成：bash -c '. scripts/selfcheck/common.sh >/dev/null 2>&1; sc_shards' | python3 scripts/selfcheck/partition.py --dir scripts/selfcheck --check")
    # 新78：头部写了 时限：<N> 分钟、判据又点名估时 >120 秒的自检节：N*60 至少是估时的 2 倍，不然节还没跑完人先被时限掐断
    if limit_min is not None:
        for val in only_tokens(crit_body):
            tok = val.strip()
            if not tok or re.search(r"[,，]", tok):
                continue
            sec = only_section(tok)
            if not sec or sec["est"] <= 120 or limit_min * 60 >= 2 * sec["est"]:
                continue
            need = int(round(2 * sec["est"] / 60.0))
            msg = "时限 %g 分钟不够跑判据点名的自检节 %s（分片表估时 %d 秒，至少留 2 倍 ≈ %d 分钟）：放宽 时限：，或把这条换成只跑相关方法/单测（不整节跑）" % (limit_min, sec["name"], sec["est"], need)
            if msg not in errs:
                errs.append(msg)
# 新68：发版/文档活（地盘含 CHANGELOG.md）正文反引号里点名的 scripts/<名>.sh|py、.agents/skills/… 文件必须真在仓里（或在 地盘： 里）。
# 发版说明写了不存在的脚本名，多半是切片没合进来就先写了说明。只看反引号里的，散文里提到的不管。
# 围栏只跳过程序/命令代码块（CODE_LANGS）；CHANGELOG 草稿放进 markdown/无语言围栏照查，与 新115 同口径。
if "CHANGELOG.md" in territory:
    prose = "\n".join(l for l, fenced in zip(lines, code_fenced) if not fenced and l.strip() not in ("```", "~~~"))
    spans = "\n".join(m.group(1) for m in re.finditer(r"`([^`\n]+)`", prose))
    ghost_re = re.compile(r"(?<![A-Za-z0-9_./-])((?:\./)?(?:scripts/[A-Za-z0-9_/*?\[\]-]+\.(?:sh|py)|\.agents/skills/[A-Za-z0-9_./*?\[\]-]+))")
    check_paths(spans, ghost_re, "发版活正文（反引号里）点名的仓库路径不存在")
# 新68 这条看的也是正文不是判据：任务书没有判据节也照查（以前同样包在 if crit_body: 里）。
# 新115：发版/体验文档活（地盘含 CHANGELOG.md 或 .factory/trial/）正文（围栏代码块外）写了「提交 <sha>」「commit <sha>」或链接 /commit/<sha>：
# 引用的提交必须在目标工作树的 HEAD 祖先链里，任一不在就硬拦——文档写「已修」而分支里还没合进那次提交，多半是切片没合就先写了说明。
# 这条看的是正文不是判据：任务书没有判据节也照查（以前包在 if crit_body: 里，没判据节就整段绕过）。
# 目标工作树和 pump._brief_tree_root 同口径：头部 工作树： 点名的树（相对项目根或绝对路径）在且有 .git 就用它，没点名或树不在看当前仓库根。
# 查不出算拦（拦截类缺省）：提交不存在、不是 git 仓库、git 起不来都退非 0，回执里写明是哪一种。
if "CHANGELOG.md" in territory or ".factory/trial" in territory:
    tree = root
    p = named_tree if os.path.isabs(named_tree) else os.path.join(root, named_tree)
    if named_tree and os.path.exists(os.path.join(p, ".git")):
        tree = os.path.realpath(p)
    prose = "\n".join(l for l, fenced in zip(lines, code_fenced) if not fenced)
    # 提交号紧跟在 提交/commit(s)、链接 /commit/<sha> 后面（不分大小写，中间只隔冒号、空白、反引号或 /）；后面还可以用空白、逗号、顿号、and/&、
    # 反引号连着写更多提交号，逐个核；遇到别的文本就停，没有前缀的裸词不碰（返工 F2）
    sha_re = re.compile(r"(?:提交|commits?)[：:\s`/]*", re.IGNORECASE)
    one_re = re.compile(r"[0-9a-fA-F]{7,40}(?![0-9a-fA-F])")
    sep_re = re.compile(r"(?:[\s,，、&`]|\band\b)+", re.IGNORECASE)
    shas = []
    for m in sha_re.finditer(prose):
        i = m.end()
        while True:
            ms = one_re.match(prose, i)
            if not ms:
                break
            if ms.group(0).lower() not in shas:
                shas.append(ms.group(0).lower())
            mg = sep_re.match(prose, ms.end())
            if not mg:
                break
            i = mg.end()
    bad = []
    for sha in shas:
        try:
            pr = subprocess.run(["git", "-C", tree, "merge-base", "--is-ancestor", sha, "HEAD"],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=10)
            rc, err = pr.returncode, (pr.stderr or "").strip()
        except (OSError, subprocess.SubprocessError, ValueError) as e:
            rc, err = 128, str(e)
        if rc == 0:
            continue
        if rc == 1:
            why = "不在 HEAD 祖先链里（还没合入）"
        elif "Not a valid object name" in err or "Not a valid commit name" in err or "bad revision" in err or "unknown revision" in err:
            why = "这个仓库里没有这个提交"
        else:
            why = "核验没跑成（%s）" % ((err.splitlines() or ["git 退 %d" % rc])[-1][:160])
        bad.append("%s：%s" % (sha, why))
    if bad:
        errs.append("发版/体验文档活正文引用的提交在目标工作树 {} 里核不过（git merge-base --is-ancestor <提交> HEAD）：{}。"
                    "先合入依赖提交或变基到含该提交的基线再入队；判据里加一条 git merge-base --is-ancestor <提交> HEAD 核验".format(tree, "；".join(bad)))
# 新26/新113：地盘动主桶而主桶余量不足 500 B：只提醒不拦（额度在 scripts/selfcheck/text.sh、gates_hard.sh，超了那边会红）。算法和 text.sh 同一份数据。
# 新113：回执写明当前字节数与余量，先做零信息损失精简或把示例挪到 assets/examples/，别靠调额度
# 这条看的是地盘不是判据：任务书没有判据节也照查（以前包在 if crit_body: 里，没判据节就不提醒）。
touches_main, _touches_plan = _territory_buckets(territory)
if touches_main:
    bskip = re.compile(r"/(references|assets/templates)/plan/|/references/trial\.md$|/references/issue\.md$|/references/visibility-checklist\.md$|/assets/templates/trial\.md$|/assets/templates/brief-trial\.md$")
    bfiles = []
    for sub in ("references", "assets/templates"):
        for dp, _dirs, fns in os.walk(os.path.join(root, sub)):
            bfiles += [os.path.join(dp, fn) for fn in fns if fn.endswith(".md")]
    bfiles = [x for x in bfiles if not bskip.search("/" + os.path.relpath(x, root).replace(os.sep, "/"))] + [os.path.join(root, "SKILL.md")]
    total = sum(os.path.getsize(x) for x in bfiles if os.path.isfile(x))
    left = 38000 - total
    if left < 500:
        warns.append("主桶文字（SKILL.md + references/ + assets/templates/）现在 %d / 38000 字节，只剩 %d B（不足 500 B），这份任务书的地盘又动了它：先做零信息损失精简（先删后加），或把示例挪到 assets/examples/；别调额度，改完跑 --only gates_hard" % (total, max(0, left)))
# 新96：地盘触及写共享目录的核心脚本，正文却没写消费方/兼容口径；或明确要在 queue/cooldown 落非标准旁支文件却没写扫描方/排除口径——只提醒不拦
shared_writers = ("scripts/pump.py", "scripts/quota.py", "scripts/fulltest.py", "scripts/engines/", "scripts/proto_store.py")
def territory_tokens():
    out = []
    for tok in re.split(r"\s+", territory.strip()):
        tok = tok.strip("\"'`“”‘’（）()[]<>，,、;；")
        if tok:
            out.append(tok.rstrip("/") if tok != "scripts/engines/" else tok)
    return out
def touches_shared_writer():
    for tok in territory_tokens():
        for pat in shared_writers:
            if pat.endswith("/"):
                if tok.startswith(pat) or tok == pat.rstrip("/"):
                    return pat
            elif tok == pat:
                return pat
    return ""
consumer_words = ("谁还扫", "消费方", "读取方", "兼容", "同口径")
hit_writer = touches_shared_writer()
if hit_writer and not any(w in text for w in consumer_words):
    warns.append("地盘触及写共享目录的核心脚本 %s：正文先写清谁还扫/消费方/读取方与兼容同口径，新增共享文件才不会漏消费方（巡园新96）" % hit_writer)
scan_words = ("谁还扫", "扫描方", "排除", "兼容")
add_words = re.compile(r"新增|新落|新建|创建|添加|写入|旁支")
side_file_re = re.compile(r"(\.factory/queue|cooldown)/([^\s，。；：、）)`\"']+)")
def nonstandard_side_files():
    out = []
    for line in lines:
        if not add_words.search(line):
            continue
        for m in side_file_re.finditer(line):
            base = m.group(2).rstrip("/").rsplit("/", 1)[-1]
            if not base or base == "brief.md":
                continue
            if "." in base or "旁支" in line:
                out.append(m.group(1) + "/" + m.group(2))
    return out
side_files = nonstandard_side_files()
if side_files and not any(w in text for w in scan_words):
    warns.append("正文要在共享目录新增非标准旁支文件 %s：先写清谁还扫/扫描方、哪些要排除和兼容口径（巡园新96）" % "、".join(side_files[:3]))
# 新97：地盘点名自检节脚本（scripts/selfcheck/*.sh；分片表件 common.sh、partition.py 不算）：只提醒不拦——
# 新节或扩写先实测耗时，再同步校准 common.sh 分片表估时；验收按估时留预算，估时偏低整节会超时、A1 白跑
sc_secs = []
for tok in territory_tokens():
    while tok.startswith("./"):
        tok = tok[2:]
    rest = tok[len("scripts/selfcheck/"):] if tok.startswith("scripts/selfcheck/") else ("" if tok == "scripts/selfcheck" else None)
    if rest is None or rest == "common.sh" or rest == "partition.py" or ("/" in rest and "*" not in rest):
        continue
    if rest == "" or rest.endswith(".sh") or "*" in rest:
        if tok not in sc_secs:
            sc_secs.append(tok)
if sc_secs:
    warns.append("地盘点名了自检节脚本 %s：新增或扩写自检节先实测耗时，再同步校准 scripts/selfcheck/common.sh 分片表估时，免得验收 A1 按偏低估时留预算、整节跑到超时" % "、".join(sc_secs[:4]))
# 新92：拆活硬闸行数上限以 scripts/flow.py 的 DEFAULT_SPLIT_MAX_LINES 为准；正文写旧值（常见 ≤800 行/800 行上限）提醒对照真实常量
split_max = 600
try:
    flowtxt = open(os.path.join(sys.argv[2], "scripts", "flow.py"), encoding="utf-8", errors="replace").read()
    fm = re.search(r"(?m)^DEFAULT_SPLIT_MAX_LINES\s*=\s*([0-9]+)", flowtxt)
    if fm:
        split_max = int(fm.group(1))
except (OSError, ValueError):
    pass
bad_limits = []
for line in lines:
    if not re.search(r"拆活|硬闸|FAC_SPLIT_MAX_LINES|行上限|上限", line):
        continue
    for mm in re.finditer(r"(?:≤|<=|＜|<)?\s*([0-9]{3,4})\s*行\s*(?:上限|硬闸)?", line):
        num = int(mm.group(1))
        if num != split_max and num not in bad_limits:
            bad_limits.append(num)
for num in bad_limits:
    warns.append("任务书把拆活硬闸上限写成 %d 行，但 scripts/flow.py 的 DEFAULT_SPLIT_MAX_LINES 是 %d：请对照真实常量改任务书（巡园新92）" % (num, split_max))
for w in warns:
    print("brief-check 提醒：" + w, file=sys.stderr)
if errs:
    for e in errs:
        print("brief-check: " + e)
    sys.exit(2)
PY
