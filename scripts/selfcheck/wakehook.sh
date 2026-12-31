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


# 15. 主管会话归属（claim/lead-session.json 与管理 Stop 只读契约）：
#     显式 claim 写 ts/ttl_s/expires_at；旁观 session-B 双格式放行 {}，主管 session-A 双格式照常拦（0 秒宽限）；
#     无 payload/无归属照常拦；环境里的 CLAUDE_SESSION_ID 不参与归属也不污染 heartbeat
export CLAUDE_SESSION_ID=env-outer-sid
wk_sid_payload() { python3 - "$WP" "$1" "$2" <<'PY_SIDPL'
import json,sys
root,kind,sid=sys.argv[1],sys.argv[2],sys.argv[3]
key={"agy":"conversation_id","claude":"session_id"}.get(kind,"session_id")
print(json.dumps({"cwd":root,key:sid}))
PY_SIDPL
}
wk_claim_running() {
  reset_wp
  rm -f "$WP/.factory/pump/events.jsonl" "$WP/.factory/pump/events.read" "$WP/.factory/pump/lead-session.json" \
        "$WP/.factory/pump/lead-heartbeat.json" "$WP/.factory/pump/listener.json" "$WP/.factory/pump/listener.last.json"
  printf '{"inflight":{"jrun":{"pid":1}}}\n' > "$WP/.factory/pump/state.json"
}
wk_assert_block() { python3 - "$1" "$2" <<'PY_SIDBLK'
import json,sys
fmt,path=sys.argv[1],sys.argv[2]
d=json.load(open(path,encoding="utf-8"))
want="continue" if fmt=="agy" else "block"
assert d.get("decision")==want, d
assert "在跑 1 件" in d.get("reason","") and "未读叫醒 0 条" in d.get("reason",""), d
PY_SIDBLK
}
wk_snap_owner() { python3 - "$WP" "$1" <<'PY_SIDSNAP'
import json,os,sys
root,out=sys.argv[1],sys.argv[2]
pump=os.path.join(root,".factory","pump")
snap={"entries":sorted(os.listdir(pump)) if os.path.isdir(pump) else None}
for name in ("lead-session.json","lead-heartbeat.json"):
    p=os.path.join(pump,name)
    if os.path.exists(p):
        st=os.stat(p)
        snap[name]={"bytes":open(p,"rb").read().decode("utf-8","replace"),"mtime_ns":st.st_mtime_ns}
    else:
        snap[name]=None
open(out,"w",encoding="utf-8").write(json.dumps(snap,sort_keys=True))
PY_SIDSNAP
}

wk_claim_running
CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-A > "$T/wk-claim.out" 2>&1; cl_rc=$?
python3 - "$WP/.factory/pump/lead-session.json" <<'PY_SIDCL'
import json,sys,time
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["session_id"]=="session-A", d
assert isinstance(d["ts"],(int,float)) and abs(time.time()-d["ts"])<60, d
assert d["ttl_s"]==14400 and isinstance(d["expires_at"],(int,float)), d
assert abs(d["expires_at"]-d["ts"]-d["ttl_s"])<0.01, d
PY_SIDCL
cl_v=$?
env CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook heartbeat --root "$WP" --state working --session-id session-A > "$T/wk-claim-hb.out" 2>&1; cl_hb_rc=$?
PB_AGY="$(wk_sid_payload agy session-B)"
PB_CL="$(wk_sid_payload claude session-B)"
PA_AGY="$(wk_sid_payload agy session-A)"
PA_CL="$(wk_sid_payload claude session-A)"
wk_snap_owner "$T/wk-claim-snap0.json"
stop_run_unset agy "$PB_AGY" --root "$WP"; b_ag_rc=$?; b_ag_j="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset claude "$PB_CL" --root "$WP"; b_cl_rc=$?; b_cl_j="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset agy "$PA_AGY" --root "$WP"; a_ag_rc=$?
wk_assert_block agy "$T/wk-stop.out"; a_ag_v=$?
stop_run_unset claude "$PA_CL" --root "$WP"; a_cl_rc=$?
wk_assert_block claude "$T/wk-stop.out"; a_cl_v=$?
P_NOSID="$(payload_cwd)"
stop_run_unset agy "$P_NOSID" --root "$WP"; ns_rc=$?
wk_assert_block agy "$T/wk-stop.out"; ns_v=$?
stop_run_unset claude '' --root "$WP"; ne_rc=$?
wk_assert_block claude "$T/wk-stop.out"; ne_v=$?
st_claim="$(bash "$F" hook status --root "$WP" 2>&1)"; st_claim_rc=$?
has "$st_claim" "监听：没有活着" && has "$st_claim" "主管会话归属：session-A（有效）" && ! has "$st_claim" "已有活跃监听"; st_claim_v=$?
wk_snap_owner "$T/wk-claim-snap1.json"
cmp -s "$T/wk-claim-snap0.json" "$T/wk-claim-snap1.json"; snap_same=$?
CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook unclaim --root "$WP" > "$T/wk-unclaim.out" 2>&1; un_rc=$?
[ ! -e "$WP/.factory/pump/lead-session.json" ]; un_gone=$?
stop_run_unset agy "$PB_AGY" --root "$WP"; b_noown_rc=$?
wk_assert_block agy "$T/wk-stop.out"; b_noown_v=$?
[ "$cl_rc$cl_v$cl_hb_rc$b_ag_rc$b_cl_rc$a_ag_rc$a_ag_v$a_cl_rc$a_cl_v$ns_rc$ns_v$ne_rc$ne_v" = "0000000000000" ] \
  && [ "$b_ag_j$b_cl_j" = "{}{}" ] \
  && [ "$st_claim_rc$st_claim_v$snap_same$un_rc$un_gone$b_noown_rc$b_noown_v" = "0000000" ]; rc25=$?
ok "主管会话归属·显式 claim 写 lead-session.json（session_id/ts/ttl_s=14400/expires_at），环境 CLAUDE_SESSION_ID 不干扰：session-B 双格式放行 {} 退 0，session-A 双格式照常拦下（continue/block，0 秒宽限），无会话号 payload（哪怕环境有 CLAUDE_SESSION_ID）与空 payload 照常拦下；Stop 全程不改写归属文件，status 分开显示监听进程与主管会话归属；unclaim 清掉归属后 session-B 也照常拦" $rc25

# 16. Stop 100% 只读：旁观者在跑/空闲结束本轮都不改 lead-session/不建目录；只有 .factory/queue 时带环境变量也不建 .factory/pump；
#     heartbeat 不传 --session-id 时环境里的 CLAUDE_SESSION_ID 不写进 lead-heartbeat.json，也不隐式建归属
wk_claim_running
bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1; ro_claim_rc=$?
bash "$F" hook heartbeat --root "$WP" --state working --session-id session-A >/dev/null 2>&1; ro_hb_rc=$?
wk_snap_owner "$T/wk-ro0.json"
stop_run_unset agy "$PB_AGY" --root "$WP"; ro1_rc=$?; ro1_j="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset claude "$PB_CL" --root "$WP"; ro2_rc=$?; ro2_j="$(tr -d ' \n' < "$T/wk-stop.out")"
wk_snap_owner "$T/wk-ro1.json"; cmp -s "$T/wk-ro0.json" "$T/wk-ro1.json"; ro_run_same=$?
printf '{"inflight":{}}\n' > "$WP/.factory/pump/state.json"
stop_run_unset agy "$PB_AGY" --root "$WP"; ro3_rc=$?; ro3_j="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset claude "$PB_CL" --root "$WP"; ro4_rc=$?; ro4_j="$(tr -d ' \n' < "$T/wk-stop.out")"
wk_snap_owner "$T/wk-ro2.json"; cmp -s "$T/wk-ro0.json" "$T/wk-ro2.json"; ro_idle_same=$?
rm -rf "$WP/.factory"; mkdir -p "$WP/.factory/queue"; qbrief jroonly
CLAUDE_SESSION_ID=env-outer-sid stop_run_unset agy "$(payload_cwd)" --root "$WP"; ro_q_rc=$?
python3 - "$T/wk-stop.out" <<'PY_ROQ'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("decision")=="continue" and "排队 1 件" in d.get("reason",""), d
PY_ROQ
ro_q_v=$?
[ ! -e "$WP/.factory/pump" ]; ro_no_pump=$?
reset_wp; rm -f "$WP/.factory/pump/lead-session.json" "$WP/.factory/pump/lead-heartbeat.json"
env -u FAC_LEAD_PID CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook heartbeat --root "$WP" > "$T/wk-hbenv.out" 2>&1; ro_hb_rc=$?
python3 - "$WP" <<'PY_ROHB'
import json,os,sys
root=sys.argv[1]
d=json.load(open(os.path.join(root,".factory","pump","lead-heartbeat.json"),encoding="utf-8"))
assert set(d)=={"ts","state","host"}, d
assert not os.path.exists(os.path.join(root,".factory","pump","lead-session.json"))
PY_ROHB
ro_hb_v=$?
[ "$ro_claim_rc$ro_hb_rc$ro1_rc$ro2_rc$ro_run_same$ro3_rc$ro4_rc$ro_idle_same" = "00000000" ] \
  && [ "$ro1_j$ro2_j$ro3_j$ro4_j" = "{}{}{}{}" ] \
  && [ "$ro_q_rc$ro_q_v$ro_no_pump$ro_hb_rc$ro_hb_v" = "00000" ]; rc26=$?
ok "Stop 只读契约·旁观 session-B 在有 1 件在跑和空闲两种情况下结束本轮都输出 {} 且不改 lead-session.json 内容/mtime/目录项；只有 .factory/queue 的项目带 CLAUDE_SESSION_ID 调 Stop 也不创建 .factory/pump；heartbeat 不传 --session-id 时 lead-heartbeat.json 严格只有 ts/state/host 且不创建归属" $rc26

# 17. 归属有效期与 fail-closed：旧时间戳过期、损坏、heartbeat --state idle 立即清除归属，之后新会话 session-C 全部照常拦截；
#     heartbeat --state working --session-id 可显式登记/刷新归属；claim --clear 清除后也不放行旁观
wk_claim_running
bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1; ex_claim_rc=$?
python3 - "$WP/.factory/pump/lead-session.json" <<'PY_EXPIRE'
import json,sys,time
p=sys.argv[1]; d=json.load(open(p,encoding="utf-8")); d["ts"]=time.time()-20000; json.dump(d,open(p,"w",encoding="utf-8"))
PY_EXPIRE
PC_AGY="$(wk_sid_payload agy session-C)"
PC_CL="$(wk_sid_payload claude session-C)"
stop_run_unset agy "$PC_AGY" --root "$WP"; ex_a_rc=$?
wk_assert_block agy "$T/wk-stop.out"; ex_a_v=$?
stop_run_unset claude "$PC_CL" --root "$WP"; ex_c_rc=$?
wk_assert_block claude "$T/wk-stop.out"; ex_c_v=$?
st_exp="$(bash "$F" hook status --root "$WP" 2>&1)"; has "$st_exp" "主管会话归属：无（已过期）"; ex_st=$?
bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1; ex_reclaim_rc=$?
env CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook heartbeat --root "$WP" --state idle --session-id session-A > "$T/wk-idle.out" 2>&1; ex_idle_rc=$?
python3 - "$WP" <<'PY_IDLE'
import json,os,sys
root=sys.argv[1]; pump=os.path.join(root,".factory","pump")
assert not os.path.exists(os.path.join(pump,"lead-session.json")), "idle 后归属应已清除"
d=json.load(open(os.path.join(pump,"lead-heartbeat.json"),encoding="utf-8"))
assert d.get("state")=="idle", d
assert set(d)=={"ts","state","host"}, d
PY_IDLE
ex_idle_v=$?
stop_run_unset agy "$PC_AGY" --root "$WP"; ex_ia_rc=$?
wk_assert_block agy "$T/wk-stop.out"; ex_ia_v=$?
stop_run_unset claude "$PC_CL" --root "$WP"; ex_ic_rc=$?
wk_assert_block claude "$T/wk-stop.out"; ex_ic_v=$?
env CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook heartbeat --root "$WP" --state working --session-id session-A > "$T/wk-hbwork.out" 2>&1; ex_hw_rc=$?
python3 - "$WP" <<'PY_HBWORK'
import json,os,sys
root=sys.argv[1]; pump=os.path.join(root,".factory","pump")
d=json.load(open(os.path.join(pump,"lead-session.json"),encoding="utf-8"))
assert d.get("session_id")=="session-A" and d.get("ttl_s")==14400, d
h=json.load(open(os.path.join(pump,"lead-heartbeat.json"),encoding="utf-8"))
assert h.get("state")=="working" and h.get("session_id")=="session-A", h
PY_HBWORK
ex_hw_v=$?
stop_run_unset agy "$PB_AGY" --root "$WP"; ex_ba_rc=$?; ex_ba_j="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset claude "$PB_CL" --root "$WP"; ex_bc_rc=$?; ex_bc_j="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset agy "$PA_AGY" --root "$WP"; ex_aa_rc=$?
wk_assert_block agy "$T/wk-stop.out"; ex_aa_v=$?
bash "$F" hook claim --root "$WP" --clear > "$T/wk-clear.out" 2>&1; ex_clear_rc=$?
[ ! -e "$WP/.factory/pump/lead-session.json" ]; ex_clear_gone=$?
stop_run_unset agy "$PC_AGY" --root "$WP"; ex_ca_rc=$?
wk_assert_block agy "$T/wk-stop.out"; ex_ca_v=$?
bash "$F" hook unclaim --root "$WP" >/dev/null 2>&1; ex_un_rc=$?
printf '{bad' > "$WP/.factory/pump/lead-session.json"
stop_run_unset claude "$PC_CL" --root "$WP"; ex_bad_rc=$?
wk_assert_block claude "$T/wk-stop.out"; ex_bad_v=$?
st_bad="$(bash "$F" hook status --root "$WP" 2>&1)"; has "$st_bad" "主管会话归属：无（归属文件损坏"; ex_bad_st=$?
rm -f "$WP/.factory/pump/lead-session.json"
[ "$ex_claim_rc$ex_a_rc$ex_a_v$ex_c_rc$ex_c_v$ex_st$ex_reclaim_rc$ex_idle_rc$ex_idle_v$ex_ia_rc$ex_ia_v$ex_ic_rc$ex_ic_v" = "0000000000000" ] \
  && [ "$ex_hw_rc$ex_hw_v$ex_aa_rc$ex_aa_v$ex_clear_rc$ex_clear_gone$ex_ca_rc$ex_ca_v$ex_un_rc" = "000000000" ] \
  && [ "$ex_ba_rc$ex_bc_rc$ex_ba_j$ex_bc_j" = "00{}{}" ] \
  && [ "$ex_bad_rc$ex_bad_v$ex_bad_st" = "000" ]; rc27=$?
ok "归属失效 fail-closed·lead-session 旧时间戳过期/内容损坏或 heartbeat 报错后 session-C 双格式都照常拦截（status 显示已过期/文件损坏）；heartbeat --state idle 立即删 lead-session 且之后 session-C 必拦；heartbeat --state working --session-id 重新登记后 session-B 放行、session-A 照常拦；claim --clear 清掉后也拦，unclaim 幂等" $rc27

# 18. 归属 TTL 显式覆盖：FAC_LEAD_SESSION_TTL_S 正数秒、claim --ttl-s、非法值拒绝且不覆盖已存归属；claim 必须显式给 --session-id
wk_claim_running
FAC_LEAD_SESSION_TTL_S=123 bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1; ttl_env_rc=$?
python3 - "$WP/.factory/pump/lead-session.json" <<'PY_TTL1'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["ttl_s"]==123 and abs(d["expires_at"]-d["ts"]-123)<0.01, d
PY_TTL1
ttl_env_v=$?
FAC_LEAD_SESSION_TTL_S=0 bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1; ttl_zero_rc=$?
python3 - "$WP/.factory/pump/lead-session.json" <<'PY_TTL2'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["ttl_s"]==14400 and abs(d["expires_at"]-d["ts"]-14400)<0.01, d
PY_TTL2
ttl_zero_v=$?
bash "$F" hook claim --root "$WP" --session-id session-A --ttl-s 7 >/dev/null 2>&1; ttl_cli_rc=$?
python3 - "$WP/.factory/pump/lead-session.json" <<'PY_TTL3'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["ttl_s"]==7 and abs(d["expires_at"]-d["ts"]-7)<0.01, d
PY_TTL3
ttl_cli_v=$?
bash "$F" hook claim --root "$WP" --session-id session-A --ttl-s 0 > "$T/wk-ttlbad.out" 2>&1; ttl_bad_rc=$?
python3 - "$WP/.factory/pump/lead-session.json" <<'PY_TTL4'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["ttl_s"]==7, d
PY_TTL4
ttl_bad_v=$?
bash "$F" hook claim --root "$WP" > "$T/wk-claimsid.out" 2>&1; ttl_nosid_rc=$?
[ "$ttl_env_rc$ttl_env_v$ttl_zero_rc$ttl_zero_v$ttl_cli_rc$ttl_cli_v$ttl_bad_rc$ttl_bad_v" = "00000020" ] \
  && [ "$ttl_nosid_rc" = 2 ] && [ ! -e "$WP/.factory/pump/lead-session.json.bak" ]; rc28=$?
ok "归属 TTL·FAC_LEAD_SESSION_TTL_S=123 覆盖默认写进 ttl_s/expires_at，0 按默认 14400 处理，claim --ttl-s 7 生效，--ttl-s 0 拒并退 2 且不覆盖已有归属；不传 --session-id 的 claim 不读 CLAUDE_SESSION_ID 环境变量，退 2" $rc28
# 19. F1 回归（P1a/P1b）：旁观放行必须同时有有效归属和归属会话自己的、未超时的 working 心跳；
#     只有 claim 没心跳、心跳不带 session_id、心跳是别的会话的、心跳超时、idle、文件损坏时，
#     session-D 在有 1 件在跑且无监听时双格式一律拦；补上同会话新鲜 working 心跳才放行（对照）
wk_owner_hb() { python3 - "$WP" "$1" "$2" "$3" <<'PY_OWNB'
import json,os,socket,sys,time
root,age,sid,state=sys.argv[1],float(sys.argv[2]),sys.argv[3],sys.argv[4]
row={"ts":time.time()-age,"state":state,"host":socket.gethostname()}
if sid != "-": row["session_id"]=sid
json.dump(row,open(os.path.join(root,".factory","pump","lead-heartbeat.json"),"w",encoding="utf-8"))
PY_OWNB
}
PD_AGY="$(wk_sid_payload agy session-D)"
PD_CL="$(wk_sid_payload claude session-D)"
wk_both_block() { stop_run_unset agy "$PD_AGY" --root "$WP"; wk_bba=$?
  wk_assert_block agy "$T/wk-stop.out"; wk_bbav=$?
  stop_run_unset claude "$PD_CL" --root "$WP"; wk_bbc=$?
  wk_assert_block claude "$T/wk-stop.out"; wk_bbcv=$?; }
f1bad=""
wk_claim_running; bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1
wk_both_block; [ "$wk_bba$wk_bbav$wk_bbc$wk_bbcv" = 0000 ] || f1bad="$f1bad claim-only"
wk_owner_hb 0 - working
wk_both_block; [ "$wk_bba$wk_bbav$wk_bbc$wk_bbcv" = 0000 ] || f1bad="$f1bad hb-nosid"
wk_owner_hb 0 session-X working
wk_both_block; [ "$wk_bba$wk_bbav$wk_bbc$wk_bbcv" = 0000 ] || f1bad="$f1bad hb-other-sid"
wk_owner_hb 120 session-A working
FAC_LEAD_STALE_S=60 wk_both_block; [ "$wk_bba$wk_bbav$wk_bbc$wk_bbcv" = 0000 ] || f1bad="$f1bad hb-stale"
wk_owner_hb 0 session-A idle
wk_both_block; [ "$wk_bba$wk_bbav$wk_bbc$wk_bbcv" = 0000 ] || f1bad="$f1bad hb-idle"
printf '{bad' > "$WP/.factory/pump/lead-heartbeat.json"
wk_both_block; [ "$wk_bba$wk_bbav$wk_bbc$wk_bbcv" = 0000 ] || f1bad="$f1bad hb-bad"
bash "$F" hook heartbeat --root "$WP" --state working --session-id session-A >/dev/null 2>&1; f1_hb_rc=$?
stop_run_unset agy "$PD_AGY" --root "$WP"; f1_ok_a=$?; f1_ok_aj="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset claude "$PD_CL" --root "$WP"; f1_ok_c=$?; f1_ok_cj="$(tr -d ' \n' < "$T/wk-stop.out")"
[ -z "$f1bad" ] && [ "$f1_hb_rc$f1_ok_a$f1_ok_c" = 000 ] && [ "$f1_ok_aj$f1_ok_cj" = "{}{}" ]; rc29=$?
ok "Stop 钩子·旁观放行要同时有有效归属和归属会话自己的未超时 working 心跳：只有 claim 没心跳、心跳不带 session_id、心跳是别的会话的、心跳超时（FAC_LEAD_STALE_S=60，心跳 120 秒前）、心跳 idle、心跳文件损坏时，session-D 在有 1 件在跑且无监听时双格式一律拦下；补上同会话的新鲜 working 心跳后 session-D 双格式才放行 {} $f1bad" $rc29

# 20. F2 回归（P2c）：归属未过期不许静默抢占——claim 不带 --force 拒并退 2（点名现归属、提示 --force），
#     heartbeat --state working --session-id 只记心跳不改归属；--force 才接管并点名原归属；同会话重复 claim 幂等；归属过期后不用 --force 也能认领
wk_owner_sid() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1],encoding="utf-8")).get("session_id"))' "$WP/.factory/pump/lead-session.json"; }
wk_claim_running
CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1
bash "$F" hook heartbeat --root "$WP" --state working --session-id session-A >/dev/null 2>&1
CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-B > "$T/wk-p2c-claim.out" 2>&1; p2c_rc=$?
has "$(cat "$T/wk-p2c-claim.out")" "归属已是 session-A" && has "$(cat "$T/wk-p2c-claim.out")" '如确需接管请加 `--force`'; p2c_msg=$?
[ "$(wk_owner_sid)" = session-A ]; p2c_kept=$?
bash "$F" hook heartbeat --root "$WP" --state working --session-id session-B > "$T/wk-p2c-hb.out" 2>&1; p2c_hb_rc=$?
has "$(cat "$T/wk-p2c-hb.out")" "主管会话归属仍是 session-A"; p2c_hb_msg=$?
[ "$(wk_owner_sid)" = session-A ]; p2c_hb_kept=$?
# 别的会话的心跳占着心跳文件：归属和心跳对不上，谁都不放行（fail-closed）
stop_run_unset agy "$PD_AGY" --root "$WP"; p2c_d=$?; wk_assert_block agy "$T/wk-stop.out"; p2c_dv=$?
CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-B --force > "$T/wk-p2c-force.out" 2>&1; p2c_force_rc=$?
has "$(cat "$T/wk-p2c-force.out")" "已认领主管会话：session-B" && has "$(cat "$T/wk-p2c-force.out")" "已接管原归属会话 session-A"; p2c_force_msg=$?
[ "$(wk_owner_sid)" = session-B ]; p2c_took=$?
stop_run_unset agy "$PD_AGY" --root "$WP"; p2c_ok_a=$?; p2c_ok_aj="$(tr -d ' \n' < "$T/wk-stop.out")"
stop_run_unset claude "$PD_CL" --root "$WP"; p2c_ok_c=$?; p2c_ok_cj="$(tr -d ' \n' < "$T/wk-stop.out")"
CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-B > "$T/wk-p2c-same.out" 2>&1; p2c_same_rc=$?
[ "$(wk_owner_sid)" = session-B ]; p2c_same_kept=$?
python3 - "$WP/.factory/pump/lead-session.json" <<'PY_P2COLD'
import json,sys,time
p=sys.argv[1]; d=json.load(open(p,encoding="utf-8")); d["ts"]=time.time()-20000; json.dump(d,open(p,"w",encoding="utf-8"))
PY_P2COLD
CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-C > "$T/wk-p2c-exp.out" 2>&1; p2c_exp_rc=$?
[ "$(wk_owner_sid)" = session-C ]; p2c_exp_took=$?
[ "$p2c_rc" = 2 ] && [ "$p2c_msg$p2c_kept$p2c_hb_rc$p2c_hb_msg$p2c_hb_kept$p2c_d$p2c_dv" = 0000000 ] \
  && [ "$p2c_force_rc$p2c_force_msg$p2c_took" = 000 ] && [ "$p2c_ok_a$p2c_ok_c" = 00 ] && [ "$p2c_ok_aj$p2c_ok_cj" = "{}{}" ] \
  && [ "$p2c_same_rc$p2c_same_kept$p2c_exp_rc$p2c_exp_took" = 0000 ]; rc30=$?
ok "归属防抢占·session-A 归属有效期间 claim --session-id session-B 拒并退 2（点名归属 session-A、提示 --force），归属仍是 session-A；heartbeat --state working --session-id session-B 只记心跳并提示、不改归属，此时 session-D 照拦；加 --force 才接管（打印已接管原归属会话 session-A），接管后 session-D 双格式放行 {}；同会话重复 claim 幂等；归属过期后 session-C 不带 --force 也能认领" $rc30

# 21. F4 回归（M1/M2）：--ttl-s 与 FAC_LEAD_SESSION_TTL_S 只认 1～86400 的有限秒数（1e308/inf/nan/0/0.5/负数/超上限拒并退 2，
#     非法环境值忽略回退 14400）；payload 的 session_id/sessionId/conversation_id/conversationId 不是合法非空字符串（数字、布尔、数组、对象、空、null）就当没有会话号照常拦截
wk_claim_running
m1bad=""
for v in 1e308 inf nan 1e400 0 0.5 -1 86401; do
  CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-A --ttl-s "$v" > "$T/wk-ttl.out" 2>&1; r=$?
  [ "$r" = 2 ] && has "$(cat "$T/wk-ttl.out")" "--ttl-s" && [ ! -e "$WP/.factory/pump/lead-session.json" ] || m1bad="$m1bad ttl-$v=$r"
done
for v in 1 86400 30.5; do
  CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id session-A --ttl-s "$v" >/dev/null 2>&1; r=$?
  python3 - "$WP/.factory/pump/lead-session.json" "$v" <<'PY_TTLWIN'
import json,sys
assert json.load(open(sys.argv[1],encoding="utf-8"))["ttl_s"]==float(sys.argv[2]), sys.argv[2]
PY_TTLWIN
  [ "$r$?" = 00 ] || m1bad="$m1bad ttl-ok-$v=$r"
done
rm -f "$WP/.factory/pump/lead-session.json"
for v in 1e308 inf nan 0 0.5 -1 86401 abc; do
  FAC_LEAD_SESSION_TTL_S="$v" bash "$F" hook claim --root "$WP" --session-id session-A >/dev/null 2>&1; r=$?
  python3 - "$WP/.factory/pump/lead-session.json" <<'PY_TTLDEF'
import json,sys
assert json.load(open(sys.argv[1],encoding="utf-8"))["ttl_s"]==14400, sys.argv[1]
PY_TTLDEF
  [ "$r$?" = 00 ] || m1bad="$m1bad env-$v=$r"
done
bash "$F" hook heartbeat --root "$WP" --state working --session-id session-A >/dev/null 2>&1
wk_sid_json() { python3 -c 'import json,sys; print(json.dumps({"cwd":sys.argv[1],sys.argv[2]:json.loads(sys.argv[3])}))' "$WP" "$1" "$2"; }
for spec in "session_id:123" "sessionId:123" "conversation_id:123" "conversationId:123" "sessionId:7" "session_id:true" 'session_id:[1,2]' 'session_id:{"a":1}' 'session_id:""' 'session_id:"   "' "session_id:null"; do
  key="${spec%%:*}"; val="${spec#*:}"; fmt=claude; case "$key" in conversation*) fmt=agy;; esac
  stop_run_unset "$fmt" "$(wk_sid_json "$key" "$val")" --root "$WP"; r=$?
  wk_assert_block "$fmt" "$T/wk-stop.out"; v=$?
  [ "$r$v" = 00 ] || m1bad="$m1bad payload-$key=$val:$r/$v"
done
stop_run_unset claude "$(wk_sid_json session_id '"session-B"')" --root "$WP"; r=$?; j="$(tr -d ' \n' < "$T/wk-stop.out")"
[ "$r$j" = "0{}" ] || m1bad="$m1bad ctl=$r/$j"
[ -z "$m1bad" ]; rc31=$?
ok "归属入参收口·claim --ttl-s 给 1e308/inf/nan/1e400/0/0.5/-1/86401 都拒并退 2 且不落归属文件，给 1/86400/30.5 生效；FAC_LEAD_SESSION_TTL_S 给非法值一律忽略回退 14400；payload 的 session_id/sessionId/conversation_id/conversationId 是数字、布尔、数组、对象、空串、纯空白、null 时都当没有会话号照常拦截（归属有效也不放行），写成合法字符串 session-B 才放行 {} $m1bad" $rc31


# 22. 并发 claim 加锁与接管回执语序：10 个并发无 --force claim 严格 1 个退出 0、9 个退出 2，
#     落盘 session_id 与唯一成功者一致；claim --force 接管输出语序为“有效期 N 秒，已接管原归属会话 session-A”
wk_claim_running
rm -f "$WP/.factory/pump/lead-session.json" "$WP/.factory/pump/lead-session.lock"
wk_conc_pids=""
for i in 1 2 3 4 5 6 7 8 9 10; do
  ( CLAUDE_SESSION_ID=env-outer-sid bash "$F" hook claim --root "$WP" --session-id "s$i" > "$T/wk-conc-$i.out" 2>&1; echo $? > "$T/wk-conc-$i.rc" ) &
  wk_conc_pids="$wk_conc_pids $!"
done
for p in $wk_conc_pids; do wait "$p"; done
wk_conc_bad=""
wk_conc_win=""
for i in 1 2 3 4 5 6 7 8 9 10; do
  r="$(cat "$T/wk-conc-$i.rc" 2>/dev/null)"
  case "$r" in
    0) if [ -n "$wk_conc_win" ]; then wk_conc_bad="$wk_conc_bad 多个赢家:$wk_conc_win/s$i"; else wk_conc_win="s$i"; fi;;
    2) ;;
    *) wk_conc_bad="$wk_conc_bad s${i}退出=$r";;
  esac
done
[ -n "$wk_conc_win" ] || wk_conc_bad="$wk_conc_bad 没有退出0的"
python3 - "$WP/.factory/pump/lead-session.json" "$wk_conc_win" <<'PY_CONC_OWNER'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("session_id")==sys.argv[2], (d.get("session_id"),sys.argv[2])
PY_CONC_OWNER
[ $? = 0 ] || wk_conc_bad="$wk_conc_bad 落盘归属与赢家${wk_conc_win:-空}不一致"
bash "$F" hook claim --root "$WP" --session-id session-A --force > "$T/wk-conc-forceA.out" 2>&1; wk_conc_fa=$?
bash "$F" hook claim --root "$WP" --session-id session-B --force > "$T/wk-conc-forceB.out" 2>&1; wk_conc_fb=$?
wk_conc_fbout="$(cat "$T/wk-conc-forceB.out" 2>/dev/null)"
[ "$wk_conc_fa$wk_conc_fb" = "00" ] || wk_conc_bad="$wk_conc_bad force退出=$wk_conc_fa/$wk_conc_fb"
has "$wk_conc_fbout" "秒，已接管原归属会话 session-A" || wk_conc_bad="$wk_conc_bad force语序不对"
if has "$wk_conc_fbout" "session-A 秒"; then wk_conc_bad="$wk_conc_bad force仍输出旧语序"; fi
[ -z "$wk_conc_bad" ]; rc32=$?
ok "并发 claim 与接管回执·10 个无 --force claim 同时起严格 1 个退 0、9 个退 2，落盘 lead-session session_id 等于唯一成功者；claim --force 输出“有效期 N 秒，已接管原归属会话 session-A”且不含“session-A 秒” $wk_conc_bad" $rc32


# 23. v014-b5 返工回归：队空成品水位线 Stop 拦截 + 工人 linked worktree 豁免（第 2 轮）
#     a) 工人工作树（不含 .factory/queue、.factory/pump）在主管侧有在跑/排队/未读且无监听时三格式一律放行 {} 退 0；
#        主管在含 .factory/pump 的 linked worktree 队空、主检出水位线落后非文档直推时照常拦（agy continue/claude block/plain 退 2）。
#     b) --separate-git-dir 真仓：Git 把独立 gitdir 当首条主工作树报，fulltest.project_root 必须落到真主工作树
#        （不是 gitdir 的上一级），hook stop 的有活无监听和队空水位线拦截、fac health 的水位线行都读对这个根。
#     仅靠 fulltest.tsv 启用时，纯文档/水位线已齐/未启用/旁观/防死循环/FAC_NO_WAKE_HOOK 照旧放行且 Stop 零写盘
python3 - "$H" "$F" "$T/wlstop-fixture" > "$T/wlstop.out" 2>&1 <<'PYWLSTOP'
import hashlib
import json
import os
import subprocess
import sys

H, F, BASE = sys.argv[1], sys.argv[2], sys.argv[3]


def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)


def run(*a, cwd=None, text_in=None, env=None, ok=True):
    p = subprocess.run(list(a), cwd=cwd, input=text_in, text=True, capture_output=True, timeout=60, env=env)
    if ok and p.returncode != 0:
        raise SystemExit("命令没过 %s：rc=%s out=%s err=%s" % (a, p.returncode, p.stdout[-500:], p.stderr[-500:]))
    return p


def write(root, rel, text):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def snapshot(roots):
    out = {}
    for root in roots:
        for sub in (".factory", "_tmp"):
            base = os.path.join(root, sub)
            key0 = os.path.join(root, sub)
            if not os.path.exists(base):
                out[key0] = None
                continue
            for dp, ds, fns in os.walk(base):
                ds[:] = sorted(ds)
                rel = os.path.relpath(dp, root)
                st = os.stat(dp)
                out["d\t" + rel] = st.st_mtime_ns
                for fn in sorted(fns):
                    p = os.path.join(dp, fn)
                    relf = os.path.relpath(p, root)
                    try:
                        st = os.stat(p)
                        with open(p, "rb") as f:
                            digest = hashlib.sha256(f.read()).hexdigest()
                        out["f\t" + relf] = (st.st_size, st.st_mtime_ns, digest)
                    except OSError as e:
                        out["f\t" + relf] = ("err", str(e))
    return out


def stop(root, fmt, extra=None, env_extra=None, watch=()):
    payload = {"cwd": root}
    if extra:
        payload.update(extra)
    env = os.environ.copy()
    env.pop("FAC_NO_WAKE_HOOK", None)
    if env_extra:
        env.update(env_extra)
    before = snapshot(list(watch) or [root])
    p = run("bash", F, "hook", "stop", "--format", fmt, "--root", root,
            text_in=json.dumps(payload), env=env, ok=False)
    after = snapshot(list(watch) or [root])
    chk(before == after, "Stop 钩子写盘了（%s %s）" % (root, fmt))
    return p


def expect_empty(root, fmt, extra=None, env_extra=None, label=""):
    p = stop(root, fmt, extra=extra, env_extra=env_extra)
    body = p.stdout.strip()
    chk(p.returncode == 0 and body == "{}", "%s应放行 {}：rc=%s out=%s err=%s" % (label, p.returncode, body, p.stderr.strip()))


def expect_blocked(root, fmt, label=""):
    p = stop(root, fmt)
    text = p.stdout.strip()
    chk("【无回执直推】" in text and "fac fulltest --tier auto" in text,
        "%s %s 没裁下/没透出补救命令：rc=%s out=%s err=%s" % (label, fmt, p.returncode, text, p.stderr.strip()))
    if fmt == "plain":
        chk(p.returncode == 2, "%s plain 应退 2：rc=%s" % (label, p.returncode))
    else:
        chk(p.returncode == 0, "%s %s 应退 0：rc=%s" % (label, fmt, p.returncode))
        data = json.loads(text)
        want = "continue" if fmt == "agy" else "block"
        chk(data.get("decision") == want and set(data) == {"decision", "reason"}, "%s %s 判定不对：%r" % (label, fmt, data))


def git(root, *a):
    return run("git", *a, cwd=root).stdout.strip()


os.makedirs(BASE, exist_ok=True)
bare = os.path.join(BASE, "wl.git")
run("git", "init", "-q", "--bare", bare)
R = os.path.join(BASE, "main")
run("git", "clone", "-q", bare, R)
run("git", "config", "user.name", "t", cwd=R)
run("git", "config", "user.email", "t@example.invalid", cwd=R)
write(R, ".gitignore", "_tmp/\n")
write(R, ".factory/config", "FAC_UI=no\nFAC_BASE=main\n")
write(R, ".agents/skills/verify-ft/SKILL.md", "---\nname: verify-ft\ndescription: d\n---\n")
write(R, "src.py", "x=1\n")
write(R, "README.md", "说明\n")
run("git", "add", "-A", cwd=R)
run("git", "commit", "-qm", "init", cwd=R)
run("git", "push", "-q", "origin", "HEAD:main", cwd=R)
run("git", "fetch", "-q", "origin", cwd=R)
base_sha = git(R, "rev-parse", "HEAD")
dims = "能通=过;能用=过;好用=过;好看=过"
write(R, "_tmp/factory/fulltest.tsv", "2026-01-01T00:00:00Z\t1\t%s\teng\tVERIFIED\t%s\t\t/ev\n" % (base_sha, dims))
write(R, "src.py", "x=2\n")
run("git", "add", "src.py", cwd=R)
run("git", "commit", "-qm", "code direct", cwd=R)
run("git", "push", "-q", "origin", "HEAD:main", cwd=R)
run("git", "fetch", "-q", "origin", cwd=R)
head = git(R, "rev-parse", "HEAD")
os.makedirs(os.path.join(R, ".factory", "queue"), exist_ok=True)
write(R, ".factory/queue/jq1/brief.md", "# 任务\n资源：cpu=0.1 mem=0.1。\n")
W = os.path.join(BASE, "linked")
run("git", "worktree", "add", "-q", "--detach", W, "HEAD", cwd=R)
chk(not os.path.exists(os.path.join(W, ".factory", "queue")), "linked worktree 里不应有运行态 queue，夹具没搭对")
chk(not os.path.exists(os.path.join(W, "_tmp/factory/fulltest.tsv")), "linked worktree 里不应有 fulltest.tsv，夹具没搭对")

# a) 工人工作树豁免：主检出里有排队、无监听，工人 linked worktree 三格式一律放行，且两边都不写盘。
for fmt in ("agy", "claude", "plain"):
    p = stop(W, fmt, watch=(W, R))
    body = p.stdout.strip()
    if fmt == "plain":
        chk(p.returncode == 0 and "不在工厂项目" in body, "工人 linked worktree plain 应放行：rc=%s out=%s" % (p.returncode, body))
    else:
        chk(p.returncode == 0 and body == "{}", "工人 linked worktree %s 应放行 {}：rc=%s out=%s" % (fmt, p.returncode, body))

# 同一时刻主检出（含 .factory/queue）照旧拦：证明上面的放行不是“哪都没拦”。
pb = stop(R, "plain", watch=(R,))
chk(pb.returncode == 2 and "无人接听" in pb.stdout, "主检出有排队无监听应拦下：rc=%s out=%s" % (pb.returncode, pb.stdout))

# 主检出的在跑件也算：把排队换在跑，工人工作树仍放行。
os.makedirs(os.path.join(R, ".factory", "pump"), exist_ok=True)
write(R, ".factory/pump/state.json", '{"inflight":{"jrun":{"pid":1}}}\n')
for fmt in ("agy", "claude", "plain"):
    p = stop(W, fmt, watch=(W, R))
    body = p.stdout.strip()
    want = "不在工厂项目" if fmt == "plain" else "{}"
    chk(p.returncode == 0 and want in body, "工人在跑场景 %s 应放行：rc=%s out=%s" % (fmt, p.returncode, body))
pr = stop(R, "agy", watch=(R,))
chk(pr.returncode == 0 and json.loads(pr.stdout).get("decision") == "continue", "主检出在跑无监听应拦 agy：rc=%s out=%s" % (pr.returncode, pr.stdout))

# b) 主管在含 .factory/pump 的 linked worktree 队空、主检出水位线落后非文档直推时正常拦。
#    主检出也先清空（只留 .factory/pump）：队空才能走到水位线那一段，否则会先被“在跑/排队无监听”拦下。
import shutil
shutil.rmtree(os.path.join(R, ".factory", "queue"), ignore_errors=True)
write(R, ".factory/pump/state.json", '{"inflight":{}}\n')
os.makedirs(os.path.join(W, ".factory", "pump"), exist_ok=True)
write(W, ".factory/pump/state.json", '{"inflight":{}}\n')
pq = stop(R, "plain", watch=(R,))
chk(pq.returncode == 2 and "【无回执直推】" in pq.stdout and "无人接听" not in pq.stdout,
    "主检出队空后应改成水位线拦截（而不是叫醒守卫）：rc=%s out=%s" % (pq.returncode, pq.stdout))
for root, tag in ((R, "主检出"), (W, "主管 linked")):
    for fmt in ("agy", "claude", "plain"):
        expect_blocked(root, fmt, label=tag)

land_lock = os.path.join(R, "_tmp", "factory", "land.lock")
chk(not os.path.lexists(land_lock), "夹具不应预先有 land.lock")
for fmt in ("agy", "claude", "plain"):
    expect_blocked(R, fmt, label="无 land.lock")
os.makedirs(os.path.dirname(land_lock), exist_ok=True)
with open(land_lock, "w", encoding="utf-8"):
    pass
for fmt in ("agy", "claude", "plain"):
    expect_blocked(R, fmt, label="残留无主 land.lock")


def hold_land_lock(path):
    import time
    seq = getattr(hold_land_lock, "seq", 0) + 1
    hold_land_lock.seq = seq
    ready = os.path.join(BASE, "land-lock-ready-{}-{}".format(os.getpid(), seq))
    try:
        os.unlink(ready)
    except FileNotFoundError:
        pass
    code = ("import fcntl,sys\n"
            "f=open(sys.argv[1], 'a+b')\n"
            "fcntl.flock(f.fileno(), fcntl.LOCK_EX)\n"
            "with open(sys.argv[2], 'w', encoding='utf-8') as g:\n"
            "    g.write('ready')\n"
            "sys.stdin.read()\n")
    p = subprocess.Popen([sys.executable, "-c", code, path, ready], stdin=subprocess.PIPE,
                         stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    deadline = time.time() + 5
    while time.time() < deadline:
        if p.poll() is not None:
            break
        try:
            with open(ready, encoding="utf-8") as f:
                if f.read() == "ready":
                    return p
        except OSError:
            pass
        time.sleep(0.02)
    if p.poll() is None:
        p.terminate()
    try:
        p.wait(timeout=5)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait(timeout=5)
    err = p.stderr.read() if p.stderr else ""
    raise SystemExit("没过：land.lock 持锁子进程没起来：%s" % err)


def release_land_holder(p):
    if p.poll() is None:
        p.terminate()
    try:
        p.wait(timeout=5)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait(timeout=5)


def expect_land_window_open(root, fmt, label=""):
    p = stop(root, fmt)
    body = p.stdout.strip()
    if fmt == "plain":
        chk(p.returncode == 0 and "正常：没有在跑/排队" in body,
            "%s plain 合批等待窗口应放行：rc=%s out=%s err=%s" % (label, p.returncode, body, p.stderr.strip()))
    else:
        chk(p.returncode == 0 and body == "{}",
            "%s %s 合批等待窗口应放行 {}：rc=%s out=%s err=%s" % (label, fmt, p.returncode, body, p.stderr.strip()))


holder = hold_land_lock(land_lock)
try:
    for fmt in ("agy", "claude", "plain"):
        expect_land_window_open(R, fmt, label="持有 land.lock")
    expect_land_window_open(W, "agy", label="主管 linked 持有 land.lock")
    st = run("bash", F, "hook", "status", "--root", R, ok=False)
    chk(st.returncode == 0 and "合批中：是" in st.stdout,
        "持有 land.lock 时 hook status 应标合批中：rc=%s out=%s" % (st.returncode, st.stdout))
finally:
    release_land_holder(holder)
for fmt in ("agy", "claude", "plain"):
    expect_blocked(R, fmt, label="释放 land.lock 后")
st = run("bash", F, "hook", "status", "--root", R, ok=False)
chk(st.returncode == 0 and "合批中：否" in st.stdout,
    "释放 land.lock 后 hook status 应标未合批：rc=%s out=%s" % (st.returncode, st.stdout))

holder = hold_land_lock(land_lock)
try:
    import time
    evdir = os.path.join(R, ".factory", "pump")
    os.makedirs(evdir, exist_ok=True)
    row = {"id": 1, "t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
           "job": "", "reason": "自检测试", "action": "看一眼"}
    with open(os.path.join(evdir, "events.jsonl"), "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False) + "\n")
    try:
        os.unlink(os.path.join(evdir, "events.read"))
    except FileNotFoundError:
        pass
    for fmt in ("agy", "claude", "plain"):
        p = stop(R, fmt)
        text = p.stdout.strip()
        if fmt == "plain":
            chk(p.returncode == 2 and "无人接听" in text and "未读叫醒 1 条" in text,
                "持有 land.lock 但有未读叫醒，plain 仍应拦：rc=%s out=%s" % (p.returncode, text))
        else:
            chk(p.returncode == 0, "持有 land.lock 但有未读叫醒，%s 应退 0：rc=%s" % (fmt, p.returncode))
            data = json.loads(text)
            want = "continue" if fmt == "agy" else "block"
            chk(data.get("decision") == want and "未读叫醒 1 条" in data.get("reason", ""),
                "持有 land.lock 但有未读叫醒，%s 仍应拦：%r" % (fmt, data))
finally:
    release_land_holder(holder)
    for name in ("events.jsonl", "events.read"):
        try:
            os.unlink(os.path.join(R, ".factory", "pump", name))
        except FileNotFoundError:
            pass

# 防死循环与总开关先放行，不碰水位线。
expect_empty(W, "claude", extra={"stop_hook_active": True}, label="stop_hook_active")
expect_empty(W, "agy", env_extra={"FAC_NO_WAKE_HOOK": "1"}, label="FAC_NO_WAKE_HOOK")

# 旁观会话：归属 session-A 且有同会话新鲜 working 心跳，session-B 放行。主管工作树 W 也有 .factory/pump（是工厂项目），
# 归属要按它自己的根登记：不登就是没归属，照旧拦。
run("bash", F, "hook", "claim", "--root", R, "--session-id", "session-A")
run("bash", F, "hook", "heartbeat", "--root", R, "--state", "working", "--session-id", "session-A")
run("bash", F, "hook", "claim", "--root", W, "--session-id", "session-A")
run("bash", F, "hook", "heartbeat", "--root", W, "--state", "working", "--session-id", "session-A")
expect_empty(R, "agy", extra={"conversation_id": "session-B"}, label="旁观会话")
expect_empty(W, "agy", extra={"conversation_id": "session-B"}, label="linked 旁观会话")

# 水位线补齐到当前提交：不再有领先非文档，放行。
with open(os.path.join(R, "_tmp/factory/fulltest.tsv"), "a", encoding="utf-8") as f:
    f.write("2026-01-01T00:00:01Z\t1\t%s\teng\tVERIFIED\t%s\t\t/ev\n" % (head, dims))
expect_empty(R, "agy", label="水位线已齐")
expect_empty(W, "agy", label="linked 水位线已齐")

# 之后只推纯文档：仍放行。
with open(os.path.join(R, "README.md"), "a", encoding="utf-8") as f:
    f.write("补充说明\n")
run("git", "add", "README.md", cwd=R)
run("git", "commit", "-qm", "docs direct", cwd=R)
run("git", "push", "-q", "origin", "HEAD:main", cwd=R)
run("git", "fetch", "-q", "origin", cwd=R)
expect_empty(R, "agy", label="纯文档领先")
expect_empty(W, "claude", label="linked 纯文档领先")

# 拿掉 fulltest.tsv 且没有 impact.json chains：水位线未启用，不误拦。
os.rename(os.path.join(R, "_tmp/factory/fulltest.tsv"), os.path.join(BASE, "fulltest-off.tsv"))
expect_empty(R, "agy", label="未启用仓")
expect_empty(W, "agy", label="linked 未启用仓")
print("wakehook waterline ok")
PYWLSTOP
r=$?; [ $r = 0 ] || cat "$T/wlstop.out"
ok "Stop 钩子水位线：工人 linked worktree（无 .factory/queue、.factory/pump）在主管有在跑/排队且无监听时 agy/claude/plain 一律放行 {} 退 0、两边零写盘，同一时刻主检出照旧拦（叫醒守卫，队空后改水位线拦）；主管在含 .factory/pump 的 linked worktree 队空、主检出水位线落后非文档直推时正常拦（agy continue/claude block/plain 退 2）并透出补救命令；无锁或残留无主 land.lock 不豁免，真持锁的 land/land --batch 等待窗口放行、释放即恢复拦截，持锁且有未读叫醒仍拦；纯文档、水位线已齐、未启用仓、旁观会话、stop_hook_active、FAC_NO_WAKE_HOOK 照旧放行 {} 且零写盘" $r


# 23b. v014-b5 第 2 轮回归：--separate-git-dir 真仓。Git 把独立 gitdir 当成首条主工作树报，
#      fulltest.project_root 绝不能起 gitdir 的父目录当项目根；hook stop 的有活无监听、队空水位线拦截与 fac health 的水位线行都读对真主工作树
python3 - "$H" "$F" "$T/wlsep-fixture" > "$T/wlsep.out" 2>&1 <<'PYWLSEP'
import json
import os
import subprocess
import sys

H, F, BASE = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import fulltest   # noqa: E402


def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)


def run(*a, cwd=None, text_in=None, env=None, ok=True):
    p = subprocess.run(list(a), cwd=cwd, input=text_in, text=True, capture_output=True, timeout=60, env=env)
    if ok and p.returncode != 0:
        raise SystemExit("命令没过 %s：rc=%s out=%s err=%s" % (a, p.returncode, p.stdout[-500:], p.stderr[-500:]))
    return p


def write(root, rel, text):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


os.makedirs(BASE, exist_ok=True)
bare = os.path.join(BASE, "sep-bare.git")
sepdir = os.path.join(BASE, "sep.git")
repo = os.path.join(BASE, "repo")
run("git", "init", "-q", "--bare", bare)
# 真仓夹具：仓库的 gitdir 单独放 BASE/sep.git，它的上一级是 BASE 这个杂乱目录（里面还有 bare 和别的），
# 一旦误取 gitdir 的父目录，project_root 会落到 BASE 而不是 repo，下面的断言就红
run("git", "clone", "-q", "--separate-git-dir", sepdir, bare, repo)
chk(os.path.isfile(os.path.join(repo, ".git")), ".git 应是文件（--separate-git-dir），夹具没搭对")
chk(os.path.isdir(sepdir), "独立 gitdir 不在，夹具没搭对")
run("git", "config", "user.name", "t", cwd=repo)
run("git", "config", "user.email", "t@example.invalid", cwd=repo)
write(repo, ".gitignore", "_tmp/\n.factory/\n")
write(repo, ".factory/config", "FAC_UI=no\nFAC_BASE=main\n")
write(repo, ".agents/skills/verify-ft/SKILL.md", "---\nname: verify-ft\ndescription: d\n---\n")
write(repo, "src.py", "x=1\n")
write(repo, "README.md", "说明\n")
run("git", "add", "-A", cwd=repo)
run("git", "commit", "-qm", "init", cwd=repo)
run("git", "push", "-q", "origin", "HEAD:main", cwd=repo)
run("git", "fetch", "-q", "origin", cwd=repo)
base_sha = run("git", "rev-parse", "HEAD", cwd=repo).stdout.strip()
dims = "能通=过;能用=过;好用=过;好看=过"
write(repo, "_tmp/factory/fulltest.tsv", "2026-01-01T00:00:00Z\t1\t%s\teng\tVERIFIED\t%s\t\t/ev\n" % (base_sha, dims))
write(repo, "src.py", "x=2\n")
run("git", "add", "src.py", cwd=repo)
run("git", "commit", "-qm", "code direct", cwd=repo)
run("git", "push", "-q", "origin", "HEAD:main", cwd=repo)
run("git", "fetch", "-q", "origin", cwd=repo)

# project_root 必须落到真主工作树，不能是独立 gitdir，也不能是 gitdir 的上一级。
got = fulltest.project_root(repo)
chk(os.path.realpath(got) == os.path.realpath(repo),
    "project_root(%s) 应返回真主工作树 %s，实际 %s" % (repo, repo, got))
chk(os.path.realpath(got) != os.path.realpath(sepdir), "project_root 落到了独立 gitdir 上：%s" % got)
chk(os.path.realpath(got) != os.path.realpath(BASE), "project_root 落到了 gitdir 的上一级：%s" % got)
# 从仓库里不传参数跑（git 自己算 common-dir）也要认对。
p = run("python3", "-c", "import sys; sys.path.insert(0, sys.argv[1]); import fulltest; print(fulltest.project_root())",
        os.path.join(H, "scripts"), cwd=repo)
chk(os.path.realpath(p.stdout.strip()) == os.path.realpath(repo), "不传参数时 project_root 也不对：%s" % p.stdout.strip())
# 普通仓口径不变（末段是 .git 就走上一级），不拿这条修坏原来的路。
plain = os.path.join(BASE, "plain")
run("git", "clone", "-q", bare, plain)
chk(os.path.realpath(fulltest.project_root(plain)) == os.path.realpath(plain), "普通仓的 project_root 变歪了")

# hook stop：有在跑、无监听，三格式照常拦（水位线先不写，只看叫醒守卫）。
os.makedirs(os.path.join(repo, ".factory", "pump"), exist_ok=True)
write(repo, ".factory/pump/state.json", '{"inflight":{"jrun":{"pid":1}}}\n')
for fmt in ("agy", "claude", "plain"):
    payload = json.dumps({"cwd": repo})
    p = run("bash", F, "hook", "stop", "--format", fmt, "--root", repo, text_in=payload, ok=False)
    text = p.stdout.strip()
    chk("在跑 1 件" in text and "没有活着的 fac pump 监听" in text,
        "separate-git-dir 仓有在跑无监听时 %s 没拦：rc=%s out=%s err=%s" % (fmt, p.returncode, text, p.stderr.strip()))
    if fmt == "plain":
        chk(p.returncode == 2, "plain 应退 2：rc=%s" % p.returncode)
    else:
        data = json.loads(text)
        want = "continue" if fmt == "agy" else "block"
        chk(p.returncode == 0 and data.get("decision") == want and set(data) == {"decision", "reason"},
            "%s 判定不对：rc=%s %r" % (fmt, p.returncode, data))

# 队空 + 主检出水位线落后非文档直推：三格式照常拦，且点名不能落在 gitdir 上。
write(repo, ".factory/pump/state.json", '{"inflight":{}}\n')
for fmt in ("agy", "claude", "plain"):
    p = run("bash", F, "hook", "stop", "--format", fmt, "--root", repo, text_in=json.dumps({"cwd": repo}), ok=False)
    text = p.stdout.strip()
    chk("【无回执直推】" in text and "fac fulltest --tier auto" in text,
        "separate-git-dir 仓队空水位线 %s 没拦：rc=%s out=%s err=%s" % (fmt, p.returncode, text, p.stderr.strip()))
    if fmt == "plain":
        chk(p.returncode == 2, "plain 应退 2：rc=%s" % p.returncode)
    else:
        data = json.loads(text)
        want = "continue" if fmt == "agy" else "block"
        chk(p.returncode == 0 and data.get("decision") == want and set(data) == {"decision", "reason"},
            "%s 判定不对：rc=%s %r" % (fmt, p.returncode, data))

# fulltest waterline 也读对根：从仓库里直接跑，水位线认得同一份 fulltest.tsv。
wj = run("python3", os.path.join(H, "scripts", "fulltest.py"), "waterline", "--root", repo, "--json").stdout
wd = json.loads(wj)
chk(wd.get("active") is True and wd.get("ahead") is True and "【无回执直推】" in (wd.get("reason") or ""),
    "waterline 在 separate-git-dir 仓没认到启用水位线：%r" % wd)
wm = run("python3", os.path.join(H, "scripts", "fulltest.py"), "waterline", "--root", repo, "--json", cwd=repo).stdout
chk(json.loads(wm).get("ahead") is True, "从仓库里跑 waterline 也不应对不上：%r" % json.loads(wm))

# fac health 的水位线行：删掉队列，队空应红告警并点名直推（不落 gitdir 上，也不因读错根而漏报）。
env = os.environ.copy()
env["FAC_COMMANDS"] = "off"
safe = os.path.join(repo, "_tmp", "factory", "last-sweep")
write(repo, "_tmp/factory/last-sweep", "0\n")
p = run("bash", F, "health", cwd=repo, env=env, ok=False)
chk("【要处理】" in p.stdout and "【无回执直推】" in p.stdout and "fac fulltest --tier auto" in p.stdout,
    "fac health 在 separate-git-dir 仓没报水位线：【rc=%s】%s" % (p.returncode, p.stdout))
print("wakehook separate-git-dir ok")
PYWLSEP
r=$?; [ $r = 0 ] || cat "$T/wlsep.out"
ok "--separate-git-dir 真仓：fulltest.project_root 落在真主工作树（不是独立 gitdir、也不是它的上一级），普通仓口径不变；hook stop 在跑无监听三格式照常拦、队空水位线落后非文档直推照常拦并透出补救命令；fulltest waterline 与 fac health 的水位线行也读对根" $r

# 23c. v015-b2 返工回归：land.lock 探测收口。a) 探锁用 LOCK_SH 非阻塞共享锁：两个进程同时连续调 hook.land_active，
#      没有独占持有者时全部判“没有”、0 次误报；另一个进程常驻持 LOCK_SH（等于一个并发只读探针正卡在探锁里）也判“没有”，
#      只有独占持有（fac land 的 flock -n 9）才判“合批中”，hook status 跟着显示是/否。
#      b) 严格 fail-closed：flock 抛 EACCES/EPERM/别的 errno/非 OSError 一律判“没有”，只有 EAGAIN/EWOULDBLOCK 才判“合批中”；
#      软链接、不可读、没有 root、没有锁文件、残留无主锁都判“没有”；探完锁文件一个字节没动。
python3 - "$H" "$F" "$T/landprobe-fixture" > "$T/landprobe.out" 2>&1 <<'PYLANDPROBE'
import errno
import fcntl
import hashlib
import os
import select
import shutil
import subprocess
import sys
import time

H, F, BASE = sys.argv[1], sys.argv[2], sys.argv[3]
SCRIPTS = os.path.join(H, "scripts")
sys.path.insert(0, SCRIPTS)
import hook  # land_active 的真正实现；下面只把 fulltest.project_root 换成同值的直接返回（省掉每次探根的 git 子进程，不在被测范围）


def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)


def run(*a, cwd=None, env=None):
    return subprocess.run(list(a), cwd=cwd, capture_output=True, text=True, timeout=60, env=env)


os.makedirs(BASE, exist_ok=True)
R = os.path.join(BASE, "main")
shutil.rmtree(R, ignore_errors=True)
run("git", "init", "-q", R)
lock = os.path.join(R, "_tmp", "factory", "land.lock")
os.makedirs(os.path.dirname(lock), exist_ok=True)
os.makedirs(os.path.join(R, ".factory", "pump"), exist_ok=True)
real_root = hook.fulltest.project_root
chk(real_root(R) == R, "夹具的 project_root 应落在自己：%s" % real_root(R))


def same_root(root=None):
    return R if root == R else real_root(root)


hook.fulltest.project_root = same_root


def fingerprint(path):
    st = os.stat(path)
    with open(path, "rb") as f:
        return (st.st_size, st.st_mtime_ns, hashlib.sha256(f.read()).hexdigest())


HOLD = ("import fcntl,sys\n"
        "f=open(sys.argv[1], 'rb')\n"
        "fcntl.flock(f.fileno(), int(sys.argv[2]))\n"
        "sys.stdout.write('ready\\n'); sys.stdout.flush()\n"
        "sys.stdin.read()\n")


def hold(mode, path=lock):
    """另起一个进程在这个锁文件上常驻持锁：LOCK_EX 等于 fac land 的 flock -n 9，LOCK_SH 等于一个并发只读探针正卡在探锁里。"""
    p = subprocess.Popen([sys.executable, "-c", HOLD, path, str(mode)], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    ready, _w, _x = select.select([p.stdout], [], [], 20)
    if not ready or p.stdout.readline().strip() != "ready":
        raise SystemExit("没过：持锁子进程没起来：" + not_ready(p))
    return p


def release(p):
    try:
        if p.poll() is None:
            p.stdin.close()   # 子进程读到 EOF 正常退出，锁随它一起放掉
            p.wait(timeout=20)
    except subprocess.TimeoutExpired:
        p.terminate()
        p.wait(timeout=20)


def not_ready(p):
    """子进程没报 ready：先结束它再读报错。它还活着时读 stderr 会一直等下去（父等子、子等父）。"""
    try:
        if p.poll() is None:
            p.kill()
            p.wait(timeout=20)
        return p.stderr.read()
    except Exception as e:   # 读不到报错也不能卡住，把异常名报出来
        return type(e).__name__


def wait_held():
    """等持锁真生效（等状态，不等时间）。"""
    deadline = time.time() + 20
    while time.time() < deadline:
        if hook.land_active(R):
            return
        time.sleep(0.02)
    raise SystemExit("没过：持锁子进程起了但 land_active 一直判没有")


HAMMER = ("import sys\n"
          "sys.path.insert(0, sys.argv[1])\n"
          "import hook\n"
          "R, n = sys.argv[2], int(sys.argv[3])\n"
          "hook.fulltest.project_root = lambda root=None: R\n"
          "sys.stdout.write('ready\\n'); sys.stdout.flush()\n"
          "sys.stdin.read()\n"
          "hits = 0\n"
          "for _ in range(n):\n"
          "    if hook.land_active(R):\n"
          "        hits += 1\n"
          "print(hits)\n")


def hammer(n, label):
    """两个进程报了 ready 才一起放行，各自连续调 n 次 hook.land_active(R)，返回各自判成“合批中”的次数。"""
    ps = []
    try:
        for _ in range(2):
            p = subprocess.Popen([sys.executable, "-c", HAMMER, SCRIPTS, R, str(n)], stdin=subprocess.PIPE,
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            ps.append(p)
            ready, _w, _x = select.select([p.stdout], [], [], 20)
            if not ready or p.stdout.readline().strip() != "ready":
                raise SystemExit("没过：%s 探针子进程没起来：%s" % (label, not_ready(p)))
        for p in ps:
            p.stdin.write("go\n")
            p.stdin.flush()
        hits = []
        for p in ps:
            rc, out, err = finish(p)
            chk(rc == 0, "%s 探针子进程没跑完：rc=%s err=%s" % (label, rc, err))
            hits.append(int(out.strip()))
        return hits
    finally:
        for p in ps:
            release(p)


def finish(p):
    """关掉 stdin 让子进程跑到头，收它的输出和退出码（communicate 会去 flush 已经关掉的 stdin，用不了）。"""
    if p.poll() is None:
        try:
            p.stdin.close()
        except OSError:
            pass
    out = p.stdout.read() if p.stdout else ""
    err = p.stderr.read() if p.stderr else ""
    p.wait(timeout=120)
    return p.returncode, out, err


def status_line():
    p = run("bash", F, "hook", "status", "--root", R)
    for line in p.stdout.splitlines():
        if line.startswith("合批中："):
            return line
    raise SystemExit("没过：hook status 没有合批中这一行：rc=%s out=%s err=%s" % (p.returncode, p.stdout, p.stderr))


# 没有锁文件、没有 root：判没有。
chk(not os.path.lexists(lock), "夹具不应预先有 land.lock")
chk(hook.land_active(R) is False, "没有 land.lock 应判没有")
chk(hook.land_active(None) is False, "没有 root 应判没有")

# 残留无主的 land.lock：判没有。
with open(lock, "wb") as f:
    f.write(b"stale\n")
chk(hook.land_active(R) is False, "残留无主 land.lock 应判没有")

# 不可读（000）：打不开就判没有，不绕、不报错。
os.chmod(lock, 0)
try:
    got = hook.land_active(R) if os.geteuid() != 0 else False
finally:
    os.chmod(lock, 0o644)
chk(got is False, "land.lock 不可读应判没有")

# 软链接：即使指过去的文件正被独占持有，也不跟过去，判没有。
real = os.path.join(BASE, "real.lock")
with open(real, "wb") as f:
    f.write(b"real\n")
os.unlink(lock)
os.symlink(real, lock)
hp = hold(fcntl.LOCK_EX, real)
try:
    chk(hook.land_active(R) is False, "land.lock 是软链接时应判没有（不跟到被独占持有的真文件）")
finally:
    release(hp)
os.unlink(lock)
os.unlink(real)
with open(lock, "wb") as f:
    f.write(b"stale\n")
before = fingerprint(lock)   # 下面所有探测（共享/独占持有、flock(1)、探针并发）都以它为准：锁文件一个字节不能动

# a) 并发共享探针不互打：两个进程同时连续调，没有独占持有者时全是 False、0 次误报。
#    说明：自由对跑撞不出那零点几微秒的持锁窗口（独占探锁下 8 个进程各 10 万次也是 0 误报），这条只当守卫；
#    撤回 LOCK_SH 必红的是下面“另一个进程常驻持共享锁”的两条（独占探锁下它们每次都判成合批中）。
N = 2000
chk(hammer(N, "无持有者") == [0, 0], "两个并发探针在没人持锁时互相误报了合批中")

# 另一个进程常驻持 LOCK_SH（并发只读探针卡在探锁里）：共享锁之间不冲突，仍判没有；status 也说否。
sh = hold(fcntl.LOCK_SH)
try:
    chk(hook.land_active(R) is False, "另一个进程只持共享锁时应判没有（并发只读探针不算合批）")
    chk(status_line() == "合批中：否", "另一个进程只持共享锁时 status 应标否")
    chk(hammer(N, "共享持有者") == [0, 0], "共享持有者在时两个并发探针互相误报了合批中")
finally:
    release(sh)

# 独占持有（fac land 的语义）才判合批中；status 标是。
ex = hold(fcntl.LOCK_EX)
try:
    wait_held()
    chk(hook.land_active(R) is True, "另一个进程持独占锁时应判合批中")
    chk(status_line() == "合批中：是", "另一个进程持独占锁时 status 应标是")
finally:
    release(ex)
chk(hook.land_active(R) is False, "独占锁释放后应判没有")

# 真 flock(1) 命令持锁（fac land 用的就是它）：同样判合批中；退出后恢复。
if shutil.which("flock"):
    fp = subprocess.Popen(["flock", lock, "-c", "cat"], stdin=subprocess.PIPE,
                          stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    try:
        wait_held()
        chk(hook.land_active(R) is True, "flock(1) 持锁时应判合批中")
    finally:
        release(fp)
    chk(hook.land_active(R) is False, "flock(1) 退出后应判没有")
else:
    print("没装 flock(1)，跳过 flock(1) 持锁这一条")

# b) EACCES 等一律 fail-closed：只有 EAGAIN/EWOULDBLOCK 才判合批中。
real_flock = fcntl.flock
SHARE = fcntl.LOCK_SH | fcntl.LOCK_NB
for code, text, want in ((errno.EACCES, "Permission denied", False),
                         (errno.EPERM, "Operation not permitted", False),
                         (errno.EBADF, "Bad file descriptor", False),
                         (errno.EINVAL, "Invalid argument", False),
                         (errno.EAGAIN, "Resource temporarily unavailable", True),
                         (errno.EWOULDBLOCK, "Operation would block", True)):
    calls = []

    def fake(fd, op, code=code, text=text, calls=calls):
        calls.append(op)
        raise OSError(code, text)

    fcntl.flock = fake
    try:
        got = hook.land_active(R)
    finally:
        fcntl.flock = real_flock
    chk(calls == [SHARE], "flock 报 %s 时应只探一次 LOCK_SH|LOCK_NB，实际 %r" % (errno.errorcode[code], calls))
    chk(got is want, "flock 报 %s 时应判 %s，实际 %s" % (errno.errorcode[code], want, got))


def boom(fd, op):
    raise RuntimeError("探锁崩了")


fcntl.flock = boom
try:
    got = hook.land_active(R)
finally:
    fcntl.flock = real_flock
chk(got is False, "flock 抛别的异常时应判没有，实际 %s" % got)

# 探到了空锁：放掉再退，不留着共享锁挡 fac land。
calls = []
fcntl.flock = lambda fd, op: calls.append(op)
try:
    got = hook.land_active(R)
finally:
    fcntl.flock = real_flock
chk(got is False and calls == [SHARE, fcntl.LOCK_UN], "探到空锁应 LOCK_UN 后判没有，实际 %s %r" % (got, calls))

after = fingerprint(lock)
chk(after == before, "探锁改动了 land.lock：之前 %r 之后 %r" % (before, after))
print("wakehook landprobe ok")
PYLANDPROBE
r=$?; [ $r = 0 ] || cat "$T/landprobe.out"
ok "land.lock 探测·并发共享探针：两个进程同时各连续调 2000 次 hook.land_active，没人持锁、或有并发进程常驻持共享锁时全判“没有”、0 次误报；只持共享锁不算合批中（status 标否），独占持有（python LOCK_EX、真 flock(1)）才判“合批中”（status 标是），释放即恢复；严格 fail-closed：flock 抛 EACCES/EPERM/EBADF/EINVAL 或别的异常一律判“没有”，只有 EAGAIN/EWOULDBLOCK 才判“合批中”，每次只探一次 LOCK_SH|LOCK_NB、探到空锁先 LOCK_UN；没有锁文件、没有 root、残留无主锁、不可读、软链接（真文件正被独占持有也不跟）都判“没有”，探完锁文件内容/mtime 不变" $r

# wakes 单例覆写回归
python3 - "$T" "$H/scripts" <<'PY' > "$T/wk-singleton.out" 2>&1
import json, os, sys, time
T, scripts = sys.argv[1], sys.argv[2]
sys.path.insert(0, scripts)
import wakes, pump
root = os.path.join(T, "wksingle")
import shutil
shutil.rmtree(root, ignore_errors=True)
os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
# 1. append_event 两次不同文案 -> 1 条，最新 4 件，count==2
st = pump.load_state(root)
r1 = wakes.append_event(root, st, "", "该合一批", "待合并攒到 3 件（a、b、c）")
r2 = wakes.append_event(root, st, "", "该合一批", "待合并攒到 4 件（a、b、c、d）")
assert r1 is True and r2 is False, (r1, r2)
rows = [json.loads(x) for x in open(os.path.join(root, ".factory", "pump", "events.jsonl")) if x.strip()]
assert len(rows) == 1, len(rows)
assert rows[0]["action"] == "待合并攒到 4 件（a、b、c、d）", rows[0]["action"]
assert int(rows[0]["count"]) == 2, rows[0]["count"]
# 2. 读完游标前进后再写 -> 新行
wakes.mark_read(root, rows[0]["id"])
st2 = pump.load_state(root)
r3 = wakes.append_event(root, st2, "", "该合一批", "待合并攒到 5 件（a、b、c、d、e）")
assert r3 is True, r3
rows2 = [json.loads(x) for x in open(os.path.join(root, ".factory", "pump", "events.jsonl")) if x.strip()]
assert len(rows2) == 2, len(rows2)
# 3. pending 连续两文案 -> 仅 1 条最新且 count==2
root2 = os.path.join(T, "wkpend")
shutil.rmtree(root2, ignore_errors=True)
os.makedirs(os.path.join(root2, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root2, ".factory", "queue"), exist_ok=True)
st3 = pump.load_state(root2)
ps = wakes.ProjectState(root2, now=time.time())
wakes._pending_put_locked(root2, st3, "", "该合一批", "first", ps, time.time())
wakes._pending_put_locked(root2, st3, "", "该合一批", "second", ps, time.time())
pend = wakes._read_pending(root2)
assert len(pend) == 1, len(pend)
assert pend[0]["action"] == "second" and int(pend[0]["count"]) == 2, pend
# 4. effective_events 两历史未读 -> 1 条最新 + 合并 count；不误合并队列空了
root3 = os.path.join(T, "wkeff")
shutil.rmtree(root3, ignore_errors=True)
os.makedirs(os.path.join(root3, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root3, ".factory", "queue"), exist_ok=True)
p = os.path.join(root3, ".factory", "pump", "events.jsonl")
with open(p, "w", encoding="utf-8") as f:
    f.write(json.dumps({"id":1,"t":"2026-01-01T00:00:01Z","job":"","reason":"该合一批","action":"3 件","count":1,"last":"2026-01-01T00:00:01Z","snap":{"ready_jobs":["j2"]}}, ensure_ascii=False)+"\n")
    f.write(json.dumps({"id":2,"t":"2026-01-01T00:00:02Z","job":"","reason":"该合一批","action":"4 件","count":1,"last":"2026-01-01T00:00:02Z","snap":{"ready_jobs":["j2"]}}, ensure_ascii=False)+"\n")
    f.write(json.dumps({"id":3,"t":"2026-01-01T00:00:03Z","job":"","reason":"队列空了","action":"x","count":1,"last":"2026-01-01T00:00:03Z"}, ensure_ascii=False)+"\n")
os.makedirs(os.path.join(root3, ".factory", "queue"), exist_ok=True)
with open(os.path.join(root3, ".factory", "queue", "ready.tsv"), "w") as f:
    f.write("1\tj2\n")
eff, exp = wakes.effective_events(root3)
he = [e for e in eff if e.get("reason") == "该合一批"]
assert len(he) == 1, [e.get("reason") for e in eff]
assert he[0]["id"] in (2, "2") and int(he[0]["count"]) == 2, he
assert he[0]["action"] == "4 件", he[0]["action"]
qk = [e for e in eff if e.get("reason") == "队列空了"]
assert len(qk) == 1, [e.get("reason") for e in eff]
# 5. 老账本 2 条历史未读（id=1 3 件、id=2 4 件）再 append_event 写 5 件 -> 改的是 id 最大的那条：
#    effective_events 仍 1 条、最新 5 件、count==3（改了最老那条的话，最新一条还是旧话 4 件）
#    t 取当下：写死的老时间会被算成「没人读」而走暂存，就测不到账本这一支
root4 = os.path.join(T, "wkdup")
shutil.rmtree(root4, ignore_errors=True)
os.makedirs(os.path.join(root4, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root4, ".factory", "queue"), exist_ok=True)
now5 = time.time()
p4 = os.path.join(root4, ".factory", "pump", "events.jsonl")
with open(p4, "w", encoding="utf-8") as f:
    f.write(json.dumps({"id":1,"t":wakes.iso(now5),"job":"","reason":"该合一批","action":"3 件","count":1,"last":wakes.iso(now5),"snap":{"ready_jobs":["j2"]}}, ensure_ascii=False)+"\n")
    f.write(json.dumps({"id":2,"t":wakes.iso(now5),"job":"","reason":"该合一批","action":"4 件","count":1,"last":wakes.iso(now5),"snap":{"ready_jobs":["j2"]}}, ensure_ascii=False)+"\n")
with open(os.path.join(root4, ".factory", "queue", "ready.tsv"), "w") as f:
    f.write("1\tj2\n")
st5 = pump.load_state(root4)
r5 = wakes.append_event(root4, st5, "", "该合一批", "待合并攒到 5 件（a、b、c、d、e）", now=now5)
assert r5 is False, r5
rows4 = [json.loads(x) for x in open(p4, encoding="utf-8") if x.strip()]
assert len(rows4) == 2, rows4
assert rows4[0]["action"] == "3 件" and int(rows4[0]["count"]) == 1, rows4[0]
assert rows4[1]["id"] == 2 and "5 件" in rows4[1]["action"] and int(rows4[1]["count"]) == 2, rows4[1]
eff4, _ = wakes.effective_events(root4, now=now5)
assert len(eff4) == 1 and eff4[0].get("reason") == "该合一批", eff4
assert "5 件" in eff4[0]["action"], eff4[0]["action"]
assert int(eff4[0]["count"]) == 3, eff4[0]["count"]
print("OK")
PY
r=$?; [ $r = 0 ] || cat "$T/wk-singleton.out"
ok "wakes 单例覆写·append_event 两次不同文案仍 1 条最新 4 件 count=2；读完后新行；pending 仅 1 条 count=2；effective_events 历史 2 条折叠为 1 条 (最新 id+合并 count) 且不误合并队列空了；老账本 2 条历史未读 (3 件/4 件) 再写 5 件改的是 id 最大那条，effective_events 1 条 5 件 count=3" $r

# 24. v017 根仓活卡死 events.pending.json 回归：
#     a) 活进程登记在 _tmp/factory/running/ 且工作树为仓库根 rr 时，placing.guard_path(rr, rr/.factory/pump/events.pending.json, "delete") 放行，
#        wakes.materialize_pending_locked(rr) 删掉 events.pending.json 并物化一条，第二次物化返回 [] 不重复写 events.jsonl；
#        目标为 rr 本身或命中该活 out 目录时 guard_path 仍返回 False（非根仓普通子工作树与仓外路径照旧拦）；
#     b) 模拟 placing.guard_remove 返回 (False, "blocked") 时，wakes._write_pending(rr, []) 兜底原子写 "[]\n"，
#        后续 _read_pending(rr) 与 materialize_pending_locked(rr) 返回 []（撤修必红：删兜底后 pending 留在盘上且二次物化重复写账）
python3 - "$H" "$T" <<'PYV17PEND' > "$T/v17-pending.out" 2>&1
import json, os, subprocess, sys, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import placing, wakes

def need(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)

root = os.path.join(T, "v17-root")
rd = os.path.join(root, "_tmp", "factory", "running")
outd = os.path.join(root, "_tmp", "factory", "trial", "out-e")
os.makedirs(rd, exist_ok=True)
os.makedirs(outd, exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "queue", "trial"), exist_ok=True)
with open(os.path.join(root, ".factory", "queue", "trial", "brief.md"), "w", encoding="utf-8") as f:
    f.write("# 任务\n资源：cpu=0.1 mem=0.1。\n")
with open(os.path.join(root, ".factory", "queue", "ready.tsv"), "w", encoding="utf-8") as f:
    f.write("1\ttrial\n")

proc = subprocess.Popen(["sleep", "30"])
try:
    with open(os.path.join(rd, "trial-e"), "w", encoding="utf-8") as f:
        f.write("\t".join([str(proc.pid), "trial", "作者", root, outd, "0", "tok"]) + "\n")
    pend = os.path.join(root, ".factory", "pump", "events.pending.json")
    now = time.time()
    row = {"job": "trial", "reason": "该合一批", "action": "待合并攒到 3 件",
           "t": wakes.iso(now), "last": wakes.iso(now), "count": 1,
           "snap": {"phase": "ready", "ready_jobs": ["trial"]}}
    with open(pend, "w", encoding="utf-8") as f:
        f.write(json.dumps([row], ensure_ascii=False) + "\n")

    # 目标为根仓本身、命中 out 目录、仓外路径照旧拦
    ok_rr, _real, why_rr = placing.guard_path(root, root, "delete")
    need(not ok_rr and why_rr, "目标为 rr 本身应被拦：%r" % ((ok_rr, why_rr),))
    ok_out, _real, why_out = placing.guard_path(root, outd, "delete")
    need(not ok_out and "在用" in why_out, "命中活 out 目录应被拦：%r" % ((ok_out, why_out),))
    outside = os.path.join(T, "v17-outside")
    os.makedirs(outside, exist_ok=True)
    ok_outside, _real, _why = placing.guard_path(root, outside, "delete")
    need(not ok_outside, "仓外路径应被拦")

    # 仓根活下 .factory/pump 内部运行态文件放行并真删掉
    ok_pump, _real, why_pump = placing.guard_path(root, pend, "delete")
    need(ok_pump, "根仓活下 events.pending.json 应放行：%r" % ((ok_pump, why_pump),))
    got1 = wakes.materialize_pending_locked(root)
    need(len(got1) == 1, "首次物化应生成 1 条：%r" % (got1,))
    need(not os.path.lexists(pend), "物化后 events.pending.json 应被删掉")
    evp = os.path.join(root, ".factory", "pump", "events.jsonl")
    n1 = len([x for x in open(evp, encoding="utf-8") if x.strip()])
    got2 = wakes.materialize_pending_locked(root)
    n2 = len([x for x in open(evp, encoding="utf-8") if x.strip()])
    need(got2 == [] and n1 == 1 and n2 == 1, "第二次物化应返回空且不重复写账：%r %r %r" % (got2, n1, n2))

    # b) guard_remove 被环境原因拦住时，_write_pending 兜底写 "[]\n"，后续读/物化都是 []
    root2 = os.path.join(T, "v17-root2")
    os.makedirs(os.path.join(root2, ".factory", "pump"), exist_ok=True)
    pend2 = os.path.join(root2, ".factory", "pump", "events.pending.json")
    with open(pend2, "w", encoding="utf-8") as f:
        f.write(json.dumps([{"job": "x", "reason": "任务书写错", "action": "改任务书"}], ensure_ascii=False) + "\n")
    old_rm = placing.guard_remove
    placing.guard_remove = lambda *a, **k: (False, "blocked")
    try:
        wakes._write_pending(root2, [])
    finally:
        placing.guard_remove = old_rm
    need(os.path.isfile(pend2) and open(pend2, encoding="utf-8").read() == "[]\n",
         "_write_pending 兜底应写 []：%r" % (open(pend2, encoding="utf-8").read() if os.path.exists(pend2) else None))
    need(wakes._read_pending(root2) == [], "_read_pending 应返回 []")
    need(wakes.materialize_pending_locked(root2) == [], "materialize_pending_locked 应返回 []")
finally:
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill(); proc.wait()
print("V17PENDOK")
PYV17PEND
r=$?; [ $r = 0 ] || cat "$T/v17-pending.out"
ok "v017 根仓活 events.pending.json：活进程登记在仓根时 guard_path(rr, rr/.factory/pump/events.pending.json) 放行、materialize 删暂存并只物化一次（二次返回空不重复写账）；目标 rr 本身/命中 out/仓外仍拦；guard_remove 失败时 _write_pending 兜底写 [] 且后续读与物化均空" $r
