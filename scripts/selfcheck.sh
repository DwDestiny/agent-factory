#!/usr/bin/env bash
# 工厂 skill 自检：先查文字（够不够通用、引用断没断、入口长不长），再在一次性仓库里跑闸门。不联网、不跑真工人。
# 改了 skill 里任何文件都跑一遍：fac selfcheck
set -u
# 外面带进来的 FAC_ 变量先全清掉（派工环境里有 FAC_NO_VERIFIER 这类绕闸的，留着自检会误红）：下面用到的都是自己设的
unset ${!FAC_@}
H="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"; bad=0; n=0
# nvm 装好的 node 不一定在 PATH（非交互 shell 不读 ~/.bashrc）；安装测试要跑真 install.mjs，补一串通用 nvm 路径
if ! command -v node >/dev/null 2>&1; then for nd in "$HOME"/.nvm/versions/node/*/bin; do [ -x "$nd/node" ] && PATH="$nd:$PATH" && break; done; export PATH; fi
ok() { n=$((n+1)); if [ "$2" = 0 ]; then echo "  过 $1"; else echo "  没过 $1"; bad=1; fi; }   # 标签里带命令替换的，先把退出码存进变量再 ok，不然命令替换会把它冲成自己的退出码，这条永远绿
has() { grep -q -- "$2" <<<"$1"; }
touch_rel() { local off="$1"; shift; python3 -c 'import os,sys,time; t=time.time()+float(sys.argv[1]); [os.utime(p,(t,t)) for p in sys.argv[2:]]' "$off" "$@"; }

echo "== 文字"
b4="$(grep -rnE '(^|[^a-z_])(mapfil[e]|readarra[y])([^a-z_]|$)|declar[e] -A|loca[l] -n ' "$H/fac" "$H/scripts" "$H/.agents/skills" --include=fac --include=*.sh --include=ctl 2>/dev/null | grep -v selfcheck.sh)"; [ -z "$b4" ]; ok "不用 macOS 自带 bash 3.2 没有的写法（mapfile、关联数组）$b4" $?
gt="$(grep -rnE '(^|[^a-z_-])tac([^a-z_]|$)|sed -i( |$)|touch -d ' "$H/fac" "$H/scripts" "$H/.agents/skills" --include=fac --include=*.sh --include=ctl 2>/dev/null | grep -v 'grep -rnE')"; [ -z "$gt" ]; ok "不用 macOS 不认的 GNU 写法（tac、不带后缀的 sed -i、touch -d）$gt" $?
bash -n "$H/fac" && bash -n "$H/scripts/fac" && bash -n "$H/scripts/update.sh" && bash -n "$H/scripts/verify-check.sh" && ( for e in "$H"/scripts/engines/*; do [ -x "$e" ] || continue; bash -n "$e" || exit 1; done ); ok "fac 语法" $?
bash -n "$H/.agents/skills/verify-factory/ctl"; ok "验收 skill 的 ctl 过 bash -n" $?
[ -d "$H/.agents/skills/verify-factory" ] && bash "$H/scripts/verify-check.sh" "$H/.agents/skills/verify-factory" >/dev/null 2>&1; ok "本仓库这份 verify-factory 过 verify-check 结构体检" $?
mb="$(python3 - "$H" <<'PYMB'
import os,re,sys
root=sys.argv[1]; out=[]
pat=re.compile(r"\b(grep|sed|awk)\b.*(?<!!)\[[^\]\s\"$]*[^\x00-\x7f][^\]\s\"$]*\]")
for dp,ds,fs in os.walk(os.path.join(root,"scripts")):
    for fn in fs:
        p=os.path.join(dp,fn)
        if not (fn.endswith(".sh") or fn=="fac"): continue
        for i,l in enumerate(open(p,encoding="utf-8",errors="replace"),1):
            if "PYMB" in l or l.lstrip().startswith("#"): continue
            if pat.search(l): out.append("{}:{}".format(os.path.relpath(p,root),i))
print(" ".join(out))
PYMB
)"; [ -z "$mb" ]; ok "grep/sed/awk 的方括号里不放全角字符（macOS 的 BSD 工具按字节认）$mb" $?
[ "$(wc -c < "$H/SKILL.md")" -le 9000 ]; ok "SKILL.md 不超过 9000 字节" $?
trial="$(cd "$H" && cat references/trial.md assets/templates/trial.md assets/templates/brief-trial.md | wc -c)"   # 发版前体验单独算：发版前才读
issue="$(wc -c < "$H/references/issue.md")"   # 提 issue 的指引也单独算：出了毛病才读
total="$(( $(cat "$H"/SKILL.md "$H"/references/*.md "$H"/assets/templates/*.md | wc -c) - trial - issue ))"
[ "$total" -le 48000 ]; ok "文字总量 $total 字节，不超过 48000（超了先删，别调高）" $?
plan="$(cat "$H"/references/plan/*.md "$H"/assets/templates/plan/*.md | wc -c)"   # 开工前几步单独算：用到才读，不占开发那份的额度
[ "$plan" -le 16000 ]; ok "开工前几步的文字 $plan 字节，不超过 16000（超了先删，别调高）" $?
[ "$trial" -le 3200 ]; ok "发版前体验的文字 $trial 字节，不超过 3200（超了先删，别调高）" $?
[ "$issue" -le 1600 ]; ok "提 issue 的指引 $issue 字节，不超过 1600" $?
# 通用性：skill 里不许出现本机工厂项目的名字。名单从登记的项目目录现取，skill 里不写死
names="$(find "$HOME/work" -maxdepth 3 -type d -name .factory 2>/dev/null | xargs -r -n1 dirname | xargs -r -n1 basename; cat "$HOME/.config/factory/project-terms" 2>/dev/null)"
hit=""; while read -r t; do [ -n "$t" ] && hit+="$(grep -rnIiF --exclude-dir=.git --exclude-dir=_tmp --exclude=README.md -- "$t" "$H" | cut -c1-120)"; done <<<"$names"
[ -z "$hit" ]; ok "没有项目专属的名字 $hit" $?
miss=""; for p in $(grep -rohE '(references|scripts|assets)/[a-z/-]+\.(md|sh)' "$H" --include=*.md --exclude-dir=_tmp | sort -u); do [ -e "$H/$p" ] || miss+="$p "; done
[ -z "$miss" ]; ok "引用的文件都在 $miss" $?
miss=""; for c in $(grep -rohE 'fac [a-z]+' "$H" --include=*.md --exclude-dir=_tmp | awk '{print $2}' | sort -u); do grep -qE "^([a-z]+\|)*$c(\|[a-z]+)*\)" "$H/scripts/fac" || [ "$c" = selfcheck ] || miss+="$c "; done
[ -z "$miss" ]; ok "文里写的 fac 命令都存在 $miss" $?
# 自检开头先把外面带进来的 FAC_ 变量全清掉：派工环境里有 FAC_NO_VERIFIER 这类绕闸的，留着会误红（负向核对：拿掉那行 unset，这条红）
sed -n '1,8p' "$H/scripts/selfcheck.sh" | grep -q '^unset \${!FAC_@}'; ok "自检开头把 FAC_ 开头的变量全清掉，外面带来的绕闸变量不让自检误红" $?

! grep -hoE '(src="|\]\()https?://[^")]*' "$H/README.md" "$H/README.en.md" | LC_ALL=C grep -q '[^ -~]' && head -30 "$H/README.md" | grep -q '^npx ' && head -30 "$H/README.en.md" | grep -q '^npx '; ok "README 图片地址没夹中文，安装命令在最前面" $?

# 标准 skill 结构：正文 SKILL.md，脚本进 scripts/，流程进 references/，模板和图片进 assets/
miss=""; for p in "$H"/*; do case "${p##*/}" in SKILL.md|README*.md|AGENTS.md|CHANGELOG.md|NOTICE.md|LICENSE|package.json|fac|scripts|references|assets|agents|_tmp) ;; *) [ -L "$p" ] || miss+="${p##*/} ";; esac; done
[ -z "$miss" ]; ok "根目录没有乱放的东西 $miss" $?

# macOS 自带的 bash 3.2 会把紧跟在变量后面的中文当成变量名：$名（ 要写成 ${名}（
hit="$(cd "$H/scripts" && LC_ALL=C grep -nE '\$[A-Za-z_][A-Za-z0-9_]*[^[:print:][:space:]]' fac *.sh release engines/* box/* drivers/*.sh 2>/dev/null | grep -v -e '^[^:]*:[0-9]*:[[:space:]]*#' -e '\.md:' -e "LC_ALL=C grep" | cut -c1-60)"; [ -z "$hit" ]; ok "变量后面紧跟中文的都加了花括号 $hit" $?
grep -q '"darwin"' "$H/package.json" && grep -q darwin "$H/scripts/install.mjs"; ok "安装配置和说明里支持的系统一致" $?
hit="$(python3 - "$H" <<'PYX'
import os,re,sys
root=sys.argv[1]
files=[os.path.join(root,"fac"),os.path.join(root,"scripts","fac"),os.path.join(root,"scripts","release")]
sroot=os.path.join(root,"scripts")
for dp,ds,fs in os.walk(sroot):
    for fn in fs:
        p=os.path.join(dp,fn)
        rel=os.path.relpath(p,root)
        if fn.endswith(".sh") or os.path.dirname(rel).endswith(("engines","box")):
            files.append(p)
maptoken="map"+"file"; readtoken="read"+"array"; tactoken="ta"+"c"
bash4=re.compile(r"\b(?:{}|{})\b|\b(?:declare|local)\s+-[A-Za-z]*A".format(maptoken,readtoken))
tacpat=re.compile(r"\b{}\b".format(tactoken))
sedbad=re.compile(r"\bsed\b[^|;#]*\s-i(?:\s|$)|\bsed\b[^|;#]*--in-place")
out=[]
seen=set()
for p in files:
    if p in seen or not os.path.isfile(p):
        continue
    seen.add(p)
    try:
        lines=open(p,encoding="utf-8",errors="replace").read().splitlines()
    except OSError:
        continue
    for i,line in enumerate(lines,1):
        if "grep " in line or line.lstrip().startswith("#"):   # 守卫和注释里本来就写着这些词，查的是真在用的
            continue
        if bash4.search(line) or tacpat.search(line) or sedbad.search(line):
            out.append("{}:{}:{}".format(os.path.relpath(p,root),i,line[:80]))
print("\n".join(out))
PYX
)"; [ -z "$hit" ]; ok "脚本不用 bash4 才有或 macOS 没有的写法 $hit" $?
python3 - "$H/scripts/selfcheck.sh" <<'PY'
import sys
needle = 'p' + 'kill'
lines = [(i, x.rstrip()) for i, x in enumerate(open(sys.argv[1], encoding='utf-8'), 1) if needle in x]
for i, x in lines:
    print('{}:{}'.format(i, x))
sys.exit(1 if lines else 0)
PY
ok "自检只按记下的进程号收尾" $?
grep -q 'poll or 60' "$H/scripts/pump.py" && grep -q 'min(poll, 60)' "$H/scripts/pump.py"; ok "泵兜底节拍是六十秒" $?
! grep -qE 'place_fails|^[[:space:]]*have[[:space:]]*=|st\["dispatched"\]' "$H/scripts/pump.py"; ok "泵里没有死代码字段" $?

echo "== 闸门"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" GIT_CONFIG_GLOBAL="$T/gitconfig"; unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL; unset FAC_FORGE FAC_CHECK FAC_ACCEPT FAC_MAX_REVIEWS FAC_EXTRA_REVIEW FAC_NO_ACCEPT FAC_SKIP_SWEEP_GATE FAC_FIX_MAIN FAC_HOST FAC_BASE FAC_ENGINES
export FAC_NO_QUEUE=1   # 替身不占资源，机器忙时也别排队
unset CLAUDECODE FAC_INVOKED XDG_CONFIG_HOME FAC_HOME FAC_SELF_LOCAL FAC_LEAD FAC_LOCAL_RUN FAC_WORKER_ROLE FAC_COMMANDS CLAUDE_CONFIG_DIR; EN="$HOME/.config/factory/engines"
mkdir -p "$EN" "$XDG_RUNTIME_DIR" "$T/bin"
git config --global user.name t; git config --global user.email t@example.invalid; git config --global init.defaultBranch main
# 替身：资源组直接执行；工人按 $FAKE_RC 退出并写报告；gh 的主线结论由 $FAKE_MAIN 给
cat > "$T/bin/systemd-run" <<'E'
#!/usr/bin/env bash
while [ "$1" != -- ]; do shift; done; shift; exec "$@"
E
printf '#!/bin/sh\nexit 0\n' > "$T/bin/systemctl"
# 调度会探本机网络；自检全程不联网，先放一进去就失败的 curl。场所盘点段落用 PB/curl 覆盖它
printf '#!/bin/sh\nprintf 000; exit 7\n' > "$T/bin/curl"
cat > "$T/bin/gh" <<'E'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'   # 仓库设置的形状照 gh api 的真输出
case "$*" in "run list -b main"*) echo "$FAKE_MAIN abc1234";; "api repos/{owner}/{repo}") echo "${FAKE_REPO:-$R}";; *) echo 0;; esac
E
cat > "$EN/engb" <<'E'
#!/usr/bin/env bash
sleep "${FAKE_SLEEP:-0}"; printf '报告 %s\n%s\n' $RANDOM "${FAKE_SAY:-}" > "$3/stdout.txt"; cp "$2" "$3/got.md"
[ -n "${FAKE_VERDICT:-}" ] && { mkdir -p "$1/_tmp/evidence"; echo "$FAKE_VERDICT" > "$1/_tmp/evidence/verdict"; [ -n "${FAKE_NOEV:-}" ] || echo 截图 > "$1/_tmp/evidence/1.txt"; [ -n "${FAKE_REAL:-}" ] && echo "$FAKE_REAL" > "$1/_tmp/evidence/must-real.txt"; }
 echo "坏在这里" > "$3/stderr.txt"; echo "${FAKE_RC:-0}" > "$3/rc"; exit "${FAKE_RC:-0}"
E
cp "$EN/engb" "$EN/enga"; chmod +x "$T"/bin/* "$EN"/*; export FAC_ENGINES="enga engb"; export PATH="$T/bin:$PATH"
git init -q --bare "$T/o.git"; git clone -q "$T/o.git" "$T/r" 2>/dev/null; cd "$T/r" || exit 2
echo a > a; echo _tmp/ > .gitignore; echo .factory/ >> .gitignore; mkdir -p .agents/skills/verify-x/features; printf -- '---\nname: verify-x\ndescription: 验收 x\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-x/SKILL.md; printf '# 功能地图\n- [下单](order.md)\n' > .agents/skills/verify-x/features/README.md; printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-x/features/order.md; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
F="$H/fac"; bash "$F" init >/dev/null; mkdir -p .factory _tmp/factory/j1; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/j1/brief.md; date +%s > _tmp/factory/last-sweep
mk() { bash "$F" wt "$1" >/dev/null 2>&1; echo "$2" > "_tmp/wt-$1/$1"; git -C "_tmp/wt-$1" add -A; git -C "_tmp/wt-$1" commit -qm "$1"; }
mk x one; X="$T/r/_tmp/wt-x"; echo 正文 > "$T/body"

bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; ok "第一轮审查放行" $?
FAKE_RC=3 bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" 坏在这里; ok "工人失败时打出原因" $?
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
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; echo '猜的：要网页版' >> .factory/goal.md
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" '没定：猜的：要网页版'; ok "目标里还有猜的不派作者" $?
sed '$d' .factory/goal.md > "$T/g" && mv "$T/g" .factory/goal.md; bash "$F" goal >/dev/null; ok "目标写清楚了放行" $?
mkdir -p _tmp/factory/d1 _tmp/factory/j3; cp _tmp/factory/j1/brief.md _tmp/factory/d1/; { echo 方案审：d1; cat _tmp/factory/j1/brief.md; } > _tmp/factory/j3/brief.md
FAKE_SAY='结论：NO' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" '结论是：NO'; ok "方案没过审不派作者" $?
FAKE_SAY='结论：YES' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; ok "方案过了审就派" $?
sed 's/^方案审：.*/方案审：无/' _tmp/factory/j3/brief.md > "$T/b" && cp "$T/b" _tmp/factory/j3/brief.md; mv .factory/goal.md "$T/goal"; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; ok "老项目没写目标、没有难回头的决定，照常派" $?
rm _tmp/factory/tally.jsonl; FAC_NO_GOAL=做样子 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1; a=$?; bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1; [ $? -ne 0 ] && [ $a = 0 ]; ok "放行过一次，不等于以后都放行" $?; mv "$T/goal" .factory/goal.md
FAKE_SAY='结论：YES，但没查完' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; echo 方案审：d1 > _tmp/factory/j3/brief.md; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; [ $? -ne 0 ]; ok "有条件的 YES 不算 YES" $?
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" 同名活正在跑; ok "同名活不重复派" $?; wait

# 开工前几步：只报告，不拦。这时 .factory/goal.md 已经写全
echo "== 开工前几步"
PL=.factory/plan; bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '下一步：/factory-define'; ok "什么都没做时，从定义业务开始" $?
bash "$F" stage skip define > "$T/o" 2>&1; a=$?; bash "$F" stage skip 没这步 理由 >/dev/null 2>&1; b=$?; bash "$F" stage 没这步 >/dev/null 2>&1; c=$?; [ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ ! -e $PL/skip.tsv ]; ok "跳过要写理由，步骤名敲错会报错" $?
bash "$F" stage skip define 老板定了 不用分析 >/dev/null; CLAUDE_CONFIG_DIR="$T/cmd0" bash "$F" commands --帮助 >/dev/null 2>&1 && bad=1; bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '跳过：老板定了 不用分析' && has "$(cat "$T/o")" '下一步：/factory-map'; ok "跳过一步，接着下一步；可选的不催" $?
awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$H/assets/templates/plan/versions.md" > .factory/versions.md
ins() { LC_ALL=C awk -v h="$1" -v l="$2" '{print} $0==h{print l}' $PL/$3.md > "$T/s" && cp "$T/s" $PL/$3.md; }
bads=""; for s in define worth map design; do t="$H/assets/templates/plan/$s.md"; cp "$t" $PL/$s.md; bash "$F" stage $s >/dev/null 2>&1 && bads+="${s}没填也过 "
  awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$t" > $PL/$s.md
  [ $s = map ] && { bash "$F" stage map >/dev/null 2>&1 && bads+="泳道图没放图也过 "; awk '{print} /^## 泳道图$/{print "![现在](now.png)"}' $PL/map.md > "$T/s" && cp "$T/s" $PL/map.md; bash "$F" stage map >/dev/null 2>&1 && bads+="图片文件不在也过 "; : > $PL/now.png; bash "$F" stage map >/dev/null 2>&1 && bads+="空图片也过 "; echo x > $PL/now.png; ins '## 泳道图' '![以后](later.png)' map; bash "$F" stage map >/dev/null 2>&1 && bads+="两张图缺一张也过 "; echo x > $PL/later.png; bash "$F" stage map >/dev/null 2>&1 && bads+="场景没编号也过 "; ins '## 场景' '| S1 | x | x | x |' map; }
  [ $s = design ] && { ins '## 系统和模块' '```mermaid\nflowchart LR\n  A --> B\n```' design; bash "$F" stage design >/dev/null 2>&1 && bads+="没页面流程图也过 "; ins '## 页面和流程' '```mermaid\nflowchart LR\n  A --> B\n```' design; }
  bash "$F" stage $s >/dev/null 2>&1 || bads+="${s}填了不过 "
  echo '待定：这条' >> $PL/$s.md; bash "$F" stage $s >/dev/null 2>&1 && bads+="${s}待定也过 "; sed '$d' $PL/$s.md > "$T/s" && cp "$T/s" $PL/$s.md; done
mv .factory/goal.md "$T/goal"; bash "$F" stage design >/dev/null 2>&1 && bads+="没写目标也过 "; mv "$T/goal" .factory/goal.md
mv .factory/versions.md "$T/ver"; bash "$F" stage design >/dev/null 2>&1 && bads+="没排版本也过 "; mv "$T/ver" .factory/versions.md
{ cat $PL/define.md; echo '> 例：没删的例子'; } > "$T/s"; cp $PL/define.md "$T/d"; cp "$T/s" $PL/define.md; bash "$F" stage define >/dev/null 2>&1 && bads+="例子没删也过 "; cp "$T/d" $PL/define.md
[ -z "$bads" ]; ok "四份模板：没填、待定的不过，填完的过 $bads" $?
bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '下一步：/factory 开工'; ok "前面都好了，提示开工" $?; rm -rf $PL
( E="$H/assets/examples"; mkdir -p "$T/ex/.factory/plan" && cd "$T/ex" && git init -q && cp "$E"/define.md "$E"/worth.md "$E"/map.md "$E"/design.md "$E"/*.webp .factory/plan/ && cp "$E"/goal.md "$E"/versions.md .factory/ && for s in define worth map design; do bash "$F" stage $s || exit 1; done && bash "$F" goal ) > "$T/o" 2>&1; r=$?; ok "示例照着 fac stage 都过（模板改了示例要跟上） $(grep -v '写全了\|写清楚了' "$T/o" | head -3 | tr '\n' ' ')" $r
lost="$(python3 "$H/scripts/orphans.py" "$H")"; r=$?; ok "没有孤儿文件：每个文件都能从 SKILL.md、fac、快捷命令顺着引用找到 $(echo $lost)" $r
O="$T/orph"; mkdir -p "$O/references" "$O/scripts" "$O/assets/commands"; echo '照 references/a.md 做，别看 references/b.md.bak' > "$O/SKILL.md"; : > "$O/scripts/fac"; echo 1 > "$O/references/a.md"; echo 1 > "$O/references/b.md"; echo 1 > "$O/references/c.md"
[ "$(python3 "$H/scripts/orphans.py" "$O" | tr '\n' ' ')" = "references/b.md references/c.md " ]; ok "孤儿查得出：没人提的、只被更长路径蹭到的都算" $?
r=""; for s in define worth map design; do grep -qF "assets/examples/$s.md" "$H/references/plan/$s.md" || r+="$s "; done; for s in goal versions; do grep -qF "assets/examples/$s.md" "$H/references/start.md" || r+="$s "; done
[ -z "$r" ]; ok "每一步的做法里都写了它的示例在哪 $r" $?
TV=.factory/trial; mkdir -p $TV; awk '/^\| 写好了 \|$/{print (n++ ? "| v2 | 没开始 |" : "| v1 | 在做 |"); next} 1' .factory/versions.md > "$T/tv" && cp "$T/tv" .factory/versions.md; bash "$F" trial >/dev/null 2>&1; a=$?
cp "$H/assets/templates/trial.md" $TV/v1.md; bash "$F" trial >/dev/null 2>&1; b=$?; awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$H/assets/templates/trial.md" > $TV/v1.md; bash "$F" trial > "$T/o" 2>&1; c=$?
sed 's/^| 写好了 |$/| T01 | 连点出两单，还没复验过 | 逻辑 | 中 | 住户#1 | 已修 |/' $TV/v1.md > "$T/tv" && cp "$T/tv" $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0
sed 's/已修 |$/复验过 |/' $TV/v1.md > "$T/tv" && cp "$T/tv" $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0; echo '找出 1 条，没回' >> $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0; echo '12-12 说过，没回' >> $TV/v1.md; bash "$F" trial >/dev/null 2>&1; d=$?; bash "$F" trial ../x >/dev/null 2>&1; e=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && has "$(cat "$T/o")" 没复验 && [ $d = 0 ] && [ $e -ne 0 ]; ok "发版前体验：没清单、没填完、没复验、没写哪天告诉用户的都不过" $?; rm -rf $TV .factory/versions.md
mkdir -p "$T/cmd/commands"; echo 我的 > "$T/cmd/commands/factory-map.md"; (cd / && CLAUDE_CONFIG_DIR="$T/cmd" bash "$F" commands) > "$T/o"; C="$T/cmd/commands"
[ "$(ls "$C" | wc -l | tr -d ' ')" = 6 ] && [ "$(cat "$C/factory-map.md")" = 我的 ] && grep -qF "$H/references/plan/define.md" "$C/factory-define.md" && CLAUDE_CONFIG_DIR="$T/cmd" bash "$F" commands --rm >/dev/null && [ "$(ls "$C")" = factory-map.md ]; ok "快捷命令装得上、拿得掉，不动你自己的" $?
# Codex 主管也可以通过软链接使用。不能读 Claude 历史、写 Claude 命令或把空记录当成核对过。
mkdir -p "$HOME/.agents/skills"; ln -s "$H" "$HOME/.agents/skills/factory"; CX="$HOME/.agents/skills/factory/fac"
(
  export CLAUDE_CONFIG_DIR="$T/untouched" FAC_UPDATE_CHECK=off
  bash "$CX" init && bash "$CX" health > "$T/health" && ! grep -q '快捷命令还没装' "$T/health" &&
    bash "$CX" stage | grep -Fq '$factory 定义业务' && [ ! -e "$CLAUDE_CONFIG_DIR" ]
) > "$T/o" 2>&1; ok "Codex 软链接入口、初始化、健康检查和步骤提示" $?
! bash "$CX" said > "$T/o" 2>&1 && [ ! -e _tmp/factory/last-said ] && ! bash "$CX" skills >> "$T/o" 2>&1 &&
  bash "$CX" said --reviewed && [ -s _tmp/factory/last-said ]; ok "Codex 主管自己核对用户纠正" $?
mkdir -p "$HOME/.claude/skills"; ln -s ../../.agents/skills/factory "$HOME/.claude/skills/factory"
bash "$HOME/.claude/skills/factory/fac" stage | grep -Fq '/factory-define' && CLAUDECODE=1 bash "$CX" stage | grep -Fq '/factory-define' && ln -s "$HOME" "$T/homelink" && HOME="$T/homelink" bash "$CX" stage | grep -Fq '$factory' && rm "$T/homelink"; ok "npx skills 的装法（正本在 ~/.agents、软链接给 Claude）下，Claude 不被认成 Codex" $?
rm -f "$HOME/.claude/skills/factory"
rm -f _tmp/factory/last-said "$HOME/.agents/skills/factory"
printf '# 某处不对\n## 现象\nx\n## 判断\nx\n## 建议改法\nx\n## 怎么算修好\nx\n## 来源\n12-12\n' > "$T/iss"; bash "$F" issue "$T/iss" > "$T/o" 2>&1 && grep -q -- '--send' "$T/o" && grep -q '工厂 ' "$T/o"; a=$?
sed '/## 来源/,$d' "$T/iss" > "$T/iss2"; bash "$F" issue "$T/iss2" >/dev/null 2>&1; b=$?; { cat "$T/iss"; echo '日志在 /home/me/proj/x.log'; } > "$T/iss3"; bash "$F" issue "$T/iss3" >/dev/null 2>&1; c=$?
lk=""; for x in 'token: github_pat_11ABCDEFG0123456789abcdef' 'AKIA''ABCDEFGHIJKLMNOP' '-----BEGIN OPENSSH PRIVATE KEY-----' '连到 192.168.1.20 上' 'password=hunter22' 'ASIA''ABCDEFGHIJKLMNOP' '在 fd12:3456::1 上' '连 fe80::1.' '是 fd00::.' '是 fd00:::' '是 fd00:abcd:::' '连 fd00::1:'; do { cat "$T/iss"; echo "$x"; } > "$T/iss4"; bash "$F" issue "$T/iss4" >/dev/null 2>&1 && lk+="$x "; done
mkdir -p "$HOME/.config/factory"; printf '\n\n' > "$HOME/.config/factory/project-terms"; bash "$F" issue "$T/iss" >/dev/null 2>&1 || lk+="空词表误报 "; rm -f "$HOME/.config/factory/project-terms"
[ $a = 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ -z "$lk" ]; ok "提 issue：少一节、没脱敏（路径、密钥、私钥、内网地址）的不让发，默认只预览不发 $lk" $?
( unset FAC_ENGINES; export FAC_HOME="$T/newuser"; mkdir -p "$FAC_HOME"; cp -r "$EN" "$FAC_HOME/"; bash "$F" health 2>&1 | grep -q '第一次用' && bash "$F" agents use enga nosuch >/dev/null 2>&1; [ $? -ne 0 ] && bash "$F" agents use enga engb >/dev/null && grep -qx 'FAC_ENGINES=enga engb' "$FAC_HOME/config" && ! bash "$F" health 2>&1 | grep -q '第一次用' ); ok "新用户第一次用先列资源，用户定了用哪些才记下" $?
FAC_ENGINES='enga enga unknown' bash "$F" agents > "$T/o" && grep -q '没有启动脚本' "$T/o" && grep -q '不足两家' "$T/o"; ok "重复和缺失的工人不凑数" $?
echo "== 闸门（续）"

[ "$(bash "$F" next 验收 --not engb | cut -d" " -f1)" = enga ]; ok "next 会避开作者那家" $?
bash "$F" 没这个 > "$T/o" 2>&1; a=$?; bash "$F" wt > "$T/o2" 2>&1; b=$?; bash "$F" hold 没有 条件 >/dev/null 2>&1; c=$?; bash "$F" run engb j1 "$X" 60 作着 >/dev/null 2>&1; d=$?; [ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ $d -ne 0 ] && has "$(cat "$T/o2")" '用法：fac wt'; ok "敲错命令、参数、路径、角色都报错" $?
bash "$F" run 没这家 j1 "$X" 60 > "$T/o" 2>&1; has "$(cat "$T/o")" 没有这家工人; ok "没接的工人说清怎么接" $?
mkdir -p "$T/keep"; bads=""; for j in ../../keep ../x .x; do bash "$F" run engb "$j" "$X" 60 > "$T/o" 2>&1 && bads+="$j "; has "$(cat "$T/o")" 活名不对 || bads+="$j "; done; for c in "accept ../x enga $X" "go engb ../x $X" "fits local ../x" "plan ../x engb" "ready ../x" "receipt $X ../x" "cloud run ../x"; do bash "$F" $c > "$T/o" 2>&1 && bads+="[$c] "; has "$(cat "$T/o")" 活名不对 || bads+="[$c] "; done
bash "$F" plan 中文-活_1 engb 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" 活名不对 && bads+=正常名被拦; [ -z "$bads" ] && [ -d "$T/keep" ]; ok "活名带 / 或 .. 会报错，不会删到别处 $bads" $?
# 探远程机的 ssh 不能吃掉 hosts 后面的行（替身没带 -n 就读光标准输入，和真 ssh 一样）
CF="$HOME/.config/factory"; mkdir -p "$CF/ext" "$T/sbin"; cat > "$T/sbin/ssh" <<'E'
#!/usr/bin/env bash
nf=0; last=""; for a in "$@"; do [ "$a" = "-n" ] && nf=1; last="$a"; done
tgt="${@:(-2):1}"; echo "$tgt nf=$nf" >> "$SSH_MINI_LOG"
[ "$nf" = 0 ] && cat >/dev/null 2>&1 || true
printf 'FACPROBE1 os=linux arch=x86_64 cpu=4 memtot=8 memfree=8 loadfree=4 steal=0 yieldfree=ok diskfree=40 net=ok node=ok java=ok python3=ok docker=no chrome=no cli.engb=yes cli.devin=no cli.zcode=no cli.agy=no cli.codex=no cli.pi=no\n'
E
chmod +x "$T/sbin/ssh"; printf 'fh engb
fh2 engb
' > "$CF/hosts"; : > "$CF/ext/remote.sh"; export SSH_MINI_LOG="$T/sshmini-log"; : > "$SSH_MINI_LOG"
PATH="$T/sbin:$PATH" bash "$F" plan j1 engb 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" '远程 fh2：' && ! grep '^远程 fh2' "$T/o" | grep -q '连不上' && [ "$(wc -l < "$SSH_MINI_LOG")" -ge 2 ] && ! grep -q 'nf=0' "$SSH_MINI_LOG"; ok "登记了几台远程就探几台" $?; rm -f "$CF/hosts" "$CF/ext/remote.sh"
land() { bash "$F" land "$X" 标题 "$T/body" > "$T/o" 2>&1; }
land; has "$(cat "$T/o")" 没有验收回执; ok "没验收不合" $?
mkdir -p _tmp/factory/a1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/a1/brief.md
acc() { FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
rcp() { bash "$F" receipt "$X" "$@" > "$T/o" 2>&1; }
rcp a1; [ $? -ne 0 ]; ok "没派过验收，开不了回执" $?
rcp VERIFIED "$T/body"; [ $? -ne 0 ]; ok "主幕僚不能自己记一张" $?
acc VERIFIED engb; has "$(cat "$T/o")" 就是作者; ok "作者那家不能验" $?
acc INCONCLUSIVE enga; rcp a1; has "$(cat "$T/o")" INCONCLUSIVE; ok "INCONCLUSIVE 不算过" $?
FAKE_SAY='第 3 条没过。verdict：NOT_VERIFIED' bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; a="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" 'verdict: No such file'; b=$?
[ "$a" = NOT_VERIFIED ] && [ $b != 0 ]; rcv=$?; [ $rcv = 0 ] || { echo "--verdict 回退 out--"; tail -5 "$T/o"; cat _tmp/factory/a1/accept.tsv; cat _tmp/factory/a1/out-enga/stdout.txt; }
ok "证据没带回来（工人在远处），结论从报告正文的 verdict 取，不报找不到文件" $rcv
FAKE_RC=3 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没跑完; ok "验收人跑挂了不算过" $?
FAKE_NOEV=1 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没留下证据; ok "没证据不算过" $?
FAKE_REAL=真机试登录 acc VERIFIED enga; [ -s _tmp/factory/holds/factory-x ]; ok "替身验不出的自动挂成条件" $?
grep -q 验收守则 _tmp/factory/a1/out-enga/got.md; ok "验收人拿到守则" $?
[ "$(git -C _tmp/wt-acc-a1 rev-parse HEAD)" = "$(git -C "$X" rev-parse HEAD)" ]; ok "验的是作者那份提交" $?
rcp a1; ok "真验过的能开回执" $?
bash "$F" hold "$X" --done 试过了 >/dev/null
bash "$F" hold "$X" 实机走一遍 >/dev/null; land; has "$(cat "$T/o")" 有条件没兑现; ok "答应过的条件没兑现不合" $?
bash "$F" hold "$X" --done 走过了 >/dev/null
echo 0 > _tmp/factory/last-sweep; land; has "$(cat "$T/o")" 园丁门禁; ok "没巡园不合" $?; date +%s > _tmp/factory/last-sweep
FAC_FORGE=github FAKE_MAIN=failure land; has "$(cat "$T/o")" "主线 CI 是红的"; ok "主线红不合" $?
land; has "$(cat "$T/o")" .factory/land; ok "没接代码平台时说清怎么接" $?
printf '#!/usr/bin/env bash\ngit -C "$1" push -q origin "HEAD:main"\n' > .factory/land; chmod +x .factory/land
echo 'FAC_CHECK=false' > .factory/config; land; has "$(cat "$T/o")" 全新检出里没过; ok "全新检出没过不合" $?
echo 'FAC_CHECK=test -f x' > .factory/config
# 主线往前走一步再变基：改动内容没变，回执仍有效
echo b > b; git add b; git commit -qm b; git push -q origin HEAD:main; git fetch -q
git -C "$X" -c user.name=Ubuntu commit -q --amend --no-edit --reset-author; land; has "$(cat "$T/o")" 署名不对; rcsg=$?; [ $rcsg = 0 ] || { echo "--署名 land out--"; cat "$T/o"; git -C "$X" log --format='%an <%ae>' origin/main..HEAD 2>&1 | head -3; }
ok "机器默认署名不合" $rcsg
git -C "$X" commit -q --amend --no-edit --reset-author; git branch feat/under factory/x; land; has "$(cat "$T/o")" 叠在没合的分支上; ok "叠分支不合" $?; git branch -qD feat/under
(if command -v flock >/dev/null 2>&1; then flock 9; sleep 4; else python3 -c 'import fcntl,time; fcntl.flock(9, fcntl.LOCK_EX); time.sleep(4)'; fi) 9>_tmp/factory/land.lock & sleep 1; land; has "$(cat "$T/o")" 一次只合一件; ok "两件不同时合" $?; wait
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/noop"; cp .factory/land "$T/land"; cp "$T/noop" .factory/land; chmod +x .factory/land; land; has "$(cat "$T/o")" 主线; [ $? = 0 ] && [ -d "$X" ]; ok "嘴上说合了、主线上没有，不收尾" $?; cp "$T/land" .factory/land
git -C "$X" commit -q --allow-empty -m 多一个提交; land; r=$?; git fetch -q; [ $r = 0 ] && git cat-file -e origin/main:x && [ "$(grep -F '合进 main：' "$T/o")" = "合进 main：$(git log -1 --format=%h origin/main) 标题" ]; ok "变基后回执仍有效，合并成功；合完说清合进了什么（主线新提交号和 land 给的标题）" $?
[ "$(git rev-list --count HEAD..origin/main)" = 1 ]; ok "多个提交压成一个" $?
V_="$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$H/SKILL.md" | head -1)"; [ "$(awk -F'\t' -v v="$V_" 'NF==6 && $2==v && $3=="factory-x"' _tmp/factory/landed.tsv | wc -l | tr -d ' ')" = 1 ] && grep -q "\"ver\":\"$V_\"" _tmp/factory/cost.jsonl; ok "派工和合并都记了版本" $?
bash "$F" stats > "$T/o"; grep -q "^$V_" "$T/o" && has "$(cat "$T/o")" 还不稳; ok "stats 按版本出数，样本少会提醒" $?
[ ! -d "$X" ] && ! git rev-parse -q --verify refs/heads/factory/x >/dev/null; ok "合完删工作树和分支" $?
mk y two; X="$T/r/_tmp/wt-y"; FAC_AUTHOR=主会话 acc VERIFIED enga; rcp a1; ok "说明作者是谁后能验" $?
sed 's/^/    /' "$X/y" > "$X/y.tmp" && mv "$X/y.tmp" "$X/y"; git -C "$X" commit -qam indent; rcp a1; has "$(cat "$T/o")" 改动变过; ok "只改缩进也要重验" $?
rcp --user 我用过了可以; ok "用户本人验过也算" $?
FAKE_SAY='结论：NO' bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; land; has "$(cat "$T/o")" '审查判的是 NO'; ok "审查判 NO，没改就不合" $?
echo x >> "$X/y"; git -C "$X" commit -qam x; land; ! has "$(cat "$T/o")" '审查判的是 NO'; ok "审查判 NO，改过就不拦" $?; git -C "$X" reset -q --hard HEAD~1
grep -q 审查守则 _tmp/factory/j1/out-engb/got.md; ok "审查人拿到守则" $?
FAKE_SAY='结论：YES' bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; cp _tmp/factory/last-sweep "$T/ls"; echo 0 > _tmp/factory/last-sweep; FAC_URGENT=用户付不了款 land; a=$?; b="$(cat "$T/o")"; cp "$T/ls" _tmp/factory/last-sweep; ! has "$b" '审查判的是' && has "$b" 急修 && ! has "$b" 园丁门禁 && grep -q 急：用户付不了款 _tmp/factory/bypass.tsv; ok "急修免巡园，留记录" $?
bash "$F" gates > "$T/o"; grep -qE $'^验收\t[1-9]' "$T/o" && grep -qE $'^巡园\t(1\t0\t1|1\t1\t1|2\t1\t1)' "$T/o"; ok "每道闸的拦截和绕过都算得出" $?
mk y three; X="$T/r/_tmp/wt-y"; rcp --user 又用过了可以; echo more >> "$X/y"; git -C "$X" commit -qam more; land; has "$(cat "$T/o")" 没有验收回执; ok "改了内容回执作废" $?
mkdir -p "$T/v/features"; V="$H/scripts/verify-check.sh"; printf -- '---\nname: v\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 替身盖不住的\nx\n' > "$T/v/SKILL.md"; printf '[a](a.md)\n' > "$T/v/features/README.md"; printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > "$T/v/features/a.md"
bash "$V" "$T/v" >/dev/null; [ $? -ne 0 ]; ok "验收 skill 缺节查得出" $?
echo '## 收尾' >> "$T/v/SKILL.md"; bash "$V" "$T/v" >/dev/null && bad=1; echo 只关自己起的 >> "$T/v/SKILL.md"; bash "$V" "$T/v" >/dev/null; a=$?; printf '## 子功能\n## 怎么到这里\n## 怎么操作\n## 容易看错的地方\n' > "$T/v/features/b.md"; echo '[b](b.md)' >> "$T/v/features/README.md"; bash "$V" "$T/v" >/dev/null; b=$?; rm "$T/v/features/b.md"; sed '$d' "$T/v/features/README.md" > "$T/s" && cp "$T/s" "$T/v/features/README.md"
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\n### 操作步骤\n### 网页入口\n点下单\n## 容易看错的地方\nx\n' > "$T/v/features/a.md"; bash "$V" "$T/v" >/dev/null; c=$?
[ $a = 0 ] && [ $b -ne 0 ] && [ $c = 0 ]; ok "验收 skill 齐了放行；只有标题没内容的空壳不放；按入口分小标题写的算写了" $?

# 攒一批合（fac land --batch）：每件照单件过闸，整批一次 CI，主线一件一个提交、顺序同参数；红了二分剔一件重跑一次
echo "== 攒一批合"
bok() { [ "$2" = 0 ] || { tail -12 "$T/o" 2>/dev/null | sed 's/^/      |/' | head -12; }; ok "$@"; }
# fac init 查仓库设置：不许合并提交，压成一个提交和变基合并都要开着（gh 替身照 gh api 的真输出）
FAC_COMMANDS=off FAC_FORGE=github bash "$F" init > "$T/o" 2>&1; has "$(cat "$T/o")" '【要改】合并提交：开了，要关' && has "$(cat "$T/o")" '变基合并：开了，fac land --batch 用' && ! has "$(cat "$T/o")" '【要改】变基合并'; bok "fac init：合并提交开着标【要改】，变基合并开着不挑（批合要用）" $?
FAKE_REPO='{"allow_merge_commit":false,"allow_rebase_merge":false,"allow_squash_merge":true}' FAC_COMMANDS=off FAC_FORGE=github bash "$F" init > "$T/o" 2>&1; has "$(cat "$T/o")" '【要改】变基合并：没开，要开' && ! has "$(cat "$T/o")" '【要改】压成一个提交'; bok "fac init：变基合并没开、压成一个提交没开的标【要改】，合并提交关了的不挑" $?
# GitHub 的替身：照本地裸仓库行事。CI 红不红看提交的树里有没有 broken；PR 只许变基合并，合了就把裸仓库的主线推到提交上；每次调用记进 GH_LOG。
# 等 CI（run list --branch）记一行进 GH_SEQ，配了 FAC_CI_WORKFLOW 时的手动触发（workflow run）也记，和 pre-push 钩子记的推送放在一起，
# 看是先推完、触发完再等、还是推一条等一条
mkdir -p "$T/gbin"; cat > "$T/gbin/gh" <<'E'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'; br=""; sha=""; ti=""; args="$*"; echo "$args" >> "$GH_LOG"
while [ $# -gt 0 ]; do case "$1" in --head|-b|--branch|--ref) br="$2";; --match-head-commit) sha="$2";; --title) ti="$2";; --body-file) cp "$2" "$GH_BODY";; merge) pr="$3";; --rebase) how=rebase;; --squash) how=squash;; esac; shift; done
case "$args" in
  "api repos/{owner}/{repo}") echo "${FAKE_REPO:-$R}";;
  "run list -b main"*) echo "$FAKE_MAIN abc1234";;
  "workflow run "*" --ref $br"*) echo "fire $br" >> "$GH_SEQ";;
  "run list --branch $br"*) echo "wait $br" >> "$GH_SEQ"; s="$(git rev-parse -q --verify "$br" 2>/dev/null || git rev-parse -q --verify "origin/$br" 2>/dev/null)"
    git cat-file -e "$s:broken" 2>/dev/null && echo "1 completed failure" || echo "1 completed success";;
  "pr list --head $br"*) [ -n "${GH_PR_EXISTS:-}" ] && echo "$GH_PR_EXISTS";;
  "pr create"*) echo "$ti" > "$GH_TITLE"; echo "https://github.com/x/y/pull/7";;
  "pr merge"*) [ "$how" = rebase ] || { echo "GitHub 上只该用变基合并一批"; exit 1; }; git -C "$GH_GIT" update-ref refs/heads/main "$sha"; echo merged;;
  "pr view"*) echo MERGED;;
  *) echo 0;;
esac
E
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/gbin/sleep"; chmod +x "$T/gbin/"*   # 等 CI 不真等
mkdir -p .git/hooks; cat > .git/hooks/pre-push <<E   # 推送一行记进 GH_SEQ
#!/usr/bin/env bash
while read -r l ls r rs; do case "\$ls" in 0000000000000000000000000000000000000000) ;; *) echo "push \$r" >> "$T/seq";; esac; done
E
chmod +x .git/hooks/pre-push
# 项目的 land 脚本把收到的标题、正文存下来：剔过件以后合并说明要重写，查它收到的是不是重写过的
cat > .factory/land <<E
#!/usr/bin/env bash
printf '%s\n' "\$3" > "$T/landtitle"; cp "\$4" "$T/landbody"; git -C "\$1" push -q origin "HEAD:main"
E
chmod +x .factory/land
date +%s > _tmp/factory/last-sweep
mkb() { mk "$1" "$1"; mkdir -p "_tmp/factory/$1"; printf '标题-%s\n\n做了 %s，验过\n' "$1" "$1" > "_tmp/factory/$1/land.md"; bash "$F" receipt "wt-$1" --user 看过了 >/dev/null; }   # 一件能合的活
bad() { echo bad > "_tmp/wt-$1/broken"; git -C "_tmp/wt-$1" add broken; git -C "_tmp/wt-$1" commit -qm 加坏文件; bash "$F" receipt "wt-$1" --user 看过了 >/dev/null; }   # 让 CI 红的那件
bl() { echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; FAC_CHECK="echo x >> '$T/cin'; test ! -e broken" bash "$F" land --batch "$@" > "$T/o" 2>&1; }   # 没接代码平台：全量检查在全新检出里跑，跑几次记在 cin 里
GHB() { echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; ( export PATH="$T/gbin:$PATH" FAC_FORGE=github GH_LOG="$T/ghlog" GH_SEQ="$T/seq" GH_TITLE="$T/prtitle" GH_BODY="$T/prbody" GH_GIT="$T/o.git" FAKE_MAIN="${FAKE_MAIN:-success}"; : > "$GH_LOG"; : > "$GH_SEQ"; "$@" > "$T/o" 2>&1 ); }   # GitHub 上的一批
cnt() { git fetch -q; git rev-list --count origin/main; }
seqk() { grep -- '-k[0-9]*$' "$T/seq" | sed -e 's#batch/[0-9-]*-#-#' -e 's#^push refs/heads/#push #' | tr '\n' ' '; }   # 查元凶那几趟：先推（push）后等（wait），按先后排成一行
subs() { git log --format=%s "-$1" origin/main | sed '1!G;h;$!d'; }
mkb b1; mkb b2; mkb b3; : > "$T/cin"; n0=$(cnt)
bl wt-b1 wt-b2 wt-b3; a=$?; [ $a = 0 ] && [ "$(cnt)" = $((n0+3)) ] && [ "$(subs 3)" = "$(printf '标题-b1\n标题-b2\n标题-b3')" ] && [ "$(wc -l < "$T/cin" | tr -d " ")" = 1 ] && [ ! -d _tmp/wt-b1 ] && [ ! -d _tmp/wt-b3 ] && [ "$(git rev-list --count origin/main~3..origin/main)" = 3 ]; bok "3 件全过：全量检查只跑 1 次，主线多 3 个提交、一件一个、顺序同参数，合完删工作树" $?
mkb g1; mkb g2; mkb g3; n0=$(cnt); GHB bash "$F" land --batch wt-g1 wt-g2 wt-g3; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+3)) ] && [ "$(subs 3)" = "$(printf '标题-g1\n标题-g2\n标题-g3')" ] && [ "$(grep -c '^pr create ' "$T/ghlog")" = 1 ] && [ "$(cat "$T/prtitle")" = '合 3 件：标题-g1、标题-g2' ] && [ "$(grep -c '^## ' "$T/prbody")" = 3 ] && grep -q '^pr merge 7 --rebase --match-head-commit' "$T/ghlog" && [ "$(grep -o -- '--branch [^ ]*' "$T/ghlog" | sort -u | wc -l | tr -d " ")" = 1 ] && has "$(cat "$T/o")" 'CI 跑了 1 次' && [ ! -d _tmp/wt-g1 ] && ! git ls-remote --exit-code origin 'refs/heads/batch/*' >/dev/null 2>&1; bok "GitHub 上 3 件全过：一个合并请求（标题正文是这 3 件）、CI 一次，变基合并后主线一件一个、顺序同参数，批次的分支删了" $?
mkb p1; mkb p2; n0=$(cnt); GH_PR_EXISTS='https://github.com/x/y/pull/7' GHB bash "$F" land --batch wt-p1 wt-p2; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && ! grep -q '^pr create' "$T/ghlog" && grep -q "^pr edit 7 --title 合 2 件：标题-p1、标题-p2 --body-file" "$T/ghlog" && [ "$(grep -c '^## ' "$T/prbody")" = 2 ] && grep -q '^pr merge 7 --rebase' "$T/ghlog"; bok "批次的分支上已经有合并请求：不重开，标题正文换成这一批写的" $?
mkb b4; mk b5 b5; mkdir -p _tmp/factory/b5; printf '标题-b5\n\n做了 b5\n' > _tmp/factory/b5/land.md; mkb b6; n0=$(cnt); bl wt-b4 wt-b5 wt-b6; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 b5：没有验收回执' && [ "$(cnt)" = $((n0+2)) ] && [ "$(subs 2)" = "$(printf '标题-b4\n标题-b6')" ] && [ -d _tmp/wt-b5 ] && [ "$(awk -F'\t' '$2=="验收"&&$3=="factory-b5"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "1 件没有验收回执：剔出并说明，另 2 件照合" $?
for x in b7 b8; do mk $x $x; echo $x > "_tmp/wt-$x/a"; git -C "_tmp/wt-$x" commit -qam 改a; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s\n' $x $x > "_tmp/factory/$x/land.md"; bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done
n0=$(cnt); bl wt-b7 wt-b8; a=$?; [ $a = 0 ] && has "$(cat "$T/o")" '剔出 b8：和前面的冲突（a）' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-b7' ] && [ -d _tmp/wt-b8 ]; bok "1 件和前面的冲突：剔出并说明冲突的文件，前面的照合（两个提交压成一个）" $?
mkb c1; mkb c2; bad c2; mkb c3; : > "$T/cin"; n0=$(cnt); bl wt-c1 wt-c2 wt-c3; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 c2：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+2)) ] && [ "$(subs 2)" = "$(printf '标题-c1\n标题-c3')" ] && [ "$(wc -l < "$T/cin" | tr -d " ")" = 4 ] && has "$(cat "$T/o")" 'CI 跑了 4 次' && [ "$(cat "$T/landtitle")" = '合 2 件：标题-c1、标题-c3' ] && [ "$(grep -c '^## ' "$T/landbody")" = 2 ] && ! has "$(cat "$T/landbody")" c2; bok "整批 CI 红、元凶 1 件：二分（3 件查 2 个前缀）剔掉它，剩下的重跑一次过就合；全量检查 4 次，报的次数和真跑的一致；land 脚本收到的标题正文是剔过以后重写的（2 件，没有它）" $?
mkb g4; mkb g5; bad g5; mkb g6; mkb g7; n0=$(cnt); GHB bash "$F" land --batch wt-g4 wt-g5 wt-g6 wt-g7; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 g5：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+3)) ] && [ "$(subs 3)" = "$(printf '标题-g4\n标题-g6\n标题-g7')" ] && [ "$(grep -c -- '--branch [^ ]*-k[0-9]' "$T/ghlog")" = 3 ] && [ "$(cat "$T/prtitle")" = '合 3 件：标题-g4、标题-g6' ] && [ "$(grep -c '^## ' "$T/prbody")" = 3 ] && ! has "$(cat "$T/prbody")" g5 && has "$(cat "$T/o")" 'CI 跑了 5 次' && [ "$(grep -c 'run list --branch' "$T/ghlog")" = 5 ] && [ "$(seqk)" = 'push -k1 push -k2 push -k3 wait -k1 wait -k2 wait -k3 ' ] && grep -q '^pr merge 7 --rebase' "$T/ghlog" && ! git ls-remote --exit-code origin 'refs/heads/batch/*' >/dev/null 2>&1; bok "GitHub 上整批 CI 红：4 件的 3 个前缀先全推上去再一起等（按推送、等待的先后顺序查，不是推一条等一条），一轮找出元凶，剔掉重跑一次过就合；合并请求的标题正文是剔过以后的 3 件；CI 5 次（整批 1、前缀 3、重跑 1），报的和真跑的一致；前缀分支删了" $?
# 批里两件改得近：后一件叠在前一件上合并不冲突，但进主线的改动和验收时的不一样（指纹变了），原回执不作数
git worktree add -q --detach "$T/fwt" origin/main; printf 'l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\n' > "$T/fwt/f"; git -C "$T/fwt" add f; git -C "$T/fwt" commit -qm 加f; git -C "$T/fwt" push -q origin HEAD:main; git worktree remove --force "$T/fwt"; git fetch -q
for x in n1 n2; do mk $x $x; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s，验过\n' $x $x > "_tmp/factory/$x/land.md"; done; perl -pi -e 's/^l2$/l2x/' _tmp/wt-n1/f; git -C _tmp/wt-n1 commit -qam 改l2; perl -pi -e 's/^l4$/l4x/' _tmp/wt-n2/f; git -C _tmp/wt-n2 commit -qam 改l4
for x in n1 n2; do bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done; n0=$(cnt); bl wt-n1 wt-n2; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 n2：验收以后改动变了' && has "$(cat "$T/o")" 'rebase origin/main' && ! has "$(cat "$T/o")" '没有验收回执' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git show origin/main:f | tr '\n' ' ')" = 'l1 l2x l3 l4 l5 l6 l7 l8 ' ] && [ -d _tmp/wt-n2 ] && [ "$(cat "$T/landtitle")" = '合 1 件：标题-n1' ] && [ "$(awk -F'\t' '$2=="验收"&&$3=="factory-n2"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "批里两件改得近：后一件叠在前一件上合并不冲突，但进主线的改动和验收时的不一样（指纹变了），原回执不作数，剔出并说清要先变基再重验；前一件照合" $?
mk o1 o1; mkdir -p _tmp/factory/o1; printf '标题-o1\n\n做了 o1，验过\n' > _tmp/factory/o1/land.md; bash "$F" receipt wt-o1 --user 看过了 >/dev/null; FAKE_SAY='结论：NO' bash "$F" run engb j1 "$T/r/_tmp/wt-o1" 60 审查 >/dev/null 2>&1; mkb o2; n0=$(cnt); bl wt-o1 wt-o2; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 o1：审查判的是 NO，之后没改过' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-o2' ] && [ "$(awk -F'\t' '$2=="审查"&&$3=="factory-o1"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "批里的件照单件查审查：判了 NO 之后没改过的剔出，其余照合" $?
# 摘进批次的提交保住原作者：执行人是机器默认的署名，主线上的提交还是各件自己的作者
for x in w1 w2; do mk $x $x; git -C "_tmp/wt-$x" -c user.name="Worker-$x" -c user.email="$x@example.invalid" commit -q --amend --no-edit --reset-author; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s，验过\n' $x $x > "_tmp/factory/$x/land.md"; bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done
d1="$(git -C _tmp/wt-w1 log -1 --format=%at)"; n0=$(cnt); GIT_AUTHOR_NAME=Ubuntu GIT_AUTHOR_EMAIL=ubuntu@localhost GIT_COMMITTER_NAME=Ubuntu GIT_COMMITTER_EMAIL=ubuntu@localhost bl wt-w1 wt-w2; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && [ "$(git log --format='%an <%ae>' -2 origin/main | sed '1!G;h;$!d')" = "$(printf 'Worker-w1 <w1@example.invalid>\nWorker-w2 <w2@example.invalid>')" ] && [ "$(git log --format='%at' -1 origin/main~1)" = "$d1" ] && [ "$(git log --format='%cn <%ce>' -2 origin/main | sort -u)" = 'Ubuntu <ubuntu@localhost>' ] && ! has "$(cat "$T/o")" 署名不对; bok "摘进批次的提交保住原作者（名字、邮箱、时间）：执行人是机器默认的署名，主线上的提交还是各件自己的作者，提交者才是执行人；署名闸查摘出来的提交，不剔" $?
for x in g8 g9 g10 g11 g12 g13; do mkb $x; done; bad g12; n0=$(cnt); FAC_BATCH_BISECT=2 GHB bash "$F" land --batch wt-g8 wt-g9 wt-g10 wt-g11 wt-g12 wt-g13; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 g12：整批 CI 红是它引起的' && has "$(cat "$T/o")" 'CI 跑了 5 次' && [ "$(seqk)" = 'push -k2 push -k4 wait -k2 wait -k4 push -k5 wait -k5 ' ] && ! grep -q '^workflow run' "$T/ghlog" && [ "$(cnt)" = $((n0+5)) ] && [ "$(cat "$T/prtitle")" = '合 5 件：标题-g8、标题-g9' ]; bok "GitHub 上 6 件红在第 5 件、一轮最多推 2 条（FAC_BATCH_BISECT）：两轮找出元凶，每轮都是先推完这一轮的再等；没配 FAC_CI_WORKFLOW 就不手动触发；CI 5 次，说明重写成 5 件" $?
# 配了 FAC_CI_WORKFLOW（工作流只认手动触发）：推上去就触发，一轮先都推完、触发完再一条条等，不是推一条、触发一条、等一条；触发了几次、等了几次都和报的 CI 次数一致
# （负向核对：触发挪回等的前面（bdone 里调），就成了 k2 推→触发→等→k4 推→触发→等，顺序对不上，这条红）
for x in m1 m2 m3 m4 m5 m6; do mkb $x; done; bad m5; n0=$(cnt); FAC_CI_WORKFLOW=ci.yml FAC_BATCH_BISECT=2 GHB bash "$F" land --batch wt-m1 wt-m2 wt-m3 wt-m4 wt-m5 wt-m6; a=$?
sq="$(seqk)"; [ "$sq" = 'push -k2 fire -k2 push -k4 fire -k4 wait -k2 wait -k4 push -k5 fire -k5 wait -k5 ' ] || echo "实际顺序：${sq}（整批一趟：$(head -3 "$T/seq" | sed -e 's#refs/heads/batch/[0-9-]*#B#' -e 's#^fire batch/[0-9-]*#fire B#' -e 's#^wait batch/[0-9-]*#wait B#' | tr '\n' ' ')）" >&2
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 m5：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+5)) ] && [ "$(cat "$T/prtitle")" = '合 5 件：标题-m1、标题-m2' ] && has "$(cat "$T/o")" 'CI 跑了 5 次' && [ "$(grep -c '^workflow run ci.yml --ref ' "$T/ghlog")" = 5 ] && [ "$(grep -c 'run list --branch' "$T/ghlog")" = 5 ] && [ "$sq" = 'push -k2 fire -k2 push -k4 fire -k4 wait -k2 wait -k4 push -k5 fire -k5 wait -k5 ' ] && [ "$(head -3 "$T/seq" | sed -e 's#refs/heads/batch/[0-9-]*#B#' -e 's#^fire batch/[0-9-]*#fire B#' -e 's#^wait batch/[0-9-]*#wait B#' | tr '\n' ' ')" = 'push B fire B wait B ' ] && ! git ls-remote --exit-code origin 'refs/heads/batch/*' >/dev/null 2>&1; bok "配了 FAC_CI_WORKFLOW：推完就触发，整批一趟是推→触发→等；二分每一轮先把这一轮的前缀都推完、触发完，再一条条等（6 件红在第 5 件、一轮 2 条，两轮）；触发 5 次、等 5 次，和报的 CI 次数一致；前缀分支删了" $?
# 四件：能合的、第一轮就剔的（没写 land.md）、摘的时候剔的（没回执）、让 CI 红的。前两件被剔出后下标都错位了，说重跑的还得是红的那件
mkb v1; mk v2 v2; mk v3 v3; mkdir -p _tmp/factory/v3; printf '标题-v3\n\n做了 v3\n' > _tmp/factory/v3/land.md; mkb v4; bad v4; : > "$T/cin"; n0=$(cnt); bl wt-v1 wt-v2 wt-v3 wt-v4; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 v2：没有说明文件' && has "$(cat "$T/o")" '剔出 v3：没有验收回执' && has "$(cat "$T/o")" '剔出 v4：整批 CI 红是它引起的' && has "$(cat "$T/o")" '剔了 v4 重跑，CI 过了' && ! has "$(cat "$T/o")" '剔了 v3' && ! has "$(cat "$T/o")" '剔了 v2' && has "$(cat "$T/o")" 'CI 跑了 3 次' && [ "$(wc -l < "$T/cin" | tr -d " ")" = 3 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$(cat "$T/landtitle")" = '合 1 件：标题-v1' ] && [ "$(grep -c '^## ' "$T/landbody")" = 1 ]; bok "前面 2 件被剔出（第一轮 1 件、摘的时候 1 件）、最后 1 件让 CI 红：说重跑的是红的那件（下标不错位），全量检查 3 次，说明重写成 1 件" $?
mkb d1; mkb d2; bad d2; mkb d3; bad d3; : > "$T/cin"; n0=$(cnt); bl wt-d1 wt-d2 wt-d3; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '重跑还是红' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-d1 ] && [ -d _tmp/wt-d2 ] && [ -d _tmp/wt-d3 ] && [ "$(wc -l < "$T/cin" | tr -d " ")" = 4 ] && [ -z "$(git for-each-ref --format='%(refname)' refs/heads/batch/)" ]; bok "整批 CI 红，剔了一件重跑还红：一件不合，停下报告，工作树和分支都留着" $?
mkb e1; mkb e2; n0=$(cnt); FAKE_MAIN=failure GHB bash "$F" land --batch wt-e1 wt-e2; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '主线 CI 是红的' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-e1 ] && ! grep -q '^pr ' "$T/ghlog"; bok "主线 CI 红：整批不合，同单件" $?
# 只给 1 件等同单件：原分支只有 1 个提交时，主线上的说明也换成 land 给的（负向核对：单件里只有多件才压的那条判断改回来，主线还是原提交题 f1，这条红）
mkb f1; n0=$(cnt); : > "$T/cin"; bl wt-f1; a=$?; mkb f2; echo x > _tmp/wt-f2/f2; git -C _tmp/wt-f2 commit -qam 多一个提交; n1=$(cnt)
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log -1 --format=%s origin/main)" = '标题-f1' ] && [ "$(git log -1 --format=%b origin/main)" = '做了 f1，验过' ] && [ "$(wc -l < "$T/cin" | tr -d ' ')" = 1 ] && [ "$(awk -F'\t' '$3=="factory-f1"' _tmp/factory/landed.tsv | wc -l | tr -d ' ')" = 1 ] && ! bl wt-f2 && has "$(cat "$T/o")" '没有验收回执' && [ "$(cnt)" = $((n0+1)) ]; bok "只给 1 件：等同单件 fac land（过闸才合，记了合了）；原分支只有 1 个提交，主线也用 land 给的标题正文，不留原提交题" $?
mkb h1; bash "$F" hold wt-h1 实机走一遍 >/dev/null; mkb h2; git -C _tmp/wt-h2 -c user.name=Ubuntu commit -q --amend --no-edit --reset-author; mkb h3; n0=$(cnt); bl wt-h1 wt-h2 wt-h3; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 h1：有条件没兑现' && has "$(cat "$T/o")" '剔出 h2：提交署名不对' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-h3' ]; bok "批里每件都照单件过闸：挂着条件的、机器默认署名的各自剔出，其余照合" $?
mkb z8; mk z9 z9; n0=$(cnt); bl wt-z9 wt-z8; a=$?; c1=$(cnt); cp "$T/o" "$T/o9"; bash "$F" land --batch > "$T/o2" 2>&1; b=$?; bash "$F" land --batch _tmp/wt-nothing wt-z9 > "$T/o3" 2>&1; c=$?; mkb z7; n1=$(cnt); bl wt-z7 wt-z7; d=$?
[ $a = 0 ] && has "$(cat "$T/o9")" '剔出 z9：没有说明文件' && [ "$c1" = $((n0+1)) ] && [ $b -ne 0 ] && has "$(cat "$T/o2")" '用法：fac land <工作树>' && has "$(cat "$T/o2")" '--batch' && has "$(cat "$T/o2")" 'fac land <工作树> <标题> <正文文件>' && [ $c -ne 0 ] && has "$(cat "$T/o3")" '没有这个工作树' && [ $d = 0 ] && [ "$(cnt)" = $((n0+2)) ]; bok "没写 land.md 的剔出；不带工作树就把两种用法打出来；没有的工作树报错；同一件给两遍算一遍" $?
mkb q1; mkb q2; n0=$(cnt); FAKE_REPO='{"allow_merge_commit":false,"allow_rebase_merge":false,"allow_squash_merge":true}' GHB bash "$F" land --batch wt-q1 wt-q2; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '没开变基合并' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-q1 ] && ! grep -q 'run list --branch' "$T/ghlog"; bok "GitHub 没开变基合并：推上去跑 CI 之前就说清，一批不动" $?
for x in s1 s2 s3 s4 s5 s6 s7; do mkb $x; done; n0=$(cnt); bl wt-s1 wt-s2 wt-s3 wt-s4 wt-s5 wt-s6 wt-s7; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '之后合了 6 个' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-s1 ]; bok "巡园闸按一批几件算：合了这批会超过 6 个，整批先去巡园" $?
# 批次段落留下的工作树、分支、挂着的条件收掉，后面的段落从干净的状态接着查
for x in b5 b8 d1 d2 d3 e1 e2 f2 g4 g5 g6 g7 g8 g9 g10 g11 g12 g13 h1 h2 m5 n1 n2 o1 o2 p1 p2 q1 q2 v1 v2 v3 v4 w1 w2 z9 s1 s2 s3 s4 s5 s6 s7; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; rm -f _tmp/factory/holds/factory-h1; date +%s > _tmp/factory/last-sweep; true

mkdir -p _tmp/factory/garden-sweep-1; echo t > .factory/weeds.md; sleep 1.1; echo w > _tmp/factory/garden-sweep-1/weeds-new.md; touch_rel 2 _tmp/factory/garden-sweep-1/weeds-new.md
bash "$F" tidy > "$T/o"; has "$(cat "$T/o")" '可删 wt-acc-a1' || has "$(cat "$T/o")" '留 wt-acc-a1'; has "$(cat "$T/o")" '留 wt-y'; ok "tidy 不动没合的" $?
git worktree add -q -b done "$T/r/_tmp/wt-done" HEAD; bash "$F" tidy >/dev/null; [ -d _tmp/wt-done ]; a=$?; bash "$F" tidy --yes >/dev/null; [ $a = 0 ] && [ ! -d _tmp/wt-done ] && [ -d _tmp/wt-y ]; ok "tidy 默认只列，--yes 只删合完的" $?
bash "$F" swept >/dev/null 2>&1; [ $? -ne 0 ]; ok "台账没更新不给记巡园" $?
cp .factory/weeds.md "$T/weeds"; touch_rel 9 .factory/weeds.md; bash "$F" swept > "$T/o" 2>&1; has "$(cat "$T/o")" 'fac said'; ok "没看用户说过的话不给记巡园" $?
unset CLAUDE_CONFIG_DIR; L="$HOME/.claude/projects/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$L"; now="$(date -u +%FT%TZ)"
python3 - "$(pwd -P)" "$now" > "$L/a.jsonl" <<'E'
import json,sys
r,t=sys.argv[1:]
def p(**k): print(json.dumps(dict(timestamp=t,cwd=r,**k),ensure_ascii=False,separators=(",",":")))
p(type="user",uuid="1",origin={"kind":"human"},message={"content":"说过了别用表格"})
p(type="user",uuid="2",message={"content":"系统塞进来的 human"})
p(type="user",uuid="3",origin={"kind":"human"},message={"content":"旧话"},**{}) if 0 else print(json.dumps(dict(type="user",uuid="3",timestamp="2020-01-01T00:00:00Z",cwd=r,origin={"kind":"human"},message={"content":"很久以前的话"}),ensure_ascii=False))
p(type="assistant",message={"content":[{"type":"tool_use","input":{"file_path":"/x/skills/sk-used/SKILL.md"}}]})
p(type="assistant",message={"content":[{"type":"tool_use","input":{"command":"说说 sk-idle 是什么"}}]})
E
bash "$F" said > "$T/o"; has "$(cat "$T/o")" 别用表格 && ! has "$(cat "$T/o")" 系统塞 && ! has "$(cat "$T/o")" 很久以前; ok "said 只列用户最近亲口说的" $?
bash "$F" swept >/dev/null 2>&1; ok "看过之后能记巡园" $?; cp "$T/weeds" .factory/weeds.md; touch_rel -9 .factory/weeds.md; echo 0 > _tmp/factory/last-sweep
for s in used idle named; do mkdir -p "$HOME/.claude/skills/sk-$s"; printf -- '---\nname: sk-%s\ndescription: 干活用\n---\n' $s > "$HOME/.claude/skills/sk-$s/SKILL.md"; done
python3 -c 'import sys; p=sys.argv[1]; ls=open(p).readlines(); ls.insert(3,"disable-model-invocation: true\n"); open(p,"w").writelines(ls)' "$HOME/.claude/skills/sk-named/SKILL.md"; touch_rel -5184000 "$HOME"/.claude/skills/sk-*/SKILL.md
bash "$F" skills > "$T/o"; grep -q $'^用过\t.*sk-used' "$T/o" && grep -q $'^可删\t.*sk-idle' "$T/o" && grep -q $'^不占\t0\t.*sk-named' "$T/o"; ok "skills 分得清用过、没用过、不占地方" $?
bash "$F" health > "$T/o"; [ $? = 1 ] && has "$(cat "$T/o")" 巡园结果没读; ok "health 报没读的巡园" $?
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1; [ $? = 1 ] && has "$(cat "$T/o")" 没动静; ok "watch 抓到没动静的活" $?; wait
FAC_WATCH_POLL=1 bash "$F" watch 1 1 >/dev/null 2>&1; ok "没活时 watch 正常退出" $?
# 干完才写报告的工人：步数在涨就不算没动静
mkdir -p "$HOME/.config/factory/ext"; printf '#!/bin/sh\npython3 -c "import time; print(time.time_ns(), int(time.time()))"\n' > "$HOME/.config/factory/ext/pulse-engb"; chmod +x "$HOME/.config/factory/ext/pulse-engb"
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
bash "$F" health | grep -q 'j1.*走了'; a=$?; FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1 && ! has "$(cat "$T/o")" 没动静; ok "步数在涨，watch 不误报" $(( $? + a )); wait; rm "$HOME/.config/factory/ext/pulse-engb"
# 卡住的工人：只有时间在变、步数不涨，要报出来
printf '#!/bin/sh\ndate +"5 %%s"\n' > "$HOME/.config/factory/ext/pulse-engb"; chmod +x "$HOME/.config/factory/ext/pulse-engb"
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1; [ $? = 1 ] && has "$(cat "$T/o")" 没动静; ok "只是重试、步数不涨，watch 报得出" $?; wait
# 只读的活被掐断：记下的要留得住
printf '#!/usr/bin/env bash\nn="$1/_tmp/notes/cutoff-engn/note.sh"; bash "$n" 第一条 >/dev/null; echo 0 > "$(dirname "$n")/limit"; bash "$n" 第二条 > "$3/said"; python3 -c "import os,sys,time; t=time.time()-330; os.utime(sys.argv[1],(t,t))" "${n%%/note.sh}/notes.md"; sleep 2; exit 124\n' > "$EN/engn"; chmod +x "$EN/engn"; printf '#!/bin/sh\necho 5 $(($(date +%%s)-330))\n' > "$HOME/.config/factory/ext/pulse-engn"; chmod +x "$HOME/.config/factory/ext/pulse-engn"
mkdir -p _tmp/factory/cutoff; cp _tmp/factory/j1/brief.md _tmp/factory/cutoff/; FAC_STEP_POLL=1 FAC_ENGINES=engn bash "$F" run engn cutoff "$X" 60 调研 > "$T/o" 2>&1; a=$?; b="$(cat "$T/o")"
[ $a = 124 ] && has "$b" 第一条 && has "$b" 第二条 && has "$b" "掐断前 5 分钟" && has "$b" 别续原会话 && [ -s _tmp/factory/cutoff/out-engn/steps ]; ok "超时也交得出已查到的，说清最后什么时候动手" $?
grep -q 到点了 _tmp/factory/cutoff/out-engn/said && grep -q 边查边记 _tmp/factory/cutoff/brief.run.md; ok "到七成就提醒工人收尾" $?; rm "$HOME"/.config/factory/ext/pulse-*
# 过程打分：抽别家做的活；差评没写怎样避免就不收
mkdir -p _tmp/factory/gj/out-enga; echo r > _tmp/factory/gj/out-enga/stdout.txt; printf '{"t":"%s","job":"gj","engine":"enga","role":"作者","rc":0,"ver":"9.9.9"}\n' "$(date -u +%FT%TZ)" >> _tmp/factory/cost.jsonl
python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 engb > "$T/s1"; python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 enga > "$T/s2"; grep -q '^gj' "$T/s1" && ! grep -q '^gj' "$T/s2"; ok "打分要换一家" $?
S=_tmp/factory/garden-sweep-2; mkdir -p "$S"; echo w > "$S/weeds-new.md"; touch_rel 3 "$S/weeds-new.md"; cp "$T/s1" "$S/sample.tsv"; touch_rel 9 .factory/weeds.md; date +%s > _tmp/factory/last-said
printf 'gj\tenga\t效率\t不过\t重复读五次\t\n' > "$S/grades.tsv"; bash "$F" swept > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 怎样能避免; ok "差评没写怎样避免，不给记巡园" $?
printf 'gj\tenga\t效率\t不过\t重复读五次\t任务书里给出文件位置\n' > "$S/grades.tsv"; bash "$F" swept > "$T/o" 2>&1 && bash "$F" stats | grep -q '^9.9.9.*0%(0/1)' && ! python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 engb | grep -q '^gj'; ok "打分进总账，不重复打" $?
bash "$F" weeds | grep -q '过程差评·效率：任务书里给出文件位置'; ok "差评自动进台账" $?
# 随带的每家工人都守约定：在工作树里跑、读到任务书、报告和错误分开写、退出码原样带回、超时 124
mkdir -p "$T/ebin" "$T/ewt"; echo 任务书正文 > "$T/eb.md"; printf '#!/usr/bin/env bash\n[ "$1" = --help ] && { echo "$FAKE_HELP"; exit; }\nsleep "${FAKE_SLEEP:-0}"; { basename "$PWD"; echo "$@"; cat; }; echo 出错 >&2; exit 7\n' > "$T/ebin/cli"; chmod +x "$T/ebin/cli"; bads=""; export FAKE_HELP=
for e in "$H"/scripts/engines/*; do [ -x "$e" ] || continue; b="${e##*/}"; if [ "$b" = agy ]; then
    cp "$H/scripts/fake-agy.py" "$T/ebin/agy"; chmod +x "$T/ebin/agy"
    old_path="$PATH"; export PATH="$T/ebin:$H/scripts/compat:$PATH"
    FAC_AGY_MODEL=fixture "$e" "$T/ewt" "$T/eb.md" "$T/eo-agy" 10 && grep -Fxq 'ewt 任务书正文' "$T/eo-agy/stdout.txt" || bads+="agy "
    echo PERMISSION_TEST > "$T/agy.md"; "$e" "$T/ewt" "$T/agy.md" "$T/eo-agy" 10 && [ -s "$T/eo-agy/stdout.txt" ] || bads+="agy-PERMISSION "
    for scenario in NOALLOW EMPTY CANCEL FAIL DELAY; do
      want=1; limit=10
      if [ "$scenario" = DELAY ]; then want=124; limit=1; fi
      echo "${scenario}_TEST" > "$T/agy.md"; "$e" "$T/ewt" "$T/agy.md" "$T/eo-agy" "$limit"; r=$?
      [ "$r" = "$want" ] && [ ! -s "$T/eo-agy/stdout.txt" ] || bads+="agy-$scenario(rc=$r) "
    done
    export PATH="$old_path"; continue
  fi
  cp "$T/ebin/cli" "$T/ebin/$b"; PATH="$T/ebin:$H/scripts/compat:$PATH" "$e" "$T/ewt" "$T/eb.md" "$T/eo-$b" 20; r=$?; o="$(cat "$T/eo-$b/stdout.txt")"
  [ $r = 7 ] && has "$o" ewt && { has "$o" 任务书正文 || has "$o" eb.md; } && has "$(cat "$T/eo-$b/stderr.txt")" 出错 || bads+="$b "
  FAKE_SLEEP=5 PATH="$T/ebin:$H/scripts/compat:$PATH" "$e" "$T/ewt" "$T/eb.md" "$T/eo-$b" 1; [ $? = 124 ] || bads+="${b}超时 "; done
[ -z "$bads" ]; ok "随带的工人都守约定 $bads" $?
# 两份工作树，两份报告。只用替身和一次性仓库，配置过备份和远程也不外派。
(
  export PATH="$T/ebin:$PATH" FAC_CODEX_MODEL=test-model FAC_LOCAL_RUN=on FAC_HOST=unused
  git init -q --bare "$T/backup.git" && git remote add backup "$T/backup.git" || exit 1
  for i in 1 2; do
    git worktree add -qb "probe$i" "$T/slot $i" || exit 1
    mkdir -p "_tmp/factory/probe$i"; echo "task$i" > "_tmp/factory/probe$i/brief.md"
    FAKE_SLEEP=1 bash "$F" run codex "probe$i" "$T/slot $i" 20 调研 >/dev/null 2>&1 &
  done
  wait
  for i in 1 2; do
    o="_tmp/factory/probe$i/out-codex"; [ "$(cat "$o/rc")" = 7 ] && grep -Fxq "slot $i" "$o/stdout.txt" &&
      grep -Fxq "task$i" "$o/stdout.txt" && grep -Fxq 'exec --ephemeral --dangerously-bypass-approvals-and-sandbox --model test-model -' "$o/stdout.txt" || exit 1
  done
  [ -z "$(git -C "$T/backup.git" for-each-ref)" ]
); ok "Codex 并行派工不串任务、模型参数和退出码正确、本机模式不推备份" $?
git remote remove backup
# 用确有差异的分支验证，防止空改动先被拦。
echo change > "$T/slot 1/change"; git -C "$T/slot 1" add change; git -C "$T/slot 1" commit -qm change
! FAC_AUTHOR=codex PATH="$T/ebin:$PATH" bash "$F" accept a1 codex "$T/slot 1" > "$T/o" 2>&1 && grep -q '就是作者' "$T/o"; ok "Codex 不能给自己验收" $?
PATH="$T/ebin:$H/scripts/compat:$PATH" "$H/scripts/engines/zcode" "$T/ewt" "$T/eb.md" "$T/eo-zcode" 20; grep -q yolo "$T/eo-zcode/stdout.txt" && ! grep -q toolsearch "$T/eo-zcode/stdout.txt"; a=$?; FAKE_HELP='--toolsearch-mode' PATH="$T/ebin:$H/scripts/compat:$PATH" "$H/scripts/engines/zcode" "$T/ewt" "$T/eb.md" "$T/eo-zcode" 20; grep -q 'toolsearch-mode auto' "$T/eo-zcode/stdout.txt" && [ $a = 0 ]; ok "旧版 ZCode 不带它不认识的参数" $?
"$H/scripts/compat/timeout" 1 bash -c "(sleep 3; echo 还活着 > '$T/leak') & wait"; r=$?; sleep 3; [ $r = 124 ] && [ ! -e "$T/leak" ]; ok "没有 timeout 的机器，超时也停得干净" $?
mk nv nv; : > _tmp/wt-nv/.agents/skills/verify-x/features/README.md; git -C _tmp/wt-nv commit -qam 功能地图是空的; mk nv2 nv2; git -C _tmp/wt-nv2 rm -rqf .agents && git -C _tmp/wt-nv2 commit -qm 没验收skill; mkdir -p _tmp/factory/nv2acc; echo 验收 > _tmp/factory/nv2acc/brief.md; FAC_AUTHOR=enga bash "$F" accept nv2acc engb wt-nv2 > "$T/o2" 2>&1 && bad=1; mkdir -p _tmp/factory/nvacc; echo 验收 > _tmp/factory/nvacc/brief.md
FAC_AUTHOR=enga bash "$F" accept nvacc engb wt-nv > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '验收 skill 和功能地图还不齐' && has "$(cat "$T/o2")" '验收 skill 和功能地图还不齐'; b=$?; FAC_NO_VERIFIER=空仓库 FAC_AUTHOR=enga bash "$F" accept nvacc engb wt-nv > "$T/o" 2>&1; ! has "$(cat "$T/o")" '还不齐' && [ $a -ne 0 ] && [ $b = 0 ] && grep -q 没有验收skill _tmp/factory/bypass.tsv; ok "验收 skill 没有或不齐（空功能地图）不派验收，绕过要写理由" $?
for w in nv nv2 acc-nvacc acc-nv2acc; do git worktree remove --force _tmp/wt-$w 2>/dev/null; done; git branch -qD nv nv2 2>/dev/null; true
echo "== 体检和放行"
git init -q "$T/p"; pushd "$T/p" >/dev/null; printf '_tmp/\n' > .gitignore; echo MIT > LICENSE; { echo '[图](没有.png)'; head -c 900 /dev/zero | tr '\0' a; } > README.md
echo '{"name":"p","version":"1.0.0","description":"d","license":"MIT","repository":"x","main":"没有.js"}' > package.json; echo 'x=1' > i.js; git add -A; git commit -qm a
bash "$F" repo > "$T/o"; r=$?; [ $r -ne 0 ] && has "$(cat "$T/o")" '没有.png' && has "$(cat "$T/o")" 'main → 没有.js'; ok "体检查得出死链接和坏入口" $?
echo "k=npm_$(head -c 36 /dev/zero | tr '\0' b)" >> i.js; git commit -qam b; bash "$F" repo > "$T/o"; has "$(cat "$T/o")" '\[密钥\] i.js'; ok "体检查得出密钥" $?
echo 'x=1' > i.js; sed 1d README.md > "$T/r1" && mv "$T/r1" README.md; sed 's/没有.js/i.js/' package.json > "$T/p1" && mv "$T/p1" package.json; git commit -qam c; bash "$F" repo >/dev/null; ok "改好了体检就过" $?
bash "$F" ready > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 还差外人审; ok "没有外人审不放行" $?
mkdir -p _tmp/factory/rel; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：NO' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" "结论是：NO"; ok "外人判 NO 就不放行" $?
FAKE_SAY='**结论：YES**' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; ok "外人判 YES 就放行" $?
has "$(cat "$T/o")" '没做过发版前体验'; ok "没排版本也没做过体验的，放行时提醒一句" $?
echo .factory/ >> .git/info/exclude; mkdir -p .factory; printf '| 版本 | 状态 |\n|---|---|\n| v1 | 在做 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; FAC_NO_TRIAL=急 bash "$F" ready rel >/dev/null 2>&1; [ $? = 0 ] && [ $a -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v1 还没过'; ok "有版本规划的，发版前体验没过不放行" $?
printf '| 版本 | 状态 |\n|---|---|\n| v1 | 已发 |\n| v2 | 没开始，在做准备 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; printf '| v3 | 在做 |\n| v4 | 在做 |\n' >> .factory/versions.md; bash "$F" ready rel > "$T/o2" 2>&1; b=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && has "$(cat "$T/o")" '恰好一版' && has "$(cat "$T/o2")" 'v3 v4'; ok "版本规划里没有或有两版“在做”，都不放行" $?; rm -f .factory/versions.md
mkdir -p .factory/trial; printf '## 这版修\n| 编号 | 状态 |\n|---|---|\n| T1 | 待修 |\n' > .factory/trial/v9.md; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v9'; ok "没有版本规划、做过体验的，体验没过也不放行" $?; rm -rf .factory
echo b >> i.js; git commit -qam d; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 不是现在这个提交; ok "审完又改过要重审" $?; popd >/dev/null
echo "== 安装和更新"
V="$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$H/SKILL.md" | head -1)"
[ -n "$V" ] && grep -qF "\"version\": \"$V\"" "$H/package.json" && grep -q "^## $V\( \|\$\)" "$H/CHANGELOG.md"; ok "三处版本号一致（${V}）" $?
U="$T/up"; mkdir -p "$U"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp --exclude=assets .) | tar -x -C "$U"; cd "$U"; git init -q; unset FAC_CHANNEL FAC_AUTO_UPDATE FAC_UPDATE_CHECK FAC_DEV
rel() { sed "s/^> [0-9][^ ]* ·/> $1 ·/" SKILL.md > SKILL.md.tmp && mv SKILL.md.tmp SKILL.md; printf '# x\n\n## %s\n新的%s\n' "$1" "$1" > CHANGELOG.md; git add -A; git commit -qm "$1"; git tag "v$1"; }
rel 0.9.0; rel 0.10.0-beta.2; export CLAUDE_CONFIG_DIR="$T/cc" FACTORY_REPO="file://$U"; D="$CLAUDE_CONFIG_DIR/skills/factory"; ni() { node "$H/scripts/install.mjs" "$@"; }
CDX="$HOME/.agents/skills/factory"
mkdir -p "$T/other/.agents/skills/factory/scripts"
echo 'touch "$HOME/ran"' > "$T/other/.agents/skills/factory/scripts/update.sh"
! HOME="$T/other" ni --codex > "$T/o" 2>&1 && [ ! -e "$T/other/ran" ]; ok "不运行同名目录里的陌生更新脚本" $?
ni --codex > "$T/o" 2>&1 && grep -Fq '$factory' "$T/o" && [ -x "$CDX/fac" ] && grep -Fq '$factory' "$CDX/agents/openai.yaml" && [ ! -e "$CLAUDE_CONFIG_DIR" ]; ok "只装 Codex，不写 Claude 目录" $?
ni > "$T/o" 2>&1 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "npx 装的是正式版，不是测试版" $?
bash "$D/fac" update > "$T/o" 2>&1 && has "$(cat "$T/o")" 已经是最新; ok "没有新正式版就不动" $?
rel 0.10.0; rm -f "$HOME/.config/factory/latest-"*; bash "$D/scripts/update.sh" notice | grep -q '新版 0.10.0' && bash "$D/scripts/update.sh" notice | grep -q '新版 0.10.0'; ok "自动发现新版" $?
ls "$HOME/.config/factory/running/"* >/dev/null 2>&1; a=$?; echo > "$HOME/.config/factory/running/999999999"; bash -c 'exec -a "fac run x" sleep 30' & fp=$!; sleep 1; : > "$HOME/.config/factory/running/$fp"; bash "$D/fac" update > "$T/o" 2>&1; [ $? -ne 0 ] && [ $a -ne 0 ] && has "$(cat "$T/o")" 还有工人在跑 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "有活在跑不换版本，干完了不留登记" $?; kill $fp; wait 2>/dev/null
CLAUDE_CONFIG_DIR="$T/no-cc" ni --codex > "$T/o" 2>&1 && [ "$(bash "$CDX/fac" version | sed 's/（.*//')" = 0.10.0 ] && [ ! -e "$T/no-cc" ]; ok "Codex 重装能更新，不装 Claude 快捷命令" $?
mv "$CDX" "$T/linked"; ln -s "$T/linked" "$CDX"
! ni --codex > "$T/o" 2>&1 && grep -q 软链接 "$T/o" && [ -L "$CDX" ]; ok "安装器不切换软链接指向的检出" $?
echo x >> "$D/SKILL.md"; bash "$D/fac" update > "$T/o" 2>&1; [ $? -ne 0 ] && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "用户改过的文件不覆盖" $?; git -C "$D" checkout -q -- SKILL.md
sleep 30 & op=$!; : > "$HOME/.config/factory/running/$op"   # 登记过的进程号被别的程序占了，不算有活在跑
ni > "$T/o" 2>&1 && has "$(cat "$T/o")" 新的0.10.0 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.10.0 ]; ok "再跑一次 npx 就是更新" $?
echo 'if (' >> scripts/fac; rel 0.11.0-beta.1; bash "$D/fac" update beta > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 已退回 && [ "$(bash "$D/fac" version)" = "0.10.0（测试版通道）" ]; ok "换到测试版；新版是坏的就退回" $?
mkdir -p "$T/cc2/skills/factory"; echo 别动 > "$T/cc2/skills/factory/a"; CLAUDE_CONFIG_DIR="$T/cc2" ni >/dev/null 2>&1; [ $? -ne 0 ] && [ "$(ls "$T/cc2/skills/factory")" = a ]; ok "不覆盖别人的目录" $?
mkdir -p "$T/cc3/skills"; chmod 555 "$T/cc3/skills"; CLAUDE_CONFIG_DIR="$T/cc3" ni > "$T/o" 2>&1; r=$?; chmod 755 "$T/cc3/skills"; [ $r -ne 0 ] && has "$(cat "$T/o")" 写权限 && ! has "$(cat "$T/o")" fatal; ok "装不进去时一句话说清" $?
kill $op 2>/dev/null; unset CLAUDE_CONFIG_DIR FACTORY_REPO
# 修 bug 直接发正式版，但不许把 beta 上没转正的功能带出去
mkdir -p "$T/rb" "$T/rbin"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp .) | tar -x -C "$T/rb"; cd "$T/rb"; printf '#!/bin/sh\n[ "$1" = run ] && echo success\nexit 0\n' > "$T/rbin/gh"; chmod +x "$T/rbin/gh"
sed 's/^> [0-9][^ ]* ·/> 1.2.3 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.3"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.3\n修\n' > CHANGELOG.md; git init -q; git add -A; git commit -qm a; git init -q --bare "$T/rb.git"; git remote add origin "$T/rb.git"; git push -q origin HEAD:main HEAD:beta
rls() { READY_OK=x README_OK=x PATH="$T/rbin:$PATH" bash scripts/release > "$T/o" 2>&1; }
git checkout -q -b beta; git commit -q --allow-empty -m 新功能; git push -q origin beta; rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 没转正; ok "没转正的功能不会跟着修 bug 发出去" $?
git checkout -q -b hotfix origin/main; git commit -q --allow-empty -m 修; git push -q origin hotfix; rls && [ "$(git ls-remote origin refs/heads/main | cut -f1)" = "$(git rev-parse HEAD)" ]; ok "修 bug 不等测试期，直接发正式版" $?
printf '#!/bin/sh\ncase "$1 $2" in "run "*) echo success;; "repo view") echo me;; "pr list") [ -n "$GH_PRFAIL" ] && exit 1; echo stranger; echo me;; esac\nexit 0\n' > "$T/rbin/gh"
sed 's/^> [0-9][^ ]* ·/> 1.2.4 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.4"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.4\n修\n' > CHANGELOG.md; git commit -qam b; git push -q origin hotfix
rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 贡献者墙; a=$?; GH_PRFAIL=1 rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 查不到; b=$?
for f in README.md README.en.md; do echo '<a href="https://github.com/stranger">' >> $f; done; git commit -qam c; git push -q origin hotfix; rls; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "合了别人的 PR、没上贡献者墙不让发；gh 查不了也不让发；上了墙就能发" $?
# npx skills add 这类工具会解开软链接、不带 .git
mkdir -p "$T/cp"; (cd "$H" && tar -ch --exclude=.git --exclude=_tmp --exclude=assets .) | tar -x -C "$T/cp"; bash "$T/cp/fac" version | grep -q "^$V" && bash "$T/cp/fac" update | grep -q 'npx skills update'; ok "被别的工具复制安装也能用" $?
echo "== 场所盘点（假 ssh、假 colab，不连真机器）"
PB="$T/probebin"; mkdir -p "$PB"; rm -rf "$HOME/.config/factory/probe" "$HOME/.config/factory/places" "$HOME/.config/factory/hosts" "$HOME/.config/factory/cloud-slots" "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
cat > "$PB/fake-remote" <<'E'
#!/usr/bin/env bash
# 在受控的假远程里执行真探测脚本：PATH 只放核心命令和按环境变量造出来的工具，能藏 /proc 就藏。
set -u
cmd="${1:-}"
b64=$(printf '%s\n' "$cmd" | sed -n 's/^(echo \([^ ]*\).*/\1/p')
[ -n "$b64" ] || exit 11
R=$(mktemp -d); trap 'rm -rf "$R"' EXIT
printf '%s' "$b64" | base64 -d > "$R/script" 2>/dev/null || exit 12
mkdir -p "$R/bin" "$R/proc" "$R/home/.local/bin"
memtot="${PMEMTOT:-16}"; memfree="${PMEMFREE:-8}"
printf 'MemTotal:       %s kB\nMemAvailable:   %s kB\n' "$((memtot*1048576))" "$((memfree*1048576))" > "$R/meminfo"
case "${POS:-linux}" in macos|Darwin) : ;; *)
  cp "$R/meminfo" "$R/proc/meminfo"
  echo 'cpu  100 0 100 800 0 0 0 0 0 0' > "$R/proc/stat"
  echo "${PLOAD1:-0.50} 0.40 0.30 1/100 123" > "$R/proc/loadavg";;
esac
awkp="$(command -v awk)"; cat > "$R/bin/awk" <<EOF
#!/bin/sh
case "\${2:-}" in
/proc/meminfo) case "${POS:-linux}" in macos|Darwin) exec "$awkp" "\$@";; *) exec "$awkp" "\$1" "$R/meminfo";; esac;;
/proc/loadavg) case "${POS:-linux}" in macos|Darwin) exec "$awkp" "\$@";; *) exec "$awkp" "\$1" "$R/proc/loadavg";; esac;;
esac
exec "$awkp" "\$@"
EOF
for x in sed grep wc tr ls sleep cat; do p="$(command -v "$x")" && ln -s "$p" "$R/bin/$x"; done
cat > "$R/bin/uname" <<'F'
#!/bin/sh
case "${1:-}" in
-s) case "${POS:-linux}" in macos|Darwin) echo Darwin;; *) echo Linux;; esac;;
-m) echo x86_64;;
*) echo Linux;;
esac
F
cat > "$R/bin/nproc" <<'F'
#!/bin/sh
echo "${PCPU:-4}"
F
cat > "$R/bin/sysctl" <<'F'
#!/bin/sh
case "${2:-}" in
hw.ncpu) echo "${PCPU:-4}";;
hw.memsize) echo $(( ${PMEMTOT:-16} * 1073741824 ));;
vm.pagesize) echo 4096;;
vm.loadavg) echo "{ ${PLOAD1:-0.50} 0.40 0.30 }";;
esac
F
cat > "$R/bin/vm_stat" <<'F'
#!/bin/sh
pages=$(( ${PMEMFREE:-8} * 262144 ))
echo 'Mach Virtual Memory Statistics: (page size of 4096 bytes)'
echo "Pages free:                               ${pages}."
echo 'Pages inactive:                             0.'
F
cat > "$R/bin/df" <<'F'
#!/bin/sh
echo 'Filesystem     1K-blocks    Used Available Use% Mounted on'
echo "/dev/x           100000000 1000000 $(( ${PDISK:-40} * 1048576 ))  1% /"
F
cat > "$R/bin/curl" <<'F'
#!/bin/sh
s="${CURL_SLEEP:-0}"
[ "$s" = 0 ] || sleep "$s"
case "${PNET:-ok}" in ok) printf 200; exit 0;; *) printf 000; exit 7;; esac
F
mk() { case "$2" in ok|yes) printf '#!/bin/sh\nexit 0\n' > "$R/bin/$1"; chmod +x "$R/bin/$1";; esac; }
mkhome() { case "$2" in ok|yes) printf '#!/bin/sh\nexit 0\n' > "$R/home/.local/bin/$1"; chmod +x "$R/home/.local/bin/$1";; esac; }
mk node "${PNODE:-ok}"; mk java "${PJAVA:-ok}"; mk python3 "${PPYTHON3:-ok}"
case "${PDOCKER:-no}" in
ok) printf '#!/bin/sh\nexit 0\n' > "$R/bin/docker"; chmod +x "$R/bin/docker";;
version-only) printf '#!/bin/sh\ncase "$1" in --version|-version|version) exit 0;; info) exit 1;; esac\nexit 0\n' > "$R/bin/docker"; chmod +x "$R/bin/docker";;
esac
mk npm no; mk pnpm no; mk mvn no; mk uv no; mk bwrap no; mk sandbox-exec no
mk claude "${PCLAUDE:-no}"; mkhome devin "${PCLI_DEVIN:-no}"; mkhome zcode "${PCLI_ZCODE:-no}"; mkhome agy "${PCLI_AGY:-no}"; mkhome codex "${PCLI_CODEX:-no}"; mkhome pi "${PCLI_PI:-no}"
case "${PCHROME:-no}" in ok) mk chrome ok;; google|google-chrome) mk google-chrome ok;; chromium) mk chromium ok;; esac
cat > "$R/bin/pgrep" <<'F'
#!/bin/sh
case "${PYIELD:-no}" in yes|1) exit 0;; *) exit 1;; esac
F
chmod +x "$R/bin"/* 2>/dev/null || :
if command -v unshare >/dev/null 2>&1 && unshare -rm true 2>/dev/null; then
  unshare -rm sh -c 'mount --bind "$1/proc" /proc 2>/dev/null || :; HOME="$1/home" PATH="$1/bin" /bin/sh "$2"' sh "$R" "$R/script"
else
  HOME="$R/home" PATH="$R/bin" /bin/sh "$R/script"
fi
E
cat > "$PB/ssh" <<'E'
#!/usr/bin/env bash
# 替身 ssh，照真机行为：带 -n 时标准输入是 /dev/null（不读 stdin）；执行的是命令行最后那个参数。
# 命令必须是 base64 管道（探测脚本走命令行传）；是 sh/空/别的说明喂错了（比如还想从 stdin 喂脚本），当连不上。
nf=0; last=""
for a in "$@"; do [ "$a" = "-n" ] && nf=1; last="$a"; done
tgt="${@:(-2):1}"
echo "$tgt nf=$nf" >> "$SSH_LOG"
# 驱动自检只要一个持久假远程：base64 命令解开跑，git-upload-pack/receive-pack 这类原样跑；都落在 DRIVER_REMOTE_HOME。
# git 协议要走 stdin/stdout，不能像探测替身那样先偷吃 stdin。
if [ -n "${DRIVER_REMOTE_HOME:-}" ]; then
  mkdir -p "$DRIVER_REMOTE_HOME"; export HOME="$DRIVER_REMOTE_HOME"; cd "$HOME" || exit 1
  case "$last" in
  *base64*) b64=$(printf '%s\n' "$last" | sed -n 's/^(echo \([^ ]*\).*/\1/p'); printf '%s' "$b64" | base64 -d | bash;;
  *) bash -c "$last";;
  esac
  exit $?
fi
[ "$nf" = 0 ] && cat >/dev/null 2>&1 || true
case "$last" in *base64*) : ;; *) exit 1;; esac
case "${FAKE_MODE:-motd}" in
motd-only) echo "Welcome to $tgt"; echo "banner2"; exit 0;;
fail) exit 255;;
esac
[ -z "${SSH_DELAY:-0}" ] || [ "${SSH_DELAY:-0}" = 0 ] || sleep "$SSH_DELAY"
echo "Welcome banner 几行"; echo "another motd"
FR="$(cd "$(dirname "$0")" && pwd)/fake-remote"
exec "$FR" "$last"
E
cat > "$PB/rsync" <<'E'
#!/usr/bin/env python3
# 替身 rsync：只认识 主机:路径，把远程侧映到 DRIVER_REMOTE_HOME；本地路径不动。
import os,sys,shutil
args=[x for x in sys.argv[1:] if not x.startswith('-')]
if len(args)<2: sys.exit(1)
srcs,dest=args[:-1],args[-1]
root=os.environ.get('DRIVER_REMOTE_HOME','')
for a_ in sys.argv[1:]:
    if ':' in a_ and not a_.startswith('/'):
        if a_.split(':',1)[0] == os.environ.get('RSYNC_FAIL_HOST',''): sys.exit(1)
def mp(p):
    if ':' in p and not p.startswith('/'):
        h,r=p.split(':',1)
        return os.path.join(root,r)
    return p
dest=mp(dest)
multi=len(srcs)>1 or dest.endswith('/') or os.path.isdir(dest)
if multi: os.makedirs(dest,exist_ok=True)
else: os.makedirs(os.path.dirname(dest) or '.',exist_ok=True)
for s in srcs:
    s=mp(s); base=os.path.basename(s.rstrip('/'))
    if s.endswith('/'):
        os.makedirs(dest,exist_ok=True)
        for x in os.listdir(s):
            if x == 'note.sh': continue
            a=os.path.join(s,x); b=os.path.join(dest,x)
            if os.path.isdir(a): shutil.copytree(a,b,dirs_exist_ok=True)
            else: shutil.copy2(a,b)
    elif os.path.isdir(s): shutil.copytree(s,os.path.join(dest,base) if multi else dest,dirs_exist_ok=True)
    else: shutil.copy2(s,os.path.join(dest,base) if multi else dest)
E
cat > "$PB/colab" <<'E'
#!/usr/bin/env bash
if [ "${1:-}" = usage ]; then
  echo "[colab] A new version of Colab CLI is available: 0.8.1 (current: 0.8.0)"
  echo "[colab] Run 'colab update' to update."
  echo "[colab] To silence this check, set it in settings.json"
  echo ""
  echo "Current balance: 147.95 compute units"
  echo "Usage rate: 0.00/hr"
  echo "Active assignments: 0"
fi; exit 0
E
cat > "$PB/curl" <<'E'
#!/bin/sh
echo curl >> "$CURL_LOG"
s="${CURL_SLEEP:-0}"
[ "$s" = 0 ] || sleep "$s"
case "${PNET:-ok}" in ok) printf 200; exit 0;; *) printf 000; exit 7;; esac
E
cat > "$PB/devin" <<'E'
#!/usr/bin/env bash
# 替身 devin：devin ssh <会话号> <命令>。照真机：stdin 不是 tty 就退出；输出开头带 NUL。
echo "${2:-}" >> "$DEVIN_LOG"
if [ "${1:-}" = --cloud ]; then
  echo "cloud $*" >> "$DEVIN_LOG"
  case "${DEVIN_CLOUD_MODE:-ok}" in
    empty) exit 0;;
    # 命令中途断：先活 DEVIN_CLOUD_LOST_AFTER 秒（要活过确认窗，start 才写 sent），再往 stderr 写 DEVIN_CLOUD_LOST_TEXT、退出 1。真机那次的样子
    lost) sleep "${DEVIN_CLOUD_LOST_AFTER:-2}"; printf '%s\n' "${DEVIN_CLOUD_LOST_TEXT:-Error: Devin cloud connection lost while \"session/load\" was in flight (closed by server)}" >&2; exit 1;;
    # 会话收到了活，cli 自己正常收掉
    exit0) sleep "${DEVIN_CLOUD_LOST_AFTER:-2}"; exit 0;;
    # cli 一直挂着不退，等驱动自己的 hold 到点收它
    hang) sleep 60;;
    # hold 到点以后（stdin 已经放开）才带着非 0 退出，stderr 写 DEVIN_CLOUD_LOST_TEXT：像真 cli 被 EOF 送走，也像干到一半连接才断
    late) sleep "$(( ${FAC_CLOUD_CLI_HOLD:-120} + 1 ))"; printf '%s\n' "${DEVIN_CLOUD_LOST_TEXT:-stdin closed}" >&2; exit "${DEVIN_CLOUD_LOST_RC:-2}";;
    # 确认窗里 stderr 就是连接断了的样子，cli 自己还活着
    lost-early) printf '%s\n' "${DEVIN_CLOUD_LOST_TEXT:-Error: Devin cloud connection lost}" >&2; sleep 60;;
  esac
  # 像真 CLI 一样先从 stdin 等确认窗口；stdin 一开始就 EOF 时安静退出，测得出 fifo 没撑住。
  python3 -c 'import sys,time; t=time.time(); sys.stdin.read(); sys.exit(0 if time.time()-t>=0.8 else 1)' || exit 0
  echo received
  pf=""; prev=""; for a in "$@"; do [ "$prev" = --prompt-file ] && pf="$a"; prev="$a"; done
  if [ "${DEVIN_CLOUD_FINISH:-}" = 1 ] && [ -n "${FAC_WORKTREE:-}" ]; then
    # 照真工人：任务书末行的本轮令牌原样写进 [cloud-done] 的提交说明
    tok="$(sed -n 's/^本轮令牌：\([0-9a-f-]*\).*/\1/p' "$pf" 2>/dev/null)"; echo "token ${tok}" >> "$DEVIN_LOG"
    git -C "$FAC_WORKTREE" -c user.name=fake -c user.email=fake@example.invalid commit -q --allow-empty -m "[cloud-done] ${FAC_JOB}：完成" -m "本轮令牌：${tok}" -m report-body 2>/dev/null || true
    git -C "$FAC_WORKTREE" push -q -f origin "HEAD:refs/heads/cloud/$FAC_JOB" 2>/dev/null || true
  fi
  exit 0
fi
[ "${1:-}" = ssh ] || exit 1
[ -t 0 ] || exit 4
case "${2:-}" in devin-????*) : ;; *) exit 2;; esac
case "${3:-}" in *base64*) : ;; *) exit 3;; esac
printf '\000'
FR="$(cd "$(dirname "$0")" && pwd)/fake-remote"
PDOCKER="${PDOCKER:-ok}" PCLI_DEVIN="${PCLI_DEVIN:-yes}" exec "$FR" "$3"
E
cat > "$PB/script" <<'E'
#!/usr/bin/env bash
# 替身 script，照两种系统的真参数形状：linux 形 script -qc <命令串> /dev/null；mac 形 script -q /dev/null <命令> [参数…]。
# 两种都开个真 pty 跑命令。形状不对（参数写错系统）就退出 1，跟真 script 一样跑不起来。
runpty() {
if [ ! -t 0 ]; then cat >/dev/null 2>&1 || :; fi
python3 - "$@" <<'PY'
import os, pty, sys
argv = sys.argv[1:]
if argv[:1] == ["-c"]:
    argv = argv[1:]
pid, fd = pty.fork()
if pid == 0:
    if len(argv) == 1:
        os.execl("/bin/bash", "bash", "-c", argv[0])
    os.execlp(argv[0], *argv)
while True:
    try:
        b = os.read(fd, 4096)
    except OSError:
        break
    if not b:
        break
    os.write(1, b)
_, st = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(st) if hasattr(os, "waitstatus_to_exitcode") else os.WEXITSTATUS(st))
PY
}
# 真 script 会读调用方的 stdin；不是 tty 时替身也先读光，才能测出调用处有没有显式给 /dev/null
# 退出码也照真机：linux 形不带 -e 一律退出 0，带了 -e 才带回子进程的；macOS 自带的 script 本来就带回（它没有 -e）
if [ "${1:-}" = "-qc" ] && [ "${3:-}" = "/dev/null" ]; then
runpty -c "$2"
exit 0
fi
if [ "${1:-}" = "-e" ] && [ "${2:-}" = "-qc" ] && [ "${4:-}" = "/dev/null" ]; then
runpty -c "$3"
exit $?
fi
if [ "${1:-}" = "-q" ] && [ "${2:-}" = "/dev/null" ] && [ -n "${3:-}" ]; then
shift 2
runpty "$@"
exit $?
fi
exit 1
E
cat > "$PB/claude" <<'E'
#!/usr/bin/env bash
exit 0
E
chmod +x "$PB/colab" "$PB/curl" "$PB/devin" "$PB/script" "$PB/claude" "$PB/ssh" "$PB/fake-remote" "$PB/rsync"
export SSH_LOG="$T/sshlog" DEVIN_LOG="$T/devinlog" CURL_LOG="$T/curllog"; : > "$SSH_LOG"; : > "$DEVIN_LOG"; : > "$CURL_LOG"
PL() { PATH="$PB:$PATH" python3 "$H/scripts/places.py" "$@"; }
mkprobe() { printf '%s\n' "$1" > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"; }

# 1. 欢迎语混进输出仍解析对（负向核对：解析不认 FACPROBE1 标记行这条改回去就红）
mkprobe 'ph1 host fakeh1'
PL --now > "$T/o" 2>&1; grep -q '^ph1' "$T/o" && grep -q 'cpu\|4/16G' "$T/o" && grep -A1 '^ph1' "$T/o" | grep -q '构建'; ok "欢迎语混进探测输出仍解析对" $?

# 1b. 真探测脚本在本机跑一遍要解析得出（替身都自己吐标记行，测不到脚本本身；负向核对：脚本不打 FACPROBE1 就红）
PATH="$PB:$PATH" python3 -c "import sys,subprocess; sys.path.insert(0,'$H/scripts'); import places; o=subprocess.run(['sh','-c',places.remote_cmd(places.PROBE_SH)],capture_output=True,text=True,timeout=30).stdout; sys.exit(0 if places.parse_probe(o) else 1)"; ok "真探测脚本本机跑一遍解析得出" $?

# 1c. 本机网络探测也走 curl，自检用假 curl 不联网（负向核对：走 urllib 真联网时 CURL_LOG 是空的，这条红）
: > "$CURL_LOG"; PL --fresh --now >/dev/null 2>&1; grep -q curl "$CURL_LOG"; ok "本机网络探测走 curl，自检不联网" $?

# 2. 只有欢迎语：判连不上
rm -rf "$HOME/.config/factory/probe"; FAKE_MODE=motd-only PL --now > "$T/o" 2>&1; grep '^ph1' "$T/o" | grep -q 连不上; ok "只有欢迎语判连不上" $?

# 3. ssh 包装写死 -n：登记 3 台都探到，且每次调用都带 -n（替身没带 -n 就什么都不吐；负向核对：rsh 里拿掉 -n，三台全连不上，这条红）
printf 'pn1 host f1\npn2 host f2\npn3 host f3\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAKE_MODE=motd PL --now > "$T/o" 2>&1
a=0; for h in pn1 pn2 pn3; do grep "^$h" "$T/o" | grep -q 构建 || a=1; done
[ "$a" = 0 ] && [ "$(wc -l < "$SSH_LOG")" -ge 3 ] && ! grep -q 'nf=0' "$SSH_LOG"; ok "3 台登记全探到、每次 ssh 都带 -n" $?

# 4. 连不上进冷却：5 分钟内不再探（负向核对：冷却判断改回去，第二次又发起 ssh，这条红）
rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAKE_MODE=fail PL --now >/dev/null 2>&1; n1=$(wc -l < "$SSH_LOG")
FAKE_MODE=motd PL --now > "$T/o" 2>&1; n2=$(wc -l < "$SSH_LOG")
grep '^pn1' "$T/o" | grep -q 冷却 && [ "$n1" -ge 1 ] && [ "$n2" = "$n1" ]; ok "连不上进冷却，5 分钟内不再探" $?

# 4b. 动态项 2 分钟、静态项 24 小时分开缓存；表里写探测时间（负向核对：整份冻 24 小时不会重探，动静态一起刷会把 4 核变成 99 核，都不对）
mkprobe 'pcache host fh'
PCPU=4 PMEMFREE=8 PNET=ok PNODE=no PL --now > /dev/null 2>&1
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); k="dynamic_ts" if "dynamic_ts" in d else "ts"; d[k]-=150; json.dump(d,open(p,"w"))' "$HOME/.config/factory/probe/pcache"
: > "$SSH_LOG"
PCPU=99 PMEMFREE=1 PNET=no PNODE=no PL --now > "$T/o" 2>&1
grep '^pcache' "$T/o" | grep -q '4/16G' && grep '^pcache' "$T/o" | grep -q '空闲内存不够' && grep '^pcache' "$T/o" | grep -q '出不了网' && [ "$(wc -l < "$SSH_LOG")" -ge 1 ] && grep '^pcache' "$T/o" | grep -qE '[0-9]{2}:[0-9]{2}/[0-9]{2}:[0-9]{2}'; ok "动态项 2 分钟、静态项 24 小时分开缓存；表里写探测时间" $?

# 5. 缺工具且装不了时写出差什么（net=no 让“可装”股也不过）
mkprobe 'pt1 host fh'; rm -rf "$HOME/.config/factory/probe"
PNODE=no PNET=no PL --now > "$T/o" 2>&1; grep '^pt1' "$T/o" | grep -q '构建:node'; grep '^pt1' "$T/o" | grep -q 'node'; ok "缺工具时不能接一列写出差什么" $?

# 5b. 被墙机器不能误判连不上：假 ssh 握手睡 5 秒、三个网址各卡 3 秒（负向核对：网址串行探共 9 秒会顶破总超时，这条红）
mkprobe 'pslow host fh'
SSH_DELAY=5 CURL_SLEEP=3 PNET=no PNODE=no PJAVA=no PL --now > "$T/o" 2>&1
grep '^pslow' "$T/o" | grep -q '出不了网' && ! grep '^pslow' "$T/o" | grep -q '连不上'; ok "被墙时超时留足：显示出不了网，不误判连不上" $?

# 5c. 本机三个网址并行探：2 秒一个，串行至少 6 秒；留够余量给慢的 CI 机器（负向核对：改回串行这条红）
: > "$CURL_LOG"
start=$(date +%s)
CURL_SLEEP=2 PNET=ok PATH="$PB:$PATH" python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; sys.exit(0 if places.net_probe()=="ok" else 1)'
elapsed=$(( $(date +%s) - start ))
[ "$elapsed" -lt 5 ] && [ "$(wc -l < "$CURL_LOG" | tr -d " ")" -ge 1 ]; ok "本机三个网址并行探，不串行等" $?

# 6. 远程有 claude 报要核对
mkprobe 'pt1 host fh'; PCLAUDE=yes PL --now > "$T/o" 2>&1; grep '^pt1' "$T/o" | grep -q 要核对; ok "远程有 claude 报要核对" $?

# 5d. 工人 CLI 装在 ~/.local/bin 也探得到；探测脚本删掉补 PATH 那行就探不到（负向核对）
cmd=$(python3 - "$H" <<'PY'
import base64,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
line='export PATH="$HOME/.local/bin:$HOME"/fac/tools/*/bin:"$PATH"\n'
script=places.PROBE_SH.replace(line,"")
b64=base64.b64encode(script.encode()).decode()
print(f"(echo {b64} | base64 -d 2>/dev/null || echo {b64} | base64 -D) | sh")
PY
)
PCLI_DEVIN=yes "$PB/fake-remote" "$cmd" > "$T/probeout" 2>/dev/null || :
python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; f=places.parse_probe(open(sys.argv[1]).read()); sys.exit(0 if f and f.get("cli.devin")=="no" else 1)' "$T/probeout"; a=$?
[ "$a" = 0 ]; ok "探测脚本补 ~/.local/bin，删掉这行就探不到工人 CLI" $?

# 6b. macOS 远程用 sysctl/vm_stat 取内存：假 uname/sysctl + 藏起 /proc（负向核对：还读 /proc/meminfo 时 memfree=0，这条红）
mkprobe 'pmac host fh'
POS=Darwin PCPU=8 PMEMTOT=16 PMEMFREE=6 PL --now > "$T/o" 2>&1
grep '^pmac' "$T/o" | grep -q '8/16G' && grep '^pmac' "$T/o" | grep -q '构建:node' && ! grep '^pmac' "$T/o" | grep -q '空闲内存不够'; ok "macOS 远程内存走 sysctl/vm_stat，不读 /proc" $?

# 6c. Mac 当主控机也取得到内存（负向核对：local_facts 只读 /proc 时总数/空闲对不上，这条红）
MB="$T/macbin"; mkdir -p "$MB"
cat > "$MB/sysctl" <<'E'
#!/bin/sh
case "${2:-}" in
hw.ncpu) echo 8;;
hw.memsize) echo 17179869184;;
vm.pagesize) echo 4096;;
esac
E
cat > "$MB/vm_stat" <<'E'
#!/bin/sh
echo 'Mach Virtual Memory Statistics: (page size of 4096 bytes)'
echo 'Pages free:                             1572864.'
echo 'Pages inactive:                             0.'
E
chmod +x "$MB/sysctl" "$MB/vm_stat"
PATH="$MB:$PB:$PATH" python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; sys.platform="darwin"; f=places.local_facts(); sys.exit(0 if (f.get("cpu"),f.get("memtot"),f.get("memfree")) == ("8","16","6") else 1)'; ok "Mac 当主控机也用 sysctl/vm_stat 取内存" $?

# 6d. Chrome 认 chrome/google-chrome/chromium/chromium-browser 这几个命令名（负向核对：只认 chrome 时 google-chrome 这台红）
mkprobe 'pchrome host fh'
PCHROME=google PL --now > "$T/o" 2>&1
grep '^pchrome' "$T/o" | grep -q '界面验收' && ! grep '^pchrome' "$T/o" | grep -q '界面验收：'; ok "只装 google-chrome/chromium 也算有能跑的 Chrome" $?

# 6e. 重活看空闲核和让路信号：loadfree 够且让路进程没跑才亮（负向核对：不探测这两项永远不亮，红）
printf 'pload shared fh yield=fac-owner\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PLOAD1=0.5 PYIELD=no PL --now > "$T/o" 2>&1; grep '^pload' "$T/o" | grep -q '重活'; a=$?
PLOAD1=3.9 PYIELD=no PL --fresh --now > "$T/o2" 2>&1; grep '^pload' "$T/o2" | grep -q '重活' && b=1 || b=0
PLOAD1=0.5 PYIELD=yes PL --fresh --now > "$T/o3" 2>&1; grep '^pload' "$T/o3" | grep -q '重活' && c=1 || c=0
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "重活探测空闲核和让路信号" $?

# 7. 旧 hosts、cloud-slots 被认出
rm -f "$HOME/.config/factory/places"; printf 'oldh1\n' > "$HOME/.config/factory/hosts"; printf 'slot1\n' > "$HOME/.config/factory/cloud-slots"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1; grep -q '^oldh1' "$T/o" && grep -q '^slot1' "$T/o" && grep '^oldh1' "$T/o" | grep -q host && grep '^slot1' "$T/o" | grep -q devin-box; ok "旧 hosts、cloud-slots 被认出" $?

# 8. --grant 写入后不再列为未授权；批处理额度列得出
mkprobe 'pg1 host fg'
PL > "$T/o" 2>&1; grep -q 'code-to-colab' "$T/o" && grep -q 'devin \*' "$T/o" && grep -q '余额 147.95 单元，每小时 0.00，0 个在跑' "$T/o"; a=$?
PL --grant code-to-colab=no >/dev/null 2>&1 && PL --grant 'devin * 先问' >/dev/null 2>&1
PL > "$T/o" 2>&1; ! grep -q '^  code-to-colab' "$T/o" && ! grep -q '^  devin \*' "$T/o" && grep -q '^code-to-colab=no' "$HOME/.config/factory/policy" && grep -q '^devin \* 先问' "$HOME/.config/factory/migrate"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "--grant 写进 migrate/policy 后不再列为未授权；批处理额度列得出" $?

# 8b. --grant 校验值，替换时保留行尾注释（负向核对：codex host auto 能写入、注释被吞都红）
printf 'devin * 先问  # 问过小李\n' > "$HOME/.config/factory/migrate"; printf 'code-to-colab=no  # 先不放\n' > "$HOME/.config/factory/policy"
PL --grant 'devin * 自动' >/dev/null 2>&1 && PL --grant code-to-colab=yes >/dev/null 2>&1
grep -qx 'devin \* 自动  # 问过小李' "$HOME/.config/factory/migrate" && grep -qx 'code-to-colab=yes  # 先不放' "$HOME/.config/factory/policy"; a=$?
PL --grant 'codex host auto' >/dev/null 2>&1; b=$?
PL --grant bogus=yes >"$T/granterr" 2>&1; c=$?
! grep -q 'codex host auto' "$HOME/.config/factory/migrate" && ! grep -q '^bogus=' "$HOME/.config/factory/policy" && [ "$a" = 0 ] && [ "$b" -ne 0 ] && [ "$c" -ne 0 ] && grep -q 'yes/no' "$T/granterr" && grep -q '自动/先问/不许' "$T/granterr"; ok "--grant 校验工人决定和 policy 键值，报错说清认哪些值" $?

# 9a. devin-box 走 script+devin ssh：输出带 NUL 和 \\r 也解析对（负向核对：不洗 pty 输出或不走 devin ssh 就红）
printf 'dv1 devin-box devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1; grep '^dv1' "$T/o" | grep -q '构建:docker'; ok "devin-box 经 script+devin ssh 探到，NUL 和 \\r 洗掉" $?

# 9a1. docker 用 docker info 探：只有 --version 能跑不算（负向核对：改回 --version，version-only 这台会假绿）
mkprobe 'pdock host fh'
PDOCKER=ok PL --now > "$T/o" 2>&1; grep '^pdock' "$T/o" | grep -q '构建:docker '; a=$?
PDOCKER=version-only PL --fresh --now > "$T/o" 2>&1; grep '^pdock' "$T/o" | grep -q '构建:docker ' && b=1 || b=0
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "docker info 通了才算有 Docker" $?

# 9a1b. 云端位缓存键带会话号：同名位换会话不接着用旧缓存；写缓存先临时文件再换名
printf 'dvkey devin-box devin-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL --now >/dev/null 2>&1
printf 'dvkey devin-box devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$HOME/.config/factory/places"
PL --fresh --now >/dev/null 2>&1
ls "$HOME/.config/factory/probe/dvkey__devin-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" >/dev/null 2>&1 && ls "$HOME/.config/factory/probe/dvkey__devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" >/dev/null 2>&1; a=$?
python3 - "$H" <<'PY'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
src=open(os.path.join(sys.path[0],"places.py"),encoding="utf-8").read()
sys.exit(0 if "os.replace(tmp, path)" in src and ".tmp-" in src else 1)
PY
b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "云端位缓存键带会话号，缓存先写临时文件再换名" $?

# 9a1c. devin-agent 是逻辑位，不按 ssh 名探（负向核对：走 ssh 会调替身或判连不上，红）
printf 'da1 devin-agent no-ssh-needed\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; before=$(wc -l < "$SSH_LOG" 2>/dev/null || echo 0)
PL --now > "$T/o" 2>&1
! tail -n +$((before+1)) "$SSH_LOG" 2>/dev/null | grep -q 'no-ssh-needed' && ! grep '^da1' "$T/o" | grep -q '连不上'; ok "devin-agent 不按 ssh 名探" $?

# 9a2. devin-box 探不到也进冷却：坏会话第二次不再调 devin（负向核对：parse 出 None 只靠兜底接住、不写缓存就红）
printf 'dvx devin-box bad-session\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$DEVIN_LOG"
PL --now > "$T/o" 2>&1; n1=$(wc -l < "$DEVIN_LOG")
PL --now > "$T/o2" 2>&1; n2=$(wc -l < "$DEVIN_LOG")
grep '^dvx' "$T/o2" | grep -q 冷却 && [ "$n1" -ge 1 ] && [ "$n2" = "$n1" ]; ok "devin-box 探不到也写缓存进冷却" $?

# 9a3. script 不偷吃调用方 stdin：while read 里连调两次都在（负向核对：rsh_devin_box 不给 stdin=DEVNULL，替身 script 吃光管道，只剩 1 次，红）
: > "$T/loopcount"
printf 'a\nb\n' | while read x; do
  PATH="$PB:$PATH" python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; places.rsh_devin_box("devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", places.PROBE_SH)' >/dev/null 2>&1
  echo x >> "$T/loopcount"
done
[ "$(wc -l < "$T/loopcount" | tr -d " ")" = 2 ]; ok "script 不偷吃调用方 stdin" $?

# 9b. 本机有 claude 不报要核对，非本机才报（替身 claude 在 PATH 上，本机 cli 探测拿得到）
mkprobe 'pc1 host fh'
PCLAUDE=yes PL --now > "$T/o" 2>&1
grep '^本机' "$T/o" | grep -q 要核对 && a=1 || a=0; grep '^pc1' "$T/o" | grep -q 要核对 && b=0 || b=1
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "本机有 claude 不报，非本机才报要核对" $?

# 9c. 表格按显示宽度对齐：列不粘、同列起点相同、长名截断（负向核对：少补两格或去掉截断就红）
printf 'verylongname-fh-fh host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PCLAUDE=yes PL --now > "$T/o" 2>&1
! grep -qE '[a-zA-Z]要核对' "$T/o" && grep -q '…' "$T/o" && python3 -c '
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
rows = [l for l in lines if l.startswith(("\u672c\u673a", "verylongname", "\u540d\u5b57"))]
pos = []
def dw(text):
    import unicodedata
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in text)
for line in rows:
    hits = [line.find(" " + t + "  ") + 1 for t in ("local", "host")]
    hits = [x for x in hits if x > 0]
    pos.extend(dw(line[:x]) for x in hits[:1])
sys.exit(0 if len(rows) >= 2 and len(set(pos)) == 1 else 1)' "$T/o"; ok "表格列不粘、同列起点相同、长名截断加省略号" $?

# 9d. 授权只问装了的工人；工人表写出在哪几处（负向核对：不筛就列出 codex/pi，红）
printf 'pw1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; rm -f "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
PCLI_DEVIN=yes PL > "$T/o" 2>&1
grep -q '^  devin \*' "$T/o" && ! grep -q '^  codex \*' "$T/o" && ! grep -q '^  pi \*' "$T/o"; a=$?
PL --now > "$T/o2" 2>&1; grep '^devin' "$T/o2" | grep -q 'pw1'; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "授权只问装了的工人；工人表写出在哪几处" $?

# 9f. 装了且授权就有工人标签；授权按名字 > 类型 > *，且“不许”优先（负向核对： cli=yes/ok 不统一或 * 盖过具体的不许都红）
printf 'pa1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
hit() { grep '^pa1' "$T/o" | grep -q '工人:devin'; }
printf 'devin * 先问\ndevin host 自动\n' > "$HOME/.config/factory/migrate"
PCLI_DEVIN=yes PL --now > "$T/o" 2>&1; hit; a=$?
printf 'devin * 自动\ndevin host 不许\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit && b=1 || b=0
printf 'devin * 先问\ndevin host 先问\ndevin pa1 自动\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit; c=$?
printf 'devin * 不许\ndevin pa1 自动\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit && d=1 || d=0
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "装了且授权就有工人标签；名字 > 类型 > *，不许优先" $?

# 9e. 缺工具人话：不写键值写法（负向核对：回到键=值写法就红）
printf 'pw1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PNODE=no PNET=no PL --now > "$T/o" 2>&1
grep '^pw1' "$T/o" | grep -q 'Node 不能跑' && grep '^pw1' "$T/o" | grep -q '能放仓库' && ! grep '^pw1' "$T/o" | grep -qE '(node|net|os|type|cli\.[a-z]+)='; ok "缺工具写人话，不写键=值；仓库标签叫能放仓库" $?

# 9h. batch、ci 不是机器，不报“Node 不能跑/没探到”（负向核对：照机器推工具标签就红）
printf 'pb batch colab\npci ci x\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1
grep '^pb' "$T/o" | grep -q '只收一次性命令' && ! grep '^pb' "$T/o" | grep -qE 'Node 不能跑|没探到' && ! grep '^pci' "$T/o" | grep -qE 'Node 不能跑|没探到' && ! grep -E '^pb|^pci' "$T/o" | grep -qE '[0-9]{2}:[0-9]{2}/[0-9]{2}:[0-9]{2}'; ok "batch、ci 行不报机器工具的差因，也不装成探测过" $?

echo "== 调度（占用账、唯一循环、排队票；假场所不连真机器）"
CF="$HOME/.config/factory"; mkdir -p "$CF/ext"

# 10. 占用登记只有 lease_name() 一个出处：登记能按同一函数查到，释放后目录空；内存预留只在 free_after_leases() 扣 120 秒
rm -rf "$CF/leases"
python3 - "$H" <<'PY'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=os.getpid(); start=placing.process_start(pid); now=time.time()
row={"kind":"worker","cpu":1,"mem":3,"pid":pid,"proc_start":start,"ts":now,"remote_pid":"","job":"lj","engine":"zcode","role":"审查","project":"lp","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock():
    path=placing.write_lease(row)
assert os.path.basename(path)==placing.lease_name("本机","lp","lj","zcode")
assert placing.find_lease("本机","lp","lj","zcode")
free1=placing.free_after_leases({"cpu":"4","memtot":"8","memfree":"8","loadfree":"4"},[row],now+1)
free2=placing.free_after_leases({"cpu":"4","memtot":"8","memfree":"8","loadfree":"4"},[row],now+121)
assert free1==(3.0,5.0),free1
assert free2==(3.0,8.0),free2   # CPU 仍按预留算；内存起来后以实测为准，不重复扣
assert placing.release_lease(path,pid)
left=[x for x in os.listdir(placing.leases_dir()) if x not in (".lock","queue")]
assert not left,left
# 过期回收：进程号对但启动时间不对，也当不在；对上了就保留
row["ts"]=time.time()
with placing.lease_lock(): path=placing.write_lease(row)
placing.reap_leases([],{})
assert os.path.exists(path)
row["proc_start"]="不对"
with placing.lease_lock():
    os.unlink(path); path=placing.write_lease(row)
placing.reap_leases([],{})
assert not os.path.exists(path)
PY
ok "lease_name 唯一出处；内存预留 120 秒不重复扣；过期按进程号加启动时间回收" $?

# 11. 造一个调度专用项目：角色用审查，不碰目标/方案闸；zcode 是替身工人
SP="$T/schedproj"; git init -q --bare "$T/sp.git"; git clone -q "$T/sp.git" "$SP" 2>/dev/null; cd "$SP" || exit 2
echo a > a; echo _tmp/ > .gitignore; echo .factory/ >> .gitignore; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
cp "$EN/engb" "$EN/zcode"; chmod +x "$EN/zcode"
mkdir -p .factory _tmp/factory/sq1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"

# 12. 猜的构建工具只做排序偏好不硬拦：项目有 package.json、远程没 node，审查活照样派得出去（真机第三轮全排队的根因）；
#     明写 需要： 才硬过滤（负向核对：偏好升回硬过滤，前半红；需要行不硬，后半红）
echo '{"name":"x"}' > package.json
rm -rf "$CF/probe" "$CF/leases"
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" plan sq1 zcode 审查 > "$T/o" 2>&1
grep -q '^决定：host:fh' "$T/o" && ! grep '^远程 fh' "$T/o" | grep -q '差 构建:node'; a=$?
printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：node\n' > _tmp/factory/sq1/brief.md
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" plan sq1 zcode 审查 > "$T/o2" 2>&1
grep '^远程 fh' "$T/o2" | grep -q '差 构建:node' && grep -q '^决定：排队' "$T/o2"; b=$?
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "猜的工具只当偏好不硬拦，明写 需要： 才硬过滤" $?
rm package.json

# 13. 旧远程驱动只给退出码：out/rc 在、cost.jsonl 恰好一行、host 是这个场所；租约释放（负向核对：主体不补写就红）
printf 'rc="${DRIVER_RC:-0}"\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/cost.jsonl
DRIVER_RC=7 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" run zcode sq1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
outd="_tmp/factory/sq1/out-zcode"; [ "$a" = 7 ] && [ "$(cat "$outd/rc" 2>/dev/null)" = 7 ] && [ "$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null | tr -d " ")" = 1 ] && grep -q '"host":"fh"' _tmp/factory/cost.jsonl && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; ok "只返回退出码的旧驱动也由主体落 rc/cost，host 对，租约释放" $?

# 14. 同时起 5 个 fac run，假场所只够 1 件：任一时刻恰好 1 件落在它上面（负向核对：登记不放在同一把锁里会超过 1，红）
printf 'sleep 8; rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; : > "$T/driver-start"
pids=""; for i in 1 2 3 4 5; do mkdir -p "_tmp/factory/cq$i"; printf '# 任务\n资源：cpu=1 mem=1。\n' > "_tmp/factory/cq$i/brief.md"; env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes DRIVER_SLEEP=8 FAC_HOST=fh bash "$F" run zcode "cq$i" "$SP" 60 审查 > "$T/cq$i" 2>&1 & pids+="$! "; done
got=0; for i in 1 2 3 4 5 6 7 8 9 10; do cnt=$(find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | wc -l | tr -d ' '); [ "$cnt" = 1 ] && { got=1; break; }; sleep 1; done
cnt=$(find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | wc -l | tr -d ' ')
kill $pids 2>/dev/null || :; wait $pids 2>/dev/null || :
[ "$got" = 1 ] && [ "$cnt" = 1 ]; ok "5 个并发 fac run 抢一处只够 1 件的场所：锁里登记，恰好 1 件落上去" $?

# 14b. 排队超时照原码退出 75：out/rc 也写 75，不能写成成功（负向核对：退回 if ! …; then prc=$? 这条红）
printf 'sleep 8; rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/tq1 _tmp/factory/tq2; printf '# 任务\n资源：cpu=1 mem=1。\n' > _tmp/factory/tq1/brief.md; cp _tmp/factory/tq1/brief.md _tmp/factory/tq2/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes FAC_HOST=fh bash "$F" run zcode tq1 "$SP" 60 审查 > "$T/tq1" 2>&1 & holdrun=$!
for i in $(seq 1 20); do ls "$CF/leases" 2>/dev/null | grep -q 'tq1-zcode' && break; sleep 0.2; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fh bash "$F" run zcode tq2 "$SP" 60 审查 > "$T/tq2" 2>&1; a=$?
kill $holdrun 2>/dev/null || :; wait $holdrun 2>/dev/null || :
[ "$a" = 75 ] && [ "$(cat _tmp/factory/tq2/out-zcode/rc 2>/dev/null)" = 75 ] && [ ! -e _tmp/factory/tq2/out-zcode/stdout.txt ] && grep -q '排队超过' "$T/tq2"; ok "排队超时退出 75（不是 0），out/rc 也是 75" $?
printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf _tmp/factory/tq1 _tmp/factory/tq2

# 15. PATH 里没有 flock 也一样：python3 fcntl 兜底，5 个并发登记仍只有 1 条（负向核对：只认 flock 命令，这条红）
python3 - "$H" "$CF" "$SP" "$SP/_tmp/factory/sq1/brief.md" <<'PY'
import json,os,subprocess,sys,tempfile,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
cf=sys.argv[2]
for root,ds,fs in os.walk(os.path.join(cf,"leases"),topdown=False):
    for f in fs:
        if f!=".lock": os.unlink(os.path.join(root,f))
now=time.time(); facts={"type":"host","cpu":"1","memtot":"2","memfree":"2","loadfree":"1","steal":"0","yieldfree":"ok","net":"ok","os":"linux","cli.zcode":"yes"}
os.makedirs(os.path.join(cf,"probe"),exist_ok=True)
json.dump({"state":"ok","ts":now,"type":"host","facts":facts,"static":facts,"dynamic":facts,"static_ts":now,"dynamic_ts":now},open(os.path.join(cf,"probe","fh"),"w"))
code="""import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; r=placing.place(sys.argv[2],"cj","zcode","审查",sys.argv[3],register=True,only="fh"); sys.exit(0 if r.get("selected") else 1)"""
env=dict(os.environ); empty=tempfile.mkdtemp(); env["PATH"]=empty
ps=[subprocess.Popen([sys.executable,"-c",code,sys.argv[1],sys.argv[3],sys.argv[4]],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL) for _ in range(5)]
for x in ps: x.wait()
left=[x for x in os.listdir(os.path.join(cf,"leases")) if x not in (".lock","queue")]
sys.exit(0 if len(left)==1 else 1)
PY
ok "PATH 里没有 flock，python3 fcntl 兜底也只剩 1 件登记" $?

# 16. 排队只有一个主人：开始云端位满， ticket 只排一处；位空出来后同一循环重估并落到云端（负向核对：go/run 两处各等就回不到云端，红）
printf 'da devin-agent slot1\n' > "$CF/places"; printf 'code-to-devin-cloud=yes\n' > "$CF/policy"; : > "$CF/ext/cloud.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/cloudq; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/cloudq/brief.md
sleep 20 & holdpid=$!
python3 - "$H" "$holdpid" <<'PY'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"devin-session","cpu":4,"mem":16,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"holder","engine":"devin","role":"作者","project":"schedproj","place":"da","place_type":"devin-agent","conn":"slot1","group":"slot1"}
with placing.lease_lock(): placing.write_lease(row)
PY
env -u FAC_NO_QUEUE PATH="$PB:$PATH" FAC_QUEUE_POLL=0.2 FAC_QUEUE_MAX=5 python3 "$H/scripts/placing.py" wait --root "$SP" --job cloudq --engine devin --role 审查 --brief "$SP/_tmp/factory/cloudq/brief.md" --owner-pid $$ --only da > "$T/cloudsel" 2>"$T/clouderr" & wp=$!
sleep 1; tickets=$(find "$CF/leases/queue" -type f 2>/dev/null | wc -l | tr -d ' ')
rm -f "$CF/leases/da__schedproj__holder-devin"
wait "$wp"; a=$?; kill $holdpid 2>/dev/null || :
[ "$a" = 0 ] && [ "$tickets" = 1 ] && grep -q '"name": "da"' "$T/cloudsel"; ok "排队票只在一处登记；云端位空出来后同一循环重估并落云端" $?

# 16b. 一处开着会话时：别的工人照常用剩余容量；第二个会话不许（一处一个）。负向核对：改回整台互斥，第一条就红
python3 - "$H" <<'PYS'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
box={"name":"s1","type":"devin-box","conn":"c"}; agent={"name":"s1","type":"devin-agent","conn":"c"}
held=[{"kind":"devin-session","group":placing.lease_group(box),"cpu":2,"mem":4}]
a=placing.slot_conflicts(box,{"kind":"worker","cpu":2,"mem":3},held)
b=placing.slot_conflicts(agent,{"kind":"devin-session","cpu":2,"mem":3},held)
c=placing.slot_conflicts(agent,{"kind":"devin-session","cpu":2,"mem":3},[{"kind":"worker","group":placing.lease_group(box),"cpu":2,"mem":3}])
sys.exit(0 if a=="" and b and c=="" else 1)
PYS
ok "开着会话的机器别的工人照常用剩余容量；同一处不开第二个会话；先有工人也能开会话" $?

# 16c. 账号并发（用户 2026-12-14）：devin 自己机器上 6 个、云端位不算；zcode 不设；FAC_CAP_<工人> 可改（负向核对：旧的 devin 4/zcode 4，这条红）
python3 - "$H" <<'PYC'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
os.environ.pop("FAC_CAP_DEVIN",None); a=placing.base_context("/nonexistent","devin",True)["caps"]
os.environ["FAC_CAP_DEVIN"]="2"; b=placing.base_context("/nonexistent","devin",True)["caps"]
os.environ.pop("FAC_CAP_DEVIN",None)
sys.exit(0 if a.get("devin")==6 and "zcode" not in a and b.get("devin")==2 else 1)
PYC
ok "账号并发：devin 默认 6、zcode 不设；配了 FAC_CAP_DEVIN 照配的来" $?

# 17. 自动落到云端位时 fac run 自己发出、自己等、自己取结果：旧 cloud.sh 只提供 run/wait，主体照样写 rc/cost
cp "$EN/engb" "$EN/devin"; chmod +x "$EN/devin"; rm -rf "$CF/leases" "$CF/probe"
cat > "$CF/ext/cloud.sh" <<'E'
case "${1:-}" in
run) echo run >> "$FAC_CLOUD_LOG";;
wait) echo wait >> "$FAC_CLOUD_LOG"; printf '云端报告\n' > "$FAC_OUT/stdout.txt";;
esac
E
mkdir -p _tmp/factory/cloudrun; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/cloudrun/brief.md
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
: > "$T/cloudlog"; FAC_CLOUD_LOG="$T/cloudlog" PATH="$PB:$PATH" FAC_HOST=da bash "$F" run devin cloudrun "$SP" 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
[ "$a" = 0 ] && [ "$(cat _tmp/factory/cloudrun/out-devin/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 1 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"cloud:da"' && [ "$(tr '\n' ' ' < "$T/cloudlog")" = 'run wait ' ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; ok "落到云端位时 fac run 阻塞到 wait 取回，主体写 rc/cost 并释放租约" $?

# 18a. 仓库里的真 remote.sh 跑完整七个动作（只替 ssh/rsync）：相对 _tmp 工作树不重复前缀，note.sh 真到远程，输出/记账由主体收口
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
DRH="$T/driver-remote-home"; mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\necho remote-worker-report\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
mkdir -p _tmp/factory/dr1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr1/brief.md
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
[ "$a" = 0 ] && grep -q 报告 _tmp/factory/dr1/out-zcode/stdout.txt && [ "$(cat _tmp/factory/dr1/out-zcode/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 1 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fh"' && [ -f "$DRH/fac/out/dr1/notes/note.sh" ] && [ ! -d "$DRH/fac/work/dr1" ]; rc18a=$?; [ $rc18a = 0 ] || { echo "--18a fac out--"; cat "$T/o"; ls "$DRH/fac/out/dr1" "$DRH/fac/kit/zcode" 2>&1 | head -20; cat "$DRH/fac/out/dr1/driver.log" 2>/dev/null | tail -5; }
ok "真 remote.sh 跑通七步：_tmp 相对工作树不重复，note.sh 带到远程，主体写 rc/cost，跑完 destroy 清克隆" $rc18a

# 18b. “需要”只认行首：正文转述不硬过滤；行首才硬（负向核对：改回全文 re.search，前半红）
python3 - "$H" <<'PYUNIT'
import sys,tempfile,os
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
fd,name=tempfile.mkstemp(); os.close(fd)
open(name,"w").write("前文提到需要：node 只是转述。\n资源：cpu=1 mem=1。\n")
assert placing.brief_needs(name)[2]==[]
open(name,"w").write("资源：cpu=1 mem=1。\n需要：node docker\n")
assert placing.brief_needs(name)[2]==["node","docker"]
os.unlink(name)
PYUNIT
ok "需要行只认行首，正文转述不误当工具要求" $?

# 18c. 仓库里的真 cloud.sh 跑完整派发：fac run 传会话号也能换回位号，wait 用同一场所；假 devin 真建 cloud 分支
printf 'da devin-agent devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$CF/places"; printf '1 devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$CF/cloud-slots"
printf 'devin * 自动\n' > "$CF/migrate"; printf 'code-to-devin-cloud=yes\n' > "$CF/policy"; rm -f "$CF/ext/cloud.sh"; rm -rf "$CF/probe" "$CF/leases"
cp "$EN/engb" "$EN/devin" 2>/dev/null || :; chmod +x "$EN/devin" 2>/dev/null || :
mkdir -p _tmp/factory/dc1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dc1/brief.md
: > "$T/devinlog"; c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DEVIN_LOG="$T/devinlog" DEVIN_CLOUD_FINISH=1 PATH="$PB:$PATH" FAC_CLOUD_CONFIRM=1 FAC_CLOUD_CLI_HOLD=2 FAC_DRIVER_POLL=0.1 FAC_HOST=da bash "$F" run devin dc1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
tk="$(sed -n 's/^token //p' "$T/devinlog" | tail -1)"   # 替身从任务书末行读到的本轮令牌：取回的报告里得原样带着
[ "$a" = 0 ] && grep -q '^\[cloud-done\]' _tmp/factory/dc1/out-devin/stdout.txt && [ -n "$tk" ] && grep -q "本轮令牌：${tk}" _tmp/factory/dc1/out-devin/stdout.txt && [ "$(cat _tmp/factory/dc1/out-devin/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 1 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"cloud:da"' && grep -q -- '-r devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' "$T/devinlog"; ok "真 cloud.sh 跑通：会话号换回位号，run/wait 同场所，任务书末行的本轮令牌跟着 [cloud-done] 取回，主体写 rc/cost" $?

# 18d. devin --cloud 立刻空返回就是没发出去：start 失败，不写 sent（负向核对：删掉空返回检查就红）
rm -rf _tmp/factory/dc1/out-devin/cloud-driver; DEVIN_CLOUD_MODE=empty PATH="$PB:$PATH" FAC_CLOUD_CONFIRM=1 FAC_CLOUD_CLI_HOLD=2   FAC_JOB=dc1 FAC_WORKTREE="$SP" FAC_BRIEF="$SP/_tmp/factory/dc1/brief.md" FAC_OUT="$SP/_tmp/factory/dc1/out-devin" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PLACE_CONN=devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb   bash "$H/scripts/drivers/cloud.sh" start > "$T/o" 2>&1; a=$?
[ "$a" != 0 ] && grep -q '没发出去' "$T/o" && [ ! -e "_tmp/factory/dc1/out-devin/cloud-driver/sent" ]; ok "devin --cloud 立刻空返回按没发出去算，不误报已派" $?
rm -f "$CF/cloud-slots"

# 18. 真机第三轮场景：cloud-slots 真格式（<位号> devin-<32位hex>）、远程有 zcode/devin 没 node、项目有 package.json。
#     devin 作者活派到云端位（派 Devin 用法），zcode 审查活派到远程；本机被登记占满，plan 写出容量/在用/预留各项。
#     （负向核对：影子行不加，devin 活报“差 工人:devin”派不进云端位；明细不写，grep 容量/登记预留 红）
echo '{"name":"x"}' > package.json
printf 'rhost host fh\n' > "$CF/places"; rm -f "$CF/hosts"
printf '1 devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$CF/cloud-slots"
printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-devin-cloud=yes\ndevin-box-as-machine=yes\n' > "$CF/policy"
printf 'rc=0\n' > "$CF/ext/remote.sh"; : > "$CF/ext/cloud.sh"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PY'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PY
mkdir -p _tmp/factory/sq2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq2/brief.md
PNODE=no PCLI_ZCODE=yes PCLI_DEVIN=yes PATH="$PB:$PATH" bash "$F" plan sq2 zcode 审查 > "$T/o" 2>&1
grep -q '^决定：host:rhost' "$T/o" && ! grep '^远程 rhost' "$T/o" | grep -q '差 构建' && ! grep '^远程 rhost' "$T/o" | grep -q '差 工人'; a=$?
grep '^本机' "$T/o" | grep -q '容量' && grep '^本机' "$T/o" | grep -q '登记预留' && grep '^本机' "$T/o" | grep -q '此刻在用'; b=$?
mkdir -p _tmp/factory/sq3; printf '# 任务\n资源：cpu=2 mem=3。\n' > _tmp/factory/sq3/brief.md
PNODE=no PCLI_ZCODE=yes PCLI_DEVIN=yes PATH="$PB:$PATH" bash "$F" plan sq3 devin 作者 > "$T/o2" 2>&1
grep -q '^决定：cloud:1' "$T/o2" && ! grep '^云端位 1（派 Devin）' "$T/o2" | grep -q '差 工人'; c=$?
rm -f "$CF/cloud-slots"; python3 - "$H" <<'PY'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PY
rm package.json
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "cloud-slots 云端位同时当机器和派 Devin：作者活上云端位，审查活上没 node 的远程；plan 写清容量/在用/预留" $?

# 19. macOS 的 script 参数形状：sys.platform=darwin 时走 script -q /dev/null 命令…，替身按两种形状分别模拟
#     （负向核对：mac 形传错参数形状替身退出 1，探不到就红）
PATH="$PB:$PATH" python3 -c 'import sys; sys.platform="darwin"; sys.path.insert(0,"'"$H"'/scripts"); import places; rc,out=places.rsh_devin_box("devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", places.PROBE_SH); sys.exit(0 if rc==0 and places.parse_probe(out) else 1)'; ok "macOS 的 script 参数形状也探得到云端位" $?

# 返工第 3 轮：审查 NO 的两条中 + 三条小的。mklease <场所> <类型> <连接> <活名> <工人> <种类> <cpu> <mem> <属主进程号|dead> [远端 pid 文件]
mklease() { python3 - "$H" "$SP" "$@" <<'PY'
import subprocess,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
place,typ,conn,job,eng,kind,cpu,mem,who=sys.argv[3:12]; rp=sys.argv[12] if len(sys.argv)>12 else ""
if who=="dead":
    p=subprocess.Popen(["sleep","30"]); pid=p.pid; start=placing.process_start(pid); p.kill(); p.wait()
else: pid=int(who); start=placing.process_start(pid)
row={"kind":kind,"cpu":float(cpu),"mem":float(mem),"pid":pid,"proc_start":start,"ts":time.time(),"remote_pid":rp,"job":job,"engine":eng,"role":"审查","project":"schedproj","place":place,"place_type":typ,"conn":conn,"group":conn or place}
with placing.lease_lock(): placing.write_lease(row)
PY
}
leases() { find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | sort | tr '\n' ' '; }

# 20. 排队超时照原码退出 75，最后一行写明没派出去（负向核对：退回 if ! …; then prc=$?，退出码成 0，红）
printf 'fq host fq\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mkdir -p _tmp/factory/to1; printf '# 任务\n资源：cpu=2 mem=3。\n' > _tmp/factory/to1/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PMEMTOT=2 PMEMFREE=2 PLOAD1=0 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode to1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 75 ] && [ "$(tail -1 "$T/o")" = '没派出去：排队超过 0 分钟，各处都放不下' ] && [ "$(cat _tmp/factory/to1/out-zcode/rc)" = 75 ] && [ ! -e _tmp/factory/to1/out-zcode/stdout.txt ]; ok "排队超时退出 75（不是 0），最后一行写明没派出去，没启动工人 $a" $?

# 21. 没限定 FAC_HOST，远程启动失败（替身驱动标 fac_stage=start，rc=3）：冷却这处、重选到下一处
#     （负向核对：判断改回看 FAC_HOST——远程分支已把它换成连接名——就只调 1 次、没有冷却、退出 3，红）
printf 'ra host ra\nrb host rb\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$   # 本机占满，逼它先去远程
for j in rs1 rs2; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$j/brief.md"; done
printf 'echo "${FAC_RETRY:-0}:$FAC_HOST" >> "$DRV_LOG"\n[ "${FAC_RETRY:-0}" = 0 ] && { fac_stage=start; rc=3; } || rc=0\n' > "$CF/ext/remote.sh"; : > "$T/drvlog"
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=5 DRV_LOG="$T/drvlog" bash "$F" run zcode rs1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && [ "$(tr '\n' ' ' < "$T/drvlog")" = '0:ra 1:rb ' ] && [ "$(ls "$CF/leases/cooldowns" 2>/dev/null | tr '\n' ' ')" = 'ra__schedproj ' ] && grep -q 'start 失败' _tmp/factory/rs1/out-zcode/placement.txt && [ "$(cat _tmp/factory/rs1/out-zcode/rc)" = 0 ]; r=$?; ok "没限定 FAC_HOST 时远程启动失败：冷却这处并重选到下一处（${a}：$(tr '\n' ' ' < "$T/drvlog")）" $r

# 22. 用户用 FAC_HOST 限定了这一处，远程启动失败：不冷却、不重选，照实报失败（负向核对：不管限定都重选，驱动会被调 3 次，红）
rm -rf "$CF/leases" "$CF/probe"; : > "$T/drvlog"
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=5 DRV_LOG="$T/drvlog" FAC_HOST=ra bash "$F" run zcode rs2 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 3 ] && [ "$(tr '\n' ' ' < "$T/drvlog")" = '0:ra ' ] && [ ! -d "$CF/leases/cooldowns" ] && has "$(cat "$T/o")" 'FAC_HOST 限定了 ra'; ok "限定了 FAC_HOST 时远程启动失败：不冷却、不重选，照实报失败" $?

# 23. fac run 被 SIGKILL 后留下的死登记没有 pid 文件（远程、云端位各一条）：重派同名活，释放它并照样派出
#     （负向核对：没有 pid 文件改回“问不到、保守保留”，同名活登记失败、排满 FAC_QUEUE_MAX 退出 75，红）
printf 'ra host ra\nda devin-agent slot1\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-devin-cloud=yes\n' > "$CF/policy"
printf 'rc=0\n' > "$CF/ext/remote.sh"; printf 'case "${1:-}" in run|wait) echo "$1" >> "$FAC_CLOUD_LOG";; esac\n' > "$CF/ext/cloud.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease ra host ra sk1 zcode worker 2 3 dead
mklease da devin-agent slot1 sk2 devin devin-session 4 16 dead
for j in sk1 sk2; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$j/brief.md"; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=3 FAC_HOST=ra bash "$F" run zcode sk1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
env -u FAC_NO_QUEUE PATH="$PB:$PATH" FAC_QUEUE_MAX=3 FAC_HOST=da FAC_CLOUD_LOG="$T/cloudlog3" bash "$F" run devin sk2 "$SP" 60 审查 > "$T/o2" 2>&1; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && grep -qx '场所：ra（host）' _tmp/factory/sk1/out-zcode/placement.txt && grep -qx '场所：da（devin-agent）' _tmp/factory/sk2/out-devin/placement.txt && [ -z "$(leases)" ]; ok "被 SIGKILL 留下的无 pid 文件死登记（远程、云端位）：重派同名活能释放并派出（${a} ${b}）" $?

# 24. 这处登记不上（同键的登记文件还在，属主活着，互斥不许盖）：按排序接着试下一处，不空等
#     （负向核对：登记失败只标出来不换下一处，排满 FAC_QUEUE_MAX 退出 75，红）
printf 'ra host ra\nrb host rb\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mklease ra host ra reg zcode worker 0.1 0.1 $$
mkdir -p _tmp/factory/reg; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/reg/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=3 bash "$F" run zcode reg "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -qx '场所：rb（host）' _tmp/factory/reg/out-zcode/placement.txt && [ -f "$CF/leases/ra__schedproj__reg-zcode" ] && [ "$(leases | wc -w | tr -d " ")" = 2 ]; ok "登记失败（同键登记文件还在）接着试下一个场所，不空等；活着的那条登记没被盖（${a}）" $?

# 25. 云端位的登记带 pid 文件、属主已不在：远端结束了就释放，不误标失联；远端还在才标失联保留。
#     linux 的 script 要 -e 才带回真退出码，macOS 自带的本来就带回；两种参数形状各走一遍
#     （负向核对：linux 形去掉 -e，退出码一律 0，远端已结束的也标成失联留着，红）
printf 'dv devin-box devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; bads=""
for shape in linux darwin; do
  rm -rf "$CF/leases"; echo 999999999 > "$T/gonepid"; echo $$ > "$T/livepid"
  mklease dv devin-box devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb gone devin worker 2 3 dead "$T/gonepid"
  mklease dv devin-box devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb live devin worker 2 3 dead "$T/livepid"
  PATH="$PB:$PATH" python3 - "$H" "$shape" <<'PY' || bads+="${shape} "
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing, places
if sys.argv[2]=="darwin": sys.platform="darwin"
placing.reap_leases(places.read_places(),{})
kept=placing.find_lease("dv","schedproj","live","devin")
sys.exit(0 if not placing.find_lease("dv","schedproj","gone","devin") and kept and kept.get("lost") else 1)
PY
done
[ -z "$bads" ]; ok "远端已结束就释放登记、不误标失联；远端还在才标失联保留（script 两种参数形状都拿真退出码）${bads}" $?

# 26. 先来的大活在这处放不下时不挡后来放得下的小活；早票自己放得下的照旧先来后到（负向核对：去掉“早票自己放得下才让”，前半红）
python3 - "$H" <<'PYQ'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
ev={"name":"fh","free_cpu":2.0,"free_mem":4.0}; req={"cpu":0.5,"mem":1.0}
big={"job":"big","pid":1,"created":1,"places":["fh"],"cpu":4,"mem":8}; small={"job":"small","pid":2,"created":2,"places":["fh"],"cpu":1.6,"mem":2}
a=placing.fair_reason(ev,req,[big],9)==""                    # 大活自己在这儿放不下：小活照上
b=placing.fair_reason(ev,req,[small],9)=="排在 small 后面"    # 早票放得下、扣掉它不够：照旧让
c=placing.fair_reason(dict(ev,free_cpu=8.0,free_mem=16.0),req,[big],9)==""   # 扣掉大活还够：上
d=placing.fair_reason(ev,req,[dict(big,pid=9)],9)==""         # 自己的票不算
e=placing.fair_reason(ev,req,[big,small],9)=="排在 small 后面"  # 一张放不下、一张放得下：只让放得下的那张
sys.exit(0 if a and b and c and d and e else 1)
PYQ
ok "先来的大活放不下时不挡后来能放下的小活；早票放得下的照旧先来后到" $?
# 20. kit 只用自己的副本：引擎目录整个推进去，写死的主控机绝对路径改写成远程 kit 路径，副本可执行
mkdir -p "$T/masterkit"
printf '#!/bin/sh\nbash %s/helper.sh "$@"\n' "$T/masterkit" > "$T/masterkit/zeng"; chmod +x "$T/masterkit/zeng"
printf '#!/bin/sh\necho helper-ran\n' > "$T/masterkit/helper.sh"; chmod +x "$T/masterkit/helper.sh"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k1 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k1/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit/zeng" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ -f "$DRH/fac/kit/zcode/helper.sh" ] && [ -x "$DRH/fac/kit/zcode/engine" ] && ! grep -q "$T/masterkit" "$DRH/fac/kit/zcode/engine" && grep -q 'fac/kit/zcode' "$DRH/fac/kit/zcode/engine"; ok "kit 只用自己的副本：引擎目录全推进去，主控机绝对路径改写成 kit 相对，不引主控机路径" $?

# 20b. 显式清单：替身启动脚本照真形状（$HOME 写法调另一个目录的脚本，该脚本还引用 $HOME/.gitconfig 和假登录态目录）。
#      有 .kit 列了那个目录 → 只那个目录进 kit、引用改写；.gitconfig 和登录态的引用原样不动、没被拷（凭据不出主控机）
mkdir -p "$HOME/.claude/skills/zcode-dispatch"
printf '#!/usr/bin/env bash
grep x "$HOME/.gitconfig"
exec "$HOME/.local/share/zcode-auth/login.bin" "$@"
' > "$HOME/.claude/skills/zcode-dispatch/zcode-run.sh"; chmod +x "$HOME/.claude/skills/zcode-dispatch/zcode-run.sh"
printf '# 头部\n' > "$HOME/.claude/skills/zcode-dispatch/brief-header.md"
printf 'fake-gitconfig\n' > "$HOME/.gitconfig"; mkdir -p "$HOME/.local/share/zcode-auth"; printf 'SECRET\n' > "$HOME/.local/share/zcode-auth/login.bin"
mkdir -p "$T/masterkit2"
printf '#!/usr/bin/env bash\nexport ZCODE_SLICED=1; exec bash "$HOME/.claude/skills/zcode-dispatch/zcode-run.sh" "$1" "$2" "$3" "$4"\n' > "$T/masterkit2/zcode"; chmod +x "$T/masterkit2/zcode"
printf '$HOME/.claude/skills/zcode-dispatch\n# 注释行\n\n' > "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k2/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ -f "$DRH/fac/kit/zcode/refs0/zcode-run.sh" ] && [ -f "$DRH/fac/kit/zcode/refs0/brief-header.md" ] && ! grep -q '.claude/skills' "$DRH/fac/kit/zcode/engine" && grep -q 'fac/kit/zcode/refs0/zcode-run.sh' "$DRH/fac/kit/zcode/engine" && grep -q '\$HOME/.gitconfig' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && grep -q '\$HOME/.local/share/zcode-auth' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && ! find "$DRH/fac/kit" -name '.gitconfig' 2>/dev/null | grep -q . && ! find "$DRH/fac/kit" -name 'login.bin' 2>/dev/null | grep -q .; ok "清单列的目录进 kit 引用改写；清单外（.gitconfig、登录态）引用原样、没被拷" $?

# 20c. 没有 .kit → 什么都不额外拷：引擎目录照进，refs 一个都没有
rm -f "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k3 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k3/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
nd=$(find "$DRH/fac/kit/zcode" -maxdepth 1 -type d -name 'refs*' 2>/dev/null | wc -l | tr -d ' ')
[ $a = 0 ] && [ "$nd" = 0 ] && [ -f "$DRH/fac/kit/zcode/engine" ]; ok "没有 .kit 什么都不额外拷：refs 一个没有，引擎目录照进" $?
rm -rf "$HOME/.claude" "$HOME/.local/share/zcode-auth"; rm -f "$HOME/.gitconfig"

# 20d. 清单项指向大目录 → 报错停下没拷；指向整个 $HOME 同样报错
mkdir -p "$HOME/bigref"; dd if=/dev/zero of="$HOME/bigref/blob" bs=1M count=60 2>/dev/null
printf '#!/usr/bin/env bash\nbash "$HOME/bigref/run.sh"\n' > "$T/masterkit2/zcode"; chmod +x "$T/masterkit2/zcode"
printf '$HOME/bigref\n' > "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k4 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k4/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a != 0 ] && grep -q '50M' "$T/o" && ! find "$DRH/fac/kit" -name blob 2>/dev/null | grep -q .; ok "清单项超 50M 报错停下说哪项，没拷进去" $?
# 整个 HOME 的五种写法都报错停下；光杆的 $HOME、${HOME}、~ 以前提示“不存在”，要提示写 $HOME/<子目录>（负向核对：去掉光杆那一拦，光杆的三种红）
c=0; for w in '$HOME/' '~/' '$HOME' '${HOME}' '~'; do printf '%s\n' "$w" > "$T/masterkit2/zcode.kit"; rm -rf "$DRH/fac/kit"
  DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k4b FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k4b/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
  { [ $a != 0 ] && grep -q '整个 HOME' "$T/o" && ! find "$DRH/fac/kit" -name blob 2>/dev/null | grep -q . && { case "$w" in '$HOME/'|'~/') ;; *) grep -qF '要写 ${HOME}/<子目录>' "$T/o";; esac; }; } || { c=1; echo "--20d [$w] rc=$a: $(head -3 "$T/o" | tr '\n' '|')"; }
done
[ "$c" = 0 ]; ok "清单项是整个 HOME（带斜杠的、光杆 \$HOME 与光杆 ~）报错停下，光杆的提示写 \$HOME/<子目录>" $?
rm -rf "$HOME/bigref"

# 20e. 副本里的符号链接不改写：改写跟链接会把主控机原文件写坏
printf 'x 文本\n' > "$T/victim.sh"
mkdir -p "$T/masterkit4"; printf '#!/bin/sh\necho z\n' > "$T/masterkit4/zcode"; chmod +x "$T/masterkit4/zcode"
printf '%s 引用\n' "$T/masterkit4" > "$T/victim-link-target"; ln -s "$T/victim-link-target" "$T/masterkit4/link.sh"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k5 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k5/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit4/zcode" bash "$H/scripts/drivers/remote.sh" push >/dev/null 2>&1
grep -q "$T/masterkit4" "$T/victim-link-target"; ok "副本里的符号链接不改写：主控机原文件没被写坏" $?

# 21. 同名活再派同一处：旧 rc 不挡新一轮（start 幂等只看 pid）；顺带核 run.env 不写空模型串、evidence 取回、destroy 清克隆
printf '#!/usr/bin/env bash\nmkdir -p "$1/_tmp/evidence"; echo ev > "$1/_tmp/evidence/1.txt"; echo remote-worker-report > "$3/stdout.txt"\n' > "$EN/zcode"; chmod +x "$EN/zcode"
rm -rf "$DRH/fac/out/dr2" "$DRH/fac/work/dr2" "$SP/_tmp/wt-dr/_tmp/evidence"
mkdir -p "$DRH/fac/out/dr2"; echo 0 > "$DRH/fac/out/dr2/rc"   # 上一轮留的旧 rc：不该挡新一轮
printf 'fh host fh\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dr2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr2/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q remote-worker-report _tmp/factory/dr2/out-zcode/stdout.txt && [ -f "$SP/_tmp/wt-dr/_tmp/evidence/1.txt" ] && [ ! -d "$DRH/fac/work/dr2" ] && [ -f "$DRH/fac/out/dr2/run.env" ] && ! grep -q "FAC_DEVIN_MODEL=''" "$DRH/fac/out/dr2/run.env"; rc21=$?; [ $rc21 = 0 ] || { echo "--21 fac out--"; cat "$T/o"; ls "$DRH/fac/out/dr2" "$DRH/fac/out/dr2/o" 2>&1 | head; cat "$DRH/fac/out/dr2/driver.log" 2>/dev/null | tail -5; ls "$DRH/fac/work" 2>&1; tail -1 _tmp/factory/cost.jsonl; }
ok "同名再派清旧状态重跑；evidence 取回本机；destroy 清远程克隆；run.env 不写空模型串" $rc21

# 22. push/prepare/start 失败重选不带自动导出的 FAC_HOST：两台远程、头一台 push 失败、第二台接活
printf 'fh1 host fh1\nfh2 host fh2\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PYH'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYH
mkdir -p _tmp/factory/dr3; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr3/brief.md
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes RSYNC_FAIL_HOST=fh1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run zcode dr3 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
tail -3 _tmp/factory/cost.jsonl | grep '"job":"dr3"' | tail -1 | grep -q '"host":"fh2"'; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; rc22=$?; [ $rc22 = 0 ] || { echo "--22 fac out--"; cat "$T/o" | head -30; grep '"job":"dr3"' _tmp/factory/cost.jsonl; cat "$CF/cooldown" 2>/dev/null; }
ok "头一台 push 失败冷却重选：第二台接活跑完（重试不带自动导出的 FAC_HOST）" $rc22
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" <<'PYR'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PYR

# 23. 云端 push 生成本轮令牌写在任务书末行；pull 只把带本轮令牌的 [cloud-done] 及其祖先快进并回作者工作树，它后面多的提交不并
#     （负向核对：pull 改回并分支尖上的提交，第二条红）
#     CDR：直调仓库里的真 cloud.sh，作者工作树 _tmp/wt-dr；pushed：在 _tmp/wt-dr 上做一个提交、强推成 cloud/<活名>，工作树退回原样
CDR() { local j="$1"; shift; DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_JOB="$j" FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/$j/brief.md" FAC_OUT="$SP/_tmp/factory/$j/out-devin" FAC_PROJECT_ROOT="$SP" FAC_BASE=main bash "$H/scripts/drivers/cloud.sh" "$@"; }
pushed() { local j="$1" f="$2" subj="$3" body="${4:-}"; echo x > "_tmp/wt-dr/$f"; git -C _tmp/wt-dr add "$f"; git -C _tmp/wt-dr commit -qm "$subj" ${body:+-m "$body"}; git -C _tmp/wt-dr push -q -f origin "HEAD:refs/heads/cloud/$j" 2>/dev/null; git -C _tmp/wt-dr reset -q --hard "$(cat "$T/wtdr-head")"; }
mkdir -p _tmp/factory/cx1/out-devin; printf '# 任务\n' > _tmp/factory/cx1/brief.md
CDR cx1 push > "$T/o" 2>&1; a=$?; tok="$(tr -d ' \n' < _tmp/factory/cx1/out-devin/cloud-driver/token 2>/dev/null)"
git -C _tmp/wt-dr rev-parse HEAD > "$T/wtdr-head"
[ "$a" = 0 ] && [ -n "$tok" ] && [ "$(tail -1 _tmp/factory/cx1/out-devin/cloud-driver/brief.cloud.md)" = "本轮令牌：${tok}，[cloud-done] 那个提交说明里原样带上；不带令牌的 [cloud-done] 会被当成别的轮次的结果，不算这轮做完。" ]; rc23a=$?; [ $rc23a = 0 ] || { echo "--23a rc=$a tok=[$tok]"; cat "$T/o"; tail -2 _tmp/factory/cx1/out-devin/cloud-driver/brief.cloud.md; }
ok "云端 push 每轮生成一个令牌，写在任务书末行，要 [cloud-done] 的提交说明原样带上" $rc23a
echo cfx > _tmp/wt-dr/cfx; git -C _tmp/wt-dr add cfx; git -C _tmp/wt-dr commit -qm "[cloud-done] cx1：完成" -m "本轮令牌：${tok}" -m 本轮报告
echo after > _tmp/wt-dr/after.txt; git -C _tmp/wt-dr add after.txt; git -C _tmp/wt-dr commit -qm "done 之后多的提交"
git -C _tmp/wt-dr push -q -f origin HEAD:refs/heads/cloud/cx1 2>/dev/null; git -C _tmp/wt-dr reset -q --hard "$(cat "$T/wtdr-head")"
CDR cx1 pull > "$T/o" 2>&1
[ -f "$SP/_tmp/wt-dr/cfx" ] && [ ! -e "$SP/_tmp/wt-dr/after.txt" ] && [ "$(head -1 _tmp/factory/cx1/out-devin/stdout.txt)" = "[cloud-done] cx1：完成" ] && has "$(cat _tmp/factory/cx1/out-devin/stdout.txt)" 本轮报告; b=$?
[ "$b" = 0 ]; ok "云端 pull 把带本轮令牌的 [cloud-done] 及其祖先快进并回作者工作树，它后面多的提交不并" $?

# 24. 云端位 status 标空闲：占用账里没有它才打“空闲”，health 认这两个字
printf '1 devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$CF/cloud-slots"
bash "$H/scripts/drivers/cloud.sh" status 2>/dev/null | grep -q '空闲'; a=$?
python3 - "$H" "$$" <<'PYB'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"devin-session","cpu":4,"mem":16,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"h","engine":"devin","role":"作者","project":"schedproj","place":"da","place_type":"devin-agent","conn":"devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYB
bash "$H/scripts/drivers/cloud.sh" status 2>/dev/null | grep -q '空闲' && b=1 || b=0
rm -f "$CF/leases"/*h-devin 2>/dev/null; rm -f "$CF/cloud-slots"
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "云端位 status：空闲的位标出来，被占的不标" $?

# 25. 云端同名再派：push 先删掉 origin 上旧的 cloud/<活名>，新活没做完 poll 不报 done
echo old > _tmp/wt-dr/old.txt; git -C _tmp/wt-dr add old.txt; git -C _tmp/wt-dr commit -qm old
git -C _tmp/wt-dr push -q origin HEAD:refs/heads/cloud/cx2 2>/dev/null; git -C _tmp/wt-dr reset -q --hard HEAD~1
mkdir -p _tmp/factory/cx2; printf '# 任务\n' > _tmp/factory/cx2/brief.md
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_JOB=cx2 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/cx2/brief.md" FAC_OUT="$SP/_tmp/factory/cx2/out-devin" FAC_PROJECT_ROOT="$SP" FAC_BASE=main bash "$H/scripts/drivers/cloud.sh" push > "$T/o" 2>&1; a=$?
[ -z "$(git -C "$SP" ls-remote origin refs/heads/cloud/cx2 2>/dev/null)" ]; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "云端同名再派：push 先删掉 origin 上旧的 cloud/<活名>" $?

# 25b. 同名再派分得清是哪一轮：旧分支删掉后，上一轮的工人迟到、又 push 了同名分支（[cloud-done] 没令牌、带旧令牌）→ poll 仍 running，pull 不并回
#      （负向核对：poll、pull 改回只看 [cloud-done] 不看令牌，这条红）
git -C _tmp/wt-dr rev-parse HEAD > "$T/wtdr-head"; ST2=_tmp/factory/cx2/out-devin/cloud-driver
pushed cx2 old.txt "[cloud-done] cx2：上一轮迟到的结果"; CDR cx2 poll > "$T/o1" 2>&1; CDR cx2 pull >> "$T/o1" 2>&1
pushed cx2 old2.txt "[cloud-done] cx2：更早一轮的" "本轮令牌：20200101000000-000000000000"; CDR cx2 poll > "$T/o2" 2>&1; CDR cx2 pull >> "$T/o2" 2>&1
[ "$(head -1 "$T/o1")" = running ] && [ "$(head -1 "$T/o2")" = running ] && [ "$(git -C _tmp/wt-dr rev-parse HEAD)" = "$(cat "$T/wtdr-head")" ] && [ ! -e _tmp/wt-dr/old.txt ] && [ ! -e _tmp/wt-dr/old2.txt ] && [ ! -e _tmp/factory/cx2/out-devin/stdout.txt ]; rc25b=$?; [ $rc25b = 0 ] || { echo "--25b"; cat "$T/o1" "$T/o2"; }
ok "云端同名再派：上一轮迟到的旧结果（没令牌或旧令牌）poll 仍 running，不并回" $rc25b

# 25c. 带本轮令牌的 [cloud-done] 才算这轮做完：poll 报 done，pull 并回它和它的祖先；它后面多的提交不并（负向核对：pull 改回并分支尖上的提交，这条红）
tok="$(tr -d ' \n' < "$ST2/token")"
echo new > _tmp/wt-dr/new.txt; git -C _tmp/wt-dr add new.txt; git -C _tmp/wt-dr commit -qm "[cloud-done] cx2：本轮做完" -m "本轮令牌：${tok}" -m "本轮报告全文"; git -C _tmp/wt-dr rev-parse HEAD > "$T/dsha"
echo after > _tmp/wt-dr/after.txt; git -C _tmp/wt-dr add after.txt; git -C _tmp/wt-dr commit -qm "done 之后多的提交"
git -C _tmp/wt-dr push -q -f origin HEAD:refs/heads/cloud/cx2 2>/dev/null; git -C _tmp/wt-dr reset -q --hard "$(cat "$T/wtdr-head")"
CDR cx2 poll > "$T/o3" 2>&1; a=$?; CDR cx2 pull > "$T/o4" 2>&1
[ "$a" = 0 ] && [ "$(cat "$T/o3")" = "done rc=0" ] && [ "$(git -C _tmp/wt-dr rev-parse HEAD)" = "$(cat "$T/dsha")" ] && [ -f _tmp/wt-dr/new.txt ] && [ ! -e _tmp/wt-dr/after.txt ] && [ "$(head -1 _tmp/factory/cx2/out-devin/stdout.txt)" = "[cloud-done] cx2：本轮做完" ] && has "$(cat _tmp/factory/cx2/out-devin/stdout.txt)" 本轮报告全文; rc25c=$?; [ $rc25c = 0 ] || { echo "--25c"; cat "$T/o3" "$T/o4"; git -C _tmp/wt-dr log --oneline -4; }
ok "云端本轮做完：带本轮令牌的 [cloud-done] poll 报 done，pull 并回它和它的祖先" $rc25c

# 25d. 删旧分支失败（远端拒绝、连接中途断）→ push 报错停下：rc 非 0、说清怎么手动删、作者工作树没动、任务书没写
#      （负向核对：删失败改回悄悄放过，这条红）
git -C _tmp/wt-dr rev-parse HEAD > "$T/wtdr-head"; mkdir -p _tmp/factory/cx3/out-devin; printf '# 任务\n' > _tmp/factory/cx3/brief.md
echo stale > _tmp/wt-dr/stale.txt; git -C _tmp/wt-dr add stale.txt; git -C _tmp/wt-dr commit -qm "[cloud-done] cx3：上一轮的旧结果"
git -C _tmp/wt-dr push -q origin HEAD:refs/heads/cloud/cx3 2>/dev/null; git -C _tmp/wt-dr reset -q --hard "$(cat "$T/wtdr-head")"
cat > "$T/sp.git/hooks/update" <<'E'
#!/usr/bin/env bash
[ "$1" = refs/heads/cloud/cx3 ] && [ "$3" = 0000000000000000000000000000000000000000 ] && { echo "deletion not allowed" >&2; exit 1; }
exit 0
E
chmod +x "$T/sp.git/hooks/update"; CDR cx3 push > "$T/o1" 2>&1; a=$?
cat > "$T/sp.git/hooks/update" <<'E'
#!/usr/bin/env bash
[ "$1" = refs/heads/cloud/cx3 ] && [ "$3" = 0000000000000000000000000000000000000000 ] && kill -9 "$PPID"   # 照连接中途断：receive-pack 没了
exit 0
E
CDR cx3 push > "$T/o2" 2>&1; b=$?; rm -f "$T/sp.git/hooks/update"
[ "$a" != 0 ] && [ "$b" != 0 ] && has "$(cat "$T/o1")" 'push origin --delete cloud/cx3' && has "$(cat "$T/o2")" 'push origin --delete cloud/cx3' && [ "$(git -C _tmp/wt-dr rev-parse HEAD)" = "$(cat "$T/wtdr-head")" ] && [ -z "$(git -C _tmp/wt-dr status --porcelain)" ] && [ ! -e _tmp/wt-dr/stale.txt ] && [ ! -e _tmp/factory/cx3/out-devin/cloud-driver/brief.cloud.md ] && [ -n "$(git -C "$SP" ls-remote origin refs/heads/cloud/cx3 2>/dev/null)" ]; rc25d=$?; [ $rc25d = 0 ] || { echo "--25d rc=$a/$b"; cat "$T/o1" "$T/o2"; git -C _tmp/wt-dr status --porcelain; }
ok "云端同名再派：删旧分支失败（远端拒绝、连接断）push 报错停下、说清怎么手动删，作者工作树没动" $rc25d
for j in cx1 cx2 cx3; do git -C "$SP" push -q origin ":refs/heads/cloud/$j" 2>/dev/null; done

# 25e. 云端命令中途断了（过了确认窗 cli 才带着非 0 退出，活其实没派出去）：cli 一退出，下一次 poll 就报 done rc=75，stderr 末尾那句原文跟着打出来；wait 认多行输出、照 75 退出
#      （负向核对：poll 里去掉查 cli.rc 那道，这条红：poll 一直 running、wait 等满 FAC_TMO 撒手；wait 还拿整段输出比 done rc=，也红）
#      CDL：直调仓库里的真 cloud.sh，假 devin 的模式和要写的那句从环境变量带进去；cdlrc：等 cli 的退出码写下来（最多 20 秒）
printf 'da devin-agent devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$CF/places"; printf '1 devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n' > "$CF/cloud-slots"
printf 'devin * 自动\n' > "$CF/migrate"; printf 'code-to-devin-cloud=yes\n' > "$CF/policy"; rm -f "$CF/ext/cloud.sh"; rm -rf "$CF/probe" "$CF/leases"
cp "$EN/engb" "$EN/devin" 2>/dev/null || :; chmod +x "$EN/devin" 2>/dev/null || :
LOSTTXT='Error: Devin cloud connection lost while "session/load" was in flight (closed by server)'
CDL() { local j="$1"; shift; DEVIN_LOG="$T/devinlog" DEVIN_CLOUD_MODE="${DEVIN_CLOUD_MODE:-ok}" DEVIN_CLOUD_LOST_TEXT="${DEVIN_CLOUD_LOST_TEXT:-}" DEVIN_CLOUD_LOST_AFTER="${DEVIN_CLOUD_LOST_AFTER:-2}" PATH="$PB:$H/scripts/compat:$PATH" FAC_JOB="$j" FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/$j/brief.md" FAC_OUT="$SP/_tmp/factory/$j/out-devin" FAC_PROJECT_ROOT="$SP" FAC_BASE=main FAC_PLACE_CONN=devin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb FAC_CLOUD_CONFIRM="${FAC_CLOUD_CONFIRM:-1}" FAC_CLOUD_CLI_HOLD="${FAC_CLOUD_CLI_HOLD:-4}" FAC_TMO="${FAC_TMO:-5}" bash "$H/scripts/drivers/cloud.sh" "$@"; }   # FAC_TMO：wait 等不到结论时多久撒手（缺省是 4 小时）
cdlrc() { local i; for i in $(seq 1 200); do [ -s "$1/cli.rc" ] && return 0; sleep 0.1; done; return 1; }
ST1=_tmp/factory/cl1/out-devin/cloud-driver; mkdir -p _tmp/factory/cl1; printf '# 任务\n' > _tmp/factory/cl1/brief.md
DEVIN_CLOUD_MODE=lost DEVIN_CLOUD_LOST_TEXT="$LOSTTXT" CDL cl1 push > "$T/o" 2>&1; a=$?
DEVIN_CLOUD_MODE=lost DEVIN_CLOUD_LOST_TEXT="$LOSTTXT" CDL cl1 start > "$T/o1" 2>&1; b=$?
cdlrc "$ST1"; rc="$(cat "$ST1/cli.rc" 2>/dev/null)"
t0=$(date +%s); DEVIN_CLOUD_MODE=lost CDL cl1 poll > "$T/o2" 2>&1; c=$?; el=$(( $(date +%s) - t0 ))   # cli 退出后的第一次 poll
DEVIN_CLOUD_MODE=lost CDL cl1 wait > "$T/o3" 2>&1; w=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$(cat "$T/o1")" = sent ] && [ -e "$ST1/sent" ] && [ "$rc" = 1 ] && [ $c = 0 ] && [ "$(tail -1 "$T/o2")" = "done rc=75" ] && has "$(cat "$T/o2")" "$LOSTTXT" && [ $el -le 5 ] && [ $w = 75 ] && has "$(cat "$T/o3")" "$LOSTTXT"; rc25e=$?
[ $rc25e = 0 ] || { echo "--25e push=$a start=$b clirc=$rc poll=$c/${el}s wait=$w"; cat "$T/o" "$T/o1" "$T/o2" "$T/o3"; }
ok "云端命令中途断了（确认窗后 cli 带着 1 退出、活没派出去）：cli 一退出下一次 poll 就报 done rc=75，带上 stderr 末尾那句原文；wait 照 75 退出" $rc25e

# 25f. cli 退出码 0（会话收到了活、cli 自己收掉）和 124（被确认窗的 hold 到点收掉）：都说不出活没发出去，poll 照旧 running
#      （负向核对：cli.rc 一存在就当断了，或 124 不放过，这条红）
DEVIN_CLOUD_MODE=exit0 CDL cl1 push >/dev/null 2>&1; DEVIN_CLOUD_MODE=exit0 CDL cl1 start > "$T/o1" 2>&1; b=$?; cdlrc "$ST1"; r0="$(cat "$ST1/cli.rc" 2>/dev/null)"
DEVIN_CLOUD_MODE=exit0 CDL cl1 poll > "$T/o2" 2>&1; o2="$(cat "$T/o2")"
FAC_CLOUD_CLI_HOLD=2 DEVIN_CLOUD_MODE=hang CDL cl1 push >/dev/null 2>&1; FAC_CLOUD_CLI_HOLD=2 DEVIN_CLOUD_MODE=hang CDL cl1 start > "$T/o3" 2>&1; b2=$?; cdlrc "$ST1"; r1="$(cat "$ST1/cli.rc" 2>/dev/null)"
FAC_CLOUD_CLI_HOLD=2 DEVIN_CLOUD_MODE=hang CDL cl1 poll > "$T/o4" 2>&1; o4="$(cat "$T/o4")"
[ "$b" = 0 ] && [ "$b2" = 0 ] && [ "$r0" = 0 ] && [ "$o2" = running ] && [ "$r1" = 124 ] && [ "$o4" = running ]; rc25f=$?
[ $rc25f = 0 ] || { echo "--25f start=$b/$b2 clirc=$r0/$r1 poll=[$o2][$o4]"; cat "$T/o1" "$T/o3"; }
ok "云端 cli 退出码是 0 或 124（自己收掉、被 hold 到点收掉）：poll 照旧 running，不当成没派出去" $rc25f
# 25i. hold 到点以后（stdin 已经放开）才带着非 0 退的：真 cli 遇到 EOF 退出码是几验不了，stderr 不像断连就照旧 running；stderr 像断连（干到一半连接才断）才报 done rc=75
#      （负向核对：到点以后退的只看退出码，前一遍红；只认到点以前退的，后一遍红）
badi=0
for txt in 'stdin closed, bye' "$LOSTTXT"; do
  FAC_CLOUD_CLI_HOLD=2 DEVIN_CLOUD_MODE=late DEVIN_CLOUD_LOST_TEXT="$txt" CDL cl1 push >/dev/null 2>&1
  FAC_CLOUD_CLI_HOLD=2 DEVIN_CLOUD_MODE=late DEVIN_CLOUD_LOST_TEXT="$txt" CDL cl1 start > "$T/o1" 2>&1; b=$?; cdlrc "$ST1"; r2="$(cat "$ST1/cli.rc" 2>/dev/null)"; h2="$(cat "$ST1/cli.hold" 2>/dev/null)"
  FAC_CLOUD_CLI_HOLD=2 DEVIN_CLOUD_MODE=late CDL cl1 poll > "$T/o2" 2>&1; o="$(tail -1 "$T/o2")"
  want=running; has "$txt" 'connection lost' && want="done rc=75"
  [ "$b" = 0 ] && [ "$r2" = 2 ] && [ "$o" = "$want" ] && { [ "$want" = running ] || has "$(cat "$T/o2")" "$txt"; }; rc=$?
  [ $rc = 0 ] || { echo "--25i start=$b clirc=$r2 hold=[$h2] poll=[$o]"; cat "$T/o2"; }
  badi=$((badi+rc))
done
[ "$badi" = 0 ]; ok "云端 cli 到 hold 到点以后才带非 0 退出：stderr 不像断连照旧 running，像断连（干到一半才断）才报 done rc=75" $?

# 25g. 确认窗里 stderr 已经是连接断了的样子（connection lost、closed by server、Error: 开头），cli 自己还活着：start 不再等，按没发出去算、不写 sent、把 cli 收掉；
#      像但不是的（Warning: lost connection）不误判（负向核对：start 不查 stderr，前四遍都写 sent，这条红）
badg=""; i=0
for txt in "$LOSTTXT" 'Error: policy denied by org' 'warn: retrying, connection lost once' 'warn: stream closed by server'; do i=$((i+1))
  DEVIN_CLOUD_MODE=lost-early DEVIN_CLOUD_LOST_TEXT="$txt" CDL cl1 push >/dev/null 2>&1
  DEVIN_CLOUD_MODE=lost-early DEVIN_CLOUD_LOST_TEXT="$txt" CDL cl1 start > "$T/o" 2>&1; rc=$?
  { [ $rc != 0 ] && has "$(cat "$T/o")" 没发出去 && has "$(cat "$T/o")" "$txt" && [ ! -e "$ST1/sent" ]; } || badg+="第${i}遍 rc=${rc}：$(tr '\n' '|' < "$T/o")；"
  DEVIN_CLOUD_MODE=ok CDL cl1 destroy >/dev/null 2>&1
done
txt='Warning: lost connection to telemetry, retrying'
DEVIN_CLOUD_MODE=lost-early DEVIN_CLOUD_LOST_TEXT="$txt" CDL cl1 push >/dev/null 2>&1
DEVIN_CLOUD_MODE=lost-early DEVIN_CLOUD_LOST_TEXT="$txt" CDL cl1 start > "$T/o" 2>&1; rc=$?
{ [ "$rc" = 0 ] && [ "$(cat "$T/o")" = sent ]; } || badg+="像但不是的 rc=${rc}：$(tr '\n' '|' < "$T/o")；"
DEVIN_CLOUD_MODE=ok CDL cl1 destroy >/dev/null 2>&1
[ -z "$badg" ]; ok "确认窗里 stderr 已是连接断了的样子（cli 还活着）：start 按没发出去算、不写 sent；像但不是的不误判${badg:+ → $badg}" $?

# 25h. fac run 遇到云端命令中途断：一个轮询周期内就以 75 退出，输出里有那句原文，不白等到时限
#      （负向核对：poll 里去掉查 cli.rc 那道，这条要等满时限才红）
mkdir -p _tmp/factory/cl2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/cl2/brief.md
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
t0=$(date +%s); DEVIN_LOG="$T/devinlog" DEVIN_CLOUD_MODE=lost DEVIN_CLOUD_LOST_TEXT="$LOSTTXT" PATH="$PB:$PATH" FAC_CLOUD_CONFIRM=1 FAC_CLOUD_CLI_HOLD=4 FAC_DRIVER_POLL=0.1 FAC_HOST=da bash "$F" run devin cl2 "$SP" 60 审查 > "$T/o" 2>&1; a=$?; el=$(( $(date +%s) - t0 ))
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
O25=_tmp/factory/cl2/out-devin
[ "$a" = 75 ] && [ "$(cat "$O25/rc" 2>/dev/null)" = 75 ] && has "$(cat "$T/o")" "$LOSTTXT" && has "$(cat "$T/o")" 失败原因 && ! has "$(cat "$T/o")" 工人没留下错误信息 && [ "$(tail -1 "$O25/driver-poll.log" 2>/dev/null)" = "done rc=75" ] && [ $el -le 20 ] && [ $((c1-c0)) = 1 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"rc":75'; rc25h=$?
[ $rc25h = 0 ] || { echo "--25h fac=$a 用时${el}s rc文件=$(cat "$O25/rc" 2>&1)"; head -30 "$T/o"; }
ok "fac run 遇到云端命令中途断：很快以 75 退出，输出里有 stderr 那句原文，不白等到时限" $rc25h
rm -f "$CF/cloud-slots"; for j in cl1 cl2; do git -C "$SP" push -q origin ":refs/heads/cloud/$j" 2>/dev/null; done

# 26. 远程同名再派时上一轮工人还在跑：start 报错不悄悄接（记号比 pid 新=新一轮）；同一轮重试（pid 比记号新）照报 running
mkdir -p "$DRH/fac/out/dr9"
sleep 30 & hold9=$!; echo "$hold9" > "$DRH/fac/out/dr9/worker.pid"
python3 -c 'import os,sys,time; [(open(p,"a").close(), os.utime(p,(time.time()-int(s),)*2)) for p,s in zip(sys.argv[1::2],sys.argv[2::2])]' "$DRH/fac/out/dr9/pushed" 300 "$DRH/fac/out/dr9/worker.pid" 600   # macOS 的 touch 不认 -d '5 minutes ago'
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=dr9 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/dr9/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" bash "$H/scripts/drivers/remote.sh" start > "$T/o" 2>&1; a=$?
touch "$DRH/fac/out/dr9/worker.pid"   # pid 比 pushed 新=同一轮重试
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=dr9 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/dr9/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" bash "$H/scripts/drivers/remote.sh" start > "$T/o2" 2>&1; b=$?
kill $hold9 2>/dev/null || :
[ "$a" != 0 ] && grep -q '还在跑' "$T/o" && [ "$b" = 0 ] && grep -q running "$T/o2"; ok "远程接旧活报错说出怎么办；同一轮重试 start 照报 running" $?

# 29. 远程克隆带上提交署名：主控机作者工作树的 user.name、user.email（生效值）写进远程克隆的本地 config，引号、空格、中文原样过去，
#     远程工人第一次提交就用它，远程全局配置没碰（负向核对：start 里不写 config、写进全局、或值不经 q 转义，这条红）
#     假邮箱不带引号：git 提交时自己会吃掉署名里的引号，那是 git 的事，跟驱动无关；引号放在名字里比
# 30. 主控机没配署名：远程克隆不写、远程提交照旧失败，fac run 的输出里提示一行（负向核对：删掉驱动或 fac 里那行提示，这条红）
#     两头共用一份空的“全局配置”：主控机的署名只来自作者工作树的本地 config，远程机照真机没配署名；没署名那遍加 user.useConfigOnly，免得 git 用主机名自己拼一个
: > "$T/d6-gitconfig"
printf '#!/usr/bin/env bash
mkdir -p "$3"
git -C "$1" config --local --get user.name > "$3/local-name.txt" 2>/dev/null
git -C "$1" config --local --get user.email > "$3/local-email.txt" 2>/dev/null
git -C "$1" commit -q --allow-empty -m 替身提交; echo "$?" > "$3/commit.rc"
git -C "$1" log -1 --format="%%an%%n%%ae" > "$3/author.txt" 2>/dev/null
echo remote-worker-report > "$3/stdout.txt"
' > "$EN/zcode"; chmod +x "$EN/zcode"
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
git -C _tmp/wt-dr config user.name "替身 \"作者\" 张三 O'Neil"; git -C _tmp/wt-dr config user.email '替身 邮箱@example.invalid'
want_name="$(git -C _tmp/wt-dr config user.name)"; want_email="$(git -C _tmp/wt-dr config user.email)"
mkdir -p _tmp/factory/d61; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/d61/brief.md
GIT_CONFIG_GLOBAL="$T/d6-gitconfig" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode d61 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O61=_tmp/factory/d61/out-zcode
[ "$a" = 0 ] && [ "$(cat "$O61/commit.rc" 2>/dev/null)" = 0 ] && [ "$(cat "$O61/local-name.txt" 2>/dev/null)" = "$want_name" ] && [ "$(cat "$O61/local-email.txt" 2>/dev/null)" = "$want_email" ] && [ "$(cat "$O61/author.txt" 2>/dev/null)" = "$want_name
$want_email" ] && ! has "$(cat "$T/o")" 没配提交署名 && [ ! -s "$T/d6-gitconfig" ] && [ ! -e "$DRH/.gitconfig" ]; rc29=$?; [ $rc29 = 0 ] || { echo "--29 fac out--"; head -30 "$T/o"; for f in commit.rc local-name.txt local-email.txt author.txt; do echo "[$f] $(cat "$O61/$f" 2>&1 | tr '\n' '|')"; done; }
ok "远程克隆带上主控机的提交署名：引号、空格、中文原样，远程工人第一次提交就用它；远程全局配置没碰" $rc29
git -C _tmp/wt-dr config --unset user.name; git -C _tmp/wt-dr config --unset user.email
mkdir -p _tmp/factory/d62; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/d62/brief.md
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true GIT_CONFIG_GLOBAL="$T/d6-gitconfig" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode d62 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O62=_tmp/factory/d62/out-zcode
[ "$a" = 0 ] && grep -q '^提示：.*没配提交署名.*user.name、user.email' "$T/o" && [ ! -s "$O62/local-name.txt" ] && [ ! -s "$O62/local-email.txt" ] && [ "$(cat "$O62/commit.rc" 2>/dev/null)" != 0 ] && [ ! -s "$T/d6-gitconfig" ] && [ ! -e "$DRH/.gitconfig" ]; rc30=$?; [ $rc30 = 0 ] || { echo "--30 fac out--"; head -30 "$T/o"; for f in commit.rc local-name.txt local-email.txt; do echo "[$f] $(cat "$O62/$f" 2>&1 | tr '\n' '|')"; done; }
ok "主控机没配署名：远程克隆不写、远程提交照旧失败，fac run 输出提示一行" $rc30

# 27. macOS bash 3.2 没有 mapfile：fac 里不许出现（负向核对：写回 mapfile 就红）
! grep -q 'mapfile' "$H/scripts/fac"; ok "fac 不用 mapfile（macOS bash 3.2）" $?

# 28. rc=0 也把“不能快进留在 refs/fac”打出来：fac 退出打印段读 driver-pull.log（负向核对：删掉就红）
grep -q '不能快进' "$H/scripts/fac"; ok "rc=0 也把不能快进留在 refs/fac 打出来" $?
echo "== 泵（持续派活：矩阵每格一条；全在本机假工人，不连真机器）"
cd "$SP" || exit 2
rm -rf "$CF/leases" "$CF/probe" .factory/queue .factory/pump; rm -f "$CF/places" "$CF/cloud-slots"   # 只剩本机一个场所
# 本机容量钉死，不跟跑自检那台机器的忙闲走：FAC_SELF_LOCAL 是 places.py 本机探测的自检专用口子，泵的试放和它起的 fac run（现探那条路）都认。
# 这一节钉的是 4 核全空（loadfree=4）、内存 8G 可用：要 0.5 核的活得有空位才派；要 99 核的活超过钉的 4 核，永远留队。
# 放得下几件只看钉的数、任务书要的数和用例自己登记的占用。35b/35c 只看假场所 fh，容量由 PCPU/PLOAD1/PMEM* 钉。
# 换钉的数前先清探测缓存“$CF/probe”（静态项缓存一天，不清会拿旧钉的核数）；这一节跑完 unset，后面几节照常读真机器。
export FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md   # 目标闸放行作者
cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
out="$3"; job=$(basename "$(dirname "$out")")
rc=0; say=""
case "$job" in
  *prace-审查) sleep 6 ;;
  *prearly-审查) sleep 2 ;;
  *pgap-审查) sleep 1 ;;
  *prearly) sleep 3 ;;
  *slow*) sleep 10 ;;
  *medium*) sleep 1 ;;
  *) sleep 0.2 ;;
esac
case "$job" in
  *bad*) rc=3 ;;
  *prace-验收) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *prearly-验收) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *pgap-验收) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *prearly-审查) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *pgap-审查) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *no1*) say="结论：NO" ;;
  *-审查|*-验收) say="结论：YES" ;;
esac
printf '报告\n%s\n' "$say" > "$out/stdout.txt"
echo "$rc" > "$out/rc"; exit "$rc"
E
cp "$EN/zcode" "$EN/devin"; chmod +x "$EN/zcode" "$EN/devin"
export FAC_ENGINES="zcode devin"
qjob() { mkdir -p ".factory/queue/$1"; printf '角色：%s\n引擎：%s\n资源：cpu=%s mem=1\n%s\n# 任务\n' "$2" "$3" "$4" "$5" > ".factory/queue/$1/brief.md"; }
start_pump() { FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
stop_pump() { kill "$PUMPPID" 2>/dev/null || :; wait "$PUMPPID" 2>/dev/null || :; }
killgrp() { [ -n "$1" ] && [ "$1" != "$$" ] && kill -- -"$1" 2>/dev/null || :; }   # 泵派的活各自一个进程组；绝不打到自检自己（占用账里伪造的占用写过自检的进程号）
waitfor() { local i; for i in $(seq 1 "${2:-40}"); do eval "$1" && return 0; sleep 0.5; done; return 1; }   # 第二个参数：最多等几个半秒
setup_cap_host() {
  printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"
  cat > "$CF/ext/remote.sh" <<'E'
case "$job" in
  *cap2-long*) sleep "${CAP_LONG_S:-150}" ;;
  *slow*) sleep 3 ;;
  *) sleep 0.5 ;;
esac
printf '报告\n' > "$out/stdout.txt"
rc=0
E
  rm -rf "$CF/probe" "$CF/leases"
}
start_cap_pump() { PATH="$PB:$PATH" PCPU="${1:-4}" PLOAD1=0 PMEMTOT=8 PMEMFREE=8 PCLI_ZCODE=yes PCLI_DEVIN=yes FAC_HOST=fh FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
clear_cap_host() { rm -f "$CF/places" "$CF/migrate" "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; }
deadpit() { python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)'; }

# 19z. 本机容量只看钉的数（负向核对：口子失效时，空闲机器上这条也会派出活而红）。改钉成忙机器——4 核只剩 0.4 核空——
#     要 0.5 核的活一件不派，到时限叫醒“队列派不动”，原因里写的是钉的数（扣后 0.4：容量 4.0）；
#     fac run 现探那条路（place fresh=True）也按钉的数判放不下。跑完清探测缓存，下一件起换回钉的 4 核全空
rm -rf "$CF/probe" "$CF/leases"
qjob pbusy 作者 zcode 0.5 ""
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：队列派不动' "$T/pump.out" && grep -q '扣后 0.4：容量 4.0' "$T/pump.out" && ! grep -q '^派：pbusy' "$T/pump.out" && [ -f .factory/queue/pbusy/brief.md ]; b=$?
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" PYTHONPATH="$H/scripts" python3 -c 'import placing,sys; r=placing.place(sys.argv[1],"pbusy","zcode","作者",sys.argv[2],register=False,engine_present=True,fresh=True); ev=[x for x in r["evaluations"] if x["type"]=="local"]; sys.exit(0 if not r.get("selected") and ev and not ev[0]["ok"] else 1)' "$PWD" .factory/queue/pbusy/brief.md; c=$?
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·本机容量只看钉的数：钉成忙机器（4 核只剩 0.4 核）0.5 核的活不派、到时限叫醒派不动，fac run 现探那条路也认" $?

# 20. 新入队（本机钉 4 核全空）：要 0.5 核的 pa 有空位，派了出队；要 99 核的 pc、pz 超过钉的 4 核，留队；pb 等着放不下的 pz，留队
qjob pa 作者 zcode 0.5 ""; qjob pb 作者 zcode 0.5 "依赖：pz"; qjob pc 作者 zcode 99 ""; qjob pz 作者 zcode 99 ""
start_pump
waitfor 'grep -q "派：pa" "$T/pump.out" 2>/dev/null'; a=$?
sleep 2; stop_pump
[ $a = 0 ] && [ ! -f .factory/queue/pa/brief.md ] && [ -f .factory/queue/pb/brief.md ] && [ -f .factory/queue/pc/brief.md ] && [ -f .factory/queue/pz/brief.md ]; ok "泵矩阵·新入队：有空位派、没空位留队、依赖没满足留队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 21. 一件结束 YES（作者交了）：accept.md/review.md 同时入队同一件事，派出去都不是作者那家，双 YES 进 ready.tsv
#     （三件各要 0.5 核 1G，本机钉 4 核空 4、内存 8G，够同时派）
mkdir -p .factory/queue/pd; printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd/brief.md
printf '角色：验收\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/pd/accept.md
printf '角色：审查\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/pd/review.md
start_pump
waitfor 'grep -q "	pd" .factory/queue/ready.tsv 2>/dev/null'; a=$?
sleep 1; stop_pump
grep -q '派：pd-审查（devin' "$T/pump.out" && grep -q '派：pd-验收（devin' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 YES 有空位：验收审查同时入队同时派（不是作者那家），双 YES 进待合并" $?
# 双 YES 后同名同文再入队不重跑，叫醒等合并；内容改过的照派新一轮
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：已双 YES，等合并'; d=$?
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n改过的内容\n' > .factory/queue/pd/brief.md
start_pump
waitfor 'grep -q "^派：pd（zcode" "$T/pump.out" 2>/dev/null'; e=$?
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("pd",{}).get("pid",""))' 2>/dev/null)
stop_pump; killgrp "$fpid"
[ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·双 YES 后同名同文不重启，内容变了照派新一轮" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pd _tmp/factory/pd-验收 _tmp/factory/pd-审查 _tmp/wt-pd

# 22. 结束 YES 没空位：验收审查照入队但派不出去（要 99 核，超过本机钉的 4 核），留在队列里等
mkdir -p .factory/queue/pd2; printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd2/brief.md
printf '角色：验收\n资源：cpu=99 mem=1\n# 验\n' > .factory/queue/pd2/accept.md
printf '角色：审查\n资源：cpu=99 mem=1\n# 审\n' > .factory/queue/pd2/review.md
start_pump
waitfor '[ -f .factory/queue/pd2-验收/brief.md ] && [ -f .factory/queue/pd2-审查/brief.md ]'; a=$?
sleep 3; stop_pump
[ $a = 0 ] && ! ls "$CF/leases" 2>/dev/null | grep -q 'pd2-'; ok "泵矩阵·结束 YES 没空位：验收审查入队但留下排队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 23. 一件结束 NO：泵退出叫醒，最后一行写原因和要主管做什么（有空位）
qjob pn-no1 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：.*NO'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 NO 有空位：退出叫醒，最后一行 叫醒：原因：要做什么" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 24. 结束 NO 没空位（队里还有放不下的活）：照样叫醒
qjob pn2-no1 审查 zcode 0.5 ""; qjob pfill 作者 zcode 99 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：.*NO'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 NO 没空位：照样退出叫醒" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 25. 环境失败第 1 次换场所重派一次（不算一轮）；第 2 次还败退出叫醒
qjob pe-bad 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q 换场所重派 "$T/pump.out"'; a=$?
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; b=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：环境失败'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ -f .factory/queue/pe-bad/brief.md ]; ok "泵矩阵·环境失败：第 1 次重派不算一轮，第 2 次退出叫醒且任务书回队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 26. 环境失败重派后没空位（活要 99 核）：任务书回到队列里等，不丢、不重起、不叫醒
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/pf2/out-zcode .factory/pump
printf '角色：作者\n引擎：zcode\n资源：cpu=99 mem=1\n# 任务\n' > _tmp/factory/pf2/brief.md
printf '3' > _tmp/factory/pf2/out-zcode/rc; printf '报告\n' > _tmp/factory/pf2/out-zcode/stdout.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"pf2":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '[ -f .factory/queue/pf2/brief.md ]'; a=$?
sleep 3; stop_pump
[ $a = 0 ] && ! ls "$CF/leases" 2>/dev/null | grep -q pf2 && ! grep -q '^叫醒' "$T/pump.out"; ok "泵矩阵·环境失败没空位：重派回队留队，不丢不叫醒" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pf2

# 27. 泵被杀后重起：占用账里还在跑的不重复起（队列里哪怕又有它的任务书）
qjob ps-slow 作者 zcode 0.5 ""
start_pump
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "ps-slow-zcode"'; a=$?
cp "$T/pump.out" "$T/pump1.out"; stop_pump
qjob ps-slow 作者 zcode 0.5 ""   # 任务书又回到队列（比如主管重放、或崩在出队前）
start_pump; sleep 3
n2=$(grep -c '派：ps-slow' "$T/pump.out" 2>/dev/null); n2=${n2:-0}
stop_pump; fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("ps-slow",{}).get("pid",""))' 2>/dev/null); killgrp "$fpid"
[ $a = 0 ] && [ "$n2" = 0 ]; ok "泵矩阵·被杀重起：还在跑的不重复起（三个状态列同一规矩）" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 28. 待合并攒到 3 件：退出叫醒"该合一批"
mkdir -p .factory/queue; printf '1\tj1\n2\tj2\n3\tj3\n' > .factory/queue/ready.tsv
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：该合一批'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·待合并攒到 3 件叫醒该合一批" $?
rm -rf .factory/queue .factory/pump

# 29. 队列空而资源空：退出叫该写下一批任务书
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：队列空了'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·队列空资源空叫醒写下一批" $?
rm -rf .factory/queue .factory/pump

# 30. 额度尽：结束的活带 quota-exhausted 标记，退出叫醒
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/pq/out-zcode .factory/pump
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > _tmp/factory/pq/brief.md
printf '0' > _tmp/factory/pq/out-zcode/rc; : > _tmp/factory/pq/out-zcode/quota-exhausted.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"pq":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：额度尽'; b=$?
[ $a = 0 ] && [ $b = 0 ] && [ -f .factory/queue/pq/brief.md ]; ok "泵·额度尽退出叫醒且任务书回队" $?
rm -rf .factory/queue .factory/pump _tmp/factory/pq

# 31. 头部写错：指明哪一行；角色或引擎写错叫任务书写错，不叫修好机器
mkdir -p .factory/queue/ph1; printf '角色: 审查\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/ph1/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '第 1 行' "$T/pump.out"; b=$?
rm -rf .factory/queue .factory/pump
qjob ph2 审查 nosuch 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '引擎写错' "$T/pump.out" && ! grep -q '修好机器' "$T/pump.out"; d=$?
rm -rf .factory/queue .factory/pump
qjob ph3 工人 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; e=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '角色写错' "$T/pump.out" && ! grep -q '修好机器' "$T/pump.out"; f=$?
rm -rf .factory/queue .factory/pump
mkdir -p .factory/queue/ph0; printf '引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/ph0/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; g=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '缺 角色：行' "$T/pump.out" && ! grep -q '修好机器' "$T/pump.out"; h=$?
mkdir -p .factory/queue/phok; printf '角色：审查\n资源：cpu=0.5 mem=1。\n# 任务\n' > .factory/queue/phok/brief.md
PYTHONPATH="$H/scripts" python3 -c 'import pump,sys; sys.exit(0 if not pump.parse_brief(".factory/queue/phok/brief.md")["errors"] else 1)'; i=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ]; ok "泵·头部/角色/引擎写错：叫醒说哪行，不当作环境失败" $?
rm -rf .factory/queue .factory/pump

# 32. 依赖名写错：马上叫醒写明哪件哪行，不永远留队
qjob pddep 作者 zcode 0.5 "依赖：no-such-dep"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '依赖写错' "$T/pump.out" && grep -q 'no-such-dep' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·依赖名写错马上叫醒指明原因" $?
rm -rf .factory/queue .factory/pump

# 32b. 依赖已经 fac land 合并：就算 ready.tsv 的旧行划掉了，也算依赖满足，不再等
mkdir -p _tmp/factory/depA
printf 'x	v	factory-depA	0	0	0
' > _tmp/factory/landed.tsv
qjob depB 作者 zcode 0.5 "依赖：depA"
start_pump
waitfor 'grep -q "派：depB" "$T/pump.out" 2>/dev/null'; a=$?
sleep 1; stop_pump
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("depB",{}).get("pid",""))' 2>/dev/null); killgrp "$fpid"
[ $a = 0 ] && ! grep -q '等依赖 depA' "$T/pump.out"; ok "泵·已合并的依赖算已满足" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/depA _tmp/factory/depB; rm -f _tmp/factory/landed.tsv

# 33. 闸门拦下（没写退出码）：不是环境失败，叫醒带闸门原话，任务书回队
rm -f .factory/goal.md _tmp/factory/tally.jsonl
qjob pgate 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：闸门拦下' "$T/pump.out" && grep -q '目标还没说清' "$T/pump.out" && ! grep -q '^叫醒：环境失败' "$T/pump.out" && [ -f .factory/queue/pgate/brief.md ]; b=$?
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md
[ $a = 0 ] && [ $b = 0 ]; ok "泵·闸门拦下不当环境失败，叫醒带原话且任务书回队" $?
rm -rf .factory/queue .factory/pump

# 34. 永远派不出去（要 99 核，超过本机钉的 4 核）：到派不动时限叫醒，写明哪件为什么
qjob phuge 作者 zcode 99 ""
FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：队列派不动' "$T/pump.out" && grep -q 'phuge' "$T/pump.out" && grep -q '放不下' "$T/pump.out"; b=$?
git branch factory/pwt >/dev/null 2>&1; git worktree add "$T/occupied-pwt" factory/pwt >/dev/null 2>&1
qjob pwt 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
grep -q '^叫醒：工作树建不出' "$T/pump.out" && grep -q 'pwt' "$T/pump.out"; d=$?
git worktree remove --force "$T/occupied-pwt" >/dev/null 2>&1; git branch -qD factory/pwt >/dev/null 2>&1
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok "泵·永远派不出去到时限叫醒写明活名和原因" $?
rm -rf .factory/queue .factory/pump _tmp/wt-pwt

# 35. 同名同内容入队两次：在跑时不重派，做完也不跑第二遍
qjob pdup-medium 作者 zcode 0.5 ""
cp .factory/queue/pdup-medium/brief.md "$T/dup.brief"
start_pump
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "pdup-medium-zcode"'; a=$?
mkdir -p .factory/queue/pdup-medium; cp "$T/dup.brief" .factory/queue/pdup-medium/brief.md
waitfor 'grep -q "重复入队已去掉" "$T/pump.out" 2>/dev/null'; b=$?
stop_pump
cnt=$(grep -c '^派：pdup-medium' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
[ $a = 0 ] && [ "$cnt" = 1 ] && [ $b = 0 ]; ok "泵·同名同内容入队两次只派一次" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 35b. 同一轮连派两件也要等租约入账再估下一件：受控假场所 3 核已占 1 核，两件 2 核只起一件
setup_cap_host
sleep 600 & HOLDPID=$!   # 伪造的占用挂在这个占位进程上，不用自检自己的进程号
python3 - "$H" "$HOLDPID" <<'PYL'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":1,"mem":0.2,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"capbusy","engine":"zcode","role":"作者","project":"schedproj","place":"fh","place_type":"host","conn":"fh","group":"fh"}
with placing.lease_lock(): placing.write_lease(row)
PYL
qjob pcap1-slow 作者 zcode 2 ""; qjob pcap2-slow 作者 zcode 2 ""
start_cap_pump 3
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "pcap.*-slow-zcode"'; a=$?
sleep 1
cnt=$(grep -c '^派：pcap' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
[ "$cnt" = 1 ] && { [ -f .factory/queue/pcap1-slow/brief.md ] || [ -f .factory/queue/pcap2-slow/brief.md ]; }; b=$?
fpids=$(python3 -c 'import json; print(" ".join(str(x.get("pid","")) for x in json.load(open(".factory/pump/state.json")).get("inflight",{}).values()))' 2>/dev/null)
stop_pump; for fp in $fpids; do killgrp "$fp"; done
[ $a = 0 ] && [ $b = 0 ]; ok "泵·同一轮派活等租约入账，不重复估价超派" $?
kill "$HOLDPID" 2>/dev/null; wait "$HOLDPID" 2>/dev/null
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-pcap1-slow _tmp/wt-pcap2-slow; clear_cap_host

# 35c. 容量只够 2 件入队 3 件：泵同一时刻最多起 2 个 fac run；第 3 件等第 1 件做完才起；长跑 150 秒不算环境失败
setup_cap_host
qjob cap1-short 作者 zcode 2 "优先：9"; qjob cap2-long 作者 zcode 2 "优先：8"; qjob cap3-short 作者 zcode 2 "优先：7"
: > "$T/capcount"; caproot="$PWD"; t0cap=$(date +%s)
start_cap_pump 4
( while kill -0 "$PUMPPID" 2>/dev/null; do
    cnt=$(ps -eo pgid,args= 2>/dev/null | awk -v root="$caproot/_tmp/wt-cap" 'index($0,"/scripts" "/fac run") && index($0,root) { if (!($1 in seen)) { seen[$1]=1; cnt++ } } END { print cnt+0 }')
    echo "$cnt" >> "$T/capcount"
    sleep 0.2
  done ) & MONCAP=$!
a=1; for i in $(seq 1 360); do kill -0 "$PUMPPID" 2>/dev/null || { a=0; break; }; sleep 0.5; done
wait "$MONCAP" 2>/dev/null || :; t1cap=$(date +%s)
maxcap=$(python3 -c 'import sys; print(max([int(x) for x in open(sys.argv[1]) if x.strip()] or [0]))' "$T/capcount")
python3 - "$T/pump.out" <<'PYO'
import sys
lines=open(sys.argv[1],encoding="utf-8").read().splitlines()
def at(prefix):
    for i,x in enumerate(lines):
        if x.startswith(prefix): return i
    return -1
s1,s2,s3,d1=at("派：cap1-short"),at("派：cap2-long"),at("派：cap3-short"),at("收：cap1-short")
sys.exit(0 if min(s1,s2,s3,d1)>=0 and s1<d1<s3 and s2<s3 else 1)
PYO
ordercap=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：队列空了'; endedcap=$?
! grep -q '环境失败' "$T/pump.out"; noenvcap=$?
[ $a = 0 ] && [ "$maxcap" -le 2 ] && [ $ordercap = 0 ] && [ $endedcap = 0 ] && [ $noenvcap = 0 ] && [ $((t1cap-t0cap)) -ge 140 ]; ok "泵·容量只够 2 件入队 3 件：最多起 2 个，第 3 件等空位，150 秒长跑不算环境失败（峰值 ${maxcap}）" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-cap1-short _tmp/wt-cap2-long _tmp/wt-cap3-short; clear_cap_host

# 36. 正常做完：环境失败重派名额清零
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/preset/out-zcode .factory/pump
printf '0' > _tmp/factory/preset/out-zcode/rc; printf '报告\n' > _tmp/factory/preset/out-zcode/stdout.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"preset":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()-0.2}},"env_retries":{"preset":1},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
python3 -c 'import json; sys=__import__("sys"); sys.exit(0 if "preset" not in json.load(open(".factory/pump/state.json")).get("env_retries",{}) else 1)'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·活正常做完重派名额清零" $?
rm -rf .factory/queue .factory/pump _tmp/factory/preset

# 37. 作者重新交活：清掉上一轮 YES 和旧待合并行，不带进这一轮
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/pre/out-zcode .factory/pump .factory/queue
printf '0' > _tmp/factory/pre/out-zcode/rc; printf '报告\n' > _tmp/factory/pre/out-zcode/stdout.txt
printf '1	pre
' > .factory/queue/ready.tsv
python3 -c 'import json,time,sys; json.dump({"inflight":{"pre":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()-0.2}},"env_retries":{},"verdicts":{"pre":{"验收":"YES"}},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
! grep -q '	pre' .factory/queue/ready.tsv 2>/dev/null; b=$?
python3 -c 'import json; sys=__import__("sys"); sys.exit(0 if not json.load(open(".factory/pump/state.json")).get("verdicts",{}).get("pre") else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·返工后清旧结论和旧待合并行" $?
rm -rf .factory/queue .factory/pump _tmp/factory/pre

# 38. 上一轮旧结论不算这一轮：旧 YES 不能进 ready，也不许误写旧 NO 的轮次
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/stale-审查/out-devin .factory/pump .factory/queue
printf '0' > _tmp/factory/stale-审查/out-devin/rc; printf '报告\n结论：YES\n' > _tmp/factory/stale-审查/out-devin/stdout.txt
touch_rel -20 _tmp/factory/stale-审查/out-devin/rc
python3 -c 'import json,time,sys; json.dump({"inflight":{"stale-审查":{"pid":int(sys.argv[1]),"engine":"devin","role":"审查","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
FAC_PUMP_STUCK_S=5 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
sleep 3; stop_pump
[ ! -e .factory/queue/ready.tsv ] && ! grep -q '双 YES' "$T/pump.out"; a=$?
python3 -c 'import json; sys=__import__("sys"); d=json.load(open(".factory/pump/state.json")); sys.exit(0 if not d.get("rounds",{}) and not d.get("verdicts",{}) else 1)'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·上一轮旧结论不算这一轮" $?
rm -rf .factory/queue .factory/pump _tmp/factory/stale-审查

# 38b. 返工途中上一轮审查才结束：旧 YES/NO 都不算新一轮；同名同文的审查任务书不被去掉，审查要重派第二次
mkdir -p .factory/queue/prace
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/prace/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/prace/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/prace/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
cp "$T/pump.out" "$T/prace1.out"
grep -q '^叫醒：验收 NO' "$T/prace1.out"; b=$?
qjob prace 作者 zcode 0.5 ""
start_pump
c=1; for i in $(seq 1 120); do grep -q "	prace" .factory/queue/ready.tsv 2>/dev/null && { c=0; break; }; sleep 0.5; done
stop_pump
cnt=$(cat "$T/prace1.out" "$T/pump.out" 2>/dev/null | grep -c '^派：prace-审查'); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 2 ] && [ $d = 0 ]; ok "泵·返工途中旧评审结果不算，审查重派第二次" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-prace

# 38c. 旧审查在返工还没交时就先结束：也不能把上一轮 NO 叫醒/记一轮
mkdir -p .factory/queue/prearly
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/prearly/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/prearly/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/prearly/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 NO' "$T/pump.out"; b=$?
qjob prearly 作者 zcode 0.5 ""
start_pump
c=1; for i in $(seq 1 30); do grep -q "	prearly" .factory/queue/ready.tsv 2>/dev/null && { c=0; break; }; sleep 0.5; done
stop_pump
cnt=$(grep -c '^派：prearly-审查' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
! grep -q '^叫醒：审查 NO' "$T/pump.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 1 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·旧审查先于返工交活结束也不叫醒不记轮" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-prearly

# 38d. 旧审查在两次泵之间的空档结束：返工已排队，泵重起先收旧结果也不能算新一轮
mkdir -p .factory/queue/pgap
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pgap/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/pgap/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/pgap/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 NO' "$T/pump.out"; b=$?
waitfor 'ls _tmp/factory/pgap-审查/out-*/rc >/dev/null 2>&1' 240   # 等旧审查真在空档里结束，不靠固定 sleep（忙机器上会超窗）
qjob pgap 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q "	pgap" .factory/queue/ready.tsv 2>/dev/null' 240; c=$?
stop_pump
cnt=$(grep -c '^派：pgap-审查' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
! grep -q '^叫醒：审查 NO' "$T/pump.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 1 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·旧审查在起泵空档结束也不算新一轮" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-pgap

# 39. 待合并表：重复的划掉，fac land 合过的划掉，不再拿旧行叫醒
mkdir -p .factory/queue _tmp/factory; rts=$(date +%s); printf '%s\tj1\n%s\tj1\n%s\tj2\n%s\tj3\n' "$rts" "$rts" "$rts" "$rts" > .factory/queue/ready.tsv
printf 'x	v	factory-j1	0	0	0
' > _tmp/factory/landed.tsv
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?; stop_pump
! grep -q '	j1' .factory/queue/ready.tsv && [ "$(grep -c '	j2' .factory/queue/ready.tsv)" = 1 ] && ! grep -q '^叫醒：该合一批' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·待合并表去重并划掉已合并" $?

# 40. 单实例锁：第二个泵说明已有泵并退出，不重复派（39 留下的 .factory/pump 先清，不然 waitfor 立刻返回、第二个泵抢到锁）
rm -rf .factory/queue .factory/pump
qjob plock 作者 zcode 99 ""
start_pump
waitfor '[ -f .factory/pump/state.json ]'
FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump2.out" 2>&1; a=$?
grep -q '已有泵在跑' "$T/pump2.out"; b=$?
stop_pump
[ "$a" = 2 ] && [ $b = 0 ]; ok "泵·单实例锁拦住第二个泵" $?
rm -rf .factory/queue .factory/pump

# 41. 自己起的子进程用 waitpid/poll 判活：僵尸不依赖 /proc 也不会被当成活着
python3 - "$H" <<'PYZ'
import os,subprocess,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import pump
p=subprocess.Popen(["true"]); time.sleep(0.2)
zombie=pump.child_or_process_alive({"pid":p.pid},{p.pid:p})
reused=pump.child_or_process_alive({"pid":os.getpid(),"proc_start":"不是这个启动时间"},{})
nostart=pump.child_or_process_alive({"pid":os.getpid()},{})
sys.exit(0 if not zombie and not reused and not nostart else 1)
PYZ
ok "泵·自己起的子进程用 waitpid 判活" $?

# 42. 作者活不是泵起的：从派工账认出作者那家；验收审查任务书就算写了它，也换一家
printf '{"t":"x","job":"pm-ext","engine":"zcode","role":"作者","br":"factory-pm-ext","ver":"x"}
' >> _tmp/factory/tally.jsonl
qjob pm-ext-审查 审查 zcode 0.5 ""
start_pump
waitfor 'grep -q "派：pm-ext-审查" "$T/pump.out" 2>/dev/null'; a=$?
stop_pump
grep -q '派：pm-ext-审查（devin' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·验收审查自带引擎行也避开作者那家" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 43. 没写结论/判不了：当没过叫醒并记一轮
qjob pinc 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：审查 判不了' "$T/pump.out"; b=$?
python3 -c 'import json; sys=__import__("sys"); sys.exit(0 if json.load(open(".factory/pump/state.json")).get("rounds",{}).get("pinc")==1 else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·判不了当没过叫醒" $?
rm -rf .factory/queue .factory/pump

# 44. 队列信号去抖：连续改写不空转（loops 有界；去掉去抖会涨几个数量级）
qjob pdeb 作者 zcode 99 ""
start_pump; sleep 1
l0=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("loops",0))')
for i in $(seq 1 20); do touch .factory/queue/pdeb/brief.md; sleep 0.05; done
l1=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("loops",0))')
stop_pump
[ $((l1-l0)) -lt 30 ]; ok "泵·队列信号去抖不空转" $?
rm -rf .factory/queue .factory/pump

# 45. 新项目还没 fac init 时选人：装在本机的两家工人也算候选；fac next 自建/缺 tally 都输出第一个词就是工人名
rm -rf _tmp/factory
save_engines="$FAC_ENGINES"; unset FAC_ENGINES
pick="$(bash "$F" next 作者 2>/dev/null | awk '{print $1}')"
printf 'x\n' > _tmp/factory/tally.jsonl; chmod 000 _tmp/factory/tally.jsonl
pick2="$(bash "$F" next 作者 2>/dev/null | awk '{print $1}')"
chmod 600 _tmp/factory/tally.jsonl
export FAC_ENGINES="$save_engines"
isengine() { case "$1" in ''|*[!A-Za-z0-9_-]*) return 1;; esac; [ -x "$CF/engines/$1" ] || [ -x "$H/scripts/engines/$1" ]; }   # 选谁看机器上装了几家，只要求是真有启动脚本的工人名
isengine "$pick" && isengine "$pick2"; ok "泵·新项目首次选人不会选成说明文字" $?

rm -f .factory/goal.md
unset FAC_SELF_LOCAL   # 泵这一节钉的本机容量到此为止，后面几节读真机器
export FAC_ENGINES="enga engb"

cd "$T/rb" 2>/dev/null || cd "$H"
rm -f "$CF/places" "$CF/cloud-slots" "$CF/migrate" "$CF/policy" "$CF/ext/remote.sh" "$CF/ext/cloud.sh"; rm -rf "$CF/probe" "$CF/leases"
printf 'ph host fh
' > "$CF/places"   # health 的授权提示要有一处场所可问；调度段落用完的清掉

# 9. fac health 提示有没问过的授权，退出码不变
rm -f "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
bash "$F" health > "$T/o" 2>&1; rc1=$?; grep -q '授权还没问过' "$T/o"; a=$?
PL --grant code-to-colab=no >/dev/null 2>&1; PL --grant code-to-devin-cloud=no >/dev/null 2>&1; PL --grant code-to-kaggle=no >/dev/null 2>&1; PL --grant devin-box-as-machine=no >/dev/null 2>&1
for w in devin zcode agy codex pi; do PL --grant "$w * 先问" >/dev/null 2>&1; done
bash "$F" health > "$T/o2" 2>&1; rc2=$?; ! grep -q '授权还没问过' "$T/o2"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ $rc1 = $rc2 ]; ok "fac health 提示没问过的授权，写全后不再提示，退出码不变" $?
rm -f "$HOME/.config/factory/places" "$HOME/.config/factory/hosts" "$HOME/.config/factory/cloud-slots" "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"; rm -rf "$HOME/.config/factory/probe"

# 公开仓库和本机配置的边界：本机登记过的机器名、ssh 地址、云端会话号，不许出现在仓库跟踪的文件里（CI 上没有本机登记，自然过）
RH="$(python3 -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"; RC="$RH/.config/factory"
pw="$( { cat "$RC/hosts" "$RC/places" "$RC/cloud-slots" 2>/dev/null | grep -v '^#' | awk '{print $1; print $2; print $3}' | tr ',' '\n'
  for h in $(cat "$RC/hosts" "$RC/places" 2>/dev/null | grep -v '^#' | awk '{print $1; print $3}'); do ssh -G "$h" 2>/dev/null | awk '$1=="hostname"||$1=="user"{print $2}'; done; } | grep -E '.{6,}' | grep -vxE 'devin|zcode|local|host|shared|devin-box|devin-agent|batch|colab|kaggle|ubuntu|root|localhost|[a-z-]+=[a-z]+' | sort -u)"
hit=""; [ -n "$pw" ] && hit="$(git -C "$H" grep -nIF -f <(printf '%s\n' "$pw") -- . 2>/dev/null | head -3)"
[ -z "$hit" ] || echo "$hit" | sed 's/^/    /'; [ -z "$hit" ]; ok "仓库里没有本机登记的机器名、地址、会话号" $?

[ "$(grep -hoE '[0-9]+ 项全过|All [0-9]+ checks' "$H/README.md" "$H/README.en.md" | grep -oE '[0-9]+' | sort -u)" = $((n+1)) ]; ok "README 写的自检项数是对的" $?
echo "== 共 $n 项，$([ $bad = 0 ] && echo 全过 || echo 有没过的)"; exit $bad
