#!/usr/bin/env python3
"""泵接返工：判了没过，泵自己把两边问题合成一份返工任务书，派回原作者那一家；没收工结论按环境失败重派；没放 accept.md 的自动生成验收任务书。
scripts/pump.py 的 finalize_one 只调这里的入口，别处不改。情况表在 scripts/selfcheck/pump.sh（“泵·返工·”开头，一格一条用例）、pstep.sh（“泵一步·返工”）。
退回旧做法（环境变量，缺省都走新的）：FAC_AUTO_REWORK=off（NO 照旧通知主控）、FAC_AUTO_ACCEPT=off（不自动生成验收）、
FAC_AUTO_REVIEW=off（风险件也不自动生成审查）、FAC_NOVERDICT_RETRY=off（没结论照旧算没过记一轮）。
Pos: 调度改造“泵接返工”。只做机械的事：抄报告里的“[级别] 文件:行 …”各行，不判断对错。"""
import hashlib
import json
import os
import re
import time

ROLES = ("验收", "审查")
SUFFIX = {"验收": "-验收", "审查": "-审查"}
FAIL = ("NO", "NOT_VERIFIED")   # 没过；其余不是 YES 的都算“没交出这一轮的结论”
REWORK_MARK = "<!-- 以下原任务书 -->"
PROBLEM_RE = re.compile(r"^\s*(?:[-*]\s*)?\[[^\]\[]{1,10}\]\s*\S")
MAX_LINES = 60


def on(key):
    return os.environ.get(key, "").strip().lower() != "off"


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def sha(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def queue_brief(root, job):
    return os.path.join(root, ".factory", "queue", job, "brief.md")


def enqueue(root, job, text):
    """入队：先写临时文件再换名，读的人不会看到半份。"""
    d = os.path.join(root, ".factory", "queue", job)
    os.makedirs(d, exist_ok=True)
    tmp = os.path.join(d, "brief.md.tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, os.path.join(d, "brief.md"))


def header_value(text, key):
    for line in (text or "").splitlines()[:80]:
        m = re.match(r"^{}：\s*(\S.*)$".format(key), line)
        if m:
            return m.group(1).strip()
    return ""


def section(text, words):
    """任务书里标题含这些词的那一节（到下一个同级或更高级标题前）；没有返回空串。"""
    lines = (text or "").splitlines()
    for i, line in enumerate(lines):
        m = re.match(r"^(#{1,6})\s*(.*)$", line)
        if not m or not any(w in m.group(2) for w in words):
            continue
        out = [line]
        for l2 in lines[i + 1:]:
            m2 = re.match(r"^(#{1,6})\s", l2)
            if m2 and len(m2.group(1)) <= len(m.group(1)):
                break
            out.append(l2)
        return "\n".join(out).strip()
    return ""


def problems_from(text):
    """报告里“[级别] 文件:行 …”一行一条的抄出来。一条都对不上格式：把“问题”那一节原样带上，还没有就带报告末尾。返回 (各行, 说明)。"""
    lines = (text or "").splitlines()
    hits = [x.strip() for x in lines if PROBLEM_RE.match(x)]
    if hits:
        return hits[:MAX_LINES], ""
    body = section(text, ("问题",)) or " ".join(lines)
    body = " ".join(body.split())[-1500:]
    return ([body] if body else []), "报告没按“[级别] 文件:行 怎样算改好”一行一条写，原文见上面的报告路径"


def latest_report(root, job):
    """这件活最新一份报告的位置（项目根相对）；没有返回空串。"""
    base = os.path.join(root, "_tmp", "factory", job)
    try:
        outs = sorted((x for x in os.listdir(base) if x.startswith("out-")), key=lambda x: os.path.getmtime(os.path.join(base, x)), reverse=True)
    except OSError:
        return ""
    for x in outs:
        if os.path.isfile(os.path.join(base, x, "stdout.txt")):
            return os.path.join("_tmp", "factory", job, x, "stdout.txt")
    return ""


def expected(st, thing):
    """这一轮作者收工时入队了哪几样判的活（judges）；没记（老状态、手工放的判件）按两样都要。"""
    return list(st.get("judges", {}).get(thing) or ROLES)


def set_type_line(text, value):
    """任务书头加一行“类型：”；已有就换值。写在角色行后面。"""
    lines = text.split("\n")
    for i, line in enumerate(lines[:80]):
        if re.match(r"^类型：", line):
            lines[i] = "类型：" + value
            return "\n".join(lines)
    at = 1 if lines and lines[0].startswith("角色：") else 0
    lines.insert(at, "类型：" + value)
    return "\n".join(lines)


def judge_header(author_text, role, typ):
    """判件的头：角色换掉；资源、优先、需要各行照抄作者任务书；引擎不抄（判的不许是作者那家，交给调度挑）；依赖不抄。"""
    out = ["角色：" + role]
    for key in ("资源", "优先", "需要"):
        out += [x.strip() for x in author_text.splitlines()[:80] if re.match(r"^{}：".format(key), x)]
    out.append("类型：" + typ)
    return "\n".join(out) + "\n"


def gen_judges(root, thing, author_text, engine, placed):
    """作者收工、队列目录没放 accept.md/review.md 的那两样，要不要自动生成。返回 [(角色, 任务书全文)]。
    验收：按 assets/templates/brief-acceptance.md 的几节，加原任务书的完成条件；任务书没有判据/完成条件、也没有“要做”的，没东西可核，不生成（照旧不接下一步）。
    审查：缺省不生成（对抗审挪到批次）；任务书“风险：”不是“无”的才生成。"""
    out = []
    if "验收" not in placed and on("FAC_AUTO_ACCEPT") and (section(author_text, ("完成条件", "判据", "验收标准", "验收条件")) or section(author_text, ("要做",))):
        out.append(("验收", gen_accept(root, thing, author_text, engine)))
    risk = header_value(author_text, "风险")
    if "审查" not in placed and on("FAC_AUTO_REVIEW") and risk and risk.split()[0] != "无":
        out.append(("审查", gen_review(thing, author_text, engine, risk)))
    return out


def split_body(lines):
    """任务书分成头部行和正文：第一个标题行（# 开头）起是正文。"""
    for i, line in enumerate(lines):
        if re.match(r"^#{1,6}\s", line):
            return lines[:i], "\n".join(lines[i:])
    return lines, ""


def embedded_brief(text):
    """原任务书嵌进另一份时，头部行改成引用：顶格留在前 80 行会被当成这一件的队列头部（角色/资源重复、引擎被写回作者那家）。"""
    lines, body = split_body((text or "").split("\n"))
    quoted = ["> " + x if x.strip() else x for x in lines]
    return "\n".join(quoted + ([body] if body else []))


def ui_default(root, text):
    """生成的验收件要补的“需要：”行。验收件界面这一项二选一必写（缺了泵不派）：作者任务书的需要行里有“界面验收”或“无界面”、
    项目 .factory/config 写了 FAC_UI 的不补（空串）；都没有补“无界面”（作者活没要界面）。"""
    import placing
    words = []
    for line in text.splitlines()[:80]:
        m = re.match(r"^需要：\s*(.*)$", line)
        if m:
            words += [x for x in re.split(r"[,，、;；\s]+", m.group(1).strip()) if x]
    if placing.UI_LABEL in words or placing.UI_OFF in words:
        return ""
    cfg = ""
    try:
        with open(os.path.join(root, ".factory", "config"), encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                if k.strip() == placing.UI_CFG:
                    cfg = v.strip().lower()
    except (OSError, ValueError):
        cfg = ""
    return "" if cfg in ("yes", "no") else "需要：" + placing.UI_OFF + "\n"


def gen_accept(root, thing, text, engine):
    """几节照 assets/templates/brief-acceptance.md。“照样要能用的”必带（fac accept 缺了不开工）：作者任务书里有这一节就照抄，没有写“没有收紧”。"""
    conds = section(text, ("完成条件", "判据", "验收标准", "验收条件"))
    todo = section(text, ("要做",))
    still = section(text, ("照样要能用",)) or "## 照样要能用的\n没有收紧（作者任务书没写收紧什么；作者报告里说收紧了权限、护栏的，先列出平时能什么，再核改完还能不能）"
    return ("{header}{need}# 验收：{thing}（泵自动生成：作者收工时队列目录没放 accept.md）\n\n"
            "工作树 _tmp/wt-{thing}（分支 factory/{thing}），和 origin/main 比。作者是 {engine}，你不许是它。\n"
            "- 作者任务书：_tmp/factory/{thing}/brief.md（全文附在最后，完成条件以它为准）\n"
            "- 作者报告：{report}\n\n"
            "## 完成条件（逐条核：每条有没有证据）\n{conds}\n\n## 要做的事（逐条核做了没）\n{todo}\n\n"
            "## 这次改动碰到的功能\n任务书没写功能地图：按完成条件逐条核，走不通的记下来；范围外的发现记下来另开，不打回。\n\n"
            "{still}\n\n"
            "## 只有真环境才验得出的\n替身验不出的写进 must-real.txt；没有写“无”。\n\n"
            "报告里问题按“[阻断|中|低] 文件:行 什么情况下 → 出什么错。证据。怎样算改好”一行一条；末尾单独一行“结论：YES”或“结论：NO”。\n\n"
            "## 原任务书全文\n{text}\n").format(header=judge_header(text, "验收", "单件验收"), thing=thing, engine=engine or "另一家",
                                                  report=latest_report_dir(thing), conds=conds or "（任务书没单列判据，按“要做”逐条核）", todo=todo or "（任务书没列）", text=embedded_brief(text),
                                                  need=ui_default(root, text), still=still)


def latest_report_dir(thing):
    return "_tmp/factory/{}/out-*/stdout.txt（最新的一份）".format(thing)


def gen_review(thing, text, engine, risk):
    """按 assets/templates/brief-review.md 的样子填：第 1 轮、重点就是任务书写的风险。"""
    return ("{header}\n# 审查：{thing}（第 1 轮；泵自动生成：任务书的风险是“{risk}”）\n\n"
            "你是审查人，作者是另一家（{engine}，你不许是它）。工作树 _tmp/wt-{thing}（分支 factory/{thing}），和 origin/main 比。\n"
            "- 用户原话、原始目标、架构文档：原任务书全文附在下面\n"
            "- 约定、作者任务书：_tmp/factory/{thing}/brief.md\n"
            "- 重点：{risk}\n"
            "- 台账里犯过的：任务书没写，查 .factory 里项目自己的规矩\n"
            "- 上一轮的问题：第 1 轮，没有\n\n"
            "审查守则自动附上，照它查、定级、写报告。另加两行：\n"
            "- 同一处第二次出问题：有 / 无\n"
            "- 存活变异：故意改坏哪处，测试仍全绿\n\n"
            "报告里问题按“[阻断|中|低] 文件:行 什么情况下 → 出什么错。证据。怎样算改好”一行一条；末尾单独一行“结论：YES”或“结论：NO”。\n\n"
            "## 原任务书全文\n{text}\n").format(header=judge_header(text, "审查", "对抗审"), thing=thing, engine=engine or "另一家", risk=risk, text=embedded_brief(text))


def gen_rework(thing, n, parts, author_text, engine, hist):
    """返工任务书：原任务书全文、这一轮两边的问题逐条、上一轮作者报告的位置。
    头部行（角色、引擎、类型、资源…）永远在最前面：parse_brief 只认前 80 行。返工一节放中间，原任务书正文放在记号后面；
    以前派过的返工件只取记号后面那份原本的，不一层层套。活名不变（thing_of 还认得是同一件、同一条分支），类型行写成“返工”，
    引擎行写回原作者那家（额度、冷却由 choose_engine 换家）。"""
    lines, body = split_body(author_text.split("\n"))   # 头部行只到第一个标题（上一份返工件的“# 返工”那一节不算头部）
    orig_tail = author_text.split(REWORK_MARK, 1)[1].lstrip("\n") if REWORK_MARK in author_text else body
    head = set_type_line("\n".join(lines), "返工（第 {} 轮）".format(n))
    if engine and re.match(r"^[A-Za-z0-9_-]+$", engine):
        hl = head.split("\n")
        hit = False
        for i, line in enumerate(hl[:80]):
            if re.match(r"^引擎：", line):
                hl[i] = "引擎：" + engine
                hit = True
                break
        if not hit:
            hl.insert(1 if hl and hl[0].startswith("角色：") else 0, "引擎：" + engine)
        head = "\n".join(hl)
    body = ["# 返工（第 {} 轮）：{} 上一轮验收或审查没过".format(n, thing),
            "- 分支、工作树不变：_tmp/wt-{}（factory/{}），在上一轮的提交上接着改，别从头做".format(thing, thing),
            "- 上一轮作者报告：{}".format(latest_report_dir(thing)),
            "- 每条问题带着级别、文件:行、怎样算改好；缺哪样按原任务书的完成条件补。报告里逐条回应：问题编号、改了哪、怎么验的", ""]
    for role in ROLES:
        part = parts.get(role)
        if not part:
            continue
        body.append("## {} 判了 {}（{}；报告全文：{}）".format(role, part.get("verdict"), part.get("engine") or "工人没记下", part.get("report") or "报告没找到"))
        if part.get("note"):
            body.append(part["note"])
        for k, line in enumerate(part.get("problems") or ["（报告里没抄到问题行，看上面的报告全文）"], 1):
            body.append("{}. {}".format(k, line))
        body.append("")
    if hist:
        body.append("## 前几轮的问题（照过一遍，别改回去；同一处第二次出问题要在报告里说明）")
        for line in hist[-40:]:
            body.append("- " + line)
        body.append("")
    body.append("判据照原任务书；报告末尾单独一行写这一轮逐条回应了哪些问题。")
    return head + "\n\n" + "\n".join(body) + "\n\n" + REWORK_MARK + "\n" + orig_tail + "\n"


def missing_verdict(out):
    """收工了却没结论：缺的是什么，一句话。"""
    if not out:
        return "没有 out 目录"
    rep = os.path.join(out, "stdout.txt")
    if not os.path.isfile(rep):
        return "没有报告（stdout.txt）"
    text = read_text(rep)
    if "结论：" not in text and "结论:" not in text:
        return "报告里没有“结论：”一行"
    if re.search(r"^轮次[：:]", text, re.M):
        return "报告写的轮次和这一轮对不上"
    return "结论写的不是 YES 或 NO"


def where(info):
    return "{}（{}）".format(info.get("engine") or "工人没记下", info.get("place") or "场所没记下")


def other_pending(root, st, thing, done_roles, leases):
    """同一轮的另一半还没回来：在跑（inflight、占用账）或还在队列里。"""
    for role in expected(st, thing):
        job = thing + SUFFIX.get(role, "")
        if role not in done_roles and role in SUFFIX and (job in (st.get("inflight") or {}) or job in leases or os.path.isfile(queue_brief(root, job))):
            return job
    return ""


def summary(parts):
    return "；".join("{} {} 判了 {}，报告在 {}".format(r, p.get("engine") or "", p.get("verdict"), p.get("report") or "") for r, p in sorted(parts.items()))


def ctx_of(emit, step_mode, leases, requeue, save, note):
    """泵那边的几个动作打包：叫醒、这一步的模式、占用账里的活、回队、存状态、通知事件。"""
    return {"emit": emit, "step_mode": step_mode, "leases": leases or set(), "requeue": requeue, "save": save, "note": note}


def judge_failed(root, st, thing, job, info, out, verdict, role, ctx):
    """判件收工、结论不是 YES。返回 True 表示这里处理完了（要叫醒的已经经 emit 抛出）；False 交回老路（通知主控）。
    没过：记下这一边的问题，另一半没回来就等，回来了合成返工任务书入队，只派一次。
    没交出结论：按环境失败换场所重派一次，不算一轮；第二次叫醒，说清哪台、缺什么。"""
    if verdict not in FAIL:
        if not on("FAC_NOVERDICT_RETRY"):
            return False
        nv = st.setdefault("noverdict", {}).get(job) or {}
        try:
            retries = int(nv.get("n", 0)) if float(nv.get("key", 0)) == float(st.get("author_done", {}).get(thing, 0) or 0) else 0   # 作者换了一轮就归零
        except (TypeError, ValueError):
            retries = 0
        ctx["requeue"](root, job)
        if retries < 1:
            st["noverdict"][job] = {"n": retries + 1, "key": st.get("author_done", {}).get(thing, 0)}
            print("收：{} 收工了没交出这一轮的结论（{}；缺：{}），换场所重派一次，不算一轮".format(job, where(info), missing_verdict(out)), flush=True)
            ctx["save"](root, st)
            return True
        ctx["emit"](root, st, "没交出结论第 2 次", "{} 两次收工都没交出这一轮的结论：{}；缺：{}。看 {} 最后的错误；修好那台机器或换家工人再起泵".format(job, where(info), missing_verdict(out), out or "out 目录"),
                    job=job, level="suspend", step_mode=ctx["step_mode"])
        return True
    if not on("FAC_AUTO_REWORK"):
        return False
    author_brief = os.path.join(root, "_tmp", "factory", thing, "brief.md")
    author_text = read_text(author_brief)
    if not author_text or thing == job:
        return False   # 这件没有作者任务书（手工放的判件）：合成不出返工任务书，照旧通知主控
    try:
        key = float(st.get("author_done", {}).get(thing, 0) or 0)
    except (TypeError, ValueError):
        key = 0.0
    rws = st.setdefault("rework", {})
    rw = rws.get(thing)
    if rw and float(rw.get("key", 0)) != key:
        rws.pop(thing, None)
        rw = None   # 上一轮留下的，作者已经又交了一轮：作废
    report = os.path.relpath(os.path.join(out, "stdout.txt"), root) if out else ""
    problems, note = problems_from(read_text(os.path.join(out, "stdout.txt")) if out else "")
    rw = rw or {"key": key, "parts": {}}
    rw["parts"][role] = {"verdict": verdict, "engine": info.get("engine", ""), "report": report, "problems": problems, "note": note}
    rws[thing] = rw
    done = [r for r in ROLES if r in rw["parts"] or (st.get("verdicts", {}).get(thing) or {}).get(r) == "YES"]
    other = other_pending(root, st, thing, done, ctx["leases"])
    if other:
        ctx["save"](root, st)
        print("收：{} {} 判了 {}，等 {} 回来一起派返工".format(job, role, verdict, other), flush=True)
        return True
    decide(root, st, thing, rw, author_text, ctx)
    return True


def after_yes(root, st, thing, ctx):
    """判了 YES、这件还没进待合并：另一半的 NO 要是在等，现在两边都回来了，派返工。"""
    rw = (st.get("rework") or {}).get(thing)
    if rw and rw.get("state", "collect") == "collect":
        decide(root, st, thing, rw, read_text(os.path.join(root, "_tmp", "factory", thing, "brief.md")), ctx)


def decide(root, st, thing, rw, author_text, ctx):
    """两边都回来了、至少一边没过：记一轮；第 3 轮叫醒主控，不然写返工任务书落盘、记“要入队”存盘，再入队、划掉。
    被杀在任何一句都不重不漏：重启后 handoff 核“要入队”的补上，交过了的（队列里有、或在跑）只划掉不再写。"""
    key = float(rw.get("key", 0))
    rws = st.setdefault("rework", {})
    if st.setdefault("rework_done", {}).get(thing) == key:
        rws.pop(thing, None)   # 这一轮已经派过返工（重启后同一轮的结论又收了一遍）
        ctx["save"](root, st)
        return
    rounds = st.setdefault("rounds", {})
    n = rounds.get(thing, 0) + 1
    rounds[thing] = n
    hist = st.setdefault("rework_hist", {}).setdefault(thing, [])
    this = ["第 {} 轮 {}：{}".format(n, r, x) for r in sorted(rw["parts"]) for x in rw["parts"][r].get("problems") or []]
    if n >= 3:
        rws.pop(thing, None)
        st["rework_hist"].pop(thing, None)
        ctx["emit"](root, st, "第 3 轮还不过", "【必做根因反思·禁止原样重派】{} 第 3 轮返工还没过。必须先逐轮对照三轮报告查清任务书前提/方案/拆分是否错了，向用户汇报根因并改方案或拆分，禁止换措辞继续硬派。三轮的问题：{}".format(thing, "；".join(hist + this)[-1500:]),
                    job=thing, level="notify", step_mode=ctx["step_mode"])
        return
    engine = st.get("author_engine", {}).get(thing, "") or ""
    text = gen_rework(thing, n, rw["parts"], author_text, engine, hist)
    fd = os.path.join(root, "_tmp", "factory", thing)
    os.makedirs(fd, exist_ok=True)
    f = os.path.join(fd, "rework-{}.md".format(n))
    with open(f, "w", encoding="utf-8") as fh:
        fh.write(text)
    rw.update({"state": "todo", "round": n, "hash": sha(text), "file": f, "engine": engine})
    hist.extend(this[-40:])
    ctx["save"](root, st)
    handoff_one(root, st, thing, ctx)


def handoff_one(root, st, thing, ctx):
    """把“要入队”的返工件交到队列，只交一次：队列里已经有这件作者的任务书（谁放的不管）、或这件作者活在跑，就算交过了。"""
    rw = st.setdefault("rework", {}).get(thing)
    if not rw or rw.get("state") != "todo":
        return
    key = float(rw.get("key", 0))
    done = st.setdefault("rework_done", {})
    if float(st.get("author_done", {}).get(thing, 0) or 0) > key:
        st["rework"].pop(thing, None)   # 作者已经又交了一轮：这份不用派了
        ctx["save"](root, st)
        return
    if thing in (st.get("inflight") or {}) or thing in ctx["leases"] or os.path.isfile(queue_brief(root, thing)):
        done[thing] = key
        st["rework"].pop(thing, None)
        ctx["save"](root, st)
        return
    text = read_text(rw.get("file", ""))
    if not text:
        st["rework"].pop(thing, None)
        ctx["save"](root, st)
        print("收：{} 的返工件没了（{}），这一轮没派".format(thing, rw.get("file")), flush=True)
        return
    enqueue(root, thing, text)
    done[thing] = key
    st["rework"].pop(thing, None)
    ctx["save"](root, st)
    tail_hint = "（已连续返工第 {} 轮，主控顺手核一眼原任务书是否漏实查、漏自验命令或验收时限过紧，防第 3 轮撞闸）".format(rw.get("round")) if int(rw.get("round") or 0) >= 2 else "不用接手，收工后泵自己再派验收"
    action = "{} 第 {} 轮没过，返工任务书已入队：回作者那家{}，问题 {} 条，两边报告的位置都写在任务书里。{}".format(
        thing, rw.get("round"), "（{}）".format(rw["engine"]) if rw.get("engine") else "（由调度挑）", sum(len(p.get("problems") or []) for p in (rw.get("parts") or {}).values()), tail_hint)
    print("自动返工：{}".format(action), flush=True)
    if ctx.get("note"):
        ctx["note"](root, st, thing, "自动返工", action)   # 通知事件，不等人


def handoff(root, st, ctx):
    """每轮开头：上次被杀在“记了要入队、还没入队”的返工件补上。"""
    for thing in list((st.get("rework") or {}).keys()):
        handoff_one(root, st, thing, ctx)
