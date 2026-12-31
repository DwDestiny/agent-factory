echo "== 泵（前片：持续派活矩阵；全在本机假工人，不连真机器）"
# 这一片只有持续派活矩阵；CI 那道（46/46b/46c）在后片 pump_b.sh。首行是节名（fac selfcheck --list、--only 按它认），不加别的东西
cd "$SP" || exit 2
rm -rf "$CF/leases" "$CF/probe" .factory/queue .factory/pump; rm -f "$CF/places" .factory/places   # 只剩本机一个场所：项目自己写的“不许去”也不许留着（前面几节漏下 deny 本机，这一节就一处也放不下）
# 验收要不要界面是二选一：这一节全在本机假工人上跑，队列里的验收任务书不写需要行，假项目在 .factory/config 写 FAC_UI=no 当纯命令行，结论不看这台机器装没装 Chrome
printf 'FAC_UI=no\n' > .factory/config
# 本机容量从自检开头就钉死，不跟跑自检那台机器的忙闲走：FAC_SELF_LOCAL 是 places.py 本机探测的自检专用口子，泵的试放和它起的 fac run（现探那条路）都认。
# 钉的是 4 核全空（loadfree=4）、内存 8G 可用：要 0.5 核的活得有空位才派；要 99 核的活超过钉的 4 核，永远留队。
# 放得下几件只看钉的数、任务书要的数和用例自己登记的占用。35b/35c 只看假场所 fh，容量由 PCPU/PLOAD1/PMEM* 钉。
# 换钉的数前先清探测缓存“$CF/probe”（静态项缓存一天，不清会拿旧钉的核数）；19z 单条命令临时改成忙机器，不改这里的全局钉值。
export FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=40 inodefree=80"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory   # 目标闸放行作者
cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
wt="$1"; brf="$2"; out="$3"; job=$(basename "$(dirname "$out")")
rc=0; say=""
submit_form() {   # $1 PASS/FAIL $2 why：用真 form 交结果表（forms.py 核），有判据就逐条记
  local st="$1" why="$2" aid kind
  mkdir -p "$wt/_tmp/evidence"; echo 步骤 > "$wt/_tmp/evidence/1.txt"
  for aid in $(grep -E '^(- )?A[1-9][0-9]* \[[^]]+\] ' "$brf" | sed -n 's/^- //; s/^\(A[0-9]*\) .*/\1/p'); do
    kind="$(grep -E "^(- )?$aid \[[^]]+\]" "$brf" | sed -n 's/^.*\[\([^]]*\)\].*/\1/p' | head -1)"
    if [ "$kind" = "测试" ]; then
      if [ "$st" = PASS ]; then ( cd "$wt" && form check "$aid" -- true >/dev/null 2>&1 ); else ( cd "$wt" && form check "$aid" -- false >/dev/null 2>&1 ); fi
    else
      if [ "$st" = PASS ]; then ( cd "$wt" && form item "$aid" PASS --got "看到了" --evidence _tmp/evidence/1.txt >/dev/null 2>&1 ); else ( cd "$wt" && form item "$aid" FAIL --got "没过" --evidence _tmp/evidence/1.txt >/dev/null 2>&1 ); fi
    fi
  done
  ( cd "$wt" && form submit "$st" --why "$why" --notes "自检替身" >/dev/null 2>&1 )
}
case "$job" in
  *slow*) sleep 10 ;;
  *medium*) sleep 1 ;;
  *) sleep 0.01 ;;
esac
case "$job" in
  *bad*) rc=3 ;;
  *pround*) say=$'轮次：r0-别的轮\n结论：YES' ;;
  *pwiponce*) [ -e "$(dirname "$out")/pwip-once" ] || { : > "$(dirname "$out")/pwip-once"; echo "$job $RANDOM" >> "$wt/change.txt"; git -C "$wt" add change.txt 2>/dev/null && git -C "$wt" commit -qm "fac 在被掐断时替工人保存：$job" 2>/dev/null || :; } ;;   # 只在第一轮留下 WIP 抢救提交；第二轮 rc=0、什么都没提交
  pdep171)   # #171 第 3 轮：前两轮只留 WIP 抢救提交，第三轮正常提交（重入队后重跑）
    pc="$(dirname "$out")/pdep-round"; c="$(cat "$pc" 2>/dev/null || echo 0)"; c=$((c + 1)); echo "$c" > "$pc"
    if [ "$c" -le 2 ]; then
      echo "$job $RANDOM" >> "$wt/change.txt"; git -C "$wt" add change.txt 2>/dev/null && git -C "$wt" commit -qm "fac 在被掐断时替工人保存：$job" 2>/dev/null || :
    else
      echo "$job $RANDOM" >> "$wt/change.txt"; git -C "$wt" add change.txt 2>/dev/null && git -C "$wt" commit -qm "$job 作者改动" 2>/dev/null || :
    fi ;;
  *no1*) say="结论：NO" ;;
  *pwip*)
    echo "$job $RANDOM" >> "$wt/change.txt"; git -C "$wt" add change.txt 2>/dev/null && git -C "$wt" commit -qm "fac 在被掐断时替工人保存：$job" 2>/dev/null || : ;;
  *ptail*) say="做到一半"$'\n</｜DSML｜' ;;
  *-审查|*-验收|*-走查) say="结论：YES" ;;
esac
case "$job" in
  *pwip*|*ptail*|pdep171) ;;   # 未正常交卷的替身：只有 WIP 提交或尾部畸形截断
  *-审查|*-验收|*-走查) ;;   # 评审、验收、走查不改产品代码
  *) echo "$job $RANDOM" >> "$wt/change.txt"; git -C "$wt" add change.txt 2>/dev/null && git -C "$wt" commit -qm "$job 作者改动" 2>/dev/null || : ;;
esac
case "$job" in
  *-验收|*-走查)
    vd=VERIFIED; tok="$(sed -n 's/^轮次：//p' "$brf" | head -1)"; fail=""
    case "$job" in
      *novd*) vd= ;;
      *wronground*) tok=r0-别的轮 ;;
      *nv*|*no1*) vd=NOT_VERIFIED; fail="没过：下单走不通" ;;
    esac
    mkdir -p "$wt/_tmp/evidence"; echo 步骤 > "$wt/_tmp/evidence/1.txt"
    if [ -n "$vd" ]; then
      { printf '%s\n' "$vd"; printf '轮次：%s\n' "$tok"; printf '体检：0\n'; [ -z "$fail" ] || printf '%s\n' "$fail"; printf '跳过的地图行：无\n'; } > "$wt/_tmp/evidence/verdict"
    fi ;;
esac
# 结果表（forms.py）：有判据就逐条记，再交表；故意没结论的那几类不交
if [ "${FAC_WORKER_ROLE:-}" != "作者" ]; then
  case "$job" in
    *pround*|*pinc*|*pfen*|*novd*|*wronground*) ;;   # 这些用例要的是“没写出能认的结论”，不交结果表
    *pauto-审查) proot="${out%%/_tmp/factory/*}"; mk="$proot/_tmp/factory/pauto-审查/once"; if [ -f "$mk" ]; then submit_form PASS "第二轮过"; else mkdir -p "$(dirname "$mk")"; : > "$mk"; submit_form FAIL "审查问题：第一轮没过"; fi ;;
    *rchk-审查) submit_form FAIL "审查问题：空输入崩了" ;;
    *achk-验收) submit_form FAIL "验收问题：下单走不通" ;;
    *nv*|*no1*) submit_form FAIL "下单走不通" ;;
    *-审查|*-验收|*-走查) submit_form PASS "逐条核过" ;;
    *) case "${FAC_WORKER_ROLE:-}" in 审查|验收|走查) submit_form PASS "逐条核过" ;; esac ;;
  esac
fi
printf '报告\n%s\n' "$say" > "$out/stdout.txt"
echo "$rc" > "$out/rc"
case "$job" in
  *pdrip*-验收) [ -e "$(dirname "$out")/linger-once" ] || { : > "$(dirname "$out")/linger-once"; sleep 12; } ;;   # 第一轮结果都写好了人还没退：留给 --drop 取消这一轮（第二轮照常马上退）
esac
exit "$rc"
E
cp "$EN/zcode" "$EN/devin"; chmod +x "$EN/zcode" "$EN/devin"
export FAC_ENGINES="zcode devin"
legacy_start_ready
qjob() { mkdir -p ".factory/queue/$1"; if [ "$2" = 验收 ]; then printf '角色：%s\n引擎：%s 自检\n资源：cpu=%s mem=1\n%s\n# 任务\n## 照样要能用的\n没有收紧\n' "$2" "$3" "$4" "$5"; else printf '角色：%s\n引擎：%s 自检\n资源：cpu=%s mem=1\n%s\n# 任务\n' "$2" "$3" "$4" "$5"; fi > ".factory/queue/$1/brief.md"; }
start_pump() { FAC_PUMP_POLL=0.05 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
stop_pump() { kill "$PUMPPID" 2>/dev/null || :; wait "$PUMPPID" 2>/dev/null || :; }
killgrp() { local i; [ -n "$1" ] && [ "$1" != "$$" ] && kill -- -"$1" 2>/dev/null || return 0; for i in $(seq 100); do kill -0 -- -"$1" 2>/dev/null || return 0; sleep 0.1; done; }   # 等整组真退了才往下走：它的 git 还占着 index.lock，下一条一提交就撞上（苹果 CI 上撞到过）   # 泵派的活各自一个进程组；绝不打到自检自己（占用账里伪造的占用写过自检的进程号）
waitfor() { local i; for i in $(seq 1 $(( ${2:-240} * 10 ))); do eval "$1" && return 0; sleep 0.05; done; return 1; }   # 第二个参数：最多等几秒（每 0.05 秒看一次，总时长不变）
pump_settled() { python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("settled",0))' 2>/dev/null || echo 0; }
pump_pid() { python3 -c 'import json,sys; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get(sys.argv[1],{}).get("pid",""))' "$1" 2>/dev/null; }
wait_pump_settled() { local base="${1:-$(pump_settled)}"; waitfor '[ "$(pump_settled)" -gt '"$base"' ]'; }
setup_cap_host() {
  printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"
  cat > "$CF/ext/remote.sh" <<'E'
case "$job" in
  *cap1-short*) sleep "${CAP_SHORT_S:-8}" ;;
  *cap2-long*) sleep "${CAP_LONG_S:-150}" ;;
  *slow*) sleep "${CAP_SLOW_S:-1}" ;;
  *) sleep 0.5 ;;
esac
printf '报告\n' > "$out/stdout.txt"
rc=0
E
  rm -rf "$CF/probe" "$CF/leases"
}
start_cap_pump() { PATH="$PB:$PATH" PCPU="${1:-4}" PLOAD1=0 PMEMTOT=8 PMEMFREE=8 PCLI_ZCODE=yes PCLI_DEVIN=yes FAC_HOST=fh FAC_PUMP_POLL=0.3 FAC_PUMP_LAUNCH_GRACE_S="${CAP_GRACE_S:-120}" bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
clear_cap_host() { rm -f "$CF/places" "$CF/migrate" "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; }
deadpit() { python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)'; }

# 19z. 本机容量只看钉的数（负向核对：口子失效时，空闲机器上这条也会派出活而红）。改钉成忙机器——4 核只剩 0.4 核空——
#     要 0.5 核的活一件不派；瞬态（空出核不够）等 2s 不停泵，持续超过 FAC_PUMP_WAIT_NOTIFY_S 只发一次 notify；
#     永久配置/资源不可能（99 核、FAC_PLACE_DENY 项目排除）到时限叫醒“队列派不动”，原因里写的是钉的数（扣后 0.4：容量 4.0）；
#     fac run 现探那条路（place fresh=True）也按钉的数判放不下。跑完清探测缓存，下一件起换回钉的 4 核全空
rm -rf "$CF/probe" "$CF/leases"
qjob pbusy 作者 zcode 0.5 ""
# 瞬态：loadfree=0.4 等 2s 不停泵，仍在队未派、原因里带钉的容量数字
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 FAC_PUMP_WAIT_NOTIFY_S=9999 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor 'grep -q "扣后 0.4" "$T/pump.out" 2>/dev/null && grep -q "容量 4.0" "$T/pump.out" 2>/dev/null'; k=$?
sleep 2
kill -0 "$PUMPPID" 2>/dev/null; a=$?
! grep -q '^叫醒：队列派不动' "$T/pump.out"; b=$?
! grep -q '^派：pbusy' "$T/pump.out" && [ -f .factory/queue/pbusy/brief.md ] && grep -q '容量 4.0' "$T/pump.out" && grep -q '扣后 0.4' "$T/pump.out"; l=$?
kill "$PUMPPID" 2>/dev/null; wait "$PUMPPID" 2>/dev/null
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
# 瞬态超阈值：只发一次 notify，不停泵
qjob pbusy 作者 zcode 0.5 ""
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 FAC_PUMP_WAIT_NOTIFY_S=1 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor 'grep -q "^队列在等：" "$T/pump.out" 2>/dev/null'; h=$?
sleep 1.2
kill -0 "$PUMPPID" 2>/dev/null; i=$?
[ "$(grep -c '^队列在等：' "$T/pump.out")" = 1 ]; j=$?
kill "$PUMPPID" 2>/dev/null; wait "$PUMPPID" 2>/dev/null
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
# 永久：99 核 1s 必停泵
qjob pbusy 作者 zcode 99 ""
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
grep -q '^叫醒：队列派不动' "$T/pump.out"; d=$?
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
# 永久：FAC_PLACE_DENY 项目排除本机 1s 必停泵
qjob pbusy 作者 zcode 0.5 ""
FAC_PLACE_DENY='*' FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; f=$?
grep -q '^叫醒：队列派不动' "$T/pump.out" && grep -q '项目排除了这个场所' "$T/pump.out"; g=$?
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
# fac run 现探
qjob pbusy 作者 zcode 0.5 ""
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" PYTHONPATH="$H/scripts" python3 -c 'import placing,sys; r=placing.place(sys.argv[1],"pbusy","zcode","作者",sys.argv[2],register=False,engine_present=True,fresh=True); ev=[x for x in r["evaluations"] if x["type"]=="local"]; sys.exit(0 if not r.get("selected") and ev and not ev[0]["ok"] else 1)' "$PWD" .factory/queue/pbusy/brief.md; e=$?
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ] && [ $j = 0 ] && [ $k = 0 ] && [ $l = 0 ]; ok "泵·瞬态不叫醒（超阈值只 notify 一次、仍在队未派且原因含钉的容量数字）、永久（99 核 / FAC_PLACE_DENY）必叫醒（NEVER_WAITS）+ fac run 现探" $?

# 20. 新入队（本机钉 4 核全空）：要 0.5 核的 pa 有空位，派了出队；要 99 核的 pc、pz 超过钉的 4 核，留队；pb 等着放不下的 pz，留队
qjob pa 作者 zcode 0.5 ""; qjob pb 作者 zcode 0.5 "依赖：pz"; qjob pc 作者 zcode 99 ""; qjob pz 作者 zcode 99 ""
start_pump
waitfor 'grep -q "派：pa" "$T/pump.out" 2>/dev/null'; a=$?
wait_pump_settled 0; w=$?
papid=$(pump_pid pa)
stop_pump
killgrp "$papid"   # 等 pa 的后台进程真退干净再进下一条用例，别让它接着写产物/占账搅乱 21
[ $a = 0 ] && [ $w = 0 ] && [ ! -f .factory/queue/pa/brief.md ] && [ -f .factory/queue/pb/brief.md ] && [ -f .factory/queue/pc/brief.md ] && [ -f .factory/queue/pz/brief.md ]; ok "泵矩阵·新入队：有空位派、没空位留队、依赖没满足留队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 21. 一件结束 YES（作者交了）：accept.md/review.md 同时入队同一件事，派出去都不是作者那家，双 YES 进 ready.tsv
#     （三件各要 0.5 核 1G，本机钉 4 核空 4、内存 8G，够同时派）
mkdir -p .factory/queue/pd; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd/brief.md
printf '角色：验收\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/pd/accept.md
printf '角色：审查\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/pd/review.md
start_pump
waitfor 'grep -q "	pd" .factory/queue/ready.tsv 2>/dev/null'; a=$?
waitfor 'grep -q "派：pd-审查（devin" "$T/pump.out" 2>/dev/null && grep -q "派：pd-验收（devin" "$T/pump.out" 2>/dev/null'; b=$?
stop_pump
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 YES 有空位：验收审查同时入队同时派（不是作者那家），双 YES 进待合并" $?
# 双 YES 后同名同文再入队不重跑，叫醒等合并；内容改过的照派新一轮
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：已双 YES，等合并'; d=$?
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n改过的内容\n' > .factory/queue/pd/brief.md
start_pump
waitfor 'grep -q "^派：pd（zcode" "$T/pump.out" 2>/dev/null'; e=$?
waitfor '[ -n "$(pump_pid pd)" ]' 20
fpid=$(pump_pid pd)
stop_pump; killgrp "$fpid"
[ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·双 YES 后同名同文不重启，内容变了照派新一轮" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pd _tmp/factory/pd-验收 _tmp/factory/pd-审查 _tmp/wt-pd

# 22. 结束 YES 没空位：验收审查照入队但派不出去（要 99 核，超过本机钉的 4 核），留在队列里等
mkdir -p .factory/queue/pd2; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd2/brief.md
printf '角色：验收\n资源：cpu=99 mem=1\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/pd2/accept.md
printf '角色：审查\n资源：cpu=99 mem=1\n# 审\n' > .factory/queue/pd2/review.md
start_pump
waitfor '[ -f .factory/queue/pd2-验收/brief.md ] && [ -f .factory/queue/pd2-审查/brief.md ]'; a=$?
base=$(pump_settled); wait_pump_settled "$base"; w=$?
stop_pump
[ $a = 0 ] && [ $w = 0 ] && ! ls "$CF/leases" 2>/dev/null | grep -q 'pd2-'; ok "泵矩阵·结束 YES 没空位：验收审查入队但留下排队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 23. 一件结束 NO：泵退出叫醒，最后一行写原因和要主管做什么（有空位）
qjob pn-no1 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：要返工' && tail -1 "$T/pump.out" | grep -q '下单走不通' && ! grep -qE '^叫醒：(审查|验收) NO' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 NO 有空位：几道有结果只叫一次要返工，最后一行带原因和要做什么，不再单独叫审查/验收 NO" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 24. 结束 NO 没空位（队里还有放不下的活）：照样叫醒
qjob pn2-no1 审查 zcode 0.5 ""; qjob pfill 作者 zcode 99 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：要返工' && tail -1 "$T/pump.out" | grep -q '下单走不通'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 NO 没空位：照样退出叫醒，要返工带问题" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 25. 环境失败换场所重派 2 次（各不算一轮）；第 3 次还败才退出叫醒（按改的来）
qjob pe-bad 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q 换场所重派第 2 次 "$T/pump.out"'; a=$?
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; b=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：环境失败第 3 次'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$(grep -c '^派：pe-bad' "$T/pump.out")" = 3 ] && [ -f .factory/queue/pe-bad/brief.md ]; ok "泵矩阵·环境失败：重派 2 次不算一轮，第 3 次退出叫醒且任务书回队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 26. 环境失败重派后没空位（活要 99 核）：任务书回到队列里等，不丢、不重起、不叫醒
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/pf2/out-zcode .factory/pump
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=99 mem=1\n# 任务\n' > _tmp/factory/pf2/brief.md
printf '3' > _tmp/factory/pf2/out-zcode/rc; printf '报告\n' > _tmp/factory/pf2/out-zcode/stdout.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"pf2":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '[ -f .factory/queue/pf2/brief.md ]'; a=$?
base=$(pump_settled); wait_pump_settled "$base"; w=$?
stop_pump
[ $a = 0 ] && [ $w = 0 ] && ! ls "$CF/leases" 2>/dev/null | grep -q pf2 && ! grep -q '^叫醒' "$T/pump.out"; ok "泵矩阵·环境失败没空位：重派回队留队，不丢不叫醒" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pf2

# 27. 泵被杀后重起：占用账里还在跑的不重复起（队列里哪怕又有它的任务书）
qjob ps-slow 作者 zcode 0.5 ""
start_pump
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "ps-slow-zcode"'; a=$?
cp "$T/pump.out" "$T/pump1.out"; stop_pump
qjob ps-slow 作者 zcode 0.5 ""   # 任务书又回到队列（比如主管重放、或崩在出队前）
start_pump
base=$(pump_settled); wait_pump_settled "$base"; w=$?
n2=$(grep -c '派：ps-slow' "$T/pump.out" 2>/dev/null); n2=${n2:-0}
stop_pump; fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("ps-slow",{}).get("pid",""))' 2>/dev/null); killgrp "$fpid"
[ $a = 0 ] && [ $w = 0 ] && [ "$n2" = 0 ]; ok "泵矩阵·被杀重起：还在跑的不重复起（三个状态列同一规矩）" $?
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
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > _tmp/factory/pq/brief.md
printf '1' > _tmp/factory/pq/out-zcode/rc; : > _tmp/factory/pq/out-zcode/quota-exhausted.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"pq":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：额度尽'; b=$?
[ $a = 0 ] && [ $b = 0 ] && [ -f .factory/queue/pq/brief.md ]; ok "泵·额度尽退出叫醒且任务书回队" $?
rm -rf .factory/queue .factory/pump _tmp/factory/pq

# 31. 头部写错：指明哪一行；角色或引擎写错叫任务书写错，不叫修好机器
mkdir -p .factory/queue/ph1; printf '角色: 审查\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/ph1/brief.md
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
mkdir -p .factory/queue/ph0; printf '引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/ph0/brief.md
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
' >> _tmp/factory/landed.tsv
qjob depB 作者 zcode 0.5 "依赖：depA"
start_pump
waitfor 'grep -q "派：depB" "$T/pump.out" 2>/dev/null'; a=$?
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("depB",{}).get("pid",""))' 2>/dev/null)
stop_pump; killgrp "$fpid"
[ $a = 0 ] && ! grep -q '等依赖 depA' "$T/pump.out"; ok "泵·已合并的依赖算已满足" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/depA _tmp/factory/depB; [ -f _tmp/factory/landed.tsv ] && { awk '!/factory-depA/' _tmp/factory/landed.tsv > _tmp/factory/landed.tsv.tmp; mv _tmp/factory/landed.tsv.tmp _tmp/factory/landed.tsv; }

# 33. 闸门拦下（没写退出码）：不是环境失败，叫醒带闸门原话，任务书回队
# 0.14.0 起缺 goal.md 会先被开工硬拦挡住；这里留一条本件的开工放行，删掉 tally.jsonl 让 fac run 准确撞上目标闸退 2
rm -f .factory/goal.md _tmp/factory/tally.jsonl; printf '%s\t开工\tpgate\t用户原话：自检\n' "$(date -u +%FT%TZ)" >> _tmp/factory/bypass.tsv; commit_factory
qjob pgate 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：目标还没说清' "$T/pump.out" && ! grep -q '^叫醒：环境失败' "$T/pump.out" && [ -f .factory/queue/pgate/brief.md ]; b=$?
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
[ $a = 0 ] && [ $b = 0 ]; ok "泵·闸门退 2 不当环境失败，叫醒原因就是原话且任务书回队" $?
rm -f _tmp/factory/bypass.tsv
rm -rf .factory/queue .factory/pump

# 33b. 主检出 .factory 不一致这道闸：泵不换场所重派，叫醒原因就是闸门原话
echo x > .factory/pumpgate.tmp
qjob pmismatch 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
cnt=$(grep -c '^派：pmismatch' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '^叫醒：主检出的 .factory' "$T/pump.out" && grep -q '没进主线提交' "$T/pump.out" && ! grep -qE '换场所重派|环境失败' "$T/pump.out" && [ "$cnt" = 1 ] && [ -f .factory/queue/pmismatch/brief.md ]; b=$?
rm -f .factory/pumpgate.tmp
[ $a = 0 ] && [ $b = 0 ]; ok "泵·主检出配置不一致退 2：不换场所重派，叫醒原因就是闸门原话" $?
rm -rf .factory/queue .factory/pump

# 33b2. .factory 未提交导致任务挂起；随后 git commit 对齐（不改文件内容、不改任务书），下一轮自动解挂派发
#       （负向核对：gate_sig 不拼 HEAD/status 摘要，提交后任务书与文件字节都没变，palign 仍 suspended、不派，b/d/e 红）
rm -rf .factory/queue .factory/pump "$CF/leases"
echo x > .factory/align.tmp
qjob palign 作者 zcode 0.5 ""
bash "$F" pump --step --max 1 > "$T/step.out" 2>&1
waitfor '[ -s .factory/pump/palign.fac-rc ]' 60; a=$?
bash "$F" pump --step --max 1 > "$T/step.out" 2>&1
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "palign" in (d.get("suspended") or {}) else 1)'; b=$?
[ -f .factory/queue/palign/brief.md ] && [ ! -f .factory/queue/palign-审查/brief.md ] && [ ! -f .factory/queue/palign-验收/brief.md ]; c=$?
git add .factory/align.tmp && git commit -qm "对齐 .factory" -- .factory/align.tmp && git push -q origin HEAD:main && git fetch -q origin
git show --name-only --format= HEAD | grep -qx .factory/align.tmp; fc=$?
bash "$F" pump --step --max 1 > "$T/step.out" 2>&1
grep -q '挂起解除：palign' "$T/step.out" && grep -q '^派：palign' "$T/step.out"; d=$?
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "palign" not in (d.get("suspended") or {}) else 1)'; e=$?
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("palign",{}).get("pid",""))' 2>/dev/null)
killgrp "$fpid"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $fc = 0 ] && [ $d = 0 ] && [ $e = 0 ] || { echo "--33b2 a=$a b=$b c=$c fc=$fc d=$d e=$e--"; cat "$T/step.out"; }
ok "泵·.factory 未提交挂起，git commit 对齐（文件内容/任务书都没变）后下一轮自动解挂派发" $(( a | b | c | fc | d | e ))
git worktree remove --force _tmp/wt-palign 2>/dev/null || :; git branch -qD factory/palign 2>/dev/null || :
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-palign _tmp/factory/palign

# 33c. 队列任务书头部“绕过：项目配置 <理由>”：主检出停在别的分支时，带理由的那件能派、bypass.tsv 多一条，工人那份 brief.run.md 不带这一行；
#      同一项目不带的那件照样拦：叫醒第一句是停住的原因、直接给出该加的那一行、日志路径在后面；别的项目不受影响；泵自己环境里带来的 FAC_FACTORY_MISMATCH 不算；
#      改了任务书重新入队、没带这行的不沿用上一版的放行，带着的照放行
#      （负向核对：launch 不把理由带给 fac run，带理由的 bp1 也拦、第一段 a 红；摘掉 worker_brief，bp1 的 brief.run.md 里有“绕过：”，b 红；
#        launch 不摘泵环境里的 FAC_FACTORY_MISMATCH，bp3 的 bypass.tsv 多一行，f 红；放行不看任务书内容，bp1 改了没带行还放行，g 红）
rm -rf "$T/bp" "$T/bq" "$CF/leases"; git clone -q "$T/sp.git" "$T/bp"; git clone -q "$T/sp.git" "$T/bq"; mkdir -p "$T/bp/_tmp/factory" "$T/bq/_tmp/factory"; legacy_start_ready --root "$T/bp" --engines "$FAC_ENGINES"; legacy_start_ready --root "$T/bq" --engines "$FAC_ENGINES"; cd "$T/bp" || exit 2; git checkout -q -b side; echo '# side' >> .factory/config; git add .factory/config; git commit -qm side配置不同
bpcnt() { local n; n="$(grep -c 项目配置不一致 _tmp/factory/bypass.tsv 2>/dev/null)"; echo "${n:-0}"; }   # 被拦的活泵照旧先打“派：”，看 bypass.tsv 的行数和回队的任务书
bpfpid() { python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get(sys.argv[1],{}).get("pid",""))' "$1" 2>/dev/null; }
bpq() { rm -rf .factory/queue .factory/pump "$CF/leases"; }   # 被拦下的活会回队：每段从空队列开始
bpq; qjob bp1 作者 zcode 0.5 "绕过：项目配置 主检出在 side 上，照这份干"
start_pump
waitfor '[ -s _tmp/factory/bp1/brief.run.md ] && [ "$(bpcnt)" -ge 1 ]' 40; w=$?
fpid="$(bpfpid bp1)"; stop_pump; killgrp "$fpid"
grep -q '^派：bp1' "$T/pump.out" && [ "$(bpcnt)" = 1 ] && grep -q $'\t项目配置不一致\tbp1\t主检出在 side 上，照这份干$' _tmp/factory/bypass.tsv; a=$?
[ -s _tmp/factory/bp1/brief.run.md ] && ! grep -q '绕过：' _tmp/factory/bp1/brief.run.md && grep -q '^绕过：项目配置 主检出在 side 上，照这份干$' _tmp/factory/bp1/brief.md; b=$?
bpq; qjob bp2 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w2=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：主检出的 .factory 和 main 主线对不上： 主检出现在 side，不是 main：切回 main' && tail -1 "$T/pump.out" | grep -q 'bp2 没跑起来' && tail -1 "$T/pump.out" | grep -q '绕过：项目配置 <理由>' && ! grep -q 'FAC_FACTORY_MISMATCH' "$T/pump.out" && [ -f .factory/queue/bp2/brief.md ] && [ "$(bpcnt)" = 1 ] && [ "$(grep -c '^派：bp2' "$T/pump.out")" = 1 ]; c=$?
tail -1 "$T/pump.out" | python3 -c 'import sys; s=sys.stdin.read(); x=[s.find(k) for k in ("主检出现在 side", "绕过：项目配置 <理由>", "日志：.factory/pump/bp2.log")]; print(int(-1 not in x and x == sorted(x)))'; o=$?
cd "$T/bq" || exit 2; git checkout -q -b side; echo '# side' >> .factory/config; git add .factory/config; git commit -qm side配置不同; bpq; qjob bq1 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w3=$?
grep -q '^叫醒：主检出的 .factory' "$T/pump.out" && [ -f .factory/queue/bq1/brief.md ] && [ ! -f _tmp/factory/bypass.tsv ] && [ -z "$(grep FAC_FACTORY_MISMATCH "$HOME/.config/factory/config" 2>/dev/null)" ]; e=$?
cd "$T/bp" || exit 2; bpq; qjob bp3 作者 zcode 0.5 ""
FAC_FACTORY_MISMATCH=泵自己环境里带的 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w4=$?
grep -q '^叫醒：主检出的 .factory' "$T/pump.out" && [ -f .factory/queue/bp3/brief.md ] && [ "$(bpcnt)" = 1 ]; f=$?
bpq; qjob bp1 作者 zcode 0.5 "改了内容，没带那一行"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w5=$?
grep -q '^叫醒：主检出的 .factory' "$T/pump.out" && [ -f .factory/queue/bp1/brief.md ] && [ "$(bpcnt)" = 1 ]; g=$?
bpq; qjob bp1 作者 zcode 0.5 "绕过：项目配置 改了内容，这一版也带着"
start_pump
waitfor '[ "$(bpcnt)" = 2 ] && grep -q "^绕过：项目配置 改了内容" _tmp/factory/bp1/brief.md && [ -s _tmp/factory/bp1/brief.run.md ]' 40; w6=$?
fpid="$(bpfpid bp1)"; stop_pump; killgrp "$fpid"
grep -q $'\t项目配置不一致\tbp1\t改了内容，这一版也带着$' _tmp/factory/bypass.tsv && ! grep -q '绕过：' _tmp/factory/bp1/brief.run.md; h=$?
[ "$w" = 0 ] && [ "$w2" = 0 ] && [ "$w3" = 0 ] && [ "$w4" = 0 ] && [ "$w5" = 0 ] && [ "$w6" = 0 ] && [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$o" = 0 ] && [ "$e" = 0 ] && [ "$f" = 0 ] && [ "$g" = 0 ] && [ "$h" = 0 ]
ok "泵·队列任务书头部“绕过：项目配置 <理由>”：主检出在别的分支，带理由的那件能派、bypass.tsv 多一条、工人那份不带这行；不带的照样拦，叫醒第一句是原因、给出该加的那一行、日志在后面；别的项目和泵环境里带来的都不受影响；改了没带行不沿用 $w$w2$w3$w4$w5$w6 $a$b$c$o$e$f$g$h" $?
# 33c 续. 声明了 .factory 只放本地、主线上却有一份 .factory 的项目（这个夹具仓库的主线就带着 .factory）：两头打架，队列里的作者活照样拦，
#      叫醒第一句说清两头各是什么、怎么收场，活回队，bypass.tsv 不多一行（负向核对：factory_sync 不看声明，叫醒里没有“两头打架”，红）
#      声明了、主线上没有的，队列里的活不带理由就派得出去：fac run 那一步同 scripts/selfcheck/gates2a.sh 的“声明了只放本地”
cd "$T/bq" || exit 2; bpq; bash "$F" factory local --ack '公开仓库，.factory 不进 Git' > /dev/null 2>&1
qjob bq3 作者 zcode 0.5 ""; start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w7=$?
grep -q '^叫醒：主检出的 .factory 和 main 主线对不上： 这个项目登记了 .factory 只放本地' "$T/pump.out" && grep -q '两头打架' "$T/pump.out" && grep -q 'fac factory rm' "$T/pump.out" && [ -f .factory/queue/bq3/brief.md ] && [ ! -f _tmp/factory/bypass.tsv ]; i=$?
bash "$F" factory rm > /dev/null 2>&1; bpq; cd "$T/bp" || exit 2
[ "$w7" = 0 ] && [ "$i" = 0 ] || { echo "--两头打架 w7=$w7 i=$i--"; tail -3 "$T/pump.out"; }
[ "$w7" = 0 ] && [ "$i" = 0 ]; ok "泵·声明了 .factory 只放本地、主线上却有一份：队列里的作者活照样拦，叫醒第一句说两头打架、怎么收场，不记 bypass $w7$i" $?

# 33d. “绕过：”写错当场说、不放行：理由空的、名单外的闸（验收、合并这些一律不开）、写在正文里的都不算，也不放行
#      （负向核对：parse_brief 不查名单，bp4 派出去了、bypass.tsv 多一行，a 红；理由空的当写了，bp5 派出去，b 红；正文里的也认，bp6 放行、叫醒里没有“不在头部”，d 红）
n0="$(bpcnt)"; bpq; qjob bp4 作者 zcode 0.5 "绕过：验收 就当验过了"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; u=$?
grep -q '^叫醒：任务书写错：bp4：' "$T/pump.out" && grep -q '第 4 行绕过写错：验收 不在能绕的名单里' "$T/pump.out" && ! grep -q '^派：bp4' "$T/pump.out" && [ "$(bpcnt)" = "$n0" ]; a=$?
bpq; qjob bp5 作者 zcode 0.5 "绕过：项目配置"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; u2=$?
grep -q '^叫醒：任务书写错：bp5：' "$T/pump.out" && grep -q '第 4 行绕过没写理由' "$T/pump.out" && ! grep -q '^派：bp5' "$T/pump.out" && [ "$(bpcnt)" = "$n0" ]; b=$?
PYTHONPATH="$H/scripts" python3 - <<'PYB' && c=0 || c=1
import os, sys, tempfile
import pump
d = tempfile.mkdtemp(); p = os.path.join(d, "brief.md")
def parse(extra):
    open(p, "w", encoding="utf-8").write("角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n" + extra + "# 任务\n")
    r = pump.parse_brief(p); return r["errors"], r["bypass"], r["bypass_outside"]
assert parse("绕过：项目配置   　 \n") == (["第 4 行绕过没写理由（绕过：项目配置 <理由>），不收"], {}, [])   # 只有空格、全角空格
e, b, _ = parse("绕过：项目配置 两行重复\n绕过：项目配置 又一行\n"); assert len(e) == 1 and "重复的绕过行" in e[0], e   # 写两行也当场说
e, b, _ = parse("绕过: 项目配置 半角冒号\n"); assert b == {} and "第 4 行头部写错" in e[0], e   # 半角冒号和别的头部行一样不认
for g in ("目标", "方案", "需求", "复审", "材料", "审查", "合并", "发版", "巡园"):
    e, b, _ = parse("绕过：{} 写了也不放行\n".format(g)); assert b == {} and e and "不在能绕的名单里" in e[0], (g, e, b)
e, b, _ = parse("绕过：项目配置 理由\t带制表符\n"); assert b == {"项目配置": "理由 带制表符"} and not e, (e, b)
open(p, "w", encoding="utf-8").write("角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n\n# 任务\n绕过：项目配置 正文里转述的，不算\n绕过：项目配置 又一处\n")
r = pump.parse_brief(p); assert r["bypass"] == {} and not r["errors"] and r["bypass_outside"] == [6, 7], (r["bypass"], r["errors"], r["bypass_outside"])   # 空行、标题以后的：正文
open(p, "w", encoding="utf-8").write("".join("补一行%d\n" % i for i in range(12)) + "绕过：项目配置 第 13 行，出了头部\n")
r = pump.parse_brief(p); assert r["bypass"] == {} and r["bypass_outside"] == [13], (r["bypass"], r["bypass_outside"])
print("parse ok")
PYB
c=$?
bpq; mkdir -p .factory/queue/bp6; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n\n# 任务\n绕过：项目配置 正文里转述的，不算\n' > .factory/queue/bp6/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; u3=$?
grep -q '^叫醒：主检出的 .factory' "$T/pump.out" && grep -q '任务书第 6 行有“绕过：”，但不在头部，不算' "$T/pump.out" && [ -f .factory/queue/bp6/brief.md ] && [ "$(bpcnt)" = "$n0" ]; d=$?
[ "$u" = 0 ] && [ "$u2" = 0 ] && [ "$u3" = 0 ] && [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "泵·“绕过：”写错当场说、不放行：理由空的、名单外的闸、写在正文里的都不算也不放行 $u$u2$u3 $a$b$c$d" $?
rm -rf "$T/bp" "$T/bq" "$CF/leases"; cd "$SP" || exit 2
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
cnt=$(grep -c '^派：pdup-medium（' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}   # 只数作者这件；自动排上的 -审查 也以它开头
[ $a = 0 ] && [ "$cnt" = 1 ] && [ $b = 0 ]; ok "泵·同名同内容入队两次只派一次" $?
# 派出去后马上出队，不等租约登记：派出那一刻再入队的同名任务书不会被当成原件删掉（负向核对：出队挪回登记以后，红）
pl="$(python3 - "$H" "$PWD" <<'PY' 2>&1
import os, sys; sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root = sys.argv[2]; q = os.path.join(root, ".factory", "queue", "pq-race"); os.makedirs(q, exist_ok=True)
open(os.path.join(q, "brief.md"), "w").write("角色：作者\n引擎：zcode 自检\n资源：cpu=0.1 mem=0.1\n# 任务\n旧\n")
seen = []
def fake_wait(root_, job, proc, *a, **k):   # 等租约登记的这一刻原件必须已出队；用户此刻改了内容再入队
    seen.append("pre=" + ("present" if os.path.exists(os.path.join(q, "brief.md")) else "absent")); os.makedirs(q, exist_ok=True); open(os.path.join(q, "brief.md"), "w").write("角色：作者\n引擎：zcode 自检\n资源：cpu=0.1 mem=0.1\n# 任务\n新\n"); return True
pump.wait_lease_registered = fake_wait; pump.make_worktree = lambda root_, name: (root_, "")
pump.fac_path = lambda: "/bin/true"; pump.save_state = lambda *a, **k: None
st = {"inflight": {}}; spec = {"name": "pq-race", "role": "作者", "brief": os.path.join(q, "brief.md"), "_engine": "zcode"}
pump.launch(root, "pq-race", spec, st, {})
b = os.path.join(q, "brief.md"); print(" ".join(seen), "left=" + (open(b).read().strip().splitlines()[-1] if os.path.exists(b) else "none"))
PY
)"; rm -rf .factory/queue/pq-race _tmp/factory/pq-race .factory/pump/pq-race.*; has "$pl" 'pre=absent' && has "$pl" 'left=新'; ok "泵·派出那一刻再入队的同名任务书留在队里，不被当成原件删掉 $pl" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 35b. 同一轮连派两件也要等租约入账再估下一件：受控假场所 4 核已占 1 核（扣 10% 保留阈值后只够一件 2 核），两件 2 核只起一件
#      CAP_SLOW_S=10：防慢机 macOS 上 1 秒跑完提前释租约导致 cnt=2 假红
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
CAP_SLOW_S=10 start_cap_pump 4
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "pcap.*-slow-zcode"'; a=$?
base=$(pump_settled); wait_pump_settled "$base"; w=$?
cnt=$(grep -c '^派：pcap' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
[ "$w" = 0 ] && [ "$cnt" = 1 ] && { [ -f .factory/queue/pcap1-slow/brief.md ] || [ -f .factory/queue/pcap2-slow/brief.md ]; }; b=$?
fpids=$(python3 -c 'import json; print(" ".join(str(x.get("pid","")) for x in json.load(open(".factory/pump/state.json")).get("inflight",{}).values()))' 2>/dev/null)
stop_pump; for fp in $fpids; do killgrp "$fp"; done
[ $a = 0 ] && [ $b = 0 ]; ok "泵·同一轮派活等租约入账，不重复估价超派" $?
kill "$HOLDPID" 2>/dev/null; wait "$HOLDPID" 2>/dev/null
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-pcap1-slow _tmp/wt-pcap2-slow; clear_cap_host

# 35c. 容量只够 2 件入队 3 件：先让优先级 9/8 的两件占满 2 位、租约入账后再入第三件（避开泵等租约超时窗口里的重复估价），
#      泵同一时刻最多起 2 个 fac run；第 3 件等前两件之一空出位才起；用例把启动宽限调短到 3 秒，第 1 件 8 秒后先空出位，长跑 5 秒超过宽限不算环境失败
setup_cap_host
cap_procs() { ps -eo pgid,args= 2>/dev/null | awk -v root="$caproot/_tmp/wt-cap" 'index($0,"/scripts" "/fac run") && index($0,root) { if (!($1 in seen)) { seen[$1]=1; cnt++ } } END { print cnt+0 }'; }
caproot="$PWD"; waitfor '[ "$(cap_procs)" = 0 ]' 30   # 上一条用例的 fac run 真退干净再量峰值，别把残留进程算进并发
: > "$T/capcount"; t0cap=$(date +%s)
qjob cap1-short 调研 zcode 2 "优先：9"; qjob cap2-long 调研 zcode 2 "优先：8"
CAP_LONG_S=5 CAP_GRACE_S=3 start_cap_pump 4
( while kill -0 "$PUMPPID" 2>/dev/null; do
    cnt=$(cap_procs)
    echo "$cnt" >> "$T/capcount"
    sleep 0.2
  done ) & MONCAP=$!
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "cap1-short-zcode" && ls "$CF/leases" 2>/dev/null | grep -q "cap2-long-zcode"' 120; occupiedcap=$?
qjob cap3-short 调研 zcode 2 "优先：7"
a=1
for i in $(seq 1 600); do
  grep -q '^叫醒：队列空了' "$T/pump.out" 2>/dev/null && { wait "$PUMPPID" 2>/dev/null || :; a=0; break; }   # 先看到收尾叫醒再 wait，进程成僵尸也不空等到超时
  kill -0 "$PUMPPID" 2>/dev/null || { wait "$PUMPPID" 2>/dev/null || :; a=0; break; }
  sleep 0.5
done
stop_pump
for fp in $(python3 -c 'import json; print(" ".join(str(x.get("pid","")) for x in json.load(open(".factory/pump/state.json")).get("inflight",{}).values()))' 2>/dev/null); do killgrp "$fp"; done
wait "$MONCAP" 2>/dev/null || :; t1cap=$(date +%s)
maxcap=$(python3 -c 'import sys; print(max([int(x) for x in open(sys.argv[1]) if x.strip()] or [0]))' "$T/capcount")
python3 - "$T/pump.out" <<'PYO'
import sys
lines=open(sys.argv[1],encoding="utf-8").read().splitlines()
def at(prefix):
    for i,x in enumerate(lines):
        if x.startswith(prefix): return i
    return -1
s1,s2,s3=at("派：cap1-short"),at("派：cap2-long"),at("派：cap3-short")
sys.exit(0 if min(s1,s2,s3)>=0 and s1<s2<s3 else 1)
PYO
ordercap=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：队列空了'; endedcap=$?
! grep -q '环境失败' "$T/pump.out"; noenvcap=$?
# 缺省的启动宽限常量没人动过：用例把宽限调短到 3 秒是在验“超过宽限的长跑不算环境失败”，缺省值得还是 120 秒（改了这里，真机上慢启动的活会被误判）
PYTHONPATH="$H/scripts" python3 -c 'import sys, pump; sys.exit(0 if pump.LAUNCH_GRACE_S == 120 else 1)'; gracecap=$?
[ $a = 0 ] && [ "$occupiedcap" = 0 ] && [ "$maxcap" -le 2 ] && [ "$ordercap" = 0 ] && [ "$endedcap" = 0 ] && [ "$noenvcap" = 0 ] && [ "$gracecap" = 0 ] && [ $((t1cap-t0cap)) -ge 4 ]; r=$?; [ $r = 0 ] || { echo "--35c a=$a occupied=$occupiedcap maxcap=$maxcap order=$ordercap end=$endedcap noenv=$noenvcap grace=$gracecap dt=$((t1cap-t0cap))--"; tail -20 "$T/pump.out"; }
ok "泵·容量只够 2 件入队 3 件（优先 9/8 先占满 2 位）：最多起 2 个，第 3 件等第 1 件空出位，超过启动宽限的长跑不算环境失败（峰值 ${maxcap}）；缺省启动宽限仍是 120 秒" $r
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-cap1-short* _tmp/wt-cap2-long* _tmp/wt-cap3-short*; clear_cap_host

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
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w=$?
stop_pump
[ $w = 0 ] && [ ! -e .factory/queue/ready.tsv ] && ! grep -q '双 YES' "$T/pump.out"; a=$?
python3 -c 'import json; sys=__import__("sys"); d=json.load(open(".factory/pump/state.json")); sys.exit(0 if not d.get("rounds",{}) and not d.get("verdicts",{}) else 1)'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·上一轮旧结论不算这一轮" $?
rm -rf .factory/queue .factory/pump _tmp/factory/stale-审查


# 38b. 检查归工厂：FAC_AUTO_REWORK=on 第一轮审查没过自动入队一轮（不叫醒），第二轮都过了只叫一次“可以合了”；
#      同名审查第二轮照派（旧结果不算新一轮）；上一轮的旧结果（作者已交活）stale_judge_result 认得出，不算进新一轮
#      （负向核对：conclude 不按 plan.auto 入队或不等第二轮，审查重派次数不是 2、少自动入队日志，红；stale_judge_result 不看 author_done_at_start，旧结果算进新一轮，红）
printf 'FAC_UI=no\nFAC_AUTO_REWORK=on\n' > .factory/config; commit_factory
cp "$EN/zcode" "$EN/pi"; chmod +x "$EN/pi"; export FAC_ENGINES="zcode devin pi"; legacy_m2_cache "$FAC_ENGINES"   # 两名作者写过分支后还能有第三家来验
qjob pauto 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 240; a=$?
cp "$T/pump.out" "$T/pauto.out"
grep -q '^叫醒：可以合了' "$T/pauto.out" && ! grep -qE '^叫醒：(要返工|审查|验收)' "$T/pauto.out"; b=$?
[ "$(grep -c '^叫醒：' "$T/pauto.out")" = 1 ]; c=$?
cnt=$(grep -c '^派：pauto-审查' "$T/pauto.out" 2>/dev/null); cnt=${cnt:-0}
grep -q 'FAC_AUTO_REWORK=on：返工任务书已自动入队（第 1 轮）' "$T/pauto.out"; d=$?
[ -s _tmp/factory/pauto/rework-1.md ] && grep -q '审查问题：第一轮没过' _tmp/factory/pauto/rework-1.md; e=$?
python3 - "$H" "$PWD" <<'PYST'
import os, sys, tempfile
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
root = sys.argv[2]
q = os.path.join(root, ".factory", "queue", "px")
os.makedirs(q, exist_ok=True)
open(os.path.join(q, "brief.md"), "w").write("角色：作者\n资源：cpu=0.1 mem=0.1\n# 任务\n")
st = {"author_done": {"px": 200.0}, "inflight": {}, "author_engine": {"px": "zcode"}}
info = {"started": 100.0, "author_done_at_start": 100.0}
assert pump.stale_judge_result(root, st, "px", info) is True, "返工已排队时旧结果必须不算"
os.unlink(os.path.join(q, "brief.md"))
info2 = {"started": 100.0, "author_done_at_start": 200.0}
assert pump.stale_judge_result(root, st, "px", info2) is False, "这一轮的结果要算"
os.rmdir(q)
PYST
f=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 2 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ]; r=$?
[ $r = 0 ] || { echo "--38b a=$a b=$b c=$c cnt=$cnt d=$d e=$e f=$f--"; tail -30 "$T/pauto.out"; ls -la _tmp/factory/pauto 2>/dev/null; }
ok "泵·FAC_AUTO_REWORK=on 自动入队一轮，第二轮过了只叫一次可以合了；审查重派第二次，旧结果不算新一轮" $r
printf 'FAC_UI=no\n' > .factory/config; commit_factory
rm -f "$EN/pi"; export FAC_ENGINES="zcode devin"; legacy_m2_cache "$FAC_ENGINES"
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-pauto _tmp/factory/pauto*

# 38c. 审查没过、验收过了：只叫一次“要返工”，草稿里有审查的问题，不单独叫“审查 NO”
#      （负向核对：conclude 逐道叫醒，或 write_rework 漏 findings/不去重，叫醒条数、问题原文、草稿次数断言红）
qjob rchk 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 240; a=$?
grep -q '^叫醒：要返工' "$T/pump.out" && grep -q '审查 没过（' "$T/pump.out" && grep -q '审查问题：空输入崩了' "$T/pump.out" && grep -q '结果表与散文结论不一（表：FAIL，散文：YES）' "$T/pump.out" && ! grep -qE '^叫醒：(审查|验收) NO' "$T/pump.out"; b=$?
[ "$(grep -c '^叫醒：' "$T/pump.out")" = 1 ]; c=$?
[ -s _tmp/factory/rchk/rework-1.md ] && grep -q '审查问题：空输入崩了' _tmp/factory/rchk/rework-1.md; d=$?
[ "$(grep -c '审查问题：空输入崩了' _tmp/factory/rchk/rework-1.md)" = 1 ]; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ]; r=$?
[ $r = 0 ] || { echo "--38c a=$a b=$b c=$c d=$d e=$e--"; cat "$T/pump.out"; cat _tmp/factory/rchk/rework-1.md 2>/dev/null; }
ok "泵·审查没过验收过了：只叫一次要返工，草稿里有审查的问题且去重" $r
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-rchk

# 38d. 验收没过、审查过了：只叫一次“要返工”，草稿里有验收的问题，不单独叫“验收 NO”
#      （负向核对：验收 FAIL 不进合并结论或漏进草稿，栏数/问题原文/草稿断言红）
qjob achk 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 240; a=$?
grep -q '^叫醒：要返工' "$T/pump.out" && grep -q '验收 没过（' "$T/pump.out" && grep -q '验收问题：下单走不通' "$T/pump.out" && grep -q '结果表与散文结论不一（表：FAIL，散文：YES）' "$T/pump.out" && ! grep -qE '^叫醒：(审查|验收) NO' "$T/pump.out"; b=$?
[ "$(grep -c '^叫醒：' "$T/pump.out")" = 1 ]; c=$?
grep -q '验收问题：下单走不通' _tmp/factory/achk/rework-1.md; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; r=$?
[ $r = 0 ] || { echo "--38d a=$a b=$b c=$c d=$d--"; cat "$T/pump.out"; cat _tmp/factory/achk/rework-1.md 2>/dev/null; }
ok "泵·验收没过审查过了：只叫一次要返工，草稿里有验收的问题" $r
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-achk

# 39. 待合并表：重复的划掉，fac land 合过的划掉，不再拿旧行叫醒
mkdir -p .factory/queue _tmp/factory; rts=$(date +%s); printf '%s\tj1\n%s\tj1\n%s\tj2\n%s\tj3\n' "$rts" "$rts" "$rts" "$rts" > .factory/queue/ready.tsv
printf 'x	v	factory-j1	0	0	0
' >> _tmp/factory/landed.tsv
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

# 42x. 队列里的验收走 fac accept 的同一套收尾：VERIFIED 记进 accept.tsv 和泵状态，回执能开，land 的验收闸能过
printf 'FAC_UI=no
FAC_CHECK=test -f prcpt
' > .factory/config
printf '#!/usr/bin/env bash
git -C "$1" push -q origin "HEAD:main"
' > .factory/land; chmod +x .factory/land; commit_factory
mk prcpt prcpt
printf '{"t":"x","job":"prcpt","engine":"zcode","role":"作者","br":"factory-prcpt","ver":"x"}
' >> _tmp/factory/tally.jsonl
qjob prcpt-验收 验收 zcode 0.5 "需要：无界面"
start_pump
waitfor '[ -s _tmp/factory/prcpt-验收/accept.tsv ] || ! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; b=$?
stop_pump
accst="$(cut -f6 _tmp/factory/prcpt-验收/accept.tsv 2>/dev/null)"
python3 -c 'import json,sys; sys.exit(0 if json.load(open(".factory/pump/state.json")).get("verdicts",{}).get("prcpt",{}).get("验收")=="YES" else 1)'; c=$?
bash "$F" receipt wt-prcpt prcpt-验收 > "$T/rcp.out" 2>&1; d=$?
echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep
bash "$F" land wt-prcpt 标题 "$T/body" > "$T/land.out" 2>&1; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ "$accst" = VERIFIED ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && grep -q '== 验收 prcpt-验收：VERIFIED' ".factory/pump/prcpt-验收.log" && git --git-dir="$T/sp.git" cat-file -e main:prcpt 2>/dev/null; r=$?
[ $r = 0 ] || { echo "--42x accept=$accst rcps=$a,$b,$c,$d,$e--"; cat "$T/pump.out" "$T/rcp.out" "$T/land.out" 2>/dev/null | tail -60; }
ok "泵派验收 VERIFIED：accept.tsv、泵状态、receipt、land 验收闸全走通" $r
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/prcpt-验收; rm -f _tmp/factory/holds/factory-prcpt
rm -f .factory/land; printf 'FAC_UI=no\n' > .factory/config; commit_factory   # 42x 用的 CI 配置收回去，后面的用例按没 CI 的项目走


# 42z. fac accept 拒派的（作者工作树没提交干净）：泵不换场所重派，叫醒说清原原因，任务书回队
mk pdirty pdirty
printf '{"t":"x","job":"pdirty","engine":"zcode","role":"作者","br":"factory-pdirty","ver":"x"}
' >> _tmp/factory/tally.jsonl
echo 没提交 >> _tmp/wt-pdirty/pdirty
qjob pdirty-验收 验收 zcode 0.5 "需要：无界面"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
cnt=$(grep -c '^派：pdirty-验收' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '作者的工作树不干净，先提交' "$T/pump.out" && ! grep -q '换场所重派' "$T/pump.out" && [ "$cnt" = 1 ] && [ -f .factory/queue/pdirty-验收/brief.md ] && [ ! -e _tmp/factory/pdirty-验收/accept.tsv ]; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵派验收被 fac accept 拒派：叫醒原原因，不当环境失败重派" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pdirty-验收 _tmp/wt-pdirty; git branch -qD factory/pdirty 2>/dev/null || :

# 队列里的老验收任务书还没有“照样要能用的”：不卡死在反复重派，第一句说缺哪节、照哪两行补，任务书留在队里
mk pold pold; printf '{"t":"x","job":"pold","engine":"zcode","role":"作者","br":"factory-pold","ver":"x"}\n' >> _tmp/factory/tally.jsonl
qjob pold-验收 验收 zcode 0.5 "需要：无界面"
python3 -c 'import sys; p=sys.argv[1]; s=open(p,encoding="utf-8").read().replace("## 照样要能用的\n没有收紧\n",""); open(p,"w",encoding="utf-8").write(s)' .factory/queue/pold-验收/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
cnt=$(grep -c '^派：pold-验收' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '缺“照样要能用的”一节' "$T/pump.out" && grep -q '没有收紧写“没有收紧”' "$T/pump.out" && grep -q '.factory/queue/<活名>/brief.md' "$T/pump.out" && ! grep -q '换场所重派' "$T/pump.out" && [ "$cnt" = 1 ] && [ -f .factory/queue/pold-验收/brief.md ]; b=$?
[ $a = 0 ] && [ $b = 0 ] || { echo "--老验收任务书 a=$a b=$b cnt=$cnt--"; cat "$T/pump.out"; }
ok "队列老验收任务书缺“照样要能用的”：叫醒说清照哪两行补，不反复重派" $(( a | b ))
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pold-验收 _tmp/wt-pold; git branch -qD factory/pold 2>/dev/null || :


# 48g. #165 返工 F2：作者第一轮被掐断留下 WIP 抢救提交、自动重派 1 次后，第二轮 rc=0 什么都没提交、HEAD 还停在那个 WIP 提交上：
#      照样算没交卷，不派生三路审验，叫醒主控，不写 ready.tsv
#      （负向核对：author_wip_incomplete 要 head != before 才算，第二轮的基线就是那个 WIP 提交、判成正常交卷，叫醒不是“作者未交卷”、队列里排出审查，b 红）
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pwiponce171* _tmp/wt-pwiponce171*
qjob pwiponce171 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; g_wait=$?
g_out=$(cat "$T/pump.out")
[ $g_wait = 0 ] && grep -q '自动重派第 1 次' <<<"$g_out" && grep -q '^叫醒：作者未交卷' <<<"$g_out" && grep -q '连续 2 次未正常提交' <<<"$g_out" && [ "$(grep -c '^派：pwiponce171（' <<<"$g_out")" = 2 ] \
  && [ ! -e .factory/queue/pwiponce171-审查 ] && [ ! -e .factory/queue/pwiponce171-验收 ] && [ ! -e .factory/queue/pwiponce171-走查 ] \
  && ! grep -q $'\tpwiponce171' .factory/queue/ready.tsv 2>/dev/null \
  && git -C _tmp/wt-pwiponce171 log -1 --format=%s 2>/dev/null | grep -q '^fac 在被掐断时替工人保存：pwiponce171' \
  && [ "$(git -C _tmp/wt-pwiponce171 log -5 --format=%s 2>/dev/null | grep -c '^fac 在被掐断时替工人保存：')" = 1 ] \
  && python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); assert d.get("wip_incomplete_retries",{}).get("pwiponce171")==2 and d.get("judge_cutoff",{}).get("pwiponce171") and "pwiponce171" not in (d.get("author_done") or {}) and "pwiponce171" not in (d.get("checks") or {}) and "pwiponce171" not in (d.get("verdicts") or {}), d'; g_ok=$?
[ "$g_wait$g_ok" = 00 ] || { echo "--#165 返工 F2 wait=$g_wait ok=$g_ok--"; printf '%s\n' "$g_out" | tail -25; }
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pwiponce171* _tmp/wt-pwiponce171*
ok "#165 返工 F2：自动重派后第二轮 rc=0 没提交、HEAD 仍是 WIP 抢救提交：不派生三路审验、叫醒主控、不写 ready" $(( g_wait | g_ok ))

# 新13（巡园）：CI 那道悬住了——out-ci 只有占位行、没有 rc，起它的进程已经不在了（rc=3）/ 起了超过 FAC_CI_STUCK_TIMEOUT_S（rc=124，尽力停掉整组）：
#      finalize_finished 补写 rc 和 ENV 结果表（source=factory）、收出 inflight；还在跑、没超时的不碰
#      （负向核对：finalize_finished 里去掉 ci_stuck_closing 那一行，dead/over 的 rc 和 ENV 表不出现，红）
cist_out="$(FAC_CI_STUCK_TIMEOUT_S=1 python3 - "$H" "$PWD" <<'PYCS'
import io, os, sys, time, subprocess, json
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump, placing
CI_PLACEHOLDER = "CI：本轮运行中，结果尚未写出。"
root = sys.argv[2]; fd = os.path.join(root, "_tmp", "factory")
def mk(job, started, live):
    out = os.path.join(fd, job, "out-ci"); os.makedirs(out, exist_ok=True)
    open(os.path.join(out, "stdout.txt"), "w").write(CI_PLACEHOLDER + "\n")
    q = subprocess.Popen(["sleep", "60"], start_new_session=True); pid, ps = q.pid, placing.process_start(q.pid)
    if not live:
        q.kill(); q.wait()
    else:
        kids[pid] = q   # 泵手里有这支的 Popen（launch_ci 登记进 dispatch.children）：退了靠 poll() 收尸
    return job, {"pid": pid, "proc_start": ps, "engine": "", "role": "CI", "ci": True, "thing": job[:-3], "started": started, "log_offset": 0, "brief_hash": ""}
kids = {}
jobs = [mk("cist-dead-ci", time.time(), False), mk("cist-over-ci", time.time() - 5, True), mk("cist-live-ci", time.time(), True)]
st = {"inflight": dict(jobs), "events": []}
real, sys.stdout = sys.stdout, io.StringIO()   # 泵自己的“收：…”打印不进命令替换
pump.finalize_finished(root, st, kids, False)
sys.stdout = real
res = {}
for j, info in jobs:
    out = os.path.join(fd, j, "out-ci")
    rc = open(os.path.join(out, "rc")).read().strip() if os.path.isfile(os.path.join(out, "rc")) else ""
    rs = open(os.path.join(out, "result.json")).read() if os.path.isfile(os.path.join(out, "result.json")) else ""
    rj = json.loads(rs) if rs else {}
    res[j] = [j in (st.get("inflight") or {}), rc, rj.get("status") == "ENV" and rj.get("source") == "factory" and rj.get("job") == j, CI_PLACEHOLDER in open(os.path.join(out, "stdout.txt")).read()]
    if pump.child_or_process_alive(info, {}):
        os.killpg(info["pid"], 9)
print(json.dumps(res, ensure_ascii=False, sort_keys=True))
PYCS
)"; a=$?
[ "$cist_out" = '{"cist-dead-ci": [false, "3", true, false], "cist-live-ci": [true, "", false, true], "cist-over-ci": [false, "124", true, false]}' ]; b=$?
rm -rf _tmp/factory/cist-*; [ "$a$b" = 00 ] || echo "--新13 a=$a b=$b out=$cist_out--"
ok "新13 CI 悬置收口：没 rc、只有占位行的 -ci 活，进程没了补 rc=3、超时补 rc=124 并停整组，都写 ENV 结果表收出 inflight；还在跑没超时的不碰 $a$b" $(( a | b ))

# 新25/新114（巡园）：审验活 stdout.txt 是 0 字节，可同一轮已经落盘了真实结论——结果表只因“stdout 为空”被复核打回（条目里有 FAIL）、
#      带这一轮令牌的 NOT_VERIFIED verdict：兜底摘要写回 stdout.txt（【收口兜底】开头），finalize_one 按真 FAIL 收、findings 留着；
#      轮次对不上的 verdict、什么都没有的：不写、不改判，照旧空输出拦截（ENV 重跑/BLOCKED）；只有 notes.md 的只留摘要不改判
#      （负向核对：finalize_one 里去掉 blank_stdout_rescue 改判那几行，pbrs 的状态回到 BLOCKED，红）
pbrs_out="$(python3 - "$H" "$PWD" <<'PYBR'
import io, os, sys, time, json
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
BLANK_RESCUE_MARK = "【收口兜底】原 stdout 为空，已保留本轮已落盘结论/笔记"
root = sys.argv[2]; fd = os.path.join(root, "_tmp", "factory"); os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
tok = "r0-pbrs"
def mk(job, files):
    out = os.path.join(fd, job, "out-zcode"); os.makedirs(out, exist_ok=True)
    for n, t in files.items():
        p = os.path.join(out, n); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "w").write(t)
    open(os.path.join(out, "round"), "w").write(tok + "\n"); open(os.path.join(out, "rc"), "w").write("0\n"); open(os.path.join(out, "stdout.txt"), "w").write("")
    open(os.path.join(fd, job, "round"), "w").write(tok + "\n")
    return job, {"pid": 0, "engine": "zcode", "role": "审查", "started": time.time() - 1, "round": tok, "log_offset": 0}
form_bad = json.dumps({"v": 1, "job": "pbrs-审查", "step": "review", "round": tok, "status": "BLOCKED", "source": "form", "valid": False,
    "items": [{"id": "A1", "status": "FAIL"}], "findings": [{"id": "F1", "severity": "中", "what": "空输入崩了"}], "why": "下单走不通",
    "errors": ["工人 stdout 为空，未产生有效本轮交付：/x/stdout.txt"]}, ensure_ascii=False)
jobs = [mk("pbrs-审查", {"result.json": form_bad}),
        mk("pbrs2-审查", {"verdict": "NOT_VERIFIED\n轮次：" + tok + "\n体检：0\n没过：下单走不通\n"}),
        mk("pbrs3-审查", {"verdict": "NOT_VERIFIED\n轮次：r0-别的轮\n"}),
        mk("pbrs4-审查", {"result.json": json.dumps({"v": 1, "job": "pbrs4-审查", "step": "review", "round": tok, "status": "BLOCKED", "source": "none", "valid": False})}),
        mk("pbrs5-审查", {"notes.md": "做到一半：A1 还没验\n"})]
res = {}
for job, info in jobs:
    st = {"inflight": {job: dict(info)}, "events": []}
    real, sys.stdout = sys.stdout, io.StringIO()   # 泵自己的“收：…”打印不进命令替换
    try:
        pump.finalize_one(root, st, job, {}, step_mode=True)
    except pump.Wake:
        pass
    sys.stdout = real
    x = ((st.get("checks") or {}).get(job[:-3]) or {}).get("steps", {}).get("审查") or {}
    sp = os.path.join(fd, job, "out-zcode", "stdout.txt")
    body = open(sp).read()
    res[job] = [x.get("status", ""), len(x.get("findings") or []), BLANK_RESCUE_MARK in body, (st.get("verdicts") or {}).get(job[:-3], {}).get("审查", "")]
print(json.dumps(res, ensure_ascii=False, sort_keys=True))
PYBR
)"; a=$?
pbrs_want='{"pbrs-审查": ["FAIL", 1, true, "NO"], "pbrs2-审查": ["FAIL", 0, true, "NO"], "pbrs3-审查": ["", 0, false, ""], "pbrs4-审查": ["", 0, false, ""], "pbrs5-审查": ["", 0, true, ""]}'   # 后三件是没出结论的 ENV 重跑路：检查表上还没落状态，绝不能是 FAIL
[ "$pbrs_out" = "$pbrs_want" ]; b=$?
rm -rf _tmp/factory/pbrs* .factory/queue/pbrs* .factory/pump; [ "$a$b" = 00 ] || echo "--新25 a=$a b=$b"$'\n'"got=$pbrs_out"$'\n'"want=$pbrs_want--"
ok "新25/新114 空 stdout 不吞结论：同轮结果表有 FAIL 条目、带本轮令牌的 NOT_VERIFIED，兜底摘要写回 stdout 并按真 FAIL 收、findings 留着；轮次不对/什么都没有的照旧拦，只有 notes 的只留摘要 $a$b" $(( a | b ))

# 收口即落盘（2026-12-30 线上：pump_round 收完交卷、起了 CI 没存盘就进 dispatch，队列堆积被调度室 120s 单步时限掐掉，收口的这一轮白收、下一轮接着丢）：
#      finalize_finished 末尾、launch_ci 各分支本来就各自落盘；dispatch() 前那次 save_state 多保的是它之后、试放之前那几步（conclude、
#      prune_suspended 清旧挂起/清 stop、forget_events 清叫醒去重等不自行落盘的改动），并留一份进 dispatch 前的完整快照。
#      用例里 finalize_finished/launch_ci 换成不落盘的替身（模拟那几步改完 state 还没写盘），dispatch() 在这里抛“一步超时”模拟被掐：
#      盘上要有收掉的作者活（收出 inflight、记了交活）、新起的 -ci 登记、清掉的旧挂起，在跑的别的活不丢
#      （负向核对：pump_round 里去掉 dispatch 前那次 save_state，盘上作者活还在 inflight、没记交活、-ci 活没有、旧挂起还在，红）
pcfs_out="$(python3 - "$H" "$T" <<'PYCFS'
import io, json, os, shutil, sys, tempfile, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
root = tempfile.mkdtemp(dir=os.path.abspath(sys.argv[2]))
st = {"inflight": {"pcfs": {"pid": 0, "engine": "zcode", "role": "作者", "started": time.time() - 1, "log_offset": 0},
                   "pcfs-审查": {"pid": 0, "engine": "devin", "role": "审查", "started": time.time() - 1, "log_offset": 0}},
       "suspended": {"pcfs-早没了": {"reason": "旧挂起", "hash": "x", "files": "y"}},
       "events": [], "env_retries": {}, "verdicts": {}, "rounds": {}}
pump.save_state(root, st)
def finalized(root_, st_, children, step_mode):   # 替身：模拟 finalize_finished 之后的收口步骤只改 state、不自行落盘（真 finalize_finished 末尾自己会存）
    st_["inflight"].pop("pcfs", None)
    st_.setdefault("author_done", {})["pcfs"] = time.time()
    return ""
def launch_ci(root_, st_, step_mode=False):   # 替身：模拟登记 -ci 活只改 state（真 launch_ci 各分支自己会存）
    st_["inflight"]["pcfs-ci"] = {"pid": 0, "engine": "", "role": "CI", "ci": True, "thing": "pcfs", "started": time.time(), "log_offset": 0, "brief_hash": ""}
def killed(*a, **k):   # dispatch() 被调度室的单步时限掐掉
    raise RuntimeError("一步超时")
keep = {n: getattr(pump, n) for n in ("finalize_finished", "launch_ci", "dispatch")}
killed.children = keep["dispatch"].children   # 真的 dispatch 带着这份在跑子进程表，pump_round 开头就取它
pump.finalize_finished, pump.launch_ci, pump.dispatch = finalized, launch_ci, killed
try:
    real, sys.stdout = sys.stdout, io.StringIO()
    try:
        pump.pump_round(root, st, step_mode=True)
        raised = ""
    except RuntimeError as e:
        raised = str(e)
    finally:
        sys.stdout = real
finally:
    for n, f in keep.items():
        setattr(pump, n, f)
disk = json.load(open(pump.state_path(root)))
print(json.dumps({"raised": raised, "pcfs_inflight": "pcfs" in (disk.get("inflight") or {}), "author_done": bool((disk.get("author_done") or {}).get("pcfs")),
                  "ci_on_disk": bool(((disk.get("inflight") or {}).get("pcfs-ci") or {}).get("ci")), "judge_kept": "pcfs-审查" in (disk.get("inflight") or {}),
                  "stale_suspended_gone": "pcfs-早没了" not in (disk.get("suspended") or {})}, sort_keys=False, ensure_ascii=False))
shutil.rmtree(root, ignore_errors=True)
PYCFS
)"; a=$?
pcfs_want='{"raised": "一步超时", "pcfs_inflight": false, "author_done": true, "ci_on_disk": true, "judge_kept": true, "stale_suspended_gone": true}'
[ "$pcfs_out" = "$pcfs_want" ]; b=$?
[ "$a$b" = 00 ] || echo "--收口即落盘 a=$a b=$b"$'\n'"got=$pcfs_out"$'\n'"want=$pcfs_want--"
ok "收口即落盘：dispatch() 被单步时限掐掉，finalize_finished 之后、试放之前那几步的改动（含收掉的作者活、新起的 -ci、清掉的旧挂起）已完整写进 state.json，在跑的别的活不丢 $a$b" $(( a | b ))

# 同轮账号并发满短路（2026-12-30 线上：十几件审验挤同一家并发已满的工人，每件都起一遍 placing 子进程，单步超 120 秒被掐、排在后面的作者活饿死）：
#      dispatch() 这一轮里第一家试出「账号并发满了」的工人记下来（round_capfull），同轮后面别件同家的不再试放、照那句说；
#      不同家的照试；只是核不够/内存不够的（按件算，换件可能放得下）不记、不短路；起成了别的工人不清旧工人的记录（账号并发各家各算）；
#      没点名工人的审验走 prefer 备选时同样短路。短路的那些留队原因只说并发满那句，不带上第一件的核数；
#      任务书写了「场所：」收窄候选的那件（cf14）账号并发满不记进 round_capfull，同轮后面同家没点名的活（cf15）照常试放、能派到别处就派
#      （负向核对：dispatch 调 dispatch_one 不带 round_capfull，13 件试放 15 次、devin 一家 7 次，红；缓存不看收窄，
#                    cf15 被短路、devx 只试放 1 次且没派出，红）
cap_out="$(python3 - "$H" "$T" <<'PYCAP'
import io, json, os, shutil, sys, tempfile, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
root = tempfile.mkdtemp(dir=os.path.abspath(sys.argv[2]))
names = {}
def brief(name, role, eng, text):
    d = os.path.join(root, ".factory", "queue", name); os.makedirs(d, exist_ok=True)
    b = os.path.join(d, "brief.md"); open(b, "w").write(text)
    return {"name": name, "role": role, "engine": eng, "engine_named": eng, "engine_reason": "并发满" if eng else "", "type": "主活",
            "prio": 5, "mtime": len(names), "brief": b, "text": text, "deps": [], "errors": []}
names["cf01"] = brief("cf01", "审查", "devin", "角色：审查\n引擎：devin 并发满\n# 任务\n自检\n")
for n in ("cf02", "cf03", "cf04", "cf05"):
    names[n] = brief(n, "审查", "devin", "角色：审查\n引擎：devin 并发满\n# 任务\n自检\n")
names["cf06"] = brief("cf06", "审查", "zcode", "角色：审查\n引擎：zcode 并发满\n# 任务\n自检\n")
names["cf07"] = brief("cf07", "审查", "zcode", "角色：审查\n引擎：zcode 并发满\n# 任务\n自检\n")
names["cf08"] = brief("cf08", "审查", "pi", "角色：审查\n引擎：pi 核不够\n# 任务\n自检\n")
names["cf09"] = brief("cf09", "审查", "pi", "角色：审查\n引擎：pi 核不够\n# 任务\n自检\n")
names["cf10"] = brief("cf10", "审查", "ok", "角色：审查\n引擎：ok 有空\n# 任务\n自检\n")
names["cf11"] = brief("cf11", "审查", "devin", "角色：审查\n引擎：devin 并发满\n# 任务\n自检\n")
names["cf12"] = brief("cf12", "审查", "", "角色：审查\n# 任务\n自检\n")
names["cf13"] = brief("cf13", "审查", "codex", "角色：审查\n引擎：codex 并发满\n# 任务\n自检\n")
names["cf14"] = brief("cf14", "审查", "devx", "角色：审查\n引擎：devx 并发满\n场所：fh\n# 任务\n自检\n")
names["cf14"]["place"] = "fh"   # 任务书「场所：fh」：试放只看 fh，这处满不等于 devx 在别处也满
names["cf15"] = brief("cf15", "审查", "devx", "角色：审查\n引擎：devx 并发满\n# 任务\n自检\n")
CAP = "{} 账号并发满了（1 件）"   # 照 placing.py 第 6 步的原话
CORE = "空出核不够（要 2.0，扣后 1.0：容量 4.0 − 此刻在用 3.0、登记预留 0.0（无），按大者扣）"
calls = {"placement_check": 0, "place": {}}
def ev(name, reasons):
    return {"name": name, "type": "remote", "conn": name, "hard": not any(r.startswith("没") for r in reasons), "ok": not reasons, "reasons": list(reasons)}
def fake_place(root_, job_, eng_, role_, brief_, **kw):   # 照 placing.place 的返回形状：没选中时 selected 是 None、evaluations 逐处带 reasons
    calls["place"][eng_] = calls["place"].get(eng_, 0) + 1
    only = kw.get("only", "")
    if eng_ == "ok":
        return {"selected": {"name": "fh", "type": "remote", "conn": "fh"}, "requirements": {"cpu": 0.5, "mem": 1}, "evaluations": [ev("fh", [])]}
    if eng_ == "devx":   # 点名的 fh 满员；不点名时还能放到借来的 y（account_cap=no，不出并发满这句）
        if only == "fh":
            return {"selected": None, "requirements": {}, "evaluations": [ev("fh", [CAP.format("devx")])]}
        return {"selected": {"name": "y", "type": "remote", "conn": "y"}, "requirements": {"cpu": 0.5, "mem": 1}, "evaluations": [ev("fh", [CAP.format("devx")]), ev("y", [])]}
    why = [CORE] if eng_ == "pi" else ([CAP.format(eng_)] if eng_ != "devin" else [CAP.format(eng_), CORE])   # devin 那处并发满之外还写了一句核不够：各处都带并发满才算全局满
    return {"selected": None, "requirements": {}, "evaluations": [ev("fh", why)]}
real_pc = pump.placement_check
def counting_pc(*a, **k):
    calls["placement_check"] += 1
    return real_pc(*a, **k)
cands = ["codex", "devin"]
keep = {n: getattr(pump, n) for n in ("scan_queue", "choose_engine", "quota_held", "avoided_engine", "author_names", "fault_exclusions", "launch",
                                      "prune_ready", "landed_jobs", "prune_suspended", "active_project_leases", "inflight_reservations",
                                      "placement_check", "startmod", "placing", "quota", "flow")}
keep.update({n: getattr(pump.startmod, n) for n in ("gate_job",)})
keep.update({n: getattr(pump.placing, n) for n in ("place",)})
keep.update({n: getattr(pump.quota, n) for n in ("pinned_wait", "release_free_solo", "cross_family_mode", "free_failed_families", "list_engines", "select_engine")})
keep["flow.enabled"] = pump.flow.enabled
pump.scan_queue = lambda r: dict(names)
pump.choose_engine = lambda r, j, s, st_: "zcode" if j == "cf12" else s["engine"]   # 没点名的这件挑了 zcode；别的照任务书点名的
pump.quota_held = lambda *a: 0
pump.avoided_engine = lambda *a: False
pump.author_names = lambda *a: []
pump.fault_exclusions = lambda *a: set()
pump.launch = lambda *a, **k: True
pump.prune_ready = lambda r: []
pump.landed_jobs = lambda r: set()
pump.prune_suspended = lambda *a: False
pump.active_project_leases = lambda r: []
pump.inflight_reservations = lambda *a: []
pump.placement_check = counting_pc
pump.startmod.gate_job = lambda *a, **k: (True, "", "")
pump.placing.place = fake_place
pump.quota.pinned_wait = lambda *a, **k: ("", 0)
pump.quota.release_free_solo = lambda *a: None
pump.quota.cross_family_mode = lambda r: "prefer"
pump.quota.free_failed_families = lambda *a: []
pump.quota.list_engines = lambda: ["zcode", "devin", "codex"]
pump.quota.select_engine = lambda *a, **k: {"engine": cands.pop(0) if cands else ""}
pump.flow.enabled = lambda: False
try:
    real, sys.stdout = sys.stdout, io.StringIO()
    launched, blockers, waiting, stop = pump.dispatch(root, {"inflight": {}, "events": [], "suspended": {}}, step_mode=True)
    sys.stdout = real
finally:
    for n, f in keep.items():
        mod, attr = (pump, n) if not "." in n else ({"startmod": pump.startmod, "placing": pump.placing, "quota": pump.quota, "flow": pump.flow}[n.split(".")[0]], n.split(".")[1])
        setattr(mod, attr, f)
print(json.dumps({"launched": launched, "pc_calls": calls["placement_check"], "place_calls": dict(sorted(calls["place"].items())),
                  "perm": sum(1 for w in waiting if w["permanent"]), "why": {w["job"]: w["why"] for w in waiting}}, ensure_ascii=False, sort_keys=True))
shutil.rmtree(root, ignore_errors=True)
PYCAP
)"; a=$?
cap_want='{"launched": ["cf10", "cf15"], "pc_calls": 8, "perm": 0, "place_calls": {"codex": 1, "devin": 1, "devx": 2, "ok": 1, "pi": 2, "zcode": 1}, "why": {"cf01": "放不下：fh:devin 账号并发满了（1 件）；空出核不够（要 2.0，扣后 1.0：容量 4.0 − 此刻在用 3.0、登记预留 0.0（无），按大者扣）", "cf02": "放不下：devin 账号并发满了（1 件）", "cf03": "放不下：devin 账号并发满了（1 件）", "cf04": "放不下：devin 账号并发满了（1 件）", "cf05": "放不下：devin 账号并发满了（1 件）", "cf06": "放不下：fh:zcode 账号并发满了（1 件）", "cf07": "放不下：zcode 账号并发满了（1 件）", "cf08": "放不下：fh:空出核不够（要 2.0，扣后 1.0：容量 4.0 − 此刻在用 3.0、登记预留 0.0（无），按大者扣）", "cf09": "放不下：fh:空出核不够（要 2.0，扣后 1.0：容量 4.0 − 此刻在用 3.0、登记预留 0.0（无），按大者扣）", "cf11": "放不下：devin 账号并发满了（1 件）", "cf12": "放不下：zcode 账号并发满了（1 件）", "cf13": "放不下：codex 账号并发满了（1 件）", "cf14": "放不下：fh:devx 账号并发满了（1 件）"}}'
[ "$cap_out" = "$cap_want" ]; b=$?
[ "$a$b" = 00 ] || echo "--同轮并发满短路 a=$a b=$b"$'\n'"got=$cap_out"$'\n'"want=$cap_want--"
ok "同轮账号并发满短路：同一轮 6 件挤同一家满员工人只试放 1 次，不同家照试、只是核不够的不短路、起成别家不清旧记录、prefer 备选里也短路；点名的件满不记缓存、没点名的同家活照试并派到别处；短路的留队原因只说并发满 $a$b" $(( a | b ))
