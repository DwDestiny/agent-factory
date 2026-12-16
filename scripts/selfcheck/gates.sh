echo "== 闸门"
sc_fixture

export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" GIT_CONFIG_GLOBAL="$T/gitconfig"; unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL; unset FAC_FORGE FAC_CHECK FAC_ACCEPT FAC_MAX_REVIEWS FAC_EXTRA_REVIEW FAC_NO_ACCEPT FAC_SKIP_SWEEP_GATE FAC_FIX_MAIN FAC_HOST FAC_BASE FAC_ENGINES
export FAC_NO_QUEUE=1   # 替身不占资源，机器忙时也别排队
export FAC_PROBE_TIMEOUT=30 FAC_PROBE_COOLDOWN=90   # 探测超时留到慢机器也站得住；冷却不真等，过期的用例直接拨缓存时间戳
export FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=40 inodefree=80"   # 本机容量全程钉死；只有 1b 那条真探测脚本用例读真机
unset CLAUDECODE FAC_INVOKED XDG_CONFIG_HOME FAC_HOME FAC_LEAD FAC_LOCAL_RUN FAC_WORKER_ROLE FAC_COMMANDS CLAUDE_CONFIG_DIR; EN="$HOME/.config/factory/engines"
mkdir -p "$EN" "$XDG_RUNTIME_DIR" "$T/bin"
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"   # macOS 没有 timeout
# 自检认不出仓库根就不跑（12-13 有人把这一份拷到 /tmp 跑，按脚本位置推出来的根成了 /，把整盘拷进临时目录，一台机器的 inode 用光）：
# 拷到别处的、拷到家目录根的，都退出 2、说清原因，临时目录里一个文件不建（负向核对：拿掉开头核对根目录的那一段，退出码不是 2、临时目录里多出文件，红）
scx="$T/sc-else"; mkdir -p "$scx/a/scripts" "$scx/b/scripts" "$scx/tmp"; cp "$H/scripts/selfcheck.sh" "$scx/a/scripts/"; cp "$H/scripts/selfcheck.sh" "$H/scripts/fac" "$scx/b/scripts/"; cp "$H/SKILL.md" "$scx/b/"
sca="$(TMPDIR="$scx/tmp" timeout 20 bash "$scx/a/scripts/selfcheck.sh" 2>&1)"; ra=$?
scb="$(HOME="$scx/b" TMPDIR="$scx/tmp" timeout 20 bash "$scx/b/scripts/selfcheck.sh" 2>&1)"; rb=$?
[ "$ra" = 2 ] && [ "$rb" = 2 ] && has "$sca" '自检不跑' && has "$sca" '拷到了别处' && has "$scb" '自检不跑' && has "$scb" '家目录' && [ -z "$(ls -A "$scx/tmp")" ] && [ "$(ls -A "$scx/a")" = scripts ] && [ "$(ls -A "$scx/b" | LC_ALL=C sort | tr '\n' ' ')" = "SKILL.md scripts " ]; ok "自检认不出仓库根（拷到别处、拷到家目录根）就不跑：退出 2、说清原因，临时目录里一个文件不建 $sca | $scb" $?
git config --global user.name t; git config --global user.email t@example.invalid; git config --global init.defaultBranch main
# 替身：资源组直接执行；工人按 $FAKE_RC 退出并写报告；gh 的主线结论由 $FAKE_MAIN 给
cat > "$T/bin/systemd-run" <<'E'
#!/usr/bin/env bash
while [ "$1" != -- ]; do shift; done; shift; exec "$@"
E
printf '#!/bin/sh\nexit 0\n' > "$T/bin/systemctl"
# 调度会探本机网络、体检会试打包；自检全程不联网，先放一进去就失败的 curl、ssh 和只认本地 dry-run 的 npm。场所盘点段落用 PB/curl、PB/ssh 覆盖前两个
printf '#!/bin/sh\nprintf 000; exit 7\n' > "$T/bin/curl"
# 打开的 issue 由 $FAKE_ISSUES 给（一行一个编号）；$FAKE_GH_DOWN 时 gh 报错，像没登录、连不上
printf '#!/bin/sh\necho "自检不许真 ssh" >&2; exit 99\n' > "$T/bin/ssh"
cat > "$T/bin/npm" <<'E'
#!/usr/bin/env python3
# 自检替身 npm：不联网。只实现 repo-check 用到的 pack --dry-run --json；别的子命令不许跑，免得误当真 npm。
import fnmatch,json,os,sys
if sys.argv[1:] == ["--version"]:
    print("10.0.0-selfcheck"); sys.exit(0)
args=sys.argv[1:]
if len(args) < 3 or args[0] != "pack" or "--dry-run" not in args or "--json" not in args:
    print("自检替身 npm 只认 pack --dry-run --json", file=sys.stderr); sys.exit(99)
try:
    pkg=json.load(open("package.json",encoding="utf-8"))
except (OSError,ValueError):
    sys.exit(1)
def flat(x):
    if isinstance(x,str): yield x
    elif isinstance(x,list):
        for y in x: yield from flat(y)
pats=list(flat(pkg.get("files") or []))
def always(p):
    base=os.path.basename(p).upper()
    return p == "package.json" or base.startswith(("README","LICENCE","LICENSE","COPYING"))
def wanted(p):
    if always(p) or not pats: return True
    return any(fnmatch.fnmatch(p,pat) or p == pat.rstrip("/") or p.startswith(pat.rstrip("/") + "/") for pat in pats)
out=[]
for dp,ds,fs in os.walk("."):
    ds[:]=[d for d in ds if d not in (".git","node_modules","__pycache__","_tmp")]
    for f in fs:
        p=os.path.normpath(os.path.join(dp,f)).replace(os.sep,"/")
        p=p[2:] if p.startswith("./") else p
        if p in (".npmrc",".gitignore") or f == ".DS_Store": continue
        if wanted(p): out.append(p)
print(json.dumps([{"name":pkg.get("name",""),"version":pkg.get("version",""),"files":[{"path":p} for p in sorted(set(out))]}]))
E
cat > "$T/bin/gh" <<'E'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'   # 仓库设置的形状照 gh api 的真输出
case "$*" in "run list -b main"*) echo "$FAKE_MAIN abc1234";; "api repos/{owner}/{repo}") echo "${FAKE_REPO:-$R}";; "issue list"*) [ -n "${FAKE_GH_DOWN:-}" ] && exit 1; echo "${FAKE_ISSUES:-}";; *) echo 0;; esac
E
cat > "$EN/engb" <<'E'
#!/usr/bin/env bash
sleep "${FAKE_SLEEP:-0}"; printf '报告 %s\n%s\n' $RANDOM "${FAKE_SAY:-}" > "$3/stdout.txt"; cp "$2" "$3/got.md"
# 验收活照真验收人：verdict 第一行是结论，后面带这一轮的令牌（抄任务书头部的“轮次：”）、体检退出码、没走到的地图行；证据默认写工作树的 _tmp/evidence
[ -n "${FAKE_VERDICT:-}" ] && { tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; [ -n "${FAKE_NOTOK:-}" ] && [ "${FAKE_NOTOK:-}" != none ] && tok=r0-别的轮
  d="${FAKE_EVD:-$1/_tmp/evidence}${FAKE_SUB:+/$FAKE_SUB}"; mkdir -p "$d"
  { printf '%s\n' "$FAKE_VERDICT"; [ "${FAKE_NOTOK:-}" = none ] || printf '轮次：%s\n' "$tok"; [ "${FAKE_CHECK:-0}" != none ] && printf '体检：%s\n' "${FAKE_CHECK:-0}"; [ -n "${FAKE_SKIP:-}" ] && printf '跳过的地图行：\n- %s\n' "$FAKE_SKIP"; true; } > "$d/${FAKE_VNAME:-verdict}"   # FAKE_VNAME：验收人把结论文件写成别的名字（verdict.txt、result.txt）
  [ -n "${FAKE_NOEV:-}" ] || echo 截图 > "$d/1.txt"; [ -n "${FAKE_REAL:-}" ] && echo "$FAKE_REAL" > "$d/must-real.txt"; }
# 同一轮多出一份结论不一样的 verdict：放在证据子目录里，带同一轮的令牌
[ -n "${FAKE_SUBV:-}" ] && { s="${FAKE_EVD:-$1/_tmp/evidence}/sub"; mkdir -p "$s"; printf '%s\n轮次：%s\n体检：0\n' "$FAKE_SUBV" "$(sed -n 's/^轮次：//p' "$2" | head -1)" > "$s/verdict"; }
 echo "坏在这里" > "$3/stderr.txt"; echo "${FAKE_RC:-0}" > "$3/rc"; exit "${FAKE_RC:-0}"
E
cp "$EN/engb" "$EN/enga"; chmod +x "$T"/bin/* "$EN"/*; export FAC_ENGINES="enga engb"; export PATH="$T/bin:$PATH"
shims0="$(command -v npm);$(command -v curl);$(command -v ssh)"
git init -q --bare "$T/o.git"; git clone -q "$T/o.git" "$T/r" 2>/dev/null; cd "$T/r" || exit 2
echo a > a; echo _tmp/ > .gitignore; mkdir -p .agents/skills/verify-x/features; printf -- '---\nname: verify-x\ndescription: 验收 x\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-x/SKILL.md; printf '# 功能地图\n- [下单](order.md)\n' > .agents/skills/verify-x/features/README.md; printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-x/features/order.md; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
F="$H/fac"; bash "$F" init >/dev/null; mkdir -p .factory _tmp/factory/j1; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/j1/brief.md; date +%s > _tmp/factory/last-sweep
commit_factory() { [ -d .factory ] || return 0; git add -A -- .factory && { git diff --cached --quiet || { git commit -qm 项目配置 >/dev/null && git fetch -q origin && git rebase -q origin/main && git push -q origin HEAD:main; }; } && git fetch -q origin; }
mk() { bash "$F" wt "$1" >/dev/null 2>&1; echo "$2" > "_tmp/wt-$1/$1"; git -C "_tmp/wt-$1" add -A; git -C "_tmp/wt-$1" commit -qm "$1"; }
mk x one; X="$T/r/_tmp/wt-x"; echo 正文 > "$T/body"

bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; ok "第一轮审查放行" $?
awk -F'\t' 'END{exit !(NF==7 && $7 ~ /^r[0-9]+-/)}' _tmp/factory/reviews.tsv && [ "$(awk -F'\t' 'END{print $7}' _tmp/factory/reviews.tsv)" = "$(cat _tmp/factory/j1/out-engb/round)" ]; ok "审查完成一轮，reviews.tsv 第 7 段记下这一轮的令牌（老记录是 6 段）" $?
FAKE_RC=3 bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" 坏在这里; ok "工人失败时打出原因" $?
# 本机：这件活的临时文件关进自己的目录（TMPDIR 指到 _tmp/factory/<活名>/out-<工人>/tmp），正常结束、失败、到点被掐断三种都不留
# （负向核对：local 那一支不给工人 TMPDIR，头一处红；run_cleanup 不删它，后三处红）
cat > "$EN/engt" <<'E'
#!/usr/bin/env bash
cd "$1" || exit 2; mkdir -p "$3"; printf '%s\n' "${TMPDIR:-}" > "$3/tmpdir.txt"; echo 留下的临时文件 > "${TMPDIR:-/tmp}/fac-tmp-probe.txt"
case "$FAC_JOB" in *-fail) echo 坏在这里 > "$3/stderr.txt"; echo 3 > "$3/rc"; exit 3;; *-cut) sleep 1; echo 124 > "$3/rc"; exit 124;; esac
echo 报告 > "$3/stdout.txt"
E
chmod +x "$EN/engt"; ltb=0
for st in ok fail cut; do mkdir -p "_tmp/factory/lt-$st"; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > "_tmp/factory/lt-$st/brief.md"
  lo="_tmp/factory/lt-$st/out-engt"; rm -rf "$lo"; bash "$F" run engt "lt-$st" "$X" 60 调研 > "$T/o" 2>&1; lr=$?   # 用调研：审查按分支数轮数，占了会让后面 j1 的复审闸错位
  case "$st" in ok) [ "$lr" = 0 ];; *) [ "$lr" != 0 ];; esac || { ltb=1; echo "--lt-$st fac=$lr"; }
  [ "$(cat "$lo/tmpdir.txt" 2>/dev/null)" = "$(cd "$T/r" && pwd -P)/$lo/tmp" ] && [ -s "$lo/rc" ] && [ ! -e "$lo/tmp" ] || { ltb=1; tail -4 "$T/o" | cut -c1-240; }; done
ok "本机：临时文件关进这件活自己的 out 目录，正常结束、失败、到点被掐断三种都不留 tmp $([ $ltb = 0 ] || { echo "--"; for st in ok fail cut; do cat "_tmp/factory/lt-$st/out-engt/tmpdir.txt" 2>&1; ls -d "_tmp/factory/lt-$st/out-engt/tmp" 2>&1; done; })" $ltb
[ -d _tmp/factory/j1/out-engb/old ]; ok "重派前旧结果挪走" $?
bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; ok "失败的那轮不占名额" $?
bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 复审闸; ok "第三轮审查拦住" $?
FAC_EXTRA_REVIEW=试 bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1 && grep -q 复审超轮 _tmp/factory/bypass.tsv; ok "写了理由能放行并留记录" $?
nb=$(wc -l < _tmp/factory/bypass.tsv | tr -d " "); FAC_NEW_SCOPE=加了导出 bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 没改过东西; a=$?
echo two >> "$X/x"; git -C "$X" commit -qam 导出; FAC_NEW_SCOPE=加了导出 bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; b=$?; grep -q '这轮范围变了' _tmp/factory/j1/brief.md; c=$?
FAC_NEW_SCOPE=加了导出 bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 已经说过; d=$?
bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; e=$?; bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 复审闸; g=$?
[ "${a}${b}${c}${d}${e}${g}" = 000000 ] && [ "$(wc -l < _tmp/factory/bypass.tsv | tr -d " ")" = "$nb" ] && bash "$F" health 2>/dev/null | grep -q 范围变了; ok "范围变了从第一轮重算，不算绕闸；没改东西、同一个说法再用都拦（${a}${b}${c}${d}${e}${g}）" $?
grep -q '上次审到的提交：[0-9a-f]\{40\}' _tmp/factory/j1/brief.md; a=$?; echo three >> "$X/x"; git -C "$X" commit -qam 又加; FAC_NEW_SCOPE=又加了打印 bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; b=$?
[ "$a$b" = 00 ] && grep -q 范围又变了 _tmp/factory/bypass.tsv; ok "任务书写上次审到哪个提交；同一分支再说范围变了，记一笔绕闸" $?
# 范围变了一节只留最新一份，别的字（时限那行）不动（负向核对：去掉追加前的去重，这里攒成 2 节，红）
grep -c '^## 这轮范围变了' _tmp/factory/j1/brief.md > "$T/scopes"; grep -q '新加了：又加了打印。' _tmp/factory/j1/brief.md && ! grep -q '新加了：加了导出。' _tmp/factory/j1/brief.md && grep -q '^时限：' _tmp/factory/j1/brief.md && [ "$(cat "$T/scopes")" = 1 ]; r=$?; ok "任务书里“这轮范围变了”只留最新一份，不再每派一次攒一节（$(cat "$T/scopes") 节）" $r
mk rv one; RV="$T/r/_tmp/wt-rv"; om="$(git rev-parse origin/main)"; for t in 1 2 3; do printf 'factory-rv\t2001-01-0%sT00:00:00Z\tj1\tNO\tx\t%s\n' $t "$om" >> _tmp/factory/reviews.tsv; done
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; a=$?; printf 'factory-rv\t2001-01-09T00:00:00Z\tj1\t\t\t%s\n' "$(git -C "$RV" rev-parse HEAD)" >> _tmp/factory/reviews.tsv
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; b=$?; sleep 1; git -C "$RV" commit -q --amend --reset-author --no-edit; bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; c=$?
[ "$a" = 0 ] && [ "$b" -ne 0 ] && [ "$c" -ne 0 ]; ok "同名分支合进主线的那几轮不算；没合的照算（报告里没写结论的也算），改署名也不清零（${a}${b}${c}）" $?
# 上一代：x1 审过判 NO，改成 x2 判 YES，x2 压成一个提交进了主线（简化：x2 不是主线的祖先、内容全在主线上）；x1 的内容不在主线
x1="$(git -C "$RV" commit-tree -p "$om" -m x1 "$(git -C "$RV" rev-parse 'HEAD^{tree}')")"; x2="$(git commit-tree -p "$om" -m x2 "$om^{tree}")"; ! git merge-base --is-ancestor "$x2" "$om" || bad+="x2 不该是主线的祖先 "
printf 'factory-rv\t2001-01-10T00:00:00Z\tj1\tNO\tx\t%s\nfactory-rv\t2001-01-11T00:00:00Z\tj1\tYES\tx\t%s\n' "$x1" "$x2" >> _tmp/factory/reviews.tsv
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; a=$?; printf 'factory-rv\t%s\tj1\tNO\tx\t%s\n' "$(date -u +%FT%TZ)" "$x1" >> _tmp/factory/reviews.tsv; sleep 1; printf '%s\tv\tfactory-rv\t0\t0\t0\n' "$(date -u +%FT%TZ)" >> _tmp/factory/landed.tsv; sleep 1
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; b=$?; [ "${a}${b}" = 00 ]; ok "上一代压成一个提交合进去（头一轮的提交不在主线）、或用 fac land 合过，以前那几轮都不算（${a}${b}）" $?
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 目标还没说清; ok "新项目没说清目标不派作者" $?
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; echo '猜的：要网页版' >> .factory/goal.md; commit_factory
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" '没定：猜的：要网页版'; ok "目标里还有猜的不派作者" $?
sed '$d' .factory/goal.md > "$T/g" && mv "$T/g" .factory/goal.md; commit_factory; bash "$F" goal >/dev/null; ok "目标写清楚了放行" $?
mkdir -p _tmp/factory/d1 _tmp/factory/j3; cp _tmp/factory/j1/brief.md _tmp/factory/d1/; { echo 方案审：d1; cat _tmp/factory/j1/brief.md; } > _tmp/factory/j3/brief.md
FAKE_SAY='结论：NO' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" '结论是：NO'; ok "方案没过审不派作者" $?
FAKE_SAY='结论：YES' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; ok "方案过了审就派" $?
# 每派一次发一个新的轮次令牌，收结果只认同一令牌的（负向核对：round_result 退回按目录时间挑最新的 out，这两条红；旧目录里先新建一个文件，目录时间才会变）
FAKE_RC=3 bash "$F" run enga d1 "$X" 60 设计 >/dev/null 2>&1; echo 迟到的旧进程写的 > _tmp/factory/d1/out-engb/late.txt; bash "$F" run engb j3 "$X" 60 作者 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '方案审 d1 的结论是：还没有'; ok "上一轮的报告、rc 留在别的 out 目录（哪怕改得更晚），不算这一轮的：这一轮没跑完就是还没有结论" $?
FAKE_SAY=$'轮次：r0-别的轮\n结论：YES' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '方案审 d1 的结论是：判不了'; ok "报告里写着别的轮的令牌：不算这一轮的，记判不了" $?
FAKE_SAY='结论：YES' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1
sed 's/^方案审：.*/方案审：无/' _tmp/factory/j3/brief.md > "$T/b" && cp "$T/b" _tmp/factory/j3/brief.md; mv .factory/goal.md "$T/goal"; commit_factory; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; ok "老项目没写目标、没有难回头的决定，照常派" $?
rm _tmp/factory/tally.jsonl; FAC_NO_GOAL=做样子 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1; a=$?; bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1; [ $? -ne 0 ] && [ $a = 0 ]; ok "放行过一次，不等于以后都放行" $?; mv "$T/goal" .factory/goal.md; commit_factory
FAKE_SAY='结论：YES，但没查完' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; echo 方案审：d1 > _tmp/factory/j3/brief.md; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; [ $? -ne 0 ]; ycr=$?; # 需求评审：排过版本的项目，作者任务书点了 issue 编号的，编号得在 .factory/versions.md 的需求评审表里、结论不是“不采纳”；打开的 issue 没评审的 fac health 报出来
export FAC_FACTORY_MISMATCH='自检这一段改 .factory/versions.md 不提交，只看需求评审闸'
IV=.factory/versions.md; mkdir -p _tmp/factory/iv; ivb() { printf '# 任务\n资源：cpu=0.1 mem=0.1。\n%s\n' "$1" > _tmp/factory/iv/brief.md; }
ivr() { bash "$F" run engb iv "$X" 60 作者 > "$T/o" 2>&1; }
export FAKE_ISSUES=$'1\n2\n3\n5'   # 任务书里光写 #数字 的，gh 可用时得是本仓库打开的 issue 才算：这一段让 1、2、3、5 开着
ivb '修 #2'; ivr; a=$?; FAKE_ISSUES=$'1\n2' bash "$F" health 2>/dev/null | grep -q 还没评审; b=$?
cat > "$IV" <<'E'
# 版本规划
| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 住户能报修 | 1 | S1 走通 | 在做 |

## 需求评审
没有新需求也留着这张表。

| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 |
|---|---|---|---|---|
| issue #1 | 要导出 | 采纳 | 目标里有 | v1 |
| issue #3 | 要评分 | 不采纳 | 目标里不评分 | 不进 |

## 不放进任何版本的
无

## 告诉用户
没回
E
ivb '导出，不提编号'; ivr; c=$?; ivb '修 #1'; ivr; d=$?; tb="$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)"
ivb '修 #2'; ivr; e=$?; r="$(cat "$T/o")"; has "$r" '#2 还没评审' && has "$r" 排版本; f=$?
ivb '修 #3'; ivr; g=$?; has "$(cat "$T/o")" '#3 不采纳'; h=$?
ivb '做 #1、#2'; ivr; i=$?; [ "$tb" = "$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)" ]; j=$?
[ $a = 0 ] && [ $b -ne 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e -ne 0 ] && [ $f = 0 ] && [ $g -ne 0 ] && [ $h = 0 ] && [ $i -ne 0 ] && [ $j = 0 ]; ok "需求评审闸：没排版本的项目、任务书不提编号的不受影响；提了采纳的放行，没评审的、不采纳的不派，也不记派工（${a}${b}${c}${d}${e}${f}${g}${h}${i}${j}）" $?
# 编号怎么认：issue #N、issue N 一定算；别的 #数字，gh 可用时 N 是本仓库打开的 issue 才算（这里开着 1、2、3、5），gh 查不到就都不算；拦下时说明规则
ivb '第 #8 步'; ivr; k=$?; ivb '修 issue #8'; ivr; l=$?; r="$(cat "$T/o")"; has "$r" '#8 还没评审' && has "$r" '编号怎么认'; m=$?; ivb '修 issue 9'; ivr; p=$?; has "$(cat "$T/o")" '#9 还没评审'; q=$?
FAKE_GH_DOWN=1 ivb '修 #2'; FAKE_GH_DOWN=1 ivr; s=$?
[ $k = 0 ] && [ $l -ne 0 ] && [ $m = 0 ] && [ $p -ne 0 ] && [ $q = 0 ] && [ $s = 0 ]; ok "任务书里的编号：issue #N、issue N 一定算；别的 #数字（如“第 #8 步”），gh 可用时 N 是本仓库打开的 issue 才算；拦下时说明规则（${k}${l}${m}${p}${q}${s}）" $?
# 别的仓库名、别的仓库 issue 网址、前面紧挨“上游”的编号不算本仓库需求；本仓库照旧拦；gh 不可用这条路也一样
# （负向核对：brief_issue_numbers 去掉上游/别的仓库名/网址排除，前两组红；reviewed 不看来源里的仓名，来源表那条红）
exbad=""
for b in '上游 issue #2' '上游 issue 2' '上游 #2' '别的仓库/fac#2' '别的仓库名#2' 'other/repo#2' 'https://github.com/other/repo/issues/2' '[issue #2](https://github.com/other/repo/issues/2)'; do
  ivb "$b"; ivr; [ $? = 0 ] || exbad="$exbad [$b]"
done
ivb '修 issue #8'; FAC_GH_DOWN_BAD=""; ivr; [ $? != 0 ] && has "$(cat "$T/o")" '#8 还没评审'; exown=$?
for b in '上游 issue #8' '别的仓库/fac#8' 'https://github.com/other/repo/issues/8' '[issue #8](https://github.com/other/repo/issues/8)'; do
  ivb "$b"; FAKE_GH_DOWN=1 ivr; [ $? = 0 ] || exbad="$exbad [down $b]"
done
ivb '见 https://github.com/our/repo/issues/8'; FAC_ISSUE_REPO=our/repo ivr; [ $? != 0 ] && has "$(cat "$T/o")" '#8 还没评审'; exurl=$?
# 评审表来源一栏别的仓库的编号也不算评审过：另起一行 other/repo#8（不改已有 #1/#3）
LC_ALL=C awk '{print} /^\| issue #3 \|/{print "| other/repo#5 | 外仓的 | 采纳 | 不算 | v1 |"}' "$IV" > "$T/ivrow" && cp "$T/ivrow" "$IV"
ivb '修 #5'; ivr; [ $? != 0 ] && has "$(cat "$T/o")" '#5 还没评审'; extab=$?
LC_ALL=C awk '!/^\| other\/repo#5 \|/' "$IV" > "$T/ivrow" && cp "$T/ivrow" "$IV"
[ -z "$exbad" ] && [ $exown = 0 ] && [ $exurl = 0 ] && [ $extab = 0 ]; r=$?; [ $r = 0 ] || echo "--别的仓库编号 $exbad own=$exown url=$exurl tab=$extab--"
ok "任务书/评审表里的编号：别的仓库名、别的仓库 issue 网址、前面紧挨“上游”的不算本仓库需求；本仓库的照旧拦；gh 不可用也照这条 $exbad" $r
FAC_NO_INTAKE=用户当面要的 ivb '修 #2'; FAC_NO_INTAKE=用户当面要的 ivr; a=$?; grep -q $'\t需求没评审\tiv\t用户当面要的$' _tmp/factory/bypass.tsv; b=$?
FAC_URGENT=用户付不了款 ivb '修 #2'; FAC_URGENT=用户付不了款 ivr; c=$?; grep -q $'\t需求没评审\tiv\t急：用户付不了款$' _tmp/factory/bypass.tsv; d=$?
LC_ALL=C awk '{print} /^\| issue #3 \|/{print "| issue #3 | 要评分 | 改了再用 | 先做打分 | v2 |"}' "$IV" > "$T/ivrow" && cp "$T/ivrow" "$IV"; ivb '修 #3'; ivr; e=$?
bash "$F" gates > "$T/o2" 2>&1; grep -qE $'^需求\t1\t0\t1\t' "$T/o2"; g=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $g = 0 ]; ok "需求评审闸：写了理由、急修能过并进 bypass.tsv，fac gates 算得出；同一编号重评另起一行的，最后一行算（${a}${b}${c}${d}${e}${g}）" $?
bash "$F" health > "$T/h0" 2>&1; r0=$?; FAKE_ISSUES=$'1\n2' bash "$F" health > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '有 1 条需求还没评审：#2，先回到排版本'; b=$?
FAKE_GH_DOWN=1 FAKE_ISSUES=$'1\n2' bash "$F" health > "$T/o" 2>&1; c=$?; ! has "$(cat "$T/o")" 还没评审; d=$?
mv "$T/bin/gh" "$T/bin/gh.off"; FAKE_ISSUES=$'1\n2' bash "$F" health > "$T/o" 2>&1; e=$?; mv "$T/bin/gh.off" "$T/bin/gh"; ! has "$(cat "$T/o")" 还没评审; f=$?
FAKE_ISSUES=1 bash "$F" health > "$T/o" 2>&1; ! has "$(cat "$T/o")" 还没评审; g=$?
[ $a = "$r0" ] && [ $c = "$r0" ] && [ $e = "$r0" ] && [ $b = 0 ] && [ $d = 0 ] && [ $f = 0 ] && [ $g = 0 ]; ok "fac health：排了版本的项目，打开的 issue 没进需求评审表的报出来；gh 报错、没装就跳过，退出码不变；都评审过的不报（${a}${c}${e}${r0}${b}${d}${f}${g}）" $?
LC_ALL=C awk '{print} /^\| issue #3 \| 要评分 \| 改了再用/{print "| issue #5 | 要打印 | 待评审 | 占位，还没定 | — |"}' "$IV" > "$T/ivrow" && cp "$T/ivrow" "$IV"; tb="$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)"; ivb '修 #5'; ivr; a=$?; has "$(cat "$T/o")" '#5 结论是“待评审”'; b=$?
FAKE_ISSUES=$'5' bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '有 1 条需求还没评审：#5'; c=$?; [ "$tb" = "$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)" ]; d=$?
[ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok "评审表里结论是占位的（待评审）不算评审过：不派、不记派工，fac health 照样报（${a}${b}${c}${d}）" $?
# fac health：登记了远程场所时，点名没接 --probe 的工人启动脚本（负向核对：去掉 health 里那段，这条红）
EQ="$HOME/.config/factory/engines"; mkdir -p "$EQ"; printf '#!/usr/bin/env bash\nexit 0\n' > "$EQ/engq"; printf '#!/usr/bin/env bash\n[ "$1" = --probe ] && exit 0\nexit 0\n' > "$EQ/engp"; chmod +x "$EQ/engq" "$EQ/engp"
hq=0; [ -s "$HOME/.config/factory/hosts" ] || { echo "qhost 127.0.0.1" > "$HOME/.config/factory/hosts"; hq=1; }
FAC_ENGINES=engq,engp bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '工人 engq 的启动脚本没接 --probe'; a=$?; has "$(cat "$T/o")" '工人 engp'; b=$?
[ $hq = 1 ] && rm -f "$HOME/.config/factory/hosts"; FAC_ENGINES=engq bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '没接 --probe'; c=$?; [ $hq = 1 ] || c=1
rm -f "$EQ/engq" "$EQ/engp"; [ $a = 0 ] && [ $b != 0 ] && [ $c != 0 ]; ok "fac health 点名没接 --probe 的工人：有远程场所才说，接了的不说（${a}${b}${c}）" $?
# 在工作树里跑 fac health：主检出没有 .factory/versions.md（.factory 是这条分支才加的）、工作树里有，读工作树那份，没评审的照报；主检出有的以它为准（负向核对：去掉 pfile 的回退，前半不报，红）
bash "$F" wt ivw >/dev/null 2>&1; mkdir -p _tmp/wt-ivw/.factory; mv "$IV" _tmp/wt-ivw/.factory/versions.md
FAKE_ISSUES=$'5' bash "$F" health > "$T/h0" 2>&1; r0=$?; (cd _tmp/wt-ivw && FAKE_ISSUES=$'5' bash "$F" health > "$T/o" 2>&1); a=$?; has "$(cat "$T/o")" '有 1 条需求还没评审：#5'; b=$?
sed 's/| 待评审 |/| 采纳 |/' _tmp/wt-ivw/.factory/versions.md > "$IV"; FAKE_ISSUES= bash "$F" health > /dev/null 2>&1; r1=$?   # 主检出的 .factory 这时有没提交的文件，项目配置闸会让 health 非零：基准在同一状态下另取
(cd _tmp/wt-ivw && FAKE_ISSUES=$'5' bash "$F" health > "$T/o" 2>&1); c=$?; has "$(cat "$T/o")" '还没评审：#5'; d=$?
git worktree remove --force _tmp/wt-ivw; git branch -qD factory/ivw
[ $a = "$r0" ] && [ $b = 0 ] && [ $c = "$r1" ] && [ $d -ne 0 ]; ok "fac health 在工作树里跑：主检出没有 .factory/versions.md（这条分支才加的）就读工作树那份，没评审的照报；主检出有的以它为准（${a}${r0}${b}${c}${d}）" $?
# FAC_SCOPE 指向共享范围表：doing/cur_ver（fac trial 选哪版）和需求评审都读那一份；显式指到不存在的文件要报读不到，不能当没排版本跳过
# （负向核对：scope_file 不认 FAC_SCOPE，或哪个入口还在直接 pfile versions.md，前两条红；scope_require 去掉，后三条红）
mkdir -p shared _tmp/factory/sciv
cat > shared/scope.md <<'E'
# 版本规划

| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| vC | 住户能导出记录 | 7 | S1 走通 | 在做 |

## 需求评审
没有新需求也留着这张表。

| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 |
|---|---|---|---|---|
| issue #7 | 要导出 | 采纳 | 目标里有 | vC |
E
printf 'FAC_SCOPE=shared/scope.md\n' > .factory/config
bash "$F" trial > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" 'trial/vC.md'; b=$?
printf '# 任务\n资源：cpu=0.1 mem=0.1。\n修 #7\n' > _tmp/factory/sciv/brief.md
bash "$F" run engb sciv "$X" 60 作者 > "$T/o2" 2>&1; c=$?
printf 'FAC_SCOPE=shared/no.md\n' > .factory/config
bash "$F" trial > "$T/o" 2>&1; d=$?; has "$(cat "$T/o")" '范围表' && has "$(cat "$T/o")" '读不到（FAC_SCOPE=shared/no.md）'; e=$?
bash "$F" run engb sciv "$X" 60 作者 > "$T/o" 2>&1; f=$?; has "$(cat "$T/o")" '读不到（FAC_SCOPE=shared/no.md）'; g=$?
bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '读不到（FAC_SCOPE=shared/no.md）'; h=$?
rm -f .factory/config; rm -rf shared _tmp/factory/sciv
[ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d -ne 0 ] && [ $e = 0 ] && [ $f -ne 0 ] && [ $g = 0 ] && [ $h = 0 ]; ok "FAC_SCOPE 指向共享范围表：选版本和需求评审都读它；指到不存在的文件，trial、派工、health 都报读不到（${a}${b}${c}${d}${e}${f}${g}${h}）" $?
unset FAKE_ISSUES FAC_FACTORY_MISMATCH
rm -f "$IV"; rm -rf _tmp/factory/iv
[ "$ycr" = 0 ]; ok "有条件的 YES 不算 YES" $?
FAKE_SLEEP=4 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & i=0; while [ ! -s _tmp/factory/running/j1-engb ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done   # 等它登记上（最多 5 秒）再查，不固定睡 3 秒
# 替身工人还睡 4 秒（原来 6 秒）：这件活得活到下一行那次派工查完，短了那条就是空过
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" 同名活正在跑; ok "同名活不重复派" $?; wait

