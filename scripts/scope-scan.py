#!/usr/bin/env python3
# Input: --root 仓库根 --scope-file 范围表路径，加 --tree（全仓库跟踪的 .md）或 --diff 范围 --newrev 新提交（只看新增行）。
# Output: 范围清单说法的命中行，一行一条：文件:行<TAB>原文。Pos: scripts/fac 的 land 闸和 health 共用这一处扫描。
import argparse
import os
import re
import subprocess
import sys

T = r"(?:本版不做|下一版(?!本号)|下个版本|后置|不在本版|范围外|out\s+of\s+scope|next\s+release|deferred)"
# 只认写成清单的：词在行首（列表项、加粗、正文都算）、词后面几个字内跟冒号、单独占一个表格格、写在标题里；
# 还有落在这类标题下面的列表项和表格行。句子中间顺口带到的（“修完随下一版发”）不算，不然改到老叙述就拦一次
LIST = re.compile(r"^\s*(?:[-*+]\s+|\d+[.)、]\s*)?(?:\*\*|__)?" + T + r"|" + T + r"[^:：|。；;]{0,6}(?:\*\*|__)?\s*[:：]|\|\s*(?:\*\*)?" + T + r"(?:\*\*)?\s*(?=\|)", re.I)
TERMS = re.compile(T, re.I)
ITEM = re.compile(r"^\s*(?:[-*+]\s+|\d+[.)、]\s*|\|)")
HEADING = re.compile(r"^#{1,6}\s+")
LEDGER = re.compile(r"weeds?|candidates?|history|ledger|台账|历史", re.I)


def rel_scope(root, scope_file):
    """范围表在仓库里的相对路径；在仓库外（多团队共享的那份常常在外面）返回 None。"""
    try:
        rel = os.path.relpath(os.path.realpath(scope_file), os.path.realpath(root))
    except (OSError, ValueError):
        return None
    if rel == ".." or rel.startswith(".." + os.sep) or os.path.isabs(rel):
        return None
    return rel.replace(os.sep, "/")


def exempt_file(path, scope_rel):
    base = path.rsplit("/", 1)[-1]
    if scope_rel and path == scope_rel:
        return True
    if base == "CHANGELOG.md":
        return True
    if path.startswith(".factory/") and LEDGER.search(base):
        return True
    return False


def headings(lines):
    """markdown 小节标题（跳过代码块里的 # 行）：行号、原文。"""
    out = []
    fence = None
    for num, line in enumerate(lines, 1):
        m = re.match(r"^\s*(`{3,}|~{3,})", line)
        if m:
            mark = m.group(1)
            if fence is None:
                fence = mark
            elif mark[0] == fence[0] and len(mark) >= len(fence):
                fence = None
            continue
        if fence is None and HEADING.match(line):
            out.append((num, line))
    return out


def hit(path, num, line, heads):
    here = ""
    for hn, htext in heads:
        if hn > num:
            break
        here = htext
    if "历史" in line or "历史" in here:
        return False
    if HEADING.match(line):
        return bool(TERMS.search(line))
    if LIST.search(line):
        return True
    return bool(TERMS.search(here) and ITEM.match(line) and not re.match(r"^\s*\|[-:| ]+\|?\s*$", line))


def scan_lines(path, lines, wanted=None):
    heads = headings(lines)
    rows = []
    for num, line in enumerate(lines, 1):
        if wanted is not None and num not in wanted:
            continue
        if hit(path, num, line, heads):
            rows.append((path, num, line.rstrip()))
    return rows


def git_text(root, args):
    return subprocess.check_output(
        ["git", "-c", "core.quotePath=false", "-C", root] + args,
        stderr=subprocess.DEVNULL,
    ).decode("utf-8", "replace")


def tree_rows(root, scope_rel):
    names = [x for x in git_text(root, ["ls-files", "--", "*.md"]).splitlines() if x]
    rows = []
    for path in names:
        path = path.replace(os.sep, "/")
        if exempt_file(path, scope_rel):
            continue
        try:
            with open(os.path.join(root, path), encoding="utf-8", newline="") as f:
                lines = f.read().splitlines()
        except (OSError, UnicodeDecodeError):
            continue
        rows.extend(scan_lines(path, lines))
    return rows


def added_by_diff(root, diff_range):
    """diff 里新增的 .md 行：路径、新文件行号、原文。只看 + 行，老的同文件内容不进来（棘轮）。"""
    text = git_text(root, ["diff", "--unified=0", "--no-color", diff_range, "--", "*.md"])
    current = None
    newnum = None
    out = []
    for raw in text.splitlines():
        if raw.startswith("diff --git "):
            current = None
            newnum = None
            continue
        if raw.startswith("+++ "):
            target = raw[4:]
            if target == "/dev/null":
                current = None
            elif target.startswith("b/"):
                current = target[2:]
            else:
                current = target
            continue
        m = re.match(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@", raw)
        if m:
            newnum = int(m.group(1))
            continue
        if current is None or newnum is None:
            continue
        if raw.startswith("+"):
            out.append((current, newnum, raw[1:]))
            newnum += 1
        elif raw.startswith("-") or raw.startswith("\\"):
            continue
        else:
            newnum += 1
    return out


def file_lines_at(root, rev, path):
    try:
        return git_text(root, ["show", "%s:%s" % (rev, path)]).splitlines()
    except (subprocess.CalledProcessError, UnicodeDecodeError):
        return None


def diff_rows(root, scope_rel, diff_range, newrev):
    added = added_by_diff(root, diff_range)
    rows = []
    cache = {}
    for path, num, line in added:
        path = path.replace(os.sep, "/")
        if exempt_file(path, scope_rel):
            continue
        if path not in cache:
            cache[path] = file_lines_at(root, newrev, path)
        lines = cache[path]
        if lines is None:
            rows.append((path, num, line.rstrip()))
            continue
        heads = headings(lines)
        if hit(path, num, line, heads):
            rows.append((path, num, line.rstrip()))
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--scope-file", required=True)
    ap.add_argument("--tree", action="store_true")
    ap.add_argument("--diff")
    ap.add_argument("--newrev")
    args = ap.parse_args()
    if bool(args.tree) == bool(args.diff):
        print("要么 --tree，要么 --diff <范围>", file=sys.stderr)
        return 2
    if args.diff and not args.newrev:
        print("--diff 要配 --newrev", file=sys.stderr)
        return 2
    scope_rel = rel_scope(args.root, args.scope_file)
    try:
        rows = tree_rows(args.root, scope_rel) if args.tree else diff_rows(args.root, scope_rel, args.diff, args.newrev)
    except subprocess.CalledProcessError as e:
        print("git 读不到：%s" % e, file=sys.stderr)
        return 2
    for path, num, line in rows:
        print("%s:%d\t%s" % (path, num, line.replace("\t", " ")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
