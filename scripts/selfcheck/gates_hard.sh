echo "== 硬拦（沙箱禁用命令、任务书材料与判据、软链接、报告格式）"
legacy_start_ready

# 1. 沙箱禁用命令统一硬拦：直接调 git-guard.sh 和 engine-lib 生成的 shim 都拦；等价丢弃写法（checkout ./HEAD 文件、restore、clean -fd、switch 强制切换）也拦；放行的原样转给真命令
#    reset --hard、checkout/switch 强制切换连 git 认的缩写（--h…、--f…、--di…）和带 f 的短参数组合（-qf、-fq）一起拦；建分支的选项后面带 f 的分支名不误拦
#    （照真 git checkout/switch -h：短参数组合里只有 checkout 的 -b/-B、switch 的 -c/-C 后面跟分支名，别的字母一路查到底，-lf、-tf 里的 f 也是 --force）
#    （对着真 git 的行为见第 9 条：拦下时改动真没被丢）
printf '#!/bin/sh\nexit 9\n' > "$T/fake-real"; chmod +x "$T/fake-real"
gbad=""
for cmdline in "git push" "git stash" "git stash list" "git reset --hard" "git reset --hard HEAD" "git reset --h" "git reset --ha" "git reset --har" "git checkout -- a" "git checkout ." "git checkout HEAD a" "git checkout -f main" "git checkout --f main" "git checkout --fo main" "git checkout --for main" "git checkout --forc main" "git checkout -qf main" "git checkout -fq main" "git checkout -mf main" "git checkout -fo main" "git checkout -lf main" "git checkout -qlf main" "git checkout -tf main" "git checkout -qtf main" "git checkout -tqf main" "git switch -tf main" "git switch -qtf main" "git switch -f main" "git switch --force main" "git switch --discard-changes main" "git switch -fc newbranch" "git switch -fq main" "git switch -qf main" "git switch -df main" "git switch --f main" "git switch --fo main" "git switch --for main" "git switch --forc main" "git switch --di main" "git restore ." "git restore a" "git restore --staged --worktree a" "git clean -fd" "git clean -f -d" "git worktree prune" "git worktree repair" "pkill nope" "killall nope"; do
  set -- $cmdline; o="$(bash "$H/scripts/engines/git-guard.sh" --real "$T/fake-real" "$@" 2>&1)"; r=$?
  [ "$r" = 2 ] && has "$o" '沙箱禁止此命令' || gbad="$gbad [$cmdline:rc=$r:$o]"
done
for cmdline in "git status --short" "git checkout -b newbranch" "git checkout -b fix-f" "git checkout -B fix-f" "git checkout -bfix-f" "git checkout -qbfoo" "git checkout -bqfoo" "git checkout -q -b fix-f" "git checkout -qbl3f" "git checkout --orphan fix-f" "git checkout --orphan=fix-f" "git checkout -qb feat-f" "git checkout -lb feat-l" "git checkout main" "git switch main" "git switch -c newbranch" "git switch -c feat-f" "git switch -qcfeat-f" "git switch -qc feat-sf" "git switch -cfeature-x" "git switch -cf" "git switch --detach" "git restore --staged a" "git clean -n" "git reset --soft HEAD~1"; do
  set -- $cmdline; o="$(bash "$H/scripts/engines/git-guard.sh" --real "$T/fake-real" "$@" 2>&1)"; r=$?
  [ "$r" = 9 ] && ! has "$o" '沙箱禁止此命令' || gbad="$gbad [放行 $cmdline:rc=$r:$o]"
done
bash "$H/scripts/engines/git-guard.sh" git status --short >/dev/null 2>&1; gr=$?
FACENG_LIBDIR="$H/scripts/engines"; . "$H/scripts/engines/engine-lib.sh"
mkdir -p "$T/shimout"; faceng_git_shim "$T/shimout" || gbad="$gbad [shim]"
o="$(PATH="$FACENG_SHIM:$PATH" git push 2>&1)"; r=$?; [ "$r" != 0 ] && has "$o" '沙箱禁止此命令' || gbad="$gbad [shim git push rc=$r]"
o="$(PATH="$FACENG_SHIM:$PATH" pkill x 2>&1)"; r=$?; [ "$r" != 0 ] && has "$o" '沙箱禁止此命令' || gbad="$gbad [shim pkill rc=$r]"
o="$(PATH="$FACENG_SHIM:$PATH" git restore . 2>&1)"; r=$?; [ "$r" != 0 ] && has "$o" '沙箱禁止此命令' || gbad="$gbad [shim git restore rc=$r]"
PATH="$FACENG_SHIM:$PATH" git status --short >/dev/null 2>&1; sr=$?
[ -z "$gbad" ] && [ "$gr" = 0 ] && [ "$sr" = 0 ]; r=$?
ok "沙箱禁用命令硬拦：git push/stash、reset --hard（连缩写 --h/--ha/--har）、checkout --/./HEAD 文件、checkout 和 switch 的 -f/--force/--discard-changes（连缩写和带 f 的短参数组合）、restore/clean -fd/worktree prune|repair、pkill、killall 都非零退出并说替代做法，建分支的选项后面带 f 的分支名和别的 git 命令照常放行 $gbad" $r
hd="$(cat "$H/assets/templates/header.md")"
has "$hd" 'git push' && has "$hd" 'git stash' && has "$hd" 'git reset --hard' && has "$hd" 'git checkout --' && has "$hd" 'pkill/killall'; r=$?
ok "常设规则头点名禁用命令（没挂包装 shim 的工人也看得到）" $r

# 2. 任务书：作者正文引用本地分支或 _ref/ 缺对应“材料：”行就拦；_ref/ 没提交进 HEAD 也拦（写 场所：本机 放行）；写对了放行
mb="$T/ghmat"; mkdir -p "$mb"
pp="$(python3 - "$H" "$mb" <<'PYGH'
import os, sys, subprocess
H, d = sys.argv[1:3]
sys.path.insert(0, os.path.join(H, "scripts")); import pump
repo = os.path.join(d, "repo"); os.makedirs(os.path.join(repo, "_ref"))
def git(*a):
    return subprocess.run(["git", "-C", repo] + list(a), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
git("init", "-q"); git("config", "user.name", "t"); git("config", "user.email", "t@example.invalid")
open(os.path.join(repo, "README"), "w").write("x\n")
open(os.path.join(repo, "_ref", "kept.txt"), "w").write("kept\n")
open(os.path.join(repo, "_ref", "one.txt"), "w").write("one\n")
open(os.path.join(repo, "_ref", "two.txt"), "w").write("two\n")
git("add", "-A"); git("commit", "-qm", "init")
git("update-ref", "refs/remotes/origin/main", git("rev-parse", "HEAD").stdout.strip())
wtc = os.path.join(repo, "_tmp", "wt-wtcase"); os.makedirs(os.path.join(repo, "_tmp"), exist_ok=True)
git("worktree", "add", "-q", "-b", "wtcase", wtc)
open(os.path.join(wtc, "_ref", "inwt.txt"), "w").write("inwt\n")
subprocess.run(["git", "-C", wtc, "add", "-A"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
subprocess.run(["git", "-C", wtc, "commit", "-qm", "wtref"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
p = os.path.join(repo, "brief.md")
def errs(t):
    open(p, "w", encoding="utf-8").write(t); return pump.parse_brief(p)["errors"]
H0 = "角色：作者\n资源：cpu=1 mem=1\n"
a = errs(H0 + "# x\n用 git archive origin/main 和 git show HEAD:README 看\n")
b = errs(H0 + "# x\n用 git archive origin/main 和 git show HEAD:README 看\n材料：origin/main HEAD\n")
c = errs(H0 + "# x\n参考 _ref/other.txt\n")
e = errs(H0 + "# x\n参考 _ref/kept.txt\n材料：_ref/kept.txt\n")
open(os.path.join(repo, "_ref", "new.txt"), "w").write("new\n")
f = errs(H0 + "# x\n参考 _ref/new.txt\n材料：_ref/new.txt\n")
g = errs(H0 + "场所：本机\n# x\n参考 _ref/new.txt\n材料：_ref/new.txt\n")
h = errs(H0 + "工作树：_tmp/wt-wtcase\n材料：_ref/inwt.txt\n# x\n参考 _ref/inwt.txt\n")
j = errs(H0 + "# x\n参考 _ref/one.txt\n材料：_ref/two.txt\n")
k = errs(H0 + "# x\n参考 _ref/one.txt\n材料：_ref/\n")
i = errs(H0 + "场所：local\n# x\n参考 _ref/new.txt\n材料：_ref/new.txt\n")
l = errs(H0 + "# x\n用 git archive -o out.tar origin/main 看\n")
m = errs(H0 + "# x\n用 git archive --output out.tar origin/main 看\n")
n = errs(H0 + "# x\n用 git archive -o out.tar origin/main 看\n材料：origin/main\n")
print("a=%d b=%d c=%d e=%d f=%d g=%d h=%d j=%d k=%d i=%d l=%d m=%d n=%d" % (len(a), len(b), len(c), len(e), len(f), len(g), len(h), len(j), len(k), len(i), len(l), len(m), len(n)))
print("A=" + "|".join(a)); print("C=" + "|".join(c)); print("F=" + "|".join(f)); print("G=" + "|".join(g)); print("H=" + "|".join(h)); print("J=" + "|".join(j)); print("K=" + "|".join(k)); print("I=" + "|".join(i)); print("L=" + "|".join(l)); print("M=" + "|".join(m)); print("N=" + "|".join(n))
PYGH
)"
has "$pp" 'a=2 b=0 c=1 e=0 f=1 g=0 h=0 j=1 k=0 i=0 l=1 m=1 n=0' && has "$pp" 'A=' && has "$pp" '材料：origin/main' && has "$pp" 'C=' && has "$pp" '材料：_ref/other.txt' && has "$pp" 'F=' && has "$pp" '_ref/new.txt' && has "$pp" '还没提交进工作树' && has "$pp" '缺对应 材料：_ref/one.txt' && has "$pp" 'L=' && has "$pp" 'git archive origin/main' && [ "$(printf '%s\n' "$pp" | grep -cE '^(G|I)=')" = 2 ]; r=$?
ok "任务书正文引用本地分支或 _ref/ 缺对应“材料：”行被拦下并点名缺哪条（材料写了别的 _ref/ 文件不算覆盖，写目录 _ref/ 才算；git archive -o/--output 仍认后面的分支）；_ref/ 没提交进（任务书点名工作树的）HEAD 也拦并点名，写 场所：本机 或 场所：local 放行 $pp" $r
# fac add 也走同一处：缺材料行任务书不进队列（退出 2）
mkdir -p "$T/r/_tmp/factory/ghadd"; printf '角色：作者\n资源：cpu=1 mem=1\n地盘：gh/mat/**\n预估：10 分 50 行\n# x\n用 git archive origin/main 看\n' > "$T/r/_tmp/factory/ghadd/brief.md"
o="$(cd "$T/r" && bash "$F" add ghadd 2>&1)"; r=$?
[ "$r" = 2 ] && has "$o" '材料：origin/main' && [ ! -e "$T/r/.factory/queue/ghadd/brief.md" ]; a=$?
ok "fac add 拦住正文引用本地分支却缺“材料：”的任务书，不进队列并点名缺哪行（rc=${r}）" $a
rm -rf "$T/r/_tmp/factory/ghadd" "$T/r/.factory/queue/ghadd"
# 只引未提交 _ref/（写了材料行、没提交、没写场所）：fac add 退出 2 并点名；改成 场所：本机 放行
mkdir -p "$T/r/_tmp/factory/ghref" "$T/r/_ref"; printf 'uncommitted\n' > "$T/r/_ref/only.txt"
printf '角色：作者\n资源：cpu=1 mem=1\n地盘：gh/ref/**\n预估：10 分 50 行\n材料：_ref/only.txt\n\n# x\n参考 _ref/only.txt 的内容\n' > "$T/r/_tmp/factory/ghref/brief.md"
o="$(cd "$T/r" && bash "$F" add ghref 2>&1)"; r=$?
[ "$r" = 2 ] && has "$o" '_ref/only.txt' && has "$o" '还没提交进工作树' && has "$o" '场所：本机' && [ ! -e "$T/r/.factory/queue/ghref/brief.md" ]; a=$?
ok "fac add 拦住只引未提交 _ref/ 的作者任务书（rc=${r}），不进队列并点名 _ref/only.txt 和改法" $a
printf '角色：作者\n资源：cpu=1 mem=1\n地盘：gh/ref/**\n预估：10 分 50 行\n场所：本机\n材料：_ref/only.txt\n\n# x\n参考 _ref/only.txt 的内容\n' > "$T/r/_tmp/factory/ghref/brief.md"
o="$(cd "$T/r" && bash "$F" add ghref 2>&1)"; r=$?
[ "$r" = 0 ] && [ -e "$T/r/.factory/queue/ghref/brief.md" ]; a=$?
ok "只引未提交 _ref/ 但写了 场所：本机：fac add 放行（rc=${r}），不误拦本机派" $a
rm -rf "$T/r/.factory/queue/ghref"
printf '角色：作者\n资源：cpu=1 mem=1\n地盘：gh/ref/**\n预估：10 分 50 行\n场所：local\n材料：_ref/only.txt\n\n# x\n参考 _ref/only.txt 的内容\n' > "$T/r/_tmp/factory/ghref/brief.md"
o="$(cd "$T/r" && bash "$F" add ghref 2>&1)"; r=$?
[ "$r" = 0 ] && [ -e "$T/r/.factory/queue/ghref/brief.md" ]; a=$?
ok "只引未提交 _ref/ 但写了 场所：local：fac add 放行（rc=${r}），local 按本机派算" $a
rm -rf "$T/r/_tmp/factory/ghref" "$T/r/.factory/queue/ghref" "$T/r/_ref"

# 3. 作者任务书 判据节 只有空话拦下（覆盖 10+ 常见变体、完成/验收判据标题、带斜杠的“通过/正常”）；具体命令/箭头/数字/引号/路径放行；旧简短任务书不误伤
cpv="$(python3 - "$H" "$mb" <<'PYGC'
import os, sys
H, d = sys.argv[1:3]
sys.path.insert(0, os.path.join(H, "scripts")); import pump
p = os.path.join(d, "brief.md")
def errs(t):
    open(p, "w", encoding="utf-8").write(t); return pump.parse_brief(p)["errors"]
bad_cases = [
    ("## 判据", "- 验证通过\n- 功能正常\n- 无报错"),
    ("## 判据", "- 没有报错"),
    ("## 判据", "- 没有问题"),
    ("## 判据", "- 无异常"),
    ("## 判据", "- 测试都过"),
    ("## 判据", "- 全部用例通过"),
    ("## 判据", "- 跑通了"),
    ("## 判据", "- 自检全过"),
    ("## 判据", "- 通过/正常"),
    ("## 判据", "- 功能可以"),
    ("## 判据", "- 一切都可以"),
    ("## 判据", "- 程序应该是好的"),
    ("## 判据", "- 一切都好"),
    ("## 判据", "- 验证"),
    ("## 判据", "- 测试"),
    ("## 完成判据", "- 一切正常可用"),
    ("## 验收判据", "- 功能跑通没毛病"),
    ("## 判据（逐条编号；验法：测试/人看）", "- 验证通过"),
]
bad_miss = [f"{h}:{b}" for h, b in bad_cases if not errs(f"角色：作者\n资源：cpu=1 mem=1\n# x\n{h}\n{b}\n")]
good_cases = [
    "## 判据\n- A1 [测试] `pytest -q` → 退出 0\n",
    "## 完成判据\n### A 组\n- `pytest -q` → 退出 0\n",
    "## 验收判据\n### B 组\n- 终端打印“已放行”\n",
    "## 完成判据\n- 启动接口返回 200\n",
    "## 判据\n- scripts/selfcheck/gates_hard.sh 全过\n",
    "## 判据\n- 上传过程不卡顿\n",
    "## 判据\n- 日志里过滤掉口令\n",
    "## 判据\n- 问题列表按严重度排序\n",
    "## 不写判据\n- 验证通过\n",
    "## 无判据\n- 测试\n",
    "## 判据\n- 一\n- 二\n",
    "## 判据（逐条编号；验法：测试/人看）\n- `pytest -q` → 退出 0\n",
]
good_hit = [g.strip() for g in good_cases if errs("角色：作者\n资源：cpu=1 mem=1\n# x\n" + g)]
a = errs("角色：作者\n资源：cpu=1 mem=1\n# x\n## 判据\n- 验证通过\n- 功能正常\n- 无报错\n")
c = errs("角色：作者\n资源：cpu=1 mem=1\n# x\n")
print("a=%d miss=%d hit=%d c=%d" % (len(a), len(bad_miss), len(good_hit), len(c)))
if bad_miss: print("MISS=" + "|".join(bad_miss))
if good_hit: print("HIT=" + "|".join(good_hit))
print("A=" + "|".join(a))
PYGC
)"
has "$cpv" 'a=1 miss=0 hit=0 c=0' && has "$cpv" '只有空话' && has "$cpv" '没有具体命令'; r=$?
ok "任务书 判据节（含完成/验收判据）拦住 11 种常见空话和“通过/正常”，具体命令/数字/引号/路径和旧简短任务书放行 $cpv" $r

# 4. 引擎行只写名字没理由：fac add 打醒目警告，明说点名未生效、工厂自动选人、让补理由
mkdir -p "$T/r/_tmp/factory/ghwarn"; printf '角色：调研\n引擎：pi\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n# 查\n' > "$T/r/_tmp/factory/ghwarn/brief.md"
o="$(cd "$T/r" && bash "$F" add ghwarn 2>&1)"; r=$?
has "$o" '警告' && has "$o" '任务书写了 pi 没写理由' && has "$o" '点名未生效' && has "$o" '工厂将自动选人' && has "$o" '补上理由' && [ "$r" = 0 ]; a=$?
ok "引擎行只写名字没理由：fac add 打印醒目警告，说清点名未生效、工厂自动选人、提示补理由 $o" $a
rm -rf "$T/r/_tmp/factory/ghwarn" "$T/r/.factory/queue/ghwarn" "$T/r/.factory/pump"

# 5. verify-check.sh：仓库根下 .claude/skills 指向 .agents/skills 的软链接必须是相对路径
VR="$T/vroot"; rm -rf "$VR"; mkdir -p "$VR/.agents/skills" "$VR/features"; cp -r "$T/r/.agents/skills/verify-x" "$VR/.agents/skills/"
mkdir -p "$VR/.claude"; ln -s "$VR/.agents/skills" "$VR/.claude/skills"
o="$(bash "$H/scripts/verify-check.sh" "$VR/.agents/skills/verify-x" 2>&1)"; r=$?
has "$o" '绝对路径' && has "$o" '相对路径' && [ "$r" != 0 ]; a=$?
rm -f "$VR/.claude/skills"; ln -s ../.agents/skills "$VR/.claude/skills"
bash "$H/scripts/verify-check.sh" "$VR/.agents/skills/verify-x" >/dev/null 2>&1; b=$?
rm -f "$VR/.claude/skills"; mkdir -p "$VR/.claude/skills"; ln -s "$VR/.agents/skills/verify-x" "$VR/.claude/skills/verify-x"
o2="$(bash "$H/scripts/verify-check.sh" "$VR/.agents/skills/verify-x" 2>&1)"; c=$?
has "$o2" '绝对路径' && [ "$c" != 0 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
rm -rf "$VR"
ok "verify-check.sh 拦住指向 .agents/skills 的绝对路径软链接、放行相对软链接（.claude/skills 和它下面的 verify-* 都查）" $r

# 6. round_result：审查报告缺独立末行结论时给可执行的格式错误说明（说缺什么、该怎么写）
FMT="$T/r/_tmp/factory/ghfmt"; mkdir -p "$FMT/out-enga"; printf 'r1-ghfmt\n' > "$FMT/round"; printf 'r1-ghfmt\n' > "$FMT/out-enga/round"; printf '0\n' > "$FMT/out-enga/rc"
printf '看了全部\n没写结论行\n' > "$FMT/out-enga/stdout.txt"
o="$(cd "$T/r" && bash "$F" result ghfmt 2>&1)"; r=$?
has "$o" '报告格式不对' && has "$o" '缺少' && has "$o" '最后一行' && has "$o" '结论：YES' && has "$o" '结论：NO' && has "$o" '结论：判不了'; a=$?
printf '看了全部\n结论：YES，但没查完\n' > "$FMT/out-enga/stdout.txt"
o2="$(cd "$T/r" && bash "$F" result ghfmt 2>&1)"; b=$?
has "$o2" '报告格式不对' && has "$o2" '写歪了' && has "$o2" '结论：YES' && has "$o2" '结论：NO' && has "$o2" '结论：判不了'; c=$?
printf '看了全部\n结论：YES\n' > "$FMT/out-enga/stdout.txt"
o3="$(cd "$T/r" && bash "$F" result ghfmt 2>&1)"; d=$?
! has "$o3" '报告格式不对' && [ "$(printf '%s\n' "$o3" | cut -f2)" = YES ]; r3=$?
printf '看了全部\n结论：YES\n后面还有正文\n' > "$FMT/out-enga/stdout.txt"
o4="$(cd "$T/r" && bash "$F" result ghfmt 2>&1)"; e=$?
o4v="$(cd "$T/r" && bash "$F" result ghfmt 2>/dev/null | cut -f2)"
has "$o4" '报告格式不对' && has "$o4" '写歪了' && has "$o4" '还有正文' && [ "$o4v" = 判不了 ]; f=$?
printf '证据目录：_tmp/evidence/\n' > "$FMT/brief.run.md"
printf '已验收，结论写入 verdict\n' > "$FMT/out-enga/stdout.txt"
o5="$(cd "$T/r" && bash "$F" result ghfmt 2>&1)"
! has "$o5" '报告格式不对'; g5=$?
[ "$r" = 0 ] && [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ] && [ "$r3" = 0 ] && [ "$e" = 0 ] && [ "$f" = 0 ] && [ "$g5" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--ghfmt r=$r a=$a b=$b c=$c d=$d r3=$r3 e=$e f=$f g5=$g5--"; printf '%s\n' "$o" "$o2" "$o3" "$o4" "$o5"; }
ok "round_result 对缺结论行/结论行写歪/结论行后还有正文的审查报告给出格式错误说明，写对了或验收活结论走 verdict 时不误报" $r
rm -rf "$FMT"

# 7. 主桶文字总量 ≤ 38000 字节（和 text.sh 同一算法）
total="$(find "$H/references" "$H/assets/templates" -name '*.md' | grep -vE '/(references|assets/templates)/plan/|/references/trial\.md$|/references/issue\.md$|/references/visibility-checklist\.md$|/assets/templates/trial\.md$|/assets/templates/brief-trial\.md$' | xargs cat "$H/SKILL.md" | wc -c | tr -d ' ')"
[ "$total" -le 38000 ]; ok "主桶文字总量 $total 字节，不超过 38000" $?
# 7b. text.sh 的主桶阈值断言与这里同为 38000（负向核对：任一处改回旧值，这条红）
tl="$(grep -E '^\[ "\$total" -le [0-9]+ \]' "$H/scripts/selfcheck/text.sh" | head -1 | grep -oE '[0-9]+' | head -1)"
gl="$(grep -E '^\[ "\$total" -le [0-9]+ \]' "$H/scripts/selfcheck/gates_hard.sh" | head -1 | grep -oE '[0-9]+' | head -1)"
[ "$tl" = 38000 ] && [ "$gl" = 38000 ]; ok "text.sh 与 gates_hard.sh 的主桶文字阈值同为 38000 字节（两处口径一致）" $?

# 8. 脚本注释里点名的两处 references 标题还在（瘦身时改过名，指针回到原标题）
grep -q '^## .*第 3 轮还不过' "$H/references/bug-fix.md" && grep -q '^## fac accept 怎么核' "$H/references/acceptance.md"; r=$?
ok "脚本注释里的 references 指针标题还在：bug-fix.md「第 3 轮还不过」、acceptance.md「fac accept 怎么核」" $r

# 9. git-guard.sh 对着真 git 的行为：拦下的命令，改动真没被丢。
#    git switch -f / --force / --discard-changes（连缩写 --di、带 f 的短参数组合 -fo）：工作树里的改动还在、分支没切；
#    git checkout -qf / -fq / --fo（--force 连缩写、带 f 的短参数组合）一样拦；照真 git checkout/switch -h，短参数组合里不带值的字母一路查到底：
#    -lf、-qlf（真 git 当 -l -f，真会丢改动）、-tf、-qtf、switch -tf（真 git 2.56 把 -tf 当 --track=f 自己报错，照样拦，不留口子）也拦；git reset --h / --ha / --har（--hard 的缩写）：改动还在；
#    工作树里删了的跟踪文件 git checkout <文件>、git checkout -q <文件>（带全局选项 -C 的也一样）：没从索引里恢复回来；
#    良性的 git switch <分支>、git switch -c <新分支>（值里带 f 的 -cfeature-gh、-cf 也算）、git checkout <分支>、git checkout -b <新分支>
#    （分支名带 f 的 fix-f、连写的 -qbfoo-f 也算）、连写建分支的 -lb feat-l、-qb feat-f、switch -qc feat-sf（分支名和已有文件同名也算）退 0。
#    负向核对：不经包装直接跑同样的命令，改动真被丢、文件真被恢复（包装没拦住，上面的断言就红）
GR="$T/grepo"; rm -rf "$GR"; mkdir -p "$GR"
git -C "$GR" init -q; printf '原稿\n' > "$GR/a.txt"; printf '留着\n' > "$GR/keep.txt"
git -C "$GR" add -A; git -C "$GR" commit -qm init; git -C "$GR" branch other
gb="$(git -C "$GR" symbolic-ref --short HEAD)"; GG="$H/scripts/engines/git-guard.sh"; gbad2=""
gsw() {   # gsw <选项…>：a.txt 改过以后经包装 git switch；要退 2、说沙箱禁止、改动还在、分支没切
  local o r; printf '改过\n' > "$GR/a.txt"; o="$(cd "$GR" && bash "$GG" git switch "$@" 2>&1)"; r=$?
  { [ "$r" = 2 ] && has "$o" '沙箱禁止此命令' && [ "$(cat "$GR/a.txt")" = 改过 ] && [ "$(git -C "$GR" symbolic-ref --short HEAD)" = "$gb" ]; } || gbad2="$gbad2 [switch $*:rc=$r:$o]"; }
gcf() {   # gcf <选项…>：a.txt 改过以后经包装 git checkout；要退 2、说沙箱禁止、改动还在、分支没切
  local o r; printf '改过\n' > "$GR/a.txt"; o="$(cd "$GR" && bash "$GG" git checkout "$@" 2>&1)"; r=$?
  { [ "$r" = 2 ] && has "$o" '沙箱禁止此命令' && [ "$(cat "$GR/a.txt")" = 改过 ] && [ "$(git -C "$GR" symbolic-ref --short HEAD)" = "$gb" ]; } || gbad2="$gbad2 [checkout $*:rc=$r:$o]"; }
grs() {   # grs <选项…>：a.txt 改过以后经包装 git reset；要退 2、说沙箱禁止、改动还在
  local o r; printf '改过\n' > "$GR/a.txt"; o="$(cd "$GR" && bash "$GG" git reset "$@" 2>&1)"; r=$?
  { [ "$r" = 2 ] && has "$o" '沙箱禁止此命令' && [ "$(cat "$GR/a.txt")" = 改过 ]; } || gbad2="$gbad2 [reset $*:rc=$r:$o]"; }
gco() {   # gco <目录> <参数…>：在 <目录> 里经包装 git checkout 删掉的 a.txt；要退 2、说沙箱禁止、a.txt 没被恢复
  local o r; rm -f "$GR/a.txt"; o="$(cd "$1" && shift && bash "$GG" git "$@" 2>&1)"; r=$?
  { [ "$r" = 2 ] && has "$o" '沙箱禁止此命令' && [ ! -e "$GR/a.txt" ]; } || gbad2="$gbad2 [checkout $*:rc=$r:$o]"; }
gok() {   # gok <目录> <参数…>：在 <目录> 里经包装跑良性 git 命令，要退 0
  local o r; o="$(cd "$1" && shift && bash "$GG" git "$@" 2>&1)"; r=$?
  [ "$r" = 0 ] || gbad2="$gbad2 [$*:rc=$r:$o]"; }
gsw -f other; gsw --force other; gsw --discard-changes other; gsw -fo other; gsw --di other; gsw -qf other; gsw --for other
gco "$GR" checkout a.txt; gco "$GR" checkout -q a.txt; gco "$T" -C "$GR" checkout -q a.txt
printf '改过\n' > "$GR/a.txt"; git -C "$GR" switch -f other >/dev/null 2>&1; { [ "$(cat "$GR/a.txt")" = 原稿 ] && [ "$(git -C "$GR" symbolic-ref --short HEAD)" = other ]; } || gbad2="$gbad2 [负对照：不经包装 git switch -f 没丢改动]"
git -C "$GR" switch -q "$gb"; rm -f "$GR/a.txt"; git -C "$GR" checkout -q a.txt; [ -f "$GR/a.txt" ] || gbad2="$gbad2 [负对照：不经包装 git checkout 没恢复文件]"
grs --h; grs --ha; grs --har; grs --hard
printf '改过\n' > "$GR/a.txt"; git -C "$GR" reset -q --h >/dev/null 2>&1; [ "$(cat "$GR/a.txt")" = 原稿 ] || gbad2="$gbad2 [负对照：不经包装 git reset --h 没丢改动]"
gcf -qf other; gcf -fq other; gcf -mf other; gcf --f other; gcf --fo other; gcf --for other; gcf --forc other
gcf -lf other; gcf -qlf other; gcf -tf other; gcf -qtf other; gsw -tf other; gsw -qtf other
printf '改过\n' > "$GR/a.txt"; git -C "$GR" checkout -qf other >/dev/null 2>&1; { [ "$(cat "$GR/a.txt")" = 原稿 ] && [ "$(git -C "$GR" symbolic-ref --short HEAD)" = other ]; } || gbad2="$gbad2 [负对照：不经包装 git checkout -qf 没丢改动]"
printf '改过\n' > "$GR/a.txt"; git -C "$GR" checkout -qlf "$gb" >/dev/null 2>&1; { [ "$(cat "$GR/a.txt")" = 原稿 ] && [ "$(git -C "$GR" symbolic-ref --short HEAD)" = "$gb" ]; } || gbad2="$gbad2 [负对照：不经包装 git checkout -qlf 没丢改动]"
git -C "$GR" switch -q "$gb"
gok "$GR" checkout -lb feat-l; gok "$GR" checkout -qb feat-f; gok "$GR" switch -qc feat-sf; gok "$GR" checkout "$gb"; git -C "$GR" branch -q -D feat-f   # feat-f 下面 switch -c feat-f 还要建，先删掉
gok "$GR" switch other; gok "$GR" switch "$gb"; gok "$GR" switch -c gh-new; gok "$GR" switch -cfeature-gh; gok "$GR" switch -cf; gok "$GR" switch -c feat-f
gok "$GR" checkout "$gb"; gok "$GR" checkout -b gh-cob; gok "$GR" checkout other; gok "$GR" checkout "$gb"; gok "$GR" checkout -b fix-f; gok "$GR" checkout -qbfoo-f
gok "$GR" checkout -qb a.txt   # 分支名和仓库里已有的文件同名：值是分支名，不当路径拦
[ -z "$gbad2" ]; r=$?
[ "$r" = 0 ] || { echo "--ghgit $gbad2--"; }
ok "git-guard.sh 对着真 git：switch -f/--force/--discard-changes（连缩写、带 f 的组合）、checkout -qf/-fq/-lf/-qlf/-tf（--force 连缩写、带 f 的组合，不带值的字母后面的 f 也拦）、reset --h/--ha/--har 拦下且改动没丢、分支没切；删掉的跟踪文件 checkout <文件>/checkout -q <文件>（带 -C 的也一样）拦下且没从索引恢复；良性 switch <分支>/switch -c（值里带 f 也不误拦）/checkout <分支>/checkout -b（分支名带 f 的 fix-f、连写的 -qbfoo-f 也不误拦）/连写建分支的 -lb、-qb、switch -qc 退 0 $gbad2" $r
rm -rf "$GR"

# 10. 边界闸认“在用”：停在目录里的只读 git 后台助手（git cat-file --batch…、git check-ignore … --stdin…，和 drivers/remote.sh 的 githelper 同一认法）不算有人在用，
#     不然云端机器自带的后台助手把已合并、临时的工作树攥成“在用”，ci.sh 删不掉；别的进程（sleep、bash、python3、git commit）照算在用，一点不放松。
#     真进程这一半 Linux（走 /proc）和 macOS（走 lsof+ps）都直接跑，看不清进程（_proc_cwds 返回 None）才红；lsof 列工作目录、ps 给命令行的分支另用替身核，
#     输出照真命令的格式。边界闸自己（boundary.py、--selftest）退出 0
#     （负向核对：拿掉 _proc_cwds 里跳过助手那一步，只停着助手的目录变成在用，红）
mkdir -p _tmp/factory/ghbusy
python3 - "$H" <<'PYGH2'
import os, shutil, subprocess, sys, tempfile
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import placing
bad = []
def need(cond, msg):
    if not cond: bad.append(msg)
# 认法：只认从标准输入收问题的只读 git 助手（允许带绝对路径的 git）
for c in ["git cat-file --batch", "/usr/bin/git check-ignore --stdin", ["git", "cat-file", "--batch-check"],
          b"git\0check-ignore\0-v\0--stdin\0", "/bin/git cat-file --batch-all-objects --batch-check", ["git", "cat-file", "--batch=%(objectname)"]]:
    need(placing._is_git_ro_helper(c), "该认成助手：%r" % (c,))
for c in ["git commit", "bash", "python3", "git status", "git cat-file -p HEAD", "git check-ignore foo", "git checkout -- a",
          "bash -c 'git cat-file --batch'", "git commit -m 'check-ignore --stdin'", [b"git", b"log"], b"", "", "git", "git cat-file"]:
    need(not placing._is_git_ro_helper(c), "不该认成助手：%r" % (c,))
# 真进程：助手停着的目录不算在用，普通进程停着的算（Linux 走 /proc，macOS 走 lsof+ps，是哪台就核哪台的）
root = os.getcwd()
busy = os.path.join(root, "_tmp", "factory", "ghbusy"); rb = os.path.realpath(busy)
h = subprocess.Popen(["git", "cat-file", "--batch-check"], cwd=busy, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
need(h.poll() is None, "助手没起来")
try:
    cw = placing._proc_cwds()
    need(cw is not None, "看不清进程")
    need(rb not in (cw or [rb]), "助手的工作目录不该列出来")
    need(placing.path_in_use(root, rb) == "", "只停着助手的目录不该算在用：%s" % placing.path_in_use(root, rb))
    need(h.poll() is None, "助手中途退了：上面那条核不到跳过助手那一步")
    s = subprocess.Popen(["sleep", "30"], cwd=busy)
    try:
        need(rb in (placing._proc_cwds() or []), "普通进程的工作目录要列出来")
        need("在用" in placing.path_in_use(root, rb), "普通进程停着的目录要算在用")
    finally:
        s.terminate(); s.wait()
finally:
    h.stdin.close(); h.wait()
# 没有 /proc 的分支：lsof 列工作目录、ps 给命令行，都用替身（输出照真命令的格式）。p222、p333 是助手，p111 不是
d = tempfile.mkdtemp(prefix="ghlsof-")
try:
    os.makedirs(os.path.join(d, "bin"))
    lsof, ps = os.path.join(d, "bin", "lsof"), os.path.join(d, "bin", "ps")
    open(lsof, "w").write("#!/bin/sh\necho p111; echo n%s; echo p222; echo n%s; echo p333; echo n/\n" % (rb, rb))
    open(ps, "w").write("#!/bin/sh\necho '222 git cat-file --batch'; echo '111 sleep 30'; echo '333 /usr/bin/git check-ignore --stdin -v'\n")
    for x in (lsof, ps): os.chmod(x, 0o755)
    oldpath, oldisdir = os.environ["PATH"], os.path.isdir
    os.environ["PATH"] = os.path.dirname(lsof) + os.pathsep + oldpath
    os.path.isdir = lambda p: False if p == "/proc/self" else oldisdir(p)
    try:
        cw = placing._proc_cwds()
    finally:
        os.environ["PATH"] = oldpath; os.path.isdir = oldisdir
    need(cw is not None and cw.count(rb) == 1, "没有 /proc 的分支：助手停着的目录只留普通进程那一回：%r" % (cw,))
    need(cw is not None and cw.count(os.path.realpath(os.getcwd())) == 1, "没有 /proc 的分支：补上自己的工作目录：%r" % (cw,))
    need(cw is not None and os.path.realpath("/") not in cw, "没有 /proc 的分支：助手停着的 / 不列：%r" % (cw,))
    # ps 问不到命令行：一条都不跳过（看不清的照算在用）
    open(ps, "w").write("#!/bin/sh\nexit 1\n")
    os.environ["PATH"] = os.path.dirname(lsof) + os.pathsep + oldpath
    os.path.isdir = lambda p: False if p == "/proc/self" else oldisdir(p)
    try:
        cw = placing._proc_cwds()
    finally:
        os.environ["PATH"] = oldpath; os.path.isdir = oldisdir
    need(cw is not None and cw.count(rb) == 2, "ps 问不到命令行：助手也照算在用：%r" % (cw,))
finally:
    shutil.rmtree(d, ignore_errors=True)
if bad: print("ghplacing: " + "; ".join(bad))
sys.exit(1 if bad else 0)
PYGH2
r=$?
ok "边界闸认在用：只读 git 助手（git cat-file --batch…、git check-ignore … --stdin…）停着的目录不算在用，普通进程停着的照算（Linux 走 /proc、macOS 走 lsof+ps，都用真进程核）；lsof+ps 分支只跳过助手、ps 问不到就一条都不跳" $r
rmdir _tmp/factory/ghbusy 2>/dev/null
python3 "$H/scripts/boundary.py" "$H" > "$T/ghb1" 2>&1; b1=$?
python3 "$H/scripts/boundary.py" --selftest "$H" > "$T/ghb2" 2>&1; b2=$?
[ "$b1" = 0 ] && [ "$b2" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--ghboundary b1=$b1 b2=$b2--"; tail -5 "$T/ghb1" "$T/ghb2"; }
ok "边界闸棘轮（boundary.py）和它的负向核对（--selftest）都退出 0 $b1 $b2" $r

# 11. fac ready ft_big 修补版：versions.md 写两位 0.12 但 SKILL.md 写 0.12.1 → 末位修补版不拦 fulltest；改回 0.12.0 → 大版本照旧硬拦 fulltest
FTB="$T/ftb"; FTBO="$T/ftb.git"; git init -q --bare "$FTBO"; git clone -q "$FTBO" "$FTB" 2>/dev/null; cd "$FTB" || exit 2
printf '_tmp/\n.factory/\n' > .gitignore
echo MIT > LICENSE
python3 -c 'print("说明 " * 100)' > README.md
printf 'x=1\n' > i.js
printf '{"name":"ftb","version":"0.12.1","description":"d","license":"MIT","repository":"x","main":"i.js"}\n' > package.json
printf '%s\n' '---' 'name: ftb' 'description: d' '---' '> 0.12.1 · 2026-12-20 · 自检' > SKILL.md
mkdir -p .agents/skills/verify-ftb/features
printf -- '---\nname: verify-ftb\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-ftb/SKILL.md
printf '# 功能地图\n- [流程](flow.md)\n' > .agents/skills/verify-ftb/features/README.md
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-ftb/features/flow.md
# 有真技能目录就得有 .claude/.agent 的相对软链（skill_links_check 现在这块 fail-closed，缺了 fac ready 先拦软链，走不到版本闸）；这条验的是版本闸，夹具补齐
mkdir -p .claude/skills .agent/skills; ln -s ../../.agents/skills/verify-ftb .claude/skills/verify-ftb; ln -s ../../.agents/skills/verify-ftb .agent/skills/verify-ftb
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
mkdir -p .factory _tmp/factory/rel
printf '| 版本 | 状态 |\n|---|---|\n| 0.12 | 在做 |\n' > .factory/versions.md
printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：YES' FAC_NO_QUEUE=1 bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1
o="$(FAC_NO_TRIAL=自检 bash "$F" ready rel 2>&1)"; a=$?
has "$o" '放行：' && [ "$a" = 0 ] && ! has "$o" '完整测试（fac fulltest）'; b=$?
python3 -c 'import sys; p="SKILL.md"; t=open(p,encoding="utf-8").read(); t=t.replace("> 0.12.1", "> 0.12.0"); open(p,"w",encoding="utf-8").write(t)'
git add SKILL.md; git commit -qm 'SKILL 0.12.0'; git push -q origin HEAD:main
o2="$(FAC_NO_TRIAL=自检 bash "$F" ready rel 2>&1)"; c=$?
has "$o2" '完整测试' && has "$o2" 'fac fulltest' && [ "$c" != 0 ]; d=$?
cd "$T/r" || :
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" != 0 ] && [ "$d" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--ft_big a=$a b=$b c=$c d=$d--"; printf '%s\n' "$o" "$o2"; }
ok "fac ready ft_big：versions.md 写两位 0.12、SKILL.md 写 0.12.1 的末位修补版不拦 fulltest 并放行；SKILL.md 改回 0.12.0 的正式大版本照旧被 fulltest 硬闸拦下（${a}${b}${c}${d}）" $r

# 12. 项目内 Skill 路径规范：skill_links 给 .agents/skills/verify-* 补 .claude/skills 和 .agent/skills 相对软链接；不写 $HOME，不穿过指向外面的软链接
SL="$T/sklinks"; SB="$T/skbad"; mkdir -p "$SL/.agents/skills/verify-demo"
echo x > "$SL/.agents/skills/verify-demo/SKILL.md"
sed -n '/^skill_links() {/,/done; }/p' "$H/scripts/fac" > "$T/skfn.sh"; printf '\nskill_links "$1"\n' >> "$T/skfn.sh"
bash "$T/skfn.sh" "$SL"; a=0
[ -L "$SL/.claude/skills/verify-demo" ] && [ "$(readlink "$SL/.claude/skills/verify-demo")" = "../../.agents/skills/verify-demo" ] || a=1
[ -L "$SL/.agent/skills/verify-demo" ] && [ "$(readlink "$SL/.agent/skills/verify-demo")" = "../../.agents/skills/verify-demo" ] || a=1
[ ! -e "$HOME/.claude/skills/verify-demo" ] && [ ! -e "$HOME/.agent/skills/verify-demo" ] || a=1
mkdir -p "$SB/.agents/skills/verify-bad" "$SB/.agent/skills" "$HOME/skcatch"
ln -s "$HOME/skcatch" "$SB/.claude"; ln -s "$HOME/skcatch" "$SB/.agent/skills/verify-bad"
bash "$T/skfn.sh" "$SB"; b=0
[ ! -e "$HOME/skcatch/skills" ] || b=1
[ -L "$SB/.agent/skills/verify-bad" ] && [ "$(readlink "$SB/.agent/skills/verify-bad")" = "../../.agents/skills/verify-bad" ] || b=1
[ "$a$b" = 00 ]; ok "skill_links：项目内正本留在 .agents/skills/verify-*，.claude/skills 与 .agent/skills 补相对软链接；不往 \$HOME 写、不穿过指向 \$HOME 的软链接，已有的错软链接改回相对" $?

# 12b. skill_links 覆盖 .agents/skills 下全部技能（不只 verify-*）；skill_links_check 核缺失/错链，保留真目录、父目录是软链接时跳过（与 skill_links 同口径）
SC="$T/skcheck"; rm -rf "$SC"; mkdir -p "$SC/.agents/skills/verify-demo" "$SC/.agents/skills/split-demo" "$SC/.claude/skills" "$SC/.agent/skills"
echo x > "$SC/.agents/skills/verify-demo/SKILL.md"; echo x > "$SC/.agents/skills/split-demo/SKILL.md"
bash "$T/skfn.sh" "$SC"; a=0
[ -L "$SC/.claude/skills/split-demo" ] && [ "$(readlink "$SC/.claude/skills/split-demo")" = "../../.agents/skills/split-demo" ] || a=1
[ -L "$SC/.agent/skills/split-demo" ] && [ "$(readlink "$SC/.agent/skills/split-demo")" = "../../.agents/skills/split-demo" ] || a=1
awk '/^skill_links_check\(\) \{/{on=1} on{print} on && /; \}[[:space:]]*$/{exit}' "$H/scripts/fac" > "$T/skchk.sh"
skc() { bash -c '. "$1"; skill_links_check "$2"' _ "$T/skchk.sh" "$SC"; }
o="$(skc 2>&1)"; b=$?
rm -f "$SC/.claude/skills/split-demo"; o2="$(skc 2>&1)"; c=$?; has "$o2" '缺少 .claude/skills/split-demo -> ../../.agents/skills/split-demo'; c2=$?
ln -s ../../.agents/skills/split-demo "$SC/.claude/skills/split-demo"; rm -rf "$SC/.claude/skills/verify-demo"; mkdir -p "$SC/.claude/skills/verify-demo"; echo keep > "$SC/.claude/skills/verify-demo/keep"; o3="$(skc 2>&1)"; d=$?
rm -f "$SC/.agent/skills/split-demo"; ln -s ../wrong "$SC/.agent/skills/split-demo"; o4="$(skc 2>&1)"; e=$?; has "$o4" '缺少 .agent/skills/split-demo -> ../../.agents/skills/split-demo'; e2=$?
rm -f "$SC/.agent/skills/split-demo"; ln -s ../../.agents/skills/split-demo "$SC/.agent/skills/split-demo"
mv "$SC/.claude/skills" "$SC/.claude/skills.bak"; ln -s ../.agents/skills "$SC/.claude/skills"; o5="$(skc 2>&1)"; f=$?
rm -f "$SC/.claude/skills"; mv "$SC/.claude/skills.bak" "$SC/.claude/skills"
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" != 0 ] && [ "$c2" = 0 ] && [ "$d" = 0 ] && [ "$e" != 0 ] && [ "$e2" = 0 ] && [ "$f" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--skill_links_check a=$a b=$b c=$c/$c2 d=$d e=$e/$e2 f=$f--"; printf '%s\n' "$o2" "$o4"; }
ok "skill_links 覆盖全部技能目录（split-demo 也补链）；skill_links_check 放行齐全/已存在真目录/父目录软链接，拦住缺失和错指向（${a}${b}${c}${d}${e}${f}）" $r

# 12b2. v0.16 发版前体验 T01：skill_links_check fail-closed——.claude/skills 整目录被删、换成绝对路径软链/断链软链/越出仓库的相对软链，
#       .claude 本身换成绝对/断链软链，一律退非 0 并报 skill_links_check（以前静默 continue 退 0）；
#       .agents/skills 下一个真技能目录都没有（空目录）才放行；合法相对软链 ../.agents/skills 照旧放行（见 12b f）
skc2() { bash -c '. "$1"; skill_links_check "$2"' _ "$T/skchk.sh" "$1"; }
S="$SC/.claude/skills"; mv "$S" "$T/skills.bak"
g1="$(skc2 "$SC" 2>&1)"; g1r=$?; has "$g1" 'skill_links_check：缺少目录 .claude/skills'; g1m=$?
ln -s "$SC/.agents/skills" "$S"; g2="$(skc2 "$SC" 2>&1)"; g2r=$?; has "$g2" 'skill_links_check：.claude/skills 是非法或断链软链接'; g2m=$?; rm -f "$S"
ln -s ../nonexistent "$S"; g3="$(skc2 "$SC" 2>&1)"; g3r=$?; has "$g3" 'skill_links_check：.claude/skills 是非法或断链软链接'; g3m=$?; rm -f "$S"
mkdir -p "$T/skout/skills"; ln -s ../../skout/skills "$S"; g4="$(skc2 "$SC" 2>&1)"; g4r=$?; has "$g4" 'skill_links_check：.claude/skills 是非法或断链软链接'; g4m=$?; rm -f "$S"
rmdir "$SC/.claude"
ln -s "$SC/.agents" "$SC/.claude"; g5="$(skc2 "$SC" 2>&1)"; g5r=$?; has "$g5" 'skill_links_check：.claude 是非法或断链软链接'; g5m=$?; rm -f "$SC/.claude"
ln -s ../nope "$SC/.claude"; g6="$(skc2 "$SC" 2>&1)"; g6r=$?; has "$g6" 'skill_links_check：.claude 是非法或断链软链接'; g6m=$?; rm -f "$SC/.claude"
mkdir "$SC/.claude"; mv "$T/skills.bak" "$S"
SB="$T/skbare"; rm -rf "$SB"; mkdir -p "$SB/.agents/skills"; g7="$(skc2 "$SB" 2>&1)"; g7r=$?
g8="$(skc2 "$SC" 2>&1)"; g8r=$?
g=""; for i in 1 2 3 4 5 6; do eval "gr=\$g${i}r gm=\$g${i}m"; [ "$gr" != 0 ] && [ "$gm" = 0 ] || g="$g $i"; done
[ -z "$g" ] && [ "$g7r" = 0 ] && [ "$g8r" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--skill_links_check fail-closed bad=$g bare=$g7r restored=$g8r--"; printf '%s\n' "$g1" "$g2" "$g3" "$g4" "$g5" "$g6"; }
ok "skill_links_check fail-closed：删 .claude/skills、换成绝对路径/断链/越出仓库软链、.claude 换成绝对/断链软链 全拦（退非 0 并报 skill_links_check）；没有真技能目录才放行；补回后照旧退 0" $r

# 12c. fac ready 软链硬闸：缺 .agent/skills/<name> 相对软链拦下；补回或 .claude/skills/<name> 是真目录时放行（与 skill_links_check 同口径）
RG="$T/rdygate"; rm -rf "$RG" "$T/rdygate.git"; mkdir -p "$RG"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp .) | tar -x -C "$RG"
git init -q --bare "$T/rdygate.git"
( cd "$RG" && git init -q && git checkout -q -b beta && git add -A && git -c user.name=t -c user.email=t@example.invalid commit -qm init && git remote add origin "$T/rdygate.git" && git push -q origin HEAD:main HEAD:beta && git fetch -q origin )
( cd "$RG" && rm -f .agent/skills/split-factory && git add -A && git commit -qm '缺软链' )
ro1="$(cd "$RG" && FAC_NO_TRIAL=自检 bash "$F" ready rel 2>&1)"; rr1=$?
( cd "$RG" && ln -s ../../.agents/skills/split-factory .agent/skills/split-factory && git add -A && git commit -qm '补软链' )
ro2="$(cd "$RG" && FAC_NO_TRIAL=自检 bash "$F" ready rel 2>&1)"; rr2=$?
( cd "$RG" && rm .claude/skills/split-factory && mkdir -p .claude/skills/split-factory && echo keep > .claude/skills/split-factory/keep && git add -A && git commit -qm '真目录' )
ro3="$(cd "$RG" && FAC_NO_TRIAL=自检 bash "$F" ready rel 2>&1)"; rr3=$?
[ "$rr1" != 0 ] && has "$ro1" '技能软链接不齐' && has "$ro1" '缺少 .agent/skills/split-factory' && ! has "$ro2" '技能软链接不齐' && ! has "$ro3" '技能软链接不齐'; r=$?
[ "$r" = 0 ] || { echo "--fac ready 软链硬闸 rr=$rr1/$rr2/$rr3--"; printf '%s\n' "$ro1" "$ro2" "$ro3"; }
ok "fac ready 软链硬闸：缺 .agent/skills/split-factory 相对软链拦下并点名；补回后不再拦；.claude/skills/split-factory 是已存在真目录也放行（与 skill_links 同口径）" $r

# 13. fac verifier 收尾提交 skill_links 补出的相对软链接：模拟工人只提交 .agents/skills/verify-demo + .claude/skills/verify-demo，
#     .agent/skills/verify-demo 由 skill_links 补建并显式提交；fac verifier 退出 0 后工作树干净、fac accept 不再因脏树拒派
cat > "$EN/vdemo" <<'EVD'
#!/usr/bin/env bash
wt="$1"; out="$3"
mkdir -p "$wt/.agents/skills/verify-demo/features" "$wt/.claude/skills" "$out"
printf -- '---\nname: verify-demo\ndescription: 自检验收 skill\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > "$wt/.agents/skills/verify-demo/SKILL.md"
printf '# 功能地图\n- [流程](flow.md)\n' > "$wt/.agents/skills/verify-demo/features/README.md"
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > "$wt/.agents/skills/verify-demo/features/flow.md"
ln -sfn ../../.agents/skills/verify-demo "$wt/.claude/skills/verify-demo"
git -C "$wt" add -- .agents/skills/verify-demo .claude/skills/verify-demo
git -C "$wt" commit -qm '验收 skill'
printf '建好了\n' > "$out/stdout.txt"; echo 0 > "$out/rc"
exit 0
EVD
chmod +x "$EN/vdemo"
FAC_NO_GOAL=自检 FAC_ENGINES="enga engb vdemo" bash "$F" verifier vdemo > "$T/vdemo.out" 2>&1; a=$?
VW="$T/r/_tmp/wt-verifier"
[ "$a" = 0 ] && [ -z "$(git -C "$VW" status --porcelain)" ] && [ -L "$VW/.agent/skills/verify-demo" ] && [ "$(readlink "$VW/.agent/skills/verify-demo")" = "../../.agents/skills/verify-demo" ] && [ -f "$VW/.agent/skills/verify-demo/SKILL.md" ] && [ -n "$(git -C "$VW" ls-files -- .agent/skills/verify-demo)" ]; b=$?
[ "$b" = 0 ] || { echo "--verifier-skill-links rc=$a--"; tail -20 "$T/vdemo.out"; git -C "$VW" status --porcelain 2>/dev/null; }
ok "fac verifier 收尾提交 skill_links 补出的相对软链接：只提交 .agents+.claude 的工人跑完退出 0，git status --porcelain 干净，.agent/skills/verify-demo 相对软链接生效并入库（负向核对：退回只调 skill_links 不提交，工作树脏、这条红）" $b

# 13b. v0.17 红队 T04：自动返工护栏②的地盘判断，改动路径带 .. 段一律不算在地盘里（负向核对：把 _in_territory 入口拦 .. 段那两行拿掉，leak=4、chk=2，红）
#      .github/../src/secret.py 以前借 .github/ 前缀被判成在地盘内放行；// 和 /./ 折叠，点目录前导的 . 不剥，.factory/、.agents/ 照常放行
ghtr="$(python3 - "$H" <<'PYTR'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump_rework
terr = [".github"]
bad = [".github/../src/secret.py", ".github/workflows/../secret.py", "../outside.py", ".factory/../.github/x.yml", ".github/..\\src\\secret.py", "..", ".github/./../x", "a//../.github/y"]
good = [("./.factory/config", [".factory"]), (".agents/skills/verify-factory/SKILL.md", [".agents"]), (".github/workflows/check.yml", [".github"]),
        ("./.github/workflows//./check.yml", [".github"]), (".github", [".github"]), ("src/a.py", ["src/**"]), ("other/a.py", ["other"])]
leak = [p for p in bad if pump_rework._in_territory(p, terr) is not False]
mis = [p for p, t in good if pump_rework._in_territory(p, t) is not True]
dec = [pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["x"], territory=terr, files=[f], audit=False) for f in bad[:3]]
chk = [d[1] for d in dec if not (d.ok is False and "扩地盘越界" in d[1])]
print("leak=%d mis=%d chk=%d" % (len(leak), len(mis), len(chk)))
PYTR
)"
has "$ghtr" 'leak=0 mis=0 chk=0'; r=$?
[ "$r" = 0 ] || echo "--pump_rework .. 段：$ghtr--"
ok "自动返工护栏②地盘判断拦 .. 段（红队 T04）：地盘 .github 下 .github/../src/secret.py、.github/workflows/../secret.py、../outside.py 都判越界，check_auto_rework 报“扩地盘越界”不自动返工；./.factory/config、.agents/skills/…、.github/workflows/check.yml 在各自地盘内照常放行，// 和 /./ 折叠、点目录前导点不剥" "$r"
