echo "== 厂况页"
# 这一节单独一片。公共夹具 sc_fixture 已建好假 HOME、假仓库、替身；这里再造项目：
# 正常的、缺 cost/landed 文件的、有坏行/半行/坏 state/坏 quota 的。全部时间以 ANCHOR（现在）为基准。
CF="$HOME/.config/factory"
mkdir -p "$CF/dispatch" "$CF/leases" "$CF/probe" "$T/bp"
ANCHOR="$(date +%s)"
export ANCHOR CF T H BPID="$$"
python3 - <<'PY'
import json, os, sys, time
H, CF, T, now, bpid = os.environ["H"], os.environ["CF"], os.environ["T"], int(os.environ["ANCHOR"]), int(os.environ["BPID"])
sys.path.insert(0, os.path.join(H, "scripts"))
import placing
start = placing.process_start(bpid)
def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
day0 = time.mktime(time.localtime(now)[:3] + (0, 0, 0, 0, 0, -1))
def today(offset):
    return max(day0, now - offset)
projects = []
def mk(name):
    root = os.path.join(T, "bp", name)
    projects.append(root)
    os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
    os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
    os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
    return root
p1 = mk("p_normal")
p2 = mk("p_missing")
p3 = mk("p_bad")
open(os.path.join(T, "projects.base"), "w").write("\n".join(projects) + "\n")
open(os.path.join(CF, "dispatch", "projects"), "w").write("\n".join(projects) + "\n")
open(os.path.join(CF, "dispatch", "alive"), "w").write("%d %s %d\n" % (bpid, start, now))
open(os.path.join(CF, "places"), "w").write("m1 host m1\nm2 host m2\n")
json.dump({"state": "ok", "facts": {"cpu": 4}}, open(os.path.join(CF, "probe", "m1"), "w"))
# 占用账：m1 上 3 件在跑（2+2+3=7 核，超过总 4 核）；另有一条标保留、进程没了的 ghost，不算在跑也不算占核
leases = [
    {"place": "m1", "place_type": "host", "conn": "m1", "project": "p_normal", "job": "run1", "engine": "zcode", "role": "作者", "cpu": 2, "ts": now - 600},
    {"place": "m1", "place_type": "host", "conn": "m1", "project": "p_normal", "job": "<script>alert(1)</script>", "engine": "pi", "role": "审查", "cpu": 2, "ts": now - 120},
    {"place": "m1", "place_type": "host", "conn": "m1", "project": "p_bad", "job": "badrun", "engine": "eng", "role": "验收", "cpu": 3, "ts": now - 200},
]
for i, row in enumerate(leases):
    row.update({"kind": "worker", "mem": 1, "pid": bpid, "proc_start": start})
    open(os.path.join(CF, "leases", "lease%d" % i), "w").write(json.dumps(row, ensure_ascii=False) + "\n")
ghost = {"kind": "worker", "mem": 1, "pid": 999999999, "proc_start": "", "place": "m1", "place_type": "host", "conn": "m1",
         "project": "p_normal", "job": "ghost", "engine": "zcode", "role": "作者", "cpu": 8, "ts": now - 5000,
         "held": "拉回失败", "held_ts": now - 4000}
open(os.path.join(CF, "leases", "ghost"), "w").write(json.dumps(ghost, ensure_ascii=False) + "\n")
# 队列：p_normal 有停着的 wait1、排着的 wait2；另有活着等额度的 qw
for name, role in (("wait1", "作者"), ("wait2", "审查")):
    d = os.path.join(p1, ".factory", "queue", name)
    os.makedirs(d, exist_ok=True)
    b = os.path.join(d, "brief.md")
    open(b, "w").write("角色：%s\n" % role)
    os.utime(b, (now - (300 if name == "wait1" else 120), now - (300 if name == "wait1" else 120)))
state = {"suspended": {"wait1": {"reason": "等目标 <script>alert(3)</script>"}},
         "waiting": {"wait2": "放不下：满了"}}
json.dump(state, open(os.path.join(p1, ".factory", "pump", "state.json"), "w"), ensure_ascii=False)
open(os.path.join(p3, ".factory", "pump", "state.json"), "w").write("{坏了一半")
qdir = os.path.join(p1, "_tmp", "factory", "quota-wait")
os.makedirs(qdir, exist_ok=True)
qp = os.path.join(qdir, "qw@zcode")
open(qp, "w").write("%d\t%d\tzcode\tqw\t/work\t60\t作者\t%s\n" % (now + 3600, bpid, start))
os.utime(qp, (now - 400, now - 400))
dqd = os.path.join(p3, "_tmp", "factory", "quota-wait")
os.makedirs(dqd, exist_ok=True)
dq = os.path.join(dqd, "deadq@zcode")
open(dq, "w").write("%d\t999999999\tzcode\tdeadq\t/work\t60\t作者\tgone\n" % (now - 100))
os.utime(dq, (now - 500, now - 500))
open(os.path.join(dqd, "half"), "w").write("坏\t行\n")
# cost：p_normal 近 7 天 6 条（5 成 1 败）+ 8 天前 1 条应排除；p_bad 1 条正常 + 半行/坏 JSON/坏时间/空活名
cost1 = []
for i, (job, off, wall, rc) in enumerate((("a1", 50, 60, 0), ("a2", 40, 120, 0), ("a3", 30, 180, 0),
                                           ("a4", 20, 240, 0), ("a5", 10, 300, 0), ("a6", 5, 360, 2))):
    cost1.append({"t": iso(today(off)), "job": job, "engine": "zcode", "role": "作者", "host": "host:m1",
                  "wall_s": wall, "cpu_s": None, "queued_s": 1, "rc": rc, "ver": "测"})
cost1.append({"t": iso(now - 8 * 86400), "job": "old", "engine": "zcode", "role": "作者", "host": "host:m1",
              "wall_s": 10, "rc": 0})
with open(os.path.join(p1, "_tmp", "factory", "cost.jsonl"), "w") as f:
    for r in cost1:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
with open(os.path.join(p3, "_tmp", "factory", "cost.jsonl"), "w") as f:
    f.write(json.dumps({"t": iso(today(1)), "job": "<script>alert(2)</script>", "engine": "pi", "role": "作者",
                        "host": "local", "wall_s": 10, "rc": 0}, ensure_ascii=False) + "\n")
    f.write('{"t":\n')
    f.write("不是 JSON\n")
    f.write(json.dumps({"t": "坏时间", "job": "badtime", "engine": "pi", "role": "作者", "wall_s": 5, "rc": 0}) + "\n")
    f.write(json.dumps({"t": iso(today(1)), "job": "", "engine": "pi", "role": "作者", "wall_s": 5, "rc": 0}) + "\n")
# landed：p_normal 合 2 件、p_bad 合 1 件；p_missing 没有这个文件
with open(os.path.join(p1, "_tmp", "factory", "landed.tsv"), "w") as f:
    f.write("%s\t测\tfactory-a1\n%s\t测\tfactory-a6\n" % (iso(today(40)), iso(today(30))))
with open(os.path.join(p3, "_tmp", "factory", "landed.tsv"), "w") as f:
    f.write("%s\t测\tfactory-<script>alert(2)</script>\n只有\t两列\n" % iso(today(30)))
# 工人冷却：engb 还在用完（应显示恢复时刻），enga 已过点（应显示能接活），zcode 文件写坏（当能接活）
os.makedirs(os.path.join(CF, "cooldown"), exist_ok=True)
open(os.path.join(CF, "cooldown", "engb"), "w").write("%d 五小时额度\n" % (now + 3600))
open(os.path.join(CF, "cooldown", "enga"), "w").write("%d 过期\n" % (now - 10))
open(os.path.join(CF, "cooldown", "zcode"), "w").write("坏时间 额度\n")
PY

OUT="$T/board.html"
"$F" board --out "$OUT" > "$T/path.out" 2>&1; rc=$?
[ "$rc" = 0 ] && [ "$(cat "$T/path.out")" = "$OUT" ] && [ -s "$OUT" ]; ok "fac board --out 生成 HTML 并打印路径，坏数据不报错退出（负向核对：坏文件/坏行让命令非零退或丢好数据就红）" $?
# 负向核对：把 --out 指到不存在目录里的文件也应建成，而不是打印路径却没写；临时文件不能留下
"$F" board --out "$T/newdir/a/b.html" > "$T/path2.out" 2>&1; r1=$?
[ "$r1" = 0 ] && [ -s "$T/newdir/a/b.html" ] && ! find "$T/newdir" -name '*.tmp' | grep -q .; r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "输出目录不存在会建，先写临时文件再换名不改坏旧文件（负向：留下 .tmp 或没换名就红）" $?

# 核心数字（用同一个 ANCHOR 调 collect，避免跨午夜边界）
python3 - "$H" "$ANCHOR" "$T/unit.html" <<'PY'
import os, re, sys
H, now, outp = sys.argv[1], float(sys.argv[2]), sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import board
d = board.collect(now=now)
s = d["summary"]
assert (s["running"], s["waiting"], s["done24"], s["merged24"]) == (3, 3, 6, 3), s
assert (s["failed24"], s["judge_fail24"]) == (1, 0), s
assert s["failed_reasons"] == {"没起来": 1}, s["failed_reasons"]
# 负向核对：标保留但进程没了的 ghost 不能算在跑，否则 running 会变 4、占核会变 15
assert "ghost" not in [r["job"] for r in d["running"]]
assert sorted(r["job"] for r in d["running"]) == sorted(["run1", "<script>alert(1)</script>", "badrun"])
assert [r["job"] for r in d["waiting"] if r["job"] == "ghost"] == []
pt = {r["name"]: r for r in d["project_table"]}
assert (pt["p_normal"]["done"], pt["p_normal"]["total"], pt["p_normal"]["merged"], pt["p_normal"]["rate"], pt["p_normal"]["median"]) == (5, 6, 2, "83%", 210), pt["p_normal"]
assert pt["p_normal"]["unmerged"] is None   # 不是 git 仓库：这一格查不了，留空
assert (pt["p_missing"]["done"], pt["p_missing"]["total"], pt["p_missing"]["merged"], pt["p_missing"]["rate"], pt["p_missing"]["median"], pt["p_missing"]["unmerged"]) == (0, 0, 0, "件数太少", None, 0), pt["p_missing"]
assert (pt["p_bad"]["done"], pt["p_bad"]["total"], pt["p_bad"]["merged"], pt["p_bad"]["rate"], pt["p_bad"]["median"]) == (1, 1, 1, "件数太少", 10), pt["p_bad"]
wt = {r["name"]: r for r in d["worker_table"]}
assert (wt["zcode"]["done"], wt["zcode"]["total"], wt["zcode"]["merged"], wt["zcode"]["rate"], wt["zcode"]["median"]) == (5, 6, 2, "83%", 210), wt["zcode"]
assert (wt["pi"]["done"], wt["pi"]["total"], wt["pi"]["merged"], wt["pi"]["rate"], wt["pi"]["median"]) == (1, 1, 1, "件数太少", 10), wt["pi"]
# 没用过但已启用的工人也要列出来（enga/engb 来自公共夹具），额度用完/过点分开
assert "enga" in wt and "engb" in wt, sorted(wt)
assert (wt["enga"]["done"], wt["enga"]["total"], wt["enga"]["cooldown_until"], wt["enga"]["status"]) == (0, 0, None, "能接活"), wt["enga"]
assert wt["engb"]["status"] == "额度用完" and int(wt["engb"]["cooldown_until"]) == int(now + 3600), wt["engb"]
assert wt["zcode"]["status"] == "已停用", wt["zcode"]   # zcode 干过活但不在 FAC_ENGINES 启用名单里
# 名单里写了、启动脚本已经没了的，也是已停用（负向核对：只看名单不看脚本，engmissing 会是“能接活”，红）
old_fe = os.environ.get("FAC_ENGINES")
os.environ["FAC_ENGINES"] = "enga engb engmissing"
try:
    wt2 = {r["name"]: r for r in board.collect(now=now)["worker_table"]}
    assert wt2["engmissing"]["status"] == "已停用", wt2["engmissing"]
    assert wt2["enga"]["status"] == "能接活", wt2["enga"]
finally:
    if old_fe is None:
        os.environ.pop("FAC_ENGINES", None)
    else:
        os.environ["FAC_ENGINES"] = old_fe
# 冷却按 fac cooling() 口径：过点或超过 8 天不算
assert board.read_cooldown("engb", now + 3601) is None
assert int(board.read_cooldown("engb", now)["until"]) == int(now + 3600)
# 负向核对：8 天前的 old 被 7 天窗口排除；坏行没有算成一件
assert "old" not in str(d["project_table"])
m = {x["name"]: x for x in d["machines"]}
assert [x["name"] for x in d["machines"]][0] == "local", d["machines"]
assert (m["m1"]["running"], m["m1"]["used"], m["m1"]["total"]) == (3, 7, 4), m
assert (m["m2"]["running"], m["m2"]["used"], m["m2"]["total"]) == (0, 0, None), m
assert m["local"]["running"] == 0, m["local"]
al = {a["job"]: a for a in d["alerts"]}
assert set(al) == {"wait1", "deadq"}, al
assert "停着：" in al["wait1"]["why"] and "没人等了" in al["deadq"]["why"]
ch = d["charts"]
assert (ch["done_total"], ch["failed_total"], len(ch["buckets"])) == (6, 1, 24), ch
assert ch["max_conc"] >= 3
page = board.render(d)
open(outp, "w").write(page)
# 转义与负向核对：原始 <script> 不能进页面；控制字符（ESC）也不能留下
assert "<script>alert(1)</script>" not in page and "<script>alert(2)</script>" not in page
assert "&lt;script&gt;alert(1)&lt;/script&gt;" in page
assert "&lt;script&gt;alert(3)&lt;/script&gt;" in page
assert "<script>alert" not in page
# 首行不写今天、数字不上色
assert "现在 3 件在跑，3 件在等。近 24 小时做成 6 件，合了 3 件。" in page
assert "今天做完" not in page and 'class="num"' not in page
# 两张图：标题、无 SVG 文字、字号固定 12px、图高约 160px、柱子柔和色、没做成浅色/橙色
assert "每小时做完几件（浅色是没做成的）" in page
assert "同时在跑几件 · 按做完的算" in page
assert page.count("<svg") == 2 and "<text" not in page
assert 'data-kind="bar"' in page and 'data-kind="line"' in page
assert '<circle class="conc-now"' not in page and 'class="conc-dot"' in page
assert ".conc-dot{position:absolute;width:5px;height:5px;border-radius:50%" in page   # 5x5px 真圆，宽屏不被 SVG 横向拉成椭圆
assert "--bar-done:" in page and "--bar-fail:" in page and "--bar-fail:#efc0aa" in page
assert "font-size:12px" in page and "height:118px" in page and "height:158px" not in page
assert "近 24 小时做成 6 件" in page and "最多同时有" in page
assert "UTC" in page and 'data-utc="' in page and "visibilitychange" in page and "60000" in page
# 机器：本机排第一；占满（7/4）标橙
assert "7 / 4 核" in page and 'class="meter over"' in page and "width:100.0%" in page
mslice = page.split("<h2>机器</h2>", 1)[1].split("<h2>", 1)[0]
assert mslice.index("本机") < mslice.index("m1") < mslice.index("m2")
assert "写代码" in page and "审查" in page and "验收" in page
# 在跑和在等：去掉项目列；等：等 去掉重复；按项目分组
jslice = page.split("<h2>在跑和在等</h2>", 1)[1].split("<h2>", 1)[0]
assert "<th>项目</th>" not in jslice and "等：等" not in page
assert "等：放不下：满了" in page and "等 zcode 额度恢复" in page
assert "没有要你处理的" not in page and "停着：" in page and "等额度没人等了" in page
# 按工人表现在这一列：冷却显示 + 没用过的也列
assert "额度用完，到" in page and "恢复" in page and "能接活" in page and ">已停用</td>" in page
assert "data-until=\"%d\"" % (int(now) + 3600) in page
# 短表头，手机宽度不折行
for hdr in ("<th>做成</th>", "<th>合了</th>", "<th>没合</th>", "<th>做成率</th>", "<th>通常多久</th>"):
    assert hdr in page, hdr
assert page.count("<th>做成</th>") == 2 and page.count("<th>没合</th>") == 1
for old in ("<th>做完几件</th>", "合了几件", "做成的占多少", "中间那件用了多久"):
    assert old not in page, old
assert "http://" not in page and "https://" not in page and "<img" not in page
assert "<details" not in page
print("ok")
PY
[ $? = 0 ]; ok "数字和版式：24 小时做成 6/合 3、7 天比例和中间用时、转义、UTC、内联图、60 秒刷新；数字不上色；图无缩放文字、标题和柔和色；本机排第一；去掉项目列；短表头（负向核对：ghost、旧记录、坏行混进数字、原始标签进页面、旧表头出现都红）" $?

# 本机在占用账和登记里的两个名字（local、本机）合成一行：件数和核数加在一起，总核数照写
# 负向核对：不归一就出来两行都显示“本机”，local 那行还读不到总核数；两条断言都红
mv "$CF/leases" "$T/leases.localbak"; mkdir -p "$CF/leases"
cp "$CF/places" "$T/places.localbak"
printf '本机 local -\nm1 host m1\nm2 host m2\n' > "$CF/places"
python3 - <<'PY'
import json, os
CF, T, now, bpid = os.environ["CF"], os.environ["T"], int(os.environ["ANCHOR"]), int(os.environ["BPID"])
import sys
sys.path.insert(0, os.path.join(os.environ["H"], "scripts"))
import placing
start = placing.process_start(bpid)
json.dump({"state": "ok", "facts": {"cpu": 4}}, open(os.path.join(CF, "probe", "本机"), "w"))
for i, place in enumerate(("local", "本机")):
    row = {"kind": "worker", "mem": 1, "pid": bpid, "proc_start": start, "ts": now - 100,
           "place": place, "place_type": "local" if place == "本机" else "", "conn": "",
           "project": "p_normal", "job": "home%d" % i, "engine": "zcode", "role": "作者", "cpu": 2}
    open(os.path.join(CF, "leases", "home%d" % i), "w").write(json.dumps(row, ensure_ascii=False) + "\n")
PY
python3 - "$H" "$ANCHOR" <<'PY'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import board
d = board.collect(now=float(sys.argv[2]))
ms = [m for m in d["machines"] if m["display"] == "本机"]
assert len(ms) == 1, d["machines"]
m = ms[0]
assert (m["running"], m["used"], m["total"]) == (2, 4, 4), m
page = board.render(d)
sec = page.split("<h2>机器</h2>", 1)[1].split("<h2>", 1)[0]
assert sec.count("<tr><td>本机</td>") == 1, sec
assert "4 / 4 核" in sec and "width:100.0%" in sec, sec
row = sec.split("<tr><td>本机</td>", 1)[1].split("</tr>", 1)[0]
assert 'class="meter over"' not in row, row   # 正好占满不是坏事；超过 4 核才标橙
print("ok")
PY
r1=$?
cp "$T/places.localbak" "$CF/places"
rm -rf "$CF/leases"; mv "$T/leases.localbak" "$CF/leases"
[ "$r1" = 0 ]; ok "机器表：占用账里的 local 和登记里的本机合成一行，件数、占核加总，总核数照写；正好占满不标橙（负向：两行“本机”、总核数丢了或 4/4 标橙就红）" $?

# 分口径的数：验收/审查 NO 算做成、单独数验收没过；额度用完/转进队列不算做成也不算没做成；其余按原因分
# 下面几段各看一个独立项目：先把占用账挪开，免得别的项目里的在跑活干扰图上的同时数；测完再放回
mv "$CF/leases" "$T/leases.bak"
mkdir -p "$CF/leases"
python3 - <<'PY'
import json, os, sys, time
H, CF, T, now = os.environ["H"], os.environ["CF"], os.environ["T"], int(os.environ["ANCHOR"])
sys.path.insert(0, os.path.join(H, "scripts"))
import board
root = os.path.join(T, "bp", "p_fail")
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
rows = [
    ("timeout", "zcode", "作者", 124, 30, {"rc": 124}),
    ("stop", "zcode", "作者", 143, 30, {"rc": 143}),
    ("nostart", "zcode", "作者", 127, 10, {"rc": 127}),
    ("notstart75", "zcode", "作者", 75, 10, {"rc": 75}),
    ("workererr", "zcode", "作者", 1, 10, {"rc": 1}),
    ("other", "zcode", "作者", 42, 10, {"rc": 42}),
    ("unknown", "zcode", "作者", None, 10, {}),
    ("queued", "zcode", "作者", 64, 5, {"rc": 64}),
    ("quota", "zcode", "作者", 1, 20, {"rc": 1}),
]
with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "w") as f:
    base = now - 200
    for i, (job, eng, role, rc, wall, extra) in enumerate(rows):
        d = {"t": iso(base + i * 5), "job": job, "engine": eng, "role": role, "host": "local", "wall_s": wall}
        d.update(extra)
        f.write(json.dumps(d, ensure_ascii=False) + "\n")
    for job, role in (("acc-验收", "验收"), ("rev-审查", "审查")):
        f.write(json.dumps({"t": iso(base + 80), "job": job, "engine": "pi", "role": role,
                            "host": "local", "wall_s": 20, "rc": 0}, ensure_ascii=False) + "\n")
# 额度用完标记（本轮写的） -> quota 那条不算做完也不算没做成
qo = os.path.join(root, "_tmp", "factory", "quota", "out-zcode")
os.makedirs(qo, exist_ok=True)
open(os.path.join(qo, "quota-exhausted.txt"), "w").write("x")
os.utime(os.path.join(qo, "quota-exhausted.txt"), (base + 155, base + 155))
# 验收 NO（accept.tsv）和审查 NO（stdout）都算做成了，单独数
ad = os.path.join(root, "_tmp", "factory", "acc-验收")
os.makedirs(ad, exist_ok=True)
open(os.path.join(ad, "accept.tsv"), "w").write("id\tsha\tpi\tau\t0\tNOT_VERIFIED\t1\t/tmp\tfactory-x\n")
ro = os.path.join(root, "_tmp", "factory", "rev-审查", "out-pi")
os.makedirs(ro, exist_ok=True)
open(os.path.join(ro, "stdout.txt"), "w").write("看了\n结论：NO\n")
open(os.path.join(CF, "dispatch", "projects"), "w").write(root + "\n")
d = board.collect(now=float(now))
s = d["summary"]
assert (s["done24"], s["failed24"], s["judge_fail24"]) == (2, 7, 2), s
assert d["charts"]["failed_reasons"] == {"超时": 1, "中途停掉": 1, "没起来": 2, "工人报错退出": 1, "其他": 1, "原因没记": 1}, d["charts"]["failed_reasons"]
pt = d["project_table"][0]
assert (pt["done"], pt["total"]) == (2, 9), pt   # 11 条记录里 2 条没真干活的被排除
page = board.render(d)
assert "没做成 7 件：超时 1、中途停掉 1、没起来 2、工人报错退出 1、其他 1、原因没记 1。" in page
assert "验收没过 2 件" in page
assert "没做成 7 件：超时 1、中途停掉 1、没起来 2、工人报错退出 1、其他 1、原因没记 1。" in page
# 负向核对：额度用完要是算成没做成或做成，这几处都会变
print("ok")
PY
[ $? = 0 ]; ok "分口径的数：验收/审查 NO 算做成并单独数验收没过（2 件）；额度用完、转进队列不计；没做成按超时/中途停掉/没起来/工人报错退出/其他/原因没记分（负向：口径错了数字就红）" $?

# 小时内最高值：按开始、结束时刻扫，不取整点那一刻；t 是结束时刻，wall_s 是时长
python3 - <<'PY'
import json, math, os, sys, time
H, CF, T, now = os.environ["H"], os.environ["CF"], os.environ["T"], int(os.environ["ANCHOR"])
sys.path.insert(0, os.path.join(H, "scripts"))
import board
hour_floor = math.floor(now / 3600.0) * 3600.0
base = hour_floor - 2 * 3600.0
root = os.path.join(T, "bp", "p_conc")
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def row(job, t, wall):
    return {"t": iso(t), "job": job, "engine": "zcode", "role": "作者", "host": "local", "wall_s": wall, "rc": 0}
# A 在桶开始前就开始了、桶开始后 100 秒结束（t 是结束）；B 在 A 结束以后才开始。桶内最高 1
# C、D 在桶中段重叠；整点取 0 或 1 都不是 2
rows = [row("A", base + 100, 600), row("B", base + 200, 50),
        row("C", base + 1200, 600), row("D", base + 1500, 600)]
with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "w") as f:
    for r in rows:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
open(os.path.join(CF, "dispatch", "projects"), "w").write(root + "\n")
# 负向核对：整点那一刻（桶起点）只有 A 一件，最高值是 2
assert board.bucket_max_conc([(base - 500, base + 100), (base + 300, base + 900)], base, base + 3600) == 1
assert board.bucket_max_conc([(base + 100, base + 900), (base + 300, base + 700)], base, base + 3600) == 2
d = board.collect(now=float(now))
b = [x for x in d["charts"]["buckets"] if int(x["t0"]) == int(base)]
assert len(b) == 1 and b[0]["conc"] == 2, d["charts"]["buckets"]
assert d["charts"]["max_conc"] == 2, d["charts"]["max_conc"]
assert d["summary"]["done24"] == 4, d["summary"]
page = board.render(d)
assert "最多同时有 2 件在跑" in page
# 负向核对：把 t 当开始算（不扣 wall_s）A、B 会重叠成 2 而 C、D 也在 => 数字不对，或者按整点取样取不到 2
print("ok")
PY
[ $? = 0 ]; ok "同时在跑每个桶取这一小时内最高值：按开始/结束时刻扫，t 是结束、wall_s 是时长；整点不在跑、小时中间重叠也要算到（负向：按整点取样或搞反起止就红）" $?

# 调度室采的 running.tsv 优先于账本：每个桶取采样最高值；没采样的桶留空，线段不跨过去；小标题写明从几点有记录
# 负向核对：还用账本算 max_conc 就不是 3；空桶画成 0 或线段跨过去、漏标题，这几条红
python3 - <<'PY'
import json, math, os, sys, time
H, CF, T, now = os.environ["H"], os.environ["CF"], os.environ["T"], int(os.environ["ANCHOR"])
sys.path.insert(0, os.path.join(H, "scripts"))
import board
root = os.path.join(T, "bp", "p_sample")
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
# 账本上这小时有 4 件重叠；采样最高只有 3。图要是还按账本画，max_conc 就不是 3
hour_floor = math.floor(now / 3600.0) * 3600.0
base = hour_floor - 2 * 3600.0   # 第 21 桶（0 起）；上一桶有记录、下一桶空、当前桶有记录
with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "w") as f:
    for i in range(4):
        f.write(json.dumps({"t": iso(base + 1800 + i * 10), "job": "ledger%d" % i, "engine": "zcode", "role": "作者",
                            "host": "local", "wall_s": 1800, "rc": 0}, ensure_ascii=False) + "\n")
first = base - 3600 + 120
samples = [(first, 2), (base + 300, 1), (base + 1500, 3), (base + 2500, 2), (float(now), 1)]
with open(os.path.join(CF, "dispatch", "running.tsv"), "w") as f:
    f.write("坏行\n")
    for t, n in samples:
        f.write("%.3f\t%d\n" % (t, n))
    f.write("不是时刻\t2\n")
open(os.path.join(CF, "dispatch", "projects"), "w").write(root + "\n")
d = board.collect(now=float(now))
ch = d["charts"]
assert ch["conc_source"] == "sample", ch
assert ch["buckets"][20]["conc"] == 2, ch["buckets"][20]
assert ch["buckets"][21]["conc"] == 3, ch["buckets"][21]
assert ch["buckets"][22]["conc"] is None, ch["buckets"][22]
assert ch["buckets"][23]["conc"] == 1, ch["buckets"][23]
assert ch["max_conc"] == 3, ch["max_conc"]
assert int(ch["sample_start"]) == int(first), ch
page = board.render(d)
assert "起有记录" in page and "按做完的算" not in page
assert "没有采样记录" in page
assert page.count('<polyline class="conc"') == 1, page[page.find('aria-label="近 24 小时同时在跑'):page.find('aria-label="近 24 小时同时在跑') + 5000]
line_svg = page.split('aria-label="近 24 小时同时在跑的件数"', 1)[1].split("</svg>", 1)[0]
poly = line_svg.split('<polyline class="conc" points="', 1)[1].split('"', 1)[0]
assert "235.000" not in poly and "225.000" not in poly, poly   # 第 22 桶没有采样，不能连到当前桶
assert '<line class="conc"' in line_svg   # 当前桶只剩一个采样点，画成本桶内的小段，不跨空桶
print("ok")
PY
r1=$?
rm -f "$CF/dispatch/running.tsv"
[ "$r1" = 0 ]; ok "同时在跑：有调度室采样就用 running.tsv，每桶取最高；没采样的桶留空不跨线，标题写从几点有记录（负向：还按账本、空桶连线或漏标题就红）" $?

# 等着的活：没开工不显示 —，手机上整项不写；只有“排着”的补原因
python3 - <<'PY'
import os, sys, time
H, CF, T, now = os.environ["H"], os.environ["CF"], os.environ["T"], int(os.environ["ANCHOR"])
sys.path.insert(0, os.path.join(H, "scripts"))
import board
root = os.path.join(T, "bp", "p_wait")
os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "pump"), exist_ok=True)
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
for name, age in (("fresh", 10), ("stale", 600)):
    d = os.path.join(root, ".factory", "queue", name)
    os.makedirs(d, exist_ok=True)
    b = os.path.join(d, "brief.md")
    open(b, "w").write("角色：作者\n")
    os.utime(b, (now - age, now - age))
open(os.path.join(CF, "dispatch", "projects"), "w").write(root + "\n")
d = board.collect(now=float(now))
page = board.render(d)
assert "刚排上，马上派" in page
assert "排了 10 分钟，原因没记" in page
assert "—" not in page.split("<h2>在跑和在等</h2>", 1)[1].split("<h2>", 1)[0]
# 没开工的项在手机上不写：空单元格带 empty，移动端样式隐藏整项
assert 'class="empty" data-label=""' in page and "table.stack td.empty{display:none}" in page
print("ok")
PY
[ $? = 0 ]; ok "在等：没开工的留空（手机隐藏整项，不写 —）；只写排着的按 5 分钟界补“刚排上，马上派”/“排了 N 分钟，原因没记”（负向：原始 — 或排着漏出就红）" $?

# 项目表“没合”：写代码的活做成了、对应分支还没合也没清掉；git 限时 2 秒，超时留空
python3 - <<'PY'
import json, os, subprocess, sys, time
H, CF, T, now = os.environ["H"], os.environ["CF"], os.environ["T"], int(os.environ["ANCHOR"])
sys.path.insert(0, os.path.join(H, "scripts"))
import board
root = os.path.join(T, "bp", "p_git")
os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
subprocess.run(["git", "init", "-q", root], check=True)
open(os.path.join(root, "a"), "w").write("x\n")
subprocess.run(["git", "-C", root, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "add", "-A"], check=True)
subprocess.run(["git", "-C", root, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-qm", "init"], check=True)
for br in ("factory/g1", "factory/g2", "other"):
    subprocess.run(["git", "-C", root, "branch", br], check=True)
def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "w") as f:
    for i, job in enumerate(("g1", "g2", "g3")):
        f.write(json.dumps({"t": iso(now - 100 + i), "job": job, "engine": "zcode", "role": "作者",
                            "host": "local", "wall_s": 10, "rc": 0}) + "\n")
with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), "w") as f:
    f.write("%s\t测\tfactory-g2\n" % iso(now - 50))
open(os.path.join(CF, "dispatch", "projects"), "w").write(root + "\n")
d = board.collect(now=float(now))
pt = d["project_table"][0]
# g1 分支还在、没合过 -> 数 1；g2 已合、g3 分支已清 -> 不算
assert pt["unmerged"] == 1, pt
page = board.render(d)
assert "没合" in page and "<th>项目</th><th>做成</th><th>合了</th><th>没合</th>" in page
# 超时/读不了：留空，不写 —
orig_run = board.subprocess.run
def boom(*a, **k):
    raise subprocess.TimeoutExpired(a[0] if a else "git", 2)
board.subprocess.run = boom
try:
    assert board.local_branches(root) is None
finally:
    board.subprocess.run = orig_run
# 直接核对超时这个项目这格留空：把 collect 里的分支读取替成 None
orig_lb = board.local_branches
board.local_branches = lambda r: None
try:
    d2 = board.collect(now=float(now))
    assert d2["project_table"][0]["unmerged"] is None, d2["project_table"]
    p2 = board.render(d2)
    row = p2.split("factory-g1", 1)
    # 项目表里 p_git 这一行有 6 格，第 4 格没合是空的
    import re
    tbl = p2.split("<h3>按项目</h3>", 1)[1].split("<h3>", 1)[0]
    m = re.search(r"<tr><td>p_git</td><td>3</td><td>1</td><td>(.*?)</td><td>", tbl)
    assert m and m.group(1) == "", m.group(0) if m else tbl
finally:
    board.local_branches = orig_lb
print("ok")
PY
[ $? = 0 ]; ok "按项目的没合列：写代码做成了、分支还在且没合也没清才数；已合/分支已清不算；git 超时这格留空不写 —（负向：把已合或已清也数进去、超时写 0/— 就红）" $?

# 空数据：没有一件活时该显示的字，不能是空块
python3 - "$H" <<'PY'
import os, sys, tempfile
H = sys.argv[1]
home = tempfile.mkdtemp()
os.environ["FAC_HOME"] = home
sys.path.insert(0, os.path.join(H, "scripts"))
import board
d = board.collect()
p = board.render(d)
assert d["summary"]["running"] == 0 and d["summary"]["waiting"] == 0
assert "现在 0 件在跑，0 件在等。近 24 小时做成 0 件，合了 0 件。" in p
assert "没有要你处理的" in p and "没有在跑或等着的活" in p
assert "最近 24 小时还没有做完的记录" in p and "没做成 0 件" in p
print("ok")
PY
[ $? = 0 ]; ok "空数据：没有要你处理的、没有在跑或等着的、24 小时无记录（负向：仍显示块或报错就红）" $?

# 超过 20 行：先 20 行，其余进 details（先恢复最初的三个项目和占用账）
cp "$T/projects.base" "$CF/dispatch/projects"
rm -rf "$CF/leases"; mv "$T/leases.bak" "$CF/leases"
python3 - "$T/bp/p_missing" "$ANCHOR" <<'PY'
import os, sys
root, now = sys.argv[1], float(sys.argv[2])
q = os.path.join(root, ".factory", "queue")
for i in range(22):
    d = os.path.join(q, "many%02d" % i)
    os.makedirs(d, exist_ok=True)
    b = os.path.join(d, "brief.md")
    open(b, "w").write("角色：作者\n")
    os.utime(b, (now - 100 - i, now - 100 - i))
PY
"$F" board --out "$T/many.html" > "$T/many.out" 2>&1; r1=$?
python3 - "$T/many.html" <<'PY'
import re, sys
p = open(sys.argv[1], encoding="utf-8").read()
assert "<details>" in p and "点开看" in p and "还有 8 行" in p, p[:200]
first = p.split("<details>", 1)[0]
rows = re.findall(r'<tr>\s*<td class="job"', first)
assert len(rows) == 20, len(rows)
assert "many21" in p.split("<details>", 1)[1]
print("ok")
PY
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "多于 20 行先显示 20 行，其余点开看（负向：超过 20 条全铺在外面或少于 20 条就红）" $?

# 默认输出跟着 FAC 本机配置目录，路径是 ~/.config/factory/board/index.html
r1="$(env -u FAC_HOME "$F" board 2>&1)"; r2=$?
[ "$r2" = 0 ] && [ "$r1" = "$CF/board/index.html" ] && [ -s "$CF/board/index.html" ]; r3=$?
[ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "默认写 ~/.config/factory/board/index.html，跟着 FAC 本机配置目录走（负向核对：写到别处或没写文件就红）" $?

# --serve（不给钥匙）：只听 127.0.0.1、默认/指定端口、只给 / 和 /health、GET/HEAD、响应头、别的路径 404、/health 只回 ok
PORT="$(python3 - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
SSH_CONNECTION= SSH_CLIENT= SSH_TTY= DISPLAY= WAYLAND_DISPLAY= XDG_CURRENT_DESKTOP= DESKTOP_SESSION= "$F" board --serve "$PORT" > "$T/serve.out" 2>&1 & SPID=$!
python3 - "$PORT" <<'PY'
import http.client, json, os, socket, sys, time
port = int(sys.argv[1])
for _ in range(100):
    try:
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=0.5)
        c.request("GET", "/health")
        r = c.getresponse(); r.read(); c.close()
        if r.status == 200:
            break
    except OSError:
        time.sleep(0.05)
else:
    raise SystemExit("serve 没起来")
def get(method, path):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    c.request(method, path)
    r = c.getresponse(); body = r.read(); hdr = {k.lower(): v for k, v in r.getheaders()}; c.close()
    return r.status, hdr, body
for method, path, want in (("GET", "/", 200), ("HEAD", "/", 200), ("GET", "/health", 200),
                           ("GET", "/nope", 404), ("GET", "/index.html", 404), ("GET", "/favicon.ico", 404),
                           ("POST", "/", 405)):
    st, h, body = get(method, path)
    assert st == want, (method, path, st, want)
    assert h.get("cache-control") == "no-store", h
    assert h.get("referrer-policy") == "no-referrer", h
    assert h.get("x-robots-tag") == "noindex", h
    assert h.get("x-content-type-options") == "nosniff", h
    if method == "HEAD":
        assert body == b"", method
    if path == "/" and method == "GET":
        assert "厂况" in body.decode("utf-8", "replace")
    if path == "/health":
        assert body == b"ok\n" and "厂况" not in body.decode("utf-8", "replace")
# 只听本机：Linux 看 /proc/net/tcp 的监听地址必须是 0100007F；别的系统用非回环地址连一下应被拒
if os.path.exists("/proc/net/tcp"):
    hp = "%04X" % port
    found = False
    for line in open("/proc/net/tcp", encoding="utf-8").read().splitlines()[1:]:
        f = line.split()
        if len(f) > 3 and f[1].endswith(":" + hp) and f[3] == "0A":
            assert f[1].startswith("0100007F:"), f[1]
            found = True
    assert found, "没看到监听"
else:
    try:
        host = socket.gethostbyname(socket.gethostname())
    except OSError:
        host = "127.0.0.1"
    if host != "127.0.0.1":
        s = socket.socket(); s.settimeout(0.5)
        try:
            s.connect((host, port)); raise SystemExit("监听了非本机地址")
        except OSError:
            pass
        finally:
            s.close()
print("ok")
PY
r1=$?
kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null
grep -q '浏览器直接打开' "$T/serve.out"; r2=$?
! grep -q 'ssh -L' "$T/serve.out"; r3=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "board --serve 只听 127.0.0.1，/health 不带钥匙只回 ok 不带数据，别的路径 404，带 Referrer-Policy 等安全头；本机启动说直接打开（负向：绑定 0.0.0.0、漏头、/health 泄数据、漏打开提示或本机也教 ssh -L 都红）" $?

# 打开提示按环境分：有 SSH_CONNECTION 且没桌面才教穿透；有桌面或不是 ssh 都当本机（负向核对：只看 SSH_CONNECTION 不看桌面，第一条断言红）
python3 - "$H" <<'PY'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import board
assert board.remote_shell({"SSH_CONNECTION": "x"}) is True
assert board.remote_shell({"SSH_CONNECTION": "x", "DISPLAY": ":0"}) is False
assert board.remote_shell({"SSH_CONNECTION": "x", "XDG_CURRENT_DESKTOP": "GNOME"}) is False
assert board.remote_shell({}) is False
orig = board.remote_shell
try:
    board.remote_shell = lambda env=None: True
    assert "ssh -L" in board.serve_open_hint(8790) and "反向代理" in board.serve_open_hint(8790)
    board.remote_shell = lambda env=None: False
    assert "浏览器直接打开" in board.serve_open_hint(8790) and "ssh -L" not in board.serve_open_hint(8790)
finally:
    board.remote_shell = orig
print("ok")
PY
r1=$?
SSH_CONNECTION='10.0.0.2 1111 10.0.0.3 22' SSH_CLIENT=x SSH_TTY=/dev/pts/1 DISPLAY= WAYLAND_DISPLAY= XDG_CURRENT_DESKTOP= DESKTOP_SESSION= "$F" board --serve 0 > "$T/serve-remote.out" 2>&1 & SPID3=$!
i=0; while [ "$i" -lt 300 ] && ! grep -q 'ssh -L' "$T/serve-remote.out" 2>/dev/null; do sleep 0.1; i=$((i+1)); done
grep -q '工厂在远程机器上' "$T/serve-remote.out" && grep -q 'ssh -L' "$T/serve-remote.out" && grep -q '反向代理' "$T/serve-remote.out"; r2=$?
! grep -q '浏览器直接打开' "$T/serve-remote.out"; r3=$?
kill "$SPID3" 2>/dev/null; wait "$SPID3" 2>/dev/null
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; r=$?; [ $r = 0 ] || { echo "--打开提示 判断=$r1 远程=$r2 没串=$r3 等了 $i 次--"; tail -5 "$T/serve-remote.out"; }
[ $r = 0 ]; ok "打开提示：远程无桌面教 ssh -L/已有隧道或反代，有 SSH 但有桌面仍算本机（负向：判断反了或漏一句就红）" $?

# 钥匙访问：没钥匙/错钥匙/坏 cookie 一律 404；/?k=对种 cookie 302 到 /，cookie 对能开；/health 免钥匙；日志抹掉 ?k=
KEY="$(python3 -c 'print("k" * 32)')"
KF="$T/keyfile"
printf '%s\n' "$KEY" > "$KF"; chmod 600 "$KF"
PORT2="$(python3 - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
"$F" board --serve "$PORT2" --key-file "$KF" > "$T/servekey.out" 2>&1 & SPID2=$!
python3 - "$PORT2" "$KEY" <<'PY'
import hashlib, http.client, os, socket, sys, time
port, key = int(sys.argv[1]), sys.argv[2]
for _ in range(100):
    try:
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=0.5)
        c.request("GET", "/health")
        r = c.getresponse(); r.read(); c.close()
        if r.status == 200:
            break
    except OSError:
        time.sleep(0.05)
else:
    raise SystemExit("带钥匙 serve 没起来")
def get(method, path, cookie=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    hdr = {}
    if cookie is not None:
        hdr["Cookie"] = cookie
    c.request(method, path, headers=hdr)
    r = c.getresponse(); body = r.read(); h = {k.lower(): v for k, v in r.getheaders()}; c.close()
    return r.status, h, body
# /health 不要钥匙，只回 ok
st, h, body = get("GET", "/health")
assert st == 200 and body == b"ok\n", (st, body)
assert b"\xe5\x8e\x82\xe5\x86\xb5" not in body and key.encode() not in body
assert h.get("referrer-policy") == "no-referrer", h
# 没有钥匙 404，不透露
for path in ("/", "/nope", "/index.html"):
    st, h, body = get("GET", path)
    assert st == 404 and b"\xe5\x8e\x82\xe5\x86\xb5" not in body, (path, st, body)
    assert "set-cookie" not in h, h
# 错钥匙 404，不种 cookie
st, h, body = get("GET", "/?k=" + "x" * 32)
assert st == 404 and "set-cookie" not in h and b"\xe5\x8e\x82\xe5\x86\xb5" not in body, (st, h, body)
# 对的钥匙：302 /，cookie=钥匙 sha256，HttpOnly/Secure/SameSite=Lax/一年
st, h, body = get("GET", "/?k=" + key)
assert st == 302 and h.get("location") == "/", (st, h)
c = h.get("set-cookie", "")
dig = hashlib.sha256(key.encode("utf-8")).hexdigest()
assert ("fac_board=" + dig) in c, c
for part in ("HttpOnly", "Secure", "SameSite=Lax", "Max-Age=31536000", "Path=/"):
    assert part in c, (part, c)
assert h.get("referrer-policy") == "no-referrer" and body == b"", (h, body)
# cookie 对能开；GET/HEAD 都行
cookie = "fac_board=" + dig
for method, want in (("GET", 200), ("HEAD", 200)):
    st, h, body = get(method, "/", cookie)
    assert st == want, (method, st)
    assert h.get("referrer-policy") == "no-referrer", h
    if method == "HEAD":
        assert body == b""
    else:
        assert "厂况" in body.decode("utf-8", "replace")
# cookie 错 404，不透露
for ck in ("fac_board=deadbeef", "other=1", "fac_board=" + "0" * 64):
    st, h, body = get("GET", "/", ck)
    assert st == 404 and b"\xe5\x8e\x82\xe5\x86\xb5" not in body and "set-cookie" not in h, (ck, st)
# 其他路径带对 cookie 还是 404
st, h, body = get("GET", "/nope", cookie)
assert st == 404 and b"\xe5\x8e\x82\xe5\x86\xb5" not in body
# 其他路径带对 ?k 也不发 cookie，不透露
st, h, body = get("GET", "/nope?k=" + key)
assert st == 404 and "set-cookie" not in h
# 点击错钥匙的 PATH 也 404
st, h, body = get("GET", "/?k=" + key + "x")
assert st == 404 and "set-cookie" not in h
print("ok")
PY
r1=$?
sleep 0.2
grep -q "$KEY" "$T/servekey.out" && r2=1 || r2=0
grep -q 'k=\*\*\*' "$T/servekey.out" && r3=0 || r3=1
kill "$SPID2" 2>/dev/null; wait "$SPID2" 2>/dev/null
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "钥匙访问：对的 ?k= 302 到 / 并种 sha256 cookie（HttpOnly/Secure/SameSite=Lax/一年），cookie 对 GET/HEAD 能开；没有/错钥匙/错 cookie 一律 404 不透露；/health 免钥匙只回 ok；访问日志抹掉钥匙（负向：漏一种或日志里有钥匙就红）" $?

# 钥匙文件：权限不是 600 或太短拒绝启动并说怎么改，报错里不放钥匙
KS="$T/keyshort"; KX="$T/key644"
printf 'short-key\n' > "$KS"; chmod 600 "$KS"
printf '%s\n' "$KEY" > "$KX"; chmod 644 "$KX"
python3 - "$F" "$KS" "$KX" "$KEY" <<'PYKR'
import subprocess, sys
F, KS, KX, KEY = sys.argv[1:5]
def run(path):
    try:
        p = subprocess.run([F, "board", "--serve", "0", "--key-file", path],
                           capture_output=True, text=True, timeout=3)
        return p.returncode, p.stdout + p.stderr, False
    except subprocess.TimeoutExpired:
        return 0, "started server", True
r1, o1, t1 = run(KS)
r2, o2, t2 = run(KX)
assert not t1 and not t2, ("钥匙不合格时不该启动服务", t1, t2)
assert r1 != 0 and r2 != 0, (r1, r2)
assert ("至少" in o1 or "24" in o1) and "short-key" not in o1, o1
assert "600" in o2 and "chmod" in o2, o2
assert KEY not in o1 + o2, "报错里出现了钥匙"
assert "http://" not in o1 + o2, o1 + o2
print("ok")
PYKR
[ $? = 0 ]; ok "钥匙文件太短或权限不是 600 拒绝启动并说明怎么改（至少 24 个字符、chmod 600），报错不打印钥匙（负向：照样启动、没告诉怎么改或泄露钥匙就红）" $?

# 30 秒缓存、同时来几个请求只生成一次（直接核 PageCache，不真的等 30 秒）
python3 - "$H" <<'PY'
import os, sys, threading, time
H = sys.argv[1]
sys.path.insert(0, os.path.join(H, "scripts"))
import board
calls = [0]
def fake(out=None, now=None):
    calls[0] += 1
    time.sleep(0.2)
    return "<!doctype html>ok", {}
orig = board.generate
board.generate = fake
try:
    c = board.PageCache(None)
    out = []
    ts = [threading.Thread(target=lambda: out.append(c.get())) for _ in range(4)]
    for t in ts: t.start()
    for t in ts: t.join()
    assert calls[0] == 1 and len(out) == 4, calls
    c.ts = time.time() - 31
    c.get()
    assert calls[0] == 2, calls
    c.get()
    assert calls[0] == 2, calls
finally:
    board.generate = orig
print("ok")
PY
[ $? = 0 ]; ok "页面数据 30 秒内复用，超过 30 秒再生成；同时 4 个请求只生成 1 次（负向：不加锁会生成 4 次，或者永远不刷新都红）" $?

# 复盘同源：两个项目、跨天冷却（+3 天）、限流/超时/引擎故障与 5/6/7 列混合 accepts.tsv；
# fac report --all --json 与 board.py 同源快照/数据 API 的总派工、fail_kind 分桶、按引擎统计、验收一次过率必须 100% 一致；
# 跨天冷却显示 MM-DD HH:MM（原因），当天保持 HH:MM；dispatch.held 的等额度时间也同口径
RP="$T/repfix"; mkdir -p "$RP"
python3 - "$T" "$CF" "$ANCHOR" <<'PYRP'
import json, os, sys, time
T, CF, now = sys.argv[1], sys.argv[2], int(sys.argv[3])
def iso(t):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def wjson(path, rows):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        for r in rows:
            f.write((r if isinstance(r, str) else json.dumps(r, ensure_ascii=False)) + "\n")
def wlines(path, rows):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        for r in rows:
            f.write(r + "\n")
p1, p2 = os.path.join(T, "rep_p1"), os.path.join(T, "rep_p2")
fd1, fd2 = os.path.join(p1, "_tmp", "factory"), os.path.join(p2, "_tmp", "factory")
cost1 = [
    {"t": iso(now - 500), "job": "a1", "engine": "enga", "role": "作者", "br": "factory-a1", "wall_s": 100, "rc": 0, "ph": "end", "fail_kind": "", "host_cores": 4},
    {"t": iso(now - 450), "job": "a2", "engine": "engb", "role": "作者", "br": "factory-a2", "wall_s": 50, "rc": 1, "ph": "end", "fail_kind": "quota", "host_cores": 4},
    {"t": iso(now - 400), "job": "a3", "engine": "enga", "role": "验收", "br": "factory-a3", "wall_s": 30, "rc": 1, "ph": "end", "fail_kind": "timeout", "host_cores": 4},
    {"t": iso(now - 350), "job": "a4", "engine": "engb", "role": "作者", "br": "factory-a4", "wall_s": 20, "rc": 75},
]
start1 = [{"t": iso(now - 600), "job": "a1", "engine": "enga", "role": "作者", "br": "factory-a1", "wall_s": 0, "rc": None, "ph": "start"}]
wjson(os.path.join(fd1, "cost.jsonl"), start1 + cost1 + ["坏行"])
wjson(os.path.join(fd1, "tally.jsonl"), [
    {"t": iso(now - 600), "job": "a1", "engine": "enga", "role": "作者", "br": "factory-a1"},
    {"t": iso(now - 500), "job": "a2", "engine": "engb", "role": "作者", "br": "factory-a2"},
    {"t": iso(now - 450), "job": "a3", "engine": "enga", "role": "作者", "br": "factory-a3"},
    {"t": iso(now - 400), "job": "a4", "engine": "engb", "role": "作者", "br": "factory-a4"},
])
wlines(os.path.join(fd1, "landed.tsv"), ["%s\t测\tfactory-a1" % iso(now - 100), "%s\t测\tfactory-a2" % iso(now - 200)])
wlines(os.path.join(fd1, "bypass.tsv"), ["%s\t目标\tfactory-a1\tx" % iso(now - 100)])
wlines(os.path.join(fd1, "accepts.tsv"), [
    "%s\t测\tfactory-a1\tenga\tNOT_VERIFIED" % iso(now - 500),
    "%s\t测\tfactory-a1\tenga\tVERIFIED\t\ta1-验收" % iso(now - 490),
    "%s\t测\tfactory-a2\tenga\tVERIFIED\t环境失败" % iso(now - 480),
    "%s\t测\tfactory-a2\tenga\tVERIFIED\t\ta2-验收" % iso(now - 470),
    "%s\t测\tfactory-a3\tenga\tINCONCLUSIVE\t没结论" % iso(now - 460),
    "%s\t测\tfactory-a3\tenga\tINCONCLUSIVE" % iso(now - 450),
    "%s\t测\tfactory-a4\tenga\t环境失败" % iso(now - 440),
    "%s\t测\tfactory-a4\tenga\tVERIFIED\t\ta4-验收" % iso(now - 430),
    "坏行",
])
cost2 = [
    {"t": iso(now - 300), "job": "b1", "engine": "engb", "role": "作者", "br": "factory-b1", "wall_s": 40, "rc": 1, "ph": "end", "fail_kind": "engine_fault"},
    {"t": iso(now - 250), "job": "b2", "engine": "enga", "role": "作者", "br": "factory-b2", "wall_s": 60, "rc": 0, "ph": "end", "fail_kind": ""},
    {"t": iso(now - 200), "job": "b3", "engine": "engb", "role": "作者", "br": "factory-b3", "wall_s": 10, "rc": 1, "ph": "end", "fail_kind": "worker"},
]
wjson(os.path.join(fd2, "cost.jsonl"), cost2)
wjson(os.path.join(fd2, "tally.jsonl"), [
    {"t": iso(now - 300), "job": "b1", "engine": "engb", "role": "作者", "br": "factory-b1"},
    {"t": iso(now - 250), "job": "b2", "engine": "enga", "role": "作者", "br": "factory-b2"},
    {"t": iso(now - 200), "job": "b3", "engine": "engb", "role": "作者", "br": "factory-b3"},
])
wlines(os.path.join(fd2, "landed.tsv"), ["%s\t测\tfactory-b2" % iso(now - 150)])
wlines(os.path.join(fd2, "accepts.tsv"), [
    "%s\t测\tfactory-b1\tenga\tNOT_VERIFIED\t\tb1-验收" % iso(now - 250),
    "%s\t测\tfactory-b1\tenga\tNOT_VERIFIED\t\tb1-验收" % iso(now - 240),
    "%s\t测\tfactory-b2\tenga\tVERIFIED\t\tb2-验收" % iso(now - 230),
    "%s\t测\tfactory-b3\tenga\tNOT_VERIFIED\t环境失败" % iso(now - 220),
    "%s\t测\tfactory-b3\tenga\tVERIFIED\t\tb3-验收" % iso(now - 210),
])
os.makedirs(os.path.join(CF, "dispatch"), exist_ok=True)
open(os.path.join(CF, "dispatch", "projects"), "w").write(p1 + "\n" + p2 + "\n")
os.makedirs(os.path.join(CF, "cooldown"), exist_ok=True)
until_cross = now + 3 * 86400 + 3600
day_end = time.mktime(time.localtime(now)[:3] + (23, 59, 59, 0, 0, -1))
until_same = now + max(1, min(300, int(day_end - now) - 1)) if day_end - now >= 2 else now + 1
open(os.path.join(CF, "cooldown", "enga"), "w").write("%d 周额度用完\n" % until_cross)
open(os.path.join(CF, "cooldown", "engb"), "w").write("%d 当日额度\n" % until_same)
cross_exp = time.strftime("%m-%d %H:%M", time.localtime(until_cross)) + "（周额度用完）"
same_day = time.strftime("%Y-%m-%d", time.localtime(until_same)) == time.strftime("%Y-%m-%d", time.localtime(now))
same_exp = time.strftime("%H:%M", time.localtime(until_same)) if same_day else time.strftime("%m-%d %H:%M", time.localtime(until_same)) + "（当日额度）"
json.dump({"now": now, "until_cross": until_cross, "until_same": until_same, "same_day": same_day,
           "cross_exp": cross_exp, "same_exp": same_exp, "p1": p1, "p2": p2},
          open(os.path.join(T, "repmeta.json"), "w"), ensure_ascii=False)
print("fixture ok", cross_exp, same_exp)
PYRP
bash "$F" report --all --json > "$T/repjson.txt" 2> "$T/repjson.err"; rj=$?
python3 - "$T" "$H" <<'PYRPT'
import json, os, sys
T, H = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import board, report, dispatch, time
meta = json.load(open(os.path.join(T, "repmeta.json"), encoding="utf-8"))
rep = json.load(open(os.path.join(T, "repjson.txt"), encoding="utf-8"))
ov = rep["overview"]
assert ov["total"] == 7 and ov["done"] == 2 and ov["completion_rate"] == 28.6, ov
assert ov["fail_kinds"] == {"quota": 1, "engine_fault": 1, "timeout": 1, "stopped": 0, "env": 1, "worker": 1}, ov["fail_kinds"]
assert ov["merged"] == 3 and ov["bypass"] == 1, (ov["merged"], ov["bypass"])
assert ov["first_pass"] == {"n": 7, "passed": 4, "pct": 57.1, "rework_rounds": 4}, ov["first_pass"]
eng = {e["engine"]: e for e in rep["engines"]}
assert (eng["enga"]["total"], eng["enga"]["done"], eng["enga"]["timeout"], eng["enga"]["median_s"]) == (3, 2, 1, 60.0), eng["enga"]
assert eng["enga"]["first_pass"] == {"n": 3, "passed": 1, "pct": 33.3}, eng["enga"]["first_pass"]
assert (eng["engb"]["total"], eng["engb"]["quota"], eng["engb"]["engine_fault"], eng["engb"]["median_s"]) == (4, 1, 1, 30.0), eng["engb"]
assert eng["engb"]["first_pass"] == {"n": 4, "passed": 3, "pct": 75.0}, eng["engb"]["first_pass"]
assert eng["enga"]["cooldown_text"] == meta["cross_exp"] and "（周额度用完）" in eng["enga"]["cooldown_text"], eng["enga"]["cooldown_text"]
assert eng["engb"]["cooldown_text"] == meta["same_exp"], eng["engb"]["cooldown_text"]
if meta["same_day"]:
    assert len(eng["engb"]["cooldown_text"]) == 5 and "-" not in eng["engb"]["cooldown_text"], eng["engb"]["cooldown_text"]
pr = {p["project"]: p for p in rep["projects"]}
assert (pr["rep_p1"]["total"], pr["rep_p1"]["merged"]) == (4, 2) and pr["rep_p1"]["first_pass"] == {"n": 4, "passed": 2, "pct": 50.0}, pr.get("rep_p1")
assert pr["rep_p1"]["top_rework_branch"] == "factory-a1", pr["rep_p1"]
assert (pr["rep_p2"]["total"], pr["rep_p2"]["merged"]) == (3, 1) and pr["rep_p2"]["first_pass"] == {"n": 3, "passed": 2, "pct": 66.7}, pr.get("rep_p2")
assert pr["rep_p2"]["top_rework_branch"] == "factory-b1" and pr["rep_p2"]["top_rework_count"] == 2, pr["rep_p2"]
# 同源对照：board.report_snapshot 与 board.collect()['report'] 必须和 report --json 同口径 100% 一致
b = board.report_snapshot(now=float(meta["now"]), days=7.0)
c = board.collect(now=float(meta["now"]))["report"]
for other in (b, c):
    assert other["overview"]["total"] == ov["total"], other["overview"]
    assert other["overview"]["fail_kinds"] == ov["fail_kinds"], other["overview"]["fail_kinds"]
    assert other["overview"]["merged"] == ov["merged"] and other["overview"]["bypass"] == ov["bypass"], other["overview"]
    assert other["overview"]["first_pass"] == ov["first_pass"], other["overview"]["first_pass"]
    oe = {e["engine"]: e for e in other["engines"]}
    for name in ("enga", "engb"):
        for k in ("total", "done", "rate", "quota", "engine_fault", "timeout", "stopped", "env", "worker", "median_s", "first_pass", "cooldown_text"):
            assert oe[name][k] == eng[name][k], (name, k, oe[name][k], eng[name][k])
    op = {p["project"]: p for p in other["projects"]}
    for name in ("rep_p1", "rep_p2"):
        for k in ("total", "done", "completion_rate", "merged", "bypass", "first_pass", "top_rework_branch", "top_rework_count"):
            assert op[name][k] == pr[name][k], (name, k, op[name][k], pr[name][k])
# 看板页面：跨天显示 MM-DD HH:MM（原因），当天保持 HH:MM
d = board.collect(now=float(meta["now"]))
page = board.render(d)
assert meta["cross_exp"] in page, meta["cross_exp"]
assert meta["same_exp"] in page, meta["same_exp"]
assert 'data-until="%d"' % int(meta["until_cross"]) in page
# dispatch.held 的等额度时间同口径（跨天 + 原因、当天 HH:MM）
dp = os.path.join(T, "rep_disp"); os.makedirs(os.path.join(dp, "_tmp", "factory", "quota-wait"), exist_ok=True)
import placing
pid = os.getpid(); st = placing.process_start(pid)
for name, eng, until in (("qcross@enga", "enga", meta["until_cross"]), ("qsame@engb", "engb", meta["until_same"])):
    open(os.path.join(dp, "_tmp", "factory", "quota-wait", name), "w").write("%d\t%d\t%s\t%s\t/work\t60\t作者\t%s\n" % (until, pid, eng, name.split("@")[0], st))
lines = dispatch.held(dp)
assert any("等额度：qcross，enga 额度用完，到 %s 自动接着跑" % meta["cross_exp"] in x for x in lines), lines
assert any("等额度：qsame，engb 额度用完，到 %s 自动接着跑" % meta["same_exp"] in x for x in lines), lines
print("REPSNAPOK")
PYRPT
r1=$?
bash "$F" report --all > "$T/reptxt.txt" 2>&1
python3 - "$T/reptxt.txt" <<'PYRTXT'
import json, os, sys
p = open(sys.argv[1], encoding="utf-8").read()
meta = json.load(open(os.path.join(os.path.dirname(sys.argv[1]), "repmeta.json"), encoding="utf-8"))
lines = p.splitlines()
def row(eng):
    return [x for x in lines if x.startswith(eng + " ") or x.startswith(eng + "\t")]
assert any(meta["cross_exp"] in x for x in row("enga")), row("enga")
assert any(meta["same_exp"] in x for x in row("engb")), row("engb")
if meta["same_day"]:
    assert meta["same_exp"] != meta["cross_exp"] and meta["same_exp"] in row("engb")[0], row("engb")
PYRTXT
r2=$?
[ "$rj" = 0 ] && [ ! -s "$T/repjson.err" ] && [ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "复盘同源：2 项目 + 跨天冷却 + 限流/超时/故障 + 5/6/7 列混合 accepts → fac report --all --json 与 board 同源快照/数据 API 的总派工、fail_kind 分桶、按引擎统计、验收一次过率 100% 一致；跨天冷却含 MM-DD HH:MM（原因）、当天保持 HH:MM，看板页与 dispatch.held 同口径" $?
