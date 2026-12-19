#!/usr/bin/env bash
# agent-factory 项目入队硬检查（.factory/brief-check.sh）
# 拦截本仓历史高频返工项：判据缺箭头、判据依赖“作者报告”、判据用远端无分支的 origin/<branch> 两点 diff、改主桶文稿未写 gates_hard 复验、
# 判据里 --only 引用了不存在的自检节名（新35）。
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
import difflib, os, re, subprocess, sys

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

# 切出 ## 判据 节（同时认带括号/说明后缀的模板标题，如 ## 判据（逐条编号；验法：...））
m = re.search(r"(?m)^#{1,4}\s*判据(?:$|[（(\s：:])[^\n]*$", text)
crit_body = ""
if m:
    rest = text[m.end():]
    m2 = re.search(r"(?m)^#{1,4}\s+", rest)
    crit_body = rest[:m2.start()] if m2 else rest

VALID_KINDS = {"测试", "接口", "界面", "实机", "人看"}
if crit_body:
    for ln in crit_body.splitlines():
        s = ln.strip()
        if re.match(r"^-\s*A\d+\b", s):
            if "→" not in s and "->" not in s:
                errs.append("判据行缺少「→」分隔（测试命令 → 期望结果）：{}".format(s[:90]))
            elif "→" in s and " → " not in s:
                errs.append("判据行「→」两侧须留空格（写成 ` → `，与 forms.py 同口径）：{}".format(s[:90]))
            km = re.search(r"\[([^\]]+)\]", s)
            if km and km.group(1) not in VALID_KINDS:
                errs.append("判据验法 [{}] 不在五类（测试/接口/界面/实机/人看）内，请改成 [测试] 等：{}".format(km.group(1), s[:90]))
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

if errs:
    for e in errs:
        print("brief-check: " + e)
    sys.exit(2)
PY
