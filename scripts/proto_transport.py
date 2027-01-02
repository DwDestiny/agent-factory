#!/usr/bin/env python3
"""YCP v1 本机多连接传输（Issue #150 Phase 2）：本地 Unix 域套接字 NDJSON，和只绑环回的 HTTP JSON-RPC + SSE。
Input:  scripts/proto.py 的 main 把 Server、解析好的选项、原 fd 1、停机事件和协议层的几个入口（hooks）交进来；
        令牌只从 --token-fd、YCP_PROTO_TOKEN、0600 的令牌文件来，不认命令行参数，也不认 ?token=。
Output: 原 fd 1 只写一行 ycp/listening（地址和 bootId，不含令牌）；每个连接一条 NDJSON 协议流或一条 SSE 流；杂音落 stderr。
Pos:    被 scripts/proto.py 按需加载（stdio 默认不碰）；只用标准库，不反向依赖 proto.py；删项目里的套接字走 placing.guard_remove。
"""
import atexit, errno, hmac, http.server, json, os, re, secrets, socket, socketserver, stat, sys, threading, urllib.parse

MAX_FRAME, SSE_IDLE_S, TOKEN_RE = 8 * 1024 * 1024, 15, re.compile(r"[\x21-\x7e]{24,}")
USAGE = """用法：fac proto                                   默认 stdio：stdin 每行一个 JSON-RPC 2.0 请求，stdout 只放协议帧
      fac proto --unix <套接字路径>                本地 Unix 域套接字 NDJSON，多连接（父目录要 0700、socket 0600）
      fac proto --http 127.0.0.1:<端口>            只绑环回的 HTTP JSON-RPC + SSE：POST / 或 /rpc 发请求，GET /events 收事件
      fac proto --http [::1]:<端口> [--token-file <路径> | --token-fd <fd>] [--allow-origin <Origin>]...
            令牌也可放环境变量 YCP_PROTO_TOKEN，缺省读/建 <配置目录>/proto/http.token（父目录不能让组或其他人写，新建的按 0700）；令牌不认命令行参数，也不认 ?token=。
            Origin 白名单也可放 YCP_ALLOW_ORIGINS（逗号分隔）。不合规的参数一律退 2。
"""
FLAGS = {"--unix": "unix", "--http": "http", "--token-file": "token_file", "--token-fd": "token_fd", "--allow-origin": "allow_origins"}
OPT_FLAG = {v: k for k, v in FLAGS.items()}   # 选项名回到命令行上的写法：报错里要原样写 --allow-origin（单数），不能拿选项名硬拼成 --allow-origins

def parse_cli(argv, cfg_dir):
    """命令行解析：默认 stdio；--unix / --http 进多连接传输。不合规抛 ValueError（main 退 2）。"""
    opts, take = {"transport": "stdio", "allow_origins": [], "help": False}, None
    for a in argv:
        key, eq, val = a.partition("=")
        if take is not None:
            opts[take] = opts[take] + [a] if take == "allow_origins" else a; take = None; continue
        if key in ("--help", "-h"): opts["help"] = True; continue
        if key == "--token": raise ValueError("令牌不能写在命令行上（会留在进程表和 shell 历史里）：用 --token-fd、YCP_PROTO_TOKEN 或 --token-file")
        if key in FLAGS:
            if not eq: take = FLAGS[key]
            elif key == "--allow-origin": opts["allow_origins"].append(val)
            else: opts[FLAGS[key]] = val
            continue
        raise ValueError("不认识的参数：%s（--help 看用法）" % a)
    if take is not None: raise ValueError("%s 后面要跟一个值" % OPT_FLAG[take])
    if opts["help"]: return opts
    unix, http = opts.get("unix"), opts.get("http")
    if unix is not None and http is not None: raise ValueError("--unix 和 --http 只能选一个")
    stray = [k for k in ("token_file", "token_fd") if k in opts] + (["allow_origins"] if opts["allow_origins"] else [])
    if stray and http is None: raise ValueError("%s 要和 --http 一起用" % "、".join(OPT_FLAG[k] for k in stray))
    if "token_fd" in opts and not opts["token_fd"].isdigit(): raise ValueError("--token-fd 要是文件描述符号（非负整数）")
    if unix is not None: opts["transport"] = "unix"
    if http is None: return opts
    env = [o for o in re.split(r"[,\s]+", os.environ.get("YCP_ALLOW_ORIGINS", "")) if o]
    opts["bind"] = parse_loopback_bind(http)
    opts["origins"] = normalize_allowed_origins(opts["allow_origins"] + env)
    opts.update(transport="http", token_file=opts.get("token_file") or os.path.join(cfg_dir, "proto", "http.token"))
    return opts

def emit_listening(fd, *, transport, boot_id, **extra):
    """bind+listen 和令牌文件都就绪后，往原 fd 1 写一行 ycp/listening：只放地址和 bootId，--http 127.0.0.1:0 的真端口靠它拿，没有竞态。"""
    frame = {"jsonrpc": "2.0", "method": "ycp/listening", "params": dict({"transport": transport, "bootId": boot_id}, **extra)}
    try: os.write(fd, (json.dumps(frame, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")); return True
    except OSError: return False

class SocketProtoWriter:
    """套接字上的协议帧出口，口子和 proto.ProtoWriter 一样（send(frame)、stop_event）：叶子锁里整帧 sendall，断了只停本连接。"""
    def __init__(self, sock, stop_event=None):
        self.sock, self.stop_event, self.closed, self._lock = sock, stop_event, False, threading.Lock()
    def send(self, frame):
        if self.closed: return False
        try: body = (json.dumps(frame, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")
        except (TypeError, ValueError): return False
        with self._lock:
            if self.closed: return False
            try: self.sock.sendall(body)
            except OSError:
                self.closed = True
                if self.stop_event is not None: self.stop_event.set()
                return False
            return True

def _symlink_at(path):
    """path 或它哪一级祖先带软链接，回那一级；干净回 None。"""
    cur = path
    while True:
        try: st = os.lstat(cur)
        except OSError: st = None
        if st is not None and stat.S_ISLNK(st.st_mode): return cur
        if os.path.dirname(cur) == cur: return None
        cur = os.path.dirname(cur)

def prepare_unix_path(sock_path):
    """绑之前核路径，回 (拒的原因, 绝对路径, 残留 socket 的身份)。空、目录、UTF-8 满 100 字节、目标或祖先带软链接都拒；
    父目录不在就逐级建 0700，在的就核真目录、本用户、组和其他人没权限（/tmp 这种宽的不要）；已有的路径得是本用户的 socket，
    还有人在听就不抢（connect 探一下），只剩 ECONNREFUSED/ENOENT 的死残留才给身份，让调用方清掉再绑。"""
    path = os.path.abspath(sock_path)
    if not sock_path.strip(): return "套接字路径是空的", path, None
    if os.path.isdir(path): return "已经是目录，不能当套接字：%s" % path, path, None
    if len(os.fsencode(path)) >= 100: return "套接字路径太长（UTF-8 要少于 100 字节）：%s" % path, path, None
    link = _symlink_at(path)
    if link: return "路径或它的上级是软链接，不绑：%s" % link, path, None
    parent, missing = os.path.dirname(path), []
    try:
        cur = parent
        while not os.path.lexists(cur): missing.append(cur); cur = os.path.dirname(cur)
        for d in reversed(missing): os.mkdir(d, 0o700); os.chmod(d, 0o700)
        st = os.lstat(parent)
    except OSError as exc: return "父目录建不出来：%s" % exc, path, None
    if not stat.S_ISDIR(st.st_mode): return "父目录不是真目录：%s" % parent, path, None
    if st.st_uid != os.getuid(): return "父目录不是本用户的：%s" % parent, path, None
    if st.st_mode & 0o077: return "父目录对组或其他人开了权限（要 0700，/tmp 这种宽目录不行）：%s" % parent, path, None
    try: old = os.lstat(path)
    except OSError: return None, path, None
    if not stat.S_ISSOCK(old.st_mode): return "已经有一个不是 socket 的文件，不覆盖：%s" % path, path, None
    if old.st_uid != os.getuid(): return "已有的 socket 不是本用户的，不抢占：%s" % path, path, None
    probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    probe.settimeout(1.0)
    try: probe.connect(path); busy = True
    except OSError as exc: busy = exc.errno not in (errno.ECONNREFUSED, errno.ENOENT)
    finally: probe.close()
    if busy: return "这个 socket 上已经有人在听，不抢占：%s" % path, path, None
    return None, path, (old.st_dev, old.st_ino)

def cleanup_unix_socket(sock_path, *, expected_id=None, root=None):
    """只清自己那个 socket：lstat 核是 socket、本用户、(st_dev, st_ino) 对得上 expected_id。落在项目 _tmp/.factory 里走
    placing.guard_remove（在用的、看不清的留着），项目外的才自己 unlink。回删没删成。"""
    try: st = os.lstat(sock_path)
    except OSError: return True
    if not stat.S_ISSOCK(st.st_mode) or st.st_uid != os.getuid() or (expected_id is not None and (st.st_dev, st.st_ino) != tuple(expected_id)): return False
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import placing
    root = root or os.getcwd()
    if placing.guard_remove(root, sock_path)[0]: return True
    if placing.guard_path(root, sock_path, "copy")[0]: return False   # 在项目里但在用：留着
    try: os.unlink(sock_path); return True   # 项目外的：上面 lstat 已核过身份
    except OSError: return False

def _unix_conn(server, conn, hooks):
    """一条 UDS 连接：读它的文件对象、写 SocketProtoWriter；EOF、ycp/shutdown、写不出去都由 serve_stream 收工放开订阅。"""
    try: hooks["stream"](conn.makefile("rb"), SocketProtoWriter(conn), server, session=hooks["session"](wake=threading.Event()), shared=True)
    except OSError: pass
    finally: conn.close()

def serve_unix(server, sock_path, hooks):
    """每连接一条线程跑协议层的 serve_stream(shared=True)：共享 StateHub，握手各管各的；SIGINT/SIGTERM、atexit、finally 都清掉自己的 socket。"""
    err, path, stale = prepare_unix_path(sock_path)
    if err: sys.stderr.write("proto: %s\n" % err); return 2
    root, listener = os.getcwd(), socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    if stale is not None: cleanup_unix_socket(path, expected_id=stale, root=root)
    try:
        old = os.umask(0o177)
        try: listener.bind(path); os.chmod(path, 0o600)
        finally: os.umask(old)
        st = os.lstat(path); ident = (st.st_dev, st.st_ino)
        listener.listen(32); listener.settimeout(0.5)
    except OSError as exc:
        listener.close(); sys.stderr.write("proto: 绑不上 %s：%s\n" % (path, exc)); return 2
    atexit.register(cleanup_unix_socket, path, expected_id=ident, root=root)
    try:
        emit_listening(hooks["fd"], transport="unix", boot_id=server.boot_id, path=path)
        while not hooks["stop"].is_set():
            try: conn, _ = listener.accept()
            except socket.timeout: continue   # 没人来：回头看停机事件（停机事件靠主线程等，这里只是别睡死）
            except OSError: break
            threading.Thread(target=_unix_conn, args=(server, conn, hooks), daemon=True).start()
        return 0
    finally:
        listener.close(); cleanup_unix_socket(path, expected_id=ident, root=root)

def parse_loopback_bind(spec):
    """只认 127.0.0.1:<端口> 和 [::1]:<端口>，回 (host, port, family)；0.0.0.0、[::]、localhost、局域网地址都拒。"""
    m = re.fullmatch(r"(127\.0\.0\.1|\[::1\]):(\d{1,5})", spec.strip())
    if not m or int(m.group(2)) > 65535: raise ValueError("--http 只认 127.0.0.1:<端口> 或 [::1]:<端口>（只绑环回）：%s" % spec)
    return m.group(1).strip("[]"), int(m.group(2)), socket.AF_INET6 if m.group(1) == "[::1]" else socket.AF_INET

def _check_token(raw, where):
    token = (raw or "").strip()
    if not TOKEN_RE.fullmatch(token): raise ValueError("%s 里的令牌不合规：要 24 个以上没有空白的可打印 ASCII 字符" % where)
    return token

def _read_token_file(path, st):
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode): raise ValueError("令牌文件不能是软链接，得是普通文件：%s" % path)
    if st.st_uid != os.getuid(): raise ValueError("令牌文件不是本用户的：%s" % path)
    if st.st_mode & 0o077: raise ValueError("令牌文件要 0600（组和其他人不能读）：%s" % path)
    with open(path, encoding="utf-8") as f: return _check_token(f.read(), path)

def _check_token_parent(parent):
    """令牌文件的父目录：不在就逐级建 0700（os.makedirs 只给末级上 0700，中间那级跟着 umask 走），在的就核——真目录（不是软链接）、
    本用户的、组和其他人不能写（/tmp 这种带粘滞位的宽目录一样拒）。建完也再核一遍，中间被人换成宽目录的照样过不去。
    相对的先接在当前目录后面再往上找：相对路径逐级取 dirname 取到 "" 就不动了，lexists("") 又恒假，会原地打转挂死。"""
    try:
        # 不用 abspath：它按字面折叠「软链接/..」，和内核实际走到的、待会儿 lstat(parent) 查的那级对不上
        cur = parent if os.path.isabs(parent) else os.path.join(os.getcwd(), parent)
        missing = []
        while not os.path.lexists(cur):
            nxt = os.path.dirname(cur)
            if nxt == cur: break   # 到根还不存在：不往上追了，留给下面 mkdir 报错
            missing.append(cur); cur = nxt
        for d in reversed(missing): os.mkdir(d, 0o700); os.chmod(d, 0o700)
        st = os.lstat(parent)
    except OSError as exc: raise ValueError("令牌文件的父目录建不出来或看不清（%s）：%s" % (parent, exc))
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode): raise ValueError("令牌文件的父目录得是真目录，不能是软链接：%s" % parent)
    if st.st_uid != os.getuid(): raise ValueError("令牌文件的父目录不是本用户的：%s" % parent)
    if st.st_mode & 0o022: raise ValueError("令牌文件的父目录对组或其他人开了写权限（要 0700，/tmp 这种宽目录不行）：%s" % parent)

def resolve_http_token(opts, environ=os.environ):
    """令牌来源按优先级：--token-fd（读完立刻关）> 环境变量 YCP_PROTO_TOKEN > 令牌文件（缺省 <配置目录>/proto/http.token）。
    环境变量一进来就从 environ 里弹出去，子进程拿不到；文件已在就不能是软链接、要本用户、组和其他人没权限，不在就在 0700 目录里 O_EXCL 建 0600。
    父目录（只写裸文件名就是当前目录）已在的先核：真目录、本用户、组和其他人不能写，宽目录（含 /tmp）拒启。"""
    env = environ.pop("YCP_PROTO_TOKEN", None)
    if opts.get("token_fd") is not None:
        fd = int(opts["token_fd"])
        try:
            chunks = b"".join(iter(lambda: os.read(fd, 4096), b""))
        finally: os.close(fd)
        return _check_token(chunks.decode("utf-8", "replace"), "--token-fd")
    if env: return _check_token(env, "YCP_PROTO_TOKEN")
    path = opts["token_file"]
    parent = os.path.dirname(path) or "."   # 只写了裸文件名时父目录就是当前目录
    _check_token_parent(parent)
    try: st = os.lstat(path)
    except OSError: st = None
    if st is not None: return _read_token_file(path, st)
    try: fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError: return _read_token_file(path, os.lstat(path))
    token = secrets.token_urlsafe(32)
    try: os.write(fd, (token + "\n").encode("ascii"))
    finally: os.close(fd)
    return token

def _origin(value):
    """Origin 的规范形：小写的 scheme://host[:port]，不带路径、查询、片段、用户名；不合规抛 ValueError（"null" 和 "*" 都不合规）。"""
    u = urllib.parse.urlsplit(value.strip())
    if u.scheme not in ("http", "https") or not u.hostname or u.username or u.password or u.path or u.query or u.fragment:
        raise ValueError("不是合法的 Origin（要 scheme://host[:port]）：%s" % value)
    return "%s://%s" % (u.scheme, u.netloc.lower())

def normalize_allowed_origins(values):
    """--allow-origin 和 YCP_ALLOW_ORIGINS 合起来化成规范形、去重；* 和不合规的都抛 ValueError。"""
    out = []
    for v in values:
        o = _origin(v)
        if o not in out: out.append(o)
    return out

def _cursor(headers, query):
    """SSE 游标：Last-Event-ID 优先于 ?afterSeq=，两种都认 <seq> 和 <bootId>:<seq>；回 (订阅参数, 拒的原因)，拒的原因非空就是 400。"""
    raw = headers.get("Last-Event-ID") or (query.get("afterSeq") or [""])[0]
    boot, sep, tail = raw.rpartition(":")
    if not sep: boot, tail = "", raw
    if (sep and not tail.isdigit()) or (tail and not tail.isdigit()): return None, "游标不合规（要 <seq> 或 <bootId>:<seq>）：%s" % raw
    params = {"sinceSeq": int(tail)} if tail else {}
    b = boot or (query.get("bootId") or [None])[0]
    if b: params["bootId"] = b
    if query.get("types"): params["types"] = [t for t in query["types"][0].split(",") if t]
    return params, None

CODES = {401: -32000, 403: -32000, 404: -32601}
class _Handler(http.server.BaseHTTPRequestHandler):
    """每个请求先过 _gate（Host、Origin、Bearer 令牌），再分 OPTIONS、POST（/ 和 /rpc）、GET /events。"""
    protocol_version, timeout = "HTTP/1.1", 120   # 会话、令牌这些挂在 httpd 实例上（self.server.cfg），不放类属性：同进程起多个 serve_http 各用各的
    def log_message(self, *args): pass   # 访问日志会把路径和头写出去：一律不记
    def _send(self, status, body=b"", ctype="application/json", origin=None, extra=()):
        self.send_response(status)
        for k, v in (("Content-Type", ctype), ("Content-Length", str(len(body)))) + tuple(extra): self.send_header(k, v)
        if origin is not None: self.send_header("Access-Control-Allow-Origin", origin); self.send_header("Vary", "Origin")
        if status >= 400: self.send_header("Connection", "close"); self.close_connection = True   # 正文没读完就拒的，连接别再复用
        self.end_headers()
        if body: self.wfile.write(body)
        self.wfile.flush()
    def _error(self, status, message, **extra):
        self._send(status, json.dumps({"jsonrpc": "2.0", "id": None, "error": {"code": CODES.get(status, -32600), "message": message,
                                                                               "data": dict({"code": message}, **extra)}}).encode("utf-8"))
    def _gate(self, preflight=False):
        """Host 要精确对上绑定的环回权威（防 DNS Rebinding）；带了 Origin 就核白名单（null、没列的都挡）；不带 Origin 但
        Sec-Fetch-Site: cross-site 也挡；OPTIONS 以外还要 Bearer 令牌（hmac.compare_digest，?token= 不认）。过了回该回写的 ACAO
        （没带 Origin 是 None），没过自己把错发掉、回 False。"""
        c, origin = self.server.cfg, self.headers.get("Origin")
        if self.headers.get("Host") != c["authority"]: self._error(403, "INVALID_HOST"); return False
        acao = None
        if origin is not None:
            try: acao = origin if _origin(origin) in c["origins"] else None
            except ValueError: acao = None
            if acao is None: self._error(403, "ORIGIN_BLOCKED"); return False
        elif self.headers.get("Sec-Fetch-Site", "").lower() == "cross-site": self._error(403, "ORIGIN_BLOCKED"); return False
        if not preflight:
            auth = self.headers.get("Authorization") or ""
            if not auth.startswith("Bearer ") or not hmac.compare_digest(auth[7:].strip().encode("utf-8"), c["token"]):
                self._error(401, "AUTH_REQUIRED"); return False
        return acao
    def do_OPTIONS(self):
        acao = self._gate(preflight=True)
        if acao is False: return
        self._send(204, origin=acao, extra=(("Access-Control-Allow-Methods", "POST, OPTIONS"), ("Access-Control-Allow-Headers", "Authorization, Content-Type"), ("Access-Control-Max-Age", "600")))
    def do_POST(self):
        acao = self._gate()
        if acao is False: return
        if self.path.split("?", 1)[0] not in ("/", "/rpc"): self._error(404, "METHOD_NOT_FOUND"); return
        if (self.headers.get("Content-Type") or "").split(";")[0].strip().lower() != "application/json": self._error(415, "UNSUPPORTED_MEDIA_TYPE"); return
        if not (self.headers.get("Content-Length") or "").isdigit(): self._error(411, "LENGTH_REQUIRED"); return
        length = int(self.headers["Content-Length"])
        if length > MAX_FRAME: self._error(413, "FRAME_TOO_LARGE", maxBytes=MAX_FRAME); return   # 正文一个字节不读
        try: raw = self.rfile.read(length)
        except (OSError, ValueError): return
        c = self.server.cfg
        frames, close = c["rpc"](c["server"], raw, session=c["session"], inflight=c["inflight"], lock=c["lock"])
        try:
            try: notify = "id" not in json.loads(raw)   # 通知帧（没带 id）没有应答：204
            except (ValueError, TypeError): notify = False
            if notify or not frames: self._send(204, origin=acao); return
            body = b"".join((json.dumps(f, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8") for f in frames)
            self._send(200, body, "application/json" if len(frames) == 1 else "application/x-ndjson", acao)
        finally:
            if close: c["stop"].set()   # 响应写完并 flush 后才发停机信号，别让主线程提前收掉进程

    def do_GET(self):
        acao = self._gate()
        if acao is False: return
        url = urllib.parse.urlsplit(self.path)
        if url.path != "/events": self._error(404, "METHOD_NOT_FOUND"); return
        params, why = _cursor(self.headers, urllib.parse.parse_qs(url.query, keep_blank_values=True))
        if why: self._error(400, "INVALID_CURSOR", reason=why); return
        self._events(acao, params)
    def _sse(self, event, data, eid=None):
        self.wfile.write((("id: %d\n" % eid if eid is not None else "") + "event: %s\ndata: %s\n\n" % (event, json.dumps(data, ensure_ascii=False, separators=(",", ":")))).encode("utf-8")); self.wfile.flush()
    def _events(self, origin, params):
        """一条 SSE：总线锁里订阅切流（重放和实时之间不丢不重），先发 ready，过期、换 bootId、队列溢出发 resync_required，
        15 秒没事发 ping；断开（写不出去、停机）放开订阅。"""
        c = self.server.cfg; bus, wake = c["server"].bus, threading.Event()
        try: sub = bus.subscribe(params, wake=wake)
        except Exception as exc: self._error(400, "INVALID_PARAMS", reason=str(exc)); return
        sid = sub["subscriptionId"]
        try:
            self.send_response(200)
            for k, v in (("Content-Type", "text/event-stream"), ("Cache-Control", "no-store"), ("X-Accel-Buffering", "no")): self.send_header(k, v)
            if origin is not None: self.send_header("Access-Control-Allow-Origin", origin); self.send_header("Vary", "Origin")
            self.end_headers()
            self._sse("ycp/ready", {"bootId": bus.boot_id, "seq": sub["seq"]})
            if sub["resyncRequired"]: self._sse("ycp.stream.resync_required", {"reason": "cursor_expired", "sinceSeq": params.get("sinceSeq")})
            else: [self._sse("ycp/event", e, e["seq"]) for e in sub["events"]]
            while not c["stop"].is_set():
                if not wake.wait(SSE_IDLE_S): self.wfile.write(b": ping\n\n"); self.wfile.flush(); continue
                wake.clear()
                alive, frames = bus.drain_sub(sid)
                if not alive: break
                for f in frames:
                    if f.get("method") == "ycp/event": self._sse("ycp/event", f["params"], f["params"]["seq"])
                    else: self._sse("ycp.stream.resync_required", f["params"])
        except (OSError, ValueError): pass   # 客户端断开：放开订阅就走
        finally: bus.unsubscribe(sid)

class _Server(http.server.ThreadingHTTPServer):
    """只绑环回的线程池 HTTP 服务：不查反向 DNS（server_name 就是绑的地址）；客户端半路断开是常事，不打栈。"""
    daemon_threads = True
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.socket.getsockname()[:2]
    def handle_error(self, *args): pass

class _Server6(_Server):
    address_family = socket.AF_INET6
    def server_bind(self):
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)   # 只收 ::1，不和 IPv4 的 127.0.0.1 混
        _Server.server_bind(self)

def serve_http(server, opts, hooks):
    """起 HTTP+SSE：令牌先就绪，再 bind+listen，再往原 fd 1 发 ycp/listening；主机线程等停机事件，来了才关监听。
    HTTP 各连接共用一个会话（带令牌的就是同一个调用方，连接池归客户端管，它看不见），在途请求表也共用，别的连接能取消。"""
    try: token = resolve_http_token(opts).encode("ascii")
    except (OSError, ValueError) as exc: sys.stderr.write("proto: 令牌不合规：%s\n" % exc); return 2
    try: httpd = (_Server6 if opts["bind"][2] == socket.AF_INET6 else _Server)((opts["bind"][0], opts["bind"][1]), _Handler)
    except OSError as exc: sys.stderr.write("proto: 绑不上 %s：%s\n" % (opts["bind"][0], exc)); return 2
    host, port = httpd.server_name, httpd.server_port
    httpd.cfg = {"server": server, "session": hooks["session"](), "inflight": {}, "lock": threading.Lock(), "token": token,   # 挂在这个实例上，不写共享的 _Handler 类属性
                                     "rpc": hooks["rpc"], "stop": hooks["stop"], "authority": ("[%s]:%d" % (host, port)) if ":" in host else ("%s:%d" % (host, port)),
                                     "origins": opts["origins"] + ["%s://%s:%d" % (s, h, port) for s in ("http", "https") for h in ("127.0.0.1", "[::1]")]}
    threading.Thread(target=httpd.serve_forever, kwargs={"poll_interval": 0.2}, daemon=True).start()
    try:
        emit_listening(hooks["fd"], transport="http", boot_id=server.boot_id, host=host, port=port)
        hooks["stop"].wait()
        return 0
    finally:
        httpd.shutdown(); httpd.server_close()

def serve(server, opts, hooks):
    """proto.main 的多连接入口。hooks 是协议层交进来的：stream=serve_stream、rpc=execute_rpc_message、session=Session、fd=原 fd 1、stop=停机事件。"""
    return serve_unix(server, opts["unix"], hooks) if opts["transport"] == "unix" else serve_http(server, opts, hooks)
