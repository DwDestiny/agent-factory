echo "== 泵一步（--step）和调度室接口（全在本机假工人，不连真机器）"
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"   # macOS 没有 timeout
CF="$HOME/.config/factory"; mkdir -p "$CF/ext"
cd "$T/r" || exit 2
rm -rf "$CF/leases" "$CF/probe" "$CF/dispatch" .factory/queue .factory/pump; rm -f "$CF/places" .factory/places
printf 'FAC_UI=no\n' > .factory/config   # 缺省当纯命令行项目；ui 那条用例自己拿掉再恢复
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
wt="$1"; brf="$2"; out="$3"; job=$(basename "$(dirname "$out")")
rc=0; say=""
submit_form() {   # $1 PASS/FAIL $2 why：用真 form 交结果表（forms.py 核）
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
case "$job" in *pqlim*) : > "$out/ratelimit.txt" ;; *pqout*) rc=1; : > "$out/quota-exhausted.txt" ;; esac
case "$job" in
  *sbad*) rc=3 ;;
  *slowlong*) sleep 12 ;;
  *slow*) sleep 4 ;;
  prst) if [ "${FAC_WORKER_ROLE:-}" = 作者 ] && grep -q '^类型：返工' "$2" 2>/dev/null; then sleep 3; else sleep 0.2; fi ;;   # 返工那件留时间杀泵
  pmm*) sleep 1 ;;
  *) sleep 0.2 ;;
esac
case "$job" in
  *fen*-验收) say="$(printf '上一轮写的是：\n```\nVERIFIED\n```\n> VERIFIED\n结论：判不了')" ;;
  *nv*-验收) say='- 结论：**NOT_VERIFIED**；证据写了' ;;
  *no1*) say="结论：NO" ;;
  praw-验收|prst-验收) if [ -f "$(dirname "$out")/again" ]; then say="结论：YES"; else say=$'结论：NO\n[阻断] a.py:3 保存时丢字段。怎样算改好：保存后字段还在'; : > "$(dirname "$out")/again"; fi ;;   # 第一次 NO、返工后 YES
  p3no-验收) say=$'结论：NO\n[阻断] c.py:1 还是错。怎样算改好：改对 c.py' ;;
  *-审查|*-验收|*-走查) say="结论：YES" ;;
esac
printf '%s\n' "${4:-}" > "$out/tmo"
case "$job" in
  *-审查|*-验收|*-走查) ;;   # 评审、验收、走查不改产品代码
  *) echo "$job $RANDOM" >> "$1/change.txt"; git -C "$1" add change.txt 2>/dev/null && git -C "$1" commit -qm "$job 作者改动" 2>/dev/null || : ;;
esac
case "$job" in
  *-验收|*-走查)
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
# 结果表（forms.py）：有判据就逐条记，再交表；故意没结论的那几类不交
if [ "${FAC_WORKER_ROLE:-}" != "作者" ]; then
  case "$job" in
    *pround*|*pinc*|*fen*|*novd*|*wronground*) ;;
    *nv*|*no1*) submit_form FAIL "下单走不通" ;;
    *-审查|*-验收|*-走查) submit_form PASS "逐条核过" ;;
    *) case "${FAC_WORKER_ROLE:-}" in 审查|验收|走查) submit_form PASS "逐条核过" ;; esac ;;
  esac
fi
engn="${out##*/out-}"
case "$job" in
  *efdown*|*ef502*|*ef401*|*efquick*|*efexpl*|*efmachine*) if [ "$engn" = zcode ]; then
    case "$job" in
      *efdown*) printf 'HTTP 404 model_not_found: model is not found\n' > "$out/stderr.txt" ;;
      *ef502*) printf 'HTTP 502 Bad Gateway from upstream\n' > "$out/stderr.txt" ;;
      *ef401*) printf 'HTTP 401 Unauthorized: invalid api key\n' > "$out/stderr.txt" ;;
      *efexpl*) printf '上游故障 明说 relay 502\n' > "$out/engine-fault.txt" ;;
      *efmachine*) printf '远程连不上\n' > "$out/envfail" ;;   # fac 已经认下的机器毛病
      *efquick*) : ;;   # 一个字没写、一步没干就退
    esac
    echo 1 > "$out/rc"; exit 1
  fi ;;
  *efboth*) if [ "$engn" = zcode ] || [ "$engn" = devin ]; then   # 两家各倒各的：zcode 下架、devin 登录失效
    [ "$engn" = devin ] && printf 'HTTP 401 Unauthorized: invalid api key\n' > "$out/stderr.txt"
    [ "$engn" = zcode ] && printf 'HTTP 404 model_not_found: model is not found\n' > "$out/stderr.txt"
    echo 1 > "$out/rc"; exit 1
  fi ;;
esac
printf '报告\n%s\n' "$say" > "$out/stdout.txt"
echo "$rc" > "$out/rc"; exit "$rc"
E
cp "$EN/zcode" "$EN/devin"; chmod +x "$EN/zcode" "$EN/devin"
export FAC_ENGINES="zcode devin"
legacy_start_ready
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
clnef() { rm -rf "$CF/engine-faults"; rm -f "$CF/cooldown/zcode" "$CF/cooldown/devin"; }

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

# ps2-sus. 闸要的文件补上自动解除挂起（#72）：任务书一个字没改，挂起中不派；补上 _tmp/factory/<活名>/premise.md 后自动解除照派
#          （负向核对：挂起只认任务书指纹，补了 premise.md 还停着，第二条红）
cln; qjob psus 作者 zcode 0.5 ""
python3 - "$H" "$PWD" <<'PYSUS'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
root = sys.argv[2]
st = pump.load_state(root)
pump.suspend_job(root, st, "psus", "共同前提")
pump.save_state(root, st)
PYSUS
# 负向核对（补上 premise.md 自动解除挂起）：让 gate_sig 只算任务书指纹、不看 _tmp/factory/<活名>/premise.md，补上后仍停着，c/d/e 红
runstep 1; a=$?
J="$(jj)"; hasf "$J" '"suspended": ["psus"]' && hasf "$J" '"launched": []'; b=$?
mkdir -p _tmp/factory/psus; printf '# 这几轮的共同前提\n这次改了任务书没写清的地方\n' > _tmp/factory/psus/premise.md
runstep 1; c=$?
grep -q '^派：psus' "$T/step.out" && grep -q '挂起解除：psus（闸要的文件补上或改过了）' "$T/step.out"; d=$?
J="$(jj)"; hasf "$J" '"suspended": []'; e=$?
[ "$a$b$c$d$e" = 00000 ]; r=$?; [ $r = 0 ] || { echo "--ps2-sus a=$a b=$b c=$c d=$d e=$e--"; cat "$T/step.out"; }
ok "泵一步·闸要的文件（premise.md）补上，挂起自动解除照派，不用改任务书" $r
killsteps; cln; rm -rf _tmp/wt-psus _tmp/factory/psus

# ps2a. 检查这一段全归工厂（第 2 轮）：作者交活不再写“交活了”叫醒，工厂自动排审查、验收；各道有结果只写一条合并结论事件
#       （① 作者交活自动排、时限照任务书给的 90 分钟；② 全过只写一条“可以合了”，没有单独的审查/验收 YES；③ NOT_VERIFIED 认成没过，
#        合并结论“要返工”带问题草稿，不报判不了；④ 同一件第二轮同样的没过照样再写一条事件；⑤ 判不了没结论自动重跑 2 次才叫人）
#      （负向核对：① 不排检查或写“交活了”，红；② 各道单独写事件，事件数不对，红；③ NOT_VERIFIED 当判不了，红；④ 去重不掉第二轮事件，红）
evr() { python3 -c 'import json,sys
n=0
try:
    for l in open(".factory/pump/events.jsonl",encoding="utf-8"):
        try: d=json.loads(l)
        except ValueError: continue
        if d.get("job")==sys.argv[1] and d.get("reason")==sys.argv[2]:
            try: n+=int(d.get("count",1) or 1)
            except (TypeError,ValueError): n+=1
except OSError: pass
print(n)' "$1" "$2"; }
reap1() { local i; for i in $(seq 1 60); do gone; runstep 0; [ "$(evr "$1" "$2")" = "$3" ] && return 0; sleep 0.2; done; return 1; }
reapn() { local i; for i in $(seq 1 120); do gone; runstep 2; [ "$(evr "$1" "$2")" = "$3" ] && return 0; sleep 0.2; done; return 1; }
cln; qjob plone 作者 zcode 0.5 "- 时限：90 分钟。到七成就收尾"; runstep 1; gone; runstep 0
[ -f .factory/queue/plone-审查/brief.md ] && [ -f .factory/queue/plone-验收/brief.md ] && [ "$(evr plone 交活了)" = 0 ]; a=$?
[ "$(cat _tmp/factory/plone/out-zcode/tmo)" = 5400 ] && ! grep -q '^时限：30 分钟' _tmp/factory/plone/brief.md; e=$?
runstep 2; reap1 plone 可以合了 1; b=$?
[ "$(evr plone 可以合了)" = 1 ] && [ "$(evr plone 验收 YES)" = 0 ] && [ "$(evr plone 审查 YES)" = 0 ] && grep -q 'plone' .factory/queue/ready.tsv; b=$((b+$?))
cln; qjob pnv 作者 zcode 0.5 ""; runstep 1; gone; runstep 0; runstep 2; reap1 pnv 要返工 1; c=$?
[ "$(cut -f6 _tmp/factory/pnv-验收/accept.tsv)" = NOT_VERIFIED ] && [ "$(evr pnv 验收 判不了)" = 0 ] && grep -q '下单走不通' _tmp/factory/pnv/rework-1.md; c=$((c+$?))
oldid="$(python3 -c 'import json; rows=[json.loads(l) for l in open(".factory/pump/events.jsonl",encoding="utf-8") if l.strip()]; r=[x for x in rows if x.get("job")=="pnv" and x.get("reason")=="要返工"]; print(r[-1].get("id") if r else "")' 2>/dev/null)"
qjob pnv 作者 zcode 0.5 ""; runstep 1; gone; runstep 0; runstep 2; reap1 pnv 要返工 1; d=$?   # 同一件只留最新一条
python3 -c 'import json,sys; rows=[json.loads(l) for l in open(".factory/pump/events.jsonl",encoding="utf-8") if l.strip()]; r=[x for x in rows if x.get("job")=="pnv" and x.get("reason")=="要返工"]; sys.exit(0 if len(r)==1 and (str(r[0].get("id"))!=sys.argv[1] or int(r[0].get("count",1) or 1)>=2) else 1)' "$oldid"; d=$((d+$?)); [ -s _tmp/factory/pnv/rework-2.md ]; d=$((d+$?))
cln; qjob ptwo 作者 zcode 0.5 ""; runstep 1; gone; runstep 0; runstep 2; reap1 ptwo 可以合了 1; b=$((b+$?))
[ "$(evr ptwo 可以合了)" = 1 ] && [ "$(evr ptwo 审查 YES)" = 0 ] && [ "$(evr ptwo 验收 YES)" = 0 ]; b=$((b+$?))
cln; qjob pfen 作者 zcode 0.5 ""; runstep 1; gone; runstep 0; runstep 2; reapn pfen 要决定 1; d=$((d+$?))
[ "$(cut -f6 _tmp/factory/pfen-验收/accept.tsv)" = INCONCLUSIVE ] && [ "$(evr pfen 可以合了)" = 0 ] && [ "$(evr pfen 验收 判不了)" = 0 ]; d=$((d+$?))
rm -f _tmp/factory/pfen-验收/out-devin/result.json; printf '%s\n' '```' VERIFIED '```' > _tmp/factory/pfen-验收/out-devin/stdout.txt; [ -z "$(bash "$F" result pfen-验收 | cut -f2)" ]; h=$?   # 代码块、引用里的 VERIFIED 不算过
rm -f _tmp/factory/pfen-验收/out-devin/result.json; printf 'VERIFIED\n轮次：%s；体检：0；跳过的地图行：无\n' "$(cat _tmp/factory/pfen-验收/round)" > _tmp/factory/pfen-验收/out-devin/stdout.txt; [ "$(bash "$F" result pfen-验收 | cut -f2)" = YES ]; h=$((h+$?))   # 轮次后面同一行接着写别的
qjob pdes 调研 zcode 0.5 "时限：08 分钟"; runstep 1; reap1 pdes 交活了 1 && [ "$(cat _tmp/factory/pdes/out-zcode/tmo)" = 480 ]; f=$?
[ "$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import pump; print([pump.brief_seconds(x)//60 for x in ("时限：大约 90 分钟","- 时限：45 分钟（到七成收尾）","时限：0 分钟","时限：9999 分钟","没写")])' "$H")" = "[90, 45, 30, 180, 30]" ]; g=$?
[ "$a$b$c$d$e$f$g$h" = 00000000 ]; r=$?; [ $r = 0 ] || { echo "--ps2a 调研=$f 非验收或时限写法=$g a=$a b=$b c=$c d=$d 时限=$e h=$h--"; cat .factory/pump/events.jsonl "$T/step.out"; }
ok "泵一步·检查归工厂：作者交活自动排检查不叫醒；全过只写一条可以合了；NOT_VERIFIED 认成没过进返工草稿；第二轮同样结果照样再写；没结论自动重跑 2 次才叫人；时限照任务书写的给" $r

# ps2b. 干完了、远程那份没收干净（占用标着保留、起它的进程已退）：输出目录有 envfail，不排下游审查/验收/CI，任务书回队挂起待恢复；
#      只记一次拉回失败事件，不占核；工人没确认停的保留占用照样占着
#      （负向核对：作者 envfail 护栏不拦，排了审查/验收 brief，b/d 红；active_project_leases 不剔掉它，一直当在跑，没有事件，红；free_detail 不看 idle，空出核少 4，红；带 idle 的也没区分，第二条占用不扣，红）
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
runstep 0; a=$?; python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "pheld" in (d.get("suspended") or {}) and not d.get("author_done",{}).get("pheld") and not d.get("checks",{}).get("pheld") else 1)'; b=$?
J="$(jj)"; hasf "$J" '"inflight": 0' && hasf "$J" '"cpu": 0.0' && hasf "$J" '"suspended": ["pheld"]'; c=$?
runstep 0; runstep 0; [ "$(evr pheld 拉回失败)" = 1 ] && [ "$(evr pheld 交活了)" = 0 ] && [ -f .factory/queue/pheld/brief.md ] && [ ! -f .factory/queue/pheld-审查/brief.md ] && [ ! -f .factory/queue/pheld-验收/brief.md ] && grep -q '"job": "pheld", "reason": "拉回失败"' .factory/pump/events.jsonl && [ "$(grep -c '拉回或清理没成' .factory/pump/events.jsonl)" = 1 ]; d=$?
python3 "$H/scripts/placing.py" hold --path "$CF/leases/fh__r__pheld-zcode" --why x --idle; python3 - "$H" "$CF/leases/fh__r__pheld-zcode" <<'PYI'; e=$?
import json,sys
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
f={"cpu":8,"loadfree":8,"memfree":8}; x=json.load(open(sys.argv[2])); y=dict(x); y.pop("idle")
sys.exit(0 if placing.free_detail(f,[x])[0]==8 and placing.free_detail(f,[y])[0]<8 else 1)
PYI
[ "$a$b$c$d$e$u" = 000000 ] && [ "$(cat "$T/unre")" = "1 0" ]; r=$?; [ $r = 0 ] || { echo "--ps2b 步=$a 不排=$b 不占=$c 只一次=$d idle=$e 健康=$u $(cat "$T/unre")--"; cat .factory/pump/events.jsonl 2>/dev/null; python3 -c 'import json; print(json.load(open(".factory/pump/state.json")))' 2>/dev/null; }
ok "泵一步·作者输出 envfail 拉回失败：不排下游审查/验收，任务书回队挂起待恢复、只记一次原因，工人停了的不占核；干完 5 分钟没人收的 fac health 报出来" $r
# ps2b2. 作者排队超时也会写 envfail（fac run 退 75，placement.err 写着排队超过）：那是等位不是拉回失败，
#        静默回队重试、不进 suspended、不写拉回失败事件、不排下游
#        （负向核对：envfail 护栏抢在 placement_waited_out 前触发，任务挂起并写拉回失败事件，b/c/d 红）
cln; qjob pwaitq 作者 zcode 0.5 ""; runstep 1; gone; mkdir -p _tmp/factory/pwaitq/out-zcode
printf '排队超时没派出去：排队超过 0 分钟，各处都放不下\n' > _tmp/factory/pwaitq/out-zcode/envfail
printf '没派出去：排队超过 0 分钟，各处都放不下\n' > _tmp/factory/pwaitq/out-zcode/placement.err
printf '75\n' > _tmp/factory/pwaitq/out-zcode/rc; rm -f _tmp/factory/pwaitq/out-zcode/stdout.txt
runstep 0; a=$?; python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "pwaitq" not in (d.get("suspended") or {}) and not d.get("author_done",{}).get("pwaitq") and not d.get("checks",{}).get("pwaitq") else 1)'; b=$?
J="$(jj)"; hasf "$J" '"inflight": 0' && hasf "$J" '"cpu": 0.0' && hasf "$J" '"suspended": []'; c=$?
[ "$(evr pwaitq 拉回失败)" = 0 ] && [ -f .factory/queue/pwaitq/brief.md ] && [ ! -f .factory/queue/pwaitq-审查/brief.md ] && [ ! -f .factory/queue/pwaitq-验收/brief.md ] && grep -q '竞争后放不下，回队等位' "$T/step.out"; d=$?
[ "$a$b$c$d" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--ps2b2 步=$a 状态=$b 不占=$c 回队不挂=$d--"; cat "$T/step.out"; cat .factory/pump/events.jsonl 2>/dev/null; python3 -c 'import json; print(json.load(open(".factory/pump/state.json")))' 2>/dev/null; }
ok "泵一步·作者排队超时写 envfail 仍按等位静默回队重试：不挂起、不写拉回失败事件、不排下游" $r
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


# pse0. 工人故障识别：明说 engine-fault.txt 先信；没写从 stderr 认下架/502/401；一步没干就退认起不来；
#      认不出的、已经写 envfail 的机器毛病都不能认成工人故障（负向核对：少认一类、把 envfail 也认进去、冷却不翻倍或不封顶，红）
cln; clnef
PYTHONPATH="$H/scripts" python3 - <<'PYE0'
import os, tempfile, time
import enginefault

def case(files, rc=1):
    d = tempfile.mkdtemp()
    for name, text in files.items():
        open(os.path.join(d, name), "w", encoding="utf-8").write(text)
    open(os.path.join(d, "rc"), "w", encoding="utf-8").write(str(rc))   # 真收尾一定有它；没有它光凭参数不能证明工人那支跑过
    return enginefault.classify(d, rc, time.time())
assert case({"engine-fault.txt": "下架 明说模型不存在\n"})["kind"] == "下架"
assert case({"stderr.txt": "HTTP 404 model_not_found: no such model\n"})["kind"] == "下架"
assert case({"stderr.txt": "HTTP 502 Bad Gateway from upstream\n"})["kind"] == "上游故障"
assert case({"driver-remote.log": "模型出错：This model is unavailable right now. Please retry in a moment or switch models.\n"})["kind"] == "上游故障"
assert case({"stderr.txt": "HTTP 401 Unauthorized: invalid api key\n"})["kind"] == "登录失效"
assert case({"stderr.txt": "HTTP 403 Forbidden\n"})["kind"] == "登录失效"
assert case({}, 1)["kind"] == "起不来"   # 本机工人一个字没写、一步没干就退
assert case({"stderr.txt": "task failed for a task reason\n"}) is None   # 认不出照旧环境失败，不乱换工人
assert case({"stderr.txt": "HTTP 502 Bad Gateway\n", "envfail": "远程连不上\n"}) is None   # 机器的毛病照旧换场所

# 冷却时长本身：下架一次 24 小时；上游故障两件起 15 分钟，试用再倒逐次翻倍，到 4 小时封顶
r = enginefault.record_failure("efsev", "eng", "j1", "下架", "404")
assert 86390 < r["until"] - time.time() <= 86400, r
assert not enginefault.record_failure("efup", "eng", "j1", "上游故障", "502")["cooled"]
r = enginefault.record_failure("efup", "eng", "j2", "上游故障", "502")
assert r["cooled"]
durs = [r["until"] - time.time()]
for i in range(5):
    st = enginefault.read_state("efup"); st["until"] = time.time() - 1; enginefault.write_state("efup", st)
    assert enginefault.start_trial("efup", "jt%d" % i, "eng")
    r = enginefault.record_failure("efup", "eng", "jt%d" % i, "上游故障", "502")
    durs.append(r["until"] - time.time())
for got, want in zip(durs, (900, 1800, 3600, 7200, 14400, 14400)):
    assert abs(got - want) < 8, (durs, want)
print("classify ok")
PYE0
e0=$?
ok "工人故障识别·engine-fault.txt 明说先信；下架/502/401/一步没干就退认得出，认不出和机器毛病不乱认 $e0" $e0

# pse1. 点名 zcode 的活碰到下架：这一件马上排除这家换 devin；账上记原点名谁、为什么换；status 写 zcode 在歇和到几点、这件换成谁
#      （负向核对：choose_engine 不排除 engine_bad，仍派 zcode，红；tally 不写 switched_from/switch_why，红；status 不读 engine-faults，红）
cln; clnef
qjob pefdown 调研 zcode 0.5 ""
runstep 1; cp "$T/step.out" "$T/ef1a"; waitfor '[ -f _tmp/factory/pefdown/out-zcode/rc ]' 60; w1=$?; gone
runstep 1; cp "$T/step.out" "$T/ef1b"; s1=$?
waitfor '[ -f _tmp/factory/pefdown/out-devin/rc ]' 60; w2=$?; gone; runstep 0
grep -q '排除 zcode 这家' "$T/ef1b"; e1=$?
grep -q '^派：pefdown（devin' "$T/ef1b" && grep -q 'zcode 下架，已换 devin' "$T/ef1b"; e2=$?
python3 - <<'PYT1'
import json
rows=[json.loads(x) for x in open("_tmp/factory/tally.jsonl", encoding="utf-8") if x.strip()]
row=[x for x in rows if x.get("job")=="pefdown" and x.get("engine")=="devin"][-1]
assert row.get("switched_from") == "zcode" and row.get("switch_why") == "下架", row
print("tally ok")
PYT1
e3=$?
mkdir -p "$CF/dispatch"; pjb="$CF/dispatch/projects"; [ ! -f "$pjb" ] || cp "$pjb" "$T/projects.keep"; printf '%s\n' "$PWD" >> "$pjb"
ds="$(bash "$F" dispatch status 2>&1)"; if [ -f "$T/projects.keep" ]; then mv "$T/projects.keep" "$pjb"; else rm -f "$pjb"; fi
hasf "$ds" '工人故障冷却：' && hasf "$ds" '歇着：zcode，下架' && hasf "$ds" '换工人：pefdown，zcode 下架，已换 devin'; e4=$?
! grep -q '没有别家可派' .factory/pump/events.jsonl 2>/dev/null; e5=$?
[ "$w1$w2$s1$e1$e2$e3$e4$e5" = 00000000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse1 w=$w1$w2 步=$s1 排除=$e1 换=$e2 账=$e3 状态=$e4 没乱叫=$e5--"; cat "$T/ef1a" "$T/ef1b" .factory/pump/events.jsonl 2>/dev/null; echo "$ds"; }
ok "工人故障·点名的工人下架也自动换：排除这家、账上记原点和换因，status 写明在歇到几点和换工人" $rr
cln; clnef; rm -rf _tmp/wt-pefdown _tmp/factory/pefdown

# pse2. 登录失效：只说一次；同一步里这件已经排除 zcode 换 devin，人只需要去重新登录
#      （负向核对：每步都写“登录失效”，第二条出现，红；emit 挡住房一轮后面的 dispatch，out-devin 不存在，红）
cln; clnef
qjob pef401 调研 zcode 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/pef401/out-zcode/rc ]' 60; gone
runstep 1; cp "$T/step.out" "$T/ef2b"; s2=$?
waitfor '[ -f _tmp/factory/pef401/out-devin/rc ]' 60; w3=$?; gone   # 和上面 zcode 那次一样等 fac run 自己退了（它还要拉回、核结果表、放占用）泵才收得到：rc 一出现就连敲两步，慢机器上第二步时它还没退
[ "$(grep -c '"reason": "登录失效"' .factory/pump/events.jsonl 2>/dev/null)" = 1 ]; l1=$?
runstep 0; runstep 0; [ "$(grep -c '"job": "pef401"' .factory/pump/events.jsonl 2>/dev/null)" = 1 ] && grep -q '"job": "pef401", "reason": "交活了"' .factory/pump/events.jsonl; l2=$?   # 同一件活只留最新一条：登录失效那条被后来的交活了顶掉，不会堆两行
grep -q '排除 zcode 这家' "$T/ef2b" && grep -q '^派：pef401（devin' "$T/ef2b"; l3=$?
[ "$s2$w3$l1$l2$l3" = 00000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse2 步=$s2 换完=$w3 一次=$l1$l2 自动换=$l3--"; cat "$T/ef2b" .factory/pump/events.jsonl 2>/dev/null; }
ok "工人故障·登录失效只叫醒一次，件活不等修好、同一步自动换别家" $rr
cln; clnef; rm -rf _tmp/wt-pef401 _tmp/factory/pef401

# pse3. 没有别家：只装 zcode 时明说 engine-fault.txt 的上游故障，换无可换才写“没有别家可派”，一句话列试过谁和原因；连走几步不重复写
#      （负向核对：不看 engine-fault.txt，变“环境失败”而没有这条事件，红；不去重，连走几步第二条出现，红）
cln; clnef
qjob pefexpl 调研 zcode 0.5 ""
legacy_m2_cache zcode
FAC_ENGINES=zcode bash "$F" pump --step --max 1 > "$T/ef3a" 2>&1; waitfor '[ -f _tmp/factory/pefexpl/out-zcode/rc ]' 60; gone
FAC_ENGINES=zcode bash "$F" pump --step --max 1 > "$T/ef3b" 2>&1; s3=$?
grep -q '"reason": "没有别家可派"' .factory/pump/events.jsonl && grep -q '试过 zcode（上游故障：明说 relay 502）' .factory/pump/events.jsonl; n1=$?
FAC_ENGINES=zcode bash "$F" pump --step --max 1 > /dev/null 2>&1; [ "$(grep -c '"reason": "没有别家可派"' .factory/pump/events.jsonl)" = 1 ]; n2=$?
[ -f .factory/queue/pefexpl/brief.md ]; n3=$?
PYTHONPATH="$H/scripts" python3 - "$PWD" <<'PYDUP'
import os, sys, time
import pump
root = sys.argv[1]
st = pump.load_state(root)
assert pump.append_event(root, st, "dupj", "同一类", "同一句话") is True
pump.forget_events(st, "dupj")   # 225 次那条路就是收尾时把去重账忘了：现在忘掉也不许一小时内重写
assert pump.append_event(root, st, "dupj", "同一类", "同一句话") is False
assert pump.append_event(root, st, "dupj", "同一类", "另一句话") is True   # 内容变了照写
key = "dupj\x00同一类"; st["ev_dedupe"][key]["t"] = time.time() - 3700
assert pump.append_event(root, st, "dupj", "同一类", "同一句话") is True   # 过一小时才许再说同一句话
print("dedupe ok")
PYDUP
n4=$?
[ "$s3$n1$n2$n3$n4" = 00000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse3 步=$s3 事件=$n1 去重=$n2 留队=$n3 一小时=$n4--"; cat "$T/ef3a" "$T/ef3b" .factory/pump/events.jsonl 2>/dev/null; }
ok "工人故障·没有别家才叫醒：一句话列试过谁和原因；同一句话一小时最多一次，连走几步不重复" $rr
legacy_m2_cache "zcode devin"
cln; clnef; rm -rf _tmp/wt-pefexpl _tmp/factory/pefexpl

# pse4. 上游故障 10 分钟内在两件活上倒第 2 次：zcode 全厂歇 15 分钟；把冷却拨到点后只放一件试，试成彻底清账，试用中另一件不偷跑
#      （负向核对：不记跨活的两次，cooldown/zcode 不出现，红；冷却刚过就无限制派，pefwait 在第一件试跑时也派出去了，红；试成不清，strike 还在，红）
cln; clnef
qjob pef502a 调研 zcode 0.5 ""; runstep 1; waitfor '[ -f _tmp/factory/pef502a/out-zcode/rc ]' 60; gone; runstep 1
waitfor '[ -f _tmp/factory/pef502a/out-devin/rc ]' 60; gone; runstep 0
qjob pef502b 调研 zcode 0.5 ""; runstep 1; waitfor '[ -f _tmp/factory/pef502b/out-zcode/rc ]' 60; gone; runstep 1; cp "$T/step.out" "$T/ef4b"
waitfor '[ -f _tmp/factory/pef502b/out-devin/rc ]' 60; gone; runstep 0
[ -f "$CF/cooldown/zcode" ] && grep -q '上游故障' "$CF/cooldown/zcode"; c1=$?
python3 - <<'PYC1'
import json, os
st=json.load(open(os.path.expandvars("$HOME/.config/factory/engine-faults/zcode.json"), encoding="utf-8"))
assert st.get("strikes") == 1 and float(st.get("until") or 0) > 0, st
print("cooling ok")
PYC1
c2=$?
python3 - <<'PYX'
import json, os, time
cf=os.path.expandvars("$HOME/.config/factory")
sp=os.path.join(cf,"engine-faults","zcode.json"); st=json.load(open(sp, encoding="utf-8")); st["until"]=time.time()-1
open(sp,"w",encoding="utf-8").write(json.dumps(st, ensure_ascii=False)+"\n")
cp=os.path.join(cf,"cooldown","zcode"); row=open(cp, encoding="utf-8").read().split(None,1); open(cp,"w",encoding="utf-8").write(str(int(time.time()-1))+" "+row[1])
PYX
qjob pefheal-slow 调研 zcode 0.5 ""; runstep 1; cp "$T/step.out" "$T/ef4trial"
python3 - <<'PYTR'
import json, os
st=json.load(open(os.path.expandvars("$HOME/.config/factory/engine-faults/zcode.json"), encoding="utf-8"))
assert (st.get("trial") or {}).get("job") == "pefheal-slow", st
print("trial ok")
PYTR
t1=$?
qjob pefwait 调研 zcode 0.5 ""
legacy_m2_cache zcode
FAC_ENGINES=zcode bash "$F" pump --step --max 1 > "$T/ef4wait" 2>&1
[ -f .factory/queue/pefwait/brief.md ] && [ ! -e _tmp/factory/pefwait/out-zcode/rc ]; t2=$?
waitfor '[ -f _tmp/factory/pefheal-slow/out-zcode/rc ]' 200; gone; runstep 0
python3 - <<'PYOK'
import json, os
cf=os.path.expandvars("$HOME/.config/factory")
st=json.load(open(os.path.join(cf,"engine-faults","zcode.json"), encoding="utf-8"))
assert not st.get("strikes") and not st.get("trial") and not os.path.exists(os.path.join(cf,"cooldown","zcode")), st
print("healed ok")
PYOK
t3=$?
python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import pump; r=sys.argv[2]; pump.mark_read(r, max([int(e.get("id",0)) for e in pump.unread_events(r)] or [0]))' "$H" "$PWD"   # 主控把工人故障那几条读掉了（fac pump 等事件时做的事）：0.12 的泵按类型派活，等主控处理的件（没读的事件算）满 3 个就刹车、不放新活
FAC_ENGINES=zcode bash "$F" pump --step --max 1 > "$T/ef4after" 2>&1; waitfor '[ -e _tmp/factory/pefwait/out-zcode ]' 120; t4=$?
legacy_m2_cache "zcode devin"
grep -q '工人冷却：zcode' "$T/ef4b"; t5=$?
[ "$c1$c2$t1$t2$t3$t4$t5" = 0000000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse4 冷却=$c1$c2 试登=$t1 不偷跑=$t2 清账=$t3 再派=$t4 日志=$t5--"; cat "$T/ef4b" "$T/ef4trial" "$T/ef4wait" "$T/ef4after"; ls -la "$CF/engine-faults" "$CF/cooldown" 2>/dev/null; }
ok "工人故障·同一家两件活倒 2 次全厂歇；到点只放一件试，试成彻底清掉" $rr
cln; clnef; rm -rf _tmp/wt-pef502a _tmp/wt-pef502b _tmp/wt-pefheal-slow _tmp/wt-pefwait _tmp/factory/pef502a _tmp/factory/pef502b _tmp/factory/pefheal-slow _tmp/factory/pefwait

# pse5. 已经开跑的不强杀：同一家另一件判了下架、全厂开始歇，先跑的那件继续跑到自然做完；它倒了才照换工人
#      （负向核对：判冷却时把在跑的杀掉，prunslowlong 活不到收尾或 rc 不是 0，红）
cln; clnef
qjob prunslowlong 调研 zcode 0.5 ""; runstep 1
qjob pefdownrun 调研 zcode 0.5 ""; runstep 1
waitfor '[ -f _tmp/factory/pefdownrun/out-zcode/rc ]' 60; k1=$?
runstep 1
python3 - <<'PYALIVE' >/dev/null 2>&1
import json, os
st = json.load(open(".factory/pump/state.json", encoding="utf-8"))
pid = int((st.get("inflight", {}).get("prunslowlong") or {}).get("pid") or 0)
os.kill(pid, 0)
PYALIVE
k2=$?
waitfor '[ -f _tmp/factory/prunslowlong/out-zcode/rc ]' 60; k3=$?
runstep 0
[ "$(cat _tmp/factory/prunslowlong/out-zcode/rc 2>/dev/null)" = 0 ] && grep -q '^报告' _tmp/factory/prunslowlong/out-zcode/stdout.txt; k4=$?
[ "$k1$k2$k3$k4" = 0000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse5 故障=${k1} 活着=${k2} 跑完=${k3} 结果=${k4}--"; cat .factory/pump/state.json "$T/step.out" 2>/dev/null; }
ok "工人故障·已经在跑的不强杀：同一家判下架后，先前那件继续跑到自然结束" $rr
cln; clnef; rm -rf _tmp/wt-prunslowlong _tmp/wt-pefdownrun _tmp/factory/prunslowlong _tmp/factory/pefdownrun

efevr() { python3 -c 'import json,sys
n=0
try:
    for l in open(".factory/pump/events.jsonl",encoding="utf-8"):
        try: d=json.loads(l)
        except ValueError: continue
        if d.get("job")==sys.argv[1] and d.get("reason")==sys.argv[2]:
            try: n+=int(d.get("count",1) or 1)
            except (TypeError,ValueError): n+=1
except OSError: pass
print(n)' "$1" "$2"; }
efreap() { local i; for i in $(seq 1 60); do gone; runstep 0; [ "$(efevr "$1" "$2")" = "$3" ] && return 0; sleep 0.2; done; return 1; }
# pse6. 一步没干就退（泵这一级）：zcode 一个字没写、退 1，认“起不来”，这一件排除 zcode 换 devin，不占“环境失败”；
#       同样退 1 但 fac 已写 envfail（机器、远程的毛病）照旧走“环境失败”换场所重派一次，不当工人故障、不排除这家
#      （负向核对：infer_fault 去掉一步没干那段，pefquick 变环境失败、out-devin 不出现，红；去掉 envfail 那句早退，pefmachine 也被排除 zcode，红）
cln; clnef
qjob pefquick 调研 zcode 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/pefquick/out-zcode/rc ]' 60; q1=$?; gone
runstep 1; cp "$T/step.out" "$T/ef6a"; q2=$?
waitfor '[ -f _tmp/factory/pefquick/out-devin/rc ]' 60; q3=$?; gone; runstep 0
grep -q '收：pefquick 起不来' "$T/ef6a" && grep -q '^派：pefquick（devin' "$T/ef6a"; q4=$?
! grep -q '"job": "pefquick", "reason": "环境失败' .factory/pump/events.jsonl 2>/dev/null; q5=$?
qjob pefmachine 调研 zcode 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/pefmachine/out-zcode/rc ]' 60; q6=$?; gone
runstep 1; cp "$T/step.out" "$T/ef6b"; q7=$?
grep -q '收：pefmachine 环境失败' "$T/ef6b" && grep -q '^派：pefmachine（zcode' "$T/ef6b" && ! grep -q '排除 zcode 这家' "$T/ef6b"; q8=$?
! grep -q '"job": "pefmachine", "reason": "环境失败' .factory/pump/events.jsonl 2>/dev/null; q9=$?
[ "$q1$q2$q3$q4$q5$q6$q7$q8$q9" = 000000000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse6 倒=${q1} 步=${q2} 换完=${q3} 认起不来换人=${q4} 不算环境失败=${q5} 机器倒=${q6} 步=${q7} 照旧换场所=${q8} 不叫=${q9}--"; cat "$T/ef6a" "$T/ef6b" .factory/pump/events.jsonl 2>/dev/null; }
ok "工人故障·一步没干就退认得起、换工人；机器的毛病（已写 envfail）照旧换场所，不当工人故障" $rr
cln; clnef; rm -rf _tmp/wt-pefquick _tmp/wt-pefmachine _tmp/factory/pefquick _tmp/factory/pefmachine

# pse7. 审查、验收换人照样避开作者那家：作者活是 devin 做的，审查点名 zcode 又下架了，换到第三家 pi，不换回 devin；
#       只装两家时换无可换，写“没有别家可派”，也不派给作者那家
#      （负向核对：pick_engine 不把作者那家放进 --not，审查派到 devin，红；算“还有没有别家”时不刨掉作者那家，两家的那条不写“没有别家可派”、派给了 devin，红）
cln; clnef; cp "$EN/zcode" "$EN/pi"; chmod +x "$EN/pi"
qjob pefdownj 作者 devin 0.5 ""; runstep 1; waitfor '! ls "$CF/leases" 2>/dev/null | grep -q pefdownj' 60; gone; runstep 0
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if d.get("author_done",{}).get("pefdownj") else 1)'; j1=$?
rm -rf .factory/queue/pefdownj-审查 .factory/queue/pefdownj-验收
export FAC_ENGINES="zcode devin pi"
legacy_m2_cache "zcode devin pi"
qjob pefdownj-审查 审查 zcode 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/pefdownj-审查/out-zcode/rc ]' 60; j2=$?; gone
runstep 1; cp "$T/step.out" "$T/ef7a"; j3=$?
waitfor '[ -f _tmp/factory/pefdownj-审查/out-pi/rc ]' 60; j4=$?; gone; runstep 0
grep -q '^派：pefdownj-审查（pi' "$T/ef7a" && ! grep -q '^派：pefdownj-审查（devin' "$T/ef7a" && grep -q 'zcode 下架，已换 pi' "$T/ef7a"; j5=$?
cln; clnef; rm -f "$EN/pi"; export FAC_ENGINES="zcode devin"; legacy_m2_cache "zcode devin"; rm -rf _tmp/wt-pefdownj _tmp/wt-pefdownj-审查 _tmp/factory/pefdownj _tmp/factory/pefdownj-审查
qjob pefdownk 作者 devin 0.5 ""; runstep 1; waitfor '! ls "$CF/leases" 2>/dev/null | grep -q pefdownk' 60; gone; runstep 0
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if d.get("author_done",{}).get("pefdownk") else 1)'; j6=$?
rm -rf .factory/queue/pefdownk-审查 .factory/queue/pefdownk-验收
qjob pefdownk-审查 审查 zcode 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/pefdownk-审查/out-zcode/rc ]' 60; j7=$?; gone
runstep 1; cp "$T/step.out" "$T/ef7b"; j8=$?
grep -q '"job": "pefdownk-审查", "reason": "没有别家可派"' .factory/pump/events.jsonl && [ -f .factory/queue/pefdownk-审查/brief.md ] && [ ! -e _tmp/factory/pefdownk-审查/out-devin ]; j9=$?
[ "$j1$j2$j3$j4$j5$j6$j7$j8$j9" = 000000000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse7 作者=${j1} 倒=${j2} 步=${j3} 换到=${j4} 第三家=${j5} 作者=${j6} 倒=${j7} 步=${j8} 两家=${j9}--"; cat "$T/ef7a" "$T/ef7b" .factory/pump/events.jsonl 2>/dev/null; }
ok "工人故障·审查换人照样避开作者那家：有第三家换第三家；只有两家就写没有别家可派，不派回作者那家" $rr
cln; clnef; rm -rf _tmp/wt-pefdownk _tmp/wt-pefdownk-审查 _tmp/factory/pefdownk _tmp/factory/pefdownk-审查

# pse8. 两家都倒过才算没有别家：zcode 下架换 devin，devin 又登录失效，才写“没有别家可派”，一句话写清试过谁、各是什么原因；这件留在队列里
#      （负向核对：fault_tried_text 只留最后一家，事件里没有 zcode 那半句，红；第二家倒了就写“没有可选的工人”，红）
cln; clnef
qjob pefboth 调研 zcode 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/pefboth/out-zcode/rc ]' 60; b1=$?; gone
runstep 1; waitfor '[ -f _tmp/factory/pefboth/out-devin/rc ]' 60; b2=$?; gone
runstep 1; cp "$T/step.out" "$T/ef8a"; b3=$?
grep -q '"job": "pefboth", "reason": "没有别家可派"' .factory/pump/events.jsonl && grep -q 'pefboth 试过 zcode（下架：HTTP 404 model_not_found' .factory/pump/events.jsonl && grep -q '、devin（登录失效：HTTP 401' .factory/pump/events.jsonl; b4=$?
[ -f .factory/queue/pefboth/brief.md ] && ! grep -q '"reason": "没有可选的工人"' .factory/pump/events.jsonl; b5=$?
[ "$b1$b2$b3$b4$b5" = 00000 ]; rr=$?; [ $rr = 0 ] || { echo "--pse8 倒=${b1}${b2} 步=${b3} 一句话=${b4} 留队=${b5}--"; cat "$T/ef8a" .factory/pump/events.jsonl 2>/dev/null; }
ok "工人故障·两家各倒各的才算没有别家：一句话写清试过谁、各是什么原因，活留在队列里" $rr
cln; clnef; rm -rf _tmp/wt-pefboth _tmp/factory/pefboth

# pse9. 额度路的重复叫醒（2026-12-16 02 时一件审查 1 小时叫醒 225 次同一句）：只装一家，这件活因为额度退回来、等额度的登记又没了，马上再派再退；
#       每次“到几点再试”的钟点还不一样，一小时内“额度尽”也只写一条；连着第 4 次那句不一样，照写、停下
#      （负向核对：wake_fingerprint 不去钟点，第二条“额度尽”出现，红；append_event 不拦同一句，第二条出现，红）
cln; clnef
qjob pefpqout 调研 zcode 0.5 ""
legacy_m2_cache zcode
unhold() { python3 -c 'import json,sys; p=".factory/pump/state.json"; d=json.load(open(p, encoding="utf-8")); d.get("quota_hold",{}).pop(sys.argv[1],None); json.dump(d,open(p,"w",encoding="utf-8"))' "$1"; }
for s in 900 960 1020 1080; do FAC_ENGINES=zcode runstep 1; gone; FAC_ENGINES=zcode FAC_PUMP_QUOTA_RETRY_S=$s runstep 0; unhold pefpqout; done
[ "$(efevr pefpqout "额度尽第 4 次")" = 1 ] && [ "$(grep -c '"job": "pefpqout"' .factory/pump/events.jsonl)" = 1 ] && ! grep -q '"job": "pefpqout", "reason": "额度尽"' .factory/pump/events.jsonl; g1=$?   # 同一件活只留最新一条：第 4 次那条顶掉前面一小时的“额度尽”
g2=0
[ "$g1$g2" = 00 ]; rr=$?; [ $rr = 0 ] || { echo "--pse9 一小时一条=${g1} 第4次=${g2}--"; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "重复叫醒·额度路：同一件活额度退回来再派再退，每次钟点不同，一小时“额度尽”只写一条；连着第 4 次那句照写" $rr
legacy_m2_cache "zcode devin"
cln; clnef; rm -rf _tmp/wt-pefpqout _tmp/factory/pefpqout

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

# ps5. 环境失败重派 2 次不算一轮；第 3 次挂起单件并写事件；任何一件的错不中止整轮：同项目别的活照派照收，退出码照 0
#     （负向核对：第 3 次不挂起，下一步又重派，红；只重派 1 次就叫人，次数不对，红；一件的错中止整轮，psok 收不到或 rc 非 0，红）
qjob psbad 作者 zcode 0.5 ""; qjob psok 调研 zcode 0.5 ""
runstep 2; a=$?   # 两件都派出去
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q psbad' 100; w1=$?; gone
ps5i=0; ps5d=""
while [ $ps5i -lt 8 ]; do
  gone; runstep 2; ps5d="$ps5d$?"; grep -q '"reason": "环境失败第 3 次"' .factory/pump/events.jsonl 2>/dev/null && break
  waitfor '! ls "$CF/leases" 2>/dev/null | grep -q psbad' 100; gone; ps5i=$((ps5i+1)); done
[ "$(evr psok 交活了)" = 1 ]; c=$?
J="$(jj)"; hasf "$J" '"suspended": ["psbad"]'; e=$?
grep -q '"reason": "环境失败第 3 次"' .factory/pump/events.jsonl && [ "$(grep -c '环境失败第 3 次' .factory/pump/events.jsonl)" = 1 ]; f=$?
grep -q '换场所重派第 2 次' .factory/pump/events.jsonl 2>/dev/null; g=$?
[ "$a" = 0 ] && [ "$ps5d" = "000" ] && [ $c = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $w1 = 0 ]; r=$?
[ $r = 0 ] || { echo "--ps5 a=$a steps=$ps5d c=$c e=$e f=$f w1=$w1--"; cat "$T/step.out" .factory/pump/state.json .factory/pump/events.jsonl 2>/dev/null; }
ok "泵一步·环境失败重派 2 次不算一轮、第 3 次挂起写事件，一件的错不中止整轮、别的活照派照收" $r
cln; rm -rf _tmp/wt-psbad _tmp/wt-psok _tmp/factory/psbad _tmp/factory/psok

# ps6. 审查没过只进合并结论：不挂起、不停轮，只写一条“要返工”，记一轮，别的活照派
#     （负向核对：当失败挂起，suspended 非空，红；中止整轮，rc 非 0，红；还单独写“审查 NO”，红）
qjob pjno1-审查 审查 zcode 0.5 ""
runstep 1; a=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q pjno1' 100; w=$?; gone
runstep 1; b=$?   # 收：没过 → 合并结论要返工事件
J="$(jj)"; hasf "$J" '"suspended": []' && hasf "$J" '"stop": ""'; c=$?
grep -q '"reason": "要返工"' .factory/pump/events.jsonl && ! grep -q '"reason": "审查 NO"' .factory/pump/events.jsonl; d=$?
python3 -c 'import json,sys; sys.exit(0 if json.load(open(".factory/pump/state.json")).get("rounds",{}).get("pjno1")==1 else 1)'; e=$?
[ "$a$b$c$d$e$w" = 000000 ]; ok "泵一步·审查没过只进合并结论不挂起不停轮，记一轮，不再单独叫审查 NO" $?
cln; rm -rf _tmp/wt-pjno1 _tmp/factory/pjno1-审查

# ps6a. 额度（2026-12-16 全机停派 15 分钟）：① 中途限流、最后做完的（退出 0、留着 ratelimit.txt）照收，不当额度尽退回重派；② 真用完的回队，到点前不再派、
#       只写一条、别的活照派、不报“队列派不动”，任务书改了马上再派；③ 上一轮留下的标记不算这一轮的；④ 一字不差的旧叫醒合成一行
#      （负向核对：① quota 不看 rc，pqlim 回到队列，红；② 去掉 quota_held，第二步又派 pqout，红；③ 不看标记时间，红）
cln; qjob pqlim 调研 zcode 0.5 ""; runstep 1; reap1 pqlim 交活了 1 && [ ! -e .factory/queue/pqlim ] && [ "$(evr pqlim 额度尽)" = 0 ]; a=$?
qjob pqout 调研 zcode 0.5 ""; runstep 1; gone; reap1 pqout 额度尽 1 && [ -f .factory/queue/pqout/brief.md ]; b=$?
qjob pqok 调研 zcode 0.5 ""; FAC_PUMP_STUCK_S=0 runstep 2; J="$(jj)"; hasf "$J" '"launched": ["pqok"]' && hasf "$J" '等额度恢复'; c=$?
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

# ps6b. 作者和它的验收一起放进队列，验收写“依赖：<作者活>”：作者交活验收就派，不等合并；不误报“没配验收”，合并结论只出一次
#      （负向核对：去掉 own_author_done，验收一直等，红；不看队列，多一条“交活了”，红）
qjob pown 作者 zcode 0.5 ""; qjob pown-验收 验收 devin 0.5 "依赖：pown"
runstep 2; J="$(jj)"; hasf "$J" '"launched": ["pown"]' && hasf "$J" '等依赖 pown' && hasf "$(python3 -c 'import json; print(list(json.load(open(".factory/pump/state.json"))["waiting"].values()))')" '等依赖 pown'; a=$?   # 原因也落进 state.json，status 照它说（负向核对：step 不写 waiting，红）
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q pown' 100; gone; runstep 0
[ "$(evr pown 交活了)" = 0 ] && [ -f .factory/queue/pown-验收/brief.md ] && [ -f .factory/queue/pown-审查/brief.md ]; c=$?
runstep 1; hasf "$(jj)" '"launched": ["pown-验收"]'; b=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q pown-验收' 100; gone
q1=0; for i in $(seq 1 60); do runstep 2; [ "$(evr pown 可以合了)" = 1 ] && { q1=0; break; }; sleep 0.2; q1=1; done
[ "$(evr pown 交活了)" = 0 ] && [ "$(evr pown 可以合了)" = 1 ] && [ "$(evr pown 验收 YES)" = 0 ]; d=$?
[ "$a$b$c$d$q1" = 00000 ]; r=$?; [ $r = 0 ] || { echo "--ps6b 先等=$a 交活就派=$b 不误报=$c 结论=$d q=$q1--"; cat .factory/pump/events.jsonl "$T/step.out"; }
ok "泵一步·作者和它的验收一起入队、验收依赖作者活：交活就派验收，不等合并，不误报没配验收" $r
cln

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

# ps6g. “等依赖”是正常排队：依赖还在跑，超过派不动时限也不叫“队列派不动”；等它停了或不存在才照原路叫醒
#      （负向核对：blockers 不把“等依赖 ”剔出去，第二步写出“队列派不动”，红；依赖不存在不叫，ps6b/泵矩阵 32 红）
cln
export FAC_PUMP_STUCK_S=1
qjob pdepbase-slow 作者 zcode 0.5 ""; qjob pdepwait 作者 zcode 0.5 "依赖：pdepbase-slow"
runstep 2; cp "$T/step.out" "$T/dep1"; sleep 1.3
runstep 2; cp "$T/step.out" "$T/dep2"; dp=$?
[ ! -e .factory/pump/events.jsonl ] || ! grep -q '"reason": "队列派不动"' .factory/pump/events.jsonl; d1=$?
[ ! -e .factory/pump/events.jsonl ] || ! grep -q '"reason": "依赖停着"' .factory/pump/events.jsonl; d2=$?
hasf "$(cat "$T/dep2")" '等依赖 pdepbase-slow'; d3=$?
unset FAC_PUMP_STUCK_S
[ "$dp$d1$d2$d3" = 0000 ]; rr=$?; [ $rr = 0 ] || { echo "--ps6c 步=$dp 不派不动=$d1 不误停=$d2 原因=$d3--"; cat "$T/dep1" "$T/dep2" .factory/pump/events.jsonl 2>/dev/null; }
ok "等依赖不叫醒·依赖在跑是正常排队，超过派不动时限也不写队列派不动" $rr
killsteps; cln; rm -rf _tmp/wt-pdepbase-slow _tmp/wt-pdepwait _tmp/factory/pdepbase-slow _tmp/factory/pdepwait

# ps6h. 依赖停着才叫醒：依赖那件自己挂起（这里缺 角色：）时，等它的这件写“依赖停着”，不当成正常排队干等
#      （负向核对：把在队里的依赖一律当正常排队，事件没有，红）
mkdir -p .factory/queue/pdepaa; printf '引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pdepaa/brief.md
qjob pdepzz 作者 zcode 0.5 "依赖：pdepaa"
runstep 2; runstep 2
grep -q '"reason": "依赖停着"' .factory/pump/events.jsonl && grep -q 'pdepzz 在等 pdepaa' .factory/pump/events.jsonl; ds1=$?
[ -f .factory/queue/pdepzz/brief.md ]; ds2=$?
[ "$ds1$ds2" = 00 ]; rr=$?; [ $rr = 0 ] || { echo "--ps6d 叫了=$ds1 留队=$ds2--"; cat .factory/pump/events.jsonl "$T/step.out" 2>/dev/null; }
ok "等依赖·依赖停着才叫醒：等它的活留在队列里并写明先处理哪件" $rr
cln; rm -rf _tmp/wt-pdepzz _tmp/factory/pdepzz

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
qjob pslow 调研 zcode 0.5 ""
runstep 1; a=$?
J="$(jj)"; hasf "$J" '"launched": ["pslow"]' && hasf "$J" '"inflight": 1'; b=$?
runstep 1; c=$?
J="$(jj)"; hasf "$J" '"launched": []' && hasf "$J" '"inflight": 1'; d=$?
waitfor '[ -f _tmp/factory/pslow/out-zcode/rc ] && ! ls "$CF/leases" 2>/dev/null | grep -q pslow' 100; e=$?; gone
runstep 1; f=$?
[ "$(evr pslow 交活了)" = 1 ]; g=$?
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
grep -q '^叫醒：验收 NO：合成返工任务书重派' "$T/pev.out" && grep -q '^另有 1 条已经过去了' "$T/pev.out" && ! grep -q '^叫醒：队列空了' "$T/pev.out"; b=$?   # 队列里有活在排了，“队列空了”过期，折成一行
[ "$(cat .factory/pump/events.read)" = 2 ]; c=$?
grep -qF "$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$PWD")" "$CF/dispatch/projects"; d=$?
! ls "$CF/leases" 2>/dev/null | grep -q pnq; e=$?   # 只等事件不派活：pnq 没进占用账
bash "$F" pump 0.04 > "$T/pev2.out" 2>&1; f=$?
! grep -q '^叫醒' "$T/pev2.out" && grep -q '泵到点退出' "$T/pev2.out"; g=$?
printf '%s\n' '{"id":3,"t":"2026-01-01T00:00:02Z","job":"j2","reason":"该合一批","action":"跑一次 fac land"}' >> .factory/pump/events.jsonl
printf '1\tj2\n' > .factory/queue/ready.tsv   # 待合并表里真有 j2：“该合一批”还作数（空表就算过期了）
bash "$F" pump 9 > "$T/pev3.out" 2>&1; h=$?   # 有新事件马上打马上退，不等 9 分钟
[ "$(grep -c '^叫醒' "$T/pev3.out")" = 1 ] && grep -q '^叫醒：该合一批' "$T/pev3.out"; i=$?
[ "$(cat .factory/pump/events.read)" = 3 ]; j=$?
kill "$DPID" 2>/dev/null; wait "$DPID" 2>/dev/null
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ] && [ $j = 0 ]; ok "泵·调度室在跑时只等事件：登记、打了记已读、读过不打、到点退出、新的马上打" $?
cln; rm -rf "$CF/dispatch"

# ps10r. Issue #172：ready.tsv 里的非分支审查/方案审、短验收旧行和“角色：审查/工作树：.”已派记录随泵一步清掉；
#       真有独立工作树的未合作者活保留，存量不再触发“该合一批”；append_ready 拒写非作者或仓库根工作树
#      （负向核对：后缀不补 -short、不认 relrev/design/非作者头，4 条旧行留下、又写“该合一批”，红；append_ready 不守，审查活写进 ready.tsv，红）
cln; rm -rf _tmp/wt-livefeat _tmp/factory/livefeat _tmp/factory/audit-custom _tmp/factory/relrev681 _tmp/factory/design69-r4 _tmp/factory/proto69-blocked-short
mk livefeat one
mkdir -p _tmp/factory/livefeat _tmp/factory/audit-custom .factory/queue
cat > _tmp/factory/livefeat/brief.md <<'EOFR172A'
角色：作者
工作树：_tmp/wt-livefeat
# livefeat
EOFR172A
cat > _tmp/factory/audit-custom/brief.md <<'EOFR172B'
角色：审查
工作树：.
# 审查
EOFR172B
printf 'x\tv\tfactory-proto69-blocked\t0\t0\t0\n' >> _tmp/factory/landed.tsv
r172now=$(date +%s); printf '%s\trelrev681\n%s\tdesign69-r4\n%s\tproto69-blocked-short\n%s\taudit-custom\n%s\tlivefeat\n' "$r172now" "$r172now" "$r172now" "$r172now" "$r172now" > .factory/queue/ready.tsv
runstep 0; r172a=$?
python3 - <<'PYR172'
rows = []
try:
    for line in open(".factory/queue/ready.tsv", encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) >= 2:
            rows.append(parts[1])
except OSError:
    pass
assert rows == ["livefeat"], rows
PYR172
r172b=$?
! grep -q '"reason": "该合一批"' .factory/pump/events.jsonl 2>/dev/null; r172c=$?
git branch factory/r172merged origin/main >/dev/null 2>&1 || :
git branch factory/r172unmerged factory/livefeat >/dev/null 2>&1 || :
mkdir -p _tmp/factory/r172nobranch _tmp/factory/r172merged _tmp/factory/r172unmerged
for r172j in r172nobranch r172merged r172unmerged; do printf '角色：作者\n# 任务\n' > "_tmp/factory/$r172j/brief.md"; done
printf '1\tr172nobranch\n2\tr172merged\n3\tr172unmerged\n4\tsynthetic\n' > .factory/queue/ready.tsv
PYTHONPATH="$H/scripts" python3 - <<'PYR172B'
import pump
rows = [r["job"] for r in pump.prune_ready(".")]
assert rows == ["r172unmerged", "synthetic"], rows
print("OK172-branch")
PYR172B
r172e=$?
PYTHONPATH="$H/scripts" python3 - "$T/r172write" <<'PYR172W'
import os, shutil, sys
import pump
base = sys.argv[1]
shutil.rmtree(base, ignore_errors=True)
os.makedirs(base, exist_ok=True)

def jobs(root):
    try:
        return [x.rstrip("\n").split("\t")[1] for x in open(os.path.join(root, ".factory", "queue", "ready.tsv"), encoding="utf-8") if x.strip()]
    except OSError:
        return []

def appended(job, text=None, name="brief.md"):
    root = os.path.join(base, job)
    if text is not None:
        fd = os.path.join(root, "_tmp", "factory", job)
        os.makedirs(fd, exist_ok=True)
        with open(os.path.join(fd, name), "w", encoding="utf-8") as f:
            f.write(text)
    pump.append_ready(root, job)
    return job in jobs(root)

assert appended("synthetic") is True   # 没有 _tmp/factory/<job>/ 的旧合成行不误拒
assert appended("plain-nohead", "# 任务\n") is True
assert appended("authorok", "角色：作者\n工作树：_tmp/wt-authorok\n# 任务\n") is True
assert appended("reviewjob", "角色：审查\n工作树：_tmp/wt-reviewjob\n# 任务\n") is False
assert appended("rootjob", "角色：作者\n工作树：.\n# 任务\n") is False
assert appended("runonly", "# 常设\n\n角色：审查\n# 任务\n", "brief.run.md") is False

root = os.path.join(base, "conclude-guard")
fd = os.path.join(root, "_tmp", "factory", "audit-custom")
os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
os.makedirs(fd, exist_ok=True)
with open(os.path.join(fd, "brief.md"), "w", encoding="utf-8") as f:
    f.write("角色：审查\n工作树：.\n# 审查\n")
st = {"inflight": {}, "checks": {"audit-custom": {"steps": {"验收": {"status": "PASS", "out": "o", "evidence": "e"}}}}}
calls = []
orig = pump.append_ready
pump.append_ready = lambda r, j: calls.append(j)
try:
    try:
        pump.conclude(root, st, "audit-custom", True)
    except pump.Wake:
        pass
finally:
    pump.append_ready = orig
assert calls == [], calls   # conclude 自己的写入侧守卫：连 append_ready 都不该走到
print("OK172")
PYR172W
r172d=$?
[ "$r172a$r172b$r172c$r172d$r172e" = 00000 ]; r172=$?
[ $r172 = 0 ] || { echo "--ps10r 步=$r172a 清理=$r172b 不叫=$r172c 拒写=$r172d 分支=$r172e--"; cat "$T/step.out" .factory/queue/ready.tsv .factory/pump/events.jsonl "$T/r172write.err" 2>/dev/null; }
cln; rm -rf _tmp/wt-livefeat _tmp/factory/livefeat _tmp/factory/audit-custom _tmp/factory/relrev681 _tmp/factory/design69-r4 _tmp/factory/proto69-blocked-short _tmp/factory/r172nobranch _tmp/factory/r172merged _tmp/factory/r172unmerged "$T/r172write"; rm -f _tmp/factory/landed.tsv
ok "Issue #172 ready.tsv 清理非分支/短验收/发版审旧条目：relrev/design/-short/非作者根工作树清掉，独立工作树或未合 factory/<job> 分支的作者活保留，不空转叫“该合一批”；append_ready 与 conclude 拒写非作者或仓库根工作树" $r172
# ps10r-end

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
qjob pjrec 调研 zcode 0.5 ""
python3 "$T/kstep.py" "$H" "$PWD" before > "$T/ks1.out" 2>&1; k1=$?
[ "$k1" != 0 ] && [ "$(tallyn)" = 0 ]; a=$?   # 被杀；进程没起过
export FAC_PUMP_LAUNCH_GRACE_S=0
runstep 1; b=$?   # 核出没起来：重派一次
unset FAC_PUMP_LAUNCH_GRACE_S
J="$(jj)"; hasf "$J" '"launched": ["pjrec"]'; c=$?
waitfor '[ -f _tmp/factory/pjrec/out-zcode/rc ] && ! ls "$CF/leases" 2>/dev/null | grep -q pjrec' 100; w1=$?; gone
runstep 1
[ "$(evr pjrec 交活了)" = 1 ]; d=$?
[ "$(tallyn)" = 1 ]; e=$?   # 总共只真派过一次
ok1=$(( a + b + c + d + e + w1 ))
cln; rm -rf _tmp/factory/pjrec; rm -f _tmp/factory/tally.jsonl   # 工作树留着：返工/续派本来就复用，重建会撞上“分支已被删掉的工作树占着”
qjob pjrec 调研 zcode 0.5 ""
python3 "$T/kstep.py" "$H" "$PWD" after > "$T/ks2.out" 2>&1; k2=$?
[ "$k2" != 0 ]; f=$?
waitfor '[ -f .factory/pump/pjrec.fac-rc ]' 100; w2=$?   # 它真起来了（跑完写出 rc）
runstep 1; g=$?   # 恢复：接管（按 rc 收），不重派
J="$(jj)"; hasf "$J" '"launched": []'; h=$?
[ "$(evr pjrec 交活了)" = 1 ]; i=$?
[ "$(tallyn)" = 1 ]; j=$?
ok2=$(( f + g + h + i + j + w2 ))
cln; rm -rf _tmp/factory/pjrec; rm -f _tmp/factory/tally.jsonl
qjob pjrec 调研 zcode 0.5 ""
python3 "$T/kstep.py" "$H" "$PWD" afterpid > "$T/ks3.out" 2>&1; k3=$?
[ "$k3" != 0 ] && [ -f .factory/queue/pjrec/brief.md ]; l=$?   # 被杀在出队前：队列里那份还在
waitfor '[ -f .factory/pump/pjrec.fac-rc ]' 100; w3=$?
runstep 1; m=$?
J="$(jj)"; hasf "$J" '"launched": []'; nn=$?
[ ! -f .factory/queue/pjrec/brief.md ]; o=$?   # 收编时去掉了队列里那份（同指纹是自己）
[ "$(evr pjrec 交活了)" = 1 ]; p=$?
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
assert pump.append_event(root, st, "j1", "ra", "a1") is True
with open(p, "a", encoding="utf-8") as f:
    f.write("x" * (pump.EVENTS_MAX + 1) + "\n")
assert pump.append_event(root, st, "j2", "rb", "a2") is True
assert os.path.exists(p + ".1")
ids = [r["id"] for r in pump.unread_events(root)]
assert ids == [1, 2], ids   # 轮转不丢没读的
with open(p, "a", encoding="utf-8") as f:
    f.write("x" * (pump.EVENTS_MAX + 1) + "\n")
assert pump.append_event(root, st, "j3", "rb2", "a2b") is True
ids = [r["id"] for r in pump.unread_events(root)]
assert ids == [1, 2, 3], ids   # 旧的一份没读完，不许再轮转盖掉它
pump.mark_read(root, 1)
assert pump.append_event(root, st, "j4", "rb3", "a2c") is True
assert os.path.getsize(p) < 1000 and [r["id"] for r in pump.unread_events(root)] == [2, 3, 4]   # 读完了才轮转
for f in (p, p + ".1"):
    try: os.unlink(f)
    except OSError: pass
pump.mark_read(root, 5)
open(pump.state_path(root), "w").write("{写坏了")
st2 = pump.load_state(root)
assert pump.append_event(root, st2, "j5", "rc", "a3") is True
rows = [json.loads(x) for x in open(p, encoding="utf-8") if x.strip().startswith("{")]
assert rows[-1]["id"] >= 6, rows   # state 写坏也不许从 1 重来（游标 5 → 至少 6）
assert [r["id"] for r in pump.unread_events(root)] == [rows[-1]["id"]]
open(pump.state_path(root), "w").write("{写坏了")
with open(p, "a", encoding="utf-8") as f:
    f.write(json.dumps({"id": 9, "t": "x", "job": "", "reason": "r9", "action": "a9"}) + "\n")   # 写了事件没存上 state（被杀在中间）
st3 = pump.load_state(root)
assert pump.append_event(root, st3, "j6", "rd", "a4") is True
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
cln; rm -rf "$CF/dispatch" "$T/r2"; mkdir -p "$CF/dispatch"; git clone -q "$(git remote get-url origin)" "$T/r2" 2>/dev/null; mkdir -p "$T/r2/.factory" "$T/r2/_tmp/factory"; cp .factory/goal.md .factory/config "$T/r2/.factory/"; legacy_start_ready --root "$T/r2" --engines "$FAC_ENGINES"
jroom() { env -u FAC_NO_QUEUE FAC_DISPATCH_ROUND_S=1 FAC_DISPATCH_POLL=0.2 FAC_DISPATCH_VERBOSE=1 bash "$F" dispatch run >> "$T/room.out" 2>&1 & JR=$!; }
jstop() { [ -n "${JR:-}" ] && { pkill -P "$JR" 2>/dev/null; kill "$JR" 2>/dev/null; wait "$JR" 2>/dev/null; }; JR=""; return 0; }
: > "$T/room.out"; for d in "$PWD" "$T/r2"; do (cd "$d" && pwd -P) >> "$CF/dispatch/projects"; done
qjob pjone 调研 zcode 0.5 ""; (cd "$T/r2" && qjob pjtwo 调研 zcode 0.5 "")
jroom
waitfor '[ -s _tmp/factory/pjone/out-zcode/rc ] && [ -s "$T/r2/_tmp/factory/pjtwo/out-zcode/rc" ]' 60; a=$?
qjob pjslow 调研 zcode 0.5 ""; waitfor 'grep -q pjslow .factory/pump/state.json 2>/dev/null && [ -d _tmp/factory/pjslow/out-zcode ]' 60; b=$?
jstop; waitfor '[ -s _tmp/factory/pjslow/out-zcode/rc ]' 60; c=$?   # 循环没了，活照样做完
jroom; waitfor '! grep -q "\"pjslow\"" .factory/pump/state.json 2>/dev/null || python3 -c "import json,sys; sys.exit(\"pjslow\" in json.load(open(\".factory/pump/state.json\")).get(\"inflight\",{}))"' 60; d=$?
[ "$(grep -c '"job":"pjslow"' _tmp/factory/tally.jsonl)" = 1 ]; e=$?
timeout 60 bash "$F" pump > "$T/room.ev" 2>&1; f=$?; [ "$f" != 124 ] && grep -q '队列空了\|pjslow\|pjone' "$T/room.ev"; g=$?
timeout 60 bash "$F" pump > "$T/room.ev2" 2>&1; f=$?; [ "$f" = 0 ] && grep -q '队列空了' "$T/room.ev2" || g=1$g   # 没活、没没读的事件：照老样子说队列空了就退，不空等（负向核对：wait_events 不看队列，等到 60 秒，红）
jstop
[ "$a$b$c$d$e$g" = 000000 ] || { echo "--联调 a=$a b=$b c=$c d=$d e=$e f=$f g=$g--"; tail -20 "$T/room.out"; cat "$T/room.ev"; cat .factory/pump/state.json; }
[ "$a$b$c$d$e$g" = 000000 ]; ok "两半联调：常驻循环真叫泵，两个项目各派各的；循环被杀、重起，在跑的活做完、不重派；fac pump 等到事件就退" $?
git worktree remove --force _tmp/wt-pjone 2>/dev/null; git worktree remove --force _tmp/wt-pjslow 2>/dev/null; rm -rf "$T/r2"

# ps22. 等额度时队列里改了同名任务书（第 2 轮）：只在真等额度（placing.quota_waiting）且内容与派它时不同时删等额度登记顶掉旧的一轮，
#       旧的退 75；finalize_one 把被顶了的收掉，不当失败/额度尽、不叫醒、不占换场所重派与额度的次数，随后按新任务书只再派一次；任务书没改照旧等；
#       恰好醒了（登记已没、进程已在干活）的不派第二份，等它跑完照老办法收。
#       （负向核对，每条都真的改坏一次看它变红：① dispatch_one 不删等额度登记——登记还在、旧的永远等不到点，①红；另断言里“旧的一轮不等了”要求你在状态的 waiting 里认出来）。
#       ② finalize_one 把被顶了的当失败（关掉 superseded 那条支路）——事件出现“环境失败第 2 次”，①红（实测 j=1）。
#       ③ finalize_one 只看 superseded 记号、不核对退出码 75 与日志“已经换别家接手”——单独改坏后 ①②③ 仍全绿：说明这个双保险在夹具里靠 dispatch_one 那句 `if not os.path.exists(qf)` 兜着，单独坏 finalize 一处还挡得住；
#        要让它红得把 dispatch_one 那句反过来（登记恰好先被它自己拿走时反而记被顶了）才看得出来——实测 ① d/e 红（没记 superseded / 没说旧的一轮不等了）。
#       ④ 内容没变也删——②登记没了，红；⑤ 已醒的也顶（不看 placing.quota_waiting 直接删）——③ launched 非空 / superseded 被记，红。
cat > "$EN/w" <<'EW'
#!/usr/bin/env bash
out="$3"; job=$(basename "$(dirname "$out")")
if [ -f "$1/_tmp/released" ]; then
  : > "$out/awake-started"
  sleep "${W_SLEEP:-0}"
  echo "$job 干活" >> "$1/change.txt"; git -C "$1" add change.txt 2>/dev/null && git -C "$1" commit -qm "$job 干活" 2>/dev/null || :
  printf '报告\n' > "$out/stdout.txt"; echo 0 > "$out/rc"; exit 0
fi
dur=3600; case "$job" in *psq3*) dur=6;; esac
printf '%s %s\n' "$(( $(date +%s) + dur ))" "额度用完" > "$out/cooldown"
exit 1
EW
chmod +x "$EN/w"
oldpf="$FAC_ENGINES"; export FAC_ENGINES=w   # 这里专测等额度这条队；有别家能接会马上换（另有用例）
legacy_m2_cache w
export FAC_QUOTA_POLL=0.2 FAC_QUOTA_JITTER=0
regq() { [ -n "$(ls _tmp/factory/quota-wait/$1@w 2>/dev/null)" ]; }
supq() { python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1]))["inflight"][sys.argv[2]].get("superseded") else 1)' .factory/pump/state.json "$1"; }
tallyjq() { grep -c "\"job\":\"$1\"" _tmp/factory/tally.jsonl 2>/dev/null || echo 0; }

# ① 真等额度时改了任务书：删登记顶掉旧的，只按新任务书再跑一次
cln; rm -f _tmp/factory/tally.jsonl "$CF/cooldown/w" "$CF/near-limit/w"; rm -rf _tmp/factory/quota-wait _tmp/wt-psq1 _tmp/factory/psq1
qjob psq1 作者 w 0.5 ""
runstep 1; waitfor 'regq psq1' 120; a=$?
python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; sys.exit(0 if placing.quota_waiting(sys.argv[2],"psq1","w") else 1)' "$H" "$PWD"; b=$?
mkdir -p .factory/queue/psq1; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n第二轮\n' > .factory/queue/psq1/brief.md
runstep 1
regq psq1 && c=1 || c=0
supq psq1; d=$?
hasf "$(python3 -c 'import json; print(list(json.load(open(".factory/pump/state.json")).get("waiting",{}).values()))')" "旧的一轮不等了"; e=$?
gone
ii=0; while [ "$(tallyjq psq1)" != 2 ] && [ $ii -lt 60 ]; do runstep 1; sleep 0.3; ii=$((ii+1)); done
[ "$(tallyjq psq1)" = 2 ]; f=$?
waitfor '[ -s _tmp/factory/psq1/brief.run.md ] && grep -q 第二轮 _tmp/factory/psq1/brief.run.md' 120; g=$?
[ "$(grep -c 第二轮 _tmp/factory/psq1/brief.run.md)" = 1 ]; h=$?
ii=0; while [ $ii -lt 60 ]; do python3 -c 'import json,sys; sys.exit(0 if "psq1" not in json.load(open(".factory/pump/state.json")).get("inflight",{}) else 1)' && break; runstep 1; sleep 0.3; ii=$((ii+1)); done
python3 -c 'import json,sys; sys.exit(0 if "psq1" not in json.load(open(".factory/pump/state.json")).get("inflight",{}) else 1)'; i2=$?
! grep -q '"reason": "额度尽"' .factory/pump/events.jsonl 2>/dev/null && ! grep -q '"reason": "环境失败第 2 次"' .factory/pump/events.jsonl 2>/dev/null; j=$?
stt="$(python3 -c 'import json; s=json.load(open(".factory/pump/state.json")); print("env" in s.get("env_retries",{}), "psq1" in s.get("env_retries",{}), "psq1" in s.get("quota_times",{}), "psq1" in s.get("quota_hold",{}))')"
[ "$stt" = "False False False False" ]; k=$?
[ -f _tmp/wt-psq1/change.txt ]; l=$?
echo "--ps22① a=$a b=$b c=$c d=$d e=$e f=$f g=$g h=$h i2=$i2 j=$j k=$k l=$l stt=$stt"
[ "$a$b$c$d$e$f$g$h$i2$j$k$l" = 000000000000 ]; r1=$?
[ $r1 = 0 ] || { echo "--ps22① step.out--"; cat "$T/step.out"; echo "--state--"; cat .factory/pump/state.json; echo "--events--"; cat .factory/pump/events.jsonl 2>/dev/null; ls _tmp/factory/quota-wait 2>/dev/null; }
ok "泵一步·等额度改任务书顶掉旧的一轮：删登记、旧的退75、新任务书只跑一次，不当失败/额度尽不叫醒、不占次数" $r1
killsteps; cln; rm -f "$CF/cooldown/w"; rm -rf _tmp/factory/quota-wait _tmp/wt-psq1 _tmp/factory/psq1 _tmp/factory/psq1-审查 _tmp/factory/psq1-验收

# ② 真等额度、任务书内容没变：照旧等，不派第二份
cln; rm -f _tmp/factory/tally.jsonl "$CF/cooldown/w"; rm -rf _tmp/factory/quota-wait _tmp/wt-psq2 _tmp/factory/psq2
qjob psq2 作者 w 0.5 ""
cp .factory/queue/psq2/brief.md "$T/psq2.brief.bak"
runstep 1; waitfor 'regq psq2' 120; a=$?
mkdir -p .factory/queue/psq2; cp "$T/psq2.brief.bak" .factory/queue/psq2/brief.md   # 原样放回同一份：fac 给 _tmp 那份补的时限行不算改过（负向核对：拿 _tmp 那份盖回，hash 变了误当改过顶掉它，登记没了，红）
runstep 1; runstep 1; runstep 1
regq psq2; b=$?
supq psq2 && c=1 || c=0
[ "$(tallyjq psq2)" = 1 ]; d=$?
python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; sys.exit(0 if placing.quota_waiting(sys.argv[2],"psq2","w") else 1)' "$H" "$PWD"; e=$?
echo "--ps22② a=$a b=$b c=$c d=$d e=$e"
[ "$a$b$c$d$e" = 00000 ]; r2=$?
[ $r2 = 0 ] || { cat "$T/step.out"; cat .factory/pump/state.json; }
ok "泵一步·等额度任务书没改照旧等：登记在、进程活着、不派第二份、不顶" $r2
killsteps; cln; rm -f "$CF/cooldown/w"; rm -rf _tmp/factory/quota-wait _tmp/wt-psq2 _tmp/factory/psq2

# ③ 恰好醒了（登记已没、进程已在干活）且任务书改了：不派第二份，等它跑完
cln; rm -f _tmp/factory/tally.jsonl "$CF/cooldown/w"; rm -rf _tmp/factory/quota-wait _tmp/wt-psq3 _tmp/factory/psq3
export W_SLEEP=4
qjob psq3 作者 w 0.5 ""
runstep 1; waitfor 'regq psq3' 120; a=$?
mkdir -p _tmp/wt-psq3/_tmp; : > _tmp/wt-psq3/_tmp/released
waitfor '[ ! -f _tmp/factory/quota-wait/psq3@w ] && [ -e _tmp/factory/psq3/out-w/awake-started ]' 150; b=$?
mkdir -p .factory/queue/psq3; printf '角色：作者\n引擎：w 自检\n资源：cpu=0.5 mem=1\n# 任务\n第二轮\n' > .factory/queue/psq3/brief.md
runstep 1; J="$(jj)"; hasf "$J" '"launched": []'; c=$?
supq psq3 && d=1 || d=0
sleep 1; runstep 1; J="$(jj)"; hasf "$J" '"launched": []'; e=$?
echo "--ps22③ a=$a b=$b c=$c d=$d e=$e"
[ "$a$b$c$d$e" = 00000 ]; r3=$?
[ $r3 = 0 ] || { cat "$T/step.out"; cat .factory/pump/state.json; }
ok "泵一步·恰好醒了已在干活：登记没了不顶、不派第二份，等它跑完照老办法收" $r3
unset W_SLEEP
killsteps; cln; rm -f "$CF/cooldown/w"; rm -rf _tmp/factory/quota-wait _tmp/wt-psq3 _tmp/factory/psq3
unset FAC_QUOTA_POLL FAC_QUOTA_JITTER
export FAC_ENGINES="$oldpf"
legacy_m2_cache "$FAC_ENGINES"

cln; rm -rf "$CF/dispatch"; printf 'FAC_UI=no\n' > .factory/config

# ps24. quota_wait 等到一半异家恢复（跨家验收：作者 engc，先派 enga，engb 一开始也在冷却）：
#       登记写盘后清掉 engb 的冷却，quota_wait 自己清登记退 75、打明“恢复期间有别家能接（engb）”；
#       泵不占环境失败/额度次数、不叫醒，把活回队后立刻改派 engb 跑通；“只有那家能做”绝不提前切；
#       同一件已经白换过一次再退 75 就落回额度路计次，第 4 次挂起，绝不乒乓死循环。
#      （负向核对：① 撤掉 quota_wait 循环里的复查，登记留着、fac-rc 一直不写，a/b 红；② accept 把 75 收成 INCONCLUSIVE，rc1 不是 75、泵记环境失败，e/f 红；
#       ③ finalize_one 照旧被 outcome.quota 挡住，fin 里没有“交回来换人”、env/quota 账出现，f/g 红；④ quota_only_that 不看任务书，反例登记被清，b/c 红；⑤ 不限次数白换，quota_switch 超过 1、额度尽第 4 次没有，rrp 红）
cp "$EN/enga" "$T/enga.generic"; cp "$EN/engb" "$T/engb.generic"
cat > "$EN/enga" <<'EQW'
#!/usr/bin/env bash
[ "${1:-}" = --quota ] && exit 3
out="$3"
printf '%s %s\n' "$(( $(date +%s) + 600 ))" "测试额度" > "$out/cooldown"
printf '额度没了\n' > "$out/stderr.txt"
echo 1 > "$out/rc"
exit 1
EQW
cat > "$EN/engc" <<'EQC'
#!/usr/bin/env bash
[ "${1:-}" = --quota ] && exit 3
printf '报告\n' > "$3/stdout.txt"; echo 0 > "$3/rc"; exit 0
EQC
chmod +x "$EN/enga" "$EN/engc"
oldpfq="$FAC_ENGINES"; export FAC_ENGINES="enga engb engc" FAKE_VERDICT=VERIFIED FAC_QUOTA_POLL=0.2 FAC_QUOTA_JITTER=0 FAC_QUOTA_ALT_CHECK_S=0
legacy_m2_cache "$FAC_ENGINES"
regqe() { [ -e "_tmp/factory/quota-wait/$1@$2" ]; }
qwclean() { rm -f _tmp/factory/tally.jsonl "$CF/cooldown/enga" "$CF/cooldown/engb" "$CF/cooldown/engc" "$CF/near-limit/enga" "$CF/near-limit/engb" "$CF/near-limit/engc"; rm -rf _tmp/factory/quota-wait _tmp/factory/pqwf-验收 _tmp/factory/pqwo-验收 _tmp/factory/pqpp _tmp/wt-acc-pqwf-验收 _tmp/wt-acc-pqwo-验收; }

# ① 正例（跨家验收）：engb 恢复后，等 enga 的 quota_wait 不再干睡，泵免费交回并改派 engb 跑通
qwclean
mkdir -p "$CF/cooldown"; printf '%s %s\n' "$(( $(date +%s) + 600 ))" "测试额度" > "$CF/cooldown/engb"
qjob pqwf-验收 验收 enga 0.5 $'需要：无界面\n作者工作树：_tmp/wt-x\n改动作者：engc'
runstep 1
waitfor 'regqe pqwf-验收 enga' 100; a=$?
rm -f "$CF/cooldown/engb"
waitfor '[ -s .factory/pump/pqwf-验收.fac-rc ]' 100; b=$?
rc1="$(cat .factory/pump/pqwf-验收.fac-rc 2>/dev/null)"
[ ! -e _tmp/factory/quota-wait/pqwf-验收@enga ]; c=$?
grep -qF 'pqwf-验收：等 enga 恢复期间有别家能接（engb），交回泵换人' .factory/pump/pqwf-验收.log 2>/dev/null; d=$?
[ "$rc1" = 75 ]; e=$?
gone
runstep 0; cp "$T/step.out" "$T/qw-fin"
grep -q '等 enga 恢复期间有别家能接，fac run 交回来换人' "$T/qw-fin"; f=$?
python3 -c 'import json,os,sys; s=json.load(open(".factory/pump/state.json")); sys.exit(0 if "pqwf-验收" not in s.get("env_retries",{}) and "pqwf-验收" not in s.get("quota_times",{}) and "pqwf-验收" not in s.get("quota_hold",{}) and int((s.get("quota_switch") or {}).get("pqwf-验收") or 0)==1 and os.path.isfile(".factory/queue/pqwf-验收/brief.md") else 1)'; g=$?
! grep -q '"reason": "额度尽"' .factory/pump/events.jsonl 2>/dev/null; h=$?
runstep 1; cp "$T/step.out" "$T/qw-disp"
grep -q '^派：pqwf-验收（engb' "$T/qw-disp"; i=$?
waitfor '[ -s .factory/pump/pqwf-验收.fac-rc ]' 150; j=$?
rc2="$(cat .factory/pump/pqwf-验收.fac-rc 2>/dev/null)"
[ "$rc2" = 0 ] && [ "$(cat _tmp/factory/pqwf-验收/out-engb/rc 2>/dev/null)" = 0 ]; k=$?
grep -q '== 验收 pqwf-验收：VERIFIED（engb 验 engc' .factory/pump/pqwf-验收.log 2>/dev/null; l=$?
gone; runstep 0
[ "$a$b$c$d$e$f$g$h$i$j$k$l" = 000000000000 ]; rr1=$?
[ $rr1 = 0 ] || { echo "--ps24① a=$a b=$b c=$c d=$d e=$e f=$f g=$g h=$h i=$i j=$j k=$k l=$l rc1=$rc1 rc2=$rc2--"; cat "$T/qw-fin" "$T/qw-disp" 2>/dev/null; tail -80 .factory/pump/pqwf-验收.log 2>/dev/null; cat .factory/pump/state.json 2>/dev/null; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "泵一步·跨家验收等额度中途异家恢复：quota_wait 清登记退75，泵零惩罚回队并立即改派 engb 跑通" $rr1
killsteps; cln; qwclean

# ② 反例：任务书点名“只有那家能做”，engb 恢复了也照旧等 enga，不提前切人
mkdir -p "$CF/cooldown"; printf '%s %s\n' "$(( $(date +%s) + 600 ))" "测试额度" > "$CF/cooldown/engb"
mkdir -p .factory/queue/pqwo-验收
cat > .factory/queue/pqwo-验收/brief.md <<'EOB'
角色：验收
引擎：enga 只有那家能做
资源：cpu=0.5 mem=1
需要：无界面
作者工作树：_tmp/wt-x
改动作者：engc
# 任务
## 照样要能用的
没有收紧
EOB
runstep 1
waitfor 'regqe pqwo-验收 enga' 100; a=$?
rm -f "$CF/cooldown/engb"
holdbad=0
for _i in $(seq 1 30); do
  if ! regqe pqwo-验收 enga || [ -s .factory/pump/pqwo-验收.fac-rc ]; then holdbad=1; break; fi
  sleep 0.1
done
regqe pqwo-验收 enga; b=$?
[ ! -s .factory/pump/pqwo-验收.fac-rc ]; c=$?
! grep -qF 'pqwo-验收：等 enga 恢复期间有别家能接' .factory/pump/pqwo-验收.log 2>/dev/null; d=$?
[ "$holdbad" = 0 ]; e=$?
[ "$a$b$c$d$e" = 00000 ]; rr2=$?
[ $rr2 = 0 ] || { echo "--ps24② a=$a b=$b c=$c d=$d e=$e holdbad=$holdbad--"; tail -60 .factory/pump/pqwo-验收.log 2>/dev/null; ls -l _tmp/factory/quota-wait 2>/dev/null; cat .factory/pump/state.json 2>/dev/null; }
ok "泵一步·只有那家能做：异家恢复也不提前切，登记保留继续等原引擎" $rr2
killsteps; cln; qwclean

# ③ 反例（防乒乓）：quota_switch 已经记过 1 次，再收到同样的退 75 不走免费白换；落回额度路计次，第 4 次挂起叫醒
pqpp="$(python3 - "$H" "$PWD" <<'PYPP'
import contextlib, io, json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump
root = sys.argv[2]
job = "pqpp"
brief = "角色：调研\n引擎：enga 自检\n资源：cpu=0.1 mem=0.1\n# 查\n"
fd = os.path.join(root, "_tmp", "factory", job)
out = os.path.join(fd, "out-enga")
os.makedirs(out, exist_ok=True)
open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(brief)
open(os.path.join(out, "cooldown"), "w", encoding="utf-8").write(str(int(time.time() + 600)) + " 测试额度\n")
open(os.path.join(out, "rc"), "w", encoding="utf-8").write("1\n")
pd = pump.pump_dir(root)
os.makedirs(pd, exist_ok=True)
open(os.path.join(pd, job + ".log"), "w", encoding="utf-8").write(job + "：等 enga 恢复期间有别家能接（engb），交回泵换人\n")
open(os.path.join(pd, job + ".fac-rc"), "w", encoding="utf-8").write("75\n")
st = pump.load_state(root)
st.setdefault("quota_switch", {})[job] = 1
for _ in range(pump.QUOTA_TIMES):
    now = time.time()
    os.utime(os.path.join(out, "cooldown"), (now, now))
    os.utime(os.path.join(out, "rc"), (now, now))
    st["inflight"][job] = {"pid": 0, "engine": "enga", "role": "调研", "started": now, "worktree": "", "log_offset": 0,
                           "brief_hash": pump.brief_hash(brief), "author": ""}
    with contextlib.redirect_stdout(io.StringIO()):
        try:
            pump.finalize_one(root, st, job, {}, step_mode=True)
        except pump.Wake:
            pass   # finalize 直接单测没有外层 --step 兜 Wake；事件和状态已在 emit 里落盘
rows = []
try:
    rows = [json.loads(x) for x in open(os.path.join(pump.pump_dir(root), "events.jsonl"), encoding="utf-8") if x.strip()]
except OSError:
    pass
reasons = [x.get("reason", "") for x in rows if x.get("job") == job]
ok = (int((st.get("quota_switch") or {}).get(job) or 0) == 1
      and not (st.get("env_retries") or {}).get(job)
      and any(x.startswith("额度尽第 4 次") for x in reasons)
      and not any(x.startswith("环境失败") for x in reasons)
      and os.path.isfile(os.path.join(pump.queue_dir(root), job, "brief.md")))
print("ok" if ok else "bad sw=%s env=%s reasons=%s" % ((st.get("quota_switch") or {}).get(job), (st.get("env_retries") or {}).get(job), reasons))
PYPP
)"
[ "$pqpp" = ok ]; rrp=$?
[ $rrp = 0 ] || { echo "--ps24③ $pqpp--"; cat .factory/pump/events.jsonl 2>/dev/null; cat .factory/pump/state.json 2>/dev/null; }
ok "泵一步·quota_wait 退75防乒乓：同一件只免费白换一次，再退落回额度路计次，第4次挂起不死循环" $rrp
cln; qwclean

unset FAKE_VERDICT FAC_QUOTA_POLL FAC_QUOTA_JITTER FAC_QUOTA_ALT_CHECK_S
cp "$T/enga.generic" "$EN/enga"; cp "$T/engb.generic" "$EN/engb"; chmod +x "$EN/enga" "$EN/engb"; rm -f "$EN/engc"
export FAC_ENGINES="$oldpfq"
legacy_m2_cache "$FAC_ENGINES"

cln; rm -rf "$CF/dispatch"; printf 'FAC_UI=no\n' > .factory/config

# ps23. 免费的做砸一次（不是工人自己的毛病）：下一次同一件活自动换订阅的；工人故障不算做砸升级
#      （负向核对：mark_free_failure 不记/choose_engine 不升订阅，下面红）
cln; rm -f _tmp/factory/tally.jsonl "$CF/free-failed" 2>/dev/null; rm -rf _tmp/factory/pfreej _tmp/wt-pfreej _tmp/factory/paccnv _tmp/wt-paccnv "$EN/pfree"
cat > "$EN/pfree" <<'EPF'
#!/usr/bin/env bash
# 收费：免费
out="$3"; job=$(basename "$(dirname "$out")")
if [ "$job" = "paccnv" ]; then
  echo "$job $RANDOM" >> "$1/change.txt"; git -C "$1" add change.txt 2>/dev/null && git -C "$1" commit -qm "$job 作者改动" 2>/dev/null || :
  printf '报告\n' > "$out/stdout.txt"; echo 0 > "$out/rc"; exit 0
fi
printf '没做成\n' > "$out/stdout.txt"; echo 1 > "$out/rc"; exit 1
EPF
chmod +x "$EN/pfree"
oldeng="$FAC_ENGINES"; export FAC_ENGINES="pfree devin"
legacy_m2_cache "$FAC_ENGINES"
qjob pfreej 作者 pfree 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/pfreej/out-pfree/rc ]' 60; a=$?; gone
runstep 1
waitfor '[ -f _tmp/factory/pfreej/out-devin/rc ]' 60; b=$?; gone; runstep 0
[ -f _tmp/factory/pfreej/free-failed ] && grep -q '^pfree$' _tmp/factory/pfreej/free-failed && [ -f _tmp/factory/pfreej/out-devin/rc ]; c=$?
echo "--ps23 free a=$a b=$b c=$c eng=$FAC_ENGINES"
[ "$a$b$c" = 000 ]; r=$?
[ $r = 0 ] || { cat "$T/step.out"; ls -la _tmp/factory/pfreej 2>/dev/null; }
ok "泵一步·免费的做砸一次：下一件同活自动换订阅的，free-failed 记下（不是工人毛病才升）" $r
# 验收没过也升：作者是免费的，验收判 NO，同一件事记 free-failed
cln; rm -rf _tmp/factory/paccnv _tmp/wt-paccnv _tmp/wt-paccnv-验收 _tmp/factory/paccnv-验收
qjob paccnv 作者 pfree 0.5 ""
runstep 1; waitfor '[ -f _tmp/factory/paccnv/out-pfree/rc ]' 60; a=$?; gone; runstep 0
qjob paccnv-验收 验收 devin 0.5 ""
runstep 2; waitfor '[ -f _tmp/factory/paccnv-验收/out-devin/rc ]' 60; b=$?; gone; runstep 0; runstep 0
[ -f _tmp/factory/paccnv/free-failed ] && grep -q '^pfree$' _tmp/factory/paccnv/free-failed; c=$?
echo "--ps23 acc a=$a b=$b c=$c"
[ "$a$b$c" = 000 ]; r2=$?
[ $r2 = 0 ] || { cat "$T/step.out"; cat .factory/pump/events.jsonl 2>/dev/null | tail -5; ls -la _tmp/factory/paccnv 2>/dev/null; }
ok "泵一步·免费作者验收没过：同一件活记 free-failed，下一次换订阅的" $r2
export FAC_ENGINES="$oldeng"
legacy_m2_cache "$FAC_ENGINES"
rm -f "$EN/pfree"; cln; rm -rf _tmp/factory/pfreej _tmp/factory/paccnv _tmp/factory/paccnv-验收 _tmp/wt-pfreej _tmp/wt-paccnv _tmp/wt-paccnv-验收 "$CF/cooldown/pfree" "$CF/near-limit/pfree"

# A1-A6. 叫醒账：过期的按现在状态判（判断只在 scripts/wakes.py），同一件活只留最新一条，同一句没读只记次数，
#         没人读只暂存、读了按当时状态生成，running 死登记每轮清（等额度、远程在跑、刚起来的不清），
#         旧格式/写坏的行/轮转/两个泵同时读/重启都不丢不崩
wake_acc="$(python3 - "$H" "$T" <<'PY'
import io, os, sys, tempfile, time, json, contextlib, subprocess, shutil
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, wakes, dispatch, placing

def mk(name):
    r = os.path.join(T, "wake-" + name)
    os.makedirs(os.path.join(r, ".factory", "pump"), exist_ok=True)
    os.makedirs(os.path.join(r, ".factory", "queue"), exist_ok=True)
    os.makedirs(os.path.join(r, "_tmp", "factory"), exist_ok=True)
    return r

def qjob(r, name, brief="角色：作者\n资源：cpu=1 mem=1\n# x\n"):
    d = os.path.join(r, ".factory", "queue", name)
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, "brief.md"), "w", encoding="utf-8").write(brief)

def add_ev(r, rows):
    with open(os.path.join(r, ".factory", "pump", "events.jsonl"), "w", encoding="utf-8") as f:
        for x in rows:
            f.write(json.dumps(x, ensure_ascii=False) + "\n")

def show_wait(r):
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = pump.wait_events(r, 0.001)
    return rc, buf.getvalue()

# ---- A1: 118 条账本 + 项目状态 -> 只打出真要处理的，其余一行带过 ----
r = mk("a1")
try:
    qjob(r, "qbad")
    st = pump.load_state(r)
    st["suspended"] = {"qbad": {"reason": "任务书写错", "hash": "x"}}
    st["inflight"] = {"busy": {"pid": os.getpid(), "started": time.time(), "engine": "zcode", "role": "作者"}}
    pump.save_state(r, st)
    rows = []
    i = [1]
    def ev(job, reason, action="看这个", t="2026-01-01T00:00:00Z"):
        rows.append({"id": i[0], "t": t, "job": job, "reason": reason, "action": action}); i[0] += 1
    for _ in range(45): ev("", "队列派不动", "有活但 60 秒一直派不动：甲 等依赖 乙")
    for _ in range(28): ev("", "队列空了", "写下一批任务书")
    landed = open(os.path.join(r, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8")
    nowz = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 10))
    for k in range(15):
        ev("done%d" % k, "交活了", "看报告"); landed.write("%s\t0.1\tdone%d\t-\t1\t0\n" % (nowz, k))
    for k in range(15): ev("ghost%d" % k, "没跑起来", "按这句改好")
    for k in range(13):
        ev("round%d" % k, "第 3 轮还不过", "看任务书"); landed.write("%s\t0.1\tround%d\t-\t1\t0\n" % (nowz, k))
    landed.close()
    ev("needme", "验收 NO", "合成返工任务书重派", "2026-12-16T00:00:00Z")
    ev("qbad", "任务书写错", "改任务书", "2026-12-16T00:00:01Z")
    assert len(rows) == 118
    add_ev(r, rows)
    rc, out = show_wait(r)
    ls = [x for x in out.splitlines() if x.strip()]
    valid = [x for x in ls if x.startswith("叫醒：")]
    assert rc == 0 and len(valid) == 2, out
    assert valid[0].startswith("叫醒：验收 NO") and valid[1].startswith("叫醒：任务书写错"), out
    assert any("另有 116 条已经过去了" in x for x in ls), out
    assert wakes.read_cursor(r) == 118
finally:
    shutil.rmtree(r, ignore_errors=True)

# ---- A2: 每种过期各一例、每种看着像过期其实没过期各一例 ----
def one_event(r, job, reason, action, **extra):
    st = pump.load_state(r)
    assert pump.append_event(r, st, job, reason, action) is True
    return st

# 过期 1：后来又派了/正在跑
r = mk("a2run"); qjob(r, "a")
try:
    one_event(r, "a", "任务书写错", "改任务书")
    st = pump.load_state(r); st["inflight"] = {"a": {"pid": os.getpid(), "started": time.time(), "engine": "z", "role": "作者"}}; pump.save_state(r, st)
    assert wakes.unread_events(r) == []
finally: shutil.rmtree(r, ignore_errors=True)
# 过期 2：过了（双 YES 进待合并）
r = mk("a2pass"); qjob(r, "b")
try:
    one_event(r, "b", "验收 NO", "返工")
    open(os.path.join(r, ".factory", "queue", "ready.tsv"), "w", encoding="utf-8").write("%f\tb\n" % time.time())
    assert wakes.unread_events(r) == []
finally: shutil.rmtree(r, ignore_errors=True)
# 过期 3：合并了
r = mk("a2merge"); qjob(r, "c")
try:
    one_event(r, "c", "交活了", "看报告")
    open(os.path.join(r, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8").write(
        "%s\t0.1\tc\t-\t1\t0\n" % time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 10)))
    assert wakes.unread_events(r) == []
finally: shutil.rmtree(r, ignore_errors=True)
# 过期 4：从队列拿走了
r = mk("a2gone"); qjob(r, "d")
try:
    one_event(r, "d", "任务书写错", "改任务书")
    shutil.rmtree(os.path.join(r, ".factory", "queue", "d"))
    assert wakes.unread_events(r) == []
finally: shutil.rmtree(r, ignore_errors=True)
# 过期 5：队列空了以后又有活在跑在排
r = mk("a2empty")
try:
    one_event(r, "", "队列空了", "写下一批")
    qjob(r, "e")
    assert wakes.unread_events(r) == []
finally: shutil.rmtree(r, ignore_errors=True)
# 没过期 1：重派了但又停住（还在队列里停着）
r = mk("a2stopped"); qjob(r, "f")
try:
    one_event(r, "f", "任务书写错", "改任务书")
    st = pump.load_state(r); st["suspended"] = {"f": {"reason": "任务书写错", "hash": "x"}}; pump.save_state(r, st)
    assert len(wakes.unread_events(r)) == 1
finally: shutil.rmtree(r, ignore_errors=True)
# 没过期 2：合并了又来新一轮（旧 landed 记录不该把新一轮的叫醒判过期）
r = mk("a2newround"); qjob(r, "g")
try:
    open(os.path.join(r, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8").write(
        "%s\t0.1\tg\t-\t1\t0\n" % time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 30)))
    one_event(r, "g", "任务书写错", "改任务书")
    assert len(wakes.unread_events(r)) == 1
finally: shutil.rmtree(r, ignore_errors=True)

# ---- A3: 同一句连着发 50 次 -> 账里一行，次数 50 ----
r = mk("a3"); qjob(r, "h")
try:
    st = pump.load_state(r)
    for n in range(50):
        got = pump.append_event(r, st, "h", "任务书写错", "同一句话")
        assert got == (n == 0), (n, got)
    lines = [x for x in open(os.path.join(r, ".factory", "pump", "events.jsonl"), encoding="utf-8") if x.strip()]
    assert len(lines) == 1, lines
    row = json.loads(lines[0])
    assert row.get("count") == 50 and row.get("last"), row
    assert "同样的 50 条" in show_wait(r)[1]
finally: shutil.rmtree(r, ignore_errors=True)

# ---- A4: 没人读 3 小时 -> 账本不涨；回来读到的是当时的状态 ----
r = mk("a4"); qjob(r, "q")
try:
    old = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 3 * 3600))
    add_ev(r, [{"id": 1, "t": old, "job": "q", "reason": "任务书写错", "action": "改任务书"}])
    before = open(os.path.join(r, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    st = pump.load_state(r)
    for k in range(20):
        assert pump.append_event(r, st, "q", "任务书写错", "改任务书") is False
    assert open(os.path.join(r, ".factory", "pump", "events.jsonl"), encoding="utf-8").read() == before
    assert os.path.exists(os.path.join(r, ".factory", "pump", "events.pending.json"))
    # 回来时状态还是停着：按现在状态生成一条，账里仍只有这一件活一条
    rc, out = show_wait(r)
    assert "叫醒：任务书写错：改任务书" in out, out
    assert wakes.read_cursor(r) >= 1
    # 有人读过后再写照常入账
    assert pump.append_event(r, pump.load_state(r), "q2", "任务书写错", "新事") is True
finally: shutil.rmtree(r, ignore_errors=True)
# 没人读暂存的事，回来时状态已经过去了：不生成
r = mk("a4gone"); qjob(r, "z")
try:
    old = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 3 * 3600))
    add_ev(r, [{"id": 1, "t": old, "job": "z", "reason": "任务书写错", "action": "改任务书"}])
    st = pump.load_state(r)
    pump.append_event(r, st, "z", "任务书写错", "改任务书")   # 进暂存
    st = pump.load_state(r); st["inflight"] = {"z": {"pid": os.getpid(), "started": time.time(), "engine": "z", "role": "作者"}}; pump.save_state(r, st)
    with wakes.event_lock(r):
        got = wakes.materialize_pending_locked(r)
    assert got == [] and wakes.unread_events(r) == []
finally: shutil.rmtree(r, ignore_errors=True)

# ---- A5: 死登记被清；等额度的、远程还在跑的、刚起来的不被清 ----
r = mk("a5"); rd = os.path.join(r, "_tmp", "factory", "running"); os.makedirs(rd)
try:
    now = time.time()
    dead = subprocess.Popen(["true"]); dead.wait()
    live = subprocess.Popen(["sleep", "30"])
    def wf(name, pid, job, eng, t0, pstart="", out=None):
        open(os.path.join(rd, name), "w", encoding="utf-8").write(
            "%s\t%s\t作者\t%s\t%s\t%d\ttok\t%s\n" % (pid, job, os.path.join(r, "_tmp", "wt"), out or os.path.join(r, "_tmp", "factory", job, "out-" + eng), t0, pstart))
    wf("dead-e", dead.pid, "dead", "e", now - 5000)
    wf("fresh-e", dead.pid, "fresh", "e", now - 5)
    wf("live-e", live.pid, "live", "e", now - 5, placing.process_start(live.pid))
    wf("reused-e", live.pid, "reused", "e", now - 5000)   # 启动时间对不上：进程号被顶了
    qd = os.path.join(r, "_tmp", "factory", "quota-wait"); os.makedirs(qd)
    open(os.path.join(qd, "qw@e"), "w", encoding="utf-8").write(
        "%d\t%d\te\tqw\t%s\t60\t作者\t%s\n" % (time.time() + 3600, live.pid, os.path.join(r, "_tmp", "wt"), placing.process_start(live.pid)))
    wf("qw-e", dead.pid, "qw", "e", now - 5000)
    outd = os.path.join(r, "_tmp", "factory", "rem", "out-e"); os.makedirs(outd)
    json.dump({"selected": {"name": "fh", "type": "host", "conn": "fh"}}, open(os.path.join(outd, "placement.json"), "w"))
    wf("rem-e", dead.pid, "rem", "e", now - 5000, out=outd)
    removed = wakes.sweep_running(r, now=now)
    left = sorted(os.listdir(rd))
    assert "dead-e" in removed and "reused-e" in removed and "live-e" not in removed, (removed, left)
    assert left == ["fresh-e", "live-e", "qw-e", "rem-e"], left
    live.kill(); live.wait()
finally: shutil.rmtree(r, ignore_errors=True)

# ---- A6: 旧格式、写坏的行、轮转、两个泵同时读、重启都不丢不崩 ----
r = mk("a6"); qjob(r, "oldj")
try:
    oldrows = [{"id": 1, "t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "job": "oldj", "reason": "任务书写错", "action": "旧格式"}]
    add_ev(r, oldrows)
    with open(os.path.join(r, ".factory", "pump", "events.jsonl"), "a", encoding="utf-8") as f:
        f.write("{写坏了不是 JSON\n")
    assert len(wakes.unread_events(r)) == 1   # 旧格式照读，坏行跳过不崩
    # 写坏的行留着，别的一行不丢
    st = pump.load_state(r)
    pump.append_event(r, st, "oldj", "任务书写错", "旧格式")
    txt = open(os.path.join(r, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "{写坏了不是 JSON" in txt and len(wakes.unread_events(r)) == 1
    # 两个泵同时读：事件不丢
    add_ev(r, [
        {"id": 10, "t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "job": "x1", "reason": "验收 NO", "action": "一"},
        {"id": 11, "t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "job": "x2", "reason": "审查 NO", "action": "二"},
        {"id": 12, "t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "job": "x3", "reason": "交活了", "action": "三"},
    ])
    code = "import sys; sys.path.insert(0, sys.argv[1]); import pump; pump.wait_events(sys.argv[2], 0.001)"
    p1 = subprocess.Popen([sys.executable, "-c", code, os.path.join(H, "scripts"), r], stdout=subprocess.PIPE, text=True)
    p2 = subprocess.Popen([sys.executable, "-c", code, os.path.join(H, "scripts"), r], stdout=subprocess.PIPE, text=True)
    o1, _ = p1.communicate(timeout=20); o2, _ = p2.communicate(timeout=20)
    allout = o1 + o2
    for word in ("一", "二", "三"):
        assert ("叫醒：" in allout and word in allout), allout
    assert wakes.read_cursor(r) == 12
    # 重启（state.json 写坏、游标保留）不重号不丢
    open(os.path.join(r, ".factory", "pump", "state.json"), "w").write("{坏了")
    st = pump.load_state(r)
    pump.append_event(r, st, "x4", "任务书写错", "重启后")
    ids = [int(json.loads(x)["id"]) for x in open(os.path.join(r, ".factory", "pump", "events.jsonl"), encoding="utf-8") if x.strip().startswith("{")]
    assert max(ids) >= 13 and len(ids) == len(set(ids)), ids
    # 交活了在清空 inflight 前写下（snap.phase=running），收尾清空后仍有效、不误标“那件已经不在跑了”
    pump.save_state(r, {"inflight": {"gs1": {"pid": os.getpid(), "role": "调研", "engine": "enga", "started": time.time(), "worktree": r}}})
    st = pump.load_state(r)
    pump.append_event(r, st, "gs1", "交活了", "园丁交活")
    pump.save_state(r, {"inflight": {}})
    eff_gs, exp_gs = wakes.effective_events(r)
    assert any(e.get("job") == "gs1" and e.get("reason") == "交活了" for e in eff_gs), (eff_gs, exp_gs)
    assert not any(e.get("job") == "gs1" for e, _ in exp_gs), exp_gs
    wakes.mark_read(r, wakes.max_event_id(r))
    # wait_events 长驻超过 quiet_s 仍保活 touch_reader 且兜底 materialize pending，不漏叫醒
    os.environ["FAC_WAKE_QUIET_S"] = "2"
    try:
        os.makedirs(os.path.join(r, ".factory", "queue", "keepq"), exist_ok=True)
        open(os.path.join(r, ".factory", "queue", "keepq", "brief.md"), "w").write("角色：作者\n资源：cpu=0.5 mem=1\n# 占位\n")
        dd = os.path.join(os.environ.get("FAC_HOME") or os.path.join(os.environ["HOME"], ".config", "factory"), "dispatch")
        os.makedirs(dd, exist_ok=True)
        open(os.path.join(dd, "alive"), "w").write("{} {} {}\n".format(os.getpid(), placing.process_start(os.getpid()), time.time()))
        wcode = "import sys; sys.path.insert(0, sys.argv[1]); import pump; pump.wait_events(sys.argv[2], 0.15)"
        pw = subprocess.Popen([sys.executable, "-c", wcode, os.path.join(H, "scripts"), r], stdout=subprocess.PIPE, text=True)
        time.sleep(2.4)
        st = pump.load_state(r)
        pump.append_event(r, st, "late1", "要返工", "超过quiet_s后的叫醒")
        wo, _ = pw.communicate(timeout=15)
        assert "叫醒：要返工：超过quiet_s后的叫醒" in wo, wo
    finally:
        os.environ.pop("FAC_WAKE_QUIET_S", None)
finally: shutil.rmtree(r, ignore_errors=True)
print("OK")
PY
)"
has "$wake_acc" OK; ok "叫醒账·A1-A6：118 条只留真要处理的；过期/看着像过期没过期；同句 50 次一行次数 50；没人读 3 小时不涨、回来按当时状态；死登记清、等额度/远程/刚起来不清；旧格式坏行轮转并发读重启不丢；交活不误过期、长驻超 quiet_s 不漏叫醒 $wake_acc" $?

# 新33 续/CI：验收已 VERIFIED、审查验收双 YES，随后 CI 失败写出“要返工”叫醒时，wakes.py 不得把它误判过期；
#         检查表里 CI 仍是真实失败态（FAIL/ENV/BLOCKED）且已合入 landed.tsv 以前照常保留，CI 变 PASS 或合入 landed.tsv 后再判过期。
#         虚构状态 STUCK 和虚构事件键 ci_status/checks 不再生效（F4）。
#         （负向核对：去掉 wakes.py 的 CI guard，第一条 unread 变空、红；guard 不分事件是否提 CI，对照那条 unread 变 1、红；
#          STUCK 若还当失败态，STUCK 那条变 1、红；ci_status/checks 元数据若还认，元数据那条变 1、红）
python3 - "$H" "$T" > "$T/wake_ci.out" 2>&1 <<'PY'
import json, os, shutil, sys, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, wakes

def mk(name, action, extra_event=None):
    r = os.path.join(T, "wakeci-" + name)
    shutil.rmtree(r, ignore_errors=True)
    os.makedirs(os.path.join(r, ".factory", "pump"), exist_ok=True)
    os.makedirs(os.path.join(r, ".factory", "queue"), exist_ok=True)
    os.makedirs(os.path.join(r, "_tmp", "factory"), exist_ok=True)
    q = os.path.join(r, ".factory", "queue", name); os.makedirs(q, exist_ok=True)
    open(os.path.join(q, "brief.md"), "w", encoding="utf-8").write("角色：作者\n资源：cpu=1 mem=1\n# x\n")
    open(os.path.join(r, "_tmp", "factory", "accepts.tsv"), "w", encoding="utf-8").write(
        "2026-12-18T00:00:00Z\tv\tfactory-%s\te\t0\tVERIFIED\t1\te\tfactory-%s\n" % (name, name))
    st = pump.load_state(r)
    st["verdicts"] = {name: {"审查": "YES", "验收": "YES"}}
    st["checks"] = {name: {"planned": 1, "steps": {"审查": {"status": "PASS"}, "验收": {"status": "PASS"},
                                                    "CI": {"job": name + "-ci", "status": "FAIL"}}}}
    pump.save_state(r, st)
    st = pump.load_state(r)
    ev = {"job": name, "reason": "要返工", "action": action}
    if extra_event:
        ev.update(extra_event)
    if extra_event is None:
        assert pump.append_event(r, st, name, "要返工", action) is True
    else:
        # 元数据式的叫醒：直接写一行（文本不提 CI，元数据点明 CI 状态）
        row = dict(ev, id=1, t=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                   state="done", thing=name, cat="decide", level="notify",
                   snap=wakes.snapshot(r, name), count=1, last=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
        open(os.path.join(r, ".factory", "pump", "events.jsonl"), "w", encoding="utf-8").write(json.dumps(row, ensure_ascii=False) + "\n")
    return r

def set_ci(r, name, status):
    p = os.path.join(r, ".factory", "pump", "state.json")
    d = json.load(open(p, encoding="utf-8"))
    d["checks"][name]["steps"]["CI"]["status"] = status
    json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False)

def nvalid(r):
    return len(wakes.unread_events(r))

# 1) 正路：CI 没过 + 双 YES + accepts VERIFIED -> 保留未读
r = mk("ciw", "ciw 要返工（审查 过；验收 过；CI 没过（CI 没过：测试红））。看返工草稿")
assert nvalid(r) == 1, nvalid(r)
# 2) 虚构的 STUCK 不在真实状态里 -> 不算失败态，照常过期
set_ci(r, "ciw", "STUCK")
assert nvalid(r) == 0, nvalid(r)
# 2b) pump 真实会落盘的 ENV / BLOCKED 仍算 CI 没过 -> 保留
for _st in ("ENV", "BLOCKED"):
    set_ci(r, "ciw", _st)
    assert nvalid(r) == 1, (_st, nvalid(r))
# 3) CI 重跑 PASS -> 正常判过期
set_ci(r, "ciw", "PASS")
assert nvalid(r) == 0, nvalid(r)
# 4) CI 仍 FAIL 但已合入 landed.tsv -> 正常判过期
set_ci(r, "ciw", "FAIL")
open(os.path.join(r, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8").write(
    "%s\t0.1\tciw\t-\t1\t0\n" % time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 10)))
assert nvalid(r) == 0, nvalid(r)
# 5) 文本同义 CI 红 / CI 卡住也保留
for nm, txt in (("ciwred", "ciwred 要返工（CI 红：测试挂了）"), ("ciwstuck", "ciwstuck 要返工（CI 卡住：排队取消）")):
    rr = mk(nm, txt)
    assert nvalid(rr) == 1, (nm, nvalid(rr))
# 6) 虚构事件键（ci_status / checks）不是当前泵写的事件，文本没提 CI 就不能当 CI 失败 -> 过期
rmeta = mk("ciwmeta", "ciwmeta 要返工（审查 过；验收 过）", {"ci_status": "FAIL"})
assert nvalid(rmeta) == 0, nvalid(rmeta)
rchk = mk("ciwchk", "ciwchk 要返工（审查 过；验收 过）", {"checks": {"ciwchk": {"steps": {"CI": {"status": "FAIL"}}}}})
assert nvalid(rchk) == 0, nvalid(rchk)
# 7) 对照：同样双 YES + CI FAIL，但叫醒文本不提 CI -> 仍按“那件活已经过了”判过期
rctl = mk("ciwctl", "ciwctl 要返工（审查 过；验收 过）")
assert nvalid(rctl) == 0, nvalid(rctl)
assert "ci_status" not in wakes.snapshot(rctl, "ciwctl"), wakes.snapshot(rctl, "ciwctl")
print("OK")
PY
wake_ci="$(cat "$T/wake_ci.out")"
has "$wake_ci" OK; ok "叫醒账·新33 CI：验收 VERIFIED 双 YES 后 CI FAIL/ENV/BLOCKED 的“要返工”不误过期、CI PASS 或合入 landed.tsv 后才过期；虚构 STUCK 与事件键 ci_status/checks 不再生效，非 CI 叫醒照旧过期 $wake_ci" $?

# 新35：任务书 ## 判据 里引用的自检节名必须是真实分片表里的节；作者活与返工活都拦，误写 --only ui（带引号/反引号/
#       中文不存在的节也算）退 2 并提示相近合法节名，真实中文节名（--only 文字）和 --only uimeasure 放行退 0。
#       --only 整段按单节名核对，不按逗号拆：--only forms,pstep / forms,ui 直接退 2 并提示拆成两条 --only 命令
#       （返工角色用第 3 参数真调 brief-check）。
#       （负向核对：brief-check 不扫节名，UI 那条退 0 红；只认作者不认返工，返工拦截那条退 0 红；
#        不认引号/反引号/中文参数，对应条退 0 红；按逗号拆节，组合条退 0 红）
mkdir -p "$T/n35"
cat > "$T/n35/ui.md" <<'E'
角色：作者
类型：主活
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only ui → 退出 0
E
cat > "$T/n35/ui-rework.md" <<'E'
角色：作者
类型：返工（第 2 轮）
工作树：_tmp/wt-x
资源：cpu=0.1 mem=0.1
# 返工
## 判据
- A1 [测试] bash scripts/selfcheck.sh --only ui → 退出 0
E
cat > "$T/n35/ui-rework-ok.md" <<'E'
角色：作者
类型：返工（第 2 轮）
工作树：_tmp/wt-x
资源：cpu=0.1 mem=0.1
# 返工
## 判据
- A1 [测试] ./fac selfcheck --only uimeasure → 退出 0
E
cat > "$T/n35/ui-dq.md" <<'E'
角色：作者
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only "ui" → 退出 0
E
cat > "$T/n35/ui-sq.md" <<'E'
角色：作者
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only 'ui' → 退出 0
E
cat > "$T/n35/ui-bt.md" <<'E'
角色：作者
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only `ui` → 退出 0
E
cat > "$T/n35/ui-cnbad.md" <<'E'
角色：作者
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only 完全不存在的节 → 退出 0
E
cat > "$T/n35/ui-cnok.md" <<'E'
角色：作者
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only 文字 → 退出 0
E
cat > "$T/n35/ok.md" <<'E'
角色：作者
类型：返工
资源：cpu=0.1 mem=0.1
# 返工
## 判据
- A1 [测试] ./fac selfcheck --only uimeasure → 退出 0
- A2 [测试] bash scripts/selfcheck.sh --only forms && ./fac selfcheck --only pstep → 退出 0
E
cat > "$T/n35/comma.md" <<'E'
角色：作者
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only forms,pstep → 退出 0
E
cat > "$T/n35/comma2.md" <<'E'
角色：作者
资源：cpu=0.1 mem=0.1
# 任务
## 判据
- A1 [测试] ./fac selfcheck --only forms,ui → 退出 0
E
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui.md" testjob 作者) > "$T/n35/ui.out" 2>&1; a=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui-rework.md" testjob 返工) > "$T/n35/rw.out" 2>&1; b=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui-rework-ok.md" testjob 返工) > "$T/n35/rwok.out" 2>&1; c=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ok.md" testjob 作者) > "$T/n35/ok.out" 2> "$T/n35/ok.err"; d=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/comma.md" testjob 作者) > "$T/n35/comma.out" 2>&1; e=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui-dq.md" testjob 返工) > "$T/n35/dq.out" 2>&1; f=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui-sq.md" testjob 返工) > "$T/n35/sq.out" 2>&1; g=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui-bt.md" testjob 返工) > "$T/n35/bt.out" 2>&1; h=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui-cnbad.md" testjob 返工) > "$T/n35/cnbad.out" 2>&1; i=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/ui-cnok.md" testjob 返工) > "$T/n35/cnok.out" 2>&1; j=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n35/comma2.md" testjob 作者) > "$T/n35/comma2.out" 2>&1; k=$?
[ "$a" = 2 ] && has "$(cat "$T/n35/ui.out")" 'uimeasure' && has "$(cat "$T/n35/ui.out")" '--only ui' \
  && [ "$b" = 2 ] && has "$(cat "$T/n35/rw.out")" 'uimeasure' \
  && [ "$c" = 0 ] && ! has "$(cat "$T/n35/rwok.out")" 'brief-check' \
  && [ "$d" = 0 ] && ! has "$(cat "$T/n35/ok.out")" 'brief-check' \
  && has "$(cat "$T/n35/ok.err")" 'brief-check 提醒：' && has "$(cat "$T/n35/ok.err")" '315 秒' \
  && [ "$e" = 2 ] && has "$(cat "$T/n35/comma.out")" '不能逗号拼多节' && has "$(cat "$T/n35/comma.out")" '--only forms && ./fac selfcheck --only pstep' \
  && [ "$f" = 2 ] && has "$(cat "$T/n35/dq.out")" 'uimeasure' \
  && [ "$g" = 2 ] && has "$(cat "$T/n35/sq.out")" 'uimeasure' \
  && [ "$h" = 2 ] && has "$(cat "$T/n35/bt.out")" 'uimeasure' \
  && [ "$i" = 2 ] && has "$(cat "$T/n35/cnbad.out")" '完全不存在的节' \
  && [ "$j" = 0 ] && ! has "$(cat "$T/n35/cnok.out")" 'brief-check' \
  && [ "$k" = 2 ] && has "$(cat "$T/n35/comma2.out")" '--only forms && ./fac selfcheck --only ui'
r=$?; [ $r = 0 ] || { echo "--n35 a=$a b=$b c=$c d=$d e=$e f=$f g=$g h=$h i=$i j=$j k=$k--"; cat "$T/n35/ui.out" "$T/n35/rw.out" "$T/n35/rwok.out" "$T/n35/ok.out" "$T/n35/ok.err" "$T/n35/comma.out" "$T/n35/dq.out" "$T/n35/sq.out" "$T/n35/bt.out" "$T/n35/cnbad.out" "$T/n35/cnok.out" "$T/n35/comma2.out" 2>/dev/null; }
ok "入队硬检查·新35：判据 --only 带引号/反引号/中文不存在节均退 2 并提示合法节名，--only uimeasure/文字 退 0；逗号拼多节按单节名退 2 并提示拆成两条命令；作者与返工任务书均覆盖" $r

# pse0b. 试跑僵尸锁：超过宽限期（FAC_ENGINE_TRIAL_GRACE_S，缺省 60s）后核 leases/ 与 running/（尊重 FAC_HOME）里
#        是否还有对应 (job, engine) 的活跃租约或存活进程；两者都无就自动清 trial 并返回 None，不盲锁整家 4 小时；
#        宽限内、活跃租约、存活进程都照旧算在试。上游故障文本匹配只忽略 Python traceback 的 File 引用行和紧随其后的
#        至多 1 行源码及可选 caret 行（self.send_error(502) 这种源码片段不算真实 HTTP 502），
#        traceback 之后带缩进包裹的真实 HTTP 502 上游错误仍要认出，真 502 照旧判上游故障。
#        （负向核对：trial_active 不看租约/进程，僵尸锁永不清，红；infer_fault 不剥 traceback 源码行，断管 traceback 判上游故障，红；
#          greedy 吞掉 File 后所有缩进行，包裹的真实 502 漏判，红）
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYEF'
import json, os, sys, time
H, T = sys.argv[1], sys.argv[2]
home = os.path.join(T, "efzombie"); root = os.path.join(T, "efzroot"); out = os.path.join(T, "efztb")
os.makedirs(os.path.join(home, "engine-faults"), exist_ok=True)
os.makedirs(root, exist_ok=True); os.makedirs(out, exist_ok=True)
os.environ["FAC_HOME"] = home
os.environ.pop("FAC_ENGINE_TRIAL_GRACE_S", None)
import enginefault, placing
now = time.time()
def set_trial(started, job="tj", engine="zcode"):
    p = os.path.join(home, "engine-faults", "zcode.json")
    with open(p, "w", encoding="utf-8") as f:
        json.dump({"family": "zcode", "failures": [], "strikes": 1, "until": 0, "kind": "上游故障",
                   "reason": "502", "trial": {"job": job, "engine": engine, "root": root, "started": started}}, f)
def lease(name, job, eng, pid=None, start=None, dead=False):
    d = os.path.join(home, "leases"); os.makedirs(d, exist_ok=True)
    if dead:
        row = {"job": job, "engine": eng, "pid": 999999, "proc_start": "1", "kind": "worker"}
    else:
        pid = pid or os.getpid()
        row = {"job": job, "engine": eng, "pid": pid, "proc_start": start or placing.process_start(pid), "kind": "worker"}
    with open(os.path.join(d, name), "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False) + "\n")
# 1. 宽限内：进程还没落盘也算在试
set_trial(now - 10)
assert enginefault.trial_active("zcode"), "宽限内应算在试"
# 2. 超过宽限期，无租约无进程：僵尸锁清掉并返回 None
set_trial(now - 120)
assert enginefault.trial_active("zcode") is None, "僵尸试跑锁应清掉"
assert enginefault.read_state("zcode").get("trial") is None, "trial 字段应自动清除"
assert enginefault.start_trial("zcode", "next", "zcode", root), "僵尸锁清掉后应能重新登记下一条试跑"
# 3. FAC_ENGINE_TRIAL_GRACE_S=0 时刚超过 1 秒就核
os.environ["FAC_ENGINE_TRIAL_GRACE_S"] = "0"
set_trial(now - 2)
assert enginefault.trial_active("zcode") is None, "宽限 0 时应立即核并清僵尸"
os.environ.pop("FAC_ENGINE_TRIAL_GRACE_S", None)
# 4. 对应 (job, engine) 的活跃租约：保留试用
set_trial(now - 120)
lease("efz-live-lease", "tj", "zcode")
assert enginefault.trial_active("zcode"), "活跃租约在应保留试用"
os.unlink(os.path.join(home, "leases", "efz-live-lease"))
# 5. 租约是别件活/别家引擎或死进程：不算，照样清
set_trial(now - 120)
lease("efz-other-job", "other", "zcode")
assert enginefault.trial_active("zcode") is None, "别的活的租约不算本件试用"
set_trial(now - 120)
lease("efz-other-eng", "tj", "devin")
assert enginefault.trial_active("zcode") is None, "别家引擎的租约不算本件试用"
for n in ("efz-other-job", "efz-other-eng"):
    try: os.unlink(os.path.join(home, "leases", n))
    except OSError: pass
set_trial(now - 120)
lease("efz-dead", "tj", "zcode", dead=True)
assert enginefault.trial_active("zcode") is None, "死进程的租约不算活跃"
try: os.unlink(os.path.join(home, "leases", "efz-dead"))
except OSError: pass
# 6. 对应 (job, engine) 的存活进程（配置 running/<pid>）：保留试用；文件里的进程已死则清
rd = os.path.join(home, "running"); os.makedirs(rd, exist_ok=True)
set_trial(now - 120)
open(os.path.join(rd, str(os.getpid())), "w").close()
assert enginefault.trial_active("zcode"), "存活的 running 进程应保留试用"
os.unlink(os.path.join(rd, str(os.getpid())))
set_trial(now - 120)
open(os.path.join(rd, "999999"), "w").close()
assert enginefault.trial_active("zcode") is None, "已死的 running 进程不算"
try: os.unlink(os.path.join(rd, "999999"))
except OSError: pass
# 7. traceback 源码行里的 502 不算上游故障；真 502 照旧
tb = ('Traceback (most recent call last):\n'
      '  File "/app/server.py", line 42, in send_error\n'
      '    self.send_error(502)\n'
      '    ^^^^^^^^^^^^^^^^^^^^\n'
      'BrokenPipeError: [Errno 32] Broken pipe\n')
open(os.path.join(out, "stderr.txt"), "w", encoding="utf-8").write(tb)
open(os.path.join(out, "rc"), "w").write("1\n")
got = enginefault.infer_fault(out, rc=1)
assert got is None, "traceback 源码里的 502 不能判上游故障：%r" % (got,)
# 7b. traceback 之后带缩进包裹的真实 HTTP 502 上游错误不能被一起剥掉
tb_wrapped = ('  Traceback (most recent call last):\n'
      '    File "/app/server.py", line 42, in send_error\n'
      '      self.send_error(502)\n'
      '      ^^^^^^^^^^^^^^^^^^^^\n'
      '    BrokenPipeError: [Errno 32] Broken pipe\n'
      '  upstream response:\n'
      '    HTTP 502 Bad Gateway from upstream\n')
open(os.path.join(out, "stderr.txt"), "w", encoding="utf-8").write(tb_wrapped)
got = enginefault.infer_fault(out, rc=1)
assert got and got.get("kind") == enginefault.UPSTREAM, "traceback 之后缩进包裹的真 502 应判上游故障：%r" % (got,)
# 7c. 无 caret 时 File 行后只剥 1 行源码，紧跟的缩进真 502 仍要认出
tb_no_caret = ('Traceback (most recent call last):\n'
      '  File "/app/server.py", line 42, in send_error\n'
      '    self.send_error(502)\n'
      '    HTTP 502 Bad Gateway from upstream\n')
open(os.path.join(out, "stderr.txt"), "w", encoding="utf-8").write(tb_no_caret)
got = enginefault.infer_fault(out, rc=1)
assert got and got.get("kind") == enginefault.UPSTREAM, "无 caret 时紧随源码行的缩进真 502 应判上游故障：%r" % (got,)
open(os.path.join(out, "stderr.txt"), "w", encoding="utf-8").write("HTTP 502 Bad Gateway from upstream\n")
got = enginefault.infer_fault(out, rc=1)
assert got and got.get("kind") == enginefault.UPSTREAM, "真 502 仍应判上游故障：%r" % (got,)
print("EFZOK")
PYEF
e=$?; has "$(cat "$T/efz.out" 2>/dev/null)" EFZOK >/dev/null 2>&1
# 上一行只是占位，真结果看 python 退出码（断言失败会非 0，且 stderr 已打出原因）
[ $e = 0 ]; r=$?; [ $r = 0 ] || { echo "--pse0b e=$e--"; }
ok "试跑僵尸锁：超宽限后无活跃租约/存活进程自动清 trial（宽限 0 可立验）；有对应租约或存活进程照旧在试；traceback 源码 502 不再误判上游故障，traceback 后带缩进包裹的真 502 仍判上游故障 $e" $r

# ps-new1. fac stop --drop：排队中的活直接安全清理队列目录，--json 返回 dropped/ok；在跑的活停进程、写 stopped_by_user 动作：drop
#          和同目录 dropped_by_user，不保留待重派队列目录；pump 收尾清掉 inflight/checks 且不回队。
#          常规 fac stop 不带 --drop 照旧停进程、写 stopped_by_user 并放回队列。
#          （负向核对：--drop 还回队、不写 dropped_by_user、finalize 不认 dropped_by_user、常规 stop 不回队，各条红）
cln
mkdir -p .factory/queue/pdropq; printf '角色：作者\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pdropq/brief.md
bash "$F" stop pdropq --drop --json > "$T/dropq.json" 2> "$T/dropq.err"; dq_rc=$?
python3 - "$T/dropq.json" <<'PYDQ'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True and d.get("dropped") is True, d
PYDQ
dq_json=$?
[ "$dq_rc" = 0 ] && [ "$dq_json" = 0 ] && [ ! -e .factory/queue/pdropq ]; dq=$?
cln
qjob pdrop1slow 作者 zcode 0.5 ""
runstep 1; dq_run=$?
waitfor '[ -f _tmp/factory/running/pdrop1slow-zcode ] && ls "$CF/leases"/*__pdrop1slow-zcode >/dev/null 2>&1' 60; dq_ready=$?
bash "$F" stop pdrop1slow --drop --reason '取消测试' --json > "$T/droprun.json" 2> "$T/droprun.err"; dr_rc=$?
python3 - "$T/droprun.json" <<'PYDR'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True and d.get("dropped") is True, d
PYDR
dr_json=$?
[ -f _tmp/factory/pdrop1slow/out-zcode/stopped_by_user ] && grep -q '动作：drop' _tmp/factory/pdrop1slow/out-zcode/stopped_by_user && [ -f _tmp/factory/pdrop1slow/out-zcode/dropped_by_user ] && [ ! -e .factory/queue/pdrop1slow ] && [ ! -e _tmp/factory/pdrop1slow/out-zcode/envfail ]; dr_mark=$?
gone; runstep 0
grep -q '已被用户 --drop 取消，不再回队' "$T/step.out" && [ ! -e .factory/queue/pdrop1slow ]; dr_noq=$?
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "pdrop1slow" not in d.get("inflight",{}) else 1)'; dr_inf=$?
killsteps; cln; rm -rf _tmp/wt-pdrop1slow _tmp/factory/pdrop1slow
qjob pnorm1slow 作者 zcode 0.5 ""
runstep 1; nm_run=$?
waitfor '[ -f _tmp/factory/running/pnorm1slow-zcode ] && ls "$CF/leases"/*__pnorm1slow-zcode >/dev/null 2>&1' 60; nm_ready=$?
bash "$F" stop pnorm1slow --reason '常规停止' --json > "$T/stopnorm.json" 2> "$T/stopnorm.err"; nm_rc=$?
[ -f _tmp/factory/pnorm1slow/out-zcode/stopped_by_user ] && ! grep -q '动作：drop' _tmp/factory/pnorm1slow/out-zcode/stopped_by_user && [ ! -e _tmp/factory/pnorm1slow/out-zcode/dropped_by_user ]; nm_mark=$?
gone; runstep 0
[ -f .factory/queue/pnorm1slow/brief.md ] && grep -q '被用户主动停活' "$T/step.out" && grep -q '任务书已放回队列' "$T/step.out"; nm_q=$?
killsteps; cln; rm -rf _tmp/wt-pnorm1slow _tmp/factory/pnorm1slow
[ "$dq$dq_rc$dq_json$dq_run$dq_ready$dr_rc$dr_json$dr_mark$dr_noq$dr_inf$nm_run$nm_ready$nm_rc$nm_mark$nm_q" = 000000000000000 ]; r=$?
[ $r = 0 ] || { echo "--ps-new1 dq=$dq/$dq_rc/$dq_json/$dq_run/$dq_ready dr=$dr_rc/$dr_json/$dr_mark/$dr_noq/$dr_inf nm=$nm_run/$nm_ready/$nm_rc/$nm_mark/$nm_q--"; cat "$T/dropq.json" "$T/dropq.err" "$T/droprun.json" "$T/droprun.err" "$T/stopnorm.json" "$T/stopnorm.err" "$T/step.out" 2>/dev/null | tail -40; }
ok "fac stop --drop：排队活清队列目录并返回 dropped/ok；在跑活停进程、写 动作：drop+dropped_by_user、不回队且 pump 清掉 inflight；常规 fac stop 照旧回队" $r

# ps-new2. 自动生成审验任务书继承作者 优先：（没写默认 8）；作者明确 需要：无界面 且改动非 UI 文件时，
#          验收/走查写 需要：无界面；涉及 UI 文件（site/ 等）照旧严格写 需要：界面验收。
#          （负向核对：不继承优先、默认不是 8、无界面作者生成界面验收、UI 文件被放成无界面，各条红）
cln
qjob ppri9 作者 zcode 0.5 $'优先：9\n需要：无界面'
runstep 1; pr_run=$?; waitfor '[ -f _tmp/factory/ppri9/out-zcode/rc ]' 60; pr_wait=$?; gone; runstep 0
[ -f .factory/queue/ppri9-审查/brief.md ] && grep -q '^优先：9$' .factory/queue/ppri9-审查/brief.md \
  && [ -f .factory/queue/ppri9-验收/brief.md ] && grep -q '^优先：9$' .factory/queue/ppri9-验收/brief.md \
  && grep -q '^需要：无界面$' .factory/queue/ppri9-验收/brief.md \
  && [ ! -e .factory/queue/ppri9-走查 ]; pr9=$?
cln
qjob ppri8 作者 zcode 0.5 ""
runstep 1; pr8_run=$?; waitfor '[ -f _tmp/factory/ppri8/out-zcode/rc ]' 60; pr8_wait=$?; gone; runstep 0
[ -f .factory/queue/ppri8-审查/brief.md ] && grep -q '^优先：8$' .factory/queue/ppri8-审查/brief.md \
  && [ -f .factory/queue/ppri8-验收/brief.md ] && grep -q '^优先：8$' .factory/queue/ppri8-验收/brief.md \
  && grep -q '^需要：无界面$' .factory/queue/ppri8-验收/brief.md; pr8=$?
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYPR'
import os, sys, tempfile, shutil
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
root = tempfile.mkdtemp(prefix="pr-", dir=T)
try:
    wt = os.path.join(root, "wt"); os.makedirs(wt)
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}
    brief = "角色：作者\n资源：cpu=1 mem=1\n优先：7\n需要：无界面\n# 任务\n## 判据\n- A1 [测试] true → 0\n"
    b = pump.gen_brief(root, "prx", "验收", brief, ["src/a.py"], wt, "", False, accept=acc)
    assert "优先：7" in b and "需要：无界面" in b, b[:300]
    b = pump.gen_brief(root, "prx", "走查", brief, ["src/a.py"], wt, "", False, accept=acc)
    assert "优先：7" in b and "需要：无界面" in b, b[:300]
    b = pump.gen_brief(root, "prx", "验收", brief, ["site/index.html"], wt, "", True, accept=acc)
    assert "需要：界面验收" in b, b[:300]
    b = pump.gen_brief(root, "prx", "走查", brief, ["site/index.html"], wt, "", True, accept=acc)
    assert "需要：界面验收" in b, b[:300]
    b = pump.gen_brief(root, "prx", "验收", "角色：作者\n资源：cpu=1 mem=1\n# 任务\n", ["src/a.py"], wt, "", False, accept=acc)
    assert "优先：8" in b and "需要：无界面" in b, b[:300]
    # FAC_FLOW=off：作者没写 优先：时不凭空写 优先：8；作者明确写了仍照常继承
    old_flow = os.environ.get("FAC_FLOW")
    try:
        os.environ["FAC_FLOW"] = "off"
        b = pump.gen_brief(root, "prx", "验收", "角色：作者\n资源：cpu=1 mem=1\n# 任务\n", ["src/a.py"], wt, "", False, accept=acc)
        assert "优先：" not in b, b[:300]
        b = pump.gen_brief(root, "prx", "验收", "角色：作者\n资源：cpu=1 mem=1\n优先：7\n# 任务\n", ["src/a.py"], wt, "", False, accept=acc)
        assert "优先：7" in b, b[:300]
        b = pump.gen_brief(root, "prx", "走查", "角色：作者\n资源：cpu=1 mem=1\n优先：8\n# 任务\n", ["src/a.py"], wt, "", False, accept=acc)
        assert "优先：8" in b, b[:300]
    finally:
        if old_flow is None:
            os.environ.pop("FAC_FLOW", None)
        else:
            os.environ["FAC_FLOW"] = old_flow
finally:
    shutil.rmtree(root, ignore_errors=True)
PYPR
pr_py=$?
killsteps; cln; rm -rf _tmp/wt-ppri9 _tmp/factory/ppri9* _tmp/wt-ppri8 _tmp/factory/ppri8*
[ "$pr_run$pr_wait$pr9$pr8_run$pr8_wait$pr8$pr_py" = 0000000 ]; r=$?
[ $r = 0 ] || { echo "--ps-new2 run=$pr_run/$pr_wait pr9=$pr9 run8=$pr8_run/$pr8_wait pr8=$pr8 py=$pr_py--"; cat "$T/step.out" 2>/dev/null; head -20 .factory/queue/ppri9-审查/brief.md .factory/queue/ppri9-验收/brief.md .factory/queue/ppri8-审查/brief.md .factory/queue/ppri8-验收/brief.md 2>/dev/null; }
ok "审验任务书继承 优先：（默认 8）；作者 需要：无界面 且非 UI 改动自动写 需要：无界面；UI 文件（site/ 等）照旧严格 需要：界面验收" $r

# ps-new3. free-failed 按引擎隔离：只跳过列表里记录过的失败免费引擎，同活另一家健康免费引擎照常选中；
#          所有可用免费引擎都在 free-failed（或只有一家免费且已失败）才切去订阅引擎；无关旧名字不连坐健康免费。
#          （负向核对：free-failed 非空就整体切订阅，第一条/无关名字条红；只看列表不看可用性，第二条红）
mkdir -p _tmp/factory/pffiso
for e in pfz1 pfz2; do printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$EN/$e"; chmod +x "$EN/$e"; done
printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$EN/psz3"; chmod +x "$EN/psz3"
python3 - "$H" "$PWD" <<'PYFF'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import pump, quota
root = sys.argv[2]
fp = os.path.join(root, "_tmp", "factory", "pffiso", "free-failed")
def pick(engs, content):
    open(fp, "w", encoding="utf-8").write(content)
    os.environ["FAC_ENGINES"] = engs
    a = quota.select_engine(root, "作者", job_thing="pffiso").get("engine")
    b = pump.choose_engine(root, "pffiso", {"role": "作者"}, {})
    return a, b
assert pick("pfz1 pfz2 psz3", "pfz1\n") == ("pfz2", "pfz2"), "一家失败时健康免费应照常选中"
assert pick("pfz1 pfz2 psz3", "pfz1\npfz2\n") == ("psz3", "psz3"), "全部免费都失败才切订阅"
assert pick("pfz1 psz3", "pfz1\n") == ("psz3", "psz3"), "单免费失败照旧升级订阅"
assert pick("pfz1 psz3", "oldfree\n") == ("pfz1", "pfz1"), "无关旧名字不应连坐健康免费"
PYFF
ff_iso=$?
rm -f "$EN/pfz1" "$EN/pfz2" "$EN/psz3"; rm -rf _tmp/factory/pffiso
[ "$ff_iso" = 0 ]; r=$?
[ $r = 0 ] || { echo "--ps-new3 ff_iso=$ff_iso--"; }
ok "free-failed 按引擎隔离：只跳过记录过的失败免费引擎，同活健康免费照常选；全部失败或单免费失败才升级订阅，无关旧名字不连坐" $r

# ps-new4. dropped_by_user 按本轮作用域隔离：旧轮残留 out-zcode/dropped_by_user 不清掉新轮同名活 rc=0 收尾，
#          旧标记不误杀新轮（dropped_by_user 返回 False，检查步骤照排）；本轮 --drop 标记仍返回 True。
#          （负向核对：派新轮不清旧标记或 dropped_by_user 扫所有 out-*，旧轮条红；本轮标记不认，正向条红）
cln; rm -rf _tmp/factory/pdropold .factory/queue/pdropold*
mkdir -p _tmp/factory/pdropold/out-zcode
printf 'round：r0-old\nepoch：100\n状态：dropped_by_user（旧轮残留）\n动作：drop\n' > _tmp/factory/pdropold/out-zcode/dropped_by_user
printf 'r0-old\n' > _tmp/factory/pdropold/out-zcode/round
touch_rel -60 _tmp/factory/pdropold/out-zcode/dropped_by_user _tmp/factory/pdropold/out-zcode/round
qjob pdropold 作者 zcode 0.5 ""
runstep 1; do_run=$?
waitfor '[ -f _tmp/factory/pdropold/out-zcode/rc ]' 60; do_wait=$?; gone; runstep 0; do_fin=$?
[ ! -e _tmp/factory/pdropold/out-zcode/dropped_by_user ] && [ -f .factory/queue/pdropold-审查/brief.md ] && [ -f .factory/queue/pdropold-验收/brief.md ] && ! grep -q '已被用户 --drop 取消' "$T/step.out"; do_flow=$?
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYDO'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import pump
out = os.path.join(sys.argv[2], "dropold-root", "out-zcode")
os.makedirs(out, exist_ok=True)
open(os.path.join(out, "round"), "w", encoding="utf-8").write("r2-new\n")
open(os.path.join(out, "dropped_by_user"), "w", encoding="utf-8").write("round：r1-old\nepoch：100\n动作：drop\n")
os.utime(os.path.join(out, "dropped_by_user"), (100, 100))
assert pump.dropped_by_user(sys.argv[2], "pold", {"out": out, "rc": 0}, {"engine": "zcode", "round": "r2-new", "started": time.time()}, 0) is False, "旧轮 dropped_by_user 不得算本轮"
now = int(time.time())
open(os.path.join(out, "dropped_by_user"), "w", encoding="utf-8").write("round：r2-new\nepoch：%d\n动作：drop\n" % now)
assert pump.dropped_by_user(sys.argv[2], "pold", {"out": out, "rc": 0}, {"engine": "zcode", "round": "r2-new", "started": time.time() - 5}, 0) is True, "本轮 dropped_by_user 应返回 True"
os.unlink(os.path.join(out, "dropped_by_user"))
open(os.path.join(out, "stopped_by_user"), "w", encoding="utf-8").write("round：r2-new\nepoch：%d\n动作：drop\n" % now)
assert pump.dropped_by_user(sys.argv[2], "pold", {"out": out, "rc": 0}, {"engine": "zcode", "round": "r2-new", "started": time.time() - 5}, 0) is True, "本轮 动作：drop 应返回 True"
open(os.path.join(out, "stopped_by_user"), "w", encoding="utf-8").write("round：r1-old\nepoch：100\n动作：drop\n")
os.utime(os.path.join(out, "stopped_by_user"), (100, 100))
assert pump.dropped_by_user(sys.argv[2], "pold", {"out": out, "rc": 0}, {"engine": "zcode", "round": "r2-new", "started": time.time()}, 0) is False, "旧轮 动作：drop 不得算本轮"
PYDO
do_py=$?
killsteps; cln; rm -rf _tmp/wt-pdropold _tmp/factory/pdropold*
[ "$do_run$do_wait$do_fin$do_flow$do_py" = 00000 ]; r=$?
[ $r = 0 ] || { echo "--ps-new4 run=$do_run/$do_wait fin=$do_fin flow=$do_flow py=$do_py--"; cat "$T/step.out" 2>/dev/null | tail -30; ls .factory/queue 2>/dev/null; }
ok "dropped_by_user 按本轮隔离：旧轮残留 out-zcode/dropped_by_user 不误杀新轮同名活 rc=0 收尾并照排检查；本轮 drop 标记仍返回 True" $r

# ps-new5. fac stop --drop 排队活队列目录清理失败（软链接/删不掉）必须非 0 退出、JSON ok=false，
#          文本明确报清理队列目录失败原因，不能报“也没有排队，无需取消”或退 0。
#          （负向核对：落到统一提示 ok=true/退 0，或文本不说失败原因，各条红）
cln; mkdir -p .factory/queue "$T/qtarget"
ln -s "$T/qtarget" .factory/queue/pdropsym
bash "$F" stop pdropsym --drop --json > "$T/dropsym.json" 2> "$T/dropsym.err"; ds_rc=$?
python3 - "$T/dropsym.json" <<'PYDS'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is False and d.get("dropped") is False, d
assert d.get("warnings"), d
assert "清理队列目录失败" in (d.get("message") or "") or any("清理队列目录失败" in w for w in d.get("warnings") or []), d
PYDS
ds_json=$?
bash "$F" stop pdropsym --drop > "$T/dropsym.txt" 2>&1; ds_txt_rc=$?
grep -q '清理队列目录失败' "$T/dropsym.txt" && ! grep -q '也没有排队，无需取消' "$T/dropsym.txt"; ds_txt=$?
[ -L .factory/queue/pdropsym ]; ds_keep=$?
[ "$ds_rc" != 0 ] && [ "$ds_txt_rc" != 0 ] && [ "$ds_json" = 0 ] && [ "$ds_txt" = 0 ] && [ "$ds_keep" = 0 ]; r=$?
[ $r = 0 ] || { echo "--ps-new5 rc=$ds_rc txt_rc=$ds_txt_rc json=$ds_json txt=$ds_txt keep=$ds_keep--"; cat "$T/dropsym.json" "$T/dropsym.err" "$T/dropsym.txt" 2>/dev/null; }
cln
ok "fac stop --drop：队列目录清理失败（软链接）时非 0 退出、JSON ok=false，文本明确报清理失败原因，不再报无需取消" $r

# ps-new6. ui_files_changed 与 scripts/fac uigate_changed 口径 1:1：site/AGENTS.md 判非 UI（自动带 需要：无界面），
#          site/js/app.js 与 site/index.html 判 UI（不写 需要：无界面）。
#          （负向核对：任意 site/ 都算 UI 时 site/AGENTS.md 条红；site/js 或 html 不算 UI 时另两条红）
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYUI'
import os, sys, tempfile, shutil
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
assert pump.ui_files_changed(["site/AGENTS.md"]) is False, "site/AGENTS.md 不是界面改动"
assert pump.ui_files_changed(["site/README.md"]) is False, "site/README.md 不是界面改动"
assert pump.ui_files_changed(["site/js/app.js"]) is True, "site/js/app.js 是界面改动"
assert pump.ui_files_changed(["site/index.html"]) is True, "site/index.html 是界面改动"
assert pump.ui_files_changed(["web/src/ui/x.ts"]) is True
assert pump.ui_files_changed(["web/src/tests/x.ts"]) is False
assert pump.ui_files_changed(["web/src/lib/x.js"]) is False
assert pump.ui_files_changed(["src/board_ui.py"]) is True
root = tempfile.mkdtemp(prefix="ui-", dir=T)
try:
    wt = os.path.join(root, "wt"); os.makedirs(wt)
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}
    brief = "角色：作者\n资源：cpu=1 mem=1\n需要：无界面\n# 任务\n## 判据\n- A1 [测试] true → 0\n"
    for step in ("验收", "走查"):
        b = pump.gen_brief(root, "puix", step, brief, ["site/AGENTS.md"], wt, "", False, accept=acc)
        assert "需要：无界面" in b and "需要：界面验收" not in b, (step, b[:300])
    for f in ("site/js/app.js", "site/index.html"):
        for step in ("验收", "走查"):
            b = pump.gen_brief(root, "puix", step, brief, [f], wt, "", False, accept=acc)
            assert "需要：界面验收" in b and "需要：无界面" not in b, (f, step, b[:300])
finally:
    shutil.rmtree(root, ignore_errors=True)
PYUI
ui_rules=$?
[ "$ui_rules" = 0 ]; r=$?
[ $r = 0 ] || { echo "--ps-new6 ui_rules=$ui_rules--"; }
ok "ui_files_changed 与 fac uigate_changed 同口径：site/AGENTS.md 非 UI 自动 需要：无界面；site/js/app.js、site/index.html 判 UI 不写 需要：无界面" $r

# ps-new7. 旧轮带 动作：drop 且同 round 的 stopped_by_user（时间戳早于本轮 started）：
#          重派同名活遇早闸非 0 退出（未刷新 round）时 dropped_by_user() 必须返回 False、
#          不得静默删除队列，照常发阻塞/挂起事件；本轮真实 --drop 仍返回 True 且不回队。
#          （负向核对：不清理带 动作：drop 的 stopped_by_user、round 匹配时不核 epoch/mtime、误杀新轮删队列，各条红）
cln; rm -rf _tmp/factory/pdropgate .factory/queue/pdropgate* _tmp/wt-pdropgate
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYDG'
import os, sys, time, tempfile, shutil
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import pump
root = tempfile.mkdtemp(prefix="dropgate-", dir=sys.argv[2])
try:
    fd = os.path.join(root, "_tmp", "factory", "pg")
    out = os.path.join(fd, "out-zcode")
    out2 = os.path.join(fd, "out-devin")
    os.makedirs(out); os.makedirs(out2)
    old_round, old_epoch = "r0-old", 100
    old_s = "round：%s\nepoch：%d\n动作：drop\n" % (old_round, old_epoch)
    for d in (fd, out):
        for n in ("dropped_by_user", "stopped_by_user"):
            p = os.path.join(d, n)
            open(p, "w", encoding="utf-8").write(old_s)
            os.utime(p, (old_epoch, old_epoch))
    assert pump.dropped_by_user(root, "pg", {"out": out, "rc": 0},
                                {"engine": "zcode", "round": old_round, "started": time.time()}, 0) is False, \
        "同 round 但早于本轮 started 的旧 动作：drop 不得算本轮"
    os.unlink(os.path.join(out, "stopped_by_user"))
    assert pump.dropped_by_user(root, "pg", {"out": out, "rc": 0},
                                {"engine": "zcode", "round": old_round, "started": time.time()}, 0) is False, \
        "同 round 但早于本轮 started 的旧 dropped_by_user 不得算本轮"
    now = int(time.time())
    open(os.path.join(out, "dropped_by_user"), "w", encoding="utf-8").write(
        "round：r2-new\nepoch：%d\n动作：drop\n" % now)
    open(os.path.join(out, "stopped_by_user"), "w", encoding="utf-8").write(
        "round：r2-new\nepoch：%d\n动作：drop\n" % now)
    assert pump.dropped_by_user(root, "pg", {"out": out, "rc": 0},
                                {"engine": "zcode", "round": "r2-new", "started": time.time() - 5}, 0) is True, \
        "本轮真实 --drop 应返回 True"
    normal = os.path.join(out2, "stopped_by_user")
    open(normal, "w", encoding="utf-8").write("round：r2-new\n状态：stopped_by_user（主动停止）\n")
    n = pump.clear_dropped_markers(root, "pg")
    assert n == 4, n
    for d in (fd, out):
        for nm in ("dropped_by_user", "stopped_by_user"):
            assert not os.path.exists(os.path.join(d, nm)), (d, nm)
    assert os.path.isfile(normal), "常规 stopped_by_user（无 动作：drop）不应被清掉"
finally:
    shutil.rmtree(root, ignore_errors=True)
PYDG
dg_py=$?
mkdir -p _tmp/factory/pdropgate/out-zcode
printf 'r0-old\n' > _tmp/factory/pdropgate/out-zcode/round
printf 'r0-old\n' > _tmp/factory/pdropgate/round
printf 'round：r0-old\nepoch：100\n状态：stopped_by_user（用户主动停止）\n动作：drop\n' > _tmp/factory/pdropgate/out-zcode/stopped_by_user
touch_rel -60 _tmp/factory/pdropgate/out-zcode/stopped_by_user _tmp/factory/pdropgate/out-zcode/round _tmp/factory/pdropgate/round
echo x > .factory/pb.tmp
qjob pdropgate 作者 zcode 0.5 ""
runstep; dg_run=$?
waitfor '[ -s .factory/pump/pdropgate.fac-rc ]' 60; dg_wait=$?
runstep 0; dg_fin=$?
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "pdropgate" in (d.get("suspended") or {}) and "pdropgate" not in (d.get("inflight") or {}) else 1)'; dg_state=$?
[ -f .factory/queue/pdropgate/brief.md ] && [ ! -e _tmp/factory/pdropgate/out-zcode/stopped_by_user ] && ! grep -q '已被用户 --drop 取消' "$T/step.out" && grep -q '"job": "pdropgate"' .factory/pump/events.jsonl && grep -q '主检出的 .factory' .factory/pump/events.jsonl; dg_flow=$?
rm -f .factory/pb.tmp
killsteps; cln; rm -rf _tmp/wt-pdropgate _tmp/factory/pdropgate*
[ "$dg_py$dg_run$dg_wait$dg_fin$dg_state$dg_flow" = 000000 ]; r=$?
[ $r = 0 ] || { echo "--ps-new7 py=$dg_py run=$dg_run wait=$dg_wait fin=$dg_fin state=$dg_state flow=$dg_flow--"; cat "$T/step.out" 2>/dev/null | tail -30; cat .factory/pump/events.jsonl 2>/dev/null | tail -10; python3 -c 'import json; print(json.load(open(".factory/pump/state.json")))' 2>/dev/null; }
ok "旧轮带 动作：drop 且同 round 的 stopped_by_user（早于本轮 started）不误杀新轮：旧标记清掉、早闸失败仍返回 False、队列不删并发挂起事件；本轮真实 --drop 仍返回 True 不回队" $r

# ps-new8. 排队检查活 fac stop --drop：删队列同时写 _tmp/factory/<job>/dropped_by_user（时间戳+动作：drop），
#          并同步收口 .factory/pump/state.json 里指向它的 checks 步/挂起/等待项；随后泵一步不卡死、不重排。
#          泵兜底：status=="" 的检查步，job 不在队列/不在 inflight 且 dropped_by_user 存在时也直接收口；
#          没有标记的待跑步不误清。
#          （负向核对：stop 不同步清 checks 或不写标记，A 条红；泵不兜底清，B 条红；兜底不看标记误清 keepchk，C 条红）
cln; rm -rf _tmp/factory/pdropchk* .factory/queue/pdropchk*
mkdir -p .factory/queue/pdropchk-审查
printf '角色：审查\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pdropchk-审查/brief.md
python3 - "$PWD" <<'PYDC'
import json, os, sys
root = sys.argv[1]
os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
st = {
    "suspended": {"pdropchk-审查": {"reason": "x", "hash": "1"}},
    "waiting": {"pdropchk-审查": "等依赖", "pdropchk-验收": "排队"},
    "checks": {"pdropchk": {"author_job": "pdropchk", "steps": {
        "审查": {"job": "pdropchk-审查", "status": "", "tries": 0},
        "验收": {"job": "pdropchk-验收", "status": "PASS", "tries": 0},
    }}},
}
json.dump(st, open(os.path.join(root, ".factory", "pump", "state.json"), "w", encoding="utf-8"), ensure_ascii=False)
PYDC
bash "$F" stop pdropchk-审查 --drop --json > "$T/dropchk.json" 2> "$T/dropchk.err"; dk_rc=$?
python3 - "$T/dropchk.json" "$PWD" <<'PYDC2'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True and d.get("dropped") is True, d
root = sys.argv[2]
assert not os.path.exists(os.path.join(root, ".factory", "queue", "pdropchk-审查")), "队列目录应删除"
st = json.load(open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8"))
steps = ((st.get("checks") or {}).get("pdropchk") or {}).get("steps") or {}
assert not any(isinstance(x, dict) and x.get("job") == "pdropchk-审查" for x in steps.values()), steps
assert not any(isinstance(x, dict) and x.get("status", "") == "" and x.get("job") == "pdropchk-审查" for x in steps.values()), steps
assert "pdropchk-审查" not in (st.get("suspended") or {}), st.get("suspended")
assert "pdropchk-审查" not in (st.get("waiting") or {}), st.get("waiting")
marker = os.path.join(root, "_tmp", "factory", "pdropchk-审查", "dropped_by_user")
assert os.path.isfile(marker), "应写 _tmp/factory/<job>/dropped_by_user"
text = open(marker, encoding="utf-8").read()
assert "动作：drop" in text and "epoch：" in text and "时间：" in text, text
PYDC2
dk_py=$?
runstep 1; dk_step=$?
! grep -q '^派：pdropchk-审查' "$T/step.out"; dk_re=$?
[ ! -e .factory/queue/pdropchk-审查 ]; dk_noq=$?
# 泵兜底：只有 state 里的悬空步 + dropped_by_user 标记，没有队列目录/在跑登记；泵一步应直接收口。
cln; rm -rf _tmp/factory/pdropchk2*
python3 - "$PWD" <<'PYDC3'
import json, os, sys
root = sys.argv[1]
os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root, "_tmp", "factory", "pdropchk2-审查"), exist_ok=True)
open(os.path.join(root, "_tmp", "factory", "pdropchk2-审查", "dropped_by_user"), "w", encoding="utf-8").write("时间：2026-01-01T00:00:00Z\nepoch：1\n动作：drop\n")
st = {"checks": {"pdropchk2": {"author_job": "pdropchk2", "steps": {
    "审查": {"job": "pdropchk2-审查", "status": "", "tries": 0},
    "验收": {"job": "pdropchk2-验收", "status": "PASS", "tries": 0},
}}, "keepchk": {"author_job": "keepchk", "steps": {
    "审查": {"job": "keepchk-审查", "status": "", "tries": 0},
}}}}
json.dump(st, open(os.path.join(root, ".factory", "pump", "state.json"), "w", encoding="utf-8"), ensure_ascii=False)
PYDC3
runstep 1; dk2_step=$?
python3 - "$PWD" <<'PYDC4'
import json, os, sys
root = sys.argv[1]
st = json.load(open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8"))
steps = ((st.get("checks") or {}).get("pdropchk2") or {}).get("steps") or {}
assert not any(isinstance(x, dict) and x.get("job") == "pdropchk2-审查" for x in steps.values()), steps
keep = ((st.get("checks") or {}).get("keepchk") or {}).get("steps") or {}
assert (keep.get("审查") or {}).get("status", "") == "" and (keep.get("审查") or {}).get("job") == "keepchk-审查", keep
assert not os.path.exists(os.path.join(root, ".factory", "queue", "pdropchk2-审查")), "不应重排已 drop 的检查活"
PYDC4
dk2_py=$?
[ "$dk_rc" = 0 ] && [ "$dk_py" = 0 ] && [ "$dk_step" = 0 ] && [ "$dk_re" = 0 ] && [ "$dk_noq" = 0 ] && [ "$dk2_step" = 0 ] && [ "$dk2_py" = 0 ]; r=$?
[ $r = 0 ] || { echo "--ps-new8 rc=$dk_rc py=$dk_py step=$dk_step re=$dk_re noq=$dk_noq step2=$dk2_step py2=$dk2_py--"; cat "$T/dropchk.json" "$T/dropchk.err" "$T/step.out" 2>/dev/null | tail -40; python3 -c 'import json; print(json.load(open(".factory/pump/state.json")))' 2>/dev/null; }
cln; rm -rf _tmp/factory/pdropchk* _tmp/factory/pdropchk2* _tmp/wt-pdropchk*
ok "排队检查活 fac stop --drop：删队列并写 dropped_by_user 标记、同步收口 checks 待跑步/挂起/等待项，泵一步不重排；泵对带标记的悬空检查步兜底收口且不误清无标记步" $r


# ps-new9. 同整数秒内 --drop 时间戳精度：stop_job 写高精度浮点 epoch；pump 对浮点 epoch 按浮点比，
#          对旧式整秒 epoch 同整数秒回退看高精度 mtime，不能把同一秒内后发生的真实 --drop 误判成旧轮；
#          早于 started 的旧轮标记（含同整数秒早 0.2 秒）仍判 False，不误杀新轮。
#          （负向核对：stop 写整秒 epoch 或 pump 直接拿整秒 epoch 与浮点 started 比，同秒正条红；同秒旧轮不核 mtime/epoch，负条红）
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYDSEC'
import os, sys, tempfile, shutil
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import pump
root = tempfile.mkdtemp(prefix="dropsec-", dir=sys.argv[2])
try:
    fd = os.path.join(root, "_tmp", "factory", "ps")
    out = os.path.join(fd, "out-zcode")
    os.makedirs(out)
    started = 1797880000.45
    info = {"engine": "zcode", "round": "r1", "started": started}
    outcome = {"out": out, "rc": 0}

    def write_both(text, mtime):
        for name in ("dropped_by_user", "stopped_by_user"):
            p = os.path.join(out, name)
            with open(p, "w", encoding="utf-8") as f:
                f.write(text)
            os.utime(p, (mtime, mtime))

    # 正向：新式高精度浮点 epoch >= started
    write_both("round：r1\nepoch：1797880000.720000\n动作：drop\n", 1797880000.72)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is True, "浮点 epoch 同秒应算本轮"
    # 正向：旧式整秒 epoch 恰同整数秒，回退高精度 mtime >= started
    write_both("round：r1\nepoch：1797880000\n动作：drop\n", 1797880000.65)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is True, "整秒同秒且 mtime 晚于 started 应算本轮"
    # 正向：无 epoch 按 mtime
    write_both("round：r1\n动作：drop\n", 1797880000.50)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is True, "无 epoch 按 mtime 应算本轮"
    # 正向：旧式整秒 epoch 晚于 started 所在整数秒，即使 mtime 旧也算本轮
    write_both("round：r1\nepoch：1797880001\n动作：drop\n", 1797880000.10)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is True, "整秒 epoch 晚一轮应算本轮"
    # 负向：上一轮同整数秒但早 0.2 秒（epoch/mtime 都 < started）
    write_both("round：r1\nepoch：1797880000.250000\n动作：drop\n", 1797880000.25)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is False, "同秒早于 started 的浮点标记不得算本轮"
    # 负向：旧式整秒同整数秒但 mtime 早于 started
    write_both("round：r1\nepoch：1797880000\n动作：drop\n", 1797880000.25)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is False, "整秒同秒且 mtime 早于 started 不得算本轮"
    # 负向：旧式整秒 epoch 早于 started 整数秒，即使 mtime 很新也 False
    write_both("round：r1\nepoch：1797879999\n动作：drop\n", 1797880001.0)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is False, "整秒 epoch 早一轮不得算本轮"
    # 负向：浮点 epoch 略早于 started，即使 mtime 很新也 False
    write_both("round：r1\nepoch：1797880000.440000\n动作：drop\n", 1797880000.72)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is False, "浮点 epoch 早于 started 不得算本轮"
    # 负向：round 不匹配
    write_both("round：r0-old\nepoch：1797880000.720000\n动作：drop\n", 1797880000.72)
    assert pump.dropped_by_user(root, "ps", outcome, info, 0) is False, "旧 round 不得算本轮"
    assert pump._marker_round_epoch("epoch：1797880000.450000\n") == ("", 1797880000.45), "应解析浮点 epoch"
finally:
    shutil.rmtree(root, ignore_errors=True)
PYDSEC
ds_py=$?

# 真实流程：正常起跑慢活并跑一次真实 fac stop --drop，断言标记在、stop 写的高精度浮点 epoch >= started；
# 再用这个真实 epoch 构造严格同整数秒且 <= epoch 的确定性 started 写回 state，在同一真实标记上断言
# dropped_by_user() True，随后真实 pump 收尾：日志写已取消、队列无残留、inflight 清空。
# （不依赖真实挂钟跑进 <1 秒的重试；慢机 fac stop 耗时数秒也 100% 稳定。）
ds_real=0; ds_run=0; ds_ready=0; ds_stop=0; ds_chk=0
cln; rm -rf _tmp/factory/pdropsecslow* .factory/queue/pdropsecslow*
qjob pdropsecslow 作者 zcode 0.5 ""
runstep 1; ds_run=$?
waitfor '[ -f _tmp/factory/running/pdropsecslow-zcode ] && ls "$CF/leases"/*__pdropsecslow-zcode >/dev/null 2>&1' 60; ds_ready=$?
bash "$F" stop pdropsecslow --drop --reason '同秒取消' --json > "$T/dropsec.json" 2> "$T/dropsec.err"; ds_stop=$?
PYTHONPATH="$H/scripts" python3 - "$H" "$PWD" <<'PYDSR'
import json, math, os, re, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import pump
root = sys.argv[2]
job = "pdropsecslow"
p = os.path.join(root, ".factory", "pump", "state.json")
st = json.load(open(p, encoding="utf-8"))
info = (st.get("inflight") or {}).get(job)
assert info, "应有在跑登记"
out = os.path.join(root, "_tmp", "factory", job, "out-zcode")
marker = os.path.join(out, "dropped_by_user")
assert os.path.isfile(marker), "stop --drop 应写 dropped_by_user 标记"
text = open(marker, encoding="utf-8").read()
m = re.search(r"(?m)^\s*epoch\s*[:：]\s*(\S+)", text)
assert m, text
raw = m.group(1)
assert "." in raw, "stop 写入的 epoch 应为高精度浮点秒，实际：%r" % raw
started = float(info.get("started") or 0)
epoch_f = float(raw)
assert epoch_f >= started, "stop --drop 写入的 epoch 应不早于 started：started=%r epoch=%r" % (started, raw)
# 确定性构造同一整数秒内且不长于 epoch_f 的 started（不受 fac stop 耗时跨秒影响）
frac = epoch_f - math.floor(epoch_f)
if frac >= 0.001:
    same_sec_started = math.floor(epoch_f) + frac / 2.0
else:
    same_sec_started = epoch_f
assert int(same_sec_started) == int(epoch_f), "same_sec_started 应与 epoch 同整数秒"
assert same_sec_started <= epoch_f, "same_sec_started 不应晚于 epoch"
info["started"] = same_sec_started
tmp = p + ".tmp.dropsec"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(st, f, ensure_ascii=False)
os.replace(tmp, p)
outcome = pump.read_outcome(root, job, same_sec_started, info.get("round", ""))
assert pump.dropped_by_user(root, job, outcome, info, 0) is True, "同一真实标记在确定性同秒 started 下应认本轮"
PYDSR
ds_chk=$?
ds_fin=1; ds_noq=1; ds_state=1
if [ "$ds_run$ds_ready$ds_stop$ds_chk" = "0000" ]; then
  gone; runstep 0; ds_fin=$?
  grep -q '已被用户 --drop 取消，不再回队' "$T/step.out"; ds_noq=$?
  [ ! -e .factory/queue/pdropsecslow ] && python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json")); sys.exit(0 if "pdropsecslow" not in d.get("inflight",{}) else 1)'; ds_state=$?
  [ "$ds_fin$ds_noq$ds_state" = "000" ] && ds_real=1
fi
killsteps; cln; rm -rf _tmp/factory/pdropsecslow* .factory/queue/pdropsecslow* _tmp/wt-pdropsecslow
[ "$ds_py$ds_real" = "01" ]; r=$?
[ $r = 0 ] || { echo "--ps-new9 py=$ds_py real=$ds_real run=$ds_run ready=$ds_ready stop=$ds_stop chk=$ds_chk fin=$ds_fin noq=$ds_noq state=$ds_state--"; cat "$T/dropsec.json" "$T/dropsec.err" "$T/step.out" 2>/dev/null | tail -40; }
ok "同整数秒内 --drop 时间戳精度：stop 写高精度浮点 epoch，pump 同秒整秒标记回退 mtime 判本轮、旧轮早于 started 仍 False；真实 fac stop --drop 标记按确定性同秒 started 认本轮且 finalize 不回队" $r

# ps-new10. #162 泵侧无界面透传 + generated/conn 目录排除：src/generated/a.ts、src/conn/b.ts 不判界面改动（和 fac uigate_changed 同口径）；
#           作者任务书写 需要：无界面 时 plan_checks 把 ui 置 False、跳过 走查，自动生成的 -验收 写 需要：无界面（碰了 generated/conn 或说不准的 .ts 都不误判）；
#           作者没写 需要：无界面 且改了 .tsx/.css/ui/ 时照旧 走查 + 需要：界面验收；写了 无界面 但改了真界面文件的照旧严格。
#           （负向核对：pump 不排除 generated/conn 时头几条红；plan_checks 不按作者声明置 ui=False 时走查没跳过、验收写成界面验收，红；
#            无界面一律透传（真界面文件也写 无界面）时后几条红）
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYN10'
import os, shutil, subprocess, sys
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
GIT = ["git", "-c", "user.name=t", "-c", "user.email=t@t"]
def sh(*a, **k):
    subprocess.check_call(a, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, **k)
def write(d, rel, text):
    p = os.path.join(d, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        f.write(text)
for f in ("src/generated/a.ts", "src/conn/b.ts", "web/src/generated/x.js", "app/src/Conn/y.ts"):
    assert pump.ui_files_changed([f]) is False, f + " 不该判界面改动"
for f in ("src/ui/a.tsx", "src/app.css", "src/ui/a.ts", "src/app.ts", "src/conn/a.tsx"):
    assert pump.ui_files_changed([f]) is True, f + " 该判界面改动"
base = os.path.join(T, "pn10")
shutil.rmtree(base, ignore_errors=True)
os.makedirs(base)
r = os.path.join(base, "r")
sh("git", "init", "-q", "--bare", os.path.join(base, "o.git"))
sh("git", "clone", "-q", os.path.join(base, "o.git"), r)
write(r, ".gitignore", "_tmp/\n")
write(r, "src/a.py", "x = 1\n")
sh("git", "add", "-A", cwd=r)
sh(*GIT, "commit", "-qm", "init", cwd=r)
sh("git", "push", "-q", "origin", "HEAD:main", cwd=r)
sh("git", "fetch", "-q", cwd=r)
def planned(thing, files, need):
    wt = os.path.join(r, "_tmp", "wt-" + thing)
    sh("git", "worktree", "add", "-q", "-b", "factory/" + thing, wt, "origin/main", cwd=r)
    for rel, text in files.items():
        write(wt, rel, text)
    sh("git", "add", "-A", cwd=wt)
    sh(*GIT, "commit", "-qm", thing, cwd=wt)
    write(r, "_tmp/factory/{}/brief.md".format(thing),
          "角色：作者\n资源：cpu=0.5 mem=1\n时限：30 分钟\n{}\n# 任务：{}\n## 判据\n- A1 [测试] 跑一下 → 过\n".format(need, thing))
    shutil.rmtree(os.path.join(r, ".factory", "queue"), ignore_errors=True)
    st = {"rounds": {}, "checks": {}}
    pump.plan_checks(r, st, thing, thing, {"out": ""}, wt)
    with open(os.path.join(r, ".factory", "queue", thing + "-验收", "brief.md"), encoding="utf-8") as f:
        return st["checks"][thing], f.read()
cases = [({"src/generated/a.ts": "export const a = 1\n", "src/conn/b.ts": "export const b = 2\n"}, "需要：无界面", False, "无界面"),
         ({"src/app.ts": "export const c = 3\n"}, "需要：无界面", False, "无界面"),
         ({"src/ui/a.tsx": "export const d = 4\n"}, "", True, "界面验收"),
         ({"src/app.css": "a{}\n"}, "", True, "界面验收"),
         ({"src/ui/a.ts": "export const e = 5\n"}, "", True, "界面验收"),
         ({"src/ui/a.tsx": "export const f = 6\n"}, "需要：无界面", True, "界面验收"),
         ({"src/app.css": "b{}\n"}, "需要：无界面", True, "界面验收")]
for i, (files, need, want_ui, want_need) in enumerate(cases):
    plan, acc = planned("pn10c{}".format(i), files, need)
    assert plan["ui"] is want_ui, (files, need, "ui", plan["ui"])
    walk = plan["steps"]["走查"]
    assert (walk["status"] == "SKIP") is (not want_ui), (files, need, "走查", walk)
    assert "\n需要：" + want_need + "\n" in acc and "需要：" + ("无界面" if want_need == "界面验收" else "界面验收") + "\n" not in acc, (files, need, acc[:300])
acc = {"mode": "full", "reason": "影响面为全量", "original": False}
brief = "角色：作者\n资源：cpu=1 mem=1\n需要：无界面\n# 任务\n## 判据\n- A1 [测试] true → 0\n"
wt = os.path.join(base, "wt")
os.makedirs(wt)
for f in (["src/generated/a.ts", "src/conn/b.ts"], ["src/app.ts"]):
    for step in ("验收", "走查"):
        b = pump.gen_brief(r, "pn10", step, brief, f, wt, "", False, accept=acc)
        assert "\n需要：无界面\n" in b and "需要：界面验收" not in b, (f, step, b[:300])
for f in (["src/ui/a.tsx"], ["src/app.css"], ["src/ui/a.ts"], ["site/js/app.js"]):
    for step in ("验收", "走查"):
        b = pump.gen_brief(r, "pn10", step, brief, f, wt, "", True, accept=acc)
        assert "\n需要：界面验收\n" in b and "需要：无界面\n" not in b, (f, step, b[:300])
shutil.rmtree(base, ignore_errors=True)
print("ps-new10 OK")
PYN10
n10=$?
[ "$n10" = 0 ] || { echo "--ps-new10 py=$n10--"; }
ok "#162 泵侧无界面透传：generated/conn 不判界面；作者 需要：无界面 → ui=False、跳过走查、-验收 需要：无界面；没写或改了真界面文件照旧界面验收" $n10

# ps-new11. #163 审验短冷却：异族在短冷却、作者家被排除（items 里 author + cooling 混着）→ 这件审验 waiting 带 _wait_until，不发 stop，
#           同一拍排在它后面的作者活照常派出，不被饿死；--step 里审验活能用的几家全是作者家（没有冷却中的）→ 只挂这一件（suspend + 事件），别的活照派；
#           整机一家工人没装才 stop。
#           （负向核对：回到“items 全是冷却才等”的旧判定，首位审验 stop、作者活没派出，红；全作者家那件仍用项目级 stop，红；没装工人不 stop，红；
#            dispatch 收到 suspend 只记 w.reason，挂起记录缺“zcode：写过这条分支，不能验自己的”、fac dispatch status 说不清，红）
cln
qjob pscj1 审查 zcode 0.5 $'改动作者：zcode'
qjob psca1 作者 zcode 0.5 ""
PYTHONPATH="$H/scripts" python3 - "$H" "$PWD" > "$T/ps11.txt" 2>&1 <<'PYN11'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump, quota
root = sys.argv[2]
real_choose, real_unavail = pump.choose_engine, quota.unavailable_reasons
items = [{"engine": "zcode", "line": "zcode：写过这条分支，不能验自己的", "kind": "author", "until": 0},
         {"engine": "devin", "line": "devin 先不选：工人冷却", "kind": "cooling", "until": int(time.time()) + 1200}]
def choose(r, job, spec, st):
    return "" if job == "pscj1" else real_choose(r, job, spec, st)
def unavail(*a, **k):
    if k.get("job_thing") == "pscj1":
        return {"installed": ["zcode", "devin"], "items": items, "lines": [x["line"] for x in items]}
    return real_unavail(*a, **k)
pump.choose_engine, quota.unavailable_reasons = choose, unavail
st = pump.load_state(root)
launched, blockers, waiting, stop = pump.dispatch(root, st, step_mode=True, max_n=2)
pump.save_state(root, st)
assert stop == "", ("stop", stop, waiting)
w = [x for x in waiting if x["job"] == "pscj1"]
assert len(w) == 1 and w[0]["until"] == items[1]["until"] and w[0]["why"].startswith(pump.QUOTA_WHY), ("waiting", waiting, items[1]["until"])
assert "pscj1" not in st.get("suspended", {}), st.get("suspended")
assert launched == ["psca1"], ("launched", launched, waiting, stop)
assert not any(e.get("reason") == "没有可选的工人" for e in pump.unread_events(root)), pump.unread_events(root)
print("OK1")
PYN11
s1=$?; has "$(cat "$T/ps11.txt")" OK1 && [ "$s1" = 0 ]; s1=$?
waitfor '[ -f _tmp/factory/psca1/out-zcode/rc ]' 60; ps11_wait=$?
gone; runstep 0
[ -f .factory/queue/pscj1/brief.md ] && [ ! -e _tmp/factory/pscj1/out-zcode ] && [ ! -e _tmp/factory/pscj1/out-devin ]; s1q=$?
[ "$s1$ps11_wait$s1q" = 000 ]; psr1=$?
[ $psr1 = 0 ] || { echo "--ps-new11 短冷却=$s1 等到作者活=$ps11_wait 审验留队=$s1q--"; tail -15 "$T/ps11.txt"; cat "$T/step.out" 2>/dev/null | tail -15; }
ok "#163 审验短冷却（异族冷却中 + 作者家被排除）：审验 waiting 带 _wait_until、不发 stop，同一拍后面的作者活照常派出" $psr1

cln
qjob pscj2 审查 zcode 0.5 $'改动作者：zcode'
qjob psca2 作者 zcode 0.5 ""
PYTHONPATH="$H/scripts" python3 - "$H" "$PWD" > "$T/ps11b.txt" 2>&1 <<'PYN11B'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump, quota
root = sys.argv[2]
real_choose, real_unavail = pump.choose_engine, quota.unavailable_reasons
only_author = [{"engine": "zcode", "line": "zcode：写过这条分支，不能验自己的", "kind": "author", "until": 0}]
def choose(r, job, spec, st):
    return "" if job == "pscj2" else real_choose(r, job, spec, st)
def unavail(*a, **k):
    if k.get("job_thing") == "pscj2":
        return {"installed": ["zcode"], "items": only_author, "lines": [x["line"] for x in only_author]}
    return real_unavail(*a, **k)
pump.choose_engine, quota.unavailable_reasons = choose, unavail
st = pump.load_state(root)
launched, blockers, waiting, stop = pump.dispatch(root, st, step_mode=True, max_n=2)
pump.save_state(root, st)
assert stop == "", ("stop", stop)
assert "pscj2" in st.get("suspended", {}), ("没挂起单件", st.get("suspended"), waiting)
sus_reason = (st["suspended"].get("pscj2") or {}).get("reason") or ""
assert "zcode：写过这条分支，不能验自己的" in sus_reason, ("挂起记录丢了逐家原因，fac dispatch status 说不清", sus_reason)
assert not [x for x in waiting if x["job"] == "pscj2"], waiting
assert launched == ["psca2"], ("launched", launched, waiting, stop)
assert any(e.get("reason") == "没有可选的工人" and "pscj2" in (e.get("action") or "") for e in pump.unread_events(root)), pump.unread_events(root)
print("OK2")
PYN11B
s2=$?; has "$(cat "$T/ps11b.txt")" OK2 && [ "$s2" = 0 ]; s2=$?
waitfor '[ -f _tmp/factory/psca2/out-zcode/rc ]' 60; s2_wait=$?
gone; runstep 0
[ "$s2$s2_wait" = 00 ]; psr2=$?
[ $psr2 = 0 ] || { echo "--ps-new11 全作者家=$s2 等到作者活=$s2_wait--"; tail -15 "$T/ps11b.txt"; cat "$T/step.out" 2>/dev/null | tail -15; }
ok "#163 审验能用的几家全是作者家（装了工人）：--step 只挂这一件并写事件，不停整轮，同一拍后面的作者活照常派出" $psr2

cln
qjob psca3 作者 zcode 0.5 ""
PYTHONPATH="$H/scripts" python3 - "$H" "$PWD" > "$T/ps11c.txt" 2>&1 <<'PYN11C'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump, quota
root = sys.argv[2]
real_choose = pump.choose_engine
pump.choose_engine = lambda r, job, spec, st: "" if job == "psca3" else real_choose(r, job, spec, st)
quota.unavailable_reasons = lambda *a, **k: {"installed": [], "items": [], "lines": []}
st = pump.load_state(root)
launched, blockers, waiting, stop = pump.dispatch(root, st, step_mode=True, max_n=1)
assert stop == "没有可选的工人", stop
assert any(e.get("reason") == "没有可选的工人" for e in pump.unread_events(root)), pump.unread_events(root)
print("OK3")
PYN11C
s3=$?; has "$(cat "$T/ps11c.txt")" OK3 && [ "$s3" = 0 ]; s3=$?
cln; rm -rf _tmp/wt-pscj1 _tmp/wt-psca1 _tmp/wt-pscj2 _tmp/wt-psca2 _tmp/wt-psca3 _tmp/factory/pscj* _tmp/factory/psca*
[ "$s3" = 0 ]; psr3=$?
[ $psr3 = 0 ] || { echo "--ps-new11 没装工人 stop=$s3--"; tail -15 "$T/ps11c.txt"; }
ok "#163 整机一家工人都没装：照旧项目级 stop + 事件" $psr3

# ps-new12. #163 author_tree 读任务书头部的 工作树：：改名返工活 foo-r3 写 工作树：_tmp/wt-orig → 命中 _tmp/wt-orig；
#           只在队列里的任务书写了也认，brief.run.md 优先；没写、目录没了、../ 逃到仓外、软链接指到仓外、指到仓库根 本身 → 回 _tmp/wt-<活名>；
#           正文里（空行以后）的“工作树：…”不算。
#           （负向核对：author_tree 不读任务书时头两条红；不做仓内校验时越界那几条红）
PYTHONPATH="$H/scripts" python3 - "$H" "$T" <<'PYN12'
import os, shutil, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
root = tempfile.mkdtemp(prefix="atr-", dir=T)
outside = tempfile.mkdtemp(prefix="atr-out-", dir=T)
def write(rel, text):
    p = os.path.join(root, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        f.write(text)
def mkdirs(rel):
    os.makedirs(os.path.join(root, rel), exist_ok=True)
HEAD = "角色：作者\n类型：返工（第 3 轮）\n{}\n资源：cpu=0.5 mem=1\n\n# 返工\n工作树：_tmp/wt-正文\n"
try:
    for d in ("_tmp/wt-orig", "_tmp/wt-run", "_tmp/wt-in/a", "_tmp/wt-abs"):
        mkdirs(d)
    mkdirs("_tmp/wt-esc")                      # 仓内真目录，用软链接指到仓外
    os.symlink(outside, os.path.join(root, "_tmp", "wt-link-out"))
    os.symlink(os.path.join(root, "_tmp", "wt-in"), os.path.join(root, "_tmp", "wt-link-in"))
    # 声明只在 _tmp/factory/<活>/brief.md：命中
    write("_tmp/factory/atr-r3/brief.md", HEAD.format("工作树：_tmp/wt-orig"))
    assert pump.author_tree(root, "atr-r3") == os.path.join(root, "_tmp", "wt-orig"), pump.author_tree(root, "atr-r3")
    # 声明只在队列 .factory/queue/<活>/brief.md：命中
    write(".factory/queue/atr-q3/brief.md", HEAD.format("工作树：_tmp/wt-orig"))
    assert pump.author_tree(root, "atr-q3") == os.path.join(root, "_tmp", "wt-orig"), pump.author_tree(root, "atr-q3")
    # brief.run.md 和 brief.md 都在：brief.run.md 优先
    write("_tmp/factory/atr-r3/brief.run.md", HEAD.format("工作树：_tmp/wt-run"))
    assert pump.author_tree(root, "atr-r3") == os.path.join(root, "_tmp", "wt-run"), pump.author_tree(root, "atr-r3")
    os.unlink(os.path.join(root, "_tmp/factory/atr-r3/brief.run.md"))
    # 绝对路径，在仓里：认，回来的还是跟着 root 拼的路径
    write("_tmp/factory/atr-r3/brief.md", HEAD.format("工作树：" + os.path.join(root, "_tmp", "wt-abs")))
    assert pump.author_tree(root, "atr-r3") == os.path.join(root, "_tmp", "wt-abs"), pump.author_tree(root, "atr-r3")
    # 仓内软链接指到仓里：认，回真目录
    write("_tmp/factory/atr-r3/brief.md", HEAD.format("工作树：_tmp/wt-link-in"))
    assert pump.author_tree(root, "atr-r3") == os.path.join(root, "_tmp", "wt-in"), pump.author_tree(root, "atr-r3")
    bad = {"工作树：_tmp/wt-nothere": "目录没了",              # 目录不存在
           "工作树：_tmp/wt-link-out": "软链接指到仓外",       # 逃逸软链接
           "工作树：" + outside: "绝对路径在仓外",             # 仓外绝对路径
           "工作树：../../../": "../ 逃到仓外",                # 相对路径逃出去
           "工作树：.": "指到仓库根"}                          # 仓库根本身
    for line, why in bad.items():
        write("_tmp/factory/atr-r3/brief.md", HEAD.format(line))
        got = pump.author_tree(root, "atr-r3")
        assert got == os.path.join(root, "_tmp", "wt-atr-r3"), (why, line, got)
    # 只写在正文里（空行以后）的不算头部声明
    write("_tmp/factory/atr-r3/brief.md", "角色：作者\n资源：cpu=0.5 mem=1\n\n# 返工\n工作树：_tmp/wt-orig\n")
    assert pump.author_tree(root, "atr-r3") == os.path.join(root, "_tmp", "wt-atr-r3"), pump.author_tree(root, "atr-r3")
    # 没写、没这份任务书：老样子 _tmp/wt-<活名>
    for job in ("atr-none", "atr-r9"):
        write("_tmp/factory/{}/brief.md".format(job), HEAD.format("类型：返工（第 9 轮）"))
        assert pump.author_tree(root, job) == os.path.join(root, "_tmp", "wt-" + job), job
    assert pump.author_tree(root, "atr-missing") == os.path.join(root, "_tmp", "wt-atr-missing")
    # 任务书不是 UTF-8：头部的 工作树： 照读，读崩不了
    with open(os.path.join(root, "_tmp/factory/atr-r3/brief.md"), "wb") as f:
        f.write(HEAD.format("工作树：_tmp/wt-orig").encode("utf-8") + b"\xff\xfe\n")
    assert pump.author_tree(root, "atr-r3") == os.path.join(root, "_tmp", "wt-orig")
    print("ps-new12 OK")
finally:
    shutil.rmtree(root, ignore_errors=True)
    shutil.rmtree(outside, ignore_errors=True)
PYN12
n12=$?
[ "$n12" = 0 ] || { echo "--ps-new12 py=$n12--"; }
ok "#163 author_tree 读任务书 工作树：：改名返工活命中原作者树（_tmp/factory、队列两处，brief.run.md 优先）；目录没了、../、仓外软链接、仓库根 都回 _tmp/wt-<活名>" $n12

# ps-new13. 巡厂 P6 挂起自解冻：因“开工没过（P6）”挂着的活，fac start 落盘的 _tmp/factory/start.json 写上（老写法 .factory/start.done 也认）、
#           或 _tmp/factory/landed.tsv 追加一行，gate_sig 立刻变，下一拍 dispatch 打“挂起解除”并把它从 suspended 里拿掉；这几个文件没动就还挂着。
#           （负向核对：gate_sig 不拼这几个文件时“补上后解挂”三条红）
cln
printf '%s\t开工\tpsgsj\t用户原话：自检\n' "$(date -u +%FT%TZ)" >> _tmp/factory/bypass.tsv
PYTHONPATH="$H/scripts" python3 - "$H" "$PWD" <<'PYN13'
import io, os, sys
from contextlib import redirect_stdout
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump
root = sys.argv[2]
for rel in (".factory/start.done", "_tmp/factory/start.json", "_tmp/factory/landed.tsv"):
    try:
        os.unlink(os.path.join(root, rel))
    except OSError:
        pass
fd = os.path.join(root, "_tmp", "factory", "psgsj")
os.makedirs(fd, exist_ok=True)
open(os.path.join(fd, "premise.md"), "w", encoding="utf-8").write("# 前提\n")
qd = os.path.join(root, ".factory", "queue", "psgsj")
os.makedirs(qd, exist_ok=True)
open(os.path.join(qd, "brief.md"), "w", encoding="utf-8").write("角色：调研\n引擎：zcode 自检\n资源：cpu=0.5 mem=1\n\n# 任务\n")
st = pump.load_state(root)
def step():
    buf = io.StringIO()
    with redirect_stdout(buf):
        pump.dispatch(root, st, step_mode=True, max_n=0)
    return buf.getvalue()
pump.suspend_job(root, st, "psgsj", "开工没过（P6）")
s0 = pump.gate_sig(root, "psgsj", "开工没过（P6）")
out = step()
assert "挂起解除" not in out and "psgsj" in st["suspended"], (out[-300:], st.get("suspended"))
assert pump.gate_sig(root, "psgsj", "开工没过（P6）") == s0, "没动文件签名不该变"
sd = os.path.join(root, ".factory", "start.done")
with open(sd, "w", encoding="utf-8") as f:
    f.write("ok\n")
s1 = pump.gate_sig(root, "psgsj", "开工没过（P6）")
assert s1 != s0, "补了 .factory/start.done 签名没变"
out = step()
assert "挂起解除：psgsj" in out and "psgsj" not in st["suspended"], (out[-300:], st.get("suspended"))
os.unlink(sd)
pump.suspend_job(root, st, "psgsj", "开工没过（P6）")
s1b = pump.gate_sig(root, "psgsj", "开工没过（P6）")
sj = os.path.join(root, "_tmp", "factory", "start.json")
with open(sj, "w", encoding="utf-8") as f:
    f.write('{"steps": {"P6": {"status": "pass"}}}\n')
s1c = pump.gate_sig(root, "psgsj", "开工没过（P6）")
assert s1c != s1b, "写了 _tmp/factory/start.json 签名没变"
out = step()
assert "挂起解除：psgsj" in out and "psgsj" not in st["suspended"], (out[-300:], st.get("suspended"))
pump.suspend_job(root, st, "psgsj", "开工没过（P6）")
s2 = pump.gate_sig(root, "psgsj", "开工没过（P6）")
lt = os.path.join(root, "_tmp", "factory", "landed.tsv")
with open(lt, "a", encoding="utf-8") as f:
    f.write("psgs-other\tabc123\t1710000000\n")
s3 = pump.gate_sig(root, "psgsj", "开工没过（P6）")
assert s3 != s2, "追加了 landed.tsv 签名没变"
out = step()
assert "挂起解除：psgsj" in out and "psgsj" not in st["suspended"], (out[-300:], st.get("suspended"))
assert not (st.get("suspended") or {}).get("psgsj"), st.get("suspended")
print("ps-new13 OK")
PYN13
n13=$?
rm -f .factory/start.done _tmp/factory/start.json; cln; rm -rf _tmp/factory/psgsj .factory/queue/psgsj
[ -f _tmp/factory/bypass.tsv ] && { LC_ALL=C awk -F'\t' '!($2=="开工" && $3=="psgsj")' _tmp/factory/bypass.tsv > _tmp/factory/bypass.tsv.tmp; mv _tmp/factory/bypass.tsv.tmp _tmp/factory/bypass.tsv; }
legacy_start_ready --engines "$FAC_ENGINES"
[ "$n13" = 0 ] || { echo "--ps-new13 py=$n13--"; }
ok "巡厂 P6 挂起自解冻：补上 .factory/start.done、写上 _tmp/factory/start.json 或追加 landed.tsv，gate_sig 立刻变、下一拍打“挂起解除”并解挂；没动还挂着" $n13

# ps-new14. CI_JOBS_JQ 对取消的作业：没有一步真失败（Set up job、checkout 跑过也算）记 notrun，和 fac ciran_state 同一口径；
#           有 failure/timed_out 步、或作业本身 failure/timed_out 照旧 ran；成功、跳过的作业不列。
#           （负向核对：改回“跑过一步就算 ran”时第一条红；不看失败步时后几条红）
JQN="$(PYTHONPATH="$H/scripts" python3 -c 'import pump; print(pump.CI_JOBS_JQ)')"
mkdir -p "$T/pn14"
cat > "$T/pn14/run.json" <<'J14'
{"jobs": [
 {"name": "cancel-setup", "conclusion": "cancelled", "steps": [
   {"name": "Set up job", "status": "completed", "conclusion": "success"},
   {"name": "Checkout", "status": "completed", "conclusion": "success"},
   {"name": "Run", "status": "cancelled", "conclusion": "cancelled"}]},
 {"name": "cancel-nothing", "conclusion": "cancelled", "steps": []},
 {"name": "cancel-failstep", "conclusion": "cancelled", "steps": [
   {"name": "Set up job", "status": "completed", "conclusion": "success"},
   {"name": "Run", "status": "completed", "conclusion": "failure"},
   {"name": "After", "status": "cancelled", "conclusion": "cancelled"}]},
 {"name": "cancel-timeout-step", "conclusion": "cancelled", "steps": [
   {"name": "Run", "status": "completed", "conclusion": "timed_out"}]},
 {"name": "fail-job", "conclusion": "failure", "steps": [
   {"name": "Set up job", "status": "completed", "conclusion": "success"}]},
 {"name": "timeout-job", "conclusion": "timed_out", "steps": []},
 {"name": "ok-job", "conclusion": "success", "steps": []},
 {"name": "skip-job", "conclusion": "skipped", "steps": []},
 {"name": "null-conc", "conclusion": null, "steps": [
   {"name": "Set up job", "status": "completed", "conclusion": "success"}]}
]}
J14
jq -r "$JQN" "$T/pn14/run.json" > "$T/pn14/got.txt" 2> "$T/pn14/err.txt"; jqrc=$?
cat > "$T/pn14/want.txt" <<'W14'
cancel-setup cancelled notrun
cancel-nothing cancelled notrun
cancel-failstep cancelled ran
cancel-timeout-step cancelled ran
fail-job failure ran
timeout-job timed_out ran
null-conc  ran
W14
[ "$jqrc" = 0 ] && diff -u "$T/pn14/want.txt" "$T/pn14/got.txt" > "$T/pn14/diff.txt" 2>&1; n14=$?
[ "$n14" = 0 ] || { echo "--ps-new14 jq=$jqrc--"; cat "$T/pn14/diff.txt" "$T/pn14/err.txt" 2>/dev/null | head -30; }
rm -rf "$T/pn14"
ok "CI_JOBS_JQ：取消且没有失败步的作业记 notrun（Set up job 跑过也算）；有 failure/timed_out 步或作业照旧 ran" $n14

# ps-new15. 工人故障冷却不是永久挂起：审验活只剩“作者家 + 故障冷却（fault）里的异族”→ 这件审验 waiting（_wait_until 取故障冷却的恢复时刻，
#           故障没有可等的时刻就回 0），不进 suspended、不发项目级 stop，同一拍排在它后面的作者活照常派出；故障冷却到点后下一拍自动派出这件审验。
#           （负向核对：elig 照旧滤掉 fault 时，审验进 suspended、事件写了“没有可选的工人”，红；fault 不算等待类别时同上，红）
cln; clnef
qjob pscj3 作者 zcode 0.5 ""; runstep 1; waitfor '[ -f _tmp/factory/pscj3/out-zcode/rc ]' 60; x1=$?; gone; runstep 0
rm -rf .factory/queue/pscj3-审查 .factory/queue/pscj3-验收
qjob pscj3-审查 审查 zcode 0.5 ""
qjob psca4 作者 zcode 0.5 ""
PYTHONPATH="$H/scripts" python3 - "$H" "$PWD" > "$T/ps15.txt" 2>&1 <<'PYN15'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import enginefault, pump, quota
root = sys.argv[2]
real_choose, real_unavail = pump.choose_engine, quota.unavailable_reasons
until = int(time.time()) + 3600
cool = enginefault.default_state("devin")
cool.update({"until": until, "kind": enginefault.UPSTREAM, "reason": "HTTP 502", "strikes": 2})
enginefault.write_state("devin", cool)
items = [{"engine": "zcode", "line": "zcode：写过这条分支，不能验自己的", "kind": "author", "until": 0},
         {"engine": "devin", "line": "devin：工人故障，这一件不能派它", "kind": "fault", "until": 0}]
def choose(r, job, spec, st):
    return "" if job == "pscj3-审查" else real_choose(r, job, spec, st)
def unavail(*a, **k):
    if k.get("job_thing") == "pscj3":
        return {"installed": ["zcode", "devin"], "items": items, "lines": [x["line"] for x in items]}
    return real_unavail(*a, **k)
pump.choose_engine, quota.unavailable_reasons = choose, unavail
st = pump.load_state(root)
launched, blockers, waiting, stop = pump.dispatch(root, st, step_mode=True, max_n=2)
pump.save_state(root, st)
assert stop == "", ("stop", stop, waiting)
w = [x for x in waiting if x["job"] == "pscj3-审查"]
assert len(w) == 1 and w[0]["until"] == until and w[0]["why"].startswith(pump.QUOTA_WHY), ("waiting", waiting, until)
assert "pscj3-审查" not in st.get("suspended", {}), st.get("suspended")
assert launched == ["psca4"], ("launched", launched, waiting, stop)
assert not any(e.get("reason") == "没有可选的工人" for e in pump.unread_events(root)), pump.unread_events(root)
print("OK1")
# 故障没有可等的时刻（全家没在歇，只是这一件自己的故障账还挡着它）：回 0，照样只等不挂
cool["until"] = time.time() - 1
enginefault.write_state("devin", cool)
launched, blockers, waiting, stop = pump.dispatch(root, st, step_mode=True, max_n=0)
assert stop == "" and "pscj3-审查" not in st.get("suspended", {}), ("stop", stop, st.get("suspended"), waiting)
assert [x["until"] for x in waiting if x["job"] == "pscj3-审查"] == [0], ("没可等时刻应回 0", waiting)
print("OK2")
# 故障冷却到点：这一拍走真的选人，审验自动派出（不再卡在 suspended 里）
pump.choose_engine, quota.unavailable_reasons = real_choose, real_unavail
launched, blockers, waiting, stop = pump.dispatch(root, st, step_mode=True, max_n=1)
pump.save_state(root, st)
assert launched == ["pscj3-审查"], ("冷却到点没自动派出", launched, waiting, stop)
print("OK3")
PYN15
s15=$?; has "$(cat "$T/ps15.txt")" OK3 && [ "$s15" = 0 ]; s15=$?
waitfor '[ -f _tmp/factory/pscj3-审查/out-devin/rc ]' 60; w15=$?
gone; runstep 0
python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json", encoding="utf-8")); sys.exit(0 if "pscj3-审查" not in (d.get("suspended") or {}) else 1)'; q15=$?
[ $x1 = 0 ] || { echo "--ps-new15 作者活=$x1--"; tail -10 "$T/step.out" 2>/dev/null; }
[ "$s15$w15$q15" = 000 ]; r15=$?
[ $r15 = 0 ] || { echo "--ps-new15 py=$s15 等到审验=$w15 没挂起=$q15--"; tail -15 "$T/ps15.txt"; cat "$T/step.out" 2>/dev/null | tail -15; }
cln; clnef; rm -rf _tmp/wt-pscj3 _tmp/wt-pscj3-审查 _tmp/wt-psca4 _tmp/factory/pscj3 _tmp/factory/pscj3-审查 _tmp/factory/psca4
ok "工人故障冷却只等不挂：审验只剩“作者家 + 故障冷却里的异族”时 waiting（_wait_until 取故障恢复时刻，没有就回 0）、不进 suspended、不发 stop，后面的作者活照派；冷却到点下一拍自动派出审验" $(( r15 | (x1 != 0) ))

# ps-new16. 主控不在时暂存的叫醒（events.pending.json）里混着一件已经合并的事情的「要决定」（CI 被 --drop 记了 DROPPED、合并以后才收口那种）
#           和一件没合并的合法叫醒：有人读时已合并那条过期不生成，暂存清空，再读一次不重复重放；没合并那条照常第一次叫醒。
#           （负向核对：judge_event 去掉“已合并的 要决定/CI 类叫醒过期”，已合并那条被生成，红；暂存读完不清，第二次读再重放一遍，红）
PYTHONPATH="$H/scripts" python3 - "$H" "$T" > "$T/ps16.txt" 2>&1 <<'PYN16'
import contextlib, io, json, os, shutil, sys, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, wakes
r = os.path.join(T, "wake-ps16")
for d in (".factory/pump", ".factory/queue/pgu", "_tmp/factory"):
    os.makedirs(os.path.join(r, d))
old = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 3 * 3600))
open(os.path.join(r, ".factory", "queue", "pgu", "brief.md"), "w", encoding="utf-8").write("角色：作者\n资源：cpu=1 mem=1\n# x\n")
# pgm 在叫醒写下之前就已经合进来（landed.tsv 比叫醒早两分钟）：合并以后才收口的那条「要决定」不该再叫人
open(os.path.join(r, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8").write("%s\t0.1\tpgm\t-\t1\t0\n" % time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 3 * 3600 - 120)))
ps = wakes.ProjectState(r)
assert ps.snapshot("pgm").get("phase") == "merged", ps.snapshot("pgm")
pend = [{"job": "pgm", "reason": "要决定", "level": "notify", "count": 1, "t": old, "last": old,
         "action": "pgm 有检查已取消（--drop）：CI，未放行、未写 ready.tsv。要重跑就把同名任务书重新入队（fac add），泵清掉旧取消标记接着派。", "snap": ps.snapshot("pgm")},
        {"job": "pgu", "reason": "任务书写错", "level": "notify", "count": 1, "t": old, "last": old, "action": "改任务书", "snap": ps.snapshot("pgu")}]
open(os.path.join(r, ".factory", "pump", "events.pending.json"), "w", encoding="utf-8").write(json.dumps(pend, ensure_ascii=False))
def read():
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = pump.wait_events(r, 0.001)
    return rc, buf.getvalue()
def rows():
    return [json.loads(x) for x in open(os.path.join(r, ".factory", "pump", "events.jsonl"), encoding="utf-8") if x.strip()]
try:
    rc, out = read()
    print(out)
    jobs = [x.get("job") for x in rows()]
    assert "pgm" not in jobs, ("已合并的要决定不得再叫醒", rows())
    assert jobs == ["pgu"], ("没合并的应照常生成一条", rows())
    assert "叫醒：任务书写错" in out, out
    assert not os.path.exists(os.path.join(r, ".factory", "pump", "events.pending.json")), "暂存应清空"
    rc2, out2 = read()
    print(out2)
    assert [x.get("job") for x in rows()] == ["pgu"], ("二次读取不得重复重放", rows())
    assert wakes.unread_events(r) == [], wakes.unread_events(r)
    assert "叫醒：" not in out2, out2
    print("OK")
finally:
    shutil.rmtree(r, ignore_errors=True)
PYN16
s16=$?; has "$(cat "$T/ps16.txt")" OK && [ "$s16" = 0 ]; s16=$?
[ $s16 = 0 ] || { echo "--ps-new16 py=$s16--"; tail -15 "$T/ps16.txt"; }
ok "暂存里已合并事情的「要决定」（CI DROPPED）读到即过期不生成、events.pending.json 清空、二次读取不重复重放；没合并的照常第一次叫醒" $s16

# ps-new17. fac stop <活>-ci 停活泵起的 CI：--drop 写 stopped_by_user（动作：drop）+ dropped_by_user，泵收尾（finalize_ci）记 DROPPED、
#           不自增 tries、下一步也不重跑；不带 --drop 只写 stopped_by_user，泵收尾记 BLOCKED（人工停止）、不重跑。
#           上一轮 --drop 留的标记不把新一轮的 CI 收口成 DROPPED。
#           inflight 里 proc_start 对不上（进程号被复用）不杀那个活进程、明说、只清过期登记；state.json 写不成非 0 退出、ok=false；
#           没有任何登记时 not_found=true。进程号复用 + 不带 --drop：清过期登记的同一步出结论（said 置真、一条要决定事件），泵一步不重跑。
#           （负向核对：finalize_ci 不认标记，--drop 那条 tries 加一、CI 重跑，红；不带 --drop 那条重跑，红；stop_job 不核 proc_start，替身进程被杀，红；
#             写 state.json 失败仍报 ok，红；inflight 分支写死 not_found=false，红；reap_dropped_checks 不比检查表新旧，新一轮 CI 被收口成 DROPPED，红；
#             进程号复用不带 --drop 只记 BLOCKED 不调 conclude，said 卡在 False、没有要决定事件，红）
#           没有 /proc（macOS 形态，启动时间是 ps 的日期串 Fri_Dec_25_09:07:40_2026）：pid_alive 对得上 True、对不上 False、读不到 False，
#           僵尸和不存在的号 False，proc_state 走 ps 回退。（负向核对：pid_alive 仍按有没有 /proc 才核启动时间，对不上仍算在跑，红；
#             proc_state 没有 ps 回退，状态是空的，红）
ps17_state() {   # $1=替身进程号 $2=0 登记的启动时间对得上；别的数模拟进程号被复用（登记的启动时间故意写错）
python3 - "$H" "$PWD" "$1" "$2" <<'PY17S'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, pump
root, pid, off = sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
# 启动时间只当一个词比、不当整数算：Linux 的 /proc 是滴答数，macOS 是 ps 的日期串（Fri_Dec_25_09:07:40_2026）
raw_ps = str(placing.process_start(pid))
st = pump.load_state(root)
st["inflight"] = {"psci-ci": {"pid": pid, "proc_start": raw_ps if off == 0 else "mismatch-" + raw_ps, "ci": True, "thing": "psci", "engine": "", "role": "CI",
                              "started": time.time() - 10, "planned": 1, "worktree": "", "log_offset": 0, "brief_hash": ""}}
st["checks"] = {"psci": {"planned": 1, "said": False, "steps": {"审查": {"job": "psci-审查", "status": "PASS"}, "CI": {"job": "psci-ci", "status": "", "tries": 0}}}}
pump.save_state(root, st)
PY17S
}
ps17_ci() { python3 -c 'import json,sys; d=json.load(open(".factory/pump/state.json", encoding="utf-8")); x=d["checks"]["psci"]["steps"]["CI"]; inf=d.get("inflight",{}); print("status=%s tries=%s inflight=%s" % (x.get("status"), x.get("tries", 0), "psci-ci" in inf))'; }
ps17_said() { python3 -c 'import json; d=json.load(open(".factory/pump/state.json", encoding="utf-8")); print(d["checks"]["psci"].get("said"))'; }
ps17_ev() { python3 -c 'import json; rows=[json.loads(l) for l in open(".factory/pump/events.jsonl", encoding="utf-8") if l.strip()]; print(sum(1 for r in rows if r.get("job") == "psci" and r.get("reason") == "要决定" and "有检查卡住了" in r.get("action", "")))'; }
ps17_spawn() { ( python3 -c "import os,time; os.setsid(); time.sleep(300)" >/dev/null 2>&1 & echo $! > "$T/ps17.pid" ); sleep 0.3; CAT_PSID="$(cat "$T/ps17.pid")"; }   # 自成一组的替身进程，macOS 没有 setsid 命令，和本节别处一样用 python 起
ps17_alive() { python3 -c 'import sys; sys.path.insert(0, sys.argv[1] + "/scripts"); import stop_job; sys.exit(0 if stop_job.pid_alive(int(sys.argv[2])) else 1)' "$H" "$1"; }   # Linux、macOS 同一套：没有 /proc 时 proc_state 走 ps 回退
ps17_clean() { kill "$(cat "$T/ps17.pid" 2>/dev/null)" 2>/dev/null; rm -f "$T/ps17.pid"; rm -rf _tmp/factory/psci-ci; }
# --drop
cln; ps17_clean; ps17_spawn; ps17_state "$CAT_PSID" 0
bash "$F" stop psci-ci --drop --reason '取消 CI 测试' --json > "$T/ps17drop.json" 2> "$T/ps17drop.err"; d_rc=$?
python3 - "$T/ps17drop.json" <<'PY17D'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True and d.get("dropped") is True and d.get("not_found") is False and d.get("pid_reused") is False, d
assert d["stopped"][0].get("killed") and d["stopped"][0].get("active") is True, d
PY17D
d_json=$?
ps17_alive "$CAT_PSID"; d_alive_rc=$?; d_dead=$(( 1 - d_alive_rc ))
grep -q '^epoch：[0-9]*\.[0-9]\{6\}$' _tmp/factory/psci-ci/stopped_by_user && grep -q '^原因：取消 CI 测试$' _tmp/factory/psci-ci/stopped_by_user && grep -q '^动作：drop$' _tmp/factory/psci-ci/stopped_by_user && [ -f _tmp/factory/psci-ci/dropped_by_user ] && [ ! -e _tmp/factory/psci-ci/envfail ]; d_mark=$?
[ "$(ps17_ci)" = "status= tries=0 inflight=True" ]; d_left=$?
runstep 1; d_s1=$?; cp "$T/step.out" "$T/ps17d1.out"; runstep 1; d_s2=$?
grep -q '收：psci-ci（CI）已被用户 --drop 取消，不重跑' "$T/ps17d1.out"; d_log=$?
[ "$(ps17_ci)" = "status=DROPPED tries=0 inflight=False" ] && ! grep -q '派：psci-ci（CI' "$T/step.out" && ! grep -q '派：psci-ci（CI' "$T/ps17d1.out" && ! grep -q '自动重跑' "$T/ps17d1.out"; d_done=$?
python3 -c 'import json,sys; rows=[json.loads(l) for l in open(".factory/pump/events.jsonl", encoding="utf-8") if l.strip()]; sys.exit(0 if sum(1 for r in rows if r.get("reason") == "要决定" and "有检查已取消（--drop）：CI" in r.get("action", "")) == 1 else 1)'; d_ev=$?
# 下一轮：作者重新交活排出新检查表，CI 待跑——上一轮 --drop 留在活目录里的标记不得把它收口成 DROPPED
python3 - "$H" "$PWD" <<'PY17R'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump
root = sys.argv[2]
st = pump.load_state(root)
plan = st["checks"]["psci"]; plan["planned"] = time.time() + 1; plan["said"] = False
plan["steps"]["CI"] = {"job": "psci-ci", "status": "", "tries": 0}
pump.save_state(root, st)
assert pump.reap_dropped_checks(root, st) == [], "上一轮 fac stop --drop 留的标记不得把新一轮的 CI 收口成 DROPPED"
assert st["checks"]["psci"]["steps"]["CI"]["status"] == "", st["checks"]["psci"]["steps"]["CI"]
PY17R
d_reap=$?
[ "$d_rc$d_json$d_dead$d_mark$d_left$d_s1$d_s2$d_log$d_done$d_ev$d_reap" = 00000000000 ]; d_all=$?
[ $d_all = 0 ] || { echo "--ps-new17 --drop rc=$d_rc json=$d_json 进程停=$d_dead 标记=$d_mark 条目留给泵=$d_left 步=$d_s1/$d_s2 日志=$d_log 稳态=$d_done 事件=$d_ev 新一轮=$d_reap--"; cat "$T/ps17drop.json" "$T/ps17drop.err" 2>/dev/null | tail -5; grep -n 'psci' "$T/step.out" | tail -8; }
ps17_clean; cln
# 不带 --drop
ps17_spawn; ps17_state "$CAT_PSID" 0
bash "$F" stop psci-ci --json > "$T/ps17stop.json" 2> "$T/ps17stop.err"; n_rc=$?
python3 - "$T/ps17stop.json" <<'PY17N'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True and d.get("dropped") is False and d.get("not_found") is False, d
assert d["stopped"][0].get("killed") and "不重跑" in d.get("message", ""), d
PY17N
n_json=$?
ps17_alive "$CAT_PSID"; n_dead=$(( 1 - $? ))
[ -f _tmp/factory/psci-ci/stopped_by_user ] && ! grep -q '^动作：drop$' _tmp/factory/psci-ci/stopped_by_user && [ ! -e _tmp/factory/psci-ci/dropped_by_user ]; n_mark=$?
runstep 1; n_s1=$?; cp "$T/step.out" "$T/ps17n1.out"; runstep 1; n_s2=$?
[ "$(ps17_ci)" = "status=BLOCKED tries=0 inflight=False" ] && grep -q '收：psci-ci（CI）被用户 fac stop 人工停止，不重跑' "$T/ps17n1.out" && ! grep -q '派：psci-ci（CI' "$T/step.out" && ! grep -q '派：psci-ci（CI' "$T/ps17n1.out" && ! grep -q '自动重跑' "$T/ps17n1.out"; n_done=$?
python3 -c 'import json,sys; rows=[json.loads(l) for l in open(".factory/pump/events.jsonl", encoding="utf-8") if l.strip()]; print(len([r for r in rows if r.get("job") == "psci" and r.get("reason") == "要决定" and "有检查卡住了" in r.get("action", "")]))' > "$T/ps17n.txt"; n_ev=$(cat "$T/ps17n.txt")
[ "$n_ev" = 1 ]; n_evrc=$?
[ "$n_rc$n_json$n_dead$n_mark$n_s1$n_s2$n_done$n_evrc" = 00000000 ]; n_all=$?
[ $n_all = 0 ] || { echo "--ps-new17 不带 --drop rc=$n_rc json=$n_json 进程停=$n_dead 标记=$n_mark 步=$n_s1/$n_s2 稳态=$n_done 事件=$n_ev--"; cat "$T/ps17stop.json" "$T/ps17stop.err" 2>/dev/null | tail -5; grep -n 'psci' "$T/step.out" | tail -8; }
ps17_clean; cln
# proc_start 对不上：进程号被复用，不杀
ps17_spawn; ps17_state "$CAT_PSID" 7
bash "$F" stop psci-ci --drop --json > "$T/ps17reuse.json" 2> "$T/ps17reuse.err"; u_rc=$?
python3 - "$T/ps17reuse.json" <<'PY17U'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("pid_reused") is True and d.get("ok") is True and d["stopped"][0].get("killed") == [], d
assert "进程号已被别的进程复用，没动手杀进程" in d.get("message", ""), d
PY17U
u_json=$?
ps17_alive "$CAT_PSID"; u_alive=$?
[ "$(ps17_ci)" = "status=DROPPED tries=0 inflight=False" ]; u_pop=$?
[ "$u_rc$u_json$u_alive$u_pop" = 0000 ]; u_all=$?
[ $u_all = 0 ] || { echo "--ps-new17 进程号复用 rc=$u_rc json=$u_json 进程还在=$u_alive 清过期登记=$u_pop--"; cat "$T/ps17reuse.json" "$T/ps17reuse.err" 2>/dev/null | tail -5; }
ps17_clean; cln
# proc_start 对不上 + 不带 --drop：清过期登记的同一步就出结论（said=True、一条“要决定”事件），泵一步后稳态：不重跑、不再叫、ready.tsv 没写
ps17_spawn; ps17_state "$CAT_PSID" 7
bash "$F" stop psci-ci --json > "$T/ps17reusen.json" 2> "$T/ps17reusen.err"; v_rc=$?
python3 - "$T/ps17reusen.json" <<'PY17V'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("pid_reused") is True and d.get("ok") is True and d.get("dropped") is False and d["stopped"][0].get("killed") == [], d
assert "进程号已被别的进程复用，没动手杀进程" in d.get("message", "") and "已写事件" in d.get("message", ""), d
PY17V
v_json=$?
ps17_alive "$CAT_PSID"; v_alive=$?
[ "$(ps17_ci)" = "status=BLOCKED tries=0 inflight=False" ]; v_pop=$?
[ "$(ps17_said)" = True ] && [ "$(ps17_ev)" = 1 ] && [ ! -e .factory/queue/ready.tsv ]; v_said=$?
runstep 1; v_s1=$?; cp "$T/step.out" "$T/ps17v1.out"; runstep 1; v_s2=$?
[ "$(ps17_ci)" = "status=BLOCKED tries=0 inflight=False" ] && [ "$(ps17_said)" = True ] && [ "$(ps17_ev)" = 1 ] && [ ! -e .factory/queue/ready.tsv ] && ! grep -q '派：psci-ci（CI' "$T/step.out" && ! grep -q '派：psci-ci（CI' "$T/ps17v1.out" && ! grep -q '自动重跑' "$T/ps17v1.out"; v_done=$?
[ "$v_rc$v_json$v_alive$v_pop$v_said$v_s1$v_s2$v_done" = 00000000 ]; v_all=$?
[ $v_all = 0 ] || { echo "--ps-new17 进程号复用不带 --drop rc=$v_rc json=$v_json 进程还在=$v_alive 清过期登记=$v_pop 出结论=$v_said 步=$v_s1/$v_s2 稳态=$v_done--"; cat "$T/ps17reusen.json" "$T/ps17reusen.err" 2>/dev/null | tail -5; grep -n 'psci' "$T/step.out" | tail -8; }
ps17_clean; cln
# state.json 写不成：非 0 退出、ok=false、warnings 里有话
ps17_spawn; ps17_state "$CAT_PSID" 7; chmod 500 .factory/pump
bash "$F" stop psci-ci --drop --json > "$T/ps17ro.json" 2> "$T/ps17ro.err"; w_rc=$?; chmod 755 .factory/pump
python3 - "$T/ps17ro.json" <<'PY17W'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is False and d.get("warnings") and "state.json" in d["warnings"][0], d
PY17W
w_json=$?
ps17_alive "$CAT_PSID"; w_alive=$?
[ "$w_rc" != 0 ] && [ "$w_json$w_alive" = 00 ]; w_all=$?
[ $w_all = 0 ] || { echo "--ps-new17 写不成 rc=$w_rc json=$w_json 进程还在=$w_alive--"; cat "$T/ps17ro.json" "$T/ps17ro.err" 2>/dev/null | tail -5; }
ps17_clean; cln
# 没有任何登记：not_found 如实
python3 -c 'import json; json.dump({"inflight": {}}, open(".factory/pump/state.json", "w", encoding="utf-8"))' 2>/dev/null || { mkdir -p .factory/pump; python3 -c 'import json; json.dump({"inflight": {}}, open(".factory/pump/state.json", "w", encoding="utf-8"))'; }
bash "$F" stop psci-ci --json > "$T/ps17none.json" 2> "$T/ps17none.err"; f_rc=$?
python3 -c 'import json,sys; d=json.load(open(sys.argv[1], encoding="utf-8")); sys.exit(0 if d.get("not_found") is True and d.get("ok") is True else 1)' "$T/ps17none.json"; f_json=$?
[ "$f_rc$f_json" = 00 ]; f_all=$?
[ $f_all = 0 ] || { echo "--ps-new17 没登记 rc=$f_rc json=$f_json--"; cat "$T/ps17none.json" 2>/dev/null | tail -3; }
cln
# 没有 /proc（macOS 形态）：启动时间是 ps 的日期串，pid_alive 照样核进程号复用；僵尸、不存在的号不算在跑；proc_state 走 ps 回退
python3 - "$H" > "$T/ps17x.txt" 2>&1 <<'PY17P'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, stop_job
me = os.getpid()
assert stop_job.pid_alive(me, placing.process_start(me)) is True and stop_job.pid_alive(me, "mismatch") is False   # 真 /proc（Linux）、真 ps（macOS）先按实际系统走一遍
FAKE = "Fri_Dec_25_09:07:40_2026"
real_open = open
def no_proc(path, *a, **k):   # stop_job 里读 /proc 一律读不到
    if str(path).startswith("/proc/"):
        raise OSError(2, "No such file or directory")
    return real_open(path, *a, **k)
os.path.isdir = lambda p: False
stop_job.open = no_proc
placing.process_start = lambda pid: FAKE
assert stop_job.pid_alive(me, FAKE) is True, "启动时间对得上得算在跑"
assert stop_job.pid_alive(me, "mismatch-" + FAKE) is False, "启动时间对不上是进程号被复用，不算在跑"
placing.process_start = lambda pid: ""   # 读不到启动时间
assert stop_job.pid_alive(me, FAKE) is False, "读不到启动时间不算在跑"
st = stop_job.proc_state(me)
assert st and st != "Z", "没有 /proc 时 proc_state 该走 ps 给出状态码，得到 %r" % st
zpid = os.fork()   # fork 一个马上退出、不收尸：僵尸
if zpid == 0:
    os._exit(0)
deadline = time.time() + 5
while time.time() < deadline and stop_job.proc_state(zpid) != "Z":
    time.sleep(0.05)
assert stop_job.proc_state(zpid) == "Z", "僵尸的 proc_state 该是 Z"
assert stop_job.pid_alive(zpid) is False and stop_job.pid_alive(zpid, FAKE) is False, "僵尸不算在跑"
os.waitpid(zpid, 0)
assert stop_job.proc_state(zpid) == "" and stop_job.pid_alive(zpid) is False, "不存在的进程不算在跑"
print("OK")
PY17P
x_rc=$?
[ $x_rc = 0 ] || { echo "--ps-new17 没有 /proc py=$x_rc--"; tail -15 "$T/ps17x.txt"; }
rm -f "$T/ps17"*.json "$T/ps17"*.err "$T/ps17"*.out "$T/ps17.pid" "$T/ps17n.txt" "$T/ps17x.txt"
[ $(( d_all | n_all | u_all | v_all | w_all | f_all | x_rc )) = 0 ]; r17=$?
ok "fac stop <活>-ci：--drop 写动作：drop+dropped_by_user、泵收尾记 DROPPED 不自增 tries、下一步不重跑、下一轮新排的 CI 不被旧标记误取消；不带 --drop 记 BLOCKED 不重跑；proc_start 对不上不杀、明说、只清过期登记，不带 --drop 时当场出结论（said 置真、一条要决定事件、不写 ready.tsv），泵一步不重跑不再叫；state.json 写不成非 0 且 ok=false；没登记 not_found=true；没有 /proc（macOS 形态）pid_alive 照样核启动时间（对得上 True、对不上/读不到 False、僵尸/不存在的号 False），proc_state 走 ps 回退" $r17
