echo "== 监控（metrics.py：小时指标、绕闸口径与调度采样）"
# 1. aggregate：只数收工行、审验比、合并、真绕闸（排除 ^条件 条件兑现）、交接等待、一次过（剔除环境失败/没结论）
MP="$T/mp_metrics"; MH="$T/mh_metrics"
mkdir -p "$MP/_tmp/factory" "$MH/dispatch"
python3 - "$MP" <<'PYM'
import json, os, sys, time
r = sys.argv[1]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
rows = [
    {"t": iso(now - 600), "job": "a1", "engine": "engb", "role": "作者", "wall_s": 100, "rc": 0, "ph": "end", "ver": "9.9.9"},
    {"t": iso(now - 500), "job": "a1", "engine": "engb", "role": "作者", "wall_s": 0, "rc": None, "ph": "start", "br": "fac-a1", "ver": "9.9.9"},
    {"t": iso(now - 400), "job": "a1", "engine": "engb", "role": "验收", "wall_s": 200, "rc": 0, "ph": "end", "ver": "9.9.9"},
]
open(os.path.join(fd, "cost.jsonl"), "w").write("\n".join(json.dumps(x) for x in rows) + "\n")
open(os.path.join(fd, "landed.tsv"), "w").write("%s\t9.9.9\tfac-a1\t0\t1\t0\n" % iso(now - 300))
by = ["%s\t目标\tfac-old\t急" % iso(now - 250)] + ["%s\t条件已兑现\tfac-old\tx" % iso(now - 240 - i) for i in range(50)]
open(os.path.join(fd, "bypass.tsv"), "w").write("\n".join(by) + "\n")
acc = []
for i in range(4):
    acc.append("%s\t9.9.9\tfac-n%d\tengb\tNOT_VERIFIED" % (iso(now - 380 + i), i))
acc.append("%s\t9.9.9\tfac-ok\tengb\tVERIFIED" % iso(now - 300))
acc.append("%s\t9.9.9\tfac-env\tengb\tNOT_VERIFIED\t环境失败" % iso(now - 290))
acc.append("%s\t9.9.9\tfac-ok\tengb\tVERIFIED" % iso(now - 280))
open(os.path.join(fd, "accepts.tsv"), "w").write("\n".join(acc) + "\n")
PYM
python3 - "$MP" "$H" <<'PYM2'
import os, sys, time
mp, H = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import metrics
now = time.time()
agg = metrics.aggregate([mp], now - 1000, now + 60)
assert agg["done"]["n"] == 2 and agg["done"]["sum_s"] == 300.0, agg["done"]
assert abs(agg["review_ratio"] - 2.0) < 1e-9, agg["review_ratio"]
assert agg["landed"] == 1 and agg["bypass"] == 1, (agg["landed"], agg["bypass"])
assert agg["bypass_true"] == 1 and agg["hold_resolved"] == 50, (agg["bypass_true"], agg["hold_resolved"])
assert agg["first_pass"] == {"n": 5, "pct": 20.0}, agg["first_pass"]
assert agg["inconclusive"] == 0, agg["inconclusive"]
print("METRICAGGOK")
PYM2
r1=$?
[ "$r1" = 0 ]
ok "metrics.aggregate 同口径：只数收工行、审验工时比、合并、真绕闸排除 50 条条件兑现、一次过剔除环境失败/没结论" $?

# 2. tick 到点写小时行，带 t/from/to/occ/projects 等既有字段；FAC_METRICS=off 不采不写
FAC_HOME="$MH" python3 - "$MP" "$H" <<'PYM3'
import json, os, sys, time
mp, H = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import metrics
now = time.time()
metrics.tick([mp], {}, now)
path = metrics.metrics_path()
rows = [json.loads(l) for l in open(path, encoding="utf-8") if l.strip()]
assert len(rows) == 1 and rows[0]["landed"] == 1 and rows[0]["bypass"] == 1, rows
assert rows[0]["bypass_true"] == 1 and rows[0]["hold_resolved"] == 50, rows[0]
for k in ("t", "from", "to", "occ", "places", "projects", "done", "review_ratio", "landed", "bypass", "bypass_true", "hold_resolved", "handoff", "first_pass", "inconclusive"):
    assert k in rows[0], (k, rows[0])
metrics.tick([mp], {}, now + 10)
assert len([l for l in open(path, encoding="utf-8") if l.strip()]) == 1
os.environ["FAC_METRICS"] = "off"
metrics.tick([mp], {}, now + 7200)
assert len([l for l in open(path, encoding="utf-8") if l.strip()]) == 1
print("METRICTICKOK")
PYM3
r2=$?
[ "$r2" = 0 ]
ok "metrics.tick 到点写一行小时指标（既有顶层字段齐全），未到间隔不重复写；FAC_METRICS=off 不采不写" $?

# 3. by_kind 5 维归桶 + write_rework 头部类型行
#    归桶：调研/设计→arch、审查（角色或 -审查 后缀）→review、验收/走查→test、返工/急修或同代已有作者收工行→debug、常规作者→dev；
#    失败行、start 行不算。write_rework 产的草稿第二行必须是“类型：返工（第 N 轮）”，parse_brief 认成返工。
BKP="$T/bk_by_kind"; mkdir -p "$BKP/_tmp/factory"
python3 - "$H" "$BKP" <<'PYBK'
import json, os, sys, time
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = os.path.join(root, "home")
import report, pump
fd = os.path.join(root, "_tmp", "factory")
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def row(off, job, engine, role, **kw):
    d = {"t": iso(now - off), "job": job, "engine": engine, "role": role, "wall_s": 60,
         "rc": 0, "ph": "end", "br": "fac-" + job}
    d.update(kw)
    return d
rows = [
    row(900, "r1", "g1", "调研"),
    row(890, "d1", "g1", "设计"),
    row(880, "a1-审查", "g2", "审查"),
    row(870, "a2-审查", "g2", "作者"),
    row(860, "a1-验收", "g3", "验收"),
    row(850, "a2-走查", "g3", "作者"),
    row(840, "a1", "g4", "作者", type="返工（第 1 轮）"),
    row(830, "a1", "g4", "作者", type="急修"),
    row(820, "a3", "g4", "作者"),
    row(810, "a3", "g4", "作者"),
    row(800, "a4", "g5", "作者"),
    row(790, "a4", "g5", "作者", rc=1),
    row(780, "a4", "g5", "作者", wall_s=0, rc=None, ph="start"),
]
with open(os.path.join(fd, "cost.jsonl"), "w") as f:
    for d in rows:
        f.write(json.dumps(d, ensure_ascii=False) + "\n")
snap = report.snapshot([root], now=now, days=7)
got = dict((e["engine"], e["by_kind"]) for e in snap["engines"])
want = {
    "g1": {"arch": 2, "dev": 0, "review": 0, "test": 0, "debug": 0},
    "g2": {"arch": 0, "dev": 0, "review": 2, "test": 0, "debug": 0},
    "g3": {"arch": 0, "dev": 0, "review": 0, "test": 2, "debug": 0},
    "g4": {"arch": 0, "dev": 1, "review": 0, "test": 0, "debug": 3},
    "g5": {"arch": 0, "dev": 1, "review": 0, "test": 0, "debug": 0},
}
assert got == want, (got, want)
assert all(k in got["g1"] for k in ("arch", "dev", "review", "test", "debug")), got["g1"]
thing = "加固一"
qd = os.path.join(fd, thing)
os.makedirs(qd, exist_ok=True)
with open(os.path.join(qd, "brief.md"), "w") as f:
    f.write("角色：作者\n地盘：scripts/report.py\n预估：35 分 220 行\n\n# 加固一\n\n## 判据\n- A1 [测试] x\n")
plan = {"author_job": thing, "steps": {}, "files": []}
text, path = pump.write_rework(root, {"rounds": {}}, thing, plan)
assert text.splitlines()[:2] == ["角色：作者", "类型：返工（第 1 轮）"], text.splitlines()[:3]
draft = open(path, encoding="utf-8").read()
assert draft.splitlines()[1] == "类型：返工（第 1 轮）", draft.splitlines()[:3]
assert pump.parse_brief(path)["type"] == "返工", pump.parse_brief(path)["type"]
text2, _ = pump.write_rework(root, {"rounds": {thing: 2}}, thing, plan)
assert text2.splitlines()[1] == "类型：返工（第 2 轮）", text2.splitlines()[:3]
print("BYKINDOK")
PYBK
r3=$?
[ "$r3" = 0 ]
ok "by_kind 5 维归桶精确计数（调研/设计→arch、审查与 -审查 后缀→review、验收/走查与后缀→test、返工/急修与同代已有作者行→debug、常规作者→dev，失败行和 start 行不算）；write_rework 草稿第二行写“类型：返工（第 N 轮）”，parse_brief 认成返工" $?

# 4. deliveries[]：同一条分支跨两代合入（feat/x 与 feat-x 归一）、逐笔行数/返工次数/一次过/作者工时精确隔离不串代
#    第 1 代 +100/-10、1 条 NOT_VERIFIED、作者工时 600+300；第 2 代 +20/-5、VERIFIED + 1 条环境失败（不算），作者工时 240。
DLR="$T/dl_deliveries"; mkdir -p "$DLR/_tmp/factory"
python3 - "$H" "$DLR" <<'PYDL'
import json, os, sys, time
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = os.path.join(root, "home")
import report
fd = os.path.join(root, "_tmp", "factory")
proj = os.path.basename(os.path.realpath(root))
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
T1, T2 = now - 3600.0, now - 600.0
costs = [
    {"t": iso(T1 - 900), "job": "a1", "engine": "pi", "role": "作者", "br": "feat-x", "wall_s": 600, "rc": 0, "ph": "end"},
    {"t": iso(T1 - 300), "job": "a1", "engine": "pi", "role": "作者", "br": "feat-x", "wall_s": 300, "rc": 0, "ph": "end", "type": "返工（第 1 轮）"},
    {"t": iso(T2 - 100), "job": "a1", "engine": "ea", "role": "作者", "br": "feat-x", "wall_s": 240, "rc": 0, "ph": "end"},
]
with open(os.path.join(fd, "cost.jsonl"), "w") as f:
    for d in costs:
        f.write(json.dumps(d) + "\n")
with open(os.path.join(fd, "tally.jsonl"), "w") as f:
    f.write(json.dumps({"t": iso(T1 - 250), "job": "a1", "engine": "et", "role": "作者", "br": "feat-x"}) + "\n")
landed = "%s\t9.9.9\tfeat/x\t1\t1\t0\n%s\t9.9.9\tfeat-x\t0\t1\t0\n" % (iso(T1), iso(T2))
with open(os.path.join(fd, "landed.tsv"), "w") as f:
    f.write(landed)
acc = ["%s\t9.9.9\tfeat/x\teb\tNOT_VERIFIED" % iso(T1 - 50),
       "%s\t9.9.9\tfeat-x\teb\tVERIFIED" % iso(T2 - 50),
       "%s\t9.9.9\tfeat-x\teb\t环境失败" % iso(T2 - 40)]
with open(os.path.join(fd, "accepts.tsv"), "w") as f:
    f.write("\n".join(acc) + "\n")
size = [{"t": iso(T1 - 3000), "job": "a1", "br": "feat-x", "files": 9, "insertions": 900, "deletions": 90},
        {"t": iso(T1 - 200), "job": "a1", "br": "feat-x", "files": 2, "insertions": 100, "deletions": 10},
        {"t": iso(T2 - 150), "job": "a1", "br": "feat-x", "files": 1, "insertions": 20, "deletions": 5}]
with open(os.path.join(fd, "metrics-size.jsonl"), "w") as f:
    for d in size:
        f.write(json.dumps(d) + "\n")
snap = report.snapshot([root], now=now, days=7)
got = snap["deliveries"]
want = [
    {"project": proj, "branch": "feat-x", "jobId": "a1", "workerId": "ea", "mergedAt": iso(T2), "ver": "9.9.9",
     "linesAdded": 20, "linesDeleted": 5, "filesChanged": 1, "reworkCount": 0, "firstPass": True, "wallSeconds": 240.0},
    {"project": proj, "branch": "feat/x", "jobId": "a1", "workerId": "et", "mergedAt": iso(T1), "ver": "9.9.9",
     "linesAdded": 100, "linesDeleted": 10, "filesChanged": 2, "reworkCount": 1, "firstPass": False, "wallSeconds": 900.0},
]
assert got == want, (got, want)
assert root not in json.dumps(got, ensure_ascii=False), "deliveries 里不该出现绝对路径"
with open(os.path.join(fd, "landed.tsv"), encoding="utf-8") as f:
    after = f.read()
assert after == landed, "landed.tsv 6 列格式被改动了"
assert all(len(x.split("\t")) == 6 for x in after.strip().splitlines()), after
print("DELIVOK")
PYDL
r4=$?
[ "$r4" = 0 ]
ok "deliveries 逐笔交付：feat/x 与 feat-x 归一后第 1 代 +100/-10、返工 1 次、首条验收 NOT_VERIFIED、作者工时 900，第 2 代 +20/-5、一次过、环境失败行不算、作者工时 240，两代精确隔离不串代；landed.tsv 仍是 6 列、明细里没有绝对路径" $?

# 5. from_ts/to_ts 自定义窗口：合法窗口精确过滤、ISO 与 epoch 两种写法都认；只给一头、from >= to、跨度超 366 天、认不出时间都抛 ValueError；不传时 days 行为不变
RGR="$T/rg_range"; mkdir -p "$RGR/_tmp/factory"
python3 - "$H" "$RGR" <<'PYRG'
import json, os, sys, time
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = os.path.join(root, "home")
import report
fd = os.path.join(root, "_tmp", "factory")
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
rows = [{"t": iso(now - off), "job": job, "engine": "pi", "role": "作者", "br": "fac-" + job, "wall_s": 60, "rc": 0, "ph": "end"}
        for off, job in ((9000, "j1"), (3000, "j2"), (600, "j3"))]
with open(os.path.join(fd, "cost.jsonl"), "w") as f:
    for d in rows:
        f.write(json.dumps(d) + "\n")
with open(os.path.join(fd, "landed.tsv"), "w") as f:
    f.write("%s\t9.9.9\tfac-j2\t0\t1\t0\n" % iso(now - 2000))
a, b = now - 4000.0, now - 1000.0
s_all = report.snapshot([root], now=now, days=7)
assert s_all["overview"]["total"] == 3, s_all["overview"]["total"]
assert s_all["scope"]["mode"] == "days" and s_all["to"] == iso(now), (s_all["scope"], s_all["to"])
assert len(s_all["deliveries"]) == 1, s_all["deliveries"]
s = report.snapshot([root], now=now, days=7, from_ts=iso(a), to_ts=iso(b))
assert s["overview"]["total"] == 1, s["overview"]["total"]
assert s["scope"]["mode"] == "range", s["scope"]
assert s["from"] == iso(a) and s["to"] == iso(b), (s["from"], s["to"])
assert len(s["deliveries"]) == 1, s["deliveries"]
s2 = report.snapshot([root], now=now, days=7, from_ts=a, to_ts=b)
assert s2["overview"]["total"] == 1, s2["overview"]["total"]
s3 = report.snapshot([root], now=now, days=7, from_ts=a, to_ts=now - 2500.0)
assert s3["overview"]["total"] == 1 and s3["deliveries"] == [], (s3["overview"]["total"], s3["deliveries"])
bad = [{"from_ts": a}, {"to_ts": b}, {"from_ts": b, "to_ts": a}, {"from_ts": a, "to_ts": a},
       {"from_ts": a, "to_ts": a + 400 * 86400.0}, {"from_ts": "昨天", "to_ts": b}]
for kw in bad:
    try:
        report.snapshot([root], now=now, **kw)
    except ValueError:
        continue
    raise AssertionError("非法窗口没抛 ValueError：%r" % (kw,))
print("RANGEOK")
PYRG
r5=$?
[ "$r5" = 0 ]
ok "from_ts/to_ts 自定义窗口：ISO 与 epoch 两种写法都只数窗口内的收工行和合入（range 模式、from/to 照实回写），不传时 days 照旧；只给一头、from >= to、跨度超 366 天、认不出时间都抛 ValueError" $?

# 6. FAC_ENGINES=none（大小写无关）→ 一家都不启用：返回空集，不当引擎名，也不回退去扫目录；快照里标 disabled
ENN="$T/en_none"; mkdir -p "$ENN/home/engines" "$ENN/proj/_tmp/factory"
printf '#!/bin/sh\n' > "$ENN/home/engines/engx"; chmod +x "$ENN/home/engines/engx"
python3 - "$H" "$ENN" <<'PYEN'
import json, os, sys, time
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
home, root = os.path.join(base, "home"), os.path.join(base, "proj")
os.environ["FAC_HOME"] = home
os.environ.pop("FAC_ENGINES", None)
import report
names, explicit = report._enabled_engine_set()
assert "engx" in names and explicit is False, (names, explicit)   # 没配置时照旧扫本机 engines 目录
for v in ("none", "NONE", " None ", "None"):
    os.environ["FAC_ENGINES"] = v
    assert report._enabled_engine_set() == (set(), True), (v, report._enabled_engine_set())
with open(os.path.join(home, "config"), "w") as f:
    f.write("FAC_ENGINES=none\n")
os.environ.pop("FAC_ENGINES", None)
assert report._enabled_engine_set() == (set(), True), report._enabled_engine_set()
os.environ["FAC_ENGINES"] = "none,engx"
assert report._enabled_engine_set() == (["engx"], True), report._enabled_engine_set()
now = time.time()
t = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now - 100))
with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "w") as f:
    f.write(json.dumps({"t": t, "job": "a1", "engine": "engx", "role": "作者", "br": "fac-a1",
                        "wall_s": 60, "rc": 0, "ph": "end"}) + "\n")
os.environ["FAC_ENGINES"] = "none"
off = report.snapshot([root], now=now, days=7)
os.environ["FAC_ENGINES"] = "engx"
on = report.snapshot([root], now=now, days=7)
assert [e["status"] for e in off["engines"]] == ["disabled"], off["engines"]
assert [e["status"] for e in on["engines"]] != ["disabled"], on["engines"]
print("NONEOK")
PYEN
r6=$?
[ "$r6" = 0 ]
ok "FAC_ENGINES=none（none/NONE/None/前后空白、写在本机 config 里都认）返回空集且 explicit=True，不把 none 当引擎名也不回退扫目录（没配置时照旧扫得到 engx）；快照里该引擎标 disabled，配成 engx 时不再标停用" $?

# 7. deliveries 跨代边界：第 1 代合入 T 后 10s 内第 2 代 5s 作者活收工（T+20s 合入），两代窗口互不相交
#    四类账（cost/tally/metrics-size/accepts）各归唯一一代；第 1 代 wallSeconds 严格 600、第 2 代严格 5。
OVL="$T/ov_overlap"; mkdir -p "$OVL/_tmp/factory"
python3 - "$H" "$OVL" <<'PYOV'
import json, os, sys, time
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = os.path.join(root, "home")
import report
fd = os.path.join(root, "_tmp", "factory")
proj = os.path.basename(os.path.realpath(root))
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
T1 = now - 300.0
T2 = T1 + 20.0
costs = [
    {"t": iso(T1 - 100), "job": "a1", "engine": "ea", "role": "作者", "br": "feat/ovl", "wall_s": 600, "rc": 0, "ph": "end"},
    {"t": iso(T1 + 10), "job": "a2", "engine": "eb", "role": "作者", "br": "feat-ovl", "wall_s": 5, "rc": 0, "ph": "end"},
]
with open(os.path.join(fd, "cost.jsonl"), "w") as f:
    for d in costs:
        f.write(json.dumps(d) + "\n")
tally = [
    {"t": iso(T1 - 50), "job": "a1", "engine": "et1", "role": "作者", "br": "feat/ovl"},
    {"t": iso(T1 + 15), "job": "a2", "engine": "et2", "role": "作者", "br": "feat-ovl"},
]
with open(os.path.join(fd, "tally.jsonl"), "w") as f:
    for d in tally:
        f.write(json.dumps(d) + "\n")
with open(os.path.join(fd, "landed.tsv"), "w") as f:
    f.write("%s\t9.9.9\tfeat/ovl\t1\t1\t0\n%s\t9.9.9\tfeat-ovl\t1\t1\t0\n" % (iso(T1), iso(T2)))
size = [
    {"t": iso(T1 - 30), "job": "a1", "br": "feat/ovl", "files": 3, "insertions": 600, "deletions": 60},
    {"t": iso(T1 + 12), "job": "a2", "br": "feat-ovl", "files": 1, "insertions": 5, "deletions": 1},
]
with open(os.path.join(fd, "metrics-size.jsonl"), "w") as f:
    for d in size:
        f.write(json.dumps(d) + "\n")
acc = ["%s\t9.9.9\tfeat/ovl\teb\tVERIFIED" % iso(T1 - 20),
       "%s\t9.9.9\tfeat-ovl\teb\tNOT_VERIFIED" % iso(T1 + 8)]
with open(os.path.join(fd, "accepts.tsv"), "w") as f:
    f.write("\n".join(acc) + "\n")
snap = report.snapshot([root], now=now, days=7)
got = snap["deliveries"]
assert len(got) == 2, got
d2, d1 = got
assert d1["mergedAt"] == iso(T1) and d2["mergedAt"] == iso(T2), got
assert d1["project"] == proj and d2["project"] == proj, got
assert d1["wallSeconds"] == 600.0, d1
assert d2["wallSeconds"] == 5.0, d2
assert sum(x["wallSeconds"] for x in got) == 605.0, got
assert (d1["jobId"], d1["workerId"]) == ("a1", "et1"), d1
assert (d2["jobId"], d2["workerId"]) == ("a2", "et2"), d2
assert (d1["linesAdded"], d1["linesDeleted"], d1["filesChanged"]) == (600, 60, 3), d1
assert (d2["linesAdded"], d2["linesDeleted"], d2["filesChanged"]) == (5, 1, 1), d2
assert (d1["reworkCount"], d1["firstPass"]) == (0, True), d1
assert (d2["reworkCount"], d2["firstPass"]) == (1, False), d2
print("OVERLAPOK")
PYOV
r7=$?
[ "$r7" = 0 ]
ok "deliveries 跨代边界：第 1 代 600s 合入后 10s 内第 2 代 5s 收工、T+20s 合入，严格 600/5 不串代；cost/tally/metrics-size/accepts 每笔只归唯一一代" $?

# 8. 无有效 accepts.tsv 时 reworkCount：优先按本代作者 cost 估算（返工/急修或收工数-1），无作者再用 landed 第 4 列减 1；一遍过不误报 1
RWC="$T/rw_rework"; mkdir -p "$RWC/_tmp/factory"
python3 - "$H" "$RWC" <<'PYRW'
import json, os, sys, time
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = os.path.join(root, "home")
import report
fd = os.path.join(root, "_tmp", "factory")
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
base = now - 1000.0
branches = [
    ("fix/onepass", 1), ("fix-typed", 1), ("fix-plain2", 1),
    ("fix-nocost1", 1), ("fix-nocost3", 3), ("fix-envonly", 1),
]
landed_lines = []
landed_at = {}
for i, (br, reviews) in enumerate(branches):
    T = base + i * 30.0
    landed_at[br] = T
    landed_lines.append("%s\t9.9.9\t%s\t%d\t1\t0" % (iso(T), br, reviews))
with open(os.path.join(fd, "landed.tsv"), "w") as f:
    f.write("\n".join(landed_lines) + "\n")
def cost(br, job, off, **kw):
    d = {"t": iso(landed_at[br] - off), "job": job, "engine": "e1", "role": "作者",
         "br": br, "wall_s": 100, "rc": 0, "ph": "end"}
    d.update(kw)
    return d
costs = [
    cost("fix/onepass", "one", 50),
    cost("fix-typed", "typed", 50, type="返工（第 1 轮）"),
    cost("fix-plain2", "plain2a", 50),
    cost("fix-plain2", "plain2b", 10),
    cost("fix-envonly", "envonly", 50),
]
with open(os.path.join(fd, "cost.jsonl"), "w") as f:
    for d in costs:
        f.write(json.dumps(d, ensure_ascii=False) + "\n")
want = {"fix/onepass": 0, "fix-typed": 1, "fix-plain2": 1,
        "fix-nocost1": 0, "fix-nocost3": 2, "fix-envonly": 0}
def check(tag):
    snap = report.snapshot([root], now=now, days=7)
    got = {d["branch"]: d for d in snap["deliveries"]}
    assert set(got) == set(want), (tag, got)
    counts = {br: d["reworkCount"] for br, d in got.items()}
    assert counts == want, (tag, counts, want)
    assert all(d["firstPass"] is None for d in got.values()), (tag, got)
    return got
g0 = check("no_accepts")
assert g0["fix/onepass"]["wallSeconds"] == 100.0, g0["fix/onepass"]
with open(os.path.join(fd, "accepts.tsv"), "w") as f:
    f.write("%s\t9.9.9\tfix-envonly\teb\tNOT_VERIFIED\t环境失败\n" % iso(landed_at["fix-envonly"] - 5))
check("only_skipped_accepts")
print("REWORKOK")
PYRW
r8=$?
[ "$r8" = 0 ]
ok "无有效 accepts.tsv 的 reworkCount：一遍过（landed 第 4 列=1、单条作者收工）为 0 不误报；按作者返工/急修标签与收工数-1 估算；无作者时按 landed 第 4 列减 1（3→2）；环境失败行不算有效验收" $?

# 9. ISO-8601 时区偏移：+08:00 与等价 Z 精确换算，成本行/合入行带偏移也不静默按 UTC 偏 8 小时
TZO="$T/tz_offset"; mkdir -p "$TZO/_tmp/factory"
python3 - "$H" "$TZO" <<'PYTZ'
import json, os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = os.path.join(root, "home")
import report
fd = os.path.join(root, "_tmp", "factory")
assert report.epoch("2026-12-22T08:00:00+08:00") == report.epoch("2026-12-22T00:00:00Z") == 1797897600.0
assert report.epoch("2026-12-22T00:00:00z") == 1797897600.0
assert report.epoch("2026-12-22T00:00:00") == 1797897600.0
rows = [
    ("2026-12-22T07:59:59+08:00", "j0", "fac-j0"),
    ("2026-12-22T08:00:00+08:00", "j1", "fac-j1"),
    ("2026-12-22T08:20:00+08:00", "tz1", "feat/tz"),
    ("2026-12-22T08:30:00+08:00", "j2", "fac-j2"),
    ("2026-12-22T09:00:00+08:00", "j3", "fac-j3"),
    ("2026-12-22T09:00:01+08:00", "j4", "fac-j4"),
]
with open(os.path.join(fd, "cost.jsonl"), "w") as f:
    for ts, job, br in rows:
        f.write(json.dumps({"t": ts, "job": job, "engine": "e1", "role": "作者", "br": br,
                            "wall_s": 60, "rc": 0, "ph": "end"}) + "\n")
with open(os.path.join(fd, "landed.tsv"), "w") as f:
    f.write("2026-12-22T08:30:00+08:00\t9.9.9\tfeat/tz\t1\t1\t0\n")
now = 1797940800.0
off = report.snapshot([root], now=now, from_ts="2026-12-22T08:00:00+08:00",
                      to_ts="2026-12-22T09:00:00+08:00")
z = report.snapshot([root], now=now, from_ts="2026-12-22T00:00:00Z",
                    to_ts="2026-12-22T01:00:00Z")
assert off["overview"]["total"] == 4, off["overview"]["total"]
assert z["overview"]["total"] == 4, z["overview"]["total"]
assert off["scope"]["mode"] == "range" and z["scope"]["mode"] == "range", (off["scope"], z["scope"])
assert off["from"] == z["from"] == "2026-12-22T00:00:00Z", (off["from"], z["from"])
assert off["to"] == z["to"] == "2026-12-22T01:00:00Z", (off["to"], z["to"])
assert off["deliveries"] == z["deliveries"], (off["deliveries"], z["deliveries"])
assert len(off["deliveries"]) == 1, off["deliveries"]
assert off["deliveries"][0]["branch"] == "feat/tz", off["deliveries"]
assert off["deliveries"][0]["mergedAt"] == "2026-12-22T00:30:00Z", off["deliveries"]
assert off["deliveries"][0]["wallSeconds"] == 60.0, off["deliveries"]
print("TZOK")
PYTZ
r9=$?
[ "$r9" = 0 ]
ok "ISO-8601 时区偏移：2026-12-22T08:00:00+08:00 严格等价 2026-12-22T00:00:00Z（z/无后缀也按 UTC），带偏移的成本行与合入行截窗口精确，不再静默错 8 小时" $?

# 10. #181 metrics-size.jsonl 返工按唯一分支去重：同一分支返工 6 轮在 report/efficiency/metrics 中只计 1 件（不误算为 6 件超标包）；
#     末轮修剪回阈值内后更新为不超标；跨项目同名分支互不误并
DSD="$T/ds_dedup"; mkdir -p "$DSD/projA/_tmp/factory" "$DSD/projB/_tmp/factory"
python3 - "$H" "$DSD" <<'PYDSD'
import json, os, sys, time
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = os.path.join(base, "home")
import efficiency, metrics, report

pA = os.path.join(base, "projA")
pB = os.path.join(base, "projB")
now = time.time()
# projA：同一条分支 factory/rw-big 返工 6 轮（混用 factory/rw-big 与 factory-rw-big），加上 1 条正常分支 factory/small
for r in range(1, 7):
    br = "factory/rw-big" if r % 2 else "factory-rw-big"
    efficiency.record_diff_size(pA, "rw-big", br, 15, 1400 + r * 20, 0, ts=now - 600 + r * 10, round_no=r)
efficiency.record_diff_size(pA, "small-ok", "factory/small", 3, 120, 0, ts=now - 50, round_no=1)

# projB：与 projA 同名分支 factory/rw-big（跨项目必须独立计 1 件，不可误并）
efficiency.record_diff_size(pB, "rw-big", "factory/rw-big", 14, 1300, 0, ts=now - 100, round_no=1)

snapA = report.snapshot([pA], now=now, days=7)
dsA = snapA["diff_size"]
assert dsA["n"] == 2 and dsA["raw_n"] == 7, dsA
assert dsA["oversized_n"] == 1 and dsA["oversized_pct"] == 50.0, dsA
assert dsA["oversized_jobs"] == [{"job": "rw-big", "files": 15, "lines": 1520}], dsA
assert any("超标 1 件" in x for x in snapA["reminders"]), snapA["reminders"]

effA = efficiency.diff_size_summary(pA, days=7, now=now)
assert effA["n"] == 2 and effA["raw_n"] == 7 and effA["oversized_n"] == 1 and effA["oversized_pct"] == 50.0, effA

aggA = metrics.aggregate([pA], now - 3600, now + 60)
assert aggA["oversized"] == 1, aggA

# 跨项目汇总：projA 的 factory/rw-big + projB 的 factory/rw-big + projA 的 factory/small = 3 件，超标 2 件
snapAB = report.snapshot([pA, pB], now=now, days=7)
dsAB = snapAB["diff_size"]
assert dsAB["n"] == 3 and dsAB["oversized_n"] == 2 and dsAB["oversized_pct"] == 66.7, dsAB

# 第 7 轮把 factory/rw-big 修剪回阈值以内：最终值反映为不超标（oversized_n=0）
efficiency.record_diff_size(pA, "rw-big", "factory/rw-big", 6, 300, 20, ts=now - 10, round_no=7)
snapA2 = report.snapshot([pA], now=now, days=7)
assert snapA2["diff_size"]["n"] == 2 and snapA2["diff_size"]["oversized_n"] == 0 and snapA2["diff_size"]["oversized_pct"] == 0.0, snapA2["diff_size"]
assert efficiency.diff_size_summary(pA, days=7, now=now)["oversized_n"] == 0
assert metrics.aggregate([pA], now - 3600, now + 60)["oversized"] == 0
print("DSDEDUPOK")
PYDSD
r10=$?
[ "$r10" = 0 ]
ok "#181 metrics-size.jsonl 返工按唯一分支去重：单分支 6 轮返工在 report/efficiency/metrics 均只计 1 件（超标 1/2=50%，末轮修剪回阈值内更新为 0）；跨项目同名分支不误并" $?
