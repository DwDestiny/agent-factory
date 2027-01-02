echo "== 派谁（引擎理由、类型优先、额度和并发、避开、今天件数）"
CF="$HOME/.config/factory"; Q=.factory/queue; FD="$PWD/_tmp/factory"
legacy_start_ready() {   # 0.14.0 起老项目缺的开工步骤也拦：普通业务夹具照“已经补齐开工”的成熟老项目搭
  bash "$F" init > "$T/legacy-init.out" 2>&1 || { cat "$T/legacy-init.out"; exit 1; }
  awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md
  cat > .factory/versions.md <<'E'
# 版本规划：自检夹具

| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 能用 | 1 | 走通 | 在做 |
E
  mkdir -p _tmp/factory/receipts
  grep -qF $'2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0' _tmp/factory/landed.tsv 2>/dev/null || \
    printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0\n' >> _tmp/factory/landed.tsv
  printf 'VERIFIED\t2026-01-02T00:00:00Z\tfactory-legacy-ready\tenga\tv2\t1\thash\tsha\n' > _tmp/factory/receipts/v2-legacy-ready
  commit_factory
  env -u FAC_INTERNAL FAC_ENGINES='enga engb' FAC_NONINTERACTIVE=1 bash "$F" start < /dev/null > "$T/legacy-start.out" 2>&1 || { cat "$T/legacy-start.out"; exit 1; }   # 真核一遍：M2 缓存和现实证据都留下，fac add 的 gate_mode 才算合规开工
  commit_factory   # fac start 的 P1 会补 .factory/config 草稿：开工核完再提交一次，泵派的活不撞“项目配置没进主线”
}
legacy_start_ready
m2_ok() {   # m2_ok <FAC_ENGINES>：按这套工人把本机 M2 结果留成有效缓存；0.14 起 gate_mode 按当前工人集合的指纹认 M2
  FAC_ENGINES="$1" python3 - "$H" "$PWD" <<'PYM2'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import start
root = sys.argv[2]
cands = start.engine_candidates()
fp = start.engine_fingerprint(cands)
c = start.load_cache("m2.json")
if c.get("fingerprint") == fp and c.get("pass"):
    at = float(c.get("at") or 0)
    if 0 <= time.time() - at < start.CACHE_TTL:
        raise SystemExit(0)
if cands:
    res = start.check_m2(root, do_probe=True)
    if res.get("status") != "passed":
        print(res.get("detail") or res, file=sys.stderr)
        raise SystemExit(1)
else:
    start.save_cache("m2.json", {"at": time.time(), "iso": start.now_iso(), "fingerprint": fp, "pass": True,
        "usable": [], "families": [], "evidence": ["自检夹具：空工人集合"], "summary": "工人能用", "warning": ""})
PYM2
}
outside() {   # 照外面敲的样子（不带夹具常票）；开工闸认的 M2 缓存按这次实际用的工人集合对齐
  local fe="${FAC_ENGINES-}" x has=0
  for x in "$@"; do case "$x" in FAC_ENGINES=*) fe="${x#FAC_ENGINES=}"; has=1;; esac; done
  [ "$has" = 1 ] || fe="${FAC_ENGINES-}"
  m2_ok "$fe" || exit 1
  env -u FAC_INTERNAL "$@"
}
qb() { mkdir -p "_tmp/factory/$1"; cat > "_tmp/factory/$1/brief.md"; }
pstep() { outside "$@" bash "$F" pump --step --max 3 >> "$T/walk.log" 2>&1; }
waitfor() { local i; for i in $(seq 1 $(( ${2:-30} * 10 ))); do eval "$1" && return 0; sleep 0.1; done; return 1; }
idle() { waitfor '! ls "$CF/leases" 2>/dev/null | grep -q "__" && [ -z "$(ls "$CF/running" 2>/dev/null)" ]' 30; }
clnq() { rm -rf .factory/queue .factory/pump "$CF/leases"; }
quota_due() {   # quota_due <额度 JSON>：把重置时刻拨到已过（等价于到点），不靠墙钟赌慢机
  python3 - "$1" <<'PYQD'
import datetime, json, sys, time
p = sys.argv[1]
d = json.load(open(p, encoding="utf-8"))
iso = datetime.datetime.fromtimestamp(int(time.time()) - 1, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
for w in d.get("windows") or []:
    w["resets_at"] = iso
open(p, "w", encoding="utf-8").write(json.dumps(d, ensure_ascii=False))
PYQD
}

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
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：pick/p2small/**\n预估：20 分 100 行\n\n# 改\n' | qb p2small
outside bash "$F" add p2small > "$T/add3" 2>&1; a=$?
pstep FAC_PREFER='小改=engb'; b=$?
waitfor '[ -f _tmp/factory/p2small/out-engb/rc ]' 30; c=$?
grep -q '派：p2small（engb，作者）' "$T/walk.log"; d=$?
idle; clnq
rm -f "$CF/affinity.json"   # 清掉上一条的热表：无额度同项目热引擎会合法连派保缓存，这里单测 FAC_PREFER 类型匹配不掺亲和
printf '角色：作者\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：pick/p2plain/**\n预估：20 分 100 行\n\n# 改\n' | qb p2plain
outside bash "$F" add p2plain > "$T/add4" 2>&1; e=$?
pstep FAC_PREFER='小改=engb'; f=$?
waitfor '[ -f _tmp/factory/p2plain/out-enga/rc ]' 30; g=$?
[ ! -e _tmp/factory/p2plain/out-engb ]; h=$?
idle; clnq
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+900 )) 测试额度" > "$CF/cooldown/engb"
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：pick/p2cool/**\n预估：20 分 100 行\n\n# 改\n' | qb p2cool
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
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：pick/p2cap/**\n预估：20 分 100 行\n\n# 改\n' | qb p2cap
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

# 2d. 免费引擎冷却刚过点：首件单飞试跑，同拍第二件改派异家不双派撞墙；试跑成功后恢复并发，新活照常再用这家
#     解冻 600 秒以后（远超 180 秒 TTL）队里才同时来 4 件也一样：首件到达当场占位，只放 1 件进 freea
#     （负向核对：撤掉同步 solo-trial 占位，并发选人两件都进 freea，红；恢复“解冻超过 TTL 就不占位”那一行，600 秒这组 4 件全进 freea，红；
#       成功后还占着，solo3/solo4 进不了 out-freea，红；新冷却不清旧占位，红）
printf '#!/usr/bin/env bash\n# 收费：免费\n' > "$EN/freea"
tail -n +2 "$EN/engb" >> "$EN/freea"
chmod +x "$EN/freea"
# solorace.py <仓库> <项目根> <FAC_HOME> <活名> <冷却几秒前到期>：4 件同时选人，只放 1 件进 freea、其余改派 engb，占位落盘且解冻点就是冷却文件里的到点
cat > "$T/solorace.py" <<'PYSOLORACE'
import json, os, subprocess, sys, time
H, root, cf, job = sys.argv[1:5]
ago = int(sys.argv[5])
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
env = dict(os.environ)
env["FAC_ENGINES"] = "freea engb"
env["FAC_HOME"] = cf
cmd = [sys.executable, os.path.join(H, "scripts", "quota.py"), "next", "--root", root, "--role", "调研", "--job", job]
procs = [subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for _ in range(4)]
outs = []
for p in procs:
    o, e = p.communicate(timeout=20)
    outs.append((o.strip().split()[0] if o.strip() else "", p.returncode))
engs = [x[0] for x in outs]
assert all(x[1] == 0 for x in outs), outs
assert engs.count("freea") == 1 and engs.count("engb") == 3, engs
data = json.load(open(os.path.join(cf, "cooldown", "freea.solo-trial"), encoding="utf-8"))
assert set(data) >= {"thawed", "claimed_at", "ttl", "job"}, data
assert data["job"] == job, data
assert abs(data["thawed"] - (time.time() - ago)) <= 60, data
assert data["claimed_at"] >= data["thawed"] + ago - 60, data
print(" ".join(engs))
PYSOLORACE
solo_race=0
for sround in 1 2 3; do
  rm -f "$CF/cooldown/freea" "$CF/cooldown/freea.solo-trial"
  mkdir -p "$CF/cooldown"; echo "$(( $(date +%s) - 2 )) 免费额度用完" > "$CF/cooldown/freea"
  out="$(FAC_ENGINES='freea engb' python3 "$T/solorace.py" "$H" "$T/soloroot" "$CF" solo1 2)"; solo_race=$?
  [ "$solo_race" = 0 ] || { echo "--2d race round $sround: $out--"; break; }
done
solo_late=0
rm -f "$CF/cooldown/freea" "$CF/cooldown/freea.solo-trial"
echo "$(( $(date +%s) - 600 )) 免费额度用完" > "$CF/cooldown/freea"
out="$(FAC_ENGINES='freea engb' python3 "$T/solorace.py" "$H" "$T/soloroot" "$CF" late1 600)"; solo_late=$?
[ "$solo_late" = 0 ] || echo "--2d late: $out--"
# 2d3. cooldown/ 里的文件名就是工人名：单飞占位、阶梯计数（老位置留下的 opencode.free-streak）、锁、隐藏文件都不是工人
#      （负向核对：is_cooldown_file 去掉 .free-streak 的排除，cooldown_engines() 多出一台 opencode.free-streak，红）
solo_ghost=0
out="$(FAC_ENGINES='freea engb' FAC_HOME="$T/ghosthome" python3 - "$H" "$T/ghosthome" <<'PYGHOST'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
cd = os.path.join(sys.argv[2], "cooldown"); os.makedirs(cd)
open(os.path.join(cd, "freea"), "w", encoding="utf-8").write("%d 免费额度用完\n" % int(time.time() - 2))
open(os.path.join(cd, "freea.solo-trial"), "w", encoding="utf-8").write('{"thawed": 1, "claimed_at": 2, "ttl": 3, "job": "x"}\n')
open(os.path.join(cd, "opencode.free-streak"), "w", encoding="utf-8").write("2026-12-25 3\n")   # 阶梯计数的老位置：长得像工人名，其实不是
open(os.path.join(cd, ".solo-trial.lock"), "w", encoding="utf-8").write("")
got = quota.cooldown_engines()
assert got == ["freea"], got
print(got)
PYGHOST
)"; solo_ghost=$?
[ "$solo_ghost" = 0 ] || echo "--2d ghost: $out--"
rm -rf "$T/ghosthome"
solo_cleanup="$(FAC_ENGINES='freea engb' FAC_HOME="$CF" python3 - "$H" "$PWD" "$T/soloroot" "$CF" <<'PYSOLOCLEAN'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root, cf = sys.argv[3], sys.argv[4]
cd = os.path.join(cf, "cooldown")
# 首件成功退出 0：清掉同步占位，立刻恢复并发（连续两次都选 freea，且不再写占位）
out = os.path.join(root, "_tmp", "factory", "solojob", "out-freea")
os.makedirs(out, exist_ok=True)
open(os.path.join(out, "rc"), "w", encoding="utf-8").write("0\n")
r1 = quota.select_engine(root, "调研")
r2 = quota.select_engine(root, "调研")
assert r1.get("engine") == "freea" and r2.get("engine") == "freea", (r1, r2)
assert not os.path.exists(os.path.join(cd, "freea.solo-trial"))
# 新冷却写进来：旧占位当场清掉，改派异家
os.remove(os.path.join(out, "rc"))
open(os.path.join(cd, "freea"), "w", encoding="utf-8").write("%d 免费额度用完\n" % int(time.time() - 2))
r3 = quota.select_engine(root, "调研")
assert r3.get("engine") == "freea", r3
assert os.path.exists(os.path.join(cd, "freea.solo-trial"))
open(os.path.join(cd, "freea"), "w", encoding="utf-8").write("%d 新冷却\n" % int(time.time() + 900))
r4 = quota.select_engine(root, "调研")
assert r4.get("engine") == "engb", r4
assert not os.path.exists(os.path.join(cd, "freea.solo-trial")), "新冷却后旧占位还在"
# 超 TTL：清旧占位并恢复
os.remove(os.path.join(cd, "freea"))
th = time.time() - 2
open(os.path.join(cd, "freea"), "w", encoding="utf-8").write("%d 免费额度用完\n" % int(th))
with open(os.path.join(cd, "freea.solo-trial"), "w", encoding="utf-8") as f:
    json.dump({"thawed": th, "claimed_at": time.time() - 1000, "ttl": 1, "job": "old"}, f)
line, until = quota._free_solo_block(root, "freea")
assert line == "" and until == 0, (line, until)
assert not os.path.exists(os.path.join(cd, "freea.solo-trial"))
print("ok")
PYSOLOCLEAN
)"; solo_cleanup=$?
[ "$solo_cleanup" = 0 ] || echo "--2d cleanup: $solo_cleanup--"
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查一\n' | qb solo1
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查二\n' | qb solo2
outside FAC_ENGINES='freea engb' bash "$F" add solo1 > "$T/add-solo1" 2>&1; sa1=$?
outside FAC_ENGINES='freea engb' bash "$F" add solo2 > "$T/add-solo2" 2>&1; sa2=$?
rm -f "$CF/cooldown/freea" "$CF/cooldown/freea.solo-trial"
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s) - 2 )) 免费额度用完" > "$CF/cooldown/freea"
pstep FAC_ENGINES='freea engb' FAKE_SLEEP=5; sp1=$?
waitfor '[ -f _tmp/factory/solo1/out-freea/rc ] || [ -f _tmp/factory/solo1/out-engb/rc ]' 30; sw1=$?
waitfor '[ -f _tmp/factory/solo2/out-freea/rc ] || [ -f _tmp/factory/solo2/out-engb/rc ]' 30; sw2=$?
sf_first=""; sf_second=""
if [ -f _tmp/factory/solo1/out-freea/rc ]; then sf_first=solo1; sf_second=solo2; elif [ -f _tmp/factory/solo2/out-freea/rc ]; then sf_first=solo2; sf_second=solo1; fi
[ -n "$sf_first" ]; sfone=$?
[ -f "_tmp/factory/$sf_second/out-engb/rc" ]; sfalt=$?
[ ! -e "_tmp/factory/$sf_second/out-freea" ]; sfnodouble=$?
[ ! -e "_tmp/factory/$sf_first/out-engb" ]; sfnomix=$?
idle; sftidle=$?
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查三\n' | qb solo3
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查四\n' | qb solo4
outside FAC_ENGINES='freea engb' bash "$F" add solo3 > "$T/add-solo3" 2>&1; sa3=$?
outside FAC_ENGINES='freea engb' bash "$F" add solo4 > "$T/add-solo4" 2>&1; sa4=$?
pstep FAC_ENGINES='freea engb' FAKE_SLEEP=2; sp2=$?
waitfor '[ -f _tmp/factory/solo3/out-freea/rc ] && [ -f _tmp/factory/solo4/out-freea/rc ]' 30; sfreuse=$?
idle; sfidle2=$?
rm -f "$EN/freea" "$CF/cooldown/freea" "$CF/cooldown/freea.solo-trial"; clnq; rm -rf _tmp/factory/solo1 _tmp/factory/solo2 _tmp/factory/solo3 _tmp/factory/solo4 "$T/soloroot"
[ "$solo_race$solo_cleanup" = 00 ] && [ "$solo_late$solo_ghost" = 00 ] && [ "$sa1$sa2$sp1$sw1$sw2" = 00000 ] && [ "$sfone$sfalt$sfnodouble$sfnomix" = 0000 ] && [ "$sa3$sa4$sp2$sfreuse" = 0000 ]; ok "免费引擎解冻首件单飞试跑：并发选人 3 轮稳定只放一件进 freea 且同步占位落盘，解冻 600 秒后才来的 4 件同样只放一件；cooldown/ 不把占位和阶梯计数当工人；第二件改派异家；首件成功后清占位恢复并发；新冷却/超 TTL 清旧占位（race=${solo_race} clean=${solo_cleanup} late=${solo_late} ghost=${solo_ghost} ${sf_first}/${sf_second}）$sa1$sa2$sp1$sw1$sw2/$sfone$sfalt$sfnodouble$sfnomix/$sa3$sa4$sp2$sfreuse" $?

# 2e. 免费单飞占位释放与跨项目首试通过共享（v015b3）
# 2e1. --max 1 已满 / placement_check 放不下时，未真正起进程的己方 .solo-trial 立刻释放，不留幽灵；
#      release_free_solo 带活名只删自己的，绝不误删别的活正在跑的占位。
#      （负向核对：max_n 检查放回 choose_engine 之后，g1max 留下幽灵占位，红；放不下不 release，g1place 留下幽灵占位，红）
printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"; printf "报告\\n" > "$3/stdout.txt"\n' > "$EN/freea"
chmod +x "$EN/freea"
rm -rf "$CF/cooldown/freea" "$CF/cooldown/freea.solo-trial" "$CF/free-streak"
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s) - 2 )) 免费额度用完" > "$CF/cooldown/freea"
clnq
printf '角色：调研\n优先：9\n引擎：engb 自检\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查一\n' | qb g1maxa
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查二\n' | qb g1maxb
outside FAC_ENGINES='freea engb' bash "$F" add g1maxa > "$T/add-g1a" 2>&1; g1a=$?
outside FAC_ENGINES='freea engb' bash "$F" add g1maxb > "$T/add-g1b" 2>&1; g1b=$?
rm -rf _tmp/factory/start-m2   # 开工探针的 out-freea/rc=0 不是真首件跑通，别让它冒充成功
outside FAC_ENGINES='freea engb' bash "$F" pump --step --max 1 > "$T/g1maxstep" 2>&1; g1c=$?
waitfor '[ -f _tmp/factory/g1maxa/out-engb/rc ]' 30; g1d=$?
[ ! -e "$CF/cooldown/freea.solo-trial" ]; g1e=$?
[ -f .factory/queue/g1maxb/brief.md ]; g1f=$?
[ ! -e _tmp/factory/g1maxb/out-freea ]; g1g=$?
idle; clnq; rm -rf _tmp/factory/g1maxa _tmp/factory/g1maxb "$CF/free-streak"
printf '角色：调研\n资源：cpu=999 mem=999\n时限：2 分钟\n\n# 放不下\n' | qb g1place
outside FAC_ENGINES='freea engb' bash "$F" add g1place > "$T/add-g1p" 2>&1; g1h=$?
rm -rf _tmp/factory/start-m2; rm -f "$CF/cooldown/freea.solo-trial"
outside FAC_ENGINES='freea engb' bash "$F" pump --step --max 1 > "$T/g1placestep" 2>&1; g1i=$?
[ ! -e "$CF/cooldown/freea.solo-trial" ]; g1j=$?
[ -f .factory/queue/g1place/brief.md ] && [ ! -e _tmp/factory/g1place/out-freea ]; g1k=$?
g1rel="$(FAC_ENGINES='freea engb' FAC_HOME="$CF" python3 - "$H" "$CF" <<'PYG1REL'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
cf = sys.argv[2]; p = os.path.join(cf, "cooldown", "freea.solo-trial")
data = {"thawed": time.time() - 2, "claimed_at": time.time(), "ttl": 180, "job": "otherjob"}
open(p, "w", encoding="utf-8").write(json.dumps(data) + "\n")
r1 = quota.release_free_solo("freea", "mine")
keep = os.path.exists(p)
r2 = quota.release_free_solo("freea", "otherjob")
gone = not os.path.exists(p)
print("ok" if (not r1 and keep and r2 and gone) else "bad r1=%s keep=%s r2=%s gone=%s" % (r1, keep, r2, gone))
PYG1REL
)"; g1l=$?
[ "$g1rel" = ok ]; g1m=$?
clnq; rm -rf _tmp/factory/g1place; rm -f "$EN/freea" "$CF/cooldown/freea" "$CF/cooldown/freea.solo-trial"; rm -rf "$CF/free-streak"
[ "$g1a$g1b$g1c$g1d$g1e$g1f$g1g$g1h$g1i$g1j$g1k$g1l$g1m" = 0000000000000 ]; g1r=$?
[ "$g1r" = 0 ] || echo "--2e1 g1=$g1a$g1b$g1c$g1d$g1e$g1f$g1g$g1h$g1i$g1j$g1k$g1l$g1m rel=$g1rel--"
ok "免费单飞占位：--max 1 名额已满时不再白写占位，placement_check 放不下/launch 未起时己方 .solo-trial 立刻释放不留幽灵，release_free_solo 按活名只删自己的不动别人的（${g1a}${g1b}${g1c}${g1d}${g1e}${g1f}${g1g}${g1h}${g1i}${g1j}${g1k}${g1l}${g1m}）" $g1r

# 2e2. 跨项目首试通过：A 项目解冻后跑成 freea（rc=0）或全机共享 note_free_solo_ok 标记后，
#      自身 _tmp/factory 没有 freea 记录的 B 项目不再被 solo 拦下，可直接并发用 freea；
#      dispatch/projects 重复与不存在路径跳过；共享标记早于新解冻点自然失效；free-streak/ 与 *.ok 不产生幽灵工人。
#      （负向核对：只扫当前项目 root/_tmp/factory 且不看共享标记，B 第二次选人被 solo 拦去 engb，红）
g2out="$(FAC_ENGINES='freea engb' python3 - "$H" "$T/cross2" <<'PYG2'
import json, os, shutil, sys, time
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, H + "/scripts"); import quota
shutil.rmtree(base, ignore_errors=True)
home = os.path.join(base, "home"); rootA = os.path.join(base, "projA"); rootB = os.path.join(base, "projB")
for d in (os.path.join(home, "engines"), os.path.join(home, "cooldown"), os.path.join(home, "dispatch"),
          os.path.join(rootA, "_tmp", "factory", "jobA", "out-freea"), os.path.join(rootB, "_tmp", "factory")):
    os.makedirs(d, exist_ok=True)
for name, cost in (("freea", "免费"), ("engb", "订阅")):
    p = os.path.join(home, "engines", name)
    open(p, "w", encoding="utf-8").write("#!/usr/bin/env bash\n# 收费：%s\necho 0 > \"$3/rc\"\n" % cost)
    os.chmod(p, 0o755)
os.environ["FAC_HOME"] = home; os.environ["FAC_ENGINES"] = "freea engb"
now = time.time(); thawed = now - 2.0
rcp = os.path.join(rootA, "_tmp", "factory", "jobA", "out-freea", "rc")
open(rcp, "w", encoding="utf-8").write("0\n"); os.utime(rcp, (now, now))
open(os.path.join(home, "cooldown", "freea"), "w", encoding="utf-8").write("%d 免费额度用完\n" % int(thawed))
with open(os.path.join(home, "dispatch", "projects"), "w", encoding="utf-8") as f:
    f.write("\n".join([rootA, rootA + "/", os.path.join(base, "gone"), rootB]) + "\n")
r1 = quota.select_engine(rootB, "调研"); r2 = quota.select_engine(rootB, "调研")
c1 = r1.get("engine") == "freea" and r2.get("engine") == "freea"
c2 = not os.path.exists(os.path.join(home, "cooldown", "freea.solo-trial"))
os.remove(rcp); os.remove(os.path.join(home, "dispatch", "projects"))
mk = quota.note_free_solo_ok("freea", now=now)
mp = os.path.join(home, "free-streak", "freea.ok")
c3 = bool(mk) and os.path.isfile(mp)
r3 = quota.select_engine(rootB, "调研"); r4 = quota.select_engine(rootB, "调研")
c4 = r3.get("engine") == "freea" and r4.get("engine") == "freea"
c5 = not quota._free_trial_succeeded_since(rootB, "freea", now + 5.0)
quota.write_cooldown("freea", now + 900, "新冷却")
c6 = os.path.isfile(mp) and not quota._free_trial_succeeded_since(rootB, "freea", now + 900)
r5 = quota.select_engine(rootB, "调研")
c7 = r5.get("engine") == "engb"
open(os.path.join(home, "cooldown", "freea.solo-trial"), "w", encoding="utf-8").write("{}")
open(os.path.join(home, "cooldown", "freea.ok"), "w", encoding="utf-8").write("1\n")
open(os.path.join(home, "cooldown", "freea.free-streak"), "w", encoding="utf-8").write("1\n")
c8 = (quota.cooldown_engines() == ["freea"] and not quota.is_cooldown_file("freea.solo-trial")
      and not quota.is_cooldown_file("freea.ok") and not quota.is_cooldown_file("freea.free-streak"))
conds = [c1, c2, c3, c4, c5, c6, c7, c8]
print("ok" if all(conds) else "bad conds=%s r=%s/%s/%s/%s/%s" % (conds, r1.get("engine"), r2.get("engine"), r3.get("engine"), r4.get("engine"), r5.get("engine")))
PYG2
)"; g2=$?
[ "$g2" = 0 ] && [ "$g2out" = ok ]; g2r=$?
[ "$g2r" = 0 ] || echo "--2e2 g2=$g2 out=$g2out--"
ok "跨项目免费首试通过共享：A 项目解冻后 rc=0 写进 dispatch/projects 的其余项目 B 也立刻恢复并发；note_free_solo_ok 全机标记同样生效，旧标记早于新解冻点自然失效；free-streak/ 与 *.ok 不产生幽灵工人 ${g2out}" $g2r

# 2e3. freea 处短 solo（180s）、engb 处长 cooling（3600s）：select_engine 绝不回退去派恢复更晚的 engb，
#      直接返回空引擎交由泵按 WAIT_STALL_KINDS 留队短等 freea 的 solo_until。
#      （负向核对：兜底不认 solo 候选，回退选出 engb，红）
g3out="$(FAC_ENGINES='freea engb' python3 - "$H" "$T/cool3" <<'PYG3'
import json, os, shutil, sys, time
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, H + "/scripts"); import quota
shutil.rmtree(base, ignore_errors=True)
home = os.path.join(base, "home"); root = os.path.join(base, "r")
for d in (os.path.join(home, "engines"), os.path.join(home, "cooldown"), os.path.join(root, "_tmp", "factory")):
    os.makedirs(d, exist_ok=True)
for name, cost in (("freea", "免费"), ("engb", "订阅")):
    p = os.path.join(home, "engines", name)
    open(p, "w", encoding="utf-8").write("#!/usr/bin/env bash\n# 收费：%s\necho 0 > \"$3/rc\"\n" % cost)
    os.chmod(p, 0o755)
os.environ["FAC_HOME"] = home; os.environ["FAC_ENGINES"] = "freea engb"
now = time.time()
open(os.path.join(home, "cooldown", "freea"), "w", encoding="utf-8").write("%d 免费额度用完\n" % int(now - 2))
open(os.path.join(home, "cooldown", "engb"), "w", encoding="utf-8").write("%d 长冷却\n" % int(now + 3600))
open(os.path.join(home, "cooldown", "freea.solo-trial"), "w", encoding="utf-8").write(
    json.dumps({"thawed": now - 2, "claimed_at": now, "ttl": 180, "job": "other"}) + "\n")
r = quota.select_engine(root, "调研")
ur = quota.unavailable_reasons(root, "调研")
by = {x["engine"]: x for x in ur["items"]}
c1 = r.get("engine") == ""
c2 = by.get("freea", {}).get("kind") == "solo" and abs(by["freea"]["until"] - (now + 180)) <= 30
c3 = by.get("engb", {}).get("kind") == "cooling" and by["engb"]["until"] >= now + 3500
st = r.get("stderr") or []
c4 = any("freea 先不选" in x for x in st) and any("engb 先不选" in x for x in st)
print("ok" if all([c1, c2, c3, c4]) else "bad engine=%r items=%s stderr=%s" % (r.get("engine"), ur["items"], st))
PYG3
)"; g3=$?
[ "$g3" = 0 ] && [ "$g3out" = ok ]; g3r=$?
[ "$g3r" = 0 ] || echo "--2e3 g3=$g3 out=$g3out--"
ok "短 solo 不回退长冷却：freea 短 solo（180s）+ engb 长 cooling（3600s）时 select_engine 返回空引擎留队短等 freea，绝不跳去长冷却 engb ${g3out}" $g3r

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
printf '角色：作者\n类型：小改\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：pick/p4small/**\n预估：20 分 100 行\n\n# 改\n' | qb p4small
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
! grep -q '引擎：' "$H/assets/templates/brief-author.md" && ! grep -q '引擎：' "$H/assets/templates/brief-acceptance.md" && grep -q '引擎默认不写' "$H/README.zh-CN.md" && grep -q 'leave engine out by default' "$H/README.md"
ok "模板和说明默认不写引擎行（点名才写，带理由）" $?

# 8. 收费方式：启动脚本开头“# 收费：免费|订阅|按量”，没标当订阅，本机配置 FAC_COST_<家> 盖过；
#    opencode 写免费且 --quota 打一行 JSON；其余随带的查不了退 3；没免费工人时 fac agents/init 建议装 opencode（一条命令、不用登录、默认模型、数据留存官方说法、至少两个不同模型的免费工人）
#    （负向核对：cost_of 不认标记或 FAC_COST 盖不过、opencode 没有收费行/--quota 不是免费、agents 不提示，下面各条红）
cat > "$EN/freea" <<'EF'
#!/usr/bin/env bash
# 收费：免费
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EF
cat > "$EN/subx" <<'ES'
#!/usr/bin/env bash
# 收费：订阅
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
ES
chmod +x "$EN/freea" "$EN/subx"
c1="$(python3 "$H/scripts/quota.py" cost --engine freea 2>/dev/null)"; a=$?
c2="$(FAC_COST_FREEA=按量 python3 "$H/scripts/quota.py" cost --engine freea 2>/dev/null)"; b=$?
c3="$(python3 "$H/scripts/quota.py" cost --engine subx 2>/dev/null)"; c=$?
[ "$c1" = 免费 ] && [ "$c2" = 按量 ] && [ "$c3" = 订阅 ]; d=$?
cfgk="$HOME/.config/factory/config"; cp "$cfgk" "$T/cfg.keep" 2>/dev/null || :; printf 'FAC_COST_FREEA=按量\n' >> "$cfgk"
c4="$(python3 "$H/scripts/quota.py" cost --engine freea 2>/dev/null)"; e=$?
if [ -f "$T/cfg.keep" ]; then cp "$T/cfg.keep" "$cfgk"; else rm -f "$cfgk"; fi
ocq="$(bash "$H/scripts/engines/opencode" --quota 2>/dev/null)"; ocr=$?
grep -qx '# 收费：免费' "$H/scripts/engines/opencode"; h=$?
grep -A2 '^# 同一家：ember$' "$H/scripts/engines/README.md" | grep -q '^# 收费：免费$'; e9=$?   # 照抄的第二个免费模型要带收费行，不然被当成订阅
ochk="$(printf '%s' "$ocq" | python3 -c 'import json,sys
try: d=json.load(sys.stdin); print("ok" if d.get("plan")=="免费" and d.get("windows")==[] else "bad")
except Exception: print("bad")' 2>/dev/null)"
[ "$ochk" = ok ] && [ "$ocr" = 0 ]; i=$?
bash "$H/scripts/engines/claude" --quota >/dev/null 2>&1; j=$?
ag="$(FAC_ENGINES='subx' bash "$F" agents 2>&1)"
has "$ag" '没有免费的工人' && has "$ag" 'curl -fsSL https://opencode.ai/install | bash' && has "$ag" '不用登录' && has "$ag" 'opencode/deepseek-v4.1-flash-free' && has "$ag" 'does not store any of your data' && has "$ag" '至少装两个不同模型' && has "$ag" '突然下架'; k=$?
agf="$(FAC_ENGINES='freea' bash "$F" agents 2>&1)"
has "$agf" '收费：免费' && ! has "$agf" '没有免费的工人'; l=$?
initg="$(FAC_ENGINES='subx' bash "$F" init 2>&1)"
has "$initg" '没有免费的工人' && has "$initg" 'opencode.ai/install'; m=$?
cat > "$EN/plainx" <<'EP'
#!/usr/bin/env bash
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EP
chmod +x "$EN/plainx"
c5="$(python3 "$H/scripts/quota.py" cost --engine plainx 2>/dev/null)"   # 没标收费行：当订阅
miss8=""; for eng8 in agy claude codex devin dsh pi zcode opencode; do grep -q '^# 收费：' "$H/scripts/engines/$eng8" || miss8="$miss8 $eng8"; done
doc8=""
for f in README.md README.zh-CN.md scripts/engines/README.md; do
  for kw in 'opencode.ai/install' 'opencode/deepseek-v4.1-flash-free' 'OpenCode does not store any of your data'; do
    has "$(cat "$H/$f")" "$kw" || doc8="$doc8 $f:$kw"
  done
done
has "$(cat "$H/README.zh-CN.md")" '不用登录' && has "$(cat "$H/README.zh-CN.md")" '至少装两个不同模型的免费工人' && has "$(cat "$H/README.zh-CN.md")" '突然下架' \
  && has "$(cat "$H/README.md")" 'no sign-in' && has "$(cat "$H/README.md")" 'at least two free workers on different models' && has "$(cat "$H/README.md")" 'disappear without notice' \
  && has "$(cat "$H/references/dispatch.md")" '建议装 OpenCode' || doc8="${doc8} 词"
[ "$c5" = 订阅 ] && [ -z "$miss8" ] && [ -z "$doc8" ]; x8=$?
[ "$a$b$c$d$e$h$i$k$l$m$e9" = 00000000000 ] && [ "$j" = 3 ] && [ "$c4" = 按量 ] && [ "$x8" = 0 ]; r8=$?
ok "收费方式：标记和 FAC_COST_<家> 盖过、没标当订阅；随带的都标了收费行且 README 中英文/说明同步；opencode 免费且 --quota 一行 JSON，其余查不了退 3；没有免费工人时 fac agents/init 建议装 opencode（命令/不用登录/默认模型/数据留存官方说法/两个不同模型的免费工人）$a$b$c$d$e$h$i$j$k$l$m$x8" $r8
rm -f "$EN/freea" "$EN/subx" "$EN/plainx"

# 9. 选人顺序：免费先、两家免费轮流、订阅按最紧窗口快重置先用、85% 让开（仅同档降权，不硬拦；FAC_PREFER 过 85% 让开、
#    标了优先/最前照旧给）、95% 停派、查不到的按最近派件数（过期 30 分钟和坏文件当查不到）
#    （负向核对：去掉免费优先/最紧窗口取最大/85 不拦/95 兜底/过期不忽略，各条红）
cat > "$EN/freea" <<'EF'
#!/usr/bin/env bash
# 收费：免费
EF
cat > "$EN/freeb" <<'EF'
#!/usr/bin/env bash
# 收费：免费
EF
for x in suba subb; do printf '#!/usr/bin/env bash\n# 收费：订阅\n' > "$EN/$x"; done
printf '#!/usr/bin/env bash\n# 收费：按量\n' > "$EN/payg"
chmod +x "$EN/freea" "$EN/freeb" "$EN/suba" "$EN/subb" "$EN/payg"
cp _tmp/factory/tally.jsonl "$T/tally.pick9" 2>/dev/null || :; : > _tmp/factory/tally.jsonl
rm -rf "$CF/quota"
p1="$(FAC_ENGINES='suba freea' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; a=$?
p2="$(FAC_ENGINES='freea freeb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"
printf '{"t":"x","job":"r1","engine":"freea","role":"调研","br":"b"}\n' >> _tmp/factory/tally.jsonl
p3="$(FAC_ENGINES='freea freeb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; b=$?
[ "$p1" = freea ] && [ "$p2" = freea ] && [ "$p3" = freeb ]; c=$?
pa1="$(FAC_ENGINES='suba payg' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"   # 按量的最后：订阅在前
pa2="$(FAC_ENGINES='payg freea' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"   # 按量也排在免费后面
[ "$pa1" = suba ] && [ "$pa2" = freea ]; pr=$?
python3 - "$CF/quota" <<'PYQ9'
import datetime,json,os,sys,time
d=sys.argv[1]; os.makedirs(d,exist_ok=True); n=time.time()
iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace('+00:00','Z')
open(d+'/suba.json','w').write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":50.0,"resets_at":iso(n+3600)}]}))
open(d+'/subb.json','w').write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":10.0,"resets_at":iso(n+4*3600)}]}))
PYQ9
q1="$(FAC_ENGINES='suba subb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; d=$?
[ "$q1" = suba ]; e=$?
python3 - "$CF/quota/suba.json" <<'PYQ9B'
import datetime,json,sys,time
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace('+00:00','Z')
d=json.load(open(sys.argv[1])); d["windows"].append({"name":"每周","used_pct":80.0,"resets_at":iso(n+5*86400)}); json.dump(d,open(sys.argv[1],"w"))
PYQ9B
q2="$(FAC_ENGINES='suba subb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; f=$?
[ "$q2" = subb ]; g=$?
python3 - "$CF/quota" <<'PYQ9C'
import datetime,json,os,sys,time
d=sys.argv[1]; n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace('+00:00','Z')
open(d+'/suba.json','w').write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":85.0,"resets_at":iso(n+3600)}]}))
open(d+'/subb.json','w').write(json.dumps({"plan":"p","windows":[{"name":"每周","used_pct":50.0,"resets_at":iso(n+6*86400)}]}))
PYQ9C
q3="$(FAC_ENGINES='suba subb' FAC_PREFER='调研=suba' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; h=$?
[ "$q3" = subb ]; i=$?
q4="$(FAC_ENGINES='suba subb' FAC_PREFER='调研=suba' bash "$F" next 调研 --priority 2>/dev/null | cut -d' ' -f1)"; j=$?
[ "$q4" = suba ]; k=$?
q3b="$(FAC_ENGINES='suba subb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; v9=$?   # 不点名：过 85% 的也让开（suba 按分数本来会赢）
[ "$q3b" = subb ]; w9=$?
q4b="$(FAC_ENGINES='suba subb' bash "$F" next 调研 --priority 2>/dev/null | cut -d' ' -f1)"; x9=$?   # 标了优先/最前：过 85% 也给
[ "$q4b" = suba ]; y9=$?
python3 - "$CF/quota/suba.json" <<'PYQ9D'
import datetime,json,sys,time
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace('+00:00','Z')
open(sys.argv[1],'w').write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":95.0,"resets_at":iso(n+3600)}]}))
PYQ9D
q5="$(FAC_ENGINES='suba subb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; l=$?
[ "$q5" = subb ]; m=$?
FAC_ENGINES='suba' bash "$F" next 调研 >"$T/q95" 2>/dev/null; q95=$?
[ "$q95" != 0 ] && [ -z "$(head -1 "$T/q95")" ]; q95r=$?
FAC_ENGINES='suba' bash "$F" next 调研 --priority >"$T/q95p" 2>/dev/null; q95p=$?   # 95%：标了优先/最前也不派（85% 才只留给他们）
[ "$q95p" != 0 ] && [ -z "$(head -1 "$T/q95p")" ]; q95pr=$?
python3 - "$CF/quota/suba.json" <<'PYQ9E'
import os,sys,time
t=time.time()-2000; os.utime(sys.argv[1],(t,t))
PYQ9E
q6="$(FAC_ENGINES='suba' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; o=$?
[ "$q6" = suba ]; p=$?
printf '{坏的' > "$CF/quota/suba.json"
q7="$(FAC_ENGINES='suba' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; q=$?
[ "$q7" = suba ]; s=$?
rm -rf "$CF/quota"   # 两家都查不到额度：按最近派过的件数排，和现在一样
printf '{"t":"x","job":"r2","engine":"suba","role":"调研","br":"b"}\n' >> _tmp/factory/tally.jsonl
q8="$(FAC_ENGINES='suba subb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; t9=$?
[ "$q8" = subb ]; u9=$?
rm -rf "$CF/quota"
cp _tmp/factory/tally.jsonl "$T/tally.pick9b" 2>/dev/null || :
cp "$EN/freea" "$EN/freea-fast"; chmod +x "$EN/freea-fast"   # 同一模型的另一个免费档（同一家）
: > _tmp/factory/tally.jsonl
printf '{"t":"x","job":"m0","engine":"freeb","role":"审查","br":"b"}\n{"t":"x","job":"m1","engine":"freea","role":"审查","br":"b"}\n' >> _tmp/factory/tally.jsonl   # 两家免费最近都用过（别的角色），上次是 freea
fm="$(FAC_ENGINES='freea freea-fast freeb' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"   # 刚用过 freea：下一个先争取不同模型/家
[ "$fm" = freeb ]; fr=$?
mv "$T/tally.pick9b" _tmp/factory/tally.jsonl 2>/dev/null || :; rm -f "$EN/freea-fast"
if [ -f "$T/tally.pick9" ]; then mv "$T/tally.pick9" _tmp/factory/tally.jsonl; else rm -f _tmp/factory/tally.jsonl; fi
rm -f "$EN/freea" "$EN/freeb" "$EN/suba" "$EN/subb" "$EN/payg"
[ "$a$b$c$d$e$f$g$h$i$j$k$l$m$q95r$q95pr$o$p$q$s$t9$u9$v9$w9$x9$y9" = 0000000000000000000000000 ] && [ "$pr$fr" = 00 ]; r=$?
ok "选人顺序：免费先、两家免费轮流、不同模型/家优先岔开、按量最后；订阅最紧窗口快重置先用、85% 让开（优先/最前和 FAC_PREFER 过 85% 让开）、95% 停派、过期 30 分钟和坏额度文件不算 $pr$fr" $r

# 10. 作者记成一组：改动作者能写几家；没写从 out-* 和 tally 查全，审查/验收避开整组；
#     带理由点名只是最近限过流不换；只有那家能做的等恢复；免费做砸一次下一次自动换订阅的
#     （负向核对：只看最后一家/不拆改动作者/near-limit 换点名/点名真用完不换/不升订阅，下面各条红）
rm -rf "$CF/cooldown" "$CF/near-limit" _tmp/factory/authorj
mkdir -p _tmp/factory/authorj/out-enga _tmp/factory/authorj/out-engb _tmp/factory/authort2/out-enga _tmp/factory/authort2/out-engb
printf '实跑\n' > _tmp/factory/authort2/out-enga/stdout.txt; printf '实跑\n' > _tmp/factory/authort2/out-engb/stdout.txt
cat > "$EN/freec" <<'EF'
#!/usr/bin/env bash
# 收费：免费
EF
cat > "$EN/subc" <<'ES'
#!/usr/bin/env bash
# 收费：订阅
ES
chmod +x "$EN/freec" "$EN/subc"
au_out="$(FAC_ENGINES='enga engb engc engd' python3 - "$H" "$PWD" "$CF" <<'PYAU'
import os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; cf=sys.argv[3]
print(pump.choose_engine(root, "authorj-验收", {"role": "验收"}, {}))
print(pump.choose_engine(root, "authorj-审查", {"role": "审查", "author": "enga engb"}, {}))
os.makedirs(os.path.join(cf, "cooldown"), exist_ok=True); open(os.path.join(cf, "cooldown", "engd"), "w").write("%d 额度\n" % (time.time()+900))   # 点名的 engd（不是作者）真用完了
print(pump.choose_engine(root, "authorj-验收", {"role": "验收", "engine": "engd", "engine_reason": "用户点名"}, {}))
os.remove(os.path.join(cf, "cooldown", "engd"))
print(pump.choose_engine(root, "authorj-验收", {"role": "验收", "engine": "engd", "engine_reason": "用户点名"}, {}))   # 没用完：照点名的派
PYAU
)"; a=$?
[ "$(printf '%s\n' "$au_out" | sed -n 1p)" = engc ] && [ "$(printf '%s\n' "$au_out" | sed -n 2p)" = engc ] && [ "$(printf '%s\n' "$au_out" | sed -n 3p)" = engc ] && [ "$(printf '%s\n' "$au_out" | sed -n 4p)" = engd ]; b=$?

# 49b. 主控手写的验收单 hwfoo-验收-r2：只写“作者工作树：_tmp/wt-hwfoo”、没写“改动作者：”；pi2 那家（hwpi）写过 wt-hwfoo，点名的 hwdev 在冷却，另有健康异家 hwzc
#     → author_names 从活名 <base> 和作者工作树反查到 hwpi 是作者，choose_engine 严格避开它选 hwzc（巡厂 12-30 17:23：反查漏了就被改派回作者同家、被 fac accept 跨家硬闸拦停）
#     （负向核对：author_names 不按 -rN 活名和作者工作树反查，avoid_fams 为空，选到 hwpi，红）
for _f in hwpi hwzc hwdev; do printf '#!/usr/bin/env bash\n# 同一家：%s\n# 收费：订阅\n' "$_f" > "$EN/$_f"; chmod +x "$EN/$_f"; done
bash "$F" wt hwfoo >/dev/null 2>&1; echo hwfoo > _tmp/wt-hwfoo/change; git -C _tmp/wt-hwfoo add change; git -C _tmp/wt-hwfoo commit -qm hwfoo
mkdir -p _tmp/factory/hwfoo/out-hwpi; printf '0\n' > _tmp/factory/hwfoo/out-hwpi/rc; printf '实跑\n' > _tmp/factory/hwfoo/out-hwpi/stdout.txt
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+1800 )) 额度用完" > "$CF/cooldown/hwdev"
hw_out="$(FAC_ENGINES='hwpi hwzc hwdev' python3 - "$H" "$PWD" <<'PYHW'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root = sys.argv[2]
print(" ".join(pump.author_names(root, "hwfoo-验收-r2", {"role": "验收", "author_wt": "_tmp/wt-hwfoo"}, {})))
print(pump.choose_engine(root, "hwfoo-验收-r2", {"role": "验收", "engine": "hwdev", "engine_reason": "用户点名", "author_wt": "_tmp/wt-hwfoo"}, {}))
PYHW
)"; hwa=$?
rm -f "$CF/cooldown/hwdev" "$EN/hwpi" "$EN/hwzc" "$EN/hwdev"
git worktree remove --force _tmp/wt-hwfoo 2>/dev/null; git branch -qD factory/hwfoo 2>/dev/null
rm -rf _tmp/factory/hwfoo _tmp/factory/hwfoo-验收-r2
[ "$(printf '%s\n' "$hw_out" | sed -n 1p)" = hwpi ] && [ "$(printf '%s\n' "$hw_out" | sed -n 2p)" = hwzc ]; hwb=$?
[ "$hwa$hwb" = 00 ] || echo "--49b a=$hwa b=$hwb out=$(printf '%s' "$hw_out" | tr '\n' ' ')--"
ok "手写验收单 hwfoo-验收-r2 只写作者工作树：从活名和 wt-hwfoo 反查到作者 hwpi，点名 hwdev 冷却时改派健康异家 hwzc，不回作者同家 $hwa$hwb" $(( hwa | hwb ))
mkdir -p "$CF/cooldown" "$CF/near-limit"; echo "$(( $(date +%s)+900 )) 额度" > "$CF/cooldown/enga"; echo "$(date +%s) 最近限流" > "$CF/near-limit/engb"
named="$(FAC_ENGINES='enga engb' python3 - "$H" "$PWD" <<'PYNM'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]
print(pump.choose_engine(root, "nj1", {"role": "作者", "engine": "enga", "engine_reason": "只有那家能做"}, {}))
print(pump.choose_engine(root, "nj2", {"role": "作者", "engine": "engb", "engine_reason": "用户点名"}, {}))
PYNM
)"; c=$?
[ "$(printf '%s\n' "$named" | sed -n 1p)" = enga ] && [ "$(printf '%s\n' "$named" | sed -n 2p)" = engb ]; d=$?
cp _tmp/factory/tally.jsonl "$T/tally.pick10" 2>/dev/null || :; : > _tmp/factory/tally.jsonl
printf '{"t":"x","job":"authort","engine":"enga","role":"作者","br":"factory-authort"}\n{"t":"x","job":"authort","engine":"engb","role":"作者","br":"factory-authort"}\n{"t":"x","job":"misc","engine":"engc","role":"调研","br":"other"}\n' >> _tmp/factory/tally.jsonl
mkdir -p _tmp/factory/authz/out-devin "$CF/near-limit"
echo "$(date +%s) 最近限流" > "$CF/near-limit/zcode"
for x in zcode devin engx; do printf '#!/usr/bin/env bash\n# 收费：订阅\n' > "$EN/$x"; done
chmod +x "$EN/zcode" "$EN/devin" "$EN/engx"
zq="$(FAC_ENGINES='enga engb engc' python3 - "$H" "$PWD" "$CF" <<'PYAZ'
import datetime,json,os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump, quota
root=sys.argv[2]; cf=sys.argv[3]
def pick(engs, job, spec):
    os.environ["FAC_ENGINES"]=engs
    return pump.choose_engine(root, job, spec, {})
print(pick("enga engb engc", "authort-验收", {"role": "验收"}))   # tally 里两家作者都要避开
os.makedirs(os.path.join(root, "_tmp", "factory", "aacc", "out-engc"), exist_ok=True)
open(os.path.join(root, "_tmp", "factory", "aacc", "accept.tsv"), "w").close()
assert quota.collect_authors(root, thing="aacc", br="factory-authort", judge_job="aacc") == ["enga", "engb"], "judge out-* leaked"
assert quota.collect_authors(root, thing="aacc", br="factory-authort") == ["enga", "engb"], "accept.tsv dir leaked"
print(" ".join(quota.collect_authors(root, thing="authort")))   # tally 查全，不只最后一家
print(" ".join(quota.collect_authors(root, thing="authort2", st={"author_engines": {"authort2": ["enga", "engb"]}})))   # runs 记录查全
print(" ".join(quota.collect_authors(root, thing="authort", extra="enga engb")))   # 改动作者能写几家
print(pick("zcode devin engx", "authz-验收", {"role": "验收", "engine": "zcode", "engine_reason": "用户点名"}))   # 只是最近限流不换；作者 devin 也避开
qpath=os.path.join(cf, "quota", "zcode.json"); os.makedirs(os.path.dirname(qpath), exist_ok=True)
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
open(qpath,"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":95.0,"resets_at":iso(n+3600)}]}))
print(pick("zcode engx", "namedq", {"role": "作者", "engine": "zcode", "engine_reason": "用户点名"}))   # 真用完（95%）才换
print(pick("zcode engx", "namedq2", {"role": "作者", "engine": "zcode", "engine_reason": "只有那家能做"}))   # 只有那家能做：真用完也等它
PYAZ
)"; zr=$?
[ "$(printf '%s\n' "$zq" | sed -n 1p)" = engc ] && [ "$(printf '%s\n' "$zq" | sed -n 2p)" = "enga engb" ] && [ "$(printf '%s\n' "$zq" | sed -n 3p)" = "enga engb" ] && [ "$(printf '%s\n' "$zq" | sed -n 4p)" = "enga engb" ] && [ "$(printf '%s\n' "$zq" | sed -n 5p)" = zcode ] && [ "$(printf '%s\n' "$zq" | sed -n 6p)" = engx ] && [ "$(printf '%s\n' "$zq" | sed -n 7p)" = zcode ]; zq_r=$?
rm -rf "$CF/quota" "$CF/cooldown" "$CF/near-limit"
mkdir -p _tmp/factory/fj; printf 'freec\n' > _tmp/factory/fj/free-failed
fjd="$(FAC_ENGINES='freec subc' python3 - "$H" "$PWD" <<'PYFJ'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump, quota
root=sys.argv[2]
print(pump.choose_engine(root, "fj", {"role": "调研"}, {}))
quota.mark_free_failure(root, "fj", ["freec", "subc"])
print(open(root + "/_tmp/factory/fj/free-failed").read().split())
PYFJ
)"; e=$?
[ "$(printf '%s\n' "$fjd" | sed -n 1p)" = subc ] && has "$fjd" "'freec'" && ! has "$fjd" "'subc'"; f=$?
[ "$(FAC_ENGINES='freec subc' bash "$F" next 调研 --job fj 2>/dev/null | cut -d' ' -f1)" = subc ]; g=$?
cat > "$EN/freef" <<'EF'
#!/usr/bin/env bash
# 收费：免费
EF
chmod +x "$EN/freef"
mkdir -p _tmp/factory/pff/out-freef
printf 'HTTP 404 model_not_found: model is not found\n' > _tmp/factory/pff/out-freef/stderr.txt
printf '1\n' > _tmp/factory/pff/out-freef/rc
fres="$(FAC_ENGINES='freef subc' python3 - "$H" "$PWD" <<'PYFF'
import os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; fd=os.path.join(root,"_tmp","factory","pff"); os.makedirs(fd,exist_ok=True)
brief="角色：作者\n引擎：freef 自检\n资源：cpu=0.1 mem=0.1\n# 改\n"
open(os.path.join(fd,"brief.md"),"w",encoding="utf-8").write(brief)
st={"inflight":{"pff":{"pid":0,"engine":"freef","role":"作者","started":time.time()-1,"worktree":"","log_offset":0,"brief_hash":pump.brief_hash(brief),"author":""}},"env_retries":{},"verdicts":{},"rounds":{}}
pump.finalize_one(root, st, "pff", {}, step_mode=True)
print("freefail", os.path.exists(os.path.join(fd,"free-failed")))
print("fault", "freef" in (st.get("engine_bad",{}).get("pff") or {}))
PYFF
)"; ffr=$?
has "$fres" 'freefail False' && has "$fres" 'fault True'; ff=$?
rm -rf _tmp/factory/fj _tmp/factory/authorj _tmp/factory/pff _tmp/factory/authz _tmp/factory/authort _tmp/factory/authort2 .factory/queue/pff "$EN/freec" "$EN/subc" "$EN/freef" "$EN/zcode" "$EN/devin" "$EN/engx"
if [ -f "$T/tally.pick10" ]; then mv "$T/tally.pick10" _tmp/factory/tally.jsonl; else rm -f _tmp/factory/tally.jsonl; fi
rm -rf "$CF/engine-faults"
[ "$a$b$c$d$e$f$g$zr$zq_r$ffr$ff" = 00000000000 ]; h=$?
ok "作者记成一组：改动作者写几家、out-*/tally/runs 记录查全，审查验收避开整组；带理由点名只是最近限流不换、真用完才换、“只有那家能做”等恢复；免费做砸一次下一次自动换订阅，工人自己故障不算做砸 $zr$zq_r$ffr$ff" $h

# 11. 额度接口：泵每 10 分钟查一次并存 ~/.config/factory/quota/<家>.json，过期 30 分钟不算数；
#     --quota 超时和坏 JSON 不挡派活；fac agents 和 fac dispatch status 每家一行（收费、各窗口、重置、按现在用法哪天用完）
#     （负向核对：不存/不按 10 分钟/过期还信/超时卡住/坏 JSON 崩/报告少字段，各条红）
cat > "$EN/qgood" <<'EQ'
#!/usr/bin/env bash
# 收费：订阅
if [ "${1:-}" = --quota ]; then
  [ -n "${QLOG:-}" ] && echo x >> "$QLOG"
  printf '%s\n' '{"plan":"max","windows":[{"name":"5小时","used_pct":12.5,"resets_at":"2030-01-01T00:00:00Z"},{"name":"每周","used_pct":77.0,"resets_at":"2030-01-02T00:00:00Z"}],"left_usd":42.5}'
  exit 0
fi
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EQ
cat > "$EN/qbad" <<'EQ'
#!/usr/bin/env bash
# 收费：订阅
if [ "${1:-}" = --quota ]; then printf 'not json\n'; exit 0; fi
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EQ
cat > "$EN/qslow" <<'EQ'
#!/usr/bin/env bash
# 收费：订阅
if [ "${1:-}" = --quota ]; then sleep 5; exit 0; fi
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EQ
cat > "$EN/qleak" <<'EQ'
#!/usr/bin/env bash
# 收费：订阅
if [ "${1:-}" = --quota ]; then printf '%s\n' '{"plan":"me@secret.example sk-abcdef123456","windows":[{"name":"5小时 me@secret.example sk-abcdef123456","used_pct":20,"resets_at":"2030-01-01T00:00:00Z"}]}'; exit 0; fi
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EQ
cat > "$EN/qgood2" <<'EQ'
#!/usr/bin/env bash
# 收费：按量
if [ "${1:-}" = --quota ]; then printf '%s\n' '{"plan":"payg","windows":[{"name":"每周","used_pct":3.0,"resets_at":"2030-01-02T00:00:00Z"}]}'; exit 0; fi
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EQ
chmod +x "$EN/qgood" "$EN/qbad" "$EN/qslow" "$EN/qleak" "$EN/qgood2"
rm -rf "$CF/quota"; : > "$T/qlog"
qres="$(QLOG="$T/qlog" FAC_QUOTA_TIMEOUT=0.3 python3 - "$H" <<'PYQQ'
import json,os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
q=quota.refresh_engine("qgood", force=True)
assert q and q["plan"]=="max" and abs(q["windows"][0]["used_pct"]-12.5)<0.001 and abs(q.get("left_usd",0)-42.5)<0.001, q
assert os.path.exists(quota.quota_path("qgood"))
n1=len(open(os.environ["QLOG"]).read().splitlines())
quota.refresh_engine("qgood")
n2=len(open(os.environ["QLOG"]).read().splitlines())
assert n1==1 and n2==1, (n1,n2)
assert quota.read_quota("qgood", time.time()+31*60) is None
assert quota.refresh_engine("qbad", force=True) is None
t=time.time(); assert quota.refresh_engine("qslow", force=True) is None; assert time.time()-t < 2
assert quota.QUERY_WAIT == 20
line=quota.report_line("qgood")
for k in ("收费：订阅","5小时 已用 12.5%","每周 已用 77.0%","重置","按现在的用法","余额 $42.50"):
    assert k in line, (k,line)
ql=quota.refresh_engine("qleak", force=True)
assert ql and "secret.example" not in json.dumps(ql, ensure_ascii=False) and "sk-abcdef123456" not in json.dumps(ql, ensure_ascii=False), ql
ll=quota.report_line("qleak")
assert "secret.example" not in ll and "sk-abcdef123456" not in ll and "…" in ll, ll
print("ok")
PYQQ
)"; a=$?
[ "$qres" = ok ]; b=$?
rm -rf "$CF/quota"; : > "$T/qlog"
outside env FAC_ENGINES='qgood' QLOG="$T/qlog" bash "$F" pump --step --max 0 > "$T/qpump" 2>&1; c=$?
[ -f "$CF/quota/qgood.json" ] && [ "$(wc -l < "$T/qlog" | tr -d ' ')" = 1 ]; d=$?
printf '角色：调研\n引擎：qbad 自检\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb qbadp
outside env FAC_ENGINES='qbad' FAC_QUOTA_TIMEOUT=0.3 bash "$F" add qbadp >/dev/null 2>&1
pstep FAC_ENGINES='qbad' FAC_QUOTA_TIMEOUT=0.3; e=$?
waitfor '[ -f _tmp/factory/qbadp/out-qbad/rc ]' 30; f=$?
[ "$(cat _tmp/factory/qbadp/out-qbad/rc 2>/dev/null)" = 0 ]; g=$?
python3 "$H/scripts/quota.py" query --engine qgood2 --force >/dev/null 2>&1
ds="$(FAC_ENGINES='qgood qgood2' bash "$F" dispatch status 2>&1)"
has "$ds" 'qgood：收费：订阅' && has "$ds" 'qgood2：收费：按量' && has "$ds" '5小时 已用 12.5%' && has "$ds" '每周 已用 77.0%' && has "$ds" '每周 已用 3.0%' && has "$ds" '重置' && has "$ds" '按现在的用法' && [ "$(printf '%s\n' "$ds" | grep -c '^qgood：收费：订阅')" = 1 ] && [ "$(printf '%s\n' "$ds" | grep -c '^qgood2：收费：按量')" = 1 ]; h=$?
ag="$(FAC_ENGINES='qgood qgood2' bash "$F" agents 2>&1)"
has "$ag" '收费：订阅' && has "$ag" '收费：按量' && has "$ag" '已用 12.5%' && has "$ag" '已用 77.0%' && has "$ag" '已用 3.0%' && has "$ag" '重置' && has "$ag" '按现在的用法' && [ "$(printf '%s\n' "$ag" | grep -c '^qgood：.*收费：订阅')" = 1 ] && [ "$(printf '%s\n' "$ag" | grep -c '^qgood2：.*收费：按量')" = 1 ]; i=$?
idle; clnq; rm -rf _tmp/factory/qbadp _tmp/factory/qgood
rm -f "$EN/qgood" "$EN/qbad" "$EN/qslow" "$EN/qleak" "$EN/qgood2"
[ "$a$b$c$d$e$f$g$h$i" = 000000000 ]; j=$?
ok "额度接口：泵每 10 分钟查并存 quota/<家>.json、过期 30 分钟不算数、坏 JSON 和超时不挡派活、不打印邮箱密钥；fac agents 和 fac dispatch status 每家一行（收费/各窗口/重置/按现在的用法）" $j

# 12. 泵发起的 fac run 一开工就看见这家在歇、有别家能接：不原地等，退 75 把活交回来；泵收它时回队换人，不占环境失败名额，
#     不把只是在歇的免费工人记成做砸；同一件只这样白换一次，再退 75 照环境失败收（那条有次数上限，不会来回打转）
#     （负向核对：finalize_one 不认这个 75，头一条走环境失败：env_retries 加一、free-failed 记下，红；去掉“只换一次”，第二条红）
cat > "$EN/freea" <<'EF'
#!/usr/bin/env bash
# 收费：免费
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EF
chmod +x "$EN/freea"
clnq; rm -rf _tmp/factory/sw1
sw_out="$(FAC_ENGINES='freea enga' python3 - "$H" "$PWD" <<'PYSW'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root = sys.argv[2]; job = "sw1"
fd = os.path.join(root, "_tmp", "factory", job); os.makedirs(fd, exist_ok=True)
brief = "角色：调研\n引擎：freea 自检\n资源：cpu=0.1 mem=0.1\n# 查\n"
open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(brief)
pd = pump.pump_dir(root)
open(os.path.join(pd, job + ".log"), "w", encoding="utf-8").write("换 enga 接着跑：freea 到 12:00 恢复（额度用完），有别家能接，不在 fac run 里原地等\n")
open(os.path.join(pd, job + ".fac-rc"), "w").write("75\n")
def once():
    st = pump.load_state(root)
    st["inflight"][job] = {"pid": 0, "engine": "freea", "role": "调研", "started": time.time(), "worktree": "", "log_offset": 0,
                           "brief_hash": pump.brief_hash(brief), "author": ""}
    pump.finalize_one(root, st, job, {}, step_mode=True)
    return st
qb = os.path.join(pump.queue_dir(root), job, "brief.md")
st = once()
a = os.path.isfile(qb) and not st.get("env_retries", {}).get(job) and not os.path.exists(os.path.join(fd, "free-failed"))
os.remove(qb)
st = once()   # 又退 75（泵和 fac run 对“别家”的看法凑不到一起）：不再白换，照环境失败收
b = int(st.get("env_retries", {}).get(job) or 0) == 1
print("ok" if a and b else "bad a=%s b=%s" % (a, b))
PYSW

)"; sw_out="$(printf '%s\n' "$sw_out" | tail -1)"; a=$?   # finalize_one 的“收：…”打在标准输出，只比末行
[ "$sw_out" = ok ]; b=$?
clnq; rm -rf _tmp/factory/sw1; rm -f "$EN/freea"
[ "$a$b" = 00 ]; ok "泵发起的 fac run 开工时发现在歇、有别家能接：退 75 交回来，泵回队换人（不占环境失败名额、不把在歇的免费工人记成做砸），只白换一次 $sw_out" $b

# 13. 到 95% 真停派（点名“只有那家能做”、标优先、标最前都不起工人，留队写等谁恢复几点重置，到点自动派）；
#     派不了逐家说真原因（作者那组不能验自己的；只有一家过 85% 照样派、到 95% 才留队等几点重置），泵的叫醒、fac next、dispatch status 同一处话；
#     因额度让开的不叫醒，到点自动派；真没装工人才说去装；fac next 验收/审查 --job 也照作者那组避开，预览和真派同一家
#     （负向核对：dispatch_one 不拦 only_that 的额度 95，p13a 起工人，红；unavailable_reasons 不写作者那组/85 原因，事件和状态没有那几句，红；
#      next 不按 --job 收集作者那组，预览给 suba，红）
cat > "$EN/suba" <<'ES'
#!/usr/bin/env bash
# 收费：订阅
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
ES
cat > "$EN/subb" <<'ES'
#!/usr/bin/env bash
# 收费：订阅
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
ES
chmod +x "$EN/suba" "$EN/subb"
clnq; rm -rf "$CF/quota" "$CF/cooldown" "$CF/near-limit" _tmp/factory/p13a* _tmp/factory/p13q* _tmp/factory/p13v* _tmp/factory/p13aj*
for j in p13a p13b p13c; do
  extra=""; [ "$j" = p13b ] && extra=$'优先：5\n'; [ "$j" = p13c ] && extra=$'最前：是\n'
  printf '角色：调研\n引擎：suba 只有那家能做\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n%s\n# 查\n' "$extra" | qb "$j"
  outside env FAC_ENGINES='suba subb' bash "$F" add "$j" > "$T/p13add" 2>&1 || : 
done
python3 - "$CF/quota/suba.json" <<'PYQ13'
import datetime, json, os, sys, time
d = os.path.dirname(sys.argv[1]); os.makedirs(d, exist_ok=True)
reset = int(time.time()) + 300
iso = datetime.datetime.fromtimestamp(reset, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
open(sys.argv[1], "w").write(json.dumps({"plan": "p", "windows": [{"name": "5小时", "used_pct": 95.0, "resets_at": iso}]}))
open(os.path.join(d, ".p13reset"), "w").write(str(reset))
PYQ13
outside env FAC_ENGINES='suba subb' bash "$F" pump --step --max 3 > "$T/p13step1" 2>&1; a=$?
[ ! -e _tmp/factory/p13a/out-suba ] && [ ! -e _tmp/factory/p13b/out-suba ] && [ ! -e _tmp/factory/p13c/out-suba ] && \
  [ ! -e _tmp/factory/p13a/out-subb ] && [ ! -e _tmp/factory/p13b/out-subb ] && [ ! -e _tmp/factory/p13c/out-subb ] && \
  [ -f .factory/queue/p13a/brief.md ] && [ -f .factory/queue/p13b/brief.md ] && [ -f .factory/queue/p13c/brief.md ]; b=$?
nres="$(grep -o '等 suba 的额度恢复' "$T/p13step1" | wc -l | tr -d ' ')"; [ "$nres" -ge 3 ] && grep -q '重置' "$T/p13step1"; c=$?
clk="$(date +%H:%M)"; ds="$(FAC_ENGINES='suba subb' bash "$F" dispatch status 2>&1)"; has "$ds" '等 suba 的额度恢复'; d=$?
quota_due "$CF/quota/suba.json"
outside env FAC_ENGINES='suba subb' bash "$F" pump --step --max 3 > "$T/p13step2" 2>&1; e=$?
waitfor '[ -f _tmp/factory/p13a/out-suba/rc ] && [ -f _tmp/factory/p13b/out-suba/rc ] && [ -f _tmp/factory/p13c/out-suba/rc ]' 30; f=$?
[ ! -e _tmp/factory/p13a/out-subb ] && [ ! -e _tmp/factory/p13b/out-subb ] && [ ! -e _tmp/factory/p13c/out-subb ]; g=$?
idle; clnq; rm -rf "$CF/quota" _tmp/factory/p13a* _tmp/factory/p13b* _tmp/factory/p13c*
[ "$a$b$c$d$e$f$g" = 0000000 ]; r=$?; [ $r = 0 ] || { echo "--13a rc=$a$b 留队=$c 原因=$d 到点=$e$f 没换=$g--"; cat "$T/p13step1" "$T/p13step2" "$ds" 2>/dev/null; }
ok "95% 真停派：点名只有那家能做、标优先、标最前都不起工人，留队写等 suba 额度恢复到几点重置，到点自动派且不换别家" $r

# 13b. 全是作者那两家：泵叫醒一次逐家说清，fac next 和 dispatch status 同一处话，不叫去装工人
qb p13aj; printf '角色：审查\n改动作者：suba subb\n工作树：_tmp/wt-x\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 审\n' > _tmp/factory/p13aj/brief.md
outside env FAC_ENGINES='suba subb' bash "$F" add p13aj > "$T/p13ajadd" 2>&1; a=$?
outside env FAC_ENGINES='suba subb' bash "$F" pump --step --max 1 > "$T/p13ajstep" 2>&1; b=$?
evline="$(cat .factory/pump/events.jsonl 2>/dev/null)"
has "$evline" '"reason": "没有可选的工人"' && has "$evline" 'suba：写过这条分支，不能验自己的' && has "$evline" 'subb：写过这条分支，不能验自己的' && ! has "$evline" '装一家工人'; c=$?
outside env FAC_ENGINES='suba subb' bash "$F" pump --step --max 1 >> "$T/p13ajstep" 2>&1; d=$?
[ "$(grep -c '"reason": "没有可选的工人"' .factory/pump/events.jsonl 2>/dev/null)" = 1 ]; e=$?
st="$(FAC_ENGINES='suba subb' bash "$F" dispatch status 2>&1)"; has "$st" 'suba：写过这条分支，不能验自己的' && has "$st" 'subb：写过这条分支，不能验自己的'; f=$?
nx="$(FAC_ENGINES='suba subb' bash "$F" next 审查 --job p13aj 2>&1)"; has "$nx" 'suba：写过这条分支，不能验自己的' && has "$nx" 'subb：写过这条分支，不能验自己的' && ! has "$nx" '装一家'; g=$?
[ ! -e _tmp/factory/p13aj/out-suba ] && [ ! -e _tmp/factory/p13aj/out-subb ]; h=$?
[ "$a$b$c$d$e$f$g$h" = 00000000 ]; r=$?; [ $r = 0 ] || { echo "--13b 加=$a 步=$b 叫醒=$c 再步=$d$e 状态=$f next=$g 没起=$h--"; cat "$T/p13ajadd" "$T/p13ajstep" "$st" "$nx" 2>/dev/null; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "全是作者派不了：泵叫醒一次逐家写“写过这条分支，不能验自己的”，fac next 和 dispatch status 同一处话，不叫去装" $r
clnq; rm -rf _tmp/factory/p13aj

# 13c. 只有一家且过 85%（87.55%）：警示但不硬拦——立刻派工、留在没有队、报一句“同档降权未停派”、到点照旧；
#      真到 95% 才停派留队等重置；真没装工人才说去装
#      （负向核对：85% 仍旧硬拦留队，a 起不来、队列还有活，红；95% 也照派，停派那条红）
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p13q
outside env FAC_ENGINES='suba' bash "$F" add p13q >/dev/null 2>&1; a=$?
mkdir -p "$CF/quota"; python3 - "$CF/quota/suba.json" <<'PYQ13C'
import datetime, json, os, sys, time
reset = int(time.time()) + 300
iso = datetime.datetime.fromtimestamp(reset, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
open(sys.argv[1], "w").write(json.dumps({"plan": "p", "windows": [{"name": "5小时", "used_pct": 87.55, "resets_at": iso}]}))
open(os.path.join(os.path.dirname(sys.argv[1]), ".p13reset"), "w").write(str(reset))
PYQ13C
outside env FAC_ENGINES='suba' bash "$F" pump --step --max 1 > "$T/p13qstep" 2>&1; b=$?
waitfor '[ -f _tmp/factory/p13q/out-suba/rc ]' 30; c=$?
! grep -q '"reason": "没有可选的工人"' .factory/pump/events.jsonl 2>/dev/null; d=$?
repq="$(FAC_ENGINES='suba' python3 "$H/scripts/quota.py" report --engine suba 2>&1)"; has "$repq" '警示：额度已用 87.5%（≥85% 同档降权，未停派）'; e=$?
qnext="$(FAC_ENGINES='suba' bash "$F" next 调研 2>/dev/null | cut -d' ' -f1)"; [ "$qnext" = suba ]; f=$?
idle; clnq; rm -rf _tmp/factory/p13q
python3 - "$CF/quota/suba.json" <<'PYQ13D'
import datetime, json, os, sys, time
reset = int(time.time()) + 300
iso = datetime.datetime.fromtimestamp(reset, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
open(sys.argv[1], "w").write(json.dumps({"plan": "p", "windows": [{"name": "5小时", "used_pct": 95.0, "resets_at": iso}]}))
PYQ13D
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p13q95
outside env FAC_ENGINES='suba' bash "$F" add p13q95 >/dev/null 2>&1; g=$?
outside env FAC_ENGINES='suba' bash "$F" pump --step --max 1 > "$T/p13q95step" 2>&1; h=$?
[ ! -e _tmp/factory/p13q95/out-suba ] && [ -f .factory/queue/p13q95/brief.md ] && has "$(cat "$T/p13q95step")" '额度用过 95%，停派'; i=$?
idle; clnq; rm -rf _tmp/factory/p13q95 "$CF/quota"
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p13none
outside env FAC_ENGINES='' bash "$F" add p13none >/dev/null 2>&1; j=$?
outside env FAC_ENGINES='' bash "$F" pump --step --max 1 > "$T/p13none" 2>&1; k=$?
evn="$(cat .factory/pump/events.jsonl 2>/dev/null)"; has "$evn" '"reason": "没有可选的工人"' && has "$evn" '装一家工人'; l=$?
clnq; rm -rf _tmp/factory/p13none
[ "$a$b$c$d$e$f$g$h$i$j$k$l" = 000000000000 ]; r=$?; [ $r = 0 ] || { echo "--13c 加=$a 步=$b 跑完=$c 不叫=$d 警示=$e next=$f 95加=$g 95步=$h 95留队=$i none=$j$k$l--"; cat "$T/p13qstep" "$T/p13q95step" "$T/p13none" 2>/dev/null; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "只有一家过 85%（87.55%）：警示不硬拦，立刻派工不留队，report 打“警示：额度已用 87.5%（≥85% 同档降权，未停派）”；95% 才停派留队；真没装工人才说去装（${a}${b}${c}${d}${e}${f}${g}${h}${i}${j}${k}${l}）" $r

# 13d. fac next 验收/审查 --job 照作者那组避开：预览和真派同一家
clnq; rm -rf _tmp/factory/p13v*
for r in 审查 验收; do
  j="p13v-$r"; qb "$j"
  if [ "$r" = 审查 ]; then printf '角色：审查\n改动作者：suba\n工作树：_tmp/wt-x\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 审\n' > "_tmp/factory/$j/brief.md"
  else printf '角色：验收\n改动作者：suba\n作者工作树：_tmp/wt-x\n资源：cpu=0.1 mem=0.1\n需要：无界面\n时限：2 分钟\n\n# 验\n## 照样要能用的\n没有收紧\n' > "_tmp/factory/$j/brief.md"; fi
done
pv="$(FAC_ENGINES='suba subb' bash "$F" next 审查 --job p13v-审查 2>/dev/null | cut -d' ' -f1)"; a=$?
pa="$(FAC_ENGINES='suba subb' bash "$F" next 验收 --job p13v-验收 2>/dev/null | cut -d' ' -f1)"; b=$?
[ "$pv" = subb ] && [ "$pa" = subb ]; c=$?
outside env FAC_ENGINES='suba subb' bash "$F" add p13v-审查 > "$T/p13vadd" 2>&1; d=$?
outside env FAC_ENGINES='suba subb' bash "$F" pump --step --max 1 > "$T/p13vstep" 2>&1; e=$?
waitfor '[ -f _tmp/factory/p13v-审查/out-subb/rc ]' 30; f=$?
[ ! -e _tmp/factory/p13v-审查/out-suba ] && grep -q '派：p13v-审查（subb' "$T/p13vstep"; g=$?
idle; clnq; rm -rf _tmp/factory/p13v-* "$EN/suba" "$EN/subb"
[ "$a$b$c$d$e$f$g" = 0000000 ]; r=$?; [ $r = 0 ] || { echo "--13d 预览审=$pv 预览验=$pa 同=$c 加=$d 步=$e 跑完=$f 真派=$g--"; cat "$T/p13vadd" "$T/p13vstep" 2>/dev/null; }
ok "fac next 审查/验收 --job 照作者那组避开：预览和真派的是同一家（${pv} / ${pa}）" $r

# 13e. 任务书点名“只有那家能做”、那家到 95%：fac next <角色> --job 的预览和泵一致（两边问的是同一个函数 quota.pinned_wait）——
#      不给别家、标准输出什么都不打、说的就是泵留队的那句（等 suba 的额度恢复、几点重置）、退出码同“现在没有能派的”；作者、调研、验收都一样
#      （负向核对：fac next 不问 pinned_wait，预览给 subb、退出码 0，红；泵和预览各写一份判断，话对不上，红）
cat > "$EN/suba" <<'ES'
#!/usr/bin/env bash
# 收费：订阅
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
ES
cp "$EN/suba" "$EN/subb"; chmod +x "$EN/suba" "$EN/subb"
clnq; rm -rf "$CF/quota" "$CF/cooldown" "$CF/near-limit" _tmp/factory/p13e*
python3 - "$CF/quota/suba.json" <<'PYQ13E'
import datetime, json, os, sys, time
d = os.path.dirname(sys.argv[1]); os.makedirs(d, exist_ok=True)
iso = datetime.datetime.fromtimestamp(int(time.time()) + 600, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
open(sys.argv[1], "w").write(json.dumps({"plan": "p", "windows": [{"name": "5小时", "used_pct": 95.0, "resets_at": iso}]}))
PYQ13E
printf '角色：作者\n引擎：suba 只有那家能做\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：pick/p13e/**\n预估：20 分 100 行\n\n# 改\n' | qb p13e
printf '角色：调研\n引擎：suba 只有那家能做\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p13e2
printf '角色：验收\n引擎：suba 只有那家能做\n作者工作树：_tmp/wt-x\n资源：cpu=0.1 mem=0.1\n需要：无界面\n时限：2 分钟\n\n# 验\n## 照样要能用的\n没有收紧\n' | qb p13ev-验收
for j in p13e p13e2 p13ev-验收; do outside env FAC_ENGINES='suba subb' bash "$F" add "$j" > "$T/p13eadd-$j" 2>&1 || :; done
outside env FAC_ENGINES='suba subb' bash "$F" pump --step --max 3 > "$T/p13estep" 2>&1; a=$?
python3 - "$T/p13estep" "$T/p13ewhy" <<'PY13E'
import json, sys
rows = {}
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if line.strip().startswith("{"):
        for w in json.loads(line).get("waiting") or []:
            rows[w["job"]] = w["why"]
open(sys.argv[2], "w", encoding="utf-8").write("".join(j + "\t" + rows.get(j, "") + "\n" for j in ("p13e", "p13e2", "p13ev-验收")))
PY13E
whyof() { awk -F'\t' -v j="$1" '$1==j{print $2}' "$T/p13ewhy"; }
nx1="$(FAC_ENGINES='suba subb' bash "$F" next 作者 --job p13e 2>"$T/p13e1.err")"; r1=$?
nx2="$(FAC_ENGINES='suba subb' bash "$F" next 调研 --job p13e2 2>"$T/p13e2.err")"; r2=$?
nx3="$(FAC_ENGINES='suba subb' bash "$F" next 验收 --job p13ev-验收 2>"$T/p13e3.err")"; r3=$?
[ "$r1$r2$r3" = 222 ] && [ -z "$nx1$nx2$nx3" ]; b=$?
[ -n "$(whyof p13e)" ] && [ "$(whyof p13e)" = "$(whyof p13e2)" ] && [ "$(whyof p13e)" = "$(whyof p13ev-验收)" ] && \
  grep -qxF "$(whyof p13e)" "$T/p13e1.err" && grep -qxF "$(whyof p13e2)" "$T/p13e2.err" && grep -qxF "$(whyof p13ev-验收)" "$T/p13e3.err"; c=$?
has "$(whyof p13e)" '等额度恢复：suba：额度用过 95%' && has "$(whyof p13e)" '等 suba 的额度恢复' && has "$(whyof p13e)" '重置' && ! has "$(cat "$T/p13e1.err" "$T/p13e2.err" "$T/p13e3.err")" 'subb'; d=$?
[ ! -e _tmp/factory/p13e/out-suba ] && [ ! -e _tmp/factory/p13e/out-subb ] && [ ! -e _tmp/factory/p13ev-验收/out-subb ] && [ -f .factory/queue/p13e/brief.md ]; e=$?
idle; clnq; rm -rf "$CF/quota" _tmp/factory/p13e* "$EN/suba" "$EN/subb"
[ "$a$b$c$d$e" = 00000 ]; r=$?; [ $r = 0 ] || { echo "--13e 步=$a 退出码=$r1$r2$r3 标准输出=$b 同话=$c 内容=$d 没派=$e--"; cat "$T/p13ewhy" "$T/p13e1.err" "$T/p13e2.err" "$T/p13e3.err" 2>/dev/null | head -20; head -c 1500 "$T/p13estep"; }
ok "点名只有那家能做、那家到 95%：fac next 作者/调研/验收 --job 的预览和泵一致——不给别家、标准输出不打别家、说等 suba 的额度恢复几点重置、退出码同没有能派的 $a$b$c$d$e" $r

# 13f. 作者活被闸拦下、工人没真跑：不记 free-failed（记它是“免费的做砸了”，是工人自己的事）；真跑过做砸了照样记
#      （负向核对：finalize_one 不问 worker_ran，闸拦下没留退出码那条也记，红；worker_ran 对真跑过的也答没跑，真做砸不记，红）
cat > "$EN/freeg" <<'EF'
#!/usr/bin/env bash
# 收费：免费
EF
chmod +x "$EN/freeg"
clnq; rm -rf _tmp/factory/p13f*
fgr="$(FAC_ENGINES='freeg subb' python3 - "$H" "$PWD" <<'PYFG'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root = sys.argv[2]; os.makedirs(pump.pump_dir(root), exist_ok=True)
def once(job, fac_rc, blocked, ran):
    fd = os.path.join(root, "_tmp", "factory", job); os.makedirs(fd, exist_ok=True)
    brief = "角色：作者\n引擎：freeg 自检\n资源：cpu=0.1 mem=0.1\n# 改\n"
    open(os.path.join(fd, "brief.md"), "w", encoding="utf-8").write(brief)
    if fac_rc is not None:
        open(os.path.join(pump.pump_dir(root), job + ".fac-rc"), "w").write(str(fac_rc) + "\n")
    if blocked:
        open(os.path.join(fd, "blocked.txt"), "w", encoding="utf-8").write("项目配置\n主检出的 .factory 和主线上的不一样\n")
    if ran:
        out = os.path.join(fd, "out-freeg"); os.makedirs(out, exist_ok=True)
        open(os.path.join(out, "stdout.txt"), "w").write("没做成\n"); open(os.path.join(out, "rc"), "w").write("1\n")
    st = {"inflight": {job: {"pid": 0, "engine": "freeg", "role": "作者", "started": time.time() - 1, "worktree": "", "log_offset": 0,
                             "brief_hash": pump.brief_hash(brief), "author": ""}}, "env_retries": {}, "verdicts": {}, "rounds": {}, "suspended": {}}
    pump.save_state(root, st)
    said = ""
    try:
        pump.finalize_one(root, st, job, {}, step_mode=True)
    except pump.Wake as w:
        said = w.reason
    return said, os.path.exists(os.path.join(fd, "free-failed"))
a = once("p13fa", 2, True, False)     # 闸拦下：fac run 退 2、留了 blocked.txt，工人没起来
b = once("p13fb", None, True, False)  # 闸拦下、退出码没落下（泵重启过，进程也没了）
c = once("p13fc", 1, False, True)     # 真跑过、做砸了（不是工人自己的毛病）
print("gate", a[1] is False)
print("gate2", b[1] is False)
print("real", c[1] is True)
PYFG
)"; g=$?
has "$fgr" 'gate True' && has "$fgr" 'gate2 True' && has "$fgr" 'real True'; h=$?
rm -rf _tmp/factory/p13f* .factory/queue/p13f* "$EN/freeg"
[ "$g$h" = 00 ]; r=$?; [ $r = 0 ] || { echo "--13f py=$g--"; echo "$fgr" | head -20; }
ok "作者活被闸拦下、工人没真跑：不记 free-failed（退 2 留了 blocked.txt 的、退出码没落下的都不记）；真跑过做砸了照样记 $g$h" $r

# 14. 同家族均衡：a1 43% + a2 1%（# 同一家：a1）+ b1 无 quota，订阅混排不饿死无 quota 的 b1；
#     点名 a1 时明显更宽裕的兄弟 a2 自动替派并说清；单账号理由不换；差 5 个点才换（10.2 vs 5.2 精确 5.0 改派，10.1 vs 5.2 差 4.9 不改派）；冷却/坏 JSON/过期按规矩处理；
#     无理由点名过 85% 让开；带理由点名未过 95% 不因 85% 换别家或留队（同家族有更宽裕兄弟仍替派，否则留原账号）；
#     SUB_DEMOTE_PCT=70% 边界：同家族最宽裕账号 69% 正常混排，70% 排到健康无 --quota 订阅之后；
#     返工自动回原作者不触发 family_balance 改派；免费引擎 # 同一家：订阅家 不串读订阅额度；95% 停派
#     （负向核对：不按家族权重混排，b1 六轮一直是 0 次；点名分支不调 balance，choose_engine/预览/泵仍派 a1；
#      单账号也换，a1 被换走；坏 JSON 抛错或当 99% 停派；过期不清当 99% 停派；删掉 SUB_DEMOTE_PCT 判定线 70% 仍混排，红；
#      去掉 named_reason 恢复，带理由点名 85% 换走或留队，红；返工自动回原作者触发 balance，被换去兄弟并带点名文案，红；
#      read_quota 免费引擎回退读订阅家族 quota 文件，返回订阅套餐余额，红）
clnq; rm -rf "$CF/quota" "$CF/cooldown" "$CF/near-limit" "$CF/engine-faults"
cp "$EN/enga" "$EN/a1"; cp "$EN/enga" "$EN/b1"
{ printf '#!/usr/bin/env bash\n# 同一家：a1\n'; tail -n +2 "$EN/enga"; } > "$EN/a2"
chmod +x "$EN/a1" "$EN/a2" "$EN/b1"
cp _tmp/factory/tally.jsonl "$T/tally.pick14" 2>/dev/null || :; : > _tmp/factory/tally.jsonl
mix="$(FAC_ENGINES='a1 a2 b1' python3 - "$H" "$PWD" "$CF" <<'PYB14A'
import datetime,json,os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root=sys.argv[2]; cf=sys.argv[3]; qd=os.path.join(cf,"quota"); os.makedirs(qd,exist_ok=True)
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
put("a1",43.0); put("a2",1.0)
try: os.remove(os.path.join(qd,"b1.json"))
except OSError: pass
open(os.path.join(root,"_tmp","factory","tally.jsonl"),"w").close()
seq=[]
for i in range(6):
    e=quota.select_engine(root,"调研").get("engine","")
    seq.append(e)
    with open(os.path.join(root,"_tmp","factory","tally.jsonl"),"a") as f:
        f.write(json.dumps({"t":"x","job":"mix%d"%i,"engine":e,"role":"调研","br":"b"})+"\n")
print(" ".join(seq))
PYB14A
)"; a=$?
[ "$mix" = "a2 b1 a2 b1 a2 a2" ]; b=$?
: > _tmp/factory/tally.jsonl
qb pbal <<'EB'
角色：调研
引擎：a1 避开作者b1
资源：cpu=0.1 mem=0.1
时限：2 分钟

# 查
EB
outside env FAC_ENGINES='a1 a2' bash "$F" add pbal > "$T/baladd" 2>&1; c=$?
bal="$(FAC_ENGINES='a1 a2' python3 - "$H" "$PWD" <<'PYB14B'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; spec={"role":"调研","engine":"a1","engine_reason":"避开作者b1"}
got=pump.choose_engine(root,"balj",spec,{})
print(got)
print((spec.get("_named_switch") or {}).get("why",""))
PYB14B
)"; d=$?
[ "$(printf '%s\n' "$bal" | sed -n 1p)" = a2 ] && has "$(printf '%s\n' "$bal" | sed -n 2p)" '同家族均衡：a1 已用 43% → 改派 a2（已用 1%）'; e=$?
pv="$(FAC_ENGINES='a1 a2' bash "$F" next 调研 --job pbal 2>/dev/null)"; f=$?
[ "$(printf '%s\n' "$pv" | cut -d' ' -f1)" = a2 ] && has "$pv" '同家族均衡：a1 已用 43% → 改派 a2（已用 1%）'; g=$?
: > "$T/walk.log"
pstep FAC_ENGINES='a1 a2'; h=$?
waitfor '[ -f _tmp/factory/pbal/out-a2/rc ]' 30; i=$?
has "$(cat "$T/walk.log")" '同家族均衡：a1 已用 43% → 改派 a2（已用 1%）' && [ ! -e _tmp/factory/pbal/out-a1 ]; j=$?
idle; clnq
qb plock <<'EB'
角色：调研
引擎：a1 单账号验证
资源：cpu=0.1 mem=0.1
时限：2 分钟

# 查
EB
outside env FAC_ENGINES='a1 a2' bash "$F" add plock > "$T/lockadd" 2>&1; k=$?
lock="$(FAC_ENGINES='a1 a2' python3 - "$H" "$PWD" <<'PYB14C'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; spec={"role":"调研","engine":"a1","engine_reason":"单账号验证"}
got=pump.choose_engine(root,"lockj",spec,{})
print(got)
print("SW" if spec.get("_named_switch") else "NOSW")
PYB14C
)"; l=$?
lockpv="$(FAC_ENGINES='a1 a2' bash "$F" next 调研 --job plock 2>/dev/null)"; m=$?
[ "$(printf '%s\n' "$lock" | sed -n 1p)" = a1 ] && [ "$(printf '%s\n' "$lock" | sed -n 2p)" = NOSW ] && \
  [ "$(printf '%s\n' "$lockpv" | cut -d' ' -f1)" = a1 ] && ! has "$lockpv" '同家族均衡'; bn=$?
clnq
[ "$a$b$c$d$e$f$g$h$i$j$k$l$m$bn" = 00000000000000 ]; r=$?; [ $r = 0 ] || { echo "--14a mix=$mix pv=$pv lock=$lock lockpv=$lockpv--"; }
ok "同家族均衡：a1 43% + a2 1% + b1 无 quota 六轮按家族权重穿插（${mix}）；点名 a1 自动改派 a2，泵/预览/直接选同一句话；单账号理由不换（$a$b$c$d$e$f$g$h$i$j$k$l$m${bn}）" $r

rm -rf "$CF/quota" "$CF/cooldown"; mkdir -p "$CF/quota"
FAC_ENGINES='a1 a2' python3 - "$H" "$PWD" "$CF/quota" > "$T/bal14d" <<'PYB14D'
import datetime,json,os,sys,time
root=sys.argv[2]; qd=sys.argv[3]; sys.path.insert(0,sys.argv[1]+"/scripts"); import pump
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
put("a1",43.0); put("a2",40.0)
s={"role":"调研","engine":"a1","engine_reason":"用户点名"}
print("diff3", pump.choose_engine(root,"bd3",s,{}), "SW" if s.get("_named_switch") else "NOSW")
put("a2",38.0)
s={"role":"调研","engine":"a1","engine_reason":"用户点名"}
print("diff5", pump.choose_engine(root,"bd5",s,{}), (s.get("_named_switch") or {}).get("why",""))
os.makedirs(os.path.join(os.environ["HOME"],".config","factory","cooldown"),exist_ok=True)
open(os.path.join(os.environ["HOME"],".config","factory","cooldown","a1"),"w").write("%d 冷却\n" % (n+900))
s={"role":"调研","engine":"a1","engine_reason":"用户点名"}
print("cool", pump.choose_engine(root,"bdc",s,{}), (s.get("_named_switch") or {}).get("why",""))
os.remove(os.path.join(os.environ["HOME"],".config","factory","cooldown","a1"))
put("a1",10.2); put("a2",5.2)
s={"role":"调研","engine":"a1","engine_reason":"用户点名"}
print("fp50", pump.choose_engine(root,"bfp50",s,{}), (s.get("_named_switch") or {}).get("why",""))
put("a1",10.1); put("a2",5.2)
s={"role":"调研","engine":"a1","engine_reason":"用户点名"}
print("fp49", pump.choose_engine(root,"bfp49",s,{}), "SW" if s.get("_named_switch") else "NOSW")
PYB14D
o=$?; bd="$(cat "$T/bal14d")"
has "$bd" 'diff3 a1 NOSW' && has "$bd" 'diff5 a2 同家族均衡：a1 已用 43% → 改派 a2（已用 38%）' && \
  has "$bd" 'cool a2 同家族均衡：a1 已用 43% → 改派 a2（已用 38%）' && \
  has "$bd" 'fp50 a2 同家族均衡：a1 已用 10.2% → 改派 a2（已用 5.2%）' && has "$bd" 'fp49 a1 NOSW'; p=$?
rm -rf "$CF/cooldown"; printf '{坏的' > "$CF/quota/a1.json"
nxbad="$(FAC_ENGINES='a1' bash "$F" next 调研 2>/dev/null)"; q=$?
[ "$q" = 0 ] && [ "$(printf '%s\n' "$nxbad" | cut -d' ' -f1)" = a1 ]; s=$?
python3 - "$CF/quota/a1.json" <<'PYB14E'
import datetime,json,os,sys,time
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
p=sys.argv[1]; open(p,"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":99.0,"resets_at":iso(n+3600)}]}))
os.utime(p,(n-2000,n-2000))
PYB14E
nxexp="$(FAC_ENGINES='a1' bash "$F" next 调研 2>/dev/null)"; t=$?
[ "$t" = 0 ] && [ "$(printf '%s\n' "$nxexp" | cut -d' ' -f1)" = a1 ]; u=$?
python3 - "$CF/quota" <<'PYB14F'
import datetime,json,os,sys,time
cf=sys.argv[1]; n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
for name,pct in (("a1",85.0),("a2",85.0),("b1",50.0)):
    open(os.path.join(cf,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
PYB14F
nx85="$(FAC_ENGINES='a1 a2 b1' bash "$F" next 调研 2>/dev/null)"; v=$?
[ "$v" = 0 ] && [ "$(printf '%s\n' "$nx85" | cut -d' ' -f1)" = b1 ]; w=$?
qb p85 <<'EB'
角色：调研
引擎：a1 用户点名
资源：cpu=0.1 mem=0.1
时限：2 分钟

# 查
EB
outside env FAC_ENGINES='a1 a2 b1' bash "$F" add p85 > "$T/p85add" 2>&1
named85="$(FAC_ENGINES='a1 a2 b1' python3 - "$H" "$PWD" <<'PYB14H'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; spec={"role":"调研","engine":"a1","engine_reason":"用户点名"}
print(pump.choose_engine(root,"p85j",spec,{}))
PYB14H
)"; z1=$?
[ "$(printf '%s\n' "$named85" | head -1)" = a1 ]; z2=$?
nx85n="$(FAC_ENGINES='a1 a2 b1' bash "$F" next 调研 --job p85 2>/dev/null)"; z3=$?
[ "$z3" = 0 ] && [ "$(printf '%s\n' "$nx85n" | cut -d' ' -f1)" = a1 ]; z4=$?
clnq
python3 - "$CF/quota" <<'PYB14G'
import datetime,json,os,sys,time
cf=sys.argv[1]; n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
for name in ("a1","a2","b1"):
    open(os.path.join(cf,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":95.0,"resets_at":iso(n+3600)}]}))
PYB14G
nx95="$(FAC_ENGINES='a1 a2 b1' bash "$F" next 调研 2>/dev/null)"; xr=$?
[ "$xr" != 0 ] && [ -z "$nx95" ]; y=$?
rm -rf "$CF/quota"
if [ -f "$T/tally.pick14" ]; then mv "$T/tally.pick14" _tmp/factory/tally.jsonl; else rm -f _tmp/factory/tally.jsonl; fi
rm -f "$EN/a1" "$EN/a2" "$EN/b1"
[ "$o$p$q$s$t$u$v$w$z1$z2$z3$z4$y" = 0000000000000 ]; r=$?; [ $r = 0 ] || { echo "--14b bd=$bd bad=$q/$nxbad exp=$t/$nxexp 85=$v/$nx85 named85=$z1$z2/$named85 pv=$z3$z4/$nx85n 95=$xr/$nx95--"; }
ok "同家族不均衡也守规矩：差 3 点不换、5 点换、10.2/5.2 精确 5.0 边界换而 10.1/5.2 不换、冷却换并说同家族均衡；坏 JSON/过期不算数；无理由点名 85% 让开、带理由点名过 85% 保留原账号、95% 停派（$o$p$q$s$t$u$v$w$z1$z2$z3$z4${y}）" $r

# 14c. SUB_DEMOTE_PCT=70% 边界：同家族 m1 75% + m2 69%（最宽裕）与无 --quota 订阅 n1 正常混排；
#      最宽裕 m2 到 70% 就排到健康无 --quota 订阅 n1 之后（只有这一家时仍能派）
#      （负向核对：删掉 SUB_DEMOTE_PCT 判定线，70% 仍和 69% 一样混排出现 m2，红）
cp "$EN/enga" "$EN/m1"; cp "$EN/enga" "$EN/n1"
{ printf '#!/usr/bin/env bash\n# 同一家：m1\n'; tail -n +2 "$EN/enga"; } > "$EN/m2"
chmod +x "$EN/m1" "$EN/m2" "$EN/n1"
rm -rf "$CF/quota"; mkdir -p "$CF/quota"
cp _tmp/factory/tally.jsonl "$T/tally.pick14c" 2>/dev/null || :; : > _tmp/factory/tally.jsonl
pct14="$(FAC_ENGINES='m1 m2 n1' python3 - "$H" "$PWD" "$CF" <<'PYB14P'
import datetime,json,os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root=sys.argv[2]; cf=sys.argv[3]; qd=os.path.join(cf,"quota"); os.makedirs(qd,exist_ok=True)
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
def run(s1,s2):
    open(os.path.join(root,"_tmp","factory","tally.jsonl"),"w").close()
    put("m1",s1); put("m2",s2)
    try: os.remove(os.path.join(qd,"n1.json"))
    except OSError: pass
    seq=[]
    for i in range(6):
        e=quota.select_engine(root,"调研").get("engine","")
        seq.append(e)
        with open(os.path.join(root,"_tmp","factory","tally.jsonl"),"a") as f:
            f.write(json.dumps({"t":"x","job":"sm%d"%i,"engine":e,"role":"调研","br":"b"})+"\n")
    return " ".join(seq)
print("p69", run(75.0,69.0))
print("p70", run(76.0,70.0))
os.environ["FAC_ENGINES"]="m1 m2"
print("only70", quota.select_engine(root,"调研").get("engine",""))
PYB14P
)"; a=$?
has "$pct14" 'p69 m2 n1 n1 m2 n1 n1' && has "$pct14" 'p70 n1 n1 n1 n1 n1 n1' && has "$pct14" 'only70 m2'; b=$?
rm -rf "$CF/quota" _tmp/factory/sm*
if [ -f "$T/tally.pick14c" ]; then mv "$T/tally.pick14c" _tmp/factory/tally.jsonl; else rm -f _tmp/factory/tally.jsonl; fi
rm -f "$EN/m1" "$EN/m2" "$EN/n1"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--14c pct=$pct14--"; }
ok "SUB_DEMOTE_PCT 边界：同家族最宽裕账号 69% 与无 --quota 订阅正常混排（${pct14}）；70% 排到健康无 --quota 订阅之后，删掉判定线必红 $a$b" $r

# 14d. 带理由点名过 85% 保留原账号（同家族有更宽裕兄弟仍替派，单账号理由锁定原账号）；
#      返工自动回原作者不触发 family_balance 改派，也不打出“点名”误导文案
#      （负向核对：不带 not named_reason，85% 换去别家或留队，红；返工自动回原作者触发 balance，被换去兄弟并带 _named_switch，红）
cp "$EN/enga" "$EN/w1"; cp "$EN/enga" "$EN/x1"
{ printf '#!/usr/bin/env bash\n# 同一家：w1\n'; tail -n +2 "$EN/enga"; } > "$EN/w2"
chmod +x "$EN/w1" "$EN/w2" "$EN/x1"
rm -rf "$CF/quota" "$CF/cooldown"; mkdir -p "$CF/quota"
python3 - "$CF/quota" <<'PYB14W0'
import datetime,json,os,sys,time
qd=sys.argv[1]; n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
put("w1",85.0); put("w2",85.0); put("x1",50.0)
PYB14W0
qb p85b <<'EB'
角色：调研
引擎：w1 用户点名
资源：cpu=0.1 mem=0.1
时限：2 分钟

# 查
EB
outside env FAC_ENGINES='w1 w2 x1' bash "$F" add p85b > "$T/p85badd" 2>&1
n85="$(FAC_ENGINES='w1 w2 x1' python3 - "$H" "$PWD" <<'PYB14W1'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; s={"role":"调研","engine":"w1","engine_reason":"用户点名"}
print(pump.choose_engine(root,"w85j",s,{}), "SW" if s.get("_named_switch") else "NOSW")
PYB14W1
)"; c=$?
pv85="$(FAC_ENGINES='w1 w2 x1' bash "$F" next 调研 --job p85b 2>/dev/null)"; d=$?
[ "$n85" = "w1 NOSW" ] && [ "$(printf '%s\n' "$pv85" | cut -d' ' -f1)" = w1 ]; e=$?
python3 - "$CF/quota" <<'PYB14W2'
import datetime,json,os,sys,time
qd=sys.argv[1]; n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
put("w2",50.0)
PYB14W2
n85s="$(FAC_ENGINES='w1 w2 x1' python3 - "$H" "$PWD" <<'PYB14W3'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; s={"role":"调研","engine":"w1","engine_reason":"用户点名"}
print(pump.choose_engine(root,"w85sj",s,{}), (s.get("_named_switch") or {}).get("why",""))
PYB14W3
)"; f=$?
pv85s="$(FAC_ENGINES='w1 w2 x1' bash "$F" next 调研 --job p85b 2>/dev/null)"; g=$?
[ "$(printf '%s\n' "$n85s" | cut -d' ' -f1)" = w2 ] && has "$n85s" '同家族均衡：w1 已用 85% → 改派 w2（已用 50%）' && \
  [ "$(printf '%s\n' "$pv85s" | cut -d' ' -f1)" = w2 ] && has "$pv85s" '同家族均衡：w1 已用 85% → 改派 w2（已用 50%）'; h=$?
nlock="$(FAC_ENGINES='w1 w2 x1' python3 - "$H" "$PWD" <<'PYB14W4'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; s={"role":"调研","engine":"w1","engine_reason":"单账号验证"}
print(pump.choose_engine(root,"w85lj",s,{}), "SW" if s.get("_named_switch") else "NOSW")
PYB14W4
)"; i=$?
[ "$nlock" = "w1 NOSW" ]; j=$?
python3 - "$CF/quota" <<'PYB14W5'
import datetime,json,os,sys,time
qd=sys.argv[1]; n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
put("w1",43.0); put("w2",1.0); put("x1",50.0)
PYB14W5
rwres="$(FAC_ENGINES='w1 w2 x1' python3 - "$H" "$PWD" "$CF" <<'PYB14W6'
import os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root=sys.argv[2]; cf=sys.argv[3]; st={"author_engine":{"rwj":"w1"}}
s={"role":"调研","type":"返工"}
print("auto", pump.choose_engine(root,"rwj",s,st), "SW" if s.get("_named_switch") else "NOSW")
s={"role":"调研","engine":"w1","engine_reason":"返工回原作者"}
print("reason", pump.choose_engine(root,"rwj2",s,{}), "SW" if s.get("_named_switch") else "NOSW")
os.makedirs(os.path.join(cf,"cooldown"),exist_ok=True)
open(os.path.join(cf,"cooldown","w1"),"w").write("%d 冷却\n" % (time.time()+900))
s={"role":"调研","type":"返工"}
print("hard", pump.choose_engine(root,"rwj",s,st) != "w1" and not s.get("_named_switch"))
os.remove(os.path.join(cf,"cooldown","w1"))
PYB14W6
)"; k=$?
has "$rwres" 'auto w1 NOSW' && has "$rwres" 'reason w1 NOSW' && has "$rwres" 'hard True'; l=$?
rm -rf "$CF/quota" "$CF/cooldown" _tmp/factory/p85b* _tmp/factory/rwj*; rm -f "$EN/w1" "$EN/w2" "$EN/x1"
[ "$c$d$e$f$g$h$i$j$k$l" = 0000000000 ]; r=$?; [ $r = 0 ] || { echo "--14d n85=$n85 pv=$pv85 n85s=$n85s pv85s=$pv85s nlock=$nlock rw=$rwres--"; }
ok "带理由点名过 85% 保留原账号、同家族有更宽裕兄弟仍替派、单账号理由锁定；返工自动回原作者不触发 family_balance 也不带点名文案（${c}${d}${e}${f}${g}${h}${i}${j}${k}${l}）" $r

# 14e. 免费引擎 # 同一家：订阅家 没有自己的 quota 文件时 read_quota 返回 None，不显示订阅余额；
#      fac agents / fac dispatch status 也不把同家族订阅账号的套餐余额挂到免费引擎名下；同为订阅档的兄弟照旧回退读写
#      （负向核对：read_quota 不核对收费档位就回退读家族文件，ffree 读到订阅套餐/余额，红）
cat > "$EN/fsub" <<'ES'
#!/usr/bin/env bash
# 收费：订阅
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
ES
{ printf '#!/usr/bin/env bash\n# 收费：免费\n# 同一家：fsub\n'; tail -n +2 "$EN/fsub"; } > "$EN/ffree"
{ printf '#!/usr/bin/env bash\n# 收费：订阅\n# 同一家：fsub\n'; tail -n +2 "$EN/fsub"; } > "$EN/fsub2"
chmod +x "$EN/fsub" "$EN/ffree" "$EN/fsub2"
rm -rf "$CF/quota"; mkdir -p "$CF/quota"
python3 - "$CF/quota/fsub.json" <<'PYB14Q'
import datetime,json,os,sys,time
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
open(sys.argv[1],"w").write(json.dumps({"plan":"订阅套餐","checked_at":n,"left_usd":12.5,"windows":[{"name":"5小时","used_pct":20.0,"resets_at":iso(n+3600)}]}))
PYB14Q
fq="$(FAC_ENGINES='ffree fsub2' python3 - "$H" <<'PYB14R'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
q_free=quota.read_quota("ffree"); q_sub=quota.read_quota("fsub2")
r_free=quota.report_line("ffree"); r_sub=quota.report_line("fsub2")
print("freeNone", q_free is None)
print("subOK", bool(q_sub and q_sub.get("plan")=="订阅套餐" and abs(q_sub.get("left_usd",0)-12.5)<0.01))
print("freeLine", ("收费：免费" in r_free and "查不到" in r_free and "订阅套餐" not in r_free and "12.50" not in r_free))
print("subLine", ("收费：订阅" in r_sub and "订阅套餐" in r_sub and "12.50" in r_sub))
PYB14R
)"; a=$?
has "$fq" 'freeNone True' && has "$fq" 'subOK True' && has "$fq" 'freeLine True' && has "$fq" 'subLine True'; b=$?
ag14="$(FAC_ENGINES='ffree fsub2' bash "$F" agents 2>&1)"; c=$?
agfree="$(printf '%s\n' "$ag14" | grep '^ffree：')"
has "$agfree" '收费：免费' && has "$agfree" '额度：查不到' && ! has "$agfree" '订阅套餐' && ! has "$agfree" '12.50'; d=$?
ds14="$(FAC_ENGINES='ffree fsub2' bash "$F" dispatch status 2>&1)"; e=$?
dsfree="$(printf '%s\n' "$ds14" | grep '^ffree：')"
has "$dsfree" '收费：免费' && has "$dsfree" '额度：查不到' && ! has "$dsfree" '订阅套餐' && ! has "$dsfree" '12.50'; f=$?
rm -rf "$CF/quota"; rm -f "$EN/fsub" "$EN/ffree" "$EN/fsub2"
[ "$a$b$c$d$e$f" = 000000 ]; r=$?; [ $r = 0 ] || { echo "--14e fq=$fq agfree=$agfree dsfree=$dsfree rc=$a$b$c$d$e$f--"; }
ok "免费引擎不串读同家族订阅额度：read_quota 返回 None、不显示订阅余额，fac agents/dispatch status 也不挂订阅套餐；订阅档兄弟仍照旧回退（${a}${b}${c}${d}${e}${f}）" $r

# 14e2. 按量引擎不回退读同家族订阅额度：pi 订阅账号 98.9% 停派时，订阅变体 pi-fast 照常回退停派；
#       按量 pi-pay 与免费 pi-free 的 read_quota 返回 None、engine_block_line 放行；select_engine 按 免费→订阅→按量 三档选，
#       免费与订阅都不可用时落到按量兜底 pi-pay
payhome="$T/payhome"; rm -rf "$payhome"; mkdir -p "$payhome/engines" "$payhome/quota"
cat > "$payhome/engines/pi" <<'ES'
#!/usr/bin/env bash
# 收费：订阅
echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
ES
{ printf '#!/usr/bin/env bash\n# 同一家：pi\n# 收费：订阅\n'; tail -n +2 "$payhome/engines/pi"; } > "$payhome/engines/pi-fast"
{ printf '#!/usr/bin/env bash\n# 同一家：pi\n# 收费：按量\n'; tail -n +2 "$payhome/engines/pi"; } > "$payhome/engines/pi-pay"
{ printf '#!/usr/bin/env bash\n# 同一家：pi\n# 收费：免费\n'; tail -n +2 "$payhome/engines/pi"; } > "$payhome/engines/pi-free"
chmod +x "$payhome/engines/pi" "$payhome/engines/pi-fast" "$payhome/engines/pi-pay" "$payhome/engines/pi-free"
python3 - "$payhome/quota/pi.json" <<'PYB14P'
import datetime,json,time
n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
open(__import__("sys").argv[1],"w").write(json.dumps({"plan":"订阅套餐","checked_at":n,"left_usd":12.5,"windows":[{"name":"周","used_pct":98.9,"resets_at":iso(n+3600)}]}))
PYB14P
pq="$(FAC_HOME="$payhome" FAC_ENGINES='pi pi-fast pi-pay pi-free' python3 - "$H" "$payhome" <<'PYB14Q'
import sys, os, time
sys.path.insert(0, sys.argv[1] + "/scripts")
os.environ.setdefault("FAC_HOME", sys.argv[2])
import quota, places
q_fast=quota.read_quota("pi-fast"); q_pay=quota.read_quota("pi-pay"); q_free=quota.read_quota("pi-free")
print("fastOK", bool(q_fast and q_fast.get("plan")=="订阅套餐"))
print("payNone", q_pay is None)
print("freeNone", q_free is None)
now=time.time()
lp,kindp,_=quota.engine_block_line("", "pi", now=now)
lf,kindf,_=quota.engine_block_line("", "pi-fast", now=now)
lpa,kindpa,_=quota.engine_block_line("", "pi-pay", now=now)
lfr,kindfr,_=quota.engine_block_line("", "pi-free", now=now)
print("piBlocked", bool(lp) and kindp=="quota95")
print("fastBlocked", bool(lf) and kindf=="quota95")
print("payAllowed", lpa=="" and kindpa=="")
print("freeAllowed", lfr=="" and kindfr=="")
r1=quota.select_engine(".", "调研").get("engine","")
print("selectedFree", r1)
PYB14Q
)"; a=$?
has "$pq" 'fastOK True' && has "$pq" 'payNone True' && has "$pq" 'freeNone True' && has "$pq" 'piBlocked True' && has "$pq" 'fastBlocked True' && has "$pq" 'payAllowed True' && has "$pq" 'freeAllowed True' && has "$pq" 'selectedFree pi-free'; b=$?
pq2="$(FAC_HOME="$payhome" FAC_ENGINES='pi pi-fast pi-pay' python3 - "$H" "$payhome" <<'PYB14R'
import sys, os
sys.path.insert(0, sys.argv[1] + "/scripts")
os.environ.setdefault("FAC_HOME", sys.argv[2])
import quota
r=quota.select_engine(".", "调研").get("engine","")
print("selectedPayg", r)
PYB14R
)"; c=$?
has "$pq2" 'selectedPayg pi-pay'; d=$?
rm -rf "$payhome"
[ "$a$b$c$d" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--14e2 pq=$pq pq2=$pq2 rc=$a$b$c$d--"; }
ok "按量引擎不回退订阅额度：订阅变体 pi-fast 照常停派；pi-pay/pi-free read_quota 为 None 且放行；select_engine 免费优先、免费与订阅不可用时落到 pi-pay（${a}${b}${c}${d}）" $r

# 14f. 同家族替派不跨收费档、不自动选 -fast：点名订阅账号 k1 过 85% 或冷却，
#      同家族存在额度更宽裕的按量档 k1-pay（1%）和 -fast 档 k1-fast（1%），
#      也只能改派同收费档、非 -fast 的兄弟 k1a（30%），balance_family_engine 与 fac next --job 一致；
#      只剩按量/-fast 兄弟时 balance 不改派，冷却时 fac next --job 也不兜底切去它们；
#      （负向核对：去掉收费档过滤或去掉 -fast 过滤任一条，best 都会变成 1% 的 k1-fast，两条断言红）
cat > "$EN/k1" <<'EK'
#!/usr/bin/env bash
# 收费：订阅
mkdir -p "$3"; echo 0 > "$3/rc"; printf '报告\n' > "$3/stdout.txt"
EK
{ printf '#!/usr/bin/env bash\n# 收费：订阅\n# 同一家：k1\n'; tail -n +2 "$EN/k1"; } > "$EN/k1a"
{ printf '#!/usr/bin/env bash\n# 收费：按量\n# 同一家：k1\n'; tail -n +2 "$EN/k1"; } > "$EN/k1-pay"
{ printf '#!/usr/bin/env bash\n# 收费：订阅\n# 同一家：k1\n'; tail -n +2 "$EN/k1"; } > "$EN/k1-fast"
chmod +x "$EN/k1" "$EN/k1a" "$EN/k1-pay" "$EN/k1-fast"
rm -rf "$CF/quota" "$CF/cooldown"; mkdir -p "$CF/quota"
python3 - "$CF/quota" <<'PYB14K'
import datetime,json,os,sys,time
qd=sys.argv[1]; n=time.time(); iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"5小时","used_pct":pct,"resets_at":iso(n+3600)}]}))
put("k1",90.0); put("k1a",30.0); put("k1-pay",1.0); put("k1-fast",1.0)
PYB14K
kbal="$(FAC_ENGINES='k1 k1a k1-pay k1-fast' python3 - "$H" "$PWD" "$CF" <<'PYB14L'
import os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root=sys.argv[2]; cf=sys.argv[3]
b=quota.balance_family_engine(root,"调研","k1",reason="用户点名")
print("bal85", b.get("engine"))
os.makedirs(os.path.join(cf,"cooldown"),exist_ok=True)
open(os.path.join(cf,"cooldown","k1"),"w").write("%d 冷却\n" % (time.time()+900))
b=quota.balance_family_engine(root,"调研","k1",reason="用户点名")
print("balcool", b.get("engine"))
os.environ["FAC_ENGINES"]="k1 k1-pay k1-fast"
b=quota.balance_family_engine(root,"调研","k1",reason="用户点名")
print("bonlybad", b.get("engine"))
PYB14L
)"; a=$?
has "$kbal" 'bal85 k1a' && has "$kbal" 'balcool k1a' && has "$kbal" 'bonlybad k1'; b=$?
rm -f "$CF/cooldown/k1"
qb k14f <<'EB'
角色：调研
引擎：k1 用户点名
资源：cpu=0.1 mem=0.1
时限：2 分钟

# 查
EB
outside env FAC_ENGINES='k1 k1a k1-pay k1-fast' bash "$F" add k14f > "$T/k14fadd" 2>&1; c=$?
kn85="$(FAC_ENGINES='k1 k1a k1-pay k1-fast' bash "$F" next 调研 --job k14f 2>/dev/null)"; d=$?
[ "$(printf '%s\n' "$kn85" | cut -d' ' -f1)" = k1a ] && ! has "$kn85" 'k1-fast' && ! has "$kn85" 'k1-pay'; e=$?
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+900 )) 冷却" > "$CF/cooldown/k1"
kncool="$(FAC_ENGINES='k1 k1a k1-pay k1-fast' bash "$F" next 调研 --job k14f 2>/dev/null)"; f=$?
[ "$(printf '%s\n' "$kncool" | cut -d' ' -f1)" = k1a ] && ! has "$kncool" 'k1-fast' && ! has "$kncool" 'k1-pay'; g=$?
rm -f "$CF/cooldown/k1"
knbad85="$(FAC_ENGINES='k1 k1-pay k1-fast' bash "$F" next 调研 --job k14f 2>/dev/null)"; h=$?
[ "$(printf '%s\n' "$knbad85" | cut -d' ' -f1)" = k1 ] && ! has "$knbad85" 'k1-fast' && ! has "$knbad85" 'k1-pay'; i=$?
echo "$(( $(date +%s)+900 )) 冷却" > "$CF/cooldown/k1"
knbadcool="$(FAC_ENGINES='k1 k1-pay k1-fast' bash "$F" next 调研 --job k14f 2>/dev/null)"; j=$?
[ "$j" != 0 ] && [ -z "$knbadcool" ]; k=$?
rm -rf "$CF/quota" "$CF/cooldown" _tmp/factory/k14f; clnq; rm -f "$EN/k1" "$EN/k1a" "$EN/k1-pay" "$EN/k1-fast"
[ "$a$b$c$d$e$f$g$h$i$k" = 0000000000 ] && [ "$j" != 0 ]; r=$?; [ $r = 0 ] || { echo "--14f kbal=$kbal kn85=$kn85 kncool=$kncool knbad85=$knbad85 rc=$j/$knbadcool--"; }
ok "同家族替派不跨收费档、不自动选 -fast：点名 k1 过 85% 或冷却只改派同档兄弟 k1a；只有按量/-fast 兄弟时 balance 不改派、冷却时 fac next --job 也不切去（${a}${b}${c}${d}${e}${f}${g}${h}${i}${j}${k}）" $r

# 14h. 高周占比不反换：点名 pi2（周用量 86.4%）、兄弟 pi（周用量 94.8%）、priority=True 时留在 pi2；
#      两边用量相等也留在 pi2；点名 pi（94.8%）、兄弟 pi2（86.4%）、priority=True 时正常切到 pi2；
#      named_bad 兜底不退化：点名 pi（96% ≥ 95% 停派）、兄弟 pi2（88%）照常切到 pi2
#      （负向核对：退回 >= HIGH_PCT 就无条件 switch=True，第一条会反换到用量更高的 pi，红）
{ printf '#!/usr/bin/env bash\n# 收费：订阅\n# 同一家：pi\n'; tail -n +2 "$EN/enga"; } > "$EN/pi"
{ printf '#!/usr/bin/env bash\n# 收费：订阅\n# 同一家：pi\n'; tail -n +2 "$EN/enga"; } > "$EN/pi2"
chmod +x "$EN/pi" "$EN/pi2"
rm -rf "$CF/quota"; mkdir -p "$CF/quota"
pi_bal="$(FAC_ENGINES='pi pi2' python3 - "$H" "$PWD" "$CF" <<'PYB14H'
import datetime,json,os,sys,time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root=sys.argv[2]; qd=os.path.join(sys.argv[3],"quota"); n=time.time()
iso=lambda t: datetime.datetime.fromtimestamp(t,datetime.timezone.utc).isoformat().replace("+00:00","Z")
def put(name,pct):
    open(os.path.join(qd,name+".json"),"w").write(json.dumps({"plan":"p","windows":[{"name":"每周","used_pct":pct,"resets_at":iso(n+7*86400)}]}))
def bal(named, priority=True):
    return quota.balance_family_engine(root,"调研",named,reason="用户点名",priority=priority)
put("pi2",86.4); put("pi",94.8)
r=bal("pi2"); print("keep", r.get("engine"), "SW" if r.get("note") or r.get("engine")!="pi2" else "NOSW")
put("pi",86.4)
r=bal("pi2"); print("equal", r.get("engine"), "SW" if r.get("note") or r.get("engine")!="pi2" else "NOSW")
put("pi",94.8)
r=bal("pi"); print("swap", r.get("engine"), r.get("why"))
put("pi",96.0); put("pi2",88.0)
r=bal("pi"); print("bad", r.get("engine"), r.get("why"))
PYB14H
)"; a=$?
has "$pi_bal" 'keep pi2 NOSW' && has "$pi_bal" 'equal pi2 NOSW' && \
  has "$pi_bal" 'swap pi2 同家族均衡：pi 已用 94.8% → 改派 pi2（已用 86.4%）' && \
  has "$pi_bal" 'bad pi2 同家族均衡：pi 已用 96% → 改派 pi2（已用 88%）'; b=$?
rm -rf "$CF/quota" "$CF/cooldown"; rm -f "$EN/pi" "$EN/pi2"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--14h a=$a b=$b--"; echo "$pi_bal"; }
ok "同家族高占比不反换：点名 pi2(86.4%) 不切向 pi(94.8%) 或同用量，点名 pi(94.8%) 切向更宽裕 pi2(86.4%)，pi 96% 硬阻断照常切 pi2(88%) $a$b" $r

# 14g. 单家族启用时，分支作者组含多轮别家作者也允许退回同家新会话审验，纯故障排除（nots）仍拦截
sf14="$(FAC_ENGINES='enga' python3 - "$H" <<'PYSF'
import sys; sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
r1 = quota.select_engine(".", "验收", authors=["enga", "otherfam"])
r2 = quota.select_engine(".", "验收", nots=["enga"], authors=["otherfam"])
r3 = quota.select_engine(".", "验收", nots=["enga"], authors=["enga"])
print("ok1", r1["engine"], "ok2", r2["engine"], "ok3", r3["engine"])
PYSF
)"
[ "$sf14" = "ok1 enga ok2  ok3 enga" ]; ok "单家族启用且分支含多轮别家作者时仍允许同家新会话审验，纯故障排除仍拦（${sf14}）" $?

# 15. 动态健康评分（0.12.0-beta.5 轨道 2）：有历史账本样本时，同档健康分明显更差的引擎排到后面；
#     输出含得分、各因子、有效并发上限、降权原因的透明结构；FAC_DYN_PICK=off 退回静态顺序
#     （负向核对：不按健康分降权，on 仍是 h1，红；FAC_DYN_PICK=off 仍按得分选 h2，红）
DR="$T/dynproj"; DH="$T/dynhf"; mkdir -p "$DR/_tmp/factory" "$DH"
dyn15="$(FAC_HOME="$DH" FAC_ENGINES='h1 h2' python3 - "$H" "$DR" <<'PY15'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import health_score, quota
root = sys.argv[2]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "w", encoding="utf-8") as f:
    for i in range(3):
        f.write(json.dumps({"t": iso(now - 100 + i), "job": "dj%d" % i, "engine": "h1", "role": "作者", "rc": 1, "br": "db%d" % i}) + "\n")
r = quota.select_engine(root, "调研")
rep = health_score.report(root=root, engines=["h1", "h2"], now=now)
print("on", r.get("engine"))
print("transparent", all(k in rep["h1"] for k in ("score", "factors", "effective_cap", "demote_reason")) and rep["h1"]["score"] + 15 <= rep["h2"]["score"])
os.environ["FAC_DYN_PICK"] = "off"
print("off", quota.select_engine(root, "调研").get("engine"))
PY15
)"; a=$?
has "$dyn15" 'on h2' && has "$dyn15" 'transparent True' && has "$dyn15" 'off h1'; b=$?
[ "$a$b" = 00 ]; ok "动态健康评分：有样本时同档明显更差的排到后面并输出透明结构；FAC_DYN_PICK=off 退回静态顺序 $a$b" $?

# 16. 自适应并发上限：窗口内高频限流按 6→3→2→1 阶梯收缩，未设基础上限给临时保护梯队
#     [None, FAC_DYN_THROTTLE_CAP*2, FAC_DYN_THROTTLE_CAP]（缺省 [None, 4, 2]，可调）；
#     回弹纯按账本：每连续成功 FAC_DYN_RECOVER_STREAK（缺省 3）次升一档（1→2→3→6），冷却刚到期 0 笔成功时
#     保持收缩上限试跑、不秒弹满，到期后满 3 笔成功才升一档（3→6）；FAC_DYN_PICK=off 原样返回
#     （负向核对：不做动态收缩，cap1 仍是 6，红；恢复后不回弹，rebound 仍是 1，红；
#      冷却到期无样本也弹满，expired 从 3 变成 6，红）
DR16="$T/dyncap"; mkdir -p "$DR16/_tmp/factory"
cap16="$(FAC_HOME="$T/dyncaphf" python3 - "$H" "$DR16" <<'PY16'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import health_score
root = sys.argv[2]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = os.path.join(root, "_tmp", "factory", "cost.jsonl")
def add(rows, eng, rc, n, t0, fk=""):
    with open(cost, "a", encoding="utf-8") as f:
        for i in range(n):
            d = {"t": iso(t0 + i), "job": "c%d" % (len(rows) + i), "engine": eng, "role": "作者", "rc": rc, "br": "cb%d" % (len(rows) + i)}
            if fk: d["fail_kind"] = fk
            f.write(json.dumps(d) + "\n")
    rows.extend(range(n))
rows = []
add(rows, "devin", 1, 2, now - 300, "quota")
print("cap1", health_score.effective_cap("devin", 6, root=root, now=now))
print("nocap", health_score.effective_cap("devin", None, root=root, now=now))
os.environ["FAC_DYN_THROTTLE_CAP"] = "4"
print("envcap", health_score.effective_cap("devin", None, root=root, now=now))
os.environ.pop("FAC_DYN_THROTTLE_CAP", None)
add(rows, "devin", 1, 2, now - 250, "quota")
print("cap2", health_score.effective_cap("devin", 6, root=root, now=now))
add(rows, "devin", 1, 2, now - 200, "quota")
print("cap3", health_score.effective_cap("devin", 6, root=root, now=now))
add(rows, "devin", 0, 3, now - 100)
print("r1", health_score.effective_cap("devin", 6, root=root, now=now))
add(rows, "devin", 0, 3, now - 90)
print("r2", health_score.effective_cap("devin", 6, root=root, now=now))
add(rows, "devin", 0, 14, now - 80)
print("rebound", health_score.effective_cap("devin", 6, root=root, now=now))
os.environ["FAC_DYN_PICK"] = "off"
print("off", health_score.effective_cap("devin", 6, root=root, now=now))
os.environ.pop("FAC_DYN_PICK", None)
# 冷却刚到期、到期后 0 笔成功：保持收缩上限试跑（6→[6,3,2,1] 里缩到 3），不按“冷却已过”秒弹满
r2 = os.path.join(root, "two"); os.makedirs(os.path.join(r2, "_tmp", "factory"), exist_ok=True)
with open(os.path.join(r2, "_tmp", "factory", "cost.jsonl"), "w", encoding="utf-8") as f:
    for i in range(2):
        f.write(json.dumps({"t": iso(now - 200 + i), "job": "e%d" % i, "engine": "devin", "role": "作者", "rc": 1, "fail_kind": "quota", "br": "eb%d" % i}) + "\n")
hf = os.environ.get("FAC_HOME") or os.path.expanduser("~/.config/factory")
os.makedirs(os.path.join(hf, "cooldown"), exist_ok=True)
open(os.path.join(hf, "cooldown", "devin"), "w").write("%d 额度用完\n" % int(now - 5))
print("expired", health_score.effective_cap("devin", 6, root=r2, now=now))
# 到期后连续成功满 recover_streak（3）笔才升一档：3 → 6
with open(os.path.join(r2, "_tmp", "factory", "cost.jsonl"), "a", encoding="utf-8") as f:
    for i in range(3):
        f.write(json.dumps({"t": iso(now - 4 + i), "job": "u%d" % i, "engine": "devin", "role": "作者", "rc": 0, "br": "ub%d" % i}) + "\n")
print("expiredup", health_score.effective_cap("devin", 6, root=r2, now=now))
PY16
)"; a=$?
has "$cap16" 'cap1 3' && has "$cap16" 'nocap 4' && has "$cap16" 'envcap 8' && has "$cap16" 'cap2 2' && has "$cap16" 'cap3 1' && has "$cap16" 'r1 2' && has "$cap16" 'r2 3' && has "$cap16" 'rebound 6' && has "$cap16" 'off 6' && has "$cap16" 'expired 3' && has "$cap16" 'expiredup 6'; b=$?
[ "$a$b" = 00 ]; ok "自适应并发上限：高频限流 6→3→2→1 阶梯收缩、无基础上限给保护梯队 [None,4,2] 且可配，每连续成功 3 次升一档 1→2→3→6，冷却到期 0 笔成功保持收缩（缩到 3 不秒弹满）、到期后满 3 笔成功才升到 6，FAC_DYN_PICK=off 原样返回 $a$b (${cap16//$'\n'/; })" $?

# 17. 异族全处于长冷却（≥30m）时自动退回作者家族新会话审验并在 note 注明；短冷却（5m）不退回、不逐家放宽强派，
#     返回空引擎等最早恢复的那家；异族恢复后立刻切回；
#     95% 停派且重置剩余 ≥ 阈值同样算长冷却；no_single_fallback 和 FAC_LONG_COOLDOWN_FALLBACK=off 禁止回退
#     （负向核对：不看冷却长度一律退回，short 变 ja、红；看一次就不再检查，recover 仍 ja、红）
DR17="$T/dynfb"; DH17="$T/dynfbf"; mkdir -p "$DR17/_tmp/factory" "$DH17/cooldown" "$DH17/quota"
fb17="$(FAC_CROSS_FAMILY=strict FAC_HOME="$DH17" FAC_ENGINES='ja jb jc' python3 - "$H" "$DR17" <<'PY17'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; now = time.time(); hf = os.environ["FAC_HOME"]
cd = os.path.join(hf, "cooldown"); qd = os.path.join(hf, "quota")
def cool(names, sec):
    for n in names:
        open(os.path.join(cd, n), "w").write("%d 额度用完\n" % int(now + sec))
def uncool(names):
    for n in names:
        try: os.remove(os.path.join(cd, n))
        except OSError: pass
cool(["jb", "jc"], 3600)
r = quota.select_engine(root, "验收", authors=["ja"])
print("long", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
cool(["jb", "jc"], 300)
r = quota.select_engine(root, "验收", authors=["ja"])
print("short", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""), int(r.get("until") or 0) > 0)
cool(["jb", "jc"], 3600); uncool(["jb"])
r = quota.select_engine(root, "验收", authors=["ja"])
print("recover", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
uncool(["jb", "jc"])
r = quota.select_engine(root, "审查", authors=["ja"])
print("nofallback", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
# 95% 停派且重置还很久：算长冷却；重置近了不算
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def putq(sec):
    for n in ("jb", "jc"):
        open(os.path.join(qd, n + ".json"), "w").write(json.dumps({"plan": "p", "windows": [{"name": "5小时", "used_pct": 95.0, "resets_at": iso(now + sec)}]}))
putq(3600)
r = quota.select_engine(root, "验收", authors=["ja"])
print("q95long", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
putq(300)
r = quota.select_engine(root, "验收", authors=["ja"])
print("q95short", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
# 开关 / no_single_fallback 禁止回退
putq(3600)
os.environ["FAC_LONG_COOLDOWN_FALLBACK"] = "off"
r = quota.select_engine(root, "验收", authors=["ja"])
print("swoff", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
os.environ.pop("FAC_LONG_COOLDOWN_FALLBACK", None)
r = quota.select_engine(root, "验收", authors=["ja"], no_single_fallback=True)
print("nosingle", r.get("engine"), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
PY17
)"; a=$?
has "$fb17" 'long ja True' && has "$fb17" 'short  False True' && has "$fb17" 'recover jb False' && has "$fb17" 'nofallback jb False' && has "$fb17" 'q95long ja True' && has "$fb17" 'q95short  False' && has "$fb17" 'swoff  False' && has "$fb17" 'nosingle  False'; b=$?
[ "$a$b" = 00 ]; ok "异族全长冷却退回同家审验并注明：长冷却(≥30m)/95% 长重置退回，短冷却（1 家也）返回空引擎等最早恢复、不退回，恢复立刻切回异族，开关可关 $a$b" $?

# 18. collect_authors 忽略只有 rc=75 / not-sent 的空壳试探（tally/cost/out-*），但不放过真作者
#     （负向核对：不认 75 试探，enga/engc/enge/engf 被算进作者组，红；太保守把非 75 的真作者漏掉，engb/engd/engg/engh/engi 少一个，红）
DR18="$T/dynau"; mkdir -p "$DR18/_tmp/factory/pj"
au18="$(python3 - "$H" "$DR18" <<'PY18'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; fd = os.path.join(root, "_tmp", "factory"); jd = os.path.join(fd, "pj"); os.makedirs(jd, exist_ok=True)
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
rows = [
    {"job": "pj", "engine": "enga", "role": "作者", "br": "factory-pj", "rc": 75},
    {"job": "pj", "engine": "engb", "role": "作者", "br": "factory-pj"},
    {"t": iso(time.time()), "job": "pj", "engine": "engc", "role": "作者", "br": "factory-pj", "rc": 75},
    {"t": iso(time.time()), "job": "pj", "engine": "engd", "role": "作者", "br": "factory-pj", "rc": 0},
]
open(os.path.join(fd, "tally.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(r) for r in rows) + "\n")
for eng, kind in (("enga", "notsent"), ("enge", "notsent"), ("engf", "rc75"), ("engg", "rc75out"), ("engh", "rc75old"), ("engi", "rc0"), ("engj", "rc0notsent")):
    d = os.path.join(jd, "out-" + eng); os.makedirs(d, exist_ok=True)
    if kind in ("notsent", "notsent2"):
        open(os.path.join(d, "not-sent"), "w").close()
    elif kind == "rc75":
        open(os.path.join(d, "rc"), "w").write("75\n")
        open(os.path.join(d, "stdout.txt"), "w").close()
    elif kind == "rc75out":
        open(os.path.join(d, "rc"), "w").write("75\n")
        open(os.path.join(d, "stdout.txt"), "w").write("有报告\n")
    elif kind == "rc75old":
        open(os.path.join(d, "rc"), "w").write("75\n")
        os.makedirs(os.path.join(d, "old", "1"), exist_ok=True)
        open(os.path.join(d, "old", "1", "stdout.txt"), "w").write("旧实跑\n")
    elif kind == "rc0":
        open(os.path.join(d, "rc"), "w").write("0\n")
        open(os.path.join(d, "stdout.txt"), "w").write("做完了\n")
    elif kind == "rc0notsent":
        open(os.path.join(d, "rc"), "w").write("0\n")
        open(os.path.join(d, "not-sent"), "w").close()
au = quota.collect_authors(root, thing="pj")
print("authors", " ".join(au))
print("excluded", all(x not in au for x in ("enga", "engc", "enge", "engf")))
print("real", all(x in au for x in ("engb", "engd", "engg", "engh", "engi", "engj")))
PY18
)"; a=$?
has "$au18" 'excluded True' && has "$au18" 'real True' && has "$au18" 'engb engd engg engh engi engj'; b=$?
[ "$a$b" = 00 ]; ok "collect_authors 忽略 rc=75/not-sent 空壳（tally/cost/out-* 都算），真作者照收 $a$b (${au18//$'\n'/; })" $?

# 18b. 真实形态：真 tally.jsonl 不带 rc、泵开工前就写 state.json 的 author_engines/author_engine，
#      out-<eng>/old/ 里带 round 等元数据 + rc=75；两引擎下 enga 只是零改动试探、engb 真写：
#      collect_authors 只返回 ["engb"]，验收能选到 enga（负向核对：只看 tally 没 rc 就当真作者、state 无条件加，
#      enga 会混进作者组，红）
DR18B="$T/dynau2b"; mkdir -p "$DR18B/_tmp/factory/pj2/out-enga/old/r0" "$DR18B/_tmp/factory/pj2/out-engb"
au18b="$(FAC_ENGINES='enga engb' python3 - "$H" "$DR18B" <<'PY18B'
import json, os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; fd = os.path.join(root, "_tmp", "factory"); jd = os.path.join(fd, "pj2")
rows = [
    {"t": "2026-12-18T00:00:00Z", "job": "pj2", "engine": "enga", "role": "作者", "br": "factory-pj2", "ver": "0.12.0"},
    {"t": "2026-12-18T00:00:01Z", "job": "pj2", "engine": "engb", "role": "作者", "br": "factory-pj2", "ver": "0.12.0"},
]
open(os.path.join(fd, "tally.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(r, ensure_ascii=False) for r in rows) + "\n")
open(os.path.join(jd, "out-enga", "rc"), "w").write("75\n")
open(os.path.join(jd, "out-enga", "worker-rc"), "w").write("75\n")
open(os.path.join(jd, "out-enga", "old", "r0", "round"), "w").write("r0-aaaa\n")
open(os.path.join(jd, "out-enga", "old", "r0", "placement.txt"), "w").write("场所：本机\n")
open(os.path.join(jd, "out-enga", "old", "r0", "envfail"), "w").write("没派出去\n")
open(os.path.join(jd, "out-enga", "old", "r0", "cooldown"), "w").write("75 额度用完\n")
open(os.path.join(jd, "out-enga", "old", "r0", "ratelimit.txt"), "w").write("1\n")
open(os.path.join(jd, "out-enga", "old", "r0", "quota-exhausted.txt"), "w").write("完\n")
open(os.path.join(jd, "out-enga", "old", "r0", "engine-fault.txt"), "w").write("上游故障 x\n")
open(os.path.join(jd, "out-engb", "rc"), "w").write("0\n")
open(os.path.join(jd, "out-engb", "stdout.txt"), "w").write("真写了\n")
st = {"author_engines": {"pj2": ["enga", "engb"]}, "author_engine": {"pj2": "enga"}}
au = quota.collect_authors(root, thing="pj2", st=st)
r = quota.select_engine(root, "验收", authors=au)
print("authors", " ".join(au))
print("only_engb", au == ["engb"])
print("accept", r.get("engine"))
PY18B
)"; a=$?
has "$au18b" 'only_engb True' && has "$au18b" 'authors engb' && has "$au18b" 'accept enga'; b=$?
[ "$a$b" = 00 ]; ok "collect_authors 真实形态：tally 无 rc + state 预写 author_engines + old/ 带 round 与 rc=75 的 enga 试探不算作者，只留真写的 engb，验收能选 enga $a$b" $?

# 19. 跨天冷却日期展示：恢复时刻跨过当天本地日期显示 MM-DD HH:MM 并保留原因，当天保持 HH:MM
#     （负向核对：跨天仍只打 HH:MM，cross 里没有月日，红；当天也打月日，same 不相等，红）
DH19="$T/dyncool"; mkdir -p "$DH19/cooldown" "$DH19/engine-faults"
cool19="$(FAC_HOME="$DH19" python3 - "$H" <<'PY19'
import datetime, json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import enginefault, quota
hf = os.environ["FAC_HOME"]
d = datetime.datetime.now().replace(hour=12, minute=0, second=0, microsecond=0)
now = d.timestamp(); same = (d + datetime.timedelta(hours=1)).timestamp(); cross = (d + datetime.timedelta(days=1, hours=1)).timestamp()
qs = time.strftime("%H:%M", time.localtime(same)); qc = time.strftime("%m-%d %H:%M", time.localtime(cross))
cd = os.path.join(hf, "cooldown", "engx")
open(cd, "w").write("%d 额度用完\n" % int(same))
print("qsame", quota._cooling_text("engx", now) == "到 %s 恢复（额度用完）" % qs)
open(cd, "w").write("%d 额度用完\n" % int(cross))
print("qcross", quota._cooling_text("engx", now) == "到 %s 恢复（额度用完）" % qc)
sp = os.path.join(hf, "engine-faults", "engx.json")
open(sp, "w").write(json.dumps({"until": same, "kind": "上游故障", "reason": "自检原因"}))
print("fsame", enginefault.fault_cooling_text("engx", now) == "到 %s 恢复（上游故障：自检原因）" % qs)
open(sp, "w").write(json.dumps({"until": cross, "kind": "上游故障", "reason": "自检原因"}))
print("fcross", enginefault.fault_cooling_text("engx", now) == "到 %s 恢复（上游故障：自检原因）" % qc)
PY19
)"; a=$?
has "$cool19" 'qsame True' && has "$cool19" 'qcross True' && has "$cool19" 'fsame True' && has "$cool19" 'fcross True'; b=$?
[ "$a$b" = 00 ]; ok "跨天冷却日期展示：跨过当天本地日期显示 MM-DD HH:MM 并保留原因，当天保持 HH:MM $a$b" $?

# 20. 动态健康评分总开关一致：FAC_DYN_PICK=off 时 report()/_engine_row()/detail() 与 health_score.py CLI 输出
#     都 throttled=False、effective_cap 原样等于 base_cap，和 effective_cap() 口径一致；开时照旧按高频限流收缩
#     （负向核对：_engine_row 不看总开关，off 时 CLI 仍报 effective_cap 3/throttled True，红；
#      quota.py 另写一份 HEALTH_DEMOTE_DIFF 常量而不取 health_score 的，比较不相等，红）
DR20="$T/dynoff"; DH20="$T/dynoffhf"; mkdir -p "$DR20/_tmp/factory" "$DH20"
off20="$(FAC_HOME="$DH20" FAC_CAP_H1=6 python3 - "$H" "$DR20" <<'PY20'
import contextlib, io, json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import health_score, quota
root = sys.argv[2]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "w", encoding="utf-8") as f:
    for i in range(2):
        f.write(json.dumps({"t": iso(now - 100 + i), "job": "off%d" % i, "engine": "h1", "role": "作者",
                            "rc": 1, "fail_kind": "quota", "br": "ob%d" % i}) + "\n")
def cli():
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = health_score.main(["--root", root, "--engine", "h1", "--now", str(now)])
    return rc, json.loads(buf.getvalue())["h1"]
rc_on, on = cli()
rep = health_score.report(root=root, engines=["h1"], now=now)["h1"]
det = health_score.detail("h1", root=root, now=now)
cap_on = health_score.effective_cap("h1", 6, root=root, now=now)
print("on", rc_on, on["base_cap"], on["effective_cap"], on["throttled"],
      rep["effective_cap"] == on["effective_cap"] and det["throttled"] == on["throttled"] and cap_on == on["effective_cap"])
os.environ["FAC_DYN_PICK"] = "off"
rc_off, off = cli()
rep2 = health_score.report(root=root, engines=["h1"], now=now)["h1"]
det2 = health_score.detail("h1", root=root, now=now)
cap_off = health_score.effective_cap("h1", 6, root=root, now=now)
print("off", rc_off, off["base_cap"], off["effective_cap"], off["throttled"],
      rep2["effective_cap"], rep2["throttled"], det2["effective_cap"], det2["throttled"], cap_off,
      quota.HEALTH_DEMOTE_DIFF == health_score.HEALTH_DEMOTE_DIFF)
PY20
)"; a=$?
has "$off20" 'on 0 6 3 True True' && has "$off20" 'off 0 6 6 False 6 False 6 False 6 True'; b=$?
[ "$a$b" = 00 ]; ok "动态健康评分总开关一致：FAC_DYN_PICK=off 时 CLI/report/detail 都 throttled=False、effective_cap=base_cap，和 effective_cap() 同口径；HEALTH_DEMOTE_DIFF 共享常量 $a$b" $?

# 21. 动态并发全路径统一：min(static_cap, health_score.effective_cap) 在 select_engine、unavailable_reasons、
#     fac next 点名预检和“只有那家能做”的 pinned_wait 都生效，不再只在自动选人处过滤
#     （负向核对：点名预检只看 placing.cap_full_engines 静态上限，h1 静态 cap=2 在跑 1 件会照派 h1，红；
#      pinned_wait 不传动态 capped，只有那家能做的预览照打 h1 退 0，红）
DR21="$T/dynpath"; DH21="$T/dynpathhf"; mkdir -p "$DR21/_tmp/factory/jnamed" "$DR21/_tmp/factory/jonly" "$DH21"
FAC_HOME="$DH21" FAC_ENGINES='h1 h2' FAC_CAP_H1=2 python3 - "$H" "$DR21" <<'PY21' > "$T/dynpath.out" 2>&1
import json, os, subprocess, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import placing, quota
root = sys.argv[2]; now = time.time(); fd = os.path.join(root, "_tmp", "factory")
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
with open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8") as f:
    for i in range(2):
        f.write(json.dumps({"t": iso(now - 100 + i), "job": "d%d" % i, "engine": "h1", "role": "作者",
                            "rc": 1, "fail_kind": "quota", "br": "db%d" % i}) + "\n")
for job, reason in (("jnamed", "用户点名"), ("jonly", "只有那家能做")):
    open(os.path.join(fd, job, "brief.md"), "w", encoding="utf-8").write(
        "角色：调研\n引擎：h1 %s\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n" % reason)
pid = os.getpid()
row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": pid, "proc_start": placing.process_start(pid),
       "ts": time.time(), "remote_pid": "", "job": "blk21", "engine": "h1", "role": "作者",
       "project": os.path.basename(root), "place": "本机", "place_type": "local", "conn": "", "group": ""}
with placing.lease_lock():
    placing.write_lease(row)
r = quota.select_engine(root, "调研")
ur = quota.unavailable_reasons(root, role="调研")
print("sel", r.get("engine"), "capped", any(x["engine"] == "h1" and x["kind"] == "capped" for x in ur["items"]))
env = dict(os.environ)
base = [sys.executable, os.path.join(sys.argv[1], "scripts", "quota.py"), "next", "--root", root, "--role", "调研"]
p = subprocess.run(base + ["--job", "jnamed"], capture_output=True, text=True, env=env)
print("named", p.returncode, (p.stdout.strip().split() or [""])[0])
p2 = subprocess.run(base + ["--job", "jonly"], capture_output=True, text=True, env=env)
print("pinned", p2.returncode, p2.stdout.strip() == "", "动态并发上限" in p2.stderr)
PY21
a=$?
has "$(cat "$T/dynpath.out")" 'sel h2 capped True' && has "$(cat "$T/dynpath.out")" 'named 0 h2' && has "$(cat "$T/dynpath.out")" 'pinned 2 True True'; b=$?
[ "$a$b" = 00 ] || { echo "--动态并发--"; tail -12 "$T/dynpath.out"; }
[ "$a$b" = 00 ]; ok "动态并发全路径：静态 cap=2、跑 1 件但限流后有效 cap 缩到 1 时，select_engine/unavailable_reasons/fac next 点名预检与 pinned_wait 都按 min(static_cap, effective_cap) 挡住 h1 $a$b" $?

# 22. collect_authors：真实带 placement.json 的 out-<eng>（rc=75 + not-sent）只是试探，不算作者；
#     仅 state.json 预写 author_engines/author_engine 而既无 out 实跑也无 tally/cost 非 75 实跑记录的引擎也不算作者；
#     有 cost 非 75 实跑记录的照收（负向核对：placement.json 不列元数据或 state 不再拿 out/cost 判，enga/engb 混进作者组，红）
DR22="$T/probe22"; mkdir -p "$DR22/_tmp/factory/pj22/out-enga" "$DR22/_tmp/factory/pj22/out-engc"
printf '75\n' > "$DR22/_tmp/factory/pj22/out-enga/rc"; : > "$DR22/_tmp/factory/pj22/out-enga/not-sent"
printf '{"selected":{"name":"本机","type":"local"}}\n' > "$DR22/_tmp/factory/pj22/out-enga/placement.json"
printf '0\n' > "$DR22/_tmp/factory/pj22/out-engc/rc"; printf '真做了\n' > "$DR22/_tmp/factory/pj22/out-engc/stdout.txt"
au22="$(python3 - "$H" "$DR22" <<'PY22'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; fd = os.path.join(root, "_tmp", "factory")
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
with open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8") as f:
    f.write(json.dumps({"t": iso(time.time()), "job": "pj22e", "engine": "enge", "role": "作者", "br": "factory-pj22", "rc": 0}) + "\n")
st = {"author_engines": {"pj22": ["enga", "engb", "enge"]}, "author_engine": {"pj22": "enga"}}
au = quota.collect_authors(root, thing="pj22", st=st)
probe = quota._probe_tree_verdict(os.path.join(fd, "pj22", "out-enga"))
print("authors", " ".join(au))
print("ok", sorted(au) == ["engc", "enge"] and probe == "probe")
PY22
)"; a=$?
has "$au22" 'ok True' && has "$au22" 'authors enge engc'; b=$?
[ "$a$b" = 00 ] || echo "--22 ${au22}--"
ok "collect_authors：带 placement.json 的 rc=75+not-sent 只是试探；仅 state 预写无 out 也不算作者，有实跑 out/cost 的照收 $a$b" $?

# 22b. 无 _tmp/factory 目录的纯内存状态夹具（选人自检用临时 root）：collect_authors 保留 state 预写的 author_engine；
#      有 _tmp/factory 目录时仍按 out/cost 过滤（负向核对：不看 has_fd 一律过滤，无目录夹具返回空，红）
DR22B="$T/nofd22b"; rm -rf "$DR22B"; mkdir -p "$DR22B"
au22b="$(python3 - "$H" "$DR22B" <<'PY22B'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]
st = {"author_engine": {"pj22b": "enga"}, "author_engines": {"pj22b": ["engb"]}}
au = quota.collect_authors(root, thing="pj22b", st=st)
os.makedirs(os.path.join(root, "_tmp", "factory"))
au2 = quota.collect_authors(root, thing="pj22b", st=st)
print("nofd", au == ["engb", "enga"], "enga" in au)
print("withfd", au2 == [])
PY22B
)"; a=$?
has "$au22b" 'nofd True True' && has "$au22b" 'withfd True'; b=$?
[ "$a$b" = 00 ] || echo "--22b ${au22b}--"
ok "collect_authors 无 _tmp/factory 目录时照旧保留 state 预写 author_engine/author_engines；有 _tmp/factory 目录时仍按 out/cost 过滤 $a$b" $?

# 23. 同一次限流同时写 cooldown/、near-limit/ 与 cost.jsonl(fail_kind=quota) 去重合并为 1 次独立事件：
#     throttle_count == 1、不触发 THROTTLE_MIN_COUNT=2 收缩（6 仍 6）、限流因子中性不扣分；2 次独立限流事件才收缩（6→3）
#     （负向核对：不按时间窗跨账本去重，单次算成 3 次、cap 从 6 缩到 3 且健康分掉，红）
DR23="$T/dedup23"; DH23="$T/dedup23hf"; mkdir -p "$DR23/_tmp/factory" "$DH23/cooldown" "$DH23/near-limit"
dd23="$(FAC_HOME="$DH23" FAC_CAP_H1=6 python3 - "$H" "$DR23" <<'PY23'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import health_score
root = sys.argv[2]; hf = os.environ["FAC_HOME"]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = os.path.join(root, "_tmp", "factory", "cost.jsonl")
open(cost, "w", encoding="utf-8").write(json.dumps({"t": iso(now - 5), "job": "q1", "engine": "h1", "role": "作者", "rc": 75, "fail_kind": "quota", "br": "qb1"}) + "\n")
open(os.path.join(hf, "near-limit", "h1"), "w", encoding="utf-8").write("%d 最近一次限流\n" % int(now - 4))
open(os.path.join(hf, "cooldown", "h1"), "w", encoding="utf-8").write("%d 额度用完\n" % int(now + 1800))
r1 = health_score.report(root=root, engines=["h1"], now=now)["h1"]
c1 = health_score.effective_cap("h1", 6, root=root, now=now)
print("one", r1["throttle_count"], r1["effective_cap"], r1["throttled"], r1["factors"]["throttle"]["neutral"], r1["score"], c1)
with open(cost, "a", encoding="utf-8") as f:
    f.write(json.dumps({"t": iso(now - 1000), "job": "q0", "engine": "h1", "role": "作者", "rc": 75, "fail_kind": "quota", "br": "qb0"}) + "\n")
r2 = health_score.report(root=root, engines=["h1"], now=now)["h1"]
c2 = health_score.effective_cap("h1", 6, root=root, now=now)
print("two", r2["throttle_count"], r2["effective_cap"], r2["throttled"], r2["factors"]["throttle"]["neutral"], c2)
PY23
)"; a=$?
has "$dd23" 'one 1 6 False True 100.0 6' && has "$dd23" 'two 2 3 True False 3'; b=$?
[ "$a$b" = 00 ] || echo "--23 ${dd23//$'\n'/; }--"
ok "同一次限流三账本去重合并为 1 次：throttle_count=1、不收缩（cap 6 仍 6）、限流因子中性且健康分不扣；2 次独立事件才收缩到 3 $a$b (${dd23//$'\n'/; })" $?

# 24. 动态并发上限全路径：高频限流后 effective_cap=1，且 dp1 已有 1 件在跑时，fac plan 判放不下，
#     点名 dp1 的泵也不起第二件（负向核对：placing 的 base_context/capfull 不软导入 health_score，
#     fac plan 和 pump 只按静态 FAC_CAP_DP1=6 判，capfull 不报满，两条都放行，红）
cat > "$EN/dp1" <<'EDP'
#!/usr/bin/env bash
echo 0 > "$3/rc"; printf '做完了\n' > "$3/stdout.txt"
EDP
cat > "$EN/dp2" <<'EDP'
#!/usr/bin/env bash
echo 0 > "$3/rc"; printf '做完了\n' > "$3/stdout.txt"
EDP
chmod +x "$EN/dp1" "$EN/dp2"
python3 - "$PWD/_tmp/factory/cost.jsonl" <<'PY24C'
import json, sys, time
now = time.time(); iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
with open(sys.argv[1], "a", encoding="utf-8") as f:
    for i in range(6):
        f.write(json.dumps({"t": iso(now - 100 + i), "job": "dp4th%d" % i, "engine": "dp1", "role": "作者",
                            "rc": 1, "fail_kind": "quota", "br": "dp4b%d" % i}) + "\n")
PY24C
sleep 120 & dpp24=$!
dp4lease="$(python3 - "$H" "$PWD" "$dpp24" <<'PY24L'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import placing
pid = int(sys.argv[3])
row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": pid, "proc_start": placing.process_start(pid), "ts": time.time(),
       "remote_pid": "", "job": "dp4run", "engine": "dp1", "role": "作者", "project": os.path.basename(sys.argv[2]),
       "place": "本机", "place_type": "local", "conn": "", "group": ""}
with placing.lease_lock():
    print(placing.write_lease(row))
PY24L
)"; a0=$?
printf '角色：作者\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 改\n' | qb dp4plan
FAC_ENGINES='dp1 dp2' FAC_CAP_DP1=6 bash "$F" plan dp4plan dp1 作者 > "$T/dp4plan.out" 2>&1; a=$?
printf '角色：作者\n引擎：dp1 用户点名\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：pick/dp4job/**\n预估：20 分 100 行\n\n# 改\n' | qb dp4job
outside bash "$F" add dp4job > "$T/dp4add.out" 2>&1; a1=$?
dpo="$(outside env FAC_ENGINES='dp1 dp2' FAC_CAP_DP1=6 bash "$F" pump --step --max 3 2>&1)"; a2=$?
has "$(cat "$T/dp4plan.out")" 'dp1 账号并发满了' && [ $a -ne 0 ] && [ ! -e _tmp/factory/dp4job/out-dp1 ] && has "$dpo" 'dp4job' && has "$dpo" '账号并发满了'; b=$?
kill "$dpp24" 2>/dev/null; wait "$dpp24" 2>/dev/null; rm -f "$dp4lease"; clnq; rm -rf _tmp/factory/dp4plan _tmp/factory/dp4job "$EN/dp1" "$EN/dp2"
[ "$a0$b" = 00 ] || echo "--24 a0=${a0} a=${a} a1=${a1} a2=${a2} b=${b} plan=$(cat "$T/dp4plan.out") pump=${dpo}--"
[ "$a0$b" = 00 ]; ok "动态上限拦截 fac plan 与点名泵：高频限流后 effective_cap=1 且已有 1 件在跑，fac plan 判放不下、点名 dp1 的泵不起第二件 $a0$b" $?

# 25. 异族长冷却回退与 fac accept 同家闸对齐：pump → fac accept 端到端长冷却退回同家新会话并记“同家验收”；
#     任一异族仅短冷却时照旧严格拒派、报“等它，不降级同家验收”
#     （负向核对：fac accept 仍按“有第二家就等它/不降级”一律 die，长冷却那条红；长冷却判定不看阈值，短冷却也放行，短冷却那条红）
for e25 in sf1 sf2; do cp "$EN/engb" "$EN/$e25"; chmod +x "$EN/$e25"; done
bash "$F" wt sfacc >/dev/null 2>&1; echo sf > _tmp/wt-sfacc/change; git -C _tmp/wt-sfacc add change; git -C _tmp/wt-sfacc commit -qm sfacc
mkdir -p _tmp/factory/sfacc-验收
cat > _tmp/factory/sfacc-验收/brief.md <<'E25'
角色：验收
作者工作树：_tmp/wt-sfacc
改动作者：sf1
资源：cpu=0.1 mem=0.1
需要：无界面
时限：2 分钟

# 验
## 照样要能用的
没有收紧
E25
outside bash "$F" add sfacc-验收 > "$T/sf25add" 2>&1; a0=$?
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+3600 )) 额度用完" > "$CF/cooldown/sf2"
pstep FAC_ENGINES='sf1 sf2' FAKE_VERDICT=VERIFIED
waitfor '[ -s _tmp/factory/sfacc-验收/accept.tsv ]' 30; a=$?
[ "$(cut -f10 _tmp/factory/sfacc-验收/accept.tsv 2>/dev/null)" = 同家验收 ] && [ "$(cut -f6 _tmp/factory/sfacc-验收/accept.tsv 2>/dev/null)" = VERIFIED ]; b=$?
rm -f "$CF/cooldown/sf2"; clnq
rm -rf _tmp/factory/sfacc-验收 _tmp/wt-sfacc _tmp/wt-acc-sfacc-验收
git worktree remove --force _tmp/wt-sfacc 2>/dev/null; git branch -qD factory/sfacc 2>/dev/null; git branch -qD "acc/sfacc-验收" 2>/dev/null
bash "$F" wt sfacc2 >/dev/null 2>&1; echo sf > _tmp/wt-sfacc2/change; git -C _tmp/wt-sfacc2 add change; git -C _tmp/wt-sfacc2 commit -qm sfacc2
mkdir -p _tmp/factory/sfacc2-验收
cat > _tmp/factory/sfacc2-验收/brief.md <<'E25B'
角色：验收
作者工作树：_tmp/wt-sfacc2
改动作者：sf1
资源：cpu=0.1 mem=0.1
需要：无界面
时限：2 分钟

# 验
## 照样要能用的
没有收紧
E25B
echo "$(( $(date +%s)+300 )) 额度用完" > "$CF/cooldown/sf2"
FAC_CROSS_FAMILY=strict FAC_ENGINES='sf1 sf2' bash "$F" accept sfacc2-验收 sf1 _tmp/wt-sfacc2 60 > "$T/sf25short" 2>&1; c=$?
has "$(cat "$T/sf25short")" '等它，不降级同家验收' && [ "$c" = 2 ] && [ ! -e _tmp/factory/sfacc2-验收/accept.tsv ]; d=$?
rm -f "$CF/cooldown/sf2"; rm -rf _tmp/factory/sfacc2-验收 _tmp/wt-sfacc2
git worktree remove --force _tmp/wt-sfacc2 2>/dev/null; git branch -qD factory/sfacc2 2>/dev/null
# 默认 prefer：异族仅短冷却（300s）也 0 秒同家新会话验收，记“同家验收”+ VERIFIED
bash "$F" wt sfacc3 >/dev/null 2>&1; echo sf > _tmp/wt-sfacc3/change; git -C _tmp/wt-sfacc3 add change; git -C _tmp/wt-sfacc3 commit -qm sfacc3
mkdir -p _tmp/factory/sfacc3-验收
cat > _tmp/factory/sfacc3-验收/brief.md <<'E25C'
角色：验收
作者工作树：_tmp/wt-sfacc3
改动作者：sf1
资源：cpu=0.1 mem=0.1
需要：无界面
时限：2 分钟

# 验
## 照样要能用的
没有收紧
E25C
outside bash "$F" add sfacc3-验收 > "$T/sf25add3" 2>&1; a3=$?
echo "$(( $(date +%s)+300 )) 额度用完" > "$CF/cooldown/sf2"
pstep FAC_ENGINES='sf1 sf2' FAKE_VERDICT=VERIFIED
waitfor '[ -s _tmp/factory/sfacc3-验收/accept.tsv ]' 30; e3=$?
[ "$(cut -f10 _tmp/factory/sfacc3-验收/accept.tsv 2>/dev/null)" = 同家验收 ] && [ "$(cut -f6 _tmp/factory/sfacc3-验收/accept.tsv 2>/dev/null)" = VERIFIED ]; f3=$?
rm -f "$CF/cooldown/sf2"; clnq
rm -rf _tmp/factory/sfacc3-验收 _tmp/wt-sfacc3 _tmp/wt-acc-sfacc3-验收
git worktree remove --force _tmp/wt-sfacc3 2>/dev/null; git branch -qD factory/sfacc3 2>/dev/null; git branch -qD "acc/sfacc3-验收" 2>/dev/null
rm -f "$EN/sf1" "$EN/sf2"
[ "$a0" = 0 ] && [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 2 ] && [ "$d" = 0 ] && [ "$a3" = 0 ] && [ "$e3" = 0 ] && [ "$f3" = 0 ]; r25=$?
[ "$r25" = 0 ] || echo "--25 a0=${a0} a=${a} b=${b} c=${c} d=${d} a3=${a3} e3=${e3} f3=${f3} short=$(cat "$T/sf25short") add=$(cat "$T/sf25add") add3=$(cat "$T/sf25add3")--"
ok "pump → fac accept 同家闸对齐：异族全长冷却时退回同家新会话并记同家验收；strict 下仅短冷却时照旧严格拒派，prefer 下短冷却直接同家验收 $a0$a$b$c$d$a3$e3$f3" $r25

# 26. has_alternative 同家族多账号独立额度切换：两家都写 # 同一家：famA，fam1 冷却时作者角色 alt 返回姐妹 fam2；
#     验收角色存在未长冷却异族时只选异族，单家族或异族全长冷却时才允许同家姐妹
#     （负向核对：has_alternative 只按家排除 engine 整家被挡，作者 alt 返回空，红）
for e26 in fam1 fam2; do printf '#!/usr/bin/env bash\n# 同一家：famA\necho 0 > "$3/rc"\n' > "$EN/$e26"; done
printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$EN/famb3"
chmod +x "$EN/fam1" "$EN/fam2" "$EN/famb3"
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+900 )) 额度用完" > "$CF/cooldown/fam1"
printf '角色：验收\n改动作者：fam1\n\n# 验\n' > "$T/sf26brief.md"
a26="$(FAC_ENGINES='fam1 fam2' python3 "$H/scripts/quota.py" alt --root "$PWD" --role 作者 --engine fam1 2>/dev/null)"; a=$?
j26="$(FAC_ENGINES='fam1 fam2 famb3' python3 "$H/scripts/quota.py" alt --root "$PWD" --role 验收 --engine fam1 --brief "$T/sf26brief.md" 2>/dev/null)"; b=$?
j26s="$(FAC_ENGINES='fam1 fam2' python3 "$H/scripts/quota.py" alt --root "$PWD" --role 验收 --engine fam1 --brief "$T/sf26brief.md" 2>/dev/null)"; c=$?
rm -f "$CF/cooldown/fam1" "$EN/fam1" "$EN/fam2" "$EN/famb3"
[ "$a26" = fam2 ] && [ "$a" = 0 ] && [ "$j26" = famb3 ] && [ "$b" = 0 ] && [ "$j26s" = fam2 ] && [ "$c" = 0 ]; r=$?
[ "$r" = 0 ] || echo "--26 a26=${a26} j26=${j26} j26s=${j26s} rc=${a}${b}${c}--"
ok "has_alternative 按引擎名排除：同一家双账号 fam1 冷却时作者 alt 返回 fam2；验收有异族时只选异族，单家族才同家姐妹（${a26}/${j26}/${j26s}）" $r

# 27. has_alternative 绝不把任何被 engine_block_line 挡住的引擎（含刚限流 near、试跑锁定 trial、冷却、95%、并发满）
#     当成能立即接活的替代者：候选还必须经 engine_block_line 核验，非空就返回空，避免两家长冷却时退回 75 打转
#     （负向核对：has_alternative 只信 select_engine 的兜底返回值，pi-beam/zcode 都冷却时仍返回 zcode，红；
#      只拦 cooling/fault_cooling/quota95/quota85/capped 漏 near/trial 时，刚限流候选仍返回 zcode，红；
#      87.55% 被当成硬拦（旧的 85% 口径）时 q85 变空，也红）
D27="$T/alt27"; mkdir -p "$D27/h/engines" "$D27/r/_tmp/factory" "$D27/h/cooldown" "$D27/h/quota" "$D27/h/leases"
for e27 in pi-beam zcode; do printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$D27/h/engines/$e27"; done
chmod +x "$D27/h/engines/"*
alt27="$(FAC_HOME="$D27/h" FAC_ENGINES='pi-beam zcode' python3 - "$H" "$D27" <<'PYA27'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import enginefault, placing, quota
D = sys.argv[2]; fac = os.environ["FAC_HOME"]; root = D + "/r"; now = time.time()
def put_cd(name, until, why="额度用完"):
    with open(os.path.join(fac, "cooldown", name), "w", encoding="utf-8") as f:
        f.write("%d %s\n" % (int(until), why))
def clean_cd():
    for n in ("pi-beam", "zcode"):
        try: os.unlink(os.path.join(fac, "cooldown", n))
        except OSError: pass

def put_near(name, t=None):
    os.makedirs(os.path.join(fac, "near-limit"), exist_ok=True)
    with open(os.path.join(fac, "near-limit", name), "w", encoding="utf-8") as f:
        f.write("%d 最近一次限流\n" % int(now if t is None else t))
def put_q(name, pct):
    with open(os.path.join(fac, "quota", name + ".json"), "w", encoding="utf-8") as f:
        json.dump({"plan": "p", "windows": [{"name": "5小时", "used_pct": pct,
                   "resets_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now + 3600))}]}, f)
def lease(job, eng):
    row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": os.getpid(), "proc_start": placing.process_start(os.getpid()),
           "ts": now, "remote_pid": "", "job": job, "engine": eng, "role": "作者", "project": "r",
           "place": "本机", "place_type": "local", "conn": "", "group": ""}
    with placing.lease_lock():
        return placing.write_lease(row)
# 1. 两家都额度冷却：不能把 zcode 当替代者
put_cd("pi-beam", now + 900); put_cd("zcode", now + 900)
print("bothcool", repr(quota.has_alternative(root, "作者", "pi-beam")))
# 2. 只剩另一家冷却：同样不接
os.unlink(os.path.join(fac, "cooldown", "pi-beam"))
print("altcool", repr(quota.has_alternative(root, "作者", "pi-beam")))
clean_cd()
# 2b. 刚限流（near）：不能把仍在 near 的 zcode 当替代者
put_near("zcode")
print("near", repr(quota.has_alternative(root, "作者", "pi-beam")))
os.unlink(os.path.join(fac, "near-limit", "zcode"))
# 2c. 试跑锁定（trial）：不能把正在试跑的 zcode 当替代者
os.makedirs(os.path.dirname(enginefault.state_path("zcode")), exist_ok=True)
with open(enginefault.state_path("zcode"), "w", encoding="utf-8") as f:
    json.dump({"family": "zcode", "failures": [], "strikes": 1, "until": 0, "kind": "上游故障",
               "reason": "502", "trial": {"job": "tj", "engine": "zcode", "root": root, "started": now}}, f)
print("trial", repr(quota.has_alternative(root, "作者", "pi-beam")))
try: os.unlink(enginefault.state_path("zcode"))
except OSError: pass
# 3. 工人故障冷却（上游故障两件起冷却）
enginefault.record_failure("zcode", "zcode", "j1", "上游故障", "502")
enginefault.record_failure("zcode", "zcode", "j2", "上游故障", "502")
print("faultcool", repr(quota.has_alternative(root, "作者", "pi-beam")))
try: os.remove(os.path.join(fac, "cooldown", "zcode"))
except OSError: pass
stp = enginefault.state_path("zcode")
try: os.unlink(stp)
except OSError: pass
# 4. 85% 只警示、不挡：普通活与优先活都还接（同档降权只在 select_engine 排序里生效）
put_q("zcode", 87.55)
print("q85", repr(quota.has_alternative(root, "作者", "pi-beam")))
print("q85pri", repr(quota.has_alternative(root, "作者", "pi-beam", priority=True)))
# 5. 95% 停派：优先也不接
put_q("zcode", 96.0)
print("q95", repr(quota.has_alternative(root, "作者", "pi-beam", priority=True)))
# 6. 并发满（FAC_CAP_ZCODE=1 且一条活跃租约）不接
os.unlink(os.path.join(fac, "quota", "zcode.json"))
os.environ["FAC_CAP_ZCODE"] = "1"
lf = lease("l1", "zcode")
print("capped", repr(quota.has_alternative(root, "作者", "pi-beam")))
try: os.unlink(lf)
except OSError: pass
PYA27
)"; a=$?
has "$alt27" "bothcool ''" && has "$alt27" "altcool ''" && has "$alt27" "near ''" && has "$alt27" "trial ''" && has "$alt27" "faultcool ''" && has "$alt27" "q85 'zcode'" && has "$alt27" "q85pri 'zcode'" && has "$alt27" "q95 ''" && has "$alt27" "capped ''"; b=$?
rm -rf "$D27"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--27 a=$a b=$b--"; echo "$alt27"; }
ok "has_alternative 只认能立即接活的替代者：刚限流 near/试跑锁定 trial/额度冷却/工人故障冷却/95%/并发满都返回空；87.55% 只警示不硬拦，普通活与优先活都照旧可接 $a$b" $r

# 28. _dyn_caps 与 placing 同源读静态账号并发上限（FAC_CAP_<工人> 或启动脚本头部“# 账号并发上限：N”）：
#     pi 静态上限 2 且有 2 条活跃租约（2/2）时直接标 capped，选人让给空闲姐妹 pi2；未满照旧不标
#     （负向核对：_dyn_caps 不算引擎静态上限，启动脚本写了上限也选满额 pi、不让 pi2，红）
D28="$T/cap28"; mkdir -p "$D28/h/engines" "$D28/r/_tmp/factory" "$D28/h/leases"
printf '#!/usr/bin/env bash\n# 同一家：pi\n# 账号并发上限：2\necho 0 > "$3/rc"\n' > "$D28/h/engines/pi"
printf '#!/usr/bin/env bash\n# 同一家：pi\necho 0 > "$3/rc"\n' > "$D28/h/engines/pi2"
chmod +x "$D28/h/engines/pi" "$D28/h/engines/pi2"
cap28="$(FAC_HOME="$D28/h" FAC_ENGINES='pi pi2' python3 - "$H" "$D28" <<'PYC28'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, quota
D = sys.argv[2]; fac = os.environ["FAC_HOME"]; root = D + "/r"; now = time.time()
def lease(job, eng):
    row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": os.getpid(), "proc_start": placing.process_start(os.getpid()),
           "ts": now, "remote_pid": "", "job": job, "engine": eng, "role": "作者", "project": "r",
           "place": "本机", "place_type": "local", "conn": "", "group": ""}
    with placing.lease_lock():
        return placing.write_lease(row)
l1 = lease("a1", "pi"); l2 = lease("a2", "pi")
cap, reasons = quota._dyn_caps(root, engines=["pi", "pi2"])
print("hdr", "pi" in cap, "pi2" in cap)
r = quota.select_engine(root, "作者")
print("pick", r.get("engine"), any("pi 先不选" in x and "上限" in x for x in r.get("stderr") or []))
os.unlink(l1)
cap, _ = quota._dyn_caps(root, engines=["pi", "pi2"])
print("one", "pi" in cap)
os.unlink(l2)
# 同一来源也认 FAC_CAP_<工人>（去掉脚本头部的行）
open(os.path.join(fac, "engines", "pi"), "w", encoding="utf-8").write("#!/usr/bin/env bash\n# 同一家：pi\necho 0 > \"$3/rc\"\n")
os.chmod(os.path.join(fac, "engines", "pi"), 0o755)
os.environ["FAC_CAP_PI"] = "2"
l3 = lease("a3", "pi"); l4 = lease("a4", "pi")
cap, _ = quota._dyn_caps(root, engines=["pi", "pi2"])
print("env", "pi" in cap, "pi2" in cap)
for f in (l3, l4):
    try: os.unlink(f)
    except OSError: pass
PYC28
)"; a=$?
has "$cap28" "hdr True False" && has "$cap28" "pick pi2 True" && has "$cap28" "one False" && has "$cap28" "env True False"; b=$?
rm -rf "$D28"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--28 a=$a b=$b--"; echo "$cap28"; }
ok "静态账号并发上限同步进选人：启动脚本“账号并发上限”与 FAC_CAP_<工人> 2/2 都标 capped 让出空闲姐妹 pi2，未满不挡 $a$b" $r

# 29. 静态账号并发上限唯一真源贯穿放置：启动脚本头部“# 账号并发上限：2”（无 FAC_CAP_*、不在 WORKER_CAPS、无空闲姐妹）
#     跑满 2 条活跃非构建租约后，placing.place() / placing.py plan / fac plan 都拒放第 3 件，原因写“账号并发满了（2 件）”；
#     构建租约不算账号并发，撤掉两条工人租约只留构建租约时照放
#     （负向核对：placing.static_cap_limit 不读启动脚本头部，只照 WORKER_CAPS/FAC_CAP，第 3 件照放，红）
D29="$T/cap29"; DH29="$D29/h"; DR29="$D29/r"
mkdir -p "$DH29/engines" "$DR29/_tmp/factory/p29" "$DR29/.factory"
printf '#!/usr/bin/env bash\n# 账号并发上限：2\necho 0 > "$3/rc"\n' > "$DH29/engines/hdr2"
chmod +x "$DH29/engines/hdr2"
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' > "$DR29/_tmp/factory/p29/brief.md"
printf 'FAC_UI=no\n' > "$DR29/.factory/config"
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' | qb p29cap
cap29="$(FAC_HOME="$DH29" FAC_ENGINES='hdr2' python3 - "$H" "$DR29" "$PWD" <<'PYC29'
import os, subprocess, sys, time
H, root, facroot = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, H + "/scripts")
import placing
brief = os.path.join(root, "_tmp", "factory", "p29", "brief.md")
pid = os.getpid(); ps = placing.process_start(pid)
def lease(job, kind="worker"):
    row = {"kind": kind, "cpu": 0.1, "mem": 0.1, "pid": pid, "proc_start": ps, "ts": time.time(),
           "remote_pid": "", "job": job, "engine": "hdr2", "role": "作者", "project": os.path.basename(root),
           "place": "本机", "place_type": "local", "conn": "", "group": ""}
    with placing.lease_lock():
        return placing.write_lease(row)
l1 = lease("p29a"); l2 = lease("p29b")
print("static", placing.static_cap_limit("hdr2"), placing.cap_limit("hdr2"))
print("bc", placing.base_context(root, "hdr2", True)["caps"].get("hdr2"))
print("capfull", "hdr2" in placing.cap_full_engines())
r = placing.place(root, "p29", "hdr2", "调研", brief, register=False)
reasons = [x for ev in r.get("evaluations") or [] for x in ev.get("reasons") or []]
print("place", r.get("selected") is None, any("账号并发满了（2 件）" in x for x in reasons))
cli = subprocess.run([sys.executable, os.path.join(H, "scripts", "placing.py"), "plan", "--root", root,
                      "--job", "p29", "--engine", "hdr2", "--role", "调研", "--brief", brief],
                     capture_output=True, text=True, env=dict(os.environ))
cout = cli.stdout + cli.stderr
print("cli", cli.returncode, "账号并发满了（2 件）" in cout, "决定：local" not in cout)
fac = subprocess.run(["bash", os.path.join(H, "fac"), "plan", "p29cap", "hdr2", "调研"],
                     cwd=facroot, capture_output=True, text=True, env=dict(os.environ))
fout = fac.stdout + fac.stderr
print("facplan", fac.returncode, "账号并发满了（2 件）" in fout, "决定：local" not in fout)
os.unlink(l1); os.unlink(l2)
lb = lease("p29build", "build")
r2 = placing.place(root, "p29", "hdr2", "调研", brief, register=False)
print("buildfree", bool(r2.get("selected")))
os.unlink(lb)
PYC29
)"; a=$?
has "$cap29" "static 2 2" && has "$cap29" "bc 2" && has "$cap29" "capfull True" && has "$cap29" "place True True" && has "$cap29" "cli 1 True True" && has "$cap29" "facplan 1 True True" && has "$cap29" "buildfree True"; b=$?
rm -rf "$D29" _tmp/factory/p29cap
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--29 a=$a b=$b--"; echo "$cap29"; }
ok "启动脚本头部“账号并发上限”唯一真源贯穿放置：2/2 后 placing.place()/placing.py plan/fac plan 都拒放第 3 件并报“账号并发满了（2 件）”，构建租约不算 $a$b" $r

# 30. 放宽兜底不拿冷却引擎压过并发暂满的在役引擎：1 个 capped 付费引擎（devin 并发满）+ 1 个 cooling 免费引擎（pi-beam 冷却中）时，
#     quota.py next 必须返回非冷却的 devin（供放置层清晰报并发满），绝不挑冷却中的 pi-beam；全部都在冷却时照旧兜底（免费优先）
#     （负向核对：放宽候选不剔 cooling，免费优先选到冷却的 pi-beam，红）
D30="$T/nocool30"; DH30="$D30/h"; DR30="$D30/r"
mkdir -p "$DH30/engines" "$DR30/_tmp/factory" "$DH30/cooldown"
printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$DH30/engines/devin"
printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$DH30/engines/pi-beam"
chmod +x "$DH30/engines/devin" "$DH30/engines/pi-beam"
printf '%d 日额度用完\n' "$(( $(date +%s) + 21600 ))" > "$DH30/cooldown/pi-beam"
nocool30="$(FAC_HOME="$DH30" FAC_ENGINES='devin pi-beam' python3 - "$H" "$DR30" <<'PYC30'
import os, subprocess, sys, time
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, H + "/scripts")
import placing, quota
env = dict(os.environ); env["FAC_CAP_DEVIN"] = "1"
os.environ["FAC_CAP_DEVIN"] = "1"
row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": os.getpid(), "proc_start": placing.process_start(os.getpid()),
       "ts": time.time(), "remote_pid": "", "job": "blk30", "engine": "devin", "role": "作者", "project": "r",
       "place": "本机", "place_type": "local", "conn": "", "group": ""}
with placing.lease_lock():
    lf = placing.write_lease(row)
r = quota.select_engine(root, "作者")
print("sel", r.get("engine"))
p = subprocess.run([sys.executable, os.path.join(H, "scripts", "quota.py"), "next", "--root", root, "--role", "作者"],
                   capture_output=True, text=True, env=env)
print("next", p.returncode, (p.stdout.strip().split() or [""])[0])
os.unlink(lf)
# 全部都在冷却：照旧放宽兜底，免费优先照旧（不是空选）
os.environ.pop("FAC_CAP_DEVIN", None)
with open(os.path.join(os.environ["FAC_HOME"], "cooldown", "devin"), "w", encoding="utf-8") as f:
    f.write("%d 日额度用完\n" % int(time.time() + 21600))
r2 = quota.select_engine(root, "作者")
print("allcool", r2.get("engine"))
PYC30
)"; a=$?
has "$nocool30" "sel devin" && has "$nocool30" "next 0 devin" && has "$nocool30" "allcool pi-beam"; b=$?
rm -rf "$D30"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--30 a=$a b=$b--"; echo "$nocool30"; }
ok "放宽兜底不拿冷却压过在役：devin 并发满 + pi-beam 冷却中时 quota.py next 返回非冷却的 devin，不挑冷却的 pi-beam；全冷却照旧兜底 $a$b" $r

# 31. 同家族均衡无额度保缓存：点名账号健康且双方查不到额度时，不按近期派工次数切走（哪怕 10 次 vs 0 次）；
#     点名账号冷却 / 刚限流 near / 并发满 capped 时立刻改派健康同家兄弟
#     （负向核对：恢复旧计数比较，第一条按 10 次 vs 0 次切去 c2，红；named_bad 三态不换，红）
D31="$T/fam31"; DH31="$D31/h"; DR31="$D31/r"
mkdir -p "$DH31/engines" "$DR31/_tmp/factory"
printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$DH31/engines/c1"
{ printf '#!/usr/bin/env bash\n# 同一家：c1\n'; tail -n +2 "$DH31/engines/c1"; } > "$DH31/engines/c2"
chmod +x "$DH31/engines/c1" "$DH31/engines/c2"
python3 - "$DR31" <<'PYB31T'
import json, os, sys
p = os.path.join(sys.argv[1], "_tmp", "factory", "tally.jsonl")
with open(p, "w", encoding="utf-8") as f:
    for i in range(10):
        f.write(json.dumps({"t": "x", "job": "j%d" % i, "engine": "c1", "role": "调研", "br": "b%d" % i}) + "\n")
PYB31T
balfam31="$(FAC_HOME="$DH31" FAC_ENGINES='c1 c2' python3 - "$H" "$DR31" "$DH31" <<'PYB31'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, quota
root, home = sys.argv[2], sys.argv[3]
def bal():
    return quota.balance_family_engine(root, "调研", "c1", reason="用户点名")
r = bal()
print("keep", r.get("engine"), "NOSW" if not r.get("note") else "SW")
os.makedirs(os.path.join(home, "cooldown"), exist_ok=True)
open(os.path.join(home, "cooldown", "c1"), "w", encoding="utf-8").write("%d 冷却\n" % int(time.time() + 900))
r = bal()
print("cool", r.get("engine"), r.get("why"))
os.remove(os.path.join(home, "cooldown", "c1"))
os.makedirs(os.path.join(home, "near-limit"), exist_ok=True)
open(os.path.join(home, "near-limit", "c1"), "w", encoding="utf-8").write("%d 最近限流\n" % int(time.time()))
r = bal()
print("near", r.get("engine"), r.get("why"))
os.remove(os.path.join(home, "near-limit", "c1"))
os.environ["FAC_CAP_C1"] = "1"
row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": os.getpid(), "proc_start": placing.process_start(os.getpid()),
       "ts": time.time(), "remote_pid": "", "job": "blk31", "engine": "c1", "role": "作者", "project": "r",
       "place": "本机", "place_type": "local", "conn": "", "group": ""}
with placing.lease_lock():
    lf = placing.write_lease(row)
r = bal()
print("cap", r.get("engine"), r.get("why"))
os.unlink(lf)
os.environ.pop("FAC_CAP_C1", None)
PYB31
)"; a=$?
has "$balfam31" 'keep c1 NOSW' && has "$balfam31" 'cool c2 同家族均衡：' && has "$balfam31" 'near c2 同家族均衡：' && has "$balfam31" 'cap c2 同家族均衡：'; b=$?
rm -rf "$D31"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--31 a=$a b=$b--"; echo "$balfam31"; }
ok "同家族无额度保缓存：点名健康且双方查不到额度时即使近期 10 次 vs 0 次也不切走；冷却/刚限流/并发满立刻改派健康同家兄弟 $a$b" $r

# 32. 全冷却放宽兜底选最早恢复：免费冷却 5 小时 vs 订阅冷却 20 分钟选订阅 20 分钟；5 小时 vs 2 天选 5 小时；
#     差 ≤60 秒并列仍按原档位优先免费（超过 60 秒则选更早恢复的）；存在在役 capped 候选时仍压过任何冷却引擎
#     （负向核对：放宽兜底不按恢复时间筛选，第一条会按免费优先选 5 小时的 fz5，红；去掉 60 秒并列宽容，第三条红）
D32="$T/cool32"; DH32="$D32/h"; DR32="$D32/r"
mkdir -p "$DH32/engines" "$DH32/cooldown" "$DR32/_tmp/factory"
for e in fz5 sz20 fz5b sz2d fzlate szearly fcool; do printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$DH32/engines/$e"; done
for e in sz20 sz2d szearly cpay; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$DH32/engines/$e"; done
chmod +x "$DH32/engines/"*
for spec in 'fz5 18000' 'sz20 1200' 'fz5b 18000' 'sz2d 172800' 'fzlate 1830' 'szearly 1800' 'fcool 18000'; do set -- $spec; printf '%d 测额度\n' "$(( $(date +%s) + $2 ))" > "$DH32/cooldown/$1"; done
cool32="$(FAC_HOME="$DH32" python3 - "$H" "$DR32" "$DH32" <<'PYC32'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, quota
root, home = sys.argv[2], sys.argv[3]
def pick(names):
    os.environ["FAC_ENGINES"] = names
    return quota.select_engine(root, "作者").get("engine")
print("min20", pick("fz5 sz20"))
print("min5h", pick("fz5b sz2d"))
print("tie60", pick("fzlate szearly"))
now = int(time.time())
open(os.path.join(home, "cooldown", "fzlate"), "w", encoding="utf-8").write("%d 测额度\n" % (now + 1890))
print("over60", pick("fzlate szearly"))
os.environ["FAC_CAP_CPAY"] = "1"
row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": os.getpid(), "proc_start": placing.process_start(os.getpid()),
       "ts": time.time(), "remote_pid": "", "job": "blk32", "engine": "cpay", "role": "作者", "project": "r",
       "place": "本机", "place_type": "local", "conn": "", "group": ""}
with placing.lease_lock():
    lf = placing.write_lease(row)
print("livemax", pick("cpay fcool"))
os.unlink(lf)
os.environ.pop("FAC_CAP_CPAY", None)
PYC32
)"; a=$?
has "$cool32" 'min20 sz20' && has "$cool32" 'min5h fz5b' && has "$cool32" 'tie60 fzlate' && has "$cool32" 'over60 szearly' && has "$cool32" 'livemax cpay'; b=$?
rm -rf "$D32"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--32 a=$a b=$b--"; echo "$cool32"; }
ok "全冷却最早恢复：5h 免费 vs 20m 订阅选订阅，5h vs 2天选 5h，差≤60秒并列仍按原档位优先免费、>60秒选更早恢复；在役 capped 候选仍压过任何冷却引擎 $a$b" $r

# 33. FAC_ENGINES=none 全关零回退：临时 FAC_HOME 的 engines/ 里有可执行脚本、config 写 FAC_ENGINES=none 时，
#     quota.list_engines() / board.enabled_engines() / patrol._engines() / start.engine_candidates() 都精确返回 []，
#     绝不回退去扫 engines/，也不把 none 当引擎名；混排（onlyone none）只滤掉哨兵词。
#     （负向核对：_split_engine_names 不过滤 none，第一条 quota 变 ['none']；list_engines 的 none 分支回退扫目录，变 ['onlyone']）
D33="$T/non33"; DH33="$D33/h"; mkdir -p "$DH33/engines" "$D33/root/_tmp"
printf '#!/usr/bin/env bash\nexit 3\n' > "$DH33/engines/onlyone"; chmod +x "$DH33/engines/onlyone"
printf 'FAC_ENGINES=none\n' > "$DH33/config"
none33="$(env -u FAC_ENGINES FAC_HOME="$DH33" python3 - "$H" "$DH33" <<'PYN33'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
home = sys.argv[2]
import quota, board, patrol, start
print("quota=%r" % quota.list_engines())
print("board=%r" % board.enabled_engines())
print("patrol=%r" % patrol._engines(home))
print("start=%r" % start.engine_candidates())
PYN33
)"; a=$?
has "$none33" 'quota=[]' && has "$none33" 'board=[]' && has "$none33" 'patrol=[]' && has "$none33" 'start=[]' && ! grep -q 'none' <<<"$none33"; b=$?
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--33 a=$a b=$b--"; echo "$none33"; }
ok "FAC_ENGINES=none 全关零回退：engines/ 里有可执行脚本也精确返回 []，不把 none 当引擎名 $a$b" $r
printf 'FAC_ENGINES=onlyone none\n' > "$DH33/config"
mix33="$(env -u FAC_ENGINES FAC_HOME="$DH33" python3 - "$H" "$DH33" <<'PYN33'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
home = sys.argv[2]
import quota, board, patrol, start
print("quota=%r" % quota.list_engines())
print("board=%r" % board.enabled_engines())
print("patrol=%r" % patrol._engines(home))
print("start=%r" % start.engine_candidates())
PYN33
)"; a=$?
has "$mix33" "quota=['onlyone']" && has "$mix33" "board=['onlyone']" && has "$mix33" "patrol=['onlyone']" && has "$mix33" "start=['onlyone']" && ! grep -q 'none' <<<"$mix33"; b=$?
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--33mix a=$a b=$b--"; echo "$mix33"; }
ok "FAC_ENGINES 混排（onlyone none）只滤掉 none 哨兵词，四家读数都只留真引擎 $a$b" $r

# 34. 跨连接持久暂停：dispatch.set_paused(True, "维护") 写 manual <epoch> <原因>，写它的进程退出后另一个进程
#     pause_reason() 仍返回“维护”、巡检也认；set_paused(False) 清除且幂等；有活跃数字 <pid> 排水锁时
#     增删都拒（RuntimeError("CONFLICT:drain_active")）且不覆盖现场。
#     （负向核对：pause_reason 不认 manual 首词，第二条就返回空；set_paused 不查排水锁，conflict 两条 falsed）
env -u FAC_ENGINES FAC_HOME="$DH33" python3 - "$H" <<'PYN34'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import dispatch
dispatch.set_paused(True, "维护")
PYN34
a=$?
grep -qx 'manual [0-9][0-9]* 维护' "$DH33/dispatch/pause"; b=$?
pause34="$(env -u FAC_ENGINES FAC_HOME="$DH33" python3 - "$H" <<'PYN34'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import dispatch, patrol, placing
raw = open(dispatch.pause_path(), encoding="utf-8").read().split()
print("reason=%s" % dispatch.pause_reason())
print("patrol=%s" % patrol._dispatch_state(os.environ["FAC_HOME"], 0)["paused"])
print("cleared=%r" % dispatch.set_paused(False))
print("gone=%d" % (0 if os.path.exists(dispatch.pause_path()) else 1))
print("idem=%r" % dispatch.set_paused(False))
open(dispatch.pause_path(), "w", encoding="utf-8").write("%d %s 排水\n" % (os.getpid(), placing.process_start(os.getpid())))
for flag in (False, True):
    try:
        dispatch.set_paused(flag)
        print("conflict_%s=falsed" % ("on" if flag else "off"))
    except RuntimeError as e:
        print("conflict_%s=%s" % ("on" if flag else "off", e))
print("kept=%d" % (1 if "排水" in open(dispatch.pause_path(), encoding="utf-8").read() else 0))
print("drain=%s" % dispatch.pause_reason())
PYN34
)"; c=$?
has "$pause34" 'reason=维护' && has "$pause34" 'patrol=维护' && has "$pause34" 'cleared=' && has "$pause34" 'gone=1' && has "$pause34" 'idem=' \
  && has "$pause34" 'conflict_off=CONFLICT:drain_active' && has "$pause34" 'conflict_on=CONFLICT:drain_active' && has "$pause34" 'kept=1' && has "$pause34" 'drain=排水'; d=$?
[ "$a$b$c$d" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--34 a=$a b=$b c=$c d=$d--"; cat "$DH33/dispatch/pause" 2>/dev/null; echo "$pause34"; }
ok "跨连接持久暂停：manual 标记写它的进程退出后仍生效、巡检同口径、可清除且幂等；活跃排水锁时增删都拒 CONFLICT:drain_active 不覆盖现场 $a$b$c$d" $r

# 35. 本机 CLI 策略护栏前置短路：YCP_BLOCKED_HARNESSES / FAC_BLOCKED_CLIS 里的 CLI，quota._query_engine_result
#     和 start.engine_probe 都零执行（启动脚本一行都不跑，更不读 ~/.<cli>）；# 用的命令： 命中同一家也算；
#     名单外的照常查额度、照常试活。
#     （负向核对：去掉 _query_engine_result 的前置短路，blocked 那条会真跑脚本写 ran，before=0 红）
MARK33="$D33/ran"
for e in fakeblk freeeng; do
  cat > "$DH33/engines/$e" <<'E33'
#!/usr/bin/env bash
# 用的命令：__CLI__
if [ "$1" = --quota ]; then
  echo ran >> "$MARK33"
  printf '%s\n' '{"plan":"free","windows":[]}'
  exit 0
fi
echo ran >> "$MARK33"
echo "好的"
E33
  sed -i.bak "s/__CLI__/$e/" "$DH33/engines/$e" && rm -f "$DH33/engines/$e.bak"
  chmod +x "$DH33/engines/$e"
done
printf '#!/usr/bin/env bash\n# 用的命令：fakeblk\nexit 0\n' > "$DH33/engines/aliasblk"; chmod +x "$DH33/engines/aliasblk"
guard35="$(env -u FAC_ENGINES -u YCP_BLOCKED_HARNESSES -u FAC_BLOCKED_CLIS FAC_HOME="$DH33" MARK33="$MARK33" python3 - "$H" "$D33/root" <<'PYN35'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import quota, start
root = sys.argv[2]
mark = os.environ["MARK33"]
def ran():
    try:
        return sum(1 for _ in open(mark, encoding="utf-8"))
    except OSError:
        return 0
os.environ["YCP_BLOCKED_HARNESSES"] = "fakeblk"
print("ycp=%s" % quota._query_engine_result("fakeblk")[0])
print("alias=%d" % (1 if quota.blocked_local_cli("aliasblk") else 0))
print("probe=%s" % ("blocked" if "策略挡住" in start.engine_probe(root, "fakeblk")[1] else "ran"))
os.environ.pop("YCP_BLOCKED_HARNESSES")
os.environ["FAC_BLOCKED_CLIS"] = "FAKEBLK"
print("fac=%s" % quota._query_engine_result("fakeblk")[0])
print("before=%d" % ran())
print("free=%s" % quota._query_engine_result("freeeng")[0])
start.engine_probe(root, "freeeng")
print("after=%d" % ran())
PYN35
)"; a=$?
has "$guard35" 'ycp=blocked' && has "$guard35" 'alias=1' && has "$guard35" 'probe=blocked' && has "$guard35" 'fac=blocked' \
  && has "$guard35" 'before=0' && has "$guard35" 'free=ok' && has "$guard35" 'after=2'; b=$?
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--35 a=$a b=$b--"; echo "$guard35"; }
ok "本机 CLI 策略护栏前置短路：两个名单变量、大小写、# 用的命令 命中都零执行（before=0），名单外照常查额度并试活（after=2） $a$b" $r

# 36. places.resolve_blocked_local_harness 关键字传参（#150 W1-B F1）：真实签名 (harness="", command="", engine="")，
#     quota._query_engine_result / start.engine_probe 都必须传 engine=<引擎名> 关键字，不能按位置绑到 harness；
#     传对时两家都走策略挡住短路且启动脚本零执行。
#     （负向核对：任一处改回 fn(engine or "") 位置传参，假桩收到的 harness='kweng'、engine=''，q/p 都变成 ran）
D36="$T/kw36"; DH36="$D36/h"; DR36="$D36/root"; MARK36="$D36/ran"
mkdir -p "$DH36/engines" "$DR36/_tmp/factory"
cat > "$DH36/engines/kweng" <<'E36'
#!/usr/bin/env bash
# 用的命令：kwcli
if [ "$1" = "--quota" ]; then
  echo ran >> "$KW_MARK"
  printf '%s\n' '{"plan":"free","windows":[]}'
  exit 0
fi
echo ran >> "$KW_MARK"
echo "好的"
E36
chmod +x "$DH36/engines/kweng"
kw36="$(env -u FAC_ENGINES -u YCP_BLOCKED_HARNESSES -u FAC_BLOCKED_CLIS FAC_HOME="$DH36" KW_MARK="$MARK36" FAC_START_PROBE_TMO=5 python3 - "$H" "$DR36" <<'PYN36'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import places, quota, start
root = sys.argv[2]
mark = os.environ["KW_MARK"]
calls = []
def resolve_blocked_local_harness(harness="", command="", engine=""):
    calls.append((harness, command, engine))
    return "kwcli" if engine == "kweng" else ""
places.resolve_blocked_local_harness = resolve_blocked_local_harness
def ran():
    try:
        return sum(1 for _ in open(mark, encoding="utf-8"))
    except OSError:
        return 0
print("q=%s" % quota._query_engine_result("kweng")[0])
print("p=%s" % ("blocked" if "策略挡住" in start.engine_probe(root, "kweng")[1] else "ran"))
print("ran=%d" % ran())
print("calls=%d" % len(calls))
print("kw_ok=%d" % (1 if len(calls) >= 2 and all(h == "" and c == "" and e == "kweng" for h, c, e in calls) else 0))
print("seen=%r" % (calls,))
PYN36
)"; a=$?
has "$kw36" 'q=blocked' && has "$kw36" 'p=blocked' && has "$kw36" 'ran=0' && has "$kw36" 'kw_ok=1'; b=$?
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--36 a=$a b=$b--"; echo "$kw36"; }
ok "places.resolve_blocked_local_harness 关键字传参：quota 与 start 都只传 engine=<引擎名>、harness 为空，两处都被挡住且脚本零执行 $a$b" $r

# 37. 额度 100%（未过期）统一按既有 "quota95" 硬拦：普通/优先/“只有那家能做”的 pinned_wait/long-cooled 都拦，
#     fac agents 展示也标成冷却中（绝不标“可用”），过期窗口照归零；全冷却放宽兜底不把 100% 用尽的当成有额度放出来
#     （负向核对：新造下游不认识的类别名 quota_exhausted，kind 不是 quota95、long-cooled 退 1，红；
#      report 不标额度用完/不记冷却，agents 仍写“可用”，红；放宽兜底不剔 100%，alone 选到 qx，红）
D37="$T/q100"; DH37="$D37/h"; DR37="$D37/r"
mkdir -p "$DH37/engines" "$DH37/quota" "$DR37/_tmp/factory"
printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$DH37/engines/qx"
chmod +x "$DH37/engines/qx"
python3 - "$DH37" <<'PY37Q'
import json, os, sys, time
hf = sys.argv[1]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
d = {"plan": "p", "checked_at": now,
     "windows": [{"name": "5小时", "used_pct": 100.0, "resets_at": iso(now + 7200)}]}
with open(os.path.join(hf, "quota", "qx.json"), "w", encoding="utf-8") as f:
    f.write(json.dumps(d))
PY37Q
q100="$(FAC_HOME="$DH37" FAC_ENGINES='qx' python3 - "$H" "$DR37" <<'PY37L'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; now = time.time()
q = quota.read_quota("qx", now)
l0, u0, k0 = quota.quota_block_line("qx", q, priority=False, now=now)
l1, u1, k1 = quota.quota_block_line("qx", q, priority=True, now=now)
pl, pu = quota.pinned_wait(root, "审查", "qx", "只有那家能做", now=now)
rl = quota.report_line("qx", now)
print("plain", k0, u0 > now, "已用 100%" in l0, "额度用完" in l0)
print("prio", k1, u1 == u0, l1 == l0)
print("pinned", bool(pl), pu == u0, "额度用完" in pl)
print("report", "已用 100.0%" in rl, "额度用完" in rl)
qexp = {"plan": "p", "windows": [{"name": "5小时", "used_pct": 100.0, "resets_at": "2020-01-01T00:00:00Z"}]}
le, ue, ke = quota.quota_block_line("qx", qexp, priority=False, now=now)
print("expired", le == "", ke == "" and ue == 0)
PY37L
)"; a=$?
FAC_HOME="$DH37" FAC_ENGINES='qx' python3 "$H/scripts/quota.py" long-cooled --engine qx --root "$DR37"; b=$?
rm -rf "$DH37/cooldown"
ag37="$(FAC_HOME="$DH37" FAC_ENGINES='qx' bash "$F" agents 2>&1)"; c=$?
row37="$(printf '%s\n' "$ag37" | grep '^qx：')"
has "$row37" '冷却中' && has "$row37" '已用 100.0%' && has "$row37" '额度用完' && ! has "$row37" '可用'; d=$?
mkdir -p "$DH37/cooldown"; printf '%d 冷却\n' "$(( $(date +%s) + 600 ))" > "$DH37/cooldown/qy"
fb37="$(FAC_HOME="$DH37" FAC_ENGINES='qx qy' python3 - "$H" "$DR37" <<'PY37F'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]
print("relax", quota.select_engine(root, "作者").get("engine"))
os.environ["FAC_ENGINES"] = "qx"
print("alone", repr(quota.select_engine(root, "作者").get("engine")))
PY37F
)"; e=$?
has "$q100" 'plain quota95 True True True' && has "$q100" 'prio quota95 True True' && has "$q100" 'pinned True True True' \
  && has "$q100" 'report True True' && has "$q100" 'expired True True' && has "$fb37" 'relax qy' && has "$fb37" "alone ''"; f=$?
rm -rf "$D37"
[ "$a$b$c$d$e$f" = 000000 ]; r=$?; [ $r = 0 ] || { echo "--37 a=$a b=$b c=$c d=$d e=$e f=$f--"; echo "$q100"; echo "$fb37"; echo "row=$row37"; }
ok "额度 100% 统一按 quota95 硬拦：普通/优先/点名 pinned_wait/long-cooled 都拦并带重置时刻，fac agents 标冷却中不写可用，过期窗口归零，全冷却放宽不放出 100% 用尽的 $a$b$c$d$e$f" $r

# 38. collect_authors 真实形态：out-<eng>/rc=1 且顶层带 engine-fault.txt / quota-exhausted.txt / envfail（零输出零改动）
#     不收作作者，验收能派它；fail_kind=worker 的失败与真留了输出的 rc=1 照旧收作作者；fail_kind=quota 不收
#     （负向核对：把所有 rc!=0 当试探，worker/wcost 掉出作者组，红；故障标记不认，faulty 混进作者组、验收选不到它，红）
D38="$T/au100"; DH38="$D38/h"; DR38="$D38/r"; mkdir -p "$DR38/_tmp/factory/pj38"
for e38 in faulty qcost envfail worker; do
  mkdir -p "$DR38/_tmp/factory/pj38/out-$e38"; printf '1\n' > "$DR38/_tmp/factory/pj38/out-$e38/rc"
done
printf '上游故障\n' > "$DR38/_tmp/factory/pj38/out-faulty/engine-fault.txt"
printf '额度用完\n' > "$DR38/_tmp/factory/pj38/out-qcost/quota-exhausted.txt"
printf '没派出去\n' > "$DR38/_tmp/factory/pj38/out-envfail/envfail"
printf '改好了\n' > "$DR38/_tmp/factory/pj38/out-worker/stdout.txt"
mkdir -p "$DH38/engines"
for e38 in faulty worker wcost; do printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$DH38/engines/$e38"; done
chmod +x "$DH38/engines/"*
au38="$(FAC_HOME="$DH38" FAC_ENGINES='faulty worker wcost' python3 - "$H" "$DR38" <<'PY38'
import json, os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; fd = os.path.join(root, "_tmp", "factory"); jd = os.path.join(fd, "pj38")
rows = [
    {"t": "2026-12-23T00:00:00Z", "job": "pj38", "engine": "wcost", "role": "作者", "br": "factory-pj38", "rc": 1, "fail_kind": "worker"},
    {"t": "2026-12-23T00:00:00Z", "job": "pj38", "engine": "qcost", "role": "作者", "br": "factory-pj38", "rc": 1, "fail_kind": "quota"},
]
with open(os.path.join(fd, "tally.jsonl"), "w", encoding="utf-8") as f:
    f.write("\n".join(json.dumps(r) for r in rows) + "\n")
for n in ("faulty", "qcost", "envfail", "worker"):
    print(n, quota._probe_tree_verdict(os.path.join(jd, "out-" + n)))
au = quota.collect_authors(root, thing="pj38")
print("authors", " ".join(sorted(au)))
r = quota.select_engine(root, "验收", authors=au)
print("accept", r.get("engine"))
PY38
)"; a=$?
has "$au38" 'faulty probe' && has "$au38" 'qcost probe' && has "$au38" 'envfail probe' && has "$au38" 'worker real' \
  && has "$au38" 'authors wcost worker' && has "$au38" 'accept faulty'; b=$?
rm -rf "$D38"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--38 a=$a b=$b--"; echo "$au38"; }
ok "collect_authors 真实形态：rc=1 + engine-fault/quota-exhausted/envfail 零输出不算作者、验收能派它；fail_kind=worker 与有输出的 rc=1 照收，fail_kind=quota 不收 $a$b" $r

# 39. 审验角色跨家短冷却：1 家异族短冷却（<30m）也返回空引擎等它（返回最早恢复时刻、不弹作者家、不强派）；
#     ≥2 家异族均短冷却同样等最早恢复的那家；异族均长冷却（≥30m）原有同家回退照常生效
#     （负向核对：只处理 len(non_author)==1，两家短冷却时放宽强派 zca，two 变 zca 且 until 为 0，红；
#      不返回 until，one/two 的恢复时刻断言红；长冷却不回退，long 变空，红）
D39="$T/jud39"; DH39="$D39/h"; DR39="$D39/r"
mkdir -p "$DH39/engines" "$DH39/cooldown" "$DR39/_tmp/factory"
for e39 in pi zca zcb; do printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$DH39/engines/$e39"; done
chmod +x "$DH39/engines/"*
j39="$(FAC_CROSS_FAMILY=strict FAC_HOME="$DH39" FAC_ENGINES='pi zca zcb' python3 - "$H" "$DR39" <<'PY39'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; now = time.time(); hf = os.environ["FAC_HOME"]
cd = os.path.join(hf, "cooldown")
os.environ["FAC_AUTHOR"] = "pi"
def cool(names, sec):
    for n in names:
        with open(os.path.join(cd, n), "w", encoding="utf-8") as f:
            f.write("%d 额度用完\n" % int(now + sec))
def pick(role, nofb=False):
    return quota.select_engine(root, role, authors=["pi"], no_single_fallback=nofb)
cool(["zca"], 600)
os.environ["FAC_ENGINES"] = "pi zca"
r = pick("审查")
print("one", repr(r.get("engine")), abs((r.get("until") or 0) - (now + 600)) <= 2, "冷却至" in "".join(r.get("stderr") or []))
print("onealt", repr(quota.has_alternative(root, "审查", "zca")))
os.environ["FAC_ENGINES"] = "pi zca zcb"
cool(["zca", "zcb"], 600)
r = pick("审查")
print("two", repr(r.get("engine")), abs((r.get("until") or 0) - (now + 600)) <= 2, "zca" in " ".join(r.get("stderr") or []), "pi" not in (r.get("note") or ""))
print("twoalt", repr(quota.has_alternative(root, "审查", "zca")), repr(quota.has_alternative(root, "审查", "zcb")))
print("nofb", repr(pick("审查", nofb=True).get("engine")))
cool(["zca"], 3600); cool(["zcb"], 7200)
r = pick("审查")
print("long", repr(r.get("engine")), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
print("longalt", repr(quota.has_alternative(root, "审查", "zca")))
PY39
)"; a=$?
has "$j39" "one '' True True" && has "$j39" "onealt ''" && has "$j39" "two '' True True True" \
  && has "$j39" "twoalt '' ''" && has "$j39" "nofb ''" && has "$j39" "long 'pi' True" && has "$j39" "longalt 'pi'"; b=$?
rm -rf "$D39"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--39 a=$a b=$b--"; echo "$j39"; }
ok "审验跨家短冷却：1 家及 2 家异族都返回空引擎等最早恢复（带 until、不弹作者家、不强派、has_alternative 同为空），≥30m 照常同家回退（${j39//$'\n'/; }）" $r

# 40. 走查角色同受跨家族纪律约束：JUDGE_ROLES 含走查；异族短冷却时走查也返回空引擎等它（不弹作者家），
#     有异族可用时不选作者家；异族均长冷却时走查同样照常同家回退
#     （负向核对：JUDGE_ROLES 去掉走查，walk 直接选到作者家 pi，红）
D40="$T/walk40"; DH40="$D40/h"; DR40="$D40/r"
mkdir -p "$DH40/engines" "$DH40/cooldown" "$DR40/_tmp/factory"
for e40 in pi zca zcb; do printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$DH40/engines/$e40"; done
chmod +x "$DH40/engines/"*
w40="$(FAC_CROSS_FAMILY=strict FAC_HOME="$DH40" FAC_ENGINES='pi zca zcb' python3 - "$H" "$DR40" <<'PY40'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]; now = time.time(); cd = os.path.join(os.environ["FAC_HOME"], "cooldown")
os.environ["FAC_AUTHOR"] = "pi"
def cool(names, sec):
    for n in names:
        with open(os.path.join(cd, n), "w", encoding="utf-8") as f:
            f.write("%d 额度用完\n" % int(now + sec))
print("role", "走查" in quota.JUDGE_ROLES)
cool(["zca", "zcb"], 600)
r = quota.select_engine(root, "走查", authors=["pi"])
print("walk", repr(r.get("engine")), abs((r.get("until") or 0) - (now + 600)) <= 2)
print("walkalt", repr(quota.has_alternative(root, "走查", "zca")))
try: os.remove(os.path.join(cd, "zca"))
except OSError: pass
r = quota.select_engine(root, "走查", authors=["pi"])
print("walkz", repr(r.get("engine")), "pi" not in (r.get("note") or ""))
cool(["zca", "zcb"], 3600)
r = quota.select_engine(root, "走查", authors=["pi"])
print("walklong", repr(r.get("engine")), quota.LONG_COOLDOWN_NOTE in (r.get("note") or ""))
PY40
)"; a=$?
has "$w40" 'role True' && has "$w40" "walk '' True" && has "$w40" "walkalt ''" && has "$w40" "walkz 'zca' True" && has "$w40" "walklong 'pi' True"; b=$?
rm -rf "$D40"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--40 a=$a b=$b--"; echo "$w40"; }
ok "走查同受跨家约束：JUDGE_ROLES 含走查，异族短冷却时走查也等最早恢复、has_alternative 为空，有异族可用时不弹作者家，均长冷却照常同家回退 $a$b" $r

# 41. 顶层与 old/<round> 各自独立判：顶层故障轮（rc=1 + engine-fault.txt 零输出）+ old/r1 实跑失败（rc=1、无故障标记零输出）
#     仍判 real、collect_authors 收作作者；顶层与 old/r1 每一轮都只有 rc=1 + engine-fault.txt（零输出）才判 probe、不收作者
#     （负向核对：拿顶层故障标记盖整棵树，正例判 probe、enga 掉出作者组，红；不按轮各看故障标记，反例 old/r1 的 rc=1 被当实跑，红）
D41="$T/oldround41"; DR41="$D41/r"
P41="$DR41/_tmp/factory/pj41p/out-enga"; N41="$DR41/_tmp/factory/pj41n/out-engb"
mkdir -p "$P41/old/r1" "$N41/old/r1"
printf '1\n' > "$P41/rc"; printf '上游故障\n' > "$P41/engine-fault.txt"
printf '1\n' > "$P41/old/r1/rc"
printf '1\n' > "$N41/rc"; printf '上游故障\n' > "$N41/engine-fault.txt"
printf '1\n' > "$N41/old/r1/rc"; printf '上游故障\n' > "$N41/old/r1/engine-fault.txt"
o41="$(python3 - "$H" "$DR41" <<'PY41'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
root = sys.argv[2]
op = os.path.join(root, "_tmp", "factory", "pj41p", "out-enga")
on = os.path.join(root, "_tmp", "factory", "pj41n", "out-engb")
au_p = quota.collect_authors(root, thing="pj41p")
au_n = quota.collect_authors(root, thing="pj41n")
print("posverdict", quota._probe_tree_verdict(op))
print("posauthor", au_p == ["enga"])
print("negverdict", quota._probe_tree_verdict(on))
print("negauthor_empty", au_n == [])
PY41
)"; a=$?
has "$o41" 'posverdict real' && has "$o41" 'posauthor True' \
  && has "$o41" 'negverdict probe' && has "$o41" 'negauthor_empty True'; b=$?
rm -rf "$D41"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--41 a=$a b=$b--"; echo "$o41"; }
ok "old/<round> 与顶层各自独立判：顶层故障 + old/r1 实跑失败仍算作者；每轮都只有 rc=1+故障标记零输出才判试探不收作者 $a$b" $r

# 42. 85% 只警示降权、绝不硬拦，阈值可配、非法值回退：
#     单订阅 87.55% 时 select_engine / fac next / pump.choose_engine / has_alternative 都立即派工（不留队），report_line 打“警示：”；
#     双订阅 87.55% vs 50% 同档降权选 50%；FAC_QUOTA_WARN_PCT/STOP_PCT 可改，非法（warn>=stop、越界、非数）一律回退 (85, 95)；
#     >=95% 或 100% 照旧硬停派
#     （负向核对：85% 仍按旧口径硬拦，q85sel/q85next/q85pump/q85alt 全空、report 没有“警示”、红；
#      两家里不过 87.55% 那家反被选中（不做同档降权），dedup90 变 suba，红；非法阈值不回退，badthr 变 (96, 95)，红）
D42="$T/warn42"; mkdir -p "$D42/h/engines" "$D42/r/_tmp/factory" "$D42/h/quota"
for e42 in suba subb payz; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$D42/h/engines/$e42"; done
printf '#!/usr/bin/env bash\n# 收费：按量\necho 0 > "$3/rc"\n' > "$D42/h/engines/payz"
chmod +x "$D42/h/engines/"*
cp _tmp/factory/tally.jsonl "$T/tally.p42" 2>/dev/null || :; : > _tmp/factory/tally.jsonl
w42="$(FAC_HOME="$D42/h" FAC_ENGINES='suba' python3 - "$H" "$D42" <<'PY42'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump, quota
D = sys.argv[2]; root = D + "/r"; home = os.environ["FAC_HOME"]; now = time.time()
qd = os.path.join(home, "quota")
def put(name, pct):
    iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now + 3600))
    json.dump({"plan": "p", "windows": [{"name": "5小时", "used_pct": pct, "resets_at": iso}]},
              open(os.path.join(qd, name + ".json"), "w"))
put("suba", 87.55)
r = quota.select_engine(root, "调研")
print("q85sel", repr(r.get("engine")), "警示" in " ".join(r.get("stderr") or []))
print("q85alt", repr(quota.has_alternative(root, "调研", "subb")))
print("q85rep", "警示：额度已用 87.5%（≥85% 同档降权，未停派）" in quota.report_line("suba"))
os.makedirs(os.path.join(root, "_tmp", "factory", "j42"), exist_ok=True)
print("q85pump", repr(pump.choose_engine(root, "j42", {"role": "调研"}, {})))
# fac next 走的就是这一个命令：同样是 87.55% 的单订阅，立派不留队、退出码 0
import subprocess
p42 = subprocess.run([sys.executable, os.path.join(sys.argv[1], "scripts", "quota.py"), "next",
                      "--root", root, "--role", "调研"], capture_output=True, text=True)
print("q85next", p42.returncode, (p42.stdout.strip().split() or [""])[0])
# 双订阅：87.55% 的同档降权，让给 50% 的
os.environ["FAC_ENGINES"] = "suba subb"
put("suba", 87.55); put("subb", 50.0)
print("dedup85", repr(quota.select_engine(root, "调研").get("engine")))
# 阈值可配：警示线提到 90%，87.55% 就不算过线了——FAC_PREFER 点名的照旧给它，report 也不再打警示
os.environ["FAC_QUOTA_WARN_PCT"] = "90"
os.environ["FAC_PREFER"] = "调研=suba"
print("dedup90", repr(quota.select_engine(root, "调研").get("engine")))
print("thr90", quota.quota_thresholds(), "警示" in quota.report_line("suba"))
os.environ.pop("FAC_PREFER", None)
os.environ.pop("FAC_QUOTA_WARN_PCT")
os.environ["FAC_QUOTA_WARN_PCT"] = "96"
print("thrback", quota.quota_thresholds())
os.environ["FAC_QUOTA_WARN_PCT"] = "abc"; os.environ["FAC_QUOTA_STOP_PCT"] = "-1"
print("thrbad", quota.quota_thresholds())
os.environ.pop("FAC_QUOTA_WARN_PCT"); os.environ.pop("FAC_QUOTA_STOP_PCT")
# 停派线：95% 与 100% 照旧硬拦（含标了优先的），单订阅时不放行
os.environ["FAC_ENGINES"] = "suba"
os.environ.pop("FAC_PREFER", None)
put("suba", 95.0)
print("q95", repr(quota.select_engine(root, "调研").get("engine")), repr(quota.select_engine(root, "调研", priority=True).get("engine")))
print("q95line", repr(quota.quota_block_line("suba", quota.read_quota("suba"))[2]),
      quota.quota_block_reason({"windows": [{"name": "5小时", "used_pct": 95.0, "resets_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now + 3600))}]}) != "")
put("suba", 100.0)
print("q100", repr(quota.select_engine(root, "调研", priority=True).get("engine")))
# 停派线可配：把 STOP_PCT 调到 90%，87.55% 就成硬拦
os.environ["FAC_QUOTA_STOP_PCT"] = "90"
put("suba", 91.0)
print("stop90", repr(quota.select_engine(root, "调研").get("engine")), quota.quota_block_line("suba", quota.read_quota("suba"))[2])
os.environ.pop("FAC_QUOTA_STOP_PCT")
# 按量兜底：订阅全停派时落到按量，不因警示线卡住
os.environ["FAC_ENGINES"] = "suba payz"
put("suba", 96.0)
print("payfall", repr(quota.select_engine(root, "调研").get("engine")))
PY42
)"; a=$?
has "$w42" "q85sel 'suba' True" && has "$w42" "q85alt 'suba'" && has "$w42" "q85rep True" && has "$w42" "q85pump 'suba'" && has "$w42" "q85next 0 suba" \
  && has "$w42" "dedup85 'subb'" && has "$w42" "dedup90 'suba'" && has "$w42" "thr90 (90.0, 95.0) False" \
  && has "$w42" "thrback (85.0, 95.0)" && has "$w42" "thrbad (85.0, 95.0)" && has "$w42" "q95 '' ''" \
  && has "$w42" "q95line 'quota95' True" && has "$w42" "q100 ''" && has "$w42" "stop90 '' quota95" \
  && has "$w42" "payfall 'payz'"; b=$?
if [ -f "$T/tally.p42" ]; then mv "$T/tally.p42" _tmp/factory/tally.jsonl; else rm -f _tmp/factory/tally.jsonl; fi
rm -rf "$D42"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--42 a=$a b=$b--"; echo "$w42"; }
ok "85% 只警示降权不硬拦：87.55% 单订阅在 select_engine/quota.py next/has_alternative/pump.choose_engine 四处都立派、report_line 打警示；双订阅同档降权选 50%；阈值可配且非法值回退 (85,95)；95%/100% 照旧停派；按量仍兜底 $a$b" $r

# 43. FAC_PICK_MODE=efficiency|cost 与体量/返工路由：分角色有效率（author 桶与 judge 桶合并零双计）、
#     含 opencode 中途限流 rc=75 quota 计入分母不算成功、reviews.tsv 判 YES/NO、冷启动 <5 笔不降权、
#     临界 300/301 行免费/订阅分流、作者免费返工经 pump.choose_engine 升给健康订阅、订阅全冷回退免费且按量严守垫底
#     （负向核对：免费桶不看分角色有效率，楼房 fr1（1/6）照上与 fr2 并列，红；把 rc=75 quota 当没派出去而排除，
#      opencode 的 n 从 6 变 2、不再降权，红；reviews.tsv 判 NO 照算成功，jok 变 3，红；
#      efficiency 模式不按体量升订阅，临界 301 仍是 fr2，红；免费返工不升订阅，rw 仍是 frx，红；
#      cost 模式也按有效率挑，costmode 变 fr2，红）
D43="$T/eff43"; mkdir -p "$D43/h/engines" "$D43/r/_tmp/factory"
for e43 in fr1 fr2 subh subc pay1; do printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$D43/h/engines/$e43"; done
for e43 in subh subc; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$D43/h/engines/$e43"; done
printf '#!/usr/bin/env bash\n# 收费：按量\necho 0 > "$3/rc"\n' > "$D43/h/engines/pay1"
chmod +x "$D43/h/engines/"*
cp _tmp/factory/tally.jsonl "$T/tally.p43" 2>/dev/null || :; : > _tmp/factory/tally.jsonl
e43out="$(FAC_HOME="$D43/h" FAC_ENGINES='fr1 fr2 subh pay1' python3 - "$H" "$D43" <<'PY43'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import health_score, pump, quota
D = sys.argv[2]; root = D + "/r"; now = time.time(); fd = os.path.join(root, "_tmp", "factory")
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = os.path.join(fd, "cost.jsonl")
rows = []
def add(eng, role, rc, t, fk="", job="j", rnd=""):
    d = {"t": iso(t), "job": job, "engine": eng, "role": role, "rc": rc}
    if fk: d["fail_kind"] = fk
    if rnd: d["round"] = rnd
    rows.append(d)
# fr1 作者：1 笔成功 5 笔普通失败 → 有效率 1/6，降权
add("fr1", "作者", 0, now - 400); 
for i in range(5): add("fr1", "作者", 1, now - 390 + i, "worker")
# fr2 干净
for i in range(5): add("fr2", "作者", 0, now - 300 + i)
open(cost, "w", encoding="utf-8").write("\n".join(json.dumps(r) for r in rows) + "\n")
print("mode", quota.pick_mode())
fr1e = quota.health_score.role_effectiveness("fr1", "作者", root=root)
print("fr1eff", fr1e["ok"], fr1e["n"], fr1e["demote"], quota.health_score.role_effectiveness("fr2", "作者", root=root)["demote"])
print("effsmall", repr(quota.select_engine(root, "作者", estimate_lines=50).get("engine")), "effsmall300", repr(quota.select_engine(root, "作者", estimate_lines=300).get("engine")))
print("effbig", repr(quota.select_engine(root, "作者", estimate_lines=301).get("engine")))
print("rework", repr(quota.select_engine(root, "作者", rework=True).get("engine")))
os.environ["FAC_FREE_MAX_LINES"] = "100"
print("max150", repr(quota.select_engine(root, "作者", estimate_lines=150).get("engine")))
os.environ.pop("FAC_FREE_MAX_LINES")
os.environ["FAC_PICK_MODE"] = "cost"
print("costbig", repr(quota.select_engine(root, "作者", estimate_lines=301).get("engine")), "costrework", repr(quota.select_engine(root, "作者", rework=True).get("engine")))
os.environ["FAC_PICK_MODE"] = "cost"
print("costmode", repr(quota.select_engine(root, "作者", estimate_lines=50).get("engine")))
os.environ.pop("FAC_PICK_MODE", None)
# 冷启动：subc 只有 4 笔全失败，样本 <5 不降权
for i in range(4): add("subc", "作者", 1, now - 200 + i, "worker")
with open(cost, "a", encoding="utf-8") as f:
    f.write("\n".join(json.dumps(r) for r in rows[-4:]) + "\n")
print("cold", quota.health_score.role_effectiveness("subc", "作者", root=root))
# judge 桶：opencode 6 笔里 4 笔 rc=75 quota（计入分母、不算成功）、1 笔 rc=75 worker（不算尝试）
os.environ["FAC_ENGINES"] = "opencode"
for i in range(4): add("opencode", "审查", 75, now - 600 + i * 10, "quota", "j%d" % i, "r1")
add("opencode", "审查", 0, now - 500, "", "j4", "r1")
add("opencode", "审查", 0, now - 490, "", "j5", "r1")
add("opencode", "审查", 75, now - 380, "worker", "j6", "r1")
with open(cost, "a", encoding="utf-8") as f:
    f.write("\n".join(json.dumps(r) for r in rows[-7:]) + "\n")
open(os.path.join(fd, "reviews.tsv"), "w", encoding="utf-8").write(
    "br\t%s\tj4\tNO\tp\tc\tr1\nbr\t%s\tj5\tYES\tp\tc\tr1\n" % (iso(now - 400), iso(now - 390)))
je = health_score.role_effectiveness("opencode", "审查", root=root)
print("judge", je["n"], je["ok"], je["rate"], je["demote"])
# accepts.tsv 里的验收行照算 1 次；同项目 cost 里同一笔验收不双计
open(os.path.join(fd, "accepts.tsv"), "w", encoding="utf-8").write(
    "%s\tv1\tbr-a\tacc1\tVERIFIED\t\tjacc\n%s\tv1\tbr-b\tacc1\tNOT_VERIFIED\t环境失败\tjaccb\n" % (iso(now - 100), iso(now - 90)))
add("acc1", "验收", 0, now - 95, "", "jacc")
with open(cost, "a", encoding="utf-8") as f:
    f.write(json.dumps(rows[-1]) + "\n")
ae = health_score.role_effectiveness("acc1", "验收", root=root)
print("accept", ae["n"], ae["ok"])
# 免费返工升订阅（pump.choose_engine）：fr2 是免费作者，健康订阅 subh 在
os.makedirs(os.path.join(fd, "rw43"), exist_ok=True)
open(os.path.join(fd, "rw43", "brief.md"), "w", encoding="utf-8").write(
    "角色：作者\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 改\n")
os.environ["FAC_ENGINES"] = "fr1 fr2 subh pay1"
st = {"author_engine": {"rw43": "fr2"}}
print("pumprw", repr(pump.choose_engine(root, "rw43", {"role": "作者", "type": "返工"}, st)))
print("pumpbig", repr(pump.choose_engine(root, "rw43", {"role": "作者", "estimate_lines": 400}, {})))
# 订阅全冷：subh 冷却、fr1 有效率差、fr2 健康 → 回退 fr2（不烧按量 pay1）
os.makedirs(os.path.join(os.environ["FAC_HOME"], "cooldown"), exist_ok=True)
open(os.path.join(os.environ["FAC_HOME"], "cooldown", "subh"), "w", encoding="utf-8").write("%d 额度用完\n" % int(now + 900))
print("subcold", repr(quota.select_engine(root, "作者", estimate_lines=400).get("engine")))
os.remove(os.path.join(os.environ["FAC_HOME"], "cooldown", "subh"))
# 免费与订阅都不能用时才轮到按量（dead 桶不掉按量）
os.environ["FAC_ENGINES"] = "pay1"
print("payonly", repr(quota.select_engine(root, "作者").get("engine")))
PY43
)"; a=$?
has "$e43out" 'mode efficiency' && has "$e43out" 'fr1eff 1 6 True False' && has "$e43out" "effsmall 'fr2'" && has "$e43out" "effsmall300 'fr2'" \
  && has "$e43out" "effbig 'subh'" && has "$e43out" "rework 'subh'" && has "$e43out" "max150 'subh'" \
  && has "$e43out" "costbig 'fr2' costrework 'fr2'" && has "$e43out" "costmode 'fr2'" \
  && has "$e43out" "'bucket': 'author', 'ok': 0, 'n': 4" && has "$e43out" 'judge 6 2 0.333 True' \
  && has "$e43out" 'accept 2 1' && has "$e43out" "pumprw 'subh'" && has "$e43out" "pumpbig 'subh'" \
  && has "$e43out" "subcold 'fr2'" && has "$e43out" "payonly 'pay1'"; b=$?
if [ -f "$T/tally.p43" ]; then mv "$T/tally.p43" _tmp/factory/tally.jsonl; else rm -f _tmp/factory/tally.jsonl; fi
rm -rf "$D43"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--43 a=$a b=$b--"; echo "$e43out"; }
ok "FAC_PICK_MODE=efficiency（缺省）按分角色有效率与体量/返工路由：免费只接小活（≤300 行）、301 行与返工升健康订阅、免费池有效率差的沉底、冷启动 <5 不降权、rc=75 quota 计入分母不算成功、reviews.tsv YES/NO 认判定、按量永远垫底；cost 模式退回纯免费优先 $a$b" $r

# 44. 限量阶梯回弹：尾部突发（TAIL_RUNS=8）单独触发收缩、阶梯 1→2→3→6、中途 429 清零、
#     完全恢复后普通 worker 失败不误缩容、孤立 429 不误缩容
#     （负向核对：只看全窗限流（不看尾部），tailcap 仍是 6，红；冷却到期后按旧口径秒弹满，expiredcap 是 6，红；
#      恢复完整一轮后再来一笔普通 worker 失败就重新缩容，afterfail 变 3，红）
D44="$T/ladder44"; mkdir -p "$D44/r/_tmp/factory" "$D44/h"
l44="$(FAC_HOME="$D44/h" python3 - "$H" "$D44" <<'PY44'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import health_score
root = sys.argv[2] + "/r"; home = os.environ["FAC_HOME"]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = os.path.join(root, "_tmp", "factory", "cost.jsonl")
def add(eng, rc, t, fk="", job="j"):
    with open(cost, "a", encoding="utf-8") as f:
        d = {"t": iso(t), "job": job, "engine": eng, "role": "作者", "rc": rc}
        if fk: d["fail_kind"] = fk
        f.write(json.dumps(d) + "\n")
print("ladder6", health_score._cap_ladder(6), "ladder4", health_score._cap_ladder(4))
# 尾部突发：25 笔老的成功打底（全窗限流率被稀释到不到 25%），最近 8 笔里 3 笔 429
for i in range(25): add("tail", 0, now - 3000 + i, job="o%d" % i)
for i in range(4): add("tail", 0, now - 400 + i, job="t%d" % i)
for i in range(3): add("tail", 1, now - 300 + i, "quota", job="q%d" % i)
add("tail", 0, now - 200, job="t9")
print("tailcap", health_score.effective_cap("tail", 6, root=root, now=now))
# 孤立 429：只有 1 笔（不够 THROTTLE_MIN_COUNT）不缩容
add("lone", 0, now - 900, job="l0"); add("lone", 1, now - 800, "quota", job="l1")
print("lonecap", health_score.effective_cap("lone", 6, root=root, now=now))
# 阶梯回弹 1 -> 2 -> 3 -> 6（每连续成功 3 次升一档）
for i in range(6): add("step", 1, now - 900 + i, "quota", job="s%d" % i)
print("step0", health_score.effective_cap("step", 6, root=root, now=now))
for i in range(3): add("step", 0, now - 700 + i, job="ok%d" % i)
print("step1", health_score.effective_cap("step", 6, root=root, now=now))
for i in range(3): add("step", 0, now - 600 + i, job="ok%d" % i)
print("step2", health_score.effective_cap("step", 6, root=root, now=now))
for i in range(30): add("step", 0, now - 500 + i, job="ok%d" % i)
print("step3", health_score.effective_cap("step", 6, root=root, now=now))
# 完全恢复后的普通 worker 失败不误重新缩容（这一波已经按 raw*recover_streak 补齐过）。
# 这一条要按住“整轮限流波已恢复就不重新缩容”那句话：另起一家 6 笔限流 + 15 笔连续成功
# （全窗限流率 6/21 仍 ≥25%，走了整轮恢复短路），再来一笔普通 worker 失败也不缩回 1。
add("step", 1, now - 400, "worker", job="bad1")
print("afterfail", health_score.effective_cap("step", 6, root=root, now=now))
for i in range(6): add("wave", 1, now - 950 + i, "quota", job="w%d" % i)
for i in range(15): add("wave", 0, now - 750 + i, job="wok%d" % i)
print("waveok", health_score.effective_cap("wave", 6, root=root, now=now))
add("wave", 1, now - 350, "worker", job="wbad")
print("waveafterfail", health_score.effective_cap("wave", 6, root=root, now=now))
# 中途 429 清零：再连续成功 2 次不够 3 次，不回弹
add("step", 0, now - 300, job="ok2a"); add("step", 0, now - 299, job="ok2b")
print("midfail", health_score.effective_cap("step", 6, root=root, now=now))
# 冷却刚到期、到期后 0 笔成功：保持收缩上限试跑（不秒弹满）
os.makedirs(os.path.join(home, "cooldown"), exist_ok=True)
for i in range(6): add("cool", 1, now - 600 + i, "quota", job="c%d" % i)
open(os.path.join(home, "cooldown", "cool"), "w", encoding="utf-8").write("%d 额度用完\n" % int(now - 5))
print("expiredcap", health_score.effective_cap("cool", 6, root=root, now=now))
# 冷却还没到期：到期后这几笔成功一档也不赚回（不拿冷却中的成功当恢复凭据）
for i in range(6): add("cool2", 1, now - 600 + i, "quota", job="d%d" % i)
for i in range(20): add("cool2", 0, now - 300 + i, job="dok%d" % i)
open(os.path.join(home, "cooldown", "cool2"), "w", encoding="utf-8").write("%d 额度用完\n" % int(now + 900))
print("activecap", health_score.effective_cap("cool2", 6, root=root, now=now))
PY44
)"; a=$?
has "$l44" 'ladder6 [6, 3, 2, 1] ladder4 [4, 2, 1]' && has "$l44" 'tailcap 3' && has "$l44" 'lonecap 6' \
  && has "$l44" 'step0 1' && has "$l44" 'step1 2' && has "$l44" 'step2 3' && has "$l44" 'step3 6' \
  && has "$l44" 'afterfail 6' && has "$l44" 'waveok 6' && has "$l44" 'waveafterfail 6' && has "$l44" 'midfail 6' && has "$l44" 'expiredcap 1' && has "$l44" 'activecap 1'; b=$?
rm -rf "$D44"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--44 a=$a b=$b--"; echo "$l44"; }
ok "限量阶梯回弹：阶梯 6→[6,3,2,1]、4→[4,2,1]；尾部 8 笔里 3 笔 429 单独触发收缩、孤立 429 不缩；连续成功每 3 次升一档 1→2→3→6；整轮限流波补齐后（25 笔里有 6 笔 429 + 15 笔连续成功）再来一笔普通 worker 失败也不缩回、中途再 429 清零计数；冷却到期 0 笔成功保持收缩上限试跑、冷却中一档也不赚回 $a$b" $r

# 45. 新增机器级配置键全部归类 "machine"、项目 .factory/config 零越权导出：
#     FAC_PICK_MODE、FAC_FREE_*、FAC_DYN_*、FAC_LONG_COOLDOWN_*、FAC_QUOTA_WARN_PCT/STOP_PCT 都是机器级，
#     项目 .factory/config 写了不起作用（places.load_config 只认 project_key）
#     （负向核对：少归 FAC_FREE_/FAC_PICK_MODE，key_class 返回空串、pl 变 False，红；
#      把 FAC_FREE_MIN_SAMPLES 混进 PROJECT_KEYS，项目配置就能改它，proj 不再是 5，红）
p45="$(python3 - "$H" <<'PY45'
import os, sys, tempfile
sys.path.insert(0, sys.argv[1] + "/scripts")
import places
keys = ["FAC_QUOTA_WARN_PCT", "FAC_QUOTA_STOP_PCT", "FAC_PICK_MODE", "FAC_FREE_MIN_SAMPLES",
        "FAC_FREE_MIN_SUCCESS", "FAC_FREE_MAX_LINES", "FAC_FREE_WINDOW_S", "FAC_DYN_PICK",
        "FAC_DYN_WINDOW_S", "FAC_DYN_THROTTLE_CAP", "FAC_DYN_RECOVER_STREAK",
        "FAC_LONG_COOLDOWN_S", "FAC_LONG_COOLDOWN_FALLBACK"]
bad = [(k, places.key_class(k), places.project_key(k)) for k in keys
       if places.key_class(k) != "machine" or places.project_key(k) is not False]
print("cls", bad == [], "n", len(keys))
# 项目 .factory/config 写了这些键：load_config 只认 project 键，一个都不该导出到环境
T = tempfile.mkdtemp(); root = os.path.join(T, "proj"); home = os.path.join(T, "home")
os.makedirs(os.path.join(root, ".factory")); os.makedirs(home)
open(os.path.join(root, ".factory", "config"), "w", encoding="utf-8").write(
    "FAC_PICK_MODE=cost\nFAC_FREE_MIN_SAMPLES=99\nFAC_FREE_MAX_LINES=7\nFAC_DYN_PICK=off\nFAC_QUOTA_WARN_PCT=5\n")
os.environ["FAC_HOME"] = home
for k in keys:
    os.environ.pop(k, None)
places.load_env_config(root)
print("proj", os.environ.get("FAC_PICK_MODE"), os.environ.get("FAC_FREE_MIN_SAMPLES"),
      os.environ.get("FAC_FREE_MAX_LINES"), os.environ.get("FAC_DYN_PICK"),
      os.environ.get("FAC_QUOTA_WARN_PCT"))
# 本机 ~/.config/factory/config 写的照常生效
open(os.path.join(home, "config"), "w", encoding="utf-8").write("FAC_PICK_MODE=cost\n")
places.load_env_config(root)
print("machine", os.environ.get("FAC_PICK_MODE"))
PY45
)"; a=$?
has "$p45" 'cls True n 13' && has "$p45" 'proj None None None None None' && has "$p45" 'machine cost'; b=$?
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--45 a=$a b=$b--"; echo "$p45"; }
ok "新增配置键全是机器级：FAC_PICK_MODE/FAC_FREE_*/FAC_DYN_*/FAC_LONG_COOLDOWN_*/FAC_QUOTA_WARN_PCT/STOP_PCT 共 13 个 key_class=machine 且 project_key=False，项目 .factory/config 写了零导出，本机 config 照常生效 $a$b" $r

# 46. 返工点名的原作者与上轮 ENV 软排优：
#     （1）返工任务书显式写 engineB + 理由：orig 不能被 ae(engineA) 覆盖，仍派 engineB；
#     （2）理由即使写了“返工回原作者”，显式点名 engineB 也不得触发 rework_orig（通过 engineB 冷却时
#         _named_switch 记下 named=engineB、to=engineA 观察）；
#     （3）未点名/只点 engineB 无理由仍回派 author_engine=engineA；
#     （4）上轮作者 engineA 的 result.json 合法 ENV 且轮次匹配、有异家 engineB 时绕开 engineA 选 engineB；
#         无 round 文件时照判，PASS 不触发，job!=thing 也看 job 自己的 out-engineA；
#     （5）同场景只剩 engineA 独苗时安全回退返回 engineA（非空串）；
#     （6）round 文件与 result.json 的 round 不一致（陈旧）或显式带理由点名 engineA 时不触发，返回 engineA。
#     （负向核对：改回 orig 被 ae 覆盖或 rework_return_reason 不先看 not ae/brief_orig==ae，s1/s1b 红；
#       去掉上轮 ENV 判断，s3/s3noround/s3job 红；独苗只返回空串，s4 红；round 不核对或
#       显式点名不挡，s5stale/s5named 红）
D46="$T/rework197"; mkdir -p "$D46/h/engines" "$D46/r/_tmp/factory"
for e46 in r197a r197b r197c; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$D46/h/engines/$e46"; done
chmod +x "$D46/h/engines/"*
r46="$(FAC_HOME="$D46/h" python3 - "$H" "$D46" <<'PY46'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import pump
D = sys.argv[2]; root = os.path.join(D, "r"); fd = os.path.join(root, "_tmp", "factory")
home = os.environ["FAC_HOME"]

def pick_set(engines):
    os.environ["FAC_ENGINES"] = " ".join(engines)

def write_out(job, eng, rnd, status, res_round):
    d = os.path.join(fd, job, "out-" + eng)
    os.makedirs(d, exist_ok=True)
    if rnd is not None:
        open(os.path.join(d, "round"), "w", encoding="utf-8").write(rnd + "\n")
    res = {"v": 1, "job": job, "step": "accept", "round": res_round, "status": status,
           "source": "form", "valid": True, "items": [], "findings": []}
    open(os.path.join(d, "result.json"), "w", encoding="utf-8").write(json.dumps(res, ensure_ascii=False))

def cooling(eng, until):
    os.makedirs(os.path.join(home, "cooldown"), exist_ok=True)
    open(os.path.join(home, "cooldown", eng), "w", encoding="utf-8").write("%d 额度用完\n" % int(until))

pick_set(["r197a", "r197b"])
st1 = {"author_engine": {"j197a": "r197a"}}
s1 = {"role": "作者", "type": "返工", "engine": "r197b", "engine_reason": "原引擎沙箱缺依赖，返工换家"}
print("s1", pump.choose_engine(root, "j197a", s1, st1))
cooling("r197b", time.time() + 900)
s1b = {"role": "作者", "type": "返工", "engine": "r197b", "engine_reason": "返工回原作者"}
e1b = pump.choose_engine(root, "j197a", s1b, st1)
print("s1b", e1b, (s1b.get("_named_switch") or {}).get("named"), (s1b.get("_named_switch") or {}).get("to"))
os.remove(os.path.join(home, "cooldown", "r197b"))

st2 = {"author_engine": {"j197b1": "r197a", "j197b2": "r197a"}}
print("s2a", pump.choose_engine(root, "j197b1", {"role": "作者", "type": "返工"}, st2))
print("s2b", pump.choose_engine(root, "j197b2", {"role": "作者", "type": "返工", "engine": "r197b"}, st2))

pick_set(["r197a", "r197b"])
st3 = {"author_engine": {"j197c": "r197a"}}
write_out("j197c", "r197a", "r1-ok", "ENV", "r1-ok")
print("s3", pump.choose_engine(root, "j197c", {"role": "作者", "type": "返工"}, st3))
st3p = {"author_engine": {"j197c-pass": "r197a"}}
write_out("j197c-pass", "r197a", "r1-ok", "PASS", "r1-ok")
print("s3pass", pump.choose_engine(root, "j197c-pass", {"role": "作者", "type": "返工"}, st3p))
st3n = {"author_engine": {"j197n": "r197a"}}
write_out("j197n", "r197a", None, "ENV", "")
print("s3noround", pump.choose_engine(root, "j197n", {"role": "作者", "type": "返工"}, st3n))
st3j = {"author_engine": {"j197d": "r197a"}}
write_out("j197d-验收", "r197a", "r1-ok", "ENV", "r1-ok")
print("s3job", pump.choose_engine(root, "j197d-验收", {"role": "作者", "type": "返工"}, st3j))

pick_set(["r197a"])
st4 = {"author_engine": {"j197f": "r197a"}}
write_out("j197f", "r197a", "r1-ok", "ENV", "r1-ok")
print("s4", repr(pump.choose_engine(root, "j197f", {"role": "作者", "type": "返工"}, st4)))

pick_set(["r197a", "r197b"])
st5 = {"author_engine": {"j197g": "r197a"}}
write_out("j197g", "r197a", "r2-now", "ENV", "r1-old")
print("s5stale", pump.choose_engine(root, "j197g", {"role": "作者", "type": "返工"}, st5))
st5b = {"author_engine": {"j197h": "r197a"}}
write_out("j197h", "r197a", "r1-ok", "ENV", "r1-ok")
s5b = {"role": "作者", "type": "返工", "engine": "r197a", "engine_reason": "用户点名"}
print("s5named", pump.choose_engine(root, "j197h", s5b, st5b))
PY46
)"; a=$?
has "$r46" 's1 r197b' && has "$r46" 's1b r197a r197b r197a' && has "$r46" 's2a r197a' && has "$r46" 's2b r197a' \
  && has "$r46" 's3 r197b' && has "$r46" 's3pass r197a' && has "$r46" 's3noround r197b' && has "$r46" 's3job r197b' \
  && has "$r46" "s4 'r197a'" && has "$r46" 's5stale r197a' && has "$r46" 's5named r197a'; b=$?
rm -rf "$D46"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--46 a=$a b=$b--"; echo "$r46"; }
ok "返工点名/上轮 ENV 软排优：#197 显式 engineB+理由不被原作者覆盖也不误触发回原作者；上轮作者 ENV 轮次匹配时优先异家、无 round 仍判、PASS/陈旧轮次/显式点名不触发、独苗安全回退 $a$b" $r

# 47. FAC_PREFER 健康分守卫：动态健康分开启、非紧急单且存在健康替代候选时，点名引擎额度未超 85%
#     但健康分落后当前最优候选 ≥ HEALTH_DEMOTE_DIFF(15) → 记录让路说明并跳过选健康替代（同家族先试健康姐妹）；
#     priority=True 紧急单照旧尊重 FAC_PREFER
#     （负向核对：去掉 FAC_PREFER 的 bad_in 守卫，pa 未超 85% 会直接短路返回 pa，sel/cli/sib 三条必红）
D46="$T/pref46"; mkdir -p "$D46/h/engines" "$D46/r/_tmp/factory"
for e46 in pa pb; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$D46/h/engines/$e46"; done
printf '#!/usr/bin/env bash\n# 同一家：pa\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$D46/h/engines/pa2"
chmod +x "$D46/h/engines/"*
p46="$(FAC_HOME="$D46/h" FAC_ENGINES='pa pb' FAC_PREFER='作者=pa' python3 - "$H" "$D46" <<'PY46'
import json, os, subprocess, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import health_score, quota
D = sys.argv[2]; root = D + "/r"; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = os.path.join(root, "_tmp", "factory", "cost.jsonl")
# 近 1 小时内 3 笔普通失败：样本 <5（不命中 eff_bad），但健康分 70 落后 pb(100) 达 30 ≥ 15
with open(cost, "w", encoding="utf-8") as f:
    for i in range(3):
        f.write(json.dumps({"t": iso(now - 300 + i), "job": "p46-%d" % i, "engine": "pa",
                            "role": "作者", "rc": 1, "fail_kind": "worker"}) + "\n")
r = quota.select_engine(root, "作者")
err_s = " ".join(r.get("stderr") or [])
print("sel", repr(r.get("engine")), "pa 健康分" in err_s and "先不选：让别家" in err_s,
      health_score.role_effectiveness("pa", "作者", root=root, now=now)["demote"])
p = subprocess.run([sys.executable, os.path.join(sys.argv[1], "scripts", "quota.py"), "next",
                    "--root", root, "--role", "作者"], capture_output=True, text=True)
print("cli", p.returncode, (p.stdout.strip().split() or [""])[0], "pa 健康分" in p.stderr and "让别家" in p.stderr)
# 同家族存在健康姐妹 pa2 时，pa 让路后优先给同家族健康姐妹 pa2
os.environ["FAC_ENGINES"] = "pa pa2 pb"
r_sib = quota.select_engine(root, "作者")
print("sib", repr(r_sib.get("engine")), "FAC_PREFER" in (r_sib.get("note") or ""))
# priority=True 紧急单照旧走 FAC_PREFER
os.environ["FAC_ENGINES"] = "pa pb"
r_pri = quota.select_engine(root, "作者", priority=True)
print("prio", repr(r_pri.get("engine")))
PY46
)"; a=$?
has "$p46" "sel 'pb' True False" && has "$p46" 'cli 0 pb True' && has "$p46" "sib 'pa2' True" && has "$p46" "prio 'pa'"; b=$?
rm -rf "$D46"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--46 a=$a b=$b--"; echo "$p46"; }
ok "FAC_PREFER 健康分守卫：pa 额度未超 85% 但健康分落后最优 ≥15 时记录让路说明并跳过选健康替代 pb（同家先试健康姐妹 pa2），紧急单照旧尊重 FAC_PREFER $a$b" $r

# 48. FAC_PREFER 分角色有效率守卫（FAC_PICK_MODE=efficiency）：记录落在 6h 健康分窗外、24h 有效率窗内
#     （确保 6h 健康分均为 100、完全隔离条件 1），验收桶样本 ≥5 且有效率 <65% 时，FAC_PREFER="验收=pa"
#     跳过 pa 选出健康替代 pb 并记录让路原因；免费 fa 有效率不达标同样让给健康订阅 pb；FAC_PICK_MODE=cost 与 priority=True 不拦
#     （负向核对：去掉 FAC_PREFER 的 eff_bad 守卫，因健康分都是 100，eff/free 两条都短路返回 pa/fa，必红）
D47="$T/pref47"; mkdir -p "$D47/h/engines" "$D47/r/_tmp/factory"
for e47 in pa pb; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$D47/h/engines/$e47"; done
printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$D47/h/engines/fa"
chmod +x "$D47/h/engines/"*
p47="$(FAC_HOME="$D47/h" FAC_PICK_MODE=efficiency FAC_ENGINES='pa pb' FAC_PREFER='验收=pa' python3 - "$H" "$D47" <<'PY47'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import health_score, quota
D = sys.argv[2]; root = D + "/r"; now = time.time(); fd = os.path.join(root, "_tmp", "factory")
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
# 10 小时前（在 24h 有效率窗内、6h 健康分窗外）：pa/fa 在 judge 桶各 2 胜 4 败（33.3% < 65%），6h 健康分仍 100
t0 = now - 10 * 3600
rows = []
for eng in ("pa", "fa"):
    for i in range(2):
        rows.append({"t": iso(t0 + i * 10), "job": "ok-%s-%d" % (eng, i), "engine": eng, "role": "验收", "rc": 0})
    for i in range(4):
        rows.append({"t": iso(t0 + 100 + i * 10), "job": "bad-%s-%d" % (eng, i), "engine": eng,
                     "role": "验收", "rc": 1, "fail_kind": "worker"})
with open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8") as f:
    f.write("\n".join(json.dumps(x) for x in rows) + "\n")
rep = health_score.report(root=root, engines=["pa", "pb", "fa"], now=now)
print("scores", rep["pa"]["score"], rep["pb"]["score"], rep["fa"]["score"])
r = quota.select_engine(root, "验收")
err_s = " ".join(r.get("stderr") or [])
print("eff", repr(r.get("engine")), "pa 验收有效率" in err_s and "低于 65% 底线" in err_s and "先不选：让别家" in err_s)
# 免费 fa 有效率不达标，在 efficiency 模式下同样让给健康订阅 pb
os.environ["FAC_ENGINES"] = "fa pb"
os.environ["FAC_PREFER"] = "验收=fa"
rf = quota.select_engine(root, "验收")
err_f = " ".join(rf.get("stderr") or [])
print("free", repr(rf.get("engine")), "fa 验收有效率" in err_f and "先不选：让别家" in err_f)
# cost 模式不按分角色有效率拦截，恢复选 pa
os.environ["FAC_ENGINES"] = "pa pb"
os.environ["FAC_PREFER"] = "验收=pa"
os.environ["FAC_PICK_MODE"] = "cost"
print("cost", repr(quota.select_engine(root, "验收").get("engine")))
# priority=True 紧急单照旧选 pa
os.environ["FAC_PICK_MODE"] = "efficiency"
print("prio", repr(quota.select_engine(root, "验收", priority=True).get("engine")))
PY47
)"; a=$?
has "$p47" 'scores 100.0 100.0 100.0' && has "$p47" "eff 'pb' True" && has "$p47" "free 'pb' True" \
  && has "$p47" "cost 'pa'" && has "$p47" "prio 'pa'"; b=$?
rm -rf "$D47"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--47 a=$a b=$b--"; echo "$p47"; }
ok "FAC_PREFER 分角色有效率守卫：6h 健康分均为 100 时，efficiency 模式下 judge 桶有效率跌破 65%（样本 ≥5）跳过 pa/fa 选 pb 并记让路原因；cost 模式与紧急单不拦 $a$b" $r

# 49. FAC_PREFER 反向与兜底保护：FAC_DYN_PICK=off 100% 恢复原静态 FAC_PREFER；
#     其他候选冷却不可用（仅剩它一家）或所有其他候选同样劣化时，照常兜底选出可用引擎、绝不空派
#     （负向核对：守卫不看 health_score.enabled()，dynoff 选成 pb，红；无健康替代也强制让开或清空，alone/allbad 变空，红）
D48="$T/pref48"; mkdir -p "$D48/h/engines" "$D48/h/cooldown" "$D48/r/_tmp/factory"
for e48 in pa pb; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$D48/h/engines/$e48"; done
chmod +x "$D48/h/engines/"*
p48="$(FAC_HOME="$D48/h" FAC_ENGINES='pa pb' FAC_PREFER='作者=pa' python3 - "$H" "$D48" <<'PY48'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import quota
D = sys.argv[2]; root = D + "/r"; home = os.environ["FAC_HOME"]; now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = os.path.join(root, "_tmp", "factory", "cost.jsonl")
def write_rows(rows):
    with open(cost, "w", encoding="utf-8") as f:
        f.write("\n".join(json.dumps(x) for x in rows) + "\n")
pa_bad = [{"t": iso(now - 300), "job": "aok", "engine": "pa", "role": "作者", "rc": 0}] + [
    {"t": iso(now - 290 + i), "job": "ab%d" % i, "engine": "pa", "role": "作者", "rc": 1, "fail_kind": "worker"}
    for i in range(5)
]
write_rows(pa_bad)
# 动态开启：让给健康的 pb
print("dynon", repr(quota.select_engine(root, "作者").get("engine")))
# FAC_DYN_PICK=off：100% 退回原静态 FAC_PREFER，选 pa 且无健康分/有效率让路文案
os.environ["FAC_DYN_PICK"] = "off"
roff = quota.select_engine(root, "作者")
print("dynoff", repr(roff.get("engine")), "让别家" in " ".join(roff.get("stderr") or []))
os.environ.pop("FAC_DYN_PICK", None)
# 其他候选冷却不可用（仅剩 pa）：照常兜底选 pa，不空派
open(os.path.join(home, "cooldown", "pb"), "w", encoding="utf-8").write("%d 额度用完\n" % int(now + 900))
ralone = quota.select_engine(root, "作者")
print("alone", repr(ralone.get("engine")), "FAC_PREFER" in (ralone.get("note") or ""))
os.remove(os.path.join(home, "cooldown", "pb"))
# 所有其他候选也同样劣化（pb 同样 1 胜 5 败）：照常兜底选 pa，不空派
pb_bad = [{"t": iso(now - 200), "job": "bok", "engine": "pb", "role": "作者", "rc": 0}] + [
    {"t": iso(now - 190 + i), "job": "bb%d" % i, "engine": "pb", "role": "作者", "rc": 1, "fail_kind": "worker"}
    for i in range(5)
]
write_rows(pa_bad + pb_bad)
rall = quota.select_engine(root, "作者")
print("allbad", repr(rall.get("engine")), "FAC_PREFER" in (rall.get("note") or ""))
PY48
)"; a=$?
has "$p48" "dynon 'pb'" && has "$p48" "dynoff 'pa' False" && has "$p48" "alone 'pa' True" && has "$p48" "allbad 'pa' True"; b=$?
rm -rf "$D48"
[ "$a$b" = 00 ]; r=$?; [ $r = 0 ] || { echo "--48 a=$a b=$b--"; echo "$p48"; }
ok "FAC_PREFER 反向与兜底保护：FAC_DYN_PICK=off 恢复静态选 pa 且无让路文案；别家冷却或全劣化时照常兜底选出 pa、绝不空派 $a$b" $r

# 49. #200 审验任务点名了作者家的引擎（带理由）又免费做砸：作者那几家是硬排除——异族都在长冷却（≥30m）时也不退回作者家，
#     返回空串让泵等冷却，绝不产生“换工人：点名 pi-beam，换成 pi2/zcode”；异族有一家能用就派它；没点名引擎的长冷却同家回退照旧（第 25 条那条路）
#     named 报的是“选中的、换工人记录里的 to 落没落在作者家”。异族全长冷却时 select_engine 会放宽放一家还在冷却的异族，这里不当它可用：返回空串，泵等最早恢复的那家
#     （负向核对：choose_engine 把作者家只当 avoid= 软偏好传给 pick_engine（不并进硬排除），named 两个都变 True，红；
#       没点名的不再先走显式回退，unnamed_ok 变 False，红；不拦放宽出来的冷却异族，端到端 r49 变 1，红；泵真起了作者家，r49 变 1，红）
D49="$T/jud200"; DH49="$D49/h"; DR49="$D49/r"
mkdir -p "$DH49/engines" "$DH49/cooldown" "$DR49/_tmp/factory/p200"
mk49() { { printf '#!/usr/bin/env bash\n%s\necho 0 > "$3/rc"\n' "$2"; } > "$DH49/engines/$1"; }
mk49 pi-beam '# 同一家：pi
# 收费：免费'
mk49 pi2 '# 同一家：pi'; mk49 zcode ''; mk49 devin ''; mk49 pi-subq '# 同一家：pisubq'
chmod +x "$DH49/engines/"*
echo pi-beam > "$DR49/_tmp/factory/p200/free-failed"
j49="$(FAC_HOME="$DH49" FAC_ENGINES='pi-beam pi2 zcode devin pi-subq' python3 - "$H" "$DR49" <<'PY49'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import pump, places
root = sys.argv[2]; now = time.time(); cd = os.path.join(os.environ["FAC_HOME"], "cooldown")
def cool(names, sec):
    for n in names:
        with open(os.path.join(cd, n), "w", encoding="utf-8") as f:
            f.write("%d 额度用完\n" % int(now + sec))
def spec(engine, reason):
    return {"role": "验收", "type": "验收", "engine": engine, "engine_reason": reason, "author": "pi2 zcode", "brief": ""}
cool(["devin", "pi-subq"], 3600)
s = spec("pi-beam", "免费档额度宽")
eng = pump.choose_engine(root, "p200-验收", s, {})
print("named", places.family(eng) in ("pi", "zcode") if eng else False, places.family((s.get("_named_switch") or {}).get("to") or "") in ("pi", "zcode"))
s = spec("", "")
eng2 = pump.choose_engine(root, "p200-验收", s, {})
print("unnamed_ok", bool(eng2) and places.family(eng2) in ("pi", "zcode"), s.get("_named_switch") is None)
cool(["devin"], 300)
s = spec("pi-beam", "免费档额度宽")
print("short", repr(pump.choose_engine(root, "p200-验收", s, {})))
os.remove(os.path.join(cd, "devin"))
s = spec("pi-beam", "免费档额度宽")
eng3 = pump.choose_engine(root, "p200-验收", s, {})
sw = s.get("_named_switch") or {}
print("avail", repr(eng3), sw.get("named"), sw.get("to"))
PY49
)"; a=$?
has "$j49" "named False False" && has "$j49" "unnamed_ok True True" && has "$j49" "short ''" && has "$j49" "avail 'devin' pi-beam devin"; b=$?
rm -rf "$D49"
# 端到端：泵 --step 派这件验收时作者家的谁都不起（没有 accept.tsv、walk.log 新增部分没有“就是作者”），任务书留在队列里等冷却。
# 引擎名避开夹具自带的：p2beam/p2two 同家 pi（p2beam 免费）、p2zc 自成一家、p2devin 自成一家、p2sub 同家 pisubq
for e49 in p2beam p2two p2zc p2devin p2sub; do cp "$EN/engb" "$EN/$e49"; chmod +x "$EN/$e49"; done
{ sed -n '1p' "$EN/engb"; printf '# 同一家：pi\n# 收费：免费\n'; sed '1d' "$EN/engb"; } > "$T/p2beam"; cp "$T/p2beam" "$EN/p2beam"
{ sed -n '1p' "$EN/engb"; printf '# 同一家：pi\n'; sed '1d' "$EN/engb"; } > "$EN/p2two"
{ sed -n '1p' "$EN/engb"; printf '# 同一家：pisubq\n'; sed '1d' "$EN/engb"; } > "$EN/p2sub"
chmod +x "$EN/"p2*
bash "$F" wt j200 >/dev/null 2>&1; echo j200 > _tmp/wt-j200/change; git -C _tmp/wt-j200 add change; git -C _tmp/wt-j200 commit -qm j200
mkdir -p _tmp/factory/j200 _tmp/factory/j200-验收; echo p2beam > _tmp/factory/j200/free-failed
cat > _tmp/factory/j200-验收/brief.md <<'E49'
角色：验收
作者工作树：_tmp/wt-j200
改动作者：p2two p2zc
引擎：p2beam 免费档额度宽
资源：cpu=0.1 mem=0.1
需要：无界面
时限：2 分钟

# 验
## 照样要能用的
没有收紧
E49
FAC_ENGINES='p2beam p2two p2zc p2devin p2sub' outside bash "$F" add j200-验收 > "$T/j200add" 2>&1; a0=$?
mkdir -p "$CF/cooldown"; echo "$(( $(date +%s)+3600 )) 额度用完" > "$CF/cooldown/p2devin"; echo "$(( $(date +%s)+3600 )) 额度用完" > "$CF/cooldown/p2sub"
n49="$(wc -l < "$T/walk.log" 2>/dev/null || echo 0)"
pstep FAC_ENGINES='p2beam p2two p2zc p2devin p2sub' FAKE_VERDICT=VERIFIED
tail -n +$((n49 + 1)) "$T/walk.log" > "$T/j200tail"
[ ! -e _tmp/factory/j200-验收/accept.tsv ] && ! has "$(cat "$T/j200tail")" '就是作者' && ! has "$(cat "$T/j200tail")" '换成 p2' && [ -f .factory/queue/j200-验收/brief.md ]; e49=$?
[ "$a0" = 0 ] && [ "$e49" = 0 ]; r49=$?
[ "$r49" = 0 ] || { echo "--49 a0=$a0 e49=$e49 add=$(cat "$T/j200add") tail=$(tail -5 "$T/j200tail")--"; }
rm -f "$CF/cooldown/p2devin" "$CF/cooldown/p2sub"; clnq
rm -rf _tmp/factory/j200 _tmp/factory/j200-验收 _tmp/wt-j200 _tmp/wt-acc-j200-验收 "$T/p2beam"
git worktree remove --force _tmp/wt-j200 2>/dev/null; git branch -qD factory/j200 2>/dev/null; git branch -qD "acc/j200-验收" 2>/dev/null
rm -f "$EN/p2beam" "$EN/p2two" "$EN/p2zc" "$EN/p2devin" "$EN/p2sub"
[ "$a$b" = 00 ] || echo "--49 a=$a b=$b--"
ok "#200 审验点名作者家又免费做砸：作者家硬排除，异族长冷却也不退回作者家、返回空等冷却、不带“换工人”记录；有异族可用就派异族；没点名的长冷却同家回退照旧；泵 --step 不起作者家、任务书留队 $a$b$r49" $(( a | b | r49 ))

# 50. FAC_CROSS_FAMILY=prefer（缺省）：异族短冷却、95% 短重置、并发满 capped、近限流 near、试跑锁 trial 时
#     0 秒回退健康同家并带 PREFER_FALLBACK_NOTE，has_alternative 同返回；任一异族恢复立即优先选异族；
#     no_single_fallback=True 禁回退；项目 .factory/config 写 strict 生效、非法值安全回退 prefer；环境变量压过项目配置；
#     places.key_class 归类 FAC_CROSS_FAMILY=project、FAC_CROSS_FAMILY_FALLBACK=machine
#     （负向核对：select_engine 不看 prefer 直接返回空等冷却，short/q95short/capped/near/trial 红；
#       has_alternative 仍按旧 strict 条件拦同家，shortalt 变空，红；recover 仍弹同家，red；
#       no_single_fallback 不回退被忽略，nofb 变 ja，红；非法值当 strict，projbad 变空，红）
D50="$T/cfprefer50"; DH50="$D50/h"; DR50="$D50/r"
mkdir -p "$DH50/engines" "$DH50/cooldown" "$DH50/quota" "$DH50/near-limit" "$DH50/leases" "$DR50/_tmp/factory"
for e50 in ja jb jc; do printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$DH50/engines/$e50"; done
chmod +x "$DH50/engines/"*
cf50="$(FAC_HOME="$DH50" python3 - "$H" "$D50" <<'PY50'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import places, quota, enginefault
D = sys.argv[2]; root = os.path.join(D, "r"); home = os.environ["FAC_HOME"]
now = time.time()
cd = os.path.join(home, "cooldown"); qd = os.path.join(home, "quota")
nl = os.path.join(home, "near-limit"); ld = os.path.join(home, "leases")
os.environ["FAC_ENGINES"] = "ja jb jc"
os.environ.pop("FAC_CROSS_FAMILY", None)
os.environ.pop("FAC_AUTHOR", None)
brief = os.path.join(D, "brief.md")
open(brief, "w", encoding="utf-8").write("角色：验收\n改动作者：ja\n\n# 验\n")
os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
cfgp = os.path.join(root, ".factory", "config")

def clean():
    for n in ("jb", "jc"):
        for p in (os.path.join(cd, n), os.path.join(nl, n), os.path.join(qd, n + ".json"),
                  os.path.join(ld, "l-" + n + ".json")):
            try: os.remove(p)
            except OSError: pass
    for fam in ("jb", "jc"):
        try: os.remove(os.path.join(home, "engine-faults", fam + ".json"))
        except OSError: pass
    for k in ("FAC_CAP_JB", "FAC_CAP_JC"):
        os.environ.pop(k, None)
    try: os.remove(cfgp)
    except OSError: pass

def cool(names, sec):
    for n in names:
        open(os.path.join(cd, n), "w", encoding="utf-8").write("%d 额度用完\n" % int(now + sec))

def putq(names, sec):
    iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now + sec))
    for n in names:
        open(os.path.join(qd, n + ".json"), "w", encoding="utf-8").write(json.dumps(
            {"plan": "p", "windows": [{"name": "5小时", "used_pct": 95.0, "resets_at": iso}]}))

def pick(role="验收", **kw):
    return quota.select_engine(root, role, authors=["ja"], **kw)

def line(label, r):
    print(label, repr(r.get("engine")), quota.PREFER_FALLBACK_NOTE in (r.get("note") or ""), bool(r.get("until")))

clean()
print("keys", places.key_class("FAC_CROSS_FAMILY"), places.key_class("FAC_CROSS_FAMILY_FALLBACK"), quota.cross_family_mode())
cool(["jb", "jc"], 300); line("short", pick())
print("shortalt", repr(quota.has_alternative(root, "验收", "jb", brief=brief)))
clean()
putq(["jb", "jc"], 300); line("q95short", pick())
clean()
os.environ["FAC_CAP_JB"] = "1"; os.environ["FAC_CAP_JC"] = "1"
for n in ("jb", "jc"):
    open(os.path.join(ld, "l-" + n + ".json"), "w", encoding="utf-8").write(json.dumps(
        {"engine": n, "kind": "worker", "held": "自检", "place_type": "local"}))
line("capped", pick())
clean()
for n in ("jb", "jc"):
    open(os.path.join(nl, n), "w", encoding="utf-8").write("%f\n" % now)
line("near", pick())
clean()
for n in ("jb", "jc"):
    st = enginefault.default_state(n)
    st.update({"strikes": 1, "until": 0, "trial": {"job": "other", "engine": n, "root": root, "started": now}})
    enginefault.write_state(n, st)
line("trial", pick())
clean()
cool(["jb"], 300)
r = pick()
print("oneup", repr(r.get("engine")), quota.PREFER_FALLBACK_NOTE in (r.get("note") or ""))
clean()
r = pick()
print("recover", r.get("engine") in ("jb", "jc"), quota.PREFER_FALLBACK_NOTE in (r.get("note") or ""))
cool(["jb", "jc"], 300)
r = pick(no_single_fallback=True)
print("nofb", repr(r.get("engine")), bool(r.get("until")), quota.PREFER_FALLBACK_NOTE in (r.get("note") or ""))
open(cfgp, "w", encoding="utf-8").write("FAC_CROSS_FAMILY=strict\n")
print("projstrict", quota.cross_family_mode(root))
line("projstrictpick", pick())
open(cfgp, "w", encoding="utf-8").write("FAC_CROSS_FAMILY=whatever\n")
print("projbad", quota.cross_family_mode(root))
line("projbadpick", pick())
os.environ["FAC_CROSS_FAMILY"] = "prefer"
print("envover", quota.cross_family_mode(root))
line("envoverpick", pick())
for val, tag in (("严格", "cnstrict"), ("wait", "waitstrict"), ("等", "dengstrict"), ("STRICT", "upstrict"), ("nonsense", "badmode")):
    os.environ["FAC_CROSS_FAMILY"] = val
    print(tag, quota.cross_family_mode(root))
os.environ.pop("FAC_CROSS_FAMILY", None)
clean()
PY50
)"; a=$?
has "$cf50" 'keys project machine prefer' && has "$cf50" "short 'ja' True False" && has "$cf50" "shortalt 'ja'" \
  && has "$cf50" "q95short 'ja' True False" && has "$cf50" "capped 'ja' True False" && has "$cf50" "near 'ja' True False" \
  && has "$cf50" "trial 'ja' True False" && has "$cf50" "oneup 'jc' False" && has "$cf50" 'recover True False' \
  && has "$cf50" "nofb '' True False" && has "$cf50" 'projstrict strict' && has "$cf50" "projstrictpick '' False True" \
  && has "$cf50" 'projbad prefer' && has "$cf50" "projbadpick 'ja' True False" \
  && has "$cf50" 'envover prefer' && has "$cf50" "envoverpick 'ja' True False" \
  && has "$cf50" 'cnstrict strict' && has "$cf50" 'waitstrict strict' && has "$cf50" 'dengstrict strict' \
  && has "$cf50" 'upstrict strict' && has "$cf50" 'badmode prefer'; b=$?
[ "$a$b" = 00 ] || { echo "--50 a=$a b=$b--"; echo "$cf50"; }
ok "prefer 默认异族不可用即同家回退：短冷却/95%短重置/并发满/近限流/试跑锁均 0 秒回退带 PREFER 说明且 has_alternative 同返回，异族恢复立即优先异族，no_single_fallback 禁回退，项目 strict/非法值/环境变量优先级与配置键归类 $a$b" $(( a | b ))

# 51. pump 放置满即时回退（dispatch_one）：mock placement_check 异族返回 ok=False「devin 账号并发满了」、同家返回 ok=True：
#     默认 prefer 直接启动同家引擎且 spec["_cross_family_fallback"]=True，launch 环境变量含 FAC_CROSS_FAMILY_FALLBACK=1；
#     strict 下仍留队报「放不下：devin 账号并发满了」；placing.UI_ASK 绝不回退；launch 清掉泵环境残留、只按 spec 标记写入
#     （负向核对：dispatch_one 放置失败不回退，prefer 变 waiting、不启动 pi，红；strict 也回退，strict 变 launched，红；
#       UI_ASK 也回退，uiask 的 calls 多出 pi，红；launch 不清残留，residue 变 True，红）
D51="$T/cfpump51"
mkdir -p "$D51"
p51="$(python3 - "$H" "$D51" <<'PY51'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
D = sys.argv[2]; home = os.path.join(D, "h"); root = os.path.join(D, "r")
os.environ["FAC_HOME"] = home; os.environ["FAC_ENGINES"] = "devin pi"
os.environ.pop("FAC_CROSS_FAMILY", None); os.environ.pop("FAC_CROSS_FAMILY_FALLBACK", None)
os.makedirs(os.path.join(home, "engines"), exist_ok=True)
for e in ("devin", "pi"):
    p = os.path.join(home, "engines", e)
    open(p, "w", encoding="utf-8").write("#!/usr/bin/env bash\n# 收费：订阅\necho 0 > \"$3/rc\"\n")
    os.chmod(p, 0o755)
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
import pump, placing
pump.startmod.gate_job = lambda *a, **k: (True, "", "")
pump.flow.enabled = lambda *a, **k: False
pump.choose_engine = lambda *a, **k: "devin"
pump.wait_lease_registered = lambda *a, **k: True
pump.emit = lambda *a, **k: None
pump.placing.process_start = lambda pid: ""
orig_sub = pump.subprocess
captured = []
class FakeP:
    def __init__(self, argv, **kw):
        self.pid = 4242 + len(captured)
        captured.append({"argv": argv, "env": kw.get("env") or {}})
    def poll(self): return None
    def wait(self, *a, **k): return 0
class FakeSub:
    Popen = FakeP; run = orig_sub.run; TimeoutExpired = orig_sub.TimeoutExpired
    CalledProcessError = orig_sub.CalledProcessError; STDOUT = orig_sub.STDOUT; DEVNULL = orig_sub.DEVNULL
pump.subprocess = FakeSub

def mk_spec(name, role="验收", author="pi"):
    d = os.path.join(root, ".factory", "queue", name); os.makedirs(d, exist_ok=True)
    b = os.path.join(d, "brief.md")
    open(b, "w", encoding="utf-8").write("角色：验收\n改动作者：pi\n资源：cpu=0.1 mem=0.1\n需要：无界面\n时限：2 分钟\n\n# 验\n## 照样要能用的\n没有收紧\n")
    return {"name": name, "role": role, "brief": b, "text": open(b, encoding="utf-8").read(),
            "type": "验收", "type_written": True, "resource_written": True, "mtime": time.time(),
            "prio": 5, "errors": [], "author": author, "engine": ""}

def new_state():
    st = pump.load_state(root)
    for k in ("inflight", "rounds", "engine_bad", "engine_faults", "suspended", "quota_hold", "done_briefs", "author_done"):
        st[k] = {}
    return st

calls = []
def pc(r, job, eng, spec, extra=None, fair=False):
    calls.append(eng)
    if eng == "devin":
        return False, "devin 账号并发满了", None
    if eng == "pi":
        return True, "", {"name": "本机", "type": "local"}
    return False, "unknown", None
pump.placement_check = pc

os.environ["FAC_CROSS_FAMILY"] = "prefer"
os.makedirs(os.path.join(root, "_tmp", "wt-j50", ".git"), exist_ok=True)
spec = mk_spec("j50-验收"); st = new_state()
code, why = pump.dispatch_one(root, st, spec, {}, set(), set(), set(), False, None, 0)
print("prefer", code, spec.get("_engine"), spec.get("_cross_family_fallback") is True,
      (captured[-1]["env"].get("FAC_CROSS_FAMILY_FALLBACK") if captured else None) == "1",
      "devin" in calls and "pi" in calls)

os.environ["FAC_CROSS_FAMILY"] = "strict"; calls.clear(); capn = len(captured)
os.makedirs(os.path.join(root, "_tmp", "wt-j51", ".git"), exist_ok=True)
spec2 = mk_spec("j51-验收"); st2 = new_state()
code2, why2 = pump.dispatch_one(root, st2, spec2, {}, set(), set(), set(), False, None, 0)
print("strict", code2, why2 == "放不下：devin 账号并发满了", spec2.get("_engine"),
      bool(spec2.get("_cross_family_fallback")), len(captured) == capn, calls == ["devin"])

os.environ["FAC_CROSS_FAMILY"] = "prefer"; calls.clear(); capn = len(captured)
os.makedirs(os.path.join(root, "_tmp", "wt-j52", ".git"), exist_ok=True)
spec3 = mk_spec("j52-验收"); st3 = new_state()
def pc_ui(r, job, eng, spec, extra=None, fair=False):
    calls.append(eng)
    return False, "验收任务书必须写 界面验收 或 无界面。" + placing.UI_ASK, None
pump.placement_check = pc_ui
code3, why3 = pump.dispatch_one(root, st3, spec3, {}, set(), set(), set(), True, None, 0)
print("uiask", code3, why3.endswith(placing.UI_ASK), calls == ["devin"], len(captured) == capn,
      bool(spec3.get("_cross_family_fallback")))

pump.placement_check = pc
os.environ["FAC_CROSS_FAMILY_FALLBACK"] = "1"
os.makedirs(os.path.join(root, "_tmp", "wt-j53", ".git"), exist_ok=True)
spec4 = mk_spec("j53-验收"); spec4["_engine"] = "devin"
captured.clear(); st4 = new_state()
okl = pump.launch(root, "j53-验收", spec4, st4, {}, False)
print("residue", okl, "FAC_CROSS_FAMILY_FALLBACK" not in (captured[-1]["env"] if captured else {}))

os.makedirs(os.path.join(root, "_tmp", "wt-j54", ".git"), exist_ok=True)
spec5 = mk_spec("j54-验收"); spec5["_engine"] = "pi"; spec5["_cross_family_fallback"] = True
captured.clear(); st5 = new_state()
okl5 = pump.launch(root, "j54-验收", spec5, st5, {}, False)
print("flagged", okl5, (captured[-1]["env"] if captured else {}).get("FAC_CROSS_FAMILY_FALLBACK") == "1")
PY51
)"; a=$?
has "$p51" 'prefer launched pi True True True' && has "$p51" 'strict waiting True devin False True True' \
  && has "$p51" 'uiask waiting True True True False' && has "$p51" 'residue True True' && has "$p51" 'flagged True True'; b=$?
[ "$a$b" = 00 ] || { echo "--51 a=$a b=$b--"; echo "$p51"; }
ok "pump 放置满即时回退：prefer 下异族放不下立刻试同家并启动、spec 标记跨家回退且 launch 带 FAC_CROSS_FAMILY_FALLBACK=1，strict 留队报放不下，UI_ASK 绝不回退，launch 清残留 $a$b" $(( a | b ))

# 52. has_alternative 点名审验 vs 未点名（默认 prefer）：三独立家族 enga engb engc，作者 engc、engb 冷却 600 秒；
#     带理由点名 引擎：enga 自检 的验收任务书绝不回退作者 engc，返回空等 engb；未点名验收照常 0 秒回退健康同家 engc；
#     只写 引擎：enga 没写理由与 pump.parse_brief 同口径按未点名算，照常回退 engc；
#     清掉 engb 冷却后点名验收立即返回 engb；全池单家族 fam1/fam2（# 同一家：famA）点名 引擎：fam1 时姐妹 fam2 照常可用
#     （负向核对：撤掉 no_single_fallback=pinned_judge 后点名审验会误返作者 engc，pinned 变 'engc'，必红；
#       后置同家检查在 prefer 下不看 pinned_judge，点名审验也误返 engc，红；把裸 引擎：enga 也当点名，bare 变 ''，红）
D52="$T/altprefer52"; DH52="$D52/h"; DR52="$D52/r"
mkdir -p "$DH52/engines" "$DH52/cooldown" "$DH52/quota" "$DR52/_tmp/factory"
for e52 in enga engb engc; do printf '#!/usr/bin/env bash\necho 0 > "$3/rc"\n' > "$DH52/engines/$e52"; done
for e52 in fam1 fam2; do printf '#!/usr/bin/env bash\n# 同一家：famA\necho 0 > "$3/rc"\n' > "$DH52/engines/$e52"; done
chmod +x "$DH52/engines/"*
alt52="$(FAC_HOME="$DH52" python3 - "$H" "$D52" <<'PY52'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import quota
D = sys.argv[2]; root = os.path.join(D, "r"); home = os.environ["FAC_HOME"]
now = time.time()
os.environ.pop("FAC_CROSS_FAMILY", None)
os.environ.pop("FAC_AUTHOR", None)
cd = os.path.join(home, "cooldown")
pinned = os.path.join(D, "pinned.md")
unpinned = os.path.join(D, "unpinned.md")
bare = os.path.join(D, "bare.md")
single = os.path.join(D, "single.md")
open(pinned, "w", encoding="utf-8").write("角色：验收\n引擎：enga 自检\n改动作者：engc\n\n# 验\n")
open(unpinned, "w", encoding="utf-8").write("角色：验收\n改动作者：engc\n\n# 验\n")
open(bare, "w", encoding="utf-8").write("角色：验收\n引擎：enga\n改动作者：engc\n\n# 验\n")
open(single, "w", encoding="utf-8").write("角色：验收\n引擎：fam1 自检\n改动作者：fam1\n\n# 验\n")
os.environ["FAC_ENGINES"] = "enga engb engc"
open(os.path.join(cd, "engb"), "w", encoding="utf-8").write("%d 额度用完\n" % int(now + 600))
print("pinned", repr(quota.has_alternative(root, "验收", "enga", brief=pinned)))
print("unpinned", repr(quota.has_alternative(root, "验收", "enga", brief=unpinned)))
print("bare", repr(quota.has_alternative(root, "验收", "enga", brief=bare)))
os.remove(os.path.join(cd, "engb"))
print("recovered", repr(quota.has_alternative(root, "验收", "enga", brief=pinned)))
os.environ["FAC_ENGINES"] = "fam1 fam2"
print("single", repr(quota.has_alternative(root, "验收", "fam1", brief=single)))
PY52
)"; a=$?
has "$alt52" "pinned ''" && has "$alt52" "unpinned 'engc'" && has "$alt52" "bare 'engc'" && has "$alt52" "recovered 'engb'" && has "$alt52" "single 'fam2'"; b=$?
rm -rf "$D52"
[ "$a$b" = 00 ] || { echo "--52 a=$a b=$b--"; echo "$alt52"; }
ok "has_alternative 点名审验不回退作者家：默认 prefer 下三家族带理由点名 enga 遇 engb 冷却返回空（不弹作者 engc），未点名与裸 引擎：enga 照常回退 engc，engb 恢复即切 engb；单家族点名 fam1 姐妹 fam2 照常可用 $a$b" $(( a | b ))

# 53. 免费引擎同一 UTC 日累计限流达阈值（FAC_FREE_DAY_TRIP，缺省 2，非法值回退 2）后，efficiency 模式从 free_front 降入
#     free_bad 排到健康订阅之后；只有存在健康订阅 sub_healthy 时才降级，无健康订阅时仍可兜底选出免费；跨 UTC 日归零；
#     cost 模式不按此降级；quota.write_cooldown 写免费引擎时累加同一文件（<FAC_HOME>/free-streak/<eng>），付费不记，跨日重数；
#     FAC_FREE_DAY_TRIP 归机器级配置键，项目 .factory/config 不可写。
#     （负向核对：不看当日计数，two 仍选 f1，红；无健康订阅也把 f1 挪走，nosub 变空，红；write_cooldown 不记免费，wc2 仍 False，红；
#       阈值非法当 0 不放行，cfgbad 变 f1，红；项目能写 FAC_FREE_DAY_TRIP，key 变 project，红）
D53="$T/freeday53"; DH53="$D53/h"; DR53="$D53/r"
mkdir -p "$DH53/engines" "$DR53/_tmp/factory"
printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$DH53/engines/f1"
printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$DH53/engines/s1"
chmod +x "$DH53/engines/"*
fd53="$(FAC_HOME="$DH53" FAC_ENGINES='f1 s1' FAC_DYN_PICK=off python3 - "$H" "$D53" <<'PY53'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import places, quota
D = sys.argv[2]; root = os.path.join(D, "r"); home = os.environ["FAC_HOME"]
now = time.time()
path = os.path.join(home, "free-streak", "f1")
def put(day_offset, n):
    day = time.strftime("%Y-%m-%d", time.gmtime(now + day_offset * 86400))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w", encoding="utf-8").write("%s %d\n" % (day, n))
def pick():
    return quota.select_engine(root, "调研").get("engine")
print("key", places.key_class("FAC_FREE_DAY_TRIP"), places.project_key("FAC_FREE_DAY_TRIP"))
print("threshold", quota._free_day_trip_threshold())
put(0, 1); print("one", quota.free_day_tripped("f1", now), repr(pick()))
put(0, 2); print("two", quota.free_day_tripped("f1", now), repr(pick()))
put(-1, 5); print("yest", quota.free_day_tripped("f1", now), repr(pick()))
os.environ["FAC_FREE_DAY_TRIP"] = "1"; put(0, 1)
print("cfg1", quota._free_day_trip_threshold(), quota.free_day_tripped("f1", now), repr(pick()))
os.environ["FAC_FREE_DAY_TRIP"] = "3"; put(0, 2)
print("cfg3", quota._free_day_trip_threshold(), quota.free_day_tripped("f1", now), repr(pick()))
os.environ["FAC_FREE_DAY_TRIP"] = "0"; put(0, 2)
print("cfgbad", quota._free_day_trip_threshold(), quota.free_day_tripped("f1", now), repr(pick()))
os.environ["FAC_FREE_DAY_TRIP"] = "maybe"; put(0, 2)
print("cfgbad2", quota._free_day_trip_threshold(), quota.free_day_tripped("f1", now), repr(pick()))
os.environ.pop("FAC_FREE_DAY_TRIP", None)
put(0, 2); os.environ["FAC_PICK_MODE"] = "cost"
print("cost", repr(pick()))
os.environ.pop("FAC_PICK_MODE", None)
qd = os.path.join(home, "quota"); os.makedirs(qd, exist_ok=True)
iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now + 300))
open(os.path.join(qd, "s1.json"), "w", encoding="utf-8").write(json.dumps(
    {"plan": "p", "windows": [{"name": "5小时", "used_pct": 96.0, "resets_at": iso}]}))
put(0, 2)
print("nosub", quota.free_day_tripped("f1", now), repr(pick()))
os.remove(os.path.join(qd, "s1.json"))
try: os.remove(path)
except OSError: pass
quota.write_cooldown("f1", now + 60, "额度用完")
parts = open(path, encoding="utf-8").read().split()
print("wc1", quota._free_day_count("f1", now), len(parts) == 3 and parts[0] == time.strftime("%Y-%m-%d", time.gmtime(now)) and parts[2] == str(int(now + 60)))
quota.write_cooldown("f1", now + 60, "额度用完")
print("wc2", quota.free_day_tripped("f1", now))
quota.write_cooldown("s1", now + 60, "额度用完")
print("paid", os.path.exists(os.path.join(home, "free-streak", "s1")), quota.free_day_tripped("s1", now))
put(-1, 2); quota.write_cooldown("f1", now + 60, "额度用完")
print("wcday", quota._free_day_count("f1", now))
PY53
)"; a=$?
has "$fd53" 'key machine False' && has "$fd53" 'threshold 2' \
  && has "$fd53" "one False 'f1'" && has "$fd53" "two True 's1'" && has "$fd53" "yest False 'f1'" \
  && has "$fd53" "cfg1 1 True 's1'" && has "$fd53" "cfg3 3 False 'f1'" \
  && has "$fd53" "cfgbad 2 True 's1'" && has "$fd53" "cfgbad2 2 True 's1'" \
  && has "$fd53" "cost 'f1'" && has "$fd53" "nosub True 'f1'" \
  && has "$fd53" 'wc1 1 True' && has "$fd53" 'wc2 True' && has "$fd53" 'paid False False' \
  && has "$fd53" 'wcday 1'; b=$?
[ "$a$b" = 00 ] || { echo "--53 a=$a b=$b--"; echo "$fd53"; }
ok "免费引擎同日累计限流降级：默认 2 次/日（FAC_FREE_DAY_TRIP 可配，非法值回退 2）达阈值且存在健康订阅时从 free_front 沉到 free_bad 让给订阅，无健康订阅/跨日/cost 模式照旧可选；write_cooldown 对免费引擎累加同一 free-streak 文件、付费不记、跨日重数；配置键归机器级 $a$b" $(( a | b ))

# 54. 非空非法 FAC_CROSS_FAMILY=maybe：回退 prefer，stderr 提示一次（同值同进程不重复），stdout 干净；
#     strict/空串不告警。
#     （负向核对：非法值不提示 stderr 为空红；每次调用都打，wc 变 2 红；告警打到 stdout，cf54 多出字红）
D54="$T/cf54"; mkdir -p "$D54"
cf54="$(FAC_HOME="$D54/h" FAC_CROSS_FAMILY=maybe python3 - "$H" 2>"$D54/err" <<'PY54'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
print("maybe", quota.cross_family_mode())
print("again", quota.cross_family_mode())
os.environ["FAC_CROSS_FAMILY"] = "strict"
print("strict", quota.cross_family_mode())
os.environ["FAC_CROSS_FAMILY"] = ""
print("empty", quota.cross_family_mode())
PY54
)"; a=$?
err54="$(cat "$D54/err")"
[ "$(wc -l < "$D54/err" | tr -d " ")" = 1 ] && has "$err54" 'FAC_CROSS_FAMILY' && has "$err54" 'maybe' && has "$err54" 'prefer' \
  && [ "$cf54" = "$(printf 'maybe prefer\nagain prefer\nstrict strict\nempty prefer')" ]; b=$?
rm -rf "$D53" "$D54"
[ "$a$b" = 00 ] || { echo "--54 a=$a b=$b-- err=[$err54] out=[$cf54]"; }
ok "非法 FAC_CROSS_FAMILY 告警：非空非法值 maybe 回退 prefer 并在 stderr 提示一次（同值同进程去重），strict/空串不告警，stdout 保持干净 $a$b" $(( a | b ))

# 55. 其他免费引擎经 fac 直接写 $CFG/cooldown/<eng>（不调 quota.write_cooldown）：检查/选人路径幂等同步 free-streak/<eng> 3 列计数
#     （第 1 个未来 until 记 1、同 until 重复读不双计、冷却过后第 2 个不同 until 记 2 达阈值 True），
#     select_engine 把达阈值的 freeother 降居健康订阅 s1 之后；老 2 列 YYYY-MM-DD <count> 兼容，跨 UTC 日从 1 重新数。
#     （负向核对：free_day_tripped 不调同步，second 仍 False 红；同 until 每次都 +1，same 变 2 红；select_engine 不看当日计数仍选 freeother，红）
D55="$T/freeother55"; DH55="$D55/h"; DR55="$D55/r"
mkdir -p "$DH55/engines" "$DR55/_tmp/factory"
printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$DH55/engines/freeother"
printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$DH55/engines/s1"
chmod +x "$DH55/engines/"*
fo55="$(FAC_HOME="$DH55" FAC_ENGINES='freeother s1' FAC_DYN_PICK=off python3 - "$H" "$D55" <<'PY55'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import quota
D = sys.argv[2]; root = os.path.join(D, "r"); home = os.environ["FAC_HOME"]
now = time.time()
cd = os.path.join(home, "cooldown"); os.makedirs(cd, exist_ok=True)
path = os.path.join(home, "free-streak", "freeother")
def fac_write(until):
    open(os.path.join(cd, "freeother"), "w", encoding="utf-8").write("%d 额度用完\n" % int(until))
def parts():
    return open(path, encoding="utf-8").read().split()
day = time.strftime("%Y-%m-%d", time.gmtime(now))
u1 = int(now) + 600
fac_write(u1)
print("first", quota.free_day_tripped("freeother", now), quota._free_day_count("freeother", now), parts() == [day, "1", str(u1)])
print("same", quota.free_day_tripped("freeother", now), quota._free_day_count("freeother", now), parts() == [day, "1", str(u1)])
now2 = now + 1
u2 = int(now2) + 1200
fac_write(u2)
print("second", quota.free_day_tripped("freeother", now2), quota._free_day_count("freeother", now2), parts() == [day, "2", str(u2)])
os.remove(os.path.join(cd, "freeother"))
print("select", quota.select_engine(root, "调研").get("engine"))
print("still", quota.free_day_tripped("freeother", now2))
yday = time.strftime("%Y-%m-%d", time.gmtime(now2 - 86400))
open(path, "w", encoding="utf-8").write("%s 5\n" % yday)
u3 = int(now2) + 1800
fac_write(u3)
print("old2", quota.free_day_tripped("freeother", now2), quota._free_day_count("freeother", now2), parts() == [day, "1", str(u3)])
PY55
)"; a=$?
has "$fo55" 'first False 1 True' && has "$fo55" 'same False 1 True' \
  && has "$fo55" 'second True 2 True' && has "$fo55" 'select s1' && has "$fo55" 'still True' \
  && has "$fo55" 'old2 False 1 True'; b=$?
rm -rf "$D55"
[ "$a$b" = 00 ] || { echo "--55 a=$a b=$b--"; echo "$fo55"; }
ok "其他免费引擎 fac 直接落盘 cooldown：free_day_tripped/select_engine 幂等同步 free-streak 3 列（同 until 不双计、第 2 个 until 达阈值降居健康订阅、老 2 列兼容跨日重数） $a$b" $(( a | b ))

# 55b. v016 试跑运行时 T07：免费引擎的冷却原因不是额度限流时，不涨 free-streak（当日限流计数），落盘和读到两条路一个口径
#     ① enginefault.record_failure 真写 cooldown/<家>（「<kind>：<详情>」，kind 取 enginefault.FAULT_KINDS 全集：下架/登录失效/上游故障/起不来/timeout_zero）
#        → 检查/选人路径同步 free-streak 时不计数（free_day_tripped 仍 False、计数 0）
#     ② quota.write_cooldown 给免费引擎写同样的原因（探测 quota95 回写旧原因那条路）→ 只记 last_until 不计数，之后再读到同一份也不补计
#     ③ 真的额度限流照涨：原因里带时间戳（…1734983402）的额度用完也记 1——402 按整词认，不被当成非额度；手动/手动冷却不数
#     （负向核对：_sync_free_cooldown_streak 去掉原因判断，①里每行变 True 1，红；原因判断退回裸子串标记表、不认 enginefault 前缀，
#       登录失效/起不来/下架 行变 False 1，红；write_cooldown 去掉原因判断无条件累加，wc 变 1 True 1 2，红；
#       402 退回裸子串，ts 行变 False 0，红；额度用完也不数，wc 末位变 0、ts 仍 0，红）
D55B="$T/freenonquota55b"; DH55B="$D55B/h"
mkdir -p "$DH55B/engines"
printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$DH55B/engines/fr"
printf '#!/usr/bin/env bash\n# 收费：订阅\necho 0 > "$3/rc"\n' > "$DH55B/engines/s1"
chmod +x "$DH55B/engines/"*
fn55b="$(FAC_HOME="$DH55B" FAC_ENGINES='fr s1' FAC_DYN_PICK=off python3 - "$H" <<'PY55B'
import os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts"); import enginefault, quota
home = os.environ["FAC_HOME"]; now = time.time()
cd = os.path.join(home, "cooldown"); os.makedirs(cd, exist_ok=True)
def cnt(): return quota._free_day_count("fr", now)
def reset():
    for p in (os.path.join(home, "free-streak", "fr"), os.path.join(cd, "fr")):
        try: os.remove(p)
        except OSError: pass
    enginefault.write_state("fr", enginefault.default_state("fr"))
def reason():
    return open(os.path.join(cd, "fr"), encoding="utf-8").read().split(" ", 1)[1].strip()
print("kinds", sorted(enginefault.FAULT_KINDS) == sorted(("下架", "登录失效", "上游故障", "起不来", "timeout_zero")),
      all(k + "：" in quota._FAULT_KIND_PREFIXES for k in enginefault.FAULT_KINDS))
for kind, detail in (("下架", " CLI 已下架"), ("登录失效", "401 Unauthorized"), ("上游故障", "HTTP 402 wallet_required at 1734983402"),
                     ("起不来", "exit 127 command not found")):
    reset()
    enginefault.record_failure("fr", "fr", "j1", kind, detail); enginefault.record_failure("fr", "fr", "j2", kind, detail)
    print(kind, reason().startswith(kind + "："), quota.free_day_tripped("fr", now), cnt())
reset()
for j in ("tz1", "tz2", "tz3"): enginefault.record_failure("fr", "fr", j, "timeout_zero", "零产出")
print("timeout_zero", reason().startswith("timeout_zero："), quota.free_day_tripped("fr", now), cnt())
reset()
quota.write_cooldown("fr", int(now) + 600, "上游故障：HTTP 402 wallet_required")
w1 = (cnt(), quota.free_day_tripped("fr", now))
quota.write_cooldown("fr", int(now) + 700, "timeout_zero：连续超时零产出暂避")
w2 = cnt()
quota.write_cooldown("fr", int(now) + 800, "手动维护")
w3 = cnt()
quota.write_cooldown("fr", int(now) + 900, "额度用完")
w4 = cnt()
print("wc", w1[0], w1[1], w2, w3, w4)
reset()
quota.write_cooldown("fr", int(now) + 900, "额度用完，1734983402 后恢复")
print("wcts", quota._free_day_count("fr", now), quota.free_day_tripped("fr", now))
reset()
open(os.path.join(cd, "fr"), "w", encoding="utf-8").write("%d 额度用完，1734983402 后恢复\n" % int(now + 900))
print("ts", quota._free_day_count("fr", now), quota.free_day_tripped("fr", now), quota._free_day_count("fr", now))
PY55B
)"; a=$?
has "$fn55b" 'kinds True True' && has "$fn55b" '下架 True False 0' && has "$fn55b" '登录失效 True False 0' \
  && has "$fn55b" '上游故障 True False 0' && has "$fn55b" '起不来 True False 0' && has "$fn55b" 'timeout_zero True False 0' \
  && has "$fn55b" 'wc 0 False 0 0 1' && has "$fn55b" 'wcts 1 False' && has "$fn55b" 'ts 0 False 1'; b=$?
rm -rf "$D55B"
[ "$a$b" = 00 ] || { echo "--55b a=$a b=$b--"; echo "$fn55b"; }
ok "v016 T07 非额度冷却不涨免费日计数：enginefault 真写的下架/登录失效/上游故障/起不来/timeout_zero 冷却和 write_cooldown 写的同类原因都不计 free-streak（两条路同一口径），额度用完照涨；402 按整词认，原因带时间戳的额度用完照计 $a$b" $(( a | b ))

# 56. #188 第二阶段：同角色净耗时平手裁决（role_speed_tiebreak）与 (engine, host) 单点场所故障避让（place_fault_avoid）
#     - 仅同一角色（作者/审查/验收）近 24h rc==0 样本的 max(0, wall_s - queued_s) 中位数；样本 <5 中性；
#       同档平手时净耗时快者胜出，但健康分差 >=8 时高分者先、绝不靠速度反超；3 家同档（100/500s、95/100s、91.4/50s）
#       锚定高分带严格传递，91.4 绝不排到 100 前；FAC_DYN_PICK=off 全中性。
#     - 同一 (engine, host) 近 6h 连续 >=2 次真实落盘非额度故障（env/engine_fault，兼容 auth/crash）且该引擎在其他场所正常时
#       只避让这处故障机，不连坐另一台健康机；quota/worker 故障不触发；host 按 target_label 口径（local / type:name）并兼容裸名；
#       自命名 local 与插件场所经 fac plan / placing.place 真实避让；FAC_DYN_WINDOW_S=3600 时 2 小时前连续故障仍避让；
#       所有候选均命中时优雅回退不堵死；base_context 复用健康快照。
#     （负向核对：去掉速度平手排序，tie_pick 变 aslow 红；去掉健康分差 >=8 守卫，health_pick 变 zfast 红；
#       把 <5 样本也算有效，neutral_pick 变 zfast 红；同档用非传递两两比较，band3 选到 ceng 红；
#       只用字面 auth/crash，真实 env/engine_fault 的 avoid 红；仍传 ev["name"]，自命名 local/插件 fac plan 避让红；
#       6h 窗口仍取 runs，window6h 红；FAC_DYN_PICK=off 仍避让，off_place_pick 变 loc1 红；
#       不按 (engine, host) 避让，place_pick 变 loc1 红；全部命中时直接清空候选，fallback_pick 变 False 红）
D56="$T/speedplace56"; DH56="$D56/h"; DR56="$D56/r"
mkdir -p "$DH56/engines" "$DR56/_tmp/factory/jobp" "$DH56/ext/places/zcode"
for e56 in aslow zfast afew engx aeng beng ceng; do printf '#!/usr/bin/env bash\n# 收费：免费\necho 0 > "$3/rc"\n' > "$DH56/engines/$e56"; done
chmod +x "$DH56/engines/"*
printf 'loc1 local -\nbox1 zcode sess-1\n' > "$DH56/places"
printf 'repo=code-to-zcode\norder.light=1\n' > "$DH56/ext/places/zcode/meta"
cat > "$DH56/ext/places/zcode/driver" <<'E56D'
#!/usr/bin/env bash
case "${1:-}" in
  probe) echo "FACPROBE1 type=zcode os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.engx=yes" ;;
esac
exit 0
E56D
chmod +x "$DH56/ext/places/zcode/driver"
printf 'code-to-zcode=yes\n' > "$DH56/policy"
printf 'engx zcode 自动\n' > "$DH56/migrate"
printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n\n# 查\n' > "$DR56/_tmp/factory/jobp/brief.md"
git -C "$DR56" init -q
sp56="$(FAC_HOME="$DH56" FAC_ENGINES='aslow zfast' python3 - "$H" "$D56" <<'PY56'
import json, os, subprocess, sys, time
H, D = sys.argv[1], sys.argv[2]
sys.path.insert(0, H + "/scripts")
import health_score, quota, placing
root = os.path.join(D, "r"); fd = os.path.join(root, "_tmp", "factory")
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def write(rows):
    with open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
def row(eng, role="作者", rc=0, wall=100, queued=0, t=None, fk="", host="hosta", i=0):
    d = {"t": iso(now - 5000 + i if t is None else t), "job": "sp%d-%d" % (i, int(t or 0)),
         "engine": eng, "role": role, "rc": rc, "wall_s": wall, "queued_s": queued, "host": host}
    if fk: d["fail_kind"] = fk
    return d
# 同角色净耗时中位数：queued 要扣掉、负值归零；不同角色分开算；<5 中性
rows = []
for i in range(5):
    rows.append(row("zfast", wall=100, queued=50, i=i))          # net 50
    rows.append(row("aslow", wall=600, queued=100, i=i))         # net 500
    rows.append(row("zfast", role="审查", wall=1000, queued=0, i=i))
    rows.append(row("zfast", role="验收", wall=30, queued=50, i=i))  # net 0
for i in range(4):
    rows.append(row("afew", wall=10, queued=0, i=i))
write(rows)
sz = health_score.role_speed_tiebreak("zfast", "作者", root=root, now=now)
sj = health_score.role_speed_tiebreak("zfast", "审查", root=root, now=now)
sa = health_score.role_speed_tiebreak("zfast", "验收", root=root, now=now)
sf = health_score.role_speed_tiebreak("afew", "作者", root=root, now=now)
su = health_score.role_speed_tiebreak("zfast", "调研", root=root, now=now)
print("speed_author", sz["n"], sz["median_s"], sz["neutral"], sz["weight"] <= 0.10)
print("speed_judge", sj["n"], sj["median_s"], sj["neutral"])
print("speed_accept", sa["median_s"], sa["neutral"])
print("speed_few", sf["n"], sf["neutral"])
print("speed_unknown", su["n"], su["neutral"])
# 同档平手：健康分相同、其余排序键相同，净耗时快的 zfast 胜出（按名字原本 aslow 在前）
os.environ["FAC_ENGINES"] = "aslow zfast"
print("tie_pick", repr(quota.select_engine(root, "作者").get("engine")))
# 健康分差 >=8：zfast 快但健康分低 8.6 分，绝不能反超 aslow
rows2 = []
for i in range(5): rows2.append(row("zfast", wall=100, queued=50, i=i))
for i in range(2): rows2.append(row("zfast", rc=1, wall=100, queued=0, fk="worker", i=10 + i))
for i in range(5): rows2.append(row("aslow", wall=600, queued=100, i=i))
write(rows2)
diff = health_score.detail("aslow", root=root, now=now)["score"] - health_score.detail("zfast", root=root, now=now)["score"]
print("health_diff", diff >= 8.0, repr(quota.select_engine(root, "作者").get("engine")))
# 样本 <5 中性：zfast 只有 4 笔再快也不触发平手裁决，按原名次 aslow 在前
rows3 = []
for i in range(4): rows3.append(row("zfast", wall=10, queued=0, i=i))
for i in range(5): rows3.append(row("aslow", wall=500, queued=0, i=i))
write(rows3)
print("neutral_pick", repr(quota.select_engine(root, "作者").get("engine")))
# 3 家同档（100/500s、95/100s、91.4/50s）：锚定高分带严格传递，ceng 绝不排在 aeng 前
rows6 = []
for i in range(5): rows6.append(row("aeng", wall=500, queued=0, i=i))
for i in range(5): rows6.append(row("beng", wall=100, queued=0, i=i))
rows6.append(row("beng", rc=1, wall=5, queued=0, fk="worker", i=20))
for i in range(5): rows6.append(row("ceng", wall=50, queued=0, i=i))
for i in range(2): rows6.append(row("ceng", rc=1, wall=5, queued=0, fk="worker", i=30 + i))
write(rows6)
os.environ["FAC_ENGINES"] = "aeng beng ceng"
s6 = [health_score.detail(e, root=root, now=now)["score"] for e in ("aeng", "beng", "ceng")]
w6 = quota.select_engine(root, "作者").get("engine")
print("band3", s6[0], s6[1], s6[2], w6 in ("beng", "aeng"), w6)
os.environ["FAC_ENGINES"] = "aeng ceng"
print("band3_ac", repr(quota.select_engine(root, "作者").get("engine")))
# FAC_DYN_PICK=off：速度裁决中性关闭，回原名次 aslow
rows_off = []
for i in range(5):
    rows_off.append(row("aslow", wall=600, queued=100, i=i))
    rows_off.append(row("zfast", wall=100, queued=50, i=i))
write(rows_off)
os.environ["FAC_ENGINES"] = "aslow zfast"
os.environ["FAC_DYN_PICK"] = "off"
so = health_score.role_speed_tiebreak("aslow", "作者", root=root, now=now)
print("off_speed", so["neutral"], so["n"])
print("off_pick", repr(quota.select_engine(root, "作者").get("engine")))
os.environ.pop("FAC_DYN_PICK", None)
# 单点场所避让（真实落盘口径）：engx 在 local 连续 env+engine_fault 故障、zcode:box1 正常 → 只避让 local
os.environ["FAC_ENGINES"] = "engx"
rows4 = [
    row("engx", rc=1, wall=5, queued=0, t=now - 500, fk="env", host="local", i=1),
    row("engx", rc=1, wall=5, queued=0, t=now - 400, fk="engine_fault", host="local", i=2),
    row("engx", rc=0, wall=20, queued=0, t=now - 300, host="zcode:box1", i=3),
]
write(rows4)
a1 = health_score.place_fault_avoid("engx", "local", root=root, now=now)
a2 = health_score.place_fault_avoid("engx", "zcode:box1", root=root, now=now)
a3 = health_score.place_fault_avoid("engx", "box1", root=root, now=now)
print("avoid", a1["avoid"], a1["consecutive"], a1["fault_kind"], a1["other_ok"], a2["avoid"], a3["avoid"])
brief = os.path.join(fd, "jobp", "brief.md")
r = placing.place(root, "jobp", "engx", "调研", brief, register=False)
print("place_pick", repr((r.get("selected") or {}).get("name")))
print("snap_reuse", isinstance(placing.base_context(root, "engx", True).get("health_snapshot"), dict))
fp1 = subprocess.run(["bash", H + "/fac", "plan", "jobp", "engx", "调研"], cwd=root, capture_output=True, text=True, env=dict(os.environ))
fo1 = fp1.stdout + fp1.stderr
print("fac_local_avoid", fp1.returncode == 0, "决定：zcode:box1" in fo1)
# 插件场所故障（type:name 落盘）：engx 在 zcode:box1 连续故障、local 正常；插件排序在前 → 避让插件选 loc1
with open(os.path.join(D, "h", "ext", "places", "zcode", "meta"), "w", encoding="utf-8") as f:
    f.write("repo=code-to-zcode\norder.light=0\n")
rows4p = [
    row("engx", rc=1, wall=5, queued=0, t=now - 500, fk="env", host="zcode:box1", i=1),
    row("engx", rc=1, wall=5, queued=0, t=now - 400, fk="engine_fault", host="zcode:box1", i=2),
    row("engx", rc=0, wall=20, queued=0, t=now - 300, host="local", i=3),
]
write(rows4p)
ap1 = health_score.place_fault_avoid("engx", "zcode:box1", root=root, now=now)
ap2 = health_score.place_fault_avoid("engx", "box1", root=root, now=now)
print("avoid_plugin", ap1["avoid"], ap2["avoid"], ap1["consecutive"], ap1["fault_kind"])
rp = placing.place(root, "jobp", "engx", "调研", brief, register=False)
print("plugin_place_pick", repr((rp.get("selected") or {}).get("name")))
fp2 = subprocess.run(["bash", H + "/fac", "plan", "jobp", "engx", "调研"], cwd=root, capture_output=True, text=True, env=dict(os.environ))
fo2 = fp2.stdout + fp2.stderr
print("fac_plugin_avoid", fp2.returncode == 0, "决定：local" in fo2)
# 既有 SSH 场所裸名照旧：h1 连续故障、h2 正常 → 只避让 h1
rows_ssh = [
    row("engx", rc=1, wall=5, queued=0, t=now - 500, fk="env", host="h1", i=1),
    row("engx", rc=1, wall=5, queued=0, t=now - 400, fk="engine_fault", host="h1", i=2),
    row("engx", rc=0, wall=20, queued=0, t=now - 300, host="h2", i=3),
]
write(rows_ssh)
print("ssh_avoid", health_score.place_fault_avoid("engx", "h1", root=root, now=now)["avoid"],
      health_score.place_fault_avoid("engx", "h2", root=root, now=now)["avoid"])
# 额度/普通失败不是非额度场所故障，不触发避让
rows4b = [
    row("engx", rc=1, wall=5, queued=0, t=now - 500, fk="quota", host="local", i=1),
    row("engx", rc=1, wall=5, queued=0, t=now - 400, fk="quota", host="local", i=2),
    row("engx", rc=0, wall=20, queued=0, t=now - 300, host="zcode:box1", i=3),
]
write(rows4b)
print("quota_not_avoid", health_score.place_fault_avoid("engx", "local", root=root, now=now)["avoid"])
rows4w = [
    row("engx", rc=1, wall=5, queued=0, t=now - 500, fk="worker", host="local", i=1),
    row("engx", rc=1, wall=5, queued=0, t=now - 400, fk="worker", host="local", i=2),
    row("engx", rc=0, wall=20, queued=0, t=now - 300, host="zcode:box1", i=3),
]
write(rows4w)
print("worker_not_avoid", health_score.place_fault_avoid("engx", "local", root=root, now=now)["avoid"])
# 独立 6h 窗口：FAC_DYN_WINDOW_S=3600 时 2 小时前连续故障仍避让
rows6h = [
    row("engx", rc=1, wall=5, queued=0, t=now - 7200, fk="env", host="local", i=1),
    row("engx", rc=1, wall=5, queued=0, t=now - 7000, fk="engine_fault", host="local", i=2),
    row("engx", rc=0, wall=20, queued=0, t=now - 6900, host="zcode:box1", i=3),
]
write(rows6h)
os.environ["FAC_DYN_WINDOW_S"] = "3600"
snap6 = health_score.build_snapshot(root=root, now=now)
a6 = health_score.place_fault_avoid("engx", "local", root=root, now=now)
print("window6h", len(snap6["runs"].get("engx", [])), len(snap6["place_rows"].get("engx", [])), a6["avoid"], a6["consecutive"])
os.environ.pop("FAC_DYN_WINDOW_S", None)
# FAC_DYN_PICK=off：场所避让也中性关闭，回默认排序（插件 box1 在前）
write(rows4p)
os.environ["FAC_DYN_PICK"] = "off"
print("off_avoid", health_score.place_fault_avoid("engx", "zcode:box1", root=root, now=now)["avoid"])
r_off = placing.place(root, "jobp", "engx", "调研", brief, register=False)
print("off_place_pick", repr((r_off.get("selected") or {}).get("name")))
os.environ.pop("FAC_DYN_PICK", None)
# 所有候选均命中避让：仍照常选一处，优雅回退不堵死
rows5 = [
    row("engx", rc=1, wall=5, queued=0, t=now - 500, fk="env", host="local", i=1),
    row("engx", rc=1, wall=5, queued=0, t=now - 400, fk="env", host="local", i=2),
    row("engx", rc=1, wall=5, queued=0, t=now - 450, fk="engine_fault", host="zcode:box1", i=3),
    row("engx", rc=1, wall=5, queued=0, t=now - 350, fk="engine_fault", host="zcode:box1", i=4),
    row("engx", rc=0, wall=20, queued=0, t=now - 300, host="h3", i=5),
]
write(rows5)
print("all_avoid", health_score.place_fault_avoid("engx", "local", root=root, now=now)["avoid"],
      health_score.place_fault_avoid("engx", "zcode:box1", root=root, now=now)["avoid"])
r_all = placing.place(root, "jobp", "engx", "调研", brief, register=False)
print("fallback_pick", bool((r_all.get("selected") or {}).get("name")))
PY56
)"; a=$?
has "$sp56" 'speed_author 5 50.0 False True' && has "$sp56" 'speed_judge 5 1000.0 False' \
  && has "$sp56" 'speed_accept 0.0 False' && has "$sp56" 'speed_few 4 True' && has "$sp56" 'speed_unknown 0 True' \
  && has "$sp56" "tie_pick 'zfast'" && has "$sp56" "health_diff True 'aslow'" \
  && has "$sp56" "neutral_pick 'aslow'" && has "$sp56" 'off_speed True 0' && has "$sp56" "off_pick 'aslow'" \
  && has "$sp56" 'band3 100.0 95.0 91.4 True' && has "$sp56" "band3_ac 'aeng'" \
  && has "$sp56" 'avoid True 2 engine_fault True False False' && has "$sp56" "place_pick 'box1'" && has "$sp56" 'snap_reuse True' \
  && has "$sp56" 'fac_local_avoid True True' \
  && has "$sp56" 'avoid_plugin True True 2 engine_fault' && has "$sp56" "plugin_place_pick 'loc1'" \
  && has "$sp56" 'fac_plugin_avoid True True' && has "$sp56" 'ssh_avoid True False' \
  && has "$sp56" 'quota_not_avoid False' && has "$sp56" 'worker_not_avoid False' \
  && has "$sp56" 'window6h 0 3 True 2' && has "$sp56" 'off_avoid False' && has "$sp56" "off_place_pick 'box1'" \
  && has "$sp56" 'all_avoid True True' && has "$sp56" 'fallback_pick True'; b=$?
rm -rf "$D56"
[ "$a$b" = 00 ] || { echo "--56 a=$a b=$b--"; echo "$sp56"; }
ok "#188 第二阶段：同角色净耗时平手裁决（扣 queued、按角色分开、<5 中性、健康分差 >=8 不反超、3 家锚定高分带严格传递）与 (engine, host) 单点场所避让（真实 env/engine_fault、quota/worker 不触发、自命名 local/插件按 target_label 避让、SSH 裸名兼容、6h 窗口独立于 FAC_DYN_WINDOW_S、全部命中优雅回退、base_context 复用快照、FAC_DYN_PICK=off 两项全关）" $(( a | b ))

# 57. v019 UI_OFF_VALUES 口径：placing.ui_need 认 FAC_UI=no/off/false/0（大小写不敏感，空白去掉）为无界面，
#     认 FAC_UI=YES 为界面，非法值 maybe 仍返回 (None, 原因) 不放行；任务书明写“需要：界面验收”优先于 FAC_UI=off
D57="$T/ui-off-values"; mkdir -p "$D57/.factory"
printf '资源：cpu=0.1 mem=0.1\n' > "$D57/brief-none.md"
printf '资源：cpu=0.1 mem=0.1\n需要：界面验收\n' > "$D57/brief-ui.md"
ui57="$(python3 - "$H" "$D57" <<'PYU57'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing
root = sys.argv[2]
cfg = os.path.join(root, ".factory", "config")
brief_none = os.path.join(root, "brief-none.md")
brief_ui = os.path.join(root, "brief-ui.md")
assert placing.UI_OFF_VALUES == ("no", "off", "false", "0"), placing.UI_OFF_VALUES
assert placing.UI_ON_VALUES == ("yes", "on", "true", "1"), placing.UI_ON_VALUES
cases = (("no", False), ("off", False), ("false", False), ("0", False), ("NO", False), ("OFF", False), ("YES", True))
for val, want in cases:
    open(cfg, "w", encoding="utf-8").write("FAC_UI=%s\n" % val)
    got, why = placing.ui_need(root, brief_none, "验收")
    assert got is want, (val, got, why)
    assert why == "项目 .factory/config 写了 FAC_UI=" + val.lower(), (val, why)
open(cfg, "w", encoding="utf-8").write("FAC_UI= OFF \n")
assert placing.ui_need(root, brief_none, "验收")[0] is False
open(cfg, "w", encoding="utf-8").write("FAC_UI= YES \n")
assert placing.ui_need(root, brief_none, "验收")[0] is True
open(cfg, "w", encoding="utf-8").write("FAC_UI=maybe\n")
assert placing.ui_need(root, brief_none, "验收")[0] is None
open(cfg, "w", encoding="utf-8").write("FAC_UI=off\n")
assert placing.ui_need(root, brief_ui, "验收") == (True, "任务书写了 界面验收")
print("OK")
PYU57
)"; a=$?
has "$ui57" 'OK' && [ "$a" = 0 ]; b=$?
rm -rf "$D57"
[ "$a$b" = 00 ] || { echo "--57 a=$a b=$b--"; echo "$ui57"; }
ok "v019 placing.ui_need 口径：FAC_UI=off/false/0/NO 判无界面、YES 判界面、路径带空白也认、maybe 非法值仍不设默认返回 None 拦截；任务书明写“需要：界面验收”覆盖 FAC_UI=off" $?
