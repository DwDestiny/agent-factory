echo "== 派谁（引擎理由、类型优先、额度和并发、避开、今天件数）"
CF="$HOME/.config/factory"; Q=.factory/queue; FD="$PWD/_tmp/factory"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory   # 目标闸放行作者
outside() { env -u FAC_INTERNAL "$@"; }
qb() { mkdir -p "_tmp/factory/$1"; cat > "_tmp/factory/$1/brief.md"; }
pstep() { env -u FAC_INTERNAL "$@" bash "$F" pump --step --max 3 >> "$T/walk.log" 2>&1; }
waitfor() { local i; for i in $(seq 1 $(( ${2:-30} * 10 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }
idle() { waitfor '! ls "$CF/leases" 2>/dev/null | grep -q "__" && [ -z "$(ls "$CF/running" 2>/dev/null)" ]' 30; }
clnq() { rm -rf .factory/queue .factory/pump "$CF/leases"; }

# 1. 引擎行只写名字没写理由：不算数，按 FAC_PREFER 挑，fac add 当场提示、派工那行说清楚；带理由的照写的派
#    （负向核对：parse_brief 把只写名字的仍当写了引擎，p1bare 派到 enga，红；launch 那句删掉，日志那句红）
printf '角色：调研\n引擎：enga\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p1bare
outside bash "$F" add p1bare > "$T/add1" 2>&1; a=$?
has "$(cat "$T/add1")" '任务书写了 enga 没写理由'; b=$?
pstep FAC_PREFER='调研=engb'; c=$?
waitfor '[ -f _tmp/factory/p1bare/out-engb/rc ]' 30; d=$?
grep -q '任务书写了 enga 没写理由，按规矩挑了 engb' "$T/walk.log"; e=$?
[ ! -e _tmp/factory/p1bare/out-enga ]; f=$?
idle; clnq
printf '角色：调研\n引擎：enga 用户点名\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p1named
outside bash "$F" add p1named > "$T/add2" 2>&1; g=$?
! has "$(cat "$T/add2")" '没写理由'; h=$?
pstep FAC_PREFER='调研=engb'; i=$?
waitfor '[ -f _tmp/factory/p1named/out-enga/rc ]' 30; j=$?
grep -q '派：p1named（enga，调研）' "$T/walk.log"; k=$?
[ ! -e _tmp/factory/p1named/out-engb ]; l=$?
idle; clnq
[ "$a$b$c$d$e$f$g$h$i$j$k$l" = 000000000000 ]; ok "引擎行要带理由才算数：只写名字当没写、按优先挑并说清；带理由的照写的派 $a$b$c$d$e$f$g$h$i$j$k$l" $?

# 2. FAC_PREFER 认任务书头部的“类型：”：小改=enga 只影响类型是小改的作者活；别的作者活不受影响；甲冷却或同时并发满了给别家
#    （负向核对：FAC_PREFER 只认角色名，p2small 派到 engb，红；fac next 不看 capfull，p2cap 派到 enga，红）
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 改\n' | qb p2small
outside bash "$F" add p2small > "$T/add3" 2>&1; a=$?
pstep FAC_PREFER='小改=engb'; b=$?
waitfor '[ -f _tmp/factory/p2small/out-engb/rc ]' 30; c=$?
grep -q '派：p2small（engb，作者）' "$T/walk.log"; d=$?
idle; clnq
printf '角色：作者\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 改\n' | qb p2plain
outside bash "$F" add p2plain > "$T/add4" 2>&1; e=$?
pstep FAC_PREFER='小改=engb'; f=$?
waitfor '[ -f _tmp/factory/p2plain/out-enga/rc ]' 30; g=$?
[ ! -e _tmp/factory/p2plain/out-engb ]; h=$?
idle; clnq
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+900 )) 测试额度" > "$CF/cooldown/engb"
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 改\n' | qb p2cool
outside bash "$F" add p2cool > "$T/add5" 2>&1; i=$?
pstep FAC_PREFER='小改=engb'; j=$?
waitfor '[ -f _tmp/factory/p2cool/out-enga/rc ]' 30; k=$?
rm -f "$CF/cooldown/engb"; idle; clnq
python3 - "$H" "$PWD" <<'PYCAP'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import placing
pid = os.getppid()
row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": pid, "proc_start": placing.process_start(pid), "ts": time.time(),
       "remote_pid": "", "job": "blocker", "engine": "engb", "role": "作者", "project": os.path.basename(sys.argv[2]),
       "place": "本机", "place_type": "local", "conn": "", "group": ""}
with placing.lease_lock(): placing.write_lease(row)
PYCAP
pc0=$?
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 改\n' | qb p2cap
outside bash "$F" add p2cap > "$T/add6" 2>&1; l=$?
pstep FAC_CAP_ENGB=1 FAC_PREFER='小改=engb'; m=$?
waitfor '[ -f _tmp/factory/p2cap/out-enga/rc ]' 30; z=$?
rm -rf "$CF/leases"; idle; clnq
[ "$a$b$c$d$e$f$g$h$i$j$k$l$m$z$pc0" = 000000000000000 ]; ok "FAC_PREFER 按类型挑：小改=engb 只给小改作者活，别的作者活不受影响；冷却或同时并发满了给别家 $a$b$c$d$e$f$g$h$i$j$k$l$m$z$pc0" $?

# 2b. 额度快用完：最近一次限流（输出目录里的 ratelimit.txt，哪怕最后做完退出 0）会被记下，新活先给别家；写死的那家还在等额度、到点还早也照样换
#     （负向核对：fac run 不记 near-limit，fac next 仍选 englim，红；choose_engine 不看 cooling，写死的 enga 不换，红）
cat > "$EN/englim" <<'ELIM'
#!/usr/bin/env bash
: > "$3/ratelimit.txt"; echo 0 > "$3/rc"; echo 做完了 > "$3/stdout.txt"; exit 0
ELIM
chmod +x "$EN/englim"
mkdir -p _tmp/factory/qlim; printf '角色：调研\n资源：cpu=0.1 mem=0.1\n# 查\n' > _tmp/factory/qlim/brief.md
FAC_LOCAL_RUN=on FAC_NO_QUEUE=1 bash "$F" run englim qlim "$X" 60 调研 > "$T/limrun" 2>&1; a=$?
[ -f "$CF/near-limit/englim" ]; b=$?
FAC_ENGINES='enga engb englim' FAC_PREFER='调研=englim' bash "$F" next 调研 > "$T/nlim" 2> "$T/nlimerr"; c=$?
[ "$(cut -d' ' -f1 "$T/nlim")" != englim ] && has "$(cat "$T/nlimerr")" 'englim 先不选：最近一次限流'; d=$?
rm -f "$EN/englim"; rm -rf _tmp/factory/qlim "$CF/near-limit"
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+900 )) 测试额度" > "$CF/cooldown/enga"
ce="$(FAC_ENGINES='enga engb' python3 - "$H" "$PWD" <<'PYCOOL'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
print(pump.choose_engine(sys.argv[2], "coolj", {"role": "调研", "engine": "enga"}, {}))
PYCOOL
)"; e=$?
rm -f "$CF/cooldown/enga"
[ "$ce" = engb ]; f=$?
[ "$a$b$c$d$e$f" = 000000 ]; ok "额度快用完：最近限流记下来、新活先给别家；写死的那家还在等额度照样换（${ce}）$a$b$c$d$e$f" $?

# 2c. 额度和工人故障分开：enga 自己的额度冷却不连坐 enga-fast；真是 enga 这家工人故障才连坐同一家别档
#     （负向核对：按 cooldown/<家> 文件连坐，第一条变 enga，红；不看 engine-faults 侧账，第二条变 enga-fast，红）
cp "$EN/enga" "$EN/enga-fast"; chmod +x "$EN/enga-fast"
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+900 )) 测试额度" > "$CF/cooldown/enga"
q1="$(FAC_ENGINES='enga enga-fast' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; q1r=$?
rm -f "$CF/cooldown/enga"
FAC_HOME="$CF" python3 - "$H" <<'PYFQ'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import enginefault
enginefault.record_failure("enga", "enga", "fq1", "上游故障", "自检 502")
enginefault.record_failure("enga", "enga", "fq2", "上游故障", "自检 502")
PYFQ
q2="$(FAC_ENGINES='enga enga-fast engb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; q2r=$?
rm -f "$EN/enga-fast" "$CF/cooldown/enga"; rm -rf "$CF/engine-faults"
[ "$q1r$q2r" = 00 ] && [ "$q1" = enga-fast ] && [ "$q2" = engb ]; ok "额度不连坐同一家别档；工人故障才按家连坐（${q1}/${q2}）" $?

# 3. 验收、审查照旧不给作者那一家：任务书写了作者那家（带理由）也换
#    （负向核对：choose_engine 不看作者那家，两条都变成 enga，红）
jj="$(FAC_ENGINES='enga engb' python3 - "$H" "$PWD" <<'PYJUDGE'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
pump.find_author_engine = lambda *a: "enga"
out = []
for role in ("审查", "验收"):
    out.append(role + ":" + pump.choose_engine(sys.argv[2], "x-" + role, {"role": role, "engine": "enga"}, {}))
print(" ".join(out))
PYJUDGE
)"; has "$jj" '审查:engb' && has "$jj" '验收:engb' && ! has "$jj" ':enga'
ok "验收、审查照旧不给作者那一家（写了作者那家也换）$jj" $?

# 4. FAC_AVOID：自动选、FAC_PREFER、类型优先、只写名字没理由的、带 @主机名的，全不派给避开的那家（有别的家时）
#    （负向核对：fac next 的 FAC_PREFER 匹配不看 ok，会选到 enga，红；choose_engine 不看 FAC_AVOID，p4named 派到 enga，红）
r=""
[ "$(FAC_AVOID='enga' bash "$F" next 调研 | cut -d' ' -f1)" = engb ] && r="${r}1"
[ "$(FAC_AVOID='enga' FAC_PREFER='调研=enga' bash "$F" next 调研 | cut -d' ' -f1)" = engb ] && r="${r}1"
[ "$(FAC_AVOID='enga' FAC_PREFER='小改=enga' bash "$F" next 作者 --type 小改 | cut -d' ' -f1)" = engb ] && r="${r}1"
oo="$(git remote get-url origin 2>/dev/null)"; git remote set-url origin https://code.example.com/a/b
[ "$(FAC_AVOID='enga@code.example.com' FAC_PREFER='调研=enga' bash "$F" next 调研 | cut -d' ' -f1)" = engb ] && r="${r}1"
if [ -n "$oo" ]; then git remote set-url origin "$oo"; else git remote remove origin; fi
printf '角色：调研\n引擎：enga\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p4bare
outside bash "$F" add p4bare > "$T/add7" 2>&1; a=$?
pstep FAC_AVOID='enga' FAC_PREFER='调研=enga'; b=$?
waitfor '[ -f _tmp/factory/p4bare/out-engb/rc ]' 30; c=$?
[ ! -e _tmp/factory/p4bare/out-enga ]; d=$?
idle; clnq
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 改\n' | qb p4small
outside bash "$F" add p4small > "$T/add8" 2>&1; e=$?
pstep FAC_AVOID='enga' FAC_PREFER='小改=enga'; f=$?
waitfor '[ -f _tmp/factory/p4small/out-engb/rc ]' 30; g=$?
[ ! -e _tmp/factory/p4small/out-enga ]; h=$?
idle; clnq
printf '角色：调研\n引擎：enga 用户点名\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p4named
outside bash "$F" add p4named > "$T/add9" 2>&1; i=$?
pstep FAC_AVOID='enga'; j=$?
waitfor '[ -f _tmp/factory/p4named/out-engb/rc ]' 30; k=$?
[ ! -e _tmp/factory/p4named/out-enga ]; l=$?
idle; clnq
[ "$r" = 1111 ] && [ "$a$b$c$d$e$f$g$h$i$j$k$l" = 000000000000 ]; ok "FAC_AVOID 避开的那家哪条路都不派：自动、FAC_PREFER、类型优先、只写名字、写死的、带 @主机名的 $r $a$b$c$d$e$f$g$h$i$j$k$l" $?

# 5. fac dispatch status 多一行：今天各家各接了几件（只数今天的派工行，不算卡住记录和昨天）
#    （负向核对：不数 tally，这行没有数字，红）
mkdir -p "$FD"; [ ! -f "$FD/tally.jsonl" ] || cp "$FD/tally.jsonl" "$T/tally.keep"
python3 - "$FD/tally.jsonl" <<'PYDAY'
import datetime, json, sys
now = datetime.datetime.now(datetime.timezone.utc); today = now.strftime("%FT%TZ"); y = (now - datetime.timedelta(days=1)).strftime("%FT%TZ")
rows = []
for i in range(2): rows.append({"t": today, "job": "d%d" % i, "engine": "enga", "role": "作者", "br": "b%d" % i, "ver": "x"})
rows.append({"t": today, "job": "d2", "engine": "engb", "role": "调研", "br": "b2", "ver": "x"})
rows.append({"t": today, "job": "d3", "engine": "engb", "role": "调研", "stall_min": 5, "place": "本机"})
for i in range(2): rows.append({"t": y, "job": "y%d" % i, "engine": "engb", "role": "作者", "br": "yb%d" % i, "ver": "x"})
open(sys.argv[1], "w", encoding="utf-8").write("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))
PYDAY
ds="$(FAC_ENGINES='enga engb' bash "$F" dispatch status 2>&1)"; a=$?
has "$ds" '今天各家接的件数：' && has "$ds" 'enga 2 件' && has "$ds" 'engb 1 件'; b=$?
if [ -f "$T/tally.keep" ]; then mv "$T/tally.keep" "$FD/tally.jsonl"; else rm -f "$FD/tally.jsonl"; fi
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "fac dispatch status 多一行：今天各家各接了几件 $b" $?

# 6. 问远程工人进度的间隔缺省 15 秒（夹具里明写小的 0.1 秒，跑得快）
#    （负向核对：把 fac 或 remote.sh 的缺省改回 5，红）
grep -q 'fac_sleep "${FAC_DRIVER_POLL:-15}"' "$H/scripts/fac" && grep -q 'sleep "${FAC_DRIVER_POLL:-15}"' "$H/scripts/drivers/remote.sh" && grep -q 'export FAC_DRIVER_POLL=0.1' "$H/scripts/selfcheck/common.sh"
ok "FAC_DRIVER_POLL 缺省 15 秒，自检夹具明写 0.1 秒" $?

# 7. 模板和说明默认不写引擎行（点名才写，带理由）
#    （负向核对：brief-author 模板加回“引擎：”，红）
! grep -q '引擎：' "$H/assets/templates/brief-author.md" && ! grep -q '引擎：' "$H/assets/templates/brief-acceptance.md" && grep -q '引擎默认不写' "$H/README.md" && grep -q 'leave engine out by default' "$H/README.en.md"
ok "模板和说明默认不写引擎行（点名才写，带理由）" $?
