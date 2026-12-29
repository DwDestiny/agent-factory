#!/usr/bin/env python3
# 工人 API 转发：在沙箱外读密钥文件，给请求补认证；线路按配置轮着用。密钥不写进命令行、日志或沙箱。
import argparse, importlib.util, json, http.client, os, re, signal, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

def _load_classify():
    # 日期/关键词解析的单一真源在 engine-classify.py（同目录、文件名带连字符，用 importlib 加载）
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "engine-classify.py")
    spec = importlib.util.spec_from_file_location("engine_classify", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod

_CLF = _load_classify()
LONG_QUOTA_KEYWORDS = _CLF.LONG_QUOTA_KEYWORDS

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

def reset_from(headers, body=b""):
    now = int(time.time())
    h = {}
    for k, v in (headers or {}).items():
        h[str(k).lower()] = v
    sec = 0; reset = 0
    # retry-after header
    ra = h.get("retry-after")
    if ra is not None:
        ra = str(ra).strip()
        if re.fullmatch(r"\d+", ra):
            s2 = int(ra); 
            if s2 > 0:
                sec = s2; reset = now + s2
    # x-ratelimit-reset header
    for name in ("x-ratelimit-reset", "x-rate-limit-reset"):
        v = h.get(name)
        if v is not None:
            v = str(v).strip()
            if re.fullmatch(r"\d+", v):
                t = int(v)
                if t > 10**9:
                    if reset == 0 or t < reset:
                        reset = t; sec = max(0, t - now)
                else:
                    if sec == 0:
                        sec = t; reset = now + t
    # body text
    try:
        body_text = body.decode("utf-8", "replace") if isinstance(body, (bytes, bytearray)) else str(body or "")
    except Exception:
        body_text = ""
    body_text = body_text[:4096]
    s2, r2 = _CLF.reset_from_text(body_text + "\n" + " ".join("%s: %s" % (k, v) for k, v in h.items()), now)
    if r2 > now and (reset == 0 or r2 < reset):
        reset = r2; sec = r2 - now
    if sec > 0 and reset <= now:
        reset = now + sec
    if sec == 0 and reset > now:
        sec = reset - now
    return sec, reset

def is_billing_fault(status, body_text):
    if status == 402:
        return True
    low = (body_text or "").lower()
    return any(k in low for k in ("wallet_required", "billing_error", "payment_required", "insufficient_balance"))

def is_long_quota(status, body_text):
    if status != 429:
        return False
    low = (body_text or "").lower()
    return any(k in low for k in LONG_QUOTA_KEYWORDS)

def write_state(path, data):
    if not path: return
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f: json.dump(data, f, ensure_ascii=False)
    os.replace(tmp, path)

def clear_state(path):
    # 有线路正常回应了：之前记下的耗尽不再成立，撤掉这份状态
    if not path: return
    try: os.unlink(path)
    except OSError: pass

class Relay:
    def __init__(self, cfg, lines, log_path, state_path):
        self.cfg, self.lines, self.log_path, self.state_path = cfg, lines, log_path, state_path
        self.lock = threading.Lock()
        self.pos = 0
        self.models = [x.strip() for x in (cfg.get("models") or "").split(",") if x.strip()]
        # 按线路记长窗口耗尽：until 是恢复时刻（上游没给就一直是 inf，本趟不再用这条线），resp 是那次的 429 回应
        self.exhausted = {}
    def next_line(self):
        with self.lock:
            x = self.lines[self.pos % len(self.lines)]; self.pos += 1
            return x
    def is_exhausted(self, name, now):
        with self.lock:
            e = self.exhausted.get(name)
            return bool(e) and e["until"] > now
    def mark_exhausted(self, line, rec, resp, now):
        with self.lock:
            self.exhausted[line["name"]] = {"until": rec["reset"] if rec["reset"] > now else float("inf"), "rec": rec, "resp": resp}
    def earliest_exhausted(self):
        # 线路全耗尽时拿哪条回：恢复时刻最早的那条（它一恢复这家就能接着干）；都没给时刻就是最后记的那条
        with self.lock:
            es = list(self.exhausted.values())
        known = [e for e in es if e["rec"]["reset"] > 0]
        return (min(known, key=lambda e: e["rec"]["reset"]) if known else es[-1])
    def exhausted_recs(self):
        with self.lock:
            return [e["rec"] for e in self.exhausted.values()]
    def write_verdict(self, recs, now):
        # 被试线路全是 402/429 时合出一道状态：只要有一条只是普通短限流（rate），就不拿别条的长窗口重置把整家连坐冷掉，
        # 取短限流线路里最早的恢复时刻/最短 retry_after（没给按 60 秒）；全是长窗口耗尽才写 quota，reset 取最早恢复时刻，
        # 都解析不出记 0，由启动脚本按 ENGINE_COOLDOWN_SECONDS 兜底。
        rates = [r for r in recs if r.get("kind") == "rate"]
        quotas = [r for r in recs if r.get("kind") == "quota"]
        billings = [r for r in recs if r.get("kind") == "billing"]
        if rates:
            future = [r["reset"] for r in rates if r["reset"] > now]
            if future:
                reset = min(future); sec = reset - now
            else:
                secs = [r["retry_after"] for r in rates if r["retry_after"] > 0]
                sec = min(secs) if secs else 60
                reset = now + sec
            write_state(self.state_path, {"kind": "rate", "retry_after": sec, "reset": reset, "reason": "限流"})
            return
        future = [r["reset"] for r in quotas if r["reset"] > now]
        reset = min(future) if future else 0
        if quotas:
            write_state(self.state_path, {"kind": "quota", "retry_after": (reset - now) if reset else 0,
                                          "reset": reset, "reason": "额度用完"})
            return
        if billings:
            write_state(self.state_path, {"kind": "billing", "retry_after": 0, "reset": 0,
                                          "reason": "付费钱包余额不足或需绑定钱包（HTTP 402），非免费日额度"})
            return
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
            now = int(time.time())
            live = [x for x in relay.lines if not relay.is_exhausted(x["name"], now)]
            if not live:
                # 线路全耗尽：就地回缓存的那次 429，一个上游请求都不发
                e = relay.earliest_exhausted()
                relay.log("all lines exhausted: cached line=%s" % e["rec"]["line"])
                relay.write_verdict(relay.exhausted_recs(), now)
                self.send_result(*e["resp"])
                return
            attempts = []
            last = None
            seen = set()
            while len(seen) < len(relay.lines):
                line = relay.next_line()
                if id(line) in seen: continue
                seen.add(id(line))
                if relay.is_exhausted(line["name"], now): continue   # 本趟已耗尽的线路不再打上游
                try:
                    status, hs, data = relay.forward_once(line, self.command, self.path, body, headers)
                except Exception as e:   # 网络错换下一条；错误原因不带密钥，类型和一行说明足够
                    relay.log("line=%s error=%s" % (line["name"], type(e).__name__))
                    continue
                last = (line, status, hs, data)
                body_text = data[:4096].decode("utf-8", "replace")
                hd = dict((k.lower(), v) for k, v in hs)
                long_q = is_long_quota(status, body_text)
                billing = is_billing_fault(status, body_text)
                kind_line = "billing" if billing else ("quota" if long_q else "rate")
                sec, reset = reset_from(hd, data)
                rec = {"line": line["name"], "status": status, "retry_after": sec, "reset": reset, "kind": kind_line, "long": long_q}
                attempts.append(rec)
                relay.log("line=%s status=%s kind=%s reset=%s" % (line["name"], status, kind_line, reset))
                if status not in (402, 429):
                    clear_state(relay.state_path)
                    self.send_result(status, hs, data)
                    return
                if kind_line == "quota": relay.mark_exhausted(line, rec, (status, hs, data), now)
            if last is None:
                write_state(relay.state_path, {"kind": "rate", "retry_after": 30, "reset": 0, "reason": "所有线路都连不上"})
                self.send_result(502, [("Content-Type", "text/plain; charset=utf-8")], b"all upstream lines failed")
                return
            relay.write_verdict(attempts, now)
            line, status, hs, data = last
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
