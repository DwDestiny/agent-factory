echo "== 泵（后片：收口回归与生成检查；全在本机假工人，不连真机器）"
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
  *pdrip*-验收) [ -e "$(dirname "$out")/linger-once" ] || { : > "$(dirname "$out")/linger-once"; sleep 2; } ;;   # 第一轮结果都写好了人还没退：留给 --drop 取消这一轮（第二轮照常马上退）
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
  *slow*) sleep 1 ;;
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
#     （负向核对：pump 不睡到重置点，pwaitq 要等满 60 秒兜底才派，“重置后 30 秒内”红；say_waiting 每轮都打，“只打一次”红）
#     重置点放在 18 秒后、收尾限 30 秒：留足泵启动（巡园 57 实机 macos-latest 3/4 上启动 bash "$F" pump 超过 8 秒，
#     放 8 秒时重置时间刚启动就过期、漏打等待行报 111010 抖动；放 2 秒更是一启动就过期）；
#     慢速 macOS runner 上一轮派出加收尾实测 13 秒上下，30 秒仍留足（退化成睡满 60 秒兜底：重置点后还要再等 42 秒加收尾，照红）
rm -rf .factory/queue .factory/pump _tmp/factory/pwaitq _tmp/wt-pwaitq; mkdir -p .factory/queue/pwaitq "$HOME/.config/factory/quota"
printf '角色：调研\n引擎：zcode 只有那家能做\n资源：cpu=0.5 mem=1\n\n# 任务\n' > .factory/queue/pwaitq/brief.md
pres="$(python3 - "$HOME/.config/factory/quota/zcode.json" <<'PYQW'
import datetime, json, sys, time
reset = int(time.time()) + 18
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
[ $(( te - pres )) -le 30 ]; e=$?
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

# 45b. engines() / engine() 只收普通文件：本机 engines/ 下混进可读可执行目录（Python 落下的 __pycache__）不列成工人、不当启动脚本，真启动脚本照旧列出（巡园 57、验收 F4）
#      fac agents use <目录> 拒绝：退非 0、不写 config；配置里已经写着这个目录名（老版本写进去的）fac agents 也不把它列成可用
#      （负向核对：engines() 两处循环拿掉 [ -f "$f" ]，__pycache__ 进 fac agents 的工人表，红；
#        engine() 拿掉 [ -f "$d/$1" ]，use 退 0、config 多出 FAC_ENGINES=__pycache__、agents 表里 __pycache__ 可用，红）
save_engines="$FAC_ENGINES"; unset FAC_ENGINES   # FAC_ENGINES 设了就不扫目录，这里要让它扫
mkdir -p "$CF/engines/__pycache__"; chmod 755 "$CF/engines/__pycache__"
ag="$(bash "$F" agents 2>/dev/null)"; ga=$?
has "$ag" '__pycache__'; gb=$?   # 期望没出现（grep 退 1）
printf '%s\n' "$ag" | grep -q '^zcode：'; gc=$?   # 期望本机真启动脚本 zcode 照旧列成一行
# fac agents use __pycache__：拒（退非 0），config 没被写（先备份、清掉，跑完对一下再恢复）
[ -f "$CF/config" ] && cp "$CF/config" "$T/config.45b"; rm -f "$CF/config"
bash "$F" agents use __pycache__ >/dev/null 2>&1; gd=$?   # 期望非 0
[ -e "$CF/config" ]; ge=$?   # 期望 config 没被建出来（退 1）
if [ -f "$T/config.45b" ]; then mv "$T/config.45b" "$CF/config"; else rm -f "$CF/config"; fi
# 配置里已经写着这个目录名：fac agents 那一行不是“可用”（engine() 不认目录）
ag2="$(FAC_ENGINES=__pycache__ bash "$F" agents 2>/dev/null)"
gf="$(printf '%s\n' "$ag2" | grep -cE '^__pycache__：[[:space:]]*可用')"; [ "$gf" = 0 ] && [ -n "$ag2" ]; gf=$?   # 期望 0 行可用
rm -rf "$CF/engines/__pycache__"
export FAC_ENGINES="$save_engines"
[ $ga = 0 ] && [ $gb = 1 ] && [ $gc = 0 ] && [ $gd != 0 ] && [ $ge = 1 ] && [ $gf = 0 ]; ok "泵·engines()/engine() 只收普通文件：本机 engines/ 下可执行目录 __pycache__ 不列成工人（fac agents），fac agents use 拒绝退非 0 且不写 config，配置里写着它也不列成可用，真启动脚本照旧列出 $ga$gb$gc$gd$ge$gf" $?

# 45b②. proto_store / places 找启动脚本也只认普通文件：本机 engines/ 下有可执行目录 __pycache__ 时，不算默认启用的工人、不当启动脚本、不列成本机自己加的工人（验收 F2）
#      （负向核对：proto_store._default_enabled_worker_ids 的 isfile 拿掉，第一条红；places._engine_file 的 isfile 拿掉，第二条红；
#        places.own_workers 第 2112 行的 isfile 拿掉，ocdir 那条红——光有 __pycache__ 目录不够：cli_of() 读不到脚本头、认不出命令，
#        本来就被 c != n 挡掉，撤了也绿。所以再搭一个“命令认得出”的目录：CF/engines/ocdir 是目录，夹具脚本目录 here45b/engines/ocdir
#        是写着“# 用的命令：zcode”的脚本，把 places.HERE 指过去，isfile 在就不列、拿掉就列成 ocdir → zcode）
mkdir -p "$CF/engines/__pycache__" "$T/here45b/engines"; chmod 755 "$CF/engines/__pycache__"
printf '#!/bin/sh\n# 用的命令：opencode\necho ocpi\n' > "$CF/engines/ocpi"; chmod 755 "$CF/engines/ocpi"   # 真的本机工人：要照旧列出
mkdir -p "$CF/engines/ocdir"; chmod 755 "$CF/engines/ocdir"
printf '#!/bin/sh\n# 用的命令：zcode\n' > "$T/here45b/engines/ocdir"; chmod 755 "$T/here45b/engines/ocdir"
FAC_HOME="$CF" python3 - "$H" "$T/here45b" > "$T/eng.out" 2>&1 <<'PYENG'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import places, proto_store
ids = proto_store._default_enabled_worker_ids()
assert "__pycache__" not in ids and "zcode" in ids, ("默认启用的工人里有目录 __pycache__，或少了真脚本 zcode", ids)
assert places._engine_file("__pycache__") is None, "目录 __pycache__ 被当成启动脚本"
assert places._engine_file("zcode"), "夹具：真脚本 zcode 要找得到"
own = places.own_workers()
assert "__pycache__" not in own, ("目录 __pycache__ 被算成本机自己加的工人", own)
assert own.get("ocpi") == "opencode", ("夹具：真的本机工人 ocpi 要列出", own)
here0, places.HERE = places.HERE, sys.argv[2]   # 仓库随带脚本目录指到夹具：这里有一份和目录同名的带头脚本
own = places.own_workers()
places.HERE = here0
assert "ocdir" not in own, ("目录 ocdir 被算成本机自己加的工人（命令认得出来的目录，isfile 拿掉就会漏）", own)
print("ENGOK")
PYENG
gg=$?
grep -q ENGOK "$T/eng.out" && [ $gg = 0 ]; gg=$?
[ $gg = 0 ] || { echo "--45b② proto_store/places 只认普通文件--"; tail -6 "$T/eng.out"; }
rm -rf "$CF/engines/__pycache__" "$CF/engines/ocpi" "$CF/engines/ocdir" "$T/here45b"
ok "泵·proto_store/places 找启动脚本只认普通文件：本机 engines/ 下可执行目录 __pycache__ 不算默认启用的工人、不当启动脚本、不列成本机自己加的工人（命令认得出来的目录也不列），真脚本 zcode、ocpi 照旧" $gg

# 45c. CI 等待上限罩得住分片超时加排队：pump.CI_WAIT_S ≥ 3600，且严格大于 check.yml 里最长的 timeout-minutes×60+600（巡园 57）
#      （负向核对：CI_WAIT_S 改回 2400 两条都红；check.yml 分片 timeout-minutes 调到 50 以上，第二条红）
python3 - "$H" <<'PYCIW' > "$T/ciw.out" 2>&1
import os, re, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
mins = [float(x) for x in re.findall(r"^\s*timeout-minutes:\s*([0-9.]+)",
         open(os.path.join(sys.argv[1], ".github", "workflows", "check.yml"), encoding="utf-8").read(), re.M)]
assert mins, "check.yml 里没找到 timeout-minutes"
need = max(mins) * 60 + 600   # 一趟最长跑多久（取最长的那个作业）再加 10 分钟排队余量
assert pump.CI_WAIT_S >= 3600, ("CI_WAIT_S 不到 3600", pump.CI_WAIT_S)
assert pump.CI_WAIT_S > need, ("CI_WAIT_S 罩不住分片超时加排队余量", pump.CI_WAIT_S, need)
print("CIWOK", int(pump.CI_WAIT_S), int(need))
PYCIW
ciw_rc=$?; ciw_out="$(cat "$T/ciw.out")"
case "$ciw_out" in *CIWOK*) ciw_ok=0;; (*) ciw_ok=1;; esac
ciw_w="${ciw_out#CIWOK }"; ciw_n="${ciw_w#* }"; ciw_w="${ciw_w%% *}"   # CIWOK <pump.CI_WAIT_S> <下限>
[ "$ciw_rc$ciw_ok" = 00 ] || { echo "--45c CI_WAIT_S--"; printf '%s\n' "$ciw_out" | tail -8; }
ok "泵·CI 等待上限罩得住分片超时加排队：pump.CI_WAIT_S ≥ 3600 且严格大于 check.yml 最长 timeout-minutes×60+600（CI_WAIT_S=${ciw_w} 秒，下限 ${ciw_n} 秒）" $(( ciw_rc | ciw_ok ))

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
# 46c. 新13/44：重跑 CI 前上一轮非空 result.json / ci.log / check.log / stdout.txt / rc / round 同批归档进 out-ci/old/（日志内容完整保留，
#      归档结果表里指向 out-ci/ci.log 的字段改指真实归档文件；当前 result.json 只反映第二轮）；归档目标被文件占住（权限/形状异常）不崩溃，当前路径照常清理
ciout="$ciroot/_tmp/factory/cij-ci/out-ci"
rm -rf "$ciout"
printf '301 completed failure\n' > "$cigh/list.txt"; printf 'selfcheck failure ran\n' > "$cigh/jobs.txt"
: > "$cigh/rerun.log"
cirun cij; c8=$?; ci8="$(cires cij)"
case "$ci8" in FAIL*) c8a=0;; (*) c8a=1;; esac
printf '上轮本地检查日志\n' > "$ciout/check.log"
cp "$ciout/result.json" "$T/ci-round1-result.json"; cp "$ciout/ci.log" "$T/ci-round1-ci.log"; cp "$ciout/check.log" "$T/ci-round1-check.log"
cp "$ciout/stdout.txt" "$T/ci-round1-stdout.txt"; cp "$ciout/rc" "$T/ci-round1-rc"; cp "$ciout/round" "$T/ci-round1-round"
printf '301 completed success\n' > "$cigh/list.txt"; printf 'selfcheck success ran\n' > "$cigh/jobs.txt"
cirun cij; c9=$?; ci9="$(cires cij)"
case "$ci9" in PASS*) c9a=0;; (*) c9a=1;; esac
old="$ciout/old"
oldres="$(ls "$old" 2>/dev/null | grep -- '-result.json$' | head -1)"
oldci="$(ls "$old" 2>/dev/null | grep -- '-ci.log$' | head -1)"
oldchk="$(ls "$old" 2>/dev/null | grep -- '-check.log$' | head -1)"
oldout="$(ls "$old" 2>/dev/null | grep -- '-stdout.txt$' | head -1)"
oldrc="$(ls "$old" 2>/dev/null | grep -- '-rc$' | head -1)"
oldround="$(ls "$old" 2>/dev/null | grep -- '-round$' | head -1)"
prefix="${oldres%-result.json}"
python3 - "$old/$oldres" "$T/ci-round1-result.json" "$oldci" <<'PYCIARCH' >/dev/null 2>&1
import json, sys
arch = json.load(open(sys.argv[1], encoding="utf-8"))
orig = json.load(open(sys.argv[2], encoding="utf-8"))
new = "out-ci/old/" + sys.argv[3]
def rw(x):
    if isinstance(x, dict):
        return {k: rw(v) for k, v in x.items()}
    if isinstance(x, list):
        return [rw(v) for v in x]
    return x.replace("out-ci/ci.log", new) if isinstance(x, str) else x
assert arch == rw(orig), (arch, rw(orig))
PYCIARCH
cpc=$?
[ -n "$oldres" ] && [ "$oldci" = "$prefix-ci.log" ] && [ "$oldchk" = "$prefix-check.log" ] && [ "$oldout" = "$prefix-stdout.txt" ] && [ "$oldrc" = "$prefix-rc" ] && [ "$oldround" = "$prefix-round" ] && cmp -s "$old/$oldci" "$T/ci-round1-ci.log" && cmp -s "$old/$oldchk" "$T/ci-round1-check.log" && cmp -s "$old/$oldout" "$T/ci-round1-stdout.txt" && cmp -s "$old/$oldrc" "$T/ci-round1-rc" && cmp -s "$old/$oldround" "$T/ci-round1-round" && [ ! -e "$ciout/ci.log" ] && [ ! -e "$ciout/check.log" ] && grep -q '"status":"PASS"' "$ciout/result.json" && ! grep -q '"status":"FAIL"' "$ciout/result.json" && [ "$cpc" = 0 ]; c10=$?
rm -rf "$ciout"; mkdir -p "$ciout"; printf '旧表\n' > "$ciout/result.json"; printf '旧日志\n' > "$ciout/ci.log"; printf '占住归档路径\n' > "$ciout/old"
cirun cij; c11=$?; ci10="$(cires cij)"
case "$ci10" in PASS*) c11a=0;; (*) c11a=1;; esac
[ -f "$ciout/old" ] && [ ! -e "$ciout/ci.log" ] && [ ! -e "$ciout/check.log" ]; c12=$?
[ "$c8$c8a$c9$c9a$c10$c11$c11a$c12" = 00000000 ]; r=$?
[ $r = 0 ] || { echo "--46c c8=$c8 c8a=$c8a c9=$c9 c9a=$c9a c10=$c10 cpc=$cpc c11=$c11 c11a=$c11a c12=$c12 ci8=$ci8 ci9=$ci9 ci10=$ci10--"; ls -la "$ciout" "$old" 2>/dev/null; }
ok "新13/44：重跑 CI 前上一轮非空 result.json/ci.log/check.log/stdout.txt/rc/round 同批归档进 out-ci/old/，归档结果表日志指针改真实路径，当前 result.json 只认第二轮；归档路径异常降级不崩、当前日志照常清理" $r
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

# 52. CI 归档收口：第二轮 CI 中途被杀（等同 --drop 打断）时，顶层 stdout.txt 是本轮占位并指向真实归档日志；
#     上一轮 result.json/stdout.txt/rc/round/ci.log/check.log 同批进 old/，归档结果表里的 out-ci/ci.log、out-ci/check.log 全部改指真实存在文件；
#     只改完整的路径段：前缀相同却是别的文件的 out-ci/ci.log.bak（结果表里的字段、磁盘上的文件）原样保留
#     （负向核对：_rewrite_ci_log_refs 改回子串 str.replace，backup 字段被改成 out-ci/old/<ts>-ci.log.bak，bak 断言红）
ciarc_out="$(python3 - "$H" "$T" <<'PYCIARC' 2>&1
import json, os, re, shutil, subprocess, sys, tempfile, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
root = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    def git(*a, cwd=None):
        return subprocess.run(["git", "-C", cwd or root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a), capture_output=True, text=True)
    git("init", "-q")
    open(os.path.join(root, "a"), "w").write("1")
    git("add", "a"); git("commit", "-qm", "init")
    os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
    open(os.path.join(root, ".factory", "config"), "w").write("FAC_UI=no\nFAC_CHECK=sleep 2\n")
    thing = "ciarc"
    wt = os.path.join(root, "_tmp", "wt-" + thing)
    os.makedirs(os.path.dirname(wt), exist_ok=True)
    r = git("worktree", "add", "-q", "-b", "factory/" + thing, wt, "HEAD")
    assert r.returncode == 0, r.stderr
    job = thing + "-ci"
    out = os.path.join(root, "_tmp", "factory", job, "out-ci")
    os.makedirs(out, exist_ok=True)
    rel = "_tmp/factory/%s/out-ci" % job
    bak_text = "上一轮 CI 日志的备份\n"
    res = {"v": 1, "status": "FAIL", "why": "失败日志：%s/ci.log" % rel,
           "notes": "日志在 %s/check.log" % rel, "log": "%s/ci.log" % rel, "evidence": "%s/ci.log" % rel,
           "backup": "%s/ci.log.bak" % rel}   # 和本轮日志前缀相同、却是别的文件：改指针时不许碰
    open(os.path.join(out, "result.json"), "w", encoding="utf-8").write(json.dumps(res, ensure_ascii=False) + "\n")
    for name, data in [("ci.log", "第一轮 CI 日志\n"), ("check.log", "第一轮本地检查\n"), ("stdout.txt", "第一轮输出\n"), ("rc", "1\n"), ("round", "ci-oldround\n")]:
        open(os.path.join(out, name), "w", encoding="utf-8").write(data)
    open(os.path.join(out, "ci.log.bak"), "w", encoding="utf-8").write(bak_text)
    proc = subprocess.Popen([sys.executable, os.path.join(H, "scripts", "pump.py"), "--ci", root, thing, "--root", root], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    deadline, txt = time.time() + 3, ""
    while time.time() < deadline:
        try:
            txt = open(os.path.join(out, "stdout.txt"), encoding="utf-8").read()
        except OSError:
            txt = ""
        if "本轮运行中" in txt and "上一轮日志已归档" in txt:
            break
        if proc.poll() is not None:
            break
        time.sleep(0.02)
    assert proc.poll() is None and "本轮运行中" in txt and "上一轮日志已归档" in txt, (proc.poll(), txt)
    proc.terminate()   # 只停自己刚起的这个 pump.py --ci；sleep 替身最多再多跑 2 秒，无输出、不写结果
    try:
        proc.wait(3)
    except subprocess.TimeoutExpired:
        proc.kill(); proc.wait()
    old = os.path.join(out, "old")
    names = os.listdir(old) if os.path.isdir(old) else []
    def pick(suf):
        hit = [x for x in names if x.endswith("-" + suf)]
        assert len(hit) == 1, (suf, names)
        return hit[0]
    ar_res, ar_ci, ar_chk = pick("result.json"), pick("ci.log"), pick("check.log")
    ar_out, ar_rc, ar_round = pick("stdout.txt"), pick("rc"), pick("round")
    def pref(fn, suf):
        return fn[:-len("-" + suf)]
    prefixes = {pref(x, suf) for x, suf in [(ar_res, "result.json"), (ar_ci, "ci.log"), (ar_chk, "check.log"), (ar_out, "stdout.txt"), (ar_rc, "rc"), (ar_round, "round")]}
    assert len(prefixes) == 1, prefixes
    arch = json.load(open(os.path.join(old, ar_res), encoding="utf-8"))
    # 完整的 out-ci/ci.log、out-ci/check.log 改指同批归档文件（相对 root 的真实路径）；out-ci/ci.log.bak 一个字不动
    assert arch["log"] == rel + "/old/" + ar_ci and arch["evidence"] == rel + "/old/" + ar_ci, arch   # 只换 out-ci/<日志> 那一段，前面的目录照旧
    assert arch["why"] == "失败日志：" + rel + "/old/" + ar_ci and arch["notes"] == "日志在 " + rel + "/old/" + ar_chk, arch
    assert arch["backup"] == res["backup"] and "out-ci/old/" not in arch["backup"], ("out-ci/ci.log.bak 被当成 out-ci/ci.log 改了", arch)
    assert open(os.path.join(out, "ci.log.bak"), encoding="utf-8").read() == bak_text, "磁盘上的 ci.log.bak 被动过"
    def strings(x):
        if isinstance(x, dict):
            for v in x.values():
                yield from strings(v)
        elif isinstance(x, list):
            for v in x:
                yield from strings(v)
        elif isinstance(x, str):
            yield x
    alltxt = "\n".join(strings(arch)) + "\n" + txt
    live = re.compile(r"(?<![A-Za-z0-9_\-])out-ci[\\/](?:ci|check)\.log(?![A-Za-z0-9_.\-/\\])")   # 完整的一个路径段才算还指着本轮：ci.log.bak 不算
    assert not live.search(alltxt), alltxt
    refs = []
    for s in list(strings(arch)) + [txt]:
        refs += re.findall(r"(?:_tmp/factory/[^\s、，。；]+?/)?out-ci/old/[^\s、，。；]+", s)
    assert refs, alltxt
    for ref in refs:
        p = ref if os.path.isabs(ref) else os.path.join(root, ref)
        assert os.path.isfile(p), (ref, p, alltxt)
    for name in ("result.json", "ci.log", "check.log", "rc", "round"):
        assert not os.path.exists(os.path.join(out, name)), name
    print("CIARCHOK")
finally:
    shutil.rmtree(root)
PYCIARC
)"
ciarc_rc=$?
case "$ciarc_out" in *CIARCHOK*) ciarc_ok=0;; (*) ciarc_ok=1;; esac
[ "$ciarc_rc$ciarc_ok" = 00 ] || { echo "--52 CI 归档收口--"; printf '%s\n' "$ciarc_out" | tail -30; }
ok "CI 归档收口：第二轮中途打断后顶层 stdout 是本轮占位且归档日志路径真实存在，六件同批归档、归档 result.json 不留 out-ci/ci.log/check.log 悬空指针" $(( ciarc_rc | ciarc_ok ))

# 53. FAC_AUTO_REWORK 默认 2 与五道硬护栏：
#     0/off/false 关、1 允许 1 轮、2/on/true 允许 2 轮、>2 钳位 2、非法告警退回默认 2、缺省 2；
#     默认 2 时第一轮失败自动入队第 1 轮、第 2 轮（不同错）仍自动入队；轮次到顶/同错连犯两轮/BLOCKED/ENV/判不了/
#     契约接口协议 goal.md schema 扩地盘越界 外部凭据 安全权限/删测试断言 任一触发立即停自动返工并升级主控 AI（不甩用户）；
#     每次决定记 events.jsonl 审计；自动返工交卷后照跑审查+验收+CI；返工书写明锁死原地盘与禁删测试断言；
#     显式设 FAC_AUTO_REWORK=0 测关闭路径 100% 保留原手动返工（不入队、不写 auto_rework 标记、提示不自动返工）
#     （负向核对：默认改回 0 / 不解析 2 / 少任一护栏 / 不写审计 / 返工书少护栏句，断言红）
arauto_out="$(python3 - "$H" "$T" <<'PYARAUTO' 2>&1
import contextlib, io, json, os, shutil, subprocess, sys, tempfile, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, pump_rework
root = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    def git(*a, cwd=None):
        return subprocess.run(["git", "-C", cwd or root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a), capture_output=True, text=True)
    git("init", "-q")
    open(os.path.join(root, "a"), "w").write("1")
    git("add", "a"); git("commit", "-qm", "init")
    os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
    open(os.path.join(root, ".factory", "config"), "w").write("FAC_UI=no\n")
    # 解析口径：默认 2；0/off/false 关；1 一轮；2/on/true 两轮；>2 钳位 2；非法告警退回 2
    for raw, want in ((None, 2), ("", 2), ("0", 0), ("off", 0), ("false", 0), ("1", 1), ("2", 2),
                      ("on", 2), ("true", 2), ("3", 2), ("99", 2)):
        got = pump_rework.auto_rework_rounds(raw)
        assert got == want, (raw, got, want)
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        assert pump_rework.auto_rework_rounds("bogus") == 2
        assert pump._auto_rework_rounds("bogus") == 2
    assert "警告" in err.getvalue() and "FAC_AUTO_REWORK" in err.getvalue(), err.getvalue()
    assert pump._auto_rework_enabled("") is True and pump._auto_rework_enabled("2") is True
    assert pump._auto_rework_enabled("1") is True and pump._auto_rework_enabled("0") is False
    # 五道护栏直接正反核对（can_auto_rework 布尔入口 + check_auto_rework 带原因）
    assert pump_rework.can_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["tests/test_a.py:12 断言失败"])
    assert pump_rework.can_auto_rework(max_rounds=2, rounds=1, statuses=["FAIL"], findings=["lint 未使用变量"], fail_sig="b", last_fail_sig="a")
    assert not pump_rework.can_auto_rework(max_rounds=2, rounds=2, statuses=["FAIL"], findings=["x"])
    for bad_status in ("BLOCKED", "ENV", "判不了"):
        ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL", bad_status], findings=["x"], audit=False)
        assert not ok and "主控" in why and bad_status in why, (bad_status, ok, why)
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], verdicts={"审查": "判不了"}, findings=["x"], audit=False)
    assert not ok and "判不了" in why, (ok, why)
    for word in ("契约", "接口协议", ".factory/goal.md", "schema", "扩地盘越界", "外部凭据", "安全权限"):
        ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["[中] 改动 " + word], audit=False)
        assert not ok and "主控" in why and "护栏②" in why, (word, ok, why)
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["x"], territory=["src/**"], files=["other/a.py"], audit=False)
    assert not ok and "扩地盘" in why, (ok, why)
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["x"], territory=["src/**"], files=["src/a.py"], audit=False)
    assert ok, why
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["tests/a.py:3 删除测试断言"], audit=False)
    assert not ok and "测试断言" in why, (ok, why)
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["x"], last_fail_sig="abc", fail_sig="abc", audit=False)
    assert not ok and "同错连犯两轮" in why and "换层" in why, (ok, why)
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["x"], last_fail_sig="abc", fail_sig="def", audit=False)
    assert ok, why
    # 审计：放行/升级都写 events.jsonl
    audit_root = tempfile.mkdtemp(dir=os.path.abspath(T))
    os.makedirs(os.path.join(audit_root, ".factory", "pump"))
    assert pump_rework.can_auto_rework(root=audit_root, thing="ja", max_rounds=2, rounds=0, statuses=["FAIL"], findings=["tests/a.py:1 断言失败"])
    assert not pump_rework.can_auto_rework(root=audit_root, thing="jb", max_rounds=2, rounds=0, statuses=["FAIL"], findings=["[中] 接口协议 变更"])
    evs = open(os.path.join(audit_root, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "自动返工" in evs and "自动返工升级" in evs and "主控技术决策" in evs, evs
    shutil.rmtree(audit_root, ignore_errors=True)

    def make_job(job):
        wt = os.path.join(root, "_tmp", "wt-" + job)
        os.makedirs(os.path.dirname(wt), exist_ok=True)
        r = git("worktree", "add", "-q", "-b", "factory/" + job, wt, "HEAD")
        assert r.returncode == 0, r.stderr
        fd = os.path.join(root, "_tmp", "factory", job)
        out = os.path.join(fd, "out-zcode")
        os.makedirs(out, exist_ok=True)
        return wt, fd, out
    def run_author(job, wt, fd, out, text, st):
        os.makedirs(fd, exist_ok=True)
        open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(text)
        open(os.path.join(out, "stdout.txt"), "w", encoding="utf-8").write("报告\n")
        open(os.path.join(out, "rc"), "w").write("0\n")
        now = time.time()
        os.utime(os.path.join(out, "rc"), (now, now))
        st.setdefault("inflight", {})[job] = {"pid": 0, "proc_start": "", "engine": "zcode", "role": "作者", "started": now - 0.5,
                                                "worktree": wt, "before_head": "", "log_offset": 0, "brief_hash": pump.brief_hash(text)}
        pump.finalize_one(root, st, job, {}, step_mode=True)
        return st["checks"][job]
    def fail_conclude(job, st, problem="审查问题：还不对"):
        plan = st["checks"][job]
        for step, x in plan["steps"].items():
            if x.get("status") == "":
                x["status"] = "PASS"; x["out"] = "/tmp/" + step
        plan["steps"]["审查"]["status"] = "FAIL"
        plan["steps"]["审查"]["why"] = problem
        plan["steps"]["审查"]["problems"] = [problem]
        buf = io.StringIO()
        try:
            with contextlib.redirect_stdout(buf):
                pump.conclude(root, st, job, True)
        except pump.Wake as w:
            buf.write("叫醒：{}：{}".format(w.reason, w.action))
        return buf.getvalue()
    os.environ.pop("FAC_AUTO_REWORK", None)
    open(os.path.join(root, ".factory", "config"), "w").write("FAC_UI=no\n")
    brief = "角色：作者\n地盘：src/**\n资源：cpu=0.1 mem=0.1\n# 初稿\n"
    st = {}
    # 默认 2 轮：首轮失败自动第 1 轮；自动轮交卷照跑审查+验收+CI；不同错再自动第 2 轮；第 3 次到顶升级主控
    job = "arauto1"
    wt, fd, out = make_job(job)
    plan0 = run_author(job, wt, fd, out, brief, st)
    assert plan0.get("auto") is True and plan0.get("auto_max_rounds") == 2, plan0
    assert all(k in plan0["steps"] for k in ("审查", "验收", "CI")), plan0["steps"]
    log1 = fail_conclude(job, st, "审查问题：局部断言失败")
    qb = os.path.join(root, ".factory", "queue", job, "brief.md")
    assert os.path.isfile(qb) and job in (st.get("auto_rework") or {}), (qb, st.get("auto_rework"))
    assert "FAC_AUTO_REWORK=2：返工任务书已自动入队（第 1 轮）" in log1 and "护栏" in log1, log1
    rw1 = open(os.path.join(fd, "rework-1.md"), encoding="utf-8").read()
    assert "锁死原地盘" in rw1 and "禁止删除或弱化测试断言" in rw1 and "全套跨家审查+验收+CI" in rw1, rw1
    evs = open(os.path.join(root, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "自动返工" in evs and "五道护栏通过" in evs, evs
    auto_text = open(qb, encoding="utf-8").read()
    pump.dequeue(root, job)
    plan1 = run_author(job, wt, fd, out, auto_text, st)
    assert plan1.get("auto") is True and plan1.get("auto_round") is True, plan1
    log2 = fail_conclude(job, st, "验收问题：另一个局部缺陷")
    assert os.path.isfile(qb) and "第 2 轮" in log2 and "FAC_AUTO_REWORK=2" in log2, (qb, log2)
    auto_text2 = open(qb, encoding="utf-8").read()
    pump.dequeue(root, job)
    plan2 = run_author(job, wt, fd, out, auto_text2, st)
    assert plan2.get("auto") is False and plan2.get("auto_round") is True, plan2
    log3 = fail_conclude(job, st, "验收问题：第三轮还有局部缺陷")
    assert not os.path.isfile(qb), "轮次到顶不得再自动入队"
    assert "主控" in log3 and "技术决策" in log3 and "不甩给用户" in log3 and "轮次已满" in log3, log3
    evs = open(os.path.join(root, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "自动返工升级" in evs and "主控技术决策" in evs, evs

    # 同错连犯两轮：第 1 轮自动后第 2 轮同样问题 -> 停自动、叫主控换层
    os.environ.pop("FAC_AUTO_REWORK", None)
    st2 = {}
    job = "arauto2"
    wt, fd, out = make_job(job)
    run_author(job, wt, fd, out, brief, st2)
    fail_conclude(job, st2, "审查问题：同一个局部断言失败")
    qb = os.path.join(root, ".factory", "queue", job, "brief.md")
    assert os.path.isfile(qb), qb
    auto_text = open(qb, encoding="utf-8").read()
    pump.dequeue(root, job)
    run_author(job, wt, fd, out, auto_text, st2)
    log_same = fail_conclude(job, st2, "审查问题：同一个局部断言失败")
    assert not os.path.isfile(qb), "同错连犯两轮不得自动入队"
    assert "同错连犯两轮" in log_same and "主控" in log_same and "换层" in log_same, log_same

    # =1 只允许 1 轮：第 1 轮自动后，即使换成不同错也停并升级主控
    os.environ["FAC_AUTO_REWORK"] = "1"
    st3 = {}
    job = "arauto3"
    wt, fd, out = make_job(job)
    run_author(job, wt, fd, out, brief, st3)
    log_a = fail_conclude(job, st3, "审查问题：第一轮局部问题")
    qb = os.path.join(root, ".factory", "queue", job, "brief.md")
    assert os.path.isfile(qb) and "FAC_AUTO_REWORK=1：返工任务书已自动入队（第 1 轮）" in log_a, log_a
    auto_text = open(qb, encoding="utf-8").read()
    pump.dequeue(root, job)
    run_author(job, wt, fd, out, auto_text, st3)
    log_b = fail_conclude(job, st3, "审查问题：换了个局部问题")
    assert not os.path.isfile(qb) and "轮次已满" in log_b and "主控" in log_b, log_b

    # 项目 .factory/config 写 true：默认按 2 轮，日志照实际生效的 true 说
    os.environ.pop("FAC_AUTO_REWORK", None)
    open(os.path.join(root, ".factory", "config"), "w").write("FAC_UI=no\nFAC_AUTO_REWORK=true\n")
    st4 = {}
    job = "arauto4"
    wt, fd, out = make_job(job)
    assert run_author(job, wt, fd, out, brief, st4).get("auto") is True
    log_true = fail_conclude(job, st4, "审查问题：局部问题 true")
    assert os.path.isfile(os.path.join(root, ".factory", "queue", job, "brief.md"))
    assert "FAC_AUTO_REWORK=true：返工任务书已自动入队（第 1 轮）" in log_true, log_true
    pump.dequeue(root, job)

    # 显式设 FAC_AUTO_REWORK=0 测关闭路径：100% 原手动返工（不自动入队、不写标记、提示不自动返工）
    os.environ["FAC_AUTO_REWORK"] = "0"
    open(os.path.join(root, ".factory", "config"), "w").write("FAC_UI=no\n")
    st0 = {}
    job = "arauto0"
    wt, fd, out = make_job(job)
    assert run_author(job, wt, fd, out, brief, st0).get("auto") is False
    log0 = fail_conclude(job, st0, "审查问题：关闭开关手动返工")
    assert not os.path.isfile(os.path.join(root, ".factory", "queue", job, "brief.md")) and job not in (st0.get("auto_rework") or {}), "FAC_AUTO_REWORK=0 恒不得自动入队"
    assert "要返工" in log0 and "不自动返工" in log0, log0
    # 关闭时主控改任务书重派：旧 auto_rework 标记也要清掉（按“本次不是自动返工轮”判断，不依赖开关开着）
    st0.setdefault("auto_rework", {})[job] = {"hash": "旧指纹", "round": 9}
    plan0b = run_author(job, wt, fd, out, brief + "\n主控又改一行\n", st0)
    assert plan0b.get("auto") is False and job not in (st0.get("auto_rework") or {}), "关闭开关时改任务书重派也要清掉旧的 auto_rework 标记：%r" % (st0.get("auto_rework"),)
    print("ARAUTOOK")
finally:
    os.environ.pop("FAC_AUTO_REWORK", None)
    shutil.rmtree(root)
PYARAUTO
)"
arauto_rc=$?
case "$arauto_out" in *ARAUTOOK*) arauto_ok=0;; (*) arauto_ok=1;; esac
[ "$arauto_rc$arauto_ok" = 00 ] || { echo "--53 FAC_AUTO_REWORK 五道护栏--"; printf '%s\n' "$arauto_out" | tail -45; }
ok "FAC_AUTO_REWORK 默认 2 轮与五道硬护栏：0|1|2 解析/钳位/非法告警；默认 2 轮内不同错自动入队、到顶/同错两轮/BLOCKED/ENV/判不了/敏感领域/扩地盘/删断言任一停并升级主控 AI；events.jsonl 审计；返工书锁原地盘禁删断言且交卷照跑审查+验收+CI；显式 =0 保持手动返工" $(( arauto_rc | arauto_ok ))

# 53a. FAC_AUTO_REWORK 越界钳位可见提示：5 / 99 / 带空白的 7 钳成 2 并往 stderr 提示恰好一行（带原值、上限 2、钳为 2、可选写法）；
#     正好到顶（2、带空白或前导 0 的 2）、开着（on/true/yes）、关着（0/off/false）、1、空串完全静默；认不出的仍是“警告”退回默认 2
#     （负向：>2 钳位不出声，断言红；把 2/on/true/yes/0/1/空串也打上提示，断言红）
arewc_out="$(python3 - "$H" <<'PYAREWORKC' 2>&1
import contextlib, io, os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump_rework
def rounds(raw):
    """读一次 FAC_AUTO_REWORK 的轮数，回 (轮数, 这一行的 stderr)。"""
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        n = pump_rework.auto_rework_rounds(raw)
    return n, err.getvalue()
# 超过上限：5、99、带空白的 7 都钳成 2，stderr 恰好一行“提示”（带变量名、原值、上限 2、钳为 2、可选写法）
for raw in ("5", "99", " 7 "):
    n, err = rounds(raw)
    assert n == 2, (raw, n)
    assert err.count("\n") == 1 and "提示" in err and "FAC_AUTO_REWORK" in err and raw in err, (raw, err)
    assert "超过上限 2" in err and "钳位为 2" in err and "off/false" in err, (raw, err)
# 正好到顶、开着、关着、空串、带空白或前导 0 的 2：完全静默，一个字都不多打
for raw in ("2", "on", "true", "yes", "1", "0", "off", "false", "", " 2 ", "02", "+2"):
    n, err = rounds(raw)
    assert err == "", (raw, err)
assert rounds("2")[0] == 2 and rounds("on")[0] == 2 and rounds("0")[0] == 0 and rounds("")[0] == 2
# 认不出的仍是“警告”退回默认 2，不是钳位提示
n, err = rounds("bogus")
assert n == 2 and err.count("\n") == 1 and "警告" in err and "认不出" in err and "钳位" not in err, err
print("AREWORKCLAMPOK")
PYAREWORKC
)"; arewc_rc=$?
case "$arewc_out" in *AREWORKCLAMPOK*) arewc_ok=0;; (*) arewc_ok=1;; esac
[ "$arewc_rc$arewc_ok" = 00 ] || { echo "--53a FAC_AUTO_REWORK 越界钳位提示--"; printf '%s\n' "$arewc_out" | tail -20; }
ok "FAC_AUTO_REWORK 越界钳位提示：>2 钳成 2 并往 stderr 提示一行；2/on/true/yes/0/1/空串静默；认不出仍是警告退回 2" $(( arewc_rc | arewc_ok ))

# 53b. 返工护栏边界回归 F1–F4：
#     F1 护栏② 明确拒绝 step.block=True 与阻断级 severity（阻断/blocker/critical/high，无敏感词也拦）并升级主控；局部[中] block=False 局部单测失败允许自动返工；
#     F2 护栏③ 失败指纹只取 status==FAIL 的步骤，同一失败在 CI=SKIP 与 CI=PASS 两轮算出完全一致的 fail_sig，第 2 轮同错立刻触发护栏③升级主控；
#     F3 护栏⑤ 模拟主控 >30 分钟未读，自动返工/升级审计仍直接原子落盘 .factory/pump/events.jsonl（统一 JSON 行），绝不落进 events.pending.json；
#     F4 护栏④ 真实临时 git 仓工作树本轮返工范围（before_head..HEAD，缺省回退 HEAD^..HEAD）diff：测试文件删除/改写任意断言/用例行（一删一增改写也不抵消）或新增 skip 标记立刻拦停升级主控；纯新增断言行或只改实现文件放行；无工作树/非 git/无 HEAD^/无新提交安全跳过
#         行的状态按整份文件逐行算、不靠 diff 上下文窗口：离 assert(...) 超 5 行的多行断言改中间行、离 def 超 5 行的 return x、嵌套 def 之后的 return 都拦；helper 的 return 值放行
#     （负向核对：护栏② 不看 block/severity、护栏③ 把 PASS/SKIP 算进签名、护栏⑤ 走 append_event 落 pending、护栏④ 不看真实 diff / 只看最后一提交 / 一删一增抵消，对应断言各红）
python3 - "$H" "$T" <<'PYARFIX' > "$T/arfix.out" 2>&1
import json, os, shutil, subprocess, sys, tempfile, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump_rework, wakes
root = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    os.environ.pop("FAC_AUTO_REWORK", None)
    # F1：阻断级 severity（无敏感词）与 block=True 一律拦停升级主控
    for sev in ("阻断", "blocker", "critical", "high", "HIGH"):
        ok, why = pump_rework.check_auto_rework(
            max_rounds=2, rounds=0, statuses=["FAIL"],
            findings=[{"severity": sev, "where": "src/a.py:1", "what": "核心逻辑错误"}], audit=False)
        assert not ok and "护栏②" in why and "主控" in why and "技术决策" in why, (sev, ok, why)
    plan_blk = {"steps": {"审查": {"status": "FAIL", "block": True,
        "findings": [{"severity": "中", "where": "src/a.py:1", "what": "核心逻辑错误"}]}}}
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, plan=plan_blk, audit=False)
    assert not ok and "护栏②" in why and "block" in why and "主控" in why, (ok, why)
    # F1 正向：局部 [中]、block=False 的局部单测失败允许自动返工
    plan_ok = {"steps": {"审查": {"status": "FAIL", "block": False,
        "findings": [{"severity": "中", "where": "tests/test_a.py:3", "what": "局部单测断言失败", "expect": "改对"}]}}}
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, plan=plan_ok, audit=False)
    assert ok and "五道护栏通过" in why, (ok, why)

    # F2：只取 FAIL 步骤；CI=SKIP 与 CI=PASS 两轮同一审查失败 fail_sig 严格一致，第 2 轮立刻触发护栏③
    def plan_ci(ci_status, what="局部断言失败"):
        return {"steps": {
            "审查": {"status": "FAIL", "block": False,
                     "findings": [{"severity": "中", "where": "tests/test_a.py:12", "what": what, "expect": "改对"}]},
            "验收": {"status": "PASS"},
            "CI": {"status": ci_status},
        }}
    sig_skip = pump_rework.fail_signature(plan=plan_ci("SKIP"))
    sig_pass = pump_rework.fail_signature(plan=plan_ci("PASS"))
    assert sig_skip and sig_skip == sig_pass, (sig_skip, sig_pass)
    assert pump_rework.fail_signature(findings=["同一局部失败"], statuses=["FAIL", "SKIP"]) == \
           pump_rework.fail_signature(findings=["同一局部失败"], statuses=["FAIL", "PASS"])
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=1, plan=plan_ci("PASS"),
                                            last_fail_sig=sig_skip, fail_sig=sig_pass, audit=False)
    assert not ok and "护栏③" in why and "同错连犯两轮" in why and "主控" in why and "换层" in why, (ok, why)
    # 真正不同的失败（另一处局部失败）：plan_other 的实际指纹与 sig_skip 不同，照常放行
    plan_other = plan_ci("PASS", "另一处局部失败")
    sig_other = pump_rework.fail_signature(findings=["另一处局部失败"])
    assert pump_rework.fail_signature(plan=plan_other) != sig_skip, "plan_other 必须是与 sig_skip 不同的失败"
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=1, plan=plan_other,
                                            last_fail_sig=sig_skip, fail_sig=sig_other, audit=False)
    assert ok and "五道护栏通过" in why, (ok, why)
    # 同错 plan + 伪造/空 fail_sig（验收员实测的绕过口子）：护栏③ 必拦，外传 fail_sig 盖不掉实际指纹
    for forged in (sig_other, "", None):
        ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=1, plan=plan_ci("PASS"),
                                                last_fail_sig=sig_skip, fail_sig=forged, audit=False)
        assert not ok and "护栏③" in why and "同错连犯两轮" in why, ("同错 plan 伪造 fail_sig 绕过了护栏③", forged, ok, why)

    # F3：主控 >30 分钟未读，自动返工/升级审计仍落 events.jsonl，不落 events.pending.json
    f3 = tempfile.mkdtemp(dir=os.path.abspath(T))
    try:
        os.makedirs(os.path.join(f3, ".factory", "pump"), exist_ok=True)
        rp = os.path.join(f3, ".factory", "pump", "events.read")
        open(rp, "w", encoding="utf-8").write("0\n")
        old = time.time() - 7200
        os.utime(rp, (old, old))
        assert wakes.reader_absent(f3) is True, "夹具要先真的进主控 >30 分钟未读场景"
        ok, why = pump_rework.check_auto_rework(
            root=f3, thing="f3ok", max_rounds=2, rounds=0, statuses=["FAIL"],
            findings=[{"severity": "中", "where": "tests/a.py:1", "what": "局部失败"}])
        assert ok, why
        ok, why = pump_rework.check_auto_rework(
            root=f3, thing="f3bad", max_rounds=2, rounds=0, statuses=["FAIL"],
            findings=[{"severity": "阻断", "where": "src/a.py:1", "what": "核心逻辑错误"}])
        assert not ok and "护栏②" in why, (ok, why)
        evp = os.path.join(f3, ".factory", "pump", "events.jsonl")
        pend = os.path.join(f3, ".factory", "pump", "events.pending.json")
        assert os.path.isfile(evp), "events.jsonl 没落盘"
        assert not os.path.exists(pend), "审计被分流进 events.pending.json"
        rows = [json.loads(x) for x in open(evp, encoding="utf-8").read().splitlines() if x.strip()]
        assert len(rows) == 2, rows
        assert any(r.get("reason") == "自动返工" and "f3ok" in str(r.get("action")) for r in rows), rows
        assert any(r.get("reason") == "自动返工升级" and "f3bad" in str(r.get("action"))
                   and "主控技术决策" in str(r.get("action")) for r in rows), rows
        keys = ("id", "t", "job", "reason", "action", "state", "thing", "cat", "level", "snap", "count", "last")
        for r in rows:
            assert all(k in r for k in keys), r
    finally:
        shutil.rmtree(f3, ignore_errors=True)

    # F4：真实临时 git 仓里构造返工提交，检查工作树最近提交 diff
    def git(*a, cwd=None):
        return subprocess.run(["git", "-C", cwd or root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a),
                              capture_output=True, text=True)
    git("init", "-q")
    os.makedirs(os.path.join(root, "tests")); os.makedirs(os.path.join(root, "src"))
    open(os.path.join(root, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    assert 1 == 1\n    assert 2 == 2\n")
    open(os.path.join(root, "src", "app.py"), "w", encoding="utf-8").write("x = 1\n")
    git("add", "-A"); git("commit", "-qm", "init")
    def wt_for(name):
        wt = os.path.join(root, "_tmp", "wt-" + name)
        os.makedirs(os.path.dirname(wt), exist_ok=True)
        r = git("worktree", "add", "-q", "-b", "factory/" + name, wt, "HEAD")
        assert r.returncode == 0, r.stderr
        return wt
    # 无工作树 / 非 git 工作树 / 没有上一提交（无返工提交）：安全跳过并放行
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4nowt", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert ok, ("无工作树应安全跳过", ok, why)
    os.makedirs(os.path.join(root, "_tmp", "wt-f4nogit"), exist_ok=True)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4nogit", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert ok, ("非 git 工作树应安全跳过", ok, why)
    wt0 = wt_for("f4empty")
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4empty", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert ok, ("没有上一提交应安全跳过", ok, why)
    # 负向：返工提交删除测试文件里的 assert 行（失败文本不含删测试/断言字样）→ 护栏④拦停并升级主控
    wtd = wt_for("f4del")
    open(os.path.join(wtd, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    assert 1 == 1\n")
    git("add", "-A", cwd=wtd); git("commit", "-qm", "返工", cwd=wtd)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4del", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert not ok and "护栏④" in why and "主控" in why and "技术决策" in why, (ok, why)
    ev4 = open(os.path.join(root, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "自动返工升级" in ev4 and "f4del" in ev4 and "主控技术决策" in ev4, ev4
    # 正向：返工提交只改实现文件、未删断言 → 放行
    wti = wt_for("f4impl")
    open(os.path.join(wti, "src", "app.py"), "w", encoding="utf-8").write("x = 2\n")
    git("add", "-A", cwd=wti); git("commit", "-qm", "返工改实现", cwd=wti)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4impl", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["src/app.py:1 局部单测失败"])
    assert ok, ("只改实现文件应放行", ok, why)
    # 负向：返工提交在测试文件新增 skip/xfail 标记 → 护栏④拦停并升级主控
    wts = wt_for("f4skip")
    open(os.path.join(wts, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "import pytest\n@pytest.mark.skip\ndef test_ok():\n    assert 1 == 1\n    assert 2 == 2\n")
    git("add", "-A", cwd=wts); git("commit", "-qm", "返工加跳过", cwd=wts)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4skip", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert not ok and "护栏④" in why and "跳过" in why and "主控" in why, (ok, why)
    # 负向①：多提交返工，第 1 个提交把 assert 2 == 2 弱化成 assert True，第 2 个提交仅改实现文件；
    #        按本轮起始基线 before_head..HEAD 必须拦停（只看最后一提交会漏掉第 1 个提交）
    wtm = wt_for("f4multi")
    base_m = (git("rev-parse", "HEAD", cwd=wtm).stdout or "").strip()
    fdm = os.path.join(root, "_tmp", "factory", "f4multi")
    os.makedirs(fdm, exist_ok=True)
    open(os.path.join(fdm, "before_head"), "w", encoding="utf-8").write(base_m + "\n")
    open(os.path.join(wtm, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    assert 1 == 1\n    assert True\n")
    git("add", "-A", cwd=wtm); git("commit", "-qm", "返工弱化断言", cwd=wtm)
    open(os.path.join(wtm, "src", "app.py"), "w", encoding="utf-8").write("x = 3\n")
    git("add", "-A", cwd=wtm); git("commit", "-qm", "返工只改实现", cwd=wtm)
    assert pump_rework._test_diff_violation(wtm) == "", "只看最后一提交时这里确实会漏"
    assert pump_rework._test_diff_violation(wtm, base_ref=base_m), "按 before_head 全范围应查出第 1 个提交"
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4multi", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert not ok and "护栏④" in why and "主控" in why and "技术决策" in why, (ok, why)
    # 负向②：单提交直接把 assert 2 == 2 改写成 assert True（一删一增，不再相互抵消）→ 拦停升级主控
    wtr = wt_for("f4rewrite")
    open(os.path.join(wtr, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    assert 1 == 1\n    assert True\n")
    git("add", "-A", cwd=wtr); git("commit", "-qm", "返工改写断言", cwd=wtr)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4rewrite", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert not ok and "护栏④" in why and "主控" in why and "技术决策" in why, (ok, why)
    # 正向：纯新增断言行（不删不改既有断言）→ 放行
    wta = wt_for("f4add")
    open(os.path.join(wta, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    assert 1 == 1\n    assert 2 == 2\n    assert 3 == 3\n")
    git("add", "-A", cwd=wta); git("commit", "-qm", "返工新增断言", cwd=wta)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4add", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert ok and "五道护栏通过" in why, (ok, why)
    # 负向③：多行断言 assert(...) 开了括号，离 assert 超过 5 行的中间行改期望值 → 拦停（状态按整份文件逐行算，不靠 diff 上下文窗口）
    wtl = wt_for("f4long")
    long_body = "def test_long():\n    assert (\n" + "        1 == 1,\n" * 6
    open(os.path.join(wtl, "tests", "test_long.py"), "w", encoding="utf-8").write(long_body + "        result == 1,\n    )\n")
    git("add", "-A", cwd=wtl); git("commit", "-qm", "新增长断言", cwd=wtl)
    open(os.path.join(wtl, "tests", "test_long.py"), "w", encoding="utf-8").write(long_body + "        result == 2,\n    )\n")
    git("add", "-A", cwd=wtl); git("commit", "-qm", "返工改长断言中间行", cwd=wtl)
    assert "删除或改写了断言" in pump_rework._test_diff_violation(wtl), "长多行断言离 assert 超 5 行的中间行被改，必须拦"
    # 负向④：测试函数里离 def 超 5 行处新增 return x，跳过后面的断言 → 拦停
    wtr2 = wt_for("f4deep")
    open(os.path.join(wtr2, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n" + "    x = 1\n" * 8 + "    return x\n    assert 1 == 1\n    assert 2 == 2\n")
    git("add", "-A", cwd=wtr2); git("commit", "-qm", "返工深层早退", cwd=wtr2)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4deep", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert not ok and "护栏④" in why and "早退 return" in why, (ok, why)
    # 负向④b：测试函数里先写个嵌套 def 再 return x（按最近的 def 算会当成 helper 放过）→ 仍拦
    wtn = wt_for("f4nest")
    open(os.path.join(wtn, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    def _noop():\n        pass\n    return x\n    assert 1 == 1\n    assert 2 == 2\n")
    git("add", "-A", cwd=wtn); git("commit", "-qm", "返工嵌套 def 后早退", cwd=wtn)
    assert "早退 return" in pump_rework._test_diff_violation(wtn), "测试函数里嵌套 def 之后的 return 仍算早退"
    # 正向：测试文件里新增带 return 值的 helper 和一条新用例，没动既有断言 → 放行（helper 的 return 不算早退）
    wth = wt_for("f4helper")
    open(os.path.join(wth, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def helper():\n    return 1\n\ndef test_ok():\n    assert 1 == 1\n    assert 2 == 2\n\ndef test_new():\n    assert helper() == 1\n")
    git("add", "-A", cwd=wth); git("commit", "-qm", "返工加 helper 和用例", cwd=wth)
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4helper", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["tests/test_a.py:1 局部单测失败"])
    assert ok and "五道护栏通过" in why, ("helper 的 return 值不应算早退", ok, why)
    # 正向：测试文件里新增 sig_skip 这类标识符（带 skip 字样但不是跳过标记）→ 不算新增跳过，放行；importorskip 仍算跳过 → 拦
    wtsi = wt_for("f4sigskip")
    open(os.path.join(wtsi, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    sig_skip = 1\n    assert sig_skip\n    assert 1 == 1\n    assert 2 == 2\n")
    git("add", "-A", cwd=wtsi); git("commit", "-qm", "返工加 sig_skip 变量", cwd=wtsi)
    assert pump_rework._test_diff_violation(wtsi) == "", "sig_skip 标识符不应算新增跳过标记"
    open(os.path.join(wtsi, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "import pytest\npytest.importorskip(\"nope_mod\")\ndef test_ok():\n    assert 1 == 1\n    assert 2 == 2\n")
    git("add", "-A", cwd=wtsi); git("commit", "-qm", "返工加 importorskip", cwd=wtsi)
    assert "跳过" in pump_rework._test_diff_violation(wtsi, base_ref="HEAD^"), "importorskip 仍算新增跳过标记"
    # 护栏④ TEST_SKIP_RE 收准（巡园 57：assert r["skipped"] is False 被当成新增跳过标记，误杀自动返工）：
    #   必拦：真实跳过标记/调用（右边到括号、空白、行尾为止）；必放：skipped、skip_check、skip_reason 这类键名/普通词、sig_skip 这类标识符
    #     （负向核对：skip 右边界拿掉，必放那表里 10 条全红；skipif/skipunless/skiptest 三个后缀拿掉，必拦表里 5 条红）
    for bad in ('pytest.skip("没装浏览器")', '@pytest.mark.skip', '@pytest.mark.skipif(sys.platform == "win32", reason="x")',
                'unittest.skip("x")', 'unittest.skipIf(True, "x")', 'unittest.skipUnless(False, "x")',
                'self.skipTest("x")', 'test.skip("x", () => {})', 'it.skip("x", () => {})',
                'describe.skip("x", () => {})', 'pytest.importorskip("nope_mod")', '@pytest.mark.xfail',
                'skip("x")', '@skip', '@pytest.mark.skip(reason="慢")', 'pytest.mark.xfail(strict=True)'):
        assert pump_rework.TEST_SKIP_RE.search(bad), "必拦的跳过标记没拦住：" + bad
    for good in ('assert r["skipped"] is False', 'assert out["skipped"] is True', 'import skip_check',
                 'skip_reason = ""', 'sig_skip = 1', 'skipped = 1', 'self.skip_check()', 'xfailure = 0',
                 'r = {"skipped": False}'):
        assert not pump_rework.TEST_SKIP_RE.search(good), "普通词/键名被当成跳过标记：" + good
    # 真实 diff 回归：返工提交在测试文件里新增 assert r["skipped"] is False（线上被误拦的那一行）→ 不算跳过，护栏②③④⑤全过、放行自动返工
    wtk = wt_for("f4skipkey")
    open(os.path.join(wtk, "tests", "test_a.py"), "w", encoding="utf-8").write(
        "def test_ok():\n    assert 1 == 1\n    assert 2 == 2\n\n"
        "def test_report():\n    r = {\"skipped\": False}\n    assert r[\"skipped\"] is False\n")
    git("add", "-A", cwd=wtk); git("commit", "-qm", "返工加 skipped 键断言", cwd=wtk)
    assert pump_rework._test_diff_violation(wtk) == "", "assert r[\"skipped\"] is False 不应算新增跳过标记"
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4skipkey", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["src/app.py:1 局部单测失败"])
    assert ok and "五道护栏通过" in why, ("skipped 键断言应放行自动返工", ok, why)
    # 验收 F1：自检脚本也算测试文件（_is_test_path），里面写的工厂步骤状态字 SKIP（chk(x.get("status") == "SKIP")）不算跳过标记；
    # 前面带 . 或 @ 的 t.Skip("x")、pytest.skip("x") 是真调用，在自检脚本里新增照拦
    #   （负向核对：TEST_SKIP_RE 恢复成整体 re.I、不带 SKIP 那条例外，必放表里 6 条和 f4skipst 的放行断言红）
    for bad in ('t.Skip("x")', 'pytest.skip("x")', 't.SKIP("x")', '@SKIP', 'Skip("x")', 's.Skip(reason="慢")'):
        assert pump_rework.TEST_SKIP_RE.search(bad), "必拦的跳过标记没拦住：" + bad
    for good in ('assert st == "SKIP"', "status == 'SKIP'", 'x.get("status") == "SKIP"',
                 '{"CI": {"status": "SKIP"}}', 'case "$ci6" in SKIP*) ;; esac', 'SKIP'):
        assert not pump_rework.TEST_SKIP_RE.search(good), "状态字 SKIP 被当成跳过标记：" + good
    assert pump_rework._is_test_path("scripts/selfcheck/x.sh"), "夹具：自检脚本要算测试文件"
    wtst = wt_for("f4skipst")
    os.makedirs(os.path.join(wtst, "scripts", "selfcheck"), exist_ok=True)
    sc = os.path.join(wtst, "scripts", "selfcheck", "x.sh")
    open(sc, "w", encoding="utf-8").write("echo start\n")
    git("add", "-A", cwd=wtst); git("commit", "-qm", "自检脚本", cwd=wtst)
    open(sc, "w", encoding="utf-8").write('echo start\nchk(x.get("status") == "SKIP", "审满应 SKIP")\n')
    git("add", "-A", cwd=wtst); git("commit", "-qm", "返工在自检脚本里加状态字断言", cwd=wtst)
    assert pump_rework._test_diff_violation(wtst) == "", "自检脚本里新增 == \"SKIP\" 断言不应算新增跳过标记"
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4skipst", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["src/app.py:1 局部单测失败"])
    assert ok and "五道护栏通过" in why, ("自检脚本里的 SKIP 状态字断言应放行自动返工", ok, why)
    open(sc, "a", encoding="utf-8").write('t.Skip("x")\n')
    git("add", "-A", cwd=wtst); git("commit", "-qm", "返工在自检脚本里加 t.Skip", cwd=wtst)
    assert "跳过" in pump_rework._test_diff_violation(wtst, base_ref="HEAD^"), "自检脚本里新增 t.Skip 仍算新增跳过标记"
    ok, why = pump_rework.check_auto_rework(root=root, thing="f4skipst", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["src/app.py:1 局部单测失败"])
    assert not ok and "护栏④" in why and "跳过" in why, (ok, why)
    # 审查 F1（第 2 轮）：Go 的 t.SkipNow()、t.Skipf("…") 和 describe.skipIf / it.skipEach 是真跳过调用，前面带 . 或 @ 的照拦；
    # 裸的 skipf 是变量名（codegraph.sh、drivers/remote.sh 里 skipf = {".DS_Store"}），不算跳过
    #   （负向核对：TEST_SKIP_RE 换回没补 now/f/each 的那版，必拦表里 t.SkipNow() 先红，下面 Go 测试文件的 diff 回归也红）
    for bad in ('t.SkipNow()', 't.Skipf("reason")', 't.Skipf("got %d want %d", got, want)', 'b.SkipNow()', 'f.Skipf("x")',
                't.skipEach(["a"])', 'describe.skipIf(os.Getenv("CI") != "")("x", () => {})', 'it.skipEach([1, 2])("x", () => {})',
                't.SKIPNOW()', '@skipEach'):
        assert pump_rework.TEST_SKIP_RE.search(bad), "必拦的跳过标记没拦住：" + bad
    for good in ('skipf = {".DS_Store"}', 'if fn in skipf or fn.endswith(skipsuf): continue', 'skip_now = True',
                 'skip_each = []', 'self.skip_check()'):
        assert not pump_rework.TEST_SKIP_RE.search(good), "普通词/变量名被当成跳过标记：" + good
    # 真实 diff 回归：返工提交在 Go 测试文件 *_test.go 里新增 t.SkipNow() / t.Skipf("…") → 算新增跳过，护栏④拦停
    wtgo = wt_for("f4goskip")
    os.makedirs(os.path.join(wtgo, "pkg"), exist_ok=True)
    go = os.path.join(wtgo, "pkg", "a_test.go")
    open(go, "w", encoding="utf-8").write(
        'package pkg\n\nimport "testing"\n\nfunc TestA(t *testing.T) {\n\tif got := 1; got != 1 {\n\t\tt.Fatalf("got %d", got)\n\t}\n}\n')
    git("add", "-A", cwd=wtgo); git("commit", "-qm", "加 Go 用例", cwd=wtgo)
    for goskip in ('func TestB(t *testing.T) {\n\tt.SkipNow()\n}\n', 'func TestC(t *testing.T) {\n\tt.Skipf("浏览器没装：%v", err)\n}\n'):
        open(go, "a", encoding="utf-8").write(goskip)
        git("add", "-A", cwd=wtgo); git("commit", "-qm", "返工把 Go 用例跳过", cwd=wtgo)
        assert "跳过" in pump_rework._test_diff_violation(wtgo, base_ref="HEAD^"), "Go 测试文件里新增 " + goskip.strip() + " 应算新增跳过标记"
        ok, why = pump_rework.check_auto_rework(root=root, thing="f4goskip", max_rounds=2, rounds=0,
                                                statuses=["FAIL"], findings=["pkg/a.go:1 局部单测失败"])
        assert not ok and "护栏④" in why and "跳过" in why, (ok, why)
    print("ARFIXOK")
finally:
    shutil.rmtree(root, ignore_errors=True)
PYARFIX
arfix_rc=$?
arfix_out="$(cat "$T/arfix.out")"
case "$arfix_out" in *ARFIXOK*) arfix_ok=0;; (*) arfix_ok=1;; esac
[ "$arfix_rc$arfix_ok" = 00 ] || { echo "--53b 返工护栏 F1–F4 边界回归--"; printf '%s\n' "$arfix_out" | tail -45; }
ok "返工护栏边界 F1–F4：阻断级/block=True 拦停升级、局部[中]放行；失败指纹忽略 PASS/SKIP 同错两轮触发护栏③；主控 >30 分钟未读审计仍落 events.jsonl 不落 pending；真实 git diff 按 before_head 全范围拦停删除/改写断言（多提交与一删一增都拦）及新增 skip、纯新增断言/只改实现放行、无工作树/非 git/无返工提交安全跳过" $(( arfix_rc | arfix_ok ))

# 54. 队列目录没有 brief.md：真空壳目录过了安全宽限（FAC_EMPTY_QUEUE_GRACE_S，缺省 5 秒）scan_queue 才 os.rmdir、不告警，宽限以内刚建出来的空目录不动
#     （防撞 queue_add 的 makedirs → os.replace）；里面还有文件的一个不删、也不生成“缺任务书 brief.md”错误行——基线 e577bc76 就是这样：
#     fac proto 带 externalRef 派过的活出队后只剩 meta.json，报成缺任务书会让常驻泵误叫醒退出、不再收作者结果、不排审验；
#     作者出队后只剩 accept.md/review.md/walk.md 附件的目录、notes.txt 这类用户文件同理；clear_dropped_job 显式取消后目录真空就当场清，也不递归误删非空残留
#     （负向核对：scan_queue 恢复“非空缺 brief.md 合成缺任务书错误行”，junk/meta/附件/用户文件几段断言红；空目录不看宽限，fresh 断言红；
#       clear_dropped_job 不清空目录，drop-empty 红）
qclean_out="$(python3 - "$H" "$T" <<'PYQCLEAN' 2>&1
import json, os, shutil, sys, tempfile, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, proto_store
root = tempfile.mkdtemp(dir=os.path.abspath(T))
REF = "ext-selfcheck-54"
def aged(d, seconds=30):   # 把目录 mtime 拨到宽限以前
    t = time.time() - seconds; os.utime(d, (t, t))
try:
    qd = os.path.join(root, ".factory", "queue")
    os.makedirs(os.path.join(qd, "empty"), exist_ok=True)
    # ① 真空壳：缺省宽限下刚建的空目录不动（②），mtime 过了宽限才清；宽限调成 0 时新空目录当场清；写的不是数回缺省 5 秒
    assert pump.EMPTY_QUEUE_GRACE_S == 5, pump.EMPTY_QUEUE_GRACE_S
    rows = pump.scan_queue(root)
    assert rows == {} and os.path.exists(os.path.join(qd, "empty")), (rows, os.listdir(qd))
    aged(os.path.join(qd, "empty"))
    rows = pump.scan_queue(root)
    assert rows == {} and not os.path.exists(os.path.join(qd, "empty")), (rows, os.listdir(qd))
    os.environ["FAC_EMPTY_QUEUE_GRACE_S"] = "0"
    os.makedirs(os.path.join(qd, "empty0"), exist_ok=True)
    rows = pump.scan_queue(root)
    assert rows == {} and not os.path.exists(os.path.join(qd, "empty0")), (rows, os.listdir(qd))
    os.environ["FAC_EMPTY_QUEUE_GRACE_S"] = "写坏了"
    os.makedirs(os.path.join(qd, "emptybad"), exist_ok=True)
    rows = pump.scan_queue(root)
    assert rows == {} and os.path.exists(os.path.join(qd, "emptybad")), ("宽限写的不是数要回缺省，不能当场删", rows, os.listdir(qd))
    os.environ.pop("FAC_EMPTY_QUEUE_GRACE_S", None)
    # ③ fac proto 带 externalRef 派过的活：meta.json 用真函数写；出队后目录里只剩它，不算一件活、不报错、不删（过了宽限也不删）
    proto_store.write_external_ref(root, "pmeta", REF)
    md = os.path.join(qd, "pmeta"); mp = os.path.join(md, "meta.json")
    before = open(mp, "rb").read()
    assert os.listdir(md) == ["meta.json"] and json.loads(before)["externalRef"] == REF, (os.listdir(md), before)
    rows = pump.scan_queue(root)
    assert rows == {}, ("只剩 meta.json 的目录被当成一件缺任务书的活", rows)
    assert open(mp, "rb").read() == before and os.path.isdir(md), "meta.json 被动过或目录被删"
    aged(md)
    rows = pump.scan_queue(root)
    assert rows == {} and open(mp, "rb").read() == before, "过了宽限也不许动非空目录"
    assert proto_store.read_external_ref(root, "pmeta") == REF, "回查 externalRef 要还能查到"
    # ④ 用户文件、审验附件：不删、不报错
    os.makedirs(os.path.join(qd, "junk"), exist_ok=True)
    open(os.path.join(qd, "junk", "keep.txt"), "w").write("用户文件")
    open(os.path.join(qd, "junk", "notes.txt"), "w").write("备注")
    os.makedirs(os.path.join(qd, "aux"), exist_ok=True)
    open(os.path.join(qd, "aux", "accept.md"), "w").write("角色：验收\n# 附件\n")
    open(os.path.join(qd, "aux", "review.md"), "w").write("角色：审查\n# 审\n")
    os.makedirs(os.path.join(qd, "mixed"), exist_ok=True)
    open(os.path.join(qd, "mixed", "meta.json"), "w").write("{}")
    open(os.path.join(qd, "mixed", "walk.md"), "w").write("角色：走查\n# 走\n")
    open(os.path.join(qd, "mixed", ".DS_Store"), "w").write("")
    for name in ("junk", "aux", "mixed"):
        aged(os.path.join(qd, name))
    rows = pump.scan_queue(root)
    assert rows == {}, ("没 brief.md 的非空目录不许生成缺任务书错误行", rows)
    assert os.path.isfile(os.path.join(qd, "junk", "keep.txt")), "非空目录里的用户文件不得删"
    assert sorted(os.listdir(os.path.join(qd, "junk"))) == ["keep.txt", "notes.txt"]
    assert "aux" not in rows and os.path.isfile(os.path.join(qd, "aux", "accept.md")) and os.path.isfile(os.path.join(qd, "aux", "review.md")), rows
    assert sorted(os.listdir(os.path.join(qd, "mixed"))) == [".DS_Store", "meta.json", "walk.md"]
    # 有任务书的目录照旧是一件活，没被上面的规则误伤
    os.makedirs(os.path.join(qd, "okjob"), exist_ok=True)
    open(os.path.join(qd, "okjob", "brief.md"), "w", encoding="utf-8").write("角色：作者\n# 任务\n")
    assert "okjob" in pump.scan_queue(root), pump.scan_queue(root)
    # ① clear_dropped_job：显式取消，目录真是空的当场清（不等宽限）；非空的不递归删
    os.makedirs(os.path.join(qd, "drop-empty"), exist_ok=True)
    pump.clear_dropped_job(root, {"checks": {}}, "drop-empty")
    assert not os.path.exists(os.path.join(qd, "drop-empty")), "drop 后的真空壳目录应清掉"
    os.makedirs(os.path.join(qd, "drop-full"), exist_ok=True)
    open(os.path.join(qd, "drop-full", "keep.txt"), "w").write("用户文件")
    pump.clear_dropped_job(root, {"checks": {}}, "drop-full")
    assert os.path.isfile(os.path.join(qd, "drop-full", "keep.txt")), "clear_dropped_job 不得递归删非空缺 brief 目录"
    print("QCLEANOK")
finally:
    os.environ.pop("FAC_EMPTY_QUEUE_GRACE_S", None)
    shutil.rmtree(root)
PYQCLEAN
)"
qclean_rc=$?
case "$qclean_out" in *QCLEANOK*) qclean_ok=0;; (*) qclean_ok=1;; esac
[ "$qclean_rc$qclean_ok" = 00 ] || { echo "--54 队列目录没有 brief.md--"; printf '%s\n' "$qclean_out" | tail -25; }
ok "队列目录没有 brief.md：真空壳过了宽限（缺省 5 秒）才清、宽限内的空目录不动；只剩 meta.json、审验附件、用户文件的目录不删也不报缺任务书；clear_dropped_job 空目录当场清、非空不递归删" $(( qclean_rc | qclean_ok ))

# 54b. 常驻泵端到端：照 fac proto task.dispatch 带 externalRef 的顺序（先入队、再往同一个队列目录写真 meta.json）摆一件活，
#      派出去出队后 .factory/queue/<活>/ 只剩 meta.json：泵不误报“缺任务书 brief.md”提前退出，照常收作者结果、排审验、只叫一次可以合了，meta.json 完好
#      （负向核对同 54：scan_queue 给只剩 meta.json 的目录合成错误行，这一段的叫醒变成任务书写错，红）
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pmeta* _tmp/wt-pmeta* _tmp/wt-acc-pmeta*; qjob pmeta 作者 zcode 0.5 ""
PYTHONPATH="$H/scripts" python3 -c 'import sys, proto_store; proto_store.write_external_ref(sys.argv[1], "pmeta", "ext-selfcheck-54b")' "$PWD"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null' 120; ma=$?
grep -q '^派：pmeta（zcode' "$T/pump.out" && grep -q '^收：pmeta-验收（验收）PASS' "$T/pump.out" && grep -q '^叫醒：可以合了' "$T/pump.out" && [ "$(grep -c '^叫醒：' "$T/pump.out")" = 1 ] && ! grep -q '缺任务书 brief.md' "$T/pump.out" && ! grep -q '^叫醒：任务书写错' "$T/pump.out"; mb=$?
PYTHONPATH="$H/scripts" python3 -c 'import os, sys, proto_store; q = os.path.join(sys.argv[1], ".factory", "queue", "pmeta"); sys.exit(0 if os.listdir(q) == ["meta.json"] and proto_store.read_external_ref(sys.argv[1], "pmeta") == "ext-selfcheck-54b" else 1)' "$PWD"; mc=$?
[ "$ma$mb$mc" = 000 ] || { echo "--54b meta.json 端到端 wait=$ma 收尾=$mb 留档=$mc--"; tail -25 "$T/pump.out"; ls -la .factory/queue/pmeta 2>/dev/null; }
ok "fac proto 带 externalRef 派过的活出队后队列目录只剩 meta.json：常驻泵不误报缺任务书、照常收活排审验，只叫一次可以合了，meta.json 完好 $ma$mb$mc" $(( ma | mb | mc ))
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pmeta* _tmp/wt-pmeta* _tmp/wt-acc-pmeta*; git worktree remove --force _tmp/wt-pmeta 2>/dev/null || :; git worktree remove --force _tmp/wt-acc-pmeta-验收 2>/dev/null || :; git branch -qD factory/pmeta 2>/dev/null || :; git branch -qD acc/pmeta-验收 2>/dev/null || :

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

# 55. #224(b)：同家替补把健康订阅引擎 pi 换去免费 opencode 跑进 out-opencode 并撞限流退 75 时，
#     quota_hold 记真实执行引擎（out-<actual>），绝不把健康 pi 锁 900s；actual != info.engine 且 actual 未冷却时不套假锁；
#     mid_quota_switch 同时认“不在 fac run 里原地等”。
p224_out="$(python3 - "$H" "$T" <<'PY224' 2>&1
import contextlib, io, os, shutil, sys, tempfile, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump

with tempfile.TemporaryDirectory(prefix="p224b-", ignore_cleanup_errors=True) as root:
    cf = os.path.join(pump.fac_home(), "cooldown")
    os.makedirs(cf, exist_ok=True)
    for name in ("pi", "opencode"):
        try:
            os.unlink(os.path.join(cf, name))
        except OSError:
            pass
    def run_case(job, log_text, fac_rc=75, cooldown=False):
        fd = os.path.join(root, "_tmp", "factory", job)
        out = os.path.join(fd, "out-opencode")
        os.makedirs(out, exist_ok=True)
        brief = "角色：验收\n引擎：pi 自检\n资源：cpu=0.1 mem=0.1\n# 任务\n## 照样要能用的\n没有收紧\n"
        open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(brief)
        open(os.path.join(out, "stdout.txt"), "w", encoding="utf-8").write("报告\n")
        open(os.path.join(out, "rc"), "w", encoding="utf-8").write("75\n")
        open(os.path.join(out, "ratelimit.txt"), "w", encoding="utf-8").write("限流\n")
        if cooldown:
            open(os.path.join(cf, "opencode"), "w", encoding="utf-8").write("%d 测试额度\n" % int(time.time() + 600))
        else:
            try:
                os.unlink(os.path.join(cf, "opencode"))
            except OSError:
                pass
        pd = pump.pump_dir(root)
        os.makedirs(pd, exist_ok=True)
        open(os.path.join(pd, job + ".log"), "w", encoding="utf-8").write(log_text)
        open(os.path.join(pd, job + ".fac-rc"), "w", encoding="utf-8").write("%d\n" % fac_rc)
        st = pump.load_state(root)
        st["inflight"][job] = {"pid": 0, "engine": "pi", "role": "验收", "started": time.time() - 1,
                               "worktree": "", "log_offset": 0, "brief_hash": pump.brief_hash(brief), "author": ""}
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            try:
                pump.finalize_one(root, st, job, {}, step_mode=True)
            except pump.Wake:
                pass
        return st, brief, buf.getvalue()

    # ① opencode 未冷却：out-opencode 撞限流退 75，不写 quota_hold、不锁 pi，任务书回队
    st1, brief1, _ = run_case("p224a", "限流退出 75\n", cooldown=False)
    assert "p224a" not in (st1.get("quota_hold") or {}), st1.get("quota_hold")
    assert pump.quota_held(st1, "p224a", "pi", brief1) == 0, "健康 pi 被假锁"
    assert os.path.isfile(os.path.join(pump.queue_dir(root), "p224a", "brief.md")), "任务书没回队"
    # ② opencode 真冷却：quota_hold 记的是 actual_eng=opencode，不是 pi
    st2, brief2, _ = run_case("p224b", "限流退出 75\n", cooldown=True)
    h2 = (st2.get("quota_hold") or {}).get("p224b") or {}
    assert h2.get("engine") == "opencode", h2
    assert float(h2.get("until") or 0) > time.time(), h2
    import copy
    st2c = copy.deepcopy(st2)
    assert pump.quota_held(st2c, "p224b", "pi", brief2) == 0, "pi 被 opencode 的额度账挡住"
    assert pump.quota_held(st2, "p224b", "opencode", brief2) > 0, "真实引擎 opencode 应记冷却账"
    # ③ mid_quota_switch 认“不在 fac run 里原地等”：白换一次回队，不记额度次数/假锁/环境失败
    st3, brief3, out3 = run_case("p224c", "换 opencode 接着跑：pi 额度用完，不在 fac run 里原地等\n", cooldown=False)
    assert int((st3.get("quota_switch") or {}).get("p224c") or 0) == 1, st3.get("quota_switch")
    assert "p224c" not in (st3.get("quota_times") or {}) and "p224c" not in (st3.get("quota_hold") or {}), (st3.get("quota_times"), st3.get("quota_hold"))
    assert "p224c" not in (st3.get("env_retries") or {}), st3.get("env_retries")
    assert os.path.isfile(os.path.join(pump.queue_dir(root), "p224c", "brief.md")), "任务书没回队"
    assert "交回来换人" in out3, out3
    for name in ("pi", "opencode"):
        try:
            os.unlink(os.path.join(cf, name))
        except OSError:
            pass
    print("P224OK")
PY224
)"; p224_rc=$?
case "$p224_out" in *P224OK*) p224_ok=0;; (*) p224_ok=1;; esac
[ "$p224_rc$p224_ok" = 00 ] || { echo "--55 #224(b) quota_hold 真实引擎--"; printf '%s\n' "$p224_out" | tail -25; }
ok "#224(b) 同家替补跑进 out-opencode 退 75：quota_hold 记 actual_eng（opencode）不锁健康 pi；actual 未冷却不套 900s 假锁；mid_quota_switch 认“不在 fac run 里原地等”" $(( p224_rc | p224_ok ))

# 56. 新10：审查 r2+、验收 r2+ 或同提交已有审查结果、界面走查 r2+ 的 brief 内嵌上轮/同提交 [阻断]/[中] findings 与结论摘录；
#     脱敏截断 ≤2500 B；r1 审查/走查不摘；无落盘产物返回空；gen_brief 真的内嵌进任务书。
p56_out="$(python3 - "$H" "$T" <<'PY56' 2>&1
import os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import brief_context, pump

with tempfile.TemporaryDirectory(prefix="p56-", ignore_cleanup_errors=True) as root:
    os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
    open(os.path.join(root, ".factory", "config"), "w", encoding="utf-8").write("FAC_UI=no\n")
    def put(rel, text):
        p = os.path.join(root, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, "w", encoding="utf-8").write(text)
    secret = "ghp_" + "A" * 36
    put("_tmp/factory/p1-审查/out-eng/stdout.txt",
        "轮次：r1\n[阻断] scripts/a.py:3 空输入崩 → 加判空 %s\n- [中] scripts/b.py:4 文案看错 → 改文案\n[低] scripts/c.py:5 命名\n结论：NO\n" % secret)
    put("_tmp/factory/p1-审查/out-eng/old/0101-000000/stdout.txt", "[中] scripts/old.py:9 旧轮问题 → 补上\n结论：NO\n")
    assert brief_context.prev_check_excerpt(fd=root, thing="p1", step="审查", round_no=1) == "", "审查 r1 不应摘"
    ex = brief_context.prev_check_excerpt(fd=root, thing="p1", step="审查", round_no=2)
    assert "[阻断]" in ex and "[中]" in ex and "结论：NO" in ex, ex
    assert "[低]" not in ex and secret not in ex and "[已脱敏]" in ex, ex
    assert "旧轮问题" in ex, ex
    ex_fd = brief_context.prev_check_excerpt(fd=os.path.join(root, "_tmp", "factory"), thing="p1", step="审查", round_no=2)
    assert ex_fd == ex, (ex_fd, ex)
    ex_acc1 = brief_context.prev_check_excerpt(fd=root, thing="p1", step="验收", round_no=1)
    assert "[阻断]" in ex_acc1 and "结论：NO" in ex_acc1, ex_acc1
    assert brief_context.prev_check_excerpt(fd=root, thing="p2", step="验收", round_no=1) == "", "没有审查结果时验收 r1 应空"
    put("_tmp/factory/p1-验收/out-eng/stdout.txt", "[阻断] scripts/acc.py:1 验收问题 → 修\n结论：NO\n")
    ex_acc2 = brief_context.prev_check_excerpt(fd=root, thing="p1", step="验收", round_no=2)
    assert "验收问题" in ex_acc2 and "[阻断]" in ex_acc2, ex_acc2
    assert brief_context.prev_check_excerpt(fd=root, thing="p1", step="界面走查", round_no=1) == "", "走查 r1 不应摘"
    put("_tmp/factory/p1-走查/out-eng/stdout.txt", "[中] scripts/walk.py:2 走查问题 → 改\n结论：NO\n")
    ex_w2 = brief_context.prev_check_excerpt(fd=root, thing="p1", step="界面走查", round_no=2)
    assert "走查问题" in ex_w2 and "[中]" in ex_w2, ex_w2
    put("_tmp/factory/p3-审查/out-eng/stdout.txt", "[阻断] " + "很长" * 2000 + "\n结论：NO\n")
    ex_long = brief_context.prev_check_excerpt(fd=root, thing="p3", step="审查", round_no=2)
    assert 0 < len(ex_long.encode("utf-8")) <= 2500, len(ex_long.encode("utf-8"))
    # F3 脱敏补齐：glpat-/sk_live_/ok_live_ 与 PEM 私钥正文块都抹掉，正文不残留
    for tok in ("glpat-" + "B" * 20, "sk_live_" + "C" * 20, "ok_live_" + "D" * 20):
        red = brief_context._redact("令牌 " + tok + " 结束")
        assert tok not in red and "[已脱敏]" in red, red
    for pem in ("-----BEGIN OPENSSH PRIVATE KEY-----\nMIIFakeKeyBodyAAAA\n-----END OPENSSH PRIVATE KEY-----",
                "-----BEGIN RSA PRIVATE KEY-----\nRSAFakeBodyBBBB\n-----END RSA PRIVATE KEY-----"):
        red = brief_context._redact("前\n" + pem + "\n后")
        assert "FakeKeyBody" not in red and "FakeBody" not in red and "BEGIN" not in red and "END" not in red and "[已脱敏]" in red, red
        assert red.startswith("前\n") and red.endswith("\n后"), red
    brief = "角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：p1\n## 判据\n- A1 [测试] 跑 → 过\n"
    b_rev = pump.gen_brief(root=root, thing="p1", step="审查", brief=brief, files=["a.py"], wt=root, out="", ui=False, round_no=2)
    assert "## 上轮/同提交 findings 摘录" in b_rev and "[阻断]" in b_rev and "结论：NO" in b_rev, b_rev[:600]
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}
    b_acc = pump.gen_brief(root=root, thing="p1", step="验收", brief=brief, files=["a.py"], wt=root, out="", ui=False, round_no=1, accept=acc)
    assert "## 上轮/同提交 findings 摘录" in b_acc and "[阻断]" in b_acc, b_acc[:600]
    b_walk = pump.gen_brief(root=root, thing="p1", step="走查", brief=brief, files=["a.py"], wt=root, out="", ui=False, round_no=2)
    assert "## 上轮/同提交 findings 摘录" in b_walk and "走查问题" in b_walk, b_walk[:600]
    print("P56OK")
PY56
)"; p56_rc=$?
case "$p56_out" in *P56OK*) p56_ok=0;; (*) p56_ok=1;; esac
[ "$p56_rc$p56_ok" = 00 ] || { echo "--56 新10 复审摘录--"; printf '%s\n' "$p56_out" | tail -25; }
ok "新10 复审/并行重跑摘录：审查 r2+、验收 r2+/同提交已有审查、界面走查 r2+ 内嵌上轮 [阻断]/[中] 与结论，r1 不摘，脱敏（含 glpat-/sk_live_/ok_live_ 与 PEM 私钥正文块）截断 ≤2500 B，gen_brief 真内嵌" $(( p56_rc | p56_ok ))

# 57. #226：已接入 .factory/design/、.factory/ui.tsv、.factory/ui-host.json 或显式 FAC_UI_DESIGN=on 的界面仓，
#     自动生成的验收/走查任务书注入 fac ui shots（--list/--out）与 _tmp/evidence/manifest.json、measure.json、双宽截图要求；
#     未接入仓、FAC_UI_DESIGN=off、需要：无界面、审查任务书不注入。
p57_out="$(python3 - "$H" "$T" <<'PY57' 2>&1
import os, subprocess, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import brief_context, pump
ui_help = subprocess.run(["bash", os.path.join(H, "scripts", "fac"), "ui", "shots", "--help"], capture_output=True, text=True)
ui_help_out = (ui_help.stdout or "") + (ui_help.stderr or "")
assert ui_help.returncode == 0 and "--list" in ui_help_out and "--out" in ui_help_out, (ui_help.returncode, ui_help_out)
os.environ.pop("FAC_UI_DESIGN", None)
os.environ.pop("FAC_UI", None)
with tempfile.TemporaryDirectory(prefix="p57-", ignore_cleanup_errors=True) as base:
    def mk(name):
        d = os.path.join(base, name)
        os.makedirs(os.path.join(d, ".factory"), exist_ok=True)
        return d
    d0 = mk("none")
    assert brief_context.uigate_design_active(root=d0) is False
    d1 = mk("design"); os.makedirs(os.path.join(d1, ".factory", "design", "board"))
    assert brief_context.uigate_design_active(root=d1) is True
    d2 = mk("tsv"); open(os.path.join(d2, ".factory", "ui.tsv"), "w").write("board\t定稿\n")
    assert brief_context.uigate_design_active(root=d2) is True
    d3 = mk("host"); open(os.path.join(d3, ".factory", "ui-host.json"), "w").write("{\"mode\":\"host-extend\"}\n")
    assert brief_context.uigate_design_active(root=d3) is True
    d4 = mk("cfg"); open(os.path.join(d4, ".factory", "config"), "w").write("FAC_UI_DESIGN=on\n")
    assert brief_context.uigate_design_active(root=d4) is True
    d5 = mk("wt"); os.makedirs(os.path.join(d5, ".factory", "design", "m"))
    assert brief_context.uigate_design_active(root=d0, wt=d5) is True
    os.environ["FAC_UI_DESIGN"] = "on"; assert brief_context.uigate_design_active(root=d0) is True
    os.environ["FAC_UI_DESIGN"] = "off"; assert brief_context.uigate_design_active(root=d1) is False
    os.environ.pop("FAC_UI_DESIGN", None)
    brief = "角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：ui\n## 判据\n- A1 [测试] 跑 → 过\n"
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}
    b_acc = pump.gen_brief(root=d1, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d1, out="", ui=True, round_no=1, accept=acc)
    for mark in ("fac ui shots", "--list", "--out", "_tmp/evidence/manifest.json", "measure.json", "双宽截图"):
        assert mark in b_acc, (mark, b_acc)
    assert "fac ui grab" not in b_acc, b_acc
    b_walk = pump.gen_brief(root=d1, thing="ui", step="走查", brief=brief, files=["site/index.html"], wt=d1, out="", ui=True, round_no=1)
    assert "fac ui shots" in b_walk and "--list" in b_walk and "--out" in b_walk and "measure.json" in b_walk and "双宽截图" in b_walk, b_walk
    b_rev = pump.gen_brief(root=d1, thing="ui", step="审查", brief=brief, files=["site/index.html"], wt=d1, out="", ui=True, round_no=1)
    assert "fac ui shots" not in b_rev, b_rev
    b_no = pump.gen_brief(root=d1, thing="ui", step="验收", brief=brief + "需要：无界面\n", files=["a.py"], wt=d1, out="", ui=False, round_no=1, accept=acc)
    assert "fac ui shots" not in b_no, b_no
    b_inact = pump.gen_brief(root=d0, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d0, out="", ui=True, round_no=1, accept=acc)
    assert "fac ui shots" not in b_inact, b_inact
    os.environ["FAC_UI_DESIGN"] = "off"
    b_off = pump.gen_brief(root=d1, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d1, out="", ui=True, round_no=1, accept=acc)
    os.environ.pop("FAC_UI_DESIGN", None)
    assert "fac ui shots" not in b_off, b_off
    os.environ["FAC_UI_DESIGN"] = "on"
    b_on = pump.gen_brief(root=d0, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d0, out="", ui=True, round_no=1, accept=acc)
    os.environ.pop("FAC_UI_DESIGN", None)
    assert "fac ui shots" in b_on, b_on
    print("P57OK")
PY57
)"; p57_rc=$?
case "$p57_out" in *P57OK*) p57_ok=0;; (*) p57_ok=1;; esac
[ "$p57_rc$p57_ok" = 00 ] || { echo "--57 #226 抓图注入--"; printf '%s\n' "$p57_out" | tail -25; }
ok "#226 已接入界面仓（design/ui.tsv/ui-host.json/FAC_UI_DESIGN=on）自动生成验收/走查任务书注入真实存在的 fac ui shots（含 --list/--out）与 manifest.json、measure.json、双宽截图；未接入/off/无界面/审查不注入" $(( p57_rc | p57_ok ))

# 57b. 设计目标链路注入：项目有 .factory/design/*/goal-trace.json 且当前活涉及界面（或 uigate_design_active 为 True）时，
#      gen_brief 生成的验收/走查/审查任务书正文末尾附「## 设计目标链路与术语表（来自 .factory/design/*/goal-trace.json）」；
#      无文件、坏 JSON、FAC_UI=no（项目配置或环境）不注入也不崩，且不破坏头部字段。
p57b_out="$(python3 - "$H" "$T" <<'PY57B' 2>&1
import json, os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
os.environ.pop("FAC_UI_DESIGN", None)
os.environ.pop("FAC_UI", None)
HEAD = "## 设计目标链路与术语表（来自 .factory/design/*/goal-trace.json）"
with tempfile.TemporaryDirectory(prefix="p57b-", ignore_cleanup_errors=True) as base:
    def mk(name, trace=None, cfg=None):
        d = os.path.join(base, name)
        os.makedirs(os.path.join(d, ".factory"), exist_ok=True)
        if cfg is not None:
            open(os.path.join(d, ".factory", "config"), "w", encoding="utf-8").write(cfg)
        if trace is not None:
            os.makedirs(os.path.join(d, ".factory", "design", "board"), exist_ok=True)
            open(os.path.join(d, ".factory", "design", "board", "goal-trace.json"), "w", encoding="utf-8").write(trace)
        return d
    good = {"v": 1, "module": "board", "source": "map.md", "goals": [{"id": "G1", "system": "web", "role": "主管", "action": "查看未跟进", "handoff": "名单交回主管", "in_scope": True, "entry_pages": ["/board"], "feature_maps": ["/board 未跟进列表"]}], "glossary": {"跟进": "对客户的回访动作"}}
    brief = "角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：ui\n## 判据\n- A1 [测试] 跑 → 过\n"
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}
    d_ok = mk("ok", json.dumps(good, ensure_ascii=False))
    for step in ("审查", "验收", "走查"):
        b = pump.gen_brief(root=d_ok, thing="ui", step=step, brief=brief, files=["site/index.html"], wt=d_ok, out="", ui=True, round_no=1, accept=acc if step == "验收" else None)
        assert HEAD in b and "G1" in b and "跟进=对客户的回访动作" in b, (step, b)
        assert b.startswith("角色："), (step, b[:80])
    assert HEAD in pump.goal_trace_context(root=d_ok, wt=d_ok, ui=False), "设计已接入时作者/非界面活也应带目标链路"
    d_none = mk("none")
    b_none = pump.gen_brief(root=d_none, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d_none, out="", ui=True, round_no=1, accept=acc)
    assert HEAD not in b_none and "G1" not in b_none, b_none
    d_bad = mk("bad", "{bad json")
    b_bad = pump.gen_brief(root=d_bad, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d_bad, out="", ui=True, round_no=1, accept=acc)
    assert HEAD not in b_bad and b_bad.startswith("角色："), b_bad
    d_no = mk("no", json.dumps(good, ensure_ascii=False), "FAC_UI=no\n")
    b_no = pump.gen_brief(root=d_no, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d_no, out="", ui=True, round_no=1, accept=acc)
    assert HEAD not in b_no and "G1" not in b_no, b_no
    os.environ["FAC_UI"] = "no"
    b_env = pump.gen_brief(root=d_ok, thing="ui", step="验收", brief=brief, files=["site/index.html"], wt=d_ok, out="", ui=True, round_no=1, accept=acc)
    os.environ.pop("FAC_UI", None)
    assert HEAD not in b_env, b_env
    print("P57BOK")
PY57B
)"; p57b_rc=$?
case "$p57b_out" in *P57BOK*) p57b_ok=0;; (*) p57b_ok=1;; esac
[ "$p57b_rc$p57b_ok" = 00 ] || { echo "--57b 设计目标链路注入--"; printf '%s\n' "$p57b_out" | tail -25; }
ok "设计目标链路注入：有 .factory/design/*/goal-trace.json 时生成任务书末尾附设计目标链路与术语表（含 G1 与术语）；无文件、坏 JSON、FAC_UI=no（项目配置或环境）不注入且不崩、头部字段不变" $(( p57b_rc | p57b_ok ))

# 58. 瞬态/永久 stuck_key：瞬态只按阻塞活名、永久只按阻塞活名与永久原因类别排序，容量/负载数字微抖不重置计时；
#     永久判定与“只剩永久出局原因”一致（混有永久+动态资源不算永久）；瞬态到阈值只 notify 一次，换阻塞活才重置。
p58_out="$(python3 - "$H" "$T" <<'PY58' 2>&1
import contextlib, io, os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump

with tempfile.TemporaryDirectory(prefix="p58-", ignore_cleanup_errors=True) as root:
    os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
    open(os.path.join(root, ".factory", "config"), "w", encoding="utf-8").write("FAC_UI=no\n")
    pump.active_project_leases = lambda r: []
    st = {}
    os.environ["FAC_PUMP_WAIT_NOTIFY_S"] = "1"
    def blockers(cpu, load):
        why = "放不下：空出核不够（要 0.5，扣后 %s：容量 4.0 − 此刻在用 %s）" % (cpu, load)
        return why, [{"job": "pbusy", "why": why, "permanent": False}]
    w1, wait1 = blockers("0.4", "3.6")
    w2, wait2 = blockers("0.35", "3.65")
    pump.update_stuck(root, st, 0, ["pbusy " + w1], waiting=wait1)
    t0 = st["stuck_since"]
    assert st["stuck_key"] == "T:pbusy", st["stuck_key"]
    pump.update_stuck(root, st, 0, ["pbusy " + w2], waiting=wait2)
    assert st["stuck_since"] == t0, "数字微抖重置了 stuck_since"
    st["stuck_since"] = t0 - 2
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        pump.update_stuck(root, st, 0, ["pbusy " + w2], waiting=wait2)
    assert buf.getvalue().count("队列在等：") == 1, buf.getvalue()
    assert st.get("wait_notify_sent") is True, st
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        pump.update_stuck(root, st, 0, ["pbusy " + w1], waiting=wait1)
    assert "队列在等：" not in buf.getvalue(), buf.getvalue()
    w3, wait3 = blockers("0.4", "3.6")
    wait3 = [dict(wait3[0], job="pother")]
    with contextlib.redirect_stdout(buf):
        pump.update_stuck(root, st, 0, ["pother " + w3], waiting=wait3)
    assert st["stuck_key"] == "T:pother" and st["stuck_since"] > t0 - 2, st
    # 永久判定必须与“只剩永久出局原因”一致：混着动态资源数字不算永久
    mixed = ["项目排除了这个场所", "空出核不够（要 0.5，扣后 0.4：容量 4.0 − 此刻在用 3.6）"]
    assert pump._placement_failure_permanent([{"reasons": mixed}]) is False, "混合动态资源原因不应判永久"
    assert pump._placement_failure_permanent([{"reasons": ["整台都装不下（要 99 核、1G，整台 4 核、8G）"]}]) is True
    assert pump._placement_failure_permanent([{"reasons": ["项目排除了这个场所"]}]) is True
    mixed_why = "放不下：本机:项目排除了这个场所；空出核不够（要 0.5，扣后 0.4：容量 4.0 − 此刻在用 3.6）"
    assert pump._permanent_blocker("pmix " + mixed_why) is False, "混有动态数字的阻塞原因不应判永久"
    stm = {}
    pump.update_stuck(root, stm, 0, ["pmix " + mixed_why])
    assert stm["stuck_key"] == "T:pmix", stm["stuck_key"]
    tm = stm["stuck_since"]
    mixed_why2 = mixed_why.replace("扣后 0.4", "扣后 0.35").replace("此刻在用 3.6", "此刻在用 3.65")
    pump.update_stuck(root, stm, 0, ["pmix " + mixed_why2])
    assert stm["stuck_since"] == tm, "混合动态数字微抖重置了 stuck_since"
    # 永久等待：stuck_key 只按阻塞活名与永久原因类别排序拼接，原因里的动态数字微抖不重置计时
    os.environ["FAC_PUMP_STUCK_S"] = "1"
    stp = {}
    def perm(cpu, mem):
        why = "放不下：本机:整台都装不下（要 99 核、1G，整台 %s 核、%sG）" % (cpu, mem)
        return why, [{"job": "pbig", "why": why, "permanent": True}]
    p1, pw1 = perm("4", "8")
    p2, pw2 = perm("3.9", "7.8")
    pump.update_stuck(root, stp, 0, ["pbig " + p1], waiting=pw1, step_mode=True)
    kp = stp["stuck_key"]
    tp = stp["stuck_since"]
    assert kp == "P:pbig:整台都装不下" and "4" not in kp, kp
    pump.update_stuck(root, stp, 0, ["pbig " + p2], waiting=pw2, step_mode=True)
    assert stp["stuck_key"] == kp and stp["stuck_since"] == tp, "永久原因里的动态数字微抖重置了 stuck_since"
    stp["stuck_since"] = tp - 2
    with contextlib.redirect_stdout(io.StringIO()):
        res = pump.update_stuck(root, stp, 0, ["pbig " + p2], waiting=pw2, step_mode=True)
    assert res == "队列派不动", res
    print("P58OK")
PY58
)"; p58_rc=$?
case "$p58_out" in *P58OK*) p58_ok=0;; (*) p58_ok=1;; esac
[ "$p58_rc$p58_ok" = 00 ] || { echo "--58 瞬态 stuck_key--"; printf '%s\n' "$p58_out" | tail -25; }
ok "瞬态/永久 stuck_key：瞬态只按阻塞活名排序、永久按阻塞活名与永久原因类别排序，容量/负载数字微抖不重置 stuck_since；混有永久+动态原因按只剩永久出局原因判不永久；到阈值只 notify 一次、永久到时限叫醒队列派不动" $(( p58_rc | p58_ok ))

# 点目录地盘（2026-12-30 线上：自动返工护栏②把 .factory/brief-check.sh、.agents/skills/… 这些点目录里的文件一律判成「扩地盘越界」，
#      切片只要碰到点目录/点文件，自动返工就全被打回主控）：_in_territory 两边都过 _norm_rel_path，只去字面的 ./ 和前导 /，不剥点目录的前导点。
#      .factory/brief-check.sh、./.factory/brief-check.sh、.agents/skills/verify-factory/features/patrol.md 按原地盘放行（护栏②照样放行自动返工）；
#      不在原地盘的 .github/workflows/check.yml、scripts/other.py 照旧拦，且只点名真越界的那些；
#      不带点的 factory/…、仓外的 ../.factory/…、同名的 .bak 都不算原地盘；普通路径（scripts/…、src/**）的判法不变
#      （负向核对：_in_territory 换回 lstrip("./")，点目录那几项全是 false、护栏②把 dot_files/dot_dir 打回“扩地盘越界”，红）
terr_out="$(python3 - "$H" <<'PYTERR'
import json, os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump_rework
T_FILE = [".factory/brief-check.sh", ".agents/skills/verify-factory/features/patrol.md"]
T_DIR = [".factory/**", "./.agents/skills/**"]
res = {}
# _in_territory：点目录、点文件按原地盘放行；仓外的、不是原地盘的照拦
res["in"] = {p: pump_rework._in_territory(p, T_FILE) for p in (
    ".factory/brief-check.sh", "./.factory/brief-check.sh", ".agents/skills/verify-factory/features/patrol.md",
    ".factory\\brief-check.sh", ".github/workflows/check.yml", "scripts/other.py", "factory/brief-check.sh", "../.factory/brief-check.sh",
    ".factory/brief-check.sh.bak")}
res["dir"] = {p: pump_rework._in_territory(p, T_DIR) for p in (
    ".factory/x/y.md", "./.factory/x.md", ".agents/skills/verify-factory/SKILL.md", ".factory-other/x.md", ".github/workflows/check.yml", "scripts/other.py")}
res["old"] = {p: pump_rework._in_territory(p, ["scripts/pump.py", "src/**"]) for p in ("scripts/pump.py", "./scripts/pump.py", "scripts/other.py", "src/a/b.py", "srcx/a.py")}
# 护栏②：改的只有点目录里的文件照样自动返工；动了不在原地盘的照旧叫主控
def guard(files, territory):
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["x"], territory=territory, files=files, audit=False)
    named = why.split("（", 1)[1].split(" 不在原地盘", 1)[0] if "（" in why else ""   # 护栏②只点名真越界的那些
    return [ok, "扩地盘越界" in why, named]
res["guard"] = {
    "dot_files": guard([".factory/brief-check.sh", "./.agents/skills/verify-factory/features/patrol.md"], T_FILE),
    "dot_dir": guard([".factory/x.md"], T_DIR),
    "github": guard([".github/workflows/check.yml"], T_FILE),
    "other": guard([".factory/brief-check.sh", "scripts/other.py"], T_FILE),
}
print(json.dumps(res, ensure_ascii=False, sort_keys=True))
PYTERR
)"; a=$?
terr_want='{"dir": {"./.factory/x.md": true, ".agents/skills/verify-factory/SKILL.md": true, ".factory-other/x.md": false, ".factory/x/y.md": true, ".github/workflows/check.yml": false, "scripts/other.py": false}, "guard": {"dot_dir": [true, false, ""], "dot_files": [true, false, ""], "github": [false, true, ".github/workflows/check.yml"], "other": [false, true, "scripts/other.py"]}, "in": {"../.factory/brief-check.sh": false, "./.factory/brief-check.sh": true, ".agents/skills/verify-factory/features/patrol.md": true, ".factory/brief-check.sh": true, ".factory/brief-check.sh.bak": false, ".factory\\brief-check.sh": true, ".github/workflows/check.yml": false, "factory/brief-check.sh": false, "scripts/other.py": false}, "old": {"./scripts/pump.py": true, "scripts/other.py": false, "scripts/pump.py": true, "src/a/b.py": true, "srcx/a.py": false}}'
[ "$terr_out" = "$terr_want" ]; b=$?
[ "$a$b" = 00 ] || echo "--点目录地盘 a=$a b=$b"$'\n'"got=$terr_out"$'\n'"want=$terr_want--"
ok "点目录地盘：.factory/、.agents/ 下的点路径按原地盘放行（护栏②照样自动返工），不在原地盘的 .github/…、scripts/other.py 照拦且只点名真越界的；不带点的、仓外的、.bak 不算，普通路径判法不变 $a$b" $(( a | b ))

# 59. 返工提交数闸与生产自动推导正反向：
#     check_rework_commits：required_items=3 时 1 个提交、2 个提交、2 真提交+1 个自动 WIP 提交都返回非空违规；3 个真提交返回空串；required_items=1 有 1 提交返回空串、0 提交返回非空。
#     check_auto_rework 不传 required_items：rounds=1 + 真实 before_head + _tmp/factory/<job>/rework-1.md（含 3 条 ## 没过的问题）时，
#       2 个真提交 ok=False 且原因含「提交数不足」（不含「禁删测试断言」误导语），补到 3 个真提交 ok=True；rounds=0 无 rework-*.md 旧场景照旧 ok=True。
#     零提交返工（before_head == HEAD）：rounds=1 + required_items=0/1 与 rounds=0 + required_items=1 均被 check_auto_rework 拦截（提交数不足）。
#     pump.write_rework 产出的返工草稿包含 form resolve 与分提交指引。
#     （负向核对：check_rework_commits 写死 len(non_wip)<2，required_items=3 配 2 提交返回空串，红；
#        check_auto_rework 不自动从 rework-1.md 推导，2 提交 ok=True，红；护栏④沿用旧文案带禁删测试断言，红；
#        write_rework 漏两条指引，红）
rwgate_out="$(python3 - "$H" "$T" <<'PYRWGATE' 2>&1
import json, os, shutil, subprocess, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, pump_rework
root = tempfile.mkdtemp(dir=os.path.abspath(T))
def git(*a, cwd=None):
    return subprocess.run(["git", "-C", cwd or root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a),
                          capture_output=True, text=True)
def ok_git(r, what):
    assert r.returncode == 0, (what, r.stderr)
    return r
try:
    ok_git(git("init", "-q"), "git init")
    os.makedirs(os.path.join(root, "src"), exist_ok=True)
    open(os.path.join(root, "src", "app.py"), "w", encoding="utf-8").write("x = 0\n")
    ok_git(git("add", "-A"), "git add"); ok_git(git("commit", "-qm", "init"), "git commit")
    base = (git("rev-parse", "HEAD").stdout or "").strip()
    def mk_wt(name):
        wt = os.path.join(root, "_tmp", "wt-" + name)
        os.makedirs(os.path.dirname(wt), exist_ok=True)
        ok_git(git("worktree", "add", "-q", "-b", "factory/" + name, wt, base), "worktree " + name)
        return wt
    def commit(wt, msg, n):
        open(os.path.join(wt, "src", "app.py"), "w", encoding="utf-8").write("x = %d\n" % n)
        ok_git(git("add", "-A", cwd=wt), "add " + msg)
        ok_git(git("commit", "-qm", msg, cwd=wt), "commit " + msg)
    # check_rework_commits 正反向
    w1 = mk_wt("rc1"); commit(w1, "真提交一", 1)
    b1 = pump_rework.check_rework_commits(wt=w1, base_ref=base, required_items=3)
    assert b1, "required_items=3 配 1 个提交应返回违规说明"
    assert pump_rework.check_rework_commits(wt=w1, base_ref=base, required_items=1) == "", "required_items=1 应返回空串"
    w2 = mk_wt("rc2"); commit(w2, "真提交一", 1); commit(w2, "真提交二", 2)
    b2 = pump_rework.check_rework_commits(wt=w2, base_ref=base, required_items=3)
    assert b2, "required_items=3 配 2 个提交应返回违规说明"
    ww = mk_wt("rcwip"); commit(ww, "真提交一", 1); commit(ww, "真提交二", 2)
    commit(ww, "fac 在被掐断时替工人保存：rwgate", 3)
    bw = pump_rework.check_rework_commits(wt=ww, base_ref=base, required_items=3)
    assert bw, "required_items=3 配 2 真提交+1 自动 WIP 提交应返回违规说明"
    w3 = mk_wt("rc3"); commit(w3, "真提交一", 1); commit(w3, "真提交二", 2); commit(w3, "真提交三", 3)
    assert pump_rework.check_rework_commits(wt=w3, base_ref=base, required_items=3) == "", "required_items=3 配 3 个真提交应返回空串"
    # check_auto_rework 生产自动推导（不传 required_items）
    job = "rwauto"
    wt = mk_wt(job)
    fd = os.path.join(root, "_tmp", "factory", job); os.makedirs(fd, exist_ok=True)
    open(os.path.join(fd, "before_head"), "w", encoding="utf-8").write(base + "\n")
    open(os.path.join(fd, "rework-1.md"), "w", encoding="utf-8").write(
        "# 返工：rwauto（第 1 轮没过）\n\n## 没过的问题\n"
        "- 审查：F1 [中] src/app.py:1：问题一；应该：改好（证据 /tmp/o1）\n"
        "- 验收：F2 [轻] src/app.py:2：问题二；应该：改好（证据 /tmp/o2）\n"
        "- 审查：F3 [中] src/app.py:3：问题三；应该：改好（证据 /tmp/o3）\n\n"
        "## 上一轮改了什么\n- src/app.py\n")
    commit(wt, "返工提交一", 1); commit(wt, "返工提交二", 2)
    ok, why = pump_rework.check_auto_rework(root=root, thing=job, max_rounds=2, rounds=1,
                                            statuses=["FAIL"], findings=["局部单测失败"], audit=False)
    assert not ok, ("2 个真提交应被自动推导闸拦下", ok, why)
    assert "提交数不足" in why and "禁删测试断言" not in why, why
    commit(wt, "返工提交三", 3)
    ok, why = pump_rework.check_auto_rework(root=root, thing=job, max_rounds=2, rounds=1,
                                            statuses=["FAIL"], findings=["局部单测失败"], audit=False)
    assert ok, ("补到 3 个真提交应放行", ok, why)
    # rounds=0 无 rework-*.md 旧场景照旧 ok=True
    ok0, why0 = pump_rework.check_auto_rework(root=root, thing="rwauto0", max_rounds=2, rounds=0,
                                              statuses=["FAIL"], findings=["局部单测失败"], audit=False)
    assert ok0, ("rounds=0 无 rework-*.md 旧场景应放行", ok0, why0)
    # 零提交返工：before_head == HEAD，rounds=1 配 required_items=0/1 与 rounds=0 显式 required_items=1 均拦
    wz = mk_wt("rwzero")
    fdz = os.path.join(root, "_tmp", "factory", "rwzero"); os.makedirs(fdz, exist_ok=True)
    open(os.path.join(fdz, "before_head"), "w", encoding="utf-8").write(base + "\n")
    assert pump_rework.check_rework_commits(wt=wz, base_ref=base, required_items=1), "required_items=1 配 0 个提交应返回违规说明"
    okz0, whyz0 = pump_rework.check_auto_rework(root=root, thing="rwzero", max_rounds=2, rounds=1,
                                                statuses=["FAIL"], findings=["局部单测失败"],
                                                required_items=0, audit=False)
    assert not okz0 and "提交数不足" in whyz0, ("零提交 rounds=1 required_items=0 应拦截", okz0, whyz0)
    okz1, whyz1 = pump_rework.check_auto_rework(root=root, thing="rwzero", max_rounds=2, rounds=1,
                                                statuses=["FAIL"], findings=["局部单测失败"],
                                                required_items=1, audit=False)
    assert not okz1 and "提交数不足" in whyz1, ("零提交 rounds=1 required_items=1 应拦截", okz1, whyz1)
    okz2, whyz2 = pump_rework.check_auto_rework(root=root, thing="rwzero", max_rounds=2, rounds=0,
                                                statuses=["FAIL"], findings=["局部单测失败"],
                                                required_items=1, audit=False)
    assert not okz2 and "提交数不足" in whyz2, ("零提交 rounds=0 required_items=1 应拦截", okz2, whyz2)
    # pump.write_rework 两条指引
    rwroot = tempfile.mkdtemp(dir=os.path.abspath(T))
    try:
        bd = os.path.join(rwroot, "_tmp", "factory", "rwguide"); os.makedirs(bd)
        open(os.path.join(bd, "brief.md"), "w", encoding="utf-8").write(
            "角色：作者\n资源：cpu=0.1 mem=0.1\n# 任务\n## 判据\n- A1 [测试] true → 退出 0\n")
        plan = {"author_job": "rwguide", "files": ["scripts/a.py"], "steps": {
            "审查": {"status": "FAIL", "out": "/tmp/o", "findings": [
                {"id": "F1", "severity": "中", "where": "scripts/a.py:1", "what": "问题", "expect": "改好"}]}}}
        text, _ = pump.write_rework(rwroot, {"rounds": {"rwguide": 1}}, "rwguide", plan)
        assert "form resolve" in text, text
        assert "多条独立修复按项分提交" in text and "不要把多条独立修复硬压进 1 个提交" in text, text
    finally:
        shutil.rmtree(rwroot, ignore_errors=True)
    print("RWGATEOK")
finally:
    shutil.rmtree(root, ignore_errors=True)
PYRWGATE
)"; a=$?
case "$rwgate_out" in *RWGATEOK*) b=0;; (*) b=1;; esac
[ "$a$b" = 00 ] || { echo "--59 返工提交数闸与自动推导--"; printf '%s\n' "$rwgate_out" | tail -40; }
ok "返工提交数闸：check_rework_commits 按 len(non_wip)<required_items 判定（1/2/2+WIP 违规、3 真提交放行、required_items=1 有提交放行、零提交拦）；check_auto_rework 不传 required_items 时从 rounds=1 + 真实 before_head + rework-1.md 的 3 条「没过的问题」自动推导，2 提交拦下且报提交数不足（不误报禁删测试断言）、3 提交放行，rounds=1/显式 required_items=1 零提交一律拦，rounds=0 旧场景照旧放行；write_rework 草稿含 form resolve 与分提交指引 $a$b" $(( a | b ))

# 60. 新127 自动 WIP 承接硬闸 + 新106 同根因累计 ≥3 轮硬停派换层正反向：
#     新127：before_head 是自动 WIP 提交且 HEAD==before_head（零编辑承接）→ check_rework_commits 与 check_auto_rework（rounds=0/required_items=0）必拦；
#            before_head..HEAD 仅新增自动 WIP 提交（fac 抢救前缀 / WIP: / [wip] 大小写不敏感）→ 必拦；
#            在自动 WIP 提交上新增 ≥1 条真实非 WIP 提交（满足 required_items）→ 放行；普通非 WIP 基线 rounds=0 required_items=0 → 不误拦。
#     新106：record_fail_sig/fail_sig_count 保序、相邻去重、最近 20 条、老状态无键不抛错；
#            同一 fail_sig 历史出现 2 次（中间穿插 sig_B、紧邻 last_fail_sig 不同）→ 第 3 次护栏③硬停派且文案含「换层」并写审计事件；
#            历史出现 1 次且穿插 sig_B（累计第 2 次、非连续）→ 不误拦；紧邻连续 2 次同 fail_sig → 既有连犯 2 轮拦截零回归。
#     （负向核对：去掉 base WIP 零编辑/仅 WIP 检查或历史累计检查，对应断言红）
wip106_out="$(python3 - "$H" "$T" <<'PYWIP106' 2>&1
import json, os, shutil, subprocess, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump_rework
root = tempfile.mkdtemp(dir=os.path.abspath(T))
def git(*a, cwd=None):
    return subprocess.run(["git", "-C", cwd or root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a),
                          capture_output=True, text=True)
def ok_git(r, what):
    assert r.returncode == 0, (what, r.stderr)
    return r
try:
    ok_git(git("init", "-q"), "git init")
    os.makedirs(os.path.join(root, "src"), exist_ok=True)
    open(os.path.join(root, "src", "app.py"), "w", encoding="utf-8").write("x = 0\n")
    ok_git(git("add", "-A"), "git add"); ok_git(git("commit", "-qm", "init"), "git commit")
    base = (git("rev-parse", "HEAD").stdout or "").strip()
    def mk_wt(name):
        wt = os.path.join(root, "_tmp", "wt-" + name)
        os.makedirs(os.path.dirname(wt), exist_ok=True)
        ok_git(git("worktree", "add", "-q", "-b", "factory/" + name, wt, base), "worktree " + name)
        return wt
    def commit(wt, msg, n):
        open(os.path.join(wt, "src", "app.py"), "w", encoding="utf-8").write("x = %d\n" % n)
        ok_git(git("add", "-A", cwd=wt), "add " + msg)
        ok_git(git("commit", "-qm", msg, cwd=wt), "commit " + msg)
        return (git("rev-parse", "HEAD", cwd=wt).stdout or "").strip()
    def before_head(name, sha):
        fd = os.path.join(root, "_tmp", "factory", name); os.makedirs(fd, exist_ok=True)
        open(os.path.join(fd, "before_head"), "w", encoding="utf-8").write(sha + "\n")
    # 辅助判定：自动 WIP 主题前缀（中英文、大小写）
    assert pump_rework.is_wip_commit_subject("fac 在被掐断时替工人保存：job")
    assert pump_rework.is_wip_commit_subject("  WIP: 续轮抢救")
    assert pump_rework.is_wip_commit_subject("[wip] 抢救")
    assert not pump_rework.is_wip_commit_subject("init") and not pump_rework.is_wip_commit_subject("wipe 修复")
    # 新127：自动 WIP 抢救提交在 HEAD 且 before_head==HEAD（零编辑承接），required_items=0 也硬拦
    w1 = mk_wt("wiphead"); wip1 = commit(w1, "fac 在被掐断时替工人保存：wiphead", 1); before_head("wiphead", wip1)
    b = pump_rework.check_rework_commits(wt=w1, base_ref=wip1, required_items=0)
    assert b and "新127" in b and "零编辑" in b and "WIP" in b, ("零编辑承接 WIP 应拦", b)
    ok, why = pump_rework.check_auto_rework(root=root, thing="wiphead", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["局部单测失败"], required_items=0, audit=False)
    assert not ok and "护栏④" in why and "新127" in why and "WIP" in why, ("零编辑承接 WIP 自动返工应拦", ok, why)
    # 新127：before_head..HEAD 仅新增自动 WIP 提交（连 WIP: 前缀也算）→ 必拦
    w2 = mk_wt("wiponly"); wip2a = commit(w2, "fac 在被掐断时替工人保存：wiponly", 1); wip2b = commit(w2, "WIP: 续轮又抢救", 2)
    before_head("wiponly", wip2a)
    b = pump_rework.check_rework_commits(wt=w2, base_ref=wip2a, required_items=0)
    assert b and "新127" in b and "仅含" in b, ("仅新增自动 WIP 提交应拦", b)
    b = pump_rework.check_rework_commits(wt=w2, base_ref=base, required_items=0)
    assert b and "新127" in b and "仅含" in b, ("普通基线到仅 WIP 区间也应拦", b)
    ok, why = pump_rework.check_auto_rework(root=root, thing="wiponly", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["局部单测失败"], required_items=0, audit=False)
    assert not ok and "新127" in why and "WIP" in why, ("仅自动 WIP 提交自动返工应拦", ok, why)
    # 新127 正向：在自动 WIP 提交上新增 ≥1 条真实非 WIP 提交（满足 required_items）→ 放行
    w3 = mk_wt("wipok"); wip3 = commit(w3, "fac 在被掐断时替工人保存：wipok", 1); before_head("wipok", wip3)
    commit(w3, "[wip] 前一条仍是 WIP 标记主题", 2)
    commit(w3, "真提交：实现修复", 3)
    assert pump_rework.check_rework_commits(wt=w3, base_ref=wip3, required_items=1) == "", "有真实非 WIP 提交应放行"
    ok, why = pump_rework.check_auto_rework(root=root, thing="wipok", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["局部单测失败"], required_items=1, audit=False)
    assert ok and "五道护栏通过" in why, ("WIP 上新增真提交应放行", ok, why)
    # 新127 正向：普通非 WIP 基线且 rounds=0、required_items=0 → 不误拦
    w4 = mk_wt("normal0"); before_head("normal0", base)
    assert pump_rework.check_rework_commits(wt=w4, base_ref=base, required_items=0) == "", "普通基线零提交不误拦"
    ok, why = pump_rework.check_auto_rework(root=root, thing="normal0", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["局部单测失败"], required_items=0, audit=False)
    assert ok and "五道护栏通过" in why, ("普通非 WIP 首轮不应误拦", ok, why)
    # 新106：辅助函数正反向（老状态无键、保序、相邻去重、最近 20 条）
    st0 = {}
    assert pump_rework.fail_sig_count(st0, "j", "A") == 0, "老状态无键应返回 0"
    assert pump_rework.record_fail_sig(st0, "j", "A") == ["A"]
    pump_rework.record_fail_sig(st0, "j", "B")
    pump_rework.record_fail_sig(st0, "j", "A")
    assert st0["fail_sig_history"]["j"] == ["A", "B", "A"], st0
    assert pump_rework.fail_sig_count(st0, "j", "A") == 2, st0
    pump_rework.record_fail_sig(st0, "j", "A")
    assert st0["fail_sig_history"]["j"] == ["A", "B", "A"], "相邻重复应去重：%r" % (st0,)
    for i in range(25):
        pump_rework.record_fail_sig(st0, "k", "sig%d" % i)
    assert len(st0["fail_sig_history"]["k"]) == 20 and st0["fail_sig_history"]["k"][0] == "sig5" \
        and st0["fail_sig_history"]["k"][-1] == "sig24", st0["fail_sig_history"]["k"]
    # 新106：同一 fail_sig 历史出现 2 次（穿插 sig_B、紧邻 last_fail_sig 不同）→ 第 3 次护栏③硬停派且含换层，写审计
    sigA = pump_rework.fail_signature(findings=["同一局部失败A"], statuses=["FAIL"])
    sigB = pump_rework.fail_signature(findings=["另一处局部失败B"], statuses=["FAIL"])
    assert sigA and sigB and sigA != sigB
    st = {}; pump_rework.record_fail_sig(st, "j106", sigA); pump_rework.record_fail_sig(st, "j106", sigB)
    pump_rework.record_fail_sig(st, "j106", sigA)
    assert pump_rework.fail_sig_count(st, "j106", sigA) == 2
    aud = tempfile.mkdtemp(dir=os.path.abspath(T))
    try:
        ok, why = pump_rework.check_auto_rework(root=aud, st=st, thing="j106", max_rounds=2, rounds=0,
                                                statuses=["FAIL"], findings=["同一局部失败A"],
                                                last_fail_sig=sigB, audit=True)
        assert not ok and "护栏③（新106）" in why and "累计已达 3 轮" in why and "原则四硬停派" in why \
            and "换层" in why, ("历史累计第 3 次应硬停派换层", ok, why)
        ev = os.path.join(aud, ".factory", "pump", "events.jsonl")
        rows = [json.loads(x) for x in open(ev, encoding="utf-8").read().splitlines() if x.strip()]
        assert any(r.get("reason") == "自动返工升级" and "新106" in str(r.get("action")) and "换层" in str(r.get("action"))
                   for r in rows), rows
    finally:
        shutil.rmtree(aud, ignore_errors=True)
    # 新106 反向：历史仅出现 1 次且穿插 sig_B（累计第 2 次、非连续）→ 不误拦，照常过护栏③
    st2 = {}; pump_rework.record_fail_sig(st2, "j106b", sigA); pump_rework.record_fail_sig(st2, "j106b", sigB)
    ok, why = pump_rework.check_auto_rework(st=st2, thing="j106b", max_rounds=2, rounds=0,
                                            statuses=["FAIL"], findings=["同一局部失败A"],
                                            last_fail_sig=sigB, audit=False)
    assert ok and "五道护栏通过" in why, ("非连续累计第 2 次不应误拦", ok, why)
    # 新106 零回归：紧邻连续 2 次同 fail_sig → 既有连犯 2 轮拦截（不是新106分支）
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"],
                                            findings=["同一局部失败A"], last_fail_sig=sigA, audit=False)
    assert not ok and "同错连犯两轮" in why and "新106" not in why, ("连犯两轮拦截零回归", ok, why)
    print("WIP106OK")
finally:
    shutil.rmtree(root, ignore_errors=True)
PYWIP106
)"; a=$?
case "$wip106_out" in *WIP106OK*) b=0;; (*) b=1;; esac
[ "$a$b" = 00 ] || { echo "--60 新127/新106 返工硬闸--"; printf '%s\n' "$wip106_out" | tail -50; }
ok "新127 自动 WIP 承接硬闸与 新106 同根因累计 ≥3 轮换层闸：零编辑承接 WIP / 仅新增自动 WIP 提交必拦（含 rounds=0 required_items=0），WIP 上新增真提交与普通基线不误拦；历史同指纹穿插异因累计第 3 次护栏③硬停派换层并写审计，仅第 2 次不误拦，紧邻连犯两轮拦截零回归；record/fail_sig_count 保序相邻去重限 20 条兼容老状态 $a$b" $(( a | b ))

# 61. pump.conclude() 真实主路径与 decide() 多轮失败累计历史（新106 主路径回归）：
#     conclude() 连续/非连续跑多轮：第 1 轮 sigA → fail_sig_history[thing]=[sigA]；第 2 轮 sigB → [sigA,sigB]；
#     第 3 轮 sigA（max_rounds 拦下轮次已满也必须落盘）→ [sigA,sigB,sigA] 且 last_fail_sig/历史持久化到 state.json；
#     主控重派 rounds 归零后第 4 轮 sigC → [sigA,sigB,sigA,sigC]；第 5 轮 sigA（紧邻 last_fail_sig=sigC != sigA）
#     → conclude 调真实 check_auto_rework 命中护栏③（新106），停自动返工、发「要返工」事件且含「换层」；
#     decide() 被拦下（轮次已满 / 新106）同样落盘 last_fail_sig 与 fail_sig_history，与 conclude 语义一致。
#     （负向核对：conclude/decide 任一入口不 record_fail_sig、拦下分支不持久化或 decide 判定后丢历史，对应断言红）
conc_out="$(python3 - "$H" "$T" <<'PYCONC106' 2>&1
import contextlib, io, json, os, shutil, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, pump_rework
root = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
    open(os.path.join(root, ".factory", "config"), "w").write("FAC_UI=no\n")
    os.environ["FAC_AUTO_REWORK"] = "2"
    thing = "c106"
    brief = "角色：作者\n地盘：src/**\n资源：cpu=0.1 mem=0.1\n# 任务\n## 判据\n- A1 [测试] true\n"
    fd = os.path.join(root, "_tmp", "factory", thing); os.makedirs(fd)
    open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(brief)
    def plan_of(problem):
        return {"author_job": thing, "files": [], "said": False, "auto": True,
                "steps": {
                    "审查": {"job": thing + "-审查", "status": "FAIL", "out": "/tmp/o-" + thing + "-审查",
                             "why": problem, "problems": [problem]},
                    "验收": {"job": thing + "-验收", "status": "PASS", "out": "/tmp/o-" + thing + "-验收"},
                    "CI": {"job": thing + "-CI", "status": "PASS", "out": "/tmp/o-" + thing + "-CI"}}}
    P = "审查问题：局部断言失败"
    Q = "审查问题：另一处局部缺陷"
    R = "审查问题：第三处局部缺陷"
    sigA = pump_rework.fail_signature(plan=plan_of(P))
    sigB = pump_rework.fail_signature(plan=plan_of(Q))
    sigC = pump_rework.fail_signature(plan=plan_of(R))
    assert sigA and sigB and sigC and len({sigA, sigB, sigC}) == 3
    st = {}
    qb = os.path.join(root, ".factory", "queue", thing, "brief.md")
    def run_round(problem):
        st.setdefault("checks", {})[thing] = plan_of(problem)
        buf = io.StringIO(); woke = None
        try:
            with contextlib.redirect_stdout(buf):
                pump.conclude(root, st, thing, True)
        except pump.Wake as w:
            woke = w
            buf.write("叫醒：{}：{}".format(w.reason, w.action))
        return buf.getvalue(), woke
    def disk():
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as fh:
            return json.load(fh)
    # 第 1 轮 sigA：真实 conclude 自动返工放行并落历史 [sigA]
    out1, w1 = run_round(P)
    assert w1 is None and os.path.isfile(qb) and "第 1 轮" in out1, (out1, w1)
    d1 = disk()
    assert d1["fail_sig_history"][thing] == [sigA] and d1["last_fail_sig"][thing] == sigA, d1
    pump.dequeue(root, thing)
    # 第 2 轮 sigB：历史 [sigA, sigB]
    out2, w2 = run_round(Q)
    assert w2 is None and os.path.isfile(qb), (out2, w2)
    d2 = disk()
    assert d2["fail_sig_history"][thing] == [sigA, sigB] and d2["last_fail_sig"][thing] == sigB, d2
    pump.dequeue(root, thing)
    # 第 3 轮 sigA：max_rounds=2 拦下（轮次已满）也必须落入历史 [sigA, sigB, sigA] 并持久化
    out3, w3 = run_round(P)
    assert w3 is not None and w3.reason == "要返工" and "轮次已满" in w3.action, (out3, w3)
    assert not os.path.isfile(qb), "轮次已满不得自动入队"
    d3 = disk()
    assert d3["fail_sig_history"][thing] == [sigA, sigB, sigA] and d3["last_fail_sig"][thing] == sigA, d3
    # 主控手动重派：rounds 重置后第 4 轮 sigC，自动返工放行并落历史
    st["rounds"][thing] = 0
    out4, w4 = run_round(R)
    assert w4 is None and os.path.isfile(qb), (out4, w4)
    d4 = disk()
    assert d4["fail_sig_history"][thing] == [sigA, sigB, sigA, sigC] and d4["last_fail_sig"][thing] == sigC, d4
    pump.dequeue(root, thing)
    # 第 5 轮 sigA：紧邻 last_fail_sig=sigC != sigA，历史累计第 3 次 → 护栏③（新106）硬停并含换层
    out5, w5 = run_round(P)
    assert w5 is not None and w5.reason == "要返工", (out5, w5)
    assert "护栏③（新106）" in w5.action and "换层" in w5.action and "原则四硬停派" in w5.action, w5.action
    assert not os.path.isfile(qb), "新106 触发后不得自动入队"
    d5 = disk()
    assert d5["fail_sig_history"][thing] == [sigA, sigB, sigA, sigC, sigA] and d5["last_fail_sig"][thing] == sigA, d5
    ev = open(os.path.join(root, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "新106" in ev and "换层" in ev and "要返工" in ev, ev
    # decide() 被拦下时与 conclude() 一致：同样落盘 last_fail_sig 与 fail_sig_history
    def mk_ctx():
        def emit(root_, st_, reason, action, job="", level="notify", step_mode=False):
            raise pump.Wake(reason, action, job, level)
        return pump_rework.ctx_of(emit, True, set(), lambda *a: None, pump.save_state, lambda *a: None)
    def rw_of(problem, key=1.0):
        return {"key": key, "parts": {"审查": {"verdict": "FAIL", "engine": "zcode", "report": "",
                                                "problems": [problem], "note": ""}}}
    sigD = pump_rework.fail_signature(findings=[P])
    sigE = pump_rework.fail_signature(findings=[Q])
    assert sigD and sigE and sigD != sigE
    # decide 被轮次已满拦下：新指纹也要写入 last_fail_sig 与 fail_sig_history 并持久化
    dt1 = "d106a"
    st_d = {"rounds": {dt1: 2}}
    raised = False
    try:
        pump_rework.decide(root, st_d, dt1, rw_of(P), brief, mk_ctx())
    except pump.Wake as w:
        raised = True
        assert w.reason == "要返工" and "轮次已满" in w.action, (w.reason, w.action)
    assert raised, "decide 拦下应叫醒"
    dd = disk()
    assert dd["last_fail_sig"][dt1] == sigD and dd["fail_sig_history"][dt1] == [sigD], dd
    # decide 被新106拦下：last_fail_sig 更新为当轮指纹并持久化，历史累计不丢
    dt2 = "d106b"
    st_d2 = {"last_fail_sig": {dt2: sigE}, "fail_sig_history": {dt2: [sigD, sigE, sigD]}}
    raised = False
    try:
        pump_rework.decide(root, st_d2, dt2, rw_of(P), brief, mk_ctx())
    except pump.Wake as w:
        raised = True
        assert w.reason == "要返工" and "护栏③（新106）" in w.action and "换层" in w.action, (w.reason, w.action)
    assert raised, "decide 新106 应叫醒"
    dd2 = disk()
    assert dd2["last_fail_sig"][dt2] == sigD and dd2["fail_sig_history"][dt2] == [sigD, sigE, sigD], dd2
    ev2 = open(os.path.join(root, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "护栏③（新106）" in ev2 and "换层" in ev2, ev2
    print("CONC106OK")
finally:
    shutil.rmtree(root, ignore_errors=True)
PYCONC106
)"; a=$?
case "$conc_out" in *CONC106OK*) b=0;; (*) b=1;; esac
[ "$a$b" = 00 ] || { echo "--61 conclude/decide 多轮失败累计历史--"; printf '%s\n' "$conc_out" | tail -50; }
ok "pump.conclude 真实主路径累计历史回归与 decide 一致：连续/非连续多轮失败（sigA→sigB→sigA 即使轮次已满被拦也落 history 并持久化，主控重派 rounds 归零后 sigC 再 sigA）触发真实护栏③（新106）硬停返工且事件含换层；decide 被轮次已满/新106拦下同样落盘 last_fail_sig 与 fail_sig_history $a$b" $(( a | b ))

# 62. 旧散文审查报告采集：PROBLEM_RE/显式严重度标签覆盖 [阻断]/[严重]/[高]/[中]/[中危]/[blocker]/[critical]/[high]/[major]/[medium]/【阻断】
#     与 阻断/失效/越界/应改；不误采 无阻断/非阻断/0 阻断/无新增问题/未见失效 等否定句；[阻断] 行直通护栏②硬停自动返工
prose_out="$(python3 - "$H" "$T" <<'PYPROSE' 2>&1
import os, shutil, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, pump_rework
root = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    out = os.path.join(root, "_tmp", "factory", "p1-审查", "out-zcode")
    os.makedirs(out)
    report = "\n".join([
        "轮次：r1",
        "[阻断] scripts/pump.py:4234 累计闸失效。应改：切检查",
        "[低] scripts/a.py:1 文案建议对齐",
        "- [blocker] a.py:2 broken",
        "[critical] a.py:3 broken",
        "[high] a.py:4 broken",
        "[major] a.py:5 broken",
        "[medium] a.py:6 broken",
        "[严重] a.py:7 broken",
        "[高] a.py:8 broken",
        "[中] a.py:9 broken",
        "[中危] a.py:10 broken",
        "【阻断】a.py:11 broken",
        "[Blocker] a.py:12 broken",
        "纯关键词行：累计闸失效",
        "纯关键词行：路径越界",
        "纯关键词行：应改这里",
        "检查结果：无阻断，未见任何失效，无新增问题",
        "- 非阻断说明",
        "- 0 阻断",
        "结论：NO",
    ]) + "\n"
    open(os.path.join(out, "stdout.txt"), "w", encoding="utf-8").write(report)
    probs = pump.prose_problems(out)
    assert probs and probs[0].startswith("[阻断] scripts/pump.py:4234"), probs
    assert any("[低]" in x for x in probs), probs
    for tag in ("[blocker]", "[critical]", "[high]", "[major]", "[medium]", "[严重]", "[高]", "[中]", "[中危]", "【阻断】", "[Blocker]"):
        assert any(tag in x for x in probs), (tag, probs)
    for kw in ("累计闸失效", "路径越界", "应改这里"):
        assert any(kw in x for x in probs), (kw, probs)
    for neg in ("检查结果", "非阻断说明", "0 阻断"):
        assert not any(x.startswith(neg) or x == neg for x in probs), (neg, probs)
    ok, why = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=probs, audit=False)
    assert not ok and "护栏②" in why and "阻断" in why and "主控" in why, (ok, why)
    ok2, why2 = pump_rework.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=[probs[0]], audit=False)
    assert not ok2 and "护栏②" in why2 and "阻断" in why2, (ok2, why2)
    print("PROSEOK")
finally:
    shutil.rmtree(root, ignore_errors=True)
PYPROSE
)"
prose_rc=$?
case "$prose_out" in *PROSEOK*) prose_ok=0;; (*) prose_ok=1;; esac
[ "$prose_rc$prose_ok" = 00 ] || { echo "--62 prose_problems 护栏②--"; printf '%s\n' "$prose_out" | tail -40; }
ok "旧散文审查报告 [阻断]/[blocker]/[critical]/[high]/[major]/[medium]/[严重]/[高]/[中]/[中危]/【阻断】与 阻断/失效/越界/应改 均被 prose_problems 采入，否定结论句不误采；[阻断] 行直通 check_auto_rework 护栏②硬停并含阻断理由 $prose_rc$prose_ok" $(( prose_rc | prose_ok ))

# 63. ci_stuck_closing 尊重用户停止标记：本地 -ci 进程已退、仅占位 stdout.txt 且落盘 stopped_by_user/dropped_by_user 时
#     不补写假 ENV result.json/rc，finalize_ci 按标记记 DROPPED（--drop）/ BLOCKED（普通人工停止）；撤掉标记同场景照旧补写 ENV（防退化）
cistuck_out="$(python3 - "$H" "$T" <<'PYCISTUCK' 2>&1
import json, os, shutil, sys, tempfile, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, forms
base = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    def build(name, marker_name="", marker_text=""):
        root = os.path.join(base, name)
        os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
        thing, job = name, name + "-ci"
        fd = os.path.join(root, "_tmp", "factory", job)
        out = os.path.join(fd, "out-ci")
        os.makedirs(out, exist_ok=True)
        forms.atomic_write(os.path.join(out, "stdout.txt"), pump.CI_PLACEHOLDER + "\n")
        started = time.time() - 10
        if marker_name:
            forms.atomic_write(os.path.join(fd, marker_name), marker_text.format(epoch="%.6f" % time.time()))
        info = {"pid": 0, "proc_start": "", "engine": "", "role": "CI", "ci": True, "thing": thing,
                "started": started, "round": "", "brief_hash": "", "planned": None, "launching": False}
        st = {"checks": {thing: {"author_job": thing, "files": [], "said": False, "auto": True,
                                 "steps": {"CI": {"job": job, "status": "", "tries": 0, "out": out}}}},
              "inflight": {job: dict(info)}, "rounds": {}}
        return root, thing, job, out, st
    for name, mname, mtext in (
        ("dropm", "dropped_by_user", "状态：dropped_by_user\n动作：drop\nepoch：{epoch}\n"),
        ("stopdrop", "stopped_by_user", "状态：stopped_by_user\n动作：drop\nepoch：{epoch}\n"),
    ):
        root, thing, job, out, st = build(name, mname, mtext)
        why = pump.ci_stuck_closing(root, st, job, st["inflight"][job], {})
        assert why == "", (name, why)
        assert not os.path.exists(os.path.join(out, "result.json")) and not os.path.exists(os.path.join(out, "rc")), name
        pump.finalize_finished(root, st, {}, step_mode=True)
        saved = json.load(open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8"))
        x = saved["checks"][thing]["steps"]["CI"]
        assert x["status"] == "DROPPED" and "取消" in x["why"], (name, x)
        assert not os.path.exists(os.path.join(out, "result.json")), name
    root, thing, job, out, st = build("stopkeep", "stopped_by_user", "状态：stopped_by_user\nepoch：{epoch}\n")
    why = pump.ci_stuck_closing(root, st, job, st["inflight"][job], {})
    assert why == "" and not os.path.exists(os.path.join(out, "result.json")), why
    pump.finalize_finished(root, st, {}, step_mode=True)
    saved = json.load(open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8"))
    x = saved["checks"][thing]["steps"]["CI"]
    assert x["status"] == "BLOCKED" and "人工停止" in x["why"], x
    assert not os.path.exists(os.path.join(out, "result.json"))
    root, thing, job, out, st = build("nomark")
    why = pump.ci_stuck_closing(root, st, job, st["inflight"][job], {})
    assert why and "异常中断" in why, why
    res = json.load(open(os.path.join(out, "result.json"), encoding="utf-8"))
    assert res["status"] == "ENV" and res["source"] == "factory", res
    assert open(os.path.join(out, "rc"), encoding="utf-8").read().strip() == "3"
    print("CISTUCKOK")
finally:
    shutil.rmtree(base, ignore_errors=True)
PYCISTUCK
)"
cistuck_rc=$?
case "$cistuck_out" in *CISTUCKOK*) cistuck_ok=0;; (*) cistuck_ok=1;; esac
[ "$cistuck_rc$cistuck_ok" = 00 ] || { echo "--63 ci_stuck_closing 停止标记--"; printf '%s\n' "$cistuck_out" | tail -40; }
ok "ci_stuck_closing 最先尊重 stopped_by_user/dropped_by_user：本地 CI 已退仅占位时返回空、不写假 ENV，finalize_finished 记 DROPPED/BLOCKED；撤掉标记同场景仍补写 ENV 防退化 $cistuck_rc$cistuck_ok" $(( cistuck_rc | cistuck_ok ))
