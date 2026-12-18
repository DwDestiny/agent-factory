echo "== 叫醒监听与 Stop 钩子（监听落盘、伪 PID 拒绝、双格式拦截与防死循环、安装卸载幂等、无人接听告警）"
CF="$HOME/.config/factory"; mkdir -p "$CF"
WP="$T/wkwp"; NF="$T/wknf"; FONLY="$T/wkfonly"
rm -rf "$WP" "$NF" "$FONLY"; mkdir -p "$WP/.factory/queue" "$WP/.factory/pump" "$NF" "$FONLY/.factory"
git init -q "$WP" 2>/dev/null || :
cd "$WP" || exit 2
waitfor() { local i; for i in $(seq 1 $(( ${2:-100} * 5 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }
qbrief() { mkdir -p "$WP/.factory/queue/start-p6-$1"; printf '角色：作者\n引擎：enga 自检\n资源：cpu=99 mem=1\n# 任务\n' > "$WP/.factory/queue/start-p6-$1/brief.md"; }
reset_wp() { rm -rf "$WP/.factory" "$CF/leases" "$CF/probe"; mkdir -p "$WP/.factory/queue" "$WP/.factory/pump"; }
listener_is() { python3 - "$1" "$2" "${3:-}" <<'PY'
import json,os,sys
p=os.path.join(sys.argv[1],".factory","pump","listener.json")
try:
    d=json.load(open(p,encoding="utf-8"))
except Exception:
    sys.exit(1)
if str(d.get("pid")) != sys.argv[2]:
    sys.exit(1)
if sys.argv[3] and d.get("mode") != sys.argv[3]:
    sys.exit(1)
PY
}
alive_py() { PYTHONPATH="$H/scripts" python3 - "$1" <<'PY'
import sys,pump
print("1" if pump.listener_alive(sys.argv[1]) else "0")
PY
}
stop_run() { local fmt="$1" payload="$2"; shift 2; printf '%s' "$payload" | bash "$F" hook stop --format "$fmt" "$@" > "$T/wk-stop.out" 2> "$T/wk-stop.err"; return $?; }
payload_cwd() { python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1]}))' "$WP"; }

# 1. 监听落盘与生命周期：真 pump 起动时 listener.json 完整、listener_alive 真、status 看得到；到点退出自动清理
reset_wp; qbrief jhold
FAC_PUMP_POLL=0.1 bash "$F" pump 0.02 > "$T/wk-pump1.out" 2>&1 &
PP=$!
waitfor 'listener_is "$WP" "$PP" pump' 60; wl=$?
python3 - "$WP" "$PP" "$H/scripts" <<'PY'
import json,os,sys
root,pid,scripts=sys.argv[1],int(sys.argv[2]),sys.argv[3]
sys.path.insert(0,scripts); import pump
p=os.path.join(root,".factory","pump","listener.json")
d=json.load(open(p,encoding="utf-8"))
assert set(d)=={"pid","started_at","deadline","mode"}, d
assert d["pid"]==pid and d["mode"]=="pump", (d,pid)
assert d["started_at"].endswith("Z") and isinstance(d["deadline"],str) and d["deadline"].endswith("Z"), d
assert pump.listener_alive(root) and pump.listener_info(root).get("pid")==pid, d
PY
vj=$?
stout="$(bash "$F" hook status --root "$WP" 2>&1)"; st_rc=$?
has "$stout" "监听：活着" && has "$stout" "PID=$PP" && has "$stout" "启动时间=" && has "$stout" "到期时间=" && has "$stout" "失联告警：未触发"; stc=$?
wait "$PP" 2>/dev/null; pr=$?
[ ! -e "$WP/.factory/pump/listener.json" ]; clean=$?
[ "$wl$vj$st_rc$stc$pr$clean" = 000000 ]; rc1=$?
ok "监听落盘·真 pump 起动即写 listener.json（pid/started_at/deadline/mode 齐全、listener_alive 真、status 显示 PID 和启动/到期时间），到点退出自动清理" $rc1

# 1b. 伪死 PID、非 pump.py 进程（sleep）、坏文件都判死，不写盘
python3 - "$WP" "$H/scripts" <<'PY'
import json,os,subprocess,sys
root,scripts=sys.argv[1],sys.argv[2]
sys.path.insert(0,scripts); import pump
p=os.path.join(root,".factory","pump","listener.json")
def put(pid):
    with open(p,"w",encoding="utf-8") as f:
        json.dump({"pid":pid,"started_at":"2026-01-01T00:00:00Z","deadline":None,"mode":"wait"},f)
child=subprocess.Popen(["true"]); child.wait(); dead=child.pid
put(dead); assert not pump.listener_alive(root), dead
s=subprocess.Popen(["sleep","30"])
try:
    put(s.pid); assert not pump.listener_alive(root), s.pid
finally:
    s.kill(); s.wait()
open(p,"w",encoding="utf-8").write("{bad")
assert not pump.listener_alive(root)
assert pump.listener_info(root) is None
PY
vdead=$?
rm -f "$WP/.factory/pump/listener.json"
[ "$vdead" = 0 ]; rc2=$?
ok "监听判活·伪造死 PID、非 pump.py 的 sleep 进程、写坏的 listener.json 都判死且不写盘" $rc2

# 1c. 两个 wait 监听重叠退出：先退的那个不能删后写上的 listener.json
python3 - "$WP" "$PP" <<'PY'
import json,os,sys
p=os.path.join(sys.argv[1],".factory","pump","listener.json")
assert not os.path.exists(p), p
PY
PYTHONPATH="$H/scripts" python3 -c 'import sys,pump; sys.exit(pump.wait_events(sys.argv[1],0.004))' "$WP" > "$T/wk-waitA.out" 2>&1 &
PA=$!
waitfor 'listener_is "$WP" "$PA" wait' 60; wa=$?
python3 - "$WP" "$PA" <<'PY'
import json,os,sys
p=os.path.join(sys.argv[1],".factory","pump","listener.json")
d=json.load(open(p,encoding="utf-8"))
assert d["pid"]==int(sys.argv[2]) and d["mode"]=="wait" and d["deadline"].endswith("Z"), d
PY
wj=$?
PYTHONPATH="$H/scripts" python3 -c 'import sys,pump; sys.exit(pump.wait_events(sys.argv[1],0.03))' "$WP" > "$T/wk-waitB.out" 2>&1 &
PB=$!
waitfor 'listener_is "$WP" "$PB" wait' 60; wb=$?
wait "$PA" 2>/dev/null; ra=$?
listener_is "$WP" "$PB" wait; kept=$?
wait "$PB" 2>/dev/null; rb=$?
[ "$wa$wj$wb$ra$kept$rb" = 000000 ] && [ ! -e "$WP/.factory/pump/listener.json" ]; rc3=$?
ok "监听重叠·先起后退的 wait 进程不误删后来者的 listener.json（先退后文件仍是后者的），后一个正常退出才清掉" $rc3

# 1d. kill -TERM 停泵也走 finally 清理 listener.json
reset_wp; qbrief jterm
FAC_PUMP_POLL=0.1 bash "$F" pump 5 > "$T/wk-pump-term.out" 2>&1 &
PT=$!
waitfor 'listener_is "$WP" "$PT" pump' 60; wt=$?
kill -TERM "$PT" 2>/dev/null
wait "$PT" 2>/dev/null; rt=$?
[ "$wt" = 0 ] && [ ! -e "$WP/.factory/pump/listener.json" ]; rc1d=$?
ok "监听清理·kill -TERM 停 pump 也清掉自己的 listener.json" $rc1d

# 2. fac hook stop：非工厂、空工厂放行；排队/在跑/未读拦下；真监听放行；防死循环；plain 退出码
payload_cwd > "$T/wk-payload.json"
PL="$(cat "$T/wk-payload.json")"
stop_run agy '{}' --root "$NF"; r1=$?; j1="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run claude '{}' --root "$NF"; r2=$?; j2="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run agy '{}' --root "$FONLY"; r3=$?; j3="$(tr -d ' \n' < "$T/wk-stop.out")"
[ "$r1$r2$r3" = 000 ] && [ "$j1" = "{}" ] && [ "$j2" = "{}" ] && [ "$j3" = "{}" ]; rc4=$?
ok "Stop 钩子·非工厂目录、只有 .factory 没有 queue/pump 的目录立即放行，agy/claude 都输出 {} 退出 0" $rc4

reset_wp
before="$(find "$WP/.factory" -type f | sort)"
stop_run agy "$PL"; i1=$?; ja="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run claude "$PL"; i2=$?; jc="$(tr -d ' \n' < "$T/wk-stop.out")"
after="$(find "$WP/.factory" -type f | sort)"
[ "$i1$i2" = 00 ] && [ "$ja" = "{}" ] && [ "$jc" = "{}" ] && [ "$before" = "$after" ]; rc5=$?
ok "Stop 钩子·工厂项目无在跑、无排队、无未读：agy/claude 都输出 {} 放行，不落任何文件" $rc5

qbrief jq1
printf '{"inflight": {}}\n' > "$WP/.factory/pump/state.json"
printf '0\n' > "$WP/.factory/pump/events.read"
cp "$WP/.factory/pump/state.json" "$T/wk-state.bak"; cp "$WP/.factory/pump/events.read" "$T/wk-read.bak"
stop_run agy "$PL"; qa=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(d)=={"decision","reason"}, d
assert d["decision"]=="continue", d
r=d["reason"]
assert "在跑 0 件" in r and "排队 1 件" in r and "未读叫醒 0 条" in r, r
assert "没有活着的 fac pump 监听" in r and "./fac pump 55" in r and "后台任务" in r and "nohup" not in r and "&" not in r, r
PY
vqa=$?
stop_run claude "$PL"; qc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(d)=={"decision","reason"}, d
assert d["decision"]=="block", d
r=d["reason"]
assert "在跑 0 件" in r and "排队 1 件" in r and "未读叫醒 0 条" in r and "./fac pump 55" in r and "后台任务" in r and "nohup" not in r and "&" not in r, r
PY
vqc=$?
cmp -s "$WP/.factory/pump/state.json" "$T/wk-state.bak" && cmp -s "$WP/.factory/pump/events.read" "$T/wk-read.bak"; ro=$?
[ "$qa$vqa$qc$vqc$ro" = 00000 ] && [ ! -e "$WP/.factory/pump/listener.json" ]; rc6=$?
ok "Stop 钩子·有排队且无监听：agy 返回 continue、claude 返回 block（严格只含 decision/reason，点名排队数和 ./fac pump 55），不修改 state.json / events.read" $rc6

reset_wp; rm -rf "$WP/.factory/pump"; qbrief jonly
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
stop_run agy "$PL"; o1=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
ov=$?
[ "$o1$ov" = 00 ] && [ ! -e "$WP/.factory/pump" ]; rc7=$?
ok "Stop 钩子·只有 .factory/queue 没有 .factory/pump 时也判托管并拦下，只读不建 pump 目录" $rc7

# 在跑件数：active_project_leases 与 state.inflight 去重合并
reset_wp
printf '{"inflight":{"jr1":{"pid":1},"jr2":{"pid":2}}}\n' > "$WP/.factory/pump/state.json"
sleep 30 & SP=$!
PYTHONPATH="$H/scripts" python3 - "$WP" "$SP" <<'PY'
import os,sys,time
root,pid=sys.argv[1],int(sys.argv[2])
import placing
row={"place":"local","project":os.path.basename(root),"job":"jr1","engine":"enga","pid":pid,
     "proc_start":placing.process_start(pid),"ts":time.time(),"cpu":1,"mem":1}
placing.write_lease(row)
PY
lw=$?
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
stop_run agy "$PL"; lr=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "在跑 2 件" in d["reason"] and "排队 0 件" in d["reason"], d
PY
lv=$?
kill "$SP" 2>/dev/null; wait "$SP" 2>/dev/null
rm -rf "$CF/leases"
[ "$lw$lr$lv" = 000 ]; rc8=$?
ok "Stop 钩子·在跑件数把占用账和 state.inflight 按活名去重合并（同一件不重复计）" $rc8

# 真监听挂上：双格式放行；写未读事件后即使有监听、无在跑也点名未读条数拦下
reset_wp; qbrief jhold
FAC_PUMP_POLL=0.1 bash "$F" pump 0.06 > "$T/wk-pump2.out" 2>&1 &
PL2=$!
waitfor 'listener_is "$WP" "$PL2" pump' 60; w2=$?
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
stop_run agy "$PL"; a2=$?; ja2="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run claude "$PL"; c2=$?; jc2="$(tr -d ' \n' < "$T/wk-stop.out")"
stout2="$(bash "$F" hook status --root "$WP" 2>&1)"; has "$stout2" "监听：活着" && has "$stout2" "PID=$PL2" && has "$stout2" "失联告警：未触发"; sv2=$?
printf '{"id":1,"t":"2026-01-01T00:00:00Z","job":"","reason":"自检测试","action":"看一眼"}\n' > "$WP/.factory/pump/events.jsonl"
rm -f "$WP/.factory/pump/events.read"
stop_run agy "$PL"; ua=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(d)=={"decision","reason"} and d["decision"]=="continue", d
assert "未读叫醒 1 条" in d["reason"], d["reason"]
PY
ua2=$?
stop_run claude "$PL"; uc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(d)=={"decision","reason"} and d["decision"]=="block", d
assert "未读叫醒 1 条" in d["reason"], d["reason"]
PY
uc2=$?
wait "$PL2" 2>/dev/null
[ "$w2$a2$c2$sv2$ua$ua2$uc$uc2" = 00000000 ] && [ "$ja2" = "{}" ] && [ "$jc2" = "{}" ] && [ ! -e "$WP/.factory/pump/listener.json" ]; rc9=$?
ok "Stop 钩子·挂上真监听后 agy/claude 都放行 {}；有未读叫醒事件时即使监听活着、无在跑也拦下并点名未读 1 条" $rc9

# 防死循环、用户中断、空/坏 payload、plain 格式、从子目录向上找根
reset_wp; qbrief jqloop; rm -f "$WP/.factory/pump/events.jsonl" "$WP/.factory/pump/events.read" "$WP/.factory/pump/listener.json"
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
P_CONT="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"continuationActive":True}))' "$WP")"
P_CANCEL="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"terminationReason":"USER_CANCELED"}))' "$WP")"
P_MAX="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"terminationReason":"MAX_INVOCATIONS"}))' "$WP")"
P_NO="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"terminationReason":"NO_TOOL_CALL"}))' "$WP")"
P_CL="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"stop_hook_active":True}))' "$WP")"
P_CLF="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"stop_hook_active":False}))' "$WP")"
stop_run agy "$P_CONT"; t1=$?; x1="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run agy "$P_CANCEL"; t2=$?; x2="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run agy "$P_MAX"; t3=$?; x3="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run agy "$P_NO"; t4=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue", d
PY
x4=$?
stop_run claude "$P_CL"; t5=$?; x5="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run claude "$P_CLF"; t6=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="block", d
PY
x6=$?
stop_run agy 'not json'; t7=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue", d
PY
x7=$?
stop_run claude ''; t8=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="block", d
PY
x8=$?
mkdir -p "$WP/sub/deep"
(cd "$WP/sub/deep" && printf '{}' | bash "$F" hook stop --format agy > "$T/wk-stop.out" 2>&1); t9=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue", d
PY
x9=$?
stop_run plain "$PL"; t10=$?; po="$(cat "$T/wk-stop.out")"
has "$po" "无人接听" && has "$po" "./fac pump 55"; x10=$?
reset_wp
stop_run plain "$PL"; t11=$?; po2="$(cat "$T/wk-stop.out")"
has "$po2" "正常"; x11=$?
[ "$t1$t2$t3$t4$t5$t6$t7$t8$t9" = 000000000 ] && [ "$x1" = "{}" ] && [ "$x2" = "{}" ] && [ "$x3" = "{}" ] && [ "$x4$x6$x7$x8$x9$x10$x11" = 0000000 ] && [ "$t10" = 2 ] && [ "$t11" = 0 ]; rc10=$?
ok "Stop 钩子·防死循环：agy 的 continuationActive/非 NO_TOOL_CALL 终止原因、claude 的 stop_hook_active 立即放行；NO_TOOL_CALL、空/坏 payload 照常检查；子目录能向上找到根；plain 触发退 2 无问题退 0" $rc10

# 2b. terminationReason 为 null / 空串时不当成用户中断，仍照常检查
reset_wp; qbrief jnull
P_NULL="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"terminationReason":None}))' "$WP")"
P_EMPTY="$(python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],"terminationReason":""}))' "$WP")"
stop_run agy "$P_NULL"; n1=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue", d
PY
nv1=$?
stop_run agy "$P_EMPTY"; n2=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue", d
PY
nv2=$?
[ "$n1$nv1$n2$nv2" = 0000 ]; rc10b=$?
ok "Stop 钩子·agy 的 terminationReason 为 null 或空串时仍按队列失联拦下（只有非空且不是 NO_TOOL_CALL 才放行）" $rc10b

# 2c. payload 的 cwd 找不到项目根（目录已删等）时退回当前工作目录再找
reset_wp; qbrief jcwd
P_GONE="$(python3 -c 'import json; print(json.dumps({"cwd":"/nonexistent-wakehook-cwd"}))')"
(cd "$WP" && printf '%s' "$P_GONE" | bash "$F" hook stop --format agy > "$T/wk-stop.out" 2>&1); c1=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
cv1=$?
(cd "$NF" && printf '%s' "$P_GONE" | bash "$F" hook stop --format agy > "$T/wk-stop.out" 2>&1); c2=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d=={}, d
PY
cv2=$?
[ "$c1$cv1$c2$cv2" = 0000 ]; rc10c=$?
ok "Stop 钩子·payload 的 cwd 不存在或找不到项目根时退回当前工作目录（项目里照常拦下，非工厂目录放行 {}）" $rc10c

# 3. install / uninstall / status：隔离路径、空文件和已有配置、幂等、保留其它字段、不打印敏感内容
AGF="$T/agy-hooks.json"; CLF="$T/claude-settings.json"
hookcfg() { FAC_AGY_HOOKS_FILE="$AGF" FAC_CLAUDE_SETTINGS_FILE="$CLF" bash "$F" hook "$@"; }
: > "$AGF"; : > "$CLF"
outi="$(hookcfg install 2>&1)"; ri=$?
python3 - "$AGF" "$CLF" "$H/scripts/fac" <<'PY'
import json,os,shlex,sys
agf,clf,fac=sys.argv[1],sys.argv[2],os.path.realpath(sys.argv[3])
aj=json.load(open(agf,encoding="utf-8"))
assert set(aj)=={"fac-wake-guard"}, aj
g=aj["fac-wake-guard"]
assert isinstance(g,dict) and set(g)=={"Stop"}, g
st=g["Stop"]
assert isinstance(st,list) and len(st)==1 and st[0]=={"type":"command","command":shlex.quote(fac)+" hook stop --format agy","timeout":10}, st
cj=json.load(open(clf,encoding="utf-8"))
assert set(cj)=={"hooks"}, cj
hk=cj["hooks"]
assert set(hk)=={"Stop"} and isinstance(hk["Stop"],list) and len(hk["Stop"])==1, hk
grp=hk["Stop"][0]
assert isinstance(grp,dict) and isinstance(grp.get("hooks"),list) and len(grp["hooks"])==1, grp
h=grp["hooks"][0]
assert h=={"type":"command","command":shlex.quote(fac)+" hook stop --format claude","timeout":10}, h
PY
vempty=$?
cp "$AGF" "$T/wk-agy1"; cp "$CLF" "$T/wk-cl1"
outi2="$(hookcfg install 2>&1)"; ri2=$?
cmp -s "$AGF" "$T/wk-agy1" && cmp -s "$CLF" "$T/wk-cl1"; same1=$?
[ "$ri$vempty$ri2$same1" = 0000 ]; rc11=$?
ok "钩子安装·空文件安装出合规的 Antigravity hooks.json（顶层 fac-wake-guard.Stop 平铺数组）和 Claude settings.json（hooks.Stop 分组），入口是 scripts/fac 真实绝对路径，重复安装幂等不重复" $rc11

python3 - "$AGF" "$CLF" <<'PY'
import json,sys
agy={"theme":"x","other-hook":{"Stop":[{"type":"command","command":"echo keep","timeout":5}]}}
claude={"theme":"dark","env":{"SECRET":"do-not-print-me"},"permissions":{"allow":["x"]},
        "hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo pre"}]}],
                 "Stop":[{"matcher":"","hooks":[{"type":"command","command":"echo existing","timeout":5}]}]},
        "other":1}
json.dump(agy,open(sys.argv[1],"w",encoding="utf-8"))
json.dump(claude,open(sys.argv[2],"w",encoding="utf-8"))
PY
outf="$(hookcfg install 2>&1)"; rfi=$?
python3 - "$AGF" "$CLF" "$H/scripts/fac" <<'PY'
import json,os,shlex,sys
agf,clf,fac=sys.argv[1],sys.argv[2],os.path.realpath(sys.argv[3])
aj=json.load(open(agf,encoding="utf-8"))
assert aj["theme"]=="x" and aj["other-hook"]["Stop"][0]["command"]=="echo keep", aj
assert aj["fac-wake-guard"]["Stop"][0]["command"]==shlex.quote(fac)+" hook stop --format agy", aj
cj=json.load(open(clf,encoding="utf-8"))
assert cj["theme"]=="dark" and cj["env"]["SECRET"]=="do-not-print-me" and cj["other"]==1, cj
assert cj["permissions"]=={"allow":["x"]}, cj
assert cj["hooks"]["PreToolUse"][0]["hooks"][0]["command"]=="echo pre", cj
st=cj["hooks"]["Stop"]
cmds=[]
for g in st:
    for h in g.get("hooks",[]):
        cmds.append(h.get("command"))
assert "echo existing" in cmds and cmds.count(shlex.quote(fac)+" hook stop --format claude")==1, cmds
PY
vfix=$?
stfi="$(hookcfg status --root "$WP" 2>&1)"; rsfi=$?
has "$stfi" "Antigravity 钩子（${AGF}）：已安装" && has "$stfi" "Claude 钩子（${CLF}）：已安装" && ! has "$stfi" "do-not-print-me" && ! has "$outf" "do-not-print-me" && ! has "$outi" "do-not-print-me"; sec=$?
outf2="$(hookcfg install 2>&1)"; rfi2=$?
python3 - "$AGF" "$CLF" "$H/scripts/fac" <<'PY'
import json,os,shlex,sys
agf,clf,fac=sys.argv[1],sys.argv[2],os.path.realpath(sys.argv[3])
aj=json.load(open(agf,encoding="utf-8"))
assert len(aj["other-hook"]["Stop"])==1 and len(aj["fac-wake-guard"]["Stop"])==1, aj
cj=json.load(open(clf,encoding="utf-8"))
cmds=[]
for g in cj["hooks"]["Stop"]:
    for h in g.get("hooks",[]):
        cmds.append(h.get("command"))
assert cmds.count("echo existing")==1 and cmds.count(shlex.quote(fac)+" hook stop --format claude")==1, cmds
assert len(cj["hooks"]["PreToolUse"])==1 and cj["env"]["SECRET"]=="do-not-print-me", cj
PY
vfix2=$?
[ "$rfi$vfix$rsfi$sec$rfi2$vfix2" = 000000 ] && ! has "$outf2" "do-not-print-me"; rc12=$?
ok "钩子安装·已有其他钩子/字段时保留不破坏，安装和重复安装幂等，status 报已安装且所有输出都不泄漏敏感字段" $rc12

outu="$(hookcfg install --uninstall --target agy 2>&1)"; ru=$?
python3 - "$AGF" "$CLF" <<'PY'
import json,sys
aj=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(aj)=={"theme","other-hook"}, aj
assert aj["other-hook"]["Stop"][0]["command"]=="echo keep", aj
cj=json.load(open(sys.argv[2],encoding="utf-8"))
assert "fac-wake-guard" not in json.dumps(cj), cj
assert cj["hooks"]["Stop"], cj
PY
vu=$?
outu2="$(hookcfg install --uninstall --target claude 2>&1)"; ru2=$?
python3 - "$AGF" "$CLF" <<'PY'
import json,sys
aj=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(aj)=={"theme","other-hook"}, aj
cj=json.load(open(sys.argv[2],encoding="utf-8"))
assert cj["theme"]=="dark" and cj["env"]["SECRET"]=="do-not-print-me" and cj["other"]==1, cj
assert cj["permissions"]=={"allow":["x"]} and cj["hooks"]["PreToolUse"][0]["hooks"][0]["command"]=="echo pre", cj
cmds=[h.get("command") for g in cj["hooks"]["Stop"] for h in g.get("hooks",[])]
assert cmds==["echo existing"], cmds
PY
vu2=$?
stfu="$(hookcfg status --root "$WP" 2>&1)"
has "$stfu" "Antigravity 钩子（${AGF}）：未安装" && has "$stfu" "Claude 钩子（${CLF}）：未安装" && ! has "$outu" "do-not-print-me" && ! has "$outu2" "do-not-print-me"; su=$?
hookcfg install --target agy >/dev/null 2>&1; rt1=$?
python3 - "$AGF" "$CLF" <<'PY'
import json,sys
aj=json.load(open(sys.argv[1],encoding="utf-8"))
assert "fac-wake-guard" in aj, aj
cj=json.load(open(sys.argv[2],encoding="utf-8"))
assert cj=={"theme":"dark","env":{"SECRET":"do-not-print-me"},"permissions":{"allow":["x"]},
            "hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo pre"}]}],
                     "Stop":[{"matcher":"","hooks":[{"type":"command","command":"echo existing","timeout":5}]}]},
            "other":1}, cj
PY
vt=$?
hookcfg install --uninstall --target agy >/dev/null 2>&1; rt2=$?
[ "$ru$vu$ru2$vu2$su$rt1$vt$rt2" = 00000000 ]; rc13=$?
ok "钩子卸载·--uninstall 只删自己保留别的钩子和全部配置字段（agy 只删顶层键、claude 只摘标识命令），--target 单边生效，status 随后报未安装" $rc13

# 3b. status 发现入口路径不存在（工作树被删、路径带空格引号）时提示重装
python3 - "$AGF" "$CLF" <<'PY'
import json,sys
json.dump({"fac-wake-guard":{"Stop":[{"type":"command","command":"'/no such dir/scripts/fac' hook stop --format agy","timeout":10}]}},
          open(sys.argv[1],"w",encoding="utf-8"))
json.dump({"hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"'/no such dir/scripts/fac' hook stop --format claude","timeout":10}]}]}},
          open(sys.argv[2],"w",encoding="utf-8"))
PY
stm="$(hookcfg status --root "$WP" 2>&1)"; rsm=$?
[ "$(printf '%s\n' "$stm" | grep -c '入口不存在')" = 2 ] && has "$stm" "fac hook install" && ! has "$stm" "do-not-print-me"; sm=$?
[ "$rsm$sm" = 00 ]; rc13b=$?
ok "钩子状态·已安装但入口路径不存在时两项都提示入口不存在并请重新 fac hook install，不泄漏配置" $rc13b

# 4. 看板无人接听告警：宽限期默认 300 秒不催新活；FAC_UNATTENDED_S=0 有排队/未读即告警；挂上真监听后消失
mkdir -p "$CF/dispatch"
python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$WP" > "$CF/dispatch/projects"
reset_wp; qbrief jatt
d1="$(bash "$F" dispatch status 2>&1)"; rd1=$?
! has "$d1" "无人接听：有在跑/排队或未读叫醒，但没挂 fac pump 监听"; nd1=$?
d2="$(FAC_UNATTENDED_S=0 bash "$F" dispatch status 2>&1)"; rd2=$?
has "$d2" "无人接听：有在跑/排队或未读叫醒，但没挂 fac pump 监听"; ad2=$?
[ "$rd1$nd1$rd2$ad2" = 0000 ]; rc14=$?
ok "看板告警·新排队的活默认宽限期 300 秒不误报；设 FAC_UNATTENDED_S=0 后无监听且有排队出现“无人接听”提示行" $rc14

reset_wp; qbrief jatt
FAC_PUMP_POLL=0.1 bash "$F" pump 0.05 > "$T/wk-pump3.out" 2>&1 &
PL3=$!
waitfor 'listener_is "$WP" "$PL3" pump' 60; wl3=$?
d3="$(FAC_UNATTENDED_S=0 bash "$F" dispatch status 2>&1)"; rd3=$?
! has "$d3" "无人接听：有在跑/排队或未读叫醒，但没挂 fac pump 监听"; nd3=$?
wait "$PL3" 2>/dev/null
[ "$wl3$rd3$nd3" = 000 ]; rc15=$?
ok "看板告警·挂上真 fac pump 监听后同一项目“无人接听”提示行消失" $rc15

reset_wp; rm -rf "$WP/.factory/queue"; mkdir -p "$WP/.factory/queue"
python3 - "$WP/.factory/pump/events.jsonl" <<'PY'
import json,sys,time
row={"id":1,"t":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime()),"job":"","reason":"自检测试","action":"看一眼"}
open(sys.argv[1],"w",encoding="utf-8").write(json.dumps(row,ensure_ascii=False)+"\n")
PY
rm -f "$WP/.factory/pump/events.read" "$WP/.factory/pump/listener.json"
d4="$(FAC_UNATTENDED_S=0 bash "$F" dispatch status 2>&1)"; rd4=$?
has "$d4" "无人接听：有在跑/排队或未读叫醒，但没挂 fac pump 监听"; nd4=$?
d5="$(bash "$F" dispatch status 2>&1)"; rd5=$?
! has "$d5" "无人接听：有在跑/排队或未读叫醒，但没挂 fac pump 监听"; nd5=$?
[ "$rd4$nd4$rd5$nd5" = 0000 ]; rc16=$?
ok "看板告警·只有未读叫醒事件且无监听时，FAC_UNATTENDED_S=0 也告警，默认宽限期不告警" $rc16

# 5. 静态护栏：0 孤儿、跨平台 0 报错
orph="$(python3 "$H/scripts/orphans.py" "$H" 2>&1)"; orc=$?
port="$(cd "$H" && python3 scripts/portability.py 2>&1)"; prc=$?
[ "$orc$prc" = 00 ] && [ -z "$orph" ] && [ -z "$port" ]; rc17=$?
ok "静态护栏·scripts/orphans.py 0 孤儿、scripts/portability.py 0 报错" $rc17

hout="$(bash "$F" help 2>&1)"; hrc=$?
has "$hout" "fac hook stop|status|install"; hh=$?
[ "$hrc$hh" = 00 ]; rc18=$?
ok "fac help·列出 fac hook 入口" $rc18

# 6. FAC_NO_WAKE_HOOK=1/on/true 直接放行；0 照旧拦截
reset_wp; qbrief jnw
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
nwbad=""
for v in 1 on true; do
  FAC_NO_WAKE_HOOK="$v" stop_run agy "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"
  [ "$r$j" = "0{}" ] || nwbad="$nwbad agy-$v=$r/$j"
  FAC_NO_WAKE_HOOK="$v" stop_run claude "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"
  [ "$r$j" = "0{}" ] || nwbad="$nwbad claude-$v=$r/$j"
done
FAC_NO_WAKE_HOOK=1 stop_run plain "$PL"; r=$?; po="$(cat "$T/wk-stop.out")"
[ "$r" = 0 ] && has "$po" '已跳过' || nwbad="$nwbad plain=$r/$po"
FAC_NO_WAKE_HOOK=0 stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || nwbad="$nwbad off=$r/$vr"
[ -z "$nwbad" ]; ok "Stop 钩子·FAC_NO_WAKE_HOOK=1/on/true 直接放行（agy/claude 输出 {} 退 0，plain 打印“已跳过”退 0），设 0 照旧按排队拦下 $nwbad" $?

# 7. 换棒宽限：listener.json 虽是死/非活跃 PID，但 updated_at/exited_at（或文件 mtime）还在宽限内且无未读叫醒 → 放行；
#    超过宽限、FAC_WAKE_GRACE_S=0 关闭、或有未读叫醒 → 立即按原规则拦截（负向核对：不判宽限，宽限内第一条红；宽限不看时间一直放行，超宽限那条红；没排除未读，未读那条红）
reset_wp; qbrief jgrace; rm -f "$WP/.factory/pump/listener.json" "$WP/.factory/pump/events.jsonl" "$WP/.factory/pump/events.read"
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
wk_listener_dead() { python3 - "$WP" "$1" "$2" "$3" <<'PY'
import json,os,subprocess,sys,time
root,field,off,mt=sys.argv[1],sys.argv[2],float(sys.argv[3]),sys.argv[4]
p=subprocess.Popen(["true"]); p.wait()
row={"pid":p.pid,"started_at":"2026-01-01T00:00:00Z","deadline":None,"mode":"pump"}
if field in ("updated_at","exited_at"):
    row[field]=time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime(time.time()+off))
path=os.path.join(root,".factory","pump","listener.json")
open(path,"w",encoding="utf-8").write(json.dumps(row))
if mt != "keep":
    t=time.time()+float(mt); os.utime(path,(t,t))
PY
}
gbad=""
# exited_at 刚刚（文件 mtime 也刚刚）：放行
wk_listener_dead exited_at -2 -2
stop_run agy "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad fresh-exited=$r/$j"
stop_run claude "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad fresh-claude=$r/$j"
stop_run plain "$PL"; r=$?; po="$(cat "$T/wk-stop.out")"; [ "$r" = 0 ] && ! has "$po" '无人接听' || gbad="$gbad fresh-plain=$r/$po"
# updated_at 30 秒前、文件 mtime 拨到 2 分钟前：仍按 updated_at 算在 60 秒宽限内
wk_listener_dead updated_at -30 -120
stop_run agy "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad updated30=$r/$j"
# 没有字段，靠文件 mtime：刚刚放行，拨回 120 秒超宽限就拦
wk_listener_dead none 0 0
stop_run agy "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad mtime-fresh=$r/$j"
FAC_WAKE_GRACE_S=0 stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad grace0=$r/$vr"
wk_listener_dead none 0 -120
stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad mtime-old=$r/$vr"
# exited_at 120 秒前（文件 mtime 拨到现在也按字段算超宽限）
wk_listener_dead exited_at -120 0
stop_run plain "$PL"; r=$?; po="$(cat "$T/wk-stop.out")"
[ "$r" = 2 ] && has "$po" '无人接听' || gbad="$gbad exited-old=$r/$po"
# 宽限内但有未读叫醒事件：立即拦
wk_listener_dead exited_at -2 -2
python3 - "$WP/.factory/pump/events.jsonl" <<'PY'
import json,sys,time
row={"id":1,"t":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime()),"job":"","reason":"自检测试","action":"看一眼"}
open(sys.argv[1],"w",encoding="utf-8").write(json.dumps(row,ensure_ascii=False)+"\n")
PY
rm -f "$WP/.factory/pump/events.read"
stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "未读叫醒 1 条" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad unread=$r/$vr"
[ -z "$gbad" ]; ok "Stop 钩子·换棒宽限：listener.json 是非活跃 PID 但 updated_at/exited_at（或文件 mtime）在默认 60 秒内且无未读叫醒时放行（agy/claude {}、plain 正常退 0）；超过宽限、FAC_WAKE_GRACE_S=0 关闭、或存在未读叫醒时立即按原规则拦截 $gbad" $?

# 7b. 真 fac pump 正常到点退出：listener.json 照旧删掉，listener.last.json 记下 exited_at/pid；
#     立刻调 fac hook stop 在宽限内放行，把 exited_at 改旧超宽限后必拦（负向：不写 last 或宽限不看 last 都红）
reset_wp; qbrief jlast; rm -f "$WP/.factory/pump/listener.json" "$WP/.factory/pump/listener.last.json" "$WP/.factory/pump/events.jsonl" "$WP/.factory/pump/events.read"
FAC_PUMP_POLL=0.1 bash "$F" pump 0.01 > "$T/wk-pump-last.out" 2>&1; rlp=$?
python3 - "$WP" <<'PY'
import json,os,sys,time
root=sys.argv[1]
p=os.path.join(root,".factory","pump","listener.json")
lp=os.path.join(root,".factory","pump","listener.last.json")
assert not os.path.exists(p), "正常到点退出后 listener.json 应已删除"
assert os.path.isfile(lp), "正常到点退出后应留下 listener.last.json"
d=json.load(open(lp,encoding="utf-8"))
assert isinstance(d.get("pid"),int) and isinstance(d.get("exited_at"),(int,float)), d
assert abs(time.time()-float(d["exited_at"])) < 60, d
PY
vlast=$?
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
stop_run agy "$PL"; la=$?; lja="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run claude "$PL"; lc=$?; ljc="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run plain "$PL"; lpr=$?; lpo="$(cat "$T/wk-stop.out")"
python3 - "$WP/.factory/pump/listener.last.json" <<'PY'
import json,sys,time
p=sys.argv[1]
d=json.load(open(p,encoding="utf-8"))
d["exited_at"]=time.time()-120
open(p,"w",encoding="utf-8").write(json.dumps(d))
PY
stop_run agy "$PL"; oa=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
voa=$?
stop_run plain "$PL"; opr=$?; opo="$(cat "$T/wk-stop.out")"
[ "$rlp$vlast$la$lc$lpr$oa$voa" = 0000000 ] && [ "$lja" = "{}" ] && [ "$ljc" = "{}" ] \
  && ! has "$lpo" '无人接听' && has "$opo" '无人接听' && [ "$opr" = 2 ]; rc7b=$?
ok "Stop 钩子·真 fac pump 正常到点退出后删 listener.json 并原子写 listener.last.json；宽限内立即放行（agy/claude {}、plain 正常退 0），把 exited_at 改旧超宽限后必拦（agy continue、plain 退 2）" $rc7b
