echo "== 泵一步（--step）和调度室接口（全在本机假工人，不连真机器）"
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"   # macOS 没有 timeout
CF="$HOME/.config/factory"; mkdir -p "$CF/ext"
cd "$T/r" || exit 2
rm -rf "$CF/leases" "$CF/probe" "$CF/dispatch" .factory/queue .factory/pump; rm -f "$CF/places" .factory/places
printf 'FAC_UI=no\n' > .factory/config   # 缺省当纯命令行项目；ui 那条用例自己拿掉再恢复
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
out="$3"; job=$(basename "$(dirname "$out")")
rc=0; say=""
case "$job" in *pqlim*) : > "$out/ratelimit.txt" ;; *pqout*) rc=1; : > "$out/quota-exhausted.txt" ;; esac
case "$job" in
  *sbad*) rc=3 ;;
  prst) if [ "${FAC_WORKER_ROLE:-}" = 作者 ] && grep -q '^类型：返工' "$2" 2>/dev/null; then sleep 3; else sleep 0.2; fi ;;   # 返工那件留时间杀泵
  pmm*) sleep 1 ;;
  *slow*) sleep 4 ;;
  *) sleep 0.2 ;;
esac
case "$job" in
  *fen*-验收) say="$(printf '上一轮写的是：\n```\nVERIFIED\n```\n> VERIFIED\n结论：判不了')" ;;
  *nv*-验收) say='- 结论：**NOT_VERIFIED**；证据写了' ;;
  *no1*) say="结论：NO" ;;
  praw-验收|prst-验收) if [ -f "$(dirname "$out")/again" ]; then say="结论：YES"; else say=$'结论：NO\n[阻断] a.py:3 保存时丢字段。怎样算改好：保存后字段还在'; : > "$(dirname "$out")/again"; fi ;;   # 第一次 NO、返工后 YES
  p3no-验收) say=$'结论：NO\n[阻断] c.py:1 还是错。怎样算改好：改对 c.py' ;;
  *-审查|*-验收) say="结论：YES" ;;
esac
printf '%s\n' "${4:-}" > "$out/tmo"
case "$job" in
  *-审查|*-验收) ;;   # 评审、验收不改产品代码
  *) echo "$job $RANDOM" >> "$1/change.txt"; git -C "$1" add change.txt 2>/dev/null && git -C "$1" commit -qm "$job 作者改动" 2>/dev/null || : ;;
esac
case "$job" in
  *-验收)
    vd=VERIFIED; tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; fail=""
    case "$job" in
      *novd*|*fen*) vd= ;;
      *wronground*) tok=r0-别的轮 ;;
      *nv*|*no1*) vd=NOT_VERIFIED; fail="没过：下单走不通" ;;
      *prace-验收|*prearly-验收|*pgap-验收) [ -d "$out/old" ] || { vd=NOT_VERIFIED; fail="没过：下单走不通"; } ;;
      praw-验收|prst-验收) if [ -f "$(dirname "$out")/v1" ]; then vd=VERIFIED; else vd=NOT_VERIFIED; fail="没过：保存时丢字段"; : > "$(dirname "$out")/v1"; fi ;;   # 第一次 NO、返工后 YES
      pnov-验收) vd= ;;   # 收工了没写 verdict：报告里写着 YES 也不算
      p3no-验收) vd=NOT_VERIFIED; fail="没过：c.py:1 还是错" ;;
    esac
    if [ -n "$vd" ]; then
      ed="$1/_tmp/evidence"; mkdir -p "$ed"; echo 步骤 > "$ed/1.txt"
      { printf '%s\n' "$vd"; printf '轮次：%s\n' "$tok"; printf '体检：0\n'; [ -z "$fail" ] || printf '%s\n' "$fail"; printf '跳过的地图行：无\n'; } > "$ed/verdict"
    else
      mkdir -p "$1/_tmp/evidence"; echo 步骤 > "$1/_tmp/evidence/1.txt"
    fi ;;
esac
printf '报告\n%s\n' "$say" > "$out/stdout.txt"
echo "$rc" > "$out/rc"; exit "$rc"
E
cp "$EN/zcode" "$EN/devin"; chmod +x "$EN/zcode" "$EN/devin"
export FAC_ENGINES="zcode devin"
qjob() { mkdir -p ".factory/queue/$1"; if [ "$2" = 验收 ]; then printf '角色：%s\n引擎：%s 自检\n资源：cpu=%s mem=1\n%s\n# 任务\n## 照样要能用的\n没有收紧\n' "$2" "$3" "$4" "$5"; else printf '角色：%s\n引擎：%s 自检\n资源：cpu=%s mem=1\n%s\n# 任务\n' "$2" "$3" "$4" "$5"; fi > ".factory/queue/$1/brief.md"; }
runstep() { bash "$F" pump --step --max "${1:-1}" > "$T/step.out" 2>&1; }
hasf() { grep -qF -- "$2" <<<"$1"; }
jj() { python3 -c 'import json,sys; print(json.dumps(json.loads(open(sys.argv[1], encoding="utf-8").read().strip().splitlines()[-1]), ensure_ascii=False, sort_keys=True))' "$T/step.out"; }
waitfor() { local i; for i in $(seq 1 $(( ${2:-240} * 5 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }
# 在跑的账里每件活的进程都真退了才算收尾（占用先放、进程后退，固定等 0.6 秒在慢机器上不够：2026-12-15 macOS CI 红过）
gone() { waitfor 'python3 -c '"'"'import json,os,sys
for x in json.load(open(".factory/pump/state.json")).get("inflight",{}).values():
    try: os.kill(int(x.get("pid") or 0) or 999999999, 0); sys.exit(1)
    except (OSError, OverflowError): pass'"'"'' 40; }
killgrp() { [ -n "$1" ] && [ "$1" != "$$" ] && kill -- -"$1" 2>/dev/null || :; }
killsteps() { local fp; for fp in $(python3 -c 'import json; print(" ".join(str(x.get("pid","")) for x in json.load(open(".factory/pump/state.json")).get("inflight",{}).values()))' 2>/dev/null); do killgrp "$fp"; done; }
evc() { wc -l < .factory/pump/events.jsonl 2>/dev/null | tr -d ' '; }
cln() { killsteps; rm -rf .factory/queue .factory/pump "$CF/leases" "$CF/near-limit"; }

# ps1. 一步的 JSON 形状：最后一行是 JSON 带全部键；队列空了事件只写一次；拿不到泵锁退 11
#     （负向核对：不写 dedupe，第二步再写一行“队列空了”，evc 变 2，红；不拿锁或不退 11，调度室和主幕僚的泵双派，rc!=11，红）
cln
runstep; a=$?
J="$(jj)"; hasf "$J" '"launched": []' && hasf "$J" '"waiting": []' && hasf "$J" '"inflight": 0' && hasf "$J" '"cpu": 0.0' && hasf "$J" '"suspended": []' && hasf "$J" '"events": 1' && hasf "$J" '"stop": ""'; b=$?
[ "$(evc)" = 1 ] && grep -q '"reason": "队列空了"' .factory/pump/events.jsonl; c=$?
runstep; d=$?; [ "$(evc)" = 1 ]; e=$?
python3 -c 'import sys,time; sys.path.insert(0,sys.argv[1]+"/scripts"); import pump; pump.lock_pump(sys.argv[2]); print("held", flush=True); time.sleep(30)' "$H" "$PWD" > "$T/lockheld" 2>&1 & LKPID=$!
waitfor 'grep -q held "$T/lockheld" 2>/dev/null'; f=$?
runstep; g=$?
kill "$LKPID" 2>/dev/null; wait "$LKPID" 2>/dev/null
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ "$g" = 11 ]; ok "泵一步·JSON 形状全键、队列空了只写一次、拿不到泵锁退 11" $?
cln

# ps2. 任务书写错：挂起单件写事件，同项目别的活照派；任务书改了自动解除；同件同因不重复写
#     （负向核对：不挂起，每一步都重写事件、第二行出现，红；别的活不照派，launched 没有 pgood，红；改了不解除，pbad 永远不派，红）
mkdir -p .factory/queue/pbad; printf '引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pbad/brief.md   # 缺 角色：行
qjob pgood 作者 zcode 0.5 ""
runstep 2; a=$?
J="$(jj)"; hasf "$J" '"pgood"' && hasf "$J" '"suspended": ["pbad"]' && hasf "$J" '"stop": ""'; b=$?
grep -q '"job": "pbad"' .factory/pump/events.jsonl && grep -q '"reason": "任务书写错"' .factory/pump/events.jsonl; c=$?
runstep 2; d=$?; [ "$(grep -c '任务书写错' .factory/pump/events.jsonl)" = 1 ]; e=$?
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pbad/brief.md
runstep 2; g=$?
grep -q '^派：pbad' "$T/step.out"; h=$?
J="$(jj)"; hasf "$J" '"suspended": []'; i=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ]; ok "泵一步·任务书写错挂起单件、别的活照派、改了解除、事件不重复" $?
cln; rm -rf _tmp/wt-pbad _tmp/wt-pgood _tmp/factory/pbad _tmp/factory/pgood

# ps2a. 干完就得有人知道（2026-12-15 四个项目八件活干完没通知）：① 作者交活、没配验收审查，写“交活了”；② 只排了验收、过了，写“验收 YES”；
#       ③ 验收人写 NOT_VERIFIED 认成 NO，不再报“判不了”；④ 同一件第二轮结果和上一轮一字不差，照样再写一条；两道都过了写“可以合了”；代码块里的 VERIFIED 不算过；⑤ 任务书写 90 分钟就给 90 分钟，不再追加一行 30 分钟
#      （负向核对：① 去掉那句 append_event，红；② 去掉 elif step_mode，红；③ round_result 不认三个词，红；④ 去掉 forget_events，第二轮没有新事件，红；⑤ launch 改回 1800，红）
export FAC_AUTO_REWORK=off   # 这条验的是通知。自动返工开着时，有作者任务书的件判了 NO 走返工、不叫醒，队列里也会多出返工件（见 ps6b）；这里关掉它照老做法验
evr() { grep -c "\"job\": \"$1\", \"reason\": \"$2\"" .factory/pump/events.jsonl 2>/dev/null; }
reap1() { local i; for i in $(seq 1 60); do gone; runstep 0; [ "$(evr "$1" "$2")" = "$3" ] && return 0; sleep 0.2; done; return 1; }
cln; qjob plone 作者 zcode 0.5 "- 时限：90 分钟。到七成就收尾"; runstep 1; reap1 plone 交活了 1; a=$?
[ "$(cat _tmp/factory/plone/out-zcode/tmo)" = 5400 ] && ! grep -q '^时限：30 分钟' _tmp/factory/plone/brief.md; e=$?
qjob plone-验收 验收 devin 0.5 ""; runstep 1; reap1 plone "验收 YES" 1; b=$?
qjob pnv 作者 zcode 0.5 ""; runstep 1; reap1 pnv 交活了 1; qjob pnv-验收 验收 devin 0.5 ""; runstep 1; reap1 pnv "验收 NO" 1; c=$?
qjob pnv-验收 验收 devin 0.5 "第二轮"; runstep 1; reap1 pnv "验收 NO" 2; d=$?
qjob pfen 作者 zcode 0.5 ""; runstep 1; reap1 pfen 交活了 1; qjob pfen-验收 验收 devin 0.5 ""; runstep 1; reap1 pfen "验收 判不了" 1; d=$((d+$?))   # 代码块、引用里的 VERIFIED 不算过
printf '%s\n' '```' VERIFIED '```' > _tmp/factory/pfen-验收/out-devin/stdout.txt; [ -z "$(bash "$F" result pfen-验收 | cut -f2)" ]; d=$((d+$?))
printf 'VERIFIED\n轮次：%s；体检：0；跳过的地图行：无\n' "$(cat _tmp/factory/pfen-验收/round)" > _tmp/factory/pfen-验收/out-devin/stdout.txt; [ "$(bash "$F" result pfen-验收 | cut -f2)" = YES ]; d=$((d+$?))   # 轮次后面同一行接着写别的
python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import pump; r=sys.argv[2]; pump.mark_read(r, max([int(e.get("id",0)) for e in pump.unread_events(r)] or [0]))' "$H" "$PWD"   # 主控把前面的事件读掉了（fac pump 等事件时做的事）：泵按类型派活以后，等主控处理的件（没读的事件算）满 3 个就刹车、不放新的作者活
qjob ptwo 作者 zcode 0.5 ""; runstep 1; reap1 ptwo 交活了 1; qjob pnv-审查 审查 devin 0.5 ""; qjob ptwo-验收 验收 devin 0.5 ""; qjob ptwo-审查 审查 devin 0.5 ""; runstep 3; reap1 ptwo 可以合了 1; b=$((b+$?)); cln   # 两道都过了也要说一声
qjob pdes 调研 zcode 0.5 "时限：08 分钟"; runstep 1; reap1 pdes 交活了 1 && [ "$(cat _tmp/factory/pdes/out-zcode/tmo)" = 480 ]; f=$?
cp _tmp/factory/pnv-验收/brief.run.md "$T/brun"; sed '/^证据目录：/d' "$T/brun" > _tmp/factory/pnv-验收/brief.run.md; [ "$(bash "$F" result pnv-验收 | cut -f2)" = 判不了 ]; g=$?   # 不是验收的报告里出现这三个词，不算结论
[ "$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import pump; print([pump.brief_seconds(x)//60 for x in ("时限：大约 90 分钟","- 时限：45 分钟（到七成收尾）","时限：0 分钟","时限：9999 分钟","没写")])' "$H")" = "[90, 45, 30, 180, 30]" ]; g=$((g+$?))
[ "$a$b$c$d$e$f$g" = 0000000 ]; r=$?; [ $r = 0 ] || { echo "--ps2a 调研=$f 非验收或时限写法=$g 交活=$a 验收过=$b 认NO=$c 第二轮=$d 时限=$e--"; cat .factory/pump/events.jsonl "$T/step.out"; }
ok "泵一步·干完都有通知：作者交活、单独一道验收过了、第二轮同样的结果都写事件；NOT_VERIFIED 认成 NO；时限照任务书写的给" $r
unset FAC_AUTO_REWORK

# ps2b. 干完了、远程那份没收干净（占用标着保留、起它的进程已退）：结果照收、写通知，只收一次，不占核；工人没确认停的保留占用照样占着
#      （负向核对：active_project_leases 不剔掉它，一直当在跑，没有事件，红；free_detail 不看 idle，空出核少 4，红；带 idle 的也没区分，第二条占用不扣，红）
cln; qjob pheld 作者 zcode 0.5 ""; runstep 1; gone; mkdir -p "$CF/leases"; for i in $(seq 1 50); do ls "$CF/leases" | grep -q pheld || break; sleep 0.1; done
printf '拉回失败：拉回或清理没成（驱动退出 3），远程工作目录保留\n' > _tmp/factory/pheld/out-zcode/envfail
python3 - "$CF/leases/fh__r__pheld-zcode" "$(basename "$PWD")" <<'PYH'
import json,sys,time
json.dump({"place":"fh","place_type":"host","project":sys.argv[2],"job":"pheld","engine":"zcode","role":"作者","kind":"worker","cpu":4,"mem":4,"pid":999999,"proc_start":"1","ts":time.time()-600,"held":"拉回或清理失败，待恢复"},open(sys.argv[1],"w"))
PYH
touch -t 202001010000 "$T/oldrc"; python3 - "$H" "$PWD" <<'PYU' > "$T/unre"; u=$?
import os,sys,json,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import dispatch
rc=sys.argv[2]+"/_tmp/factory/pheld/out-zcode/rc"; now=os.path.getmtime(rc)
print(len(dispatch.unreaped(sys.argv[2],now+400)), len(dispatch.unreaped(sys.argv[2],now+10)))
PYU
runstep 0; a=$?; [ "$(evr pheld 交活了)" = 1 ] && grep -q '远程没收干净（拉回失败' .factory/pump/events.jsonl; b=$?
J="$(jj)"; hasf "$J" '"inflight": 0' && hasf "$J" '"cpu": 0.0'; c=$?
runstep 0; runstep 0; [ "$(evr pheld 交活了)" = 1 ]; d=$?
python3 "$H/scripts/placing.py" hold --path "$CF/leases/fh__r__pheld-zcode" --why x --idle; python3 - "$H" "$CF/leases/fh__r__pheld-zcode" <<'PYI'; e=$?
import json,sys
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
f={"cpu":8,"loadfree":8,"memfree":8}; x=json.load(open(sys.argv[2])); y=dict(x); y.pop("idle")
sys.exit(0 if placing.free_detail(f,[x])[0]==8 and placing.free_detail(f,[y])[0]<8 else 1)
PYI
[ "$a$b$c$d$e$u" = 000000 ] && [ "$(cat "$T/unre")" = "1 0" ]; r=$?; [ $r = 0 ] || { echo "--ps2b 步=$a 通知=$b 不占=$c 只一次=$d idle=$e 健康=$u $(cat "$T/unre")--"; cat .factory/pump/events.jsonl; }
ok "泵一步·远程没收干净的活照样收结果、写一次通知，工人停了的不占核；干完 5 分钟没人收的 fac health 报出来" $r
# ps2d. 主会话自己 fac run 的活：被它停掉以后，泵不塞回队列重派、不写事件（负向核对：pump_owned 总回 True，队列里多出这件，红）。
#       工人干完了、起它的进程一直不退：写一次“收尾卡住”（负向核对：去掉 wrapup_stuck，没有事件，红）
cln; mkdir -p _tmp/factory/pman; printf '角色：作者\n资源：cpu=0.5 mem=1\n# 任务\n' > _tmp/factory/pman/brief.md; mkdir -p .factory/pump "$CF/leases"; echo '{}' > .factory/pump/state.json
sleep 300 & sp1=$!; mkl() { python3 - "$H" "$CF/leases/fh__r__$1-zcode" "$(basename "$PWD")" "$1" "$2" "$3" <<'PYL'
import json,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
json.dump({"place":"fh","place_type":"host","project":sys.argv[3],"job":sys.argv[4],"engine":"zcode","role":"作者","kind":"worker","cpu":0.5,"mem":1,"pid":int(sys.argv[5]),"proc_start":placing.process_start(int(sys.argv[5])),"ts":time.time()-int(sys.argv[6])},open(sys.argv[2],"w"))
PYL
}
mkl pman $sp1 5; runstep 0; hasf "$(jj)" '"inflight": 1'; a=$?
kill $sp1; wait $sp1 2>/dev/null; rm -f "$CF"/leases/*pman*; runstep 0; [ ! -e .factory/queue/pman ] && ! grep -q pman .factory/pump/events.jsonl; b=$?
sleep 300 & sp2=$!; mkdir -p _tmp/factory/pstk/out-zcode; echo '# x' > _tmp/factory/pstk/brief.md; mkl pstk $sp2 900; : > .factory/pump/pstk.log; echo 0 > _tmp/factory/pstk/out-zcode/rc; echo 好 > _tmp/factory/pstk/out-zcode/stdout.txt
runstep 0; [ "$(evr pstk 收尾卡住)" = 0 ]; c=$?
mkdir -p _tmp/factory/quota-wait; printf '4102444800\t%s\tzcode\tpstk\t/x\t60\t作者\n' "$sp2" > _tmp/factory/quota-wait/pstk@zcode; FAC_PUMP_WRAPUP_S=0 runstep 0; [ "$(evr pstk 收尾卡住)" = 0 ]; c=$((c+$?))   # 在等额度恢复的不算收尾卡住（负向核对：不看 quota-wait，红）
printf '1\t%s\tzcode\tpstk\t/x\t60\t作者\n' "$sp2" > _tmp/factory/quota-wait/pstk@zcode   # 登记早过了点、没人收走的不算在等：下面照样报（负向核对：只看登记在不在，下面不报，红）
FAC_PUMP_WRAPUP_S=0 runstep 0; FAC_PUMP_WRAPUP_S=0 runstep 0; [ "$(evr pstk 收尾卡住)" = 1 ]; d=$?
mv _tmp/factory/pstk/out-zcode/rc _tmp/factory/pstk/out-zcode/worker-rc; echo '{}' > .factory/pump/state.json; rm -f .factory/pump/events.jsonl; FAC_PUMP_WRAPUP_S=0 runstep 0; FAC_PUMP_WRAPUP_S=0 runstep 0; [ "$(evr pstk 收尾卡住)" = 1 ]; d=$((d+$?))   # 远程的活收尾中只有 worker-rc，没有 rc
kill $sp2; wait $sp2 2>/dev/null; rm -f "$CF"/leases/*pstk*; rm -rf _tmp/factory/quota-wait
[ "$a$b$c$d" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--ps2d 认出=$a 不重派=$b 没到点不说=$c 说一次=$d--"; cat .factory/pump/events.jsonl "$T/step.out"; ls .factory/queue; }
ok "泵一步·主会话自己派的活停掉以后泵不接手、不重派；工人干完、收尾卡住的写一次事件" $r
cln; rm -rf _tmp/factory/pman _tmp/factory/pstk _tmp/wt-pdes _tmp/factory/pdes _tmp/wt-plone _tmp/wt-pnv _tmp/wt-pheld _tmp/factory/plone* _tmp/factory/pnv* _tmp/factory/pheld

# ps2c. 调度室换版、重启断几秒：主会话等着的 fac pump 接着等，重启后来的事件照样打出来；真停了过宽限才说不在跑
#      （负向核对：一看不在跑就退，第一条拿不到事件，红；宽限后还不退，第二条超时，红）
cln; mkdir -p .factory/pump "$CF/dispatch"; echo '{}' > .factory/pump/state.json; qjob pwait 作者 zcode 99 ""
alive() { python3 - "$H" "$$" <<'PYA' > "$CF/dispatch/alive"
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
print(sys.argv[2], placing.process_start(int(sys.argv[2])), time.time())
PYA
}
alive; timeout 60 bash "$F" pump > "$T/w1" 2>&1 & wp=$!
sleep 3; rm -f "$CF/dispatch/alive"; sleep 4; kill -0 $wp 2>/dev/null; a=$?
alive; echo '{"id": 1, "t": "x", "job": "pwait", "reason": "重启后的事", "action": "看看"}' > .factory/pump/events.jsonl; wait $wp; b=$?; grep -q '^叫醒：重启后的事' "$T/w1"; c=$?
alive; ( sleep 2; rm -f "$CF/dispatch/alive" ) & FAC_PUMP_DISPATCH_GRACE_S=2 timeout 40 bash "$F" pump > "$T/w2" 2>&1; d=$?; wait; grep -q '调度室不在跑了' "$T/w2"; e=$?
[ "$a$b$c$d$e" = 00000 ]; r=$?; [ $r = 0 ] || { echo "--ps2c 还在等=$a 退=$b 拿到=$c 宽限后退=$d 说了=$e--"; cat "$T/w1" "$T/w2"; }
ok "泵等事件·调度室重启断几秒接着等、重启后的事件拿得到；真停了过宽限才退" $r
rm -rf "$CF/dispatch"; cln


# psb. 主检出 .factory 不一致走队列这条路（调度室叫的一步）：挂起单件，事件第一句是闸的原话、带着该加的那一行、日志路径在后面；
#      任务书头部加了“绕过：项目配置 <理由>”自动解除照派，bypass.tsv 多一条，工人那份 brief.run.md 不带这一行；list 里别的闸照样挂起
#      （负向核对：launch 不把理由带给 fac run，加了解除以后又拦一次、launched 里没有 pbx，f 红；摘掉 worker_brief，g 红；名单加进“验收”，h 的 pbz 派出去了，红）
cln; echo x > .factory/pb.tmp
mkdir -p .factory/queue/pbx; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pbx/brief.md
runstep; a=$?   # 这一步派出去，fac run 一起动就被闸拦下（退 2）；结果是下一步才收的
waitfor '[ -s .factory/pump/pbx.fac-rc ]' 60; i=$?
runstep; a2=$?
J="$(jj)"; hasf "$J" '"suspended": ["pbx"]' && hasf "$J" '"launched": []'; b=$?
python3 -c 'import json,sys; rows=[json.loads(l) for l in open(sys.argv[1], encoding="utf-8")]; e=[r for r in rows if r.get("job")=="pbx"][-1]; print(e["reason"]); print(e["action"])' .factory/pump/events.jsonl > "$T/pbx.ev"; c=$?
grep -q '^主检出的 .factory 和 main 主线对不上： .factory 有 1 个文件（.factory/pb.tmp） *没进主线提交：提交 .factory$' "$T/pbx.ev" && grep -q '^pbx 没跑起来。确要照这份干：.*绕过：项目配置 <理由>.*。日志：.factory/pump/pbx.log$' "$T/pbx.ev"; d=$?
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n绕过：项目配置 这一份就这么干\n# 任务\n' > .factory/queue/pbx/brief.md
runstep; e=$?
J="$(jj)"; hasf "$J" '"pbx"' && hasf "$J" '"suspended": []'; f=$?
waitfor '[ -s _tmp/factory/pbx/brief.run.md ] && grep -q pbx _tmp/factory/bypass.tsv 2>/dev/null' 60
grep -q $'\t项目配置不一致\tpbx\t这一份就这么干$' _tmp/factory/bypass.tsv && [ -s _tmp/factory/pbx/brief.run.md ] && ! grep -q '绕过：' _tmp/factory/pbx/brief.run.md && grep -q '^绕过：项目配置 这一份就这么干$' _tmp/factory/pbx/brief.md; g=$?
killsteps; rm -f .factory/pb.tmp; cln
mkdir -p .factory/queue/pbz; printf '角色：验收\n引擎：devin 自检\n资源：cpu=0.5 mem=1\n需要：无界面\n绕过：验收 就当验过了\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/pbz/brief.md
runstep; h=$?
J="$(jj)"; hasf "$J" '"suspended": ["pbz"]' && hasf "$J" '"launched": []' && grep -q '"job": "pbz", "reason": "任务书写错"' .factory/pump/events.jsonl && grep -q '不在能绕的名单里' .factory/pump/events.jsonl && ! grep -q pbz _tmp/factory/bypass.tsv 2>/dev/null; h=$?
[ $a = 0 ] && [ "$i" = 0 ] && [ "$a2" = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ]; ok "泵一步·主检出 .factory 不一致：挂起，叫醒第一句是原因、给出该加的那一行、日志在后面；头部写了“绕过：项目配置 <理由>”自动解除照派，工人那份不带这行；名单外的闸写了照样挂起 $a$i$a2$b$c$d$e$f$g$h" $?
cln
# ps3. 验收任务书没二选一：挂起单件（不是环境失败、不占整轮），写上“需要：无界面”自动解除照派
#     （负向核对：当成普通放不下留队，suspended 空，红；写了行还不解除，不派，红）
rm -f .factory/config
mkdir -p .factory/queue/pui; printf '角色：验收\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/pui/brief.md
runstep 1; a=$?
J="$(jj)"; hasf "$J" '"suspended": ["pui"]' && hasf "$J" '"launched": []' && hasf "$J" '"stop": ""'; b=$?
grep -q '"reason": "ui 没二选一"' .factory/pump/events.jsonl; c=$?
printf '角色：验收\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n需要：无界面\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/pui/brief.md
runstep 1; d=$?
grep -q '^派：pui' "$T/step.out"; e=$?
printf 'FAC_UI=no\n' > .factory/config
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵一步·验收没二选一挂起单件，写了无界面自动解除照派" $?
cln; rm -rf _tmp/wt-pui _tmp/factory/pui

# ps4. 已双 YES 等合并：同名同文挂起不重跑，内容改了照派新一轮
#     （负向核对：不挂起，重复派同名同文，launched 里有 pdy，红）
mkdir -p .factory/queue/pdy .factory/pump; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pdy/brief.md
pdh=$(python3 -c 'import hashlib; print(hashlib.sha256(open(".factory/queue/pdy/brief.md","rb").read()).hexdigest())')
python3 -c 'import json,sys; json.dump({"inflight":{},"done_briefs":{"pdy":sys.argv[1]}}, open(".factory/pump/state.json","w"))' "$pdh"
printf '%s\tpdy\n' "$(date +%s)" > .factory/queue/ready.tsv
runstep 1; a=$?
J="$(jj)"; hasf "$J" '"suspended": ["pdy"]' && hasf "$J" '"launched": []'; b=$?
grep -q '"reason": "已双 YES，等合并"' .factory/pump/events.jsonl; c=$?
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n改过的内容\n' > .factory/queue/pdy/brief.md
runstep 1; d=$?
grep -q '^派：pdy' "$T/step.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵一步·双 YES 同名同文挂起不重跑，内容变了照派新一轮" $?
cln; rm -rf _tmp/wt-pdy _tmp/factory/pdy

# ps5. 环境失败第 2 次挂起单件；任何一件的错不中止整轮：同项目别的活照派照收，退出码照 0
#     （负向核对：第 2 次不挂起，下一步又重派，红；一件的错中止整轮，psok 收不到或 rc 非 0，红）
qjob psbad 作者 zcode 0.5 ""; qjob psok 作者 zcode 0.5 ""
runstep 2; a=$?   # 两件都派出去
waitfor '! ls "$CF/leases" 2>/dev/null | grep -qE "psbad|psok"' 100; w1=$?; gone
runstep 2; b=$?   # psbad 第 1 次环境失败重派；psok 正常做完收掉
grep -q '收：psok（作者）交了' "$T/step.out"; c=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q psbad' 100; w2=$?; gone
runstep 2; d=$?   # psbad 第 2 次失败：挂起写事件
J="$(jj)"; hasf "$J" '"suspended": ["psbad"]'; e=$?
grep -q '"reason": "环境失败第 2 次"' .factory/pump/events.jsonl; f=$?
[ "$(grep -c '环境失败第 2 次' .factory/pump/events.jsonl)" = 1 ]; g=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $w1 = 0 ] && [ $w2 = 0 ]; r=$?
[ $r = 0 ] || { echo "--ps5 a=$a b=$b c=$c d=$d e=$e f=$f g=$g w1=$w1 w2=$w2--"; cat "$T/step.out" .factory/pump/state.json; ls "$CF/leases"; tail -5 _tmp/factory/psbad/*.log; }
ok "泵一步·环境失败第 2 次挂起，一件的错不中止整轮、别的活照派照收" $r
cln; rm -rf _tmp/wt-psbad _tmp/wt-psok _tmp/factory/psbad _tmp/factory/psok

# ps6. 审查 NO 只通知：不挂起、不停轮、记一轮，别的活照派
#     （负向核对：当失败挂起，suspended 非空，红；中止整轮，rc 非 0，红）
qjob pjno1-审查 审查 zcode 0.5 ""
runstep 1; a=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q pjno1' 100; w=$?; gone
runstep 1; b=$?   # 收：判 NO → 只写事件
J="$(jj)"; hasf "$J" '"suspended": []' && hasf "$J" '"stop": ""'; c=$?
grep -q '"reason": "审查 NO"' .factory/pump/events.jsonl; d=$?
python3 -c 'import json,sys; sys.exit(0 if json.load(open(".factory/pump/state.json")).get("rounds",{}).get("pjno1")==1 else 1)'; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $w = 0 ]; ok "泵一步·审查 NO 只通知不挂起不停轮，记一轮" $?
cln; rm -rf _tmp/wt-pjno1 _tmp/factory/pjno1-审查

# ps6a. 额度（2026-12-16 全机停派 15 分钟）：① 中途限流、最后做完的（退出 0、留着 ratelimit.txt）照收，不当额度尽退回重派；② 真用完的回队，到点前不再派、
#       只写一条、别的活照派、不报“队列派不动”，任务书改了马上再派；③ 上一轮留下的标记不算这一轮的；④ 一字不差的旧叫醒合成一行
#      （负向核对：① quota 不看 rc，pqlim 回到队列，红；② 去掉 quota_held，第二步又派 pqout，红；③ 不看标记时间，红）
export FAC_FLOW=off   # 这一条验 beta 的额度/队列行为；0.12 的“没读事件满 3 件刹车”在 ps6 等和 flow 一节验（这里没人读事件，不关会刹住）
cln; qjob pqlim 作者 zcode 0.5 ""; runstep 1; reap1 pqlim 交活了 1 && [ ! -e .factory/queue/pqlim ] && [ "$(evr pqlim 额度尽)" = 0 ]; a=$?
qjob pqout 作者 zcode 0.5 ""; runstep 1; gone; reap1 pqout 额度尽 1 && [ -f .factory/queue/pqout/brief.md ]; b=$?
qjob pqok 作者 zcode 0.5 ""; FAC_PUMP_STUCK_S=0 runstep 2; J="$(jj)"; hasf "$J" '"launched": ["pqok"]' && hasf "$J" '等额度恢复'; c=$?
reap1 pqok 交活了 1; FAC_PUMP_STUCK_S=0 runstep 1; FAC_PUMP_STUCK_S=0 runstep 1; J="$(jj)"; hasf "$J" '"launched": []' && hasf "$J" '"stop": ""' && [ "$(evr pqout 额度尽)" = 1 ] && ! grep -q 队列派不动 .factory/pump/events.jsonl; d=$?
printf '改了一句\n' >> .factory/queue/pqout/brief.md; runstep 1; hasf "$(jj)" '"launched": ["pqout"]'; e=$?
python3 - "$H" "$T/qm" <<'PYQ'; f=$?
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import pump
o=sys.argv[2]+"/_tmp/factory/j/out-zcode"; os.makedirs(o); now=time.time()
for n,t in (("rc","1"),("ratelimit.txt","")): open(o+"/"+n,"w").write(t)
r=[pump.read_outcome(sys.argv[2],"j",now)["quota"]]
os.utime(o+"/ratelimit.txt",(now-900,now-900)); r.append(pump.read_outcome(sys.argv[2],"j",now)["quota"])
sys.exit(0 if r==[True,False] else 1)
PYQ
python3 -c 'import json
with open(".factory/pump/events.jsonl","a") as f:
    for i in range(900,905): f.write(json.dumps({"id":i,"t":"x","job":"pq","reason":"额度尽","action":"一样的"},ensure_ascii=False)+"\n")'
python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import pump; pump.wait_events(sys.argv[2],1)' "$H" "$PWD" > "$T/same.out" 2>&1; [ "$(grep -c '一样的' "$T/same.out")" = 1 ] && grep -q '同样的 5 条' "$T/same.out"; g=$?
[ "$a$b$c$d$e$f$g" = 0000000 ]; r=$?; [ $r = 0 ] || { echo "--ps6a 限流做完=$a 用完回队=$b 别的照派=$c 只一条不停轮=$d 改了再派=$e 旧标记=$f 合成一行=$g--"; cat .factory/pump/events.jsonl "$T/step.out" "$T/same.out"; }
ok "泵一步·额度：中途限流但做完的照收；真用完的等到点再派、只说一次、不拖别的活；上一轮的标记不算；同样的旧叫醒合成一行" $r
unset FAC_FLOW
cln

# ps6b. 作者和它的验收一起放进队列，验收写“依赖：<作者活>”：作者交活验收就派，不等合并；不报“没配验收”（#66）
#      （负向核对：去掉 own_author_done，验收一直等，红；不看队列，多一条“交活了”，红）
qjob pown 作者 zcode 0.5 ""; qjob pown-验收 验收 devin 0.5 "依赖：pown"
runstep 2; J="$(jj)"; hasf "$J" '"launched": ["pown"]' && hasf "$J" '等依赖 pown' && hasf "$(python3 -c 'import json; print(list(json.load(open(".factory/pump/state.json"))["waiting"].values()))')" '等依赖 pown'; a=$?   # 原因也落进 state.json，status 照它说（负向核对：step 不写 waiting，红）
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q pown' 100; gone; runstep 2; hasf "$(jj)" '"launched": ["pown-验收"]'; b=$?
[ "$(evr pown 交活了)" != 1 ]; c=$?; reap1 pown "可以合了" 1; d=$?   # 只排了验收：验收 YES 就进待合并（0.12 的 judges 记了这件只要验收）
[ "$a$b$c$d" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--ps6b 先等=$a 交活就派=$b 不误报=$c 验收收到=$d--"; cat .factory/pump/events.jsonl "$T/step.out"; }
ok "泵一步·作者和它的验收一起入队、验收依赖作者活：交活就派验收，不等合并，不误报没配验收" $r
cln

# ps6b. 泵接返工（--step，真走 fac accept + 假工人）：作者交工没放 accept.md、任务书有判据 → 自动生成验收；验收台账 NOT_VERIFIED → 返工任务书入队、派回作者那一家（zcode）、
#      写“自动返工”通知事件不叫醒、这轮接着走；返工交工再验 VERIFIED → 这件不要审查，验收 YES 单独进待合并。全程只有“自动返工”“可以合了”两件事件，没有 NO、判不了
cln
mkdir -p .factory/queue/praw; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n## 判据\n- A 能跑\n' > .factory/queue/praw/brief.md
runstep 1; a=$?; waitfor gone 120; w1=$?
runstep 1; b=$?; waitfor gone 120; w2=$?   # 收作者 → 入队 praw-验收 并派出去
hasf "$(cat "$T/step.out")" 'praw-验收'; b2=$?
runstep 1; c=$?   # 收验收 NO → 返工任务书入队并派回作者
waitfor 'grep -q "类型：返工（第 1 轮）" _tmp/factory/praw/brief.md 2>/dev/null' 120; d=$?; waitfor gone 120; w3=$?
hasf "$(cat "$T/step.out")" 'praw（zcode，作者）'; d2=$?
hasf "$(cat _tmp/factory/praw/rework-1.md)" '[阻断] a.py:3' && hasf "$(cat _tmp/factory/praw/rework-1.md)" '引擎：zcode' && hasf "$(cat _tmp/factory/praw/rework-1.md)" '## 判据'; d3=$?
runstep 1; e=$?; waitfor gone 120; w4=$?   # 收返工作者 → 再派验收
runstep 1; f=$?; waitfor 'grep -q "	praw" .factory/queue/ready.tsv 2>/dev/null' 120; g=$?
hasf "$(python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); print(json.dumps({"rounds": d.get("rounds"), "rework": d.get("rework")}, ensure_ascii=False, sort_keys=True))')" '"praw": 1' && hasf "$(python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); print(json.dumps({"rounds": d.get("rounds"), "rework": d.get("rework")}, ensure_ascii=False, sort_keys=True))')" '"rework": {}'; h=$?
grep -c '"reason": "自动返工"' .factory/pump/events.jsonl | grep -qx 1 && ! grep -qE '"reason": "(.* NO|.*判不了|第 3 轮|没交出结论)' .factory/pump/events.jsonl; i=$?
[ -d .factory/queue/praw ] || [ -d .factory/queue/praw-验收 ]; j=$?
[ $a = 0 ] && [ $b = 0 ] && [ $b2 = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $d2 = 0 ] && [ $d3 = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ] && [ $j = 1 ] && [ $w1 = 0 ] && [ $w2 = 0 ] && [ $w3 = 0 ] && [ $w4 = 0 ]; ok "泵一步·返工：没放 accept.md 自动生成验收，NO 后自动派回作者那家并只写通知事件，再验 YES 单独进待合并" $?
cln

# ps6c. 验收收工没写结论：台账（accept.tsv）记 INCONCLUSIVE，泵照收尾核出来的原因叫醒（验收 判不了：没写出能认的结论）、记一轮，不换场所重派
#      （真走 fac accept + 假工人，报告里写着 YES 也不算。负向核对：重派一次，tally 里有 2 次验收，红；不叫醒，events 里没有“验收 判不了”，红）
cln; rm -rf _tmp/wt-pnov _tmp/factory/pnov _tmp/factory/pnov-验收
mkdir -p .factory/queue/pnov; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n## 判据\n- A 能跑\n' > .factory/queue/pnov/brief.md
runstep 1; a=$?; waitfor gone 120; w1=$?
runstep 1; b=$?; waitfor gone 120; w2=$?   # 收作者 → 派验收（不写 verdict，报告里写 YES）
runstep 1; c=$?; d=$?   # 收验收：台账 INCONCLUSIVE → 事件“验收 判不了”，记一轮
[ "$(cut -f6 _tmp/factory/pnov-验收/accept.tsv 2>/dev/null)" = INCONCLUSIVE ]; e=$?
grep -q '"reason": "验收 判不了"' .factory/pump/events.jsonl && grep -q '没写出能认的结论' .factory/pump/events.jsonl && ! grep -q '没交出结论' .factory/pump/events.jsonl; f=$?
tnv=$(grep -c '"job":"pnov-验收"' _tmp/factory/tally.jsonl 2>/dev/null); tnv=${tnv:-0}
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if d.get("rounds",{}).get("pnov")==1 and not d.get("noverdict") and "pnov" not in (d.get("verdicts") or {}) else 1)'; g=$?
! grep -q '	pnov' .factory/queue/ready.tsv 2>/dev/null && [ ! -d .factory/queue/pnov-验收 ]; h=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ "$tnv" = 1 ] && [ $g = 0 ] && [ $h = 0 ] && [ $w1 = 0 ] && [ $w2 = 0 ]; ok "泵一步·验收没写结论：台账记 INCONCLUSIVE，照原因叫醒、记一轮，不重派（派了 $tnv 次）" $?
cln; rm -rf _tmp/wt-pnov _tmp/factory/pnov _tmp/factory/pnov-验收

# ps6d. 连续三轮不过：前两轮自动返工；第 3 次验收派出以前被共同前提闸拦下（同分支第 3 次验收要先写共同前提，references/acceptance.md），
#      泵不再自动返工，把闸的原话叫醒主控，验收件挂起在队列里
#      （负向核对：闸拦不住、第 3 次照派，自动返工事件变 3，红；不叫醒，events 里没有共同前提闸，红）
cln
mkdir -p .factory/queue/p3no; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n## 判据\n- A 能跑\n' > .factory/queue/p3no/brief.md
runstep 1; a1=$?; waitfor gone 120; w1=$?   # 作者
runstep 1; a2=$?; waitfor gone 120; w2=$?   # 第 1 次验收 NO
runstep 1; a3=$?; waitfor gone 120; w3=$?   # 第 1 轮返工
runstep 1; a4=$?; waitfor gone 120; w4=$?   # 第 2 次验收 NO
runstep 1; a5=$?; waitfor gone 120; w5=$?   # 第 2 轮返工
runstep 1; a6=$?; waitfor gone 120; w6=$?   # 收第 2 轮返工 → 第 3 次验收要派，被共同前提闸拦下
runstep 1; a7=$?
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); s=d.get("suspended") or {}; sys.exit(0 if d.get("rounds",{}).get("p3no")==2 and "p3no" not in d.get("inflight",{}) and "p3no" not in (d.get("rework") or {}) and "p3no-验收" in s and "共同前提闸" in s["p3no-验收"].get("reason","") else 1)'; b=$?
[ "$(grep -c '"reason": "自动返工"' .factory/pump/events.jsonl 2>/dev/null)" = 2 ]; c=$?
grep -q '"reason": "共同前提闸' .factory/pump/events.jsonl; d=$?
[ -f .factory/queue/p3no-验收/brief.md ] && [ ! -e _tmp/factory/p3no/rework-3.md ] && ! grep -q '^派：p3no（' "$T/step.out"; e=$?
[ $a1 = 0 ] && [ $a2 = 0 ] && [ $a3 = 0 ] && [ $a4 = 0 ] && [ $a5 = 0 ] && [ $a6 = 0 ] && [ $a7 = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $w1 = 0 ] && [ $w2 = 0 ] && [ $w3 = 0 ] && [ $w4 = 0 ] && [ $w5 = 0 ] && [ $w6 = 0 ]; ok "泵一步·连续三轮不过：前两轮自动返工，第 3 次验收被共同前提闸拦下、叫醒主控，不再自动返工" $?
cln; rm -rf _tmp/wt-p3no _tmp/factory/p3no _tmp/factory/p3no-验收

# ps6e. 返工刚派出去泵被杀：重启接管在跑的那一件，不重派；返工做完再验 YES 进待合并
#      （负向核对：重启重派，作者 tally 变 3、输出里第三次“派：prst（zcode，作者）”，红）
cln; rm -rf _tmp/wt-prst _tmp/factory/prst _tmp/factory/prst-验收
mkdir -p .factory/queue/prst; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n## 判据\n- A 能跑\n' > .factory/queue/prst/brief.md
FAC_PUMP_POLL=0.2 bash "$F" pump > "$T/prst1.out" 2>&1 & PP1=$!
waitfor '[ "$(grep -c "^派：prst（zcode，作者）" "$T/prst1.out" 2>/dev/null)" = 2 ]' 120; a=$?
kill "$PP1" 2>/dev/null; wait "$PP1" 2>/dev/null || :
python3 -c 'import json,os,sys; x=json.load(open(".factory/pump/state.json")).get("inflight",{}).get("prst",{}); os.kill(int(x.get("pid") or 0), 0)'; b=$?   # 杀的是泵，返工的 fac run 还在
FAC_PUMP_POLL=0.2 bash "$F" pump > "$T/prst2.out" 2>&1 & PP2=$!
waitfor '! kill -0 "$PP2" 2>/dev/null' 120; c=$?; wait "$PP2" 2>/dev/null || :
cat "$T/prst1.out" "$T/prst2.out" > "$T/prst-all.out"
cnt=$(grep -c '^派：prst（zcode，作者）' "$T/prst-all.out" 2>/dev/null); cnt=${cnt:-0}
ta=$(grep -c '"job":"prst","engine":"zcode","role":"作者"' _tmp/factory/tally.jsonl 2>/dev/null); ta=${ta:-0}
tv=$(grep -c '"job":"prst-验收"' _tmp/factory/tally.jsonl 2>/dev/null); tv=${tv:-0}
waitfor 'grep -q "	prst" .factory/queue/ready.tsv 2>/dev/null' 120; d=$?
[ "$cnt" = 2 ] && [ "$ta" = 2 ] && [ "$tv" = 2 ] && ! grep -q '环境失败' "$T/prst-all.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·返工派出后被杀重启：接管不重复派，再验 YES 进待合并" $?
cln; rm -rf _tmp/wt-prst _tmp/factory/prst _tmp/factory/prst-验收

# ps6f. 主控手工 fac run 的活：泵只避开它，收工后不把它当成自己派的作者活去接验收/返工
#      （负向核对：收进就接，_tmp/factory/pmm-验收 或 author_done 出现，红）
cln; rm -rf _tmp/wt-pmm _tmp/factory/pmm _tmp/factory/pmm-验收
mk pmm one
mkdir -p _tmp/factory/pmm .factory/pump; printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n## 判据\n- A 能跑\n' > _tmp/factory/pmm/brief.md
printf '0\n' > .factory/pump/pmm.fac-rc; touch_rel -20 .factory/pump/pmm.fac-rc   # 旧泵留的退出码不能证明这次手工活是泵派的
bash "$F" run zcode pmm "$PWD/_tmp/wt-pmm" 60 作者 > "$T/pmm-manual.out" 2>&1 & MPID=$!
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "pmm-zcode"' 120; a=$?
runstep 1; b=$?   # 泵起一步时手工活还在跑：不占队列、不派验收
waitfor '! kill -0 "$MPID" 2>/dev/null' 120; w1=$?; wait "$MPID" 2>/dev/null; mrc=$?
runstep 1; c=$?   # 收工后泵也不接下一步
grep -q '是主会话自己派的' "$T/step.out"; d=$?
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "pmm" not in d.get("author_done",{}) and "pmm" not in d.get("judges",{}) else 1)'; e=$?
[ ! -e _tmp/factory/pmm-验收/brief.md ] && [ ! -d .factory/queue/pmm-验收 ] && ! grep -q '^派：pmm-验收' "$T/step.out" && ! grep -q '收：pmm（作者）交了' "$T/step.out" && ! grep -q '	pmm' .factory/queue/ready.tsv 2>/dev/null; f=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $w1 = 0 ] && [ $mrc = 0 ]; ok "泵一步·主控手工 fac run 收工后泵不接手" $?
cln; rm -rf _tmp/wt-pmm _tmp/factory/pmm _tmp/factory/pmm-验收

# ps7. 队列派不动：项目本轮停试；队列/占用账签名没变不再重复试，变了再试；签名没变也够 5 分钟（用例调短）重试一次
#     （负向核对：不看签名每轮重试，第三步 waiting 的 why 是“放不下”而不是停试原因，红；签名变了还不试，pnew 不派，红；到点不重试，l 步没有“放不下”，红）
export FAC_PUMP_STUCK_S=1
qjob phuge 作者 zcode 99 ""
runstep 1; a=$?   # 记下 stuck_since，还没停
sleep 1.3
runstep 1; b=$?
J="$(jj)"; hasf "$J" '"stop": "队列派不动"'; c=$?
grep -q '"reason": "队列派不动"' .factory/pump/events.jsonl; d=$?
stopt() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["stop"]["t"])' .factory/pump/state.json; }
t0="$(stopt)"; runstep 1; e=$?; t1="$(stopt)"; [ -n "$t0" ] && [ "$t0" = "$t1" ] || { echo "--停试起点被刷新：$t0 → $t1--"; e=1; }   # 签名没变：不再试，waiting 的 why 就是停试原因；停试的起点不动（动了就永远等不到重试，红）
J="$(jj)"; hasf "$J" '"stop": "队列派不动"' && hasf "$J" '队列派不动' && ! hasf "$J" '放不下'; f=$?
[ "$(grep -c '队列派不动' .factory/pump/events.jsonl)" = 1 ]; g=$?
export FAC_PUMP_STOP_RETRY_S=1
sleep 1.3
runstep 1; k=$?   # 签名没变也够久了：重试一次，waiting 的 why 回到真试放的“放不下”
J="$(jj)"; hasf "$J" '放不下'; l=$?
unset FAC_PUMP_STOP_RETRY_S
qjob pnew 作者 zcode 0.5 ""   # 签名变了：再试
runstep 2; h=$?
grep -q '^派：pnew' "$T/step.out"; i=$?
unset FAC_PUMP_STUCK_S
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ] && [ $k = 0 ] && [ $l = 0 ]; ok "泵一步·派不动本轮停，签名没变不再试、变了再试、到点也重试" $?
cln; rm -rf _tmp/wt-pnew _tmp/wt-phuge _tmp/factory/pnew _tmp/factory/phuge

# ps8. --max 0：只收结果不派新活（暂停时调度室这么叫）；不试放、不写“队列派不动”、不记停试（撤暂停马上能派）
#     （负向核对：--max 0 还派，launched 非空，红；还跑 update_stuck，第二次后 events 出现“队列派不动”、stop 非空，红）
qjob pz0 作者 zcode 0.5 ""
export FAC_PUMP_STUCK_S=0
runstep 0; a=$?
J="$(jj)"; hasf "$J" '"launched": []' && hasf "$J" '名额已满' && hasf "$J" '"stop": ""'; b=$?
[ -f .factory/queue/pz0/brief.md ]; c=$?
runstep 0; x=$?
! grep -q '队列派不动' .factory/pump/events.jsonl 2>/dev/null; y=$?
J="$(jj)"; hasf "$J" '"stop": ""'; z=$?
unset FAC_PUMP_STUCK_S
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $x = 0 ] && [ $y = 0 ] && [ $z = 0 ]; ok "泵一步·--max 0 只收不派、不记派不动不停试，任务书留队" $?
cln

# ps9. 一步死了再跑（调度室被杀再起）：在跑的活不重派，结果照收
#     （负向核对：重派，第二步 launched 非空，红；结果收不到，第三步 inflight 不是 0，红）
qjob pslow 作者 zcode 0.5 ""
runstep 1; a=$?
J="$(jj)"; hasf "$J" '"launched": ["pslow"]' && hasf "$J" '"inflight": 1'; b=$?
runstep 1; c=$?
J="$(jj)"; hasf "$J" '"launched": []' && hasf "$J" '"inflight": 1'; d=$?
waitfor '[ -f _tmp/factory/pslow/out-zcode/rc ] && ! ls "$CF/leases" 2>/dev/null | grep -q pslow' 100; e=$?; gone
runstep 1; f=$?
grep -q '收：pslow（作者）交了' "$T/step.out"; g=$?
J="$(jj)"; hasf "$J" '"inflight": 0'; h=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ]; ok "泵一步·死了再跑不重派、结果照收" $?
cln; rm -rf _tmp/wt-pslow _tmp/factory/pslow

# ps9b. 没有 /proc 的系统（macOS）：进程启动时间走 ps，也得是一个词，alive 写了读得回来
#      （负向核对：ps 那条改回空格连，macOS 上调度室永远算没在跑，红；语言时区不写死，换个 TZ 就对不上，红）
python3 - "$H" <<'PY'
import builtins, os, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, dispatch
def no_proc(p, *a, **k):
    if str(p).startswith("/proc/"):
        raise FileNotFoundError(p)
    return builtins.open(p, *a, **k)
placing.open = no_proc
s = placing.process_start(os.getpid())
assert s and len(s.split()) == 1, repr(s)
os.makedirs(dispatch.dispatch_dir(), exist_ok=True)
dispatch.write_alive()
os.environ["TZ"] = "Asia/Tokyo"
assert dispatch.dispatch_alive(), "alive 写了读不回来"
os.unlink(dispatch.alive_path())
PY
ok "没有 /proc 的系统：进程启动时间是一个词、不随时区变，调度室的 alive 读得回来" $?

# ps10. 调度室在跑时 fac pump 不派活：没在册先登记；没读的马上打出来、先打印后记已读；读过的不再打；到点照旧退出
#      （负向核对：打了不记已读，第二次又打一遍，红；没读的不打，第一次输出没有叫醒行，红；不登记，projects 里没有，红）
mkdir -p "$CF/dispatch" .factory/pump
sleep 60 & DPID=$!
dps=$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; print(placing.process_start(int(sys.argv[2])))' "$H" "$DPID")
printf '%s %s %s\n' "$DPID" "$dps" "$(date +%s)" > "$CF/dispatch/alive"
printf '%s\n' '{"id":1,"t":"2026-01-01T00:00:00Z","job":"j1","reason":"验收 NO","action":"合成返工任务书重派"}' '{"id":2,"t":"2026-01-01T00:00:01Z","job":"","reason":"队列空了","action":"写下一批任务书"}' > .factory/pump/events.jsonl
qjob pnq 作者 zcode 0.5 ""   # 队里有活也不许派
bash "$F" pump > "$T/pev.out" 2>&1; a=$?
grep -q '^叫醒：验收 NO：合成返工任务书重派' "$T/pev.out" && grep -q '^叫醒：队列空了：写下一批任务书' "$T/pev.out"; b=$?
[ "$(cat .factory/pump/events.read)" = 2 ]; c=$?
grep -qF "$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$PWD")" "$CF/dispatch/projects"; d=$?
! ls "$CF/leases" 2>/dev/null | grep -q pnq; e=$?   # 只等事件不派活：pnq 没进占用账
bash "$F" pump 0.04 > "$T/pev2.out" 2>&1; f=$?
! grep -q '^叫醒' "$T/pev2.out" && grep -q '泵到点退出' "$T/pev2.out"; g=$?
printf '%s\n' '{"id":3,"t":"2026-01-01T00:00:02Z","job":"j2","reason":"该合一批","action":"跑一次 fac land"}' >> .factory/pump/events.jsonl
bash "$F" pump 9 > "$T/pev3.out" 2>&1; h=$?   # 有新事件马上打马上退，不等 9 分钟
[ "$(grep -c '^叫醒' "$T/pev3.out")" = 1 ] && grep -q '^叫醒：该合一批' "$T/pev3.out"; i=$?
[ "$(cat .factory/pump/events.read)" = 3 ]; j=$?
kill "$DPID" 2>/dev/null; wait "$DPID" 2>/dev/null
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ] && [ $j = 0 ]; ok "泵·调度室在跑时只等事件：登记、打了记已读、读过不打、到点退出、新的马上打" $?
cln; rm -rf "$CF/dispatch"

# ps11. 调度室没在跑：老样子自己派，遇到叫醒打印退出（没开调度室的用户一切照旧；老泵矩阵在 pump.sh 一节）
#      （负向核对：没调度室也变成只等事件，空队列不叫醒不退，红）
rm -rf "$CF/dispatch" .factory/queue .factory/pump
FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pleg.out" 2>&1; a=$?
tail -1 "$T/pleg.out" | grep -q '^叫醒：队列空了'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·调度室没在跑照老样子自己派、叫醒退出" $?

# ps12. 排队票续命：同项目同活同工人、进程没了、10 分钟内的票，新票继承最早的 created；过期/活着/别项目/别工人不继承
#      （负向核对：不继承，got 不是最早那张的 created，红；不核项目/工人/死活/时限，后四个 assert 反了，红）
ptk="$(python3 - "$H" <<'PY' 2>&1
import os, subprocess, sys, time
sys.path.insert(0, sys.argv[1]+"/scripts")
import placing
q = placing.queue_dir()
def wipe():
    for f in os.listdir(q):
        os.unlink(os.path.join(q, f))
wipe()
dead = subprocess.Popen(["true"]); dead.wait()
base = {"job": "j", "engine": "zcode", "pid": dead.pid, "proc_start": "", "places": [], "project": "proj1"}
t1 = dict(base, created=time.time()-100); placing.write_ticket(dict(t1))
t2 = dict(base, created=time.time()-50); placing.write_ticket(dict(t2))
assert placing.inherit_created("j", "zcode", "proj1", time.time()) == t1["created"]   # 继承最早的
assert placing.inherit_created("j", "zcode", "proj2", time.time()) is None           # 别项目不继承
assert placing.inherit_created("j", "devin", "proj1", time.time()) is None           # 别家工人不继承
assert placing.inherit_created("x", "zcode", "proj1", time.time()) is None           # 别件活不继承
wipe(); placing.write_ticket(dict(base, created=time.time()-700))
assert placing.inherit_created("j", "zcode", "proj1", time.time()) is None           # 超 10 分钟不继承
wipe(); placing.write_ticket(dict(base, pid=os.getpid(), proc_start=placing.process_start(os.getpid()), created=time.time()-100))
assert placing.inherit_created("j", "zcode", "proj1", time.time()) is None           # 还活着的票不算
wipe()
print("OK")
PY
)"
has "$ptk" OK; ok "派工·排队票续命：继承最早 created，过期/活着/别项目/别工人不继承 $ptk" $?

# ps13. 试放看票：前面有人在等同一处就当放不下，不空起一次 fac run；票没了照派
#      （负向核对：不看票，第一步就派出 ptkt，launched 非空，红）
cln
sleep 60 & TKP=$!
python3 - "$H" "$TKP" <<'PY'
import sys, time
sys.path.insert(0, sys.argv[1]+"/scripts")
import placing
pid = int(sys.argv[2])
placing.write_ticket({"job": "holder", "engine": "zcode", "pid": pid, "proc_start": placing.process_start(pid),
                      "created": time.time(), "places": ["本机"], "cpu": 4, "mem": 1, "project": "r"})
PY
qjob ptkt 作者 zcode 0.5 ""
runstep 1; a=$?
J="$(jj)"; hasf "$J" '"launched": []' && hasf "$J" '排在 holder 后面'; b=$?
kill "$TKP" 2>/dev/null; wait "$TKP" 2>/dev/null
runstep 1; c=$?
grep -q '^派：ptkt' "$T/step.out"; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok "泵一步·试放看票：排在前面的票后面不空起，票没了照派" $?
cln; rm -rf _tmp/wt-ptkt _tmp/factory/ptkt

# ps14. 事件文件超 1MB 轮转一份；同件同因 append_event 第二次不写
#      （负向核对：不轮转，events.jsonl.1 不存在，红；不去重，第二次返回 True，红）
prot="$(python3 - "$H" "$PWD" <<'PY' 2>&1
import os, sys
sys.path.insert(0, sys.argv[1]+"/scripts")
import pump
root = sys.argv[2]
os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
st = pump.load_state(root)
p = pump.events_path(root)
with open(p, "w", encoding="utf-8") as f:
    f.write("x" * (pump.EVENTS_MAX + 1) + "\n")
assert pump.append_event(root, st, "j", "r1", "a1") is True
assert os.path.exists(p + ".1")
assert os.path.getsize(p) < 1000
assert pump.append_event(root, st, "j", "r1", "a1") is False   # 同件同因同内容不写
assert pump.append_event(root, st, "j", "r1", "a2") is True    # 内容变了才再写
ids = [__import__("json").loads(x)["id"] for x in open(p, encoding="utf-8") if x.strip().startswith("{")]
assert ids == sorted(ids) and len(ids) == len(set(ids)), ids   # id 递增不重复
print("OK")
PY
)"
has "$prot" OK; ok "泵一步·事件超 1MB 轮转一份，同件同因不重复写、内容变了再写 $prot" $?

# ps15. 派出去那一步可恢复：三个落盘点各杀一次——杀在“要派”落盘后（进程没起）：重派一次不丢；
#      杀在 Popen 返回后（进程起了、pid 没记）：接管不重派；杀在记 pid 后出队前：不重派、队列里那份收编时去掉。
#      三种都只真派一次（tally 一行）、结果照收
#      （负向核对：分不清“起没起”，after 那条会再派一次——tally 两行、launched 又出现，红；before 那条不重派，活丢——收不到，红）
cat > "$T/kstep.py" <<'PYK'
import os, signal, subprocess, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump
mode = sys.argv[3]
real_popen = subprocess.Popen
def patched(*a, **kw):
    av = a[0] if a else kw.get("args") or []
    if not (len(av) > 3 and av[0] == "bash" and av[1] == "-c" and "fac-pump-run" in av):
        return real_popen(*a, **kw)
    if mode == "before":
        os.kill(os.getpid(), signal.SIGKILL)   # “要派”已落盘，进程没起
    p = real_popen(*a, **kw)
    if mode == "after":
        os.kill(os.getpid(), signal.SIGKILL)   # 进程起了，pid 还没记
    if mode == "afterpid":
        orig_save = pump.save_state
        def killing_save(r, st):
            orig_save(r, st)
            if any(i.get("pid") for i in st.get("inflight", {}).values()):
                os.kill(os.getpid(), signal.SIGKILL)   # pid 记完落盘了，还没出队
        pump.save_state = killing_save
    return p
subprocess.Popen = patched
sys.exit(pump.main(["--root", sys.argv[2], "--step", "--max", "1"]))
PYK
tallyn() { local tn; tn="$(grep -c '"job":"pjrec"' _tmp/factory/tally.jsonl 2>/dev/null)"; echo "${tn:-0}"; }
cln; rm -rf _tmp/wt-pjrec _tmp/factory/pjrec; rm -f _tmp/factory/tally.jsonl
qjob pjrec 作者 zcode 0.5 ""
python3 "$T/kstep.py" "$H" "$PWD" before > "$T/ks1.out" 2>&1; k1=$?
[ "$k1" != 0 ] && [ "$(tallyn)" = 0 ]; a=$?   # 被杀；进程没起过
export FAC_PUMP_LAUNCH_GRACE_S=0
runstep 1; b=$?   # 核出没起来：重派一次
unset FAC_PUMP_LAUNCH_GRACE_S
J="$(jj)"; hasf "$J" '"launched": ["pjrec"]'; c=$?
waitfor '[ -f _tmp/factory/pjrec/out-zcode/rc ] && ! ls "$CF/leases" 2>/dev/null | grep -q pjrec' 100; w1=$?; gone
runstep 1
grep -q '收：pjrec（作者）交了' "$T/step.out"; d=$?
[ "$(tallyn)" = 1 ]; e=$?   # 总共只真派过一次
ok1=$(( a + b + c + d + e + w1 ))
cln; rm -rf _tmp/factory/pjrec; rm -f _tmp/factory/tally.jsonl   # 工作树留着：返工/续派本来就复用，重建会撞上“分支已被删掉的工作树占着”
qjob pjrec 作者 zcode 0.5 ""
python3 "$T/kstep.py" "$H" "$PWD" after > "$T/ks2.out" 2>&1; k2=$?
[ "$k2" != 0 ]; f=$?
waitfor '[ -f .factory/pump/pjrec.fac-rc ]' 100; w2=$?   # 它真起来了（跑完写出 rc）
runstep 1; g=$?   # 恢复：接管（按 rc 收），不重派
J="$(jj)"; hasf "$J" '"launched": []'; h=$?
grep -q '收：pjrec（作者）交了' "$T/step.out"; i=$?
[ "$(tallyn)" = 1 ]; j=$?
ok2=$(( f + g + h + i + j + w2 ))
cln; rm -rf _tmp/factory/pjrec; rm -f _tmp/factory/tally.jsonl
qjob pjrec 作者 zcode 0.5 ""
python3 "$T/kstep.py" "$H" "$PWD" afterpid > "$T/ks3.out" 2>&1; k3=$?
[ "$k3" != 0 ] && [ -f .factory/queue/pjrec/brief.md ]; l=$?   # 被杀在出队前：队列里那份还在
waitfor '[ -f .factory/pump/pjrec.fac-rc ]' 100; w3=$?
runstep 1; m=$?
J="$(jj)"; hasf "$J" '"launched": []'; nn=$?
[ ! -f .factory/queue/pjrec/brief.md ]; o=$?   # 收编时去掉了队列里那份（同指纹是自己）
grep -q '收：pjrec（作者）交了' "$T/step.out"; p=$?
[ "$(tallyn)" = 1 ]; q=$?
ok3=$(( l + m + nn + o + p + q + w3 ))
[ "$ok1" = 0 ] && [ "$ok2" = 0 ] && [ "$ok3" = 0 ]; ok "泵一步·派出那一步可恢复：杀在起前重派不丢、杀在起后接管不重、杀在出队前不重且收编" $?
cln; rm -rf _tmp/wt-pjrec _tmp/factory/pjrec

# ps16. 事件不丢不重：轮转后没读的还在（读 .1+当前）；state 写坏 ev_next 不重来（游标+1、文件最大 id+1 兜底）；
#      写事件和存状态之间被杀不重号；已读游标不许回退
#      （负向核对：不读 .1，第一段 ids 只有 [2]，红；旧的没读完照样轮转，ids 是 [2, 3]，红；ev_next 不兜底，第二段 id 是 1、unread 空，红；游标回退，cur 变 3，红）
pev="$(python3 - "$H" "$PWD" <<'PY' 2>&1
import json, os, sys
sys.path.insert(0, sys.argv[1]+"/scripts")
import pump
root = sys.argv[2]
pd = os.path.join(root, ".factory", "pump")
os.makedirs(pd, exist_ok=True)
p = pump.events_path(root)
for f in (p, p + ".1", os.path.join(pd, "events.read"), pump.state_path(root)):
    try: os.unlink(f)
    except OSError: pass
st = pump.load_state(root)
assert pump.append_event(root, st, "j", "ra", "a1") is True
with open(p, "a", encoding="utf-8") as f:
    f.write("x" * (pump.EVENTS_MAX + 1) + "\n")
assert pump.append_event(root, st, "j", "rb", "a2") is True
assert os.path.exists(p + ".1")
ids = [r["id"] for r in pump.unread_events(root)]
assert ids == [1, 2], ids   # 轮转不丢没读的
with open(p, "a", encoding="utf-8") as f:
    f.write("x" * (pump.EVENTS_MAX + 1) + "\n")
assert pump.append_event(root, st, "j", "rb2", "a2b") is True
ids = [r["id"] for r in pump.unread_events(root)]
assert ids == [1, 2, 3], ids   # 旧的一份没读完，不许再轮转盖掉它
pump.mark_read(root, 1)
assert pump.append_event(root, st, "j", "rb3", "a2c") is True
assert os.path.getsize(p) < 1000 and [r["id"] for r in pump.unread_events(root)] == [2, 3, 4]   # 读完了才轮转
for f in (p, p + ".1"):
    try: os.unlink(f)
    except OSError: pass
pump.mark_read(root, 5)
open(pump.state_path(root), "w").write("{写坏了")
st2 = pump.load_state(root)
assert pump.append_event(root, st2, "j", "rc", "a3") is True
rows = [json.loads(x) for x in open(p, encoding="utf-8") if x.strip().startswith("{")]
assert rows[-1]["id"] >= 6, rows   # state 写坏也不许从 1 重来（游标 5 → 至少 6）
assert [r["id"] for r in pump.unread_events(root)] == [rows[-1]["id"]]
open(pump.state_path(root), "w").write("{写坏了")
with open(p, "a", encoding="utf-8") as f:
    f.write(json.dumps({"id": 9, "t": "x", "job": "", "reason": "r9", "action": "a9"}) + "\n")   # 写了事件没存上 state（被杀在中间）
st3 = pump.load_state(root)
assert pump.append_event(root, st3, "j", "rd", "a4") is True
ids = [json.loads(x)["id"] for x in open(p, encoding="utf-8") if x.strip().startswith("{")]
assert len(ids) == len(set(ids)) and ids[-1] == 10, ids   # 不重号：文件最大 id+1 兜底
pump.mark_read(root, 10)
pump.mark_read(root, 3)
assert pump.read_cursor(root) == 10   # 已读游标不许回退
print("OK")
PY
)"
has "$pev" OK; ok "泵一步·事件：轮转不丢没读的、id 只增不减（state 写坏/被杀不重号）、游标不回退 $pev" $?

# ps17. 任务书不是 UTF-8：整步不崩（退出 0），那件按“任务书写错”挂起写事件，同项目别的活照派
#      （负向核对：不接 UnicodeDecodeError，scan_queue 抛错整步退出 1、a 非 0、putf 也不派，红）
mkdir -p .factory/queue/pbin; printf '\xff\xfe\x00\x01 不是utf8\n' > .factory/queue/pbin/brief.md
mkdir -p .factory/queue/pbin2; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 头部好的，正文坏\n\xff\xfe\n' > .factory/queue/pbin2/brief.md
qjob putf 作者 zcode 0.5 ""
runstep 2; a=$?
J="$(jj)"; hasf "$J" '"suspended": ["pbin", "pbin2"]' && hasf "$J" '"putf"'; b=$?
grep -q '"job": "pbin"' .factory/pump/events.jsonl && grep -q '"reason": "任务书写错"' .factory/pump/events.jsonl; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵一步·任务书不是 UTF-8 不炸整步：那件挂起、别的活照派" $?
cln; rm -rf _tmp/wt-putf _tmp/factory/putf

# ps18. 先来后到只按 created：晚票不挡早票（两张活票不互等）；没票的试放只有 --step 看票，老泵/fac plan 不看票照起 fac run
#      （负向核对：不看 created，第一个 assert 反——晚票也挡早票，红；老泵也看票，pnf.out 没有“派：pjnf”而是“放不下：…排在…”，红）
pfair="$(python3 - "$H" "$PWD" <<'PY' 2>&1
import os, sys, time
sys.path.insert(0, sys.argv[1]+"/scripts")
import placing, pump
root = sys.argv[2]
ev = {"name": "fh", "free_cpu": 2.0, "free_mem": 4.0}
req = {"cpu": 0.5, "mem": 1.0}
t_early = {"job": "e", "pid": 1, "created": 100, "places": ["fh"], "cpu": 1.9, "mem": 2}
t_late = {"job": "l", "pid": 2, "created": 200, "places": ["fh"], "cpu": 1.9, "mem": 2}
assert placing.fair_reason(ev, req, [t_late], 1, 100) == ""                # 我是早票：晚票不挡我
assert placing.fair_reason(ev, req, [t_early], 2, 200) == "排在 e 后面"     # 我是晚票：早票挡我
assert placing.fair_reason(ev, req, [t_early], 9) == "排在 e 后面"          # 没票试放当最晚：活票都算早票
assert placing.fair_reason(ev, req, [t_early], 9, None) == "排在 e 后面"
pid = os.getpid()
placing.write_ticket({"job": "holder", "engine": "zcode", "pid": pid, "proc_start": placing.process_start(pid),
                      "created": time.time(), "places": ["本机"], "cpu": 4, "mem": 1, "project": "r"})
brief = os.path.join(root, ".factory", "queue", "pjnf", "brief.md")
os.makedirs(os.path.dirname(brief), exist_ok=True)
open(brief, "w").write("角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n")
spec = {"role": "作者", "brief": brief}
ok_f, why_f, _ = pump.placement_check(root, "pjnf", "zcode", spec, [], fair=False)
assert ok_f, why_f   # 老泵/fac plan 的试放不看票：放得下
ok_t, why_t, _ = pump.placement_check(root, "pjnf", "zcode", spec, [], fair=True)
assert not ok_t and "排在 holder 后面" in why_t, why_t   # --step 的试放看票
for f in os.listdir(placing.queue_dir()):
    os.unlink(os.path.join(placing.queue_dir(), f))
os.unlink(brief); os.rmdir(os.path.dirname(brief))
print("OK")
PY
)"
has "$pfair" OK; a=$?
cln
sleep 60 & TKP2=$!
python3 - "$H" "$TKP2" <<'PY'
import sys, time
sys.path.insert(0, sys.argv[1]+"/scripts")
import placing
pid = int(sys.argv[2])
placing.write_ticket({"job": "holder", "engine": "zcode", "pid": pid, "proc_start": placing.process_start(pid),
                      "created": time.time(), "places": ["本机"], "cpu": 4, "mem": 1, "project": "r"})
PY
qjob pjnf 作者 zcode 0.5 ""
FAC_PUMP_STUCK_S=2 FAC_PUMP_POLL=0.3 bash "$F" pump 0.08 > "$T/pnf.out" 2>&1; b=$?
grep -q '^派：pjnf' "$T/pnf.out"; c=$?   # 老泵不看票：照起 fac run（它自己去排，rc 75 回队）
kill "$TKP2" 2>/dev/null; wait "$TKP2" 2>/dev/null
[ "$a" = 0 ] && [ "$c" = 0 ]; ok "派工·先来后到按 created：晚票不挡早票；老泵不看票照起，只 --step 试放看 $pfair" $?
cln; rm -rf _tmp/wt-pjnf _tmp/factory/pjnf

# ps19. 死票留墓碑 10 分钟：clean 后继承还拿得到 created（试放的清票跑在继承之前）；过期的死票才真删
#      （负向核对：clean 直接删死票，第二个 inherit 变 None，红）
ptomb="$(python3 - "$H" <<'PY' 2>&1
import os, subprocess, sys, time
sys.path.insert(0, sys.argv[1]+"/scripts")
import placing
q = placing.queue_dir()
def wipe():
    for f in os.listdir(q):
        os.unlink(os.path.join(q, f))
wipe()
dead = subprocess.Popen(["true"]); dead.wait()
base = {"job": "j", "engine": "zcode", "pid": dead.pid, "proc_start": "", "places": [], "project": "proj1"}
t1 = dict(base, created=time.time()-100); placing.write_ticket(dict(t1))
assert placing.inherit_created("j", "zcode", "proj1", time.time()) == t1["created"]
alive = placing.clean_tickets(placing.read_tickets())
assert alive == []   # 死票不算活票
assert placing.inherit_created("j", "zcode", "proj1", time.time()) == t1["created"]   # 墓碑还在：继承拿得到
t2 = dict(base, created=time.time()-700); f2 = placing.write_ticket(dict(t2))
placing.clean_tickets(placing.read_tickets())
assert not os.path.exists(f2)   # 过期的死票真删
wipe()
print("OK")
PY
)"
has "$ptomb" OK; ok "派工·死票留墓碑 10 分钟：清票后继承还拿得到 created，过期的才删 $ptomb" $?

# ps20. 没有可选的工人：项目本轮停（stop + 事件），不是留队空等 60 秒才“队列派不动”
#      （负向核对：只返回 waiting，stop 空、事件里没有“没有可选的工人”，红）
mkdir -p .factory/queue/pnow; printf '角色：作者\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pnow/brief.md   # 不写引擎行
pnw="$(python3 - "$H" "$PWD" <<'PY' 2>&1
import sys
sys.path.insert(0, sys.argv[1]+"/scripts")
import pump
root = sys.argv[2]
pump.pick_engine = lambda *a, **k: ""   # 一家工人都选不出
st = pump.load_state(root)
launched, blockers, waiting, stop = pump.dispatch(root, st, step_mode=True, max_n=1)
assert stop == "没有可选的工人", stop
evs = pump.unread_events(root)
assert any(e.get("reason") == "没有可选的工人" for e in evs), evs
print("OK")
PY
)"
has "$pnw" OK; ok "泵一步·没有可选的工人本轮停（stop+事件），不留队空等 $pnw" $?
cln

# ps21. 两半联调：真的常驻循环叫真的 fac pump --step，不用替身。两个在册项目各自的活都派出去、收回来；循环被杀，在跑的活不受影响，
#       重新起来接着收、不重派；调度室在跑时 fac pump 不派活，等到事件打出来就退
#       （负向核对：dispatch.py 的 step_argv 少了 --step，泵自己循环不返回，两件都收不回，红；重启不认 inflight，pjslow 派两次，红）
cln; rm -rf "$CF/dispatch" "$T/r2"; mkdir -p "$CF/dispatch"; git clone -q "$(git remote get-url origin)" "$T/r2" 2>/dev/null; mkdir -p "$T/r2/.factory"; cp .factory/goal.md .factory/config "$T/r2/.factory/"
jroom() { env -u FAC_NO_QUEUE FAC_DISPATCH_ROUND_S=1 FAC_DISPATCH_POLL=0.2 FAC_DISPATCH_VERBOSE=1 bash "$F" dispatch run >> "$T/room.out" 2>&1 & JR=$!; }
jstop() { [ -n "${JR:-}" ] && { pkill -P "$JR" 2>/dev/null; kill "$JR" 2>/dev/null; wait "$JR" 2>/dev/null; }; JR=""; return 0; }
: > "$T/room.out"; for d in "$PWD" "$T/r2"; do (cd "$d" && pwd -P) >> "$CF/dispatch/projects"; done
qjob pjone 作者 zcode 0.5 ""; (cd "$T/r2" && qjob pjtwo 作者 zcode 0.5 "")
jroom
waitfor '[ -s _tmp/factory/pjone/out-zcode/rc ] && [ -s "$T/r2/_tmp/factory/pjtwo/out-zcode/rc" ]' 60; a=$?
qjob pjslow 作者 zcode 0.5 ""; waitfor 'grep -q pjslow .factory/pump/state.json 2>/dev/null && [ -d _tmp/factory/pjslow/out-zcode ]' 60; b=$?
jstop; waitfor '[ -s _tmp/factory/pjslow/out-zcode/rc ]' 60; c=$?   # 循环没了，活照样做完
jroom; waitfor '! grep -q "\"pjslow\"" .factory/pump/state.json 2>/dev/null || python3 -c "import json,sys; sys.exit(\"pjslow\" in json.load(open(\".factory/pump/state.json\")).get(\"inflight\",{}))"' 60; d=$?
[ "$(grep -c '"job":"pjslow"' _tmp/factory/tally.jsonl)" = 1 ]; e=$?
timeout 60 bash "$F" pump > "$T/room.ev" 2>&1; f=$?; [ "$f" != 124 ] && grep -q '队列空了\|pjslow\|pjone' "$T/room.ev"; g=$?
timeout 60 bash "$F" pump > "$T/room.ev2" 2>&1; f=$?; [ "$f" = 0 ] && grep -q '队列空了' "$T/room.ev2" || g=1$g   # 没活、没没读的事件：照老样子说队列空了就退，不空等（负向核对：wait_events 不看队列，等到 60 秒，红）
jstop
[ "$a$b$c$d$e$g" = 000000 ] || { echo "--联调 a=$a b=$b c=$c d=$d e=$e f=$f g=$g--"; tail -20 "$T/room.out"; cat "$T/room.ev"; cat .factory/pump/state.json; }
[ "$a$b$c$d$e$g" = 000000 ]; ok "两半联调：常驻循环真叫泵，两个项目各派各的；循环被杀、重起，在跑的活做完、不重派；fac pump 等到事件就退" $?
git worktree remove --force _tmp/wt-pjone 2>/dev/null; git worktree remove --force _tmp/wt-pjslow 2>/dev/null; rm -rf "$T/r2"

cln; rm -rf "$CF/dispatch"; printf 'FAC_UI=no\n' > .factory/config
