echo "== 体检和放行"
git init -q "$T/p"; pushd "$T/p" >/dev/null; printf '_tmp/\n' > .gitignore; echo MIT > LICENSE; { echo '[图](没有.png)'; head -c 900 /dev/zero | tr '\0' a; } > README.md
echo '{"name":"p","version":"1.0.0","description":"d","license":"MIT","repository":"x","main":"没有.js"}' > package.json; echo 'x=1' > i.js; git add -A; git commit -qm a
bash "$F" repo > "$T/o"; r=$?; [ $r -ne 0 ] && has "$(cat "$T/o")" '没有.png' && has "$(cat "$T/o")" 'main → 没有.js'; ok "体检查得出死链接和坏入口" $?
echo "k=npm_$(head -c 36 /dev/zero | tr '\0' b)" >> i.js; git commit -qam b; bash "$F" repo > "$T/o"; has "$(cat "$T/o")" '[密钥] i.js'; ok "体检查得出密钥" $?
echo 'x=1' > i.js; sed 1d README.md > "$T/r1" && mv "$T/r1" README.md; sed 's/没有.js/i.js/' package.json > "$T/p1" && mv "$T/p1" package.json; git commit -qam c; bash "$F" repo >/dev/null; ok "改好了体检就过" $?
bash "$F" ready > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 还差外人审; ok "没有外人审不放行" $?
mkdir -p _tmp/factory/rel; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：NO' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" "结论是：NO"; ok "外人判 NO 就不放行" $?
FAKE_SAY='**结论：YES**' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; ok "外人判 YES 就放行" $?
has "$(cat "$T/o")" '没做过发版前体验'; ok "没排版本也没做过体验的，放行时提醒一句" $?
# 发版前条件没兑现：ready 拦并列出哪几条、怎么兑现；空格理由拒且清单不动；兑现后放行（负向核对：空格真跑并 cmp 清单）
grep -qxF '.factory/' .git/info/exclude || echo .factory/ >> .git/info/exclude; mkdir -p .factory _tmp/factory
printf '| 版本 | 状态 |\n|---|---|\n| v1 | 在做 |\n' > .factory/versions.md
printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" factory/rel 7 发版前看一眼 欠着 > _tmp/factory/release-v1.tsv
bash "$F" ready rel > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '这一版的发版前条件还没兑现' && has "$(cat "$T/o")" 发版前看一眼 && has "$(cat "$T/o")" 'fac hold factory/rel --done'; b=$?
cp _tmp/factory/release-v1.tsv "$T/rv.bak"; bash "$F" hold factory/rel --done '发版前看一眼 →    → 做到' > "$T/o" 2>&1 && c=1 || c=0; cmp -s "$T/rv.bak" _tmp/factory/release-v1.tsv; d=$?
bash "$F" hold factory/rel --done '发版前看一眼 → 装上看过 → 做到' > "$T/o" 2>&1; e=$?; grep -q 已兑现 _tmp/factory/release-v1.tsv; f=$?
FAC_NO_TRIAL=急 bash "$F" ready rel > "$T/o" 2>&1; g=$?
[ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ]; ok "发版前条件没兑现 ready 拦并列出哪几条、怎么兑现；空格理由拒且清单不动；兑现后放行（${a}${b}${c}${d}${e}${f}${g}）" $?
# 换版后旧清单里没兑现的照样算：当前版没欠的，旧清单欠着 health 也列、ready 也拦；没版本号时 ready 也看（负向核对：只扫当前版，两条都过，红）
printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" factory/oldrel 8 旧版欠着 欠着 > _tmp/factory/release-v0.tsv
printf '| 版本 | 状态 |\n|---|---|\n| v1 | 已发 |\n| v2 | 在做 |\n' > .factory/versions.md
bash "$F" health --holds --release > "$T/o" 2>&1; has "$(cat "$T/o")" '还欠的发版前条件（v0）：factory/oldrel（PR 8）：旧版欠着'; a=$?
bash "$F" health > "$T/o0" 2>&1; has "$(cat "$T/o0")" '发版前核对：'; a2=$?
bash "$F" ready rel > "$T/o" 2>&1; b=$?; has "$(cat "$T/o")" '发版前条件还没兑现' && has "$(cat "$T/o")" 旧版欠着; c=$?
rm -f .factory/versions.md
bash "$F" ready rel > "$T/o" 2>&1; d=$?; has "$(cat "$T/o")" 旧版欠着; e=$?
[ $a = 0 ] && [ $a2 = 0 ] && [ $b -ne 0 ] && [ $c = 0 ] && [ $d -ne 0 ] && [ $e = 0 ]; ok "换版后旧清单里没兑现的照样算：health 默认报发版前核对计数、--holds --release 列所有清单，ready 换版后、没版本号时都拦" $?
rm -f _tmp/factory/release-v0.tsv _tmp/factory/release-v1.tsv .factory/versions.md
mkdir -p .factory; printf '| 版本 | 状态 |\n|---|---|\n| v1 | 在做 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; FAC_NO_TRIAL=急 bash "$F" ready rel >/dev/null 2>&1; [ $? = 0 ] && [ $a -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v1 还没过'; ok "有版本规划的，发版前体验没过不放行" $?
printf '%s\t%s\t%s\t%s\t%s\n' x factory/rel 7 真机看一眼 欠着 > _tmp/factory/release-v1.tsv
bash "$F" ready rel --beta > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '转正式版前要补：发版前体验 v1' && has "$(cat "$T/o")" 真机看一眼; b=$?; [ "$(tail -1 _tmp/factory/ready.tsv | cut -f4)" = 测试版 ]; c=$?; bash "$F" ready rel > "$T/o" 2>&1; d=$?
mkdir -p _tmp/factory/relb; cp _tmp/factory/rel/brief.md _tmp/factory/relb/; FAKE_SAY='结论：NO' bash "$F" run engb relb "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready relb --beta > "$T/o" 2>&1; e=$?; has "$(cat "$T/o")" '结论是：NO'; f=$?
# 另一家对这个提交验过 VERIFIED 的也放行；验的是别的提交、自己验自己的不算（负向核对：ready 不看 accept.tsv，g 红；不比提交号，f 红）
printf 'z\t%s\tengb\tenga\t0\tVERIFIED\t3\te\tk\n' 别的提交 > _tmp/factory/relb/accept.tsv; bash "$F" ready relb --beta >/dev/null 2>&1 && f=1
printf 'z\t%s\tenga\tenga\t0\tVERIFIED\t3\te\tk\n' "$(git rev-parse HEAD)" > _tmp/factory/relb/accept.tsv; bash "$F" ready relb --beta >/dev/null 2>&1 && f=1
printf 'z\t%s\tengb\tenga\t0\tVERIFIED\t3\te\tk\n' "$(git rev-parse HEAD)" > _tmp/factory/relb/accept.tsv; bash "$F" ready relb --beta > "$T/o" 2>&1; g=$?; bash "$F" ready relb >/dev/null 2>&1 && f=1
for x in 'engb\tenga\t1\tVERIFIED\t3' 'engb\tenga\t0\tVERIFIED\t0' 'enga-cloud\tenga\t0\tVERIFIED\t3'; do printf "z\t$(git rev-parse HEAD)\t$x\te\tk\n" > _tmp/factory/relb/accept.tsv; bash "$F" ready relb --beta >/dev/null 2>&1 && f=1; done   # 没跑完的、没证据的、同一家换了个档的，都不算
rm -f _tmp/factory/relb/accept.tsv _tmp/factory/release-v1.tsv
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d -ne 0 ] && [ $e -ne 0 ] && [ $f = 0 ] && [ $g = 0 ]; ok "发测试版（ready --beta）：体验和发版前条件只提醒、照放行、记成测试版；不带 --beta 照拦；外人判 NO 一样不放行，另一家对这个提交验过 VERIFIED 的放行（${a}${b}${c}${d}${e}${f}${g}）" $?
printf '| 版本 | 状态 |\n|---|---|\n| v1 | 已发 |\n| v2 | 没开始，在做准备 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; printf '| v3 | 在做 |\n| v4 | 在做 |\n' >> .factory/versions.md; bash "$F" ready rel > "$T/o2" 2>&1; b=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && has "$(cat "$T/o")" '恰好一版' && has "$(cat "$T/o2")" 'v3 v4'; ok "版本规划里没有或有两版“在做”，都不放行" $?; rm -f .factory/versions.md
mkdir -p .factory/trial; printf '## 这版修\n| 编号 | 状态 |\n|---|---|\n| T1 | 待修 |\n' > .factory/trial/v9.md; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v9'; ok "没有版本规划、做过体验的，体验没过也不放行" $?; rm -rf .factory
echo b >> i.js; git commit -qam d; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 不是现在这个提交; ok "审完又改过要重审" $?
# 发版放行也过验收闸：分支相对主线还有改动就要 VERIFIED 回执，旧绕口不放行；用户本人原话开回执的正路还在（负向核对：ready 不查回执，前两条放行，红）
echo 0.0.1 > VERSION; git add VERSION; git commit -qm 版本号; git init -q --bare "$T/rel.git"; git remote add origin "$T/rel.git"; git push -q origin HEAD:main; git fetch -q origin
git checkout -qb relx; echo c >> i.js; git commit -qam e
mkdir -p _tmp/factory/relx; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/relx/brief.md
FAKE_SAY='结论：YES' bash "$F" run engb relx "$PWD" 60 审查 >/dev/null 2>&1
bash "$F" ready relx > "$T/o" 2>&1; a=$?; oa="$(cat "$T/o")"
FAC_NO_ACCEPT=理由 bash "$F" ready relx > "$T/o" 2>&1; b=$?; ob="$(cat "$T/o")"
bash "$F" receipt "$PWD" --user 我试过 >/dev/null 2>&1; c=$?
bash "$F" ready relx > "$T/o" 2>&1; d=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && has "$oa" '发版放行也要有这份改动的 VERIFIED 回执' && has "$ob" '这个口子关了' && has "$ob" 'VERIFIED 回执' && [ $c = 0 ] && [ $d = 0 ]; r=$?
[ $r = 0 ] || { echo "--ready验收闸 $a/$b/$c/$d--"; cat "$T/o"; git branch --show-current; ls _tmp/factory/receipts 2>&1; cat _tmp/factory/receipts/v2-* 2>&1; python3 "$H/scripts/receiptid.py" . '' 2>&1 | cat -v; }
ok "发版放行也要 VERIFIED 回执：旧口子不放行，用户本人原话开回执后放行" $r
# ready 从连着的工作树里跑也查这棵树，不看主检出（负向核对：照 $ROOT 算，主检出没改动，这条直接放过，红）
git worktree add -q -b relw "$T/relw" relx; echo w >> "$T/relw/i.js"; git -C "$T/relw" commit -qam w
mkdir -p _tmp/factory/relw; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git -C "$T/relw" rev-parse HEAD)" > _tmp/factory/relw/brief.md
FAKE_SAY='结论：YES' bash "$F" run engb relw "$T/relw" 60 审查 >/dev/null 2>&1
(cd "$T/relw" && bash "$F" ready relw) > "$T/o" 2>&1; a=$?; oa="$(cat "$T/o")"
[ $a -ne 0 ] && has "$oa" 'VERIFIED 回执'; ok "发版放行从工作树里跑也查这棵树的回执" $?
git worktree remove --force "$T/relw"; git branch -qD relw; rm -rf _tmp/factory/relw
# 发版分支按段认：验过的修复后面跟升版本号、再把主线合进来，都有着落就放行；中间夹一件没验过的照拦并点名（负向核对：只认整段一张回执，第一条红）
rn=0; rdy() { rn=$((rn+1)); mkdir -p _tmp/factory/relm$rn; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/relm$rn/brief.md; FAKE_SAY='结论：YES' FAC_EXTRA_REVIEW=自检 bash "$F" run engb relm$rn "$PWD" 60 审查 > "$T/rdy" 2>&1; bash "$F" ready relm$rn > "$T/o" 2>&1; }
git checkout -qb relm relx; echo 0.0.9 > VERSION; git commit -qam 升版本; rdy; a=$?
git checkout -qb relo origin/main; echo o > other.js; git add other.js; git commit -qm 主线别的活; git push -q origin HEAD:main; git fetch -q origin; git checkout -q relm; git merge -q --no-edit origin/main; rdy; b=$?
echo n > new.js; git add new.js; git commit -qm 夹带一件; echo 0.1.0 > VERSION; git commit -qam 再升版本; rdy; c=$?; oc="$(cat "$T/o")"
[ $a = 0 ] && [ $b = 0 ] && [ $c -ne 0 ] && has "$oc" '夹带一件 没验过'; r=$?; [ $r = 0 ] || { echo "--分段 $a/$b/$c--"; printf '%s\n' "$oc"; tail -15 "$T/rdy"; }
ok "发版分支按段认回执：验过的修复加升版本号、合进主线都放行；夹一件没验的照拦并点名" $r
# 发版按段认回执再核三处：合主线的提交里手动夹带一行代码的要拦；回执的上下文指纹改了（STALE）要拦；rev-list 没跑成算没着落，和“确实没有提交”分开；
# 40 件各有回执的 5 秒内认完，13 件合开一张回执的也认得出。直接把 fac 里那几个函数取出来跑（负向核对：base_merge 不比树，第一条红；receipt_state 不核上下文，第二条红；换回一段段都试的老算法，时间那条红）
rcvf() { awk -v names="receipts_cover receipt_single receipt_state receipt_parts receipt_ids base_merge" 'BEGIN{n=split(names,a," ")} !f{for(i=1;i<=n;i++) if(index($0,a[i]"() {")==1){f=1;break}} f{print; o+=gsub(/\{/,"{"); c+=gsub(/\}/,"}"); if(o==c){f=0;o=0;c=0}}' "$H/scripts/fac"; }
rcv() { (cd "$1" && FD="$PWD/_tmp/factory" HERE="$H/scripts" BASE="${2:-main}" bash -c "$(rcvf)
receipts_cover .; rc=\$?; echo \"rc=\$rc UNCOV=[\$UNCOV]\""); }
now() { python3 -c 'import time; print(int(time.time()*1000))'; }
git checkout -q -b relc relx; git merge -q --no-commit origin/main; echo 夹带一行 >> i.js; git add i.js; git commit -qm 合主线夹带
o="$(rcv . main)"; has "$o" 'rc=1' && has "$o" '合主线夹带'; a=$?
git checkout -q relx; rz="$(python3 "$H/scripts/receiptid.py" . 'origin/main...HEAD' | cut -d"$(printf '\037')" -f1)"; rf="_tmp/factory/receipts/v2-$rz"
cp "$rf" "$T/rf.bak" && awk 'BEGIN{FS=OFS="\t"} NR==1{$7="0"} {print}' "$T/rf.bak" > "$rf"; o="$(rcv . main)"; has "$o" 'rc=1'; b=$?
cp "$T/rf.bak" "$rf"; o="$(rcv . main)"; has "$o" 'rc=0 UNCOV=[]'; b2=$?
o="$(rcv . nosuch)"; has "$o" 'rc=1' && has "$o" '看不清'; c=$?
git checkout -q main; o="$(rcv . main)"; has "$o" 'rc=0 UNCOV=[]'; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $b2 = 0 ] && [ $c = 0 ] && [ $d = 0 ]; r=$?; [ $r = 0 ] || { echo "--认回执三处 $a/$b/$b2/$c/$d--"; }
ok "发版按段认回执：合主线的提交里夹带一行代码的拦并点名；回执上下文指纹改了（STALE）拦，改回去就认；rev-list 没跑成算没着落，确实没有提交才算都认得" $r
ls _tmp/factory/receipts/v2-* 2>/dev/null > "$T/rc.before"
git checkout -q -b relp origin/main; for i in $(seq 1 40); do echo "l$i" >> i.js; git commit -qam "p$i"; done
python3 - "$H" . _tmp/factory/receipts > "$T/rp40" 2>&1 <<'PY40'
import subprocess, sys, time
H, wt, rd = sys.argv[1:4]
cs = subprocess.check_output(["git", "-C", wt, "rev-list", "--reverse", "origin/main..HEAD"], text=True).split()
br = subprocess.check_output(["git", "-C", wt, "rev-parse", "--abbrev-ref", "HEAD"], text=True).strip().replace("/", "-")
out = subprocess.check_output([sys.executable, H + "/scripts/receiptid.py", "--each", wt], input="\n".join(c + "^.." + c for c in cs), text=True).strip().split("\n")
assert len(out) == len(cs)
first = subprocess.check_output([sys.executable, H + "/scripts/receiptid.py", wt, cs[0] + "^.." + cs[0]], text=True).strip()
assert first == out[0]   # 一次算 40 段和单算一段的结果一样
for c, l in zip(cs, out):   # 每个提交各一张回执，照单件验过的样子写
    z, x, lg, code = l.split("\x1f")
    open(rd + "/v2-" + z, "w").write("VERIFIED\t%s\t%s\t自检\tv2\t%s\t%s\t%s\n" % (time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), br, code, x, z))
PY40
p40=$?; mkdir -p "$T/cnt"; : > "$T/cnt.log"   # 数起了多少次 python3，不卡秒表：慢机器上同样的活能差五六倍（2026-12-16 macOS CI 红过）
for c in python3; do printf '#!/bin/sh\necho %s >> "%s"\nexec "%s" "$@"\n' "$c" "$T/cnt.log" "$(command -v $c)" > "$T/cnt/$c"; chmod +x "$T/cnt/$c"; done
o="$(PATH="$T/cnt:$PATH"; rcv . main)"; calls="$(wc -l < "$T/cnt.log" | tr -d ' ')"
git checkout -q -b rel13 origin/main; for i in $(seq 1 13); do echo "m$i" >> i.js; git commit -qam "q$i"; done
bash "$F" receipt "$PWD" --user 十三件看过 >/dev/null 2>&1; o13="$(rcv . main)"
git checkout -q -b reld origin/main; mkdir -p docs; echo 说明 > docs/guide.md; git add docs/guide.md; git commit -qm 先改说明; echo k >> i.js; git commit -qam 再改功能   # 第一件是纯文档（脚本认定），和后一件合开一张：认了第一件也要接着试整段（负向核对：认下就不试，红）
bash "$F" receipt "$PWD" --user 两件看过 >/dev/null 2>&1; od="$(rcv . main)"
has "$o" 'rc=0 UNCOV=[]' && [ "$calls" -gt 0 ] && [ "$calls" -lt 10 ] && has "$o13" 'rc=0 UNCOV=[]' && has "$od" 'rc=0 UNCOV=[]'; r=$?; [ $r = 0 ] || { echo "--认回执快慢 p40=$p40 起了 $calls 次--"; cat "$T/rp40"; echo "$o"; echo "$o13"; echo "$od"; }
ok "40 件各有回执的一次算完，不是一件起一遍 python3（共起 ${calls} 次，负向核对：改回一件一件算，红）；13 件合开一张回执的也认得出；第一件是纯文档、和后一件合开一张的也认" $r
git checkout -q relx; git branch -qD relc relp rel13 reld 2>/dev/null; for f in _tmp/factory/receipts/v2-*; do [ -e "$f" ] || continue; grep -qxF "$f" "$T/rc.before" || rm -f "$f"; done
git checkout -q relx; git branch -qD relm relo; rm -rf _tmp/factory/relm[123]
popd >/dev/null
# 手艺短文：按活附在常设规则后面（作者附 code+test，需要界面验收加 ui，返工/急修/标题含修加 fix，最多三份）；项目自己的接在通用后面；FAC_CRAFT=off 关掉；四份各不超字节；不是孤儿
cb() { mkdir -p "_tmp/factory/$1"; printf '%s\n' "$2" > "_tmp/factory/$1/brief.md"; }
csec() { grep -c '^## 手艺：' "_tmp/factory/$1/brief.run.md"; }
export FAC_FACTORY_MISMATCH=理由 FAC_NO_GOAL=理由
cb c1 '# 做个小功能
资源：cpu=0.1 mem=0.1。'; bash "$F" run engb c1 "$X" 60 作者 >/dev/null 2>&1
b="_tmp/factory/c1/brief.run.md";
grep -q '先做最小能用的版本' "$b" && grep -q '测行为：给输入' "$b" && ! grep -q '^## 手艺：ui.md' "$b" && ! grep -q '^## 手艺：fix.md' "$b"; r=$?; ok "手艺：作者活附 code.md 和 test.md，没多附 ui/fix（$(csec c1) 份）" $r
cb c2 '# 做个页面
资源：cpu=0.1 mem=0.1。
需要：界面验收'; bash "$F" run engb c2 "$X" 60 作者 >/dev/null 2>&1
b="_tmp/factory/c2/brief.run.md"; grep -q '^## 手艺：ui.md' "$b" && grep -q '一屏一个视觉焦点' "$b" && ! grep -q '^## 手艺：fix.md' "$b" && [ "$(csec c2)" = 3 ]; ok "手艺：任务书需要界面验收时加 ui.md，一共三份" $?
cb c3 '# 改个接口
资源：cpu=0.1 mem=0.1。
类型：返工'; bash "$F" run engb c3 "$X" 60 作者 >/dev/null 2>&1
b="_tmp/factory/c3/brief.run.md"; grep -q '^## 手艺：fix.md' "$b" && grep -q '先复现再改' "$b" && ! grep -q '^## 手艺：ui.md' "$b" && [ "$(csec c3)" = 3 ]; ok "手艺：类型返工的活加 fix.md" $?
cb c4 '# 急修登录
资源：cpu=0.1 mem=0.1。
类型：急修'; bash "$F" run engb c4 "$X" 60 作者 >/dev/null 2>&1
cb c5 '# 修好登录按钮
资源：cpu=0.1 mem=0.1。'; bash "$F" run engb c5 "$X" 60 作者 >/dev/null 2>&1
grep -q '^## 手艺：fix.md' _tmp/factory/c4/brief.run.md && grep -q '^## 手艺：fix.md' _tmp/factory/c5/brief.run.md; ok "手艺：类型急修、标题含修的活都加 fix.md" $?
cb c6 '# 修界面
资源：cpu=0.1 mem=0.1。
需要：界面验收
类型：返工'; bash "$F" run engb c6 "$X" 60 作者 >/dev/null 2>&1
[ "$(csec c6)" = 3 ] && grep -q '^## 手艺：code.md' _tmp/factory/c6/brief.run.md && grep -q '^## 手艺：fix.md' _tmp/factory/c6/brief.run.md && grep -q '^## 手艺：ui.md' _tmp/factory/c6/brief.run.md && ! grep -q '^## 手艺：test.md' _tmp/factory/c6/brief.run.md; r=$?; ok "手艺：四种都命中时每次最多三份（$(csec c6) 份）" $r
cb c7 '# 审查一件事
资源：cpu=0.1 mem=0.1。'; bash "$F" run engb c7 "$X" 60 审查 >/dev/null 2>&1
[ "$(csec c7)" = 0 ]; ok "手艺：不是作者活不附" $?
mkdir -p .factory/craft; printf '%s\n' '- 项目自己的代码规矩XYZ' > .factory/craft/code.md; printf '%s\n' '- 项目自己的界面规矩XYZ' > .factory/craft/ui.md
cb c8 '# 做个页面
资源：cpu=0.1 mem=0.1。
需要：界面验收'; bash "$F" run engb c8 "$X" 60 作者 >/dev/null 2>&1
b="_tmp/factory/c8/brief.run.md"; g1="$(grep -n '先做最小能用的版本' "$b" | head -1 | cut -d: -f1)"; g2="$(grep -n '项目自己的代码规矩XYZ' "$b" | head -1 | cut -d: -f1)"; g3="$(grep -n '一屏一个视觉焦点' "$b" | head -1 | cut -d: -f1)"; g4="$(grep -n '项目自己的界面规矩XYZ' "$b" | head -1 | cut -d: -f1)"; [ -n "$g1" ] && [ -n "$g2" ] && [ -n "$g3" ] && [ -n "$g4" ] && [ "$g1" -lt "$g2" ] && [ "$g2" -lt "$g3" ] && [ "$g3" -lt "$g4" ]; ok "手艺：项目 .factory/craft/<同名>.md 接在通用那份后面" $?
cb c9 '# 做个小功能
资源：cpu=0.1 mem=0.1。'; FAC_CRAFT=off bash "$F" run engb c9 "$X" 60 作者 >/dev/null 2>&1
[ "$(csec c9)" = 0 ]; ok "手艺：FAC_CRAFT=off 全关掉" $?
rm -rf .factory
unset FAC_FACTORY_MISMATCH FAC_NO_GOAL
over=""; for f in code test ui fix; do bytes="$(wc -c < "$H/assets/craft/$f.md" | tr -d ' ')"; [ -n "$bytes" ] && [ "$bytes" -le 2500 ] || over+="$f=${bytes:-缺} "; done; [ -z "$over" ]; ok "手艺：四份短文各不超 2500 字节 $over" $?
lost="$(python3 "$H/scripts/orphans.py" "$H")"; lr=$?; [ "$lr" = 0 ] && [ -z "$lost" ]; r=$?; ok "没有孤儿文件 $(echo $lost)" $r
miss=""; for f in code test ui fix; do grep -q "assets/craft/$f.md" "$H/scripts/fac" || miss+="$f "; done; [ -z "$miss" ]; ok "手艺短文都能从 fac 顺着找到 $miss" $?
# ok 的说明里有 $( )，后面的 $? 就是它的退出码，不是前面那串判断的：用例永远绿（2026-12-15 这样的有三条，其中“没有孤儿文件”一直没查到东西）
fakeok="$(grep -nE 'ok "[^"]*[$][(][^"]*" [$][?]' "$H"/scripts/selfcheck/*.sh | grep -v 'fakeok=' | cut -d: -f1,2 | tr '\n' ' ')"; [ -z "$fakeok" ]; ok "自检里没有“说明带命令替换、又拿 \$? 当结果”的假绿写法 $fakeok" $?
