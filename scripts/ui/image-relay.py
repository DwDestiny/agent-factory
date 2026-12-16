#!/usr/bin/env python3
# 沙箱外的生图转发进程：只听本机回环、认当次令牌，密钥只从本机配置文件读。
import base64
import hmac
import json
import os
import re
import secrets
import socketserver
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CFG_ENV = "FAC_IMAGE_ENV"
UPSTREAM_KEYS = ("UPSTREAM", "BASE_URL", "IMAGE_UPSTREAM", "FAC_IMAGE_UPSTREAM", "FAC_IMG_UPSTREAM")
KEY_FILE_KEYS = ("KEY_FILE", "IMAGE_KEY_FILE", "FAC_IMAGE_KEY_FILE", "FAC_IMG_KEY_FILE")
MODEL_KEYS = ("MODELS", "IMAGE_MODELS", "FAC_IMAGE_MODELS", "FAC_IMG_MODELS", "MODEL", "IMAGE_MODEL", "FAC_IMAGE_MODEL", "FAC_IMG_MODEL")
SOFT_KEYS = ("SOFT_LIMIT", "FAC_IMAGE_SOFT_LIMIT", "IMAGE_SOFT_LIMIT", "PER_JOB")
HARD_KEYS = ("HARD_LIMIT", "FAC_IMAGE_HARD_LIMIT", "IMAGE_HARD_LIMIT", "MAX_PER_JOB")
TIMEOUT_KEYS = ("TIMEOUT", "FAC_IMAGE_TIMEOUT", "IMAGE_TIMEOUT")
GEN_PATHS = ("/gen", "/v1/images/generations")
EDIT_PATHS = ("/edit", "/v1/images/edits")

PATH_RE = re.compile(r"(?<![\w:/])(?:~/[^\s，。；;]+|/(?:home|Users|tmp|var|etc|opt|Volumes|private|mnt|media|srv|data|root)(?:/[^\s，。；;]*)?|/(?:[A-Za-z0-9._-]+/)+[A-Za-z0-9._-]*|[A-Za-z]:\\[^\s，。；;]+)")
EMAIL_RE = re.compile(r"(?<![\w.+-])[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}(?![\w.-])")
SECRET_RES = tuple(re.compile(x) for x in (
    r"(?i)\b(?:sk|pk)[-_](?:live|test)?[-_]?[A-Za-z0-9_-]{12,}",
    r"\bAKIA[0-9A-Z]{16}\b",
    r"\bAIza[0-9A-Za-z_-]{20,}",
    r"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}",
    r"\bgithub_pat_[A-Za-z0-9_]{20,}",
    r"\bxox[baprs]-[A-Za-z0-9-]{10,}",
    r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----",
    r"(?i)\b(?:api[_-]?key|access[_-]?token|secret|token|password)\s*[:=]\s*['\"]?[A-Za-z0-9_./+\-]{8,}",
    r"(?<![A-Za-z0-9_+/=-])[A-Za-z0-9+/]{32,}={0,2}(?![A-Za-z0-9_+/=-])",
    r"(?<![0-9a-fA-F])[0-9a-fA-F]{40,}(?![0-9a-fA-F])",
))


def prompt_problem(text):
    """提示词里的三类不许进上游：本机路径、邮箱、像密钥的串。返回类别名，干净返回空串。"""
    if PATH_RE.search(text or ""):
        return "本机路径"
    if EMAIL_RE.search(text or ""):
        return "邮箱"
    if any(r.search(text or "") for r in SECRET_RES):
        return "像密钥的串"
    return ""


def env_path():
    if os.environ.get(CFG_ENV):
        return os.environ[CFG_ENV]
    base = os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "factory")
    return os.path.join(base, "image.env")


def parse_env_file(path):
    """按文本读 KEY=VALUE，不当 shell 执行；# 开头的行是注释，值可用一层引号。"""
    out = {}
    try:
        with open(path, encoding="utf-8") as f:
            for raw in f:
                line = raw.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k, v = k.strip(), v.strip()
                if len(v) >= 2 and v[0] == v[-1] and v[0] in ("'", '"'):
                    v = v[1:-1]
                if re.fullmatch(r"[A-Za-z0-9_]+", k):
                    out[k] = v
    except (OSError, UnicodeDecodeError):
        pass
    return out


def pick(data, names, default=""):
    for k in names:
        if (data.get(k) or "").strip():
            return data[k].strip()
    return default


def positive_int(text, default):
    try:
        n = int(str(text).strip())
    except (TypeError, ValueError):
        return default
    return n if n > 0 else default


def load_config():
    """配置不齐或密钥文件读不到都当这台机器没有生图；密钥只进内存，不进日志、参数和错误。"""
    path = env_path()
    if not os.path.isfile(path):
        return None
    data = parse_env_file(path)
    upstream = pick(data, UPSTREAM_KEYS).rstrip("/")
    key_file = pick(data, KEY_FILE_KEYS)
    models = [x for x in re.split(r"[,，\s]+", pick(data, MODEL_KEYS)) if x]
    if not upstream or not key_file or not models or not upstream.startswith(("http://", "https://")):
        return None
    key_file = os.path.expanduser(key_file)
    if not os.path.isabs(key_file):
        key_file = os.path.join(os.path.dirname(path), key_file)
    try:
        with open(key_file, "rb") as f:
            key = f.read().strip()
    except OSError:
        return None
    if not key:
        return None
    soft = positive_int(pick(data, SOFT_KEYS), 12)
    hard = positive_int(pick(data, HARD_KEYS), soft * 3)
    timeout = positive_int(pick(data, TIMEOUT_KEYS), 120)
    return {"upstream": upstream, "key": key, "models": models, "soft": soft, "hard": hard, "timeout_s": timeout}


def scrub(text, key):
    """上游错误原样回带前先把密钥抹掉；Bearer 后面的串也不许露。"""
    s = (text or "").decode("utf-8", "replace") if isinstance(text, bytes) else str(text or "")
    try:
        k = key.decode("utf-8") if isinstance(key, bytes) else str(key)
        if k:
            s = s.replace(k, "[密钥]").replace(urllib.parse.quote(k, safe=""), "[密钥]")
    except (UnicodeDecodeError, TypeError):
        pass
    return re.sub(r"(?i)(Bearer\s+)[^\s,;]+", r"\1[密钥]", s)


def endpoint(base, path):
    """UPSTREAM 写主机根或 /v1 都行；生图、改图的固定路径只在这里拼。"""
    b = base.rstrip("/")
    suffix = path[len("/v1"):] if b.endswith("/v1") and path.startswith("/v1") else path
    if not b.endswith("/v1") and not path.startswith("/v1"):
        suffix = "/v1" + path
    return b + suffix


class RateLimited(Exception):
    def __init__(self, retry_after=0, message="上游限流"):
        super().__init__(message)
        self.retry_after = retry_after
        self.message = message


class UpstreamFailed(Exception):
    pass


def http_open(req, timeout, key):
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.headers, r.read()
    except urllib.error.HTTPError as e:
        try:
            body = e.read()
        except OSError:
            body = b""
        return e.code, e.headers, body
    except (OSError, urllib.error.URLError, TimeoutError):
        raise UpstreamFailed("上游连不上或超时")


def retry_after(headers):
    raw = ""
    try:
        raw = headers.get("Retry-After", "")
    except AttributeError:
        pass
    try:
        return max(0.0, float(raw))
    except (TypeError, ValueError):
        return 0.0


def multipart(fields, files):
    """只用标准库拼 multipart/form-data。files 是 (字段名, 文件名, 类型, 字节)。"""
    boundary = "facimg" + secrets.token_hex(12)
    chunks = []
    for name, value in fields:
        chunks.append(("--" + boundary + "\r\nContent-Disposition: form-data; name=\"{}\"\r\n\r\n{}\r\n".format(name, value)).encode("utf-8"))
    for name, filename, ctype, data in files:
        head = "--{}\r\nContent-Disposition: form-data; name=\"{}\"; filename=\"{}\"\r\nContent-Type: {}\r\n\r\n".format(boundary, name, filename, ctype)
        chunks.extend((head.encode("utf-8"), data, b"\r\n"))
    chunks.append(("--" + boundary + "--\r\n").encode("ascii"))
    return b"".join(chunks), boundary


def parse_image_response(status, headers, body, conf):
    ctype = ""
    try:
        ctype = (headers.get_content_type() or "").lower()
    except AttributeError:
        pass
    if ctype.startswith("image/") and body:
        return body
    try:
        data = json.loads(body.decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        raise UpstreamFailed("上游回了看不懂的结果")
    rows = data.get("data") if isinstance(data, dict) else None
    first = rows[0] if isinstance(rows, list) and rows else {}
    if first.get("b64_json"):
        try:
            return base64.b64decode(first["b64_json"], validate=True)
        except (ValueError, TypeError):
            raise UpstreamFailed("上游回的图像数据解不开")
    url = (first.get("url") or data.get("url")) if isinstance(data, dict) else ""
    if url:
        url = urllib.parse.urljoin(conf["upstream"] + "/", url)   # 上游回相对地址也接得住；多半自带签名，不把密钥转给它
        req = urllib.request.Request(url)
        st, _h, blob = http_open(req, conf["timeout_s"], conf["key"])
        if 200 <= st < 300 and blob:
            return blob
    raise UpstreamFailed("上游结果里没有图像")


def upstream_image(conf, action, prompt, size, model, refs):
    auth = conf["key"].decode("utf-8", "replace")
    if not auth.lower().startswith("bearer "):
        auth = "Bearer " + auth
    if action == "gen":
        payload = json.dumps({"model": model, "prompt": prompt, "size": size, "n": 1}, ensure_ascii=False).encode("utf-8")
        req = urllib.request.Request(endpoint(conf["upstream"], "/v1/images/generations"), data=payload,
                                     headers={"Content-Type": "application/json", "Authorization": auth}, method="POST")
    else:
        files = []
        for i, item in enumerate(refs):
            field = "image" if len(refs) == 1 else "image[]"
            files.append((field, item.get("name") or "ref{}.png".format(i + 1), item.get("type") or "image/png", item.get("bytes") or b""))
        body, boundary = multipart((("model", model), ("prompt", prompt), ("size", size)), files)
        req = urllib.request.Request(endpoint(conf["upstream"], "/v1/images/edits"), data=body,
                                     headers={"Content-Type": "multipart/form-data; boundary=" + boundary, "Authorization": auth}, method="POST")
    status, headers, body = http_open(req, conf["timeout_s"], conf["key"])
    if status == 429:
        raise RateLimited(retry_after(headers), "上游限流")
    if not (200 <= status < 300):
        detail = scrub(body[:1000], conf["key"]).strip().replace("\n", " ")
        raise UpstreamFailed("上游拒绝（HTTP {}）{}".format(status, ("：" + detail) if detail else ""))
    return parse_image_response(status, headers, body, conf)


def ledger_rows(path):
    rows = []
    if not path:
        return rows
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if isinstance(row, dict) and row.get("hash"):
                    rows.append(row)
    except OSError:
        pass
    return rows


def append_ledger(path, row):
    if not path:
        return
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a", encoding="utf-8") as f:
            f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    except OSError:
        pass


def valid_size(size):
    return bool(re.fullmatch(r"(?:auto|\d{2,5}x\d{2,5})", size or ""))


class LoopbackThreadingHTTPServer(ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name = "127.0.0.1"
        self.server_port = self.server_address[1]


class Handler(BaseHTTPRequestHandler):
    server_version = "fac-image-relay/1"
    protocol_version = "HTTP/1.0"

    def log_message(self, fmt, *args):
        return

    def address_string(self):
        return self.client_address[0]

    def send_json(self, status, obj, extra_headers=None):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        for k, v in (extra_headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_GET(self):
        self.send_json(404, {"error": "只放行生图和改图请求"})

    do_PUT = do_DELETE = do_PATCH = do_GET

    def do_POST(self):
        conf = self.server.conf
        supplied = self.headers.get("X-FAC-IMG-TOKEN", "")
        auth = self.headers.get("Authorization", "")
        if auth.lower().startswith("bearer "):
            supplied = auth[7:].strip()
        if not hmac.compare_digest(supplied, self.server.token):
            self.send_json(401, {"error": "令牌不对"})
            return
        if self.path in GEN_PATHS:
            action = "gen"
        elif self.path in EDIT_PATHS:
            action = "edit"
        else:
            self.send_json(404, {"error": "只放行生图和改图请求"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length <= 0 or length > 80 * 1024 * 1024:
            self.send_json(400, {"error": "请求体大小不对"})
            return
        try:
            payload = json.loads(self.rfile.read(length).decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            self.send_json(400, {"error": "请求不是有效的 JSON"})
            return
        if not isinstance(payload, dict):
            self.send_json(400, {"error": "请求不是有效的 JSON 对象"})
            return
        prompt = str(payload.get("prompt") or "")
        problem = prompt_problem(prompt)
        if problem:
            self.send_json(400, {"error": "提示词不许带" + problem})
            return
        if not prompt.strip():
            self.send_json(400, {"error": "提示词是空的"})
            return
        model = str(payload.get("model") or conf["models"][0])
        if model not in conf["models"]:
            self.send_json(403, {"error": "型号不在配置里"})
            return
        size = str(payload.get("size") or "1024x1024")
        if not valid_size(size):
            self.send_json(400, {"error": "尺寸写法不对"})
            return
        refs = []
        if action == "edit":
            rawrefs = payload.get("refs")
            if not isinstance(rawrefs, list) or not rawrefs:
                self.send_json(400, {"error": "改图要带参考图"})
                return
            if len(rawrefs) > 8:
                self.send_json(400, {"error": "一次最多 8 张参考图"})
                return
            for item in rawrefs:
                try:
                    blob = base64.b64decode(str((item or {}).get("b64") or ""), validate=True)
                except (ValueError, TypeError):
                    blob = b""
                if not blob or len(blob) > 30 * 1024 * 1024:
                    self.send_json(400, {"error": "参考图数据不对"})
                    return
                refs.append({"bytes": blob, "name": str((item or {}).get("name") or "ref.png")[:120], "type": str((item or {}).get("type") or "image/png")[:80]})
        elif payload.get("refs"):
            self.send_json(400, {"error": "生图不带参考图；要改图用 edit"})
            return

        ledger = self.server.ledger
        with self.server.lock:
            count = len(ledger_rows(ledger)) + self.server.memory_count
            if count >= conf["hard"]:
                self.send_json(403, {"error": "这件活生图已到硬上限 {} 张，不再放行".format(conf["hard"])})
                return
        started = time.monotonic()
        try:
            blob = upstream_image(conf, action, prompt, size, model, refs)
        except RateLimited as e:
            headers = {"Retry-After": str(int(e.retry_after)) if e.retry_after == int(e.retry_after) else str(e.retry_after)}
            self.send_json(429, {"error": e.message, "retry_after": e.retry_after}, headers)
            return
        except UpstreamFailed as e:
            self.send_json(502, {"error": scrub(str(e), conf["key"])})
            return
        elapsed = time.monotonic() - started
        digest = sha256(blob).hexdigest()
        purpose = str(payload.get("purpose") or action)
        with self.server.lock:
            count = len(ledger_rows(ledger)) + self.server.memory_count + 1
            over = count > conf["soft"]
            row = {"t": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "purpose": purpose, "action": action,
                   "prompt": prompt, "model": model, "size": size, "hash": digest, "sha256": digest, "use": purpose, "duration_s": round(elapsed, 3),
                   "count": count, "over_soft": over}
            append_ledger(ledger, row)
            if not ledger:
                self.server.memory_count += 1
        warning = ""
        if over:
            warning = "这件活已生 {} 张，超过软额度 {} 张；报告里写理由".format(count, conf["soft"])
        self.send_json(200, {"ok": True, "image_b64": base64.b64encode(blob).decode("ascii"), "model": model, "size": size,
                             "sha256": digest, "duration_s": round(elapsed, 3), "count": count,
                             "soft_limit": conf["soft"], "hard_limit": conf["hard"], "over_soft": over, "warning": warning})


def watch_stdin():
    """父进程把标准输入这一头关上就走：不留没人管的转发进程。"""
    while True:
        try:
            data = os.read(0, 1)
        except OSError:
            data = b""
        if not data:
            os._exit(0)


def main():
    conf = load_config()
    if not conf:
        print("这台机器没有生图", flush=True)
        return 0
    token = os.environ.get("FAC_IMG_TOKEN") or secrets.token_urlsafe(24)
    try:
        server = LoopbackThreadingHTTPServer(("127.0.0.1", 0), Handler)
    except OSError:
        print("生图转发起不来：本机回环端口被占用或不可用", file=sys.stderr, flush=True)
        return 1
    server.conf = conf
    server.token = token
    server.ledger = os.environ.get("FAC_IMG_LEDGER", "")
    server.lock = threading.Lock()
    server.memory_count = 0
    print("FAC_IMG_URL=http://127.0.0.1:{}".format(server.server_address[1]), flush=True)
    if not os.environ.get("FAC_IMG_TOKEN"):
        print("FAC_IMG_TOKEN=" + token, flush=True)
    print("FAC_IMG_READY=1", flush=True)
    threading.Thread(target=watch_stdin, daemon=True).start()
    try:
        server.serve_forever(poll_interval=0.2)
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
