#!/usr/bin/env python3
# Input:  项目根/工作树、改动基线、符号或文件目标；本机 codegraph/spannercg CLI 与 FAC_CODEGRAPH* 环境。
# Output: 统一信封 Schema v1 的字典/JSON；索引快照与受影响面缓存只写 _tmp/factory/cg-cache/ 和 worktree info/exclude。
#         本地 info/exclude 全仓只从 append_exclude 写（子命令 append-exclude 给 bash 调）：落点先过 _exclude_target 的软链/越界核验。
# Pos:    v0.15 图谱 Provider 核心（.factory/plan/codegraph-0.15.md）；纯标准库、只扩面不减法，Wave 2 由 impact/flow/repo-check/fac/pump 接入。
import argparse, errno, fcntl, hashlib, json, os, re, shutil, stat, subprocess, sys, tempfile, time
import impact as impact_rules
import placing

SUPPORTED_EXTS = frozenset((".ts .tsx .js .jsx .mjs .cjs .py .go .rs .java .kt .kts .cs .c .h .cc .cpp .cxx .hh .hpp .swift .rb .php .scala .lua .m .mm .pl .pm .r .jl .dart .ex .exs .erl .hrl .hs .lhs .clj .cljs .fs .fsx .vb .groovy .vue .svelte".split()))
SHELL_EXTS = frozenset((".sh", ".bash", ".zsh", ".ksh", ".fish"))
DOC_EXTS = frozenset((".md", ".markdown", ".rst", ".txt", ".adoc"))
STRONG_EXTS = frozenset((".ts", ".tsx", ".go", ".rs", ".java", ".kt", ".kts", ".cs", ".c", ".cc", ".cpp", ".cxx", ".swift"))
SKIP_DIRS = {".git", "_tmp", "node_modules", "vendor", "dist", "build", "__pycache__", ".venv", "venv", ".tox", ".mypy_cache"}
OFFS = ("off", "0", "no", "false")
ON_LIKE = ("on", "1", "true", "yes")
CACHE_DIR = os.path.join("_tmp", "factory", "cg-cache")

def _env(env):
    out = dict(os.environ)
    if env: out.update({str(k): str(v) for k, v in env.items()})
    return out
def _proc_env(env): return _env(env)
def _setting(root, key, env=None):
    v = str(_env(env).get(key, "") or "").strip()
    if v: return v
    try:
        with open(os.path.join(root, ".factory", "config"), encoding="utf-8") as f: lines = f.read().splitlines()
    except (OSError, UnicodeDecodeError): return ""
    for line in lines:
        s = line.strip()
        if s and not s.startswith("#") and "=" in s:
            k, _, val = s.partition("=")
            if k.strip() == key: return val.strip()
    return ""
def _fac_home(env=None):
    e = _env(env); v = str(e.get("FAC_HOME", "") or "").strip()
    if v: return v
    xdg = str(e.get("XDG_CONFIG_HOME", "") or "").strip()
    if xdg: return os.path.join(xdg, "factory")
    return os.path.join(os.path.expanduser("~"), ".config", "factory")
def _machine_cfg(key, env=None):
    """机器级设置：环境变量优先，其次 <FAC_HOME>/config；绝不读项目 .factory/config（和 placing._cfg 同一口径）。"""
    v = str(_env(env).get(key, "") or "").strip()
    if v: return v
    try:
        with open(os.path.join(_fac_home(env), "config"), encoding="utf-8", errors="replace") as f:
            for line in f:
                k, sep, val = line.rstrip("\n").partition("=")
                if sep and k.strip() == key: return val.strip()
    except OSError: pass
    return ""
def _positive_float(raw):
    try: v = float(raw)
    except (TypeError, ValueError): return None
    if v != v or v in (float("inf"), float("-inf")) or v <= 0: return None
    return v
_PROC_SELF_RE = re.compile(r"^/proc/(?:self|thread-self)(?:/|$)")
_PROC_CWD_RE = re.compile(r"^/proc/\d+/(?:task/\d+/)?cwd(?:/|$)")
def _norm_proc_path(x):
    n = os.path.normpath(x)
    while n.startswith("//"): n = n[1:]   # POSIX normpath 保留恰好两个前导斜杠
    return n
def _proc_dynamic(x):
    n = _norm_proc_path(x)
    return bool(_PROC_SELF_RE.match(n) or _PROC_CWD_RE.match(n))
def _dynamic_cwd_path(p):
    """路径（含归一化与前导 // 折叠、任意中间目录软链接逐跳目标与真实路径）是否指向 /proc 的动态 cwd 语义。"""
    if not isinstance(p, str) or not p: return False
    if _proc_dynamic(p): return True
    cur = "/" if p.startswith("/") else os.getcwd()
    pending = [seg for seg in p.split("/") if seg not in ("", ".")]
    hops = 0
    while pending:
        seg = pending.pop(0)
        if seg == "..":
            cur = os.path.dirname(cur.rstrip("/")) or "/"
            continue
        nxt = os.path.join(cur, seg)
        if _proc_dynamic(nxt): return True
        if os.path.islink(nxt):
            hops += 1
            if hops > 40: return True   # 软链接成环/过长：查不清按拦处理
            try: tgt = os.readlink(nxt)
            except OSError: return True
            if _proc_dynamic(tgt): return True
            tparts = [s for s in tgt.split("/") if s not in ("", ".")]
            if os.path.isabs(tgt): cur = "/"
            pending = tparts + pending
            continue
        cur = nxt
    return _proc_dynamic(os.path.realpath(p))
def _configured_codegraph_bin(env=None):
    try:
        with open(os.path.join(_fac_home(env), "codegraph-configured"), encoding="utf-8", errors="replace") as f:
            for line in f:
                k, sep, v = line.partition(":")
                if sep and k.strip() == "bin":
                    p = v.strip()
                    if not p or not os.path.isabs(p): continue
                    if _dynamic_cwd_path(p): continue
                    rp = os.path.realpath(p)
                    if os.path.isfile(rp) and os.access(rp, os.X_OK): return p
    except OSError: pass
    return ""
def _configured_kv(env=None):
    """<FAC_HOME>/codegraph-configured 里的键值（每行「键: 值」，键不分大小写）；文件不存在、读不了都给空字典。只读，不改文件格式。"""
    kv = {}
    try:
        with open(os.path.join(_fac_home(env), "codegraph-configured"), encoding="utf-8", errors="replace") as f:
            for line in f:
                k, sep, v = line.partition(":")
                if sep and k.strip(): kv[k.strip().lower()] = v.strip()
    except OSError: pass
    return kv
def global_configured(env=None):
    """本机全局一次授权成不成立：<FAC_HOME>/codegraph-configured 在、mcp_installed 是 true（不分大小写、忽略空白），并且解析得出可用的 codegraph CLI
    （FAC_CODEGRAPH_BIN、PATH 上的 codegraph，或文件里经绝对路径与动态 cwd 校验的 bin:）。查不到、读不了、认不出一律算没授权；
    隔离的 FAC_HOME 没这份文件时直接 False，不去扫宿主目录。"""
    kv = _configured_kv(env)
    return kv.get("mcp_installed", "").lower() == "true" and bool(_bin(env, "FAC_CODEGRAPH_BIN", "codegraph"))
def should_auto_init(root, env=None):
    """项目没明说时要不要自动建 .codegraph/（单一真源：impact、flow、sync_root_index 都问这里）。FAC_CODEGRAPH 关着一律 False；
    FAC_CODEGRAPH_AUTO_INIT 明写 on/1/true/yes 是 True，明写 off/0/false/no 是 False；空串或 auto 跟本机全局授权走（global_configured），
    所以没授权的隔离机器仍是 False；别的词认不出按拦。"""
    if (_setting(root, "FAC_CODEGRAPH", env) or "").strip().lower() in OFFS: return False
    v = (_setting(root, "FAC_CODEGRAPH_AUTO_INIT", env) or "").strip().lower()
    if v in ON_LIKE: return True
    if v in ("", "auto"): return global_configured(env)
    return False
def _bin(env, key, name):
    e = _env(env); v = str(e.get(key, "") or "").strip(); path = str(e.get("PATH", "") or "")
    if v:
        if os.path.isfile(v) and os.access(v, os.X_OK): return v
        return shutil.which(v, path=path) or ""
    found = shutil.which(name, path=path) or ""
    if not found and key == "FAC_CODEGRAPH_BIN" and name == "codegraph":
        found = _configured_codegraph_bin(env)
    return found
def _dedupe(items):
    out, seen = [], set()
    for x in items or []:
        key = x if isinstance(x, str) else json.dumps(x, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        if key not in seen: seen.add(key); out.append(x)
    return out
def _items(v):
    if v is None or v == "": return []
    vals = v if isinstance(v, list) else [v]
    return _dedupe([placing.safe_text(x, keep_newlines=False) if isinstance(x, str) else x for x in vals])
def _paths(v):
    out = []
    for x in _items(v):
        if isinstance(x, str) and x.strip(): out.append(x.strip())
        elif isinstance(x, dict):
            p = next((x[k] for k in ("path", "file", "filename", "filePath", "file_path") if isinstance(x.get(k), str) and x.get(k).strip()), "")
            if p: out.append(p.strip())
    return _dedupe(out)

def _envelope(provider, start, **kw):
    d = {"schema": 1, "provider": provider, "ok": False, "fresh": False, "complete": False, "degraded_reason": "", "elapsed_ms": 0,
         "indexed_head": "", "target_head": "", "covered_files": [], "uncovered_files": []}
    d.update(kw)
    d["covered_files"], d["uncovered_files"] = _paths(d.get("covered_files")), _paths(d.get("uncovered_files"))
    if d["uncovered_files"] or not d.get("ok"): d["complete"] = False
    d["degraded_reason"] = placing.safe_text(d.get("degraded_reason") or "", keep_newlines=False)
    d["elapsed_ms"] = int((time.monotonic() - start) * 1000)
    return d
def _degraded(start, reason, target_head="", covered=(), uncovered=(), **kw):
    return _envelope("none", start, ok=False, fresh=False, complete=False, degraded_reason=reason,
                     target_head=target_head, covered_files=covered, uncovered_files=uncovered, **kw)
def _run(cmd, cwd, timeout_s, env=None, data=None):
    sec = max(0.05, float(timeout_s or 0))
    try:
        if data is None:
            p = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=sec, stdin=subprocess.DEVNULL, env=_proc_env(env))
        else:
            with tempfile.TemporaryFile() as f:
                f.write(data); f.flush(); f.seek(0)
                p = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=sec, stdin=f, env=_proc_env(env))
    except subprocess.TimeoutExpired: return 124, b"", b"command timed out"
    except (OSError, ValueError) as e: return 127, b"", str(e).encode("utf-8", "replace")
    return p.returncode, p.stdout or b"", p.stderr or b""
def _git(wt, args, timeout_s=3.0, env=None): return _run(["git", "-C", wt] + list(args), None, timeout_s, env)
def _head(wt, timeout_s=3.0, env=None):
    rc, out, _err = _git(wt, ["rev-parse", "HEAD"], timeout_s, env)
    return placing.safe_text(out.decode("utf-8", "replace"), keep_newlines=False).strip() if rc == 0 else ""
def _json_obj(raw):
    try: obj = json.loads(raw.decode("utf-8", "replace"))
    except (UnicodeDecodeError, ValueError): return None
    return obj if isinstance(obj, dict) else None
def _pick(d, *keys): return next((d[k] for k in keys if k in d), None)
def _first_value(d, keys):
    for k in keys:
        v = d.get(k)
        if v is not None and not (isinstance(v, str) and not v.strip()): return v
    return None
def _truthy(v): return (bool(v.strip()) and v.strip().lower() not in OFFS) if isinstance(v, str) else bool(v)
def _change_count(v):
    if isinstance(v, bool): return 1 if v else 0
    if isinstance(v, (int, float)): return int(v)
    if isinstance(v, (list, tuple, set, dict)): return len(v)
    if isinstance(v, str):
        s = v.strip()
        if not s: return 0
        try: return int(s)
        except ValueError: return 1
    return 0
_COMMIT_KEYS = ("indexedCommit", "indexed_commit", "indexedHead", "indexed_head", "commit")
def _has_status_shape(data):
    return isinstance(data, dict) and (isinstance(data.get("pendingChanges"), dict) or isinstance(data.get("index"), dict))
def _has_status_fields(data):
    if not isinstance(data, dict): return False
    if any(data.get(k) is not None and str(data.get(k)).strip() for k in _COMMIT_KEYS): return True
    return _has_status_shape(data)
def _index_fields(data, target_head):
    indexed_val = _first_value(data, _COMMIT_KEYS)
    indexed = "" if indexed_val is None else str(indexed_val).strip()
    if not indexed and _has_status_shape(data):
        reasons = []
        wm = next((data.get(k) for k in ("worktreeMismatch", "worktree_mismatch", "worktreeMismatchWarning", "worktree_mismatch_warning") if _truthy(data.get(k))), None)
        if wm is not None: reasons.append("worktreeMismatch 指示工作树与索引不一致，新鲜度无法证明")
        rb = next((data.get(k) for k in ("rebuildInProgress", "rebuild_in_progress") if _truthy(data.get(k))), None)
        if rb is not None: reasons.append("rebuildInProgress 指示索引正在重建，新鲜度无法证明")
        pc = data.get("pendingChanges")
        if pc is not None and not isinstance(pc, dict):
            reasons.append("pendingChanges 格式无法解析，新鲜度无法证明")
        elif isinstance(pc, dict):
            pending = sum(_change_count(pc.get(k, 0)) for k in ("added", "modified", "removed"))
            if pending != 0: reasons.append("pendingChanges 未清空（added+modified+removed={}），新鲜度无法证明".format(pending))
        idx = data.get("index")
        if idx is not None and not isinstance(idx, dict):
            reasons.append("index 格式无法解析，新鲜度无法证明")
        elif isinstance(idx, dict):
            state = idx.get("state")
            if state is not None and str(state).strip().lower() != "complete":
                reasons.append("index.state={} 不是 complete，索引未完成".format(state))
            if idx.get("filesNeedingReindex") is not None:
                need = _change_count(idx.get("filesNeedingReindex"))
                if need != 0: reasons.append("index.filesNeedingReindex={}，仍有文件等待重建索引".format(need))
            elif idx.get("files_needing_reindex") is not None:
                need = _change_count(idx.get("files_needing_reindex"))
                if need != 0: reasons.append("index.filesNeedingReindex={}，仍有文件等待重建索引".format(need))
        if not reasons: return str(target_head or "").strip(), True, True, ""
        return str(target_head or "").strip(), False, False, "；".join(reasons)
    warning = next((data.get(k) for k in ("worktreeMismatch", "worktree_mismatch", "worktreeMismatchWarning", "worktree_mismatch_warning") if _truthy(data.get(k))), None)
    mismatch = bool(warning) or bool(indexed and target_head and indexed != target_head); missing = not (indexed and target_head)
    fresh = bool(not mismatch and not missing and indexed == target_head)
    complete = data.get("complete") if isinstance(data.get("complete"), bool) else fresh
    if not fresh: complete = False
    reason = "索引提交号缺失，新鲜度无法证明" if missing else ((warning if isinstance(warning, str) and warning.strip() else "indexedCommit != target_head 或 worktreeMismatchWarning") if mismatch else ("索引提交号缺失或不是当前 HEAD，新鲜度无法证明" if not fresh else ""))
    return indexed, fresh, bool(complete), reason
def _fresh_from_status(root, wt, timeout_s, env, target_head):
    st = status(root, wt, timeout_s=timeout_s, env=env)
    if not isinstance(st, dict):
        return str(target_head or "").strip(), False, False, "status 返回不是对象"
    return (str(st.get("indexed_head") or "").strip(), st.get("fresh") is True, st.get("complete") is True,
            str(st.get("degraded_reason") or ""))
def _norm_node(x):
    if not isinstance(x, dict): return x
    out = dict(x)
    for dst, keys in (("path", ("path", "file", "filename", "filePath", "file_path")),
                      ("symbol", ("symbol", "name", "function", "node")),
                      ("line", ("line", "lineno", "row", "startLine", "start_line"))):
        if out.get(dst) in (None, ""):
            v = _first_value(x, keys)
            if v is not None: out[dst] = v
    return out
def _resolve_impact_ref(ref, *maps):
    if isinstance(ref, dict):
        rid = ref.get("id")
        if rid is not None and str(rid).strip():
            key = str(rid).strip()
            for m in maps:
                if key in m: return m[key]
        return _norm_node(ref)
    if ref is None: return None
    key = str(ref).strip()
    if not key: return None
    for m in maps:
        if key in m: return m[key]
    return {"id": key}
def _impact_real_edge(e, *maps):
    if not isinstance(e, dict): return None
    src = _first_value(e, ("source", "caller", "from"))
    dst = _first_value(e, ("target", "callee", "to"))
    if src is None or dst is None: return None
    caller, callee = _resolve_impact_ref(src, *maps), _resolve_impact_ref(dst, *maps)
    if caller is None or callee is None: return None
    out = {k: v for k, v in e.items() if k not in ("source", "target")}
    out.update({"caller": caller, "callee": callee})
    return out
def _impact_parts(data):
    nodes = [_norm_node(x) for x in _items(data.get("nodes"))]
    edges = list(_items(data.get("edges")))
    idmap = {}
    def remember(raw, norm, local=None):
        if isinstance(raw, dict) and raw.get("id") is not None and str(raw.get("id")).strip():
            key = str(raw.get("id")).strip()
            idmap.setdefault(key, norm)
            if local is not None: local[key] = norm
    affected = data.get("affected")
    for item in (affected if isinstance(affected, list) else ([] if affected is None else [affected])):
        norm = _norm_node(item); nodes.append(norm); remember(item, norm)
    defs = data.get("definitions") if isinstance(data.get("definitions"), list) else []
    pairs = []
    for d in defs:
        if not isinstance(d, dict): continue
        dm = {}
        if d.get("id") is not None and str(d.get("id")).strip():
            dn = _norm_node(d); remember(d, dn, dm)
        for item in _items(d.get("affected")):
            norm = _norm_node(item); nodes.append(norm); remember(item, norm, dm)
        pairs.append((d, dm))
    for d, dm in pairs:
        for e in _items(d.get("edges")):
            conv = _impact_real_edge(e, dm, idmap)
            if conv is not None: edges.append(conv)
    return nodes, edges
def _shell_shebang(path):
    try:
        with open(path, "rb") as f: head = f.readline(240).decode("latin-1", "replace")
    except OSError: return False
    return head.startswith("#!") and re.search(r"\b(?:ba|z|k|a)?sh\b", head) is not None

def partition_files(wt, files):
    """按后缀拆受支持/未覆盖；Shell shebang 与无后缀脚本一律 fail-closed 到 uncovered。"""
    covered, uncovered = [], []
    for raw in files or []:
        f = str(raw or "").strip().replace(os.sep, "/")
        if not f: continue
        base, ext = os.path.basename(f), os.path.splitext(f)[1].lower()
        shell = _shell_shebang(os.path.join(wt, f)) if ext in SUPPORTED_EXTS or not ext else False
        ok = ext in SUPPORTED_EXTS and not shell and base.lower() != "dockerfile" and not base.lower().endswith(".dockerfile")
        (covered if ok else uncovered).append(f)
    return covered, uncovered
def _count_tree(root):
    total = supported = shell = docs = strong = 0
    for dp, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for fn in files:
            total += 1; ext = os.path.splitext(fn)[1].lower()
            if ext in SUPPORTED_EXTS: supported += 1; strong += ext in STRONG_EXTS
            if ext in SHELL_EXTS or (not ext and _shell_shebang(os.path.join(dp, fn))): shell += 1
            docs += ext in DOC_EXTS
    return total, supported, shell, docs, strong

def profile_project(root, env=None):
    """轻量只读画像：不跑子进程、不联网、不写盘；tier 是项目目标档，provider 是按本机工具实际推荐的后端。"""
    start, root = time.monotonic(), os.path.abspath(root)
    mode = (_setting(root, "FAC_CODEGRAPH", env) or "auto").strip().lower()
    cg, sp = _bin(env, "FAC_CODEGRAPH_BIN", "codegraph"), _bin(env, "FAC_SPANNERCG_BIN", "spannercg")
    endpoint = str(_env(env).get("FAC_SPANNERCG_ENDPOINT", "") or "").strip()
    spanner_ready = bool(sp and endpoint)
    total, supported, shell, docs, strong = _count_tree(root)
    topology = os.path.isfile(os.path.join(root, ".factory", "topology.json"))
    ratio = (shell + docs) / float(total or 1)
    if topology or strong >= 1500: tier = 2
    elif supported < 50 or ratio > 0.8: tier = 3
    else: tier = 1
    provider = hint = reason = ""
    if mode == "off":
        tier, hint, reason = 3, "FAC_CODEGRAPH=off：已显式关闭代码图谱，使用内置确定性基线", "FAC_CODEGRAPH=off"
    elif mode not in ("auto", "codegraph", "spannercg"): hint = reason = "FAC_CODEGRAPH 只认 auto/codegraph/spannercg/off"
    elif mode == "codegraph":
        tier = 1
        if cg: provider = "codegraph"
        else: hint = reason = "未检测到 codegraph CLI：请安装 codegraph 或设置 FAC_CODEGRAPH_BIN；当前使用内置基线"
    elif mode == "spannercg":
        tier = 2
        if spanner_ready: provider = "spannercg"
        else: hint = reason = "未配通 spannercg：请设置 FAC_SPANNERCG_BIN 与 FAC_SPANNERCG_ENDPOINT；当前使用内置基线"
    elif tier == 1:
        if cg: provider = "codegraph"
        else: hint = "未检测到 codegraph CLI：请安装 codegraph 或设置 FAC_CODEGRAPH_BIN；当前使用内置基线"
    elif tier == 2:
        if spanner_ready: provider = "spannercg"
        elif cg: provider, hint = "codegraph", "未配通 spannercg Tier 2：已平滑降级到本机 codegraph Tier 1"
        else: hint = "未配通 spannercg/codegraph：设置 FAC_SPANNERCG_BIN 与 FAC_SPANNERCG_ENDPOINT，或安装 codegraph；当前使用内置基线"
    elif tier == 3: hint = reason = "项目画像 Tier 3，auto 下用内置基线；要用图谱设 FAC_CODEGRAPH=codegraph"
    provider = provider or "none"
    out = _envelope(provider, start, ok=True, fresh=False, complete=True, degraded_reason=reason)
    out.update({"tier": tier, "mode": mode, "hint": hint, "total_files": total, "supported_files": supported, "shell_files": shell,
                "doc_files": docs, "shell_doc_ratio": round(ratio, 4), "strong_typed_files": strong, "has_topology": topology,
                "codegraph_bin": cg, "spannercg_bin": sp, "spannercg_endpoint": endpoint, "spannercg_ready": spanner_ready})
    return out
def remote_plan(root, project="", env=None):
    """远端 prepare 的 codegraph 计划：Tier 1/2 且 FAC_REMOTE_CODEGRAPH != off 才按需建远端共享索引。
    project 保留兼容旧调用；远端共享缓存目录名只由 remote.sh 的 REPO_KEY 算一份，Python 侧不再另算。"""
    root = os.path.abspath(root)
    prof = profile_project(root, env)
    mode = (_setting(root, "FAC_REMOTE_CODEGRAPH", env) or "auto").strip().lower()
    if mode not in ("auto", "off"): mode = "auto"
    tier = prof["tier"]
    enabled = mode != "off" and tier in (1, 2)
    reason = "FAC_REMOTE_CODEGRAPH=off" if mode == "off" else ("" if enabled else "项目画像 Tier {}，不建远端索引".format(tier))
    tmo = _positive_float(_machine_cfg("FAC_CODEGRAPH_INIT_TIMEOUT_S", env))
    if tmo is None: tmo = 300.0
    return {"enabled": enabled, "tier": tier, "mode": mode, "reason": reason, "timeout_s": tmo}

def _backend(root, env):
    prof = profile_project(root, env)
    provider = prof["provider"]
    key, name = ("FAC_SPANNERCG_BIN", "spannercg") if provider == "spannercg" else ("FAC_CODEGRAPH_BIN", "codegraph")
    return prof, provider, (_bin(env, key, name) if provider != "none" else ""), name

def status(root, wt=None, *, timeout_s=3.0, env=None):
    start, root, wt = time.monotonic(), os.path.abspath(root), os.path.abspath(wt or root)
    prof, provider, exe, name = _backend(root, env)
    if prof["mode"] == "off": return _degraded(start, "FAC_CODEGRAPH=off")
    target = _head(wt, timeout_s, env)
    if provider == "none": return _degraded(start, prof["degraded_reason"] or prof["hint"] or "无可用代码图谱后端", target)
    if not exe: return _degraded(start, "找不到 {} CLI".format(name), target)
    rc, out, err = _run([exe, "status", "--json"], wt, timeout_s, env)
    if rc != 0: return _degraded(start, "{} status 失败/超时：{}".format(name, placing.safe_text(err.decode("utf-8", "replace"), keep_newlines=False)[:240]), target)
    data = _json_obj(out)
    if data is None: return _degraded(start, "{} status 输出不是合法 JSON".format(name), target)
    indexed, fresh, complete, why = _index_fields(data, target)
    ok = data.get("ok") is not False
    if not ok: why = str(data.get("error") or why or "{} status 报告不可用".format(name)); fresh = complete = False
    return _envelope(provider if ok else "none", start, ok=ok, fresh=fresh, complete=complete, degraded_reason=why,
                     indexed_head=indexed, target_head=target, covered_files=_paths(data.get("covered_files")),
                     uncovered_files=_paths(data.get("uncovered_files")), index_present=os.path.isdir(os.path.join(wt, ".codegraph")), tier=prof["tier"])
def _atomic_write(path, data, mode=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".atomic-", dir=os.path.dirname(path))
    if mode is not None: os.fchmod(fd, mode)   # mkstemp 建的是 0600；调用方给了权限就照它（exclude 原文件权限照搬）
    with os.fdopen(fd, "wb") as f: f.write(data)
    os.replace(tmp, path)
def _within(path, root_real):
    real = os.path.realpath(path)
    return real == root_real or real.startswith(root_real + os.sep)
def _exclude_target(wt, timeout_s, env):
    """定 info/exclude 的真实路径，先过 fail-closed 核验（口径同 adopt_migrations._git_info_exclude_path），返回 (路径, 错误)：
    wt/.git 是软链拒写（合法 worktree 的 .git 是普通文件，照常）；common_dir、common_dir/info、exclude 都不能是软链、类型要对，
    exclude 的父目录和真实路径都要落在 realpath(common_dir) 里。任一不满足带错返回，调用方不建目录、不写盘。"""
    def text(s): return placing.safe_text(s.decode("utf-8", "replace") if isinstance(s, bytes) else s, keep_newlines=False)[:200]
    if os.path.islink(os.path.join(wt, ".git")):
        return "", "拒绝写入 info/exclude：.git 是软链接，可能写向仓库外部"
    rc, out, err = _git(wt, ["rev-parse", "--path-format=absolute", "--git-common-dir"], timeout_s, env)
    if rc == 0:
        common_dir = placing.safe_text(out.decode("utf-8", "replace"), keep_newlines=False).strip()
    else:
        rc, out, err = _git(wt, ["rev-parse", "--git-common-dir"], timeout_s, env)
        if rc != 0: return "", "git rev-parse --git-common-dir 失败：" + text(err)
        raw = placing.safe_text(out.decode("utf-8", "replace"), keep_newlines=False).strip()
        common_dir = raw if os.path.isabs(raw) else os.path.join(wt, raw)
    if not common_dir: return "", "git rev-parse --git-common-dir 返回空"
    if os.path.islink(common_dir): return "", "拒绝写入 info/exclude：git common dir 是软链接，可能写向仓库外部"
    common_real = os.path.realpath(common_dir)
    if not os.path.isdir(common_real): return "", "git common dir 不存在或不是目录：{}".format(text(common_dir))
    info_dir, ex_path = os.path.join(common_real, "info"), os.path.join(common_real, "info", "exclude")
    for p, label, want_dir in ((info_dir, ".git/info", True), (ex_path, ".git/info/exclude", False)):
        if os.path.islink(p): return "", "拒绝写入 info/exclude：{} 是软链接，可能写向仓库外部".format(label)
        if os.path.exists(p) and (not os.path.isdir(p) if want_dir else os.path.isdir(p)):
            return "", "拒绝写入 info/exclude：{} 类型异常（期望{}）".format(label, "目录" if want_dir else "文件")
        if not _within(p, common_real): return "", "拒绝写入 info/exclude：{} 真实路径越出 git common dir".format(label)
    if not _within(os.path.dirname(ex_path), common_real): return "", "拒绝写入 info/exclude：父目录真实路径越出 git common dir"
    return ex_path, ""
def append_exclude(wt, pattern, timeout_s=5, env=None):
    """全仓本地 info/exclude 的统一写入入口（fac init、start.check_p1、图谱的 _write_exclude 都走这里）：把一条忽略规则 pattern 写进这棵工作树
    所在仓的 info/exclude。落点由 _exclude_target 定，先过同一套 fail-closed 核验（.git、common dir、.git/info、exclude 是软链或越界一律拒，
    不建目录、不写盘；合法 worktree 落主仓 common dir）。已有同一行（剥空白、去末尾 / 后相同）就不重复写。
    写入拿 info 目录的排他锁：两个进程同时来先后各写各的，不丢对方那一行；临时文件加改名，做到一半被杀只留一个 .atomic-* 临时文件，exclude 本身完好。
    exclude 原文件的权限照搬（mkstemp 建的是 0600，直接换上去共享仓里别的用户就读不了），新文件按 0666 去掉 umask，同 git 自己建的。
    出错返回非空说明（空串是写成了或本来就有），调用方拿到说明就不建目录、不写盘。"""
    pat = str(pattern if pattern is not None else "").strip()
    if not pat or "\n" in pat or "\r" in pat: return "写 info/exclude：忽略规则是空的或带换行：{!r}".format(pat)
    if pat[0] in "#!": return "写 info/exclude：忽略规则不能以 # 或 ! 开头：{}".format(pat)
    wt = os.path.abspath(wt)
    p, err = _exclude_target(wt, timeout_s, env)
    if err: return err
    flags = os.O_RDONLY | getattr(os, "O_DIRECTORY", 0)
    try: dfd = os.open(os.path.dirname(p), flags)
    except FileNotFoundError:   # 还没有 info 目录：落点核过了在 common dir 里，建出来再锁
        os.makedirs(os.path.dirname(p), exist_ok=True)
        try: dfd = os.open(os.path.dirname(p), flags)
        except OSError as e: return "写 info/exclude 失败：{}".format(e)
    except OSError as e: return "写 info/exclude 失败：{}".format(e)
    try:
        try: fcntl.flock(dfd, fcntl.LOCK_EX)
        except OSError: pass   # 个别文件系统不给目录上锁：只少了并发保护，上面的软链和越界核验照旧
        try:
            with open(p, "rb") as f: text = f.read().decode("utf-8", "surrogateescape")
        except FileNotFoundError: text = ""   # 还没有 exclude：当空文件新建
        except OSError as e: return "读 info/exclude 失败：{}".format(e)   # 读不了就不改：不能盖掉没看过的内容
        lines = text.split("\n")
        if lines and lines[-1] == "": lines.pop()   # 末尾换行不算一行；内容原样留着（含不是 UTF-8 的字节）
        key = pat.rstrip("/")
        if any(x.strip().rstrip("/") == key for x in lines): return ""
        try:
            um = os.umask(0); os.umask(um)
            mode = stat.S_IMODE(os.lstat(p).st_mode) if os.path.lexists(p) else 0o666 & ~um
            _atomic_write(p, ("\n".join(lines + [pat]) + "\n").encode("utf-8", "surrogateescape"), mode)
        except OSError as e: return "写 info/exclude 失败：{}".format(e)
        return ""
    finally:
        os.close(dfd)   # 关句柄即放锁
def _write_exclude(wt, timeout_s, env):
    return append_exclude(wt, ".codegraph/", timeout_s, env)
_LOCK_BUSY_ERRNOS = (errno.EAGAIN, errno.EWOULDBLOCK, errno.EACCES)
class _lock:
    """root 级索引锁（_tmp/factory/cg-cache/root.lock）。nonblocking=True 用 LOCK_NB：拿不到立刻关句柄抛 BlockingIOError（或同义 errno 的 OSError），
    不阻塞调用方（调度室主循环里的巡检就靠这个不被别的进程的长 init 卡死）。缺省仍阻塞，老调用方口径不变。"""
    def __init__(self, root, nonblocking=False):
        self.path = os.path.join(root, CACHE_DIR, "root.lock"); self.nonblocking = nonblocking
    def __enter__(self):
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        self.f = open(self.path, "a+b")
        try:
            fcntl.flock(self.f.fileno(), fcntl.LOCK_EX | (fcntl.LOCK_NB if self.nonblocking else 0))
        except OSError as e:
            self.f.close()
            if self.nonblocking and (isinstance(e, BlockingIOError) or e.errno in _LOCK_BUSY_ERRNOS):
                raise BlockingIOError(e.errno, e.strerror or "lock busy", self.path)
            raise
        return self.f
    def __exit__(self, *_):
        fcntl.flock(self.f.fileno(), fcntl.LOCK_UN); self.f.close()

# sync 退非 0 时认输出：说“没初始化”的才算半截空壳 .codegraph/（init 中途被杀留下的），可以补一次 init 自愈；
# “库被锁”是别的进程正在用索引，属正常并发，绝不当损坏、不重建。两类都在才算锁（拿不准不动索引）。
_UNINIT_RE = re.compile(r"\b(?:not\s+(?:been\s+)?initiali[sz]ed|uninitiali[sz]ed|no\s+index|(?:index|no\s+index)\s+not\s+found|missing\s+index)\b", re.I)
_LOCK_RE = re.compile(r"database\s+(?:is\s+)?locked|SQLITE_BUSY|could\s+not\s+acquire\s+(?:the\s+)?[\w\s]{0,20}?lock", re.I)
def _sync_failure_kind(rc, out, err):
    text = " ".join(x.decode("utf-8", "replace") for x in (out, err))
    if _LOCK_RE.search(text): return "lock"
    return "uninit" if _UNINIT_RE.search(text) else ""
def _lock_busy_envelope(provider, start, tier):
    return _envelope(provider, start, ok=True, fresh=False, complete=False, degraded_reason="主仓索引锁正被别的进程占用，本拍跳过",
                     synced=False, skipped=True, lock_busy=True, tier=tier)
def ensure_worktree_index(root, wt, *, timeout_s=5.0, init_timeout_s=None, auto_init=False, force_init=False, self_heal=False, nonblocking=False, env=None):
    """主仓与 worktree 的 codegraph 索引就绪（锁内 init/copy/sync）。self_heal=True 时主仓路径多一步：.codegraph/ 在、sync 却报没初始化
    （半截空壳）且本机允许自动建库，就补跑一次 init -y --local-only . 再 sync 一次；database is locked 不触发 init，照常降级。
    nonblocking=True 时拿不到 root 锁（别的进程正在长 init/sync）立刻返回 skipped=True、lock_busy=True 的跳过信封（ok=True、synced=False），
    不等着卡住调用方；缺省仍阻塞等锁。"""
    start, root, wt = time.monotonic(), os.path.abspath(root), os.path.abspath(wt or root)
    prof, provider, exe, _name = _backend(root, env)
    if prof["mode"] == "off": return _degraded(start, "FAC_CODEGRAPH=off")
    target = _head(wt, timeout_s, env)
    if provider != "codegraph": return _degraded(start, "本地 worktree 索引只由 codegraph 提供；当前推荐 {}".format(provider), target)
    if not exe: return _degraded(start, "找不到 codegraph CLI", target)
    same, root_idx = os.path.realpath(root) == os.path.realpath(wt), os.path.join(root, ".codegraph")
    root_missing = not os.path.isdir(root_idx)
    auto_ok = auto_init and _setting(root, "FAC_CODEGRAPH_AUTO_INIT", env).lower() not in OFFS
    can_init = provider == "codegraph" and prof["tier"] in (1, 2) and (force_init or (auto_init and auto_ok))
    first_build = root_missing and can_init
    if not same and root_missing:
        if not can_init: return _degraded(start, "root/.codegraph 不存在，且未允许自动初始化", target)
        first = ensure_worktree_index(root, root, timeout_s=timeout_s, init_timeout_s=init_timeout_s, auto_init=auto_init, force_init=force_init, nonblocking=nonblocking, env=env)
        if not first.get("ok"): return first
    if same and root_missing and not can_init: return _degraded(start, ".codegraph 不存在，且未允许自动初始化", target)
    # 自愈要能建库才做：调用方明说可以（force_init / auto_init），或 self_heal 且本机该不该自动建库问 should_auto_init；查不出按拦，不自愈
    can_heal = can_init or (self_heal and prof["tier"] in (1, 2) and should_auto_init(root, env))
    copied, init_why, healed, ran_init, init_ok, tail = False, "", False, False, False, ""
    eff_init_tmo = _positive_float(init_timeout_s) if init_timeout_s is not None else _positive_float(_machine_cfg("FAC_CODEGRAPH_INIT_TIMEOUT_S", env))
    if eff_init_tmo is None:
        eff_init_tmo = max(300.0, float(timeout_s or 0))
    lk = _lock(root, nonblocking=nonblocking)
    try:
        lk.__enter__()
    except OSError as e:
        if nonblocking and (isinstance(e, BlockingIOError) or e.errno in _LOCK_BUSY_ERRNOS):
            return _lock_busy_envelope(provider, start, prof["tier"])
        return _degraded(start, "准备 worktree 索引失败：{}".format(e), target)
    try:
        err = _write_exclude(root if same else wt, timeout_s, env)
        if err: return _degraded(start, err, target)
        if same and root_missing and can_init:
            irc, _iout, ierr = _run([exe, "init", "-y", "--local-only", "."], root, eff_init_tmo, env)
            ran_init, init_ok = True, irc == 0
            if irc != 0: init_why = "codegraph init 失败/超时：" + placing.safe_text(ierr.decode("utf-8", "replace"), keep_newlines=False)[:240]
        if not same:
            shutil.copytree(root_idx, os.path.join(wt, ".codegraph"), symlinks=True, dirs_exist_ok=True)
            copied = True
        rc, _out, errb = _run([exe, "sync"], root if same else wt, eff_init_tmo if first_build else timeout_s, env)
        kind = _sync_failure_kind(rc, _out, errb) if (same and rc != 0) else ""
        if kind == "lock":
            tail = "；索引正被别的进程占用（database is locked 属正常并发，不算损坏、不重建）"
        elif kind == "uninit":
            if can_heal and not ran_init:   # 刚才首次建库没成才不再补：同一次里不跑两遍 init
                hirc, _hout, herr = _run([exe, "init", "-y", "--local-only", "."], root, eff_init_tmo, env)
                if hirc != 0:
                    tail = "；.codegraph/ 是半截空壳（索引未初始化），补跑 init 自愈失败：" + placing.safe_text(herr.decode("utf-8", "replace"), keep_newlines=False)[:160]
                else:
                    rc, _out, errb = _run([exe, "sync"], root, timeout_s, env)
                    healed = rc == 0
                    if not healed: tail = "；.codegraph/ 是半截空壳（索引未初始化），补跑 init 后重试 sync 仍失败"
            else:
                tail = (("；.codegraph/ 仍报索引未初始化（刚才 init 已退 0，没再补跑）" if init_ok else
                         "；.codegraph/ 是半截空壳（索引未初始化），刚才的 init 没成，没再补跑") if ran_init else
                        "；.codegraph/ 是半截空壳（索引未初始化），未允许自动建库，没自愈")
    except (OSError, shutil.Error) as e: return _degraded(start, "准备 worktree 索引失败：{}".format(e), target)
    finally:
        lk.__exit__(None, None, None)
    if rc != 0: return _degraded(start, "codegraph sync 失败/超时：{}{}".format(placing.safe_text(errb.decode("utf-8", "replace"), keep_newlines=False)[:240], tail), target)
    r = status(root, wt, timeout_s=timeout_s, env=env)
    r["synced"], r["copied_snapshot"], r["auto_initialized"] = True, copied, bool(can_init)
    if healed: r["self_healed"] = True   # 这次 sync 是补 init 才过的：结果照常 ok，多带一个键给调用方记一笔
    if init_why: r["init_error"] = init_why   # init 没成、后面 sync 却过了：成败口径不变（老调用方照旧），原因带回去给调用方自己定
    r["elapsed_ms"] = int((time.monotonic() - start) * 1000)
    return r
def sync_root_index(root, *, timeout_s=15.0, init_timeout_s=None, allow_global_auto_init=True, nonblocking=False, env=None):
    """主仓非阻断增量同步（fac land / fac patrol 用）：已有 .codegraph/ 就在锁内 codegraph sync 并补 info/exclude；没有时只在本机全局授权
    （或项目明写开）且画像 Tier 1/2 才 init + sync，其余跳过。已有的 .codegraph/ 是半截空壳（init 中途被杀，sync 报没初始化）时同样只在
    该不该自动建库成立才补一次 init 再 sync 自愈；database is locked 不重跑 init、直接降级。
    不成就回降级信封，不抛异常；跳过一律 ok=True、synced=False、skipped=True。
    查不出该不该建库（allow_global_auto_init=False、没授权）按拦：不建、也不自愈。"""
    start, root = time.monotonic(), os.path.abspath(root)
    prof = profile_project(root, env)
    def skip(reason):
        return _envelope(prof["provider"], start, ok=True, fresh=False, complete=False, degraded_reason=reason, synced=False, skipped=True, tier=prof["tier"])
    if prof["provider"] != "codegraph":
        why = prof["degraded_reason"] or prof["hint"] or "主仓索引只由 codegraph 提供；当前推荐 {}".format(prof["provider"])
        return skip(why + "；主仓索引未同步")
    if os.path.isdir(os.path.join(root, ".codegraph")):
        r = ensure_worktree_index(root, root, timeout_s=timeout_s, init_timeout_s=init_timeout_s, auto_init=False, self_heal=bool(allow_global_auto_init), nonblocking=nonblocking, env=env)
    elif allow_global_auto_init and prof["tier"] in (1, 2) and should_auto_init(root, env):
        r = ensure_worktree_index(root, root, timeout_s=timeout_s, init_timeout_s=init_timeout_s, auto_init=True, self_heal=True, nonblocking=nonblocking, env=env)
    else:
        return skip("root/.codegraph 不存在，且未允许自动初始化；主仓索引未同步")
    out = dict(r)
    if r.get("skipped") is True:   # 锁被别人占着跳过：不许被下面覆盖成 skipped=False / synced=True 的假成功
        out["skipped"], out["synced"] = True, False
    else:
        out["synced"], out["skipped"] = r.get("synced") is True, False
    if r.get("init_error"):
        out.update({"ok": False, "provider": "none", "fresh": False, "complete": False, "synced": False, "degraded_reason": r["init_error"]})
    return out
def _cache_file(root, op, key): return os.path.join(root, CACHE_DIR, "{}-{}.json".format(op, key))
def _cache_key(*parts): return hashlib.sha256(json.dumps(list(parts), ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")).hexdigest()
def _write_cache(root, op, key, obj):
    try: d = dict(obj); d["cached"] = False; _atomic_write(_cache_file(root, op, key), json.dumps(d, ensure_ascii=False, sort_keys=True).encode("utf-8"))
    except OSError: pass
def _read_cache(root, op, key, start):
    try:
        with open(_cache_file(root, op, key), encoding="utf-8") as f: d = json.load(f)
    except (OSError, UnicodeDecodeError, ValueError): return None
    if not isinstance(d, dict) or d.get("schema") != 1 or d.get("fresh") is not True: return None
    d["cached"], d["elapsed_ms"] = True, int((time.monotonic() - start) * 1000)
    if d.get("uncovered_files"): d["complete"] = False
    return d

def affected(root, wt, base_ref=None, *, timeout_s=5.0, env=None):
    start, root, wt = time.monotonic(), os.path.abspath(root), os.path.abspath(wt or root)
    prof, provider, exe, name = _backend(root, env)
    if prof["mode"] == "off": return _degraded(start, "FAC_CODEGRAPH=off")
    base = base_ref or ("origin/" + (_setting(root, "FAC_BASE", env) or "main"))
    rc, out, err = _git(wt, ["diff", "--name-only", "-z", base + "...HEAD"], timeout_s, env)
    if rc != 0: return _degraded(start, "git diff 失败/超时：" + placing.safe_text(err.decode("utf-8", "replace"), keep_newlines=False)[:240])
    files = [x for x in out.decode("utf-8", "replace").split("\0") if x]
    covered, uncovered = partition_files(wt, files)
    target = _head(wt, timeout_s, env)
    brc, bout, _be = _git(wt, ["rev-parse", base], timeout_s, env)
    base_sha = bout.decode("utf-8", "replace").strip() if brc == 0 else base
    if provider == "none": return _degraded(start, prof["degraded_reason"] or prof["hint"] or "无可用代码图谱后端", target, covered, uncovered)
    key = _cache_key(provider, base_sha, target, covered)
    hit = _read_cache(root, "affected", key, start)
    if hit is not None: return hit
    if not covered:
        return _envelope(provider, start, ok=True, fresh=True, complete=not uncovered, target_head=target, covered_files=covered,
                         uncovered_files=uncovered, tests=[], cross_tier_files=[], callers=[], symbols=[], cached=False)
    if not exe: return _degraded(start, "找不到 {} CLI".format(name), target, covered, uncovered)
    if provider == "spannercg":
        cmd, data_in = [exe, "impact", "--depth", "2", "--json"] + covered, None
    else:
        cmd, data_in = [exe, "affected", "--stdin", "--cross-tier", "--json"], ("\n".join(covered) + "\n").encode("utf-8")
    rc, out, err = _run(cmd, wt, timeout_s, env, data=data_in)
    if rc != 0: return _degraded(start, provider + " affected/impact 失败/超时：" + placing.safe_text(err.decode("utf-8", "replace"), keep_newlines=False)[:240], target, covered, uncovered)
    data = _json_obj(out)
    if data is None or data.get("ok") is False: return _degraded(start, provider + " affected/impact 输出不是合法 JSON 或报告失败", target, covered, uncovered)
    if provider == "codegraph" and not _has_status_fields(data):
        indexed, fresh, complete, why = _fresh_from_status(root, wt, timeout_s, env, target)
    else:
        indexed, fresh, complete, why = _index_fields(data, target)
    raw_callers, tests = _items(data.get("callers")), _paths(data.get("tests"))
    if provider == "codegraph":
        tests = _dedupe(_paths(data.get("affectedTests")) + tests)
    if provider == "spannercg":
        selfcheck = os.path.isfile(os.path.join(wt, "scripts", "selfcheck.sh"))
        pool = _dedupe(_paths(data.get("files")) + _paths(data.get("nodes")) + _paths(raw_callers))
        tests = _dedupe(tests + [f for f in pool if impact_rules.is_test(f, selfcheck)])
        raw_callers = [x for x in raw_callers if not (isinstance(x, str) and impact_rules.is_test(x, selfcheck))]
    result = _envelope(provider, start, ok=True, fresh=fresh, complete=complete and not uncovered, degraded_reason=why,
                       indexed_head=indexed, target_head=target, covered_files=covered, uncovered_files=uncovered,
                       tests=tests, cross_tier_files=_paths(_pick(data, "cross_tier_files", "crossTierFiles")),
                       callers=raw_callers, symbols=_items(data.get("symbols")), cached=False)
    if result.get("fresh") is True: _write_cache(root, "affected", key, result)
    return result

def impact(root, targets, *, depth=2, repos=(), wt=None, timeout_s=5.0, env=None):
    start, root, wt = time.monotonic(), os.path.abspath(root), os.path.abspath(wt or root)
    prof, provider, exe, name = _backend(root, env)
    if prof["mode"] == "off": return _degraded(start, "FAC_CODEGRAPH=off")
    target_head = _head(wt, timeout_s, env)
    if provider == "none": return _degraded(start, prof["degraded_reason"] or prof["hint"] or "无可用代码图谱后端", target_head)
    ts = [str(x) for x in (targets if isinstance(targets, (list, tuple)) else [targets]) if str(x).strip()]; rs = [str(r) for r in repos or ()]; dep = int(depth or 2)
    if not ts or not exe: return _degraded(start, "targets 不能为空" if not ts else "找不到 {} CLI".format(name), target_head)
    if provider == "codegraph": ts = ts[:20]
    key = _cache_key("impact", provider, target_head, sorted(ts), dep, sorted(rs))
    hit = _read_cache(root, "impact", key, start)
    if hit is not None: return hit
    if provider == "spannercg":
        cmd = [exe, "impact", "--depth", str(dep), "--json"]
        for r in rs: cmd += ["--repo", r]
        rc, out, err = _run(cmd + ts, wt, timeout_s, env)
        if rc != 0: return _degraded(start, name + " impact 失败/超时：" + placing.safe_text(err.decode("utf-8", "replace"), keep_newlines=False)[:240], target_head)
        data = _json_obj(out)
        if data is None or data.get("ok") is False: return _degraded(start, name + " impact 输出不是合法 JSON 或报告失败", target_head)
        indexed, fresh, complete, why = _index_fields(data, target_head)
        result = _envelope(provider, start, ok=True, fresh=fresh, complete=complete, degraded_reason=why, indexed_head=indexed,
                           target_head=target_head, nodes=_items(data.get("nodes")), non_leaf_callers=_items(_pick(data, "non_leaf_callers", "nonLeafCallers")),
                           cross_repo_hits=_items(_pick(data, "cross_repo_hits", "crossRepoHits")), edges=_items(data.get("edges")), cached=False)
        if result.get("fresh") is True: _write_cache(root, "impact", key, result)
        return result
    deadline = start + max(0.05, float(timeout_s or 0))
    all_nodes, all_edges, all_nlc, all_crh = [], [], [], []
    need_status, fresh_all, complete_all, indexed, why = False, True, True, "", ""
    code_exts = SUPPORTED_EXTS | SHELL_EXTS
    for t in ts:
        remain = deadline - time.monotonic()
        if remain <= 0: return _degraded(start, "codegraph impact 超时预算用尽", target_head)
        if "/" in t or os.path.splitext(t)[1].lower() in code_exts:
            cmd = [exe, "impact", "--depth", str(dep), "-f", t, "--json", os.path.basename(t)]
        else:
            cmd = [exe, "impact", "--depth", str(dep), "--json", t]
        rc, out, err = _run(cmd, wt, remain, env)
        if rc != 0: return _degraded(start, "codegraph impact 失败/超时：" + placing.safe_text(err.decode("utf-8", "replace"), keep_newlines=False)[:240], target_head)
        data = _json_obj(out)
        if data is None or data.get("ok") is False: return _degraded(start, "codegraph impact 输出不是合法 JSON 或报告失败", target_head)
        nodes, edges = _impact_parts(data)
        all_nodes += nodes; all_edges += edges
        all_nlc += _items(_pick(data, "non_leaf_callers", "nonLeafCallers"))
        all_crh += _items(_pick(data, "cross_repo_hits", "crossRepoHits"))
        if not _has_status_fields(data):
            need_status = True
        else:
            idx, fr, comp, wy = _index_fields(data, target_head)
            if idx and not indexed: indexed = idx
            if not fr:
                fresh_all = False
                why = why or wy
            complete_all = complete_all and comp
    if need_status:
        remain = deadline - time.monotonic()
        if remain > 0:
            st = status(root, wt, timeout_s=remain, env=env)
            indexed = str(st.get("indexed_head") or "").strip() or indexed
            st_fresh = st.get("fresh") is True
            fresh = st_fresh and fresh_all
            complete = (st.get("complete") is True) and complete_all
            if not st_fresh: why = str(st.get("degraded_reason") or "") or why or "索引不新鲜，新鲜度无法证明"
        else:
            fresh, complete = False, False
            why = why or "codegraph impact 超时预算用尽，无法确认索引新鲜度"
    else:
        fresh, complete = fresh_all, complete_all
    if not fresh: complete = False
    result = _envelope(provider, start, ok=True, fresh=fresh, complete=complete, degraded_reason=why, indexed_head=indexed,
                       target_head=target_head, nodes=_items(all_nodes), non_leaf_callers=_items(all_nlc),
                       cross_repo_hits=_items(all_crh), edges=_items(all_edges), cached=False)
    if result.get("fresh") is True: _write_cache(root, "impact", key, result)
    return result

def cycles(root, *, timeout_s=5.0, env=None):
    start, root = time.monotonic(), os.path.abspath(root)
    prof, provider, exe, _name = _backend(root, env)
    if prof["mode"] == "off": return _degraded(start, "FAC_CODEGRAPH=off")
    target = _head(root, timeout_s, env)
    if provider != "codegraph" or not exe: return _degraded(start, "cycles 只支持 codegraph；当前推荐 {}".format(provider) if provider != "codegraph" else "找不到 codegraph CLI", target)
    key = _cache_key("cycles", provider, target)
    hit = _read_cache(root, "cycles", key, start)
    if hit is not None: return hit
    rc, out, err = _run([exe, "cycles", "--json"], root, timeout_s, env)
    if rc not in (0, 1): return _degraded(start, "codegraph cycles 失败/超时：" + placing.safe_text(err.decode("utf-8", "replace"), keep_newlines=False)[:240], target)
    try: obj = json.loads(out.decode("utf-8", "replace"))
    except (UnicodeDecodeError, ValueError): return _degraded(start, "codegraph cycles 输出不是合法 JSON", target)
    if isinstance(obj, dict) and obj.get("ok") is False: return _degraded(start, "codegraph cycles 报告失败", target)
    if rc == 1 and not (isinstance(obj, dict) and "cycles" in obj):
        return _degraded(start, "codegraph cycles 退出码 1 但输出不是含 cycles 的合法 JSON", target)
    data, raw = (obj, obj.get("cycles", [])) if isinstance(obj, dict) else ({}, obj)
    if not _has_status_fields(data):
        indexed, fresh, complete, why = _fresh_from_status(root, root, timeout_s, env, target)
    else:
        indexed, fresh, complete, why = _index_fields(data, target)
    cyc = []
    for c in _items(raw):
        if isinstance(c, list): cyc.append([str(x) for x in c if str(x)])
        elif isinstance(c, str) and c: cyc.append([c])
        elif isinstance(c, dict): cyc.append([str(x) for x in (lambda v: v if isinstance(v, list) else ([] if v is None else [v]))(_pick(c, "cycle", "paths", "path")) if str(x)])
    result = _envelope("codegraph", start, ok=True, fresh=fresh, complete=complete, degraded_reason=why,
                       indexed_head=indexed, target_head=target, cycles=[x for x in cyc if x], cached=False)
    if result.get("fresh") is True: _write_cache(root, "cycles", key, result)
    return result

def main(argv=None):
    p = argparse.ArgumentParser(prog="codegraph.py")
    sub = p.add_subparsers(dest="cmd", required=True)
    def bp(name):
        q = sub.add_parser(name); q.add_argument("--root", required=True); q.add_argument("--timeout-s", type=float, default=5.0)
        return q
    q = bp("status"); q.add_argument("--wt")
    q = bp("profile")
    q = bp("ensure-worktree-index"); q.add_argument("--wt", required=True); q.add_argument("--auto-init", action="store_true")
    q = bp("affected"); q.add_argument("--wt", required=True); q.add_argument("--base")
    q = bp("impact"); q.add_argument("targets", nargs="+"); q.add_argument("--depth", type=int, default=2); q.add_argument("--repo", action="append", default=[]); q.add_argument("--wt")
    bp("cycles")
    q = bp("remote-plan"); q.add_argument("--project", default="")
    q = bp("sync-root"); q.set_defaults(timeout_s=15.0)
    q = bp("append-exclude"); q.add_argument("--pattern", required=True)   # fac init 用：拒写退 1、原因进 stderr
    a = p.parse_args(argv)
    if not os.path.isdir(a.root):
        sys.stderr.write("codegraph.py：--root 指的目录不存在：{}\n".format(a.root))
        print(json.dumps(_degraded(time.monotonic(), "目标目录不存在：{}".format(a.root)), ensure_ascii=False, sort_keys=True))
        return 2
    if a.cmd == "append-exclude":
        err = append_exclude(a.root, a.pattern, a.timeout_s, None)
        if err:
            sys.stderr.write("codegraph.py：{}\n".format(err)); return 1
        print(json.dumps({"ok": True, "pattern": a.pattern.strip()}, ensure_ascii=False, sort_keys=True)); return 0
    try:
        if a.cmd == "profile": r = profile_project(a.root)
        elif a.cmd == "status": r = status(a.root, a.wt, timeout_s=a.timeout_s)
        elif a.cmd == "sync-root": r = sync_root_index(a.root, timeout_s=a.timeout_s)
        elif a.cmd == "ensure-worktree-index": r = ensure_worktree_index(a.root, a.wt, timeout_s=a.timeout_s, auto_init=a.auto_init)
        elif a.cmd == "affected": r = affected(a.root, a.wt, a.base, timeout_s=a.timeout_s)
        elif a.cmd == "impact": r = impact(a.root, a.targets, depth=a.depth, repos=a.repo, wt=a.wt, timeout_s=a.timeout_s)
        elif a.cmd == "remote-plan": r = remote_plan(a.root, a.project)
        else: r = cycles(a.root, timeout_s=a.timeout_s)
    except Exception as e:
        r = _degraded(time.monotonic(), "codegraph.py 内部异常：{}".format(e))
    print(json.dumps(r, ensure_ascii=False, sort_keys=True))
    return 0

if __name__ == "__main__":
    sys.exit(main())
