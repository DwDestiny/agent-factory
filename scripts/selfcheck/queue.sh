echo "== 派活只走队列"
export FAC_FLOW=off   # 这一节验的是 beta 的队列入口（类型、宽度、刹车在 flow 一节验）：别让 0.12 的宽度/刹车把这串旧用例拦住
sc_fixture
waitfor() { local i; for i in $(seq 1 $(( ${2:-30} * 10 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }   # 第二个参数：最多等几秒
steps() { local i; for i in $(seq 1 "${1:-6}"); do outside bash "$F" pump --step --max 3 >> "$T/steps.log" 2>&1 || return $?; sleep 0.3; done; return 0; }   # 调度室那样一步一步走，泵自己不带夹具的常票：它派的活得靠它自己发的票（负向核对：launch 不带 FAC_INTERNAL，泵派的活又转回队列，三条红）
outside() { env -u FAC_INTERNAL "$@"; }   # 照外面敲的样子：不带夹具的常票
qjobs() { local d; for d in "$Q"/*/; do [ -d "$d" ] && basename "$d"; done; }   # 队列里的活名（队列目录里还有泵自己的 ready.tsv）
Q=.factory/queue
legacy_start_ready() {   # 0.14.0 起老项目缺的开工步骤也拦：普通业务夹具照“已经补齐开工”的成熟老项目搭
  bash "$F" init > "$T/legacy-init.out" 2>&1 || { cat "$T/legacy-init.out"; exit 1; }
  awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md
  cat > .factory/versions.md <<'E'
# 版本规划：自检夹具

| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 能用 | 1 | 走通 | 在做 |
E
  mkdir -p _tmp/factory/receipts
  grep -qF $'2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0' _tmp/factory/landed.tsv 2>/dev/null || \
    printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0\n' >> _tmp/factory/landed.tsv
  printf 'VERIFIED\t2026-01-02T00:00:00Z\tfactory-legacy-ready\tenga\tv2\t1\thash\tsha\n' > _tmp/factory/receipts/v2-legacy-ready
  commit_factory
  env -u FAC_INTERNAL FAC_ENGINES='enga engb' FAC_NONINTERACTIVE=1 bash "$F" start < /dev/null > "$T/legacy-start.out" 2>&1 || { cat "$T/legacy-start.out"; exit 1; }   # 真核一遍：M2 缓存和现实证据都留下，fac add 的 gate_mode 才算合规开工
  commit_factory   # fac start 的 P1 会补 .factory/config 草稿：开工核完再提交一次，泵派的活不撞“项目配置没进主线”
}
legacy_start_ready
qb() { mkdir -p "_tmp/factory/$1"; cat > "_tmp/factory/$1/brief.md"; }   # qb <活名>：任务书写进 _tmp/factory/<活名>/brief.md

# 1. fac add：任务书（头部写全）放进 .factory/queue/<活名>/，头部原样；没起工人；说已放进队列、等结果用 fac pump；调度室没在跑就顺带说清
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 任务\n' | qb qa
before="$(ls "$Q" 2>/dev/null)"; outside bash "$F" add qa > "$T/o" 2>&1; a=$?
has "$(cat "$T/o")" '已放进队列：qa（作者，enga）' && has "$(cat "$T/o")" '等结果用 fac pump'; b=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n' | cmp -s - <(head -4 "$Q/qa/brief.md") && grep -qx '# 任务' "$Q/qa/brief.md" && [ ! -e _tmp/factory/qa/out-enga/rc ] && [ -z "$(ls _tmp/factory/running 2>/dev/null)" ]; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; r=$?; ok "fac add <活名>：_tmp/factory/<活名>/brief.md 放进 .factory/queue/<活名>/，头部原样，没起工人；说已放进队列、等结果用 fac pump $([ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] || echo "rc=$a 说=$b 头部=$c")" $r
has "$(cat "$T/o")" '调度室没在跑' && has "$(cat "$T/o")" 'fac dispatch on' && has "$(cat "$T/o")" 'fac pump 自己会从队列派'; ok "调度室没在跑：fac add 照样放得进去，说清 fac dispatch on 拉起来、fac pump 自己派" $?
grep -qx "$T/r" "$HOME/.config/factory/dispatch/projects"; ok "fac add 顺手把项目登记进调度室" $?
steps 4; waitfor '[ -f _tmp/factory/qa/out-enga/rc ]' 30; d=$?; steps 8
[ $d = 0 ] && [ "$(cat _tmp/factory/qa/out-enga/rc 2>/dev/null)" = 0 ] && [ ! -e "$Q/qa/brief.md" ] && ! grep -q '旧写法' "$T/steps.log" ".factory/pump/qa.log"; r=$?; ok "fac add 放进去的，泵走一步真派得出去：工人跑了、出队，不转回队列（a=$a d=$d rc=$(cat _tmp/factory/qa/out-enga/rc 2>/dev/null) 队里=$([ -e "$Q/qa/brief.md" ] && echo 在 || echo 不在)）" $r
rm -rf "$Q"/qa-*   # qa 交活后 autocheck 可能在队列里排下 qa-审查/qa-验收，清掉免得撞乱后续 qjobs 和“前面还有 1 件”计数

# 2. 缺项、写错、同名：当场拒，队列不变（负向核对：parse_brief 拿掉“缺 角色：行”那条，b 红；fac_add_pre 拿掉同名的判断，f、g 红）
printf '引擎：enga 自检\n\n# 任务\n' | qb qb1; outside bash "$F" add qb1 > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '缺 角色：行'; b=$?
printf '角色：作者\n引擎：enga 自检\n时限：一会\n\n# 任务\n' | qb qc1; outside bash "$F" add qc1 > "$T/o2" 2>&1; c=$?; has "$(cat "$T/o2")" '时限写错' && has "$(cat "$T/o2")" '时限：90 分钟'; d=$?
# 时限后面跟一句说明的、正文里拿“时限：”“工作树：”开头说事的（老任务书大多这样，fac run 自己也会补一句），照收（负向核对：时限改回整行只许“N 分钟”，红；HEAD_ONLY_KEYS 清空，红）
printf '角色：作者\n引擎：enga 自检\n时限：2 分钟。到七成时间就收尾。\n\n# 任务\n工作树：就在你现在这棵，别乱跑\n时限：2 分钟。到七成时间就收尾：提交已完成的部分。\n' | qb qc2; outside bash "$F" add qc2 > "$T/o6" 2>&1; ok "时限后面带说明、正文里用头部的词开头说事：照样放得进队列" $?; rm -rf "$Q/qc2"
printf '角色：作者\n引擎：enga 自检\n资源：cpu=1 mem=1\n\n# 任务\n' | qb qd1; outside bash "$F" add qd1 >/dev/null 2>&1; cp "$Q/qd1/brief.md" "$T/qd1.keep"
printf '角色：审查\n引擎：engb 自检\n资源：cpu=1 mem=1\n\n# 任务\n' | qb qd1; outside bash "$F" add qd1 > "$T/o3" 2>&1; e=$?; has "$(cat "$T/o3")" '同名已在队列里：qd1'; f=$?
cmp -s "$T/qd1.keep" "$Q/qd1/brief.md" && [ ! -e "$Q/qb1" ] && [ ! -e "$Q/qc1" ] && [ "$(qjobs)" = qd1 ]; g=$?
[ $a = 2 ] && [ $b = 0 ] && [ $c = 2 ] && [ $d = 0 ] && [ $e = 2 ] && [ $f = 0 ] && [ $g = 0 ]; ok "fac add 缺角色、时限写错、同名已在队：当场拒、说清怎么写，队列里那份不动" $?
printf '角色：验收\n引擎：engb 自检\n作者工作树：_tmp/wt-x\n需要：无界面\n\n# 验\n' | qb qe1; outside bash "$F" add qe1 > "$T/o4" 2>&1; a=$?; has "$(cat "$T/o4")" '照样要能用的'
printf '角色：验收\n引擎：engb 自检\n作者工作树：_tmp/wt-x\n\n# 验\n## 照样要能用的\n没有收紧\n' | qb qe2; outside bash "$F" add qe2 > "$T/o5" 2>&1; b=$?
[ $a = 2 ] && [ $b = 2 ] && [ ! -e "$Q/qe1" ] && [ ! -e "$Q/qe2" ] && [ -s "$T/o5" ]; ok "验收任务书缺“照样要能用的”、缺“需要：”：当场拒，不放进去等泵挂起" $?
rm -rf "$Q/qd1"
printf '角色：作者
引擎：enga 自检
短验收：是
场所：两 个\n\n# 任务\n' | qb qz1; outside bash "$F" add qz1 > "$T/o6" 2>&1; a=$?
has "$(cat "$T/o6")" '短验收写错' && has "$(cat "$T/o6")" '只有验收活能写' && has "$(cat "$T/o6")" '场所写错' && has "$(cat "$T/o6")" '只写一个词' && [ $a = 2 ]; ok "作者的任务书写短验收、场所写了两个词：当场拒，说清谁能写、怎么写" $?
fo="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import pump; x=[{"name":"a","prio":9,"mtime":1,"front":False},{"name":"b","prio":1,"mtime":2,"front":True},{"name":"c","prio":9,"mtime":0,"front":False},{"name":"d","prio":5,"mtime":0,"front":False}]; print(" ".join(s["name"] for s in sorted(x, key=pump.queue_order)))' "$H/scripts")"; has "$fo" 'b c a d'; ok "头部“最前：是”排到最前，其余照优先级、先来后到 $fo" $?
printf '角色：作者
引擎：enga 自检
资源：cpu=1 mem=1\n最前：是\n\n# 任务\n' | qb qf0; outside bash "$F" add qf0 > "$T/o7" 2>&1; has "$(cat "$T/o7")" '前面还有 0 件'
printf '角色：作者
引擎：enga 自检
资源：cpu=1 mem=1\n\n# 任务\n' | qb qf9; outside bash "$F" add qf9 > "$T/o8" 2>&1; has "$(cat "$T/o8")" '前面还有 1 件：qf0'; ok "最前的排在普通的前面：fac add 说清前面还有谁" $?
rm -rf "$Q/qf0" "$Q/qf9"

# 3. 外面敲 fac run：不起工人，转进队列；引擎、角色、工作树、秒数、FAC_HOST 都在头部；说新写法和下一版删掉；退出 64
printf '# 审\n' | qb qr1
FAC_HOST=fh outside bash "$F" run enga qr1 _tmp/wt-x 90 审查 > "$T/o" 2>&1; a=$?
grep -qx '角色：审查' "$Q/qr1/brief.md" && grep -qx '引擎：enga 命令行点名' "$Q/qr1/brief.md" && grep -qx "工作树：$X" "$Q/qr1/brief.md" && grep -qx '时限：2 分钟' "$Q/qr1/brief.md" && grep -qx '场所：fh' "$Q/qr1/brief.md" && grep -qx '# 审' "$Q/qr1/brief.md"; b=$?
has "$(cat "$T/o")" 'fac run 是旧写法' && has "$(cat "$T/o")" '下一版删掉' && has "$(cat "$T/o")" 'fac add qr1'; c=$?
[ ! -e _tmp/factory/qr1/out-enga ] && [ -z "$(ls _tmp/factory/running 2>/dev/null)" ] && ! grep -q '"job":"qr1"' _tmp/factory/tally.jsonl; d=$?
[ $a = 64 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; r=$?; ok "外面敲 fac run：不起工人、转进队列，角色引擎工作树秒数 FAC_HOST 都在头部，退出 64 $([ $a = 64 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] || echo "rc=$a 头部=$b 说=$c 没起工人=$d")" $r
rm -rf "$Q/qr1"
printf '# 审\n' | qb qr2; outside bash "$F" run enga qr2 _tmp/wt-x 60 审查 > "$T/o" 2>&1; a=$?; FAKE_SAY='结论：YES' steps 5; waitfor '[ -f _tmp/factory/qr2/out-enga/rc ]' 30; b=$?; FAKE_SAY='结论：YES' steps 8
[ ! -e _tmp/wt-qr2 ] && [ "$(cat _tmp/factory/qr2/head 2>/dev/null)" = "$(git -C "$X" rev-parse HEAD)" ]; ok "审查审的是头部“工作树：”点名的那棵，不另从主线建一棵空的（负向核对：launch 里审查不看 named，红）" $?
[ $a = 64 ] && [ $b = 0 ] && [ "$(cat _tmp/factory/qr2/out-enga/rc 2>/dev/null)" = 0 ] && [ ! -e "$Q/qr2/brief.md" ] && has "$(cat ".factory/pump/qr2.log")" '== enga qr2 退出 0' && ! has "$(cat ".factory/pump/qr2.log")" '旧写法'; ok "转进队列的活泵派出去就真跑，不会又转回队列（死循环）" $?
printf '# 审\n' | qb qr3; FAC_FACTORY_MISMATCH=理由 outside bash "$F" run enga qr3 _tmp/wt-x 60 审查 > "$T/o" 2>&1; a=$?; grep -qx '绕过：项目配置 理由' "$Q/qr3/brief.md" && has "$(cat "$T/o")" '环境变量带不进队列' && has "$(cat "$T/o")" 'FAC_NO_QUEUE' && [ $a = 64 ]; r=$?; ok "FAC_FACTORY_MISMATCH 转成头部“绕过：项目配置 <理由>”；带不过去的环境变量点名说出（rc=${a}）" $r
[ $a = 64 ] || { echo "--qr3--"; cat "$T/o" | cut -c1-300; }
rm -rf "$Q/qr3"

# 4. 外面敲 fac accept（带 --short）：转进队列，作者工作树、--short 在头部；不带 --short 的从队列走完 VERIFIED，回执开得出
mkacc() { mk "$1" "$1"; printf '{"t":"x","job":"%s","engine":"enga","role":"作者","br":"factory-%s","ver":"x"}\n' "$1" "$1" >> _tmp/factory/tally.jsonl; }
mkacc qxs; printf '# 验收 qxs\n需要：无界面\n\n## 照样要能用的\n没有收紧\n' | qb qxs
outside bash "$F" accept qxs engb wt-qxs 60 --short > "$T/o" 2>&1; a=$?
grep -qx '角色：验收' "$Q/qxs/brief.md" && grep -qx '引擎：engb 命令行点名' "$Q/qxs/brief.md" && grep -qx "作者工作树：$T/r/_tmp/wt-qxs" "$Q/qxs/brief.md" && grep -qx '短验收：是' "$Q/qxs/brief.md" && grep -qx '时限：1 分钟' "$Q/qxs/brief.md" && grep -q '需要：无界面' "$Q/qxs/brief.md" && grep -q '没有收紧' "$Q/qxs/brief.md"; b=$?
[ $a = 64 ] && [ $b = 0 ] && [ ! -e _tmp/wt-acc-qxs ] && [ ! -e _tmp/factory/qxs/out-engb ] && has "$(cat "$T/o")" 'fac accept 是旧写法'; r=$?; ok "外面敲 fac accept --short：不建验收工作树、不起工人、转进队列，作者工作树和 --short 在头部，退出 64 $([ $a = 64 ] && [ $b = 0 ] || echo "rc=$a 头部=$b")" $r
rm -rf "$Q/qxs"
mkacc qx; printf '# 验收 qx\n需要：无界面\n\n## 照样要能用的\n没有收紧\n' | qb qx
FAKE_VERDICT=VERIFIED outside bash "$F" accept qx engb wt-qx 60 > "$T/o" 2>&1; a=$?
grep -qx '角色：验收' "$Q/qx/brief.md" && grep -qx "作者工作树：$T/r/_tmp/wt-qx" "$Q/qx/brief.md" && ! grep -q '^短验收：' "$Q/qx/brief.md"; b=$?
[ $a = 64 ] && [ $b = 0 ]; ok "外面敲 fac accept（不带 --short）：转进队列，头部没有短验收行" $?
FAKE_VERDICT=VERIFIED steps 8; waitfor '[ -s _tmp/factory/qx/accept.tsv ]' 40; c=$?; FAKE_VERDICT=VERIFIED steps 10
accst="$(cut -f6 _tmp/factory/qx/accept.tsv 2>/dev/null)"; bash "$F" receipt wt-qx qx > "$T/rcp.out" 2>&1; d=$?
[ $c = 0 ] && [ "$accst" = VERIFIED ] && [ $d = 0 ] && has "$(cat "$T/rcp.out")" '已记：engb 验 enga' && ! has "$(cat ".factory/pump/qx.log")" '旧写法' && [ ! -e "$Q/qx/brief.md" ]; ok "验收从队列走完：VERIFIED，fac receipt 开得出回执，泵派的 accept 不转回队列（等=${c} 结论=${accst} 回执=${d}）" $?
[ $c = 0 ] && [ $d = 0 ] || { echo "-- qx 的 accept 日志末尾--"; tail -15 ".factory/pump/qx.log" "$T/rcp.out" 2>/dev/null; }

# 4b. 派工账里查不到谁写的（主控自己改的）：验收任务书头部“改动作者：主会话”带得进去，验收走得完（负向核对：launch 里不设 FAC_AUTHOR，accept 退“查不到这份改动是哪家写的”，红）
mk qau qau; printf '角色：验收\n引擎：engb\n作者工作树：_tmp/wt-qau\n改动作者：主会话\n需要：无界面\n\n# 验收 qau\n## 照样要能用的\n没有收紧\n' | qb qau
outside bash "$F" add qau > "$T/o" 2>&1; a=$?; FAKE_VERDICT=VERIFIED steps 8; waitfor '[ -s _tmp/factory/qau/accept.tsv ]' 40; b=$?; FAKE_VERDICT=VERIFIED steps 10
[ $a = 0 ] && [ $b = 0 ] && [ "$(cut -f6 _tmp/factory/qau/accept.tsv 2>/dev/null)" = VERIFIED ]; r=$?; ok "主控自己改的：验收任务书头部写“改动作者：主会话”，从队列验得完" $r
[ $r = 0 ] || { echo "--qau a=$a b=$b--"; cat "$T/o"; tail -8 .factory/pump/qau.log; }

# 5. 伪造内部记号：照样进队列；票是给别的活的也不算、不撕（负向核对：run 里“internal_ok || 转队列”拿掉，三条全红——工人真跑了）
printf '# 查\n' | qb qf1; FAC_INTERNAL=1 bash "$F" run enga qf1 _tmp/wt-x 60 调研 > "$T/o" 2>&1; a=$?
printf '# 查\n' | qb qf2; tid="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import pump; print(pump.internal_ticket("别的活"))' "$H/scripts")"; FAC_INTERNAL="$tid" bash "$F" run enga qf2 _tmp/wt-x 60 调研 > "$T/o2" 2>&1; b=$?
[ $a = 64 ] && [ $b = 64 ] && [ -f "$HOME/.config/factory/internal/$tid" ] && [ ! -e _tmp/factory/qf1/out-enga ] && [ ! -e _tmp/factory/qf2/out-enga ] && grep -qx '角色：调研' "$Q/qf1/brief.md" && grep -qx '角色：调研' "$Q/qf2/brief.md"; ok "外面的环境里伪造内部记号（没票的、票是给别的活的）：照样进队列，不起工人" $?
printf '# 查\n' | qb qf3; printf '自检 99999999\n' > "$HOME/.config/factory/internal/sc-fake"   # 照夹具常票的样子造一张，写的进程号不是自己的长辈
FAC_INTERNAL=sc-fake bash "$F" run enga qf3 _tmp/wt-x 60 调研 > "$T/o3" 2>&1; a=$?
[ $a = 64 ] && [ -e "$Q/qf3/brief.md" ] && [ -f "$HOME/.config/factory/internal/sc-fake" ]; ok "照夹具常票的样子造一张（进程号不是自己的长辈）：不算，票也不撕" $?
rm -rf "$Q/qf1" "$Q/qf2" "$Q/qf3"

# 5b. 换版本当口：老版本正等额度的进程到点用新版接着跑，手里没有票。泵账上这件活就是它（进程是它的长辈，引擎、角色对得上）才真跑；
#     账上没有的、换了引擎或角色的、账上是别的进程的，都照样转队列（负向核对：internal_resume 总回 1，a 红；不比引擎角色，b、c 红；不比工作树，h 红；不比进程，d 红）
qst() { python3 -c 'import json,sys; p=".factory/pump/state.json"; d=json.load(open(p)); d.setdefault("inflight",{})["qold"]={"pid":int(sys.argv[1]),"engine":"enga","role":"调研","started":0,"worktree":sys.argv[2]}; json.dump(d,open(p,"w"))' "$1" "${2:-$X}"; }
qrs() { printf '# 查\n' | qb qold; FAC_RESUME=1 outside bash "$F" run "$1" qold _tmp/wt-x 30 "$2" > "$T/o$3" 2>&1; }
cp .factory/pump/state.json "$T/st.keep"; qrs enga 调研 0; e=$?; rm -rf "$Q/qold"; qst $$
qrs engb 调研 1; b=$?; rm -rf "$Q/qold"; qrs enga 设计 2; c=$?; rm -rf "$Q/qold"
qrs enga 调研 3; a=$?; has "$(cat "$T/o3")" '== enga qold 退出 0' && [ ! -e "$Q/qold" ]; g=$?
qst $$ "$PWD"; qrs enga 调研 5; h=$?; rm -rf "$Q/qold"; sleep 60 & qsp=$!; qst $qsp; qrs enga 调研 4; d=$?; kill $qsp; wait $qsp 2>/dev/null; rm -rf "$Q/qold"; cp "$T/st.keep" .factory/pump/state.json
[ "$a$b$c$d$e$g$h" = 0646464640"64" ]; r=$?; ok "换版本当口：泵派的老进程接着跑，不转回队列；换了引擎、角色、工作树的，不是泵那个进程的，账上没有的，照样进队列（${a} ${b} ${c} ${d} ${e} ${g} ${h}）" $r

# 5c. 在子目录里敲 fac add，头部写项目根相对的工作树：照收
mkdir -p _tmp/sub; printf '角色：审查\n工作树：_tmp/wt-x\n资源：cpu=1 mem=1\n\n# 审\n' | qb qsub; (cd _tmp/sub && outside bash "$F" add qsub) > "$T/o" 2>&1; ok "相对的工作树从项目根算，不看在哪个目录敲" $?; rm -rf "$Q/qsub"

# 6. 记号不进工人的环境：泵派的活里，工人看自己的环境没有 FAC_INTERNAL
printf '#!/usr/bin/env bash\nprintf "%s" "${FAC_INTERNAL:+带了}" > "$3/stdout.txt"; echo 0 > "$3/rc"\n' > "$EN/qenv"; chmod +x "$EN/qenv"
printf '角色：调研\n引擎：qenv 自检\n资源：cpu=0.1 mem=0.1\n\n# 查\n' | qb qg; outside bash "$F" add qg > "$T/o" 2>&1; a=$?; steps 5; waitfor '[ -f _tmp/factory/qg/out-qenv/rc ]' 30; b=$?; steps 8
[ $a = 0 ] && [ $b = 0 ] && [ ! -s _tmp/factory/qg/out-qenv/stdout.txt ]; ok "内部记号不写进工人的环境：泵派的活里工人看不到 FAC_INTERNAL（工人沙箱里跑 fac 照外面的规矩）" $?

# 7. 内部入口照旧：巡园、建验收 skill 是 fac 自己起 run，照样真跑（不转队列）
: > "$T/sw.out"; bash "$F" sweep enga > "$T/sw.out" 2>&1; a=$?
[ $a = 1 ] && has "$(cat "$T/sw.out")" '== enga garden-sweep-' && has "$(cat "$T/sw.out")" '巡园没交产出' && ! has "$(cat "$T/sw.out")" '旧写法' && [ "$(ls -d "$Q"/garden-sweep-* 2>/dev/null | wc -l | tr -d ' ')" = 0 ]; ok "巡园：fac sweep 自己起 run 照旧真跑（替身不写结果，跑完说没交产出），不转进队列" $?
bash "$F" verifier enga > "$T/vf.out" 2>&1; a=$?
has "$(cat "$T/vf.out")" '== enga verifier 退出 0' && ! has "$(cat "$T/vf.out")" '旧写法' && [ ! -e "$Q/verifier" ]; ok "建验收 skill：fac verifier 自己起 run 照旧真跑" $?
rm -rf "$Q/qg"

# 8. 等额度恢复后接着跑（FAC_RESUME 那条重起链）：fac 自己重起的一轮 run 要带着新发的票，不然会被当成外面敲的转进队列
#    （负向核对：fac_irun 里发票给第 1 个参数（工人名）而不是活名，这条红：退出 64、转进队列）
printf '# 查\n' | qb qres; mkdir -p "$HOME/.config/factory/cooldown"; echo "$(( $(date +%s) + 2 )) 自检额度" > "$HOME/.config/factory/cooldown/engb"
FAC_ENGINES=engb FAC_QUOTA_JITTER=0 FAC_QUOTA_POLL=0.2 bash "$F" run engb qres _tmp/wt-x 30 调研 > "$T/o" 2>&1; a=$?; rm -f "$HOME/.config/factory/cooldown/engb"
[ $a = 0 ] && has "$(cat "$T/o")" '== engb qres 退出 0' && [ ! -e "$Q/qres/brief.md" ] && has "$(cat "$T/o")" '到点自动接着跑'; ok "等额度恢复后接着跑：fac 自己重起的那一轮还是内部的，照旧跑完、不转进队列（rc=${a}）" $?
rm -rf "$Q/qres"
# 8b. 额度用完时有别家能接就马上换，不在 fac run 里原地等；换的那家跑完，不登记等额度
#     （负向核对：quota_alt 不看别家，仍找 engb 等，这条超时/不是 enga 跑完，红）
printf '# 查\n' | qb qres2; mkdir -p "$HOME/.config/factory/cooldown"; echo "$(( $(date +%s) + 900 )) 测试额度" > "$HOME/.config/factory/cooldown/engb"
FAC_ENGINES='enga engb' FAC_LOCAL_RUN=on bash "$F" run engb qres2 _tmp/wt-x 30 调研 > "$T/o" 2>&1; a=$?; rm -f "$HOME/.config/factory/cooldown/engb"
[ $a = 0 ] && has "$(cat "$T/o")" '== enga qres2 退出 0' && has "$(cat "$T/o")" '换 enga' && [ ! -e _tmp/factory/qres2/out-engb/cooldown ] && [ -z "$(ls _tmp/factory/quota-wait 2>/dev/null)" ]; ok "额度用完有别家能接：马上换另一家跑完，不在 fac run 里原地等（rc=${a}）" $?
rm -rf "$Q/qres2" _tmp/factory/qres2
# 8c. 跑起来以后才撞上额度用完（输出目录留下 cooldown）：有别家能接也马上换，不原地等；
#     点名的理由写“只有那家能做”的等它恢复，不换
#     （负向核对：quota_alt 不看别家，第一条等超时/不是 enga 跑完，红；quota_only_that 不看理由，第二条换到 enga，红）
cat > "$EN/qex" <<'EX'
#!/usr/bin/env bash
[ "${1:-}" = --quota ] && exit 3
out="$3"; printf '%s\n' "$(( $(date +%s)+900 )) 测试额度" > "$out/cooldown"; printf '额度没了\n' > "$out/stderr.txt"; echo 1 > "$out/rc"; exit 1
EX
chmod +x "$EN/qex"
printf '# 查\n' | qb qres3
FAC_ENGINES='enga qex' FAC_LOCAL_RUN=on bash "$F" run qex qres3 _tmp/wt-x 30 调研 > "$T/o" 2>&1; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '== enga qres3 退出 0' && has "$(cat "$T/o")" '换 enga 接着跑：qex 额度用完' && [ -z "$(ls _tmp/factory/quota-wait 2>/dev/null)" ]; b=$?
rm -f "$EN/qex" "$HOME/.config/factory/cooldown/qex"; rm -rf _tmp/factory/qres3
printf '角色：调研\n引擎：engb 只有那家能做\n资源：cpu=0.1 mem=0.1\n# 查\n' | qb qonly
mkdir -p "$HOME/.config/factory/cooldown"; echo "$(( $(date +%s) + 2 )) 自检额度" > "$HOME/.config/factory/cooldown/engb"
FAC_ENGINES='enga engb' FAC_LOCAL_RUN=on FAC_QUOTA_JITTER=0 FAC_QUOTA_POLL=0.2 bash "$F" run engb qonly _tmp/wt-x 30 调研 > "$T/o2" 2>&1; c=$?
rm -f "$HOME/.config/factory/cooldown/engb"; rm -rf _tmp/factory/qonly
[ $c = 0 ] && has "$(cat "$T/o2")" '== engb qonly 退出 0' && has "$(cat "$T/o2")" '到点自动接着跑' && ! has "$(cat "$T/o2")" '换 enga'; d=$?
[ "$a$b$c$d" = 0000 ]; r=$?
ok "额度用完跑起来以后才撞上：有别家能接马上换另一家跑完；理由是“只有那家能做”的等它恢复、不换" $r

# 9. “需要：”写了不认识的词：fac add 当场拒、说清哪个词不认识/认得的词/最像的；直接放进队列的，泵收活时挂起并叫醒主控
#    （负向核对：fac_add_pre 去掉 needs 校验，a、c 红；scan_queue 不接 need_errors，泵那两条红）
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.1 mem=0.1\n需要：浏览器\n\n# 任务\n' | qb qbad
outside bash "$F" add qbad > "$T/o" 2>&1; a=$?
has "$(cat "$T/o")" '浏览器' && has "$(cat "$T/o")" '不认识' && has "$(cat "$T/o")" '认得的词' && has "$(cat "$T/o")" 'node' && has "$(cat "$T/o")" '界面验收' && has "$(cat "$T/o")" '最像' && has "$(cat "$T/o")" '不用写'; b=$?
[ $a = 2 ] && [ $b = 0 ] && [ ! -e "$Q/qbad" ] && [ ! -e "$Q/qbad/brief.md" ]; c=$?
# 显式登记过的工具名算认得（按项目 .factory/build-tools 登记，不是按构建文件猜）
printf 'mybuild\n' > .factory/build-tools
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.1 mem=0.1\n需要：mybuild\n\n# 任务\n' | qb qreg
outside bash "$F" add qreg > "$T/o2" 2>&1; d=$?; [ -e "$Q/qreg/brief.md" ]; e=$?
rm -rf "$Q/qreg" .factory/build-tools
# 直接放进队列：泵收活时挂起单件、写叫醒事件，话里带同样的信息，不派出去
mkdir -p "$Q/qdirect"; printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.1 mem=0.1\n需要：浏览器\n\n# 任务\n' > "$Q/qdirect/brief.md"
outside bash "$F" pump --step --max 1 > "$T/o3" 2>&1; f=$?
grep -q '"job": "qdirect"' .factory/pump/events.jsonl && grep -q '"reason": "任务书写错"' .factory/pump/events.jsonl && grep -q '浏览器' .factory/pump/events.jsonl && grep -q '认得的词' .factory/pump/events.jsonl && grep -q '界面验收' .factory/pump/events.jsonl && grep -q '最像' .factory/pump/events.jsonl; g=$?
! grep -q '"qdirect"' "$T/o3" || ! grep -q '"launched": \["qdirect"\]' "$T/o3"; h=$?
[ ! -e _tmp/factory/qdirect/out-enga ] && [ "$(python3 -c 'import json,sys; print("yes" if "qdirect" in json.load(open(sys.argv[1])).get("suspended",{}) else "no")' .factory/pump/state.json)" = yes ]; i=$?
rm -rf "$Q/qdirect"
[ "$a$b$c$d$e$f$g$h$i" = "200000000" ]; r=$?; [ $r = 0 ] || echo "--qbad rc=$a 话=$b 队列=$c 登记=$d/$e 泵=$f 事件=$g 没派=$h 挂起=$i--"
ok "“需要：”写了工厂不认识的词：fac add 当场拒，说清哪个词、认得的词、最像的；显式登记过的算认得；直接放进队列的泵收活时挂起并叫醒主控" $r
