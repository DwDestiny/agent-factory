#!/usr/bin/env python3
# 令牌野色值静态扫描：扫描新增/修改前端样式行里的硬编码颜色与写死超宽宽度属性（像素值）。
import bisect
import os
import re
import subprocess
from pathlib import Path

from . import common

FRONT_EXTS = {".css", ".scss", ".less", ".tsx", ".jsx", ".vue", ".html"}
RULE_ALIASES = {
    "hex": {"hex", "#hex", "color", "color-hex", "wild-color", "hardcoded-color", "野色值", "色值", "*"},
    "rgb": {"rgb", "rgba", "color", "color-rgb", "wild-color", "hardcoded-color", "野色值", "色值", "*"},
    "hsl": {"hsl", "hsla", "color", "color-hsl", "wild-color", "hardcoded-color", "野色值", "色值", "*"},
    "width": {"width", "wide", "wide-width", "width-px", "wide-px", "pixel", "超宽", "超宽像素", "宽度", "写死超宽像素", "*"},
    "host-token-override": {"host-token-override", "host-token", "host-override", "token-override", "宿主令牌", "宿主覆盖", "*"},
    "hand-drawn-brand": {"hand-drawn-brand", "brand", "brand-svg", "hand-drawn", "手画品牌", "品牌", "*"},
}
ALL_RULE_NAMES = set().union(*RULE_ALIASES.values())
COLOR_RULES = [
    ("hex", "野色值", re.compile(r"#[0-9a-fA-F]{3,8}\b")),
    ("rgb", "野色值", re.compile(r"rgba?\([^)]*\)?", re.I)),
    ("hsl", "野色值", re.compile(r"hsla?\([^)]*\)?", re.I)),
]
# 写死超宽宽度属性（width/min-width/max-width/inline-size 及对应 TSX 属性：width/minWidth/maxWidth/inlineSize/minInlineSize/maxInlineSize）
WIDE_CSS_PROPS = {"width", "min-width", "max-width", "inline-size"}
WIDE_JS_PROPS = {"width", "minWidth", "maxWidth", "inlineSize", "minInlineSize", "maxInlineSize"}
URL_RE = re.compile(r"url\(\s*(?:'[^']*'|\"[^\"]*\"|[^)]*)\)", re.I)
MEDIA_RE = re.compile(r"@media\b[^{;]*", re.I)


def effective_ext(path):
    suf = path.suffix.lower()
    if suf == ".bak":
        base = Path(path.stem).suffix.lower()
        if base in FRONT_EXTS:
            return base
    return suf


def is_frontend_file(path):
    return effective_ext(path) in FRONT_EXTS


def load_whitelist(root):
    p = Path(root) / ".factory" / "ui-tokens-ok"
    entries = []
    try:
        lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return entries
    for raw in lines:
        s = raw.strip()
        if not s or s.startswith("#"):
            continue
        path_part, rule = s, ""
        if ":" in s:
            lhs, rhs = s.rsplit(":", 1)
            rhs = rhs.strip().lower()
            if rhs in ALL_RULE_NAMES:
                path_part, rule = lhs.strip(), rhs
        path_part = path_part.replace("\\", "/")
        if path_part.startswith("./"):
            path_part = path_part[2:]
        if path_part:
            entries.append((path_part, rule))
    return entries


def _boundary_match(value, prefix):
    return value == prefix or value.startswith(prefix.rstrip("/") + "/")


def is_whitelisted(rel, abs_path, rule, entries):
    reln = rel.replace("\\", "/")
    absn = str(abs_path).replace("\\", "/")
    aliases = RULE_ALIASES.get(rule, {rule})
    for prefix, wr in entries:
        if prefix.startswith("/"):
            if not _boundary_match(absn, prefix):
                continue
        elif not _boundary_match(reln, prefix):
            continue
        if not wr or wr == "*" or wr in aliases:
            return True
    return False


def git_run(repo, *args):
    try:
        r = subprocess.run(["git", "-C", str(repo), "-c", "core.quotepath=false"] + list(args),
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True)
    except OSError:
        return None
    return r


def git_repo_of(target):
    start = target if target.is_dir() else target.parent
    r = git_run(start, "rev-parse", "--show-toplevel")
    if r is not None and r.returncode == 0 and r.stdout.strip():
        return Path(r.stdout.strip())
    return None


def parse_diff_added(out):
    added = {}
    cur = None
    new_line = 0
    for line in out.splitlines():
        if line.startswith("+++ "):
            p = line[4:].strip()
            if p == "/dev/null":
                cur = None
                continue
            if p.startswith("b/"):
                p = p[2:]
            cur = p
            added.setdefault(cur, set())
        elif line.startswith("@@ "):
            m = re.search(r"\+(\d+)(?:,(\d+))?", line)
            if m:
                new_line = int(m.group(1))
        elif line.startswith("+") and not line.startswith("+++"):
            if cur is not None:
                added[cur].add(new_line)
            new_line += 1
        elif line.startswith(" "):
            new_line += 1
        elif line.startswith("-") and not line.startswith("---"):
            pass
    return added


def diff_base_for(repo, root_cfg, explicit_base):
    if explicit_base:
        r = git_run(repo, "rev-parse", "--verify", "%s^{commit}" % explicit_base)
        if r is None or r.returncode != 0:
            return None, "基准提交找不到：%s" % explicit_base
        return explicit_base, None
    head = git_run(repo, "rev-parse", "--verify", "HEAD^{commit}")
    if head is None or head.returncode != 0:
        return "", None
    base_branch = common.read_config(root_cfg).get("FAC_BASE", "main").strip() or "main"
    refs = ["origin/" + base_branch, base_branch, "origin/main", "main", "origin/master", "master"]
    for ref in refs:
        r = git_run(repo, "rev-parse", "--verify", "%s^{commit}" % ref)
        if r is None or r.returncode != 0:
            continue
        mb = git_run(repo, "merge-base", ref, "HEAD")
        if mb is not None and mb.returncode == 0 and mb.stdout.strip():
            return mb.stdout.strip(), None
    return "HEAD", None


def strip_block_comments(text):
    text = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)
    return re.sub(r"<!--.*?-->", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)


def strip_line_comment(line, ext):
    if ext in (".scss", ".less", ".tsx", ".jsx", ".vue", ".html"):
        line = re.sub(r"(^|[\s;{(,])(//.*)$", lambda m: m.group(1) + " " * len(m.group(2)), line)
    return line


def clean_style_text(text):
    text = re.sub(r"(?<![\w-])--[A-Za-z0-9_-]+\s*:[^;{}]*;?", " ", text)
    return re.sub(r"var\(\s*--[^)]*\)", " ", text)


def style_chunks_for_file(text, ext):
    masked = strip_block_comments(text)
    result = {}

    def add(no, chunk, mode):
        chunk = chunk.strip()
        if chunk:
            result.setdefault(no, []).append((mode, chunk))

    if ext in (".css", ".scss", ".less"):
        for no, line in enumerate(masked.splitlines(), 1):
            add(no, strip_line_comment(line, ext), "css")
        return result
    line_starts = [0]
    for i, ch in enumerate(masked):
        if ch == "\n":
            line_starts.append(i + 1)

    def line_of(pos):
        return bisect.bisect_right(line_starts, pos)

    def add_lines(start_line, body, mode):
        for j, part in enumerate(body.split("\n")):
            add(start_line + j, strip_line_comment(part, ext), mode)

    for m in re.finditer(r"<style\b[^>]*>(.*?)</style\s*>", masked, flags=re.I | re.S):
        add_lines(line_of(m.start(1)), masked[m.start(1):m.end(1)], "css")
    for m in re.finditer(r"(?<![\w:-])style\s*=\s*(\"([^\"]*)\"|'([^']*)')", masked, flags=re.I):
        g = 2 if m.group(2) is not None else 3
        add_lines(line_of(m.start(g)), m.group(g), "css")
    for m in re.finditer(r"(?<![\w:-])style\s*=\s*\{\s*\{", masked):
        start = m.end()
        depth = 2
        end = len(masked)
        i = start
        while i < len(masked):
            if masked[i] == "{":
                depth += 1
            elif masked[i] == "}":
                if depth == 2:
                    end = i
                    break
                depth -= 1
            i += 1
        add_lines(line_of(start), masked[start:end], "js")
    return result


def mask_urls(text):
    return URL_RE.sub(lambda m: " " * len(m.group(0)), text)


def split_top_level(text, sep):
    parts, buf, quote, depth, i = [], [], None, 0, 0
    n = len(text)
    while i < n:
        c = text[i]
        if quote:
            buf.append(c)
            if c == "\\" and i + 1 < n:
                buf.append(text[i + 1])
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in "'\"`":
            quote = c
            buf.append(c)
        elif c in "([{":
            depth += 1
            buf.append(c)
        elif c in ")]}":
            if depth > 0:
                depth -= 1
            buf.append(c)
        elif c == sep and depth == 0:
            parts.append("".join(buf))
            buf = []
        else:
            buf.append(c)
        i += 1
    parts.append("".join(buf))
    return parts


def split_prop_value(decl):
    quote, depth, i = None, 0, 0
    n = len(decl)
    while i < n:
        c = decl[i]
        if quote:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in "'\"`":
            quote = c
        elif c in "([{":
            depth += 1
        elif c in ")]}":
            if depth > 0:
                depth -= 1
        elif c == ":" and depth == 0:
            return decl[:i].strip(), decl[i + 1:].strip()
        i += 1
    return None, None


def css_declarations(text):
    text = MEDIA_RE.sub(lambda m: " " * len(m.group(0)), text)
    if "{" in text:
        depth, cur, segs, quote, i = 0, [], [], None, 0
        n = len(text)
        while i < n:
            c = text[i]
            if quote:
                if depth > 0:
                    cur.append(c)
                if c == "\\" and i + 1 < n:
                    if depth > 0:
                        cur.append(text[i + 1])
                    i += 2
                    continue
                if c == quote:
                    quote = None
            elif c in "'\"`":
                quote = c
                if depth > 0:
                    cur.append(c)
            elif c == "{":
                cur = []
                depth += 1
            elif c == "}":
                if depth > 0:
                    if cur:
                        segs.append("".join(cur))
                        cur = []
                    depth -= 1
            elif c == ";" and depth > 0:
                if cur:
                    segs.append("".join(cur))
                    cur = []
            elif depth > 0:
                cur.append(c)
            i += 1
        if depth > 0 and cur:
            segs.append("".join(cur))
        raw_segments = segs
    else:
        raw_segments = [text.replace("}", " ")]
    decls = []
    for seg in raw_segments:
        for decl in split_top_level(seg, ";"):
            prop, val = split_prop_value(decl)
            if prop and val is not None:
                decls.append((prop, val))
    return decls


def js_declarations(text):
    decls = []
    for part in split_top_level(text, ","):
        prop, val = split_prop_value(part)
        if not prop or val is None:
            continue
        prop = prop.strip().strip("'\"`").strip()
        if prop:
            decls.append((prop, val))
    return decls


def width_match_css(prop, value):
    if prop.strip().lower() not in WIDE_CSS_PROPS:
        return None
    m = re.match(r"^([1-9]\d{3,})(?:\.\d+)?px\b", value.strip(), re.I)
    return m.group(0) if m else None


def width_match_js(prop, value):
    if prop.strip() not in WIDE_JS_PROPS:
        return None
    m = re.match(r"""^['"]?\s*([1-9]\d{3,})(?:\.\d+)?\s*(px)?\s*['"]?$""", value.strip(), re.I)
    if not m:
        return None
    return m.group(1) + ("px" if m.group(2) else "")


def scan_file_styles(path, added_lines, rel, root_cfg, whitelist):
    ext = effective_ext(path)
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    orig_lines = text.splitlines()
    style_map = style_chunks_for_file(text, ext)
    out = []
    for no in sorted(added_lines):
        chunks = style_map.get(no)
        if not chunks:
            continue
        snippet = orig_lines[no - 1].strip() if 0 < no <= len(orig_lines) else chunks[0][1].strip()
        if len(snippet) > 240:
            snippet = snippet[:237] + "..."
        for mode, raw in chunks:
            if raw.lstrip().startswith("//"):
                continue
            cleaned = clean_style_text(raw)
            decls = css_declarations(cleaned) if mode == "css" else js_declarations(cleaned)
            for prop, val in decls:
                color_text = mask_urls(val)
                for rule, label, rx in COLOR_RULES:
                    if is_whitelisted(rel, path, rule, whitelist):
                        continue
                    for m in rx.finditer(color_text):
                        out.append({
                            "file": rel, "line": no, "rule": rule, "kind": label,
                            "match": m.group(0), "snippet": snippet,
                        })
                wm = width_match_css(prop, val) if mode == "css" else width_match_js(prop, val)
                if wm and not is_whitelisted(rel, path, "width", whitelist):
                    out.append({
                        "file": rel, "line": no, "rule": "width", "kind": "写死超宽像素",
                        "match": wm, "snippet": snippet,
                    })
    return out


def collect_tokens_violations(target, root_cfg, base_arg, host_opts=None):
    whitelist = load_whitelist(root_cfg)
    host_opts = host_opts or {}
    cli_host_tokens_raw = host_opts.get("--host-tokens") or []
    cli_host_tokens = [x for x in cli_host_tokens_raw if str(x).strip()]
    cli_brand_allow = host_opts.get("--brand-allow") or []
    cli_host_mode = str(host_opts.get("--mode") or "").strip().lower() == "host-extend"
    hcfg = common.load_host_config(root_cfg)
    if hcfg["errors"]:
        return None, "；".join(hcfg["errors"])
    host_extend = bool(cli_host_tokens_raw) or cli_host_mode or hcfg["mode"] == "host-extend"
    host_paths, brand_allow, host_vars = [], [], {}
    if host_extend:
        token_items = list(hcfg.get("host_token_entries") or [])
        if not token_items and hcfg.get("host_tokens"):
            fallback = "、".join(hcfg.get("host_tokens_sources") or []) or ".factory/ui-host.json"
            token_items = [(x, fallback) for x in hcfg["host_tokens"]]
        token_items += [(x, "命令行 --host-tokens") for x in cli_host_tokens]
        host_paths = [common.resolve_under(raw, root_cfg, target)
                      for raw, _ in token_items]
        path_errors = []
        for (raw, source), hp in zip(token_items, host_paths):
            err = common.validate_host_token_path(
                raw, hp, source, root_cfg, hcfg.get("module_dirs_resolved") or [])
            if err and err not in path_errors:
                path_errors.append(err)
        if path_errors:
            return None, "；".join(path_errors)
        if not host_paths:
            srcs = list(hcfg.get("mode_sources") or [])
            if cli_host_mode:
                srcs.append("命令行 --mode host-extend")
            if cli_host_tokens_raw and not cli_host_tokens:
                srcs.append("命令行 --host-tokens")
            where = "、".join(srcs) or "配置"
            msg = ("生效模式 host-extend（来自 %s）缺少有效的 host_tokens："
                   "未声明、写了空串/空列表或未传 --host-tokens，请登记宿主令牌 CSS 路径" % where)
            decl = "、".join(hcfg.get("host_tokens_sources") or [])
            if decl:
                msg += "（host_tokens 声明位置：%s）" % decl
            return None, msg
        brand_allow = hcfg["brand_allow"] + cli_brand_allow
        host_vars, host_errors = common.load_host_vars(host_paths, root_cfg)
        if host_errors:
            return None, "；".join(host_errors)
    host_baselines = {p.resolve() for p in host_paths}
    module_dirs = [Path(x) for x in (hcfg.get("module_dirs_resolved") or [])]

    def in_module_dirs(path):
        if not module_dirs:
            return True
        try:
            rp = path.resolve()
        except OSError:
            return False
        for md in module_dirs:
            try:
                rp.relative_to(md)
                return True
            except ValueError:
                continue
        return False
    repo = git_repo_of(target)
    additions = {}
    base_desc = "全目录"
    if repo is None:
        t = target if target.is_dir() else target.parent
        for dp, dirs, fns in os.walk(t):
            dirs[:] = [d for d in dirs if d not in (".git", "node_modules", "__pycache__")]
            for fn in fns:
                p = Path(dp) / fn
                if is_frontend_file(p):
                    try:
                        n = len(p.read_text(encoding="utf-8", errors="replace").splitlines())
                    except OSError:
                        continue
                    additions[p] = set(range(1, n + 1))
    else:
        base, err = diff_base_for(repo, root_cfg, base_arg)
        if err:
            return None, err
        scope = None
        try:
            rs = target.relative_to(repo).as_posix()
            if rs and rs != ".":
                scope = rs
        except ValueError:
            scope = None
        if base == "":
            base_desc = "未提交（无 HEAD）"
            args = ["ls-files", "-z"]
            if scope:
                args += ["--", scope]
            for rel in _git_lines(repo, *args):
                p = repo / rel
                if p.is_file() and is_frontend_file(p):
                    try:
                        n = len(p.read_text(encoding="utf-8", errors="replace").splitlines())
                    except OSError:
                        continue
                    additions[p] = set(range(1, n + 1))
        else:
            base_desc = base
            args = ["diff", "--unified=0", "--no-color", "--no-ext-diff", "--no-textconv", base]
            if scope:
                args += ["--", scope]
            r = git_run(repo, *args)
            if r is None:
                return None, "git 调用不了"
            if r.returncode != 0:
                return None, "git diff 失败：%s" % (r.stderr.strip() or r.returncode)
            for rel, lines in parse_diff_added(r.stdout).items():
                p = repo / rel
                if is_frontend_file(p) and p.is_file():
                    additions.setdefault(p, set()).update(lines)
        # 新增但未跟踪的文件也要扫
        args = ["ls-files", "--others", "--exclude-standard", "-z"]
        if scope:
            args += ["--", scope]
        for rel in _git_lines(repo, *args):
            p = repo / rel
            if p.is_file() and is_frontend_file(p):
                try:
                    n = len(p.read_text(encoding="utf-8", errors="replace").splitlines())
                except OSError:
                    continue
                additions.setdefault(p, set()).update(range(1, n + 1))
    if host_extend:
        design_dir = Path(root_cfg) / ".factory" / "design"
        if design_dir.is_dir():
            for dp, dirs, fns in os.walk(design_dir):
                dirs[:] = [d for d in dirs if d not in (".git", "node_modules", "__pycache__")]
                for fn in fns:
                    p = Path(dp) / fn
                    if is_frontend_file(p) and p not in additions:
                        try:
                            n = len(p.read_text(encoding="utf-8", errors="replace").splitlines())
                        except OSError:
                            continue
                        additions[p] = set(range(1, n + 1))
    violations = []
    for path, lines in sorted(additions.items(), key=lambda kv: str(kv[0])):
        if host_extend:
            if path.resolve() in host_baselines:
                continue
        elif re.match(r"^tokens\.", path.name, re.I):
            continue
        try:
            rel = path.resolve().relative_to(Path(root_cfg).resolve()).as_posix()
        except ValueError:
            try:
                rel = path.resolve().relative_to(repo.resolve()).as_posix() if repo else str(path)
            except ValueError:
                rel = str(path)
        violations.extend(scan_file_styles(path, lines, rel, root_cfg, whitelist))
        if not host_extend:
            continue
        if not in_module_dirs(path):
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        ext = effective_ext(path)
        for v in common.scan_host_token_defs(text, lines, host_vars, rel, ext):
            if not is_whitelisted(rel, path, "host-token-override", whitelist):
                violations.append(v)
        if common.is_path_listed(rel, path, brand_allow, root_cfg, target):
            continue
        for v in common.scan_brand_svgs(text, lines, rel, ext):
            if not is_whitelisted(rel, path, "hand-drawn-brand", whitelist):
                violations.append(v)
    return (violations, base_desc, host_extend), None


def _git_lines(repo, *args):
    r = git_run(repo, *args)
    if r is None or r.returncode != 0:
        return []
    if "-z" in args:
        return [x for x in r.stdout.split("\0") if x]
    return [x.strip() for x in r.stdout.splitlines() if x.strip()]


def cmd_tokens(opts, pos):
    as_json = bool(opts.get("--json"))
    if len(pos) != 1:
        return common.usage_error("tokens 要写一个 <工作树或目录>", as_json)
    target = Path(pos[0]).resolve()
    root_cfg = Path(opts.get("--root")).resolve() if opts.get("--root") else (git_repo_of(target) or common.ancestor_root(target))
    why = common.bypass_reason(root_cfg)
    if why:
        common.emit(as_json, {"ok": True, "bypass": why, "root": str(root_cfg)}, ["放行：" + why])
        return 0
    raw_mode = opts.get("--mode") or os.environ.get("FAC_UI_TOKEN_GATE") or common.read_config(root_cfg).get("FAC_UI_TOKEN_GATE") or "strict"
    mode = str(raw_mode).strip().lower()
    if mode == "host-extend":
        opts["--mode"] = "host-extend"
        mode = "strict"
    if mode not in ("strict", "warn"):
        return common.usage_error("--mode 只能是 strict、warn 或 host-extend，现在是：%s" % raw_mode, as_json)
    if not target.exists():
        return common.usage_error("目录不存在：%s" % target, as_json)
    res, err = collect_tokens_violations(target, root_cfg, opts.get("--base"), opts)
    if err:
        return common.usage_error(err, as_json)
    violations, base_desc, host_extend = res
    ok = (not violations) if mode == "strict" else True
    data = {"ok": ok, "bypass": None, "root": str(root_cfg), "mode": mode,
            "base": base_desc, "host_extend": host_extend, "violations": violations}
    if not violations:
        if host_extend:
            lines = ["令牌合规扫描通过：没有发现硬编码野色值、写死超宽像素或宿主扩展违规（模式：%s）" % mode]
        else:
            lines = ["令牌合规扫描通过：没有发现硬编码野色值或写死超宽像素（模式：%s）" % mode]
    else:
        head = "令牌合规扫描发现 %d 处违规（%s 模式%s）：" % (
            len(violations), mode, "拦截" if mode == "strict" else "只警告不拦截")
        lines = [head]
        for v in violations:
            detail = "  %s:%d [%s] %s —— %s" % (v["file"], v["line"], v["rule"], v["match"], v["snippet"])
            if v["rule"] == "host-token-override":
                detail += "（宿主基线：%s）" % v.get("host_file", "")
            elif v["rule"] == "hand-drawn-brand":
                detail += "（%s）" % v.get("hint", "改从宿主官方品牌组件导入")
            lines.append(detail)
        if mode == "warn":
            lines.append("提醒：请改用 tokens.* / CSS 变量（var(--...)），或在 .factory/ui-tokens-ok 登记白名单。")
        else:
            lines.append("补救：改用 tokens.* / CSS 变量（var(--...)），或在 .factory/ui-tokens-ok 按文件前缀或 路径:规则 放行。")
        if host_extend:
            lines.append("宿主扩展：禁重定义宿主 :root 令牌；品牌 Logo 改从宿主官方品牌组件导入，不手画山寨 SVG。")
    common.emit(as_json, data, lines)
    return 0 if ok else 2
