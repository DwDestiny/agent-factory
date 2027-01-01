echo "== 拆活和选活（类型、地盘、宽度、排序；全用替身，不连真机器）"
CF="$HOME/.config/factory"
cd "$T/r" || exit 2
rm -rf "$CF/leases" "$CF/probe" .factory/queue .factory/pump; rm -f "$CF/places" .factory/places
printf 'FAC_UI=no\n' > .factory/config
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
export FAC_ENGINES="enga engb"
legacy_start_ready

waitfor() { local i; for i in $(seq 1 $(( ${2:-240} * 5 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }
clnflow() { rm -rf .factory/queue .factory/pump "$CF/leases"; rm -rf _tmp/wt-fa* _tmp/wt-fb* _tmp/wt-fc* _tmp/factory/fa* _tmp/factory/fb* _tmp/factory/fc* _tmp/factory/accepts.tsv; }
qflow() { local n="$1" role="$2" typ="$3" terr="$4" extra="$5"; mkdir -p ".factory/queue/$n"
  { printf '角色：%s\n类型：%s\n资源：cpu=0.5 mem=1\n' "$role" "$typ"
    [ -z "$terr" ] || printf '地盘：%s\n' "$terr"
    [ -z "$extra" ] || printf '%s\n' "$extra"
    printf '# %s\n\n## 判据\n- 一\n- 二\n' "$n"; } > ".factory/queue/$n/brief.md"; }
runflow() { FAKE_SLEEP=1 bash "$F" pump --step --max "${1:-1}" > "$T/flow-step.out" 2>&1; }
jflow() { python3 -c 'import json,sys; print(json.dumps(json.loads(open(sys.argv[1], encoding="utf-8").read().strip().splitlines()[-1]), ensure_ascii=False, sort_keys=True))' "$T/flow-step.out"; }
launch_has() { python3 -c 'import json,sys; d=json.loads(open(sys.argv[1], encoding="utf-8").read().strip().splitlines()[-1]); sys.exit(0 if sys.argv[2] in (d.get("launched") or []) else 1)' "$T/flow-step.out" "$1"; }

# f1. 六个新头字段都认；缺省照旧；写错指到行和写法；表外的类型词当主活、原词留给 fac next；括号忽略；这些行只认头部（负向核对：少认一个字段、错误不说行号或不说怎么写、表外类型报错、正文里的当头部，红）
fp="$(python3 - "$H" <<'PY' 2>&1
import os,sys,tempfile
sys.path.insert(0,os.path.join(sys.argv[1],"scripts")); import pump
d=tempfile.mkdtemp(); p=os.path.join(d,"brief.md")
open(p,"w",encoding="utf-8").write("角色：作者\n类型：小修包\n地盘：app/perms/** tests/test_perms*\n预估：35 分 300 行\n风险：无\n急：是 用户等着\n批：单独\n资源：cpu=1 mem=1\n# x\n")
r=pump.parse_brief(p)
a=(r["type"],r["territory"],r["estimate_minutes"],r["estimate_lines"],r["risk"],r["urgent"],r["urgent_reason"],r["batch"],r["errors"])
open(p,"w",encoding="utf-8").write("角色：作者\n类型： 小改（说明)\n预估：abc\n急：是\n批：x\n")
rb=pump.parse_brief(p)
e=rb["errors"]
open(p,"w",encoding="utf-8").write("角色：作者\n类型：返工（第 9 轮）\n# x\n")
rw=pump.parse_brief(p)
open(p,"w",encoding="utf-8").write("角色：作者\n\n# x\n类型：小修包\n预估：70 分\n急：是 正文\n")
bd=pump.parse_brief(p)
print("good=%r errors=%d bad=%s unknown=%r raw=%r rework=%r body=%r" % (a, len(r["errors"]), " | ".join(e), rb["type"], rb["type_raw"], rw["type"], (bd["type"], bd["type_written"], bd["estimate_minutes"], bd["urgent"], len(bd["errors"]))))
PY
)"
has "$fp" "小修包" && has "$fp" "app/perms/**" && has "$fp" "35.0" && has "$fp" "用户等着" && has "$fp" "errors=0" && has "$fp" "第 3 行预估写错" && has "$fp" "写法：预估：35 分 300 行" && has "$fp" "第 4 行急写错" && has "$fp" "第 5 行批写错" && ! has "$fp" "类型写错" && has "$fp" "unknown='主活' raw='小改'" && has "$fp" "rework='返工'" && has "$fp" "body=('主活', False, None, False, 0)"; ok "任务书头·六行都认、缺省照旧，表外类型当主活留原词、括号忽略、只认头部，写错指到行并写怎么写 $fp" $?

# f2. fac types/split：类型表和拆活七步从命令出来；队列逐件查太大、太碎、地盘重叠、缺判据（负向核对：split 不读队列或漏一类，红）
clnflow
mkdir -p .factory/queue/fbig .factory/queue/fs1 .factory/queue/fs2
printf '角色：作者\n资源：cpu=1 mem=1\n预估：70 分\n地盘：a/** b/** c/** d/**\n# x\n' > .factory/queue/fbig/brief.md
printf '角色：作者\n资源：cpu=1 mem=1\n预估：5 分 20 行\n地盘：app/x/**\n# x\n## 判据\n- 一\n' > .factory/queue/fs1/brief.md
printf '角色：作者\n资源：cpu=1 mem=1\n预估：6 分 30 行\n地盘：app/x/**\n# x\n## 判据\n- 一\n' > .factory/queue/fs2/brief.md
typesout="$(bash "$F" types 2>&1)"; splitout="$(bash "$F" split 2>&1)"
has "$typesout" "| 主活 | 60 分" && has "$typesout" "FAC_FLOW=off" && has "$typesout" "单件验收" && ! grep -qE '(^|[| ])devin([| ]|$)|(^|[| ])zcode([| ]|$)|(^|[| ])claude([| ]|$)' <<<"$typesout"; a=$?
has "$splitout" "拆活七步" && has "$splitout" "尺度线" && has "$splitout" "fbig：太大" && has "$splitout" "缺判据" && has "$splitout" "地盘重叠" && has "$splitout" "太碎"; b=$?
[ "$(printf '%s\n' "$splitout" | sed -n '1,/尺度线：/p' | wc -l | tr -d ' ')" -le 16 ]; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "命令·fac types 打类型表、fac split 打七步尺度线并逐件查队列" $?
clnflow

# f3. 排序分不饿死：类型底分低的等满 90 分钟能追平返工，同分先来先上（负向核对：不加等待分，hot 在前，红）
fs="$(python3 - "$H" <<'PY' 2>&1
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import flow
now=time.time()
rows=[{"name":"hot","type":"返工","deps":[],"mtime":now},{"name":"old","type":"主活","deps":[],"mtime":now-3*1800}]
print(" ".join("%s:%s"%(x["name"],x["score"]) for x in flow.sort_specs(rows,now)))
PY
)"
has "$fs" "old:5 hot:5"; ok "排序·每等 30 分钟加 1 分，低分活不被高分活永远压着 $fs" $?

# f3b. 默认不设全厂工位或单项目件数硬上限（6 件不重叠 -> limit=6）；仅显式设 FAC_SEATS=13 时才按份额和闲位算可用位（负向核对：默认被压死到 5 或 11，或显式 FAC_SEATS 时 p0/pfull 不是 13/2，红）
fseat="$(python3 - "$H" <<'PY' 2>&1
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts"); import flow
home=flow.fac_home(); dd=os.path.join(home,"dispatch"); os.makedirs(dd,exist_ok=True)
pp=os.path.join(dd,"projects"); sp=os.path.join(home,"shares")
def rd(p):
    try: return open(p,"rb").read()
    except OSError: return None
op,oshr=rd(pp),rd(sp)
try:
    open(pp,"w").write("/x/pa\n/x/pb\n/x/pc\n/x/pd\n/x/pe\n")
    try: os.unlink(sp)
    except OSError: pass
    os.environ.pop("FAC_SEATS",None); os.environ.pop("FAC_WIDTH",None)
    specs6=[{"name":str(i),"type":"主活","role":"作者","territory":["x%d/**"%i]} for i in range(6)]
    dec_free=flow.width_decision([{"type":"主活","role":"作者","territory":[]}],specs6,9,"/none",project="pa",active_projects={"pa":1,"pb":10})
    os.environ["FAC_SEATS"]="13"
    p0=flow.project_positions("pa",{})
    pbusy=flow.project_positions("pa",{"pb":2,"pc":2})
    pfull=flow.project_positions("pa",{"pb":4,"pc":4,"pd":3})
    specs=[{"name":str(i),"type":"主活","role":"作者","territory":["x%d/**"%i]} for i in range(5)]
    dec=flow.width_decision([{"type":"主活","role":"作者","territory":[]}],specs,0,"/none",cap=5,project="pa",active_projects={"pa":1})
    print("def_seats=%s def_lim=%s def_why=%r p0=%s pbusy=%s pfull=%s limit=%s"%(flow.seat_total({}),dec_free["limit"],dec_free["why"],p0,pbusy,pfull,dec["limit"]))
finally:
    os.environ.pop("FAC_SEATS",None)
    for p,old in ((pp,op),(sp,oshr)):
        if old is None:
            try: os.unlink(p)
            except OSError: pass
        else: open(p,"wb").write(old)
PY
)"
has "$fseat" "def_seats=None" && has "$fseat" "def_lim=6" && has "$fseat" "def_why=''" && has "$fseat" "p0=13" && has "$fseat" "pbusy=9" && has "$fseat" "pfull=2" && has "$fseat" "limit=4"; ok "宽度·默认不设工位/件数/积压硬限速，显式 FAC_SEATS/FAC_WIDTH 才按需加帽 $fseat" $?

# f4. 同波并行：地盘不重叠的两件一起放，重叠的留队；state.json 写 width（负向核对：不做地盘互斥 fa3 也派出，红；不写 width，红）
clnflow
qflow fa1 作者 主活 'app/a/**' ''; qflow fa2 作者 主活 'app/b/**' ''; qflow fa3 作者 主活 'app/a/**' ''
FAC_WIDTH=2 runflow 3; a=$?; J="$(jflow)"
launch_has fa1 && launch_has fa2 && ! launch_has fa3 && has "$J" '地盘和在跑的 fa1 重叠'; b=$?
ws="$(python3 -c 'import json; print(json.dumps(json.load(open(".factory/pump/state.json")).get("width"), ensure_ascii=False, sort_keys=True))' 2>/dev/null)"
has "$ws" '"limit": 2' && has "$ws" '"why": ""'; c=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -qE "fa1|fa2"' 40; w=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $w = 0 ]; ok "派工·宽度内放地盘不重叠的件，重叠件留队并写明，state 记录 width $J $ws" $?
clnflow

# f5. 质量信号一（<30%）：不限宽，三件不重叠作者活全部同波并行派出，并发质量提醒叫醒（且该叫醒不占“等主控处理”刹车名额）（负向核对：按旧规限宽到 2，fb3 派不出，红）
clnflow
mkdir -p _tmp/factory
for i in 1 2 3 4; do printf 't\tv\tbr%s\tenga\tNOT_VERIFIED\n' "$i" >> _tmp/factory/accepts.tsv; done
qflow fb1 作者 主活 'fb/a/**' ''; qflow fb2 作者 主活 'fb/b/**' ''; qflow fb3 作者 主活 'fb/c/**' ''
runflow 3; a=$?; J="$(jflow)"
launch_has fb1 && launch_has fb2 && launch_has fb3; b=$?
ws="$(python3 -c 'import json; print(json.dumps(json.load(open(".factory/pump/state.json")).get("width"), ensure_ascii=False, sort_keys=True))' 2>/dev/null)"
ev="$(cat .factory/pump/events.jsonl 2>/dev/null)"
has "$ws" '"limit": 3' && has "$ws" '"why": ""' && has "$ws" '"quality_level": "warn"' && has "$ev" '质量提醒' && has "$ev" '不限宽' && has "$ev" '必做反思' && has "$ev" 'br1(NOT_VERIFIED)' && has "$ev" '禁止一笔带过'; c=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -qE "fb1|fb2|fb3"' 40; w=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $w = 0 ]; ok "质量信号·验收一次过偏低（<30%）不限宽，三件照常并行并发出质量提醒 $J $ws" $?
clnflow

# f5b. 质量信号二（样本 >=5 且 <20%）：仍不限宽，且在有 weeds.md 时自动排入园丁巡园并发“唤醒园丁”叫醒；冷却期内不重复排（负向核对：不唤醒园丁或重复排，红）
clnflow
mkdir -p _tmp/factory .factory
swbak=""; [ -f _tmp/factory/last-sweep ] && swbak="$(cat _tmp/factory/last-sweep)"; rm -f _tmp/factory/last-sweep
printf '# 草类台账\n' > .factory/weeds.md; commit_factory
for i in 1 2 3 4 5; do printf 't\tv\tbrg%s\tenga\tNOT_VERIFIED\n' "$i" >> _tmp/factory/accepts.tsv; done
qflow fg1 作者 主活 'fg/a/**' ''; qflow fg2 作者 主活 'fg/b/**' ''; qflow fg3 作者 主活 'fg/c/**' ''
runflow 3; a=$?; J="$(jflow)"
launch_has fg1 && launch_has fg2 && launch_has fg3; b=$?
ev="$(cat .factory/pump/events.jsonl 2>/dev/null)"
swcnt="$(find .factory/queue -maxdepth 1 -type d -name 'garden-sweep-q*' 2>/dev/null | wc -l | tr -d ' ')"
swjob="$(find .factory/queue -maxdepth 1 -type d -name 'garden-sweep-q*' 2>/dev/null | head -1)"
has "$ev" '唤醒园丁' && has "$ev" '必做反思' && has "$ev" 'brg1(NOT_VERIFIED)' && [ "$swcnt" = 1 ] && [ -s "$swjob/brief.md" ] && grep -q '^类型：园丁' "$swjob/brief.md" && grep -q '升硬拦' "$swjob/brief.md" && grep -q 'brg1(NOT_VERIFIED)' "$swjob/brief.md"; c=$?
# 冷却期内再跑一步，不重复排队；且质量叫醒不占“等主控处理”刹车名额
rm -rf "$swjob"
runflow 1 >/dev/null 2>&1
swcnt2="$(find .factory/queue -maxdepth 1 -type d -name 'garden-sweep-q*' 2>/dev/null | wc -l | tr -d ' ')"
[ "$swcnt2" = 0 ]; d=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -qE "fg1|fg2|fg3"' 40; w=$?
rm -rf _tmp/wt-fg* _tmp/factory/fg* _tmp/factory/garden-sweep-q*
git worktree prune 2>/dev/null || true
for br in factory/fg1 factory/fg2 factory/fg3; do git branch -qD "$br" 2>/dev/null || true; done
[ -z "$swbak" ] || printf '%s\n' "$swbak" > _tmp/factory/last-sweep
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $w = 0 ]; ok "质量信号·严重偏低（<20%）不限宽，自动唤醒园丁巡园并带冷却去重 $J sw=$swcnt/$swcnt2" $?
clnflow

# f6. 主控待处理积压到 3 件也不刹新活、不发积压提醒；验收与新作者照常并行；FAC_FLOW=off 照常可用（负向核对：按旧规把 fc-main 拦住，红）
clnflow
mkdir -p .factory/queue
printf '%s\told1\n%s\told2\n%s\told3\n' "$(date +%s)" "$(date +%s)" "$(date +%s)" > .factory/queue/ready.tsv
qflow fc-main 作者 主活 'fc/a/**' ''
qflow fc-acc 验收 单件验收 '' ''
runflow 2; a=$?; J="$(jflow)"
launch_has fc-acc && launch_has fc-main && ! has "$J" '等主控处理'; b=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -qE "fc-acc|fc-main"' 40; w=$?
qflow fc-off 作者 主活 'fc/o/**' ''
FAC_FLOW=off runflow 1; d=$?; J2="$(jflow)"
launch_has fc-off; e=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q fc-off' 40; w2=$?
[ $a = 0 ] && [ $b = 0 ] && [ $w = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $w2 = 0 ]; ok "放行·待合并积压 3 件不刹新活也不发积压提醒；FAC_FLOW=off 回旧做法 $J $J2" $?
clnflow

# f6c. 机器保留阈值 + 冷却到期即时入签名：本机默认保留 1 核/2G、远程保留 10% 核/1G，超阈值的活被拦并写明保留阈值，设 0 即跑满；冷却到期签名立刻变化（负向核对：不扣阈值或不扫冷却，红）
fres="$(python3 - "$H" "$CF" <<'PY' 2>&1
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing, dispatch
# 1. place_reserve 默认值与覆盖（显式清空夹具的 FAC_RESERVE_* 测真实默认值）
for k in ("FAC_RESERVE_CPU","FAC_RESERVE_MEM","FAC_LOCAL_RESERVE_CPU","FAC_LOCAL_RESERVE_MEM","FAC_REMOTE_RESERVE_CPU","FAC_REMOTE_RESERVE_MEM"):
    os.environ.pop(k,None)
fl={"cpu":"4","memtot":"16","memfree":"4","loadfree":"2.5","diskfree":"40","inodefree":"80","os":"linux","net":"ok","yieldfree":"ok","cli.enga":"yes"}
fr={"cpu":"8","memtot":"32","memfree":"1.5","loadfree":"8","diskfree":"40","inodefree":"80","os":"linux","net":"ok","yieldfree":"ok","cli.enga":"yes"}
rl=placing.place_reserve("local",fl)
rr=placing.place_reserve("host",fr)
# 本机 2.5 空核 − 1.0 保留 = 1.5 可用 -> 要 2.0 核被拦；设为 0 则通过
ctx={"rules":placing.places_mod.read_rules(),"migrate":{},"policy":{},"denies":set(),"caps":{},"engine":"enga","engine_present":True,"batch_floor":"30","now":time.time(),"origin_kind":"local","relay":False}
req={"cpu":2.0,"mem":1.0,"tools":[],"soft_tools":[],"role":"作者","kind":"worker","engine":"enga"}
ev1=placing.eval_place({"name":"本机","type":"local","conn":"","opts":[]},{"state":"ok","facts":fl},req,ctx,[])
os.environ["FAC_RESERVE_CPU"]="0"; os.environ["FAC_RESERVE_MEM"]="0"
ev2=placing.eval_place({"name":"本机","type":"local","conn":"","opts":[]},{"state":"ok","facts":fl},req,ctx,[])
os.environ.pop("FAC_RESERVE_CPU",None); os.environ.pop("FAC_RESERVE_MEM",None)
# 远程 1.5G 可用内存 − 1.0G 保留 = 0.5G -> 要 1.0G 被拦
ev3=placing.eval_place({"name":"w1","type":"host","conn":"w1","opts":[]},{"state":"ok","facts":fr},{"cpu":1.0,"mem":1.0,"tools":[],"soft_tools":[],"role":"作者","kind":"worker","engine":"enga"},ctx,[])
# 2. 冷却文件从 cooling 变为 expired 时 signature 立刻翻转
cd=os.path.join(sys.argv[2],"cooldown"); os.makedirs(cd,exist_ok=True); cf=os.path.join(cd,"enga")
open(cf,"w").write(str(int(time.time())+300)+" 限流\n"); s1=dispatch.signature([])
open(cf,"w").write(str(int(time.time())-5)+" 限流\n"); s2=dispatch.signature([])
os.unlink(cf)
print("rl=%r rr=%r b1=%s r1=%s b2=%s b3=%s r3=%s sigchg=%s"%(rl,rr,ev1["ok"],any("保留阈值" in x for x in ev1["reasons"]),ev2["ok"],ev3["ok"],any("保留阈值" in x for x in ev3["reasons"]),s1!=s2 and "cd:enga:" in s1 and ":cooling" in s1 and ":expired" in s2))
PY
)"
has "$fres" "rl=(1.0, 2.0)" && has "$fres" "rr=(0.8, 1.0)" && has "$fres" "b1=False r1=True b2=True b3=False r3=True sigchg=True"; ok "资源阈值与冷却触发·本机(1核/2G)与远程(10%/1G)保留阈值拦截生效、设0放行、冷却到期秒级翻签名 $fres" $?

# f6b. 队列里已移走的旧挂起记录自动清掉，不永久占满“等主控处理”刹车上限（负向核对：不清 stale suspended，fc-stale 被“等主控处理到 4 件”拦死，红）
mkdir -p .factory/pump
python3 -c 'import json; json.dump({"suspended": {"old1": {"reason": "x", "hash": "1"}, "old2": {"reason": "x", "hash": "2"}, "old3": {"reason": "x", "hash": "3"}, "old4": {"reason": "x", "hash": "4"}}}, open(".factory/pump/state.json", "w"))'
qflow fc-stale 作者 主活 'fc/s/**' ''
runflow 1; a=$?; J="$(jflow)"
sus_left="$(python3 -c 'import json; print(len(json.load(open(".factory/pump/state.json")).get("suspended") or {}))' 2>/dev/null)"
launch_has fc-stale && [ "$sus_left" = 0 ] && ! has "$J" '等主控处理'; b=$?
waitfor '! ls "$CF/leases" 2>/dev/null | grep -q fc-stale' 40; w=$?
[ $a = 0 ] && [ $b = 0 ] && [ $w = 0 ]; ok "刹车·队列里已移走的旧挂起项自动清理，不再锁死新活 $J left=$sus_left" $?
clnflow

# f7. 选人走 beta 口径，留 0.12 的两条：返工回原作者那家（冷却或 FAC_AVOID 排掉时换）、验收避开作者家、表外类型原词传给 fac next、选不出不硬挑
#     （负向核对：返工没回原作者/冷却不换、验收没避作者、原词没传、选不出硬挑，红）
fe="$(python3 - "$H" <<'PY' 2>&1
import os,sys,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts"); import pump
os.environ["FAC_ENGINES"]="enga engb"; os.environ.pop("FAC_PREFER",None); os.environ.pop("FAC_AVOID",None)
root=tempfile.mkdtemp(); st={"author_engine":{"j":"enga"}}
calls=[]
def pick(r, role, not_engine="", typ="", exclude=(), avoid=(), **kw):   # 工人故障排除、多作者避开、额度和免费降权都走关键字参数
    calls.append((role, not_engine, typ, tuple(exclude), tuple(avoid)))
    return "engb"
pump.pick_engine=pick
out=["rework="+pump.choose_engine(root,"j",{"role":"作者","type":"返工"},st)]
out.append("judge="+pump.choose_engine(root,"j-验收",{"role":"验收","type":"单件验收"},st))
out.append("judgenot="+",".join(calls[-1][4] or ((calls[-1][1],) if calls[-1][1] else ())))
out.append("typename="+pump.choose_engine(root,"n",{"role":"作者","type":"主活","type_raw":"小改"},st))
out.append("typecall="+calls[-1][2])
oc=pump.cooling; pump.cooling=lambda n: n=="enga"
out.append("rewcool="+pump.choose_engine(root,"j",{"role":"作者","type":"返工"},st))
pump.cooling=oc; os.environ["FAC_AVOID"]="enga"
out.append("rewavoid="+pump.choose_engine(root,"j",{"role":"作者","type":"返工"},st))
os.environ.pop("FAC_AVOID",None); pump.pick_engine=lambda *a,**k:""
out.append("none="+(pump.choose_engine(root,"n",{"role":"作者","type":"主活"},st) or "empty"))
print(" ".join(out))
PY
)"
has "$fe" "rework=enga" && has "$fe" "judge=engb" && has "$fe" "judgenot=enga" && has "$fe" "typename=engb" && has "$fe" "typecall=小改" && has "$fe" "rewcool=engb" && has "$fe" "rewavoid=engb" && has "$fe" "none=empty"; ok "选人·返工回原作者（冷却/避开时换），验收避开作者家，表外类型原词传给 fac next，选不出不硬挑 $fe" $?

# f8. 超大拒收、依赖没合不派、类型时限和缺省资源；FAC_FLOW=off 时依赖照旧认 ready（负向核对：61 分照派、ready 依赖在新口径放行，红）
fdisp="$(python3 - "$H" <<'PY' 2>&1
import os,subprocess,sys,tempfile,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import pump,placing,flow
os.environ["FAC_ENGINES"]="enga engb"; os.environ.pop("FAC_FLOW",None); os.environ.pop("FAC_WIDTH",None)
placing.origin_url=lambda root:""; placing.read_leases=lambda: []
pump.placement_check=lambda *a,**k:(True,"",{"name":"本机","type":"local"})
pump.pick_engine=lambda *a,**k:"enga"
launched=[]
pump.launch=lambda root,job,spec,st,children,step_mode=False:(launched.append(job) or True)
tmpd=tempfile.mkdtemp(); root=os.path.join(tmpd,"r"); subprocess.run(["git","clone","-q",os.getcwd(),root],check=True)   # 复制已补齐开工的夹具（含 .factory 与验收 skill），开工闸才放行
os.makedirs(os.path.join(root,".factory","queue"))
os.makedirs(os.path.join(root,"_tmp","factory","receipts"))
open(os.path.join(root,"_tmp","factory","landed.tsv"),"w").write("2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0\n")
open(os.path.join(root,"_tmp","factory","receipts","v2-legacy-ready"),"w").write("VERIFIED\t2026-01-02T00:00:00Z\tfactory-legacy-ready\tenga\tv2\t1\thash\tsha\n")
def q(name,extra=""):
    d=os.path.join(root,".factory","queue",name); os.makedirs(d)
    open(os.path.join(d,"brief.md"),"w",encoding="utf-8").write("角色：作者\n资源：cpu=0.5 mem=1\n地盘：z/%s/**\n%s\n# x\n## 判据\n- 一\n- 二\n"%(name,extra))
q("big","预估：61 分"); q("depB","依赖：depA")
open(os.path.join(root,".factory","queue","ready.tsv"),"w").write("%s\tdepA\n"%time.time())
st=pump.load_state(root); res=pump.dispatch(root,st,step_mode=True,max_n=None)
big_reason=(st.get("suspended",{}).get("big") or {}).get("reason","")
wait_dep=any(x.get("job")=="depB" and "等依赖 depA" in x.get("why","") for x in res[2])
os.environ["FAC_FLOW"]="off"; launched[:]=[]; st=pump.load_state(root); res2=pump.dispatch(root,st,step_mode=True,max_n=None)
off_launched="depB" in launched
bp=os.path.join(root,"offbad.md"); open(bp,"w").write("角色：作者\n类型：nonsense\n# x\n")
offparse=len(pump.parse_brief(bp)["errors"])
os.environ.pop("FAC_FLOW",None)
spec={"type":"小修包","estimate_minutes":10.0}
tsec=pump.run_timeout_seconds(spec)
tdef=pump.run_timeout_seconds({"type":"主活","estimate_minutes":None})
tmain=pump.run_timeout_seconds({"type":"主活","type_written":True,"estimate_minutes":None})
tdoc=pump.run_timeout_seconds({"type":"文档台账","type_written":True,"estimate_minutes":None})
d=os.path.join(root,".factory","queue","small"); os.makedirs(d)
p=os.path.join(d,"brief.md"); open(p,"w").write("角色：作者\n类型：小修包\n# x\n")
sp=pump.parse_brief(p); sp["name"]="small"; eff=pump.effective_brief(root,sp)
resdefault=open(eff,encoding="utf-8").read().splitlines()[0]
d2=os.path.join(root,".factory","queue","plain"); os.makedirs(d2)
p2=os.path.join(d2,"brief.md"); open(p2,"w").write("角色：作者\n# x\n")
sp2=pump.parse_brief(p2); sp2["name"]="plain"; plain=open(pump.effective_brief(root,sp2),encoding="utf-8").read().splitlines()[0]
print("big=%s dep=%s off=%s offparse=%s t=%s tdef=%s tmain=%s tdoc=%s res=%s plain=%s"%(big_reason,wait_dep,off_launched,offparse,tsec,tdef,tmain,tdoc,resdefault,plain))
PY
)"
has "$fdisp" "big=活太大" && has "$fdisp" "dep=True" && has "$fdisp" "off=True" && has "$fdisp" "offparse=0" && has "$fdisp" "t=900" && has "$fdisp" "tdef=1800" && has "$fdisp" "tmain=3600" && has "$fdisp" "tdoc=1200" && has "$fdisp" "res=资源：cpu=1 mem=1" && has "$fdisp" "plain=角色：作者"; ok "尺度·超 60 分拒收先开路，依赖没合不派；类型给时限和缺省资源，全省略照老默认，off 回旧口径 $fdisp" $?

# f9. 任务书“场所：local / 本机”在试放 placement_check 里就必须收窄到本机，不能先选到远程再由 FAC_PLACE_ONLY 盖过 FAC_HOST
fplc="$(python3 - "$H" <<'PY' 2>&1
import os,sys,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts"); import pump,placing,places as places_mod
orig_read=places_mod.read_places; orig_probe=places_mod.probe_all; orig_box=placing.box_rows; orig_base=placing.base_context
places_mod.read_places=lambda: [{"name":"本机","type":"local","conn":"","opts":[]},{"name":"fh","type":"host","conn":"fh","opts":[]}]
seen_rows=[]
def fake_probe(rows,fresh=False,root=""):
    seen_rows.append([r["name"] for r in rows])
    return {(r["name"],r["type"]):{"state":"ok","facts":{"cpu":4,"memtot":8,"memfree":8,"loadfree":4,"diskfree":40,"inodefree":80,"net":"ok","yieldfree":"ok","steal":0,"tools":["enga"]}} for r in rows}
places_mod.probe_all=fake_probe
placing.box_rows=lambda rows,eng: {}
placing.read_leases=lambda: []
root=tempfile.mkdtemp(); d=os.path.join(root,".factory","queue","g1"); os.makedirs(d)
p1=os.path.join(d,"brief.md"); open(p1,"w",encoding="utf-8").write("角色：调研\n类型：园丁\n场所：local\n# x\n")
sp1=pump.parse_brief(p1); sp1["name"]="g1"
ok1,_,sel1=pump.placement_check(root,"g1","enga",sp1)
p2=os.path.join(d,"brief2.md"); open(p2,"w",encoding="utf-8").write("角色：调研\n场所：本机\n# x\n")
sp2=pump.parse_brief(p2); sp2["name"]="g2"
ok2,_,sel2=pump.placement_check(root,"g2","enga",sp2)
print("ok1=%s t1=%s ok2=%s t2=%s rows=%s"%(ok1,(sel1 or {}).get("type"),ok2,(sel2 or {}).get("type"),seen_rows))
PY
)"
has "$fplc" "ok1=True" && has "$fplc" "t1=local" && has "$fplc" "ok2=True" && has "$fplc" "t2=local" && has "$fplc" "rows=[['本机'], ['本机']]" && ! has "$fplc" "'fh'"; ok "放置·任务书 场所：local/本机 试放只看本机不落远程 $fplc" $?
clnflow

# f10. split --graph 环依赖硬拦截：a→b→a 退 2 并打印完整环路；--check-batch 同样拦下（负向核对：漏环或退回 0，红）
mkdir -p "$T/dag-cyc/a" "$T/dag-cyc/b"
printf '角色：作者\n类型：主活\n依赖：b\n地盘：cx/a\n预估：20 分 100 行\n# a\n' > "$T/dag-cyc/a/brief.md"
printf '角色：作者\n类型：主活\n依赖：a\n地盘：cx/b\n预估：20 分 100 行\n# b\n' > "$T/dag-cyc/b/brief.md"
cycout="$(bash "$F" split --graph --dir "$T/dag-cyc" 2>&1)"; cycrc=$?
bash "$F" split --graph --json --dir "$T/dag-cyc" > "$T/dag-cyc.json" 2>&1; cycjrc=$?
cycjson="$(cat "$T/dag-cyc.json")"
python3 - "$T/dag-cyc.json" <<'PYCYC' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert "a -> b -> a" in d.get("cycles", []), d
PYCYC
jc=$?
has "$cycout" "环依赖：a -> b -> a" && ! has "$cycout" "Traceback"; hc=$?
[ "$cycrc" = 2 ] && [ "$cycjrc" = 2 ] && [ "$jc" = 0 ] && [ "$hc" = 0 ]; ok "DAG·a→b→a 环依赖 --graph 退 2 并打印完整环路，--json cycles 带环路也退 2" $?

# f11. split --graph 热点与反事实提速：3 件无业务依赖同占 scripts/fac → 3 件争抢、3 波串行、剥离薄接线有正收益（负向核对：漏报热点、不串行、无正收益建议，红）
for pname in p1 p2 p3; do mkdir -p "$T/dag-hot/$pname"
  printf '角色：作者\n类型：主活\n地盘：scripts/fac\n预估：30 分 100 行\n# %s\n' "$pname" > "$T/dag-hot/$pname/brief.md"; done
bash "$F" split --graph --json --dir "$T/dag-hot" > "$T/dag-hot.json" 2>&1; hotrc=$?
python3 - "$T/dag-hot.json" <<'PYHOT' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
hs = d.get("hotspots") or []
assert any(h.get("file") == "scripts/fac" and h.get("count") == 3 and set(h.get("jobs") or []) == {"p1", "p2", "p3"} for h in hs), hs
assert d.get("waves") == 3, d.get("waves")
assert d.get("max_width") == 1, d.get("max_width")
assert d.get("cycles") == [], d.get("cycles")
sugs = d.get("suggestions") or []
assert any(s.get("file") == "scripts/fac" and s.get("saved_min", 0) > 0 and s.get("pct", 0) > 0 for s in sugs), sugs
PYHOT
hc=$?
hothuman="$(bash "$F" split --graph --dir "$T/dag-hot" 2>&1)"; hhrc=$?
has "$hothuman" '剥离 `scripts/fac`' && has "$hothuman" '提速' && has "$hothuman" 'Wave 3'; hh=$?
[ "$hotrc" = 0 ] && [ "$hc" = 0 ] && [ "$hhrc" = 0 ] && [ "$hh" = 0 ]; ok "DAG·3 件同占 scripts/fac 热点计数 3、模拟 3 波串行，并给出剥离薄接线的正收益提速建议" $?

# f12. split --graph 并行波次：4 件地盘互斥（3 件并行 + 1 件依赖收口）→ 2 波、最大宽度 3、无环无热点（负向核对：把同波互斥件拆波或漏算依赖，红）
for jname in j1 j2 j3; do mkdir -p "$T/dag-wide/$jname"
  printf '角色：作者\n类型：主活\n地盘：wx/%s/**\n预估：30 分 100 行\n# %s\n' "$jname" "$jname" > "$T/dag-wide/$jname/brief.md"; done
mkdir -p "$T/dag-wide/j4"
printf '角色：作者\n类型：主活\n地盘：wx/j4/**\n依赖：j1,j2,j3\n预估：20 分 100 行\n# j4\n' > "$T/dag-wide/j4/brief.md"
bash "$F" split --graph --json --dir "$T/dag-wide" > "$T/dag-wide.json" 2>&1; wide_rc=$?
python3 - "$T/dag-wide.json" <<'PYWIDE' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("waves") == 2, d.get("waves")
assert d.get("max_width") == 3, d.get("max_width")
assert d.get("cycles") == [], d.get("cycles")
assert d.get("hotspots") == [], d.get("hotspots")
assert d.get("speedup") == 2.0, d.get("speedup")
plan = d.get("wave_plan") or []
assert len(plan) == 2 and set(plan[0].get("jobs") or []) == {"j1", "j2", "j3"} and plan[1].get("jobs") == ["j4"], plan
PYWIDE
wc=$?
[ "$wide_rc" = 0 ] && [ "$wc" = 0 ]; ok "DAG·4 件地盘互斥任务书输出 waves=2、max_width=3、cycles=[]、hotspots=[]，3 件同波并行后依赖收口" $?

# f13. split --check-batch 退出码：正常批次退 0 并报通过，环依赖退 2 并打印环路（负向核对：正常也退 2 或环依赖退 0，红）
cbok="$(bash "$F" split --check-batch --dir "$T/dag-wide" 2>&1)"; cbrc=$?
cbcyc="$(bash "$F" split --check-batch --dir "$T/dag-cyc" 2>&1)"; cbcrc=$?
has "$cbok" '批次自检：通过' && has "$cbcyc" '环依赖：a -> b -> a' && [ "$cbrc" = 0 ] && [ "$cbcrc" = 2 ]; ok "check-batch·正常批次退 0 并报通过，环依赖退 2 并打印完整环路" $?

# f14. split 依赖分隔符与 pump.parse_brief 一致：依赖：d1、d2 在 --graph/--check-batch 必拦（退 2）并提示改用英文逗号或空格，正常英文逗号多依赖经 pump.parse_brief 核对一致（负向核对：放过中式分隔符、切分与 pump 不一致，红）
for jname in d1 d2; do mkdir -p "$T/dag-dep-bad/$jname"
  printf '角色：作者\n类型：主活\n地盘：dy/%s/**\n预估：20 分 100 行\n# %s\n' "$jname" "$jname" > "$T/dag-dep-bad/$jname/brief.md"; done
mkdir -p "$T/dag-dep-bad/bad"
printf '角色：作者\n类型：主活\n地盘：dy/bad/**\n依赖：d1、d2\n预估：20 分 100 行\n# bad\n' > "$T/dag-dep-bad/bad/brief.md"
depbad="$(bash "$F" split --check-batch --dir "$T/dag-dep-bad" 2>&1)"; depbadrc=$?
bash "$F" split --graph --json --dir "$T/dag-dep-bad" > "$T/dag-dep-bad.json" 2>&1; depbadjrc=$?
depg="$(bash "$F" split --graph --dir "$T/dag-dep-bad" 2>&1)"; depgrc=$?
python3 - "$T/dag-dep-bad.json" <<'PYDEPJB' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("errors"), d
assert any("请改用英文逗号或空格分隔，否则 fac pump 会挂起" in e for e in d["errors"]), d["errors"]
PYDEPJB
dj=$?
for jname in g1 g2 g3; do mkdir -p "$T/dag-dep-good/$jname"
  printf '角色：作者\n类型：主活\n地盘：dy/%s/**\n预估：20 分 100 行\n# %s\n' "$jname" "$jname" > "$T/dag-dep-good/$jname/brief.md"; done
mkdir -p "$T/dag-dep-good/g4"
printf '角色：作者\n类型：主活\n地盘：dy/g4/**\n依赖：g1,g2,g3\n预估：20 分 100 行\n# g4\n' > "$T/dag-dep-good/g4/brief.md"
bash "$F" split --check-batch --dir "$T/dag-dep-good" > "$T/dag-dep-good.out" 2>&1; depgoodrc=$?
bash "$F" split --graph --json --dir "$T/dag-dep-good" > "$T/dag-dep-good.json" 2>&1; depgoodjrc=$?
depgood="$(cat "$T/dag-dep-good.out")"
python3 - "$T/dag-dep-good" "$T/dag-dep-good.json" "$H" <<'PYDEPGOOD' >/dev/null 2>&1
import json, os, sys
sys.path.insert(0, os.path.join(sys.argv[3], "scripts"))
import pump
d = json.load(open(sys.argv[2], encoding="utf-8"))
flow_deps = {j["name"]: list(j.get("deps") or []) for j in d["jobs"]}
pump_deps = {n: pump.parse_brief(os.path.join(sys.argv[1], n, "brief.md"))["deps"] for n in ("g1", "g2", "g3", "g4")}
assert flow_deps == pump_deps, (flow_deps, pump_deps)
assert flow_deps["g4"] == ["g1", "g2", "g3"], flow_deps
assert d.get("errors") == [], d.get("errors")
PYDEPGOOD
dg=$?
has "$depbad" '依赖写法错误' && has "$depbad" '请改用英文逗号或空格分隔，否则 fac pump 会挂起' && has "$depg" '请改用英文逗号或空格分隔，否则 fac pump 会挂起' && [ "$depbadrc" = 2 ] && [ "$depbadjrc" = 2 ] && [ "$depgrc" = 2 ] && [ "$dj" = 0 ] && has "$depgood" '批次自检：通过' && [ "$depgoodrc" = 0 ] && [ "$depgoodjrc" = 0 ] && [ "$dg" = 0 ]; ok "DAG·依赖分隔符与 pump.parse_brief 一致：依赖：d1、d2 必拦（退 2）并提示用英文逗号或空格，英文逗号多依赖经 pump 核对一致" $?

# f15. split 默认扫描跳过无任务书 inflight 项（a-ci 等检查子道）只统计有真实 brief 的在跑活（负向核对：把 a-ci 当 60 分主活算进 jobs/总工时/最大宽度，红）
rm -rf .factory/queue .factory/pump _tmp/factory/a-real
mkdir -p .factory/pump _tmp/factory/a-real
printf '角色：作者\n类型：主活\n地盘：dz/real/**\n预估：30 分 100 行\n# a-real\n' > _tmp/factory/a-real/brief.md
python3 -c 'import json; json.dump({"inflight": {"a-ci": {"role": "CI", "ci": True}, "a-验收": {"role": "验收"}, "a-real": {"role": "作者"}}}, open(".factory/pump/state.json", "w"))'
bash "$F" split --graph --json > "$T/dag-default.json" 2>&1; defrc=$?
python3 - "$T/dag-default.json" <<'PYDEF' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
names = [j["name"] for j in d.get("jobs") or []]
assert names == ["a-real"], names
assert d.get("total_min") == 30, d.get("total_min")
assert d.get("max_width") == 1, d.get("max_width")
assert d.get("speedup") == 1.0, (d.get("speedup"), names)
PYDEF
dfc=$?
[ "$defrc" = 0 ] && [ "$dfc" = 0 ]; ok "DAG·默认扫描跳过 a-ci 等无 brief 的 inflight 检查子道，只统计有真实任务书的在跑活" $?
rm -rf _tmp/factory/a-real .factory/pump/state.json

# f16. split 热点排除传递依赖：a→b→c 同占 scripts/fac 不误报（负向核对：只排直接依赖，a/c 被报热点，红）
for jname in a b c; do mkdir -p "$T/dag-trans/$jname"; done
printf '角色：作者\n类型：主活\n地盘：scripts/fac\n预估：20 分 100 行\n# a\n' > "$T/dag-trans/a/brief.md"
printf '角色：作者\n类型：主活\n地盘：scripts/fac\n依赖：a\n预估：20 分 100 行\n# b\n' > "$T/dag-trans/b/brief.md"
printf '角色：作者\n类型：主活\n地盘：scripts/fac\n依赖：b\n预估：20 分 100 行\n# c\n' > "$T/dag-trans/c/brief.md"
bash "$F" split --graph --json --dir "$T/dag-trans" > "$T/dag-trans.json" 2>&1; transrc=$?
python3 - "$T/dag-trans.json" <<'PYTRANS' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("hotspots") == [], d.get("hotspots")
assert d.get("cycles") == [], d.get("cycles")
assert d.get("waves") == 3, d.get("waves")
assert d.get("max_width") == 1, d.get("max_width")
PYTRANS
tc=$?
[ "$transrc" = 0 ] && [ "$tc" = 0 ]; ok "DAG·a→b→c 传递依赖同占 scripts/fac 不误报热点（hotspots=[]）" $?

# f17. split --dir 指向单件任务书目录（目录下直接 brief.md）任务名取目录名而不是 brief（负向核对：任务名叫 brief，红）
mkdir -p "$T/myjob"
printf '角色：作者\n类型：主活\n地盘：myjob/**\n预估：20 分 100 行\n# myjob\n' > "$T/myjob/brief.md"
bash "$F" split --graph --json --dir "$T/myjob" > "$T/myjob.json" 2>&1; myrc=$?
python3 - "$T/myjob.json" <<'PYMY' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
names = [j["name"] for j in d.get("jobs") or []]
assert names == ["myjob"], names
assert d.get("cycles") == [], d.get("cycles")
PYMY
myc=$?
[ "$myrc" = 0 ] && [ "$myc" = 0 ]; ok "DAG·--dir 指向单件任务书目录（内含 brief.md）时任务名取目录名 myjob 而不是 brief" $?

# f18. split 依赖存在性：ghost 缺失依赖 --check-batch 退 2 并报“依赖写错”，--graph --json 的 missing_deps 含 ghost；批内前驱与 _tmp/factory 外部依赖放行退 0（负向核对：不查存在性就放过 ghost，红）
rm -rf "$T/dag-ghost" "$T/dag-dep-ok" _tmp/factory/extdep
mkdir -p "$T/dag-ghost/j1" "$T/dag-ghost/j2"
printf '角色：作者\n类型：主活\n地盘：gh/a/**\n预估：20 分 100 行\n# j1\n' > "$T/dag-ghost/j1/brief.md"
printf '角色：作者\n类型：主活\n地盘：gh/b/**\n依赖：ghost\n预估：20 分 100 行\n# j2\n' > "$T/dag-ghost/j2/brief.md"
ghostout="$(bash "$F" split --check-batch --dir "$T/dag-ghost" 2>&1)"; ghostrc=$?
bash "$F" split --graph --json --dir "$T/dag-ghost" > "$T/dag-ghost.json" 2>&1; ghostjrc=$?
ghosthuman="$(bash "$F" split --graph --dir "$T/dag-ghost" 2>&1)"; ghosthrc=$?
python3 - "$T/dag-ghost.json" <<'PYGHOST' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
md = d.get("missing_deps")
assert isinstance(md, list) and any(isinstance(x, dict) and x.get("dep") == "ghost" and x.get("job") == "j2" for x in md), md
PYGHOST
fg=$?
has "$ghostout" '依赖写错：ghost 不在本批任务、队列、在跑活或结果目录里' && has "$ghosthuman" '依赖写错：ghost 不在本批任务、队列、在跑活或结果目录里' && [ "$ghostrc" = 2 ] && [ "$ghostjrc" = 2 ] && [ "$ghosthrc" = 2 ] && [ "$fg" = 0 ]; a=$?
mkdir -p "$T/dag-dep-ok/j1" "$T/dag-dep-ok/j2" "$T/dag-dep-ok/j3" _tmp/factory/extdep
printf '角色：作者\n类型：主活\n地盘：ok1/**\n预估：20 分 100 行\n# j1\n' > "$T/dag-dep-ok/j1/brief.md"
printf '角色：作者\n类型：主活\n地盘：ok2/**\n依赖：j1\n预估：20 分 100 行\n# j2\n' > "$T/dag-dep-ok/j2/brief.md"
printf '角色：作者\n类型：主活\n地盘：ok3/**\n依赖：extdep\n预估：20 分 100 行\n# j3\n' > "$T/dag-dep-ok/j3/brief.md"
bash "$F" split --check-batch --dir "$T/dag-dep-ok" > "$T/dag-dep-ok.out" 2>&1; okdeprc=$?
bash "$F" split --graph --json --dir "$T/dag-dep-ok" > "$T/dag-dep-ok.json" 2>&1; okdepjrc=$?
okdepout="$(cat "$T/dag-dep-ok.out")"
python3 - "$T/dag-dep-ok.json" <<'PYDEPOK' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("missing_deps") == [], d.get("missing_deps")
PYDEPOK
fok=$?
has "$okdepout" '批次自检：通过' && [ "$okdeprc" = 0 ] && [ "$okdepjrc" = 0 ] && [ "$fok" = 0 ]; b=$?
rm -rf _tmp/factory/extdep
[ $a = 0 ] && [ $b = 0 ]; ok "DAG·依赖存在性：ghost 缺失依赖 --check-batch 退 2 报“依赖写错：ghost 不在本批任务、队列、在跑活或结果目录里”，--graph --json missing_deps 含 ghost；同批前驱与 _tmp/factory 外部依赖放行退 0" $?

# f19. fac split 旧用法兼容：位置参数（要点）照旧打印七步拆活指南退 0；未识别选项 --no-such-opt 仍退 2（负向核对：把位置参数当未知选项退 2，或放过未知选项，红）
spguide="$(bash "$F" split 要点 2>&1)"; spguidrc=$?
spbad="$(bash "$F" split --no-such-opt 2>&1)"; spbadrc=$?
has "$spguide" '拆活七步' && has "$spguide" '尺度线' && has "$spbad" '不认识的参数' && [ "$spguidrc" = 0 ] && [ "$spbadrc" = 2 ]; ok "命令·fac split 位置参数（要点）照旧打印七步拆活指南退 0，--no-such-opt 仍报未知选项退 2" $?

# f20. F1 回归：split 换层复用 pump.parse_brief：标题/空行之后的“依赖：ghost”照 pump 同一口径读到并拦缺失依赖；
#      半角冒号“依赖: j1”报头部全角冒号错误；--check-batch 均退 2 并明确输出原因（负向核对：自写头部解析漏掉标题后的依赖或放过半角冒号，红）
rm -rf "$T/dag-f20-late" "$T/dag-f20-colon"
mkdir -p "$T/dag-f20-late/j1" "$T/dag-f20-late/j2"
printf '角色：作者\n类型：主活\n地盘：f20a/**\n预估：20 分 100 行\n# j1\n' > "$T/dag-f20-late/j1/brief.md"
printf '角色：作者\n类型：主活\n地盘：f20b/**\n预估：20 分 100 行\n\n# j2\n\n依赖：ghost\n' > "$T/dag-f20-late/j2/brief.md"
lateout="$(bash "$F" split --check-batch --dir "$T/dag-f20-late" 2>&1)"; laterc=$?
bash "$F" split --graph --json --dir "$T/dag-f20-late" > "$T/dag-f20-late.json" 2>&1; latejrc=$?
python3 - "$T/dag-f20-late.json" <<'PYF20A' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert any(x.get("job") == "j2" and x.get("dep") == "ghost" for x in d.get("missing_deps") or []), d.get("missing_deps")
PYF20A
latejson=$?
mkdir -p "$T/dag-f20-colon/j1" "$T/dag-f20-colon/j2"
printf '角色：作者\n类型：主活\n地盘：f20c/**\n预估：20 分 100 行\n# j1\n' > "$T/dag-f20-colon/j1/brief.md"
printf '角色：作者\n类型：主活\n地盘：f20d/**\n依赖: j1\n预估：20 分 100 行\n# j2\n' > "$T/dag-f20-colon/j2/brief.md"
colonout="$(bash "$F" split --check-batch --dir "$T/dag-f20-colon" 2>&1)"; colonrc=$?
bash "$F" split --graph --json --dir "$T/dag-f20-colon" > "$T/dag-f20-colon.json" 2>&1; colonjrc=$?
python3 - "$T/dag-f20-colon.json" <<'PYF20B' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
he = d.get("header_errors") or d.get("invalid_deps") or []
assert any("全角冒号" in str(x) for x in he), (he, d.get("errors"))
PYF20B
colonjson=$?
has "$lateout" '依赖写错：ghost' && has "$colonout" '全角冒号' && ! has "$colonout" 'Traceback' && [ "$laterc" = 2 ] && [ "$latejrc" = 2 ] && [ "$latejson" = 0 ] && [ "$colonrc" = 2 ] && [ "$colonjrc" = 2 ] && [ "$colonjson" = 0 ]; ok "DAG·F1 换层复用 pump.parse_brief：标题/空行后的依赖：ghost 读到并拦缺失依赖，依赖: j1 报头部全角冒号错误，--check-batch 均退 2" $?

# f21. F2 回归：split 默认扫描 inflight 只跳过 kind=ci 或真的找不到任务书的项；不按活名后缀 -ci/-审查/-验收/-走查 误杀作者活，
#      _tmp/factory/legit-ci/brief.md（角色：作者）照常计入 jobs；检查类角色按 brief 的 role 排除（负向核对：按名字后缀跳过 legit-ci 或把无 brief 的 a-ci 算进去，红）
rm -rf .factory/queue .factory/pump _tmp/factory/legit-ci _tmp/factory/real-review
mkdir -p .factory/pump _tmp/factory/legit-ci _tmp/factory/real-review
printf '角色：作者\n类型：主活\n地盘：f21/legit/**\n预估：25 分 100 行\n# legit-ci\n' > _tmp/factory/legit-ci/brief.md
printf '角色：审查\n类型：单件验收\n地盘：f21/review/**\n预估：15 分 50 行\n# real-review\n' > _tmp/factory/real-review/brief.md
python3 -c 'import json; json.dump({"inflight": {"a-ci": {"role": "CI"}, "legit-ci": {"role": "作者"}, "real-review": {"role": "审查"}}}, open(".factory/pump/state.json", "w"))'
bash "$F" split --graph --json > "$T/dag-f21.json" 2>&1; f21rc=$?
python3 - "$T/dag-f21.json" <<'PYF21' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
names = [j["name"] for j in d.get("jobs") or []]
assert names == ["legit-ci"], names
assert d.get("total_min") == 25, d.get("total_min")
assert d.get("max_width") == 1, d.get("max_width")
PYF21
f21py=$?
[ "$f21rc" = 0 ] && [ "$f21py" = 0 ]; ok "DAG·F2 默认扫描 inflight 只跳过 kind=ci 或无任务书的项；有真实 brief（角色：作者）的 legit-ci 照常计入 jobs，不按 -ci 后缀误杀，审查角色按 brief role 排除" $?
rm -rf _tmp/factory/legit-ci _tmp/factory/real-review .factory/pump/state.json

# f22. F3 回归：缺失依赖严格对齐 pump.scan_queue 队列布局：.factory/queue/ghost 空目录、.factory/queue/ghost2.md 顶层散文件都不算队列任务，
#      依赖 ghost/ghost2 的任务书 --check-batch 退 2 报“依赖写错”，只有 .factory/queue/real/brief.md 才放行退 0；默认扫描队列同样不把空目录/散文件当任务（负向核对：认空目录或顶层散文件，红）
rm -rf .factory/queue .factory/pump _tmp/factory/ghost _tmp/factory/ghost2 _tmp/factory/real "$T/dag-f22-ghost" "$T/dag-f22-ghost2" "$T/dag-f22-real"
mkdir -p .factory/queue/ghost
printf '# 顶层散文件，不是队列任务\n' > .factory/queue/ghost2.md
mkdir -p "$T/dag-f22-ghost/job"
printf '角色：作者\n类型：主活\n地盘：f22g/**\n依赖：ghost\n预估：20 分 100 行\n# job\n' > "$T/dag-f22-ghost/job/brief.md"
gout="$(bash "$F" split --check-batch --dir "$T/dag-f22-ghost" 2>&1)"; grc=$?
mkdir -p "$T/dag-f22-ghost2/job"
printf '角色：作者\n类型：主活\n地盘：f22h/**\n依赖：ghost2\n预估：20 分 100 行\n# job\n' > "$T/dag-f22-ghost2/job/brief.md"
hout="$(bash "$F" split --check-batch --dir "$T/dag-f22-ghost2" 2>&1)"; hrc=$?
mkdir -p .factory/queue/real
printf '角色：作者\n类型：主活\n地盘：f22r/**\n预估：20 分 100 行\n# real\n' > .factory/queue/real/brief.md
mkdir -p "$T/dag-f22-real/job"
printf '角色：作者\n类型：主活\n地盘：f22i/**\n依赖：real\n预估：20 分 100 行\n# job\n' > "$T/dag-f22-real/job/brief.md"
rout="$(bash "$F" split --check-batch --dir "$T/dag-f22-real" 2>&1)"; rrc=$?
bash "$F" split --graph --json > "$T/dag-f22-default.json" 2>&1; f22defrc=$?
python3 - "$T/dag-f22-default.json" <<'PYF22D' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
names = [j["name"] for j in d.get("jobs") or []]
assert names == ["real"], names
PYF22D
f22def=$?
has "$gout" '依赖写错：ghost' && has "$hout" '依赖写错：ghost2' && has "$rout" '批次自检：通过' && [ "$grc" = 2 ] && [ "$hrc" = 2 ] && [ "$rrc" = 0 ] && [ "$f22defrc" = 0 ] && [ "$f22def" = 0 ]; ok "DAG·F3 依赖存在性对齐 pump.scan_queue：空目录 queue/ghost 和散文件 queue/ghost2.md 都不算队列任务（退 2 报依赖写错），真实 queue/real/brief.md 放行退 0，默认扫描只认 <名>/brief.md" $?
rm -rf .factory/queue/ghost .factory/queue/ghost2.md .factory/queue/real .factory/queue

# f23. E1 默认开启的作者任务书拆活硬闸与并行冲突预警（FAC_FLOW 默认开，不关硬闸）
clnflow
e1b() { local n="$1"; rm -rf "_tmp/factory/$n"; mkdir -p "_tmp/factory/$n"; cat > "_tmp/factory/$n/brief.md"; }

# ① 缺 地盘：退 2、不进队列、不留空目录，说清精确改动和为何禁止无地盘派活
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n预估：25 分 200 行\n\n# x\n' | e1b e1noland
o="$(bash "$F" add e1noland 2>&1)"; r=$?
has "$o" '缺 地盘' && has "$o" '精确改动' && has "$o" '不许无地盘派活' && [ "$r" = 2 ] && [ ! -e .factory/queue/e1noland ]; a=$?
ok "E1 硬闸①·缺 地盘：退 2 不进队列、不留空目录，说清写精确改动目录/文件与为何禁止无地盘派活" $a

# ② 缺 预估 或缺行数：都退 2，提示写法
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/noest/**\n\n# x\n' | e1b e1noest
o="$(bash "$F" add e1noest 2>&1)"; r=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/nolines/**\n预估：25 分\n\n# x\n' | e1b e1nolines
o2="$(bash "$F" add e1nolines 2>&1)"; r2=$?
has "$o" '预估：25 分 200 行' && has "$o2" '预估：25 分 200 行' && [ "$r" = 2 ] && [ "$r2" = 2 ] && [ ! -e .factory/queue/e1noest ] && [ ! -e .factory/queue/e1nolines ]; a=$?
ok "E1 硬闸②·缺 预估 或缺行数：退 2 不进队列，提示写成 预估：25 分 200 行" $a

# ③ 预估 30 分 800 行（超 600）退 2，提示 fac split --graph
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/big/**\n预估：30 分 800 行\n\n# x\n' | e1b e1big
o="$(bash "$F" add e1big 2>&1)"; r=$?
has "$o" '800' && has "$o" 'FAC_SPLIT_MAX_LINES' && has "$o" 'fac split --graph' && has "$o" '绕过：任务过大' && [ "$r" = 2 ] && [ ! -e .factory/queue/e1big ]; a=$?
ok "E1 硬闸③·体量超线：预估 30 分 800 行（>600）退 2，提示按 fac split --graph 拆或头部绕过并记账" $a

# ④ 地盘列 11 项（>10）退 2，提示 fac split --graph
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/p1/** e1/p2/** e1/p3/** e1/p4/** e1/p5/** e1/p6/** e1/p7/** e1/p8/** e1/p9/** e1/p10/** e1/p11/**\n预估：25 分 100 行\n\n# x\n' | e1b e1many
o="$(bash "$F" add e1many 2>&1)"; r=$?
has "$o" '11' && has "$o" 'FAC_SPLIT_MAX_SCOPES' && has "$o" 'fac split --graph' && [ "$r" = 2 ] && [ ! -e .factory/queue/e1many ]; a=$?
ok "E1 硬闸④·地盘列 11 项（>10）：退 2 不进队列，提示按 fac split --graph 拆" $a

# ⑤ 头部写 绕过：任务过大 <理由> 放行并写入 bypass.tsv（绝不静默放行）
rm -f _tmp/factory/bypass.tsv
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/over/**\n预估：30 分 800 行\n绕过：任务过大 协议迁移原子改\n\n# x\n' | e1b e1bypass
o="$(bash "$F" add e1bypass 2>&1)"; r=$?
grep -q $'\t任务过大\te1bypass\t协议迁移原子改$' _tmp/factory/bypass.tsv 2>/dev/null && has "$o" '已记账绕闸：任务过大' && has "$o" '已放进队列：e1bypass' && [ "$r" = 0 ] && [ -f .factory/queue/e1bypass/brief.md ]; a=$?
ok "E1 硬闸⑤·头部写 绕过：任务过大 协议迁移原子改：放行入队并记入 _tmp/factory/bypass.tsv（不静默放行）" $a

# ⑥ 类型：返工 / 急：是 线上故障 / FAC_SPLIT_GATE=off 都放行；标题 # 返工： 与已有提交的工作树也按返工放行
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n类型：返工\n\n# x\n' | e1b e1rework
o="$(bash "$F" add e1rework 2>&1)"; r=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n急：是 线上故障\n\n# x\n' | e1b e1urg
o2="$(bash "$F" add e1urg 2>&1)"; r2=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n\n# x\n' | e1b e1off
o3="$(FAC_SPLIT_GATE=off bash "$F" add e1off 2>&1)"; r3=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n\n# 返工：修一处\n' | e1b e1title
o4="$(bash "$F" add e1title 2>&1)"; r4=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n工作树：_tmp/wt-x\n\n# x\n' | e1b e1wt
o5="$(bash "$F" add e1wt 2>&1)"; r5=$?
[ "$r" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && [ "$r4" = 0 ] && [ "$r5" = 0 ] && [ -f .factory/queue/e1rework/brief.md ] && [ -f .factory/queue/e1urg/brief.md ] && [ -f .factory/queue/e1off/brief.md ] && [ -f .factory/queue/e1title/brief.md ] && [ -f .factory/queue/e1wt/brief.md ]; a=$?
[ "$a" = 0 ] || { echo "--E1 豁免 r=$r/$r2/$r3/$r4/$r5--"; printf '%s\n' "$o" "$o2" "$o3" "$o4" "$o5" | cut -c1-400; }
ok "E1 硬闸⑥·豁免：类型：返工、急：是 线上故障、FAC_SPLIT_GATE=off 都放行；# 返工： 标题和已有提交的工作树也算返工放行" $a

# ⑦ 并行冲突预警：两个地盘重叠且未写 依赖： 的作者活入队打印【并行冲突预警】点名活与路径；写上 依赖： 不再预警；inflight 同样比对
rm -rf .factory/queue/e1* _tmp/factory/e1*
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/conf/**\n预估：20 分 100 行\n\n# x\n' | e1b e1c1
bash "$F" add e1c1 >/dev/null 2>&1; r1=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/conf/**\n预估：20 分 100 行\n\n# x\n' | e1b e1c2
o="$(bash "$F" add e1c2 2>&1)"; r2=$?
has "$o" '【并行冲突预警】' && has "$o" 'e1c1' && has "$o" 'e1/conf/**' && has "$o" '假冲突请抽末端薄接线或拆文件解耦' && has "$o" '依赖：e1c1' && has "$o" 'fac split --graph' && [ "$r2" = 0 ] && [ -f .factory/queue/e1c2/brief.md ]; a=$?
rm -rf .factory/queue/e1c2 _tmp/factory/e1c2
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/conf/**\n依赖：e1c1\n预估：20 分 100 行\n\n# x\n' | e1b e1c3
o2="$(bash "$F" add e1c3 2>&1)"; r3=$?
! has "$o2" '【并行冲突预警】' && [ "$r3" = 0 ] && [ -f .factory/queue/e1c3/brief.md ]; b=$?
rm -rf .factory/queue/e1c* _tmp/factory/e1c* _tmp/factory/e1i1 _tmp/factory/e1i2
mkdir -p .factory/pump _tmp/factory/e1i1
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/inflight/**\n预估：20 分 100 行\n\n# x\n' > _tmp/factory/e1i1/brief.md
python3 -c 'import json; json.dump({"inflight":{"e1i1":{"role":"作者","started":1}}}, open(".factory/pump/state.json","w"))'
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/inflight/**\n预估：20 分 100 行\n\n# x\n' | e1b e1i2
o3="$(bash "$F" add e1i2 2>&1)"; r4=$?
has "$o3" '【并行冲突预警】' && has "$o3" 'e1i1' && has "$o3" 'e1/inflight/**' && [ "$r4" = 0 ]; c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--E1 冲突 a=$a b=$b c=$c--"; printf '%s\n' "$o" "$o2" "$o3" | cut -c1-400; }
ok "E1 并行冲突预警⑦·地盘重叠且未写依赖入队打【并行冲突预警】点名活与重叠路径并给改法；写上 依赖 后不再预警；state.json inflight 的作者活同样参与比对" $r
rm -rf .factory/queue/e1* _tmp/factory/e1* _tmp/factory/bypass.tsv

clnflow

# f24. 项目 .factory/config 里的 FAC_SPLIT_GATE=off 与 FAC_SPLIT_MAX_LINES=80 通过 places.PROJECT_KEYS 导出生效：
#      FAC_SPLIT_GATE=off 时缺 地盘/预估 的作者任务书也能入队；FAC_SPLIT_MAX_LINES=80 时 120 行被拦、60 行放行
#      （负向核对：把两个键从 PROJECT_KEYS 拿掉，fac 不导出，gateoff 被拒 2、cfgmax 按默认 600 放行，a/b 红）
orig_cfg="$(cat .factory/config)"
printf 'FAC_UI=no\nFAC_SPLIT_GATE=off\n' > .factory/config; commit_factory
e1b f24off <<'B'
角色：作者
引擎：enga 自检
资源：cpu=0.5 mem=1

# 项目配置关闸
B
o1="$(bash "$F" add f24off 2>&1)"; r1=$?
[ "$r1" = 0 ] && [ -f .factory/queue/f24off/brief.md ] && ! has "$o1" '机器级的键'; a=$?
rm -rf .factory/queue/f24off
printf 'FAC_UI=no\nFAC_SPLIT_MAX_LINES=80\n' > .factory/config; commit_factory
e1b f24over <<'B'
角色：作者
引擎：enga 自检
资源：cpu=0.5 mem=1
地盘：f24/over/**
预估：25 分 120 行

# 超配置线
B
o2="$(bash "$F" add f24over 2>&1)"; r2=$?
has "$o2" '120 行超过上限 80 行' && has "$o2" 'FAC_SPLIT_MAX_LINES' && [ "$r2" = 2 ] && [ ! -e .factory/queue/f24over ]; b=$?
e1b f24ok <<'B'
角色：作者
引擎：enga 自检
资源：cpu=0.5 mem=1
地盘：f24/ok/**
预估：25 分 60 行

# 配置线内
B
o3="$(bash "$F" add f24ok 2>&1)"; r3=$?
[ "$r3" = 0 ] && [ -f .factory/queue/f24ok/brief.md ]; c=$?
rm -rf .factory/queue/f24ok
printf '%s\n' "$orig_cfg" > .factory/config; commit_factory
rm -rf _tmp/factory/f24off _tmp/factory/f24over _tmp/factory/f24ok
[ "$a$b$c" = 000 ]; r=$?
[ $r = 0 ] || { echo "--f24 a=$a b=$b c=$c--"; printf '%s\n' "$o1" "$o2" "$o3" | cut -c1-400; }
ok "项目 .factory/config 的 FAC_SPLIT_GATE=off 与 FAC_SPLIT_MAX_LINES=80 经 PROJECT_KEYS 生效（关闸放行缺地盘、80 行拦 120 行放 60 行） $a$b$c" $r

# f25. places.PROJECT_KEYS 归属 FAC_BATCH_FLAKE_RERUN/FAC_BATCH_FLAKE_MAX，项目配置能导出；
#      flow.split_exempt_reason 复用 start.SELF_JOBS（改 start.SELF_JOBS 立即生效），start.py 缺失才回退原元组
#      （负向核对：flow 自己写死元组，改 start.SELF_JOBS 不生效，c 红）
f25="$(python3 - "$H" "$T" <<'PYF25' 2>&1
import os, subprocess, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import places, flow, start
for k in ("FAC_BATCH_FLAKE_RERUN", "FAC_BATCH_FLAKE_MAX"):
    assert k in places.PROJECT_KEYS, k
    assert places.key_class(k) == "project" and places.project_key(k) is True, (k, places.key_class(k))
root = tempfile.mkdtemp(dir=T)
os.makedirs(os.path.join(root, ".factory"))
open(os.path.join(root, ".factory", "config"), "w", encoding="utf-8").write(
    "FAC_BATCH_FLAKE_RERUN=0\nFAC_BATCH_FLAKE_MAX=1\nFAC_SPLIT_GATE=off\nFAC_SPLIT_MAX_LINES=80\n")
keys = ("FAC_BATCH_FLAKE_RERUN", "FAC_BATCH_FLAKE_MAX", "FAC_SPLIT_GATE", "FAC_SPLIT_MAX_LINES")
saved = {k: os.environ.pop(k, None) for k in keys}
old_home = os.environ.get("FAC_HOME")
os.environ["FAC_HOME"] = tempfile.mkdtemp(dir=T)
try:
    places.load_env_config(root)
    assert os.environ.get("FAC_BATCH_FLAKE_RERUN") == "0", os.environ.get("FAC_BATCH_FLAKE_RERUN")
    assert os.environ.get("FAC_BATCH_FLAKE_MAX") == "1", os.environ.get("FAC_BATCH_FLAKE_MAX")
    assert os.environ.get("FAC_SPLIT_GATE") == "off", os.environ.get("FAC_SPLIT_GATE")
    assert os.environ.get("FAC_SPLIT_MAX_LINES") == "80", os.environ.get("FAC_SPLIT_MAX_LINES")
finally:
    for k, v in saved.items():
        if v is None: os.environ.pop(k, None)
        else: os.environ[k] = v
    if old_home is None: os.environ.pop("FAC_HOME", None)
    else: os.environ["FAC_HOME"] = old_home
orig = start.SELF_JOBS
try:
    start.SELF_JOBS = tuple(orig) + ("f25-custom-self",)
    why = flow.split_exempt_reason(root, "f25-custom-self", {"role": "作者"}, env={})
    assert why == "开工自用", why
finally:
    start.SELF_JOBS = orig
assert flow.split_exempt_reason(root, "verifier", {"role": "作者"}, env={}) == "开工自用"
assert flow.split_exempt_reason(root, "f25-custom-self", {"role": "作者"}, env={}) == ""
code = ("import sys\n"
        "sys.path.insert(0, %r)\n"
        "sys.modules['start'] = None\n"
        "import flow\n"
        "assert flow.split_exempt_reason(%r, 'verifier', {'role': '作者'}, env={}) == '开工自用'\n"
        "print('F25FALLBACKOK')\n") % (os.path.join(H, "scripts"), root)
p = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True)
assert p.returncode == 0 and "F25FALLBACKOK" in p.stdout, (p.returncode, p.stdout, p.stderr)
print("F25OK")
PYF25
)"
has "$f25" F25OK; a=$?
[ "$a" = 0 ] || { echo "--f25--"; printf '%s\n' "$f25" | tail -15; }
ok "PROJECT_KEYS 归属 FAC_BATCH_FLAKE_RERUN/FAC_BATCH_FLAKE_MAX 且项目配置导出；flow.split_exempt_reason 复用 start.SELF_JOBS（改名单立即生效，start 缺失回退原元组） $a" "$a"

# f26. quota.list_engines() 环境变量没设 FAC_ENGINES 时回退读 $FAC_HOME/config 的 FAC_ENGINES（按逗号/空格拆、去重）；
#      环境变量显式设空串仍返回 []（不读 config）；显式非空环境变量盖过 config（负向核对：去掉 config 回退，a 红）
f26h="$T/qlhome"; rm -rf "$f26h"; mkdir -p "$f26h"
printf 'FAC_ENGINES=enga, engb enga\n' > "$f26h/config"
ql1="$(env -u FAC_ENGINES FAC_HOME="$f26h" python3 - "$H" <<'PYQ'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import quota
print(" ".join(quota.list_engines()))
PYQ
)"
[ "$ql1" = "enga engb" ]; a=$?
ql2="$(env -u FAC_ENGINES FAC_HOME="$f26h" FAC_ENGINES="" python3 - "$H" <<'PYQ'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import quota
print(len(quota.list_engines()))
PYQ
)"
[ "$ql2" = 0 ]; b=$?
ql3="$(env FAC_HOME="$f26h" FAC_ENGINES="onlyone" python3 - "$H" <<'PYQ'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import quota
print(" ".join(quota.list_engines()))
PYQ
)"
[ "$ql3" = "onlyone" ]; c=$?
[ "$a$b$c" = 000 ]; r=$?
[ $r = 0 ] || { echo "--f26 a=$a b=$b c=$c ql=$ql1/$ql2/$ql3--"; }
ok "quota.list_engines：未设 FAC_ENGINES 回退读 \$FAC_HOME/config 并拆分去重；显式空串返回 []；显式非空盖过 config $a$b$c" $r

# f27. #181 拆活硬闸覆盖设计岗 + FAC_SPLIT_ALLOW_BYPASS=off 禁绕闸 + 低估防呆软提醒
clnflow
# ① 角色：设计 缺地盘、缺预估行数、超行数上限、超地盘上限均退 2 拦截；补齐后放行并参与并行冲突预警；角色：调研 仍豁免
printf '角色：设计\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n预估：25 分 200 行\n\n# d1\n' | e1b d1noland
od1="$(bash "$F" add d1noland 2>&1)"; rd1=$?
printf '角色：设计\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：design/d1/**\n预估：25 分\n\n# d2\n' | e1b d1nolines
od2="$(bash "$F" add d1nolines 2>&1)"; rd2=$?
printf '角色：设计\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：design/d1/**\n预估：30 分 800 行\n\n# d3\n' | e1b d1big
od3="$(bash "$F" add d1big 2>&1)"; rd3=$?
printf '角色：设计\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：design/d1/**\n预估：25 分 200 行\n\n# d4\n' | e1b d1ok
od4="$(bash "$F" add d1ok 2>&1)"; rd4=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：design/d1/**\n预估：25 分 200 行\n\n# a-vs-d\n' | e1b d1conf
od5="$(bash "$F" add d1conf 2>&1)"; rd5=$?
printf '角色：调研\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n\n# r1\n' | e1b r1ok
od6="$(bash "$F" add r1ok 2>&1)"; rd6=$?
[ "$rd1" = 2 ] && has "$od1" '缺 地盘' && has "$od1" '设计任务书' && [ ! -e .factory/queue/d1noland ] \
  && [ "$rd2" = 2 ] && has "$od2" '预估：25 分 200 行' && [ ! -e .factory/queue/d1nolines ] \
  && [ "$rd3" = 2 ] && has "$od3" '800' && has "$od3" 'FAC_SPLIT_MAX_LINES' && [ ! -e .factory/queue/d1big ] \
  && [ "$rd4" = 0 ] && [ -f .factory/queue/d1ok/brief.md ] \
  && [ "$rd5" = 0 ] && has "$od5" '【并行冲突预警】' && has "$od5" 'd1ok' \
  && [ "$rd6" = 0 ] && [ -f .factory/queue/r1ok/brief.md ]; a=$?
[ "$a" = 0 ] || { echo "--f27-design r=$rd1/$rd2/$rd3/$rd4/$rd5/$rd6--"; printf '%s\n' "$od1" "$od2" "$od3" "$od4" "$od5" "$od6" | cut -c1-300; }
ok "#181 拆活硬闸覆盖设计岗：角色：设计 缺地盘/缺预估行数/超上限均退 2 拒收，补齐后入队并与作者活联动【并行冲突预警】；角色：调研仍豁免" $a
rm -rf .factory/queue/d1* .factory/queue/r1* _tmp/factory/d1* _tmp/factory/r1*

# ② FAC_SPLIT_ALLOW_BYPASS fail-closed：off/0/false/no 及任意拼错非空值（disable/typo 等）均禁止 绕过：任务过大 放行且不写 bypass.tsv；未设或 on/1/true/yes 放行并记账
rm -f _tmp/factory/bypass.tsv
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：e1/nobyp/**\n预估：30 分 800 行\n绕过：任务过大 协议迁移原子改\n\n# x\n' | e1b f27nobyp
b_bad=""
for val in off 0 false no; do
  ob="$(FAC_SPLIT_ALLOW_BYPASS="$val" bash "$F" add f27nobyp 2>&1)"; rb=$?
  if [ "$rb" != 2 ] || ! has "$ob" 'FAC_SPLIT_ALLOW_BYPASS=off' || [ -e .factory/queue/f27nobyp ]; then
    b_bad="$b_bad [$val:rc=$rb]"
  fi
done
for val in disable typo nope; do
  ob="$(FAC_SPLIT_ALLOW_BYPASS="$val" bash "$F" add f27nobyp 2>&1)"; rb=$?
  if [ "$rb" != 2 ] || ! has "$ob" "FAC_SPLIT_ALLOW_BYPASS=$val" || ! has "$ob" 'fail-closed' || [ -e .factory/queue/f27nobyp ]; then
    b_bad="$b_bad [$val:rc=$rb]"
  fi
done
[ ! -s _tmp/factory/bypass.tsv ]; b_nobyp=$?
orig_cfg27="$(cat .factory/config)"
printf 'FAC_UI=no\nFAC_SPLIT_ALLOW_BYPASS=off\n' > .factory/config; commit_factory
ob_cfg="$(bash "$F" add f27nobyp 2>&1)"; rb_cfg=$?
[ "$rb_cfg" = 2 ] && has "$ob_cfg" 'FAC_SPLIT_ALLOW_BYPASS=off' && ! has "$ob_cfg" '机器级的键' && [ ! -e .factory/queue/f27nobyp ]; b_cfg=$?
printf '%s\n' "$orig_cfg27" > .factory/config; commit_factory
for val in on 1 true yes; do
  rm -rf .factory/queue/f27nobyp _tmp/factory/bypass.tsv
  ob_ok="$(FAC_SPLIT_ALLOW_BYPASS="$val" bash "$F" add f27nobyp 2>&1)"; rb_ok=$?
  if [ "$rb_ok" != 0 ] || [ ! -f .factory/queue/f27nobyp/brief.md ]; then
    b_bad="$b_bad [allow:$val:rc=$rb_ok]"
  fi
done
rm -rf .factory/queue/f27nobyp _tmp/factory/bypass.tsv
ob_on="$(bash "$F" add f27nobyp 2>&1)"; rb_on=$?
[ "$rb_on" = 0 ] && [ -f .factory/queue/f27nobyp/brief.md ] && grep -q $'\t任务过大\tf27nobyp\t协议迁移原子改$' _tmp/factory/bypass.tsv 2>/dev/null; b_on=$?
[ -z "$b_bad" ] && [ "$b_nobyp$b_cfg$b_on" = 000 ]; b=$?
[ "$b" = 0 ] || { echo "--f27-bypass bad=$b_bad nobyp=$b_nobyp cfg=$b_cfg($rb_cfg) on=$b_on($rb_on)--"; printf '%s\n' "$ob_cfg" "$ob_on" | cut -c1-300; }
ok "#181 FAC_SPLIT_ALLOW_BYPASS fail-closed：off/0/false/no 及 disable/typo 等非法非空值（含项目 .factory/config）均禁止头部 绕过：任务过大 放行且不记 bypass.tsv；未设或 on/1/true/yes 放行并记账" $b
rm -rf .factory/queue/f27* _tmp/factory/f27* _tmp/factory/bypass.tsv

# ③ 低估防呆软提醒：支持基于仓库根展开目录（scripts/）与 glob 通配（src/**/*.py）并跳过 _tmp/node_modules/__pycache__，未落盘字面文件仍按 1 计，越界/绝对路径安全忽略；纯文档、小目录或 >=100 行不误报
mkdir -p f27dir/scripts/__pycache__ f27dir/scripts/_tmp f27dir/src/sub/deep f27dir/src/node_modules f27dir/tiny/_tmp
printf 'x = 1\n' > f27dir/scripts/s1.py; printf 'x = 2\n' > f27dir/scripts/s2.py; printf 'x = 3\n' > f27dir/scripts/s3.py; printf 'x = 4\n' > f27dir/scripts/s4.py
printf 'junk\n' > f27dir/scripts/__pycache__/c.pyc; printf 'junk\n' > f27dir/scripts/_tmp/t.py
printf 'x = 1\n' > f27dir/src/a.py; printf 'x = 2\n' > f27dir/src/sub/b.py; printf 'x = 3\n' > f27dir/src/sub/deep/c.py; printf 'x = 4\n' > f27dir/src/d.py
printf 'junk\n' > f27dir/src/node_modules/e.py; printf '# doc\n' > f27dir/src/README.md
printf 'x = 1\n' > f27dir/tiny/t1.py; printf 'x = 2\n' > f27dir/tiny/t2.py; printf '# doc\n' > f27dir/tiny/m1.md; printf '# doc\n' > f27dir/tiny/m2.md; printf '# doc\n' > f27dir/tiny/m3.md; printf 'tmp\n' > f27dir/tiny/_tmp/x1.py; printf 'tmp\n' > f27dir/tiny/_tmp/x2.py
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：scripts/new1.py scripts/new2.py scripts/new3.py scripts/new4.py\n预估：20 分 40 行\n\n# low\n' | e1b f27low
ol1="$(bash "$F" add f27low 2>&1)"; rl1=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：f27dir/scripts/\n预估：20 分 40 行\n\n# lowdir\n' | e1b f27lowdir
ol_dir="$(bash "$F" add f27lowdir 2>&1)"; rl_dir=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：f27dir/src/**/*.py\n预估：20 分 40 行\n\n# lowglob\n' | e1b f27lowglob
ol_glob="$(bash "$F" add f27lowglob 2>&1)"; rl_glob=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：f27dir/tiny/\n预估：20 分 40 行\n\n# tiny\n' | e1b f27tiny
ol_tiny="$(bash "$F" add f27tiny 2>&1)"; rl_tiny=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：/etc/passwd ../e1.py ../../e2.py ../e3.py a/../../e4.py bad[z-a].py\n预估：20 分 40 行\n\n# safe\n' | e1b f27safe
ol_safe="$(bash "$F" add f27safe 2>&1)"; rl_safe=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：docs/a.md docs/b.md docs/c.md docs/d.md\n预估：20 分 40 行\n\n# doc\n' | e1b f27doc
ol2="$(bash "$F" add f27doc 2>&1)"; rl2=$?
printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：f27dir/scripts/\n预估：25 分 120 行\n\n# normal\n' | e1b f27norm
ol3="$(bash "$F" add f27norm 2>&1)"; rl3=$?
[ "$rl1" = 0 ] && has "$ol1" '【预估偏低提醒】' && [ -f .factory/queue/f27low/brief.md ] \
  && [ "$rl_dir" = 0 ] && has "$ol_dir" '【预估偏低提醒】' && has "$ol_dir" '覆盖 4 个非文档代码文件' \
  && [ "$rl_glob" = 0 ] && has "$ol_glob" '【预估偏低提醒】' && has "$ol_glob" '覆盖 4 个非文档代码文件' \
  && [ "$rl_tiny" = 0 ] && ! has "$ol_tiny" '【预估偏低提醒】' \
  && [ "$rl_safe" = 0 ] && ! has "$ol_safe" '【预估偏低提醒】' && ! has "$ol_safe" 'Traceback' \
  && [ "$rl2" = 0 ] && ! has "$ol2" '【预估偏低提醒】' \
  && [ "$rl3" = 0 ] && ! has "$ol3" '【预估偏低提醒】'; c=$?
[ "$c" = 0 ] || { echo "--f27-low r=$rl1/$rl_dir/$rl_glob/$rl_tiny/$rl_safe/$rl2/$rl3--"; printf '%s\n' "$ol1" "$ol_dir" "$ol_glob" "$ol_tiny" "$ol_safe" "$ol2" "$ol3" | cut -c1-300; }
ok "#181 低估防呆软提醒：展开目录（f27dir/scripts/）与 glob（f27dir/src/**/*.py）精确按 4 个去重代码文件触发【预估偏低提醒】，跳过 _tmp/node_modules/__pycache__，新建字面文件按 1 计，越界/绝对路径安全忽略，小目录/纯文档/>=100 行不误报" $c
rm -rf f27dir .factory/queue/f27* _tmp/factory/f27*
clnflow

# fCG. 隐性符号耦合（函数级）：替身模块记下每次调用；只认 1 跳直接边、路径归一、去重查询、总预算、auto_init 严格真值、没探成留真实原因
# （负向核对：depth 缺省不是 1、2 跳或 nodes 凑成直接边、行号粘进 symbol、每个任务对重复查、空串 FAC_CODEGRAPH_AUTO_INIT 自动建索引、没探成原因留空，红）
fCGdir="$T/fcg"; rm -rf "$fCGdir"; mkdir -p "$fCGdir/cgmod" "$fCGdir/bin" "$fCGdir/dag/a" "$fCGdir/dag/b" "$fCGdir/dag/c"
cat > "$fCGdir/cgmod/codegraph.py" <<'PY'
import json, os, time
def _v(env, k, d=""):
    e = dict(os.environ); e.update({str(a): str(b) for a, b in (env or {}).items()}); return e.get(k, d)
def _log(kind, **kw):
    with open(os.environ["FCG_LOG"], "a") as f: f.write(json.dumps([kind, kw], ensure_ascii=False) + "\n")
def status(root, wt=None, *, timeout_s=3.0, env=None):
    _log("status", timeout_s=timeout_s)
    if _v(env, "FCG_MODE") == "none": return {"ok": False, "provider": "none", "fresh": False, "complete": False, "degraded_reason": "未检测到 codegraph CLI：请安装 codegraph 或设置 FAC_CODEGRAPH_BIN；当前使用内置基线"}
    return {"ok": True, "provider": "codegraph", "fresh": True, "complete": True, "degraded_reason": ""}
def ensure_worktree_index(root, wt=None, *, timeout_s=5.0, auto_init=False, env=None):
    _log("ensure", auto_init=auto_init); return {"ok": True, "provider": "codegraph"}
def impact(root, targets, *, depth=2, repos=(), wt=None, timeout_s=5.0, env=None):
    _log("impact", targets=list(targets), depth=depth, timeout_s=timeout_s)
    time.sleep(float(_v(env, "FCG_SLEEP", "0") or 0))
    m = _v(env, "FCG_MODE")
    if m == "impactexc": raise RuntimeError("boom")
    if m == "impactfail": return {"ok": False, "provider": "none", "fresh": False, "complete": False, "degraded_reason": "codegraph impact 失败/超时：command timed out"}
    if m == "stale": return {"ok": True, "provider": "codegraph", "fresh": False, "complete": False, "degraded_reason": "索引提交号缺失，新鲜度无法证明", "edges": []}
    with open(_v(env, "FCG_EDGES")) as f: edges = json.load(f)
    return {"ok": True, "provider": "codegraph", "fresh": True, "complete": True, "degraded_reason": "", "edges": edges,
            "nodes": [{"path": "scripts/b.py", "line": 1, "symbol": "bar"}]}
PY
cat > "$fCGdir/bin/codegraph" <<'PY'
#!/usr/bin/env python3
# 假 codegraph CLI：照 scripts/codegraph.py 认的输出给（status/impact 带 indexedCommit，才证明得了新鲜）
import json, os, subprocess, sys
a = sys.argv[1:]
with open(os.environ["FCG_LOG"], "a") as f: f.write(json.dumps(a) + "\n")
head = subprocess.run(["git", "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL).stdout.decode("utf-8", "replace").strip()
if a[:1] == ["status"]:
    if os.environ.get("FCG_MODE") == "statusfail": sys.stderr.write("boom"); sys.exit(1)
    print(json.dumps({"ok": True, "indexedCommit": head, "complete": True}))
elif a[:1] == ["sync"]:
    sys.exit(0)
elif a[:1] == ["init"]:
    os.makedirs(".codegraph", exist_ok=True)   # 真实 v1.6.7 CLI 的 init -y --local-only . 会建出 .codegraph/
    sys.exit(0)
elif a[:1] == ["impact"]:
    if os.environ.get("FCG_MODE") == "impactfail": sys.stderr.write("command timed out"); sys.exit(124)
    with open(os.environ["FCG_EDGES"]) as f: print(json.dumps({"ok": True, "indexedCommit": head, "edges": json.load(f)}))
else:
    sys.exit(2)
PY
chmod +x "$fCGdir/bin/codegraph"
for fCGn in a b c; do printf '角色：作者\n类型：主活\n地盘：scripts/%s.py\n# %s\n\n## 判据\n- 一\n- 二\n' "$fCGn" "$fCGn" > "$fCGdir/dag/$fCGn/brief.md"; done   # 别用 n：那是 ok() 的计数器
fCGout="$(FCG_LOG="$fCGdir/log" FCG_EDGES="$fCGdir/edges.json" python3 - "$H" "$fCGdir" <<'PY' 2>&1
import json, os, sys
root, fcg = os.getcwd(), sys.argv[2]
LOG, EDGES = os.environ["FCG_LOG"], os.environ["FCG_EDGES"]
sys.path.insert(0, fcg + "/cgmod"); import codegraph  # 先缓存替身，flow 里延迟 import 拿到的就是它
sys.path.insert(0, sys.argv[1] + "/scripts"); import flow
def calls(kind):
    if not os.path.exists(LOG): return []
    return [kw for k, kw in (json.loads(x) for x in open(LOG, encoding="utf-8")) if k == kind]
def reset(edges=()):
    open(LOG, "w").close(); json.dump(list(edges), open(EDGES, "w"))
def probe(specs, edges=(), depth=None, **env):
    reset(edges); return flow.symbol_coupling_probe(root, specs, env=env, depth=depth)
def need(name, cond, detail=""):
    if not cond: raise AssertionError(name + "：" + str(detail)[:600])
    print("过 " + name)
ON = {"FAC_CODEGRAPH": "codegraph"}
A = {"job": "a", "territory": ["scripts/a.py"], "deps": []}
B = {"job": "b", "territory": ["scripts/b.py"], "deps": []}
C = {"job": "c", "territory": ["scripts/c.py"], "deps": []}
w = lambda r: [(x["a"], x["b"], x["from_file"], x["to_file"], x["symbol"]) for x in r["warnings"]]

r = probe([A, B], ["scripts/a.py::foo -> scripts/b.py::bar"], **ON)
need("1 跳直接边", w(r) == [("a", "b", "scripts/a.py", "scripts/b.py", "bar")], w(r))
need("impact 缺省 depth=1", [c["depth"] for c in calls("impact")] == [1, 1], calls("impact"))
r = probe([A, B], ["scripts/b.py:9 bar -> scripts/a.py:3 foo"], **ON)
need("反方向的边算 b -> a", w(r) == [("b", "a", "scripts/b.py", "scripts/a.py", "foo")], w(r))

r = probe([A, B], ["scripts/a.py:12 run -> scripts/b.py:7 bar"], **ON)
need("「路径:行 符号」：行号不粘进 symbol", w(r) == [("a", "b", "scripts/a.py", "scripts/b.py", "bar")], w(r))
r = probe([A, B], [{"caller": "scripts/a.py:3 run", "callee": "scripts/b.py:9 calc"}], **ON)
need("字典 caller/callee", w(r) == [("a", "b", "scripts/a.py", "scripts/b.py", "calc")], w(r))
r = probe([A, B], [{"from": {"path": "scripts/a.py", "line": 3, "symbol": "run"}, "to": {"path": "scripts/b.py", "symbol": "calc"}}], **ON)
need("字典 from/to 里再套位置字典", w(r) == [("a", "b", "scripts/a.py", "scripts/b.py", "calc")], w(r))
r = probe([A, B], ["%s/scripts/a.py:5 f -> %s/scripts/b.py:6 g" % (root, root)], **ON)
need("绝对路径折成仓库相对", w(r) == [("a", "b", "scripts/a.py", "scripts/b.py", "g")], w(r))
r = probe([A, B], ["../outside/a.py:1 f -> scripts/b.py:2 g", "/etc/passwd -> scripts/b.py:2 g"], **ON)
need("出了仓库根的路径不要", w(r) == [], w(r))

two = ["scripts/a.py::foo -> scripts/mid.py::mid", "scripts/mid.py::mid -> scripts/b.py::bar"]
r = probe([A, B], two, **ON); need("2 跳不伪报成 a -> b 直接边，nodes 里只有一头的也不拿来凑", w(r) == [] and r["graph"]["degraded_reason"] == "", w(r))
r = probe([A, B], two, depth=2, **ON); need("调用方给了 depth=2 也只认直接边", w(r) == [] and [c["depth"] for c in calls("impact")] == [2, 2], (w(r), calls("impact")))
r = probe([A, B], ["scripts/a.py -> scripts/b.py"], **ON); need("没符号名的边也认，symbol 留空", w(r) == [("a", "b", "scripts/a.py", "scripts/b.py", "")], w(r))
r = probe([A, B, C, {"job": "d", "territory": ["scripts/d.py"], "deps": []}], [], **ON)
imp = calls("impact")
need("4 件只查 4 次（每个唯一地盘集一次），不是 N*(N-1)", len(imp) == 4 and len({tuple(c["targets"]) for c in imp}) == 4, imp)
need("探完 0 条：原因留空", r["warnings"] == [] and r["graph"]["degraded_reason"] == "" and r["graph"]["provider"] == "codegraph", r["graph"])
r = probe([dict(A, deps=["b"]), B], [], **ON); need("有直接依赖的任务对不查，一次 impact 都不发", w(r) == [] and calls("impact") == [] and calls("ensure") == [], calls("impact"))
r = probe([A, dict(B, territory=["scripts/**"])], [], **ON)
need("地盘重叠的任务对不查，一次 impact 都不发", w(r) == [] and calls("impact") == [], calls("impact"))
reset(["scripts/a.py::foo -> scripts/b.py::bar"])
lst = flow.symbol_coupling_warnings(root, [A, B], env=ON)
need("symbol_coupling_warnings 只给列表，每条带 a/b/from_file/to_file/symbol", lst == [{"a": "a", "b": "b", "from_file": "scripts/a.py", "to_file": "scripts/b.py", "symbol": "bar", "detail": "codegraph impact: a -> b"}], lst)

for val, want in ((None, False), ("", False), ("off", False), ("maybe", False), ("on", True), ("1", True), ("yes", True), ("TRUE", True), (" On ", True)):
    e = dict(ON); e.pop("FAC_CODEGRAPH_AUTO_INIT", None)
    if val is not None: e["FAC_CODEGRAPH_AUTO_INIT"] = val
    probe([A, B], [], **e); got = [c["auto_init"] for c in calls("ensure")]
    need("auto_init %r -> %s" % (val, want), got == [want], got)

reset(); r = flow.symbol_coupling_probe(root, [A, B, C], env=dict(ON, FCG_SLEEP="0.4"), timeout_s=0.5)
imp = calls("impact")
need("总预算 0.5s：每组睡 0.4s，查不满 3 组就停并写明原因", len(imp) < 3 and "预算" in r["graph"]["degraded_reason"], (len(imp), r["graph"]["degraded_reason"]))
probe([A, B], [], **dict(ON, FAC_CODEGRAPH_TIMEOUT_S="abc")); st = calls("status")[0]["timeout_s"]
need("FAC_CODEGRAPH_TIMEOUT_S 解析不了回 3.0", 0 < st <= 3.0, st)

for name, env, word in (("off", {"FAC_CODEGRAPH": "off"}, "FAC_CODEGRAPH=off"), ("未装 CLI", dict(ON, FCG_MODE="none"), "未检测到 codegraph CLI"),
                        ("impact 失败", dict(ON, FCG_MODE="impactfail"), "codegraph impact 失败"), ("impact 抛异常", dict(ON, FCG_MODE="impactexc"), "RuntimeError"),
                        ("索引不新鲜", dict(ON, FCG_MODE="stale"), "索引提交号缺失")):
    r = probe([A, B], [], **env)
    need("没探成留真实原因：" + name, w(r) == [] and word in r["graph"]["degraded_reason"], r["graph"])
    if name in ("off", "未装 CLI"): need("关着或没装 CLI 就不去查 impact：" + name, calls("impact") == [], calls("impact"))
print("ALL_OK")
PY
)"
echo "$fCGout" | tail -9
has "$fCGout" "ALL_OK" && fCGok=0 || fCGok=1
[ "$fCGok" = 0 ]; ok "fCG 隐性符号耦合（函数）：只认 1 跳直接边（双向、2 跳不伪报）、真实边格式与绝对路径归一、行号不粘进符号、每地盘只查一次、总预算、auto_init 严格真值、没探成留真实原因" $fCGok

# fCG2. 命令级：真 scripts/codegraph.py + 假 codegraph CLI，每次调用单独核退出码（负向核对：不带 --graph 多印一段、没探成印「无」或 JSON 原因留空、空串 FAC_CODEGRAPH_AUTO_INIT 去建索引、退出码不单独核，红）
git -C "$fCGdir" init -q "$fCGdir/repo" && git -C "$fCGdir/repo" commit -q --allow-empty -m init
fCGout="$(FCG_LOG="$fCGdir/log" FCG_EDGES="$fCGdir/edges.json" python3 - "$H" "$fCGdir" <<'PY' 2>&1
import json, os, shutil, subprocess, sys
H, fcg = sys.argv[1], sys.argv[2]
repo, dag, LOG, EDGES = fcg + "/repo", fcg + "/dag", os.environ["FCG_LOG"], os.environ["FCG_EDGES"]
def need(name, cond, detail=""):
    if not cond: raise AssertionError(name + "：" + str(detail)[:600])
    print("过 " + name)
def cli(args, edges=(), mode="ok", path=None, **extra):
    shutil.rmtree(repo + "/_tmp", ignore_errors=True); shutil.rmtree(repo + "/.codegraph", ignore_errors=True); open(LOG, "w").close(); json.dump(list(edges), open(EDGES, "w"))
    env = {k: v for k, v in os.environ.items() if not k.startswith("FAC_CODEGRAPH")}
    env.setdefault("FAC_CODEGRAPH", "codegraph")   # 夹具仓库太小，auto 会落到 Tier 3 不探测；要探的用例显式点名 codegraph
    env.update({"FCG_MODE": mode, "PATH": (fcg + "/bin:" + os.environ["PATH"]) if path is None else path}); env.update(extra)
    p = subprocess.run([sys.executable, H + "/scripts/flow.py", "split"] + args, cwd=repo, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL)
    return p.returncode, p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")
def logs():
    return [json.loads(x) for x in open(LOG, encoding="utf-8")] if os.path.exists(LOG) else []
edge = ["scripts/a.py:12 run -> scripts/b.py:7 bar"]
NONE = "隐性符号耦合预警：无"

rc, out, err = cli(["--check-batch", "--dir", dag], edge)
need("不带 --graph 的人类输出退 0、整段不印", rc == 0 and "隐性符号耦合预警" not in out, (rc, out[-400:], err[-300:]))
rc, out, err = cli(["--json", "--dir", dag], edge); j = json.loads(out[out.find("{"):])
need("不带 --graph 的 JSON 退 0、没有 graph 和预警两个键", rc == 0 and "symbol_coupling_warnings" not in j and "graph" not in j, (rc, sorted(j)))
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge); j = json.loads(out[out.find("{"):])
need("--graph --json 退 0：预警带仓库相对路径和纯符号名", rc == 0 and [(x["a"], x["b"], x["from_file"], x["to_file"], x["symbol"]) for x in j["symbol_coupling_warnings"]] == [("a", "b", "scripts/a.py", "scripts/b.py", "bar")], (rc, out[-500:], err[-300:]))
need("--graph --json：探成了 provider=codegraph、原因留空", j["graph"]["provider"] == "codegraph" and j["graph"]["degraded_reason"] == "" and j["graph"]["fresh"] is True, j["graph"])
imp = [x for x in logs() if x[:1] == ["impact"]]
need("命令行走真 codegraph.py：3 件查 3 次（每个唯一地盘一次）、都是 --depth 1 且 -f <路径> --json <basename>", len(imp) == 3 and [x[1:3] for x in imp] == [["--depth", "1"]] * 3 and sorted(x[4] for x in imp if len(x) >= 7 and x[3] == "-f" and x[5] == "--json" and x[6] == os.path.basename(x[4])) == ["scripts/a.py", "scripts/b.py", "scripts/c.py"], logs())
rc, out, err = cli(["--graph", "--dir", dag], edge)
need("--graph 人类输出退 0：印出 a -> b 的边", rc == 0 and "a -> b：scripts/a.py -> scripts/b.py (bar)" in out and "未探测" not in out and "没查完" not in out, (rc, out[-400:]))
rc, out, err = cli(["--graph", "--dir", dag], [])
need("--graph 探完 0 条才印「无」", rc == 0 and NONE in out, (rc, out[-300:]))
rc, out, err = cli(["--graph", "--dir", dag], edge, FAC_CODEGRAPH="off")
rc2, out2, err2 = cli(["--graph", "--json", "--dir", dag], edge, FAC_CODEGRAPH="off"); j = json.loads(out2[out2.find("{"):])
need("FAC_CODEGRAPH=off 退 0：印「未探测（FAC_CODEGRAPH=off）」、不印「无」，JSON 原因相同", rc == 0 and rc2 == 0 and "隐性符号耦合预警：未探测（FAC_CODEGRAPH=off）" in out and NONE not in out and j["graph"]["degraded_reason"] == "FAC_CODEGRAPH=off" and j["symbol_coupling_warnings"] == [], (rc, rc2, out[-300:], j.get("graph")))
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge, FAC_CODEGRAPH="auto"); j = json.loads(out[out.find("{"):])
need("auto 下小仓库落 Tier 3：不探测，原因写明怎么开", rc == 0 and "Tier 3" in j["graph"]["degraded_reason"] and j["graph"]["provider"] == "none" and not [x for x in logs() if x[:1] == ["impact"]], (rc, j.get("graph")))
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge, FAC_CODEGRAPH_BIN=fcg + "/no-such-codegraph"); j = json.loads(out[out.find("{"):])
need("没装 CLI 退 0：人类那趟和 JSON 都留安装提示，不去查 impact", rc == 0 and "codegraph CLI" in j["graph"]["degraded_reason"] and not [x for x in logs() if x[:1] == ["impact"]], (rc, j.get("graph"), logs()))
rc, out, err = cli(["--graph", "--dir", dag], edge, FAC_CODEGRAPH_BIN=fcg + "/no-such-codegraph")
need("没装 CLI 的人类输出印「未探测（…）」", rc == 0 and "隐性符号耦合预警：未探测（" in out and NONE not in out, (rc, out[-300:]))
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge, mode="impactfail"); j = json.loads(out[out.find("{"):])
need("impact 失败退 0：JSON 原因带着 impact 失败的原文", rc == 0 and "codegraph impact 失败/超时" in j["graph"]["degraded_reason"] and j["graph"]["provider"] == "codegraph", (rc, j.get("graph")))
rc, out, err = cli(["--graph", "--dir", dag], edge, mode="impactfail")
need("impact 失败的人类输出印「未探测（…）」、不印「无」", rc == 0 and "隐性符号耦合预警：未探测（codegraph impact 失败/超时" in out and NONE not in out, (rc, out[-300:]))
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge, FAC_CODEGRAPH_AUTO_INIT="")
need("FAC_CODEGRAPH_AUTO_INIT=（空串）退 0：不去建索引（没有 sync）", rc == 0 and not [x for x in logs() if x[:1] == ["sync"]] and os.path.isdir(repo + "/.codegraph") is False, (rc, logs()))
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge, FAC_CODEGRAPH_AUTO_INIT="on")
need("对照：写 on 才自动建索引（有 sync）", rc == 0 and [x for x in logs() if x[:1] == ["sync"]] == [["sync"]], (rc, logs(), out[-300:]))
# v0.17：本机全局授权（有效的 <FAC_HOME>/codegraph-configured）后空串自动允许建索引；明写 off 仍拦（负向核对：flow._cg_auto_init 改回只认显式 on，授权那条红）
home = fcg + "/fachome"; os.makedirs(home, exist_ok=True)
with open(home + "/codegraph-configured", "w", encoding="utf-8") as f: f.write("configured_at: 2026-01-01T00:00:00Z\nscope: global\nmcp_installed: true\nbin: %s/bin/codegraph\n" % fcg)
built = lambda: [x[:1] for x in logs() if x[:1] in (["init"], ["sync"])]
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge, FAC_CODEGRAPH_AUTO_INIT="", FAC_HOME=home); j = json.loads(out[out.find("{"):])
need("本机全局授权后 FAC_CODEGRAPH_AUTO_INIT=（空串）自动允许：跑了 init 再 sync、建出 .codegraph、退 0 且探得出边", rc == 0 and built() == [["init"], ["sync"]] and os.path.isdir(repo + "/.codegraph") and [(x["a"], x["b"]) for x in j["symbol_coupling_warnings"]] == [("a", "b")], (rc, built(), os.path.isdir(repo + "/.codegraph"), out[-300:]))
rc, out, err = cli(["--graph", "--json", "--dir", dag], edge, FAC_CODEGRAPH_AUTO_INIT="off", FAC_HOME=home)
need("对照：全局授权下明写 off 仍不建索引（没有 init/sync、没有 .codegraph），探测照常退 0", rc == 0 and built() == [] and not os.path.exists(repo + "/.codegraph"), (rc, built()))
rc, out, err = cli(["--graph", "--dir", "/nonexistent"])
need("对照：退出码不是 0 的照样单独核（目录不存在退 2）", rc == 2 and "没有这个任务书目录" in out + err, (rc, out, err))
print("ALL_OK")
PY
)"
echo "$fCGout" | tail -9
has "$fCGout" "ALL_OK" && fCGok=0 || fCGok=1
[ "$fCGok" = 0 ]; ok "fCG2 隐性符号耦合（命令）：不带 --graph 零多余行；带 --graph 探完才印「无」，off/没装 CLI/impact 失败印「未探测（…）」且 JSON 留真实原因；空串 FAC_CODEGRAPH_AUTO_INIT 不建索引，本机全局授权（有效 codegraph-configured）后空串自动 init+sync 建索引、明写 off 仍拦；每次调用单独核退出码" $fCGok
rm -rf "$fCGdir"

# fCG3. 回归 1：write_ref_context 第二轮删旧只读参考（空内容/命中敏感词），父目录不可写返回非空 reason（chmod 555，验证完立刻恢复 755）；
#        scripts/fac 在 provider == "none" 与 ensure_worktree_index 返回 ok=False 两条降级路径均向 stderr 打出【代码图谱】只读参考文件未写入
# （负向核对：不删旧文件、删不掉 reason 为空、ensure ok=False 分支不走 _report_ref，红）
fCR="$T/cg3"; rm -rf "$fCR"; mkdir -p "$fCR/wt"
git -C "$fCR/wt" init -q
fCRout="$(python3 - "$H" "$fCR" <<'PY' 2>&1
import os, stat, subprocess, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, H + "/scripts")
import codegraph_brief as cb
def need(name, cond, detail=""):
    if not cond: raise AssertionError(name + "：" + str(detail)[:600])
    print("过 " + name)
root = wt = base + "/wt"
data = {"status_res": {"provider": "codegraph", "fresh": True, "complete": True, "covered_files": ["scripts/a.py"]}}
r = cb.write_ref_context(root, wt, data, max_lines=200, max_bytes=16384)
path = os.path.join(wt, "_ref", "codegraph-context.md")
need("第一轮落盘只读参考", r.get("written") is True and os.path.isfile(path) and not os.path.islink(path), r)
need("落盘文件是只读 0444", stat.S_IMODE(os.stat(path).st_mode) == 0o444, oct(stat.S_IMODE(os.stat(path).st_mode)))
r2 = cb.write_ref_context(root, wt, {}, max_lines=200, max_bytes=16384)
need("第二轮空内容删掉旧文件", r2.get("written") is False and not os.path.lexists(path), (r2, os.path.lexists(path)))
r = cb.write_ref_context(root, wt, data, max_lines=200, max_bytes=16384)
need("再落盘对照组", r.get("written") is True and os.path.lexists(path), r)
bad = {"status_res": {"provider": "codegraph", "fresh": True, "complete": True, "note": "API_KEY=secret123"}}
r3 = cb.write_ref_context(root, wt, bad, max_lines=200, max_bytes=16384)
need("第二轮命中敏感词整份丢弃并删旧文件", r3.get("dropped") is True and not os.path.lexists(path) and "旧文件没删掉" not in str(r3.get("reason")), (r3, os.path.lexists(path)))
r = cb.write_ref_context(root, wt, data, max_lines=200, max_bytes=16384)
refdir = os.path.join(wt, "_ref")
need("不可写用例前旧文件就位", r.get("written") is True and os.path.lexists(path), r)
try:
    os.chmod(refdir, 0o555)
    r4 = cb.write_ref_context(root, wt, {}, max_lines=200, max_bytes=16384)
finally:
    os.chmod(refdir, 0o755)
why = str(r4.get("reason") or "")
need("父目录不可写时删不掉旧文件且返回非空 reason", r4.get("written") is False and os.path.lexists(path) and why and "旧文件没删掉" in why, (r4, why))
fac_src = open(H + "/scripts/fac", encoding="utf-8").read().splitlines()
mark = "python3 - \"$HERE\" \"$ROOT\" \"$wt\" \"$role\" \"$BASE\" <<'PY' || true"
si = next((i for i, l in enumerate(fac_src) if l.strip() == mark), -1)
need("找得到 scripts/fac 里的代码图谱注入段", si >= 0, mark)
ei = next((j for j in range(si + 1, len(fac_src)) if fac_src[j].strip() == "PY"), -1)
need("找得到注入段结尾", ei > si, ei)
snippet = base + "/fac-cg.py"
with open(snippet, "w", encoding="utf-8") as f: f.write("\n".join(fac_src[si + 1:ei]) + "\n")
mod_none = base + "/modnone"; mod_ens = base + "/modens"; os.makedirs(mod_none); os.makedirs(mod_ens)
with open(mod_none + "/codegraph.py", "w", encoding="utf-8") as f:
    f.write("def status(root, wt=None, **kw): return {'ok': True, 'provider': 'none', 'fresh': False, 'complete': False, 'degraded_reason': '没有可用后端'}\n")
with open(mod_ens + "/codegraph.py", "w", encoding="utf-8") as f:
    f.write("def status(root, wt=None, **kw): return {'ok': True, 'provider': 'codegraph', 'fresh': True, 'complete': True, 'degraded_reason': ''}\ndef ensure_worktree_index(root, wt=None, **kw): return {'ok': False, 'provider': 'codegraph', 'degraded_reason': '索引还没建好'}\n")
for md in (mod_none, mod_ens):   # 注入段开头会 sys.path.insert(0, here)，假 codegraph 放进给的 here 目录，其余模块软链真的
    for nm in ("codegraph_brief.py", "placing.py", "sanitize.py"):
        os.symlink(os.path.join(H, "scripts", nm), os.path.join(md, nm))
def run_fac_snippet(moddir):
    if os.path.isdir(refdir): os.chmod(refdir, 0o755)
    rw = cb.write_ref_context(root, wt, data, max_lines=200, max_bytes=16384)
    assert rw.get("written") is True, rw
    os.chmod(refdir, 0o555)
    env = dict(os.environ)
    env["FAC_CODEGRAPH"] = "codegraph"
    env.pop("FAC_CODEGRAPH_BRIEF", None)
    env["PYTHONPATH"] = moddir + os.pathsep + H + "/scripts"
    try:
        p = subprocess.run([sys.executable, snippet, moddir, root, wt, "作者", "main"],
                           cwd=root, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL)
    finally:
        os.chmod(refdir, 0o755)
    return p.returncode, p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")
rc, out, err = run_fac_snippet(mod_none)
need("fac provider==none 分支 stderr 报未写入原因", rc == 0 and "【代码图谱】只读参考文件未写入：no_data；旧文件没删掉" in err, (rc, out[-300:], err[-500:]))
rc, out, err = run_fac_snippet(mod_ens)
need("fac ensure ok=False 分支 stderr 报未写入原因", rc == 0 and "【代码图谱】只读参考文件未写入：no_data；旧文件没删掉" in err and "【代码图谱降级】" in err, (rc, out[-300:], err[-500:]))
print("ALL_OK")
PY
)"
echo "$fCRout" | tail -12
has "$fCRout" "ALL_OK" && fCRok=0 || fCRok=1
[ "$fCRok" = 0 ]; ok "fCG3 回归·write_ref_context 首轮落只读参考，空内容/敏感词第二轮删旧文件（not lexists），父目录不可写返回非空 reason（chmod 555 后已恢复 755）；scripts/fac provider=none 与 ensure ok=False 两条降级路径 stderr 均打印【代码图谱】只读参考文件未写入" $fCRok
chmod 755 "$fCR/wt/_ref" 2>/dev/null || true
rm -rf "$fCR"

# fCG4. 回归 3：新建关联工作树未建独立 .codegraph 时，fac 图谱简报与只读参考用 ensure 同步后的新鲜状态（不沿用 sync 前 worktreeMismatch）；
#        未设 FAC_CODEGRAPH_TIMEOUT_S 时 ensure 默认至少 10 秒，显式设 2 秒时仍按 2 秒；
#        （负向核对：status_res 改回同步前 st，简报与只读参考退回 新鲜：否 + worktreeMismatch，红）
fCB="$T/cg4brief"; rm -rf "$fCB"; mkdir -p "$fCB/bin" "$fCB/root/scripts"
git -C "$fCB/root" init -q
printf 'def a():\n    return 1\n' > "$fCB/root/scripts/a.py"
git -C "$fCB/root" add scripts/a.py
git -C "$fCB/root" -c user.name=t -c user.email=t@t commit -q -m init
mkdir -p "$fCB/root/.codegraph"; printf 'snapshot\n' > "$fCB/root/.codegraph/index.db"
git -C "$fCB/root" worktree add -q -b fcbwt "$fCB/wt" HEAD
cat > "$fCB/bin/codegraph" <<'PY'
#!/usr/bin/env python3
import json, os, sys
a = sys.argv[1:]
with open(os.environ["FCB_LOG"], "a") as f: f.write(json.dumps(a) + "\n")
if a[:1] == ["status"]:
    if os.path.isdir(".codegraph"):
        print(json.dumps({"ok": True, "pendingChanges": {"added": 0, "modified": 0, "removed": 0}, "worktreeMismatch": None, "index": {"state": "complete"}}))
    else:
        print(json.dumps({"ok": True, "pendingChanges": {"added": 1, "modified": 0, "removed": 0}, "worktreeMismatch": "工作树与索引不一致", "index": {"state": "missing"}}))
    sys.exit(0)
if a[:1] == ["sync"]:
    os.makedirs(".codegraph", exist_ok=True)
    with open(os.path.join(".codegraph", "index.db"), "w") as f: f.write("synced\n")
    sys.exit(0)
sys.exit(2)
PY
chmod +x "$fCB/bin/codegraph"
fCBout="$(FCB_LOG="$fCB/log" python3 - "$H" "$fCB" <<'PY' 2>&1
import json, os, shutil, subprocess, sys
H, base = sys.argv[1], sys.argv[2]
root, wt = base + "/root", base + "/wt"
def need(name, cond, detail=""):
    if not cond: raise AssertionError(name + "：" + str(detail)[:800])
    print("过 " + name)
fac_src = open(H + "/scripts/fac", encoding="utf-8").read().splitlines()
mark = "python3 - \"$HERE\" \"$ROOT\" \"$wt\" \"$role\" \"$BASE\" <<'PY' || true"
si = next((i for i, l in enumerate(fac_src) if l.strip() == mark), -1)
need("找得到 scripts/fac 里的代码图谱注入段", si >= 0, mark)
ei = next((j for j in range(si + 1, len(fac_src)) if fac_src[j].strip() == "PY"), -1)
need("找得到注入段结尾", ei > si, ei)
src = "\n".join(fac_src[si + 1:ei]) + "\n"
snippet, buggy = base + "/fac-cg.py", base + "/fac-cg-bug.py"
open(snippet, "w", encoding="utf-8").write(src)
spy = base + "/spy"; os.makedirs(spy, exist_ok=True)
open(spy + "/codegraph.py", "w", encoding="utf-8").write(
    "import importlib.util, json, os\n"
    "spec = importlib.util.spec_from_file_location('_real_cg', os.environ['FCB_REAL_CG'])\n"
    "real = importlib.util.module_from_spec(spec); spec.loader.exec_module(real)\n"
    "def _log(kind, kw):\n"
    "    with open(os.environ['FCB_SPY_LOG'], 'a') as f: f.write(json.dumps([kind, kw]) + '\\n')\n"
    "def status(root, wt=None, **kw):\n"
    "    _log('status', {'timeout_s': kw.get('timeout_s')}); return real.status(root, wt, **kw)\n"
    "def ensure_worktree_index(root, wt=None, **kw):\n"
    "    _log('ensure', {'timeout_s': kw.get('timeout_s')}); return real.ensure_worktree_index(root, wt, **kw)\n"
    "def affected(root, wt=None, *a, **kw):\n"
    "    _log('affected', {'timeout_s': kw.get('timeout_s')}); return real.affected(root, wt, *a, **kw)\n"
    "def impact(root, *a, **kw):\n"
    "    _log('impact', {'timeout_s': kw.get('timeout_s')}); return real.impact(root, *a, **kw)\n")
def reset_wt():
    shutil.rmtree(wt + "/.codegraph", ignore_errors=True)
    shutil.rmtree(wt + "/_ref", ignore_errors=True)
def run_fac(snip, here, **extra):
    reset_wt()
    env = dict(os.environ)
    env["FAC_CODEGRAPH"] = "codegraph"
    env.pop("FAC_CODEGRAPH_BRIEF", None)
    env.pop("FAC_CODEGRAPH_TIMEOUT_S", None)
    env["FAC_CODEGRAPH_BIN"] = base + "/bin/codegraph"
    env["FCB_LOG"] = base + "/log"
    env["FCB_REAL_CG"] = H + "/scripts/codegraph.py"
    env["FCB_SPY_LOG"] = base + "/spy.log"
    env["PYTHONPATH"] = H + "/scripts"
    for k, v in extra.items():
        if v is None: env.pop(k, None)
        else: env[k] = v
    p = subprocess.run([sys.executable, snip, here, root, wt, "作者", "main"], cwd=root, env=env,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL)
    return p.returncode, p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")
def ref_text():
    p = wt + "/_ref/codegraph-context.md"
    return open(p, encoding="utf-8").read() if os.path.isfile(p) else ""
def sync_count():
    try: return sum(1 for x in open(base + "/log", encoding="utf-8") if json.loads(x) == ["sync"])
    except OSError: return 0
def spy_calls():
    try: return [json.loads(x) for x in open(base + "/spy.log", encoding="utf-8")]
    except OSError: return []
# 正：真实 scripts/fac 注入段 + 真实 codegraph.py + 假 CLI；新建工作树从 worktreeMismatch 经 ensure 同步变成新鲜完整
rc, out, err = run_fac(snippet, H + "/scripts")
need("正跑退 0", rc == 0, (rc, out[-400:], err[-400:]))
need("任务书简报显示提供方 codegraph、新鲜是、完整是，且无 worktreeMismatch",
     "提供方：codegraph；新鲜：是；完整：是" in out and "worktreeMismatch" not in out, out[-600:])
need("落盘只读参考同样新鲜完整且无 worktreeMismatch",
     "提供方：codegraph；新鲜：是；完整：是" in ref_text() and "worktreeMismatch" not in ref_text(), ref_text()[-600:])
need("ensure 确实拷贝并 sync 落盘 .codegraph", os.path.isdir(wt + "/.codegraph") and sync_count() == 1, (os.path.isdir(wt + "/.codegraph"), sync_count()))
# 负：status_res 改回同步前 st，简报与只读参考都退回 新鲜：否 + worktreeMismatch
old = '"status_res": ens if isinstance(ens, dict) and ens.get("provider") else st'
need("负向替换在注入段命中且只命中 1 处", src.count(old) == 1, src.count(old))
open(buggy, "w", encoding="utf-8").write(src.replace(old, '"status_res": st'))
rc2, out2, err2 = run_fac(buggy, H + "/scripts")
need("负向：同步前 st 会让简报退回 新鲜：否 与 worktreeMismatch",
     rc2 == 0 and "新鲜：否" in out2 and "worktreeMismatch" in out2 and "新鲜：是" not in out2, (rc2, out2[-600:], err2[-300:]))
need("负向：只读参考也退回 新鲜：否 与 worktreeMismatch",
     "新鲜：否" in ref_text() and "worktreeMismatch" in ref_text(), ref_text()[-600:])
# 超时：用只记参数的薄包装转发真实 codegraph.py；默认（未设/空串）ensure 至少 10 秒，显式 2 秒仍严格 2 秒
def spy_run(**extra):
    if os.path.exists(base + "/spy.log"): os.unlink(base + "/spy.log")
    rc, out, err = run_fac(snippet, spy, **extra)
    calls = spy_calls()
    return rc, out, err, [kw["timeout_s"] for k, kw in calls if k == "ensure"], [kw["timeout_s"] for k, kw in calls if k == "status"]
rc3, out3, err3, ens_to, st_to = spy_run()
need("未设 FAC_CODEGRAPH_TIMEOUT_S：ensure 超时至少 10 秒（status 仍 3 秒）",
     rc3 == 0 and len(ens_to) == 1 and ens_to[0] >= 10.0 and st_to == [3.0], (rc3, ens_to, st_to, err3[-300:]))
rc4, out4, err4, ens_to, st_to = spy_run(FAC_CODEGRAPH_TIMEOUT_S="")
need("FAC_CODEGRAPH_TIMEOUT_S 为空串：ensure 超时至少 10 秒", rc4 == 0 and len(ens_to) == 1 and ens_to[0] >= 10.0, (rc4, ens_to, err4[-300:]))
rc5, out5, err5, ens_to, st_to = spy_run(FAC_CODEGRAPH_TIMEOUT_S="2")
need("显式 FAC_CODEGRAPH_TIMEOUT_S=2：ensure 与 status 都严格用 2 秒，不拉长到 10 秒",
     rc5 == 0 and ens_to == [2.0] and st_to == [2.0], (rc5, ens_to, st_to, err5[-300:]))
print("ALL_OK")
PY
)"
echo "$fCBout" | tail -14
has "$fCBout" "ALL_OK" && fCBok=0 || fCBok=1
[ "$fCBok" = 0 ]; ok "fCG4 回归·新建关联工作树（主仓已有 .codegraph、工作树尚无）实跑 scripts/fac 注入段 × 真实 codegraph.py × 假 CLI：简报与只读参考均为 新鲜：是/完整：是 且无 worktreeMismatch；status_res 改回同步前 st 时退回 新鲜：否+worktreeMismatch；未设/空串超时 ensure≥10 秒，显式 FAC_CODEGRAPH_TIMEOUT_S=2 严格 2 秒" $fCBok
git -C "$fCB/root" worktree remove --force "$fCB/wt" >/dev/null 2>&1 || true
rm -rf "$fCB"

# fCG5. 回归 2：不打桩 flow.symbol_coupling_warnings，假 codegraph CLI 给 status 与跨地盘调用边，实跑真实 pump.queue_add；
#        job -> peer 与 peer -> job 两个方向都打印【符号耦合提醒】且退 0；FAC_CODEGRAPH=off 时零提醒
# （负向核对：pump 传 list 形态 specs 时取不到活名，两个方向都不打印，红）
fCR2="$T/cg4"; rm -rf "$fCR2"; mkdir -p "$fCR2/bin" "$fCR2/edges"
cat > "$fCR2/bin/codegraph" <<'PY'
#!/usr/bin/env python3
import json, os, subprocess, sys
a = sys.argv[1:]
head = subprocess.run(["git", "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL).stdout.decode("utf-8", "replace").strip()
if a[:1] == ["status"]:
    print(json.dumps({"ok": True, "indexedCommit": head, "complete": True})); sys.exit(0)
if a[:1] == ["impact"]:
    with open(os.environ["FCG_EDGES"]) as f: edges = json.load(f)
    print(json.dumps({"ok": True, "indexedCommit": head, "complete": True, "edges": edges})); sys.exit(0)
sys.exit(2)
PY
chmod +x "$fCR2/bin/codegraph"
rm -rf .factory/queue .factory/pump/state.json _tmp/factory/job _tmp/factory/peer _tmp/factory/cg-cache
fCG5out="$(PATH="$fCR2/bin:$PATH" FCG_EDGES="$fCR2/edges/now.json" python3 - "$H" "$fCR2" <<'PY' 2>&1
import contextlib, io, json, os, shutil, sys
H, base = sys.argv[1], sys.argv[2]
root = os.getcwd()
sys.path.insert(0, H + "/scripts")
import flow, pump
EDGES = os.environ["FCG_EDGES"]
def need(name, cond, detail=""):
    if not cond: raise AssertionError(name + "：" + str(detail)[:600])
    print("过 " + name)
def mkbrief(name, terr):
    d = os.path.join(root, "_tmp", "factory", name); os.makedirs(d, exist_ok=True)
    p = os.path.join(d, "brief.md")
    with open(p, "w", encoding="utf-8") as f:
        f.write("角色：作者\n类型：主活\n资源：cpu=0.5 mem=1\n地盘：%s\n预估：20 分 100 行\n\n# %s\n" % (terr, name))
    return p
def add_job(job, edges, **extra_env):
    shutil.rmtree(os.path.join(root, ".factory", "queue", job), ignore_errors=True)
    src = mkbrief(job, "scripts/%s.py" % job)
    shutil.rmtree(os.path.join(root, "_tmp", "factory", "cg-cache"), ignore_errors=True)
    with open(EDGES, "w", encoding="utf-8") as f: json.dump(list(edges), f)
    env = {k: v for k, v in os.environ.items() if not k.startswith("FAC_CODEGRAPH")}
    env.update({"FAC_CODEGRAPH": "codegraph", "FAC_CODEGRAPH_BIN": base + "/bin/codegraph"})
    env.update(extra_env)
    saved = dict(os.environ)
    os.environ.clear(); os.environ.update(env)
    buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(buf):
            rc = pump.queue_add(root, job, src)
    finally:
        os.environ.clear(); os.environ.update(saved)
    return rc, buf.getvalue()
os.makedirs(os.path.join(root, ".factory", "queue", "peer"), exist_ok=True)
with open(os.path.join(root, ".factory", "queue", "peer", "brief.md"), "w", encoding="utf-8") as f:
    f.write("角色：作者\n类型：主活\n地盘：scripts/peer.py\n预估：20 分 100 行\n\n# peer\n")
rc, out = add_job("job", ["scripts/job.py:12 run -> scripts/peer.py:7 bar"])
need("job -> peer 实跑 queue_add 退 0 并打印提醒", rc == 0 and "【符号耦合提醒】job 与 peer 存在跨地盘调用：scripts/job.py -> scripts/peer.py（bar）" in out, (rc, out[-800:]))
rc, out = add_job("job", ["scripts/peer.py:9 calc -> scripts/job.py:3 run"])
need("peer -> job 实跑 queue_add 退 0 并打印提醒", rc == 0 and "【符号耦合提醒】job 与 peer 存在跨地盘调用：scripts/peer.py -> scripts/job.py（run）" in out, (rc, out[-800:]))
rc, out = add_job("job", ["scripts/job.py:12 run -> scripts/peer.py:7 bar"], FAC_CODEGRAPH="off")
need("FAC_CODEGRAPH=off 零提醒且退 0", rc == 0 and "【符号耦合提醒】" not in out, (rc, out[-800:]))
print("ALL_OK")
PY
)"
echo "$fCG5out" | tail -8
has "$fCG5out" "ALL_OK" && fCG5ok=0 || fCG5ok=1
[ "$fCG5ok" = 0 ]; ok "fCG5 回归·真实 pump.queue_add × 真实 flow.symbol_coupling_warnings：假 codegraph CLI 给跨地盘边，job->peer 与 peer->job 双向均打印【符号耦合提醒】且退 0，FAC_CODEGRAPH=off 零提醒" $fCG5ok
rm -rf "$fCR2" .factory/queue/job .factory/queue/peer _tmp/factory/job _tmp/factory/peer _tmp/factory/cg-cache

# fUX1. is_ui_territory 正反用例（与 fac:uigate_changed / pump.ui_files_changed 口径对齐，目录/通配展开与 fail-closed）
fUX1out="$(python3 - "$H" <<'PY' 2>&1
import sys, tempfile, pathlib, shutil
sys.path.insert(0, sys.argv[1]+"/scripts")
import flow
trues = ["src/pages/Home.tsx", "a.css", "pages/a.ts", "board_ui.py", "x.tsx", "foo.test.tsx",
         "src/App.test.tsx", "src/**", "src/", "frontend/**", "web/**", "site/**", "app/**", "**/*"]
falses = ["scripts/flow.py", "scripts/ui/ux.py", "server/api.ts", "README.md",
          "src/utils/format.ts", "src/types/api.ts", "test/foo.ts", "scripts/**", "tests/**", "docs/**", "src/**/*.py",
          "src/utils/**", "src/types/**", "src/lib/**", "src/server/**", "src/backend/**", "src/api/**"]
bad = False
for t in trues:
    if not flow.is_ui_territory(t):
        bad = True; print("FALSE_BUT_TRUE:", t)
for f in falses:
    if flow.is_ui_territory(f):
        bad = True; print("TRUE_BUT_FALSE:", f)
r = pathlib.Path(tempfile.mkdtemp())
(r/"src"/"utils").mkdir(parents=True)
(r/"src"/"utils"/"format.ts").write_text("", encoding="utf-8")
if not flow.is_ui_territory("src/**", root=str(r)):
    bad = True; print("ROOT_BROAD_SRC_NON_UI_SHOULD_FAIL_CLOSED_TRUE")
if flow.is_ui_territory("src/utils/**", root=str(r)):
    bad = True; print("ROOT_NARROW_UTILS_SHOULD_FALSE")
if flow.is_ui_territory("src/utils/**"):
    bad = True; print("NO_ROOT_NARROW_UTILS_SHOULD_FALSE")
(r/"src"/"backend.py").write_text("", encoding="utf-8")
if not flow.is_ui_territory("src/**", root=str(r)):
    bad = True; print("ROOT_SRC_WITH_BACKEND_PY_SHOULD_TRUE")
(r/"src"/"pages").mkdir(parents=True)
(r/"src"/"pages"/"Home.tsx").write_text("", encoding="utf-8")
if not flow.is_ui_territory("src/**", root=str(r)):
    bad = True; print("ROOT_MATCH_UI_SHOULD_TRUE")
empty = pathlib.Path(tempfile.mkdtemp())
if flow.is_ui_territory("src/utils/**", root=str(empty)):
    bad = True; print("ROOT_EMPTY_NARROW_UTILS_SHOULD_FALSE")
if not flow.is_ui_territory("src/**", root=str(empty)):
    bad = True; print("ROOT_NO_MATCH_SHOULD_FAIL_CLOSED")
shutil.rmtree(r); shutil.rmtree(empty)
print("ALL_OK" if not bad else "FAIL")
PY
)"
echo "$fUX1out" | tail -3
has "$fUX1out" "ALL_OK"; ok "fUX1 is_ui_territory 正反用例（含 tsx 测试文件、宽目录/通配 fail-closed、src/** 仅非界面文件也拦、src/utils/** 放行）" $?

# fUX2. check_ux_design_ready 与 brief_context.goal_trace_summary 基础回归
fUX2out="$(python3 - "$H" <<'PY' 2>&1
import sys, tempfile, pathlib, shutil, json, os
sys.path.insert(0, sys.argv[1]+"/scripts")
import flow, brief_context
# check_ux_design_ready bypass
d = pathlib.Path(tempfile.mkdtemp())
(d/".factory"/"design"/"home").mkdir(parents=True)
spec = {"role":"作者","type":"主活","territory":["src/pages/Home.tsx"],"territory_written":True,"estimate_lines":120,"need":"","text":""}
r = flow.check_ux_design_ready(root=str(d), spec=spec, env={})
r_be = flow.check_ux_design_ready(root=str(d), spec=dict(spec, territory=["server/app.py"]), env={})
r_cli = flow.check_ux_design_ready(root=str(d), spec=spec, env={"FAC_UI":"no"})
assert (not r["ok"]) and r["errors"], r
assert r_be["ok"], r_be
assert r_cli["ok"], r_cli
# FAC_UI 环境变量优先于 .factory/config：env=yes 压过 config=no，闸仍生效
(d/".factory" / "config").write_text("FAC_UI=no\n", encoding="utf-8")
r_cfg = flow.check_ux_design_ready(root=str(d), spec=spec, env={})
r_cfg_env = flow.check_ux_design_ready(root=str(d), spec=spec, env={"FAC_UI":"yes"})
assert r_cfg["ok"] and r_cfg["bypass"] == "FAC_UI/FAC_UI_DESIGN 关闭", r_cfg
assert (not r_cfg_env["ok"]) and r_cfg_env["errors"], r_cfg_env
# role design / need no ui / urgent
assert flow.check_ux_design_ready(root=str(d), spec=dict(spec, role="设计"), env={})["ok"]
assert flow.check_ux_design_ready(root=str(d), spec=dict(spec, urgent=True), env={})["ok"]
# no design dir
d2 = pathlib.Path(tempfile.mkdtemp())
assert flow.check_ux_design_ready(root=str(d2), spec=spec, env={})["ok"]
# goal_trace_summary
root = pathlib.Path(tempfile.mkdtemp())
mod = root/".factory"/"design"/"home"
mod.mkdir(parents=True)
trace = {"v":1,"module":"home","source":"map.md","goals":[{"id":"g1","system":"sys","role":"r","action":"act","handoff":"hf","in_scope":True,"entry_pages":["p"],"feature_maps":["f"]}],"glossary":{"词":"义"}}
(mod/"goal-trace.json").write_text(json.dumps(trace, ensure_ascii=False), encoding="utf-8")
s = brief_context.goal_trace_summary(root=str(root), max_bytes=2000)
assert "home" in s and "g1" in s and "词=义" in s, s
# empty
assert brief_context.goal_trace_summary(root=str(tempfile.mkdtemp())) == ""
# corrupt
root2 = pathlib.Path(tempfile.mkdtemp())
mod2 = root2/".factory"/"design"/"x"
mod2.mkdir(parents=True)
(mod2/"goal-trace.json").write_text("{bad", encoding="utf-8")
assert brief_context.goal_trace_summary(root=str(root2)) == ""
# redact
trace2 = dict(trace); trace2["glossary"] = {"token":"sk-abcdefghijklmnopqrstuvwxyz"}
(mod/"goal-trace.json").write_text(json.dumps(trace2, ensure_ascii=False), encoding="utf-8")
s2 = brief_context.goal_trace_summary(root=str(root))
assert "sk-abcdefghijklmnopqrstuvwxyz" not in s2, s2
# max_bytes utf8 safe
s3 = brief_context.goal_trace_summary(root=str(root), max_bytes=20)
assert len(s3.encode("utf-8")) <= 20
shutil.rmtree(d); shutil.rmtree(d2); shutil.rmtree(root); shutil.rmtree(root2)
print("ALL_OK")
PY
)"
echo "$fUX2out" | tail -5
has "$fUX2out" "ALL_OK"; ok "fUX2 check_ux_design_ready/brief_context 基础回归" $?

# fUX3. split_gate_result 真实接线正反核对：缺设计审查的界面地盘（含 src/** 宽通配）报错；
#       非界面地盘放行；正文转述/界面验收+无界面仍拦，仅行首“需要： 无界面”放行
fUX3out="$(python3 - "$H" <<'PY' 2>&1
import sys, tempfile, pathlib, shutil
sys.path.insert(0, sys.argv[1]+"/scripts")
import flow
d = pathlib.Path(tempfile.mkdtemp())
(d/".factory"/"design"/"home").mkdir(parents=True)
sp = lambda terr, txt="": {"role":"作者","type":"主活","territory":terr,"territory_written":True,"estimate_lines":120,"text":txt}
checks = [
    ("src/** 宽通配缺审查必拦", bool(flow.split_gate_result(str(d), "j1", sp(["src/**"]), env={})["errors"]), True),
    ("src/pages/Home.tsx 缺审查必拦", bool(flow.split_gate_result(str(d), "j2", sp(["src/pages/Home.tsx"]), env={})["errors"]), True),
    ("正文转述 需要：无界面 必拦", bool(flow.split_gate_result(str(d), "j3", sp(["src/pages/Home.tsx"], "正文提到 需要：无界面 不算"), env={})["errors"]), True),
    ("界面验收+无界面 必拦", bool(flow.split_gate_result(str(d), "j4", sp(["src/pages/Home.tsx"], "需要：界面验收\n需要：无界面\n"), env={})["errors"]), True),
    ("无界面+界面验收 必拦", bool(flow.split_gate_result(str(d), "j5", sp(["src/pages/Home.tsx"], "需要：无界面 界面验收\n"), env={})["errors"]), True),
    ("行首 需要： 无界面 放行", bool(flow.split_gate_result(str(d), "j6", sp(["src/pages/Home.tsx"], "需要： 无界面\n"), env={})["errors"]), False),
    ("src/utils/format.ts 放行", bool(flow.split_gate_result(str(d), "j7", sp(["src/utils/format.ts"]), env={})["errors"]), False),
    ("src/types/api.ts 放行", bool(flow.split_gate_result(str(d), "j8", sp(["src/types/api.ts"]), env={})["errors"]), False),
    ("test/foo.ts 放行", bool(flow.split_gate_result(str(d), "j9", sp(["test/foo.ts"]), env={})["errors"]), False),
    ("foo.test.tsx 必拦", bool(flow.split_gate_result(str(d), "j10", sp(["foo.test.tsx"]), env={})["errors"]), True),
    ("src/App.test.tsx 必拦", bool(flow.split_gate_result(str(d), "j11", sp(["src/App.test.tsx"]), env={})["errors"]), True),
]
bad = False
for name, got, want in checks:
    if got != want:
        bad = True; print("MISMATCH:", name, got, want)
shutil.rmtree(d)
print("ALL_OK" if not bad else "FAIL")
PY
)"
echo "$fUX3out" | tail -5
has "$fUX3out" "ALL_OK"; ok "fUX3 split_gate_result 接线：宽通配/界面地盘缺审查拦，非界面放行，need_line 行首口径正反" $?

# fUX4. 端到端 fac add × 真实设计闸：缺审查的界面地盘（含 src/** 宽通配）退 2 且 split_gate_result 报错；
#       正文转述/界面验收+无界面仍退 2，仅行首 需要： 无界面 退 0；非界面地盘放行、foo.test.tsx 照拦；
#       补齐合法 goal-trace.json + 新鲜 ux-review.json 后退 0
fux4_add() { local job="$1" terr="$2" txt="${3:-}"
  { printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：%s\n预估：25 分 200 行\n' "$terr"; [ -z "$txt" ] || printf '%s\n' "$txt"; printf '\n# %s\n' "$job"; } | e1b "$job"
  bash "$F" add "$job" > "$T/fux4-$job.out" 2>&1
  printf '%s' "$?" > "$T/fux4-$job.rc"
}
fux4_body() { local job="$1" terr="$2" body="$3"
  { printf '角色：作者\n引擎：enga 自检\n资源：cpu=0.5 mem=1\n地盘：%s\n预估：25 分 200 行\n\n# %s\n%s\n' "$terr" "$job" "$body"; } | e1b "$job"
  bash "$F" add "$job" > "$T/fux4-$job.out" 2>&1
  printf '%s' "$?" > "$T/fux4-$job.rc"
}
orig_cfg_ux="$(cat .factory/config)"
printf 'FAC_UI=yes\n' > .factory/config
rm -rf .factory/design .factory/queue/fux* _tmp/factory/fux*
mkdir -p .factory/design/home
printf ':root{--x:1}\n' > .factory/design/home/tokens.css
commit_factory
fux4_add fux1 "src/pages/Home.tsx"
fux4_add fux2 "src/**"
fUX4sg="$(python3 - "$H" <<'PY' 2>&1
import os, sys
sys.path.insert(0, sys.argv[1]+"/scripts")
import flow
sp = lambda terr: {"role":"作者","type":"主活","territory":terr,"territory_written":True,"estimate_lines":120,"text":""}
assert flow.split_gate_result(os.getcwd(), "fux1", sp(["src/pages/Home.tsx"]), env={})["errors"], "Home.tsx errors empty"
assert flow.split_gate_result(os.getcwd(), "fux2", sp(["src/**"]), env={})["errors"], "src/** errors empty"
print("SG_OK")
PY
)"
if [ "$(cat "$T/fux4-fux1.rc")" = 2 ] && has "$(cat "$T/fux4-fux1.out")" '没过拆活硬闸' && has "$(cat "$T/fux4-fux1.out")" 'goal-trace.json' && [ ! -e .factory/queue/fux1 ] \
  && [ "$(cat "$T/fux4-fux2.rc")" = 2 ] && has "$(cat "$T/fux4-fux2.out")" '没过拆活硬闸' && has "$(cat "$T/fux4-fux2.out")" 'goal-trace.json' && [ ! -e .factory/queue/fux2 ] \
  && has "$fUX4sg" 'SG_OK'; then fUX4a=0; else fUX4a=1; fi
fux4_body fux3 "src/pages/Home.tsx" "正文提到 需要：无界面 不算"
fux4_add fux4 "src/pages/Home.tsx" $'需要：界面验收\n需要：无界面'
fux4_add fux5 "src/pages/Home.tsx" "需要：无界面 界面验收"
fux4_add fux6 "src/pages/Home.tsx" "需要： 无界面"
fux4_body fux13 "src/pages/Home.tsx" "需要：无界面"
if [ "$(cat "$T/fux4-fux3.rc")" = 2 ] && [ ! -e .factory/queue/fux3 ] \
  && [ "$(cat "$T/fux4-fux4.rc")" = 2 ] && [ ! -e .factory/queue/fux4 ] \
  && [ "$(cat "$T/fux4-fux5.rc")" = 2 ] && [ ! -e .factory/queue/fux5 ] \
  && [ "$(cat "$T/fux4-fux6.rc")" = 0 ] && [ -f .factory/queue/fux6/brief.md ] \
  && [ "$(cat "$T/fux4-fux13.rc")" = 2 ] && has "$(cat "$T/fux4-fux13.out")" '没过拆活硬闸' && [ ! -e .factory/queue/fux13 ]; then fUX4b=0; else fUX4b=1; fi
rm -rf .factory/queue/fux6
fux4_add fux7 "src/utils/format.ts"
fux4_add fux8 "src/types/api.ts"
fux4_add fux9 "test/foo.ts"
fux4_add fux10 "foo.test.tsx"
if [ "$(cat "$T/fux4-fux7.rc")" = 0 ] && [ -f .factory/queue/fux7/brief.md ] \
  && [ "$(cat "$T/fux4-fux8.rc")" = 0 ] && [ -f .factory/queue/fux8/brief.md ] \
  && [ "$(cat "$T/fux4-fux9.rc")" = 0 ] && [ -f .factory/queue/fux9/brief.md ] \
  && [ "$(cat "$T/fux4-fux10.rc")" = 2 ] && has "$(cat "$T/fux4-fux10.out")" '没过拆活硬闸' && [ ! -e .factory/queue/fux10 ]; then fUX4c=0; else fUX4c=1; fi
rm -rf .factory/queue/fux*
python3 - "$H" <<'PY'
import json, sys
from pathlib import Path
H = sys.argv[1]
mod = Path(".factory/design/home")
trace = {"v":1,"module":"home","source":"map.md","goals":[{"id":"G1","system":"s","role":"r","action":"a","handoff":"h","in_scope":True,"entry_pages":["p"],"feature_maps":["f"]}],"glossary":{}}
(mod/"goal-trace.json").write_text(json.dumps(trace, ensure_ascii=False), encoding="utf-8")
sys.path.insert(0, str(Path(H)/"scripts"/"ui"))
import ux
dig = ux.compute_design_digest(mod_dir=mod)["digest"]
review = {
 "v":1,"stage":"design",
 "dimensions":{
  "D1_goal":{"max":18,"score":17,"evidence":"e"},
  "D2_flow":{"max":16,"score":15,"evidence":"e"},
  "D3_copy":{"max":16,"score":15,"evidence":"e"},
  "D4_ux":{"max":15,"score":14,"evidence":"e"},
  "D5_visual":{"max":15,"score":14,"evidence":"e"},
  "D6_reality":{"max":20,"score":17,"evidence":"e"}
 },
 "total_score":92,"pass":True,"verdict":"pass",
 "vetos":[],"veto_triggered":False,
 "findings":[],
 "goals_checked":["G1"],"goals_missing":[],
 "questions_answered":{q:{"answer":"a"} for q in ("Q1","Q2","Q3","Q4","Q5","Q6","Q7","Q8","Q9","Q10")},
 "target_digest":dig
}
(mod/"ux-review.json").write_text(json.dumps(review, ensure_ascii=False), encoding="utf-8")
PY
commit_factory
fux4_add fux11 "src/pages/Home.tsx"
rm -rf .factory/queue/fux11
fux4_add fux12 "src/**"
if [ "$(cat "$T/fux4-fux11.rc")" = 0 ] && [ -f .factory/queue/fux12/brief.md ] && [ "$(cat "$T/fux4-fux12.rc")" = 0 ]; then fUX4d=0; else fUX4d=1; fi
rm -rf .factory/queue/fux* _tmp/factory/fux*
printf '%s\n' "$orig_cfg_ux" > .factory/config
rm -rf .factory/design
commit_factory
[ "$fUX4a$fUX4b$fUX4c$fUX4d" = 0000 ]; fUX4r=$?
[ "$fUX4r" = 0 ] || { echo "--fUX4 a=$fUX4a b=$fUX4b c=$fUX4c d=$fUX4d--"; for f in fux1 fux2 fux3 fux4 fux5 fux6 fux7 fux8 fux9 fux10 fux11 fux12 fux13; do echo "[$f] rc=$(cat "$T/fux4-$f.rc" 2>/dev/null) out=$(head -c 240 "$T/fux4-$f.out" 2>/dev/null)"; done; echo "sg=$fUX4sg"; }
ok "fUX4 端到端 fac add×设计闸：缺审查的 src/pages/Home.tsx 与 src/** 退 2 且 split_gate_result 报错；正文转述/界面验收+无界面仍拦，头部行首 需要： 无界面 放行但正文行首夹写仍拦；utils/types/test ts 放行、foo.test.tsx 照拦；补齐 goal-trace+新鲜 ux-review 后退 0" $fUX4r
