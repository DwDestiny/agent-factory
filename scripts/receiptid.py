#!/usr/bin/env python3
"""验收回执的改动指纹：一份按改动内容（不看上下文），一份给代码留上下文。

用法：receiptid.py <工作树> [diff 范围]。输出四列，用单元分隔符（\\x1f）隔开：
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


def main(argv):
    if len(argv) < 2 or len(argv) > 3:
        sys.stderr.write("用法：receiptid.py <工作树> [diff 范围]\n")
        return 2
    wt = argv[1]
    range_spec = argv[2] if len(argv) == 3 else "HEAD"
    paths = changed_paths(wt, range_spec)
    zero = patch_id(diff_bytes(wt, range_spec, 0))
    legacy = patch_id(diff_bytes(wt, range_spec))
    code = [p for p in paths if not is_doc(p)]
    code_diff = diff_bytes(wt, range_spec, None, code) if code else b""
    ctx = hashlib.sha256(code_diff).hexdigest() if code_diff.strip() else ""
    print("\x1f".join((zero, ctx, legacy, "1" if code else "0")))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
