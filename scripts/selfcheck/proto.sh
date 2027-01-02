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
    for k in ("FAC_DISABLED_PLACES", "YCP_BLOCKED_HARNESSES", "FAC_BLOCKED_CLIS", "YCP_PROTO_TOKEN", "YCP_ALLOW_ORIGINS"):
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

# ---- Issue #150 Phase 2 多连接传输：--unix NDJSON、--http JSON-RPC + SSE，5 组离线探针 ----
# 全程离线：HTTP 只绑 127.0.0.1:0，UDS 放 $T 下的短路径（不足 100 字节，macOS 的 sun_path 只有 104）；不等真 15 秒心跳，
# SSE 那组在进程内把 proto_transport.SSE_IDLE_S 调到 50 毫秒。真进程用 SIGTERM / ycp/shutdown 停，进程内实例 stop() 停。
import http.client, signal, socket, threading
import proto, proto_transport

J = [("Content-Type", "application/json")]
def rbody(method, rid=1, params=None):
    m = {"jsonrpc": "2.0", "id": rid, "method": method}
    if params is not None: m["params"] = params
    return (json.dumps(m) + "\n").encode("utf-8")
def rmsg(data): return json.loads(data.decode("utf-8")) if data else {}

def p2_start(argv, env=None, pass_fds=()):
    """真起一个 bash fac proto <argv>（stdio 以外的参数由调用方给全）：stdout 只留协议帧，stderr 另接。"""
    e, d = new_cfg("p2" + argv[0], extra=env)
    return subprocess.Popen(["bash", FAC, "proto"] + argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            cwd=T, env=e, pass_fds=pass_fds)

def p2_listening(p, limit=15):
    """等 ycp/listening 那一行（bind 和令牌都就绪才发）；进程先退了就把它的话带出来。"""
    end, buf = time.time() + limit, b""
    while b"\n" not in buf:
        if p.poll() is not None: raise AssertionError("proto 提前退出 rc=%s：%s" % (p.returncode, p.stderr.read().decode("utf-8", "replace")[-300:]))
        left = end - time.time()
        if left <= 0: raise RuntimeError("等 ycp/listening 超时")
        r, _, _ = select.select([p.stdout], [], [], left)
        if r: buf += os.read(p.stdout.fileno(), 65536)
    frame = json.loads(buf.split(b"\n", 1)[0].decode("utf-8"))
    assert frame.get("method") == "ycp/listening", frame
    return frame["params"]

def p2_stop(p, sig=False):
    """收工：sig=True 给记下的进程号发 SIGTERM（UDS 只认信号）；没退就 kill；管道一律关掉。回退出码。"""
    if p.poll() is None:
        if sig: p.terminate()
        try: p.wait(10)
        except Exception: p.kill(); p.wait(5)
    for f in (p.stdout, p.stderr):
        try: f.close()
        except OSError: pass
    return p.returncode

def http_raw(port, method, path, headers=(), body=None, token=None, host=None):
    """一条 HTTP 请求：请求头全自己写（Host、Content-Length 都不替对方补），回 (状态码, 小写头的字典, 正文)。"""
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    try:
        c.putrequest(method, path, skip_host=True, skip_accept_encoding=True)
        c.putheader("Host", host or "127.0.0.1:%d" % port)
        if token is not None: c.putheader("Authorization", "Bearer " + token)
        for k, v in headers: c.putheader(k, v)
        c.endheaders(body)
        r = c.getresponse()
        return r.status, {k.lower(): v for k, v in r.getheaders()}, r.read()
    finally: c.close()

def post(port, method, rid=1, params=None, token=None, path="/rpc", headers=J, host=None):
    body = rbody(method, rid, params)
    return http_raw(port, "POST", path, list(headers) + [("Content-Length", str(len(body)))], body, token=token, host=host)

class Uds:
    """一条 UDS 连接：行分帧的 NDJSON。"""
    def __init__(self, path):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); self.s.settimeout(10); self.s.connect(path); self.f = self.s.makefile("rb")
    def frame(self, limit=10):
        self.s.settimeout(limit)
        raw = self.f.readline()
        if not raw: raise RuntimeError("UDS 协议流 EOF")
        return json.loads(raw.decode("utf-8"))
    def ready(self):
        while True:
            m = self.frame()
            if m.get("method") == "ycp/ready": return m
            assert "method" in m, "握手前先来的不是 ycp/ready：%r" % m
    def call(self, rid, method, params=None, limit=10):
        self.s.sendall(rbody(method, rid, params))
        while True:
            m = self.frame(limit)
            if m.get("method") == "ycp/event": continue
            if m.get("id") == rid: return m
    def eof(self, limit=5):
        """等对面关连接：读到 EOF 才回 True。"""
        self.s.settimeout(limit)
        return self.f.read(1) == b""
    def close(self):
        for f in (self.f, self.s):
            try: f.close()
            except OSError: pass

class InProc:
    """进程内起一个 serve_http（真 Server、真 ThreadingHTTPServer，只绑 127.0.0.1:0）：记下端口和总线，close() 停机。"""
    def __init__(self, token, name, capacity=None):
        d = os.path.join(T, name); os.makedirs(d, exist_ok=True); os.chmod(d, 0o700)
        tf = os.path.join(d, "http.token"); open(tf, "w", encoding="utf-8").write(token + "\n"); os.chmod(tf, 0o600)
        self.server = proto.Server(bus=proto.EventBus(boot_id="b-" + name, capacity=capacity or proto.RING_MAX), store=proto.IdempotencyStore(os.path.join(d, "idem.json")))
        r, self.w = os.pipe(); self.stop = threading.Event()
        self.t = threading.Thread(target=proto_transport.serve_http, daemon=True,
                                  args=(self.server, proto_transport.parse_cli(["--http", "127.0.0.1:0", "--token-file", tf], d),
                                        {"fd": self.w, "stop": self.stop, "rpc": proto.execute_rpc_message, "session": proto.Session}))
        self.t.start()
        assert select.select([r], [], [], 10)[0], "没等到 ycp/listening"
        self.port = json.loads(os.read(r, 4096).decode("utf-8").splitlines()[0])["params"]["port"]; os.close(r)
    def close(self):
        self.stop.set(); self.t.join(10); os.close(self.w)
        assert not self.t.is_alive(), "serve_http 没停下来"

class Sse:
    """一条 SSE 连接：自己收字节、按行切（套接字文件对象超时一次就不能再读，这里用 select + recv）。"""
    def __init__(self, port, token, path="/events", headers=()):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=10)
        self.s.sendall(("GET %s HTTP/1.1\r\nHost: 127.0.0.1:%d\r\nAuthorization: Bearer %s\r\n" % (path, port, token)
                        + "".join("%s: %s\r\n" % kv for kv in headers) + "\r\n").encode("utf-8"))
        self.buf, self.ids, self.comments = b"", [], []
        head = self._until(b"\r\n\r\n")
        assert head.startswith(b"HTTP/1.1 200") and b"text/event-stream" in head, head[:300]
    def _until(self, sep, limit=10):
        end = time.time() + limit
        while sep not in self.buf:
            left = end - time.time()
            if left <= 0: raise RuntimeError("等 SSE 数据超时")
            if select.select([self.s], [], [], left)[0]:
                chunk = self.s.recv(65536)
                if not chunk: raise RuntimeError("SSE 流 EOF")
                self.buf += chunk
        out, self.buf = self.buf.split(sep, 1)
        return out
    def line(self, limit=10): return self._until(b"\n", limit).rstrip(b"\r")
    def next(self, limit=10):
        """下一条事件 (event, data)，整条事件共用了 limit 秒（心跳一行接一行，不能每行重新计时）；注释行（心跳）记在 comments 里跳过。"""
        ev, data, end = None, [], time.time() + limit
        while True:
            line = self.line(max(0.05, end - time.time()))
            if line.startswith(b":"): self.comments.append(line.decode("utf-8", "replace")); continue
            if not line:
                if data: return ev, json.loads(b"\n".join(data).decode("utf-8"))
                continue
            k, _, v = line.partition(b":"); v = v.strip()
            if k == b"event": ev = v.decode("utf-8")
            elif k == b"data": data.append(v)
            elif k == b"id": self.ids.append(v.decode("utf-8"))
    def ping(self, limit=5):
        """等一条 : ping 心跳（总共 limit 秒）；等不到回 False。"""
        end = time.time() + limit
        while not any(x.startswith(": ping") for x in self.comments):
            try: line = self.line(max(0.1, end - time.time()))
            except RuntimeError: break
            if line.startswith(b":"): self.comments.append(line.decode("utf-8", "replace"))
        return any(x.startswith(": ping") for x in self.comments)
    def close(self):
        try: self.s.close()
        except OSError: pass

def p2_cli():
    e, d = new_cfg("p2cli")
    def run(args):
        p = subprocess.run(["bash", FAC, "proto"] + args, cwd=T, env=e, capture_output=True, text=True, timeout=30)
        return p.returncode, p.stdout, p.stderr
    rc, out, err = run(["--help"])
    assert rc == 0 and "--unix" in out and "--http" in out and "--allow-origin" in out and "--token-fd" in out, (rc, out, err)
    bad = [(["--token", "t" * 32], "不能写在命令行"), (["--unix", "u.sock", "--http", "127.0.0.1:0"], "只能选一个"),
           (["--http", "0.0.0.0:9999"], "只绑环回"), (["--http", "localhost:9999"], "只绑环回"),
           (["--http", "127.0.0.1:0", "--allow-origin", "*"], "合法的 Origin"), (["--http", "127.0.0.1:0", "--allow-origin", "null"], "合法的 Origin"),
           (["--allow-origin", "https://a.example"], "--allow-origin 要和 --http 一起用"), (["--allow-origin"], "--allow-origin 后面要跟一个值"),
           (["--token-file", "tf"], "--token-file 要和 --http 一起用"), (["--token-fd", "3"], "--token-fd 要和 --http 一起用"),
           (["--http", "127.0.0.1:0", "--token-fd", "abc"], "非负整数")]
    for args, need in bad:
        rc, out, err = run(args)
        assert rc == 2 and need in err and "allow-origins" not in err and not out.strip(), (args, rc, out, err)
    return "--help 退 0；%d 种不合规参数全退 2、不吐协议帧（--token/--unix 与 --http 互斥/非环回/非数字 fd，报错写 --allow-origin 单数）" % len(bad)

def p2_unix_ok():
    ud = os.path.join(T, "u"); os.makedirs(ud, mode=0o700); os.chmod(ud, 0o700)
    sock = os.path.join(ud, "a.sock")
    assert len(os.fsencode(sock)) < 100, len(os.fsencode(sock))
    a = b = None
    p = p2_start(["--unix", sock])
    try:
        par = p2_listening(p)
        assert par.get("transport") == "unix" and par.get("path") == sock and par.get("bootId"), par
        st = os.lstat(sock)
        assert stat.S_ISSOCK(st.st_mode) and stat.S_IMODE(st.st_mode) == 0o600, oct(st.st_mode)
        a, b = Uds(sock), Uds(sock)
        assert a.ready()["params"]["bootId"] == b.ready()["params"]["bootId"] == par["bootId"]
        assert a.call(1, "ycp/ping")["error"]["data"]["code"] == "NOT_INITIALIZED"
        assert a.call(2, "initialize", {"protocolVersion": "1.0"})["result"]["protocolVersion"] == "1.0"
        assert a.call(3, "ycp/ping")["result"]["pong"] is True
        assert b.call(1, "ycp/ping")["error"]["data"]["code"] == "NOT_INITIALIZED", "A 握了手，B 跟着算握过"
        assert b.call(2, "initialize", {"protocolVersion": "1.0"})["result"]["bootId"] == par["bootId"]
        a.s.shutdown(socket.SHUT_WR); assert a.eof(), "服务端没关 A 这条连接"
        a.close(); a = None
        assert b.call(3, "ycp/ping")["result"]["pong"] is True, "断开 A 之后 B 不能用了"
        assert p.poll() is None, "断开一条连接把整个服务带停了"
        b.close(); b = None
        assert p2_stop(p, sig=True) == 0
    finally:
        for x in (a, b):
            if x: x.close()
        p2_stop(p, sig=True)
    assert not os.path.lexists(sock), "停机后 socket 没清"
    return "ycp/listening 打头；socket 0600；双向 JSON-RPC；两条连接各握各的手，断开 A（对面读到 EOF）B 照常 ping，SIGTERM 退 0"

def p2_unix_guard():
    e, d = new_cfg("p2ug")
    base = os.path.join(T, "g"); os.makedirs(base, mode=0o700); os.chmod(base, 0o700)
    def dead(path):
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(path); s.close(); return os.lstat(path)
    def refuse(sock_path, need):
        p = subprocess.run(["bash", FAC, "proto", "--unix", sock_path], cwd=T, env=e, capture_output=True, text=True, timeout=30)
        assert p.returncode == 2 and need in p.stderr and not p.stdout.strip(), (sock_path, p.returncode, p.stdout, p.stderr)
    wide = os.path.join(base, "wide"); os.mkdir(wide); os.chmod(wide, 0o777)
    refuse(os.path.join(wide, "s.sock"), "开了权限"); assert not os.path.lexists(os.path.join(wide, "s.sock")), "拒绑却在宽目录里建了 socket"
    real = os.path.join(base, "real"); os.mkdir(real, mode=0o700); os.chmod(real, 0o700)
    os.symlink(real, os.path.join(base, "lnk")); refuse(os.path.join(base, "lnk", "s.sock"), "软链接")
    tgt = os.path.join(base, "tgt.sock"); dead(tgt); os.symlink(tgt, os.path.join(base, "sym.sock"))
    refuse(os.path.join(base, "sym.sock"), "软链接"); assert os.path.lexists(tgt), "拒绑却动了软链接指的那个文件"
    refuse(os.path.join(base, "x" * 60, "y" * 60, "s.sock"), "太长")
    plain = os.path.join(base, "plain.sock"); open(plain, "w", encoding="utf-8").write("keep")
    refuse(plain, "不是 socket 的文件"); assert open(plain, encoding="utf-8").read() == "keep", "普通文件被覆盖了"
    live = os.path.join(base, "live.sock")
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); srv.bind(live); srv.listen(4)
    try: refuse(live, "已经有人在听")
    finally: srv.close()
    assert os.path.lexists(live), "别人的活 socket 被清了"
    gone = os.path.join(base, "dead.sock"); dead(gone)
    # 死残留只认行为，不比 inode：给 socket 建硬链接在 macOS APFS 上是 EPERM，靠硬链接钉 inode 的写法跨不了平台
    a = None; p = None
    try:
        probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try: probe.connect(gone); raise AssertionError("死残留 socket 还连得上，不算死的")
        except ConnectionRefusedError: pass
        finally: probe.close()
        p = p2_start(["--unix", gone])
        assert p2_listening(p)["path"] == gone
        a = Uds(gone)
        assert a.call(1, "initialize", {"protocolVersion": "1.0"})["result"]["protocolVersion"] == "1.0"
        assert a.call(2, "ycp/ping")["result"]["pong"] is True, "重绑上去的新 socket 握手后不应答"
        a.close(); a = None
        assert p2_stop(p, sig=True) == 0
    finally:
        if a: a.close()
        if p: p2_stop(p, sig=True)
    assert not os.path.lexists(gone), "停机没清自己的 socket"
    ext, ext2 = os.path.join(base, "ext.sock"), os.path.join(base, "ext2.sock")
    try:
        open(ext, "w", encoding="utf-8").write("外部文件")
        assert proto_transport.cleanup_unix_socket(ext, root=T) is False and open(ext, encoding="utf-8").read() == "外部文件", "普通文件被当 socket 删了"
        os.unlink(ext)
        was = dead(ext); wasid = (was.st_dev, was.st_ino)
        # ext 还在盘上占位时在同目录另建 ext2：两个文件同时在，inode 号必然不同（Linux、macOS APFS 都一样）；再原子改名把它顶到 ext 上
        cur = dead(ext2); os.replace(ext2, ext)
        assert (cur.st_dev, cur.st_ino) != wasid, "两个文件同时在盘上还撞 inode 号"
        assert proto_transport.cleanup_unix_socket(ext, expected_id=wasid, root=T) is False and os.path.lexists(ext), "路径上的 inode 换过了还去删"
        assert proto_transport.cleanup_unix_socket(ext, expected_id=(cur.st_dev, cur.st_ino), root=T) is True and not os.path.lexists(ext), "身份对得上却没删"
    finally:
        for x in (ext, ext2):
            if os.path.lexists(x): os.unlink(x)
    return "宽父目录/软链接(路径与父目录)/≥100 字节/普通文件/活 socket 全退 2 且不动原文件；死残留（connect 被拒）可重绑并正常握手应答；cleanup_unix_socket 只删身份对得上的自己人"

def p2_http():
    base = os.path.join(T, "h"); os.makedirs(base, mode=0o700); os.chmod(base, 0o700)
    ETOK, FTOK, DTOK, TOK = "E" * 40, "F" * 40, "D" * 40, "T" * 40
    def tfile(sub, token):
        d2 = os.path.join(base, sub); os.makedirs(d2, exist_ok=True); os.chmod(d2, 0o700)
        path = os.path.join(d2, "http.token"); open(path, "w", encoding="utf-8").write(token + "\n"); os.chmod(path, 0o600)
        return path
    def ping(port, token): return post(port, "ycp/ping", token=token)[0]
    p = p2_start(["--http", "127.0.0.1:0", "--token-file", tfile("f1", FTOK)], env={"YCP_PROTO_TOKEN": ETOK})
    try:
        port = p2_listening(p)["port"]
        assert ping(port, ETOK) == 200 and ping(port, FTOK) == 401, "环境变量没压过令牌文件"
    finally: p2_stop(p, sig=True)   # HTTP 也认 SIGTERM；不发停机干等 10 秒才 kill，白占时间
    r, w = os.pipe(); os.write(w, (DTOK + "\n").encode("ascii")); os.close(w)
    p = p2_start(["--http", "127.0.0.1:0", "--token-fd", str(r)], env={"YCP_PROTO_TOKEN": ETOK}, pass_fds=(r,)); os.close(r)
    try:
        port = p2_listening(p)["port"]
        assert ping(port, DTOK) == 200 and ping(port, ETOK) == 401, "--token-fd 没压过环境变量"
    finally: p2_stop(p, sig=True)
    loose = tfile("f3", "S" * 40); os.chmod(loose, 0o644)
    sym = tfile("f4", "S" * 40); os.unlink(sym); os.symlink(tfile("f4real", "S" * 40), sym)   # f4 是 0700 真目录，里面的 http.token 是软链接
    wtok = tfile("f5", "S" * 40); os.chmod(os.path.join(base, "f5"), 0o777)
    for path, need in ((loose, "0600"), (sym, "软链接"), (wtok, "开了写权限")):
        p = p2_start(["--http", "127.0.0.1:0", "--token-file", path])
        try:
            rc = p.wait(15)
            assert rc == 2 and need in p.stderr.read().decode("utf-8", "replace"), (path, rc)
        finally: p2_stop(p)
    # 相对路径、首级父目录就不在：以前逐级取 dirname 取到 "" 就原地打转挂死。放带超时的子进程里调，撤了修复是超时红，不是挂死整份自检
    code = ("import os,sys;sys.path.insert(0,%r);import proto_transport as p;"
            "t=p.resolve_http_token({'token_file':'newdir/sub/http.token'},environ={});"
            "m=lambda x:oct(os.lstat(x).st_mode & 0o777);print(t,m('newdir'),m('newdir/sub'),m('newdir/sub/http.token'))"
            ) % os.path.dirname(os.path.abspath(proto_transport.__file__))
    try:
        kid = subprocess.run([sys.executable, "-c", code], cwd=base, capture_output=True, text=True, timeout=15)
    except subprocess.TimeoutExpired: raise AssertionError("相对缺父目录的 --token-file 挂死（15 秒没回）")
    assert kid.returncode == 0, kid.stderr[-300:]
    rtok, m1, m2, m3 = kid.stdout.split()
    assert (m1, m2, m3) == ("0o700", "0o700", "0o600"), kid.stdout
    p = p2_start(["--http", "127.0.0.1:0", "--token-file", "relnew/sub/http.token"])   # 真进程：cwd 是 0700 的 ${T}，令牌文件照相对路径建出来
    try:
        port = p2_listening(p)["port"]
        tf = os.path.join(T, "relnew", "sub", "http.token")
        assert [oct(os.lstat(x).st_mode & 0o777) for x in (os.path.join(T, "relnew"), os.path.join(T, "relnew", "sub"), tf)] == ["0o700"] * 2 + ["0o600"]
        assert post(port, "ycp/ping", token=open(tf, encoding="utf-8").read().strip())[0] == 200, "相对路径建的令牌真进程不认"
    finally: p2_stop(p, sig=True)
    p = p2_start(["--http", "127.0.0.1:0", "--token-file", tfile("main", TOK), "--allow-origin", "https://ok.example"])
    try:
        par = p2_listening(p); port = par["port"]
        assert par.get("transport") == "http" and par.get("host") == "127.0.0.1" and port > 0, par
        assert post(port, "initialize", 1, {"protocolVersion": "1.0"}, token=TOK)[0] == 200
        for rid, path in ((2, "/rpc"), (3, "/")):
            st, _, data = post(port, "ycp/ping", rid, token=TOK, path=path); assert st == 200 and rmsg(data)["result"]["pong"] is True, (path, st, data)
        st, _, data = post(port, "ycp/ping", token=None); assert st == 401 and rmsg(data)["error"]["data"]["code"] == "AUTH_REQUIRED", (st, data)
        assert post(port, "ycp/ping", token="wrong" + "0" * 30)[0] == 401 and post(port, "ycp/ping", token=None, path="/rpc?token=" + TOK)[0] == 401, "错令牌或 ?token= 放行了"
        assert post(port, "ycp/ping", token=TOK, host="evil.example:%d" % port)[0] == 403, "Host 不对没挡"
        assert post(port, "ycp/ping", token=TOK, headers=J + [("Origin", "https://evil.example")])[0] == 403, "没列的 Origin 没挡"
        assert post(port, "ycp/ping", token=TOK, headers=J + [("Sec-Fetch-Site", "cross-site")])[0] == 403, "不带 Origin 的跨站没挡"
        st, hd, data = post(port, "ycp/ping", token=TOK, headers=J + [("Origin", "https://OK.example")])
        assert st == 200 and hd.get("access-control-allow-origin") == "https://OK.example", (st, hd)
        assert post(port, "ycp/ping", path="/nope", token=TOK)[0] == 404
        assert http_raw(port, "POST", "/rpc", [("Content-Type", "application/json")], token=TOK)[0] == 411, "没 Content-Length 没回 411"
        assert http_raw(port, "POST", "/rpc", J + [("Content-Length", str(8 * 1024 * 1024 + 1))], token=TOK)[0] == 413, "超长正文没回 413"
        assert http_raw(port, "POST", "/rpc", [("Content-Type", "text/plain"), ("Content-Length", "2")], b"{}", token=TOK)[0] == 415, "不是 JSON 没回 415"
        note = (json.dumps({"jsonrpc": "2.0", "method": "ycp/ping"}) + "\n").encode("utf-8")
        assert http_raw(port, "POST", "/rpc", J + [("Content-Length", str(len(note)))], note, token=TOK)[0] == 204, "通知帧不该有应答"
        for origin in ("https://ok.example", "http://127.0.0.1:%d" % port):
            st, hd, _ = http_raw(port, "OPTIONS", "/rpc", [("Origin", origin), ("Access-Control-Request-Method", "POST")])
            assert st == 204 and hd.get("access-control-allow-origin") == origin and hd.get("access-control-allow-methods") == "POST, OPTIONS", (st, hd)
        assert http_raw(port, "OPTIONS", "/rpc", [("Origin", "https://evil.example")])[0] == 403 and http_raw(port, "OPTIONS", "/rpc", [("Origin", "null")])[0] == 403
        assert post(port, "ycp/shutdown", 9, token=TOK)[0] == 200 and p.wait(10) == 0
    finally: p2_stop(p)
    return "令牌 --token-fd > YCP_PROTO_TOKEN > --token-file；0644/软链接/宽父目录令牌文件退 2；相对缺父目录（newdir/sub/http.token）不死循环、逐级建 0700 目录和 0600 令牌；401（缺、错、?token=）/403（Host、Origin、跨站）/404/411/413/415；OPTIONS 预检 204；POST / 与 /rpc；ycp/shutdown 退 0"

def p2_http_multi():
    A, B = "A" * 40, "B" * 40
    ia, ib = InProc(A, "ipa"), InProc(B, "ipb")
    try:
        assert ia.port != ib.port and not hasattr(proto_transport._Handler, "cfg"), "配置还挂在共享的 _Handler 类上"
        for i, mine, other in ((ia, A, B), (ib, B, A)):
            assert post(i.port, "ycp/ping", token=other)[0] == 401, "收了另一个实例的令牌"
            st, _, data = post(i.port, "initialize", 1, {"protocolVersion": "1.0"}, token=mine)
            assert st == 200 and rmsg(data)["result"]["protocolVersion"] == "1.0", (st, data)
        ra, rb = (rmsg(post(i.port, "initialize", 2, {"protocolVersion": "1.0"}, token=t)[2])["result"]["bootId"] for i, t in ((ia, A), (ib, B)))
        assert ra != rb, "两个实例用的是同一个 Server"
        for i, tok in ((ia, A), (ib, B)):
            st, _, data = post(i.port, "ycp/ping", 3, token=tok); assert st == 200 and rmsg(data)["result"]["pong"] is True, (st, data)
        started, gate, box = threading.Event(), threading.Event(), {}
        def slow(params, token):
            started.set(); gate.wait(10); return {"ok": True}
        ia.server.register("p2/slow", slow)
        t = threading.Thread(target=lambda: box.update(st=post(ia.port, "p2/slow", 900, token=A)), daemon=True); t.start()
        assert started.wait(10), "慢请求没进来"
        st, _, data = post(ia.port, "$/cancelRequest", 901, {"id": 900}, token=A, path="/")
        gate.set(); t.join(10)
        assert st == 200 and rmsg(data)["result"]["cancelled"] is True, (st, data)
        assert box["st"][0] == 200 and rmsg(box["st"][2])["id"] == 900 and rmsg(box["st"][2])["error"]["code"] == -32800, box
        env = {"YCP_PROTO_TOKEN": "E" * 32}
        got = proto_transport.resolve_http_token({"token_file": os.path.join(T, "no-such-dir", "http.token")}, environ=env)
        assert got == "E" * 32 and "YCP_PROTO_TOKEN" not in env, "环境变量里的令牌没从 environ 弹出"
        r, w = os.pipe(); os.write(w, b"D" * 40); os.close(w)
        assert proto_transport.resolve_http_token({"token_file": "x", "token_fd": str(r)}, environ=env) == "D" * 40, "--token-fd 没压过环境变量"
    finally:
        ia.close(); ib.close()
    return "同进程两个 serve_http 端口、令牌、Server 各归各的（他实例令牌 401，_Handler 类上没有 cfg）；另一条连接 $/cancelRequest 裁掉在途请求（-32800）；YCP_PROTO_TOKEN 读完弹出"

def p2_http_shutdown_race():
    base = os.path.join(T, "hsr"); os.makedirs(base, mode=0o700); os.chmod(base, 0o700)
    TOK = "R" * 40
    tf = os.path.join(base, "http.token"); open(tf, "w", encoding="utf-8").write(TOK + "\n"); os.chmod(tf, 0o600)
    orig, seen = proto_transport._Handler._send, []
    def spy(handler, *args, **kwargs):
        stop = handler.server.cfg["stop"]
        seen.append(("before", stop.is_set()))
        out = orig(handler, *args, **kwargs)
        seen.append(("after", stop.is_set()))
        return out
    proto_transport._Handler._send = spy
    ip = None
    try:
        ip = InProc(TOK, "hsr-ip")
        st, _, data = post(ip.port, "ycp/shutdown", 41, token=TOK)
        assert st == 200 and rmsg(data).get("result", {}).get("ok") is True, (st, data)
        end = time.time() + 5
        while len(seen) < 2 and time.time() < end: time.sleep(0.01)
        assert seen == [("before", False), ("after", False)], "响应写完前就置了 stop：%r" % (seen,)
        end = time.time() + 5
        while not ip.stop.is_set() and time.time() < end: time.sleep(0.01)
        assert ip.stop.is_set(), "响应发完后 stop 没置"
    finally:
        proto_transport._Handler._send = orig
        if ip: ip.close()
    note = (json.dumps({"jsonrpc": "2.0", "method": "ycp/shutdown"}) + "\n").encode("utf-8")
    for i in range(4):
        p = p2_start(["--http", "127.0.0.1:0", "--token-file", tf])
        try:
            port = p2_listening(p)["port"]
            st, _, data = http_raw(port, "POST", "/rpc", J + [("Content-Length", str(len(note)))], note, token=TOK)
            assert st == 204 and data == b"", ("通知帧 ycp/shutdown 没收到 204", i, st, data)
            assert p.wait(10) == 0, ("通知帧停机后进程没退 0", i, p.returncode)
        finally: p2_stop(p)
        p = p2_start(["--http", "127.0.0.1:0", "--token-file", tf])
        try:
            port = p2_listening(p)["port"]
            st, _, data = post(port, "ycp/shutdown", 100 + i, token=TOK)
            m = rmsg(data)
            assert st == 200 and m.get("jsonrpc") == "2.0" and m.get("id") == 100 + i and (m.get("result") or {}).get("ok") is True, ("普通 ycp/shutdown 没收到完整 200 应答", i, st, data)
            assert p.wait(10) == 0, ("普通停机后进程没退 0", i, p.returncode)
        finally: p2_stop(p)
    return "HTTP ycp/shutdown 先写并 flush 完整 200/204 响应再置 stop（InProc 钩子核 _send 前/后 stop 仍为 False、响应后为 True）；真进程 4 轮 200/204 停机均无 RemoteDisconnected 且退 0"

def p2_sse():
    old = proto_transport.SSE_IDLE_S
    proto_transport.SSE_IDLE_S = 0.05
    TOK, ip, s = "S" * 40, InProc("S" * 40, "ips", capacity=4), None
    try:
        bus, port = ip.server.bus, ip.port
        assert http_raw(port, "GET", "/events", [])[0] == 401, "SSE 不要令牌"
        for n in (1, 2): bus.publish("t.a", {"n": n})
        s = Sse(port, TOK)
        ev, data = s.next(); assert ev == "ycp/ready" and data["bootId"] == bus.boot_id and data["seq"] == 2, (ev, data)
        bus.publish("t.b", {"n": 3}); bus.publish("t.a", {"n": 4})   # 不带游标：只收订阅之后的新事件，带 id 行
        got = [s.next() for _ in range(2)]
        assert [d["seq"] for _, d in got] == [3, 4] and all(e == "ycp/event" for e, _ in got) and s.ids == ["3", "4"], (got, s.ids)
        s.close()
        s = Sse(port, TOK, "/events?afterSeq=1", [("Last-Event-ID", "2")]); s.next()
        got = [s.next() for _ in range(2)]
        assert [d["seq"] for _, d in got] == [3, 4], "Last-Event-ID 没压过 afterSeq：%r" % got
        s.close()
        for n in range(5, 10): bus.publish("t.a", {"n": n})
        s = Sse(port, TOK, "/events?afterSeq=1"); s.next()
        ev, data = s.next()
        assert ev == "ycp.stream.resync_required" and data["reason"] == "cursor_expired" and data["sinceSeq"] == 1, (ev, data)
        s.close()
        bus.publish("t.a", {"n": 10}); bus.publish("t.b", {"n": 11}); bus.publish("t.a", {"n": 12})
        s = Sse(port, TOK, "/events?types=t.a&afterSeq=9"); s.next()
        got = [s.next() for _ in range(2)]
        assert [d["payload"]["n"] for _, d in got] == [10, 12], "重放没按 types 过滤：%r" % got
        bus.publish("t.b", {"n": 13}); bus.publish("t.a", {"n": 14})
        ev, data = s.next(); assert data["payload"]["n"] == 14, "实时流没按 types 过滤：%r" % data
        assert s.ping(), "没收到 : ping 心跳"
        assert len(bus._subs) == 1, bus._subs
        s.close(); s = None
        end = time.time() + 5
        while bus._subs and time.time() < end: time.sleep(0.05)
        assert not bus._subs, "断线后订阅没回收"
        for q in ("afterSeq=abc", "afterSeq=1:x", "afterSeq=-1"):
            st, _, data = http_raw(port, "GET", "/events?" + q, [], token=TOK)
            assert st == 400 and rmsg(data)["error"]["data"]["code"] == "INVALID_CURSOR", (q, st, data)
    finally:
        if s: s.close()
        ip.close(); proto_transport.SSE_IDLE_S = old
    return "ycp/ready 首帧+带 id 的重放；Last-Event-ID 压过 afterSeq；过旧游标发 resync_required(cursor_expired)；?types= 重放和实时都滤；非法游标 400；SSE_IDLE_S=0.05 收到 : ping；断线后订阅回收"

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
    ("Phase 2 组 1：CLI 拒绝矩阵（--help 退 0，不合规参数退 2）", p2_cli),
    ("Phase 2 组 2：UDS 正常路径与连接隔离", p2_unix_ok),
    ("Phase 2 组 3：UDS 安全拒绝与清理", p2_unix_guard),
    ("Phase 2 组 4：HTTP 令牌优先级、坏令牌文件拒启与鉴权守卫矩阵", p2_http),
    ("Phase 2 组 4：HTTP 双实例隔离与跨连接 $/cancelRequest", p2_http_multi),
    ("Phase 2 组 4：HTTP ycp/shutdown 响应先于 stop 事件竞态回归", p2_http_shutdown_race),
    ("Phase 2 组 5：SSE 首帧、游标、过滤、resync、400、心跳与断线回收", p2_sse),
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
