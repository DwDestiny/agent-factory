#!/usr/bin/env python3
# 工人在沙箱里用的小客户端：一次生一张或改一张图，并自动登记来源表。
import argparse
import base64
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from hashlib import sha256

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
    """提示词里的三类不许给上游：本机路径、邮箱、像密钥的串。返回类别名，干净返回空串。"""
    if PATH_RE.search(text or ""):
        return "本机路径"
    if EMAIL_RE.search(text or ""):
        return "邮箱"
    if any(r.search(text or "") for r in SECRET_RES):
        return "像密钥的串"
    return ""


def fail(message, rc=1):
    print("生图失败：" + message, file=sys.stderr)
    return rc


def read_error(body):
    try:
        data = json.loads(body.decode("utf-8"))
        return str(data.get("error") or "请求被拒")
    except (ValueError, UnicodeDecodeError, AttributeError):
        return "请求被拒"


def post_json(url, token, payload, timeout=180):
    req = urllib.request.Request(url, data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
                                 headers={"Content-Type": "application/json", "Authorization": "Bearer " + token}, method="POST")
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
        return 0, {}, b""


def retry_seconds(headers, body, round_no):
    raw = ""
    try:
        raw = headers.get("Retry-After", "")
    except AttributeError:
        pass
    if not raw:
        try:
            raw = str(json.loads(body.decode("utf-8")).get("retry_after") or "")
        except (ValueError, UnicodeDecodeError, AttributeError):
            raw = ""
    try:
        sec = float(raw)
    except (TypeError, ValueError):
        sec = min(8.0, 2.0 ** round_no)
    cap = 30.0
    try:
        cap = max(0.0, float(os.environ.get("FAC_IMG_RETRY_CAP", "30")))
    except ValueError:
        pass
    return min(cap, max(0.0, sec))


def clean_cell(text):
    return re.sub(r"[\t\r\n]+", " ", str(text or "")).strip()


def source_root(out_path):
    """来源表写在产品根的 assets/：派工传 FAC_IMG_SOURCE_ROOT；手动跑时从输出位置往上找 .git 或 assets。"""
    if os.environ.get("FAC_IMG_SOURCE_ROOT"):
        return os.path.abspath(os.environ["FAC_IMG_SOURCE_ROOT"])
    p = os.path.abspath(os.path.dirname(out_path) or ".")
    cur = p
    while True:
        if os.path.exists(os.path.join(cur, ".git")) or os.path.isdir(os.path.join(cur, "assets")):
            # 输出本身在 assets 里时， assets 的上级才是产品根
            if os.path.basename(cur) != "assets":
                return cur
        parent = os.path.dirname(cur)
        if parent == cur:
            break
        cur = parent
    parts = os.path.abspath(out_path).split(os.sep)
    if "assets" in parts:
        i = len(parts) - 1 - parts[::-1].index("assets")
        if i > 0:
            return os.sep.join(parts[:i]) or os.sep
    return os.path.abspath(os.getcwd())


def write_source_row(out_path, digest, model):
    root = source_root(out_path)
    table = os.path.join(root, "assets", "SOURCES.tsv")
    try:
        rel = os.path.relpath(os.path.abspath(out_path), root).replace(os.sep, "/")
        if rel.startswith("../"):
            rel = os.path.basename(out_path)
        os.makedirs(os.path.dirname(table), exist_ok=True)
        if not os.path.exists(table):
            with open(table, "w", encoding="utf-8") as f:
                f.write("file\tsource\tmodel_or_url\tlicense\thash\n")
        row = "\t".join((clean_cell(rel), "generated", clean_cell(model), "generated", digest)) + "\n"
        with open(table, "a", encoding="utf-8") as f:
            f.write(row)
    except OSError as e:
        print("提醒：来源表没写上（{}）；图已生成，手工补 assets/SOURCES.tsv".format(e.__class__.__name__), file=sys.stderr)


def parse_args(argv):
    ap = argparse.ArgumentParser(description="经本机生图转发一次生成或修改一张图")
    sub = ap.add_subparsers(dest="action", required=True)
    for name in ("gen", "edit"):
        p = sub.add_parser(name)
        p.add_argument("--prompt", required=True)
        p.add_argument("--out", required=True)
        p.add_argument("--ref", action="append", default=[])
        p.add_argument("--size", default="1024x1024")
        p.add_argument("--model", default="")
        p.add_argument("--purpose", default="")
    return ap.parse_args(argv)


def main(argv=None):
    args = parse_args(argv or sys.argv[1:])
    problem = prompt_problem(args.prompt)
    if problem:
        return fail("提示词不许带" + problem, 2)
    url = (os.environ.get("FAC_IMG_URL") or "").strip()
    token = (os.environ.get("FAC_IMG_TOKEN") or "").strip()
    if not url or not token:
        return fail("这台机器没有生图（没有 FAC_IMG_URL/FAC_IMG_TOKEN）")
    if not re.fullmatch(r"http://127\.0\.0\.1:\d+/?", url):
        return fail("生图转发地址不对")
    if args.action == "edit" and not args.ref:
        return fail("改图要带 --ref", 2)
    refs = []
    for path in args.ref:
        try:
            with open(path, "rb") as f:
                blob = f.read()
        except OSError:
            return fail("参考图读不到：" + path)
        refs.append({"name": os.path.basename(path), "type": "image/png", "b64": base64.b64encode(blob).decode("ascii")})
    endpoint = url.rstrip("/") + ("/gen" if args.action == "gen" else "/edit")
    payload = {"prompt": args.prompt, "size": args.size, "purpose": args.purpose or args.action}
    if args.model:
        payload["model"] = args.model
    if refs:
        payload["refs"] = refs
    attempts = 5
    try:
        attempts = max(1, int(os.environ.get("FAC_IMG_RETRIES", "5")))
    except ValueError:
        pass
    body = b""
    for round_no in range(attempts):
        status, headers, body = post_json(endpoint, token, payload)
        if status == 429 and round_no + 1 < attempts:
            sec = retry_seconds(headers, body, round_no)
            print("上游限流，{} 秒后自动重试".format(int(sec) if sec == int(sec) else sec), file=sys.stderr)
            if sec:
                time.sleep(sec)
            continue
        break
    if status == 0:
        return fail("连不上生图转发进程")
    if status == 429:
        return fail("上游一直限流；稍后再试")
    if status != 200:
        return fail(read_error(body))
    try:
        result = json.loads(body.decode("utf-8"))
        blob = base64.b64decode(result.get("image_b64") or "", validate=True)
    except (ValueError, UnicodeDecodeError, TypeError):
        return fail("转发进程回了看不懂的结果")
    if not blob:
        return fail("转发进程结果里没有图像")
    out = args.out
    try:
        parent = os.path.dirname(os.path.abspath(out))
        if parent:
            os.makedirs(parent, exist_ok=True)
        tmp = os.path.abspath(out) + ".tmp-" + str(os.getpid())
        with open(tmp, "wb") as f:
            f.write(blob)
        os.replace(tmp, os.path.abspath(out))
    except OSError:
        return fail("输出文件写不进去：" + out)
    digest = sha256(blob).hexdigest()
    write_source_row(out, digest, result.get("model") or args.model or "-")
    if result.get("warning"):
        print(str(result["warning"]), file=sys.stderr)
    print("已{}：{}（sha256 {}，{} 秒）".format("生成" if args.action == "gen" else "改图", out, digest[:12], result.get("duration_s", "?")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
