#!/usr/bin/env python3
# Input: 子命令 audit / init / precheck / check；--root <目录>（默认当前目录）、--json；audit 另有 --days <天数>，
#        init 另有 --force、--self-hosted <名=并发>（可多次）。
# Output: 人看的摘要或 --json 结构化结果。成功/合规/预检全过退出 0；检查不过或 audit 失败退出 1；未知子命令/参数、缺配置退出 2。
# Pos: 项目内 CI 资源工具（独立脚本，已由 fac ci 薄接线进 scripts/fac）。
#      init 生成 <root>/.factory/ci-budget.json、项目内 <root>/.agents/skills/ci-<project>/SKILL.md，
#      并在项目内建 .claude/skills 与 .agent/skills 的相对软链接；绝不在主目录或项目外写任何东西。
#      check 静态求值 runs-on 与 matrix 里的常见表达式；无法静态展开时按 fail-closed 记入 violations 拦住 push workflow。
import ast, datetime, json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

COMMANDS = ("audit", "init", "precheck", "check")
SETUP_RE = re.compile(r"^(set\s*up|setup|prepare|initialize)", re.I)
MAC_RE = re.compile(r"macos|darwin|^mac($|-)", re.I)
LINUX_RE = re.compile(r"ubuntu|linux", re.I)
WIN_RE = re.compile(r"windows|win-", re.I)
FAIL_CONCLUSIONS = {"failure", "cancelled", "timed_out", "startup_failure"}
TEMPLATE_REL = os.path.join("assets", "examples", "ci-skill-template.md")
AUTO_PY_TEST_CMDS = ("python3 -m unittest discover -s tests", "python3 -m pytest -q")
DEFAULT_JOB_TIMEOUT_MIN = 360   # GitHub Actions 作业没写 timeout-minutes 时的默认上限（分钟）
CI_WAIT_FLOOR_S = 3600          # 与 scripts/selfcheck/pump_b.sh 同一口径：CI_WAIT_S 不得低于 3600
CI_WAIT_QUEUE_MARGIN_S = 600    # 分片超时之外给 macOS 排队留的余量（秒）


def usage():
    print("用法：python3 scripts/ci_kit.py <子命令> [选项]")
    print("  audit    [--root <目录>] [--days 7] [--json]   用 gh 统计近 N 天各 workflow 三段耗时、分片失衡比、重跑浪费")
    print("  init     [--root <目录>] [--force] [--self-hosted <名=并发>] [--json]")
    print("           生成 .factory/ci-budget.json、项目内 .agents/skills/ci-<project>/SKILL.md 与两个相对软链接")
    print("  precheck [--root <目录>] [--json]              顺序执行预算里的 local_precheck，失败立即停")
    print("  check    [--root <目录>] [--json]              核对 workflow 的 job/matrix 展开数是否超出账户并发上限")


def emit_json(obj):
    print(json.dumps(obj, ensure_ascii=False, indent=2))


def fail_arg(msg):
    print("ci_kit：%s" % msg, file=sys.stderr); sys.exit(2)


def git_output(root, args):
    try: p = subprocess.run(["git", "-C", str(root)] + list(args), capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError): return ""
    return p.stdout.strip() if p.returncode == 0 else ""


def parse_args(argv):
    if not argv or argv[0] in ("-h", "--help"): usage(); sys.exit(0)
    cmd = argv[0]
    if cmd not in COMMANDS: fail_arg("未知子命令 %s（可用：%s）" % (cmd, "、".join(COMMANDS)))
    o = {"cmd": cmd, "root": ".", "json": False, "days": 7, "force": False, "self_hosted": []}
    i = 1
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"): usage(); sys.exit(0)
        if a == "--json": o["json"] = True
        elif a == "--root" or a.startswith("--root="):
            if a.startswith("--root="): val = a.split("=", 1)[1]
            else:
                i += 1
                if i >= len(argv): fail_arg("--root 后面要跟目录")
                val = argv[i]
            if not val: fail_arg("--root 不能为空")
            o["root"] = val
        elif a == "--days" and cmd == "audit":
            i += 1
            if i >= len(argv): fail_arg("--days 后面要跟天数")
            try: day = int(argv[i])
            except ValueError: fail_arg("--days 要是正整数：%s" % argv[i])
            if day <= 0: fail_arg("--days 要是正整数：%s" % argv[i])
            o["days"] = day
        elif a == "--force" and cmd == "init": o["force"] = True
        elif a == "--self-hosted" and cmd == "init":
            i += 1
            if i >= len(argv): fail_arg("--self-hosted 后面要跟 <名=并发>")
            item = argv[i]
            if "=" not in item: fail_arg("--self-hosted 要写 <名=并发>：%s" % item)
            name, num = item.split("=", 1)
            try: cap = int(num.strip())
            except ValueError: fail_arg("--self-hosted 的并发要是正整数：%s" % item)
            if not name.strip() or cap <= 0: fail_arg("--self-hosted 要写 <名=并发>（名非空、并发正整数）：%s" % item)
            o["self_hosted"].append((name.strip(), cap))
        else: fail_arg("子命令 %s 不认识参数 %s" % (cmd, a))
        i += 1
    root = Path(o["root"]).expanduser()
    if not root.is_dir(): fail_arg("--root 指向的目录不存在：%s" % o["root"])
    o["root"] = root.resolve()
    return o


def atomic_write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="." + path.name + ".", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as fh: fh.write(text)
        os.replace(tmp, path)
    except Exception:
        try: os.unlink(tmp)
        except OSError: pass
        raise


def clean_name(value):
    return re.sub(r"[^a-z0-9]+", "-", str(value or "").lower()).strip("-")


def detect_project(root):
    cands = []
    pkg = root / "package.json"
    if pkg.is_file():
        try:
            data = json.loads(pkg.read_text(encoding="utf-8"))
            if isinstance(data, dict) and data.get("name"): cands.append(str(data["name"]).split("/")[-1])
        except (OSError, ValueError, TypeError): pass
    url = git_output(root, ["remote", "get-url", "origin"])
    if url:
        base = url.rstrip("/").split("/")[-1].split(":")[-1]
        if base.endswith(".git"): base = base[:-4]
        cands.append(base)
    cands.append(root.name)
    for c in cands:
        n = clean_name(c)
        if n: return n
    return "project"


def detect_visibility(root):
    gh = shutil.which("gh")
    if gh:
        env = dict(os.environ, GH_PROMPT_DISABLED="1", NO_COLOR="1")
        try:
            p = subprocess.run([gh, "repo", "view", "--json", "visibility,isPrivate"],
                               cwd=str(root), env=env, capture_output=True, text=True, timeout=5)
        except (OSError, subprocess.SubprocessError): p = None
        if p is not None and p.returncode == 0:
            try:
                d = json.loads(p.stdout or "{}")
                if isinstance(d, dict):
                    if d.get("isPrivate") is True or str(d.get("visibility", "")).upper() == "PRIVATE": return "private"
                    if d.get("isPrivate") is False or str(d.get("visibility", "")).upper() == "PUBLIC": return "public"
            except ValueError: pass
    return "unknown"


# ---------- 轻量 workflow YAML 解析（有 PyYAML 直接用；标准库兜底认缩进映射/列表、内联与多行 []/{}、标量，不支持的语法明确报错） ----------
try:
    import yaml as _pyyaml
except Exception:
    _pyyaml = None


class _YamlError(Exception):
    pass


def _yaml_fail(msg):
    raise _YamlError(msg)


def _clean_line(line):
    if line.lstrip().startswith("#"): return ""
    quote = None
    for i, ch in enumerate(line):
        if ch in "'\"":
            if quote is None: quote = ch
            elif quote == ch: quote = None
        elif ch == "#" and quote is None and (i == 0 or line[i - 1] in " \t"): return line[:i].rstrip()
    return line.rstrip()


def _indent(line):
    return len(line) - len(line.lstrip(" "))


def _split_key(line):
    s = line.strip(); quote = None; depth = 0
    for i, ch in enumerate(s):
        if ch in "'\"":
            if quote is None: quote = ch
            elif quote == ch: quote = None
        elif quote is None:
            if ch in "{[": depth += 1
            elif ch in "}]" and depth: depth -= 1
            elif ch == ":" and depth == 0: return s[:i].strip(), s[i + 1:].strip()
    return None, None


def _unquote(v):
    v = str(v).strip()
    return v[1:-1] if len(v) >= 2 and v[0] == v[-1] and v[0] in "'\"" else v


def _quote_start(s, i):
    return s[i] in "'\"" and (i == 0 or s[i - 1] in " \t:[{,=")


def _split_commas(s):
    parts, buf, quote, depth, i = [], [], None, 0, 0
    while i < len(s):
        ch = s[i]
        if quote is not None:
            buf.append(ch)
            if quote == '"' and ch == "\\" and i + 1 < len(s):
                i += 1; buf.append(s[i])
            elif ch == quote:
                if quote == "'" and i + 1 < len(s) and s[i + 1] == "'":
                    i += 1; buf.append(s[i])
                else: quote = None
        elif _quote_start(s, i):
            quote = ch; buf.append(ch)
        elif ch in "{[":
            depth += 1; buf.append(ch)
        elif ch in "}]":
            if depth == 0: _yaml_fail("flow 集合括号多闭合：%s" % s)
            depth -= 1; buf.append(ch)
        elif ch == "," and depth == 0:
            parts.append("".join(buf).strip()); buf = []
        else: buf.append(ch)
        i += 1
    if quote is not None: _yaml_fail("引号没有闭合：%s" % s)
    if depth: _yaml_fail("flow 集合括号没有闭合：%s" % s)
    tail = "".join(buf).strip()
    if tail or not parts: parts.append(tail)
    return [p for p in parts if p != ""]


def _split_map_entry(s):
    quote, depth, i = None, 0, 0
    while i < len(s):
        ch = s[i]
        if quote is not None:
            if quote == '"' and ch == "\\" and i + 1 < len(s):
                i += 2; continue
            if ch == quote:
                if quote == "'" and i + 1 < len(s) and s[i + 1] == "'":
                    i += 2; continue
                quote = None
        elif _quote_start(s, i): quote = ch
        elif ch in "{[": depth += 1
        elif ch in "}]":
            if depth == 0: _yaml_fail("flow 集合括号多闭合：%s" % s)
            depth -= 1
        elif ch == ":" and depth == 0:
            return s[:i].strip(), True, s[i + 1:].strip()
        i += 1
    return s, False, ""


def _scalar(v):
    s = str(v).strip()
    if not s: return ""
    if s.startswith("["):
        if not s.endswith("]"): _yaml_fail("flow 集合不完整：%s" % s)
        return [_scalar(x) for x in _split_commas(s[1:-1])]
    if s.startswith("{"):
        if not s.endswith("}"): _yaml_fail("flow 集合不完整：%s" % s)
        d = {}
        for part in _split_commas(s[1:-1]):
            k, sep, val = _split_map_entry(part)
            if not sep: _yaml_fail("flow 映射项缺少冒号：%s" % part)
            d[_unquote(k)] = _scalar(val)
        return d
    if s[0] in "'\"":
        if len(s) < 2 or s[-1] != s[0]: _yaml_fail("引号没有闭合：%s" % s)
        return _unquote(s)
    if re.match(r"^&[A-Za-z0-9_-]+(?:\s|$)", s): _yaml_fail("不支持 YAML 锚点：%s" % s)
    if re.match(r"^\*[A-Za-z0-9_-]+(?:\s|$)", s): _yaml_fail("不支持 YAML 别名：%s" % s)
    if re.match(r"^![A-Za-z!<]", s): _yaml_fail("不支持 YAML 标签：%s" % s)
    return _unquote(s)


def _flow_delta(s):
    depth, quote, i = 0, None, 0
    while i < len(s):
        ch = s[i]
        if quote is not None:
            if quote == '"' and ch == "\\" and i + 1 < len(s):
                i += 2; continue
            if ch == quote:
                if quote == "'" and i + 1 < len(s) and s[i + 1] == "'":
                    i += 2; continue
                quote = None
        elif _quote_start(s, i): quote = ch
        elif ch in "{[": depth += 1
        elif ch in "}]": depth -= 1
        i += 1
    return depth


def _block_indicator(v):
    return bool(re.match(r"^[|>](?:[+-]?[0-9]?|[0-9]?[+-])$", str(v).strip()))


def _is_block_scalar_line(content):
    s = content.strip()
    if s.startswith("- "):
        rest = s[1:].strip()
        if _block_indicator(rest): return True
        k, v = _split_key(rest)
        return k is not None and bool(v) and _block_indicator(v)
    k, v = _split_key(s)
    return k is not None and bool(v) and _block_indicator(v)


def _tokenize(lines):
    toks, n, i = [], len(lines), 0
    seen_content = ended = False
    while i < n:
        raw = lines[i]
        cleaned = _clean_line(raw)
        if not cleaned.strip(): i += 1; continue
        if "\t" in re.match(r"^[ \t]*", raw).group(0):
            _yaml_fail("缩进不能用制表符：第 %d 行" % (i + 1))
        indent, content, start_line = _indent(cleaned), cleaned.strip(), i + 1
        if content == "---":
            if seen_content or ended: _yaml_fail("只支持单文档 YAML，第 %d 行又出现 ---" % start_line)
            i += 1; continue
        if content == "...":
            ended = True; i += 1; continue
        if content.startswith("---"):
            _yaml_fail("不支持的文档标记写法（第 %d 行）：%s" % (start_line, content))
        if ended: _yaml_fail("文档结束标记 ... 之后还有内容（第 %d 行）" % start_line)
        buf = content
        depth = _flow_delta(buf)
        while depth > 0:
            i += 1
            while i < n and not _clean_line(lines[i]).strip(): i += 1
            if i >= n: _yaml_fail("第 %d 行的 flow 集合括号没有闭合" % start_line)
            cont = _clean_line(lines[i]).strip()
            if cont in ("---", "..."): _yaml_fail("第 %d 行的 flow 集合括号没有闭合" % start_line)
            buf += " " + cont
            depth = _flow_delta(buf)
        if depth < 0: _yaml_fail("第 %d 行括号多闭合了：%s" % (start_line, content))
        toks.append((indent, buf))
        seen_content = True
        i += 1
        if _is_block_scalar_line(content):
            while i < n:
                nxt = _clean_line(lines[i])
                if not nxt.strip(): i += 1; continue
                if _indent(nxt) <= indent: break
                i += 1
    return toks


def _yaml_parse_lines(lines, filename=""):
    try:
        toks = _tokenize(lines)
        idx = [0]

        def block(ind):
            return parse_list(ind) if idx[0] < len(toks) and toks[idx[0]][1].startswith("-") else parse_map(ind)

        def parse_map(ind):
            out = {}
            while idx[0] < len(toks):
                i, s = toks[idx[0]]
                if i < ind: break
                if i > ind: _yaml_fail("缩进对不上的续行：%s" % s)
                if s.startswith("-"): break
                k, v = _split_key(s)
                if k is None: _yaml_fail("无法解析的 YAML 行：%s" % s)
                if k.strip() == "<<": _yaml_fail("不支持 YAML 合并键 <<")
                idx[0] += 1; k = _unquote(k)
                if v != "": out[k] = _scalar(v)
                elif idx[0] < len(toks) and toks[idx[0]][0] > ind: out[k] = block(toks[idx[0]][0])
                elif idx[0] < len(toks) and toks[idx[0]][0] == ind and toks[idx[0]][1].startswith("-"): out[k] = parse_list(ind)
                else: out[k] = None
            return out

        def parse_list(ind):
            out = []
            while idx[0] < len(toks):
                i, s = toks[idx[0]]
                if i > ind: _yaml_fail("缩进对不上的续行：%s" % s)
                if i != ind or not s.startswith("-"): break
                rest = s[1:].strip(); idx[0] += 1
                if rest.startswith("{"): out.append(_scalar(rest)); continue
                if rest.startswith("- ") or rest == "-": _yaml_fail("不支持列表项内再嵌套列表：%s" % s)
                if not rest:
                    out.append(block(toks[idx[0]][0]) if idx[0] < len(toks) and toks[idx[0]][0] > ind else None); continue
                k, v = _split_key(rest)
                if k is None: out.append(_scalar(rest)); continue
                item = {}; k = _unquote(k)
                if k.strip() == "<<": _yaml_fail("不支持 YAML 合并键 <<")
                if v != "": item[k] = _scalar(v)
                elif idx[0] < len(toks) and toks[idx[0]][0] > ind: item[k] = block(toks[idx[0]][0])
                while idx[0] < len(toks) and toks[idx[0]][0] > ind and not toks[idx[0]][1].startswith("-"):
                    i2, s2 = toks[idx[0]]; k2, v2 = _split_key(s2); idx[0] += 1
                    if k2 is None: _yaml_fail("无法解析的 YAML 列表项内容：%s" % s2)
                    k2 = _unquote(k2)
                    if k2.strip() == "<<": _yaml_fail("不支持 YAML 合并键 <<")
                    if v2 != "": item[k2] = _scalar(v2)
                    elif idx[0] < len(toks) and toks[idx[0]][0] > i2: item[k2] = block(toks[idx[0]][0])
                    elif idx[0] < len(toks) and toks[idx[0]][0] == i2 and toks[idx[0]][1].startswith("-"): item[k2] = parse_list(i2)
                out.append(item)
            return out

        root = block(toks[0][0]) if toks else {}
        if idx[0] < len(toks): _yaml_fail("无法解析的 YAML 结构：%s" % toks[idx[0]][1])
        if toks and not isinstance(root, dict): _yaml_fail("顶层不是映射")
        return root
    except _YamlError as e:
        raise RuntimeError("workflow %s 解析失败：%s" % (filename or "<workflow>", e))


def _on_push(on_val):
    if isinstance(on_val, dict): return "push" in on_val
    if isinstance(on_val, list): return any(str(x).strip() == "push" for x in on_val)
    if isinstance(on_val, str): return "push" in on_val
    return True


class _Unresolved(Exception):
    pass


def _truthy(v):
    if v is None or v is False: return False
    if isinstance(v, (int, float)) and not isinstance(v, bool): return v != 0
    if isinstance(v, str): return v != ""
    if isinstance(v, (list, dict)): return bool(v)
    return bool(v)


def _scalar_text(v):
    if v is None: return ""
    if isinstance(v, bool): return "true" if v else "false"
    return str(v)


def _loose_eq(a, b):
    if a is None or b is None: return a is None and b is None
    if isinstance(a, bool) or isinstance(b, bool): return _scalar_text(a).lower() == _scalar_text(b).lower()
    if isinstance(a, str) and isinstance(b, str): return a.lower() == b.lower()
    return a == b or str(a).lower() == str(b).lower()


def _format_text(fmt, args):
    out, i, n = [], 0, len(fmt)
    while i < n:
        ch = fmt[i]
        if ch == "{":
            if i + 1 < n and fmt[i + 1] == "{": out.append("{"); i += 2; continue
            j = fmt.find("}", i + 1)
            if j < 0: raise _Unresolved("format 占位符没有闭合")
            key = fmt[i + 1:j].strip()
            if not re.fullmatch(r"\d+", key) or int(key) >= len(args): raise _Unresolved("format 占位符或参数不对")
            out.append(_scalar_text(args[int(key)])); i = j + 1; continue
        if ch == "}" and i + 1 < n and fmt[i + 1] == "}": out.append("}"); i += 2; continue
        out.append(ch); i += 1
    return "".join(out)


def _call_expr(name, args):
    if name == "format":
        if not args or not isinstance(args[0], str): raise _Unresolved("format 参数不对")
        return _format_text(args[0], args[1:])
    if name == "fromJSON":
        if len(args) != 1 or not isinstance(args[0], str): raise _Unresolved("fromJSON 参数不对")
        try: return json.loads(args[0])
        except ValueError as e: raise _Unresolved("fromJSON 不是合法 JSON：%s" % e)
    raise _Unresolved("不支持的函数：%s" % name)


def _expr_tokens(s):
    toks, i, n = [], 0, len(s)
    while i < n:
        ch = s[i]
        if ch in " \t\r\n": i += 1; continue
        if ch in "'\"":
            quote = ch; i += 1; buf = []
            while i < n:
                c = s[i]
                if quote == "'" and c == "'":
                    if i + 1 < n and s[i + 1] == "'": buf.append("'"); i += 2; continue
                    i += 1; break
                if quote == '"' and c == "\\" and i + 1 < n:
                    buf.append({"n": "\n", "t": "\t", "r": "\r"}.get(s[i + 1], s[i + 1])); i += 2; continue
                if quote == '"' and c == '"': i += 1; break
                buf.append(c); i += 1
            else: raise _Unresolved("表达式引号没有闭合")
            toks.append(("str", "".join(buf))); continue
        if ch.isdigit():
            j = i + 1
            while j < n and (s[j].isdigit() or s[j] == "."): j += 1
            raw = s[i:j]
            try: toks.append(("lit", float(raw) if "." in raw else int(raw)))
            except ValueError: raise _Unresolved("表达式数字不合法")
            i = j; continue
        if ch.isalpha() or ch == "_":
            j = i + 1
            while j < n and (s[j].isalnum() or s[j] in "_-"): j += 1
            toks.append(("id", s[i:j])); i = j; continue
        two = s[i:i + 2]
        if two in ("||", "&&", "==", "!=", "<=", ">="): toks.append(("op", two)); i += 2; continue
        if ch in "()[],.!<>": toks.append(("op", ch)); i += 1; continue
        raise _Unresolved("表达式里有不支持的字符：%s" % ch)
    toks.append(("eof", ""))
    return toks


class _ExprParser:
    def __init__(self, text, combo):
        self.toks, self.pos, self.combo = _expr_tokens(text), 0, combo

    def peek(self): return self.toks[self.pos]

    def parse(self):
        val = self.parse_or()
        if self.peek()[0] != "eof": raise _Unresolved("表达式有多余内容")
        return val

    def parse_or(self):
        left = self.parse_and()
        while self.peek() == ("op", "||"):
            self.pos += 1; right = self.parse_and()
            left = left if _truthy(left) else right
        return left

    def parse_and(self):
        left = self.parse_cmp()
        while self.peek() == ("op", "&&"):
            self.pos += 1; right = self.parse_cmp()
            left = left if not _truthy(left) else right
        return left

    def parse_cmp(self):
        left = self.parse_unary()
        while self.peek() in (("op", "=="), ("op", "!=")):
            op = self.toks[self.pos][1]; self.pos += 1; right = self.parse_unary()
            eq = _loose_eq(left, right); left = eq if op == "==" else not eq
        return left

    def parse_unary(self):
        if self.peek() == ("op", "!"): self.pos += 1; return not _truthy(self.parse_unary())
        return self.parse_postfix()

    def parse_postfix(self):
        val = self.parse_primary()
        while True:
            if self.peek() == ("op", "."):
                self.pos += 1
                if self.peek()[0] != "id": raise _Unresolved("属性名不对")
                key = self.toks[self.pos][1]; self.pos += 1
            elif self.peek() == ("op", "["):
                self.pos += 1; key = self.parse_or()
                if self.peek() != ("op", "]"): raise _Unresolved("下标缺少右括号")
                self.pos += 1
            else: break
            val = self._prop(val, key)
        return val

    def _prop(self, obj, key):
        if isinstance(obj, dict):
            if key in obj: return obj[key]
            return obj.get(str(key))
        if isinstance(obj, list):
            try: return obj[int(key)]
            except (ValueError, TypeError, IndexError): raise _Unresolved("列表下标不对")
        raise _Unresolved("不能从非对象读取属性")

    def parse_primary(self):
        kind, val = self.peek()
        if kind in ("str", "lit"): self.pos += 1; return val
        if kind == "id":
            self.pos += 1
            if self.peek() == ("op", "("):
                self.pos += 1; args = []
                if self.peek() != ("op", ")"):
                    while True:
                        args.append(self.parse_or())
                        if self.peek() == ("op", ","): self.pos += 1; continue
                        break
                if self.peek() != ("op", ")"): raise _Unresolved("函数调用缺少右括号")
                self.pos += 1
                return _call_expr(val, args)
            low = val.lower()
            if low in ("true", "false", "null"):
                return {"true": True, "false": False, "null": None}[low]
            if val == "matrix": return self.combo
            raise _Unresolved("无法静态确定的上下文：%s" % val)
        if (kind, val) == ("op", "("):
            self.pos += 1; inner = self.parse_or()
            if self.peek() != ("op", ")"): raise _Unresolved("括号没有闭合")
            self.pos += 1; return inner
        raise _Unresolved("表达式无法解析")


def _evaluate_expression(text, combo):
    try: return True, _ExprParser(text, combo).parse()
    except Exception: return False, None


def _find_expressions(text):
    out, i, n = [], 0, len(text)
    while i < n:
        start = text.find("${{", i)
        if start < 0: break
        j, quote, closed = start + 3, None, False
        while j < n:
            ch = text[j]
            if quote is not None:
                if quote == "'" and ch == "'":
                    if j + 1 < n and text[j + 1] == "'": j += 2; continue
                    quote = None
                elif quote == '"' and ch == "\\": j += 2; continue
                elif quote == '"' and ch == '"': quote = None
            elif ch in "'\"": quote = ch
            elif text.startswith("}}", j): closed = True; break
            j += 1
        if not closed:
            out.append((start, n, text[start:].strip(), False)); break
        out.append((start, j + 2, text[start + 3:j].strip(), True)); i = j + 2
    return out


def _static_expr_value(value):
    """整串是单个可静态求值表达式时返回 (True, 值)，否则 (False, None)。"""
    s = str(value).strip(); exprs = _find_expressions(s)
    if len(exprs) != 1 or not exprs[0][3]: return False, None
    if s[:exprs[0][0]].strip() or s[exprs[0][1]:].strip(): return False, None
    return _evaluate_expression(exprs[0][2], {})


def _resolve_axis_values(value, key, unresolved):
    if isinstance(value, str) and "${{" in value:
        ok, val = _static_expr_value(value)
        if ok and isinstance(val, list): return val
        unresolved.append({"field": "matrix.%s" % key, "expression": value.strip(),
                           "reason": "矩阵轴无法静态展开为列表"})
        return []
    if not isinstance(value, list): return None
    out = []
    for item in value:
        if isinstance(item, str) and "${{" in item:
            ok, val = _static_expr_value(item)
            if ok and isinstance(val, list): out.extend(val)
            elif ok and not isinstance(val, dict): out.append(val)
            else: unresolved.append({"field": "matrix.%s" % key, "expression": item.strip(),
                                     "reason": "矩阵轴元素无法静态展开"})
        else: out.append(item)
    return out


def _resolve_list_section(value, field, unresolved):
    if value is None: return []
    if isinstance(value, str) and "${{" in value:
        ok, val = _static_expr_value(value)
        if ok and isinstance(val, list): return val
        unresolved.append({"field": field, "expression": value.strip(),
                           "reason": "%s 无法静态展开为列表" % field})
        return []
    if not isinstance(value, list): return []
    out = []
    for item in value:
        if isinstance(item, str) and "${{" in item:
            ok, val = _static_expr_value(item)
            if ok and isinstance(val, list): out.extend(val)
            elif ok and isinstance(val, dict): out.append(val)
            else: unresolved.append({"field": field, "expression": item.strip(),
                                     "reason": "%s 项无法静态展开" % field})
        else: out.append(item)
    return out


def _resolve_matrix(matrix):
    unresolved = []
    if matrix is None: return [{}], unresolved
    if isinstance(matrix, str):
        if matrix.strip().lower() in ("", "null", "~"): return [{}], unresolved
        if "${{" in matrix:
            ok, val = _static_expr_value(matrix)
            if ok and isinstance(val, dict): return _resolve_matrix(val)
            unresolved.append({"field": "matrix", "expression": matrix.strip(),
                               "reason": "动态矩阵无法静态展开为映射"})
            return [{}], unresolved
        unresolved.append({"field": "matrix", "expression": matrix.strip(), "reason": "矩阵不是映射"})
        return [{}], unresolved
    if not isinstance(matrix, dict):
        unresolved.append({"field": "matrix", "expression": repr(matrix),
                           "reason": "矩阵不是映射（%s）" % type(matrix).__name__})
        return [{}], unresolved
    axes = {}
    for k, v in matrix.items():
        if k in ("include", "exclude"): continue
        vals = _resolve_axis_values(v, k, unresolved)
        if vals is not None: axes[k] = vals
    axis_keys = set(axes)
    combos = [{}] if axes else []
    for key, vals in axes.items():
        combos = [dict(c, **{key: v}) for c in combos for v in (vals or [""])]
    exclude = [x for x in _resolve_list_section(matrix.get("exclude"), "matrix.exclude", unresolved) if isinstance(x, dict)]
    if exclude:
        combos = [c for c in combos if not any(all(str(c.get(k)) == str(v) for k, v in ex.items()) for ex in exclude)]
    base = list(combos)
    include = _resolve_list_section(matrix.get("include"), "matrix.include", unresolved)
    for inc in include:
        if not isinstance(inc, dict): continue
        match_keys = [k for k in inc if k in axis_keys]
        matched = False
        for c in base:
            if all(str(c.get(k)) == str(inc[k]) for k in match_keys): c.update(inc); matched = True
        if not matched and inc: combos.append(dict(inc))
    if not axes and not matrix.get("include") and not matrix.get("exclude"): return [{}], unresolved
    return combos, unresolved


def _matrix_combos(matrix):
    return _resolve_matrix(matrix)[0]


def _load_workflow_doc(text, filename=""):
    if _pyyaml is not None:
        try:
            doc = _pyyaml.safe_load(text)
        except _pyyaml.YAMLError as e:
            first = str(e).splitlines()[0] if str(e) else e.__class__.__name__
            raise RuntimeError("workflow %s 解析失败：%s" % (filename or "<workflow>", first))
        if doc is None: return {}
        if not isinstance(doc, dict):
            raise RuntimeError("workflow %s 解析失败：顶层不是映射" % (filename or "<workflow>"))
        if "on" not in doc and True in doc:
            doc = dict(doc); doc["on"] = doc.pop(True)
        return doc
    return _yaml_parse_lines(text.splitlines(), filename)


def _numeric_timeout(value):
    if isinstance(value, bool) or value is None: return None
    if isinstance(value, (int, float)): return value if value > 0 else None
    if isinstance(value, str):
        s = value.strip()
        try:
            f = float(s) if "." in s else int(s)
            return f if f > 0 else None
        except ValueError:
            return None
    return None


def _eval_timeout_value(raw, combo):
    """timeout-minutes 单值静态求值：数字、数字字符串或可静态求值的表达式；求不出返回 (False, None)。"""
    if isinstance(raw, str) and "${{" in raw:
        s = raw.strip(); exprs = _find_expressions(s)
        if not exprs or any(not e[3] for e in exprs): return False, None
        pieces, pos = [], 0
        for start, end, inner, _ in exprs:
            ok, val = _evaluate_expression(inner, combo)
            if not ok: return False, None
            pieces.append(s[pos:start]); pieces.append(_scalar_text(val)); pos = end
        pieces.append(s[pos:])
        text = "".join(pieces).strip()
        if "${{" in text: return False, None
        num = _numeric_timeout(text)
        return (num is not None), num
    num = _numeric_timeout(raw)
    return (num is not None), num


def _resolve_timeout_minutes(raw, combos):
    """返回 (数值, 未解析表达式或 None)。raw 为 None 表示未写，由调用方按 GitHub 默认 360 分钟算。"""
    if raw is None: return None, None
    vals = []
    for combo in (combos or [{}]):
        ok, val = _eval_timeout_value(raw, combo)
        if not ok:
            marker = str(raw).strip()
            return None, marker if marker else repr(raw)
        vals.append(val)
    return (max(vals) if vals else None), None


def _proj_config(root, key):
    """项目 .factory/config 里的键（每行 KEY=VALUE，# 开头不算）；环境变量优先，与 scripts/pump.py 同口径。"""
    v = (os.environ.get(key) or "").strip()
    if v: return v
    try:
        text = (root / ".factory" / "config").read_text(encoding="utf-8")
    except OSError:
        return ""
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("#") or "=" not in s: continue
        k, _, val = s.partition("=")
        if k.strip() == key: return val.strip()
    return ""


def _gh_glob_match(pattern, branch):
    pat = str(pattern).strip(); out = []; i = 0
    while i < len(pat):
        c = pat[i]
        if c == "*":
            if i + 1 < len(pat) and pat[i + 1] == "*": out.append(".*"); i += 2; continue
            out.append("[^/]*")
        elif c == "?": out.append("[^/]")
        else: out.append(re.escape(c))
        i += 1
    try: return re.fullmatch("".join(out), branch) is not None
    except re.error: return False


def _branch_matches(branches, ignore, branch):
    if branches and not any(_gh_glob_match(p, branch) for p in branches): return False
    if ignore and any(_gh_glob_match(p, branch) for p in ignore): return False
    return True


def _read_ci_wait_s(pump_path):
    """只认 scripts/pump.py 顶层 CI_WAIT_S 赋值（兼容类型注解）；返回 (found, value, error)。"""
    try:
        text = pump_path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError, ValueError) as e:
        return True, None, "读不到 scripts/pump.py：%s" % e
    try:
        tree = ast.parse(text)
    except (SyntaxError, ValueError) as e:
        return True, None, "scripts/pump.py 解析失败：%s" % e
    found = False; value = None; bad = None
    for node in tree.body:
        v = None
        if isinstance(node, ast.Assign):
            if not any(isinstance(t, ast.Name) and t.id == "CI_WAIT_S" for t in node.targets): continue
            v = node.value
        elif isinstance(node, ast.AnnAssign):
            if not (isinstance(node.target, ast.Name) and node.target.id == "CI_WAIT_S" and node.value is not None): continue
            v = node.value
        else:
            continue
        found = True
        try:
            val = ast.literal_eval(v)
        except (ValueError, TypeError, SyntaxError, MemoryError, RecursionError):
            val = None
        if isinstance(val, bool) or not isinstance(val, (int, float)) or val <= 0:
            value = None; bad = "CI_WAIT_S 不是可静态求值的正整数"
        else:
            value = int(val) if float(val).is_integer() else val; bad = None
    if not found: return False, None, None
    if bad: return True, None, bad
    return True, value, None


def parse_workflow_text(text, filename=""):
    doc = _load_workflow_doc(text, filename)
    if not isinstance(doc, dict): doc = {}
    on_val = doc.get("on")
    push_branches = push_branches_ignore = None
    if isinstance(on_val, dict) and isinstance(on_val.get("push"), dict):
        pb = on_val["push"].get("branches"); pbi = on_val["push"].get("branches-ignore")
        if isinstance(pb, list): push_branches = [str(x) for x in pb]
        elif isinstance(pb, str): push_branches = [pb]
        if isinstance(pbi, list): push_branches_ignore = [str(x) for x in pbi]
        elif isinstance(pbi, str): push_branches_ignore = [pbi]
    wf = {"name": str(doc.get("name") or filename), "push": _on_push(on_val), "jobs": [],
          "push_branches": push_branches, "push_branches_ignore": push_branches_ignore}
    for jname, jb in (doc.get("jobs") if isinstance(doc.get("jobs"), dict) else {}).items():
        if not isinstance(jb, dict): continue
        ro = jb.get("runs-on")
        runs_on = [str(x) for x in ro] if isinstance(ro, list) else ([str(ro)] if ro else [])
        strat = jb.get("strategy") if isinstance(jb.get("strategy"), dict) else {}
        combos, matrix_unresolved = _resolve_matrix(strat.get("matrix"))
        unresolved = [dict(u, job=str(jname), file=filename) for u in matrix_unresolved]
        raw_timeout = jb.get("timeout-minutes")
        tm_val, tm_bad = _resolve_timeout_minutes(raw_timeout, combos)
        wf["jobs"].append({"name": str(jname), "runs_on": runs_on, "combos": combos,
                           "unresolved": unresolved, "timeout_minutes": tm_val,
                           "timeout_missing": raw_timeout is None, "timeout_unresolved": tm_bad})
    return wf


def _eval_runs_on_item(raw, combo):
    s = str(raw)
    if "${{" not in s:
        return ([s.strip()] if s.strip() else []), []
    exprs = _find_expressions(s)
    if not exprs or any(not e[3] for e in exprs): return [], [s.strip()]
    vals, bad = [], []
    for start, end, inner, _ in exprs:
        ok, val = _evaluate_expression(inner, combo)
        if ok: vals.append((start, end, val))
        else: bad.append(s[start:end])
    if bad: return [], bad
    if len(vals) == 1 and not s[:vals[0][0]].strip() and not s[vals[0][1]:].strip():
        val = vals[0][2]
        if isinstance(val, list):
            flat = []
            for item in val:
                if isinstance(item, list): flat.extend(_scalar_text(x).strip() for x in item)
                elif _scalar_text(item).strip(): flat.append(_scalar_text(item).strip())
            return [x for x in flat if x], []
        text = _scalar_text(val).strip()
        return ([text] if text else []), []
    pieces, pos = [], 0
    for start, end, val in vals:
        pieces.append(s[pos:start])
        pieces.append(",".join(_scalar_text(x) for x in val) if isinstance(val, list) else _scalar_text(val))
        pos = end
    pieces.append(s[pos:])
    text = "".join(pieces).strip()
    if "${{" in text: return [], [text]
    return ([text] if text else []), []


def _eval_labels(runs_on, combo):
    labels, unresolved = [], []
    for raw in runs_on or []:
        vals, bad = _eval_runs_on_item(raw, combo)
        for b in bad:
            if b not in unresolved: unresolved.append(b)
        for v in vals:
            if "${{" in v:
                if v not in unresolved: unresolved.append(v)
                continue
            if v not in labels: labels.append(v)
    return labels, unresolved


def _labels(runs_on, combo):
    return _eval_labels(runs_on, combo)[0]


def _is_macos(labels):
    return any("${{" not in str(l).lower() and MAC_RE.search(str(l).lower()) for l in labels)


def _label_os(label):
    low = str(label).lower()
    if MAC_RE.search(low): return "macos"
    if LINUX_RE.search(low): return "linux"
    if WIN_RE.search(low): return "windows"
    return "unknown"


ARCH_LABELS = {"x64", "x86", "x86_64", "amd64", "arm", "arm64", "aarch64"}


def _pick_runner_labels(labels):
    """有自定义标签时返回全部自定义标签（都计入各自 runner）；否则按原习惯归类。"""
    custom, generic_os, self_hosted = [], [], []
    for l in labels:
        low = str(l).lower()
        if "${{" in low: continue
        if "self-hosted" in low: self_hosted.append(l); continue
        if MAC_RE.search(low) or LINUX_RE.search(low) or WIN_RE.search(low): generic_os.append(l); continue
        if low in ARCH_LABELS: continue
        custom.append(l)
    if custom: return custom
    if self_hosted: return ["self-hosted"]
    if generic_os: return [generic_os[0]]
    return [labels[0]] if labels else []


def _analyze_job(job, filename=""):
    count = macos = 0; label_counts = {}; label_meta = {}; all_labels = []; unresolved = []; seen = set()
    def add_unresolved(field, expr, reason):
        key = (field, expr, reason)
        if key in seen: return
        seen.add(key)
        unresolved.append({"file": filename, "job": job["name"], "field": field,
                           "expression": expr, "reason": reason})
    for u in job.get("unresolved") or []:
        add_unresolved(u.get("field", "matrix"), u.get("expression", ""), u.get("reason", ""))
    for combo in job["combos"]:
        labels, bad = _eval_labels(job["runs_on"], combo); count += 1
        for expr in bad: add_unresolved("runs-on", expr, "runs-on 表达式无法静态求值")
        for l in labels:
            if l not in all_labels: all_labels.append(l)
        if _is_macos(labels): macos += 1
        for key in _pick_runner_labels(labels):
            label_counts[key] = label_counts.get(key, 0) + 1
            meta = label_meta.setdefault(key, {"self_hosted": False, "os": "unknown"})
            if any("self-hosted" in str(l).lower() for l in labels): meta["self_hosted"] = True
            if meta["os"] == "unknown":
                for l in labels:
                    os_name = _label_os(l)
                    if os_name != "unknown": meta["os"] = os_name; break
    return {"name": job["name"], "count": count, "macos": macos,
            "label_counts": label_counts, "label_meta": label_meta, "labels": all_labels,
            "unresolved": unresolved, "timeout_minutes": job.get("timeout_minutes"),
            "timeout_missing": job.get("timeout_missing"), "timeout_unresolved": job.get("timeout_unresolved")}


def analyze_workflows(root):
    wf_dir = root / ".github" / "workflows"
    files = sorted(list(wf_dir.glob("*.yml")) + list(wf_dir.glob("*.yaml"))) if wf_dir.is_dir() else []
    out = []
    for p in files:
        try: text = p.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as e: raise RuntimeError("读不到 workflow %s：%s" % (p.name, e))
        wf = parse_workflow_text(text, p.name)
        out.append({"file": p.name, "name": wf["name"], "push": wf["push"],
                    "push_branches": wf.get("push_branches"), "push_branches_ignore": wf.get("push_branches_ignore"),
                    "jobs": [_analyze_job(j, p.name) for j in wf["jobs"]]})
    return out


# ---------- init ----------
def _is_pytest_test_file(path):
    name = path.name
    return name.endswith(".py") and (name.startswith("test_") or name.endswith("_test.py"))


def _scan_tests_tree(root):
    tests_dir = root / "tests"
    out = {"tests_dir": tests_dir, "all_py": [], "test_files": [], "conftest": False, "scan_error": False}
    if not tests_dir.is_dir(): return out

    def onerror(_err):
        out["scan_error"] = True

    for dirpath, dirnames, filenames in os.walk(str(tests_dir), topdown=True, onerror=onerror, followlinks=False):
        dirnames[:] = sorted(d for d in dirnames if d != "__pycache__")
        for name in sorted(filenames):
            if not name.endswith(".py"): continue
            p = Path(dirpath) / name
            out["all_py"].append(p)
            if name == "conftest.py": out["conftest"] = True
            if _is_pytest_test_file(p): out["test_files"].append(p)
    out["all_py"].sort()
    out["test_files"].sort()
    return out


def _py_test_files(root):
    return list(_scan_tests_tree(root)["test_files"])


def _pytest_marked(root, scan):
    if scan["conftest"]: return True
    if any((root / n).exists() for n in ("pytest.ini", "tox.ini")): return True
    pp = root / "pyproject.toml"
    if pp.is_file():
        try:
            if "pytest" in pp.read_text(encoding="utf-8"): return True
        except OSError: pass
    return False


def _dotted_name(node):
    parts = []
    while isinstance(node, ast.Attribute):
        parts.append(node.attr)
        node = node.value
    if isinstance(node, ast.Name):
        parts.append(node.id)
        return ".".join(reversed(parts))
    return ""


def _testcase_aliases(tree):
    module_aliases = set(); case_aliases = set(); imported = set()
    for node in tree.body:
        if isinstance(node, ast.Import):
            for a in node.names:
                if a.name == "unittest": module_aliases.add(a.asname or "unittest")
                elif a.name == "unittest.case":
                    if a.asname: case_aliases.add(a.asname)
                    else: module_aliases.add("unittest")
        elif isinstance(node, ast.ImportFrom) and node.module in ("unittest", "unittest.case"):
            for a in node.names:
                if a.name in ("TestCase", "IsolatedAsyncioTestCase"): imported.add(a.asname or a.name)
    return module_aliases, case_aliases, imported


def _is_testcase_base(node, module_aliases, case_aliases, imported):
    dotted = _dotted_name(node)
    if not dotted: return False
    if dotted in imported: return True
    for alias in case_aliases:
        if dotted in (alias + ".TestCase", alias + ".IsolatedAsyncioTestCase"): return True
    for alias in module_aliases:
        if dotted in (alias + ".TestCase", alias + ".IsolatedAsyncioTestCase",
                      alias + ".case.TestCase", alias + ".case.IsolatedAsyncioTestCase"):
            return True
    return False


def _analyze_test_module(tree):
    module_aliases, case_aliases, imported = _testcase_aliases(tree)
    classes = [n for n in tree.body if isinstance(n, ast.ClassDef)]
    by_name = {n.name: n for n in classes}
    memo = {}

    def class_is_testcase(node, active=()):
        if node.name in memo: return memo[node.name]
        if node.name in active: return False
        active = active + (node.name,)
        hit = False
        for base in node.bases:
            if _is_testcase_base(base, module_aliases, case_aliases, imported):
                hit = True
                break
            if isinstance(base, ast.Name) and base.id in by_name and class_is_testcase(by_name[base.id], active):
                hit = True
                break
        memo[node.name] = hit
        return hit

    testcase_found = False; pytest_class = False
    for node in classes:
        is_testcase = class_is_testcase(node)
        testcase_found = testcase_found or is_testcase
        if node.name.startswith("Test") and not is_testcase: pytest_class = True
    pytest_import = False; bare_test = False
    for node in tree.body:
        if isinstance(node, ast.Import):
            if any(a.name == "pytest" or a.name.startswith("pytest.") for a in node.names): pytest_import = True
        elif isinstance(node, ast.ImportFrom):
            if node.module and (node.module == "pytest" or node.module.startswith("pytest.")): pytest_import = True
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.name.startswith("test"):
            bare_test = True
    return {"testcase": testcase_found, "pytest": pytest_import or bare_test or pytest_class}


def _nested_test_missing_package(tests_dir, path):
    try: rel_parent = path.parent.relative_to(tests_dir)
    except ValueError: return False
    if not rel_parent.parts: return False
    cur = tests_dir
    for part in rel_parent.parts:
        cur = cur / part
        if not (cur / "__init__.py").is_file(): return True
    return False


def detect_py_test_style(root):
    """递归判断 Python 测试该用 pytest 还是 unittest discover。

    pytest 标记（pytest.ini/tox.ini、pyproject.toml 含 pytest、tests/ 下任一层 conftest.py）一律返回 "pytest"；
    无标记时按 pytest 默认收集口径递归找 test_*.py 与 *_test.py。出现 *_test.py、conftest.py、嵌套非包目录、
    解析失败、顶层 import pytest、顶层 def test*，或不继承 TestCase 的顶层 class Test* 时一律返回 "pytest"；
    只有至少找到一个合法 unittest.TestCase 子类且这些 pytest/不确定信号全为 0，才返回 "unittest"。
    """
    scan = _scan_tests_tree(root)
    files = scan["test_files"]
    if _pytest_marked(root, scan): return "pytest"
    if not files: return None
    pytest_signal = bool(scan["scan_error"])
    testcase_found = False
    for p in files:
        if p.name.endswith("_test.py"): pytest_signal = True
        if not p.name.startswith("test_"): continue
        if _nested_test_missing_package(scan["tests_dir"], p): pytest_signal = True
        try:
            tree = ast.parse(p.read_text(encoding="utf-8"), filename=str(p))
        except (OSError, UnicodeDecodeError, SyntaxError, ValueError):
            pytest_signal = True
            continue
        info = _analyze_test_module(tree)
        testcase_found = testcase_found or info["testcase"]
        if info["pytest"]: pytest_signal = True
    if pytest_signal: return "pytest"
    if testcase_found: return "unittest"
    return "pytest"


def detect_precheck(root):
    cmds = []
    def add(c):
        if c not in cmds: cmds.append(c)
    for rel, cmd in (
        ("scripts/repo-check.py", "python3 scripts/repo-check.py ."),
        ("scripts/orphans.py", "python3 scripts/orphans.py ."),
        ("scripts/portability.py", "python3 scripts/portability.py ."),
        ("scripts/boundary.py", "python3 scripts/boundary.py ."),
        ("scripts/sanitize.py", "python3 scripts/sanitize.py scan --root ."),
    ):
        if (root / rel).is_file(): add(cmd)
    style = detect_py_test_style(root)
    if style == "pytest" and _py_test_files(root): add("python3 -m pytest -q")
    elif style == "unittest": add("python3 -m unittest discover -s tests")
    pkg = root / "package.json"
    if pkg.is_file():
        try:
            data = json.loads(pkg.read_text(encoding="utf-8"))
            scripts = data.get("scripts") if isinstance(data, dict) else None
            if isinstance(scripts, dict) and scripts.get("test") and "no test specified" not in str(scripts.get("test")):
                add("npm test")
        except (OSError, ValueError, TypeError): pass
    return cmds


def detect_entries(root):
    out = []
    if (root / "scripts" / "selfcheck.sh").is_file(): out.append("scripts/selfcheck.sh")
    style = detect_py_test_style(root)
    if style: out.append(style)
    pkg = root / "package.json"
    if pkg.is_file():
        try:
            scripts = json.loads(pkg.read_text(encoding="utf-8")).get("scripts")
            if isinstance(scripts, dict):
                for key in sorted(scripts): out.append("package.json scripts.%s" % key)
        except (OSError, ValueError, TypeError, AttributeError): pass
    return out


def build_budget(root, project, visibility, self_hosted):
    max_total, max_macos = 20, 5
    wfs = analyze_workflows(root)
    total_push = sum(j["count"] for w in wfs if w["push"] for j in w["jobs"])
    macos_push = sum(j["macos"] for w in wfs if w["push"] for j in w["jobs"])
    counts = {}; metas = {}
    for w in wfs:
        for j in w["jobs"]:
            for label, meta in (j.get("label_meta") or {}).items():
                cur = metas.setdefault(label, {"self_hosted": False, "os": "unknown"})
                if meta.get("self_hosted"): cur["self_hosted"] = True
                if cur["os"] == "unknown" and meta.get("os") not in (None, "unknown"):
                    cur["os"] = meta["os"]
            for label, n in j["label_counts"].items(): counts[label] = counts.get(label, 0) + n
    runners = []
    for label in sorted(counts):
        low = label.lower(); meta = metas.get(label) or {}
        is_self_hosted = bool(meta.get("self_hosted")) or "self-hosted" in low
        os_name = meta.get("os") or _label_os(label)
        if is_self_hosted:
            cap = max_macos if os_name == "macos" else None
        elif os_name == "macos": cap = max_macos
        elif os_name in ("linux", "windows"): cap = max_total
        else: cap = None
        runners.append({"label": label, "type": "self-hosted" if is_self_hosted else "github-hosted",
                        "os": os_name, "max_concurrency": cap, "jobs_in_workflows": counts[label]})
    for name, cap in dict(self_hosted).items():
        hit = [r for r in runners if r["label"] == name]
        if hit: hit[0].update({"type": "self-hosted", "max_concurrency": cap})
        else: runners.append({"label": name, "type": "self-hosted", "os": "unknown",
                              "max_concurrency": cap, "jobs_in_workflows": 0})
    if not runners:
        runners.append({"label": "ubuntu-latest", "type": "github-hosted", "os": "linux",
                        "max_concurrency": max_total, "jobs_in_workflows": 0})
    notes = []
    if visibility == "unknown": notes.append("可见性探测不到，按保守并发计算（总 %d / macOS %d）" % (max_total, max_macos))
    if total_push > max_total: notes.append("当前单次 push 总 job %d 超过上限 %d，需压缩分片" % (total_push, max_total))
    if macos_push > max_macos: notes.append("当前单次 push macOS job %d 超过上限 %d，需压缩 macOS 分片" % (macos_push, max_macos))
    for w in wfs:
        for j in w["jobs"]:
            for u in j.get("unresolved") or []:
                notes.append("workflow %s 作业 %s 有未解析表达式（%s）：%s，无法静态核对并发（push 触发会被 check 拦下）" % (
                    u.get("file") or w["file"], u.get("job") or j["name"], u.get("field") or "-", u.get("expression") or ""))
    recommended = {
        "max_total_jobs": max_total, "max_macos_jobs": max_macos,
        "current_push_total_jobs": total_push, "current_push_macos_jobs": macos_push,
        "suggested_push_total_jobs": min(total_push, max_total) if total_push else 0,
        "suggested_push_macos_jobs": min(macos_push, max_macos) if macos_push else 0, "notes": notes}
    generated_at = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    return {
        "schema": 1, "project": project, "visibility": visibility,
        "account_limits": {"max_total_jobs": max_total, "max_macos_jobs": max_macos},
        "runners": runners, "recommended_shards": recommended,
        "local_precheck": detect_precheck(root), "detected_entries": detect_entries(root),
        "generated_at": generated_at,
        "workflows": [{"file": w["file"], "name": w["name"], "push": w["push"],
                       "jobs": [{"name": j["name"], "count": j["count"], "macos": j["macos"],
                                 "runners": list(j.get("labels") or j["label_counts"].keys())} for j in w["jobs"]]} for w in wfs],
        "workflow_totals": {"push_jobs": total_push, "push_macos_jobs": macos_push}}


def render_skill(template_text, budget):
    runners = budget.get("runners") or []
    if runners:
        rows = ["| 标签 | 类型 | 系统 | 并发上限 | 当前 workflow 里的 job 数 |", "|---|---|---|---|---|"]
        for r in runners:
            cap = r.get("max_concurrency")
            rows.append("| `%s` | %s | %s | %s | %s |" % (
                r.get("label", "-"), r.get("type", "-"), r.get("os", "-"),
                str(cap) if cap is not None else "未配置", r.get("jobs_in_workflows", 0)))
        runners_table = "\n".join(rows)
    else: runners_table = "（未在 workflow 里探测到 runner）"
    rec = budget.get("recommended_shards") or {}
    rec_lines = [
        "- 单次 push 总 job 上限：%s；当前探测到 %s 个" % (rec.get("max_total_jobs", "-"), rec.get("current_push_total_jobs", 0)),
        "- macOS 并发分片上限：%s；当前探测到 %s 个" % (rec.get("max_macos_jobs", "-"), rec.get("current_push_macos_jobs", 0)),
        "- 建议保留的总 job 数：%s；建议保留的 macOS job 数：%s" % (
            rec.get("suggested_push_total_jobs", 0), rec.get("suggested_push_macos_jobs", 0)),
    ] + ["- 提醒：%s" % n for n in (rec.get("notes") or [])]
    pre = budget.get("local_precheck") or []
    pre_text = "\n".join("- `%s`" % c for c in pre) if pre else "- （未探测到本地预检入口；在 `.factory/ci-budget.json` 的 `local_precheck` 里补）"
    ctx = {
        "project": budget.get("project", "project"), "visibility": budget.get("visibility", "unknown"),
        "max_total_jobs": (budget.get("account_limits") or {}).get("max_total_jobs", 20),
        "max_macos_jobs": (budget.get("account_limits") or {}).get("max_macos_jobs", 5),
        "generated_at": budget.get("generated_at", ""), "runners_table": runners_table,
        "recommended_shards": "\n".join(rec_lines), "precheck_list": pre_text,
        "current_total_jobs": (budget.get("workflow_totals") or {}).get("push_jobs", 0),
        "current_macos_jobs": (budget.get("workflow_totals") or {}).get("push_macos_jobs", 0)}
    return re.sub(r"\{\{\s*([a-z0-9_]+)\s*\}\}", lambda m: str(ctx.get(m.group(1), "")), template_text)


def _inside_root(root_real, path):
    """真实路径严格位于 root_real 内部（不含根本身）。"""
    real = os.path.realpath(str(path))
    try:
        return os.path.commonpath([root_real, real]) == root_real and real != root_real
    except ValueError:
        return False


def _write_guard(root, path):
    """校验要写的路径父目录与最终落点都在项目真实根目录内部，不跟随逃逸的父目录软链接。"""
    root_real = os.path.realpath(str(root))
    path = Path(path); parent = path.parent
    parent_real = os.path.realpath(str(parent))
    if not _inside_root(root_real, parent_real):
        return "目标父目录不在项目根目录内部，拒绝写入：%s" % parent
    final_real = os.path.normpath(os.path.join(parent_real, path.name))
    if not _inside_root(root_real, final_real):
        return "目标落点不在项目根目录内部，拒绝写入：%s" % path
    return None


def _symlink_guard(root, link_path, target):
    err = _write_guard(root, link_path)
    if err: return err
    root_real = os.path.realpath(str(root))
    parent_real = os.path.realpath(str(Path(link_path).parent))
    target_abs = str(target) if os.path.isabs(str(target)) else os.path.join(parent_real, str(target))
    if not _inside_root(root_real, target_abs):
        return "软链接目标不在项目根目录内部，拒绝操作：%s -> %s" % (link_path, target)
    return None


def _preflight_init_dirs(root, project):
    """写任何文件前统一预检父目录：已存在但不是目录（普通文件）或外指软链接就报错。"""
    root_real = os.path.realpath(str(root))
    for rel in (".factory", ".agents", ".agents/skills", ".claude", ".claude/skills",
                ".agent", ".agent/skills", ".agents/skills/ci-%s" % project):
        p = root / rel
        if not os.path.lexists(str(p)): continue
        if os.path.islink(str(p)):
            real = os.path.realpath(str(p))
            try: within = os.path.commonpath([root_real, real]) == root_real
            except ValueError: within = False
            if not within:
                return "父路径 %s 是外指软链接，指向不在项目根目录内部的路径：%s，请改回项目内目录后再运行 init" % (rel, p)
            if not os.path.isdir(real):
                return "父路径 %s 是软链接但目标不是目录（或不存在）：%s，请先修好再运行 init" % (rel, p)
            continue
        if not os.path.isdir(str(p)):
            return "父路径 %s 已存在但不是目录（普通文件），请先删除或改名后再运行 init" % rel
    return None


def ensure_symlink(root, link_path, target, force):
    link_path = Path(link_path)
    err = _symlink_guard(root, link_path, target)
    if err: return "error", err
    parent = link_path.parent; parent.mkdir(parents=True, exist_ok=True)
    if os.path.islink(str(link_path)):
        cur = os.readlink(str(link_path))
        if cur == target: return "kept", None
        if not force: return "conflict", "已存在指向别处的软链接 %s -> %s，未传 --force，不覆盖（要改请加 --force）" % (link_path, cur)
        os.unlink(str(link_path))
    elif os.path.lexists(str(link_path)):
        if link_path.is_dir():
            return "error", "目标已是普通目录，不自动覆盖，请手动移走后再运行 `fac ci init`"
        if not force: return "conflict", "已存在同名文件 %s，未传 --force，不覆盖（要改请加 --force）" % link_path
        os.unlink(str(link_path))
    tmp = parent / (".%s.link-%d" % (link_path.name, os.getpid())); n = 0
    while os.path.lexists(str(tmp)):
        n += 1; tmp = parent / (".%s.link-%d-%d" % (link_path.name, os.getpid(), n))
    os.symlink(target, str(tmp)); os.replace(str(tmp), str(link_path))
    return "created", None


def cmd_init(opts):
    root = opts["root"]; project = detect_project(root)
    err = _preflight_init_dirs(root, project)
    if err:
        if opts["json"]: emit_json({"ok": False, "error": err})
        else: print("ci_kit init：" + err, file=sys.stderr)
        return 1
    visibility = detect_visibility(root)
    try: budget = build_budget(root, project, visibility, opts["self_hosted"])
    except RuntimeError as e:
        if opts["json"]: emit_json({"ok": False, "error": str(e)})
        else: print("ci_kit init：" + str(e), file=sys.stderr)
        return 1
    template_path = Path(__file__).resolve().parent.parent / TEMPLATE_REL
    try: template_text = template_path.read_text(encoding="utf-8")
    except OSError as e:
        msg = "读不到模板 %s：%s" % (template_path, e)
        if opts["json"]: emit_json({"ok": False, "error": msg})
        else: print("ci_kit init：" + msg, file=sys.stderr)
        return 1
    skill_rel = ".agents/skills/ci-%s/SKILL.md" % project
    target = "../../.agents/skills/ci-%s" % project
    for p in (root / ".factory" / "ci-budget.json", root / skill_rel):
        err = _write_guard(root, p)
        if err:
            msg = "ci_kit init：" + err
            if opts["json"]: emit_json({"ok": False, "error": err})
            else: print(msg, file=sys.stderr)
            return 1
    for base in (".claude/skills", ".agent/skills"):
        err = _symlink_guard(root, root / base / ("ci-%s" % project), target)
        if err:
            msg = "ci_kit init：" + err
            if opts["json"]: emit_json({"ok": False, "error": err})
            else: print(msg, file=sys.stderr)
            return 1
    cfg_path = root / ".factory" / "ci-budget.json"
    old_precheck = []
    if cfg_path.is_file():
        try:
            old_budget = json.loads(cfg_path.read_text(encoding="utf-8"))
            if isinstance(old_budget, dict) and isinstance(old_budget.get("local_precheck"), list):
                old_precheck = [c for c in old_budget["local_precheck"] if isinstance(c, str) and c.strip()]
        except (OSError, ValueError, TypeError):
            old_precheck = []
    new_precheck = list(budget.get("local_precheck") or [])
    merged_precheck = []
    for cmd in old_precheck + new_precheck:
        if cmd in AUTO_PY_TEST_CMDS and cmd not in new_precheck: continue
        if cmd not in merged_precheck: merged_precheck.append(cmd)
    budget["local_precheck"] = merged_precheck
    atomic_write(cfg_path, json.dumps(budget, ensure_ascii=False, indent=2) + "\n")
    atomic_write(root / skill_rel, render_skill(template_text, budget))
    warnings = []; links = []
    for base in (".claude/skills", ".agent/skills"):
        lp = root / base / ("ci-%s" % project)
        status, msg = ensure_symlink(root, lp, target, opts["force"])
        links.append({"path": "%s/ci-%s" % (base, project), "target": target, "status": status})
        if msg: warnings.append(msg)
    ok = not warnings
    result = {"ok": ok, "root": str(root), "project": project, "files": [".factory/ci-budget.json", skill_rel],
              "links": links, "warnings": warnings, "budget": budget}
    if opts["json"]: emit_json(result)
    else:
        print("项目：%s（可见性：%s）" % (project, visibility))
        print("已写入：.factory/ci-budget.json"); print("已写入：%s" % skill_rel)
        for l in links:
            label = {"created": "已建立", "kept": "已存在且指向一致，保留",
                     "conflict": "冲突（未覆盖）", "error": "失败"}.get(l["status"], l["status"])
            print("%s软链接：%s -> %s" % (label, l["path"], l["target"]))
        for w in warnings: print("提示：" + w, file=sys.stderr)
    return 0 if ok else 1


# ---------- precheck ----------
def cmd_precheck(opts):
    root = opts["root"]; cfg = root / ".factory" / "ci-budget.json"
    if not cfg.is_file():
        msg = "缺少 .factory/ci-budget.json，请先运行：fac ci init --root ."
        if opts["json"]: emit_json({"ok": False, "error": msg})
        else: print("ci_kit precheck：" + msg, file=sys.stderr)
        return 2
    try: budget = json.loads(cfg.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        msg = "读不懂 .factory/ci-budget.json：%s" % e
        if opts["json"]: emit_json({"ok": False, "error": msg})
        else: print("ci_kit precheck：" + msg, file=sys.stderr)
        return 2
    commands = budget.get("local_precheck") if isinstance(budget, dict) else None
    if commands is None: commands = []
    if not isinstance(commands, list) or any(not isinstance(c, str) or not c.strip() for c in commands):
        msg = ".factory/ci-budget.json 的 local_precheck 要是命令字符串列表"
        if opts["json"]: emit_json({"ok": False, "error": msg})
        else: print("ci_kit precheck：" + msg, file=sys.stderr)
        return 2
    results = []
    for cmd in commands:
        try: p = subprocess.run(cmd, shell=True, cwd=str(root), capture_output=True, text=True)
        except OSError as e:
            msg = "precheck 起不来：%s（%s）" % (cmd, e)
            if opts["json"]: emit_json({"ok": False, "error": msg, "failed": cmd, "results": results})
            else: print("ci_kit precheck：" + msg, file=sys.stderr)
            return 1
        out = (p.stdout or "") + (p.stderr or "")
        results.append({"command": cmd, "returncode": p.returncode, "output": out})
        # Python 3.12+ 的 unittest 收集 0 个用例时退出码是 5（旧版是 0），两种都要先按 0 用例拦下
        zero_tests = "unittest" in cmd and re.search(r"(?m)^Ran 0 tests\b", out)
        if zero_tests or p.returncode != 0:
            code = 1 if zero_tests else p.returncode
            if zero_tests:
                results[-1]["returncode"] = code
                msg = "precheck 失败：%s 仅收集到 0 个用例（拒绝 0 用例假绿）" % cmd
            else:
                msg = "precheck 失败：%s（退出 %d），后续命令不再执行" % (cmd, p.returncode)
            if opts["json"]: emit_json({"ok": False, "failed": cmd, "returncode": code, "message": msg, "results": results})
            else:
                if out.strip(): print(out.rstrip())
                print("ci_kit precheck：" + msg, file=sys.stderr)
            return code if 0 < code < 256 else 1
        if not opts["json"]:
            print("过 %s" % cmd)
            if (p.stdout or "").rstrip(): print((p.stdout or "").rstrip())
    if opts["json"]:
        if results: emit_json({"ok": True, "total": len(results), "results": results})
        else: emit_json({"ok": True, "total": 0, "results": [], "skipped": True,
                         "note": "未配置本地预检项（0 条），未执行验证"})
    elif results: print("precheck 全过（%d 条）" % len(results))
    else: print("未配置本地预检项（0 条），未执行验证")
    return 0


# ---------- check ----------
def cmd_check(opts):
    root = opts["root"]; cfg = root / ".factory" / "ci-budget.json"
    if not cfg.is_file():
        msg = "缺少 .factory/ci-budget.json，请先运行：fac ci init --root ."
        if opts["json"]: emit_json({"ok": False, "error": msg})
        else: print("ci_kit check：" + msg, file=sys.stderr)
        return 2
    try:
        budget = json.loads(cfg.read_text(encoding="utf-8")); limits = budget.get("account_limits") or {}
        max_total = int(limits.get("max_total_jobs")); max_macos = int(limits.get("max_macos_jobs"))
    except (OSError, ValueError, TypeError, AttributeError) as e:
        msg = "读不懂 .factory/ci-budget.json 的 account_limits：%s" % e
        if opts["json"]: emit_json({"ok": False, "error": msg})
        else: print("ci_kit check：" + msg, file=sys.stderr)
        return 2
    try: wfs = analyze_workflows(root)
    except RuntimeError as e:
        if opts["json"]: emit_json({"ok": False, "error": str(e)})
        else: print("ci_kit check：" + str(e), file=sys.stderr)
        return 1
    total = sum(j["count"] for w in wfs if w["push"] for j in w["jobs"])
    macos = sum(j["macos"] for w in wfs if w["push"] for j in w["jobs"])
    violations, suggestions = [], []
    if macos > max_macos:
        violations.append("macOS 并发分片 %d 超过上限 %d" % (macos, max_macos))
        suggestions.append("把 macOS 矩阵分片从 %d 压到 ≤%d（至少减 %d 片，或把部分任务移到 ubuntu-latest）"
                           % (macos, max_macos, macos - max_macos))
    if total > max_total:
        violations.append("单次 push 总 job %d 超过上限 %d" % (total, max_total))
        suggestions.append("压缩矩阵分片或减少 push 触发的 workflow（至少减 %d 个 job，或把部分 workflow 改成手动触发）"
                           % (total - max_total))
    push_unresolved = []
    for w in wfs:
        if not w["push"]: continue
        for j in w["jobs"]:
            for u in j.get("unresolved") or []:
                push_unresolved.append(dict(u))
                who = "workflow %s 作业 %s" % (u.get("file") or w["file"], u.get("job") or j["name"])
                field = u.get("field") or "runs-on"
                violations.append("%s 有未解析表达式（%s）：%s，无法静态核对并发" % (who, field, u.get("expression") or ""))
                suggestions.append("%s 的 %s 改成可静态求值的字面量/矩阵值或显式 matrix 分片，无法静态展开时按 fail-closed 拦下" % (who, field))

    # CI_WAIT_S 联动校验（仅当 scripts/pump.py 存在且顶层定义 CI_WAIT_S = <整数> 时触发）
    pump_path = root / "scripts" / "pump.py"
    ci_wait_s = None
    triggered = False
    ci_wait_error = None
    if pump_path.is_file():
        triggered, ci_wait_s, ci_wait_error = _read_ci_wait_s(pump_path)

    ci_wait_check = None
    if triggered:
        link_ok = True
        if ci_wait_error:
            link_ok = False
            violations.append("CI_WAIT_S 联动校验无法进行：%s" % ci_wait_error)
            suggestions.append("把 scripts/pump.py 的顶层 CI_WAIT_S 改成可静态求值的正整数（如 CI_WAIT_S = 3600）")
        max_timeout_min = None
        max_wf = None
        max_job = None
        wfname = _proj_config(root, "FAC_CI_WORKFLOW")
        prefix = _proj_config(root, "FAC_CI_PREFIX") or "fac-check/"
        if not prefix.endswith("/"): prefix += "/"
        sample_branch = prefix + "probe-00000000"
        relevant = []
        target_found = False
        for w in wfs:
            match_target = bool(wfname) and (w["file"] == wfname or w["name"] == wfname)
            if match_target: target_found = True
            if not w["push"] and not match_target: continue
            if wfname and not match_target and not _branch_matches(w.get("push_branches"), w.get("push_branches_ignore"), sample_branch):
                continue
            relevant.append(w)
        if wfname and not target_found:
            link_ok = False
            violations.append("FAC_CI_WORKFLOW=%s 在 .github/workflows/ 找不到对应 workflow，无法核对 CI_WAIT_S" % wfname)
            suggestions.append("把 .factory/config 或环境里的 FAC_CI_WORKFLOW 改成 .github/workflows/ 下真实存在的 workflow 文件名或 name")
        for w in relevant:
            for j in w["jobs"]:
                if j.get("timeout_unresolved") is not None:
                    link_ok = False
                    who = "workflow %s 作业 %s" % (w["file"], j["name"])
                    violations.append("%s 的 timeout-minutes 有未解析表达式：%s，无法静态核对 CI_WAIT_S"
                                      % (who, j.get("timeout_unresolved")))
                    suggestions.append("%s 的 timeout-minutes 改成可静态求值的数字/矩阵值，求不出时按 fail-closed 拦下" % who)
                    continue
                tm = DEFAULT_JOB_TIMEOUT_MIN if j.get("timeout_missing") else j.get("timeout_minutes")
                if isinstance(tm, (int, float)) and not isinstance(tm, bool) and tm > 0:
                    if max_timeout_min is None or tm > max_timeout_min:
                        max_timeout_min = tm; max_wf = w["file"]; max_job = j["name"]
        if ci_wait_s is not None and not ci_wait_error and ci_wait_s < CI_WAIT_FLOOR_S:
            link_ok = False
            violations.append("CI_WAIT_S %s 低于下限 %d（分片超时+排队至少 %d 秒）"
                              % (ci_wait_s, CI_WAIT_FLOOR_S, CI_WAIT_FLOOR_S))
            suggestions.append("把 scripts/pump.py 的顶层 CI_WAIT_S 调到 >= %d" % CI_WAIT_FLOOR_S)
        need = None
        if max_timeout_min is not None:
            need = max_timeout_min * 60 + CI_WAIT_QUEUE_MARGIN_S
            if ci_wait_s is not None and not ci_wait_error and ci_wait_s <= need:
                link_ok = False
                violations.append("CI_WAIT_S %s 不够（最长 timeout-minutes %s，分片超时+排队需 > %s，且不低于 %d）"
                                  % (ci_wait_s, max_timeout_min, need, CI_WAIT_FLOOR_S))
                suggestions.append("把 scripts/pump.py 的 CI_WAIT_S 调到 >= %d 且 > %s，或把 workflow timeout-minutes 降到可接受范围"
                                   % (CI_WAIT_FLOOR_S, need))
        ci_wait_check = {"ok": link_ok, "ci_wait_s": ci_wait_s,
                         "max_timeout_minutes": max_timeout_min,
                         "min_required_s": need if max_timeout_min is not None else None,
                         "workflow": max_wf, "job": max_job}
        if ci_wait_error:
            ci_wait_check["error"] = ci_wait_error

    ok = not violations
    detail = [{"file": w["file"], "name": w["name"], "push": w["push"],
               "jobs": [{"name": j["name"], "count": j["count"], "macos": j["macos"],
                        "unresolved": list(j.get("unresolved") or [])} for j in w["jobs"]]} for w in wfs]
    result = {"ok": ok, "limits": {"max_total_jobs": max_total, "max_macos_jobs": max_macos},
              "totals": {"jobs": total, "macos_jobs": macos}, "violations": violations,
              "suggestions": suggestions, "unresolved": push_unresolved, "workflows": detail,
              "ci_wait_check": ci_wait_check}
    if opts["json"]: emit_json(result)
    else:
        print("CI 资源核对（上限：总 %d / macOS %d）：" % (max_total, max_macos))
        for w in detail:
            label = "push" if w["push"] else "非 push"
            for j in w["jobs"]:
                print("  %s（%s）作业 %s：%d 个 job（macOS %d）" % (w["file"], label, j["name"], j["count"], j["macos"]))
        print("合计：%d 个 job / macOS %d 个 -> %s" % (total, macos, "合规" if ok else "不合规"))
        for v in violations: print(("超标：" if "超过上限" in v else "违规：") + v)
        for s in suggestions: print("建议：" + s)
    return 0 if ok else 1


# ---------- audit ----------
def _parse_time(value):
    if not value: return None
    s = str(value).strip()
    if s.endswith("Z"): s = s[:-1] + "+00:00"
    try: dt = datetime.datetime.fromisoformat(s)
    except ValueError:
        try: dt = datetime.datetime.strptime(s[:19], "%Y-%m-%dT%H:%M:%S")
        except ValueError: return None
        dt = dt.replace(tzinfo=datetime.timezone.utc)
    if dt.tzinfo is None: dt = dt.replace(tzinfo=datetime.timezone.utc)
    return dt.astimezone(datetime.timezone.utc)


def _iso(dt):
    return dt.replace(microsecond=0).isoformat().replace("+00:00", "Z") if dt else ""


def _job_stage(job, run_created):
    created = _parse_time(job.get("createdAt")) or run_created
    started = _parse_time(job.get("startedAt")); completed = _parse_time(job.get("completedAt"))
    if not started or not completed or completed < started: return None
    queue = max(0.0, (started - created).total_seconds()) if created else 0.0
    steps = job.get("steps") if isinstance(job.get("steps"), list) else []
    first_step, setup = None, 0.0
    for st in steps:
        if not isinstance(st, dict): continue
        ss = _parse_time(st.get("startedAt")); cc = _parse_time(st.get("completedAt"))
        if ss and (first_step is None or ss < first_step): first_step = ss
        if ss and cc and cc > ss and SETUP_RE.match(str(st.get("name") or "").strip()):
            setup += (cc - ss).total_seconds()
    gap = max(0.0, (first_step - started).total_seconds()) if first_step and first_step >= started else 0.0
    total = (completed - started).total_seconds(); prepare = min(total, gap + setup)
    return {"queue": queue, "prepare": prepare, "run": max(0.0, total - prepare), "total": total}


def _pct(part, total):
    return round(part * 100.0 / total, 1) if total > 0 else 0.0


def _shard_base(name):
    s = str(name or "").strip(); m = re.match(r"^(.*?)\s*\(", s)
    return (m.group(1) if m else s).strip() or s


def audit_error(msg, as_json):
    if as_json: emit_json({"ok": False, "error": msg})
    else: print("ci_kit audit：" + msg, file=sys.stderr)
    return 1


def cmd_audit(opts):
    root, days, as_json = opts["root"], opts["days"], opts["json"]
    if "github.com" not in git_output(root, ["remote", "-v"]).lower():
        return audit_error("不是 GitHub 仓库（git remote 里没有 github.com 地址）", as_json)
    gh = shutil.which("gh")
    if not gh: return audit_error("找不到 gh 命令（先安装并登录 GitHub CLI）", as_json)
    env = dict(os.environ, GH_PROMPT_DISABLED="1", NO_COLOR="1")
    try:
        p = subprocess.run([gh, "run", "list", "--limit", "100", "--json",
                            "databaseId,workflowName,name,headSha,headBranch,status,conclusion,createdAt,updatedAt"],
                           cwd=str(root), env=env, capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.SubprocessError) as e: return audit_error("调 gh run list 失败：%s" % e, as_json)
    if p.returncode != 0:
        tail = " / ".join((p.stderr or p.stdout or "").strip().splitlines()[-3:])
        return audit_error("gh run list 失败（退出 %d）：%s" % (p.returncode, tail), as_json)
    try: runs = json.loads(p.stdout or "[]")
    except ValueError as e: return audit_error("gh run list 的输出不是 JSON：%s" % e, as_json)
    if not isinstance(runs, list): return audit_error("gh run list 的输出不是运行列表", as_json)
    now = datetime.datetime.now(datetime.timezone.utc); since = now - datetime.timedelta(days=days)
    picked = []
    for r in runs:
        if not isinstance(r, dict): continue
        ct = _parse_time(r.get("createdAt"))
        if ct is not None and ct >= since: picked.append(r)
    stats = {}
    for r in picked:
        rid = r.get("databaseId") or r.get("id")
        if rid is None: continue
        try:
            vp = subprocess.run([gh, "run", "view", str(rid), "--json",
                                 "jobs,createdAt,updatedAt,conclusion,status,workflowName,name,headSha,headBranch"],
                                cwd=str(root), env=env, capture_output=True, text=True, timeout=120)
        except (OSError, subprocess.SubprocessError) as e:
            return audit_error("调 gh run view %s 失败：%s" % (rid, e), as_json)
        if vp.returncode != 0:
            tail = " / ".join((vp.stderr or vp.stdout or "").strip().splitlines()[-3:])
            return audit_error("gh run view %s 失败（退出 %d）：%s" % (rid, vp.returncode, tail), as_json)
        try: view = json.loads(vp.stdout or "{}")
        except ValueError as e: return audit_error("gh run view %s 的输出不是 JSON：%s" % (rid, e), as_json)
        if not isinstance(view, dict): continue
        wf_name = str(view.get("workflowName") or r.get("workflowName") or view.get("name") or r.get("name") or "unknown")
        st = stats.setdefault(wf_name, {"runs": 0, "jobs": 0, "queue": 0.0, "prepare": 0.0, "run": 0.0,
                                        "shards": {}, "records": []})
        st["runs"] += 1; run_created = _parse_time(view.get("createdAt") or r.get("createdAt"))
        for job in (view.get("jobs") if isinstance(view.get("jobs"), list) else []):
            if not isinstance(job, dict): continue
            stage = _job_stage(job, run_created)
            if stage is None: continue
            st["jobs"] += 1; st["queue"] += stage["queue"]; st["prepare"] += stage["prepare"]; st["run"] += stage["run"]
            st["shards"].setdefault(_shard_base(job.get("name")), []).append(stage["total"])
        st["records"].append({"id": rid, "headSha": view.get("headSha") or r.get("headSha") or "",
                              "headBranch": view.get("headBranch") or r.get("headBranch") or "",
                              "conclusion": str(view.get("conclusion") or r.get("conclusion") or "").lower(),
                              "created": run_created, "updated": _parse_time(view.get("updatedAt") or r.get("updatedAt"))})
    out_wfs = {}
    tot = {"runs": 0, "jobs": 0, "queue": 0.0, "prepare": 0.0, "run": 0.0, "waste": 0.0, "waste_runs": 0}
    for wf_name, st in sorted(stats.items()):
        waste_sec = waste_runs = 0; groups = {}
        for rec in st["records"]:
            key = rec["headSha"] or ("branch:" + rec["headBranch"]) or ("run:" + str(rec["id"]))
            groups.setdefault(key, []).append(rec)
        for recs in groups.values():
            recs = sorted(recs, key=lambda x: (x["created"] or datetime.datetime.min.replace(tzinfo=datetime.timezone.utc), str(x["id"])))
            for rec in recs[:-1]:
                if rec["conclusion"] in FAIL_CONCLUSIONS and rec["created"] and rec["updated"] and rec["updated"] > rec["created"]:
                    waste_sec += (rec["updated"] - rec["created"]).total_seconds(); waste_runs += 1
        total_sec = st["queue"] + st["prepare"] + st["run"]; ratios = []
        for group, vals in st["shards"].items():
            if len(vals) >= 2 and min(vals) > 0:
                ratios.append({"group": group, "ratio": max(vals) / min(vals), "max_seconds": max(vals),
                               "min_seconds": min(vals), "shards": len(vals)})
        ratios.sort(key=lambda x: x["ratio"], reverse=True); imb = ratios[0] if ratios else None
        out_wfs[wf_name] = {
            "runs": st["runs"], "jobs": st["jobs"], "total_seconds": round(total_sec, 2),
            "stages": {
                "queue": {"seconds": round(st["queue"], 2), "pct": _pct(st["queue"], total_sec)},
                "prepare": {"seconds": round(st["prepare"], 2), "pct": _pct(st["prepare"], total_sec)},
                "run": {"seconds": round(st["run"], 2), "pct": _pct(st["run"], total_sec)}},
            "imbalance": None if imb is None else {
                "ratio": round(imb["ratio"], 2), "max_seconds": round(imb["max_seconds"], 2),
                "min_seconds": round(imb["min_seconds"], 2), "group": imb["group"], "shards": imb["shards"]},
            "waste": {"seconds": round(waste_sec, 2), "runs": waste_runs}}
        tot["runs"] += st["runs"]; tot["jobs"] += st["jobs"]; tot["queue"] += st["queue"]
        tot["prepare"] += st["prepare"]; tot["run"] += st["run"]; tot["waste"] += waste_sec; tot["waste_runs"] += waste_runs
    total_all = tot["queue"] + tot["prepare"] + tot["run"]
    result = {"ok": True, "root": str(root), "days": days, "window": {"since": _iso(since), "until": _iso(now)},
              "workflows": out_wfs,
              "totals": {"runs": tot["runs"], "jobs": tot["jobs"], "total_seconds": round(total_all, 2),
                         "stages": {
                             "queue": {"seconds": round(tot["queue"], 2), "pct": _pct(tot["queue"], total_all)},
                             "prepare": {"seconds": round(tot["prepare"], 2), "pct": _pct(tot["prepare"], total_all)},
                             "run": {"seconds": round(tot["run"], 2), "pct": _pct(tot["run"], total_all)}},
                         "waste": {"seconds": round(tot["waste"], 2), "runs": tot["waste_runs"]}}}
    if as_json: emit_json(result)
    else:
        print("近 %d 天（%s ~ %s）CI 统计：" % (days, result["window"]["since"], result["window"]["until"]))
        if not out_wfs: print("  这段时间没有运行记录")
        for wf_name, w in out_wfs.items():
            print("  workflow %s：%d 趟 / %d 个 job，共 %.1f 秒" % (wf_name, w["runs"], w["jobs"], w["total_seconds"]))
            s = w["stages"]
            print("    排队 %.1f 秒（%.1f%%）｜准备 %.1f 秒（%.1f%%）｜运行 %.1f 秒（%.1f%%）" % (
                s["queue"]["seconds"], s["queue"]["pct"], s["prepare"]["seconds"], s["prepare"]["pct"],
                s["run"]["seconds"], s["run"]["pct"]))
            if w["imbalance"]:
                print("    矩阵分片失衡比 max/min %.2f（%s：最慢 %.1f 秒 / 最快 %.1f 秒）" % (
                    w["imbalance"]["ratio"], w["imbalance"]["group"],
                    w["imbalance"]["max_seconds"], w["imbalance"]["min_seconds"]))
            else: print("    矩阵分片失衡比：无（没有可比较的矩阵分片）")
            print("    失败/取消重跑浪费 %.1f 秒（%d 趟）" % (w["waste"]["seconds"], w["waste"]["runs"]))
        ts = result["totals"]["stages"]
        print("合计：%d 趟 / %d 个 job，共 %.1f 秒；排队 %.1f%%｜准备 %.1f%%｜运行 %.1f%%；重跑浪费 %.1f 秒（%d 趟）" % (
            tot["runs"], tot["jobs"], total_all, ts["queue"]["pct"], ts["prepare"]["pct"], ts["run"]["pct"],
            tot["waste"], tot["waste_runs"]))
    return 0


def main(argv):
    opts = parse_args(argv)
    if opts["cmd"] == "init": return cmd_init(opts)
    if opts["cmd"] == "precheck": return cmd_precheck(opts)
    if opts["cmd"] == "check": return cmd_check(opts)
    return cmd_audit(opts)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
