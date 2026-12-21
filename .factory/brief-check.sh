#!/usr/bin/env bash
# agent-factory 项目入队硬检查（.factory/brief-check.sh）
# 拦截本仓历史高频返工项：判据缺箭头、判据依赖“作者报告”、判据用远端无分支的 origin/<branch> 两点 diff、改主桶文稿未写 gates_hard 复验、
# 判据里 --only 引用了不存在的自检节名（新35）；判据节别名、→ 两侧空格容错与空判据拦截与 scripts/forms.py 同口径（新18/41/45）。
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
errs = []

# 解析头部 地盘：
territory = ""
for line in text.splitlines():
    s = line.strip()
    if not s:
        break
    if s.startswith("地盘：") or s.startswith("地盘:"):
        territory = s.split("：", 1)[-1] if "：" in s else s.split(":", 1)[-1]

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
if crit_body:
    if "作者报告" in crit_body:
        errs.append("判据中不得以「作者报告」为验收入口：请改成直接跑命令或查代码/证据")
    if re.search(r"git\s+diff\s+origin/[A-Za-z0-9._/-]+(?!\.\.)", crit_body):
        errs.append("判据中避免写 `git diff origin/<分支>`（远程裸仓常无该追踪分支）；请改写 `<起点提交>..HEAD` 或 `git log`")
    if re.search(r"(?:^|\s)(?:SKILL\.md|references/|assets/templates/)", territory):
        if "gates_hard" not in crit_body and "gates_hard" not in text:
            errs.append("地盘触及主桶文字（SKILL.md / references/ / assets/templates/）：请在判据里明确跑 `--only gates_hard` 核对 38,000 字节预算")
    # 新35：判据里 selfcheck --only <节名/编号> 必须是真实分片表里的节（作者活与返工活都走这里）
    root = sys.argv[2]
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
        sections.append({"id": rid, "stem": stem, "name": name})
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
    # 新56：判据里显式引用的本仓 scripts/、.agents/skills/、references/ 具体文件路径必须真实存在
    # （不限扩展名，无扩展名脚本也查；./ 前缀规范化后同查；目录、通配符/花括号路径跳过）；
    # 作者活本轮要新建的文件可以用 地盘： 声明豁免（支持目录前缀与 fnmatch 通配，含 /*、/**）。
    # 只认裸仓内相对路径；_tmp/、/tmp/ 等示例里的同形路径因前面带 / 不匹配。查不出时按拦截类缺省算拦。
    path_re = re.compile(r"(?<![A-Za-z0-9_./-])((?:\./)?(?:scripts|\.agents/skills|references)/[A-Za-z0-9_./*?\[\]-]+)")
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
    for match in path_re.finditer(crit_body):
        raw = match.group(1)
        if any(c in raw for c in "*?["):
            continue
        end = match.end()
        if end < len(crit_body) and crit_body[end] in "*?[{":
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
        errs.append("判据引用的仓库路径不存在：{}；改成真实存在的路径。作者活若本轮要新建它，必须把该文件或所在目录写进 地盘：".format(
            "、".join(missing_paths)))

if errs:
    for e in errs:
        print("brief-check: " + e)
    sys.exit(2)
PY
