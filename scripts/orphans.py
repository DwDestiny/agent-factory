# Input: 仓库根目录。Output: 没人引用到的文件，一行一个；有就退出 1。
# Pos: 自检用。从入口（SKILL.md、scripts/fac、assets/commands/*）顺着“写了它的路径”往下找，
#      找不到的文件就是孤儿：智能体照着流程走永远读不到它。路径写全，或写相对所在目录的路径，都算引用；只写目录不算。
import os, re, sys
from pathlib import Path

USAGE = ("用法：python3 scripts/orphans.py <仓库根目录>（例：python3 scripts/orphans.py .）\n"
         "Output: 没人引用到的文件，一行一个；有就退出 1。没给目录或目录不存在退 2，不抛 traceback。")

args = sys.argv[1:]
if "-h" in args or "--help" in args:
    print(USAGE)
    sys.exit(0)
if not args:
    print("orphans.py: 缺仓库根目录（第一个参数要给目录，例：python3 scripts/orphans.py .）\n" + USAGE, file=sys.stderr)
    sys.exit(2)
if not os.path.isdir(args[0]):
    print("orphans.py: 目录不存在：%s\n" % args[0] + USAGE, file=sys.stderr)
    sys.exit(2)

root = Path(args[0]).resolve()
skip = {".git", "_tmp", "_ref", "node_modules", "__pycache__"}   # _tmp/_ref 是运行时目录，字节码缓存也不进 Git
files = []
for dp, dirs, fns in os.walk(root):
    at_fac = Path(dp) == root / ".factory"
    dirs[:] = [d for d in dirs if d not in skip and not (at_fac and d in ("pump", "queue"))]
    files.extend(Path(dp) / fn for fn in fns)
rel = {p: p.relative_to(root).as_posix() for p in files}
text = {}
for p in files:
    if p.suffix not in (".png", ".webp", ".jpg", ".svg", ".gif"):
        try:
            text[p] = p.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            pass


def cites(src, dst):
    t = text.get(src, "")
    near = os.path.relpath(dst, src.parent).replace(os.sep, "/")
    # 路径前后不能紧挨着别的路径字符：references/a.md.bak、xreferences/a.md 都不算引用 references/a.md
    edge = lambda p: r"(?<![\w.-])" + re.escape(p) + r"(?![\w-]|\.\w)"
    return any(p in t and re.search(edge(p), t) for p in {rel[dst], near})


seen, todo = set(), [root / "SKILL.md", root / "scripts/fac", *sorted((root / "assets/commands").glob("*.md"))]
while todo:
    s = todo.pop()
    if s in seen:
        continue
    seen.add(s)
    todo += [d for d in files if d not in seen and cites(s, d)]

watch = re.compile(r"(references|assets/(templates|examples|swimlane|commands|ux-standard)|scripts)/")
lost = [rel[p] for p in files if p not in seen and watch.match(rel[p])]
print("\n".join(sorted(lost)))
sys.exit(1 if lost else 0)
