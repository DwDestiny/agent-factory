#!/usr/bin/env python3
"""Input: 任务书、工人填表命令或收活时的 out 目录参数。Output: 工人结果表的核对、写出和结论映射。Pos: 表结构、判据编号、状态值只在这一份定义；scripts/form 是工人手里的薄入口，fac 收活时也调这一份。"""
import datetime
import fcntl
import hashlib
import json
import os
import re
import stat
import shlex
import subprocess
import sys
import tempfile
import time

RESULT_V = 1
STEPS = ("build", "review", "accept", "walk", "ci")
STATUSES = ("PASS", "FAIL", "BLOCKED", "ENV")
ITEM_STATUSES = ("PASS", "FAIL", "SKIP")
CHECK_KINDS = ("测试", "接口")
KINDS = ("测试", "接口", "界面", "实机", "人看")
SEVERITIES = ("阻断", "中", "轻")
SEVERITY_ALIASES = {
    "高": "阻断", "严重": "阻断", "blocker": "阻断", "block": "阻断", "critical": "阻断", "high": "阻断",
    "中危": "中", "medium": "中", "med": "中", "major": "中",
    "建议": "轻", "minor": "轻", "low": "轻", "轻微": "轻", "低": "轻",
}
CATEGORIES = ("界面", "逻辑", "缺功能", "交互", "文案", "安全")
SOURCES = ("form", "prose", "factory", "none")   # factory：没有工人的那一道（CI），由工厂自己写同样的一份
AID_RE = re.compile(r"^A[1-9][0-9]*$")
FID_RE = re.compile(r"^F[1-9][0-9]*$")
SHA_RE = re.compile(r"^[0-9a-f]{40}([0-9a-f]{24})?$")
CRITERION_RE = re.compile(r"^(?:- )?A([1-9][0-9]*) \[(测试|接口|界面|实机|人看)\] +(\S(?:.*?\S)?)[ \t]*→[ \t]*(\S(?:.*?\S)?)[ \t]*$")
CRITERION_LIKE_RE = re.compile(r"^(?:-\s*)?A([1-9][0-9]*)(?=$|[\s\[（(：:])")
CRITERIA_SECTION_RE = re.compile(r"^##\s+(?:(?:(?:完成[/／]?验收|完成|验收)\s*)?判据|(?:完成|验收|交付)(?:[/／](?:完成|验收|交付))*\s*标准)(?:$|[（(\s：:])")
CRITERIA_STD_SECTION_RE = re.compile(r"^##\s+(?:完成|验收|交付)(?:[/／](?:完成|验收|交付))*\s*标准(?:$|[（(\s：:])")
FENCE_RE = re.compile(r"^[ \t]*(?:```|~~~)")
ROLE_STEP = {"作者": "build", "审查": "review", "设计": "review", "验收": "accept", "调研": "walk", "走查": "walk", "CI": "ci", "ci": "ci"}
STATE_NAME = "form-state.json"
RESULT_NAME = "result.json"
CONFIG_NAME = "form.json"
LOCK_NAME = ".form-lock"
MAX_TAIL = 4000
MAX_LOG = 65536


def utcnow():
    return datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def canonical(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def sha_text(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def atomic_write(path, text):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp = "%s.tmp.%d" % (path, os.getpid())
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def read_text(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def parse_criteria_text(text):
    """任务书里判据编号的唯一认法：行首 A<数字> [测试|接口|界面|实机|人看] 怎么做 → 期望；行首 '- ' 也认。"""
    out = []
    seen = {}
    for lineno, line in enumerate(text.replace("\r\n", "\n").replace("\r", "\n").split("\n"), 1):
        m = CRITERION_RE.match(line)
        if not m:
            continue
        aid = "A" + m.group(1)
        if aid in seen:
            raise ValueError("判据编号 %s 在第 %s 行和第 %s 行各出现一次" % (aid, seen[aid], lineno))
        seen[aid] = lineno
        out.append({"id": aid, "kind": m.group(2), "how": m.group(3).strip(), "expect": m.group(4).strip(), "line": lineno})
    return out


def parse_criteria_file(path):
    return parse_criteria_text(read_text(path))


def criteria_parse_errors(text, allow_legacy_criteria=False):
    """任务书判据节（## 判据 / ## 完成判据 / ## 验收判据 / ## 完成/验收判据，以及
    ## 验收标准 / ## 完成标准 / ## 交付标准，带不带冒号/括号都认，直到下一个 ^## 标题为止，
    跳过围栏代码块）里长得像判据行（行首 A<数字>，带不带 - 前缀都算）却解析不出有效判据的行。
    节内有实质条目却一条有效判据都没解析出来时也报错并给正确格式示例；
    allow_legacy_criteria=True 只对老的 ## 判据 节保留旧兼容（pump 队列入口沿用），标准别名节仍严格拦。
    节外的正文、作者报告和 stdout 摘录（哪怕以 A1 开头）不报判据解析错误。"""
    errs = []
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    state = {"in": False, "std": False, "fence": False, "heading_line": 0, "title": "", "content": False, "valid": 0, "err0": 0}

    def close_section():
        if state["in"] and state["content"] and state["valid"] == 0 and len(errs) == state["err0"]:
            if state["std"] or not allow_legacy_criteria:
                errs.append("第 %d 行 判据节「%s」有实质条目，却一条有效判据都没解析出来：要写 A<数字> [测试|接口|界面|实机|人看] 怎么做 → 期望"
                            "（例：A1 [测试] python3 -c \"print(1)\" → 退出 0）" % (state["heading_line"], state["title"]))

    def fmt(msg, lineno, aid):
        return "判据节「%s」第 %d 行 %s %s（要写 A<数字> [测试|接口|界面|实机|人看] 怎么做 → 期望，例：A1 [测试] python3 -c \"print(1)\" → 退出 0）" % (
            state["title"], lineno, aid, msg)

    for lineno, line in enumerate(lines, 1):
        if FENCE_RE.match(line):
            state["fence"] = not state["fence"]
            continue
        if state["fence"]:
            continue
        if re.match(r"^##\s", line):
            close_section()
            msec = CRITERIA_SECTION_RE.match(line)
            state["in"] = bool(msec)
            state["std"] = bool(CRITERIA_STD_SECTION_RE.match(line))
            state["content"] = False
            state["valid"] = 0
            state["err0"] = len(errs)
            if msec:
                state["heading_line"] = lineno
                state["title"] = line.strip().lstrip("#").strip()
            continue
        if not state["in"]:
            continue
        if line.strip():
            state["content"] = True
        if CRITERION_RE.match(line):
            state["valid"] += 1
            continue
        m = CRITERION_LIKE_RE.match(line)
        if not m:
            continue
        aid = "A" + m.group(1)
        s = line.strip()
        km = re.search(r"\[([^\]]+)\]", s)
        if km and km.group(1) not in KINDS:
            errs.append(fmt("的验法 [%s] 不在五类（测试/接口/界面/实机/人看）内" % km.group(1), lineno, aid))
        elif "→" not in s and "->" not in s:
            errs.append(fmt("缺少「→」分隔", lineno, aid))
        elif "→" in s:
            mb = re.match(r"^(?:-\s*)?A[1-9][0-9]*\s*\[[^\]]*\](.*)$", s)
            how, sep, expect = (mb.group(1) if mb else "").partition("→")
            if not sep:
                errs.append(fmt("写法不合规", lineno, aid))
            elif not how.strip():
                errs.append(fmt("空做法（→ 前面要写怎么做）", lineno, aid))
            elif not expect.strip():
                errs.append(fmt("空期望（→ 后面要写期望看到什么）", lineno, aid))
            else:
                errs.append(fmt("写法不合规", lineno, aid))
        else:
            errs.append(fmt("写法不合规", lineno, aid))
    close_section()
    return errs
def canonical_severity(value):
    if not isinstance(value, str):
        return None
    s = value.strip()
    if s in SEVERITIES:
        return s
    if s.lower() in SEVERITY_ALIASES:
        return SEVERITY_ALIASES[s.lower()]
    return SEVERITY_ALIASES.get(s)


def blocking_findings(findings):
    """填表状态里记下的中/阻断问题（finding 只有 form finding 落盘的字段，没有额外的已解决标记）。"""
    return [row for row in (findings or {}).values()
            if isinstance(row, dict) and canonical_severity(row.get("severity")) in ("阻断", "中")]


def role_step(role):
    if role in STEPS:
        return role
    return ROLE_STEP.get(role or "作者", "build")


def numkey(x):
    try:
        return int(x[1:])
    except (ValueError, TypeError):
        return 0


def git_run(wt, args, env=None):
    return subprocess.run(["git", "-C", wt] + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)


def current_commit(wt):
    p = git_run(wt, ["rev-parse", "HEAD"])
    if p.returncode != 0:
        raise ValueError("取不到当前提交号：git rev-parse HEAD 退出 %s" % p.returncode)
    return p.stdout.decode("ascii", "replace").strip()


def tree_fingerprint(wt):
    """工作树内容指纹：HEAD、暂存、未暂存和未跟踪内容叠起来的一份树；_tmp 整个不算（证据和填表状态写在里面）。"""
    fd, index = tempfile.mkstemp(prefix="fac-form-index-")
    os.close(fd)
    os.unlink(index)
    env = os.environ.copy()
    env["GIT_INDEX_FILE"] = index
    try:
        for args in (["read-tree", "HEAD"], ["add", "-A"], ["rm", "-r", "--cached", "-q", "--ignore-unmatch", "--", "_tmp"]):
            p = git_run(wt, args, env=env)
            if p.returncode != 0 and args[0] != "rm":
                raise ValueError("取工作树内容指纹失败：git %s 退出 %s" % (args[0], p.returncode))
        p = git_run(wt, ["write-tree"], env=env)
        if p.returncode != 0:
            raise ValueError("取工作树内容指纹失败：git write-tree 退出 %s" % p.returncode)
        tree = p.stdout.decode("ascii", "replace").strip()
        if not SHA_RE.match(tree):
            raise ValueError("取工作树内容指纹失败：git write-tree 打出的不像树对象号")
        return tree
    finally:
        try:
            os.unlink(index)
        except OSError:
            pass


def changed_files(wt, base):
    if not base:
        return []
    p = git_run(wt, ["diff", "--name-only", "-z", base + "...HEAD"])
    if p.returncode != 0:
        p = git_run(wt, ["diff", "--name-only", "-z", base + "..HEAD"])
    if p.returncode != 0:
        return []
    return [x for x in p.stdout.decode("utf-8", "replace").split("\0") if x]


def evidence_dir(wt):
    return os.path.join(wt, "_tmp", "evidence")


def norm_evidence(path, wt):
    if not isinstance(path, str) or not path.strip():
        return None, None, "证据路径没写"
    if "\0" in path or "\n" in path or "\r" in path:
        return None, None, "证据路径不能带控制字符"
    tmp_dir = os.path.join(wt, "_tmp")
    ev_base = evidence_dir(wt)
    if os.path.islink(tmp_dir) or os.path.islink(ev_base):
        return None, None, "证据目录 _tmp/evidence 是软链接或指到了工作树外"
    wt_real = os.path.realpath(wt)
    ev_real = os.path.realpath(ev_base)
    try:
        ev_inside = os.path.commonpath([wt_real, ev_real]) == wt_real and ev_real != wt_real
    except ValueError:
        ev_inside = False
    if not ev_inside:
        return None, None, "证据目录 _tmp/evidence 是软链接或指到了工作树外"
    rel = path.strip()
    if rel == "/dev/null" or os.path.realpath(rel) == os.path.realpath("/dev/null"):
        return None, None, "证据路径不能是 /dev/null：不是普通文件"
    if os.path.isabs(rel):
        try:
            rel = os.path.relpath(rel, wt)
        except ValueError:
            return None, None, "证据路径要写在当前工作树里"
    rel = rel.replace(os.sep, "/")
    while rel.startswith("./"):
        rel = rel[2:]
    if rel in ("", ".", "..") or rel.startswith("../") or "/../" in rel:
        return None, None, "证据路径不能爬出工作树"
    if not rel.startswith("_tmp/evidence/"):
        return None, None, "证据要放在 _tmp/evidence/ 里（远程、沙箱、本机都只靠这个目录取回）"
    full = os.path.join(wt, *rel.split("/"))
    base = ev_real
    real = os.path.realpath(full)
    devnull = os.path.realpath("/dev/null")
    if real == devnull or real == "/dev/null" or path.strip() == "/dev/null":
        return None, None, "证据路径不能是 /dev/null：不是普通文件"
    try:
        inside = os.path.commonpath([base, real]) == base
    except ValueError:
        inside = False
    if not inside:
        return None, None, "证据路径经软链接指到了 _tmp/evidence/ 外"
    try:
        st = os.stat(real)
    except OSError:
        return None, None, "证据文件不在：%s" % rel
    if not stat.S_ISREG(st.st_mode):
        return None, None, "证据不是普通文件：%s" % rel
    if not os.path.isfile(real):
        return None, None, "证据文件不在：%s" % rel
    return rel, real, ""


def state_paths(wt):
    ev = evidence_dir(wt)
    return ev, os.path.join(ev, STATE_NAME), os.path.join(ev, RESULT_NAME)


def new_state(cfg):
    return {"v": RESULT_V, "job": cfg["job"], "step": cfg["step"], "round": cfg["round"], "created_at": utcnow(), "items": {}, "findings": {}, "resolutions": {}}


def load_state(wt, cfg):
    ev, sp, _ = state_paths(wt)
    if not os.path.exists(sp):
        return new_state(cfg)
    try:
        st = json.loads(read_text(sp))
    except ValueError:
        raise ValueError("_tmp/evidence/%s 不是有效 JSON；别手改它，删掉后重新填" % STATE_NAME)
    if not isinstance(st, dict):
        raise ValueError("_tmp/evidence/%s 不是一张表；别手改它，删掉后重新填" % STATE_NAME)
    if st.get("job") != cfg["job"] or st.get("round") != cfg["round"] or st.get("step") != cfg["step"]:
        return new_state(cfg)
    if not isinstance(st.get("items"), dict) or not isinstance(st.get("findings"), dict):
        raise ValueError("_tmp/evidence/%s 的 items/findings 形状不对；别手改它，删掉后重新填" % STATE_NAME)
    if not isinstance(st.get("resolutions"), dict):
        st["resolutions"] = {}
    return st


def save_state(wt, st):
    st["updated_at"] = utcnow()
    atomic_write(state_paths(wt)[1], canonical(st) + "\n")


class locked_state(object):
    def __init__(self, wt, cfg):
        self.wt = wt
        self.cfg = cfg

    def __enter__(self):
        ev = evidence_dir(self.wt)
        os.makedirs(ev, exist_ok=True)
        self.lock = open(os.path.join(ev, LOCK_NAME), "a+")
        fcntl.flock(self.lock.fileno(), fcntl.LOCK_EX)
        self.state = load_state(self.wt, self.cfg)
        return self.state

    def __exit__(self, typ, val, tb):
        if typ is None:
            save_state(self.wt, self.state)
        fcntl.flock(self.lock.fileno(), fcntl.LOCK_UN)
        self.lock.close()
        return False


def load_worker_config():
    here = os.path.dirname(os.path.realpath(__file__))
    path = os.path.join(here, CONFIG_NAME)
    try:
        cfg = json.loads(read_text(path))
    except OSError:
        raise ValueError("没找到 %s：这个 form 不是 fac 派工时带进来的，重新派活" % CONFIG_NAME)
    except ValueError:
        raise ValueError("%s 不是有效 JSON：别手改它，重新派活" % CONFIG_NAME)
    if not isinstance(cfg, dict) or cfg.get("v") != RESULT_V or not isinstance(cfg.get("criteria"), list):
        raise ValueError("%s 形状不对：别手改它，重新派活" % CONFIG_NAME)
    return cfg


def criteria_map(cfg):
    out = {}
    for c in cfg.get("criteria") or []:
        if isinstance(c, dict) and isinstance(c.get("id"), str):
            out[c["id"]] = c
    return out


def bad(lines):
    for line in lines:
        sys.stderr.write(str(line) + "\n")
    return 2


def optparse(args, allowed):
    vals = {}
    i = 0
    while i < len(args):
        a = args[i]
        if not a.startswith("--"):
            raise ValueError("多出来的参数：%s" % a)
        key = a[2:]
        if "=" in key:
            key, val = key.split("=", 1)
            i += 1
        else:
            if i + 1 >= len(args):
                raise ValueError("--%s 后面缺值" % key)
            val = args[i + 1]
            i += 2
        if key not in allowed:
            raise ValueError("不认识的格子 --%s；能填：%s" % (key, "、".join("--" + x for x in allowed)))
        vals[key] = val
    return vals


def shell_words(args):
    if len(args) == 1:
        return args[0]
    return " ".join(shlex.quote(x) for x in args)


def shell_tokens(command, depth=0):
    """按 shell 词法拆词；引号里包着的嵌套命令也往下拆一层，重定向/&& 连写也能分开。"""
    try:
        lex = shlex.shlex(command, posix=True, punctuation_chars=True)
        lex.whitespace_split = True
        words = list(lex)
    except (TypeError, ValueError):
        try:
            words = shlex.split(command, posix=True)
        except ValueError:
            return None
    out = []
    for word in words:
        out.append(word)
        if depth < 4 and re.search(r"\s", word):
            nested = shell_tokens(word, depth + 1)
            if nested:
                out.extend(nested)
    return out


def tmp_path_candidate(word, wt):
    word = word.strip("`")
    if "=" in word:
        word = word.split("=", 1)[1]
    if word in ("$PWD", "${PWD}"):
        word = wt
    elif word.startswith("$PWD/") or word.startswith("${PWD}/"):
        word = wt + word.replace("${PWD}", "$PWD", 1)[4:]
    if not word or word.startswith("-") or "$" in word or "*" in word or "?" in word or "[" in word:
        return ""
    return word


PATH_CHARS = frozenset("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_./-+@%~,")
TMP_COMPONENT_RE = re.compile(r"(?<![A-Za-z0-9_])_tmp(?=/|$)")


def path_in_tmp(candidate, wt, bases):
    candidate = candidate if os.path.isabs(candidate) else os.path.join(wt, candidate)
    candidate = os.path.normpath(candidate)
    for c in (candidate, os.path.realpath(candidate)):
        for b in bases:
            try:
                if os.path.commonpath((b, c)) == b:
                    return True
            except ValueError:
                pass
    return False


def embedded_tmp_paths(command):
    """从代码片段/引号里抽出含 _tmp 分量的路径，交给 path_in_tmp 按工作树归一化判断。"""
    out = []
    for m in TMP_COMPONENT_RE.finditer(command):
        start = m.start()
        while start > 0 and command[start - 1] in PATH_CHARS:
            start -= 1
        end = m.end()
        while end < len(command) and command[end] in PATH_CHARS:
            end += 1
        out.append(command[start:end])
    return out


def command_depends_tmp(command, wt):
    """命令明显引用工作树 _tmp/ 时不能靠排除了 _tmp 的树指纹复用；解析不了按引用算，宁可重跑。"""
    words = shell_tokens(command)
    if words is None:
        return True
    base = os.path.normpath(os.path.join(wt, "_tmp"))
    bases = {base, os.path.realpath(base)}
    candidates = []
    for word in words:
        word = tmp_path_candidate(word, wt)
        if word:
            candidates.append(word)
    candidates.extend(embedded_tmp_paths(command))
    for candidate in candidates:
        if path_in_tmp(candidate, wt, bases):
            return True
    return False


def tail_bytes(path, limit):
    size = os.path.getsize(path)
    with open(path, "rb") as f:
        if size > limit:
            f.seek(size - limit)
        data = f.read()
    return data, size


def blank_stdout_file(path):
    """工人 stdout 是不是 0 字节或全空白；读不到时不在这里冒充空输出。"""
    try:
        if os.path.getsize(path) == 0:
            return True
        with open(path, "rb") as f:
            while True:
                data = f.read(65536)
                if not data:
                    return True
                if data.strip():
                    return False
    except OSError:
        return False


def has_blank_stdout_error(errors):
    return any(isinstance(e, str) and ("stdout 为空" in e or "输出为空" in e) for e in errors or [])


def write_check_log(path, command, rc, elapsed, commit, tree, output, total_size):
    head = [
        "命令：%s" % command,
        "退出码：%s" % rc,
        "用时秒：%.3f" % elapsed,
        "提交号：%s" % commit,
        "工作树内容指纹：%s" % tree,
        "记录时间：%s" % utcnow(),
    ]
    if total_size > MAX_LOG:
        head.append("输出超过 %d 字节，只留末尾。" % MAX_LOG)
    text = "\n".join(head) + "\n\n"
    text += output.decode("utf-8", "replace")
    if not text.endswith("\n"):
        text += "\n"
    atomic_write(path, text)


def reusable_check(item, command, commit, tree, wt):
    """同轮同树同命令、上次机器记录已过的 check：证据还在就能复用，不在本轮重复烧一遍重命令。"""
    if not isinstance(item, dict) or item.get("source") != "check" or item.get("status") != "PASS":
        return False
    chk = item.get("check")
    if not isinstance(chk, dict) or chk.get("command") != command or chk.get("exit_code") != 0:
        return False
    if item.get("commit") != commit or item.get("tree") != tree or chk.get("commit") != commit or chk.get("tree") != tree:
        return False
    rel, _real, why = norm_evidence(item.get("evidence"), wt)
    return bool(rel) and not why


def run_check(cfg, args):
    wt = os.getcwd()
    crits = criteria_map(cfg)
    force = False
    if args and args[0] == "--force":
        force = True
        args = args[1:]
    if len(args) > 1 and args[1] == "--force":
        force = True
        args = args[:1] + args[2:]
    if len(args) < 3 or args[1] != "--":
        return bad(["用法：form check [--force] <A编号> -- <命令>（或 form check <A编号> --force -- <命令>）", "例：form check A1 -- python3 -m pytest tests/test_x.py"])
    aid, cmdargs = args[0], args[2:]
    if aid not in crits:
        return bad(["没有这个判据编号：%s；这件任务书里的编号：%s" % (aid, "、".join(sorted(crits, key=numkey)) or "（没有）")])
    crit = crits[aid]
    if crit.get("kind") not in CHECK_KINDS:
        return bad(["%s 是[%s]，不能用 form check 代替看；用 form item %s PASS|FAIL|SKIP --got \"看到什么\" --evidence <路径>" % (aid, crit.get("kind"), aid)])
    commit = current_commit(wt)
    tree = tree_fingerprint(wt)
    command = shell_words(cmdargs)
    depends_tmp = command_depends_tmp(command, wt)
    if not force and not depends_tmp:
        with locked_state(wt, cfg) as st:
            old = st.get("items", {}).get(aid)
            if reusable_check(old, command, commit, tree, wt):
                print("%s PASS：同树同命令上次已退出 0，复用证据 %s；要重跑加 --force。若命令依赖 `_tmp/` 等被忽略文件请加 `--force`。" % (aid, old.get("evidence")))
                return 0
    ev = evidence_dir(wt)
    os.makedirs(ev, exist_ok=True)
    logrel = "_tmp/evidence/form-check-%s-%s-%s.log" % (aid, int(time.time() * 1000), os.getpid())
    logpath = os.path.join(wt, *logrel.split("/"))
    rawfd, rawpath = tempfile.mkstemp(prefix="fac-form-out-")
    os.close(rawfd)
    start = time.time()
    try:
        with open(rawpath, "wb") as out:
            if len(cmdargs) == 1:
                p = subprocess.Popen(["/bin/bash", "-c", cmdargs[0]], cwd=wt, stdout=out, stderr=subprocess.STDOUT)
            else:
                p = subprocess.Popen(cmdargs, cwd=wt, stdout=out, stderr=subprocess.STDOUT)
            rc = p.wait()
        elapsed = time.time() - start
    except OSError as e:
        rc = 127
        elapsed = time.time() - start
        with open(rawpath, "ab") as out:
            out.write(("命令没能启动：%s\n" % e).encode("utf-8", "replace"))
    output, total_size = tail_bytes(rawpath, MAX_LOG)
    try:
        os.unlink(rawpath)
    except OSError:
        pass
    write_check_log(logpath, command, rc, elapsed, commit, tree, output, total_size)
    tail = output.decode("utf-8", "replace")[-MAX_TAIL:]
    got = "退出 %s，用时 %.3f 秒；输出末尾：%s" % (rc, elapsed, tail[-600:])
    item = {
        "id": aid,
        "status": "PASS" if rc == 0 else "FAIL",
        "expect": crit.get("expect", ""),
        "got": got,
        "evidence": logrel,
        "source": "check",
        "recorded_at": utcnow(),
        "commit": commit,
        "tree": tree,
        "check": {
            "recorded_by": "form check",
            "command": command,
            "exit_code": rc,
            "duration_seconds": round(elapsed, 3),
            "output_tail": tail,
            "commit": commit,
            "tree": tree,
        },
    }
    with locked_state(wt, cfg) as st:
        st["items"][aid] = item
    print("%s %s：退出 %s，证据 %s" % (aid, item["status"], rc, logrel))
    return 0


def record_item(cfg, args):
    wt = os.getcwd()
    crits = criteria_map(cfg)
    if len(args) < 2:
        return bad(["用法：form item <A编号> PASS|FAIL|SKIP --got \"看到什么\" --evidence <路径>"])
    aid, status = args[0], args[1]
    if aid not in crits:
        return bad(["没有这个判据编号：%s；这件任务书里的编号：%s" % (aid, "、".join(sorted(crits, key=numkey)) or "（没有）")])
    if status not in ITEM_STATUSES:
        return bad(["%s 的状态值不在表里：%s；能选：%s" % (aid, status, "|".join(ITEM_STATUSES))])
    crit = crits[aid]
    if crit.get("kind") == "测试":
        return bad(["%s 是[测试]，模型写的不算；用 form check %s -- <命令>，由脚本记退出码和输出末尾" % (aid, aid)])
    try:
        opts = optparse(args[2:], ("got", "evidence"))
    except ValueError as e:
        return bad([e])
    miss = [x for x in ("got", "evidence") if not opts.get(x, "").strip()]
    if miss:
        return bad(["缺格：%s；form item 每格都要填" % "、".join("--" + x for x in miss)])
    rel, real, why = norm_evidence(opts["evidence"], wt)
    if why:
        return bad([why, "先把证据写进 _tmp/evidence/，再照实填 --evidence"])
    commit = current_commit(wt)
    tree = tree_fingerprint(wt)
    item = {"id": aid, "status": status, "expect": crit.get("expect", ""), "got": opts["got"], "evidence": rel,
            "source": "item", "recorded_at": utcnow(), "commit": commit, "tree": tree}
    with locked_state(wt, cfg) as st:
        st["items"][aid] = item
    print("记下了 %s %s，证据 %s" % (aid, status, rel))
    return 0


def record_finding(cfg, args):
    wt = os.getcwd()
    crits = criteria_map(cfg)
    if not args:
        return bad(["用法：form finding <F编号> --criterion <A编号> --severity <阻断|中|轻> --category <类别> --where <文件:行 或 页面> --what \"问题\" --expect \"应该怎样\""])
    fid = args[0]
    if not FID_RE.match(fid):
        return bad(["问题编号要写成 F<数字>，如 F1；收到：%s" % fid])
    try:
        opts = optparse(args[1:], ("criterion", "severity", "category", "where", "what", "expect"))
    except ValueError as e:
        return bad([e])
    errs = []
    need = ("criterion", "severity", "category", "where", "what", "expect")
    miss = [x for x in need if not opts.get(x, "").strip()]
    if miss:
        errs.append("缺格：%s" % "、".join("--" + x for x in miss))
    if opts.get("criterion") and opts["criterion"] not in crits:
        errs.append("criterion 指不到判据：%s；能选：%s" % (opts["criterion"], "、".join(sorted(crits, key=numkey)) or "（没有）"))
    sev = canonical_severity(opts.get("severity", ""))
    if opts.get("severity") and sev is None:
        errs.append("severity 值不在表里：%s；能选：%s" % (opts["severity"], "|".join(SEVERITIES)))
    if opts.get("category") and opts["category"] not in CATEGORIES:
        errs.append("category 值不在表里：%s；能选：%s" % (opts["category"], "|".join(CATEGORIES)))
    if errs:
        return bad(errs)
    row = {"id": fid, "criterion": opts["criterion"], "severity": sev, "category": opts["category"],
           "where": opts["where"], "what": opts["what"], "expect": opts["expect"], "recorded_at": utcnow()}
    with locked_state(wt, cfg) as st:
        st["findings"][fid] = row
    print("记下了 %s（%s，%s）" % (fid, row["severity"], row["criterion"]))
    return 0


def record_resolution(cfg, args):
    wt = os.getcwd()
    if not args:
        return bad(["用法：form resolve <F编号> --as fixed|wontfix --why \"<一句话理由>\""])
    fid = args[0]
    if not FID_RE.match(fid):
        return bad(["问题编号要写成 F<数字>，如 F1；收到：%s" % fid])
    try:
        opts = optparse(args[1:], ("as", "why"))
    except ValueError as e:
        return bad([e])
    if not opts.get("as", "").strip() or not opts.get("why", "").strip():
        miss = [x for x in ("as", "why") if not opts.get(x, "").strip()]
        return bad(["缺格：%s；form resolve 每格都要填" % "、".join("--" + x for x in miss)])
    as_val = opts["as"].strip()
    if as_val not in ("fixed", "wontfix"):
        return bad(["--as 只能选 fixed 或 wontfix；收到：%s" % as_val])
    why = opts["why"]
    if not why.strip():
        return bad(["--why 不能为空"])
    if len(why) > 200:
        return bad(["--why 超过 200 字（%s 字）" % len(why)])
    with locked_state(wt, cfg) as st:
        if not isinstance(st.get("resolutions"), dict):
            st["resolutions"] = {}
        st["resolutions"][fid] = {"id": fid, "disposition": as_val, "why": why, "recorded_at": utcnow()}
    print("记下了 %s %s" % (fid, as_val))
    return 0


def state_digest(st):
    x = dict(st)
    x.pop("updated_at", None)
    return sha_text(canonical(x))


def result_digest(res):
    x = dict(res)
    x.pop("machine", None)
    return sha_text(canonical(x))


def receipt_for(st, round_id, commit, tree, result_sha):
    payload = {"state": state_digest(st), "round": round_id, "commit": commit, "tree": tree, "result": result_sha}
    return sha_text(canonical(payload))


def sorted_rows(rows):
    return [rows[k] for k in sorted(rows, key=numkey)]


def hexok(x):
    return isinstance(x, str) and bool(SHA_RE.match(x))


def validate_result(res, criteria, wt, job, step, round_id, state=None, parse_errors=None, prior_findings=None):
    errors = []
    mismatches = []
    if not isinstance(res, dict):
        return ["result.json 不是一张 JSON 表"], mismatches
    if res.get("v") != RESULT_V:
        errors.append("v 不是 %s" % RESULT_V)
    for key, want in (("job", job), ("step", step), ("round", round_id)):
        if res.get(key) != want:
            errors.append("%s 对不上：表里是 %s，这一轮是 %s" % (key, res.get(key), want))
    if res.get("status") not in STATUSES:
        errors.append("status 值不在表里：%s；能选：%s" % (res.get("status"), "|".join(STATUSES)))
    why = res.get("why")
    if not isinstance(why, str) or not why.strip():
        errors.append("why 没写")
    elif len(why) > 200:
        errors.append("why 超过 200 字（%s 字）" % len(why))
    if "notes" in res and not isinstance(res.get("notes"), str):
        errors.append("notes 只能是文字")
    cmap = {c["id"]: c for c in criteria}
    expected = sorted(cmap, key=numkey)
    items = res.get("items")
    if not isinstance(items, list):
        errors.append("items 不是列表")
        items = []
    ids = []
    current_tree = None
    try:
        current_tree = tree_fingerprint(wt)
    except ValueError as e:
        errors.append(str(e))
    for item in items:
        if not isinstance(item, dict):
            errors.append("items 里有一格不是表")
            continue
        aid = item.get("id")
        if not isinstance(aid, str) or not AID_RE.match(aid):
            errors.append("items 里有编号不像 A<数字>：%s" % aid)
            continue
        ids.append(aid)
        if aid not in cmap:
            errors.append("%s 不在这件任务书的判据里" % aid)
            continue
        crit = cmap[aid]
        if item.get("status") not in ITEM_STATUSES:
            errors.append("%s status 值不在表里：%s；能选：%s" % (aid, item.get("status"), "|".join(ITEM_STATUSES)))
        if item.get("expect") != crit.get("expect"):
            errors.append("%s expect 被写过：这格只认任务书里的期望" % aid)
        if not isinstance(item.get("got"), str) or not item.get("got", "").strip():
            errors.append("%s got 没写" % aid)
        rel, _real, ewhy = norm_evidence(item.get("evidence"), wt)
        if ewhy:
            errors.append("%s 证据不合格：%s" % (aid, ewhy))
        if not hexok(item.get("commit")):
            errors.append("%s 缺记录时的提交号" % aid)
        if not hexok(item.get("tree")):
            errors.append("%s 缺记录时的工作树内容指纹" % aid)
        elif current_tree and item.get("tree") != current_tree:
            errors.append("%s 记完后代码又改过：重跑或重填 %s，再 submit" % (aid, aid))
        if crit.get("kind") == "测试":
            chk = item.get("check")
            if item.get("source") != "check" or not isinstance(chk, dict) or chk.get("recorded_by") != "form check":
                errors.append("%s 是[测试]，只认 form check 记的；模型手填的不算" % aid)
            else:
                if not isinstance(chk.get("command"), str) or not chk.get("command"):
                    errors.append("%s 的 check 缺命令" % aid)
                if not isinstance(chk.get("exit_code"), int) or isinstance(chk.get("exit_code"), bool):
                    errors.append("%s 的 check 缺退出码" % aid)
                if not isinstance(chk.get("duration_seconds"), (int, float)) or isinstance(chk.get("duration_seconds"), bool):
                    errors.append("%s 的 check 缺用时" % aid)
                if not isinstance(chk.get("output_tail"), str):
                    errors.append("%s 的 check 缺输出末尾" % aid)
        if item.get("status") == "PASS" and item.get("source") == "check":
            chk = item.get("check") or {}
            if isinstance(chk, dict) and chk.get("exit_code") != 0:
                errors.append("%s PASS 但 form check 记的退出码是 %s" % (aid, chk.get("exit_code")))
    dup = sorted({x for x in ids if ids.count(x) > 1}, key=numkey)
    if dup:
        errors.append("判据编号重复：%s" % "、".join(dup))
    missing = [x for x in expected if x not in ids]
    extra = [x for x in ids if x not in expected]
    if missing:
        errors.append("少编号：%s；逐条补：form check <A> -- <命令>，或 form item <A> ..." % "、".join(missing))
    if extra:
        errors.append("多出不属于这件任务书的编号：%s" % "、".join(extra))
    if res.get("status") == "PASS" and parse_errors:
        errors.append("任务书判据解析有错（parse_errors），不能交 PASS：%s" % "；".join(str(x) for x in parse_errors[:4]))
    if res.get("status") == "PASS":
        baditems = [x.get("id") for x in items if isinstance(x, dict) and x.get("status") != "PASS"]
        if baditems:
            errors.append("PASS 里夹着没过的：%s；改成 FAIL/BLOCKED/ENV，或补过后重交" % "、".join(str(x) for x in baditems))
    findings = res.get("findings")
    if not isinstance(findings, list):
        errors.append("findings 不是列表")
        findings = []
    fids = []
    for row in findings:
        if not isinstance(row, dict):
            errors.append("findings 里有一格不是表")
            continue
        fid = row.get("id")
        if not isinstance(fid, str) or not FID_RE.match(fid):
            errors.append("问题编号不像 F<数字>：%s" % fid)
            continue
        fids.append(fid)
        if row.get("criterion") not in cmap:
            errors.append("%s criterion 指不到判据：%s" % (fid, row.get("criterion")))
        if canonical_severity(row.get("severity")) is None:
            errors.append("%s severity 值不在表里：%s；能选：%s" % (fid, row.get("severity"), "|".join(SEVERITIES)))
        if row.get("category") not in CATEGORIES:
            errors.append("%s category 值不在表里：%s；能选：%s" % (fid, row.get("category"), "|".join(CATEGORIES)))
        for key in ("where", "what", "expect"):
            if not isinstance(row.get(key), str) or not row.get(key, "").strip():
                errors.append("%s 缺格：%s" % (fid, key))
    fdup = sorted({x for x in fids if fids.count(x) > 1}, key=numkey)
    if fdup:
        errors.append("问题编号重复：%s" % "、".join(fdup))
    if step == "review" and res.get("status") == "PASS":
        serious = [row for row in findings if isinstance(row, dict) and canonical_severity(row.get("severity")) in ("阻断", "中")]
        if serious:
            desc = "、".join("%s（%s）" % (row.get("id") or "?", canonical_severity(row.get("severity"))) for row in serious[:8])
            errors.append("审查记了阻断/中级问题（%s），不能交 PASS；改成 FAIL" % desc)
    resolutions = res.get("resolutions")
    if resolutions is None:
        resolutions = []
    if resolutions and not isinstance(resolutions, list):
        errors.append("resolutions 不是列表")
        resolutions = []
    rmap = {}
    for row in resolutions or []:
        if not isinstance(row, dict):
            errors.append("resolutions 里有一格不是表")
            continue
        fid = row.get("id")
        if not isinstance(fid, str) or not FID_RE.match(fid):
            errors.append("resolutions 里有编号不像 F<数字>：%s" % fid)
            continue
        if fid in rmap:
            errors.append("问题编号重复：%s" % fid)
        rmap[fid] = row
        if row.get("disposition") not in ("fixed", "wontfix"):
            errors.append("%s disposition 值不在表里：%s；能选：fixed|wontfix" % (fid, row.get("disposition")))
        why = row.get("why")
        if not isinstance(why, str) or not why.strip():
            errors.append("%s resolutions 缺理由" % fid)
    if res.get("status") == "PASS" and prior_findings:
        for fid in prior_findings:
            if fid not in rmap:
                errors.append("%s 未处置：form resolve %s --as fixed|wontfix --why \"...\"" % (fid, fid))

    machine = res.get("machine")
    if not isinstance(machine, dict):
        errors.append("machine 一格缺失或不是表：这格由 form submit 写，不能手补")
    else:
        if not hexok(machine.get("commit")):
            errors.append("machine.commit 不像提交号")
        if not hexok(machine.get("tree")):
            errors.append("machine.tree 不像工作树内容指纹")
        elif current_tree and machine.get("tree") != current_tree:
            errors.append("submit 以后代码又改过：重新跑受影响的判据，再 submit")
        if state is not None:
            want_state = state_digest(state)
            if machine.get("state_sha256") != want_state:
                errors.append("result.json 和 form-state.json 对不上：像是手改过 result.json；用 form 重新 submit")
            want_receipt = receipt_for(state, round_id, machine.get("commit", ""), machine.get("tree", ""), result_digest(res))
            if machine.get("receipt") != want_receipt:
                errors.append("result.json 的填表回执对不上：像是手改过；用 form 重新 submit")
        elif machine.get("state_sha256") or machine.get("receipt"):
            errors.append("form-state.json 不在，核不了填表回执")
    return errors, mismatches


def build_result(cfg, st, status, why, notes):
    wt = os.getcwd()
    commit = current_commit(wt)
    tree = tree_fingerprint(wt)
    res = {"v": RESULT_V, "job": cfg["job"], "step": cfg["step"], "round": cfg["round"], "commit": commit,
           "status": status, "items": sorted_rows(st["items"]), "findings": sorted_rows(st["findings"]),
           "why": why, "notes": notes or ""}
    resolutions = st.get("resolutions") or {}
    prior = cfg.get("prior_findings") or []
    if resolutions or prior:
        res["resolutions"] = sorted_rows(resolutions)
    machine = {"recorded_by": "form submit", "commit": commit, "tree": tree,
               "state_sha256": state_digest(st), "receipt": receipt_for(st, cfg["round"], commit, tree, result_digest(res)), "at": utcnow()}
    res["machine"] = machine
    return res


def submit_result(cfg, args):
    wt = os.getcwd()
    if len(args) < 1:
        return bad(["用法：form submit PASS|FAIL|BLOCKED|ENV --why \"一句话说明\" [--notes \"备注\"]"])
    status = args[0]
    if status not in STATUSES:
        return bad(["status 值不在表里：%s；能选：%s" % (status, "|".join(STATUSES))])
    try:
        opts = optparse(args[1:], ("why", "notes"))
    except ValueError as e:
        return bad([e])
    why = opts.get("why", "")
    if not why.strip():
        return bad(["缺格：--why。一句话说明为什么是这个结论，最多 200 字"])
    with locked_state(wt, cfg) as st:
        state_copy = json.loads(canonical(st))
    res = build_result(cfg, state_copy, status, why, opts.get("notes", ""))
    errors, _ = validate_result(res, cfg.get("criteria") or [], wt, cfg["job"], cfg["step"], cfg["round"], state_copy,
                                parse_errors=cfg.get("parse_errors") or [],
                                prior_findings=cfg.get("prior_findings") or [])
    if status == "PASS":
        blk = blocking_findings(state_copy.get("findings") or {})
        if blk:
            desc = "、".join("%s（%s）" % (r.get("id") or "?", r.get("severity") or "") for r in blk[:8])
            msg = "存在中/阻断问题，结论只能交 FAIL 或先修完复验，不得交 PASS：%s" % desc
            if msg not in errors:
                errors.append(msg)
    if errors:
        lines = ["不能交，逐条补："] + ["- " + x for x in errors]
        return bad(lines)
    atomic_write(state_paths(wt)[2], canonical(res) + "\n")
    print("已交：%s（%s 条判据，%s 条问题）→ _tmp/evidence/result.json" % (status, len(res["items"]), len(res["findings"])))
    return 0


def show_status(cfg):
    wt = os.getcwd()
    st = load_state(wt, cfg)
    ids = sorted((c.get("id") for c in cfg.get("criteria") or [] if c.get("id")), key=numkey)
    for aid in ids:
        item = st.get("items", {}).get(aid)
        print("%s\t%s" % (aid, item.get("status") if item else "没填"))
    print("findings\t%s" % len(st.get("findings", {})))
    print("resolutions\t%s" % len(st.get("resolutions", {}) or {}))
    return 0


def worker_main(args):
    if not args or args[0] in ("help", "-h", "--help"):
        print("用法：form check [--force] <A编号> -- <命令>\n"
              "      form item <A编号> PASS|FAIL|SKIP --got \"看到什么\" --evidence <路径>\n"
              "      form finding <F编号> --criterion <A编号> --severity <阻断|中|轻> --category <界面|逻辑|缺功能|交互|文案|安全> --where <文件:行 或 页面> --what \"问题\" --expect \"应该怎样\"\n"
              "      form resolve <F编号> --as fixed|wontfix --why \"<一句话理由>\"\n"
              "      form submit PASS|FAIL|BLOCKED|ENV --why \"一句话说明\" [--notes \"备注\"]\n"
              "      form status")
        return 0
    try:
        cfg = load_worker_config()
        cmd, rest = args[0], args[1:]
        if cmd == "check":
            return run_check(cfg, rest)
        if cmd == "item":
            return record_item(cfg, rest)
        if cmd == "finding":
            return record_finding(cfg, rest)
        if cmd == "resolve":
            return record_resolution(cfg, rest)
        if cmd == "submit":
            return submit_result(cfg, rest)
        if cmd == "status":
            return show_status(cfg)
        return bad(["没有这个子命令：%s" % cmd])
    except ValueError as e:
        return bad([e])


def parse_prior_findings_text(text):
    """上轮返工任务书里待核销的问题编号（F<数字>），按数字升序去重抽出。
    只认上轮问题节（`## 没过的问题` / 标题含「判了」的节，write_rework、gen_rework 的真实产出，
    如 `- 审查：F1 [中] ...` / `- 验收：F2 [轻] ...`）与显式的「待处置问题：F1, F2」行；
    普通首轮任务书没有这些节，正文里出现 [中]/F1 或「判了」示例也不误抽，返回 []。"""
    found = set()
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
        hit = in_sec or bool(re.search(r"待处置问题\s*[：:]?\s*F[1-9][0-9]*", line))
        if not hit:
            continue
        for m in re.finditer(r"(?<![A-Za-z0-9])F[1-9][0-9]*(?![0-9])", line):
            found.add(int(m.group(0)[1:]))
    return ["F%d" % n for n in sorted(found)]


def cmd_config(args):
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--brief", required=True)
    ap.add_argument("--job", required=True)
    ap.add_argument("--step", required=True)
    ap.add_argument("--round", required=True)
    ap.add_argument("--dir", required=True)
    ap.add_argument("--prior-findings", default="")
    ns = ap.parse_args(args)
    if ns.step not in STEPS:
        sys.stderr.write("step 值不在表里：%s；能选：%s\n" % (ns.step, "|".join(STEPS)))
        return 2
    try:
        text = read_text(ns.brief)
        criteria = parse_criteria_text(text)
    except (OSError, ValueError) as e:
        sys.stderr.write("判据编号读不出来：%s\n" % e)
        return 2
    parse_errors = criteria_parse_errors(text)
    if (ns.prior_findings or "").strip():
        prior = [x.strip() for x in ns.prior_findings.split(",") if x.strip()]
    else:
        prior = parse_prior_findings_text(text)
    cfg = {"v": RESULT_V, "job": ns.job, "step": ns.step, "round": ns.round, "criteria": criteria,
           "parse_errors": parse_errors, "prior_findings": prior, "generated_at": utcnow()}
    os.makedirs(ns.dir, exist_ok=True)
    atomic_write(os.path.join(ns.dir, CONFIG_NAME), canonical(cfg) + "\n")
    return 0


def load_json_file(path):
    try:
        return json.loads(read_text(path)), ""
    except OSError as e:
        return None, "读不到 %s：%s" % (path, e)
    except ValueError as e:
        return None, "%s 不是有效 JSON：%s" % (path, e)


def prose_status(v):
    return {"YES": "PASS", "NO": "FAIL", "判不了": "BLOCKED"}.get(v or "", "BLOCKED")


STATUS_VERDICTS = {"PASS": "YES", "FAIL": "NO", "BLOCKED": "判不了", "ENV": "判不了"}
PROSE_WORD_VERDICTS = {"VERIFIED": "YES", "NOT_VERIFIED": "NO", "INCONCLUSIVE": "判不了"}
PROSE_CONCLUSION_WORDS = ("NOT_VERIFIED", "INCONCLUSIVE", "VERIFIED", "PASS", "FAIL", "BLOCKED", "ENV", "YES", "NO", "判不了")
VERDICT_MAP = {}
VERDICT_MAP.update(STATUS_VERDICTS)
VERDICT_MAP.update(PROSE_WORD_VERDICTS)
for _w in ("YES", "NO", "判不了"):
    VERDICT_MAP[_w] = _w
PROSE_CONCLUSION_RE = re.compile(r"^(" + "|".join(sorted(PROSE_CONCLUSION_WORDS, key=len, reverse=True)) + r")(?=$|[\s*#`_（(。，；,.!！:：—-])")
PROSE_WORD_RE = re.compile(r"^[ \t]*(?:(?:verdict|VERDICT|结论)[ \t]*[：:][ \t]*)?(NOT_VERIFIED|INCONCLUSIVE|VERIFIED)(?![A-Za-z0-9_])")
# 结论词两侧的强调/反引号排版符（**PASS**、`PASS`、PASS**（已核）**）不算结论词；下划线紧贴字母数字时是连接符（VERIFIED_YES），留着
PROSE_MARK_LEAD_RE = re.compile(r"^(?:[*#`]+|_(?![A-Za-z0-9]))+")
PROSE_MARK_TAIL_RE = re.compile(r"(?:[*#`]+|(?<![A-Za-z0-9])_)+[ \t]*$")


def prose_words(text):
    """报告正文里行首写到的结论词（代码块、引用行不算），和 fac 里的 vwords 同一认法。"""
    out = []
    fence = False
    for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if re.match(r"^[ \t]*(```|~~~)", line):
            fence = not fence
            continue
        if fence or re.match(r"^[ \t]*>", line):
            continue
        s = line.strip().lstrip("- \t")
        for ch in "*#`":
            s = s.replace(ch, "")
        m = PROSE_WORD_RE.match(s)
        if m and m.group(1) not in out:
            out.append(m.group(1))
    return out


def prose_conclusion(path):
    """从工人 stdout.txt 认散文结论：先认最后一行“结论：”，没有再认验收常见的 VERIFIED 等词。返回 {words, verdict}。"""
    try:
        text = read_text(path)
    except OSError:
        return {"words": "", "verdict": ""}
    last = None
    for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if "结论：" in line or "结论:" in line:
            last = line
    words = ""
    verdict = ""
    if last is not None:
        s = last.strip()
        m = re.search(r"结论[：:](.+)$", s)
        val = m.group(1) if m else ""
        val = val.lstrip()
        while val and val[0] in " \t*#_`":
            val = val[1:]
        val = val.strip()
        mm = PROSE_CONCLUSION_RE.match(val)
        if mm:
            w = mm.group(1)
            words, verdict = w + PROSE_MARK_LEAD_RE.sub("", val[mm.end():]), VERDICT_MAP.get(w, "判不了")
        elif val:
            words, verdict = val, "判不了"
        words = PROSE_MARK_TAIL_RE.sub("", words)
    found = prose_words(text)
    if found and last is None:
        worst = "NOT_VERIFIED" if "NOT_VERIFIED" in found else ("INCONCLUSIVE" if "INCONCLUSIVE" in found else "VERIFIED")
        words, verdict = " ".join(found), PROSE_WORD_VERDICTS[worst]
    return {"words": words, "verdict": verdict}


def prose_conflict_for(status, prose):
    """结果表有效而散文写的是另一个结论时，返回冲突详情（表的状态、散文写的词、说明）。"""
    if status not in STATUSES or not isinstance(prose, dict):
        return None
    words = (prose.get("words") or "").strip()
    pv = prose.get("verdict") or ""
    if not words or not pv:
        return None
    tv = STATUS_VERDICTS.get(status, "判不了")
    if tv == pv:
        return None
    text = "结果表与散文结论不一（表：%s，散文：%s），按规矩以机核过的结果表为准" % (status, words)
    return {"table": status, "table_status": status, "table_verdict": tv, "prose": words, "prose_words": words,
            "prose_verdict": pv, "text": text}


def valid_form_result(out_dir):
    """从收活目录读主控核过有效的结果表；不是结果表、没核过、或无效都返回 None。"""
    data, err = load_json_file(os.path.join(out_dir, RESULT_NAME))
    if err or not isinstance(data, dict):
        return None
    if data.get("source") != "form" or data.get("valid") is not True:
        return None
    if data.get("status") not in STATUSES:
        return None
    return data


def clip_text(text, limit):
    s = " ".join(str(text or "").split())
    return s if len(s) <= limit else s[:max(0, limit - 1)] + "…"


def form_result_wake(res):
    """把核过有效的结果表压成叫醒摘要：状态、原因、失败条目、findings、散文冲突，以及按状态的下一步。"""
    if not isinstance(res, dict) or res.get("status") not in STATUSES:
        return None
    status = res.get("status")
    bits = []
    why = clip_text(res.get("why") or "", 200)
    if why:
        bits.append("原因：%s" % why)
    fails = []
    for item in res.get("items") or []:
        if isinstance(item, dict) and item.get("status") != "PASS":
            got = clip_text(item.get("got") or "", 140)
            fails.append("%s %s（%s）" % (item.get("id") or "?", item.get("status") or "?", got or "没写看到什么"))
    if fails:
        bits.append("失败条目：%s" % "；".join(fails[:8]))
    issues = []
    for row in res.get("findings") or []:
        if isinstance(row, dict):
            issues.append("%s（%s/%s）%s @%s" % (row.get("id") or "?", row.get("severity") or "", row.get("category") or "",
                                              clip_text(row.get("what") or "", 140), clip_text(row.get("where") or "", 60)))
    if issues:
        bits.append("问题：%s" % "；".join(issues[:8]))
    notes = clip_text(res.get("notes") or "", 120)
    if notes:
        bits.append("备注：%s" % notes)
    conflict = res.get("prose_conflict")
    ctext = ""
    if isinstance(conflict, dict):
        ctext = conflict.get("text") or ""
    elif isinstance(conflict, str):
        ctext = conflict
    if ctext:
        bits.append(ctext)
    if status == "FAIL":
        nxt = "把失败条目合成一份返工任务书重新入队，再起泵"
    elif status == "BLOCKED":
        nxt = "需要主控或外部解除阻塞（见上面阻塞原因）后重新入队，再起泵"
    elif status == "ENV":
        nxt = "修环境后重跑（不算一轮）"
    else:
        nxt = ""
    return {"status": status, "summary": "；".join(bits), "next": nxt, "env": status == "ENV", "conflict": ctext}


def stale_shared_result(raw, job, step, round_id):
    """工作树里那份 result.json 是不是别的活、或同一件活另一阶段留下的旧表。
    反伪造：job 和 step 都对得上、只是轮次不对的，不算旧表遗留，仍按结果表严格拦截（valid=false）。"""
    if raw.get("job") == job and raw.get("step") == step:
        return False
    return raw.get("round") != round_id


def _unlaunched_error(out_dir, worker_rc):
    """工人没派出去时的强制错误；返回错误文案或 None。"""
    if not out_dir:
        out_dir = ""
    if worker_rc == 75:
        return "工人没派出去（排队超时，worker_rc=75）"
    not_sent = os.path.join(out_dir, "not-sent") if out_dir else ""
    if not_sent and os.path.exists(not_sent):
        return "工人没派出去（%s 存在）" % not_sent
    envfail = os.path.join(out_dir, "envfail") if out_dir else ""
    if envfail and os.path.isfile(envfail):
        try:
            text = read_text(envfail)
        except OSError:
            text = ""
        if "没派出去" in text or "排队超时" in text:
            return "工人没派出去（envfail：%s）" % ("没派出去" if "没派出去" in text else "排队超时")
    return None


def collect_result(ns):
    wt = ns.worktree or ""
    evres = os.path.join(wt, "_tmp", "evidence", RESULT_NAME) if wt else ""
    raw = None
    source = "none"
    errors = []
    mismatches = []
    criteria = []
    brief_parse_errors = []
    prior_findings = []
    if ns.brief and os.path.exists(ns.brief):
        try:
            btext = read_text(ns.brief)
            criteria = parse_criteria_text(btext)
            brief_parse_errors = criteria_parse_errors(btext)
            prior_findings = parse_prior_findings_text(btext)
        except (OSError, ValueError) as e:
            errors.append("判据编号读不出来：%s" % e)
    commit = ""
    tree = ""
    files = []
    if wt:
        try:
            commit = current_commit(wt)
        except ValueError as e:
            errors.append(str(e))
        try:
            tree = tree_fingerprint(wt)
        except ValueError as e:
            errors.append(str(e))
        files = changed_files(wt, ns.base)
    state = None
    state_err = None
    sp = os.path.join(wt, "_tmp", "evidence", STATE_NAME) if wt else ""
    if sp and os.path.exists(sp):
        state, state_err = load_json_file(sp)
        if state_err:
            state = None
    ignored_old = False
    if evres and os.path.exists(evres):
        raw, jerr = load_json_file(evres)
        source = "form"
        if jerr:
            errors.append(jerr)
            raw = None
        elif isinstance(raw, dict) and stale_shared_result(raw, ns.job, ns.step, ns.round):
            # 共享工作树里别的活/另一阶段留下的旧表（作者 build 的表被审查 review 读到）：不算是这一轮的结果表，落回散文兜底
            mismatches.append("忽略共享工作树遗留的旧阶段结果表（job=%s step=%s round=%s；这一轮是 job=%s step=%s round=%s）" % (
                raw.get("job"), raw.get("step"), raw.get("round"), ns.job, ns.step, ns.round))
            # 同目录的 form-state.json 也是那一阶段的：不拿它核填表回执，也不报它的错
            state = None
            ignored_old = True
            raw = None
            source = "none"
    if state_err and not ignored_old:
        errors.append(state_err)
        state = None
    stdout_path = getattr(ns, "stdout", "") or ""
    if not stdout_path:
        out_abs = os.path.abspath(ns.out)
        if os.path.basename(out_abs) == RESULT_NAME:
            cand = os.path.join(os.path.dirname(out_abs), "stdout.txt")
            if os.path.exists(cand):
                stdout_path = cand
    blank_stdout = bool(stdout_path and os.path.isfile(stdout_path) and blank_stdout_file(stdout_path))
    if blank_stdout:
        errors.append("工人 stdout 为空，未产生有效本轮交付：%s" % stdout_path)
    if raw is not None:
        verrs, vmis = validate_result(raw, criteria, wt, ns.job, ns.step, ns.round, state, parse_errors=brief_parse_errors,
                                     prior_findings=prior_findings)
        errors.extend(verrs)
        mismatches.extend(vmis)
        if isinstance(raw, dict):
            wc = raw.get("commit")
            if wc != commit:
                mismatches.append("提交号以 git 为准：表里是 %s，git 是 %s" % (wc, commit))
            machine = raw.get("machine") if isinstance(raw.get("machine"), dict) else {}
            items = raw.get("items") if isinstance(raw.get("items"), list) else []
            findings = raw.get("findings") if isinstance(raw.get("findings"), list) else []
            status = raw.get("status") if raw.get("status") in STATUSES else "BLOCKED"
            why = raw.get("why") if isinstance(raw.get("why"), str) else ""
            notes = raw.get("notes") if isinstance(raw.get("notes"), str) else ""
        else:
            machine, items, findings, status, why, notes = {}, [], [], "BLOCKED", "", ""
    else:
        # 旧表被忽略时 source 已回到 none，这里就按散文兜底或 source=none 走
        if source == "form":
            machine, items, findings, status, why, notes = {}, [], [], "BLOCKED", "", ""
        elif ns.prose_verdict and not blank_stdout:
            source = "prose"
            machine, items, findings = {}, [], []
            status = prose_status(ns.prose_verdict)
            why = "旧散文报告兜底；这一版把判定抄进结果表"
            notes = ""
        else:
            source = "none"
            machine, items, findings = {}, [], []
            status = "BLOCKED"
            why = "工人输出为空（0B），未产生有效交付" if blank_stdout else "工人没交结果表；代码和报告照这一版照旧收"
            notes = ""
    out_dir = os.path.dirname(os.path.abspath(ns.out))
    if not (source == "form" and not errors):
        ue = _unlaunched_error(out_dir, ns.worker_rc)
        if ue:
            source = "none"
            machine, items, findings = {}, [], []
            status = "BLOCKED"
            commit = ""
            files = []
            why = ue
            notes = ""
            if not any(isinstance(e, str) and ("没派出去" in e or "排队超时" in e) for e in errors):
                errors.append(ue)
    valid = not errors
    if source == "none":
        valid = False
    if not valid:
        status = "BLOCKED"
    resolutions = raw.get("resolutions") if isinstance(raw, dict) and isinstance(raw.get("resolutions"), list) else []
    out = {"v": RESULT_V, "job": ns.job, "step": ns.step, "round": ns.round, "commit": commit,
           "status": status, "items": items, "findings": findings, "why": why, "notes": notes,
           "files": files, "source": source, "valid": valid, "errors": errors, "mismatches": mismatches,
           "resolutions": resolutions, "machine": machine,
           "controller": {"collected_at": utcnow(), "commit": commit, "tree": tree, "files": files,
                          "worker_rc": ns.worker_rc, "base": ns.base or ""}}
    if source == "form" and valid and isinstance(raw, dict):
        stdout_path = os.path.join(os.path.dirname(os.path.abspath(ns.out)), "stdout.txt")
        prose = prose_conclusion(stdout_path)
        conflict = prose_conflict_for(status, prose)
        if conflict:
            out["prose_conflict"] = conflict
            out["prose_words"] = prose.get("words", "")
            out["prose_verdict"] = prose.get("verdict", "")
    atomic_write(ns.out, canonical(out) + "\n")
    print("source=%s valid=%s status=%s errors=%d" % (source, str(valid).lower(), status, len(errors)))
    return 0


def cmd_collect(args):
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--job", required=True)
    ap.add_argument("--step", required=True)
    ap.add_argument("--round", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--brief", default="")
    ap.add_argument("--worktree", default="")
    ap.add_argument("--base", default="")
    ap.add_argument("--worker-rc", type=int, default=0)
    ap.add_argument("--prose-verdict", default="")
    ap.add_argument("--stdout", default="")
    ns = ap.parse_args(args)
    if ns.step not in STEPS:
        sys.stderr.write("step 值不在表里：%s；能选：%s\n" % (ns.step, "|".join(STEPS)))
        return 2
    try:
        return collect_result(ns)
    except (OSError, ValueError) as e:
        sys.stderr.write("结果表收不进：%s\n" % e)
        return 1


def result_verdict(path):
    res, err = load_json_file(path)
    if err or not isinstance(res, dict):
        return 1, ""
    source = res.get("source")
    if source == "none":
        return 0, ""
    if source not in SOURCES:
        return 1, ""
    if source == "form" and res.get("valid") is not True:
        return 0, "判不了"
    return 0, {"PASS": "YES", "FAIL": "NO", "BLOCKED": "判不了", "ENV": "判不了"}.get(res.get("status"), "判不了")


def result_status(path):
    """结果表的状态本身（PASS、FAIL、BLOCKED、ENV），泵按它决定往下走、重跑还是叫人。工人没交表是空串；
    交了表可核不过（像手改过）是 BLOCKED：这种重跑没用，得人看。"""
    rc, _ = result_verdict(path)
    if rc:
        return 1, ""
    res, err = load_json_file(path)
    if err or not isinstance(res, dict):
        return 1, ""
    if res.get("source") == "none":
        return 0, ""
    if res.get("source") == "form" and res.get("valid") is not True:
        return 0, "BLOCKED"
    return 0, res.get("status") if res.get("status") in STATUSES else ""


def cmd_verdict(args):
    if len(args) != 1:
        return 2
    rc, v = result_verdict(args[0])
    if v:
        print(v)
    return rc


def cmd_conflict(args):
    """把有效结果表与 stdout.txt 散文结论的冲突记进 result.json，并打出说明；没有冲突不打。"""
    if len(args) not in (1, 2):
        return 2
    path = args[0]
    stdout = args[1] if len(args) > 1 else ""
    res, err = load_json_file(path)
    if err or not isinstance(res, dict):
        return 1
    if res.get("source") != "form" or res.get("valid") is not True or res.get("status") not in STATUSES:
        return 0
    old = res.get("prose_conflict") if isinstance(res.get("prose_conflict"), dict) else None
    if stdout and os.path.isfile(stdout):
        prose = prose_conclusion(stdout)
        conflict = prose_conflict_for(res.get("status"), prose)
        if conflict:
            res["prose_conflict"] = conflict
            res["prose_words"] = prose.get("words", "")
            res["prose_verdict"] = prose.get("verdict", "")
            atomic_write(path, canonical(res) + "\n")
            print(conflict["text"])
            return 0
        if old:
            res.pop("prose_conflict", None)
            res.pop("prose_words", None)
            res.pop("prose_verdict", None)
            atomic_write(path, canonical(res) + "\n")
        return 0
    if old and old.get("text"):
        print(old.get("text"))
    return 0


def cmd_mark_prose(args):
    if len(args) != 2 or args[1] not in ("YES", "NO", "判不了"):
        return 2
    path, verdict = args
    res, err = load_json_file(path)
    if err or not isinstance(res, dict):
        return 1
    # 工人填的表、验收收活时定的判定都不动；只有按报告现认出来的可以跟着报告改
    if res.get("source") == "form":
        return 0
    errs = res.get("errors") if isinstance(res.get("errors"), list) else []
    if any(isinstance(e, str) and ("没派出去" in e or "排队超时" in e) for e in errs):
        res["source"] = "none"
        res["valid"] = False
        res["status"] = "BLOCKED"
        res["commit"] = ""
        res["files"] = []
        atomic_write(path, canonical(res) + "\n")
        return 0
    stdout = os.path.join(os.path.dirname(os.path.abspath(path)), "stdout.txt")
    if os.path.isfile(stdout) and blank_stdout_file(stdout):
        res["source"] = "none"
        res["status"] = "BLOCKED"
        res["why"] = "工人输出为空（0B），未产生有效交付"
        res["valid"] = False
        msg = "工人 stdout 为空，未产生有效本轮交付"
        errs = res.get("errors")
        if isinstance(errs, list):
            if not has_blank_stdout_error(errs):
                errs.append(msg)
        else:
            res["errors"] = [msg]
        atomic_write(path, canonical(res) + "\n")
        return 0
    if res.get("source") == "prose" and (res.get("step") == "accept" or res.get("status") == prose_status(verdict)):
        return 0
    res["source"] = "prose"
    res["status"] = prose_status(verdict)
    res["why"] = "旧散文报告兜底；这一版把判定抄进结果表"
    res["valid"] = not (isinstance(res.get("errors"), list) and res.get("errors"))
    atomic_write(path, canonical(res) + "\n")
    return 0


def cmd_source(args):
    if len(args) != 1:
        return 2
    res, err = load_json_file(args[0])
    if err or not isinstance(res, dict):
        return 1
    src = res.get("source")
    if src in SOURCES:
        print(src)
        return 0
    return 1


def cmd_state(args):
    if len(args) != 1:
        return 2
    res, err = load_json_file(args[0])
    if err or not isinstance(res, dict):
        return 1
    src = res.get("source")
    if src not in SOURCES:
        return 1
    print("%s %s %s" % (src, str(res.get("valid") is True).lower(), res.get("status") if res.get("status") in STATUSES else "BLOCKED"))
    return 0


def main(argv):
    if len(argv) < 2:
        sys.stderr.write("用法：forms.py <worker|config|collect|verdict|source|state|conflict|mark-prose|rolestep> …\n")
        return 2
    cmd, args = argv[1], argv[2:]
    if cmd == "worker":
        return worker_main(args)
    if cmd == "config":
        return cmd_config(args)
    if cmd == "collect":
        return cmd_collect(args)
    if cmd == "verdict":
        return cmd_verdict(args)
    if cmd == "conflict":
        return cmd_conflict(args)
    if cmd == "mark-prose":
        return cmd_mark_prose(args)
    if cmd == "source":
        return cmd_source(args)
    if cmd == "state":
        return cmd_state(args)
    if cmd == "rolestep" and len(args) == 1:
        print(role_step(args[0]))
        return 0
    sys.stderr.write("没有这个入口：%s\n" % cmd)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
