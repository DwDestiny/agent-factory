echo "== 闸门（续·验收）"

# 这一节自己搭最小状态：factory-x 是 engb 写的，j1 有一份审查报告；不靠前一片闸门喂状态
FAKE_SAY='结论：YES' bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1
printf '{"t":"%s","job":"setup","engine":"engb","role":"作者","br":"factory-x","ver":"%s"}\n' "$(date -u +%FT%TZ)" "自检" >> _tmp/factory/tally.jsonl
land() { bash "$F" land "$X" 标题 "$T/body" > "$T/o" 2>&1; }
land; has "$(cat "$T/o")" 没有验收回执; ok "没验收不合" $?
mkdir -p _tmp/factory/a1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/a1/brief.md
acc() { FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
rcp() { bash "$F" receipt "$X" "$@" > "$T/o" 2>&1; }
# fac receipt 先核目录在不在、是不是 git 工作树，再去算改动：以前不存在的目录也往下算，算出来是空的就误报“这个分支相对 beta 没有改动”（rel-016-ga 外审低项 #1）。
# 不存在的目录报“工作树不存在”、在但不是 git 的空目录报“不是 git 工作树”，都退 2、不提“没有改动”；真工作树照旧往下走到查验收记录
# （负向核对：拿掉 receipt 里核对目录和 git 工作树的两行，前两条红，第三条变成报“没有改动”）
bash "$F" receipt /nonexistent-v017-wt-xyz a1 > "$T/o" 2>&1; rw_na=$?; has "$(cat "$T/o")" '工作树不存在：/nonexistent-v017-wt-xyz'; rw_nb=$?; has "$(cat "$T/o")" 没有改动; rw_nc=$?
mkdir -p "$T/plain-empty"; bash "$F" receipt "$T/plain-empty" a1 > "$T/o" 2>&1; rw_nd=$?; has "$(cat "$T/o")" "不是 git 工作树：$T/plain-empty"; rw_ne=$?
bash "$F" receipt "$X" a1 > "$T/o" 2>&1; rw_nf=$?; has "$(cat "$T/o")" 没有这件验收; rw_ng=$?
[ "$rw_na" -ne 0 ] && [ "$rw_nb" = 0 ] && [ "$rw_nc" -ne 0 ] && [ "$rw_nd" -ne 0 ] && [ "$rw_ne" = 0 ] && [ "$rw_nf" -ne 0 ] && [ "$rw_ng" = 0 ]; rw_r=$?
[ "$rw_r" = 0 ] || echo "--receipt 工作树核对 ${rw_na}${rw_nb}${rw_nc}/${rw_nd}${rw_ne}/${rw_nf}${rw_ng}：$(head -1 "$T/o")--"
ok "fac receipt 先核工作树：不存在的目录报“工作树不存在”、在但不是 git 的空目录报“不是 git 工作树”，都退 2 且不提“没有改动”；真工作树照旧走到查验收记录" "$rw_r"
# 验收任务书没写界面要不要、项目也没声明：fac accept 不建验收工作树、不派、不记回执，说清写哪一行
mkdir -p _tmp/factory/ax; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ax/brief.md
FAC_AUTHOR=enga bash "$F" accept ax enga "$X" 60 > "$T/o" 2>&1; a=$?
[ "$a" = 2 ] && has "$(cat "$T/o")" '验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一' && [ ! -e _tmp/wt-acc-ax ] && [ ! -e _tmp/factory/ax/accept.tsv ] && ! grep -q ax _tmp/factory/accepts.tsv 2>/dev/null; b=$?
[ "$a" = 2 ] && [ "$b" = 0 ] || { echo "--二选一缺失 rc=$a--"; cat "$T/o"; }; rm -rf _tmp/factory/ax _tmp/wt-acc-ax; git branch -D acc/ax >/dev/null 2>&1
[ "$a" = 2 ] && [ "$b" = 0 ]; ok "验收任务书没写界面要不要、项目 .factory/config 也没声明：fac accept 不派，提示写“需要：界面验收”或“需要：无界面”" $?
# “照样要能用的”是必填：缺这一节、这一节空的都不开工；拒的时候把能照抄的两行和队列老任务书怎么补写清（负向核对：fac accept 不查这一节，这两条会派出去，红）
mkdir -p _tmp/factory/ams; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n' > _tmp/factory/ams/brief.md
FAC_AUTHOR=enga bash "$F" accept ams enga "$X" 60 > "$T/o" 2>&1; a=$?; oa="$(cat "$T/o")"
printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n\n## 用户场景\n空\n' > _tmp/factory/ams/brief.md
FAC_AUTHOR=enga bash "$F" accept ams enga "$X" 60 > "$T/o" 2>&1; b=$?; ob="$(cat "$T/o")"
[ $a = 2 ] && [ $b = 2 ] && has "$oa" '缺“照样要能用的”一节' && has "$oa" '没有收紧写“没有收紧”' && has "$oa" '## 照样要能用的' && has "$oa" '队列里已有的老任务书' && has "$ob" '这一节是空的' && [ ! -e _tmp/wt-acc-ams ] && [ ! -e _tmp/factory/ams/accept.tsv ]; r=$?
[ $r = 0 ] || { echo "--照样要能用的 $a/$b--"; cat "$T/o"; }
ok "验收任务书缺“照样要能用的”（或空节）不开工，说清怎么补、队列老任务书照着加哪两行" $r
rm -rf _tmp/factory/ams
# 任务书点名的材料读不到：accept 把 fac run 的 77 原样交出去，泵才认得出是“改了任务书再来”（负向核对：收尾照旧折成 1，红）
mkdir -p _tmp/factory/axm; printf '# 验\n需要：无界面\n材料：%s/没有这份.txt\n## 照样要能用的\n没有收紧\n' "$T" > _tmp/factory/axm/brief.md
FAC_AUTHOR=enga bash "$F" accept axm engb "$X" 60 > "$T/o" 2>&1; a=$?
[ "$a" = 77 ] && has "$(cat "$T/o")" 材料读不到 && [ ! -e _tmp/factory/axm/accept.tsv ] && [ ! -e _tmp/wt-acc-axm ] && [ ! -s _tmp/factory/accepts.tsv ]; r=$?; [ $r = 0 ] || { echo "--axm a=$a--"; tail -12 "$T/o"; }; ok "验收的材料读不到：fac accept 退出 77，不折成 1，不记台账、不算没过一轮" $r; git worktree remove --force _tmp/wt-acc-axm 2>/dev/null; git branch -qD acc/axm 2>/dev/null; rm -rf _tmp/factory/axm
rcp a1; [ $? -ne 0 ]; ok "没派过验收，开不了回执" $?
rcp VERIFIED "$T/body"; [ $? -ne 0 ]; ok "主幕僚不能自己记一张" $?
acc VERIFIED engb; has "$(cat "$T/o")" 就是作者; ok "作者那家不能验" $?
cp "$EN/engb" "$EN/engb-fast"; FAC_AUTHOR=engb acc VERIFIED engb-fast; has "$(cat "$T/o")" '就是作者那一家（作者是 engb）'; ok "作者本家的快速档也不能验" $?; rm -f "$EN/engb-fast"
acc INCONCLUSIVE enga; rcp a1; has "$(cat "$T/o")" INCONCLUSIVE; ok "INCONCLUSIVE 不算过" $?
land; ilrc=$?; ilmsg="$(cat "$T/o")"
FAKE_SAY='第 3 条没过。verdict：NOT_VERIFIED' bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; a="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" 'verdict: No such file'; b=$?
[ "$a" = INCONCLUSIVE ] && [ $b != 0 ] && has "$(cat "$T/o")" '报告正文里写的是 NOT_VERIFIED，只当参考'; rcv=$?; [ $rcv = 0 ] || { echo "--只在正文里写结论 out--"; tail -5 "$T/o"; cat _tmp/factory/a1/accept.tsv; cat _tmp/factory/a1/out-enga/stdout.txt; }
ok "没有 verdict 文件：正文里写了结论也不算数，判 INCONCLUSIVE、把正文写的带一句给人参考（负向核对：从正文补 verdict，判成 NOT_VERIFIED，红）" $rcv
# 上一轮审查的阻断和中，原样附进验收任务书（复审闸转交验收时，验收人要知道重跑哪些复现）：这条分支最近一轮审查的报告里，行首 [阻断]、[中] 的附上（带列表记号的也算），[低] 的不附。
# 上面两轮审的都是 j1，报告里没有阻断和中：这一节照写，说没有（负向核对：拿掉 accept 往 run 传 FAC_REVIEW_ITEMS 那一处，任务书里没有这一节，红）
cp _tmp/factory/reviews.tsv "$T/rev.bak"
has "$(cat _tmp/factory/a1/out-enga/got.md)" '上一轮审查报告（j1）里没有'; a=$?; [ "$(grep -c '^## 上一轮审查的阻断项，逐条重跑复现' _tmp/factory/a1/out-enga/got.md)" = 1 ]; b=$?
ok "上一轮审查报告里没有阻断和中：验收任务书里这一节照写，说没有，一节只出一遍（${a}${b}）" $(( a | b ))
mkdir -p _tmp/factory/rvb/out-enga; printf 'r9-bbbb\n' > _tmp/factory/rvb/round; printf 'r9-bbbb\n' > _tmp/factory/rvb/out-enga/round
printf '轮次：r9-bbbb\n看了全部\n[阻断] a.py:3 空输入 → 崩。跑 python a.py 空。加判空\n- [中] b.py:4 文案看错。截图对照\n[低] c.py:5 命名\n结论：NO\n' > _tmp/factory/rvb/out-enga/stdout.txt
printf 'factory-x\t%s\trvb\tNO\tx\t%s\n' "$(date -u +%FT%TZ)" "$(git -C "$X" rev-parse HEAD)" >> _tmp/factory/reviews.tsv
# 第 3 次不过：同一分支在 accepts.tsv 里已有 2 轮没过，再派先写 _tmp/factory/<活名>/premise.md 的共同前提；没写拦下、点出三条规矩（负向核对：拿掉 accept 里的 premise_gate 那一行，头一条照样派出去，红）
# 前两条 INCONCLUSIVE 在新台账里记“没结论”不算一轮；这里显式放两条真的没过，继续考共同前提闸
printf 't\tv\tfactory-x\te\tNOT_VERIFIED\nt\tv\tfactory-x\te\tNOT_VERIFIED\n' > _tmp/factory/accepts.tsv
nb0="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; na0="$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')"
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸：factory-x 已经 2 轮验收没过，这是第 3 次' && has "$(cat "$T/o")" '环境失败不算一轮' && has "$(cat "$T/o")" '常规测试不做耗时判断' && has "$(cat "$T/o")" '同处错两次换层' && has "$(cat "$T/o")" 'premise.md'; b=$?
[ "$a" = 2 ] && [ "$b" = 0 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = "$nb0" ] && [ "$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')" = "$na0" ] && grep -q $'\t共同前提\tfactory-x$' _tmp/factory/blocked.tsv; ok "第 3 次验收没写共同前提：拦下不派、不记派工和轮次，点出三条规矩，说清写哪个文件（${a}${b}）" $?
printf '# 这几轮的共同前提\n前两轮都假定替身一定写 verdict。\n' > _tmp/factory/a1/premise.md
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸'; b=$?
bt='[阻断] a.py:3 空输入 → 崩。跑 python a.py 空。加判空'; zm='- [中] b.py:4 文案看错。截图对照'
grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md && ! grep -qF 'c.py:5' _tmp/factory/a1/out-enga/got.md; c=$?
ok "写了共同前提放行，三条规矩照点；上一轮审查的阻断和中（带列表记号的也算）原样附进验收任务书，[低] 的不附（${a}${b}${c}）" $(( a | b | c ))
# 上一轮审查完成后同名审查又被派（这一轮没跑完或还在跑）：上一轮的报告和令牌已经挪进 old/，当前 round 是新一轮的。reviews.tsv 记着完成那一轮的令牌，照它到 old/ 里找，
# 阻断和中照样附进验收任务书（负向核对：prev_review 退回只看当前 round、只查顶层 out-*，头一条红）；老记录没令牌的挑 old/ 里最新的一份；真找不到才说找不到
mv _tmp/factory/rvb/out-enga/stdout.txt _tmp/factory/rvb/out-enga/round "$T/"; mkdir -p _tmp/factory/rvb/out-enga/old/0101-000000; mv "$T/stdout.txt" "$T/round" _tmp/factory/rvb/out-enga/old/0101-000000/
printf 'r10-cccc\n' > _tmp/factory/rvb/out-enga/round; printf 'r10-cccc\n' > _tmp/factory/rvb/round
awk -F'\t' -v OFS='\t' '$1=="factory-x"&&$3=="rvb"{$7="r9-bbbb"} 1' _tmp/factory/reviews.tsv > "$T/rev2"; cp "$T/rev2" _tmp/factory/reviews.tsv
acc VERIFIED enga; a=$?; grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md && ! has "$(cat _tmp/factory/a1/out-enga/got.md)" '没找到上一轮审查报告'; b=$?
awk -F'\t' -v OFS='\t' '$1=="factory-x"&&$3=="rvb"{$7=""; NF=6} 1' _tmp/factory/reviews.tsv > "$T/rev2"; cp "$T/rev2" _tmp/factory/reviews.tsv
acc VERIFIED enga; c=$?; grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "上一轮审查报告：同名审查被重派、报告挪进 old/ 以后照 reviews.tsv 记的令牌照样找得到，阻断和中不漏；老记录没令牌的挑最新的一份（${a}${b}${c}${d}）" $?
rm -f _tmp/factory/a1/premise.md; FAKE_VERDICT=VERIFIED FAC_NO_PREMISE=夹具里连着验 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; a=$?; grep -q $'\t没写共同前提\tfactory-x\t夹具里连着验$' _tmp/factory/bypass.tsv; b=$?
ok "写了理由直接派：放行，理由进 bypass.tsv（${a}${b}）" $(( a | b ))
# 只数没过的：VERIFIED 的不算；行尾标了“环境失败”的也不算一轮（修环境重跑），没标的全算（负向核对：数轮次时不看结论、不看行尾的标记，头两条也被拦，红）
cp _tmp/factory/accepts.tsv "$T/acc.bak"; printf 't\tv\tfactory-x\te\tVERIFIED\nt\tv\tfactory-x\te\tVERIFIED\n' > _tmp/factory/accepts.tsv
acc VERIFIED enga; a=$?; ! has "$(cat "$T/o")" '共同前提闸'; printf 't\tv\tfactory-x\te\tNOT_VERIFIED\nt\tv\tfactory-x\te\tNOT_VERIFIED\t环境失败\nt\tv\tfactory-x\te\tINCONCLUSIVE\t没结论\n' > _tmp/factory/accepts.tsv
acc VERIFIED enga; b=$?; ! has "$(cat "$T/o")" '共同前提闸'; printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' >> _tmp/factory/accepts.tsv; acc VERIFIED enga; c=$?; has "$(cat "$T/o")" '共同前提闸'; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 2 ] && [ "$d" = 0 ]; ok "数验收轮次只数没过的：VERIFIED 的不算，标了环境失败的不算，两轮没过才拦（${a}${b}${c}）" $?
# 主控停掉的、没结论的不算一轮：退出 143 记“没结论”，前面只有 1 轮真没过，共同前提闸不拦
# （负向核对：scripts/fac 把停掉/没结论记成普通没过——删掉 env=没结论 那段，tail 不是 INCONCLUSIVE/没结论，且下面再派被“已 2 轮”拦下，rc 变 2，s2/s3/s4 红）
printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' > _tmp/factory/accepts.tsv
FAKE_RC=143 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; s1=$?
tail -1 _tmp/factory/accepts.tsv | grep -q $'\tINCONCLUSIVE\t没结论\t' && has "$(cat "$T/o")" '记了一笔没结论' && [ "$(LC_ALL=C awk -F'\t' '$5!="VERIFIED" && $6!="环境失败" && $6!="没结论"{n++}END{print n+0}' _tmp/factory/accepts.tsv)" = 1 ]; s2=$?
acc VERIFIED enga; s3=$?; ! has "$(cat "$T/o")" '共同前提闸'; s4=$?
[ "$s2$s3$s4" = 000 ]; ok "主控停掉/没结论的不算一轮：记“没结论”，共同前提闸不数" $?
cp "$T/acc.bak" _tmp/factory/accepts.tsv; printf '# 这几轮的共同前提\n自检后面的用例接着用这条分支验。\n' > _tmp/factory/a1/premise.md
# 共同前提绑轮次：放行时把“当时没过几轮”和 premise.md 的指纹记进 premise.tsv（按分支记）。之后又没过一轮，文件一个字没改就拦（第 4 次），改过才放行；第 5 次同理；
# 换个活名把旧文件原样拷过去也算原样；写了理由照旧放行、记 bypass.tsv（负向核对：premise_gate 退回只核“非空存在”，第 4 次、换活名两条红）
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸'; e=$?                                       # 第 3 次放行：记下当时 2 轮、这份文件的指纹
printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' >> _tmp/factory/accepts.tsv                                 # 第 3 次也没过
nb1="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; acc VERIFIED enga; b=$?; has "$(cat "$T/o")" '又没过了 1 轮' && has "$(cat "$T/o")" '一个字没改' && ! has "$(cat "$T/o")" '还没写'; f=$?
[ "$b" = 2 ] && [ "$nb1" = "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" ] && grep -q $'\t共同前提\tfactory-x$' _tmp/factory/blocked.tsv; g=$?
mkdir -p _tmp/factory/a2; cp _tmp/factory/a1/brief.md _tmp/factory/a2/brief.md; cp _tmp/factory/a1/premise.md _tmp/factory/a2/premise.md   # 换个活名，旧文件原样拷过去
nb2="$(grep -c '"job":"a2"' _tmp/factory/tally.jsonl)"; FAKE_VERDICT=VERIFIED bash "$F" accept a2 enga "$X" 60 > "$T/o" 2>&1; c=$?; has "$(cat "$T/o")" '又没过了 1 轮' && [ "$nb2" = "$(grep -c '"job":"a2"' _tmp/factory/tally.jsonl)" ] && [ ! -e _tmp/factory/a2/accept.tsv ]; h=$?
rm -rf _tmp/factory/a2
printf '\n这次改了：第 3 次没过是因为任务书没写清要带令牌。\n' >> _tmp/factory/a1/premise.md                   # 照新没过的那一轮更新过
acc VERIFIED enga; d=$?; has "$(cat "$T/o")" '共同前提闸'; i=$?                                         # 第 4 次放行：记下 3 轮、新指纹
printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' >> _tmp/factory/accepts.tsv                                 # 第 4 次也没过
acc VERIFIED enga; j=$?; has "$(cat "$T/o")" '又没过了 1 轮'; k=$?                                       # 第 5 次：原样再派又拦
nb3="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; FAKE_VERDICT=VERIFIED FAC_NO_PREMISE=第5次夹具 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; l=$?
grep -q $'\t没写共同前提\tfactory-x\t第5次夹具$' _tmp/factory/bypass.tsv && [ "$l" = 0 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = $((nb3+1)) ]; m=$?
[ "$a" = 0 ] && [ "$b" = 2 ] && [ "$c" = 2 ] && [ "$d" = 0 ] && [ "$j" = 2 ] && [ "${e}${f}${g}${h}${i}${k}${m}" = 0000000 ]; ok "共同前提绑轮次：第 3 次放行时记下没过几轮和文件指纹，第 3 次也没过后原样再派（第 4 次）拦下，更新过才放行，第 5 次同理；换活名拷旧文件一样拦；写了理由放行并记 bypass.tsv（${a}${b}${c}${d}${j}）" $?
cp "$T/acc.bak" _tmp/factory/accepts.tsv
# 这道闸验完了：后面的用例验的是 verdict 怎么核，同一条分支还会没过好几轮，每次派之前换一份共同前提（闸要求每多一轮没过就更新）
prem() { pc=$(( ${pc:-0} + 1 )); printf '# 这几轮的共同前提\n自检夹具：第 %s 次派验收，每派一次换一份。\n' "$pc" > _tmp/factory/a1/premise.md; }
acc() { prem; FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
# 找不到上一轮审查报告（这条分支没审过）：任务书里说一句，不拦（负向核对：找不到就拦，红）
grep -v $'^factory-x\t' _tmp/factory/reviews.tsv > "$T/rev"; cp "$T/rev" _tmp/factory/reviews.tsv   # 不接 &&：表里只有这条分支的行时 grep 一行没选中、退出 1，照换空表
acc VERIFIED enga; a=$?; has "$(cat _tmp/factory/a1/out-enga/got.md)" '没找到上一轮审查报告'; b=$?
cp "$T/rev.bak" _tmp/factory/reviews.tsv; rm -rf _tmp/factory/rvb; ok "找不到上一轮审查报告：验收任务书里说一句，照派不拦（${a}${b}）" $(( a | b ))
# 受控样板：.factory/config 写 FAC_SAMPLES=<项目根相对或绝对路径>，验收任务书头部列出来（只读）；路径不存在停下说清、不派（负向核对：拿掉 run 里那一行，头部没有这一行，红）
mkdir -p _tmp/samples; printf 'FAC_SAMPLES=_tmp/samples\n' > .factory/config; acc VERIFIED enga; a=$?
root="$(pwd -P)/_tmp"   # 证据目录只写工作树的相对路径；项目根下的 _tmp 就是受控样板所在
grep -qF "受控样板：$root/samples（只读，不改、不拷出仓库）" _tmp/factory/a1/out-enga/got.md && [ "$(grep -n '^受控样板：' _tmp/factory/a1/out-enga/got.md | cut -d: -f1)" -lt "$(grep -n -x -F '# 验收' _tmp/factory/a1/out-enga/got.md | cut -d: -f1)" ]; b=$?
printf 'FAC_SAMPLES=%s\n' "$root/samples" > .factory/config; acc VERIFIED enga; grep -qF "受控样板：$root/samples（只读，不改、不拷出仓库）" _tmp/factory/a1/out-enga/got.md; c=$?
printf 'FAC_SAMPLES=_tmp/no-such-samples\n' > .factory/config; nb0="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; d=$?; has "$(cat "$T/o")" '受控样板的路径不存在' && [ "$d" = 2 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = "$nb0" ]; e=$?; d=0
rm -f .factory/config; acc VERIFIED enga; ! grep -q '^受控样板：' _tmp/factory/a1/out-enga/got.md; f=$?
ok "受控样板：项目根相对、绝对路径都写进验收任务书头部；路径不存在停下说清、不派；没设不写（${a}${b}${c}${d}${e}${f}）" $(( a | b | c | d | e | f ))
# 验收起止的负载记进证据目录 load.txt：时间、loadavg、核数、正在跑的 fac 活，起止各一条；结束时负载超过核数提醒、行尾记环境失败；工人没派出去也记（负向核对：拿掉 load_note 那两行，load.txt 不在，红）
mkdir -p _tmp/factory/slp; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/slp/brief.md; FAKE_SLEEP=8 bash "$F" run engb slp "$X" 60 调研 >/dev/null 2>&1 &
for i in 1 2 3 4 5 6 7 8 9 10; do [ -f _tmp/factory/running/slp-engb ] && break; sleep 1; done
acc VERIFIED enga; wait; ev="$(ls -td _tmp/factory/a1/evidence-* | head -1)"
read -r badl _ < <(LC_ALL=C awk -F'\t' 'NF!=6||$2!="本机"||$4!~/^[0-9.]+ [0-9.]+ [0-9.]+$/||$5!~/^[0-9]+$/||$1=="开始"&&index($6,"slp（调研）")==0' "$ev/load.txt" | wc -l)   # load.txt 每行六段：起止、机器（本机验收是“本机”）、时间、loadavg、核数、在跑的活
[ "$(cut -f1 "$ev/load.txt" | tr '\n' ' ')" = "开始 结束 " ] && [ "$badl" -eq 0 ]; a=$?
! has "$(cat "$T/o")" '验收时机器忙'; b=$?
FAC_LOADAVG='9999 1 1' acc VERIFIED enga; has "$(cat "$T/o")" '验收时机器忙，结果可能受影响：结束时负载 9999' && has "$(cat "$T/o")" "核数 $(getconf _NPROCESSORS_ONLN)（本机）" && LC_ALL=C awk -F'\t' 'END{exit !($5=="VERIFIED" && $6=="环境失败")}' _tmp/factory/accepts.tsv; c=$?
# 环境失败只认 fac run 自己写下的原因，不按退出码一概而论：本地工人自己退 75 不算（工人契约只说失败退非零），照算一轮（负向核对：accept 退回 case "$rc" in 75|76|73，这条红）
FAKE_RC=75 acc VERIFIED enga; awk -F'\t' 'END{exit !($5=="VERIFIED" && $6=="")}' _tmp/factory/accepts.tsv && ! has "$(cat "$T/o")" '记了一笔环境失败'; d=$?
# fac 自己写下的原因之一：排队到点没派出去（placing 退 75、末行“没派出去：排队超过”）→ out 目录里有 envfail，记环境失败、不算一轮；没派出去就没有执行机，load.txt 的机器写“没派出去”、负载写“读不到”
# 排队超时没派出去不往 accepts.tsv 追加失败行（工人压根没启动），末行仍为上一用例的 VERIFIED/空，不污染统计
# （负向核对：fac run 不写 envfail，这条红）
cp _tmp/factory/a1/brief.md "$T/a1brief"; printf '# 验收\n资源：cpu=4 mem=1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/a1/brief.md; prem
na0="$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')"
env -u FAC_NO_QUEUE FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.1" FAC_QUEUE_MAX=0 FAC_QUEUE_POLL=0.2 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; e=$?; cp "$T/a1brief" _tmp/factory/a1/brief.md
na1="$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')"
[ "$e" = 1 ] && [ "$(cat _tmp/factory/a1/out-enga/rc)" = 75 ] && grep -q '^没派出去：排队超过 0 分钟，各处都放不下$' "$T/o" && [ -s _tmp/factory/a1/out-enga/envfail ] && has "$(cat "$T/o")" '记了一笔环境失败（排队超时没派出去：排队超过 0 分钟' && [ "$na0" = "$na1" ] && tail -1 _tmp/factory/accepts.tsv | LC_ALL=C awk -F'\t' '{exit !($5=="VERIFIED" && $6=="")}'; f=$?   # fac accept 自己的退出码：不是 VERIFIED 就是 1；工人的 75 在 rc 里；排队超时未派出去不追加 accepts.tsv，末行仍为上一用例的 VERIFIED/空
ev="$(ls -td _tmp/factory/a1/evidence-* | head -1)"; [ "$(cut -f1,2 "$ev/load.txt" | tr '\n\t' '  ')" = "开始 没派出去 结束 没派出去 " ] && [ "$(LC_ALL=C awk -F'\t' '$1=="结束"{print $4}' "$ev/load.txt")" = 读不到 ]; g=$?
[ $(( a | b | c | d | f | g )) = 0 ]; ok "验收起止各记一次负载进 load.txt（起止、机器、时间、loadavg、核数、在跑的 fac 活）；结束时执行机负载超过核数提醒、记环境失败。环境失败只认 fac 自己写下的原因：排队到点没派出去记、本地工人自己退 75 不记；没派出去的 load.txt 写“没派出去”“读不到”（${a}${b}${c}${d}${f}${g}）" $?
# 远程验收的 load.txt：远程那台自己记的两行原样抄进来，没带回来的行写“读不到”，不拿主控机的顶替（真远程那一段另验；负向核对：load_lines 缺行时不补“读不到”，这条红）
ll="$(d="$(mktemp -d)"; mkdir -p "$d/ro" "$d/ev"; printf '开始\tfh\t2026-01-01T00:00:00Z\t9.5 1 1\t4\t在跑的 fac 活：远程机上看不到\n' > "$d/ro/load.txt"
bash -c "$(sed -n '/^load_lines() {/,/^}/p' "$H/scripts/fac")
load_lines \"\$1/ev\" \"\$1/ro\" fh host \"\$2\" \"\$3\"; cat \"\$1/ev/load.txt\"; rm -rf \"\$1\"" _ "$d" $'t0\t1 1 1\t8\t无' $'t1\t1 1 1\t8\t无')"
[ "$(printf '%s\n' "$ll" | cut -f1,2,4 | tr '\n\t' '  ')" = "开始 fh 9.5 1 1 结束 fh 读不到 " ]; ok "远程验收的 load.txt：远程自己记的行原样抄进来，没带回来的行写“读不到”，不拿主控机的顶替 $ll" $?
rm -rf _tmp/factory/slp
FAKE_RC=3 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没跑完; ok "验收人跑挂了不算过" $?
FAKE_NOEV=1 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没留下证据; ok "没证据不算过" $?
FAKE_REAL=真机试登录 acc VERIFIED enga; [ -s _tmp/factory/holds/factory-x ]; ok "替身验不出的自动挂成条件" $?
# fac accept 机器核 verdict（references/acceptance.md「fac accept 怎么核」）。任务书头部只写工作树的相对路径 _tmp/evidence/，不出现主控机绝对路径
evd="$(sed -n 's/^证据目录：//p' _tmp/factory/a1/out-enga/got.md | head -1)"; grep -q '^轮次：r[0-9]*-' _tmp/factory/a1/out-enga/got.md && [ "$evd" = '_tmp/evidence/' ] && ! grep -q "$PWD" _tmp/factory/a1/out-enga/got.md && [ -d "$(ls -td _tmp/factory/a1/evidence-* | head -1)" ]; ok "验收任务书头部只给工作树的相对路径 _tmp/evidence/，不出现主控机绝对路径（${evd}）" $?
# 派验收前把验收工作树的 _tmp/evidence 清掉，上一轮的不混进来（负向核对：拿掉 fac run 里清 _tmp/evidence 那一行，这条红）
mk ce ce; mkdir -p _tmp/factory/ce _tmp/wt-ce/_tmp/evidence; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ce/brief.md; echo 上一轮 > _tmp/wt-ce/_tmp/evidence/old.txt
bash "$F" run engb ce _tmp/wt-ce 60 验收 > "$T/o" 2>&1; a=$?
[ ! -e _tmp/wt-ce/_tmp/evidence/old.txt ] && [ "$a" = 0 ]; rcce=$?; [ "$rcce" = 0 ] || { echo "--清证据 a=$a--"; cat "$T/o"; ls -la _tmp/wt-ce/_tmp/evidence 2>&1; }
ok "派验收前清掉验收工作树的 _tmp/evidence，上一轮的不混进来" $rcce
rm -rf _tmp/wt-ce; git branch -qD factory/ce 2>/dev/null || :
# 没带这一轮令牌的 verdict 不算：带别的轮的令牌、没带令牌，都记 INCONCLUSIVE 并说为什么（负向核对：拿掉 accept 里查令牌那一段，前两条仍判 VERIFIED，红）
FAKE_NOTOK=1 acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; q=$?; FAKE_NOTOK=none acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ]; ok "verdict 带别的轮的令牌、没带令牌：不算这一轮的，记 INCONCLUSIVE（${p}、${r}）" $?
# #78 宽松轮次令牌：没有“轮次：”字段、单独一整行就是本轮令牌（去掉首尾空白与 Markdown * / # / 反引号）也认；单独一整行是别的轮令牌照旧拒收。
# （负向核对：vtok 只看“轮次：”字段，第一条红；把任意整行都当令牌，第二条红）
cat > "$EN/engtok" <<'ETOK'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
mkdir -p "$1/_tmp/evidence"
{
  printf 'VERIFIED\n'
  case "${FAKE_TOKEN_LINE:-plain}" in
    plain) printf '%s\n' "$tok" ;;
    markdown) printf '**`%s`**\n' "$tok" ;;
    wrong) printf 'r0-别的轮\n' ;;
    empty) : ;;
  esac
  printf '体检：0\n'
} > "$1/_tmp/evidence/verdict"
echo 截图 > "$1/_tmp/evidence/1.txt"; cp "$2" "$3/got.md"; echo 0 > "$3/rc"
ETOK
chmod +x "$EN/engtok"
acctok() { prem; FAKE_TOKEN_LINE="$1" bash "$F" accept a1 engtok "$X" 60 > "$T/o" 2>&1; }
acctok plain; a=$?; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '验收 a1：VERIFIED'; q=$?
acctok markdown; b=$?; p2="$(cut -f6 _tmp/factory/a1/accept.tsv)"
acctok wrong; c=$?; p3="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌' && has "$(cat "$T/o")" 'r0-别的轮'; r2=$?
acctok empty; d=$?; p4="$(cut -f6 _tmp/factory/a1/accept.tsv)"
[ "$a" = 0 ] && [ "$p" = VERIFIED ] && [ "$q" = 0 ] && [ "$b" = 0 ] && [ "$p2" = VERIFIED ] && [ "$c" = 1 ] && [ "$p3" = INCONCLUSIVE ] && [ "$r2" = 0 ] && [ "$d" = 1 ] && [ "$p4" = INCONCLUSIVE ]
ok "#78 verdict 单独整行本轮令牌（纯令牌或 Markdown 包着）放行；单独整行他轮令牌、缺令牌仍拒收记 INCONCLUSIVE（${p}/${p2}/${p3}/${p4}）" $?
ftok="$(python3 - "$H" <<'PYFT'
import os, sys, tempfile
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import fulltest
dims = "能通：过\n能用：过\n好用：过\n好看：过\n体检：0\n"
def check(body):
    d = tempfile.mkdtemp(prefix="ftok-")
    open(os.path.join(d, "1.txt"), "w").write("证据\n")
    open(os.path.join(d, "verdict"), "w").write(body)
    return fulltest.check_verdict(d, "r9-a1b2c3d4", require_account=False)
a = check("VERIFIED\n**`r9-a1b2c3d4`**\n" + dims)
b = check("VERIFIED\nr0-别的轮\n" + dims)
c = check("VERIFIED\n轮次：r9-a1b2c3d4\n" + dims)
print("fulltest_ok=%d" % (1 if a["verdict"] == "VERIFIED" and a["token_ok"] and b["verdict"] == "INCONCLUSIVE" and not b["token_ok"] and c["verdict"] == "VERIFIED" and c["token_ok"] and "r0-别的轮" in b["why"] else 0))
PYFT
)"; has "$ftok" 'fulltest_ok=1'
ok "#78 fulltest.py 同步认单独整行本轮令牌（含 Markdown），他轮令牌拒收并记 INCONCLUSIVE $ftok" $?
# VERIFIED 还要体检退出码是 0：不是 0、没写都降成 INCONCLUSIVE；NOT_VERIFIED 写了非 0 照收（负向核对：拿掉查体检那一段，前两条仍判 VERIFIED，红）
FAKE_CHECK=2 acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '体检退出码是 2，不是 0'; q=$?; FAKE_CHECK=none acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没写体检的退出码'; s2=$?
FAKE_CHECK=1 acc NOT_VERIFIED enga; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ] && [ "$s2" = 0 ] && [ "$t" = NOT_VERIFIED ]; ok "VERIFIED 但体检退出码不是 0、没写：降成 INCONCLUSIVE；NOT_VERIFIED 不降（${p}、${r}、${t}）" $?
mv _tmp/factory/holds/factory-x "$T/holdx-nv"; land; nvrc=$?; nvmsg="$(cat "$T/o")"; mv "$T/holdx-nv" _tmp/factory/holds/factory-x
[ $ilrc -ne 0 ] && [ $nvrc -ne 0 ] && has "$ilmsg" '没有验收回执' && has "$nvmsg" '没有验收回执'; rnv=$?
ok "末轮是 INCONCLUSIVE、NOT_VERIFIED 的分支没有回执，land 一样拒绝" $rnv
# 写了没走到的地图行：照收 VERIFIED，每行挂成合并前条件（负向核对：拿掉 vskip 那一行，holds 里没有这一行，红）
FAKE_SKIP='下单｜小程序入口' acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; grep -qx '没走到的功能地图行：下单｜小程序入口' _tmp/factory/holds/factory-x; q=$?; [ "$p" = VERIFIED ] && [ "$q" = 0 ]; ok "verdict 写了没走到的地图行：照收 VERIFIED，每行挂成合并前条件" $?
# 没走到的地图行里原因写着“与本改动无关”的合成一条（验收人判定无关的地图行（N 行）：甲、乙），开回执前主幕僚兑现这一条就行；没写原因的、写走不到的、地图里对不上这一行的照旧逐条挂；
# 改动碰到的文件在地图那一行（README 那一行和它指向的说明）里列着却写成无关的，不并进汇总、单独挂并点名改动碰到了哪个文件；汇总那条没兑现合并照拦
# （负向核对：hold_skips 换回逐条挂，汇总那条没有，第一句红；去掉查文件那一步，“改动碰到了 x”那句红；合并不拦，后两句红）
mk sk1 sk1; echo 两遍 > _tmp/wt-sk1/x; printf -- '- [支付](pay.md)\n- [登录](login.md)\n' >> _tmp/wt-sk1/.agents/skills/verify-x/features/README.md
for fd in pay login; do printf '## 子功能\n走一遍\n## 怎么到这里\ny\n## 怎么操作\ny\n## 容易看错的地方\ny\n' > "_tmp/wt-sk1/.agents/skills/verify-x/features/$fd.md"; done
git -C _tmp/wt-sk1 add -A; git -C _tmp/wt-sk1 commit -qm 地图
mkdir -p _tmp/factory/sk1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/sk1/brief.md
skacc() { rm -f _tmp/factory/holds/factory-sk1; FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED FAKE_SKIP="$1" bash "$F" accept sk1 enga _tmp/wt-sk1 60 > "$T/o" 2>&1; }
skn() { grep -c . _tmp/factory/holds/factory-sk1 2>/dev/null || echo 0; }
skacc $'支付：与本改动无关\n- 下单：与本改动无关\n- 登录：环境起不来\n- 退款：与本改动无关'; ra=$?
[ "$(skn)" = 4 ] && grep -qx '验收人判定无关的地图行（1 行）：支付' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：下单：与本改动无关（改动碰到了 x）' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：登录：环境起不来' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：退款：与本改动无关' _tmp/factory/holds/factory-sk1 && has "$(cat "$T/o")" '合成了一条合并前条件' && has "$(cat "$T/o")" '改动碰到了地图那一行里列着的文件' && has "$(cat "$T/o")" '地图里对不上这几行'; ra=$?
skacc $'支付: 与本改动无关\n- 登录：与本改动无关\n- 下单：环境起不来'
[ "$(skn)" = 2 ] && grep -qx '验收人判定无关的地图行（2 行）：支付、登录' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：下单：环境起不来' _tmp/factory/holds/factory-sk1 && [ "$(cut -f6 _tmp/factory/sk1/accept.tsv)" = VERIFIED ] && has "$(cat "$T/o")" '验收人判定无关的地图行（2 行）：支付、登录'; rb=$?
bash "$F" land _tmp/wt-sk1 标题 "$T/body" > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" 有条件没兑现; c1=$?
bash "$F" hold factory/sk1 --done '没走到的功能地图行：下单：环境起不来 → 起来了 → 做到' >/dev/null 2>&1; [ "$(skn)" = 1 ]
bash "$F" land _tmp/wt-sk1 标题 "$T/body" > "$T/o" 2>&1; a2=$?; has "$(cat "$T/o")" '验收人判定无关的地图行（2 行）：支付、登录'; c2=$?
[ $ra = 0 ] && [ $rb = 0 ] && [ $a -ne 0 ] && [ $c1 = 0 ] && [ $a2 -ne 0 ] && [ $c2 = 0 ]; r=$?
[ $r = 0 ] || { echo "--地图行汇总 $ra/$rb/$a/$c1/$a2/$c2--"; cat "$T/o"; cat _tmp/factory/holds/factory-sk1 2>&1; }
ok "没走到的地图行写着“与本改动无关”的合成一条，其余照旧逐条挂；改动碰到地图那一行里列着的文件的不并进汇总、点名；汇总那条没兑现合并照拦" $r
git worktree remove --force _tmp/wt-sk1 2>/dev/null; git branch -qD factory/sk1 2>/dev/null; rm -rf _tmp/factory/sk1 _tmp/factory/holds/factory-sk1
# ctl check-skip（验收人写“与本改动无关”前的只读交叉核对）走命令行入口实跑：对行名、查文件、基准怎么取都收拢在 scripts/skip_check.py，scripts/fac 的 hold_skips 也调这一份（新99）。
# 独立临时 git 仓：验收 skill 的功能地图（链接行、带冒号顿号的标题）、子页正文点名脚本、自己那份 scripts/skip_check.py；origin/main 落后 HEAD 一个提交（只改了 seed.txt），改动用未提交的工作区改动和未跟踪文件
SK="$T/skipcs"; CTL="$H/.agents/skills/verify-factory/ctl"; rm -rf "$SK"
( export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1; git init -q --bare "$SK/o.git" && git clone -q "$SK/o.git" "$SK/wt" 2>/dev/null && cd "$SK/wt" && git config user.name t && git config user.email t@example.invalid \
  && git checkout -q -b main && printf '_tmp/\n' > .gitignore && mkdir -p .factory .agents/skills/verify-factory/features scripts sub \
  && printf 'FAC_UI=no\nFAC_BASE=main\n' > .factory/config \
  && printf '# 功能地图\n- [fac fulltest：完整测试四维核验、分档与硬闸](cli-health.md)\n- [支付](pay.md)\n' > .agents/skills/verify-factory/features/README.md \
  && printf '## 怎么操作\n跑 scripts/fulltest.py check\n' > .agents/skills/verify-factory/features/cli-health.md \
  && printf '## 怎么操作\n走一遍 scripts/pay.py\n' > .agents/skills/verify-factory/features/pay.md \
  && echo x > seed.txt && echo x > scripts/pay.py && echo x > scripts/fulltest.py && cp "$H/scripts/skip_check.py" scripts/ \
  && git add -A && git commit -qm init && echo y >> seed.txt && git commit -qam seed && git update-ref refs/remotes/origin/main HEAD^ ); sk0=$?
csk() {   # csk <verdict 正文（printf %b 的写法）> [基准]：实跑 ctl check-skip，退出码记在 csk_rc，两个流合在 csk_out
  printf '%b' "$1" > "$SK/v.txt"; shift
  env -u FAC_BASE bash "$CTL" check-skip "$SK/wt" "$SK/v.txt" "$@" > "$SK/o.txt" 2> "$SK/e.txt"; csk_rc=$?
  csk_out="$(cat "$SK/o.txt" "$SK/e.txt")"; return 0; }
csk 'VERIFIED\n跳过的地图行：无\n'; a=$csk_rc; has "$csk_out" '跳过的地图行为无/空，退出 0'; b=$?
csk 'VERIFIED\n跳过的地图行：\n\n体检：0\n'; c=$csk_rc; has "$csk_out" '跳过的地图行为无/空，退出 0'; d=$?
csk $'VERIFIED\n跳过的地图行：\n- 支付：与本改动无关\n- fac fulltest：完整测试四维核验、分档与硬闸：与本改动无关\n'; e=$csk_rc
has "$csk_out" '跳过行与本次改动文件无交叠，退出 0' && has "$csk_out" '范围 origin/main...HEAD，改动 1 个文件'; f=$?
echo y >> "$SK/wt/scripts/pay.py"   # 未提交的工作区改动
csk $'VERIFIED\n跳过的地图行：\n- scripts/pay.py：与本改动无关\n'; g=$csk_rc; has "$csk_out" '本次改动碰到了 scripts/pay.py' && has "$csk_out" '行内引用 scripts/pay.py'; h=$?
csk $'VERIFIED\n跳过的地图行：\n- scripts/*.py：与本改动无关\n'; i=$csk_rc; has "$csk_out" '本次改动碰到了 scripts/pay.py'; j=$?
echo u > "$SK/wt/sub/only.txt"   # 未跟踪
csk $'VERIFIED\n跳过的地图行：\n- only.txt：与本改动无关\n'; k=$csk_rc; has "$csk_out" '本次改动碰到了 sub/only.txt'; l=$?
echo y >> "$SK/wt/scripts/fulltest.py"   # 未提交的工作区改动，地图页说明正文里点名的脚本
csk $'VERIFIED\n跳过的地图行：\n- fac fulltest：完整测试四维核验、分档与硬闸：与本改动无关\n'; m=$csk_rc
has "$csk_out" '功能地图 .agents/skills/verify-factory/features/cli-health.md' && has "$csk_out" '涉及本次改动文件 scripts/fulltest.py' && has "$csk_out" '发现跳过行命中本次改动文件'; nn=$?
[ $sk0 = 0 ] && [ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 1 ] && [ $h = 0 ] && [ $i = 1 ] && [ $j = 0 ] && [ $k = 1 ] && [ $l = 0 ] && [ $m = 1 ] && [ $nn = 0 ]; ok "ctl check-skip 走命令行入口：跳过的地图行为无/空、无关地图行没碰本次改动文件退 0（范围 origin/main...HEAD）；改动碰到跳过行里的相对路径、通配符、裸文件名（未跟踪的 sub/only.txt 也算）退 1 并点名文件；碰到跳过行指向的地图页说明正文里点名的脚本（未提交的工作区改动）退 1 并点名地图页和文件" $?
rm -f "$SK/v.txt"; bash "$CTL" check-skip "$SK/wt" "$SK/v.txt" > "$SK/o.txt" 2>&1; o=$?; has "$(cat "$SK/o.txt")" 'verdict 文件不在'; p=$?
mkdir -p "$SK/nogit/scripts"; cp "$H/scripts/skip_check.py" "$SK/nogit/scripts/"; printf 'VERIFIED\n' > "$SK/v2.txt"
bash "$CTL" check-skip "$SK/nogit" "$SK/v2.txt" > "$SK/e.txt" 2>&1; q=$?; has "$(cat "$SK/e.txt")" '不是 git 工作树'; r=$?
git init -q "$SK/noscript" 2>/dev/null; bash "$CTL" check-skip "$SK/noscript" "$SK/v2.txt" > "$SK/e.txt" 2>&1; s2=$?; has "$(cat "$SK/e.txt")" '缺规则脚本'; s3=$?
[ $o = 1 ] && [ $p = 0 ] && [ $q = 1 ] && [ $r = 0 ] && [ $s2 = 1 ] && [ $s3 = 0 ]; ok "ctl check-skip 失败关闭：verdict 文件不在、不是 git 工作树、缺 scripts/skip_check.py 都退 1 并说明缺什么" $?
# 负向核对（撤修必红）：临时仓里那份 scripts/skip_check.py 拆掉命中判定（bounded 永远说没写到），地图页说明那条 check-skip 从退 1 变退 0、hold 给 hold_skips 的协议从 single…hit 变 pool，两条同时红；拷回来两条恢复。
# 经 fac accept 的 hold_skips 那条（上面“合成一条”那一句）同样拆法实跑过一遍同红、恢复同绿，证据在当次任务的 _tmp/evidence/
git -C "$SK/wt" commit -qam 改动; printf '%s\n' 'fac fulltest：完整测试四维核验、分档与硬闸：与本改动无关' > "$SK/rel"
hrow=$'VERIFIED\n跳过的地图行：\n- fac fulltest：完整测试四维核验、分档与硬闸：与本改动无关\n'
python3 "$SK/wt/scripts/skip_check.py" hold "$SK/wt" HEAD main "$SK/rel" > "$SK/hold.txt"; has "$(cat "$SK/hold.txt")" $'\037hit\037scripts/fulltest.py'; z0=$?
cp "$SK/wt/scripts/skip_check.py" "$SK/sc.bak"
python3 - "$SK/wt/scripts/skip_check.py" <<'PYBRK'
import sys
p = sys.argv[1]; s = open(p, encoding="utf-8").read()
old = "    return re.search("; assert s.count(old) == 1
open(p, "w", encoding="utf-8").write(s.replace(old, "    return False and re.search("))
PYBRK
csk "$hrow"; t=$csk_rc; has "$csk_out" '跳过行与本次改动文件无交叠，退出 0'; u=$?
python3 "$SK/wt/scripts/skip_check.py" hold "$SK/wt" HEAD main "$SK/rel" > "$SK/hold.txt"; ! has "$(cat "$SK/hold.txt")" $'\037hit\037' && has "$(cat "$SK/hold.txt")" $'pool\037'; v2=$?
cp "$SK/sc.bak" "$SK/wt/scripts/skip_check.py"
csk "$hrow"; w=$csk_rc; has "$csk_out" '涉及本次改动文件 scripts/fulltest.py'; x2=$?
python3 "$SK/wt/scripts/skip_check.py" hold "$SK/wt" HEAD main "$SK/rel" > "$SK/hold.txt"; has "$(cat "$SK/hold.txt")" $'\037hit\037scripts/fulltest.py'; y2=$?
[ $z0 = 0 ] && [ $t = 0 ] && [ $u = 0 ] && [ $v2 = 0 ] && [ $w = 1 ] && [ $x2 = 0 ] && [ $y2 = 0 ]; ok "撤掉 scripts/skip_check.py 的命中判定：ctl check-skip 的地图页说明那条从退 1 变退 0、hold 给 hold_skips 的协议从 single…hit 变 pool（两条同时红）；拷回来都恢复" $?
rm -rf "$SK"
# verdict 找两处：写进被验收的工作树 _tmp/evidence 也收得到，搬进证据目录并说一声（负向核对：pick_verdict 不看被验收的工作树，红）
FAKE_EVD="$X/_tmp/evidence" acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '已搬进证据目录'; q=$?; [ "$(cut -f7 _tmp/factory/a1/accept.tsv)" -ge 1 ] && [ "$p" = VERIFIED ] && [ "$q" = 0 ]; ok "verdict 写在被验收的工作树 _tmp/evidence：搬进证据目录、说一声，照收" $?
# 上一轮留在被验收的工作树里的 verdict（旧令牌），这一轮验收人没写 verdict：不能拿它顶（负向核对：同查令牌那一段）
acc "" enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; q=$?; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ]; ok "上一轮留下的 verdict 不算这一轮的：这一轮没写就记 INCONCLUSIVE" $?
# must-real.txt 不论结论是什么都挂成合并前条件，放在证据子目录里的也挂（负向核对：只收顶层的 must-real.txt，红）
FAKE_SUB=sub FAKE_REAL=真机再走一遍 acc NOT_VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; grep -qx '真机再走一遍' _tmp/factory/holds/factory-x; q=$?; [ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ]; ok "must-real.txt 不论结论是什么都挂成合并前条件，证据子目录里的也挂" $?
# must-real.txt 行首“发版前：”经 fac accept 挂到发版前，不挂合并前（负向核对：accept 不认行首“发版前：”，就挂成合并前，红）
mk rlz rlz; RZ="$T/r/_tmp/wt-rlz"
FAC_AUTHOR=engb FAKE_VERDICT=NOT_VERIFIED FAKE_REAL='发版前：真机看新版' bash "$F" accept a1 enga "$RZ" 60 > "$T/o" 2>&1; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"
grep -qx '真机看新版' _tmp/factory/holds/factory-rlz.release; q=$?; ! grep -qx '真机看新版' _tmp/factory/holds/factory-rlz 2>/dev/null; r=$?
rm -f _tmp/factory/holds/factory-rlz _tmp/factory/holds/factory-rlz.release; git worktree remove --force "$RZ" 2>/dev/null; git branch -qD factory/rlz 2>/dev/null
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = 0 ]; ok "must-real.txt 行首“发版前：”经 fac accept 挂到发版前，不挂合并前" $?
FAKE_SKIP='下单｜小程序入口' acc VERIFIED enga; [ "$(cut -f6 _tmp/factory/a1/accept.tsv)" = VERIFIED ]; ok "照规矩写的 VERIFIED 收得到" $?
grep -q 验收守则 _tmp/factory/a1/out-enga/got.md; ok "验收人拿到守则" $?
# 出了结论，验收工作树和 acc/ 分支就收掉（结论、报告、台账在 _tmp/factory/<活名> 下留着）：验的是哪份提交看 accept.tsv 第 2 列（负向核对：accept 结尾不收工作树，“工作树不在了”红）
[ "$(cut -f2 _tmp/factory/a1/accept.tsv)" = "$(git -C "$X" rev-parse HEAD)" ] && [ ! -e _tmp/wt-acc-a1 ] && ! git rev-parse -q --verify refs/heads/acc/a1 >/dev/null 2>&1 && [ -s _tmp/factory/a1/accept.tsv ] && [ -n "$(ls -d _tmp/factory/a1/evidence-*/ 2>/dev/null)" ]; ok "验的是作者那份提交（记在 accept.tsv）；出了结论验收工作树和分支收掉，证据和台账留着" $?
rcp a1; ok "真验过的能开回执" $?
# 同一轮出现两种结论不放行，取最差的（NOT_VERIFIED > INCONCLUSIVE > VERIFIED），说明“结论冲突”：同一份 verdict 里先写 VERIFIED 后写 NOT_VERIFIED；
# 顶层 VERIFIED、证据子目录里带同一轮令牌的 NOT_VERIFIED（或 INCONCLUSIVE）；只在报告正文里写的不算 verdict。只认带这一轮令牌的 verdict，别的轮留下的不进来
# （负向核对：拿掉 accept 里查冲突那一段，头两条仍判 VERIFIED，红）
# 同一份里两个词的走 accv，不走 acc：acc 会把 FAKE_VERDICT 换成自己的第一个参数
accv() { prem; FAKE_VERDICT="$1" bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; }
accv $'VERIFIED\nNOT_VERIFIED'; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; q=$?
FAKE_SUBV=NOT_VERIFIED acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; s2=$?
FAKE_SUBV=INCONCLUSIVE acc VERIFIED enga; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"
rm -rf "$X/_tmp/evidence"   # 被验收的工作树里上一轮留下的 verdict 先清掉：不留着混淆下一条
FAKE_SAY=$'先 verdict：NOT_VERIFIED，重跑后 verdict：VERIFIED' acc "" enga; u="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '只当参考'; s3=$?
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = NOT_VERIFIED ] && [ "$s2" = 0 ] && [ "$t" = INCONCLUSIVE ] && [ "$u" = INCONCLUSIVE ] && [ "$s3" = 0 ]; ok "同一轮出现两种结论（同一份里、顶层和证据子目录）：不放行，取最差的，说明结论冲突；只写在正文里的不算（${p}、${r}、${t}、${u}）" $?
# verdict 只认行首的结论词：说明句里提到别的结论词不算冲突（负向核对：vwords 改回“整词出现就算”，红）
vw="$(bash -c "$(sed -n '/^vwords() {/p' "$H/scripts/fac")"'; d=$(mktemp -d); printf "VERIFIED\n说明：上一轮是 NOT_VERIFIED，这轮修好了\n" > "$d/a"; vwords "$d/a"; rm -rf "$d"')"; [ "$vw" = VERIFIED ]; ok "verdict 说明句里提到别的结论词不算冲突，只认行首的（${vw}）" $?
accv $'VERIFIED\n再说一遍：VERIFIED'; w="$(cut -f6 _tmp/factory/a1/accept.tsv)"; ! has "$(cat "$T/o")" '结论冲突' && [ "$w" = VERIFIED ]; ok "同一轮写的都是同一个结论词（写了两遍）不算冲突，照收" $?
# 验收人把结论文件写成 verdict.txt、verdict.md：照样认。归档成证据目录里的 verdict（泵的 verdict_file_info 读的就是它），不另算一份证据；回执照开
# （负向核对：pick_verdict 的候选名单改回只有 verdict，记 INCONCLUSIVE，红；证据份数不排除 verdict.txt，份数成了 2，红）
accn() { prem; FAKE_VERDICT="$1" FAKE_VNAME="$2" bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; }
accn VERIFIED verdict.txt; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; en="$(cut -f7 _tmp/factory/a1/accept.tsv)"; evd="$(cut -f8 _tmp/factory/a1/accept.tsv)"
[ -s "$evd/verdict" ] && [ "$(sed -n 1p "$evd/verdict")" = VERIFIED ] && [ "$(sed -n 1p "$evd/verdict.txt")" = VERIFIED ]; q=$?
pvi="$(python3 - "$H" "$PWD" <<'PY'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
info = pump.verdict_file_info(pump.accept_record(sys.argv[2], "a1"))
tok = open(os.path.join(sys.argv[2], "_tmp", "factory", "a1", "round")).read().strip()
print(int(bool(info["exists"])), info["first"], int(info["round"] == tok), info["detail"] or "-")
PY
)"
[ "$pvi" = '1 VERIFIED 1 -' ]; r=$?; rcp a1; s=$?
[ "$p" = VERIFIED ] && [ "$en" = 1 ] && [ "$q" = 0 ] && [ "$r" = 0 ] && [ "$s" = 0 ]; ok "只有一份合格的 verdict.txt：记成它写的结论，归档成证据目录里的 verdict（泵读得到这一轮的令牌），不算证据份数，回执照开（${p}、${en} 份、泵=${pvi}）" $?
accn NOT_VERIFIED verdict.md; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; evd="$(cut -f8 _tmp/factory/a1/accept.tsv)"; [ "$p" = NOT_VERIFIED ] && [ -s "$evd/verdict" ] && [ "$(sed -n 1p "$evd/verdict")" = NOT_VERIFIED ]; q=$?
FAKE_NOTOK=1 accn VERIFIED verdict.txt; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; u=$?
FAKE_CHECK=2 accn VERIFIED verdict.md; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '体检退出码是 2，不是 0'; v=$?
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ] && [ "$t" = INCONCLUSIVE ] && [ "$u" = 0 ] && [ "$v" = 0 ]; ok "verdict.md 一样认；写成 verdict.txt、verdict.md 的，令牌不对、体检不是 0 照样不算 VERIFIED（${p}、${r}、${t}）" $?
# 多份冲突照样核：verdict.txt 写 VERIFIED、证据子目录的 verdict 写 NOT_VERIFIED（同一轮令牌），取最差的；名字正好叫 verdict、令牌却是旧轮的，输给带这一轮令牌的 verdict.txt（verdict 优先让位给令牌对得上）
FAKE_SUBV=NOT_VERIFIED accn VERIFIED verdict.txt; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; q=$?
cat > "$EN/engc" <<'E'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; mkdir -p "$1/_tmp/evidence"; cp "$2" "$3/got.md"
printf 'VERIFIED\n轮次：%s\n体检：0\n' "$tok" > "$1/_tmp/evidence/verdict.txt"; printf 'NOT_VERIFIED\n轮次：r0-旧的\n体检：0\n' > "$1/_tmp/evidence/verdict"
echo 截图 > "$1/_tmp/evidence/1.txt"; echo 0 > "$3/rc"
E
chmod +x "$EN/engc"; prem; bash "$F" accept a1 engc "$X" 60 > "$T/o" 2>&1; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; ! has "$(cat "$T/o")" '结论冲突'; s=$?; rm -f "$EN/engc"
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = VERIFIED ] && [ "$s" = 0 ]; ok "verdict.txt 和子目录的 verdict 同一轮写了两种结论：照样算冲突，取最差的（${p}）；名字叫 verdict 但带的是旧令牌的，输给带这一轮令牌的 verdict.txt（${r}）" $?
# 名字写成 result.txt：不认，记 INCONCLUSIVE，提示里点名这个文件、说清该叫什么；派验收的任务书头部写明文件名是 verdict、不带扩展名
# （负向核对：认名字像结论的文件当 verdict，记成 VERIFIED，红；提示不列像结论的文件，第一句红；头部那句拿掉，第三句红）
accn VERIFIED result.txt; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '像结论的文件没认出来' && has "$(cat "$T/o")" 'result.txt（第一行是 VERIFIED）' && has "$(cat "$T/o")" '结论文件名要叫 verdict（不带扩展名'; u=$?
grep -q '^结论文件名就是 verdict、不带扩展名（写成 verdict.txt、verdict.md 也认）' _tmp/factory/a1/out-enga/got.md; v=$?
[ "$p" = INCONCLUSIVE ] && [ "$u" = 0 ] && [ "$v" = 0 ]; ok "名字写成 result.txt：不认，记 INCONCLUSIVE，提示里点名它、说清该叫什么（${p}）；任务书头部写明文件名是 verdict、不带扩展名" $?
bash "$F" hold "$X" --done $'真机试登录 → 试过 → 做到\n真机再走一遍 → 试过 → 做到\n没走到的功能地图行：下单｜小程序入口 → 走过 → 做到' >/dev/null
bash "$F" hold "$X" 实机走一遍 >/dev/null; land; has "$(cat "$T/o")" 有条件没兑现; ok "答应过的条件没兑现不合" $?
bash "$F" hold "$X" --done '实机走一遍 → 走过了 → 做到' >/dev/null
# fac health 默认只报挂着的条件计数（一屏可读），--holds 逐条分行展开，全角标点不错乱（负向核对：默认铺开条件原文或 --holds 不展开都红）
bash "$F" hold "$X" 实机下单 >/dev/null; bash "$F" hold "$X" 再看一眼退款 >/dev/null
hd="$(bash "$F" health 2>/dev/null)"; hl="$(bash "$F" health --holds 2>/dev/null)"
has "$hd" '挂着的条件：1 个活跃分支共 2 条（fac health --holds 展开）' && ! has "$hd" 'factory-x：实机下单' && has "$hl" '  factory-x：实机下单' && has "$hl" '  factory-x：再看一眼退款' && ! printf '%s' "$hl" | grep -q $'\xef\xbf\xbd'
ok "fac health 默认报挂着的条件计数，--holds 逐条分行展开（全角标点不乱码）" $?
bash "$F" hold "$X" --done $'实机下单 → 做了 → 做到\n再看一眼退款 → 看了 → 做到' >/dev/null
# 条件按分支记：工作树、分支删了还能看、能挂、能退；旧记录（holds/<分支键>）认得到（负向核对：先删工作树和分支再操作，路径式写法会红）
mk hb hb; bash "$F" hold wt-hb 实机下单 >/dev/null; bash "$F" hold wt-hb 再看一眼退款 >/dev/null; bash "$F" hold wt-hb --release 装上新版看一眼 >/dev/null
git worktree remove --force _tmp/wt-hb; git branch -qD factory/hb
bash "$F" hold factory/hb > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" 实机下单 && has "$(cat "$T/o")" 装上新版看一眼; b=$?
bash "$F" hold factory/hb 补一条 >/dev/null; c=$?; grep -qx 补一条 _tmp/factory/holds/factory-hb; d=$?
bash "$F" hold factory/hb --done $'实机下单 → 做了 → 做到\n再看一眼退款 → 看了 → 做到\n补一条 → 做了 → 做到\n装上新版看一眼 → 看了 → 做到' >/dev/null; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ ! -e _tmp/factory/holds/factory-hb ] && [ ! -e _tmp/factory/holds/factory-hb.release ]; ok "条件按分支记：工作树和分支都删了，还能看、能挂、能逐条退" $?
rm -f _tmp/factory/holds/factory-old; echo 旧条件原话 > _tmp/factory/holds/factory-old
bash "$F" health --holds factory-old > "$T/o" 2>&1; has "$(cat "$T/o")" 'factory-old：旧条件原话'; a=$?
bash "$F" hold factory/old --done '旧条件原话 → 做了 → 做到' >/dev/null; b=$?; [ $a = 0 ] && [ $b = 0 ] && [ ! -e _tmp/factory/holds/factory-old ]; ok "旧记录（holds/分支键）读得到，自动认到分支上，能退" $?
# --done 逐条对照原话：漏一条、改一个字、没写做到/没做到、空格理由、没写去向都拒，记录不动（负向核对：每条坏输入都真跑，并 cmp 原记录）
mk hd hd; bash "$F" hold wt-hd 条件甲 >/dev/null; bash "$F" hold wt-hd 条件乙 >/dev/null; cp _tmp/factory/holds/factory-hd "$T/hd.bak"
badf=""
bash "$F" hold factory/hd --done '条件甲 → 做了 → 做到' > "$T/o" 2>&1 && badf+="漏一条也过 "; has "$(cat "$T/o")" 漏了 && has "$(cat "$T/o")" 条件乙 || badf+="漏了没说清 "
bash "$F" hold factory/hd --done $'条件甲 → 做了 → 做到\n条件已 → 做了 → 做到' > "$T/o" 2>&1 && badf+="改字也过 "; has "$(cat "$T/o")" 原话对不上 || badf+="改字没说清 "
bash "$F" hold factory/hd --done $'条件甲 → 做了 → 完成了\n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="没写做到也过 "; has "$(cat "$T/o")" 没写“做到” || badf+="没写做到没说清 "
bash "$F" hold factory/hd --done $'条件甲 →    → 做到\n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="空格理由也过 "; has "$(cat "$T/o")" 只写空格不算写了 || badf+="空格没说清 "
bash "$F" hold factory/hd --done '   ' > "$T/o" 2>&1 && badf+="全空格也过 "; has "$(cat "$T/o")" 只写空格不算写了 || badf+="全空格没说清 "
bash "$F" hold factory/hd --done $'条件甲 → 没做 → 没做到   \n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="没去向也过 "; has "$(cat "$T/o")" 去向 || badf+="去向没说清 "
for st in 没完全做到 未做到 部分做到 差不多; do
  bash "$F" hold factory/hd --done $'条件甲 → 做了 → '"$st"$'\n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="$st 也过 "
  has "$(cat "$T/o")" '只认“做到”' || badf+="$st 没说清 "
done
cmp -s "$T/hd.bak" _tmp/factory/holds/factory-hd || badf+="坏输入改了记录 "
[ -z "$badf" ]; ok "--done 逐条核：漏一条、改一个字、没写做到/没做到、空格理由、没写去向、状态不是两种写法都拒且记录不动 $badf" $?
# 没做到写了去向（挂到发版前）才收，真转进发版前条件
bash "$F" hold factory/hd --done $'条件甲 → 没做 → 没做到（挂到发版前）\n条件乙 → 做了 → 做到' > "$T/o" 2>&1; a=$?
grep -qx 条件甲 _tmp/factory/holds/factory-hd.release; b=$?; [ $a = 0 ] && [ $b = 0 ] && [ ! -e _tmp/factory/holds/factory-hd ]; ok "没做到写了去向（挂到发版前）：收下并转进发版前条件" $?
bash "$F" hold factory/hd --done '条件甲 → 做了 → 做到' >/dev/null; [ ! -e _tmp/factory/holds/factory-hd.release ]; ok "转进发版前的那条也能用 --done 退掉" $?
# 原话里带 →：按最后两个 → 切，原话照得上（负向核对：按全部 → 切，原话就多了后半截，红）
mk hw hw; bash "$F" hold wt-hw '机器 A → 机器 B 通' >/dev/null
bash "$F" hold factory/hw --done '机器 A → 机器 B 通 → 试过 → 做到' > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ ! -e _tmp/factory/holds/factory-hw ]; ok "原话里带 → 的条件能兑现（按最后两个 → 切）" $?
# 原话里的制表符换成空格再存（负向核对：不换，存进去带制表符，红）
mk ht ht; bash "$F" hold wt-ht $'原话\t带制表符' >/dev/null
grep -qx '原话 带制表符' _tmp/factory/holds/factory-ht; a=$?
bash "$F" hold factory/ht --done '原话 带制表符 → 做了 → 做到' >/dev/null; b=$?
printf '老记录\t带制表符\n' > _tmp/factory/holds/factory-ht; bash "$F" hold factory/ht --done '老记录 带制表符 → 做了 → 做到' >/dev/null 2>&1; c=$?   # 老版本存下的带制表符，也退得掉
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ ! -e _tmp/factory/holds/factory-ht ]; ok "原话里的制表符换成空格再存，老版本存下的也能兑现" $?
# 并发 --done 同一份发版清单（不同分支各一行）：加锁排队写，6 条都兑现，不丢更新（负向核对：去掉锁，后写的盖掉先写的，红）
: > _tmp/factory/release-v9.tsv
for x in 甲 乙 丙 丁 戊 己; do printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "factory/c$x" 7 "并发条件$x" 欠着 >> _tmp/factory/release-v9.tsv; done
pids=""
for x in 甲 乙 丙 丁 戊 己; do bash "$F" hold "factory/c$x" --done "并发条件$x → 做了$x → 做到" > "$T/cc-$x" 2>&1 & pids="$pids $!"; done
allrc=0; for pid in $pids; do wait "$pid" || allrc=1; done
[ $allrc = 0 ] && [ "$(LC_ALL=C awk -F'\t' '$5=="已兑现"' _tmp/factory/release-v9.tsv | wc -l | tr -d ' ')" = 6 ] && [ "$(grep -l 已解除 "$T"/cc-* | wc -l | tr -d ' ')" = 6 ]; ok "并发 --done 同一份清单：加锁排队，6 条都兑现、都报已解除，不丢更新" $?
rm -f _tmp/factory/release-v9.tsv
# 同时挂同一条：加锁去重，只留一行（负向核对：去掉锁，grep 后 append 可能重复，红）
mk hz hz; pids=""
for i in 1 2 3 4 5 6 7 8; do bash "$F" hold wt-hz 同一条 > "$T/hzout$i" 2>&1 & pids="$pids $!"; done
allrc=0; for pid in $pids; do wait "$pid" || allrc=1; done
[ $allrc = 0 ] && [ "$(wc -l < _tmp/factory/holds/factory-hz | tr -d ' ')" = 1 ] && grep -qx 同一条 _tmp/factory/holds/factory-hz; a=$?
[ $allrc = 0 ] && [ $a = 0 ]; ok "并发挂同一条条件：加锁去重，只留一行" $?
# “没做到 挂到发版前”说“转去发版前”，日志照实记；已经是发版前条件时仍欠着，不报已解除、不记条件已兑现（负向核对：照旧说挂到发版前/已解除/条件已兑现，红）
mk hdef hdef; bash "$F" hold wt-hdef 没做到的甲 >/dev/null
bash "$F" hold factory/hdef --done '没做到的甲 → 试了 → 没做到 挂到发版前' > "$T/o" 2>&1; a=$?
grep -qx 没做到的甲 _tmp/factory/holds/factory-hdef.release; b=$?
has "$(cat "$T/o")" 转去发版前 && ! has "$(cat "$T/o")" 挂到发版前 && ! has "$(cat "$T/o")" 已解除 && grep -q $'\t条件转去发版前\t.*没做到的甲' _tmp/factory/bypass.tsv && ! grep -q $'\t条件已兑现\t.*没做到的甲' _tmp/factory/bypass.tsv; c=$?
bash "$F" hold factory/hdef --done '没做到的甲 → 又试了 → 没做到 挂到发版前' > "$T/o" 2>&1; d=$?
grep -qx 没做到的甲 _tmp/factory/holds/factory-hdef.release; e=$?
has "$(cat "$T/o")" 转去发版前 && ! has "$(cat "$T/o")" 已解除 && ! has "$(cat "$T/o")" 挂到发版前 && grep -q $'\t条件转去发版前\t.*又试了' _tmp/factory/bypass.tsv && ! grep -q $'\t条件已兑现\t.*又试了' _tmp/factory/bypass.tsv; f=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ]; ok "“没做到 挂到发版前”说“转去发版前”，日志照实写；已经是发版前条件时仍欠着、不报已解除" $?
rm -f _tmp/factory/holds/factory-hdef.release
for x in hd hw ht hz hdef; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; rm -f _tmp/factory/holds/factory-hz; true
# #76 fac stop：本机活的整棵进程树停掉、租约安全释放、stopped_by_user 落盘（含原因和时间戳，非 envfail）；未找到提示且幂等退 0；非法活名拒绝
mkdir -p _tmp/factory/stoptest
printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/stoptest/brief.md
FAKE_SLEEP=30 bash "$F" run engb stoptest "$X" 60 调研 > "$T/stop-run.out" 2>&1 &
stop_rp=$!
stop_rf=""; stop_lf=""
i=0; while [ "$i" -lt 100 ]; do
  stop_rf="$(ls -d _tmp/factory/running/stoptest-* 2>/dev/null | head -1)"
  stop_lf="$(ls "$HOME/.config/factory/leases"/*__stoptest-engb 2>/dev/null | head -1)"
  # 等运行登记和租约都落盘（fac run 先写 running 再选场所登记租约）
  [ -n "$stop_rf" ] && [ -n "$stop_lf" ] && break
  i=$((i + 1)); sleep 0.1; done
stop_tok="$(cut -f7 "$stop_rf" 2>/dev/null)"
stop_pid="$(cut -f1 "$stop_rf" 2>/dev/null)"
[ -n "$stop_lf" ] && [ -f "$stop_lf" ] && [ -n "$stop_tok" ]
stop_ready=$?
stop_out="$(bash "$F" stop stoptest --reason '用户要求停掉' 2>&1)"; stop_rc=$?
has "$stop_out" '停了本机活：stoptest' && has "$stop_out" '已写标记'
stop_say=$?
[ ! -e "$stop_lf" ] && [ ! -e "$stop_rf" ]
stop_clean=$?
token_gone "$stop_tok"; stop_gone=$?
wait "$stop_rp" 2>/dev/null || :
mkf="_tmp/factory/stoptest/out-engb/stopped_by_user"
grep -q '用户要求停掉' "$mkf" 2>/dev/null && grep -q '时间：' "$mkf" 2>/dev/null && grep -Eq '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T' "$mkf" 2>/dev/null && grep -q '非 envfail' "$mkf" 2>/dev/null && [ ! -e _tmp/factory/stoptest/out-engb/envfail ]
stop_mark=$?
stop_out2="$(bash "$F" stop stoptest 2>&1)"; stop_rc2=$?
has "$stop_out2" '没有在跑的活：stoptest'
stop_again=$?
stop_bad="$(bash "$F" stop '../坏' 2>&1)"; stop_badrc=$?
stop_bad2="$(bash "$F" stop 'a b' 2>&1)"; stop_bad2rc=$?
has "$stop_bad" '活名不对' && has "$stop_bad2" '活名不对'
stop_badsay=$?
[ "$stop_ready" = 0 ] && [ "$stop_rc" = 0 ] && [ "$stop_say" = 0 ] && [ "$stop_clean" = 0 ] && [ "$stop_gone" = 0 ] && [ "$stop_mark" = 0 ] && [ "$stop_rc2" = 0 ] && [ "$stop_again" = 0 ] && [ "$stop_badrc" = 2 ] && [ "$stop_bad2rc" = 2 ] && [ "$stop_badsay" = 0 ]
ok "#76 fac stop：本机停整棵进程树（令牌进程清干净）、租约和 running 登记释放、stopped_by_user 写原因+时间戳且非 envfail；没在跑时提示退 0（幂等）；非法活名退 2（准备=${stop_ready} 停=${stop_rc}/${stop_say} 清=${stop_clean}/${stop_gone} 标记=${stop_mark} 幂等=${stop_rc2}/${stop_again} 非法=${stop_badrc}/${stop_bad2rc}/${stop_badsay}）$stop_out" $?
# 停止失败/测试中途异常时别留本机进程
kill "$stop_rp" 2>/dev/null || :; wait "$stop_rp" 2>/dev/null || :; true

# stash_old 归档上一轮主动停活标记：新一轮写 out-* 前把 stopped_by_user 挪进 old/，新目录不残留标记
mkdir -p _tmp/factory/stashjob/out-engb
printf '旧轮主动停活\n' > _tmp/factory/stashjob/out-engb/stopped_by_user
printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/stashjob/brief.md
FAKE_SLEEP=0 bash "$F" run engb stashjob "$X" 60 调研 > "$T/stashrun.out" 2>&1; st_rc=$?
st_old="$(ls -d _tmp/factory/stashjob/out-engb/old/*/stopped_by_user 2>/dev/null | head -1)"
[ "$st_rc" = 0 ] && [ -n "$st_old" ] && grep -q '旧轮主动停活' "$st_old" && [ ! -e _tmp/factory/stashjob/out-engb/stopped_by_user ] && [ ! -e _tmp/factory/stashjob/out-engb/envfail ]
ok "stash_old 归档 stopped_by_user 到旧轮 old/ 目录，新一轮 out-* 不残留主动停活标记（rc=${st_rc} old=${st_old:-无}）" $?
rm -rf _tmp/factory/stashjob

# 远程停活失败：destroy stop 非 0 或拉回核对失败都必须保留 lease、running 登记与远程目录，非 0 退出并给恢复提示
rsb="$T/stopremote"; rm -rf "$rsb"; mkdir -p "$rsb/home" "$rsb/bin"
rsjob() { printf '%s\t%s\t审查\t%s\t%s\t%s\t%s\t\n' 999999999 "$1" "$X" "$2" "$(date +%s)" "tok-$1" > "$3"; }
rslease() { python3 - "$H" "$1" "$2" "$3" <<'PYRS'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import placing
job, wt, out = sys.argv[2], sys.argv[3], sys.argv[4]
root = os.getcwd()
row = {"kind": "worker", "cpu": 0.5, "mem": 1, "pid": 999999999, "proc_start": "", "ts": time.time(),
       "remote_pid": "", "job": job, "engine": "zcode", "role": "审查", "project": os.path.basename(root),
       "root": root, "wt": wt, "tmo": "60", "place": "fh", "place_type": "host", "conn": "fh",
       "group": "", "out": out}
os.makedirs(out, exist_ok=True)
with placing.lease_lock():
    path = placing.write_lease(row)
print(path)
PYRS
}
for rsjobname in rstopfail rstoppull; do
  mkdir -p "$rsb/home/fac/work/$rsjobname" "$rsb/home/fac/out/$rsjobname" _tmp/factory/running
  printf 'remote keep\n' > "$rsb/home/fac/work/$rsjobname/keep.txt"
  rsout="$PWD/_tmp/factory/$rsjobname/out-zcode"
  printf '%s\t%s\t审查\t%s\t%s\t%s\t%s\t\n' 999999999 "$rsjobname" "$X" "$rsout" "$(date +%s)" "tok-$rsjobname" > "_tmp/factory/running/$rsjobname-zcode"
done
rlf="$(rslease rstopfail "$X" "$PWD/_tmp/factory/rstopfail/out-zcode")"; rlf_rc=$?
rout="$(PATH="$T/bin:$PATH" DRIVER_REMOTE_HOME="$rsb/home" bash "$F" stop rstopfail --reason '停远程失败夹具' 2>&1)"; rrc=$?
[ "$rlf_rc" = 0 ] && [ -n "$rlf" ] && [ -e "$rlf" ] && [ "$rrc" != 0 ] && has "$rout" '停远程进程树失败' && has "$rout" '占用、运行登记和远程目录都已保留' && has "$rout" '重连后重跑 fac stop rstopfail' && grep -q '停远程进程树失败' "$rlf" && [ -e _tmp/factory/running/rstopfail-zcode ] && [ -d "$rsb/home/fac/work/rstopfail" ] && [ -d "$rsb/home/fac/out/rstopfail" ] && [ ! -e _tmp/factory/rstopfail/out-zcode/stopped_by_user ] && [ ! -e _tmp/factory/rstopfail/out-zcode/envfail ]
ok "远程 stop 失败（destroy stop 非 0）：保留 lease（已标保留）、running 登记与远程目录，非 0 退出并给恢复提示（rc=${rrc}） $rout" $?
cat > "$rsb/bin/ssh" <<'ESSH'
#!/bin/sh
case " $* " in *" -G "*) printf 'controlpath none\n'; exit 0;; esac
exit 0
ESSH
printf '#!/bin/sh\nexit 1\n' > "$rsb/bin/rsync"; chmod +x "$rsb/bin/ssh" "$rsb/bin/rsync"
rlf2="$(rslease rstoppull "$X" "$PWD/_tmp/factory/rstoppull/out-zcode")"; rlf2_rc=$?
rout2="$(PATH="$rsb/bin:$T/bin:$PATH" DRIVER_REMOTE_HOME="$rsb/home" bash "$F" stop rstoppull --reason '拉回失败夹具' 2>&1)"; rrc2=$?
[ "$rlf2_rc" = 0 ] && [ -n "$rlf2" ] && [ -e "$rlf2" ] && [ "$rrc2" != 0 ] && has "$rout2" '拉回核对失败' && has "$rout2" '占用、运行登记和远程目录都已保留' && has "$rout2" '重连后重跑 fac stop rstoppull' && grep -q '拉回核对失败' "$rlf2" && [ -e _tmp/factory/running/rstoppull-zcode ] && [ -d "$rsb/home/fac/work/rstoppull" ] && [ -d "$rsb/home/fac/out/rstoppull" ] && [ ! -e _tmp/factory/rstoppull/out-zcode/stopped_by_user ] && [ ! -e _tmp/factory/rstoppull/out-zcode/envfail ]
ok "远程 stop 后拉回核对失败：保留 lease（已标保留）、running 登记与远程目录，非 0 退出并给恢复提示（rc=${rrc2}） $rout2" $?
# 恢复提示优先取“拉回失败：/重派保护：/错误”摘要行，附带的恢复命令整行完整输出不截断（负向核对：退回取末行末尾 300 字符，摘要行和整条恢复命令都丢）
rw2="$(printf '%s\n' "$rout2" | grep '^提醒：' | tail -1)"
rec2="$(printf '%s\n' "$rout2" | grep 'env FAC_PLACE_CONN=fh .*remote\.sh pull' | tail -1)"
[ -n "$rw2" ] && [ -n "$rec2" ] && has "$rw2" '拉回失败：' && has "$rw2" 'FAC_PLACE_CONN=fh' && has "$rw2" 'FAC_JOB=rstoppull' && has "$rw2" 'FAC_RECOVER=1' && has "$rw2" 'remote.sh pull'
ok "远程 stop 失败提示取“拉回失败：”摘要行并完整带上恢复命令不截断" $?
shout="$(bash "$F" stop --help 2>&1)"; shrc=$?
[ "$shrc" = 0 ] && has "$shout" '写入 `stopped_by_user` 标记供调度泵识别，不写 `envfail`'
ok "fac stop --help 主动停说明写明写入 stopped_by_user 标记供调度泵识别、不写 envfail" $?

# #123 界面改动判定：纯 .ts/.js/.mjs/.cjs 排掉明显非 UI 的（测试、类型声明、lib/ipc/server 等目录）；UI 目录、site/js 和 .tsx/.jsx/.css/.html 照旧严格算
ug="$T/ug"; git init -q "$ug"; git -C "$ug" config user.name t; git -C "$ug" config user.email t@example.invalid
echo base > "$ug/base"; git -C "$ug" add -A; git -C "$ug" commit -qm base
sed -n '/^uigate_changed() {/,/return 1; }/p' "$H/scripts/fac" > "$T/ugfn.sh"; printf '\nuigate_changed "$1" HEAD~1..HEAD\n' >> "$T/ugfn.sh"
ugone() { local p="$1" want="$2"; mkdir -p "$ug/$(dirname "$p")"; echo x >> "$ug/$p"; git -C "$ug" add -A; git -C "$ug" commit -qm "add $p"
  bash "$T/ugfn.sh" "$ug"; [ "$?" = "$want" ]; }
ugbad=""
for p in desktop/src/lib/factoryNative.ts foo.test.ts desktop/src/lib/foo.spec.js desktop/src/types/api.d.ts server/api.ts desktop/src/ipc/bridge.js desktop/src/utils/fmt.mjs desktop/src/server/store.cjs desktop/src/conn/generated/dto.ts src/conn/client.ts; do
  ugone "$p" 1 || ugbad="$ugbad 误判UI:$p"
done
for p in desktop/src/views/App.tsx site/js/app.js a.css site/index.html desktop/src/components/Panel.ts desktop/src/ui/state.ts desktop/src/lib/widget.tsx desktop/src/pages/home.js src/generated/Panel.tsx; do
  ugone "$p" 0 || ugbad="$ugbad 漏判UI:$p"
done
[ -z "$ugbad" ]; ok "#123 uigate_changed：仅改非 UI 的 .ts/.js/.mjs/.cjs（测试/声明/lib/ipc/server/generated/conn 等）不误判界面改动；改 .tsx/.jsx/.css/.html、site/js、views/ui/pages/components、generated 里的 .tsx 照旧判界面改动 $ugbad" $?
# #123 验收任务书写“需要：无界面”：改动虽碰到界面文件也不因缺 manifest.json 被 ui/gate.py verify 误拦；写“需要：界面验收”的照旧严格拦下
cp _tmp/factory/accepts.tsv "$T/acc123.bak" 2>/dev/null || :; acc123_had=0; [ -f "$T/acc123.bak" ] && acc123_had=1
mk uix uix; mkdir -p _tmp/wt-uix/desktop/src/views; echo App > _tmp/wt-uix/desktop/src/views/App.tsx; git -C _tmp/wt-uix add -A; git -C _tmp/wt-uix commit -qm 'UI 改动'
mkdir -p _tmp/factory/ui1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ui1/brief.md
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept ui1 enga _tmp/wt-uix 60 > "$T/uio1" 2>&1; a=$?
[ "$a" = 0 ] && [ "$(cut -f6 _tmp/factory/ui1/accept.tsv 2>/dev/null)" = VERIFIED ] && has "$(cat "$T/uio1")" '== 验收 ui1：VERIFIED' && ! has "$(cat "$T/uio1")" '界面硬闸 verify 没过'; b=$?
mkdir -p _tmp/factory/ui2; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：界面验收\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ui2/brief.md
FAC_UI_DESIGN=on FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept ui2 enga _tmp/wt-uix 60 > "$T/uio2" 2>&1; c=$?
[ "$(cut -f6 _tmp/factory/ui2/accept.tsv 2>/dev/null)" = INCONCLUSIVE ] && has "$(cat "$T/uio2")" '界面硬闸 verify 没过' && [ "$c" = 1 ]; d=$?
# 全角空格正例：行首 U+3000 的合法“需要：无界面”按 placing.ui_need 的精确词判为无界面，同样跳过 verify（负向核对：退回 grep 只认 ASCII 空白，这条被 verify 拦成 INCONCLUSIVE，红）
mkdir -p _tmp/factory/ui3; python3 -c 'import sys; sys.stdout.write("# 验收\n资源：cpu=0.1 mem=0.1。\n\u3000需要：无界面\n## 照样要能用的\n没有收紧\n")' > _tmp/factory/ui3/brief.md
python3 -c 'import sys; b=open(sys.argv[1],"rb").read(); sys.exit(0 if b"\xe3\x80\x80" in b and b"\\u3000" not in b else 1)' _tmp/factory/ui3/brief.md; g3=$?
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept ui3 enga _tmp/wt-uix 60 > "$T/uio3" 2>&1; e=$?
[ "$e" = 0 ] && [ "$(cut -f6 _tmp/factory/ui3/accept.tsv 2>/dev/null)" = VERIFIED ] && has "$(cat "$T/uio3")" '== 验收 ui3：VERIFIED' && ! has "$(cat "$T/uio3")" '界面硬闸 verify 没过' && [ "$g3" = 0 ]; f=$?
# 精确词反例：FAC_UI=yes 下写“需要：无界面验收”不是精确词“无界面”，uibrief_no_ui 不误判；
# 端到端写“需要：界面验收。不是无界面验收”时照常走 ui/gate.py verify（缺 manifest.json → INCONCLUSIVE）
# （负向核对：退回 grep 子串，两条都把“无界面”误当无界面，一条 uibrief_no_ui 判成 0，一条 VERIFIED，红）
printf 'FAC_UI=yes\n' > .factory/config
mkdir -p _tmp/factory/ui4; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面验收\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ui4/brief.md
sed -n '/^uibrief_no_ui() {/,/^uigate_off()/p' "$H/scripts/fac" | sed '$d' > "$T/uifn.sh"
( FD="$PWD/_tmp/factory"; ROOT="$PWD"; HERE="$H/scripts"; . "$T/uifn.sh"; FAC_UI=yes uibrief_no_ui ui4 ); g=$?
mkdir -p _tmp/factory/ui5; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：界面验收。不是无界面验收\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ui5/brief.md
FAC_UI=yes FAC_UI_DESIGN=on FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept ui5 enga _tmp/wt-uix 60 > "$T/uio5" 2>&1; h=$?
rm -f .factory/config
[ "$(cut -f6 _tmp/factory/ui5/accept.tsv 2>/dev/null)" = INCONCLUSIVE ] && has "$(cat "$T/uio5")" '界面硬闸 verify 没过' && [ "$h" = 1 ]; i=$?
git worktree remove --force _tmp/wt-uix 2>/dev/null; git branch -qD factory/uix 2>/dev/null
rm -rf _tmp/factory/ui1 _tmp/factory/ui2 _tmp/factory/ui3 _tmp/factory/ui4 _tmp/factory/ui5
if [ "$acc123_had" = 1 ]; then cp "$T/acc123.bak" _tmp/factory/accepts.tsv; else rm -f _tmp/factory/accepts.tsv; fi
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 1 ] && [ "$d" = 0 ] && [ "$e" = 0 ] && [ "$f" = 0 ] && [ "$g" != 0 ] && [ "$h" = 1 ] && [ "$i" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--#123 accept ui1=$a/$b ui2=$c/$d ui3=$e/$f ui4_no_ui_rc=$g ui5=$h/$i--"; cat "$T/uio1" "$T/uio2" "$T/uio3" "$T/uio5" 2>/dev/null; }
ok "#123 fac accept 尊重任务书“需要：无界面”：碰到界面文件也不跑 ui/gate.py verify 误拦（仍判 VERIFIED）；“需要：界面验收”照旧严格因缺 manifest.json 判 INCONCLUSIVE；全角空格开头的“需要：无界面”同样判无界面；FAC_UI=yes 下“需要：无界面验收”等非精确词不误判、照常走 verify（${a}${b}${c}${d}${e}${f}${g}${h}${i}）" $r

# 返工 F2/F3/F5：老界面仓验收非严格路径、ui.tsv/ui-host.json 按严格拦、迁移提示只说真话；fac start 提示同看三件
cp _tmp/factory/accepts.tsv "$T/acc_uio.bak" 2>/dev/null || :; acc_uio_had=0; [ -f "$T/acc_uio.bak" ] && acc_uio_had=1
rm -rf .factory/design .factory/ui.tsv .factory/ui-host.json
uio_mk() { local n="$1"; mk "uio$n" "uio$n" >/dev/null 2>&1; mkdir -p "_tmp/wt-uio$n/desktop/src/views"; echo App > "_tmp/wt-uio$n/desktop/src/views/App.tsx"; git -C "_tmp/wt-uio$n" add -A; git -C "_tmp/wt-uio$n" commit -qm "UI 改动 $n"; }
uio_brief() { mkdir -p "_tmp/factory/uio$1"; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：界面验收\n## 照样要能用的\n没有收紧\n' > "_tmp/factory/uio$1/brief.md"; }
uio_mk 1; uio_brief 1
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept uio1 enga _tmp/wt-uio1 60 > "$T/uio_old" 2>&1; uio_a=$?
[ "$uio_a" = 0 ] && [ "$(cut -f6 _tmp/factory/uio1/accept.tsv 2>/dev/null)" = VERIFIED ] && has "$(cat "$T/uio_old")" '迁移提示：老界面仓未接入' && has "$(cat "$T/uio_old")" '界面硬闸已降级放行' && has "$(cat "$T/uio_old")" '接入 .factory/design/ 启用严格闸' && has "$(cat "$T/uio_old")" '设 FAC_UI_DESIGN=off 明确关闭' && ! has "$(cat "$T/uio_old")" '可恢复严格闸' && ! has "$(cat "$T/uio_old")" '界面硬闸 verify 没过'; uio_b=$?
uio_mk 2; uio_brief 2; : > .factory/ui.tsv
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept uio2 enga _tmp/wt-uio2 60 > "$T/uio_tsv" 2>&1; uio_c=$?
[ "$uio_c" = 1 ] && [ "$(cut -f6 _tmp/factory/uio2/accept.tsv 2>/dev/null)" = INCONCLUSIVE ] && has "$(cat "$T/uio_tsv")" '界面硬闸 verify 没过' && ! has "$(cat "$T/uio_tsv")" '迁移提示'; uio_d=$?
rm -f .factory/ui.tsv
uio_mk 3; uio_brief 3; : > .factory/ui-host.json
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept uio3 enga _tmp/wt-uio3 60 > "$T/uio_host" 2>&1; uio_e=$?
[ "$uio_e" = 1 ] && [ "$(cut -f6 _tmp/factory/uio3/accept.tsv 2>/dev/null)" = INCONCLUSIVE ] && has "$(cat "$T/uio_host")" '界面硬闸 verify 没过' && ! has "$(cat "$T/uio_host")" '迁移提示'; uio_f=$?
rm -f .factory/ui-host.json
uio_mk 4; uio_brief 4
FAC_AUTHOR=engb FAKE_VERDICT=NOT_VERIFIED bash "$F" accept uio4 enga _tmp/wt-uio4 60 > "$T/uio_nv" 2>&1; uio_g=$?
[ "$uio_g" = 1 ] && [ "$(cut -f6 _tmp/factory/uio4/accept.tsv 2>/dev/null)" = NOT_VERIFIED ] && ! has "$(cat "$T/uio_nv")" '界面硬闸已降级放行' && ! has "$(cat "$T/uio_nv")" '迁移提示'; uio_h=$?
uio_mk 5; uio_brief 5
printf '{"schema":1,"tier":"L2","maps":[],"assertions":[{"cli_exec":"x"}]}' > _tmp/factory/uio5/must-walk.json
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept uio5 enga _tmp/wt-uio5 60 > "$T/uio_mw" 2>&1; uio_i=$?
[ "$uio_i" = 1 ] && [ "$(cut -f6 _tmp/factory/uio5/accept.tsv 2>/dev/null)" = INCONCLUSIVE ] && has "$(cat "$T/uio_mw")" '必走清单机核没过' && ! has "$(cat "$T/uio_mw")" '界面硬闸已降级放行' && ! has "$(cat "$T/uio_mw")" '迁移提示'; uio_j=$?
uio_mk 6; uio_brief 6
FAC_UI=no FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept uio6 enga _tmp/wt-uio6 60 > "$T/uio_noui" 2>&1; uio_k=$?
[ "$uio_k" = 0 ] && [ "$(cut -f6 _tmp/factory/uio6/accept.tsv 2>/dev/null)" = VERIFIED ] && ! has "$(cat "$T/uio_noui")" '迁移提示'; uio_l=$?
for uio_n in 1 2 3 4 5 6; do git worktree remove --force "_tmp/wt-uio$uio_n" 2>/dev/null; git branch -qD "factory/uio$uio_n" 2>/dev/null; rm -rf "_tmp/factory/uio$uio_n"; done
if [ "$acc_uio_had" = 1 ]; then cp "$T/acc_uio.bak" _tmp/factory/accepts.tsv; else rm -f _tmp/factory/accepts.tsv; fi
[ "$uio_a$uio_b$uio_c$uio_d$uio_e$uio_f$uio_g$uio_h$uio_i$uio_j$uio_k$uio_l" = 001010101000 ]; uio_r=$?
[ "$uio_r" = 0 ] || { echo "--返工 accept 迁移/严格/文案 $uio_a$uio_b$uio_c$uio_d$uio_e$uio_f$uio_g$uio_h$uio_i$uio_j$uio_k$uio_l--"; cat "$T/uio_old" "$T/uio_tsv" "$T/uio_host" "$T/uio_nv" "$T/uio_mw" "$T/uio_noui" 2>/dev/null; }
ok "返工 F2/F3：老界面仓（无 design/ui.tsv/ui-host.json）验收保留 VERIFIED 并打迁移提示（新文案：界面硬闸已降级放行/启用严格闸/明确关闭）；只有 ui.tsv 或 ui-host.json 按严格闸判 INCONCLUSIVE；非 VERIFIED 或必走清单降级时不打迁移提示；FAC_UI=no 时也不打迁移提示" $uio_r
# 返工 F2/F5：fac start 迁移提示与 uigate_accept_strict 同看三件（design/ui.tsv/ui-host.json），任一存在就不提示
SH="$T/sthint"; rm -rf "$SH"; mkdir -p "$SH/site/js" "$SH/.factory"; echo x > "$SH/site/js/app.js"
sh_out() { env -u FAC_UI -u FAC_UI_DESIGN python3 "$H/scripts/start.py" --root "$SH" --help 2>&1; }
o1="$(sh_out)"; s1=$?; has "$o1" '迁移提示：老界面仓未接入' && [ "$s1" = 0 ]; sh_a=$?
: > "$SH/.factory/ui.tsv"; o2="$(sh_out)"; ! has "$o2" '迁移提示'; sh_b=$?
rm -f "$SH/.factory/ui.tsv"; : > "$SH/.factory/ui-host.json"; o3="$(sh_out)"; ! has "$o3" '迁移提示'; sh_c=$?
rm -f "$SH/.factory/ui-host.json"; mkdir -p "$SH/.factory/design"; o4="$(sh_out)"; ! has "$o4" '迁移提示'; sh_d=$?
rmdir "$SH/.factory/design"; o5="$(env -u FAC_UI FAC_UI_DESIGN=on python3 "$H/scripts/start.py" --root "$SH" --help 2>&1)"; ! has "$o5" '迁移提示'; sh_e=$?
rm -rf "$SH"
[ "$sh_a$sh_b$sh_c$sh_d$sh_e" = 00000 ]; sh_r=$?
[ "$sh_r" = 0 ] || { echo "--返工 start 迁移提示 $sh_a$sh_b$sh_c$sh_d$sh_e--"; printf '%s\n' "$o1" "$o2" "$o3" "$o4" "$o5"; }
ok "返工 F2：fac start 迁移提示只在老界面仓三件（.factory/design、.factory/ui.tsv、.factory/ui-host.json）都没有且未配 FAC_UI_DESIGN 时出现；只有 ui.tsv 或 ui-host.json 也不提示" $sh_r
# 返工 F1/F2：老界面仓 fac start --json 与 --status --json stdout 必须是合法纯 JSON（迁移提示写 stderr），FAC_UI=no 时两处都不输出迁移提示
SHJ="$T/stjson"; rm -rf "$SHJ"; mkdir -p "$SHJ/site/js"; echo x > "$SHJ/site/js/app.js"
env -u FAC_UI -u FAC_UI_DESIGN python3 "$H/scripts/start.py" --root "$SHJ" --json > "$T/sj1.out" 2> "$T/sj1.err"; sj_r1=$?
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$T/sj1.out" 2>/dev/null; sj_p1=$?
[ "$sj_p1" = 0 ] && has "$(cat "$T/sj1.err")" '迁移提示：老界面仓未接入' && has "$(cat "$T/sj1.err")" '界面硬闸已降级放行' && ! has "$(cat "$T/sj1.out")" '迁移提示'; sj_a=$?
env -u FAC_UI -u FAC_UI_DESIGN python3 "$H/scripts/start.py" --root "$SHJ" --status --json > "$T/sj2.out" 2> "$T/sj2.err"; sj_r2=$?
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$T/sj2.out" 2>/dev/null; sj_p2=$?
[ "$sj_p2" = 0 ] && [ "$sj_r2" = 0 ] && has "$(cat "$T/sj2.err")" '迁移提示：老界面仓未接入' && has "$(cat "$T/sj2.err")" '界面硬闸已降级放行' && ! has "$(cat "$T/sj2.out")" '迁移提示'; sj_b=$?
env -u FAC_UI_DESIGN FAC_UI=no python3 "$H/scripts/start.py" --root "$SHJ" --json > "$T/sj3.out" 2> "$T/sj3.err"; sj_r3=$?
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$T/sj3.out" 2>/dev/null; sj_p3=$?
[ "$sj_p3" = 0 ] && ! has "$(cat "$T/sj3.err")" '迁移提示' && ! has "$(cat "$T/sj3.out")" '迁移提示'; sj_c=$?
env -u FAC_UI_DESIGN FAC_UI=no python3 "$H/scripts/start.py" --root "$SHJ" --status --json > "$T/sj4.out" 2> "$T/sj4.err"; sj_r4=$?
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$T/sj4.out" 2>/dev/null; sj_p4=$?
[ "$sj_p4" = 0 ] && [ "$sj_r4" = 0 ] && ! has "$(cat "$T/sj4.err")" '迁移提示' && ! has "$(cat "$T/sj4.out")" '迁移提示'; sj_d=$?
rm -rf "$SHJ"
[ "$sj_a$sj_b$sj_c$sj_d" = 0000 ]; sj_r=$?
[ "$sj_r" = 0 ] || { echo "--返工 start json $sj_a$sj_b$sj_c$sj_d rc=$sj_r1/$sj_r2/$sj_r3/$sj_r4--"; head -5 "$T"/sj1.out "$T"/sj1.err "$T"/sj2.out "$T"/sj2.err "$T"/sj3.out "$T"/sj3.err "$T"/sj4.out "$T"/sj4.err 2>/dev/null; }
ok "返工 F1/F2：老界面仓 fac start --json 与 fac start --status --json stdout 是合法纯 JSON（json.loads 通过，迁移提示只写 stderr）；FAC_UI=no 时两处都不输出迁移提示" $sj_r

# wtpath "." 与 "./" 回到仓库根（不再错拼成 _tmp/.）：临时仓里在主检出根目录对 "." 做验收并 fac receipt . <活名>，R_CTX 非空且能签收；
# wt-foo、_tmp/wt-foo、/abs 仍按原样解析（负向核对：wtpath 不认 "."，R_CTX 为空、receipt 签不了，红）
DR="$T/dotrepo"; git init -q --bare "$T/dot.git"; git clone -q "$T/dot.git" "$DR" 2>/dev/null
(
  cd "$DR" || exit 1
  echo base > a; echo _tmp/ > .gitignore
  mkdir -p .agents/skills/verify-x/features
  printf -- '---\nname: verify-x\ndescription: 验收 x\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-x/SKILL.md
  printf '# 功能地图\n- [下单](order.md)\n' > .agents/skills/verify-x/features/README.md
  printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-x/features/order.md
  git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
  git checkout -q -b feature-dot; printf 'x = 1\n' > code.py; git add code.py; git commit -qm '改代码'; git push -q origin feature-dot; git fetch -q origin
  mkdir -p _tmp/factory/dotj
  printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/dotj/brief.md
  FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept dotj enga . 60 > "$T/dotacc" 2>&1
  echo $? > "$T/dotacc.rc"
  cut -f6 _tmp/factory/dotj/accept.tsv 2>/dev/null > "$T/dotacc.v"
  cut -d $'\x1f' -f2 _tmp/factory/dotj/accept.tsv.fingerprint 2>/dev/null > "$T/dotacc.ctx"
  bash "$F" receipt . dotj > "$T/dotrcp" 2>&1
  echo $? > "$T/dotrcp.rc"
)
da="$(cat "$T/dotacc.rc")"; dv="$(cat "$T/dotacc.v")"; dc="$(cat "$T/dotacc.ctx")"; drc="$(cat "$T/dotrcp.rc")"
[ "$da" = 0 ] && [ "$dv" = VERIFIED ] && [ -n "$dc" ] && [ "$drc" = 0 ] && has "$(cat "$T/dotrcp")" '已记' && ! has "$(cat "$T/dotrcp")" '上下文变过'
r=$?
[ "$r" = 0 ] || { echo "--wtpath dot accept=$da/$dv ctx=${dc:-空} receipt=$drc--"; cat "$T/dotacc" "$T/dotrcp" 2>/dev/null; }
sed -n '/^wtpath() {/p' "$H/scripts/fac" > "$T/wtfn.sh"
wp="$(bash -c '. "$1"; ROOT=/r; for x in . ./ wt-foo _tmp/wt-foo /abs; do printf "%s|" "$(wtpath "$x")"; done' _ "$T/wtfn.sh")"
[ "$wp" = "/r|/r|/r/_tmp/wt-foo|/r/_tmp/wt-foo|/abs|" ] || r=1
[ "$wp" = "/r|/r|/r/_tmp/wt-foo|/r/_tmp/wt-foo|/abs|" ] || { echo "--wtpath 解析：$wp--"; }
ok "wtpath \".\" 与 \"./\" 回到仓库根：临时仓主检出根目录对 . 验收并 fac receipt . <活名>，R_CTX 非空、成功签收不报上下文变过；wt-foo、_tmp/wt-foo、/abs 解析不变（${da}/${dv}/${drc}）" $r

# scripts/release 正式版发版后自动关闭本次已修开放 Issue：提交/CHANGELOG 命中的关，无关开放单、owner/other#99 上游编号、URL 上游编号不关；
# FAC_CLOSE_ISSUES=off 不关，测试版 -beta.1 只提醒不关，gh issue list 失败只告警给手工命令、不回滚已发布的 tag/Release（离线假 gh + 本地裸远端）
RB="$T/rbin"; mkdir -p "$RB"
cat > "$RB/gh" <<'GHREL'
#!/bin/sh
case "$1 $2" in
  "run "*) echo '[{"conclusion":"success"}]' ;;
  "repo view") echo me ;;
  "pr list") : ;;
  "issue list")
    [ -n "${GH_LIST_FAIL:-}" ] && exit 1
    printf '%s\n' "${GH_OPEN_JSON:-[]}" ;;
  "issue close")
    printf '%s\n' "$*" >> "${GH_CLOSE_LOG:-/dev/null}"
    [ -n "${GH_CLOSE_FAIL:-}" ] && exit 1 ;;
  "release create") : ;;
  *) : ;;
esac
exit 0
GHREL
chmod +x "$RB/gh"
RL="$T/rlsrepo"; mkdir -p "$RL"
(cd "$H" && tar -c --exclude=.git --exclude=_tmp .) | tar -x -C "$RL"
(
  cd "$RL" || exit 1
  git init -q; git checkout -q -b beta
  rver() { sed "s/^> [0-9][^ ]* ·/> $1 ·/" SKILL.md > "$T/rv.s" && mv "$T/rv.s" SKILL.md
    sed "s/\"version\": \"[^\"]*\"/\"version\": \"$1\"/" package.json > "$T/rv.p" && mv "$T/rv.p" package.json; }
  fail() { echo "FAIL: $*"; exit 1; }
  rver 9.9.0
  cat > CHANGELOG.md <<'CHREL'
# x

## 9.9.0

- 括号引用（#12）与反引号 `#11`
- 上游 owner/other#99 和 URL https://github.com/other/repo/issues/88 不算
CHREL
  git add -A; git commit -qm 'fix: 修好若干 (#14)' -m 'Fixes #13'
  git init -q --bare "$T/rls.git"; git remote add origin "$T/rls.git"
  git push -q origin HEAD:main HEAD:beta; git fetch -q origin
  open1='[{"number":11,"title":"问题11"},{"number":12,"title":"问题12"},{"number":13,"title":"问题13"},{"number":14,"title":"问题14"},{"number":15,"title":"无关开放单"},{"number":99,"title":"上游问题"},{"number":88,"title":"URL 上游"}]'
  rm -f "$T/close1"
  GH_OPEN_JSON="$open1" GH_CLOSE_LOG="$T/close1" README_OK=x READY_OK=x PATH="$RB:$PATH" bash scripts/release --now 自检 > "$T/rel1.out" 2>&1 || fail "正式版发版退出非 0：$(cat "$T/rel1.out")"
  s0="$(git rev-parse --short HEAD)"
  [ "$(awk 'END{print NR+0}' "$T/close1" 2>/dev/null)" = 4 ] || fail "正式版关单数不是 4：$(cat "$T/close1" 2>/dev/null)"
  [ "$(cut -d' ' -f3 "$T/close1" | sort -n | tr '\n' ' ')" = "11 12 13 14 " ] || fail "正式版关单号不对：$(cat "$T/close1")"
  grep -qF "已在正式版 v9.9.0（${s0}）发布并修复。" "$T/close1" || fail "关单说明没有正式版号与提交号：$(cat "$T/close1")"
  grep -qF '已关闭 Issue #11' "$T/rel1.out" && grep -qF '已关闭本次已修的 Issue' "$T/rel1.out" || fail "没打印已关闭清单：$(cat "$T/rel1.out")"
  ! grep -qE 'close (15|99|88) ' "$T/close1" || fail "误关了无关/上游 Issue：$(cat "$T/close1")"
  git rev-parse -q --verify refs/tags/v9.9.0 >/dev/null || fail "正式版 tag 没建"
  [ "$(git ls-remote origin refs/heads/main | cut -f1)" = "$(git rev-parse HEAD)" ] || fail "正式版没推 main"
  rver 9.9.1; printf '# x\n\n## 9.9.1\n- 修复（#21）\n' > CHANGELOG.md
  git add -A; git commit -qm 'fix: 再修一个 (#21)'; git push -q origin beta
  rm -f "$T/close2"
  FAC_CLOSE_ISSUES=off GH_OPEN_JSON='[{"number":21,"title":"问题21"}]' GH_CLOSE_LOG="$T/close2" README_OK=x READY_OK=x PATH="$RB:$PATH" bash scripts/release --now 自检 > "$T/rel2.out" 2>&1 || fail "FAC_CLOSE_ISSUES=off 发版退出非 0：$(cat "$T/rel2.out")"
  [ ! -s "$T/close2" ] || fail "FAC_CLOSE_ISSUES=off 还关了单：$(cat "$T/close2")"
  grep -qF 'FAC_CLOSE_ISSUES=off' "$T/rel2.out" || fail "FAC_CLOSE_ISSUES=off 没提示跳过：$(cat "$T/rel2.out")"
  git rev-parse -q --verify refs/tags/v9.9.1 >/dev/null || fail "9.9.1 tag 没建"
  rver 9.9.2-beta.1; printf '# x\n\n## 9.9.2-beta.1\n- 修复（#31）\n' > CHANGELOG.md
  git add -A; git commit -qm 'fix: 测试版修复 (#31)'; git push -q origin beta
  rm -f "$T/close3"
  GH_OPEN_JSON='[{"number":31,"title":"问题31"}]' GH_CLOSE_LOG="$T/close3" README_OK=x READY_OK=x PATH="$RB:$PATH" bash scripts/release > "$T/rel3.out" 2>&1 || fail "测试版发版退出非 0：$(cat "$T/rel3.out")"
  [ ! -s "$T/close3" ] || fail "测试版还关了单：$(cat "$T/close3")"
  grep -qF '测试版不自动关闭 Issue' "$T/rel3.out" || fail "测试版没打印提醒：$(cat "$T/rel3.out")"
  git rev-parse -q --verify refs/tags/v9.9.2-beta.1 >/dev/null || fail "测试版 tag 没建"
  rver 9.9.3; printf '# x\n\n## 9.9.3\n- 列表失败也照发\n' > CHANGELOG.md
  git add -A; git commit -qm 'fix: 列表失败也发出去 (#41)' -m 'Fixes #41'; git push -q origin beta
  rm -f "$T/close4"
  GH_LIST_FAIL=1 GH_OPEN_JSON='[]' GH_CLOSE_LOG="$T/close4" README_OK=x READY_OK=x PATH="$RB:$PATH" bash scripts/release --now 自检 > "$T/rel4.out" 2>&1 || fail "gh issue list 失败把发版带挂了：$(cat "$T/rel4.out")"
  [ ! -s "$T/close4" ] || fail "gh issue list 失败还关了单：$(cat "$T/close4")"
  grep -qF '警告' "$T/rel4.out" && grep -qF '手工关闭：gh issue close 41 -c' "$T/rel4.out" && grep -qF "已在正式版 v9.9.3（$(git rev-parse --short HEAD)）发布并修复。" "$T/rel4.out" || fail "gh 失败没给告警和手工命令：$(cat "$T/rel4.out")"
  git rev-parse -q --verify refs/tags/v9.9.3 >/dev/null || fail "gh 失败后正式版 tag 没建"
) > "$T/reltest.log" 2>&1; rlrc=$?
[ "$rlrc" = 0 ] || { echo "--release 关单回归--"; cat "$T/reltest.log"; }
ok "scripts/release 正式版自动关本次提交/CHANGELOG 明确写到的已修开放 Issue（跳过无关开放单、owner/other#99 与 URL 上游编号）；FAC_CLOSE_ISSUES=off 不关、测试版 -beta.1 只提醒不关；gh issue list 失败只告警给手工关闭命令、不回滚已发布的 tag/Release" $rlrc

# #157 波次 2A：fulltest 分级定档、must-walk.json 必走清单机核、11 列 fulltest.tsv 兼容与水位线/无回执直推审计
# （本轮实测负向核对：撤掉“必走清单失败把 VERIFIED 降 INCONCLUSIVE”那一段，跳过必走地图的用例仍判 VERIFIED，红；恢复后全块绿）
python3 - "$H" "$F" "$T/fttier-fixture" > "$T/fttier.out" 2>&1 <<'PYFTTIER'
import glob, json, os, re, subprocess, sys, tempfile

H, F, BASE = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import fulltest
import receiptid


def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)


def run(*a, cwd=None, ok=True):
    p = subprocess.run(list(a), cwd=cwd, capture_output=True, text=True, timeout=30)
    if ok and p.returncode != 0:
        raise SystemExit("命令没过 %s：%s%s" % (a, p.stdout[-500:], p.stderr[-500:]))
    return p


def write(root, rel, text):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def git(root, *a):
    return run("git", "-C", root, *a).stdout.strip()


def impact_cfg():
    return json.dumps({
        "core_full_paths": ["src/core.py"],
        "leaf_ui_paths": ["ui/*.css"],
        "max_incremental_chains": 3,
        "chains": [
            {"id": "pay", "paths": ["src/pay/**"], "contracts": ["contract://pay"], "maps": ["features/pay.md"],
             "assertions": [{"cli_exec": "pay-test"}, {"ui_hard": "pay-button"}, {"e2e_flow": "pay flow"}, {"restart_persist": "pay persist"}]},
            {"id": "search", "paths": ["src/search/**"], "contracts": [], "maps": ["features/search.md"],
             "assertions": [{"cli_exec": "search-test"}]},
        ],
    }, ensure_ascii=False)


def seed_repo(root):
    os.makedirs(root, exist_ok=True)
    run("git", "init", "-q", cwd=root)
    run("git", "config", "user.name", "t", cwd=root)
    run("git", "config", "user.email", "t@example.invalid", cwd=root)
    write(root, ".gitignore", "_tmp/\n")
    write(root, ".factory/config", "FAC_UI=no\nFAC_BASE=main\n")
    write(root, ".factory/impact.json", impact_cfg())
    write(root, ".agents/skills/verify-ft/SKILL.md", "---\nname: verify-ft\ndescription: d\n---\n")
    for name in ("README.md", "pay.md", "search.md"):
        write(root, ".agents/skills/verify-ft/features/" + name, "# %s\n" % name)
    write(root, "ui/a.css", "a{}\n")
    write(root, "src/pay/x.py", "x=1\n")
    write(root, "src/search/x.py", "x=1\n")
    write(root, "src/core.py", "c=1\n")
    run("git", "add", "-A", cwd=root)
    run("git", "commit", "-qm", "init", cwd=root)
    return git(root, "rev-parse", "HEAD")


def fulltest_cmd(root, *args):
    return run("bash", F, "fulltest", "--root", root, *args, ok=False)


os.makedirs(BASE, exist_ok=True)
R = tempfile.mkdtemp(prefix="fttier-", dir=BASE)
base = seed_repo(R)

# L1：只改 leaf_ui_paths 的样式文件，chains 为空，graph 前向接缝原样落盘
write(R, "ui/a.css", "a{}\nb{}\n")
run("git", "add", "ui/a.css", cwd=R)
run("git", "commit", "-qm", "leaf", cwd=R)
p = fulltest_cmd(R, "--tier", "auto", "--base", base, "--dry-run")
chk(p.returncode == 0, "L1 dry-run 退出非 0：" + p.stderr + p.stdout)
mw1 = json.load(open(os.path.join(R, "_tmp/factory/fulltest/must-walk.json"), encoding="utf-8"))
chk(mw1["tier"] == "L1" and mw1["chains"] == [] and mw1["graph"] == {"fresh": False, "provider": "none"}, "L1 must-walk 不对：" + json.dumps(mw1, ensure_ascii=False))

# L2：改上游契约链路文件，只收命中链；无关 search 链不进地图/断言
write(R, "src/pay/x.py", "x=1\ny=2\n")
run("git", "add", "src/pay/x.py", cwd=R)
run("git", "commit", "-qm", "pay", cwd=R)
p = fulltest_cmd(R, "--tier", "auto", "--base", base, "--dry-run")
chk(p.returncode == 0, "L2 dry-run 退出非 0：" + p.stderr + p.stdout)
mw2_path = os.path.join(R, "_tmp/factory/fulltest/must-walk.json")
mw2 = json.load(open(mw2_path, encoding="utf-8"))
chk(mw2["tier"] == "L2" and mw2["chains"] == ["pay"], "L2 链路不对：" + json.dumps(mw2, ensure_ascii=False))
chk(mw2["maps"] == [".agents/skills/verify-ft/features/pay.md"], "L2 地图归一化不对：%s" % mw2["maps"])
chk(not any("search" in json.dumps(x, ensure_ascii=False) for x in mw2["assertions"]), "无关 search 断言进了必走清单")
mw2_copy = os.path.join(BASE, "must-walk-l2.json")
open(mw2_copy, "w", encoding="utf-8").write(json.dumps(mw2, ensure_ascii=False))

# 缺兄弟仓：不静默漏验，任务书明确要求写 must-real.txt
write(R, ".factory/topology.json", json.dumps({"peers": [{"name": "gone", "path": "../gone"}]}))
p = fulltest_cmd(R, "--tier", "auto", "--base", base, "--dry-run")
mw_missing = json.load(open(mw2_path, encoding="utf-8"))
brief = open(os.path.join(R, "_tmp/factory/fulltest/brief.md"), encoding="utf-8").read()
chk(p.returncode == 0 and mw_missing["missing_peers"] == ["gone"] and "must-real.txt" in brief and "gone" in brief and "missing_peer:gone" in brief,
    "缺兄弟仓没有写进任务书/must-walk：rc=%s err=%s" % (p.returncode, p.stderr))

# L3：改核心文件，回退全量地图
write(R, "src/core.py", "c=2\n")
run("git", "add", "src/core.py", cwd=R)
run("git", "commit", "-qm", "core", cwd=R)
p = fulltest_cmd(R, "--tier", "auto", "--base", base, "--dry-run")
mw3 = json.load(open(mw2_path, encoding="utf-8"))
chk(p.returncode == 0 and mw3["tier"] == "L3" and len(mw3["maps"]) == 3, "核心文件没有定 L3 全量：" + json.dumps(mw3, ensure_ascii=False))

# 必走清单机核：必走地图写成跳过，verify-must-walk 与 check 都拦；全走到且证据非空才 VERIFIED 并写 11 列
EV = os.path.join(BASE, "ev-ok"); os.makedirs(EV, exist_ok=True)
write(EV, "1.txt", "证据\n")
verdict_ok = """VERIFIED
轮次：tok-tier
体检：0
能通：过
能用：过
好用：过
好看：过
跳过的地图行：无
cli_exec：过，退出 0
ui_hard：过，截图留证
e2e_flow：已实跑，主流程走完
restart_persist：过，重启后仍在
"""
write(EV, "verdict", verdict_ok)
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", R, "verify-must-walk", EV, "--must-walk", mw2_copy, "--json", ok=False)
chk(p.returncode == 0 and json.loads(p.stdout)["ok"] is True, "verify-must-walk 正例不过：" + p.stdout + p.stderr)
EVB = os.path.join(BASE, "ev-skip"); os.makedirs(EVB, exist_ok=True)
write(EVB, "1.txt", "证据\n")
write(EVB, "verdict", verdict_ok.replace("跳过的地图行：无", "跳过的地图行：\n- .agents/skills/verify-ft/features/pay.md：没走"))
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", R, "verify-must-walk", EVB, "--must-walk", mw2_copy, "--json", ok=False)
bad = json.loads(p.stdout) if p.stdout.strip() else {}
chk(p.returncode != 0 and bad.get("ok") is False and bad.get("missing_maps") == [".agents/skills/verify-ft/features/pay.md"], "跳过必走地图没拦住：" + p.stdout + p.stderr)
p = fulltest_cmd(R, "check", EVB, "--round", "tok-tier", "--must-walk", mw2_copy)
chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "完整测试核验：VERIFIED" not in p.stdout, "check 没有把跳过必走地图的 VERIFIED 降级：" + p.stdout + p.stderr)
# 必走地图跳过写法：短名、目录尾段、全语序、中文路径、锚点行号、包裹标点、Markdown 链接、README 链接标题全要拦；近似名、他图主语后的说明正文不得误伤
write(R, ".agents/skills/verify-ft/features/README.md", "# README.md\n- [支付主流程](pay.md)\n- [fac fulltest：完整测试四维核验、分档与硬闸](pay.md)\n")
pay_map = ".agents/skills/verify-ft/features/pay.md"
readme_map = ".agents/skills/verify-ft/features/README.md"
mw_readme = dict(mw2)
mw_readme["maps"] = [readme_map]
mw_readme_copy = os.path.join(BASE, "must-walk-readme.json")
open(mw_readme_copy, "w", encoding="utf-8").write(json.dumps(mw_readme, ensure_ascii=False))


def assert_skip_case(label, block, mw_copy, expected_map):
    write(EVB, "verdict", verdict_ok.replace("跳过的地图行：无", "跳过的地图行：\n" + block))
    p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", R, "verify-must-walk", EVB, "--must-walk", mw_copy, "--json", ok=False)
    bad = json.loads(p.stdout) if p.stdout.strip() else {}
    chk(p.returncode != 0 and bad.get("ok") is False and bad.get("missing_maps") == [expected_map],
        "跳过必走地图漏放（%s）：%s%s" % (label, p.stdout, p.stderr))
    p = fulltest_cmd(R, "check", EVB, "--round", "tok-tier", "--must-walk", mw_copy)
    chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "完整测试核验：VERIFIED" not in p.stdout,
        "check 没有把跳过必走地图降级（%s）：%s%s" % (label, p.stdout, p.stderr))


def assert_not_skip_case(label, block, mw_copy):
    write(EVB, "verdict", verdict_ok.replace("跳过的地图行：无", "跳过的地图行：\n" + block))
    p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", R, "verify-must-walk", EVB, "--must-walk", mw_copy, "--json", ok=False)
    good = json.loads(p.stdout) if p.stdout.strip() else {}
    chk(p.returncode == 0 and good.get("ok") is True and good.get("missing_maps") == [],
        "负向样本误伤必走地图（%s）：%s%s" % (label, p.stdout, p.stderr))
    p = fulltest_cmd(R, "check", EVB, "--round", "tok-tier", "--must-walk", mw_copy)
    chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout,
        "负向样本 check 不是 VERIFIED（%s）：%s%s" % (label, p.stdout, p.stderr))


for label, block in (
    ("绝对路径前缀", "- /abs/wt/.agents/skills/verify-ft/features/pay.md：没走"),
    ("上层相对路径前缀", "- ../wt/.agents/skills/verify-ft/features/pay.md"),
    ("Markdown 绝对路径链接", "- [支付](/abs/wt/.agents/skills/verify-ft/features/pay.md)"),
    ("Markdown 链接", "- [支付主流程](pay.md)\nui_hard：过\ncli_exec：过"),
    ("短文件名", "- pay.md"),
    ("目录尾段", "- features/pay.md"),
    ("技能限定尾段", "- verify-ft/features/pay.md：没走到"),
    ("带行号说明", "- pay.md:10 没走到"),
    ("语序在后", "- 没走到 pay.md"),
    ("本轮跳过", "- 本轮跳过 pay.md"),
    ("原因括号", "- 跳过 pay.md（时间不够）"),
    ("中文主语在前", "- 支付 pay.md 没走到"),
    ("中文锚点安装", "- pay.md#安装 没走到"),
    ("中文锚点操作", "- pay.md#怎么操作"),
    ("中文目录绝对路径", "- /home/user/work/v014-b5-验收/.agents/skills/verify-ft/features/pay.md：没走到"),
    ("反引号全路径", "- `.agents/skills/verify-ft/features/pay.md`：没走到"),
    ("句号后说明", "- .agents/skills/verify-ft/features/pay.md。没走到"),
    ("全路径在后", "- 没走到 .agents/skills/verify-ft/features/pay.md"),
    ("星号包裹", "- **pay.md**"),
    ("尖括号绝对路径", "- </abs/wt/.agents/skills/verify-ft/features/pay.md>"),
    ("中文右括号", "- pay.md）"),
    ("顿号并列", "- search.md、pay.md"),
    ("README 链接标题", "- 支付主流程"),
    ("README 带冒号顿号标题", "- fac fulltest：完整测试四维核验、分档与硬闸"),
    ("README 带冒号顿号标题加说明", "- fac fulltest：完整测试四维核验、分档与硬闸：与本改动无关"),
    ("README 首冒号前短名", "- fac fulltest：没走到"),
    ("跳过动词后接标题", "- 没走到 支付主流程"),
):
    assert_skip_case(label, block, mw2_copy, pay_map)

for label, block in (
    ("README 裸文件名", "- README.md 没走到"),
    ("README 裸文件名带行号", "- README.md:8 没走到"),
    ("README 目录尾段带行号", "- features/README.md:8"),
):
    assert_skip_case(label, block, mw_readme_copy, readme_map)

for label, block in (
    ("近似 repay", "- repay.md"), ("近似 my-pay", "- my-pay.md"), ("其他地图名", "- other.md"),
    ("他目录 features 尾段", "- docs/features/pay.md"),
    ("他 skill README", "- .agents/skills/verify-other/features/README.md"),
    ("链接后的说明正文", "- [搜索](search.md)，它依赖 pay.md 的结果"),
    ("裸路径后的说明正文", "- search.md：它依赖 pay.md 的结果"),
):
    assert_not_skip_case(label, block, mw2_copy)

for label, block in (
    ("他 skill README 不伤本 README", "- .agents/skills/verify-other/features/README.md"),
    ("README 说明正文", "- 没验 README.md 里写的安装步骤"),
):
    assert_not_skip_case(label, block, mw_readme_copy)

p = fulltest_cmd(R, "check", EV, "--round", "tok-tier", "--must-walk", mw2_copy, "--record")
chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "check 正例不是 VERIFIED：" + p.stdout + p.stderr)
tsv = os.path.join(R, "_tmp/factory/fulltest.tsv")
cols = open(tsv, encoding="utf-8").read().splitlines()[-1].split("\t")
chk(len(cols) == 11 and cols[8] == "L2" and cols[9] == "pay" and cols[10] == "{}", "分级记录不是 11 列：%r" % cols)
open(tsv, "a", encoding="utf-8").write("2026-01-01T00:00:00Z\told\tabc123\teng\tVERIFIED\t能通=过;能用=过;好用=过;好看=过\t\t/ev\n")
rows = fulltest.read_tsv(R)
chk(rows[-1]["tier"] == "L3" and rows[-1]["chains"] == "" and rows[-1]["peer_shas"] == "{}", "旧 8 列兼容不对：%r" % rows[-1])

# gate --tier auto / waterline：纯文档放行；代码直推没有异族回执就带【无回执直推】；补上回执后审计核销
W = tempfile.mkdtemp(prefix="ftwl-", dir=BASE)
bare = os.path.join(BASE, "wl.git")
run("git", "init", "-q", "--bare", bare, cwd=BASE)
run("git", "clone", "-q", bare, W, cwd=BASE)
run("git", "config", "user.name", "t", cwd=W)
run("git", "config", "user.email", "t@example.invalid", cwd=W)
# clone 成功后目录已有 .git；seed_repo 会重复 init（幂等），但不能重写漏掉的文件前先把目录内容初始化
for rel, text in {
    ".gitignore": "_tmp/\n", ".factory/config": "FAC_UI=no\nFAC_BASE=main\n", ".factory/impact.json": impact_cfg(),
    ".agents/skills/verify-ft/SKILL.md": "---\nname: verify-ft\ndescription: d\n---\n",
    ".agents/skills/verify-ft/features/pay.md": "# pay\n", ".agents/skills/verify-ft/features/search.md": "# search\n",
    ".agents/skills/verify-ft/features/README.md": "# readme\n", "src/pay/x.py": "x=1\n", "src/core.py": "c=1\n",
}.items():
    write(W, rel, text)
run("git", "add", "-A", cwd=W)
run("git", "commit", "-qm", "init", cwd=W)
run("git", "push", "-q", "origin", "HEAD:main", cwd=W)
run("git", "fetch", "-q", "origin", cwd=W)
wbase = git(W, "rev-parse", "HEAD")
os.makedirs(os.path.join(W, "_tmp/factory"), exist_ok=True)
write(W, "_tmp/factory/fulltest.tsv", "2026-01-01T00:00:00Z\t1\t%s\teng\tVERIFIED\t能通=过;能用=过;好用=过;好看=过\t\t/ev\n" % wbase)
write(W, "README.md", "说明\n")
run("git", "add", "README.md", cwd=W)
run("git", "commit", "-qm", "docs", cwd=W)
run("git", "push", "-q", "origin", "HEAD:main", cwd=W)
run("git", "fetch", "-q", "origin", cwd=W)
head = git(W, "rev-parse", "HEAD")
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", W, "gate", "--sha", head, "--tier", "auto", ok=False)
chk(p.returncode == 0, "纯文档提交被 gate --tier auto 误拦：" + p.stdout + p.stderr)
wl = fulltest.waterline_data(W)
chk(wl["ahead"] is False and wl["unreceipted"] == [], "纯文档水位线不对：%r" % wl)
write(W, "src/pay/x.py", "x=1\ny=2\n")
run("git", "add", "src/pay/x.py", cwd=W)
run("git", "commit", "-qm", "code direct", cwd=W)
run("git", "push", "-q", "origin", "HEAD:main", cwd=W)
run("git", "fetch", "-q", "origin", cwd=W)
head = git(W, "rev-parse", "HEAD")
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", W, "gate", "--sha", head, "--tier", "auto", ok=False)
chk(p.returncode != 0 and "【无回执直推】" in p.stderr, "代码直推 gate 没拦住或没带标记：" + p.stdout + p.stderr)
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", W, "waterline", "--json", ok=False)
wl = json.loads(p.stdout)
chk(p.returncode == 0 and wl["ahead"] is True and wl["required_tier"] == "L2" and len(wl["unreceipted"]) == 1 and "【无回执直推】" in wl["reason"], "waterline 没检出直推：%s%s" % (p.stdout, p.stderr))
ids = receiptid.ids(W, head + "^.." + head).split("\x1f")
os.makedirs(os.path.join(W, "_tmp/factory/receipts"), exist_ok=True)
write(W, "_tmp/factory/receipts/v2-" + ids[0], "VERIFIED\t2026-01-01T00:00:00Z\tfactory-x\tenga 验 engb 写的：x\tv2\t%s\t%s\t%s\n" % (ids[3], ids[1], ids[0]))
chk(fulltest.audit_unreceipted_commits(W, wbase, head) == [], "补上异族 VERIFIED 回执后仍判直推")
wl = fulltest.waterline_data(W)
chk(wl["unreceipted"] == [] and "【无回执直推】" not in wl["reason"], "补上回执后 waterline 仍报直推：%r" % wl)
# .factory/versions.md 是版本规划台账（主幕僚在开发间隙直接维护）、.factory/weeds.md 是巡园台账（主幕僚在 fac swept 后直接维护）：只改它、或再带上 README.md，直推不算【无回执直推】，gate --tier auto 放行、waterline 不报；
# .factory 下别的（规矩、配置）照旧从严，和 versions.md/weeds.md 同一个提交夹带也不行（负向核对：拿掉 commit_is_doc 对 versions.md/weeds.md 的豁免，前面几条正例红）
def wdirect(files, msg):
    for rel, text in files.items():
        write(W, rel, text)
        run("git", "add", rel, cwd=W)
    run("git", "commit", "-qm", msg, cwd=W)
    run("git", "push", "-q", "origin", "HEAD:main", cwd=W)
    run("git", "fetch", "-q", "origin", cwd=W)
    return git(W, "rev-parse", "HEAD")
def wgate(h):
    return run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", W, "gate", "--sha", h, "--tier", "auto", ok=False)
# 水位线先挪到补过回执的那个代码提交上：gate 只要水位线之后有代码提交就要当前提交自己的成品验（另一条规矩，和直推告警无关），正例里水位线之后只能有台账、文档
with open(os.path.join(W, "_tmp/factory/fulltest.tsv"), "a", encoding="utf-8") as f:
    f.write("2026-01-01T00:00:00Z\t1\t%s\teng\tVERIFIED\t能通=过;能用=过;好用=过;好看=过\t\t/ev\n" % head)
VL = "| 版本 | 内容 |\n|---|---|\n"
h = wdirect({".factory/versions.md": VL + "| 0.2.0 | 规划 |\n"}, "versions only")
p = wgate(h)
chk(p.returncode == 0 and "【无回执直推】" not in p.stderr, "只改 .factory/versions.md 直推被拦：" + p.stdout + p.stderr)
wl = fulltest.waterline_data(W)
chk(wl["unreceipted"] == [] and "【无回执直推】" not in wl["reason"], "只改 .factory/versions.md，waterline 仍报直推：%r" % wl)
h = wdirect({".factory/versions.md": VL + "| 0.2.0 | 规划 |\n| 0.3.0 | 下一版 |\n", "README.md": "说明\n又一行\n"}, "versions + readme")
p = wgate(h)
chk(p.returncode == 0 and "【无回执直推】" not in p.stderr, "改 .factory/versions.md 加 README.md 直推被拦：" + p.stdout + p.stderr)
h = wdirect({".factory/weeds.md": "# 草类台账\n| 类 | 状态 |\n|---|---|\n| 甲 | 待拔根 |\n"}, "weeds only")
p = wgate(h)
chk(p.returncode == 0 and "【无回执直推】" not in p.stderr, "只改 .factory/weeds.md 直推被拦：" + p.stdout + p.stderr)
wl = fulltest.waterline_data(W)
chk(wl["unreceipted"] == [] and "【无回执直推】" not in wl["reason"], "只改 .factory/weeds.md，waterline 仍报直推：%r" % wl)
h = wdirect({".factory/weeds.md": "# 草类台账\n| 类 | 状态 |\n|---|---|\n| 甲 | 待拔根 |\n| 乙 | 已拔根 |\n", "README.md": "说明\n又一行\n再一行\n"}, "weeds + readme")
p = wgate(h)
chk(p.returncode == 0 and "【无回执直推】" not in p.stderr, "改 .factory/weeds.md 加 README.md 直推被拦：" + p.stdout + p.stderr)
h = wdirect({".factory/rules.md": "# 规矩\n改了\n"}, "rules direct")
p = wgate(h)
chk(p.returncode != 0 and "【无回执直推】" in p.stderr, "改 .factory/rules.md 直推，gate 没拦或没带标记：" + p.stdout + p.stderr)
wl = fulltest.waterline_data(W)
chk(len(wl["unreceipted"]) == 1 and "【无回执直推】" in wl["reason"], "改 .factory/rules.md，waterline 没检出直推：%r" % wl)
h = wdirect({".factory/config": "FAC_UI=no\nFAC_BASE=main\n# 动过配置\n"}, "config direct")
p = wgate(h)
chk(p.returncode != 0 and "【无回执直推】" in p.stderr, "改 .factory/config 直推，gate 没拦或没带标记：" + p.stdout + p.stderr)
h = wdirect({".factory/versions.md": VL + "| 0.2.0 | 规划 |\n| 0.3.0 | 下一版 |\n| 0.4.0 | 再下一版 |\n", ".factory/rules.md": "# 规矩\n改了两次\n"}, "versions + rules")
p = wgate(h)
chk(p.returncode != 0 and "【无回执直推】" in p.stderr, "versions.md 夹带 .factory/rules.md 直推没拦：" + p.stdout + p.stderr)
h = wdirect({".factory/weeds.md": "# 草类台账\n| 类 | 状态 |\n|---|---|\n| 甲 | 待拔根 |\n| 乙 | 已拔根 |\n| 丙 | 待拔根 |\n", ".factory/rules.md": "# 规矩\n改了三次\n"}, "weeds + rules")
p = wgate(h)
chk(p.returncode != 0 and "【无回执直推】" in p.stderr, "weeds.md 夹带 .factory/rules.md 直推没拦：" + p.stdout + p.stderr)

# v014 发版前体验 T01：文件名命中断言的证据文件要核正文——假文本、失败记录、纯空白、纯文本伪造的图片不认，原因里点名是哪份；
# 真执行记录、真截图/录屏照旧认；同名前缀里有一份是真的就认那份
# 返工第 2 轮：verdict 的断言行和证据正文共用 line_proves_pass——否定优先，正向只认机器记录或前后都不贴汉字的状态词
# （负向核对：assertion_evidence_file 退回只看文件名，假文本那几条红；line_proves_pass 退回无边界子串「过|通过|完成」，第 2 轮那几条红）
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32
WEBM = b"\x1a\x45\xdf\xa3" + b"\x00" * 32
MW_T01 = os.path.join(BASE, "must-walk-t01.json")
open(MW_T01, "w", encoding="utf-8").write(json.dumps(
    {"schema": 1, "tier": "L2", "maps": [pay_map], "assertions": [{"cli_exec": "pay-test"}, {"ui_hard": "pay-button"}]}, ensure_ascii=False))
EVT = os.path.join(BASE, "ev-t01"); os.makedirs(EVT, exist_ok=True)
write(EVT, "1.txt", "证据\n")
write(EVT, "verdict", verdict_ok.replace("cli_exec：过，退出 0\n", "").replace("ui_hard：过，截图留证\n", ""))   # verdict 不写这两类，只能靠证据文件过
CLI, UIH = os.path.join(EVT, "cli_exec-pay-test.txt"), os.path.join(EVT, "ui_hard-pay-button.png")


def put_t01(cli, ui_hard):
    for p, body in ((CLI, cli), (UIH, ui_hard)):
        if body is None:
            os.path.exists(p) and os.remove(p)
        else:
            open(p, "wb").write(body if isinstance(body, bytes) else body.encode("utf-8"))


def t01(label, cli, ui_hard, want_ok):
    put_t01(cli, ui_hard)
    r = fulltest.verify_must_walk(EVT, MW_T01, root=R)
    chk(r["ok"] is want_ok, "证据文件正文核验（%s）：ok=%r 原因=%r，应为 ok=%s" % (label, r["ok"], r["reasons"], want_ok))
    weak = [b for b, q in ((cli, CLI), (ui_hard, UIH)) if b is not None and not fulltest.evidence_file_proves(q)]
    named = [x for x in r["reasons"] if "不认" in x]
    chk(len(named) == len(weak), "不认的原因没逐份点名（%s）：%r" % (label, r["reasons"]))


for label, cli, ui_hard in (
    ("假文本 这不是执行记录", "这不是执行记录\n", PNG), ("假文本 not an execution record", "not an execution record\n", PNG),
    ("rc=1 FAIL", "$ pay-test\nrc=1 FAIL\n", PNG), ("exit 1", "$ pay-test\nexit 1\n", PNG), ("退出 1", "$ pay-test\n退出 1\n", PNG),
    ("纯空白", "   \n\t\n", PNG), ("只有断言名没有结果", "pay-test\n", PNG), ("ok false", '{"cmd":"pay-test","ok":false}\n', PNG),
    ("过了又说跳过", "cli_exec：过，但跳过未执行\n", PNG), ("NUL 开头的二进制", b"ok\x00\x00", PNG),
    ("纯文本伪造的 png", "$ pay-test\nrc=0 PASS\n", b"FAIL\n"), ("纯文本伪造的 jpg 只写截图", "$ pay-test\nrc=0 PASS\n", "截图\n".encode()),
    ("只有假的那份", "这不是执行记录\n", None), ("真记录但截图不在", "$ pay-test\nrc=0 PASS\n", None),
    # 返工 F1：「过」在 测试过程/经过/全过程 这些词里不是执行记录；英文词要整词（bypassed、not_ok、NOT_VERIFIED、PAY_OK 不算）；未完成 不算
    ("测试过程见附件", "测试过程见附件\n", PNG), ("经过确认", "经过确认\n", PNG), ("测试全过程见附件", "测试全过程见附件\n", PNG),
    ("cli_exec：测试过程见附件", "cli_exec：测试过程见附件，截图留证\n", PNG), ("cli_exec：经过确认", "cli_exec：经过确认\n", PNG),
    ("已过期", "已过期\n", PNG), ("路过", "路过\n", PNG), ("bypassed true", '{"bypassed": true}\n', PNG), ("not_ok true", '{"not_ok": true}\n', PNG),
    ("PAY_OK", "PAY_OK\n", PNG), ("NOT_VERIFIED", "完整测试核验：NOT_VERIFIED\n", PNG), ("未完成", "未完成\n", PNG), ("没完成", "没完成\n", PNG),
    # 返工第 2 轮：状态词后面贴汉字（完成情况、通过邮件、计划实跑）、与否/尚未/待完成、没/没有 + 状态词 都不算；状态词前面贴汉字（四维全过、测试通过）也不算
    ("完成情况见附件", "完成情况见附件\n", PNG), ("通过邮件发送附件", "通过邮件发送附件\n", PNG), ("成功与否详见附件", "成功与否详见附件\n", PNG),
    ("计划实跑时间", "计划实跑时间\n", PNG), ("尚未实跑", "尚未实跑\n", PNG), ("测试待完成", "测试待完成\n", PNG),
    ("测试没有通过", "测试没有通过\n", PNG), ("测试没有完成", "测试没有完成\n", PNG), ("没有成功", "没有成功\n", PNG),
    ("四维全过", "四维全过\n", PNG), ("测试通过。", "测试通过。\n", PNG), ("退出非 0", "$ pay-test\n退出非 0\n", PNG),
    ("exit_code 1", '{"cmd":"pay-test","exit_code":1}\n', PNG), ("TIMED OUT", "$ pay-test\nTIMED OUT\n", PNG), ("PENDING", "PENDING\n", PNG),
):
    t01(label, cli, ui_hard, False)
for label, cli, ui_hard in (
    ("rc=0 PASS + 真 PNG", "$ pay-test\nrc=0 PASS\n", PNG), ("exit_code 0 ok true", '{"cmd":"pay-test","exit_code":0,"ok":true}\n', PNG),
    ("pytest 3 passed", "test_pay ... ok\n3 passed in 0.01s\n", PNG), ("退出 0 + 真 WEBM 录屏", "$ pay-test\n退出 0\n", WEBM),
    ("真 JPEG", "$ pay-test\nrc=0\n", b"\xff\xd8\xff\xe0" + b"\x00" * 32),
    ("照 verdict 写法的一行", "cli_exec：过\n", PNG), ("带注释的成功行", "$ pay-test  # 跑完\nrc=0 成功\n", PNG),
    # 返工 F1 正例：「过」在结果词的位置（：过、过了、全过、通过）照旧认，英文整词的状态词照旧认；第 2 轮：状态词前是冒号、后是逗号/句号的 verdict 标准写法照旧认
    ("cli_exec：过，退出 0", "cli_exec：过，退出 0\n", PNG), ("：过了", "cli_exec：过了\n", PNG), ("：全过", "cli_exec：全过\n", PNG),
    ("已通过", "已通过\n", PNG), ("：通过。", "cli_exec：通过。\n", PNG), ("VERIFIED 整词", "完整测试核验：VERIFIED\n", PNG),
    ("ui_hard：过，截图留证", "ui_hard：过，截图留证\n", PNG), ("e2e_flow：已实跑，主流程走完", "e2e_flow：已实跑，主流程走完\n", PNG),
):
    t01(label, cli, ui_hard, True)
# 同一前缀两份：假的在前、真的在后，照样认真的那份；只有假的就拦
open(os.path.join(EVT, "cli_exec-zz-real.txt"), "w", encoding="utf-8").write("$ pay-test\nrc=0 PASS\n")
put_t01("这不是执行记录\n", PNG)
r = fulltest.verify_must_walk(EVT, MW_T01, root=R)
chk(r["ok"] is True and fulltest.assertion_evidence_file(fulltest.evidence_files(EVT), "cli_exec", "pay-test").endswith("cli_exec-zz-real.txt"),
    "假的那份在前没跳过去认真的那份：%r" % r)
os.remove(os.path.join(EVT, "cli_exec-zz-real.txt"))
# 假文本（含 返工 F1 的 测试过程/经过、第 2 轮的 完成情况/通过邮件/成功与否/计划实跑/尚未实跑/待完成/没有通过/没有完成/没有成功）走 CLI：verify-must-walk 退非 0 并点名，
# check 降 INCONCLUSIVE；换成真执行记录（rc=0 PASS 或 cli_exec：过，退出 0）才 VERIFIED
R2_FAKE = ("完成情况见附件\n", "通过邮件发送附件\n", "成功与否详见附件\n", "计划实跑时间\n", "尚未实跑\n", "测试待完成\n", "测试没有通过\n", "测试没有完成\n", "没有成功\n")
for fake in ("这不是执行记录\n", "测试过程见附件\n", "经过确认\n") + R2_FAKE:
    put_t01(fake, PNG)
    p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", R, "verify-must-walk", EVT, "--must-walk", MW_T01, "--json", ok=False)
    bad = json.loads(p.stdout) if p.stdout.strip() else {}
    chk(p.returncode != 0 and bad.get("ok") is False and "cli_exec：pay-test 的证据文件 cli_exec-pay-test.txt" in " ".join(bad.get("reasons", [])),
        "verify-must-walk 认了假文本证据（%r）：%s%s" % (fake, p.stdout, p.stderr))
    p = fulltest_cmd(R, "check", EVT, "--round", "tok-tier", "--must-walk", MW_T01)
    chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "机械断言没有实跑记录或对应证据" in p.stdout, "check 认了假文本证据（%r）：%s%s" % (fake, p.stdout, p.stderr))
for real in ("$ pay-test\nrc=0 PASS\n", "cli_exec：过，退出 0\n"):
    put_t01(real, PNG)
    p = fulltest_cmd(R, "check", EVT, "--round", "tok-tier", "--must-walk", MW_T01)
    chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "check 没认真执行记录（%r）：%s%s" % (real, p.stdout, p.stderr))
# 返工第 2 轮：verdict 里的断言行和证据正文共用 line_proves_pass——同样的短语写成 verdict 行（cli_exec：完成情况见附件）也不算实跑记录；
# 以前 verdict 行用无边界的 过|通过|完成，一个「完成」就能放行。EV 只留中性证据 1.txt，两条断言只能靠 verdict 行过
# （负向核对：assertion_in_verdict 退回旧的 ASSERT_POS/ASSERT_NEG，完成情况见附件、通过邮件发送附件、计划实跑时间 那几条红）
put_t01(None, None)
NO_ASSERT = verdict_ok.replace("cli_exec：过，退出 0\n", "").replace("ui_hard：过，截图留证\n", "")
for s in ("跳过", "rc=1 FAIL", "测试过程见附件", "经过确认") + R2_FAKE:
    write(EV, "verdict", NO_ASSERT + "cli_exec：" + s + "\nui_hard：" + s + "\n")
    r = fulltest.verify_must_walk(EV, MW_T01, root=R)
    chk(r["ok"] is False and sorted(r["missing_assertions"]) == ["cli_exec：pay-test", "ui_hard：pay-button"], "verdict 行 %r 被当成实跑记录：%r" % (s, r))
    p = fulltest_cmd(R, "check", EV, "--round", "tok-tier", "--must-walk", MW_T01)
    chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "机械断言没有实跑记录或对应证据" in p.stdout, "check 认了 verdict 行 %r：%s%s" % (s, p.stdout, p.stderr))
for s in ("过，退出 0", "已实跑，主流程走完", "过，截图留证", "rc=0 PASS", "过了", "通过"):
    write(EV, "verdict", NO_ASSERT + "cli_exec：" + s + "\nui_hard：" + s + "\n")
    r = fulltest.verify_must_walk(EV, MW_T01, root=R)
    chk(r["ok"] is True and r["missing_assertions"] == [], "verdict 行 %r 是实跑记录却被拦：%r" % (s, r))
    p = fulltest_cmd(R, "check", EV, "--round", "tok-tier", "--must-walk", MW_T01)
    chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "check 没认 verdict 行 %r：%s%s" % (s, p.stdout, p.stderr))
chk(fulltest.assertion_in_verdict("cli_exec：过，退出 0\n", "cli_exec", "pay-test") and not fulltest.assertion_in_verdict("cli_exec：跳过\n", "cli_exec", "pay-test")
    and not fulltest.assertion_in_verdict("cli_exec：完成情况见附件\n", "cli_exec", "pay-test"), "assertion_in_verdict 没走 line_proves_pass")
# 两处判法是同一个函数：同一行喂给两边结论一致
for s in ("cli_exec：过，退出 0", "cli_exec：完成情况见附件", "rc=0 PASS", "成功与否详见附件", "rc=1 FAIL"):
    chk(fulltest.line_proves_pass(s) == fulltest.assertion_in_verdict("cli_exec：" + s + "\n", "cli_exec", "pay-test"), "verdict 行和 line_proves_pass 结论不一致（%r）" % s)
write(EV, "verdict", verdict_ok)
# #238：line_proves_pass 不再把合法通过日志误判为 False（零错误/空错误 JSON 字段、零计数统计、能力名里的 失败/报错、
# 核验通过/验证通过/检查通过、EXIT:0/exit=0），同时守住对称缺口（EXIT:1 冒号/等号、复数 errors/failures、未核验通过 等）
# 负向核对（#238）：撤掉零错误/空错误/场景短语剔除，HTTP 200 ...、0 failed、ui_hard 等正例必红；
# 撤掉 EXIT:0/核验通过 正向补充，EXIT:0、视觉证据核验通过 正例必红；
# 撤掉 EXIT:1 冒号/等号否定或复数 errors/failures 否定，EXIT:1 PASS、1 errors、2 failures 负例必红。
# 返工 F1/F2：零通过/零成功计数（0 failed, 0 passed、0 失败, 0 通过、Tests: 0 failed, 0 passed、0 passed、0 通过、0 项通过）
# 和「不是/并非/绝非 + 核验/验证/检查 + 通过」判 False；退出码 0 紧跟正向词（rc=0 PASS、exit 0 ok、exit 0 passed、退出 0 通过）照旧判 True。
# 负向核对（F1/F2）：去掉零通过否定，0 failed, 0 passed 等必红；去掉退出码前缀豁免，rc=0 PASS、exit 0 passed、退出 0 通过 必红；
# 去掉「不是/并非/绝非」否定前导，不是核验通过、并非验证通过、不是通过 必红。
T238_POS = [
    'HTTP 200 {"ok": true, "data": {}, "error": null}',
    '视觉证据核验通过：双宽截图齐（桌面 1440 / 移动 390），measure 无卡点',
    '设计冻结核验通过：checkout',
    'EXIT:0', 'exit=0',
    'gate verify 退出 0，0 卡点、0 报错',
    '0 failed, 12 passed', '0 errors, 5 passed',
    'ui_hard：过 + 审批失败回滚已实拍',
    'restart_persist：过 + 开关失败回滚单测通过',
    'rc=0 PASS', 'exit 0 ok', 'exit 0 passed', '退出 0 通过',
]
T238_NEG = [
    'HTTP 500 {"ok": false, "error": "boom"}',
    'HTTP 200 {"ok": false, "error": null}',
    '1 failed, 10 passed', '10 failed, 10 passed',
    '1 errors, 10 passed', '2 failures, 5 passed',
    '10 报错，退出 0',
    'EXIT:1', 'EXIT:1 PASS', 'exit=1 ok',
    '跳过未跑', '未核验通过', '核验未通过',
    '不是核验通过', '并非验证通过', '不是通过',
    '审批失败回滚失败', '开关失败回滚：跳过', '失败回滚', '0 报错',
    '测试通过。', '四维全过',
    '0 failed, 0 passed', '0 失败, 0 通过', 'Tests: 0 failed, 0 passed', '0 passed', '0 通过', '0 项通过',
]
for s in T238_POS:
    chk(fulltest.line_proves_pass(s), "#238 正例被误判 False：%r" % s)
for s in T238_NEG:
    chk(not fulltest.line_proves_pass(s), "#238 负例被误判 True：%r" % s)
# 证据正文侧：#238 正负行分别写进 cli_exec 证据文件，verify_must_walk 与 check 端到端结论一致
put_t01("$ pay-test\nrc=0 PASS\n", PNG)
for s in T238_POS + T238_NEG:
    put_t01(s + "\n", PNG)
    want = s in T238_POS
    r = fulltest.verify_must_walk(EVT, MW_T01, root=R)
    chk(r["ok"] is want, "#238 证据正文 verify_must_walk（%r）：ok=%r 原因=%r，应为 %s" % (s, r["ok"], r["reasons"], want))
    p = fulltest_cmd(R, "check", EVT, "--round", "tok-tier", "--must-walk", MW_T01)
    if want:
        chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "#238 证据正文 check 没认正例（%r）：%s%s" % (s, p.stdout, p.stderr))
    else:
        chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout, "#238 证据正文 check 认了负例（%r）：%s%s" % (s, p.stdout, p.stderr))
put_t01(None, None)
# verdict 行侧：只靠 cli_exec 断言行，同样跑 verify_must_walk 与 check 端到端
for s in T238_POS + T238_NEG:
    write(EV, "verdict", NO_ASSERT + "cli_exec：" + s + "\nui_hard：过，截图留证\n")
    want = s in T238_POS
    r = fulltest.verify_must_walk(EV, MW_T01, root=R)
    chk(r["ok"] is want, "#238 verdict 行 verify_must_walk（%r）：ok=%r 原因=%r，应为 %s" % (s, r["ok"], r["reasons"], want))
    p = fulltest_cmd(R, "check", EV, "--round", "tok-tier", "--must-walk", MW_T01)
    if want:
        chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "#238 verdict 行 check 没认正例（%r）：%s%s" % (s, p.stdout, p.stderr))
    else:
        chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout, "#238 verdict 行 check 认了负例（%r）：%s%s" % (s, p.stdout, p.stderr))
write(EV, "verdict", verdict_ok)
# 返工第 2 轮：scripts/fulltest.py 的可执行位（100755）不能丢——test -x、不经 python3 直接跑 --help 退 0、git 里记的也得是 100755
# （git 里查不到这份文件——不是 git 仓、没被跟踪——就没法看，跳过；负向核对：chmod -x scripts/fulltest.py，前两条红；git update-index --chmod=-x，第三条红）
FT_PY = os.path.join(H, "scripts/fulltest.py")
chk(os.access(FT_PY, os.X_OK), "scripts/fulltest.py 没有可执行位（test -x 不过）")
p = run(FT_PY, "--help", ok=False)
chk(p.returncode == 0 and "check" in p.stdout and "status" in p.stdout, "直接跑 scripts/fulltest.py --help 没退 0：rc=%s %s%s" % (p.returncode, p.stdout[-200:], p.stderr[-200:]))
p = run("git", "-C", H, "ls-files", "-s", "scripts/fulltest.py", ok=False)
chk(p.returncode != 0 or not p.stdout.strip() or p.stdout.startswith("100755 "), "git 里 scripts/fulltest.py 不是 100755：%r" % p.stdout)

# v014 发版前体验 T02：空清单（没写档位、L2/L3 被清空）拦，doc_only / 显式 L1 的空清单放行；清单被删，要求了清单的（require_exists、CLI 点名、任务书提到）拦，没要求的旧活放行
# （负向核对：verify_must_walk 不加空清单判断、不认 require_exists，cmd_check 不看任务书，红）
for name, body in (("empty", '{"schema":1,"maps":[],"assertions":[]}'), ("l3", '{"schema":1,"tier":"L3","maps":[],"assertions":[]}'),
                  ("l2", '{"schema":1,"tier":"L2","maps":[],"assertions":[]}'), ("l1", "l1"), ("doc", "doc")):
    path = os.path.join(BASE, "must-walk-" + name + ".json")
    if body == "l1":
        body = json.dumps(dict(mw1, maps=[], assertions=[]), ensure_ascii=False)   # fac fulltest 真生成过的 L1 清单（doc_only 可能是 false）
    if body == "doc":
        body = '{"schema":1,"tier":"L1","maps":[],"assertions":[],"doc_only":true}'
    write(BASE, "must-walk-" + name + ".json", body)
    r = fulltest.verify_must_walk(EV, path, root=R)
    want = name in ("l1", "doc")
    chk(r["ok"] is want, "空清单 %s：ok=%r 原因=%r，应为 ok=%s" % (name, r["ok"], r["reasons"], want))
    if not want:
        chk("都是空的" in r["reasons"][0] and "fail-closed" in r["reasons"][0], "空清单 %s 没说明按 fail-closed 拦：%r" % (name, r["reasons"]))
GONE = os.path.join(BASE, "gone", "must-walk.json")
# 返工 F2：L2/L3 的必走地图被清空（只剩机械断言、或地图只剩空白项）也拦，同一批断言在 L1 清单里照旧过；
# doc_only 的 L2 空地图、带地图的完整 L2 清单放行（负向核对：去掉「必走地图是空的」那条判断，L2/L3 两条红）
# 返工第 2 轮：空 maps 只看一条——不是 doc_only 也不是显式 L1 就拦，没写档位但留着断言的照样拦；档位不是 L1/L2/L3（小写 l2、空串、L9、非字符串）直接拦，带着地图也拦
# （负向核对：verify_must_walk 的空 maps 条件退回 and not assertions、档位检查拿掉，notier-nomaps、lower-maps 那几条红）
pay_asserts = [{"cli_exec": "pay-test"}, {"ui_hard": "pay-button"}]
put_t01("$ pay-test\nrc=0 PASS\n", PNG)
NOMAPS_WHY, TIER_WHY = "必走地图是空的", "档位不对"
for name, body, want, why in (
    ("l2-nomaps", json.dumps({"schema": 1, "tier": "L2", "maps": [], "assertions": pay_asserts}), False, NOMAPS_WHY),
    ("l3-nomaps", json.dumps({"schema": 1, "tier": "L3", "maps": ["  "], "assertions": pay_asserts}), False, NOMAPS_WHY),
    ("notier-nomaps", json.dumps({"schema": 1, "maps": [], "assertions": pay_asserts}), False, NOMAPS_WHY),
    ("l3-nomaps-noassert", json.dumps({"schema": 1, "tier": "L3", "maps": [], "assertions": []}), False, "都是空的"),
    ("lower-nomaps", json.dumps({"schema": 1, "tier": "l2", "maps": [], "assertions": pay_asserts}), False, TIER_WHY),
    ("blank-nomaps", json.dumps({"schema": 1, "tier": "", "maps": [], "assertions": pay_asserts}), False, TIER_WHY),
    ("l9-nomaps", json.dumps({"schema": 1, "tier": "L9", "maps": [], "assertions": pay_asserts}), False, TIER_WHY),
    ("lower-maps", json.dumps({"schema": 1, "tier": "l2", "maps": [pay_map], "assertions": pay_asserts}), False, TIER_WHY),
    ("list-tier", json.dumps({"schema": 1, "tier": ["L2"], "maps": [pay_map], "assertions": pay_asserts}), False, TIER_WHY),
    ("l1-nomaps", json.dumps({"schema": 1, "tier": "L1", "maps": [], "assertions": pay_asserts}), True, ""),
    ("l2-doc-nomaps", '{"schema":1,"tier":"L2","maps":[],"assertions":[],"doc_only":true}', True, ""),
    ("notier-doc-nomaps", '{"schema":1,"maps":[],"assertions":[],"doc_only":true}', True, ""),
):
    path = os.path.join(BASE, "must-walk-" + name + ".json")
    write(BASE, "must-walk-" + name + ".json", body)
    r = fulltest.verify_must_walk(EVT, path, root=R)
    chk(r["ok"] is want, "必走地图为空 %s：ok=%r 原因=%r，应为 ok=%s" % (name, r["ok"], r["reasons"], want))
    if not want:
        chk(why in r["reasons"][0] and "fail-closed" in r["reasons"][0], "必走地图为空 %s 没说明按 fail-closed 拦（要有「%s」）：%r" % (name, why, r["reasons"]))
        if why == NOMAPS_WHY:
            chk("机械断言代替不了" in r["reasons"][0], "必走地图为空 %s 没说机械断言代替不了：%r" % (name, r["reasons"]))
        p = fulltest_cmd(R, "check", EVT, "--round", "tok-tier", "--must-walk", path)
        chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and why in p.stdout and "fail-closed" in p.stdout, "check 认了 %s 清单：%s%s" % (name, p.stdout, p.stderr))
chk(fulltest.verify_must_walk(EVT, MW_T01, root=R)["ok"] is True, "带地图的完整 L2 清单被拦了")
p = fulltest_cmd(R, "check", EVT, "--round", "tok-tier", "--must-walk", os.path.join(BASE, "must-walk-l2-nomaps.json"))
chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "必走地图是空的" in p.stdout and "fail-closed" in p.stdout, "check 认了没有必走地图的 L2 清单：%s%s" % (p.stdout, p.stderr))
p = fulltest_cmd(R, "check", EVT, "--round", "tok-tier", "--must-walk", os.path.join(BASE, "must-walk-l1-nomaps.json"))
chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "check 没放过没有必走地图的 L1 清单：%s%s" % (p.stdout, p.stderr))
chk(fulltest.verify_must_walk(EV, GONE, root=R)["ok"] is True, "没要求清单的旧活被清单缺失拦了")
r = fulltest.verify_must_walk(EV, GONE, root=R, require_exists=True)
chk(r["ok"] is False and "must-walk.json 已缺失，按 fail-closed 拦截" in r["reasons"][0], "require_exists 清单缺失没拦：%r" % r)
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", R, "verify-must-walk", EV, "--must-walk", GONE, "--json", ok=False)
bad = json.loads(p.stdout) if p.stdout.strip() else {}
chk(p.returncode != 0 and bad.get("ok") is False and "must-walk.json 已缺失，按 fail-closed 拦截" in " ".join(bad.get("reasons", [])),
    "CLI 点名的清单不在没拦：%s%s" % (p.stdout, p.stderr))
p = fulltest_cmd(R, "check", EV, "--round", "tok-tier", "--must-walk", GONE)
chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "must-walk.json 已缺失，按 fail-closed 拦截" in p.stdout, "check --must-walk 点名的清单不在没降级：%s%s" % (p.stdout, p.stderr))
# R 跑过 fac fulltest --dry-run：任务书里写着 must-walk.json。清单在 → VERIFIED；删掉 → INCONCLUSIVE 并点名清单缺失
chk("must-walk.json" in open(os.path.join(R, "_tmp/factory/fulltest/brief.md"), encoding="utf-8").read(), "夹具任务书没提到 must-walk.json")
p = fulltest_cmd(R, "check", EV, "--round", "tok-tier")
chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "任务书要求清单、清单在，该 VERIFIED：%s%s" % (p.stdout, p.stderr))
p = fulltest_cmd(R, "check", EV, "--round", "tok-tier", "--must-walk", os.path.join(BASE, "must-walk-empty.json"))
chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "都是空的" in p.stdout, "check 认了空清单：%s%s" % (p.stdout, p.stderr))
os.rename(mw2_path, mw2_path + ".keep")
try:
    p = fulltest_cmd(R, "check", EV, "--round", "tok-tier")
    chk(p.returncode != 0 and "完整测试核验：INCONCLUSIVE" in p.stdout and "must-walk.json 已缺失，按 fail-closed 拦截" in p.stdout and "（不过）" in p.stdout,
        "任务书要求清单、清单被删，没降 INCONCLUSIVE：%s%s" % (p.stdout, p.stderr))
finally:
    os.rename(mw2_path + ".keep", mw2_path)
# 旧活：没清单、任务书也没提 → 照旧 VERIFIED
OLD = tempfile.mkdtemp(prefix="ftold-", dir=BASE)
write(OLD, ".factory/config", "FAC_UI=no\n")
p = fulltest_cmd(OLD, "check", EV, "--round", "tok-tier")
chk(p.returncode == 0 and "完整测试核验：VERIFIED" in p.stdout, "没有清单也没要求清单的旧活被拦了：%s%s" % (p.stdout, p.stderr))

# v014 发版前体验 T03：不在 git 仓库里跑 gate/status 明说“不是 git 仓库”并带检查路径、退 2，不再误报没有 VERIFIED 水位线；git 仓里照旧
# （负向核对：cmd_gate / cmd_status 不检 is_git_repo，gate 退 1 报水位线，红）
NG = os.path.join(BASE, "non-git"); os.makedirs(NG, exist_ok=True)
chk(fulltest.is_git_repo(NG) is False and fulltest.is_git_repo(R) is True and fulltest.is_git_repo(os.path.join(R, "src")) is True,
    "is_git_repo 判错")
for sub in (["gate", "--sha", "HEAD", "--tier", "auto"], ["gate", "--sha", "HEAD", "--tier", "L3"], ["status"], ["status", "--json"]):
    p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", NG, *sub, ok=False)
    chk(p.returncode == 2 and "不是 git 仓库" in p.stderr and NG in p.stderr and "水位线" not in p.stderr and "没有记录" not in p.stdout,
        "非 git 目录 %s 没明说：%s%s" % (" ".join(sub), p.stdout, p.stderr))
rc, why = fulltest.cmd_gate(NG, "HEAD", tier="auto")
chk(rc == 2 and "不是 git 仓库" in why and NG in why, "cmd_gate 非 git 仓库：%r %r" % (rc, why))
EMPTYG = tempfile.mkdtemp(prefix="ftgit-", dir=BASE)
run("git", "init", "-q", cwd=EMPTYG)
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", EMPTYG, "status", ok=False)
chk(p.returncode == 1 and "未通过（没有记录）" in p.stdout and "不是 git 仓库" not in p.stderr, "git 仓没记录的 status 变了：%s%s" % (p.stdout, p.stderr))
p = run("python3", os.path.join(H, "scripts/fulltest.py"), "--root", os.path.join(R, "src"), "gate", "--sha", git(R, "rev-parse", "HEAD"), "--tier", "L3", ok=False)
chk(p.returncode == 1 and "不是 git 仓库" not in p.stderr, "仓库子目录里跑 gate 被当成非 git：%s%s" % (p.stdout, p.stderr))

import flow
est = []
for fp in glob.glob(os.path.join(H, ".agents/skills/verify-factory/features/*.md")):
    for block in re.findall(r"```[^\n]*\n(.*?)```", open(fp, encoding="utf-8").read(), re.S):
        est += [(fp, x.strip()) for x in block.splitlines() if x.startswith("预估：")]
bad_est = [(fp, x) for fp, x in est if flow.parse_estimate(x[3:])[2]]
chk(est and not bad_est, "验收功能地图 fenced 样例的预估行不合法：%r" % bad_est)
chk(flow.parse_estimate("10 行")[0] is None and flow.parse_estimate("10 行")[2], "parse_estimate 把“预估：10 行”放行了")
print("fulltest-tier ok")
PYFTTIER
r=$?; [ $r = 0 ] || cat "$T/fttier.out"
ok "#157 fulltest 分级：L1/L2/L3 dry-run 落 must-walk.json（graph 接缝、缺兄弟仓写 must-real）；跳过必走地图强制降级；全走到记 11 列且兼容旧 8 列；gate --tier auto/waterline 检出【无回执直推】、纯文档不误拦、补异族回执核销" $r

# 返工 F1/F5：scripts/release 首次调用 skill_links_check 就核出缺失软链并退出；health --drop 缺参、trial 多余参数文案干净；install.mjs 交互前先展示安装命令
cd "$T/r" || exit 2
hbad=""
for hd in "" "dj"; do
  if [ -n "$hd" ]; then ho="$(bash "$F" health --drop "$hd" 2>&1)"; else ho="$(bash "$F" health --drop 2>&1)"; fi
  hr=$?
  { [ "$hr" = 2 ] && has "$ho" '写清活名和工人：fac health --drop <活名> <工人>' && ! has "$ho" 'scripts/fac:' && ! has "$ho" 'unbound variable' && ! has "$ho" 'parameter'; } || hbad="$hbad [$hd:$hr:$ho]"
done
[ -z "$hbad" ]; ok "fac health --drop 缺参：干净提示“写清活名和工人：fac health --drop <活名> <工人>”并退 2，不暴露 bash 行号/未绑定变量 $hbad" $?
to="$(bash "$F" trial 0.15 extra 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'fac trial 只收一个版本号：fac trial <版本>' && ! has "$to" 'scripts/fac:'; ok "fac trial 多余参数：不静默忽略，明确只收一个版本号并退 2" $?
RG="$T/relgate"; rm -rf "$RG"; mkdir -p "$RG"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp .) | tar -x -C "$RG"
rm -f "$RG/.agent/skills/split-factory"
(cd "$RG" && bash scripts/release > "$T/relgate1" 2>&1); rl1=$?
[ "$rl1" != 0 ] && has "$(cat "$T/relgate1")" 'skill_links_check：缺少 .agent/skills/split-factory' && has "$(cat "$T/relgate1")" 'skill_links_check 失败'; rl2=$?
ln -s ../../.agents/skills/split-factory "$RG/.agent/skills/split-factory"
(cd "$RG" && bash scripts/release > "$T/relgate2" 2>&1); rl3=$?
[ "$rl3" != 0 ] && ! has "$(cat "$T/relgate2")" 'skill_links_check'; rl4=$?
[ "$rl2$rl4" = 00 ]; rlr=$?
[ "$rlr" = 0 ] || { echo "--release 软链硬闸 $rl1/$rl2/$rl3/$rl4--"; cat "$T/relgate1" "$T/relgate2" 2>/dev/null; }
ok "scripts/release 首次调用 skill_links_check 就核出缺失相对软链并退出（不因嵌套/重复定义放过）；软链齐全时不报 skill_links_check" $rlr
ICG="$T/instcg"; IB="$T/instcg.git"; rm -rf "$ICG" "$IB" "$T/instcg-home" "$T/instcg-xdg" "$T/instcg-fac" "$T/instcg-cc"
git init -q --bare "$IB"; git clone -q "$IB" "$ICG" 2>/dev/null
(cd "$ICG" && echo x > x && git add x && git -c user.name=t -c user.email=t@example.invalid commit -qm x && git tag v9.9.9 && git push -q origin HEAD:main --tags)
NCG2="$T/nocg2b"; rm -rf "$NCG2"; mkdir -p "$NCG2" "$T/instcg-home" "$T/instcg-xdg" "$T/instcg-fac" "$T/instcg-cc"
ifs_save="$IFS"; IFS=:
for d in $PATH; do [ -d "$d" ] || continue; for f in "$d"/*; do [ -f "$f" ] && [ -x "$f" ] || continue; b="${f##*/}"; case "$b" in codegraph|spannercg) continue;; esac; [ -e "$NCG2/$b" ] && continue; ln -s "$f" "$NCG2/$b" 2>/dev/null || :; done; done
IFS="$ifs_save"
python3 - "$H/scripts/install.mjs" "$T" "$IB" "$NCG2" "$T/instcg.out" <<'PYCG2B'
import os, pty, select, subprocess, sys, time
install, base, repo, nocg, out = sys.argv[1:6]
m, s = pty.openpty()
env = dict(os.environ, HOME=os.path.join(base, "instcg-home"), XDG_CONFIG_HOME=os.path.join(base, "instcg-xdg"),
           FAC_HOME=os.path.join(base, "instcg-fac"), CLAUDE_CONFIG_DIR=os.path.join(base, "instcg-cc"),
           FACTORY_REPO="file://" + repo, PATH=nocg)
for k in ("FAC_NONINTERACTIVE", "FAC_INSTALL_CODEGRAPH", "FAC_CODEGRAPH"):
    env.pop(k, None)
p = subprocess.Popen(["node", install], stdin=s, stdout=s, stderr=s, cwd=base, env=env, close_fds=True)
os.close(s)
os.write(m, b"n\n")
buf = b""
deadline = time.time() + 60
while time.time() < deadline:
    r, _, _ = select.select([m], [], [], 0.2)
    if r:
        try:
            d = os.read(m, 4096)
        except OSError:
            break
        if not d:
            break
        buf += d
    elif p.poll() is not None:
        break
if p.poll() is None:
    p.kill()
rc = p.wait()
os.close(m)
open(out, "wb").write(buf)
sys.exit(0 if rc == 0 else 2)
PYCG2B
icrc=$?
iout="$(cat "$T/instcg.out")"
iline() { printf '%s\n' "$iout" | grep -nF -- "$1" | head -1 | cut -d: -f1; }
icmd="$(iline '安装 / Install:')"; icurl="$(iline 'curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh')"; ioff="$(iline 'FAC_CODEGRAPH=off')"; iprm="$(iline '是否现在完成本机全局 CodeGraph 配置')"
[ "$icrc" = 0 ] && [ -n "$icmd" ] && [ -n "$icurl" ] && [ -n "$ioff" ] && [ -n "$iprm" ] && [ "$icmd" -lt "$iprm" ] && [ "$icurl" -lt "$iprm" ] && [ "$ioff" -lt "$iprm" ]; ic_ok=$?
[ "$ic_ok" = 0 ] || { echo "--install.mjs 交互前命令 icrc=$icrc cmd=$icmd url=$icurl off=$ioff prompt=$iprm--"; head -30 "$T/instcg.out" 2>/dev/null; }
ok "install.mjs 交互问 [y/N] 前先展示安装命令与来源（安装/Install、官方 curl 命令、FAC_CODEGRAPH=off），再出提示" $ic_ok
