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
