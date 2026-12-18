echo "== 调度室（常驻循环这一半：份额、登记、暂停标记、出错隔离、systemd、update --drain；全用替身 --step 和假 systemctl，不碰真服务）"
# 这一节单独一片。夹具是公共的 sc_fixture：HOME 是假的、PATH 最前有替身 systemctl（一律 exit 0）、curl/ssh 进去就失败。
# 调度室叫的“走一步”由替身 step.py 当：不占真资源，登记在 $T/reg.json，容量钉死 CAP 核；每次被叫往 $T/steplog 记一行。
CF="$HOME/.config/factory"; DD="$CF/dispatch"; DPY="$H/scripts/dispatch.py"
mkdir -p "$T/bin2" "$T/proj"; export PATH="$T/bin2:$PATH"; export USER=tselfcheck
cat > "$T/step.py" <<'E'
#!/usr/bin/env python3
# 替身“走一步”（fac pump --step 的代替）：接口照两半写死的来——最后一行 JSON，退出 0/非 0。
# 特殊件：neverfit* 要 99 核永远放不下；big<N>* 要 N 核；badstep* 这一步出错退出 3；hangstep* 这一步睡死（调度室超时杀掉）。
import fcntl, json, os, re, shutil, sys, time
regp = os.environ["STEPREG"]; logp = os.environ["STEPLOG"]; cap = float(os.environ["CAP"])
def load():
    try:
        with open(regp) as f: return json.load(f)
    except Exception: return {"jobs": {}}
def save(r):
    with open(regp, "w") as f: json.dump(r, f)
root = os.getcwd(); proj = os.path.basename(root)
args = sys.argv[1:]; maxn = int(args[args.index("--max") + 1])
qd = os.path.join(root, ".factory", "queue")
entries = []
try:
    for n in sorted(os.listdir(qd)):
        b = os.path.join(qd, n, "brief.md")
        if os.path.isfile(b): entries.append((n, os.path.getmtime(b)))
except OSError: pass
names = [n for n, _ in entries]
if any(n.startswith("hangstep") for n in names): time.sleep(300)
if any(n.startswith("badstep") for n in names):
    print("任务书写错：缺角色", file=sys.stderr); sys.exit(3)
lk = open(regp + ".lock", "w"); fcntl.flock(lk, fcntl.LOCK_EX)   # 和 mark_done 共一把锁，不然读改写互相盖
try:
    with open(regp + ".gen") as f: gen = f.read().strip()
except OSError: gen = ""
if gen != os.environ.get("STEPGEN", ""): sys.exit(0)   # 上一段测试的调度室被杀时正走着的那一步：别把旧活写进这一段的账，占掉工位
reg = load(); now = time.time()
fin = [n for n, j in reg["jobs"].items() if j.get("done_after") and now >= j["done_after"]]
for n in fin: del reg["jobs"][n]
mine = {n: j for n, j in reg["jobs"].items() if j["proj"] == proj}
stp = os.path.join(root, ".factory", "pump"); os.makedirs(stp, exist_ok=True)
used = sum(j["cpu"] for j in reg["jobs"].values())   # 容量是全机的；cpu 报这个项目自己的
cpu = sum(j["cpu"] for j in mine.values())
launched = []; waiting = []
entries.sort(key=lambda x: x[1])
for n, mt in entries:
    if len(launched) >= maxn:
        waiting.append({"job": n, "why": "一步一件", "since": mt}); continue
    mb = re.match(r"big(\d+)", n)
    need = float(mb.group(1)) if mb else (99.0 if n.startswith("neverfit") else 1.0)
    if used + need > cap:
        waiting.append({"job": n, "why": "没工位", "since": mt}); continue
    reg["jobs"][n] = {"proj": proj, "cpu": need, "done_after": None}
    used += need; cpu += need
    shutil.rmtree(os.path.join(qd, n))
    launched.append(n)
save(reg)
with open(os.path.join(stp, "state.json"), "w") as f:   # 和真泵一样，刚派的也当场落盘：不然派完就被杀，重起的调度室不知道还有活在跑
    json.dump({"inflight": {n: {"pid": 1} for n, j in reg["jobs"].items() if j["proj"] == proj}}, f)
with open(logp, "a") as f:
    f.write("%s max=%d launched=%d finalized=%d cpu=%g\n" % (proj, maxn, len(launched), len(fin), cpu))
print(json.dumps({"launched": launched, "waiting": waiting, "inflight": len(mine), "cpu": cpu,
                  "suspended": [], "events": 0, "stop": ""}))
E
chmod +x "$T/step.py"
qj() { mkdir -p "$1/.factory/queue/$2"; printf '# 任务\n' > "$1/.factory/queue/$2/brief.md"; }
GEN=0
reset_disp() { stop_disp; GEN=$((GEN+1)); export STEPGEN=$GEN
  python3 -c 'import fcntl,sys; p=sys.argv[1]; lk=open(p+".lock","w"); fcntl.flock(lk, fcntl.LOCK_EX); open(p+".gen","w").write(sys.argv[2])' "$T/reg.json" "$GEN"
  rm -f "$DD/projects" "$DD/pause" "$CF/shares" "$T/reg.json" "$T/steplog" "$T/disp.out"; rm -rf "$T/proj"; mkdir -p "$T/proj"; }
run_disp() {   # 前台起调度室（后台跑着），轮间隔调小、签名变化立刻进下一轮
  rm -f "$T/disp.out"   # 同 run_vdisp：别让后面的等待读到上一次的输出
  FAC_DISPATCH_STEP="$T/step.py" STEPREG="$T/reg.json" STEPLOG="$T/steplog" CAP="${CAP:-2}" \
  FAC_DISPATCH_ROUND_S=0.8 FAC_DISPATCH_POLL=0.2 FAC_DISPATCH_VERBOSE=1 \
  FAC_DISPATCH_STARVE_S="${STARVE:-1800}" FAC_DISPATCH_STEP_TMO="${STMO:-120}" \
  python3 "$DPY" run > "$T/disp.out" 2>&1 & DPID=$!
}
stop_disp() { [ -n "${DPID:-}" ] && kill "$DPID" 2>/dev/null; wait "$DPID" 2>/dev/null; DPID=""; return 0; }
waitfor() { local i; for i in $(seq 1 "${2:-150}"); do eval "$1" && return 0; sleep 0.1; done; return 1; }   # 默认最多 15 秒
launched_n() { [ -f "$T/steplog" ] || { echo 0; return; }; awk -v p="$1" '$1==p && $3=="launched=1" {c++} END{print c+0}' "$T/steplog"; }
mark_done() { python3 -c 'import fcntl,json,sys,time; p=sys.argv[1]; lk=open(p+".lock","w"); fcntl.flock(lk, fcntl.LOCK_EX); r=json.load(open(p)); r["jobs"][sys.argv[2]]["done_after"]=time.time()-1; json.dump(r, open(p,"w"))' "$T/reg.json" "$1"; }
write_pause() {   # $1=pid；写一行“pid 启动时间 原因”的暂停标记
  local ps0; ps0="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import placing; print(placing.process_start(int(sys.argv[2])))' "$H/scripts" "$1")"
  printf '%s %s %s\n' "$1" "$ps0" 测试中 > "$DD/pause"
}
DPID=""

# --- 登记：join/leave/share、同名目录拒绝第二个
# 负向：cmd_join 不写 projects、同名检查删掉、leave 不划掉，这几条红
pa="$T/proj/pa"; pb="$T/proj/pb"; mkdir -p "$pa" "$pb" "$T/other/pa"
python3 "$DPY" --root "$pa" join >/dev/null 2>&1; r1=$?
grep -q "$pa" "$DD/projects" 2>/dev/null; r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "登记：join 把项目根的真实路径写进 dispatch/projects" $?
o="$(python3 "$DPY" --root "$T/other/pa" join 2>&1)"; r1=$?
[ "$r1" != 0 ] && has "$o" "目录同名" && ! grep -q "other/pa" "$DD/projects"; ok "登记：两个项目目录同名，拒绝第二个并说清为什么" $?
python3 "$DPY" --root "$pa" join >/dev/null 2>&1; r1=$?; [ "$r1" = 0 ] && [ "$(grep -c "$pa" "$DD/projects" | tr -d ' ')" = 1 ]; ok "登记：重复 join 不重复登记" $?

# 登记时先过一遍“项目配置”一致检查（和派作者的那道闸同一个判断）：一致时什么都不多说；主检出停在别的分支，join 照样成功（退 0、进了 projects），
# 当场说清对不上在哪、队列任务书该加哪一行
# （负向核对：拿掉 join_say，pj 在 side 上那次 o 里没有“主检出的 .factory”，b 红；一致时也多说，a 的后半红）
pj="$T/proj/pj"; git init -q --bare "$T/pj.git"; git clone -q "$T/pj.git" "$pj" 2>/dev/null; mkdir -p "$pj/.factory"; printf 'FAC_CHECK=true\n' > "$pj/.factory/config"   # 没有 .factory 的项目不受这道闸管，所以放一个进去
git -C "$pj" add -A; git -C "$pj" commit -qm init; git -C "$pj" push -q origin HEAD:main; git -C "$pj" fetch -q origin
o="$(python3 "$DPY" --root "$pj" join 2>&1)"; r1=$?
[ "$r1" = 0 ] && grep -q "$pj" "$DD/projects" && has "$o" "已登记" && ! has "$o" "主检出的 .factory"; a=$?
git -C "$pj" checkout -q -b side; echo '# side' >> "$pj/.factory/config"; git -C "$pj" add .factory/config; git -C "$pj" commit -qm side配置不同
o="$(python3 "$DPY" --root "$pj" join 2>&1)"; r2=$?
[ "$r2" = 0 ] && has "$o" "已在册" && has "$o" "主检出现在 side，不是 main：切回 main" && has "$o" '绕过：项目配置 <理由>' && has "$o" "队列里排着也派不出去"; b=$?
git -C "$pj" checkout -q main
o="$(python3 "$DPY" --root "$pj" join 2>&1)"; r3=$?
[ "$r3" = 0 ] && ! has "$o" "主检出的 .factory"; c=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "登记：join 先过项目配置一致检查——不一致当场说清对不上在哪、该加哪一行，join 照样成功；一致时不啰嗦 $a$b$c" $?
python3 "$DPY" --root "$pj" leave >/dev/null 2>&1
python3 "$DPY" share pb 2 >/dev/null 2>&1; r1=$?
[ "$r1" = 0 ] && grep -q '^pb 2$' "$CF/shares"; ok "份额：share 把权重写进 ~/.config/factory/shares" $?
python3 "$DPY" share pb 0 >/dev/null 2>&1; r1=$?; [ "$r1" != 0 ]; ok "份额：权重 0 拒绝（权重要大于 0）" $?
python3 "$DPY" --root "$pa" leave >/dev/null 2>&1; r1=$?
[ "$r1" = 0 ] && ! grep -q "$pa" "$DD/projects" 2>/dev/null; ok "登记：leave 退出登记" $?

# --- 平分：两个项目各 3 件、只有 2 个工位，头两件一边一件
# 负向：派完不重算份额（info 不拿 --step 回的 cpu 盖掉）→ 头两件都进同一个项目，红
reset_disp
qj "$pa" a1; qj "$pa" a2; qj "$pa" a3; qj "$pb" b1; qj "$pb" b2; qj "$pb" b3
python3 "$DPY" --root "$pa" join >/dev/null; python3 "$DPY" --root "$pb" join >/dev/null
CAP=2 run_disp
waitfor '[ "$(launched_n pa)" -ge 1 ] && [ "$(launched_n pb)" -ge 1 ]'; r1=$?
ok "份额：各排 3 件只有 2 个工位，头两件一边一件" "$r1"
head -2 "$T/steplog" | awk '$3=="launched=1" {print $1}' > "$T/first2"
[ "$(head -1 "$T/first2")" = pa ] && [ "$(tail -1 "$T/first2")" = pb ]; ok "份额：平手按项目名排（顺序稳定），先 pa 后 pb" $?
sleep 1   # 再过一轮确认没人多派（工位满了）
[ "$(launched_n pa)" = 1 ] && [ "$(launched_n pb)" = 1 ]; ok "份额：工位满了以后不再派，留队等" $?

# --- 权重 2:1、3 个工位：两件一件
# 验收 rooma 抓到的：pb 的活刚做完、这一轮开头还按在用算，和 pa 打平，按项目名排 pa 连占两个位子（负向核对：平手不看谁最久没派、也不重读占用账，红）
o="$(python3 - "$H/scripts" "$T/proj" <<'E' 2>&1
import os, sys
sys.path.insert(0, sys.argv[1]); import dispatch
pa, pb = (os.path.join(sys.argv[2], x) for x in ("pa", "pb"))
for p in (pa, pb): os.makedirs(p, exist_ok=True)
dispatch.project_busy = lambda r: True
def run(fresh):   # fresh：pb 的占用在 pa 派完以后就没了；不 fresh：一直挂着，只剩平手先后能救
    seq = []; left = {"pa": 2, "pb": 2}; free = [2]
    dispatch.cpu_from_leases = lambda n: 0.0 if n == "pa" or (fresh and seq) else 1.0
    def step(root, maxn):
        n = os.path.basename(root); got = []
        if free[0] and left[n]: free[0] -= 1; left[n] -= 1; got = ["x"]; seq.append(n)
        return {"launched": got, "waiting": [], "cpu": float(seq.count(n)), "stop": ""}
    dispatch.run_step = step
    dispatch.one_round([pa, pb], {}, {}, "", False); return "".join(seq)
print(run(True), run(False))
E
)"; [ "$o" = "papb papb" ]; ok "份额：另一边的活刚做完，空出两个位子一边一个，不让名字靠前的连占（${o}）" $?
# 负向：order_key 不除以权重 → 平分收场（各 1 件后 pb 排不到第二件），红
reset_disp
mkdir -p "$pa" "$pb"; qj "$pa" a1; qj "$pa" a2; qj "$pa" a3; qj "$pb" b1; qj "$pb" b2; qj "$pb" b3
python3 "$DPY" --root "$pa" join >/dev/null; python3 "$DPY" --root "$pb" join >/dev/null
python3 "$DPY" share pb 2 >/dev/null
CAP=3 run_disp
waitfor '[ "$(launched_n pb)" -ge 2 ]'; r1=$?
ok "份额：权重 2:1、3 个工位，pb 两件 pa 一件" "$r1"
sleep 1
[ "$(launched_n pa)" = 1 ] && [ "$(launched_n pb)" = 2 ]; ok "份额：权重比就是工位比（2:1 分 3 个工位）" $?

# --- 一件活一起来就退、又回到队列：不许把一轮占住，别的项目照样轮到；每走一步都报活着
# 负向：去掉 again 那一段 → pa 走满 300 步 pb 才轮到，红；write_alive 只在一轮末尾写 → alive 不在，红
o="$(python3 - "$H/scripts" "$T/proj" <<'E' 2>&1
import os, sys
sys.path.insert(0, sys.argv[1]); import dispatch
pa, pb = (os.path.join(sys.argv[2], x) for x in ("pa", "pb"))
for p in (pa, pb): os.makedirs(p, exist_ok=True)
dispatch.project_busy = lambda r: True
dispatch.cpu_from_leases = lambda n: 0.0 if n == "pa" else 1.0
seq = []; alive = []; evs = []; left = [1]
dispatch.append_event = lambda root, reason, action, job="": evs.append(os.path.basename(root) + reason)
def step(root, maxn):
    n = os.path.basename(root); seq.append(n); alive.append(os.path.exists(dispatch.alive_path()))
    got = ["flap"] if n == "pa" else (["b"] if left[0] else [])
    if n == "pb": left[0] = 0
    return {"launched": got, "waiting": [], "cpu": 0.0 if n == "pa" else 1.0, "stop": ""}
dispatch.run_step = step
try: os.unlink(dispatch.alive_path())
except OSError: pass
dispatch.one_round([pa, pb], {}, {}, "", False); os.unlink(dispatch.alive_path())
print(len(seq), "pb" in seq, all(alive), evs)
E
)"; [ "$(printf '%s\n' "$o" | tail -1)" = "4 True True ['pa一件活反复起']" ]; r1=$?; ok "一轮：同一件活反复起就放下这个项目，别的项目照样轮到，每步都报活着" "$r1"; [ "$r1" = 0 ] || echo "$o"

# --- 等额度的活，status 说清在等什么、到几点，不让人以为卡死（负向：held 不看 quota-wait，红）
mkdir -p "$pa/_tmp/factory/quota-wait"; printf '4102444800\t1\tdevin\twj\t/x\t60\t作者\n' > "$pa/_tmp/factory/quota-wait/wj@devin"
o="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import dispatch; print("\n".join(dispatch.held(sys.argv[2])))' "$H/scripts" "$pa")"
has "$o" "等额度：wj，devin 额度用完，到 "; r1=$?
printf '4102444800\t2147483000\tdevin\twj\t/x\t60\t作者\n' > "$pa/_tmp/factory/quota-wait/wj@devin"; o="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import dispatch; print("\n".join(dispatch.held(sys.argv[2])))' "$H/scripts" "$pa")"
has "$o" "没人等了"; r1=$((r1+$?))
# 进程号被别的进程顶了（启动时间对不上）：也算没人等（负向：不比启动时间，红）
printf '4102444800\t1\tdevin\twj\t/x\t60\t作者\t别的时候起的\n' > "$pa/_tmp/factory/quota-wait/wj@devin"; o="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import dispatch; print("\n".join(dispatch.held(sys.argv[2])))' "$H/scripts" "$pa")"
has "$o" "没人等了"; r1=$((r1+$?))
# 写坏的时刻跳过、别的照列；活名里的控制字符不进终端（负向：不拦 OverflowError 或不洗，红）
printf '999999999999999999999\t1\tdevin\tbad\t/x\t60\t作者\n' > "$pa/_tmp/factory/quota-wait/a@devin"; printf '4102444800\t1\tdevin\tw\033[31mk\t/x\t60\t作者\n' > "$pa/_tmp/factory/quota-wait/wj@devin"
o="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import dispatch; print("\n".join(dispatch.held(sys.argv[2])))' "$H/scripts" "$pa")"; has "$o" "等额度：w" && ! has "$o" "$(printf '\033')"; r1=$((r1+$?)); ok "状态：等额度的活说清哪家、到几点" "$r1"
rm -rf "$pa/_tmp"

# --- 闲项目不起子进程
# 负向：project_busy 的跳过删掉（谁都叫一步）→ steplog 里出现闲项目，红
reset_disp
mkdir -p "$pa" "$pb"; qj "$pb" b1   # pa 在册但没排队也没在跑
python3 "$DPY" --root "$pa" join >/dev/null; python3 "$DPY" --root "$pb" join >/dev/null
CAP=2 run_disp
waitfor '[ "$(launched_n pb)" -ge 1 ]'; r1=$?
ok "跳过：有活的项目照常派" "$r1"
sleep 1.5
! grep -q '^pa ' "$T/steplog"; ok "跳过：没排队也没在跑的项目一步不叫（不起子进程）" $?

# --- 在跑件数采样：没有项目也每一轮看；最多一分钟一行，只留 8 天
# 负向核对：每轮都写 → 10 秒里一堆行，红；不跳过坏行/不剪 8 天前的 → 剪枝断言红
reset_disp
rm -f "$DD/running.tsv" "$DD/running.tsv.tmp"; rm -rf "$CF/leases"; mkdir -p "$CF/leases"
python3 - "$H" "$CF" "$$" <<'PY'
import json, os, sys, time
H, CF, pid = sys.argv[1], sys.argv[2], int(sys.argv[3])
sys.path.insert(0, os.path.join(H, "scripts"))
import placing
row = {"kind": "worker", "cpu": 1, "mem": 1, "pid": pid, "proc_start": placing.process_start(pid), "ts": time.time(),
       "remote_pid": "", "job": "sample-live", "engine": "enga", "role": "作者", "project": "none",
       "place": "本机", "place_type": "local", "conn": "", "group": ""}
open(os.path.join(CF, "leases", "sample-live"), "w").write(json.dumps(row, ensure_ascii=False) + "\n")
PY
CAP=1 run_disp
waitfor '[ -s "$DD/running.tsv" ]' 100; r1=$?
python3 - "$DD/running.tsv" <<'PY'
import sys, time
rows = [x.split() for x in open(sys.argv[1], encoding="utf-8") if x.strip()]
assert len(rows) == 1, rows   # 循环 0.8 秒一轮；不按规定最多一分钟一行，这里会有很多行
assert len(rows[0]) == 2 and rows[0][1] == "1", rows
assert abs(time.time() - float(rows[0][0])) < 20, rows
print("ok")
PY
r2=$?
stop_disp
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "采样：调度室每一轮看占用账，running.tsv 最多一分钟一行（负向：不采样、件数错或每轮都写就红）" $?
python3 - "$H/scripts" "$DD/running.tsv" <<'PY'
import os, sys, time
sys.path.insert(0, sys.argv[1]); import dispatch
path = sys.argv[2]
now = int(time.time())
with open(path, "w") as f:
    f.write("%d\t9\n" % (now - 8 * 86400 - 10))   # 超过 8 天，下一次写要剪掉
    f.write("坏行\n")
    f.write("%d\t1\n" % now)
dispatch.live_lease_count = lambda: 2
assert dispatch.append_running_sample(now + 30) is False   # 不到一分钟不补写
assert dispatch.append_running_sample(now + 61) is True
rows = dispatch.read_running_rows(path)
assert [(int(t), n) for t, n in rows] == [(now, 1), (now + 61, 2)], rows
print("ok")
PY
r1=$?
[ "$r1" = 0 ]; ok "采样：不到一分钟不写，超过 8 天的和坏行剪掉（负向：节流或剪枝少了就红）" $?
rm -f "$CF/leases/sample-live"

# --- running.tsv 写不进去不拖垮派活
# 负向核对：写失败往外抛 → 调度室死在第一轮，a1 派不出去，红
reset_disp
rm -f "$DD/running.tsv" "$DD/running.tsv.tmp"; mkdir "$DD/running.tsv"   # 同名的目录让 os.replace 写不进去
mkdir -p "$pa"; qj "$pa" a1
python3 "$DPY" --root "$pa" join >/dev/null
CAP=1 run_disp
waitfor '[ "$(launched_n pa)" -ge 1 ]' 300; r1=$?
kill -0 "$DPID" 2>/dev/null; r2=$?
stop_disp
rmdir "$DD/running.tsv" 2>/dev/null || rm -f "$DD/running.tsv"
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "采样：running.tsv 写失败不影响派活，调度室还在跑（负向：写失败往外抛就红）" $?

# --- 饥饿提升：一件等过阈值，它的项目提到最前
# 负向：pick_boost 删掉或不看 waiting 的 since → 永远没有“提到最前”那行，红
reset_disp
mkdir -p "$pa" "$pb"; qj "$pa" a1; qj "$pb" starve1
python3 "$DPY" --root "$pa" join >/dev/null; python3 "$DPY" --root "$pb" join >/dev/null
touch_rel -600 "$pb/.factory/queue/starve1/brief.md"   # 这件已经等了 10 分钟
STARVE=2 CAP=1 run_disp
waitfor 'grep -q "步：pb（--max 1，提到最前）" "$T/disp.out"' 300; r1=$?
ok "饥饿：一件等过阈值（自检调短），它的项目提到最前" "$r1"

# --- 临时提前单独一条：两个项目份额平手、工位全占着，空出一个工位时等过阈值的那件先上
# 负向：pick_boost 删掉 → 平手按项目名 pa 先上，pb 的 starve1 排不到，红
reset_disp
mkdir -p "$pa" "$pb"; qj "$pa" a1; qj "$pb" starve1
printf '{"jobs":{"y1":{"proj":"pa","cpu":1,"done_after":null},"x1":{"proj":"pb","cpu":1,"done_after":null}}}' > "$T/reg.json"   # 两家各占一核，工位满了
python3 "$DPY" --root "$pa" join >/dev/null; python3 "$DPY" --root "$pb" join >/dev/null
touch_rel -600 "$pb/.factory/queue/starve1/brief.md"   # 这件已经等了 10 分钟
STARVE=2 CAP=2 run_disp
waitfor 'grep -q "一轮完" "$T/disp.out"' 300; r0=$?   # 第一轮谁也没工位，waiting 都记下了
mark_done y1   # pa 的那核空出来
waitfor '[ "$(launched_n pb)" -ge 1 ]' 300; r1=$?
awk '$3=="launched=1" {print $1}' "$T/steplog" > "$T/seq2"
[ "$r0" = 0 ] && [ "$r1" = 0 ] && [ "$(head -1 "$T/seq2")" = pb ]; ok "临时提前：份额平手、空出一个工位，等过阈值的 pb 先上（不是按项目名的 pa）" $?
grep -q "提到最前" "$T/disp.out"; r1=$?
ok "临时提前：这一步明说“提到最前”" "$r1"

# --- 占满：一件大活把份额撑爆，别的项目照样轮得到
# 负向：派完不重算份额（不看 cpu）→ pa 第二件抢走最后一个工位，pb 永远轮不到，红
reset_disp
mkdir -p "$pa" "$pb"; qj "$pa" big3-1; qj "$pa" a2; qj "$pb" b1
python3 "$DPY" --root "$pa" join >/dev/null; python3 "$DPY" --root "$pb" join >/dev/null
CAP=4 run_disp
waitfor '[ "$(launched_n pb)" -ge 1 ]' 300; r1=$?
ok "占满：pa 一件 3 核的大活撑爆份额，pb 照样轮得到" "$r1"
sleep 1.5   # 再过两轮确认 pa 的第二件没抢走最后一个工位
awk '$3=="launched=1" {print $1}' "$T/steplog" > "$T/launchseq"
[ "$(head -1 "$T/launchseq")" = pa ] && [ "$(sed -n 2p "$T/launchseq")" = pb ] && [ "$(wc -l < "$T/launchseq" | tr -d ' ')" = 2 ]; r2=$?; [ "$r1$r2" = 00 ] || { echo "--占满 等到pb=$r1 顺序=$r2--"; head -20 "$T/steplog"; head -30 "$T/disp.out"; cat "$DD/projects"; }
ok "占满：大活先上、pb 第二个上，pa 的第二件抢不走最后工位" $r2

# --- 一步出错隔离：这个项目记事件、本轮跳过，别的项目照派；同一件同一原因不重复写
# 负向：一步出错中止整轮 → pgood 派不出去，红；不去重 → 事件多行，红
reset_disp
pgood="$T/proj/pgood"; pbad="$T/proj/pbad"; mkdir -p "$pgood" "$pbad"
qj "$pgood" g1; qj "$pbad" badstep-1
python3 "$DPY" --root "$pgood" join >/dev/null; python3 "$DPY" --root "$pbad" join >/dev/null
CAP=2 run_disp
waitfor '[ "$(launched_n pgood)" -ge 1 ] && [ -s "$pbad/.factory/pump/events.jsonl" ]' 300; r1=$?
ok "隔离：一个项目的一步出错记事件，别的项目照派" "$r1"
grep -q '一步出错' "$pbad/.factory/pump/events.jsonl"; r2=$?
ok "隔离：事件写着原因（这一步出错）" "$r2"
sleep 2   # 再过两三轮：同一原因不重复写
[ "$(wc -l < "$pbad/.factory/pump/events.jsonl" | tr -d ' ')" = 1 ]; ok "隔离：同一件同一原因只写一次" $?

# --- 一步超时：杀掉这一步（不杀活）、记事件、下一轮再来，别的项目照派
# 负向：不杀步（等它自己完）→ 调度室卡在这一步，pgood2 迟迟派不出去，红；不记事件，红
reset_disp
phang="$T/proj/phang"; pg2="$T/proj/pgood2"; mkdir -p "$phang" "$pg2"
qj "$phang" hangstep-1; qj "$pg2" g1
python3 "$DPY" --root "$phang" join >/dev/null; python3 "$DPY" --root "$pg2" join >/dev/null
STMO=2 CAP=2 run_disp
waitfor '[ -s "$phang/.factory/pump/events.jsonl" ] && grep -q 一步超时 "$phang/.factory/pump/events.jsonl"' 300; r1=$?
ok "超时：一步超过上限被杀掉，记事件" "$r1"
waitfor '[ "$(launched_n pgood2)" -ge 1 ]' 300; r1=$?
ok "超时：别的项目不受拖累照派" "$r1"
kill -0 "$DPID" 2>/dev/null; ok "超时：调度室自己还在跑" $?

# --- 项目目录被删：自动划掉，别的项目照派
# 负向：不划掉 → projects 里一直留着死目录，红
reset_disp
pd="$T/proj/pd"; mkdir -p "$pd" "$pa"; qj "$pa" a1
python3 "$DPY" --root "$pd" join >/dev/null; python3 "$DPY" --root "$pa" join >/dev/null
CAP=1 run_disp
rm -rf "$pd"
waitfor '! grep -q "/pd$" "$DD/projects"' 300; r1=$?
ok "划掉：项目目录没了自动退出登记" "$r1"
waitfor '[ "$(launched_n pa)" -ge 1 ]'; r1=$?
ok "划掉：别的项目照派" "$r1"

# --- 一步里目录没了（占用账标记还在那种情况）：append_event 不把目录建回来，下一轮划掉
# 负向：append_event 照旧 makedirs → pd 被建回来、永远在册划不掉，两条红
reset_disp
pd="$T/proj/pd"; mkdir -p "$pd" "$pa"; qj "$pd" x1; qj "$pa" a1
python3 "$DPY" --root "$pd" join >/dev/null; python3 "$DPY" --root "$pa" join >/dev/null
cat > "$T/rmstep.sh" <<'E'
#!/usr/bin/env bash
case "$(basename "$PWD")" in pd) rm -rf "$PWD";; esac
exit 3
E
chmod +x "$T/rmstep.sh"
FAC_DISPATCH_STEP="$T/rmstep.sh" STEPREG="$T/reg.json" STEPLOG="$T/steplog" CAP=1 \
FAC_DISPATCH_ROUND_S=0.8 FAC_DISPATCH_POLL=0.2 FAC_DISPATCH_VERBOSE=1 \
python3 "$DPY" run > "$T/disp.out" 2>&1 & DPID=$!
waitfor '! grep -q "/pd$" "$DD/projects"' 300; r1=$?
[ ! -d "$pd" ]; r2=$?
stop_disp
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "划掉：一步出错时目录已经没了，不建回来、照样划掉" $?

# --- 一步的输出只读末尾 64KB：末尾的 JSON 照认，几百 MB 不整份进内存
# 负向：整份读 → 长度不是 65536，第一条红
rt="$(python3 - "$H/scripts" <<'PY'
import os, sys, tempfile
sys.path.insert(0, sys.argv[1]); import dispatch
d = tempfile.mkdtemp(); p = os.path.join(d, "o")
with open(p, "w") as f: f.write("a" * 100000 + "\nTAILMARK")
out = dispatch.read_tail(p)
print(len(out), out.endswith("TAILMARK"))
PY
)"
[ "$rt" = "65536 True" ]; ok "输出：一步的输出只读末尾 64KB（${rt}）" $?
reset_disp
mkdir -p "$pa"; qj "$pa" a1
python3 "$DPY" --root "$pa" join >/dev/null
cat > "$T/bigout.sh" <<'E'
#!/usr/bin/env bash
python3 -c 'import sys; sys.stdout.write("x" * 2000000 + "\n")'
printf '{"launched":[],"waiting":[],"inflight":0,"cpu":0,"suspended":[],"events":0,"stop":""}\n'
E
chmod +x "$T/bigout.sh"
FAC_DISPATCH_STEP="$T/bigout.sh" STEPREG="$T/reg.json" STEPLOG="$T/steplog" CAP=1 \
FAC_DISPATCH_ROUND_S=0.8 FAC_DISPATCH_POLL=0.2 FAC_DISPATCH_VERBOSE=1 \
python3 "$DPY" run > "$T/disp.out" 2>&1 & DPID=$!
waitfor 'grep -q "一轮完" "$T/disp.out"' 300; r1=$?
grep -q "这一步出错" "$T/disp.out"; r2=$?
stop_disp
[ "$r1" = 0 ] && [ "$r2" != 0 ] && [ ! -s "$pa/.factory/pump/events.jsonl" ]; ok "输出：一步吐 2MB 照样认出末尾的 JSON，不记出错" $?

# --- 暂停标记：活着的进程写的才管用；只收结果（--max 0）不派新活；死进程的标记不算
# 负向：不看标记 → max=1 照派，红；不看进程死活 → 死进程的标记也拦，红
reset_disp
mkdir -p "$pa"; qj "$pa" a1; qj "$pa" a2
python3 "$DPY" --root "$pa" join >/dev/null
write_pause $$
CAP=2 run_disp
waitfor '[ -s "$T/steplog" ]'; r1=$?
ok "暂停：有标记时一步照叫（收结果）" "$r1"
sleep 1.5
! grep -q 'max=1' "$T/steplog" && ! grep -q 'launched=1' "$T/steplog"; ok "暂停：只收结果不派新活（--max 0）" $?
rm -f "$DD/pause"
waitfor '[ "$(launched_n pa)" -ge 1 ]' 300; r1=$?
ok "暂停：标记撤了照派" "$r1"
reset_disp
mkdir -p "$pa"; qj "$pa" a1
python3 "$DPY" --root "$pa" join >/dev/null
write_pause 999999   # 没有这个进程：标记自己过期
CAP=2 run_disp
waitfor '[ "$(launched_n pa)" -ge 1 ]' 300; r1=$?
ok "暂停：写标记的进程没了，标记不算（drain 中途被杀不留死标记）" "$r1"

# --- 杀掉调度室再起：锁释放能再起，在跑的活不重派、结果照收
# 负向：不认泵状态里的 inflight → 重启后不再叫这一步，finalized 永远 0，红
reset_disp
pc="$T/proj/pc"; mkdir -p "$pc"; qj "$pc" long1
python3 "$DPY" --root "$pc" join >/dev/null
CAP=1 run_disp
waitfor '[ "$(launched_n pc)" -ge 1 ]' 300; r1=$?
ok "重启：先派出一件" "$r1"
stop_disp
run_disp
waitfor 'grep -q "调度室在跑" "$T/disp.out"' 100; r1=$?
ok "重启：杀掉调度室马上能再起（锁随进程释放）" "$r1"
mark_done long1
waitfor 'grep -q "finalized=1" "$T/steplog"' 300; r1=$?
ok "重启：在跑的活不重派，结果照收（重起的那一步收掉完工的活）" "$r1"
stop_disp

# --- 换版本：盯 SKILL.md 版本行和 scripts 下 dispatch/placing/places/pump/fac，不止 dispatch.py 自己；
#     一轮完干净退出；前台跑的说重新起一次，systemd 装的（单元带 --service）只说会拉起新的
# 负向：只盯 dispatch.py → 动了 pump.py 不退出，两条都红
vs="$T/vskill"; mkdir -p "$vs/scripts/engines"
for f in dispatch.py placing.py places.py pump.py enginefault.py quota.py efficiency.py wakes.py flow.py pump_rework.py start.py forms.py fac; do cp "$H/scripts/$f" "$vs/scripts/"; done
cp "$H/scripts/engines/fac-path.sh" "$vs/scripts/engines/"   # places.py 进口时要读它
printf '# x\n> 9.9.8 · t\n' > "$vs/SKILL.md"
reset_disp
run_vdisp() {   # 先删上一次的输出：留着的话，新进程还没起来就会读到旧的“调度室在跑”，抢先改了版本行，新进程起来看到的已经是新版本，永远不退（2026-12-16 远程机上挂了 25 分钟）
  rm -f "$T/vdisp.out"   # 参数照传（--service：systemd 装的）。INVOCATION_ID 一直带着：从别的 systemd 服务里开的终端就有它，前台跑的不能因此说“会拉起新的”（负向核对：认它，前一条红。2026-12-15 CI 抓到的）
  env FAC_DISPATCH_STEP="$T/step.py" STEPREG="$T/reg.json" STEPLOG="$T/steplog" CAP=1 \
  FAC_DISPATCH_ROUND_S=0.8 FAC_DISPATCH_POLL=0.2 INVOCATION_ID=x \
  python3 "$vs/scripts/dispatch.py" "$@" run > "$T/vdisp.out" 2>&1 & DPID=$!
}
run_vdisp
waitfor 'grep -q "调度室在跑" "$T/vdisp.out"' 100; r1=$?
touch "$vs/scripts/pump.py"   # 换版本动了泵那一半，dispatch.py 一个字没动
waitfor 'grep -q "重新起一次" "$T/vdisp.out"' 300; r2=$?; [ "$r2" = 0 ] || kill "$DPID"   # 没等到就收掉，不陪它等到整片超时
wait "$DPID" 2>/dev/null; r3=$?; DPID=""
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "换版本：动了 pump.py（dispatch.py 没动）一轮完干净退出，前台的说重新起一次" $?
run_vdisp --service
waitfor 'grep -q "调度室在跑" "$T/vdisp.out"' 100; r1=$?
printf '# x\n> 9.9.9 · t\n' > "$vs/SKILL.md"   # 只改版本行，scripts 一个没动
waitfor 'grep -q "systemd 会拉起新的" "$T/vdisp.out"' 300; r2=$?; [ "$r2" = 0 ] || kill "$DPID"
grep -q "重新起一次" "$T/vdisp.out"; r3=$?
wait "$DPID" 2>/dev/null; r4=$?; DPID=""
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" != 0 ] && [ "$r4" = 0 ]; ok "换版本：只改 SKILL.md 版本行也退出；systemd 装的只说会拉起新的" $?

# --- health 行：在册没在跑【要处理】；没读的叫醒最老过 2 小时【要处理】；没开过调度室的不输出
# 负向：不判 alive（或 5 分钟阈值没了）→ 第一条红；不判事件年龄 → 第二条红
rm -rf "$DD" "$CF/shares"
o="$(python3 "$DPY" health 2>&1)"; r1=$?
[ "$r1" = 0 ] && [ -z "$o" ]; ok "health：没开过调度室的一行不输出、退出码不变" $?
pj="$T/proj/pj"; mkdir -p "$pj"; python3 "$DPY" --root "$pj" join >/dev/null
o="$(python3 "$DPY" health 2>&1)"; r1=$?
[ "$r1" = 1 ] && has "$o" "【要处理】在册"; ok "health：在册而调度室没在跑，标【要处理】" $?
has "$o" "调度·pj：在跑 0，排队 0，权重 1"; ok "health：各项目一行（在跑、排队、权重）" $?
mkdir -p "$pj/.factory/pump" "$pj/.factory/queue/heldjob" "$pj/.factory/queue/freejob"; : > "$pj/.factory/queue/heldjob/brief.md"; : > "$pj/.factory/queue/freejob/brief.md"
echo '{"suspended":{"heldjob":{"hash":"x","reason":"目标还没说清\u001b[31m"},"gonejob":{"hash":"x","reason":"旧的"}}}' > "$pj/.factory/pump/state.json"; r=""
for c in health status; do o="$(python3 "$DPY" $c 2>&1)"; has "$o" "停着：heldjob，目标还没说清" && ! has "$o" gonejob && ! has "$o" "停着：freejob" && ! has "$o" "$(printf '\033')" && r="${r}1"; done
# 原因落盘在 pump_round 里：项目自己常驻的泵和调度室叫的一步都写；--max 0 没试放，上次的原因留着（负向：只在 step 里写，红；--max 0 盖掉，红）
o="$(python3 - "$H/scripts" "$pj" <<'PYW' 2>&1
import sys; sys.path.insert(0, sys.argv[1]); import pump
pump.finalize_finished = lambda *a: ""; pump.prune_ready = lambda r: []; pump.active_project_leases = lambda r: []; pump.update_stuck = lambda *a, **k: ""
pump.scan_queue = lambda r: {"j": {"name": "j", "prio": 5, "mtime": 1}}; pump.dispatch = lambda *a, **k: ([], [], [{"job": "j", "why": "等依赖 d", "since": 1}], ""); pump.dispatch.children = {}
st = {}; pump.pump_round(sys.argv[2], st); a = st["waiting"]; pump.pump_round(sys.argv[2], st, step_mode=True, max_n=0); print(a, st["waiting"])
PYW
)"; [ "$o" = "{'j': '等依赖 d'} {'j': '等依赖 d'}" ]; ok "排着的原因：常驻的泵也写，只收结果的一步不盖掉" $?
# 排着的说清在等什么：等的活在跑就写在跑；已经在跑的不写（负向：held 不看 waiting，红）
echo '{"waiting":{"freejob":"等依赖 depa、depb","heldjob":"放不下：满了"},"inflight":{"depa":{},"heldjob":{}}}' > "$pj/.factory/pump/state.json"
o="$(python3 "$DPY" status 2>&1)"; has "$o" "排着：freejob，等 depa（在跑）、depb 先做完" && ! has "$o" "排着：heldjob"; ok "status：排着的活写出在等什么、等的那件在不在跑" $?
echo '[1]' > "$pj/.factory/pump/state.json"; python3 "$DPY" status >/dev/null 2>&1 && r="${r}1"; rm -rf "$pj/.factory/queue" "$pj/.factory/pump/state.json"
[ "$r" = 111 ]; ok "health、status：被拦下停着的活写出名字和原因，不只算排队；记录写坏了不报错 $r" $?
python3 -c 'import time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time()-10800)))' > "$T/oldt"
printf '{"id":1,"t":"%s","job":"","reason":"闸门拦下","action":"看任务书"}\n' "$(cat "$T/oldt")" > "$pj/.factory/pump/events.jsonl"
o="$(python3 "$DPY" health 2>&1)"; r1=$?
has "$o" "没读的叫醒，最老的"; r2=$?
[ "$r1" = 1 ] && [ "$r2" = 0 ]; ok "health：没读的叫醒最老过 2 小时，标【要处理】" $?
printf '%s\n' 1 > "$pj/.factory/pump/events.read"   # 读过了不再算
o="$(python3 "$DPY" health 2>&1)"; r1=$?
has "$o" "没读的叫醒"; r2=$?
[ "$r2" != 0 ]; ok "health：读过的叫醒不再报" $?
python3 "$DPY" --root "$pj" leave >/dev/null

# --- systemd on/off：单元写法、不带令牌、linger 检查
# 负向：单元不写 KillMode=process（重启会杀活）、令牌类变量进 Environment、没开 linger 照装 → 各条红
cat > "$T/bin2/loginctl" <<'E'
#!/bin/sh
case "$*" in *Linger*) echo "Linger=${LING:-yes}";; *) exit 0;; esac
E
chmod +x "$T/bin2/loginctl"
UP="$HOME/.config/systemd/user/factory-dispatch.service"
http_proxy='http://user:p%20ss@proxyh:8080' AWS_SECRET_ACCESS_KEY=tok123secret456 LING=yes python3 "$DPY" on > "$T/on.out" 2>&1; r1=$?
[ "$r1" = 0 ] && [ -f "$UP" ]; ok "常驻：开了 linger 的装上用户服务" $?
grep -q ' --service run$' "$UP" && grep -q '^KillMode=process$' "$UP" && grep -q '^Restart=always$' "$UP" && grep -q '^StartLimitIntervalSec=0$' "$UP"; ok "常驻：单元 KillMode=process（重启不杀活）、Restart=always、StartLimitIntervalSec=0" $?
# 负向：StartLimitIntervalSec 留在 [Service] → verify 报这个单元的 Unknown key，红（只比对文字抓不到，真跑 verify）
if command -v systemd-analyze >/dev/null 2>&1; then
  systemd-analyze verify "$UP" > "$T/sa.out" 2>&1
  grep 'Unknown key' "$T/sa.out" | grep -qF "$UP"; r1=$?
  [ "$r1" != 0 ]; ok "常驻：单元过 systemd-analyze verify，没有 Unknown key（StartLimitIntervalSec 在 [Unit]）" $?
else
  echo "  跳过：这台机器没有 systemd-analyze，单元语法没法真核（上面的比对只是文字）"
fi
grep -q 'PATH=' "$UP"; ok "常驻：单元 Environment 写进当时的 PATH" $?
grep -q 'tok123secret456' "$UP"; r1=$?; [ "$r1" != 0 ]; ok "常驻：令牌、密钥类变量不进单元文件" $?
# 负向：不过滤代理 → 口令原样落进单元（grep 到 user:p），红；权限不是 0600，红
grep -qF 'user:p' "$UP"; r1=$?; grep -q 'proxyh' "$UP"; r2=$?
[ "$r1" != 0 ] && [ "$r2" != 0 ]; ok "常驻：带口令的代理地址不落进单元文件（口令、主机都不写）" $?
has "$(cat "$T/on.out")" "没写进单元文件"; r1=$?; has "$(cat "$T/on.out")" "不带口令的本地代理"; r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "常驻：说清哪个变量没写、要用怎么办" $?
[ "$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$UP")" = 0o600 ]; ok "常驻：单元文件权限 0600，只自己可读" $?
rm -f "$UP"
LING=no python3 "$DPY" on > "$T/on.out" 2>&1; r1=$?
[ "$r1" != 0 ] && has "$(cat "$T/on.out")" "enable-linger" && [ ! -f "$UP" ]; ok "常驻：没开 linger 拒绝装，提示怎么开" $?
LING=yes python3 "$DPY" on >/dev/null 2>&1
python3 "$DPY" off > "$T/off.out" 2>&1; r1=$?
[ "$r1" = 0 ] && [ ! -f "$UP" ]; ok "常驻：off 停掉、单元删掉" $?

# --- 用户管理器 degraded（is-system-running 退 1、总线还通）：on 照装、off 见单元就停就删
# 负向：用 is-system-running 判会话 → on 说“没有 systemd 用户会话”（第一条红）、off 不碰单元只 SIGTERM（单元还在，第二条红）
cat > "$T/bin2/systemctl" <<'E'
#!/bin/sh
case "$*" in *is-system-running*) exit 1;; *) exit 0;; esac
E
chmod +x "$T/bin2/systemctl"
LING=yes python3 "$DPY" on > "$T/on.out" 2>&1; r1=$?
[ "$r1" = 0 ] && [ -f "$UP" ]; ok "常驻：用户管理器 degraded 也算有会话，照装" $?
python3 "$DPY" off > "$T/off.out" 2>&1; r1=$?
[ "$r1" = 0 ] && [ ! -f "$UP" ] && has "$(cat "$T/off.out")" "调度室停了"; ok "常驻：degraded 时 off 见单元就停、删，不说“没装服务”" $?
rm -f "$T/bin2/systemctl"

# --- off 核进程真退：前台跑着的调度室 SIGTERM 后真没了（进程由包装 shell 收尸，不拿僵尸当活着）
reset_disp; mkdir -p "$pa"; python3 "$DPY" --root "$pa" join >/dev/null
cat > "$T/wrap.sh" <<'E'
#!/usr/bin/env bash
python3 "$DPY" run > "$T/disp.out" 2>&1 &
echo $! > "$T/innpid"
wait
E
chmod +x "$T/wrap.sh"
FAC_DISPATCH_STEP="$T/step.py" STEPREG="$T/reg.json" STEPLOG="$T/steplog" CAP=1 \
FAC_DISPATCH_ROUND_S=0.8 FAC_DISPATCH_POLL=0.2 DPY="$DPY" T="$T" bash "$T/wrap.sh" & DPID=$!
waitfor 'grep -q "调度室在跑" "$T/disp.out"' 100; r1=$?
# 负向：on 不看前台那个 → 照装，服务抢不到锁就退、systemd 每 3 秒拉一次，红
LING=yes python3 "$DPY" on > "$T/on.out" 2>&1; r4=$?
[ "$r4" = 1 ] && has "$(cat "$T/on.out")" "已有前台的调度室在跑" && [ ! -f "$UP" ]; ok "常驻：前台已经有一个在跑，on 先说清要停它，不装一个起不来的服务" $?
python3 "$DPY" off > "$T/off.out" 2>&1
grep -q '还没退' "$T/off.out"; r2=$?
INN="$(cat "$T/innpid" 2>/dev/null)"
waitfor '! kill -0 "$INN" 2>/dev/null' 100; r3=$?   # 包装 shell 马上收尸：进程真没了 kill -0 才报错
[ "$r3" = 0 ] || kill "$INN" 2>/dev/null   # 没退成也收尾，别留着占调度室锁
wait "$DPID" 2>/dev/null; DPID=""
[ "$r1" = 0 ] && [ "$r2" != 0 ] && [ -n "$INN" ] && [ "$r3" = 0 ]; ok "常驻：off 后前台调度室真退了，没说“还没退”" $?

# --- fac update --drain：暂停派活、等在跑的做完、更新、撤标记；到点没空撤标记不更新
# 负向：不写标记 → 等的时候调度室还在派新活（标记那条红）；到点不撤标记 → “标记已撤”那条红；不看进程死活 → 上面死标记那条红
mk_skill() {   # 一次性小 skill 仓库：9.9.8 是“现在”，9.9.9 是新版（tag）。$1=检出路径
  local src="$T/sksrc"
  rm -rf "$src" "$T/sk.git"; mkdir -p "$src"; cd "$src" || exit 2
  git init -q .; mkdir -p scripts assets/commands scripts/engines
  cp "$H/scripts/update.sh" "$H/scripts/fac" "$H/scripts/placing.py" "$H/scripts/places.py" "$H/scripts/dispatch.py" "$H/scripts/enginefault.py" "$H/scripts/quota.py" "$H/scripts/wakes.py" "$H/scripts/flow.py" "$H/scripts/pump_rework.py" "$H/scripts/start.py" "$H/scripts/forms.py" scripts/
  cp "$H/scripts/engines/fac-path.sh" scripts/engines/   # disp_alive 进口 dispatch→enginefault/placing→places，places 进口时读它
  cp -r "$H/scripts/compat" "$H/scripts/places" scripts/
  cp "$H/fac" .; cp "$H/.gitignore" . 2>/dev/null || :
  printf '# x\n> 9.9.8 · t\n## 命令\nfac run x\n' > SKILL.md
  printf '## 9.9.9\n新发\n' > CHANGELOG.md
  git add -A; git commit -qm A
  printf '# x\n> 9.9.9 · t\n## 命令\nfac run x\n' > SKILL.md
  git add -A; git commit -qm B; git tag v9.9.9
  git init -q --bare "$T/sk.git"; git push -q "$T/sk.git" main:main refs/tags/v9.9.9:refs/tags/v9.9.9
  git clone -q "$T/sk.git" "$1"; git -C "$1" checkout -q --detach v9.9.9~1
}
fakejob() { bash -c "sleep $1; true" fac run demo >/dev/null 2>&1 & FJPID=$!; mkdir -p "$CF/running"; touch "$CF/running/$FJPID"; }
mk_skill "$T/skill"
fakejob 8
( sleep 3; [ -f "$DD/pause" ] && touch "$T/sawmarker"; true ) &
HOME="$HOME" bash "$T/skill/scripts/update.sh" update --drain > "$T/drain.out" 2>&1; r1=$?
[ "$r1" = 0 ] && grep -q '^> 9.9.9' "$T/skill/SKILL.md"; ok "drain：等在跑的活做完，更新成了" $?
[ -f "$T/sawmarker" ]; ok "drain：等的时候暂停标记在（调度室只收结果不派新活）" $?
[ ! -f "$DD/pause" ]; ok "drain：更新完撤掉暂停标记" $?
mk_skill "$T/skill2"
fakejob 25
FAC_UPDATE_DRAIN_S=4 bash "$T/skill2/scripts/update.sh" update --drain > "$T/drain2.out" 2>&1; r1=$?
[ "$r1" != 0 ] && has "$(cat "$T/drain2.out")" "没更新" && grep -q '^> 9.9.8' "$T/skill2/SKILL.md"; ok "drain：到点还有活在跑，说清没更新" $?
[ ! -f "$DD/pause" ]; ok "drain：到点没空撤掉标记，调度室照常派活" $?
fakejob 3
bash "$T/skill2/scripts/update.sh" update > "$T/drain3.out" 2>&1; r1=$?
[ "$r1" != 0 ] && has "$(cat "$T/drain3.out")" "--drain"; ok "drain：不带 --drain 照旧拒绝，提示用 --drain" $?
[ -n "${FJPID:-}" ] && kill "$FJPID" 2>/dev/null; wait "$FJPID" 2>/dev/null; rm -f "$CF/running"/* 2>/dev/null; true

# --- 自动更新走同一条 drain：FAC_AUTO_UPDATE=on 且有活在跑时 notice 放后台 drain，不挡 health
# 负向：busy 时照旧拒绝或照老样子直接拒绝更新 → 标记迟迟不出现，红
mk_skill "$T/skill3"
printf 'FAC_AUTO_UPDATE=on\n' > "$CF/config"; printf '9.9.9\n' > "$CF/latest-stable"   # 一天内的缓存，不联网
fakejob 6
( cd "$T/skill3" && HOME="$HOME" bash scripts/update.sh notice > "$T/notice.out" 2>&1 ); r1=$?
has "$(cat "$T/notice.out")" "后台更新"; r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "自动更新：有活在跑不直接拒绝，放后台 drain 更新" $?
waitfor '[ -f "$DD/pause" ]' 100; r1=$?
ok "自动更新：后台 drain 写下了暂停标记" "$r1"
waitfor '[ ! -f "$DD/pause" ] && grep -q "^> 9.9.9" "$T/skill3/SKILL.md"' 400; r1=$?
ok "自动更新：活干完后台更新成了、标记撤了" "$r1"
[ -n "${FJPID:-}" ] && kill "$FJPID" 2>/dev/null; wait "$FJPID" 2>/dev/null; rm -f "$CF/running"/* 2>/dev/null; true

# --- 照实说：调度室真开着才说“已暂停派新活”，没开不谎说
# 负向：不看调度室在不在 → 没开也照说“已暂停派新活”，第二条红
mk_skill "$T/skill5"
printf '9.9.9\n' > "$CF/latest-stable"
echo x >> "$T/skill5/SKILL.md"   # 脏检出：drain 当场败，不等 busy 排空，这一段快
reset_disp
CAP=1 run_disp
waitfor 'grep -q "调度室在跑" "$T/disp.out"' 100; r0=$?
fakejob 3
( cd "$T/skill5" && HOME="$HOME" bash scripts/update.sh notice > "$T/notice5.out" 2>&1 )
has "$(cat "$T/notice5.out")" "已暂停派新活"; r1=$?
[ "$r0" = 0 ] && [ "$r1" = 0 ]; ok "自动更新：调度室真开着，才说已暂停派新活" $?
waitfor '[ -s "$CF/update-drain.log" ]' 400; r1=$?
stop_disp
kill "$FJPID" 2>/dev/null; wait "$FJPID" 2>/dev/null; rm -f "$CF/running"/* "$CF/update-drain.log" 2>/dev/null; true

# --- drain 失败照实留账：原因写进日志文件，下次 fac health（走 notice）或 fac update 说出来、说完删掉
# 负向：照旧 >/dev/null → 日志永远空（第一条红）；不说出来 → 第二、三条红
mk_skill "$T/skill6"
printf '9.9.9\n' > "$CF/latest-stable"
echo x >> "$T/skill6/SKILL.md"   # 检出里有自己改过的东西，drain 必败
fakejob 3
( cd "$T/skill6" && HOME="$HOME" bash scripts/update.sh notice > "$T/notice6.out" 2>&1 )
has "$(cat "$T/notice6.out")" "已暂停派新活"; r0=$?
[ "$r0" != 0 ]; ok "自动更新：调度室没开，不谎说“已暂停派新活”" $?
waitfor '[ -s "$CF/update-drain.log" ]' 400; r1=$?
has "$(cat "$CF/update-drain.log" 2>/dev/null)" "你自己改过的东西"; r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "自动更新：后台 drain 失败的原因写进日志文件（不是进 /dev/null）" $?
kill "$FJPID" 2>/dev/null; wait "$FJPID" 2>/dev/null; rm -f "$CF/running"/* 2>/dev/null; true
( cd "$T/skill6" && HOME="$HOME" bash scripts/update.sh notice > "$T/notice7.out" 2>&1 )
has "$(cat "$T/notice7.out")" "上次后台自动更新没成"; r1=$?
has "$(cat "$T/notice7.out")" "你自己改过的东西"; r2=$?
[ ! -e "$CF/update-drain.log" ]; r3=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "自动更新：下次 notice/update 把失败原因说出来，说完删掉" $?
rm -f "$CF/config" 2>/dev/null; true
# 14. 监控：每小时一行 metrics.jsonl、采样出错不拖循环、FAC_METRICS=off 关掉；report 对着 3.7 的目标标【要处理】；status 打宽度原因（全用假项目和手写的账）
MP="$T/mp"; mkdir -p "$MP/.factory/queue/q1" "$MP/.factory/pump" "$MP/_tmp/factory"; printf '# 任务\n' > "$MP/.factory/queue/q1/brief.md"
python3 - "$MP" <<'E'
import json, os, sys, time
r = sys.argv[1]; now = time.time(); fd = os.path.join(r, "_tmp", "factory"); iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def row(t, job, role, wall, rc, br=None, ph=None):
    d = {"t": iso(t), "job": job, "engine": "engb", "role": role, "host": "本机", "wall_s": wall, "cpu_s": None, "queued_s": 0, "rc": rc, "ver": "9.9.9"}
    if ph: d.update({"round": "r1-x", "ph": ph, "br": br, "type": "主活", "batch": ""})
    return json.dumps(d, ensure_ascii=False)
with open(os.path.join(fd, "cost.jsonl"), "w") as f:   # 作者收工到验收开工隔 1500 秒；一行老格式（没有 ph）照算收工行；只有开工行的 a2 不算收工
    f.write(row(now - 1800, "a1", "作者", 100, 0, "fac-a1", "end") + "\n" + row(now - 300, "a1", "验收", 0, None, "fac-a1", "start") + "\n")
    f.write(row(now - 100, "a1", "验收", 200, 0, "fac-a1", "end") + "\n" + row(now - 60, "a2", "作者", 0, None, "fac-a2", "start") + "\n")
    f.write('{"t":"%s","job":"a3","engine":"engb","role":"作者","host":"本机","wall_s":100,"rc":0,"ver":"9.9.9"}\n' % iso(now - 50))
with open(os.path.join(fd, "landed.tsv"), "w") as f: f.write("%s\t9.9.9\tfac-old\t0\t1\t0\n" % iso(now - 500))
with open(os.path.join(fd, "bypass.tsv"), "w") as f: f.write("%s\t目标\tfac-old\tx\n" % iso(now - 500))
with open(os.path.join(fd, "accepts.tsv"), "w") as f:   # 最近 20 个分支的第一次验收：1 个过、1 个没交结论、18 个没过
    for i in range(18): f.write("%s\t9.9.9\tfac-n%d\tengb\tNOT_VERIFIED\n" % (iso(now - 4000 - i * 1000), i))
    f.write("%s\t9.9.9\tfac-ok\tengb\tVERIFIED\n" % iso(now - 3000)); f.write("%s\t9.9.9\tfac-a1\tengb\tINCONCLUSIVE\n" % iso(now - 200))
with open(os.path.join(r, ".factory", "queue", "ready.tsv"), "w") as f:
    for i in range(4): f.write("%s\tsha%d\tj%d\n" % (iso(now - 100 * i), i, i))
json.dump({"inflight": {"old1": {"pid": 1, "started": now - 6000, "role": "作者"}}}, open(os.path.join(r, ".factory", "pump", "state.json"), "w"))
E
rm -f "$DD/metrics.jsonl" "$DD/metrics.jsonl.1" "$DD/metrics.last.json"
python3 -c 'import sys; open(sys.argv[1], "w").write((chr(123) + chr(34) + "t" + chr(34) + ":" + chr(34) + "x" + chr(34) + "," + chr(34) + "pad" + chr(34) + ":" + chr(34) + "x" * 200 + chr(34) + "}" + chr(10)) * 30000)' "$DD/metrics.jsonl"   # 6MB 多：采一次要轮转
# 账先写坏：出一次错只记一行、不抛；一小时里第二次出错不再记
python3 - "$H/scripts" "$MP" <<'E' > "$T/mtick.out" 2>&1; r1=$?
import sys, time; sys.path.insert(0, sys.argv[1]); import metrics
now = time.time(); mp = sys.argv[2]; info = {mp: {"waiting": [{"job": "w1", "why": "没工位", "since": now - 1200}]}}
metrics.collect = lambda *a: 1 / 0; metrics.tick([mp], info, now); metrics.tick([mp], info, now + 400)
sys.exit(0)
E
[ "$r1" = 0 ] && [ -s "$DD/metrics.jsonl.1" ] && [ "$(grep -c '"error"' "$DD/metrics.jsonl")" = 1 ] && [ "$(wc -l < "$DD/metrics.jsonl" | tr -d ' ')" = 1 ]; ok "监控：采样出错不抛，一小时只记一行出错；文件超 5MB 轮转成 .1" $?; [ $? = 0 ] || cat "$T/mtick.out"
rm -f "$DD/metrics.jsonl" "$DD/metrics.jsonl.1" "$DD/metrics.last.json"
python3 - "$H/scripts" "$MP" <<'E'; r1=$?
import json, sys, time; sys.path.insert(0, sys.argv[1]); import metrics
now = time.time(); mp = sys.argv[2]; info = {mp: {"waiting": [{"job": "w1", "why": "没工位", "since": now - 1200}]}}
metrics.tick([mp], info, now); rows = [json.loads(l) for l in open(metrics.metrics_path(), encoding="utf-8")]; row = rows[-1]
ok = (row["done"]["n"] == 3 and abs(row["review_ratio"] - 1.0) < 1e-6 and row["landed"] == 1 and row["bypass"] == 1
      and row["handoff"] == {"n": 1, "med_s": 1500, "p80_s": 1500, "max_s": 1500} and row["first_pass"] == {"n": 20, "pct": 5.0} and row["inconclusive"] == 1
      and row["projects"]["mp"] == {"running": 1, "queued": 1, "held": 0, "ready": 4})
metrics.tick([mp], info, now + 10); ok = ok and len([json.loads(l) for l in open(metrics.metrics_path(), encoding="utf-8")]) == 1   # 没到采样间隔、没满一小时：不再写
if not ok: print(json.dumps(row, ensure_ascii=False)[:600])
sys.exit(0 if ok else 1)
E
ok "监控：一小时一行——收工只数收工行（开工行不算、老格式照认）、审验比、合并、绕闸、交接等待、一次过（最近 20 件）、没交结论、各项目件数" $r1
python3 "$DPY" report > "$T/mrep.out" 2>&1; r1=$?
grep -q "工位占用率：量不到" "$T/mrep.out"; a1=$?; has "$(cat "$T/mrep.out")" "【要处理】查主控哪一步接得慢"; a2=$?; has "$(cat "$T/mrep.out")" "【要处理】不限宽，先查任务书质量与自验"; a3=$?
has "$(cat "$T/mrep.out")" "【要处理】看是返工多还是验收范围宽"; a4=$?; has "$(cat "$T/mrep.out")" "【要处理】等主控处理的超过 3 件"; a5=$?; has "$(cat "$T/mrep.out")" "【要处理】泵按环境失败自动重派一次"; a6=$?
has "$(cat "$T/mrep.out")" "【要处理】连续两天没升"; a7=$?; has "$(cat "$T/mrep.out")" "mp / old1（作者）：跑了 1 小时"; a8=$?; grep -qE "mp / w1：等了 2[01] 分，没工位" "$T/mrep.out"; a9=$?
[ "$r1" = 1 ] && [ "$a1" = 0 ] && [ "$a2" = 0 ] && [ "$a3" = 0 ] && [ "$a4" = 0 ] && [ "$a5" = 0 ] && [ "$a6" = 0 ] && [ "$a7" = 0 ] && [ "$a8" = 0 ] && [ "$a9" = 0 ]; ok "report：偏了的逐条标【要处理】并写该做什么，跑了超 90 分钟、排了超 15 分钟的单子列出来，退出 1" $?; [ $? = 0 ] || cat "$T/mrep.out"
[ "$(grep -c '^要处理 [0-9]* 项' "$T/mrep.out")" = 1 ]; ok "report：末行汇总要处理几项" $?
MH2="$T/mh2"; mkdir -p "$MH2/dispatch"; python3 - "$MH2" <<'E'
import json, sys, time; now = time.time(); iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
row = {"t": iso(now - 30), "from": now - 3600, "to": now - 30, "occ": {"used": 5, "total": 8, "pct": 62, "unknown_places": []}, "places": {"本机": {"used": 5, "jobs": 2, "total": 8, "type": "local"}},
       "projects": {"p": {"running": 2, "queued": 3, "held": 0, "ready": 0}}, "done": {"n": 5, "med_s": 1500, "p80_s": 2000, "sum_s": 8000}, "review_ratio": 0.3, "landed": 4, "bypass": 1,
       "handoff": {"n": 3, "med_s": 120, "p80_s": 300, "max_s": 500}, "first_pass": {"n": 20, "pct": 60}, "inconclusive": 0}
open(sys.argv[1] + "/dispatch/metrics.jsonl", "w").write(json.dumps(row) + "\n")
E
FAC_HOME="$MH2" python3 "$DPY" report > "$T/mrep2.out" 2>&1; r1=$?; has "$(cat "$T/mrep2.out")" "工位占用率：62%"; a1=$?; has "$(cat "$T/mrep2.out")" "都在目标内"; a2=$?; has "$(cat "$T/mrep2.out")" "【要处理】"; a3=$?
[ "$r1" = 0 ] && [ "$a1" = 0 ] && [ "$a2" = 0 ] && [ "$a3" = 1 ]; ok "report：都在目标内的一条不标，退出 0" $?; [ $? = 0 ] || cat "$T/mrep2.out"
FAC_HOME="$MH2" python3 "$DPY" report abc >/dev/null 2>&1; [ $? = 2 ]; ok "report：小时不是数就退出 2" $?
# 做完超过 30 分钟没人接的：分支上有没合的提交才算；压成一个提交合掉的看 landed.tsv，不报
UP="$T/up"; rm -rf "$UP"; git init -q "$UP" && git -C "$UP" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init && git -C "$UP" branch -q -M main 2>/dev/null; git -C "$UP" worktree add -q -b up/b1 "$UP/_tmp/wt-uj" main 2>/dev/null
git -C "$UP/_tmp/wt-uj" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work
python3 - "$UP" <<'E'
import json, os, sys, time; r = sys.argv[1]; os.makedirs(os.path.join(r, ".factory", "pump")); json.dump({"inflight": {}, "author_done": {"uj": time.time() - 2400, "gone": time.time() - 2400}}, open(os.path.join(r, ".factory", "pump", "state.json"), "w"))
E
u1="$(python3 -c 'import sys,time; sys.path.insert(0, sys.argv[1]); import metrics; print(metrics.unpicked([sys.argv[2]], time.time()))' "$H/scripts" "$UP" 2>"$T/mun.err")"; [ "$u1" = "[('up', 'uj', 1, 40)]" ]; r1=$?; [ $r1 = 0 ] || { cat "$T/mun.err"; echo "got: $u1"; }
mkdir -p "$UP/_tmp/factory"; printf '%s\t9.9.9\tup-b1\t0\t1\t0\n' "$(date -u +%FT%TZ)" > "$UP/_tmp/factory/landed.tsv"
u2="$(python3 -c 'import sys,time; sys.path.insert(0, sys.argv[1]); import metrics; print(metrics.unpicked([sys.argv[2]], time.time()))' "$H/scripts" "$UP" 2>>"$T/mun.err")"; [ "$u2" = "[]" ]; r2=$?; [ $r2 = 0 ] || cat "$T/mun.err"
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "做完超过 30 分钟没人接：有没合的提交才列；landed.tsv 记了这条分支的不列；工作树收了的不列" $?
git worktree remove --force "$UP/_tmp/wt-uj" 2>/dev/null; git -C "$UP" branch -qD up/b1 2>/dev/null
# 调度室在循环里叫采样（间隔、一小时都调小）；FAC_METRICS=off 一个字不写（负向核对：循环里不叫它就红）
python3 "$DPY" --root "$MP" join >/dev/null 2>&1; rm -f "$DD/metrics.jsonl" "$DD/metrics.last.json"; stop_disp
FAC_METRICS_SAMPLE_S=0.3 FAC_METRICS_HOUR_S=0.6 run_disp; waitfor '[ "$(wc -l < "$DD/metrics.jsonl" 2>/dev/null || echo 0)" -ge 2 ]' 150; r1=$?; stop_disp
[ "$r1" = 0 ] && [ -s "$DD/metrics.last.json" ] && grep -q '"projects"' "$DD/metrics.jsonl"; ok "调度室循环里采：到点写小时行和快照" $?
rm -f "$DD/metrics.jsonl" "$DD/metrics.last.json"; FAC_METRICS=off run_disp; sleep 2; stop_disp; [ ! -e "$DD/metrics.jsonl" ] && [ ! -e "$DD/metrics.last.json" ]; ok "FAC_METRICS=off：不采不写" $?
python3 "$DPY" --root "$MP" leave >/dev/null 2>&1
# status：泵写了 width 且 why 非空，多打一行；没这个键、why 空的不打也不报错（负向核对：去掉那行就红）
printf '{"inflight":{},"width":{"limit":2,"why":"最近 10 件一次过的不到 3 件"}}\n' > "$MP/.factory/pump/state.json"; python3 "$DPY" --root "$MP" join >/dev/null 2>&1
python3 "$DPY" status > "$T/mst.out" 2>&1; r1=$?; has "$(cat "$T/mst.out")" "不放新活：宽度 2，最近 10 件一次过的不到 3 件"; a1=$?
printf '{"inflight":{},"width":{"limit":2,"why":"  "}}\n' > "$MP/.factory/pump/state.json"; python3 "$DPY" status > "$T/mst.out" 2>&1; r2=$?; has "$(cat "$T/mst.out")" "不放新活"; a2=$?
printf '[1]\n' > "$MP/.factory/pump/state.json"; python3 "$DPY" status > "$T/mst.out" 2>&1; r3=$?; has "$(cat "$T/mst.out")" "不放新活"; a3=$?
[ "$r1" = 0 ] && [ "$a1" = 0 ] && [ "$r2" = 0 ] && [ "$a2" = 1 ] && [ "$r3" = 0 ] && [ "$a3" = 1 ]; ok "dispatch status：有 width 且 why 非空多打一行为什么不放新活；没有这个键、写坏了不报错" $?
python3 "$DPY" --root "$MP" leave >/dev/null 2>&1; rm -rf "$MP" "$MH2" "$UP"
stop_disp
cd "$T/r" || exit 2
