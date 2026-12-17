#!/usr/bin/env python3
"""终端呈现组件（只依赖标准库，兼容 Python 3.8+ 与 macOS/Linux）。

给 fac health、fac dispatch status、fac agents 用：TTY 感知的克制配色、区块标题、
对齐表格、单行截断、折叠摘要，以及给脚本消费的 JSON。管道/重定向/自检自动无色；
设了 NO_COLOR（非空或空值都算）也不上色。也可当命令行工具用：
  render [--json] [--holds] [--release] [--full] [--branch=名]  读行协议，见 fac health
  section <标题> | trunc <宽度> [文字] | fold-summary <标题> <展开命令> (items 从标准输入读)
  table [最大宽度] (JSON {headers, rows} 从标准输入读) | table-tsv [最大宽度] (TSV 首行表头)
  agents-json [--lead 名] [--count N] [--enough true|false] (TSV 首行表头)
"""
import json
import os
import re
import shutil
import sys
import unicodedata

ESC = chr(27)
ANSI_RE = re.compile(re.escape(ESC) + r"\[[0-9;]*[A-Za-z]")
CODES = {
    "red": ESC + "[31m",
    "yellow": ESC + "[33m",
    "green": ESC + "[32m",
    "gray": ESC + "[90m",
    "grey": ESC + "[90m",
    "dim": ESC + "[2m",
    "bold": ESC + "[1m",
}
SECTION_TITLES = [
    ("bad", "【要处理】"),
    ("run", "【在跑与排队】"),
    ("res", "【资源与额度】"),
    ("fold", "【条件与历史（已折叠）】"),
]
SECTION_ORDER = [x[0] for x in SECTION_TITLES]
SECTION_NAME = dict(SECTION_TITLES)


def colors_enabled(stream=None):
    """当前输出流要不要上色：是 TTY，且没设 NO_COLOR、TERM 不是 dumb。"""
    if "NO_COLOR" in os.environ:
        return False
    if (os.environ.get("TERM") or "").lower() == "dumb":
        return False
    st = sys.stdout if stream is None else stream
    try:
        return bool(st.isatty())
    except Exception:
        return False


def strip_ansi(s):
    return ANSI_RE.sub("", str(s))


def paint(text, style="", stream=None):
    """按风格包上 ANSI；非 TTY 或 NO_COLOR 时原样返回。"""
    text = str(text)
    code = CODES.get(str(style or "").lower(), "")
    if not code or not colors_enabled(stream):
        return text
    return code + text + ESC + "[0m"


def _char_width(ch):
    if unicodedata.combining(ch):
        return 0
    return 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1


def display_width(s):
    """显示宽度：东亚宽字符算两格，忽略 ANSI 颜色码。"""
    return sum(_char_width(c) for c in strip_ansi(str(s)))


def _one_line(s):
    return str(s).replace("\r\n", " ").replace("\r", " ").replace("\n", " ").replace("\t", " ")


def trunc(s, n):
    """压成一行，按显示宽度截到 n 格以内（超了以 … 结尾）。"""
    s = _one_line(s)
    try:
        n = int(n)
    except (TypeError, ValueError):
        return s
    if n <= 0:
        return ""
    if display_width(s) <= n:
        return s
    if n == 1:
        return "…"
    out = []
    used = 0
    limit = n - 1
    for ch in s:
        w = _char_width(ch)
        if used + w > limit:
            break
        out.append(ch)
        used += w
    return "".join(out) + "…"


def pad(s, width):
    """按显示宽度在右边补空格；已经够宽的原样返回。"""
    s = str(s)
    return s + " " * max(0, int(width) - display_width(s))


def section(title):
    """区块标题：粗体（TTY 才有颜色码），标题统一包成【…】。"""
    t = _one_line(title).strip()
    if not (t.startswith("【") and t.endswith("】")):
        t = "【" + t.strip("【】") + "】"
    return paint(t, "bold")


def table(headers, rows, max_width=None):
    """对齐表格：东亚宽字符按两格算，超 max_width 时逐列收窄并截断。返回多行文本。"""
    headers = [_one_line(h) for h in (headers or [])]
    rows = [[_one_line(c) for c in r] for r in (rows or [])]
    ncols = len(headers)
    for r in rows:
        ncols = max(ncols, len(r))
    if ncols == 0:
        return ""
    headers = headers + [""] * (ncols - len(headers))
    rows = [r + [""] * (ncols - len(r)) for r in rows]
    widths = []
    for i in range(ncols):
        w = display_width(headers[i])
        for r in rows:
            w = max(w, display_width(r[i]))
        widths.append(w)
    if max_width is None or int(max_width) <= 0:
        try:
            max_width = shutil.get_terminal_size((100, 24)).columns
        except Exception:
            max_width = 100
    max_width = int(max_width)
    gap = 2
    avail = max_width - gap * (ncols - 1)
    while sum(widths) > avail:
        i = max(range(ncols), key=lambda j: widths[j])
        if widths[i] <= 2:
            break
        widths[i] -= 1
    lines = []

    def row_line(cells, style=""):
        parts = []
        for i, cell in enumerate(cells):
            cw = widths[i]
            if display_width(cell) > cw:
                cell = trunc(cell, cw)
            parts.append(pad(cell, cw))
        line = (" " * gap).join(parts).rstrip()
        return paint(line, style) if style else line

    if any(headers):
        lines.append(row_line(headers, "bold"))
    for r in rows:
        lines.append(row_line(r))
    return "\n".join(lines)


def fold_summary(label, items, expand_cmd="", count_text=None):
    """折叠摘要一行：没有条目返回空串；有就写条数和怎么展开。"""
    try:
        n = len(list(items or []))
    except TypeError:
        n = 0
    if n == 0:
        return ""
    lab = str(label).strip().rstrip("：:")
    cnt = count_text if count_text is not None else "{} 条".format(n)
    hint = "（{} 展开）".format(expand_cmd) if expand_cmd else ""
    return "{}：{}{}".format(lab, cnt, hint)


def _split_tsv(text):
    """读 TSV：首行是表头，返回 (headers, rows, warns)。#warn 开头的行是提示。"""
    lines = text.splitlines()
    headers = []
    rows = []
    warns = []
    for line in lines:
        if not line:
            continue
        if line.startswith("#warn\t"):
            warns.append(line.split("\t", 1)[1])
            continue
        if line.startswith("#"):
            continue
        cols = line.split("\t")
        if not headers:
            headers = cols
        else:
            rows.append(cols)
    return headers, rows, warns


def _branch_match(key, branch, flt):
    if not flt:
        return True
    f = str(flt)
    fn = f.replace("/", "-")
    k = str(key or "")
    b = str(branch or "")
    return f == k or f == b or fn == k or fn == b.replace("/", "-") or (
        k.startswith("factory-") and fn == "factory/" + k[len("factory-"):])


def render_protocol(lines, mode_json=False, mode_holds=False, mode_release=False,
                    mode_full=False, branch_filter="", bad=False):
    """渲染 fac health 的行协议。返回 (文本, 退出码)。"""
    secs = dict((k, []) for k in SECTION_ORDER)
    fulls = dict((k, []) for k in SECTION_ORDER)
    holds, relholds, relrows, unverified, archived = [], [], [], [], []
    meta = {}
    meta_json = {}
    for raw in lines:
        line = raw.rstrip("\n")
        if not line:
            continue
        c = line.split("\t")
        kind = c[0]
        if kind == "sec" and len(c) >= 4:
            if c[1] in secs:
                secs[c[1]].append((c[2], c[3]))
        elif kind == "full" and len(c) >= 4:
            if c[1] in fulls:
                fulls[c[1]].append((c[2], c[3]))
        elif kind == "hold" and len(c) >= 3:
            holds.append({"branch": c[1], "text": c[2]})
        elif kind == "relhold" and len(c) >= 3:
            relholds.append({"kind": "hold", "branch": c[1], "text": c[2]})
        elif kind == "relrow" and len(c) >= 5:
            relrows.append({"kind": "ledger", "version": c[1], "branch": c[2], "pr": c[3], "text": c[4]})
        elif kind == "unverified" and len(c) >= 2:
            unverified.append(c[1])
        elif kind == "archived" and len(c) >= 2:
            archived.append(c[1])
        elif kind == "meta" and len(c) >= 3:
            meta[c[1]] = c[2]
        elif kind == "meta_json" and len(c) >= 3:
            try:
                meta_json[c[1]] = json.loads(c[2])
            except ValueError:
                meta_json[c[1]] = c[2]
    counts = meta_json.get("counts", {})
    if not isinstance(counts, dict):
        counts = {}
    m_count = counts.get("merge_count", len(holds))
    m_branches = counts.get("merge_branches", len(set(x["branch"] for x in holds)))
    rel_items = relholds + relrows
    r_count = counts.get("release_count", len(rel_items))
    r_branches = counts.get("release_branches", len(set(x["branch"] for x in rel_items)))

    def hold_line(x):
        return "{}：{}".format(x.get("branch", ""), x.get("text", ""))

    def rel_line(x):
        if x.get("kind") == "ledger":
            return "还欠的发版前条件（{}）：{}（PR {}）：{}".format(
                x.get("version", ""), x.get("branch", ""), x.get("pr", ""), x.get("text", ""))
        return "挂着的发版前条件：{}：{}".format(x.get("branch", ""), x.get("text", ""))

    if mode_holds and not mode_json:
        out = []
        if mode_release:
            items = [x for x in relholds if _branch_match(x["branch"], x["branch"], branch_filter)]
            items += [x for x in relrows if _branch_match(x["branch"], x["branch"], branch_filter)]
            if branch_filter:
                if not items:
                    out.append("没有挂着的发版前条件：{}".format(branch_filter))
                else:
                    out.append(paint("发版前条件（{}，共 {} 条）：".format(branch_filter, len(items)), "bold"))
                    out.extend("  " + rel_line(x) for x in items)
            elif not items:
                out.append("没有挂着的发版前条件")
            else:
                out.append(paint("发版前条件（共 {} 条，来自 {} 个分支）：".format(len(items), r_branches), "bold"))
                out.extend("  " + rel_line(x) for x in items)
        else:
            items = [x for x in holds if _branch_match(x["branch"], x["branch"], branch_filter)]
            if branch_filter:
                if not items:
                    out.append("没有挂着的条件：{}".format(branch_filter))
                else:
                    out.append(paint("挂着的条件（{}，共 {} 条）：".format(branch_filter, len(items)), "bold"))
                    out.extend("  " + hold_line(x) for x in items)
            elif not items:
                out.append("没有挂着的条件")
            else:
                out.append(paint("挂着的条件（共 {} 条，来自 {} 个活跃分支）：".format(len(items), m_branches), "bold"))
                out.extend("  " + hold_line(x) for x in items)
        return ("\n".join(out) + ("\n" if out else "")), 0

    cond = []
    if m_count:
        cond.append(("gray", fold_summary(
            "挂着的条件", holds, "fac health --holds",
            count_text="{} 个活跃分支共 {} 条".format(m_branches, m_count))))
    if r_count:
        cond.append(("gray", fold_summary(
            "发版前核对", rel_items, "fac health --holds --release",
            count_text="{} 条来自 {} 个分支".format(r_count, r_branches))))
    if mode_json:
        def texts(sec):
            out = [t for _style, t in secs[sec]]
            if sec == "fold":
                out = out + [t for _style, t in cond]
            return out
        obj = {
            "ok": not bad,
            "bad": bad,
            "exit_code": 1 if bad else 0,
            "base": meta.get("base", ""),
            "root": meta.get("root", ""),
            "sections": dict((sec, texts(sec)) for sec in SECTION_ORDER),
            "needs_attention": texts("bad"),
            "issues": texts("bad"),
            "problems": texts("bad"),
            "running": texts("run"),
            "resources": texts("res"),
            "folded": texts("fold"),
            "holds": {
                "count": m_count,
                "branches": m_branches,
                "active_branches": m_branches,
                "items": holds,
            },
            "release_holds": {
                "count": r_count,
                "branches": r_branches,
                "items": relholds + relrows,
            },
            "release": {
                "count": r_count,
                "branches": r_branches,
                "items": relholds + relrows,
            },
            "unverified_merged": {
                "count": len(unverified),
                "branches": unverified,
            },
            "archived_holds": archived,
            "meta": meta,
        }
        return json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True) + "\n", 0

    rendered = dict((k, list(v)) for k, v in secs.items())
    if mode_full:
        for k in SECTION_ORDER:
            rendered[k].extend(fulls[k])
    rendered["fold"].extend(cond)
    if mode_full:
        for x in holds:
            rendered["fold"].append(("gray", "  " + hold_line(x)))
        for x in rel_items:
            rendered["fold"].append(("gray", "  " + rel_line(x)))
        for name in unverified:
            rendered["fold"].append(("gray", "  合进主线但没有 VERIFIED 的分支：{}".format(name)))
        for name in archived:
            rendered["fold"].append(("gray", "  已归档：{}".format(name)))
    chunks = []
    for sec in SECTION_ORDER:
        items = rendered[sec]
        if not items:
            continue
        block = [section(SECTION_NAME[sec])]
        block.extend(paint(text, style) for style, text in items)
        chunks.append("\n".join(block))
    text = "\n\n".join(chunks)
    if text:
        text += "\n"
    return text, 0


def _cmd_render(argv):
    mode_json = mode_holds = mode_release = mode_full = False
    branch_filter = ""
    bad = False
    for a in argv:
        if a == "--json":
            mode_json = True
        elif a == "--holds":
            mode_holds = True
        elif a == "--release":
            mode_release = True
        elif a in ("--full", "--verbose"):
            mode_full = True
        elif a == "--bad":
            bad = True
        elif a.startswith("--branch="):
            branch_filter = a.split("=", 1)[1]
        elif not a.startswith("-") and not branch_filter:
            branch_filter = a
    lines = sys.stdin.read().splitlines()
    text, rc = render_protocol(lines, mode_json, mode_holds, mode_release, mode_full,
                               branch_filter, bad)
    sys.stdout.write(text)
    return rc


def main(argv):
    if not argv:
        print(__doc__.strip())
        return 2
    cmd = argv[0]
    rest = argv[1:]
    if cmd == "render":
        return _cmd_render(rest)
    if cmd == "section":
        print(section(" ".join(rest)))
        return 0
    if cmd == "trunc":
        if not rest:
            print("用法：cli_ui.py trunc <宽度> [文字]", file=sys.stderr)
            return 2
        text = " ".join(rest[1:]) if len(rest) > 1 else sys.stdin.read().rstrip("\n")
        print(trunc(text, rest[0]))
        return 0
    if cmd == "fold-summary":
        if len(rest) < 2:
            print("用法：cli_ui.py fold-summary <标题> <展开命令>（条目从标准输入按行读）", file=sys.stderr)
            return 2
        items = [x for x in sys.stdin.read().splitlines() if x.strip()]
        s = fold_summary(rest[0], items, rest[1])
        if s:
            print(s)
        return 0
    if cmd in ("table", "table-tsv"):
        maxw = None
        if rest:
            try:
                maxw = int(rest[0])
            except ValueError:
                maxw = None
        raw = sys.stdin.read()
        if cmd == "table":
            try:
                data = json.loads(raw or "{}")
            except ValueError:
                print("table 的标准输入要是 JSON：{\"headers\":[…],\"rows\":[[…],…]}", file=sys.stderr)
                return 2
            headers = data.get("headers") or []
            rows = data.get("rows") or []
        else:
            headers, rows, _warns = _split_tsv(raw)
        out = table(headers, rows, maxw)
        if out:
            print(out)
        return 0
    if cmd == "agents-json":
        lead = os.environ.get("FAC_LEAD", "claude")
        count = 0
        enough = False
        i = 0
        while i < len(rest):
            if rest[i] == "--lead" and i + 1 < len(rest):
                lead = rest[i + 1]
                i += 2
            elif rest[i] == "--count" and i + 1 < len(rest):
                try:
                    count = int(rest[i + 1])
                except ValueError:
                    count = 0
                i += 2
            elif rest[i] == "--enough" and i + 1 < len(rest):
                enough = rest[i + 1].lower() in ("1", "true", "yes")
                i += 2
            else:
                i += 1
        headers, rows, warns = _split_tsv(sys.stdin.read())
        names = headers
        agents = []
        for r in rows:
            rec = dict((names[j] if j < len(names) else str(j), r[j] if j < len(r) else "")
                       for j in range(max(len(names), len(r))))
            name = rec.get("工人", "").rstrip("：:")
            status = rec.get("状态", "")
            billing = rec.get("计费", "")
            path = rec.get("启动脚本", "")
            quota = rec.get("额度", "")
            state = "ok"
            if "没有启动脚本" in status:
                state = "missing_script"
            elif "缺少命令" in status:
                state = "missing_command"
            elif "快速档" in status:
                state = "fast"
            elif "冷却" in status or "额度用完" in status:
                state = "cooling"
            cooling = bool("冷却" in status or "额度用完" in status)
            agents.append({
                "name": name,
                "state": state,
                "status": status,
                "billing": billing,
                "quota": quota,
                "free": billing == "免费",
                "cooling": cooling,
                "cooling_note": status if cooling else "",
                "path": path,
                "usable": state in ("ok", "cooling"),
                "fast": state == "fast",
            })
        obj = {
            "lead": lead,
            "count": count,
            "enough": enough,
            "agents": agents,
            "workers": agents,
            "warnings": warns,
        }
        print(json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True))
        return 0
    print("不认识的子命令：{}。看文件头的用法".format(cmd), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
