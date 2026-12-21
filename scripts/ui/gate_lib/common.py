#!/usr/bin/env python3
# 界面硬闸的公共工具：配置读取、放行开关、路径根定位、命令行解析与输出。
import bisect
import json
import os
import re
import sys
from pathlib import Path

DESKTOP_MIN = 1280
MOBILE_MAX = 430


def read_config(root):
    cfg = {}
    p = Path(root) / ".factory" / "config"
    try:
        lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return cfg
    for raw in lines:
        s = raw.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        k, v = k.strip(), v.strip()
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            v = v[1:-1]
        if k:
            cfg[k] = v
    return cfg


def setting(root, key):
    v = os.environ.get(key)
    if v is not None and v.strip() != "":
        return v.strip()
    return read_config(root).get(key, "").strip()


def bypass_reason(root):
    ui = setting(root, "FAC_UI").lower()
    if ui in ("no", "off", "false", "0"):
        return "FAC_UI=no（纯命令行项目，界面硬闸自动放行）"
    design = setting(root, "FAC_UI_DESIGN").lower()
    if design in ("off", "no", "false", "0"):
        return "FAC_UI_DESIGN=off（设计硬闸已关闭，自动放行）"
    return ""


def has_marker(d):
    return (d / ".factory").exists() or (d / ".git").exists()


def ancestor_root(start):
    p = Path(start).resolve()
    if p.is_file():
        p = p.parent
    for d in [p] + list(p.parents):
        if has_marker(d):
            return d
    return p


def emit(as_json, data, lines):
    if as_json:
        print(json.dumps(data, ensure_ascii=False, indent=2))
    else:
        for line in lines:
            print(line)


def parse_args(argv, flags, values, multi=()):
    opts, pos, i = {}, [], 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            return None, None, "help"
        if a == "--":
            pos.extend(argv[i + 1:])
            break
        if a.startswith("--"):
            name, eq, val = a.partition("=")
            if name in flags:
                if eq:
                    return None, None, "参数不接受值：%s" % name
                opts[name] = True
            elif name in values:
                if not eq:
                    i += 1
                    if i >= len(argv):
                        return None, None, "%s 后面要写值" % name
                    val = argv[i]
                if name in multi:
                    opts.setdefault(name, []).append(val)
                else:
                    opts[name] = val
            else:
                return None, None, "不认识的参数：%s" % a
        elif a.startswith("-") and a != "-":
            return None, None, "不认识的参数：%s" % a
        else:
            pos.append(a)
        i += 1
    return opts, pos, None


def split_command(argv, subs):
    """返回 (sub, rest, lead, err, help_flag)。开头的 --json/--root 也认。"""
    i, lead = 0, {}
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            return None, None, lead, None, True
        if a == "--json":
            lead["--json"] = True
            i += 1
        elif a == "--root" or a.startswith("--root="):
            if a == "--root":
                if i + 1 >= len(argv):
                    return None, None, lead, "--root 后面要写值", False
                lead["--root"] = argv[i + 1]
                i += 2
            else:
                lead["--root"] = a.split("=", 1)[1]
                i += 1
        elif a.startswith("-"):
            return None, None, lead, "不认识的参数：%s" % a, False
        else:
            break
    if i >= len(argv):
        return None, None, lead, None, False
    sub = argv[i]
    if sub not in subs:
        return None, None, lead, "不认识的子命令：%s（有这些：%s）" % (sub, "、".join(subs)), False
    return sub, argv[i + 1:], lead, None, False


def usage_error(msg, as_json=False):
    if as_json:
        print(json.dumps({"ok": False, "error": msg}, ensure_ascii=False))
    else:
        print("fac ui gate：" + msg, file=sys.stderr)
    return 2


# ---- 宿主扩展（host-extend）配置与检测辅助 ----
HOST_ATTRS = {"aria-label", "class", "classname", "id", "data-testid", "data-brand", "title"}
BRAND_WORDS = {"brand", "logo", "lockup", "wordmark", "brandmark"}
HOST_MODES = ("greenfield", "host-extend")
HOST_CONFIG_KEYS = ("mode", "host_tokens", "brand_allow", "module_dirs")
HOST_PATH_KEYS = ("host_tokens", "brand_allow")
HOST_TOKEN_EXTS = (".css", ".scss", ".sass", ".less", ".pcss", ".styl")
LINE_COMMENT_EXTS = (".scss", ".less", ".tsx", ".jsx", ".vue", ".html")
VAR_DEF_RE = re.compile(r"(?<![\w-])(--[A-Za-z0-9_-]+)['\"]?\s*:")
SVG_RE = re.compile(r"<svg\b", re.I)
ATTR_RE = re.compile(r"([A-Za-z_:][-A-Za-z0-9_:.]*)(?:\s*=\s*(?:\"([^\"]*)\"|'([^']*)'|\{([^}]*)\}))?", re.S)
TITLE_RE = re.compile(r"<title\b[^>]*>(.*?)</title\s*>", re.I | re.S)
COMP_DEF_RE = re.compile(r"\b(?:function|class)\s+([A-Za-z_$][\w$]*)")
COMP_ARROW_RE = re.compile(r"\b(?:const|let|var)\s+([A-Z][A-Za-z0-9_$]*)\b[^=\n]*=\s*(?=\([^)]*\)\s*=>|function\b|[A-Za-z_$][\w$]*\s*=>|(?:React\.)?(?:memo|forwardRef)\()")
COMP_NAME_RE = re.compile(r"""\bname\s*:\s*['"]([^'"]+)['"]""")


def _parse_str_list(v, field, disp, errors):
    if isinstance(v, str):
        return [v] if v.strip() else []
    if isinstance(v, list):
        out = []
        bad = False
        for x in v:
            if not isinstance(x, str):
                bad = True
            elif x.strip():
                out.append(x)
        if bad:
            errors.append("%s 的 %s 必须是字符串或字符串列表（列表元素必须是字符串）" % (disp, field))
            return []
        return out
    errors.append("%s 的 %s 必须是字符串或字符串列表，实际是 %s" % (disp, field, type(v).__name__))
    return []


def _boundary_match(value, prefix):
    return value == prefix or value.startswith(prefix.rstrip("/") + "/")


def display_path(path, root):
    try:
        return Path(path).resolve().relative_to(Path(root).resolve()).as_posix()
    except (ValueError, OSError):
        return str(path)


def _config_display(path, root):
    try:
        return Path(path).relative_to(Path(root)).as_posix()
    except (ValueError, OSError):
        return display_path(path, root)


def _add_host_config_file(fp, root, cfg):
    disp = _config_display(fp, root)
    if fp.is_symlink() and not fp.exists():
        cfg["errors"].append("%s 是断链/悬空软链接，目标不存在或不可读" % disp)
        return None
    if fp.exists():
        if fp.is_file():
            return fp
        cfg["errors"].append("%s 必须是普通文件" % disp)
    return None


def _validate_module_dir(raw, root, disp, cfg):
    root_res = Path(root).resolve()
    cand = Path(raw)
    if not cand.is_absolute():
        cand = root_res / cand
    try:
        res = cand.resolve()
    except OSError:
        res = cand
    try:
        res.relative_to(root_res)
    except ValueError:
        cfg["errors"].append("%s 的 module_dirs 路径越出项目根：%s" % (disp, raw))
        return
    if not res.exists():
        cfg["errors"].append("%s 的 module_dirs 路径不存在：%s" % (disp, raw))
        return
    if not res.is_dir():
        cfg["errors"].append("%s 的 module_dirs 不是目录：%s" % (disp, raw))
        return
    val = str(res)
    if val not in cfg["module_dirs_resolved"]:
        cfg["module_dirs_resolved"].append(val)


def validate_host_token_path(raw, resolved, source, root, module_dirs_resolved=()):
    """校验单条 host_tokens：必须严格落在项目根内、仅样式表扩展名、不在 module_dirs 内。"""
    root_res = Path(root).resolve()
    cand = Path(resolved)
    if not cand.is_absolute():
        cand = root_res / cand
    try:
        res = cand.resolve()
    except OSError:
        res = cand
    try:
        res.relative_to(root_res)
        inside = res != root_res
    except ValueError:
        inside = False
    if not inside:
        return "%s 的 host_tokens 路径越出项目根：%s" % (source, raw)
    if not res.is_dir() and res.suffix.lower() not in HOST_TOKEN_EXTS:
        return "%s 的 host_tokens 仅支持样式表文件（%s）：%s" % (
            source, "、".join(HOST_TOKEN_EXTS), raw)
    for md in module_dirs_resolved or ():
        try:
            res.relative_to(Path(md).resolve())
        except ValueError:
            continue
        return "%s 的 host_tokens 路径位于 module_dirs 内，不能冒充宿主基线：%s" % (source, raw)
    return None


def load_host_config(root):
    """读 .factory/ui-host.json、.factory/design/*/host.json 与 .factory/ui.tsv 的 mode=host-extend。"""
    root = Path(root)
    cfg = {"mode": "greenfield", "host_tokens": [], "brand_allow": [], "module_dirs": [],
           "module_dirs_resolved": [], "mode_sources": [], "host_tokens_sources": [],
           "host_token_entries": [], "errors": []}
    files = []
    p = root / ".factory" / "ui-host.json"
    if p.is_symlink() or p.exists():
        fp = _add_host_config_file(p, root, cfg)
        if fp is not None:
            files.append(fp)
    design = root / ".factory" / "design"
    if design.is_dir():
        try:
            subs = sorted(design.iterdir())
        except OSError as exc:
            subs = []
            cfg["errors"].append("%s 读不了：%s" % (_config_display(design, root), exc))
        for sub in subs:
            if not sub.is_dir():
                continue
            hp = sub / "host.json"
            if hp.is_symlink() or hp.exists():
                fp = _add_host_config_file(hp, root, cfg)
                if fp is not None:
                    files.append(fp)
    for fp in files:
        disp = _config_display(fp, root)
        try:
            data = json.loads(fp.read_text(encoding="utf-8", errors="replace"))
        except (OSError, ValueError) as exc:
            cfg["errors"].append("%s 解析失败：%s" % (disp, exc))
            continue
        if not isinstance(data, dict):
            cfg["errors"].append("%s 必须是 JSON 对象" % disp)
            continue
        unknown = [str(k) for k in data.keys() if k not in HOST_CONFIG_KEYS]
        if unknown:
            cfg["errors"].append("%s 不认识的配置键：%s（合法键：%s）" % (
                disp, "、".join(unknown), "、".join(HOST_CONFIG_KEYS)))
        if "mode" in data:
            raw_mode = data["mode"]
            if raw_mode is None:
                cfg["errors"].append("%s 的 mode 显式写了 null，只允许 %s" % (
                    disp, " / ".join(HOST_MODES)))
            elif not isinstance(raw_mode, str):
                cfg["errors"].append("%s 的 mode 必须是字符串，只允许 %s（实际是 %s）" % (
                    disp, " / ".join(HOST_MODES), type(raw_mode).__name__))
            elif raw_mode not in HOST_MODES:
                shown = raw_mode if raw_mode != "" else '""'
                cfg["errors"].append("%s 不认识的 mode：%s（只允许 %s）" % (
                    disp, shown, " / ".join(HOST_MODES)))
            elif raw_mode == "host-extend":
                cfg["mode"] = "host-extend"
                if disp not in cfg["mode_sources"]:
                    cfg["mode_sources"].append(disp)
        if "host_tokens" in data and disp not in cfg["host_tokens_sources"]:
            cfg["host_tokens_sources"].append(disp)
        for key in HOST_PATH_KEYS:
            if key not in data:
                continue
            for raw in _parse_str_list(data[key], key, disp, cfg["errors"]):
                q = Path(raw)
                if not q.is_absolute() and not (root / q).exists() and (fp.parent / q).exists():
                    val = str((fp.parent / q).resolve())
                else:
                    val = raw
                cfg[key].append(val)
                if key == "host_tokens":
                    cfg["host_token_entries"].append((val, disp))
        if "module_dirs" in data:
            for raw in _parse_str_list(data["module_dirs"], "module_dirs", disp, cfg["errors"]):
                cfg["module_dirs"].append(raw)
                _validate_module_dir(raw, root, disp, cfg)
    for raw, source in cfg["host_token_entries"]:
        err = validate_host_token_path(
            raw, raw, source, root, cfg["module_dirs_resolved"])
        if err:
            cfg["errors"].append(err)
    tsv = root / ".factory" / "ui.tsv"
    if tsv.is_file():
        try:
            lines = tsv.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            lines = []
        for line in lines:
            if re.search(r"(?:^|[\s,;|\t])mode\s*[=:]\s*host-extend(?=$|[\s,;|\t])", line, re.I):
                cfg["mode"] = "host-extend"
                tsrc = _config_display(tsv, root)
                if tsrc not in cfg["mode_sources"]:
                    cfg["mode_sources"].append(tsrc)
                break
    return cfg


def resolve_under(raw, root, target):
    p = Path(raw)
    if p.is_absolute():
        return p.resolve()
    bases = [Path(root)]
    b2 = target if target.is_dir() else target.parent
    if b2 not in bases:
        bases.append(b2)
    for base in bases:
        cand = base / p
        if cand.exists():
            return cand.resolve()
    return (Path(root) / p).resolve()


def is_path_listed(rel, abs_path, prefixes, root, target):
    reln = rel.replace("\\", "/")
    absn = str(Path(abs_path).resolve()).replace("\\", "/")
    for raw in prefixes:
        if Path(raw).is_absolute():
            pabs = str(Path(raw).resolve()).replace("\\", "/")
            if _boundary_match(absn, pabs):
                return True
            continue
        s = raw.replace("\\", "/")
        if s.startswith("./"):
            s = s[2:]
        if _boundary_match(reln, s):
            return True
        pabs = str(resolve_under(raw, root, target)).replace("\\", "/")
        if _boundary_match(absn, pabs):
            return True
    return False


def extract_host_vars(host_paths, root):
    vars_map = {}
    for hp in host_paths:
        try:
            text = Path(hp).read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        text = re.sub(r"/\*.*?\*/", lambda m: " " * len(m.group(0)), text, flags=re.S)
        disp = display_path(hp, root)
        for m in VAR_DEF_RE.finditer(text):
            vars_map.setdefault(m.group(1), disp)
    return vars_map


def load_host_vars(host_paths, root):
    """严格读取宿主令牌：每条声明的路径必须存在、是文件、可读且至少定义一个 --* 变量。"""
    vars_map = {}
    errors = []
    seen = set()
    for hp in host_paths:
        p = Path(hp)
        disp = display_path(p, root)
        try:
            key = str(p.resolve())
        except OSError:
            key = str(p)
        if key in seen:
            continue
        seen.add(key)
        if not p.exists():
            errors.append("宿主令牌文件不存在：%s" % disp)
            continue
        if p.is_dir():
            errors.append("宿主令牌路径是目录：%s" % disp)
            continue
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError as exc:
            errors.append("宿主令牌文件读不了：%s（%s）" % (disp, exc))
            continue
        text = strip_line_comments(strip_scan_comments(text), p.suffix.lower())
        found = 0
        for m in VAR_DEF_RE.finditer(text):
            found += 1
            vars_map.setdefault(m.group(1), disp)
        if not found:
            errors.append("宿主令牌文件里没有 CSS 自定义变量（--*）：%s" % disp)
    return vars_map, errors


def strip_scan_comments(text):
    text = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)
    return re.sub(r"<!--.*?-->", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)


def strip_line_comments(text, ext):
    if ext not in LINE_COMMENT_EXTS:
        return text
    return "\n".join(
        re.sub(r"(^|[\s;{(,])(//.*)$", lambda m: m.group(1) + " " * len(m.group(2)), line)
        for line in text.split("\n")
    )


def scan_host_token_defs(text, added_lines, host_vars, rel, ext):
    if not host_vars:
        return []
    masked = strip_line_comments(strip_scan_comments(text), ext)
    orig_lines = text.splitlines()
    masked_lines = masked.splitlines()
    out = []
    for no in sorted(added_lines):
        if no < 1 or no > len(masked_lines):
            continue
        line = masked_lines[no - 1]
        for m in VAR_DEF_RE.finditer(line):
            var = m.group(1)
            if var not in host_vars:
                continue
            snippet = orig_lines[no - 1].strip() if no <= len(orig_lines) else line.strip()
            if len(snippet) > 240:
                snippet = snippet[:237] + "..."
            out.append({
                "file": rel, "line": no, "rule": "host-token-override",
                "kind": "宿主令牌覆写", "match": var, "snippet": snippet,
                "var": var, "host_file": host_vars[var],
            })
    return out


def brand_text_hit(text):
    if not text:
        return False
    if "品牌" in text or "徽标" in text:
        return True
    s = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", text)
    s = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1 \2", s)
    s = re.sub(r"([A-Za-z])([0-9])", r"\1 \2", s)
    s = re.sub(r"([0-9])([A-Za-z])", r"\1 \2", s)
    words = [w.lower() for w in re.split(r"[^A-Za-z0-9]+", s) if w]
    return any(w in BRAND_WORDS for w in words)


def _svg_tag_end(text, pos):
    i, quote, depth, n = pos, None, 0, len(text)
    while i < n:
        c = text[i]
        if quote:
            if c == "\\":
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in "'\"`":
            quote = c
        elif c == "{":
            depth += 1
        elif c == "}":
            if depth > 0:
                depth -= 1
        elif c == ">" and depth == 0:
            return i
        i += 1
    return -1


def _component_brand_clue(masked):
    for rx in (COMP_DEF_RE, COMP_ARROW_RE):
        for m in rx.finditer(masked):
            if brand_text_hit(m.group(1)):
                return True
    for m in COMP_NAME_RE.finditer(masked):
        if brand_text_hit(m.group(1)):
            return True
    return False


def scan_brand_svgs(text, added_lines, rel, ext=None):
    if ext is None:
        ext = Path(rel).suffix.lower()
    masked = strip_line_comments(strip_scan_comments(text), ext)
    name_clue = brand_text_hit(Path(rel).stem) or _component_brand_clue(masked)
    orig_lines = text.splitlines()
    line_starts = [0]
    for i, ch in enumerate(masked):
        if ch == "\n":
            line_starts.append(i + 1)
    out = []
    for m in SVG_RE.finditer(masked):
        start = m.start()
        line_no = bisect.bisect_right(line_starts, start)
        end = _svg_tag_end(masked, m.end())
        if end < 0:
            end = m.end()
        start_tag = masked[start:end + 1]
        candidates = []
        for am in ATTR_RE.finditer(start_tag[len("<svg"):]):
            an = am.group(1)
            if an.lower() not in HOST_ATTRS:
                continue
            val = am.group(2) or am.group(3) or am.group(4) or ""
            candidates.append(an + " " + val)
        title_lines = []
        if not start_tag.rstrip().endswith("/>"):
            close = re.search(r"</svg\s*>", masked[end + 1:], re.I)
            body_end = end + 1 + close.start() if close else len(masked)
            body = masked[end + 1:body_end]
            for tm in TITLE_RE.finditer(body):
                candidates.append(re.sub(r"<[^>]+>", " ", tm.group(1)))
                title_lines.append(bisect.bisect_right(line_starts, end + 1 + tm.start()))
        if not name_clue and not any(brand_text_hit(c) for c in candidates):
            continue
        end_line = bisect.bisect_right(line_starts, end)
        touched = set(title_lines)
        for ln in range(line_no, end_line + 1):
            touched.add(ln)
        if not (touched & set(added_lines)):
            continue
        snippet = orig_lines[line_no - 1].strip() if 0 < line_no <= len(orig_lines) else start_tag.strip()
        if len(snippet) > 240:
            snippet = snippet[:237] + "..."
        out.append({
            "file": rel, "line": line_no, "rule": "hand-drawn-brand",
            "kind": "手画品牌 SVG", "match": re.sub(r"\s+", " ", start_tag[:200]),
            "snippet": snippet, "hint": "改从宿主官方品牌组件导入",
        })
    return out
