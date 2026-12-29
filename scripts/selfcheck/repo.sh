echo "== 体检和放行"
git init -q "$T/p"; pushd "$T/p" >/dev/null; printf '_tmp/\n' > .gitignore; echo MIT > LICENSE; { echo '[图](没有.png)'; head -c 900 /dev/zero | tr '\0' a; } > README.md
echo '{"name":"p","version":"1.0.0","description":"d","license":"MIT","repository":"x","main":"没有.js"}' > package.json; echo 'x=1' > i.js; git add -A; git commit -qm a
bash "$F" repo > "$T/o"; r=$?; [ $r -ne 0 ] && has "$(cat "$T/o")" '没有.png' && has "$(cat "$T/o")" 'main → 没有.js'; ok "体检查得出死链接和坏入口" $?
echo "k=npm_$(head -c 36 /dev/zero | tr '\0' b)" >> i.js; git commit -qam b; bash "$F" repo > "$T/o"; r=$?; [ $r -ne 0 ] && has "$(cat "$T/o")" '[密钥] i.js'; ok "体检查得出密钥（退 1）" $?
echo 'x=1' > i.js; sed 1d README.md > "$T/r1" && mv "$T/r1" README.md; sed 's/没有.js/i.js/' package.json > "$T/p1" && mv "$T/p1" package.json; git commit -qam c; bash "$F" repo >/dev/null; ok "改好了体检就过" $?
# where 为空（缺 README / 缺 .gitignore）时文本行不丢 必须/建议 [规则] 前缀（负向核对：只打消息，两条都红）
mkdir -p "$T/fmt"; printf 'x=1\n' > "$T/fmt/a.py"; (cd "$T/fmt" && git init -q && git add -A && git commit -qm init)
python3 "$H/scripts/repo-check.py" "$T/fmt" > "$T/o" 2>&1; r=$?
has "$(cat "$T/o")" '必须 [说明] 没有 README' && has "$(cat "$T/o")" '建议 [垃圾] 没有 .gitignore' && [ $r = 1 ]; ok "where 为空时仍保留 必须/建议 [规则] 前缀" $?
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
# 架构耦合体检：热点大文件、跨目录高频共改、Python/JS 循环依赖；默认 fac repo 只给建议照退 0
A="$T/archp"; mkdir -p "$A/src/mod1" "$A/src/mod2"
printf '_tmp/\n' > "$A/.gitignore"
{ echo '# archp'; echo '```'; echo 'echo hi'; echo '```'; head -c 400 /dev/zero | tr '\0' a; echo; } > "$A/README.md"
python3 -c 'import sys; open(sys.argv[1], "w").write("x=1\n"*1300)' "$A/src/big.py"
python3 -c 'import sys; open(sys.argv[1], "w").write("x=1\n"*900)' "$A/src/med.py"
python3 -c 'import sys; open(sys.argv[1], "w").write("# 注释\n"*900)' "$A/src/comment_hash.py"
python3 - "$A/src/comment_block.js" <<'PYCOMMENT'
import sys
lines = [''] * 100 + ['// 注释'] * 300 + ['/*'] + [' * 注释'] * 498 + ['*/']
assert len(lines) == 900
open(sys.argv[1], 'w').write('\n'.join(lines) + '\n')
PYCOMMENT
printf 'import b\n' > "$A/a.py"
printf 'from a import x\n' > "$A/b.py"
mkdir -p "$A/src/rel"
printf 'import b\n' > "$A/src/a.py"
printf 'import a\n' > "$A/src/b.py"
: > "$A/src/rel/__init__.py"
printf 'from . import q\n' > "$A/src/rel/p.py"
printf 'from .p import x\n' > "$A/src/rel/q.py"
printf "import { y } from './y';\n" > "$A/x.js"
printf "const x = require('./x');\n" > "$A/y.js"
(cd "$A" && git init -q && git add -A && git commit -qm init)
i=0; while [ $i -lt 6 ]; do i=$((i+1)); echo "$i" >> "$A/src/mod1/one.py"; echo "$i" >> "$A/src/mod2/two.py"; (cd "$A" && git add -A && git commit -qm "c$i"); done
python3 "$H/scripts/repo-check.py" "$A" --arch --json > "$T/arch.json"; rc1=$?
python3 - "$T/arch.json" > "$T/arch.chk" 2>&1 <<'PYARCH'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
hot = {h['file']: h for h in d['arch']['hotspots']}
assert hot['src/big.py']['level'] == 'high' and hot['src/big.py']['lines'] > 1200
assert hot['src/med.py']['level'] == 'warn' and 800 < hot['src/med.py']['lines'] <= 1200
assert 'src/comment_hash.py' not in hot and 'src/comment_block.js' not in hot
pairs = d['arch']['cochange']
assert any({p['a'], p['b']} == {'src/mod1/one.py', 'src/mod2/two.py'} and p['co'] >= 5 and p['ratio'] >= 0.6 for p in pairs)
cs = d['arch']['cycles']
assert any('a.py' in c and 'b.py' in c for c in cs)
assert any('src/a.py' in c and 'src/b.py' in c for c in cs)
assert any('src/rel/p.py' in c and 'src/rel/q.py' in c for c in cs)
assert any('x.js' in c and 'y.js' in c for c in cs)
assert any(f['rule'] == '架构耦合' for f in d['findings'])
assert all(f['level'] != '必须' for f in d['findings'])
PYARCH
chk1=$?
python3 "$H/scripts/repo-check.py" "$A" --arch > "$T/arch.txt"; rc2=$?
python3 "$H/scripts/repo-check.py" "$A" > "$T/arch.plain"; rc3=$?
(cd "$A" && bash "$F" repo) > "$T/arch.fac" 2>&1; rc4=$?
has "$(cat "$T/arch.txt")" '热点大文件榜' && has "$(cat "$T/arch.txt")" 'src/big.py' && has "$(cat "$T/arch.txt")" '高频共改耦合对' && has "$(cat "$T/arch.txt")" '跨模块循环依赖' && has "$(cat "$T/arch.txt")" 'a.py -> b.py -> a.py' && has "$(cat "$T/arch.txt")" 'src/a.py -> src/b.py -> src/a.py' && has "$(cat "$T/arch.txt")" 'src/rel/p.py -> src/rel/q.py -> src/rel/p.py' && has "$(cat "$T/arch.txt")" 'x.js -> y.js -> x.js'; r2=$?
has "$(cat "$T/arch.fac")" '建议 [架构耦合]' && has "$(cat "$T/arch.fac")" 'src/big.py' && [ "$rc4" = 0 ]; r4=$?
[ "$rc1" = 0 ] && [ "$chk1" = 0 ] && [ "$rc2" = 0 ] && [ "$rc3" = 0 ] && [ "$r2" = 0 ] && [ "$r4" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--架构体检 $rc1/$chk1/$rc2/$rc3/$r2/$rc4--"; cat "$T/arch.chk" 2>/dev/null; tail -20 "$T/arch.fac" 2>/dev/null; }
ok "架构耦合体检：--arch --json 准确报出 >1200/>800 热点（900 行纯注释不报）、6 次跨目录共改与 Python/JS 循环依赖，默认 fac repo 仅建议退 0" $r
# 干净低耦合假仓、单提交浅仓、非 git 目录：arch 三列表为空、退 0 不崩
C="$T/clean"; mkdir -p "$C/one" "$C/two"
printf '_tmp/\n' > "$C/.gitignore"
{ echo '# clean'; echo '```'; echo 'echo ok'; echo '```'; head -c 300 /dev/zero | tr '\0' a; echo; } > "$C/README.md"
printf 'x = 1\n' > "$C/one/a.py"
printf 'const z = 1;\n' > "$C/two/b.js"
(cd "$C" && git init -q && git add -A && git commit -qm init)
git clone -q --depth 1 "file://$C" "$T/shallow"
G="$T/nogit"; mkdir -p "$G"; cp "$C/README.md" "$G/README.md"; printf 'x = 1\n' > "$G/a.py"
empty_ok() { python3 "$H/scripts/repo-check.py" "$1" --arch --json > "$2" 2>&1; raw=$?; python3 - "$2" <<'PYEMPTY'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
for k in ('hotspots', 'cochange', 'cycles'):
    assert d['arch'][k] == [], (k, d['arch'][k])
PYEMPTY
chk=$?; [ "$raw" = 0 ] && [ "$chk" = 0 ]; }
empty_ok "$C" "$T/e1.json"; e1=$?
empty_ok "$T/shallow" "$T/e2.json"; e2=$?
empty_ok "$G" "$T/e3.json"; e3=$?
[ "$e1" = 0 ] && [ "$e2" = 0 ] && [ "$e3" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--空架构 $e1/$e2/$e3--"; cat "$T/e1.json" "$T/e2.json" "$T/e3.json" | tail -20; }
ok "架构耦合降级：干净低耦合仓、单提交浅仓、非 git 目录三列表均为空且退 0 不崩" $r
# .factory/repo-ok 放行单条 架构耦合（热点/共改/循环三类都放行军一条，JSON arch 三列表也要同步过滤）
mkdir -p "$A/.factory"; printf '架构耦合 src/big.py 测试放行\n架构耦合 src/mod1/one.py 测试放行共改\n架构耦合 y.js 测试放行循环\n' > "$A/.factory/repo-ok"
(cd "$A" && bash "$F" repo) > "$T/ok.out" 2>&1; rc5=$?
python3 "$H/scripts/repo-check.py" "$A" --json > "$T/ok.json"; rc6=$?
python3 - "$T/ok.json" <<'PYOK'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
arch = [f for f in d['findings'] if f['rule'] == '架构耦合']
assert not any(f['where'] == 'src/big.py' for f in arch)
assert any(f['where'] == 'src/med.py' for f in arch)
assert not any(f['where'] == 'src/mod1/one.py ↔ src/mod2/two.py' for f in arch)
assert not any('y.js' in f['where'] for f in arch)
hot = d['arch']['hotspots']
assert not any(h['file'] == 'src/big.py' for h in hot)
assert any(h['file'] == 'src/med.py' for h in hot)
co = d['arch']['cochange']
assert not any({c['a'], c['b']} == {'src/mod1/one.py', 'src/mod2/two.py'} for c in co)
cs = d['arch']['cycles']
assert not any('y.js' in c for c in cs)
assert any('a.py' in c and 'b.py' in c for c in cs)
PYOK
chk3=$?
! has "$(cat "$T/ok.out")" '[架构耦合] src/big.py' && [ "$rc5" = 0 ] && [ "$rc6" = 0 ] && [ "$chk3" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--repo-ok $rc5/$rc6/$chk3--"; tail -15 "$T/ok.out"; }
ok ".factory/repo-ok 放行单条 架构耦合：src/big.py、共改对、y.js 循环在发现、--json arch 三列表都不再报，其他架构建议照报，退出码不变" $r
# F5：带 __init__.py 的包，from pkg import b / from .sub import b 仍要连到子模块 b.py，环依赖不能漏
P5="$T/pkgcycle"; mkdir -p "$P5/pkg" "$P5/proj/sub"
printf '_tmp/\n' > "$P5/.gitignore"
printf 'from pkg import b\n' > "$P5/main.py"; : > "$P5/pkg/__init__.py"; printf 'import main\n' > "$P5/pkg/b.py"
: > "$P5/proj/__init__.py"; printf 'from .sub import b\n' > "$P5/proj/m.py"; : > "$P5/proj/sub/__init__.py"; printf 'import proj.m\n' > "$P5/proj/sub/b.py"
(cd "$P5" && git init -q && git add -A && git commit -qm init)
python3 "$H/scripts/repo-check.py" "$P5" --arch --json > "$T/pkgcycle.json" 2>&1; rc=$?
python3 - "$T/pkgcycle.json" <<'PYF5'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
cs = d['arch']['cycles']
assert 'main.py -> pkg/b.py -> main.py' in cs, cs
assert 'proj/m.py -> proj/sub/b.py -> proj/m.py' in cs, cs
PYF5
chk=$?; [ "$chk" = 0 ] || cat "$T/pkgcycle.json" | tail -20
[ "$rc" = 0 ] && [ "$chk" = 0 ]; ok "循环依赖：带 __init__.py 的包 from pkg import b、from .sub import b 仍解析到子模块 b.py，main.py↔pkg/b.py 与包相对环都报得出" $chk
# F6：JS 顶部 // 行注释里的引号和 /* 不能吞掉后续代码，900 有效行照报热点
P6="$T/dontcomment"; mkdir -p "$P6/src"
printf '_tmp/\n' > "$P6/.gitignore"
{ printf "// don't edit\n// \" ' /* 行注释里的引号和块注释符都不算数\n"; python3 -c 'import sys; sys.stdout.write("x=1;\n" * 900)'; } > "$P6/src/dont.js"
(cd "$P6" && git init -q && git add -A && git commit -qm init)
python3 "$H/scripts/repo-check.py" "$P6" --arch --json > "$T/dont.json" 2>&1; rc=$?
python3 - "$T/dont.json" <<'PYF6'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
hot = {h['file']: h for h in d['arch']['hotspots']}
assert 'src/dont.js' in hot, hot
assert hot['src/dont.js']['lines'] == 900 and hot['src/dont.js']['level'] == 'warn', hot['src/dont.js']
PYF6
chk=$?; [ "$chk" = 0 ] || cat "$T/dont.json" | tail -20
[ "$rc" = 0 ] && [ "$chk" = 0 ]; ok "热点统计：JS 顶部 // don't edit（含引号/块注释符）不吞后续代码，900 行仍准确报 warn 热点" $chk
# 公开仓转化体检：缺项命中、补齐清零、内部仓零噪音、.factory/repo-ok 豁免
mk_growth_repo() {  # 最小公开仓：README 过 200 字但前 30 行无安装命令、无图片，无社区模板
  local d="$1"; mkdir -p "$d"
  printf '_tmp/\n' > "$d/.gitignore"
  echo MIT > "$d/LICENSE"
  python3 - "$d/README.md" <<'PYGROWTH'
import sys
open(sys.argv[1], 'w', encoding='utf-8').write(
    '# 小工具\n\n' + '这是一个用于公开仓库转化体检的最小示例仓库，说明文字足够长，' * 8 + '\n')
PYGROWTH
  (cd "$d" && git init -q && git add -A && git commit -qm init)
}
PG1="$T/growthp"; mk_growth_repo "$PG1"
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$PG1" > "$T/g1.txt" 2>&1; g1r=$?
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$PG1" --json > "$T/g1.json" 2>&1; g1j=$?
python3 - "$T/g1.json" <<'PYG1'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
g = d['growth']
assert g['enabled'] is True, g
assert g['missing_community'], g
text = '\n'.join(x.get('message', '') for x in g['checks'])
assert '前 30 行' in text and '演示图' in text and '社区信任' in text, text
assert 'findings' in d and 'arch' in d
PYG1
g1c=$?
has "$(cat "$T/g1.txt")" '建议 [开源转化]' && has "$(cat "$T/g1.txt")" 'README 前 30 行缺少可一键复制的安装或试玩命令' && has "$(cat "$T/g1.txt")" 'README 缺少可视化演示图或演示视频' && has "$(cat "$T/g1.txt")" '缺少开源社区信任文件' && has "$(cat "$T/g1.txt")" 'ISSUE_TEMPLATE'; g1t=$?
[ "$g1r" = 0 ] && [ "$g1j" = 0 ] && [ "$g1c" = 0 ] && [ "$g1t" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--开源转化缺项 $g1r/$g1j/$g1c/$g1t--"; cat "$T/g1.txt"; tail -40 "$T/g1.json"; }
ok "开源转化：公开仓缺安装命令/演示图/社区模板时给建议级提示且退出 0，JSON growth.enabled 为真并列出 missing_community" $r
# 测试 3 先在同一缺项仓跑内部模式：零噪音、空结构
FAC_PUBLIC=off python3 "$H/scripts/repo-check.py" "$PG1" > "$T/g3.txt" 2>&1; g3r=$?
FAC_PUBLIC=off python3 "$H/scripts/repo-check.py" "$PG1" --json > "$T/g3.json" 2>&1; g3j=$?
python3 - "$T/g3.json" <<'PYG3'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert d['growth'] == {'enabled': False, 'checks': [], 'missing_community': []}, d['growth']
PYG3
g3c=$?
! has "$(cat "$T/g3.txt")" '[开源转化]'; g3t=$?
[ "$g3r" = 0 ] && [ "$g3j" = 0 ] && [ "$g3c" = 0 ] && [ "$g3t" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--开源转化内部仓 $g3r/$g3j/$g3c/$g3t--"; cat "$T/g3.txt"; cat "$T/g3.json"; }
ok "开源转化：FAC_PUBLIC=off 的内部仓零噪音，文本 0 条 [开源转化]，JSON growth.enabled 为假且为空结构" $r
# 测试 2：补齐前 30 行 npx 命令、ASCII 图片和社区模板后清零
mkdir -p "$PG1/assets" "$PG1/.github/ISSUE_TEMPLATE"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"></svg>\n' > "$PG1/assets/demo.svg"
python3 - "$PG1/README.md" <<'PYGROWTH2'
import sys
p = sys.argv[1]
old = open(p, encoding='utf-8').read()
body = old.split('\n', 2)[2]
open(p, 'w', encoding='utf-8').write(
    '# 小工具\n\n```\nnpx @destinydw/agent-factory --demo\n```\n\n'
    '<img src="assets/demo.svg" alt="演示">\n\n' + body)
PYGROWTH2
printf 'name: Bug\n' > "$PG1/.github/ISSUE_TEMPLATE/bug.yml"
printf '## 改动\n' > "$PG1/.github/PULL_REQUEST_TEMPLATE.md"
printf '# 贡献\n' > "$PG1/CONTRIBUTING.md"
printf '# 安全\n' > "$PG1/SECURITY.md"
(cd "$PG1" && git add -A && git commit -qm fix)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$PG1" > "$T/g2.txt" 2>&1; g2r=$?
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$PG1" --json > "$T/g2.json" 2>&1; g2j=$?
python3 - "$T/g2.json" <<'PYGROWTH2CHK'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
g = d['growth']
assert g['enabled'] is True and g['checks'] == [] and g['missing_community'] == [], g
PYGROWTH2CHK
g2c=$?
! has "$(cat "$T/g2.txt")" '[开源转化]'; g2t=$?
[ "$g2r" = 0 ] && [ "$g2j" = 0 ] && [ "$g2c" = 0 ] && [ "$g2t" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--开源转化补齐 $g2r/$g2j/$g2c/$g2t--"; cat "$T/g2.txt"; tail -40 "$T/g2.json"; }
ok "开源转化：补上前 30 行 npx 命令、ASCII 演示图与社区模板后，[开源转化] 提示清零且退出 0" $r
# 测试 4：.factory/repo-ok 豁免 README.md 与 .github
PG2="$T/growthok"; mk_growth_repo "$PG2"
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$PG2" > "$T/g4.before" 2>&1; g4r0=$?
has "$(cat "$T/g4.before")" '建议 [开源转化] README.md' && has "$(cat "$T/g4.before")" '建议 [开源转化] .github'; g4b=$?
mkdir -p "$PG2/.factory"; printf '开源转化 README.md 已知豁免\n开源转化 .github 暂不配置\n' > "$PG2/.factory/repo-ok"
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$PG2" > "$T/g4.txt" 2>&1; g4r=$?
! has "$(cat "$T/g4.txt")" '[开源转化]'; g4t=$?
[ "$g4r0" = 0 ] && [ "$g4b" = 0 ] && [ "$g4r" = 0 ] && [ "$g4t" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--开源转化豁免 $g4b/$g4r/$g4t--"; cat "$T/g4.before"; cat "$T/g4.txt"; }
ok "开源转化：.factory/repo-ok 写 开源转化 README.md / .github 后对应建议消失" $r
# 公开仓转化体检补齐：ascii_media / bilingual_link / 围栏纯散文 / .factory/repo-ok 豁免 .github 后 JSON missing_community
GA="$T/growthascii"; mk_growth_repo "$GA"
mkdir -p "$GA/assets"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"></svg>\n' > "$GA/assets/demo.svg"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"></svg>\n' > "$GA/assets/演示.svg"
python3 - "$GA/README.md" <<'PYGA'
import sys
p = sys.argv[1]
old = open(p, encoding='utf-8').read()
body = old.split('\n', 2)[2]
open(p, 'w', encoding='utf-8').write('# 小工具\n\n```\nnpx @destinydw/agent-factory --demo\n```\n\n![演示](assets/演示.svg)\n\n' + body)
PYGA
(cd "$GA" && git add -A && git commit -qm ascii-bad)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GA" --json > "$T/ga1.json" 2>&1; ga1=$?
python3 - "$T/ga1.json" <<'PYGA2'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'ascii_media' in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGA2
ga2=$?
python3 - "$GA/README.md" <<'PYGA3'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read().replace('assets/演示.svg', 'assets/demo.svg')
open(p, 'w', encoding='utf-8').write(s)
PYGA3
(cd "$GA" && git add -A && git commit -qm ascii-ok)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GA" --json > "$T/ga2.json" 2>&1; ga3=$?
python3 - "$T/ga2.json" <<'PYGA4'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'ascii_media' not in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGA4
ga4=$?
[ "$ga1" = 0 ] && [ "$ga2" = 0 ] && [ "$ga3" = 0 ] && [ "$ga4" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--ascii_media $ga1/$ga2/$ga3/$ga4--"; cat "$T/ga1.json" "$T/ga2.json" 2>/dev/null | tail -30; }
ok "开源转化 ascii_media：README 本地媒体路径含中文命中，改成纯 ASCII 后清零" $r
GB="$T/growthbil"; mk_growth_repo "$GB"
printf '# 中文说明\n\n这是中文伴生说明，内容足够长，仅用于双语切换检查。\n' > "$GB/README.zh-CN.md"
(cd "$GB" && git add -A && git commit -qm zh)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GB" --json > "$T/gb1.json" 2>&1; gb1=$?
python3 - "$T/gb1.json" <<'PYGB2'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'bilingual_link' in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGB2
gb2=$?
python3 - "$GB/README.md" <<'PYGB3'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
open(p, 'w', encoding='utf-8').write('[English](README.md) | [简体中文](README.zh-CN.md)\n\n' + s)
PYGB3
(cd "$GB" && git add -A && git commit -qm bil-ok)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GB" --json > "$T/gb2.json" 2>&1; gb3=$?
python3 - "$T/gb2.json" <<'PYGB4'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'bilingual_link' not in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGB4
gb4=$?
[ "$gb1" = 0 ] && [ "$gb2" = 0 ] && [ "$gb3" = 0 ] && [ "$gb4" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--bilingual_link $gb1/$gb2/$gb3/$gb4--"; cat "$T/gb1.json" "$T/gb2.json" 2>/dev/null | tail -30; }
ok "开源转化 bilingual_link：有 README.zh-CN.md 但 README.md 顶部 10 行缺切换链接时命中，补上后清零" $r
GF="$T/growthfence"; mk_growth_repo "$GF"
python3 - "$GF/README.md" <<'PYGF'
import sys
p = sys.argv[1]
old = open(p, encoding='utf-8').read()
body = old.split('\n', 2)[2]
open(p, 'w', encoding='utf-8').write('# 小工具\n\n```\n这里只是一段说明文字，不是可复制的安装命令。\nPlain prose inside a fence is not a command.\n```\n\n' + body)
PYGF
(cd "$GF" && git add -A && git commit -qm prose)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GF" --json > "$T/gf1.json" 2>&1; gf1=$?
python3 - "$T/gf1.json" <<'PYGF2'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'install_command' in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGF2
gf2=$?
python3 - "$GF/README.md" <<'PYGF3'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read().replace('这里只是一段说明文字，不是可复制的安装命令。', 'npx @destinydw/agent-factory --demo')
open(p, 'w', encoding='utf-8').write(s)
PYGF3
(cd "$GF" && git add -A && git commit -qm cmd)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GF" --json > "$T/gf2.json" 2>&1; gf3=$?
python3 - "$T/gf2.json" <<'PYGF4'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'install_command' not in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGF4
gf4=$?
[ "$gf1" = 0 ] && [ "$gf2" = 0 ] && [ "$gf3" = 0 ] && [ "$gf4" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--fence prose $gf1/$gf2/$gf3/$gf4--"; cat "$T/gf1.json" "$T/gf2.json" 2>/dev/null | tail -30; }
ok "开源转化：前 30 行围栏里的纯散文不算安装命令（仍报缺命令），换成真正 npx 命令后清零" $r
# 前 30 行只有英文散文不算安装命令：Docker is optional / Bash 4+ required 必须报缺命令，补真命令后清零
GP="$T/growthprose"; mk_growth_repo "$GP"
python3 - "$GP/README.md" <<'PYGP'
import sys
p = sys.argv[1]
old = open(p, encoding='utf-8').read()
body = old.split('\n', 2)[2]
open(p, 'w', encoding='utf-8').write(
    '# 小工具\n\nDocker is optional\nBash 4+ required\n\n```bash\nDocker is optional\nBash 4+ required\n```\n\n' + body)
PYGP
(cd "$GP" && git add -A && git commit -qm prose)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GP" --json > "$T/gp1.json" 2>&1; gp1=$?
python3 - "$T/gp1.json" <<'PYGP2'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'install_command' in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGP2
gp2=$?
python3 - "$GP/README.md" <<'PYGP3'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read().replace('Bash 4+ required\n```', 'Bash 4+ required\n$ npx @destinydw/agent-factory --demo\n```', 1)
open(p, 'w', encoding='utf-8').write(s)
PYGP3
(cd "$GP" && git add -A && git commit -qm cmd)
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GP" --json > "$T/gp2.json" 2>&1; gp3=$?
python3 - "$T/gp2.json" <<'PYGP4'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert 'install_command' not in [c['id'] for c in d['growth']['checks']], d['growth']['checks']
PYGP4
gp4=$?
[ "$gp1" = 0 ] && [ "$gp2" = 0 ] && [ "$gp3" = 0 ] && [ "$gp4" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--prose command $gp1/$gp2/$gp3/$gp4--"; cat "$T/gp1.json" "$T/gp2.json" 2>/dev/null | tail -30; }
ok "开源转化：前 30 行 Docker is optional / Bash 4+ required 等英文散文不算安装命令（仍报缺命令），补真命令后清零" $r
GO="$T/growthokjson"; mk_growth_repo "$GO"
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GO" --json > "$T/go1.json" 2>&1; go1=$?
python3 - "$T/go1.json" <<'PYGO1'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert d['growth']['missing_community'], d['growth']
PYGO1
go2=$?
mkdir -p "$GO/.factory"; printf '开源转化 README.md 已知豁免\n开源转化 .github 暂不配置\n' > "$GO/.factory/repo-ok"
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GO" --json > "$T/go2.json" 2>&1; go3=$?
FAC_PUBLIC=on python3 "$H/scripts/repo-check.py" "$GO" > "$T/go2.txt" 2>&1; go4=$?
python3 - "$T/go2.json" <<'PYGO2'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
assert d['growth']['missing_community'] == [], d['growth']
PYGO2
go5=$?
! has "$(cat "$T/go2.txt")" '[开源转化]'; go6=$?
[ "$go1" = 0 ] && [ "$go2" = 0 ] && [ "$go3" = 0 ] && [ "$go4" = 0 ] && [ "$go5" = 0 ] && [ "$go6" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--repo-ok missing_community $go1/$go2/$go3/$go4/$go5/$go6--"; cat "$T/go1.json" "$T/go2.json" "$T/go2.txt" 2>/dev/null | tail -40; }
ok "开源转化：.factory/repo-ok 豁免 .github 后 --json growth.missing_community 清空为 []，文本输出同步无 [开源转化]" $r

echo "== repo-check --graph* 端到端（真 codegraph.py + 假 CLI）"
G="$T/graphrepo"; rm -rf "$G"; mkdir -p "$G"
printf '_tmp/\n' > "$G/.gitignore"
python3 - "$G/README.md" <<'PYREADME'
import sys
open(sys.argv[1],'w').write('# g\n\n' + '说明文字。'*40 + '\n')
PYREADME
printf 'import b\n' > "$G/a.py"
printf 'import a\n' > "$G/b.py"
(cd "$G" && git init -q && git add -A && git commit -qm init)
# 假 codegraph CLI：status 报当前 HEAD（索引算新鲜）；sync 听 FAKE_CG 的：sync-hang 睡 30 秒等超时、sync-fail 退 1；
# cycles 把 a.py↔b.py 这条环写成两种样子（转了一圈、起点写回结尾），再给一条 "c.py -> d.py -> c.py" 单串，归一化后应是两条
mkdir -p "$T/fakecg"
cat > "$T/fakecg/codegraph" <<'PYCG'
#!/usr/bin/env python3
import json, os, subprocess, sys, time
mode = os.environ.get("FAKE_CG", "")
head = subprocess.run(["git", "rev-parse", "HEAD"], stdout=subprocess.PIPE, text=True).stdout.strip()
if sys.argv[1:] == ["status", "--json"]:
    if mode == "status-hang": time.sleep(30)
    if mode == "status-fail": sys.exit("status exploded")
    print(json.dumps({"ok": True, "indexedCommit": head, "complete": True}))
elif sys.argv[1:] == ["sync"]:
    if mode == "sync-hang": time.sleep(30)
    if mode == "sync-fail": sys.exit("sync exploded")
    print(json.dumps({"ok": True}))
elif sys.argv[1:] == ["cycles", "--json"]:
    print(json.dumps({"ok": True, "indexedCommit": head, "cycles": [["b.py", "a.py"], ["a.py", "b.py", "a.py"], "c.py -> d.py -> c.py"]}))
else:
    sys.exit("fake codegraph: 不认识的子命令 " + " ".join(sys.argv[1:]))
PYCG
chmod +x "$T/fakecg/codegraph"
RUNRC() { FAC_CODEGRAPH="${CG_MODE:-codegraph}" FAC_CODEGRAPH_BIN="$T/fakecg/codegraph" python3 "$H/scripts/repo-check.py" "$@"; }   # 小仓画像是 Tier 3，auto 下不用图谱，照提示设 FAC_CODEGRAPH=codegraph
NOCLI() { FAC_CODEGRAPH=codegraph FAC_CODEGRAPH_BIN="$T/fakecg/no-such-codegraph" python3 "$H/scripts/repo-check.py" "$@"; }
SPY() {  # $1 记哪个后端函数，其余是 repo-check 的参数：和 RUNRC 同一套环境真跑，只是把后端函数收到的 timeout_s / init_timeout_s 写在 stderr 末行 QUERY_TO= / INIT_TO=
  FAC_CODEGRAPH="${CG_MODE:-codegraph}" FAC_CODEGRAPH_BIN="$T/fakecg/codegraph" python3 - "$H/scripts" "$1" "${@:2}" <<'PYSPY'
import json, sys
sys.path.insert(0, sys.argv[1])
import codegraph
name, seen = sys.argv[2], {}
_orig = getattr(codegraph, name)
def spy(*a, **kw):
    seen.update(kw)
    return _orig(*a, **kw)
setattr(codegraph, name, spy)
rc = sys.argv[1] + "/repo-check.py"
sys.argv = [rc] + sys.argv[3:]
code = 0
try:
    exec(compile(open(rc, encoding="utf-8").read(), rc, "exec"), {"__name__": "__main__"})
except SystemExit as e:
    code = e.code if isinstance(e.code, int) else 1
print("QUERY_TO=" + json.dumps(seen.get("timeout_s")), file=sys.stderr)
print("INIT_TO=" + json.dumps(seen.get("init_timeout_s")), file=sys.stderr)
sys.exit(code)
PYSPY
}
# 旋转归一化去重：转了一圈、写回起点的归成 a.py -> b.py -> a.py，单串拆开后并入 c.py -> d.py -> c.py（负向核对：去掉旋转，len 成 3 且多出 b.py -> a.py -> b.py，两条断言都红）
RUNRC "$G" --graph --json > "$T/g.json" 2>&1; rc=$?
python3 - "$T/g.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
cs = d['arch']['cycles']
assert len(cs) == 2, cs
assert 'b.py -> a.py -> b.py' not in cs, cs
assert cs == ['a.py -> b.py -> a.py', 'c.py -> d.py -> c.py'], cs
assert d['graph']['provider'] == 'codegraph' and d['graph']['degraded_reason'] == '', d['graph']
PY
chk=$?
[ "$rc" = 0 ] && [ "$chk" = 0 ]; ok "图谱循环旋转归一化去重并新增 c.py -> d.py -> c.py（单串也按 -> 拆开）" $?
RUNRC "$G" --graph --arch > "$T/g.txt" 2>&1; rc=$?
has "$(cat "$T/g.txt")" '图谱：provider=codegraph fresh=True complete=True 循环 2 项'; t=$?
[ "$rc" = 0 ] && [ "$t" = 0 ]; ok "图谱文本行的循环数按归一化去重后算（原始 3 条 → 2 项）" $?
# repo-ok 放行
mkdir -p "$G/.factory"; printf '架构耦合 c.py -> d.py -> c.py 放行\n' > "$G/.factory/repo-ok"
RUNRC "$G" --graph --json > "$T/g2.json" 2>&1; rc=$?
python3 - "$T/g2.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
cs = d['arch']['cycles']
assert 'c.py -> d.py -> c.py' not in cs and cs == ['a.py -> b.py -> a.py'], cs
PY
chk=$?; rm -f "$G/.factory/repo-ok"
[ "$rc" = 0 ] && [ "$chk" = 0 ]; ok "repo-ok 放行图谱循环 c.py -> d.py -> c.py" $?
# graph-status / graph-init：正常同步退 0；文本模式不打体检抬头（负向核对：早退分支留在抬头后面，末一条红）
RUNRC "$G" --graph-status --json > "$T/gs.json" 2>&1; a=$?
RUNRC "$G" --graph-init --json > "$T/gi.json" 2>&1; b=$?
RUNRC "$G" --graph-status > "$T/gs.txt" 2>&1; c=$?
RUNRC "$G" --graph-init > "$T/gi.txt" 2>&1; d=$?
python3 - "$T/gs.json" "$T/gi.json" <<'PY'
import json, sys
a = json.load(open(sys.argv[1])); b = json.load(open(sys.argv[2]))
assert a['graph']['provider'] == 'codegraph' and a['graph']['fresh'] is True, a
assert b['graph']['synced'] is True and b['graph']['fresh'] is True, b
assert b['init'] == {'ok': True, 'timeout_s': 300.0, 'error': ''}, b
PY
e=$?
! has "$(cat "$T/gs.txt")" '按内部仓库查' && ! has "$(cat "$T/gi.txt")" '按内部仓库查' && has "$(cat "$T/gi.txt")" 'synced=True'; f=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ]; ok "graph-status/graph-init：--json 带 graph 元数据，正常同步 init.ok 退 0；文本模式不打体检抬头" $?
# graph-init 失败/超时退 1 并写明原因（负向核对：失败也退 0，前两条红）
FAKE_CG=sync-hang FAC_CODEGRAPH_INIT_TIMEOUT_S=0.5 RUNRC "$G" --graph-init --json > "$T/gi.to.json" 2>&1; a=$?
FAKE_CG=sync-fail RUNRC "$G" --graph-init > "$T/gi.fail.txt" 2>&1; b=$?
python3 - "$T/gi.to.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d['init']['ok'] is False and d['init']['timeout_s'] == 0.5, d
assert 'codegraph sync 失败/超时' in d['init']['error'] and d['graph']['degraded_reason'] == d['init']['error'], d
PY
e=$?
has "$(cat "$T/gi.fail.txt")" 'sync exploded' && has "$(cat "$T/gi.fail.txt")" '图谱索引没有同步成功'; f=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && [ $e = 0 ] && [ $f = 0 ]; ok "graph-init：sync 超时（FAC_CODEGRAPH_INIT_TIMEOUT_S=0.5）、失败都退 1，JSON 的 init.error 和文本都写明原因" $?
# 超时：init 默认 300 秒（负向核对：init 沿用 5 秒查询超时，第一条红），FAC_CODEGRAPH_INIT_TIMEOUT_S 优先，FAC_CODEGRAPH_TIMEOUT_S 不再影响 init 只影响查询；坏值（abc、0、-3）退回默认不崩；status 仍是 5 秒
SPY ensure_worktree_index "$G" --graph-init --json > /dev/null 2> "$T/sp1.err"; a=$?
FAC_CODEGRAPH_INIT_TIMEOUT_S=7 SPY ensure_worktree_index "$G" --graph-init --json > /dev/null 2> "$T/sp2.err"; b=$?
FAC_CODEGRAPH_TIMEOUT_S=9 SPY ensure_worktree_index "$G" --graph-init --json > /dev/null 2> "$T/sp3.err"; c=$?
FAC_CODEGRAPH_INIT_TIMEOUT_S=abc FAC_CODEGRAPH_TIMEOUT_S=def SPY ensure_worktree_index "$G" --graph-init --json > "$T/sp4.out" 2> "$T/sp4.err"; d=$?
FAC_CODEGRAPH_INIT_TIMEOUT_S=0 SPY ensure_worktree_index "$G" --graph-init --json > "$T/sp4z.out" 2> "$T/sp4z.err"; initrc0=$?
FAC_CODEGRAPH_INIT_TIMEOUT_S=-3 SPY ensure_worktree_index "$G" --graph-init --json > "$T/sp4n.out" 2> "$T/sp4n.err"; initrcneg=$?
SPY status "$G" --graph-status --json > /dev/null 2> "$T/sp5.err"; e=$?
FAC_CODEGRAPH_TIMEOUT_S=abc SPY status "$G" --graph-status --json > /dev/null 2> "$T/sp6.err"; f=$?
python3 - "$T/sp4z.out" "$T/sp4n.out" <<'PY'
import json, sys
for p in sys.argv[1:]:
    d = json.load(open(p))
    assert d['init']['ok'] is True and d['init']['timeout_s'] == 300.0, (p, d)
PY
initjsonrc=$?
has "$(cat "$T/sp1.err")" 'QUERY_TO=5.0' && has "$(cat "$T/sp1.err")" 'INIT_TO=300.0' && has "$(cat "$T/sp2.err")" 'QUERY_TO=5.0' && has "$(cat "$T/sp2.err")" 'INIT_TO=7.0' && has "$(cat "$T/sp3.err")" 'QUERY_TO=9.0' && has "$(cat "$T/sp3.err")" 'INIT_TO=300.0' && has "$(cat "$T/sp4.err")" 'QUERY_TO=5.0' && has "$(cat "$T/sp4.err")" 'INIT_TO=300.0' && has "$(cat "$T/sp4z.err")" 'QUERY_TO=5.0' && has "$(cat "$T/sp4z.err")" 'INIT_TO=300.0' && has "$(cat "$T/sp4n.err")" 'QUERY_TO=5.0' && has "$(cat "$T/sp4n.err")" 'INIT_TO=300.0' && has "$(cat "$T/sp5.err")" 'QUERY_TO=5.0' && has "$(cat "$T/sp6.err")" 'QUERY_TO=5.0' && ! has "$(cat "$T/sp4.out" "$T/sp4.err" "$T/sp4z.out" "$T/sp4z.err" "$T/sp4n.out" "$T/sp4n.err")" 'Traceback'; g=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $initrc0 = 0 ] && [ $initrcneg = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $initjsonrc = 0 ] && [ $g = 0 ]; ok "超时：--graph-init 默认 300 秒、FAC_CODEGRAPH_INIT_TIMEOUT_S 优先且不回退 FAC_CODEGRAPH_TIMEOUT_S（后者只管查询）、坏值/0/-3 退回默认 300 不崩；status 仍 5 秒" $?
# FAC_CODEGRAPH=off：三处原因一致（负向核对：原因过 codegraph_brief.graph_meta 被清成空串，中间两条红）
CG_MODE=off RUNRC "$G" --graph --json > "$T/off.g.json" 2>&1; a=$?
CG_MODE=off RUNRC "$G" --graph-status --json > "$T/off.s.json" 2>&1; b=$?
CG_MODE=off RUNRC "$G" --graph-init --json > "$T/off.i.json" 2>&1; c=$?
CG_MODE=off RUNRC "$G" --graph-status > "$T/off.s.txt" 2>&1; d=$?
CG_MODE=off RUNRC "$G" --graph-init > "$T/off.i.txt" 2>&1; e=$?
python3 - "$T/off.g.json" "$T/off.s.json" "$T/off.i.json" <<'PY'
import json, sys
g, s, i = (json.load(open(p)) for p in sys.argv[1:4])
for d in (g, s, i):
    assert d['graph']['degraded_reason'] == 'FAC_CODEGRAPH=off' and d['graph']['provider'] == 'none', d
assert g['arch']['cycles'] == ['a.py -> b.py -> a.py'], g['arch']['cycles']
assert i['init']['ok'] is False and i['init']['error'] == 'FAC_CODEGRAPH=off', i
PY
f=$?
has "$(cat "$T/off.s.txt" "$T/off.i.txt")" 'FAC_CODEGRAPH=off'; h=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c -ne 0 ] && [ $d = 0 ] && [ $e -ne 0 ] && [ $f = 0 ] && [ $h = 0 ]; ok "FAC_CODEGRAPH=off：--graph 降级为纯静态循环；--graph、--graph-status、--graph-init 三处原因一致写 FAC_CODEGRAPH=off（init 退 1）" $?
# 没装 CLI：三处都是 codegraph.status 那句安装/配置提示（负向核对：--graph 写 “cycles 只支持 codegraph”、--graph-init 写 “只由 codegraph 提供”，红）
NOCLI "$G" --graph --json > "$T/nc1.json" 2>&1; a=$?
NOCLI "$G" --graph-status --json > "$T/nc2.json" 2>&1; b=$?
NOCLI "$G" --graph-init --json > "$T/nc3.json" 2>&1; c=$?
NOCLI "$G" --graph-status > "$T/nc2.txt" 2>&1; d=$?
python3 - "$T/nc1.json" "$T/nc2.json" "$T/nc3.json" <<'PY'
import json, sys
rs = [json.load(open(p))['graph']['degraded_reason'] for p in sys.argv[1:4]]
hint = '未检测到 codegraph CLI：请安装 codegraph 或设置 FAC_CODEGRAPH_BIN；当前使用内置基线'
assert rs == [hint] * 3, rs
PY
e=$?
has "$(cat "$T/nc2.txt")" '请安装 codegraph 或设置 FAC_CODEGRAPH_BIN'; f=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c -ne 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ]; ok "没装 codegraph CLI：三处原因一致，都是可执行的安装/配置提示（init 退 1）" $?
# 不认识的旗标：stderr 报错、列出支持的旗标、退 2（负向核对：静默忽略，第一条红）
RUNRC "$G" --grph > "$T/unk.out" 2> "$T/unk.err"; a=$?
RUNRC "$G" --graph --jsonx --arch > "$T/unk2.out" 2> "$T/unk2.err"; b=$?
has "$(cat "$T/unk.err")" '不认识的参数：--grph' && has "$(cat "$T/unk.err")" '--graph-init' && has "$(cat "$T/unk.err")" '--arch' && [ ! -s "$T/unk.out" ] && has "$(cat "$T/unk2.err")" '--jsonx'; c=$?
RUNRC "$G" --help > "$T/help.out" 2>&1; d=$?; RUNRC "$G" -h > /dev/null 2>&1; e=$?
has "$(cat "$T/help.out")" '用法：repo-check.py'; f=$?
[ $a = 2 ] && [ $b = 2 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ]; ok "不认识的旗标（--grph、--jsonx）在 stderr 报错、列出支持的旗标、退 2，不再静默忽略；-h/--help 打用法退 0" $?
# 查图谱不留脏目录：目标仓没忽略 _tmp/ 时，这次新写的缓存查完就删；忽略了 _tmp/ 的仓照常留着（负向核对：查完不删，git status 报 _tmp/，红）
D="$T/graphdirty"; rm -rf "$D"; mkdir -p "$D"; cp "$G/README.md" "$G/a.py" "$G/b.py" "$D/"
(cd "$D" && git init -q && git add -A && git commit -qm init)
RUNRC "$D" --graph --json > "$T/dirty.json" 2>&1; a=$?
git -C "$D" status --porcelain > "$T/dirty.st"; b=$?
ls "$G"/_tmp/factory/cg-cache/cycles-*.json > /dev/null 2>&1; c=$?
python3 - "$T/dirty.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d['graph']['provider'] == 'codegraph' and d['arch']['cycles'] == ['a.py -> b.py -> a.py', 'c.py -> d.py -> c.py'], d
PY
e=$?
[ $a = 0 ] && [ $b = 0 ] && [ ! -s "$T/dirty.st" ] && [ ! -e "$D/_tmp" ] && [ $c = 0 ] && [ $e = 0 ]; ok "查图谱不留脏目录：没忽略 _tmp/ 的仓查完和新的一样，忽略了 _tmp/ 的仓留着缓存" $?
# 默认不传 --graph 零退化
RUNRC "$G" > "$T/gd.txt" 2>&1; r=$?
[ $r = 0 ] && ! has "$(cat "$T/gd.txt")" '图谱：'; ok "默认不传 --graph 退出 0、不查图谱" $?
