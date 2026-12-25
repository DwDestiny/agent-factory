#!/usr/bin/env python3
"""YCP v1 JSON-RPC 2.0 传输内核（Issue #150 W1-D）：stdio NDJSON 一行一帧，stdout 只放协议帧。
Input:  stdin 每行一个 JSON-RPC 2.0 请求（单行上限 8 MiB）；FAC_HOME/XDG_CONFIG_HOME 决定本机配置目录。
Output: dup 出来的私有 fd 只写协议帧；其余一切（含子进程 stdout）全落 stderr。
Pos:    scripts/fac 的 proto 子命令 exec 本文件（顶层分发，在进仓库根拦截之前，远端 ssh -T 在 $HOME 就能拉起）；
        能力域由 proto_factory.py 的 register_factory_domain(server) 注册，没合入时传输/握手/取消/幂等/订阅照跑。
        serve_stream(in_stream, writer, server) 供测试夹具直接调用；--unix / --http 多连接传输在 scripts/proto_transport.py（按需软加载）。
"""
import concurrent.futures, errno, glob, hashlib, json, os, re, signal, sys, threading, time, uuid
HERE = os.path.dirname(os.path.abspath(__file__))
MAX_FRAME, RING_MAX, QUEUE_MAX, WORKERS, IDEM_MAX, IDEM_KEEP_S = 8 * 1024 * 1024, 2048, 512, 8, 2048, 24 * 3600
PROTO_VERSIONS = ("1", "1.0")
FACTORY_CAPS = ("snapshot", "events", "cursorReplay", "resourcesScan", "workerManage", "placeManage", "dispatch", "taskAction", "dispatchToggle", "reportQuery")
CODES = {-32700: "PARSE_ERROR", -32600: "INVALID_REQUEST", -32601: "METHOD_NOT_FOUND", -32602: "INVALID_PARAMS",
         -32603: "INTERNAL_ERROR", -32000: "AUTH_REQUIRED", -32001: "UNSUPPORTED_VERSION", -32002: "NOT_FOUND",
         -32003: "CONFLICT", -32004: "POLICY_BLOCKED", -32005: "QUOTA_OR_RATE_LIMITED", -32006: "EXECUTION_TIMEOUT", -32007: "NOT_INITIALIZED", -32800: "REQUEST_CANCELLED"}
def cfg_dir():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "factory")
def server_version():
    """版本号从 SKILL.md 头部读（和 scripts/fac 的 VER 同一处），读不到给 0.0.0。"""
    try:
        with open(os.path.join(os.path.dirname(HERE), "SKILL.md"), encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith(">"):
                    p = line[1:].split()
                    return p[0] if p and p[0][:1].isdigit() else "0.0.0"
    except OSError:
        pass
    return "0.0.0"
def bootstrap_path():
    """非交互 ssh 不带 ~/.local/bin：按本机配置自举 PATH（工具目录 */bin、~/.local/bin、scripts/compat）。"""
    try:
        sys.path.insert(0, HERE); import places; places.load_env_config()
    except Exception:
        pass
    tools = os.environ.get("FAC_TOOLS_DIR") or os.path.expanduser("~/fac/tools")
    extra = [os.path.expanduser("~/.local/bin"), os.path.join(HERE, "compat")]
    extra = [d for d in extra + sorted(glob.glob(os.path.join(tools, "*", "bin"))) if os.path.isdir(d)]
    cur = [p for p in os.environ.get("PATH", "").split(os.pathsep) if p]
    os.environ["PATH"] = os.pathsep.join(extra + [p for p in cur if p not in extra])
class RpcError(Exception):
    """协议/业务错误：code 是 JSON-RPC 错误码，data_code 是机器可读码，extra 并进 data。"""
    def __init__(self, code, data_code, message=None, extra=None):
        self.code, self.data_code = int(code), data_code or CODES.get(int(code), "ERROR")
        self.message, self.extra = message or self.data_code, dict(extra or {})
        Exception.__init__(self, self.message)
    def payload(self, req_id):
        data = dict({"code": self.data_code}, **self.extra)
        return {"jsonrpc": "2.0", "id": req_id, "error": {"code": self.code, "message": self.message, "data": data}}
class ProtoWriter:
    """协议帧唯一出口：叶子锁里写全帧（短写、EINTR 补齐），断了只停协议、不碰后台任务。"""
    def __init__(self, fd, stop_event=None):
        self.fd, self.stop_event, self.closed, self._lock = fd, stop_event, False, threading.Lock()
    def _fail(self):
        self.closed = True
        if self.stop_event is not None: self.stop_event.set()
        return False
    def send(self, frame):
        if self.closed:
            return False
        try:
            body = (json.dumps(frame, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
        except (TypeError, ValueError):
            return False
        with self._lock:
            off = 0
            while not self.closed and off < len(body):
                try:
                    n = os.write(self.fd, body[off:])
                except OSError as exc:
                    if exc.errno == errno.EINTR: continue
                    return self._fail()
                if n <= 0: return self._fail()
                off += n
            return not self.closed
SETUP_DONE, PROTO_FD = False, None
def setup_stdio_isolation():
    """OS 级 fd 1 隔离：先 dup 出私有 fd（CLOEXEC），再让 fd 1 指向 stderr，最后换掉 sys.stdout。"""
    global SETUP_DONE, PROTO_FD
    if SETUP_DONE: return PROTO_FD
    fd = os.dup(1)
    try:
        os.set_inheritable(fd, False)
    except (AttributeError, OSError): pass
    os.dup2(2, 1)
    sys.stdout = sys.stderr
    SETUP_DONE, PROTO_FD = True, fd
    return fd
def _proc_kill(proc):
    try: proc.kill()
    except (OSError, ValueError, AttributeError): pass
class CancelToken:
    """在途请求的取消牌：取消时杀登记的只读子进程；claim_reply 保证同一个 id 只回一包。"""
    def __init__(self):
        self._lock, self._event, self._procs, self._claimed = threading.Lock(), threading.Event(), [], False
    @property
    def cancelled(self):
        return self._event.is_set()
    def register_proc(self, proc):
        with self._lock:
            if not self._event.is_set():
                self._procs.append(proc); return
        _proc_kill(proc)
    def cancel(self):
        with self._lock:
            self._event.set()
            procs, self._procs = self._procs, []
        for proc in procs: _proc_kill(proc)
        return True
    def claim_reply(self):
        with self._lock:
            claimed, self._claimed = self._claimed, True
        return not claimed
def idem_key(client_request_id):
    return hashlib.sha256(("clientRequestId:" + client_request_id).encode("utf-8")).hexdigest()
def params_hash(method, params):
    return hashlib.sha256(json.dumps({"method": method, "params": params}, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode("utf-8")).hexdigest()
def _num(val):
    try: return float(val.get("ts", 0))
    except (TypeError, ValueError, AttributeError): return 0.0
class IdempotencyStore:
    """写操作幂等：键是 clientRequestId 的 sha256，记参数指纹与首次成功结果；落盘 0600，不存明文。"""
    def __init__(self, path=None):
        self.path = path or os.path.join(cfg_dir(), "proto", "idempotency.json")
        self._lock, self._data = threading.Lock(), self._load()
    def _load(self):
        try:
            with open(self.path, encoding="utf-8") as f:
                raw = json.load(f)
        except (OSError, ValueError):
            return {}
        entries = raw.get("entries") if isinstance(raw, dict) and isinstance(raw.get("entries"), dict) else {}
        data = {k: v for k, v in entries.items()
                if isinstance(v, dict) and isinstance(v.get("h"), str) and "result" in v}
        return self._prune(data, time.time())
    @staticmethod
    def _prune(data, now):
        keep = {k: v for k, v in data.items() if now - _num(v) < IDEM_KEEP_S}
        return dict(sorted(keep.items(), key=lambda kv: _num(kv[1]), reverse=True)[:IDEM_MAX]) if len(keep) > IDEM_MAX else keep
    def lookup(self, key, digest):
        with self._lock:
            ent = self._data.get(key)
        if ent is None: return "miss", None
        return ("conflict", None) if ent.get("h") != digest else ("hit", ent.get("result"))
    def remember(self, key, digest, result):
        with self._lock:
            self._data[key] = {"h": digest, "result": result, "ts": time.time()}
            self._data = self._prune(self._data, time.time())
            return self._save(self._data)
    def _save(self, data):
        blob = json.dumps({"version": 1, "entries": data}, ensure_ascii=False, sort_keys=True)
        d = os.path.dirname(self.path)
        try:
            os.makedirs(d, mode=0o700, exist_ok=True)
            tmp = os.path.join(d, ".idem-%s.tmp" % uuid.uuid4().hex[:12])
            with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="utf-8") as f: f.write(blob)
            os.replace(tmp, self.path)
            return True
        except OSError:
            return False
def resync_frame(dropped):
    return {"jsonrpc": "2.0", "method": "ycp.stream.resync_required", "params": {"reason": "queue_overflow", "dropped": dropped}}
class Session:
    """一条连接自己的握手态（多连接各管各的）；wake 有值时这条连接的事件由它自己的泵取走（见 _pump）。"""
    def __init__(self, initialized=False, wake=None):
        self.initialized, self.wake, self.subs = bool(initialized), wake, []
class SubscriberQueue:
    """有界队列（512）：同 placeId 遥测去旧追尾保序合并，溢出清旧并推一条 resync_required；types 是订阅方要的事件类型过滤。"""
    def __init__(self, limit=QUEUE_MAX, types=None, wake=None):
        self.limit, self.types, self.wake, self._lock, self._q, self.overflowed, self._lost = int(limit), types, wake, threading.Lock(), [], 0, False
    def push(self, event):
        with self._lock:
            if self._lost: return False
            if self.types is not None and event.get("type") not in self.types: return False
            etype, place = event.get("type"), (event.get("payload") or {}).get("placeId")
            if etype == "factory.place.telemetry" and place is not None:
                for i in range(len(self._q) - 1, -1, -1):
                    old = self._q[i]
                    if old.get("type") == etype and (old.get("payload") or {}).get("placeId") == place:
                        del self._q[i]; break
            if len(self._q) >= self.limit:
                self.overflowed += len(self._q); self._q = [{"resync": True}]; self._lost = True
                return False
            self._q.append(event)
            return True
    def drain(self):
        with self._lock:
            out, self._q, self._lost = self._q, [], False
        return out
class EventBus:
    """环形事件缓冲（2048）与订阅：seq 单调；bootId 不符或 sinceSeq 越界返 resyncRequired。"""
    def __init__(self, writer=None, boot_id="", capacity=RING_MAX):
        self.writer, self.boot_id, self.capacity = writer, boot_id, int(capacity)
        self._lock, self._ring, self._seq, self._subs, self._next_sub = threading.Lock(), [], 0, {}, 0
    @property
    def seq(self):
        with self._lock:
            return self._seq
    def publish(self, event_type, payload=None):
        with self._lock:
            self._seq += 1
            event = {"seq": self._seq, "type": event_type, "payload": payload or {}, "ts": time.time()}
            self._ring.append(event); del self._ring[:max(0, len(self._ring) - self.capacity)]
            subs = list(self._subs.values())
        for q in subs:
            q.push(event)
            if q.wake is not None: q.wake.set()
        self._flush()
        return event
    def _flush(self):
        if self.writer is None:
            return
        for q in list(self._subs.values()):
            for item in q.drain():
                if item.get("resync"): self.writer.send(resync_frame(q.overflowed))
                else: self.writer.send({"jsonrpc": "2.0", "method": "ycp/event", "params": item})
    def unsubscribe(self, sid):
        with self._lock:
            return self._subs.pop(sid, None) is not None
    def drain_sub(self, sid):
        """连接的泵来取自己订阅里的新帧：(订阅还在吗, 要写的帧)；resync 标记在这儿就换成帧。"""
        with self._lock:
            q = self._subs.get(sid)
            return (False, []) if q is None else (True, [resync_frame(q.overflowed) if item.get("resync") else {"jsonrpc": "2.0", "method": "ycp/event", "params": item}
                                                        for item in q.drain()])
    def subscribe(self, params, wake=None):
        params = params if isinstance(params, dict) else {}
        want, since = None, params.get("sinceSeq")
        if params.get("types") is not None:
            types = params.get("types")
            if not isinstance(types, list) or not all(isinstance(t, str) for t in types):
                raise RpcError(-32602, "INVALID_PARAMS", "types 要是字符串数组")
            want = set(types)
        if since is not None and (isinstance(since, bool) or not isinstance(since, int) or since < 0):
            raise RpcError(-32602, "INVALID_PARAMS", "sinceSeq 要非负整数")
        with self._lock:
            cur = self._seq
            oldest = self._ring[0]["seq"] if self._ring else cur + 1
            resync = (params.get("bootId") not in (None, self.boot_id)
                      or (since is not None and (since > cur or since < oldest - 1)))
            floor = cur if since is None else since
            replay = [] if resync else [e for e in self._ring
                                        if e["seq"] > floor and (want is None or e["type"] in want)]
            self._next_sub += 1; sid = "%s-%d" % ((self.boot_id or "boot")[:8], self._next_sub)
            self._subs[sid] = SubscriberQueue(types=want, wake=wake)
        return {"subscriptionId": sid, "bootId": self.boot_id, "seq": cur,
                "resyncRequired": resync, "replayed": len(replay), "events": replay}
class Server:
    """协议状态机：握手、方法表、幂等、事件总线。handler(params, token) 返回 JSON 可序列化的结果。"""
    def __init__(self, writer=None, boot_id=None, version=None, bus=None, store=None):
        self.writer, self.boot_id = writer, boot_id or uuid.uuid4().hex
        self.version = version or server_version()
        self.bus = bus if bus is not None else EventBus(writer, self.boot_id)
        self.bus.boot_id = self.boot_id
        if self.bus.writer is None: self.bus.writer = writer
        self.store = store if store is not None else IdempotencyStore()
        self.initialized, self.deprecations = False, []
        self._lock, self.methods, self.domains = threading.Lock(), {}, {}
        self.register("ycp/subscribe", self._m_subscribe)
    def register(self, name, handler, mutating=False, capability=None):
        with self._lock:
            self.methods[name] = (handler, bool(mutating))
        if capability:
            self.register_domain(name.split("/")[0], [capability])
        return handler
    def register_domain(self, name, caps):
        with self._lock:
            cur = self.domains.setdefault(name, [])
            cur.extend(c for c in (caps or ()) if c not in cur)
    def _m_subscribe(self, params, token=None):
        return self.bus.subscribe(params)
    def handshake(self, params, session=None):
        params = params if isinstance(params, dict) else {}
        asked = params.get("protocolVersion")
        if not isinstance(asked, str) or not asked.strip():
            raise RpcError(-32602, "INVALID_PARAMS", "initialize 要带 protocolVersion")
        asked = asked.strip()
        if asked.split(".")[0] != "1":
            raise RpcError(-32001, "UNSUPPORTED_VERSION", "只支持 YCP v1",
                           {"requested": asked, "supported": list(PROTO_VERSIONS)})
        with self._lock:
            self.initialized = True
            caps = dict(self.domains)
        if session is not None: session.initialized = True
        caps.setdefault("factory", list(FACTORY_CAPS))
        return {"protocolVersion": "1.0", "bootId": self.boot_id,
                "serverInfo": {"name": "agent-factory", "version": self.version},
                "domains": list(caps.keys()), "capabilities": caps, "deprecations": self.deprecations}
    def dispatch(self, method, params, token=None):
        with self._lock:
            entry = self.methods.get(method)
        if entry is None:
            raise RpcError(-32601, "METHOD_NOT_FOUND", "没有这个方法：%s" % method)
        handler, mutating = entry
        params = params if isinstance(params, dict) else {}
        key = digest = None; clean = params
        if mutating and "clientRequestId" in params:
            cr = params.get("clientRequestId")
            if not isinstance(cr, str) or not 1 <= len(cr) <= 128:
                raise RpcError(-32602, "INVALID_CLIENT_REQUEST_ID", "clientRequestId 要 1..128 个字符")
            clean = {k: v for k, v in params.items() if k != "clientRequestId"}
            key, digest = idem_key(cr), params_hash(method, clean)
            state, cached = self.store.lookup(key, digest)
            if state == "conflict":
                raise RpcError(-32003, "CONFLICT", "同一个 clientRequestId 带了不同的参数")
            if state == "hit":
                return cached
        result = handler(clean, token)
        if key is not None:
            self.store.remember(key, digest, result)
        return result
def _id_of(msg):
    return (msg["id"], msg["id"] is not None) if "id" in msg else (None, False)
def _respond(writer, req_id, has_id, token, frame):
    if not has_id or (token is not None and not token.claim_reply()): return False
    return writer.send(frame)
def _send_err(writer, code, data_code, message, req_id=None, extra=None):
    return writer.send(RpcError(code, data_code, message, extra).payload(req_id))
def _run_request(server, writer, msg, token):
    req_id, has_id = _id_of(msg)
    try:
        result = server.dispatch(msg.get("method"), msg.get("params"), token)
    except RpcError as exc:
        _respond(writer, req_id, has_id, token, exc.payload(req_id)); return
    except Exception as exc:   # 方法自己崩了：回 INTERNAL_ERROR，不把 Traceback 写进协议流
        sys.stderr.write("proto: %s failed: %r\n" % (msg.get("method"), exc))
        _respond(writer, req_id, has_id, token, RpcError(-32603, "INTERNAL_ERROR", "内部错误",
                                                        {"detail": type(exc).__name__}).payload(req_id))
        return
    if token.cancelled:
        _respond(writer, req_id, has_id, token, RpcError(-32800, "REQUEST_CANCELLED", "请求已取消").payload(req_id)); return
    _respond(writer, req_id, has_id, token, {"jsonrpc": "2.0", "id": req_id, "result": result})
def _finish_request(server, writer, msg, token, inflight, lock):
    try:
        _run_request(server, writer, msg, token)
    finally:
        if _id_of(msg)[1]:
            with lock: inflight.pop(msg.get("id"), None)
def _drain_long_line(stream):
    """超过 8 MiB 的单行：把这一行剩下的字节读到行尾或 EOF，不断连。"""
    while True:
        chunk = stream.readline(MAX_FRAME + 1)
        if not chunk or chunk.endswith(b"\n"): return
def _fast(server, writer, msg, method, req_id, has_id, inflight, lock, session=None):
    """主线程快路径：True 继续读下一帧，False 收工，None 交给线程池。握手态看 session（没单给就是 server 自己）。"""
    session = session if session is not None else server
    if method == "initialize":
        try: writer.send({"jsonrpc": "2.0", "id": req_id, "result": server.handshake(msg.get("params"), session)})
        except RpcError as exc: writer.send(exc.payload(req_id))
        return True
    if method in ("ycp/shutdown", "ycp/exit"):
        if has_id:
            writer.send({"jsonrpc": "2.0", "id": req_id, "result": {"ok": True}})
        return False
    if not session.initialized:
        _send_err(writer, -32007, "NOT_INITIALIZED", "还没 initialize（先完成握手）", req_id); return True
    if method == "ycp/ping":
        writer.send({"jsonrpc": "2.0", "id": req_id, "result": {"pong": True, "bootId": server.boot_id, "seq": server.bus.seq, "ts": time.time()}}); return True
    if method == "ycp/subscribe":
        try:
            wake = getattr(session, "wake", None); sub = server.bus.subscribe(msg.get("params"), wake=wake)
            if wake is not None: session.subs.append(sub["subscriptionId"])
            writer.send({"jsonrpc": "2.0", "id": req_id, "result": sub})
        except RpcError as exc: writer.send(exc.payload(req_id))
        return True
    if method != "$/cancelRequest":
        return None
    params = msg.get("params") if isinstance(msg.get("params"), dict) else {}
    target = params.get("id")
    with lock:
        try:
            token = inflight.get(target)
        except TypeError:
            token = None
    done = token.cancel() if token is not None else False
    if has_id: writer.send({"jsonrpc": "2.0", "id": req_id, "result": {"cancelled": bool(done), "id": target}})
    return True
def _pump(server, writer, session, stop):
    """多连接的事件泵：只等本连接的 wake，把自己订阅里的新帧写出去（不占总线的锁）；连接收工再排空一次才退。"""
    while True:
        session.wake.wait(0.5); session.wake.clear()
        for sid in list(session.subs):
            for frame in server.bus.drain_sub(sid)[1]: writer.send(frame)
        if stop.is_set(): return
def serve_stream(in_stream, writer, server, stop_event=None, *, session=None, shared=False):
    """读一帧处理一帧：先发 ready；握手前只放 initialize/shutdown/exit；快路径在主线程，其余进线程池。
    多连接（shared=True）不碰 server.writer、不停全局 hub：ycp/shutdown 和 EOF 只关本连接，收工放开自己的订阅。"""
    stop = stop_event if stop_event is not None else threading.Event()
    session = session if session is not None else server; writer.stop_event = stop
    if not shared: server.writer, server.bus.writer = writer, writer
    pump = threading.Thread(target=_pump, args=(server, writer, session, stop), daemon=True) if getattr(session, "wake", None) is not None else None
    if pump is not None: pump.start()
    writer.send({"jsonrpc": "2.0", "method": "ycp/ready", "params": {"bootId": server.boot_id}})
    pool, inflight, lock = concurrent.futures.ThreadPoolExecutor(max_workers=WORKERS, thread_name_prefix="ycp"), {}, threading.Lock()
    try:
        while not stop.is_set():
            line = in_stream.readline(MAX_FRAME + 1)
            if not line: break
            if not line.endswith(b"\n") and len(line) > MAX_FRAME: _drain_long_line(in_stream)
            body = line.rstrip(b"\r\n")
            if not body.strip():
                continue
            go, msg, token = _route(server, writer, body, session, inflight, lock)
            if go is False: break
            if go: continue
            pool.submit(_finish_request, server, writer, msg, token, inflight, lock)
    finally:
        stop.set(); pool.shutdown(wait=False)
        for sid in list(getattr(session, "subs", ())): server.bus.unsubscribe(sid)
        if pump is not None: session.wake.set(); pump.join(2)
    return 0
class _Tap:
    """只收不发：把要写的帧攒成列表（execute_rpc_message 给 HTTP 攒应答用）。"""
    def __init__(self): self.frames = []
    def send(self, frame): self.frames.append(frame); return True
def _route(server, writer, body, session, inflight, lock):
    """一帧的路由，回 (怎么走, msg, token)：True 快路径已答、False 本连接收工、None 慢方法已登记在途，由调用方决定进线程池还是就地等。"""
    if len(body) > MAX_FRAME:
        _send_err(writer, -32600, "FRAME_TOO_LARGE", "单行超过 8 MiB", None, {"maxBytes": MAX_FRAME}); return True, None, None
    try: msg = json.loads(body.decode("utf-8"))
    except (ValueError, UnicodeDecodeError): _send_err(writer, -32700, "PARSE_ERROR", "这一帧不是合法 JSON"); return True, None, None
    if not isinstance(msg, dict):
        _send_err(writer, -32600, "INVALID_REQUEST", "一帧只能是一个请求对象"); return True, None, None
    method, (req_id, has_id) = msg.get("method"), _id_of(msg)
    if not isinstance(method, str) or not method:
        _send_err(writer, -32600, "INVALID_REQUEST", "method 要是非空字符串", req_id); return True, None, None
    go = _fast(server, writer, msg, method, req_id, has_id, inflight, lock, session)
    if go is not None: return go, None, None
    token = CancelToken()
    if has_id:
        with lock: inflight[req_id] = token
    return None, msg, token
def execute_rpc_message(server, raw_bytes, *, session, inflight=None, lock=None):
    """没有流的薄入口（HTTP 用）：同步跑完一帧，回 (要写的帧, 要不要收工)；慢方法就地等，照样能被别的连接 $/cancelRequest 取消。"""
    out, inflight, lock = _Tap(), inflight if inflight is not None else {}, lock if lock is not None else threading.Lock()
    go, msg, token = _route(server, out, raw_bytes, session, inflight, lock)
    if go is None: _finish_request(server, out, msg, token, inflight, lock)
    return out.frames, go is False
def load_domains(server):
    """软加载能力域：proto_factory 在就注册 factory.*，不在也能把传输跑通。"""
    sys.path.insert(0, HERE)
    try:
        import proto_factory
    except Exception: return None
    hook = getattr(proto_factory, "register_factory_domain", None)
    if callable(hook):
        try:
            hook(server)
        except Exception as exc:
            sys.stderr.write("proto: proto_factory 注册失败：%r\n" % (exc,)); return None
    return proto_factory
def parse_cli(argv):
    """命令行解析：默认 stdio；--unix / --http 进多连接传输，实现和用法在 proto_transport.py。不合规抛 ValueError（main 退 2）。"""
    if not argv: return {"transport": "stdio"}
    sys.path.insert(0, HERE); import proto_transport
    return proto_transport.parse_cli(argv, cfg_dir())
def main(argv=None):
    try: opts = parse_cli(sys.argv[1:] if argv is None else argv)
    except ValueError as exc: sys.stderr.write("proto: %s\n" % exc); return 2
    if opts.get("help"): import proto_transport; sys.stdout.write(proto_transport.USAGE); return 0
    fd = setup_stdio_isolation(); bootstrap_path()
    multi = opts["transport"] != "stdio"
    server = Server(None if multi else ProtoWriter(fd)); load_domains(server)   # 多连接不设全局 writer：StateHub 只在进程收 SIGINT/SIGTERM 时才停
    if not multi: return serve_stream(sys.stdin.buffer, server.writer, server)
    stop = threading.Event()
    for sig in ("SIGINT", "SIGTERM"): signal.signal(getattr(signal, sig), lambda *_: stop.set())
    import proto_transport
    return proto_transport.serve(server, opts, hooks={"fd": fd, "stop": stop, "stream": serve_stream, "rpc": execute_rpc_message, "session": Session})
if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
