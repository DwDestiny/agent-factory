#!/usr/bin/env python3
# Input: review.json / goal-trace.json / design module dirs and CLI args
# Output: deterministic UX score verification, digest, trace validation, CLI subcommands
# Pos: scripts/ui/ux.py (fac ui ux entry)
"""体验标准硬闸：泳道目标追踪（init-trace/validate-trace）、对抗评分回执核验（check）与摘要（digest）。"""
import argparse
import hashlib
import json
import math
import os
import re
import stat
import subprocess
import sys
from pathlib import Path

_HERE = Path(__file__).resolve().parent
if str(_HERE / "gate_lib") not in sys.path:
    sys.path.insert(0, str(_HERE / "gate_lib"))
if str(_HERE.parent) not in sys.path:
    sys.path.insert(0, str(_HERE.parent))
from common import bypass_reason, setting, ancestor_root  # noqa: E402
import forms  # noqa: E402   # scripts/forms.py：严重度别名只认那一份，这里不另写

DEFAULT_MIN_SCORE = 85
DEFAULT_DIM_MIN_RATIO = 0.75
UI_DIMENSIONS = {"D1_goal": 18, "D2_flow": 16, "D3_copy": 16, "D4_ux": 15, "D5_visual": 15, "D6_reality": 20}
CLI_DIMENSIONS = {"D1_goal": 35, "D2_flow": 35, "D3_copy": 30}
VETO_CODES = ("V1", "V2", "V3", "V4", "V5", "V6", "V7", "V8", "V9", "V10")
UI_QUESTIONS = ("Q1", "Q2", "Q3", "Q4", "Q5", "Q6", "Q7", "Q8", "Q9", "Q10")
CLI_QUESTIONS = ("Q1", "Q2", "Q3", "Q8", "Q9")

_DESIGN_FILES = {"tokens.json", "tokens.css", "states.md", "goal-trace.json", "host.json"}
_SKIP_DIRS = {".git", "__pycache__"}


def _warn(msg):
    print("ux: " + msg, file=sys.stderr)


def resolve_min_score(*, root=None, explicit=None):
    raw = None
    if explicit is not None:
        raw = explicit
    else:
        if root is not None:
            raw = setting(root, "FAC_UX_MIN_SCORE")
        else:
            raw = os.environ.get("FAC_UX_MIN_SCORE")
    if raw is None or str(raw).strip() == "":
        return DEFAULT_MIN_SCORE
    s = str(raw).strip()
    try:
        v = int(s)
    except (TypeError, ValueError):
        _warn("FAC_UX_MIN_SCORE 非法值 %r，退回默认 %d" % (s, DEFAULT_MIN_SCORE))
        return DEFAULT_MIN_SCORE
    if v < DEFAULT_MIN_SCORE:
        _warn("最低分 %s 低于硬线 %d，钳位为 %d（只能提档，不能降档）" % (s, DEFAULT_MIN_SCORE, DEFAULT_MIN_SCORE))
        return DEFAULT_MIN_SCORE
    if v > 100:
        _warn("FAC_UX_MIN_SCORE 超出范围 %r，退回默认 %d" % (s, DEFAULT_MIN_SCORE))
        return DEFAULT_MIN_SCORE
    return v


def compute_design_digest(*, mod_dir):
    mod = Path(mod_dir)
    if os.path.islink(str(mod)):
        return {"ok": False, "digest": "", "files": [], "errors": ["模块目录本身是软链接，按 fail-closed 拒绝：%s" % mod_dir]}
    if not mod.parent.exists() or not mod.exists() or not mod.is_dir():
        return {"ok": False, "digest": "", "files": [], "errors": ["模块目录不存在或不是目录：%s" % mod_dir]}
    try:
        mod_res = mod.resolve()
    except OSError:
        mod_res = mod

    def _outside(path):
        try:
            real = os.path.realpath(str(path))
        except OSError:
            return True
        try:
            Path(real).relative_to(mod_res)
        except ValueError:
            return True
        return False

    def _fail(msg):
        return {"ok": False, "digest": "", "files": [], "errors": [msg]}

    entries = []
    try:
        for dirpath, dirnames, filenames in os.walk(mod, followlinks=False):
            dp = Path(dirpath)
            dirnames[:] = [dn for dn in dirnames if dn not in _SKIP_DIRS]
            for dn in list(dirnames):
                full = dp / dn
                if not os.path.islink(full):
                    continue
                rel = full.relative_to(mod).as_posix()
                if not os.path.exists(full):
                    return _fail("软链接目标不存在（断链）：%s" % rel)
                if _outside(full):
                    return _fail("软链接目录指向模块目录外部：%s" % rel)
                try:
                    target = os.readlink(str(full))
                except OSError as exc:
                    return _fail("读取软链接失败：%s（%s）" % (rel, exc))
                dirnames.remove(dn)
                entries.append((rel, "L", target.encode("utf-8", "surrogateescape")))
            for fn in filenames:
                full = dp / fn
                rel = full.relative_to(mod).as_posix()
                if rel == "ux-review.json" or fn == ".DS_Store":
                    continue
                if os.path.islink(full):
                    if not os.path.exists(full):
                        return _fail("软链接目标不存在（断链）：%s" % rel)
                    if _outside(full):
                        return _fail("软链接指向模块目录外部：%s" % rel)
                    try:
                        target = os.readlink(str(full))
                    except OSError as exc:
                        return _fail("读取软链接失败：%s（%s）" % (rel, exc))
                    entries.append((rel, "L", target.encode("utf-8", "surrogateescape")))
                    continue
                try:
                    st = os.lstat(str(full))
                except OSError as exc:
                    return _fail(str(exc))
                if not stat.S_ISREG(st.st_mode):
                    return _fail("非普通文件：%s" % rel)
                try:
                    data = full.read_bytes()
                except OSError as exc:
                    return _fail(str(exc))
                entries.append((rel, "F", data))
    except OSError as exc:
        return _fail(str(exc))

    entries.sort(key=lambda item: item[0])
    h = hashlib.sha256()
    for rel, kind, data in entries:
        h.update(kind.encode("utf-8"))
        h.update(b"\0")
        h.update(rel.encode("utf-8"))
        h.update(b"\0")
        h.update(data)
        h.update(b"\0")
    rels = [rel for rel, _, _ in entries]
    return {"ok": True, "digest": h.hexdigest(), "files": rels, "errors": []}


def validate_goal_trace(*, trace_path):
    result = {"ok": False, "module": "", "source": "", "goal_ids": [], "in_scope_ids": [], "glossary": {}, "errors": [], "has_placeholder": False, "warnings": []}
    errors = []
    try:
        data = json.loads(Path(trace_path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        errors.append("读取/解析失败：%s" % exc)
        result["errors"] = errors
        return result
    if not isinstance(data, dict):
        errors.append("必须是 JSON 对象")
        result["errors"] = errors
        return result
    if not (type(data.get("v")) is int and data.get("v") == 1):
        errors.append("v 必须为 1")
    module = data.get("module")
    if not isinstance(module, str) or module.strip() == "":
        errors.append("module 必须是非空字符串")
        module = ""
    source = data.get("source")
    if source not in ("map.md", "goal.md"):
        errors.append("source 必须是 map.md 或 goal.md")
        source = ""
    goals = data.get("goals")
    if not isinstance(goals, list) or len(goals) == 0:
        errors.append("goals 必须是非空列表")
        goals = []
    ids = []
    seen = set()
    in_scope_ids = []
    has_placeholder = False
    for idx, g in enumerate(goals):
        if not isinstance(g, dict):
            errors.append("goals[%d] 必须是对象" % idx)
            continue
        gid = g.get("id")
        if not isinstance(gid, str) or gid.strip() == "":
            errors.append("goals[%d].id 必须是非空字符串" % idx)
            continue
        if gid in seen:
            errors.append("目标 id 重复：%s" % gid)
            continue
        seen.add(gid)
        ids.append(gid)
        for field in ("system", "role", "action", "handoff"):
            val = g.get(field)
            if not isinstance(val, str) or val.strip() == "":
                errors.append("goals[%d].%s 必须是非空字符串" % (idx, field))
        in_scope = g.get("in_scope", True)
        if in_scope is not False:
            in_scope_ids.append(gid)
            if (g.get("system") == "系统" and g.get("role") == "用户"
                    and g.get("action") == "完成核心任务" and g.get("handoff") == "下一步"):
                has_placeholder = True
            ep = g.get("entry_pages")
            fm = g.get("feature_maps")
            if not (isinstance(ep, list) and ep and all(isinstance(x, str) and x.strip() for x in ep)):
                errors.append("goals[%d].entry_pages 必须是非空字符串列表" % idx)
            if not (isinstance(fm, list) and fm and all(isinstance(x, str) and x.strip() for x in fm)):
                errors.append("goals[%d].feature_maps 必须是非空字符串列表" % idx)
    glossary = data.get("glossary", {})
    if glossary is None:
        glossary = {}
    if not isinstance(glossary, dict) or not all(isinstance(k, str) and isinstance(v, str) for k, v in glossary.items()):
        errors.append("glossary 必须是 {str: str} 字典")
        glossary = {}
    if not in_scope_ids:
        errors.append("goals 中必须至少包含一条 in_scope 目标")
    warnings = []
    if has_placeholder:
        warnings.append("goal-trace.json 仍是 init-trace 默认占位模板，请把占位目标改写成真实泳道目标（system/role/action/handoff）")
    result["module"] = module
    result["source"] = source
    result["goal_ids"] = ids
    result["in_scope_ids"] = in_scope_ids
    result["glossary"] = glossary
    result["errors"] = errors
    result["has_placeholder"] = has_placeholder
    result["warnings"] = warnings
    result["ok"] = len(errors) == 0
    return result


def _is_number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)


def _parse_questions(qa):
    answered = {}
    if isinstance(qa, dict):
        for k, v in qa.items():
            if isinstance(v, dict):
                answered[k] = v.get("answer")
            else:
                answered[k] = v
    elif isinstance(qa, list):
        for item in qa:
            if isinstance(item, dict):
                qid = item.get("id") or item.get("qid") or item.get("question")
                if qid is not None:
                    answered[qid] = item.get("answer")
    return answered


def evaluate_review(*, review_path, root=None, stage=None, min_score=None, mod_dir=None, expected_digest=None, expected_sha=None, expected_round=None, trace_path=None, cli_mode=False, respect_bypass=True):
    rp = Path(review_path)
    if root is None:
        root = ancestor_root(rp)
    root = Path(root)
    ms = resolve_min_score(root=root, explicit=min_score)
    dims_std = CLI_DIMENSIONS if cli_mode else UI_DIMENSIONS
    required_questions = CLI_QUESTIONS if cli_mode else UI_QUESTIONS

    base = {
        "ok": False, "bypass": "", "stage": stage, "cli_mode": cli_mode,
        "total_score": 0, "min_score": ms, "dim_min_ratio": DEFAULT_DIM_MIN_RATIO,
        "dimensions": {}, "weak_dims": [], "vetos": [], "blocking_findings": 0,
        "goals_missing": [], "missing_questions": [], "stale_digest": False,
        "reasons": [], "target_digest": "", "head_sha": "", "round": "",
    }

    reasons = []
    # read review first: bypass must never skip validation of the review file itself
    try:
        data = json.loads(rp.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        reasons.append("读取/解析 review 失败：%s" % exc)
        data = None

    if not isinstance(data, dict):
        if data is not None:
            reasons.append("review 必须是 JSON 对象")
        data = {}

    # v
    if not (type(data.get("v")) is int and data.get("v") == 1):
        reasons.append("v 必须为 1")

    rstage = data.get("stage")
    if rstage not in ("design", "product"):
        reasons.append("stage 必须是 design 或 product")
    if stage is not None and rstage != stage:
        reasons.append("stage 参数与 review 不一致")
    if reasons:
        out = dict(base)
        out["reasons"] = reasons
        out["stage"] = rstage if rstage in ("design", "product") else stage
        return out

    # bypass：仅核对 JSON 结构 v==1 且 stage=="design"，在非 cli_mode 且未传 --no-bypass 时对 FAC_UI=no/FAC_UI_DESIGN=off 旁路放行
    if rstage == "design" and respect_bypass and not cli_mode:
        reason = bypass_reason(root)
        if reason:
            out = dict(base)
            out["ok"] = True
            out["bypass"] = reason
            out["stage"] = "design"
            return out

    effective_stage = rstage
    stage = rstage

    # dimensions
    dims = data.get("dimensions")
    if not isinstance(dims, dict):
        reasons.append("dimensions 必须是对象")
        dims = {}
    for k, w in dims_std.items():
        if k not in dims:
            reasons.append("缺少维度 %s" % k)
            continue
        d = dims[k]
        if not isinstance(d, dict):
            reasons.append("%s 必须是对象" % k)
            continue
        if d.get("max") != w:
            reasons.append("%s 的 max 必须为 %d" % (k, w))
        score = d.get("score")
        if not _is_number(score):
            reasons.append("%s 的 score 必须是数值" % k)
        else:
            if score < 0 or score > w:
                reasons.append("%s 的 score 超出范围" % k)
        ev = d.get("evidence")
        if not isinstance(ev, str) or ev.strip() == "":
            reasons.append("%s 的 evidence 必须是非空字符串" % k)

    # vetos
    vetos = data.get("vetos", [])
    if not isinstance(vetos, list):
        reasons.append("vetos 必须是列表")
        vetos = []
    for v in vetos:
        if v not in VETO_CODES:
            reasons.append("未知 veto 码：%s" % v)
    veto_triggered = bool(data.get("veto_triggered", False))

    # findings
    findings = data.get("findings", [])
    if not isinstance(findings, list):
        reasons.append("findings 必须是列表")
        findings = []
    blocking_findings = 0
    for idx, f in enumerate(findings):
        if not isinstance(f, dict):
            reasons.append("findings 项必须是对象")
            continue
        raw_sev = f.get("severity")
        sev = forms.canonical_severity(raw_sev)
        if sev is None:
            reasons.append("findings[%d] 的 severity 非法或缺失：%r" % (idx, raw_sev))
        elif sev in ("阻断", "中"):
            blocking_findings += 1

    # goals
    goals_checked = data.get("goals_checked", [])
    if not isinstance(goals_checked, list):
        reasons.append("goals_checked 必须是列表")
        goals_checked = []
    goals_missing = data.get("goals_missing", [])
    if not isinstance(goals_missing, list):
        reasons.append("goals_missing 必须是列表")
        goals_missing = []
    if not goals_checked:
        reasons.append("goals_checked 不能为空")
    if goals_missing:
        reasons.append("goals_missing 非空")

    # trace validation for design
    in_scope_ids = []
    design_trace_invalid = False
    design_trace_missing = False
    if trace_path is not None or (effective_stage == "design"):
        # infer trace path
        tp = trace_path
        if tp is None and effective_stage == "design":
            # same dir goal-trace.json, else module dir goal-trace.json
            cand = rp.parent / "goal-trace.json"
            if cand.exists():
                tp = cand
            elif mod_dir is not None and (Path(mod_dir) / "goal-trace.json").exists():
                tp = Path(mod_dir) / "goal-trace.json"
        if tp is not None and Path(tp).exists():
            tr = validate_goal_trace(trace_path=tp)
            if not tr["ok"]:
                if effective_stage == "design":
                    design_trace_invalid = True
                for e in tr["errors"]:
                    reasons.append("goal-trace: " + e)
            in_scope_ids = tr.get("in_scope_ids", [])
            # check all in_scope in goals_checked
            for gid in in_scope_ids:
                if gid not in goals_checked:
                    reasons.append("目标未检查：%s" % gid)
        elif effective_stage == "design":
            design_trace_invalid = True
            design_trace_missing = True
    if trace_path is not None and not Path(trace_path).exists():
        reasons.append("trace_path 不存在")
        if effective_stage == "design":
            design_trace_invalid = True
            design_trace_missing = True
    if design_trace_invalid:
        reasons.insert(0, "设计期必须提供有效的 goal-trace.json")

    # questions
    qa = data.get("questions_answered", {})
    answered = _parse_questions(qa)
    required = list(required_questions)
    missing_questions = []
    for q in required:
        val = answered.get(q)
        if not (isinstance(val, str) and val.strip() != ""):
            missing_questions.append(q)
    if missing_questions:
        reasons.append("缺少必答题或答案为空：%s" % ",".join(missing_questions))

    # vetos empty required
    if vetos:
        reasons.append("vetos 非空")
    if veto_triggered:
        reasons.append("veto_triggered 为真")

    # blocking findings must 0
    if blocking_findings > 0:
        reasons.append("存在阻断级 finding")

    # goals_missing empty already

    # dim min ratio & total
    weak_dims = []
    total = 0
    for k, w in dims_std.items():
        d = dims.get(k) if isinstance(dims, dict) else None
        if isinstance(d, dict) and _is_number(d.get("score")):
            sc = d["score"]
            total += sc
            if sc * 4 < w * 3:
                weak_dims.append(k)
    # if dimensions invalid, total may be partial; still compute

    if weak_dims:
        reasons.append("存在未达 75%% 的维度：%s" % ",".join(weak_dims))

    # min score
    if total < ms:
        reasons.append("总分 %d < 最低 %d" % (total, ms))

    # stage bindings
    target_digest = data.get("target_digest", "")
    head_sha = data.get("head_sha", "")
    rnd = data.get("round", "")
    if not isinstance(target_digest, str):
        target_digest = ""
    if not isinstance(head_sha, str):
        head_sha = ""
    if not isinstance(rnd, str):
        rnd = ""
    stale_digest = False

    estage = effective_stage
    if estage == "design":
        if not (isinstance(target_digest, str) and re.fullmatch(r"[0-9a-fA-F]{64}", target_digest)):
            reasons.append("target_digest 必须是 64 位十六进制")
        if not design_trace_missing:
            # determine mod_dir for digest; must fail-closed if none
            md = mod_dir
            if md is None:
                # same dir contains design files?
                try:
                    if any((rp.parent / f).exists() for f in _DESIGN_FILES) or (rp.parent / "golden").is_dir():
                        md = rp.parent
                except OSError:
                    md = None
            real_digest = None
            if md is not None:
                dg = compute_design_digest(mod_dir=md)
                if dg.get("ok") and dg.get("files"):
                    real_digest = str(dg["digest"])
                else:
                    stale_digest = True
                    reasons.append("STALE_DIGEST")
                    for e in dg.get("errors", []):
                        reasons.append("design digest: " + e)
            else:
                stale_digest = True
                reasons.append("STALE_DIGEST")
                reasons.append("设计期缺少包含设计文件的模块目录，无法核对摘要")
            if real_digest is not None:
                if not target_digest or target_digest.lower() != real_digest.lower():
                    stale_digest = True
                    reasons.append("STALE_DIGEST")
                if expected_digest is not None and target_digest.lower() != str(expected_digest).lower():
                    stale_digest = True
                    reasons.append("STALE_DIGEST")
    elif estage == "product":
        if not (isinstance(head_sha, str) and re.fullmatch(r"[0-9a-fA-F]{7,40}", head_sha)):
            reasons.append("head_sha 必须是 7-40 位十六进制")
        if not (isinstance(rnd, str) and rnd.strip() != ""):
            reasons.append("round 必须非空")
        want_sha = expected_sha
        if want_sha is None:
            head = ""
            if root is not None:
                try:
                    head = subprocess.check_output(
                        ["git", "-C", str(root), "rev-parse", "HEAD"],
                        stderr=subprocess.DEVNULL, text=True, timeout=10,
                    ).strip()
                except (OSError, subprocess.SubprocessError):
                    head = ""
            if re.fullmatch(r"[0-9a-fA-F]{7,40}", head):
                want_sha = head
            else:
                reasons.append("产品期无法核对 head_sha：当前目录不是有效 git 仓库且未传 --expect-sha")
        if want_sha is not None:
            a = head_sha.lower()
            b = str(want_sha).lower()
            oksha = (a == b)
            if not oksha and len(a) >= 7 and len(b) >= 7:
                oksha = a.startswith(b) or b.startswith(a)
            if not oksha:
                reasons.append("head_sha 不匹配")
        if expected_round is not None:
            if rnd != expected_round:
                reasons.append("round 不匹配")

    # ok if no reasons
    ok = (len(reasons) == 0)

    out = dict(base)
    out.update({
        "ok": ok,
        "bypass": "",
        "stage": estage,
        "cli_mode": cli_mode,
        "total_score": total,
        "min_score": ms,
        "dim_min_ratio": DEFAULT_DIM_MIN_RATIO,
        "dimensions": dims if isinstance(dims, dict) else {},
        "weak_dims": weak_dims,
        "vetos": vetos,
        "blocking_findings": blocking_findings,
        "goals_missing": goals_missing,
        "missing_questions": missing_questions,
        "stale_digest": stale_digest,
        "reasons": reasons,
        "target_digest": target_digest,
        "head_sha": head_sha,
        "round": rnd,
    })
    return out


def _print_result(res, as_json):
    if as_json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        print("ok=%s stage=%s total=%s min=%s" % (res.get("ok"), res.get("stage"), res.get("total_score"), res.get("min_score")))
        if res.get("bypass"):
            print("bypass: " + res["bypass"])
        for r in res.get("reasons", []):
            print("reason: " + r)


def cmd_check(args):
    path = Path(args.path)
    root = Path(args.root) if args.root else None
    if path.is_dir():
        review_path = path / "ux-review.json"
        mod_dir = Path(args.mod_dir) if args.mod_dir else path
    else:
        review_path = path
        mod_dir = Path(args.mod_dir) if args.mod_dir else None
    if root is None:
        root = ancestor_root(review_path if review_path.exists() else path)
    trace_path = Path(args.trace) if args.trace else None
    if trace_path is None and mod_dir is not None:
        cand = Path(mod_dir) / "goal-trace.json"
        if cand.exists():
            trace_path = cand
    res = evaluate_review(
        review_path=review_path,
        root=root,
        stage=args.stage,
        min_score=args.min_score,
        mod_dir=mod_dir,
        expected_digest=args.expect_digest,
        expected_sha=args.expect_sha,
        expected_round=args.expect_round,
        trace_path=trace_path,
        cli_mode=bool(args.cli_mode),
        respect_bypass=not bool(args.no_bypass),
    )
    _print_result(res, args.json)
    return 0 if res.get("ok") else 2


def cmd_digest(args):
    mod_dir = Path(args.mod_dir) if args.mod_dir else Path(args.path)
    root = Path(args.root) if args.root else ancestor_root(mod_dir)
    res = compute_design_digest(mod_dir=mod_dir)
    if args.json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        print("ok=%s digest=%s files=%d" % (res["ok"], res["digest"], len(res["files"])))
        for e in res.get("errors", []):
            print("error: " + e)
    return 0 if res.get("ok") else 2


def cmd_validate_trace(args):
    path = Path(args.path)
    root = Path(args.root) if args.root else ancestor_root(path)
    res = validate_goal_trace(trace_path=path)
    if args.json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        print("ok=%s module=%s goals=%d" % (res["ok"], res["module"], len(res["goal_ids"])))
        for w in res.get("warnings", []):
            print("warning: " + w)
        for e in res.get("errors", []):
            print("error: " + e)
    return 0 if res.get("ok") else 2


def cmd_init_trace(args):
    module = args.module
    source = args.source or "map.md"
    out = {
        "v": 1,
        "module": module,
        "source": source,
        "goals": [
            {
                "id": "G1",
                "system": "系统",
                "role": "用户",
                "action": "完成核心任务",
                "handoff": "下一步",
                "in_scope": True,
                "entry_pages": ["index"],
                "feature_maps": ["main"],
            }
        ],
        "glossary": {},
    }
    text = json.dumps(out, ensure_ascii=False, indent=2)
    if args.out:
        p = Path(args.out)
        if os.path.lexists(str(p)) and not getattr(args, "force", False):
            msg = "目标文件已存在：%s（为防覆盖手工填写的目标链路已拒绝；确认覆盖请加 --force）" % args.out
            if args.json:
                print(json.dumps({"ok": False, "error": msg, "out": str(p)}, ensure_ascii=False))
            else:
                print(msg)
            return 2
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text + "\n", encoding="utf-8")
        if args.json:
            print(json.dumps({"ok": True, "out": str(p)}, ensure_ascii=False))
        else:
            print("written: " + str(p))
    else:
        if args.json:
            print(text)
        else:
            print(text)
    return 0


def cmd_schema(args):
    kind = args.kind or "all"
    schema = {}
    if kind in ("review", "all"):
        schema["review"] = {
            "v": 1,
            "stage": "design|product",
            "dimensions": "object of dim-> {max,score,evidence}",
            "total_score": "ignored (recomputed)",
            "pass": "ignored",
            "verdict": "ignored",
            "vetos": "list",
            "veto_triggered": "bool",
            "findings": "list of {severity,...}",
            "goals_checked": "list",
            "goals_missing": "list",
            "questions_answered": "object/list with answer",
            "target_digest": "64 hex (design)",
            "head_sha": "7-40 hex (product)",
            "round": "string (product)",
        }
    if kind in ("trace", "all"):
        schema["trace"] = {
            "v": 1,
            "module": "non-empty string",
            "source": "map.md|goal.md",
            "goals": "list of {id,system,role,action,handoff,in_scope,entry_pages,feature_maps}",
            "glossary": "{str:str}",
        }
    if kind == "all":
        schema["constants"] = {
            "DEFAULT_MIN_SCORE": DEFAULT_MIN_SCORE,
            "DEFAULT_DIM_MIN_RATIO": DEFAULT_DIM_MIN_RATIO,
            "UI_DIMENSIONS": UI_DIMENSIONS,
            "CLI_DIMENSIONS": CLI_DIMENSIONS,
        }
    print(json.dumps(schema, ensure_ascii=False, indent=2))
    return 0


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    parser = argparse.ArgumentParser(prog="ux")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_check = sub.add_parser("check")
    p_check.add_argument("path")
    p_check.add_argument("--stage", choices=["design", "product"], default=None)
    p_check.add_argument("--min-score", dest="min_score", type=int, default=None)
    p_check.add_argument("--trace", default=None)
    p_check.add_argument("--mod-dir", dest="mod_dir", default=None)
    p_check.add_argument("--expect-digest", dest="expect_digest", default=None)
    p_check.add_argument("--expect-sha", dest="expect_sha", default=None)
    p_check.add_argument("--expect-round", dest="expect_round", default=None)
    p_check.add_argument("--cli-mode", dest="cli_mode", action="store_true")
    p_check.add_argument("--no-bypass", dest="no_bypass", action="store_true")
    p_check.add_argument("--root", default=None)
    p_check.add_argument("--json", action="store_true")

    p_digest = sub.add_parser("digest")
    p_digest.add_argument("path", nargs="?")
    p_digest.add_argument("--mod-dir", dest="mod_dir", default=None)
    p_digest.add_argument("--root", default=None)
    p_digest.add_argument("--json", action="store_true")

    p_vt = sub.add_parser("validate-trace")
    p_vt.add_argument("path")
    p_vt.add_argument("--root", default=None)
    p_vt.add_argument("--json", action="store_true")

    p_it = sub.add_parser("init-trace")
    p_it.add_argument("module")
    p_it.add_argument("--out", default=None)
    p_it.add_argument("--source", choices=["map.md", "goal.md"], default="map.md")
    p_it.add_argument("--force", action="store_true")
    p_it.add_argument("--root", default=None)
    p_it.add_argument("--json", action="store_true")

    p_schema = sub.add_parser("schema")
    p_schema.add_argument("--kind", choices=["review", "trace", "all"], default="all")
    p_schema.add_argument("--json", action="store_true")

    ns = parser.parse_args(argv)
    # dispatch
    if ns.cmd == "check":
        return cmd_check(ns)
    if ns.cmd == "digest":
        if ns.path is None and ns.mod_dir is None:
            parser.error("digest 需要模块目录")
        if ns.mod_dir is None:
            ns.mod_dir = ns.path
        return cmd_digest(ns)
    if ns.cmd == "validate-trace":
        return cmd_validate_trace(ns)
    if ns.cmd == "init-trace":
        return cmd_init_trace(ns)
    if ns.cmd == "schema":
        return cmd_schema(ns)
    return 2


if __name__ == "__main__":
    sys.exit(main())
