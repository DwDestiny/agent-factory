echo "== 厂况页"
# 这一节单独一片。公共夹具 sc_fixture 已建好假 HOME、假仓库、替身；这里再造 3 个项目：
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
import json, os, re, sys
H, now, outp = sys.argv[1], float(sys.argv[2]), sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import board
d = board.collect(now=now)
s = d["summary"]
assert (s["running"], s["waiting"], s["today_done"], s["today_merged"]) == (3, 3, 6, 3), s
# 负向核对：标保留但进程没了的 ghost 不能算在跑，否则 running 会变 4、占核会变 15
assert "ghost" not in [r["job"] for r in d["running"]]
assert sorted(r["job"] for r in d["running"]) == sorted(["run1", "<script>alert(1)</script>", "badrun"])
assert [r["job"] for r in d["waiting"] if r["job"] == "ghost"] == []
pt = {r["name"]: r for r in d["project_table"]}
assert pt["p_normal"] == {"name": "p_normal", "done": 5, "total": 6, "merged": 2, "rate": "83%", "median": 210}, pt
assert pt["p_missing"] == {"name": "p_missing", "done": 0, "total": 0, "merged": 0, "rate": "件数太少", "median": None}, pt
assert pt["p_bad"] == {"name": "p_bad", "done": 1, "total": 1, "merged": 1, "rate": "件数太少", "median": 10}, pt
wt = {r["name"]: r for r in d["worker_table"]}
assert wt["zcode"] == {"name": "zcode", "done": 5, "total": 6, "merged": 2, "rate": "83%", "median": 210}, wt
assert wt["pi"] == {"name": "pi", "done": 1, "total": 1, "merged": 1, "rate": "件数太少", "median": 10}, wt
# 负向核对：8 天前的 old 被 7 天窗口排除；坏行没有算成一件
assert "old" not in json.dumps(d["project_table"])
m = {x["name"]: x for x in d["machines"]}
assert (m["m1"]["running"], m["m1"]["used"], m["m1"]["total"]) == (3, 7, 4), m
assert (m["m2"]["running"], m["m2"]["used"], m["m2"]["total"]) == (0, 0, None), m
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
# 数字与版式
assert "现在 <span class=\"num\">3</span> 件在跑，<span class=\"num\">3</span> 件在等。今天做完 <span class=\"num\">6</span> 件，合了 <span class=\"num\">3</span> 件。" in page
assert "7 / 4 核" in page and 'class="meter over"' in page and "width:100.0%" in page
assert "写代码" in page and "审查" in page and "验收" in page
assert "没有要你处理的" not in page and "停着：" in page and "等额度没人等了" in page
assert page.count("<svg") == 2 and 'data-kind="bar"' in page and 'data-kind="line"' in page
assert "UTC" in page and 'data-utc="' in page and "visibilitychange" in page and "60000" in page
assert "http://" not in page and "https://" not in page and "<img" not in page
assert "<details" not in page
print("ok")
PY
[ $? = 0 ]; ok "数字算得对：3 件在跑/3 件在等/今天 6 件/合 3 件；7 天比例和中间用时对；转义、UTC、内联图、60 秒刷新（负向核对：ghost、旧记录、坏行混进数字或原始标签进页面就红）" $?

# 空数据：没有一件活时该显示的字，不能是空块
python3 - "$H" <<'PY'
import os, sys, tempfile
H = sys.argv[1]
home = tempfile.mkdtemp()
os.environ["FAC_HOME"] = home   # 要在 import places 前面设：places.CFG 在导入时算一次
sys.path.insert(0, os.path.join(H, "scripts"))
import board
d = board.collect()
p = board.render(d)
assert d["summary"]["running"] == 0 and d["summary"]["waiting"] == 0
assert "没有要你处理的" in p and "没有在跑或等着的活" in p
assert "最近 24 小时还没有做完的记录" in p
print("ok")
PY
[ $? = 0 ]; ok "空数据：没有要你处理的、没有在跑或等着的、24 小时无记录（负向：仍显示块或报错就红）" $?

# 超过 20 行：先 20 行，其余进 details
python3 - "$T/bp/p_missing" "$ANCHOR" <<'PY'
import os, sys, time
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
# 20 条数据行 + 1 行表头 + 2 个分组行（p_bad、p_normal）
rows = re.findall(r'<tr>\s*<td class="job"', first)
assert len(rows) == 20, len(rows)
# 负向核对：后面的行不能先漏在 details 外面
assert "many21" in p.split("<details>", 1)[1]
print("ok")
PY
r2=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ]; ok "多于 20 行先显示 20 行，其余点开看（负向：超过 20 条全铺在外面或少于 20 条就红）" $?

# 默认输出跟着 FAC 本机配置目录，路径是 ~/.config/factory/board/index.html
r1="$(env -u FAC_HOME "$F" board 2>&1)"; r2=$?
[ "$r2" = 0 ] && [ "$r1" = "$CF/board/index.html" ] && [ -s "$CF/board/index.html" ]; r3=$?
[ "$r2" = 0 ] && [ "$r3" = 0 ]; ok "默认写 ~/.config/factory/board/index.html，跟着 FAC 本机配置目录走（负向核对：写到别处或没写文件就红）" $?

# --serve：只听 127.0.0.1、默认/指定端口、只给 / 和 /health、GET/HEAD、响应头、别的路径 404
PORT="$(python3 - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
"$F" board --serve "$PORT" > "$T/serve.out" 2>&1 & SPID=$!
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
    assert h.get("x-robots-tag") == "noindex", h
    assert h.get("x-content-type-options") == "nosniff", h
    if method == "HEAD":
        assert body == b"", method
    if path == "/" and method == "GET":
        assert "厂况" in body.decode("utf-8", "replace")
    if path == "/health":
        assert json.loads(body).get("ok") is True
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
[ "$r1" = 0 ]; ok "board --serve 只听 127.0.0.1，只认 GET/HEAD 和 /、/health，别的路径 404，带三个安全响应头（负向：绑定 0.0.0.0、漏头、/nope 返回 200 都红）" $?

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
