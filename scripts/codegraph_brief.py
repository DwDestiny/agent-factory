#!/usr/bin/env python3
"""代码图谱脱敏简报、只读参考上下文与 #157 单调升档信号组装。
Input:  规范化图谱结果 {"status_res", "affected_res", "impact_res"}（scripts/codegraph.py 的信封；缺字段、空字典、provider=none 都安全回退）、
        项目根 root、工作树 wt、角色 role。列表项是字符串（相对路径、"路径:行"、"路径:行:符号"、"调用方 -> 被调方"）或字典
        （符号位置：path/file、symbol/name、line；调用边：caller/source、callee/target；跨仓命中：repo、path）。
Output: render_brief 的 Markdown 简报（不超过 max_lines 行、max_bytes 字节）；write_ref_context 写的 wt/_ref/codegraph-context.md（0o444）；
        build_extra_signals 的四键字典，直接喂 scripts/impact_chains.py 的 compute_chains(extra_signals=...)；graph_meta 的图谱元数据。
Pos:    只搬相对路径、符号名、行号和 caller -> callee 方向，不摘录源码字面量、环境变量、连接串。
        发出前先过 placing.safe_text 去控制字符，再写临时文件用 sanitize.scan_paths 扫，命中就整份丢弃：简报给空串，参考文件不写、删掉旧的。
        简报不套 .factory/sanitize-allow：名单按项目里的路径认，临时文件不在项目里，套上去只会把整份放行。
        codegraph 只在 collect_graph_data 里延迟 import，缺失或出错都降级成 provider=none；配置与联调见 assets/examples/codegraph-setup.md。
"""
import contextlib, os, re, subprocess, tempfile

import placing, sanitize

TITLE = "## 代码图谱调用链简报（自动摘录，只读参考）"
NOTE = "- ……（超出行数或字节上限，已截断）"
REF_DIR, REF_NAME, EXCLUDE_LINE = "_ref", "codegraph-context.md", "/_ref/"
NO_DATA = {"schema": 1, "provider": "none", "ok": False, "fresh": False, "complete": False, "degraded_reason": ""}
UNSAFE_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*\s*=|^[A-Za-z][A-Za-z0-9+.-]*://|fac-sanitize-ok")   # 环境变量赋值、连接串、能让 sanitize 跳过整行的标记：见到就整份丢弃
DRIVE_RE = re.compile(r"^[A-Za-z]:[\\/]")   # 盘符绝对路径：折不成相对路径，只省掉这一项
SYMBOL_RE = re.compile(r"^[A-Za-z_~$][\w$.:#<>-]*$")
SYMBOL_KEYS, EDGE_KEYS, REPO_KEYS = ("symbols", "affected_symbols", "changed_symbols", "targets", "non_leaf_callers"), ("edges", "call_edges"), ("repo", "peer", "repository")

def _text(x):
    """一项统一成单行文字。带控制字符的整个不要：洗掉几个字再拼起来，可能把敏感词洗得认不出来。"""
    raw = "" if x is None else str(x)
    return raw.strip() if placing.safe_text(raw, keep_newlines=False) == raw else ""

def _unsafe(s): return not s or bool(UNSAFE_RE.search(s))
def _dict(x): return x if isinstance(x, dict) else {}
def _list(x): return x if isinstance(x, list) else []
def _uniq(xs): return sorted({x for x in xs if x})
def _first(d, keys): return next((d.get(k) for k in keys if d.get(k) not in (None, "")), "")
def _line(x): return x if isinstance(x, int) and not isinstance(x, bool) and x > 0 else 0
def _symbol(x): return _text(x) if SYMBOL_RE.match(_text(x)) else ""
def _endpoints(xs, root=""): return _uniq(_endpoint(x, root) for x in _list(xs))
def _size(lines): return len(("\n".join(lines) + "\n").encode("utf-8"))
def _signals(xs): return [x for x in xs if not sanitize.KEY_PREFIX_ANY_RE.search(x)]   # 像 token 的不进信号；简报那边另有整份扫描


def _raw(x, out):
    """图谱结果里的原始字符串，一个一个收进 out：敏感样本不管藏在哪个字段，都要过得到扫描。"""
    if isinstance(x, str):
        out.append(x)
    elif isinstance(x, dict):
        _raw(list(x.values()), out)
    elif isinstance(x, list):
        for v in x:
            _raw(v, out)

def _rel(x, root=""):
    """只认项目里的相对路径。绝对路径得落在 root 里面才折成相对；出了根、带 ~ 的都不要。"""
    s = _text(x).replace("\\", "/")
    if _unsafe(s) or s.startswith("~") or DRIVE_RE.match(s) or re.search(r"[\s;\"'`]", s):   # 带空格、引号、分号的不是路径
        return ""
    try:
        if os.path.isabs(s) and not root:
            return ""
        s = os.path.normpath(os.path.relpath(os.path.realpath(s), os.path.realpath(root)) if os.path.isabs(s) else s).replace("\\", "/")
    except (OSError, ValueError):
        return ""
    return "" if s in (".", "..") or s.startswith("../") else s

def _endpoint(x, root=""):
    """一个符号位置，写成 "路径:行 符号名"，缺哪部分省哪部分。字符串认 "路径:行:符号"，或单个符号名、单个路径。"""
    if isinstance(x, dict):
        path, line = _rel(_first(x, ("path", "file", "filename", "filePath", "file_path")), root), _line(_first(x, ("line", "lineno", "row", "startLine", "start_line")))
        sym = _symbol(_first(x, ("symbol", "name", "function", "node")))
    else:
        raw = _text(x)
        if "/" not in raw and _symbol(raw):
            return _symbol(raw)   # 不带斜杠的单个名字：当符号名
        head, tail = tuple(raw.split(" ", 1)) if " " in raw else (raw, "")   # "路径:行 符号名"；也认 "路径:行:符号名"
        parts = head.split(":")
        path, line = _rel(parts[0], root), _line(int(parts[1])) if len(parts) > 1 and parts[1].isdigit() else 0
        sym = _symbol(":".join(parts[2:])) or _symbol(tail)
        if not path and not sym or tail and (not sym or " " in tail):
            return ""
    where = path + (":" + str(line) if path and line else "")
    return " ".join(p for p in (where, sym) if p)

def _paths(xs, root=""):
    """文件列表：字符串当路径；带 repo 的字典写成 仓名:路径。"""
    out = []
    for x in _list(xs):
        d = _dict(x)
        repo, path = (_symbol(_first(d, REPO_KEYS)), _rel(_first(d, ("path", "file", "filename", "filePath", "file_path")), root)) if d else ("", _rel(x, root))
        if path:
            out.append(repo + ":" + path if repo else path)
    return _uniq(out)

def _edge(x, root=""):
    """调用边，方向固定 caller -> callee。字典要同时有两头；字符串按 "甲 -> 乙" 拆。"""
    left, right = x.partition("->")[::2] if isinstance(x, str) else (_first(_dict(x), ("caller", "source", "from")), _first(_dict(x), ("callee", "target", "to")))
    head, tail = _endpoint(left, root), _endpoint(right, root)
    return head + " -> " + tail if head and tail else ""


def graph_meta(status_or_affected):
    """图谱信封的元数据。输入不是字典、值缺了，都按 provider=none、不新鲜、不完整算。"""
    d, reason = _dict(status_or_affected), _text(_dict(status_or_affected).get("degraded_reason"))
    return {"provider": _symbol(d.get("provider")) or "none", "fresh": d.get("fresh") is True, "complete": d.get("complete") is True, "degraded_reason": "" if _unsafe(reason) else reason}

def _collect(data, root):
    """要展示的：元数据、覆盖的文件、五组条目（都已去重排序）。"""
    st, af, im = [_dict(_dict(data).get(name)) for name in ("status_res", "affected_res", "impact_res")]
    syms, edges = [], []
    for sec in (af, im):
        for key in SYMBOL_KEYS:
            syms += _endpoints(sec.get(key), root)
        for key in EDGE_KEYS:
            edges += [_edge(x, root) for x in _list(sec.get(key))]
        for item in _list(sec.get("callers")):   # 调用者：两头都有的算一条边，只给一头的算入边那一头的符号位置
            edges.append(_edge(item, root))
            if not _edge(item, root) and not any(k in _dict(item) for k in ("callee", "target", "to")):
                syms.append(_endpoint(_first(_dict(item), ("caller", "source", "from")) or item, root))
        for node in _list(sec.get("nodes")):
            syms.append(_endpoint(node, root))
            edges += [_edge({"caller": c, "callee": node}, root) for c in _list(_dict(node).get("callers"))]
    covered = _uniq(_paths(st.get("covered_files"), root) + _paths(af.get("covered_files"), root))   # status 和 affected 都可能带覆盖面
    uncovered = _uniq(_paths(st.get("uncovered_files"), root) + _paths(af.get("uncovered_files"), root) + _paths(im.get("uncovered_files"), root))
    groups = (("受影响符号", _uniq(syms)), ("调用边（caller -> callee）", _uniq(edges)), ("跨层文件", _paths(af.get("cross_tier_files"), root)),
              ("跨仓命中", _paths(im.get("cross_repo_hits"), root)), ("未覆盖文件警示", uncovered))
    return graph_meta(st or af or im), covered, groups

def _render(data, role, root):
    """没接图谱（provider=none 且什么都没查到）就给空串，调用方什么都不用拼。"""
    meta, covered, groups = _collect(data, root)
    if meta["provider"] == "none" and not any(v for _, v in groups):
        return ""
    who = _text(role)
    lines = [TITLE, "",
             "- 面向：{}；只有结构化拓扑元数据（路径、符号、行号、调用方向），不含源码".format(who if who and not _unsafe(who) else "作者"),
             "- 提供方：{}；新鲜：{}；完整：{}".format(meta["provider"], *("是" if meta[k] else "否" for k in ("fresh", "complete")))]
    if meta["degraded_reason"]:
        lines.append("- 降级原因：" + meta["degraded_reason"][:120])
    lines.append("- 覆盖：{} 个文件；未覆盖：{} 个文件".format(len(covered), len(groups[-1][1])))
    for name, vals in groups:
        lines += (["- {}：".format(name)] + ["  - " + v for v in vals]) if vals else []
    return "\n".join(lines) + "\n"

def _scan_reason(text):
    """写进临时文件，用 sanitize.scan_paths 扫；有命中就返回说明，没有返回空串。"""
    fd, path = tempfile.mkstemp(prefix="cg-brief-", suffix=".md")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        findings = []
        sanitize.scan_paths([path], findings)
        return "命中脱敏扫描 {} 处，整份丢弃".format(len(findings)) if findings else ""
    finally:
        with contextlib.suppress(OSError):
            os.unlink(path)

def _truncate(text, max_lines, max_bytes):
    """先按行数截、再按字节截：装不下的那一行起换成一句截断说明，不留残缺字节，也不留半行。"""
    all_lines, cap, top, keep = placing.safe_text(text).splitlines(), max(0, int(max_bytes)), max(0, int(max_lines)), []
    for line in all_lines[:top - 1] + [NOTE] if len(all_lines) > top and top else all_lines[:top]:   # 行数超了：最后一个名额留给截断说明
        if _size(keep + [line]) > cap:
            keep[-1:] = [NOTE]   # 字节超了：最后留住的那一行换成截断说明
            break
        keep.append(line)
    while keep and _size(keep) > cap:
        keep.pop(-2 if len(keep) > 1 and keep[-1] == NOTE else -1)
    return "\n".join(keep) + ("\n" if keep else "")


def render_brief_checked(graph_data, *, role="作者", root="", max_lines=45, max_bytes=3200):
    """渲染并给出脱敏诊断 {"text", "dropped", "reason"}。命中敏感项时 text 是空串、dropped=True；没接图谱时 reason=no_data。"""
    raw, items = _render(graph_data, role, root), []
    if not raw:
        return {"text": "", "dropped": False, "reason": "no_data"}
    _raw(graph_data, items)   # 原始数据也扫一遍：敏感样本不管藏在哪个字段，哪怕没进简报，整份也发不出去
    why = _scan_reason(placing.safe_text(raw)) or _scan_reason(placing.safe_text("\n".join(items)))
    why = why or ("原始数据里有像环境变量赋值、连接串或跳过扫描标记的项，整份丢弃" if any(UNSAFE_RE.search(t) for t in items) else "")
    if why:
        return {"text": "", "dropped": True, "reason": why}
    return {"text": _truncate(placing.safe_text(raw), max_lines, max_bytes), "dropped": False, "reason": ""}


def render_brief(graph_data, *, role="作者", root="", max_lines=45, max_bytes=3200):
    """主通道：给 brief.run.md 动态尾段拼的简报。敏感命中、没接图谱都是空串，调用方按空串处理。"""
    return render_brief_checked(graph_data, role=role, root=root, max_lines=max_lines, max_bytes=max_bytes)["text"]


def build_extra_signals(affected_res=None, impact_res=None):
    """scripts/impact_chains.py 的 compute_chains(extra_signals=...) 约定的四键。图谱只有升档的份，定档不在这里做。"""
    af, im = _dict(affected_res), _dict(impact_res)
    return {"non_leaf_callers": _signals(_endpoints(im.get("non_leaf_callers"))), "cross_tier_files": _signals(_paths(af.get("cross_tier_files"))),
            "cross_repo_hits": _signals(_paths(im.get("cross_repo_hits"))), "uncovered_files": _signals(_uniq(_paths(af.get("uncovered_files")) + _paths(im.get("uncovered_files"))))}

def _ref_path(wt):
    """参考文件的落点 wt/_ref/codegraph-context.md。工作树不在、_ref 是软链接或不是目录，就不写。"""
    ref = os.path.join(os.path.realpath(wt), REF_DIR) if wt and os.path.isdir(wt) else ""
    why = "工作树不存在" if not ref else "_ref 是软链接，不往里写" if os.path.islink(ref) else "" if not os.path.lexists(ref) or os.path.isdir(ref) else "_ref 不是目录"
    return (os.path.join(ref, REF_NAME), "") if ref and not why else ("", why)

def _exclude(wt):
    """把 /_ref/ 写进这棵工作树的 info/exclude（路径问 git 要，已有这一行就不重复写）。出错返回说明。"""
    try:
        p = subprocess.run(["git", "-C", wt, "rev-parse", "--git-path", "info/exclude"], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           stdin=subprocess.DEVNULL, timeout=3)
        out = p.stdout.decode("utf-8", "replace").splitlines()
        if p.returncode != 0 or not out or not out[0].strip():
            return "不是可用的 git 工作树"
        path = os.path.normpath(os.path.join(wt, out[0].strip()))   # 给的是相对路径就相对工作树，给绝对路径时 join 原样保留
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a+", encoding="utf-8") as f:
            f.seek(0)
            old = f.read()
            if EXCLUDE_LINE not in [x.strip() for x in old.splitlines()]:
                f.write(("\n" if old and not old.endswith("\n") else "") + EXCLUDE_LINE + "\n")
    except (OSError, subprocess.TimeoutExpired) as exc:
        return "info/exclude 没写成：" + type(exc).__name__
    return ""

def _write_ro(path, text):
    """临时文件加改名写入，新文件是只读（0o444）。旧文件只读，盖掉以前先给它恢复写权限。出错返回说明。"""
    if os.path.islink(path):
        return "参考文件是软链接，不写"
    tmp = ""
    try:
        fd, tmp = tempfile.mkstemp(prefix=".codegraph-context-", dir=os.path.dirname(path))
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        os.chmod(tmp, 0o444)
        os.path.lexists(path) and os.chmod(path, 0o644)
        os.replace(tmp, path)
    except OSError as exc:
        return "写只读参考失败：" + type(exc).__name__
    finally:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
    return ""


def _remove_ref_file(wt, path):
    """安全删掉旧的只读参考文件：只认工作树 _ref 目录下的 codegraph-context.md，不跟软链接。返回 (删没删成, 说明)。"""
    if not wt:
        return False, "工作树不存在"
    if os.path.basename(path) != REF_NAME:
        return False, "文件名不是 " + REF_NAME
    base = os.path.join(os.path.realpath(wt), REF_DIR)
    if os.path.realpath(os.path.dirname(path)) != base:
        return False, "不在工作树 _ref 目录里"
    if os.path.islink(path):
        return False, "参考文件是软链接，不删"
    if not os.path.lexists(path):
        return True, ""
    try:
        os.chmod(path, 0o644)
        os.unlink(path)
    except OSError as exc:
        return False, "删旧只读参考失败：" + type(exc).__name__
    return True, ""


def write_ref_context(root, wt, graph_data, *, max_lines=200, max_bytes=16384):
    """辅通道：写 wt/_ref/codegraph-context.md，返回 {"path", "written", "dropped", "reason"}；命中敏感项或没有可写的内容时不落盘，并删掉旧文件。"""
    path, why = _ref_path(wt)
    out = {"path": path, "written": False, "dropped": False, "reason": why}
    if why:
        return out
    checked = render_brief_checked(graph_data, root=root, max_lines=max_lines, max_bytes=max_bytes)
    if checked["dropped"] or not checked["text"]:
        gone, why = _remove_ref_file(wt, path)
        reason = checked["reason"] or "no_data"
        if not gone:
            reason += "；旧文件没删掉：" + why
        return dict(out, dropped=checked["dropped"], reason=reason)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    why = _exclude(wt) or _write_ro(path, checked["text"])
    return dict(out, written=not why, reason=why)


def collect_graph_data(root, wt=None, base_ref="", targets=()):
    """采集入口：只有调用它才 import codegraph。模块缺失或调用出错，都给 provider=none 的信封，不往外抛。"""
    try:
        import codegraph
        return {"status_res": codegraph.status(root, wt), "affected_res": codegraph.affected(root, wt or root, base_ref) if base_ref else None, "impact_res": codegraph.impact(root, targets) if targets else None}
    except Exception as exc:   # 图谱只是增强通道：它坏了不能挡住派工，原因只留异常名，不带报错原文
        return {"status_res": dict(NO_DATA, degraded_reason="codegraph 不可用：" + type(exc).__name__)}
