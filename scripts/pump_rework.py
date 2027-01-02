#!/usr/bin/env python3
"""泵接返工：判了没过，泵自己把两边问题合成一份返工任务书，派回原作者那一家；没收工结论按环境失败重派；没放 accept.md 的自动生成验收任务书。
scripts/pump.py 的 finalize_one 只调这里的入口，别处不改。情况表在 scripts/selfcheck/pump.sh（“泵·返工·”开头，一格一条用例）、pstep.sh（“泵一步·返工”）。
退回旧做法（环境变量，缺省都走新的）：FAC_AUTO_REWORK=off（NO 照旧通知主控）、FAC_AUTO_ACCEPT=off（不自动生成验收）、
FAC_AUTO_REVIEW=off（风险件也不自动生成审查）、FAC_NOVERDICT_RETRY=off（没结论照旧算没过记一轮）。
Pos: 调度改造“泵接返工”。只做机械的事：抄报告里的“[级别] 文件:行 …”各行，不判断对错。"""
import ast
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys
import time

ROLES = ("验收", "审查")
SUFFIX = {"验收": "-验收", "审查": "-审查"}
FAIL = ("NO", "NOT_VERIFIED")   # 没过；其余不是 YES 的都算“没交出这一轮的结论”
REWORK_MARK = "<!-- 以下原任务书 -->"
PROBLEM_RE = re.compile(r"^\s*(?:[-*]\s*)?\[[^\]\[]{1,10}\]\s*\S")
MAX_LINES = 60
DEFAULT_AUTO_REWORK = 2       # FAC_AUTO_REWORK 缺省：默认开启 2 轮护栏自动返工（0 关闭，1 一轮，2 两轮）
MAX_AUTO_REWORK = 2
SENSITIVE_RE = re.compile(
    r"契约|接口协议|接口|\.factory/goal\.md|goal\.md|schema|扩地盘|地盘越界|越界|扩范围|"
    r"外部凭据|凭据|密钥|私钥|api[ _-]?key|secret|credential|\btoken\b|"
    r"安全权限|权限|授权|安全|permission|security|\bacl\b", re.I)
TEST_DELETE_RE = re.compile(
    r"(删|删除|去掉|弱化|清掉).{0,10}(测试|断言)|(测试|断言).{0,10}(删|去掉|弱化|清掉)|"
    r"(delete|remove|drop|skip).{0,16}(test|assert)|pytest\.skip|unittest\.skip|\bxit\(", re.I)
BLOCK_SEVERITIES = ("阻断", "blocker", "critical", "high")
TEST_ASSERT_RE = re.compile(
    r"(?<![A-Za-z0-9_])(?:assert\w*|ok\s|chk\b|expect\s*\(|def\s+test_|it\s*\(|test\s*\()")
# 只认真实的跳过标记和调用，右边不能再接标识符字符：skipped、skip_check、skip_reason 这些键名/普通词不算（巡园 57：assert r["skipped"] is False 被误拦）；
# sig_skip 这类标识符里的 skip 也不算；skipif / skipUnless / skipTest 是真标记和调用，照拦。
# 独立的全大写 SKIP 是工厂的步骤状态字（assert st == "SKIP"、CI=SKIP），不算跳过标记：自检脚本也算测试文件，返工提交里加这么一行就被拦停（验收 F1）。
# 只放这一种写法：前面带 . 或 @ 的（t.Skip、@skip、t.SKIP）是调用和标记，不分大小写照拦；裸的小写 skip、大小写混写（Skip(）照旧拦
# 前面带 . 或 @ 的另认 Go 的 t.SkipNow()、t.Skipf("…") 和 describe.skipIf / it.skipEach（审查 F1：skip 右边加了边界，这几种真调用漏拦）。
# 裸的 skipf 不拦：codegraph.sh、drivers/remote.sh 拿它当变量名（skipf = {".DS_Store"}），不是跳过
TEST_SKIP_RE = re.compile(
    r"(?<![A-Za-z0-9_])(?!(?<![@.])(?-i:SKIP)(?![A-Za-z0-9_]))"
    r"(?:skip(?:if|unless|test|now)?|importorskip|xfail)(?![A-Za-z0-9_])"
    r"|(?:(?:\.|@)\s*skip(?:if|unless|test|now|f|each)?)(?![A-Za-z0-9_])", re.I)


def auto_rework_rounds(raw=None):
    """FAC_AUTO_REWORK 解析成 0/1/2 轮：0/off/false 关，1 允许 1 轮，2/on/true 允许 2 轮；
    缺省/空默认 2；>2 钳位 2；非法值告警并退回默认 2。"""
    if raw is None:
        raw = os.environ.get("FAC_AUTO_REWORK", "")
    s = str(raw if raw is not None else "").strip().lower()
    if s == "":
        return DEFAULT_AUTO_REWORK
    if s in ("0", "off", "false", "no"):
        return 0
    if s == "1":
        return 1
    if s in ("2", "on", "true", "yes"):
        return MAX_AUTO_REWORK
    try:
        n = int(s)
    except (TypeError, ValueError):
        print("警告：FAC_AUTO_REWORK={!r} 认不出，退回默认 {} 轮（支持 0|1|2、off/false、on/true）".format(raw, DEFAULT_AUTO_REWORK), file=sys.stderr)
        return DEFAULT_AUTO_REWORK
    if n == 0:
        return 0
    if n == 1:
        return 1
    if n >= 2:
        if n > MAX_AUTO_REWORK:
            print("提示：FAC_AUTO_REWORK={!r} 超过上限 {}，已钳位为 {} 轮（支持 0|1|2、off/false、on/true）".format(raw, MAX_AUTO_REWORK, MAX_AUTO_REWORK), file=sys.stderr)
        return MAX_AUTO_REWORK   # >2 钳位 2（提示一行；正好 2、on、true、yes 不出声）
    print("警告：FAC_AUTO_REWORK={!r} 认不出，退回默认 {} 轮（支持 0|1|2、off/false、on/true）".format(raw, DEFAULT_AUTO_REWORK), file=sys.stderr)
    return DEFAULT_AUTO_REWORK


def config_auto_rework_raw(root):
    """FAC_AUTO_REWORK 实际生效的原值：命令行优先，没带或空再读项目 .factory/config。"""
    raw = os.environ.get("FAC_AUTO_REWORK")
    if raw is None or str(raw).strip() == "":
        raw = ""
        try:
            with open(os.path.join(root or "", ".factory", "config"), encoding="utf-8") as fh:
                for line in fh:
                    line = line.strip()
                    if line.startswith("#") or "=" not in line:
                        continue
                    k, v = line.split("=", 1)
                    if k.strip() == "FAC_AUTO_REWORK":
                        raw = v.strip()
                        break
        except OSError:
            raw = ""
    return str(raw or "").strip()


def _as_list(x):
    if x is None:
        return []
    if isinstance(x, (str, dict)):
        return [x]
    try:
        return list(x)
    except TypeError:
        return [x]


def _finding_text(rows):
    out = []
    for x in _as_list(rows):
        if isinstance(x, dict):
            out.append(" ".join(str(x.get(k) or "") for k in ("severity", "where", "what", "expect", "category")))
        elif x:
            out.append(str(x))
    return "\n".join(x for x in out if x.strip())


def _plan_rows(plan):
    """从检查表抽出失败行、状态、改动文件与地盘。"""
    rows, statuses, files, territory = [], [], [], []
    if not isinstance(plan, dict):
        return rows, statuses, files, territory
    steps = plan.get("steps") if isinstance(plan.get("steps"), dict) else {}
    for _name, x in steps.items():
        if not isinstance(x, dict):
            continue
        st = str(x.get("status") or "")
        if st:
            statuses.append(st)
        if st in ("FAIL", "BLOCKED", "ENV") or x.get("block"):
            for f in x.get("findings") or []:
                if isinstance(f, dict):
                    rows.append(" ".join(str(f.get(k) or "") for k in ("severity", "where", "what", "expect")))
                elif f:
                    rows.append(str(f))
            for pr in x.get("problems") or []:
                if pr:
                    rows.append(str(pr))
            if x.get("why"):
                rows.append(str(x.get("why")))
    files = [str(f) for f in (plan.get("files") or []) if str(f).strip()]
    territory = [str(t) for t in (plan.get("territory") or []) if str(t).strip()]
    return rows, statuses, files, territory


def _norm_sig_line(s):
    s = re.sub(r"\s+", " ", str(s or "")).strip().lower()
    s = re.sub(r"第\s*\d+\s*轮", "第N轮", s)
    return s


def _fail_rows_from_plan(plan):
    """只取 status == FAIL 的步骤及其失败问题/位置；PASS/SKIP/BLOCKED 等步骤完全不参与指纹。"""
    rows, fail_statuses = [], []
    if not isinstance(plan, dict):
        return rows, fail_statuses
    steps = plan.get("steps") if isinstance(plan.get("steps"), dict) else {}
    for _name, x in steps.items():
        if not isinstance(x, dict):
            continue
        if str(x.get("status") or "").upper() != "FAIL":
            continue
        fail_statuses.append("FAIL")
        for f in _as_list(x.get("findings")):
            if isinstance(f, dict):
                rows.append(" ".join(str(f.get(k) or "") for k in ("severity", "where", "what", "expect")))
            elif f:
                rows.append(str(f))
        for pr in _as_list(x.get("problems")):
            if pr:
                rows.append(str(pr))
        if x.get("why"):
            rows.append(str(x.get("why")))
    return rows, fail_statuses


def fail_signature(plan=None, findings=None, problems=None, statuses=None):
    """失败指纹：只纳入 status == FAIL 的步骤及其标准化失败问题/位置指纹，归一空白大小写；
    PASS/SKIP 等非失败步骤彻底忽略，保证同一失败在不同 CI 状态或轮次下指纹严格一致。"""
    rows, fail_statuses = _fail_rows_from_plan(plan)
    if findings is not None:
        rows = _as_list(findings) + _as_list(problems)
    elif problems is not None:
        rows = _as_list(problems)
    if statuses is not None:
        fail_statuses = [str(s) for s in _as_list(statuses) if str(s).strip().upper() == "FAIL"]
    bits = []
    for x in rows:
        if isinstance(x, dict):
            bits.append(_norm_sig_line(" ".join(str(x.get(k) or "") for k in ("severity", "where", "what", "expect"))))
        else:
            bits.append(_norm_sig_line(x))
    if fail_statuses:
        bits.append("fail")
    bits = sorted({b for b in bits if b})
    if not bits:
        return ""
    return hashlib.sha256("\n".join(bits).encode("utf-8", "replace")).hexdigest()[:24]


fail_sig = fail_signature


def stored_last_fail_sig(st, thing=""):
    """从状态里取上轮失败指纹：支持 {活名: 指纹} 字典和老的单串写法。"""
    if not isinstance(st, dict):
        return ""
    v = st.get("last_fail_sig")
    if isinstance(v, dict):
        return str(v.get(thing) or "")
    if isinstance(v, str):
        return v
    rw = (st.get("auto_rework") or {}).get(thing)
    if isinstance(rw, dict):
        return str(rw.get("sig") or "")
    return ""


FAIL_SIG_HISTORY_MAX = 20


def record_fail_sig(st, thing, sig):
    """记录一次失败指纹到 st["fail_sig_history"][thing]：保序、相邻重复去重、只留最近 20 条。
    兼容老状态 dict 没有该键（自动补建），不抛错；返回该活的指纹列表副本（无效输入返回 []）。"""
    s = str(sig or "").strip()
    name = str(thing or "")
    if not isinstance(st, dict) or not name or not s:
        return []
    hist = st.get("fail_sig_history")
    if not isinstance(hist, dict):
        hist = {}
        st["fail_sig_history"] = hist
    arr = hist.get(name)
    arr = [str(x) for x in arr if str(x).strip()] if isinstance(arr, (list, tuple)) else []
    if not arr or arr[-1] != s:
        arr.append(s)
    if len(arr) > FAIL_SIG_HISTORY_MAX:
        arr = arr[-FAIL_SIG_HISTORY_MAX:]
    hist[name] = arr
    return list(arr)


def fail_sig_count(st, thing, sig):
    """读取 st["fail_sig_history"][thing] 中 sig 出现的次数；老状态缺键/格式不对一律返回 0。"""
    s = str(sig or "").strip()
    name = str(thing or "")
    if not isinstance(st, dict) or not name or not s:
        return 0
    hist = st.get("fail_sig_history")
    if not isinstance(hist, dict):
        return 0
    arr = hist.get(name)
    if not isinstance(arr, (list, tuple)):
        return 0
    return sum(1 for x in arr if str(x) == s)


def _read_brief_territory(brief_text):
    out = []
    for line in (brief_text or "").splitlines()[:80]:
        m = re.match(r"^\s*地盘\s*[：:]\s*(.*)$", line)
        if m:
            out += [x for x in re.split(r"[,\s，、]+", m.group(1).strip()) if x]
            break
    return out


def _norm_rel_path(s):
    """路径写法归一，只动前缀：反斜杠当斜杠、去掉字面的 ./ 和前导 /。
    点目录的前导点留着：.factory/、.agents/、.github/ 不能剥成 factory/（lstrip("./") 就会这样，点目录里的文件永远对不上原地盘）；
    ../x 也不动，仓外的路径不该匹配仓内的地盘（.. 段由 _in_territory 入口直接拦）。"""
    p = str(s or "").replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return p.lstrip("/")


def _has_dotdot(path):
    """按 / 拆开有 .. 段就算（反斜杠先当斜杠看）：.github/../src、..\\x、a//../b 都算；.factory/、... 这样的点目录不算。"""
    return ".." in str(path or "").replace("\\", "/").split("/")


def _in_territory(path, territory):
    if _has_dotdot(path):
        return False   # 带 .. 段的路径一律不算在地盘里：不折叠、不解析，免得 .github/../src/x.py 借地盘前缀越界（v0.17 红队 T04）
    if not territory:
        return True
    p = "/".join(seg for seg in _norm_rel_path(path).split("/") if seg and seg != ".")   # 折叠多余的 // 和 /./，点目录名（.factory）留着
    for pat in territory:
        pat = "/".join(seg for seg in _norm_rel_path(pat.strip()).split("/") if seg and seg != ".")
        if not pat:
            continue
        if p == pat or p.startswith(pat.rstrip("/") + "/") or fnmatch.fnmatch(p, pat):
            return True
        if pat.endswith("/**") and p.startswith(pat[:-3].rstrip("/") + "/"):
            return True
    return False


def _audit(root, st, thing, reason, action):
    """自动返工派发/护栏升级审计：直接原子追加到 <root>/.factory/pump/events.jsonl，
    不因主控未读被 wakes.append_event 分流到 events.pending.json；统一 JSON 行结构。"""
    if not root:
        return
    try:
        import wakes
        try:
            import placing
            reason = placing.safe_text(reason)
            action = placing.safe_text(action)
        except Exception:
            pass
        path = wakes.events_path(root)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with wakes.event_lock(root):
            now = time.time()
            ps = wakes.ProjectState(root, now=now)
            snap = ps.snapshot("")
            stx = st if isinstance(st, dict) else None
            ev_probe = {"reason": reason, "action": action}
            row = {"id": wakes.next_event_id(root, stx), "t": wakes.iso(now), "job": "",
                   "reason": reason, "action": action, "state": snap.get("phase", ""),
                   "thing": "", "cat": wakes.cat_of(ev_probe), "level": wakes.level_of(ev_probe),
                   "snap": snap, "count": 1, "last": wakes.iso(now)}
            line = wakes.dumps_row(row) + "\n"
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
            try:
                os.write(fd, line.encode("utf-8"))
            finally:
                os.close(fd)
            if stx is not None:
                try:
                    stx["ev_next"] = max(int(stx.get("ev_next", 1) or 1), int(row["id"]) + 1)
                except (TypeError, ValueError):
                    stx["ev_next"] = int(row["id"]) + 1
        return
    except Exception:
        pass
    # 兜底：wakes 不可用时也把同结构的一行直接追加进 events.jsonl，绝不落 events.pending.json
    try:
        path = os.path.join(root, ".factory", "pump", "events.jsonl")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        now = time.time()
        iso = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now))
        row = {"id": 1, "t": iso, "job": "", "reason": reason, "action": action, "state": "", "thing": "",
               "cat": "decide", "level": "notify", "snap": {}, "count": 1, "last": iso}
        line = json.dumps(row, ensure_ascii=False) + "\n"
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        try:
            os.write(fd, line.encode("utf-8"))
        finally:
            os.close(fd)
    except Exception:
        pass


def _blocker_detail(plan=None, findings=None, problems=None, kwargs=None):
    """护栏②：步骤 block=True 或任意 finding/problem 属阻断级（阻断/blocker/critical/high）。"""
    if isinstance(kwargs, dict) and kwargs.get("block") is True:
        return "block=True"
    steps = {}
    if isinstance(plan, dict):
        if plan.get("block") is True:
            return "plan.block=True"
        if isinstance(plan.get("steps"), dict):
            steps = plan["steps"]
    for name, x in steps.items():
        if isinstance(x, dict) and x.get("block") is True:
            return "步骤 {} 的 block=True".format(name)

    def sev_of(x):
        if isinstance(x, dict):
            return str(x.get("severity") or "").strip()
        s = str(x or "").strip()
        m = re.match(r"^(?:[-*]\s*)?[\[【]?([^\]】\s:：,，]{1,20})[\]】]?", s)
        return m.group(1).strip() if m else ""

    cands = [("finding", x) for x in _as_list(findings)]
    cands += [("problem", x) for x in _as_list(problems)]
    for name, x in steps.items():
        if isinstance(x, dict):
            cands += [("步骤 {} finding".format(name), f) for f in _as_list(x.get("findings"))]
            cands += [("步骤 {} problem".format(name), pr) for pr in _as_list(x.get("problems"))]
    for src, x in cands:
        sev = sev_of(x)
        if sev and sev.lower() in BLOCK_SEVERITIES:
            return "{} severity={}".format(src, sev)
    # v0.16 发版前体验 T03：severity 只认句首 token 不够——正文（what/msg/text 或 problem 串）里写着「阻断发布」的也要拦，
    # 「非阻断 / 无阻断 / 零阻断 / 不阻断 / 没有阻断 / 未阻断 / 0 个阻断 / 0 阻断」这类否定语境不算
    for src, x in cands:
        text = " ".join(str(x.get(k) or "") for k in ("what", "msg", "text")) if isinstance(x, dict) else str(x or "")
        for m in re.finditer("阻断", text):
            if not _NEG_BEFORE_BLOCK_RE.search(text[:m.start()]):
                return "{} 正文含「阻断」：{}".format(src, text.strip()[:60])
    return ""


_NEG_BEFORE_BLOCK_RE = re.compile(r"(?:非|无|零|不|没有|未|0\s*个?)\s*$")


def _worktree_path(root, thing, plan=None, st=None, kwargs=None):
    """找到这次返工对应的工作树：显式 worktree/wt 参数、状态里的 inflight、任务书头部声明，最后回落 _tmp/wt-<活名>。"""
    thing = str(thing or "")
    if not thing and isinstance(plan, dict):
        thing = str(plan.get("author_job") or "")

    def resolve(v):
        v = str(v or "").strip()
        if not v:
            return ""
        if os.path.isabs(v) or not root:
            return v
        return os.path.join(root, v)

    kw = kwargs if isinstance(kwargs, dict) else {}
    for k in ("worktree", "wt"):
        p = resolve(kw.get(k))
        if p:
            return p
    if isinstance(plan, dict):
        for k in ("worktree", "wt"):
            p = resolve(plan.get(k))
            if p:
                return p
    if isinstance(st, dict):
        inf = st.get("inflight") if isinstance(st.get("inflight"), dict) else {}
        keys = [thing] if thing else []
        if isinstance(plan, dict) and plan.get("author_job"):
            keys.append(str(plan.get("author_job")))
        for k in keys:
            x = inf.get(k)
            if isinstance(x, dict):
                p = resolve(x.get("worktree"))
                if p:
                    return p
    if not root or not thing:
        return ""
    default = os.path.join(root, "_tmp", "wt-" + thing)
    declared = ""
    for fn in (os.path.join(root, "_tmp", "factory", thing, "brief.run.md"),
               os.path.join(root, "_tmp", "factory", thing, "brief.md"),
               os.path.join(root, ".factory", "queue", thing, "brief.md")):
        try:
            if not os.path.isfile(fn):
                continue
            with open(fn, encoding="utf-8", errors="replace") as fh:
                for line in fh.read().splitlines()[:80]:
                    if not line.strip() or line.lstrip().startswith("#"):
                        break
                    if line.startswith("工作树："):
                        declared = line[len("工作树："):].strip()
                        break
            if declared:
                break
        except OSError:
            break
    if declared:
        p = resolve(declared)
        try:
            real_root = os.path.realpath(root)
            real = os.path.realpath(p)
            rel = os.path.relpath(real, real_root)
            if rel != os.curdir and not rel.startswith(".." + os.sep) and rel != ".." and not os.path.isabs(rel) and os.path.isdir(real):
                return p
        except (OSError, ValueError):
            pass
    return default


def _is_test_path(path):
    p = str(path or "").replace("\\", "/").lstrip("./")
    if not p:
        return False
    low = p.lower()
    if low.startswith("scripts/selfcheck/"):
        return True
    if "test" in low or "spec" in low:
        return True
    base = low.rsplit("/", 1)[-1]
    return fnmatch.fnmatch(base, "*_test.*") or fnmatch.fnmatch(base, "*.test.*") or fnmatch.fnmatch(base, "*.spec.*")


# 测试文件里新增的裸早退（return / return None / return True / return False / return 0，可带行尾注释）：放在哪个函数里都拦
_BARE_RETURN_RE = re.compile(r"^\s*return(?:\s*(?:None|True|False|0)?\s*(?:#.*)?)?$")
# 任意 return 语句：只在 hunk 所在函数是测试函数时拦（fixture/helper 的 return 值 不在这里）
_ANY_RETURN_RE = re.compile(r"^\s*return\b")


def _test_def_kind(body):
    """上下文行是不是函数/用例定义行：是就回 True（测试函数：def test_x、it(、test(、describe(）或 False（别的 def），不是回 None。"""
    m = re.match(r"\s*def\s+(\w+)", body)
    if m:
        return m.group(1).startswith("test_")
    if re.match(r"\s*(?:it|test|describe)\s*\(", body):
        return True
    return None


def _paren_delta(body):
    """一行里没配上的括号数（( [ 开、) ] 合）：先去掉字符串字面量和行尾注释再数。"""
    s = re.sub(r"\"[^\"\n]*\"|'[^'\n]*'", "", body)
    s = re.sub(r"\s#.*$", "", s)
    return len(re.findall(r"[(\[]", s)) - len(re.findall(r"[)\]]", s))


_HUNK_RE = re.compile(r"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@")


def _py_line_states(text, n):
    """能当 Python 解析的文件：按语法树取每行是不是 assert 语句跨到的行、是不是在测试函数体里
    （包住这一行的几层函数里取最里层，它叫 test_ 才算；测试函数里嵌套的 def 之后回到外层照样算）。
    解析不了（语法错、别的语言）回 (None, None)，调用方退回按行判断。"""
    try:
        tree = ast.parse(text)
    except (SyntaxError, ValueError, RecursionError):
        return None, None
    asserts = [x for x in ast.walk(tree) if isinstance(x, ast.Assert)]
    fns = [x for x in ast.walk(tree) if isinstance(x, (ast.FunctionDef, ast.AsyncFunctionDef))]
    regions, in_tests = [], []
    for i in range(1, n + 1):
        regions.append(any(x.lineno <= i <= (x.end_lineno or x.lineno) for x in asserts))
        hit = None
        for f in fns:      # 包住这一行的函数里最里层的那个（起始行最大）
            if f.lineno <= i <= (f.end_lineno or f.lineno) and (hit is None or f.lineno >= hit.lineno):
                hit = f
        in_tests.append(bool(hit and hit.name.startswith("test_")))
    return regions, in_tests


def _line_states(text):
    """整份文件逐行算两样状态（不看 diff 上下文窗口）：返回 (regions, in_tests)。
    regions[i]：第 i+1 行在多行断言区间里——assert 开了括号还没合上（含开头那行），或 Python assert 语句跨到的行；
    in_tests[i]：第 i+1 行在测试函数体里——按 def/it(/test(/describe( 行起、缩回那一级止，
    能当 Python 解析的再并上语法树的结果。读不到/解析不了的按行判断，偏严不偏松。"""
    lines = text.split("\n")
    regions, in_tests = [], []
    depth, kind, ind = 0, None, -1
    for body in lines:
        hit = depth > 0 or bool(TEST_ASSERT_RE.search(body))
        regions.append(hit)
        if hit:
            depth = max(0, depth + _paren_delta(body))
        cur = _test_def_kind(body)
        if cur is not None:
            kind, ind = cur, len(body) - len(body.lstrip())
        elif body.strip() and not body.lstrip().startswith("#") and len(body) - len(body.lstrip()) <= ind:
            kind = None   # 缩回到 def 那一级：这个函数到此为止
        in_tests.append(bool(kind))
    py_regions, py_tests = _py_line_states(text, len(lines))
    if py_regions is not None:
        regions = [a or b for a, b in zip(regions, py_regions)]
        in_tests = [a or b for a, b in zip(in_tests, py_tests)]
    return regions, in_tests


def _test_diff_violation(wt, base_ref=""):
    """护栏④真实 diff：检查工作树本轮返工范围（base_ref..HEAD；没给/无效就回退 HEAD^..HEAD）里
    测试文件是否删除了任意断言/用例行（deleted_total > 0，一删一增改写也拦；多行断言 assert ( … ) 区间里的行也算）、
    新增跳过标记，或测试函数里新增早退 return / 测试文件里新增裸 return。
    每行的状态按整份文件算（改前、改后各一份），hunk 里的行按自己的行号去查，不靠 diff 的上下文窗口：
    离 assert ( 多远的多行断言、离 def 多深的 return 都一样看得到。
    工作树不存在、不是 git 仓、没有新提交都安全跳过返回空串。"""
    if not wt or not os.path.isdir(wt):
        return ""

    def git(*args):
        try:
            return subprocess.run(["git", "-C", wt, "-c", "core.quotepath=false"] + list(args),
                                  capture_output=True, text=True, timeout=10)
        except (OSError, subprocess.SubprocessError, ValueError):
            return None

    p = git("rev-parse", "--is-inside-work-tree")
    if not p or p.returncode != 0 or (p.stdout or "").strip() != "true":
        return ""
    h = git("rev-parse", "--verify", "HEAD")
    if not h or h.returncode != 0:
        return ""
    head = (h.stdout or "").strip()
    base = ""
    br = str(base_ref or "").strip()
    if br:
        p = git("rev-parse", "--verify", "--quiet", br + "^{commit}")
        if p and p.returncode == 0 and (p.stdout or "").strip():
            cand = (p.stdout or "").strip()
            if cand == head:
                return ""   # 没有新提交：安全跳过
            a = git("merge-base", "--is-ancestor", cand, "HEAD")
            if a and a.returncode == 0:
                base = cand
    if not base:
        p = git("rev-parse", "--verify", "HEAD^")
        if not p or p.returncode != 0:
            return ""
        base = "HEAD^"
    rng = base + "..HEAD"
    p = git("diff", "--name-only", "-z", "--no-renames", rng)   # 不认改名：改名的测试文件两头都当测试文件查
    if not p or p.returncode != 0:
        return ""
    names = [x for x in (p.stdout or "").split("\0") if x]
    test_names = [x for x in names if _is_test_path(x)]
    if not test_names:
        return ""
    deleted_total = added_total = 0
    skip_hits = []
    return_hits = []
    def blob(rev):
        p = git("show", rev + ":" + name)
        return p.stdout if p and p.returncode == 0 else ""

    for name in test_names:
        d = git("diff", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames", "--unified=0", rng, "--", name)
        if not d or d.returncode != 0:
            continue
        old_regions, _ = _line_states(blob(base))     # - 行查改前那份；+ 行查改后那份
        _, new_tests = _line_states(blob(head))
        o = n = 0          # 下一条 - / + 行在改前 / 改后文件里的行号（hunk 头给的起点，逐行往下数）
        for line in (d.stdout or "").splitlines():
            m = _HUNK_RE.match(line)
            if m:
                o, n = int(m.group(1)), int(m.group(2))
                continue
            if not o and not n:   # 第一个 hunk 头之前：--- / +++ 文件头
                continue
            if line.startswith("-"):
                if o - 1 >= len(old_regions) or old_regions[o - 1]:   # 行号对不上（内容读不到）算删了断言
                    deleted_total += 1
                o += 1
            elif line.startswith("+"):
                body = line[1:]
                in_test = n - 1 >= len(new_tests) or new_tests[n - 1]   # 读不到内容算在测试函数里
                n += 1
                if TEST_SKIP_RE.search(body):
                    skip_hits.append("{}:{}".format(name, body.strip()[:80]))
                if TEST_ASSERT_RE.search(body):
                    added_total += 1
                if (in_test and _ANY_RETURN_RE.match(body)) or _BARE_RETURN_RE.match(body):
                    return_hits.append("{}:{}".format(name, body.strip()[:80]))
    if skip_hits:
        return "测试文件新增跳过标记（{}）".format("；".join(skip_hits[:3]))
    if return_hits:
        return "测试函数新增早退 return 跳过后续断言（{}）".format("；".join(return_hits[:3]))
    if deleted_total > 0:
        return "测试文件删除或改写了断言/用例行（删 {} 行，增 {} 行）".format(deleted_total, added_total)
    return ""



WIP_SUBJECT_PREFIX = "fac 在被掐断时替工人保存"


def is_wip_commit_subject(subject):
    """自动 WIP 抢救提交判定：主题以「fac 在被掐断时替工人保存」开头，或 wip:/[wip] 大小写不敏感前缀。"""
    s = str(subject or "").strip()
    if not s:
        return False
    if s.startswith(WIP_SUBJECT_PREFIX):
        return True
    low = s.lower()
    return low.startswith("wip:") or low.startswith("[wip]")


def check_rework_commits(*, wt, base_ref="", required_items=0):
    """护栏④的提交数闸：required_items>=1 时，本轮 before_head..HEAD 的非 WIP 提交数必须 >= required_items。
    自动 WIP 提交（主题以「fac 在被掐断时替工人保存」开头，或 wip:/[wip] 前缀）不计入。
    新127：before_head 本身是自动 WIP 提交且 HEAD 未前进（零编辑直接承接），或本轮区间仅含自动 WIP 提交，
    即使 required_items=0 也硬拦。"""
    try:
        ri = int(required_items)
    except (TypeError, ValueError):
        ri = 0
    if ri < 0:
        ri = 0
    if not wt or not os.path.isdir(wt):
        return ""
    def git(*args):
        try:
            return subprocess.run(["git", "-C", wt, "-c", "core.quotepath=false"] + list(args),
                                  capture_output=True, text=True, timeout=10)
        except (OSError, subprocess.SubprocessError, ValueError):
            return None
    p = git("rev-parse", "--is-inside-work-tree")
    if not p or p.returncode != 0 or (p.stdout or "").strip() != "true":
        return ""
    h = git("rev-parse", "--verify", "HEAD")
    if not h or h.returncode != 0:
        return ""
    head = (h.stdout or "").strip()
    br = str(base_ref or "").strip()
    if not br:
        return ""
    pv = git("rev-parse", "--verify", "--quiet", br + "^{commit}")
    if not pv or pv.returncode != 0 or not (pv.stdout or "").strip():
        return ""
    base = (pv.stdout or "").strip()
    anc = git("merge-base", "--is-ancestor", base, "HEAD")
    if not anc or anc.returncode != 0:
        return ""
    bs = git("log", "-1", "--format=%s", base)
    base_subj = (bs.stdout or "").strip() if bs and bs.returncode == 0 else ""
    base_is_wip = is_wip_commit_subject(base_subj)
    p = git("log", "--format=%s", base + "..HEAD")
    if not p or p.returncode != 0:
        return ""
    subjects = [ln for ln in (p.stdout or "").splitlines() if ln.strip() != ""]
    non_wip = [ln for ln in subjects if not is_wip_commit_subject(ln)]
    if base_is_wip and head == base:
        return "新127：HEAD 仍是自动 WIP 抢救提交且本轮零新增非 WIP 提交，禁止零编辑承接 WIP"
    if subjects and not non_wip:
        return "新127：本轮 before_head..HEAD 仅含自动 WIP 抢救提交（%s 个），无任何非 WIP 提交，禁止承接 WIP" % len(subjects)
    if len(non_wip) < ri:
        return "required_items=%s 但本轮非 WIP 提交仅 %s 个" % (ri, len(non_wip))
    return ""


def _rework_required_items(text):
    """上轮返工任务书里去重后的必改问题条数：只认「## 没过的问题」与标题含「判了」的节里的条目行（- / * / 1. 开头）。
    普通任务书没有这些节，返回 0。"""
    items = []
    seen = set()
    in_sec = False
    sec_level = 0
    for raw in (text or "").splitlines():
        line = raw.rstrip()
        mh = re.match(r"^(#{1,6})\s*(.*?)\s*$", line)
        if mh:
            lvl = len(mh.group(1))
            if in_sec and lvl <= sec_level:
                in_sec = False
            title = mh.group(2)
            if ("没过的问题" in title) or ("判了" in title):
                in_sec = True
                sec_level = lvl
            continue
        if not in_sec:
            continue
        m = re.match(r"^\s*(?:[-*+]|\d+[.)、])\s+(.*\S)\s*$", line)
        if not m:
            continue
        body = re.sub(r"^(?:审查|验收|走查|CI)\s*[：:]\s*", "", m.group(1).strip())
        key = re.sub(r"\s+", " ", body).strip().lower()
        if key and key not in seen:
            seen.add(key)
            items.append(body)
    return len(items)


class AutoReworkDecision(tuple):
    """(ok, reason) 二元组；直接当布尔用也对（bool(decision) == ok）。"""
    def __new__(cls, ok, reason):
        return tuple.__new__(cls, (bool(ok), str(reason)))

    def __bool__(self):
        return self[0]

    @property
    def ok(self):
        return self[0]

    @property
    def reason(self):
        return self[1]

    def __eq__(self, other):
        if isinstance(other, bool):
            return self[0] is other
        return tuple.__eq__(self, other)

    __hash__ = tuple.__hash__


def check_auto_rework(root=None, st=None, thing="", plan=None, max_rounds=None, rounds=0,
                      statuses=None, findings=None, problems=None, verdicts=None,
                      last_fail_sig="", fail_sig=None, brief_text="", territory=None,
                      files=None, raw=None, audit=True, **kwargs):
    """五道硬护栏，返回 AutoReworkDecision(ok, reason)。任一不满足立即停自动返工并升级主控 AI 技术决策：
    ① 轮次 < max_rounds 且仅含明确 FAIL（含 BLOCKED/ENV/判不了一律叫主控；plan 为空、缺 steps、steps 为空、步骤值不是 dict
       等半坏结构同样叫主控；结构合法但没有任何 FAIL 步骤——status 为空或只有 PASS/SKIP——也叫主控）；
    ② 仅限局部单测/lint/类型/代码小缺陷；步骤 block=True 或 finding severity 属阻断级（阻断/blocker/critical/high），
       或 findings/problem 正文写着「阻断」（非阻断/无阻断/0 阻断 不算），或触及契约/接口协议/.factory/goal.md/schema/扩地盘越界/外部凭据/安全权限，一律叫主控；
    ③ 对比上轮失败指纹 last_fail_sig（只取 FAIL 步骤，忽略 PASS/SKIP），同错连犯两轮立刻叫主控换层；
       指纹按 plan/findings/problems/statuses 实际算，调用方传的 fail_sig 盖不掉；调用方显式传的非空 fail_sig 与上轮一致也算同错；
       新106：同一失败指纹在状态历史 fail_sig_history 累计出现（含历史非连续同根因/手动重派）达 3 轮同样立刻硬停派换层/拆件；
    ④ 锁死原地盘、禁删测试断言（含本轮返工起始基线..HEAD 真实 diff 的删除/改写断言、多行断言区间、新增 skip/早退 return 检查）；
    ⑤ 记 events.jsonl 审计，交卷后照跑全套跨家审查+验收+CI。"""
    # 参数兼容：也认 round_no/round 与把 plan 当第一个位置参数
    if isinstance(root, dict) and plan is None:
        plan, root = root, None
    if "round_no" in kwargs and not rounds:
        rounds = kwargs.get("round_no")
    if "round" in kwargs and not rounds:
        rounds = kwargs.get("round")
    # v0.16 发版前体验 T03 + 验收 F1：plan 结构损坏一律 fail-closed，不往下当成「没有失败步骤」放行——
    # 不是 dict、steps 缺失/不是 dict/是空 dict、任一步骤值不是 dict（字符串、None、list）都算
    if plan is not None and (not isinstance(plan, dict) or not isinstance(plan.get("steps"), dict)
                             or not plan.get("steps")
                             or any(not isinstance(sv, dict) for sv in plan["steps"].values())):
        broken = "护栏①：plan 结构损坏，不是明确 FAIL，停止自动返工，升级主控 AI 做技术决策"
        if audit:
            _audit(root, st, thing, "自动返工升级", "【主控技术决策·不甩给用户】{} 自动返工已停止：{}。请主控 AI 定技术方案/拆分/换层，不要转给用户。".format(thing or "活", broken))
        return AutoReworkDecision(False, broken)
    rows, pstatuses, pfiles, pterr = _plan_rows(plan)
    raw_findings, raw_problems, raw_statuses = findings, problems, statuses
    if findings is None:
        findings = rows
    if problems is None:
        problems = []
    if statuses is None:
        statuses = pstatuses
    findings = _as_list(findings)
    problems = _as_list(problems)
    statuses = _as_list(statuses)
    if files is None:
        files = pfiles
    if territory is None:
        territory = pterr or _read_brief_territory(brief_text)
    if max_rounds is None:
        max_rounds = auto_rework_rounds(raw if raw is not None else config_auto_rework_raw(root))
    try:
        max_rounds = int(max_rounds)
    except (TypeError, ValueError):
        max_rounds = DEFAULT_AUTO_REWORK
    if max_rounds <= 0:
        return AutoReworkDecision(False, "FAC_AUTO_REWORK=0 关闭自动返工（手动返工路径照旧）")
    try:
        rounds = int(rounds or 0)
    except (TypeError, ValueError):
        rounds = 0
    if isinstance(verdicts, dict):
        verdict_vals = [str(v) for v in verdicts.values() if v is not None]
    else:
        verdict_vals = [str(v) for v in _as_list(verdicts) if v is not None]
    all_text = "\n".join([_finding_text(findings), _finding_text(problems)] + verdict_vals)
    status_vals = [str(x) for x in statuses if str(x).strip()]
    deny = ""

    # ① 轮次 + 仅明确 FAIL
    if rounds >= max_rounds:
        deny = "护栏①：轮次已满（已用 {} 轮，上限 max_rounds={}），停止自动返工，升级主控 AI 做技术决策".format(rounds, max_rounds)
    elif any(s.upper() in ("BLOCKED", "ENV", "STOPPED", "DROPPED") or s == "判不了" for s in status_vals + verdict_vals) \
            or re.search(r"\b(?:BLOCKED|ENV)\b|判不了", all_text):
        deny = "护栏①：结论含 BLOCKED/ENV/判不了，不是明确 FAIL，停止自动返工，升级主控 AI 做技术决策"
    # 验收 F1：带 plan 的调用（结构已合法）必须至少有一个明确 FAIL 步骤——status_vals 为空（{"steps": {"审查": {}}}）
    # 或只有 PASS/SKIP 都拦，不像老调用那样靠 findings/problems 非空放行；plan is None 的老调用（decide、自检）照旧
    elif not any(s.upper() == "FAIL" for s in status_vals) \
            and (plan is not None or (status_vals and not findings and not problems)):
        deny = "护栏①：没有明确 FAIL，停止自动返工，升级主控 AI 做技术决策"

    # ② 仅限局部单测/lint/类型/代码小缺陷；阻断级/敏感领域一律叫主控
    if not deny:
        bd = _blocker_detail(plan=plan, findings=raw_findings, problems=raw_problems, kwargs=kwargs)
        if bd:
            deny = "护栏②：{}，属阻断级非局部缺陷，停止自动返工，升级主控 AI 做技术决策".format(bd)
    if not deny:
        m = SENSITIVE_RE.search(all_text)
        if m:
            deny = "护栏②：findings 触及「{}」（契约/接口协议/goal.md/schema/扩地盘/凭据/安全权限等），不是局部小缺陷，升级主控 AI 做技术决策".format(m.group(0))
    if not deny and territory and files:
        outside = [f for f in files if not _in_territory(f, territory)]
        if outside:
            deny = "护栏②：改动文件扩地盘越界（{} 不在原地盘 {}），升级主控 AI 做技术决策".format("、".join(outside[:5]), " ".join(territory[:5]))

    # ③ 同错连犯两轮（失败指纹）
    # v0.16 发版前体验 T03 + 返工：按 plan/findings/problems/statuses 实际算出的指纹与上轮一致就拦，
    # 调用方传的 fail_sig="" 或伪造串盖不掉（以前传个空串/别的串就绕过同错拦截）；
    # 调用方显式传的非空 fail_sig 与上轮一致同样算命中（入参全空的老调用、传占位指纹的调用照常生效）
    if not deny:
        computed = fail_signature(plan=plan, findings=raw_findings, problems=raw_problems, statuses=raw_statuses)
        prev = last_fail_sig if last_fail_sig else stored_last_fail_sig(st, thing)
        same_computed = bool(computed) and str(prev) == str(computed)
        same_explicit = fail_sig is not None and bool(str(fail_sig).strip()) and str(prev) == str(fail_sig)
        cur_sig = computed or (str(fail_sig).strip() if fail_sig is not None else "")
        if prev and (same_computed or same_explicit):
            deny = "护栏③：同错连犯两轮（失败指纹 {} 一致），立刻停止自动返工、升级主控 AI 换层/改方案".format(
                str(computed if same_computed else fail_sig)[:12])
        elif cur_sig and fail_sig_count(st, thing, cur_sig) + 1 >= 3:
            deny = "护栏③（新106）：同根因失败指纹 {} 累计已达 3 轮，触发原则四硬停派，升级主控 AI 换层或拆件".format(
                str(cur_sig)[:12])

    # ④ 锁死原地盘与禁删测试断言
    if not deny:
        for k in ("territory_locked", "lock_territory", "test_assertions_locked", "forbid_test_delete"):
            if k in kwargs and kwargs.get(k) is False:
                deny = "护栏④：违反锁死原地盘/禁删测试断言（{} 为假），停止自动返工，升级主控 AI".format(k)
                break
    if not deny:
        m = TEST_DELETE_RE.search(all_text)
        if m:
            deny = "护栏④：问题涉及删除或弱化测试断言（{}），违反锁死原地盘与禁删测试断言，停止自动返工，升级主控 AI".format(m.group(0))
    if not deny:
        wt = _worktree_path(root, thing, plan=plan, st=st, kwargs=kwargs)
        base_ref = ""
        job = str(thing or "")
        if not job and isinstance(plan, dict):
            job = str(plan.get("author_job") or "")
        if root and job:
            try:
                with open(os.path.join(root, "_tmp", "factory", job, "before_head"),
                          encoding="utf-8", errors="replace") as fh:
                    base_ref = (fh.readline() or "").strip()
            except OSError:
                base_ref = ""
        bad = _test_diff_violation(wt, base_ref=base_ref)
        ri = 0
        if "required_items" in kwargs:
            try:
                ri = int(kwargs.get("required_items") or 0)
            except (TypeError, ValueError):
                ri = 0
        elif rounds >= 1 and root and job and base_ref:
            rwpath = os.path.join(root, "_tmp", "factory", job, "rework-{}.md".format(rounds))
            try:
                with open(rwpath, encoding="utf-8", errors="replace") as fh:
                    rwtext = fh.read()
            except OSError:
                rwtext = ""
            if rwtext.strip():
                ri = _rework_required_items(rwtext)
        commit_bad = ""
        if not bad and base_ref:
            need_commits = max(1, ri) if (rounds >= 1 or ri >= 1) else 0
            commit_bad = check_rework_commits(wt=wt, base_ref=base_ref, required_items=need_commits)
        if bad:
            deny = "护栏④：返工本轮提交{}，违反锁死原地盘与禁删测试断言，停止自动返工，升级主控 AI 做技术决策".format(bad)
        elif commit_bad:
            if "新127" in commit_bad:
                deny = "护栏④（新127）：{}，停止自动返工，升级主控 AI 做技术决策".format(commit_bad)
            else:
                deny = "护栏④：返工本轮提交数不足（{}），停止自动返工，升级主控 AI 做技术决策".format(commit_bad)

    ok = not deny
    if ok:
        reason = "五道护栏通过：第 {} 轮 < max_rounds={}，仅明确 FAIL 且属局部小缺陷，失败指纹不重复，原地盘锁定/禁删测试断言，交卷后照跑全套跨家审查+验收+CI".format(rounds + 1, max_rounds)
    else:
        reason = deny + "（提示归属主控 AI 技术决策，不把技术报错或返工单甩给用户）"
    if audit:
        if ok:
            _audit(root, st, thing, "自动返工", "{}：{}".format(thing or "活", reason))
        else:
            _audit(root, st, thing, "自动返工升级", "【主控技术决策·不甩给用户】{} 自动返工已停止：{}。请主控 AI 定技术方案/拆分/换层，不要转给用户。".format(thing or "活", reason))
    return AutoReworkDecision(ok, reason)


def can_auto_rework(root=None, st=None, thing="", plan=None, **kwargs):
    """五道硬护栏的布尔入口：任一不满足返回 False 并升级叫醒主控 AI（审计见 check_auto_rework）。"""
    return bool(check_auto_rework(root=root, st=st, thing=thing, plan=plan, **kwargs))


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
            "- 每条问题带着级别、文件:行、怎样算改好；缺哪样按原任务书的完成条件补。报告里逐条回应：问题编号、改了哪、怎么验的",
            "- 锁死原地盘：只能改原任务书 地盘： 列出的范围，不得新增地盘或越界改别的文件。",
            "- 禁止删除或弱化测试断言：不许删测试、skip、改断言期望来凑过；修不动就停下交给主控 AI。",
            "- 上轮问题（含 [轻]）逐条用 `form resolve F<编号> --as fixed|wontfix --why \"...\"` 登记去向；",
            "- 多条独立修复按项分提交，不把多个独立修复硬压进 1 个提交。",
            "- 交卷后照跑全套跨家审查+验收+CI，不跳步。", ""]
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
    if auto_rework_rounds(config_auto_rework_raw(root)) <= 0:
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
    max_rounds = auto_rework_rounds(config_auto_rework_raw(root))
    problems = [x for r in sorted(rw["parts"]) for x in rw["parts"][r].get("problems") or []]
    cur_sig = fail_signature(findings=problems)
    ok_auto, why_auto = check_auto_rework(root=root, st=st, thing=thing, max_rounds=max_rounds,
                                          rounds=n - 1, findings=problems, problems=[],
                                          last_fail_sig=stored_last_fail_sig(st, thing),
                                          fail_sig=cur_sig,
                                          brief_text=author_text, audit=True)
    # 与 conclude() 对齐：不论 ok_auto 真假，只要算出失败指纹就同步落 last_fail_sig 与累计历史，
    # 绝不因当轮被护栏拦下而丢失累计次数（主控手动重派后的下一轮仍能读到）
    if cur_sig:
        st.setdefault("last_fail_sig", {})[thing] = cur_sig
        record_fail_sig(st, thing, cur_sig)
    if not ok_auto:
        rws.pop(thing, None)
        st["rework_hist"].pop(thing, None)
        ctx["save"](root, st)
        ctx["emit"](root, st, "要返工", "【主控技术决策·不甩给用户】{} 自动返工已停止：{}。请主控 AI 对照历轮报告查清任务书前提/方案/拆分是否错了，定技术方案或拆分，禁止原样重派，也不要拿技术报错烦用户。历轮问题：{}".format(
            thing, why_auto, "；".join(hist + this)[-1500:]), job=thing, level="notify", step_mode=ctx["step_mode"])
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
    tail_hint = "（已连续返工第 {} 轮，主控顺手核一眼原任务书是否漏实查、漏自验命令或验收时限过紧，防撞闸；技术问题由主控 AI 决策，不甩给用户）".format(rw.get("round")) if int(rw.get("round") or 0) >= 2 else "不用接手，收工后泵自己再派全套跨家审查+验收+CI"
    action = "{} 第 {} 轮没过，返工任务书已入队：回作者那家{}，问题 {} 条，两边报告的位置都写在任务书里。{}".format(
        thing, rw.get("round"), "（{}）".format(rw["engine"]) if rw.get("engine") else "（由调度挑）", sum(len(p.get("problems") or []) for p in (rw.get("parts") or {}).values()), tail_hint)
    print("自动返工：{}".format(action), flush=True)
    if ctx.get("note"):
        ctx["note"](root, st, thing, "自动返工", action)   # 通知事件，不等人


def handoff(root, st, ctx):
    """每轮开头：上次被杀在“记了要入队、还没入队”的返工件补上。"""
    for thing in list((st.get("rework") or {}).keys()):
        handoff_one(root, st, thing, ctx)
