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
        all_stems = sorted(sec["stem"] for sec in sections)
        for mm in re.finditer(r"selfcheck(?:\.sh)?\s+--only(?:\s+|=)([A-Za-z0-9_,-]+)", crit_body):
            for tok in [x.strip() for x in mm.group(1).split(",") if x.strip()]:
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
                close = difflib.get_close_matches(tok, all_stems, n=4, cutoff=0.3)
                sug = []
                for x in pref + close:
                    if x not in sug:
                        sug.append(x)
                errs.append("判据里 `selfcheck --only {}` 不在真实自检节表里（--only 只能写编号、节文件名或节名）；相近的合法节名：{}".format(
                    tok, "、".join(sug[:5]) if sug else "（运行 ./fac selfcheck --list 看全部）"))

if errs:
    for e in errs:
        print("brief-check: " + e)
    sys.exit(2)
PY
