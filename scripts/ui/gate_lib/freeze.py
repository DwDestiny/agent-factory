#!/usr/bin/env python3
# 设计冻结核验：tokens、states.md 六态、参考样板与 .factory/ui.tsv 定稿记录。
import json
import os
import re
import sys
from pathlib import Path

_HERE = Path(__file__).resolve().parent
if str(_HERE.parent) not in sys.path:
    sys.path.insert(0, str(_HERE.parent))
try:
    import ux  # noqa: E402
except Exception:  # pragma: no cover
    ux = None

from . import common

STATE_RULES = [
    ("正常", r"正常"),
    ("空态", r"空态|空状态"),
    ("加载", r"加载"),
    ("出错", r"出错"),
    ("超长或大数据", r"超长|大数据"),
    ("移动或窄屏", r"移动|窄屏"),
]
REF_EXTS = {".html", ".tsx", ".vue", ".jsx", ".png", ".webp"}


def is_worktree_target(target):
    if "/" in target or os.sep in target or target in (".", ".."):
        return True
    tp = Path(target)
    return tp.is_dir() and common.has_marker(tp)


def resolve_freeze_root(explicit, target):
    if explicit:
        return Path(explicit).resolve()
    if is_worktree_target(target):
        tp = Path(target)
        if tp.is_dir() or tp.exists():
            return common.ancestor_root(tp)
        return tp.resolve()
    return common.ancestor_root(Path.cwd())


def discover_modules(root, only_module):
    if only_module:
        return [only_module]
    base = Path(root) / ".factory" / "design"
    if not base.is_dir():
        return []
    return sorted(p.name for p in base.iterdir() if p.is_dir() and not p.name.startswith("."))


def has_reference(mod_dir):
    if not mod_dir.is_dir():
        return False
    base_real = os.path.realpath(str(mod_dir))
    for dirpath, _dirnames, filenames in os.walk(mod_dir, followlinks=False):
        for fn in filenames:
            p = Path(dirpath) / fn
            if not (p.suffix.lower() in REF_EXTS or p.name.startswith("reference.")):
                continue
            if p.is_symlink():
                if not p.exists():
                    continue
                real = os.path.realpath(str(p))
                try:
                    if os.path.commonpath([base_real, real]) != base_real:
                        continue
                except ValueError:
                    continue
            try:
                if p.is_file() and p.stat().st_size > 0:
                    return True
            except OSError:
                continue
    return False


def _stage_is_final(cell):
    s = cell.strip()
    if s == "定稿":
        return True
    for part in re.split(r"[,，;；|/、:=：()（）\[\]【】]+", s):
        if part.strip() == "定稿":
            return True
    return False


_UI_TSV_HEADER_CELLS = ("模块", "页面", "module", "page")
UI_TSV_COLUMNS_HINT = "至少需要「模块、路由、定稿状态」三列（完整台账可再附加定稿人/日期/令牌路径）"


def _ui_tsv_status(root, module):
    """核验 .factory/ui.tsv 中该模块的定稿记录，返回 (ok, kind)。

    kind：ok / no_file / malformed / no_final / no_module。
    跳过表头行（首列 模块/页面/module/page）与空行/注释行；至少 3 个非空列
    （模块、路由、定稿状态），兼容既有 3 列与完整多列记录；命中模块与“定稿”
    但不足 3 个非空列（如 `orders 定稿`、`orders\t\t定稿`）判 malformed。
    """
    p = Path(root) / ".factory" / "ui.tsv"
    try:
        lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return False, "no_file"
    malformed = False
    module_seen = False
    for raw in lines:
        s = raw.strip()
        if not s or s.startswith("#"):
            continue
        cells = [c.strip() for c in (raw.split("\t") if "\t" in raw else raw.split())]
        nonempty = [c for c in cells if c]
        if nonempty and nonempty[0].lower() in _UI_TSV_HEADER_CELLS:
            continue
        if not any(c == module or c.split("/")[-1] == module for c in nonempty):
            continue
        module_seen = True
        if not any(_stage_is_final(c) for c in nonempty):
            continue
        if len(nonempty) < 3:
            malformed = True
            continue
        return True, "ok"
    if malformed:
        return False, "malformed"
    return False, ("no_final" if module_seen else "no_module")


def ui_tsv_has_final(root, module):
    return _ui_tsv_status(root, module)[0]


def check_freeze_module(root, module):
    r = Path(root)
    design_dir = r / ".factory" / "design"
    mod_dir = design_dir / module
    missing = []
    if os.path.islink(str(design_dir)) or os.path.islink(str(mod_dir)):
        if os.path.islink(str(design_dir)):
            detail = "设计目录 .factory/design 是软链接，模块目录按 fail-closed 拒绝：%s" % mod_dir
        else:
            detail = "模块目录是软链接，按 fail-closed 拒绝：%s" % mod_dir
        missing.append({
            "item": "design_dir",
            "detail": detail,
            "fix": "把 .factory/design/%s/ 换回真实目录（不要用软链接）并放齐 tokens、states.md、参考样板" % module,
        })
        return {
            "module": module,
            "ok": False,
            "missing": missing,
            "ux": {"ok": False, "total_score": 0, "min_score": 85, "stale_digest": False},
        }
    if not mod_dir.is_dir():
        missing.append({
            "item": "design_dir",
            "detail": "缺 .factory/design/%s/ 设计冻结目录" % module,
            "fix": "建 .factory/design/%s/ 并放齐 tokens、states.md、参考样板" % module,
        })
    tj = mod_dir / "tokens.json"
    tc = mod_dir / "tokens.css"
    if not (tj.is_file() or tc.is_file()):
        missing.append({
            "item": "tokens",
            "detail": "缺 tokens.json 或 tokens.css（.factory/design/%s/）" % module,
            "fix": "把设计令牌写到 .factory/design/%s/tokens.json 或 tokens.css" % module,
        })
    else:
        tok_bad = ""
        if tj.is_file():
            try:
                obj = json.loads(tj.read_text(encoding="utf-8"))
            except (OSError, ValueError) as exc:
                tok_bad = "tokens.json 无法解析为非空 JSON 对象：%s" % exc
            else:
                if not (isinstance(obj, dict) and len(obj) > 0):
                    tok_bad = "tokens.json 必须是非空 JSON 对象（.factory/design/%s/）" % module
        else:
            try:
                css = tc.read_text(encoding="utf-8", errors="replace")
            except OSError as exc:
                tok_bad = "tokens.css 读取失败：%s" % exc
            else:
                if css.strip() == "":
                    tok_bad = "tokens.css 为空（去空白后无内容，.factory/design/%s/）" % module
        if tok_bad:
            missing.append({
                "item": "tokens",
                "detail": tok_bad,
                "fix": "把非空设计令牌写到 .factory/design/%s/tokens.json（非空 JSON 对象）或 tokens.css（非空）" % module,
            })
    states = mod_dir / "states.md"
    if not states.is_file():
        missing.append({
            "item": "states",
            "detail": "缺 states.md（.factory/design/%s/）" % module,
            "fix": "写 .factory/design/%s/states.md，覆盖 6 态：正常/空态/加载/出错/超长或大数据/移动或窄屏" % module,
        })
    else:
        txt = states.read_text(encoding="utf-8", errors="replace")
        lost = [name for name, pat in STATE_RULES if not re.search(pat, txt)]
        if lost:
            missing.append({
                "item": "states",
                "detail": "states.md 少状态：%s" % "、".join(lost),
                "fix": "在 states.md 补齐 6 态关键字：正常/空态/加载/出错/超长或大数据/移动或窄屏",
            })
    if not has_reference(mod_dir):
        missing.append({
            "item": "reference",
            "detail": "缺参考样板文件（.html/.tsx/.vue/.jsx/.png/.webp 或 reference.*）",
            "fix": "在 .factory/design/%s/ 放一份关键页高保真样板（如 reference.html 或 reference.png）" % module,
        })
    tsv_ok, tsv_kind = _ui_tsv_status(root, module)
    if not tsv_ok:
        if tsv_kind == "no_file":
            detail = "缺 .factory/ui.tsv 文件，没有模块/页面 %s 的定稿记录；%s" % (module, UI_TSV_COLUMNS_HINT)
        elif tsv_kind == "malformed":
            detail = ".factory/ui.tsv 中模块/页面 %s 的定稿记录列数不足（少于 3 个非空列）；%s" % (module, UI_TSV_COLUMNS_HINT)
        else:
            detail = "缺 .factory/ui.tsv 中模块/页面 %s 的定稿记录；%s" % (module, UI_TSV_COLUMNS_HINT)
        missing.append({
            "item": "ui.tsv",
            "detail": detail,
            "fix": "在 .factory/ui.tsv 加一行定稿记录：至少 3 个非空列「模块、路由、定稿状态」，例如 %s\t/路由\t定稿（完整台账可再附加定稿人/日期/令牌路径）" % module,
        })

    ux_ok = True
    ux_total = 0
    ux_min = 85
    ux_stale = False

    # goal-trace.json 硬核验
    gt_path = mod_dir / "goal-trace.json"
    if not gt_path.is_file():
        ux_ok = False
        missing.append({
            "item": "goal_trace",
            "detail": "缺 .factory/design/%s/goal-trace.json" % module,
            "fix": "照 assets/ux-standard/goal-trace.md 补齐 goal-trace.json 并用 fac ui ux validate-trace <goal-trace.json> 校验",
        })
    else:
        try:
            gtr = ux.validate_goal_trace(trace_path=gt_path) if ux is not None else {"ok": False, "errors": ["ux 模块不可用"]}
        except Exception as exc:
            gtr = {"ok": False, "errors": [str(exc)]}
        if not gtr.get("ok"):
            ux_ok = False
            errs = gtr.get("errors") or []
            missing.append({
                "item": "goal_trace",
                "detail": "goal-trace.json 校验失败：" + ("；".join(str(e) for e in errs) if errs else "未知错误"),
                "fix": "照 assets/ux-standard/goal-trace.md 补齐 goal-trace.json 并用 fac ui ux validate-trace <goal-trace.json> 校验",
            })
        elif gtr.get("has_placeholder"):
            ux_ok = False
            missing.append({
                "item": "goal_trace",
                "detail": "goal-trace.json 仍是 init-trace 默认占位模板，请改写成真实泳道目标后再冻结",
                "fix": "把 .factory/design/%s/goal-trace.json 的占位目标改写成真实泳道目标，并用 fac ui ux validate-trace <goal-trace.json> 校验" % module,
            })

    # ux-review.json 设计期对抗审查硬核验
    ur_path = mod_dir / "ux-review.json"
    if not ur_path.is_file():
        ux_ok = False
        missing.append({
            "item": "ux_review",
            "detail": "缺 .factory/design/%s/ux-review.json" % module,
            "fix": "用 /factory-ux 与 fac ui ux check <ux-review.json> --stage design --mod-dir <mod_dir> --trace <goal-trace.json> --root . 补齐设计期 ux-review.json",
        })
    else:
        try:
            ev = ux.evaluate_review(
                review_path=ur_path,
                root=r,
                stage="design",
                mod_dir=mod_dir,
                trace_path=gt_path if gt_path.is_file() else None,
                respect_bypass=False,
            ) if ux is not None else {"ok": False, "reasons": ["ux 模块不可用"], "total_score": 0, "min_score": 85, "stale_digest": False}
        except Exception as exc:
            ev = {"ok": False, "reasons": [str(exc)], "total_score": 0, "min_score": 85, "stale_digest": False}
        ux_total = int(ev.get("total_score") or 0)
        ux_min = int(ev.get("min_score") or 85)
        ux_stale = bool(ev.get("stale_digest"))
        if not ev.get("ok"):
            ux_ok = False
            parts = []
            reasons = ev.get("reasons") or []
            if reasons:
                parts.append("；".join(str(x) for x in reasons))
            # ensure key markers
            extra = []
            if ev.get("vetos"):
                extra.append("vetos=%s" % ",".join(str(x) for x in ev.get("vetos")))
            if ev.get("weak_dims"):
                extra.append("weak_dims=%s" % ",".join(str(x) for x in ev.get("weak_dims")))
            if ev.get("blocking_findings"):
                extra.append("blocking_findings=%s" % ev.get("blocking_findings"))
            if ev.get("missing_questions"):
                extra.append("missing_questions=%s" % ",".join(str(x) for x in ev.get("missing_questions")))
            if ev.get("goals_missing"):
                extra.append("goals_missing=%s" % ",".join(str(x) for x in ev.get("goals_missing")))
            if extra:
                parts.append("（" + "；".join(extra) + "）")
            if ux_stale or "STALE_DIGEST" in " ".join(str(x) for x in reasons):
                if "STALE_DIGEST" not in " ".join(parts):
                    parts.append("STALE_DIGEST")
            detail = "ux-review.json 未通过：" + " ".join(parts) if parts else "ux-review.json 未通过"
            # ensure total/min score marked
            if "total_score" not in detail.lower() and "总分" not in detail:
                detail += "（总分 %d / 最低 %d）" % (ux_total, ux_min)
            else:
                if "总分" not in detail:
                    detail += "（总分 %d / 最低 %d）" % (ux_total, ux_min)
            fix = "用 /factory-ux 与 fac ui ux check <ux-review.json> --stage design --mod-dir <mod_dir> --trace <goal-trace.json> --root . 补齐设计期 ux-review.json"
            missing.append({
                "item": "ux_review",
                "detail": detail,
                "fix": fix,
            })

    result = {"module": module, "ok": not missing, "missing": missing, "ux": {"ok": ux_ok, "total_score": ux_total, "min_score": ux_min, "stale_digest": ux_stale}}
    return result


def cmd_freeze(opts, pos):
    as_json = bool(opts.get("--json"))
    if len(pos) != 1:
        return common.usage_error("freeze 要写一个 <模块或工作树>", as_json)
    target = pos[0]
    root = resolve_freeze_root(opts.get("--root"), target)
    why = common.bypass_reason(root)
    if why:
        common.emit(as_json, {"ok": True, "bypass": why, "root": str(root)}, ["放行：" + why])
        return 0
    worktree_mode = is_worktree_target(target)
    only = opts.get("--module")
    if worktree_mode:
        modules = discover_modules(root, only)
        glob_missing = []
        if not modules:
            glob_missing.append("缺 .factory/design/ 下的模块设计包（目录为空或不存在）")
    else:
        modules = [only or target]
        glob_missing = []
    results = [check_freeze_module(root, m) for m in modules]
    ok = not glob_missing and all(r["ok"] for r in results) and (bool(modules) or not worktree_mode)
    miss_flat = list(glob_missing)
    for r in results:
        for m in r["missing"]:
            miss_flat.append("[%s] %s" % (r["module"], m["detail"]))
    data = {"ok": ok, "bypass": None, "root": str(root), "modules": results, "missing": miss_flat}
    if ok:
        lines = ["设计冻结核验通过：%s（tokens、states.md 6 态、参考样板、goal-trace.json、设计期 ux-review.json 已核验、.factory/ui.tsv 定稿齐备）" % "、".join(modules)]
    else:
        lines = ["设计冻结核验未通过："]
        for g in glob_missing:
            lines.append("  - %s" % g)
        for r in results:
            for m in r["missing"]:
                lines.append("  - [%s] %s；补：%s" % (r["module"], m["detail"], m["fix"]))
        lines.append("补救：按上面每项的“补”补齐后重跑 fac ui gate freeze。")
    common.emit(as_json, data, lines)
    return 0 if ok else 2
