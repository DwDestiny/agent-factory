#!/usr/bin/env python3
"""拆活和选活的规则表：类型、尺度、排序与质量信号只在这一处。

泵和 fac types/split 都查这里；不写死任何一家工人，工人上限、FAC_PREFER、FAC_AVOID 沿用现有配置。
默认不设全厂总工位、单项目宽度或主控积压硬限速：放不放新活只看地盘不冲突、账号上限与机器扣完保留阈值后的真实资源。
FAC_FLOW=off 回到 0.12 前的派工口径；显式设 FAC_WIDTH / FAC_SEATS 时按需加帽。
"""
import fnmatch
import glob
import math
import os
import re
import sys
import time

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
    if fnmatch.fnmatchcase(path, g):
        return True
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
    """单项目拆活 skill：.agents 优先，没有再回退 .claude；软链指到同一份不重复，最多取一份，匹配项目名优先。"""
    root = os.path.abspath(root)
    project = os.path.basename(root)
    seen = set()
    for base in (os.path.join(".agents", "skills"), os.path.join(".claude", "skills")):
        exact = os.path.join(root, base, "split-" + project, "SKILL.md")
        paths = []
        if os.path.isfile(exact):
            paths.append(exact)
        for p in sorted(glob.glob(os.path.join(root, base, "split-*", "SKILL.md"))):
            if os.path.abspath(p) != os.path.abspath(exact):
                paths.append(p)
        for p in paths:
            real = os.path.realpath(p)
            if real in seen:
                continue
            seen.add(real)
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


def cmd_split(root):
    if not root or not os.path.isdir(root):
        sys.stderr.write("不在 git 仓库里\n")
        return 2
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


def main(argv):
    if len(argv) >= 2 and argv[1] == "types":
        return cmd_types()
    if len(argv) >= 2 and argv[1] == "split":
        return cmd_split(argv[2] if len(argv) > 2 else "")
    sys.stderr.write("用法：flow.py types|split <项目根>\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
