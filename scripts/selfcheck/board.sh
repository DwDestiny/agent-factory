echo "== 厂况页"
# 沙箱 TMPDIR 常落在主仓 _tmp 下：换短 TMPDIR 防 Chrome SingletonSocket 路径超长，也挡住 git 向上认成主仓
_tmp="${TMPDIR:-}"
if [ "${#_tmp}" -gt 40 ]; then export TMPDIR="/tmp"; fi
if [ -n "${T:-}" ]; then export GIT_CEILING_DIRECTORIES="${GIT_CEILING_DIRECTORIES:+$GIT_CEILING_DIRECTORIES:}$T"; fi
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
# 冷却目录里的日志和临时文件不是工人：report/board 都不能把它们列出来（负向核对：列出来就红）
open(os.path.join(CF, "cooldown", "recovered.log"), "w").write("2026-12-20T00:00:00Z\tenga\t周额度用完\n")
open(os.path.join(CF, "cooldown", "engb.tmp"), "w").write("%d 写一半\n" % (now + 60))
open(os.path.join(CF, "cooldown", ".hidden"), "w").write("%d 隐藏\n" % (now + 60))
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
# 冷却目录里的 recovered.log、*.tmp、隐藏文件不当工人列出来
assert not [n for n in wt if n in ("recovered.log", "engb.tmp", ".hidden")], sorted(wt)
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
# 首行不写今天、数字不上色；五层结构与 5 张北极星 KPI
assert "现在 3 件在跑，3 件在等。近 24 小时做成 6 件，合了 3 件。" in page
assert "今天做完" not in page and 'class="num"' not in page
for layer in ("1", "2", "3", "4", "5"):
    assert 'data-layer="%s"' % layer in page, layer
html_part = page.split('<script type="application/json"')[0]
assert html_part.count('class="card kpi"') == 5, html_part.count('class="card kpi"')
assert page.count('class="delta ') >= 5
for text in ("吞吐与合并", "验收一次过率", "交付节拍 P50", "失败浪费", "真绕闸", "条件兑现", "缓存命中", "增量省时"):
    assert text in page, text
# 视觉令牌、深浅双主题、系统字体与等宽数字
for tok in ("--bg:#FAF9F7", "--surface:#FFFFFF", "--surface-2:#F3F2EE", "--ink:#18181B", "--muted:#646873",
            "--line:#E6E4DF", "--ok:#15803D", "--warn:#B45309", "--err:#B91C1C", "--info:#1D4ED8",
            "--bg:#111214", "--surface:#191B1F", "prefers-color-scheme: dark", "tabular-nums",
            "PingFang SC", "--container-max:1240px", "max-width:var(--container-max)", "position:sticky"):
    assert tok in page, tok
# 顶栏与纯 SVG 图：无 SVG <text>、热区可 Tab、本地时区 data-utc、60 秒静默刷新、导出/复制
assert html_part.count("<svg") == 2 and "<text" not in html_part
assert 'data-kind="bar"' in page and ('data-kind="fp"' in page or 'data-kind="line"' in page)
assert 'tabindex="0"' in page and 'conc-dot' in page and 'fp-dot' in page
assert "近 24 小时" in page and "近 7 天" in page and "近 30 天" in page and "按版本" in page
assert "全部项目" in page and "版本对比" in page and "导出复盘 .md" in page and "复制 JSON" in page
assert "UTC" in page and 'data-utc="' in page and "visibilitychange" in page and "60000" in page
assert "/api/data" in page and "board-data" in page and "<script type=\"application/json\" id=\"board-data\">" in page
# 第二层：机器本机排第一、超配 7/4 切红条与保留刻度；告警、在跑排队分组
assert "7 / 4 核" in page and 'class="bar over"' in page and "reserve-tick" in page
assert page.index('data-machine="local"') < page.index('data-machine="m1"') < page.index('data-machine="m2"')
assert "写代码" in page and "badge role" in page
assert "等：放不下：满了" in page and "等 zcode 额度恢复" in page
assert "没有要你处理的" not in html_part and "停着：" in page and "等额度没人等了" in page
assert "<th>项目</th>" not in page.split('id="live-slot"', 1)[1].split('</section>', 1)[0]
# 第三层：失败 6 桶 + 质量闭环；第四/五层：冷却带 data-utc、项目可下钻、没合列
for label in ("限流", "引擎故障", "超时", "被停", "环境", "工人", "外部不可控", "质量/超时", "返工热点", "待拔根", "过程打分" if False else "要求"):
    assert label in page, label
assert "额度用完，到" in page and "恢复" in page and "能接活" in page and "已停用" in page
assert 'data-until="%d"' % (int(now) + 3600) in page and 'data-kind="cooldown"' in page
assert 'class="project-link" data-project="p_normal"' in page and "没合" in page
assert "健康分" in page and "一次过率" in page and "缓存命中 / Token" in page
# F7 渲染层负向断言：短表头精确清单、工人表 12 列表头/列数与数值落位、项目表 9 列短表头、旧文案/旧表头不许再现
wtbl = page.split('<table id="worker-table">', 1)[1].split('</table>', 1)[0]
clean = lambda x: __import__('html').unescape(re.sub(r'<[^>]+>', '', x)).strip()
wths = [clean(x) for x in re.findall(r'<th\b[^>]*>(.*?)</th>', wtbl.split('</thead>', 1)[0], re.S)]
assert wths == ["引擎 ⇅", "家族", "状态（本地时区冷却）", "健康分 ⇅", "并发（有效/静态）", "完成 / 合并 ⇅",
                "跑成率 ⇅", "失败拆解", "一次过率 ⇅", "审验有效率", "中位耗时 ⇅", "缓存命中 / Token ⇅"], wths
wbody = wtbl.split('<tbody>', 1)[1]
for ra in re.findall(r'<tr\b[^>]*>(.*?)</tr>', wbody, re.S):
    tds = re.findall(r'<td\b[^>]*>(.*?)</td>', ra, re.S)
    assert len(tds) == 12, (len(tds), tds[:2])
zrow = re.search(r'<tr data-engine="zcode">(.*?)</tr>', wtbl, re.S)
assert zrow, "缺 zcode 工人行"
ztds = [clean(x) for x in re.findall(r'<td\b[^>]*>(.*?)</td>', zrow.group(1), re.S)]
assert len(ztds) == 12, ztds
assert ztds[5] == "5 / 2", ztds
assert ztds[6] == "83.3%", ztds
ptbl = page.split('<table id="project-table">', 1)[1].split('</table>', 1)[0]
pths = [clean(x) for x in re.findall(r'<th\b[^>]*>(.*?)</th>', ptbl.split('</thead>', 1)[0], re.S)]
assert pths == ["项目", "派工", "完成率", "合并", "没合", "一次过率", "返工最多分支", "待拔根", "增量熔断"], pths
assert ptbl.count('<th>没合</th>') == 1, ptbl.count('<th>没合</th>')
for old in ("<th>做成</th>", "<th>做完几件</th>", "合了几件", "做成的占多少", "中间那件用了多久",
            "今天做完", "没做成 7 件："):
    assert old not in page, old
assert "http://" not in page and "https://" not in page and "<img" not in page
# --out 静态内嵌 board-data 合法 JSON，预置 1d/7d/30d 与项目列表
import json as _json
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', page, re.S)
assert m, "没有内嵌 board-data"
bd = _json.loads(m.group(1))
assert set(bd["snapshots"].keys()) >= {"1", "7", "30"}, bd["snapshots"].keys()
assert "p_normal" in bd["project_names"]
print("ok")
PY
[ $? = 0 ]; ok "数字和版式：24 小时做成 6/合 3、7 天比例和中间用时、转义、UTC、内联图、60 秒刷新；数字不上色；图无缩放文字、标题和柔和色；本机排第一；去掉项目列；短表头（负向核对：ghost、旧记录、坏行混进数字、原始标签进页面、旧表头出现都红）" $?

# F2 负向回归：双项目各 1 条占用账，collect(project='p1') 与 /api/data?project=p1 的 running 只含 p1、summary.running==1，不得出现 p2；
# 机器资源池保留全机占用（2 条/4 核）时，副标题必须写明“全机占用”，不能冒充项目占用。
python3 - "$H" "$T" "$ANCHOR" <<'PYF2'
import http.client, json, os, sys, tempfile, threading
H, T, now = sys.argv[1], sys.argv[2], int(sys.argv[3])
tmp = tempfile.mkdtemp(prefix="f2-", dir=T)
cf = os.path.join(tmp, "cf")
os.environ["FAC_HOME"] = cf
sys.path.insert(0, os.path.join(H, "scripts"))
import board, placing
roots = []
for name in ("p1", "p2"):
    r = os.path.join(tmp, name)
    os.makedirs(os.path.join(r, "_tmp", "factory"), exist_ok=True)
    os.makedirs(os.path.join(r, ".factory", "pump"), exist_ok=True)
    os.makedirs(os.path.join(r, ".factory", "queue"), exist_ok=True)
    roots.append(r)
os.makedirs(os.path.join(cf, "dispatch"), exist_ok=True)
os.makedirs(os.path.join(cf, "leases"), exist_ok=True)
open(os.path.join(cf, "dispatch", "projects"), "w").write("\n".join(roots) + "\n")
start = placing.process_start(os.getpid())
for i, name in enumerate(("p1", "p2")):
    row = {"kind": "worker", "mem": 1, "pid": os.getpid(), "proc_start": start,
           "place": "local", "place_type": "local", "conn": "", "project": name,
           "job": "run-" + name, "engine": "zcode", "role": "作者", "cpu": 2, "ts": now - 60}
    open(os.path.join(cf, "leases", "lease%d" % i), "w").write(json.dumps(row, ensure_ascii=False) + "\n")
d1 = board.collect(now=float(now), project="p1")
assert [r["project"] for r in d1["running"]] == ["p1"], d1["running"]
assert d1["summary"]["running"] == 1, d1["summary"]
assert "p2" not in json.dumps(d1["running"], ensure_ascii=False)
assert d1.get("machines_full") is True, d1.get("machines_full")
m = {x["name"]: x for x in d1["machines"]}
assert (m["local"]["running"], m["local"]["used"]) == (2, 4), m
page = board.render(d1)
live_sec = page.split('id="live-slot"', 1)[1].split("</section>", 1)[0]
assert "全机占用" in live_sec, live_sec[:500]
srv = board.make_server(0, os.path.join(tmp, "out.html"))
port = srv.server_address[1]
th = threading.Thread(target=srv.serve_forever, daemon=True)
th.start()
try:
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
    c.request("GET", "/api/data?project=p1")
    resp = c.getresponse(); body = resp.read(); c.close()
    assert resp.status == 200, resp.status
    api = json.loads(body.decode("utf-8"))
    assert [r["project"] for r in api["running"]] == ["p1"], api["running"]
    assert api["summary"]["running"] == 1, api["summary"]
    assert "p2" not in json.dumps(api["running"], ensure_ascii=False)
    assert api.get("machines_full") is True, api.get("machines_full")
finally:
    srv.shutdown(); srv.server_close()
print("ok")
PYF2
[ $? = 0 ]; ok "F2 按项目筛选不泄漏别的项目在跑：collect(project=p1) 与 /api/data?project=p1 的 running 只含 p1、summary.running==1，机器池全机占用副标题写“全机占用”（负向：p2 还在 running 或数字是全局就红）" $?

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
sec = page.split('id="live-slot"', 1)[1].split("</section>", 1)[0]
assert sec.count('data-machine="local"') == 1, sec
assert "4 / 4 核" in sec and "width:100.0%" in sec, sec
row = sec.split('data-machine="local"', 1)[1].split('class="machine-row"', 1)[0]
assert 'class="bar over"' not in row, row   # 正好占满不是坏事；超过 4 核才标红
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
assert "失败浪费 6 桶" in page and "超时" in page and "限流" in page
import re
html_part = page.split('<script type="application/json"')[0]
fail_rows = re.findall(r'<div class="fail-row"><span>(.*?)</span>.*?<span class="muted">(.*?)</span></div>', html_part)
assert fail_rows == [("限流", "0 次 · 0 秒"), ("引擎故障", "0 次 · 0 秒"), ("超时", "1 次 · 30 秒"),
                     ("被停", "1 次 · 30 秒"), ("环境", "1 次 · 10 秒"), ("工人", "5 次 · 55 秒")], fail_rows
assert "浪费工时合计 2.1 分（外部 10 秒 / 质量 1.9 分）；真绕闸 0 次，条件兑现 0 次（不混算）。" in html_part
open(os.path.join(T, "p_fail.html"), "w", encoding="utf-8").write(page)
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
assert page.split('<script type="application/json"')[0].count("<svg") == 2 and "趋势与根因" in page
assert 'data-utc="' in page and "本地时区" in page
# F7 采样空桶不连线：构造 24 个小时桶，第 20/21 桶有值、第 22 桶空、第 23 桶单点；
# 线段只能在 20-21 连成一段 polyline，第 23 桶画单点 line，绝不能跨空桶连到 22/23
import copy, re
d2 = copy.deepcopy(d)
hour_floor = math.floor(float(now) / 3600.0) * 3600.0
buckets = []
for i in range(24):
    conc = 2 if i == 20 else (3 if i == 21 else (1 if i == 23 else None))
    buckets.append({"t0": hour_floor - (23 - i) * 3600.0, "done": 0, "fail_ext": 0, "fail_work": 0,
                    "merged": 0, "conc": conc, "first_pass_pct": None})
d2["report"]["days"] = 1.0
d2["report"]["scope"] = {"mode": "days", "days": 1.0, "ver": "", "tz": "UTC"}
d2["report"]["series"] = {"granularity": "hour", "buckets": buckets}
p2 = board.render(d2)
html2 = p2.split('<script type="application/json"')[0]
line_svg = html2.split('aria-label="近 24 小时同时在跑的件数"', 1)[1].split("</svg>", 1)[0]
assert line_svg.count('<polyline class="conc"') == 1, line_svg
assert '<path class="conc"' not in line_svg, line_svg
poly = line_svg.split('<polyline class="conc" points="', 1)[1].split('"', 1)[0]
assert len(poly.split()) == 2, poly
assert "235.000" not in poly and "225.000" not in poly, poly
assert line_svg.count('<line class="conc"') == 1, line_svg
assert "没有采样记录" in line_svg, line_svg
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
assert "—" not in page.split('id="live-slot"', 1)[1].split("</section>", 1)[0]
# 没开工的项在手机上不写：空单元格带 empty，移动端样式隐藏整项
assert 'class="empty" data-label=""' in page and "table.stack td.empty{display:none}" in page
print("ok")
PY
[ $? = 0 ]; ok "在等：没开工的留空（手机隐藏整项，不写 —）；只写排着的按 5 分钟界补“刚排上，马上派”/“排了 N 分钟，原因没记”（负向：原始 — 或排着漏出就红）" $?

# 项目表“没合”：写代码的活做成了、对应分支还没合也没清掉；git 限时 2 秒，超时留空
python3 - <<'PY'
import json, os, re, subprocess, sys, time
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
assert "没合" in page and 'id="project-table"' in page and 'class="project-link" data-project="p_git"' in page
assert re.search(r'<tr data-project="p_git"><td><button type="button" class="project-link" data-project="p_git">p_git</button></td><td>3</td>.*?<td class="unmerged">1</td>', page)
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
    import re
    tbl = p2.split('id="project-table"', 1)[1].split("</table>", 1)[0]
    m = re.search(r'<tr data-project="p_git">.*?<td class="unmerged">(.*?)</td>', tbl)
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
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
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
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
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
open(os.path.join(CF, "cooldown", "recovered.log"), "w").write("2026-12-20T00:00:00Z\tenga\t周额度用完\n")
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
# 冷却目录里的 recovered.log 不能被 fac report 当成一家工人（负向核对：列出来就红）
assert "recovered.log" not in eng and "recovered.log" not in [e["engine"] for e in rep["engines"]], sorted(eng)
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

# ===== A2 新增：/api/data 鉴权/同源、查询参数、静态内嵌转义、跨天 data-utc、浏览器量数 =====
# 造一个带版本与跨天/30 天记录的项目 p_api，注册进机房；原有 p1/p2 保留
AP="$T/p_api"; mkdir -p "$AP/_tmp/factory" "$AP/.factory/pump"
python3 - "$AP" "$CF" "$ANCHOR" <<'PYAPI'
import json, os, sys, time
root, CF, now = sys.argv[1], sys.argv[2], int(sys.argv[3])
fd = os.path.join(root, "_tmp", "factory")
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
xss_engine = "</script><script>window.pwn=1</script>"
rows = [
    {"t": iso(now - 2 * 86400), "job": "v1-a", "engine": "enga", "role": "作者", "br": "factory-v1-a", "wall_s": 100, "rc": 0, "ph": "end", "fail_kind": "", "ver": "v1"},
    {"t": iso(now - 2 * 86400 + 60), "job": "v1-b", "engine": "enga", "role": "作者", "br": "factory-v1-b", "wall_s": 200, "rc": 1, "ph": "end", "fail_kind": "timeout", "ver": "v1"},
    {"t": iso(now - 3600), "job": "v2-a", "engine": "enga", "role": "作者", "br": "factory-v2-a", "wall_s": 30, "rc": 0, "ph": "end", "fail_kind": "", "ver": "v2"},
    {"t": iso(now - 3500), "job": "v2-b", "engine": "engb", "role": "作者", "br": "factory-v2-b", "wall_s": 40, "rc": 0, "ph": "end", "fail_kind": "", "ver": "v2"},
    {"t": iso(now - 3400), "job": "v2-c", "engine": "engb", "role": "作者", "br": "factory-v2-c", "wall_s": 50, "rc": 1, "ph": "end", "fail_kind": "quota", "ver": "v2"},
    {"t": iso(now - 3300), "job": "v2-xss", "engine": xss_engine, "role": "作者", "br": "factory-v2-x", "wall_s": 5, "rc": 0, "ph": "end", "fail_kind": "", "ver": "v2"},
    {"t": iso(now - 20 * 86400), "job": "old-a", "engine": "enga", "role": "作者", "br": "factory-old-a", "wall_s": 10, "rc": 0, "ph": "end", "fail_kind": "", "ver": "oldv"},
]
with open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8") as f:
    for r in rows:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
with open(os.path.join(fd, "landed.tsv"), "w", encoding="utf-8") as f:
    f.write("%s\tv1\tfactory-v1-a\t0\t1\t0\n%s\tv2\tfactory-v2-a\t0\t1\t0\n" % (iso(now - 3600), iso(now - 3000)))
with open(os.path.join(fd, "accepts.tsv"), "w", encoding="utf-8") as f:
    for i in range(3):
        f.write("%s\tv2\tfactory-v2-a\tenga\t%s\t\tx%d\n" % (iso(now - 3000 + i), "VERIFIED" if i else "NOT_VERIFIED", i))
projects = [os.path.join(os.path.dirname(root), "rep_p1"), os.path.join(os.path.dirname(root), "rep_p2"), root]
with open(os.path.join(CF, "dispatch", "projects"), "w", encoding="utf-8") as f:
    for p in projects:
        if os.path.isdir(p):
            f.write(p + "\n")
PYAPI
FAC_HOME="$CF" bash "$F" report --all --days 7 --json > "$T/rep7.json" 2> "$T/rep7.err"; rr=$?
FAC_HOME="$CF" bash "$F" report --all --days 7 --project p_api --json > "$T/rep7api.json" 2>> "$T/rep7.err"; rp=$?

PORT3="$(python3 - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
"$F" board --serve "$PORT3" --key-file "$KF" > "$T/serveapi.out" 2>&1 & SPID4=$!
python3 - "$PORT3" "$KEY" "$T" <<'PYAPI2'
import hashlib, http.client, json, os, sys, time
port, key, T = int(sys.argv[1]), sys.argv[2], sys.argv[3]
for _ in range(100):
    try:
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=0.5); c.request("GET", "/health")
        r = c.getresponse(); r.read(); c.close()
        if r.status == 200: break
    except OSError:
        time.sleep(0.05)
else:
    raise SystemExit("API serve 没起来")
def get(method, path, cookie=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
    h = {"Cookie": cookie} if cookie else {}
    c.request(method, path, headers=h); r = c.getresponse(); body = r.read()
    hd = {k.lower(): v for k, v in r.getheaders()}; c.close(); return r.status, hd, body
def secure(h):
    assert h.get("cache-control") == "no-store", h
    assert h.get("referrer-policy") == "no-referrer", h
    assert h.get("x-robots-tag") == "noindex", h
    assert h.get("x-content-type-options") == "nosniff", h
# 未授权一律 404，不吐数据
for method, path in (("GET", "/api/data?days=7"), ("HEAD", "/api/data?days=7"),
                     ("GET", "/api/data?days=1&project=p_api"), ("POST", "/api/data")):
    st, h, b = get(method, path)
    assert st == 404 and b not in (b"{}", b"ok\n"), (method, path, st, b[:80])
    assert "set-cookie" not in h
    secure(h)
for ck in ("fac_board=deadbeef", "other=1", "fac_board=" + "0" * 64):
    st, h, b = get("GET", "/api/data?days=7", ck)
    assert st == 404 and b"overview" not in b, (ck, st)
# 正确钥匙种 Cookie
st, h, b = get("GET", "/?k=" + key)
assert st == 302
dig = hashlib.sha256(key.encode("utf-8")).hexdigest()
ck = "fac_board=" + dig
assert ("fac_board=" + dig) in h.get("set-cookie", "")
# 带 Cookie 200、全部安全头、JSON 合法、与 fac report --all --days 7 --json 核心一致
st, h, b = get("GET", "/api/data?days=7", ck)
assert st == 200 and "application/json" in h.get("content-type", ""), (st, h)
secure(h)
api = json.loads(b.decode("utf-8"))
rep = json.load(open(os.path.join(T, "rep7.json"), encoding="utf-8"))
for k in ("schema", "overview", "engines", "projects", "efficiency", "quality_loop", "series", "delta", "scope", "versions"):
    assert api[k] == rep[k], ("api vs report mismatch", k, api.get(k), rep.get(k))
for k in ("summary", "alerts", "machines", "running", "waiting", "disp_alive"):
    assert k in api, "缺实时字段 " + k
assert api["schema"] == 2 and isinstance(api["disp_alive"], bool)
assert "markdown" in api and api["markdown"].startswith("# 工厂复盘报告")
# HEAD /api/data 无 body、POST 授权后 405，都带安全头
st, h, b = get("HEAD", "/api/data?days=7", ck)
assert st == 200 and b == b"" and int(h.get("content-length", "0")) > 0 and "application/json" in h.get("content-type", "")
secure(h)
st, h, b = get("POST", "/api/data", ck)
assert st == 405 and b == b"method not allowed\n", (st, b)
secure(h)
# 查询参数：days=1|7|30、project、ver、compare(prev / vA..vB)
def api_q(q):
    st, h, b = get("GET", "/api/data?" + q, ck)
    assert st == 200, (q, st, b[:120])
    secure(h)
    return json.loads(b.decode("utf-8"))
d1 = api_q("days=1&project=p_api")
d7 = api_q("days=7&project=p_api")
d30 = api_q("days=30&project=p_api")
assert (d1["overview"]["total"], d7["overview"]["total"], d30["overview"]["total"]) == (4, 6, 7), (d1["overview"]["total"], d7["overview"]["total"], d30["overview"]["total"])
assert (d1["days"], d7["days"], d30["days"]) == (1.0, 7.0, 30.0)
assert d7["project_names"] == ["p_api"], d7["project_names"]
rep_api = json.load(open(os.path.join(T, "rep7api.json"), encoding="utf-8"))
for k in ("overview", "engines", "projects", "quality_loop", "efficiency"):
    assert d7[k] == rep_api[k], ("project filter api vs report", k)
v1 = api_q("ver=v1&project=p_api")
assert v1["scope"]["mode"] == "ver" and v1["scope"]["ver"] == "v1" and v1["overview"]["total"] == 2, v1["scope"]
cmpv = api_q("compare=v1..v2&project=p_api")
assert isinstance(cmpv["compare"], dict) and cmpv["compare"]["mode"] == "versions", cmpv.get("compare")
assert cmpv["compare"]["baseline_label"] == "v1" and cmpv["compare"]["target_label"] == "v2"
assert cmpv["compare"]["baseline"]["total"] == 2 and cmpv["compare"]["target"]["total"] == 4
cmpp = api_q("days=7&compare=prev&project=p_api")
assert isinstance(cmpp["compare"], dict) and cmpp["compare"]["mode"] == "prev", cmpp.get("compare")
print("API_OK")
PYAPI2
r1=$?
sleep 0.2
grep -q "$KEY" "$T/serveapi.out" && r2=1 || r2=0
kill "$SPID4" 2>/dev/null; wait "$SPID4" 2>/dev/null
[ "$rr" = 0 ] && [ ! -s "$T/rep7.err" ] && [ "$rp" = 0 ] && [ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "A2 /api/data：未授权/错 Cookie 一律 404，带有效 Cookie 200 且带全套安全头，GET/HEAD 放行、POST 405；核心字段与 fac report --all --days 7 --json 100% 一致；days=1/7/30、project、ver、compare=prev/vA..vB 口径正确，访问日志不泄钥匙" $?

# --out 静态离线：真实 --out 文件内嵌 board-data（1d/7d/30d + 版本 + 项目）、对 </script> 严格转义零注入、跨天冷却 data-utc + 兜底文案
FAC_HOME="$CF" "$F" board --out "$T/static-a2.html" > "$T/static-a2.out" 2>&1; rs=$?
python3 - "$T" <<'PYSTATIC'
import json, os, re, sys, time
T = sys.argv[1]
html = open(os.path.join(T, "static-a2.html"), encoding="utf-8").read()
assert "http://" not in html and "https://" not in html and "<img" not in html
assert "prefers-color-scheme: dark" in html and "--bg:#FAF9F7" in html
for layer in range(1, 6):
    assert 'data-layer="%d"' % layer in html
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', html, re.S)
assert m, "静态文件没有 board-data"
raw = m.group(1)
# 严禁原始 </script> / 标签注入；payload 里的恶意引擎名要保留可还原的转义
assert "</script><script>" not in html and "<script>window.pwn" not in html
assert raw.count("</script") == 0, raw[:200]
bd = json.loads(raw)
assert set(bd["snapshots"].keys()) >= {"1", "7", "30"}
assert "p_api" in bd["project_names"]
assert "v1" in bd["versions"] and "v2" in bd["versions"]
assert bd["project_snapshots"]["p_api"]["7"]["overview"]["total"] == 6
assert bd["version_snapshots"]["v1"]["overview"]["total"] == 2
assert isinstance(bd["version_compares"].get("v1..v2"), dict)
assert bd["markdowns"]["all:7"].startswith("# 工厂复盘报告")
eng_names = [e["engine"] for e in bd["version_snapshots"]["v2"]["engines"]]
assert "</script><script>window.pwn=1</script>" in eng_names, eng_names
# 跨天冷却：data-utc 与服务器兜底 MM-DD HH:MM（原因）同时存在
meta = json.load(open(os.path.join(T, "repmeta.json"), encoding="utf-8"))
cross_exp = meta["cross_exp"]
mt = re.search(r'<time[^>]*data-until="%d"[^>]*data-utc="([^"]+)"[^>]*data-kind="cooldown"[^>]*>([^<]+)</time>' % int(meta["until_cross"]), html)
assert mt, "静态页缺少跨天冷却 time 标签"
assert re.match(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$", mt.group(1)), mt.group(1)
assert mt.group(2) == cross_exp, (mt.group(2), cross_exp)
same = re.search(r'data-until="%d"[^>]*data-utc="[^"]+"[^>]*data-kind="cooldown"[^>]*>([^<]+)</time>' % int(meta["until_same"]), html)
assert same, "当天冷却也要带 data-utc 和兜底文案"
assert same.group(1) == meta["same_exp"], (same.group(1), meta["same_exp"])
print("STATIC_OK")
PYSTATIC
r1=$?
[ "$rs" = 0 ] && [ "$(cat "$T/static-a2.out")" = "$T/static-a2.html" ] && [ "$r1" = 0 ]; ok "A2 --out 静态离线：内嵌 board-data 合法 JSON，预置 1d/7d/30d 与最近 5 个版本/项目快照，</script> 载荷严格转义零注入，五层容器与双主题令牌齐全，跨天/当天冷却都带 data-utc 与服务端兜底文案" $?

# F1 回归：页面初始化 boot→loadAndRender→renderAll 后，JS 重绘的工人表每行 td 与表头 th 严格相等（12 == 12），关键数值落在正确列；
# 有浏览器必跑真 DOM（Chrome --dump-dom 跑完页面 JS），没有浏览器用 Node 执行页面 JS + HTML 解析兜底。
cat > "$T/f1_check.py" <<'PYF1'
import html as H, json, re, sys
raw_path, src_path = sys.argv[1], sys.argv[2]
raw = open(raw_path, encoding="utf-8").read().strip()
if raw.startswith("{"):
    data = json.loads(raw)
    workers_html = data.get("workers") or ""
    projects_html = data.get("projects") or ""
    mode = "node"
else:
    dom = raw.split("<script", 1)[0]
    workers_html = projects_html = dom
    mode = "browser"
clean = lambda s: H.unescape(re.sub(r"<[^>]+>", "", s)).strip()
m = re.search(r'<table id="worker-table">\s*<thead>\s*<tr>(.*?)</tr>\s*</thead>\s*<tbody>(.*?)</tbody>\s*</table>', workers_html, re.S)
assert m, "%s 里没有工人表" % mode
ths = [clean(x) for x in re.findall(r"<th\b[^>]*>(.*?)</th>", m.group(1), re.S)]
WANT_THS = ["引擎 ⇅", "家族", "状态（本地时区冷却）", "健康分 ⇅", "并发（有效/静态）", "完成 / 合并 ⇅",
            "跑成率 ⇅", "失败拆解", "一次过率 ⇅", "审验有效率", "中位耗时 ⇅", "缓存命中 / Token ⇅"]
assert ths == WANT_THS, ("表头不是短表头 12 列", ths)
for old in ("<th>做成</th>", "<th>做完几件</th>", "合了几件", "做成的占多少", "中间那件用了多久", "今天做完", "没做成 7 件："):
    assert old not in workers_html and old not in projects_html, old
rows = re.findall(r'<tr data-engine="([^"]*)">(.*?)</tr>', m.group(2), re.S)
assert rows, "工人表没有数据行"
rowmap = {}
for eng_attr, row in rows:
    tds = [clean(x) for x in re.findall(r"<td\b[^>]*>(.*?)</td>", row, re.S)]
    assert len(tds) == len(ths) == 12, ("工人表 td/th 对不上", eng_attr, len(tds), len(ths))
    name = H.unescape(eng_attr)
    assert tds[0] == name, (name, tds[0])
    rowmap[name] = tds
src = open(src_path, encoding="utf-8").read()
pm = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', src, re.S)
assert pm, "没有内嵌 board-data"
bd = json.loads(pm.group(1))
snap = bd["project_snapshots"]["p_api"]["7"]
eng = {e["engine"]: e for e in snap.get("engines") or []}
assert "enga" in eng and "enga" in rowmap, (sorted(eng), sorted(rowmap))
e = eng["enga"]
done, merged = int(e.get("done") or 0), int(e.get("merged") or 0)
rate = e.get("rate")
exp_rate = "—" if rate is None else ("%.1f%%" % float(rate))
tds = rowmap["enga"]
assert tds[5] == "%d / %d" % (done, merged), ("完成/合并列位不对", tds[5], done, merged)
assert tds[6] == exp_rate, ("跑成率列位不对", tds[6], exp_rate)
if mode == "browser":
    pmt = re.search(r'<table id="project-table">.*?</table>', projects_html, re.S)
    assert pmt, "没有项目表"
    proj_html = pmt.group(0)
else:
    proj_html = projects_html
assert 'data-project="p_api"' in proj_html, "JS 没按 project=p_api 重绘项目表"
assert 'data-project="rep_p1"' not in proj_html and 'data-project="rep_p2"' not in proj_html, "项目表还带着别的项目（JS 没重绘）"
print("F1_DOM_OK", mode)
PYF1
cat > "$T/f1_node.cjs" <<'JSF1'
const fs = require("fs"), vm = require("vm");
const file = process.argv[2], search = process.argv[3] || "";
const html = fs.readFileSync(file, "utf8");
const pm = html.match(/<script type="application\/json" id="board-data">([\s\S]*?)<\/script>/);
const jsStart = html.lastIndexOf("<script>"), jsEnd = html.lastIndexOf("</script>");
if (!pm || jsStart < 0 || jsEnd < jsStart) { console.error("页面结构不对"); process.exit(3); }
const els = {};
function el(id) {
  if (!els[id]) els[id] = { id, innerHTML: "", textContent: "", hidden: false, value: "", checked: false, style: {},
    classList: { toggle() {}, add() {}, remove() {} }, addEventListener() {}, querySelector() { return null; },
    querySelectorAll() { return []; }, getAttribute() { return null; }, setAttribute() {}, removeAttribute() {},
    appendChild() {}, removeChild() {}, closest() { return null; }, click() {}, select() {} };
  return els[id];
}
const document = { getElementById: (id) => el(id), querySelectorAll: () => [], querySelector: () => null,
  createElement: () => el("tmp"), addEventListener() {}, body: { appendChild() {}, removeChild() {} },
  documentElement: { scrollWidth: 1440, clientWidth: 1440, setAttribute() {}, getAttribute() { return null; }, removeAttribute() {} }, visibilityState: "hidden" };
el("board-data").textContent = pm[1];
const sandbox = { document, location: { search, pathname: "/static-a2.html" }, history: { replaceState() {} },
  window: { innerWidth: 1440, innerHeight: 900, addEventListener() {} }, navigator: {},
  setTimeout() { return 0; }, clearTimeout() {}, URLSearchParams, console };
vm.createContext(sandbox);
vm.runInContext(html.slice(jsStart + 8, jsEnd), sandbox, { filename: "board.js" });
process.stdout.write(JSON.stringify({ workers: el("workers-slot").innerHTML, projects: el("projects-slot").innerHTML, live: el("live-slot").innerHTML, kpis: el("kpis-slot").innerHTML, compare: el("compare-panel").innerHTML || el("compare-panel-wrap").innerHTML, trends: el("trends-slot").innerHTML, alerts: el("alert-bar-slot").innerHTML }));
JSF1
F1_DOM_RC=1
if [ -n "${CHROME_BIN:-$(command -v google-chrome 2>/dev/null || command -v chromium 2>/dev/null || command -v chromium-browser 2>/dev/null || true)}" ]; then
  F1_CHROME="${CHROME_BIN:-$(command -v google-chrome 2>/dev/null || command -v chromium 2>/dev/null || command -v chromium-browser 2>/dev/null || true)}"
  "$F1_CHROME" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=5000 --dump-dom "file://$T/static-a2.html?project=p_api" > "$T/f1-dom.html" 2> "$T/f1-dom.err"; F1_CHROME_RC=$?
  if [ "$F1_CHROME_RC" = 0 ] && python3 "$T/f1_check.py" "$T/f1-dom.html" "$T/static-a2.html" > "$T/f1-dom.out" 2>&1; then F1_DOM_RC=0; fi
  [ "$F1_DOM_RC" = 0 ] || cat "$T/f1-dom.out" 2>/dev/null
  ok "F1 工人表 JS 重绘后真浏览器 DOM：boot→loadAndRender→renderAll 后表头 th=12 与每行 td=12 严格相等，完成/合并与跑成率落在正确列（负向：JS 输出回到 11 个 td 或列错位就红）" "$F1_DOM_RC"
elif command -v node >/dev/null 2>&1; then
  node "$T/f1_node.cjs" "$T/static-a2.html" "?project=p_api" > "$T/f1-node.json" 2> "$T/f1-node.err"; F1_NODE_RC=$?
  if [ "$F1_NODE_RC" = 0 ] && python3 "$T/f1_check.py" "$T/f1-node.json" "$T/static-a2.html" > "$T/f1-node.out" 2>&1; then F1_DOM_RC=0; fi
  [ "$F1_DOM_RC" = 0 ] || cat "$T/f1-node.out" "$T/f1-node.err" 2>/dev/null
  ok "F1 工人表 JS 重绘（本机无浏览器，Node 执行页面 JS + HTML 解析兜底）：表头 th=12 与每行 td=12 严格相等，数值落在正确列（负向：11 个 td 就红）" "$F1_DOM_RC"
else
  ok "F1 工人表 JS 重绘：本机既没有浏览器也没有 Node，跳过 DOM 断言" 0
fi

# F3 回归：静态 --out 为每个项目预置 done24/merged24/failed24；选 ?project=p 时头行近 24 小时数字与项目口径一致，不再是全局数字
python3 - "$H" "$T" "$ANCHOR" <<'PYF3'
import json, os, re, sys
H, T, now = sys.argv[1], sys.argv[2], float(sys.argv[3])
sys.path.insert(0, os.path.join(H, "scripts"))
import board
page, data = board.build_static_page(now=now)
open(os.path.join(T, "f3-static.html"), "w", encoding="utf-8").write(page)
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', page, re.S)
assert m, "没有内嵌 board-data"
bd = json.loads(m.group(1))
assert "project_live" in bd, "静态载荷没有 project_live"
assert "p_api" in bd["project_live"], sorted(bd["project_live"])
for p in bd["project_names"]:
    exp = board.collect(now=now, project=p, with_report=False)["summary"]
    got = (bd["project_live"].get(p) or {}).get("summary") or {}
    for k in ("done24", "merged24", "failed24"):
        assert got.get(k) == exp.get(k), (p, k, got.get(k), exp.get(k))
glob = bd["live"]["summary"]
diff = [p for p in bd["project_names"] if any(bd["project_live"][p]["summary"].get(k) != glob.get(k) for k in ("done24", "merged24", "failed24"))]
assert diff, ("项目数字和全局完全一样，测不出泄漏", glob)
e = bd["project_live"]["p_api"]["summary"]
head = "现在 %d 件在跑，%d 件在等。近 24 小时做成 %d 件，合了 %d 件。" % (
    e["running"], e["waiting"], e["done24"], e["merged24"])
open(os.path.join(T, "f3-headline.txt"), "w", encoding="utf-8").write(head)
print("F3_PAYLOAD_OK")
PYF3
r_py=$?
cat > "$T/f3_check.py" <<'PYF3C'
import html as H, json, re, sys
raw = open(sys.argv[1], encoding="utf-8").read().strip()
want = open(sys.argv[2], encoding="utf-8").read().strip()
if raw.startswith("{"):
    dom = json.loads(raw).get("live") or ""
else:
    dom = raw.split("<script", 1)[0]
m = re.search(r'<p class="live-headline">(.*?)</p>', dom, re.S)
assert m, "页面里没有 live-headline"
got = H.unescape(re.sub(r"<[^>]+>", "", m.group(1))).strip()
assert got == want, ("项目头行数字不对", got, want)
print("F3_DOM_OK")
PYF3C
F3_CHROME="$(command -v google-chrome 2>/dev/null || command -v chromium 2>/dev/null || command -v chromium-browser 2>/dev/null || true)"
F3_RC=1
if [ "$r_py" = 0 ] && [ -n "$F3_CHROME" ]; then
  "$F3_CHROME" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=5000 --dump-dom "file://$T/f3-static.html?project=p_api" > "$T/f3-dom.html" 2> "$T/f3-dom.err"
  F3_CRC=$?
  if [ "$F3_CRC" = 0 ] && python3 "$T/f3_check.py" "$T/f3-dom.html" "$T/f3-headline.txt" > "$T/f3-dom.out" 2>&1; then F3_RC=0; fi
  [ "$F3_RC" = 0 ] || cat "$T/f3-dom.out" 2>/dev/null
elif [ "$r_py" = 0 ] && command -v node >/dev/null 2>&1; then
  node "$T/f1_node.cjs" "$T/f3-static.html" "?project=p_api" > "$T/f3-node.json" 2> "$T/f3-node.err"
  F3_NRC=$?
  if [ "$F3_NRC" = 0 ] && python3 "$T/f3_check.py" "$T/f3-node.json" "$T/f3-headline.txt" > "$T/f3-node.out" 2>&1; then F3_RC=0; fi
  [ "$F3_RC" = 0 ] || cat "$T/f3-node.out" "$T/f3-node.err" 2>/dev/null
fi
[ "$r_py" = 0 ] && [ "$F3_RC" = 0 ]
ok "F3 静态 --out 按项目筛选：project_live 预置 done24/merged24/failed24 与 collect(project=p) 100% 一致，选 ?project=p_api 后头行显示项目数字而不是全局（负向：头行仍是全局数字或字段对不上就红）" $?

# F4 回归：>20 个项目×版本组合（5 项目×5 版本=25）静态导出稀疏预计算全部真实组合；选项目+版本绝不静默回退全局汇总，没记录的组合显示空态
python3 - "$H" "$T" "$ANCHOR" <<'PYF4'
import json, os, re, sys, tempfile, time
H, T, now = sys.argv[1], sys.argv[2], float(sys.argv[3])
tmp = tempfile.mkdtemp(prefix="f4-", dir=T)
cf = os.path.join(tmp, "cf")
os.environ["FAC_HOME"] = cf
sys.path.insert(0, os.path.join(H, "scripts"))
import board
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
roots = []
for i in range(1, 6):
    r = os.path.join(tmp, "p%d" % i); roots.append(r)
    fd = os.path.join(r, "_tmp", "factory"); os.makedirs(fd)
    with open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8") as f:
        for j in range(1, 6):
            for k in range(i):
                f.write(json.dumps({"t": iso(now - 3600 - k * 5), "job": "p%dv%dk%d" % (i, j, k),
                                    "engine": "eng", "role": "作者", "wall_s": 10, "rc": 0,
                                    "ver": "v%d" % j}, ensure_ascii=False) + "\n")
r_empty = os.path.join(tmp, "p_empty"); roots.append(r_empty)
os.makedirs(os.path.join(r_empty, "_tmp", "factory"))
os.makedirs(os.path.join(cf, "dispatch"), exist_ok=True)
open(os.path.join(cf, "dispatch", "projects"), "w", encoding="utf-8").write("\n".join(roots) + "\n")
page, data = board.build_static_page(now=now)
open(os.path.join(T, "f4-static.html"), "w", encoding="utf-8").write(page)
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', page, re.S)
assert m, "没有内嵌 board-data"
bd = json.loads(m.group(1))
assert bd["versions"] == ["v1", "v2", "v3", "v4", "v5"], bd["versions"]
assert "p_empty" in bd["project_names"], bd["project_names"]
pv = bd["project_version_snapshots"]
combos = 0
for i in range(1, 6):
    p = "p%d" % i
    assert p in pv, p
    for j in range(1, 6):
        v = "v%d" % j
        assert v in pv[p], (p, v)
        tot = pv[p][v]["overview"]["total"]
        assert tot == i, (p, v, tot)
        combos += 1
assert combos == 25, combos
for j in range(1, 6):
    v = "v%d" % j
    assert bd["version_snapshots"][v]["overview"]["total"] == 15, bd["version_snapshots"][v]["overview"]["total"]
    for i in range(1, 6):
        assert pv["p%d" % i][v]["overview"]["total"] != 15, (i, v)
assert not any((pv.get("p_empty") or {}).values()), pv.get("p_empty")
assert "empty_snapshot" in bd
print("F4_PAYLOAD_OK", combos)
PYF4
r_py4=$?
cat > "$T/f4_check.py" <<'PYF4C'
import html as H, json, re, sys
def load(path):
    raw = open(path, encoding="utf-8").read().strip()
    if raw.startswith("{"):
        return json.loads(raw)
    return {"full": raw.split("<script", 1)[0]}
def text_of(s):
    return H.unescape(re.sub(r"<[^>]+>", " ", s))
one = load(sys.argv[1])
empty = load(sys.argv[2])
dom1 = one.get("full") or one.get("kpis") or ""
txt1 = text_of(dom1)
m = re.search(r"总派工\s*(\d+)", txt1)
assert m and int(m.group(1)) == 1, ("项目+版本没有用自己的数字", (m.group(0) if m else txt1[:300]))
assert "总派工 15" not in txt1 and "总派工\t15" not in txt1
empt = empty.get("full") or empty.get("kpis") or ""
txt_e = text_of(empt)
assert 'id="empty-notice"' in empt, "缺记录组合没有空态提示"
assert "项目 p_empty" in txt_e and "版本 v1" in txt_e and "空态" in txt_e, txt_e[:300]
assert 'id="kpi-throughput"' not in empt, "空态还在画全局 KPI"
assert "总派工 15" not in txt_e
print("F4_RENDER_OK")
PYF4C
F4_CHROME="$(command -v google-chrome 2>/dev/null || command -v chromium 2>/dev/null || command -v chromium-browser 2>/dev/null || true)"
F4_RC=1
if [ "$r_py4" = 0 ] && [ -n "$F4_CHROME" ]; then
  "$F4_CHROME" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=5000 --dump-dom "file://$T/f4-static.html?project=p1&ver=v1" > "$T/f4-p1v1.html" 2> "$T/f4-p1v1.err"
  C1=$?
  "$F4_CHROME" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=5000 --dump-dom "file://$T/f4-static.html?project=p_empty&ver=v1" > "$T/f4-empty.html" 2> "$T/f4-empty.err"
  C2=$?
  if [ "$C1" = 0 ] && [ "$C2" = 0 ] && python3 "$T/f4_check.py" "$T/f4-p1v1.html" "$T/f4-empty.html" > "$T/f4-dom.out" 2>&1; then F4_RC=0; fi
  [ "$F4_RC" = 0 ] || cat "$T/f4-dom.out" 2>/dev/null
elif [ "$r_py4" = 0 ] && command -v node >/dev/null 2>&1; then
  node "$T/f1_node.cjs" "$T/f4-static.html" "?project=p1&ver=v1" > "$T/f4-p1v1.json" 2> "$T/f4-node.err"; N1=$?
  node "$T/f1_node.cjs" "$T/f4-static.html" "?project=p_empty&ver=v1" > "$T/f4-empty.json" 2>> "$T/f4-node.err"; N2=$?
  if [ "$N1" = 0 ] && [ "$N2" = 0 ] && python3 "$T/f4_check.py" "$T/f4-p1v1.json" "$T/f4-empty.json" > "$T/f4-node.out" 2>&1; then F4_RC=0; fi
  [ "$F4_RC" = 0 ] || cat "$T/f4-node.out" "$T/f4-node.err" 2>/dev/null
fi
[ "$r_py4" = 0 ] && [ "$F4_RC" = 0 ]
ok "F4 静态导出 >20 组合（5 项目×5 版本=25）：project_version_snapshots 稀疏预计算全部 25 个真实组合、每个组合等于该项目自己的数字而不是全局 15；选项目+版本不回退全局，没记录的 p_empty×v1 显示空态且不画全局 KPI（负向：任何组合回退全局或空态漏出全局数字就红）" $?

# F5 回归：静态 --out 对 1/7/30 三个窗口都预计算 compare_prev（以及按项目的 project_compare_prev），与 /api/data?days=1|7|30&compare=prev 一致；
# 选 ?days=1/30&compare=prev 时页面显示上期对照，不是空白。
python3 - "$H" "$T" "$ANCHOR" <<'PYF5'
import json, os, re, sys
H, T, now = sys.argv[1], sys.argv[2], float(sys.argv[3])
sys.path.insert(0, os.path.join(H, "scripts"))
import board
page, data = board.build_static_page(now=now)
open(os.path.join(T, "f5-static.html"), "w", encoding="utf-8").write(page)
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', page, re.S)
assert m, "没有内嵌 board-data"
bd = json.loads(m.group(1))
assert set(bd["compare_prev"].keys()) >= {"1", "7", "30"}, bd["compare_prev"].keys()
for key, days in (("1", 1.0), ("7", 7.0), ("30", 30.0)):
    api = board.api_payload(now=now, days=days, compare="prev")
    assert isinstance(api.get("compare"), dict), (key, api.get("compare"))
    assert bd["compare_prev"][key] == api["compare"], ("静态 compare_prev 与 API 不一致", key)
for p in bd["project_names"]:
    assert p in bd["project_compare_prev"], ("缺按项目上期对比", p)
    for key, days in (("1", 1.0), ("7", 7.0), ("30", 30.0)):
        api = board.api_payload(now=now, days=days, project=p, compare="prev")
        assert bd["project_compare_prev"][p][key] == api["compare"], ("项目 compare_prev 与 API 不一致", p, key)
print("F5_PAYLOAD_OK")
PYF5
r_py5=$?
cat > "$T/f5_check.py" <<'PYF5C'
import html as H, json, re, sys
def load(path):
    raw = open(path, encoding="utf-8").read().strip()
    if raw.startswith("{"):
        return json.loads(raw).get("compare") or ""
    dom = raw.split("<script", 1)[0]
    m = re.search(r'<section id="compare-panel"[^>]*>(.*?)</section>', dom, re.S)
    return m.group(1) if m else ""
def text_of(s):
    return H.unescape(re.sub(r"<[^>]+>", " ", s))
one = text_of(load(sys.argv[1]))
thirty = text_of(load(sys.argv[2]))
assert "前 1 天" in one and "本窗口" in one, ("1d 静态上期对比为空", one[:300])
assert "前 30 天" in thirty and "本窗口" in thirty, ("30d 静态上期对比为空", thirty[:300])
print("F5_RENDER_OK")
PYF5C
F5_CHROME="$(command -v google-chrome 2>/dev/null || command -v chromium 2>/dev/null || command -v chromium-browser 2>/dev/null || true)"
F5_RC=1
if [ "$r_py5" = 0 ] && [ -n "$F5_CHROME" ]; then
  "$F5_CHROME" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=5000 --dump-dom "file://$T/f5-static.html?days=1&compare=prev" > "$T/f5-d1.html" 2> "$T/f5-d1.err"; C1=$?
  "$F5_CHROME" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=5000 --dump-dom "file://$T/f5-static.html?days=30&compare=prev" > "$T/f5-d30.html" 2> "$T/f5-d30.err"; C2=$?
  if [ "$C1" = 0 ] && [ "$C2" = 0 ] && python3 "$T/f5_check.py" "$T/f5-d1.html" "$T/f5-d30.html" > "$T/f5-dom.out" 2>&1; then F5_RC=0; fi
  [ "$F5_RC" = 0 ] || cat "$T/f5-dom.out" 2>/dev/null
elif [ "$r_py5" = 0 ] && command -v node >/dev/null 2>&1; then
  node "$T/f1_node.cjs" "$T/f5-static.html" "?days=1&compare=prev" > "$T/f5-d1.json" 2> "$T/f5-node.err"; N1=$?
  node "$T/f1_node.cjs" "$T/f5-static.html" "?days=30&compare=prev" > "$T/f5-d30.json" 2>> "$T/f5-node.err"; N2=$?
  if [ "$N1" = 0 ] && [ "$N2" = 0 ] && python3 "$T/f5_check.py" "$T/f5-d1.json" "$T/f5-d30.json" > "$T/f5-node.out" 2>&1; then F5_RC=0; fi
  [ "$F5_RC" = 0 ] || cat "$T/f5-node.out" "$T/f5-node.err" 2>/dev/null
fi
[ "$r_py5" = 0 ] && [ "$F5_RC" = 0 ]
ok "F5 静态 --out 三个窗口都预计算 compare_prev（与 /api/data?days=1|7|30&compare=prev 100% 一致，按项目也一致）；选 ?days=1 或 ?days=30 勾上期对比显示前 1 天/前 30 天对照（负向：只算 7d 导致上期为空就红）" $?

# 返工 F2 回归：静态 --out 为每个有版本记录的项目生成 project_version_compares[proj]["vA..vB"]（本项目数据，与 /api/data?project=proj&compare=vA..vB 100% 同源）；
# 双项目 alpha/beta 各含 v1/v2，验证两个项目各自对比不串项目；浏览器实测 ?days=7&project=alpha&compare=v1..v2 对比面板渲染真实对照而不是占位文案
F2V="$T/f2ver"; mkdir -p "$F2V"
python3 - "$H" "$T" "$F2V" "$ANCHOR" <<'PYF2V'
import json, os, sys, time
H, T, F2V, now = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
cf = os.path.join(F2V, "cf")
os.makedirs(os.path.join(cf, "dispatch"), exist_ok=True)
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
roots = []
for name, counts in (("alpha", (5, 6)), ("beta", (2, 3))):
    root = os.path.join(F2V, name); roots.append(root)
    fd = os.path.join(root, "_tmp", "factory"); os.makedirs(fd, exist_ok=True)
    with open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8") as f:
        for vi, ver in enumerate(("v1", "v2")):
            for i in range(counts[vi]):
                f.write(json.dumps({"t": iso(now - 3600 + vi * 600 + i), "job": "%s-%s-%d" % (name, ver, i),
                                    "engine": "enga", "role": "作者", "wall_s": 10 + i * 5, "rc": 0, "ver": ver},
                                   ensure_ascii=False) + "\n")
    with open(os.path.join(fd, "landed.tsv"), "w", encoding="utf-8") as f:
        if name == "alpha":
            f.write("%s\tv1\tfactory-alpha-v1-0\n%s\tv2\tfactory-alpha-v2-0\n%s\tv2\tfactory-alpha-v2-1\n" %
                    (iso(now - 3000), iso(now - 2000), iso(now - 1900)))
        else:
            f.write("%s\tv1\tfactory-beta-v1-0\n%s\tv2\tfactory-beta-v2-0\n" %
                    (iso(now - 3000), iso(now - 2000)))
with open(os.path.join(cf, "dispatch", "projects"), "w", encoding="utf-8") as f:
    f.write("\n".join(roots) + "\n")
PYF2V
F2CF="$F2V/cf"
FAC_HOME="$F2CF" "$F" board --out "$T/f2ver-static.html" > "$T/f2ver-out.txt" 2> "$T/f2ver.err"; r_f2v=$?
python3 - "$H" "$T" "$F2CF" <<'PYF2VC'
import http.client, json, os, re, sys, threading
H, T, cf = sys.argv[1], sys.argv[2], sys.argv[3]
os.environ["FAC_HOME"] = cf
sys.path.insert(0, os.path.join(H, "scripts"))
import board
html = open(os.path.join(T, "f2ver-static.html"), encoding="utf-8").read()
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', html, re.S)
assert m, "静态页没有 board-data"
bd = json.loads(m.group(1))
assert "project_version_compares" in bd, "静态载荷缺 project_version_compares"
pvc = bd.get("project_version_compares") or {}
assert "alpha" in pvc and "beta" in pvc, sorted(pvc)
assert "v1..v2" in (pvc.get("alpha") or {}), sorted((pvc.get("alpha") or {}).keys())
assert "v1..v2" in (pvc.get("beta") or {}), sorted((pvc.get("beta") or {}).keys())
srv = board.make_server(0, None)
port = srv.server_address[1]
th = threading.Thread(target=srv.serve_forever, daemon=True)
th.start()
try:
    def get_api(proj):
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        c.request("GET", "/api/data?project=%s&compare=v1..v2" % proj)
        r = c.getresponse(); body = r.read(); c.close()
        assert r.status == 200, (proj, r.status)
        return json.loads(body.decode("utf-8"))
    for proj in ("alpha", "beta"):
        api = get_api(proj)
        assert isinstance(api.get("compare"), dict), (proj, api.get("compare"))
        assert pvc[proj]["v1..v2"] == api["compare"], ("静态 project_version_compares 与 /api/data 不一致", proj)
    a = pvc["alpha"]["v1..v2"]; b = pvc["beta"]["v1..v2"]
    assert (a["baseline"]["total"], a["target"]["total"]) == (5, 6), (a["baseline"]["total"], a["target"]["total"])
    assert (b["baseline"]["total"], b["target"]["total"]) == (2, 3), (b["baseline"]["total"], b["target"]["total"])
    assert (a["baseline"]["merged"], a["target"]["merged"]) == (1, 2), (a["baseline"]["merged"], a["target"]["merged"])
    assert a != b, "双项目对比结果一样，可能混进了别的项目"
finally:
    srv.shutdown(); srv.server_close()
print("F2V_PAYLOAD_OK")
PYF2VC
r_f2p=$?
cat > "$T/f2ver_check.py" <<'PYF2VR'
import html as H, json, re, sys
raw = open(sys.argv[1], encoding="utf-8").read().strip()
if raw.startswith("{"):
    panel = json.loads(raw).get("compare") or ""
    if not panel:
        full = json.loads(raw).get("full") or ""
        m = re.search(r'<section id="compare-panel"[^>]*>(.*?)</section>', full, re.S)
        panel = m.group(1) if m else ""
else:
    dom = raw.split("<script", 1)[0]
    m = re.search(r'<section id="compare-panel"[^>]*>(.*?)</section>', dom, re.S)
    panel = m.group(1) if m else ""
assert panel, "对比面板没有内容"
txt = H.unescape(re.sub(r"<[^>]+>", " ", panel))
txt = " ".join(txt.split())
assert "选择基线与目标版本后显示对照" not in txt, "对比面板仍是占位文案"
assert "基线 v1" in txt and "目标 v2" in txt, txt[:300]
assert "1 → 2（+1）" in txt, ("对比面板没渲染 alpha 自己的真实合并数", txt[:400])
assert "版本对比" in txt and "合并吞吐" in txt, txt[:300]
print("F2V_RENDER_OK")
PYF2VR
F2V_CHROME="$(command -v google-chrome 2>/dev/null || command -v chromium 2>/dev/null || command -v chromium-browser 2>/dev/null || true)"
r_f2b=1
if [ "$r_f2p" = 0 ] && [ -n "$F2V_CHROME" ]; then
  "$F2V_CHROME" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=5000 --dump-dom "file://$T/f2ver-static.html?days=7&project=alpha&compare=v1..v2" > "$T/f2ver-dom.html" 2> "$T/f2ver-dom.err"
  r_c=$?
  if [ "$r_c" = 0 ] && python3 "$T/f2ver_check.py" "$T/f2ver-dom.html" > "$T/f2ver-dom.out" 2>&1; then r_f2b=0; fi
  [ "$r_f2b" = 0 ] || cat "$T/f2ver-dom.out" 2>/dev/null
elif [ "$r_f2p" = 0 ] && command -v node >/dev/null 2>&1; then
  node "$T/f1_node.cjs" "$T/f2ver-static.html" "?days=7&project=alpha&compare=v1..v2" > "$T/f2ver-node.json" 2> "$T/f2ver-node.err"; r_n=$?
  if [ "$r_n" = 0 ] && python3 "$T/f2ver_check.py" "$T/f2ver-node.json" > "$T/f2ver-node.out" 2>&1; then r_f2b=0; fi
  [ "$r_f2b" = 0 ] || cat "$T/f2ver-node.out" "$T/f2ver-node.err" 2>/dev/null
fi
[ "$r_f2v" = 0 ] && [ "$r_f2p" = 0 ] && [ "$r_f2b" = 0 ]
ok "返工 F2 回归：静态 --out 为双项目 alpha/beta 各含 v1/v2 生成 project_version_compares，两个项目 v1..v2 与 /api/data?project=p&compare=v1..v2 100% 一致且不互相混；浏览器打开 ?days=7&project=alpha&compare=v1..v2 对比面板渲染真实对照（1 → 2）不再是占位文案（负向：键缺失、混入别项目、仍占位就红）" $?

# F7 负向断言：JS 重绘后的折线图也不能跨空桶连线（用仓库页面真实 JS 跑一份带空桶的静态载荷）
if command -v node >/dev/null 2>&1; then
  python3 - "$H" "$T" "$ANCHOR" <<'PYF7'
import json, os, re, sys
H, T, now = sys.argv[1], sys.argv[2], float(sys.argv[3])
sys.path.insert(0, os.path.join(H, "scripts"))
import board_ui
html = open(os.path.join(T, "static-a2.html"), encoding="utf-8").read()
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', html, re.S)
assert m, "没有内嵌 board-data"
bd = json.loads(m.group(1))
snap = bd["snapshots"]["7"]
snap["days"] = 1.0
snap["scope"] = {"mode": "days", "days": 1.0, "ver": "", "tz": "UTC"}
hour_floor = (int(now) // 3600) * 3600.0
buckets = []
for i in range(24):
    conc = 2 if i == 20 else (3 if i == 21 else (1 if i == 23 else None))
    buckets.append({"t0": hour_floor - (23 - i) * 3600.0, "done": 0, "fail_ext": 0, "fail_work": 0,
                    "merged": 0, "conc": conc, "first_pass_pct": None})
snap["series"] = {"granularity": "hour", "buckets": buckets}
new_html = html[:m.start(1)] + board_ui.json_for_script(bd) + html[m.end(1):]
open(os.path.join(T, "f7-js.html"), "w", encoding="utf-8").write(new_html)
print("ok")
PYF7
  r_py7=$?
  node "$T/f1_node.cjs" "$T/f7-js.html" "" > "$T/f7-js.json" 2> "$T/f7-js.err"; r_js7=$?
  if [ "$r_py7" = 0 ] && [ "$r_js7" = 0 ]; then
    python3 - "$T/f7-js.json" <<'PYF7C'
import json, sys
trends = json.load(open(sys.argv[1], encoding="utf-8")).get("trends") or ""
line_svg = trends.split('aria-label="近 24 小时同时在跑的件数"', 1)[1].split("</svg>", 1)[0]
assert line_svg.count('<polyline class="conc"') == 1, line_svg
assert '<path class="conc"' not in line_svg, line_svg
poly = line_svg.split('<polyline class="conc" points="', 1)[1].split('"', 1)[0]
assert len(poly.split()) == 2, poly
assert "235.000" not in poly and "225.000" not in poly, poly
assert line_svg.count('<line class="conc"') == 1, line_svg
assert "没有采样记录" in line_svg, line_svg
print("F7_JS_SVG_OK")
PYF7C
  else
    r_js7=1
  fi
  [ "$r_js7" = 0 ] || cat "$T/f7-js.err" 2>/dev/null
  [ "$r_py7" = 0 ] && [ "$r_js7" = 0 ]
  ok "F7 JS 重绘折线图采样空桶不连线：第 20-21 桶拼一段 polyline，第 22 桶空开，第 23 桶单点画 line，不跨空桶（负向：JS 重绘把空桶连上就红）" $?
  node "$T/f1_node.cjs" "$T/p_fail.html" "" > "$T/f7-fail.json" 2> "$T/f7-fail.err"; r_fail=$?
  if [ "$r_fail" = 0 ]; then
    python3 - "$T/f7-fail.json" <<'PYF7F'
import html as H, json, re, sys
trends = json.load(open(sys.argv[1], encoding="utf-8")).get("trends") or ""
rows = re.findall(r'<div class="fail-row"><span>(.*?)</span>.*?<span class="muted">(.*?)</span></div>', trends)
want = [("限流", "0 次 · 0 秒"), ("引擎故障", "0 次 · 0 秒"), ("超时", "1 次 · 30 秒"),
        ("被停", "1 次 · 30 秒"), ("环境", "1 次 · 10 秒"), ("工人", "5 次 · 55 秒")]
assert rows == want, rows
txt = H.unescape(re.sub(r"<[^>]+>", " ", trends))
assert "浪费工时合计 2.1 分（外部 10 秒 / 质量 1.9 分）" in txt, txt[:400]
print("F7_JS_FAIL_OK")
PYF7F
  else
    r_fail=1
  fi
  [ "$r_fail" = 0 ] || cat "$T/f7-fail.err" 2>/dev/null
  ok "F7 JS 重绘失败浪费 6 桶逐项数字与服务端同口径：限流 0、引擎故障 0、超时 1、被停 1、环境 1、工人 5 及浪费工时合计（负向：JS 重绘把桶数/秒数画错或漏桶就红）" "$r_fail"
else
  ok "F7 JS 重绘折线图空桶分段与失败 6 桶：本机没有 node，跳过（服务端渲染断言已覆盖）" 0
fi

# F6 回归：measure.js related() 正反（Node 直接跑仓库原版 measure.js，不走临时副本）
if command -v node >/dev/null 2>&1; then
  cat > "$T/f6-related.cjs" <<'JSF6'
const fs = require("fs"), vm = require("vm");
const sb = {}; vm.runInNewContext(fs.readFileSync(process.argv[2], "utf8"), sb); const measure = sb.uiMeasure;
const BASE = { display: "block", position: "static", visibility: "visible", opacity: "1", overflowX: "visible", overflowY: "visible", color: "rgb(0, 0, 0)",
  backgroundColor: "rgba(0, 0, 0, 0)", backgroundImage: "none", textOverflow: "clip", whiteSpace: "normal", fontSize: "16px", fontWeight: "400", cssFloat: "none",
  alignItems: "normal", borderLeftWidth: "0px", borderRightWidth: "0px", borderTopWidth: "0px", borderBottomWidth: "0px", webkitLineClamp: "none",
  borderTopLeftRadius: "0px", borderTopRightRadius: "0px", borderBottomLeftRadius: "0px", borderBottomRightRadius: "0px" };
function E(o) {
  const e = { nodeType: 1, tagName: (o.tag || "div").toUpperCase(), attrs: Object.assign({}, o.attrs || {}), childNodes: [], parentNode: null,
    getBoundingClientRect() { return { left: o.x, top: o.y, width: o.w, height: o.h }; },
    getAttribute(n) { return n in this.attrs ? this.attrs[n] : null; }, hasAttribute(n) { return n in this.attrs; },
    get textContent() { return this.childNodes.map((c) => (c.nodeType === 3 ? c.data : c.textContent)).join(""); },
    clientWidth: o.w, clientHeight: o.h, scrollWidth: o.w, scrollHeight: o.h, cs: Object.assign({}, BASE, o.cs || {}) };
  if (o.id) e.attrs.id = o.id; if (o.cls) e.attrs.class = o.cls;
  (o.kids || []).forEach((k) => { k.parentNode = e; e.childNodes.push(k); });
  return e;
}
function T(parent, data, rects) { const t = { nodeType: 3, data, parentNode: parent, rects: rects.map((r) => ({ left: r[0], top: r[1], width: r[2], height: r[3], right: r[0] + r[2], bottom: r[1] + r[3] })) }; parent.childNodes.push(t); return t; }
const WHITE = { backgroundColor: "rgb(255, 255, 255)" };
function page(kids) {
  const body = E({ tag: "body", x: 0, y: 0, w: 1440, h: 2000, kids });
  const html = E({ tag: "html", x: 0, y: 0, w: 1440, h: 2000, kids: [body] });
  const document = { documentElement: html, body, createRange() { return { selectNodeContents(n) { this.n = n; }, getClientRects() { return this.n.rects || []; } }; } };
  return measure({ page: "t", state: "", width: 1440, document, view: { innerWidth: 1440, innerHeight: 800, scrollY: 0, getComputedStyle: (e) => e.cs } });
}
const ov = (out) => out.filter((f) => f.kind === "overlap");
// 正：祖先块的背景包着里面的字，不是遮挡（related(X 祖先, S 子) 必须为 true；不对称会误报卡点）
const outer = E({ x: 0, y: 0, w: 300, h: 80, cs: WHITE });
const inner = E({ x: 10, y: 10, w: 200, h: 20 });
T(inner, "这是要读的说明文字", [[10, 10, 180, 16]]);
outer.childNodes.push(inner); inner.parentNode = outer;
const pos = ov(page([outer]));
if (pos.length) { console.error("祖先背景误报遮挡：" + JSON.stringify(pos[0])); process.exit(1); }
// 反：兄弟块真盖住文字，必须照报卡点
const t = E({ x: 10, y: 110, w: 200, h: 20 }); T(t, "被盖住的说明文字", [[10, 110, 180, 16]]);
const cover = E({ x: 20, y: 110, w: 160, h: 20, cls: "banner", cs: WHITE });
const neg = ov(page([t, cover]));
if (neg.length !== 1 || neg[0].level !== "卡点" || String(neg[0].detail).indexOf("89%") < 0) { console.error("兄弟真遮挡没抓到：" + JSON.stringify(neg)); process.exit(1); }
// 反：父块里定位的子元素压到字，related(X 子, S 父) 也必须为 true 但例外照报（不是一刀跳过）
const p = E({ x: 100, y: 600, w: 176, h: 20, cs: { position: "relative" } }); T(p, "这是一段要读的说明文字", [[100, 600, 176, 19]]);
const c = E({ x: 120, y: 600, w: 160, h: 26, cls: "label", cs: Object.assign({ position: "absolute" }, WHITE) }); p.childNodes.push(c); c.parentNode = p;
const child = ov(page([p]));
if (child.length !== 1 || child[0].level !== "卡点") { console.error("定位子元素遮挡没抓到：" + JSON.stringify(child)); process.exit(1); }
process.stdout.write("F6_RELATED_OK\n");
JSF6
  node "$T/f6-related.cjs" "$H/scripts/ui/measure.js" > "$T/f6-related.out" 2>&1; r6=$?
  [ "$r6" = 0 ] || cat "$T/f6-related.out"
  ok "F6 measure.js related() 正反回归：父→子与子→父对称，祖先背景不误报遮挡；兄弟块、定位子元素真遮挡照报卡点（负向：related 不对称误报或遮挡漏报就红）" "$r6"
else
  ok "F6 measure.js related() 正反回归：本机没有 node，跳过（由浏览器量数用例兜底）" 0
fi

# UC-01~UC-10 / A3 回归：脱敏、错误与时间戳、KPI 卡序与口径、图表语义、移动端堆叠、日视图 X 轴与桶数上限、
# 首屏告警与空值兜底、可访问性/安全头、设计冻结包与 Golden 样板。
python3 - "$H" "$T" "$F" <<'PYUC'
import html as H, json, os, re, sys, tempfile, time, urllib.parse
H, T, F = sys.argv[1], sys.argv[2], sys.argv[3]
tmp = tempfile.mkdtemp(prefix="uc-", dir=T)
cf = os.path.join(tmp, "cf")
os.environ["FAC_HOME"] = cf
os.environ["FAC_ENGINES"] = "eng-a eng-b"
for sub in ("dispatch", "leases", "probe", "cooldown", "engines"):
    os.makedirs(os.path.join(cf, sub), exist_ok=True)
for e in ("eng-a", "eng-b"):
    p = os.path.join(cf, "engines", e); open(p, "w").write("#!/bin/sh\nexit 0\n"); os.chmod(p, 0o755)
now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
sys.path.insert(0, os.path.join(H, "scripts"))
import board, placing
start = placing.process_start(os.getpid())
open(os.path.join(cf, "dispatch", "alive"), "w").write("%d %s %d\n" % (os.getpid(), start, now))
json.dump({"state": "ok", "facts": {"cpu": 8}}, open(os.path.join(cf, "probe", "本机"), "w"))
roots = []
for name in ("alpha-service", "beta-cli"):
    root = os.path.join(tmp, name); roots.append(root)
    for d in ("_tmp/factory", ".factory/pump", ".factory/queue"):
        os.makedirs(os.path.join(root, d), exist_ok=True)
open(os.path.join(cf, "dispatch", "projects"), "w").write("\n".join(roots) + "\n")
# 当前窗口 + 上一窗口记录、两版本、验收、合并、缓存
rows = [
    ("alpha-service", "a1", "eng-a", 3600, 120, 0, "v1"),
    ("alpha-service", "a2", "eng-b", 3000, 180, 1, "v2"),
    ("alpha-service", "a3", "eng-a", 2400, 90, 0, "v2"),
    ("alpha-service", "a4", "eng-b", 10 * 86400, 150, 0, "v1"),
    ("alpha-service", "a5", "eng-a", 12 * 86400, 110, 1, "v2"),
    ("beta-cli", "b1", "eng-b", 5000, 200, 0, "v1"),
    ("beta-cli", "b2", "eng-a", 4200, 160, 0, "v2"),
    ("beta-cli", "b3", "eng-b", 11 * 86400, 130, 0, "v1"),
]
for pname, job, eng, off, wall, rc, ver in rows:
    root = os.path.join(tmp, pname)
    with open(os.path.join(root, "_tmp", "factory", "cost.jsonl"), "a") as f:
        f.write(json.dumps({"t": iso(now - off), "job": job, "engine": eng, "role": "作者",
                            "br": "factory-" + job, "wall_s": wall, "rc": rc, "ph": "end",
                            "fail_kind": ("timeout" if job == "a2" else "quota") if rc else "", "ver": ver}) + "\n")
for pname in ("alpha-service", "beta-cli"):
    root = os.path.join(tmp, pname)
    with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), "w") as f:
        f.write("%s\tv1\tfactory-a1\t0\t1\t0\n" % iso(now - 3500))
    with open(os.path.join(root, "_tmp", "factory", "accepts.tsv"), "w") as f:
        f.write("%s\tv1\tfactory-a1\teng-a\tVERIFIED\t\tx1\n" % iso(now - 3400))
        f.write("%s\tv2\tfactory-a2\teng-b\tNOT_VERIFIED\t\tx2\n" % iso(now - 3200))
    with open(os.path.join(root, "_tmp", "factory", "metrics-cache.jsonl"), "w") as f:
        f.write(json.dumps({"ts": iso(now - 2000), "job": "a1", "engine": "eng-a", "mode": "warm",
                            "input_tokens": 20000, "cache_read_tokens": 180000, "cache_write_tokens": 0,
                            "wall_s": 610, "ver": "v2"}) + "\n")
# 占用账带 conn；排队带 root，页面/API 都不许带出
lease = {"kind": "worker", "mem": 1, "pid": os.getpid(), "proc_start": start, "place": "local",
         "place_type": "local", "conn": "secret-conn-value", "project": "alpha-service",
         "job": "run-secret", "engine": "eng-a", "role": "作者", "cpu": 2, "ts": now - 60}
open(os.path.join(cf, "leases", "l1"), "w").write(json.dumps(lease) + "\n")
qd = os.path.join(tmp, "alpha-service", ".factory", "queue", "wait-secret"); os.makedirs(qd, exist_ok=True)
open(os.path.join(qd, "brief.md"), "w").write("角色：审查\n")
json.dump({"suspended": {"wait-secret": {"reason": "等人工确认"}}},
          open(os.path.join(tmp, "alpha-service", ".factory", "pump", "state.json"), "w"), ensure_ascii=False)
# 静态页 + 内嵌 JSON
page, data = board.build_static_page(now=now)
m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', page, re.S)
assert m, "静态页缺 board-data"
bd = json.loads(m.group(1))
assert "secret-conn-value" not in m.group(1) and tmp not in m.group(1)
def walk_live(obj, path=""):
    if isinstance(obj, dict):
        if "running" in obj and isinstance(obj["running"], list):
            for r in obj["running"]:
                assert "conn" not in r and "root" not in r, (path, r)
        if "waiting" in obj and isinstance(obj["waiting"], list):
            for r in obj["waiting"]:
                assert "conn" not in r and "root" not in r, (path, r)
        for k, v in obj.items():
            walk_live(v, path + "/" + str(k))
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            walk_live(v, path + "[%d]" % i)
walk_live(bd)
assert "conn" not in (bd["live"].get("running") or [{}])[0] and "root" not in (bd["live"].get("waiting") or [{}])[0]
# 安全头 + /api/data 上限与脱敏
srv = board.make_server(0, None)
import http.client, threading
th = threading.Thread(target=srv.serve_forever, daemon=True); th.start()
def api_get(q):
    c = http.client.HTTPConnection("127.0.0.1", srv.server_address[1], timeout=10)
    c.request("GET", "/api/data?" + q); r = c.getresponse(); body = r.read()
    hd = {k.lower(): v for k, v in r.getheaders()}; c.close(); return r.status, hd, body
try:
    st, hd, body = api_get("days=9999&compare=prev")
    assert st == 200, st
    assert hd.get("x-frame-options") == "DENY", hd
    csp = hd.get("content-security-policy", "")
    assert "default-src 'none'" in csp and "script-src 'unsafe-inline'" in csp and "frame-ancestors 'none'" in csp, csp
    api = json.loads(body.decode("utf-8"))
    assert api["days"] <= 365 and len(api["series"]["buckets"]) <= 62, (api["days"], len(api["series"]["buckets"]))
    assert "secret-conn-value" not in body.decode("utf-8") and tmp not in body.decode("utf-8")
    for r in api.get("running") or []: assert "conn" not in r and "root" not in r, r
    for r in api.get("waiting") or []: assert "conn" not in r and "root" not in r, r
    st, hd2, body2 = api_get("days=7")
    assert st == 200 and hd2.get("x-frame-options") == "DENY"
    api7 = json.loads(body2.decode("utf-8"))
    assert "conn" not in json.dumps(api7.get("running") or []) and "root" not in json.dumps(api7.get("waiting") or [])
finally:
    srv.shutdown(); srv.server_close()
# SSR/JS 5 卡顺序一致 + 口径 + 图表语义
order = ["kpi-throughput", "kpi-first-pass", "kpi-pace", "kpi-waste", "kpi-cache"]
ssr = page.split('id="kpis-slot"', 1)[1].split('data-layer="2"', 1)[0]
assert [ssr.index(x) for x in order] == sorted(ssr.index(x) for x in order), "SSR KPI 卡序错"
assert "较前 7 天" in ssr and "合并 +" in ssr, "KPI 环比缺基线与口径"
html_part = page.split('<script type="application/json"')[0]
assert 'class="bar-qual"' in html_part and 'class="bar-fail"' not in html_part, "质量失败柱未换 bar-qual"
assert re.search(r"一次过率[^<]*\d+(?:\.\d+)?%", html_part) and not re.search(r"一次过率[^<]*\d+(?:\.\d+)?\s*件", html_part), "一次过率 title 单位错"
assert "None →" not in html_part and "undefined" not in html_part, "SSR 对比卡露出 None/undefined"
assert 'id="error-banner"' in html_part and 'id="updated-time"' in html_part
for need in ('id="theme-toggle"', 'data-theme="dark"', 'data-theme="light"', ':focus-visible',
             'max-width:var(--container-max)', 'position:static', 'td[data-label]:not([data-label=""])::before',
             'position:sticky', 'aria-sort', '⇅', 'data-error-action="retry"', 'data-error-action="export"'):
    assert need in page, need
js = page[page.rfind("<script>"):]
for text in ("fac init", "fac dispatch join", "fac add", "fac dispatch status", "返回全部项目"):
    assert text in page or text in js, text
for need in ("AbortController", "10000", "error-banner", "updated-time", "legacyCopy", "compare-prev-action", "minimizeCompareForVer", "showTip", "data-gran", "includeGroup", "bar-qual", "fp-dot", "pagehide" if False else "Escape"):
    assert need in js, need
assert "class=\"bar-fail\"" not in js, "JS 柱图仍在用 bar-fail"
# 空值兜底：直接喂带 None 的对比块
cmp_html = board.board_ui._compare_panel({"verdict": None, "baseline_label": None, "target_label": None,
    "baseline": {"merged": None, "first_pass_pct": None, "median_wall_s": None, "waste_pct": None},
    "target": {}, "delta": {}, "metrics": [{"label": None, "baseline": None, "target": None, "delta": None}], "reasons": [None]}, hidden=False)
assert "None" not in cmp_html and "undefined" not in cmp_html and "—" in cmp_html
# JS 渲染行为（Node；没有用 Chrome 兜底）: 卡序、bar-qual、%、空值
import shutil
node_bin = shutil.which("node")
if node_bin and os.path.exists(os.path.join(T, "f1_node.cjs")):
    import subprocess
    page_path = os.path.join(T, "uc-static.html")
    open(page_path, "w", encoding="utf-8").write(page)
    r = subprocess.run([node_bin, os.path.join(T, "f1_node.cjs"), page_path, "?days=7&compare=prev"], capture_output=True, text=True, timeout=30)
    assert r.returncode == 0, r.stderr[-500:]
    rendered = json.loads(r.stdout)
    k = rendered["kpis"]
    assert [k.index(x) for x in order] == sorted(k.index(x) for x in order), "JS KPI 卡序错"
    assert "较前 7 天" in k and "合并 +" in k, "JS KPI 环球缺口径"
    assert "None →" not in rendered["compare"] and "undefined" not in rendered["compare"], "JS 对比卡露空值"
    assert 'class="bar-qual"' in rendered["trends"] and 'class="bar-fail"' not in rendered["trends"], "JS 柱图未换 bar-qual"
    assert re.search(r"一次过率[^<]*\d+(?:\.\d+)?%", rendered["trends"]) and not re.search(r"一次过率[^<]*\d+(?:\.\d+)?\s*件", rendered["trends"])
# A3 设计冻结包与 Golden 样板
for rel in (".factory/design/board/tokens.json", ".factory/design/board/tokens.css",
            ".factory/design/board/states.md", ".factory/design/board/golden/index.html", ".factory/ui.tsv"):
    assert os.path.isfile(os.path.join(H, rel)), "缺 " + rel
states_txt = open(os.path.join(H, ".factory/design/board/states.md"), encoding="utf-8").read()
for kw in ("正常", "空态", "加载", "出错", "超长", "大数据", "移动", "窄屏"):
    assert kw in states_txt, "states.md 缺 " + kw
golden = open(os.path.join(H, ".factory/design/board/golden/index.html"), encoding="utf-8").read()
assert "http://" not in golden and "https://" not in golden and "<img" not in golden
assert "alpha-service" in golden and "beta-cli" in golden and "gamma-web" in golden and "eng-a" in golden and "eng-b" in golden
for kw in ("theme-toggle", "data-theme=\"dark\"", "golden-toolbar", "正常态", "空态", "加载态", "出错态", "极长文本或大数据态", "移动端窄屏态"):
    assert kw in golden, "golden 缺 " + kw
tsv = open(os.path.join(H, ".factory/ui.tsv"), encoding="utf-8").read()
assert "board" in tsv and "定稿" in tsv
import subprocess
for target in ("board", "."):
    rr = subprocess.run(["bash", F, "ui", "gate", "freeze", target], cwd=H, capture_output=True, text=True, timeout=30)
    assert rr.returncode == 0, ("fac ui gate freeze %s 失败" % target, rr.stdout, rr.stderr)
print("UC_OK")
PYUC
r_uc=$?
[ "$r_uc" = 0 ] || cat "$T/uc.err" 2>/dev/null
ok "UC-01~UC-10 / A3 回归：静态/API 零 conn/root 泄露、X-Frame-Options/CSP、KPI 卡序与口径一致、bar-qual 与 % 单位、None/undefined 兜底、移动端/主题/可访问性/空态引导、days≤365 且桶数≤62、设计冻结包与 Golden 样板及 fac ui gate freeze 退出 0" "$r_uc"

# 真实浏览器无头量数（有 Chrome 且 Node 自带 WebSocket 时跑）：仓库原版 fac ui shots + measure.js 直接量 --serve 与 --out 静态页，
# 桌面 1440 与移动 390 都 0 overlap、0 横向溢出、0 控制台报错、0 失败请求、0 外链。
UI_NODE=""
if command -v node >/dev/null 2>&1; then
  old_ifs="$IFS"; IFS=:
  for nd in $PATH; do
    [ -x "$nd/node" ] || continue
    if "$nd/node" -e 'process.exit(typeof WebSocket==="undefined"?1:0)' >/dev/null 2>&1; then UI_NODE="$nd/node"; break; fi
  done
  IFS="$old_ifs"
fi
CHROME_BIN="$(command -v google-chrome 2>/dev/null || command -v chromium 2>/dev/null || command -v chromium-browser 2>/dev/null || true)"
if [ -n "$UI_NODE" ] && [ -n "$CHROME_BIN" ]; then
  PORT4="$(python3 - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
  FAC_HOME="$CF" "$F" board --serve "$PORT4" > "$T/serveui.out" 2>&1 & SPID5=$!
  python3 - "$PORT4" <<'PY'
import http.client, sys, time
for _ in range(100):
    try:
        c = http.client.HTTPConnection("127.0.0.1", int(sys.argv[1]), timeout=0.5); c.request("GET", "/health")
        r = c.getresponse(); r.read(); c.close()
        if r.status == 200: break
    except OSError:
        time.sleep(0.05)
PY
  FAC_HOME="$CF" "$F" board --out "$T/static-ui.html" > "$T/static-ui.out" 2>&1; rsui=$?
  PORT5="$(python3 - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
  python3 -m http.server "$PORT5" --bind 127.0.0.1 --directory "$T" > "$T/staticsrv.out" 2>&1 & SPID6=$!
  python3 - "$PORT5" <<'PY'
import http.client, sys, time
for _ in range(100):
    try:
        c = http.client.HTTPConnection("127.0.0.1", int(sys.argv[1]), timeout=0.5); c.request("GET", "/static-ui.html")
        r = c.getresponse(); r.read(); c.close()
        if r.status == 200: break
    except OSError:
        time.sleep(0.05)
PY
  cat > "$T/ui-board.json" <<JSON
{"base":"http://127.0.0.1:$PORT4/","widths":[1440,390],"pages":[{"id":"board","path":"/","states":{"normal":"","d1":"?days=1","project":"?days=7&project=p_api","version":"?ver=v1","compare":"?compare=v1..v2"}}]}
JSON
  cat > "$T/ui-static.json" <<JSON
{"base":"http://127.0.0.1:$PORT5/","widths":[1440,390],"pages":[{"id":"static","path":"/static-ui.html","states":{"normal":"","d1":"?days=1","project":"?days=7&project=p_api","projver":"?project=p_api&ver=v1","empty":"?project=rep_p1&ver=v1","compare":"?days=30&compare=prev"}}]}
JSON
  PATH="$(dirname "$UI_NODE"):$PATH" bash "$F" ui shots --list "$T/ui-board.json" --out "$T/ui-board-out" > "$T/ui-board.out" 2>&1; urc=$?
  PATH="$(dirname "$UI_NODE"):$PATH" bash "$F" ui shots --list "$T/ui-static.json" --out "$T/ui-static-out" > "$T/ui-static.out" 2>&1; ssc=$?
  kill "$SPID5" "$SPID6" 2>/dev/null; wait "$SPID5" 2>/dev/null; wait "$SPID6" 2>/dev/null
  python3 - "$T/ui-board-out" "$T/ui-static-out" <<'PYUI6' > "$T/ui-all.out" 2>&1
import json, os, sys
def check(root, exp_states, exp_pages):
    man = json.load(open(os.path.join(root, "manifest.json"), encoding="utf-8"))
    assert len(man) == len(exp_states) * 2, (root, len(man))
    assert sorted({x["width"] for x in man}) == [390, 1440], sorted({x["width"] for x in man})
    assert {x["state"] for x in man} == set(exp_states), {x["state"] for x in man}
    assert {x["page"] for x in man} == {exp_pages}, {x["page"] for x in man}
    for e in man:
        assert not e.get("error"), (root, e)
        assert not e.get("measureError"), (root, e)
        assert not e.get("consoleErrors"), (root, e["width"], e["state"], e.get("consoleErrors"))
        assert not e.get("failedRequests"), (root, e["width"], e["state"], e.get("failedRequests"))
        assert not e.get("external"), (root, e["width"], e["state"], e.get("external"))
    rows = json.load(open(os.path.join(root, "measure.json"), encoding="utf-8"))
    pages = {(r.get("page"), r.get("state"), r.get("width")) for r in rows}
    for e in man:
        assert (e["page"], e["state"], e["width"]) in pages or not rows, ("量数没跑到", root, e["page"], e["state"], e["width"])
    bad_overlap = [x for x in rows if x.get("kind") == "overlap"]
    assert not bad_overlap, ("有元素重叠", root, bad_overlap[:3])
    assert not [x for x in rows if x.get("kind") == "overflow-x"], ("有整页横向溢出", root, [x for x in rows if x.get("kind") == "overflow-x"][:3])
    assert not [x for x in rows if x.get("kind") == "tap-size" and x.get("level") == "卡点"], ("点击区域卡点", root)
    assert not [x for x in rows if x.get("kind") == "contrast" and x.get("level") == "卡点"], ("对比度卡点", root)
    return rows
r1 = check(sys.argv[1], ["normal", "d1", "project", "version", "compare"], "board")
r2 = check(sys.argv[2], ["normal", "d1", "project", "projver", "empty", "compare"], "static")
print("UI_ALL_OK", len(r1), len(r2))
PYUI6
  r2=$?
  [ "$r2" = 0 ] || cat "$T/ui-all.out"
  [ "$rsui" = 0 ] && [ "$urc" = 0 ] && [ "$ssc" = 0 ] && [ "$r2" = 0 ]
  ok "A2/F6 真实浏览器无头量数（仓库原版 fac ui shots + measure.js）：--serve 5 状态与 --out 静态 6 状态在桌面 1440×900、移动 390×844 都截成，0 overlap、0 横向溢出、0 控制台报错、0 失败请求、0 外链、0 对比度/点击区域卡点（负向：任何一屏出现遮挡/溢出/报错就红）" $?
else
  ok "A2/F6 真实浏览器无头量数：本机没有可用的 Chrome 或 Node(WebSocket)，跳过浏览器截图（已由 --out 静态与 /api/data 测试覆盖）" 0
fi

# ===== A1 新增：巡检告警与待确认 Issue 草稿接入 #alert-bar（XSS 转义、缺文件/坏 JSON 降级、双端一致） =====
echo "== 厂况页·巡检告警与待确认 Issue 草稿"
python3 - "$H" "$T" <<'PYHD'
import json, os, re, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import board, board_ui
cf = tempfile.mkdtemp(prefix="patrol-", dir=T)
old = os.environ.get("FAC_HOME")
os.environ["FAC_HOME"] = cf
try:
    # 缺文件：零报错、零额外噪音，保持原零告警状态
    d0 = board.collect(now=1000)
    assert d0["pending_issues"] == 0 and d0["alerts"] == [], (d0["pending_issues"], d0["alerts"])
    p0 = board.render(d0)
    assert "没有要你处理的 · 0 条告警 · 工厂当前没有阻断项" in p0
    # 坏 JSON / 坏草稿：静默忽略，不影响采集
    os.makedirs(os.path.join(cf, "patrol", "issue-drafts"))
    open(os.path.join(cf, "patrol", "alerts.json"), "w", encoding="utf-8").write("{坏 JSON")
    open(os.path.join(cf, "patrol", "issue-drafts", "bad.json"), "w", encoding="utf-8").write("{坏")
    d1 = board.collect(now=1000)
    assert d1["pending_issues"] == 0 and d1["alerts"] == []
    # 高优巡检告警 + 待确认草稿；草稿正文/路径/机器名绝不出现
    json.dump({"alerts": [
        {"level": "high", "project": "<script>p</script>", "kind": "卡住",
         "title": "<script>alert(1)</script>" + "长" * 300, "detail": "<img src=x onerror=alert(2)>",
         "action": "fac dispatch status --x \"<script>3</script>\"", "ts": 900},
        {"level": "low", "project": "p", "kind": "提示", "title": "低优不算"},
        {"level": "high", "project": "", "kind": "", "title": "全局问题", "detail": "<svg onload=alert(4)>",
         "action": "fac patrol --json", "ts": "2020-01-01T00:00:00Z"},
        {"level": "high", "project": "旧项目", "kind": "旧格式", "message": "旧格式标题：旧格式详情", "ts": 901},
    ]}, open(os.path.join(cf, "patrol", "alerts.json"), "w", encoding="utf-8"), ensure_ascii=False)
    json.dump({"status": "draft", "body": "SECRET-BODY-MARKER", "path": "/private/secret/path",
               "machine": "m-secret"}, open(os.path.join(cf, "patrol", "issue-drafts", "d1.json"), "w", encoding="utf-8"), ensure_ascii=False)
    json.dump({"status": "sent", "body": "SECRET-SENT"}, open(os.path.join(cf, "patrol", "issue-drafts", "d2.json"), "w", encoding="utf-8"))
    al, pending = board._read_patrol_alerts(cf)
    assert pending == 1 and len(al) == 3, (len(al), pending)
    assert all(a["source"] == "patrol" and a["why"].startswith("巡检：") for a in al)
    assert any(a["project"] == "全部项目" and a["job"] == "巡检" for a in al)
    xss = [a for a in al if a["project"] == "<script>p</script>"][0]
    assert xss["why"].endswith("…") and len(xss["why"]) <= len("巡检：") + 161, xss["why"]
    assert "action" in xss and "fac dispatch status" in xss["action"], xss
    oldfmt = [a for a in al if a["project"] == "旧项目"][0]
    assert "旧格式标题" in oldfmt["why"] and "旧格式详情" in oldfmt["why"] and "action" not in oldfmt, oldfmt
    glob = [a for a in al if a["project"] == "全部项目"][0]
    assert "全局问题" in glob["why"] and "svg" in glob["why"] and glob.get("action") == "fac patrol --json", glob
    d = board.collect(now=1000)
    assert d["pending_issues"] == 1 and len(d["alerts"]) == 3, (d["pending_issues"], d["alerts"])
    page = board.render(d)
    assert "巡检：&lt;script&gt;alert(1)&lt;/script&gt;" in page and "<script>alert(1)</script>" not in page
    assert "&lt;svg onload=alert(4)&gt;" in page and "<svg onload=alert(4)>" not in page
    assert "&lt;script&gt;3&lt;/script&gt;" in page and "<script>3</script>" not in page
    assert "旧格式标题：旧格式详情" in page and "fac patrol" in page and "fac patrol --json" in page
    assert "待确认工厂 Bug 草稿 1 条" in page and "fac issue-report list" in page
    assert "SECRET-BODY-MARKER" not in page and "m-secret" not in page and "/private/secret/path" not in page
    live = board._live_from(d)
    assert live["pending_issues"] == 1
    api = board.api_payload(now=1000, project="p_normal")
    assert api["pending_issues"] == 1
    page_static, _data = board.build_static_page(now=1000)
    m = re.search(r'<script type="application/json" id="board-data">(.*?)</script>', page_static, re.S)
    assert m, "静态页缺 board-data"
    bd = json.loads(m.group(1))
    assert bd["live"]["pending_issues"] == 1
    assert any(a.get("source") == "patrol" for a in bd["live"]["alerts"])
    assert "SECRET-BODY-MARKER" not in m.group(1) and "m-secret" not in m.group(1)
    open(os.path.join(T, "patrol-alert.html"), "w", encoding="utf-8").write(page_static)
    open(os.path.join(T, "patrol-live.json"), "w", encoding="utf-8").write(json.dumps(bd["live"], ensure_ascii=False))
finally:
    if old is None:
        os.environ.pop("FAC_HOME", None)
    else:
        os.environ["FAC_HOME"] = old
print("ok")
PYHD
r_py=$?
r_js=0
if command -v node >/dev/null 2>&1; then
  node "$T/f1_node.cjs" "$T/patrol-alert.html" "" > "$T/patrol-node.json" 2> "$T/patrol-node.err"; nrc=$?
  if [ "$nrc" = 0 ]; then
    python3 - "$H" "$T" <<'PYHDJS'
import json, os, sys
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import board_ui
live = json.load(open(os.path.join(T, "patrol-live.json"), encoding="utf-8"))
got = json.load(open(os.path.join(T, "patrol-node.json"), encoding="utf-8")).get("alerts") or ""
want = board_ui._alerts(live)
assert got == want, ("JS 与服务端告警栏不一致", got, want)
assert "待确认工厂 Bug 草稿 1 条" in got and "fac issue-report list" in got
assert "<script>alert(1)</script>" not in got and "<script>3</script>" not in got
assert "&lt;svg onload=alert(4)&gt;" in got and "fac patrol --json" in got
print("ok")
PYHDJS
    r_js=$?
  else
    cat "$T/patrol-node.err" 2>/dev/null; r_js=1
  fi
fi
[ "$r_py" = 0 ] && [ "$r_js" = 0 ]
ok "A1 巡检告警栏：_read_patrol_alerts 容错缺文件/坏 JSON，只取高优并截断清洗，待确认草稿只出计数不泄正文/路径/机器名；alert-bar 展示告警与 issue-report list 提示，XSS 转义，_live_from//api/data/静态 payload.live 透出 pending_issues，JS 与服务端双端一致（负向：漏转义、漏计数或泄露草稿就红）" $?

# ===== 真脚本端到端：临时 FAC_HOME 真跑 fac patrol / issue-report / health / 看板数据接口 =====
echo "== 厂况页·PT1/PT2 真脚本端到端"
E2E="$T/e2e-board"; mkdir -p "$E2E/home" "$E2E/cf/dispatch"
printf '999999 bogus 1\n' > "$E2E/cf/dispatch/alive"
HOME="$E2E/home" FAC_HOME="$E2E/cf" bash "$F" patrol --once --json > "$T/e2e-patrol.json" 2> "$T/e2e-patrol.err"; e_pr=$?
python3 - "$T/e2e-patrol.json" "$E2E/cf" <<'PYEP'
import json, os, sys
out = json.load(open(sys.argv[1], encoding="utf-8"))
assert isinstance(out.get("alerts"), list) and out["alerts"], out
a = out["alerts"][0]
assert a.get("level") == "high" and a.get("title") and a.get("detail") and a.get("action") and a.get("message"), a
disk = json.load(open(os.path.join(sys.argv[2], "patrol", "alerts.json"), encoding="utf-8"))
assert disk.get("alerts") and disk["alerts"][0].get("title") == a["title"], disk
PYEP
e_py=$?
cat > "$T/e2e-tb.txt" <<'E2ETB'
Traceback (most recent call last):
  File "scripts/pump.py", line 42, in run
    tick()
AssertionError: boom
E2ETB
HOME="$E2E/home" FAC_HOME="$E2E/cf" FAC_AUTO_ISSUE=off bash "$F" issue-report record --source scripts/pump.py --error "$(cat "$T/e2e-tb.txt")" > "$T/e2e-rec.out" 2>&1; e_rec=$?
HOME="$E2E/home" FAC_HOME="$E2E/cf" bash "$F" issue-report list --json > "$T/e2e-list.json" 2> "$T/e2e-list.err"; e_ls=$?
python3 - "$T/e2e-list.json" "$E2E/cf" <<'PYEL'
import glob, json, os, sys
r = json.load(open(sys.argv[1], encoding="utf-8"))
assert r.get("pending") == 1 and len(r.get("drafts") or []) == 1, r
d = os.path.join(sys.argv[2], "patrol", "issue-drafts")
files = [f for f in glob.glob(os.path.join(d, "*.json")) if json.load(open(f, encoding="utf-8")).get("status") == "draft"]
assert len(files) == 1, files
PYEL
e_ld=$?
FAKE_MAIN=success TMPDIR="$T" HOME="$E2E/home" FAC_HOME="$E2E/cf" bash "$F" health > "$T/e2e-health.out" 2>&1; e_h=$?
has "$(cat "$T/e2e-health.out")" '巡检告警 1 条' && has "$(cat "$T/e2e-health.out")" 'fac patrol' && has "$(cat "$T/e2e-health.out")" '待确认的工厂 Bug 草稿 1 条' && has "$(cat "$T/e2e-health.out")" 'fac issue-report list'; e_hg=$?
python3 - "$H" "$E2E/cf" <<'PYEB'
import json, os, sys
H, cf = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
os.environ["FAC_HOME"] = cf
import board
al, pending = board._read_patrol_alerts(cf)
assert pending == 1 and len(al) == 1 and al[0]["source"] == "patrol", (al, pending)
assert "调度室失活" in al[0]["why"] and al[0].get("action", "").startswith("fac dispatch status"), al
d = board.collect(now=__import__("time").time())
assert d["pending_issues"] == 1 and any(a.get("source") == "patrol" for a in d["alerts"]), d["alerts"]
api = board.api_payload(now=d["now"], project="")
assert api["pending_issues"] == 1 and any(a.get("source") == "patrol" for a in (api.get("alerts") or [])), api.get("alerts")
page, _ = board.build_static_page(now=d["now"])
assert "待确认工厂 Bug 草稿 1 条" in page and "fac issue-report list" in page
assert "巡检：调度室失活" in page and "fac dispatch status" in page and "AssertionError" not in page
print("ok")
PYEB
e_b=$?
FAC_HOME="$E2E/cf" bash "$F" board --out "$T/e2e-board.html" > "$T/e2e-board.out" 2>&1; e_bo=$?
has "$(cat "$T/e2e-board.html")" '巡检：调度室失活' && has "$(cat "$T/e2e-board.html")" '待确认工厂 Bug 草稿 1 条' && has "$(cat "$T/e2e-board.html")" 'fac issue-report list'; e_bg=$?
[ "$e_pr" = 0 ] && [ "$e_py" = 0 ] && [ "$e_rec" = 0 ] && [ "$e_ls" = 0 ] && [ "$e_ld" = 0 ] && [ "$e_h" = 0 ] && [ "$e_hg" = 0 ] && [ "$e_b" = 0 ] && [ "$e_bo" = 0 ] && [ "$e_bg" = 0 ]
ok "PT1/PT2 真脚本端到端：临时 FAC_HOME 真调 fac patrol --once --json、fac issue-report record/list --json、fac health、board.collect/api_payload/静态页与 fac board --out；告警读 title/detail/action、草稿数一致且引导命令为 fac patrol / fac issue-report list（负向：任一步退出非 0 或计数/字段对不上就红）" $?

# ===== 体验分回归：report.project_snapshot/_analyze_core 的 ux 字段（有效设计审查、坏 JSON 不拉低均分、
# 12 列 fulltest.tsv 与 8/11 列证据目录 ux-review.json 回退、无数据 0/None）及 board_ui 服务端+JS 渲染转义 =====
UXB="$T/uxboard"; mkdir -p "$UXB"
python3 - "$H" "$UXB" "$ANCHOR" <<'PYUXFIX'
import copy, json, os, sys
H, base, now = sys.argv[1], sys.argv[2], float(sys.argv[3])
sys.path.insert(0, os.path.join(H, "scripts"))
sys.path.insert(0, os.path.join(H, "scripts", "ui"))
import board_ui, report, ux

def mkroot(name):
    root = os.path.join(base, name)
    os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
    return root

def write_trace(mod, module):
    os.makedirs(mod, exist_ok=True)
    trace = {"v": 1, "module": module, "source": "map.md",
             "goals": [{"id": "G1", "system": "web", "role": "主管", "action": "看首页",
                        "handoff": "看板交回主管", "in_scope": True,
                        "entry_pages": ["/home"], "feature_maps": ["/home 概览"]}],
             "glossary": {}}
    with open(os.path.join(mod, "goal-trace.json"), "w", encoding="utf-8") as f:
        json.dump(trace, f, ensure_ascii=False)

DIM_MAX = {"D1_goal": 18, "D2_flow": 16, "D3_copy": 16, "D4_ux": 15, "D5_visual": 15, "D6_reality": 20}

def review_obj(scores, stage, **extra):
    dims = {k: {"max": DIM_MAX[k], "score": v, "evidence": "e"} for k, v in scores.items()}
    d = {"v": 1, "stage": stage, "dimensions": dims, "vetos": [], "veto_triggered": False,
         "findings": [], "goals_checked": ["G1"], "goals_missing": [],
         "questions_answered": {q: {"answer": "a"} for q in
                                ("Q1", "Q2", "Q3", "Q4", "Q5", "Q6", "Q7", "Q8", "Q9", "Q10")}}
    d.update(extra)
    return d

def write_design(root, module, scores):
    mod = os.path.join(root, ".factory", "design", module)
    os.makedirs(mod, exist_ok=True)
    with open(os.path.join(mod, "tokens.json"), "w", encoding="utf-8") as f:
        f.write('{"color":"ok"}\n')
    write_trace(mod, module)
    dg = ux.compute_design_digest(mod_dir=mod)
    assert dg["ok"] and dg["digest"], dg
    with open(os.path.join(mod, "ux-review.json"), "w", encoding="utf-8") as f:
        json.dump(review_obj(scores, "design", target_digest=dg["digest"]), f, ensure_ascii=False)

def write_product(evdir, scores):
    os.makedirs(evdir, exist_ok=True)
    with open(os.path.join(evdir, "ux-review.json"), "w", encoding="utf-8") as f:
        json.dump(review_obj(scores, "product", head_sha="abcdef1234567", round="r1"), f, ensure_ascii=False)

def write_tsv(root, cols):
    p = os.path.join(root, "_tmp", "factory", "fulltest.tsv")
    with open(p, "w", encoding="utf-8") as f:
        f.write("\t".join(cols) + "\n")

S92 = {"D1_goal": 17, "D2_flow": 15, "D3_copy": 15, "D4_ux": 14, "D5_visual": 14, "D6_reality": 17}
S90 = {"D1_goal": 17, "D2_flow": 15, "D3_copy": 14, "D4_ux": 14, "D5_visual": 13, "D6_reality": 17}
S91 = {"D1_goal": 17, "D2_flow": 15, "D3_copy": 15, "D4_ux": 14, "D5_visual": 14, "D6_reality": 16}
S93 = {"D1_goal": 17, "D2_flow": 15, "D3_copy": 15, "D4_ux": 15, "D5_visual": 14, "D6_reality": 17}
S77 = {"D1_goal": 15, "D2_flow": 13, "D3_copy": 13, "D4_ux": 12, "D5_visual": 12, "D6_reality": 12}

r_none = mkroot("none")
r_valid = mkroot("valid")
write_design(r_valid, "home", S92)
ev12 = os.path.join(r_valid, "_tmp", "factory", "ev12")
write_product(ev12, S77)  # 12 列非空时必须以第 12 列为准
write_tsv(r_valid, ["2027-01-01T00:00:00Z", "v1", "abc1234", "eng", "VERIFIED",
                    "能通=过;能用=过;好用=过;好看=过", "acct", ev12, "L3", "", "{}", "88.5"])

r_bad = mkroot("bad")
os.makedirs(os.path.join(r_bad, ".factory", "design", "home"), exist_ok=True)
with open(os.path.join(r_bad, ".factory", "design", "home", "ux-review.json"), "w", encoding="utf-8") as f:
    f.write("{坏 JSON")

r_mixed = mkroot("mixed")
write_design(r_mixed, "good", S90)
os.makedirs(os.path.join(r_mixed, ".factory", "design", "bad"), exist_ok=True)
with open(os.path.join(r_mixed, ".factory", "design", "bad", "ux-review.json"), "w", encoding="utf-8") as f:
    f.write("{坏")

r_fb8 = mkroot("fb8")
ev8 = os.path.join(r_fb8, "_tmp", "factory", "ev8")
write_product(ev8, S91)
write_tsv(r_fb8, ["2027-01-01T00:00:00Z", "v1", "abc1234", "eng", "VERIFIED",
                  "能通=过;能用=过;好用=过;好看=过", "acct", ev8])

r_fb11 = mkroot("fb11")
ev11_rel = os.path.join("_tmp", "factory", "ev11")
write_product(os.path.join(r_fb11, ev11_rel), S93)
write_tsv(r_fb11, ["2027-01-01T00:00:00Z", "v1", "abc1234", "eng", "INCONCLUSIVE",
                   "能通=过;能用=过;好用=过;好看=过", "acct", ev11_rel, "L3", "chains", "{}"])

r_over = mkroot("overscore")
write_design(r_over, "good", S90)
mod_over = os.path.join(r_over, ".factory", "design", "over")
os.makedirs(mod_over, exist_ok=True)
with open(os.path.join(mod_over, "tokens.json"), "w", encoding="utf-8") as f:
    f.write('{"color":"ok"}\n')
write_trace(mod_over, "over")
dg_over = ux.compute_design_digest(mod_dir=mod_over)
over_scores = dict(S92)
over_scores["D1_goal"] = 999
with open(os.path.join(mod_over, "ux-review.json"), "w", encoding="utf-8") as f:
    json.dump(review_obj(over_scores, "design", target_digest=dg_over["digest"]), f, ensure_ascii=False)

r_link = mkroot("symlink")
write_design(r_link, "good", S90)
r_outside = mkroot("outside")
write_design(r_outside, "ext", S92)
os.symlink(os.path.join(r_outside, ".factory", "design", "ext"),
           os.path.join(r_link, ".factory", "design", "link"))

t0, t1 = now - 7 * 86400.0, now + 1.0

def ux_of(root):
    return report.project_snapshot(root, t0, t1, now)["ux"]

u_none = ux_of(r_none)
assert u_none["design_modules"] == 0 and u_none["design_passed"] == 0 and u_none["design_invalid"] == 0, u_none
assert u_none["design_scores"] == [] and u_none["design_avg_score"] is None, u_none
assert u_none["product_score"] == "" and u_none["product_verdict"] == "", u_none

u_valid = ux_of(r_valid)
assert u_valid["design_modules"] == 1 and u_valid["design_passed"] == 1 and u_valid["design_invalid"] == 0, u_valid
assert u_valid["design_scores"] == [92] and u_valid["design_avg_score"] == 92, u_valid
assert u_valid["product_score"] == "88.5" and u_valid["product_verdict"] == "VERIFIED", u_valid

u_bad = ux_of(r_bad)
assert u_bad["design_modules"] == 1 and u_bad["design_passed"] == 0 and u_bad["design_invalid"] == 1, u_bad
assert u_bad["design_scores"] == [] and u_bad["design_avg_score"] is None, u_bad

u_mixed = ux_of(r_mixed)
assert u_mixed["design_modules"] == 2 and u_mixed["design_passed"] == 1 and u_mixed["design_invalid"] == 1, u_mixed
assert u_mixed["design_scores"] == [90] and u_mixed["design_avg_score"] == 90, u_mixed

u_fb8 = ux_of(r_fb8)
assert u_fb8["product_score"] == "91" and u_fb8["product_verdict"] == "VERIFIED", u_fb8
u_fb11 = ux_of(r_fb11)
assert u_fb11["product_score"] == "93" and u_fb11["product_verdict"] == "INCONCLUSIVE", u_fb11

u_over = ux_of(r_over)
assert u_over["design_modules"] == 2 and u_over["design_passed"] == 1 and u_over["design_invalid"] == 1, u_over
assert u_over["design_scores"] == [90] and u_over["design_avg_score"] == 90, u_over
u_link = ux_of(r_link)
assert u_link["design_modules"] == 2 and u_link["design_passed"] == 1 and u_link["design_invalid"] == 1, u_link
assert u_link["design_scores"] == [90] and u_link["design_avg_score"] == 90, u_link

roots = sorted([r_none, r_valid, r_bad, r_mixed, r_fb8, r_fb11],
               key=lambda r: (os.path.basename(os.path.normpath(r)), r))
core = report._analyze_core(roots, now, t0, t1)
uxa = core["quality"]["ux"]
assert uxa["design_modules"] == 4 and uxa["design_passed"] == 2 and uxa["design_invalid"] == 2, uxa
assert uxa["design_avg_score"] == 91.0, uxa
assert uxa["product_score"] == "93" and uxa["product_verdict"] == "INCONCLUSIVE", uxa
snap_all = report.snapshot(roots, now=now, days=7.0)
assert snap_all["quality"]["ux"] == uxa, (snap_all["quality"]["ux"], uxa)

# 服务端 qualityHtml 对应函数 _quality：有数据展示、XSS 转义、无数据零输出
snap = report.snapshot([r_valid], now=now, days=7.0)
snap_ux = copy.deepcopy(snap)
snap_ux["quality"]["ux"] = {"design_modules": 2, "design_passed": 1, "design_invalid": 1,
                            "design_avg_score": 91.5, "product_score": "88.5", "product_verdict": "VERIFIED"}
txt_ux = report.render_text(snap_ux)
md_ux = report.render_markdown(snap_ux)
for line in (txt_ux, md_ux):
    assert "体验分：" in line and "91.5" in line and "1/2" in line and "异常 1" in line and "88.5" in line and "VERIFIED" in line, line[:1200]
snap_ql = copy.deepcopy(snap)
snap_ql["quality"] = {"ux": {}}
snap_ql["quality_loop"]["ux"] = {"design_modules": 1, "design_passed": 1, "design_invalid": 0,
                                 "design_avg_score": 88.0, "product_score": "", "product_verdict": ""}
assert "体验分：" in report.render_text(snap_ql) and "88.0" in report.render_markdown(snap_ql)
assert report._md_cell("a&b<c>d|e") == "a&amp;b&lt;c&gt;d／e"
xss_md = "<img src=x onerror=1>"
snap_md_xss = copy.deepcopy(snap)
snap_md_xss["project_names"] = [xss_md]
snap_md_xss["projects"] = [{"project": xss_md}]
snap_md_xss["reminders"] = [xss_md]
snap_md_xss["compare"] = {"verdict": xss_md, "baseline_label": xss_md, "target_label": xss_md,
                          "reasons": [xss_md],
                          "metrics": [{"label": xss_md, "baseline": xss_md, "target": xss_md, "delta": xss_md}]}
snap_md_xss["quality_loop"]["top_rework"] = [{"project": xss_md, "branch": xss_md, "rounds": 1, "author_engine": xss_md}]
snap_md_xss["quality_loop"]["blocked_by_gate"] = [{"gate": xss_md, "count": 1}]
snap_md_xss["delta"] = {"baseline_label": xss_md}
md_xss = report.render_markdown(snap_md_xss)
assert xss_md not in md_xss and "<img" not in md_xss and "&lt;img src=x onerror=1&gt;" in md_xss, md_xss[:1500]
live = {"now": now, "summary": {"running": 0, "waiting": 0, "done24": 0, "merged24": 0},
        "alerts": [], "machines": [], "pending_issues": 0, "running": [], "waiting": [],
        "disp_alive": True}
snap_xss = copy.deepcopy(snap)
snap_xss["quality"]["ux"] = {"design_modules": 2, "design_passed": 1, "design_avg_score": 91.5,
                             "product_score": "88<img src=x onerror=alert(1)>", "product_verdict": "VERIFIED"}
srv = board_ui._quality(snap_xss)
assert "体验审查：设计通过 1/2（均分 91.5） · 成品分 88&lt;img src=x onerror=alert(1)&gt;" in srv, srv
assert "<img" not in srv, srv
snap_prod = copy.deepcopy(snap)
snap_prod["quality"]["ux"] = {"design_modules": 0, "design_passed": 0, "design_avg_score": None,
                              "product_score": "77", "product_verdict": "VERIFIED"}
assert "体验审查：设计通过 0/0（均分 —） · 成品分 77" in board_ui._quality(snap_prod)
snap_none = copy.deepcopy(snap)
snap_none["quality"]["ux"] = {"design_modules": 0, "design_passed": 0, "design_invalid": 0,
                              "design_avg_score": None, "product_score": "", "product_verdict": ""}
srv_none = board_ui._quality(snap_none)
assert "体验审查" not in srv_none, srv_none

def page_for(snap_obj, name):
    payload = {
        "mode": "static", "schema": 2, "now": now,
        "project_names": snap_obj.get("project_names") or [],
        "versions": snap_obj.get("versions") or [],
        "snapshots": {"1": snap_obj, "7": snap_obj, "30": snap_obj},
        "version_snapshots": {}, "version_compares": {},
        "project_snapshots": {}, "project_version_snapshots": {}, "project_version_compares": {},
        "compare_prev": {}, "project_compare_prev": {},
        "markdowns": {"all:7": "# 工厂复盘报告\n"},
        "cache_modes": {"7": {}}, "live": live, "project_live": {},
        "empty_snapshot": report.snapshot([], now=now, days=30),
    }
    page = board_ui.render_page(snap_obj, live, payload, extra={"cache_modes": {}})
    with open(os.path.join(base, name), "w", encoding="utf-8") as f:
        f.write(page)
    return page

page_xss = page_for(snap_xss, "ux-xss.html")
pre_xss = page_xss.split("<script", 1)[0]
assert "体验审查：设计通过 1/2（均分 91.5） · 成品分 88&lt;img src=x onerror=alert(1)&gt;" in pre_xss
assert "<img" not in pre_xss
page_none = page_for(snap_none, "ux-none.html")
pre_none = page_none.split("<script", 1)[0]
assert "体验审查" not in pre_none, pre_none[:500]
print("UXFIXOK")
PYUXFIX
r_uxfix=$?

if command -v node >/dev/null 2>&1; then
  node "$T/f1_node.cjs" "$UXB/ux-xss.html" "" > "$UXB/ux-xss.json" 2> "$UXB/ux-xss.err"; r_n1=$?
  node "$T/f1_node.cjs" "$UXB/ux-none.html" "" > "$UXB/ux-none.json" 2> "$UXB/ux-none.err"; r_n2=$?
  python3 - "$UXB" <<'PYUXJS'
import json, os, sys
base = sys.argv[1]
t = json.load(open(os.path.join(base, "ux-xss.json"), encoding="utf-8")).get("trends") or ""
want = "体验审查：设计通过 1/2（均分 91.5） · 成品分 88&lt;img src=x onerror=alert(1)&gt;"
assert want in t, t[:1200]
assert "<img" not in t, t[:1200]
t2 = json.load(open(os.path.join(base, "ux-none.json"), encoding="utf-8")).get("trends") or ""
assert "体验审查" not in t2, t2[:1200]
print("UXJSOK")
PYUXJS
  r_uxjs=$?
else
  echo "  （本机没有 node，跳过 JS qualityHtml 实跑断言）"
  r_n1=0; r_n2=0; r_uxjs=0
fi
[ "$r_uxfix" = 0 ] && [ "$r_n1" = 0 ] && [ "$r_n2" = 0 ] && [ "$r_uxjs" = 0 ]; r_ux1=$?
[ "$r_ux1" = 0 ] || { echo "--ux1 failed: fix=$r_uxfix n1=$r_n1 n2=$r_n2 js=$r_uxjs--"; cat "$UXB/ux-xss.err" "$UXB/ux-none.err" 2>/dev/null; }
ok "体验分 report/board 正反回归：有效设计审查计均分、坏 JSON/999 越界分/软链设计模块记 design_invalid 不拉低均分、无数据 0/None；12 列 fulltest.tsv 与 8/11 列 evidence_dir/ux-review.json 回退都能出成品分；render_text/render_markdown 露出体验分、Markdown 项目名与标题转义 XSS；board_ui 服务端与 JS qualityHtml 均展示且 esc 转义 XSS、无数据零噪音（负向：漏渲染、漏转义或坏 JSON 拉低均分就红）" "$r_ux1"
