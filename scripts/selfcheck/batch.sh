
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
  "run list --branch $br"*) echo "wait $br" >> "$GH_SEQ"; if [ -n "${FAKE_CI_INPROGRESS:-}" ]; then echo "1 in_progress "; else s="$(git rev-parse -q --verify "$br" 2>/dev/null || git rev-parse -q --verify "origin/$br" 2>/dev/null)"
    git cat-file -e "$s:broken" 2>/dev/null && echo "1 completed failure" || echo "1 completed success"; fi;;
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
chmod +x .factory/land; commit_factory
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
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 b5：没有验收回执' && [ "$(cnt)" = $((n0+2)) ] && [ "$(subs 2)" = "$(printf '标题-b4\n标题-b6')" ] && [ -d _tmp/wt-b5 ] && [ "$(LC_ALL=C awk -F'\t' '$2=="验收"&&$3=="factory-b5"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "1 件没有验收回执：剔出并说明，另 2 件照合" $?
for x in b7 b8; do mk $x $x; echo $x > "_tmp/wt-$x/a"; git -C "_tmp/wt-$x" commit -qam 改a; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s\n' $x $x > "_tmp/factory/$x/land.md"; bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done
n0=$(cnt); bl wt-b7 wt-b8; a=$?; [ $a = 0 ] && has "$(cat "$T/o")" '剔出 b8：和前面的冲突（a）' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-b7' ] && [ -d _tmp/wt-b8 ]; bok "1 件和前面的冲突：剔出并说明冲突的文件，前面的照合（两个提交压成一个）" $?
mkb c1; mkb c2; bad c2; mkb c3; : > "$T/cin"; n0=$(cnt); bl wt-c1 wt-c2 wt-c3; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 c2：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+2)) ] && [ "$(subs 2)" = "$(printf '标题-c1\n标题-c3')" ] && [ "$(wc -l < "$T/cin" | tr -d " ")" = 4 ] && has "$(cat "$T/o")" 'CI 跑了 4 次' && [ "$(cat "$T/landtitle")" = '合 2 件：标题-c1、标题-c3' ] && [ "$(grep -c '^## ' "$T/landbody")" = 2 ] && ! has "$(cat "$T/landbody")" c2; bok "整批 CI 红、元凶 1 件：二分（3 件查 2 个前缀）剔掉它，剩下的重跑一次过就合；全量检查 4 次，报的次数和真跑的一致；land 脚本收到的标题正文是剔过以后重写的（2 件，没有它）" $?
mkb g4; mkb g5; bad g5; mkb g6; mkb g7; n0=$(cnt); GHB bash "$F" land --batch wt-g4 wt-g5 wt-g6 wt-g7; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 g5：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+3)) ] && [ "$(subs 3)" = "$(printf '标题-g4\n标题-g6\n标题-g7')" ] && [ "$(grep -c -- '--branch [^ ]*-k[0-9]' "$T/ghlog")" = 3 ] && [ "$(cat "$T/prtitle")" = '合 3 件：标题-g4、标题-g6' ] && [ "$(grep -c '^## ' "$T/prbody")" = 3 ] && ! has "$(cat "$T/prbody")" g5 && has "$(cat "$T/o")" 'CI 跑了 5 次' && [ "$(grep -c 'run list --branch' "$T/ghlog")" = 5 ] && [ "$(seqk)" = 'push -k1 push -k2 push -k3 wait -k1 wait -k2 wait -k3 ' ] && grep -q '^pr merge 7 --rebase' "$T/ghlog" && ! git ls-remote --exit-code origin 'refs/heads/batch/*' >/dev/null 2>&1; bok "GitHub 上整批 CI 红：4 件的 3 个前缀先全推上去再一起等（按推送、等待的先后顺序查，不是推一条等一条），一轮找出元凶，剔掉重跑一次过就合；合并请求的标题正文是剔过以后的 3 件；CI 5 次（整批 1、前缀 3、重跑 1），报的和真跑的一致；前缀分支删了" $?
# 整批 CI 还在跑、没等到结果（brc=3）：不是 CI 红，不触发二分、不推 -k1/-k2 前缀分支，一件不合
mkb x1; mkb x2; n0=$(cnt); FAC_CI_MIN=1 FAKE_CI_INPROGRESS=1 GHB bash "$F" land --batch wt-x1 wt-x2; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '整批 CI 没等到结果（仍在跑），不是没过、不触发二分，稍后查看原 PR 或重跑' && ! has "$(cat "$T/o")" '整批 CI 红' && ! has "$(cat "$T/o")" '剔出' && [ "$(cnt)" = "$n0" ] && [ "$(grep -c 'run list --branch' "$T/ghlog")" = 1 ] && [ -z "$(seqk)" ] && ! git ls-remote --exit-code origin 'refs/heads/batch/*-k*' >/dev/null 2>&1 && [ -d _tmp/wt-x1 ] && [ -d _tmp/wt-x2 ]; bok "整批 CI 没等到结果（in_progress，brc=3）：停下报没等到、不查元凶不剔件、绝不推 -k1/-k2 二分分支，一件不合、工作树留着" $?
for b in $(git ls-remote --heads origin 'refs/heads/batch/*' | awk '{print $2}'); do git push -q origin --delete "${b#refs/heads/}" 2>/dev/null; done; true
# 批里两件改得近：后一件叠在前一件上合并不冲突，但进主线的改动和验收时的不一样（指纹变了），原回执不作数
git worktree add -q --detach "$T/fwt" origin/main; printf 'l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\n' > "$T/fwt/f"; git -C "$T/fwt" add f; git -C "$T/fwt" commit -qm 加f; git -C "$T/fwt" push -q origin HEAD:main; git worktree remove --force "$T/fwt"; git fetch -q
for x in n1 n2; do mk $x $x; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s，验过\n' $x $x > "_tmp/factory/$x/land.md"; done; perl -pi -e 's/^l2$/l2x/' _tmp/wt-n1/f; git -C _tmp/wt-n1 commit -qam 改l2; perl -pi -e 's/^l4$/l4x/' _tmp/wt-n2/f; git -C _tmp/wt-n2 commit -qam 改l4
for x in n1 n2; do bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done; n0=$(cnt); bl wt-n1 wt-n2; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 n2：验收以后改动变了' && has "$(cat "$T/o")" 'rebase origin/main' && ! has "$(cat "$T/o")" '没有验收回执' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git show origin/main:f | tr '\n' ' ')" = 'l1 l2x l3 l4 l5 l6 l7 l8 ' ] && [ -d _tmp/wt-n2 ] && [ "$(cat "$T/landtitle")" = '合 1 件：标题-n1' ] && [ "$(LC_ALL=C awk -F'\t' '$2=="验收"&&$3=="factory-n2"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "批里两件改得近：后一件叠在前一件上合并不冲突，但进主线的改动和验收时的不一样（指纹变了），原回执不作数，剔出并说清要先变基再重验；前一件照合" $?
mk o1 o1; mkdir -p _tmp/factory/o1; printf '标题-o1\n\n做了 o1，验过\n' > _tmp/factory/o1/land.md; bash "$F" receipt wt-o1 --user 看过了 >/dev/null; FAKE_SAY='结论：NO' bash "$F" run engb j1 "$T/r/_tmp/wt-o1" 60 审查 >/dev/null 2>&1; mkb o2; n0=$(cnt); bl wt-o1 wt-o2; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 o1：审查判的是 NO，之后没改过' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-o2' ] && [ "$(LC_ALL=C awk -F'\t' '$2=="审查"&&$3=="factory-o1"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "批里的件照单件查审查：判了 NO 之后没改过的剔出，其余照合" $?
# 回执指纹按“自己改的内容”认：两件都在 CHANGELOG 同一节加行，先合一件，另一件变基后回执照样有效；单件和批次都过
# （负向核对：land 退回只按带 3 行上下文的旧指纹查回执，变基后上下文变了，dch2 和批里的 dch4 都被拦，红）
git worktree add -q --detach "$T/cwt" origin/main
printf '# 更新日志

## 未发

- 原有

## 0.1

- 旧版
' > "$T/cwt/CHANGELOG.md"
git -C "$T/cwt" add CHANGELOG.md; git -C "$T/cwt" commit -qm 加更新日志; git -C "$T/cwt" push -q origin HEAD:main; git worktree remove --force "$T/cwt"; git fetch -q
mkdoc() { bash "$F" wt "$1" >/dev/null 2>&1; python3 - "_tmp/wt-$1/CHANGELOG.md" "$1" "$2" <<'PYDOC'
import sys
path, name, where = sys.argv[1:4]
nl = chr(10)
text = open(path, encoding="utf-8").read()
line = "- %s" % name + nl
if where == "top":
    text = text.replace("## 未发" + nl, "## 未发" + nl + nl + line, 1)
elif where == "btop":
    text = text.replace("## 批合" + nl, "## 批合" + nl + nl + line, 1)
elif where == "bend":
    text = text.replace("- 批原" + nl, "- 批原" + nl + line, 1)
else:
    text = text.replace("- 原有" + nl, "- 原有" + nl + line, 1)
open(path, "w", encoding="utf-8").write(text)
PYDOC
  git -C "_tmp/wt-$1" add CHANGELOG.md; git -C "_tmp/wt-$1" commit -qm "$1"; mkdir -p "_tmp/factory/$1"; printf '标题-%s\n\n做了 %s，验过\n' "$1" "$1" > "_tmp/factory/$1/land.md"; bash "$F" receipt "wt-$1" --user 看过了 >/dev/null; }
mkdoc dch1 top; mkdoc dch2 end; n0=$(cnt)
echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; FAC_CHECK=true bash "$F" land wt-dch1 标题 "$T/body" > "$T/o" 2>&1; a=$?
git -C _tmp/wt-dch2 fetch -q origin; git -C _tmp/wt-dch2 rebase -q origin/main > "$T/rebase.out" 2>&1; rb=$?
echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; FAC_CHECK=true bash "$F" land wt-dch2 标题 "$T/body" > "$T/o" 2>&1; b=$?
[ $a = 0 ] && [ $rb = 0 ] && [ $b = 0 ] && [ "$(cnt)" = $((n0+2)) ] && git show origin/main:CHANGELOG.md | grep -q '^- dch1$' && git show origin/main:CHANGELOG.md | grep -q '^- dch2$'; c=$?
[ $c = 0 ] || { echo "--dch a=$a rb=$rb b=$b--"; cat "$T/rebase.out" "$T/o" 2>/dev/null | tail -30; }
bok "CHANGELOG 同一节各加一行：先合一件，另一件变基没冲突、自己改的内容没变，回执照样有效" $c
git worktree add -q --detach "$T/cwt" origin/main; python3 -c 'import sys; p=sys.argv[1]; s=open(p,encoding="utf-8").read().replace("\n## 0.1\n","\n## 批合\n\n- 批原\n\n## 0.1\n",1); open(p,"w",encoding="utf-8").write(s)' "$T/cwt/CHANGELOG.md"; git -C "$T/cwt" add CHANGELOG.md; git -C "$T/cwt" commit -qm 加批合小节; git -C "$T/cwt" push -q origin HEAD:main; git worktree remove --force "$T/cwt"; git fetch -q
mkdoc dch3 btop; mkdoc dch4 bend; n0=$(cnt); : > "$T/cin"; bl wt-dch3 wt-dch4; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && git show origin/main:CHANGELOG.md | grep -q '^- dch3$' && git show origin/main:CHANGELOG.md | grep -q '^- dch4$'; bok "CHANGELOG 同一节两件走 --batch：叠进批次后内容没变，两张回执都认，整批照合" $?
# 自己改的那一行真变了：内容指纹变，回执作废（负向核对：只看零上下文还不比零指纹本身，会误放，红）
mkdoc dmod end; python3 -c 'import sys; p=sys.argv[1]; s=open(p,encoding="utf-8").read().replace("- dmod\n","- dmod-改过了\n",1); open(p,"w",encoding="utf-8").write(s)' _tmp/wt-dmod/CHANGELOG.md; git -C _tmp/wt-dmod commit -qam 改自己那行; n0=$(cnt)
echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; FAC_CHECK=true bash "$F" land wt-dmod 标题 "$T/body" > "$T/o" 2>&1; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '脚本认定：纯文档，已记验收回执' && [ "$(cnt)" = $((n0+1)) ] && [ ! -d _tmp/wt-dmod ]; bok "变基后又真改了 CHANGELOG 一行：纯文档走脚本认定，land 自己记回执照合" $?
# 名字像文档的代码（changelog.py、readme.js、requirements.txt）照代码认：周围换了就作废（负向核对：按名字开头认文档，红）
python3 - "$H/scripts" <<'PYD'
import sys; sys.path.insert(0, sys.argv[1]); from receiptid import is_doc
assert not any(map(is_doc, ("a/changelog.py", "readme.js", "requirements.txt", "CMakeLists.txt", "license_check.sh", "NOTICE.go")))
assert all(map(is_doc, ("CHANGELOG.md", "README", "README.en.md", "LICENSE", "license.txt", "NEWS.txt", "docs/a.rst")))
PYD
bok "名字像文档的代码照代码认，只有真文档才免查上下文" $?
# 旧算法开在扁平文件名下的回执继续认（负向核对：删了 legacy 兜底，oldr 没有 v2 文件可认，红）
mkdoc oldr end; oldz="$(python3 "$H/scripts/receiptid.py" "_tmp/wt-oldr" 'origin/main...HEAD' | python3 -c 'import sys; print(sys.stdin.read().rstrip("\n").split("\x1f")[0])')"; oldl="$(git -C _tmp/wt-oldr diff --binary --full-index origin/main...HEAD | git patch-id --verbatim | cut -d' ' -f1)"
rm -f "_tmp/factory/receipts/v2-$oldz"; printf 'VERIFIED\t%s\tfactory-oldr\t旧验收\n' "$(date -u +%FT%TZ)" > "_tmp/factory/receipts/$oldl"; n0=$(cnt)
echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; FAC_CHECK=true bash "$F" land wt-oldr 标题 "$T/body" > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ]; bok "旧算法开的回执继续认：扁平文件名还在就有效，不要求重开" $?
rm -rf _tmp/wt-dmod; git branch -qD factory/dmod 2>/dev/null || :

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
# 验收闸的旧口子关了：FAC_NO_ACCEPT、FAC_ACCEPT=off 都不再放行；单件、批合都一样，主线不动（负向核对：land_content 还认这两个变量，前几条会合进去，红）
mknb() { mk "$1" "$1"; mkdir -p "_tmp/factory/$1"; printf '标题-%s\n\n做了 %s\n' "$1" "$1" > "_tmp/factory/$1/land.md"; }
sl() { echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; FAC_CHECK='test ! -e broken' bash "$F" land "$1" 标题 "$T/body" > "$T/o" 2>&1; }
mknb nb1; mknb nb2; n0=$(cnt)
FAC_NO_ACCEPT=理由 sl wt-nb1; a=$?; oa="$(cat "$T/o")"
FAC_ACCEPT=off sl wt-nb1; b=$?; ob="$(cat "$T/o")"
[ $a -ne 0 ] && [ $b -ne 0 ] && has "$oa" '这个口子关了' && has "$oa" '没有验收回执' && has "$ob" '这个口子关了' && has "$ob" '没有验收回执' && [ "$(cnt)" = "$n0" ] && ! grep -q '没验收就合' _tmp/factory/bypass.tsv 2>/dev/null; r1=$?
FAC_NO_ACCEPT=理由 bl wt-nb1 wt-nb2; c=$?; oc="$(cat "$T/o")"
FAC_ACCEPT=off bl wt-nb1 wt-nb2; d=$?; od="$(cat "$T/o")"
printf 'FAC_NO_ACCEPT=旧配置\n' > "$HOME/.config/factory/config"; sl wt-nb1; e=$?; oe="$(cat "$T/o")"; rm -f "$HOME/.config/factory/config"
[ $c -ne 0 ] && [ $d -ne 0 ] && has "$oc" '剔出 nb1：没有验收回执' && has "$oc" '剔出 nb2：没有验收回执' && has "$od" '剔出 nb1：没有验收回执' && has "$od" '这个口子关了' && [ "$(cnt)" = "$n0" ]; r2=$?
[ $e -ne 0 ] && has "$oe" '这个口子关了' && has "$oe" '没有验收回执'; r3=$?
[ "$r1$r2$r3" = 000 ]; bok "FAC_NO_ACCEPT、FAC_ACCEPT=off 单件和批合都不再放行：拒、说口子关了、主线不变；机器配置里的旧写法也明说不起作用（${r1}${r2}${r3}）" $?
# 脚本认定的纯文档/纯版本号不用派验收，land 自己记回执；混一行代码、改 SKILL.md 都不算（负向核对：classify 不排 SKILL.md/代码，后两条会合进去，红）
mkfile() { local n="$1"; bash "$F" wt "$n" >/dev/null 2>&1; shift; for spec in "$@"; do f="${spec%%=*}"; printf '%s\n' "${spec#*=}" > "_tmp/wt-$n/$f"; done; git -C "_tmp/wt-$n" add -A; git -C "_tmp/wt-$n" commit -qm "$n"; mkdir -p "_tmp/factory/$n"; printf '标题-%s\n\n做了 %s\n' "$n" "$n" > "_tmp/factory/$n/land.md"; }
mkfile doc1 README.md=说明; n0=$(cnt); bl wt-doc1; a=$?; oa="$(cat "$T/o")"
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && has "$oa" '脚本认定：纯文档，已记验收回执' && grep -q '脚本认定：纯文档' _tmp/factory/receipts/v2-* 2>/dev/null; r1=$?
mkfile mix1 README.md=说明 mix1=代码; n0=$(cnt); bl wt-mix1; b=$?; ob="$(cat "$T/o")"
mkfile skd SKILL.md=给智能体看的规矩; bl wt-skd; c=$?; oc="$(cat "$T/o")"
[ $b -ne 0 ] && [ $c -ne 0 ] && has "$ob" '没有验收回执' && has "$oc" '没有验收回执' && [ "$(cnt)" = "$n0" ]; r2=$?
mkver() { bash "$F" wt "$1" >/dev/null 2>&1; echo 0.0.2 > "_tmp/wt-$1/VERSION"; git -C "_tmp/wt-$1" add VERSION; git -C "_tmp/wt-$1" commit -qm 升版本; mkdir -p "_tmp/factory/$1"; printf '标题-%s\n\n升版本\n' "$1" > "_tmp/factory/$1/land.md"; }
mkver ver1; mkb dok; n0=$(cnt); bl wt-ver1 wt-dok; d=$?; od="$(cat "$T/o")"
[ $d = 0 ] && [ "$(cnt)" = $((n0+2)) ] && grep -q '脚本认定：纯版本号' _tmp/factory/receipts/v2-* 2>/dev/null; r3=$?
[ "$r1$r2$r3" = 000 ]; bok "纯 README、纯版本号脚本认定直接合并记回执；混代码、改 SKILL.md 仍要验收（${r1}${r2}${r3}）" $?
# 认定不放过夹带的：版本号旁边多一行“++i;”（diff 里是 +++i;，长得像文件头）、改可执行位、写给智能体看的 CLAUDE.md 和 .factory/ 都不算（负向核对：文件头不按 @@ 分，第一条认成纯版本号，红）
CR="$T/clsrepo"; git init -q "$CR"; mkdir "$CR/.factory" "$CR/.clinerules" "$CR/.github"; for f in CLAUDE.md README.md .factory/rules.md .clinerules/a.md .github/copilot-instructions.md; do echo x > "$CR/$f"; done; echo 'version = "1.0.0"' > "$CR/a.py"; git -C "$CR" add -A; git -C "$CR" -c user.name=t -c user.email=t@t commit -qm a
cl() { python3 "$H/scripts/receiptid.py" --classify "$CR" HEAD; git -C "$CR" checkout -q .; }
echo 'version = "1.0.1"' > "$CR/a.py"; k="$(cl)"; printf 'version = "1.0.1"\n++i;\n' > "$CR/a.py"; k="$k,$(cl)"; chmod +x "$CR/a.py"; k="$k,$(cl)"; for f in CLAUDE.md .factory/rules.md .clinerules/a.md .github/copilot-instructions.md README.md; do echo y > "$CR/$f"; k="$k,$(cl)"; done
[ "$k" = version,,,,,,,docs ]; bok "脚本认定不放过夹带的代码行、改可执行位、写给智能体看的文档（${k}）" $?
# SKILL.md 只改顶行版本号/日期头（> x.y.z · YYYY-MM-DD · …）算纯版本号，和 CHANGELOG.md、package.json 一起改算纯文档；日期后面的文字、正文改了都从严。
# 正文里删一行“-- 旧注释”、加一行“++ 新注释”，diff 里是 ---、+++ 开头，长得像文件头，一样算改动行（负向核对：撤掉 receiptid.py 对 SKILL.md 头行的认定，头行两条红；认定里跳过 ---/+++，夹带两条红）
SR="$T/sklrepo"; git init -q "$SR"; git -C "$SR" config user.name t; git -C "$SR" config user.email t@t.invalid
SKA='> 0.14.0 · 2026-12-25 · 通用方法\n\n正文一\n-- 旧注释\n正文二\n'; SKB='> 0.14.1 · 2026-12-26 · 通用方法\n\n正文一\n-- 旧注释\n正文二\n'
printf "$SKA" > "$SR/SKILL.md"; printf 'x\n' > "$SR/CHANGELOG.md"; printf '{\n  "name": "x",\n  "version": "0.14.0",\n  "private": true\n}\n' > "$SR/package.json"; git -C "$SR" add -A; git -C "$SR" commit -qm a
sk() { python3 "$H/scripts/receiptid.py" --classify "$SR" HEAD; git -C "$SR" checkout -q .; }
printf "$SKB" > "$SR/SKILL.md"; s1="$(sk)"
printf "$SKB" > "$SR/SKILL.md"; echo y >> "$SR/CHANGELOG.md"; printf '{\n  "name": "x",\n  "version": "0.14.1",\n  "private": true\n}\n' > "$SR/package.json"; s2="$(sk)"
printf '> 0.14.1 · 2026-12-26 · 专属规矩\n\n正文一\n-- 旧注释\n正文二\n' > "$SR/SKILL.md"; s3="$(sk)"
printf '> 0.14.1 · 2026-12-26 · 通用方法\n\n正文一改\n-- 旧注释\n正文二\n' > "$SR/SKILL.md"; s4="$(sk)"
printf '> 0.14.1 · 2026-12-26 · 通用方法\n\n正文一\n正文二\n' > "$SR/SKILL.md"; s5="$(sk)"
printf '> 0.14.1 · 2026-12-26 · 通用方法\n\n正文一\n-- 旧注释\n++ 新注释\n正文二\n' > "$SR/SKILL.md"; s6="$(sk)"
[ "$s1" = version ] && [ "$s2" = docs ] && [ -z "$s3$s4$s5$s6" ]; r=$?
[ "$r" = 0 ] || echo "--SKILL.md 头行认定：头行[$s1] 混文档[$s2] 日期后文字[$s3] 正文[$s4] 删--行[$s5] 加++行[$s6]--"
bok "SKILL.md 只改顶行版本号和日期算纯版本号（${s1}），和 CHANGELOG.md、package.json 一起改算纯文档（${s2}）；改日期后面的文字、改正文、正文里删“-- ”行（---）加“++ ”行（+++）都不算（$([ -z "$s3$s4$s5$s6" ] && echo 都空 || echo 有不空的)）" $r
for x in nb1 nb2 mix1 skd doc1 ver1 dok; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done
# fac health 一行报合进主线但没有 VERIFIED 的分支数：landed.tsv 里只数 bypass.tsv 记过“没验收就合”的（负向核对：没有这行，红）
cp _tmp/factory/landed.tsv "$T/landed.bak" 2>/dev/null || :; if [ -f _tmp/factory/bypass.tsv ]; then cp _tmp/factory/bypass.tsv "$T/bypass.bak"; else : > "$T/bypass.bak"; fi
printf '%s\ttest\tfactory-uv1\t0\t0\t1\n%s\ttest\tfactory-uv2\t0\t0\t0\n' "$(date -u +%FT%TZ)" "$(date -u +%FT%TZ)" >> _tmp/factory/landed.tsv
printf '%s\t没验收就合\tfactory-uv1\t理由\n%s\t范围清单\tfactory-uv2\t理由\n' "$(date -u +%FT%TZ)" "$(date -u +%FT%TZ)" >> _tmp/factory/bypass.tsv
bash "$F" health > "$T/o" 2>&1; grep -q '^合进主线但没有 VERIFIED 的分支：1 件（fac health --full 查看）$' "$T/o"; r1=$?
bash "$F" health --full > "$T/of" 2>&1; grep -q '合进主线但没有 VERIFIED 的分支：factory-uv1' "$T/of"; r1b=$?
cp "$T/landed.bak" _tmp/factory/landed.tsv; cp "$T/bypass.bak" _tmp/factory/bypass.tsv
[ $r1 = 0 ] && [ $r1b = 0 ]; bok "fac health 默认只报没验收合进主线的分支数，--full 列分支名（从 landed.tsv、bypass.tsv 算）" $?
mkb h1; bash "$F" hold wt-h1 实机走一遍 >/dev/null; mkb h2; git -C _tmp/wt-h2 -c user.name=Ubuntu commit -q --amend --no-edit --reset-author; mkb h3; n0=$(cnt); bl wt-h1 wt-h2 wt-h3; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 h1：有条件没兑现' && has "$(cat "$T/o")" '剔出 h2：提交署名不对' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-h3' ]; bok "批里每件都照单件过闸：挂着条件的、机器默认署名的各自剔出，其余照合" $?
mkb z8; mk z9 z9; n0=$(cnt); bl wt-z9 wt-z8; a=$?; c1=$(cnt); cp "$T/o" "$T/o9"; bash "$F" land --batch > "$T/o2" 2>&1; b=$?; bash "$F" land --batch _tmp/wt-nothing wt-z9 > "$T/o3" 2>&1; c=$?; mkb z7; n1=$(cnt); bl wt-z7 wt-z7; d=$?
[ $a = 0 ] && has "$(cat "$T/o9")" '剔出 z9：没有说明文件' && [ "$c1" = $((n0+1)) ] && [ $b -ne 0 ] && has "$(cat "$T/o2")" '用法：fac land <工作树>' && has "$(cat "$T/o2")" '--batch' && has "$(cat "$T/o2")" 'fac land <工作树> <标题> <正文文件>' && [ $c -ne 0 ] && has "$(cat "$T/o3")" '没有这个工作树' && [ $d = 0 ] && [ "$(cnt)" = $((n0+2)) ]; bok "没写 land.md 的剔出；不带工作树就把两种用法打出来；没有的工作树报错；同一件给两遍算一遍" $?
mkb q1; mkb q2; n0=$(cnt); FAKE_REPO='{"allow_merge_commit":false,"allow_rebase_merge":false,"allow_squash_merge":true}' GHB bash "$F" land --batch wt-q1 wt-q2; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '没开变基合并' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-q1 ] && ! grep -q 'run list --branch' "$T/ghlog"; bok "GitHub 没开变基合并：推上去跑 CI 之前就说清，一批不动" $?
for x in s1 s2 s3 s4 s5 s6 s7; do mkb $x; done; n0=$(cnt); bl wt-s1 wt-s2 wt-s3 wt-s4 wt-s5 wt-s6 wt-s7; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '之后合了 6 个' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-s1 ]; bok "巡园闸按一批几件算：合了这批会超过 6 个，整批先去巡园" $?
# 批次段落留下的工作树、分支、挂着的条件收掉，后面的段落从干净的状态接着查
for x in b5 b8 d1 d2 d3 e1 e2 f2 g4 g5 g6 g7 g8 g9 g10 g11 g12 g13 h1 h2 m5 n1 n2 o1 o2 p1 p2 q1 q2 v1 v2 v3 v4 w1 w2 x1 x2 z9 s1 s2 s3 s4 s5 s6 s7; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; rm -f _tmp/factory/holds/factory-h1; date +%s > _tmp/factory/last-sweep; true
# 发版前条件：不拦合并；合时转进这一版的发版条件清单（带分支、PR 号、原话）；health 列出；--done 兑现（负向核对：空格理由真跑，清单 cmp 不变）
printf '# 版本规划\n| 版本 | 状态 |\n|---|---|\n| vR | 在做 |\n' > _tmp/factory/ver-rel.md
export FAC_SCOPE=_tmp/factory/ver-rel.md
mkb rl1; bash "$F" hold wt-rl1 --release 装上新版看一眼 >/dev/null
n0=$(cnt); bl wt-rl1; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && [ ! -e _tmp/factory/holds/factory-rl1.release ] && [ -s _tmp/factory/release-vR.tsv ] && LC_ALL=C awk -F'\t' '$2=="factory/rl1" && $3=="-" && $4=="装上新版看一眼" && $5=="欠着"{f=1} END{exit !f}' _tmp/factory/release-vR.tsv; b=$?
bash "$F" health --holds --release > "$T/o" 2>&1; has "$(cat "$T/o")" '还欠的发版前条件（vR）：factory/rl1（PR -）：装上新版看一眼'; c=$?
cp _tmp/factory/release-vR.tsv "$T/rv.bak"; bash "$F" hold factory/rl1 --done '装上新版看一眼 →    → 做到' > "$T/o" 2>&1 && d=1 || d=0; cmp -s "$T/rv.bak" _tmp/factory/release-vR.tsv; e=$?
bash "$F" hold factory/rl1 --done '装上新版看一眼 → 装上看过 → 做到' > "$T/o" 2>&1; f=$?; grep -q 已兑现 _tmp/factory/release-vR.tsv; g=$?
bash "$F" health --holds --release > "$T/o" 2>&1; ! grep -q '还欠的发版前条件（vR）：factory/rl1' "$T/o"; h=$?
mkb gr1; mkb gr2; bash "$F" hold wt-gr1 --release 发版前看日志 >/dev/null
n0=$(cnt); GHB bash "$F" land --batch wt-gr1 wt-gr2; i=$?
LC_ALL=C awk -F'\t' '$2=="factory/gr1" && $3=="7" && $4=="发版前看日志" && $5=="欠着"{f=1} END{exit !f}' _tmp/factory/release-vR.tsv; j=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ] && [ "$(cnt)" = $((n0+2)) ] && [ $j = 0 ]; ok "发版前条件不拦合并，合时转进这一版清单（带分支、PR 号、原话），health 列出；空格理由拒且清单不动，兑现后不再欠（${a}${b}${c}${d}${e}${f}${g}${h}${i}${j}）" $?
# 发版前条件转清单写不进：halt 报错、已合要说清、条件文件原样；修好后 --move-release 补转、重跑不重复（负向核对：清单位置设成目录，真写不进）
mkb rm1; bash "$F" hold wt-rm1 --release 条件转清单失败 >/dev/null
rm -f _tmp/factory/release-vR.tsv; mkdir _tmp/factory/release-vR.tsv
n0=$(cnt); bl wt-rm1; a=$?
[ $a -ne 0 ] && [ "$(cnt)" = $((n0+1)) ] && has "$(cat "$T/o")" '已经合了' && has "$(cat "$T/o")" '条件没转成' && has "$(cat "$T/o")" 'fac hold factory/rm1 --move-release -' && grep -qx '条件转清单失败' _tmp/factory/holds/factory-rm1.release && [ -d _tmp/factory/release-vR.tsv ]; b=$?
rmdir _tmp/factory/release-vR.tsv
bash "$F" hold factory/rm1 --move-release - > "$T/o" 2>&1; c=$?
[ $c = 0 ] && [ ! -e _tmp/factory/holds/factory-rm1.release ] && [ "$(LC_ALL=C awk -F'\t' '$2=="factory/rm1" && $4=="条件转清单失败" && NF==5{n++} END{print n+0}' _tmp/factory/release-vR.tsv)" = 1 ]; d=$?
printf '%s\n' '条件转清单失败' > _tmp/factory/holds/factory-rm1.release
bash "$F" hold factory/rm1 --move-release - > "$T/o" 2>&1; e=$?
[ $e = 0 ] && [ ! -e _tmp/factory/holds/factory-rm1.release ] && [ "$(LC_ALL=C awk -F'\t' '$2=="factory/rm1" && $4=="条件转清单失败" && NF==5{n++} END{print n+0}' _tmp/factory/release-vR.tsv)" = 1 ]; f=$?
grep -q $'\tfactory-rm1\t' _tmp/factory/landed.tsv && [ ! -e _tmp/wt-rm1 ]; g=$?   # 条件没转成也是合了：照样记一笔、收工作树
bash "$F" hold factory/rm1 --done '条件转清单失败 → 看过 → 做到' >/dev/null 2>&1; printf '%s\n' '条件转清单失败' > _tmp/factory/holds/factory-rm1.release
bash "$F" hold factory/rm1 --move-release - > "$T/o" 2>&1; [ "$(LC_ALL=C awk -F'\t' '$2=="factory/rm1" && $5=="欠着"{n++} END{print n+0}' _tmp/factory/release-vR.tsv)" = 1 ]; h=$?   # 兑现过的同一句再挂是新欠的（负向核对：和已兑现的去重，欠着的 0 行，条件没了，红）
[ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ]; ok "发版前条件转清单写不进：报错退非 0、说清已经合了、条件文件原样；修好后 --move-release 补转，重跑不重复；兑现过的同一句再挂算新欠的（${a}${b}${c}${d}${e}${f}${g}${h}）" $?
git worktree remove --force _tmp/wt-rm1 2>/dev/null; git branch -qD factory/rm1 2>/dev/null
# 发版前条件原话带制表符：进清单前换成空格，不把一行切成多列
mkb tb1; bash "$F" hold wt-tb1 --release $'转进清单\t带制表符' >/dev/null
n0=$(cnt); bl wt-tb1; a=$?
LC_ALL=C awk -F'\t' '$2=="factory/tb1" && $4=="转进清单 带制表符" && NF==5{f=1} END{exit !f}' _tmp/factory/release-vR.tsv; b=$?
[ $a = 0 ] && [ $b = 0 ] && [ ! -e _tmp/factory/holds/factory-tb1.release ]; ok "发版前条件原话带制表符：进清单前换成空格，不切成多列" $?
rm -f _tmp/factory/release-vR.tsv _tmp/factory/ver-rel.md; unset FAC_SCOPE

# 等 CI：一趟结论是失败、可不成功的作业都一步没跑就被取消的（排队超时）是“没跑完”，不算红：自动重跑接着等，每次说一行；重跑几次还这样，报“没跑完”、不报“没过”，退出码和红分开。
# 真红（有作业跑了步骤才失败）照旧不合、打失败处；主线最近一趟没跑完的跳过去看上一趟；工作流对 pull_request 有触发时 land 只等合并请求那一趟，不另触发
