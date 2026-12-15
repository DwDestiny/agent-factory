#!/usr/bin/env python3
# 核对进产品的图、字体、视频和图标都在 assets/SOURCES.tsv 里有清楚来源。
import fnmatch
import os
import re
import sys
from hashlib import sha256

MEDIA_EXTS = {
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".ico", ".icns", ".avif", ".bmp",
    ".woff", ".woff2", ".ttf", ".otf", ".eot",
    ".mp4", ".webm", ".mov", ".m4v",
}
SKIP_DIRS = {".git", "_tmp", "node_modules", "__pycache__", ".next", ".cache"}
HEADER = ("file", "source", "model_or_url", "license", "hash")
OWN_SOURCES = {"", "self", "own", "original", "project", "generated", "ai", "baseline", "自制", "项目自制", "生成", "模型生成"}
NO_LICENSE = {"", "-", "--", "?", "unknown", "无", "未知", "没写"}


def media_files(root):
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS and not d.startswith(".")]
        for name in filenames:
            ext = os.path.splitext(name)[1].lower()
            if ext not in MEDIA_EXTS:
                continue
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, root).replace(os.sep, "/")
            if rel == "assets/SOURCES.tsv":
                continue
            out.append(rel)
    return sorted(out)


def file_hash(path):
    h = sha256()
    try:
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
    except OSError:
        return ""
    return h.hexdigest()


def norm_hash(text):
    v = (text or "").strip().lower()
    if v.startswith("sha256:"):
        v = v[len("sha256:"):]
    return v


def third_party(source, ref):
    s = (source or "").strip().lower()
    if s in OWN_SOURCES:
        return False
    if re.match(r"https?://", s) or re.match(r"https?://", ref or ""):
        return True
    return s not in OWN_SOURCES


def read_table(root):
    path = os.path.join(root, "assets", "SOURCES.tsv")
    rows, malformed = [], []
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        return [], []
    for no, line in enumerate(lines, 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 5:
            malformed.append("assets/SOURCES.tsv 第 {} 行不是 5 列".format(no))
            continue
        row = dict(zip(HEADER, (x.strip() for x in parts)))
        row["line"] = no
        if no == 1 and row["file"].lower() == "file":
            continue
        rows.append(row)
    return rows, malformed


def is_baseline(row):
    return row.get("file", "").lower() in ("baseline", "*", "基线")


def license_missing(row):
    return third_party(row.get("source", ""), row.get("model_or_url", "")) and row.get("license", "").strip().lower() in NO_LICENSE


def check(root):
    rows, issues = read_table(root)
    explicit = {}
    patterns = []
    baselines = []
    for row in rows:
        if is_baseline(row):
            baselines.append(row)
        elif any(c in row.get("file", "") for c in "*?["):
            patterns.append(row)
        else:
            explicit[row.get("file", "")] = row
    files = media_files(root)
    for rel in files:
        row = explicit.get(rel)
        matched_pattern = None
        if not row:
            for cand in patterns:
                if fnmatch.fnmatchcase(rel, cand.get("file", "")):
                    matched_pattern = cand
                    break
            row = matched_pattern
        if not row and baselines:
            continue
        if not row:
            issues.append("{}：assets/SOURCES.tsv 缺这一行".format(rel))
            continue
        if license_missing(row):
            issues.append("{}：第三方来源没写许可（assets/SOURCES.tsv 第 {} 行）".format(rel, row["line"]))
        want = norm_hash(row.get("hash", ""))
        if not want or want in ("baseline", "基线"):
            if not is_baseline(row) and not any(c in row.get("file", "") for c in "*?["):
                issues.append("{}：来源行没写哈希（assets/SOURCES.tsv 第 {} 行）".format(rel, row["line"]))
            continue
        got = file_hash(os.path.join(root, rel))
        if want != got:
            issues.append("{}：哈希对不上（assets/SOURCES.tsv 第 {} 行）".format(rel, row["line"]))
    return files, issues


def main(argv):
    if len(argv) != 2 or argv[1] in ("-h", "--help"):
        print("用法：sources.py <目录>；核对目录里的图、字体、视频、图标都在 assets/SOURCES.tsv 有一行", file=sys.stderr)
        return 2
    root = os.path.abspath(argv[1])
    if not os.path.isdir(root):
        print("sources.py：没有目录 " + argv[1], file=sys.stderr)
        return 2
    files, issues = check(root)
    for item in issues:
        print(item)
    if issues:
        return 1
    print("来源表齐：{} 个文件".format(len(files)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
