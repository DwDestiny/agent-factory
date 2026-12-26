#!/usr/bin/env python3
"""验收回执的改动指纹：一份按改动内容（不看上下文），一份给代码留上下文。

用法：receiptid.py <工作树> [diff 范围]。输出四列，用单元分隔符（\\x1f）隔开；receiptid.py --classify <工作树> [diff 范围] 只打认定结果（docs/version，都不是就空行）；
     receiptid.py --each <工作树>：范围从标准输入一行一个读，一行范围出一行四列（一次算几十段，比一段起一次进程快得多，结果和一段一段算的一样）：
  1. 内容指纹：U0 diff 的 git patch-id（行号、上下文不参与；文档变基后隔壁行变了也不变）
  2. 代码上下文指纹：只取非文档文件，带默认 3 行上下文的原始 diff 摘要（行号也在内，任何挪动、周围被换都变）
  3. 旧指纹：全量 diff 的 git patch-id（旧版回执按它开）
  4. 有没有代码文件：1/0

文档（Markdown 一类，和没有扩展名或 .txt 的更新日志、README、许可证）只按内容指纹认：同节各自加一行是常事，不能互相卡死。
代码 conservatively 另认上下文指纹：同样几行挪到别处、周围实现被别人换掉，都可能让原来验过的行为变了；这种保守作废、重验，
理由是验收证明的是“这几行放在当时的代码里能用”，不是这几行脱离上下文永远安全。
"""
import hashlib
import os
import re
import subprocess
import sys

DOC_EXT = (".md", ".markdown", ".mdown", ".rst", ".adoc")   # .txt 不算：requirements.txt、CMakeLists.txt 是程序读的
DOC_NAME = ("changelog", "news", "history", "readme", "notice", "license", "copying")


def run(argv, data=None):
    return subprocess.run(argv, input=data, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=False).stdout


def patch_id(diff):
    if not diff.strip():
        return ""
    out = run(["git", "patch-id", "--verbatim"], diff).split()
    return out[0].decode("ascii", "replace") if out else ""


def diff_bytes(wt, range_spec, context=None, paths=None):
    cmd = ["git", "-C", wt, "diff", "--binary", "--full-index"]
    if context is not None:
        cmd.append("-U%d" % context)
    cmd.append(range_spec)
    cmd.append("--")
    if paths:
        cmd.extend(paths)
    return run(cmd)


def changed_paths(wt, range_spec):
    raw = run(["git", "-C", wt, "diff", "--name-only", "-z", range_spec, "--"])
    return [x.decode("utf-8", "surrogateescape") for x in raw.split(b"\0") if x]


def is_doc(path):
    base = os.path.basename(path).lower()
    stem, ext = os.path.splitext(base)
    return ext in DOC_EXT or (stem in DOC_NAME and ext in ("", ".txt"))   # changelog.py、readme.js 是代码，按名字开头认会放过去


def behavior_doc(path):
    """是文档但写给智能体看、会改行为：这种不算“纯文档”，照代码一样要验。"""
    parts = [x.lower() for x in path.replace("\\", "/").split("/") if x]
    base = parts[-1] if parts else ""
    if base in ("skill.md", "agents.md", "claude.md", "gemini.md", "claude.local.md"):
        return True
    if base == "copilot-instructions.md" or any((x.startswith(".") and x != ".github") or x in ("references", "commands", "prompts", "instructions", "skills", "agents") for x in parts[:-1]):   # 点开头的目录多是各家工具的规矩，一律从严
        return True
    return "templates" in parts   # 任务书、计划、报告模板都改智能体怎么干活；别的模板也从严


VER = r"\d+(?:\.\d+)+(?:[-+.][0-9A-Za-z.-]+)?"
VER_FULL = re.compile(r"^" + VER + r"$")
VER_ASSIGN = re.compile(
    r"^(?:#\s*define\s+|export\s+)?[\"']?(?:__)?version(?:__)?[\"']?(?:\s*[:=]\s*|\s+)(\"[^\"]+\"|'[^']+'|[^\s,;#]+)[,;]?\s*(?:(?:#|//).*)?$",
    re.IGNORECASE,
)


def version_line(text):
    """一行去掉 diff 前缀后，是不是只写了一个版本号（裸版本、version 字段/常量）。"""
    if VER_FULL.match(text):
        return True
    m = VER_ASSIGN.match(text)
    return bool(m and VER_FULL.match(m.group(1).strip("\"'")))


def version_only_diff(diff):
    """这份单文件 diff 是不是只在改版本号。新建、删除、改名从严不算。"""
    if not diff.strip():
        return False
    changed, body = 0, False   # 文件头只在第一个 @@ 之前：改动行自己以 ++、-- 开头时（++i;、-- 注释）长得像文件头，不能跳过
    for raw in diff.splitlines():
        try:
            line = raw.decode("utf-8", "replace")
        except AttributeError:
            line = raw
        if line.startswith(("new file mode", "deleted file mode", "rename from ", "rename to ", "similarity index ", "old mode", "new mode")):
            return False
        if line.startswith("@@"):
            body = True
        if not body:
            continue
        if line.startswith(("+", "-")):
            changed += 1
            if not version_line(line[1:].strip()):
                return False
    return changed > 0


def skill_version_only_diff(diff):
    """SKILL.md 单文件 diff 是否只改了顶行版本号/日期头（> x.y.z · YYYY-MM-DD ...）。"""
    if isinstance(diff, (bytes, bytearray)):
        raw = bytes(diff)
    else:
        raw = str(diff).encode("utf-8", "replace")
    if not raw.strip():
        return False
    try:
        text = raw.decode("utf-8", "replace")
    except Exception:
        text = raw.decode("utf-8", "replace")
    forbidden = ("new file mode", "deleted file mode", "rename from ", "rename to ", "old mode", "new mode")
    removed = []
    added = []
    body = False   # 文件头只在第一个 @@ 之前：正文里删一行“-- foo”、加一行“++ bar”，diff 里是 --- foo、+++ bar，长得像文件头，不能跳过（同 version_only_diff）
    for line in text.splitlines():
        if line.startswith(forbidden):
            return False
        if line.startswith("@@"):
            body = True
            continue
        if not body:
            continue
        if line.startswith("-"):
            removed.append(line[1:])
        elif line.startswith("+"):
            added.append(line[1:])
    if len(removed) != 1 or len(added) != 1:
        return False
    pat = re.compile(r"^>\s+(" + VER + r")\s+·\s+(\d{4}-\d{2}-\d{2})(.*)$")
    m_old = pat.match(removed[0])
    m_new = pat.match(added[0])
    if not m_old or not m_new:
        return False
    if m_old.group(3) != m_new.group(3):
        return False
    return True


def version_only_paths(wt, range_spec, paths):
    return bool(paths) and all(version_only_diff(diff_bytes(wt, range_spec, 0, [p])) for p in paths)


def classify(wt, range_spec, paths):
    """脚本认定：纯文档（混着纯版本号也算）、纯版本号；都不是空串。文件清单照 is_doc，版本号看 diff 内容，不靠人说。"""
    if not paths:
        return ""
    skill_ver = set()
    for p in paths:
        if os.path.basename(p).lower() == "skill.md":
            if skill_version_only_diff(diff_bytes(wt, range_spec, 0, [p])):
                skill_ver.add(p)
    if any(is_doc(p) and behavior_doc(p) and p not in skill_ver for p in paths):
        return ""
    docs = [p for p in paths if is_doc(p) and p not in skill_ver]
    rest = [p for p in paths if (not is_doc(p)) or p in skill_ver]
    if not rest:
        return "docs"
    ver = set()
    for p in rest:
        if p in skill_ver:
            ver.add(p)
        elif version_only_diff(diff_bytes(wt, range_spec, 0, [p])):
            ver.add(p)
    if len(ver) == len(rest):
        return "version" if not docs else "docs"
    return ""


def ids(wt, range_spec):
    """一个范围的四列：内容指纹、代码上下文指纹、旧指纹、有没有代码文件。"""
    paths = changed_paths(wt, range_spec)
    zero = patch_id(diff_bytes(wt, range_spec, 0))
    legacy = patch_id(diff_bytes(wt, range_spec))
    code = [p for p in paths if not is_doc(p)]
    code_diff = diff_bytes(wt, range_spec, None, code) if code else b""
    ctx = hashlib.sha256(code_diff).hexdigest() if code_diff.strip() else ""
    return "\x1f".join((zero, ctx, legacy, "1" if code else "0"))


def main(argv):
    classify_mode = len(argv) > 1 and argv[1] == "--classify"
    args = argv[2:] if classify_mode else argv[1:]
    if len(argv) > 2 and argv[1] == "--each":
        wt = argv[2]
        for range_spec in sys.stdin.read().split("\n"):
            if range_spec.strip(): print(ids(wt, range_spec.strip()))
        return 0
    if len(args) < 1 or len(args) > 2:
        sys.stderr.write("用法：receiptid.py [--classify] <工作树> [diff 范围]；--each <工作树> 的范围从标准输入一行一个读\n")
        return 2
    wt = args[0]
    range_spec = args[1] if len(args) == 2 else "HEAD"
    paths = changed_paths(wt, range_spec)
    if classify_mode:
        print(classify(wt, range_spec, paths))
        return 0
    print(ids(wt, range_spec))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
