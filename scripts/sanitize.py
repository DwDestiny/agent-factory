#!/usr/bin/env python3
# Input: 命令 scan / snapshot / --help。Output: 扫描命中写到标准错误（只报文件、行号、类别，不打印密钥原文）或 scan --root 路径不存在时写中文报错，退出 2；
#        快照把孤儿单提交的提交号打到标准输出，退出 0；参数或仓库问题退出 1。
# Pos: scripts/relay.sh 推送中转前调用（scripts/fac 的中转说明指向 relay.sh）；纯标准库，不依赖项目其它模块。
#      读取项目可选的 .factory/no-ship 清单（每行一个 glob/路径，# 开头是注释），
#      snapshot 用临时 index 把清单命中的文件从给定提交的树里剔掉，造一个没有父提交的单提交（不带历史）；
#      scan 对要出门的文件查常见密钥模式：私钥头、常见 token / API key 值、token/API key 赋值（键名可带 JSON/JS/YAML 引号）、带口令的 URL userinfo。
#      赋值认完整成对引号里的字面量（引号前同种引号未闭合时视为外层字符串的闭合引号，跳过），
#      以及配置/纯文本和 shell 脚本（.sh/.bash/.zsh 或 #! 指向 sh/bash/zsh/dash/ksh，含 /usr/bin/env [选项] 写法）里
#      不含表达式特征的无引号字面量，排除占位/表达式（全大写常量名；对称包一层的 [[..]]/{{..}}/<..> 外壳只在其内有占位词且每段可读时算占位，
#      包着随机全大写高熵串的不算、夹了占位词也不放行）；已知密钥前缀（除 npm_ 纯小写标识符外）不因 fake/example 等占位词放行；
#      shell 引号字面量闭合后紧跟任意字符（拼接/重定向/参数）仍拦；
#      私钥头连注释行也拦（只跳过 re.compile/PATTERNS 正则模式定义行）；
#      仓库级扫描（--rev 或根目录有 .git）只跳过真正的测试/自检夹具路径，支持 .factory/sanitize-allow 与行内 fac-sanitize-ok；
#      git 仓库根无显式路径扫描先核对 git rev-parse --show-toplevel 与根目录一致，再按 git ls-files --cached --others --exclude-standard
#      枚举（路径用 os.fsdecode/surrogateescape 还原真实磁盘名，含非法 UTF-8 字节也照常扫），遵循 git 标准忽略规则
#      （.gitignore、.git/info/exclude 与全局 core.excludesFile）；仅当 --cached 中完全没有顶层 _tmp/ 文件时跳过未跟踪的顶层 _tmp/
#      （半跟踪或已跟踪的 _tmp/ 仍必扫）；加 --all 或显式传路径强制全量 os.walk（跳过 .git 内部对象库，但 .git/config 照常扫描）；
#      git 枚举失败或 toplevel 与根目录不一致时向 stderr 提示并安全退回全目录扫描（跳过 .git 内部、扫 .git/config，照常扫 _tmp/）；
#      worktree 场景合并读取当前工作树、--rev 提交、git 主检出与 origin/<FAC_BASE>（缺省依次 main/beta）的
#      .factory/sanitize-allow 白名单，任一存在即并入；.factory/no-ship 清单只按当前 root/rev 读取，不合并主检出或基线。
import fnmatch
import json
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
    r"^(?:github_pat_|gh[pousr]_|glpat-|npm_|sk_live_|sk_test_|sk-|AKIA|xox[baprs]-|AIza|"
    r"ok_(?:live|test)_)")
KEY_PREFIX_ANY_RE = re.compile(
    r"(?<![A-Za-z0-9])"
    r"(?:github_pat_[A-Za-z0-9_]{8,}|gh[pousr]_[A-Za-z0-9]{8,}|"
    r"glpat-[A-Za-z0-9_-]{8,}|npm_[A-Za-z0-9]{8,}|sk_(?:live|test)_[A-Za-z0-9]{8,}|"
    r"ok_(?:live|test)_[A-Za-z0-9]{8,}|sk-[A-Za-z0-9_-]{8,}|AKIA[0-9A-Z]{12,}|"
    r"xox[baprs]-[A-Za-z0-9-]{8,}|AIza[0-9A-Za-z_-]{12,})")
KNOWN_UA_PRODUCTS = {
    "mozilla", "chrome", "chromium", "safari", "firefox", "edg", "edge",
    "opr", "opera", "applewebkit", "gecko", "trident", "khtml",
    "googlebot", "bingbot", "baiduspider", "yandexbot", "duckduckbot",
    "slurp", "sogou", "exabot", "facebookexternalhit", "twitterbot",
    "linkedinbot", "gptbot", "claudebot", "perplexitybot", "oai-searchbot",
    "bytespider", "petalbot", "applebot", "curl", "wget", "python-urllib",
    "axios", "got", "python-requests", "python-httpx", "aiohttp",
    "go-http-client", "okhttp", "postmanruntime", "dalvik", "node-fetch",
    "apache-httpclient", "undici", "libwww-perl", "httpie", "insomnia",
    "faraday", "guzzlehttp", "restsharp", "reqwest", "hyper", "superagent",
    "playwright", "puppeteer", "headlesschrome", "semrushbot", "ahrefsbot",
    "mj12bot", "dotbot",
}
UA_VALUE_RE = re.compile(r"^([A-Za-z][A-Za-z0-9-]*)/(.+)$")
UA_VERSION_RE = re.compile(r"^[vV]?\d+(?:\.\d+)*(?:~[A-Za-z0-9]+)?$")
DATA_CF_BEACON_RE = re.compile(r"data-cf-beacon\s*=\s*(['\"])(\{.*?\})\1", re.DOTALL)
BEACON_TOKEN_RE = re.compile(r"^[0-9a-fA-F]{32}$")
BEACON_TOKEN_KV_RE = re.compile(r'(?P<kv>"token"\s*:\s*"[0-9a-fA-F]{32}")')
UPPER_CONST_RE = re.compile(r"^[A-Z]{2,}(?:_[A-Z]{2,})+$")
UPPER_CONST_WRAP_RE = re.compile(r"^(?:\[\[(.*)\]\]|\{\{(.*)\}\}|<(.*)>)$")
WRAP_PLACEHOLDER_WORDS = frozenset(
    "SENTINEL PLACEHOLDER EXAMPLE SAMPLE DUMMY FAKE MOCK TEST DEMO STUB FIXTURE REDACTED MASKED "
    "REPLACE CHANGE YOUR HERE TODO TBD DEFAULT TEMPLATE UNSET EMPTY".split())
WRAP_CONSONANT_RUN_RE = re.compile(r"[^AEIOUY]{4,}")
WRAP_VOWEL_RUN_RE = re.compile(r"[AEIOU]{3,}")
LOWER_IDENT_RES = (
    ("_", re.compile(r"^[a-z]+(?:_[a-z]+)+$")),
    ("-", re.compile(r"^[a-z]+(?:-[a-z]+)+$")),
    (".", re.compile(r"^[a-z]+(?:\.[a-z]+)+$")),
)
HEX_LONG_RE = re.compile(r"^[0-9a-fA-F]{16,}$")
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
  python3 scripts/sanitize.py scan [--all] [--root <目录>] [--rev <提交>] [--repo <git目录>] [<文件或目录>]
  python3 scripts/sanitize.py snapshot [--root <项目根>] [--rev <提交>] [--repo <git目录>] [--manifest <文件>]
  python3 scripts/sanitize.py check-manifest --rev <提交> [--root <项目根>]

scan 对要出门的文件查常见密钥（私钥头、token/API key、带口令 URL），命中任何一处退出 2，
      逐条打“路径:行号: 类别”（不打印密钥原文）；没命中退出 0。给 --rev 就扫该提交的树而不是工作目录。
      仓库级扫描（--rev 或根目录有 .git）跳过测试/自检夹具路径；支持 .factory/sanitize-allow 与行内 fac-sanitize-ok
      git 仓库根无显式路径时按 git ls-files --cached --others --exclude-standard 枚举，遵循 git 标准忽略规则
      （.gitignore、.git/info/exclude 与全局 core.excludesFile）；仅当 --cached 里完全没有顶层 _tmp/ 文件时跳过未跟踪的
      顶层 _tmp/（半跟踪或已跟踪的 _tmp/ 仍必扫）；加 --all 或显式传路径强制全量扫描（跳过 .git 内部对象库，但 .git/config 照常扫描，不跳过忽略文件或 _tmp/）。
      git 枚举失败或 --show-toplevel 与根目录不一致时向 stderr 提示并安全退回全目录扫描（跳过 .git 内部、扫 .git/config，照常扫 _tmp/）
      （worktree 会合并主检出与基线分支的白名单）。--root 指向的路径或显式传入的路径不存在时报错退出 2。
snapshot 读取 .factory/no-ship（每行一个 glob/路径，# 注释），用临时 index 剔除命中的文件，
      造一个没有父提交的孤儿单提交，把提交号打到标准输出（不带历史）；有清单但剔除后造不出来退出 1。
check-manifest 只读清单并列出命中的路径（必须给 --rev <提交>），每行一个。
exit: 0 通过，2 命中敏感内容或 scan --root 路径不存在，1 参数/仓库/清单错误。"""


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


def _git_show_text(root, repo, spec):
    try:
        p = run_git(["show", spec], root, repo, check=False)
    except OSError:
        return None
    if p.returncode != 0:
        return None
    return p.stdout.decode("utf-8", "replace")


def _main_checkout_root(root):
    try:
        p = subprocess.run(
            ["git", "-C", root, "rev-parse", "--git-common-dir", "--is-bare-repository"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except OSError:
        return ""
    if p.returncode != 0:
        return ""
    lines = p.stdout.decode("utf-8", "replace").splitlines()
    if len(lines) < 2 or lines[1].strip() == "true":
        return ""
    common = lines[0].strip()
    if not common:
        return ""
    if not os.path.isabs(common):
        common = os.path.join(root, common)
    common = os.path.abspath(common)
    parent = os.path.dirname(common)
    return parent if parent and parent != common else ""


def _project_config(root, key):
    if not root:
        return ""
    try:
        with open(os.path.join(root, ".factory", "config"), "r", encoding="utf-8") as f:
            lines = f.read().splitlines()
    except (OSError, UnicodeDecodeError):
        return ""
    for line in lines:
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, _, v = s.partition("=")
        if k.strip() == key:
            return v.strip()
    return ""


def _baseline_refs(root, main_root):
    base = (os.environ.get("FAC_BASE") or "").strip()
    if not base:
        base = _project_config(main_root or root, "FAC_BASE")
    if base:
        return ["origin/" + base]
    return ["origin/main", "origin/beta"]


def _read_local_entries(path):
    if not os.path.isfile(path):
        return []
    try:
        with open(path, "r", encoding="utf-8") as f:
            return manifest_entries(f.read())
    except (OSError, UnicodeDecodeError):
        return []


def read_manifest_text(root, rev="", explicit="", repo=""):
    if explicit:
        with open(explicit, "r", encoding="utf-8") as f:
            return f.read()
    path = os.path.join(root, MANIFEST_REL)
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as f:
            return f.read()
    if rev:
        text = _git_show_text(root, repo, "%s:%s" % (rev, MANIFEST_REL))
        if text is not None:
            return text
    return ""


def read_allow_entries(root, rev="", repo=""):
    entries = []
    seen = set()
    def add(items):
        for item in items:
            if item not in seen:
                seen.add(item)
                entries.append(item)
    add(_read_local_entries(os.path.join(root, ALLOW_REL)))
    if rev:
        text = _git_show_text(root, repo, "%s:%s" % (rev, ALLOW_REL))
        if text is not None:
            add(manifest_entries(text))
    main_root = _main_checkout_root(root)
    if main_root and os.path.realpath(main_root) != os.path.realpath(root):
        add(_read_local_entries(os.path.join(main_root, ALLOW_REL)))
    for ref in _baseline_refs(root, main_root):
        text = _git_show_text(root, repo, "%s:%s" % (ref, ALLOW_REL))
        if text is not None:
            add(manifest_entries(text))
    return entries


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
        out.append((path.decode("utf-8", "surrogateescape"), mode, typ, sha))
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


def _wrap_inner(v):
    m = UPPER_CONST_WRAP_RE.match(v)
    if not m:
        return ""
    return next(g for g in m.groups() if g is not None)


def _is_wrap_placeholder(inner):
    # 包壳占位两道门槛都要过：按 _ 分段后至少一段是占位词；每段（4 字以上）可读——没有 4 连辅音、3 连元音，元音占比不低于 1/4
    segs = inner.split("_")
    if not any(seg in WRAP_PLACEHOLDER_WORDS for seg in segs):
        return False
    for seg in segs:
        if len(seg) < 4:
            continue
        if WRAP_CONSONANT_RUN_RE.search(seg) or WRAP_VOWEL_RUN_RE.search(seg):
            return False
        if sum(c in "AEIOUY" for c in seg) / len(seg) < 0.25:
            return False
    return True


def _is_upper_const_name(v):
    # 对称包一层外壳的全大写占位（[[UPPER_CONST]]、{{UPPER_CONST}}、<UPPER_CONST>）只看壳里；壳不对称、夹多层或壳里带别的字符的原样不认。
    # 包壳的门槛比未包壳常量名严（见 _is_wrap_placeholder）：随机全大写高熵串包一层壳不算占位
    inner = _wrap_inner(v)
    if inner:
        return bool(UPPER_CONST_RE.match(inner)) and _is_wrap_placeholder(inner)
    if not UPPER_CONST_RE.match(v):
        return False
    for seg in v.split("_"):
        if len(seg) >= 8 and not re.search(r"[AEIOUY]", seg):
            return False
    return True


def _is_lower_ident(v):
    for sep, rx in LOWER_IDENT_RES:
        if not rx.match(v):
            continue
        for seg in v.split(sep):
            if len(seg) >= 8 and not re.search(r"[aeiouy]", seg):
                return False
        return True
    return False


def _is_ua_value(v):
    m = UA_VALUE_RE.match(v)
    if not m:
        return False
    if m.group(1).lower() not in KNOWN_UA_PRODUCTS:
        return False
    return bool(UA_VERSION_RE.match(m.group(2)))


WRAP_SEG_SPLIT_RE = re.compile(r"[^A-Za-z0-9]+")


def _wrap_seg_random(seg):
    # 包壳值壳里切出的一段（只含 ASCII 字母数字，8 位起）像随机串：数字和字母混、大小写混，或全大写/全小写却不可读（门槛同 _is_wrap_placeholder）
    if len(seg) < 8:
        return False
    letters = sum(c.isalpha() for c in seg)
    if not letters:
        return False   # 纯数字不算：没包壳的 8 位数字也不当密钥
    if letters < len(seg) or (any(c.isupper() for c in seg) and any(c.islower() for c in seg)):
        return True
    up = seg.upper()
    if WRAP_CONSONANT_RUN_RE.search(up) or WRAP_VOWEL_RUN_RE.search(up):
        return True
    return sum(c in "AEIOUY" for c in up) / len(up) < 0.25


def _wrap_carries_secret(inner):
    # 包壳值壳里夹带的密钥段：带已知密钥前缀，或按非字母数字切开后有一段 16 位以上十六进制 / 像随机串
    if KEY_PREFIX_ANY_RE.search(inner):
        return True
    for seg in WRAP_SEG_SPLIT_RE.split(inner):
        if len(seg) >= 16 and HEX_LONG_RE.fullmatch(seg):
            return True
        if _wrap_seg_random(seg):
            return True
    return False


def _secret_value(v):
    if not v or len(v) < 8 or any(ch.isspace() for ch in v):
        return False
    if any(ch in v for ch in "$(){}") or "\\" in v or not v.isascii():
        return False
    if v.startswith("npm_") and _is_lower_ident(v):
        return False
    if KEY_PREFIX_FULL_RE.match(v):
        return True
    # 包壳且壳里是全大写常量名的值：是不是占位只认收紧后的壳内判法，不吃下面的通用占位词放行（[[PLACEHOLDER_<随机高熵段]] 这种夹带照样拦）
    inner = _wrap_inner(v)
    if inner and UPPER_CONST_RE.match(inner):
        return not _is_upper_const_name(v)
    # 壳里夹了小写、数字或连字符的（[[FAKE_API_KEY_<hex>]]、[[PLACEHOLDER_<随机串>]]、[[EXAMPLE_sk_live_…]]）：先查壳里有没有密钥段，
    # 有就拦，不许因为壳里带个占位词就掉进下面的放行（v0.17 红队 T02）；没夹带的可读包壳占位（<your-api-key>）照常往下走
    if inner and _wrap_carries_secret(inner):
        return True
    if PLACEHOLDER_WORD_RE.search(v):
        return False
    if HEX_LONG_RE.match(v):
        return True
    if _is_ua_value(v):
        return False
    if _is_upper_const_name(v) or _is_lower_ident(v):
        return False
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


def _quoted_concat_value(line, pos):
    rest = line[pos:].lstrip()
    parts = []
    while rest and rest[0] in "\"'":
        q = rest[0]
        i = 1
        while i < len(rest) and rest[i] != q:
            if rest[i] == "\\":
                return None
            i += 1
        if i >= len(rest):
            return None
        parts.append(rest[1:i])
        rest = rest[i + 1:].lstrip()
        if not rest:
            break
        if rest[0] != "+":
            return None
        rest = rest[1:].lstrip()
        if not rest or rest[0] not in "\"'":
            return None
    if len(parts) < 2 or rest:
        return None
    return "".join(parts)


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


def _mask_data_cf_beacon(text):
    def mask_kv(s):
        return "".join(ch if ch in "\r\n" else " " for ch in s)

    def repl(m):
        try:
            obj = json.loads(m.group(2))
        except (ValueError, TypeError):
            return m.group(0)
        token = obj.get("token") if isinstance(obj, dict) else None
        if not isinstance(token, str) or not BEACON_TOKEN_RE.match(token):
            return m.group(0)
        raw = m.group(0)
        masked = BEACON_TOKEN_KV_RE.sub(lambda kv: mask_kv(kv.group(0)), m.group(2))
        start = m.start(2) - m.start(0)
        end = m.end(2) - m.start(0)
        return raw[:start] + masked + raw[end:]
    return DATA_CF_BEACON_RE.sub(repl, text)


def _scan_text(path, lineno, line, findings, is_code, is_shell=False):
    if "fac-sanitize-ok" in line:
        return
    if _private_key_header(line):
        findings.append((path, lineno, "私钥头"))
    if _url_secret(line):
        findings.append((path, lineno, "URL 里的口令"))
    for m in KEY_PREFIX_ANY_RE.finditer(line):
        tok = m.group(0)
        if tok.startswith("npm_") and _is_lower_ident(tok):
            continue
        findings.append((path, lineno, "token/API key"))
        break
    for m in ASSIGN_KEY_RE.finditer(line):
        v = _rhs_value(line, m.end(), is_code, is_shell)
        if not v:
            v = _quoted_concat_value(line, m.end())
        if v and _secret_value(v):
            findings.append((path, lineno, "token/API key 赋值"))
            break


def _scan_bytes(path, data, findings):
    if b"\0" in data[:8192]:
        return
    raw = data.decode("utf-8", "replace")
    is_code = _is_code_file(path, raw)
    is_shell = _is_shell_file(path, raw)
    text = _mask_data_cf_beacon(raw)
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


def _git_ls_files(root, args):
    p = run_git(args, root)
    return [os.fsdecode(x) for x in p.stdout.split(b"\0") if x]


def _walk_scan(base, findings, root_dir, skip_fixtures, allow_entries):
    for dp, ds, fs in os.walk(base):
        # 跳过 .git 内部庞大的对象库/日志；但 .git/config 可能带口令远程地址，必须照常扫（顶层和嵌套子仓都覆盖）
        for gd in sorted(d for d in ds if d == ".git"):
            cfg = os.path.join(dp, gd, "config")
            if os.path.islink(cfg) or not os.path.isfile(cfg):
                continue
            shown_cfg = _shown_path(cfg, root_dir)
            if _path_exempt(shown_cfg, skip_fixtures, allow_entries):
                continue
            _scan_file(cfg, shown_cfg, findings)
        ds[:] = sorted(d for d in ds if d != ".git")
        for fn in sorted(fs):
            p = os.path.join(dp, fn)
            if os.path.islink(p):
                continue
            shown = _shown_path(p, root_dir)
            if _path_exempt(shown, skip_fixtures, allow_entries):
                continue
            _scan_file(p, shown, findings)


def _scan_git_root(base, findings, root_dir, skip_fixtures, allow_entries):
    shown_root = root_dir if root_dir is not None else base
    try:
        top_out = run_git(["rev-parse", "--show-toplevel"], base).stdout
        toplevel = os.fsdecode(top_out).strip()
        if not toplevel or os.path.realpath(toplevel) != os.path.realpath(base):
            raise RuntimeError("toplevel 与根目录不一致")
        tracked = set(_git_ls_files(base, ["ls-files", "-z", "--cached"]))
        all_files = _git_ls_files(base, ["ls-files", "-z", "--cached", "--others", "--exclude-standard"])
    except (RuntimeError, OSError, ValueError):
        # fail-closed：退回全目录扫描，跳过 .git 内部、扫 .git/config，照常扫 _tmp/
        print("提示：git 枚举失败，已退回全目录扫描", file=sys.stderr)
        _walk_scan(base, findings, shown_root, skip_fixtures, allow_entries)
        return
    tracked_tmp = any(rel.split("/", 1)[0] == "_tmp" for rel in tracked)
    for rel in all_files:
        if rel not in tracked and not tracked_tmp and rel.split("/", 1)[0] == "_tmp":
            continue
        full = os.path.join(base, rel.replace("/", os.sep))
        if os.path.islink(full):
            continue
        if os.path.isdir(full):
            # 未跟踪的嵌套 git 仓等目录条目：递归全扫（跳过 .git 内部、扫 .git/config）
            _walk_scan(full, findings, shown_root, skip_fixtures, allow_entries)
            continue
        if not os.path.isfile(full):
            continue
        shown = _shown_path(full, shown_root)
        if _path_exempt(shown, skip_fixtures, allow_entries):
            continue
        _scan_file(full, shown, findings)


def scan_paths(paths, findings, root_dir=None, skip_fixtures=False, allow_entries=(), git_enum=True):
    for base in paths:
        # 仓库根无显式路径且未加 --all：用 git 枚举，遵循 git 标准忽略规则
        if (git_enum and os.path.isdir(base) and not os.path.islink(base)
                and os.path.exists(os.path.join(base, ".git"))
                and (root_dir is None or os.path.abspath(base) == os.path.abspath(root_dir))):
            _scan_git_root(base, findings, root_dir, skip_fixtures, allow_entries)
            continue
        if os.path.isfile(base) or os.path.islink(base):
            shown = _shown_path(base, root_dir)
            if _path_exempt(shown, skip_fixtures, allow_entries):
                continue
            _scan_file(base, shown, findings)
        elif os.path.isdir(base):
            _walk_scan(base, findings, root_dir, skip_fixtures, allow_entries)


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


def _safe_display(s):
    try:
        return os.fsencode(s).decode("utf-8", "backslashreplace")
    except Exception:
        return s


def report(findings):
    if not findings:
        return 0
    seen = set()
    for path, line, kind in findings:
        key = (path, line, kind)
        if key in seen:
            continue
        seen.add(key)
        print("敏感内容：%s:%d: %s" % (_safe_display(path), line, kind), file=sys.stderr)
    print("脱敏扫描命中 %d 处，已拦下（不打印密钥原文）" % len(seen), file=sys.stderr)
    return 2


def make_snapshot(root, rev, repo="", manifest="", msg=""):
    text = read_manifest_text(root, rev, manifest, repo)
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
            payload = b"\0".join(os.fsencode(x) for x in drop) + b"\0"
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
    opts = {"cmd": "", "root": "", "rev": "", "repo": "", "manifest": "", "paths": [], "help": False, "all": False}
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
        elif a == "--all":
            opts["all"] = True
            i += 1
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
        if not os.path.exists(root):
            print("sanitize scan 失败：--root 指向的路径不存在：%s" % root, file=sys.stderr)
            return 2
        explicit = []
        for p in o["paths"]:
            t = p if os.path.isabs(p) else os.path.join(root, p)
            if not os.path.lexists(t):
                print("扫描路径不存在：%s" % _safe_display(p), file=sys.stderr)
                return 2
            explicit.append(t)
        findings = []
        try:
            allow_entries = read_allow_entries(root, o["rev"], o["repo"])
            if o["rev"]:
                scan_tree(root, o["rev"], findings, o["repo"], True, allow_entries)
            else:
                targets = explicit or [root]
                root_dir = root if os.path.isdir(root) else None
                is_repo = bool(root_dir) and os.path.exists(os.path.join(root, ".git"))
                git_enum = not o["all"] and not o["paths"]
                scan_paths(targets, findings, root_dir, is_repo, allow_entries, git_enum=git_enum)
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
            text = read_manifest_text(root, o["rev"], o["manifest"], o["repo"])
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
