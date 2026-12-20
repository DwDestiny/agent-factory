#!/usr/bin/env python3
# 视觉证据核验：manifest.json、measure.json、双宽截图与可选盲比回执 pair.json。
import json
import os
import re
from pathlib import Path

from . import common

BLOCK_KINDS = ("overlap", "overflow", "console-error", "page-error", "contrast")
BLOCK_LABELS = {
    "overlap": "重叠", "overflow": "溢出", "console-error": "控制台报错",
    "page-error": "页面报错", "contrast": "对比度违规",
    "clipped": "截断", "tap-size": "点击区域过小", "misaligned": "对齐不一",
}


def resolve_verify_root(explicit, evidence):
    if explicit:
        return Path(explicit).resolve()
    p = Path(evidence)
    if not p.is_dir():
        p = p.parent
    base = p.resolve()
    for d in [base] + list(base.parents):
        if common.has_marker(d):
            return d
    return base


def load_json_file(path):
    try:
        with path.open(encoding="utf-8-sig") as f:
            return json.load(f), None
    except FileNotFoundError:
        return None, "文件不存在"
    except Exception as e:
        return None, "不是合法的 JSON：%s" % e


def widths_from_name(name):
    base = os.path.basename(str(name))
    stem = os.path.splitext(base)[0]
    return [int(m.group(1)) for m in re.finditer(r"(?:^|[_-])(\d{3,4})(?=$|[_-])", stem)]


def width_value(v):
    if isinstance(v, bool):
        return []
    if isinstance(v, (list, tuple)):
        out = []
        for x in v:
            out.extend(width_value(x))
        return out
    if isinstance(v, (int, float)):
        w = int(v)
        return [w] if w > 0 else []
    s = str(v).strip()
    m = re.search(r"(\d+(?:\.\d+)?)", s)
    if not m:
        return []
    try:
        w = int(float(m.group(1)))
    except (TypeError, ValueError):
        return []
    return [w] if w > 0 else []


def nonempty_value(v):
    if v is None:
        return False
    if isinstance(v, str):
        return bool(v.strip())
    if isinstance(v, (list, tuple, dict, set)):
        return len(v) > 0
    return bool(v)


def short_value(v, limit=120):
    if isinstance(v, str):
        s = v.strip()
    else:
        try:
            s = json.dumps(v, ensure_ascii=False)
        except (TypeError, ValueError):
            s = str(v)
    s = re.sub(r"\s+", " ", s)
    return s if len(s) <= limit else s[:limit - 1] + "…"


def manifest_entries(data):
    """manifest.json 只认非空 JSON 列表，或含非空列表的对象。返回 (entries, err)。"""
    if isinstance(data, list):
        if not data:
            return None, "manifest.json 是空列表，需要至少一张截图的条目"
        return data, None
    if isinstance(data, dict):
        for k in ("shots", "items", "files", "entries"):
            v = data.get(k)
            if isinstance(v, list):
                if not v:
                    return None, "manifest.json 的 %s 是空列表，需要至少一张截图的条目" % k
                return v, None
        for k, v in data.items():
            if isinstance(v, list):
                if not v:
                    return None, "manifest.json 的 %s 是空列表，需要至少一张截图的条目" % k
                return v, None
        return None, "manifest.json 不是 JSON 列表，也不是含列表的对象"
    kind = "null" if data is None else type(data).__name__
    return None, "manifest.json 必须是合法非空 JSON 列表或含列表的对象（现在是 %s）" % kind


def validate_manifest(evidence, entries):
    """逐条核验 manifest 条目与截图文件，只从通过校验且文件真实存在的条目取宽度。"""
    problems = []
    widths = set()
    desktop_files = set()
    mobile_files = set()
    base = evidence.resolve()
    for idx, raw in enumerate(entries, 1):
        if isinstance(raw, str):
            ent = {"file": raw}
        elif isinstance(raw, dict):
            ent = raw
        else:
            problems.append("manifest.json 第 %d 条不是对象或文件路径：%s" % (idx, short_value(raw)))
            continue
        file_val = ent.get("file")
        if file_val is None:
            file_val = ent.get("文件")
        file_s = str(file_val).strip() if file_val is not None else ""
        label = "manifest.json 第 %d 条" % idx
        if file_s:
            label += "（%s）" % file_s
        bad = False
        for key in ("error", "measureError"):
            if nonempty_value(ent.get(key)):
                problems.append("%s 的 %s 非空：%s" % (label, key, short_value(ent.get(key))))
                bad = True
        for key in ("consoleErrors", "failedRequests"):
            val = ent.get(key)
            if nonempty_value(val):
                if isinstance(val, list):
                    problems.append("%s 的 %s 非空（%d 条）" % (label, key, len(val)))
                else:
                    problems.append("%s 的 %s 非空：%s" % (label, key, short_value(val)))
                bad = True
        if not file_s:
            problems.append("%s 的 file 为空，没有指向截图文件" % label)
            bad = True
        else:
            fpath = Path(file_s)
            cand = fpath if fpath.is_absolute() else base / file_s
            try:
                cand_res = cand.resolve()
                cand_res.relative_to(base)
            except (OSError, ValueError):
                problems.append("%s 的 file 指向证据目录之外：%s" % (label, file_s))
                bad = True
            else:
                if not cand_res.is_file():
                    problems.append("%s 的截图文件不存在：%s" % (label, file_s))
                    bad = True
                else:
                    try:
                        size = cand_res.stat().st_size
                    except OSError:
                        size = 0
                    if size <= 0:
                        problems.append("%s 的截图文件是 0 字节：%s" % (label, file_s))
                        bad = True
        if bad:
            continue
        ent_widths = set()
        for k in ("width", "宽", "viewport", "vw", "widths"):
            if k in ent and ent[k] is not None:
                ent_widths.update(width_value(ent[k]))
        for k in ("file", "文件", "path", "文件名", "name"):
            if ent.get(k):
                ent_widths.update(widths_from_name(ent[k]))
        ent_widths = {w for w in ent_widths if w > 0}
        widths.update(ent_widths)
        norm_file = os.path.realpath(str(cand))
        if any(w >= common.DESKTOP_MIN for w in ent_widths):
            desktop_files.add(norm_file)
        if any(w <= common.MOBILE_MAX for w in ent_widths):
            mobile_files.add(norm_file)
    return problems, sorted(widths), desktop_files, mobile_files


def kind_group(kind):
    k = str(kind or "").strip().lower().replace("_", "-")
    if k == "overlap":
        return "overlap"
    if k.startswith("overflow"):
        return "overflow"
    if k in ("console-error", "console", "consoleerror", "consoleerr") or k.startswith("console-"):
        return "console-error"
    if k in ("page-error", "pageerror", "pagecrash") or k.startswith("page-error"):
        return "page-error"
    if k == "contrast":
        return "contrast"
    if k in ("clipped", "clip"):
        return "clipped"
    if k in ("tap-size", "tap", "tap-target"):
        return "tap-size"
    if k in ("misaligned", "misalign"):
        return "misaligned"
    return ""


def count_blockers(obj, blockers):
    if not isinstance(obj, dict):
        return
    for k, v in obj.items():
        grp = kind_group(k)
        if grp:
            if isinstance(v, bool):
                if v:
                    blockers.append({"group": grp, "kind": k, "detail": "%s 违规计数 > 0（%s）" % (BLOCK_LABELS[grp], v)})
            elif isinstance(v, (int, float)):
                if v > 0:
                    blockers.append({"group": grp, "kind": k, "detail": "%s 违规数 %s" % (BLOCK_LABELS[grp], v)})
            elif isinstance(v, list) and v:
                blockers.append({"group": grp, "kind": k, "detail": "%s 违规数 %d" % (BLOCK_LABELS[grp], len(v))})
            elif isinstance(v, dict):
                cnt = None
                for ck in ("count", "n", "total", "违规数", "数量"):
                    if ck in v:
                        try:
                            cnt = float(v[ck])
                        except (TypeError, ValueError):
                            cnt = None
                        break
                if cnt is not None:
                    if cnt > 0:
                        blockers.append({"group": grp, "kind": k, "detail": "%s 违规数 %g" % (BLOCK_LABELS[grp], cnt)})
                elif v:
                    blockers.append({"group": grp, "kind": k, "detail": "%s 有违规记录" % BLOCK_LABELS[grp]})
    for sub in ("counts", "summary", "totals", "violations"):
        if isinstance(obj.get(sub), dict):
            count_blockers(obj[sub], blockers)


MEASURE_LIST_KEYS = ("items", "violations", "results", "issues")


def _count_value_ok(v):
    if isinstance(v, bool):
        return True
    if isinstance(v, (int, float)):
        return v >= 0
    if isinstance(v, (list, dict)):
        return True
    return False


def measure_format_error(data):
    """measure.json 只认：列表；含明确列表键的 dict；含规范 counts dict 的 dict。"""
    if isinstance(data, list):
        for i, it in enumerate(data, 1):
            if not isinstance(it, dict):
                return "第 %d 条不是对象（%s）" % (i, short_value(it))
        return None
    if not isinstance(data, dict):
        kind = "null" if data is None else type(data).__name__
        return "顶层不是 JSON 列表或对象（现在是 %s：%s）" % (kind, short_value(data))
    recognized = False
    for key in MEASURE_LIST_KEYS:
        if key in data:
            if not isinstance(data[key], list):
                return "%s 不是列表（%s）" % (key, short_value(data[key]))
            for i, it in enumerate(data[key], 1):
                if not isinstance(it, dict):
                    return "%s 第 %d 条不是对象（%s）" % (key, i, short_value(it))
            recognized = True
    if "counts" in data:
        counts = data["counts"]
        if not isinstance(counts, dict):
            return "counts 不是对象（%s）" % short_value(counts)
        if not counts:
            return "counts 是空对象"
        for k, v in counts.items():
            if not kind_group(k):
                return "counts 里有不认识的键 %s" % short_value(k)
            if not _count_value_ok(v):
                return "counts.%s 的值不规范（%s）" % (short_value(k), short_value(v))
        recognized = True
    if not recognized:
        return "对象里没有列表键（%s）也没有规范 counts 对象" % "/".join(MEASURE_LIST_KEYS)
    return None


def measure_items(data):
    if isinstance(data, list):
        return data
    if isinstance(data, dict):
        out = []
        for k in MEASURE_LIST_KEYS:
            items = data.get(k)
            if isinstance(items, list):
                out.extend(items)
        return out
    return []


FORCED_BLOCK_GROUPS = ("overflow", "overlap", "contrast", "console-error", "page-error")


def collect_measure_blockers(data):
    blockers = []
    count_blockers(data, blockers)
    for it in measure_items(data):
        if not isinstance(it, dict):
            continue
        kind = it.get("kind")
        grp = kind_group(kind)
        level = it.get("level")
        level_s = str(level).strip() if level is not None else ""
        forced = grp in FORCED_BLOCK_GROUPS
        if not forced and level_s == "改善":
            continue
        is_ka = (level_s == "卡点") or (not forced and level_s != "改善")
        info = {
            "group": grp or (str(kind).strip() if kind is not None and str(kind).strip() else "卡点"),
            "kind": kind, "level": level_s or "（未写 level，按卡点）",
            "item": True, "is_ka": is_ka,
            "page": it.get("page"), "state": it.get("state"), "width": it.get("width"),
            "selector": it.get("selector"), "detail": it.get("detail", ""),
        }
        blockers.append(info)
    return blockers


def classify_pair(s):
    low = str(s).strip().lower()
    if not low:
        return ""
    if low in ("输", "退回旧版", "旧版赢", "lose", "loss", "lost", "fail", "failed", "reject", "old", "worse"):
        return "输"
    if low in ("赢", "胜", "留新版", "新版赢", "win", "won", "new", "better", "pass", "ok"):
        return "赢"
    if low in ("平", "分不出", "tie", "draw", "equal", "same"):
        return "平"
    if any(x in low for x in ("输", "退回旧版", "旧版赢")):
        return "输"
    if any(x in low.lower() for x in ("lose", "loss", "lost", "fail", "reject", "worse")):
        return "输"
    if "赢" in low or "留新版" in low or "win" in low:
        return "赢"
    if any(x in low for x in ("平", "分不出", "tie", "draw")):
        return "平"
    return ""


def pair_conclusion(data):
    if isinstance(data, str):
        c = classify_pair(data)
        return c, ("" if c else "pair.json 读不出结论：%s" % data)
    if not isinstance(data, dict):
        return "", "pair.json 不是 JSON 对象"
    for k in ("conclusion", "result", "verdict", "结论", "outcome", "status", "判定", "result_text"):
        if k in data and isinstance(data[k], (str, int, float)) and str(data[k]).strip() != "":
            c = classify_pair(data[k])
            if c:
                return c, ""
        if k in data and isinstance(data[k], dict):
            c, err = pair_conclusion(data[k])
            if c:
                return c, err
    def numv(*keys):
        for key in keys:
            if key in data and data[key] is not None:
                try:
                    return float(data[key])
                except (TypeError, ValueError):
                    pass
        return None
    new = numv("new", "win", "新赢", "赢")
    old = numv("old", "lose", "旧赢", "输")
    if new is not None and old is not None:
        if old > new:
            return "输", ""
        return ("平" if new == old else "赢"), ""
    return "", "pair.json 读不出结论（需要 conclusion/result/结论 等字段）"


def check_package(ev, require_pair=False):
    """核验一个证据场景包（manifest.json、measure.json、双宽截图与可选 pair.json）。"""
    problems = []
    blockers = []
    manifest_valid = False
    widths = []
    desktop_files = set()
    mobile_files = set()
    manifest = ev / "manifest.json"
    if not manifest.is_file():
        problems.append("缺 manifest.json（%s）" % manifest)
    else:
        manifest_data, err = load_json_file(manifest)
        if err:
            problems.append("manifest.json 读不了：%s" % err)
        else:
            entries, merr = manifest_entries(manifest_data)
            if merr:
                problems.append(merr)
            else:
                manifest_valid = True
                mprobs, widths, desktop_files, mobile_files = validate_manifest(ev, entries)
                problems.extend(mprobs)
    measure = ev / "measure.json"
    if not measure.is_file():
        problems.append("缺 measure.json（%s）" % measure)
    else:
        mdata, err = load_json_file(measure)
        if err:
            problems.append("measure.json 读不了：%s" % err)
        else:
            mfmt = measure_format_error(mdata)
            if mfmt:
                problems.append("measure.json 格式错误：%s" % mfmt)
            else:
                blockers = collect_measure_blockers(mdata)
                for b in blockers:
                    if b.get("item"):
                        if b.get("is_ka"):
                            head = "measure.json 有 %s 卡点（kind=%s）" % (b.get("group"), b.get("kind"))
                        else:
                            head = "measure.json 有 %s 违规（kind=%s, level=%s）" % (
                                b.get("group"), b.get("kind"), b.get("level"))
                        tail = "：%s" % b.get("detail", "")
                    else:
                        head = "measure.json 有 %s 卡点" % b.get("group")
                        tail = "：%s" % b.get("detail", "")
                    if b.get("page") is not None or b.get("selector") is not None:
                        where = "页 %s / 状态 %s / 宽 %s / %s" % (
                            b.get("page", ""), b.get("state", ""), b.get("width", ""), b.get("selector", "") or "（无选择器）")
                        problems.append("%s%s（%s）" % (head, tail, where))
                    else:
                        problems.append("%s%s" % (head, tail))
    desktop = [w for w in widths if w >= common.DESKTOP_MIN]
    mobile = [w for w in widths if w <= common.MOBILE_MAX]
    if manifest_valid:
        if not desktop_files:
            problems.append("缺桌面宽截图（宽度 >= %dpx；现有宽度：%s）" % (common.DESKTOP_MIN, "、".join(str(w) for w in widths) or "无"))
        if not mobile_files:
            problems.append("缺移动宽截图（宽度 <= %dpx；现有宽度：%s）" % (common.MOBILE_MAX, "、".join(str(w) for w in widths) or "无"))
        if desktop_files and mobile_files and not any(d != m for d in desktop_files for m in mobile_files):
            problems.append("缺桌面宽与移动宽两张独立的非空截图文件（现有：%s）" % "、".join(sorted(desktop_files | mobile_files)))
    pair_info = None
    if require_pair:
        pj = ev / "pair.json"
        if not pj.is_file():
            problems.append("缺盲比回执 pair.json（用了 --require-pair，需给出赢/平结论）")
            pair_info = {"present": False, "conclusion": ""}
        else:
            pdata, err = load_json_file(pj)
            if err:
                problems.append("pair.json 读不了：%s" % err)
                pair_info = {"present": True, "conclusion": "", "error": err}
            else:
                concl, cerr = pair_conclusion(pdata)
                pair_info = {"present": True, "conclusion": concl, "error": cerr}
                if not concl:
                    problems.append("盲比回执 pair.json 无法判定：%s" % cerr)
                elif concl == "输":
                    problems.append("盲比回执结论为输（要求赢或平，不能退回旧版）")
    return {
        "problems": problems, "blockers": blockers, "widths": widths,
        "desktop": desktop, "mobile": mobile, "pair": pair_info,
    }


IMG_SUFFIXES = (".png", ".jpg", ".jpeg", ".webp")


def find_scenario_dirs(ev):
    """顶层没有 manifest.json 时，找直接/嵌套子目录里的场景包：含 manifest/measure，或含 shots 子目录/直接截图文件/pair.json（跳过隐藏目录与 shots 目录本身）。"""
    base = ev.resolve()
    found = []
    for cur, dirs, files in os.walk(base):
        all_dirs = sorted(dirs)
        dirs[:] = [d for d in all_dirs if not d.startswith(".") and d != "shots"]
        cur_path = Path(cur)
        if cur_path == base:
            continue
        has_shots = "shots" in all_dirs or (cur_path / "shots").is_dir()
        has_image = any(Path(f).suffix.lower() in IMG_SUFFIXES for f in files)
        if ("manifest.json" in files or "measure.json" in files or "pair.json" in files
                or has_shots or has_image):
            found.append(cur_path)
            dirs[:] = []
    return found


def emit_scenarios(as_json, ev, root, scenarios, require_pair):
    results = []
    problems = []
    blockers = []
    widths = set()
    desktop = set()
    mobile = set()
    base = ev.resolve()
    for sd in scenarios:
        try:
            rel = sd.resolve().relative_to(base).as_posix()
        except (OSError, ValueError):
            rel = str(sd)
        res = check_package(sd, require_pair)
        for p in res["problems"]:
            problems.append("子场景 %s：%s" % (rel, p))
        for b in res["blockers"]:
            b = dict(b)
            b["scenario"] = rel
            blockers.append(b)
        widths.update(res["widths"])
        desktop.update(res["desktop"])
        mobile.update(res["mobile"])
        results.append({
            "dir": rel, "ok": not res["problems"],
            "widths": {"all": res["widths"], "desktop": res["desktop"], "mobile": res["mobile"]},
            "blockers": res["blockers"], "missing": res["problems"], "pair": res["pair"],
        })
    ok = not problems
    data = {
        "ok": ok, "bypass": None, "root": str(root), "evidence": str(ev),
        "scenarios": results,
        "widths": {"all": sorted(widths), "desktop": sorted(desktop), "mobile": sorted(mobile)},
        "blockers": blockers, "pair": None, "missing": problems,
    }
    if ok:
        lines = ["视觉证据核验通过：%d 个场景子目录双宽截图齐、measure 无卡点（%s）" % (
            len(results), "、".join(r["dir"] for r in results))]
    else:
        lines = ["视觉证据核验未通过："]
        for p in problems:
            lines.append("  - %s" % p)
        lines.append("补救：按上面缺项补齐截图/measure.json/盲比回执后重跑 fac ui gate verify。")
    common.emit(as_json, data, lines)
    return 0 if ok else 2


def cmd_verify(opts, pos):
    as_json = bool(opts.get("--json"))
    if len(pos) != 1:
        return common.usage_error("verify 要写一个 <证据目录>", as_json)
    ev = Path(pos[0]).resolve()
    root = resolve_verify_root(opts.get("--root"), ev)
    why = common.bypass_reason(root)
    if why:
        common.emit(as_json, {"ok": True, "bypass": why, "root": str(root)}, ["放行：" + why])
        return 0
    require_pair = bool(opts.get("--require-pair"))
    scenarios = find_scenario_dirs(ev) if ev.is_dir() and not (ev / "manifest.json").is_file() else []
    if scenarios:
        return emit_scenarios(as_json, ev, root, scenarios, require_pair)
    res = check_package(ev, require_pair)
    problems = res["problems"]
    blockers = res["blockers"]
    widths = res["widths"]
    desktop = res["desktop"]
    mobile = res["mobile"]
    pair_info = res["pair"]
    ok = not problems
    data = {
        "ok": ok, "bypass": None, "root": str(root), "evidence": str(ev),
        "widths": {"all": widths, "desktop": desktop, "mobile": mobile},
        "blockers": blockers, "pair": pair_info, "missing": problems,
    }
    if ok:
        lines = ["视觉证据核验通过：双宽截图齐（桌面 %s / 移动 %s），measure 无卡点%s" % (
            "、".join(str(w) for w in desktop), "、".join(str(w) for w in mobile),
            "，盲比回执为%s" % pair_info["conclusion"] if pair_info else "")]
    else:
        lines = ["视觉证据核验未通过："]
        for p in problems:
            lines.append("  - %s" % p)
        lines.append("补救：按上面缺项补齐截图/measure.json/盲比回执后重跑 fac ui gate verify。")
    common.emit(as_json, data, lines)
    return 0 if ok else 2
