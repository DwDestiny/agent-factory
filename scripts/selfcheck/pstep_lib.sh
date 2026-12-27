# Input: sc_fixture 已设好 H/T/F/EN/CF 等；Output: 假工人 $EN/zcode/$EN/devin、FAC_ENGINES 与公共辅助函数；Pos: pstep.sh 与 pstep_b.sh 共用夹具，零断言。
# 公共初始化与辅助函数：CF、$T/r、假工人、FAC_ENGINES、qjob/runstep/hasf/jj/waitfor/gone/killgrp/killsteps/evc/cln/clnef
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"   # macOS 没有 timeout
run_tmo() { timeout "$@"; }   # 各片跑带时限的命令走这里；timeout 兜底只在 pstep_lib 这一处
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

# 两片共用的纯辅助函数（定义本身，不含任何 ok 断言）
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
alive() { python3 - "$H" "$$" <<'PYA' > "$CF/dispatch/alive"
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
print(sys.argv[2], placing.process_start(int(sys.argv[2])), time.time())
PYA
}
