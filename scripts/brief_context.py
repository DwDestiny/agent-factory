"""工厂泵生成任务书的上下文助手：界面接入判定与上轮 findings 摘录（纯标准库）。"""

import json
import os
import re

MAX_EXCERPT_BYTES = 2500
MARKS = ("[阻断]", "[中]")
REVIEW_STEPS = ("审查", "验收", "界面走查", "走查")


def _config_value(root, key):
    """读项目 .factory/config 里的一个键（只按文本读，不执行）。"""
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
                    return v.strip().strip("\"'")
    except OSError:
        pass
    return ""


def _design_flag(value):
    v = (value or "").strip().lower()
    if v in ("on", "yes", "true", "1"):
        return True
    if v in ("off", "no", "false", "0"):
        return False
    return None


def uigate_design_active(root, wt=""):
    """是否已接入界面设计仓：.factory/design/、.factory/ui.tsv、.factory/ui-host.json 任一存在，或显式 FAC_UI_DESIGN=on。

    判定顺序与 scripts/fac 的界面硬闸同源：环境变量优先，其次项目 .factory/config；显式 off 直接关闭。
    """
    flag = _design_flag(os.environ.get("FAC_UI_DESIGN"))
    if flag is not None:
        return flag
    for base in (root, wt):
        if not base:
            continue
        flag = _design_flag(_config_value(base, "FAC_UI_DESIGN"))
        if flag is not None:
            return flag
    for base in (root, wt):
        if not base:
            continue
        b = os.fspath(base)
        if os.path.isdir(os.path.join(b, ".factory", "design")):
            return True
        for rel in (".factory/ui.tsv", ".factory/ui-host.json"):
            if os.path.isfile(os.path.join(b, rel)):
                return True
    return False


def _factory_bases(fd):
    out = []
    if not fd:
        return out
    p = os.fspath(fd)
    if not p:
        return out
    for cand in (p, os.path.join(p, "_tmp", "factory")):
        if cand and cand not in out:
            out.append(cand)
    return out


def _job_dirs(bases, thing, step, round_no):
    if not thing:
        return []
    step = "走查" if step == "界面走查" else step
    if step == "验收" and int(round_no or 1) < 2:
        suffixes = ("-审查", "-review")
    else:
        suffixes = ("-审查", "-review", "-验收", "-accept", "-走查", "-界面走查")
    out = []
    for base in bases:
        if not os.path.isdir(base):
            continue
        for suf in suffixes:
            d = os.path.join(base, thing + suf)
            if os.path.isdir(d) and d not in out:
                out.append(d)
    return out


def _read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def _redact(text):
    s = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", "", str(text or ""))
    pats = [
        r"(?s)-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY(?: BLOCK)?-----.*?(?:-----END (?:[A-Z0-9 ]+ )?PRIVATE KEY(?: BLOCK)?-----|\Z)",
        r"github_pat_[A-Za-z0-9_]{10,}",
        r"gh[pousr]_[A-Za-z0-9]{10,}",
        r"glpat-[A-Za-z0-9_-]{8,}",
        r"sk_(?:live|test)_[A-Za-z0-9]{8,}",
        r"ok_(?:live|test)_[A-Za-z0-9]{8,}",
        r"sk-[A-Za-z0-9_-]{6,}",
        r"npm_[A-Za-z0-9]{10,}",
        r"(?:AKIA|ASIA)[0-9A-Z]{16}",
        r"AIza[0-9A-Za-z_-]{20,}",
        r"xox[abprs]-[0-9A-Za-z-]{10,}",
        r"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY(?: BLOCK)?-----",
        r"(?i)\b(password|passwd|secret|token|api[_-]?key)\b\s*[:=]\s*\S{6,}",
        r"(?i)(authorization\s*[:=]\s*|bearer\s+)[A-Za-z0-9._~+/=-]{6,}",
        r"://[^/\s@:]+:[^/\s@]+@",
    ]
    for pat in pats:
        s = re.sub(pat, "[已脱敏]", s)
    return s


def _clip(text):
    data = text.encode("utf-8", "replace")
    if len(data) <= MAX_EXCERPT_BYTES:
        return text
    return data[:MAX_EXCERPT_BYTES].decode("utf-8", "ignore")


def _lines_from_stdout(text, findings, conclusions):
    fence = False
    for raw in text.splitlines():
        s = raw.strip()
        if s.startswith("```") or s.startswith("~~~"):
            fence = not fence
            continue
        if fence or not s:
            continue
        body = re.sub(r"^(?:[-*+]|\d+[.)])\s*", "", s)
        body = re.sub(r"^\*\*", "", body)
        if body.startswith("[阻断]") or body.startswith("[中]") or re.search(r"\[(?:阻断|中)\]", s):
            findings.append(s)
        if re.match(r"^(?:\*\*)?(?:结论|verdict|VERDICT)\s*[:：]", s):
            conclusions.append(s)
        elif re.match(r"^(?:VERIFIED|NOT_VERIFIED|INCONCLUSIVE)(?:\s|$)", s):
            conclusions.append("结论：" + s.split()[0])


def _lines_from_result(data, findings, conclusions):
    if not isinstance(data, dict):
        return
    status = data.get("status")
    if isinstance(status, str) and status.strip():
        conclusions.append("结论：" + status.strip())
    why = data.get("why")
    if isinstance(why, str) and why.strip():
        conclusions.append("原因：" + " ".join(why.split())[:300])
    for f in data.get("findings") or []:
        if not isinstance(f, dict):
            continue
        sev = str(f.get("severity") or "")
        if sev not in ("阻断", "中"):
            continue
        line = "[{}] {}：{}".format(sev, f.get("where") or "", f.get("what") or "")
        if f.get("expect"):
            line += "；应该：{}".format(f.get("expect"))
        findings.append(line)


def _reviews_rows(base):
    text = _read_text(os.path.join(base, "reviews.tsv"))
    for line in text.splitlines():
        if not line.strip():
            continue
        parts = line.split("\t")
        if len(parts) >= 4:
            yield parts


def _scan(base, thing, step, round_no):
    findings, conclusions = [], []
    seen = False
    step_norm = "走查" if step == "界面走查" else step
    review_only = step_norm == "验收" and int(round_no or 1) < 2
    for d in _job_dirs([base], thing, step, round_no):
        is_review = d.endswith(("-审查", "-review"))
        if review_only and not is_review:
            continue
        for dp, dns, fns in os.walk(d):
            dns.sort()
            for fn in sorted(fns):
                p = os.path.join(dp, fn)
                if fn in ("stdout.txt", "stdout.md"):
                    seen = True
                    _lines_from_stdout(_read_text(p), findings, conclusions)
                elif fn == "result.json":
                    seen = True
                    try:
                        with open(p, encoding="utf-8", errors="replace") as f:
                            data = json.load(f)
                    except (OSError, ValueError):
                        data = None
                    _lines_from_result(data, findings, conclusions)
                elif fn in ("verdict", "verdict.txt", "verdict.md"):
                    seen = True
                    lines = [x.strip() for x in _read_text(p).splitlines() if x.strip()]
                    if lines:
                        first = lines[0].split()[0]
                        if first in ("VERIFIED", "NOT_VERIFIED", "INCONCLUSIVE"):
                            conclusions.append("结论：" + first)
                        else:
                            conclusions.append(lines[0])
                    for line in lines[1:]:
                        if line.startswith(("没过：", "结论：", "verdict：", "verdict:")):
                            conclusions.append(line)
    # reviews.tsv 里这条分支已落盘的审查结论（同名审查重派后报告挪进 old/ 也仍认得出）
    for base in _factory_bases(base):
        if not os.path.isdir(base):
            continue
        for parts in _reviews_rows(base):
            key, job, verdict = parts[0], parts[2] if len(parts) > 2 else "", parts[3] if len(parts) > 3 else ""
            if job in (thing + "-审查", thing + "-review") or key == "factory-" + thing:
                if review_only or step_norm in ("审查", "验收", "走查"):
                    seen = True
                    if verdict in ("YES", "NO"):
                        conclusions.append("结论：" + verdict)
    return findings, conclusions, seen


def prev_check_excerpt(fd, thing, step, round_no):
    """抽取上轮/同提交已落盘的 [阻断]/[中] findings 与结论摘录（脱敏截断 ≤2500 B）。

    - 审查 r2+、界面走查 r2+：抽取上轮已落盘的审查/验收/走查 findings 与结论；
    - 验收 r2+：同上；验收 r1：只有同提交已有审查结果时才摘录；
    - 找不到相关落盘产物返回空串；有产物但没有 findings 时给出明确提示。
    """
    if step not in REVIEW_STEPS or not thing:
        return ""
    try:
        rnd = int(round_no or 1)
    except (TypeError, ValueError):
        rnd = 1
    step_norm = "走查" if step == "界面走查" else step
    if step_norm in ("审查", "走查") and rnd < 2:
        return ""
    findings, conclusions, seen = [], [], False
    for base in _factory_bases(fd):
        if not os.path.isdir(base):
            continue
        f2, c2, s2 = _scan(base, thing, step, rnd)
        findings += f2
        conclusions += c2
        seen = seen or s2
    if not seen:
        return ""
    rows = []
    for x in findings + conclusions:
        x = x.strip()
        if x and x not in rows:
            rows.append(x)
    if not rows:
        excerpt = "上一轮没有 [阻断]/[中] findings。"
    else:
        excerpt = "\n".join(rows)
    return _clip(_redact(excerpt))


def goal_trace_summary(*, root, wt="", max_bytes=2000):
    """汇总 .factory/design/*/goal-trace.json 的核心目标链路与统一术语表（脱敏 + 字节限长）。"""
    def _scan(base):
        out = []
        if not base:
            return out
        d = os.path.join(os.fspath(base), ".factory", "design")
        if not os.path.isdir(d):
            return out
        try:
            names = sorted(n for n in os.listdir(d)
                           if not n.startswith(".") and os.path.isdir(os.path.join(d, n)))
        except OSError:
            return out
        for name in names:
            tp = os.path.join(d, name, "goal-trace.json")
            if os.path.isfile(tp):
                out.append((name, tp))
        return out

    traces = _scan(root)
    if not traces:
        traces = _scan(wt)

    blocks = []
    for mod_name, tp in traces:
        try:
            with open(tp, encoding="utf-8", errors="replace") as f:
                data = json.load(f)
        except (OSError, ValueError):
            continue
        if not isinstance(data, dict):
            continue
        if data.get("v") != 1:
            continue
        goals = data.get("goals")
        if not isinstance(goals, list) or not goals:
            continue
        module = data.get("module")
        if not isinstance(module, str) or not module.strip():
            module = mod_name
        source = data.get("source")
        if not isinstance(source, str):
            source = ""
        lines = []
        lines.append("模块：%s（来源：%s）" % (module, source if source else "未标"))
        in_scope_lines = []
        for g in goals:
            if not isinstance(g, dict):
                continue
            if g.get("in_scope", True) is False:
                continue
            gid = g.get("id")
            if not isinstance(gid, str) or not gid.strip():
                continue
            system = g.get("system", "")
            role = g.get("role", "")
            action = g.get("action", "")
            handoff = g.get("handoff", "")
            in_scope_lines.append("- %s: %s/%s — %s -> %s" % (gid, system, role, action, handoff))
        if in_scope_lines:
            lines.append("in_scope 目标：")
            lines.extend(in_scope_lines)
        glossary = data.get("glossary", {})
        if isinstance(glossary, dict) and glossary:
            terms = ["%s=%s" % (k, v) for k, v in glossary.items()]
            lines.append("术语：%s" % "；".join(terms))
        blocks.append("\n".join(lines))

    if not blocks:
        return ""
    text = "\n\n".join(blocks)
    text = _redact(text)
    data_b = text.encode("utf-8")
    if len(data_b) <= max_bytes:
        return text
    return data_b[:max_bytes].decode("utf-8", "ignore")
