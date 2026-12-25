echo "== 效率：任务书静态前缀、同项目软亲和 0 等待、缓存埋点、效率基线报表（eff-e1-cache）"
CF="$HOME/.config/factory"; cd "$T/r" || exit 2
EFF="$H/scripts/efficiency.py"; FD="$PWD/_tmp/factory"
rm -rf "$CF/affinity.json" "$CF/leases" "$CF/probe" "$CF/quota" "$CF/cooldown" "$CF/dispatch"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory   # 目标闸放行作者
export FAC_FACTORY_MISMATCH=理由 FAC_NO_GOAL=理由
cb() { mkdir -p "_tmp/factory/$1"; cat > "_tmp/factory/$1/brief.md"; }
pre() { python3 - "$1" <<'PYPRE'   # 拼好的任务书里，从头到“## 结果表”那一段最后一句（例子）为止的字节：这一段是静态前缀
import sys
t = open(sys.argv[1], "rb").read()
k = "例子：form check A1".encode("utf-8")
sys.stdout.buffer.write(t[:t.index(b"\n", t.rindex(k)) + 1])
PYPRE
}
ln() { grep -n -m1 -- "$2" "$FD/$1/brief.run.md" | cut -d: -f1; }   # 头一个对上这一行首写法的行号（没有就空）

# 1. L1 静态前缀：同项目同角色两次派的任务书不同、给的时限不同、带的恢复提示不同，从安全规则头到“结果表”说明逐字节一样；
#    每轮会变的（这一轮的时限、轮次令牌、任务正文）全在“结果表”后面；老写法照认（证据目录那一行、forms.py config）
#    （负向核对：把 fac 里拼任务书那段的“这一轮实际给”挪回安全规则头后面，pre1、pre2 不再一样，a 红；轮次那一段挪回“结果表”前面，b 红）
cb pfx1 <<'B1'
# 做个小功能甲
资源：cpu=0.1 mem=0.1。

改 a.py。
B1
bash "$F" run engb pfx1 "$X" 60 作者 >/dev/null 2>&1
cb pfx2 <<'B2'
# 写另一个功能乙
资源：cpu=0.1 mem=0.1。
时限：5 分钟

完全不同的正文：改 b.py、c.py。  （标题不带“修”：带了两份的手艺短文就不一样，前缀本来就该不同）
B2
FAC_HALFWAY=1 bash "$F" run engb pfx2 "$X" 90 作者 >/dev/null 2>&1
pre "$FD/pfx1/brief.run.md" > "$T/pre1"; pre "$FD/pfx2/brief.run.md" > "$T/pre2"
cmp -s "$T/pre1" "$T/pre2" && [ -s "$T/pre1" ] && has "$(cat "$T/pre1")" '例子：form check A1' && ! has "$(cat "$T/pre1")" '做个小功能甲'; a=$?
[ "$(ln pfx2 '^## 结果表')" -gt 0 ] && [ "$(ln pfx2 '^## 结果表')" -lt "$(ln pfx2 '^这一轮实际给 1 分钟')" ] && [ "$(ln pfx2 '^这一轮实际给 1 分钟')" -lt "$(ln pfx2 '^# 写另一个功能乙')" ] && [ "$(ln pfx2 '^## 接着上次')" -gt "$(ln pfx2 '^# 写另一个功能乙')" ]; b=$?
cb pv1 <<'B3'
角色：验收
# 验收甲
资源：cpu=0.1 mem=0.1。
需要：无界面

看 a。
B3
cb pv2 <<'B4'
角色：验收
# 验收乙
资源：cpu=0.1 mem=0.1。
需要：无界面

看别的，还有 d.py、e.py。
B4
FAKE_VERDICT=VERIFIED bash "$F" run engb pv1 "$PWD" 60 验收 >/dev/null 2>&1
FAKE_VERDICT=VERIFIED FAC_SAME_FAMILY=1 bash "$F" run engb pv2 "$PWD" 60 验收 >/dev/null 2>&1
pre "$FD/pv1/brief.run.md" > "$T/pre3"; pre "$FD/pv2/brief.run.md" > "$T/pre4"
cmp -s "$T/pre3" "$T/pre4" && ! cmp -s "$T/pre1" "$T/pre3"; c=$?
r1="$(sed -n 's/^轮次：//p' "$FD/pv1/brief.run.md" | head -1)"; r2="$(sed -n 's/^轮次：//p' "$FD/pv2/brief.run.md" | head -1)"
[ -n "$r1" ] && [ "$r1" != "$r2" ] && [ "$(ln pv2 '^## 结果表')" -lt "$(ln pv2 '^轮次：')" ] && [ "$(ln pv2 '^轮次：')" -lt "$(ln pv2 '^## 同家验收')" ] && [ "$(ln pv2 '^## 同家验收')" -lt "$(ln pv2 '^# 验收乙')" ]; d=$?
grep -q '^证据目录：_tmp/evidence/' "$FD/pv2/brief.run.md" && [ "$(sed -n 's/^角色：//p' "$FD/pv2/brief.run.md" | head -1)" = 验收 ] && [ -s "$FD/pv2/out-engb/stdout.txt" ]; e=$?
[ "$a$b$c$d$e" = 00000 ]; ok "L1 任务书静态前缀：同项目同角色两次派、时限和轮次不同，安全规则头到结果表说明逐字节一样；时限、轮次、正文、恢复提示都在后面；验收的证据目录行和角色行照认 $a$b$c$d$e" $?

# 2. L2 选人软亲和：硬约束全走完以后，15 分钟内刚跑过同一项目的作者活那家、自己就排在头一档时才平手优先；
#    两家都查不到额度时热引擎连续保缓存（不按近期件数乒乓），受忙/冷却/限流/不健康/超 85%/过期/关闭/审查避作者等全部硬约束立刻让步、0 等待；
#    放宽兜底里来的不算可用（负向核对：quota.py 里 stays_hot 无额度改回按件数比较，连续保缓存那条红；把 tied 判断去掉，忙、冷却、限流、不健康、超 85%、过期、关着都选回热的那家，红）
python3 - "$H" "$PWD" "$CF" > "$T/aff.out" 2>&1 <<'PYA'
import datetime, json, os, shutil, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import quota, placing, efficiency
root, cf = sys.argv[2], sys.argv[3]
proj = os.path.basename(root)
def pick(role="作者", **kw):
    return quota.select_engine(root, role, **kw)
def lease(engine):
    pid = os.getppid()   # 这张登记挂在跑自检的 shell 名下：这节跑完以前它一直在
    row = {"kind": "worker", "cpu": 0.1, "mem": 0.1, "pid": pid, "proc_start": placing.process_start(pid), "ts": time.time(), "remote_pid": "",
           "job": "blocker", "engine": engine, "role": "作者", "project": proj, "place": "fh", "place_type": "host", "conn": "", "group": ""}
    with placing.lease_lock():
        placing.write_lease(row)
def quota_file(engine, used):
    os.makedirs(cf + "/quota", exist_ok=True)
    iso = lambda t: datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isoformat().replace("+00:00", "Z")
    with open(cf + "/quota/" + engine + ".json", "w", encoding="utf-8") as f:
        json.dump({"plan": "p", "windows": [{"name": "5小时", "used_pct": used, "resets_at": iso(time.time() + 3600)}]}, f)
def cool(engine, on):
    if on:
        os.makedirs(cf + "/cooldown", exist_ok=True)
        with open(cf + "/cooldown/" + engine, "w", encoding="utf-8") as f:
            f.write("%d 测试额度\n" % int(time.time() + 900))
    else:
        os.remove(cf + "/cooldown/" + engine)
def near(engine, on):
    p = cf + "/near-limit/" + engine
    if on:
        os.makedirs(cf + "/near-limit", exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            f.write("%d 最近一次限流\n" % int(time.time()))
    else:
        os.remove(p)
os.path.exists(efficiency.affinity_path()) and os.remove(efficiency.affinity_path())   # 前面几条 fac run 派定后已经记过：从空表量起
os.environ.pop("FAC_AFFINITY_TTL", None)
assert efficiency.ttl() == 900 and os.environ.update(FAC_AFFINITY_TTL="abc") is None and efficiency.ttl() == 900
os.environ.pop("FAC_AFFINITY_TTL")
base = pick()["engine"]
assert base in ("enga", "engb"), base
other = "engb" if base == "enga" else "enga"
# 热的那家空闲又健康、两家都查不到额度：连续派工计数往热的那家记也不切走，热引擎连派保缓存
assert efficiency.record_affinity(proj, other, "本机") is True
for i in range(4):
    r = pick()
    assert r["engine"] == other and "平手优先" in r["note"], r
    with open(os.path.join(root, "_tmp", "factory", "tally.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps({"t": "x", "job": "hot%d" % i, "engine": other, "role": "作者", "br": "hot%d" % i}) + "\n")
# 两家都查得到额度、差不满 5 个百分点：平手优先命中，说明里说清凭什么
quota_file(base, 50.0); quota_file(other, 50.0)
r = pick(); assert r["engine"] == other and "平手优先" in r["note"] and "不等" not in r["note"], r
quota_file(other, 54.0); assert pick()["engine"] == other, "差 4 个百分点就让开"
quota_file(other, 56.0); assert pick()["engine"] == base, "差满 5 个百分点还留在热的那家"
quota_file(other, 50.0); assert pick()["engine"] == other, "额度回到同一档却不认"
assert efficiency.get_affinity(proj)["engine"] == other and efficiency.get_affinity("别的项目") == {}
# 过了窗口：不认
assert efficiency.get_affinity(proj, now=time.time() + 901) == {}, "过了 15 分钟还认"
efficiency.record_affinity(proj, other, "本机", ts=time.time() - 1000); assert pick()["engine"] == base, "过期了还认"
efficiency.record_affinity(proj, other, "本机")
# 忙着（账号并发满）：不等，立刻派别家
os.environ["FAC_CAP_" + other.upper()] = "1"; lease(other)
assert pick()["engine"] == base, "热的那家忙着还等它"
shutil.rmtree(cf + "/leases", ignore_errors=True); os.environ.pop("FAC_CAP_" + other.upper())
# 冷却中：立刻派别家
cool(other, True); assert pick()["engine"] == base, "热的那家在冷却还等它"
# 两家都冷却、没得选时的放宽兜底：热的那家不在“硬约束全过”里，不加这个分，照排序
cool(base, True); relaxed = pick(); assert relaxed["engine"] == base, relaxed
cool(other, False); cool(base, False)
# 刚限流 near：立刻派别家；限流恢复又认热的那家
near(other, True); assert pick()["engine"] == base, "热的那家刚限流还等它"
near(other, False); assert pick()["engine"] == other, "限流恢复后却不认热的那家"
# 额度过 85%：不给它；回到 50% 又认
quota_file(other, 90.0); assert pick()["engine"] == base, "热的那家额度过 85% 还给它"
quota_file(other, 50.0); assert pick()["engine"] == other, "额度健康了却不认"
shutil.rmtree(cf + "/quota", ignore_errors=True); assert pick()["engine"] == other, "查不到额度了却离开热的那家"
# 健康分明显更差（落差 >= HEALTH_DEMOTE_DIFF）：立刻派别家；恢复健康又认热的那家
costp = os.path.join(root, "_tmp", "factory", "cost.jsonl")
old_cost = open(costp, encoding="utf-8").read() if os.path.exists(costp) else None
now = time.time()
os.makedirs(os.path.dirname(costp), exist_ok=True)
with open(costp, "a", encoding="utf-8") as f:
    for i in range(12):
        f.write(json.dumps({"t": now - 120 + i, "job": "bad%d" % i, "engine": other, "role": "调研", "rc": 1, "br": "bad%d" % i}) + "\n")
assert pick()["engine"] == base, "热的那家健康分明显更差还选它"
if old_cost is None:
    os.remove(costp)
else:
    with open(costp, "w", encoding="utf-8") as f:
        f.write(old_cost)
assert pick()["engine"] == other, "健康恢复后却不认热的那家"

# 审查活避开作者组：热的那家是作者那组就不派，软亲和不越过硬约束
assert pick("审查", authors=(other,))["engine"] == base, "审查活派回作者那家了"
# 关着：不记也不认
for off in ("0", "-5"):
    os.environ["FAC_AFFINITY_TTL"] = off
    assert efficiency.record_affinity(proj, other, "本机") is False and efficiency.get_affinity(proj) == {}
    assert pick()["engine"] == base, "FAC_AFFINITY_TTL=" + off + " 还认热的那家"
os.environ.pop("FAC_AFFINITY_TTL")
# 表坏了：当空表，照常选，不崩
with open(efficiency.affinity_path(), "w", encoding="utf-8") as f:
    f.write("{坏 json")
assert pick()["engine"] == base and efficiency.get_affinity(proj) == {}
with open(efficiency.affinity_path(), "w", encoding="utf-8") as f:
    f.write(json.dumps({proj: "不是字典", "x": {"engine": 1, "host": 2}}))
assert efficiency.get_affinity(proj) == {} and efficiency.get_affinity("x") == {}
os.remove(efficiency.affinity_path())
print("AFFOK")
PYA
has "$(cat "$T/aff.out")" AFFOK; a=$?
[ "$a" = 0 ] || { echo "--选人--"; tail -8 "$T/aff.out" | cut -c1-300; }

# 3. L2 选机软亲和：两处远程都放得下时，同等优先级里刚跑过同一项目的那处先给；它余量不够、过了窗口、关着都立刻派另一处，不等；
#    真派定（登记占用）才写热表，fac plan 的试放不写；说明行里说清凭什么
#    （负向核对：placing.py 里把 same 那一段拿掉，热的那处空闲时仍选 fc，a 红；register=False 也记，c 红）
cp "$EN/engb" "$EN/zcode"; export FAC_ENGINES="enga engb zcode"
printf 'fh host fh\nfc host fc\n' > "$CF/places"; printf 'deny 本机\n' > .factory/places; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"
rm -rf "$CF/probe" "$CF/leases"
cb pl1 <<'B5'
# 看一眼
资源：cpu=0.5 mem=0.5。
B5
PATH="$PB:$PATH" PCLI_ZCODE=yes python3 - "$H" "$PWD" > "$T/pl.out" 2>&1 <<'PYB'
import os, shutil, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, efficiency
root = sys.argv[2]; proj = os.path.basename(root); brief = root + "/_tmp/factory/pl1/brief.md"
os.path.exists(efficiency.affinity_path()) and os.remove(efficiency.affinity_path())   # 前面几条派定已经记过：从空表量起
def plan(register=False):
    return placing.place(root, "pl1", "zcode", "审查", brief, register=register)
def lease(place):
    pid = os.getppid()
    row = {"kind": "worker", "cpu": 9999.0, "mem": 0.5, "pid": pid, "proc_start": placing.process_start(pid), "ts": time.time(), "remote_pid": "",
           "job": "blocker", "engine": "zcode", "role": "作者", "project": proj, "place": place, "place_type": "host", "conn": place, "group": ""}
    with placing.lease_lock():
        placing.write_lease(row)
r = plan()
assert {e["name"] for e in r["evaluations"] if e["ok"]} == {"fh", "fc"}, [(e["name"], e["reasons"]) for e in r["evaluations"]]
assert r["selected"]["name"] == "fc", r["selected"]["name"]   # 热表是空的：没有热的那处，名字在前
efficiency.record_affinity(proj, "zcode", "fh")
r = plan(); assert r["selected"]["name"] == "fh" and "平手优先" in r["selected"]["why"]["rule"], r["selected"]
# 热的那处余量不够：立刻派另一处
lease("fh"); r = plan(); assert r["selected"]["name"] == "fc" and "平手优先" not in r["selected"]["why"]["rule"], r["selected"]["why"]
shutil.rmtree(os.path.join(os.path.expanduser("~"), ".config", "factory", "leases"), ignore_errors=True)
# 过了窗口、关着：都不认
efficiency.record_affinity(proj, "zcode", "fh", ts=time.time() - 1000); assert plan()["selected"]["name"] == "fc", "过期了还认"
efficiency.record_affinity(proj, "zcode", "fh")
os.environ["FAC_AFFINITY_TTL"] = "0"; assert plan()["selected"]["name"] == "fc", "关着还认"; os.environ.pop("FAC_AFFINITY_TTL")
# 试放（fac plan，不登记）不写热表；真派定才写
os.remove(efficiency.affinity_path()); efficiency.record_affinity(proj, "zcode", "fh")
assert plan()["selected"]["name"] == "fh" and efficiency.get_affinity(proj)["host"] == "fh"
r = plan(register=True); assert r["selected"]["name"] == "fh" and "lease_file" in r["selected"]
got = efficiency.get_affinity(proj); assert got["host"] == "fh" and got["engine"] == "zcode", got
shutil.rmtree(os.path.join(os.path.expanduser("~"), ".config", "factory", "leases"), ignore_errors=True)
os.remove(efficiency.affinity_path()); r = plan(register=True)
assert r["selected"]["name"] == "fc" and efficiency.get_affinity(proj)["host"] == "fc", (r["selected"]["name"], efficiency.get_affinity(proj))
shutil.rmtree(os.path.join(os.path.expanduser("~"), ".config", "factory", "leases"), ignore_errors=True)
os.remove(efficiency.affinity_path())
print("PLOK")
PYB
has "$(cat "$T/pl.out")" PLOK; b=$?
[ "$b" = 0 ] || { echo "--选机--"; tail -8 "$T/pl.out" | cut -c1-300; }
PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan pl1 zcode 审查 > "$T/o" 2>&1
grep -q '^决定：host:fc' "$T/o"; c=$?
printf 'deny 本机\n' > .factory/places; python3 "$EFF" affinity record --project "$(basename "$PWD")" --engine zcode --host fh; rm -rf "$CF/probe"
PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan pl1 zcode 审查 > "$T/o" 2>&1; grep -q '^决定：host:fh' "$T/o"; d=$?; [ "$d" = 0 ] || { echo "--fac plan--"; grep -v '^ remotely\|^远程' "$T/o" | head -4 | cut -c1-240; }
python3 "$EFF" affinity get --project "$(basename "$PWD")" > "$T/aff.after"; has "$(cat "$T/aff.after")" '"host": "fh"'; e=$?
rm -f "$CF/affinity.json"; [ "$a$b$c$d$e" = 00000 ]; ok "L2 同项目软亲和 0 等待：选人、选机都只在硬约束全过、同等可用里平手优先，忙、冷却、超 85%、余量不够、过窗口、FAC_AFFINITY_TTL=0 都立刻派别家；真派定才记热表，试放不记 $a$b$c$d$e" $?

# 3b. 选机软亲和的负载均衡正反回归：两台等价 8 核远程机 fc/fh，热表指向 fh。
#     核数差 > FAC_AFFINITY_MAX_SKEW_CPU（缺省 1.0）立刻让步选最空的 fc；差 0.5 且活跃件数差 1 仍认亲和选 fh；<=0 只认真平手；非法值回退 1.0。
#     活跃件数差 2 即使核数差 0.8 <= 1.0 也让步；同等 free_cpu 下 active_jobs 少者胜出（fc 有 1 件、fh 0 件且无亲和 -> 选 fh）；
#     held 保留态不计入 active_jobs；连续登记 4 件 cpu=2.0 自动 2:2 均摊；MACHINE_KEYS 归属与项目 config 不越权、本机 config/环境变量优先级。
#     （负向核对：sort_key 去掉 active_jobs，同等 free_cpu 次排序断言红；亲和去掉两道失衡判断，场景 1/2 红；
#      active_jobs 把 held 算进去，场景 3 红；_affinity_cfg 读项目 .factory/config，键归属/优先级场景红）
mkdir -p "$PB/hostenv"; printf 'PCPU=8\nPMEMTOT=16\nPMEMFREE=16\nPLOAD1=0\n' > "$PB/hostenv/fc"; cp "$PB/hostenv/fc" "$PB/hostenv/fh"
rm -rf "$CF/probe" "$CF/leases" "$CF/affinity.json"
PATH="$PB:$PATH" PCLI_ZCODE=yes python3 - "$H" "$PWD" "$CF" > "$T/bal.out" 2>&1 <<'PYBAL'
import os, shutil, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing, efficiency
root, cf = sys.argv[2], sys.argv[3]
proj = os.path.basename(root)
brief = os.path.join(root, "_tmp", "factory", "pl1", "brief.md")
brief2 = os.path.join(root, "_tmp", "factory", "bal", "brief.md")
os.makedirs(os.path.dirname(brief2), exist_ok=True)
open(brief2, "w", encoding="utf-8").write("# 均衡\n资源：cpu=2.0 mem=0.5。\n")
def clean():
    shutil.rmtree(os.path.join(cf, "leases"), ignore_errors=True)
    try:
        os.remove(efficiency.affinity_path())
    except OSError:
        pass
def plan(register=False, job="pl1", b=brief):
    return placing.place(root, job, "zcode", "审查", b, register=register)
def lease(place, job, cpu, held=False, idle=False):
    pid = os.getppid()
    row = {"kind": "worker", "cpu": float(cpu), "mem": 0.5, "pid": pid, "proc_start": placing.process_start(pid),
           "ts": time.time(), "remote_pid": "", "job": job, "engine": "zcode", "role": "作者", "project": proj,
           "place": place, "place_type": "host", "conn": place, "group": ""}
    if held:
        row["held"] = held
    if idle:
        row["idle"] = True
    with placing.lease_lock():
        return placing.write_lease(row)
def evmap(r):
    return {e["name"]: e for e in r["evaluations"]}
assert placing.active_jobs_of([{"held": "保留"}, {"idle": True}, {"place": "fh"}]) == 1

# 场景 1：核数失衡让步（fh 占 2.0 核 -> 差 2.0 > 1.0 选 fc）；占 0.5 核（差 0.5 <= 1.0、件数差 1 <= 1）仍亲和选 fh
clean()
assert efficiency.record_affinity(proj, "zcode", "fh") is True
lease("fh", "skewbig", 2.0)
r = plan(); ev = evmap(r)
assert ev["fh"]["active_jobs"] == 1 and ev["fc"]["active_jobs"] == 0, (ev["fh"].get("active_jobs"), ev["fc"].get("active_jobs"))
assert r["selected"]["name"] == "fc" and "平手优先" not in r["selected"]["why"]["rule"], r["selected"]["why"]
assert "空出核多" in r["selected"]["why"]["rule"], r["selected"]["why"]
clean()
efficiency.record_affinity(proj, "zcode", "fh")
lease("fh", "skewsmall", 0.5)
r = plan(); ev = evmap(r)
assert ev["fh"]["active_jobs"] == 1 and abs(ev["fc"]["free_cpu"] - ev["fh"]["free_cpu"] - 0.5) < 1e-6, (ev["fc"]["free_cpu"], ev["fh"]["free_cpu"])
assert r["selected"]["name"] == "fh" and "平手优先" in r["selected"]["why"]["rule"], r["selected"]["why"]
# 非法值回退 1.0：0.5 仍认；0 / 负数只认完全平手；平手时 0 仍亲和
os.environ["FAC_AFFINITY_MAX_SKEW_CPU"] = "abc"
assert placing.affinity_max_skew_cpu(root) == 1.0 and plan()["selected"]["name"] == "fh"
for bad in ("0", "-5"):
    os.environ["FAC_AFFINITY_MAX_SKEW_CPU"] = bad
    assert placing.affinity_max_skew_cpu(root) <= 0
    rr = plan(); assert rr["selected"]["name"] == "fc" and "平手优先" not in rr["selected"]["why"]["rule"], rr["selected"]["why"]
clean(); efficiency.record_affinity(proj, "zcode", "fh")
os.environ["FAC_AFFINITY_MAX_SKEW_CPU"] = "0"
rr = plan(); assert rr["selected"]["name"] == "fh" and "平手优先" in rr["selected"]["why"]["rule"], rr["selected"]["why"]
os.environ.pop("FAC_AFFINITY_MAX_SKEW_CPU", None)
print("BAL1OK")

# 场景 2：活跃件数失衡让步（两件 0.4 核轻活：核差 0.8 <= 1.0，但活跃件数差 2 > 1 -> 选 fc）
clean()
efficiency.record_affinity(proj, "zcode", "fh")
lease("fh", "light1", 0.4); lease("fh", "light2", 0.4)
r = plan(); ev = evmap(r)
assert ev["fh"]["active_jobs"] == 2 and ev["fc"]["active_jobs"] == 0, (ev["fh"].get("active_jobs"), ev["fc"].get("active_jobs"))
assert 0 < ev["fc"]["free_cpu"] - ev["fh"]["free_cpu"] <= 1.0, (ev["fc"]["free_cpu"], ev["fh"]["free_cpu"])
assert r["selected"]["name"] == "fc" and "平手优先" not in r["selected"]["why"]["rule"], r["selected"]["why"]
print("BAL2OK")

# 场景 3：held 保留态不计入 active_jobs（fh 上只有历史 held、0 件在跑，空余核与 fc 平手 -> 照常亲和选 fh）
clean()
efficiency.record_affinity(proj, "zcode", "fh")
lease("fh", "held1", 0.0, held="拉回失败，待恢复"); lease("fh", "held2", 0.0, held="拉回失败，待恢复")
lease("fh", "heldidle", 2.0, held="历史保留", idle=True)
r = plan(); ev = evmap(r)
assert ev["fh"]["active_jobs"] == 0 and ev["fc"]["active_jobs"] == 0, (ev["fh"].get("active_jobs"), ev["fc"].get("active_jobs"))
assert ev["fh"]["free_cpu"] == ev["fc"]["free_cpu"] == 8.0, (ev["fh"]["free_cpu"], ev["fc"]["free_cpu"])
assert r["selected"]["name"] == "fh" and "平手优先" in r["selected"]["why"]["rule"], r["selected"]["why"]
print("BAL3OK")

# 场景 3b：同等 free_cpu、不同 active_jobs 的次排序精确断言（无亲和；fc 字典序在前但有 1 件在跑，fh 0 件 -> 选 fh）
clean()
lease("fc", "fcjob", 0.0)
r = plan(); ev = evmap(r)
assert ev["fc"]["free_cpu"] == ev["fh"]["free_cpu"] == 8.0, (ev["fc"]["free_cpu"], ev["fh"]["free_cpu"])
assert ev["fc"]["active_jobs"] == 1 and ev["fh"]["active_jobs"] == 0, (ev["fc"]["active_jobs"], ev["fh"]["active_jobs"])
assert placing.sort_key(ev["fh"], r["requirements"]) < placing.sort_key(ev["fc"], r["requirements"]), (placing.sort_key(ev["fh"], r["requirements"]), placing.sort_key(ev["fc"], r["requirements"]))
assert r["selected"]["name"] == "fh" and "在跑件数更少" in r["selected"]["why"]["rule"], r["selected"]["why"]
print("BALJOBOK")

# 场景 4：连续 register=True 派 4 件 cpu=2.0 到两台 8 核机，自动 2:2 均匀分摊
clean()
efficiency.record_affinity(proj, "zcode", "fh")
picks = []
for i in range(4):
    rr = placing.place(root, "bal%d" % i, "zcode", "审查", brief2, register=True)
    assert rr["selected"], rr
    picks.append(rr["selected"]["name"])
assert picks.count("fc") == 2 and picks.count("fh") == 2, picks
print("BAL4OK")

# 场景 5：MACHINE_KEYS 归属；项目 .factory/config 写 FAC_AFFINITY_MAX_SKEW_CPU=99 绝不生效；环境变量 > 本机 config > 缺省 1.0
import places
for k in ("FAC_AFFINITY_MAX_SKEW_CPU", "FAC_AFFINITY_TTL", "FAC_STARTING_CPU_S", "FAC_STARTING_MEM_S",
          "FAC_PATROL", "FAC_PATROL_INTERVAL_S", "FAC_AUTO_ISSUE", "FAC_AUTO_ISSUE_DAILY_CAP",
          "FAC_NOTIFY_CMD", "FAC_NOTIFY_WEBHOOK", "FAC_UPSTREAM_REPO"):
    assert places.key_class(k) == "machine" and places.project_key(k) is False, (k, places.key_class(k), places.project_key(k))
assert places.CFG == cf, (places.CFG, cf)
proj_cfg = os.path.join(root, ".factory", "config")
machine_cfg = os.path.join(cf, "config")
def read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None
def write_text(path, text):
    d = os.path.dirname(path)
    if d:
        os.makedirs(d, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
def restore_text(path, old_text):
    if old_text is None:
        try:
            os.remove(path)
        except OSError:
            pass
    else:
        write_text(path, old_text)
proj_old, machine_old = read_text(proj_cfg), read_text(machine_cfg)
os.environ.pop("FAC_AFFINITY_MAX_SKEW_CPU", None)
try:
    restore_text(machine_cfg, None)
    write_text(proj_cfg, "FAC_AFFINITY_MAX_SKEW_CPU=99\n")
    assert placing.affinity_max_skew_cpu(root) == 1.0, placing.affinity_max_skew_cpu(root)
    # 行为验证：项目 config 的 99 绝不生效（fh 占 2.0 核 > 缺省 1.0，应让步选最空的 fc）
    clean(); efficiency.record_affinity(proj, "zcode", "fh"); lease("fh", "projcfg", 2.0)
    rr = plan(); assert rr["selected"]["name"] == "fc" and "平手优先" not in rr["selected"]["why"]["rule"], rr["selected"]["why"]
    # 本机 config 生效：2.5 核内仍认热的那处
    clean(); efficiency.record_affinity(proj, "zcode", "fh"); lease("fh", "machcfg", 2.0)
    write_text(machine_cfg, "FAC_AFFINITY_MAX_SKEW_CPU=2.5\n")
    assert placing.affinity_max_skew_cpu(root) == 2.5, placing.affinity_max_skew_cpu(root)
    rr = plan(); assert rr["selected"]["name"] == "fh" and "平手优先" in rr["selected"]["why"]["rule"], rr["selected"]["why"]
    # 环境变量盖过本机 config
    clean(); efficiency.record_affinity(proj, "zcode", "fh"); lease("fh", "envcfg", 2.0)
    os.environ["FAC_AFFINITY_MAX_SKEW_CPU"] = "0.5"
    assert placing.affinity_max_skew_cpu(root) == 0.5, placing.affinity_max_skew_cpu(root)
    rr = plan(); assert rr["selected"]["name"] == "fc" and "平手优先" not in rr["selected"]["why"]["rule"], rr["selected"]["why"]
    os.environ.pop("FAC_AFFINITY_MAX_SKEW_CPU", None)
    clean()
finally:
    os.environ.pop("FAC_AFFINITY_MAX_SKEW_CPU", None)
    restore_text(machine_cfg, machine_old); restore_text(proj_cfg, proj_old)
print("BALCFGOK")
PYBAL
has "$(cat "$T/bal.out")" BAL1OK; lb1=$?
has "$(cat "$T/bal.out")" BAL2OK; lb2=$?
has "$(cat "$T/bal.out")" BAL3OK; lb3=$?
has "$(cat "$T/bal.out")" BALJOBOK; lbj=$?
has "$(cat "$T/bal.out")" BAL4OK; lb4=$?
has "$(cat "$T/bal.out")" BALCFGOK; lbc=$?
[ "$lb1$lb2$lb3$lbj$lb4$lbc" = 000000 ] || { echo "--选机均衡--"; tail -20 "$T/bal.out" | cut -c1-300; }
ok "选机负载均衡回归：核数差 > 阈值让步、0.5 核仍亲和、非法值回退/<=0 只认平手、活跃件数差 2 让步、同 free_cpu 下 active_jobs 少者胜出、held 不计入 active_jobs、4 件自动 2:2 均摊、MACHINE_KEYS 归属与项目 config 不越权 $lb1$lb2$lb3$lbj$lb4$lbc" "$([ "$lb1$lb2$lb3$lbj$lb4$lbc" = 000000 ]; echo $?)"
rm -f "$PB/hostenv/fc" "$PB/hostenv/fh"; rmdir "$PB/hostenv" 2>/dev/null || :
rm -rf "$CF/probe" "$CF/leases"; rm -f "$CF/affinity.json"

# 4. 缓存埋点：record-cache 认 camelCase 的 usage.json 和 snake_case 的 raw.ndjson 末条，准确算出 cache_hit_pct 落盘；缺文件、坏 JSON 记 0 不报错；
#    engine-lib.sh 收尾那次尽力调用：写不了、没带 FAC_ROOT 都不改工人的退出码
#    （负向核对：efficiency.py 的 usage_tokens 少认 cache.read 和 cache_creation_input_tokens，a 里 16.7 变 0.0，红；faceng_record_cache 里把 rc 重新赋值，c 红）
R="$T/eroot"; mkdir -p "$R" "$T/eo1" "$T/eo2" "$T/eo3"
printf '{"inputTokens": 1000, "cacheRead": 3000, "cacheWrite": 500}\n' > "$T/eo1/usage.json"
printf '{"type":"x"}\n{"type":"step","usage":{"input_tokens": 400, "cache_read_input_tokens": 100, "cache_creation_input_tokens": 100}}\n' > "$T/eo2/raw.ndjson"
rec() { python3 "$EFF" record-cache --root "$R" --project p --job "$1" --role 作者 --engine enga --host 本机 --out "$2" --mode "${3:-cold}" --wall-s 42; }
rec j1 "$T/eo1" prefix_warm; rec j2 "$T/eo2"; rec j3 "$T/eo3"; printf 'not json' > "$T/eo3/usage.json"; rec j4 "$T/eo3"
python3 - "$R" > "$T/rec.out" 2>&1 <<'PYC'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1] + "/_tmp/factory/metrics-cache.jsonl", encoding="utf-8") if l.strip()]
assert [r["job"] for r in rows] == ["j1", "j2", "j3", "j4"], rows
assert rows[0]["cache_hit_pct"] == 66.7 and rows[0]["mode"] == "prefix_warm" and rows[0]["wall_s"] == 42.0, rows[0]
assert rows[1]["cache_hit_pct"] == 16.7 and rows[1]["cache_read_tokens"] == 100 and rows[1]["cache_write_tokens"] == 100 and rows[1]["mode"] == "cold", rows[1]
assert rows[2]["cache_hit_pct"] == 0.0 and rows[3]["cache_hit_pct"] == 0.0, rows[2:]
assert all(r["project"] == "p" and r["engine"] == "enga" and r["host"] == "本机" and r["role"] == "作者" and r["ts"] > 0 for r in rows)
print("RECOK")
PYC
has "$(cat "$T/rec.out")" RECOK; a=$?
# engine-lib.sh 收尾那一次：带 FAC_ROOT、找得到脚本就记；写在子 shell 里，工人自己的 rc 不变
hook() { ( set -u; rc=7; FACENG_NAME=enga FACENG_LIBDIR="${FACENG_LIBDIR:-$H/scripts/engines}" FAC_ROOT="$1" FAC_JOB=hj FAC_PROJECT=p FAC_ROLE=作者 FAC_HOST=本机 FAC_CACHE_MODE="${2:-cold}" FAC_SCRIPTS="${FAC_SCRIPTS:-$H/scripts}"
  out="$T/eo1"; start=$(( $(date +%s) - 7 )); . "$H/scripts/engines/engine-lib.sh"; faceng_record_cache "$out" "$start"; echo "rc=$rc" ); }
hook "$R" prefix_warm > "$T/hook.out" 2>&1; has "$(cat "$T/hook.out" 2>&1)" 'rc=7'; b=$?; [ "$b" = 0 ] || { echo "--钩子--"; cut -c1-300 "$T/hook.out"; }
python3 - "$R" <<'PYH'
import json, sys
r = json.loads(open(sys.argv[1] + "/_tmp/factory/metrics-cache.jsonl", encoding="utf-8").read().splitlines()[-1])
assert r["job"] == "hj" and r["mode"] == "prefix_warm" and r["cache_hit_pct"] == 66.7 and 6 <= r["wall_s"] <= 12, r
PYH
h=$?
hook /proc/self/nope > "$T/hook2.out" 2>&1; has "$(cat "$T/hook2.out")" 'rc=7'; c=$?
n0="$(grep -c '' "$R/_tmp/factory/metrics-cache.jsonl")"; hook "" > /dev/null 2>&1; [ "$(grep -c '' "$R/_tmp/factory/metrics-cache.jsonl")" = "$n0" ]; d=$?
FAC_SCRIPTS="$T/没有这个目录" FACENG_LIBDIR="$T/也没有" hook "$R" cold >/dev/null 2>&1; [ "$(grep -c '' "$R/_tmp/factory/metrics-cache.jsonl")" = "$n0" ]; e=$?
[ "$a$b$c$d$e$h" = 000000 ]; ok "缓存埋点：camelCase、snake_case 末条用量都算得出 cache_hit_pct 并落盘，缺文件、坏 JSON 记 0；engine-lib.sh 收尾尽力记一次，写不了、没带 FAC_ROOT 都不碰工人的退出码 $a$b$c$d$e$h" $?

# 5. 效率基线报表：fac dispatch report --eff 和 --eff --json 出 5 项（端到端 P50/P90、小时吞吐、一次验收通过率、缓存命中分冷热、增量节省）；
#    坏行跳过不崩，空仓是清楚的空态；老写法 fac dispatch report 24 不变，不合法的参数照旧退 2
#    （负向核对：efficiency.py 的 first_pass 不跳过“环境失败”，br/c 算一次没过变 2/3，a 红；dispatch.py 里 --eff 那一支拿掉，--eff 退 2，c 红）
P="$T/rep"; mkdir -p "$P/_tmp/factory"; now=$(date +%s)
iso() { python3 -c 'import sys,time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(float(sys.argv[1]))))' "$1"; }
printf '{"t":"%s","job":"j1","engine":"enga","role":"作者"}\n{"t":"%s","job":"j9","engine":"enga","role":"作者"}\n{"t":"2026-01-01T00:00:00Z","job":"old","engine":"enga","role":"作者"}\n' "$(iso $((now-3000)))" "$(iso $((now-60)))" > "$P/_tmp/factory/tally.jsonl"
{ printf 'garbage\n[1,2]\n{"ts":"认不出","job":"x"}\n'
  printf '{"ts":%s,"t":"x","job":"j1","mode":"prefix_warm","input_tokens":1000,"cache_read_tokens":3000,"cache_write_tokens":500,"cache_hit_pct":66.7}\n' "$((now-10))"
  printf '{"ts":%s,"t":"x","job":"j9","mode":"cold","input_tokens":4000,"cache_read_tokens":0,"cache_write_tokens":0,"cache_hit_pct":0}\n' "$((now-5))"
  printf '{"ts":%s,"job":"很老","mode":"cold","input_tokens":9,"cache_read_tokens":9,"cache_write_tokens":0}\n' "$((now-8*86400))"; } > "$P/_tmp/factory/metrics-cache.jsonl"
printf '%s\tv\tbr/a\tenga\tVERIFIED\n%s\tv\tbr/b\tenga\tNO\n%s\tv\tbr/b\tenga\tVERIFIED\n%s\tv\tbr/c\tenga\tVERIFIED\t环境失败\n%s\tv\tbr/c\tenga\tNO\n坏行没有制表符\n' "$(iso $((now-900)))" "$(iso $((now-800)))" "$(iso $((now-700)))" "$(iso $((now-600)))" "$(iso $((now-500)))" > "$P/_tmp/factory/accepts.tsv"
bash "$F" dispatch report --eff --json --root "$P" > "$T/rj" 2>"$T/rj.err"; rj=$?
python3 - "$T/rj" > "$T/rj.out" 2>&1 <<'PYR'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8")); assert len(d["projects"]) == 1 and d["projects"][0]["project"] == "rep", d
x = d["projects"][0]
assert x["e2e"] == {"n": 2, "p50_s": 55.0, "p90_s": 2990.0}, x["e2e"]   # j1：开工到收尾 2990 秒；j9：55 秒；old 在窗口外，不算
assert x["throughput"]["passed"] == 2 and x["throughput"]["active_hours"] >= 1 and x["throughput"]["per_hour"] == round(2 / x["throughput"]["active_hours"], 2), x["throughput"]
assert x["first_pass"] == {"passed": 1, "n": 3, "pct": 33.3}, x["first_pass"]   # br/a 过；br/b 头一回 NO；br/c 头一回非环境失败是 NO
assert x["cache"]["prefix_warm"]["hit_pct"] == 66.7 and x["cache"]["prefix_warm"]["n"] == 1, x["cache"]
assert x["cache"]["cold"]["hit_pct"] == 0.0 and x["cache"]["cold"]["n"] == 1 and x["cache"]["all"]["hit_pct"] == 35.3 and x["cache"]["all"]["n"] == 2 and x["cache"]["all"]["total_tokens"] == 8500, x["cache"]   # 合计：3000 / (4500 + 4000)
assert x["incremental"] is None and x["bad_rows"] == 3, (x["incremental"], x["bad_rows"])   # metrics 两行坏的（不是 JSON、不是字典）+ accepts 一行；时间认不出的那行静默不算
print("RJOK")
PYR
has "$(cat "$T/rj.out")" RJOK && [ "$rj" = 0 ] && [ ! -s "$T/rj.err" ]; a=$?; [ "$a" = 0 ] || { echo "--报表--"; tail -6 "$T/rj.out" | cut -c1-400; head -5 "$T/rj.err"; }
bash "$F" dispatch report --eff --root "$P" > "$T/rt" 2>&1; rt=$?
has "$(cat "$T/rt")" '端到端单件耗时：P50 0.9 分，P90 49.8 分（2 件）' && has "$(cat "$T/rt")" '单件一次验收通过率：33.3%（3 件里 1 件一次过）' && has "$(cat "$T/rt")" '缓存命中率：合计 35.3%（2 件）；cold 0.0%（1 件）；prefix_warm 66.7%（1 件）' && has "$(cat "$T/rt")" '暂无增量样本' && has "$(cat "$T/rt")" '小时吞吐量：' && has "$(cat "$T/rt")" '坏行 3 条已跳过' && [ "$rt" = 0 ]; b=$?
printf '{"ts":%s,"job":"j1","mode":"incremental","wall_s":60,"est_saved_s":120,"escaped_at_full":false}\n' "$((now-3))" > "$P/_tmp/factory/metrics-incremental.jsonl"
bash "$F" dispatch report --eff --root "$P" > "$T/rt2" 2>&1; has "$(cat "$T/rt2")" '增量 CI / 验收节省时长：共 2 分（1 趟，均 2.0 分；全量兜底抓到漏检 0 趟）'; c=$?
mkdir -p "$T/empty"; bash "$F" dispatch report --eff --root "$T/empty" > "$T/re" 2>&1; re=$?
has "$(cat "$T/re")" '端到端单件耗时：P50 暂无样本' && has "$(cat "$T/re")" '小时吞吐量：暂无样本' && has "$(cat "$T/re")" '暂无增量样本' && [ "$re" = 0 ]; d=$?
bash "$F" dispatch report --eff --json --root "$T/empty" > "$T/rej" 2>&1; python3 -c 'import json,sys; x=json.load(open(sys.argv[1]))["projects"][0]; assert x["e2e"]["n"]==0 and x["e2e"]["p50_s"] is None and x["throughput"]["per_hour"] is None and x["first_pass"]["pct"] is None and x["cache"]["all"]["n"]==0 and x["incremental"] is None' "$T/rej"; e=$?
mkdir -p "$CF/dispatch"; printf '%s\n%s\n%s\n' "# 注释" "$T/empty" "$T/不在了" > "$CF/dispatch/projects"
bash "$F" dispatch report --eff > "$T/reg" 2>&1; has "$(cat "$T/reg")" '·empty：' && has "$(cat "$T/reg")" '目录不在了，跳过'; f=$?
bash "$F" dispatch report 24 > "$T/ro" 2>&1; ro=$?; has "$(cat "$T/ro")" '最近 24 小时（' && ! has "$(cat "$T/ro")" 'Traceback'; g=$?
bash "$F" dispatch report 24 5 >/dev/null 2>&1; h=$?; bash "$F" dispatch report --eff 0 >/dev/null 2>&1; i=$?; bash "$F" dispatch report --eff x --nope >/dev/null 2>&1; j=$?
bash "$F" dispatch report 24 --eff >/dev/null 2>&1; k=$?; python3 "$EFF" >/dev/null 2>&1; l=$?; python3 "$EFF" 没这个 >/dev/null 2>&1; m=$?
[ "$a$b$c$d$e$f$g" = 0000000 ] && [ "$h$i$j$k$l$m" = 222222 ]; ok "效率基线报表：--eff、--eff --json 出 5 项，坏行跳过、空仓空态、登记项目逐个出、目录不在了说一声；老写法 report 24 不变，多余或不合法的参数退 2 $a$b$c$d$e$f$g $h$i$j$k$l$m" $?
rm -rf "$CF/dispatch"

# 6. 容错降级：老自检夹具只拷了部分 scripts（没有 efficiency.py）也照常 import placing、quota 并选人选机；
#    软亲和配置当关掉，说明行不说“平手优先”，试放不写热表（写不了就不写，不崩）
#    （负向核对：把 placing.py、quota.py 那两处改回无条件 import efficiency，这条直接 ImportError 红）
D="$T/noeff"; mkdir -p "$D/scripts/engines"
for f in dispatch.py placing.py places.py quota.py enginefault.py wakes.py flow.py pump_rework.py start.py forms.py fac pump.py cli_ui.py; do cp "$H/scripts/$f" "$D/scripts/"; done
cp "$H/scripts/engines/fac-path.sh" "$D/scripts/engines/"   # places.py 进口时要读它
cp -r "$H/scripts/places" "$H/scripts/compat" "$D/scripts/"   # 标签规则、compat 照真份带过来
rm -f .factory/places "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
cb noeff <<'BN'
# 没有效率模块的夹具
资源：cpu=0.1 mem=0.1。
BN
[ ! -e "$D/scripts/efficiency.py" ] || { echo "容错夹具不该有 efficiency.py"; exit 2; }
python3 - "$D/scripts" "$PWD" > "$T/noeff.out" 2>&1 <<'PYN'
import sys
sys.path.insert(0, sys.argv[1])
import placing, quota   # 缺 efficiency.py：容错导入，不抛 ImportError
root = sys.argv[2]; brief = root + "/_tmp/factory/noeff/brief.md"
r = quota.select_engine(root, "作者")
assert r["engine"] in ("enga", "engb"), r
assert "平手优先" not in r["note"], r   # 没热表就没软亲和
p = placing.place(root, "noeff", "engb", "作者", brief, register=False, local_only=True)
s = p["selected"]
assert s is not None and s["name"] == "本机", p
assert "平手优先" not in s["why"]["rule"], s["why"]
print("NOEFFOK")
PYN
has "$(cat "$T/noeff.out")" NOEFFOK; a=$?
[ "$a" = 0 ] || { echo "--缺 efficiency 容错--"; tail -30 "$T/noeff.out"; }
ok "缺 efficiency.py 容错降级：老夹具 import placing/quota 不抛、选人选机照常，软亲和当关掉 $a" "$a"

# 7. 主控侧缓存记账全覆盖：不走 engine-lib.sh 的引擎（像 opencode 自己写 usage.json）经 fac run 收尾，项目根 metrics-cache.jsonl
#    落且只落 1 行，cache_hit_pct、mode 照用量算；走 engine-lib.sh 的引擎见 FAC_CACHE_FROM_FAC=1 跳过，也不写双行。
#    （负向核对：拿掉 fac 收尾那次 record-cache → 0 行红；拿掉 engine-lib.sh 里 FAC_CACHE_FROM_FAC 的跳过 → 2 行红；
#      把 usage.json 的 camelCase 少认一个字段 → cache_hit_pct 红）
M="$PWD/_tmp/factory/metrics-cache.jsonl"
cat > "$EN/zccache" <<'EZ'
#!/usr/bin/env bash
# 假 opencode：不走 engine-lib.sh，自己把用量写进输出目录
printf '{"inputTokens":1000,"cacheRead":3000,"cacheWrite":500}\n' > "$3/usage.json"
printf '报告\n' > "$3/stdout.txt"; echo 0 > "$3/rc"; exit 0
EZ
cat > "$EN/zclib" <<'EZ'
#!/usr/bin/env bash
# 走 engine-lib.sh 的引擎：收尾照真脚本调一次 faceng_record_cache
. "$FAC_SCRIPTS/engines/engine-lib.sh"
printf '{"inputTokens":1000,"cacheRead":3000,"cacheWrite":500}\n' > "$3/usage.json"
faceng_record_cache "$3" "$(date +%s)"
printf '报告\n' > "$3/stdout.txt"; echo 0 > "$3/rc"; exit 0
EZ
chmod +x "$EN/zccache" "$EN/zclib"
cb cache1 <<'BC'
# 缓存落盘复核
资源：cpu=0.1 mem=0.1。
BC
run_cache() {   # $1=引擎  $2=期望 mode：先清热表，写一行的条件只由这一次 fac run 产生
  rm -f "$M"
  python3 "$EFF" affinity record --project "$(basename "$PWD")" --engine "$1" --host 本机 >/dev/null 2>&1
  FAC_LOCAL_RUN=on bash "$F" run "$1" cache1 "$X" 60 作者 > "$T/cache-$1.out" 2>&1
  python3 - "$M" "$1" "$2" <<'PYC'
import json, sys
p, eng, mode = sys.argv[1:4]
rows = [json.loads(l) for l in open(p, encoding="utf-8") if l.strip()]
assert len(rows) == 1, rows   # 不是 0 行（漏记），也不是 2 行（本机经 engine-lib.sh 又记一遍）
r = rows[0]
assert r["engine"] == eng and r["job"] == "cache1" and r["role"] == "作者" and r["host"], r
assert r["mode"] == mode and r["cache_hit_pct"] == 66.7, r
assert r["input_tokens"] == 1000 and r["cache_read_tokens"] == 3000 and r["cache_write_tokens"] == 500, r
assert r["wall_s"] >= 0, r
PYC
}
run_cache zccache prefix_warm > "$T/cache1.out" 2>&1; a=$?
run_cache zclib prefix_warm > "$T/cache2.out" 2>&1; b=$?
[ "$a" = 0 ] || { echo "--非 engine-lib 引擎--"; tail -8 "$T/cache1.out" | cut -c1-200; }
[ "$b" = 0 ] || { echo "--engine-lib 引擎--"; tail -8 "$T/cache2.out" | cut -c1-200; }
[ "$a$b" = 00 ]; ok "主控侧缓存记账：非 engine-lib.sh 引擎写 usage.json 后 fac run 收尾落 1 行、cache_hit_pct 与 mode 正确；经 engine-lib.sh 的引擎不重复记账 $a$b" $?
# 8. 真实增量省时 est_saved_s：pump 写 metrics-incremental 时按 scripts/ci/test-durations.txt / 历史 full 中位算整数，full 行写 0；efficiency 对缺字段的旧 incremental 行按同窗口 full_p50 - wall_s 兜底；MODES 兼容会话复用三种 mode
R2="$T/esr"; R3="$T/esr3"; mkdir -p "$R2/scripts/ci" "$R2/_tmp/factory"
python3 - "$H" "$R2" "$R3" > "$T/es.out" 2>&1 <<'PYES'
import json, os, sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import efficiency, pump
R = sys.argv[2]; R3 = sys.argv[3]
open(os.path.join(R, "scripts", "ci", "test-durations.txt"), "w", encoding="utf-8").write("# 全量估时\nsec1 200\nsec2 100\n")
r1 = pump.record_incr_metric(R, {"job": "j1", "mode": "incremental", "wall_s": 60, "result": "PASS"})
r2 = pump.record_incr_metric(R, {"job": "j2", "mode": "full", "wall_s": 300, "result": "PASS"})
assert isinstance(r1["est_saved_s"], int) and r1["est_saved_s"] == 240, r1
assert r2["est_saved_s"] == 0, r2
assert pump.INCR_TIMEOUT_S == 1800
# 旧格式缺 est_saved_s：同窗口 full 样本 300 与 incremental wall 50 -> 省 250
fd = os.path.join(R3, "_tmp", "factory"); os.makedirs(fd)
now = time.time()
with open(os.path.join(fd, "metrics-incremental.jsonl"), "w", encoding="utf-8") as f:
    f.write(json.dumps({"ts": now - 10, "job": "f", "mode": "full", "wall_s": 300}) + "\n")
    f.write(json.dumps({"ts": now - 5, "job": "i", "mode": "incremental", "wall_s": 50}) + "\n")
    f.write(json.dumps({"ts": now - 4, "job": "z", "mode": "incremental", "wall_s": 50, "est_saved_s": 0}) + "\n")
rep = efficiency.summarize(R3)
assert rep["incremental"]["saved_s"] == 250, rep["incremental"]
assert "rework_resume" in efficiency.MODES and "fork_warm" in efficiency.MODES and "warm_pool" in efficiency.MODES
assert efficiency.record_cache(R, "p", "j", "作者", "pi", "本机", R, mode="rework_resume", wall_s=1, ts=now)
print("ESOK")
PYES
has "$(cat "$T/es.out")" ESOK; a=$?
[ "$a" = 0 ] || { echo "--est_saved--"; cat "$T/es.out" | tail -8; }
bash "$F" dispatch report --eff --root "$R2" > "$T/esr.txt" 2>&1; has "$(cat "$T/esr.txt")" '增量 CI / 验收节省时长：共 4 分'; b=$?
bash "$F" dispatch report --eff --json --root "$R3" > "$T/esr3.json" 2>&1; python3 -c 'import json,sys; x=json.load(open(sys.argv[1]))["projects"][0]["incremental"]; assert x["saved_s"]==250 and x["avg_s"]==83.3, x' "$T/esr3.json"; c=$?
[ "$a$b$c" = 000 ]; ok "真实增量省时 est_saved_s：pump 按 test-durations/历史 full 中位写整数（full 写 0），efficiency 对缺字段旧行按 full_p50-wall_s 兜底汇总非零，MODES 兼容 rework_resume/fork_warm/warm_pool $a$b$c" $?

# 9. F3 停活信号（在 eff_cache 也补一份正反回归）：真 stopped_by_user（非 0 退出）回队不增 env_retries；rc=0 正常交活伪造空标记不回队；
#    handover stopped / rc=143 信号停活不增 consecutive_errors，普通失败照增
F3H="$T/effstophome"; rm -rf "$F3H" "$T/effstop"; mkdir -p "$F3H" "$T/effstop"
FAC_HOME="$F3H" python3 - "$H" "$T/effstop" > "$T/f3.out" 2>&1 <<'PYF3'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import pump, session_reuse
base = sys.argv[2]

def w(root, rel, text):
    p = os.path.join(root, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        f.write(text)

r = os.path.join(base, "r1"); os.makedirs(os.path.join(r, "_tmp", "factory", "s1", "out-engb"), exist_ok=True)
w(r, "_tmp/factory/s1/brief.md", "角色：作者\n资源：cpu=0.1 mem=0.1。\n# 任务\n")
w(r, "_tmp/factory/s1/out-engb/rc", "143\n")
w(r, "_tmp/factory/s1/out-engb/stopped_by_user", "原因：用户停\n状态：stopped_by_user（主动停止）\n")
w(r, ".factory/pump/s1.fac-rc", "143\n")
st = pump.load_state(r)
st["inflight"]["s1"] = {"pid": 0, "engine": "engb", "role": "作者", "started": time.time() - 3,
                        "worktree": r, "recovered": False, "brief_hash": pump.brief_hash("角色：作者\n资源：cpu=0.1 mem=0.1。\n# 任务\n")}
st["env_retries"] = {}
st["verdicts"] = {}; st["rounds"] = {}
try:
    pump.finalize_one(r, st, "s1", {}, step_mode=True)
except pump.Wake:
    pass
assert os.path.isfile(os.path.join(r, ".factory", "queue", "s1", "brief.md")), "真 stopped_by_user 应回队"
assert not (st.get("env_retries") or {}).get("s1"), st.get("env_retries")

r2 = os.path.join(base, "r2"); os.makedirs(os.path.join(r2, "_tmp", "factory", "s2", "out-engb"), exist_ok=True)
w(r2, "_tmp/factory/s2/brief.md", "角色：作者\n资源：cpu=0.1 mem=0.1。\n# 任务\n")
w(r2, "_tmp/factory/s2/out-engb/rc", "0\n")
w(r2, "_tmp/factory/s2/out-engb/stdout.txt", "报告\n")
w(r2, "_tmp/factory/s2/out-engb/stopped_by_user", "")
w(r2, ".factory/pump/s2.fac-rc", "0\n")
out2 = os.path.join(r2, "_tmp", "factory", "s2", "out-engb")
assert pump.stopped_by_user(r2, "s2", {"out": out2, "rc": 0}, {"engine": "engb"}, 0) is False, "rc=0 空标记不应算停活"
w(r2, "_tmp/factory/s2/out-engb/stopped_by_user", "状态：stopped_by_user\n")
assert pump.stopped_by_user(r2, "s2", {"out": out2, "rc": 0}, {"engine": "engb"}, 0) is False, "rc=0 带字标记也不应算停活"
st2 = pump.load_state(r2)
st2["inflight"]["s2"] = {"pid": 0, "engine": "engb", "role": "调研", "started": time.time() - 3,
                         "worktree": r2, "recovered": False, "brief_hash": pump.brief_hash("角色：作者\n资源：cpu=0.1 mem=0.1。\n# 任务\n")}
st2["env_retries"] = {}; st2["verdicts"] = {}; st2["rounds"] = {}
try:
    pump.finalize_one(r2, st2, "s2", {}, step_mode=True)
except pump.Wake:
    pass
assert not os.path.isfile(os.path.join(r2, ".factory", "queue", "s2", "brief.md")), "rc=0 正常交活伪造标记不应回队"

r3 = os.path.join(base, "r3"); os.makedirs(os.path.join(r3, "_tmp", "factory", "jn", "out-pi"), exist_ok=True)
w(r3, "_tmp/factory/jn/out-pi/session.jsonl", '{"type":"session","version":3,"id":"sx"}\nround=1\n')
o3 = os.path.join(r3, "_tmp", "factory", "jn", "out-pi")
rec = pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                                 {"out": o3, "rc": 0, "quota": False}, 0)
assert rec and rec.get("sid"), rec
sid = rec["sid"]
def errs():
    proj = session_reuse.load_registry()["projects"][session_reuse._project_key(r3)]
    return int((proj["sessions"].get(sid) or {}).get("consecutive_errors") or 0)
w(r3, "_tmp/factory/jn/out-pi/handover.md", "# 交接清单\n\n- 怎么停的：stopped\n")
pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                           {"out": o3, "rc": 1, "quota": False}, 1)
assert errs() == 0, errs()
os.remove(os.path.join(o3, "handover.md"))
pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                           {"out": o3, "rc": 143, "quota": False}, 143)
assert errs() == 0, errs()
pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                           {"out": o3, "rc": 1, "quota": False}, 1)
assert errs() == 1, errs()
print("F3OK")
PYF3
has "$(cat "$T/f3.out")" F3OK; a=$?
[ "$a" = 0 ] || { echo "--F3 停活信号--"; tail -12 "$T/f3.out"; }
ok "F3 停活信号（eff_cache）：真 stopped_by_user（非 0 退出）回队且不增 env_retries；rc=0 正常交活伪造空/带字标记不回队；handover stopped / rc=143 不增 consecutive_errors，普通失败照增 $a" "$a"


# 10. E2 实改体量硬记账与复盘透出：parse_shortstat / measure_wt_diff（origin/main 不存在回退 HEAD~1..HEAD）、阈值读取非法/非正回退缺省、
#     record-size CLI 正常 120 行/3 文件不超标、1500 行/15 文件超标并落盘告警、FAC_MAX_DIFF_LINES=100 生效；
#     efficiency.py report --eff --json、report.py --json/文本/--md、metrics.aggregate() 均准确透出 diff_size/oversized，无文件优雅退化为 0/无样本。
#     （负向核对：把 oversized 判断改回 False 或 CLI 去掉告警，①②红；阈值写死 1200，③红；report/metrics 不读 metrics-size.jsonl，④红）
SZR="$T/sz_root"; SZWT="$T/sz_wt"; SZC="$T/sz_custom"; SZE="$T/sz_empty"; SZJ="$T/sz_json"; SZH="$T/sz_home"
mkdir -p "$SZR" "$SZWT" "$SZE" "$SZJ" "$SZH"
git init -q "$SZWT"
git -C "$SZWT" symbolic-ref HEAD refs/heads/main
git -C "$SZWT" config user.name t
git -C "$SZWT" config user.email t@example.invalid
printf 'base\n' > "$SZWT/base.txt"
git -C "$SZWT" add -A
git -C "$SZWT" commit -qm base
git -C "$SZWT" update-ref refs/remotes/origin/main HEAD
git -C "$SZWT" checkout -q -b factory/small
python3 - "$SZWT" <<'PYSZMK'
import os, sys
root = sys.argv[1]
for i in range(3):
    with open(os.path.join(root, "small%d.txt" % i), "w", encoding="utf-8") as f:
        for j in range(40):
            f.write("small %d %d\n" % (i, j))
PYSZMK
git -C "$SZWT" add -A
git -C "$SZWT" commit -qm small
python3 "$EFF" record-size --root "$SZR" --job small --wt "$SZWT" --br factory/small > "$T/sz_small.out" 2>&1; s1=$?
! has "$(cat "$T/sz_small.out")" '【体量超标】'; s2=$?
python3 - "$SZR/_tmp/factory/metrics-size.jsonl" <<'PYSZROW'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
assert len(rows) == 1, rows
r = rows[0]
assert r["job"] == "small" and r["br"] == "factory/small" and r["role"] == "作者", r
assert (r["files"], r["insertions"], r["deletions"], r["lines"]) == (3, 120, 0, 120), r
assert r["oversized"] is False and r["max_lines"] == 1200 and r["max_files"] == 12, r
assert r["t"].endswith("Z"), r
print("SZSMALLOK")
PYSZROW
s3=$?
has "$(cat "$T/sz_small.out")" 'oversized=False'; s4=$?
[ "$s1$s2$s3$s4" = 0000 ]
ok "实改体量①：正常 120 行 / 3 文件提交 record-size 量取准确、落盘 metrics-size.jsonl，oversized=False 且不打【体量超标】 $s1$s2$s3$s4" $?

git -C "$SZWT" checkout -q -b factory/big origin/main
python3 - "$SZWT" <<'PYSZBIG'
import os, sys
root = sys.argv[1]
for i in range(15):
    with open(os.path.join(root, "big%d.txt" % i), "w", encoding="utf-8") as f:
        for j in range(100):
            f.write("big %d %d\n" % (i, j))
PYSZBIG
git -C "$SZWT" add -A
git -C "$SZWT" commit -qm big
python3 "$EFF" record-size --root "$SZR" --job big --wt "$SZWT" --br factory/big > "$T/sz_big.out" 2>&1; b1=$?
python3 - "$SZR/_tmp/factory/metrics-size.jsonl" <<'PYSZROWS'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
assert [r["job"] for r in rows] == ["small", "big"], rows
r = rows[1]
assert (r["files"], r["insertions"], r["deletions"], r["lines"]) == (15, 1500, 0, 1500), r
assert r["oversized"] is True and r["max_lines"] == 1200 and r["max_files"] == 12, r
print("SZBIGROWOK")
PYSZROWS
b2=$?
has "$(cat "$T/sz_big.out")" '【体量超标】' && has "$(cat "$T/sz_big.out")" 'files=15' && has "$(cat "$T/sz_big.out")" 'lines=1500' && has "$(cat "$T/sz_big.out")" 'fac split --graph'; b3=$?
python3 "$EFF" record-size --root "$SZJ" --job bigjson --wt "$SZWT" --br factory/big --json > "$T/sz_big.json" 2> "$T/sz_big.err"; b4=$?
python3 - "$T/sz_big.json" <<'PYSZJSON'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["job"] == "bigjson" and d["oversized"] is True and d["files"] == 15 and d["lines"] == 1500, d
print("SZBIGJSONOK")
PYSZJSON
b5=$?
has "$(cat "$T/sz_big.err")" '【体量超标】' && has "$(cat "$T/sz_big.err")" 'fac split --graph'; b6=$?
[ "$b1$b2$b3$b4$b5$b6" = 000000 ]
ok "实改体量②：1500 行 / 15 文件提交 record-size 判 oversized=True，落盘 metrics-size.jsonl 并打印【体量超标】、files、lines 与 fac split --graph；--json 输出合法 JSON、告警走标准错误 $b1$b2$b3$b4$b5$b6" $?

git -C "$SZWT" checkout -q factory/small
FAC_MAX_DIFF_LINES=100 python3 "$EFF" record-size --root "$SZC" --job custom --wt "$SZWT" --br factory/small > "$T/sz_custom.out" 2>&1; c1=$?
python3 - "$SZC/_tmp/factory/metrics-size.jsonl" "$H" <<'PYSZC'
import os, sys, json
sys.path.insert(0, os.path.join(sys.argv[2], "scripts"))
import efficiency
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
assert len(rows) == 1 and rows[0]["oversized"] is True and rows[0]["max_lines"] == 100 and rows[0]["lines"] == 120, rows
os.environ.pop("FAC_MAX_DIFF_LINES", None); os.environ.pop("FAC_MAX_DIFF_FILES", None)
assert efficiency.max_diff_lines() == 1200 and efficiency.max_diff_files() == 12
for bad in ("abc", "0", "-5", "1.5", ""):
    os.environ["FAC_MAX_DIFF_LINES"] = bad; os.environ["FAC_MAX_DIFF_FILES"] = bad
    assert efficiency.max_diff_lines() == 1200 and efficiency.max_diff_files() == 12, bad
os.environ["FAC_MAX_DIFF_LINES"] = "77"; os.environ["FAC_MAX_DIFF_FILES"] = "3"
assert efficiency.max_diff_lines() == 77 and efficiency.max_diff_files() == 3
os.environ.pop("FAC_MAX_DIFF_LINES", None); os.environ.pop("FAC_MAX_DIFF_FILES", None)
print("SZCUSTOMOK")
PYSZC
c2=$?
has "$(cat "$T/sz_custom.out")" '【体量超标】' && has "$(cat "$T/sz_custom.out")" 'lines=120'; c3=$?
python3 - "$H" "$T" <<'PYSZDEF'
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import efficiency
assert efficiency.parse_shortstat(" 3 files changed, 120 insertions(+), 5 deletions(-)") == (3, 120, 5)
assert efficiency.parse_shortstat(" 1 file changed, 1 insertion(+)") == (1, 1, 0)
assert efficiency.parse_shortstat(" 1 file changed, 2 deletions(-)") == (1, 0, 2)
assert efficiency.parse_shortstat("") == (0, 0, 0) and efficiency.parse_shortstat("坏输出") == (0, 0, 0)
r = os.path.join(sys.argv[2], "sz_nomain"); os.makedirs(r)
subprocess.run(["git", "init", "-q", r], check=True)
subprocess.run(["git", "-C", r, "symbolic-ref", "HEAD", "refs/heads/main"], check=True)
subprocess.run(["git", "-C", r, "config", "user.name", "t"], check=True)
subprocess.run(["git", "-C", r, "config", "user.email", "t@example.invalid"], check=True)
open(os.path.join(r, "a.txt"), "w", encoding="utf-8").write("a\n")
subprocess.run(["git", "-C", r, "add", "-A"], check=True)
subprocess.run(["git", "-C", r, "commit", "-qm", "a"], check=True)
open(os.path.join(r, "a.txt"), "a", encoding="utf-8").write("b\n")
subprocess.run(["git", "-C", r, "commit", "-qam", "b"], check=True)
assert efficiency.measure_wt_diff(r) == (1, 1, 0), efficiency.measure_wt_diff(r)
many = os.path.join(sys.argv[2], "sz_many"); now = time.time()
for i in range(7):
    efficiency.record_diff_size(many, "o%d" % (i + 1), "factory/o%d" % (i + 1), 15, 1500, 0, ts=now - 100 + i)
s = efficiency.diff_size_summary(many, days=7, now=now)
assert s["n"] == 7 and s["oversized_n"] == 7 and s["oversized_pct"] == 100.0, s
assert [x["job"] for x in s["oversized_jobs"]] == ["o7", "o6", "o5", "o4", "o3"], s
ded = os.path.join(sys.argv[2], "sz_dedup")
for r in range(1, 7):
    efficiency.record_diff_size(ded, "rw", "factory/rw", 15, 1400 + r * 10, 0, ts=now - 50 + r, round_no=r)
sd = efficiency.diff_size_summary(ded, days=7, now=now)
assert sd["n"] == 1 and sd["raw_n"] == 6 and sd["oversized_n"] == 1 and sd["oversized_pct"] == 100.0, sd
print("SZDEFOK")
PYSZDEF
c4=$?
[ "$c1$c2$c3$c4" = 0000 ]
ok "实改体量③：FAC_MAX_DIFF_LINES=100 自定义阈值生效（120 行判超标）；非法/非正阈值回退缺省；parse_shortstat 单复数/增删、measure_wt_diff 无 origin/main 回退 HEAD~1..HEAD、超标清单最多 5 条且按最近排序 $c1$c2$c3$c4" $?

python3 - "$H" "$SZR" <<'PYSZOLD'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import efficiency
efficiency.record_diff_size(sys.argv[2], "old", "factory-old", 1, 10, 0, ts=time.time() - 8 * 86400)
PYSZOLD
python3 "$EFF" report --eff --json --root "$SZR" > "$T/sz_eff.json" 2> "$T/sz_eff.err"; d1=$?
python3 - "$T/sz_eff.json" <<'PYSZEFF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
x = d["projects"][0]
assert x["project"] == "sz_root", x
ds = x["diff_size"]
assert ds["n"] == 2 and ds["med_lines"] == 810 and ds["p90_lines"] == 1500, ds
assert ds["oversized_n"] == 1 and ds["oversized_pct"] == 50.0, ds
assert ds["oversized_jobs"] == [{"job": "big", "files": 15, "lines": 1500}], ds
for k in ("e2e", "throughput", "first_pass", "cache", "incremental", "bad_rows"):
    assert k in x, (k, sorted(x))
print("SZEFFOK")
PYSZEFF
d2=$?
python3 "$EFF" report --eff --root "$SZR" > "$T/sz_eff.txt" 2>&1; d3=$?
has "$(cat "$T/sz_eff.txt")" '实改体量：2 件，中位 810 行，P90 1500 行，超标 1 件（50.0%）'; d4=$?
FAC_HOME="$SZH" python3 "$H/scripts/report.py" --root "$SZR" --json > "$T/sz_rep.json" 2> "$T/sz_rep.err"; d5=$?
python3 - "$T/sz_rep.json" <<'PYSZREP'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
ds = d["diff_size"]
assert ds["n"] == 2 and ds["med_lines"] == 810 and ds["p90_lines"] == 1500, ds
assert ds["oversized_n"] == 1 and ds["oversized_pct"] == 50.0, ds
assert ds["oversized_jobs"] == [{"job": "big", "files": 15, "lines": 1500}], ds
assert d["projects"][0]["diff_size"]["oversized_n"] == 1, d["projects"][0].get("diff_size")
rem = " ".join(d.get("reminders") or [])
assert "1 件" in rem and "big" in rem and "15 文件" in rem and "1500 行" in rem, rem
print("SZREPOK")
PYSZREP
d6=$?
FAC_HOME="$SZH" python3 "$H/scripts/report.py" --root "$SZR" > "$T/sz_rep.txt" 2>&1; d7=$?
has "$(cat "$T/sz_rep.txt")" '实改体量：2 件' && has "$(cat "$T/sz_rep.txt")" '提醒：实改体量超标 1 件，最重件 big（15 文件 / 1500 行）'; d8=$?
FAC_HOME="$SZH" python3 "$H/scripts/report.py" --root "$SZR" --md > "$T/sz_rep.md" 2>&1; d9=$?
has "$(cat "$T/sz_rep.md")" '实改体量：2 件' && has "$(cat "$T/sz_rep.md")" '复盘提醒：实改体量超标 1 件，最重件 big（15 文件 / 1500 行）'; d10=$?
python3 - "$H" "$SZR" <<'PYSZMET'
import os, sys, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import metrics
now = time.time()
agg = metrics.aggregate([sys.argv[2]], now - 3600, now + 60)
assert agg["oversized"] == 1, agg
assert "done" in agg and "first_pass" in agg and "handoff" in agg, agg
PYSZMET
d11=$?
FAC_HOME="$SZH" python3 "$H/scripts/report.py" --root "$SZE" > "$T/sz_empty_rep.txt" 2>&1; e1=$?
FAC_HOME="$SZH" python3 "$H/scripts/report.py" --root "$SZE" --md > "$T/sz_empty_rep.md" 2>&1; e2=$?
FAC_HOME="$SZH" python3 "$H/scripts/report.py" --root "$SZE" --json > "$T/sz_empty_rep.json" 2>&1; e3=$?
python3 "$EFF" report --eff --root "$SZE" > "$T/sz_empty_eff.txt" 2>&1; e4=$?
python3 "$EFF" report --eff --json --root "$SZE" > "$T/sz_empty_eff.json" 2>&1; e5=$?
python3 - "$T/sz_empty_rep.json" "$T/sz_empty_eff.json" "$H" "$SZE" <<'PYSZEMPTY'
import json, os, sys, time
rep = json.load(open(sys.argv[1], encoding="utf-8"))
eff = json.load(open(sys.argv[2], encoding="utf-8"))["projects"][0]
for ds in (rep["diff_size"], eff["diff_size"]):
    assert ds["n"] == 0 and ds["oversized_n"] == 0 and ds["oversized_jobs"] == [], ds
assert rep["reminders"] == [], rep.get("reminders")
sys.path.insert(0, os.path.join(sys.argv[3], "scripts"))
import metrics
agg = metrics.aggregate([sys.argv[4]], 0, time.time() + 60)
assert agg["oversized"] == 0, agg
print("SZEMPTYOK")
PYSZEMPTY
e6=$?
has "$(cat "$T/sz_empty_rep.txt")" '实改体量：无样本' && has "$(cat "$T/sz_empty_rep.md")" '实改体量：无样本' && has "$(cat "$T/sz_empty_eff.txt")" '实改体量：无样本'; e7=$?
[ "$d1$d2$d3$d4$d5$d6$d7$d8$d9$d10$d11" = 00000000000 ] && [ "$e1$e2$e3$e4$e5$e6$e7" = 0000000 ]
ok "实改体量④：efficiency.py report --eff --json、report.py --json/文本/--md、metrics.aggregate() 均准确透出 diff_size 与 oversized（2 件里 1 件超标、最重件 big），窗口外旧记录不算；无文件时全部优雅退化为 0 / 无样本 $d1$d2$d3$d4$d5$d6$d7$d8$d9$d10$d11 $e1$e2$e3$e4$e5$e6$e7" $?

# 11. 体量失败关闭：measure_wt_diff 在非 git 目录 / 路径不存在 / 单提交无 HEAD~1 且无 base / 空串 / 空白串 / None 时返回 None；
#     record-size 遇到 None 或空/空白 --wt 退出 1、不创建也不写入 metrics-size.jsonl、stderr 打清楚的中文失败提示；
#     合法仓库 0 改动仍返回 (0, 0, 0) 并正常记 0 行样本（负向核对：measure_wt_diff 末行改回 (0, 0, 0) 或 record-size 不看 None，a 红；
#     cmd_record_size 先 record_diff_size 再判断，b 红；撤回 _git_run 空串守卫后 git -C "" 回落到 git 仓根目录 zero，
#     在那里面测 measure_wt_diff("") 会变成 (0, 0, 0) 使 a 红）
SZNG="$T/sz_ng"; SZNGR="$T/sz_ng_root"; SZNGR2="$T/sz_ng_root2"; SZNGZ="$T/sz_ng_zero"
rm -rf "$SZNG" "$SZNGR" "$SZNGR2" "$SZNGZ"; mkdir -p "$SZNG" "$SZNGR" "$SZNGR2" "$SZNGZ"
python3 - "$H" "$SZNG" "$SZNGZ" > "$T/sz_ng_py.out" 2>&1 <<'PYSZNG'
import os, subprocess, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import efficiency
ng, zero = sys.argv[2], sys.argv[3]
assert efficiency.measure_wt_diff(ng) is None, efficiency.measure_wt_diff(ng)
assert efficiency.measure_wt_diff(os.path.join(ng, "nope")) is None
# 单提交、无 origin/main、无 HEAD~1：失败关闭返回 None
one = os.path.join(ng, "one")
os.makedirs(one)
for a in (["init", "-q", one], ["-C", one, "symbolic-ref", "HEAD", "refs/heads/main"],
          ["-C", one, "config", "user.name", "t"], ["-C", one, "config", "user.email", "t@example.invalid"]):
    subprocess.run(["git"] + a, check=True)
open(os.path.join(one, "a.txt"), "w", encoding="utf-8").write("a\n")
subprocess.run(["git", "-C", one, "add", "-A"], check=True)
subprocess.run(["git", "-C", one, "commit", "-qm", "one"], check=True)
assert efficiency.measure_wt_diff(one) is None, efficiency.measure_wt_diff(one)
# 合法仓库、有 origin/main、零改动：真实 diff 成功返回 (0, 0, 0)
subprocess.run(["git", "init", "-q", "-b", "main", zero], check=True)
subprocess.run(["git", "-C", zero, "config", "user.name", "t"], check=True)
subprocess.run(["git", "-C", zero, "config", "user.email", "t@example.invalid"], check=True)
open(os.path.join(zero, "base.txt"), "w", encoding="utf-8").write("base\n")
subprocess.run(["git", "-C", zero, "add", "-A"], check=True)
subprocess.run(["git", "-C", zero, "commit", "-qm", "base"], check=True)
subprocess.run(["git", "-C", zero, "update-ref", "refs/remotes/origin/main", "HEAD"], check=True)
assert efficiency.measure_wt_diff(zero) == (0, 0, 0), efficiency.measure_wt_diff(zero)
# 在 git 仓根目录（cwd=zero）测空串 / 空白串 / None：git -C "" 会回落当前进程目录，撤回 _git_run 守卫这里必红
os.chdir(zero)
assert efficiency.measure_wt_diff("") is None, efficiency.measure_wt_diff("")
assert efficiency.measure_wt_diff("   ") is None, efficiency.measure_wt_diff("   ")
assert efficiency.measure_wt_diff(None) is None, efficiency.measure_wt_diff(None)
print("SZNGPYOK")
PYSZNG
n1=$?
python3 "$EFF" record-size --root "$SZNGR" --job ng --wt "$SZNG" --br factory/ng > "$T/sz_ng_cli.out" 2> "$T/sz_ng_cli.err"; n2=$?
[ "$n2" = 1 ]; n3=$?
has "$(cat "$T/sz_ng_cli.err")" '实改体量没量出来' && has "$(cat "$T/sz_ng_cli.err")" '不写假样本'; n4=$?
{ [ ! -e "$SZNGR/_tmp/factory/metrics-size.jsonl" ]; }; n5=$?
mkdir -p "$SZNGR2/_tmp/factory"; printf '{"job":"keep"}\n' > "$SZNGR2/_tmp/factory/metrics-size.jsonl"; cp "$SZNGR2/_tmp/factory/metrics-size.jsonl" "$T/sz_ng_keep.before"
python3 "$EFF" record-size --root "$SZNGR2" --job ng2 --wt "$SZNG" --br factory/ng2 > "$T/sz_ng_cli2.out" 2> "$T/sz_ng_cli2.err"; n6=$?
cmp -s "$SZNGR2/_tmp/factory/metrics-size.jsonl" "$T/sz_ng_keep.before"; n7=$?
# 空串 / 空白串 --wt：在 $T/r 这个 git 仓里也退 1、不回落当前目录、不创建也不改写 metrics-size.jsonl
python3 "$EFF" record-size --root "$SZNGR" --job emptywt --wt "" --br factory/emptywt > "$T/sz_ng_emptywt.out" 2> "$T/sz_ng_emptywt.err"; n11=$?
[ "$n11" = 1 ]; n12=$?
has "$(cat "$T/sz_ng_emptywt.err")" '实改体量没量出来' && has "$(cat "$T/sz_ng_emptywt.err")" '不写假样本'; n13=$?
{ [ ! -e "$SZNGR/_tmp/factory/metrics-size.jsonl" ]; }; n14=$?
python3 "$EFF" record-size --root "$SZNGR2" --job spacewt --wt "   " --br factory/spacewt > "$T/sz_ng_spacewt.out" 2> "$T/sz_ng_spacewt.err"; n15=$?
cmp -s "$SZNGR2/_tmp/factory/metrics-size.jsonl" "$T/sz_ng_keep.before"; n16=$?
python3 "$EFF" record-size --root "$SZNGR" --job zero --wt "$SZNGZ" --br factory/zero > "$T/sz_ng_zero.out" 2>&1; n8=$?
python3 - "$SZNGR/_tmp/factory/metrics-size.jsonl" <<'PYSZNGZ'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
assert len(rows) == 1 and rows[0]["job"] == "zero", rows
r = rows[0]
assert (r["files"], r["insertions"], r["deletions"], r["lines"]) == (0, 0, 0, 0), r
assert r["oversized"] is False, r
print("SZNGZOK")
PYSZNGZ
n9=$?
has "$(cat "$T/sz_ng_zero.out")" 'oversized=False'; n10=$?
r=0; [ "$n1$n2$n3$n4$n5$n6$n7$n8$n9$n10$n11$n12$n13$n14$n15$n16" = 0100010000100010 ] || r=1
[ $r = 0 ] || { echo "--11 n=$n1$n2$n3$n4$n5$n6$n7$n8$n9$n10$n11$n12$n13$n14$n15$n16--"; cat "$T/sz_ng_py.out" "$T/sz_ng_cli.err" "$T/sz_ng_emptywt.err" "$T/sz_ng_spacewt.err" 2>/dev/null | tail -10; }
ok "体量失败关闭：非 git / 路径不存在 / 单提交无 base / 空串 / 空白串 / None 调 measure_wt_diff 返回 None（在 git 仓根目录也不回落当前目录）；record-size 退 1、stderr 打中文失败提示且不创建/不改写 metrics-size.jsonl；合法零改动仍返 (0,0,0) 并记 0 行样本 $n1$n2$n3$n4$n5$n6$n7$n8$n9$n10$n11$n12$n13$n14$n15$n16" $r

# 12. 仅文件数超标（files=13 > 12、lines=13 <= 1200）：record-size 判 oversized=True 并打【体量超标】与 fac split --graph，
#     落盘行 max_files=12 max_lines=1200（负向核对：oversized 只看 lines 不看 files，c 红）
SZFR="$T/sz_files_root"; SZFW="$T/sz_files_wt"; rm -rf "$SZFR" "$SZFW"; mkdir -p "$SZFW"
git init -q "$SZFW"; git -C "$SZFW" symbolic-ref HEAD refs/heads/main
git -C "$SZFW" config user.name t; git -C "$SZFW" config user.email t@example.invalid
printf 'base\n' > "$SZFW/base.txt"; git -C "$SZFW" add -A; git -C "$SZFW" commit -qm base
git -C "$SZFW" update-ref refs/remotes/origin/main HEAD
git -C "$SZFW" checkout -q -b factory/files13
python3 - "$SZFW" <<'PYSZF'
import os, sys
for i in range(13):
    with open(os.path.join(sys.argv[1], "f%02d.txt" % i), "w", encoding="utf-8") as f:
        f.write("x\n")
PYSZF
git -C "$SZFW" add -A; git -C "$SZFW" commit -qm 13files
python3 "$EFF" record-size --root "$SZFR" --job files13 --wt "$SZFW" --br factory/files13 > "$T/sz_files.out" 2>&1; f1=$?
python3 - "$SZFR/_tmp/factory/metrics-size.jsonl" <<'PYSZFR'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
assert len(rows) == 1, rows
r = rows[0]
assert (r["files"], r["insertions"], r["deletions"], r["lines"]) == (13, 13, 0, 13), r
assert r["oversized"] is True and r["max_files"] == 12 and r["max_lines"] == 1200, r
print("SZ FILE OK")
PYSZFR
f2=$?
has "$(cat "$T/sz_files.out")" '【体量超标】' && has "$(cat "$T/sz_files.out")" 'files=13' && has "$(cat "$T/sz_files.out")" 'lines=13' && has "$(cat "$T/sz_files.out")" 'fac split --graph'; f3=$?
[ "$f1$f2$f3" = 000 ]
ok "仅文件数超标：files=13 > 12、lines=13 <= 1200 时 record-size 判 oversized=True，打【体量超标】与 fac split --graph，落盘 max_files=12 $f1$f2$f3" $?

# 13. 自动巡园 prod-evidence.txt 两态：项目下无 .factory/evidence.sh 写“该项目未配置…”，存在 .factory/evidence.sh
#     写“本次自动巡园未执行 …”且不含“未配置”（负向核对：退回永远写“未配置”、忽略 evidence.sh 存在性，两态断言红）
PERT="$T/pe_two"; rm -rf "$PERT"; mkdir -p "$PERT"
python3 - "$H" "$PERT" > "$T/pe_two.out" 2>&1 <<'PYPE2'
import os, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump
dec = {"quality_level": "garden", "accept_passed": 0, "accept_total": 5, "quality_failed": []}
def run(name, has_ev):
    root = tempfile.mkdtemp(dir=T)
    os.makedirs(os.path.join(root, ".factory"))
    open(os.path.join(root, ".factory", "weeds.md"), "w", encoding="utf-8").write("# 草类台账\n")
    if has_ev:
        open(os.path.join(root, ".factory", "evidence.sh"), "w", encoding="utf-8").write("#!/bin/sh\necho x\n")
    job = pump.maybe_queue_quality_sweep(root, {}, dec, queue={}, inflight={})
    assert job, (name, "没排园丁")
    ev = os.path.join(root, "_tmp", "factory", job, "prod-evidence.txt")
    text = open(ev, encoding="utf-8").read()
    if has_ev:
        assert text == "（本次自动巡园未执行 .factory/evidence.sh，无自动线上证据）\n", repr(text)
        assert "未配置" not in text, repr(text)
    else:
        assert text == "（该项目未配置 .factory/evidence.sh，无自动线上证据）\n", repr(text)
        assert "本次自动巡园未执行" not in text, repr(text)
run("无", False)
run("有", True)
print("PETWOOK")
PYPE2
p1=$?
has "$(cat "$T/pe_two.out")" PETWOOK; p2=$?
[ "$p1$p2" = 00 ] || { echo "--13 p=$p1$p2--"; tail -10 "$T/pe_two.out"; }
ok "自动巡园 prod-evidence.txt 两态：无 .factory/evidence.sh 写“未配置”，存在 .factory/evidence.sh 写“本次自动巡园未执行…无自动线上证据”且不含“未配置” $p1$p2" $?
