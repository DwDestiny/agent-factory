#!/usr/bin/env python3
"""远程依赖清单扫描与 Node 主版本需求解析（纯标准库）。

plan(wt) 返回清单行字典：kind/sha256/rel/slot/rel_dir/lock_name/manager。
required_node_major(wt, env) 返回项目要求的最低 Node 主版本（int），无要求返回 None。
"""
import fnmatch
import glob
import hashlib
import json
import os
import re
import sys

SKIP_DIRS = {"node_modules", ".git", "_tmp", "_ref", "dist", "build", "vendor", "__pycache__", ".venv", "venv", ".tox", ".mypy_cache"}
NODE_LOCKS = ("package-lock.json", "pnpm-lock.yaml", "yarn.lock")
PY_LOCKS = ("requirements-dev.txt", "requirements.txt")


def warn(msg):
    print("远程依赖：%s" % msg, file=sys.stderr)


def split_rel(rel):
    rel = (rel or "").strip().replace("\\", "/")
    return rel, [x for x in rel.split("/") if x not in ("", ".")]


def safe_rel(wt, rel, quiet=False):
    """相对工作树路径规范化；越界、绝对路径、..、软链接段一律不要。"""
    original = rel
    rel, parts = split_rel(rel)

    def bad(msg):
        if not quiet:
            warn("忽略清单路径 %s：%s" % (original, msg))
        return None

    if not rel or rel.startswith("/") or not parts or any(x == ".." for x in parts):
        return bad("不在工作树内")
    if any(ord(c) < 32 or ord(c) == 127 for c in rel):
        return bad("路径带控制字符")
    cur = wt
    for i, part in enumerate(parts):
        cur = os.path.join(cur, part)
        if os.path.islink(cur):
            return bad("%s 是软链接" % "/".join(parts[:i + 1]))
    rootreal = os.path.realpath(wt)
    real = os.path.realpath(os.path.join(wt, *parts))
    try:
        inside = os.path.commonpath([rootreal, real]) == rootreal and real != rootreal
    except ValueError:
        inside = False
    if not inside:
        return bad("真路径越出工作树（%s）" % real)
    return "/".join(parts)


def safe_dir(wt, rel):
    """扫描出来的目录再做一遍边界核对；返回规范化相对路径或 None。"""
    if rel == ".":
        return "."
    norm = safe_rel(wt, rel, quiet=True)
    if norm is None:
        return None
    path = os.path.join(wt, *norm.split("/"))
    return norm if os.path.isdir(path) and not os.path.islink(path) else None


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError, UnicodeDecodeError):
        return None


def workspace_patterns(wt):
    data = read_json(os.path.join(wt, "package.json")) or {}
    ws = data.get("workspaces")
    if isinstance(ws, dict):
        ws = ws.get("packages")
    if not isinstance(ws, list):
        return []
    return [x for x in ws if isinstance(x, str) and x.strip()]


def workspace_dirs(wt):
    out = set()
    for pattern in workspace_patterns(wt):
        pat = pattern.strip().replace("\\", "/").rstrip("/")
        if not pat or pat.startswith("/") or any(x == ".." for x in pat.split("/")):
            continue
        base = os.path.join(wt, *pat.split("/"))
        try:
            hits = glob.glob(base, recursive=True) if glob.has_magic(base) else [base]
        except (OSError, ValueError):
            continue
        for hit in hits:
            if not os.path.isdir(hit) or os.path.islink(hit):
                continue
            rel = os.path.relpath(hit, wt).replace(os.sep, "/")
            parts = rel.split("/")
            if any(x in SKIP_DIRS for x in parts):
                continue
            norm = safe_dir(wt, rel)
            if norm:
                out.add(norm)
    return out


def scan_dirs(wt):
    """根、package.json#workspaces、深度不超过 2 的子目录（固定跳过依赖/产物目录）。"""
    out = {"."}
    wt = os.path.abspath(wt)
    for dp, dns, _fns in os.walk(wt):
        dns[:] = sorted(d for d in dns if d not in SKIP_DIRS and not os.path.islink(os.path.join(dp, d)))
        rel = os.path.relpath(dp, wt).replace(os.sep, "/")
        if rel != ".":
            depth = len(rel.split("/"))
            if depth <= 2 and safe_dir(wt, rel):
                out.add(rel)
            if depth >= 2:
                dns[:] = []
    out.update(workspace_dirs(wt))
    return sorted(out, key=lambda x: (x != ".", x))


def sha256_file(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def first_lock(wt, rel_dir, names):
    d = wt if rel_dir == "." else os.path.join(wt, *rel_dir.split("/"))
    for name in names:
        p = os.path.join(d, name)
        if os.path.isfile(p) and not os.path.islink(p):
            return name
    return ""


def manager_for(kind, lock_name):
    if kind == "py":
        return "pip"
    if lock_name == "pnpm-lock.yaml":
        return "pnpm"
    if lock_name == "yarn.lock":
        return "yarn"
    return "npm"


def add_row(wt, rows, seen, kind, rel):
    norm = safe_rel(wt, rel)
    if norm is None or norm in seen:
        return
    path = os.path.join(wt, *norm.split("/"))
    if not os.path.isfile(path):
        return
    try:
        digest = sha256_file(path)
    except OSError:
        return
    seen.add(norm)
    rel_dir = os.path.dirname(norm).replace(os.sep, "/") or "."
    lock_name = os.path.basename(norm)
    rows.append({
        "kind": kind,
        "sha256": digest,
        "rel": norm,
        "rel_dir": rel_dir,
        "lock_name": lock_name,
        "manager": manager_for(kind, lock_name),
    })


def auto_rows(wt, rows, seen, kinds=("node", "py")):
    for rel_dir in scan_dirs(wt):
        if "node" in kinds:
            lock = first_lock(wt, rel_dir, NODE_LOCKS)
            if lock:
                add_row(wt, rows, seen, "node", lock if rel_dir == "." else rel_dir + "/" + lock)
        if "py" in kinds:
            lock = first_lock(wt, rel_dir, PY_LOCKS)
            if lock:
                add_row(wt, rows, seen, "py", lock if rel_dir == "." else rel_dir + "/" + lock)


def slot_name(index, rel_dir, lock_name):
    d = "root" if rel_dir == "." else rel_dir.replace("/", "__")
    raw = "%02d__%s__%s" % (index, d, lock_name)
    return re.sub(r"[^A-Za-z0-9._-]+", "-", raw)


def plan(wt, selection="auto", root=None):
    """扫描工作树里的 Node/Python 依赖清单。

    返回按扫描顺序排列的字典列表。slot 是远端 deps-manifest 的无冲突槽位 ID；
    rel_dir 是软链接目标目录（根为 "."，子目录为 "shell" 这类相对路径），绝不带 .. 或绝对路径。
    selection 保留 FAC_REMOTE_DEPS 的 auto/off/node/py/显式路径写法；root 只用于兼容调用方，扫描以 wt 为准。
    """
    wt = os.path.abspath(wt)
    sel = (selection or "auto").strip() or "auto"
    rows, seen = [], set()
    low = sel.lower()
    if low not in ("off", "0", "no", "false"):
        if low == "auto":
            auto_rows(wt, rows, seen)
        else:
            for token in [x for x in re.split(r"[,;\s]+", sel) if x]:
                tl = token.lower()
                if tl in ("off", "0", "no", "false"):
                    rows = []
                    break
                if tl == "auto":
                    auto_rows(wt, rows, seen)
                elif tl in ("node", "npm", "nodejs"):
                    auto_rows(wt, rows, seen, ("node",))
                elif tl in ("py", "python", "python3", "pip", "venv"):
                    auto_rows(wt, rows, seen, ("py",))
                elif tl.startswith("node:"):
                    add_row(wt, rows, seen, "node", token.split(":", 1)[1])
                elif tl.startswith("py:"):
                    add_row(wt, rows, seen, "py", token.split(":", 1)[1])
                else:
                    base = os.path.basename(token).lower()
                    kind = "node" if base == "package-lock.json" or base.endswith("-lock.json") or "package" in base or base in ("pnpm-lock.yaml", "yarn.lock") else "py"
                    add_row(wt, rows, seen, kind, token)
    for i, row in enumerate(rows):
        row["slot"] = row["slot_id"] = slot_name(i, row["rel_dir"], row["lock_name"])
    return rows


def config_value(wt, root, key):
    """项目 .factory/config 里的键（环境变量优先由调用方处理）；只按文本读 KEY=VALUE。"""
    for base in (wt, root):
        if not base:
            continue
        path = os.path.join(base, ".factory", "config")
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                for raw in f:
                    line = raw.rstrip("\r\n")
                    if not line or line.lstrip().startswith("#") or "=" not in line:
                        continue
                    k, v = line.split("=", 1)
                    if k.strip() == key:
                        return v.strip()
        except OSError:
            pass
    return ""


def simple_major(text):
    m = re.match(r"^\s*v?(\d+)(?:[.\s]|$)", (text or "").strip())
    return int(m.group(1)) if m else None


def version_file_major(wt):
    for name in (".nvmrc", ".node-version"):
        try:
            with open(os.path.join(wt, name), encoding="utf-8", errors="replace") as f:
                for raw in f:
                    line = raw.strip()
                    if not line or line.startswith("#"):
                        continue
                    found = simple_major(line.split()[0])
                    if found is not None:
                        return found
        except OSError:
            pass
    return None


def spec_minimum_major(spec):
    """engines.node 的最低主版本：覆盖 >=24、^24.0.0、24.x、24；OR 分支取可满足的最小值。"""
    if not isinstance(spec, str) or not spec.strip():
        return None
    alternatives = []
    for alt in spec.split("||"):
        mins = []
        for op, major in re.findall(r"(>=|>)\s*v?(\d+)(?:\.\d+)*", alt):
            mins.append(int(major) + (1 if op == ">" else 0))
        for major in re.findall(r"[\^~]\s*v?(\d+)(?:\.\d+)*", alt):
            mins.append(int(major))
        for token in re.split(r"\s*,?\s+", alt.strip()):
            if re.fullmatch(r"v?\d+(?:\.\d+|\.[xX*]){0,2}", token):
                mins.append(int(token.lstrip("v").split(".", 1)[0]))
        if mins:
            alternatives.append(max(mins))
    return min(alternatives) if alternatives else None


def engines_major(wt):
    """根与命中 lockfile 的子目录 package.json#engines.node 的最低要求；多处取最高下限。"""
    dirs = ["."]
    try:
        for row in plan(wt):
            if row["kind"] == "node" and row["rel_dir"] not in dirs:
                dirs.append(row["rel_dir"])
    except (OSError, ValueError):
        pass
    found = []
    for rel_dir in dirs:
        path = os.path.join(wt, "package.json") if rel_dir == "." else os.path.join(wt, *rel_dir.split("/"), "package.json")
        data = read_json(path) or {}
        engines = data.get("engines")
        spec = engines.get("node") if isinstance(engines, dict) else None
        major = spec_minimum_major(spec)
        if major is not None:
            found.append(major)
    return max(found) if found else None


def required_node_major(wt, env=None, root=None):
    """按 FAC_NODE_MIN → .nvmrc/.node-version → package.json#engines.node 提取最低 Node 主版本。"""
    env = os.environ if env is None else env
    val = ""
    if hasattr(env, "get"):
        val = (env.get("FAC_NODE_MIN") or "").strip()
    if not val:
        val = config_value(wt, root, "FAC_NODE_MIN")
    if val:
        found = simple_major(val)
        if found is None:
            raise ValueError("FAC_NODE_MIN 要写 Node 主版本（例如 24 或 v24），收到：%s" % val)
        return found
    found = version_file_major(wt)
    if found is not None:
        return found
    return engines_major(wt)


def emit_plan(rows):
    for row in rows:
        print("\t".join([row["kind"], row["sha256"], row["rel"], row["slot"], row["rel_dir"], row["lock_name"], row["manager"]]))


def main(argv):
    if len(argv) < 3 or argv[1] in ("-h", "--help"):
        print("用法：python3 scripts/remote_deps.py plan <工作树> [项目根] [FAC_REMOTE_DEPS]\n"
              "      python3 scripts/remote_deps.py node-major <工作树> [项目根]")
        return 0 if len(argv) >= 2 and argv[1] in ("-h", "--help") else 2
    cmd, wt = argv[1], argv[2]
    root = argv[3] if len(argv) > 3 else ""
    try:
        if cmd == "plan":
            sel = argv[4] if len(argv) > 4 else ""
            if not sel:
                sel = os.environ.get("FAC_REMOTE_DEPS") or config_value(wt, root, "FAC_REMOTE_DEPS") or "auto"
            emit_plan(plan(wt, sel, root))
            return 0
        if cmd == "node-major":
            major = required_node_major(wt, os.environ, root)
            if major is not None:
                print(major)
            return 0
    except (OSError, ValueError) as e:
        print("remote_deps.py：%s" % e, file=sys.stderr)
        return 2
    print("remote_deps.py：不认识的动作：%s" % cmd, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
