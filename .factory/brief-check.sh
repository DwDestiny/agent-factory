#!/usr/bin/env bash
# agent-factory 项目入队硬检查（.factory/brief-check.sh）
# 拦截本仓历史高频返工项：判据缺箭头、判据依赖“作者报告”、判据用远端无分支的 origin/<branch> 两点 diff、改主桶文稿未写 gates_hard 复验、
# 判据里 --only 引用了不存在的自检节名（新35）；判据节别名、→ 两侧空格容错与空判据拦截与 scripts/forms.py 同口径（新18/41/45）；
# 判据调本仓脚本的样子和真实 CLI 对不上（新92）；时限不够跑点名的长自检节（新78）；发版活正文点名不存在的仓内路径（新68）；主桶余量不足只提醒不拦（新26）；
# 发版/体验文档活正文引用的提交（「提交 <sha>」「commit(s) <sha> [<sha>…]」不分大小写、链接 /commit/<sha>）不在目标工作树 HEAD 祖先链里（新115）；主桶余量 < 1000 B 提醒先做零信息损失精简（新113）；
# 新68/新115 的围栏只跳过程序/命令代码块（sh/bash/python/json…），CHANGELOG 草稿放进 markdown/无语言围栏照查；
# 新68/新115/新113 看正文和地盘、不看判据，任务书没有判据节也照查；地盘点名自检节脚本提醒实测校准估时、未登记分片表或估时 <= 0 提醒补登记（新97）；
# [测试]/[接口] 判据里无断言、恒退 0 的裸 git status 与不带 --exit-code/--quiet 的任意 git diff 一律退 2（新118），不依赖期望文案。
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
import ast, difflib, fnmatch, os, re, shlex, subprocess, sys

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
        code_fenced.append(_open_lang in CODE_LANGS)
        st["fence"] = not st["fence"]
        continue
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

def _territory_token_list():
    out = []
    for tok in re.split(r"\s+", territory.strip()):
        tok = tok.strip("\"'`\u201c\u201d\u2018\u2019\uff08\uff09()[]<>\uff0c,\u3001;\uff1b")
        if tok:
            out.append(tok)
    return out

def _in_territory(path):
    p = path
    while p.startswith("./"):
        p = p[2:]
    for tok in _territory_token_list():
        t = tok
        while t.startswith("./"):
            t = t[2:]
        base = t.rstrip("/")
        if base.endswith("/**"):
            base = base[:-3].rstrip("/")
        elif base.endswith("/*"):
            base = base[:-2].rstrip("/")
        if base and (p == base or p.startswith(base + "/")):
            return True
        if t and fnmatch.fnmatchcase(p, t.rstrip("/") or t):
            return True
    return False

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
        if os.path.isdir(full) or os.path.isfile(full) or _in_territory(rel):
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
        # 新97 多节求和硬拦：单条判据串 >=3 节，或 >=2 节且估时和 >300s
        for line in crit_body.split("\n"):
            mc = CRITERION_RE.match(line)
            if not mc:
                continue
            secs = []
            for val in only_tokens(line):
                tok = val.strip()
                if not tok or re.search(r"[,，]", tok):
                    continue
                sec = only_section(tok)
                if sec:
                    secs.append(sec)
            if len(secs) >= 3:
                errs.append("单条判据点名了 %d 个自检节（%s）：总节数 %d >= 3，拆成独立判据，每条只跑 1 节且估时和 <= 300 秒" % (len(secs), "、".join(s["name"] for s in secs), len(secs)))
            elif len(secs) >= 2:
                total = sum(s["est"] for s in secs)
                if total > 300:
                    errs.append("单条判据点名了 %d 个自检节（%s），估时求和 %d 秒（>300）：拆成独立判据，每条只跑 1 节且估时和 <= 300 秒" % (len(secs), "、".join(s["name"] for s in secs), total))
    # 新56：判据里显式引用的本仓路径必须真实存在（check_paths 与下面发版活 新68 共用，定义在外层）
    check_paths(crit_body, path_re, "判据引用的仓库路径不存在")
    # 新26（plan 桶）：地盘动 plan 桶而 plan 桶余量不足 1000 B：只提醒不拦。算法和 text.sh 同一份数据
    _touches_main, touches_plan = _territory_buckets(territory)
    if touches_plan:
        pfiles = []
        for sub in ("references/plan", "assets/templates/plan"):
            d = os.path.join(root, sub)
            if os.path.isdir(d):
                pfiles += [os.path.join(d, fn) for fn in os.listdir(d) if fn.endswith(".md")]
        ptotal = sum(os.path.getsize(x) for x in pfiles if os.path.isfile(x))
        pleft = 16000 - ptotal
        if pleft < 1000:
            warns.append("plan 桶文字（references/plan/ + assets/templates/plan/）现在 %d / 16000 字节，只剩 %d B（不足 1000 B），这份任务书的地盘又动了它：先删后加、别调额度，改完跑 --only text" % (ptotal, max(0, pleft)))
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
    # 新118：判据里无断言、恒退 0 的 git status / 不带 --exit-code/--quiet 的 git diff：工作树脏了、改了地盘外文件它们照样退 0，form check 机械判 PASS 却漏拦。
    # 只看验法 [测试]/[接口] 的判据行（forms.py CHECK_KINDS：这两种都走 form check 机器核退出码）。两步闭环：先剥外层成对壳（反引号/引号/全角引号/圆括号/花括号），
    # 按顶层 && || ; ； 拆段；bash/sh/zsh -c（任意标志组合）与 eval 的引号载荷递归拆段；再在段内扫描所有 git 调用（不要求段首，认可 /usr/bin/git 与全局选项，
    # 也认 $(command -v git) / `command -v git` / ${GIT:-git} / $GIT 后跟 status 或 diff，以及段首 python/python3 -c 列表里的 git 调用）。
    # 只有段内有明确真断言才放行：A 在 $( 之前以 test/[ /[[ 作断言动词（允许 if/elif、! 与散文「跑/运行/执行」前导）；
    #   同行先存变量再断言：VAR="$(...)"（可带 local/export）且同层后续段里有引用 $VAR/${VAR} 的真断言也放行；
    # B python3/python 且含 assert/sys.exit/raise 或执行 .py；C 顶层管道末端是明确真断言：grep/egrep/fgrep/rg/cmp；jq 带 -e/--exit-status；
    #   awk/perl/node/ruby 含显式非 0 退出（exit 1 / exit(1) / exit NR / exit $x / die / throw / process.exit(1) / assert；裸 exit、exit 0、exit(0) 不算）；
    #   python3 含 assert/sys.exit/raise 或 .py。裸 test/[ 不读 stdin，不算断言。
    # 裸 git status 一律拦；任何不带 --exit-code/--quiet 的 git diff（--name-only/--stat/--summary/--patch-with-stat、裸 git diff 都一样）
    # 不看期望文案用词，一律与 git status 同口径拦。词法级守卫，不是 shell/python 运行时证明器（边界见 prose-gates.md）。
    def n118_quotes_whole(t, q):
        i, n = 1, len(t)
        while i < n:
            c = t[i]
            if q != "'" and c == "\\":
                i += 2
                continue
            if c == q:
                return i == n - 1
            i += 1
        return False
    def n118_brackets_whole(t, op, cl):
        depth, i, n, quote = 0, 0, len(t), ""
        while i < n:
            c = t[i]
            if quote:
                if quote != "'" and c == "\\":
                    i += 2
                    continue
                if c == quote:
                    quote = ""
            elif c in "\"'`":
                quote = c
            elif c == op:
                depth += 1
            elif c == cl:
                depth -= 1
                if depth == 0:
                    return i == n - 1
                if depth < 0:
                    return False
            i += 1
        return False
    def n118_outer_strip(s):
        s = s.strip()
        for _ in range(12):
            t = s.strip()
            if not t:
                return ""
            if len(t) >= 2 and t[0] in "\"'`" and n118_quotes_whole(t, t[0]):
                s = t[1:-1]
                continue
            if len(t) >= 2 and t[0] == "“" and t[-1] == "”":
                s = t[1:-1]
                continue
            if len(t) >= 2 and t[0] == "(" and not t.startswith("((") and n118_brackets_whole(t, "(", ")"):
                s = t[1:-1]
                continue
            if len(t) >= 2 and t[0] == "{" and n118_brackets_whole(t, "{", "}"):
                inner = t[1:-1].strip()
                while inner.endswith((";", "；")):
                    inner = inner[:-1].rstrip()
                s = inner
                continue
            return t
        return s.strip()
    def n118_split(expr):
        segs, cur, i, n = [], "", 0, len(expr)
        quote, closeq, dp, db = "", "", 0, 0
        while i < n:
            ch = expr[i]
            if quote:
                cur += ch
                if quote != "'" and ch == "\\" and i + 1 < n:
                    cur += expr[i + 1]
                    i += 2
                    continue
                if ch == closeq:
                    quote = ""
                    closeq = ""
                i += 1
                continue
            if ch in "\"'`":
                quote, closeq = ch, ch
                cur += ch; i += 1; continue
            if ch == "“":
                quote, closeq = ch, "”"
                cur += ch; i += 1; continue
            if ch == "(":
                dp += 1
            elif ch == ")":
                dp = max(0, dp - 1)
            elif ch == "{":
                db += 1
            elif ch == "}":
                db = max(0, db - 1)
            if dp == 0 and db == 0:
                if expr.startswith("&&", i) or expr.startswith("||", i):
                    segs.append(cur); cur = ""; i += 2; continue
                if ch in ";；":
                    segs.append(cur); cur = ""; i += 1; continue
            cur += ch; i += 1
        segs.append(cur)
        return [x for x in segs if x.strip()]
    N118_SH_C = re.compile(r'''(?:^|[\s`"'“（(])(?:ba|z)?sh(?:\s+-[A-Za-z]+)*\s+-[A-Za-z]*c[A-Za-z]*\s+''')
    N118_EVAL = re.compile(r'''(?:^|[^A-Za-z0-9_.-])eval\s+''')
    def n118_read_quoted(s, pos):
        """从 pos 读一段引号载荷（双引号/单引号/ANSI-C $'...'/全角“…”），返回 (载荷, 起, 止)；未闭合或无引号回 None。"""
        n = len(s)
        if pos >= n:
            return None
        start = pos
        if s.startswith("$'", pos):
            kind = "$'"
            pos += 2
        elif s.startswith('$"', pos):
            kind = '$"'
            pos += 2
        elif s[pos] in "\"'“":
            kind = s[pos]
            pos += 1
        else:
            return None
        if kind == "'":
            j = s.find("'", pos)
            if j < 0:
                return None
            return s[pos:j], start, j + 1
        if kind == "“":
            j = s.find("”", pos)
            if j < 0:
                return None
            return s[pos:j], start, j + 1
        buf = []
        if kind == "$'":
            while pos < n:
                c = s[pos]
                if c == "\\" and pos + 1 < n:
                    nxt = s[pos + 1]
                    if nxt in ("'", "\\"):
                        buf.append(nxt)
                    else:
                        buf.append(c); buf.append(nxt)
                    pos += 2
                    continue
                if c == "'":
                    return "".join(buf), start, pos + 1
                buf.append(c); pos += 1
            return None
        # 双引号（含 $"..."）：反斜杠只转义 " \\ \$ \`，转义后把该字符本身放进载荷
        while pos < n:
            c = s[pos]
            if c == "\\" and pos + 1 < n:
                nxt = s[pos + 1]
                if nxt in ('"', "\\", "$", "`"):
                    buf.append(nxt)
                else:
                    buf.append(c); buf.append(nxt)
                pos += 2
                continue
            if c == '"':
                return "".join(buf), start, pos + 1
            buf.append(c); pos += 1
        return None
    N118_ENV = re.compile(r'''^(?:(?:[A-Za-z_][A-Za-z0-9_]*=(?:"[^"]*"|'[^']*'|\S+)|env|command|exec|time|nice|nohup)\s+)*''')
    # 子命令后面不能紧跟字母/数字/_/-：git diff-tree、git difftool 不是 diff，git status 后也不会接别的子命令
    N118_GIT = re.compile(r'''(?<![A-Za-z0-9_.-])(?:(?:/[^\s"'`]+/)?git(?:\s+(?:(?:-[Cc]|--git-dir|--work-tree)\s+\S+|-\S+))*|\$\(\s*command\s+-v\s+git\s*\)|`command\s+-v\s+git`|\$\{GIT:-git\}|\$GIT(?![A-Za-z0-9_]))\s+(status|diff)(?![A-Za-z0-9_-])(.*)''')
    # git diff 只有带有效的 --exit-code/--quiet 才会因「有差异」退非 0；其余任何写法（--name-only/--stat/--summary/--patch-with-stat、裸 diff）都恒退 0
    # 切词后顺序扫描到 `--` 为止（之后是 pathspec，不再认选项）；--no-exit-code/--no-quiet 按出现顺序取反
    def n118_diff_has_exit_flag(rest):
        if isinstance(rest, str):
            try:
                toks = shlex.split(rest)
            except ValueError:
                toks = rest.split()
        else:
            toks = list(rest)
        exit_code = False
        quiet = False
        for tok in toks:
            if tok == "--":
                break
            if tok == "--exit-code":
                exit_code = True
            elif tok == "--no-exit-code":
                exit_code = False
            elif tok == "--quiet":
                quiet = True
            elif tok == "--no-quiet":
                quiet = False
        return exit_code or quiet
    # exit 的实参：exit(...) 取括号里的，exit X 取紧挨的一个词；语句修饰式 exit if 0 的 exit 本身不带实参
    N118_EXIT_ARG = re.compile(r'''(?<![A-Za-z0-9_])exit(?:\s*\(((?:[^()]|\([^()]*\))*)\)|\s*([^\s();{}"']*))''')
    N118_EXIT_MODIFIER = re.compile(r'''^(?:if|unless|while|until|for|foreach|when)(?![A-Za-z0-9_])''')
    N118_FAIL_WORDS = re.compile(r'''(?<![A-Za-z0-9_])(?:die|throw|assert)(?![A-Za-z0-9_])''')
    # 同行先存变量再断言：整段就是一条 VAR="$(...)" / VAR=$(...)（可带 local/export/declare/readonly）
    N118_VAR_ASSIGN = re.compile(r'''^(?:(?:local|export|declare|readonly)\s+)?([A-Za-z_][A-Za-z0-9_]*)=("[^"]*\$\([^\n]*\)[^"]*"|\$\([^\n]*\))$''')
    N118_PY_GIT = re.compile(r'''([\[(])\s*\\?['"]?git\\?['"]?\s*,\s*\\?['"]?(status|diff)\\?['"]?''')
    N118_PY_LIST_SEP = re.compile(r'''[\\'",]+''')
    N118_PY_GIT_CLOSE = {"[": "]", "(": ")"}
    N118_GIT_TOKEN = re.compile(r'''(?<![A-Za-z0-9_.-])(?:(?:/[^\s"'`]+/)?git(?![A-Za-z0-9_.-])|\$\(\s*command\s+-v\s+git\s*\)|`command\s+-v\s+git`|\$\{GIT:-git\}|\$GIT(?![A-Za-z0-9_]))''')
    N118_GIT_CONFIG_ENV = re.compile(r'''(?<![A-Za-z0-9_])GIT_CONFIG(?:_[A-Za-z0-9_]+)?=''')
    def n118_git_args(tail):
        head = tail.split("|", 1)[0]
        try:
            return shlex.split(head)
        except ValueError:
            return head.split()
    def n118_git_parse(tail):
        toks = n118_git_args(tail)
        c_values, config_env, sub, i = [], False, "", 0
        while i < len(toks):
            t = toks[i]
            if t == "--":
                break
            if t == "-c":
                c_values.append(toks[i + 1] if i + 1 < len(toks) else "")
                i += 2
                continue
            if t.startswith("-c") and len(t) > 2:
                c_values.append(t[2:])
                i += 1
                continue
            if t == "--config-env":
                config_env = True
                i += 2
                continue
            if t.startswith("--config-env="):
                config_env = True
                i += 1
                continue
            if t in ("-C", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--attr-source"):
                i += 2
                continue
            if t.startswith("-"):
                i += 1
                continue
            sub = t
            i += 1
            break
        return sub, c_values, config_env, toks[i:]
    def n118_config_alias_write(sub, rest):
        if sub != "config":
            return False
        read_only = {"--get", "--get-all", "--get-regexp", "--get-urlmatch", "--list", "-l",
                     "--show-origin", "--show-scope", "--name-only", "--unset", "--unset-all",
                     "--remove-section", "--rename-section", "--edit"}
        takes_arg = {"--file", "-f", "--blob", "--type", "--default", "--comment"}
        positionals, i = [], 0
        while i < len(rest):
            t = rest[i]
            if t in takes_arg:
                i += 2
                continue
            if t.startswith(("--file=", "--blob=", "--type=", "--default=", "--comment=")):
                i += 1
                continue
            if t in read_only:
                return False
            if t.startswith("-"):
                i += 1
                continue
            positionals.append(t)
            i += 1
        if len(positionals) >= 3 and positionals[0] == "set":
            key = positionals[1]
        elif len(positionals) >= 2:
            key = positionals[0]
        else:
            return False
        return bool(re.match(r"^alias\.[A-Za-z0-9_.-]+$", key))
    def n118_lead(s):
        s = n118_outer_strip(s)
        for _ in range(10):
            old = s
            s = re.sub(r"^(?:跑|运行|执行)(?:\s+|[：:]\s*)", "", s).strip()
            s = n118_outer_strip(s)
            s = re.sub(r"^nice(?:\s+-n\s+\S+|\s+-\S+)?\s+", "", s)
            s = re.sub(r"^timeout(?:\s+-[A-Za-z]+)?\s+\S+\s+", "", s)
            s = N118_ENV.sub("", s).strip()
            s = re.sub(r"^/[^\s/]+(?:/[^\s/]+)*/", "", s)
            s = n118_outer_strip(s)
            if s == old:
                break
        return s
    def n118_assert_test(s):
        i = s.find("$(")
        prefix = s if i < 0 else s[:i]
        p = n118_lead(prefix)
        # if [ … ] / elif [ … ] / ! [ … ] / if ! test …：条件本身退非 0 才是真断言，if 只是把结果接到 then/else 上
        if re.match(r"^(?:(?:if|elif)\s+)?(?:!\s+)?(?:test|\[\[|\[)(?=\s|$)", p):
            return True
        # 算术断言 (( … ))：允许 if/elif/! 与散文前导，(( 后可紧跟空格或非空白；前缀里不得有裸 git 调用
        if re.match(r"^(?:(?:if|elif)\s+)?(?:!\s+)?\(\(", p) and not N118_GIT.search(p):
            return True
        return False
    def n118_var_assign(seg):
        """整段是一条把 $(…) 存进变量的赋值就回变量名，否则 None。"""
        m = N118_VAR_ASSIGN.match(seg)
        return m.group(1) if m else None
    def n118_asserts_var(var, seg):
        """这段是真断言，且断言的是 $var / ${var}（含 ${S:-}/${#S}/${!S} 等展开）；(( … )) 算术断言也认裸变量名。"""
        if not n118_has_real_assertion(seg):
            return False
        v = re.escape(var)
        if re.search(r"\$(?:%s(?![A-Za-z0-9_])|\{(?:#|!)?%s(?:[:#%%/?^,\[\s}+=-]|\}))" % (v, v), seg):
            return True
        return bool(re.match(r"^(?:(?:if|elif)\s+)?(?:!\s+)?\(\(", n118_lead(seg))) and bool(re.search(r"(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % v, seg))
    def n118_assert_python(s):
        p = n118_lead(s)
        if not re.match(r"^(?:python3?)(?=\s|$)", p):
            return False
        return bool(re.search(r"(?<![A-Za-z0-9_])(?:assert|raise)(?![A-Za-z0-9_])|sys\.exit|[^\s'\"]+\.py(?=\s|$|['\"])", p))
    def n118_pipe_stages(s):
        stages, cur, i, n, quote, closeq, dp = [], "", 0, len(s), "", "", 0
        while i < n:
            c = s[i]
            if quote:
                cur += c
                if quote != "'" and c == "\\" and i + 1 < n:
                    cur += s[i + 1]; i += 2; continue
                if c == closeq:
                    quote = ""; closeq = ""
                i += 1; continue
            if c in "\"'`":
                quote, closeq = c, c; cur += c; i += 1; continue
            if c == "“":
                quote, closeq = c, "”"; cur += c; i += 1; continue
            if c == "(":
                dp += 1
            elif c == ")":
                dp = max(0, dp - 1)
            if c == "|" and dp == 0 and not (i > 0 and s[i - 1] == "|") and not (i + 1 < n and s[i + 1] == "|"):
                stages.append(cur); cur = ""; i += 1; continue
            cur += c; i += 1
        stages.append(cur)
        return stages
    def n118_exit_nonzero(code):
        """exit 带了非 0 的实参才算显式非 0 退出：裸 exit、exit 0、exit(0)、exit()、语句修饰式 exit if 0 都退 0，不算。"""
        for m in N118_EXIT_ARG.finditer(code):
            arg = (m.group(1) if m.group(1) is not None else m.group(2)).strip()
            if not arg or arg == "0" or N118_EXIT_MODIFIER.match(arg):
                continue
            if arg.isdigit() and int(arg) == 0:
                continue
            return True
        return False
    def n118_pipe_last_asserts(last):
        """管道最后一个阶段只有明确断言才算真断言：匹配失败/显式非 0 退出/assert 才退非 0。"""
        p = n118_lead(last)
        if not p:
            return False
        parts = p.split(None, 1)
        verb = parts[0]
        rest = parts[1] if len(parts) > 1 else ""
        if verb in ("grep", "egrep", "fgrep", "rg", "cmp"):
            return True
        if verb == "jq":
            return bool(re.search(r'''(?:^|\s)(?:--exit-status|-[A-Za-z]*e[A-Za-z]*)(?=\s|$)''', rest))
        if verb in ("awk", "perl", "node", "ruby"):
            return bool(N118_FAIL_WORDS.search(rest)) or n118_exit_nonzero(rest)
        if verb in ("python", "python3"):
            return n118_assert_python(p)
        return False
    def n118_assert_pipe(s):
        stages = n118_pipe_stages(s)
        if len(stages) < 2:
            return False
        return n118_pipe_last_asserts(stages[-1])
    def n118_has_real_assertion(s):
        s = n118_outer_strip(s)
        return n118_assert_test(s) or n118_assert_python(s) or n118_assert_pipe(s)
    def n118_add(out, bare, seg):
        if not any(b == bare for b, _ in out):
            out.append((bare, seg))
    def n118_last_stage_start(s):
        """顶层管道最后一段在整段里的起点：git 调用落在它前面，退出码就被管道后面的命令吞掉了。"""
        start = 0
        for st in n118_pipe_stages(s)[:-1]:
            start += len(st) + 1
        return start
    def n118_scan_config_injection(seg, out):
        matches = list(N118_GIT_TOKEN.finditer(seg))
        if not matches:
            return
        has_env = bool(N118_GIT_CONFIG_ENV.search(seg))
        if has_env:
            n118_add(out, "git config", seg)
        for gm in matches:
            sub, c_values, config_env, rest = n118_git_parse(seg[gm.end():])
            if n118_config_alias_write(sub, rest):
                n118_add(out, "git config", seg)
                continue
            if c_values or config_env:
                exempt = (
                    not has_env and not config_env and bool(c_values)
                    and all(v == "core.quotepath=false" for v in c_values)
                    and sub != "status"
                    and (sub != "diff" or n118_diff_has_exit_flag(rest))
                )
                if not exempt:
                    n118_add(out, "git config", seg)
    def n118_scan_segment(seg):
        seg = n118_lex_normalize(seg)
        out = []
        last_at = n118_last_stage_start(seg)
        n118_scan_config_injection(seg, out)
        for m in N118_GIT.finditer(seg):
            sub, rest = m.group(1), m.group(2)
            if sub == "status":
                n118_add(out, "git status", seg)
            else:
                # 选项只认管道符之前的：管道后面别的命令的 --exit-code 不是 git diff 的；不在最后一段时带 --exit-code 也被吞
                opt_rest = rest.split("|", 1)[0]
                if m.start() < last_at or not n118_diff_has_exit_flag(opt_rest):
                    n118_add(out, "git diff", seg)
        # 段首 python/python3 的载荷里以列表/元组形式调 git（且段内无 assert/sys.exit/raise 才走到这里）：同样是无断言恒退 0。
        # 列表里的选项带引号和逗号（['git','diff','--name-only',...]、[\"git\", \"diff\", \"--name-only\", ...]），先把它们抹成空白再认选项。
        if re.match(r"^(?:python3?)(?=\s|$)", n118_lead(seg)):
            for lm in N118_PY_GIT.finditer(seg):
                sub = lm.group(2)
                if sub == "status":
                    n118_add(out, "git status", seg)
                else:
                    close = N118_PY_GIT_CLOSE[lm.group(1)]
                    end = seg.find(close, lm.end())
                    chunk = N118_PY_LIST_SEP.sub(" ", seg[lm.start(): end + 1 if end > 0 else len(seg)])
                    if not n118_diff_has_exit_flag(chunk):
                        n118_add(out, "git diff", seg)
        return out
    def n118_lex_normalize(s, varmap=None):
        """shell 词法归一化：还原引号拆词/空引号/空命令替换/反斜杠转义/变量间接/echo|printf 命令替换/参数缺省展开。"""
        if varmap is None:
            varmap = {}
        def _cmdsub_word(inner):
            inner = inner.strip()
            if not inner:
                return ""
            try:
                toks = shlex.split(inner)
            except ValueError:
                return None
            if not toks:
                return ""
            cmd = toks[0]
            if cmd == "echo":
                args = [t for t in toks[1:] if not re.fullmatch(r"-[neE]+", t)]
                if len(args) == 1 and re.fullmatch(r"[A-Za-z0-9_./-]+", args[0]):
                    return args[0]
                return None
            if cmd == "printf":
                args = toks[1:]
                if len(args) == 2 and re.fullmatch(r"%s(?:\\n)?", args[0]) and re.fullmatch(r"[A-Za-z0-9_./-]+", args[1]):
                    return args[1]
                return None
            return None
        def _sub(m):
            w = _cmdsub_word(m.group(1))
            return m.group(0) if w is None else w
        # 命令替换展开：$(echo/printf X)、空 $()、反引号 echo/printf、空 ``；command -v git 保留给 N118_GIT
        s = re.sub(r"\$\(([^)]*)\)", _sub, s)
        s = re.sub(r"`([^`]*)`", _sub, s)
        # 参数展开的缺省值：${GIT-git} / ${GIT:-git} / ${GIT:=git} / ${GIT=git}
        s = re.sub(r"\$\{[A-Za-z_][A-Za-z0-9_]*:?[-=]([A-Za-z0-9_./-]+)\}", r"\1", s)
        # 变量展开 $VAR / ${VAR} / ${VAR:-...} 等
        if varmap:
            for vname, vval in varmap.items():
                s = re.sub(r"\$\{" + re.escape(vname) + r"(?:[^}]*)\}", vval, s)
                s = re.sub(r"\$" + re.escape(vname) + r"(?![A-Za-z0-9_])", vval, s)
        # 反斜杠转义还原（引号内不动，避免破坏 bash -c 转义引号）
        buf = []
        quote = ""
        i = 0
        n = len(s)
        while i < n:
            c = s[i]
            if quote:
                buf.append(c)
                if c == "\\" and i + 1 < n:
                    buf.append(s[i + 1]); i += 2; continue
                if c == quote:
                    quote = ""
                i += 1
                continue
            if c in "\"'`“":
                quote = c if c != "“" else "”"
                buf.append(c); i += 1; continue
            if c == "\\" and i + 1 < n:
                buf.append(s[i + 1]); i += 2; continue
            buf.append(c); i += 1
        s = "".join(buf)
        # 空引号拆词（g''it / g""it）与引号拆词还原：g"i"t 与 "git"/'git' 还原为 git；不动 shell -c 的分隔引号
        s = re.sub(r"(?<=[A-Za-z0-9_])(?:''|\"\")(?=[A-Za-z0-9_])", "", s)
        for _ in range(5):
            old = s
            s = re.sub(r'(\w)["\'](\w)', r'\1\2', s)
            s = re.sub(r'(?<![A-Za-z0-9_])["\']([A-Za-z0-9_]+)["\'](?![A-Za-z0-9_])', r'\1', s)
            if s == old:
                break
        return s

    def n118_py_fold_str(node):
        """静态折叠 Python 字符串常量拼接（"g" + "it" → "git"），认不出回 None。"""
        if isinstance(node, ast.Constant) and isinstance(node.value, str):
            return node.value
        if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
            left = n118_py_fold_str(node.left)
            right = n118_py_fold_str(node.right)
            if left is not None and right is not None:
                return left + right
        return None

    def n118_python_git_scan(raw):
        """段首 python/python3 -c 载荷用 ast 折叠常量后识别无断言的 git status / 展示型 git diff。"""
        out = []
        if not re.match(r"^(?:python3?)(?=\s|$)", n118_lead(raw)):
            return out
        rx = re.compile(r"(?<![A-Za-z0-9_.-])(?:python3?)\s+(?:-[A-Za-z]+\s+)*-c\s+")
        for m in rx.finditer(raw):
            q = n118_read_quoted(raw, m.end())
            if q is not None:
                payload = q[0]
            else:
                j = m.end()
                while j < len(raw) and not raw[j].isspace():
                    j += 1
                payload = raw[m.end():j]
            if not payload.strip():
                continue
            # 载荷里有 assert/raise/sys.exit：放行（与 n118_assert_python 同口径）
            if re.search(r"(?<![A-Za-z0-9_])(?:assert|raise)(?![A-Za-z0-9_])|sys\.exit", payload):
                continue
            try:
                tree = ast.parse(payload)
            except (SyntaxError, ValueError):
                continue
            for node in ast.walk(tree):
                if not isinstance(node, (ast.List, ast.Tuple)):
                    continue
                vals = [n118_py_fold_str(e) for e in node.elts]
                if len(vals) < 2 or vals[0] is None or vals[1] is None:
                    continue
                if vals[0].rsplit("/", 1)[-1] != "git":
                    continue
                if vals[1] == "status":
                    out.append(("git status", payload))
                elif vals[1] == "diff":
                    if not n118_diff_has_exit_flag([v for v in vals[2:] if v is not None]):
                        out.append(("git diff", payload))
        return out

    def n118_find(expr, depth=0, varmap=None):
        if varmap is None:
            varmap = {}
        if depth > 6:
            return n118_scan_segment(n118_lex_normalize(expr, varmap))
        expr = n118_outer_strip(expr)
        segs = n118_split(expr)
        if not segs:
            return []
        out = []
        local_varmap = dict(varmap)
        for idx, seg in enumerate(segs):
            raw_seg = n118_outer_strip(seg)
            if not raw_seg:
                continue
            if n118_has_real_assertion(raw_seg):
                continue
            # 段首 python/python3 -c 在词法归一化破坏引号前先做 ast 常量折叠识别
            for bare, pseg in n118_python_git_scan(raw_seg):
                n118_add(out, bare, pseg)
            seg = n118_outer_strip(n118_lex_normalize(raw_seg, local_varmap))
            if not seg:
                continue
            # 跟踪同段/前序简单变量赋值 VAR=val / VAR="val" / VAR='val'
            massign = re.match(r"^(?:(?:local|export|declare|readonly)\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.+)$", seg.strip())
            if massign:
                vname = massign.group(1)
                vval = massign.group(2).strip().strip("\"'")
                if re.fullmatch(r"[A-Za-z0-9_./-]+", vval):
                    local_varmap[vname] = vval
            # 同行先存变量再断言：VAR="$(git status …)" 自己恒退 0，但同一层后面有断言 $VAR 的段，退出码由那段决定
            var = n118_var_assign(seg)
            if var and any(n118_asserts_var(var, later) for later in segs[idx + 1:]):
                continue
            cands = []
            for rx in (N118_SH_C, N118_EVAL):
                for m in rx.finditer(seg):
                    cands.append((m.start(), m.end()))
            cands.sort()
            spans, unclosed = [], False
            for ms, me in cands:
                if any(qs <= ms < qe for qs, qe in spans):
                    continue
                q = n118_read_quoted(seg, me)
                if q is None:
                    unclosed = True
                    break
                payload, qs, qe = q
                out.extend(n118_find(payload, depth + 1, local_varmap))
                spans.append((qs, qe))
            if unclosed:
                # 引号未闭合或没引号：不吞原段，回落整段扫描
                out.extend(n118_scan_segment(seg))
                continue
            if spans:
                pieces, last = [], 0
                for qs, qe in sorted(spans):
                    pieces.append(seg[last:qs])
                    pieces.append(" ")
                    last = qe
                pieces.append(seg[last:])
                rem = "".join(pieces)
                if rem.strip():
                    out.extend(n118_scan_segment(rem))
                continue
            out.extend(n118_scan_segment(seg))
        return out
    for line in crit_body.split("\n"):
        mc = CRITERION_RE.match(line)
        # [测试] 与 [接口] 都走 form check 机器核退出码（forms.py CHECK_KINDS），同口径扫；[界面]/[实机]/[人看] 是人看，不拦
        if not mc or mc.group(2) not in ("测试", "接口"):
            continue
        seen = set()
        for bare, seg in n118_find(mc.group(3)):
            key = (bare, seg.strip())
            if key in seen:
                continue
            seen.add(key)
            if bare == "git status":
                errs.append("判据里无断言的 `git status`（%s）：工作树有未提交改动时它仍恒退 0，`form check` 机械判 PASS 漏拦脏树；请改写为 test -z \"$(git status --short)\" 或用 python3 -c \"... assert ...\" 真断言" % seg.strip())
            elif bare == "git config":
                errs.append("判据里无断言的 git 配置注入（-c / --config-env / GIT_CONFIG* / git config alias.*）：请改写为真断言（如 test -z \"$(...)\" 或 python3 -c \"... assert ...\"）或去掉配置注入（仅豁免 -c core.quotepath=false）：%s" % seg.strip())
            else:
                errs.append("判据里无断言的 `git diff --name-only`/`--stat` 等不带 `--exit-code`/`--quiet`（或退出码被管道吞掉）的 `git diff`（%s → %s）：它恒退 0、不会拦越界文件；请改用能证明「仅限」的写法：python3 -c \"... assert set(files) <= {...}\" 或 [ \"$(git diff --name-only <sha>..HEAD | wc -l)\" = 1 ] && git diff --name-only <sha>..HEAD | grep -qx <路径>（单条管道 grep 断言只证含有，不证仅限）；只核有没有差异就加 --exit-code" % (seg.strip(), mc.group(4).strip()))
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
# 新26/新113：地盘动主桶而主桶余量不足 1000 B：只提醒不拦（额度在 scripts/selfcheck/text.sh、gates_hard.sh，超了那边会红）。算法和 text.sh 同一份数据。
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
    if left < 1000:
        warns.append("主桶文字（SKILL.md + references/ + assets/templates/）现在 %d / 38000 字节，只剩 %d B（不足 1000 B），这份任务书的地盘又动了它：先做零信息损失精简（先删后加），或把示例挪到 assets/examples/；别调额度，改完跑 --only gates_hard" % (total, max(0, left)))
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
# 新97：地盘点名自检节脚本（scripts/selfcheck/*.sh；分片表件 common.sh、partition.py 与 *_lib.sh 公共夹具不算）：只提醒不拦——
# 新节或扩写先实测耗时，再同步校准 common.sh 分片表估时；验收按估时留预算，估时偏低整节会超时、A1 白跑
sc_secs = []
for tok in territory_tokens():
    while tok.startswith("./"):
        tok = tok[2:]
    rest = tok[len("scripts/selfcheck/"):] if tok.startswith("scripts/selfcheck/") else ("" if tok == "scripts/selfcheck" else None)
    if rest is None or rest == "common.sh" or rest == "partition.py" or rest.endswith("_lib.sh") or ("/" in rest and "*" not in rest):
        continue
    if rest == "" or rest.endswith(".sh") or "*" in rest:
        if tok not in sc_secs:
            sc_secs.append(tok)
if sc_secs:
    warns.append("地盘点名了自检节脚本 %s：新增或扩写自检节先实测耗时，再同步校准 scripts/selfcheck/common.sh 分片表估时，免得验收 A1 按偏低估时留预算、整节跑到超时" % "、".join(sc_secs[:4]))
# 新97 分片表登记核对：地盘显式列了 scripts/selfcheck/<name>.sh（排除 common.sh、partition.py、*_lib.sh 公共夹具），
# 未在 common.sh 分片表登记（脚本已在工作树或地盘中）提醒同步登记并实测填估时；已登记但估时 <= 0 也提醒改正。
sc_reg = None
sc_est = {}
_common = os.path.join(root, "scripts", "selfcheck", "common.sh")
if os.path.isfile(_common):
    try:
        _pr = subprocess.run(["bash", "-c", '. "$1" >/dev/null 2>&1; sc_shards', "_", _common],
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5)
        if _pr.returncode == 0:
            sc_reg = set()
            for _line in _pr.stdout.splitlines():
                _cols = _line.split("\t")
                if len(_cols) < 2:
                    continue
                _est = int(_cols[2]) if len(_cols) > 2 and _cols[2].strip().isdigit() else 0
                for _raw in _cols[1].split():
                    _fn = _raw.lstrip("+")
                    if not _fn:
                        continue
                    if _fn.endswith(".sh"):
                        _fn = _fn[:-3]
                    sc_reg.add(_fn)
                    sc_est[_fn] = min(sc_est[_fn], _est) if _fn in sc_est else _est
    except (OSError, subprocess.SubprocessError, ValueError):
        sc_reg = None
if sc_reg is not None:
    for tok in territory_tokens():
        _t = tok
        while _t.startswith("./"):
            _t = _t[2:]
        if not _t.startswith("scripts/selfcheck/"):
            continue
        _name = _t[len("scripts/selfcheck/"):]
        if "/" in _name or "*" in _name or "?" in _name or "[" in _name or not _name.endswith(".sh"):
            continue
        if _name in ("common.sh", "partition.py") or _name.endswith("_lib.sh"):
            continue
        _stem = _name[:-3]
        if _stem not in sc_reg:
            warns.append("地盘点名的自检节脚本 scripts/selfcheck/%s 未在 scripts/selfcheck/common.sh 分片表登记：请同步登记该分片并实测耗时填估时（新97），免得 CI 漏跑这份自检" % _name)
        elif sc_est.get(_stem, 0) <= 0:
            warns.append("地盘点名的自检节脚本 scripts/selfcheck/%s 在 scripts/selfcheck/common.sh 分片表里估时 %s 秒（<= 0，非法）：请实测耗时后改成正整数估时（新97）" % (_name, sc_est.get(_stem, 0)))
# 改自检脚本地盘的回归提醒：当地盘列出 scripts/selfcheck/<节>.sh 且判据未通过 git diff 核查该文件是否真有新增用例时，只提醒不误杀
if sc_secs and "git diff" not in crit_body:
    warns.append("brief-check 提醒：地盘点名了自检节脚本 %s，判据里未见 git diff 核查该文件新增用例，防仅跑既有自检蒙混交卷" % "、".join(sc_secs[:4]))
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
# 新117：入队符号与缺省值核对（提醒不误杀）
# 符号存在核对：scripts/<rel>.py::<标识符>（含 Class.method）真实存在
sym_re = re.compile(r"scripts/([A-Za-z0-9_./-]+\.py)::([A-Za-z_][A-Za-z0-9_.]*)")
for m in sym_re.finditer(text + "\n" + crit_body):
    rel = "scripts/" + m.group(1)
    ident = m.group(2)
    full = os.path.join(root, *rel.split("/"))
    if not os.path.isfile(full) or _in_territory(rel):
        continue
    try:
        tree = ast.parse(open(full, encoding="utf-8", errors="replace").read())
    except (OSError, SyntaxError):
        continue
    parts = ident.split(".")
    found = False
    if len(parts) == 1:
        for node in tree.body:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)) and node.name == parts[0]:
                found = True; break
            if isinstance(node, ast.Assign):
                for t in node.targets:
                    if isinstance(t, ast.Name) and t.id == parts[0]:
                        found = True; break
            if found:
                break
    else:
        clsname, meth = parts[0], parts[1]
        for node in tree.body:
            if isinstance(node, ast.ClassDef) and node.name == clsname:
                for sub in node.body:
                    if isinstance(sub, (ast.FunctionDef, ast.AsyncFunctionDef)) and sub.name == meth:
                        found = True; break
                    if isinstance(sub, ast.Assign):
                        for t in sub.targets:
                            if isinstance(t, ast.Name) and t.id == meth:
                                found = True; break
                break
    if not found:
        warns.append("任务书引用的符号 scripts/%s::%s 在该文件中不存在" % (m.group(1), ident))
# 常量缺省值核对：同时认 默认/默认值/缺省/缺省值（可带 为/是/=/：），并按逗号/分号/句号/顿号/括号/换行拆子句，
# 只在常量名之后到下一个常量名/子句边界之前找数字（含“默认 X <名>”反向写法也只在本子句内），绝不跨常量串配。
const_specs = [
    ("scripts/pump.py", "CI_WAIT_S", "FAC_CI_WAIT_S"),
    ("scripts/pump_rework.py", "DEFAULT_AUTO_REWORK", "FAC_AUTO_REWORK"),
    ("scripts/flow.py", "DEFAULT_SPLIT_MAX_LINES", "FAC_SPLIT_MAX_LINES"),
    ("scripts/flow.py", "DEFAULT_SPLIT_MAX_SCOPES", "FAC_SPLIT_MAX_SCOPES"),
]
const_loaded = []   # (rel, cname, envname, real)
for rel, cname, envname in const_specs:
    full = os.path.join(root, *rel.split("/"))
    try:
        src = open(full, encoding="utf-8", errors="replace").read()
    except OSError:
        continue
    mval = re.search(r"(?m)^" + re.escape(cname) + r"\s*=\s*(?:int\(.*?\))?\s*([0-9]+)", src)
    if not mval:
        mval = re.search(r"(?m)^" + re.escape(cname) + r"\s*=\s*([0-9]+)", src)
    if not mval:
        continue
    const_loaded.append((rel, cname, envname, int(mval.group(1))))
all_const_names = []
for _rel, cname, envname, _real in const_loaded:
    for nm in (cname, envname):
        if nm not in all_const_names:
            all_const_names.append(nm)
const_name_re = re.compile(r"(?<![A-Za-z0-9_])(?:%s)(?![A-Za-z0-9_])" % "|".join(re.escape(n) for n in all_const_names)) if all_const_names else None
const_val_re = re.compile(r"(?:默认|缺省)(?:值)?\s*(?:为|是|=|：|:)?\s*([0-9]+)")
for rel, cname, envname, real in const_loaded:
    for name in (cname, envname):
        name_re = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(name) + r"(?![A-Za-z0-9_])")
        for line in text.splitlines():
            for clause in re.split(r"[，,；;。、（）()]", line):
                hits = list(name_re.finditer(clause))
                if not hits:
                    continue
                # 本子句里其他常量名的位置：截断窗口，绝不跨到下一个常量（同一常量的源码名/环境变量名不算别的常量）
                same_names = {cname, envname}
                other_pos = sorted(m.start() for m in const_name_re.finditer(clause) if m.group(0) not in same_names) if const_name_re else []
                for hm in hits:
                    next_other = [p for p in other_pos if p >= hm.end()]
                    seg_after = clause[hm.end(): next_other[0] if next_other else len(clause)]
                    mm = const_val_re.search(seg_after)
                    if mm and int(mm.group(1)) != real:
                        warns.append("%s 默认值写成 %s，但源码实值为 %d" % (name, mm.group(1), real))
                        continue
                    prev_other = [p for p in other_pos if p <= hm.start()]
                    seg_before = clause[prev_other[-1]: hm.start()] if prev_other else clause[:hm.start()]
                    mms = list(const_val_re.finditer(seg_before))
                    if mms and int(mms[-1].group(1)) != real:
                        warns.append("%s 默认值写成 %s，但源码实值为 %d" % (name, mms[-1].group(1), real))
# ux.py 子命令实证拦截：任务书正文/判据里出现 scripts/ui/ux.py <子命令> 或 fac ui ux <子命令>，
# 子命令不是 -h/--help、占位符 <...>、路径续写、中文散文或引号包裹时，按 shell 词法脱壳后必须是 ux.py 真实子命令集里的一员，否则硬拦退 2 并列出合法子命令。
# F1/F2/F3 边界：仅识别围栏外 0–3 空格缩进的 Markdown 标题，不做区按标题级别持续到同级或更高级标题；
# 围栏开闭按 CommonMark §4.5：反引号围栏的 info string 不得含反引号，闭围栏须同字符、不短于开围栏且后续仅空白；
# 非不做区行按 POSIX shell 语义无缝删除奇数个反斜杠 + 换行；调用前缀与子命令参数允许中英文引号/括号与反引号包裹，
# 子命令 token 在首个非 ASCII 字符或分隔括号标点处截断，再剥 ASCII 引号/反引号与不含路径特征的尾标点。
_ux_valid = set()
_ux_path = os.path.join(root, "scripts", "ui", "ux.py")
try:
    _ux_src = open(_ux_path, encoding="utf-8", errors="replace").read()
    for _m in re.finditer(r'add_parser\(\s*["\x27]([^"\x27]+)["\x27]', _ux_src):
        _ux_valid.add(_m.group(1))
except OSError:
    pass
if not _ux_valid:
    _ux_valid = {"check", "digest", "validate-trace", "init-trace", "schema"}
_ux_bad = []
_ux_sub_re = re.compile(r'''(?:["'`“”‘’]?scripts/ui/ux\.py["'`“”‘’]?|["'`“”‘’]?fac["'`“”‘’]?[ \t]+["'`“”‘’]?ui["'`“”‘’]?[ \t]+["'`“”‘’]?ux["'`“”‘’]?)[ \t]+([^\s]+)''')
_ux_head_re = re.compile(r"^ {0,3}(#{1,6})[ \t]+(.*)$")
_ux_fence_open_re = re.compile(r"^ {0,3}(`{3,}|~{3,})(.*)$")
_ux_fence_close_re = re.compile(r"^ {0,3}(`{3,}|~{3,})[ \t]*$")
_ux_field_re = re.compile(r"^\s*(?:地盘|工作树|依赖)\s*[：:]")
_ux_ascii_re = re.compile(r"^[A-Za-z][A-Za-z0-9_\\-]*$")
_ux_path_re = re.compile(r"\.[A-Za-z0-9_-]")
def _ux_pathlike(_tok):
    return "/" in _tok or bool(_ux_path_re.search(_tok))
def _ux_strip_tail(_tok):
    _m = re.match(r"^(.+?)([.,;:/!?]+)$", _tok)
    if _m and not _ux_pathlike(_m.group(1)):
        return _m.group(1)
    return _tok
def _ux_unquote(_tok):
    out = []
    i, n = 0, len(_tok)
    quote = ""
    while i < n:
        ch = _tok[i]
        if quote == "'":
            if ch == "'":
                quote = ""
            else:
                out.append(ch)
            i += 1
            continue
        if quote == '"':
            if ch == '"':
                quote = ""
                i += 1
                continue
            if ch == "\\" and i + 1 < n:
                nxt = _tok[i + 1]
                if nxt in ('"', "\\", "$", "`"):
                    out.append(nxt)
                else:
                    out.append(ch)
                    out.append(nxt)
                i += 2
                continue
            out.append(ch)
            i += 1
            continue
        if quote == "`":
            if ch == "`":
                quote = ""
            else:
                out.append(ch)
            i += 1
            continue
        if ch in ("'", '"', "`"):
            quote = ch
        elif ch == "\\" and i + 1 < n:
            out.append(_tok[i + 1])
            i += 2
            continue
        else:
            out.append(ch)
        i += 1
    return "".join(out)
def _ux_dequote(_tok):
    _tok = _tok.lstrip("“”‘’【「『《（([{")
    _tok = re.split(r"[^\x20-\x7e]|[,;()\[\]{}]", _tok, maxsplit=1)[0]
    _tok = _ux_unquote(_tok)
    return _ux_strip_tail(_tok)
_ux_skip_level = 0
_ux_fence = None   # (围栏字符, 长度)；闭合需同字符且长度 >= 开围栏
_ux_lines = text.splitlines()
_ux_i = 0
while _ux_i < len(_ux_lines):
    _line = _ux_lines[_ux_i]
    _ux_i += 1
    if _ux_fence is None:
        _open_m = _ux_fence_open_re.match(_line)
        if _open_m:
            _marker = _open_m.group(1)
            if _marker[0] != "`" or "`" not in _open_m.group(2):
                _ux_fence = (_marker[0], len(_marker))
                continue
    else:
        _close_m = _ux_fence_close_re.match(_line)
        if _close_m:
            _marker = _close_m.group(1)
            if _marker[0] == _ux_fence[0] and len(_marker) >= _ux_fence[1]:
                _ux_fence = None
                continue
    _in_fence = _ux_fence is not None
    if not _in_fence:
        _head_m = _ux_head_re.match(_line)
        if _head_m:
            _lvl = len(_head_m.group(1))
            _htext = _head_m.group(2)
            if _htext.startswith("不做"):
                _ux_skip_level = _lvl
                continue
            if _ux_skip_level and _lvl <= _ux_skip_level:
                _ux_skip_level = 0
            continue
    if _ux_skip_level:
        continue
    if _ux_field_re.match(_line):
        continue
    _logical = _line
    while True:
        _nbs = len(_logical) - len(_logical.rstrip("\\"))
        if _nbs % 2 != 1 or _ux_i >= len(_ux_lines):
            break
        _nxt = _ux_lines[_ux_i]
        if _ux_fence_open_re.match(_nxt) or _ux_field_re.match(_nxt):
            break
        if not _in_fence and _ux_head_re.match(_nxt):
            break
        _logical = _logical[:-1] + _nxt
        _ux_i += 1
    for _m in _ux_sub_re.finditer(_logical):
        _sub = _ux_dequote(_m.group(1))
        if not _sub or _sub.startswith("-") or _sub.startswith("<"):
            continue
        if _ux_pathlike(_sub) or not _ux_ascii_re.match(_sub):
            continue
        if _sub not in _ux_valid and _sub not in _ux_bad:
            _ux_bad.append(_sub)
if _ux_bad:
    errs.append("任务书里写了不存在的 scripts/ui/ux.py 子命令 %s：合法子命令为 %s" % ("、".join(_ux_bad), "、".join(sorted(_ux_valid))))

for w in warns:
    print("brief-check 提醒：" + w, file=sys.stderr)
if errs:
    for e in errs:
        print("brief-check: " + e)
    sys.exit(2)
PY
