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
stop_run_unset() { local fmt="$1" payload="$2"; shift 2; ( unset FAC_WAKE_GRACE_S; printf '%s' "$payload" | bash "$F" hook stop --format "$fmt" "$@" > "$T/wk-stop.out" 2> "$T/wk-stop.err" ); return $?; }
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

# 7. 换棒宽限（opt-in）：仅显式 FAC_WAKE_GRACE_S 设正数才开启；60 秒宽限内且无未读叫醒时，
#    listener.json 虽是死/非活跃 PID 但 updated_at/exited_at（或文件 mtime）还在宽限内 → 放行；
#    超过宽限、设 0/负数/非法值、或有未读叫醒 → 立即按原规则拦截（负向核对：不判宽限，宽限内第一条红；宽限不看时间一直放行，超宽限那条红；没排除未读，未读那条红）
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
# 显式 FAC_WAKE_GRACE_S=60：exited_at 刚刚（文件 mtime 也刚刚）：放行
wk_listener_dead exited_at -2 -2
FAC_WAKE_GRACE_S=60 stop_run agy "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad grace60-exited=$r/$j"
FAC_WAKE_GRACE_S=60 stop_run claude "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad grace60-claude=$r/$j"
FAC_WAKE_GRACE_S=60 stop_run plain "$PL"; r=$?; po="$(cat "$T/wk-stop.out")"; [ "$r" = 0 ] && ! has "$po" '无人接听' || gbad="$gbad grace60-plain=$r/$po"
# updated_at 30 秒前、文件 mtime 拨到 2 分钟前：仍按 updated_at 算在 60 秒宽限内
wk_listener_dead updated_at -30 -120
FAC_WAKE_GRACE_S=60 stop_run agy "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad updated30=$r/$j"
# 没有字段，靠文件 mtime：刚刚在宽限内放行
wk_listener_dead none 0 0
FAC_WAKE_GRACE_S=60 stop_run agy "$PL"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"; [ "$r$j" = "0{}" ] || gbad="$gbad mtime-fresh=$r/$j"
# 同一份刚退出记录，设 0 / 负数 / 非法值都按默认关闭立即拦
FAC_WAKE_GRACE_S=0 stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad grace0=$r/$vr"
FAC_WAKE_GRACE_S=-5 stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad grace-neg=$r/$vr"
FAC_WAKE_GRACE_S=abc stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad grace-bad=$r/$vr"
# 宽限设 60 但文件 mtime 120 秒前 → 超宽限拦
wk_listener_dead none 0 -120
FAC_WAKE_GRACE_S=60 stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad mtime-old=$r/$vr"
# exited_at 120 秒前（文件 mtime 拨到现在也按字段算超宽限）→ plain 退 2
wk_listener_dead exited_at -120 0
FAC_WAKE_GRACE_S=60 stop_run plain "$PL"; r=$?; po="$(cat "$T/wk-stop.out")"
[ "$r" = 2 ] && has "$po" '无人接听' || gbad="$gbad exited-old=$r/$po"
# 宽限内但有未读叫醒事件：立即拦
wk_listener_dead exited_at -2 -2
python3 - "$WP/.factory/pump/events.jsonl" <<'PY'
import json,sys,time
row={"id":1,"t":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime()),"job":"","reason":"自检测试","action":"看一眼"}
open(sys.argv[1],"w",encoding="utf-8").write(json.dumps(row,ensure_ascii=False)+"\n")
PY
rm -f "$WP/.factory/pump/events.read"
FAC_WAKE_GRACE_S=60 stop_run agy "$PL"; r=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "未读叫醒 1 条" in d["reason"], d
PY
vr=$?; [ "$r" = 0 ] && [ "$vr" = 0 ] || gbad="$gbad unread=$r/$vr"
[ -z "$gbad" ]; ok "Stop 钩子·换棒宽限（显式 FAC_WAKE_GRACE_S=60 才开启）：listener.json 是非活跃 PID 但 updated_at/exited_at（或文件 mtime）在 60 秒内且无未读叫醒时放行（agy/claude {}、plain 正常退 0）；超过宽限、设 0/负数/非法值、或存在未读叫醒时立即按原规则拦截 $gbad" $?

# 7b. 真 fac pump 正常到点退出：listener.json 照旧删掉，listener.last.json 记下 exited_at/pid；
#     默认不设 FAC_WAKE_GRACE_S 时立刻必拦；显式 FAC_WAKE_GRACE_S=60 时宽限内放行，把 exited_at 改旧超宽限后必拦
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
stop_run_unset agy "$PL"; da=$?; cp "$T/wk-stop.out" "$T/wk-stop-7b-da.json"
stop_run_unset claude "$PL"; dc=$?; cp "$T/wk-stop.out" "$T/wk-stop-7b-dc.json"
stop_run_unset plain "$PL"; dpr=$?; dpo="$(cat "$T/wk-stop.out")"
FAC_WAKE_GRACE_S=60 stop_run agy "$PL"; la=$?; lja="$(tr -d ' \n' < "$T/wk-stop.out")"
FAC_WAKE_GRACE_S=60 stop_run claude "$PL"; lc=$?; ljc="$(tr -d ' \n' < "$T/wk-stop.out")"
FAC_WAKE_GRACE_S=60 stop_run plain "$PL"; lpr=$?; lpo="$(cat "$T/wk-stop.out")"
python3 - "$WP/.factory/pump/listener.last.json" <<'PY'
import json,sys,time
p=sys.argv[1]
d=json.load(open(p,encoding="utf-8"))
d["exited_at"]=time.time()-120
open(p,"w",encoding="utf-8").write(json.dumps(d))
PY
FAC_WAKE_GRACE_S=60 stop_run agy "$PL"; oa=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
voa=$?
FAC_WAKE_GRACE_S=60 stop_run plain "$PL"; opr=$?; opo="$(cat "$T/wk-stop.out")"
python3 - "$T/wk-stop-7b-da.json" "$T/wk-stop-7b-dc.json" <<'PY'
import json,sys
a=json.load(open(sys.argv[1],encoding="utf-8")); c=json.load(open(sys.argv[2],encoding="utf-8"))
assert a.get("decision")=="continue" and "排队 1 件" in a.get("reason",""), a
assert c.get("decision")=="block" and "排队 1 件" in c.get("reason",""), c
PY
vdj=$?
[ "$rlp$vlast" = 00 ] && [ "$da$dc$vdj" = 000 ] && [ "$dpr" = 2 ] && has "$dpo" '无人接听' \
  && [ "$la$lc$lpr" = 000 ] && [ "$lja" = "{}" ] && [ "$ljc" = "{}" ] && ! has "$lpo" '无人接听' \
  && [ "$oa$voa$opr" = 002 ] && has "$opo" '无人接听'; rc7b=$?
ok "Stop 钩子·真 fac pump 正常到点退出后删 listener.json 并原子写 listener.last.json；默认关闭宽限立刻拦（agy continue、claude block、plain 退 2），显式 FAC_WAKE_GRACE_S=60 宽限内放行（agy/claude {}、plain 正常退 0），把 exited_at 改旧超宽限后必拦（agy continue、plain 退 2）" $rc7b

# 7c. #137 回归：默认不设 FAC_WAKE_GRACE_S 时换棒宽限关闭；旧泵 10 秒前刚退出（listener.last.json 的 exited_at = now - 10s，
#     listener.json 已删）、无未读叫醒但有排队活，agy/claude/plain 三格式一律立刻拦截，绝不放行 {}
reset_wp; qbrief jstop137; rm -f "$WP/.factory/pump/listener.json" "$WP/.factory/pump/listener.last.json" "$WP/.factory/pump/events.jsonl" "$WP/.factory/pump/events.read"
python3 - "$WP" <<'PY'
import json,os,subprocess,sys,time
root=sys.argv[1]
p=subprocess.Popen(["true"]); p.wait()
lp=os.path.join(root,".factory","pump","listener.last.json")
with open(lp,"w",encoding="utf-8") as f:
    json.dump({"exited_at":time.time()-10,"pid":p.pid},f)
PY
c137w=$?
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
stop_run_unset agy "$PL"; r137a=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"] and "未读叫醒 0 条" in d["reason"], d
PY
v137a=$?
stop_run_unset claude "$PL"; r137c=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="block" and "排队 1 件" in d["reason"] and "未读叫醒 0 条" in d["reason"], d
PY
v137c=$?
stop_run_unset plain "$PL"; r137p=$?; po137="$(cat "$T/wk-stop.out")"
[ "$r137p" = 2 ] && has "$po137" '无人接听' && ! has "$po137" '正常'; v137p=$?
[ "$c137w" = 0 ] && [ "$r137a$v137a$r137c$v137c" = 0000 ] && [ "$r137p" = 2 ] && [ "$v137p" = 0 ]; rc7c=$?
ok "Stop 钩子·#137 回归：默认不设 FAC_WAKE_GRACE_S 时换棒宽限关闭，listener.json 已删且 listener.last.json 的 exited_at 在 10 秒前、无未读叫醒但有排队，agy 返回 continue、claude 返回 block、plain 退 2，绝不放行 {}" $rc7c

# 7d. #137 回归：默认下死 PID 的 listener.json 仅在 10 秒前更新（updated_at / exited_at / mtime 都是 now - 10s），
#     无未读叫醒但有排队，agy/claude/plain 三格式仍一律立刻拦截
reset_wp; qbrief jstop137b; rm -f "$WP/.factory/pump/listener.last.json" "$WP/.factory/pump/events.jsonl" "$WP/.factory/pump/events.read"
wk_listener_dead updated_at -10 -10
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
stop_run_unset agy "$PL"; r137da=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"] and "未读叫醒 0 条" in d["reason"], d
PY
v137da=$?
stop_run_unset claude "$PL"; r137dc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="block" and "排队 1 件" in d["reason"] and "未读叫醒 0 条" in d["reason"], d
PY
v137dc=$?
stop_run_unset plain "$PL"; r137dp=$?; po137d="$(cat "$T/wk-stop.out")"
[ "$r137dp" = 2 ] && has "$po137d" '无人接听' && ! has "$po137d" '正常'; v137dp=$?
[ "$r137da$v137da$r137dc$v137dc" = 0000 ] && [ "$r137dp" = 2 ] && [ "$v137dp" = 0 ]; rc7d=$?
ok "Stop 钩子·#137 回归：默认下死 PID 的 listener.json 10 秒前刚更新、无未读叫醒但有排队，agy 仍 continue、claude 仍 block、plain 仍退 2，绝不放行 {}" $rc7d

# 8. 主幕僚心跳与看门狗（#82）：heartbeat 落盘、正常/未启用、三种卡死触发、idle 不判、阈值 env/参数、status 展示
wk_hb_write() { python3 - "$WP" "$1" "$2" "$3" "${4:--}" <<'PY'
import json,os,socket,sys,time
root,age,pid,state,host=sys.argv[1],float(sys.argv[2]),int(sys.argv[3]),sys.argv[4],sys.argv[5]
if host == "-": host=socket.gethostname()
row={"ts":time.time()-age,"pid":pid,"state":state,"host":host}
p=os.path.join(root,".factory","pump","lead-heartbeat.json")
os.makedirs(os.path.dirname(p),exist_ok=True)
json.dump(row,open(p,"w",encoding="utf-8"))
PY
}
wk_watch() { bash "$F" hook watchdog --root "$WP" "$@" > "$T/wk-wd.out" 2> "$T/wk-wd.err"; return $?; }
wk_dead_pid() { python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)'; }
wk_heartbeat_file() { python3 -c 'import json,os,sys; print(os.path.join(sys.argv[1],".factory","pump","lead-heartbeat.json"))' "$WP"; }

reset_wp; rm -f "$WP/.factory/pump/lead-heartbeat.json" "$WP/.factory/pump/lead-watchdog.json"
env -u FAC_LEAD_PID bash "$F" hook heartbeat --root "$WP" > "$T/wk-hb.out" 2>&1; hb_rc=$?
python3 - "$WP" <<'PY'
import json,os,socket,sys,time
p=os.path.join(sys.argv[1],".factory","pump","lead-heartbeat.json")
d=json.load(open(p,encoding="utf-8"))
assert set(d)=={"ts","state","host"}, d
assert isinstance(d["ts"],(int,float)) and abs(time.time()-d["ts"]) < 30, d
assert d["state"]=="working" and d["host"]==socket.gethostname(), d
PY
hb_v=$?
(cd "$WP" && env -u FAC_LEAD_PID bash "$F" hook heartbeat --state idle >/dev/null 2>&1); hbi_rc=$?
python3 - "$WP" <<'PY'
import json,os,sys
d=json.load(open(os.path.join(sys.argv[1],".factory","pump","lead-heartbeat.json"),encoding="utf-8"))
assert d["state"]=="idle", d
PY
hbi_v=$?
[ "$hb_rc$hb_v$hbi_rc$hbi_v" = 0000 ]; rc19=$?
ok "主幕僚心跳·fac hook heartbeat 写 <项目根>/.factory/pump/lead-heartbeat.json（缺省只有 ts/state/host 不记 PID，默认 working），--state idle 更新状态，不带 --root 时从当前项目向上找根" $rc19

reset_wp; rm -f "$WP/.factory/pump/lead-heartbeat.json" "$WP/.factory/pump/lead-watchdog.json"
st_none="$(bash "$F" hook status --root "$WP" 2>&1)"; st_none_rc=$?
wk_watch --json; none_rc=$?
has "$st_none" "主幕僚心跳：未启用"; st_none_has=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(d)=={"stalled","reason","stale_s"}, d
assert d["stalled"] is False and d["stale_s"]==1800, d
PY
none_v=$?
bash "$F" hook heartbeat --root "$WP" >/dev/null 2>&1; hb2_rc=$?
wk_watch --json; fresh_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False and "正常" in d["reason"], d
PY
fresh_v=$?
st_fresh="$(bash "$F" hook status --root "$WP" 2>&1)"; has "$st_fresh" "主幕僚心跳：正常"; st_fresh_has=$?
[ "$st_none_rc$none_rc$st_none_has$none_v$hb2_rc$fresh_rc$fresh_v$st_fresh_has" = 00000000 ]; rc20=$?
ok "主幕僚看门狗·无心跳退 0 且 status 显示“主幕僚心跳：未启用”；刚写 working 心跳退 0（--json 恰好 stalled/reason/stale_s 且 stalled=false），status 显示“主幕僚心跳：正常”" $rc20

# 10. 三种卡死触发：未读叫醒 / 无监听且有排队（监听活着不误报） / 本机记录 PID 已死；idle 不判
reset_wp; sleep 30 & wk_lp1=$!
wk_hb_write 100 "$wk_lp1" working
python3 - "$WP/.factory/pump/events.jsonl" <<'PY'
import json,sys,time
row={"id":1,"t":time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime()),"job":"","reason":"自检未读","action":"看一眼"}
open(sys.argv[1],"w",encoding="utf-8").write(json.dumps(row,ensure_ascii=False)+"\n")
PY
rm -f "$WP/.factory/pump/events.read"
wk_watch --stale-s 30 --json; un_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and d["stale_s"]==30, d
for x in ("未读叫醒", "恢复", "fac hook heartbeat", "./fac pump 55"):
    assert x in d["reason"], (x, d["reason"])
PY
un_v=$?
st_stall="$(FAC_LEAD_STALE_S=30 bash "$F" hook status --root "$WP" 2>&1)"; has "$st_stall" "主幕僚心跳：疑似断流"; st_stall_has=$?
kill "$wk_lp1" 2>/dev/null; wait "$wk_lp1" 2>/dev/null

reset_wp; qbrief jwd; sleep 30 & wk_lp2=$!
wk_hb_write 100 "$wk_lp2" working
wk_watch --stale-s 30 --json; q_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and "没有活着的 fac pump 监听" in d["reason"] and "排队 1 件" in d["reason"], d
PY
q_v=$?
# 挂上真监听后同样过期心跳不误报
FAC_PUMP_POLL=0.1 bash "$F" pump 0.05 > "$T/wk-wd-pump.out" 2>&1 & wk_pl=$!
waitfor 'listener_is "$WP" "$wk_pl" pump' 60; wk_lw=$?
wk_watch --stale-s 30 --json; q_alive_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False, d
PY
q_alive_v=$?
kill -TERM "$wk_pl" 2>/dev/null; wait "$wk_pl" 2>/dev/null
kill "$wk_lp2" 2>/dev/null; wait "$wk_lp2" 2>/dev/null
[ "$un_rc$un_v$st_stall_has$q_rc$q_v$wk_lw$q_alive_rc$q_alive_v" = 30030000 ]; rc21=$?
ok "主幕僚看门狗·卡死触发：过期 working + 未读叫醒（活 PID 也判）退 3、status 显示疑似断流；过期 working + 无监听且有排队退 3；挂上真 fac pump 监听后同样条件退 0 不误报" $rc21

reset_wp
wk_dp="$(wk_dead_pid)"
wk_hb_write 100 "$wk_dp" working
wk_watch --stale-s 30 --json; dead_rc=$?
python3 - "$T/wk-wd.out" "$wk_dp" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and ("PID "+sys.argv[2]) in d["reason"] and "已不存在" in d["reason"], d
PY
dead_v=$?
# 正常活着 PID + 无未读/无活/无监听：不判卡死
sleep 30 & wk_lp3=$!
wk_hb_write 100 "$wk_lp3" working
wk_watch --stale-s 30 --json; live_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False, d
PY
live_v=$?
# 状态 idle + 过期 + 死 PID + 排队也不判卡死
qbrief jidle
wk_hb_write 100 "$wk_dp" idle
wk_watch --stale-s 30 --json; idle_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False, d
PY
idle_v=$?
kill "$wk_lp3" 2>/dev/null; wait "$wk_lp3" 2>/dev/null
[ "$dead_rc$dead_v$live_rc$live_v$idle_rc$idle_v" = 300000 ]; rc22=$?
ok "主幕僚看门狗·过期 working 且本机记录的 PID 已死（无未读、无排队）退 3 并点名 PID；PID 活着且无其它迹象退 0；idle 即使过期、死 PID、有排队也不判卡死" $rc22

# 11. 阈值：FAC_LEAD_STALE_S 覆盖默认，--stale-s 盖过环境变量
reset_wp
wk_dp2="$(wk_dead_pid)"
wk_hb_write 20 "$wk_dp2" working
FAC_LEAD_STALE_S=10 wk_watch --json; env_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and d["stale_s"]==10, d
PY
env_v=$?
FAC_LEAD_STALE_S=100 wk_watch --stale-s 10 --json; cli_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and d["stale_s"]==10, d
PY
cli_v=$?
FAC_LEAD_STALE_S=100 wk_watch --json; env_ok_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False and d["stale_s"]==100, d
PY
env_ok_v=$?
[ "$env_rc$env_v$cli_rc$cli_v$env_ok_rc$env_ok_v" = 303000 ]; rc23=$?
ok "主幕僚看门狗·超过阈值才判卡死：FAC_LEAD_STALE_S=10 覆盖默认 1800（stale_s=10）；命令行 --stale-s 10 盖过 FAC_LEAD_STALE_S=100；阈值放大到 100 时同一份 20 秒心跳退 0" $rc23

# 12. 外部回调：--notify-cmd 与 FAC_LEAD_NOTIFY_CMD，首次触发一次、冷却期不刷屏、argv 带空格路径/参数安全、--json 不被回调输出污染
reset_wp
wk_dp3="$(wk_dead_pid)"
wk_hb_write 100 "$wk_dp3" working
ND="$T/wk notify"; mkdir -p "$ND"
cat > "$ND/notify.sh" <<'E'
#!/bin/sh
printf '%s\n' "$*" >> "$NOTIFY_LOG_FILE"
echo 'callback-output-must-not-pollute-json'
E
chmod +x "$ND/notify.sh"
wk_nlog="$T/wk-notify.log"; : > "$wk_nlog"; export NOTIFY_LOG_FILE="$wk_nlog"
wk_watch --stale-s 30 --json --notify-cmd "'$ND/notify.sh' hello world"; n1_rc=$?
python3 - "$T/wk-wd.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert set(d)=={"stalled","reason","stale_s"} and d["stalled"] is True, d
PY
n1_v=$?
wk_watch --stale-s 30 --json --notify-cmd "'$ND/notify.sh' hello world"; n2_rc=$?
n1="$(wc -l < "$wk_nlog" | tr -d ' ')"
python3 - "$WP/.factory/pump/lead-watchdog.json" <<'PY'
import json,os,sys,time
p=sys.argv[1]
d=json.load(open(p,encoding="utf-8"))
assert isinstance(d.get("last_notify_ts"),(int,float)) and time.time()-d["last_notify_ts"] < 120, d
d["last_notify_ts"]=time.time()-4000
json.dump(d,open(p,"w",encoding="utf-8"))
PY
wk_m=$?
wk_watch --stale-s 30 --json --notify-cmd "'$ND/notify.sh' hello world"; n3_rc=$?
n2="$(wc -l < "$wk_nlog" | tr -d ' ')"
rm -f "$WP/.factory/pump/lead-watchdog.json"
FAC_LEAD_NOTIFY_CMD="'$ND/notify.sh' from-env" wk_watch --stale-s 30 --json; n4_rc=$?
n3="$(wc -l < "$wk_nlog" | tr -d ' ')"
# 心跳恢复后不触发
bash "$F" hook heartbeat --root "$WP" >/dev/null 2>&1
wk_watch --stale-s 30 --json --notify-cmd "'$ND/notify.sh' fresh"; nf_rc=$?
n4="$(wc -l < "$wk_nlog" | tr -d ' ')"
python3 - "$wk_nlog" "$n1" "$n2" "$n3" "$n4" <<'PY'
import sys
lines=open(sys.argv[1],encoding="utf-8").read().splitlines()
n1,n2,n3,n4=[int(x) for x in sys.argv[2:6]]
assert n1==1 and n2==2 and n3==3 and n4==3, (n1,n2,n3,n4,lines)
assert lines == ["hello world","hello world","from-env"], lines
PY
nv=$?
[ "$n1_rc$n1_v$n2_rc$wk_m$n3_rc$n4_rc$nf_rc$nv" = "30303300" ] && [ "$n3" = 3 ] && [ "$n4" = 3 ]; rc24=$?
ok "主幕僚看门狗·外部回调：--notify-cmd 与 FAC_LEAD_NOTIFY_CMD 都触发（带空格路径和多个参数按 argv 安全调用），首次触发 1 次、冷却期不重复、冷却过期后再触发，--json 输出不被回调内容污染，心跳恢复后不触发" $rc24

# 13. 独立入口自读配置：./fac hook watchdog/status 读项目 .factory/config（只认 PROJECT_KEYS）与机器 config（机器级键），命令行环境变量优先
CFCFG="$CF/config"; CFBAK="$T/wk-cfg.bak"; rm -f "$CFBAK"; [ -f "$CFCFG" ] && cp "$CFCFG" "$CFBAK"
rm -f "$CFCFG"
reset_wp; wk_dp4="$(wk_dead_pid)"; wk_hb_write 100 "$wk_dp4" working
rm -f "$WP/.factory/config"
mkdir -p "$WP/.factory"; printf 'FAC_LEAD_STALE_S=10\n' > "$WP/.factory/config"
wk_watch --json; c13_proj_rc=$?
python3 - "$T/wk-wd.out" <<'PY_WKCFG'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and d["stale_s"]==10, d
PY_WKCFG
c13_proj_v=$?
st_cfg="$(bash "$F" hook status --root "$WP" 2>&1)"; has "$st_cfg" "主幕僚心跳：疑似断流"; c13_status_has=$?
FAC_LEAD_STALE_S=200 wk_watch --json; c13_cli_rc=$?
python3 - "$T/wk-wd.out" <<'PY_WKCFG'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False and d["stale_s"]==200, d
PY_WKCFG
c13_cli_v=$?
rm -f "$WP/.factory/config"
wk_hb_write 2000 "$wk_dp4" working
wk_watch --json; c13_default_rc=$?
python3 - "$T/wk-wd.out" <<'PY_WKCFG'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and d["stale_s"]==1800, d
PY_WKCFG
c13_default_v=$?
rm -f "$WP/.factory/config"
# 机器 config 的 FAC_LEAD_NOTIFY_CMD 生效；项目 .factory/config 写同一个机器级键不算（机器配置没写时不触发回调）
ND2="$T/wk cfg notify"; mkdir -p "$ND2"
cat > "$ND2/n.sh" <<'E'
#!/bin/sh
printf '%s\n' "$*" >> "$NOTIFY_LOG_FILE"
E
chmod +x "$ND2/n.sh"
: > "$T/wk-cfg-notify.log"; export NOTIFY_LOG_FILE="$T/wk-cfg-notify.log"
printf 'FAC_LEAD_NOTIFY_COOLDOWN_S=0\nFAC_LEAD_NOTIFY_CMD=%s\n' "'$ND2/n.sh' from-machine" > "$CFCFG"
printf 'FAC_LEAD_NOTIFY_CMD=%s\n' "'$ND2/n.sh' from-project" > "$WP/.factory/config"
rm -f "$WP/.factory/pump/lead-watchdog.json"
wk_watch --stale-s 30 --json; c13_notify_rc=$?
c13_log1="$(cat "$T/wk-cfg-notify.log")"
rm -f "$CFCFG" "$WP/.factory/config" "$WP/.factory/pump/lead-watchdog.json"
: > "$T/wk-cfg-notify.log"
printf 'FAC_LEAD_NOTIFY_CMD=%s\n' "'$ND2/n.sh' from-project-only" > "$WP/.factory/config"
wk_watch --stale-s 30 --json; c13_projonly_rc=$?
c13_log2="$(cat "$T/wk-cfg-notify.log")"
rm -f "$WP/.factory/config"
# status 的机器配置也由 hook.py 自读：FAC_AGY_HOOKS_FILE 来自机器 config
printf 'FAC_AGY_HOOKS_FILE=%s\n' "$T/custom-hooks.json" > "$CFCFG"
st_hooks="$(bash "$F" hook status --root "$WP" 2>&1)"; has "$st_hooks" "$T/custom-hooks.json"; c13_hooks_has=$?
rm -f "$CFCFG"; [ -f "$CFBAK" ] && cp "$CFBAK" "$CFCFG"
[ "$c13_default_rc" = 3 ] && [ "$c13_default_v" = 0 ] && [ "$c13_proj_rc" = 3 ] && [ "$c13_proj_v" = 0 ] \
  && [ "$c13_status_has" = 0 ] && [ "$c13_cli_rc" = 0 ] && [ "$c13_cli_v" = 0 ] \
  && [ "$c13_notify_rc" = 3 ] && [ "$c13_projonly_rc" = 3 ] && [ "$c13_hooks_has" = 0 ] \
  && [ "$c13_log1" = "from-machine" ] && [ -z "$c13_log2" ]; c13_rc=$?
ok "独立入口自读配置·./fac hook watchdog 读项目 .factory/config 的 FAC_LEAD_STALE_S=10（阈值变 10）、命令行 FAC_LEAD_STALE_S=200 优先；status 同样读项目配置显示疑似断流；机器 config 的 FAC_LEAD_NOTIFY_CMD 触发回调，项目配置写机器级 FAC_LEAD_NOTIFY_CMD 不算；机器配置 FAC_AGY_HOOKS_FILE 在 status 生效" $c13_rc

# 13b. hook stop / install 也在执行前加载机器与项目分层配置：机器 config 的 FAC_NO_WAKE_HOOK=on 对 stop 生效；
#      FAC_WAKE_GRACE_S 默认关闭，只有机器 config（或环境变量）显式设 60 才开启宽限，项目 .factory/config 写不算；
#      FAC_AGY_HOOKS_FILE 对 install 生效；项目 .factory/config 写机器级键不算
CFCFG="$CF/config"; CFBAK2="$T/wk-cfg2.bak"; rm -f "$CFBAK2"; [ -f "$CFCFG" ] && cp "$CFCFG" "$CFBAK2"; rm -f "$CFCFG"
reset_wp; qbrief jnwcfg
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
FAC_NO_WAKE_HOOK= stop_run agy "$PL"; c13b_base_rc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
c13b_base_v=$?
printf 'FAC_NO_WAKE_HOOK=on\n' > "$WP/.factory/config"
FAC_NO_WAKE_HOOK= stop_run agy "$PL"; c13b_proj_rc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
c13b_proj_v=$?
rm -f "$WP/.factory/config"
printf 'FAC_NO_WAKE_HOOK=on\n' > "$CFCFG"
FAC_NO_WAKE_HOOK= stop_run agy "$PL"; c13b_na_rc=$?
c13b_na_json="$(tr -d ' \n' < "$T/wk-stop.out")"
FAC_NO_WAKE_HOOK= stop_run claude "$PL"; c13b_nc_rc=$?
c13b_nc_json="$(tr -d ' \n' < "$T/wk-stop.out")"
FAC_NO_WAKE_HOOK= stop_run plain "$PL"; c13b_np_rc=$?
c13b_np_out="$(cat "$T/wk-stop.out")"
rm -f "$CFCFG"
reset_wp; qbrief jgracecfg; wk_listener_dead exited_at -2 -2
payload_cwd > "$T/wk-payload.json"; PL="$(cat "$T/wk-payload.json")"
FAC_WAKE_GRACE_S= stop_run agy "$PL"; c13b_gb_rc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
c13b_gb_v=$?
printf 'FAC_WAKE_GRACE_S=60\n' > "$WP/.factory/config"
FAC_WAKE_GRACE_S= stop_run agy "$PL"; c13b_gp_rc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
c13b_gp_v=$?
rm -f "$WP/.factory/config"
printf 'FAC_WAKE_GRACE_S=60\n' > "$CFCFG"
FAC_WAKE_GRACE_S= stop_run agy "$PL"; c13b_gm60a_rc=$?
c13b_gm60a_json="$(tr -d ' \n' < "$T/wk-stop.out")"
FAC_WAKE_GRACE_S= stop_run claude "$PL"; c13b_gm60c_rc=$?
c13b_gm60c_json="$(tr -d ' \n' < "$T/wk-stop.out")"
FAC_WAKE_GRACE_S= stop_run plain "$PL"; c13b_gm60p_rc=$?
c13b_gm60p_out="$(cat "$T/wk-stop.out")"
FAC_WAKE_GRACE_S=0 stop_run agy "$PL"; c13b_env0_rc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
c13b_env0_v=$?
printf 'FAC_WAKE_GRACE_S=0\n' > "$CFCFG"
FAC_WAKE_GRACE_S= stop_run agy "$PL"; c13b_gm_rc=$?
python3 - "$T/wk-stop.out" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["decision"]=="continue" and "排队 1 件" in d["reason"], d
PY
c13b_gm_v=$?
FAC_WAKE_GRACE_S= stop_run plain "$PL"; c13b_gmp_rc=$?
rm -f "$CFCFG"
[ "$c13b_base_rc$c13b_base_v" = 00 ] && [ "$c13b_proj_rc$c13b_proj_v" = 00 ] \
  && [ "$c13b_na_rc" = 0 ] && [ "$c13b_na_json" = '{}' ] && [ "$c13b_nc_rc" = 0 ] && [ "$c13b_nc_json" = '{}' ] \
  && [ "$c13b_np_rc" = 0 ] && has "$c13b_np_out" '已跳过' \
  && [ "$c13b_gb_rc" = 0 ] && [ "$c13b_gb_v" = 0 ] \
  && [ "$c13b_gp_rc" = 0 ] && [ "$c13b_gp_v" = 0 ] \
  && [ "$c13b_gm60a_rc" = 0 ] && [ "$c13b_gm60a_json" = '{}' ] \
  && [ "$c13b_gm60c_rc" = 0 ] && [ "$c13b_gm60c_json" = '{}' ] \
  && [ "$c13b_gm60p_rc" = 0 ] && ! has "$c13b_gm60p_out" '无人接听' \
  && [ "$c13b_env0_rc" = 0 ] && [ "$c13b_env0_v" = 0 ] \
  && [ "$c13b_gm_rc" = 0 ] && [ "$c13b_gm_v" = 0 ] && [ "$c13b_gmp_rc" = 2 ]; c13b_stop_rc=$?
ok "Stop 钩子·机器 config 的 FAC_NO_WAKE_HOOK=on 让 agy/claude 放行 {}、plain 已跳过退 0；FAC_WAKE_GRACE_S 默认关闭（未设/设 0 都拦），机器 config 设 60 才开启宽限（agy/claude {}、plain 正常退 0），环境变量设 0 优先关闭；项目 .factory/config 写 FAC_NO_WAKE_HOOK 或 FAC_WAKE_GRACE_S 都不算" $c13b_stop_rc
GA="$T/cfg-agy-hooks.json"; GC="$T/cfg-claude-settings.json"; rm -f "$GA" "$GC" "$HOME/.gemini/config/hooks.json" "$HOME/.claude/settings.json"
printf 'FAC_AGY_HOOKS_FILE=%s\nFAC_CLAUDE_SETTINGS_FILE=%s\n' "$GA" "$GC" > "$CFCFG"
env -u FAC_AGY_HOOKS_FILE -u FAC_CLAUDE_SETTINGS_FILE bash "$F" hook install --target agy > "$T/wk-cfg-inst.out" 2>&1; c13b_ins_rc=$?
[ -f "$GA" ] && [ ! -e "$HOME/.gemini/config/hooks.json" ]; c13b_ins_f=$?
python3 - "$GA" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert "fac-wake-guard" in d and d["fac-wake-guard"]["Stop"][0]["command"].endswith("hook stop --format agy"), d
PY
c13b_ins_v=$?
env -u FAC_AGY_HOOKS_FILE -u FAC_CLAUDE_SETTINGS_FILE bash "$F" hook install --target claude > "$T/wk-cfg-instc.out" 2>&1; c13b_insc_rc=$?
[ -f "$GC" ] && [ ! -e "$HOME/.claude/settings.json" ]; c13b_insc_f=$?
python3 - "$GC" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
h=d["hooks"]["Stop"]
assert any(hh.get("command","").endswith("hook stop --format claude") for g in h for hh in g.get("hooks",[])), d
PY
c13b_insc_v=$?
rm -f "$CFCFG"; [ -f "$CFBAK2" ] && cp "$CFBAK2" "$CFCFG"
[ "$c13b_ins_rc$c13b_ins_f$c13b_ins_v$c13b_insc_rc$c13b_insc_f$c13b_insc_v" = 000000 ]; c13b_inst_rc=$?
ok "钩子安装·机器 config 的 FAC_AGY_HOOKS_FILE/FAC_CLAUDE_SETTINGS_FILE 对 hook install 生效，写入指定文件而不碰默认位置" $c13b_inst_rc

# 14. 主幕僚心跳 PID 判活：缺省不记 PID（经短命父 shell 调 ./fac hook heartbeat 写心跳后过期也退 0 不误判）；
#     仅显式 --pid 或环境变量 FAC_LEAD_PID 才记 pid 并按本机 host 核验存活性；--pid 传死 PID 判卡死退 3；
#     --pid 0 不记 PID；心跳主机不同不拿本机 PID 误判
wk_age_hb() { python3 - "$WP/.factory/pump/lead-heartbeat.json" <<'PY_AGE14'
import json,sys,time
p=sys.argv[1]; d=json.load(open(p,encoding="utf-8")); d["ts"]=time.time()-100; json.dump(d,open(p,"w",encoding="utf-8"))
PY_AGE14
}
reset_wp; rm -f "$WP/.factory/pump/lead-heartbeat.json" "$WP/.factory/pump/lead-watchdog.json"
(cd "$H" && env -u FAC_LEAD_PID bash -c './fac hook heartbeat --root "$1" --state working' _ "$WP" > "$T/wk-hb14.out" 2>&1); hb14_rc=$?
python3 - "$WP" <<'PY_HB14'
import json,os,socket,sys
p=os.path.join(sys.argv[1],".factory","pump","lead-heartbeat.json")
d=json.load(open(p,encoding="utf-8"))
assert set(d)=={"ts","state","host"}, d
assert d.get("state")=="working" and d.get("host")==socket.gethostname(), d
PY_HB14
hb14_v=$?
wk_age_hb
wk_watch --stale-s 30 --json; hb14_old_rc=$?
python3 - "$T/wk-wd.out" <<'PY_HB14'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False and "没有记 PID" in d["reason"], d
PY_HB14
hb14_old_v=$?
sleep 30 & wk_lp14=$!
env -u FAC_LEAD_PID bash "$F" hook heartbeat --root "$WP" --pid "$wk_lp14" > "$T/wk-hb14l.out" 2>&1; hb14live_rc=$?
python3 - "$WP" "$wk_lp14" <<'PY_HB14'
import json,os,sys
p=os.path.join(sys.argv[1],".factory","pump","lead-heartbeat.json")
d=json.load(open(p,encoding="utf-8"))
pid=d.get("pid")
assert isinstance(pid,int) and pid==int(sys.argv[2]), d
os.kill(pid,0)
PY_HB14
hb14live_v=$?
wk_age_hb
wk_watch --stale-s 30 --json; hb14live_wd_rc=$?
python3 - "$T/wk-wd.out" <<'PY_HB14'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False and "还活着" in d["reason"], d
PY_HB14
hb14live_wd_v=$?
kill "$wk_lp14" 2>/dev/null; wait "$wk_lp14" 2>/dev/null
wk_dp5="$(wk_dead_pid)"
env -u FAC_LEAD_PID bash "$F" hook heartbeat --root "$WP" --pid "$wk_dp5" > "$T/wk-hb14d.out" 2>&1; hb14d_rc=$?
wk_age_hb
wk_watch --stale-s 30 --json; hb14_dead_rc=$?
python3 - "$T/wk-wd.out" "$wk_dp5" <<'PY_HB14'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and ("PID "+sys.argv[2]) in d["reason"] and "已不存在" in d["reason"], d
PY_HB14
hb14_dead_v=$?
env -u FAC_LEAD_PID bash "$F" hook heartbeat --root "$WP" --pid 0 > "$T/wk-hb14z.out" 2>&1; hb14z_rc=$?
python3 - "$WP" <<'PY_HB14'
import json,os,socket,sys
d=json.load(open(os.path.join(sys.argv[1],".factory","pump","lead-heartbeat.json"),encoding="utf-8"))
assert "pid" not in d and d.get("state")=="working" and d.get("host")==socket.gethostname(), d
PY_HB14
hb14z_v=$?
wk_age_hb
wk_watch --stale-s 30 --json; hb14z_wd_rc=$?
python3 - "$T/wk-wd.out" <<'PY_HB14'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False and "没有记 PID" in d["reason"], d
PY_HB14
hb14z_wd_v=$?
wk_dp_env="$(wk_dead_pid)"
FAC_LEAD_PID="$wk_dp_env" bash "$F" hook heartbeat --root "$WP" > "$T/wk-hb14e.out" 2>&1; hb14env_rc=$?
python3 - "$WP" "$wk_dp_env" <<'PY_HB14'
import json,os,sys
d=json.load(open(os.path.join(sys.argv[1],".factory","pump","lead-heartbeat.json"),encoding="utf-8"))
assert d.get("pid")==int(sys.argv[2]), d
PY_HB14
hb14env_v=$?
wk_age_hb
wk_watch --stale-s 30 --json; hb14env_dead_rc=$?
python3 - "$T/wk-wd.out" "$wk_dp_env" <<'PY_HB14'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is True and ("PID "+sys.argv[2]) in d["reason"] and "已不存在" in d["reason"], d
PY_HB14
hb14env_dead_v=$?
FAC_LEAD_PID=abc bash "$F" hook heartbeat --root "$WP" > "$T/wk-hb14bad.out" 2>&1; hb14bad_rc=$?
grep -q 'FAC_LEAD_PID' "$T/wk-hb14bad.out"; hb14bad_v=$?
reset_wp; wk_dp6="$(wk_dead_pid)"; wk_hb_write 100 "$wk_dp6" working "other-host.invalid"
wk_watch --stale-s 30 --json; hb14_host_rc=$?
python3 - "$T/wk-wd.out" <<'PY_HB14'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["stalled"] is False and "未核验 PID" in d["reason"], d
PY_HB14
hb14_host_v=$?
env -u FAC_LEAD_PID bash "$F" hook heartbeat --root "$WP" --pid -1 > "$T/wk-hb14n.out" 2>&1; hb14n_rc=$?
grep -q -- '--pid' "$T/wk-hb14n.out"; hb14n_v=$?
[ "$hb14_rc$hb14_v$hb14_old_rc$hb14_old_v" = 0000 ] \
  && [ "$hb14live_rc$hb14live_v$hb14live_wd_rc$hb14live_wd_v" = 0000 ] \
  && [ "$hb14d_rc$hb14_dead_rc$hb14_dead_v" = 030 ] \
  && [ "$hb14z_rc$hb14z_v$hb14z_wd_rc$hb14z_wd_v" = 0000 ] \
  && [ "$hb14env_rc$hb14env_v$hb14env_dead_rc$hb14env_dead_v" = 0030 ] \
  && [ "$hb14bad_rc$hb14bad_v" = 20 ] \
  && [ "$hb14_host_rc$hb14_host_v$hb14n_rc$hb14n_v" = 0020 ]; hb14_rc=$?
ok "主幕僚心跳 PID 判活·经 bash -c './fac hook heartbeat --state working' 缺省不记 PID，过期且无未读/无排队/无缺监听退 0 不误报；显式 --pid 活 PID 退 0、死 PID 退 3 并点名 PID；FAC_LEAD_PID 同样记 PID 并参与判死；--pid 0 不记 PID；心跳主机不同不拿本机 PID 误判；负 --pid 或非法 FAC_LEAD_PID 拒并退 2" $hb14_rc
