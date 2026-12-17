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
out="$3"; job=$(basename "$(dirname "$out")")
rc=0; say=""
case "$job" in
  *prace-审查) if [ ! -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do [ -d "$proot/_tmp/factory/prace/out-zcode/old" ] && break; sleep 0.2; done
  fi ;;
  *prearly-审查) if [ ! -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do [ -f "$proot/.factory/queue/prearly/brief.md" ] || [ -d "$proot/_tmp/factory/prearly/out-zcode/old" ] && break; sleep 0.2; done   # 返工入队了，或者已经开工（泵一派就出队，入队那一下可能看不到；out 里的 old/ 是持久的）
  fi ;;
  *pgap-审查) if [ ! -d "$out/old" ]; then
    pgroot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do [ -f "$pgroot/.factory/queue/pgap/brief.md" ] && break; sleep 0.2; done
  fi ;;
  *prace) if [ -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do ls "$proot"/_tmp/factory/prace-审查/out-*/rc >/dev/null 2>&1 && break; sleep 0.2; done
  fi ;;
  *prearly) if [ -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do ls "$proot"/_tmp/factory/prearly-审查/out-*/rc >/dev/null 2>&1 && break; sleep 0.2; done
  fi ;;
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
  *pround*) say=$'轮次：r0-别的轮\n结论：YES' ;;   # 报告第一行抄了别的轮的轮次，末尾却是 YES
  *no1*) say="结论：NO" ;;
  *-审查|*-验收) say="结论：YES" ;;
esac
case "$job" in
  *-审查|*-验收) ;;   # 评审、验收不改产品代码
  *) echo "$job $RANDOM" >> "$1/change.txt"; git -C "$1" add change.txt 2>/dev/null && git -C "$1" commit -qm "$job 作者改动" 2>/dev/null || : ;;
esac
case "$job" in
  *-验收)
    vd=VERIFIED; tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; fail=""
    case "$job" in
      *novd*) vd= ;;
      *wronground*) tok=r0-别的轮 ;;
      *nv*|*no1*) vd=NOT_VERIFIED; fail="没过：下单走不通" ;;
      *prace-验收|*prearly-验收|*pgap-验收) [ -d "$out/old" ] || { vd=NOT_VERIFIED; fail="没过：下单走不通"; } ;;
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
start_pump() { FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
stop_pump() { kill "$PUMPPID" 2>/dev/null || :; wait "$PUMPPID" 2>/dev/null || :; }
killgrp() { local i; [ -n "$1" ] && [ "$1" != "$$" ] && kill -- -"$1" 2>/dev/null || return 0; for i in $(seq 100); do kill -0 -- -"$1" 2>/dev/null || return 0; sleep 0.1; done; }   # 等整组真退了才往下走：它的 git 还占着 index.lock，下一条一提交就撞上（苹果 CI 上撞到过）   # 泵派的活各自一个进程组；绝不打到自检自己（占用账里伪造的占用写过自检的进程号）
waitfor() { local i; for i in $(seq 1 $(( ${2:-240} * 5 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }   # 第二个参数：最多等几个半秒（里面改成每 0.1 秒看一次，总时长不变、平均少等 0.2 秒）
pump_settled() { python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("settled",0))' 2>/dev/null || echo 0; }
wait_pump_settled() { local base="${1:-$(pump_settled)}"; waitfor '[ "$(pump_settled)" -gt '"$base"' ]'; }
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
wait_pump_settled 0; w=$?
stop_pump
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
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("pd",{}).get("pid",""))' 2>/dev/null)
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
' > _tmp/factory/landed.tsv
qjob depB 作者 zcode 0.5 "依赖：depA"
start_pump
waitfor 'grep -q "派：depB" "$T/pump.out" 2>/dev/null'; a=$?
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("depB",{}).get("pid",""))' 2>/dev/null)
stop_pump; killgrp "$fpid"
[ $a = 0 ] && ! grep -q '等依赖 depA' "$T/pump.out"; ok "泵·已合并的依赖算已满足" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/depA _tmp/factory/depB; rm -f _tmp/factory/landed.tsv

# 33. 闸门拦下（没写退出码）：不是环境失败，叫醒带闸门原话，任务书回队
rm -f .factory/goal.md _tmp/factory/tally.jsonl; commit_factory
qjob pgate 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：目标还没说清' "$T/pump.out" && ! grep -q '^叫醒：环境失败' "$T/pump.out" && [ -f .factory/queue/pgate/brief.md ]; b=$?
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
[ $a = 0 ] && [ $b = 0 ]; ok "泵·闸门退 2 不当环境失败，叫醒原因就是原话且任务书回队" $?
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

# 33c. 队列任务书头部“绕过：项目配置 <理由>”：主检出停在别的分支时，带理由的那件能派、bypass.tsv 多一条，工人那份 brief.run.md 不带这一行；
#      同一项目不带的那件照样拦：叫醒第一句是停住的原因、直接给出该加的那一行、日志路径在后面；别的项目不受影响；泵自己环境里带来的 FAC_FACTORY_MISMATCH 不算；
#      改了任务书重新入队、没带这行的不沿用上一版的放行，带着的照放行
#      （负向核对：launch 不把理由带给 fac run，带理由的 bp1 也拦、第一段 a 红；摘掉 worker_brief，bp1 的 brief.run.md 里有“绕过：”，b 红；
#        launch 不摘泵环境里的 FAC_FACTORY_MISMATCH，bp3 的 bypass.tsv 多一行，f 红；放行不看任务书内容，bp1 改了没带行还放行，g 红）
rm -rf "$T/bp" "$T/bq" "$CF/leases"; git clone -q "$T/sp.git" "$T/bp"; git clone -q "$T/sp.git" "$T/bq"; mkdir -p "$T/bp/_tmp/factory" "$T/bq/_tmp/factory"; : > "$T/bp/_tmp/factory/.legacy-start"; : > "$T/bq/_tmp/factory/.legacy-start"; cd "$T/bp" || exit 2; git checkout -q -b side; echo '# side' >> .factory/config; git add .factory/config; git commit -qm side配置不同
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
cnt=$(grep -c '^派：pdup-medium' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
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
base=$(pump_settled); wait_pump_settled "$base"; w=$?
cnt=$(grep -c '^派：pcap' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
[ "$w" = 0 ] && [ "$cnt" = 1 ] && { [ -f .factory/queue/pcap1-slow/brief.md ] || [ -f .factory/queue/pcap2-slow/brief.md ]; }; b=$?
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
a=1; for i in $(seq 1 600); do kill -0 "$PUMPPID" 2>/dev/null || { a=0; break; }; sleep 0.5; done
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
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w=$?
stop_pump
[ $w = 0 ] && [ ! -e .factory/queue/ready.tsv ] && ! grep -q '双 YES' "$T/pump.out"; a=$?
python3 -c 'import json; sys=__import__("sys"); d=json.load(open(".factory/pump/state.json")); sys.exit(0 if not d.get("rounds",{}) and not d.get("verdicts",{}) else 1)'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·上一轮旧结论不算这一轮" $?
rm -rf .factory/queue .factory/pump _tmp/factory/stale-审查

# 38b. 返工途中上一轮审查才结束：旧 YES/NO 都不算新一轮；同名同文的审查任务书不被去掉，审查要重派第二次
#      （38b～38d 测的是主控手工返工那条老路，关掉自动返工跑：FAC_AUTO_REWORK=off。新缺省下泵自己等另一半、派返工，见 46 的情况表）
export FAC_AUTO_REWORK=off
mkdir -p .factory/queue/prace
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/prace/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/prace/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/prace/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
cp "$T/pump.out" "$T/prace1.out"
grep -q '^叫醒：验收 NO' "$T/prace1.out"; b=$?
qjob prace 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q "	prace" .factory/queue/ready.tsv 2>/dev/null' 240; c=$?
stop_pump
cnt=$(cat "$T/prace1.out" "$T/pump.out" 2>/dev/null | grep -c '^派：prace-审查'); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 2 ] && [ $d = 0 ]; ok "泵·返工途中旧评审结果不算，审查重派第二次" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-prace

# 38c. 旧审查在返工还没交时就先结束：也不能把上一轮 NO 叫醒/记一轮
mkdir -p .factory/queue/prearly
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/prearly/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/prearly/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/prearly/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 NO' "$T/pump.out"; b=$?
qjob prearly 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q "	prearly" .factory/queue/ready.tsv 2>/dev/null' 240; c=$?
stop_pump
cnt=$(grep -c '^派：prearly-审查' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
! grep -q '^叫醒：审查 NO' "$T/pump.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 1 ] && [ $d = 0 ] && [ $e = 0 ]; r=$?; [ $r = 0 ] || { echo "--38c $a$b$c cnt=$cnt $d$e--"; cat "$T/pump.out"; cat .factory/queue/ready.tsv 2>/dev/null; }
ok "泵·旧审查先于返工交活结束也不叫醒不记轮" $r
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-prearly

# 38d. 旧审查在两次泵之间的空档结束：返工已排队，泵重起先收旧结果也不能算新一轮
mkdir -p .factory/queue/pgap
printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pgap/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n## 照样要能用的\n没有收紧\n' > .factory/queue/pgap/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/pgap/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 NO' "$T/pump.out"; b=$?
qjob pgap 作者 zcode 0.5 ""
waitfor 'ls _tmp/factory/pgap-审查/out-*/rc >/dev/null 2>&1' 240   # 返工一排队旧审查就在空档里结束，不靠固定 sleep
start_pump
waitfor 'grep -q "	pgap" .factory/queue/ready.tsv 2>/dev/null' 240; c=$?
stop_pump
cnt=$(grep -c '^派：pgap-审查' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
! grep -q '^叫醒：审查 NO' "$T/pump.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 1 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·旧审查在起泵空档结束也不算新一轮" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-pgap _tmp/factory/pgap.gap
unset FAC_AUTO_REWORK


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

# 42y. NOT_VERIFIED：叫醒带原结论和 verdict 里没过的是哪一条；不写 verdict 才说没写出能认的结论；轮次不对不算数
mkacc() { mk "$1" "$1"; printf '{"t":"x","job":"%s","engine":"zcode","role":"作者","br":"factory-%s","ver":"x"}
' "$1" "$1" >> _tmp/factory/tally.jsonl; qjob "$1-验收" 验收 zcode 0.5 "需要：无界面"; }
mkacc pnv
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 NO' "$T/pump.out" && grep -q 'NOT_VERIFIED：下单走不通' "$T/pump.out" && ! grep -q '没写出能认的结论' "$T/pump.out" && [ "$(cut -f6 _tmp/factory/pnv-验收/accept.tsv)" = NOT_VERIFIED ]; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵派验收 NOT_VERIFIED：叫醒写原结论和没过的一条" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pnv-验收 _tmp/wt-pnv; git branch -qD factory/pnv 2>/dev/null || :
mkacc pnovd
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 判不了' "$T/pump.out" && grep -q '没写出能认的结论' "$T/pump.out" && [ "$(cut -f6 _tmp/factory/pnovd-验收/accept.tsv)" = INCONCLUSIVE ]; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵派验收没写 verdict：才说没写出能认的结论" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pnovd-验收 _tmp/wt-pnovd; git branch -qD factory/pnovd 2>/dev/null || :
mkacc wronground
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 判不了' "$T/pump.out" && grep -q '轮次不对' "$T/pump.out" && [ "$(cut -f6 _tmp/factory/wronground-验收/accept.tsv)" = INCONCLUSIVE ]; b=$?
python3 -c 'import json,sys; sys.exit(0 if json.load(open(".factory/pump/state.json")).get("verdicts",{}).get("wronground",{}).get("验收")!="YES" else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵派验收 verdict 轮次不对：不算数，不记 YES" $?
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

# 43. 没交结论：收工了报告里没有这一轮的结论，按环境失败换场所重派一次，不算一轮；第二次叫醒，说清哪台、缺什么（FAC_NOVERDICT_RETRY=off 退回“判不了算没过记一轮”）
qjob pinc 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：没交出结论第 2 次' "$T/pump.out" && grep -q 'zcode（' "$T/pump.out" && grep -q '缺：报告里没有“结论：”一行' "$T/pump.out"; b=$?
cnt=$(grep -c '^派：pinc（' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
python3 -c 'import json,sys; sys.exit(0 if "pinc" not in json.load(open(".factory/pump/state.json")).get("rounds",{}) else 1)'; c=$?
[ "$cnt" = 2 ]; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok "泵·没交结论：重派一次不算一轮，第二次叫醒说清哪台、缺什么（派了 $cnt 次）" $?
rm -rf .factory/queue .factory/pump "$CF/leases"
FAC_NOVERDICT_RETRY=off FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; qjob pinc2 审查 zcode 0.5 ""
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：审查 判不了' "$T/pump.out"; b=$?
python3 -c 'import json,sys; sys.exit(0 if json.load(open(".factory/pump/state.json")).get("rounds",{}).get("pinc2")==1 else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·没交结论退回老做法（FAC_NOVERDICT_RETRY=off）：判不了当没过叫醒、记一轮" $?
rm -rf .factory/queue .factory/pump

# 43b. 报告第一行写着别的轮的轮次（这一轮发的是 r1-*），末尾“结论：YES”：泵走 round_result 读结论，没交出这一轮的结论，重派一次，第二次叫醒说缺的是“轮次对不上”，不记 YES、不进待合并
qjob pround-审查 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?; stop_pump
grep -q '^叫醒：没交出结论第 2 次' "$T/pump.out" && grep -q '轮次和这一轮对不上' "$T/pump.out" && ! grep -q '双 YES' "$T/pump.out" && [ ! -s .factory/queue/ready.tsv ]; b=$?
cnt=$(grep -c '^派：pround-审查' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
python3 -c 'import json,sys; v=json.load(open(".factory/pump/state.json")).get("verdicts",{}).get("pround",{}); sys.exit(0 if v.get("审查")!="YES" else 1)'; c=$?
[ "$cnt" = 2 ]; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok "泵·报告写着别的轮的轮次：没交出这一轮的结论，重派一次后叫醒，不记 YES" $?
rm -rf .factory/queue .factory/pump

# 46. 泵接返工的情况表（scripts/pump_rework.py）：调度程序重启、工人中途被杀、同一轮两边几乎同时收工，都不重复派返工、不漏派。一格一条用例；
#     全用替身：finalize_one 直接调，read_outcome 换成假的，不起工人。（负向核对：FAC_AUTO_REWORK=off 时 B～J 全红，见 K 格和报告）
rework_cells="wait both_no yes_after_no no_after_yes crash_before crash_after crash_running round2 round3 shape off judge_only gen_accept single_yes no_verdict no_verdict_off event"
cat > "$T/rwcells.py" <<'PYR'
import copy, io, json, os, shutil, sys, time, contextlib
H, root, cell = sys.argv[1:4]
sys.path.insert(0, H + "/scripts")
import pump, pump_rework as rw
CELLS = {"wait": "A 一边 NO、另一半还在跑：等，不派、不记轮", "both_no": "B 另一半回来也是 NO：两边问题合成一份返工任务书，派一次、记一轮", "yes_after_no": "C 另一半回来是 YES：仍派返工（YES 那边没问题），YES 记着不丢",
         "no_after_yes": "D 两边几乎同时收工（YES 先收、NO 后收）：立刻派，只派一次", "crash_before": "E 记了决定、还没入队时被杀：重启补入队一次，再重启不重复", "crash_after": "F 入队后、没划掉时被杀：重启不重写、不再派",
         "crash_running": "G 重启时返工作者已在跑：不再入队", "round2": "H 第 2 轮没过：自动再派，任务书带前几轮的问题，原任务书不套娃", "round3": "I 第 3 轮没过：叫醒主控、不入队",
         "shape": "J 返工件：活名不变、类型：返工、回原作者那家、原任务书全文和上一轮报告位置都在，指纹和状态不丢", "off": "K FAC_AUTO_REWORK=off：NO 照旧通知主控，不要审查的件仍要两样 YES", "judge_only": "P 手工放的判件（没有作者任务书）：照旧通知主控",
         "gen_accept": "L 没放 accept.md：按模板加原任务书判据自动生成验收；风险不是无才生成审查；已放的照用；没判据不生成；FAC_AUTO_ACCEPT=off、FAC_AUTO_REVIEW=off 不生成", "single_yes": "M 不要审查的件：验收 YES 单独进待合并",
         "no_verdict": "N 没交结论：重派一次不算一轮、说清哪台缺什么；第二次叫醒", "no_verdict_off": "O FAC_NOVERDICT_RETRY=off：判不了照旧记一轮叫醒", "event": "Q --step 下自动返工只写通知事件，不叫醒、这轮接着走"}
print(CELLS[cell])
OUT, DISK, NOTES, CRASH = {}, {}, [], [""]
TH = ""
def save(root_, st_): DISK.update(copy.deepcopy(st_))
def note(root_, st_, job, reason, action): NOTES.append((job, reason))
def ctx(step=False): return rw.ctx_of(pump.emit, step, set(), pump.requeue_job, save, note)
real_enq = rw.enqueue
def enq(root_, job, text):
    if CRASH[0] == "before" and job == TH: raise RuntimeError("被杀：入队前")
    real_enq(root_, job, text)
    if CRASH[0] == "after" and job == TH: raise RuntimeError("被杀：入队后")
rw.enqueue = enq
pump.read_outcome = lambda root_, job, since=0, round_id="": OUT[job]
MAPV = {"YES": "VERIFIED", "NO": "NOT_VERIFIED"}
def acc_outcome(root_, job, info):   # 验收结论只认机器核过的台账（accept.tsv）：假的 read_outcome 里有结论就当台账写了，没交出结论就是没台账
    v = (OUT.get(job) or {}).get("verdict")
    if v not in MAPV:
        return None
    return {"record": {"evidence": os.path.join(root, "_tmp", "factory", job, "evidence")}, "verdict": MAPV[v], "mapped": v, "file": {"exists": True, "first": "", "round": "", "detail": "", "path": ""}}
pump.accept_outcome = acc_outcome
def qtext(job):
    p = rw.queue_brief(root, job); return open(p, encoding="utf-8").read() if os.path.isfile(p) else ""
READY = os.path.join(root, ".factory", "queue", "ready.tsv")
def fresh(name, review=True, risk="", engine_line=True, key=1000.0, bare=False, running=True):
    global TH; TH = name
    for d in (".factory/queue", ".factory/pump"): shutil.rmtree(os.path.join(root, d), ignore_errors=True)
    for j in (name, name + "-验收", name + "-审查"): shutil.rmtree(os.path.join(root, "_tmp/factory", j), ignore_errors=True)
    t = "角色：作者\n" + ("引擎：zcode\n" if engine_line else "") + "资源：cpu=1 mem=1\n" + ("风险：" + risk + "\n" if risk else "") + "# 任务\n"
    if not bare: t += "## 要做（列全）\n1. 做 A\n\n## 判据\n- A 能跑\n"
    fd = os.path.join(root, "_tmp/factory", name); os.makedirs(fd); open(fd + "/brief.md", "w", encoding="utf-8").write(t)
    st = {"inflight": {}, "author_done": {name: key}, "author_engine": {name: "zcode"}, "done_briefs": {name: "指纹"}, "verdicts": {}, "rounds": {}, "env_retries": {}, "judges": {name: ["验收", "审查"] if review else ["验收"]}}
    for role in rw.ROLES:
        d = os.path.join(root, "_tmp/factory", name + rw.SUFFIX[role]); os.makedirs(d); open(d + "/brief.md", "w", encoding="utf-8").write("角色：" + role + "\n")
        if running and (review or role == "验收"): judge(st, name + rw.SUFFIX[role], role, key)
    return st
def judge(st, j, role, key=1000.0, engine="devin", place=""):
    st["inflight"][j] = {"pid": 0, "engine": engine, "place": place, "role": role, "started": time.time(), "log_offset": 0, "brief_hash": "h" + j, "author_done_at_start": key}
def report(j, text, verdict):
    d = os.path.join(root, "_tmp/factory", j, "out-" + j); os.makedirs(d, exist_ok=True)
    open(os.path.join(d, "stdout.txt"), "w", encoding="utf-8").write(text); OUT[j] = {"rc": 0, "verdict": verdict, "quota": False, "fresh": True, "out": d}
def run(st, j, step=False):
    try:
        with contextlib.redirect_stdout(io.StringIO()) as cap:
            pump.finalize_one(root, st, j, {}, step_mode=step)
        return None, cap.getvalue()
    except pump.Wake as w:
        return w, ""
def runv(st, j, text, verdict, step=False):
    report(j, text, verdict); return run(st, j, step)
def author_again(st, name, key):   # 返工作者又交了一轮：泵派它时写进结果目录的就是返工件，队列里那份出队
    open(os.path.join(root, "_tmp/factory", name, "brief.md"), "w", encoding="utf-8").write(qtext(name))
    shutil.rmtree(os.path.dirname(rw.queue_brief(root, name))); st["author_done"][name] = key; st["verdicts"].pop(name, None); judge(st, name + "-验收", "验收", key)
def author_done(st, name):
    judge(st, name, "作者", st["author_done"][name], engine="zcode"); OUT[name] = {"rc": 0, "verdict": "", "quota": False, "fresh": True, "out": os.path.join(root, "_tmp/factory", name, "out-zcode")}
    return run(st, name)
NO_A = "结论：NO\n[阻断] a.py:3 保存时丢字段。复现：存一次再看。怎样算改好：保存后字段还在\n[低] a.py:9 名字拼错\n"
NO_R = "结论：NO\n[中] b.py:12 没判空 → 崩。怎样算改好：空值返回 0\n"
YES = "结论：YES\n"
def ready_has(name): return os.path.isfile(READY) and name in open(READY, encoding="utf-8").read()

if cell == "wait":
    st = fresh("ra"); w, o = runv(st, "ra-验收", NO_A, "NO")
    assert not w and not qtext("ra") and "ra" not in st["rounds"] and "等 ra-审查" in o and st["rework"]["ra"]["parts"]["验收"]["verdict"] == "NO"
elif cell == "both_no":
    st = fresh("rb"); w, o = runv(st, "rb-验收", NO_A, "NO"); assert not w and not qtext("rb")
    w, o = runv(st, "rb-审查", NO_R, "NO"); t = qtext("rb")
    assert not w and t and st["rounds"]["rb"] == 1 and "a.py:3" in t and "b.py:12" in t and "自动返工" in o and "rb" not in st["rework"]
elif cell == "yes_after_no":
    st = fresh("rc"); runv(st, "rc-验收", NO_A, "NO"); w, o = runv(st, "rc-审查", YES, "YES"); t = qtext("rc")
    assert not w and t and "a.py:3" in t and st["rounds"]["rc"] == 1 and st["verdicts"]["rc"] == {"审查": "YES"} and not ready_has("rc")
elif cell == "no_after_yes":
    st = fresh("rd"); runv(st, "rd-审查", YES, "YES"); assert not qtext("rd"); w, o = runv(st, "rd-验收", NO_A, "NO")
    assert not w and qtext("rd") and st["rounds"]["rd"] == 1 and not ready_has("rd")
elif cell == "crash_before":
    st = fresh("re"); runv(st, "re-验收", NO_A, "NO"); CRASH[0] = "before"
    try:
        runv(st, "re-审查", NO_R, "NO"); sys.exit("没被杀")
    except RuntimeError:
        pass
    CRASH[0] = ""
    on_disk = json.load(open(os.path.join(root, ".factory/pump/state.json"), encoding="utf-8"))   # 被杀那一刻盘上的状态
    assert not qtext("re") and on_disk["rounds"]["re"] == 1 and on_disk["rework"]["re"]["state"] == "todo"
    st2 = on_disk; rw.handoff(root, st2, ctx())
    assert qtext("re") and st2["rounds"]["re"] == 1 and st2["rework_done"]["re"] == 1000.0 and "re" not in st2["rework"]
    first = qtext("re"); rw.handoff(root, st2, ctx()); assert qtext("re") == first and st2["rounds"]["re"] == 1
elif cell == "crash_after":
    st = fresh("rf"); runv(st, "rf-验收", NO_A, "NO"); CRASH[0] = "after"
    try:
        runv(st, "rf-审查", NO_R, "NO"); sys.exit("没被杀")
    except RuntimeError:
        pass
    CRASH[0] = ""
    assert qtext("rf")
    first = qtext("rf"); st2 = json.load(open(os.path.join(root, ".factory/pump/state.json"), encoding="utf-8")); assert st2["rework"]["rf"]["state"] == "todo"
    rw.handoff(root, st2, ctx())
    assert qtext("rf") == first and "rf" not in st2["rework"] and st2["rounds"]["rf"] == 1
elif cell == "crash_running":
    st = fresh("rg"); runv(st, "rg-验收", NO_A, "NO"); runv(st, "rg-审查", NO_R, "NO"); assert qtext("rg")
    st2 = copy.deepcopy(st); shutil.rmtree(os.path.dirname(rw.queue_brief(root, "rg"))); judge(st2, "rg", "作者", engine="zcode")
    st2["rework"]["rg"] = {"key": 1000.0, "state": "todo", "round": 1, "file": os.path.join(root, "_tmp/factory/rg/rework-1.md"), "parts": {}}
    rw.handoff(root, st2, ctx()); assert not qtext("rg") and "rg" not in st2["rework"] and st2["rounds"]["rg"] == 1
elif cell == "round2":
    st = fresh("rh"); runv(st, "rh-验收", NO_A, "NO"); runv(st, "rh-审查", NO_R, "NO"); author_again(st, "rh", 2000.0)
    w, o = runv(st, "rh-验收", NO_A, "NO"); t = qtext("rh")
    assert not w and t and st["rounds"]["rh"] == 2 and "类型：返工（第 2 轮）" in t and "前几轮的问题" in t and "第 1 轮 审查" in t and t.count("# 任务") == 1 and t.count(rw.REWORK_MARK) == 1
elif cell == "round3":
    st = fresh("ri", review=False); st["rounds"]["ri"] = 2; w, o = runv(st, "ri-验收", NO_A, "NO")
    assert w and w.reason == "第 3 轮还不过" and not qtext("ri") and st["rounds"]["ri"] == 3 and "a.py:3" in w.action and "ri" not in st["rework"]
elif cell == "shape":
    st = fresh("rj", engine_line=False); runv(st, "rj-验收", NO_A, "NO"); runv(st, "rj-审查", NO_R, "NO"); t = qtext("rj")
    assert pump.thing_of("rj") == "rj" and t.startswith("角色：作者\n引擎：zcode\n类型：返工（第 1 轮）\n资源：cpu=1 mem=1\n") and "上一轮作者报告：_tmp/factory/rj/" in t
    assert "验收 判了 NO（devin；报告全文：_tmp/factory/rj-验收/" in t and "1. [阻断] a.py:3" in t and t.split(rw.REWORK_MARK)[1].lstrip("\n").startswith("# 任务\n") and t.index("角色：作者") < t.index("# 返工") and "## 判据\n- A 能跑" in t
    assert st["done_briefs"]["rj"] == "指纹" and st["author_done"]["rj"] == 1000.0 and st["author_engine"]["rj"] == "zcode"
elif cell == "off":
    os.environ["FAC_AUTO_REWORK"] = "off"
    try:
        st = fresh("rk"); w, o = runv(st, "rk-验收", NO_A, "NO"); assert w and w.reason == "验收 NO" and not qtext("rk") and st["rounds"]["rk"] == 1
        st = fresh("rk2", review=False); w, o = runv(st, "rk2-验收", YES, "YES"); assert not w and not ready_has("rk2")
    finally:
        os.environ.pop("FAC_AUTO_REWORK")
elif cell == "judge_only":
    st = fresh("rp"); shutil.rmtree(os.path.join(root, "_tmp/factory/rp")); w, o = runv(st, "rp-审查", NO_R, "NO")
    assert w and w.reason == "审查 NO" and not qtext("rp")
elif cell == "gen_accept":
    st = fresh("rl", running=False); w, o = author_done(st, "rl"); ta = qtext("rl-验收")
    assert not w and ta.startswith("角色：验收\n资源：cpu=1 mem=1\n类型：单件验收\n") and "## 判据\n- A 能跑" in ta and "_tmp/wt-rl" in ta and "验收 自动生成" in o and not qtext("rl-审查") and st["judges"]["rl"] == ["验收"]
    pa = rw.queue_brief(root, "rl-验收"); assert not pump.parse_brief(pa)["errors"] and not pump.parse_brief(pa)["engine"] and "> 引擎：zcode" in ta and "\n引擎：zcode" not in ta   # 嵌原任务书不能顶格：不然角色/资源重复、验收被钉回作者那家
    st = fresh("rl2", risk="数据", running=False); w, o = author_done(st, "rl2"); tr = qtext("rl2-审查")
    assert tr.startswith("角色：审查\n") and "重点：数据" in tr and qtext("rl2-验收") and st["judges"]["rl2"] == ["验收", "审查"] and "验收、审查 自动生成" in o
    pr = rw.queue_brief(root, "rl2-审查"); assert not pump.parse_brief(pr)["errors"] and not pump.parse_brief(pr)["engine"] and "> 引擎：zcode" in tr and "\n引擎：zcode" not in tr   # 风险件自动审查同一条嵌入规矩
    st = fresh("rl3", running=False); os.makedirs(rw.queue_brief(root, "rl3").rsplit("/", 1)[0]); open(rw.queue_brief(root, "rl3").replace("brief.md", "accept.md"), "w", encoding="utf-8").write("# 自写的\n")
    w, o = author_done(st, "rl3"); assert "# 自写的" in qtext("rl3-验收") and "自动生成" not in o and qtext("rl3-验收").startswith("角色：验收\n")
    st = fresh("rl4", bare=True, running=False); w, o = author_done(st, "rl4"); assert not qtext("rl4-验收") and "不接下一步" in o
    os.environ["FAC_AUTO_ACCEPT"] = "off"
    try:
        st = fresh("rl5", risk="数据", running=False); w, o = author_done(st, "rl5"); assert not qtext("rl5-验收") and qtext("rl5-审查") and st["judges"]["rl5"] == ["审查"]
        os.environ["FAC_AUTO_REVIEW"] = "off"
        st = fresh("rl6", risk="数据", running=False); w, o = author_done(st, "rl6"); assert not qtext("rl6-验收") and not qtext("rl6-审查") and st["judges"]["rl6"] == []
        os.environ.pop("FAC_AUTO_REVIEW")
    finally:
        os.environ.pop("FAC_AUTO_ACCEPT")
elif cell == "single_yes":
    st = fresh("rm", review=False); w, o = runv(st, "rm-验收", YES, "YES"); assert not w and ready_has("rm") and "不要审查" in o
elif cell == "no_verdict":
    st = fresh("rn", review=False); st["inflight"]["rn-验收"]["place"] = "fh"; w, o = runv(st, "rn-验收", "报告\n没有结论\n", "")
    assert not w and qtext("rn-验收") and st["noverdict"]["rn-验收"]["n"] == 1 and "rn" not in st["rounds"] and "devin（fh）；缺：报告里没有“结论：”一行" in o and not qtext("rn")
    judge(st, "rn-验收", "验收"); st["inflight"]["rn-验收"]["place"] = "fh"; w, o = runv(st, "rn-验收", "报告\n", "")
    assert w and w.reason == "没交出结论第 2 次" and "devin（fh）" in w.action and "缺：" in w.action and "rn" not in st["rounds"]
elif cell == "no_verdict_off":
    os.environ["FAC_NOVERDICT_RETRY"] = "off"
    try:
        st = fresh("ro", review=False); w, o = runv(st, "ro-验收", "报告\n", ""); assert w and w.reason == "验收 判不了" and st["rounds"]["ro"] == 1
    finally:
        os.environ.pop("FAC_NOVERDICT_RETRY")
elif cell == "event":
    st = fresh("rs"); w, o = runv(st, "rs-验收", NO_A, "NO", True); w2, o2 = runv(st, "rs-审查", NO_R, "NO", True)
    ev = open(os.path.join(root, ".factory/pump/events.jsonl"), encoding="utf-8").read()
    assert not w and not w2 and qtext("rs") and '"reason": "自动返工"' in ev and '"job": "rs"' in ev and "NO" not in ev
PYR
for c in $rework_cells; do   # heredoc 先落成文件再跑：命令替换里套长 heredoc，bash 5.1 的 -n 会认错引号
  out="$(python3 "$T/rwcells.py" "$H" "$PWD" "$c" 2>&1)"; rc=$?
  ok "泵·返工·$(printf '%s\n' "$out" | head -1)" $rc
  [ $rc -ne 0 ] && { printf '%s\n' "$out" | tail -6; } || :
done
rm -rf .factory/queue .factory/pump _tmp/factory/r[a-s] _tmp/factory/r[a-s]-验收 _tmp/factory/r[a-s]-审查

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

# 公开仓库和本机配置的边界：本机登记过的机器名、ssh 地址、会话号，不许出现在仓库跟踪的文件里（CI 上没有本机登记，自然过）
RH="$(python3 -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"; RC="$RH/.config/factory"
pw="$( { cat "$RC/hosts" "$RC/places" 2>/dev/null | grep -v '^#' | awk '{print $1; print $2; print $3}' | tr ',' '\n'
  for h in $(cat "$RC/hosts" "$RC/places" 2>/dev/null | grep -v '^#' | awk '{print $1; print $3}'); do ssh -G "$h" 2>/dev/null | awk '$1=="hostname"||$1=="user"{print $2}'; done; } | grep -E '.{6,}' | grep -vxE 'devin|zcode|local|host|shared|batch|colab|kaggle|ubuntu|root|localhost|[a-z-]+=[a-z]+' | sort -u)"
hit=""; [ -n "$pw" ] && hit="$(git -C "$H" grep -nIF -f <(printf '%s\n' "$pw") -- . 2>/dev/null | head -3)"
[ -z "$hit" ] || echo "$hit" | sed 's/^/    /'; [ -z "$hit" ]; ok "仓库里没有本机登记的机器名、地址、会话号" $?

# README 不写自检项数：每加一条用例就得改两份 README，各分支一起改必冲突（巡园台账新9）。项数只在自检输出里
! grep -qE '[0-9]+ 项全过|All [0-9]+ checks' "$H/README.md" "$H/README.en.md"; ok "README 不写自检项数，项数只看自检输出" $?
shims1="$(command -v npm);$(command -v curl);$(command -v ssh)"
[ "$shims0" = "$T/bin/npm;$T/bin/curl;$T/bin/ssh" ] && [ "$shims1" = "$shims0" ]; ok "自检全程 PATH 上的 npm/curl/ssh 都是替身" $?
