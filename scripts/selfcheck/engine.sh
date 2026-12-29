echo "== 新工人 opencode、同一家"
sc_fixture
OC="$H/scripts/engines/opencode"
mkdir -p "$T/bin" "$T/owt" "$T/ocout1" "$T/ocout2" "$T/ocout3" "$T/ocout4" "$T/ocout5" "$T/ocout6" "$T/ocout7" "$T/probeout" "$T/ocouth" "$T/ocouth2" "$T/ocoutlow"
printf '# 任务\n请在这个工作树里干活。\n' > "$T/obrief.md"
# 假 opencode：按参数吐 opencode --format json 那种一行一个事件；模式由 FAKE_OC_MODE 给，调用参数和 OPENCODE_CONFIG_CONTENT 记到 FAKE_OC_LOG
cat > "$T/bin/opencode" <<'E'
#!/usr/bin/env python3
import json, os, sys, time
mode = os.environ.get("FAKE_OC_MODE", "normal")
args = sys.argv[1:]
log = os.environ.get("FAKE_OC_LOG", "")
if "--help" in args:
    hm = os.environ.get("FAKE_OC_HELP", "v2")
    if hm == "v1":
        print("Usage: opencode run [options]")
        print("  --pure")
        print("  --variant <v>")
        print("  --log-level ERROR")
    else:
        print("Usage: opencode run [options]")
        print("  --standalone")
        print("  --archived")
        print("  provider/model#variant")
        print("  --log-level <all|trace|debug|info|warn|warning|error|fatal|none>")
    sys.exit(0)
if log:
    with open(log, "a", encoding="utf-8") as f:
        f.write(json.dumps({"args": args, "config": os.environ.get("OPENCODE_CONFIG_CONTENT", "")}, ensure_ascii=False) + "\n")
def emit(o):
    print(json.dumps(o, ensure_ascii=False), flush=True)
sid = "ses-1"
if mode == "normal":
    emit({"type": "step_start", "sessionID": sid})
    emit({"type": "text", "sessionID": sid, "part": {"text": "第一条"}})
    emit({"type": "text", "sessionID": sid, "part": {"text": "   "}})
    emit({"type": "text", "sessionID": sid, "part": {"text": "最终报告"}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"total": 12, "input": 8, "output": 4, "cache": {"read": 3}}}})
    sys.exit(0)
if mode == "v2_no_total":
    emit({"type": "step_start", "sessionID": sid})
    emit({"type": "text", "sessionID": sid, "part": {"text": "最终报告"}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"input": 8, "output": 4, "reasoning": 2, "cache": {"read": 3, "write": 1}}}})
    sys.exit(0)
if mode == "empty":
    emit({"type": "step_start", "sessionID": sid})
    emit({"type": "text", "sessionID": sid, "part": {"text": "   "}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"total": 2, "input": 2, "output": 0, "cache": {"read": 0}}}})
    sys.exit(0)
if mode == "last_error":
    emit({"type": "text", "sessionID": sid, "part": {"text": "做了一半"}})
    emit({"type": "error", "sessionID": sid, "error": {"name": "OtherError", "message": "boom"}})
    sys.exit(0)
if mode == "down404":
    emit({"type": "error", "sessionID": sid, "error": {"name": "APIError", "message": "404 model_not_found: model is not found"}})
    sys.exit(1)
if mode == "up502":
    emit({"type": "error", "sessionID": sid, "error": {"name": "APIError", "message": "502 Bad Gateway from upstream"}})
    sys.exit(1)
if mode == "auth401":
    emit({"type": "error", "sessionID": sid, "error": {"name": "APIError", "message": "401 Unauthorized: invalid api key"}})
    sys.exit(1)
if mode == "die_midway":   # 说了句话就带着错误码退，没有 step_finish
    emit({"type": "text", "sessionID": sid, "part": {"text": "我先看看"}})
    sys.exit(3)
if mode == "retry_once":
    p = os.environ.get("FAKE_OC_STATE", "")
    n = 0
    try:
        n = int(open(p, encoding="utf-8").read().strip())
    except Exception:
        n = 0
    if n == 0:
        try:
            with open(p, "w", encoding="utf-8") as f:
                f.write("1")
        except Exception:
            pass
        emit({"type": "error", "sessionID": sid, "error": {"name": "APIError", "message": "429 Rate limit exceeded, retry after 2"}})
        sys.exit(1)
    emit({"type": "text", "sessionID": sid, "part": {"text": "接上了"}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"total": 5, "input": 4, "output": 1, "cache": {"read": 0}}}})
    sys.exit(0)
if mode in ("always429", "always429_default"):
    ev = {"type": "error", "sessionID": sid, "error": {"name": "APIError", "message": "429 Rate limit exceeded"}}
    if mode == "always429":
        ev["error"]["data"] = {"retryAfter": 120}
    emit(ev)
    sys.exit(1)
FREE = 'level=ERROR message="stream error" error.error="AI_APICallError: Free usage limit reached. Free models work in OpenCode"'
if mode == "free_wait":       # 免费额度用完：不报事件、不退，只往日志里写一句就干等
    print(FREE, file=sys.stderr, flush=True)
    time.sleep(30)
    sys.exit(0)
if mode == "free_wait_recover":
    print(FREE + "; try again in 120 seconds", file=sys.stderr, flush=True)
    time.sleep(30)
    sys.exit(0)
if mode == "free_then_ok":    # 看到过那一句，可后面又接着干完了
    print(FREE, file=sys.stderr, flush=True)
    time.sleep(0.5)
    emit({"type": "step_start", "sessionID": sid})
    time.sleep(2)
    emit({"type": "text", "sessionID": sid, "part": {"text": "还是做完了"}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"total": 3, "input": 2, "output": 1, "cache": {"read": 0}}}})
    sys.exit(0)
if mode == "silent":
    time.sleep(30)
    sys.exit(0)
if mode in ("compact", "compact_end"):   # 上下文满了自动压缩：摘要、stop、opencode 自己塞一句，隔一会儿才开新的一步
    emit({"type": "step_start", "sessionID": sid})
    emit({"type": "text", "sessionID": sid, "part": {"text": "## Objective 压缩摘要"}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"total": 3, "input": 2, "output": 1, "cache": {"read": 0}}}})
    emit({"type": "text", "sessionID": sid, "part": {"synthetic": True, "metadata": {"compaction_continue": True}, "text": "Continue if you have next steps"}})
    if mode == "compact_end":
        sys.exit(0)
    time.sleep(2.5)
    emit({"type": "step_start", "sessionID": sid})
    emit({"type": "text", "sessionID": sid, "part": {"text": "压缩后做完了"}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"total": 3, "input": 2, "output": 1, "cache": {"read": 0}}}})
    sys.exit(0)
if mode == "hang":
    pf = os.environ.get("FAKE_OC_PID", "")
    if pf:
        with open(pf, "w", encoding="utf-8") as f:
            f.write(str(os.getpid()))
    emit({"type": "step_start", "sessionID": sid})
    emit({"type": "text", "sessionID": sid, "part": {"text": "回复完不退"}})
    emit({"type": "step_finish", "sessionID": sid, "part": {"reason": "stop", "tokens": {"total": 3, "input": 2, "output": 1, "cache": {"read": 0}}}})
    time.sleep(30)
    sys.exit(0)
sys.exit(2)
E
chmod +x "$T/bin/opencode"
export FAKE_OC_LOG="$T/oclog"

# 1. 正常做完：stdout.txt 取最后一条非空 text，raw.ndjson 存原始事件，usage.json 存用量，退出 0
#    （负向核对：不取最后一条、把空 text 当报告、漏写 usage 任一，下面几条红）
: > "$T/oclog"
"$OC" "$T/owt" "$T/obrief.md" "$T/ocout1" 20 >/dev/null 2>&1; a=$?
[ "$a" = 0 ] && [ "$(cat "$T/ocout1/stdout.txt")" = "最终报告" ] && [ -s "$T/ocout1/raw.ndjson" ] && [ "$(wc -l < "$T/ocout1/raw.ndjson" | tr -d ' ')" = 5 ]; b=$?
python3 - "$T/ocout1" <<'PYUS' >/dev/null 2>&1
import json, sys
u = json.load(open(sys.argv[1] + "/usage.json", encoding="utf-8"))
assert u["total"] == 12 and u["input"] == 8 and u["output"] == 4 and u["cache"]["read"] == 3, u
PYUS
c=$?
[ "$b" = 0 ] && [ "$c" = 0 ]; ok "opencode 正常做完：退出 0，stdout.txt 是最后一条非空 text，raw.ndjson 存原始事件，usage.json 存用量（rc=${a}）" $?

# 2. 空回复、最后是 error 事件：不算做成，退出非 0，不写成功报告
FAKE_OC_MODE=empty "$OC" "$T/owt" "$T/obrief.md" "$T/ocout2" 20 >/dev/null 2>&1; a=$?
[ "$a" != 0 ] && [ ! -s "$T/ocout2/stdout.txt" ] && grep -q '没有返回报告' "$T/ocout2/stderr.txt"; b=$?
FAKE_OC_MODE=last_error "$OC" "$T/owt" "$T/obrief.md" "$T/ocout3" 20 >/dev/null 2>&1; c=$?
[ "$c" != 0 ] && [ ! -s "$T/ocout3/stdout.txt" ] && grep -q '最后一个是 error' "$T/ocout3/stderr.txt"; d=$?
[ "$b" = 0 ] && [ "$d" = 0 ]; ok "opencode 空回复、最后是 error 事件：都不算做成，退出非 0，stdout.txt 是空的（空=$a 错=${c}）" $?
# 2b. 中途带着错误码退：说过几句话也不算做成，退出码原样带回；思考档缺省 max，能换
FAKE_OC_MODE=die_midway "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutm" 20 >/dev/null 2>&1; a=$?
FAKE_OC_LOG="$T/ocvar" FAKE_OC_MODE=normal "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutm" 20 >/dev/null 2>&1; FAC_OPENCODE_VARIANT=high FAKE_OC_LOG="$T/ocvar" FAKE_OC_MODE=normal "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutm" 20 >/dev/null 2>&1
b="$(grep -oE '"-m", "[^"]+#(max|high)"' "$T/ocvar" | tr -d '"\n ')"
[ "$a" = 3 ]; ok "opencode 中途带错误码退：说过话也不算做成，退出码照带（rc=$a 档=${b}）" $?

# 2c. 上下文满了自动压缩：接着等它干完，报告取压缩以后那句；压缩完就断的，摘要不当报告
#     （负向核对：不认 compaction_continue，第一条 1 秒后被收掉、报告变成 opencode 自己那句，红）
FAC_OPENCODE_EXIT_GRACE=1 FAKE_OC_MODE=compact "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutc1" 20 >/dev/null 2>&1; a=$?
FAC_OPENCODE_EXIT_GRACE=1 FAKE_OC_MODE=compact_end "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutc2" 20 >/dev/null 2>&1; b=$?
[ "$a" = 0 ] && [ "$(cat "$T/ocoutc1/stdout.txt")" = "压缩后做完了" ] && ! grep -q '收掉了' "$T/ocoutc1/stderr.txt" && [ "$b" != 0 ] && [ ! -s "$T/ocoutc2/stdout.txt" ]; ok "opencode 上下文满了自动压缩：等它接着干完，报告取最后那句；压缩完就断的不算做成（${a} ${b}）" $?

# 2d. 免费额度用完时 opencode 只在日志里写一句就干等：认出来就收手退 75、写冷却；后来又有动静的不收；开跑一直没一个字的也收，算上游故障
#     （负向核对：不带 --print-logs 或不认那一句，第一条要等到时限退 124，红；不看后来的动静，第二条被误收，红；不管没动静的，第三条退 124，红）
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutf1" 12 >/dev/null 2>&1; a=$?
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_then_ok "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutf2" 20 >/dev/null 2>&1; b=$?
FAC_OPENCODE_SILENT_S=1 FAKE_OC_MODE=silent "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutf3" 12 >/dev/null 2>&1; c=$?
tail -1 "$T/oclog" | grep -q -- '--print-logs'; d=$?
[ "$a" = 75 ] && grep -q '免费额度用完' "$T/ocoutf1/cooldown" && grep -q '免费额度用完' "$T/ocoutf1/quota-exhausted.txt" && [ "$b" = 0 ] && [ "$(cat "$T/ocoutf2/stdout.txt")" = "还是做完了" ] && [ "$c" = 1 ] && grep -q '^上游故障' "$T/ocoutf3/engine-fault.txt" && [ "$d" = 0 ]; ok "opencode 免费额度用完不干等：认出来退 75、写冷却；又有动静的不收；一直没一个字的算上游故障（${a} ${b} ${c} ${d}）" $?

# 2d2. 免费额度无明确恢复时刻：阶梯计数按工人/机器存在共用配置目录的 free-streak/（不是每件活自己的 outdir，
#      也不放 cooldown/——那里的文件名就是工人名），同 UTC 日跨不同活连续耗尽按 1h、3h、6h；任意一件正常退出 0 不清零（保留当日累计，另写 opencode.ok 首试通过标记）；上游给了恢复时刻照上游
#      （负向核对：streak 写回 outdir，第 2 件不同活仍是 1h、共用文件没有，红；成功清零，第 4 件误回 1h，红；显式恢复时刻被阶梯盖住，最后一条红）
LADDER_STREAK="$HOME/.config/factory/free-streak/opencode"
LEGACY_STREAK="$HOME/.config/factory/cooldown/opencode.free-streak"
rm -f "$LADDER_STREAK" "$LEGACY_STREAK" "$HOME/.config/factory/free-streak/opencode.ok"
LA="$T/ladder/jobA/out-opencode"; LB="$T/ladder/jobB/out-opencode"; LC="$T/ladder/jobC/out-opencode"
LD="$T/ladder/jobD/out-opencode"; LE="$T/ladder/jobE/out-opencode"; LF="$T/ladder/jobF/out-opencode"
nowl1="$(date +%s)"
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$OC" "$T/owt" "$T/obrief.md" "$LA" 12 >/dev/null 2>&1; lrc1=$?
cp "$LA/cooldown" "$T/ladder1.cooldown"
python3 - "$LADDER_STREAK" "$LA" <<'PYLAD1' >/dev/null 2>&1
import os, sys
p, out = sys.argv[1], sys.argv[2]
parts = open(p, encoding="utf-8").read().split()
until = open(out + "/cooldown", encoding="utf-8").read().split()[0]
assert len(parts) == 3 and parts[1] == "1" and parts[2] == until, parts
assert not os.path.exists(out + "/opencode.free-streak")
PYLAD1
ladloc=$?
nowl2="$(date +%s)"
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$OC" "$T/owt" "$T/obrief.md" "$LB" 12 >/dev/null 2>&1; lrc2=$?
cp "$LB/cooldown" "$T/ladder2.cooldown"
nowl3="$(date +%s)"
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$OC" "$T/owt" "$T/obrief.md" "$LC" 12 >/dev/null 2>&1; lrc3=$?
cp "$LC/cooldown" "$T/ladder3.cooldown"
python3 - "$T" "$nowl1" "$nowl2" "$nowl3" "$LADDER_STREAK" "$LEGACY_STREAK" <<'PYLAD' >/dev/null 2>&1
import os, sys
root, nums = sys.argv[1], [int(x) for x in sys.argv[2:5]]
want = [(3600, "UTC 当日第 1 次，1 小时后重试"), (10800, "UTC 当日第 2 次，3 小时后重试"), (21600, "UTC 当日第 3 次，6 小时后重试")]
for i, (sec, text) in enumerate(want, 1):
    row = open(root + "/ladder%d.cooldown" % i, encoding="utf-8").read().split(None, 1)
    t = int(row[0])
    assert nums[i-1] + sec - 120 <= t <= nums[i-1] + sec + 180, (i, nums[i-1], t, sec)
    assert text in row[1], row
streak = open(sys.argv[5], encoding="utf-8").read().split()
assert len(streak) == 3 and streak[1] == "3", streak
assert streak[2] == open(root + "/ladder3.cooldown", encoding="utf-8").read().split()[0], streak
for job in ("jobA", "jobB", "jobC"):
    assert not os.path.exists(root + "/ladder/%s/out-opencode/opencode.free-streak" % job)
assert not os.path.exists(sys.argv[6]), "阶梯计数还在 cooldown/ 里：那里的文件名就是工人名"
PYLAD
lad123=$?
FAKE_OC_MODE=normal "$OC" "$T/owt" "$T/obrief.md" "$LD" 20 >/dev/null 2>&1; lrcok=$?
python3 - "$LADDER_STREAK" "$LD" "$HOME/.config/factory/free-streak/opencode.ok" <<'PYLADOK' >/dev/null 2>&1
import os, sys
parts = open(sys.argv[1], encoding="utf-8").read().split()
assert len(parts) == 3 and parts[1] == "3", parts
assert os.path.isfile(sys.argv[3]), sys.argv[3]
assert not os.path.exists(sys.argv[2] + "/opencode.free-streak")
PYLADOK
lclear=$?
nowl4="$(date +%s)"
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$OC" "$T/owt" "$T/obrief.md" "$LE" 12 >/dev/null 2>&1; lrc4=$?
cp "$LE/cooldown" "$T/ladder4.cooldown"
python3 - "$T" "$nowl4" "$LADDER_STREAK" <<'PYLAD4' >/dev/null 2>&1
import sys
row = open(sys.argv[1] + "/ladder4.cooldown", encoding="utf-8").read().split(None, 1)
t = int(row[0]); now = int(sys.argv[2])
assert now + 21600 - 120 <= t <= now + 21600 + 180, (now, t)
assert "UTC 当日第 4 次，6 小时后重试" in row[1], row
parts = open(sys.argv[3], encoding="utf-8").read().split()
assert len(parts) == 3 and parts[1] == "4" and parts[2] == str(t), parts
PYLAD4
lad4=$?
# 跨 UTC 日：昨天（UTC）已经记到第 3 次，今天再耗尽从 1 小时重新数，冷却原因写明按 UTC 当日计
#      （负向核对：不比日期只累加次数，这一条是第 4 次仍是 6 小时，红；原因文字不带 UTC，红）
LH="$T/ladder/jobH/out-opencode"
python3 - "$LADDER_STREAK" <<'PYLADY' >/dev/null 2>&1
import datetime, os, sys, time
os.makedirs(os.path.dirname(sys.argv[1]), exist_ok=True)
yesterday = datetime.datetime.fromtimestamp(time.time(), datetime.timezone.utc).date() - datetime.timedelta(days=1)
open(sys.argv[1], "w", encoding="utf-8").write("%s 3\n" % yesterday)
PYLADY
nowh="$(date +%s)"
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$OC" "$T/owt" "$T/obrief.md" "$LH" 12 >/dev/null 2>&1; lrch=$?
cp "$LH/cooldown" "$T/ladderH.cooldown"
python3 - "$T" "$nowh" "$LADDER_STREAK" <<'PYLADH' >/dev/null 2>&1
import datetime, sys, time
row = open(sys.argv[1] + "/ladderH.cooldown", encoding="utf-8").read().split(None, 1)
t = int(row[0]); now = int(sys.argv[2])
assert now + 3600 - 120 <= t <= now + 3600 + 180, (now, t)
assert "UTC 当日第 1 次，1 小时后重试" in row[1], row
parts = open(sys.argv[3], encoding="utf-8").read().split()
d = datetime.datetime.fromtimestamp(time.time(), datetime.timezone.utc).date()   # 跑的这一下正好跨 UTC 零点也算对
assert len(parts) == 3 and parts[1] == "1" and parts[0] in (str(d), str(d - datetime.timedelta(days=1))) and parts[2] == str(t), parts
PYLADH
ladh=$?
nowr="$(date +%s)"
FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait_recover "$OC" "$T/owt" "$T/obrief.md" "$LF" 12 >/dev/null 2>&1; lrcr=$?
cp "$LF/cooldown" "$T/ladder-recover.cooldown"
python3 - "$T" "$nowr" <<'PYLADR' >/dev/null 2>&1
import sys
row = open(sys.argv[1] + "/ladder-recover.cooldown", encoding="utf-8").read().split(None, 1)
t = int(row[0]); now = int(sys.argv[2])
assert now + 100 <= t <= now + 180, (now, t)
assert "当日第" not in row[1], row
PYLADR
ladr=$?
rm -f "$LADDER_STREAK"
LG="$T/ladder/jobG/out-opencode"
CUSTOM_STREAK="$T/custom-cfg/sub/custom.free-streak"
FAC_FREE_STREAK_FILE="$CUSTOM_STREAK" FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$OC" "$T/owt" "$T/obrief.md" "$LG" 12 >/dev/null 2>&1; lrcg=$?
python3 - "$CUSTOM_STREAK" "$LADDER_STREAK" "$LG" <<'PYLADG' >/dev/null 2>&1
import os, sys
parts = open(sys.argv[1], encoding="utf-8").read().split()
assert len(parts) == 3 and parts[1] == "1" and parts[2] == open(sys.argv[3] + "/cooldown", encoding="utf-8").read().split()[0], parts
assert not os.path.exists(sys.argv[2]), sys.argv[2]
assert not os.path.exists(sys.argv[3] + "/opencode.free-streak")
PYLADG
ladg=$?
[ "$lrc1$lrc2$lrc3" = 757575 ] && [ "$ladloc$lad123" = 00 ] && [ "$lrcok" = 0 ] && [ "$lclear" = 0 ] && [ "$lrc4" = 75 ] && [ "$lad4" = 0 ] && [ "$lrcr" = 75 ] && [ "$ladr" = 0 ] && [ "$lrch" = 75 ] && [ "$ladh" = 0 ] && [ "$lrcg" = 75 ] && [ "$ladg" = 0 ]; ok "opencode 免费耗尽阶梯退避：按机器共用配置（free-streak/，不在 cooldown/）跨不同 outdir 累计同日 1h→3h→6h，原因写 UTC 当日第几次和退避；跨 UTC 日从 1h 重新数；任一件跑通不清零累计（第 4 次仍是 6h）并写 opencode.ok；FAC_FREE_STREAK_FILE 优先；显式恢复时刻优先（码=${lrc1}${lrc2}${lrc3}${lrcok}${lrc4}${lrcr}${lrch}${lrcg} 判=${ladloc}${lad123}${lad4}${ladr}${ladh}${ladg} 清=${lclear}）" $?

# 2e. 上游明说工人毛病：404 model_not_found 写“下架”，502 写“上游故障”，401 写“登录失效”到 engine-fault.txt；普通的 error 事件不写
#     （负向核对：classify_engine_fault 少认一类，对应文件没有或种类错，红；普通 boom 也写，红）
mkdir -p "$T/ocfault1" "$T/ocfault2" "$T/ocfault3"
FAKE_OC_MODE=down404 "$OC" "$T/owt" "$T/obrief.md" "$T/ocfault1" 20 >/dev/null 2>&1; e1=$?
FAKE_OC_MODE=up502 "$OC" "$T/owt" "$T/obrief.md" "$T/ocfault2" 20 >/dev/null 2>&1; e2=$?
FAKE_OC_MODE=auth401 "$OC" "$T/owt" "$T/obrief.md" "$T/ocfault3" 20 >/dev/null 2>&1; e3=$?
grep -q '^下架 .*404 model_not_found' "$T/ocfault1/engine-fault.txt"; f1=$?
grep -q '^上游故障 .*502 Bad Gateway' "$T/ocfault2/engine-fault.txt"; f2=$?
grep -q '^登录失效 .*401 Unauthorized' "$T/ocfault3/engine-fault.txt"; f3=$?
[ ! -e "$T/ocout3/engine-fault.txt" ]; f4=$?
[ "$e1" != 0 ] && [ "$e2" != 0 ] && [ "$e3" != 0 ] && [ "$f1$f2$f3$f4" = 0000 ]; ok "opencode 工人故障明说：404 下架、502 上游故障、401 登录失效写 engine-fault.txt；普通错误不写（码=${e1}${e2}${e3} 文=${f1}${f2}${f3}${f4}）" $?

# v2_no_total 用量路径：tokens 无 total 时自动算分项之和
: > "$T/oclog"
FAKE_OC_MODE=v2_no_total "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutnt" 20 >/dev/null 2>&1; a=$?
[ "$a" = 0 ] && [ "$(cat "$T/ocoutnt/stdout.txt")" = "最终报告" ]; b=$?
python3 - "$T/ocoutnt" <<'PYNT' >/dev/null 2>&1
import json, sys
u = json.load(open(sys.argv[1] + "/usage.json", encoding="utf-8"))
assert u["total"] == 8+4+2+3+1, u
PYNT
c=$?
[ "$b" = 0 ] && [ "$c" = 0 ]; ok "opencode v2_no_total：usage.json total 自动算分项之和（rc=${a}）" $?

# v1 兼容路径：FAKE_OC_HELP=v1
: > "$T/oclog"
FAKE_OC_HELP=v1 FAKE_OC_MODE=normal FAC_OPENCODE_VARIANT=high "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutv1" 20 >/dev/null 2>&1; a=$?
python3 - "$T/oclog" <<'PYV1' >/dev/null 2>&1
import json, sys
rec = json.loads(open(sys.argv[1], encoding="utf-8").read().splitlines()[-1])
aa = rec["args"]
assert aa[:2] == ["run", "--pure"], aa
assert "--archived" not in aa and "--standalone" not in aa, aa
assert "-m" in aa and aa[aa.index("-m")+1] == "opencode/deepseek-v4.1-flash-free", aa
assert "--variant" in aa and aa[aa.index("--variant")+1] == "high", aa
assert aa[aa.index("--log-level")+1] == "ERROR", aa
PYV1
b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "opencode v1 兼容：--pure、-m model、--variant、--log-level ERROR（rc=${a}）" $?

# v2 思考档（默认 v2 帮助）：缺省产出 #max；自定义 FAC_OPENCODE_VARIANT=high 产出 #high
: > "$T/oclog"
FAKE_OC_LOG="$T/oclog" FAKE_OC_MODE=normal "$OC" "$T/owt" "$T/obrief.md" "$T/ocouth" 20 >/dev/null 2>&1; a=$?
python3 - "$T/oclog" <<'PYV2DEF' >/dev/null 2>&1
import json, sys
rec = json.loads(open(sys.argv[1], encoding="utf-8").read().splitlines()[-1])
aa = rec["args"]
assert "-m" in aa and aa[aa.index("-m")+1] == "opencode/deepseek-v4.1-flash-free#max", aa
PYV2DEF
b=$?
: > "$T/oclog"
FAC_OPENCODE_VARIANT=high FAKE_OC_LOG="$T/oclog" FAKE_OC_MODE=normal "$OC" "$T/owt" "$T/obrief.md" "$T/ocouth2" 20 >/dev/null 2>&1; c=$?
python3 - "$T/oclog" <<'PYV2HIGH' >/dev/null 2>&1
import json, sys
rec = json.loads(open(sys.argv[1], encoding="utf-8").read().splitlines()[-1])
aa = rec["args"]
assert "-m" in aa and aa[aa.index("-m")+1] == "opencode/deepseek-v4.1-flash-free#high", aa
PYV2HIGH
d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "opencode v2 思考档：缺省 #max、FAC_OPENCODE_VARIANT=high 产出 #high（def=${a}${b} high=${c}${d}）" $?

# v2 模型自带 #variant：不双拼 #，配置锁纯模型名（即使未清 FAC_OPENCODE_VARIANT）
: > "$T/oclog"
FAC_OPENCODE_MODEL="opencode/deepseek-v4.1-flash-free#low" FAC_OPENCODE_VARIANT=max FAKE_OC_LOG="$T/oclog" FAKE_OC_MODE=normal "$OC" "$T/owt" "$T/obrief.md" "$T/ocoutlow" 20 >/dev/null 2>&1; a=$?
python3 - "$T/oclog" <<'PYV2LOW' >/dev/null 2>&1
import json, sys
rec = json.loads(open(sys.argv[1], encoding="utf-8").read().splitlines()[-1])
aa = rec["args"]
assert "-m" in aa and aa[aa.index("-m")+1] == "opencode/deepseek-v4.1-flash-free#low", aa
assert "#low#" not in " ".join(aa) and "#low#max" not in " ".join(aa), aa
c = json.loads(rec["config"])
m = "opencode/deepseek-v4.1-flash-free"
assert c["model"] == m and c["small_model"] == m, c
assert c["agent"]["compaction"]["model"] == m and c["agent"]["title"]["model"] == m and c["agent"]["summary"]["model"] == m, c
assert c["enabled_providers"] == ["opencode"], c
def vals(o):
    out = []
    if isinstance(o, dict):
        for k, v in o.items():
            if "model" in k and isinstance(v, str):
                out.append(v)
            out += vals(v)
    elif isinstance(o, list):
        for v in o:
            out += vals(v)
    return out
assert set(vals(c)) == {m}, vals(c)
PYV2LOW
b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "opencode v2 模型自带 #low：-m 严格 #low 不双拼，配置锁纯模型名（rc=${a} 文=${b}）" $?

: > "$T/oclog"
FAKE_OC_MODE=normal "$OC" "$T/owt" "$T/obrief.md" "$T/ocout4" 20 >/dev/null 2>&1

# 3. 每轮用 OPENCODE_CONFIG_CONTENT 把模型锁死：model、small_model、压缩和起标题 agent 都同一个，provider 只放行这一个；
#    FAC_OPENCODE_MODEL 可换；带“-”的小脚本（opencode-ember）真正跑得通、模型按它的环境变量来
#    （负向核对：漏改 small_model/agent.compaction/title、enabled_providers 放行多个 provider、或包装脚本没生效，下面红）
python3 - "$T/oclog" opencode/deepseek-v4.1-flash-free <<'PYCFG' >/dev/null 2>&1
import json, sys
rec = json.loads(open(sys.argv[1], encoding="utf-8").read().splitlines()[-1])
m = sys.argv[2]
a = rec["args"]
assert a[:2] == ["run", "--standalone"], a
assert "--archived" in a and "--auto" in a, a
assert "--pure" not in a and "--variant" not in a, a
assert "--format" in a and a[a.index("--format") + 1] == "json", a
assert "-m" in a and a[a.index("-m") + 1] == m + "#max", a
assert a[a.index("--log-level") + 1] == "error", a
c = json.loads(rec["config"])
assert c["model"] == m and c["small_model"] == m, c
assert c["agent"]["compaction"]["model"] == m and c["agent"]["title"]["model"] == m, c
assert c["enabled_providers"] == [m.split("/", 1)[0]], c
def vals(o):
    out = []
    if isinstance(o, dict):
        for k, v in o.items():
            if "model" in k and isinstance(v, str):
                out.append(v)
            out += vals(v)
    elif isinstance(o, list):
        for v in o:
            out += vals(v)
    return out
assert set(vals(c)) == {m}, vals(c)
PYCFG
a=$?
cat > "$EN/opencode-ember" <<EOF
#!/usr/bin/env bash
# 同一家：ember
# 用的命令：opencode
export FAC_OPENCODE_MODEL=opencode/muse-ember-1.1-free
exec "$OC" "\$@"
EOF
chmod +x "$EN/opencode-ember"
: > "$T/oclog"
"$EN/opencode-ember" "$T/owt" "$T/obrief.md" "$T/ocout4" 20 >/dev/null 2>&1; b=$?
[ "$b" = 0 ] && [ "$(cat "$T/ocout4/stdout.txt")" = "最终报告" ]; c=$?
python3 - "$T/oclog" opencode/muse-ember-1.1-free <<'PYCFG2' >/dev/null 2>&1
import json, sys
rec = json.loads(open(sys.argv[1], encoding="utf-8").read().splitlines()[-1])
m = sys.argv[2]
a = rec["args"]
assert "-m" in a and a[a.index("-m") + 1] == m + "#max", a
c = json.loads(rec["config"])
assert c["model"] == m and c["small_model"] == m and c["agent"]["compaction"]["model"] == m and c["agent"]["title"]["model"] == m, c
assert c["enabled_providers"] == ["opencode"], c
PYCFG2
d=$?
[ "$a" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "opencode 配置锁死选定模型（model/small_model/压缩/起标题/provider 只放行一个）；FAC_OPENCODE_MODEL 和 opencode-ember 小脚本照它换模型（配=$a 包装=$b 文=$c 模型=${d}）" $?

# 3b. 包装引擎按 FAC_ENGINE 分账：FAC_ENGINE=opencode-ember 写自己的 free-streak/opencode-ember（3 列计数带本轮 until）与 opencode-ember.ok，
#     不污染 opencode / opencode.ok；非法 FAC_ENGINE（../evil）退回 opencode，不写到 free-streak 外面。
#     （负向核对：写死 opencode 时 wrapper 的 streak/ok 落到 opencode，红；不校验 .. 时写到 free-streak 外面，红）
WCFG="$T/wrapcfg"; WCFG2="$T/wrapcfg2"
rm -rf "$WCFG" "$WCFG2"; mkdir -p "$T/wrapout1" "$T/wrapout2" "$T/wrapout3"
FAC_HOME="$WCFG" FAC_ENGINE=opencode-ember FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$EN/opencode-ember" "$T/owt" "$T/obrief.md" "$T/wrapout1" 12 >/dev/null 2>&1; w1=$?
FAC_HOME="$WCFG" FAC_ENGINE=opencode-ember FAKE_OC_MODE=normal "$EN/opencode-ember" "$T/owt" "$T/obrief.md" "$T/wrapout2" 20 >/dev/null 2>&1; w2=$?
FAC_HOME="$WCFG2" FAC_ENGINE=../evil FAC_OPENCODE_FREE_GRACE=1 FAKE_OC_MODE=free_wait "$EN/opencode-ember" "$T/owt" "$T/obrief.md" "$T/wrapout3" 12 >/dev/null 2>&1; w3=$?
python3 - "$H" "$WCFG" "$T/wrapout1" "$WCFG2" <<'PYWRAP' >/dev/null 2>&1
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
home, out1, home2 = sys.argv[2:5]
def parts(p): return open(p, encoding="utf-8").read().split()
s = parts(os.path.join(home, "free-streak", "opencode-ember"))
until = open(os.path.join(out1, "cooldown"), encoding="utf-8").read().split()[0]
assert len(s) == 3 and s[1] == "1" and s[2] == until, s
assert os.path.isfile(os.path.join(home, "free-streak", "opencode-ember.ok"))
assert not os.path.exists(os.path.join(home, "free-streak", "opencode"))
assert not os.path.exists(os.path.join(home, "free-streak", "opencode.ok"))
os.environ["FAC_HOME"] = home; os.environ["FAC_COST_OPENCODE_EMBER"] = "免费"
assert quota._free_day_count("opencode-ember", time.time()) == 1
s2 = parts(os.path.join(home2, "free-streak", "opencode"))
assert len(s2) == 3 and s2[1] == "1", s2
assert not os.path.exists(os.path.join(home2, "free-streak", "evil"))
assert not os.path.exists(os.path.join(home2, "evil"))
PYWRAP
w4=$?
[ "$w1$w2$w3" = "75075" ] && [ "$w4" = 0 ]; ok "opencode 包装引擎按 FAC_ENGINE 分账：opencode-ember 写独立 free-streak/opencode-ember（带 until）与 opencode-ember.ok，不污染 opencode；非法 FAC_ENGINE 退回 opencode（码=${w1}${w2}${w3} 判=${w4}）" $?

# 4. 短限流 429：等一会儿用 -s <sessionID> 接着跑；撞过限流留下 ratelimit.txt；还不行写 cooldown 和 quota-exhausted.txt，非 0 退出
#    （负向核对：483 不重试、不带 -s、不写 ratelimit.txt、不写 cooldown/quota-exhausted、有恢复时刻不用而写一小时，下面各条红）
rm -f "$T/retry.state"
: > "$T/oclog"
FAKE_OC_MODE=retry_once FAKE_OC_STATE="$T/retry.state" FAC_OPENCODE_RETRY_BASE=0.05 "$OC" "$T/owt" "$T/obrief.md" "$T/ocout5" 20 >/dev/null 2>&1; a=$?
[ "$a" = 0 ] && [ "$(cat "$T/ocout5/stdout.txt")" = "接上了" ] && [ -f "$T/ocout5/ratelimit.txt" ]; b=$?
python3 - "$T/oclog" <<'PYRL' >/dev/null 2>&1
import json, sys
rows = [json.loads(x) for x in open(sys.argv[1], encoding="utf-8").read().splitlines() if x.strip()]
assert len(rows) == 2, len(rows)
a = rows[1]["args"]
assert "-s" in a and a[a.index("-s") + 1] == "ses-1", a
PYRL
c=$?
[ "$b" = 0 ] && [ "$c" = 0 ]; ok "opencode 429 后等一会儿用 -s 接着跑、写 ratelimit.txt（rc=$a 接=${c}）" $?

: > "$T/oclog"; now0="$(date +%s)"
FAKE_OC_MODE=always429 FAC_OPENCODE_RETRY_BASE=0.01 "$OC" "$T/owt" "$T/obrief.md" "$T/ocout6" 20 >/dev/null 2>&1; a=$?
[ "$a" != 0 ] && [ -f "$T/ocout6/quota-exhausted.txt" ] && [ -f "$T/ocout6/ratelimit.txt" ]; b=$?
python3 - "$T/ocout6/cooldown" "$T/oclog" "$now0" <<'PYCD' >/dev/null 2>&1
import json, sys
line = open(sys.argv[1], encoding="utf-8").read().split()
t = int(line[0]); now = int(sys.argv[3])
assert now + 100 <= t <= now + 180, (now, t)
rows = [json.loads(x) for x in open(sys.argv[2], encoding="utf-8").read().splitlines() if x.strip()]
assert len(rows) == 5, len(rows)
PYCD
c=$?
: > "$T/oclog"; now1="$(date +%s)"
FAKE_OC_MODE=always429_default FAC_OPENCODE_RETRY_BASE=0.01 "$OC" "$T/owt" "$T/obrief.md" "$T/ocout7" 20 >/dev/null 2>&1; d=$?
python3 - "$T/ocout7/cooldown" "$now1" <<'PYCD2' >/dev/null 2>&1
import sys
t = int(open(sys.argv[1], encoding="utf-8").read().split()[0]); now = int(sys.argv[2])
assert now + 3500 <= t <= now + 3700, (now, t)
PYCD2
e=$?
[ ! -e "$T/ocout6/engine-fault.txt" ]; qn=$?
[ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" != 0 ] && [ "$e" = 0 ] && [ "$qn" = 0 ]; ok "opencode 一直 429：最多接 4 次后写 cooldown（有恢复时刻用它、没有记一小时）和 quota-exhausted.txt，非 0 退出；额度不算工人故障（限=$a 文=$b 恢复=$c 默认=$d${e} 不写=${qn}）" $?

# 5. 回复完不退：看到最后一条 step_finish reason=stop 后再等 FAC_OPENCODE_EXIT_GRACE（缺省 60）秒还不退，收掉整组进程，按做成算
#    （负向核对：看到 stop 不等、把没收掉当失败、或把假进程留成孤儿，下面红）
rm -f "$T/hang.pid"; t0="$(python3 -c 'import time; print(time.time())')"
FAKE_OC_MODE=hang FAKE_OC_PID="$T/hang.pid" FAC_OPENCODE_EXIT_GRACE=0.3 "$OC" "$T/owt" "$T/obrief.md" "$T/probeout/hang" 15 >/dev/null 2>&1; a=$?
t1="$(python3 -c 'import time; print(time.time())')"
[ "$a" = 0 ] && [ "$(cat "$T/probeout/hang/stdout.txt")" = "回复完不退" ] && grep -q '进程还没退' "$T/probeout/hang/stderr.txt"; b=$?
python3 - "$t0" "$t1" "$T/hang.pid" <<'PYHG' >/dev/null 2>&1
import os, sys, time
el = float(sys.argv[2]) - float(sys.argv[1])
assert 0.2 <= el <= 6, el
pid = int(open(sys.argv[3], encoding="utf-8").read().strip())
try:
    os.kill(pid, 0)
    alive = True
except OSError:
    alive = False
# 自己的子孙已被收掉；linux 上若还没被回收会短暂是僵尸，已 wait 过就不会
assert not alive, pid
PYHG
c=$?
[ "$b" = 0 ] && [ "$c" = 0 ]; ok "opencode 回复完不退：等一会儿收掉整组进程，按做成算，不留孤儿（rc=$a 文=$b 清=${c}）" $?

# 6. --probe：在工人同一个 PATH（fac-path.sh，FAC_TOOLS_DIR 下的 */bin 在里面）里跑一条命令，原样回输出和退出码，超时 124；不调模型
mkdir -p "$T/tools/demo/bin" "$T/probeout"
printf '#!/bin/sh\necho 工具在\n' > "$T/tools/demo/bin/mytool"; chmod +x "$T/tools/demo/bin/mytool"
: > "$T/oclog"
pout="$(FAC_TOOLS_DIR="$T/tools" "$OC" --probe 'command -v mytool && echo 探测过; exit 3' 2>"$T/probe.err")"; a=$?
[ "$a" = 3 ] && has "$pout" '探测过' && has "$pout" "$T/tools/demo/bin/mytool" && [ ! -s "$T/oclog" ]; b=$?
tp0="$(python3 -c 'import time; print(time.time())')"
FAC_TOOLS_DIR="$T/tools" FAC_PROBE_TIMEOUT=0.2 "$OC" --probe 'sleep 5' >/dev/null 2>&1; c=$?
tp1="$(python3 -c 'import time; print(time.time())')"
python3 - "$tp0" "$tp1" <<'PYPT' >/dev/null 2>&1
import sys
assert float(sys.argv[2]) - float(sys.argv[1]) <= 4
PYPT
d=$?
[ "$b" = 0 ] && [ "$c" = 124 ] && [ "$d" = 0 ]; ok "opencode --probe：走 fac-path.sh 的 PATH，原样回输出和退出码，超时 124，不调模型（码=$a$c 超=${d}）" $?

# 7. 同一家：启动脚本开头写“# 同一家：某人”，scripts/fac 的 fam() 和 places.py 的 family() 认同一条规矩；
#    验收、审查、选人避开跟着生效；没写那行照旧（<家>-<档>）；链子和转圈不死循环；命令和登录按自己的查（不拿 pi 的去远程找）
#    （负向核对：只认一边、写了标记仍按名字算成两家、链子/自指卡死、cli_of/auth_key 跟着家走成 pi，下面红）
mkeng() { printf '#!/bin/sh\n# 用的命令：%s\n%s\n' "$2" "${3:-}" > "$EN/$1"; chmod +x "$EN/$1"; }
mkeng pi pi
mkeng ocpi opencode '# 同一家：pi'
printf '#!/bin/sh\n# 同一家：pi\n' > "$EN/ocbare"; chmod +x "$EN/ocbare"   # 没写“用的命令”
mkeng chain1 pi '# 同一家：chain2'
mkeng chain2 pi '# 同一家：pi'
mkeng cyc1 pi '# 同一家：cyc2'
mkeng cyc2 pi '# 同一家：cyc1'
mkeng self self '# 同一家：self'
python3 - "$H" <<'PYFAM' >/dev/null 2>&1
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import places
assert places.family("pi") == "pi" and places.family("ocpi") == "pi"
assert places.cli_of("ocpi") == "opencode", places.cli_of("ocpi")
assert places.auth_key("ocpi") == "ocpi"
assert places.cli_of("ocbare") == "ocbare", places.cli_of("ocbare")
assert places.family("ocbare") == "pi"
assert places.family("chain1") == "pi" and places.family("chain2") == "pi"
assert places.family("cyc1") == places.family("cyc2") == "cyc1"
assert places.family("self") == "self"
assert places.family("opencode-ember") == "ember"
assert places.family("engb-fast") == "engb" and places.family("no-such") == "no-such"
assert places.cli_of("engb-fast") == "engb" and places.auth_key("engb-fast") == "engb"
own = places.own_workers()
assert own.get("ocpi") == "opencode", own
PYFAM
a=$?
q=0
[ "$(FAC_ENGINES='pi ocpi enga' "$H/scripts/compat/timeout" 5 bash "$F" next 审查 --not pi | cut -d' ' -f1)" = enga ] || q=$((q+1))
[ "$(FAC_ENGINES='pi ocpi enga' FAC_AVOID=pi "$H/scripts/compat/timeout" 5 bash "$F" next 作者 | cut -d' ' -f1)" = enga ] || q=$((q+1))
[ "$(FAC_ENGINES='chain1 enga' "$H/scripts/compat/timeout" 5 bash "$F" next 审查 --not pi | cut -d' ' -f1)" = enga ] || q=$((q+1))
[ "$(FAC_ENGINES='cyc1 cyc2 enga' "$H/scripts/compat/timeout" 5 bash "$F" next 审查 --not cyc2 | cut -d' ' -f1)" = enga ] || q=$((q+1))
[ "$(FAC_ENGINES='self enga' "$H/scripts/compat/timeout" 5 bash "$F" next 审查 --not self | cut -d' ' -f1)" = enga ] || q=$((q+1))
[ "$(FAC_ENGINES='engb-fast enga' "$H/scripts/compat/timeout" 5 bash "$F" next 审查 --not engb | cut -d' ' -f1)" = enga ] || q=$((q+1))
pr="$(FAC_ENGINES='pi ocpi enga' python3 - "$H" "$PWD" <<'PYPK'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump
pump.find_author_engine = lambda *a: "pi"
print(pump.choose_engine(sys.argv[2], "xv", {"role": "验收", "engine": "ocpi"}, {}))
PYPK
)"; c=$?
[ "$a" = 0 ] && [ "$q" = 0 ] && [ "$c" = 0 ] && [ "$pr" = enga ]; ok "同一家规则：fam/family 认同一行，验收审查选人避开都跳开；没写照旧；链子/自指/转圈不卡；命令和登录按自己查（py=$a fac=$q 泵=$c 选=${pr}）" $?
rm -f "$EN/pi" "$EN/ocpi" "$EN/ocbare" "$EN/chain1" "$EN/chain2" "$EN/cyc1" "$EN/cyc2" "$EN/self"

# 8. 上游忙的常见说法（model is busy / server is busy / engine is busy / capacity exceeded，含连字符、下划线、空格变体）判上游故障自动换家
#    （负向核对：去掉 busy 规则，各条 kind 变成空，红）
mb="$(python3 - "$H" "$T" <<'PYMB'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import enginefault
base = sys.argv[2]
msgs = ["model is busy, try later", "server_busy", "engine-is-busy", "capacity_exceeded for model", "model_is_busy"]
ok = True
for i, msg in enumerate(msgs):
    d = os.path.join(base, "mbf%d" % i); os.makedirs(d, exist_ok=True)
    open(os.path.join(d, "stderr.txt"), "w", encoding="utf-8").write(msg + "\n")
    got = enginefault.infer_fault(d, rc=1)
    if not got or got.get("kind") != enginefault.UPSTREAM:
        ok = False
        print("bad", msg, got)
d = os.path.join(base, "mbplain"); os.makedirs(d, exist_ok=True)
open(os.path.join(d, "stderr.txt"), "w", encoding="utf-8").write("plain boom happened\n")
if enginefault.infer_fault(d, rc=1) is not None:
    ok = False
    print("bad plain")
print("busyok", ok)
PYMB
)"; a=$?
has "$mb" 'busyok True'; b=$?
[ "$a$b" = 00 ]; ok "上游忙 model/server/engine is busy、capacity exceeded（连字符/下划线/空格变体）判上游故障自动换家 $a$b (${mb})" $?

# 9. 冷却恢复时刻跨天展示（block-reason / status）：和 fault_cooling_text、quota._cooling_text 共用同一个格式化函数：
#    恢复时刻跨过当天本地日期显示 MM-DD HH:MM 并保留原因，当天（+30 分）保持 HH:MM；CLI 与函数输出一致
#    （负向核对：block_reason/status_rows 仍各自 time.strftime("%H:%M")，跨天那条不带月日、同日相等但跨天断言红）
DF19="$T/engcool"; mkdir -p "$DF19/engine-faults"
cool19="$(FAC_HOME="$DF19" python3 - "$H" "$DF19" <<'PYCOOL19'
import datetime, json, os, re, subprocess, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import enginefault, quota
hf = os.environ["FAC_HOME"]; sp = os.path.join(hf, "engine-faults", "engx.json")
d = datetime.datetime.now().replace(hour=12, minute=0, second=0, microsecond=0)
now = d.timestamp(); same = (d + datetime.timedelta(minutes=30)).timestamp(); cross = (d + datetime.timedelta(days=2)).timestamp()
same_txt = time.strftime("%H:%M", time.localtime(same)); cross_txt = time.strftime("%m-%d %H:%M", time.localtime(cross))
def put(until):
    open(sp, "w", encoding="utf-8").write(json.dumps({"until": until, "kind": "上游故障", "reason": "自检原因", "strikes": 1}, ensure_ascii=False))
put(same)
br_same = enginefault.block_reason("engx", at=now)
st_same = enginefault.status_rows(at=now)
put(cross)
br_cross = enginefault.block_reason("engx", at=now)
st_cross = enginefault.status_rows(at=now)
print("brsame", br_same == "engx 上游故障，到 %s 再试" % same_txt)
print("brcross", br_cross == "engx 上游故障，到 %s 再试" % cross_txt)
print("stsame", st_same == ["歇着：engx，上游故障（自检原因），到 %s" % same_txt])
print("stcross", st_cross == ["歇着：engx，上游故障（自检原因），到 %s" % cross_txt])
print("neg", "-" in cross_txt and "-" not in same_txt and re.search(r"\d\d-\d\d \d\d:\d\d", br_cross) is not None and re.search(r"到 \d\d:\d\d 再试$", br_same) is not None)
# CLI 同一函数：真实当前时间下把恢复时刻放到 +2 天，block-reason / status 都显示月日
put(time.time() + 2 * 86400)
env = dict(os.environ)
cli_br = subprocess.check_output([sys.executable, os.path.join(sys.argv[1], "scripts", "enginefault.py"), "block-reason", "engx"], env=env, text=True).strip()
cli_st = subprocess.check_output([sys.executable, os.path.join(sys.argv[1], "scripts", "enginefault.py"), "status"], env=env, text=True).strip()
print("cli", re.search(r"^engx 上游故障，到 \d\d-\d\d \d\d:\d\d 再试$", cli_br) is not None and re.search(r"^歇着：engx，上游故障（自检原因），到 \d\d-\d\d \d\d:\d\d$", cli_st) is not None)
PYCOOL19
)"; a=$?
has "$cool19" 'brsame True' && has "$cool19" 'brcross True' && has "$cool19" 'stsame True' && has "$cool19" 'stcross True' && has "$cool19" 'neg True' && has "$cool19" 'cli True'; b=$?
[ "$a$b" = 00 ]; ok "冷却跨天日期展示（block-reason/status）：跨天 MM-DD HH:MM、当天 +30 分 HH:MM 且保留原因，CLI 与函数同口径 $a$b (${cool19//$'\n'/; })" $?

# 10. 剩余跨天冷却格式：dispatch 保留占用的“下次再试”、pump 的“工人冷却…先歇到”与“额度…到 X 再试”
#     都走 enginefault.cooling_clock：当天 HH:MM、跨本地日期 MM-DD HH:MM；保留原因
#     （负向核对：任一处仍写死 time.strftime("%H:%M")，跨天那条不带月日，红）
DF20="$T/coolfmt"; mkdir -p "$DF20/leases" "$DF20/engine-faults"
cool20="$(FAC_HOME="$DF20" FAC_ENGINES='engp' python3 - "$H" "$DF20" <<'PYCOOL20'
import contextlib, datetime, io, json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import dispatch, enginefault, placing, pump
hf = os.environ["FAC_HOME"]; base = sys.argv[2]
d = datetime.datetime.now().replace(hour=12, minute=0, second=0, microsecond=0)
now = d.timestamp(); same = (d + datetime.timedelta(minutes=30)).timestamp(); cross = (d + datetime.timedelta(days=2, hours=1)).timestamp()
same_txt = time.strftime("%H:%M", time.localtime(same)); cross_txt = time.strftime("%m-%d %H:%M", time.localtime(cross))
ld = os.path.join(hf, "leases"); os.makedirs(ld, exist_ok=True)
def lease(name, job, nxt):
    row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": 0, "proc_start": "", "ts": now - 10, "remote_pid": "",
           "job": job, "engine": "engp", "role": "作者", "project": "p", "place": "本机", "place_type": "local",
           "conn": "", "group": "", "held": "自检保留", "held_ts": now - 10, "recov_next": nxt}
    open(os.path.join(ld, name), "w", encoding="utf-8").write(json.dumps(row) + "\n")
lease("p__p__hs-engp", "hs", same); lease("p__p__hc-engp", "hc", cross)
lines = dispatch.held_status_lines(now)
print("held", any("下次再试：%s（" % same_txt in x for x in lines) and any("下次再试：%s（" % cross_txt in x for x in lines))
# pump：工人冷却那行
pump.requeue_job = lambda *a, **k: True
enginefault.record_failure = lambda *a, **k: {"cooled": True, "until": cross}
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    pump.handle_engine_fault(base, {}, "hj", {"engine": "engp"}, {}, {"kind": "上游故障", "detail": "自检"}, True)
print("fault", ("这家先歇到 %s（上游故障）" % cross_txt) in buf.getvalue())
# pump：额度等到点再试那行（dispatch_one 的 quota_hold 分支）
brief = os.path.join(base, "_tmp", "factory", "hq", "brief.md"); os.makedirs(os.path.dirname(brief), exist_ok=True)
text = "角色：调研\n引擎：engp 用户点名\n资源：cpu=0.1 mem=0.1\n\n# 查\n"
open(brief, "w", encoding="utf-8").write(text)
spec = {"name": "hq", "role": "调研", "brief": brief, "text": text, "engine": "engp",
        "engine_reason": "用户点名", "mtime": time.time(), "prio": 5, "errors": []}
st = {"quota_hold": {"hq": {"until": cross, "engine": "engp", "hash": pump.brief_hash(text)}}}
pump.choose_engine = lambda *a, **k: "engp"
pump.avoided_engine = lambda *a, **k: False
try:
    pump.startmod.gate_job = lambda *a, **k: (True, "", "")
except Exception:
    pass
try:
    pump.flow.enabled = lambda *a, **k: False
except Exception:
    pass
try:
    code, why = pump.dispatch_one(base, st, spec, {}, set(), set(), set(), True, None, 0)
    print("quota", code == "waiting" and ("到 %s 再试" % cross_txt) in why)
except Exception as e:
    print("quota", False, type(e).__name__, str(e)[:120])
PYCOOL20
)"; a=$?
has "$cool20" 'held True' && has "$cool20" 'fault True' && has "$cool20" 'quota True'; b=$?
[ "$a$b" = 00 ] || echo "--10 ${cool20//$'\n'/; }--"
ok "剩余跨天冷却格式：dispatch 下次再试、pump 工人冷却与额度到点再试，当天 HH:MM、跨天 MM-DD HH:MM 且保留原因 $a$b (${cool20//$'\n'/; })" $?
