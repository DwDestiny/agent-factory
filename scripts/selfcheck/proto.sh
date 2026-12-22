echo "== 参考协议客户端与自检片（YCP v1，Issue #150）"
# 全程离线：用 sc_fixture 的临时 HOME/FAC_HOME 和一次性仓库，探针与配置都建在 $T 下，跑完随夹具收走，不碰宿主 ~/.config/factory。
# 参考客户端实跑由探针直接调 assets/examples/proto_client.py；探针里的 JSON-RPC 交互都是真起 scripts/fac proto 进程。
cat > "$T/proto_probe.py" <<'PY'
import json, os, select, shutil, stat, subprocess, sys, time
H, T = sys.argv[1], sys.argv[2]
FAC = os.path.join(H, "scripts", "fac")
BASE = os.environ.copy()
REPO = os.path.join(T, "r")
sys.path.insert(0, os.path.join(H, "scripts"))

def new_cfg(name, workers=False, project=None, places=None, extra=None):
    d = os.path.join(T, "cfg-" + name)
    os.makedirs(d, exist_ok=True)
    if workers:
        shutil.copytree(os.path.join(BASE["HOME"], ".config", "factory", "engines"), os.path.join(d, "engines"))
    if project:
        os.makedirs(os.path.join(d, "dispatch"), exist_ok=True)
        open(os.path.join(d, "dispatch", "projects"), "w", encoding="utf-8").write(project + "\n")
    if places is not None:
        open(os.path.join(d, "places"), "w", encoding="utf-8").write(places)
    e = dict(BASE)
    e["FAC_HOME"] = d
    for k in ("FAC_DISABLED_PLACES", "YCP_BLOCKED_HARNESSES", "FAC_BLOCKED_CLIS"):
        e.pop(k, None)
    if extra:
        e.update(extra)
    return e, d

class Client:
    def __init__(self, env, cwd=None, argv=None, errfile=None):
        self.errf = open(errfile, "wb") if errfile else None
        self.p = subprocess.Popen(argv or ["bash", FAC, "proto"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=self.errf or subprocess.DEVNULL, cwd=cwd or T, env=env)
        self.buf, self.raw, self.events = b"", [], []
    def line(self, limit=10):
        end = time.time() + limit
        while b"\n" not in self.buf:
            if self.p.poll() is not None and not self.buf:
                raise RuntimeError("proto 提前退出 rc=%s" % self.p.returncode)
            left = end - time.time()
            if left <= 0:
                raise RuntimeError("等协议行超时")
            r, _, _ = select.select([self.p.stdout], [], [], left)
            if not r:
                raise RuntimeError("等协议行超时")
            chunk = os.read(self.p.stdout.fileno(), 65536)
            if not chunk:
                raise RuntimeError("协议流 EOF")
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        self.raw.append(line)
        return line
    def frame(self, limit=10):
        while True:
            raw = self.line(limit).strip()
            if not raw:
                continue
            try:
                m = json.loads(raw.decode("utf-8"))
            except Exception:
                continue
            if isinstance(m, dict):
                return m
    def ready(self, limit=10):
        while True:
            m = self.frame(limit)
            if m.get("method") == "ycp/ready":
                return m
    def send(self, obj):
        self.p.stdin.write((json.dumps(obj, ensure_ascii=False) + "\n").encode("utf-8"))
        self.p.stdin.flush()
    def req(self, rid, method, params=None, limit=15):
        m = {"jsonrpc": "2.0", "id": rid, "method": method}
        if params is not None:
            m["params"] = params
        self.send(m)
        return self.wait_id(rid, limit)
    def wait_id(self, rid, limit=15):
        while True:
            m = self.frame(limit)
            if m.get("method") == "ycp/event":
                self.events.append(m.get("params") or {})
                continue
            if m.get("id") == rid:
                return m
    def call_ok(self, rid, method, params=None, limit=15):
        m = self.req(rid, method, params, limit)
        if "error" in m:
            raise AssertionError("%s 报错 %r" % (method, m["error"]))
        return m.get("result") or {}
    def call_err(self, rid, method, params=None, limit=15):
        m = self.req(rid, method, params, limit)
        if "error" not in m:
            raise AssertionError("%s 应报错却成功 %r" % (method, m.get("result")))
        return m["error"]
    def wait_exit(self, limit=5):
        rc = self.p.wait(timeout=limit)
        if self.errf:
            self.errf.close()
            self.errf = None
        return rc
    def close(self):
        try:
            if self.p.stdin and not self.p.stdin.closed:
                self.p.stdin.close()
        except OSError:
            pass
        if self.p.poll() is None:
            try:
                self.p.kill()
            except OSError:
                pass
        try:
            self.p.wait(timeout=5)
        except Exception:
            pass
        if self.errf:
            self.errf.close()
            self.errf = None
    def __enter__(self):
        self.ready()
        return self
    def __exit__(self, *exc):
        self.close()

def pstart(pid):
    import placing
    return placing.process_start(pid)

def s_handshake():
    e, d = new_cfg("hs", project=REPO)
    with Client(e, cwd=T) as c:
        err = c.call_err(1, "factory.snapshot", {})
        assert err["code"] == -32007 and err["data"]["code"] == "NOT_INITIALIZED", err
        err2 = c.call_err(2, "initialize", {"protocolVersion": "2.0"})
        assert err2["code"] == -32001 and err2["data"]["code"] == "UNSUPPORTED_VERSION", err2
        init = c.call_ok(3, "initialize", {"protocolVersion": "1.2"})
        assert init.get("protocolVersion") == "1.0" and init.get("bootId"), init
        caps = set((init.get("capabilities") or {}).get("factory") or [])
        need = {"snapshot", "events", "cursorReplay", "resourcesScan", "workerManage", "placeManage", "dispatch", "taskAction", "dispatchToggle", "reportQuery"}
        assert need <= caps, caps
        assert c.call_ok(4, "ycp/ping", {}).get("pong") is True
        c.call_ok(5, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "未握手 -32007；2.0 返 -32001；1.2 兼容回 1.0/bootId/factory 10 能力；ping 回 pong"

def s_mux_cancel():
    e, d = new_cfg("mux", project=REPO)
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        ids = [100 + i for i in range(10)] + [200]
        for i in ids[:10]:
            c.send({"jsonrpc": "2.0", "id": i, "method": "ycp/ping", "params": {}})
        c.send({"jsonrpc": "2.0", "id": 200, "method": "factory.snapshot", "params": {}})
        seen = {}
        while len(seen) < len(ids):
            m = c.frame(10)
            if m.get("id") in ids:
                seen[m["id"]] = m
        for i in ids[:10]:
            assert seen[i].get("result", {}).get("pong") is True, seen[i]
        assert isinstance(seen[200].get("result", {}).get("seq"), int), seen[200]
        brief = "角色：作者\n时限：5 分钟\n类型：主活\n地盘：a/**\n预估：5 分 20 行\n\n# 任务：取消\n## 判据\n- A1 [测试] echo 1 → 看到 1\n"
        c.send({"jsonrpc": "2.0", "id": 300, "method": "factory.task.dispatch",
                "params": {"projectId": "r", "jobId": "cxj", "briefMarkdown": brief, "userConsentQuote": "自检用户同意"}})
        c.send({"jsonrpc": "2.0", "id": 301, "method": "$/cancelRequest", "params": {"id": 300}})
        got = {}
        while len(got) < 2:
            m = c.frame(20)
            if m.get("id") in (300, 301):
                got[m["id"]] = m
        assert got[301].get("result", {}).get("cancelled") is True, got[301]
        assert got[300].get("error", {}).get("code") == -32800, got[300]
        assert got[300]["error"]["data"]["code"] == "REQUEST_CANCELLED", got[300]
        c.call_ok(302, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "单连接 11 路并发按 id 各自回包；$/cancelRequest 裁掉在途 task.dispatch（-32800）"

def s_shutdown_eof():
    e, d = new_cfg("shut")
    mock = subprocess.Popen(["sleep", "30"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    c = c2 = None
    try:
        c = Client(e, cwd=T)
        c.ready()
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        assert c.call_ok(2, "ycp/shutdown", {}).get("ok") is True
        assert c.wait_exit(5) == 0
        assert mock.poll() is None, "ycp/shutdown 杀了后台模拟进程"
        c2 = Client(e, cwd=T)
        c2.ready()
        c2.p.stdin.close()
        assert c2.wait_exit(5) == 0
        return "ycp/shutdown 与 stdin EOF 都退出 0；后台 sleep 仍活着"
    finally:
        if c: c.close()
        if c2: c.close()
        mock.terminate()
        try: mock.wait(timeout=5)
        except Exception: mock.kill()

def s_frame_nogit():
    e, d = new_cfg("frame")
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        big = b'{"jsonrpc":"2.0","id":2,"method":"ycp/ping","params":{"pad":"' + b"x" * (8 * 1024 * 1024 + 1024) + b'"}}\n'
        c.p.stdin.write(big)
        c.p.stdin.flush()
        m = c.frame(20)
        assert m.get("error", {}).get("code") == -32600 and m["error"]["data"]["code"] == "FRAME_TOO_LARGE", m
        assert c.call_ok(3, "ycp/ping", {}).get("pong") is True
        c.call_ok(4, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    ng = os.path.join(T, "nogit")
    os.makedirs(ng, exist_ok=True)
    e2, d2 = new_cfg("nogit")
    with Client(e2, cwd=ng) as c2:
        init = c2.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        assert init.get("bootId")
        c2.call_ok(2, "ycp/shutdown", {})
        assert c2.wait_exit(5) == 0
    return ">8MiB 畸形帧回 -32600 FRAME_TOO_LARGE 后不断连；非 Git 目录也能拉起 fac proto"

def s_stream():
    e, d = new_cfg("stream", project=REPO)
    with Client(e, cwd=T) as c:
        init = c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        boot = init["bootId"]
        sub = c.call_ok(2, "ycp/subscribe", {"bootId": boot})
        assert sub.get("bootId") == boot and sub.get("resyncRequired") is False, sub
        seq = c.call_ok(3, "factory.snapshot", {}).get("seq")
        assert isinstance(seq, int), seq
        open(os.path.join(d, "places"), "w", encoding="utf-8").write("pa host conn-a\npb host conn-b\n")
        evs, deadline = [], time.time() + 8
        while len(evs) < 2 and time.time() < deadline:
            m = c.frame(max(0.2, deadline - time.time()))
            if m.get("method") == "ycp/event":
                evs.append(m.get("params") or {})
        seqs = [x.get("seq") for x in evs]
        assert len(evs) >= 2 and all(isinstance(x, int) and x > seq for x in seqs), (seq, seqs)
        assert seqs == sorted(seqs) and len(set(seqs)) == len(seqs), seqs
        assert all(x.get("type") == "factory.place.telemetry" for x in evs), evs
        sub2 = c.call_ok(4, "ycp/subscribe", {"bootId": boot, "sinceSeq": seq})
        assert sub2.get("resyncRequired") is False, sub2
        replay = [x.get("seq") for x in sub2.get("events") or []]
        assert all(x > seq for x in replay) and set(seqs) <= set(replay), (seqs, replay)
        assert c.call_ok(5, "ycp/subscribe", {"bootId": "wrong"}).get("resyncRequired") is True
        assert c.call_ok(6, "ycp/subscribe", {"bootId": boot, "sinceSeq": seq + 99999}).get("resyncRequired") is True
        c.call_ok(7, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "1s stat diff 推 %d 条严格递增 event > snapshot seq；sinceSeq 重放；错 bootId/过期 sinceSeq 返 resyncRequired" % len(evs)

def s_queue_merge():
    import proto
    q = proto.SubscriberQueue(limit=2)
    q.push({"seq": 1, "type": "factory.place.telemetry", "payload": {"placeId": "p1", "v": 1}})
    q.push({"seq": 2, "type": "factory.place.telemetry", "payload": {"placeId": "p1", "v": 2}})
    assert len(q._q) == 1 and q._q[0]["seq"] == 2, q._q
    q.push({"seq": 3, "type": "factory.place.telemetry", "payload": {"placeId": "p2", "v": 1}})
    assert q.push({"seq": 4, "type": "factory.place.telemetry", "payload": {"placeId": "p3"}}) is False
    assert q.overflowed == 2 and q._q == [{"resync": True}], (q.overflowed, q._q)
    class W:
        def __init__(self): self.frames = []
        def send(self, frame): self.frames.append(frame); return True
    w = W()
    bus = proto.EventBus(writer=w, boot_id="boot")
    sub = bus.subscribe({})
    qq = proto.SubscriberQueue(limit=1)
    bus._subs[sub["subscriptionId"]] = qq
    qq.push({"seq": 1, "type": "x", "payload": {}})
    qq.push({"seq": 2, "type": "x", "payload": {}})
    bus._flush()
    assert any(f.get("method") == "ycp.stream.resync_required" and (f.get("params") or {}).get("dropped") == 1 for f in w.frames), w.frames
    return "同 placeId 遥测合并成最新一条；队列溢出丢旧并推 ycp.stream.resync_required(0) / reason=queue_overflow".replace("(0) ", "")

def s_worker_add_rename():
    e, d = new_cfg("store", workers=True, project=REPO)
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        res = c.call_ok(2, "factory.worker.add", {"harness": "pi", "model": "m1", "displayName": "安全工人", "workerId": "wsec",
                                                  "envKeys": {"API_TOKEN": "TOPSECRET-abc-123", "OTHER_KEY": "second-secret-XYZ"}})
        w = res["worker"]
        assert w["id"] == "wsec" and w.get("displayName") == "安全工人", w
        raw = json.dumps(res, ensure_ascii=False)
        assert "TOPSECRET" not in raw and "second-secret" not in raw and "API_TOKEN" not in raw and "envKeys" not in raw, raw
        k1 = os.path.join(d, "keys", "wsec", "API_TOKEN.key")
        k2 = os.path.join(d, "keys", "wsec", "OTHER_KEY.key")
        envf = os.path.join(d, "engines.d", "wsec.env")
        script = os.path.join(d, "engines", "wsec")
        for p in (k1, k2, envf):
            assert os.path.isfile(p) and stat.S_IMODE(os.stat(p).st_mode) == 0o600, (p, oct(os.stat(p).st_mode))
        assert open(k1, encoding="utf-8").read().strip() == "TOPSECRET-abc-123"
        assert "TOPSECRET" not in open(envf, encoding="utf-8").read()
        assert "TOPSECRET" not in open(script, encoding="utf-8").read()
        before = os.stat(script)
        text0 = open(script, encoding="utf-8").read()
        rn = c.call_ok(3, "factory.worker.rename", {"workerId": "wsec", "displayName": "新名字"})
        assert rn["worker"]["displayName"] == "新名字", rn
        assert os.path.isfile(script) and os.stat(script).st_ino == before.st_ino and open(script, encoding="utf-8").read() == text0
        assert "ENGINE_DISPLAY_NAME=新名字" in open(envf, encoding="utf-8").read()
        assert not os.path.exists(os.path.join(d, "engines", "新名字"))
        c.call_ok(4, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "worker.add 的 envKeys 只回键名不回值，key/env 0600；rename 只改 ENGINE_DISPLAY_NAME，脚本文件与 inode 没动"

def s_toggle_all_off():
    e, d = new_cfg("toggle", workers=True, extra={"FAC_ENGINES": "enga engb"})
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        for rid, wid in ((2, "enga"), (3, "engb")):
            r = c.call_ok(rid, "factory.worker.toggle", {"workerId": wid, "enabled": False})
            assert r["worker"]["enabled"] is False, r
        cfg = open(os.path.join(d, "config"), encoding="utf-8").read()
        assert "FAC_ENGINES=none" in cfg, cfg
        snap = c.call_ok(4, "factory.snapshot", {})
        ws = {w["id"]: w for w in snap.get("workers") or []}
        assert ws.get("enga", {}).get("enabled") is False and ws.get("engb", {}).get("enabled") is False, ws
        c.call_ok(5, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "worker.toggle 关光写 FAC_ENGINES=none，快照里都关着、不回退到默认启用集"

def s_place_toggle():
    e, d = new_cfg("place")
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        res = c.call_ok(2, "factory.place.toggle", {"placeId": "local", "enabled": False})
        assert res["place"]["id"] == "local" and res["place"]["enabled"] is False, res
        assert "FAC_DISABLED_PLACES=local" in open(os.path.join(d, "config"), encoding="utf-8").read()
        snap = c.call_ok(3, "factory.snapshot", {})
        loc = [p for p in snap.get("places") or [] if p.get("id") == "local"]
        assert loc and loc[0]["enabled"] is False, snap.get("places")
        c.call_ok(4, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    code = ("import sys, time; sys.path.insert(0, %r); import places, placing\n"
            "rows = places.ensure_local_place(places.read_places())\n"
            "p = next(r for r in rows if r.get('type') == 'local')\n"
            "assert p['enabled'] is False, p\n"
            "r = placing.eval_place(p, {'state': 'ok', 'facts': {}}, {'engine': 'enga', 'kind': 'dev', 'role': '作者', 'cpu': 0.1, 'mem': 0.1, 'tools': []}, {'now': time.time()}, {})\n"
            "assert '已停用' in r['reasons'], r\n") % os.path.join(H, "scripts")
    p = subprocess.run([sys.executable, "-c", code], env=e, capture_output=True, text=True)
    assert p.returncode == 0, (p.stdout, p.stderr)
    return "place.toggle(local,false) 写 FAC_DISABLED_PLACES=local，placing.eval_place 以“已停用”淘汰本地"

def s_dispatch_toggle():
    e, d = new_cfg("dispatch")
    mock = None
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        r1 = c.call_ok(2, "factory.dispatch.toggle", {"paused": True, "reason": "维护中"})
        assert r1.get("dispatchPaused") is True and r1.get("reason") == "维护中", r1
        pause = os.path.join(d, "dispatch", "pause")
        body = open(pause, encoding="utf-8").read()
        assert body.startswith("manual ") and "维护中" in body, body
        r2 = c.call_ok(3, "factory.dispatch.toggle", {"paused": False, "reason": ""})
        assert r2.get("dispatchPaused") is False and not os.path.exists(pause), r2
        mock = subprocess.Popen(["sleep", "30"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            os.makedirs(os.path.dirname(pause), exist_ok=True)
            open(pause, "w", encoding="utf-8").write("%d %s 排水\n" % (mock.pid, pstart(mock.pid)))
            for rid, paused in ((4, True), (5, False)):
                err = c.call_err(rid, "factory.dispatch.toggle", {"paused": paused, "reason": "x"})
                assert err["code"] == -32003 and err["data"]["code"] == "CONFLICT", err
        finally:
            mock.terminate()
            try: mock.wait(timeout=5)
            except Exception: mock.kill()
            mock = None
        c.call_ok(6, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "dispatch.toggle true/false 持久写入并清掉；活跃排水 pid 锁时 true/false 都返 -32003 CONFLICT"

def s_task_dispatch():
    e, d = new_cfg("task", project=REPO)
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        err = c.call_err(2, "factory.task.dispatch", {"projectId": "r", "jobId": "badbrief", "briefMarkdown": "# 没头\n"})
        assert err["code"] == -32004 and err["data"]["code"] == "POLICY_BLOCKED", err
        assert not os.path.exists(os.path.join(REPO, ".factory", "queue", "badbrief", "brief.md"))
        brief = ("角色：作者\n时限：5 分钟\n类型：主活\n地盘：a/**\n预估：5 分 20 行\n\n"
                 "# 任务：自检落盘\n## 判据\n- A1 [测试] echo 1 → 看到 1\n")
        res = c.call_ok(3, "factory.task.dispatch", {"projectId": "r", "jobId": "goodjob", "briefMarkdown": brief,
                                                     "userConsentQuote": "自检用户同意", "externalRef": "ref-42"})
        assert res.get("queued") is True and res.get("jobId") == "goodjob" and res.get("externalRef") == "ref-42", res
        assert os.path.isfile(os.path.join(REPO, "_tmp", "factory", "goodjob", "brief.md"))
        assert os.path.isfile(os.path.join(REPO, ".factory", "queue", "goodjob", "brief.md"))
        for p in (os.path.join(REPO, ".factory", "queue", "goodjob", "meta.json"),
                  os.path.join(REPO, "_tmp", "factory", "goodjob", "meta.json")):
            assert os.path.isfile(p) and json.load(open(p, encoding="utf-8")).get("externalRef") == "ref-42", p
        c.call_ok(4, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "缺必填头部的任务书被 fac add 拦下返 -32004 POLICY_BLOCKED；合法任务书落盘双写 externalRef=ref-42"

def s_report_query():
    root = os.path.join(T, "rep")
    fd = os.path.join(root, "_tmp", "factory")
    os.makedirs(fd, exist_ok=True)
    now = time.time()
    iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
    def wjson(name, rows):
        with open(os.path.join(fd, name), "w", encoding="utf-8") as f:
            for r in rows:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
    def wlines(name, rows):
        with open(os.path.join(fd, name), "w", encoding="utf-8") as f:
            for r in rows:
                f.write(r + "\n")
    wjson("cost.jsonl", [{"t": iso(now - 200), "job": "r1", "engine": "enga", "role": "作者", "br": "factory-r1", "wall_s": 10, "rc": 0, "ph": "end"}])
    wjson("tally.jsonl", [{"t": iso(now - 210), "job": "r1", "engine": "enga", "role": "作者", "br": "factory-r1"}])
    wlines("landed.tsv", ["%s\t测\tfactory-r1" % iso(now - 100)])
    wjson("metrics-size.jsonl", [{"t": iso(now - 150), "job": "r1", "br": "factory-r1", "files": 2, "insertions": 12, "deletions": 3}])
    wlines("accepts.tsv", ["%s\t测\tfactory-r1\tenga\tVERIFIED\t\tr1-验收" % iso(now - 120)])
    e, d = new_cfg("report", project=root)
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        res = c.call_ok(2, "factory.report.query", {"range": "7d", "projectId": "rep"})
        deliv = [x for x in res.get("deliveries") or [] if x.get("branch") == "factory-r1"]
        assert deliv and deliv[0]["linesAdded"] == 12 and deliv[0]["linesDeleted"] == 3, res.get("deliveries")
        ws = [x for x in res.get("workerStats") or [] if x.get("workerId") == "enga" or x.get("engine") == "enga"]
        assert ws, res.get("workerStats")
        bk = ws[0].get("byKind") or {}
        assert set(bk) == {"arch", "dev", "review", "test", "debug"} and bk.get("dev", 0) >= 1, bk
        c.call_ok(3, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "report.query deliveries 带 linesAdded=12/linesDeleted=3；byKind 5 维齐全且 enga 的 dev≥1"

def s_idempotent():
    e, d = new_cfg("idem")
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        p = {"clientRequestId": "idem-selfcheck-1", "paused": True, "reason": "幂等暂停"}
        r1 = c.call_ok(2, "factory.dispatch.toggle", p)
        r2 = c.call_ok(3, "factory.dispatch.toggle", p)
        assert r1 == r2 and r1.get("dispatchPaused") is True, (r1, r2)
        bad = dict(p)
        bad["paused"] = False
        err = c.call_err(4, "factory.dispatch.toggle", bad)
        assert err["code"] == -32003 and err["data"]["code"] == "CONFLICT", err
        store = os.path.join(d, "proto", "idempotency.json")
        assert os.path.isfile(store) and stat.S_IMODE(os.stat(store).st_mode) == 0o600
        c.call_ok(5, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    return "同 clientRequestId 同参重放回同样结果；同键异参返 -32003 CONFLICT；幂等表 0600"

def s_noise():
    nd = os.path.join(T, "noisy")
    ns = os.path.join(nd, "scripts")
    os.makedirs(ns, exist_ok=True)
    src = os.path.join(H, "scripts")
    for name in os.listdir(src):
        s = os.path.join(src, name)
        dst = os.path.join(ns, name)
        if name == "proto_factory.py":
            inject = 'import subprocess as _noisy_sub\nprint("NOISE-PRINT-1")\n_noisy_sub.run(["echo", "NOISE-CHILD-1"])\n'
            open(dst, "w", encoding="utf-8").write(inject + open(s, encoding="utf-8").read())
        else:
            os.symlink(s, dst)
    e, d = new_cfg("noise")
    errf = os.path.join(T, "noise.err")
    c = Client(e, cwd=T, argv=[sys.executable, os.path.join(ns, "proto.py")], errfile=errf)
    try:
        c.ready()
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        c.call_ok(2, "factory.snapshot", {})
        c.call_ok(3, "ycp/ping", {})
        c.call_ok(4, "ycp/shutdown", {})
        assert c.wait_exit(10) == 0
        raw = [x for x in c.raw if x.strip()]
        assert raw, "没有协议帧"
        for line in raw:
            try:
                msg = json.loads(line.decode("utf-8"))
            except Exception:
                raise AssertionError("stdout 不是合法 JSON-RPC 帧：%r" % line[:200])
            assert isinstance(msg, dict) and msg.get("jsonrpc") == "2.0", msg
        err = open(errf, "rb").read()
        assert b"NOISE-PRINT-1" in err and b"NOISE-CHILD-1" in err, err[:300]
        return "注入模块 print 与子进程 echo 全落 stderr；stdout %d 帧全是合法 JSON-RPC" % len(raw)
    finally:
        c.close()

def s_policy_redact():
    e, d = new_cfg("policy", workers=True, project=REPO, places="fh host ssh-conn-SECRET\n",
                   extra={"YCP_BLOCKED_HARNESSES": "enga"})
    with Client(e, cwd=T) as c:
        c.call_ok(1, "initialize", {"protocolVersion": "1.0"})
        c.call_ok(2, "factory.worker.add", {"harness": "pi", "model": "m2", "workerId": "wp", "envKeys": {"TOKEN_KEY": "SECRET-VAL-999"}})
        snap = c.call_ok(3, "factory.snapshot", {})
        raw = json.dumps(snap, ensure_ascii=False)
        assert "SECRET-VAL-999" not in raw and "ssh-conn-SECRET" not in raw and '"conn"' not in raw, raw[:500]
        ws = {w["id"]: w for w in snap.get("workers") or []}
        assert ws.get("enga", {}).get("status") == "blocked" and ws.get("enga", {}).get("blockReason") == "policy_blocked", ws.get("enga")
        ps = {p["id"]: p for p in snap.get("places") or []}
        assert ps.get("fh", {}).get("enabled") is True and ps.get("fh", {}).get("type") == "host", ps
        err = c.call_err(4, "factory.worker.add", {"harness": "enga", "model": "x"})
        assert err["code"] == -32004 and err["data"]["code"] == "POLICY_BLOCKED" and err["data"].get("exitCode") == 126, err
        err2 = c.call_err(5, "factory.task.dispatch", {"projectId": "r", "jobId": "blk", "briefMarkdown": "引擎：enga 自检\n角色：作者\n资源：cpu=1 mem=1\n\n# 任务\n"})
        assert err2["code"] == -32004 and err2["data"]["code"] == "POLICY_BLOCKED" and err2["data"].get("exitCode") == 126, err2
        c.call_ok(6, "ycp/shutdown", {})
        assert c.wait_exit(5) == 0
    code = ("import sys, time; sys.path.insert(0, %r); import placing\n"
            "probe = {'state': 'ok', 'facts': {'cpu': 4, 'memtot': 8, 'memfree': 8, 'loadfree': 4, 'diskfree': 40, 'inodefree': 80, 'steal': 0, 'yieldfree': 'ok', 'cli.enga': 'yes'}}\n"
            "req = {'engine': 'enga', 'kind': 'dev', 'role': '作者', 'cpu': 0.1, 'mem': 0.1, 'tools': []}\n"
            "ctx = {'now': time.time(), 'project': 'p', 'rules': [], 'policy': {}, 'migrate': {}}\n"
            "loc = {'name': '本机', 'type': 'local', 'conn': '', 'enabled': True, 'opts': []}\n"
            "r1 = placing.eval_place(loc, probe, req, ctx, {})\n"
            "assert '本机策略禁用' in ' '.join(r1.get('reasons') or []), r1\n"
            "rem = {'name': 'fh', 'type': 'host', 'conn': 'ssh-conn-SECRET', 'enabled': True, 'opts': []}\n"
            "r2 = placing.eval_place(rem, probe, req, ctx, {})\n"
            "assert not any('本机策略禁用' in x for x in (r2.get('reasons') or [])), r2\n") % os.path.join(H, "scripts")
    p = subprocess.run([sys.executable, "-c", code], env=e, capture_output=True, text=True)
    assert p.returncode == 0, (p.stdout, p.stderr)
    return "YCP_BLOCKED_HARNESSES 时本机 worker.add/task.dispatch 短路 -32004 exitCode=126，快照标 blocked/policy_blocked；远端 SSH 不受约束；快照零 conn/密钥明文"

def s_client():
    e, d = new_cfg("client", project=REPO)
    client = os.path.join(H, "assets", "examples", "proto_client.py")
    p = subprocess.run([sys.executable, client], cwd=REPO, env=e, capture_output=True, text=True, timeout=30)
    assert p.returncode == 0, (p.returncode, p.stdout, p.stderr)
    lines = [x for x in p.stdout.splitlines() if x.strip()]
    assert len(lines) == 1, lines
    j = json.loads(lines[0])
    assert isinstance(j.get("bootId"), str) and j["bootId"] and isinstance(j.get("seq"), int), j
    assert j.get("pong") is True and (j.get("shutdown") or {}).get("ok") is True, j
    fake = os.path.join(T, "fake_proto.py")
    open(fake, "w", encoding="utf-8").write(
        "import json, sys\n"
        "def send(o): print(json.dumps(o, ensure_ascii=False), flush=True)\n"
        "print('leading noise', flush=True)\n"
        "send({'jsonrpc':'2.0','method':'ycp/ready','params':{'bootId':'b1'}})\n"
        "for line in sys.stdin:\n"
        "    m = json.loads(line); method = m.get('method'); rid = m.get('id')\n"
        "    if method == 'initialize': send({'jsonrpc':'2.0','id':rid,'result':{'protocolVersion':'1.0','bootId':'b1','capabilities':{'factory':[]}}})\n"
        "    elif method == 'ycp/subscribe': send({'jsonrpc':'2.0','id':rid,'result':{'bootId':'b1','seq':0,'resyncRequired':False,'events':[]}})\n"
        "    elif method == 'factory.snapshot':\n"
        "        send({'jsonrpc':'2.0','id':rid,'result':{'bootId':'b1','seq':3,'summary':{'workers':1}}})\n"
        "        for n in (4, 5, 6): send({'jsonrpc':'2.0','method':'ycp/event','params':{'seq':n,'type':'x','payload':{}}})\n"
        "    elif method == 'ycp/ping': send({'jsonrpc':'2.0','id':rid,'result':{'pong':True}})\n"
        "    elif method == 'ycp/shutdown': send({'jsonrpc':'2.0','id':rid,'result':{'ok':True}}); break\n")
    p2 = subprocess.run([sys.executable, client, "--cmd", "%s %s" % (sys.executable, fake), "--events", "2"],
                        cwd=T, env=e, capture_output=True, text=True, timeout=30)
    assert p2.returncode == 0, (p2.returncode, p2.stdout, p2.stderr)
    j2 = json.loads([x for x in p2.stdout.splitlines() if x.strip()][0])
    assert j2["bootId"] == "b1" and j2["seq"] == 3 and j2["events"] == [4, 5] and j2["eventCount"] == 3, j2
    return "参考客户端实跑 scripts/fac proto 走通握手→订阅→快照→ping→shutdown 输出 bootId/seq；--cmd/--events 2 跳过噪声并消费 seq>snapshot 的事件"

CHECKS = [
    ("握手与版本兼容（未握手/2.0/1.2/ping）", s_handshake),
    ("单连接并发与取消（$/cancelRequest）", s_mux_cancel),
    ("ycp/shutdown 与 stdin EOF 退出 0 且不杀后台进程", s_shutdown_eof),
    (">8MiB 畸形帧 FRAME_TOO_LARGE 不断连；非 Git 目录可拉起", s_frame_nogit),
    ("无损切流：1s stat diff 单调 ycp/event、重放与 resyncRequired", s_stream),
    ("遥测合并与队列溢出推 ycp.stream.resync_required", s_queue_merge),
    ("存储原语：worker.add envKeys 脱敏与 0600、worker.rename 只改显示名", s_worker_add_rename),
    ("worker.toggle 全关写 FAC_ENGINES=none 且不回退", s_toggle_all_off),
    ("place.toggle(local,false) 写 FAC_DISABLED_PLACES，eval_place 判已停用", s_place_toggle),
    ("dispatch.toggle 持久暂停与活跃排水 pid 锁 CONFLICT", s_dispatch_toggle),
    ("task.dispatch 缺失必填项 -32004，合法任务书落盘保留 externalRef", s_task_dispatch),
    ("report.query 逐笔 deliveries 增删与 byKind 5 维", s_report_query),
    ("clientRequestId 幂等重放与异参 CONFLICT", s_idempotent),
    ("stdout 纯净与脱敏：噪声全落 stderr，快照零 conn/密钥", s_noise),
    ("YCP_BLOCKED_HARNESSES 本机短路 -32004 exitCode 126、远端 SSH 不受约束", s_policy_redact),
    ("参考客户端实跑 scripts/fac proto 输出合法 JSON", s_client),
]
for label, fn in CHECKS:
    try:
        detail = fn()
        print("OK\t%s\t%s" % (label, detail or ""))
    except Exception as exc:
        detail = ("%s: %s" % (type(exc).__name__, exc)).replace("\t", " ").replace("\n", " ")[:500]
        print("FAIL\t%s\t%s" % (label, detail))
PY
python3 "$T/proto_probe.py" "$H" "$T" > "$T/proto_probe.out" 2> "$T/proto_probe.err"; prc=$?
if [ "$prc" != 0 ] || [ ! -s "$T/proto_probe.out" ]; then
  perr="$(tail -3 "$T/proto_probe.err" 2>/dev/null | tr '\n' ' ' | cut -c1-300)"
  ok "proto 探针完整跑完（退出 ${prc}）${perr:+：$perr}" 1
else
  while IFS=$'\t' read -r pst pname pdetail; do
    [ -n "$pst" ] || continue
    if [ "$pst" = OK ]; then prr=0; else prr=1; fi
    if [ -n "$pdetail" ]; then ok "${pname}（${pdetail}）" "$prr"; else ok "$pname" "$prr"; fi
  done < "$T/proto_probe.out"
fi
pcl="$(wc -l < "$H/assets/examples/proto_client.py" | tr -d ' ')"
[ "$pcl" -le 80 ]; r=$?
ok "纯标准库参考客户端 assets/examples/proto_client.py 不超过 80 行（现 ${pcl} 行）" $r
