echo "== 泵（持续派活：矩阵每格一条；全在本机假工人，不连真机器）"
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
  *) sleep 0.2 ;;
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
start_pump() { FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
stop_pump() { kill "$PUMPPID" 2>/dev/null || :; wait "$PUMPPID" 2>/dev/null || :; }
killgrp() { local i; [ -n "$1" ] && [ "$1" != "$$" ] && kill -- -"$1" 2>/dev/null || return 0; for i in $(seq 100); do kill -0 -- -"$1" 2>/dev/null || return 0; sleep 0.1; done; }   # 等整组真退了才往下走：它的 git 还占着 index.lock，下一条一提交就撞上（苹果 CI 上撞到过）   # 泵派的活各自一个进程组；绝不打到自检自己（占用账里伪造的占用写过自检的进程号）
waitfor() { local i; for i in $(seq 1 $(( ${2:-240} * 5 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }   # 第二个参数：最多等几个半秒（里面改成每 0.1 秒看一次，总时长不变、平均少等 0.2 秒）
pump_settled() { python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("settled",0))' 2>/dev/null || echo 0; }
pump_pid() { python3 -c 'import json,sys; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get(sys.argv[1],{}).get("pid",""))' "$1" 2>/dev/null; }
wait_pump_settled() { local base="${1:-$(pump_settled)}"; waitfor '[ "$(pump_settled)" -gt '"$base"' ]'; }
setup_cap_host() {
  printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"
  cat > "$CF/ext/remote.sh" <<'E'
case "$job" in
  *cap1-short*) sleep "${CAP_SHORT_S:-8}" ;;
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
grep -q '^叫醒：队列派不动' "$T/pump.out" && grep -q '容量 4.0' "$T/pump.out" && grep -q '扣后 0.4' "$T/pump.out" && ! grep -q '^派：pbusy' "$T/pump.out" && [ -f .factory/queue/pbusy/brief.md ]; b=$?
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" PYTHONPATH="$H/scripts" python3 -c 'import placing,sys; r=placing.place(sys.argv[1],"pbusy","zcode","作者",sys.argv[2],register=False,engine_present=True,fresh=True); ev=[x for x in r["evaluations"] if x["type"]=="local"]; sys.exit(0 if not r.get("selected") and ev and not ev[0]["ok"] else 1)' "$PWD" .factory/queue/pbusy/brief.md; c=$?
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·本机容量只看钉的数：钉成忙机器（4 核只剩 0.4 核）0.5 核的活不派、到时限叫醒派不动，fac run 现探那条路也认" $?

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
start_cap_pump 4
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
#      泵同一时刻最多起 2 个 fac run；第 3 件等前两件之一空出位才起；第 1 件 8 秒后先空出位；长跑 150 秒不算环境失败
setup_cap_host
cap_procs() { ps -eo pgid,args= 2>/dev/null | awk -v root="$caproot/_tmp/wt-cap" 'index($0,"/scripts" "/fac run") && index($0,root) { if (!($1 in seen)) { seen[$1]=1; cnt++ } } END { print cnt+0 }'; }
caproot="$PWD"; waitfor '[ "$(cap_procs)" = 0 ]' 30   # 上一条用例的 fac run 真退干净再量峰值，别把残留进程算进并发
: > "$T/capcount"; t0cap=$(date +%s)
qjob cap1-short 调研 zcode 2 "优先：9"; qjob cap2-long 调研 zcode 2 "优先：8"
start_cap_pump 4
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
[ $a = 0 ] && [ "$occupiedcap" = 0 ] && [ "$maxcap" -le 2 ] && [ $ordercap = 0 ] && [ $endedcap = 0 ] && [ $noenvcap = 0 ] && [ $((t1cap-t0cap)) -ge 140 ]; r=$?; [ $r = 0 ] || { echo "--35c a=$a occupied=$occupiedcap maxcap=$maxcap order=$ordercap end=$endedcap noenv=$noenvcap dt=$((t1cap-t0cap))--"; tail -20 "$T/pump.out"; }
ok "泵·容量只够 2 件入队 3 件（优先 9/8 先占满 2 位）：最多起 2 个，第 3 件等第 1 件空出位，150 秒长跑不算环境失败（峰值 ${maxcap}）" $r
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

# 42y. NOT_VERIFIED：叫醒带原结论和 verdict 里没过的是哪一条；不写 verdict 才说没写出能认的结论；轮次不对不算数
mkacc() { mk "$1" "$1"; printf '{"t":"x","job":"%s","engine":"zcode","role":"作者","br":"factory-%s","ver":"x"}
' "$1" "$1" >> _tmp/factory/tally.jsonl; qjob "$1-验收" 验收 zcode 0.5 "需要：无界面"; }
mkacc pnv
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：要返工' "$T/pump.out" && grep -q '验收 没过（' "$T/pump.out" && grep -q '下单走不通' "$T/pump.out" && grep -q '下单走不通' _tmp/factory/pnv/rework-1.md && [ "$(cut -f6 _tmp/factory/pnv-验收/accept.tsv)" = NOT_VERIFIED ] && ! grep -q '没写出能认的结论' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵派验收 NOT_VERIFIED：合并结论要返工，草稿写原结论和没过的一条" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pnv-验收 _tmp/wt-pnv; git branch -qD factory/pnv 2>/dev/null || :
mkacc pnovd
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：要决定' "$T/pump.out" && grep -q '没写出能认的结论' "$T/pump.out" && grep -q '自动重跑第 2 次' "$T/pump.out" && [ "$(grep -c '^派：pnovd-验收' "$T/pump.out")" = 3 ] && [ "$(cut -f6 _tmp/factory/pnovd-验收/accept.tsv)" = INCONCLUSIVE ]; b=$?
python3 -c 'import json,sys; sys.exit(0 if json.load(open(".factory/pump/state.json")).get("rounds",{}).get("pnovd",0)==0 else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵派验收没写 verdict：没结论自动重跑 2 次不算一轮，3 次都判不了才叫人" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pnovd-验收 _tmp/wt-pnovd; git branch -qD factory/pnovd 2>/dev/null || :
mkacc wronground
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：要决定' "$T/pump.out" && grep -q '没写出能认的结论' "$T/pump.out" && grep -q '自动重跑第 2 次' "$T/pump.out" && [ "$(cut -f6 _tmp/factory/wronground-验收/accept.tsv)" = INCONCLUSIVE ]; b=$?
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if d.get("verdicts",{}).get("wronground",{}).get("验收")!="YES" and d.get("rounds",{}).get("wronground",0)==0 else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵派验收 verdict 轮次不对：不算数不记 YES、不算一轮，没结论自动重跑" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/wronground-验收 _tmp/wt-wronground; git branch -qD factory/wronground 2>/dev/null || :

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

# 43. 没写结论/判不了：偶发的，自动重跑 2 次不叫醒、不算一轮；3 次都判不了才叫人
qjob pinc 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：要决定' "$T/pump.out" && grep -q '自动重跑第 2 次' "$T/pump.out" && [ "$(grep -c '^派：pinc' "$T/pump.out")" = 3 ]; b=$?
python3 -c 'import json; sys=__import__("sys"); sys.exit(0 if json.load(open(".factory/pump/state.json")).get("rounds",{}).get("pinc",0)==0 else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; r=$?; [ $r = 0 ] || { echo "--43 a=$a b=$b c=$c--"; cat "$T/pump.out"; python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("checks"))' 2>/dev/null; }
ok "泵·没写结论自动重跑 2 次不算一轮，3 次才叫人" $r
rm -rf .factory/queue .factory/pump

# 43b. 报告第一行写着别的轮的轮次（这一轮发的是 r1-*），末尾“结论：YES”：泵走 round_result/结果表读结论，记没结论自动重跑，
#      不记 YES、不进待合并；3 次都这样才叫人
#      （负向核对：read_outcome 退回自己解析 stdout.txt，读到 YES，进待合并，红）
qjob pround-审查 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?; stop_pump
grep -q '^叫醒：要决定' "$T/pump.out" && grep -q '自动重跑第 2 次' "$T/pump.out" && [ "$(grep -c '^派：pround-审查' "$T/pump.out")" = 3 ] && [ ! -s .factory/queue/ready.tsv ]; b=$?
python3 -c 'import json,sys; v=json.load(open(".factory/pump/state.json")).get("verdicts",{}).get("pround",{}); sys.exit(0 if v.get("审查")!="YES" else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·报告写着别的轮的轮次：这一轮记没结论自动重跑，不记 YES" $?
rm -rf .factory/queue .factory/pump

# 44. 队列信号去抖：连续改写不空转（loops 有界；去掉去抖会涨几个数量级）
qjob pdeb 作者 zcode 99 ""
start_pump
wait_pump_settled 0; w0=$?
l0=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("loops",0))')
for i in $(seq 1 20); do touch .factory/queue/pdeb/brief.md; sleep 0.05; done
base=$(pump_settled); wait_pump_settled "$base"; w1=$?
l1=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("loops",0))')
stop_pump
[ $w0 = 0 ] && [ $w1 = 0 ] && [ $((l1-l0)) -lt 30 ]; ok "泵·队列信号去抖不空转" $?
rm -rf .factory/queue .factory/pump

# 44b. 自己常驻的泵（不带 --step，兜底 60 秒）：有活在等额度、又没东西可派时打一行在等什么（哪件、为什么、几点），原因不变不重复；
#     不算叫醒、不退出；重置到点就派（不等满兜底），派完照常收尾退出
#     （负向核对：pump 不睡到重置点，pwaitq 要等满 60 秒兜底才派，“重置后 10 秒内”红；say_waiting 每轮都打，“只打一次”红）
rm -rf .factory/queue .factory/pump _tmp/factory/pwaitq _tmp/wt-pwaitq; mkdir -p .factory/queue/pwaitq "$HOME/.config/factory/quota"
printf '角色：调研\n引擎：zcode 只有那家能做\n资源：cpu=0.5 mem=1\n\n# 任务\n' > .factory/queue/pwaitq/brief.md
pres="$(python3 - "$HOME/.config/factory/quota/zcode.json" <<'PYQW'
import datetime, json, sys, time
reset = int(time.time()) + 10
iso = datetime.datetime.fromtimestamp(reset, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
open(sys.argv[1], "w").write(json.dumps({"plan": "p", "windows": [{"name": "5小时", "used_pct": 95.0, "resets_at": iso}]}))
print(reset)
PYQW
)"
FAC_PUMP_POLL=60 bash "$F" pump > "$T/pumpw.out" 2>&1 & PUMPPID=$!
waitfor 'grep -q "^在等：pwaitq 等额度恢复" "$T/pumpw.out"' 60; a=$?
sleep 2   # 兜底里多待两秒：原因没变不该再打，也不该退出
grep -q '等 zcode 的额度恢复' "$T/pumpw.out" && grep -q '重置' "$T/pumpw.out" && [ "$(grep -c '^在等：' "$T/pumpw.out")" = 1 ]; b=$?
kill -0 "$PUMPPID" 2>/dev/null && [ ! -e _tmp/factory/pwaitq/out-zcode/rc ] && ! grep -q '^叫醒：' "$T/pumpw.out"; c=$?
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 200; d=$?; te=$(date +%s); stop_pump
[ $(( te - pres )) -le 10 ]; e=$?
grep -q '派：pwaitq（zcode，调研）' "$T/pumpw.out" && [ -f _tmp/factory/pwaitq/out-zcode/rc ] && grep -q '^叫醒：' "$T/pumpw.out"; f=$?
rm -rf .factory/queue .factory/pump _tmp/factory/pwaitq _tmp/wt-pwaitq "$HOME/.config/factory/quota/zcode.json"
[ "$a$b$c$d$e$f" = 000000 ]; r=$?; [ $r = 0 ] || { echo "--44b 在等=$a 一行=$b 没退=$c 收尾=$d 秒数=$(( te - pres ))（重置 ${pres}） 派出=$f--"; cat "$T/pumpw.out" | head -30; }
ok "泵自己常驻·等额度：打一行在等哪件、为什么、几点重置，原因不变不重复、不算叫醒不退出；重置到点就派（不等满 60 秒兜底），派完照常收尾退出 $a$b$c$d$e$f" $r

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

# 46. CI 那道真走一遍（不联网：假 gh + 本地假远端裸仓库）：绿、红了先重跑那一片再绿、一直红、排队被取消重跑后绿、
#      3 分钟（用例调短）没看到跑记 CI 没触发不干等、没有 CI 跳过；临时检查分支用项目 .factory/config 的 FAC_CI_PREFIX（这里是 ci/），跑完删掉
#      （负向核对：ci_main 读完就 break 不写结果表，绿那条没 PASS，红；前缀写死 fac-check/，gh 里看到的不是 ci/，红；
#        没触发还干等到最长等待，红；没 CI 不跳过，红；
#        CI 红后重跑变绿：去掉红了先 rerun 那一段或重跑后不接着收，ci2 不是 PASS、rerun 次数不是 1，c/d 红；
#        CI 一直红：一直红还反复重跑或把红判成 PASS，ci3 不是 FAIL、rerun 次数不是 1，e/f 红）
legacy_start_ready --engines "$FAC_ENGINES"   # 45 把 _tmp/factory 删了：补回合规开工夹具，后面作者才过得了开工闸
ciroot="$T/cir"; cigh="$T/cigh"; mkdir -p "$cigh" "$T/cig.git"
git init -q --bare "$T/cig.git"; git clone -q "$T/cig.git" "$ciroot" 2>/dev/null
mkdir -p "$ciroot/.factory" "$ciroot/.github/workflows"
printf 'FAC_FORGE=github\nFAC_UI=no\nFAC_CI_PREFIX=ci/\n' > "$ciroot/.factory/config"
printf 'name: check\non:\n  push:\n    branches: [main, "ci/**"]\njobs:\n  check:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n' > "$ciroot/.github/workflows/check.yml"
printf 'x\n' > "$ciroot/a"; printf '_tmp/\n' > "$ciroot/.gitignore"
git -C "$ciroot" add -A; git -C "$ciroot" commit -qm init; git -C "$ciroot" push -q origin HEAD:main; git -C "$ciroot" fetch -q
git -C "$ciroot" worktree add -q -b factory/cij "$ciroot/_tmp/wt-cij" origin/main
printf 'y\n' >> "$ciroot/_tmp/wt-cij/a"; git -C "$ciroot/_tmp/wt-cij" add -A; git -C "$ciroot/_tmp/wt-cij" commit -qm work
cat > "$cigh/gh" <<'E'
#!/usr/bin/env bash
d="$FAKE_CI_DIR"; args="$*"
echo "$args" >> "$d/gh.log"
case "$args" in
  "run list --branch "*) n=0; [ -f "$d/list.n" ] && n=$(cat "$d/list.n"); n=$((n+1)); echo $n > "$d/list.n"
    line="$(sed -n "${n}p" "$d/list.txt")"; [ -n "$line" ] || line="$(tail -1 "$d/list.txt")"; echo "$line" ;;
  "run view "*"--json jobs"*) line="$(sed -n '1p' "$d/jobs.txt")"; echo "$line" ;;
  "run view "*"--log-failed") echo "##[error] assertion failed" ;;
  "run rerun "*) echo rerun >> "$d/rerun.log"; echo ok ;;
  "workflow run "*) echo ok ;;
  *) echo 0 ;;
esac
E
chmod +x "$cigh/gh"
cirun() { rm -f "$cigh/list.n" "$cigh/rerun.log" "$ciroot/_tmp/factory/${1:-cij}-ci/ci.json"; PATH="$cigh:$PATH" FAKE_CI_DIR="$cigh" FAC_CI_POLL_S=0.05 FAC_CI_WAIT_S=2 FAC_CI_TRIGGER_S=0.2 python3 "$H/scripts/pump.py" --ci "$ciroot" "${1:-cij}" --root "$ciroot" > "$T/ci.out" 2>&1; }
cires() { python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["status"], r.get("why", ""), r.get("notes", ""))' "$ciroot/_tmp/factory/$1-ci/out-ci/result.json"; }
printf '101 completed success\n' > "$cigh/list.txt"; printf 'selfcheck success ran\n' > "$cigh/jobs.txt"
cirun cij; c1=$?; ci1="$(cires cij)"
case "$ci1" in PASS*) a=0;; (*) a=1;; esac
grep -q -- '--branch ci/cij-' "$cigh/gh.log" && [ -z "$(git --git-dir="$T/cig.git" branch --list 'ci/*')" ]; b=$?
printf '101 completed failure\n102 in_progress \n103 completed success\n' > "$cigh/list.txt"; printf 'selfcheck failure ran\n' > "$cigh/jobs.txt"
# 负向核对（CI 红后重跑变绿）：去掉 pump.py ci_main 的 st.get("reran") 重跑分支，ci2 不是 PASS、rerun 次数为 0，c/d 红
cirun cij; ci2="$(cires cij)"; case "$ci2" in PASS*) c=0;; (*) c=1;; esac
[ "$(grep -c '^rerun' "$cigh/rerun.log" 2>/dev/null)" = 1 ] && grep -q 'run rerun 101 --failed' "$cigh/gh.log"; d=$?
printf '101 completed failure\n' > "$cigh/list.txt"
# 负向核对（CI 一直红）：把重跑一次改成每次都重跑（去掉 if not st.get("reran") 判断），ci3 的 rerun 次数不是 1，f 红；判红为 PASS 则 e 红
cirun cij; ci3="$(cires cij)"; case "$ci3" in FAIL*) e=0;; (*) e=1;; esac
[ "$(grep -c '^rerun' "$cigh/rerun.log" 2>/dev/null)" = 1 ]; f=$?
printf '101 completed failure\n102 completed success\n' > "$cigh/list.txt"; printf 'check cancelled notrun\n' > "$cigh/jobs.txt"
cirun cij; ci4="$(cires cij)"; case "$ci4" in PASS*) g=0;; (*) g=1;; esac
[ "$(grep -c '^rerun' "$cigh/rerun.log" 2>/dev/null)" = 1 ]; h=$?
: > "$cigh/list.txt"
t0ci=$(date +%s); cirun cij; ci5="$(cires cij)"; t1ci=$(date +%s)
case "$ci5" in FAIL*) i=0;; (*) i=1;; esac
case "$ci5" in *CI\ 没触发*) j=0;; (*) j=1;; esac
[ $((t1ci-t0ci)) -lt 5 ]; k=$?
git -C "$ciroot" worktree add -q -b factory/cij2 "$ciroot/_tmp/wt-cij2" origin/main
git -C "$ciroot/_tmp/wt-cij2" rm -q .github/workflows/check.yml; git -C "$ciroot/_tmp/wt-cij2" commit -qm "没 CI"
cirun cij2; ci6="$(cires cij2)"; case "$ci6" in SKIP*) l=0;; (*) l=1;; esac
python3 - "$H" "$T" <<'PYCI'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
base = os.path.join(sys.argv[2], "ciauto"); os.makedirs(os.path.join(base, ".factory"), exist_ok=True); os.makedirs(base, exist_ok=True)
def w(cfg):
    open(os.path.join(base, ".factory", "config"), "w").write(cfg)
w("FAC_CHECK=true\n"); a = pump.auto_ci_why(base, base)
w("FAC_CHECK=true\nFAC_AUTO_CI=off\n"); b = pump.auto_ci_why(base, base)
w("FAC_UI=no\n"); c = pump.auto_ci_why(base, base)
assert a == (True, ""), a
assert b[0] is False and "FAC_AUTO_CI" in b[1], b
assert c[0] is False and "合并不用 CI" in c[1], c
print("auto ok")
PYCI
m=$?
[ "$ci1 $ci2 $ci3 $ci4 $ci5 $ci6" ] || m=1
[ "$c1$b$c$d$e$f$g$h$i$j$k$l$m" = 0000000000000 ]; r=$?
[ $r = 0 ] || { echo "--46 c=$c1$b$c$d$e$f$g$h$i$j$k$l$m ci1=$ci1 ci2=$ci2 ci3=$ci3 ci4=$ci4 ci5=$ci5 ci6=$ci6--"; cat "$T/ci.out" "$cigh/gh.log" "$cigh/rerun.log" 2>/dev/null; }
ok "CI 那道真走通：绿、红重跑后绿、一直红、排队被取消重跑后绿、3 分钟没触发记 CI 没触发不干等、没 CI 跳过；分支前缀用 FAC_CI_PREFIX 跑完删掉；FAC_AUTO_CI=off 不自动跑" $r
# 46b. 防 push + workflow_dispatch 双触发互相取消：push 已触发时不再调 workflow run；同提交返回 cancelled + success 多行时优先认非 cancelled；push 没触发时才补调 workflow run
: > "$cigh/gh.log"; printf 'FAC_FORGE=github\nFAC_UI=no\nFAC_CI_PREFIX=ci/\nFAC_CI_WORKFLOW=check.yml\n' > "$ciroot/.factory/config"
cat > "$cigh/gh" <<'E'
#!/usr/bin/env bash
d="$FAKE_CI_DIR"; args="$*"
echo "$args" >> "$d/gh.log"
case "$args" in
  "run list --branch "*) n=0; [ -f "$d/list.n" ] && n=$(cat "$d/list.n"); n=$((n+1)); echo $n > "$d/list.n"
    line="$(sed -n "${n}p" "$d/list.txt")"; [ -n "$line" ] || line="$(tail -1 "$d/list.txt")"
    [ "$line" = EMPTY ] && line=""
    [ -z "$line" ] || printf '%s\n' "$line" | tr '\t' '\n' ;;
  "run view "*"--json jobs"*) line="$(sed -n '1p' "$d/jobs.txt")"; echo "$line" ;;
  "run view "*"--log-failed") echo "##[error] assertion failed" ;;
  "run rerun "*) echo rerun >> "$d/rerun.log"; echo ok ;;
  "workflow run "*) echo ok ;;
  *) echo 0 ;;
esac
E
chmod +x "$cigh/gh"
printf '201 completed cancelled\t202 completed success\n' > "$cigh/list.txt"
cirun cij; ci7="$(cires cij)"
case "$ci7" in PASS*) c7a=0;; (*) c7a=1;; esac
! grep -q '^workflow run ' "$cigh/gh.log"; c7b=$?
: > "$cigh/gh.log"; printf 'EMPTY\n203 completed success\n' > "$cigh/list.txt"
cirun cij; ci7_2="$(cires cij)"
case "$ci7_2" in PASS*) c7c=0;; (*) c7c=1;; esac
grep -q '^workflow run check.yml --ref ci/cij-' "$cigh/gh.log"; c7d=$?
[ "$c7a$c7b$c7c$c7d" = 0000 ]; ok "CI 防双触发：push 已有运行不补 workflow_dispatch 并跳过 cancelled，push 没触发才补调 workflow_dispatch（${c7a}${c7b}${c7c}${c7d} ${ci7} / ${ci7_2}）" $?
# 46c. 新13/44：重跑 CI 前上一轮非空 result.json / ci.log / check.log 归档进 out-ci/old/（内容完整保留，当前 result.json 只反映第二轮）；
#      归档目标被文件占住（权限/形状异常）不崩溃，当前路径照常清理
ciout="$ciroot/_tmp/factory/cij-ci/out-ci"
rm -rf "$ciout"
printf '301 completed failure\n' > "$cigh/list.txt"; printf 'selfcheck failure ran\n' > "$cigh/jobs.txt"
: > "$cigh/rerun.log"
cirun cij; c8=$?; ci8="$(cires cij)"
case "$ci8" in FAIL*) c8a=0;; (*) c8a=1;; esac
printf '上轮本地检查日志\n' > "$ciout/check.log"
cp "$ciout/result.json" "$T/ci-round1-result.json"; cp "$ciout/ci.log" "$T/ci-round1-ci.log"; cp "$ciout/check.log" "$T/ci-round1-check.log"
printf '301 completed success\n' > "$cigh/list.txt"; printf 'selfcheck success ran\n' > "$cigh/jobs.txt"
cirun cij; c9=$?; ci9="$(cires cij)"
case "$ci9" in PASS*) c9a=0;; (*) c9a=1;; esac
old="$ciout/old"
oldres="$(ls "$old" 2>/dev/null | grep -- '-result.json$' | head -1)"
oldci="$(ls "$old" 2>/dev/null | grep -- '-ci.log$' | head -1)"
oldchk="$(ls "$old" 2>/dev/null | grep -- '-check.log$' | head -1)"
[ -n "$oldres" ] && cmp -s "$old/$oldres" "$T/ci-round1-result.json" && [ -n "$oldci" ] && cmp -s "$old/$oldci" "$T/ci-round1-ci.log" && [ -n "$oldchk" ] && cmp -s "$old/$oldchk" "$T/ci-round1-check.log" && [ ! -e "$ciout/ci.log" ] && [ ! -e "$ciout/check.log" ] && grep -q '"status":"PASS"' "$ciout/result.json" && ! grep -q '"status":"FAIL"' "$ciout/result.json"; c10=$?
rm -rf "$ciout"; mkdir -p "$ciout"; printf '旧表\n' > "$ciout/result.json"; printf '旧日志\n' > "$ciout/ci.log"; printf '占住归档路径\n' > "$ciout/old"
cirun cij; c11=$?; ci10="$(cires cij)"
case "$ci10" in PASS*) c11a=0;; (*) c11a=1;; esac
[ -f "$ciout/old" ] && [ ! -e "$ciout/ci.log" ] && [ ! -e "$ciout/check.log" ]; c12=$?
[ "$c8$c8a$c9$c9a$c10$c11$c11a$c12" = 00000000 ]; r=$?
[ $r = 0 ] || { echo "--46c c8=$c8 c8a=$c8a c9=$c9 c9a=$c9a c10=$c10 c11=$c11 c11a=$c11a c12=$c12 ci8=$ci8 ci9=$ci9 ci10=$ci10--"; ls -la "$ciout" "$old" 2>/dev/null; }
ok "新13/44：重跑 CI 前上一轮非空 result.json/ci.log/check.log 归档进 out-ci/old/ 且内容完整，当前 result.json 只认第二轮；归档路径异常降级不崩、当前日志照常清理" $r
cd "$SP" || exit 2; rm -rf _tmp/wt-cij _tmp/wt-cij2; git -C "$ciroot" worktree remove --force "$ciroot/_tmp/wt-cij" 2>/dev/null; git -C "$ciroot" worktree remove --force "$ciroot/_tmp/wt-cij2" 2>/dev/null

# 48d. #171：--drop 取消 -验收 后其余检查通过：conclude 绝不写 ready.tsv/叫可以合了；
#      同名 -验收 重入队时清旧 drop 标记、恢复 DROPPED 步并保留新任务书，验收真 PASS 后才放行。
tab_out="$(python3 - "$H" "$T" <<'PYTAB' 2>&1
import json, os, sys, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
root = os.path.join(T, "tab171"); os.makedirs(root, exist_ok=True)
q = os.path.join(root, ".factory", "queue"); os.makedirs(q, exist_ok=True)
fd = os.path.join(root, "_tmp", "factory"); os.makedirs(fd, exist_ok=True)
thing = "drop171"
step_job = thing + "-验收"
for j in (thing + "-审查", step_job):
    os.makedirs(os.path.join(q, j), exist_ok=True)
    open(os.path.join(q, j, "brief.md"), "w", encoding="utf-8").write("角色：审查\n# 任务\n")
st = {"checks": {thing: {"author_job": thing, "steps": {
    "审查": {"job": thing + "-审查", "status": "PASS", "out": "/tmp/rev", "tries": 0},
    "验收": {"job": step_job, "status": "", "out": "/tmp/acc", "tries": 0},
}}, "rounds": {}}}
marker = os.path.join(fd, step_job, "dropped_by_user")
os.makedirs(os.path.dirname(marker), exist_ok=True)
open(marker, "w", encoding="utf-8").write("时间：2026-01-01T00:00:00Z\nepoch：1\n动作：drop\n")
pump.clear_dropped_job(root, st, step_job)
step = st["checks"][thing]["steps"].get("验收") or {}   # 步被整个删掉也算不对：按下面的断言报，不报 KeyError
assert step.get("status") == "DROPPED" and "job" not in step and step.get("dropped_job") == step_job, step
assert not os.path.exists(os.path.join(q, step_job)), "取消的排队验收应删队列"
try:
    pump.conclude(root, st, thing, True)
except pump.Wake as w:
    assert "已取消" in w.reason + w.action and w.reason != "可以合了", (w.reason, w.action)
else:
    raise AssertionError("DROP 结论应叫醒")
assert not os.path.exists(pump.ready_path(root)), "DROP 后绝不能写 ready.tsv"
assert st["checks"][thing].get("said") is True, st["checks"][thing]
ev = open(os.path.join(root, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
assert "已取消" in ev and "未放行" in ev and "可以合了" not in ev, ev
assert "/tmp/rev" in ev, ev   # 回执里写的证据目录是真的（审查那道的 out），不是写死的“没有证据目录”
# 同名重入队：新 brief 比旧标记晚；即便先再走 clear_dropped_job 也不能删掉它
time.sleep(0.02)
os.makedirs(os.path.join(q, step_job), exist_ok=True)
new_brief = os.path.join(q, step_job, "brief.md")
open(new_brief, "w", encoding="utf-8").write("角色：验收\n引擎：zcode 自检\n# 新验收\n")
pump.clear_dropped_job(root, st, step_job)
assert os.path.isfile(new_brief) and os.path.isfile(marker), "clear_dropped_job 不得删晚于旧标记的新任务书"
assert pump.requeue_cleared_dropped(root, st), "同 job 新任务书应触发清旧标记"
assert os.path.isfile(new_brief) and not os.path.exists(marker), "清旧标记不得删新任务书"
step = st["checks"][thing]["steps"]["验收"]
assert step.get("status") == "" and step.get("job") == step_job and "dropped_job" not in step, step
assert st["checks"][thing].get("said") is False, st["checks"][thing]
# 重入队后验收正常通过，才放行
step["status"] = "PASS"; step["out"] = "/tmp/acc2"
try:
    pump.conclude(root, st, thing, True)
except pump.Wake as w:
    assert w.reason == "可以合了", (w.reason, w.action)
else:
    raise AssertionError("验收 PASS 应叫可以合了")
assert os.path.isfile(pump.ready_path(root)) and "\t" + thing in open(pump.ready_path(root), encoding="utf-8").read(), "验收 PASS 后应写 ready.tsv"
# 显式入队口：_clear_requeued_drop 直接清旧标记并恢复，不删队列
thing2 = "add171"; j2 = thing2 + "-验收"
os.makedirs(os.path.join(q, j2), exist_ok=True)
open(os.path.join(q, j2, "brief.md"), "w", encoding="utf-8").write("角色：验收\n# 新\n")
m2 = os.path.join(fd, j2, "dropped_by_user"); os.makedirs(os.path.dirname(m2), exist_ok=True)
open(m2, "w", encoding="utf-8").write("动作：drop\n")
st["checks"][thing2] = {"author_job": thing2, "said": True, "steps": {"验收": {"status": "DROPPED", "why": "用户 --drop 取消", "dropped_job": j2}}}
assert pump._clear_requeued_drop(root, j2, st), "显式入队应清旧标记"
assert not os.path.exists(m2) and os.path.isfile(os.path.join(q, j2, "brief.md")), "显式入队清标记不得删 brief"
s2 = st["checks"][thing2]["steps"]["验收"]
assert s2.get("status") == "" and s2.get("job") == j2 and "dropped_job" not in s2 and st["checks"][thing2].get("said") is False, (s2, st["checks"][thing2])
# 改了界面（plan["ui"]）走查非 PASS 同样不放行；没改界面走查 SKIP 照常放行
def plan_of(ui, walk):
    return {"author_job": "w", "ui": ui, "steps": {
        "审查": {"job": "w-审查", "status": "PASS", "out": "/tmp/rev", "tries": 0},
        "验收": {"job": "w-验收", "status": "PASS", "out": "/tmp/acc", "tries": 0},
        "走查": walk, "CI": {"job": "w-CI", "status": "PASS", "tries": 0}}}
rp = pump.ready_path(root)
st["checks"]["walk171a"] = plan_of(True, {"status": "SKIP", "why": "", "tries": 0})
try:
    pump.conclude(root, st, "walk171a", True)
except pump.Wake as w:
    assert w.reason == "要决定" and "走查" in w.action, (w.reason, w.action)
else:
    raise AssertionError("改了界面但走查没过应叫醒主控")
assert "\twalk171a" not in open(rp, encoding="utf-8").read(), "走查非 PASS 绝不能写 ready.tsv"
st["checks"]["walk171b"] = plan_of(False, {"status": "SKIP", "why": "这一轮没改界面", "tries": 0})
try:
    pump.conclude(root, st, "walk171b", True)
except pump.Wake as w:
    assert w.reason == "可以合了", (w.reason, w.action)
else:
    raise AssertionError("没改界面、审查验收 CI 都过应叫可以合了")
# 没有可比的取消标记时不动队列里的任务书：开跑时任务书已出队，队列里这份只能是之后重新入队的
j5 = "nomk171-验收"
os.makedirs(os.path.join(q, j5), exist_ok=True)
b5 = os.path.join(q, j5, "brief.md")
open(b5, "w", encoding="utf-8").write("角色：验收\n# 新\n")
pump.clear_dropped_job(root, st, j5)
assert os.path.isfile(b5), "没有取消标记时不得删队列里的任务书"
# #165 检测函数：分支顶上是 WIP 抢救提交（哪怕它在派工基线之前就在：自动重派那轮的基线就是它）、或尾部畸形截断且无结论，算未交卷；正常提交不算
import subprocess, tempfile
def need(cond, msg):
    if not cond:
        raise AssertionError(msg)
g = tempfile.mkdtemp(dir=os.path.abspath(T))
def git(*a):
    return subprocess.run(["git", "-C", g, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a), capture_output=True, text=True)
git("init", "-q"); open(os.path.join(g, "a.txt"), "w").write("1"); git("add", "a.txt"); git("commit", "-qm", "基线")
base = git("rev-parse", "HEAD").stdout.strip()
open(os.path.join(g, "a.txt"), "w").write("2"); git("add", "a.txt"); git("commit", "-qm", "fac 在被掐断时替工人保存：pwip")
od = os.path.join(T, "out-wip165"); os.makedirs(od, exist_ok=True)
open(os.path.join(od, "stdout.txt"), "w", encoding="utf-8").write("报告\n")
w, why = pump.author_wip_incomplete(root, "pwip", g, od, base)
need(w is True and "WIP" in why, "派工后新出现的 WIP 抢救提交算未交卷：%s %s" % (w, why))
w, why = pump.author_wip_incomplete(root, "pwip", g, od, git("rev-parse", "HEAD").stdout.strip())
need(w is True and "WIP" in why, "分支顶上是 WIP 抢救提交就算没交卷，不管它在不在派工基线之前（自动重派那轮的基线就是它）：%s %s" % (w, why))
open(os.path.join(od, "stdout.txt"), "w", encoding="utf-8").write("做到一半\n</｜DSML｜\n")
w, why = pump.author_wip_incomplete(root, "ptail", "", od, "")
need(w is True and "DSML" in why, "尾部畸形截断且无结论算未交卷：%s %s" % (w, why))
open(os.path.join(od, "stdout.txt"), "w", encoding="utf-8").write("报告\n")
git("commit", "-q", "--amend", "-m", "pwip 作者改动")
w, why = pump.author_wip_incomplete(root, "pwip", g, od, base)
need(w is False, "正常提交不算未交卷：%s %s" % (w, why))
print("PTABOK")
PYTAB
)"
tab_rc=$?
case "$tab_out" in *PTABOK*) tab_ok=0;; (*) tab_ok=1;; esac
[ $tab_rc = 0 ] && [ $tab_ok = 0 ] || { echo "--#171 drop 收口--"; printf '%s\n' "$tab_out"; }
ok "#171 --drop 取消验收不写 ready；同名重入队清旧标记并保留新任务书、验收通过后才放行" $(( tab_rc | tab_ok ))

# 48e. #165：作者 rc=0 但仅产生“fac 在被掐断时替工人保存：”WIP 提交或尾部含 </｜DSML｜：
#      不触发 plan_checks/三路审验，自动重派仅 1 次，第 2 次明确叫醒主控，绝不写 ready.tsv。
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pwip171* _tmp/factory/ptail171* _tmp/wt-pwip171* _tmp/wt-ptail171*
qjob pwip171 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w1_wait=$?
w1_out=$(cat "$T/pump.out")
[ $w1_wait = 0 ] && grep -q '自动重派第 1 次' <<<"$w1_out" && grep -q '^叫醒：作者未交卷' <<<"$w1_out" && [ "$(grep -c '^派：pwip171（' <<<"$w1_out")" = 2 ] \
  && [ ! -e .factory/queue/pwip171-审查 ] && [ ! -e .factory/queue/pwip171-验收 ] && [ ! -e .factory/queue/pwip171-走查 ] \
  && ! grep -q $'\tpwip171' .factory/queue/ready.tsv 2>/dev/null \
  && python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); assert d.get("wip_incomplete_retries",{}).get("pwip171")==2 and d.get("judge_cutoff",{}).get("pwip171") and "pwip171" not in (d.get("author_done") or {}) and "pwip171" not in (d.get("checks") or {}) and "pwip171" not in (d.get("verdicts") or {}), d'; w1_ok=$?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/ptail171* _tmp/wt-ptail171*
qjob ptail171 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; t1_wait=$?
t1_out=$(cat "$T/pump.out")
[ $t1_wait = 0 ] && grep -q '自动重派第 1 次' <<<"$t1_out" && grep -q '^叫醒：作者未交卷' <<<"$t1_out" && grep -q '</｜DSML｜' <<<"$t1_out" && [ "$(grep -c '^派：ptail171（' <<<"$t1_out")" = 2 ] \
  && [ ! -e .factory/queue/ptail171-审查 ] && [ ! -e .factory/queue/ptail171-验收 ] && [ ! -e .factory/queue/ptail171-走查 ] \
  && ! grep -q $'\tptail171' .factory/queue/ready.tsv 2>/dev/null \
  && python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); assert d.get("wip_incomplete_retries",{}).get("ptail171")==2 and d.get("judge_cutoff",{}).get("ptail171") and "ptail171" not in (d.get("author_done") or {}) and "ptail171" not in (d.get("checks") or {}) and "ptail171" not in (d.get("verdicts") or {}), d'; t1_ok=$?
[ "$w1_wait$w1_ok$t1_wait$t1_ok" = 0000 ] || { echo "--#165 w1=$w1_wait/$w1_ok t1=$t1_wait/$t1_ok--"; printf '%s\n---\n' "$w1_out"; printf '%s\n' "$t1_out"; }
[ "$w1_wait$w1_ok$t1_wait$t1_ok" = 0000 ]; r=$?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pwip171* _tmp/factory/ptail171* _tmp/wt-pwip171* _tmp/wt-ptail171*
ok "#165 作者仅 WIP 提交或尾部 </｜DSML｜ 不派生三路审验、仅自动重派 1 次后叫醒主控、不写 ready" $r

# 48f. #171 返工 F1：在跑的 -验收 被 fac stop --drop 取消、泵还没收尸时就 fac add 同名同内容重入队：入队不得删掉这一轮还没收的 --drop 标记；
#      泵重启后旧轮照按取消收口（DROPPED），它已经写好的 PASS 不算数、不写 ready.tsv、不叫可以合了；重入队的任务书不被当成“在跑那轮自己出队前留下的”删掉；
#      下一拍清旧标记、重置这一步，真派新一轮，新一轮 PASS 了才放行
#      （负向核对：_clear_requeued_drop 不看 inflight 就删标记，入队后标记没了、没有“已被用户 --drop 取消”，a/b 红；
#        drop_queue_dup/recover_inflight 不认“--drop 之后才入队”，重入队的任务书被当重复删掉、新一轮派不出去，c 红）
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pdrip171* _tmp/wt-pdrip171*
qjob pdrip171 作者 zcode 0.5 ""
start_pump
waitfor 'ls _tmp/factory/pdrip171-验收/out-*/rc >/dev/null 2>&1 && [ -e _tmp/factory/pdrip171-验收/linger-once ]' 120; f1_ready=$?
f1_inflight="$(python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); print("pdrip171-验收" in (d.get("inflight") or {}))' 2>/dev/null)"
f1_out1="$(cat "$T/pump.out")"   # 第一遍泵的输出先留下：重启会盖掉 pump.out，派件数和先后要两遍合起来看
stop_pump   # 泵不在场：这一轮停在“跑完了、还没收尸”，重入队发生在收尸之前
bash "$F" stop pdrip171-验收 --drop --reason '自检：#171 返工 F1' --json > "$T/f1-stop.json" 2> "$T/f1-stop.err"; f1_stop=$?
bash "$F" add pdrip171-验收 > "$T/f1-add.out" 2>&1; f1_add=$?
f1_markers="$(ls _tmp/factory/pdrip171-验收/out-*/dropped_by_user 2>/dev/null | wc -l)"
f1_brief="$(head -1 .factory/queue/pdrip171-验收/brief.md 2>/dev/null)"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; f1_wait=$?
f1_out="$f1_out1"$'\n'"$(cat "$T/pump.out")"
a=0
[ "$f1_ready$f1_wait" = 00 ] && [ "$f1_inflight" = True ] && grep -q '^派：pdrip171-验收（' <<<"$f1_out1" && [ $f1_stop = 0 ] && grep -q '"dropped": true' "$T/f1-stop.json" && [ $f1_add = 0 ] && grep -q '已放进队列：pdrip171-验收' "$T/f1-add.out" \
  && [ "$f1_markers" -ge 1 ] && [ -n "$f1_brief" ] || a=1
b=0
grep -q '^收：pdrip171-验收 已被用户 --drop 取消' <<<"$f1_out" && ! grep -q '同名同内容重复入队已去掉' <<<"$f1_out" || b=1
c=0
[ "$(grep -c '^派：pdrip171-验收（' <<<"$f1_out")" = 2 ] && grep -q '^叫醒：可以合了' <<<"$f1_out" && grep -q $'\tpdrip171' .factory/queue/ready.tsv 2>/dev/null \
  && [ "$(grep -n '已被用户 --drop 取消' <<<"$f1_out" | head -1 | cut -d: -f1)" -lt "$(grep -n '^收：pdrip171-验收（验收）PASS' <<<"$f1_out" | head -1 | cut -d: -f1)" ] \
  && [ "$(grep -n '^收：pdrip171-验收（验收）PASS' <<<"$f1_out" | head -1 | cut -d: -f1)" -lt "$(grep -n '^叫醒：可以合了' <<<"$f1_out" | head -1 | cut -d: -f1)" ] || c=1
[ "$a$b$c" = 000 ] || { echo "--#171 返工 F1 ready=$f1_ready inflight=$f1_inflight stop=$f1_stop add=$f1_add markers=$f1_markers wait=$f1_wait a=$a b=$b c=$c--"; cat "$T/f1-add.out" "$T/f1-stop.err" 2>/dev/null | tail -5; printf '%s\n' "$f1_out" | tail -25; }
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pdrip171* _tmp/wt-pdrip171*
ok "#171 返工 F1：--drop 取消在跑的验收后未收尸就 fac add 同名重入队：旧轮仍判 DROPPED、旧 PASS 不算、不早写 ready；新任务书留下并真派新一轮，新一轮 PASS 才可以合了 $a$b$c" $(( a | b | c ))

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

# 48h. #171 返工 F1：一件开工于作者 WIP 轮之前的旧验收，在作者连续 2 次 WIP 未交卷（第 2 次叫醒主控、队列与 inflight 均无作者）
#      之后晚归并交 PASS：stale_judge_result 稳定判旧并丢弃，绝不写 ready.tsv 或发“可以合了”。
#      （负向核对：撤回 judge_cutoff 推进与清旧检查表/结论缓存，旧 PASS 会被采信、写 ready 或叫可以合了，红）
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pwipold171* _tmp/wt-pwipold171*
qjob pwipold171 作者 zcode 0.5 ""
mkdir -p _tmp/factory/pwipold171-验收
printf '角色：验收\n引擎：devin 自检\n资源：cpu=0.5 mem=1\n改动作者：zcode\n作者工作树：_tmp/wt-pwipold171\n需要：无界面\n# 验收\n## 照样要能用的\n没有收紧\n' > _tmp/factory/pwipold171-验收/brief.md
sleep 120 & oldpid=$!
old_start="$(python3 - "$H" "$PWD" "$oldpid" <<'PYOLD'
import json, os, sys, time
H, root, pid = sys.argv[1], sys.argv[2], int(sys.argv[3])
sys.path.insert(0, os.path.join(H, "scripts"))
import placing, pump
started = time.time() - 300
st = {
    "inflight": {"pwipold171-验收": {
        "pid": pid, "proc_start": placing.process_start(pid), "engine": "devin", "role": "验收",
        "started": started, "author_done_at_start": 0, "worktree": "", "before_head": "",
        "log_offset": 0, "brief_hash": "",
    }},
    "author_done": {}, "checks": {"pwipold171": {
        "author_job": "pwipold171", "files": [], "said": False, "auto": False,
        "steps": {
            "审查": {"job": "pwipold171-审查", "status": "PASS", "out": "_tmp/factory/pwipold171-审查/out-devin", "tries": 0},
            "验收": {"job": "pwipold171-验收", "status": "", "tries": 0},
            "走查": {"job": "pwipold171-走查", "status": "SKIP", "why": "没改界面", "tries": 0},
        },
    }},
    "verdicts": {"pwipold171": {"审查": "YES"}},
    "rounds": {},
}
pump.save_state(root, st)
print(repr(started))
PYOLD
)"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 120; wold1=$?
cp "$T/pump.out" "$T/pwipold1.out"
kill "$oldpid" 2>/dev/null; wait "$oldpid" 2>/dev/null || :
rm -rf .factory/queue "$CF/leases"
python3 - "$H" "$PWD" <<'PYOLD1' > "$T/pwipold-check1.txt" 2>&1
import json, os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
p = os.path.join(root, ".factory", "pump", "state.json")
d = json.load(open(p, encoding="utf-8"))
assert "pwipold171" not in (d.get("inflight") or {}), d.get("inflight")
assert not os.path.exists(os.path.join(root, ".factory", "queue", "pwipold171")), "第 2 次叫醒后作者不应还在队列"
assert d.get("judge_cutoff", {}).get("pwipold171"), "WIP 收口必须推进 judge_cutoff"
assert "pwipold171" not in (d.get("author_done") or {}), "WIP 未交卷不得写 author_done"
assert "pwipold171" not in (d.get("checks") or {}), d.get("checks")
assert "pwipold171" not in (d.get("verdicts") or {}), d.get("verdicts")
print("PWOLD1OK")
PYOLD1
old1_ok=$?
mkdir -p _tmp/factory/pwipold171-验收/out-devin _tmp/factory/pwipold171-验收/evidence
printf '0\n' > _tmp/factory/pwipold171-验收/out-devin/rc
printf '报告\n结论：YES\n' > _tmp/factory/pwipold171-验收/out-devin/stdout.txt
printf '{"source":"form","valid":true,"status":"PASS","why":"逐条核过","items":[],"findings":[]}\n' > _tmp/factory/pwipold171-验收/out-devin/result.json
printf 'VERIFIED\n轮次：r1-pwipold171\n体检：0\n跳过的地图行：无\n' > _tmp/factory/pwipold171-验收/evidence/verdict
ev_abs="$PWD/_tmp/factory/pwipold171-验收/evidence"
printf 'id171\tsha171\tdevin\tzcode\t0\tVERIFIED\t1\t%s\n' "$ev_abs" > _tmp/factory/pwipold171-验收/accept.tsv
printf '0\n' > .factory/pump/pwipold171-验收.fac-rc
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 120; wold2=$?
cp "$T/pump.out" "$T/pwipold2.out"
python3 - "$H" "$PWD" "$old_start" <<'PYOLD2' > "$T/pwipold-check2.txt" 2>&1
import json, os, sys, time
H, root, old_start = sys.argv[1], sys.argv[2], float(sys.argv[3])
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
d = json.load(open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8"))
assert "pwipold171-验收" not in (d.get("inflight") or {}), d.get("inflight")
assert "pwipold171" not in (d.get("checks") or {}), d.get("checks")
assert "pwipold171" not in (d.get("verdicts") or {}), d.get("verdicts")
assert d.get("judge_cutoff", {}).get("pwipold171"), d.get("judge_cutoff")
assert "pwipold171" not in (d.get("author_done") or {}), d.get("author_done")
assert pump.stale_judge_result(root, d, "pwipold171", {"started": old_start, "author_done_at_start": 0}) is True, "旧验收带旧 author_done_at_start 必须判旧"
assert pump.stale_judge_result(root, d, "pwipold171", {"started": old_start, "author_done_at_start": old_start}) is True, "旧验收开工水位早于 WIP 收口也必须判旧"
assert pump.stale_judge_result(root, d, "pwipold171", {"started": old_start}) is True, "旧验收缺 author_done_at_start 也必须判旧"
print("PWOLD2OK")
PYOLD2
old2_ok=$?
a=0
[ "$wold1$wold2" = 00 ] && grep -q '自动重派第 1 次' "$T/pwipold1.out" && grep -q '连续 2 次未正常提交' "$T/pwipold1.out" && [ "$(grep -c '^派：pwipold171（' "$T/pwipold1.out")" = 2 ] && grep -q '^叫醒：作者未交卷' "$T/pwipold1.out" || a=1
b=0
[ "$old1_ok" = 0 ] && grep -q PWOLD1OK "$T/pwipold-check1.txt" || b=1
c=0
[ "$old2_ok" = 0 ] && grep -q PWOLD2OK "$T/pwipold-check2.txt" || c=1
dck=0
grep -q '^收：pwipold171-验收 是上一轮验收结果，没算进这一轮' "$T/pwipold2.out" && ! grep -q '可以合了' "$T/pwipold1.out" && ! grep -q '可以合了' "$T/pwipold2.out" && ! grep -q $'\tpwipold171' .factory/queue/ready.tsv 2>/dev/null || dck=1
[ "$a$b$c$dck" = 0000 ] || { echo "--48h a=$a b=$b c=$c d=$dck w=$wold1/$wold2--"; cat "$T/pwipold-check1.txt" "$T/pwipold-check2.txt" 2>/dev/null; printf '%s\n' '--- first pump ---'; tail -20 "$T/pwipold1.out" 2>/dev/null; printf '%s\n' '--- second pump ---'; tail -20 "$T/pwipold2.out" 2>/dev/null; }
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pwipold171* _tmp/wt-pwipold171*
git worktree remove --force _tmp/wt-pwipold171 2>/dev/null || :; git branch -qD factory/pwipold171 2>/dev/null || :
ok "#171 返工 F1 并发边界：旧验收开工于作者 WIP 轮之前，作者连续 2 次 WIP 未交卷（第 2 次叫醒、无作者在队/在跑）后旧验收晚归 PASS：判旧丢弃，不写 ready、不叫可以合了" $(( a | b | c | dck ))

# 48i. #171 返工第 3 轮换层根治：作者连续 2 次 WIP 未交卷（第 2 次叫醒、作者已不在队/不在跑；state 里只有 judge_cutoff、wip_incomplete_retries，author_done 已清，作者 out-*/rc == 0）时，
#      队列里带“依赖：<作者活>”的 -验收 绝不被 own_author_done 放行：不派、不写 ready.tsv、不叫可以合了；作者随后真正正常提交并重入队再起泵，该依赖验收才放行并过关。
#      （负向核对：own_author_done 把 author_done 当依赖信号、或在 judge_cutoff/wip 后仍回退看 rc==0，第二阶段起泵就派验收、写 ready，第二阶段红）
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pdep171* _tmp/wt-pdep171* _tmp/wt-acc-pdep171-验收
qjob pdep171 作者 zcode 0.5 ""
mkdir -p .factory/queue/pdep171-验收
printf '角色：验收\n引擎：devin 自检\n资源：cpu=0.5 mem=1\n依赖：pdep171\n改动作者：zcode\n需要：无界面\n# 验收\n## 照样要能用的\n没有收紧\n' > .factory/queue/pdep171-验收/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 120; d1_wait=$?
cp "$T/pump.out" "$T/pdep1.out"
d1_out="$(cat "$T/pdep1.out")"
d1_rc="$(cat _tmp/factory/pdep171/out-zcode/rc 2>/dev/null)"
[ $d1_wait = 0 ] && grep -q '自动重派第 1 次' <<<"$d1_out" && grep -q '连续 2 次未正常提交' <<<"$d1_out" && [ "$(grep -c '^派：pdep171（' <<<"$d1_out")" = 2 ] \
  && grep -q '^叫醒：作者未交卷' <<<"$d1_out" && [ "$d1_rc" = 0 ] \
  && ! grep -q '^派：pdep171-验收（' <<<"$d1_out" && ! grep -q '可以合了' <<<"$d1_out" && [ -f .factory/queue/pdep171-验收/brief.md ] \
  && ! grep -q $'\tpdep171' .factory/queue/ready.tsv 2>/dev/null \
  && python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); assert d.get("wip_incomplete_retries",{}).get("pdep171")==2 and d.get("judge_cutoff",{}).get("pdep171") and "pdep171" not in (d.get("author_done") or {}), d'; d1_ok=$?
start_pump
waitfor 'grep -q "^在等：pdep171-验收 等依赖 pdep171" "$T/pump.out" 2>/dev/null' 60; d2_wait=$?
cp "$T/pump.out" "$T/pdep2.out"
stop_pump
d2_out="$(cat "$T/pdep2.out")"
[ $d2_wait = 0 ] && ! grep -q '^派：pdep171-验收（' <<<"$d2_out" && ! grep -q '可以合了' <<<"$d2_out" && [ -f .factory/queue/pdep171-验收/brief.md ] \
  && ! grep -q $'\tpdep171' .factory/queue/ready.tsv 2>/dev/null && [ ! -e _tmp/factory/pdep171-验收/accept.tsv ] \
  && python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); assert d.get("judge_cutoff",{}).get("pdep171") and "pdep171" not in (d.get("author_done") or {}), d'; d2_ok=$?
qjob pdep171 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 180; d3_wait=$?
cp "$T/pump.out" "$T/pdep3.out"
d3_out="$(cat "$T/pdep3.out")"
[ $d3_wait = 0 ] && grep -q '^派：pdep171-验收（devin' <<<"$d3_out" && grep -q '^收：pdep171-验收（验收）PASS' <<<"$d3_out" \
  && grep -q '^叫醒：可以合了' <<<"$d3_out" && grep -q $'\tpdep171' .factory/queue/ready.tsv 2>/dev/null \
  && [ ! -f .factory/queue/pdep171-验收/brief.md ] \
  && python3 -c 'import json; d=json.load(open(".factory/pump/state.json")); assert d.get("author_done",{}).get("pdep171") and d.get("judge_cutoff",{}).get("pdep171") and not d.get("wip_incomplete_retries",{}).get("pdep171"), d'; d3_ok=$?
[ "$d1_wait$d1_ok$d2_wait$d2_ok$d3_wait$d3_ok" = 000000 ] || { echo "--48i 第一遍=$d1_wait/$d1_ok 第二遍=$d2_wait/$d2_ok 第三遍=$d3_wait/$d3_ok rc=$d1_rc--"; printf '%s\n' '--- pump1 ---'; tail -25 "$T/pdep1.out" 2>/dev/null; printf '%s\n' '--- pump2 ---'; tail -25 "$T/pdep2.out" 2>/dev/null; printf '%s\n' '--- pump3 ---'; tail -25 "$T/pdep3.out" 2>/dev/null; }
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pdep171* _tmp/wt-acc-pdep171-验收
git worktree remove --force _tmp/wt-pdep171 2>/dev/null || :; git worktree remove --force _tmp/wt-acc-pdep171-验收 2>/dev/null || :
git branch -qD factory/pdep171 2>/dev/null || :; git branch -qD acc/pdep171-验收 2>/dev/null || :
ok "#171 第 3 轮换层：作者 2 次 WIP 未交卷（out-*/rc=0、state 无 author_done）时依赖它的验收绝不被放行、不写 ready；作者真正常提交后依赖验收才放行过关" $(( d1_wait | d1_ok | d2_wait | d2_ok | d3_wait | d3_ok ))

# 47. 自动生成的审查、验收、走查任务书：改动带界面文件自动加走查；任务书头部有“改动作者”“作者工作树”“需要：”“照样要能用的”，
#      真过得了 fac add 的闸；用替身从头走一遍全过只叫一次；主控事先放在作者队列目录里的 accept.md 优先照用
#      （负向核对：生成的任务书缺改动作者或照样要能用的，fac add 拒收，红；不按界面改增加走查，没有走查任务书，红；不用主控写好的 accept.md，里面标记不在，红；
#        全过只叫 1 次：conclude 不按 plan.said 挡重复结论、或各道单独叫醒，下面叫醒条数不是 1、各道结果不全，b/f 红）
rm -rf .factory/queue .factory/pump "$CF/leases"; git worktree add -q -b factory/pgen _tmp/wt-pgen origin/main 2>/dev/null; printf '<h1>x</h1>\n' > _tmp/wt-pgen/index.html; git -C _tmp/wt-pgen add -A; git -C _tmp/wt-pgen commit -qm "界面改动"
# #6 起假项目写着 FAC_UI=no，作者任务书要明写 需要：界面验收 才加走查（见第 51 条）：这条验的是“改了界面就加走查”，所以作者明写
qjob pgen 作者 zcode 0.5 $'需要：界面验收'
start_pump; waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
# 负向核对（全过只叫 1 次）：拿掉 conclude 里 plan["said"] 的挡重/或让各道单独叫醒，下面 grep -c '^叫醒：' 不是 1，b 红
[ "$(grep -c '^叫醒：' "$T/pump.out")" = 1 ] && grep -q '^叫醒：可以合了' "$T/pump.out" && grep -q '改了什么：' "$T/pump.out" && grep -q '各道结果：' "$T/pump.out" && grep -q '证据在：' "$T/pump.out" && grep -q '还挂着的条件：' "$T/pump.out" && grep -q '要敲的一条命令：fac land' "$T/pump.out" && grep -q 'CI 跳过（项目合并不用 CI' "$T/pump.out" && grep -q '走查 过' "$T/pump.out"; b=$?
c=0
for st in 审查 验收 走查; do
  [ -f "_tmp/factory/pgen-$st/brief.md" ] && grep -q '^改动作者：zcode$' "_tmp/factory/pgen-$st/brief.md" && grep -q '^作者工作树：_tmp/wt-pgen$' "_tmp/factory/pgen-$st/brief.md" || c=1
done
grep -q '^需要：界面验收$' _tmp/factory/pgen-验收/brief.md && grep -q '^需要：界面验收$' _tmp/factory/pgen-走查/brief.md && grep -q '^## 照样要能用的$' _tmp/factory/pgen-验收/brief.md && grep -q '^## 照样要能用的$' _tmp/factory/pgen-走查/brief.md; c=${c:-0}; c=$((c+$?))
rm -rf .factory/queue .factory/pump "$CF/leases"
for st in 审查 验收 走查; do mkdir -p "_tmp/factory/pg-$st"; cp "_tmp/factory/pgen-$st/brief.md" "_tmp/factory/pg-$st/brief.md"; bash "$F" add "pg-$st" > "$T/add-$st.out" 2>&1 || c=1; done
[ -f .factory/queue/pg-审查/brief.md ] && [ -f .factory/queue/pg-验收/brief.md ] && [ -f .factory/queue/pg-走查/brief.md ]; d=$?
rm -rf .factory/queue .factory/pump _tmp/factory/pg-* _tmp/factory/pgen-* _tmp/wt-pgen _tmp/wt-acc-pgen-验收 _tmp/wt-acc-pgen-走查; git branch -qD factory/pgen 2>/dev/null || :
rm -rf .factory/queue .factory/pump "$CF/leases"; mkdir -p .factory/queue/pcust
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pcust/brief.md
printf '角色：验收\n引擎：devin 自检\n资源：cpu=0.5 mem=1\n需要：无界面\n# 主控写好的验收任务书 PCUSTOM\n## 照样要能用的\n没有收紧\n' > .factory/queue/pcust/accept.md
start_pump; waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; e=$?
grep -q '^叫醒：可以合了' "$T/pump.out" && [ "$(grep -c '^叫醒：' "$T/pump.out")" = 1 ] && grep -q 'PCUSTOM' _tmp/factory/pcust-验收/brief.md && grep -q '派：pcust-验收（devin' "$T/pump.out"; f=$?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pcust* _tmp/wt-pcust _tmp/wt-acc-pcust-验收 _tmp/wt-acc-pcust-走查 _tmp/factory/pcust-审查 _tmp/factory/pcust-验收; git branch -qD factory/pcust 2>/dev/null || :
rm -rf .factory/queue .factory/pump "$CF/leases"
[ "$a$b${c}${d}$e$f" = 000000 ]; r=$?
[ $r = 0 ] || { echo "--47 a=$a b=$b c=$c d=$d e=$e f=$f--"; cat "$T/pump.out" "$T/add-审查.out" "$T/add-验收.out" "$T/add-走查.out" 2>/dev/null | tail -50; }
ok "生成的审查/验收/走查任务书过 fac add 闸；改界面自动加走查；全过只叫一次可以合了（改了什么、各道结果、证据、条件、命令）；主控写好的 accept.md 优先" $r
rm -rf .factory/queue .factory/pump "$CF/leases"

rm -f .factory/goal.md .factory/config
export FAC_ENGINES="enga engb"

cd "$T/rb" 2>/dev/null || cd "$H"
rm -f "$CF/places" "$CF/migrate" "$CF/policy" "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
printf 'ph host fh
' > "$CF/places"   # health 的授权提示要有一处场所可问；调度段落用完的清掉

# 9. fac health 提示有没问过的授权，退出码不变
rm -f "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
bash "$F" health > "$T/o" 2>&1; rc1=$?; grep -q '授权还没问过' "$T/o"; a=$?
PL --grant code-to-colab=no >/dev/null 2>&1; PL --grant code-to-kaggle=no >/dev/null 2>&1; PL --grant relay-github=no >/dev/null 2>&1; PL --grant fake-as-machine=no >/dev/null 2>&1; PL --grant code-to-fake-cloud=no >/dev/null 2>&1   # 后两个是假插件 meta 声明的键
for w in devin zcode agy codex pi dsh opencode; do PL --grant "$w * 先问" >/dev/null 2>&1; done   # 工人清单里有 dsh，它也要记一笔才不再提示
bash "$F" health > "$T/o2" 2>&1; rc2=$?; ! grep -q '授权还没问过' "$T/o2"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ $rc1 = $rc2 ]; ok "fac health 提示没问过的授权，写全后不再提示，退出码不变" $?
rm -f "$HOME/.config/factory/places" "$HOME/.config/factory/hosts" "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"; rm -rf "$HOME/.config/factory/probe"

# 9b. fac health 列中转仓里这个项目还剩几条分支、最老多少天（按分支头那个提交的时间）：有效授权在才列（手写的 relay-github=yes 不算），满 3 天提醒清掉并给出 drop 命令；
#     没开不出声；中转仓查不到（gh 没登录、连不上）说出来，不悄悄过；退出码不变；分支多于一页（100 条）也列全
#     项目 .factory/config 里写机器级的键（审查：FAC_HOME 能把授权目录指到项目自己控制的位置，policy、policy.ack 都能伪造）：fac 不导出、提示一行，伪造的那份当没开
#     （负向核对：health 不调 relay.sh stale，b、c 红；relay.sh stale 只看 policy 里的 yes，a3 红；stale 不按项目前缀筛，别的项目的分支算进来，b 红；不满 3 天也提醒，b 红；
#       副本的 stale 不翻页、fac 副本读项目配置不看名单，d、i 各红——这两个负向核对真做）
. "$H/scripts/selfcheck/relayfix.sh"   # 假的 gh、中转仓：REnv、RLB
git clone -q "$RLB" "$T/rlwork" 2>/dev/null
RPX="$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]); import placing; print(placing.relay_prefix(sys.argv[2], sys.argv[3]))' "$H/scripts" "$T/rb" rb)"   # fac 给 relay.sh 的项目前缀
old="$(python3 -c 'import time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 5 * 86400)))')"; RLB="$T/rl.git"   # 一条分支头上的提交在 5 天前（git 的提交时间只认绝对时间，不认“5 days ago”这样的相对写法；取时间用 python3，不用 GNU 的 date -d）
( cd "$T/rlwork" && git checkout -q -b t 2>/dev/null; GIT_COMMITTER_DATE="$old" git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m old && git push -q origin "HEAD:refs/heads/$RPX/old" \
  && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m fresh && git push -q origin "HEAD:refs/heads/$RPX/new" ); rm -rf "$T/rlwork"
ST9="$(python3 -c 'import time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 60)))')"
grant9() { printf 'relay-github=yes # ack=%s\n' "$ST9" > "$HOME/.config/factory/policy"; printf '%s\t%s\n' "$ST9" "${1:-同意开中转}" > "$HOME/.config/factory/policy.ack"; }   # 有效授权的样子
printf 'relay-github=no\n' > "$HOME/.config/factory/policy"; rm -f "$HOME/.config/factory/policy.ack"; REnv bash "$F" health > "$T/o" 2>&1; rch0=$?; ! has "$(cat "$T/o")" 中转仓; a=$?
printf 'relay-github=yes\n' > "$HOME/.config/factory/policy"; REnv bash "$F" health > "$T/o3" 2>&1; ! has "$(cat "$T/o3")" 中转仓; a3=$?   # 手写的 yes：没开
grant9; REnv bash "$F" health > "$T/o" 2>&1; rch1=$?
has "$(cat "$T/o")" '这个项目还剩 2 条分支（new old ），最老的一条分支，头上的提交在 5 天前' && has "$(cat "$T/o")" '满 3 天的分支' && has "$(cat "$T/o")" "relay.sh drop new old" && ! has "$(cat "$T/o")" otherproj; b=$?
FAKE_SLUG= REnv bash "$F" health > "$T/o2" 2>&1; rch2=$?; has "$(cat "$T/o2")" '查不到中转仓 fakeuser/fac-relay'; c=$?
FAKE_PAGE=1 REnv bash "$F" health > "$T/o4" 2>&1; has "$(cat "$T/o4")" '这个项目还剩 2 条分支（new old ）'; d=$?   # 假 gh 一页只给 1 条：翻页才列得全
RM2="$T/rmut"; rm -rf "$RM2"; cp -r "$H/scripts" "$RM2"; perl -pi -e 's/gh api --paginate "repos/gh api "repos/' "$RM2/relay.sh"; ! grep -q 'gh api --paginate' "$RM2/relay.sh"; d2=$?   # 负向核对真做：不翻页只列到 1 条
FAC_PROJECT_ROOT="$T/rb" FAC_PROJECT=rb FAKE_PAGE=1 REnv bash "$RM2/relay.sh" stale > "$T/o5" 2>&1; has "$(cat "$T/o5")" '这个项目还剩 1 条分支'; d3=$?; rm -rf "$RM2"
FORGE="$T/forged"; rm -rf "$FORGE"; mkdir -p "$FORGE"; printf 'relay-github=yes # ack=%s\n' "$ST9" > "$FORGE/policy"; printf '%s\t同意\n' "$ST9" > "$FORGE/policy.ack"
printf 'relay-github=no\n' > "$HOME/.config/factory/policy"; rm -f "$HOME/.config/factory/policy.ack"
mkdir -p .factory; cf0="$(cat .factory/config 2>/dev/null)"; printf 'FAC_HOME=%s\nFAC_RELAY_REPO=evil/relay\nFAC_BASE=main\n' "$FORGE" > .factory/config
REnv bash "$F" health > "$T/o" 2>&1; rci=$?; ! has "$(cat "$T/o")" 中转仓 && has "$(cat "$T/o")" '机器级的键，项目写了不算、没导出：FAC_HOME FAC_RELAY_REPO'; i1=$?
SM="$T/skillmut"; rm -rf "$SM"; mkdir -p "$SM/scripts"   # 负向核对真做：fac 副本读项目配置不看名单 → 伪造的授权目录被导出，health 当开了中转
for f in "$H"/* "$H"/.agents "$H"/.claude "$H"/.github; do case "$f" in */scripts) ;; *) ln -s "$f" "$SM/" 2>/dev/null;; esac; done; cp -r "$H"/scripts/. "$SM/scripts/"
perl -pi -e 's/\[\[ "\$k" =~ \^\(\$pk_re\)\$ \]\]/true/' "$SM/scripts/fac"; ! grep -q '=~ ^(\$pk_re)\$' "$SM/scripts/fac"; i2=$?
REnv bash "$SM/scripts/fac" health > "$T/o" 2>&1; has "$(cat "$T/o")" '中转仓 fakeuser/fac-relay：这个项目还剩 2 条分支' && ! has "$(cat "$T/o")" '机器级的键'; i3=$?
printf '%s\n' "$cf0" > .factory/config; rm -rf "$SM" "$FORGE"
[ "$a" = 0 ] && [ "$a3" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ] && [ "$d2" = 0 ] && [ "$d3" = 0 ] && [ "$i1" = 0 ] && [ "$i2" = 0 ] && [ "$i3" = 0 ] && [ "$rch0" = "$rch1" ] && [ "$rch1" = "$rch2" ] && [ "$rci" = "$rch1" ]
ok "fac health 列中转仓里这个项目还剩几条分支、最老多少天：有效授权才列（手写的 yes 不算），满 3 天提醒清掉，分支多于一页也列全；没开不出声；查不到说出来；项目 .factory/config 里的机器级键（FAC_HOME 指到伪造的授权目录）不导出、提示一行；退出码不变；副本不翻页、不看名单各红（负向核对真做）" $?
rm -f "$HOME/.config/factory/policy" "$HOME/.config/factory/policy.ack"


# 48. P0 回归：finalize_finished 遍历 inflight 时作者交活触发 plan_checks 把旧 thing-ci 从 inflight 弹掉，
#     外层不抛 KeyError、完整落盘；plan_checks 自动按 origin/主线量取实改体量并往 metrics-size.jsonl 记 1 条
#     （负向核对：finalize_finished 改回 st["inflight"][job] 下标访问，作者收完下一轮直接 KeyError、state 不落盘，a 红）
pwire_out="$(python3 - "$H" "$T" <<'PYPWIRE' 2>&1
import json, os, subprocess, sys, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
root = os.path.join(T, "wire-root"); os.makedirs(root)
def sh(*a, cwd=root):
    p = subprocess.run(list(a), cwd=cwd, capture_output=True, text=True)
    if p.returncode:
        raise SystemExit("git 命令失败 %r：%s" % (a, p.stderr.strip()[:300]))
    return p.stdout
sh("git", "init", "-q", "-b", "main")
sh("git", "config", "user.name", "t"); sh("git", "config", "user.email", "t@example.invalid")
open(os.path.join(root, "base.txt"), "w", encoding="utf-8").write("base\n")
sh("git", "add", "-A"); sh("git", "commit", "-qm", "base")
sh("git", "update-ref", "refs/remotes/origin/main", "HEAD")
thing = "pwire"
wt = os.path.join(root, "_tmp", "wt-" + thing)
os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
sh("git", "worktree", "add", "-q", "-b", "factory/" + thing, wt, "origin/main")
for i in range(3):
    with open(os.path.join(wt, "f%d.txt" % i), "w", encoding="utf-8") as f:
        f.write("".join("line %d %d\n" % (i, j) for j in range(40)))
sh("git", "add", "-A", cwd=wt); sh("git", "commit", "-qm", thing, cwd=wt)
fd = os.path.join(root, "_tmp", "factory", thing); out = os.path.join(fd, "out-engb")
os.makedirs(out, exist_ok=True)
brief = "角色：作者\n资源：cpu=0.5 mem=1\n时限：30 分钟\n# 任务\n## 判据\n- A1 [测试] 跑 → 过\n"
open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(brief)
open(os.path.join(out, "stdout.txt"), "w", encoding="utf-8").write("报告\n")
open(os.path.join(out, "rc"), "w", encoding="utf-8").write("0\n")
now = time.time()
st = {"author_engine": {thing: "engb"}, "rounds": {}, "checks": {},
      "author_done": {}, "done_briefs": {}, "verdicts": {}, "env_retries": {},
      "inflight": {thing: {"pid": 0, "engine": "engb", "role": "作者", "started": now - 2, "worktree": wt,
                           "recovered": False, "brief_hash": pump.brief_hash(brief)},
                   thing + "-ci": {"pid": 0, "role": "CI", "ci": True, "thing": thing, "started": now - 100}}}
pump.finalize_finished(root, st, {}, step_mode=False)
assert (st.get("inflight") or {}) == {}, st.get("inflight")
sp = os.path.join(root, ".factory", "pump", "state.json")
assert os.path.isfile(sp), "完整落盘：state.json 不存在"
saved = json.load(open(sp, encoding="utf-8"))
assert (saved.get("inflight") or {}) == {}, saved.get("inflight")
ds = ((saved.get("checks") or {}).get(thing) or {}).get("diff_size") or {}
assert ds.get("job") == thing and ds.get("files") == 3 and ds.get("lines") == 120 and ds.get("oversized") is False, ds
mp = os.path.join(root, "_tmp", "factory", "metrics-size.jsonl")
rows = [json.loads(l) for l in open(mp, encoding="utf-8") if l.strip()]
assert len(rows) == 1, rows
r = rows[0]
assert r["job"] == thing and r["files"] == 3 and r["insertions"] == 120 and r["deletions"] == 0 and r["lines"] == 120, r
assert r["role"] == "作者" and r["oversized"] is False, r
print("PWIREOK")
PYPWIRE
)"
has "$pwire_out" PWIREOK; a=$?
[ "$a" = 0 ] || { echo "--48 finalize/plan_checks 体量--"; tail -20 "$T/pump.out" 2>/dev/null; printf '%s\n' "$pwire_out" | tail -20; }
ok "P0 回归：finalize_finished 收作者活触发 plan_checks 弹掉旧 thing-ci 不抛 KeyError、完整落盘；plan_checks 自动量实改体量并写 metrics-size.jsonl 1 条 $a" "$a"

# 48b. write_rework 保留原任务书头部 地盘：/预估： 行（紧跟工作树：之后），原任务书没写就不乱补
rw_out="$(python3 - "$H" "$T" <<'PYRW' 2>&1
import os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
base = tempfile.mkdtemp(dir=T)
root = os.path.join(base, "r1"); thing = "rw1"
bd = os.path.join(root, "_tmp", "factory", thing); os.makedirs(bd)
open(os.path.join(bd, "brief.md"), "w", encoding="utf-8").write(
    "角色：作者\n地盘：scripts/a.py tests/b.sh\n预估：25 分 120 行\n资源：cpu=1 mem=2\n时限：30 分钟\n# 任务\n## 判据\n- A1 [测试] 跑 → 过\n")
st = {"rounds": {thing: 1}}
plan = {"author_job": thing, "steps": {"审查": {"status": "FAIL", "why": "不过", "out": "/tmp/o"}}, "files": ["a.py"]}
text, path = pump.write_rework(root, st, thing, plan)
assert os.path.isfile(path) and os.path.getsize(path) > 0, path
lines = text.splitlines()
wi = next(i for i, l in enumerate(lines) if l.startswith("工作树："))
assert lines[wi + 1] == "地盘：scripts/a.py tests/b.sh", lines[:8]
assert lines[wi + 2] == "预估：25 分 120 行", lines[:8]
assert lines[wi + 3].startswith("资源："), lines[:8]
root2 = os.path.join(base, "r2"); thing2 = "rw2"
bd2 = os.path.join(root2, "_tmp", "factory", thing2); os.makedirs(bd2)
open(os.path.join(bd2, "brief.md"), "w", encoding="utf-8").write("角色：作者\n资源：cpu=1 mem=2\n# 任务\n")
plan2 = {"author_job": thing2, "steps": {"验收": {"status": "FAIL", "why": "不过", "out": "/tmp/o2"}}, "files": []}
text2, _ = pump.write_rework(root2, {"rounds": {thing2: 1}}, thing2, plan2)
assert not any(l.startswith("地盘：") or l.startswith("预估：") for l in text2.splitlines()), text2[:200]
print("PWRWOK")
PYRW
)"
has "$rw_out" PWRWOK; b=$?
[ "$b" = 0 ] || { echo "--48b write_rework--"; printf '%s\n' "$rw_out" | tail -10; }
ok "write_rework 保留原任务书 地盘：/预估： 行（紧跟工作树：之后），原任务书没写就不补 $b" "$b"

# 48c. maybe_queue_quality_sweep 生成非空 prod-evidence.txt，写明未配置 .factory/evidence.sh，不再留 0 字节空文件（exists .factory/evidence.sh 两态回归由 eff_cache.sh 覆盖）
pe_out="$(python3 - "$H" "$T" <<'PYPE' 2>&1
import os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
root = tempfile.mkdtemp(dir=T)
os.makedirs(os.path.join(root, ".factory"))
open(os.path.join(root, ".factory", "weeds.md"), "w", encoding="utf-8").write("# 草类台账\n")
st = {}
job = pump.maybe_queue_quality_sweep(root, st, {"quality_level": "garden", "accept_passed": 0, "accept_total": 5, "quality_failed": []}, queue={}, inflight={})
assert job, "没排园丁"
ev = os.path.join(root, "_tmp", "factory", job, "prod-evidence.txt")
assert os.path.isfile(ev) and os.path.getsize(ev) > 0, ("prod-evidence 空或不存在", ev)
text = open(ev, encoding="utf-8").read()
assert "（该项目未配置 .factory/evidence.sh，无自动线上证据）" in text, repr(text)
print("PWPRODOK")
PYPE
)"
has "$pe_out" PWPRODOK; c=$?
[ "$c" = 0 ] || { echo "--48c prod-evidence--"; printf '%s\n' "$pe_out" | tail -10; }
ok "maybe_queue_quality_sweep 生成非空 prod-evidence.txt，写明未配置 .factory/evidence.sh，不留 0 字节 $c" "$c"

# 49. #104 根仓巡园（running 登记目录是仓库根 root）不误拦 root/_tmp/ 下独立子工作树；
#     目标就是根仓本身、目标包含这件活的 out 目录、另一个活登记在子工作树时其父/子路径照旧拦
p104_out="$(python3 - "$H" "$T" <<'PY104' 2>&1
import os, subprocess, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import placing
root = tempfile.mkdtemp(dir=T)
rd = os.path.join(root, "_tmp", "factory", "running"); os.makedirs(rd)
wt_foo = os.path.join(root, "_tmp", "wt-foo")
ev_foo = os.path.join(wt_foo, "_tmp", "evidence")
wt_out = os.path.join(root, "_tmp", "wt-out")
out_g = os.path.join(wt_out, "_tmp", "out")
for d in (ev_foo, out_g):
    os.makedirs(d, exist_ok=True)
proc = subprocess.Popen(["sleep", "30"])
try:
    def reg(name, wt, out):
        with open(os.path.join(rd, name), "w", encoding="utf-8") as f:
            f.write("\t".join([str(proc.pid), name, "作者", wt, out, "0", "tok"]) + "\n")
    bad = []
    def need(cond, msg):
        if not cond: bad.append(msg)
    reg("garden-sweep-test", root, out_g)
    need(placing.path_in_use(root, wt_foo) == "", "根仓巡园误拦独立子工作树：%s" % placing.path_in_use(root, wt_foo))
    need("在用" in placing.path_in_use(root, root), "目标根仓本身要拦")
    need("在用" in placing.path_in_use(root, wt_out), "目标包含活着的 out 目录要拦：%s" % placing.path_in_use(root, wt_out))
    reg("foo", wt_foo, os.path.join(root, "_tmp", "factory", "foo", "out"))
    need("在用" in placing.path_in_use(root, ev_foo), "子工作树登记必须拦住其下证据目录")
    need("在用" in placing.path_in_use(root, wt_foo), "子工作树登记必须拦住工作树本身")
    need("在用" in placing.path_in_use(root, os.path.join(root, "_tmp")), "子工作树登记必须拦住父目录")
    if bad:
        raise SystemExit("; ".join(bad))
finally:
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill(); proc.wait()
print("PW104OK")
PY104
)"
has "$p104_out" PW104OK; a=$?
[ "$a" = 0 ] || { echo "--49 #104 path_in_use--"; printf '%s\n' "$p104_out" | tail -10; }
ok "#104 根仓巡园登记在仓根不误拦 _tmp 下独立子工作树；根仓本身、包含 out 目录、子工作树登记及其父/子路径照旧拦 $a" "$a"

# 50. #111 队列任务书坏判据（如 [实测]）在 queue_add 入队前和 scan_queue 扫描时就被拦下并报行号与原因；
#     没写判据节的免判据活、箭头紧贴的合法判据照常放行
p111_out="$(FAC_URGENT="自检坏判据" python3 - "$H" "$T" <<'PY111' 2>&1
import contextlib, io, os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
root = tempfile.mkdtemp(dir=T)
os.makedirs(os.path.join(root, "_tmp", "factory", "pump"))
bad = ("角色：作者\n资源：cpu=0.1 mem=0.1\n时限：5 分钟\n"
       "# 任务\n## 判据\n- A1 [实测] 跑 → 过\n")
src = os.path.join(root, "bad.md")
open(src, "w", encoding="utf-8").write(bad)
buf = io.StringIO()
with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(buf):
    rc = pump.queue_add(root, "p111add", src)
out = buf.getvalue()
bad_msgs = []
def need(cond, msg):
    if not cond: bad_msgs.append(msg)
need(rc == 2, "queue_add 没拒收坏判据：rc=%r out=%r" % (rc, out))
need("第 6 行" in out and "A1" in out and ("实测" in out or "五类" in out), "queue_add 报错没指到行和原因：%r" % out)
need(not os.path.exists(os.path.join(root, ".factory", "queue", "p111add", "brief.md")), "坏判据任务书进了队列")
qb = os.path.join(root, ".factory", "queue", "p111scan")
os.makedirs(qb)
open(os.path.join(qb, "brief.md"), "w", encoding="utf-8").write(bad)
okb = os.path.join(root, ".factory", "queue", "p111ok")
os.makedirs(okb)
open(os.path.join(okb, "brief.md"), "w", encoding="utf-8").write(
    "角色：作者\n资源：cpu=0.1 mem=0.1\n时限：5 分钟\n# 任务\n不写判据节的免判据活\n")
okb2 = os.path.join(root, ".factory", "queue", "p111space")
os.makedirs(okb2)
open(os.path.join(okb2, "brief.md"), "w", encoding="utf-8").write(
    "角色：作者\n资源：cpu=0.1 mem=0.1\n时限：5 分钟\n# 任务\n## 判据\n- A1 [界面] 启动隔离服务（1280 与 390）→ 0 报错\n")
rows = pump.scan_queue(root)
errs = rows["p111scan"]["errors"]
need(any("第 6 行" in e and "A1" in e and ("实测" in e or "五类" in e) for e in errs),
     "scan_queue 没拦下坏判据或没报行号原因：%r" % errs)
need(rows["p111ok"]["errors"] == [], "无判据免判据活被误拦：%r" % rows["p111ok"]["errors"])
need(rows["p111space"]["errors"] == [], "紧贴 → 的合法判据被误拦：%r" % rows["p111space"]["errors"])
if bad_msgs:
    raise SystemExit("; ".join(bad_msgs))
print("PW111OK")
PY111
)"
has "$p111_out" PW111OK; b=$?
[ "$b" = 0 ] || { echo "--50 #111 判据入队预检--"; printf '%s\n' "$p111_out" | tail -10; }
ok "#111 坏判据在 queue_add/scan_queue 前即拦下并报行号与原因，无判据活与紧贴 → 的合法判据照常放行 $b" "$b"

# 50b. #181 收工误提交临时脏目录拦截 + FAC_DIFF_SIZE_GATE=block 实改体量硬闸（含自动解挂、设计岗重启恢复、无基线/中文空格路径、plan_checks 清理与 warn 兼容）
python3 - "$H" "$T" > "$T/p181.out" 2>&1 <<'PY181'
import json, os, subprocess, sys, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump

def make_repo(name):
    root = os.path.join(T, name)
    os.makedirs(root, exist_ok=True)
    def sh(*a, cwd=root):
        p = subprocess.run(list(a), cwd=cwd, capture_output=True, text=True)
        if p.returncode:
            raise SystemExit("git 失败 %r: %s" % (a, p.stderr.strip()[:200]))
        return p.stdout
    sh("git", "init", "-q", "-b", "main")
    sh("git", "config", "user.name", "t"); sh("git", "config", "user.email", "t@example.invalid")
    open(os.path.join(root, "base.txt"), "w", encoding="utf-8").write("base\n")
    os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
    open(os.path.join(root, ".factory", "goal.md"), "w", encoding="utf-8").write("# 目标\n通过测试\n")
    open(os.path.join(root, ".factory", "config"), "w", encoding="utf-8").write("FAC_UI=no\n")
    sh("git", "add", "-A"); sh("git", "commit", "-qm", "base")
    sh("git", "update-ref", "refs/remotes/origin/main", "HEAD")
    os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
    open(os.path.join(root, "_tmp", "factory", ".legacy-start"), "w", encoding="utf-8").close()
    open(os.path.join(root, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8").write("2026-01-01T00:00:00Z\t0.13.0\tinit\t0\t1\t0\n")
    open(os.path.join(root, "_tmp", "factory", "bypass.tsv"), "w", encoding="utf-8").write("2026-01-01T00:00:00Z\t开工\t*\t用户原话：自检\n")
    return root, sh

def prep_job(root, sh, job, role, wt_fn):
    wt = os.path.join(root, "_tmp", "wt-" + job)
    sh("git", "worktree", "add", "-q", "-b", "factory/" + job, wt, "origin/main")
    wt_fn(wt, sh)
    fd = os.path.join(root, "_tmp", "factory", job); out = os.path.join(fd, "out-engb")
    os.makedirs(out, exist_ok=True)
    brief = "角色：%s\n引擎：engb 自检\n地盘：ok.py\n预估：20 分 100 行\n资源：cpu=0.5 mem=1\n时限：30 分钟\n# 任务\n## 判据\n- A1 [测试] 跑 → 过\n" % role
    open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(brief)
    open(os.path.join(out, "stdout.txt"), "w", encoding="utf-8").write("报告\n")
    open(os.path.join(out, "rc"), "w", encoding="utf-8").write("0\n")
    st = {"author_engine": {job: "engb"}, "rounds": {}, "checks": {},
          "author_done": {}, "done_briefs": {}, "verdicts": {}, "env_retries": {}, "suspended": {},
          "inflight": {job: {"pid": 0, "engine": "engb", "role": role, "started": time.time() - 2,
                             "worktree": wt, "recovered": False, "brief_hash": pump.brief_hash(brief)}}}
    return wt, st

def with_spy_launch(wt_map, fn):
    orig_launch = pump.launch
    orig_place = pump.placement_check
    launched_spy = []
    def spy_place(root, job, eng, spec, extra, fair=False):
        return True, "", {"selected": {"name": "本机", "type": "local"}, "need_warn": []}
    def spy_launch(root, job, spec, st, children, step_mode=False):
        launched_spy.append(job)
        pump.dequeue(root, job)
        out = os.path.join(root, "_tmp", "factory", job, "out-engb")
        os.makedirs(out, exist_ok=True)
        now = time.time()
        open(os.path.join(out, "rc"), "w", encoding="utf-8").write("0\n")
        open(os.path.join(out, "stdout.txt"), "w", encoding="utf-8").write("报告\n")
        st.setdefault("inflight", {})[job] = {
            "pid": 0, "engine": "engb", "role": spec.get("role", "作者"),
            "started": now - 1, "worktree": wt_map.get(job, ""), "recovered": False,
            "brief_hash": pump.brief_hash(pump.read_text(os.path.join(root, "_tmp", "factory", job, "brief.md")))
        }
        return True
    pump.launch = spy_launch
    pump.placement_check = spy_place
    try:
        return fn(launched_spy)
    finally:
        pump.launch = orig_launch
        pump.placement_check = orig_place

# ① 作者提交 _tmp/junk.txt 被收工拦截并挂起；未清理时不解挂；git rm 清理使 HEAD 变化后走真实 pump_round 自动解挂重派并放行
r1, sh1 = make_repo("p181-dirty")
def add_junk(wt, sh):
    os.makedirs(os.path.join(wt, "_tmp"), exist_ok=True)
    open(os.path.join(wt, "_tmp", "junk.txt"), "w", encoding="utf-8").write("junk\n")
    open(os.path.join(wt, "ok.py"), "w", encoding="utf-8").write("x = 1\n")
    sh("git", "add", "-f", "_tmp/junk.txt", "ok.py", cwd=wt)
    sh("git", "commit", "-qm", "with-junk", cwd=wt)
wt1, st1 = prep_job(r1, sh1, "jdirty", "作者", add_junk)
def run_dirty_flow(spy):
    pump.pump_round(r1, st1, step_mode=True)
    assert "jdirty" not in (st1.get("author_done") or {}), st1.get("author_done")
    assert "jdirty" in (st1.get("suspended") or {}) and "误提交临时文件" in st1["suspended"]["jdirty"]["reason"], st1.get("suspended")
    assert not os.path.exists(os.path.join(r1, ".factory", "queue", "jdirty-审查")), "误提交临时文件竟派生了审查"
    assert not os.path.exists(os.path.join(r1, ".factory", "queue", "jdirty-验收")), "误提交临时文件竟派生了验收"
    assert os.path.isfile(os.path.join(r1, ".factory", "queue", "jdirty", "brief.md")), "任务书未回队"
    # 未清理前再跑一轮：签名未变，必须保持挂起不重派
    res_stay = pump.pump_round(r1, st1, step_mode=True)
    assert res_stay["launched"] == [] and "jdirty" in (st1.get("suspended") or {}), (res_stay, st1.get("suspended"))
    # 清理 _tmp/junk.txt 改变工作树 HEAD（不碰 brief.md、不手改 suspended）：下一轮自动解挂重派
    sh1("git", "rm", "-q", "_tmp/junk.txt", cwd=wt1)
    sh1("git", "commit", "-qm", "clean-junk", cwd=wt1)
    res_un = pump.pump_round(r1, st1, step_mode=True)
    assert "jdirty" not in (st1.get("suspended") or {}), st1.get("suspended")
    assert "jdirty" in res_un["launched"] and "jdirty" in spy, (res_un, spy)
    # 重派这一轮收工：正常放行派生审验
    pump.finalize_finished(r1, st1, {}, step_mode=True)
    assert "jdirty" in (st1.get("author_done") or {}), st1.get("author_done")
    assert os.path.isfile(os.path.join(r1, ".factory", "queue", "jdirty-验收", "brief.md")), "自动解挂重派后仍未放行验收"
with_spy_launch({"jdirty": wt1}, run_dirty_flow)

# ② recover_inflight 恢复在跑设计岗（worktree=""）后，脏文件与体量硬闸仍照常生效拦截
def add_big(wt, sh):
    for i in range(15):
        with open(os.path.join(wt, "big%d.py" % i), "w", encoding="utf-8") as f:
            f.write("".join("v_%d_%d = %d\n" % (i, j, j) for j in range(100)))
    sh("git", "add", "-A", cwd=wt)
    sh("git", "commit", "-qm", "big-diff", cwd=wt)

r1d, sh1d = make_repo("p181-dirty-design")
def add_pump_junk(wt, sh):
    os.makedirs(os.path.join(wt, ".factory", "pump"), exist_ok=True)
    open(os.path.join(wt, ".factory", "pump", "junk.log"), "w", encoding="utf-8").write("log\n")
    sh("git", "add", "-f", ".factory/pump/junk.log", cwd=wt)
    sh("git", "commit", "-qm", "design-junk", cwd=wt)
_wtd, _ = prep_job(r1d, sh1d, "ddirty", "设计", add_pump_junk)
os.makedirs(pump.pump_dir(r1d), exist_ok=True)
open(os.path.join(pump.pump_dir(r1d), "ddirty.log"), "w", encoding="utf-8").write("pump-launch\n")
st1d = pump.load_state(r1d)
orig_leases = pump.active_project_leases
try:
    pump.active_project_leases = lambda r: [{"job": "ddirty", "pid": 0, "proc_start": "", "engine": "engb", "role": "设计", "ts": time.time() - 5}]
    pump.recover_inflight(r1d, st1d)
    assert st1d["inflight"]["ddirty"]["worktree"] == "" and st1d["inflight"]["ddirty"]["recovered"] is True, st1d["inflight"]
finally:
    pump.active_project_leases = orig_leases
pump.finalize_finished(r1d, st1d, {}, step_mode=True)
assert "ddirty" in (st1d.get("suspended") or {}) and "误提交临时文件" in st1d["suspended"]["ddirty"]["reason"], st1d.get("suspended")

r1db, sh1db = make_repo("p181-big-design-rec")
open(os.path.join(r1db, ".factory", "config"), "w", encoding="utf-8").write("FAC_UI=no\nFAC_DIFF_SIZE_GATE=block\n")
_wtdb, _ = prep_job(r1db, sh1db, "dbigrec", "设计", add_big)
os.makedirs(pump.pump_dir(r1db), exist_ok=True)
open(os.path.join(pump.pump_dir(r1db), "dbigrec.log"), "w", encoding="utf-8").write("pump-launch\n")
st1db = pump.load_state(r1db)
try:
    pump.active_project_leases = lambda r: [{"job": "dbigrec", "pid": 0, "proc_start": "", "engine": "engb", "role": "设计", "ts": time.time() - 5}]
    pump.recover_inflight(r1db, st1db)
    assert st1db["inflight"]["dbigrec"]["worktree"] == "" and st1db["inflight"]["dbigrec"]["recovered"] is True, st1db["inflight"]
finally:
    pump.active_project_leases = orig_leases
os.environ.pop("FAC_DIFF_SIZE_GATE", None)
pump.finalize_finished(r1db, st1db, {}, step_mode=True)
assert "dbigrec" in (st1db.get("suspended") or {}) and "实改体量超标" in st1db["suspended"]["dbigrec"]["reason"], st1db.get("suspended")

# ③ FAC_DIFF_SIZE_GATE=block 时实改超标阻断派生审验并挂起；修改 .factory/config 放宽阈值后走真实 pump_round 自动解挂重派并放行；默认 warn 保持仅告警不阻断
r2, sh2 = make_repo("p181-block")
open(os.path.join(r2, ".factory", "config"), "w", encoding="utf-8").write("FAC_UI=no\nFAC_DIFF_SIZE_GATE=block\nFAC_MAX_DIFF_LINES=1200\nFAC_MAX_DIFF_FILES=12\n")
wt2, st2 = prep_job(r2, sh2, "jbigblk", "作者", add_big)
os.environ.pop("FAC_DIFF_SIZE_GATE", None)
def run_block_flow(spy):
    pump.pump_round(r2, st2, step_mode=True)
    assert "jbigblk" not in (st2.get("author_done") or {}), st2.get("author_done")
    assert "jbigblk" in (st2.get("suspended") or {}) and "实改体量超标" in st2["suspended"]["jbigblk"]["reason"], st2.get("suspended")
    assert not os.path.exists(os.path.join(r2, ".factory", "queue", "jbigblk-审查")), "block 模式下竟派生了审查"
    assert not os.path.exists(os.path.join(r2, ".factory", "queue", "jbigblk-验收")), "block 模式下竟派生了验收"
    assert os.path.isfile(os.path.join(r2, ".factory", "queue", "jbigblk", "brief.md")), "block 模式未回队"
    rows2 = [json.loads(l) for l in open(os.path.join(r2, "_tmp", "factory", "metrics-size.jsonl"), encoding="utf-8") if l.strip()]
    assert len(rows2) == 1 and rows2[0]["oversized"] is True and rows2[0]["round"] == 1, rows2
    # 未改配置前再跑一轮：保持挂起
    res_stay = pump.pump_round(r2, st2, step_mode=True)
    assert res_stay["launched"] == [] and "jbigblk" in (st2.get("suspended") or {}), (res_stay, st2.get("suspended"))
    # 修改 .factory/config 放宽阈值（不碰 brief.md、不手改 suspended）：下一轮自动解挂重派并放行
    open(os.path.join(r2, ".factory", "config"), "w", encoding="utf-8").write("FAC_UI=no\nFAC_DIFF_SIZE_GATE=block\nFAC_MAX_DIFF_LINES=2000\nFAC_MAX_DIFF_FILES=20\n")
    res_un = pump.pump_round(r2, st2, step_mode=True)
    assert "jbigblk" not in (st2.get("suspended") or {}), st2.get("suspended")
    assert "jbigblk" in res_un["launched"] and "jbigblk" in spy, (res_un, spy)
    pump.finalize_finished(r2, st2, {}, step_mode=True)
    assert "jbigblk" in (st2.get("author_done") or {}), st2.get("author_done")
    assert os.path.isfile(os.path.join(r2, ".factory", "queue", "jbigblk-验收", "brief.md")), "改配置放宽阈值解挂后仍未放行验收"
with_spy_launch({"jbigblk": wt2}, run_block_flow)

# ④ 直接调用 plan_checks 在 block 分支提前返回时，不得残留空的 st["checks"][thing] 脏记录
r2p, sh2p = make_repo("p181-planblk")
open(os.path.join(r2p, ".factory", "config"), "w", encoding="utf-8").write("FAC_UI=no\nFAC_DIFF_SIZE_GATE=block\n")
wt2p, _ = prep_job(r2p, sh2p, "jpcblk", "作者", add_big)
st_pc = {"author_engine": {"jpcblk": "engb"}, "rounds": {}, "checks": {}}
plan_pc = pump.plan_checks(r2p, st_pc, "jpcblk", "jpcblk", {"out": ""}, wt2p)
assert plan_pc.get("blocked_reason") == "实改体量超标", plan_pc
assert "jpcblk" not in (st_pc.get("checks") or {}), st_pc.get("checks")
assert not os.path.exists(os.path.join(r2p, ".factory", "queue", "jpcblk-验收")), "plan_checks block 竟入队验收"

# ⑤ 默认 warn 保持仅告警不阻断
r3, sh3 = make_repo("p181-warn")
_wt3, st3 = prep_job(r3, sh3, "jbigwarn", "作者", add_big)
os.environ.pop("FAC_DIFF_SIZE_GATE", None)
pump.finalize_finished(r3, st3, {}, step_mode=True)
assert "jbigwarn" in (st3.get("author_done") or {}), st3.get("author_done")
assert "jbigwarn" not in (st3.get("suspended") or {}), st3.get("suspended")
assert os.path.isfile(os.path.join(r3, ".factory", "queue", "jbigwarn-验收", "brief.md")), "默认 warn 模式未派生验收"

# ⑥ 无基线分支仓库回退 HEAD~1..HEAD 抓出 _tmp/ 脏文件，且中文+空格路径 _tmp/测试 文件.txt 不因 quotePath 漏检；单提交仓库优雅返回 []
r_nobase = os.path.join(T, "p181-nobase")
os.makedirs(r_nobase, exist_ok=True)
def shnb(*a):
    p = subprocess.run(list(a), cwd=r_nobase, capture_output=True, text=True)
    assert p.returncode == 0, (a, p.stderr)
shnb("git", "init", "-q", "-b", "dev")
shnb("git", "config", "user.name", "t"); shnb("git", "config", "user.email", "t@example.invalid")
shnb("git", "config", "core.quotePath", "true")
open(os.path.join(r_nobase, "a.py"), "w", encoding="utf-8").write("a = 1\n")
shnb("git", "add", "-A"); shnb("git", "commit", "-qm", "c1")
assert pump.dirty_temp_files(r_nobase, "origin/main") == [], "单提交无基线应优雅返回空"
os.makedirs(os.path.join(r_nobase, "_tmp"), exist_ok=True)
open(os.path.join(r_nobase, "_tmp", "测试 文件.txt"), "w", encoding="utf-8").write("zh\n")
shnb("git", "add", "-f", "_tmp/测试 文件.txt"); shnb("git", "commit", "-qm", "c2")
hits_nb = pump.dirty_temp_files(r_nobase, "origin/main")
assert hits_nb == ["_tmp/测试 文件.txt"], hits_nb
print("P181OK")
PY181
p181_rc=$?
[ "$p181_rc" = 0 ] && has "$(cat "$T/p181.out")" P181OK; c=$?
[ "$c" = 0 ] || { echo "--50b #181 收工脏文件与体量硬闸 rc=$p181_rc--"; tail -35 "$T/p181.out"; }
ok "#181 收工守卫：作者/设计脏文件与 FAC_DIFF_SIZE_GATE=block 拦截；清提交改 HEAD 或改 .factory/config 放宽阈值经真实 pump_round 自动解挂重派并放行；recover_inflight 恢复设计岗(worktree空)仍拦截；plan_checks 阻断不留 checks 空记录；无基线回退 HEAD~1..HEAD 与中文空格路径检出；默认 warn 不阻断 $c" "$c"

# 公开仓库和本机配置的边界：本机登记过的机器名、ssh 地址、会话号，不许出现在仓库跟踪的文件里（CI 上没有本机登记，自然过）
RH="$(python3 -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"; RC="$RH/.config/factory"
pw="$( { cat "$RC/hosts" "$RC/places" 2>/dev/null | grep -v '^#' | awk '{print $1; print $2; print $3}' | tr ',' '\n'
  for h in $(cat "$RC/hosts" "$RC/places" 2>/dev/null | grep -v '^#' | awk '{print $1; print $3}'); do ssh -G "$h" 2>/dev/null | awk '$1=="hostname"||$1=="user"{print $2}'; done; } | grep -E '.{6,}' | grep -vxE 'devin|zcode|local|host|shared|batch|colab|kaggle|ubuntu|root|localhost|[a-z-]+=[a-z]+' | sort -u)"
hit=""; [ -n "$pw" ] && hit="$(git -C "$H" grep -nIF -f <(printf '%s\n' "$pw") -- . 2>/dev/null | head -3)"
[ -z "$hit" ] || echo "$hit" | sed 's/^/    /'; [ -z "$hit" ]; ok "仓库里没有本机登记的机器名、地址、会话号" $?

# README 不写自检项数：每加一条用例就得改两份 README，各分支一起改必冲突（巡园台账新9）。项数只在自检输出里
! grep -qE '[0-9]+ 项全过|All [0-9]+ checks' "$H"/README*.md; ok "README 不写自检项数，项数只看自检输出" $?
shims1="$(command -v npm);$(command -v curl);$(command -v ssh)"
[ "$shims0" = "$T/bin/npm;$T/bin/curl;$T/bin/ssh" ] && [ "$shims1" = "$shims0" ]; ok "自检全程 PATH 上的 npm/curl/ssh 都是替身" $?

# 51. #6 界面文件口径与 FAC_UI=no：scripts/ui/ 下的工具脚本（measure.js、shots.mjs、gate.py）不算界面改动，真前端目录、界面扩展名、scripts/board_ui.py 照旧算；
#     项目 .factory/config 写 FAC_UI=no（off/false/0、大小写同）且作者任务书没明写 需要：界面验收 时，改了 site/index.html 也不加走查、验收写 需要：无界面；
#     作者明写 需要：界面验收，或项目没写 FAC_UI=no 时改 site/js/analytics.js、scripts/board_ui.py 照旧派生走查
#     （负向核对：ui_files_changed/real_ui_files_changed 去掉 UI_GATE_TOOL_RE 那一刀，measure 那行变 True，红；
#       plan_checks 去掉 ui_off_by_config 那一刀，uicfg 的走查排上（0 无界面），红；gen_brief 去掉那半个条件，uicfg 的 need 变 界面验收，红）
p51="$(python3 - "$H" <<'PY51'
import os, sys, tempfile
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
u, r = pump.ui_files_changed, pump.real_ui_files_changed
print("measure", u(["scripts/ui/measure.js"]), r(["scripts/ui/measure.js"]), u(["scripts/ui/shots.mjs"]), r(["scripts/ui/gate.py"]), u(["scripts/UI/CDP.CJS"]))
print("real", u(["site/js/analytics.js"]), u(["src/ui/App.tsx"]), r(["src/ui/App.tsx"]), u(["ui/panel.js"]), r(["site/js/analytics.js"]),
      u(["scripts/board_ui.py"]), r(["scripts/board_ui.py"]), r(["scripts/ui/panel.css"]), u(["scripts/ui/panel.html"]))
def cfg(val, need):
    d = tempfile.mkdtemp(); os.makedirs(os.path.join(d, ".factory"))
    with open(os.path.join(d, ".factory", "config"), "w", encoding="utf-8") as f:
        f.write("FAC_UI=%s\n" % val if val is not None else "")
    os.environ.pop("FAC_UI", None)
    return pump.ui_off_by_config(d, "需要：" + need if need else "# 任务")
print("off", [cfg(v, "") for v in ("no", "off", "false", "0", "NO", " yes", "")], cfg("no", "界面验收"), cfg("no", "界面验收、无界面"))
d = tempfile.mkdtemp(); os.makedirs(os.path.join(d, ".factory"))
with open(os.path.join(d, ".factory", "config"), "w", encoding="utf-8") as f:
    f.write("FAC_UI=yes\n")
os.environ["FAC_UI"] = "0"; print("env", pump.ui_off_by_config(d, "# 任务"))   # 命令行带来的优先，压过项目配置的 yes
os.environ.pop("FAC_UI", None)
PY51
)"; a=$?
has "$p51" "measure False False False False False" && has "$p51" "real True True True True True True True True True" \
  && has "$p51" "off [True, True, True, True, True, False, False] False False" && has "$p51" "env True"; b=$?
# 泵排检查这一步直接调 plan_checks（不起泵、不派工人）：5 种情形都在一个独立的临时仓库里（$T/uifix51，自己的裸远端 $T/uifix51.git 当 origin），
# 不靠前面用例留下的 cwd 和 origin（原先跟着泵从头走：这条在文件末尾，cwd 和 origin 早被前面的用例换掉，作者开工以前就被拦，5 种情形全是“1 无”）
# uifix <活名> <改的文件> <作者需要行> <1 项目 .factory/config 写 FAC_UI=no / 0 不写>：报 走查排没排（0 排了 / 1 没排 / 2 检查表和队列对不上）、验收任务书的需要行。
# 生成的任务书在队列里（.factory/queue/<活>-走查、<活>-验收），泵派出去才搬到 _tmp/factory/<活>-走查/；走查那道检查表里一直有，没改界面时 status 是 SKIP
r51="$(python3 - "$H" "$T" <<'PY51B'
import os, subprocess, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
base = os.path.join(sys.argv[2], "uifix51")
os.environ.pop("FAC_UI", None); os.environ.pop("FAC_BASE", None)   # 命令行带来的压过项目配置：这一条验的是项目 .factory/config，前面用例留在环境里的不算
def git(*a, **kw):   # 输出全收住：克隆空仓库等提示不混进结果行
    r = subprocess.run(["git"] + list(a), cwd=kw.get("cwd"), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 0:
        raise SystemExit("git {} 没跑成：{}".format(" ".join(a[:2]), r.stderr.decode("utf-8", "replace").strip()))
    return r.stdout.decode("utf-8", "replace")
def put(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
git("init", "-q", "--bare", base + ".git"); git("clone", "-q", base + ".git", base); git("symbolic-ref", "HEAD", "refs/heads/main", cwd=base)
put(os.path.join(base, ".gitignore"), "_tmp/\n"); put(os.path.join(base, ".factory", "config"), "")
for f in ("site/index.html", "site/js/analytics.js", "scripts/board_ui.py", "scripts/ui/measure.js"):
    put(os.path.join(base, f), "原样\n")
git("add", "-A", cwd=base); git("commit", "-qm", "init", cwd=base); git("push", "-q", "origin", "HEAD:main", cwd=base)
def uifix(job, f, need, keep):
    put(os.path.join(base, ".factory", "config"), "FAC_UI=no\n" if keep else "")
    git("add", "-A", "--", ".factory", cwd=base)
    if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=base).returncode != 0:   # 配置和上一件一样时没有新提交
        git("commit", "-qm", "项目配置", cwd=base)
    git("push", "-q", "origin", "HEAD:main", cwd=base)
    wt = os.path.join(base, "_tmp", "wt-" + job)
    git("worktree", "add", "-q", "-b", "factory/" + job, wt, "origin/main", cwd=base)
    with open(os.path.join(wt, f), "a", encoding="utf-8") as fh:
        fh.write("// 改一行\n")
    git("add", "-A", cwd=wt); git("commit", "-qm", "改动 " + f, cwd=wt)
    out = os.path.join(base, "_tmp", "factory", job)
    put(os.path.join(out, "brief.md"), "角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n" + need + "\n# 任务\n")
    st = pump.load_state(base)
    plan = pump.plan_checks(base, st, job, job, {"out": out}, wt)
    walk = (st.get("checks") or {}).get(job, {}).get("steps", {}).get("走查", {})
    q = os.path.join(base, ".factory", "queue")
    queued = os.path.isfile(os.path.join(q, job + "-走查", "brief.md"))
    if queued != (walk.get("status") != "SKIP"):
        w = 2   # 排了就该有任务书，没排就不该有：对不上两样都不算过
    else:
        w = 0 if queued else 1
    print("{} {} {}; ".format(job, w, pump.head_value(pump.read_text(os.path.join(q, job + "-验收", "brief.md")), "需要")), end="")
uifix("uimeasure", "scripts/ui/measure.js", "", 1)
uifix("uicfg", "site/index.html", "", 1)
uifix("uiyes", "site/index.html", "需要：界面验收", 1)
uifix("uion", "site/js/analytics.js", "", 0)
uifix("uiboard", "scripts/board_ui.py", "", 0)
print()
PY51B
)"; c=$?
[ "$r51" = "uimeasure 1 无界面; uicfg 1 无界面; uiyes 0 界面验收; uion 0 界面验收; uiboard 0 界面验收; " ]; d=$?
[ "$a$b$c$d" = 0000 ] || echo "--51 a=$a b=$b c=$c d=$d r51=$r51--"
ok "#6 界面文件口径：scripts/ui/ 工具脚本不算界面、真前端与 board_ui.py 照旧算；FAC_UI=no（未明写界面验收）改 site/index.html 不加走查、验收写无界面；明写界面验收或没设 FAC_UI=no 照旧加走查（排检查直调 plan_checks，5 种情形在独立临时仓库） $a$b$c$d" $(( a | b | c | d ))
