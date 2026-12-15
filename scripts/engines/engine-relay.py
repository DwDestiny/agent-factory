#!/usr/bin/env python3
# 工人 API 转发：在沙箱外读密钥文件，给请求补认证；线路按配置轮着用。密钥不写进命令行、日志或沙箱。
import argparse, json, http.client, os, re, signal, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

HOP = {"connection", "keep-alive", "proxy-authenticate", "proxy-authorization", "te", "trailer", "transfer-encoding", "upgrade", "host", "content-length", "authorization", "x-api-key"}

def read_spec(path):
    cfg = {"auth_header": "Authorization", "auth_prefix": "Bearer ", "models": "", "state": ""}
    lines = []
    for raw in open(path, encoding="utf-8").read().splitlines():
        parts = raw.split("\t")
        if not parts or not parts[0]: continue
        if parts[0] == "line" and len(parts) >= 4:
            lines.append({"name": parts[1], "base": parts[2], "key_file": parts[3]})
        elif len(parts) >= 2:
            cfg[parts[0]] = "\t".join(parts[1:])
    if not lines: raise ValueError("没有线路")
    return cfg, lines

def key_of(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"): return line
    raise ValueError("密钥文件是空的")

def join_url(base, path):
    b = urlsplit(base)
    prefix = b.path.rstrip("/")
    suffix = path if path.startswith("/") else "/" + path
    if prefix and suffix.startswith(prefix + "/"):
        full = suffix
    else:
        full = prefix + suffix
    return b.scheme, b.netloc, full

def reset_from(headers):
    ra = headers.get("retry-after") or headers.get("Retry-After")
    if ra and re.fullmatch(r"\d+", ra.strip()): return int(ra.strip()), 0
    for name in ("x-ratelimit-reset", "x-rate-limit-reset"):
        v = headers.get(name) or headers.get(name.title())
        if v and re.fullmatch(r"\d+", v.strip()):
            t = int(v.strip())
            return max(0, t - int(time.time())), t
    return 0, 0

def write_state(path, data):
    if not path: return
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f: json.dump(data, f, ensure_ascii=False)
    os.replace(tmp, path)

class Relay:
    def __init__(self, cfg, lines, log_path, state_path):
        self.cfg, self.lines, self.log_path, self.state_path = cfg, lines, log_path, state_path
        self.lock = threading.Lock()
        self.pos = 0
        self.models = [x.strip() for x in (cfg.get("models") or "").split(",") if x.strip()]
    def next_line(self):
        with self.lock:
            x = self.lines[self.pos % len(self.lines)]; self.pos += 1
            return x
    def log(self, msg):
        line = "%s %s\n" % (time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), msg)
        with self.lock:
            with open(self.log_path, "a", encoding="utf-8") as f: f.write(line)
    def model_ok(self, body, headers):
        if not self.models or not body: return True, ""
        ctype = headers.get("content-type", "")
        stripped = body.lstrip()
        if "json" not in ctype and not stripped.startswith(b"{"): return True, ""
        try: obj = json.loads(body.decode("utf-8"))
        except (UnicodeDecodeError, ValueError): return True, ""
        if not isinstance(obj, dict) or "model" not in obj: return True, ""
        model = str(obj.get("model") or "")
        return model in self.models, model
    def forward_once(self, line, method, path, body, headers):
        scheme, netloc, full = join_url(line["base"], path)
        conncls = http.client.HTTPSConnection if scheme == "https" else http.client.HTTPConnection
        conn = conncls(netloc, timeout=120)
        out = {}
        for k, v in headers.items():
            lk = k.lower()
            if lk not in HOP: out[k] = v
        key = key_of(line["key_file"])
        h = self.cfg.get("auth_header") or "Authorization"
        out[h] = (self.cfg.get("auth_prefix") or "") + key
        conn.request(method, full, body=body, headers=out)
        res = conn.getresponse()
        data = res.read()
        hs = list(res.getheaders())
        conn.close()
        return res.status, hs, data

def make_handler(relay):
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        def log_message(self, fmt, *args): return
        def do_GET(self): self.handle_all()
        def do_POST(self): self.handle_all()
        def do_PUT(self): self.handle_all()
        def do_DELETE(self): self.handle_all()
        def do_PATCH(self): self.handle_all()
        def send_result(self, status, headers, body):
            self.send_response(status)
            skip = HOP | {"content-length"}
            for k, v in headers:
                if k.lower() not in skip: self.send_header(k, v)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if body: self.wfile.write(body)
        def handle_all(self):
            try: n = int(self.headers.get("Content-Length") or 0)
            except ValueError: n = 0
            body = self.rfile.read(n) if n else b""
            headers = {k: v for k, v in self.headers.items()}
            ok, model = relay.model_ok(body, headers)
            if not ok:
                msg = ("model %s is not in the configured allowlist" % model).encode("utf-8")
                relay.log("rejected model=%s path=%s" % (model, self.path.split("?", 1)[0]))
                self.send_result(403, [("Content-Type", "text/plain; charset=utf-8")], msg)
                return
            attempts = []
            last = None
            for _ in relay.lines:
                line = relay.next_line()
                try:
                    status, hs, data = relay.forward_once(line, self.command, self.path, body, headers)
                except Exception as e:   # 网络错换下一条；错误原因不带密钥，类型和一行说明足够
                    relay.log("line=%s error=%s" % (line["name"], type(e).__name__))
                    continue
                last = (line, status, hs, data)
                relay.log("line=%s status=%s path=%s" % (line["name"], status, self.path.split("?", 1)[0]))
                if status not in (402, 429):
                    self.send_result(status, hs, data)
                    return
                sec, reset = reset_from(dict((k.lower(), v) for k, v in hs))
                attempts.append({"line": line["name"], "status": status, "retry_after": sec, "reset": reset})
            if last is None:
                write_state(relay.state_path, {"kind": "rate", "retry_after": 30, "reset": 0, "reason": "所有线路都连不上"})
                self.send_result(502, [("Content-Type", "text/plain; charset=utf-8")], b"all upstream lines failed")
                return
            line, status, hs, data = last
            sec = max([x["retry_after"] for x in attempts] or [0])
            reset = max([x["reset"] for x in attempts] or [0])
            kind = "quota" if status == 402 else "rate"
            write_state(relay.state_path, {"kind": kind, "retry_after": sec or 60, "reset": reset, "reason": "额度用完" if kind == "quota" else "限流"})
            self.send_result(status, hs, data)
    return H

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--spec", required=True); ap.add_argument("--port-file", required=True); ap.add_argument("--pid-file", required=True)
    ap.add_argument("--log", required=True); ap.add_argument("--state", required=True)
    a = ap.parse_args()
    try: cfg, lines = read_spec(a.spec)
    except Exception as e:
        print("转发配置读不了：%s" % e, file=sys.stderr); return 2
    relay = Relay(cfg, lines, a.log, a.state)
    srv = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(relay))
    port = srv.server_address[1]
    for path, text in ((a.port_file, str(port) + "\n"), (a.pid_file, str(os.getpid()) + "\n")):
        with open(path, "w", encoding="utf-8") as f: f.write(text)
    def stop(*_): threading.Thread(target=srv.shutdown, daemon=True).start()
    signal.signal(signal.SIGTERM, stop); signal.signal(signal.SIGINT, stop)
    try: srv.serve_forever(poll_interval=0.2)
    finally: srv.server_close()
    return 0
if __name__ == "__main__": sys.exit(main())
