#!/usr/bin/env python3
"""拆活和选活的规则表：类型、尺度、排序与质量信号只在这一处。

泵和 fac types/split 都查这里；不写死任何一家工人，工人上限、FAC_PREFER、FAC_AVOID 沿用现有配置。
默认不设全厂总工位、单项目宽度或主控积压硬限速：放不放新活只看地盘不冲突、账号上限与机器扣完保留阈值后的真实资源。
FAC_FLOW=off 回到 0.12 前的派工口径；显式设 FAC_WIDTH / FAC_SEATS 时按需加帽。
"""
import fnmatch
import glob
import json
import math
import os
import re
import subprocess
import sys
import time

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)
try:   # scripts/start.py：开工自用活名单只有一处（start.SELF_JOBS）；老副本没带 start.py 时回退原元组
    import start as _start_mod
except Exception:
    _start_mod = None
_SELF_JOBS_FALLBACK = ("verifier", "start-trial", "start-p6", "fac-start-trial", "fac-start-p6")


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


TYPE_ORDER = ("开路", "主活", "小修包", "返工", "文档台账", "单件验收", "批次走查", "对抗审", "调研", "设计", "园丁", "急修")
TYPE_TABLE = {
    "开路": {"minutes": 45, "resource": "cpu=2 mem=3", "mix": "配置优先，无配置按配比", "gates": "难回头先方案审；单件验收", "batch": "不进，单独合"},
    "主活": {"minutes": 60, "resource": "cpu=2 mem=3", "mix": "按配比", "gates": "机器闸、自验、单件验收", "batch": "进"},
    "小修包": {"minutes": 40, "resource": "cpu=1 mem=1", "mix": "FAC_PREFER 先，按配比", "gates": "机器闸、单件验收逐条核", "batch": "进"},
    "返工": {"minutes": 30, "resource": "", "mix": "原作者那一家", "gates": "同原件", "batch": "跟原件"},
    "文档台账": {"minutes": 20, "resource": "cpu=0.5 mem=1", "mix": "FAC_PREFER 先，按配比", "gates": "静态检查、另一家轻量审", "batch": "进，免验收"},
    "单件验收": {"minutes": 25, "resource": "cpu=1 mem=1", "mix": "非作者那家，FAC_PREFER 先", "gates": "—", "batch": "—"},
    "批次走查": {"minutes": 45, "resource": "cpu=2 mem=3", "mix": "配置优先，无配置按配比", "gates": "—", "batch": "—"},
    "对抗审": {"minutes": 40, "resource": "cpu=1 mem=1", "mix": "按配比，避开写得最多的一家", "gates": "—", "batch": "—"},
    "调研": {"minutes": 30, "resource": "cpu=0.5 mem=1", "mix": "FAC_PREFER 先，按配比", "gates": "—", "batch": "—"},
    "设计": {"minutes": 30, "resource": "cpu=0.5 mem=1", "mix": "FAC_PREFER 先，按配比", "gates": "—", "batch": "—"},
    "园丁": {"minutes": 45, "resource": "cpu=1 mem=1", "mix": "按配比", "gates": "同主活", "batch": "进"},
    "急修": {"minutes": 60, "resource": "", "mix": "空位优先", "gates": "单件验收", "batch": "不进，单独合，24 小时内补批次闸"},
}
BASE_SCORE = {"返工": 5, "批次走查": 5, "对抗审": 5, "单件验收": 4, "开路": 3, "主活": 2, "小修包": 2}
WIDTH_EXEMPT_TYPES = {"返工", "单件验收", "批次走查", "对抗审", "园丁"}
RISKS = ("无", "数据", "权限", "对外接口", "钱", "难回头")
BATCHES = ("自动", "单独")
DEFAULT_WIDTH = 0   # 0 表示默认不限单项目并发宽度；只看地盘互斥和机器真实资源（含保留阈值）
MAX_AUTHOR_ESTIMATE = 60
STARVE_STEP_S = 1800


def enabled(env=None):
    v = (env or os.environ).get("FAC_FLOW", "on").strip().lower()
    return v not in ("off", "0", "no", "v1", "old")


def type_info(name):
    return TYPE_TABLE.get(name or "主活", TYPE_TABLE["主活"])


def type_names():
    return "、".join(TYPE_ORDER)


def width_cap(env=None):
    """单项目并发宽度上限。默认不限（None）；仅当显式设置 FAC_WIDTH>=1 时按需加帽。"""
    raw = ((env or os.environ).get("FAC_WIDTH") or "").strip().lower()
    if not raw or raw in ("0", "off", "no", "none", "unlimited"):
        return None
    try:
        n = int(raw)
        return n if n >= 1 else None
    except (TypeError, ValueError):
        return None


def parse_estimate(value):
    """预估行：分钟必填、行数可省。返回 (分钟, 行数, 错因)。"""
    s = (value or "").strip().rstrip("。")
    m = re.search(r"(\d+(?:\.\d+)?)\s*分钟?", s)
    lines = re.search(r"(\d+)\s*行", s)
    rest = s
    if m:
        rest = rest.replace(m.group(0), "", 1)
    if lines:
        rest = rest.replace(lines.group(0), "", 1)
    rest = rest.strip(" ，,、;；")
    if not m or rest:
        return None, None, "写法：预估：35 分 300 行（行数可省）"
    return float(m.group(1)), int(lines.group(1)) if lines else None, ""


def split_territory(value):
    return [x for x in re.split(r"[,\s，、]+", (value or "").strip()) if x]


def _norm(path):
    p = re.sub(r"/+", "/", (path or "").strip().lstrip("./"))
    return p.rstrip("/") if p != "/" else p


def _has_glob(path):
    return any(c in path for c in "*?[")


def _static(path):
    cut = len(path)
    for c in "*?[":
        i = path.find(c)
        if i >= 0:
            cut = min(cut, i)
    return path[:cut]


def _under(a, b):
    """a 作为目录或文件，和 b 有没有同一个路径前缀。"""
    a, b = _norm(a), _norm(b)
    return bool(a and b) and (a == b or b.startswith(a + "/") or a.startswith(b + "/"))


def _glob_covers(g, path):
    try:
        if fnmatch.fnmatchcase(path, g):
            return True
    except re.error:
        pass
    st = _static(_norm(g))
    p = _norm(path)
    return bool(st and (p.startswith(st) or st.startswith(p)))


def patterns_overlap(a, b):
    """两个地盘模式是否可能碰到同一路径。通配的交集不试图算尽，拿静态前缀保守判：宁可说重叠，不放并行。"""
    a, b = _norm(a), _norm(b)
    if not a or not b:
        return False
    if a == b:
        return True
    ag, bg = _has_glob(a), _has_glob(b)
    if not ag and not bg:
        return _under(a, b)
    if not ag:
        return _glob_covers(b, a)
    if not bg:
        return _glob_covers(a, b)
    sa, sb = _static(a), _static(b)
    return bool(not sa or not sb or sa.startswith(sb) or sb.startswith(sa))


def territory_overlap(a, b):
    for x in a or []:
        for y in b or []:
            if patterns_overlap(x, y):
                return True
    return False


def scopes_overlap(a, b):
    """两件活的地盘有没有重叠：和 territory_overlap 同一口径，给入队冲突检测用。"""
    return territory_overlap(a, b)


def overlapping_scopes(a, b):
    """重叠的地盘路径对：[(新活路径, 老活路径), …]。"""
    out = []
    for x in a or []:
        for y in b or []:
            if patterns_overlap(x, y):
                out.append((x, y))
    return out


DEFAULT_SPLIT_MAX_LINES = 600
DEFAULT_SPLIT_MAX_SCOPES = 10
SPLIT_BYPASS_GATE = "任务过大"
SPLIT_GATE_ROLES = ("作者", "设计")
SPLIT_LOW_ESTIMATE_MIN_CODE_SCOPES = 4
SPLIT_LOW_ESTIMATE_MAX_LINES = 100
_DOC_SCOPE_EXTS = (
    ".md", ".txt", ".rst", ".adoc", ".json", ".yaml", ".yml", ".toml", ".ini", ".cfg",
    ".csv", ".tsv", ".svg", ".png", ".jpg", ".jpeg", ".webp", ".gif", ".ico", ".lock",
)
_ON_VALUES = ("on", "1", "true", "yes")
_SCOPE_SKIP_DIRS = frozenset({
    ".git", "_tmp", "node_modules", "__pycache__", ".venv", "venv",
    ".mypy_cache", ".pytest_cache", ".ruff_cache", "dist", "build", ".next",
})


def _off_value(v):
    return (v or "").strip().lower() in ("off", "0", "no", "false", "v1", "old")


def split_gate_enabled(env=None):
    """拆活硬闸开关：默认开；FAC_SPLIT_GATE=off 或 FAC_FLOW=off 关闭。"""
    env = os.environ if env is None else env
    if not enabled(env):
        return False
    return not _off_value(env.get("FAC_SPLIT_GATE", "on"))


def split_allow_bypass(env=None):
    """是否允许通过任务书头部 绕过：任务过大 放行体量硬闸（fail-closed）：
    仅未配置/空值或显式为 on/1/true/yes（忽略大小写和前后空白）时允许绕闸；
    其余任意非空值（如 off/0/false/no/disable/拼错值）均视为禁止绕闸。"""
    env = os.environ if env is None else env
    raw = (env.get("FAC_SPLIT_ALLOW_BYPASS") or "").strip().lower()
    if not raw:
        return True
    return raw in _ON_VALUES


def _is_doc_scope(path):
    """地盘条目是否纯文档/静态资源/配置路径（不计入非文档代码文件低估提醒）。"""
    p = _norm(path).lower()
    if not p:
        return True
    if p in ("docs", "doc") or p.startswith(("docs/", "doc/")):
        return True
    if _has_glob(p):
        base = p.rsplit("/", 1)[-1]
        if any(base.endswith(ext) for ext in _DOC_SCOPE_EXTS):
            return True
        return False
    return any(p.endswith(ext) for ext in _DOC_SCOPE_EXTS)


def _path_has_skip_dir(rel):
    parts = [x for x in str(rel or "").replace("\\", "/").split("/") if x]
    return any(seg in _SCOPE_SKIP_DIRS for seg in parts)


def _safe_under_root(real_root, cand):
    """核对路径真值留在 real_root 以内，返回 POSIX 相对路径；越界或异常返回 None。"""
    try:
        real = os.path.realpath(cand)
        rel = os.path.relpath(real, real_root)
    except (OSError, ValueError):
        return None
    if rel == os.pardir or rel.startswith(os.pardir + os.sep) or os.path.isabs(rel):
        return None
    return "" if rel == os.curdir else rel.replace(os.sep, "/")


def _glob_to_regex(pat):
    """仓库相对 POSIX glob（支持 **、*、?、[...]）转全串正则；* 不跨 /，** 跨目录。"""
    i, n = 0, len(pat)
    parts = ["^"]
    while i < n:
        if pat[i:i + 3] == "**/":
            parts.append("(?:.+/)?")
            i += 3
        elif pat[i:i + 2] == "**":
            parts.append(".*")
            i += 2
        elif pat[i] == "*":
            parts.append("[^/]*")
            i += 1
        elif pat[i] == "?":
            parts.append("[^/]")
            i += 1
        elif pat[i] == "[":
            j = pat.find("]", i + 1)
            if j > i:
                cls = pat[i + 1:j]
                if cls.startswith("!"):
                    cls = "^" + cls[1:]
                parts.append("[" + cls + "]")
                i = j + 1
            else:
                parts.append(re.escape(pat[i]))
                i += 1
        else:
            parts.append(re.escape(pat[i]))
            i += 1
    parts.append("$")
    try:
        return re.compile("".join(parts))
    except re.error:
        return re.compile("^" + re.escape(pat) + "$")


def _expand_code_scopes(root, territory, limit=500):
    """基于仓库根展开地盘里的目录与 glob 通配，返回去重后的非文档代码文件路径列表。
    跳过 .git/_tmp/node_modules/__pycache__ 等非代码目录；安全跳过绝对路径与 .. 越界路径；
    对尚未落盘的字面文件路径仍按 1 计，不让新建文件退化为 0。"""
    real_root = ""
    if root and isinstance(root, str) and os.path.isdir(root):
        try:
            real_root = os.path.realpath(root)
        except OSError:
            real_root = ""
    found, ordered = set(), []

    def add_path(rel):
        if not rel or rel in found or _is_doc_scope(rel) or _path_has_skip_dir(rel):
            return
        found.add(rel)
        ordered.append(rel)

    for raw in territory or []:
        raw_s = (raw or "").strip()
        if not raw_s or os.path.isabs(raw_s) or raw_s.startswith(("/", "\\")):
            continue
        raw_segs = [s for s in raw_s.replace("\\", "/").split("/") if s]
        if any(s == ".." for s in raw_segs):
            continue
        p = _norm(raw_s.replace("\\", "/"))
        if not p:
            continue
        if not real_root:
            add_path(p)
            continue
        if _has_glob(p):
            rx = _glob_to_regex(p)
            static = _static(p)
            if static.endswith("/"):
                start_rel = static.rstrip("/")
            elif "/" in static:
                start_rel = static.rsplit("/", 1)[0]
            else:
                start_rel = ""
            start_dir = os.path.join(real_root, start_rel) if start_rel else real_root
            matched_any = False
            if os.path.isdir(start_dir) and _safe_under_root(real_root, start_dir) is not None:
                for dp, dns, fns in os.walk(start_dir, followlinks=False):
                    dns[:] = [d for d in sorted(dns) if d not in _SCOPE_SKIP_DIRS]
                    for fn in sorted(fns):
                        full = os.path.join(dp, fn)
                        rel = _safe_under_root(real_root, full)
                        if not rel:
                            continue
                        if rx.match(rel):
                            matched_any = True
                            add_path(rel)
                            if len(ordered) >= limit:
                                return ordered
            if not matched_any:
                add_path(p)
        else:
            full = os.path.join(real_root, p)
            if os.path.isdir(full):
                if _safe_under_root(real_root, full) is None:
                    continue
                for dp, dns, fns in os.walk(full, followlinks=False):
                    dns[:] = [d for d in sorted(dns) if d not in _SCOPE_SKIP_DIRS]
                    for fn in sorted(fns):
                        rel = _safe_under_root(real_root, os.path.join(dp, fn))
                        if not rel:
                            continue
                        add_path(rel)
                        if len(ordered) >= limit:
                            return ordered
            elif os.path.isfile(full):
                rel = _safe_under_root(real_root, full)
                if rel:
                    add_path(rel)
            else:
                add_path(p)
    return ordered


def _low_estimate_warning(territory, lines, root=None):
    """低估防呆软提醒：地盘展开覆盖较多非文档代码文件（>=4）却预估过低（<100 行）时预警，不阻断入队。"""
    if lines is None:
        return ""
    try:
        nlines = int(lines)
    except (TypeError, ValueError):
        return ""
    if nlines >= SPLIT_LOW_ESTIMATE_MAX_LINES:
        return ""
    code_files = _expand_code_scopes(root, territory)
    if len(code_files) < SPLIT_LOW_ESTIMATE_MIN_CODE_SCOPES:
        return ""
    sample = " ".join(code_files[:5]) + ("…" if len(code_files) > 5 else "")
    return ("【预估偏低提醒】地盘覆盖 {} 个非文档代码文件（{}），但预估仅 {} 行（<{} 行）；"
            "请复核是否低估改动体量，避免收工实改超标或返工").format(
                len(code_files), sample, nlines, SPLIT_LOW_ESTIMATE_MAX_LINES)


def _split_limit(env, key, default):
    env = os.environ if env is None else env
    raw = (env.get(key) or "").strip()
    if not raw:
        return default
    try:
        n = int(raw)
    except (TypeError, ValueError):
        return default
    return n if n > 0 else default


def split_max_lines(env=None):
    return _split_limit(env, "FAC_SPLIT_MAX_LINES", DEFAULT_SPLIT_MAX_LINES)


def split_max_scopes(env=None):
    return _split_limit(env, "FAC_SPLIT_MAX_SCOPES", DEFAULT_SPLIT_MAX_SCOPES)


def _split_base(env):
    return ((env or os.environ).get("FAC_BASE") or "main").strip() or "main"


def _worktree_ahead_of_base(wt, base):
    """工作树存在且相对基线已有提交（返工判定的兜底口径；查不到按没有提交算，硬闸照拦）。"""
    if not wt or not os.path.exists(os.path.join(wt, ".git")):
        return False
    for ref in ("origin/" + base, base):
        try:
            p = subprocess.run(["git", "-C", wt, "rev-list", "--count", ref + "..HEAD"],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            return False
        if p.returncode == 0:
            try:
                return int((p.stdout or "0").strip() or "0") > 0
            except ValueError:
                return False
    return False


def is_rework_brief(root, job, spec, env=None):
    """返工任务书：头部 类型：返工、标题以 # 返工： 开头、或工作树已存在且相对基线已有提交。"""
    if (spec.get("type") or "") == "返工" or (spec.get("type_raw") or "") == "返工":
        return True
    text = spec.get("text") or ""
    if re.search(r"(?m)^#\s*返工\s*[：:]", text):
        return True
    cands = []
    named = (spec.get("worktree") or "").strip()
    if named:
        cands.append(named if os.path.isabs(named) else os.path.join(root, named))
    if job:
        cands.append(os.path.join(root, "_tmp", "wt-" + job))
    base = _split_base(env)
    for wt in cands:
        if _worktree_ahead_of_base(wt, base):
            return True
    return False


def _self_jobs():
    """开工自用活名单：复用 start.SELF_JOBS（导入失败才回退原元组）。"""
    if _start_mod is not None:
        try:
            return tuple(_start_mod.SELF_JOBS)
        except (AttributeError, TypeError):
            pass
    return _SELF_JOBS_FALLBACK


def _flow_config_value(root, key):
    """读 root/.factory/config 里的一个键（只按文本读）。"""
    if not root:
        return ""
    try:
        with open(os.path.join(os.fspath(root), ".factory", "config"), encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, _, v = s.partition("=")
                if k.strip() == key:
                    return v.strip().strip(chr(34) + chr(39))
    except OSError:
        pass
    return ""


_UI_EXTS = (".html", ".htm", ".css", ".scss", ".less", ".jsx", ".tsx", ".vue", ".svelte")
_UI_DIR_SEGS = ("ui", "pages", "views", "components", "templates", "static", "styles")
_UI_TS_SKIP_DIRS = ("__tests__", "tests", "test", "lib", "ipc", "bridge", "server", "backend", "api",
                    "scripts", "types", "utils", "hooks", "store", "services", "generated", "conn")
_UI_PURE_BACKEND_EXTS = (".py", ".sh", ".md", ".go", ".rs", ".sql", ".toml", ".yaml", ".yml", ".json")
_UI_BACKEND_PREFIXES = ("scripts", "server", "backend", "api", "tests", "docs")


def _ui_file_hit(path):
    """单个仓库相对路径是否算界面文件（与 scripts/fac:uigate_changed / pump.ui_files_changed 同口径）。"""
    p = "/" + str(path).replace("\\", "/").lstrip("/").lower()
    base = p.rsplit("/", 1)[-1]
    if base == "board_ui.py" or base.endswith(_UI_EXTS):
        return True
    if "/scripts/ui/" in p:
        return False
    segs = [s for s in p.strip("/").split("/") if s]
    if any(seg in _UI_DIR_SEGS for seg in segs[:-1]) or "/site/js/" in p:
        return True
    if base.endswith((".ts", ".js", ".mjs", ".cjs")):
        if ".test." in base or ".spec." in base or base.endswith(".d.ts"):
            return False
        if any(seg in _UI_TS_SKIP_DIRS for seg in segs[:-1]):
            return False
        return True
    return False


_UI_BACKEND_SCOPE_DIRS = tuple(d for d in _UI_TS_SKIP_DIRS if d != "hooks") + ("docs",)


def _ui_broad_scope(raw):
    """宽目录/通配没匹配到文件（或没给 root）时的 fail-closed 判定：
    明确纯后端后缀、纯后端前缀目录或明确的非界面子目录（src/utils/** 等）不算界面；其余宽目录/通配按界面算，杜绝宽通配绕闸。"""
    p = re.sub(r"/+", "/", str(raw or "").replace("\\", "/").strip().lstrip("./").lower()).rstrip("/")
    if not p:
        return False
    base = p.rsplit("/", 1)[-1]
    if any(base.endswith(ext) for ext in _UI_PURE_BACKEND_EXTS):
        return False
    segs = [s for s in p.split("/") if s]
    if segs and segs[0] in _UI_BACKEND_PREFIXES:
        return False
    dir_segs = [s for s in segs if not _has_glob(s)]
    if dir_segs and dir_segs[-1] in _UI_BACKEND_SCOPE_DIRS:
        return False
    return True


def _ui_expand_scope(root, raw):
    """在 root 下展开目录/通配地盘，返回 (是否目录或通配, 匹配文件相对路径列表)。
    越界/读不到按目录通配空结果返回，让上层 fail-closed；普通文件不算目录通配。"""
    if root is None or root == "":
        return False, []
    try:
        real_root = os.path.realpath(os.fspath(root))
    except (TypeError, ValueError, OSError):
        return False, []
    if not os.path.isdir(real_root):
        return False, []
    p_raw = str(raw or "").strip().replace("\\", "/")
    if not p_raw:
        return False, []
    is_glob = _has_glob(p_raw)
    is_dir_slash = p_raw.endswith("/")
    rel_in = _norm(p_raw)
    if not rel_in:
        return is_glob or is_dir_slash, []
    if os.path.isabs(p_raw) or p_raw.startswith("/") or any(s == ".." for s in p_raw.split("/") if s):
        return True, []
    full = os.path.join(real_root, rel_in)
    if _safe_under_root(real_root, full) is None:
        return True, []
    is_dir = os.path.isdir(full)
    is_file = os.path.isfile(full)
    if not (is_glob or is_dir_slash or is_dir):
        return False, [rel_in] if is_file else []
    out = []
    if is_glob:
        rx = _glob_to_regex(rel_in)
        static = _static(rel_in)
        if static.endswith("/"):
            start_rel = static.rstrip("/")
        elif "/" in static:
            start_rel = static.rsplit("/", 1)[0]
        else:
            start_rel = ""
        start_dir = os.path.join(real_root, start_rel) if start_rel else real_root
        if not os.path.isdir(start_dir) or _safe_under_root(real_root, start_dir) is None:
            return True, []
        for dp, dns, fns in os.walk(start_dir, followlinks=False):
            dns[:] = [d for d in sorted(dns) if d not in _SCOPE_SKIP_DIRS]
            for fn in sorted(fns):
                rel = _safe_under_root(real_root, os.path.join(dp, fn))
                if rel and rx.match(rel):
                    out.append(rel)
        return True, out
    if is_dir:
        for dp, dns, fns in os.walk(full, followlinks=False):
            dns[:] = [d for d in sorted(dns) if d not in _SCOPE_SKIP_DIRS]
            for fn in sorted(fns):
                rel = _safe_under_root(real_root, os.path.join(dp, fn))
                if rel:
                    out.append(rel)
    return True, out


def is_ui_territory(territory, root=None):
    """地盘条目是否命中前端/界面路径（与 fac:uigate_changed / pump.ui_files_changed 同口径）。
    目录与通配在 root 下展开：匹配到文件就按命中任一界面文件算；匹配不到（或没给 root）按宽地盘 fail-closed。"""
    if territory is None:
        return False
    if isinstance(territory, (list, tuple, set)):
        return any(is_ui_territory(x, root=root) for x in territory)
    raw = str(territory).strip()
    if not raw:
        return False
    is_scope, files = _ui_expand_scope(root, raw)
    if is_scope:
        if _ui_broad_scope(raw):
            return True
        if files:
            return any(_ui_file_hit(f) for f in files)
        return False
    if files:
        return any(_ui_file_hit(f) for f in files)
    p = raw.replace("\\", "/")
    base = p.rstrip("/").rsplit("/", 1)[-1]
    if _has_glob(p) or p.endswith("/") or "." not in base:
        return _ui_broad_scope(raw)
    return _ui_file_hit(raw)


def _ux_need_words_from_text(text, placing):
    """只认任务书头部（首行到第一个 # 标题行之前）的“需要：”词，交给 placing.need_line；
    正文（第一个 # 标题行及之后）里夹带的 需要：无界面 不算。"""
    head = []
    for line in str(text or "").splitlines():
        if re.match(r"^#", line):
            break
        head.append(line)
    path = ""
    try:
        import tempfile
        fd, path = tempfile.mkstemp(prefix="fac-need-", suffix=".md")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write("\n".join(head))
        return list(placing.need_line(path) or [])
    except Exception:
        return None
    finally:
        if path:
            try:
                os.unlink(path)
            except OSError:
                pass


def check_ux_design_ready(*, root, spec, env=None):
    """前端派工设计闸：设计未过对抗审查，不许派前端作者开工。"""
    env = os.environ if env is None else env
    spec = spec or {}
    res = {"ok": True, "bypass": "", "checked_modules": [], "errors": []}
    role = (spec.get("role") or "").strip()
    # 1. 非作者角色
    if role != "作者":
        res["bypass"] = "非作者角色"
        return res
    # 2. FAC_UI / FAC_UI_DESIGN 关闭
    def _flag_off(key, off_values):
        if env is not None:
            v = (env.get(key) or "").strip().lower()
            if v:
                return v in off_values
        v = _flow_config_value(root, key).strip().lower()
        if v in off_values:
            return True
        return False
    if _flag_off("FAC_UI", {"no", "off", "false", "0"}) or _flag_off("FAC_UI_DESIGN", {"off", "no", "false", "0"}):
        res["bypass"] = "FAC_UI/FAC_UI_DESIGN 关闭"
        return res
    # 3. 需要：无界面（只认行首“需要：”行，复用 placing.need_line，与 fac:uibrief_no_ui / pump.brief_needs_no_ui 同源）
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        import placing as _placing
    except Exception:
        _placing = None
    if _placing is not None:
        words = _ux_need_words_from_text(spec.get("text") or "", _placing)
        if words and _placing.UI_OFF in words and _placing.UI_LABEL not in words:
            res["bypass"] = "需要：无界面"
            return res
    # 4. 急修/返工
    if spec.get("urgent") or (spec.get("type") or "") in ("急修", "返工") or (spec.get("type_raw") or "") in ("急修", "返工"):
        res["bypass"] = "急修/返工"
        return res
    # 5. 无 .factory/design 或无非隐藏子目录
    design_dir = os.path.join(os.fspath(root), ".factory", "design") if root else ""
    if not design_dir or not os.path.isdir(design_dir):
        res["bypass"] = "无 .factory/design"
        return res
    try:
        mods_all = sorted(d for d in os.listdir(design_dir)
                          if not d.startswith(".") and os.path.isdir(os.path.join(design_dir, d)))
    except OSError:
        mods_all = []
    if not mods_all:
        res["bypass"] = "无设计模块"
        return res
    # 6. territory 非空且非 UI 地盘
    terr = spec.get("territory")
    if terr:
        if not is_ui_territory(terr, root=root):
            res["bypass"] = "非前端地盘"
            return res
    # 目标模块
    import re as _re
    named = set()
    search_text = " ".join([str(spec.get("text") or ""), str(spec.get("territory_raw") or ""),
                            " ".join(str(x) for x in (spec.get("territory") or []))])
    for m in _re.finditer(r"\.factory/design/([A-Za-z0-9_.-]+)", search_text):
        mod = m.group(1)
        if mod not in mods_all or mod.startswith("."):
            continue
        named.add(mod)
    if named:
        mods = sorted(named)
    else:
        mods = mods_all
    # 按需导入 ux
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        ui_dir = os.path.join(here, "ui")
        for d in (here, ui_dir):
            if d not in sys.path:
                sys.path.insert(0, d)
        import ux as _ux
    except Exception as exc:
        res["ok"] = False
        res["errors"].append("无法导入 ux：%s" % type(exc).__name__)
        return res
    for mod in mods:
        res["checked_modules"].append(mod)
        mod_dir = os.path.join(design_dir, mod)
        mod_path = __import__("pathlib").Path(mod_dir)
        trace_path = mod_path / "goal-trace.json"
        review_path = mod_path / "ux-review.json"
        mod_errors = []
        if not trace_path.is_file():
            mod_errors.append("缺 goal-trace.json")
        else:
            tr = _ux.validate_goal_trace(trace_path=trace_path)
            if not tr.get("ok"):
                mod_errors.append("goal-trace 不合法：" + "；".join(tr.get("errors") or []))
        if not review_path.is_file():
            mod_errors.append("缺 ux-review.json")
        else:
            tp = trace_path if trace_path.is_file() else None
            rev = _ux.evaluate_review(review_path=review_path, root=root, stage="design", mod_dir=mod_path,
                                      trace_path=tp, respect_bypass=False)
            if not rev.get("ok"):
                summary = "总分 %s/%s" % (rev.get("total_score"), rev.get("min_score"))
                rreasons = rev.get("reasons") or []
                detail = "；".join(rreasons) if rreasons else summary
                mod_errors.append("%s：%s" % (mod, detail))
        if mod_errors:
            for e in mod_errors:
                res["errors"].append(e + "；补救：先完成设计期对抗体验审查并过 fac ui gate freeze %s，再入队前端开发任务" % mod)
    res["ok"] = (len(res["errors"]) == 0)
    return res

def split_exempt_reason(root, job, spec, sets=(), env=None):
    """作者/设计任务书拆活硬闸的豁免原因；空串表示不豁免。"""
    env = os.environ if env is None else env
    if (spec.get("role") or "") not in SPLIT_GATE_ROLES:
        return "非作者/设计"
    if spec.get("urgent") or (env.get("FAC_URGENT") or "").strip():
        return "急修"
    if (spec.get("type") or "") == "急修" or (spec.get("type_raw") or "") == "急修":
        return "急修"
    if is_rework_brief(root, job, spec, env):
        return "返工"
    if job in _self_jobs() or (job or "").startswith("start-trial-"):
        return "开工自用"
    if sets:
        return "fac run 旧口转入"   # fac_toqueue 用 --set 把旧口命令带进头部：兼容旧口，不拿新硬闸拦
    return ""


def split_gate_result(root, job, spec, sets=(), env=None):
    """作者/设计任务书入队拆活硬闸：返回 {exempt, exempt_reason, errors, warnings, over, bypass, allow_bypass, max_lines, max_scopes}。"""
    env = os.environ if env is None else env
    max_lines, max_scopes = split_max_lines(env), split_max_scopes(env)
    allow_bypass = split_allow_bypass(env)
    res = {"exempt": False, "exempt_reason": "", "errors": [], "warnings": [], "over": [], "bypass": "",
           "allow_bypass": allow_bypass, "max_lines": max_lines, "max_scopes": max_scopes}
    role = (spec.get("role") or "").strip()
    if role not in SPLIT_GATE_ROLES:
        res["exempt"] = True; res["exempt_reason"] = "非作者/设计"
        return res
    if not split_gate_enabled(env):
        res["exempt"] = True; res["exempt_reason"] = "开关关闭"
        return res
    why = split_exempt_reason(root, job, spec, sets, env)
    if why:
        res["exempt"] = True; res["exempt_reason"] = why
        return res
    errs = []
    terr = list(spec.get("territory") or [])
    if not spec.get("territory_written") or not terr:
        errs.append("缺 地盘：行：{}任务书必须写清精确改动的目录或文件（如 地盘：scripts/pump.py tests/test_pump.py）；没有地盘就做不了并行冲突检测，也不许无地盘派活".format(role))
    lines = spec.get("estimate_lines")
    if lines is None:
        errs.append("缺 预估：行或没写行数：{}任务书要写成 预估：25 分 200 行（分钟和行数都写，用来核体量线）".format(role))
    over = []
    if lines is not None:
        try:
            if int(lines) > max_lines:
                over.append("预估 {} 行超过上限 {} 行（FAC_SPLIT_MAX_LINES）".format(lines, max_lines))
        except (TypeError, ValueError):
            pass
    if len(terr) > max_scopes:
        over.append("地盘列了 {} 项超过上限 {} 项（FAC_SPLIT_MAX_SCOPES）".format(len(terr), max_scopes))
    if over:
        res["over"] = over
        reason = ((spec.get("bypass") or {}).get(SPLIT_BYPASS_GATE) or "").strip()
        raw_allow = (env.get("FAC_SPLIT_ALLOW_BYPASS") or "").strip()
        if reason and allow_bypass:
            res["bypass"] = reason
        elif not allow_bypass:
            if _off_value(raw_allow):
                cfg_note = "项目/环境已设 FAC_SPLIT_ALLOW_BYPASS=off"
            else:
                cfg_note = "项目/环境配置 FAC_SPLIT_ALLOW_BYPASS={}（仅未设或 on/1/true/yes 放行，其余取值按 fail-closed 禁止绕闸）".format(raw_allow)
            if reason:
                for item in over:
                    errs.append("体量超标：{}：{}，禁止通过「绕过：任务过大」放行拆活硬闸；请按 fac split --graph 拆成零重叠并行子件".format(item, cfg_note))
            else:
                for item in over:
                    errs.append("体量超标：{}：{}，禁止绕过拆活硬闸；请按 fac split --graph 拆成零重叠并行子件".format(item, cfg_note))
        else:
            for item in over:
                errs.append("体量超标：{}：按 fac split --graph 拆成零重叠并行子件；确拆不开就在任务书头部写 绕过：任务过大 <理由> 放行并记账".format(item))
    low_warn = _low_estimate_warning(terr, lines, root=root)
    if low_warn:
        res["warnings"].append(low_warn)
    ux_res = check_ux_design_ready(root=root, spec=spec, env=env)
    if ux_res.get("errors"):
        errs = errs + list(ux_res["errors"])
    res["ux_design"] = ux_res
    res["errors"] = errs
    return res


def split_gate_errors(root, job, spec, sets=(), env=None):
    return split_gate_result(root, job, spec, sets, env)["errors"]


def _split_brief_at(path):
    """按 pump.parse_brief 的权威口径读一份任务书；导入不了才退回轻量读法。"""
    spec = _pump_parse_brief(path)
    if spec is not None:
        return spec
    return _parse_dag_brief(os.path.basename(os.path.dirname(path)), path)


def active_author_jobs(root, skip_job=""):
    """当前 .factory/queue/ 与 state.json inflight 里活跃作者/设计活的 [(活名, 任务书要点)]。"""
    out, seen = [], set()
    qdir = os.path.join(root, ".factory", "queue")
    try:
        names = sorted(os.listdir(qdir))
    except OSError:
        names = []
    for n in names:
        if not n or n == skip_job:
            continue
        b = os.path.join(qdir, n, "brief.md")
        if not os.path.isfile(b):
            continue
        sp = _split_brief_at(b)
        if not sp or (sp.get("role") or "") not in SPLIT_GATE_ROLES:
            continue
        seen.add(n)
        out.append((n, sp))
    stpath = os.path.join(root, ".factory", "pump", "state.json")
    try:
        with open(stpath, encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        st = {}
    inflight = st.get("inflight") if isinstance(st, dict) and isinstance(st.get("inflight"), dict) else {}
    for n in sorted(inflight):
        if not n or n == skip_job or n in seen:
            continue
        info = inflight.get(n)
        if not isinstance(info, dict):
            info = {}
        if info.get("kind") == "ci":
            continue
        bp = ""
        cands = []
        if isinstance(info.get("brief"), str) and info.get("brief"):
            b = info["brief"]
            cands.append(b if os.path.isabs(b) else os.path.join(root, b))
        cands += [os.path.join(root, "_tmp", "factory", n, "brief.md"), os.path.join(qdir, n, "brief.md")]
        for c in cands:
            if os.path.isfile(c):
                bp = c
                break
        sp = _split_brief_at(bp) if bp else None
        role = (sp.get("role") if sp else "") or (info.get("role") or "")
        if role not in SPLIT_GATE_ROLES:
            continue
        if sp is None:
            sp = {"role": role, "territory": [], "territory_raw": "", "deps": []}
        elif not (sp.get("role") or ""):
            sp["role"] = role
        seen.add(n)
        out.append((n, sp))
    return out


def conflict_warnings(root, job, spec, others=None):
    """新作者/设计任务书与排队/在跑作者/设计活的地盘重叠（排除已写在两边依赖里的）：返回冲突明细列表。"""
    if not enabled():
        return []
    if (spec.get("role") or "") not in SPLIT_GATE_ROLES:
        return []
    terr = list(spec.get("territory") or [])
    if not terr:
        return []
    deps = set(spec.get("deps") or [])
    rows = active_author_jobs(root, job) if others is None else others
    out = []
    for name, other in rows:
        if not name or name == job:
            continue
        if (other.get("role") or "") not in SPLIT_GATE_ROLES:
            continue
        oterr = list(other.get("territory") or [])
        if not oterr or not scopes_overlap(terr, oterr):
            continue
        if name in deps or (job and job in set(other.get("deps") or [])):
            continue
        pairs = overlapping_scopes(terr, oterr)
        if not pairs:
            continue
        out.append({"job": name, "pairs": pairs, "territory": oterr})
    out.sort(key=lambda x: x["job"])
    return out


def top_levels(patterns):
    out = set()
    for p in patterns or []:
        p = _norm(p)
        first = p.split("/", 1)[0] if p else ""
        first = re.sub(r"[*?\[].*$", "", first) or first or "."
        out.add(first)
    return out


def downstream_count(name, rows):
    """多少件队列里的活直接或间接等这件。用于排序分“挡着别人几件”。"""
    deps = {r.get("name"): list(r.get("deps") or []) for r in rows}
    rev = {}
    for job, ds in deps.items():
        for d in ds:
            rev.setdefault(d, set()).add(job)
    seen, stack = set(), list(rev.get(name, ()))
    while stack:
        x = stack.pop()
        if x in seen:
            continue
        seen.add(x)
        stack.extend(rev.get(x, ()))
    return len(seen)


def score_spec(spec, rows, now=None):
    now = time.time() if now is None else now
    typ = spec.get("type") or "主活"
    score = BASE_SCORE.get(typ, 1)
    if spec.get("urgent"):
        score += 3
    score += min(downstream_count(spec.get("name", ""), rows), 3)
    try:
        waited = max(0.0, now - float(spec.get("mtime", now)))
    except (TypeError, ValueError):
        waited = 0.0
    score += int(waited // STARVE_STEP_S)
    return score


def sort_specs(rows, now=None):
    """3.4 的排序分；同分先来先上，再按名字稳定。"""
    rows = list(rows)
    now = time.time() if now is None else now
    for r in rows:
        r["score"] = score_spec(r, rows, now)
    return sorted(rows, key=lambda x: (-x.get("score", 0), x.get("mtime", 0), x.get("name", "")))


def width_counts(spec):
    if (spec or {}).get("role") in ("审查", "验收"):
        return False
    return (spec or {}).get("type", "主活") not in WIDTH_EXEMPT_TYPES


def _recent_first_pass(path, sample=10):
    """最近 sample 个分支的第一次非环境失败验收记录：返回 [(branch, verdict), ...]。"""
    first, order = {}, []
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.readlines()
    except OSError:
        lines = []
    for line in lines:
        cols = line.rstrip("\n").split("\t")
        if len(cols) < 5:
            continue
        branch, verdict = cols[2], cols[4]
        envfail = len(cols) > 5 and cols[5] == "环境失败"
        if not branch or envfail or branch in first:
            continue
        first[branch] = verdict
        order.append(branch)
    chosen = order[-sample:]
    return [(b, first.get(b, "")) for b in chosen]


def acceptance_first_pass(path, sample=10, minimum=3):
    """最近 sample 件的单件验收一次过几件。按分支分组，第一件非环境失败的结论算第一次；样本少于 minimum 不触发提醒。"""
    rows = _recent_first_pass(path, sample=sample)
    total = len(rows)
    passed = sum(1 for _b, v in rows if v == "VERIFIED")
    return passed, total, total >= minimum and passed * 10 < total * 3


def quality_signal(path, sample=10):
    """验收一次过质量信号：只做强反思叫醒与唤醒园丁，绝不限制并发宽度。
    - level="garden"：样本 >= 5 且一次过 < 20%（唤醒园丁查反复返工并补规范/硬拦截）
    - level="warn"：样本 >= 3 且一次过 < 30%（叫醒主控实查失败任务书与自验质量）
    - level=""：正常或样本不足
    """
    rows = _recent_first_pass(path, sample=sample)
    total = len(rows)
    passed = sum(1 for _b, v in rows if v == "VERIFIED")
    failed = ["{}({})".format(b, v or "未过") for b, v in rows if v != "VERIFIED"][-6:]
    warn = total >= 3 and passed * 10 < total * 3
    if total >= 5 and passed * 5 < total:
        why = "最近 {} 件单件验收一次过 {}/{}（低于 20%）：不限宽，必查失败任务书并唤醒园丁（fac sweep）补规范/提质量闸".format(total, passed, total)
        return {"passed": passed, "total": total, "level": "garden", "why": why, "failed": failed}
    if warn:
        why = "最近 {} 件单件验收一次过 {}/{}（低于 30%）：不限宽，必查失败任务书的实查、判据、材料与自验命令".format(total, passed, total)
        return {"passed": passed, "total": total, "level": "warn", "why": why, "failed": failed}
    return {"passed": passed, "total": total, "level": "", "why": "", "failed": []}


def seat_total(env=None):
    """全厂工位上限。默认不设人为工位上限（返回 None），交由 placing 按各机真实 CPU/内存与保留阈值、以及单账号 FAC_CAP_* 动态放行；仅当显式设 FAC_SEATS>=1 时启用。"""
    env = os.environ if env is None else env
    raw = (env.get("FAC_SEATS") or "").strip().lower()
    if not raw or raw in ("0", "off", "no", "none", "unlimited"):
        return None
    try:
        n = int(float(raw))
        return n if n >= 1 else None
    except ValueError:
        return None


def _read_lines(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().splitlines()
    except OSError:
        return []


def project_weights(project):
    """调度室登记的份额：没写的按 1；当前项目没登记也照 1 参加，单独跑泵时也有份。"""
    home = fac_home()
    names = set()
    for line in _read_lines(os.path.join(home, "dispatch", "projects")):
        line = line.strip()
        if line:
            names.add(os.path.basename(os.path.normpath(line)))
    if project:
        names.add(project)
    weights = {n: 1.0 for n in names}
    for line in _read_lines(os.path.join(home, "shares")):
        parts = line.split()
        if len(parts) >= 2 and parts[0] in weights:
            try:
                if float(parts[1]) > 0:
                    weights[parts[0]] = float(parts[1])
            except ValueError:
                pass
    return weights


def project_positions(project, active_projects=None, env=None):
    """仅当显式设了 FAC_SEATS 时按份额与闲位算本项目可用位；未设时返回 None（不按工位数人为限速）。"""
    total = seat_total(env)
    if total is None:
        return None
    weights = project_weights(project)
    tw = sum(weights.values()) or 1.0
    share = weights.get(project, 1.0) / tw
    guaranteed = max(1, int(math.ceil(total * 0.75 * share)))
    active_projects = active_projects or {}
    mine_active = int(active_projects.get(project, 0) or 0)
    other_active = sum(int(v or 0) for n, v in active_projects.items() if n != project)
    total_allowed = max(guaranteed, total - other_active)
    return max(0, total_allowed - mine_active)


def width_decision(active_specs, queued_specs, control_count, accepts_path, cap=None, project="", active_projects=None):
    """这一轮能放几件计宽的新件。默认不设全厂工位、单项目件数或主控积压硬刹车，只做地盘不重叠筛选，真正放不放由 placing 按机器真实资源与保留阈值把关。"""
    cap = width_cap() if cap is None else cap
    active_specs = list(active_specs or [])
    queued_specs = list(queued_specs or [])
    active_count = sum(1 for x in active_specs if width_counts(x))
    active_terr = []
    for x in active_specs:
        active_terr.extend(x.get("territory") or [])
    nonoverlap = []
    chosen_terr = []
    for spec in queued_specs:
        if not width_counts(spec):
            continue
        terr = list(spec.get("territory") or [])
        if terr and (territory_overlap(terr, active_terr) or territory_overlap(terr, chosen_terr)):
            continue
        nonoverlap.append(spec.get("name", ""))
        chosen_terr.extend(terr)
    qsig = quality_signal(accepts_path)
    passed, total = qsig["passed"], qsig["total"]
    limit = len(nonoverlap)
    if cap is not None and cap > 0:
        cap_left = max(0, cap - active_count)
        limit = min(limit, cap_left, cap)
    positions = project_positions(project, active_projects) if project else None
    if positions is not None:
        limit = min(limit, positions)
    return {"limit": limit, "cap": cap, "active": active_count, "nonoverlap": len(nonoverlap), "positions": positions, "why": "",
            "accept_passed": passed, "accept_total": total, "quality_level": qsig["level"], "quality_why": qsig["why"], "quality_failed": qsig["failed"]}


QUALITY_WAKE_REASONS = {"质量提醒", "唤醒园丁"}


def control_waiting_count(ready_jobs, suspended, events):
    keys = set(ready_jobs or ()) | set((suspended or {}).keys())
    for ev in events or []:
        if ev.get("reason") in QUALITY_WAKE_REASONS:
            continue
        if ev.get("job"):
            keys.add(ev["job"])
    keys.discard("")
    return len(keys)


def criteria_count(text):
    on, count, found = False, 0, False
    for line in (text or "").splitlines():
        if re.match(r"^#{1,4}\s*(判据|完成条件)\s*$", line.strip()):
            on, found = True, True
            continue
        if on and re.match(r"^#{1,4}\s+", line.strip()):
            break
        if on and re.match(r"^\s*(?:[-*+]|\d+[.、])\s*\S", line):
            count += 1
    return count, found


def inspect_rows(rows):
    """fac split 的队列检查：太大、太碎、地盘重叠、缺判据，逐件说。"""
    rows = sorted(list(rows), key=lambda x: x.get("name", ""))
    notes = {r.get("name", ""): [] for r in rows}
    small = []
    for r in rows:
        name = r.get("name", "")
        emin, elines = r.get("estimate_minutes"), r.get("estimate_lines")
        if emin is not None and emin > MAX_AUTHOR_ESTIMATE:
            notes[name].append("太大：预估 {:g} 分超过 {:g}，先派开路活".format(emin, MAX_AUTHOR_ESTIMATE))
        cc, found = criteria_count(r.get("text", ""))
        if not found or cc == 0:
            notes[name].append("缺判据：没有“## 判据”或里面没有条目")
        elif cc > 7:
            notes[name].append("太大：完成条件 {} 条超过 7".format(cc))
        elif cc < 2:
            notes[name].append("太碎线索：完成条件只有 {} 条".format(cc))
        terr = list(r.get("territory") or [])
        if len(top_levels(terr)) > 3:
            notes[name].append("太大：地盘跨 {} 个顶层目录".format(len(top_levels(terr))))
        if (emin is not None and emin < 10) or (elines is not None and elines < 50):
            small.append(r)
    for i, a in enumerate(rows):
        for b in rows[i + 1:]:
            if territory_overlap(a.get("territory"), b.get("territory")):
                notes[a.get("name", "")].append("地盘重叠：{}".format(b.get("name", "")))
                notes[b.get("name", "")].append("地盘重叠：{}".format(a.get("name", "")))
    for i, a in enumerate(small):
        for b in small[i + 1:]:
            if a is b or not territory_overlap(a.get("territory"), b.get("territory")):
                continue
            notes[a.get("name", "")].append("太碎：和同地盘的小件 {} 并成一个修包".format(b.get("name", "")))
            notes[b.get("name", "")].append("太碎：和同地盘的小件 {} 并成一个修包".format(a.get("name", "")))
    return ["{}：{}".format(name, "；".join(dict.fromkeys(xs))) for name, xs in notes.items() if xs]


def types_text():
    lines = ["类型表（FAC_FLOW=off 回旧做法；默认不设全厂工位与单项目件数硬上限，显式设 FAC_WIDTH / FAC_SEATS 时按需加帽）", "",
             "| 类型 | 时限上限 | 缺省资源 | 工人配比 | 单件的闸 | 进批次吗 |", "|---|---|---|---|---|---|"]
    for name in TYPE_ORDER:
        x = TYPE_TABLE[name]
        lines.append("| {} | {} 分 | {} | {} | {} | {} |".format(name, x["minutes"], x["resource"] or "按需/同原件", x["mix"], x["gates"], x["batch"]))
    lines += ["", "排序分 = 类型底分（返工/批次闸 5，单件验收 4，开路 3，主活/小修包 2，其余 1）+ 急 3 + 挡着别人几件（至多 3）+ 每等 30 分钟 1。",
              "放行原则：地盘不重叠、机器扣完保留阈值后资源够用、未触账号并发上限即持续并行；不因积压或低一次过限速，只在阻塞时提醒，验收一次过偏低发质量提醒或自动唤醒园丁。"]
    return "\n".join(lines) + "\n"


def split_guide():
    return """拆活七步：
1 列结果：一条一个用户看得出的结果，不按模块拆。
2 画地盘：查代码写目录或通配，不列到函数。
3 找共用：共用接口/表/配置先派开路活，只合骨架和约定测试。
4 分波：地盘不重叠、互不依赖的同波；重叠写依赖。
5 并行放行：默认不限单项目件数与全厂工位（显式设 FAC_WIDTH / FAC_SEATS 时按需加帽），只要地盘不重叠且机器扣完保留阈值够用就立刻并行派发。
6 写任务书：结果和判据、地盘、共用接口、不做；加类型、预估、风险。
7 整波入队：下一波也写入并标依赖，队列深度不低于空位。
尺度线：一件工人 20～45 分钟、150～400 行、不超过 12 个文件。
太大：预估 >60 分、判据 >7 条、地盘跨 >3 个顶层目录；先派开路活，泵拒收 >60 分的作者活。
太大（开工后）：七成时限已 >800 行或 >20 文件；同一件第 2 次超时，不许原样重派。
太碎：预估 <10 分或 <50 行，且同地盘还有小件，并成一个修包（最多 5 条）；判据 <2 条且用户看不出变化也并。
估不准：实际/预估连续 5 件 >1.5 或 <0.5，调估法。
放行策略：不因积压或低一次过刹新活、不发积压提醒，工厂阻塞才提醒；单件验收一次过偏低发质量提醒，持续低于 20% 自动唤醒园丁补规范。
不该并行：项目第一件和骨架、共用接口未合、地盘重叠、主线红、难回头决定未过方案审。
"""


def split_skill_file(root):
    """单项目拆活 skill：.agents 优先，没有再回退 .claude；最多取一份，匹配项目名优先。"""
    root = os.path.abspath(root)
    escaped_root = glob.escape(root)
    project = os.path.basename(root)
    for base in (os.path.join(".agents", "skills"), os.path.join(".claude", "skills")):
        exact = os.path.join(root, base, "split-" + project, "SKILL.md")
        if os.path.isfile(exact):
            return exact
        for p in sorted(glob.glob(os.path.join(escaped_root, base, "split-*", "SKILL.md"))):
            if os.path.isfile(p):
                return p
    return ""


def split_skill_max_bytes():
    try:
        n = int(os.environ.get("FAC_SPLIT_SKILL_MAX_B", "4096"))
        return n if n >= 0 else 4096
    except ValueError:
        return 4096


def print_split_skill_note(root):
    """fac split 末尾的单项目拆活要点：没有就指模板，有就按字节数提醒别长成散文墙。"""
    path = split_skill_file(root)
    if not path:
        print("还没有单项目拆活 skill，可从 assets/examples/split-skill.md 建到 .agents/skills/split-<项目名>/SKILL.md，并在 .claude/skills/ 建相对软链")
        return
    rel = os.path.relpath(path, os.path.abspath(root)).replace(os.sep, "/")
    print("本项目拆活要点（来自 `{}`）".format(rel))
    limit = split_skill_max_bytes()
    try:
        size = os.path.getsize(path)
    except OSError:
        size = 0
    if size > limit:
        print("【提醒】项目拆活 skill 已超 4 KB，请先把能机械判定的条目升成 `.factory/brief-check.sh` 硬拦截脚本，再精简散文")
        if limit != 4096:
            print("当前上限 {} 字节（FAC_SPLIT_SKILL_MAX_B 可改）".format(limit))
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read().strip()
    except OSError as e:
        print("（读不到 {}：{}）".format(rel, e))
        return
    if size > limit and len(text) > 2000:
        text = text[:2000].rstrip() + "\n……（后略，先精简）"
    if text:
        print(text)


def cmd_types():
    sys.stdout.write(types_text())
    return 0


def _pump_parse_brief(path):
    """按需导入 pump 复用任务书解析（函数体内导入，避开 pump↔flow 顶层循环导入）；导入不了返回 None。"""
    if not path:
        return None
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        import pump
        return pump.parse_brief(path)
    except Exception:
        return None


def _dag_header_errors(spec):
    """pump.parse_brief 报出的任务书头部错误；未知引擎这类跟 DAG 校验无关的环境项不算。"""
    out = []
    for e in spec.get("errors") or []:
        s = str(e)
        if "引擎写错" in s:
            continue
        out.append(s)
    return out


def _dag_role_of(path):
    """任务书头部角色：优先走 pump.parse_brief，导入不了时退回轻量读取。"""
    spec = _pump_parse_brief(path)
    if spec is not None:
        return (spec.get("role") or "").strip()
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f.read().splitlines()[:80]:
                if not line.strip() or line.lstrip().startswith("#"):
                    break
                m = re.match(r"^角色：(.*)$", line)
                if m:
                    return (m.group(1).split() or [""])[0]
    except OSError:
        pass
    return ""


def _parse_dag_brief(name, path):
    """读任务书头部，给 DAG/热点分析用：依赖、地盘、预估、类型。缺省按类型表给时长。
    仓库内一律走 pump.parse_brief（和泵、入队同一口径）；没有 pump 时才用本地兜底。"""
    spec = _pump_parse_brief(path) if path else None
    if spec is not None:
        deps = [x for x in (spec.get("deps") or []) if x]
        dep_errors = [x for x in deps if re.search(r"[、，；;]", x)]
        role = spec.get("role") or ""
        terr = list(spec.get("territory") or [])
        typ = spec.get("type") or "主活"
        type_written = bool(spec.get("type_written"))
        est = spec.get("estimate_minutes")
        minutes = float(est) if est is not None else float(type_info(typ).get("minutes", 60))
        return {"name": name, "role": role, "type": typ, "type_written": type_written,
                "estimate_minutes": est, "minutes": minutes, "deps": deps, "dep_errors": dep_errors,
                "territory": terr, "brief": path or "", "header_errors": _dag_header_errors(spec)}
    text = ""
    if path:
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            text = ""
    vals = {}
    for line in text.splitlines()[:80]:
        if not line.strip() or line.lstrip().startswith("#"):
            break
        m = re.match(r"^([^：:]+)：(.*)$", line)
        if not m:
            continue
        key = m.group(1).strip()
        if key in ("依赖", "地盘", "预估", "类型", "角色"):
            vals.setdefault(key, m.group(2).strip())
    raw_deps = vals.get("依赖", "")
    deps = [x for x in re.split(r"[,\s]+", raw_deps) if x]
    dep_errors = [x for x in deps if re.search(r"[、，；;]", x)]
    terr = split_territory(vals.get("地盘", ""))
    typ, type_written = "主活", False
    if "类型" in vals:
        t = re.split(r"[\s。，,；;（(]", vals["类型"])[0] if vals["类型"] else ""
        if t:
            type_written = True
            typ = t if t in TYPE_TABLE else "主活"
    est = None
    if "预估" in vals:
        minutes, _lines, why = parse_estimate(vals["预估"])
        if not why and minutes is not None:
            est = minutes
    minutes = float(est) if est is not None else float(type_info(typ).get("minutes", 60))
    role = (vals.get("角色", "").split() or [""])[0]
    return {"name": name, "role": role, "type": typ, "type_written": type_written,
            "estimate_minutes": est, "minutes": minutes, "deps": deps, "dep_errors": dep_errors,
            "territory": terr, "brief": path or "", "header_errors": []}


def _scan_dag_dir(path):
    out = []
    if not path or not os.path.isdir(path):
        return out
    try:
        names = sorted(os.listdir(path))
    except OSError:
        return out
    root_brief = os.path.join(path, "brief.md")
    has_root_brief = os.path.isfile(root_brief)
    if has_root_brief:
        out.append((os.path.basename(os.path.abspath(path)), root_brief))
    for n in names:
        full = os.path.join(path, n)
        if os.path.isdir(full):
            b = os.path.join(full, "brief.md")
            if os.path.isfile(b):
                out.append((n, b))
        elif os.path.isfile(full) and n.endswith(".md"):
            if has_root_brief and n == "brief.md":
                continue
            out.append((n[:-3], full))
    return out


def _scan_dag_default(root):
    out = []
    qdir = os.path.join(root, ".factory", "queue")
    if os.path.isdir(qdir):
        try:
            names = sorted(os.listdir(qdir))
        except OSError:
            names = []
        for n in names:
            b = os.path.join(qdir, n, "brief.md")
            if os.path.isfile(b):   # 和 pump.scan_queue 同一口径：只认 <活名>/brief.md，不把空目录或顶层散文件当任务
                out.append((n, b))
    inflight = {}
    stpath = os.path.join(root, ".factory", "pump", "state.json")
    try:
        with open(stpath, encoding="utf-8") as f:
            st = json.load(f)
        if isinstance(st, dict) and isinstance(st.get("inflight"), dict):
            inflight = st["inflight"]
    except (OSError, ValueError):
        inflight = {}
    seen = {n for n, _b in out}
    for job in sorted(inflight):
        if job in seen:
            continue
        info = inflight.get(job)
        if isinstance(info, dict) and info.get("kind") == "ci":
            continue
        cands = [os.path.join(root, "_tmp", "factory", job, "brief.md"),
                 os.path.join(root, ".factory", "queue", job, "brief.md")]
        if isinstance(info, dict):
            bp = info.get("brief")
            if isinstance(bp, str) and bp:
                cands.append(bp if os.path.isabs(bp) else os.path.join(root, bp))
        found = ""
        for c in cands:
            if os.path.isfile(c):
                found = c
                break
        if not found:
            continue
        if _dag_role_of(found) in ("审查", "验收", "走查"):
            continue   # 检查类角色按任务书里的角色排除，不凭活名后缀误杀作者活
        out.append((job, found))
    return out


def _collect_dag_jobs(root, scan_dir=None):
    pairs = _scan_dag_dir(scan_dir) if scan_dir is not None else _scan_dag_default(root)
    jobs, seen = [], set()
    for name, path in pairs:
        if not name or name in seen:
            continue
        seen.add(name)
        jobs.append(_parse_dag_brief(name, path))
    jobs.sort(key=lambda x: x["name"])
    return jobs


def _canon_cycle(seq):
    if not seq:
        return seq
    i = min(range(len(seq)), key=lambda k: seq[k])
    return tuple(seq[i:] + seq[:i])


def _find_cycles(jobs):
    by = {j["name"]: j for j in jobs}
    names = sorted(by)
    nameset = set(names)
    adj = {n: sorted(set(d for d in (by[n].get("deps") or []) if d in nameset)) for n in names}
    cycles, seen = [], set()
    for start in names:
        path, on = [start], {start}

        def dfs(node):
            for nxt in adj.get(node, []):
                if nxt in on:
                    if nxt == start:
                        key = _canon_cycle(tuple(path))
                        if key not in seen:
                            seen.add(key)
                            cycles.append(" -> ".join(list(key) + [key[0]]))
                else:
                    on.add(nxt)
                    path.append(nxt)
                    dfs(nxt)
                    path.pop()
                    on.remove(nxt)

        dfs(start)
    return sorted(cycles)


def _hotspot_label(a, b):
    a, b = _norm(a), _norm(b)
    if a == b:
        return a
    ag, bg = _has_glob(a), _has_glob(b)
    if not ag and bg:
        return a
    if ag and not bg:
        return b
    if not ag and not bg:
        aa, bb = a.split("/"), b.split("/")
        common = []
        for x, y in zip(aa, bb):
            if x != y:
                break
            common.append(x)
        return "/".join(common) if common else a
    sa, sb = _static(a), _static(b)
    if sa and sb:
        if sa.startswith(sb):
            return sb
        if sb.startswith(sa):
            return sa
    return a if len(sa) >= len(sb) else b


def _transitive_deps(name, deps):
    out, stack = set(), list(deps.get(name) or ())
    while stack:
        d = stack.pop()
        if d in out:
            continue
        out.add(d)
        stack.extend(deps.get(d) or ())
    return out


def _find_hotspots(jobs):
    by = {j["name"]: j for j in jobs}
    names = sorted(by)
    dep_map = {n: [d for d in (by[n].get("deps") or []) if d in by] for n in names}
    ancestors = {n: _transitive_deps(n, dep_map) for n in names}
    acc = {}
    for i, a in enumerate(names):
        ja = by[a]
        for b in names[i + 1:]:
            jb = by[b]
            if b in ancestors.get(a, ()) or a in ancestors.get(b, ()):
                continue
            ta, tb = ja.get("territory") or [], jb.get("territory") or []
            if not territory_overlap(ta, tb):
                continue
            for pa in ta:
                for pb in tb:
                    if patterns_overlap(pa, pb):
                        label = _hotspot_label(pa, pb)
                        if label:
                            acc.setdefault(label, set()).update([a, b])
    out = []
    for label, names_set in acc.items():
        if len(names_set) < 2:
            continue
        job_names = sorted(names_set)
        out.append({"file": label, "pattern": label, "path": label, "count": len(job_names),
                    "jobs": job_names, "tasks": list(job_names)})
    out.sort(key=lambda x: (-x["count"], x["file"]))
    return out


def _num(v):
    try:
        f = float(v)
    except (TypeError, ValueError):
        return 0
    if abs(f - round(f)) < 1e-9:
        return int(round(f))
    return round(f, 2)


def _schedule_jobs(jobs):
    by = {j["name"]: j for j in jobs}
    names = sorted(by)
    nameset = set(names)
    deps = {n: sorted(set(d for d in (by[n].get("deps") or []) if d in nameset)) for n in names}
    remaining = set(names)
    waves, wave_of, wave_plan = [], {}, []
    while remaining:
        ready = [n for n in names if n in remaining and all(d not in remaining for d in deps[n])]
        if not ready:
            break
        chosen, chosen_terr = [], []
        for n in ready:
            terr = by[n].get("territory") or []
            if territory_overlap(terr, chosen_terr):
                continue
            chosen.append(n)
            chosen_terr.extend(terr)
        if not chosen:
            chosen = [ready[0]]
        wno = len(waves) + 1
        for n in chosen:
            wave_of[n] = wno
            remaining.discard(n)
        waves.append(chosen)
        wave_plan.append({"wave": wno, "jobs": chosen,
                          "minutes": _num(max(float(by[n].get("minutes") or 0) for n in chosen))})
    end = {}
    scheduled = [n for n in names if n in wave_of]
    for n in sorted(scheduled, key=lambda x: (wave_of[x], x)):
        pred_cp = 0.0
        for d in deps[n]:
            if end.get(d, 0.0) > pred_cp:
                pred_cp = end[d]
        for other in scheduled:
            if other == n or wave_of[other] >= wave_of[n]:
                continue
            if territory_overlap(by[n].get("territory"), by[other].get("territory")):
                if end.get(other, 0.0) > pred_cp:
                    pred_cp = end[other]
        end[n] = pred_cp + float(by[n].get("minutes") or 0)
    cp = max(end.values()) if end else 0.0
    total = sum(float(j.get("minutes") or 0) for j in jobs)
    max_width = max((len(w) for w in waves), default=0)
    wave_count = len(waves)
    speedup = (float(len(jobs)) / wave_count) if wave_count else 0.0
    return {"waves": wave_count, "wave_plan": wave_plan, "wave_of": wave_of,
            "max_width": max_width, "critical_path_min": cp, "total_min": total,
            "speedup": speedup, "scheduled": len(scheduled)}


def _pattern_matches_hotspot(p, h):
    p, h = _norm(p), _norm(h)
    if not p or not h:
        return False
    if p == h:
        return True
    if _has_glob(p) and _glob_covers(p, h):
        return True
    if _has_glob(h) and _glob_covers(h, p):
        return True
    if not _has_glob(p) and not _has_glob(h):
        return p.startswith(h + "/") or h.startswith(p + "/")
    return False


def _build_suggestions(jobs, hotspots, base):
    out = []
    for h in hotspots[:3]:
        label = h["file"]
        modified, affected = [], []
        for j in jobs:
            kept, removed = [], False
            for p in j.get("territory") or []:
                if _pattern_matches_hotspot(p, label):
                    removed = True
                else:
                    kept.append(p)
            nj = dict(j)
            nj["territory"] = kept
            modified.append(nj)
            if removed:
                affected.append(j["name"])
        deps_on = sorted(affected) if affected else list(h["jobs"])
        thin = {"name": "thin:" + label, "role": "作者", "type": "主活", "minutes": 10.0,
                "estimate_minutes": 10.0, "deps": deps_on, "territory": [label], "thin": True}
        after = _schedule_jobs(modified + [thin])
        before_cp = float(base["critical_path_min"])
        after_cp = float(after["critical_path_min"])
        saved = before_cp - after_cp
        if saved <= 1e-9:
            continue
        pct = int(round(saved * 100.0 / before_cp)) if before_cp > 0 else 0
        if pct <= 0:
            pct = 1
        fw, tw = base["waves"], after["waves"]
        fmin, tmin, smin = _num(before_cp), _num(after_cp), _num(saved)
        text = "剥离 `{}` 为薄接线，可从 {} 波 {} 分缩为 {} 波 {} 分，提速 {}%（省 {} 分）".format(
            label, fw, fmin, tw, tmin, pct, smin)
        out.append({"file": label, "pattern": label, "hotspot": label,
                    "from_waves": fw, "to_waves": tw, "from_min": fmin, "to_min": tmin,
                    "saved_min": smin, "saved_minutes": smin, "pct": pct, "percent": pct,
                    "speedup_pct": pct, "text": text})
    return out


def _dag_read_lines(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read().splitlines()
    except OSError:
        return []


def _dag_existing_job_names(root):
    """泵认为“已经有的活”：队列里的任务书（只认 <名>/brief.md，同 pump.scan_queue）、在跑任务、待合并和已合记录（和 pump.py 口径一致）。"""
    names = set()
    qdir = os.path.join(root, ".factory", "queue")
    try:
        entries = os.listdir(qdir)
    except OSError:
        entries = []
    for n in entries:
        if os.path.isfile(os.path.join(qdir, n, "brief.md")):
            names.add(n)
    for line in _dag_read_lines(os.path.join(qdir, "ready.tsv")):
        parts = line.split("\t")
        if len(parts) >= 2 and parts[1]:
            names.add(parts[1])
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as f:
            st = json.load(f)
        if isinstance(st, dict) and isinstance(st.get("inflight"), dict):
            names.update(str(k) for k in st["inflight"])
    except (OSError, ValueError):
        pass
    for line in _dag_read_lines(os.path.join(root, "_tmp", "factory", "landed.tsv")):
        parts = line.split("\t")
        if len(parts) >= 3:
            key = parts[2]
            names.add(key)
            if key.startswith("factory-"):
                names.add(key[len("factory-"):])
    return names


def _find_missing_deps(root, jobs):
    """依赖存在性：和 pump.py 的 dependency_known/landed 判定一致，找不到就记进 missing_deps。
    队列里只认 <依赖>/brief.md（同 pump.scan_queue），空目录和顶层散文件不算已有队列任务。"""
    known = _dag_existing_job_names(root)
    known.update(j["name"] for j in jobs)
    qdir = os.path.join(root, ".factory", "queue")
    fdir = os.path.join(root, "_tmp", "factory")
    missing, seen = [], set()
    for j in jobs:
        for dep in j.get("deps") or []:
            if not dep or dep in known:
                continue
            if os.path.isfile(os.path.join(qdir, dep, "brief.md")):
                continue
            if os.path.isdir(os.path.join(fdir, dep)):
                continue
            key = (j["name"], dep)
            if key in seen:
                continue
            seen.add(key)
            missing.append({"job": j["name"], "dep": dep})
    missing.sort(key=lambda x: (x["job"], x["dep"]))
    return missing


def _normalize_specs(specs):
    out = []
    if isinstance(specs, dict):
        for k, v in (specs or {}).items():
            s = dict(v or {}) if isinstance(v, dict) else {}
            s.setdefault("job", k)
            s.setdefault("name", k)
            out.append(s)
        return out
    for s in (specs or []):
        if isinstance(s, dict):
            d = dict(s)
            if "job" not in d and "name" in d:
                d["job"] = d["name"]
            if "name" not in d and "job" in d:
                d["name"] = d["job"]
            out.append(d)
        elif isinstance(s, str):
            out.append({"job": s, "name": s, "territory": [], "deps": []})
    return out


def _spec_job(s):
    return str((s or {}).get("job") or (s or {}).get("name") or "").strip()


def _spec_territory(s):
    return list((s or {}).get("territory") or (s or {}).get("scopes") or [])


def _spec_deps(s):
    return [str(x) for x in ((s or {}).get("deps") or (s or {}).get("dependencies") or []) if str(x).strip()]


def _off_cg(v):
    return (v or "").strip().lower() in ("off", "0", "no", "false")


def _cg_env(env):
    return os.environ if env is None else env


def _cg_timeout(env, timeout_s):
    """图谱总预算（秒）：调用方给的优先，其次 FAC_CODEGRAPH_TIMEOUT_S，都没有就 3.0；解析不了或不大于 0 也回 3.0。"""
    raw = timeout_s if timeout_s is not None else (_cg_env(env).get("FAC_CODEGRAPH_TIMEOUT_S") or "").strip()
    try:
        sec = float(raw)
    except (TypeError, ValueError):
        return 3.0
    return sec if sec > 0 else 3.0


def _cg_depth(depth):
    """跳数只认调用方显式给的，没给就是 1：这里只报直接调用边，不读 FAC_CODEGRAPH_DEPTH（那是入边扩面用的 2 跳）。"""
    try:
        return max(1, int(depth)) if depth is not None else 1
    except (TypeError, ValueError):
        return 1


def _cg_auto_init(root, env, mod):
    """自动建索引统一问 codegraph.should_auto_init：项目明写 on/1/yes/true 才开，明写 off/0/false/no 关；没写、空串或 auto 跟本机全局授权走
    （<FAC_HOME>/codegraph-configured 有效才开，没授权的机器仍是关）。图谱模块还没这个函数（替身、旧版）或问的时候出错，退回只认显式的 on/1/yes/true。"""
    def explicit():
        return (_cg_env(env).get("FAC_CODEGRAPH_AUTO_INIT") or "").strip().lower() in ("on", "1", "yes", "true")
    try:
        if hasattr(mod, "should_auto_init"):
            return mod.should_auto_init(root, env=env) is True
    except Exception:
        pass
    return explicit()


_CG_LOC_RE = re.compile(r"^(?P<path>\S+?)(?::(?P<line>\d+))?(?::(?P<sym>[\w$.:#<>-]+))?(?: +(?P<tail>\S+))?$")
_CG_SYM_RE = re.compile(r"^[A-Za-z_~$][\w$.:#<>-]*$")
_CG_DRIVE_RE = re.compile(r"^[A-Za-z]:[\\/]")


def _cg_endpoint(x, root):
    """图谱里的一个位置 -> (仓库相对 POSIX 路径, 符号名)，行号丢掉。写法照 codegraph_brief._endpoint 的思路：字符串认「路径:行 符号」「路径:行:符号」
    「路径::符号」「路径」，字典认 path/file + symbol/name。绝对路径落在 root 里才折成相对；出了根、带盘符、带 ~ 的不要。"""
    if isinstance(x, dict):
        path = next((x[k] for k in ("path", "file", "filename") if isinstance(x.get(k), str) and x.get(k).strip()), "")
        sym = next((str(x[k]) for k in ("symbol", "name", "function", "node") if x.get(k) not in (None, "")), "")
    else:
        raw = str(x or "").strip()
        if "/" not in raw and _CG_SYM_RE.match(raw):
            return "", raw   # 不带斜杠的单个名字是符号，不是文件
        m = _CG_LOC_RE.match(raw)
        if not m:
            return "", ""
        path, sym = m.group("path"), (m.group("sym") or m.group("tail") or "").lstrip(":")   # 「路径::符号」里符号前多一个冒号
    path = path.strip().replace("\\", "/")
    try:
        if os.path.isabs(path):
            path = os.path.relpath(os.path.realpath(path), os.path.realpath(root)) if root else ""
        else:
            path = os.path.normpath(path)
    except (OSError, ValueError):
        path = ""
    path = path.replace("\\", "/")
    if path in (".", "..") or path.startswith("../") or path.startswith("~") or _CG_DRIVE_RE.match(path) or any(c in path for c in " \"'`;"):
        path = ""
    return path, sym if _CG_SYM_RE.match(sym) else ""


def _cg_edges(res, root):
    """impact 结果里的直接调用边 -> [(起点文件, 终点文件, 符号)]。只认 edges/call_edges：字符串按「甲 -> 乙」拆（多段链取相邻两段），
    字典认 caller/source/from + callee/target/to。nodes、callers 这些只带一头的不拿来凑边。"""
    out = []
    for key in ("edges", "call_edges"):
        items = res.get(key)
        for item in (items if isinstance(items, list) else []):
            if isinstance(item, str):
                hops = [p.strip() for p in item.split("->") if p.strip()]
            elif isinstance(item, dict):
                l = next((item[k] for k in ("caller", "source", "from") if item.get(k)), "")
                r = next((item[k] for k in ("callee", "target", "to") if item.get(k)), "")
                hops = [l, r] if l and r else []
            else:
                hops = []
            for left, right in zip(hops, hops[1:]):
                f, fsym = _cg_endpoint(left, root)
                t, tsym = _cg_endpoint(right, root)
                if f and t:
                    out.append((f, t, tsym or fsym))
    return out


def _cg_graph(st):
    """图谱信封 -> {"provider", "fresh", "complete", "degraded_reason"}。原因原样留着：codegraph_brief.graph_meta 会把长得像「键=值」的
    原因（FAC_CODEGRAPH=off）当成环境变量赋值抹成空串，这里要的恰恰是真实原因；只压掉控制字符。"""
    st = st if isinstance(st, dict) else {}
    reason = "".join(c if c.isprintable() else " " for c in str(st.get("degraded_reason") or "")).strip()
    return {"provider": (str(st.get("provider") or "").strip().lower() or "none"), "fresh": st.get("fresh") is True,
            "complete": st.get("complete") is True, "degraded_reason": reason}


def _cg_in(path, territory):
    """文件在不在地盘里：和地盘重叠判定同一个口径。"""
    return any(patterns_overlap(path, pat) for pat in territory or [])


def _cg_pairs(specs):
    """要查符号耦合的任务对：没有直接依赖、地盘不重叠、两边都写了地盘。"""
    deps = {}
    for s in specs:
        deps.setdefault(_spec_job(s), set()).update(_spec_deps(s))
    out = []
    for i in range(len(specs)):
        for j in range(i + 1, len(specs)):
            a, b = specs[i], specs[j]
            ja, jb = _spec_job(a), _spec_job(b)
            ta, tb = _spec_territory(a), _spec_territory(b)
            if not ja or not jb or ja == jb or not ta or not tb:
                continue
            if ja in deps.get(jb, ()) or jb in deps.get(ja, ()) or territory_overlap(ta, tb):
                continue
            out.append((a, b))
    return out


def symbol_coupling_probe(root, specs, *, env=None, timeout_s=None, depth=None):
    """并行拆活的隐性符号耦合探测：返回 {"warnings": [...], "graph": {provider, fresh, complete, degraded_reason}}。
    没依赖、地盘不重叠的任务对，每个唯一地盘集只查一次 codegraph.impact，只认 1 跳直接调用边（起点在甲地盘、终点在乙地盘，两个方向都算）。
    status、ensure、impact 合用一份总预算（默认 3.0 秒，FAC_CODEGRAPH_TIMEOUT_S 可覆盖）；没探成的原因写进 graph["degraded_reason"]，调用方不许说成「无」。"""
    no_graph = {"provider": "none", "fresh": False, "complete": False, "degraded_reason": ""}
    env, root = _cg_env(env), os.path.abspath(root)

    def done(warnings, graph):
        return {"warnings": warnings, "graph": graph}

    if _off_cg(env.get("FAC_CODEGRAPH", "auto")):
        return done([], dict(no_graph, degraded_reason="FAC_CODEGRAPH=off"))
    deadline = time.monotonic() + _cg_timeout(env, timeout_s)
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        import codegraph
    except Exception as exc:
        return done([], dict(no_graph, degraded_reason="codegraph 不可用：" + type(exc).__name__))
    try:
        st = codegraph.status(root, wt=root, timeout_s=deadline - time.monotonic(), env=env)
    except Exception as exc:
        return done([], dict(no_graph, degraded_reason="codegraph status 抛异常：" + type(exc).__name__))
    graph = _cg_graph(st)
    if not isinstance(st, dict) or st.get("ok") is False or graph["provider"] == "none":
        return done([], dict(graph, provider="none", fresh=False, complete=False,
                             degraded_reason=graph["degraded_reason"] or "无可用代码图谱后端"))
    specs = _normalize_specs(specs)
    pairs = _cg_pairs(specs)
    if not pairs:
        return done([], graph)
    members = {id(s) for p in pairs for s in p}
    groups = []
    for s in specs:
        terr = tuple(_spec_territory(s))
        if id(s) in members and terr and terr not in groups:
            groups.append(terr)
    try:   # 同步索引只是尽力而为：成不成，看下面 impact 查不查得到
        if hasattr(codegraph, "ensure_worktree_index"):
            codegraph.ensure_worktree_index(root, root, timeout_s=deadline - time.monotonic(), auto_init=_cg_auto_init(root, env, codegraph), env=env)
    except Exception:
        pass
    budget = _cg_timeout(env, timeout_s)
    edges, failed, stale, seen = [], [], [], set()
    for n, terr in enumerate(groups):
        remain = deadline - time.monotonic()
        if remain <= 0:
            failed.append("总超时预算 {} 秒用尽，{} 组地盘没查".format(budget, len(groups) - n))
            break
        try:
            res = codegraph.impact(root, list(terr), depth=_cg_depth(depth), repos=(), wt=root, timeout_s=remain, env=env)
        except Exception as exc:
            failed.append("codegraph impact 抛异常：" + type(exc).__name__)
            continue
        if not isinstance(res, dict) or res.get("ok") is False or str(res.get("provider") or "").lower() == "none":
            failed.append(str((res.get("degraded_reason") if isinstance(res, dict) else "") or "codegraph impact 没拿到结果"))
            continue
        edges += [e for e in _cg_edges(res, root) if not (e in seen or seen.add(e))]
        if res.get("degraded_reason"):
            stale.append(str(res["degraded_reason"]))
    warnings, seen = [], set()
    for a, b in pairs:   # 双向都认：甲地盘的文件调乙地盘的文件算甲 -> 乙，反过来算乙 -> 甲
        ta, tb = _spec_territory(a), _spec_territory(b)
        for src, dst, sa, sb in ((a, b, ta, tb), (b, a, tb, ta)):
            for f, t, sym in edges:
                if not (_cg_in(f, sa) and _cg_in(t, sb)):
                    continue
                key = (_spec_job(src), _spec_job(dst), f, t, sym)
                if key in seen:
                    continue
                seen.add(key)
                warnings.append({"a": _spec_job(src), "b": _spec_job(dst), "from_file": f, "to_file": t, "symbol": sym,
                                 "detail": "codegraph impact: {} -> {}".format(_spec_job(src), _spec_job(dst))})
    warnings.sort(key=lambda x: (x.get("a", ""), x.get("b", ""), x.get("from_file", ""), x.get("to_file", ""), x.get("symbol", "")))
    failed, stale = list(dict.fromkeys(failed)), list(dict.fromkeys(stale))
    # 没查成的写出原因；都查成了但索引不新鲜、又一条边都没查到，零结论不采信，同样算没探成
    reason = "；".join(failed) if failed else (stale[0] if stale and not warnings else "")
    graph["degraded_reason"] = reason or graph["degraded_reason"]
    return done(warnings, graph)


def symbol_coupling_warnings(root, specs, *, env=None, timeout_s=None, depth=None):
    """并行拆活隐性符号耦合预警（只要列表）；没探成的原因在 symbol_coupling_probe 的 graph["degraded_reason"] 里，别把空列表读成「无」。"""
    return symbol_coupling_probe(root, specs, env=env, timeout_s=timeout_s, depth=depth)["warnings"]


def _find_linear_chains(job_rows):
    """找长度 >= 3 的线性 依赖： 链（每件只依赖上一件，且上一件只带这一条单依赖边）。"""
    names = {j.get("name") for j in job_rows if j.get("name")}
    deps = {j.get("name"): [d for d in (j.get("deps") or []) if d in names] for j in job_rows if j.get("name")}
    children = {}
    pred = {}
    for name, ds in deps.items():
        if len(ds) == 1:
            pred[name] = ds[0]
            children.setdefault(ds[0], []).append(name)
    for k in children:
        children[k].sort()
    chains = []

    def walk(path):
        last = path[-1]
        nxt = [n for n in children.get(last, []) if n not in path and deps.get(n) == [last]]
        if not nxt:
            if len(path) >= 3:
                chains.append(list(path))
            return
        for n in nxt:
            walk(path + [n])

    for name in sorted(deps):
        if name in pred:
            continue
        walk([name])
    # 去重，长链优先
    uniq = []
    for c in sorted(chains, key=lambda x: (-len(x), x)):
        if c not in uniq:
            uniq.append(c)
    return uniq


def analyze_dag(root, scan_dir=None, with_graph=False):
    jobs = _collect_dag_jobs(root, scan_dir)
    errors = []
    header_errors = []
    for j in jobs:
        for bad in j.get("dep_errors") or []:
            errors.append("{} 的依赖项「{}」含全角标点或分号（、，；;），请改用英文逗号或空格分隔，否则 fac pump 会挂起".format(j["name"], bad))
        for he in j.get("header_errors") or []:
            header_errors.append("{}：{}".format(j["name"], he))
    cycles = _find_cycles(jobs)
    missing_deps = _find_missing_deps(root, jobs)
    base = _schedule_jobs(jobs)
    hotspots = _find_hotspots(jobs)
    suggestions = _build_suggestions(jobs, hotspots, base)
    wave_of = base["wave_of"]
    job_rows = []
    for j in jobs:
        job_rows.append({"name": j["name"], "role": j.get("role", ""), "type": j.get("type", "主活"),
                         "type_written": bool(j.get("type_written")),
                         "estimate_minutes": _num(j["estimate_minutes"]) if j.get("estimate_minutes") is not None else None,
                         "minutes": _num(j.get("minutes", 0)), "deps": list(j.get("deps") or []),
                         "territory": list(j.get("territory") or []), "wave": wave_of.get(j["name"])})
    data = {"jobs": job_rows, "errors": errors, "header_errors": header_errors, "invalid_deps": header_errors,
            "cycles": cycles, "missing_deps": missing_deps,
            "hotspots": hotspots, "waves": base["waves"],
            "wave_plan": base["wave_plan"], "max_width": base["max_width"],
            "critical_path_min": _num(base["critical_path_min"]),
            "total_min": _num(base["total_min"]), "speedup": round(float(base["speedup"]), 2),
            "suggestions": suggestions}
    if with_graph:   # 只在带 --graph 时探；graph 的 degraded_reason 写没探成的真实原因，不给空串
        try:
            probe = symbol_coupling_probe(root, job_rows, env=None)
            data["symbol_coupling_warnings"], data["graph"] = probe["warnings"], probe["graph"]
        except Exception as exc:
            data["symbol_coupling_warnings"] = []
            data["graph"] = {"provider": "none", "fresh": False, "complete": False, "degraded_reason": "codegraph 不可用：" + type(exc).__name__}
        data["linear_chains"] = _find_linear_chains(job_rows)
    return data


def _load_cli_ui():
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        import cli_ui
        return cli_ui
    except Exception:
        return None


def _ui_table(ui, headers, rows):
    if ui is not None and hasattr(ui, "table"):
        try:
            return ui.table(headers, rows, 240)
        except Exception:
            pass
    widths = [len(str(x)) for x in headers]
    for r in rows:
        for i, c in enumerate(r):
            while i >= len(widths):
                widths.append(0)
            widths[i] = max(widths[i], len(str(c)))
    lines = ["  ".join(str(c).ljust(widths[i]) for i, c in enumerate(headers)).rstrip()]
    for r in rows:
        lines.append("  ".join(str(c).ljust(widths[i]) for i, c in enumerate(r)).rstrip())
    return "\n".join(lines)


def _ui_section(ui, title):
    if ui is not None and hasattr(ui, "section"):
        try:
            return ui.section(title)
        except Exception:
            pass
    return "【{}】".format(title.strip("【】"))


def _render_dag_human(data, check_batch=False):
    ui = _load_cli_ui()
    out = [_ui_section(ui, "依赖图与并行分析"), "件数：{}".format(len(data["jobs"]))]
    if data["jobs"]:
        rows = [[j["name"], str(j["minutes"]), "、".join(j.get("deps") or []) or "—",
                 " ".join(j.get("territory") or []) or "—"] for j in data["jobs"]]
        out.append(_ui_table(ui, ["件", "分钟", "依赖", "地盘"], rows))
    else:
        out.append("没有任务书")
    out.append(_ui_section(ui, "依赖写法"))
    if data.get("errors"):
        for e in data["errors"]:
            out.append("依赖写法错误：" + e)
    else:
        out.append("依赖写法：通过")
    out.append(_ui_section(ui, "任务书头部"))
    if data.get("header_errors"):
        for e in data["header_errors"]:
            out.append("头部写错：" + e)
        out.append("拦截：任务书头部写错，先按提示改任务书头部")
    else:
        out.append("任务书头部：通过")
    out.append(_ui_section(ui, "缺失依赖"))
    if data.get("missing_deps"):
        for m in data["missing_deps"]:
            out.append("依赖写错：{} 不在本批任务、队列、在跑活或结果目录里（{} 的依赖）".format(m["dep"], m["job"]))
        out.append("拦截：有缺失依赖，入队前先改依赖行或先派/登记它")
    else:
        out.append("缺失依赖：无")
    out.append(_ui_section(ui, "环依赖"))
    if data["cycles"]:
        for c in data["cycles"]:
            out.append("环依赖：" + c)
        out.append("拦截：依赖图有环，先拆环再入队")
    else:
        out.append("环依赖：无")
    out.append(_ui_section(ui, "热点争抢"))
    if data["hotspots"]:
        rows = [[h["file"], str(h["count"]), "、".join(h["jobs"])] for h in data["hotspots"]]
        out.append(_ui_table(ui, ["热点文件/前缀", "争抢件数", "任务"], rows))
    else:
        out.append("热点争抢：无")
    out.append(_ui_section(ui, "波次模拟"))
    if data["wave_plan"]:
        for w in data["wave_plan"]:
            out.append("Wave {}：{}".format(w["wave"], "、".join(w["jobs"])))
    else:
        out.append("（没有可排的任务）")
    out.append(_ui_section(ui, "关键路径与并行度"))
    out.append("总件数：{}；波数：{}；最大并行宽度：{}；总工时：{} 分；关键路径：{} 分；并行加速比：{:.2f}×".format(
        len(data["jobs"]), data["waves"], data["max_width"], data["total_min"],
        data["critical_path_min"], float(data["speedup"])))
    out.append(_ui_section(ui, "反事实提速建议"))
    if data["suggestions"]:
        for s in data["suggestions"]:
            out.append("- " + s["text"])
    else:
        out.append("反事实提速建议：无")
    if data.get("linear_chains"):
        out.append(_ui_section(ui, "长串行链·Wave 0 契约先行"))
        for ch in data["linear_chains"]:
            out.append("线性 依赖： 链（{} 件）：{}".format(len(ch), " -> ".join(ch)))
        out.append("提示：长度 >= 3 的线性 依赖： 链建议先拆 Wave 0 纯契约先行件（冻结数据/接口协议/目录边界），其余切片在契约合入后并行实现；示例见 assets/examples/split-parallel-contracts.md")
    if "symbol_coupling_warnings" in data:   # 没带 --graph 就没探过：整段不印，和不带 --graph 的输出零多余行
        out.append(_ui_section(ui, "隐性符号耦合预警"))
        scw = data.get("symbol_coupling_warnings") or []
        for w in scw:
            out.append("{} -> {}：{} -> {}{}".format(w.get("a"), w.get("b"), w.get("from_file"), w.get("to_file"),
                                                     (" (" + str(w.get("symbol")) + ")") if w.get("symbol") else ""))
        reason = str((data.get("graph") or {}).get("degraded_reason") or "")
        if reason:   # 没探成的不说「无」：一条都没查到是未探测，查到一些但没查完是没查完
            out.append("隐性符号耦合预警：{}（{}）".format("未探测" if not scw else "没查完", reason))
        elif not scw:
            out.append("隐性符号耦合预警：无")
    if check_batch:
        out.append(_ui_section(ui, "批次自检"))
        if data["cycles"]:
            out.append("批次自检：有环依赖（{} 条），整批入队前必须拆环".format(len(data["cycles"])))
        elif data.get("errors"):
            out.append("批次自检：依赖写法错误（{} 条），请改用英文逗号或空格分隔，否则 fac pump 会挂起".format(len(data["errors"])))
        elif data.get("header_errors"):
            out.append("批次自检：任务书头部写错（{} 条），先按提示改任务书头部".format(len(data["header_errors"])))
            for e in data["header_errors"]:
                out.append("头部写错：" + e)
        elif data.get("missing_deps"):
            deps = list(dict.fromkeys(m["dep"] for m in data["missing_deps"]))
            out.append("批次自检：依赖写错（{} 条），整批入队前必须补上依赖或改依赖行".format(len(data["missing_deps"])))
            for dep in deps:
                out.append("依赖写错：{} 不在本批任务、队列、在跑活或结果目录里".format(dep))
        else:
            out.append("批次自检：通过（{} 件，{} 波，无环依赖）".format(len(data["jobs"]), data["waves"]))
        if data["hotspots"]:
            top = data["hotspots"][0]
            out.append("假冲突提醒：`{}` 被 {} 件同时声明，建议按上方反事实建议先剥离".format(top["file"], top["count"]))
    return "\n".join(out)


def cmd_split(root, args=None):
    if not root or not os.path.isdir(root):
        sys.stderr.write("不在 git 仓库里\n")
        return 2
    args = list(args or [])
    graph = check_batch = as_json = False
    scan_dir = None
    positional = False
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--graph":
            graph = True
            i += 1
        elif a == "--check-batch":
            check_batch = True
            i += 1
        elif a == "--json":
            as_json = True
            i += 1
        elif a == "--dir":
            if i + 1 >= len(args):
                sys.stderr.write("--dir 后面要写目录\n")
                return 2
            scan_dir = args[i + 1]
            i += 2
        elif a.startswith("--dir="):
            scan_dir = a.split("=", 1)[1]
            i += 1
        elif a in ("-h", "--help"):
            sys.stdout.write("用法：fac split [--graph] [--check-batch] [--dir <任务书目录>] [--json]\n")
            return 0
        elif a.startswith("-"):
            sys.stderr.write("不认识的参数：{}\n".format(a))
            return 2
        else:
            positional = True   # 旧入口 fac split [要点]：位置参数照旧看拆活指南
            i += 1
    if scan_dir is not None and not os.path.isdir(scan_dir):
        sys.stderr.write("没有这个任务书目录：{}\n".format(scan_dir))
        return 2
    if positional or not (graph or check_batch or as_json or scan_dir is not None):
        sys.stdout.write(split_guide())
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import pump  # 延迟导入：flow 被 pump 用时没有循环
        rows = pump.scan_queue(root)
        if not rows:
            print("队列检查：没有任务书")
        else:
            findings = inspect_rows(rows.values())
            if findings:
                print("队列检查：")
                for line in findings:
                    print("- " + line)
            else:
                print("队列检查：没看出太大、太碎、地盘重叠、缺判据")
        print_split_skill_note(root)
        return 0
    data = analyze_dag(root, scan_dir, with_graph=graph)
    if as_json:
        sys.stdout.write(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    else:
        sys.stdout.write(_render_dag_human(data, check_batch) + "\n")
    return 2 if (data["cycles"] or data.get("errors") or data.get("header_errors") or data.get("missing_deps")) else 0


def main(argv):
    if len(argv) >= 2 and argv[1] == "types":
        return cmd_types()
    if len(argv) >= 2 and argv[1] == "split":
        if len(argv) > 2 and argv[2].startswith("-"):
            return cmd_split(os.getcwd(), argv[2:])
        return cmd_split(argv[2] if len(argv) > 2 else "", argv[3:] if len(argv) > 3 else [])
    sys.stderr.write("用法：flow.py types|split <项目根>\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
