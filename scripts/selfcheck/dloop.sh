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
launched_n() { [ -f "$T/steplog" ] || { echo 0; return; }; awk -v p="$1" '$1==p {x=$3; sub(/^launched=/,"",x); c+=x} END{print c+0}' "$T/steplog"; }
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
# 路径归一回归：传已登记项目完整路径，写入键是项目名而非路径
o="$(python3 "$DPY" share "$pa" 3 2>&1)"; r1=$?
[ "$r1" = 0 ] && has "$o" "记下了：pa 权重 3（由路径 $pa 解析；没写的是 1）" && grep -q '^pa 3$' "$CF/shares" && ! grep -Fq "$pa" "$CF/shares"; r2=$?
# weight_of 读到 3
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import dispatch; ws=dispatch.read_shares(); print(dispatch.weight_of(ws, sys.argv[2]))' "$H/scripts" "$pa" | grep -q '^3'; r3=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "份额：share 传已登记项目路径归一为项目名、weight_of 读到权重 3" $?
# 未登记路径：拒收、退出 2、stderr 明确、不写入 shares
before="$(cat "$CF/shares" 2>/dev/null)"
o="$(python3 "$DPY" share "$T/unreg" 3 2>&1)"; r1=$?
after="$(cat "$CF/shares" 2>/dev/null)"
[ "$r1" = 2 ] && has "$o" "尚未登记到调度室" && [ "$before" = "$after" ]; ok "份额：share 传未登记路径拒收、退出 2、不写 shares" $?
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

# --- v015b2：无头死 held 租约自动结案释放；fulltest 主清单不在时只有“要求了清单 + 远端没有 _tmp/factory”才回退 _ref 副本，副本不脏树
# 负向核对（拷一份 scripts/ 到 _tmp 逐条实测过）：recover-inline 红于只撤 _RECOVER 刚结束那一处的 close_unrecoverable_held 调用；
# held-positive 红于只读分支改回看全部日志（latest 改回 False），两处调用都撤则 held-positive、recover-inline 一起红；
# held-negative 红于撤掉“最近一次只是超时就不结案”的判断（held_log_is_timeout）；
# fulltest-fallback 红于撤掉 exclude_ref_dir 的调用（info/exclude），或撤掉 locate_must_walk 的 _ref 回退
# r2 返工负向核对（拷一份 scripts/ 到 /tmp、每次换新夹具目录实测过）：fulltest-fallback 红于撤掉远端无参自动回退
# （cmd_check 里 _remote_ref_copy_required 那个判断改成恒假：「远端原命令没自动核对同提交参考副本」）；
# held-attempt-mark 红于 _latest_attempt_segment 改回原样返回，也红于撤掉 recover_due_held 里的 mark_held_attempt 调用
# （两条都先红在「第 2 次是 ssh 255，却拿第 1 次的 rsync 23 结了案」）；恢复后两段都绿
# 单跑这几段：从下面 <<'PYHELDFULL' 的下一行起、到单独一行 PYHELDFULL 为止抄成 .py 文件，参数照抄（scripts 目录、一个新目录当夹具根），
# 设 FAC_SELFCHECK_HELD_ONLY=fulltest-fallback,held-attempt-mark
# 这段 python 单独成句、先落文件再读回来，不嵌进命令替换：macOS 自带的 bash 3.2 扫命令替换时会把 here-doc 正文当 shell 文字数引号、数括号，
# 正文里引号一不配对，整份脚本 bash -n 就报语法错、fac 一启动就退（Batch 4 PR #211 的 macOS CI 出过）。正文里也别写反斜杠转义的单引号。
python3 - "$H/scripts" "$T/heldfull-fixture" > "$T/heldfull.out" 2>&1 <<'PYHELDFULL'
import contextlib, io, json, os, subprocess, sys, time

scripts, base = sys.argv[1], sys.argv[2]
os.environ["FAC_HOME"] = os.path.join(base, "home")
os.makedirs(os.environ["FAC_HOME"], exist_ok=True)
sys.path.insert(0, scripts)
import placing, dispatch, fulltest   # noqa: E402


def chk(cond, msg):
    if not cond:
        raise AssertionError(msg)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def append(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "a", encoding="utf-8") as f:
        f.write(text)


def git(*args):
    p = subprocess.run(["git"] + list(args), stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL)
    return p.returncode, p.stdout.decode("utf-8", "replace").strip()


def mkroot(name):
    root = os.path.join(base, name)
    os.makedirs(os.path.join(root, ".git"), exist_ok=True)
    return root


root = mkroot("heldroot")
now = time.time()
RECOVER_LOG = os.path.join(os.environ["FAC_HOME"], "dispatch", "recover.log")
RSYNC23 = "拉回失败：（退出 23）远程输出没取回本机；rsync error: some files were not transferred (code 23)\n"
TIMEOUT = "拉回失败：600 秒内没返回（超时），只是连接超时\n"


def outlog(job, text, name="driver-pull.log"):
    p = os.path.join(root, "_tmp", "factory", job, "out-enga", name)
    write(p, text)
    return p


def lease(job, role, recov_tries, wt_exists=False, recov_next=None, extra=None):
    wt = os.path.join(root, "_tmp", "wt-" + job)
    if wt_exists:
        os.makedirs(wt, exist_ok=True)
    row = {"kind": "worker", "cpu": 1, "mem": 1, "pid": 99999999, "proc_start": "x", "ts": now - 1000,
           "job": job, "engine": "enga", "role": role, "project": "heldroot", "root": root, "place": "远端甲",
           "place_type": "host", "conn": "fake", "group": "", "wt": wt, "held": "拉回失败", "held_ts": now - 1000,
           "recov_tries": recov_tries, "recov_next": now - 1 if recov_next is None else recov_next}
    row.update(extra or {})
    lf = placing.write_lease(dict(row))
    row["file"] = lf
    return lf, row


def sweep():
    dispatch.recover_due_held([root], now=time.time(), verbose=False)


def audit_text():
    return placing._read_tail_text(RECOVER_LOG)


class DoneProc:
    """已经跑完的再收子进程：poll() 立刻报退出码。"""
    def __init__(self, rc):
        self.rc = rc

    def poll(self):
        return self.rc


def held_positive():
    lf, _row = lease("deadheld", "作者", 0)
    outlog("deadheld", "拉回失败：远程工作目录不在（fake:~/fac/work/deadheld），没有头可取\n")
    sweep()
    chk(not os.path.exists(lf), "无头死 held 租约没释放")
    audit = audit_text()
    chk("自动结案死租约" in audit and "deadheld" in audit and "远端甲" in audit and "作者" in audit and "无头死租约" in audit
        and "释放的是这条保留登记" in audit, "无头死租约结案审计缺字段：" + audit[-500:])

    lf2, _row2 = lease("rofail", "审查", 2)
    outlog("rofail", RSYNC23, "driver-recover.log")
    sweep()
    chk(not os.path.exists(lf2), "只读角色 rsync 23 连续失败没释放")
    audit = audit_text()
    chk("rofail" in audit and "审查" in audit and "只读角色连续不可恢复" in audit and "核数、内存" in audit, "只读角色结案审计缺字段：" + audit[-500:])

    lf3, _row3 = lease("deadreclog", "作者", 0)
    append(RECOVER_LOG,
           "这件保留的占用：deadreclog（enga）在 远端甲，自动再收一次（600 秒内）\n"
           "  拉回失败：远程工作目录不在（fake:~/fac/work/deadreclog），没有头可取\n")
    sweep()
    chk(not os.path.exists(lf3), "dispatch/recover.log 段落命中的无头死租约没释放")
    chk("deadreclog" in audit_text() and "自动结案死租约" in audit_text(), "recover.log 结案审计缺活名或结论")

    # recover.log 里两段：头一段超时、最后一段 rsync 23——只看最近一次，结案
    lf4, _row4 = lease("rolast23", "审查", 2)
    append(RECOVER_LOG,
           "这件保留的占用：rolast23（enga）在 远端甲，自动再收一次（600 秒内）\n  " + TIMEOUT + "自动再收 600 秒内没返回\n"
           "这件保留的占用：rolast23（enga）在 远端甲，自动再收一次（600 秒内）\n  " + RSYNC23 + "自动再收没成（驱动退出 23）：" + RSYNC23)
    sweep()
    chk(not os.path.exists(lf4), "只读角色最近一次拉回 rsync 23 没结案")
    chk("rolast23" in audit_text(), "最近一次 rsync 23 的结案审计缺活名")


def recover_inline():
    # 没到点的租约：轮询那一段不会碰它，只能靠“_RECOVER 刚跑完的子进程”这一处当轮结案
    lf, _row = lease("inlinedead", "作者", 1, recov_next=now + 9999)
    outlog("inlinedead", "拉回失败：远程工作目录不在（fake:~/fac/work/inlinedead），没有头可取\n", "driver-recover.log")
    dispatch._RECOVER = {"proc": DoneProc(23), "lease": lf, "started": time.time() - 60, "job": "inlinedead"}
    sweep()
    chk(not os.path.exists(lf), "_RECOVER 刚结束的失败子进程没在当轮结案")
    chk("inlinedead" in audit_text() and "自动结案死租约" in audit_text(), "当轮结案审计缺活名或结论")
    chk(dispatch._RECOVER.get("proc") is None, "结案后 _RECOVER 没清空")

    lf2, _row2 = lease("inlinelive", "作者", 1, recov_next=now + 9999, wt_exists=True)
    outlog("inlinelive", "拉回失败：远程工作目录不在（fake:~/fac/work/inlinelive），没有头可取\n", "driver-recover.log")
    dispatch._RECOVER = {"proc": DoneProc(23), "lease": lf2, "started": time.time() - 60, "job": "inlinelive"}
    sweep()
    chk(os.path.exists(lf2), "本机工作树还在的租约被当轮结案释放")
    chk("inlinelive" not in audit_text(), "本机工作树还在的租约写进了结案审计")


def held_negative():
    lf1, _r1 = lease("keepwt", "作者", 9, wt_exists=True)
    outlog("keepwt", "拉回失败：远程工作目录不在（fake:~/fac/work/keepwt），没有头可取\n")
    lf2, _r2 = lease("keepremote", "作者", 9)
    outlog("keepremote", "拉回失败：600 秒内没返回（超时），远程工作目录保留\n")
    lf3, _r3 = lease("rotimeout", "审查", 2)
    outlog("rotimeout", TIMEOUT, "driver-recover.log")
    # 早先那次 rsync 23、最近一次只是连接超时（driver-recover.log 是追加写的，recover.log 分两段）：都还不能算不可恢复
    lf4, _r4 = lease("roold23", "审查", 2)
    outlog("roold23", RSYNC23 + TIMEOUT, "driver-recover.log")
    lf5, _r5 = lease("roseg23", "调研", 2)
    append(RECOVER_LOG,
           "这件保留的占用：roseg23（enga）在 远端甲，自动再收一次（600 秒内）\n  " + RSYNC23 + "自动再收没成（驱动退出 23）：x\n"
           "这件保留的占用：roseg23（enga）在 远端甲，自动再收一次（600 秒内）\n  " + TIMEOUT + "自动再收 600 秒内没返回\n")
    sweep()
    for lf, job in ((lf1, "keepwt"), (lf2, "keepremote"), (lf3, "rotimeout"), (lf4, "roold23"), (lf5, "roseg23")):
        chk(os.path.exists(lf), "不该释放的 held 租约被释放：" + job)
    audit = audit_text()
    for job in ("keepwt", "keepremote", "rotimeout", "roold23", "roseg23", "inlinelive"):
        chk(job + "，" not in audit and ("活 " + job + "，") not in audit, "不该结案的租约写进了结案审计：" + job + " " + audit[-600:])


def fulltest_fallback():
    ft = os.path.join(base, "ftroot")
    feat = ".agents/skills/verify-ft/features/flow.md"
    write(os.path.join(ft, ".gitignore"), "_tmp/\n.factory/\n")
    write(os.path.join(ft, feat), "# 流程\n")
    write(os.path.join(ft, ".factory", "config"), "FAC_UI=no\n")
    ident = ("-c", "user.name=t", "-c", "user.email=t@example.invalid")
    chk(git("-C", ft, "init", "-q")[0] == 0, "夹具 git init 失败")
    git("-C", ft, "add", "-A"); git("-C", ft, *ident, "commit", "-qm", "init")
    rc, head = git("-C", ft, "rev-parse", "HEAD")
    chk(rc == 0 and len(head) == 40, "夹具取不到 HEAD")
    chk(git("-C", ft, "status", "--porcelain")[1] == "", "夹具起步就不干净")
    ev = os.path.join(base, "ftev")
    verdict = "VERIFIED\n轮次：rtok\n体检：0\n测试账户：夹具\n能通：过 证据\n能用：过 证据\n好用：过 证据\n好看：过 证据\n跳过的地图行：无\n"
    skipped = verdict.replace("跳过的地图行：无", "跳过的地图行：" + feat)   # 写了跳过必走地图行：清单真的拿去核就必降级
    write(os.path.join(ev, "e.txt"), "实跑输出：过\n")
    write(os.path.join(ev, "verdict"), verdict)
    payload = {"schema": 1, "tier": "L3", "sha": head, "maps": [feat], "assertions": []}
    primary = os.path.join(ft, fulltest.MUST_WALK_REL)
    chk(not os.path.lexists(os.path.join(ft, "_tmp", "factory")), "夹具是远端沙箱：不该有主控台账目录 _tmp/factory")

    def run_check(sha, mw=None):
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = fulltest.cmd_check(ft, ev, "rtok", sha, "v1", "夹具", "enga", False, must_walk=mw)
        return rc, buf.getvalue()

    # ④ 生成参考副本：先把 /_ref/ 写进这棵工作树自己的 info/exclude，生成后 git status --porcelain 为空
    refp, why = fulltest.write_must_walk_reference(ft, payload)
    chk(refp and not why and os.path.isfile(refp), "生成参考目录副本失败：" + why)
    chk(json.load(open(refp, encoding="utf-8")) == payload, "参考目录副本内容不一致")
    rc, ex = git("-C", ft, "rev-parse", "--git-path", "info/exclude")
    expath = os.path.normpath(os.path.join(ft, ex))
    chk(rc == 0 and os.path.isfile(expath) and "/_ref/" in open(expath, encoding="utf-8").read(), "info/exclude 里没有 /_ref/")
    chk(git("-C", ft, "status", "--porcelain")[1] == "", "生成后 git status 不干净：" + git("-C", ft, "status", "--porcelain")[1])
    chk(fulltest.write_must_walk_reference(ft, payload)[0] == refp and open(expath, encoding="utf-8").read().count("/_ref/") == 1, "重复生成把 exclude 那行写重了")
    wt = os.path.join(base, "ftwt")
    chk(git("-C", ft, "worktree", "add", "-q", wt, "HEAD")[0] == 0, "夹具建 linked worktree 失败")
    try:
        wrefp, wwhy = fulltest.write_must_walk_reference(wt, payload)
        rc, wex = git("-C", wt, "rev-parse", "--git-path", "info/exclude")
        wexp = os.path.normpath(os.path.join(wt, wex))
        chk(wrefp and not wwhy and git("-C", wt, "status", "--porcelain")[1] == "", "linked worktree 生成后 git status 不干净：" + wwhy)
        # info/exclude 是各 worktree 共用的：linked worktree 里 git 给的是公共 git 目录下的绝对路径，代码照它给的写
        chk(os.path.isabs(wex) and os.path.isfile(wexp) and "/_ref/" in open(wexp, encoding="utf-8").read(), "linked worktree 没按 git 给的绝对路径写 info/exclude：" + wex)
    finally:
        git("-C", ft, "worktree", "remove", "--force", wt)

    # 远端沙箱回退：要求了清单、主路径不在、没有 _tmp/factory，副本 sha 对得上
    res = fulltest.verify_must_walk(ev, primary, root=ft, require_exists=True, sha=head)
    chk(res["ok"] and not res["missing_maps"], "远端主路径缺失时没回退到 _ref 副本机核：" + repr(res))
    res = fulltest.verify_must_walk(ev, primary, require_exists=True)
    chk(res["ok"], "没传 root 时没从主路径推出项目根回退：" + repr(res))
    chk(fulltest._must_walk_root(refp, "") == os.path.abspath(ft), "从参考副本路径反推不出项目根：" + fulltest._must_walk_root(refp, ""))
    rc, out = run_check(head, primary)
    chk(rc == 0 and os.path.join(ft, "_ref") in out and "档位：L3" in out, "cmd_check 没走 _ref 副本：" + "rc=%s out=%s" % (rc, out[-500:]))
    write(os.path.join(ev, "verdict"), verdict.replace("跳过的地图行：无", "跳过的地图行：" + feat))
    res = fulltest.verify_must_walk(ev, primary, require_exists=True)
    chk(not res["ok"] and res["missing_maps"] == [feat], "回退到副本后地图行没照常机核：" + repr(res))
    write(os.path.join(ev, "verdict"), verdict)

    # 远端沙箱照模板原命令自检（不带 --must-walk，根下也没有任务书）：主清单不在、没有 _tmp/factory，参考副本记的提交号对得上就自动按它核
    chk(not os.path.lexists(os.path.join(ft, fulltest.BRIEF_REL)), "夹具根下不该有任务书")
    rc, out = run_check(head)
    chk(rc == 0 and os.path.join(ft, "_ref") in out and "档位：L3" in out, "远端原命令没自动核对同提交参考副本：rc=%s out=%s" % (rc, out[-500:]))
    write(os.path.join(ev, "verdict"), skipped)
    rc, out = run_check(head)
    chk(rc != 0 and "完整测试核验：INCONCLUSIVE" in out and "必走地图被标为跳过" in out,
        "远端原命令写了跳过必走地图行没降级：rc=%s out=%s" % (rc, out[-500:]))
    write(os.path.join(ev, "verdict"), verdict)
    # 副本没记提交号、不是合法 JSON：不知道它是不是这个提交的，不自动要求清单，旧活照旧 rc=0、也不拿它来核
    for bad in (json.dumps(dict(payload, sha="")), "{bad\n"):
        write(refp, bad + "\n")
        rc, out = run_check(head)
        chk(rc == 0 and os.path.join(ft, "_ref") not in out, "副本没记提交号或坏了却自动要求清单：rc=%s out=%s" % (rc, out[-500:]))
    write(refp, json.dumps(payload, ensure_ascii=False) + "\n")
    chk(git("-C", ft, "status", "--porcelain")[1] == "", "参考副本改写后 git status 不干净")

    # ① 旧活不要求清单：参考目录留着别的提交、别的档位的旧副本，照旧放行 rc=0，也不拿副本来核（不带 --must-walk 也不自动要求清单）
    write(refp, json.dumps({"schema": 1, "tier": "L1", "doc_only": True, "sha": "1" * 40, "maps": [], "assertions": []}) + "\n")
    chk(fulltest.verify_must_walk(ev, primary, root=ft, require_exists=False)["ok"], "不要求清单的旧活被旧参考副本拦了")
    rc, out = run_check(head)
    chk(rc == 0 and "档位：L3" in out and os.path.join(ft, "_ref") not in out, "旧活被旧参考副本误核或降级：rc=%s out=%s" % (rc, out[-500:]))
    # ③ 副本是别的提交：要求了清单就 fail-closed
    res = fulltest.verify_must_walk(ev, primary, root=ft, require_exists=True, sha=head)
    chk(not res["ok"] and "别的提交" in res["reasons"][0], "副本 sha 对不上没 fail-closed：" + repr(res))
    rc, out = run_check(head, primary)
    chk(rc != 0 and "别的提交" in out, "cmd_check 对别的提交的副本没拦截：rc=%s out=%s" % (rc, out[-500:]))
    # 副本换回对的，--sha 给别的提交照样拦
    write(refp, json.dumps(payload, ensure_ascii=False) + "\n")
    res = fulltest.verify_must_walk(ev, primary, root=ft, require_exists=True, sha="2" * 40)
    chk(not res["ok"] and "别的提交" in res["reasons"][0], "要核的提交和副本对不上没 fail-closed：" + repr(res))
    rc, out = run_check("2" * 40, primary)
    chk(rc != 0 and "别的提交" in out, "cmd_check --sha 对不上副本没拦截：rc=%s out=%s" % (rc, out[-500:]))

    # ① 旧活 + 参考副本是软链接：照旧 rc=0；要求了清单才按软链接 fail-closed
    outside = os.path.join(base, "outside-must-walk.json")
    write(outside, json.dumps(payload, ensure_ascii=False) + "\n")
    os.unlink(refp)
    os.symlink(outside, refp)
    chk(fulltest.verify_must_walk(ev, primary, root=ft, require_exists=False)["ok"], "不要求清单的旧活被参考副本软链接拦了")
    # 软链接指着的那份提交号是对的、verdict 还写着跳过必走地图：不带 --must-walk 也不自动要求清单，旧活照旧 rc=0（自动激活了就会降级）
    write(os.path.join(ev, "verdict"), skipped)
    rc, out = run_check(head)
    chk(rc == 0 and os.path.join(ft, "_ref") not in out, "不要求清单的旧活被参考副本软链接拦了：rc=%s out=%s" % (rc, out[-500:]))
    write(os.path.join(ev, "verdict"), verdict)
    res = fulltest.verify_must_walk(ev, primary, root=ft, require_exists=True)
    chk(not res["ok"] and "软链接" in res["reasons"][0], "参考副本软链接没 fail-closed：" + repr(res))
    rc, out = run_check(head, primary)
    chk(rc != 0 and "软链接" in out, "cmd_check 对参考副本软链接没拦截：rc=%s out=%s" % (rc, out[-500:]))
    os.unlink(refp)
    os.rmdir(os.path.dirname(refp))
    os.rmdir(os.path.join(ft, "_ref"))
    outside_ref = os.path.join(base, "outside-ref")
    write(os.path.join(outside_ref, "fulltest", "must-walk.json"), json.dumps(payload, ensure_ascii=False) + "\n")
    os.symlink(outside_ref, os.path.join(ft, "_ref"))
    refp2, why2 = fulltest.write_must_walk_reference(ft, payload)
    chk(not refp2 and "软链接" in why2, "参考目录是软链接时还写或没报原因：" + repr((refp2, why2)))
    chk("2" * 40 not in open(os.path.join(outside_ref, "fulltest", "must-walk.json"), encoding="utf-8").read(), "参考目录是软链接时写进了外面")
    res = fulltest.verify_must_walk(ev, primary, root=ft, require_exists=True)
    chk(not res["ok"] and "软链接" in res["reasons"][0], "参考目录软链接没 fail-closed：" + repr(res))
    rc, out = run_check(head, primary)
    chk(rc != 0 and "软链接" in out, "cmd_check 对参考目录软链接没拦截：rc=%s out=%s" % (rc, out[-500:]))
    write(os.path.join(ev, "verdict"), skipped)
    rc, out = run_check(head)
    chk(rc == 0 and os.path.join(ft, "_ref") not in out, "参考目录是软链接时不带 --must-walk 的旧活被拦了：rc=%s out=%s" % (rc, out[-500:]))
    write(os.path.join(ev, "verdict"), verdict)
    os.unlink(os.path.join(ft, "_ref"))

    # ② 主检出（有 _tmp/factory 目录）：副本是对的也不回退，主清单不在照缺失 fail-closed；主清单在就用主清单
    chk(fulltest.write_must_walk_reference(ft, payload)[0] == refp, "重建参考目录副本失败")
    os.makedirs(os.path.join(ft, "_tmp", "factory"), exist_ok=True)
    res = fulltest.verify_must_walk(ev, primary, root=ft, require_exists=True, sha=head)
    chk(not res["ok"] and "已缺失" in res["reasons"][0], "主检出删了主清单却回退到副本：" + repr(res))
    rc, out = run_check(head, primary)
    chk(rc != 0 and "已缺失" in out and os.path.join(ft, "_ref") not in out, "cmd_check 在主检出回退到副本：rc=%s out=%s" % (rc, out[-500:]))
    # 副本的提交号对得上、verdict 写着跳过必走地图：主检出里有 _tmp/factory，绝不自动要求清单，也不回退
    write(os.path.join(ev, "verdict"), skipped)
    rc, out = run_check(head)
    chk(rc == 0 and os.path.join(ft, "_ref") not in out, "主检出里不要求清单的旧活被拦了：rc=%s out=%s" % (rc, out[-500:]))
    write(os.path.join(ev, "verdict"), verdict)
    write(primary, json.dumps(payload, ensure_ascii=False) + "\n")
    rc, out = run_check(head, primary)
    chk(rc == 0 and primary in out, "主清单在却没用主清单：rc=%s out=%s" % (rc, out[-500:]))
    os.unlink(primary)
    os.rmdir(os.path.dirname(primary)); os.rmdir(os.path.join(ft, "_tmp", "factory"))

    # 两处都删：fail-closed
    os.unlink(refp)
    res = fulltest.verify_must_walk(ev, primary, root=ft, require_exists=True, sha=head)
    chk(not res["ok"] and "已缺失" in res["reasons"][0], "两处都删没 fail-closed：" + repr(res))
    chk(git("-C", ft, "status", "--porcelain")[1] == "", "收尾后 git status 不干净")


def held_attempt_mark():
    """F2：driver-recover.log 是追加写的，fac held-recover 只把它的 tail -n 20 缩进两格抄进 recover.log、后面跟结果行；
    当次输出不足 20 行时那 20 行里还留着上一轮。替身子进程照 scripts/fac held-recover 分支那几行的写法落日志。"""
    steps, seen = [], []
    MARK1 = "--- held-recover attempt 1 2026-12-26T00:00:00Z ---\n"
    MARK2 = "--- held-recover attempt 2 2026-12-26T00:01:00Z ---\n"
    SSH255 = "ssh: connect to host fake port 22: Connection refused\r\nssh exited with code 255\n"
    SSH_TMO = "ssh: connect to host fake port 22: Connection timed out\n"

    def fake_popen(argv, **kw):
        row = placing.read_json_line(argv[-1]) or {}
        hlog = os.path.join(root, "_tmp", "factory", str(row.get("job")), "out-" + str(row.get("engine")), "driver-recover.log")
        text, rc = steps.pop(0)
        lines = placing._read_tail_text(hlog).splitlines() if os.path.isfile(hlog) else []
        seen.append(lines[-1] if lines else "")   # 起子进程这一刻 driver-recover.log 的最后一行：该是这次尝试的标记
        out = kw["stdout"]
        print("这件保留的占用：{}（{}）在 {}，自动再收一次（600 秒内）".format(row.get("job"), row.get("engine"), row.get("place")), file=out)
        out.flush()
        with open(hlog, "a", encoding="utf-8") as f:
            f.write(text)
        subprocess.run(["bash", "-c", 'tail -n 20 "$1" 2>/dev/null | sed "s/^/  /"', "_", hlog],
                       stdin=subprocess.DEVNULL, stdout=out)
        last = (placing._read_tail_text(hlog).splitlines() or [""])[-1]
        print("自动再收 600 秒内没返回" if rc == 124 else "自动再收没成（驱动退出 {}）：{}".format(rc, last), file=out)
        out.flush()
        return DoneProc(rc)

    def first_round(job, text, rc):   # 上一轮（第 1 次）留下的现场：标记、驱动输出、recover.log 里那一段
        outlog(job, MARK1 + text, "driver-recover.log")
        append(RECOVER_LOG,
               "这件保留的占用：{}（enga）在 远端甲，自动再收一次（600 秒内）\n".format(job)
               + "".join("  " + x + "\n" for x in (MARK1 + text).splitlines())
               + ("自动再收 600 秒内没返回\n" if rc == 124 else "自动再收没成（驱动退出 {}）：{}\n".format(rc, text.splitlines()[-1])))

    def audit_lines(job):
        return [x for x in placing._read_tail_text(RECOVER_LOG).splitlines() if "自动结案死租约" in x and ("活 " + job + "，") in x]

    class OnlyPopen:
        """只让 dispatch 看到替身 Popen；placing.lease_lock 里跑的 flock、替身自己跑的 tail 还用真的 subprocess。"""
        Popen = staticmethod(fake_popen)

        def __getattr__(self, k):
            return getattr(subprocess, k)

    real_sub = dispatch.subprocess
    dispatch.subprocess = OnlyPopen()
    try:
        # ① 第 1 次 rsync 23 → 第 2 次 ssh 退出 255（两次都不足 20 行，tail -n 20 同时带两轮）：最近一次不是 rsync 23，tries=2 也不结案
        first_round("mark23to255", RSYNC23, 23)
        lf, _row = lease("mark23to255", "审查", 1, extra={"tmo": 600})
        steps.append((SSH255, 255))
        sweep()
        chk(dispatch._RECOVER.get("lease") == lf, "到点的保留占用没起再收")
        sweep()
        chk(os.path.exists(lf), "第 2 次是 ssh 255，却拿第 1 次的 rsync 23 结了案")
        chk(not audit_lines("mark23to255"), "第 2 次是 ssh 255，结案审计却写了：" + " ".join(audit_lines("mark23to255")))
        # ② 第 1 次连接超时（124）→ 第 2 次 rsync 23（两次都不足 20 行）：最近一次命中 rsync 23，tries=2 结案并写审计
        first_round("mark124to23", SSH_TMO, 124)
        lf2, _row2 = lease("mark124to23", "审查", 1, extra={"tmo": 600})
        steps.append((RSYNC23, 23))
        sweep()
        sweep()
        chk(not os.path.exists(lf2), "第 2 次是 rsync 23，却被第 1 次的超时拖住没结案")
        al = audit_lines("mark124to23")
        chk(al and "rsync 退出 23" in al[-1] and "第 2 次" in al[-1], "结案审计缺活名或原因：" + " ".join(al))
        # ③ 当次输出够 20 行：tail -n 20 里本来就一行上一轮的都没有，只按当次判（不是 rsync 23，不结案）
        first_round("marklong", RSYNC23, 23)
        lf3, _row3 = lease("marklong", "审查", 1, extra={"tmo": 600})
        steps.append(("".join("第 %d 行：拉回中\n" % i for i in range(25)) + SSH255, 255))
        sweep()
        sweep()
        chk(os.path.exists(lf3), "当次输出够 20 行、不是 rsync 23，却结了案")
        chk(len(seen) == 3 and all(x.startswith("--- held-recover attempt 2 ") and x.endswith(" ---") for x in seen),
            "起再收子进程以前 driver-recover.log 末尾不是这次尝试的标记：" + repr(seen))
        # ④ recover.log 里没有这件的段（轮转、清过）：直接读 driver-recover.log 的末尾 20 行，也只认最后一道标记以后的
        for job, first, second in (("own23to255", RSYNC23, SSH255), ("own124to23", SSH_TMO, RSYNC23)):
            lfx, _r = lease(job, "审查", 2)
            outlog(job, MARK1 + first + MARK2 + second, "driver-recover.log")
            sweep()
            chk(os.path.exists(lfx) == (job == "own23to255"), "直读 driver-recover.log 没只认最近一次尝试：" + job)
        # 写标记：上一行没以换行结尾先补一个换行，标记自己占一行；活名带路径不写
        p = os.path.join(root, "_tmp", "factory", "marknl", "out-enga", "driver-recover.log")
        write(p, "上一轮最后一行没换行")
        line = placing.mark_held_attempt(root, "marknl", "enga", 2, now)
        chk(line == "--- held-recover attempt 2 " + time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now)) + " ---", "标记写法变了：" + repr(line))
        chk(open(p, encoding="utf-8").read() == "上一轮最后一行没换行\n" + line + "\n", "标记跟上一轮最后一行粘在一起了")
        # 这件活头一次再收、driver-recover.log 还没有：标记也要写进去（文件顺手建出来）
        p0 = os.path.join(root, "_tmp", "factory", "marknew", "out-enga", "driver-recover.log")
        line0 = placing.mark_held_attempt(root, "marknew", "enga", 1, now)
        chk(line0 == "--- held-recover attempt 1 " + time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now)) + " ---"
            and open(p0, encoding="utf-8").read() == line0 + "\n", "日志还没有时第一次尝试没写进标记：" + repr(line0))
        chk(placing.mark_held_attempt(root, "../" + "x", "enga", 3, now) == "" and placing.mark_held_attempt("", "j", "e", 3, now) == "", "活名不安全或没有项目根也写了标记")
        chk(placing._latest_attempt_segment("a\n" + line + "\nb\n  " + line + "\nc\n") == "  " + line + "\nc\n", "切片没取最后一条标记")
        chk(placing._latest_attempt_segment("a\n b\n") == "a\n b\n" and placing._latest_attempt_segment("") == "", "没有标记的文本没原样返回")
    finally:
        dispatch.subprocess = real_sub


results = []
only = [x for x in os.environ.get("FAC_SELFCHECK_HELD_ONLY", "").split(",") if x]   # 只为单跑点名用；不设就全跑
for name, fn in (("held-positive", held_positive), ("recover-inline", recover_inline), ("held-negative", held_negative),
                 ("fulltest-fallback", fulltest_fallback), ("held-attempt-mark", held_attempt_mark)):
    if only and name not in only:
        print(name + ":SKIP（FAC_SELFCHECK_HELD_ONLY 没点名）")
        continue
    try:
        fn()
    except Exception as e:
        print(name + ":FAIL:" + str(e))
        results.append(False)
    except BaseException:
        raise
    else:
        print(name + ":OK")
        results.append(True)
sys.exit(0 if all(results) else 1)
PYHELDFULL
rall=$?; o="$(cat "$T/heldfull.out")"
has "$o" held-positive:OK; r1=$?
has "$o" recover-inline:OK; r4=$?
has "$o" held-negative:OK; r2=$?
has "$o" fulltest-fallback:OK; r3=$?
has "$o" held-attempt-mark:OK; r5=$?
ok "held 死租约：无头且远端也不在自动结案（释放保留登记）；只读审查连续 rsync 23 自动结案（没标 idle 的连核数、内存一起放），只看最近一次拉回日志" "$r1"; [ "$r1" = 0 ] || { echo "$o"; echo "python rc=$rall"; }
ok "held 当轮结案：_RECOVER 的再收子进程刚以失败退出，当轮就结案死租约并写审计、清空 _RECOVER；本机工作树还在的不动" "$r4"; [ "$r4" = 0 ] || echo "$o"
ok "held 死租约安全线：本机工作树还在、作者仍可恢复、只读角色最近一次只是连接超时（哪怕更早那次错过 rsync 23）都绝不自动释放" "$r2"; [ "$r2" = 0 ] || echo "$o"
ok "fulltest must-walk：生成参考副本先写 info/exclude（普通仓、linked worktree 生成后 git status 干净）；只有要求了清单、主路径不在、又没有 _tmp/factory 的远端沙箱才回退 _ref 副本且 sha 要对得上，地图照常机核；旧活不受旧副本/软链接影响照旧 rc=0，主检出删主清单仍按缺失 fail-closed，副本是别的提交、两处全删或副本软链接严格 fail-closed" "$r3"; [ "$r3" = 0 ] || echo "$o"
ok "fulltest 远端原命令自检：远端沙箱没有 _tmp/factory、没带 --must-walk，工作树参考副本安全且提交号对得上就自动按它机核（写跳过必走地图行降 INCONCLUSIVE）；副本是别的提交、没记提交号、坏了、是软链接或参考目录是软链接都不自动要求清单，旧活照旧 rc=0；主检出里有 _tmp/factory 绝不自动要求" "$r3"; [ "$r3" = 0 ] || echo "$o"
ok "held 尝试标记：调度室起 fac held-recover 以前先往 driver-recover.log 追加一行尝试标记；生产日志格式（tail -n 20 缩进抄进 recover.log + 结果行）下只读角色只认最近一次拉回——rsync 23 → ssh 255 不结案也不写审计，超时 → rsync 23 结案并写审计，当次输出够 20 行只按当次判，直读 driver-recover.log 同样只认最后一道标记" "$r5"; [ "$r5" = 0 ] || echo "$o"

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
# 负向：不看标记 → 非 0 max 照派，红；不看进程死活 → 死进程的标记也拦，红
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

# ---------------------------------------------------------------------------
# PT1 巡检：全机单实例锁、L1 安全自愈、跨项目隔离叫醒、主人合并通知、30m/24h 去重与 dispatch 集成
# ---------------------------------------------------------------------------
# 单实例锁：另一个进程拿着 patrol/lock 时，--once --json 直接返回 skipped=true/reason=locked，不阻塞不重叠
PH="$T/pat_lock_home"; mkdir -p "$PH/patrol"
cat > "$T/holdlock.py" <<'E'
import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDWR | os.O_CREAT, 0o600)
fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
open(sys.argv[2], "w").write("1")
time.sleep(30)
E
rm -f "$T/pat_locked"
python3 "$T/holdlock.py" "$PH/patrol/lock" "$T/pat_locked" &
LHPID=$!
waitfor '[ -f "$T/pat_locked" ]' 100
FAC_HOME="$PH" python3 "$H/scripts/patrol.py" --once --json > "$T/pat_lock.json" 2> "$T/pat_lock.err"; r1=$?
kill "$LHPID" 2>/dev/null; wait "$LHPID" 2>/dev/null; rm -f "$T/pat_locked"
python3 - "$T/pat_lock.json" <<'E'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("skipped") is True and d.get("reason") == "locked", d
E
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "巡检：单实例锁被占时 --once --json 直接返回 skipped=true reason=locked（不阻塞不重叠执行）" $?

# 跨项目夹具：projA 有旧阻塞、无人接听、已合 ready 残留、旧 suspended、死租约、远程 held、安全拦截突发、6 件合入；
# projB 正常。项目 git 仓库有真实分支，用来核对巡检绝不动分支或业务文件
SH="$T/pat_home"; PA="$T/patA"; PB="$T/patB"
python3 - "$SH" "$PA" "$PB" <<'E'
import json, os, subprocess, sys, time
sh, pa, pb = sys.argv[1:4]
now = time.time()
for r in (pa, pb):
    for d in (".factory/queue", ".factory/pump", "_tmp/factory", "leases"):
        os.makedirs(os.path.join(sh, d) if d == "leases" else os.path.join(r, d), exist_ok=True)
os.makedirs(os.path.join(sh, "dispatch"), exist_ok=True)
open(os.path.join(sh, "dispatch", "projects"), "w").write(pa + "\n" + pb + "\n")
def git(args):
    subprocess.run(["git", "-C", pa] + args, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
git(["init", "-q"])
open(os.path.join(pa, "a.txt"), "w").write("base\n")
git(["add", "a.txt"]); git(["commit", "-qm", "init"]); git(["checkout", "-qb", "side"])
open(os.path.join(pa, "a.txt"), "w").write("side\n")
git(["commit", "-qam", "side"])
# projA：旧排队活 + 已合 ready 残留（x-reacc 对应原活已合且工作树不存在）+ 正常保留项 keepme
oldb = os.path.join(pa, ".factory", "queue", "oldjob", "brief.md")
os.makedirs(os.path.dirname(oldb), exist_ok=True); open(oldb, "w").write("# old\n")
os.utime(oldb, (now - 3600, now - 3600))
open(os.path.join(pa, ".factory", "queue", "ready.tsv"), "w").write(
    "%d\tx-reacc\n%d\tkeepme\n" % (now, now))
open(os.path.join(pa, "_tmp", "factory", "landed.tsv"), "w").write(
    "%s\tv1\tfactory-x\t0\n" % time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now - 1500)) +
    "".join("%s\tv1\tfactory-y%d\t0\n" % (time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now - 1400 + i)), i) for i in range(5)))
open(os.path.join(pa, "_tmp", "factory", "last-sweep"), "w").write("%d\n" % int(now - 2000))
json.dump({"suspended": {"gonejob": {"reason": "旧的"}, "oldjob": {"reason": "闸门拦下"}}},
          open(os.path.join(pa, ".factory", "pump", "state.json"), "w"), ensure_ascii=False)
open(os.path.join(pa, ".factory", "pump", "events.jsonl"), "w").write(
    json.dumps({"id": 1, "t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now - 3600)),
                "job": "evjob", "reason": "闸门拦下", "action": "看"}, ensure_ascii=False) + "\n")
with open(os.path.join(pa, "_tmp", "factory", "blocked.tsv"), "w") as f:
    for i in range(3):
        f.write("%s\t脱敏\tj%d\n" % (time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now - 10 - i)), i))
deadpid = 999999
while True:
    try:
        os.kill(deadpid, 0)
    except ProcessLookupError:
        break
    except PermissionError:
        pass
    deadpid -= 1
row = {"kind": "worker", "cpu": 1, "mem": 1, "pid": deadpid, "proc_start": "x", "ts": now,
       "job": "dj", "engine": "enga", "role": "作者", "project": "patA", "place": "本机",
       "place_type": "local", "conn": "", "group": ""}
open(os.path.join(sh, "leases", "local__patA__dj-enga"), "w").write(json.dumps(row) + "\n")
row2 = dict(row, place_type="host", conn="remote-host", held="网络失败待恢复", project="patA", job="rj")
open(os.path.join(sh, "leases", "remote__patA__rj-enga"), "w").write(json.dumps(row2) + "\n")
E
PA_HEAD0="$(git -C "$PA" rev-parse HEAD)"; PA_BR0="$(git -C "$PA" branch --show-current)"; PA_TXT0="$(cat "$PA/a.txt")"
cat > "$T/pat_notify.sh" <<'E'
#!/bin/sh
printf 'call\n' >> "$PAT_NOTIFY_LOG"
cat > "$PAT_ALERT_TEXT"
E
chmod +x "$T/pat_notify.sh"
FAC_HOME="$SH" FAC_NOTIFY_CMD="$T/pat_notify.sh" PAT_NOTIFY_LOG="$T/pat_notify.log" PAT_ALERT_TEXT="$T/pat_alert.txt" \
  python3 "$H/scripts/patrol.py" --once --json > "$T/pat1.json" 2> "$T/pat1.err"; r1=$?
# L1 自愈 + 边界保留 + 项目 git 零改动
python3 - "$SH" "$PA" "$T/pat1.json" "$T/pat_alert.txt" "$T/pat_notify.log" "$PA_HEAD0" "$PA_BR0" "$PA_TXT0" <<'E'
import json, os, subprocess, sys
sh, pa, resf, alertf, notifyf, head0, br0, txt0 = sys.argv[1:9]
d = json.load(open(resf, encoding="utf-8"))
assert d["schema"] == 1 and all(k in d for k in ("schema", "ts", "cycle_id", "global", "projects", "alerts", "healed", "pending_issues")), d
assert d["cycle_id"] and isinstance(d["global"], dict) and isinstance(d["projects"], dict)
alerts = d["alerts"]
kinds = {(a["scope"], a.get("project"), a["kind"]) for a in alerts}
assert ("project", "patA", "stuck") in kinds, kinds
assert ("project", "patA", "unattended") in kinds, kinds
assert ("project", "patA", "security_burst") in kinds, kinds
assert ("project", "patA", "sweep_due") in kinds, kinds
assert not any(a.get("project") == "patB" for a in alerts), alerts
healed = {h["kind"] for h in d["healed"]}
assert {"dead_lease", "stale_ready", "stale_suspended"} <= healed, healed
assert not os.path.exists(os.path.join(sh, "leases", "local__patA__dj-enga"))
assert os.path.exists(os.path.join(sh, "leases", "remote__patA__rj-enga"))
ready = open(os.path.join(pa, ".factory", "queue", "ready.tsv"), encoding="utf-8").read()
assert "x-reacc" not in ready and "keepme" in ready, ready
st = json.load(open(os.path.join(pa, ".factory", "pump", "state.json"), encoding="utf-8"))
assert "gonejob" not in st.get("suspended", {}) and "oldjob" in st.get("suspended", {}), st
assert subprocess.check_output(["git", "-C", pa, "rev-parse", "HEAD"], text=True).strip() == head0
assert subprocess.check_output(["git", "-C", pa, "branch", "--show-current"], text=True).strip() == br0
assert open(os.path.join(pa, "a.txt")).read().strip() == txt0.strip()
log = open(os.path.join(sh, "patrol", "patrol.jsonl"), encoding="utf-8").read()
assert "dead_lease" in log and "stale_ready" in log
alertsj = json.load(open(os.path.join(sh, "patrol", "alerts.json"), encoding="utf-8"))
assert alertsj["schema"] == 1 and "alerts" in alertsj and "healed" in alertsj and "projects" in alertsj and "global" in alertsj and "pending_issues" in alertsj
assert len(open(notifyf, encoding="utf-8").read().splitlines()) == 1
assert "patA" in open(alertf, encoding="utf-8").read()
ev_a = open(os.path.join(pa, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
assert "巡检阻塞" in ev_a
open(os.path.join(pa, ".factory", "pump", "ev_count"), "w").write(str(ev_a.count("巡检阻塞")))
E
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "巡检：L1 自愈清已合 ready.tsv 残留/队列外 suspended/死租约，远程 held 完整保留，项目 git 分支与业务文件零改动，alerts.json 契约字段齐" $?; [ $? = 0 ] || cat "$T/pat1.err"
python3 - "$SH" "$PA" "$PB" "$T/pat1.json" <<'E'
import json, os, sys
sh, pa, pb, resf = sys.argv[1:5]
d = json.load(open(resf, encoding="utf-8"))
ev_a = open(os.path.join(pa, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
n = ev_a.count("巡检阻塞")
want = len([a for a in d["alerts"] if a.get("scope") == "project" and a.get("project") == "patA"])
assert want >= 3 and n >= want, (n, want)
pb_ev = os.path.join(pb, ".factory", "pump", "events.jsonl")
assert (not os.path.exists(pb_ev)) or open(pb_ev, encoding="utf-8").read() == ""
E
r1=$?
[ "$r1" = 0 ]; ok "巡检：projA 的 events.jsonl 收到 巡检阻塞，projB 的 events.jsonl 0 写入（绝不串项目）" $?

# 第二轮（30 分钟冷却期内）：不再发通知、不重复写 events.jsonl、sweep_due 24h 内不重复产生
FAC_HOME="$SH" FAC_NOTIFY_CMD="$T/pat_notify.sh" PAT_NOTIFY_LOG="$T/pat_notify.log" PAT_ALERT_TEXT="$T/pat_alert.txt" \
  python3 "$H/scripts/patrol.py" --once --json > "$T/pat2.json" 2> "$T/pat2.err"; r1=$?
python3 - "$SH" "$PA" "$T/pat2.json" "$T/pat_notify.log" <<'E'
import json, os, sys
sh, pa, resf, notifyf = sys.argv[1:5]
d = json.load(open(resf, encoding="utf-8"))
assert d["healed"] == [], d["healed"]
assert not any(a.get("kind") == "sweep_due" for a in d["alerts"]), d["alerts"]
ev_a = open(pa + "/.factory/pump/events.jsonl", encoding="utf-8").read()
before = int(open(pa + "/.factory/pump/ev_count", encoding="utf-8").read())
assert ev_a.count("巡检阻塞") == before, (ev_a.count("巡检阻塞"), before)
assert len(open(notifyf, encoding="utf-8").read().splitlines()) == 1
assert not os.path.exists(pa + "/.factory/pump/events.jsonl") or "巡检阻塞" in ev_a
E
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "巡检：30 分钟冷却期内第二轮不重复发 FAC_NOTIFY_CMD 通知、不重复写 events.jsonl；sweep_due 24h 内去重" $?; [ $? = 0 ] || cat "$T/pat2.err"

# 双项目同时告警：同一轮 FAC_NOTIFY_CMD 只调 1 次，摘要按项目分组包含两个项目
DHP="$T/pat_dual_home"; DPA="$T/patDualA"; DPB="$T/patDualB"
python3 - "$DHP" "$DPA" "$DPB" <<'E'
import os, sys, time
sh, pa, pb = sys.argv[1:4]
now = time.time()
os.makedirs(os.path.join(sh, "dispatch"), exist_ok=True)
open(os.path.join(sh, "dispatch", "projects"), "w").write(pa + "\n" + pb + "\n")
for r in (pa, pb):
    b = os.path.join(r, ".factory", "queue", "j1", "brief.md")
    os.makedirs(os.path.dirname(b), exist_ok=True); open(b, "w").write("# x\n")
    os.utime(b, (now - 3600, now - 3600))
    os.makedirs(os.path.join(r, ".factory", "pump"), exist_ok=True)
E
FAC_HOME="$DHP" FAC_NOTIFY_CMD="$T/pat_notify.sh" PAT_NOTIFY_LOG="$T/pat_dual.log" PAT_ALERT_TEXT="$T/pat_dual.txt" \
  python3 "$H/scripts/patrol.py" --once --json > "$T/pat_dual.json" 2> "$T/pat_dual.err"; r1=$?
FAC_HOME="$DHP" FAC_NOTIFY_CMD="$T/pat_notify.sh" PAT_NOTIFY_LOG="$T/pat_dual.log" PAT_ALERT_TEXT="$T/pat_dual.txt" \
  python3 "$H/scripts/patrol.py" --once --json > "$T/pat_dual2.json" 2> "$T/pat_dual2.err"; r3=$?
python3 - "$DHP" "$DPA" "$DPB" "$T/pat_dual.log" "$T/pat_dual.txt" <<'E'
import os, sys
sh, pa, pb, logf, txtf = sys.argv[1:6]
lines = open(logf, encoding="utf-8").read().splitlines()
assert len(lines) == 1, lines
txt = open(txtf, encoding="utf-8").read()
assert "patDualA" in txt and "patDualB" in txt, txt
for r in (pa, pb):
    ev = open(os.path.join(r, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "巡检阻塞" in ev, (r, ev)
E
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "巡检：双项目同时告警合并成 1 条摘要，FAC_NOTIFY_CMD 仅调用 1 次（防轰炸），各自只叫醒自己项目" $?; [ $? = 0 ] || { cat "$T/pat_dual.err"; cat "$T/pat_dual2.err"; }

# 回收：项目根路径里带 /factory/（真安装路径 …/skills/factory/_tmp/factory/… 就是这样）、主线是 beta（项目 .factory/config 写 FAC_BASE=beta）的项目，--fix 也要认得：
# 已合 origin/beta、干净、超龄（含忽略文件 _tmp/cache）的工作树收；脏的、没合入的、没超龄的、软链接的都留；
# 超龄超大的 raw.ndjson 收（stdout.txt/usage.json/两个 .tsv 原样留着），running/ 和队列里那几件的同名 raw.ndjson 一个都不许动
# 后两件是上一轮验收抓到的两处：活名按 "factory" 字符串取段会错（路径里本来就有 factory），_base_branch 不看项目 FAC_BASE 会退回 main
RCH="$T/pat_recl_home"; RCP="$T/pf/factory/proj"; mkdir -p "$RCH/dispatch" "$RCH/patrol"
PD="$(pwd)"; git init -q --bare "$T/precl.git"; git clone -q "$T/precl.git" "$RCP" 2>/dev/null; cd "$RCP" || exit 2
echo a > a.txt; echo _tmp/ > .gitignore; git add -A; git commit -qm init; git checkout -qb beta; git push -q origin HEAD:beta; git fetch -q
mkdir -p .factory; printf 'FAC_BASE=beta\n' > .factory/config
printf '%s\n' "$RCP" > "$RCH/dispatch/projects"
git worktree add -q -b factory/wt-old "$RCP/_tmp/wt-old" origin/beta; mkdir -p _tmp/wt-old/_tmp; echo cache > _tmp/wt-old/_tmp/cache
git worktree add -q -b factory/wt-dirty "$RCP/_tmp/wt-dirty" origin/beta; echo 改 > _tmp/wt-dirty/a.txt
git worktree add -q -b factory/wt-unmerged "$RCP/_tmp/wt-unmerged" origin/beta; echo 新 > _tmp/wt-unmerged/new.txt; git -C _tmp/wt-unmerged add -A; git -C _tmp/wt-unmerged commit -qm 新
git worktree add -q -b factory/wt-fresh "$RCP/_tmp/wt-fresh" origin/beta; touch_rel 0 _tmp/wt-fresh   # 没超龄：年龄钉死在 0
# F1 squash 正回归：分支和主线各自提交完全相同内容，不是祖先关系，但 merge-tree 合出的树与 origin/beta 相同
git worktree add -q -b factory/wt-squash "$RCP/_tmp/wt-squash" origin/beta
echo squash > _tmp/wt-squash/sq.txt; git -C _tmp/wt-squash add sq.txt; git -C _tmp/wt-squash commit -qm 分支加sq
echo squash > sq.txt; git add sq.txt; git commit -qm 主线压合sq; git push -q origin HEAD:beta; git fetch -q
sq_sha="$(git -C _tmp/wt-squash rev-parse HEAD)"
git -C "$RCP" merge-base --is-ancestor "$sq_sha" origin/beta && sq_anc=1 || sq_anc=0
[ "$sq_anc" = 0 ] && [ "$(git -C "$RCP" merge-tree --write-tree origin/beta "$sq_sha")" = "$(git -C "$RCP" rev-parse 'origin/beta^{tree}')" ]; r_sq_setup=$?
# F2 负回归：仓库配置隐藏未跟踪文件；该超龄已合工作树必须保留，local-notes.txt 完好
git worktree add -q -b factory/wt-hidden "$RCP/_tmp/wt-hidden" origin/beta; echo 'hidden local notes' > _tmp/wt-hidden/local-notes.txt
git config status.showUntrackedFiles no
# F2 负回归：git status 非 0 且 stdout 为空（损坏索引）；该超龄已合工作树必须保留，local-notes.txt 完好
git worktree add -q -b factory/wt-badidx "$RCP/_tmp/wt-badidx" origin/beta; echo 'badidx local notes' > _tmp/wt-badidx/local-notes.txt
badidx="$(git -C _tmp/wt-badidx rev-parse --git-path index)"; case "$badidx" in /*) ;; *) badidx="_tmp/wt-badidx/$badidx";; esac
printf 'broken index' > "$badidx"
badidx_out="$(git -C _tmp/wt-badidx status --porcelain --untracked-files=all 2>/dev/null)"; badidx_rc=$?
[ "$badidx_rc" != 0 ] && [ -z "$badidx_out" ]; r_bad_setup=$?
mkdir -p "$T/pf/factory/outside"; echo 外 > "$T/pf/factory/outside/keep.txt"; ln -s "$T/pf/factory/outside" _tmp/wt-link
touch_rel -172800 _tmp/wt-old _tmp/wt-dirty _tmp/wt-unmerged _tmp/wt-squash _tmp/wt-hidden _tmp/wt-badidx
RF="$RCP/_tmp/factory"; mkdir -p "$RF/running" .factory/queue/qjob
python3 - "$RF" .factory/queue/qjob/brief.md <<'E'
import os, sys
rf, qbrief = sys.argv[1:3]
for job in ("deadjob", "runjob", "qjob", "youngjob"):
    d = os.path.join(rf, job, "out-enga"); os.makedirs(d, exist_ok=True)
    open(os.path.join(d, "raw.ndjson"), "w").write("x" * 1300000)
d = os.path.join(rf, "smalljob", "out-enga"); os.makedirs(d, exist_ok=True)
open(os.path.join(d, "raw.ndjson"), "w").write("小" * 10)
open(os.path.join(rf, "deadjob", "out-enga", "stdout.txt"), "w").write("报告\n")
open(os.path.join(rf, "deadjob", "out-enga", "usage.json"), "w").write('{"tokens":1}\n')
open(os.path.join(rf, "landed.tsv"), "w").write("2026-01-01T00:00:00Z\tv1\tfactory-x\t0\n")
open(os.path.join(rf, "blocked.tsv"), "w").write("2026-01-01T00:00:00Z\t脱敏\tj1\n")
open(os.path.join(rf, "running", "runjob"), "w").write("12345\n")
open(qbrief, "w").write("# 队列里的活\n")
E
touch_rel -700000 "$RF/deadjob/out-enga/raw.ndjson" "$RF/runjob/out-enga/raw.ndjson" "$RF/qjob/out-enga/raw.ndjson" "$RF/smalljob/out-enga/raw.ndjson"
RECL() { ( export FAC_HOME="$RCH" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD=; python3 "$H/scripts/patrol.py" --once --json "$@" > "$T/recl.json" 2> "$T/recl.err" ); }
RECL --no-fix; r1=$?
python3 - "$RCP" "$RF" "$T/recl.json" <<'E'
import json, os, sys
rcp, rf, f = sys.argv[1:4]
d = json.load(open(f, encoding="utf-8"))
kinds = {h["kind"] for h in (d.get("healed") or [])}
assert "stale_worktree" not in kinds and "stale_raw_log" not in kinds, kinds
for p in ("_tmp/wt-old", "_tmp/wt-dirty", "_tmp/wt-unmerged", "_tmp/wt-fresh", "_tmp/wt-squash", "_tmp/wt-hidden", "_tmp/wt-badidx"):
    assert os.path.isdir(os.path.join(rcp, p)), p
for p, want in (("_tmp/wt-hidden/local-notes.txt", "hidden local notes\n"), ("_tmp/wt-badidx/local-notes.txt", "badidx local notes\n")):
    assert open(os.path.join(rcp, p), encoding="utf-8").read() == want, p
assert os.path.islink(os.path.join(rcp, "_tmp/wt-link"))
for p in ("deadjob/out-enga/raw.ndjson", "runjob/out-enga/raw.ndjson", "qjob/out-enga/raw.ndjson",
          "youngjob/out-enga/raw.ndjson", "smalljob/out-enga/raw.ndjson", "landed.tsv", "blocked.tsv"):
    assert os.path.exists(os.path.join(rf, p)), p
E
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "巡检回收 --no-fix：不动工作树与 raw.ndjson，healed 不含回收项（FAC_BASE=beta、路径含 /factory/）" $?; [ $? = 0 ] || cat "$T/recl.err"
RECL --fix; r1=$?
python3 - "$RCP" "$RF" "$T/recl.json" "$T/pf/factory/outside" <<'E'
import json, os, subprocess, sys
rcp, rf, f, outside = sys.argv[1:5]
d = json.load(open(f, encoding="utf-8"))
healed = d.get("healed") or []
wts = [h for h in healed if h["kind"] == "stale_worktree"]
raws = [h for h in healed if h["kind"] == "stale_raw_log"]
assert any(str(h.get("path") or "").endswith("/_tmp/wt-old") for h in wts), wts
assert any(str(h.get("path") or "").endswith("/_tmp/wt-squash") for h in wts), wts   # F1 squash 合入也要认
assert any(str(h.get("path") or "").endswith("/deadjob/out-enga/raw.ndjson") for h in raws), raws
assert not os.path.exists(os.path.join(rcp, "_tmp/wt-old")), "已合 origin/beta 的超龄干净工作树该收掉"
assert not subprocess.check_output(["git", "-C", rcp, "branch", "--list", "factory/wt-old"], text=True).strip()
assert not os.path.exists(os.path.join(rcp, "_tmp/wt-squash")), "squash 合入的超龄干净工作树该收掉"
assert not subprocess.check_output(["git", "-C", rcp, "branch", "--list", "factory/wt-squash"], text=True).strip()
for p in ("_tmp/wt-dirty", "_tmp/wt-unmerged", "_tmp/wt-fresh"):   # 脏的、没合的、没超龄的留
    assert os.path.isdir(os.path.join(rcp, p)), p
for d in ("_tmp/wt-hidden", "_tmp/wt-badidx"):   # F2 隐藏未跟踪/status 非 0：fail-closed 保留
    assert os.path.isdir(os.path.join(rcp, d)), d
for p, want in (("_tmp/wt-hidden/local-notes.txt", "hidden local notes\n"), ("_tmp/wt-badidx/local-notes.txt", "badidx local notes\n")):
    assert open(os.path.join(rcp, p), encoding="utf-8").read() == want, p
assert os.path.islink(os.path.join(rcp, "_tmp/wt-link")), "软链接工作树不许动"
assert os.path.exists(os.path.join(outside, "keep.txt")), "软链接指向的外面目录不许动"
assert not os.path.exists(os.path.join(rf, "deadjob/out-enga/raw.ndjson")), "没在跑的超龄超大 raw.ndjson 该收"
for job in ("runjob", "qjob", "youngjob"):   # running/、队列里的、没超龄的一个字节都不许少
    p = os.path.join(rf, job, "out-enga", "raw.ndjson")
    assert os.path.getsize(p) == 1300000, (p, os.path.getsize(p))
p = os.path.join(rf, "smalljob/out-enga/raw.ndjson")
assert os.path.getsize(p) == len("小".encode("utf-8")) * 10, (p, os.path.getsize(p))   # 体积不够大也留
for p in ("deadjob/out-enga/stdout.txt", "deadjob/out-enga/usage.json", "landed.tsv", "blocked.tsv"):
    assert os.path.exists(os.path.join(rf, p)), p
assert open(os.path.join(rf, "landed.tsv"), encoding="utf-8").read() == "2026-01-01T00:00:00Z\tv1\tfactory-x\t0\n"
E
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r_sq_setup" = 0 ] && [ "$r_bad_setup" = 0 ]; ok "巡检回收 --fix：认项目 FAC_BASE=beta，收已合 origin/beta 的超龄干净工作树（带忽略文件）与 squash 合入的，收没在跑的超龄超大 raw.ndjson；脏的/没合的/没超龄的/软链接的留，隐藏未跟踪（status.showUntrackedFiles=no）与 git status 非 0 的 fail-closed 保留且 local-notes.txt 完好，running/ 与队列里的（路径含 /factory/）完好，stdout/usage/台账原样" $?; [ $? = 0 ] || cat "$T/recl.err"
cd "$PD" || exit 2

# dispatch 同进程 patrol_tick：按间隔节流触发；巡检抛错只警告一次，不中断 one_round 派活
python3 - "$H/scripts" "$T/pat_tick_home" <<'E'
import io, os, sys, contextlib
sys.path.insert(0, sys.argv[1])
os.environ["FAC_HOME"] = sys.argv[2]
os.environ["FAC_PATROL_INTERVAL_S"] = "5"
os.environ["FAC_PATROL"] = "on"
import dispatch, patrol
calls = []
def boom(**kw):
    calls.append(kw)
    raise RuntimeError("patrol boom")
patrol.run_cycle = boom
dispatch._PATROL_LAST.clear(); dispatch._PATROL_LAST.update({"home": None, "ts": None})
dispatch._PATROL_WARNED.clear(); dispatch._PATROL_WARNED.update({"home": None})
err = io.StringIO()
with contextlib.redirect_stderr(err):
    dispatch.patrol_tick([], {}, now=100.0)
    dispatch.patrol_tick([], {}, now=101.0)
    dispatch.patrol_tick([], {}, now=106.0)
assert len(calls) == 2, calls
assert err.getvalue().count("巡检出错") == 1, err.getvalue()
pa = os.path.join(sys.argv[2], "proj")
os.makedirs(os.path.join(pa, ".factory", "queue", "j1"), exist_ok=True)
open(os.path.join(pa, ".factory", "queue", "j1", "brief.md"), "w").write("# x\n")
dispatch.project_busy = lambda r: True
dispatch.cpu_from_leases = lambda n: 0.0
dispatch.recover_due_held = lambda *a, **k: ""
seq = []
left = [1]
def step(root, maxn):
    seq.append(os.path.basename(root))
    got = ["j1"] if left[0] else []
    left[0] = 0
    return {"launched": got, "waiting": [], "cpu": 1.0, "stop": ""}
dispatch.run_step = step
launched, steps = dispatch.one_round([pa], {}, {}, "", False)
assert launched == 1 and steps >= 1 and seq and seq[0] == "proj", (launched, steps, seq)
E
r1=$?
[ "$r1" = 0 ]; ok "dispatch：patrol_tick 同进程按 FAC_PATROL_INTERVAL_S 节流触发，巡检抛错只警告一次且不中断 one_round 派活" $?

# dispatch status：有高优巡检告警或待处理 issue 时文本顶部单行摘要（--json 带 patrol 字段），无告警零噪音
S3H="$T/pat_status_home"; mkdir -p "$S3H/patrol"
python3 - "$S3H" <<'E'
import json, os, sys
sh = sys.argv[1]
doc = {"schema": 1, "ts": 1700000000, "cycle_id": "cyc-x", "global": {}, "projects": {},
       "alerts": [{"scope": "project", "project": "pA", "level": "high", "kind": "unattended",
                   "id": "unattended", "title": "无人接听", "message": "pA 无人接听"}],
       "healed": [], "pending_issues": 2}
open(os.path.join(sh, "patrol", "alerts.json"), "w").write(json.dumps(doc, ensure_ascii=False))
E
FAC_HOME="$S3H" python3 "$DPY" status > "$T/pat_status.out" 2>&1; r1=$?
FAC_HOME="$S3H" python3 "$DPY" status --json > "$T/pat_status.json" 2>&1; r2=$?
python3 - "$T/pat_status.out" "$T/pat_status.json" <<'E'
import json, sys
txt = open(sys.argv[1], encoding="utf-8").read().splitlines()
hits = [l for l in txt if "【巡检】" in l]
assert len(hits) == 1, txt
assert "高优 1 条" in hits[0] and "待处理工厂问题 2 条" in hits[0], hits[0]
assert "pA 无人接听" in hits[0] and "unattended" not in hits[0], hits[0]
d = json.load(open(sys.argv[2], encoding="utf-8"))
p = d.get("patrol")
assert isinstance(p, dict) and p.get("high") == 1 and p.get("pending_issues") == 2 and p.get("summary"), p
assert "pA 无人接听" in p.get("summary") and "unattended" not in p.get("summary"), p
E
r3=$?
python3 - "$S3H" <<'E'
import json, os, sys
sh = sys.argv[1]
doc = {"schema": 1, "ts": 1700000000, "cycle_id": "cyc-x", "global": {}, "projects": {},
       "alerts": [{"scope": "project", "project": "pA", "level": "high", "kind": "stuck",
                   "id": "j1", "message": "pA 的任务 j1 挂起"}],
       "healed": [], "pending_issues": 0}
open(os.path.join(sh, "patrol", "alerts.json"), "w").write(json.dumps(doc, ensure_ascii=False))
E
FAC_HOME="$S3H" python3 "$DPY" status > "$T/pat_status_fb.out" 2>&1; r7=$?
grep -q '【巡检】' "$T/pat_status_fb.out" && grep -q 'pA stuck' "$T/pat_status_fb.out"; r8=$?
rm -f "$S3H/patrol/alerts.json"
FAC_HOME="$S3H" python3 "$DPY" status > "$T/pat_status0.out" 2>&1; r4=$?
FAC_HOME="$S3H" python3 "$DPY" status --json > "$T/pat_status0.json" 2>&1; r5=$?
python3 - "$T/pat_status0.out" "$T/pat_status0.json" <<'E'
import json, sys
txt = open(sys.argv[1], encoding="utf-8").read()
assert "【巡检】" not in txt, txt
d = json.load(open(sys.argv[2], encoding="utf-8"))
p = d.get("patrol") or {}
assert p.get("high") == 0 and p.get("pending_issues") == 0 and not p.get("summary"), p
E
r6=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && [ "$r4" = 0 ] && [ "$r5" = 0 ] && [ "$r6" = 0 ] && [ "$r7" = 0 ] && [ "$r8" = 0 ]; ok "dispatch status：有高优告警时文本顶部单行【巡检】摘要（优先中文 title，无 title 回退 kind）、--json 带 patrol 字段；无告警时文本零噪音、patrol 为空" $?

# PT4 巡检防自激雪球：自产的 巡检阻塞 / 空闲的 队列空了 / state=merged 不算真实未读，连续 3 轮不雪球；
# 仅含 队列空了 的空闲项目不误报 stuck/unattended；真实未读的 要返工/闸门拦下 超过阈值照常报 stuck 与 unattended
P4H="$T/pat4_home"; P4RH="$T/pat4_real_home"; P4SNOW="$T/pat4_snow"; P4IDLE="$T/pat4_idle"; P4REAL="$T/pat4_real"
mkdir -p "$P4H/dispatch" "$P4H/patrol" "$P4RH/dispatch" "$P4RH/patrol"
printf '%s\n%s\n' "$P4SNOW" "$P4IDLE" > "$P4H/dispatch/projects"
printf '%s\n' "$P4REAL" > "$P4RH/dispatch/projects"
for r in "$P4SNOW" "$P4IDLE" "$P4REAL"; do mkdir -p "$r/.factory/pump" "$r/.factory/queue"; done
python3 - "$P4SNOW" "$P4IDLE" "$P4REAL" <<'E'
import json, os, sys, time
snow, idle, real = sys.argv[1:4]
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def put(root, rows):
    with open(os.path.join(root, ".factory", "pump", "events.jsonl"), "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
put(snow, [
    {"id": 1, "t": iso(now - 3600), "job": "evjob", "reason": "巡检阻塞", "action": "巡检写的提醒"},
    {"id": 2, "t": iso(now - 3600), "job": "", "reason": "巡检阻塞", "action": "巡检写的项目提醒"},
    {"id": 3, "t": iso(now - 3600), "job": "mergedjob", "reason": "要返工", "action": "旧事件", "state": "merged"},
])
put(idle, [
    {"id": 1, "t": iso(now - 3600), "job": "", "reason": "队列空了", "action": "资源空着但没活可派"},
])
put(real, [
    {"id": 1, "t": iso(now - 3600), "job": "rwjob", "reason": "要返工", "action": "改完再来"},
    {"id": 2, "t": iso(now - 3600), "job": "", "reason": "闸门拦下", "action": "看任务书"},
])
E
r1=0
for round_i in 1 2 3; do
  FAC_HOME="$P4H" FAC_PATROL_STUCK_MIN=0 FAC_PATROL_UNATTENDED_MIN=0 FAC_PATROL_WAKE_COOLDOWN_S=0 \
    python3 "$H/scripts/patrol.py" --once --json > "$T/pat4_snow_$round_i.json" 2> "$T/pat4_snow_$round_i.err" || r1=1
  python3 - "$T/pat4_snow_$round_i.json" "$P4SNOW" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
snow = sys.argv[2]
alerts = [a for a in (d.get("alerts") or []) if a.get("project") == "pat4_snow"]
assert not [a for a in alerts if a.get("kind") == "stuck"], alerts
assert not [a for a in alerts if a.get("kind") == "unattended"], alerts
ev = open(os.path.join(snow, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
assert ev.count("巡检阻塞") == 2, ev
E
  [ $? = 0 ] || r1=1
  [ "$round_i" = 3 ] || sleep 1.1
done
FAC_HOME="$P4H" FAC_PATROL_STUCK_MIN=0 FAC_PATROL_UNATTENDED_MIN=0 FAC_PATROL_WAKE_COOLDOWN_S=0 \
  python3 "$H/scripts/patrol.py" --once --json > "$T/pat4_idle.json" 2> "$T/pat4_idle.err"; r2=$?
python3 - "$T/pat4_idle.json" "$P4IDLE" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
alerts = [a for a in (d.get("alerts") or []) if a.get("project") == "pat4_idle"]
assert not [a for a in alerts if a.get("kind") in ("stuck", "unattended")], alerts
ev = open(os.path.join(sys.argv[2], ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
assert "巡检阻塞" not in ev, ev
E
r3=$?
FAC_HOME="$P4RH" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json > "$T/pat4_real.json" 2> "$T/pat4_real.err"; r4=$?
python3 - "$T/pat4_real.json" <<'E'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
alerts = [a for a in (d.get("alerts") or []) if a.get("project") == "pat4_real"]
kinds = {a.get("kind") for a in alerts}
assert "stuck" in kinds and "unattended" in kinds, (kinds, alerts)
stuck_ids = {a.get("id") for a in alerts if a.get("kind") == "stuck"}
assert "rwjob" in stuck_ids and "event-2" in stuck_ids, (stuck_ids, alerts)
E
r5=$?
[ "$r1$r2$r3$r4$r5" = 00000 ]; ok "巡检：自产 巡检阻塞 / 队列空了 / state=merged 不算真实未读——连续 3 轮不雪球、空闲项目不误报 stuck/unattended；真实未读 要返工/闸门拦下 照常报" $?

# ---------------------------------------------------------------------------
# PT1 返工回归（F1～F5）：引擎并集、持锁重读并发写回、告警契约字段、通知失败不记冷却/桌面降级、--fix 单实例拉起
# ---------------------------------------------------------------------------
# --- F1：_engines() 并集口径对齐（home/engines ∪ scripts/engines，同名去重，和 quota.list_engines()/fac engines() 同口径）；
#     home 有已冷却 myeng 且仓库仍有可用引擎时绝不误报 all_workers_cooling，只有全部启用引擎冷却才报
F1H="$T/f1_home"; F1BIN="$T/f1_bin"; mkdir -p "$F1H/engines" "$F1H/cooldown" "$F1BIN"
printf '#!/bin/sh\nexit 0\n' > "$F1H/engines/myeng"; chmod +x "$F1H/engines/myeng"
printf '#!/bin/sh\nexit 0\n' > "$F1H/engines/claude"; chmod +x "$F1H/engines/claude"   # 同名的 home 覆盖 / 去重
printf '#!/bin/sh\nexit 0\n' > "$F1BIN/claude"; chmod +x "$F1BIN/claude"   # 仓库 scripts/engines/claude 的“命令在 PATH 里”
python3 - "$H/scripts" "$F1H" "$F1BIN" <<'E'
import os, sys
sys.path.insert(0, sys.argv[1])
os.environ.pop("FAC_ENGINES", None)
os.environ["FAC_HOME"] = sys.argv[2]
os.environ["PATH"] = sys.argv[3] + os.pathsep + os.environ["PATH"]
import patrol, quota
pe = patrol._engines(sys.argv[2]); qe = quota.list_engines()
assert "myeng" in pe and "claude" in pe, pe
assert pe == qe, (pe, qe)
assert pe.count("claude") == 1 and pe == sorted(set(pe)), pe
E
r0=$?
now_f1="$(date +%s)"
printf '%s 测试冷却\n' "$((now_f1 + 3600))" > "$F1H/cooldown/myeng"
env -u FAC_ENGINES FAC_HOME="$F1H" PATH="$F1BIN:$PATH" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f1_part.json" 2> "$T/f1_part.err"; r1=$?
python3 - "$T/f1_part.json" <<'E'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
eng = d.get("global", {}).get("engines") or []
cool = d.get("global", {}).get("cooling_engines") or []
assert "myeng" in eng and "claude" in eng, (eng, cool)
assert cool == ["myeng"], cool
assert not any(a.get("kind") == "all_workers_cooling" for a in d.get("alerts") or []), d.get("alerts")
E
r2=$?
python3 - "$T/f1_part.json" "$F1H/cooldown" "$now_f1" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
for e in d["global"]["engines"]:
    with open(os.path.join(sys.argv[2], e), "w") as f:
        f.write("%d 全部冷却\n" % (int(sys.argv[3]) + 3600))
E
env -u FAC_ENGINES FAC_HOME="$F1H" PATH="$F1BIN:$PATH" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f1_all.json" 2> "$T/f1_all.err"; r3=$?
python3 - "$T/f1_all.json" <<'E'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
eng = d["global"]["engines"]; cool = d["global"]["cooling_engines"]
assert cool == eng and len(eng) >= 2, (eng, cool)
hits = [a for a in d["alerts"] if a.get("kind") == "all_workers_cooling"]
assert len(hits) == 1, d["alerts"]
assert all(e in hits[0]["detail"] for e in eng), hits[0]
E
r4=$?
[ "$r0" = 0 ] && [ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && [ "$r4" = 0 ]; ok "F1 引擎并集：_engines 与 quota.list_engines 同口径（home ∪ scripts/engines，同名去重），home 的 myeng 冷却时不误报全部冷却；全部启用引擎都冷却才报 all_workers_cooling" $?; [ $? = 0 ] || { cat "$T/f1_part.err" "$T/f1_all.err" 2>/dev/null; }

# --- F1b：patrol 冷却归属对齐派工唯一真源 quota.py/enginefault.py/places.py：
#     额度冷却 cooldown/ 与 quota/ 只认精确引擎名（同家别档不连坐）；工人故障 engine-faults/ 先精确名再 places.family 家族。
#     端到端对照回归（真实可执行启动脚本 + quota.engine_block_line / patrol.py --once --json）：
#       既有 3 组：额度不连坐、-fast 额度不误连坐、家族故障不漏报；
#       新增：订阅制同家族 sibling（pi-fast 自身无 quota 文件，回退读 quota/pi.json 两者都停派）、免费 pi-ant 不串读、
#             过期 >30 分钟 98% quota 快照不算数不误报全冷却。
#       负向核对：退回 patrol 自写 quota 精确名读法 → 订阅 sibling 组红（pi-fast 漏计、不报全冷却）；
#                 退回不看 30 分钟新鲜度 → 过期快照组红；退回硬编码 -fast/-cloud 后缀 → 第 2、3 组红（devin-fast 连坐、pi-ant 家族故障漏报）；
#                 退回按最后一个 "-" 盲切父名 → 第 1 组红（pi-ant 被 pi 的额度/冷却连坐）。
PTC="$T/pt_cool"; mkdir -p "$PTC"; now_ptc="$(date +%s)"; until_ptc="$((now_ptc + 3600))"
pt_pat() { env -u FAC_ENGINES FAC_HOME="$1" FAC_ENGINES="$2" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= PATH="$T/bin:$PATH" python3 "$H/scripts/patrol.py" --once --json > "$3" 2> "$3.err"; }
pt_eng() { printf '#!/bin/sh\nexit 0\n' > "$1"; chmod +x "$1"; }

# 1) 额度不连坐：pi 有 98.9% 未重置额度与自身额度冷却，pi-ant 标“同一家：pi”且免费（free 不回退读订阅家族额度）但自身无任何账本 → 只 pi 冷却、不报全冷却；quota 放行 pi-ant
PTC_Q="$PTC/quota_home"; mkdir -p "$PTC_Q/engines" "$PTC_Q/cooldown" "$PTC_Q/quota"
pt_eng "$PTC_Q/engines/pi"
printf '#!/bin/sh\n# 同一家：pi\n# 收费：免费\nexit 0\n' > "$PTC_Q/engines/pi-ant"; chmod +x "$PTC_Q/engines/pi-ant"
printf '%s 测试额度冷却\n' "$until_ptc" > "$PTC_Q/cooldown/pi"
printf '{"plan":"pro","windows":[{"name":"周","used_pct":98.9,"resets_at":"2099-01-01T00:00:00Z"}]}\n' > "$PTC_Q/quota/pi.json"
pt_pat "$PTC_Q" "pi pi-ant" "$T/pt_quota.json"; r1=$?
FAC_HOME="$PTC_Q" python3 - "$H/scripts" "$T/pt_quota.json" "$now_ptc" <<'E'
import json, sys
sys.path.insert(0, sys.argv[1])
d = json.load(open(sys.argv[2], encoding="utf-8")); g = d["global"]
assert g["engines"] == ["pi", "pi-ant"], g
assert g["cooling_engines"] == ["pi"], g
assert not any(a.get("kind") == "all_workers_cooling" for a in d.get("alerts") or []), d.get("alerts")
import places, quota
assert places.family("pi-ant") == "pi", places.family("pi-ant")
now = float(sys.argv[3])
line_pi, kind_pi, _ = quota.engine_block_line("", "pi", now=now)
line_ant, kind_ant, _ = quota.engine_block_line("", "pi-ant", now=now)
assert line_pi and kind_pi == "cooling", (line_pi, kind_pi)
assert line_ant == "" and kind_ant == "", (line_ant, kind_ant)
E
r2=$?
[ "$r1$r2" = 00 ]; r_q=$?
ok "F1b 额度不连坐：pi 98.9% 额度 + cooldown/pi 只算 pi，标“同一家：pi”的 pi-ant 不被连坐、不报 all_workers_cooling；与 quota.engine_block_line 放行 pi-ant 一致" "$r_q"
[ "$r_q" = 0 ] || cat "$T/pt_quota.json.err" 2>/dev/null

# 2) -fast 额度不误连坐：仅 cooldown/devin，devin-fast 不被判冷却、不报全冷却；quota 与 pick 放行 devin-fast
PTC_F="$PTC/fast_home"; mkdir -p "$PTC_F/engines" "$PTC_F/cooldown"
pt_eng "$PTC_F/engines/devin"; pt_eng "$PTC_F/engines/devin-fast"
printf '%s 测试额度冷却\n' "$until_ptc" > "$PTC_F/cooldown/devin"
pt_pat "$PTC_F" "devin devin-fast" "$T/pt_fast.json"; r3=$?
FAC_HOME="$PTC_F" python3 - "$H/scripts" "$T/pt_fast.json" "$now_ptc" <<'E'
import json, sys
sys.path.insert(0, sys.argv[1])
d = json.load(open(sys.argv[2], encoding="utf-8")); g = d["global"]
assert g["engines"] == ["devin", "devin-fast"], g
assert g["cooling_engines"] == ["devin"], g
assert not any(a.get("kind") == "all_workers_cooling" for a in d.get("alerts") or []), d.get("alerts")
import quota
now = float(sys.argv[3])
line_dev, kind_dev, _ = quota.engine_block_line("", "devin", now=now)
line_fast, kind_fast, _ = quota.engine_block_line("", "devin-fast", now=now)
assert line_dev and kind_dev == "cooling", (line_dev, kind_dev)
assert line_fast == "" and kind_fast == "", (line_fast, kind_fast)
E
r4=$?
[ "$r3$r4" = 00 ]; r_f=$?
ok "F1b -fast 额度不误连坐：cooldown/devin 只算 devin，不把 devin-fast 判冷却、不报 all_workers_cooling；与 quota.engine_block_line 放行 devin-fast 一致" "$r_f"
[ "$r_f" = 0 ] || cat "$T/pt_fast.json.err" 2>/dev/null

# 3) 家族故障不漏报：pi 与标“同一家：pi”的 pi-ant，写 engine-faults/pi.json 未过期 → 两者均计入 cooling_engines 并报 all_workers_cooling；
#    与 quota._cooling_text / enginefault.active_fault_cooling（pump 拦派口径）同家族一致
PTC_FA="$PTC/fault_home"; mkdir -p "$PTC_FA/engines" "$PTC_FA/engine-faults"
pt_eng "$PTC_FA/engines/pi"
printf '#!/bin/sh\n# 同一家：pi\n# 收费：免费\nexit 0\n' > "$PTC_FA/engines/pi-ant"; chmod +x "$PTC_FA/engines/pi-ant"
printf '{"family":"pi","until":%s,"kind":"上游故障","reason":"自检 502"}\n' "$until_ptc" > "$PTC_FA/engine-faults/pi.json"
pt_pat "$PTC_FA" "pi pi-ant" "$T/pt_fault.json"; r5=$?
FAC_HOME="$PTC_FA" python3 - "$H/scripts" "$T/pt_fault.json" "$now_ptc" <<'E'
import json, sys
sys.path.insert(0, sys.argv[1])
d = json.load(open(sys.argv[2], encoding="utf-8")); g = d["global"]
assert g["engines"] == ["pi", "pi-ant"], g
assert g["cooling_engines"] == ["pi", "pi-ant"], g
hits = [a for a in d.get("alerts") or [] if a.get("kind") == "all_workers_cooling"]
assert len(hits) == 1 and all(e in hits[0]["detail"] for e in ("pi", "pi-ant")), (hits, d.get("alerts"))
import enginefault, places, quota
now = float(sys.argv[3])
assert places.family("pi-ant") == "pi", places.family("pi-ant")
assert enginefault.active_fault_cooling("pi", now), enginefault.read_state("pi")
assert enginefault.active_fault_cooling(places.family("pi-ant"), now), enginefault.read_state("pi")
text = quota._cooling_text("pi-ant", now)
assert text and "上游故障" in text, text
line_ant, kind_ant, until_ant = quota.engine_block_line("", "pi-ant", now=now)
assert line_ant and kind_ant == "cooling" and until_ant > now, (line_ant, kind_ant, until_ant)
E
r6=$?
[ "$r5$r6" = 00 ]; r_fa=$?
ok "F1b 家族故障不漏报：engine-faults/pi.json 未过期时 pi 与标“同一家：pi”的 pi-ant 均计入 cooling_engines 并触发 all_workers_cooling；与 quota._cooling_text / enginefault.active_fault_cooling（pump 拦派）一致" "$r_fa"
[ "$r_fa" = 0 ] || cat "$T/pt_fault.json.err" 2>/dev/null

# 4) 订阅制同家族 sibling：pi（订阅）与 pi-fast（# 同一家：pi、# 收费：订阅，自身无 quota 文件）；quota/pi.json 98.9% 未过重置 →
#    quota.engine_block_line 按 read_quota 同家族回退停派两者，patrol 两者都计入 cooling_engines 并报 all_workers_cooling；
#    对照免费 pi-ant（# 同一家：pi、# 收费：免费）：quota 放行、patrol cooling_engines 不含它、有它就不报全冷却
PTC_S="$PTC/sib_home"; mkdir -p "$PTC_S/engines" "$PTC_S/quota"
printf '#!/bin/sh\n# 收费：订阅\nexit 0\n' > "$PTC_S/engines/pi"; chmod +x "$PTC_S/engines/pi"
printf '#!/bin/sh\n# 同一家：pi\n# 收费：订阅\nexit 0\n' > "$PTC_S/engines/pi-fast"; chmod +x "$PTC_S/engines/pi-fast"
printf '#!/bin/sh\n# 同一家：pi\n# 收费：免费\nexit 0\n' > "$PTC_S/engines/pi-ant"; chmod +x "$PTC_S/engines/pi-ant"
printf '{"plan":"pro","windows":[{"name":"周","used_pct":98.9,"resets_at":"2099-01-01T00:00:00Z"}]}\n' > "$PTC_S/quota/pi.json"
pt_pat "$PTC_S" "pi pi-fast" "$T/pt_sib.json"; r_s1=$?
FAC_HOME="$PTC_S" python3 - "$H/scripts" "$T/pt_sib.json" "$now_ptc" <<'E'
import json, sys
sys.path.insert(0, sys.argv[1])
d = json.load(open(sys.argv[2], encoding="utf-8")); g = d["global"]
assert g["engines"] == ["pi", "pi-fast"], g
assert g["cooling_engines"] == ["pi", "pi-fast"], g
hits = [a for a in d.get("alerts") or [] if a.get("kind") == "all_workers_cooling"]
assert len(hits) == 1 and all(e in hits[0]["detail"] for e in ("pi", "pi-fast")), (hits, d.get("alerts"))
import places, quota
now = float(sys.argv[3])
assert places.family("pi-fast") == "pi", places.family("pi-fast")
assert places.family("pi-ant") == "pi", places.family("pi-ant")
line_pi, kind_pi, until_pi = quota.engine_block_line("", "pi", now=now)
line_fast, kind_fast, until_fast = quota.engine_block_line("", "pi-fast", now=now)
line_ant, kind_ant, _ = quota.engine_block_line("", "pi-ant", now=now)
assert line_pi and kind_pi == "quota95" and until_pi > now, (line_pi, kind_pi, until_pi)
assert line_fast and kind_fast == "quota95" and until_fast > now, (line_fast, kind_fast, until_fast)
assert line_ant == "" and kind_ant == "", (line_ant, kind_ant)
E
r_s2=$?
pt_pat "$PTC_S" "pi pi-fast pi-ant" "$T/pt_sib_ant.json"; r_s3=$?
FAC_HOME="$PTC_S" python3 - "$T/pt_sib_ant.json" <<'E'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8")); g = d["global"]
assert g["engines"] == ["pi", "pi-ant", "pi-fast"], g
assert g["cooling_engines"] == ["pi", "pi-fast"], g
assert not any(a.get("kind") == "all_workers_cooling" for a in d.get("alerts") or []), d.get("alerts")
E
r_s4=$?
# home 与进程 FAC_HOME 不同：_cooling_until 临时绑定后再 finally 还原，仍按传入 home 命中订阅同家族冷却
FAC_HOME="$T/pt_other_home" python3 - "$H/scripts" "$PTC_S" "$now_ptc" <<'E'
import os, sys
sys.path.insert(0, sys.argv[1])
import patrol, places
home = sys.argv[2]; now = float(sys.argv[3]); other = os.environ.get("FAC_HOME")
assert other and other != home, (other, home)
assert patrol._cooling_until(home, "pi-fast", now) > now
assert os.environ.get("FAC_HOME") == other, os.environ.get("FAC_HOME")
assert places.CFG == other, places.CFG
E
r_s5=$?
[ "$r_s1$r_s2$r_s3$r_s4$r_s5" = 00000 ]; r_sib=$?
ok "F1b 订阅同家族 sibling：pi 98.9% 额度停派 pi 与标“同一家：pi”的订阅 pi-fast（自身无 quota 文件），patrol 两者均计入 cooling_engines 并报 all_workers_cooling；免费 pi-ant 不回退读订阅额度，quota 与 patrol 放行且不报全冷却；home 与进程环境不同时临时绑定并还原" "$r_sib"
[ "$r_sib" = 0 ] || { cat "$T/pt_sib.json.err" "$T/pt_sib_ant.json.err" 2>/dev/null; }

# 4b) 按量引擎同家族 sibling：pi（订阅）98.9% 未过重置；标“同一家：pi”、# 收费：按量 的 pi-pay 自身无 quota 文件 →
#     read_quota 不回退读订阅额度，quota.engine_block_line 放行；patrol 不把它计入 cooling_engines，存在健康按量引擎时不报 all_workers_cooling
PTC_P="$PTC/payg_home"; mkdir -p "$PTC_P/engines" "$PTC_P/quota"
printf '#!/bin/sh\n# 收费：订阅\nexit 0\n' > "$PTC_P/engines/pi"; chmod +x "$PTC_P/engines/pi"
printf '#!/bin/sh\n# 同一家：pi\n# 收费：按量\nexit 0\n' > "$PTC_P/engines/pi-pay"; chmod +x "$PTC_P/engines/pi-pay"
printf '{"plan":"pro","windows":[{"name":"周","used_pct":98.9,"resets_at":"2099-01-01T00:00:00Z"}]}\n' > "$PTC_P/quota/pi.json"
pt_pat "$PTC_P" "pi pi-pay" "$T/pt_payg.json"; r_p1=$?
FAC_HOME="$PTC_P" python3 - "$H/scripts" "$T/pt_payg.json" "$now_ptc" <<'E'
import json, sys
sys.path.insert(0, sys.argv[1])
d = json.load(open(sys.argv[2], encoding="utf-8")); g = d["global"]
assert g["engines"] == ["pi", "pi-pay"], g
assert g["cooling_engines"] == ["pi"], g
assert not any(a.get("kind") == "all_workers_cooling" for a in d.get("alerts") or []), d.get("alerts")
import places, quota
now = float(sys.argv[3])
assert places.family("pi-pay") == "pi", places.family("pi-pay")
line_pi, kind_pi, until_pi = quota.engine_block_line("", "pi", now=now)
line_pay, kind_pay, _ = quota.engine_block_line("", "pi-pay", now=now)
assert line_pi and kind_pi == "quota95" and until_pi > now, (line_pi, kind_pi, until_pi)
assert line_pay == "" and kind_pay == "", (line_pay, kind_pay)
assert quota.read_quota("pi-pay", now=now) is None
E
r_p2=$?
[ "$r_p1$r_p2" = 00 ]; r_payg=$?
ok "F1b 按量引擎不同计费档不连坐：pi 98.9% 额度只停 pi；标“同一家：pi”、# 收费：按量 的 pi-pay read_quota 返回 None、engine_block_line 放行，patrol 不计入 cooling_engines 且不报 all_workers_cooling" "$r_payg"
[ "$r_payg" = 0 ] || { cat "$T/pt_payg.json.err" 2>/dev/null; }

# 5) 过期 >30 分钟 98% quota 快照不算数：read_quota 当查不到，pi/pi-fast 均不判冷却、不报全冷却
PTC_X="$PTC/stale_home"; mkdir -p "$PTC_X/engines" "$PTC_X/quota"
printf '#!/bin/sh\n# 收费：订阅\nexit 0\n' > "$PTC_X/engines/pi"; chmod +x "$PTC_X/engines/pi"
printf '#!/bin/sh\n# 同一家：pi\n# 收费：订阅\nexit 0\n' > "$PTC_X/engines/pi-fast"; chmod +x "$PTC_X/engines/pi-fast"
printf '{"plan":"pro","windows":[{"name":"周","used_pct":98.9,"resets_at":"2099-01-01T00:00:00Z"}]}\n' > "$PTC_X/quota/pi.json"
python3 -c 'import os,sys,time; t=time.time()-2400; os.utime(sys.argv[1], (t,t))' "$PTC_X/quota/pi.json"
pt_pat "$PTC_X" "pi pi-fast" "$T/pt_stale.json"; r_s6=$?
FAC_HOME="$PTC_X" python3 - "$H/scripts" "$T/pt_stale.json" "$now_ptc" <<'E'
import json, sys
sys.path.insert(0, sys.argv[1])
d = json.load(open(sys.argv[2], encoding="utf-8")); g = d["global"]
assert g["engines"] == ["pi", "pi-fast"], g
assert g["cooling_engines"] == [], g
assert not any(a.get("kind") == "all_workers_cooling" for a in d.get("alerts") or []), d.get("alerts")
import quota
now = float(sys.argv[3])
assert quota.read_quota("pi", now=now) is None, quota.read_quota("pi", now=now)
assert quota.read_quota("pi-fast", now=now) is None, quota.read_quota("pi-fast", now=now)
for eng in ("pi", "pi-fast"):
    line, kind, until = quota.engine_block_line("", eng, priority=True, now=now)
    assert line == "" and kind == "", (eng, line, kind, until)
E
r_s7=$?
[ "$r_s6$r_s7" = 00 ]; r_stale=$?
ok "F1b 过期快照：quota/pi.json 超过 30 分钟（98.9%）不算数，pi 与订阅同家族 pi-fast 均不判冷却、不报 all_workers_cooling；与 quota.read_quota / engine_block_line 一致" "$r_stale"
[ "$r_stale" = 0 ] || cat "$T/pt_stale.json.err" 2>/dev/null

# --- F2：L1 自愈与 pump.py 共用项目泵锁、重新读取最新磁盘文件，只移除确认失效的目标条目，
#     并发写入的 inflight/verdicts/loops 与 ready.tsv 新行 100% 保留
F2P="$T/f2proj"; mkdir -p "$F2P/.factory/queue/oldjob" "$F2P/.factory/pump" "$F2P/_tmp/factory" "$T/f2_home/patrol"
printf '# old\n' > "$F2P/.factory/queue/oldjob/brief.md"
python3 - "$H/scripts" "$F2P" "$T/f2_home" <<'E'
import json, os, sys, time
sys.path.insert(0, sys.argv[1])
root, home = sys.argv[2], sys.argv[3]
st_path = os.path.join(root, ".factory", "pump", "state.json")
with open(st_path, "w") as f:
    json.dump({"suspended": {"gonejob": {"reason": "旧的"}, "oldjob": {"reason": "闸门拦下"}}}, f, ensure_ascii=False)
with open(st_path, encoding="utf-8") as f:
    old_snapshot = json.load(f)   # 巡检开头读到的旧快照
# 模拟并发泵在旧快照读完之后写入新字段
with open(st_path, encoding="utf-8") as f:
    cur = json.load(f)
cur["inflight"] = {"keep1": {"pid": 1, "started": time.time()}}
cur["verdicts"] = {"oldjob": {"round": "r1", "verdict": "CHANGES_REQUESTED"}}
cur["loops"] = {"oldjob": {"n": 2}}
with open(st_path, "w") as f:
    json.dump(cur, f, ensure_ascii=False, sort_keys=True, indent=2)
import patrol
healed = []
now = time.time()
got, q = patrol._prune_suspended(root, old_snapshot, True, now, "cyc-f2", os.path.basename(root), healed, home)
with open(st_path, encoding="utf-8") as f:
    disk = json.load(f)
assert "gonejob" not in disk.get("suspended", {}) and "oldjob" in disk.get("suspended", {}), disk
assert disk.get("inflight") == cur["inflight"], disk
assert disk.get("verdicts") == cur["verdicts"] and disk.get("loops") == cur["loops"], disk
assert got.get("inflight") == cur["inflight"] and got.get("verdicts") == cur["verdicts"], got
assert any(h.get("kind") == "stale_suspended" and h.get("jobs") == ["gonejob"] for h in healed), healed
import pump
fd = pump.lock_pump(root); assert fd is not None, "项目泵锁没释放"; os.close(fd)
E
r0=$?
python3 - "$H/scripts" "$F2P" "$T/f2_home" <<'E'
import json, os, sys, time
sys.path.insert(0, sys.argv[1])
root, home = sys.argv[2], sys.argv[3]
ready = os.path.join(root, ".factory", "queue", "ready.tsv")
with open(ready, "w") as f:
    f.write("%d\tx-reacc\n%d\tkeepme\n" % (time.time(), time.time()))
with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), "w") as f:
    f.write("%s\tv1\tfactory-x\n" % time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 60)))
import patrol
orig = patrol._landed_names
def hook(r):
    # 巡检读完 ready.tsv 后、落盘前，并发方追加了一行新 ready：只许删失效目标条目，新行必须保留
    with open(ready, "a") as f:
        f.write("%d\tnewjob\n" % time.time())
    patrol._landed_names = orig
    return orig(r)
patrol._landed_names = hook
healed = []
now = time.time()
patrol._prune_ready(root, True, now, "cyc-f2r", os.path.basename(root), healed, home)
with open(ready, encoding="utf-8") as f:
    lines = [l for l in f.read().splitlines() if l.strip()]
jobs = [l.split("\t")[1] for l in lines if len(l.split("\t")) >= 2]
assert "x-reacc" not in jobs and "keepme" in jobs and "newjob" in jobs, lines
assert any(h.get("kind") == "stale_ready" and "x-reacc" in (h.get("jobs") or []) for h in healed), healed
import pump
fd = pump.lock_pump(root); assert fd is not None, "项目泵锁没释放"; os.close(fd)
E
r1=$?
[ "$r0" = 0 ] && [ "$r1" = 0 ]; ok "F2 并发写回：持项目泵锁重读最新文件，只删失效 suspended/ready 条目，并发写入的 inflight/verdicts/loops 与 ready 新行 100% 保留" $?

# --- F3：每条告警（alerts 与 projects[p].alerts）都含完整契约字段：id/level/kind/scope/project/title/detail/action/ts + message 兼容
F3H="$T/f3_home"; F3P="$T/f3proj"; F3S="$T/f3_stale"
mkdir -p "$F3H/dispatch" "$F3P/.factory/queue/oldjob" "$F3P/.factory/pump" "$F3P/_tmp/factory" "$F3H/cooldown"
printf '# old\n' > "$F3P/.factory/queue/oldjob/brief.md"
printf '%s\n' "$F3P" > "$F3H/dispatch/projects"
printf '999999 x 1\n' > "$F3H/dispatch/alive"   # alive 过期（死 PID + 旧时间戳）→ dispatch_down，且显式 off 标记阻止拉起
: > "$F3H/dispatch/off"
mkdir -p "$F3H/engines"; printf '#!/bin/sh\nexit 0\n' > "$F3H/engines/myeng"; chmod +x "$F3H/engines/myeng"
printf '%d 测试冷却\n' "$(( $(date +%s) + 3600 ))" > "$F3H/cooldown/myeng"
python3 - "$F3P" <<'E'
import json, os, sys, time
root = sys.argv[1]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
for p in (os.path.join(root, ".factory", "queue", "oldjob", "brief.md"),):
    os.utime(p, (now - 3600, now - 3600))
with open(os.path.join(root, ".factory", "pump", "events.jsonl"), "w") as f:
    f.write(json.dumps({"id": 1, "t": iso(now - 3600), "job": "evjob", "reason": "闸门拦下", "action": "看"}, ensure_ascii=False) + "\n")
with open(os.path.join(root, "_tmp", "factory", "blocked.tsv"), "w") as f:
    for i in range(3):
        f.write("%s\t脱敏\tj%d\n" % (iso(now - 10 - i), i))
with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), "w") as f:
    f.write("".join("%s\tv1\tfactory-y%d\t0\n" % (iso(now - 1400 + i), i) for i in range(6)))
with open(os.path.join(root, "_tmp", "factory", "last-sweep"), "w") as f:
    f.write("%d\n" % int(now - 2000))
E
env -u FAC_ENGINES FAC_HOME="$F3H" FAC_ENGINES=myeng FAC_DISK_MIN=999999 FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f3.json" 2> "$T/f3.err"; r1=$?
python3 - "$T/f3.json" <<'E'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
alerts = d.get("alerts") or []
kinds = {a.get("kind") for a in alerts}
need = {"dispatch_down", "disk", "all_workers_cooling", "cross_project_starvation", "stuck", "sweep_due", "unattended", "security_burst"}
assert need <= kinds, (need - kinds, kinds)
proj_alerts = [a for p in (d.get("projects") or {}).values() for a in (p.get("alerts") or [])]
assert proj_alerts, d.get("projects")
def check(a):
    for k in ("id", "level", "kind", "scope", "project", "title", "detail", "action", "ts"):
        assert k in a, (k, a)
    assert a["level"] in ("high", "warn"), a
    assert a["scope"] in ("global", "project"), a
    assert isinstance(a["ts"], (int, float)) and not isinstance(a["ts"], bool) and a["ts"] > 0, a
    for k in ("id", "kind", "title", "detail", "action"):
        assert str(a[k]).strip(), (k, a)
    assert a["message"] == a["title"] or a["message"] == a["title"] + "：" + a["detail"], a
for a in alerts + proj_alerts:
    check(a)
E
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "F3 告警契约：alerts 与 projects[p].alerts 每条都含非空 id/level(high|warn)/kind/scope/project/title/detail/action/ts，message==title 或 title+：+detail" $?; [ $? = 0 ] || { cat "$T/f3.err" 2>/dev/null; }

# --- F4：通知出口顺序 cmd→webhook→桌面回退；全部失败/没出口不记冷却，补配成功出口立即补发，成功后冷却生效；桌面通知可静默禁用且失败不抛
F4H="$T/f4_fail_home"; F4P="$T/f4_fail_proj"; mkdir -p "$F4H/patrol" "$F4H/dispatch" "$F4P/.factory/queue/oldjob" "$F4P/.factory/pump" "$T/f4_bin" "$T/f4_empty"
printf '%s\n' "$F4P" > "$F4H/dispatch/projects"
printf '# old\n' > "$F4P/.factory/queue/oldjob/brief.md"
python3 -c 'import os,sys,time; p=sys.argv[1]; t=time.time()-3600; os.utime(p,(t,t))' "$F4P/.factory/queue/oldjob/brief.md"
rm -f "$T/f4_ok.log" "$T/f4_fail_notify.log" "$T/f4_ns_ok.log" "$T/f4_ns_off.log" "$T/f4_ns_bad.log"
FAC_HOME="$F4H" FAC_NOTIFY_CMD="exit 1" FAC_PATROL_DESKTOP_NOTIFY=off \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f4_fail.json" 2> "$T/f4_fail.err"; r1=$?
python3 - "$F4H" <<'E'
import json, sys
st = json.load(open(sys.argv[1] + "/patrol/notify-state.json", encoding="utf-8"))
assert st.get("notify_keys") == {}, st
E
r2=$?
# 必败命令之后立刻换成功命令：必须立即补发（证明失败那一轮没记冷却）
FAC_HOME="$F4H" FAC_NOTIFY_CMD="$T/pat_notify.sh" PAT_NOTIFY_LOG="$T/f4_ok.log" PAT_ALERT_TEXT="$T/f4_ok.txt" FAC_PATROL_DESKTOP_NOTIFY=off \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f4_ok.json" 2> "$T/f4_ok.err"; r3=$?
FAC_HOME="$F4H" FAC_NOTIFY_CMD="$T/pat_notify.sh" PAT_NOTIFY_LOG="$T/f4_ok.log" PAT_ALERT_TEXT="$T/f4_ok.txt" FAC_PATROL_DESKTOP_NOTIFY=off \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f4_ok2.json" 2> "$T/f4_ok2.err"; r4=$?
python3 - "$F4H" "$T/f4_ok.log" <<'E'
import json, sys
st = json.load(open(sys.argv[1] + "/patrol/notify-state.json", encoding="utf-8"))
keys = st.get("notify_keys") or {}
assert keys and any("|stuck|" in k for k in keys), keys
lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
assert len(lines) == 1, lines   # 补配成功那轮补发 1 次，下一轮 30m 冷却内不再发
E
r5=$?
# 桌面通知回退：cmd 必败 + Linux notify-send（有 DISPLAY）→ 调桌面一次并记冷却
cat > "$T/f4_bin/notify-send" <<'E'
#!/bin/sh
printf '%s\n' "$*" >> "$F4_NS_LOG"
exit "${F4_NS_RC:-0}"
E
chmod +x "$T/f4_bin/notify-send"
cat > "$T/f4_bin/osascript" <<'E'
#!/bin/sh
printf '%s\n' "$*" >> "$F4_NS_LOG"
exit "${F4_NS_RC:-0}"
E
chmod +x "$T/f4_bin/osascript"
F4DH="$T/f4_desktop_home"; F4DP="$T/f4_desktop_proj"; mkdir -p "$F4DH/dispatch" "$F4DP/.factory/queue/oldjob" "$F4DP/.factory/pump"
printf '%s\n' "$F4DP" > "$F4DH/dispatch/projects"
printf '# old\n' > "$F4DP/.factory/queue/oldjob/brief.md"
python3 -c 'import os,sys,time; p=sys.argv[1]; t=time.time()-3600; os.utime(p,(t,t))' "$F4DP/.factory/queue/oldjob/brief.md"
env -u FAC_NOTIFY_WEBHOOK FAC_HOME="$F4DH" FAC_NOTIFY_CMD="exit 1" PATH="$T/f4_bin:$PATH" DISPLAY=":99" F4_NS_LOG="$T/f4_ns_ok.log" \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f4_desktop.json" 2> "$T/f4_desktop.err"; r6=$?
# 被 FAC_PATROL_DESKTOP_NOTIFY=off 静默禁用：不调 notify-send、不记冷却
F4DOH="$T/f4_desktop_off_home"; F4DOP="$T/f4_desktop_off_proj"; mkdir -p "$F4DOH/dispatch" "$F4DOP/.factory/queue/oldjob" "$F4DOP/.factory/pump"
printf '%s\n' "$F4DOP" > "$F4DOH/dispatch/projects"
printf '# old\n' > "$F4DOP/.factory/queue/oldjob/brief.md"
python3 -c 'import os,sys,time; p=sys.argv[1]; t=time.time()-3600; os.utime(p,(t,t))' "$F4DOP/.factory/queue/oldjob/brief.md"
env -u FAC_NOTIFY_CMD -u FAC_NOTIFY_WEBHOOK FAC_HOME="$F4DOH" PATH="$T/f4_bin:$PATH" DISPLAY=":99" F4_NS_LOG="$T/f4_ns_off.log" FAC_PATROL_DESKTOP_NOTIFY=off \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f4_off.json" 2> "$T/f4_off.err"; r7=$?
# notify-send 失败：不抛异常、不记冷却
F4DFH="$T/f4_desktop_bad_home"; F4DFP="$T/f4_desktop_bad_proj"; mkdir -p "$F4DFH/dispatch" "$F4DFP/.factory/queue/oldjob" "$F4DFP/.factory/pump"
printf '%s\n' "$F4DFP" > "$F4DFH/dispatch/projects"
printf '# old\n' > "$F4DFP/.factory/queue/oldjob/brief.md"
python3 -c 'import os,sys,time; p=sys.argv[1]; t=time.time()-3600; os.utime(p,(t,t))' "$F4DFP/.factory/queue/oldjob/brief.md"
env -u FAC_NOTIFY_CMD -u FAC_NOTIFY_WEBHOOK FAC_HOME="$F4DFH" PATH="$T/f4_bin:$PATH" DISPLAY=":99" F4_NS_LOG="$T/f4_ns_bad.log" F4_NS_RC=1 \
  python3 "$H/scripts/patrol.py" --once --json > "$T/f4_bad.json" 2> "$T/f4_bad.err"; r8=$?
# 没命令（PATH 里没有 notify-send）也不抛异常、不记冷却
F4NMH="$T/f4_none_home"; F4NMP="$T/f4_none_proj"; mkdir -p "$F4NMH/dispatch" "$F4NMP/.factory/queue/oldjob" "$F4NMP/.factory/pump"
printf '%s\n' "$F4NMP" > "$F4NMH/dispatch/projects"
printf '# old\n' > "$F4NMP/.factory/queue/oldjob/brief.md"
python3 -c 'import os,sys,time; p=sys.argv[1]; t=time.time()-3600; os.utime(p,(t,t))' "$F4NMP/.factory/queue/oldjob/brief.md"
PY3="$(command -v python3)"
env -u FAC_NOTIFY_CMD -u FAC_NOTIFY_WEBHOOK FAC_HOME="$F4NMH" PATH="$T/f4_empty" DISPLAY=":99" \
  "$PY3" "$H/scripts/patrol.py" --once --json > "$T/f4_none.json" 2> "$T/f4_none.err"; r9=$?
python3 - "$F4DH" "$F4DOH" "$F4DFH" "$F4NMH" "$T/f4_ns_ok.log" "$T/f4_ns_off.log" "$T/f4_ns_bad.log" <<'E'
import json, os, sys
dh, doh, dfh, nmh, ns_ok, ns_off, ns_bad = sys.argv[1:8]
def state(h):
    return json.load(open(os.path.join(h, "patrol", "notify-state.json"), encoding="utf-8"))
content = open(ns_ok, encoding="utf-8").read() if os.path.isfile(ns_ok) else "missing"
if sys.platform == "darwin":
    assert content.count("display notification") == 1, content
    assert "with title" in content, content
else:
    assert content.count("--app-name=agent-factory") == 1, content
assert "f4_desktop_proj" in content, content
assert state(dh).get("notify_keys"), state(dh)
assert (not os.path.exists(ns_off) or os.path.getsize(ns_off) == 0), ns_off
assert state(doh).get("notify_keys") == {}, state(doh)
assert os.path.exists(ns_bad) and os.path.getsize(ns_bad) > 0
assert state(dfh).get("notify_keys") == {}, state(dfh)
assert state(nmh).get("notify_keys") == {}, state(nmh)
E
r10=$?
# 进程内跨平台自证：Linux 上切 darwin，macOS 上切 linux，成功/失败/禁用三条路径都覆盖
F4SELFH="$T/f4_self_home"; mkdir -p "$F4SELFH/patrol"
F4SELFO="$T/f4_self_ok.log"; rm -f "$F4SELFO"
python3 - "$H" "$F4SELFH" "$F4SELFO" "$T/f4_bin" > "$T/f4_self.err" 2>&1 <<'E'
import os, sys
H, home, logp, bindir = sys.argv[1:5]
sys.path.insert(0, os.path.join(H, "scripts"))
import patrol
orig_platform = patrol.sys.platform
other = "linux" if orig_platform == "darwin" else "darwin"
saved = {k: os.environ.get(k) for k in ("PATH", "DISPLAY", "WAYLAND_DISPLAY", "FAC_PATROL_DESKTOP_NOTIFY", "F4_NS_LOG", "F4_NS_RC")}
try:
    os.environ["PATH"] = bindir + ":" + (saved["PATH"] or "")
    os.environ["DISPLAY"] = ":99"
    os.environ.pop("WAYLAND_DISPLAY", None)
    os.environ.pop("FAC_PATROL_DESKTOP_NOTIFY", None)
    os.environ["F4_NS_LOG"] = logp
    os.environ.pop("F4_NS_RC", None)
    patrol.sys.platform = other
    alerts = [{"title": "f4_self_proj"}]
    ok = patrol._desktop_notify(home, "f4_self_body", alerts)
    content = open(logp, encoding="utf-8").read() if os.path.exists(logp) else ""
    assert ok is True, (ok, content)
    if other == "darwin":
        assert content.count("display notification") == 1, content
        assert "with title" in content, content
    else:
        assert content.count("--app-name=agent-factory") == 1, content
    assert "f4_self_proj" in content, content
    os.environ["F4_NS_RC"] = "1"
    assert patrol._desktop_notify(home, "f4_self_body", alerts) is False, "失败应返回 False"
    os.environ.pop("F4_NS_RC", None)
    os.environ["FAC_PATROL_DESKTOP_NOTIFY"] = "off"
    before = open(logp, encoding="utf-8").read() if os.path.exists(logp) else ""
    assert patrol._desktop_notify(home, "f4_self_body", alerts) is False, "禁用应返回 False"
    after = open(logp, encoding="utf-8").read() if os.path.exists(logp) else ""
    assert after == before, "禁用不该再调用命令"
finally:
    patrol.sys.platform = orig_platform
    for k, v in saved.items():
        if v is None:
            os.environ.pop(k, None)
        else:
            os.environ[k] = v
E
r11=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && [ "$r4" = 0 ] && [ "$r5" = 0 ] && [ "$r6" = 0 ] && [ "$r7" = 0 ] && [ "$r8" = 0 ] && [ "$r9" = 0 ] && [ "$r10" = 0 ] && [ "$r11" = 0 ]; ok "F4 通知出口：cmd 失败不记冷却、补配成功立即补发且之后冷却生效；cmd 失败回退桌面通知成功（notify-send/osascript 按平台）记冷却；FAC_PATROL_DESKTOP_NOTIFY=off / 桌面命令失败 / 找不到命令都静默不抛且不记冷却；进程内切换平台覆盖双分支成功/失败/禁用" $?; [ $? = 0 ] || { cat "$T/f4_fail.err" "$T/f4_ok.err" "$T/f4_desktop.err" "$T/f4_off.err" "$T/f4_bad.err" "$T/f4_none.err" "$T/f4_self.err" 2>/dev/null; }

# --- F5：--fix 单实例拉起调度室：显式 off/pause 或已有活实例锁时绝不拉起；异常退出且无锁时调用一次并记 healed
F5LOG="$T/f5_restarts.log"
cat > "$T/f5_restart.sh" <<'E'
#!/bin/sh
printf 'restart\n' >> "$F5_RESTART_LOG"
exit 0
E
chmod +x "$T/f5_restart.sh"
mk_f5_home() {   # $1=home 目录：登记一个项目 + 一行过期 alive
  rm -rf "$1"; mkdir -p "$1/dispatch" "$1/proj"
  printf '%s\n' "$1/proj" > "$1/dispatch/projects"
  printf '999999 x 1\n' > "$1/dispatch/alive"
}
# 显式 fac dispatch off：写入停用标记后巡逻 --fix 绝不拉起
F5O="$T/f5_off_home"; mk_f5_home "$F5O"
XDG_CONFIG_HOME="$T/f5_xdg_off" FAC_HOME="$F5O" python3 "$DPY" off > "$T/f5_off_disp.out" 2>&1; r_off0=$?
[ -f "$F5O/dispatch/off" ]; r_off1=$?
rm -f "$F5LOG"
env -u FAC_ENGINES FAC_HOME="$F5O" FAC_PATROL_RESTART_CMD="$T/f5_restart.sh" F5_RESTART_LOG="$F5LOG" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json --fix > "$T/f5_off.json" 2> "$T/f5_off.err"; r_off2=$?
python3 - "$T/f5_off.json" "$F5LOG" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert not os.path.exists(sys.argv[2]), "显式 off 不该拉起"
assert not any(h.get("kind") == "dispatch_restart" for h in d.get("healed") or []), d.get("healed")
E
r_off3=$?
# 显式 pause：同样绝不拉起
F5P="$T/f5_pause_home"; mk_f5_home "$F5P"
ps0="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import placing; print(placing.process_start(int(sys.argv[2])))' "$H/scripts" "$$")"
printf '%s %s %s\n' "$$" "$ps0" 测试中 > "$F5P/dispatch/pause"
rm -f "$F5LOG"
env -u FAC_ENGINES FAC_HOME="$F5P" FAC_PATROL_RESTART_CMD="$T/f5_restart.sh" F5_RESTART_LOG="$F5LOG" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json --fix > "$T/f5_pause.json" 2> "$T/f5_pause.err"; r_p0=$?
python3 - "$T/f5_pause.json" "$F5LOG" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("global", {}).get("dispatch_paused"), d.get("global")
assert not os.path.exists(sys.argv[2]), "pause 不该拉起"
assert not any(h.get("kind") == "dispatch_restart" for h in d.get("healed") or []), d.get("healed")
E
r_p1=$?
# 已有活实例持锁：绝不拉起
F5L="$T/f5_lock_home"; mk_f5_home "$F5L"
rm -f "$T/f5_lock_ready"
python3 "$T/holdlock.py" "$F5L/dispatch/lock" "$T/f5_lock_ready" &
F5HPID=$!
waitfor '[ -f "$T/f5_lock_ready" ]' 100; r_l0=$?
rm -f "$F5LOG"
env -u FAC_ENGINES FAC_HOME="$F5L" FAC_PATROL_RESTART_CMD="$T/f5_restart.sh" F5_RESTART_LOG="$F5LOG" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json --fix > "$T/f5_lock.json" 2> "$T/f5_lock.err"; r_l1=$?
kill "$F5HPID" 2>/dev/null; wait "$F5HPID" 2>/dev/null; rm -f "$T/f5_lock_ready"
python3 - "$T/f5_lock.json" "$F5LOG" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert not os.path.exists(sys.argv[2]), "已有活实例持锁时不该拉起"
assert not any(h.get("kind") == "dispatch_restart" for h in d.get("healed") or []), d.get("healed")
E
r_l2=$?
# 异常退出且无锁：--fix 调一次拉起并记 healed；--no-fix 不拉起
F5A="$T/f5_alive_home"; mk_f5_home "$F5A"
rm -f "$F5LOG"
env -u FAC_ENGINES FAC_HOME="$F5A" FAC_PATROL_RESTART_CMD="$T/f5_restart.sh" F5_RESTART_LOG="$F5LOG" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json --fix > "$T/f5_alive.json" 2> "$T/f5_alive.err"; r_a0=$?
python3 - "$T/f5_alive.json" "$F5LOG" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
lines = open(sys.argv[2], encoding="utf-8").read().splitlines() if os.path.exists(sys.argv[2]) else []
assert len(lines) == 1, lines
recs = [h for h in d.get("healed") or [] if h.get("kind") == "dispatch_restart"]
assert len(recs) == 1 and recs[0].get("scope") == "global" and recs[0].get("project") == "", d.get("healed")
E
r_a1=$?
rm -f "$F5LOG"
env -u FAC_ENGINES FAC_HOME="$F5A" FAC_PATROL_RESTART_CMD="$T/f5_restart.sh" F5_RESTART_LOG="$F5LOG" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json --no-fix > "$T/f5_nofix.json" 2> "$T/f5_nofix.err"; r_a2=$?
python3 - "$T/f5_nofix.json" "$F5LOG" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert not os.path.exists(sys.argv[2]), "--no-fix 不该拉起"
assert not any(h.get("kind") == "dispatch_restart" for h in d.get("healed") or []), d.get("healed")
E
r_a3=$?
# systemd 用户服务确已启用（假 systemctl/loginctl + 隔离的单元目录）：走 dispatch.py on 拉起，不传假命令
F5S="$T/f5_sys_home"; mk_f5_home "$F5S"
S5H="$T/f5_sys_user_home"; S5XDG="$S5H/.config"; S5BIN="$T/f5_sysbin"
mkdir -p "$S5XDG/systemd/user" "$S5BIN"
printf '[Unit]\n' > "$S5XDG/systemd/user/factory-dispatch.service"
cat > "$S5BIN/systemctl" <<'E'
#!/bin/sh
case "$*" in *is-enabled*) echo enabled;; esac
exit 0
E
cat > "$S5BIN/loginctl" <<'E'
#!/bin/sh
echo "Linger=yes"
E
chmod +x "$S5BIN/systemctl" "$S5BIN/loginctl"
env -u FAC_ENGINES -u FAC_NOTIFY_CMD -u FAC_NOTIFY_WEBHOOK HOME="$S5H" XDG_CONFIG_HOME="$S5XDG" PATH="$S5BIN:$PATH" \
  FAC_HOME="$F5S" FAC_PATROL_DESKTOP_NOTIFY=off \
  python3 "$H/scripts/patrol.py" --once --json --fix > "$T/f5_sys.json" 2> "$T/f5_sys.err"; r_s0=$?
python3 - "$T/f5_sys.json" "$S5XDG/systemd/user/factory-dispatch.service" <<'E'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
recs = [h for h in d.get("healed") or [] if h.get("kind") == "dispatch_restart"]
assert len(recs) == 1, d.get("healed")
txt = open(sys.argv[2], encoding="utf-8").read()
assert "ExecStart=" in txt and "--service run" in txt, txt
E
r_s1=$?
[ "$r_off0" = 0 ] && [ "$r_off1" = 0 ] && [ "$r_off2" = 0 ] && [ "$r_off3" = 0 ] && [ "$r_p0" = 0 ] && [ "$r_p1" = 0 ] && [ "$r_l0" = 0 ] && [ "$r_l1" = 0 ] && [ "$r_l2" = 0 ] && [ "$r_a0" = 0 ] && [ "$r_a1" = 0 ] && [ "$r_a2" = 0 ] && [ "$r_a3" = 0 ] && [ "$r_s0" = 0 ] && [ "$r_s1" = 0 ]; ok "F5 拉起：显式 off / pause / 已有活实例持锁时绝不拉起；异常退出且无锁时 --fix 单实例拉起一次并记 healed（--no-fix 不拉）；systemd 用户服务启用时走 dispatch.py on" $?; [ $? = 0 ] || { cat "$T/f5_off.err" "$T/f5_pause.err" "$T/f5_lock.err" "$T/f5_alive.err" "$T/f5_nofix.err" "$T/f5_sys.err" 2>/dev/null; }

# --- F6：_security_burst_count 边界：不扫 gate-*.log/ui-gate*.log，blocked.tsv 不核第 3 列作业名；真实脱敏闸门与 security-gate.log 照常计数
# 负向核对（撤修必红/恢复必绿）：文件名通配加回 gate → SEC_A 的 20 行 gate 日志被计入，count!=0 且报 security_burst；
# blocked.tsv 改回按整行匹配 → SEC_A 的 4 行验收记录因第 3 列作业名含 security/denied 被计入，count!=0 且报 security_burst
SEC_H="$T/sec_home"; SEC_A="$T/sec_fp"; SEC_B="$T/sec_tp"
rm -rf "$SEC_H" "$SEC_A" "$SEC_B"
mkdir -p "$SEC_H/dispatch" "$SEC_H/patrol" "$SEC_A/_tmp/factory" "$SEC_A/.factory/pump" "$SEC_B/_tmp/factory" "$SEC_B/.factory/pump"
printf '%s\n%s\n' "$SEC_A" "$SEC_B" > "$SEC_H/dispatch/projects"
printf '999999 x 1\n' > "$SEC_H/dispatch/alive"
: > "$SEC_H/dispatch/off"
python3 - "$SEC_A" "$SEC_B" <<'E'
import os, sys, time
a, b = sys.argv[1:3]
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
words = ("权限", "安全", "范围", "security", "denied", "secret")
body = "".join("普通测试输出：%s 相关断言\n" % words[i % len(words)] for i in range(10))
for fn in ("gate-factory-demo.log", "ui-gate-demo.log"):
    p = os.path.join(a, "_tmp", "factory", fn)
    open(p, "w", encoding="utf-8").write(body)
    os.utime(p, (now, now))
p = os.path.join(a, "_tmp", "factory", "blocked.tsv")
with open(p, "w", encoding="utf-8") as f:
    for i in range(4):
        f.write("%s\t验收\tfix-security-denied-scope\n" % iso(now - 10 - i))
os.utime(p, (now, now))
p = os.path.join(b, "_tmp", "factory", "blocked.tsv")
with open(p, "w", encoding="utf-8") as f:
    for i in range(3):
        f.write("%s\t脱敏\tjob-a\n" % iso(now - 10 - i))
os.utime(p, (now, now))
p = os.path.join(b, "_tmp", "factory", "security-gate.log")
with open(p, "w", encoding="utf-8") as f:
    for i in range(3):
        f.write("%s 安全拦截：越界访问被拒绝\n" % iso(now - 10 - i))
os.utime(p, (now, now))
E
python3 - "$H/scripts" "$SEC_A" "$SEC_B" > "$T/sec_count.out" 2> "$T/sec_count.err" <<'E'
import sys, time
sys.path.insert(0, sys.argv[1])
import patrol
now = time.time()
ca = patrol._security_burst_count(sys.argv[2], now)
cb = patrol._security_burst_count(sys.argv[3], now)
assert ca == 0, ca
assert cb >= 3, cb
print(ca, cb)
E
r1=$?
env -u FAC_ENGINES FAC_HOME="$SEC_H" FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json > "$T/sec_patrol.json" 2> "$T/sec_patrol.err"; r2=$?
python3 - "$T/sec_patrol.json" "$SEC_A" "$SEC_B" <<'E'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
def has_burst(root):
    name = os.path.basename(root.rstrip(os.sep))
    return any(a.get("kind") == "security_burst" and a.get("project") == name for a in d.get("alerts") or [])
assert not has_burst(sys.argv[2]), d.get("alerts")
assert has_burst(sys.argv[3]), d.get("alerts")
E
r3=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "F6 安全拦截边界：gate-*.log/ui-gate*.log 与 blocked.tsv 第3列作业名含安全词不误报（count=0、无 security_burst）；真实 脱敏 闸门行与 security-gate.log 照常计数并报 security_burst" $?; [ $? = 0 ] || { cat "$T/sec_count.err" "$T/sec_patrol.err" 2>/dev/null; }

# ---------------------------------------------------------------------------
# E5 升级自动增量唤醒 + fac adopt 规范补齐 + dispatch status 历史刷屏收口
# ---------------------------------------------------------------------------
# 测试 1：版本升级触发（0.12.0-beta.8 → 0.12.0-beta.9）：活跃项目（排队/活 listener）收到结构化叫醒，
# 空闲项目与 skill 自身仓免打扰，空闲项目 pending_hint 给一行提示；同版本重启与 FAC_UPGRADE_WAKE=off 静默
python3 - "$H/scripts" "$T/up_e5" <<'PYE5UP'
import atexit, json, os, subprocess, sys
scripts, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, scripts)
import adopt
home = os.path.join(base, "home")
skill = os.path.join(base, "skill")
qroot = os.path.join(base, "active_queue")
lroot = os.path.join(base, "active_listener")
iroot = os.path.join(base, "idle")
os.makedirs(skill, exist_ok=True)
with open(os.path.join(skill, "SKILL.md"), "w", encoding="utf-8") as f:
    f.write("---\n---\n\n> 0.12.0-beta.9 · 2026-12-19 · 测试\n")
with open(os.path.join(skill, "CHANGELOG.md"), "w", encoding="utf-8") as f:
    f.write("# 更新记录\n\n## 0.12.0-beta.9 · 2026-12-19\n- 新版增量要点甲\n- 新版增量要点乙\n\n## 0.12.0-beta.8 · 2026-12-19\n- 旧版要点\n")
os.makedirs(os.path.join(qroot, ".factory", "queue", "job1"), exist_ok=True)
with open(os.path.join(qroot, ".factory", "queue", "job1", "brief.md"), "w") as f:
    f.write("# j\n")
# 活 listener 用真 pump.py 进程模拟（命令行含 pump.py、未超期），与 pump.listener_alive 判活一致
stub_pump = os.path.join(base, "pump.py")
with open(stub_pump, "w", encoding="utf-8") as f:
    f.write("import time\ntime.sleep(120)\n")
listener_proc = subprocess.Popen([sys.executable, stub_pump], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
atexit.register(lambda: (listener_proc.terminate(), listener_proc.wait()))
os.makedirs(os.path.join(lroot, ".factory", "pump"), exist_ok=True)
with open(os.path.join(lroot, ".factory", "pump", "listener.json"), "w", encoding="utf-8") as f:
    json.dump({"pid": listener_proc.pid, "started_at": "2026-12-19T00:00:00Z", "deadline": "2099-01-01T00:00:00Z", "mode": "wait"}, f)
# 空闲项目里的旧 listener 记录指向一个活着但不是 pump.py 的进程（可指测试自己）：不许因此误判活跃
os.makedirs(os.path.join(iroot, ".factory", "pump"), exist_ok=True)
with open(os.path.join(iroot, ".factory", "pump", "listener.json"), "w", encoding="utf-8") as f:
    json.dump({"pid": os.getpid(), "started_at": "2026-12-19T00:00:00Z", "deadline": "2099-01-01T00:00:00Z", "mode": "wait"}, f)
roots = [qroot, lroot, iroot, skill]
r0 = adopt.notify_projects_on_upgrade(roots, fac_home=home, cur_ver="0.12.0-beta.9", skill_dir=skill)
assert r0 == {"triggered": False, "reason": "init", "woken": [], "deferred": []}, r0
with open(adopt.last_version_path(home), encoding="utf-8") as f:
    assert f.read().strip() == "0.12.0-beta.9"
for root in (qroot, lroot, iroot):
    assert not os.path.exists(os.path.join(root, ".factory", "pump", "events.jsonl"))
with open(adopt.last_version_path(home), "w", encoding="utf-8") as f:
    f.write("0.12.0-beta.8\n")
r1 = adopt.notify_projects_on_upgrade(roots, fac_home=home, cur_ver="0.12.0-beta.9", skill_dir=skill)
assert r1.get("triggered") is True and not r1.get("disabled"), r1
assert qroot in r1["woken"] and lroot in r1["woken"], r1
assert r1["deferred"] == [iroot], r1
assert skill not in r1["woken"] and skill not in r1["deferred"], r1
def events(root):
    p = os.path.join(root, ".factory", "pump", "events.jsonl")
    if not os.path.isfile(p):
        return []
    with open(p, encoding="utf-8") as f:
        return [json.loads(x) for x in f if x.strip()]
for root in (qroot, lroot):
    rows = [x for x in events(root) if x.get("reason") == "工厂已升级"]
    assert len(rows) == 1, (root, rows)
    act = rows[0].get("action") or ""
    assert "0.12.0-beta.8 -> 0.12.0-beta.9" in act, act
    assert "fac adopt" in act and "fac adopt --done" in act and "references/principles.md" in act, act
assert not [x for x in events(iroot) if x.get("reason") == "工厂已升级"]
assert not [x for x in events(skill) if x.get("reason") == "工厂已升级"]
hint = adopt.pending_hint(iroot, fac_home=home, skill_dir=skill)
assert "fac adopt" in hint and "0.12.0-beta.9" in hint and "\n" not in hint, repr(hint)
assert adopt.pending_hint(skill, fac_home=home, skill_dir=skill) == ""
n_q = len(events(qroot))
r2 = adopt.notify_projects_on_upgrade(roots, fac_home=home, cur_ver="0.12.0-beta.9", skill_dir=skill)
assert r2 == {"triggered": False, "reason": "unchanged", "woken": [], "deferred": []}, r2
assert len(events(qroot)) == n_q
with open(adopt.last_version_path(home), "w", encoding="utf-8") as f:
    f.write("0.12.0-beta.8\n")
old = os.environ.get("FAC_UPGRADE_WAKE")
os.environ["FAC_UPGRADE_WAKE"] = "off"
try:
    r3 = adopt.notify_projects_on_upgrade(roots, fac_home=home, cur_ver="0.12.0-beta.9", skill_dir=skill)
finally:
    if old is None:
        os.environ.pop("FAC_UPGRADE_WAKE", None)
    else:
        os.environ["FAC_UPGRADE_WAKE"] = old
assert r3 == {"triggered": True, "disabled": True, "woken": [], "deferred": []}, r3
assert len(events(qroot)) == n_q
os.makedirs(home, exist_ok=True)
with open(os.path.join(home, "config"), "w", encoding="utf-8") as f:
    f.write("FAC_UPGRADE_WAKE=off\n")
with open(adopt.last_version_path(home), "w", encoding="utf-8") as f:
    f.write("0.12.0-beta.8\n")
r4 = adopt.notify_projects_on_upgrade(roots, fac_home=home, cur_ver="0.12.0-beta.9", skill_dir=skill)
assert r4.get("triggered") is True and r4.get("disabled") is True and not r4.get("woken"), r4
assert len(events(qroot)) == n_q
# listener 过了 deadline 不算活跃
with open(os.path.join(lroot, ".factory", "pump", "listener.json"), "w", encoding="utf-8") as f:
    json.dump({"pid": listener_proc.pid, "started_at": "2026-12-19T00:00:00Z", "deadline": "2000-01-01T00:00:00Z", "mode": "wait"}, f)
assert adopt._listener_alive(lroot) is False
print("E5UPOK")
PYE5UP
r_up=$?
[ "$r_up" = 0 ] || { echo "--E5 升级唤醒失败--"; }
ok "E5 升级触发：0.12.0-beta.8 → 0.12.0-beta.9 活跃排队与活 listener 收到含 fac adopt/fac adopt --done 的工厂已升级叫醒，空闲与自身仓免打扰且空闲 pending_hint 出提示；同版本与 FAC_UPGRADE_WAKE=off（环境/config）静默" "$r_up"

# 测试 2：fac adopt（文本与 --json）输出准确 CHANGELOG 增量与本项目缺失项；--done 落盘 synced-version 后 wakes.judge_event 过期且 pending_hint 变空
AP="$T/adopt_e5"; AH="$AP/home"; AR="$AP/proj"; mkdir -p "$AH/dispatch" "$AR/.factory/pump" "$AR/.agents/skills/verify-x" "$AR/.agents/skills/split-x"
printf '0.12.0-beta.7\n' > "$AH/dispatch/prev-version"
printf '0.12.0-beta.7\n' > "$AH/dispatch/last-version"
printf '# 目标\n目标内容\n' > "$AR/.factory/goal.md"
printf '# 版本\n在做：E5\n' > "$AR/.factory/versions.md"
printf '# 草类台账\n' > "$AR/.factory/weeds.md"
printf '{}\n' > "$AR/.factory/impact.json"
printf '#!/bin/sh\nexit 0\n' > "$AR/.factory/brief-check.sh"; chmod +x "$AR/.factory/brief-check.sh"
printf 'FAC_UI=no\n' > "$AR/.factory/config"
printf -- '---\nname: verify-x\n---\n' > "$AR/.agents/skills/verify-x/SKILL.md"
printf -- '---\nname: split-x\n---\n' > "$AR/.agents/skills/split-x/SKILL.md"
FAC_HOME="$AH" FAC_AGY_HOOKS_FILE="$AP/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP/no-claude.json" bash "$F" adopt --root "$AR" > "$AP/text.out" 2> "$AP/text.err"; r_at=$?
FAC_HOME="$AH" FAC_AGY_HOOKS_FILE="$AP/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP/no-claude.json" bash "$F" adopt --root "$AR" --json > "$AP/json.out" 2> "$AP/json.err"; r_aj=$?
python3 - "$H/scripts" "$AH" "$AR" "$AP" <<'PYE5AD'
import json, os, sys
scripts, home, root, outp = sys.argv[1:5]
sys.path.insert(0, scripts)
import adopt, wakes
cur = adopt.current_version()
prev = "0.12.0-beta.7"
expected = adopt.changelog_delta(prev, cur)
with open(os.path.join(outp, "text.out"), encoding="utf-8") as f:
    txt = f.read()
with open(os.path.join(outp, "json.out"), encoding="utf-8") as f:
    j = json.load(f)
assert "旧版 → 新版" in txt and (prev + " → " + cur) in txt, txt[:300]
assert "fac adopt --done" in txt and "references/principles.md" in txt
for sec in expected:
    assert "## " + sec["version"] in txt, sec["version"]
    if sec.get("points"):
        assert sec["points"][0][:20] in txt, sec["points"][0][:20]
assert j["prev_version"] == prev and j["cur_version"] == cur, j
assert j["changelog"] == expected, j["changelog"]
assert {x["id"] for x in j["missing"]} == {"hooks", "issue_report"}, j["missing"]
assert any(x["id"] == "ui_design" and x["status"] == "skip" for x in j["audit"]), j["audit"]
assert any(x["id"] == "goal" and x["status"] == "ok" for x in j["audit"]), j["audit"]
assert "references/principles.md" in j["reread"]
for m in j["missing"]:
    assert m["fix"], m
assert "fac hook install" in txt and "fac issue-report mode ask" in txt, txt[-600:]
h = adopt.pending_hint(root, fac_home=home, skill_dir=os.path.dirname(scripts))
assert h and "fac adopt" in h and cur in h, repr(h)
ps = wakes.ProjectState(root)
ev = {"job": "", "reason": "工厂已升级", "action": "工厂已升级 0.12.0-beta.7 -> " + cur + "。1) 跑 fac adopt"}
ok, why = wakes.judge_event(ev, ps.snapshot(""), ps)
assert ok is True, (ok, why)
print("E5ADPRE")
PYE5AD
r_ap=$?
FAC_HOME="$AH" FAC_AGY_HOOKS_FILE="$AP/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP/no-claude.json" bash "$F" adopt --root "$AR" --done > "$AP/done_blk.out" 2> "$AP/done_blk.err"; r_ab=$?
printf 'ask\n' > "$AH/issue-report-mode"
printf '{"hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"fac hook stop --format claude"}]}]}}\n' > "$AP/claude-ok.json"
FAC_HOME="$AH" FAC_AGY_HOOKS_FILE="$AP/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AP/claude-ok.json" bash "$F" adopt --root "$AR" --done > "$AP/done.out" 2> "$AP/done.err"; r_ad=$?
python3 - "$H/scripts" "$AH" "$AR" "$AP" <<'PYE5AD2'
import os, sys
scripts, home, root, outp = sys.argv[1:5]
sys.path.insert(0, scripts)
import adopt, wakes
cur = adopt.current_version()
with open(os.path.join(outp, "done_blk.err"), encoding="utf-8") as f:
    berr = f.read()
assert "hooks" in berr and "issue_report" in berr and "--force" in berr, berr
with open(adopt.synced_version_path(root), encoding="utf-8") as f:
    assert f.read().strip() == cur
with open(os.path.join(outp, "done.out"), encoding="utf-8") as f:
    assert "已记录本项目对齐版本" in f.read()
h = adopt.pending_hint(root, fac_home=home, skill_dir=os.path.dirname(scripts))
assert h == "", repr(h)
ps = wakes.ProjectState(root)
ev = {"job": "", "reason": "工厂已升级", "action": "工厂已升级 0.12.0-beta.7 -> " + cur}
ok, why = wakes.judge_event(ev, ps.snapshot(""), ps)
assert ok is False and why == "已完成新版规范增量对齐", (ok, why)
print("E5ADPOST")
PYE5AD2
r_az=$?
[ "$r_at" = 0 ] && [ "$r_aj" = 0 ] && [ "$r_ap" = 0 ] && [ "$r_ab" = 2 ] && [ "$r_ad" = 0 ] && [ "$r_az" = 0 ]; r_adopt=$?
[ "$r_adopt" = 0 ] || { echo "--E5 fac adopt 失败（r_ab=${r_ab} r_ad=${r_ad}）--"; cat "$AP/text.err" "$AP/json.err" "$AP/done_blk.err" "$AP/done.err" 2>/dev/null; }
ok "E5 fac adopt：文本与 --json 输出准确 CHANGELOG 增量、缺失项与需重读入口；有缺口直接 --done 被拦退 2；补齐后 --done 原子落盘 synced-version，wakes.judge_event 判过期且 pending_hint 变空" "$r_adopt"

# 测试 2b：真实升级链路——notify_projects_on_upgrade 从 0.12.0-beta.8 升到 0.12.0-beta.9 时原子写 prev-version；
# 项目没有 synced-version，紧接着 fac adopt 展示 0.12.0-beta.8 → 0.12.0-beta.9 且 changelog 非空
AC="$T/adopt_chain"; ACS="$AC/skill"; ACH="$AC/home"; ACR="$AC/proj"
mkdir -p "$ACS/scripts/engines" "$ACH/dispatch" "$ACR/.factory/queue/job1"
cp "$H/scripts/fac" "$H/scripts/adopt.py" "$H/scripts/placing.py" "$H/scripts/places.py" "$H/scripts/wakes.py" "$ACS/scripts/"
cp "$H/scripts/engines/fac-path.sh" "$ACS/scripts/engines/"
printf '# 测试\n> 0.12.0-beta.9 · 2026-12-19 · 测试\n' > "$ACS/SKILL.md"
printf '# 更新记录\n\n## 0.12.0-beta.9 · 2026-12-19\n- 升级增量要点甲\n- 升级增量要点乙\n\n## 0.12.0-beta.8 · 2026-12-19\n- 旧版要点\n' > "$ACS/CHANGELOG.md"
printf '# job\n' > "$ACR/.factory/queue/job1/brief.md"
printf '0.12.0-beta.8\n' > "$ACH/dispatch/last-version"
python3 - "$H/scripts" "$AC" <<'PYE5CHAIN'
import os, sys
scripts, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, scripts)
import adopt
skill = os.path.join(base, "skill")
home = os.path.join(base, "home")
root = os.path.join(base, "proj")
r = adopt.notify_projects_on_upgrade([root], fac_home=home, cur_ver="0.12.0-beta.9", skill_dir=skill)
assert r.get("triggered") is True and root in r["woken"], r
assert not os.path.exists(adopt.synced_version_path(root))
with open(adopt.last_version_path(home), encoding="utf-8") as f:
    assert f.read().strip() == "0.12.0-beta.9"
with open(adopt.prev_version_path(home), encoding="utf-8") as f:
    assert f.read().strip() == "0.12.0-beta.8"
print("E5CHAINPRE")
PYE5CHAIN
r_c0=$?
FAC_HOME="$ACH" FAC_AGY_HOOKS_FILE="$AC/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AC/no-claude.json" \
  bash "$ACS/scripts/fac" adopt --root "$ACR" > "$AC/text.out" 2> "$AC/text.err"; r_ct=$?
FAC_HOME="$ACH" FAC_AGY_HOOKS_FILE="$AC/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AC/no-claude.json" \
  bash "$ACS/scripts/fac" adopt --root "$ACR" --json > "$AC/json.out" 2> "$AC/json.err"; r_cj=$?
python3 - "$AC" <<'PYE5CHAIN2'
import json, os, sys
base = sys.argv[1]
with open(os.path.join(base, "text.out"), encoding="utf-8") as f:
    txt = f.read()
with open(os.path.join(base, "json.out"), encoding="utf-8") as f:
    j = json.load(f)
assert "0.12.0-beta.8 → 0.12.0-beta.9" in txt, txt[:400]
assert j.get("prev_version") == "0.12.0-beta.8" and j.get("cur_version") == "0.12.0-beta.9", j
assert j.get("changelog"), j.get("changelog")
assert any(sec.get("version") == "0.12.0-beta.9" for sec in j["changelog"]), j["changelog"]
assert any("升级增量要点甲" in p for sec in j["changelog"] for p in sec.get("points") or []), j["changelog"]
assert j.get("synced_version") == "", j
print("E5CHAINOK")
PYE5CHAIN2
r_c2=$?
[ "$r_c0" = 0 ] && [ "$r_ct" = 0 ] && [ "$r_cj" = 0 ] && [ "$r_c2" = 0 ]; r_chain=$?
[ "$r_chain" = 0 ] || { echo "--E5 升级链路 fac adopt 失败--"; cat "$AC/text.err" "$AC/json.err" 2>/dev/null; }
ok "E5 升级链路：notify_projects_on_upgrade 从 0.12.0-beta.8 升到 0.12.0-beta.9 时原子写 prev-version；项目无 synced-version，紧接着 fac adopt 展示 0.12.0-beta.8 → 0.12.0-beta.9 且 changelog 非空" "$r_chain"

# 测试 2c：ui_design 按 .factory/design/<模块>/tokens.json|tokens.css 判 ok；缺失指引准确（不再说 freeze 会生成）
python3 - "$H/scripts" "$T/adopt_ui" <<'PYE5UI'
import os, sys
scripts, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, scripts)
import adopt
home = os.path.join(base, "home")
def status(root):
    rows = adopt.audit_project(root, fac_home=home)
    return [x for x in rows if x["id"] == "ui_design"][0]
r_json = os.path.join(base, "json")
os.makedirs(os.path.join(r_json, ".factory", "design", "home"), exist_ok=True)
with open(os.path.join(r_json, ".factory", "design", "home", "tokens.json"), "w") as f:
    f.write("{}\n")
s = status(r_json)
assert s["status"] == "ok" and "home" in s["title"], s
r_css = os.path.join(base, "css")
os.makedirs(os.path.join(r_css, ".factory", "design", "shop"), exist_ok=True)
with open(os.path.join(r_css, ".factory", "design", "shop", "tokens.css"), "w") as f:
    f.write(":root{}\n")
s = status(r_css)
assert s["status"] == "ok" and "shop" in s["title"], s
r_bad = os.path.join(base, "missing")
os.makedirs(os.path.join(r_bad, ".factory", "design"), exist_ok=True)
with open(os.path.join(r_bad, ".factory", "design", "stray-tokens.json"), "w") as f:
    f.write("{}\n")
s = status(r_bad)
assert s["status"] == "missing", s
assert "assets/design-team/dual-track.md" in s["fix"] and ".factory/design/<模块>/" in s["fix"], s["fix"]
assert "再跑 fac ui gate freeze <模块> 校验" in s["fix"] and "生成设计冻结" not in s["fix"], s["fix"]
print("E5UIOK")
PYE5UI
r_ui=$?
[ "$r_ui" = 0 ] || { echo "--E5 设计冻结判据失败--"; }
ok "E5 fac adopt：ui_design 按 .factory/design/<模块>/tokens.json 或 tokens.css 判 ok，缺包指引改为按 dual-track 建冻结包再跑 fac ui gate freeze <模块> 校验" "$r_ui"

# 测试 3：patrol._is_real_unread 判定 工厂已升级 非阻塞、不触发 unattended/stuck；places.key_scope 为 machine
python3 - "$H/scripts" "$T/pat_e5" <<'PYE5PAT'
import json, os, sys, time
scripts, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, scripts)
import patrol, places
assert patrol._is_real_unread({"reason": "工厂已升级", "job": "", "action": "x"}) is False
assert "工厂已升级" in patrol._NON_BLOCKING_REASONS
assert places.key_scope("FAC_UPGRADE_WAKE") == "machine"
assert places.key_class("FAC_UPGRADE_WAKE") == "machine" and places.project_key("FAC_UPGRADE_WAKE") is False
home = os.path.join(base, "home")
p_up = os.path.join(base, "p_up")
p_real = os.path.join(base, "p_real")
os.makedirs(os.path.join(home, "dispatch"), exist_ok=True)
for r in (p_up, p_real):
    os.makedirs(os.path.join(r, ".factory", "pump"), exist_ok=True)
    os.makedirs(os.path.join(r, ".factory", "queue"), exist_ok=True)
with open(os.path.join(home, "dispatch", "projects"), "w", encoding="utf-8") as f:
    f.write(p_up + "\n" + p_real + "\n")
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def put(root, reason):
    row = {"id": 1, "t": iso(now - 3600), "job": "", "reason": reason, "action": "旧提醒"}
    with open(os.path.join(root, ".factory", "pump", "events.jsonl"), "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False) + "\n")
put(p_up, "工厂已升级")
put(p_real, "闸门拦下")
print("E5PATSET")
PYE5PAT
r_ps0=$?
FAC_HOME="$T/pat_e5/home" FAC_PATROL_STUCK_MIN=0 FAC_PATROL_UNATTENDED_MIN=0 FAC_PATROL_DESKTOP_NOTIFY=off FAC_NOTIFY_CMD= \
  python3 "$H/scripts/patrol.py" --once --json > "$T/pat_e5/out.json" 2> "$T/pat_e5/err.txt"; r_ps1=$?
python3 - "$T/pat_e5/out.json" <<'PYE5PAT2'
import json, sys
alerts = json.load(open(sys.argv[1], encoding="utf-8")).get("alerts") or []
up_kinds = {a.get("kind") for a in alerts if a.get("project") == "p_up"}
real_kinds = {a.get("kind") for a in alerts if a.get("project") == "p_real"}
assert "unattended" not in up_kinds and "stuck" not in up_kinds, up_kinds
assert "stuck" in real_kinds or "unattended" in real_kinds, real_kinds
print("E5PATOK")
PYE5PAT2
r_ps2=$?
[ "$r_ps0" = 0 ] && [ "$r_ps1" = 0 ] && [ "$r_ps2" = 0 ]; r_pat=$?
[ "$r_pat" = 0 ] || { echo "--E5 巡检/places 失败--"; cat "$T/pat_e5/err.txt" 2>/dev/null; }
ok "E5 巡检非阻塞：patrol._is_real_unread 把工厂已升级当非阻塞、旧升级提示不触发 unattended/stuck（真实未读对照仍告警）；places.key_scope(FAC_UPGRADE_WAKE)=machine" "$r_pat"

# 测试 4：dispatch.check_lines 跳过已完成且无工作树的历史项，识别 landed.tsv 的 thing/factory-thing/factory/thing；活跃步骤、工作树与 full=True 照常显示
python3 - "$H/scripts" "$T/cl_e5" <<'PYE5CL'
import json, os, sys
scripts, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, scripts)
import dispatch
os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
os.makedirs(os.path.join(root, "_tmp", "wt-wtitem"), exist_ok=True)
checks = {
    "hist": {"said": True, "steps": {"审查": {"job": "hist-审查", "status": "PASS"}, "验收": {"job": "hist-验收", "status": "PASS"}}},
    "fulldone": {"said": True, "steps": {"审查": {"job": "fulldone-审查", "status": "PASS"}}},
    "active": {"said": True, "steps": {"审查": {"job": "active-审查", "status": "PASS"}, "验收": {"job": "active-验收", "status": ""}}},
    "wtitem": {"said": True, "steps": {"审查": {"job": "wtitem-审查", "status": "PASS"}}},
    "plainland": {"said": False, "steps": {"审查": {"job": "plainland-审查", "status": "PASS"}}},
    "dashland": {"said": False, "steps": {"审查": {"job": "dashland-审查", "status": "PASS"}}},
    "slashland": {"said": False, "steps": {"审查": {"job": "slashland-审查", "status": "PASS"}}},
}
with open(os.path.join(root, ".factory", "pump", "state.json"), "w", encoding="utf-8") as f:
    json.dump({"inflight": {"active-验收": {"pid": 1}}, "checks": checks}, f)
with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8") as f:
    f.write("2026-01-01T00:00:00Z\tv1\tplainland\t0\n")
    f.write("2026-01-01T00:00:00Z\tv1\tfactory-dashland\t0\n")
    f.write("2026-01-01T00:00:00Z\tv1\tfactory/slashland\t0\n")
low = dispatch.check_lines(root, full=False)
high = dispatch.check_lines(root, full=True)
def hit(lines, name):
    return any(x.startswith("  " + name + "：") for x in lines)
assert not hit(low, "hist"), low
assert hit(high, "hist"), high
assert hit(low, "active"), low
assert hit(low, "wtitem"), low
assert not hit(low, "fulldone") and hit(high, "fulldone"), (low, high)
for name in ("plainland", "dashland", "slashland"):
    assert not hit(low, name) and not hit(high, name), (name, low, high)
print("E5CLOK")
PYE5CL
r_cl=$?
[ "$r_cl" = 0 ] || { echo "--E5 check_lines 过滤失败--"; }
ok "E5 dispatch status 历史收口：check_lines 非 full 跳过已完成且无工作树的历史项，landed.tsv 同时识别 thing/factory-thing/factory/thing；有活跃步骤或有 _tmp/wt-<thing> 的项以及 full=True 照常显示" "$r_cl"

# --- 全厂商到期自动复工：quota.py cooldown/resume、probe_expired_cooldowns（20% 复工记日志 / 98% 续冷 / 无 --quota 清理 / 节流 / 非法时长）
#     负向核对：probe 不刷新额度直接删、不续写新时刻、不跳过 recovered.log/.tmp、不节流，对应用例红
QH="$T/quota_resume_home"
python3 - "$H" "$QH" > "$T/qresume.out" 2>&1 <<'PYQR'
import json, os, subprocess, sys, time, calendar
H, QH = sys.argv[1], sys.argv[2]
scripts = os.path.join(H, "scripts")
os.environ["FAC_HOME"] = QH
os.environ.pop("FAC_ENGINES", None)
sys.path.insert(0, scripts)
import quota
Q = os.path.join(scripts, "quota.py")
home = QH
cd = os.path.join(home, "cooldown")
eng = os.path.join(home, "engines")
os.makedirs(cd, exist_ok=True)
os.makedirs(eng, exist_ok=True)

def write_engine(name, pct, reset_off):
    p = os.path.join(eng, name)
    with open(p, "w", encoding="utf-8") as f:
        f.write("""#!/usr/bin/env python3
import json, sys, time
pct = %d
off = %d
if sys.argv[1:2] == ["--quota"]:
    t = time.time() + off
    print(json.dumps({"plan": "test", "windows": [{"name": "weekly", "used_pct": pct, "resets_at": time.strftime("%%Y-%%m-%%dT%%H:%%M:%%SZ", time.gmtime(t))}]}))
""" % (pct, reset_off))
    os.chmod(p, 0o755)

def cli(*a):
    return subprocess.run([sys.executable, Q] + list(a), env=dict(os.environ, FAC_HOME=home),
                          capture_output=True, text=True)

def cpath(name):
    return os.path.join(cd, name)

# cooldown 支持 30m/6h/2d/整数秒/Unix epoch/ISO；resume 幂等；非法时长退 2 不动旧文件
now0 = time.time()
r = cli("cooldown", "myeng", "30m", "测试冷却")
assert r.returncode == 0, r.stderr
parts = open(cpath("myeng"), encoding="utf-8").read().split(None, 1)
assert abs(int(parts[0]) - (now0 + 1800)) <= 5 and parts[1].strip() == "测试冷却", parts
for name, dur, expect in (
        ("fmt1", "6h", now0 + 21600),
        ("fmt2", "2d", now0 + 172800),
        ("fmt3", "120", now0 + 120),
        ("fmt4", "4102444800", 4102444800),
        ("fmt5", "2099-12-23T09:58:00Z", calendar.timegm(time.strptime("2099-12-23 09:58:00", "%Y-%m-%d %H:%M:%S")))):
    r = cli("cooldown", name, dur, "基准")
    assert r.returncode == 0, (name, r.stderr)
    got = int(open(cpath(name), encoding="utf-8").read().split()[0])
    assert (abs(got - expect) <= 5 if expect > 1000000000 and dur.endswith(("h", "d")) or dur.isdigit() and int(dur) < 1000000000 else got == int(expect)), (name, dur, got, expect)
r = cli("resume", "myeng")
assert r.returncode == 0 and not os.path.exists(cpath("myeng"))
r = cli("resume", "myeng")
assert r.returncode == 0, r.stderr
r = cli("cooldown", "myeng", "30m", "原冷却")
assert r.returncode == 0
before = open(cpath("myeng"), encoding="utf-8").read()
for bad in ("abc", "0", "-5", "12x", ""):
    r = cli("cooldown", "myeng", bad, "坏")
    assert r.returncode == 2 and r.stderr.strip(), (bad, r.returncode, r.stderr)
    assert open(cpath("myeng"), encoding="utf-8").read() == before, bad
    assert not [n for n in os.listdir(cd) if ".tmp" in n], os.listdir(cd)
os.unlink(cpath("myeng"))
for n in list(os.listdir(cd)):
    os.unlink(cpath(n))

write_engine("eng20", 20, 3600)
write_engine("eng98", 98, 3600)
plain = os.path.join(eng, "plaineng")
with open(plain, "w", encoding="utf-8") as f:
    f.write("#!/usr/bin/env bash\nexit 0\n")
os.chmod(plain, 0o755)
now = time.time()
for name, reason in (("eng20", "二十额度"), ("eng98", "九八额度"), ("plaineng", "无接口额度")):
    open(cpath(name), "w", encoding="utf-8").write("%d %s\n" % (int(now) - 10, reason))
open(cpath("recovered.log"), "w", encoding="utf-8").write("")
open(cpath("x.tmp"), "w", encoding="utf-8").write("%d 临时\n" % (int(now) - 10))
res = quota.probe_expired_cooldowns(now=now)
by = {x["engine"]: x for x in res}
assert by.get("eng20", {}).get("action") == "recovered", res
assert not os.path.exists(cpath("eng20"))
assert by.get("eng98", {}).get("action") == "renewed", res
assert os.path.exists(cpath("eng98"))
t98, why98 = open(cpath("eng98"), encoding="utf-8").read().split(None, 1)
assert int(t98) > int(now) and abs(int(t98) - (now + 3600)) <= 5 and why98.strip() == "九八额度", (t98, why98)
assert by.get("plaineng", {}).get("action") == "recovered", res
assert not os.path.exists(cpath("plaineng"))
assert os.path.exists(cpath("x.tmp")), "应跳过 .tmp 文件"
log = open(cpath("recovered.log"), encoding="utf-8").read().splitlines()
assert len(log) == 2, log
fields = {}
for line in log:
    p = line.split("\t")
    assert len(p) == 3, p
    fields[p[1]] = p
assert fields["eng20"][2] == "二十额度" and fields["plaineng"][2] == "无接口额度", fields
assert "eng98" not in fields, fields

# 每引擎 300s 节流：100s 内不重复探测，超过 300s 才再探
open(cpath("eng20"), "w", encoding="utf-8").write("%d 再来\n" % (int(now) - 5))
res2 = quota.probe_expired_cooldowns(now=now + 100)
assert os.path.exists(cpath("eng20")) and not any(x["engine"] == "eng20" for x in res2), res2
res3 = quota.probe_expired_cooldowns(now=now + 301)
assert any(x["engine"] == "eng20" and x["action"] == "recovered" for x in res3), res3
assert not os.path.exists(cpath("eng20"))

# recovered.log 只留最近 50 行
with open(cpath("recovered.log"), "w", encoding="utf-8") as f:
    for i in range(60):
        f.write("2000-01-01T00:00:00Z\told%d\t旧\n" % i)
open(cpath("plaineng"), "w", encoding="utf-8").write("%d 又一次\n" % (int(now) + 990))
res4 = quota.probe_expired_cooldowns(now=now + 1000)
assert any(x["engine"] == "plaineng" and x["action"] == "recovered" for x in res4), res4
lines = open(cpath("recovered.log"), encoding="utf-8").read().splitlines()
assert len(lines) == 50 and lines[-1].split("\t")[1] == "plaineng", (len(lines), lines[-1] if lines else "")
rec = quota.recent_recovered(now=now + 1001)
assert "plaineng" in rec and "eng98" not in rec, rec

# dispatch status 不把 recovered.log 当冷却文件，并给刚自动复工的一行提示
ts = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
with open(cpath("recovered.log"), "w", encoding="utf-8") as f:
    f.write("%s\teng20\t周额度用完\n" % ts)
st = subprocess.run([sys.executable, os.path.join(scripts, "dispatch.py"), "status"],
                    env=dict(os.environ, FAC_HOME=home), capture_output=True, text=True, timeout=30)
assert st.returncode == 0, st.stderr
assert "刚自动复工：eng20" in st.stdout, st.stdout[-1200:]
assert "recovered.log" not in st.stdout, st.stdout[-1200:]

# --quota 三种结局：退 3（无接口）到期复工；退 0 <95% 复工、>=95% 续冷；
# 超时、非 0 非 3、坏 JSON（查询故障）保持冷却、不记 recovered.log。
def write_engine_body(name, body):
    p = os.path.join(eng, name)
    with open(p, "w", encoding="utf-8") as f:
        f.write("#!/usr/bin/env bash\n" + body)
    os.chmod(p, 0o755)

def write_quota_engine(name, pct):
    p = os.path.join(eng, name)
    with open(p, "w", encoding="utf-8") as f:
        f.write("""#!/usr/bin/env python3
import json, sys, time
if sys.argv[1:2] == ["--quota"]:
    t = time.time() + 30 * 86400
    print(json.dumps({"plan": "test", "windows": [{"name": "weekly", "used_pct": %d, "resets_at": time.strftime("%%Y-%%m-%%dT%%H:%%M:%%SZ", time.gmtime(t))}]}))
    sys.exit(0)
""" % pct)
    os.chmod(p, 0o755)

write_quota_engine("ok20eng", 20)
write_quota_engine("ok95eng", 95)
write_quota_engine("ok96eng", 96)

write_engine_body("exit3eng", "[ \"${1:-}\" = --quota ] && exit 3\nexit 0\n")
write_engine_body("sloweng", "[ \"${1:-}\" = --quota ] && sleep 30\nexit 0\n")
write_engine_body("faileng", "[ \"${1:-}\" = --quota ] && exit 1\nexit 0\n")
write_engine_body("badeng", "[ \"${1:-}\" = --quota ] && { echo not-json; exit 0; }\nexit 0\n")

probe_t = now + 5000
quota._PROBE_LAST.clear()
open(cpath("recovered.log"), "w", encoding="utf-8").write("")
for name in ("exit3eng", "ok20eng", "ok95eng", "ok96eng", "sloweng", "faileng", "badeng"):
    open(cpath(name), "w", encoding="utf-8").write("%d 三种结局\n" % (int(probe_t) - 10))
os.environ["FAC_QUOTA_TIMEOUT"] = "1"
try:
    res5 = quota.probe_expired_cooldowns(now=probe_t)
finally:
    os.environ.pop("FAC_QUOTA_TIMEOUT", None)
by5 = {x["engine"]: x for x in res5}
assert by5.get("exit3eng", {}).get("action") == "recovered", res5
assert not os.path.exists(cpath("exit3eng"))
assert by5.get("ok20eng", {}).get("action") == "recovered", res5
assert not os.path.exists(cpath("ok20eng"))
assert by5.get("ok95eng", {}).get("action") == "renewed", res5
assert os.path.exists(cpath("ok95eng"))
assert by5.get("ok96eng", {}).get("action") == "renewed", res5
assert os.path.exists(cpath("ok96eng"))
for name in ("sloweng", "faileng", "badeng"):
    assert by5.get(name, {}).get("action") == "probe_failed", (name, res5)
    assert os.path.exists(cpath(name)), name
    assert int(open(cpath(name), encoding="utf-8").read().split()[0]) >= int(probe_t + 290), (name, open(cpath(name)).read())
log5 = open(cpath("recovered.log"), encoding="utf-8").read().splitlines()
names5 = [x.split("\t")[1] for x in log5 if x.count("\t") >= 2]
assert "exit3eng" in names5 and "ok20eng" in names5, names5
assert not [x for x in names5 if x in ("ok95eng", "ok96eng", "sloweng", "faileng", "badeng")], names5
print("QR_OK")
PYQR
r_qr=$?; has "$(cat "$T/qresume.out" 2>/dev/null)" QR_OK; r_qr2=$?
[ "$r_qr" = 0 ] && [ "$r_qr2" = 0 ]; r_qr=$?
[ "$r_qr" = 0 ] || { echo "-- quota resume --"; cat "$T/qresume.out" 2>/dev/null; }
ok "到期自动复工：cooldown/resume 时长解析与非法退 2；probe 到期 --quota 20% 清冷却记 recovered.log、98% 续写新时刻、无接口清理、300s 节流、recovered.log 留 50 行；--quota 退 3 到期复工、退 0 <95% 复工 / >=95% 续冷、超时/非 0/坏 JSON 保持冷却且不记复工；status 提示刚自动复工且不把 recovered.log 当冷却文件" "$r_qr"

# ---------------------------------------------------------------------------
# Wave 3A：fac ci 子命令接线、adopt 项目内 CI Skill 体检、#127 试用锁与跨家验收回归
# ---------------------------------------------------------------------------
# ci_kit 全部单测；fac ci init/check/precheck/audit --help 转发、--root 透传、未知参数退 2、fac ci <wt> 向后兼容
cd "$H" || exit 2
# 系统 python 若带可选的 PyYAML，ci_kit.py 会走 PyYAML 分支（锚点可解析），和仓库内置 yaml 解析器的负向用例口径不同；
# 在 PYTHONPATH 前临时藏起 yaml 模块，按仓库内置解析器口径跑完整单测（不改仓库代码、不依赖外网）
mkdir -p "$T/ci_noyaml"; printf 'raise ImportError("yaml hidden by dloop ci_kit_test fixture")\n' > "$T/ci_noyaml/yaml.py"
PYTHONPATH="$T/ci_noyaml${PYTHONPATH:+:$PYTHONPATH}" python3 -m unittest scripts/ci_kit_test.py > "$T/ci_kit_ut.out" 2>&1; r_ci_ut=$?
grep -qE '^Ran [1-9][0-9]* tests?' "$T/ci_kit_ut.out" && grep -qE '^OK( |$)' "$T/ci_kit_ut.out"; r_ci_ut2=$?
[ "$r_ci_ut" = 0 ] && [ "$r_ci_ut2" = 0 ]; r_ci_ut=$?
[ "$r_ci_ut" = 0 ] || tail -20 "$T/ci_kit_ut.out"
ok "Wave3A ci_kit_test.py 单测全过（python3 -m unittest scripts/ci_kit_test.py，${r_ci_ut}）" "$r_ci_ut"
cd "$T/r" || exit 2
CW="$T/ci_wire_proj"; mkdir -p "$CW/.github/workflows"
git -C "$CW" init -q; git -C "$CW" config user.name t; git -C "$CW" config user.email t@example.invalid
printf 'name: ci\non: [push]\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo hi\n' > "$CW/.github/workflows/ci.yml"
git -C "$CW" add -A; git -C "$CW" commit -qm init
bash "$F" ci --help > "$T/ci_help.out" 2>&1; r_ci_help=$?
grep -q 'audit' "$T/ci_help.out" && grep -q 'precheck' "$T/ci_help.out" && grep -q 'check' "$T/ci_help.out"; r_ci_help2=$?
bash "$F" ci -h >/dev/null 2>&1; r_ci_helph=$?
( cd "$CW" && bash "$F" ci init --json > "$T/ci_init.out" 2> "$T/ci_init.err" ); r_ci_init=$?
python3 - "$T/ci_init.out" "$CW" <<'PYCIINIT'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
root = sys.argv[2]
assert d.get("ok") is True and d.get("project") == "ci-wire-proj", d
assert os.path.isfile(os.path.join(root, ".factory", "ci-budget.json"))
assert os.path.isfile(os.path.join(root, ".agents", "skills", "ci-ci-wire-proj", "SKILL.md"))
for base in (".claude/skills", ".agent/skills"):
    p = os.path.join(root, base, "ci-ci-wire-proj")
    assert os.path.islink(p) and not os.path.isabs(os.readlink(p)), (base, os.readlink(p) if os.path.islink(p) else "")
PYCIINIT
r_ci_init2=$?
bash "$F" ci check --root "$CW" --json > "$T/ci_check.out" 2> "$T/ci_check.err"; r_ci_check=$?
python3 - "$T/ci_check.out" <<'PYCICHK'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True and d.get("totals", {}).get("macos_jobs") == 0, d
PYCICHK
r_ci_check2=$?
bash "$F" ci precheck --root="$CW" --json > "$T/ci_pre.out" 2> "$T/ci_pre.err"; r_ci_pre=$?
python3 - "$T/ci_pre.out" <<'PYCIPRE'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True, d
PYCIPRE
r_ci_pre2=$?
bash "$F" ci audit --help > "$T/ci_aud_help.out" 2>&1; r_ci_audh=$?
bash "$F" ci audit --root "$CW" --json > "$T/ci_audit.out" 2>&1; r_ci_aud=$?
has "$(cat "$T/ci_audit.out")" '不是 GitHub 仓库'; r_ci_audmsg=$?
bash "$F" ci check --bogus > "$T/ci_bogus.out" 2>&1; r_ci_bogus=$?
bash "$F" ci init --root > "$T/ci_bogus2.out" 2>&1; r_ci_bogus2=$?
# 子命令打错 / 不带参数 / 给的不是 git 工作树：当场报清楚用法，别落到 git -C 刷 fatal 再报“推送失败”
bash "$F" ci nosuchsub > "$T/ci_unk.out" 2>&1; r_ci_unk=$?
has "$(cat "$T/ci_unk.out")" '未知的 ci 子命令或不存在的工作树' && has "$(cat "$T/ci_unk.out")" 'audit | init | precheck | check' \
  && ! has "$(cat "$T/ci_unk.out")" 'fatal: cannot change to' && ! has "$(cat "$T/ci_unk.out")" '推送失败'; r_ci_unk2=$?
bash "$F" ci > "$T/ci_noarg.out" 2>&1; r_ci_noarg=$?
has "$(cat "$T/ci_noarg.out")" 'audit|init|precheck|check' && ! has "$(cat "$T/ci_noarg.out")" 'fatal:'; r_ci_noarg2=$?
mkdir -p "$T/notgit"
bash "$F" ci "$T/notgit" > "$T/ci_notgit.out" 2>&1; r_ci_notgit=$?
has "$(cat "$T/ci_notgit.out")" '未知的 ci 子命令或不存在的工作树' && ! has "$(cat "$T/ci_notgit.out")" '推送失败'; r_ci_notgit2=$?
# 仓库里的普通目录（不是工作树根）：不能沿父目录认成主仓库再强推，各状态都拦下
mkdir -p _tmp/not-a-wt
CIBH="$T/ci_pushbin"; mkdir -p "$CIBH"; REALGIT="$(command -v git)"; export REALGIT
cat > "$CIBH/git" <<'ECIGIT'
#!/bin/sh
case " $* " in *" push "*) echo "PUSH $*" >> "${CIPUSHLOG:?}"; exit 1;; esac
exec "$REALGIT" "$@"
ECIGIT
chmod +x "$CIBH/git"
ci_subdir() { local name="$1"; shift; CIPUSHLOG="$T/ci_push_$name.log" PATH="$CIBH:$PATH" bash "$F" ci "$@" > "$T/ci_sub_$name.out" 2>&1; local rc=$?
  has "$(cat "$T/ci_sub_$name.out")" '未知的 ci 子命令或不存在的工作树' && has "$(cat "$T/ci_sub_$name.out")" 'audit | init | precheck | check' \
    && ! has "$(cat "$T/ci_sub_$name.out")" 'fatal:' && ! has "$(cat "$T/ci_sub_$name.out")" '推送失败' \
    && [ ! -s "$T/ci_push_$name.log" ]; local c=$?
  [ "$rc" = 2 ] && [ "$c" = 0 ]; }
ci_subdir dot .; r_ci_subdot=$?
ci_subdir tmp _tmp; r_ci_subtmp=$?
ci_subdir plain not-a-wt; r_ci_subplain=$?
rmdir _tmp/not-a-wt 2>/dev/null
# 路径穿越回主检出（$ROOT 自己）与仓库外伪造 .git 文件：都要拦下，一次 push 也不许发
mkdir -p _tmp/sub
ci_subdir dotdot _tmp/..; r_ci_dotdot=$?
ci_subdir dotdotdot _tmp/../.; r_ci_dotdotdot=$?
ci_subdir subdotdot _tmp/sub/../..; r_ci_subdotdot=$?
mkdir -p "$T/forgedwt"; printf 'gitdir: %s/.git\n' "$T/r" > "$T/forgedwt/.git"
ci_subdir forged "$T/forgedwt"; r_ci_forged=$?
rmdir _tmp/sub 2>/dev/null
# 原有 fac ci <工作树> 向后兼容：照旧推送工作树并等 CI、汇报结果（假 gh / 假 sleep 不联网）
CIB="$T/ci_oldbin"; mkdir -p "$CIB"
cat > "$CIB/gh" <<'ECIGH'
#!/bin/sh
case "$*" in
  "run list -b main"*) echo "901 success abc1234";;
  "api repos/{owner}/{repo}") echo '{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}';;
  "run list --branch factory/ciold"*) echo "77 completed success";;
  *) echo 0;;
esac
exit 0
ECIGH
printf '#!/bin/sh\nexit 0\n' > "$CIB/sleep"; chmod +x "$CIB/gh" "$CIB/sleep"
mk ciold ciold
PATH="$CIB:$PATH" bash "$F" ci wt-ciold > "$T/ci_old.out" 2>&1; r_ci_old=$?
grep -q 'CI：77 completed success' "$T/ci_old.out"; r_ci_old2=$?
# 同一棵关联工作树换个写法（_tmp/ 前缀、绝对路径）也要照样放行推送并汇报 CI
PATH="$CIB:$PATH" bash "$F" ci _tmp/wt-ciold > "$T/ci_old_rel.out" 2>&1; r_ci_old_rel=$?
grep -q 'CI：77 completed success' "$T/ci_old_rel.out"; r_ci_old_rel2=$?
PATH="$CIB:$PATH" bash "$F" ci "$T/r/_tmp/wt-ciold" > "$T/ci_old_abs.out" 2>&1; r_ci_old_abs=$?
grep -q 'CI：77 completed success' "$T/ci_old_abs.out"; r_ci_old_abs2=$?
# 已登记工作树的 .git 被改写：指向主仓 .git、串指另一棵工作树的元数据，都要拦下且 0 次 push。
# 路径仍在 worktree list 里，只有回链能看出来；每回改完都用事先拷的副本恢复，不碰别的用例的工作树。
mk ciother ciother
ci_gbak="$T/ci_old_git.bak"; cp "$T/r/_tmp/wt-ciold/.git" "$ci_gbak"
ci_wtgit() { local name="$1"; shift; CIPUSHLOG="$T/ci_push_$name.log" PATH="$CIBH:$PATH" bash "$F" ci "$T/r/_tmp/wt-ciold" > "$T/ci_wt_$name.out" 2>&1; local rc=$?
  has "$(cat "$T/ci_wt_$name.out")" '未知的 ci 子命令或不存在的工作树' && has "$(cat "$T/ci_wt_$name.out")" 'audit | init | precheck | check' \
    && ! has "$(cat "$T/ci_wt_$name.out")" 'fatal:' && ! has "$(cat "$T/ci_wt_$name.out")" '推送失败' \
    && [ ! -s "$T/ci_push_$name.log" ]; local c=$?
  cp "$ci_gbak" "$T/r/_tmp/wt-ciold/.git"; [ "$rc" = 2 ] && [ "$c" = 0 ]; }
printf 'gitdir: %s/.git\n' "$T/r" > "$T/r/_tmp/wt-ciold/.git"
ci_wtgit forgedmain; r_ci_wtforged=$?
printf 'gitdir: %s/.git/worktrees/wt-ciother\n' "$T/r" > "$T/r/_tmp/wt-ciold/.git"
ci_wtgit crosslink; r_ci_wtcross=$?
git -C "$T/r" worktree remove --force "$T/r/_tmp/wt-ciother" 2>/dev/null; git -C "$T/r" branch -qD factory/ciother 2>/dev/null
git -C "$T/r" worktree remove --force "$T/r/_tmp/wt-ciold" 2>/dev/null; git -C "$T/r" branch -qD factory/ciold 2>/dev/null
[ "$r_ci_help" = 0 ] && [ "$r_ci_help2" = 0 ] && [ "$r_ci_helph" = 0 ] && [ "$r_ci_init" = 0 ] && [ "$r_ci_init2" = 0 ] \
  && [ "$r_ci_check" = 0 ] && [ "$r_ci_check2" = 0 ] && [ "$r_ci_pre" = 0 ] && [ "$r_ci_pre2" = 0 ] \
  && [ "$r_ci_audh" = 0 ] && [ "$r_ci_aud" = 1 ] && [ "$r_ci_audmsg" = 0 ] \
  && [ "$r_ci_bogus" = 2 ] && [ "$r_ci_bogus2" = 2 ] && [ "$r_ci_old" = 0 ] && [ "$r_ci_old2" = 0 ] \
  && [ "$r_ci_old_rel" = 0 ] && [ "$r_ci_old_rel2" = 0 ] && [ "$r_ci_old_abs" = 0 ] && [ "$r_ci_old_abs2" = 0 ] \
  && [ "$r_ci_wtforged" = 0 ] && [ "$r_ci_wtcross" = 0 ] \
  && [ "$r_ci_unk" = 2 ] && [ "$r_ci_unk2" = 0 ] && [ "$r_ci_noarg" = 2 ] && [ "$r_ci_noarg2" = 0 ] \
  && [ "$r_ci_notgit" = 2 ] && [ "$r_ci_notgit2" = 0 ] \
  && [ "$r_ci_subdot" = 0 ] && [ "$r_ci_subtmp" = 0 ] && [ "$r_ci_subplain" = 0 ] \
  && [ "$r_ci_dotdot" = 0 ] && [ "$r_ci_dotdotdot" = 0 ] && [ "$r_ci_subdotdot" = 0 ] && [ "$r_ci_forged" = 0 ]; r_ci_all=$?
this_r=$r_ci_all
[ "$r_ci_all" = 0 ] || { echo "--fac ci 接线 ${r_ci_help}/${r_ci_help2}/${r_ci_helph} init=${r_ci_init}/${r_ci_init2} check=${r_ci_check}/${r_ci_check2} pre=${r_ci_pre}/${r_ci_pre2} audit=${r_ci_audh}/${r_ci_aud}/${r_ci_audmsg} bogus=${r_ci_bogus}/${r_ci_bogus2} old=${r_ci_old}/${r_ci_old2}/${r_ci_old_rel}/${r_ci_old_rel2}/${r_ci_old_abs}/${r_ci_old_abs2} 已登记树伪造=${r_ci_wtforged}/${r_ci_wtcross} 未知子命令=${r_ci_unk}/${r_ci_unk2} 无参=${r_ci_noarg}/${r_ci_noarg2} 非 git 目录=${r_ci_notgit}/${r_ci_notgit2} 仓库内普通目录=${r_ci_subdot}/${r_ci_subtmp}/${r_ci_subplain} 穿越与伪造=${r_ci_dotdot}/${r_ci_dotdotdot}/${r_ci_subdotdot}/${r_ci_forged}--"; cat "$T/ci_init.err" "$T/ci_check.err" "$T/ci_pre.err" "$T/ci_audit.out" "$T/ci_old.out" "$T/ci_old_rel.out" "$T/ci_old_abs.out" "$T/ci_unk.out" "$T/ci_noarg.out" "$T/ci_notgit.out" "$T/ci_sub_dot.out" "$T/ci_sub_tmp.out" "$T/ci_sub_plain.out" "$T/ci_sub_dotdot.out" "$T/ci_sub_dotdotdot.out" "$T/ci_sub_subdotdot.out" "$T/ci_sub_forged.out" "$T/ci_wt_forgedmain.out" "$T/ci_wt_crosslink.out" 2>/dev/null | tail -30; }
ok "Wave3A fac ci 子命令族：init/check/precheck/audit --help 转发到 ci_kit，默认补 --root 且 --root/--root= 透传，未知参数退 2，audit 缺 GitHub 退 1；fac ci <wt> 原路径照旧推送并汇报 CI；未知子命令/无参数/非 git 目录/仓库内普通目录（.、_tmp、普通子目录）/路径穿越回主检出（_tmp/..、_tmp/../.、_tmp/sub/../..）/仓库外伪造 .git 文件/已登记工作树伪造主仓 .git 或串指别的元数据，均当场报用法退 2，不刷 fatal 也不报推送失败、0 次 push" "$this_r"

# fac adopt --json：项目有 .github/workflows/ 但缺 CI 预算/Skill/软链接时报缺口，fac ci init 补齐后消失
AD="$T/adopt_ci"; ADR="$AD/proj"; ADH="$AD/home"; mkdir -p "$ADR/.github/workflows" "$ADH" "$ADR/.factory"
printf 'name: ci\non: [push]\njobs: {}\n' > "$ADR/.github/workflows/ci.yml"
FAC_HOME="$ADH" FAC_AGY_HOOKS_FILE="$AD/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AD/no-claude.json" bash "$F" adopt --root "$ADR" --json > "$AD/miss.json" 2> "$AD/miss.err"; r_ad_miss=$?
python3 - "$AD/miss.json" <<'PYADCI'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
m = [x for x in d.get("missing") or [] if x.get("id") == "ci_skill"]
assert m and "fac ci init" in m[0].get("fix", ""), m
a = [x for x in d.get("audit") or [] if x.get("id") == "ci_skill"]
assert a and a[0].get("status") == "missing", a
PYADCI
r_ad_miss2=$?
bash "$F" ci init --root "$ADR" --json > "$AD/init.out" 2>&1; r_ad_init=$?
FAC_HOME="$ADH" FAC_AGY_HOOKS_FILE="$AD/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AD/no-claude.json" bash "$F" adopt --root "$ADR" --json > "$AD/ok.json" 2> "$AD/ok.err"; r_ad_ok=$?
python3 - "$AD/ok.json" <<'PYADCI2'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert not [x for x in d.get("missing") or [] if x.get("id") == "ci_skill"], d.get("missing")
a = [x for x in d.get("audit") or [] if x.get("id") == "ci_skill"]
assert a and a[0].get("status") == "ok", a
PYADCI2
r_ad_ok2=$?
[ "$r_ad_miss" = 0 ] && [ "$r_ad_miss2" = 0 ] && [ "$r_ad_init" = 0 ] && [ "$r_ad_ok" = 0 ] && [ "$r_ad_ok2" = 0 ]; r_ad=$?
this_r=$r_ad
[ "$r_ad" = 0 ] || { echo "--adopt ci ${r_ad_miss}/${r_ad_miss2}/${r_ad_init}/${r_ad_ok}/${r_ad_ok2}--"; cat "$AD/miss.err" "$AD/init.out" "$AD/ok.err" 2>/dev/null | tail -20; }
ok "Wave3A fac adopt：有 .github/workflows/ 缺 .factory/ci-budget.json / ci-<项目> Skill / 相对软链接时报 ci_skill 缺口并给 fac ci init；fac ci init 补齐后缺口消失" "$this_r"

# #127 正 regression 1：fac stop 终止带活跃 trial 锁的任务后立即释放 trial-active
T127="$T/t127_stop"; mkdir -p "$T127" "$CF/engine-faults"
python3 - "$H" "$PWD" <<'PY127T'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import enginefault
st = enginefault.default_state("engb")
st.update({"strikes": 1, "until": 0, "trial": {"job": "t127stop", "engine": "engb", "root": sys.argv[2], "started": time.time()}})
enginefault.write_state("engb", st)
PY127T
r_t127_prep=$?
python3 "$H/scripts/enginefault.py" trial-active engb >/dev/null 2>&1; r_t127_active=$?
mk t127wt t127wt
mkdir -p _tmp/factory/t127stop
printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/t127stop/brief.md
FAKE_SLEEP=30 bash "$F" run engb t127stop _tmp/wt-t127wt 60 调研 > "$T127/run.out" 2>&1 &
t127_p=$!
r_t127_ready=1
for i in $(seq 1 100); do
  t127_lf="$(ls "$CF/leases"/*__t127stop-engb 2>/dev/null | head -1)"
  if [ -n "$t127_lf" ] && [ -f "$t127_lf" ] && [ -f _tmp/factory/running/t127stop-engb ]; then r_t127_ready=0; break; fi
  sleep 0.1
done
bash "$F" stop t127stop --reason '回归停活' --json > "$T127/stop.json" 2> "$T127/stop.err"; r_t127_stop=$?
python3 - "$T127/stop.json" <<'PY127STOP'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d.get("ok") is True, d
tr = d.get("trials_released") or []
assert any(x.get("family") == "engb" and x.get("released") is True for x in tr), tr
assert any(x.get("engine") == "engb" and x.get("trial_released") is True for x in d.get("stopped") or []), d
PY127STOP
r_t127_json=$?
python3 "$H/scripts/enginefault.py" trial-active engb >/dev/null 2>&1; r_t127_gone=$?
r_t127_state=0
if [ "$r_t127_gone" = 0 ]; then r_t127_state=1; else
python3 - "$H" <<'PY127ST'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import enginefault
assert not (enginefault.read_state("engb").get("trial")), enginefault.read_state("engb")
PY127ST
r_t127_state=$?
fi
kill "$t127_p" 2>/dev/null || :; wait "$t127_p" 2>/dev/null || :
rm -f "$CF/engine-faults/engb.json"
git -C "$T/r" worktree remove --force "$T/r/_tmp/wt-t127wt" 2>/dev/null; git -C "$T/r" branch -qD factory/t127wt 2>/dev/null
rm -rf _tmp/factory/t127stop
[ "$r_t127_prep" = 0 ] && [ "$r_t127_active" = 0 ] && [ "$r_t127_ready" = 0 ] && [ "$r_t127_stop" = 0 ] \
  && [ "$r_t127_json" = 0 ] && [ "$r_t127_gone" != 0 ] && [ "$r_t127_state" = 0 ]; r_t127_1=$?
this_r=$r_t127_1
[ "$r_t127_1" = 0 ] || { echo "--127 stop prep=$r_t127_prep active=$r_t127_active ready=$r_t127_ready stop=$r_t127_stop json=$r_t127_json gone=$r_t127_gone state=$r_t127_state--"; cat "$T127/stop.err" "$T127/stop.json" "$T127/run.out" 2>/dev/null | tail -20; }
ok "Wave3A #127 fac stop：终止带活跃 trial 锁的任务后按引擎家族调用 release_trial 释放试用锁（JSON 记 trials_released/stopped.trial_released，enginefault trial-active 立即释放）" "$this_r"

# #127 正反 regression 2：patrol 清理失活孤儿 trial；在 running 或有活跃租约的、以及 --no-fix 都不动
PAT="$T/pat_trial"; PH="$PAT/home"; PR="$PAT/proj"; mkdir -p "$PH/dispatch" "$PH/engine-faults" "$PR/_tmp/factory/running" "$PAT"
: > "$PH/dispatch/off"
printf '999999 x 1\n' > "$PH/dispatch/alive"
sleep 30 &
pat_pid=$!
python3 - "$H" "$PR" "$PH" "$pat_pid" <<'PY127PAT'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import enginefault, placing
root, home, pid = sys.argv[2], sys.argv[3], int(sys.argv[4])
now = time.time()
for fam, job in (("famtrial", "ghostjob"), ("famrun", "livejob"), ("famtlease", "leasejob")):
    st = enginefault.default_state(fam)
    st.update({"strikes": 1, "until": 0, "trial": {"job": job, "engine": fam + "eng", "root": root, "started": now}})
    os.environ["FAC_HOME"] = home
    enginefault.write_state(fam, st)
open(os.path.join(root, "_tmp", "factory", "running", "livejob-engx"), "w").write("x\n")
row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": pid, "proc_start": placing.process_start(pid),
       "ts": now, "job": "leasejob", "engine": "engx", "role": "作者",
       "project": os.path.basename(root), "root": root, "place": "本机", "place_type": "local",
       "conn": "", "group": ""}
os.environ["FAC_HOME"] = home
placing.CFG = home
with placing.lease_lock():
    placing.write_lease(row)
PY127PAT
r_pat_prep=$?
FAC_HOME="$PH" python3 "$H/scripts/patrol.py" --once --json --root "$PR" > "$PAT/pat.json" 2> "$PAT/pat.err"; r_pat_rc=$?
python3 - "$PAT/pat.json" "$PH" <<'PY127PATCHK'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
healed = d.get("healed") or []
assert any(x.get("kind") == "orphan_trial" and x.get("id") == "famtrial" and x.get("job") == "ghostjob" for x in healed), healed
home = sys.argv[2]
def trial(fam):
    try:
        return json.load(open(os.path.join(home, "engine-faults", fam + ".json"), encoding="utf-8")).get("trial")
    except Exception:
        return None
assert not trial("famtrial"), trial("famtrial")
assert (trial("famrun") or {}).get("job") == "livejob", trial("famrun")
assert (trial("famtlease") or {}).get("job") == "leasejob", trial("famtlease")
PY127PATCHK
r_pat_chk=$?
# 再建一个孤儿，用 --no-fix 跑：不能释放
python3 - "$H" "$PR" "$PH" <<'PY127PAT2'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import enginefault
os.environ["FAC_HOME"] = sys.argv[3]
st = enginefault.default_state("famnofix")
st.update({"strikes": 1, "until": 0, "trial": {"job": "nofixjob", "engine": "famnofixeng", "root": sys.argv[2], "started": time.time()}})
enginefault.write_state("famnofix", st)
PY127PAT2
FAC_HOME="$PH" python3 "$H/scripts/patrol.py" --once --json --no-fix --root "$PR" > "$PAT/pat2.json" 2> "$PAT/pat2.err"; r_pat2_rc=$?
python3 - "$PH" <<'PY127PAT2CHK'
import json, os, sys
st = json.load(open(os.path.join(sys.argv[1], "engine-faults", "famnofix.json"), encoding="utf-8"))
assert (st.get("trial") or {}).get("job") == "nofixjob", st
PY127PAT2CHK
r_pat2_chk=$?
kill "$pat_pid" 2>/dev/null || :; wait "$pat_pid" 2>/dev/null || :
[ "$r_pat_prep" = 0 ] && [ "$r_pat_rc" = 0 ] && [ "$r_pat_chk" = 0 ] && [ "$r_pat2_rc" = 0 ] && [ "$r_pat2_chk" = 0 ]; r_t127_2=$?
this_r=$r_t127_2
[ "$r_t127_2" = 0 ] || { echo "--127 patrol prep=$r_pat_prep rc=$r_pat_rc chk=$r_pat_chk rc2=$r_pat2_rc chk2=$r_pat2_chk--"; cat "$PAT/pat.err" "$PAT/pat2.err" 2>/dev/null | tail -20; }
ok "Wave3A #127 patrol：自动释放不在 running 且无活跃租约的孤儿 trial 锁并记 healed；有 running 登记或有活跃租约的不动，--no-fix 只看不释放" "$this_r"

# #127 正反 regression 3：fac accept 把非作者家族的活跃 trial 锁算进 allrest（与 pump 同口径，不落 exit 75）；无 trial 有健康他家仍严格拒同家验收；alt 同家换档跳过 trial 引擎
mk t127acc t127acc
mkdir -p _tmp/factory/t127acc
printf '# 验收 t127acc\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/t127acc/brief.md
T127W="$T/r/_tmp/wt-t127acc"
python3 - "$H" "$PWD" <<'PY127ACC'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import enginefault
st = enginefault.default_state("enga")
st.update({"strikes": 1, "until": 0, "trial": {"job": "otherjob", "engine": "enga", "root": sys.argv[2], "started": time.time()}})
enginefault.write_state("enga", st)
PY127ACC
FAC_CROSS_FAMILY=strict FAC_AUTHOR=engb bash "$F" accept t127acc engb "$T127W" 60 > "$T/t127_acc_pos.out" 2>&1; r_ac_pos=$?
has "$(cat "$T/t127_acc_pos.out")" '另一家（enga）额度用完/在歇：等它，不降级同家验收' && [ "$r_ac_pos" != 75 ] && [ ! -e _tmp/factory/t127acc/accept.tsv ]; r_ac_pos2=$?
# 默认 prefer：非作者家族 enga 挂 trial 锁时 fac accept 直接放行 engb 并记“同家验收”
FAKE_VERDICT=VERIFIED FAC_AUTHOR=engb bash "$F" accept t127acc engb "$T127W" 60 > "$T/t127_acc_pref.out" 2>&1; r_ac_pref=$?
[ "$r_ac_pref" = 0 ] && [ "$(cut -f10 _tmp/factory/t127acc/accept.tsv 2>/dev/null)" = 同家验收 ] && [ "$(cut -f6 _tmp/factory/t127acc/accept.tsv 2>/dev/null)" = VERIFIED ]; r_ac_pref2=$?
rm -f _tmp/factory/t127acc/accept.tsv
rm -f "$CF/engine-faults/enga.json"
FAC_AUTHOR=engb bash "$F" accept t127acc engb "$T127W" 60 > "$T/t127_acc_neg.out" 2>&1; r_ac_neg=$?
has "$(cat "$T/t127_acc_neg.out")" '就是作者' && has "$(cat "$T/t127_acc_neg.out")" '换一家验' && ! has "$(cat "$T/t127_acc_neg.out")" '等它，不降级同家验收' && [ "$r_ac_neg" = 2 ] && [ ! -e _tmp/factory/t127acc/accept.tsv ]; r_ac_neg2=$?
# alt 同家换档：enga 长冷却 + 同家 engb-fast 挂 trial 锁；应跳过 engb-fast，仍用 engb 验
cp "$EN/engb" "$EN/engb-fast"; chmod +x "$EN/engb-fast"
mkdir -p "$CF/cooldown"
printf '%d 长冷却\n' "$(( $(date +%s) + 7200 ))" > "$CF/cooldown/enga"
python3 - "$H" "$PWD" <<'PY127ACC2'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import enginefault
st = enginefault.default_state("engb")
st.update({"strikes": 1, "until": 0, "trial": {"job": "otherjob", "engine": "engb", "root": sys.argv[2], "started": time.time()}})
enginefault.write_state("engb", st)
PY127ACC2
FAKE_VERDICT=VERIFIED FAC_AUTHOR=engb bash "$F" accept t127acc engb "$T127W" 60 > "$T/t127_acc_alt.out" 2>&1; r_ac_alt=$?
t127_eng="$(cut -f3 _tmp/factory/t127acc/accept.tsv 2>/dev/null)"
[ "$r_ac_alt" = 0 ] && [ "$t127_eng" = "engb" ]; r_ac_alt2=$?
rm -f "$EN/engb-fast" "$CF/cooldown/enga" "$CF/engine-faults/engb.json" "$CF/engine-faults/enga.json"
git -C "$T/r" worktree remove --force "$T/r/_tmp/wt-acc-t127acc" 2>/dev/null; git -C "$T/r" branch -qD acc/t127acc 2>/dev/null
git -C "$T/r" worktree remove --force "$T127W" 2>/dev/null; git -C "$T/r" branch -qD factory/t127acc 2>/dev/null
rm -rf _tmp/factory/t127acc _tmp/wt-t127acc
[ "$r_ac_pos" != 75 ] && [ "$r_ac_pos2" = 0 ] && [ "$r_ac_pref" = 0 ] && [ "$r_ac_pref2" = 0 ] && [ "$r_ac_neg" = 2 ] && [ "$r_ac_neg2" = 0 ] && [ "$r_ac_alt" = 0 ] && [ "$r_ac_alt2" = 0 ]; r_t127_3=$?
this_r=$r_t127_3
[ "$r_t127_3" = 0 ] || { echo "--127 accept pos=$r_ac_pos/$r_ac_pos2 pref=$r_ac_pref/$r_ac_pref2 neg=$r_ac_neg/$r_ac_neg2 alt=$r_ac_alt/$r_ac_alt2 eng=$t127_eng--"; cat "$T/t127_acc_pos.out" "$T/t127_acc_pref.out" "$T/t127_acc_neg.out" "$T/t127_acc_alt.out" 2>/dev/null | tail -30; }
ok "Wave3A #127 fac accept：strict 下非作者家族挂 trial 锁时计入 allrest（与 pump 同口径、不落 exit 75）；prefer 下直接放行同家验收并记同家验收；无 trial 且有健康他家仍严格拒同家验收；alt 同家换档跳过挂 trial 的引擎（${r_ac_pos}/${r_ac_pref}/${r_ac_neg}/${r_ac_alt}/${t127_eng:-无}）" "$this_r"

# --- 单拍多发：FAC_DISPATCH_STEP_MAX（默认 3，钳位 1..8）与项目剩余份额槽位 max(1, share_cap - running) 取 min；
#     默认一项目排 4 件时第一步 --max 3 同时派 3 件（不再每拍只能派 1 件）；health_score.py 纳入热重载 WATCHED_FILES
#     （负向：step_max_for 写死 1 / 不钳位 / 不看 running / WATCHED_FILES 漏 health_score.py，各断言红）
smax_out="$(python3 - "$H/scripts" <<'PYSM' 2>&1
import os, sys
sys.path.insert(0, sys.argv[1]); import dispatch
os.environ.pop("FAC_DISPATCH_STEP_MAX", None)
assert dispatch.step_max_cap() == 3, dispatch.step_max_cap()
os.environ["FAC_DISPATCH_STEP_MAX"] = "0"; assert dispatch.step_max_cap() == 1, dispatch.step_max_cap()
os.environ["FAC_DISPATCH_STEP_MAX"] = "99"; assert dispatch.step_max_cap() == 8, dispatch.step_max_cap()
os.environ["FAC_DISPATCH_STEP_MAX"] = "2"; assert dispatch.step_max_cap() == 2, dispatch.step_max_cap()
os.environ["FAC_DISPATCH_STEP_MAX"] = "abc"; assert dispatch.step_max_cap() == 3, dispatch.step_max_cap()
os.environ.pop("FAC_DISPATCH_STEP_MAX", None)
# 单项目默认权重 1：share_cap=3；running 0/1/2/3 -> 3/2/1/1
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 0}}) == 3
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 1}}) == 2
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 2}}) == 1
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 5}}) == 1
# 两项目等份：单拍 3 个槽位各分 1；权重 2:1 时 pb 分 2、pa 分 1
assert dispatch.project_share_cap({}, "/x/pa", 3, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.project_share_cap({"pb": 2}, "/x/pb", 3, projects=["/x/pa", "/x/pb"]) == 2
assert dispatch.project_share_cap({"pb": 2}, "/x/pa", 3, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.step_max_for("/x/pb", {"pb": 2}, {"/x/pb": {"inflight": 0}}, projects=["/x/pa", "/x/pb"]) == 2
assert dispatch.step_max_for("/x/pb", {"pb": 2}, {"/x/pb": {"inflight": 1}}, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.step_max_for("/x/pa", {"pb": 2}, {"/x/pa": {"inflight": 0}}, projects=["/x/pa", "/x/pb"]) == 1
# 暂停仍为 0
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 0}}, True) == 0
assert "health_score.py" in dispatch.WATCHED_FILES, dispatch.WATCHED_FILES
print("SMAXOK")
PYSM
)"; smax_rc=$?
case "$smax_out" in *SMAXOK*) smax_ok=0;; (*) smax_ok=1;; esac
[ "$smax_rc$smax_ok" = 00 ] || { echo "--单拍多发·helper--"; printf '%s\n' "$smax_out" | tail -20; }
ok "单拍多发：FAC_DISPATCH_STEP_MAX 默认 3、钳位 1..8、坏值回默认；份额槽位按份额权重分单拍槽位 max(1, share_cap - running) 与单拍上限取 min；暂停 0；health_score.py 纳入热重载" $(( smax_rc | smax_ok ))

# --- 越界钳位可见提示：FAC_DISPATCH_STEP_MAX 越界（0 / -1 / 99）钳到 1 / 1 / 8、写坏（abc）回默认 3，各往 stderr 提示恰好一行；
#     合法 1..8、空串、纯空白、没设不出声；同一个原值一进程只提一次（常驻循环不刷屏），换了新值照提。
#     project_share_cap 对调用方显式传的 step_max 走同一套钳位（0 / -5→1、99→8、认不出→3），单项目拿满 sm、结果不超 sm；
#     多项目按目录名去重、当前项目一定算一份、没在排的不占份、权重写坏/非正/NaN 按 1、每家下限 1；
#     running 到了或超过份额时单项目、多项目都至少 1 且不超 sm（环境变量钳到 1、钳到 8 各核一遍）
#     （负向：钳位不提示 / 同值每拍重提 / 显式 step_max=99 绕过 8 的边界（基线回 99）/ 写坏的 step_max 直接抛 ValueError，各断言红）
smaxc_out="$(python3 - "$H/scripts" <<'PYSMAXC' 2>&1
import contextlib, io, os, sys
sys.path.insert(0, sys.argv[1]); import dispatch
os.environ.pop("FAC_DISPATCH_STEP_MAX", None)
def cap(raw):
    """设 FAC_DISPATCH_STEP_MAX、读一次单拍上限，回 (上限, 这一行的 stderr)。"""
    err = io.StringIO()
    if raw is None:
        os.environ.pop("FAC_DISPATCH_STEP_MAX", None)
    else:
        os.environ["FAC_DISPATCH_STEP_MAX"] = raw
    with contextlib.redirect_stderr(err):
        n = dispatch.step_max_cap()
    return n, err.getvalue()
# 没设、空串、纯空白：默认 3，不出声
for raw in (None, "", "   "):
    n, err = cap(raw)
    assert n == 3 and err == "", (raw, n, err)
# 合法 1..8：原样生效，不出声
for v in range(1, 9):
    n, err = cap(str(v))
    assert n == v and err == "", (v, n, err)
# 越界 0 / -1 / 99：钳到 1 / 1 / 8，stderr 恰好一行“越界”提示，带变量名、原值、钳到的值、范围
for raw, want in (("0", 1), ("-1", 1), ("99", 8)):
    n, err = cap(raw)
    assert n == want, (raw, n)
    assert err.count("\n") == 1 and "FAC_DISPATCH_STEP_MAX" in err and "越界" in err and raw in err, (raw, err)
    assert "钳位到 %d" % want in err and "1..8" in err, (raw, err)
# 非法 abc：回默认 3，stderr 恰好一行“认不出”提示
n, err = cap("abc")
assert n == 3, n
assert err.count("\n") == 1 and "FAC_DISPATCH_STEP_MAX" in err and "认不出" in err and "abc" in err, err
assert "默认 3" in err and "1..8" in err, err
# 同一个原值再读不出声（常驻循环不刷屏）；换一个新值照提示
_, err2 = cap("99")
assert err2 == "", err2
n, err3 = cap("-5")
assert n == 1 and err3.count("\n") == 1 and "越界" in err3 and "-5" in err3, (n, err3)
os.environ.pop("FAC_DISPATCH_STEP_MAX", None)
# 调用方显式传的 step_max 走同一套钳位：0 / -5 钳到 1，99 钳到 8，认不出回默认 3，"5" 照用，None 读环境变量；单项目拿满 sm
for sm, want in ((0, 1), (-5, 1), (99, 8), ("abc", 3), ("5", 5), (None, 3), (8, 8), (1, 1)):
    got = dispatch.project_share_cap({}, "/x/pa", sm)
    assert got == want, (sm, got, want)
assert dispatch.project_share_cap({}, "/x/pa", 0, projects=["/x/pa"]) == 1
assert dispatch.project_share_cap({}, "/x/pa", 99, projects=["/x/pa"]) == 8
# 多项目按目录名去重（同一路径写两遍、别的目录下同名都算一个项目）：sm=8 等份各 4，不去重会算成 2
assert dispatch.project_share_cap({}, "/x/pa", 8, projects=["/x/pa", "/x/pb", "/x/pa"]) == 4
assert dispatch.project_share_cap({}, "/x/pa", 8, projects=["/x/pa", "/y/pa", "/x/pb"]) == 4
assert dispatch.project_share_cap({}, "/x/pb", 8, projects=["/x/pa", "/x/pb", "/x/pa"]) == 4
# 当前项目不在 projects 里也一定算一份：pa 权重 9、pb 没写按 1，总 10 → floor(8×0.9)=7，不超 sm；反过来 pb 只分到下限 1
assert dispatch.project_share_cap({"pa": 9}, "/x/pa", 8, projects=["/x/pb"]) == 7
assert dispatch.project_share_cap({"pa": 9}, "/x/pb", 8, projects=["/x/pa"]) == 1
# 这一轮只有 pb 一家在排：没在排的 pa 权重再大也不占份，pb 拿满
assert dispatch.project_share_cap({"pa": 9}, "/x/pb", 8, projects=["/x/pb"]) == 8
# 权重写坏、非正、NaN 都按 1：等份各 1；2:1 时 pa 2、pb 1；总份额拆开恰好是 sm
assert dispatch.project_share_cap({"pa": "x", "pb": None}, "/x/pa", 3, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.project_share_cap({"pa": 0, "pb": -3}, "/x/pb", 3, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.project_share_cap({"pa": float("nan"), "pb": 2}, "/x/pa", 3, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.project_share_cap({"pa": float("nan"), "pb": 2}, "/x/pb", 3, projects=["/x/pa", "/x/pb"]) == 2
assert dispatch.project_share_cap({"pa": 2, "pb": 1}, "/x/pa", 3, projects=["/x/pa", "/x/pb"]) == 2
assert dispatch.project_share_cap({"pa": 2, "pb": 1}, "/x/pb", 3, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.project_share_cap({}, "/x/pa", 8, projects=["/x/pa", "/x/pb"]) + dispatch.project_share_cap({}, "/x/pb", 8, projects=["/x/pa", "/x/pb"]) == 8
# 份不够分时每家下限 1（sm=1 两家、sm=2 三家都各 1）；三家分 8 各 2，总和不超 sm
assert dispatch.project_share_cap({}, "/x/pa", 1, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.project_share_cap({}, "/x/pa", 2, projects=["/x/pa", "/x/pb", "/x/pc"]) == 1
three = [dispatch.project_share_cap({}, r, 8, projects=["/x/pa", "/x/pb", "/x/pc"]) for r in ("/x/pa", "/x/pb", "/x/pc")]
assert three == [2, 2, 2], three
# projects 空/只给了 weights：按 weights 里的项目名分
assert dispatch.project_share_cap({"pa": 2, "pb": 1}, "/x/pa", 3) == 2
assert dispatch.project_share_cap({"pa": 2, "pb": 1}, "/x/pb", 3, projects=[]) == 1
# step_max_for：在跑的到了或超过份额，单项目、多项目都至少 1 且不超过 sm
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 3}}) == 1
assert dispatch.step_max_for("/x/pb", {"pb": 2}, {"/x/pb": {"inflight": 2}}, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.step_max_for("/x/pb", {"pb": 2}, {"/x/pb": {"inflight": 9}}, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.step_max_for("/x/pa", {"pb": 2}, {"/x/pa": {"inflight": 7}}, projects=["/x/pa", "/x/pb"]) == 1
# 环境变量钳到 1 时单拍最多 1、钳到 8 时按份额放大，多项目同一口径；暂停照旧 0
os.environ["FAC_DISPATCH_STEP_MAX"] = "1"
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 0}}) == 1
assert dispatch.step_max_for("/x/pb", {"pb": 2}, {"/x/pb": {"inflight": 0}}, projects=["/x/pa", "/x/pb"]) == 1
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 0}}, True) == 0
os.environ["FAC_DISPATCH_STEP_MAX"] = "99"
assert dispatch.step_max_for("/x/pa", {}, {"/x/pa": {"inflight": 0}}) == 8
assert dispatch.step_max_for("/x/pa", {"pb": 2}, {"/x/pa": {"inflight": 0}}, projects=["/x/pa", "/x/pb"]) == 2
assert dispatch.step_max_for("/x/pb", {"pb": 2}, {"/x/pb": {"inflight": 4}}, projects=["/x/pa", "/x/pb"]) == 1
os.environ.pop("FAC_DISPATCH_STEP_MAX", None)
print("SMAXCLAMPOK")
PYSMAXC
)"; smaxc_rc=$?
case "$smaxc_out" in *SMAXCLAMPOK*) smaxc_ok=0;; (*) smaxc_ok=1;; esac
[ "$smaxc_rc$smaxc_ok" = 00 ] || { echo "--越界钳位提示·helper--"; printf '%s\n' "$smaxc_out" | tail -20; }
ok "单拍上限钳位提示：FAC_DISPATCH_STEP_MAX 越界/写坏往 stderr 提示一行、同值不刷屏、合法值静默；显式 step_max 同口径钳位不绕边界；多项目按目录名去重、当前项目必算一份、份额下限 1 且不超单拍上限" $(( smaxc_rc | smaxc_ok ))

reset_disp
mkdir -p "$pa"; qj "$pa" a1; qj "$pa" a2; qj "$pa" a3; qj "$pa" a4
python3 "$DPY" --root "$pa" join >/dev/null
unset FAC_DISPATCH_STEP_MAX
CAP=4 run_disp
waitfor '[ -s "$T/steplog" ] && [ "$(awk "\$1==\"pa\" && \$3==\"launched=3\"" "$T/steplog" | wc -l | tr -d " ")" -ge 1 ]' 300; r1=$?
stop_disp
[ "$r1" = 0 ] && awk '$1=="pa" {print $2}' "$T/steplog" | head -1 | grep -qx 'max=3'; r2=$?
[ "$r1$r2" = 00 ] || { echo "--单拍多发 实跑--"; head -10 "$T/steplog" 2>/dev/null; head -20 "$T/disp.out" 2>/dev/null; }
ok "单拍多发：默认缺省时一个项目排队 4 件，一步就 --max 3 同时派出 3 件（不再每拍 1 件）" $r2

# --- 长串行依赖链提示：长度 >= 3 的线性 依赖： 链打印 Wave 0 纯契约先行件并行引导与示例路径（非链不误报）
rm -rf "$T/longchain" "$T/chain2"; mkdir -p "$T/longchain/a" "$T/longchain/b" "$T/longchain/c" "$T/longchain/d" "$T/chain2/a" "$T/chain2/b"
printf '角色：作者\n类型：主活\n地盘：lc/a/**\n预估：20 分 100 行\n# a\n' > "$T/longchain/a/brief.md"
printf '角色：作者\n类型：主活\n地盘：lc/b/**\n依赖：a\n预估：20 分 100 行\n# b\n' > "$T/longchain/b/brief.md"
printf '角色：作者\n类型：主活\n地盘：lc/c/**\n依赖：b\n预估：20 分 100 行\n# c\n' > "$T/longchain/c/brief.md"
printf '角色：作者\n类型：主活\n地盘：lc/d/**\n依赖：c\n预估：20 分 100 行\n# d\n' > "$T/longchain/d/brief.md"
printf '角色：作者\n类型：主活\n地盘：lc2/a/**\n预估：20 分 100 行\n# a\n' > "$T/chain2/a/brief.md"
printf '角色：作者\n类型：主活\n地盘：lc2/b/**\n依赖：a\n预估：20 分 100 行\n# b\n' > "$T/chain2/b/brief.md"
lc_out="$(bash "$F" split --graph --dir "$T/longchain" 2>&1)"; lc_rc=$?
lc_json="$(bash "$F" split --graph --json --dir "$T/longchain" 2>&1)"; lcj_rc=$?
c2_out="$(bash "$F" split --graph --dir "$T/chain2" 2>&1)"; c2_rc=$?
has "$lc_out" 'Wave 0' && has "$lc_out" '纯契约先行' && has "$lc_out" 'a -> b -> c -> d' && has "$lc_out" 'assets/examples/split-parallel-contracts.md' && ! has "$c2_out" 'Wave 0' && [ "$lc_rc" = 0 ] && [ "$lcj_rc" = 0 ] && [ "$c2_rc" = 0 ]; r1=$?
printf '%s\n' "$lc_json" | python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); sys.exit(0 if any(c==["a","b","c","d"] for c in (d.get("linear_chains") or [])) else 1)'; r2=$?
[ "$r1$r2" = 00 ] || { echo "--长串行链-- rc=$lc_rc/$lcj_rc/$c2_rc"; printf '%s\n' "$lc_out" | tail -25; }
ok "长串行链：>=3 件线性 依赖： 链在 fac split --graph 打 Wave 0 纯契约先行件引导与示例路径，JSON 带 linear_chains；2 件短链不误报" $(( r1 | r2 ))

# v0.16 发版前体验 T03：pump_rework 五道护栏对抗加固——
#   ① 多行断言 assert (\n x() == 1\n) 只改中间行为 True（这一行没有 assert 关键字）必拦；合法局部修复（改普通变量行、helper 写 return 值）放行；
#   ② 测试函数里新增早退 return / return None / if … return 必拦；
#   ③ 调用方传 fail_sig="" 或伪造串盖不掉实际失败指纹，同错连犯照样拦，不同错放行；调用方显式传的非空 fail_sig 与上轮一致同样算命中（含入参全空的老调用）；
#   ④ 正文含「阻断发布」必拦，「非阻断/无阻断/0 阻断/未阻断/不阻断/没有阻断」放行；
#   ⑤ 半坏 plan（"bad"、{"steps": []}、{"steps": "x"}、list）必拦并记审计。
#   （负向核对：--unified=0 改回去 ① 必红；去掉 return 检测 ② 必红；护栏③ 回到 fail_sig 优先 ③ 必红；不扫正文 ④ 必红；去掉结构检查 ⑤ 必红）
cat > "$T/t03.py" <<'PYT03'
import os, shutil, subprocess, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump_rework as pr
root = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    def git(*a, cwd=None):
        r = subprocess.run(["git", "-C", cwd or root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a), capture_output=True, text=True)
        assert r.returncode == 0, r.stderr
    def put(wt, text):
        p = os.path.join(wt, "tests", "test_a.py")
        open(p, "w", encoding="utf-8").write(text)
        git("add", "-A", cwd=wt); git("commit", "-qm", "返工", cwd=wt)
    git("init", "-q")
    os.makedirs(os.path.join(root, "tests"))
    BASE = ("def test_multi():\n    assert (\n        x() == 1\n    )\n\n\n"
            "def test_one():\n    assert 1 == 1\n    y = 1\n")
    open(os.path.join(root, "tests", "test_a.py"), "w", encoding="utf-8").write(BASE)
    git("add", "-A"); git("commit", "-qm", "init")
    def wt(name):
        w = os.path.join(root, "_tmp", "wt-" + name)
        os.makedirs(os.path.dirname(w), exist_ok=True)
        git("worktree", "add", "-q", "-b", "factory/" + name, w, "HEAD")
        return w
    # ① 多行断言 assert (\n x() == 1\n) 只把中间行改成 True：这一行没有 assert 关键字，--unified=0 时漏拦
    w = wt("ml"); put(w, BASE.replace("        x() == 1\n", "        True\n"))
    v = pr._test_diff_violation(w); assert v and "删 1 行" in v, ("多行断言中间行改 True 没拦", v)
    w = wt("mldel"); put(w, BASE.replace("        x() == 1\n", ""))
    assert pr._test_diff_violation(w), "删掉多行断言中间行没拦"
    # 正向：合法局部修复——测试函数里改普通变量行、给 helper 写带返回值的 return，断言没动
    w = wt("ok"); put(w, BASE.replace("    y = 1\n", "    y = 2\n") + "\n\ndef build_ctx():\n    return {\"a\": 1}\n")
    assert pr._test_diff_violation(w) == "", ("合法局部修复被误拦", pr._test_diff_violation(w))
    w = wt("ok2"); put(w, BASE.replace("    y = 1\n", "    y = build_ctx()\n") + "\n\ndef build_ctx():\n    return {\"a\": 1}\n")
    assert pr._test_diff_violation(w) == "", ("helper return 值 被误拦", pr._test_diff_violation(w))
    # ② 测试函数里新增早退 return 必拦
    for i, ret in enumerate(("        return\n", "        return None\n", "        if x():\n            return\n")):
        w = wt("ret%d" % i); put(w, BASE.replace("    assert 1 == 1\n", ret + "    assert 1 == 1\n"))
        v = pr._test_diff_violation(w); assert v and "早退 return" in v, ("测试函数新增早退 return 没拦", ret, v)
    # ③ 伪造/空 fail_sig 仍按实际指纹拦
    same = ["同一处局部失败"]
    sig = pr.fail_signature(findings=same, statuses=["FAIL"])
    for forged in ("", "forged", "abc"):
        ok, why = pr.check_auto_rework(max_rounds=2, rounds=1, statuses=["FAIL"], findings=same, last_fail_sig=sig, fail_sig=forged, audit=False)
        assert not ok and "护栏③" in why and "同错连犯两轮" in why, ("伪造 fail_sig 绕过了同错拦截", forged, ok, why)
    plan = {"steps": {"审查": {"status": "FAIL", "findings": [{"severity": "中", "where": "src/a.py:1", "what": "同一处局部失败"}]}}}
    psig = pr.fail_signature(plan=plan)
    for forged in ("", psig[:4] + "x"):
        ok, why = pr.check_auto_rework(max_rounds=2, rounds=1, plan=plan, last_fail_sig=psig, fail_sig=forged, audit=False)
        assert not ok and "护栏③" in why, ("plan 下伪造 fail_sig 绕过了同错拦截", forged, ok, why)
    other = pr.fail_signature(findings=["另一处局部失败"], statuses=["FAIL"])
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=1, statuses=["FAIL"], findings=["另一处局部失败"], last_fail_sig=sig, fail_sig=other, audit=False)
    assert ok and "五道护栏通过" in why, ("不同错不该被拦", ok, why)
    # 入参带了 findings，调用方显式传的非空 fail_sig 仍与上轮一致：同样算同错命中（不只是入参全空时才沿用）
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=1, statuses=["FAIL"], findings=["另一处局部失败"], last_fail_sig=sig, fail_sig=sig, audit=False)
    assert not ok and "护栏③" in why and "同错连犯两轮" in why, ("显式 fail_sig 与上轮一致没拦", ok, why)
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=1, last_fail_sig="abc", fail_sig="abc", audit=False)
    assert not ok and "护栏③" in why, ("入参全空时显式传的同一指纹该沿用（兼容老调用）", ok, why)
    # ④ 正文含「阻断发布」必拦，「非阻断 / 无阻断 / 0 阻断 / 未阻断」放行
    for what in ("这个问题会阻断发布", "[中] 改动 阻断上线流程", "门禁阻断"):
        ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=[{"severity": "中", "where": "src/a.py:1", "what": what}], audit=False)
        assert not ok and "护栏②" in why and "阻断" in why, ("正文含阻断没拦", what, ok, why)
    for what in ("非阻断，只是提示", "无阻断项", "0 阻断", "未阻断流程", "不阻断发布", "没有阻断", "0个阻断"):
        ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=[{"severity": "中", "where": "src/a.py:1", "what": what}], audit=False)
        assert ok, ("否定语境的阻断被误拦", what, why)
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], problems=["发布被阻断，要先修"], audit=False)
    assert not ok and "护栏②" in why, ("problem 串含阻断没拦", ok, why)
    # ⑤ 半坏 plan 必拦（验收 F1 第 3 轮返工补：空 plan、steps 缺失/为空、步骤值不是 dict、FAIL 步骤旁边带坏步骤，以前当成「没有失败步骤」放行）
    for bad in ("bad", {"steps": []}, {"steps": "x"}, [1, 2], {}, {"foo": 1}, {"steps": {}}, {"steps": {"审查": "bad"}},
                {"steps": {"审查": None}}, {"steps": {"审查": []}}, {"steps": {"审查": {"status": "FAIL"}, "验收": "bad"}}):
        ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, plan=bad, audit=False)
        assert not ok and "护栏①" in why and "结构损坏" in why, ("半坏 plan 没拦", bad, ok, why)
    # ⑤b 结构合法但没有任何明确 FAIL（status 为空、只有 PASS/SKIP、带显式 findings 也一样）同样拦在护栏①；合法含 FAIL 的局部缺陷 plan 照常放行
    for nofail in ({"steps": {"审查": {}}}, {"steps": {"审查": {"status": "PASS"}}}, {"steps": {"审查": {"status": "SKIP"}}}):
        ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, plan=nofail, audit=False)
        assert not ok and "护栏①" in why and "没有明确 FAIL" in why and "结构损坏" not in why, ("无明确 FAIL 的 plan 没拦", nofail, ok, why)
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, plan={"steps": {"审查": {"status": "PASS"}}}, findings=["x"], audit=False)
    assert not ok and "护栏①" in why and "没有明确 FAIL" in why, ("只有 PASS 的 plan 带显式 findings 绕过了护栏①", ok, why)
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, audit=False, plan={"steps": {
        "审查": {"status": "FAIL", "block": False, "findings": [{"severity": "中", "where": "tests/test_a.py:3", "what": "局部单测断言失败", "expect": "改对"}]},
        "验收": {"status": "PASS"}, "CI": {"status": "SKIP"}}})
    assert ok and "五道护栏通过" in why, ("合法含 FAIL 的局部缺陷 plan 被误拦", ok, why)
    # ⑤c plan=None 的老调用（decide、pump_b/dloop 既有断言）照旧：显式 statuses=["FAIL"]+findings 放行，只有 PASS 拦
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, statuses=["FAIL"], findings=["tests/test_a.py:12 断言失败"], audit=False)
    assert ok, ("老调用 plan=None 被误拦", ok, why)
    ok, why = pr.check_auto_rework(max_rounds=2, rounds=0, statuses=["PASS"], audit=False)
    assert not ok and "没有明确 FAIL" in why, ("老调用只有 PASS 没拦", ok, why)
    ev = tempfile.mkdtemp(dir=os.path.abspath(T))
    os.makedirs(os.path.join(ev, ".factory"))
    ok, why = pr.check_auto_rework(root=ev, thing="broken", max_rounds=2, rounds=0, plan={"steps": []})
    assert not ok and os.path.isfile(os.path.join(ev, ".factory", "pump", "events.jsonl")), "结构损坏没记审计"
    ok, why = pr.check_auto_rework(root=ev, thing="empty", max_rounds=2, rounds=0, plan={})
    assert not ok, ("空 plan 没拦", ok, why)
    ev_text = open(os.path.join(ev, ".factory", "pump", "events.jsonl"), encoding="utf-8").read()
    assert "自动返工升级" in ev_text and "empty" in ev_text and "结构损坏" in ev_text, "空 plan 拦停没记审计"
    print("T03OK")
finally:
    shutil.rmtree(root, ignore_errors=True)
PYT03
python3 "$T/t03.py" "$H" "$T" > "$T/t03.out" 2>&1; t03_rc=$?
grep -qx T03OK "$T/t03.out"; r=$?
[ "$r" = 0 ] || { echo "--T03 pump_rework 护栏 rc=$t03_rc--"; tail -8 "$T/t03.out"; }
ok "T03 pump_rework 五道护栏对抗加固：多行断言改中间行、测试函数新增早退 return、伪造/空 fail_sig、正文含阻断、半坏 plan（含空 plan、缺/空 steps、步骤值不是 dict、FAIL 步骤旁带坏步骤）全拦；结构合法但没有明确 FAIL 步骤同样拦；合法局部修复、helper return 值、否定语境的阻断、plan=None 老调用放行" "$r"

# v0.17 Wave 2 CGP（返工版）：巡检周期只做「已有 .codegraph/ 的非阻断增量 sync」（patrol._sync_project_codegraph，真 codegraph 模块 + 假 CLI）——
#   已有 .codegraph/ 的普通仓库与 .git 文件仓库（worktree / --separate-git-dir）都真跑增量 sync 并写 state["codegraph_sync"] 冷却时间戳，
#   FAC_PATROL_CG_SYNC_S=0 关闭；冷却窗口内第 2 拍零调用、零子进程；超窗后再次触发；
#   无 .codegraph/ 或半截空壳 .codegraph/（假 sync 报 not initialized）时巡检绝不调 init（0 次 init、不生成 .partial）；
#   另一进程持 root.lock 3 秒时当拍 <1.0 秒返回 None 且不写时间戳（非阻断）；
#   fix=False、FAC_CODEGRAPH=off、Tier 3、非 .git 目录 都零调用零子进程跳过；同步失败只记一行 patrol.jsonl、不告警、时间戳照记；
#   同步抛异常不挡巡检返回、不记时间戳；
#   impact_chains._query_graph_signals（= 自动图谱信号入口）：ens={"ok": False, "synced": True} 仍调 affected()，ens ok=False 且没 synced=True 早退并留原始降级原因。
#   （负向核对：撤掉 _sync_project_codegraph 的 allow_global_auto_init=False/非阻断，锁占那段必红；改回 .git isdir 判定，.git 文件那段必红；
#     改回 ok=False 一律早退，F3 那段必红）
cat > "$T/cgpat.py" <<'PYCGP'
import json, os, shutil, subprocess, sys, tempfile, time
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
base = tempfile.mkdtemp(dir=os.path.abspath(T))
try:
    import codegraph, impact_chains, impact as impact_mod, patrol
    bin_ = os.path.join(base, "bin"); os.makedirs(bin_)
    # 假 codegraph：认 status / init / sync；每次调用往 .codegraph/.calls 记一行、往 bin_ 下的 calls.log 记全局一行（无 .codegraph/ 仓也留痕）；
    # init 时另写一个 .codegraph/.init-calls 并把 .codegraph/partial-init.partial 落盘，便于核对「巡检绝不调 init」；
    # CG_PAT_FAIL 时 sync 报错退 1（像真 CLI 报未初始化那样退非 0）
    with open(os.path.join(bin_, "codegraph"), "w", encoding="utf-8") as f:
        f.write("#!/usr/bin/env python3\nimport json, os, sys\na = sys.argv[1:]\n"
                "with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'calls.log'), 'a') as f: f.write(' '.join(a[:1]) + '\\n')\n"
                "if a[:1] == ['init']:\n"
                "    os.makedirs('.codegraph', exist_ok=True)\n"
                "    open('.codegraph/.init-calls', 'a').write(' '.join(a) + '\\n')\n"
                "    open('.codegraph/partial-init.partial', 'w').write('x')\n"
                "if a[:1] in (['sync'], ['init']):\n"
                "    os.makedirs('.codegraph', exist_ok=True)\n"
                "    with open('.codegraph/.calls', 'a') as f: f.write(' '.join(a[:1]) + '\\n')\n"
                "if a[:1] == ['sync'] and os.environ.get('CG_PAT_FAIL'): sys.stderr.write('Error: CodeGraph not initialized'); sys.exit(1)\n"
                "print(json.dumps({'ok': True, 'pendingChanges': {'added': 0, 'modified': 0, 'removed': 0}, 'worktreeMismatch': None, "
                "'rebuildInProgress': False, 'index': {'state': 'complete', 'filesNeedingReindex': 0}}))\n")
    os.chmod(os.path.join(bin_, "codegraph"), 0o755)
    for k in list(os.environ):
        if k.startswith(("FAC_CODEGRAPH", "FAC_PATROL_CG", "FAC_SPANNERCG", "CG_PAT")): os.environ.pop(k, None)
    os.environ.update({"FAC_CODEGRAPH_BIN": os.path.join(bin_, "codegraph"), "FAC_PATROL_DESKTOP_NOTIFY": "off", "FAC_NOTIFY_CMD": ""})
    def repo(name, n=60):
        r = os.path.join(base, name); os.makedirs(os.path.join(r, ".factory", "queue"))
        for i in range(n):
            with open(os.path.join(r, "m%02d.py" % i), "w", encoding="utf-8") as f: f.write("def run():\n    return %d\n" % i)
        for a in (("init", "-q"), ("add", "-A"), ("-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "commit", "-qm", "init")):
            p = subprocess.run(["git", "-C", r] + list(a), capture_output=True, text=True); assert p.returncode == 0, p.stderr
        return r
    def home(name, auth=True):
        h = os.path.join(base, name); os.makedirs(os.path.join(h, "dispatch"))
        with open(os.path.join(h, "dispatch", "off"), "w", encoding="utf-8") as f: f.write("")   # 不拉起调度室
        if auth:
            with open(os.path.join(h, "codegraph-configured"), "w", encoding="utf-8") as f: f.write("mcp_installed: true\n")
        return h
    real_sync, real_run = codegraph.sync_root_index, codegraph._run
    syncs, subs = [], []
    def spy_sync(*a, **k): syncs.append(a[0]); return real_sync(*a, **k)
    def spy_run(*a, **k): subs.append(a[0][:2]); return real_run(*a, **k)
    codegraph.sync_root_index, codegraph._run = spy_sync, spy_run
    cycle = lambda h, r, now, fix=True: patrol.run_cycle(roots=[r], fix=fix, notify=False, fac_home=h, now=now)
    calls = lambda r: ([c for c in open(os.path.join(r, ".codegraph", ".calls"), encoding="utf-8").read().split() if c in ("init", "sync")]   # sync 过了以后还有 status，不数
                       if os.path.isfile(os.path.join(r, ".codegraph", ".calls")) else [])
    init_calls = lambda r: (open(os.path.join(r, ".codegraph", ".init-calls"), encoding="utf-8").read().splitlines()
                            if os.path.isfile(os.path.join(r, ".codegraph", ".init-calls")) else [])
    stamps = lambda h: (json.load(open(os.path.join(patrol.patrol_dir(h), "notify-state.json"), encoding="utf-8")).get("codegraph_sync")
                        if os.path.isfile(os.path.join(patrol.patrol_dir(h), "notify-state.json")) else None)
    notes = lambda h: [json.loads(l) for l in open(os.path.join(patrol.patrol_dir(h), "patrol.jsonl"), encoding="utf-8")] if os.path.isfile(os.path.join(patrol.patrol_dir(h), "patrol.jsonl")) else []
    cg_alerts = lambda res: [a for a in res["alerts"] if "codegraph" in str(a.get("kind"))]
    cg_healed = lambda res: [h["kind"] for h in res["healed"] if str(h.get("kind", "")).startswith("codegraph")]
    t0 = 1700000000.0
    # --- 1. 已有 .codegraph/ 的普通仓库：只做增量 sync、写冷却时间戳、冷却内零调用、FAC_PATROL_CG_SYNC_S=0 关闭 ---
    HA, R = home("home-auth"), repo("tier1-have")
    os.makedirs(os.path.join(R, ".codegraph")); open(os.path.join(R, ".codegraph", "index.db"), "w").write("x")   # 已有索引（只 sync，不建库）
    res = cycle(HA, R, t0)
    assert syncs == [R] and calls(R) == ["sync"] and not init_calls(R), (syncs, calls(R), init_calls(R))
    assert stamps(HA) == {R: t0} and cg_healed(res) == [] and cg_alerts(res) == [], (stamps(HA), cg_healed(res), res["alerts"])
    assert not res["projects"]["tier1-have"].get("error"), res["projects"]
    syncs.clear(); subs.clear(); res = cycle(HA, R, t0 + 899)
    assert syncs == [] and subs == [] and calls(R) == ["sync"], (syncs, subs, calls(R))   # 冷却窗口内：零调用、零子进程
    syncs.clear(); subs.clear(); res = cycle(HA, R, t0 + 900)
    assert syncs == [R] and calls(R) == ["sync", "sync"], (syncs, calls(R))   # 超窗：再次增量 sync
    assert stamps(HA) == {R: t0 + 900} and cg_healed(res) == [] and cg_alerts(res) == [], (stamps(HA), cg_healed(res))
    rows = [x for x in notes(HA) if x.get("kind") == "codegraph_sync"]
    assert len(rows) == 2 and rows[-1]["project"] == "tier1-have" and "已增量同步" in rows[-1]["detail"], rows   # 普通同步只记一行，不进 healed
    assert not any(x.get("kind", "").startswith("codegraph_") and x.get("kind") != "codegraph_sync" for x in notes(HA)), notes(HA)
    syncs.clear(); subs.clear(); cycle(HA, R, t0 + 50000, fix=False)
    assert syncs == [] and subs == [], (syncs, subs)   # 只看不修：不同步
    os.environ["FAC_PATROL_CG_SYNC_S"] = "0"
    syncs.clear(); subs.clear(); cycle(HA, R, t0 + 60000)
    assert syncs == [] and subs == [] and stamps(HA) == {R: t0 + 900}, (syncs, subs, stamps(HA))   # 0 关闭
    os.environ.pop("FAC_PATROL_CG_SYNC_S"); os.environ["FAC_CODEGRAPH"] = "off"
    syncs.clear(); subs.clear(); cycle(HA, R, t0 + 61000)
    assert syncs == [] and subs == [], (syncs, subs)
    os.environ.pop("FAC_CODEGRAPH")
    # --- 2. .git 是文件（worktree / --separate-git-dir）：不被静默跳过，照常增量 sync ---
    HB = home("home-gitfile")
    RW = repo("gitfile-main")
    WT = os.path.join(base, "gitfile-worktree")
    p = subprocess.run(["git", "-C", RW, "worktree", "add", "-q", "-b", "wtbranch", WT], capture_output=True, text=True)
    assert p.returncode == 0 and os.path.isfile(os.path.join(WT, ".git")) and not os.path.isdir(os.path.join(WT, ".git")), (p.stderr, os.path.join(WT, ".git"))
    os.makedirs(os.path.join(WT, ".codegraph")); open(os.path.join(WT, ".codegraph", "index.db"), "w").write("x")
    syncs.clear(); subs.clear(); res = cycle(HB, WT, t0)
    assert syncs == [WT] and calls(WT) == ["sync"] and not init_calls(WT), (syncs, calls(WT), init_calls(WT))
    assert stamps(HB) == {WT: t0}, stamps(HB)
    RS = os.path.join(base, "gitfile-sep"); os.makedirs(RS)
    sep = os.path.join(base, "sep-gitdir")
    p = subprocess.run(["git", "init", "-q", "--separate-git-dir", sep, RS], capture_output=True, text=True); assert p.returncode == 0, p.stderr
    for i in range(60):
        with open(os.path.join(RS, "m%02d.py" % i), "w", encoding="utf-8") as f: f.write("def run():\n    return %d\n" % i)
    os.makedirs(os.path.join(RS, ".factory", "queue"), exist_ok=True)
    for a in (["git", "-C", RS, "add", "-A"],
              ["git", "-C", RS, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "commit", "-qm", "init"]):
        p = subprocess.run(a, capture_output=True, text=True); assert p.returncode == 0, (a, p.stderr)
    assert os.path.isfile(os.path.join(RS, ".git")) and not os.path.isdir(os.path.join(RS, ".git")), os.path.join(RS, ".git")
    os.makedirs(os.path.join(RS, ".codegraph")); open(os.path.join(RS, ".codegraph", "index.db"), "w").write("x")
    syncs.clear(); subs.clear(); res = cycle(HB, RS, t0)
    assert syncs == [RS] and calls(RS) == ["sync"] and stamps(HB) == {WT: t0, RS: t0}, (syncs, calls(RS), stamps(HB))
    # --- 3. 验收 F1 / 审查 F2：无 .codegraph/ 与半截空壳 .codegraph/（sync 报 not initialized）时巡检绝不调 init ---
    HN, RN = home("home-noindex"), repo("tier1-noidx")
    syncs.clear(); subs.clear(); res = cycle(HN, RN, t0 + 1000)
    assert syncs == [] and subs == [] and init_calls(RN) == [] and not os.path.exists(os.path.join(RN, ".codegraph")), (syncs, subs, init_calls(RN))
    assert not (stamps(HN) or {}) and not res["projects"]["tier1-noidx"].get("error") and cg_healed(res) == [], (stamps(HN), res["projects"], res["healed"])
    RH = repo("tier1-halfempty"); os.makedirs(os.path.join(RH, ".codegraph"))   # 半截空壳：有目录没索引
    os.environ["CG_PAT_FAIL"] = "1"   # 假 sync 报 CodeGraph not initialized 退 1
    syncs.clear(); subs.clear(); res = cycle(HA, RH, t0 + 2000)
    assert syncs == [RH] and calls(RH) == ["sync"] and init_calls(RH) == [], (syncs, calls(RH), init_calls(RH))
    assert not os.path.exists(os.path.join(RH, ".codegraph", "partial-init.partial")), "巡检绝不该调 init"
    assert stamps(HA).get(RH) == t0 + 2000 and cg_alerts(res) == [] and cg_healed(res) == [], (stamps(HA), res["alerts"], res["healed"])
    assert "没同步成" in [x for x in notes(HA) if x.get("kind") == "codegraph_sync"][-1]["detail"], notes(HA)[-1]   # 失败只记一行
    os.environ.pop("CG_PAT_FAIL")
    # --- 4. 审查 F1：另一进程持 root.lock 3 秒时，_sync_project_codegraph <1.0 秒返回 None 且不写 state["codegraph_sync"][root] ---
    HL, RL = home("home-lock"), repo("tier1-lock")
    os.makedirs(os.path.join(RL, ".codegraph")); open(os.path.join(RL, ".codegraph", "index.db"), "w").write("x")
    lockp = os.path.join(RL, "_tmp", "factory", "cg-cache", "root.lock"); os.makedirs(os.path.dirname(lockp), exist_ok=True)
    holder = subprocess.Popen([sys.executable, "-c",
        "import fcntl, sys, time\n"
        "f = open(sys.argv[1], 'a+b')\n"
        "fcntl.flock(f.fileno(), fcntl.LOCK_EX)\n"
        "sys.stdout.write('locked\\n'); sys.stdout.flush()\n"
        "time.sleep(3)\n", lockp], stdout=subprocess.PIPE, text=True)
    try:
        assert holder.stdout.readline().strip() == "locked", "子进程没拿到 root.lock"
        st = {"codegraph_sync": {}}
        t1 = time.monotonic()
        out = patrol._sync_project_codegraph(RL, st, t0 + 3000, HL, "cyc-lock", [])
        dt = time.monotonic() - t1
    finally:
        holder.wait(timeout=10)
    assert out is None and dt < 1.0, (out, dt)
    assert st.get("codegraph_sync") == {}, st   # 锁被占：不写时间戳，下拍继续重试
    assert calls(RL) == [] or "init" not in calls(RL), calls(RL)
    st2 = {"codegraph_sync": {}}
    out2 = patrol._sync_project_codegraph(RL, st2, t0 + 3000, HL, "cyc-lock2", [])
    assert isinstance(out2, dict) and out2.get("synced") is True and st2["codegraph_sync"] == {RL: t0 + 3000}, (out2, st2)   # 锁放掉后照常同步
    # --- 5. 失败只记一行、不告警；异常不挡巡检返回、不记时间戳 ---
    os.environ["CG_PAT_FAIL"] = "1"
    syncs.clear(); subs.clear(); res = cycle(HA, R, t0 + 70000)
    assert syncs == [R] and not res["projects"]["tier1-have"].get("error") and cg_alerts(res) == [] and cg_healed(res) == [], (syncs, res["projects"], res["alerts"])
    assert stamps(HA).get(R) == t0 + 70000 and "没同步成" in [x for x in notes(HA) if x.get("kind") == "codegraph_sync"][-1]["detail"], stamps(HA)   # 降级也算真跑过
    os.environ.pop("CG_PAT_FAIL")
    def boom(*a, **k): raise RuntimeError("图谱炸了")
    codegraph.sync_root_index = boom
    try:
        res = cycle(HA, R, t0 + 80000)
        assert res.get("cycle_id") and not res["projects"]["tier1-have"].get("error") and res["projects"]["tier1-have"]["root"] == R and cg_alerts(res) == [], res
    finally:
        codegraph.sync_root_index = spy_sync
    assert stamps(HA).get(R) == t0 + 70000, stamps(HA)   # 没跑成：不记时间戳，下拍照常再试
    # --- 6. Tier 3 与非 .git 目录：跳过 ---
    R3, ND = repo("tier3-small", 3), os.path.join(base, "plaindir"); os.makedirs(ND)
    os.makedirs(os.path.join(R3, ".codegraph"))
    syncs.clear(); subs.clear(); cycle(HA, R3, t0 + 20000); cycle(HA, ND, t0 + 20000)
    assert syncs == [] and subs == [] and not os.path.isfile(os.path.join(R3, ".codegraph", ".calls")), (syncs, subs)   # Tier 3、非 .git 目录：跳过
    # --- 7. 审查 F3：ens ok=False 但 synced=True 仍调 affected()；ok=False 且没 synced=True 早退并保留原始原因 ---
    GC_ROOT = repo("graphchain", 60)
    open(os.path.join(GC_ROOT, ".factory", "impact.json"), "w", encoding="utf-8").write(json.dumps(
        {"rules": [{"paths": ["src/feat.py"], "tests": ["tests/test_feat.py"], "features": []}],
         "leaf_ui_paths": ["ui/**"], "chains": [{"id": "feat", "paths": ["src/feat.py"], "contracts": [], "maps": [], "assertions": []}]}) + "\n")
    gcfg = impact_mod.graph_config(GC_ROOT); files = ["ui/x.js"]
    seen = []
    real_status, real_ens, real_aff, real_imp = codegraph.status, codegraph.ensure_worktree_index, codegraph.affected, codegraph.impact
    calls_seen = []
    def spy(name, ret):
        def f(*a, **k): calls_seen.append(name); return ret
        return f
    try:
        codegraph.status = spy("st", {"provider": "codegraph", "ok": True, "fresh": True, "complete": True})
        codegraph.affected = spy("aff", {"provider": "codegraph", "ok": True, "fresh": True, "complete": True,
                                         "covered_files": ["ui/x.js"], "uncovered_files": [], "callers": [], "tests": []})
        codegraph.impact = spy("imp", {"ok": True, "provider": "codegraph"})
        codegraph.ensure_worktree_index = spy("ens", {"ok": False, "synced": True, "provider": "codegraph", "degraded_reason": "status 偶发超时"})
        sig, meta = impact_chains._query_graph_signals(GC_ROOT, GC_ROOT, "origin/main", files, gcfg)
        assert "aff" in calls_seen and "imp" in calls_seen, calls_seen   # synced=True 仅 status 挂了：照常查 affected/impact
        assert meta.get("provider") == "codegraph" or meta.get("fresh") is True, meta
        calls_seen.clear()
        why = "未建库"
        codegraph.ensure_worktree_index = spy("ens", {"ok": False, "degraded_reason": why})
        sig2, meta2 = impact_chains._query_graph_signals(GC_ROOT, GC_ROOT, "origin/main", files, gcfg)
        assert calls_seen == ["st", "ens"] and sig2 == {} and meta2 == {"provider": "none", "fresh": False, "degraded_reason": why}, (calls_seen, sig2, meta2)   # 查 status 之后进 ens 早退：affected/impact 零调用
    finally:
        codegraph.status, codegraph.ensure_worktree_index, codegraph.affected, codegraph.impact = real_status, real_ens, real_aff, real_imp
    print("CGPATOK")
finally:
    codegraph.sync_root_index, codegraph._run = real_sync, real_run
    shutil.rmtree(base, ignore_errors=True)
PYCGP
python3 "$T/cgpat.py" "$H" "$T" > "$T/cgpat.out" 2>&1; cgpat_rc=$?
grep -qx CGPATOK "$T/cgpat.out"; r=$?
[ "$r" = 0 ] || { echo "--CGP 巡检周期同步 CodeGraph rc=$cgpat_rc--"; tail -8 "$T/cgpat.out"; }
ok "CGP 巡检周期同步主仓 CodeGraph（返工）：已有 .codegraph/ 的普通仓库与 .git 文件仓库（worktree / --separate-git-dir）都增量 sync 并写冷却时间戳、FAC_PATROL_CG_SYNC_S=0 关；无索引/半截空壳绝不调 init（0 次 init、不生成 .partial）；root.lock 被占 3 秒时 <1.0 秒返回 None 且不写 state.codegraph_sync；同步失败只记一行不告警、异常不挡巡检；impact_chains ens ok=False+synced=True 仍调 affected、否则早退留原始原因" "$r"
