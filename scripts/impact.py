#!/usr/bin/env python3
"""影响面引擎：这一轮的改动最少必测哪些节，能不能只跑增量（受影响的节），还是必须全量；增量漏检的账和自动熔断。
Input:  改动文件（作者工作树里 git diff --name-only <基线>...HEAD，按分叉点算；基线是 origin/FAC_BASE，缺省 origin/main）；
        项目映射 .factory/impact.json（可选：core_full_paths、cross_platform_paths、max_incremental_files、rules、incremental_cmd）；
        作者交活时顺手写的 _tmp/evidence/impact.json（在工作树里，可选，不超过 20 行；没写、写坏了都当没有）
Output: compute_plan → {"mode": "incremental"|"full", "reason", "changed_files", "cross_platform", "tests", "features", "most_likely_to_break", "graph", "graph_tests"}，
        泵的 CI 那道读它（scripts/pump.py 的 ci_main）；指标账 _tmp/factory/metrics-incremental.jsonl（一行一条）；
        熔断器 .factory/pump/incr-breaker.json
Pos:    规则只有一条：最终必测集 = 确定性底线 ∪ 作者加的 ∪ 图谱扩面。底线由项目映射的规则和静态推导得出，作者和图谱都只能往里加、减不掉
        （.factory/plan/efficiency-0.12.md 第 4 节）。下列任一条成立一律全量：要求全量、FAC_INCR_CI=off、熔断器跳着、
        改动文件数超过 max_incremental_files、碰到核心公共文件、碰到跨平台文件、推不出必测的节、git diff 跑不了、映射文件坏了、图谱报了静态规则和推导都没管到的未覆盖文件。
        合批、发版、主线推送不走这里，永远全量（.github/workflows/check.yml、scripts/ci-ok.py）。
        命令行：plan（打这一轮的清单）、emit-author（给作者写评估的骨架，改动文件由脚本填）、breaker-status（看熔断器，够条件就跳）、
        breaker-reset（人工恢复）、record-full（全量抓到失败时记漏检）；chains/emit-chains 转 scripts/impact_chains.py 的分级链路定档。自检在 scripts/selfcheck/ci.sh。
        图谱这一侧只做扩面：FAC_CODEGRAPH 未关闭时查 scripts/codegraph.py 的 status/ensure_worktree_index/affected，
        只认 affected() 真信封的键（没有 affected_files）：covered_files、cross_tier_files、callers（取路径）经既有规则与 derive 推导，
        tests() 里映射得到自检节名/测试名的直接并进 tests（严格并集，绝不缩减）；uncovered_files 里有静态规则和推导都没管到的文件就回退全量；
        图谱异常/超时吞掉并记 degraded_reason，绝不崩 compute_plan。auto_init 问 codegraph.should_auto_init：项目明写 on/1/true/yes 才开、明写 off 关，
        没写或 auto 时本机全局授权过（<FAC_HOME>/codegraph-configured）才开，没授权的机器缺省关。
        关闭（FAC_CODEGRAPH=off/0/false/no）时零子进程短路。
"""
import argparse
import fnmatch
import json
import os
import re
import shlex
import subprocess
import sys
import time

DEFAULT_MAX_FILES = 12      # 一次改的文件超过这么多，全量
WINDOW = 20                 # 熔断看最近这么多件增量
RATIO = 0.05                # 其中漏检的比例超过它就熔断。5% 就是 20 件里 2 件：不足 20 件时比例按实际件数算，也要漏满 2 件才跳
STREAK = 2                  # 连着这么多件漏检也熔断
CONFIG_NAME = os.path.join(".factory", "impact.json")
AUTHOR_NAME = os.path.join("_tmp", "evidence", "impact.json")
METRICS_NAME = os.path.join("_tmp", "factory", "metrics-incremental.jsonl")
BREAKER_NAME = os.path.join(".factory", "pump", "incr-breaker.json")
SECTION_RE = re.compile(r"[A-Za-z0-9_-]+")
SKIP_DIRS = {".git", "_tmp", "node_modules", "vendor", "dist", "build", "__pycache__", ".venv", "venv", ".tox", ".mypy_cache"}
CODE_EXT = (".py", ".sh", ".bash", ".zsh", ".js", ".jsx", ".ts", ".tsx", ".mjs", ".cjs", ".rb", ".php", ".go", ".rs", ".java", ".kt",
            ".swift", ".m", ".mm", ".cs", ".scala", ".lua")
TEST_DIR_RE = re.compile(r"(^|/)(tests?|specs?|__tests__)/")
TEST_NAME_RE = re.compile(r"^(test_[^.]+|[^.]+_test)\.[A-Za-z0-9]+$|\.(spec|test)\.[A-Za-z0-9]+$")
SELFCHECK_RE = re.compile(r"scripts/selfcheck/([^/]+)\.sh$")
IMPORT_LINE_RE = re.compile(r"(?m)^[ \t]*(?:from[ \t]+[\w.]*[ \t]+import[ \t]+[^\n]*|import[ \t]+[^\n]*)")


def setting(root, key, default=""):
    """项目设置：命令行带来的环境变量优先，其次项目 .factory/config（每行 KEY=VALUE，# 开头不算）。"""
    v = (os.environ.get(key) or "").strip()
    if v:
        return v
    try:
        with open(os.path.join(root, ".factory", "config"), encoding="utf-8") as f:
            lines = f.read().splitlines()
    except (OSError, UnicodeDecodeError):
        return default
    for line in lines:
        s = line.strip()
        if s.startswith("#") or "=" not in s:
            continue
        k, _, val = s.partition("=")
        if k.strip() == key:
            return val.strip()
    return default


def off_like(v):
    return (v or "").strip().lower() in ("off", "0", "no", "false")


def default_base(root):
    return "origin/" + (setting(root, "FAC_BASE") or "main")


def git_changed(wt, base):
    """这件活改了哪些文件：git diff --name-only <基线>...HEAD（按分叉点算，和泵取“改了哪些文件”同一写法：主线在这件开工以后往前走的不算这件的；
    三点写法不认再退两点）。返回 (文件列表, 错误)；git 跑不了、基线不存在，错误里写原因、列表为空。"""
    try:
        p = subprocess.run(["git", "-C", wt, "diff", "--name-only", "-z", base + "...HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        if p.returncode != 0:
            p = subprocess.run(["git", "-C", wt, "diff", "--name-only", "-z", base + "..HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as e:
        return [], "git diff 没跑完：{}".format(e)
    if p.returncode != 0:
        return [], "git diff 退出 {}：{}".format(p.returncode, p.stderr.decode("utf-8", "replace").strip()[:200])
    return [x for x in p.stdout.decode("utf-8", "replace").split("\0") if x], ""


def _strlist(v):
    return isinstance(v, list) and all(isinstance(x, str) and x.strip() for x in v)


def load_config(root):
    """项目映射 .factory/impact.json：没配返回空（只按推导）；读不了、不是 JSON 对象、字段形状不对，错误里写明。
    映射坏了不能当没配：核心文件名单一丢，改了调度入口也会去走增量。调用方见到错误一律全量。"""
    p = os.path.join(root, CONFIG_NAME)
    try:
        with open(p, encoding="utf-8") as f:
            raw = f.read()
    except FileNotFoundError:
        return {}, ""
    except (OSError, UnicodeDecodeError) as e:
        return {}, "读不了 {}：{}".format(CONFIG_NAME, e)
    try:
        cfg = json.loads(raw)
    except ValueError as e:
        return {}, "{} 不是合法 JSON：{}".format(CONFIG_NAME, e)
    if not isinstance(cfg, dict):
        return {}, "{} 要是一个 JSON 对象".format(CONFIG_NAME)
    for k in ("core_full_paths", "cross_platform_paths"):
        if k in cfg and not _strlist(cfg[k]):
            return {}, "{} 的 {} 要是非空的字符串列表".format(CONFIG_NAME, k)
    m = cfg.get("max_incremental_files", DEFAULT_MAX_FILES)
    if isinstance(m, bool) or not isinstance(m, int) or m < 1:
        return {}, "{} 的 max_incremental_files 要是不小于 1 的整数".format(CONFIG_NAME)
    rules = cfg.get("rules", [])
    if not isinstance(rules, list):
        return {}, "{} 的 rules 要是列表".format(CONFIG_NAME)
    for r in rules:
        if not isinstance(r, dict) or not _strlist(r.get("paths")) or not (_strlist(r.get("tests", [])) and _strlist(r.get("features", []))):
            return {}, "{} 的 rules 每项要是 {{\"paths\": [...], \"tests\": [...], \"features\": [...]}}，都是字符串列表".format(CONFIG_NAME)
    cmd = cfg.get("incremental_cmd", "")
    if not isinstance(cmd, str) or (cmd and "{tests}" not in cmd):
        return {}, "{} 的 incremental_cmd 要是带 {{tests}} 占位符的命令".format(CONFIG_NAME)
    return cfg, ""


def load_author(wt):
    """作者交活时写的评估（工作树里 _tmp/evidence/impact.json）。没写、不是 JSON、形状不对，都当没有，不报错。
    changed_files 不看：改动文件只认 git diff。"""
    try:
        with open(os.path.join(wt, AUTHOR_NAME), encoding="utf-8") as f:
            a = json.load(f)
    except (OSError, UnicodeDecodeError, ValueError):
        return {}
    if not isinstance(a, dict):
        return {}
    out = {}
    for k in ("most_likely_to_break", "extra_tests", "extra_features"):
        v = a.get(k)
        out[k] = [x.strip() for x in v if isinstance(x, str) and x.strip()] if isinstance(v, list) else []
    return out


def match(path, pat):
    """改动路径配不配映射里的一条：不带通配符的是这一个文件、或者这个目录下的；带 * ? [ 的按 glob 配（** 也当 *，跨目录）。"""
    pat = (pat or "").strip().rstrip("/")
    if not pat:
        return False
    if pat == path or path.startswith(pat + "/"):
        return True
    if any(c in pat for c in "*?["):
        return fnmatch.fnmatchcase(path, pat)
    return False


def _hit(files, pats):
    return next((f for f in files for p in pats if match(f, p)), "")


def _union(*lists):
    out = []
    for xs in lists:
        for x in xs or []:
            if x and x not in out:
                out.append(x)
    return out


def _tracked(wt):
    try:
        p = subprocess.run(["git", "-C", wt, "ls-files", "-z"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return []
    return [x for x in p.stdout.decode("utf-8", "replace").split("\0") if x] if p.returncode == 0 else []


def _key(name):
    """测试文件名归一：tests/test_board.py、board_test.py、board.spec.ts、selfcheck/board.sh 都是 board。"""
    b = re.sub(r"\.(spec|test)\.[A-Za-z0-9]+$", "", name)
    b = os.path.splitext(b)[0]
    return re.sub(r"_test$", "", re.sub(r"^test_", "", b)).lower()


def is_test(rel, selfcheck):
    b = rel.rsplit("/", 1)[-1]
    if b in ("__init__.py", "conftest.py") or not b.endswith(CODE_EXT):
        return False
    if TEST_DIR_RE.search(rel) or TEST_NAME_RE.search(b):
        return True
    return bool(selfcheck) and SELFCHECK_RE.match(rel) is not None


def _text(path):
    try:
        if os.path.getsize(path) > 2_000_000:
            return ""
        with open(path, "rb") as f:
            b = f.read()
    except OSError:
        return ""
    return "" if b"\0" in b else b.decode("utf-8", "replace")


def derive(wt, files):
    """确定性底线里不看映射也能推出来的那部分：改的本身就是测试文件；同名测试（tests/test_<名>*、scripts/selfcheck/<名>.sh）；
    静态引用它的测试（python 的 import / from … import 写了这个模块名，shell、js 里写了这个文件的路径）。
    返回 (测试清单, 每个测试是因为哪个改动文件加的)。只往里加，不会把映射规则给的减掉。
    scripts/selfcheck/*.sh 里只有 common.sh 分片表里列出的节名才算测试；common、run、partition 这类辅助脚本不算。"""
    selfcheck = os.path.isfile(os.path.join(wt, "scripts", "selfcheck.sh"))
    secs = sections(wt) if selfcheck else set()
    stems = {}
    for f in files:
        k = os.path.splitext(f.rsplit("/", 1)[-1])[0].lower()
        if k and k != "__init__":
            stems.setdefault(k, f)
    py = sorted((k for k in stems if stems[k].endswith(".py") and re.match(r"^\w+$", k) and len(k) >= 3), key=len, reverse=True)
    names = sorted({f.rsplit("/", 1)[-1] for f in files if f.rsplit("/", 1)[-1]}, key=len, reverse=True)
    edge = lambda w: r"(?<![\w.-])" + re.escape(w) + r"(?![\w-]|\.\w)"   # 写了它的路径（scripts/orphans.py 认引用的同款边界）
    name_re = re.compile("(?:" + "|".join(edge(n) for n in names) + ")") if names else None
    py_re = re.compile(r"(?<!\w)(?:" + "|".join(re.escape(k) for k in py) + r")(?!\w)") if py else None
    tests, why = [], {}
    for rel in _tracked(wt):
        if set(rel.split("/")) & SKIP_DIRS or not is_test(rel, selfcheck):
            continue
        hit = rel if rel in files else ""
        if not hit:
            hit = stems.get(_key(rel.rsplit("/", 1)[-1]), "")
        if not hit and (name_re or py_re):
            text = _text(os.path.join(wt, rel))
            if text:
                m = name_re.search(text) if name_re else None
                if m:
                    hit = m.group(0)
                elif py_re:
                    for line in IMPORT_LINE_RE.findall(text):
                        m = py_re.search(line)
                        if m:
                            hit = stems[m.group(0)]
                            break
        if not hit:
            continue
        sm = SELFCHECK_RE.match(rel)
        t = sm.group(1) if sm and selfcheck else rel
        if sm and selfcheck and secs and t not in secs:
            continue   # 辅助脚本名（common/run/partition 等）不是 --only 能跑的节
        if t not in tests:
            tests.append(t)
            why[t] = hit
    return tests, why


def sections(wt):
    """这个仓库自检的节名（scripts/selfcheck/common.sh 的分片表里不带 + 的那一节）。读不出来给出空集。"""
    try:
        with open(os.path.join(wt, "scripts", "selfcheck", "common.sh"), encoding="utf-8") as f:
            src = f.read()
    except (OSError, UnicodeDecodeError):
        return set()
    m = re.search(r"sc_shards\(\)\s*\{(.*?)\n\}", src, re.S)
    out = set()
    for row in re.findall(r'"(\d+)\t([^\t"]+)\t\d+"', m.group(1) if m else ""):
        own = [s for s in row[1].split() if not s.startswith("+")]
        if own:
            out.add(own[-1][:-3] if own[-1].endswith(".sh") else own[-1])
    return out


def _selfcheck_files(wt):
    try:
        return {n[:-3] for n in os.listdir(os.path.join(wt, "scripts", "selfcheck")) if n.endswith(".sh")}
    except OSError:
        return set()


def _bad_sections(wt, tests, cmd):
    """工作树有 scripts/selfcheck/common.sh 时，按分片表校验测试名：
    模板含 --only（如 bash scripts/selfcheck.sh --only {tests}）时，任何不在 sections(wt) 里的名字
    （common/run/partition 这类辅助脚本，以及 scripts/ci_kit_test.py、tests/test_a.py 这类 .py 单测路径）
    都算非法，调用方要立刻回退全量；不含 --only 的自定义测试命令（如 pytest {tests}）照旧保留文件路径。
    没写命令、或命令里没有 --only 时，只拦明显是自检节名/辅助脚本、却不是真节的名字。"""
    secs = sections(wt)
    if not secs:
        return []
    cmd = cmd or ""
    files = _selfcheck_files(wt)
    if not cmd:
        return [t for t in tests if not SECTION_RE.fullmatch(t) or t not in secs]
    only_mode = bool(re.search(r"(?:^|\s)--only(?:\s|=|$)", cmd))
    bad = []
    for t in tests:
        if t in secs:
            continue
        if not isinstance(t, str) or not t:
            bad.append(str(t)); continue
        if only_mode:
            bad.append(t); continue
        if t.startswith("scripts/selfcheck/"):
            bad.append(t); continue
        # 只有“看起来就是自检节名”的简单词（common/run/partition/nope…，或工作树里 scripts/selfcheck/<名>.sh
        # 对应的名字）才按节名校验；tests/test_a.py 这类别的测试路径照旧保留（映射/推导会给）
        if SECTION_RE.fullmatch(t) and "/" not in t and "." not in t:
            bad.append(t)
    return bad


def runner_for(root, wt, plan):
    """增量怎么跑：返回 (命令模板, 测试清单)。模板里的 {tests} 逐个换成一项测试，一项跑一次。跑不了返回空串：
    项目没配 incremental_cmd，节名也不都是 scripts/selfcheck/ 里真有的节；配了 incremental_cmd 但模板含 --only
    或测试名来自 scripts/selfcheck/*.sh 时，照样用 sections(wt) 校验，遇到辅助脚本名回退全量。"""
    if not isinstance(plan, dict) or plan.get("mode") != "incremental":
        return "", []
    tests = [str(t) for t in plan.get("tests") or [] if t]
    if not tests:
        return "", []
    cmd = load_config(root)[0].get("incremental_cmd") or ""
    if not cmd:
        ok = sections(wt)
        if not ok or any(not SECTION_RE.fullmatch(t) or t not in ok for t in tests):
            return "", []
        return "bash scripts/selfcheck.sh --only {tests}", tests
    if _bad_sections(wt, tests, cmd):
        return "", []
    return cmd, tests


def render(cmd, test):
    """命令模板里的 {tests}、{test} 换成这一项测试（过 shell 引用，节名、路径里有空格也只算一个词）。"""
    q = shlex.quote(str(test))
    return cmd.replace("{tests}", q).replace("{test}", q)


ON_LIKE = ("on", "1", "true", "yes")


def graph_auto_init(root):
    """要不要自动建索引，统一问 codegraph.should_auto_init：项目明写 on/1/true/yes 才开，明写 off/0/false/no 关；没写、空串或 auto 跟本机全局授权走
    （<FAC_HOME>/codegraph-configured 有效才开，没授权的隔离机器仍是关）。图谱模块加载不了、或还没有这个函数时退回只认项目明写 on/1/true/yes。"""
    def explicit():
        return setting(root, "FAC_CODEGRAPH_AUTO_INIT", "").strip().lower() in ON_LIKE
    try:
        import codegraph
        if hasattr(codegraph, "should_auto_init"):
            return codegraph.should_auto_init(root) is True
    except Exception:
        pass
    return explicit()


def graph_config(root):
    """图谱配置：环境变量优先，其次 .factory/config。off 时调用方必须零子进程短路。
    auto_init 问 graph_auto_init：建索引要拷快照、写 info/exclude，项目明写开或本机全局授权过才开；已有索引照用。"""
    auto_init = graph_auto_init(root)
    raw = setting(root, "FAC_CODEGRAPH_TIMEOUT_S", "")
    try:
        timeout_s = float(raw) if raw.strip() else 5.0
    except (TypeError, ValueError):
        timeout_s = 5.0
    if not (timeout_s > 0):
        timeout_s = 5.0
    raw = setting(root, "FAC_CODEGRAPH_DEPTH", "")
    try:
        depth = int(raw) if raw.strip() else 2
    except (TypeError, ValueError):
        depth = 2
    return {"off": off_like(setting(root, "FAC_CODEGRAPH", "")), "auto_init": auto_init,
            "timeout_s": timeout_s, "depth": max(1, min(5, depth))}


def _graph_path(x, root=""):
    """图谱信封里的一项取成项目内的相对路径，取不出给空串。字符串认：路径、路径::符号、路径:行、路径:行 符号名、路径:行:符号、
    调用方 -> 被调方（取调用方）、仓名:路径；字典认 path/file/filename。不带斜杠的单个名字是符号名，原样交回，调用方自己判它是不是路径。"""
    if isinstance(x, dict):
        x = next((x[k] for k in ("path", "file", "filename") if isinstance(x.get(k), str)), "")
    s = str(x or "").strip().replace("\\", "/")
    if "->" in s:
        s = s.split("->", 1)[0].strip()
    tok = s.split()[0] if s.split() else s   # 路径:行 符号名 → 路径:行
    parts = tok.split(":")
    if len(parts) >= 2 and (not parts[1] or parts[1].isdigit()):
        tok = parts[0]          # 路径::符号、路径:行、路径:行:符号
    elif len(parts) >= 2 and "/" not in parts[0] and "/" in parts[1]:
        tok = parts[1]          # 仓名:路径
    if root and tok.startswith(root.rstrip("/\\") + "/"):
        tok = tok[len(root.rstrip("/\\")) + 1:]
    tok = os.path.normpath(tok).replace(os.sep, "/") if tok else ""
    return "" if tok in (".", "..") or tok.startswith(("../", "/")) else tok


def _graph_paths(*groups, root=""):
    """几组图谱条目（字符串或字典的列表）各取路径，去重保序；空项不要。"""
    out = []
    for v in groups:
        for x in (v if isinstance(v, list) else [v] if isinstance(v, str) else []):
            p = _graph_path(x, root)
            if p:
                out.append(p)
    return _union(out)


def _is_path(p):
    """像文件路径才算路径：不带斜杠也不带后缀的单个名字是符号名。"""
    return bool(p) and ("/" in p or "." in p)


def _graph_test_names(wt, tests):
    """affected() 的 tests() 里直接能当测试用的：裸自检节名（得是分片表里真有的节）和测试文件路径（交 derive 认）。"""
    secs = sections(wt)
    names = [t.strip() for t in tests if isinstance(t, str) and "/" not in t and SECTION_RE.fullmatch(t.strip()) and t.strip() in secs]
    try:
        got, _why = derive(wt, [t.strip() for t in tests if isinstance(t, str) and "/" in t])
    except Exception:
        got = []
    return _union(names, got)


def _graph_exc(where, exc):
    msg = str(exc).strip().replace("\n", " ")[:160]
    return "{}：{}{}".format(where, type(exc).__name__, ("：" + msg) if msg else "")


def _graph_plan_tests(root, wt, base, cfg, auto_init, timeout_s):
    """按需查图谱并推导 graph_tests，返回 (测试, 元数据, 图谱未覆盖的文件)；异常、超时、非 dict、provider=none 都回退空表并记 degraded_reason。
    只认 codegraph.affected() 的真键：受影响文件 = covered_files + cross_tier_files + callers（取路径），交既有 rules 和 derive 推导；
    tests() 里映射得到自检节名/测试名的直接并入。"""
    try:
        import codegraph
        import codegraph_brief
    except Exception as e:
        return [], {"provider": "none", "fresh": False, "degraded_reason": _graph_exc("加载图谱模块", e)}, []
    try:
        st = codegraph.status(root=root, wt=wt, timeout_s=timeout_s, env=None)
    except Exception as e:
        return [], {"provider": "none", "fresh": False, "degraded_reason": _graph_exc("codegraph.status", e)}, []
    if not isinstance(st, dict):
        return [], {"provider": "none", "fresh": False, "degraded_reason": "codegraph.status 返回不是对象"}, []
    try:
        meta = codegraph_brief.graph_meta(status_or_affected=st)
    except Exception as e:
        return [], {"provider": "none", "fresh": False, "degraded_reason": _graph_exc("codegraph_brief.graph_meta", e)}, []
    if meta.get("provider") == "none":
        return [], {"provider": "none", "fresh": False}, []
    try:
        codegraph.ensure_worktree_index(root=root, wt=wt, timeout_s=timeout_s, auto_init=auto_init, env=None)
    except Exception as e:
        return [], {"provider": "none", "fresh": False, "degraded_reason": _graph_exc("codegraph.ensure_worktree_index", e)}, []
    try:
        aff = codegraph.affected(root=root, wt=wt, base_ref=base or default_base(root), timeout_s=timeout_s, env=None)
    except Exception as e:
        return [], {"provider": "none", "fresh": False, "degraded_reason": _graph_exc("codegraph.affected", e)}, []
    if not isinstance(aff, dict):
        return [], {"provider": "none", "fresh": False, "degraded_reason": "codegraph.affected 返回不是对象"}, []
    try:
        meta = codegraph_brief.graph_meta(status_or_affected=aff)
    except Exception as e:
        return [], {"provider": "none", "fresh": False, "degraded_reason": _graph_exc("codegraph_brief.graph_meta", e)}, []
    if meta.get("provider") == "none":
        return [], {"provider": "none", "fresh": False}, []
    files = [f for f in _graph_paths(aff.get("covered_files"), aff.get("cross_tier_files"), aff.get("callers"), root=wt) if _is_path(f)]
    rule_tests = []
    for r in cfg.get("rules") or []:
        if _hit(files, r.get("paths") or []):
            rule_tests = _union(rule_tests, r.get("tests"))
    try:
        got, _why = derive(wt, files)
    except Exception:
        got = []
    uncovered = _graph_paths(aff.get("uncovered_files"), root=wt)
    return _union(rule_tests, got, _graph_test_names(wt, aff.get("tests") or [])), meta, uncovered


def _uncovered_unmanaged(wt, cfg, uncovered):
    """图谱看不见的文件里，映射规则没管到、单文件 derive 也推不出测试的第一个；都管到了给空串（这些文件漏了没有别的兜底）。"""
    for uf in uncovered or []:
        if any(match(uf, p) for r in cfg.get("rules") or [] for p in r.get("paths") or []):
            continue
        try:
            got, _why = derive(wt, [uf])
        except Exception:
            got = []
        if not got:
            return uf
    return ""


def compute_plan(root, wt, base=None, force_full=False, switch_key="FAC_INCR_CI"):
    """这一轮的清单。mode 是 incremental 才能只跑 tests；reason 写为什么全量、或者必测的节是哪来的。
    switch_key 是这次用哪个开关（CI 传 FAC_INCR_CI，单件验收传 FAC_INCR_ACCEPT），两个开关互不牵连。"""
    root = os.path.abspath(root)
    wt = os.path.abspath(wt or root)
    plan = {"mode": "full", "reason": "", "changed_files": [], "cross_platform": False, "tests": [], "features": [], "most_likely_to_break": [],
            "graph": {"provider": "none", "fresh": False}, "graph_tests": []}
    gcfg = graph_config(root)
    if gcfg["off"]:
        plan["graph"] = {"provider": "none", "fresh": False, "degraded_reason": "FAC_CODEGRAPH=off"}

    def full(reason, **kw):
        plan["reason"] = reason
        plan.update(kw)
        return plan

    if force_full:
        return full("要求全量（force_full）")
    files, err = git_changed(wt, base or default_base(root))   # 先取改动文件：下面哪一条判了全量，清单里都带着它（全量抓到漏检时要按它给建议）
    plan["changed_files"] = files
    v = setting(root, switch_key)
    if off_like(v):
        return full("{}={}，单件也一律全量".format(switch_key, v.strip()))
    br = breaker_status(root)
    if br.get("tripped"):
        return full("增量熔断开着：{}。补好映射后人工恢复：python3 scripts/impact.py breaker-reset".format(br.get("reason") or "漏检太多"), breaker=br)
    if err:
        return full("取不到改动文件，全量：{}".format(err))
    cfg, err = load_config(root)
    if err:
        return full("项目映射坏了，全量：{}".format(err))
    if len(files) > int(cfg.get("max_incremental_files", DEFAULT_MAX_FILES)):
        return full("改了 {} 个文件，超过 max_incremental_files（{}）".format(len(files), cfg.get("max_incremental_files", DEFAULT_MAX_FILES)))
    core = _hit(files, cfg.get("core_full_paths") or [])
    if core:
        return full("改了核心公共文件 {}，全量".format(core))
    cross = _hit(files, cfg.get("cross_platform_paths") or [])
    if cross:
        return full("改了跨平台文件 {}，全量".format(cross), cross_platform=True)
    rule_tests, rule_features = [], []
    for r in cfg.get("rules") or []:
        if _hit(files, r.get("paths") or []):
            rule_tests = _union(rule_tests, r.get("tests"))
            rule_features = _union(rule_features, r.get("features"))
    try:
        got, why = derive(wt, files)
    except Exception as e:   # 推导崩了不能当成“不用测”：底线只剩映射给的，推不出就全量
        got, why = [], {"（推导出错：{}）".format(e): ""}
    base_tests = _union(rule_tests, got)
    if not base_tests:
        return full("推不出必测的节（映射的规则没管到，也没找到同名或引用它的测试），全量")
    author = load_author(wt)
    tests = _union(base_tests, author.get("extra_tests"))
    incr_cmd = cfg.get("incremental_cmd") or ""
    if incr_cmd and ("--only" in incr_cmd or "selfcheck" in incr_cmd):
        bad = _bad_sections(wt, tests, incr_cmd)
        if bad:
            return full("必测清单里有不是自检节的名字（{}），全量".format("、".join(bad)))
    graph_tests = []
    if not gcfg["off"]:
        graph_tests, gmeta, uncovered = _graph_plan_tests(root, wt, base, cfg, gcfg["auto_init"], gcfg["timeout_s"])
        plan["graph"] = gmeta
        plan["graph_tests"] = [t for t in graph_tests if t not in base_tests]
        tests = _union(tests, graph_tests)
        if graph_tests:
            bad = _bad_sections(wt, graph_tests, incr_cmd)
            if bad:
                return full("图谱新增必测清单里有不是自检节的名字（{}），全量".format("、".join(bad)))
        loose = _uncovered_unmanaged(wt, cfg, uncovered)
        if loose:
            return full("图谱未覆盖文件 {} 且静态规则/推导未覆盖，回退全量".format(loose))
    from_rules = [t for t in base_tests if t in rule_tests and t not in got]
    from_refs = [t for t in base_tests if t not in from_rules]
    author_new = [t for t in (author.get("extra_tests") or []) if t not in base_tests]
    graph_new = [t for t in graph_tests if t not in base_tests]
    plan.update({"mode": "incremental", "tests": tests, "features": _union(rule_features, author.get("extra_features")),
                 "most_likely_to_break": author.get("most_likely_to_break") or [], "baseline_tests": base_tests})
    plan["reason"] = "改了 {} 个文件，没碰核心和跨平台文件；必测：{}{}{}{}".format(
        len(files), "、".join(base_tests), "（映射规则：{}；同名或引用：{}）".format("、".join(from_rules) or "无", "、".join(from_refs) or "无"),
        "；作者加 {}".format("、".join(author_new)) if author_new else "",
        "；图谱新增 {}".format("、".join(graph_new)) if graph_new else "")
    return plan


# ── 指标账和熔断 ──


def metrics_path(root):
    return os.path.join(root, METRICS_NAME)


def breaker_path(root):
    return os.path.join(root, BREAKER_NAME)


def record_metric(root, entry):
    """指标账追加一行（一次 write 写完整行：几个 CI 进程同时写各是各的一行）。ts 没写就补现在的。返回写下的那一条。"""
    row = dict(entry) if isinstance(entry, dict) else {}
    row.setdefault("ts", round(time.time(), 3))
    p = metrics_path(root)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o644)
    try:
        os.write(fd, (json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n").encode("utf-8"))
    finally:
        os.close(fd)
    return row


def read_metrics(root, limit=5000):
    """读指标账：只读最后这么多行；坏行、写到一半的行跳过。"""
    try:
        with open(metrics_path(root), encoding="utf-8", errors="replace") as f:
            lines = f.read().splitlines()[-limit:]
    except OSError:
        return []
    rows = []
    for line in lines:
        try:
            r = json.loads(line)
        except ValueError:
            continue
        if isinstance(r, dict):
            rows.append(r)
    return rows


def _num(v):
    try:
        return float(v)
    except (TypeError, ValueError):
        return 0.0


def incremental_rows(root, reset_at=0.0):
    """指标账里一件一件的增量（同一个提交跑了几次算一件，以最后一次为准、排最后一次的位置），带上后来全量抓到的漏检标记。
    人工恢复（reset_breaker）以前的增量不算：恢复就是从恢复那一刻重新数。"""
    order = {}
    for e in read_metrics(root):
        sha = str(e.get("sha") or "")
        if not sha:
            continue
        if e.get("mode") != "incremental":
            if e.get("escaped_at_full") and sha in order:
                order[sha]["escaped_at_full"] = True
            continue
        if _num(e.get("ts")) < reset_at:
            continue
        row = dict(e)
        row["escaped_at_full"] = bool(e.get("escaped_at_full")) or bool((order.get(sha) or {}).get("escaped_at_full"))
        order[sha] = row
    return list(order.values())


def _write_text(path, text):
    """写文件用临时文件加改名：读的一方要么看到旧的、要么看到新的。"""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "{}.tmp.{}".format(path, os.getpid())
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def _write_json(path, obj):
    _write_text(path, json.dumps(obj, ensure_ascii=False, sort_keys=True) + "\n")


def _read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            r = json.load(f)
    except (OSError, UnicodeDecodeError, ValueError):
        return {}
    return r if isinstance(r, dict) else {}


def breaker_status(root):
    """熔断器。跳着的（文件里 tripped=true）一直跳到人工 reset；没跳的每次按指标账重新数：
    最近 WINDOW 件增量里漏检的比例超过 RATIO（即漏满 2 件），或者连着 STREAK 件漏检，就跳（写 incr-breaker.json）。
    返回 {"tripped", "reason", "at", "reset_at", "window", "escaped", "streak"}。"""
    cur = _read_json(breaker_path(root))
    if cur.get("tripped"):
        return cur
    reset_at = _num(cur.get("reset_at"))
    window = incremental_rows(root, reset_at)[-WINDOW:]
    escaped = [r for r in window if r.get("escaped_at_full")]
    streak = 0
    for r in reversed(window):
        if not r.get("escaped_at_full"):
            break
        streak += 1
    st = {"tripped": False, "reset_at": reset_at, "window": len(window), "escaped": len(escaped), "streak": streak}
    if len(escaped) > RATIO * WINDOW or streak >= STREAK:
        st["tripped"] = True
        st["at"] = round(time.time(), 3)
        st["reason"] = ("连着 {} 件增量放过的提交全量抓到了失败".format(streak) if streak >= STREAK else
                        "最近 {} 件增量里 {} 件放过的提交全量抓到了失败（{:.0f}%，超过 {:.0f}%）".format(len(window), len(escaped), 100.0 * len(escaped) / max(len(window), 1), 100.0 * RATIO))
        st["shas"] = [str(r.get("sha") or "") for r in escaped][-5:]
        try:
            _write_json(breaker_path(root), st)
        except OSError:
            pass   # 写不下也按跳了处理：这一次的清单就是全量，下一次再试
    return st


def reset_breaker(root):
    """人工恢复：熔断器松开，指标账从这一刻起重新数（以前的漏检不再算）。"""
    st = {"tripped": False, "reset_at": round(time.time(), 3), "window": 0, "escaped": 0, "streak": 0}
    _write_json(breaker_path(root), st)
    return st


def record_full_outcome(root, sha, failed_tests, changed_files):
    """全量跑出失败：这个提交要是增量放过过（指标账里有它 mode=incremental、result=PASS 的记录），记一笔 escaped_at_full: true，
    再看够不够熔断。返回漏检建议（改动路径 → 失败的节，一条就是 rules 的一项，可以直接补进 .factory/impact.json）；不是漏检返回空表。"""
    sha = str(sha or "")
    failed = [str(x) for x in (failed_tests or []) if x]
    if not sha or not failed:
        return []
    passed = [e for e in read_metrics(root) if e.get("sha") == sha and e.get("mode") == "incremental" and e.get("result") == "PASS"]
    if not passed:
        return []
    files = [str(x) for x in (changed_files or []) if x][:30]
    record_metric(root, {"job": str(passed[0].get("job") or ""), "sha": sha, "mode": "full", "result": "FAIL", "ran_tests": [], "failed_tests": failed,
                         "escaped_at_full": True, "changed_files": files})
    breaker_status(root)
    return [{"paths": [f], "tests": failed} for f in files] or [{"paths": [], "tests": failed}]


# ── 命令行 ──


def emit_author(root, wt, base=None):
    """给作者写评估骨架 _tmp/evidence/impact.json（不超过 20 行）：changed_files 由脚本按 git diff 填，其余三项作者自己写。
    已经写过的只换 changed_files，作者写的三项留着；写坏了（不是 JSON）不盖，退 2 让作者自己看。"""
    files, err = git_changed(wt, base or default_base(root))
    p = os.path.join(wt, AUTHOR_NAME)
    old = load_author(wt)
    if os.path.isfile(p) and not old and _text(p).strip():
        return 2, "{} 不是合法 JSON（要一个对象，写 most_likely_to_break、extra_tests、extra_features 三个列表），没盖".format(AUTHOR_NAME), err
    body = [
        "{",
        '  "changed_files": [' + ", ".join(json.dumps(f, ensure_ascii=False) for f in files) + "],",
        '  "most_likely_to_break": [' + ", ".join(json.dumps(x, ensure_ascii=False) for x in old.get("most_likely_to_break") or []) + "],",
        '  "extra_tests": [' + ", ".join(json.dumps(x, ensure_ascii=False) for x in old.get("extra_tests") or []) + "],",
        '  "extra_features": [' + ", ".join(json.dumps(x, ensure_ascii=False) for x in old.get("extra_features") or []) + "]",
        "}",
    ]
    _write_text(p, "\n".join(body) + "\n")
    return 0, p, err


def main(argv):
    ap = argparse.ArgumentParser(prog="impact.py", description="影响面引擎：这一轮最少必测哪些节，能不能只跑增量；增量漏检的账和熔断")
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--root", default=".", help="项目根目录（映射 .factory/impact.json、指标账、熔断器都在它下面），缺省当前目录")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p1 = sub.add_parser("plan", parents=[common], help="打这一轮的清单（JSON）")
    p1.add_argument("--wt", help="作者工作树，缺省同项目根")
    p1.add_argument("--base", help="基线，缺省 origin/FAC_BASE（没配是 origin/main）")
    p1.add_argument("--force-full", action="store_true", help="不看别的，一律全量")
    p2 = sub.add_parser("emit-author", parents=[common], help="给作者写评估骨架，改动文件由脚本填")
    p2.add_argument("--wt")
    p2.add_argument("--base")
    sub.add_parser("breaker-status", parents=[common], help="看熔断器（够条件就跳）")
    sub.add_parser("breaker-reset", parents=[common], help="人工恢复：熔断器松开，重新数")
    p4 = sub.add_parser("chains", parents=[common], help="分级链路影响面定档（L1/L2/L3，scripts/impact_chains.py）")
    p4.add_argument("--wt")
    p4.add_argument("--base")
    p4.add_argument("--tier", default="auto", choices=("auto", "L1", "L2", "L3"), help="auto 走确定性规则；写 L1/L2/L3 只许升档，不许降档")
    p4.add_argument("--json", action="store_true", help="打 JSON（缺省打人类可读摘要）")
    sub.add_parser("emit-chains", parents=[common], help="打 chains 配置骨架，不覆写已有 .factory/impact.json")
    p3 = sub.add_parser("record-full", parents=[common], help="全量抓到失败：这个提交增量放过过就记漏检，打建议补的映射")
    p3.add_argument("--sha", required=True)
    p3.add_argument("--failed", default="", help="没过的节（作业名、分片名），逗号分开")
    p3.add_argument("--changed", default="", help="这个提交改的文件，逗号分开；没给就按 git diff 取")
    p3.add_argument("--base")
    a = ap.parse_args(argv)
    root = os.path.abspath(a.root)
    if a.cmd == "plan":
        print(json.dumps(compute_plan(root, a.wt or root, a.base, a.force_full), ensure_ascii=False, indent=1))
        return 0
    if a.cmd == "emit-author":
        rc, msg, err = emit_author(root, a.wt or root, a.base)
        print(msg)
        if err:
            print("改动文件没取到：{}".format(err), file=sys.stderr)
        return rc or (3 if err else 0)
    if a.cmd == "chains":
        import impact_chains   # scripts/impact_chains.py：分级链路影响面引擎（这里懒导入，不影响 plan 热路径）
        r = impact_chains.compute_chains(root=root, wt=a.wt or root, base=a.base, force_tier=None if a.tier == "auto" else a.tier)
        if a.json:
            print(json.dumps(r, ensure_ascii=False, indent=1))
        else:
            print("档位：{}".format(r["tier"]))
            print("原因：{}".format(r["reason"]))
            print("链路：{}".format("、".join(c.get("id", "") for c in r["chains"]) or "无"))
            print("必走地图：{}".format("、".join(r["maps"]) or "无"))
            print("盲区文件：{}".format("、".join(r["blind_files"]) or "无"))
            print("缺失兄弟仓：{}".format("、".join(r["missing_peers"]) or "无"))
        return 0
    if a.cmd == "emit-chains":
        import impact_chains
        print(impact_chains.emit_chains_skeleton(root), end="")
        return 0
    if a.cmd == "breaker-status":
        print(json.dumps(breaker_status(root), ensure_ascii=False))
        return 0
    if a.cmd == "breaker-reset":
        print(json.dumps(reset_breaker(root), ensure_ascii=False))
        return 0
    files = [x for x in a.changed.split(",") if x.strip()] if a.changed else git_changed(root, a.base or default_base(root))[0]
    print(json.dumps(record_full_outcome(root, a.sha, [x.strip() for x in a.failed.split(",") if x.strip()], files), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
