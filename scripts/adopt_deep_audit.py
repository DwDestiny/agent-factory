#!/usr/bin/env python3
"""工厂升版只读深度体检：自定义引擎漂移检测与多场所能力对齐（由 scripts/adopt_migrations.py 调用）。

Input:  <FAC_HOME>（config、places、hosts、engines/、probe/*）、官方 scripts/engines/、可选项目根路径
Output: 只读体检列表：engine_drift（自定义引擎覆盖/变体/独立脚本的能力差额）与
        place_parity（复用 <FAC_HOME>/probe/* 缓存对比本机启用引擎与远程调度场所的 CLI 差额）
Pos:    scripts/adopt_migrations.py 与 scripts/adopt.py 的深度体检子模块；纯 Python 3 标准库、
        零写盘、零 SSH/网络阻塞，直接复用 scripts/places.py 与 scripts/quota.py 的既有只读口径。
"""
import contextlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(HERE)
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import places  # noqa: E402
import placing  # noqa: E402
import quota  # noqa: E402

_CLI_LINE_RE = re.compile(r"^\s*#\s*用的命令[：:]\s*([A-Za-z0-9._-]+)\s*$")
_CHARGE_LINE_RE = re.compile(r"^\s*#\s*收费[：:]\s*\S+", re.M)
_EXEC_OFFICIAL_RE = re.compile(
    r"(?:^|[;&|]\s*|[A-Za-z_][A-Za-z0-9_]*=\S+\s+)\bexec\b[^\n]*scripts/engines/([A-Za-z0-9][A-Za-z0-9._-]*)[\"']?(?:\s+[^\n]*)?\$@"
)
_TARGET_OFFICIAL_RE = re.compile(
    r"^\s*target=[\"']?[^\n]*scripts/engines/([A-Za-z0-9][A-Za-z0-9._-]*)[\"']?\s*$"
)
_NON_DISPATCH_PLACE_TYPES = frozenset(("local", "ci", "batch"))
_HELPER_ENGINE_FILES = frozenset((
    "engine-lib.sh",
    "fac-path.sh",
    "git-guard.sh",
    "engine-classify.py",
    "engine-prompt.py",
    "engine-relay.py",
    "opencode-run.py",
))


def _safe(text):
    return placing.safe_text(str(text if text is not None else ""), False).strip()


def _read_text(path, limit=None):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read() if limit is None else f.read(limit)
    except OSError:
        return ""


def _kv_file(path):
    out = {}
    for line in _read_text(path).splitlines():
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        if s.startswith("export "):
            s = s[7:].strip()
        k, v = s.split("=", 1)
        out[k.strip()] = v.strip().strip("'\"")
    return out


def _split_tokens(raw):
    if not raw:
        return []
    return [x.strip() for x in re.split(r"[\s,]+", str(raw)) if x.strip()]


def _cfg_or_env(key, fac_home):
    v = os.environ.get(key)
    if v is not None and str(v).strip() != "":
        return str(v).strip()
    return _kv_file(os.path.join(fac_home, "config")).get(key, "").strip()


@contextlib.contextmanager
def _scoped_fac(fac_home, skill_dir):
    """临时同步 places/quota 的 FAC_HOME 与脚本目录，退出严格还原，保证纯只读无副作用。"""
    old_cfg = places.CFG
    old_places_here = places.HERE
    old_quota_here = quota.HERE
    saved_env = {}
    scripts_dir = os.path.join(skill_dir or SKILL_DIR, "scripts")
    cfg_kv = _kv_file(os.path.join(fac_home, "config"))
    try:
        places.CFG = fac_home
        places.HERE = scripts_dir
        quota.HERE = scripts_dir
        saved_env["FAC_HOME"] = os.environ.get("FAC_HOME")
        os.environ["FAC_HOME"] = fac_home
        # 兼容 config 文件中带引号的 shell 写法（如 FAC_ENGINES="a b" / FAC_DISABLED_PLACES="x"），不覆盖已有环境变量
        for k in ("FAC_ENGINES", "FAC_DISABLED_PLACES"):
            if k not in os.environ and cfg_kv.get(k):
                saved_env[k] = None
                os.environ[k] = cfg_kv[k]
        yield
    finally:
        places.CFG = old_cfg
        places.HERE = old_places_here
        quota.HERE = old_quota_here
        for k, v in saved_env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


def _official_engines(skill_dir):
    """扫描官方 scripts/engines/ 下的可执行工人启动脚本（排除库与辅助脚本）。"""
    edir = os.path.join(skill_dir or SKILL_DIR, "scripts", "engines")
    out = {}
    try:
        names = sorted(os.listdir(edir))
    except OSError:
        return out
    for name in names:
        if name.startswith(".") or name in _HELPER_ENGINE_FILES or name.endswith((".md", ".py", ".sh", ".kit", ".env")):
            continue
        p = os.path.join(edir, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            out[name] = p
    return out


def _engine_markers(text):
    return {
        "# 收费：": bool(_CHARGE_LINE_RE.search(text)),
        "--quota": "--quota" in text,
        "--probe": "--probe" in text,
        "engine-lib.sh": "engine-lib.sh" in text,
    }


def _header_match(text, pattern):
    for line in text[:4096].splitlines():
        m = pattern.match(line)
        if m:
            return m.group(1)
    return ""


def _official_exec_wrapper_target(text, official_names):
    """识别官方推荐的薄包装脚本（含 scripts/engines/README.md 的 6 行 exec 包装与 proto_store 委托官方脚本）。
    透传全部参数 "$@" 到官方 scripts/engines/<official> 时，与官方软链一样视为零漂移。"""
    target_var = ""
    has_exec_target = False
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        m = _EXEC_OFFICIAL_RE.search(line)
        if m and m.group(1) in official_names:
            return m.group(1)
        tm = _TARGET_OFFICIAL_RE.match(line)
        if tm and tm.group(1) in official_names:
            target_var = tm.group(1)
        if target_var and re.search(r'\bexec\s+"\$target"\s+"\$@"', line):
            has_exec_target = True
    if target_var and has_exec_target:
        return target_var
    return ""


def _ux_module():
    """按需导入 scripts/ui/ux.py；缺失或异常时返回 None（优雅降级）。"""
    ui_dir = os.path.join(HERE, "ui")
    if ui_dir not in sys.path:
        sys.path.insert(0, ui_dir)
    try:
        import ux as _ux  # noqa: E402
        return _ux
    except Exception:
        return None


def inspect_ux_standard(root):
    """只读体检界面项目体验标准：.factory/design/<模块>/ 是否补齐 goal-trace.json 与通过的设计期 ux-review.json。"""
    if not root or not os.path.isdir(root):
        return []
    cfg = _kv_file(os.path.join(root, ".factory", "config"))
    ui = os.environ.get("FAC_UI")
    if ui is None or str(ui).strip() == "":
        ui = cfg.get("FAC_UI", "")
    if str(ui).strip().lower() in ("no", "off", "false", "0"):
        return []
    design = os.path.join(root, ".factory", "design")
    if os.path.islink(design):
        return [{
            "kind": "ux_standard",
            "module": "design",
            "missing_or_failed": ["symlink_escape"],
            "detail": "安全告警：设计目录 .factory/design 是软链接，按 fail-closed 拒绝（可能指向仓外）",
            "suggestion": "安全提示：把 .factory/design 换回真实目录后，用 fac ui ux init-trace <模块> --out .factory/design/<模块>/goal-trace.json、fac ui ux check <ux-review.json> --stage design --mod-dir <mod_dir> --trace <goal-trace.json> --root . 与 fac ui gate freeze <模块> 重新核验",
        }]
    try:
        modules = sorted(name for name in os.listdir(design)
                         if not name.startswith(".") and (os.path.islink(os.path.join(design, name)) or os.path.isdir(os.path.join(design, name))))
    except OSError:
        modules = []
    if not modules:
        return []
    ux = _ux_module()
    out = []
    for name in modules:
        mod_dir = os.path.join(design, name)
        if os.path.islink(mod_dir):
            out.append({
                "kind": "ux_standard",
                "module": _safe(name),
                "missing_or_failed": ["symlink_escape"],
                "detail": "安全告警：模块目录 .factory/design/{} 是软链接，按 fail-closed 拒绝（可能指向仓外）".format(_safe(name)),
                "suggestion": "安全提示：把 .factory/design/{} 换回真实目录（不要用软链接），再跑 fac ui ux init-trace {} --out .factory/design/{}/goal-trace.json、fac ui ux check <ux-review.json> --stage design --mod-dir <mod_dir> --trace <goal-trace.json> --root . 与 fac ui gate freeze {}".format(_safe(name), _safe(name), _safe(name), _safe(name)),
            })
            continue
        missing = []
        trace_path = os.path.join(mod_dir, "goal-trace.json")
        review_path = os.path.join(mod_dir, "ux-review.json")
        gt_ok = False
        try:
            if ux is not None and os.path.isfile(trace_path):
                r = ux.validate_goal_trace(trace_path=trace_path)
                gt_ok = bool(isinstance(r, dict) and r.get("ok"))
        except Exception:
            gt_ok = False
        if not gt_ok:
            missing.append("goal-trace.json")
        review_ok = False
        try:
            if ux is not None and os.path.isfile(review_path):
                r = ux.evaluate_review(review_path=review_path, root=root, stage="design",
                                       mod_dir=mod_dir, trace_path=trace_path,
                                       respect_bypass=False)
                review_ok = bool(isinstance(r, dict) and r.get("ok"))
        except Exception:
            review_ok = False
        if not review_ok:
            missing.append("ux-review.json")
        if not missing:
            continue
        out.append({
            "kind": "ux_standard",
            "module": _safe(name),
            "missing_or_failed": [_safe(x) for x in missing],
            "detail": "模块 {} 体验标准未齐：{}".format(_safe(name), "、".join(missing)),
            "suggestion": "照 assets/ux-standard/README.md 补齐：fac ui ux init-trace <模块> --out .factory/design/<模块>/goal-trace.json，按 /factory-ux 落盘 ux-review.json 后跑 fac ui ux check <ux-review.json> --stage design --mod-dir .factory/design/<模块> --trace .factory/design/<模块>/goal-trace.json --root . 核验，再用 fac ui gate freeze <模块>",
        })
    return out


def inspect_engine_drift(fac_home, skill_dir=None):
    """只读对比 <FAC_HOME>/engines/* 与官方 scripts/engines/*，检测能力标记缺失与脚本漂移。绝不改动任何文件。"""
    if not fac_home:
        return []
    user_dir = os.path.join(fac_home, "engines")
    if not os.path.isdir(user_dir):
        return []
    skill = skill_dir or SKILL_DIR
    official = _official_engines(skill)
    official_dir_real = os.path.realpath(os.path.join(skill, "scripts", "engines"))
    out = []
    try:
        entries = sorted(os.listdir(user_dir))
    except OSError:
        return out

    for name in entries:
        if name.startswith(".") or name in _HELPER_ENGINE_FILES or name.endswith((".md", ".kit", ".env", ".bak", ".tmp")):
            continue
        p = os.path.join(user_dir, name)
        if os.path.isdir(p) or not os.access(p, os.X_OK):
            continue
        # 1) 指向官方 scripts/engines/ 的软链直接复用官方正本，零漂移
        if os.path.islink(p):
            rp = os.path.realpath(p)
            if rp.startswith(official_dir_real + os.sep):
                continue
        user_txt = _read_text(p, limit=65536)
        # 2) 官方推荐的薄 exec 包装脚本（exec ...scripts/engines/<official> "$@"），与官方软链一样零漂移
        if _official_exec_wrapper_target(user_txt, official):
            continue

        user_mk = _engine_markers(user_txt)
        cmd_hint = _header_match(user_txt, _CLI_LINE_RE)
        is_override = name in official
        ref_name = name if is_override else (cmd_hint if cmd_hint in official else "")

        missing = []
        lag_lib = False
        relation = "custom"
        if is_override:
            relation = "override"
            ref_mk = _engine_markers(_read_text(official[ref_name], limit=65536))
            for key in ("# 收费：", "--quota", "--probe"):
                if ref_mk[key] and not user_mk[key]:
                    missing.append(key)
            if ref_mk["engine-lib.sh"] and not user_mk["engine-lib.sh"] and missing:
                lag_lib = True
        elif ref_name:
            # name != ref_name：基于官方命令的自定义变体（# 收费：缺省按订阅不判缺失）
            relation = "variant"
            ref_mk = _engine_markers(_read_text(official[ref_name], limit=65536))
            for key in ("--quota", "--probe"):
                if ref_mk[key] and not user_mk[key]:
                    missing.append(key)
            if ref_mk["engine-lib.sh"] and not user_mk["engine-lib.sh"] and missing:
                lag_lib = True
        else:
            # 独立自定义引擎：--probe 为可选、# 收费：缺省按订阅，均不判为「缺少必需契约」；仅未声明 --quota 时温和提示
            if not user_mk["--quota"]:
                missing.append("--quota")

        if not missing:
            continue
        if relation == "override":
            detail = "自定义引擎 {} 覆盖了官方 scripts/engines/{}，但缺少能力标记：{}".format(
                _safe(name), _safe(ref_name), "、".join(missing)
            )
            if lag_lib:
                detail += "（且未接入 engine-lib.sh 共享层，可能已落后新版能力）"
            suggestion = (
                "对比 diff -u {} {} 后合并新版能力；如仅改模型/线路建议改为软链或 6 行 exec 包装并在 engines.d/{}.env 配置（见 scripts/engines/README.md）"
            ).format(_safe(p), _safe(official[ref_name]), _safe(name))
        elif relation == "variant":
            detail = "基于官方命令 {} 的自定义变体 {} 未复用官方启动脚本，缺少能力标记：{}".format(
                _safe(ref_name), _safe(name), "、".join(missing)
            )
            if lag_lib:
                detail += "（未接入 engine-lib.sh 共享层）"
            suggestion = (
                "建议改为指向 scripts/engines/{} 的软链或 6 行 exec 包装（见 scripts/engines/README.md），或按官方脚本补齐能力标记"
            ).format(_safe(ref_name))
        else:
            detail = "独立自定义引擎 {} 未声明 --quota 额度查询接口（查不了时按约定退出 3 即可）".format(_safe(name))
            suggestion = "参考 scripts/engines/README.md 补充 --quota 处理（无离线接口直接 exit 3）"

        out.append({
            "kind": "engine_drift",
            "relation": relation,
            "engine": _safe(name),
            "path": _safe(p),
            "official": _safe(ref_name),
            "missing_markers": missing,
            "detail": detail,
            "suggestion": suggestion,
        })
    return out


def _read_probe_facts_readonly(fac_home, place):
    """纯只读读取 <FAC_HOME>/probe/<key>（不调用 places.probe_dir() 以免空目录时触发 mkdir）。"""
    name = place["name"]
    conn = place.get("conn", "")
    typ = place.get("type", "")
    key = name.replace("/", "_")
    if typ not in places.TYPES:
        key += "__" + typ + ("__" + re.sub(r"[^A-Za-z0-9_.-]+", "_", conn) if conn else "")
    path = os.path.join(fac_home, "probe", key)
    if not os.path.isfile(path):
        return None
    try:
        with open(path, encoding="utf-8") as f:
            data = places.normalize_cache(json.load(f))
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict) or data.get("state") != "ok":
        return None
    facts = data.get("facts")
    return facts if isinstance(facts, dict) else None


def _avoid_entries(fac_home, origin_host=""):
    """解析 FAC_AVOID 中对本项目 origin 主机生效的条目名（不含 @host）。"""
    ohost = (origin_host or "").strip().lower()
    entries = []
    for tok in _split_tokens(_cfg_or_env("FAC_AVOID", fac_home)):
        name, sep, host = tok.partition("@")
        if not name:
            continue
        if sep and (not ohost or host.lower() != ohost):
            continue
        entries.append(name)
    return entries


def inspect_place_parity(fac_home, skill_dir=None, root=None):
    """只读复用 <FAC_HOME>/probe/* 缓存对比本机启用引擎与各远程调度场所的能力差额，绝不发 SSH 或网络请求。"""
    if not fac_home:
        return []
    skill = skill_dir or SKILL_DIR
    with _scoped_fac(fac_home, skill):
        try:
            all_places = places.read_places()
        except (OSError, ValueError) as e:   # ValueError 兜住 places/hosts 含非 UTF-8 字节时的 UnicodeDecodeError
            return [{
                "kind": "place_parity",
                "place": "",
                "type": "",
                "missing_engines": [],
                "available_engines": [],
                "detail": "读取场所登记（places/hosts）失败，跳过多场所能力对齐：{}".format(_safe(e)),
                "suggestion": "检查 <FAC_HOME>/places 与 hosts 文件读权限后重试",
            }]
        remote_places = [
            p for p in all_places
            if p.get("type") not in _NON_DISPATCH_PLACE_TYPES and p.get("enabled")
        ]
        if not remote_places:
            return []
        engines = [
            n for n in quota.list_engines()
            if not n.startswith(".") and n not in _HELPER_ENGINE_FILES
            and not n.endswith((".md", ".kit", ".env", ".bak", ".tmp"))
        ]
        if not engines:
            return []
        ohost = quota._origin_host(root) if (root and os.path.isdir(root)) else ""
        avoid_list = _avoid_entries(fac_home, origin_host=ohost)

        out = []
        for pl in remote_places:
            facts = _read_probe_facts_readonly(fac_home, pl)
            if not facts or not any(k.startswith("cli.") for k in facts):
                continue
            pname = pl["name"]
            missing = []
            available = []
            for eng in engines:
                if any(places.avoid_matches(entry, eng) for entry in avoid_list):
                    continue
                cli = places.cli_of(eng)
                if facts.get("cli." + cli) == "yes":
                    available.append(eng)
                else:
                    missing.append(eng)
            if not missing:
                continue
            out.append({
                "kind": "place_parity",
                "place": _safe(pname),
                "type": _safe(pl.get("type", "")),
                "missing_engines": [_safe(x) for x in missing],
                "available_engines": [_safe(x) for x in available],
                "detail": "远程场所 {}（{}）探测缓存显示缺少本机已启用引擎：{}".format(
                    _safe(pname), _safe(pl.get("type", "")), "、".join(_safe(x) for x in missing)
                ),
                "suggestion": "在 {} 上安装缺失 CLI（或通过 FAC_DISABLED_PLACES 停用该场所），之后运行 fac resources 刷新探测缓存".format(
                    _safe(pname)
                ),
            })
        return out
