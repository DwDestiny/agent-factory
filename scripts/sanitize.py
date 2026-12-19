#!/usr/bin/env python3
# Input: 命令 scan / snapshot / --help。Output: 扫描命中写到标准错误（只报文件、行号、类别，不打印密钥原文），退出 2；
#        快照把孤儿单提交的提交号打到标准输出，退出 0；参数或仓库问题退出 1。
# Pos: scripts/relay.sh 推送中转前调用（scripts/fac 的中转说明指向 relay.sh）；纯标准库，不依赖项目其它模块。
#      读取项目可选的 .factory/no-ship 清单（每行一个 glob/路径，# 开头是注释），
#      snapshot 用临时 index 把清单命中的文件从给定提交的树里剔掉，造一个没有父提交的单提交（不带历史）；
#      scan 对要出门的文件查常见密钥模式：私钥头、常见 token / API key 值、token/API key 赋值（键名可带 JSON/JS/YAML 引号）、带口令的 URL userinfo。
#      赋值认完整成对引号里的字面量（引号前同种引号未闭合时视为外层字符串的闭合引号，跳过），
#      以及配置/纯文本和 shell 脚本（.sh/.bash/.zsh 或 #! 指向 sh/bash/zsh/dash/ksh，含 /usr/bin/env [选项] 写法）里
#      不含表达式特征的无引号字面量，排除占位/表达式；shell 引号字面量闭合后紧跟任意字符（拼接/重定向/参数）仍拦；
#      私钥头连注释行也拦（只跳过 re.compile/PATTERNS 正则模式定义行）；
#      仓库级扫描（--rev 或根目录有 .git）只跳过真正的测试/自检夹具路径，支持 .factory/sanitize-allow 与行内 fac-sanitize-ok。
import fnmatch
import os
import posixpath
import re
import subprocess
import sys
import tempfile

MANIFEST_REL = ".factory/no-ship"
ALLOW_REL = ".factory/sanitize-allow"
SKIP_FIXTURE_DIRS = {"tests", "test", "__tests__", "spec", "fixtures"}
CODE_EXTS = {
    ".py", ".pyw", ".js", ".mjs", ".cjs", ".jsx", ".ts", ".tsx", ".sh", ".bash", ".zsh",
    ".go", ".rs", ".java", ".rb", ".php", ".cs", ".c", ".cc", ".cpp", ".h", ".hpp",
    ".swift", ".kt", ".kts", ".scala", ".pl", ".lua", ".r", ".dart", ".vue", ".svelte",
    ".html", ".htm",
}
SHELL_EXTS = {".sh", ".bash", ".zsh"}
PLACEHOLDER_WORD_RE = re.compile(
    r"(?i)(?:fake|dummy|mock|sample|example|placeholder|changeme|your_|xxxx|"
    r"redacted|do-not-print|invalid|replace_me|000000)")
KEY_PREFIX_FULL_RE = re.compile(
    r"^(?:github_pat_|gh[pousr]_|glpat-|npm_|sk_live_|sk_test_|sk-|AKIA|xox[baprs]-|AIza)")
KEY_PREFIX_ANY_RE = re.compile(
    r"(?<![A-Za-z0-9])"
    r"(?:github_pat_[A-Za-z0-9_]{8,}|gh[pousr]_[A-Za-z0-9]{8,}|"
    r"glpat-[A-Za-z0-9_-]{8,}|npm_[A-Za-z0-9_]{8,}|sk_(?:live|test)_[A-Za-z0-9]{8,}|"
    r"sk-[A-Za-z0-9_-]{8,}|AKIA[0-9A-Z]{12,}|"
    r"xox[baprs]-[A-Za-z0-9-]{8,}|AIza[0-9A-Za-z_-]{12,})")
PRIVATE_KEY_RE = re.compile(r"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY(?: BLOCK)?-----")
REGEX_DEF_RE = re.compile(r"re\.compile\s*\(|PATTERNS?\b")
ASSIGN_KEY_RE = re.compile(
    r"(?i)(?:^|[^A-Za-z0-9])"
    r"[\"']?"
    r"(?:aws_)?(?:api[_-]?key|apikey|api[_-]?token|access[_-]?key|secret(?:[_-]?access)?[_-]?key|"
    r"auth[_-]?token|access[_-]?token|refresh[_-]?token|client[_-]?secret|private[_-]?key|"
    r"token|secret|password|passwd)"
    r"[\"']?\s*[:=]\s*")
URL_USERINFO_RE = re.compile(
    r"(?<![A-Za-z0-9+.-])"
    r"[A-Za-z][A-Za-z0-9+.-]*://"
    r"([^\s:/@\[\]^\\*$<>{}…\x22'`]+):"
    r"([^\s:/@\[\]^\\*$<>{}…\x22'`]+)@"
    r"([A-Za-z0-9.-]+)")
PLACEHOLDER_PASSWORDS = {"pass", "password", "passwd", "token", "secret", "口令", "xxx", "...", "pwd"}
UNQUOTED_VALUE_RE = re.compile(r"^[^\s,;#\"']+")
CODE_ACCESS_RE = re.compile(r"(?i)(?:os|sys|data|self|args|env|process|config|secrets|br|tk)\.")
SHELL_EXPR_CHARS = set("$(){}[]`")
CROSS_QUOTE_CONCAT_RE = re.compile(r"[\"'`]\s*\+")

HELP = """用法：
  python3 scripts/sanitize.py --help
  python3 scripts/sanitize.py scan [--root <目录>] [--rev <提交>] [--repo <git目录>] [<文件或目录>]
  python3 scripts/sanitize.py snapshot [--root <项目根>] [--rev <提交>] [--repo <git目录>] [--manifest <文件>]
  python3 scripts/sanitize.py check-manifest --rev <提交> [--root <项目根>]

scan 对要出门的文件查常见密钥（私钥头、token/API key、带口令 URL），命中任何一处退出 2，
      逐条打“路径:行号: 类别”（不打印密钥原文）；没命中退出 0。给 --rev 就扫该提交的树而不是工作目录。
      仓库级扫描（--rev 或根目录有 .git）跳过测试/自检夹具路径；支持 .factory/sanitize-allow 与行内 fac-sanitize-ok。
snapshot 读取 .factory/no-ship（每行一个 glob/路径，# 注释），用临时 index 剔除命中的文件，
      造一个没有父提交的孤儿单提交，把提交号打到标准输出（不带历史）；有清单但剔除后造不出来退出 1。
check-manifest 只读清单并列出命中的路径（必须给 --rev <提交>），每行一个。
exit: 0 通过，2 命中敏感内容，1 参数/仓库/清单错误。"""


def git_base(root, repo=""):
    if repo:
        return ["git", "--git-dir", repo, "--work-tree", root]
    return ["git", "-C", root]


def run_git(args, root, repo="", input_bytes=None, env=None, check=True):
    cmd = git_base(root, repo) + list(args)
    p = subprocess.run(cmd, input=input_bytes, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    if check and p.returncode != 0:
        msg = p.stderr.decode("utf-8", "replace").strip()
        raise RuntimeError(msg or ("git 退出 %s" % p.returncode))
    return p


def read_manifest_text(root, rev="", explicit=""):
    if explicit:
        with open(explicit, "r", encoding="utf-8") as f:
            return f.read()
    path = os.path.join(root, MANIFEST_REL)
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as f:
            return f.read()
    if rev:
        p = run_git(["show", "%s:%s" % (rev, MANIFEST_REL)], root, check=False)
        if p.returncode == 0:
            return p.stdout.decode("utf-8", "replace")
    return ""


def read_allow_entries(root, rev="", repo=""):
    path = os.path.join(root, ALLOW_REL)
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as f:
            return manifest_entries(f.read())
    if rev:
        p = run_git(["show", "%s:%s" % (rev, ALLOW_REL)], root, repo, check=False)
        if p.returncode == 0:
            return manifest_entries(p.stdout.decode("utf-8", "replace"))
    return []


def manifest_entries(text):
    out = []
    for raw in (text or "").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        line = line.replace("\\", "/")
        while line.startswith("./"):
            line = line[2:]
        if not line or line in (".", "..") or line.startswith("../"):
            continue
        is_dir = line.endswith("/")
        line = posixpath.normpath(line).lstrip("/")
        if line in ("", ".", "..") or line.startswith("../"):
            continue
        out.append((line, is_dir))
    return out


def _glob_re(pat):
    i, res = 0, []
    n = len(pat)
    while i < n:
        c = pat[i]
        if c == "*":
            if i + 1 < n and pat[i + 1] == "*":
                if i + 2 < n and pat[i + 2] == "/":
                    res.append("(?:.*/)?")
                    i += 3
                    continue
                res.append(".*")
                i += 2
                continue
            res.append("[^/]*")
            i += 1
        elif c == "?":
            res.append("[^/]")
            i += 1
        elif c == "[":
            j = pat.find("]", i + 1)
            if j < 0:
                res.append(re.escape(c))
                i += 1
            else:
                body = pat[i + 1:j]
                if body.startswith("!"):
                    body = "^" + body[1:]
                res.append("[" + body + "]")
                i = j + 1
        else:
            res.append(re.escape(c))
            i += 1
    return re.compile("^" + "".join(res) + "$")


_GLOB_CACHE = {}


def _match_one(path, pat, is_dir):
    if is_dir:
        base = pat.rstrip("/")
        if path == base or path.startswith(base + "/"):
            return True
    if path == pat or path.startswith(pat.rstrip("/") + "/"):
        return True
    rx = _GLOB_CACHE.get(pat)
    if rx is None:
        rx = _glob_re(pat)
        _GLOB_CACHE[pat] = rx
    if rx.match(path):
        return True
    if "/" not in pat and rx.match(posixpath.basename(path)):
        return True
    return False


def excluded_path(path, entries):
    parts = path.split("/")
    for ent, is_dir in entries:
        if _match_one(path, ent, is_dir):
            return True
        # 清单写了一个目录/glob，下面所有路径都算命中
        if not is_dir and any(ch in ent for ch in "*?["):
            continue
        for k in range(1, len(parts)):
            if _match_one("/".join(parts[:k]), ent, True):
                return True
    return False


def list_tree(root, rev, repo=""):
    p = run_git(["ls-tree", "-r", "-z", "--full-tree", rev], root, repo)
    out = []
    for rec in p.stdout.split(b"\0"):
        if not rec:
            continue
        head, _, path = rec.partition(b"\t")
        bits = head.split()
        if len(bits) < 3:
            continue
        mode, typ, sha = bits[0].decode(), bits[1].decode(), bits[2].decode()
        out.append((path.decode("utf-8", "replace"), mode, typ, sha))
    return out


def _comment_or_doc(line):
    s = line.lstrip()
    return s.startswith(("#", "//", "*", '"' * 3, "'" * 3))


def _is_code_file(path, text):
    base = posixpath.basename(path)
    ext = posixpath.splitext(base)[1].lower()
    if ext in CODE_EXTS:
        return True
    if not ext and text.startswith("#!"):
        return True
    return False


SHELL_INTERPS = {"sh", "bash", "zsh", "dash", "ksh"}


def _is_shell_file(path, text):
    ext = posixpath.splitext(posixpath.basename(path))[1].lower()
    if ext in SHELL_EXTS:
        return True
    if not ext and text.startswith("#!"):
        first = text.splitlines()[0] if text else ""
        words = first[2:].split()
        if not words:
            return False
        interp = posixpath.basename(words[0])
        if interp in SHELL_INTERPS:
            return True
        if interp == "env":
            for w in words[1:]:
                if w.startswith("-"):
                    continue
                return posixpath.basename(w) in SHELL_INTERPS
        return False
    return False


def _secret_value(v):
    if not v or len(v) < 8 or any(ch.isspace() for ch in v):
        return False
    if any(ch in v for ch in "$(){}") or "\\" in v or not v.isascii():
        return False
    if PLACEHOLDER_WORD_RE.search(v):
        return False
    if KEY_PREFIX_FULL_RE.match(v):
        return True
    if "<" in v and ">" in v:
        return False
    if v.startswith(("~/", "./", "../")):
        return False
    if v.startswith("/") and "://" not in v and v.count("/") >= 2:
        return False
    classes = 0
    if any(ch.islower() for ch in v):
        classes += 1
    if any(ch.isupper() for ch in v):
        classes += 1
    if any(ch.isdigit() for ch in v):
        classes += 1
    if any(not ch.isalnum() for ch in v):
        classes += 1
    return classes >= 2


def _looks_like_expression(token):
    if any(ch in token for ch in SHELL_EXPR_CHARS) or any(ch in token for ch in "$(){}"):
        return True
    if "\\" in token or CODE_ACCESS_RE.search(token):
        return True
    if "\"" in token or "'" in token or "`" in token:
        return True
    if CROSS_QUOTE_CONCAT_RE.search(token):
        return True
    return False


def _rhs_value(line, pos, is_code, is_shell=False):
    rest = line[pos:]
    if not rest:
        return None
    if rest[0] in "\"'":
        q = rest[0]
        if line[:pos].count(q) % 2:
            return None
        i = 1
        while i < len(rest):
            if rest[i] == "\\":
                i += 2
                continue
            if rest[i] == q:
                break
            i += 1
        if i >= len(rest):
            return None
        if is_shell:
            return rest[1:i]
        after = rest[i + 1:i + 2]
        if after and after not in " \t,;)]}#/&|><":
            return None
        if after in (" ", "\t"):
            nxt = rest[i + 1:].lstrip()
            if nxt and nxt[0] in "+.%":
                return None
        return rest[1:i]
    if is_code and not is_shell:
        return None
    raw_m = re.match(r"^[^\s;#&|><]+" if is_shell else r"^[^\s;#]+", rest)
    if raw_m and _looks_like_expression(raw_m.group(0)):
        return None
    if is_shell:
        if not raw_m:
            return None
        v = raw_m.group(0)
        if _looks_like_expression(v) or not _secret_value(v):
            return None
        return v
    m = UNQUOTED_VALUE_RE.match(rest)
    if not m:
        return None
    v = m.group(0)
    if _looks_like_expression(v):
        return None
    tail = rest[m.end():]
    if tail and tail[0] in " \t":
        nxt = tail.lstrip()
        if nxt and nxt[0] not in "#;," and not nxt.startswith("//"):
            return None
    return v


def _url_secret(line):
    if _comment_or_doc(line) or "scheme://" in line:
        return False
    for m in URL_USERINFO_RE.finditer(line):
        user, pwd, host = m.group(1), m.group(2), m.group(3)
        if pwd.lower() in PLACEHOLDER_PASSWORDS:
            continue
        if any(ch in user or ch in pwd for ch in "[]^\\*$<>{}…"):
            continue
        if not user.isascii() or not pwd.isascii():
            continue
        hl = host.lower().rstrip(".")
        if hl in ("host", "localhost", "127.0.0.1") or hl.endswith(".invalid"):
            continue
        return True
    return False


def _private_key_header(line):
    if not PRIVATE_KEY_RE.search(line):
        return False
    if not _comment_or_doc(line) and REGEX_DEF_RE.search(line):
        return False
    return True


def _scan_text(path, lineno, line, findings, is_code, is_shell=False):
    if "fac-sanitize-ok" in line:
        return
    if _private_key_header(line):
        findings.append((path, lineno, "私钥头"))
    if _url_secret(line):
        findings.append((path, lineno, "URL 里的口令"))
    for m in KEY_PREFIX_ANY_RE.finditer(line):
        if not PLACEHOLDER_WORD_RE.search(m.group(0)):
            findings.append((path, lineno, "token/API key"))
            break
    for m in ASSIGN_KEY_RE.finditer(line):
        v = _rhs_value(line, m.end(), is_code, is_shell)
        if v and _secret_value(v):
            findings.append((path, lineno, "token/API key 赋值"))
            break


def _scan_bytes(path, data, findings):
    if b"\0" in data[:8192]:
        return
    text = data.decode("utf-8", "replace")
    is_code = _is_code_file(path, text)
    is_shell = _is_shell_file(path, text)
    for i, line in enumerate(text.splitlines(), 1):
        _scan_text(path, i, line, findings, is_code, is_shell)


def _skipped_fixture_path(path):
    p = path.replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    parts = p.split("/")
    if len(parts) >= 2 and parts[0] == "scripts" and parts[1] == "selfcheck":
        return True
    for idx, comp in enumerate(parts[:-1]):
        if comp in SKIP_FIXTURE_DIRS:
            return True
        if comp.startswith("verify-") and idx >= 2 and parts[idx - 2:idx] == [".agents", "skills"]:
            return True
    base = parts[-1]
    if (fnmatch.fnmatchcase(base, "*.test.*") or fnmatch.fnmatchcase(base, "*.spec.*")
            or fnmatch.fnmatchcase(base, "*_test.*") or fnmatch.fnmatchcase(base, "test_*.*")):
        return True
    return False


def _path_exempt(path, skip_fixtures, allow_entries):
    if skip_fixtures and _skipped_fixture_path(path):
        return True
    if allow_entries and excluded_path(path, allow_entries):
        return True
    return False


def _shown_path(full, root_dir):
    if not root_dir:
        return full.replace(os.sep, "/")
    try:
        rel = os.path.relpath(full, root_dir)
    except ValueError:
        return full.replace(os.sep, "/")
    rel = rel.replace(os.sep, "/")
    if rel == ".." or rel.startswith("../"):
        return full.replace(os.sep, "/")
    return rel


def scan_paths(paths, findings, root_dir=None, skip_fixtures=False, allow_entries=()):
    for base in paths:
        if os.path.isfile(base) or os.path.islink(base):
            shown = _shown_path(base, root_dir)
            if _path_exempt(shown, skip_fixtures, allow_entries):
                continue
            _scan_file(base, shown, findings)
        elif os.path.isdir(base):
            for dp, ds, fs in os.walk(base):
                ds[:] = sorted(d for d in ds if d != ".git")
                for fn in sorted(fs):
                    p = os.path.join(dp, fn)
                    if os.path.islink(p):
                        continue
                    shown = _shown_path(p, root_dir)
                    if _path_exempt(shown, skip_fixtures, allow_entries):
                        continue
                    _scan_file(p, shown, findings)


def _scan_file(full, shown, findings):
    try:
        with open(full, "rb") as f:
            data = f.read()
    except OSError:
        return
    _scan_bytes(shown, data, findings)


CAT_BATCH = 200   # 每批 SHA 数：用 communicate() 一次送一批、收完再送下一批，别把全部 SHA 同时写满管道死锁（大仓 3000+ 文件）


def _scan_batch_output(out, batch, findings):
    pos = 0
    total = len(out)
    for path, _sha in batch:
        nl = out.find(b"\n", pos)
        if nl < 0:
            raise RuntimeError("git cat-file --batch 输出不完整")
        bits = out[pos:nl].split()
        pos = nl + 1
        if len(bits) >= 3:
            try:
                size = int(bits[2])
            except ValueError:
                continue
            if pos + size > total:
                raise RuntimeError("git cat-file --batch 输出被截断")
            data = out[pos:pos + size]
            pos += size
            if pos < total and out[pos:pos + 1] == b"\n":
                pos += 1
            if bits[1] == b"blob":
                _scan_bytes(path, data, findings)
        elif bits and bits[-1] == b"missing":
            continue
        else:
            raise RuntimeError("git cat-file --batch 认不清的输出：%s" % out[pos:nl].decode("utf-8", "replace"))


def scan_tree(root, rev, findings, repo="", skip_fixtures=False, allow_entries=()):
    entries = list_tree(root, rev, repo)
    blobs = []
    for path, mode, typ, sha in entries:
        if typ != "blob":
            continue
        if _path_exempt(path, skip_fixtures, allow_entries):
            continue
        blobs.append((path, sha))
    if not blobs:
        return
    cmd = git_base(root, repo) + ["cat-file", "--batch"]
    for start in range(0, len(blobs), CAT_BATCH):
        batch = blobs[start:start + CAT_BATCH]
        data_in = ("\n".join(sha for _, sha in batch) + "\n").encode()
        p = subprocess.run(cmd, input=data_in, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if p.returncode != 0:
            msg = p.stderr.decode("utf-8", "replace").strip()
            raise RuntimeError(msg or ("git cat-file --batch 退出 %s" % p.returncode))
        _scan_batch_output(p.stdout, batch, findings)


def report(findings):
    if not findings:
        return 0
    seen = set()
    for path, line, kind in findings:
        key = (path, line, kind)
        if key in seen:
            continue
        seen.add(key)
        print("敏感内容：%s:%d: %s" % (path, line, kind), file=sys.stderr)
    print("脱敏扫描命中 %d 处，已拦下（不打印密钥原文）" % len(seen), file=sys.stderr)
    return 2


def make_snapshot(root, rev, repo="", manifest="", msg=""):
    text = read_manifest_text(root, rev, manifest)
    entries = manifest_entries(text)
    tree_entries = list_tree(root, rev, repo)
    drop = [path for path, _, _, _ in tree_entries if excluded_path(path, entries)]
    fd, idx = tempfile.mkstemp(prefix="fac-sanitize-idx.")
    os.close(fd)
    os.unlink(idx)
    env = os.environ.copy()
    env["GIT_INDEX_FILE"] = idx
    for k in ("GIT_AUTHOR_NAME", "GIT_AUTHOR_EMAIL", "GIT_COMMITTER_NAME", "GIT_COMMITTER_EMAIL"):
        if not env.get(k):
            env[k] = "fac" if k.endswith("NAME") else "fac@localhost"
    try:
        run_git(["read-tree", rev], root, repo, env=env)
        if drop:
            payload = b"\0".join(x.encode("utf-8") for x in drop) + b"\0"
            run_git(["update-index", "--force-remove", "-z", "--stdin"], root, repo, input_bytes=payload, env=env)
        tree = run_git(["write-tree"], root, repo, env=env).stdout.decode().strip()
        if not tree:
            raise RuntimeError("write-tree 没给出树号")
        message = msg or ("fac 脱敏快照：%s（剔除清单命中的 %d 个文件，无历史）" % (rev, len(drop)))
        commit = run_git(["commit-tree", tree, "-m", message], root, repo, env=env).stdout.decode().strip()
        if not commit:
            raise RuntimeError("commit-tree 没给出提交号")
        return commit, drop
    finally:
        try:
            os.unlink(idx)
        except OSError:
            pass


def parse_args(argv):
    opts = {"cmd": "", "root": "", "rev": "", "repo": "", "manifest": "", "paths": [], "help": False}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help", "help"):
            opts["help"] = True
            i += 1
        elif a in ("scan", "scan-tree", "scan-git", "snapshot", "check-manifest", "--scan"):
            if opts["cmd"]:
                raise ValueError("只能给一个命令：%s" % a)
            opts["cmd"] = "scan" if a in ("--scan", "scan-tree", "scan-git") or a == "scan" else a
            if a in ("scan-tree", "scan-git"):
                opts["rev"] = "HEAD"
            i += 1
        elif a in ("--root", "--dir", "--path") and i + 1 < len(argv):
            if opts["root"] and a == "--path":
                opts["paths"].append(argv[i + 1])
            else:
                opts["root"] = argv[i + 1]
            i += 2
        elif a == "--rev" and i + 1 < len(argv):
            opts["rev"] = argv[i + 1]
            i += 2
        elif a == "--repo" and i + 1 < len(argv):
            opts["repo"] = argv[i + 1]
            i += 2
        elif a == "--manifest" and i + 1 < len(argv):
            opts["manifest"] = argv[i + 1]
            i += 2
        elif a.startswith("-"):
            raise ValueError("不认识的参数：%s" % a)
        elif opts["cmd"] == "scan" and not opts["root"]:
            opts["root"] = a
            i += 1
        elif opts["cmd"] in ("snapshot", "check-manifest") and not opts["root"]:
            opts["root"] = a
            i += 1
        elif opts["cmd"] in ("snapshot", "check-manifest") and not opts["rev"]:
            opts["rev"] = a
            i += 1
        else:
            opts["paths"].append(a)
            i += 1
    if not opts["cmd"] and not opts["help"] and (opts["root"] or opts["paths"]):
        if not opts["root"] and opts["paths"]:
            opts["root"] = opts["paths"].pop(0)
        opts["cmd"] = "scan"
    return opts


def main(argv):
    try:
        o = parse_args(argv)
    except ValueError as e:
        print(str(e), file=sys.stderr)
        return 1
    if o["help"]:
        print(HELP)
        return 0
    if not o["cmd"]:
        print(HELP, file=sys.stderr)
        return 1
    root = os.path.abspath(o["root"] or os.getcwd())
    if o["cmd"] == "scan":
        findings = []
        try:
            allow_entries = read_allow_entries(root, o["rev"], o["repo"])
            if o["rev"]:
                scan_tree(root, o["rev"], findings, o["repo"], True, allow_entries)
            else:
                targets = o["paths"] or [root]
                if o["root"] and o["paths"]:
                    targets = [p if os.path.isabs(p) else os.path.join(root, p) for p in o["paths"]]
                root_dir = root if os.path.isdir(root) else None
                is_repo = bool(root_dir) and os.path.exists(os.path.join(root, ".git"))
                scan_paths(targets, findings, root_dir, is_repo, allow_entries)
        except (RuntimeError, OSError) as e:
            print("sanitize scan 失败：%s" % e, file=sys.stderr)
            return 1
        return report(findings)
    if o["cmd"] == "snapshot":
        if not os.path.isdir(root) and not o["repo"]:
            print("snapshot 要项目根目录：%s" % root, file=sys.stderr)
            return 1
        rev = o["rev"] or "HEAD"
        try:
            commit, drop = make_snapshot(root, rev, o["repo"], o["manifest"])
        except (RuntimeError, OSError) as e:
            print("sanitize snapshot 失败：%s" % e, file=sys.stderr)
            return 1
        if drop:
            print("脱敏快照剔除 %d 个文件：%s" % (len(drop), " ".join(drop[:8])) + (" …" if len(drop) > 8 else ""), file=sys.stderr)
        print(commit)
        return 0
    if o["cmd"] == "check-manifest":
        try:
            text = read_manifest_text(root, o["rev"], o["manifest"])
            entries = manifest_entries(text)
            rev = o["rev"]
            if not rev:
                raise RuntimeError("check-manifest 要 --rev")
            for path, _, _, _ in list_tree(root, rev, o["repo"]):
                if excluded_path(path, entries):
                    print(path)
        except (RuntimeError, OSError) as e:
            print("sanitize check-manifest 失败：%s" % e, file=sys.stderr)
            return 1
        return 0
    print(HELP, file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
