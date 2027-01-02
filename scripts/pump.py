#!/usr/bin/env python3
"""持续派活的泵：主管不守着一件件等。只做机械的事——派、收、按规则接下一步；要人判断就退出叫醒。

Input:  .factory/queue/<活名>/brief.md（头部行：角色：、引擎：<名字> <理由>（不写由泵按规矩挑）、类型：、地盘：、预估：、风险：、急：、批：、资源：、需要：、依赖：、优先：、时限：、最前：、场所：、工作树：、作者工作树：、短验收：，写法见 parse_brief；
        绕过：<闸名> <理由> 只认开头几行，见 BYPASS_GATES）；
        占用账 ~/.config/factory/leases/；out 目录本轮新写的 rc 和结论行
Output: 后台起 fac run；.factory/queue/ready.tsv 记验收审查双 YES；.factory/pump/state.json 泵的状态；
        --step 的叫醒写 .factory/pump/events.jsonl（一行一个 JSON：id、t、job、reason、action；已读游标 events.read，超 1MB 轮转成 .1）
Pos:    调度改造第 9 步。场所决定只调 placing.place()，不自己算。触发：一件结束、队列新增、60 秒兜底。
        fac pump --step --max N 在项目根跑一步：收完的收掉、按队列试放、最多派 N 件，标准输出最后一行是 JSON，退出 0；
        自己出错退非 0，拿不到本项目泵锁退 11。调度室每轮对每个项目叫一次；--max 0 只收结果不派（暂停时）。
        fac pump 不带 --step：调度室在跑（~/.config/factory/dispatch/alive 的进程活着、最后一轮在 5 分钟内）就不派活，
        本项目没登记的登记进 dispatch/projects，只等没读的叫醒事件，来了全打出来、记已读、退出；没在跑就老样子自己派，遇到叫醒打印退出。
        --step 的叫醒分两级：单件级（任务书写错、依赖写错、ui 没二选一、闸门拦下、环境失败第 2 次、已双 YES 等合并）挂起那件，
        state.json 记 suspended[活]={原因, 任务书指纹}，任务书内容没变就不再试、改了自动解除，别的活照派；
        项目级（没有工人、工作树建不出、工人起不来、队列派不动）本轮停试，队列/占用账签名变了或 300 秒（FAC_PUMP_STOP_RETRY_S）后再试；
        NO、判不了、第 3 轮不过、该合一批、队列空了只通知。任何一件的错不中止整轮。
        检查这一段全归工厂（用户 2026-12-16）：作者交活，泵自己排审查、验收（改了界面加走查）、CI，任务书由作者任务书的判据、功能地图碰到的行、
        改动文件生成，主控事先写好的优先；各道结果只认 out 目录的 result.json（读法在 forms.py）。偶发的没出结论自动重跑最多 2 次，不叫醒、不算一轮；
        几道都有结果只叫一次（“可以合了”，或“要返工”加一份返工任务书草稿；FAC_AUTO_REWORK 缺省 2 轮护栏自动返工，0/off/false 关闭）；
        一道判了阻断问题，其余没开工的不再开工。“队列空了”并进那一次的末尾，不单独叫。
        叫醒账的判断只有一处：scripts/wakes.py（记下说的是哪件事的哪个状态，读时按现在真实状态判过没过期；
        同一件活只留最新一条，同一句没读只更新次数和最后时间；主控超过 30 分钟没读就只暂存，读了再按当时状态生成）。
"""
import argparse
import fcntl
import glob
import hashlib
import json
import math
import os
import re
import signal
import subprocess
import sys
import time
import traceback

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import forms  # noqa: E402   # scripts/forms.py：结果表的定义、核对和叫醒摘要
import impact  # noqa: E402   # scripts/impact.py：影响面（这一轮最少必测哪些节、能不能只跑增量）、增量漏检的账和熔断
import places  # noqa: E402
import placing  # noqa: E402
import enginefault  # noqa: E402   # scripts/enginefault.py：工人故障分类、全厂冷却和试用
import efficiency  # noqa: E402   # scripts/efficiency.py：交活实改体量记账（E2）
import brief_context  # noqa: E402   # scripts/brief_context.py：界面接入判定与上轮 findings 摘录
import flow  # noqa: E402
import pump_rework  # noqa: E402
import quota  # noqa: E402   # scripts/quota.py：收费、额度、选人（fac next 共用）
import session_reuse  # noqa: E402   # scripts/session_reuse.py：E4/E5 会话复用与三条熔断
import start as startmod  # noqa: E402
import wakes  # noqa: E402   # scripts/wakes.py：叫醒账、过期判断、死登记清理（和 dispatch.py 共用一处）

ROLES = ("作者", "审查", "验收", "设计", "调研")
JUDGE_ROLES = ("审查", "验收")
BETA_HEADER_KEYS = ("角色", "引擎", "类型", "资源", "依赖", "优先", "时限", "最前", "场所", "工作树", "作者工作树", "改动作者", "短验收")
FLOW_HEADER_KEYS = ("地盘", "预估", "风险", "急", "批")   # FAC_FLOW=off 时这五行不认；“类型”两边共用
OLD_HEADER_KEYS = BETA_HEADER_KEYS
HEADER_KEYS = BETA_HEADER_KEYS + FLOW_HEADER_KEYS   # “需要：”不在这里认：几行合并、认不出的提醒，只由 placing.need_lines 一处说了算
HEAD_ONLY_KEYS = ("类型", "时限", "最前", "场所", "工作树", "作者工作树", "改动作者", "短验收") + FLOW_HEADER_KEYS   # 只认头部那几行：老任务书正文里早就有人这么开头写说明，当成头部行会误拦
# 头部各行的写法（写错了照这个说）：fac add 放进队列以前核一遍，泵扫队列时也核（parse_brief 一处认）
YES_NO = ("是", "否")
TICKET_DIR = "internal"   # 内部记号的票放 <本机配置>/internal/<票号>：谁能真把一件活跑起来只认它（scripts/fac 的 internal_ok）
# 队列任务书头部能带理由绕的闸，只有这几道（写法：绕过：<闸名> <理由>，和角色、引擎那几行放在一起）。
#   项目配置：主检出停在别的分支、.factory 和主线对不上时派作者被拦。活由调度室起，主会话没有命令行带 FAC_FACTORY_MISMATCH；写进项目配置不算，
#            写进机器配置会让这台机器上所有项目一起放行。拦的是主检出的状态，不是这件活的内容，主会话比闸清楚，所以只开这一道
# 不开的：验收、审查、合并、发版的闸一律不开（任务书是工人和外部正文都能混进来的数据，替不了回执和放行）；目标、方案、需求、复审、材料
#   也认理由，可它们拦的就是任务书自己的内容和轮数，改任务书就行，没见过队列这条路卡住的，先不开。名单外的写了不放行，当场说（parse_brief）
BYPASS_GATES = {"项目配置": "FAC_FACTORY_MISMATCH", "开工": "FAC_START_REASON", "任务过大": "FAC_SPLIT_OVER"}   # 开工写在任务书里不认：只认用户原话和 FAC_URGENT，见 scripts/start.py 的 gate_job；任务过大在 queue_add 记 bypass.tsv
BYPASS_HEAD_LINES = 12   # “绕过：”只认文件开头这么多行、而且要在空行和标题以前：正文里转述这一行的（外部 issue、工人报告）不算
AUTO_RETRIES = 2   # 偶发的（环境失败、证据没拉回、没写结论、CI 排队被取消）自动重跑这么多次，不叫醒、不算一轮没过
CHECK_STEPS = ("审查", "验收", "走查", "CI")   # 作者交活后排的几道，顺序就是 fac dispatch status 那一行里的顺序
SUFFIX_OF = {"审查": "-审查", "验收": "-验收", "走查": "-走查", "CI": "-ci"}
PRE_WRITTEN = {"审查": "review.md", "验收": "accept.md", "走查": "walk.md"}   # 主控事先放在作者队列目录里的
UI_GATE_EXT_RE = re.compile(r"\.(?:html?|css|scss|less|jsx|tsx|vue|svelte)$", re.I)
UI_GATE_DIR_RE = re.compile(r"(?:^|/)(?:ui|pages|views|components|templates|static|styles|site/js)/", re.I)
UI_GATE_TOOL_RE = re.compile(r"(?:^|/)scripts/ui/[^/]+\.(?:js|mjs|cjs|py)$")   # 量数、截图这些命令行工具脚本：不是页面（同目录的 .css/.html 照旧算界面）
UI_GATE_SKIP_RE = re.compile(r"\.(?:test|spec)\.|\.d\.ts$", re.I)
UI_GATE_SKIP_DIRS = ("/__tests__/", "/tests/", "/test/", "/lib/", "/ipc/", "/bridge/", "/server/",
                     "/backend/", "/api/", "/scripts/", "/types/", "/utils/", "/hooks/", "/store/", "/services/",
                     "/generated/", "/conn/")


def ui_files_changed(files):
    """和 scripts/fac 的 uigate_changed（uigate_changed 函数）同一口径（多了 scripts/ui/ 工具脚本不算这一条，见下）：界面扩展名/board_ui.py 和界面目录
    （ui/pages/views/components/templates/static/styles/site/js，不是任意 site/）算界面改动；
    纯 .ts/.js/.mjs/.cjs 里测试、声明和 lib/ipc/server/generated/conn 等目录不算；
    scripts/ui/ 下的 .js/.mjs/.cjs/.py 是工具脚本，不算界面（#6：纯命令行项目改 scripts/ui/measure.js 不该派走查）。"""
    for f in files or []:
        p = "/" + str(f).replace("\\", "/").lower().lstrip("/")
        if p.endswith("/board_ui.py") or UI_GATE_EXT_RE.search(p) or UI_GATE_DIR_RE.search(p):
            if not UI_GATE_TOOL_RE.search(p):
                return True
        if p.endswith((".ts", ".js", ".mjs", ".cjs")):
            if UI_GATE_SKIP_RE.search(p):
                continue
            if any(seg in p for seg in UI_GATE_SKIP_DIRS):
                continue
            return True
    return False


def real_ui_files_changed(files):
    """改没改真界面文件：界面扩展名（.tsx/.css/.html 这些）、界面目录、board_ui.py。
    不含 ui_files_changed 里“纯 .ts/.js 不在排除目录就先当界面”那条松的：那条说不准的，作者任务书写了 需要：无界面 就照作者说的。
    scripts/ui/ 下的工具脚本（.js/.mjs/.cjs/.py）不算，两个函数同一口径。"""
    for f in files or []:
        p = "/" + str(f).replace("\\", "/").lower().lstrip("/")
        if p.endswith("/board_ui.py") or UI_GATE_EXT_RE.search(p) or UI_GATE_DIR_RE.search(p):
            if not UI_GATE_TOOL_RE.search(p):
                return True
    return False


def brief_need_words(text):
    """从任务书正文里按 placing 的“需要：”行规矩取词（多行合并），和 placing.need_lines 同一认法。"""
    words = []
    for line in (text or "").splitlines():
        m = placing.NEED_RE.match(line)
        if m:
            words += [x for x in re.split(r"[,，、;；\s]+", m.group(1).strip())
                      if x and x not in ("无", "没有", "none")]
    return words


def brief_needs_no_ui(text):
    words = brief_need_words(text)
    return placing.UI_OFF in words and placing.UI_LABEL not in words


UI_OFF_VALUES = ("no", "off", "false", "0")   # FAC_UI 写成这些都说“纯命令行项目”


def ui_off_by_config(root, brief):
    """项目说了是纯命令行的（FAC_UI=no/off/false/0，命令行带来的优先，其次 .factory/config）：不加走查、验收不在网页上点（#6）。
    作者任务书写了 需要：界面验收 的以任务书为准，和 placing.ui_need 同一规矩。"""
    if placing.UI_LABEL in brief_need_words(brief):
        return False
    return proj_config(root, "FAC_UI").strip().lower() in UI_OFF_VALUES
CRITERIA_HEAD_RE = re.compile(r"^(#{1,4})\s*(?:(?:(?:完成[/／]?验收|完成|验收)\s*)?判据|(?:完成|验收|交付)(?:[/／](?:完成|验收|交付))*\s*标准)(?:$|[（(\s：:])")   # 标题可带括号或说明后缀（标准模板：## 判据（逐条编号；验法：...），也认 ## 验收标准/完成标准/交付标准）
CI_POLL_S = 30     # 等 CI 结果多少秒看一次
CI_WAIT_S = 3600   # 最多等多久（60 分钟）：要严格大于 .github/workflows/check.yml 分片的 timeout-minutes×60 再加 10 分钟排队余量——
                   # 以前 2400 只比分片超时多 5 分钟，macOS 排队常超 40 分钟，分片快跑完时到期 ci_cancel 记 ENV 白等重跑（巡园 57）；FAC_CI_WAIT_S 改
CI_CHECK_PREFIX = "fac-check/"   # 临时检查分支的前缀（项目 .factory/config 用 FAC_CI_PREFIX 改）：只给 CI 用，跑完删
CI_TRIGGER_WAIT_S = 180   # 推上去这么久还看不到一趟在跑的，记“CI 没触发”，不再干等
INCR_TIMEOUT_S = 1800   # 单件增量一节最多跑这么久（FAC_INCR_TIMEOUT_S 改）
CI_JOBS_JQ = ('.jobs[] | select(.conclusion!="success" and .conclusion!="skipped") | (([.steps[]? | select(.conclusion=="failure" or .conclusion=="timed_out")] | length) as $bad '
              '| .name+" "+(.conclusion//"")+" "+(if .conclusion=="cancelled" and ($bad == 0) then "notrun" else "ran" end))')   # 取消的作业没有一步 failure/timed_out 就记 notrun（Set up job、checkout 跑过也算）；有失败步，或作业本身 failure/timed_out，照旧 ran。个数要写 == 0：jq 里 0|not 是 false
CI_LOG_LINES = 100   # 失败日志摘录加末尾日志的总行预算（整份日志没超它就整份保留）
CI_TAIL_LINES = 30    # 失败日志末尾固定留的行数，关键失败行摘录用预算里剩下的（见 ci_extract_failure_excerpt）
CI_STUCK_TIMEOUT_S = 5400   # CI 那道起了这么久 out-ci 还没写 rc：当它悬死了，补写 rc 和 ENV 结果收口（巡园 新13：实测挂 3 小时）；FAC_CI_STUCK_TIMEOUT_S 改
CI_PLACEHOLDER = "CI：本轮运行中，结果尚未写出。"   # ci_main 开跑先写进 out-ci/stdout.txt 的占位行；泵收活时它还在、rc 没落盘就是悬住了（ci_stuck_closing）


def read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except UnicodeDecodeError:
        # 任务书写成别的编码不许炸掉整轮：换成替代符读进来，头部认不齐按“任务书写错”挂起那件，别的活照派
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                return f.read()
        except OSError:
            return ""
    except OSError:
        return ""


def queue_dir(root):
    return os.path.join(root, ".factory", "queue")


def pump_dir(root):
    d = os.path.join(root, ".factory", "pump")
    os.makedirs(d, exist_ok=True)
    return d


def _pump_file(root, name):
    """泵目录里的文件路径，只拼路径不建目录（只读查状态时零副作用）。"""
    return os.path.join(root, ".factory", "pump", name)


def state_path(root):
    return os.path.join(pump_dir(root), "state.json")


def load_state(root):
    try:
        with open(state_path(root), encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        st = {}
    for key, default in (("inflight", {}), ("env_retries", {}), ("verdicts", {}), ("rounds", {}), ("author_done", {}), ("judge_cutoff", {}), ("done_briefs", {}),
                         ("suspended", {}), ("ev_dedupe", {}), ("engine_bad", {}), ("engine_faults", {}), ("switch_note", {}), ("flow_reminded", {}), ("batch_remind", {})):
        st.setdefault(key, default)
    return st


def save_state(root, st):
    p = state_path(root)
    tmp = p + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(st, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, p)


def lock_pump(root):
    """一个项目同一时刻只许一个泵。锁随进程退出自动释放。"""
    path = os.path.join(pump_dir(root), "lock")
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None
    return fd


def listener_path(root):
    return _pump_file(root, "listener.json")


def listener_last_path(root):
    """正常退出时留下的轻量退出记录：listener.json 仍照旧删掉，换棒宽限靠这份记录。"""
    return _pump_file(root, "listener.last.json")


def _iso_utc(ts):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts))


def write_listener(root, mode, started_at, deadline):
    """记录活着的监听进程：先写 .tmp.<pid> 再换名。调用方负责 finally 清理。"""
    d = os.path.dirname(listener_path(root))
    os.makedirs(d, exist_ok=True)
    row = {"pid": os.getpid(), "started_at": _iso_utc(started_at),
           "deadline": _iso_utc(deadline) if deadline else None, "mode": mode}
    tmp = os.path.join(d, ".tmp.{}".format(os.getpid()))
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
        os.replace(tmp, listener_path(root))
    finally:
        try:
            if os.path.exists(tmp):
                os.unlink(tmp)
        except OSError:
            pass


def _write_listener_last(root):
    """原子落盘自己这次退出的记录（先写同目录临时文件再换名），给换棒宽限用。"""
    path = listener_last_path(root)
    d = os.path.dirname(path)
    os.makedirs(d, exist_ok=True)
    row = {"exited_at": time.time(), "pid": os.getpid()}
    tmp = os.path.join(d, ".tmp.last.{}".format(os.getpid()))
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
        os.replace(tmp, path)
    finally:
        try:
            if os.path.exists(tmp):
                os.unlink(tmp)
        except OSError:
            pass


def cleanup_listener(root):
    """只删自己写的 listener.json：两个泵短时重叠时不能误删后来者的记录；删前写下自己的退出记录。"""
    path = listener_path(root)
    try:
        with open(path, encoding="utf-8") as f:
            row = json.load(f)
        if isinstance(row, dict) and int(row.get("pid")) == os.getpid():
            try:
                _write_listener_last(root)
            except OSError:
                pass
            os.unlink(path)
    except (OSError, ValueError, TypeError, AttributeError):
        pass


def _sigterm_exit(signum, frame):
    raise SystemExit(128 + signum)


def _arm_sigterm():
    """让 SIGTERM 也走 finally 清理 listener.json；返回旧处理器，装不上返回 None。"""
    try:
        old = signal.getsignal(signal.SIGTERM)
        signal.signal(signal.SIGTERM, _sigterm_exit)
        return old
    except (ValueError, OSError):
        return None


def _disarm_sigterm(old):
    if old is None:
        return
    try:
        signal.signal(signal.SIGTERM, old)
    except (ValueError, OSError):
        pass


def _listener_pid_alive(pid):
    """pid 真活着、不是僵尸、命令行里带着 pump.py（Linux /proc，macOS ps）。"""
    try:
        pid = int(pid)
    except (TypeError, ValueError):
        return False
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except PermissionError:
        pass
    except OSError:
        return False
    if os.path.isdir("/proc"):
        try:
            with open("/proc/{}/stat".format(pid), encoding="utf-8", errors="replace") as f:
                stat = f.read()
            rest = stat[stat.rfind(")") + 2:].split()
            if not rest or rest[0] in ("Z", "X", "x"):
                return False
            with open("/proc/{}/cmdline".format(pid), "rb") as f:
                cmd = f.read().replace(b"\0", b" ").decode("utf-8", "replace")
            return "pump.py" in cmd
        except OSError:
            return False
    try:
        out = subprocess.run(["ps", "-p", str(pid), "-o", "stat=,command="], capture_output=True, text=True, timeout=2)
    except (OSError, subprocess.SubprocessError):
        return False
    if out.returncode != 0:
        return False
    line = (out.stdout or "").strip().splitlines()
    if not line:
        return False
    parts = line[0].strip().split(None, 1)
    if not parts or parts[0].startswith("Z") or len(parts) < 2:
        return False
    return "pump.py" in parts[1]


def listener_info(root):
    """读 listener.json：文件在、pid 活着且是真 pump.py 进程才返回记录，否则返回 None。纯只读、不写盘。"""
    try:
        with open(listener_path(root), encoding="utf-8") as f:
            row = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(row, dict):
        return None
    if not _listener_pid_alive(row.get("pid")):
        return None
    return row


def listener_alive(root):
    return listener_info(root) is not None


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def cooling_file(name):
    """cooldown/<名字> 里还在将来的 (时刻, 原因)。工人故障和额度共用这一套文件。"""
    path = os.path.join(fac_home(), "cooldown", name)
    text = read_text(path)
    t = placing.read_uint_text(text, 1, None)
    if t is None:
        return None
    row = text.split(None, 1)
    if time.time() < t < time.time() + 691200:   # 超过 8 天的是写坏了，不算
        return t, (row[1].strip() if len(row) > 1 else "")
    return None


def cooling(name):
    """这家额度还没恢复；同一家别档只被“工人故障”的侧账拦住，不被某一家自己的额度冷却连坐。"""
    if cooling_file(name):
        return True
    fam = places.family(name)
    return bool(fam and fam != name and enginefault.active_fault_cooling(fam))


def near_limit(root, name):
    """这家额度快用完：有最近的限流记录（fac run 写在 near-limit/<工人>）。"""
    now = time.time()
    try:
        win = float(os.environ.get("FAC_NEAR_LIMIT_S", 1800))
    except ValueError:
        win = 1800.0
    t = placing.read_uint(os.path.join(fac_home(), "near-limit", name), 1, None)
    if t is not None and now - win < t <= now + 300:
        return "最近一次限流，额度快用完，先让别家"
    return ""


QUOTA_TIMES = 4       # 同一件连着这么多次因为额度没跑完，就停下来叫人
QUOTA_RETRY_S = 900   # 额度用完、又没写恢复时刻的，隔这么久再试一次


def quota_until(name):
    """这家到几点再试：有恢复时刻用它，没有就隔 QUOTA_RETRY_S。"""
    if name and cooling(name):
        t = placing.read_uint(os.path.join(fac_home(), "cooldown", name), 1, None)
        if t is not None:
            return t
    return int(time.time() + float(os.environ.get("FAC_PUMP_QUOTA_RETRY_S", QUOTA_RETRY_S)))


def quota_held(st, job, eng, brief_text):
    """这件刚因为额度退回来、还没到点、又没别家能接：返回再试的时刻，先不派。任务书改了、换到别家了就照派。"""
    h = (st.get("quota_hold") or {}).get(job)
    if not isinstance(h, dict):
        return 0
    if h.get("engine") == eng and h.get("hash") == brief_hash(brief_text) and time.time() < float(h.get("until", 0) or 0):
        return float(h["until"])
    st["quota_hold"].pop(job, None)
    return 0


def engine_known(name):
    if not name or not re.match(r"^[A-Za-z0-9_-]+$", name):
        return False
    here = os.path.dirname(os.path.abspath(__file__))
    for d in (os.path.join(fac_home(), "engines"), os.path.join(here, "engines")):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return True
    return False


def is_utf8(path):
    try:
        with open(path, "rb") as f:
            f.read().decode("utf-8")
    except UnicodeDecodeError:
        return False
    except OSError:
        pass
    return True


def _brief_repo(path):
    """任务书所在仓库根：从任务书往上找 .git；找不到再用当前目录（临时目录里直接调 parse_brief 的没有就不认分支）。"""
    d = os.path.dirname(os.path.abspath(path))
    while True:
        if os.path.exists(os.path.join(d, ".git")):
            return d
        p = os.path.dirname(d)
        if p == d:
            break
        d = p
    c = os.getcwd()
    while True:
        if os.path.exists(os.path.join(c, ".git")):
            return c
        p = os.path.dirname(c)
        if p == c:
            break
        c = p
    return ""


def _brief_material_text(text):
    """任务书里写明的“材料：”一段（和 placing.mat_split 同一种边界，只取原字）。"""
    out, on = [], False
    for line in text.splitlines():
        if re.match(r"^[ \t]*([-*][ \t]+)?(?:\*\*)?材料(?:\*\*)?[：:]", line):
            on = True; out.append(line); continue
        if on and (re.match(r"^(?:[ \t]*$|[ \t]*#|[ \t]*```|[ \t]*(?:\*\*)?[\u4e00-\u9fff]{1,8}(?:\*\*)?[：:])", line)):
            on = False
        if on:
            out.append(line)
    return "\n".join(out)


def _brief_git_mentions(line):
    """一行里 git archive <分支> 和 git show <分支>: 写的分支/引用（本地认不认得由调用方查）。"""
    hits = []
    for m in re.finditer(r"\bgit\b", line):
        toks = []
        for t in re.findall(r"[^\s`'\"<>|;()，,。]+", line[m.end():]):
            if t in ("&&", "||"):
                break
            toks.append(t.rstrip(".,;:!?'\"`）)]}"))
        i = 0
        while i < len(toks) and toks[i].startswith("-"):
            if toks[i] in ("-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"):
                i += 2
            else:
                i += 1
        if i >= len(toks):
            continue
        sub = toks[i]; i += 1
        if sub == "archive":
            while i < len(toks) and toks[i].startswith("-"):
                if toks[i] in ("-o", "--output", "--format", "--prefix", "--add-file", "--add-virtual-file", "--mtime", "--remote", "--exec"):
                    i += 2   # 这些选项后面跟一个参数（如 -o out.tar），别把参数当成分支名
                else:
                    i += 1
            if i < len(toks):
                hits.append(("git archive", toks[i]))
        elif sub == "show":
            while i < len(toks):
                t = toks[i]; i += 1
                if t.startswith("-"):
                    continue
                if ":" in t:
                    hits.append(("git show", t.split(":", 1)[0]))
                break
    return hits


def _brief_ref_known(root, ref):
    if not root or not ref or "$" in ref or "<" in ref:
        return False
    try:
        p = subprocess.run(["git", "-C", root, "rev-parse", "--verify", "-q", ref + "^{commit}"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5, stdin=subprocess.DEVNULL)
        return p.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def _brief_body_for_material(text):
    """去掉“材料：”整段后的正文（行号保持：材料段的行换成空行）。"""
    out, on = [], False
    for line in text.splitlines():
        if re.match(r"^[ \t]*([-*][ \t]+)?(?:\*\*)?材料(?:\*\*)?[：:]", line):
            on = True; out.append(""); continue
        if on and (re.match(r"^(?:[ \t]*$|[ \t]*#|[ \t]*```|[ \t]*(?:\*\*)?[\u4e00-\u9fff]{1,8}(?:\*\*)?[：:])", line)):
            on = False
        out.append("" if on else line)
    return out


_REF_PATH_RE = re.compile(r"(?<![A-Za-z0-9_.-])(_ref/[^\s`'\"<>|;()，,。、；（）]*)")


def _brief_ref_paths(lines):
    """逐行找 _ref/ 路径（去掉尾部标点）；lines 一行一个字符串，返回 [(行号, 路径)]。"""
    out = []
    for no, line in enumerate(lines, 1):
        for m in _REF_PATH_RE.finditer(line):
            tok = m.group(1).rstrip(".,;:!?'\"`）)]}")
            out.append((no, tok))
    return out


def _brief_ref_covered(tok, mat_toks):
    """材料里写了同一个 _ref/ 路径或它所在目录（如 _ref/、_ref/sub/）才算覆盖；写了别的文件不算。"""
    for m in mat_toks:
        if tok == m:
            return True
        base = m.rstrip("/")
        if base and tok.startswith(base + "/"):
            return True
    return False


def _brief_place_local(place):
    """任务书写的场所是不是只在本机派：本机、local、登记成 local 类型的场所名，或 FAC_LOCAL_RUN=on。"""
    p = (place or "").strip()
    if os.environ.get("FAC_LOCAL_RUN") == "on":
        return True
    if not p:
        return False
    if p in ("本机", "local"):
        return True
    try:
        return any(x.get("name") == p and x.get("type") == "local" for x in places.read_places())
    except Exception:
        return False   # 登记读不出时不放行：按远程算，让作者补提交或明确写本机/local


def _brief_tree_root(root, named):
    """任务书头部点名的工作树根（相对项目根或绝对路径，要有 .git）；没点名、树不在返回空串。"""
    if not root or not named:
        return ""
    p = named if os.path.isabs(named) else os.path.join(root, named)
    if os.path.exists(os.path.join(p, ".git")):
        return os.path.realpath(p)
    return ""


def _check_brief_materials(text, role, path, out):
    """作者任务书正文引用了本地分支或 _ref/，缺对应“材料：”就拦，点名缺哪条。只对作者查（验收、审查任务书引上轮材料不算要带材料）。"""
    if role != "作者":
        return
    body = _brief_body_for_material(text)
    mat = _brief_material_text(text)
    root = _brief_repo(path)
    tree = _brief_tree_root(root, out.get("worktree")) or root   # _ref/ 提交检查看任务书点名的工作树（没点名才看任务书所在仓库）
    missing = []
    for no, line in enumerate(body, 1):
        for how, ref in _brief_git_mentions(line):
            if not _brief_ref_known(tree, ref):
                continue
            if not re.search(r"(?<![A-Za-z0-9._/-])" + re.escape(ref) + r"(?![A-Za-z0-9._/-])", mat):
                missing.append((no, how, ref))
    reftoks, seen_toks = [], set()
    for no, tok in _brief_ref_paths(body):
        if tok not in seen_toks:
            seen_toks.add(tok); reftoks.append((no, "_ref/", tok))
    mat_toks = {tok for _, tok in _brief_ref_paths(mat.splitlines())}
    for no, how, tok in reftoks:
        if not _brief_ref_covered(tok, mat_toks):
            missing.append((no, how, tok))
    seen = set()
    for no, how, ref in missing:
        if ref in seen:
            continue
        seen.add(ref)
        what = ref if ref.startswith("_ref/") else (how + " " + ref)
        hint = "；没提交进工作树的 _ref/ 远程带不过去，先提交或改本机派" if how == "_ref/" else ""
        out["errors"].append("第 {} 行正文提到 {}，缺对应 材料：{} 行（写 材料：{}{}）".format(no, what, ref, ref, hint))
    # _ref/ 写进了 材料：但那份文件还没进 HEAD：远程克隆里没有，派远程会缺；点名要提交。写了 场所：本机/local 只在本机派，放行
    if tree and reftoks and mat and not _brief_place_local(out.get("place")):
        for no, how, tok in reftoks:
            if not _brief_ref_covered(tok, mat_toks):
                continue
            try:
                r = subprocess.run(["git", "-C", tree, "ls-tree", "-r", "--name-only", "HEAD", "--", tok],
                                   stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5, stdin=subprocess.DEVNULL)
                committed = r.returncode == 0 and bool(r.stdout.strip())
            except (OSError, subprocess.TimeoutExpired):
                committed = False   # 查不出、读不到：按没提交拦下，不当成放行
            if not committed:
                out["errors"].append("第 {} 行用到的 {} 还没提交进工作树：远程派工带不过去，先提交 _ref/ 或改成只在本机派（写 场所：本机 或 场所：local）".format(no, tok))


def _check_brief_criteria(text, role, out):
    """任务书判据节（## 判据 / ## 完成判据 / ## 验收判据）里的非法判据行一律拦下；作者任务书只有空话、没有具体命令/期望时也拦下；没写判据节的旧简短任务书不动。"""
    out["errors"].extend(forms.criteria_parse_errors(text, allow_legacy_criteria=True))
    if role != "作者":
        return
    lines = text.splitlines()
    start, level = -1, 0
    for i, line in enumerate(lines):
        m = CRITERIA_HEAD_RE.match(line.strip())
        if m:
            start, level = i, len(m.group(1)); break
    if start < 0:
        return
    sec = []
    for line in lines[start + 1:]:
        s = line.strip()
        hm = re.match(r"^(#{1,6})\s+\S", s)
        if hm:
            if len(hm.group(1)) <= level:
                break
            continue   # 判据节里的低一级小标题（如 ### A 组）跳过，不提前截断
        if s:
            sec.append(s)
    if not sec:
        out["errors"].append("第 {} 行 判据节是空的：写清每条“跑什么命令 → 看到什么结果”".format(start + 1))
        return
    def empty_phrase(s):
        s = re.sub(r"^\s*(?:[-*+]|\d+[.、)])\s*", "", s)
        s = re.sub(r"^[A-Za-z]?\d+\s*(?:\[[^\]]*\])?\s*", "", s)
        s = re.sub(r"^\[[^\]]*\]\s*", "", s)
        # 正向具体信号（去掉裸斜杠，避免“通过/正常”被误判具体）：箭头、反引号、常见命令、数字、引号期望、ASCII 路径
        if re.search(r"→|->|=>|`|\d|「[^」]+」|“[^”]+”|\"[^\"]+\"|'[^']+'|[A-Za-z0-9._-]+/[A-Za-z0-9._/-]+|\b(?:pytest|python3?|bash|sh|npm|node|make|curl|go|cargo|git|rg|grep|sed|awk|fac)\b", s):
            return False
        t = re.sub(r"[\s，,。.;；、:：!！?？/]+", "", s)
        if not t:
            return True
        if re.fullmatch(r"(?:验证|测试|运行|功能|一切|全部|程序|代码|都|均|应该|应|能|会|可以|是|的|和|与|及|并且|且|没问题|没有问题|无问题|无报错|没报错|没有报错|不报错|无异常|没异常|没有异常|正常|通过|全过|都过|跑过|成功|好|好的|可用|跑通|跑通了|完成|没毛病|了)+", t):
            return True
        return bool(re.search(r"无报错|没报错|没有报错|不报错|无问题|没问题|没有问题|无异常|没异常|没有异常|正常|通过|全过|都过|跑过|跑通|没毛病|^(?:验证|测试|成功|可用|完成|ok|pass|passed)$|\b(?:ok|pass|passed)\b", t, re.I))
    if all(empty_phrase(x) for x in sec):
        out["errors"].append("第 {} 行 ## 判据 只有空话（验证通过/功能正常/无报错），没有具体命令和期望：每条写清“跑什么命令 → 看到什么结果”".format(start + 1))


def parse_brief(path):
    """读队列任务书头部。头部行写错要指到行，不让它静默排队或掉进环境失败。"""
    text = read_text(path)
    out = {"role": "", "engine": "", "engine_named": "", "engine_reason": "", "type": "主活", "type_raw": "", "type_written": False,
           "deps": [], "prio": 5, "brief": path, "errors": [], "text": text,
           "bypass": {}, "bypass_outside": [], "front": False, "priority_marked": False, "place": "", "worktree": "", "author_wt": "", "author": "", "short": False,
           "territory": [], "territory_raw": "", "territory_written": False,
           "estimate_minutes": None, "estimate_lines": None, "risk": "未写", "urgent": False, "urgent_reason": "", "batch": "",
           "resource_written": False}
    if not is_utf8(path):
        out["errors"].append("任务书不是 UTF-8 编码，另存成 UTF-8")   # 头部认得出、正文坏了也算：后面读它的每一步都按 UTF-8 读
    seen = {}
    malformed = {}
    key_re = "|".join((HEADER_KEYS if flow.enabled() else OLD_HEADER_KEYS) + ("绕过",))   # FAC_FLOW=off 时六个新头完全不认，连校验也回到旧做法；“绕过”照 beta 只认开头几行
    head = True   # 还在头部：空行、标题以前，而且没超过 BYPASS_HEAD_LINES 行
    for no, line in enumerate(text.splitlines(), 1):
        if no > 80:
            break
        if head and (no > BYPASS_HEAD_LINES or not line.strip() or line.lstrip().startswith("#")):
            head = False
        m = re.match(r"^({})：\s*(\S.*)?$".format(key_re), line)
        if not head and re.match(r"^(?:{})\s*[:：]".format("|".join(HEAD_ONLY_KEYS)), line):
            continue   # 正文里说事用的（“工作树：…”“时限：30 分钟。到七成时间就收尾…”，后一句是 fac run 自己补进任务书的），不是头部行。时限写在正文里照样算数，见 brief_seconds
        if m and m.group(1) == "绕过" and not head:
            out["bypass_outside"].append(no)   # 正文里的不算也不拦：这道闸真拦下时，叫醒里说它为什么不算（gate_words）
            continue
        if m:
            key, val = m.group(1), (m.group(2) or "").strip()
            if key in seen:
                malformed[no] = "重复的{}行".format(key)
            elif not val and key != "依赖":
                malformed[no] = "{}行没写值".format(key)
            else:
                seen[key] = (no, val)
            continue
        if re.match(r"^(?:{})\s*[:：]".format(key_re), line):
            malformed[no] = "头部行要写全角冒号、冒号前不留空"
    for no, why in malformed.items():
        line = text.splitlines()[no - 1].strip()
        out["errors"].append("第 {} 行头部写错（{}）：{}".format(no, line[:80], why))
    if "角色" in seen:
        no, val = seen["角色"]
        out["role"] = val.split()[0] if val.split() else ""
        if out["role"] not in ROLES:
            out["errors"].append("第 {} 行角色写错：{}（只有 {}）".format(no, val, "、".join(ROLES)))
    else:
        out["errors"].append("缺 角色：行")
    if "引擎" in seen:
        no, val = seen["引擎"]
        ep = val.split()
        out["engine"] = ep[0] if ep else ""
        if not engine_known(out["engine"]):
            out["errors"].append("第 {} 行引擎写错：{}（没有这个工人的启动脚本）".format(no, val))
        elif len(ep) < 2:
            out["engine_named"] = out["engine"]   # 只写名字没写理由：不算数，当没写，由调度室按规矩挑
            out["engine"] = ""
        else:
            out["engine_reason"] = " ".join(ep[1:])
    if "依赖" in seen:
        out["deps"] = [x for x in re.split(r"[,\s]+", seen["依赖"][1]) if x]
    if "优先" in seen:
        no, val = seen["优先"]
        out["priority_marked"] = True
        if re.match(r"^\d$", val):
            out["prio"] = int(val)
        else:
            out["errors"].append("第 {} 行优先写错：{}（要 0-9 一位数）".format(no, val))
    if "绕过" in seen:
        no, val = seen["绕过"]
        parts = val.split(None, 1)
        gate = parts[0] if parts else ""
        if gate not in BYPASS_GATES:
            out["errors"].append("第 {} 行绕过写错：{} 不在能绕的名单里（任务书头部只能写 绕过：{} <理由>），这道闸照拦".format(
                no, gate or "没写闸名", "、".join(BYPASS_GATES)))
        elif len(parts) < 2 or not parts[1].strip():
            out["errors"].append("第 {} 行绕过没写理由（绕过：{} <理由>），不收".format(no, gate))
        else:
            out["bypass"][gate] = " ".join(parts[1].split())
    if "资源" in seen:
        no, val = seen["资源"]
        out["resource_written"] = bool(val)
        rval = val.split("。", 1)[0]
        if not (re.search(r"(?:^|\s)cpu=\d+(?:\.\d+)?(?:\s|$)", rval) and re.search(r"(?:^|\s)mem=\d+(?:\.\d+)?(?:\s|$)", rval)):
            out["errors"].append("第 {} 行资源写错：{}（要有 cpu=<核> mem=<GB>）".format(no, val))
    if "类型" in seen:
        no, val = seen["类型"]
        t = re.split(r"[\s。，,；;（(]", val)[0] if val else ""   # 头一个词；括号、逗号后的说明不管（返工件写“返工（第 N 轮）”，括号里是轮次）
        out["type_raw"] = t
        if t in flow.TYPE_TABLE:
            out["type"] = t
            out["type_written"] = True
        elif t:
            out["type"] = "主活"   # 不是表里的词（小改、代码、审查…）当主活算，不报写错；原词留给 fac next 按 FAC_PREFER 挑人
            out["type_written"] = True
    if "地盘" in seen:
        no, val = seen["地盘"]
        out["territory_raw"] = val
        out["territory"] = flow.split_territory(val)
        out["territory_written"] = bool(val)
        if val and not out["territory"]:
            out["errors"].append("第 {} 行地盘写错：{}（写目录或通配，空白分开，如：app/perms/** tests/test_perms*）".format(no, val))
    if "预估" in seen:
        no, val = seen["预估"]
        minutes, lines, why = flow.parse_estimate(val)
        if why and val:
            out["errors"].append("第 {} 行预估写错：{}（{}）".format(no, val, why))
        else:
            out["estimate_minutes"], out["estimate_lines"] = minutes, lines
    if "风险" in seen:
        no, val = seen["风险"]
        risk = val.split()[0] if val.split() else ""
        if risk in flow.RISKS:
            out["risk"] = risk
        elif val:
            out["errors"].append("第 {} 行风险写错：{}（只有 {}）".format(no, val, "、".join(flow.RISKS)))
    if "急" in seen:
        no, val = seen["急"]
        if val == "否":
            pass
        elif val.startswith("是") and val[1:].strip(" ，,：:"):
            out["urgent"] = True
            out["urgent_reason"] = val[1:].strip(" ，,：:")
        elif val:
            out["errors"].append("第 {} 行急写错：{}（写 否，或 是 <原因>）".format(no, val))
    if "批" in seen:
        no, val = seen["批"]
        batch = val.split()[0] if val.split() else ""
        if batch in flow.BATCHES:
            out["batch"] = batch
        elif val:
            out["errors"].append("第 {} 行批写错：{}（只有 {}）".format(no, val, "、".join(flow.BATCHES)))
    for key, field in (("最前", "front"), ("短验收", "short")):
        if key not in seen:
            continue
        no, val = seen[key]
        if val not in YES_NO:
            out["errors"].append("第 {} 行{}写错：{}（只写 是 或 否，如“{}：是”）".format(no, key, val, key))
        else:
            out[field] = val == "是"
    if out["short"] and out["role"] and out["role"] != "验收":
        out["errors"].append("第 {} 行短验收写错：只有验收活能写“短验收：是”，{} 的任务书删掉这一行".format(seen["短验收"][0], out["role"]))
    if "时限" in seen:
        no, val = seen["时限"]
        m = re.match(r"^(\d+)\s*分钟", val)   # 后面跟一句说明的照认（“90 分钟。单个测试别超 10 分钟”）；超过 3 小时的照 brief_seconds 按 3 小时算
        if not m or int(m.group(1)) < 1:
            out["errors"].append("第 {} 行时限写错：{}（要写“时限：90 分钟”，后面可以再跟说明）".format(no, val))
    if "场所" in seen:
        no, val = seen["场所"]
        if len(val.split()) != 1:
            out["errors"].append("第 {} 行场所写错：{}（写一个登记过的场所名，只写一个词；要泵自己选就删掉这行）".format(no, val))
        else:
            out["place"] = val
    judge = out["role"] in JUDGE_ROLES
    # 工作树：这件活在哪棵树里干（验收在作者那棵树之外另建工作树，不写；审查在作者那棵树上）；作者工作树：验收、审查验的是哪棵树上的改动
    for key, field, yes, nope in (("工作树", "worktree", "作者、审查、设计、调研", "验收"), ("作者工作树", "author_wt", "验收、审查", "别的角色"), ("改动作者", "author", "验收、审查", "别的角色")):   # 改动作者：派工账里查不到谁写的（主控自己改的写“主会话”），不写就派不了验收
        if key not in seen:
            continue
        no, val = seen[key]
        wrong = (out["role"] == "验收") if key == "工作树" else not judge
        if wrong:
            out["errors"].append("第 {} 行{}写错：{}（{}：只有{}的任务书能写，{}的任务书删掉这一行）".format(no, key, val, key, yes, nope))
        else:
            out[field] = val
    _check_brief_materials(text, out["role"], path, out)
    _check_brief_criteria(text, out["role"], out)
    return out


def split_head(text):
    """任务书开头的头部行（第一条空行、标题以前，至多 BYPASS_HEAD_LINES 行）和正文分开：(头部各行的键, 正文)。正文里再写的头部行不算头部。"""
    lines = text.splitlines()
    keys, i = [], 0
    while i < len(lines) and i < BYPASS_HEAD_LINES and lines[i].strip() and not lines[i].lstrip().startswith("#"):
        m = re.match(r"^({}|绕过)：".format("|".join(HEADER_KEYS)), lines[i])
        keys.append(m.group(1) if m else "")
        i += 1
    return keys, lines[i:]


def internal_ticket(job):
    """发一张内部票（票号给 FAC_INTERNAL 带给 fac run / fac accept）：里面写着给哪件活，fac 用一次就撕掉。
    顺手清掉十分钟前的旧票：发了没起成进程的那种，没人来撕。"""
    import secrets
    d = os.path.join(fac_home(), TICKET_DIR)
    os.makedirs(d, exist_ok=True)
    now = time.time()
    for name in os.listdir(d):
        p = os.path.join(d, name)
        try:
            if os.path.isfile(p) and now - os.path.getmtime(p) > 600 and not read_text(p).startswith("自检"):
                os.unlink(p)
        except OSError:
            pass
    tid = "t-" + secrets.token_hex(8)
    with open(os.path.join(d, tid), "w", encoding="utf-8") as f:
        f.write(job + "\n")
    return tid


def project_brief_check(root, job, src, role):
    """项目自定的入队硬检查：<项目根>/.factory/brief-check.sh。存在且可执行就在入队前跑；非 0 或超时拒收，透出脚本自己的输出。"""
    root = os.path.abspath(root)
    hook = os.path.join(root, ".factory", "brief-check.sh")
    if not os.path.exists(hook):
        return 0
    if not os.access(hook, os.X_OK):
        print("提醒：.factory/brief-check.sh 存在但没有执行权限，本次未启用项目任务书检查；要启用跑 chmod +x .factory/brief-check.sh")
        return 0
    try:
        tmo = float(os.environ.get("FAC_BRIEF_CHECK_TMO", "15"))
        if not math.isfinite(tmo) or tmo <= 0:
            tmo = 15.0
    except ValueError:
        tmo = 15.0
    env = os.environ.copy()
    env.update({"FAC_PROJECT_ROOT": root, "FAC_JOB": job, "FAC_ROLE": role or ""})
    try:
        r = subprocess.run([hook, os.path.abspath(src), job, role or ""], cwd=root, env=env,
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=tmo)
        out, err, rc = r.stdout, r.stderr, r.returncode
    except KeyboardInterrupt:
        print("项目任务书检查已中断，没放进队列")
        return 130
    except subprocess.TimeoutExpired as e:
        out, err, rc = e.output or b"", e.stderr or b"", "超时"
    except OSError as e:
        print("项目任务书检查没跑起来：{}（请检查 .factory/brief-check.sh 首行 #! 解释器与可执行格式）".format(e))
        out, err, rc = b"", b"", "没跑起来"
    if isinstance(out, str):
        out = out.encode("utf-8", "replace")
    if isinstance(err, str):
        err = err.encode("utf-8", "replace")
    sys.stdout.flush(); sys.stderr.flush()
    if out:
        sys.stdout.buffer.write(out); sys.stdout.buffer.flush()
    if err:
        sys.stderr.buffer.write(err); sys.stderr.buffer.flush()
    if rc != 0:
        if rc == "超时":
            print("项目任务书检查超时（{} 秒，可用 FAC_BRIEF_CHECK_TMO 改），没放进队列".format(tmo))
        print("被项目自定任务书检查拦下（.factory/brief-check.sh），按上面提示改好再 fac add")
        return 2
    return 0


def queue_add(root, job, src, sets=()):
    """fac add：把 _tmp/factory/<活名>/brief.md 放进 .factory/queue/<活名>/。sets 是命令行带来的 KEY=VALUE（旧写法 fac run / fac accept 转过来用），
    盖过任务书里写的同一行。先核头部，写错的一行行说清怎么写、队列不动；项目没登记调度室的顺手登记。退出 0 放进去了，2 没放。"""
    text = read_text(src)
    if not text.strip():
        print("任务书不存在或为空：{}。照 scripts/pump.py 文件头的格式写好再来".format(src))
        return 2
    okg, gmsg, gwarn = startmod.gate_job(root, job, text, source="add")
    if not okg:
        print(gmsg, file=sys.stderr)
        return startmod.GATE_EXIT
    if gwarn:
        print("提示：" + gwarn)
    over = {}
    for s in sets:
        k, sep, v = s.partition("=")
        if sep and k and v.strip():
            over[k] = v.strip()
    keys, body = split_head(text)
    head = [line for line, k in zip(text.splitlines(), keys) if k not in over]
    order = [k for k in HEADER_KEYS if k in over] + (["绕过"] if "绕过" in over else [])
    new = ["{}：{}".format(k, over[k]) for k in order] + head + body
    dst = os.path.join(queue_dir(root), job, "brief.md")
    tmp = os.path.join(pump_dir(root), "add-" + job + ".new")   # 先在泵的目录里核，过了才进队列：没过的队列里不留空目录
    with open(tmp, "w", encoding="utf-8") as f:
        f.write("\n".join(new).rstrip("\n") + "\n")
    spec = parse_brief(tmp)
    ne = placing.need_errors(tmp, root)
    if spec["errors"] or ne:
        os.unlink(tmp)
        print("{} 没放进队列，任务书写错：".format(job))
        for e in spec["errors"] + ne:
            print("  " + e)
        print("  改 {} 再 fac add {}".format(src, job))
        return 2
    split = flow.split_gate_result(root, job, spec, sets)
    if split["errors"]:
        os.unlink(tmp)
        print("{} 没放进队列，任务书没过拆活硬闸：".format(job))
        for e in split["errors"]:
            print("  " + e)
        print("  改 {} 再 fac add {}".format(src, job))
        return 2
    for w in split.get("warnings") or []:
        print(w)
    bc = project_brief_check(root, job, src, spec.get("role"))
    if bc != 0:
        os.unlink(tmp)
        return bc
    conflicts = flow.conflict_warnings(root, job, spec)
    for c in conflicts:
        paths = []
        for x, y in c["pairs"]:
            paths.append(x if x == y else "{} ↔ {}".format(x, y))
        print("【并行冲突预警】{} 与 {} 地盘重叠：{}".format(job, c["job"], "；".join(dict.fromkeys(paths))))
        print("  假冲突请抽末端薄接线或拆文件解耦，真依赖请补 依赖：{} 并用 fac split --graph 校验".format(c["job"]))
    # W2-D：符号耦合提醒（纯提醒，不改返回码）
    try:
        _cg_off = str(os.environ.get("FAC_CODEGRAPH", "") or "").strip().lower()
        if _cg_off not in ("off", "0", "false", "no") and callable(getattr(flow, "symbol_coupling_warnings", None)):
            specs = {job: dict(spec)}
            try:
                for _nm, other in flow.active_author_jobs(root, job):
                    if isinstance(other, dict) and _nm and _nm != job:
                        specs[_nm] = dict(other)
            except Exception:
                pass
            try:
                _res = flow.symbol_coupling_warnings(root, specs, env=os.environ)
            except TypeError:
                _res = flow.symbol_coupling_warnings(root, specs)
            for _w in (_res or []):
                if not isinstance(_w, dict):
                    continue
                _a, _b = _w.get("a"), _w.get("b")
                if str(_a) == str(job):
                    _peer = _b
                elif str(_b) == str(job):
                    _peer = _a
                else:
                    continue
                print("【符号耦合提醒】{} 与 {} 存在跨地盘调用：{} -> {}（{}）；如存在真依赖请补 依赖：{} 并跑 fac split --graph".format(
                    job, _peer, _w.get("from_file", ""), _w.get("to_file", ""), _w.get("symbol", ""), _peer))
    except Exception:
        pass
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    os.replace(tmp, dst)
    try:
        _clear_requeued_drop(root, job)
    except Exception as e:
        print("提示：{} 入队后清旧 --drop 标记失败（{}），泵下一轮再试".format(job, type(e).__name__))
    if split.get("bypass"):
        startmod.append_bypass(root, "任务过大", job, split["bypass"])
        print("已记账绕闸：任务过大（{}），记入 _tmp/factory/bypass.tsv".format(split["bypass"]))
    if startmod.can_auto_register(root):
        ensure_registered(root)
    names = [x["name"] for x in sorted(scan_queue(root).values(), key=queue_order)]
    ahead = names[:names.index(job)] if job in names else []
    print("已放进队列：{}（{}，{}）。前面还有 {} 件{}。等结果用 fac pump".format(
        job, spec["role"], spec["engine"] or "泵自己选", len(ahead), "：" + "、".join(ahead) if ahead else ""))
    if spec.get("engine_named") and not spec.get("engine"):
        print("【警告】任务书写了 {} 没写理由，点名未生效，工厂将自动选人；要指定它请补上理由，改成“引擎：{} <理由>”".format(spec["engine_named"], spec["engine_named"]))
    if not dispatch_alive():
        print("调度室没在跑：fac pump 自己会从队列派；要常驻按份额派，fac dispatch on 拉起来")
    return 0


def queue_order(x):
    """队列里的先后：最前的最先，其次优先级高的，再次先来后到。"""
    return (not x.get("front"), -x["prio"], x["mtime"], x["name"])


def named_tree(spec):
    """头部点名的是哪棵树：验收看“作者工作树：”；审查看“工作树：”，没写用“作者工作树：”；别的角色看“工作树：”。没点名是空。"""
    if spec.get("role") == "验收":
        return spec.get("author_wt") or ""
    return spec.get("worktree") or (spec.get("author_wt") if spec.get("role") == "审查" else "") or ""


def _invalid_queue_row(b, error, mtime=0):
    return {"role": "", "engine": "", "deps": [], "prio": 5, "brief": b, "text": "",
            "type": "主活", "type_written": False, "territory": [], "territory_raw": "", "territory_written": False,
            "estimate_minutes": None, "estimate_lines": None, "risk": "未写", "urgent": False, "urgent_reason": "", "batch": "",
            "resource_written": False, "errors": [error], "mtime": mtime}


EMPTY_QUEUE_GRACE_S = 5   # .factory/queue/<活>/ 刚建出来还是空目录时的安全宽限（秒）：给 queue_add 的 makedirs → os.replace、proto_store 写 meta.json 的建目录 → 落盘留窗口


def _clean_empty_queue_dir(root, name):
    """只清 .factory/queue/<名>/ 本身真是空目录的残留：os.rmdir 不递归、不跟软链接、不碰里面的文件。"""
    if not name or os.path.basename(name) != name:
        return False
    qd = queue_dir(root)
    d = os.path.join(qd, name)
    if os.path.islink(qd) or os.path.islink(d) or not os.path.isdir(d) or os.path.isfile(os.path.join(d, "brief.md")):
        return False
    try:
        os.rmdir(d)
        return True
    except OSError:
        return False


def _empty_queue_past_grace(d):
    """空队列目录过没过安全宽限（FAC_EMPTY_QUEUE_GRACE_S，缺省 EMPTY_QUEUE_GRACE_S）。
    宽限写的不是数、mtime 读不到、时钟倒退（mtime 在未来）都当没过：拿不准就不删。"""
    try:
        grace = max(0.0, float(os.environ.get("FAC_EMPTY_QUEUE_GRACE_S", EMPTY_QUEUE_GRACE_S)))
    except (TypeError, ValueError):
        grace = float(EMPTY_QUEUE_GRACE_S)
    try:
        mtime = os.path.getmtime(d)
    except OSError:
        return False
    return 0 <= time.time() - mtime >= grace


def scan_queue(root):
    """队列里所有活：.factory/queue/<活名>/brief.md。没有 brief.md 的目录不算一件活，也不报错：
    真空壳（空目录）过了安全宽限顺手 rmdir，宽限以内的空目录不动（可能正撞上入队写任务书、proto_store 写 meta.json 的那一瞬）；
    里面还有文件的（fac proto 带 externalRef 派过的活出队后剩下的 meta.json、作者出队后留下的 accept.md/review.md/walk.md、
    用户自己的文件）一个不删、静默跳过——报成“缺任务书”会让常驻泵误叫醒退出，不再收作者结果、不排审验。"""
    qd = queue_dir(root)
    out = {}
    try:
        names = sorted(os.listdir(qd))
    except OSError:
        return out
    for name in names:
        d = os.path.join(qd, name)
        b = os.path.join(d, "brief.md")
        if not os.path.isfile(b):
            if os.path.isdir(d) and not os.path.islink(d):
                try:
                    entries = os.listdir(d)
                except OSError:
                    entries = None   # 读不了里面有什么：当里面可能有文件，不动
                if entries == [] and _empty_queue_past_grace(d):
                    _clean_empty_queue_dir(root, name)
            continue
        try:
            row = parse_brief(b)
            row["mtime"] = os.path.getmtime(b)
            ne = placing.need_errors(b, root)
            if ne:
                row["errors"].extend(ne)   # 直接放进队列的：泵收活时拦下并叫醒主控
            tree = named_tree(row)   # 排着的时候树被清掉了：挂起这一件说清楚，不当成“工作树建不出”拖住整个项目
            if tree and not os.path.exists(os.path.join(root, tree, ".git")):
                row["errors"].append("头部点名的工作树不在（没有 .git）：{}".format(tree))
        except Exception as e:
            # 一件的任务书读不了不许拖垮整步：当“任务书写错”挂起那件，别的活照派
            row = _invalid_queue_row(b, "任务书读不了（{}）".format(type(e).__name__))
        row["name"] = name
        out[name] = row
    return out


def project_name(root):
    return os.path.basename(os.path.abspath(root))


def active_project_leases(root):
    """这个项目在跑的活的占用。标着保留、起它的进程已经没了的不算在跑：活早干完了，只是远程那份没收干净。
    把它算在跑，结果就永远不收、没人知道它干完了（2026-12-15：五件验收因此一两个小时没有通知）。"""
    proj = project_name(root)
    return [x for x in placing.active_leases(placing.read_leases()) if x.get("project") == proj
            and not (x.get("held") and not placing.process_alive(x.get("pid", 0), x.get("proc_start", "")))]


def inflight_reservations(root, st, leases):
    """泵已经起、fac run 还没登记的占用。只给泵自己的试放扣除，不写进占用账。"""
    leased = {x.get("job") for x in leases or []}
    rows = []
    for job, info in (st.get("inflight") or {}).items():
        if job in leased or not info.get("place"):
            continue
        cpu, mem = info.get("cpu"), info.get("mem")
        if cpu is None or mem is None:
            brief = os.path.join(root, "_tmp", "factory", job, "brief.md")
            req = placing.requirements(root, brief, info.get("role") or "作者", "worker")
            cpu, mem = req["cpu"], req["mem"]
        typ = info.get("place_type") or ""
        # 占用种类和 placing.py 登记占用账时写的一样，只有 build、worker 两种；一处几种用法怎么互斥看行的 place_type 和组（场所插件 meta），不按类型名另起种类
        rows.append({"kind": "worker", "cpu": cpu, "mem": mem,
                     "pid": info.get("pid", 0), "proc_start": info.get("proc_start", ""), "ts": info.get("started", time.time()),
                     "remote_pid": "", "job": job, "engine": info.get("engine", ""), "role": info.get("role", ""),
                     "project": project_name(root), "place": info.get("place", ""), "place_type": typ,
                     "conn": info.get("conn", ""), "group": info.get("group", "")})
    return rows


def marker_fresh(path, since):
    try:
        return os.path.getmtime(path) >= since - 1
    except OSError:
        return False


def read_outcome(root, job, since=0, round_id=""):
    """读一件活本轮的结果，泵里只此一个入口。fac run 每派一次发一个轮次令牌（记在 _tmp/factory/<活名>/round 和那一轮 out 目录的 round）：
    给了 round_id 就只看 round 和它一样的 out 目录，别的轮留下的 rc、结论不算这一轮；再只看启动后新写的 rc。
    结论不在这里解析报告，走 fac result（round_result）：报告里写着别的轮的“轮次：”，就是判不了。"""
    base = os.path.join(root, "_tmp", "factory", job)
    outs = []
    try:
        outs = sorted((x for x in os.listdir(base) if x.startswith("out-")), key=lambda x: os.path.getmtime(os.path.join(base, x)), reverse=True)
        if round_id:
            outs = [x for x in outs if read_text(os.path.join(base, x, "round")).strip() == round_id]
    except OSError:
        pass
    if not outs:
        return {"rc": None, "verdict": "", "quota": False, "fresh": False}
    o = os.path.join(base, outs[0])
    rc_path = os.path.join(o, "rc")
    rc_txt = read_text(rc_path).strip()
    try:
        rc = int(rc_txt)
    except ValueError:
        rc = None
    rc_mtime = 0
    try:
        rc_mtime = os.path.getmtime(rc_path)
    except OSError:
        pass
    # 额度尽要两样都有：没正常做完，而且标记是这一轮写的。中途限流、等一会儿接着跑完的也留着标记（退出 0），被闸拦下没起来的会看见上一轮的标记，
    # 这两种都当成额度尽的话，做完的结果被丢掉，同一件一直重派（2026-12-16 全机停派 15 分钟）
    quota = rc != 0 and any(marker_fresh(os.path.join(o, n), since) for n in ("quota-exhausted.txt", "ratelimit.txt", "cooldown"))
    verdict = fac_verdict(root, job) if rc == 0 else ""
    return {"rc": rc, "verdict": verdict, "quota": quota, "out": o, "fresh": bool(rc_mtime and rc_mtime >= since - 1)}


def fac_verdict(root, job):
    """结论只从 fac 的 round_result 拿（fac result <活名>：读一件活结果只此一个入口），泵不自己解析报告。
    round_result 连报告里的“轮次：”一起核：写了别的轮的令牌就是判不了，这一轮不记 YES。读不到（fac 没跑起来）也当判不了。"""
    try:
        p = subprocess.run(["bash", fac_path(), "result", job], capture_output=True, text=True, timeout=30, cwd=root)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    if p.returncode != 0:
        return ""
    parts = p.stdout.strip().split("\t")
    return parts[1] if len(parts) > 1 else ""


def accept_record(root, job):
    """fac accept 收尾写下的验收台账（accept.tsv）：泵派验收的结论只认它，不认报告 stdout。"""
    path = os.path.join(root, "_tmp", "factory", job, "accept.tsv")
    lines = read_text(path).splitlines()
    parts = lines[0].split("\t") if lines else []
    if len(parts) < 8:
        return None
    try:
        rc = int(parts[4])
    except ValueError:
        rc = None
    return {"id": parts[0], "sha": parts[1], "engine": parts[2], "author": parts[3], "rc": rc,
            "verdict": parts[5], "evidence_n": parts[6], "evidence": parts[7], "path": path}


def fresh_accept_record(root, job, info):
    """这一轮派的验收写下的台账。fac accept 拒派（同一家的、工作树不干净）不会写到这一步，旧台账不能顶。"""
    rec = accept_record(root, job)
    if not rec:
        return None
    try:
        if os.path.getmtime(rec["path"]) < float(info.get("started", 0) or 0) - 1:
            return None
    except (OSError, TypeError, ValueError):
        return None
    round_now = read_text(os.path.join(root, "_tmp", "factory", job, "round")).strip()
    want = info.get("round", "")
    if want and round_now and round_now != want:
        return None
    return rec


def verdict_file_info(rec):
    """验收 verdict 文件里能给人看的一句话。`没过：`是标准字段；没有的挑第一行不是机器字段的说明。"""
    path = os.path.join(rec.get("evidence") or "", "verdict")
    text = read_text(path)
    lines = text.splitlines()
    first = ""
    for line in lines:
        if line.strip():
            first = line.strip()
            break
    fields = {}
    free = []
    in_skips = False
    for line in lines[1:]:
        stripped = line.strip()
        if not stripped:
            continue
        if "：" in stripped:
            key, val = stripped.split("：", 1)
            if key in ("轮次", "体检", "跳过的地图行", "没过", "未过", "失败", "问题", "原因", "说明"):
                fields[key] = val.strip()
                in_skips = key == "跳过的地图行"
                continue
        if in_skips and stripped.startswith("-"):
            continue
        in_skips = False
        free.append(stripped.lstrip("- ").strip())
    detail = ""
    for key in ("没过", "未过", "失败", "问题", "原因", "说明"):
        if fields.get(key):
            detail = fields[key]
            break
    if not detail and free:
        detail = free[0]
    return {"path": path, "exists": bool(text), "first": first, "round": fields.get("轮次", ""), "detail": compact(detail, 180)}


def accept_outcome(root, job, info):
    """泵派验收的结果：accept.tsv 是机器核后的唯一出处；折成泵沿用的 YES/NO/判不了。"""
    rec = fresh_accept_record(root, job, info)
    if not rec or rec.get("rc") != 0:
        return None
    verdict = rec.get("verdict") or ""
    mapped = "YES" if verdict == "VERIFIED" else ("NO" if verdict == "NOT_VERIFIED" else "判不了")
    return {"record": rec, "verdict": verdict, "mapped": mapped, "file": verdict_file_info(rec)}


def form_wake_for(outcome):
    """从这一轮 out 目录里已校验有效的结果表读出叫醒摘要；没有有效结果表返回 None。"""
    out = outcome.get("out") or ""
    res = forms.valid_form_result(out) if out else None
    return forms.form_result_wake(res) if res else None


def form_invalid_reason(outcome):
    """结果表没通过主控复核时，取 result.json 的第一条 errors 原因，供叫醒说清为什么没收下。"""
    out = outcome.get("out") or ""
    if not out:
        return ""
    data, err = forms.load_json_file(os.path.join(out, "result.json"))
    if err or not isinstance(data, dict):
        return ""
    if data.get("source") != "form" or data.get("valid") is True:
        return ""
    errs = data.get("errors")
    if isinstance(errs, list):
        for item in errs:
            text = str(item or "").strip()
            if text:
                return forms.clip_text(text, 180)
    return ""


def fac_path():
    return os.path.join(os.path.dirname(os.path.abspath(__file__)), "fac")


def pick_engine(root, role, not_engine="", typ="", exclude=(), priority=False, thing="", demote_free=(), avoid=(), *, estimate_lines=None, rework=False):
    """和 fac next 调同一个选人函数（scripts/quota.py 的 select_engine）。审查、验收不选作者那组。
    estimate_lines/rework 只在 FAC_PICK_MODE=efficiency 时起作用：大活与返工优先升给健康订阅。"""
    nots = []
    vals = []
    for x in [not_engine] + list(exclude or []):
        if isinstance(x, (list, tuple, set)):
            vals.extend(x)
        elif x:
            vals.append(x)
    for x in vals:
        fam = places.family(x) if x else ""
        if fam and fam not in nots:
            nots.append(fam)
    auths = []
    for x in avoid or []:
        for y in (x if isinstance(x, (list, tuple, set)) else [x]):
            if y and y not in auths:
                auths.append(y)
    res = quota.select_engine(root, role, typ=typ, nots=nots, priority=priority, job_thing=thing,
                              demote_free=demote_free, authors=auths,
                              estimate_lines=estimate_lines, rework=rework)
    return res.get("engine") or ""


def tmp_root_ok(root):
    """本项目的 _tmp 和 _tmp/factory 必须是项目里真的目录（不能是软链接指到外面）：写工作树、删东西、拷回都只碰它们下面。"""
    rr = os.path.realpath(root)
    tmp = os.path.join(rr, "_tmp")
    tr = os.path.realpath(os.path.join(root, "_tmp"))
    fr = os.path.realpath(os.path.join(root, "_tmp", "factory"))
    return (tr == tmp or tr.startswith(tmp + os.sep)) and (fr == os.path.join(tmp, "factory") or fr.startswith(os.path.join(tmp, "factory") + os.sep))


def make_worktree(root, job):
    """作者活开工树：照 fac wt 从远端主线开分支。已有就直接用（返工/续派）。"""
    w = os.path.join(root, "_tmp", "wt-" + job)
    if os.path.islink(w):
        return "", "工作树是软链接（{}）：不建、不删，先换成真目录".format(w)
    if os.path.exists(os.path.join(w, ".git")):
        return w, ""
    base = os.environ.get("FAC_BASE", "main")
    br = "factory/" + job
    subprocess.run(["git", "-C", root, "fetch", "-q", "origin"], capture_output=True, timeout=60)
    p = subprocess.run(["git", "-C", root, "worktree", "add", "-q", "-b", br, w, "origin/" + base], capture_output=True, text=True, timeout=120)
    if p.returncode != 0:
        p = subprocess.run(["git", "-C", root, "worktree", "add", "-q", w, br], capture_output=True, text=True, timeout=120)
    if os.path.exists(os.path.join(w, ".git")):
        return w, ""
    return "", " ".join((p.stderr or p.stdout or "").split())[:300]


def thing_of(job):
    """事情名：审查/验收/走查的队列名 <活>-审查/<活>-验收/<活>-走查 回到本体。CI 那道是 <活>-ci，不在这里剥（免得作者活自己叫这个名字）。"""
    for suf in ("-审查", "-验收", "-走查", "-accept", "-review"):
        if job.endswith(suf):
            return job[:-len(suf)]
    return job


def copy_brief_src(root, job, kind):
    """作者队列目录里事先放好的 accept.md/review.md。"""
    src = os.path.join(queue_dir(root), job, kind)
    return src if os.path.isfile(src) else ""


def enqueue(root, name, brief_text, role="", engine="", deps=None, prio=5):
    d = os.path.join(queue_dir(root), name)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "brief.md"), "w", encoding="utf-8") as f:
        f.write(brief_text)
    return d


def dequeue(root, name):
    b = os.path.join(queue_dir(root), name, "brief.md")
    try:
        os.unlink(b)
    except OSError:
        pass
    try:
        os.rmdir(os.path.join(queue_dir(root), name))
    except OSError:
        pass   # 目录里还有 accept.md/review.md 等附件，留着


def requeue_job(root, job):
    """叫醒后让这件已经出队的活还能接上；内容先原样放回，主管可直接改这份。"""
    src = os.path.join(root, "_tmp", "factory", job, "brief.md")
    dst = os.path.join(queue_dir(root), job, "brief.md")
    if os.path.isfile(src) and not os.path.isfile(dst):
        enqueue(root, job, read_text(src))
        return True
    return os.path.isfile(dst)


def ready_path(root):
    return os.path.join(queue_dir(root), "ready.tsv")


def ready_rows(root):
    rows = []
    for line in read_text(ready_path(root)).splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            try:
                ts = float(parts[0])
            except ValueError:
                continue
            rows.append({"ts": ts, "job": parts[1], "line": line})
    return rows


def write_ready(root, rows):
    qd = queue_dir(root)
    os.makedirs(qd, exist_ok=True)
    path = ready_path(root)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        for r in rows:
            f.write(r["line"] + "\n")
    os.replace(tmp, path)


def landed_jobs(root):
    """fac land 记的分支键。factory/<活> 的键是 factory-<活>。"""
    out = set()
    for line in read_text(os.path.join(root, "_tmp", "factory", "landed.tsv")).splitlines():
        parts = line.split("\t")
        if len(parts) >= 3:
            key = parts[2]
            out.add(key)
            if key.startswith("factory-"):
                out.add(key[len("factory-"):])
    return out


def _ready_brief_info(root, job):
    """待合并行对应活已派时留下的任务书头部：brief.md 是原件只认头部；老记录可能只剩 brief.run.md，
    它是拼出来的整份，只能在全文里找第一次出现的头部行。查不到就留空，由调用方按不拦/不删处理。"""
    fd = os.path.join(root, "_tmp", "factory", job)
    info = {"dir": os.path.isdir(fd), "brief": False, "run": False, "role": "", "worktree": "", "dispatched": False}
    if not info["dir"]:
        return info

    def values(text, scan_all):
        role = worktree = ""
        for line in text.splitlines():
            if not scan_all and (not line.strip() or line.lstrip().startswith("#")):
                break
            if not role and line.startswith("角色："):
                val = line[len("角色："):].strip()
                role = val.split()[0] if val.split() else ""
            if not worktree and line.startswith("工作树："):
                worktree = line[len("工作树："):].strip()
            if role and worktree:
                break
        return role, worktree

    brief_text = read_text(os.path.join(fd, "brief.md"))
    run_text = read_text(os.path.join(fd, "brief.run.md"))
    if brief_text.strip():
        info["brief"] = True
        info["role"], info["worktree"] = values(brief_text, False)
    elif run_text.strip():
        info["brief"] = info["run"] = True
        info["role"], info["worktree"] = values(run_text, True)
    info["dispatched"] = bool(info["run"] or info["role"])
    return info


def _ready_tree_kind(root, declared):
    """任务书点名的工作树落在哪：root 是仓库根本身，inside 是仓内另一棵真实存在的树；仓外、不存在、读不了都空。"""
    raw = (declared or "").strip()
    if not raw:
        return ""
    try:
        cand = raw if os.path.isabs(raw) else os.path.join(root, raw)
        real_root = os.path.realpath(root)
        real = os.path.realpath(cand)
        if real == real_root:
            return "root"
        rel = os.path.relpath(real, real_root)
        if rel == os.pardir or rel.startswith(os.pardir + os.sep) or os.path.isabs(rel) or not os.path.isdir(real):
            return ""
        return "inside"
    except (OSError, ValueError):
        return ""


def _ready_is_mergeable_job(root, job):
    """这件活能不能进待合并：没派过/没留下任务书的旧合成行不误拒；留下任务书且明说非作者，
    或明说就在仓库根干活（没有独立分支工作树）的，不能进 ready.tsv。"""
    info = _ready_brief_info(root, job)
    if not info["dir"] or not info["brief"]:
        return True
    if info["role"] and info["role"] != "作者":
        return False
    return _ready_tree_kind(root, info["worktree"]) != "root"


def _ready_factory_branch_state(root, job):
    """factory/<job> 本地分支的内容是否已进 origin/FAC_BASE：missing/merged/unmerged；不是 git 仓库 notgit，查不了空串。"""
    def git(args, timeout=10):
        return subprocess.run(["git", "-C", root] + args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              text=True, timeout=timeout, stdin=subprocess.DEVNULL)

    try:
        if git(["rev-parse", "--git-dir"], 5).returncode != 0:
            return "notgit"
        ref = "refs/heads/factory/" + job
        p = git(["show-ref", "--verify", "--quiet", ref], 5)
        if p.returncode == 1:
            return "missing"
        if p.returncode != 0:
            return ""
        base = (proj_config(root, "FAC_BASE") or "").strip() or "main"
        base_ref = "origin/" + base
        if git(["rev-parse", "--verify", "-q", base_ref + "^{commit}"], 5).returncode != 0:
            return ""
        return "merged" if _commit_in_base(root, base, ref) else "unmerged"
    except (OSError, subprocess.TimeoutExpired):
        return ""


def _ready_superseded_by_base(root, job, landed):
    """独立重验/短验收残留和独立发版审查在归属活已合入、且自己没有独立未合工作树时算已合掉；
    relrev/design 这类不改代码的非分支审查、任务书明说非作者或在仓库根干的已派活，也没有可合并的东西。"""
    info = _ready_brief_info(root, job)
    tree_kind = _ready_tree_kind(root, info["worktree"])
    if os.path.lexists(os.path.join(root, "_tmp", "wt-" + job)) or tree_kind == "inside":
        return False
    bases = [thing_of(job)]
    i = 0
    while i < len(bases):
        b = bases[i]
        i += 1
        cands = [re.sub(r"-(?:reacc|recheck|acc\d+|short)$", "", b)]
        if b.startswith("rel-") and len(b) > len("rel-"):
            cands.append(b[len("rel-"):])
        for nb in cands:
            if nb and nb != b and nb not in bases:
                bases.append(nb)
    if any(b in landed for b in bases if b):
        return True
    branch = {}

    def branch_state():
        if "state" not in branch:
            branch["state"] = _ready_factory_branch_state(root, job)
        return branch["state"]

    nonbranch = job.startswith(("rel-", "relrev")) or bool(re.match(r"^design(?:[-0-9_]|$)", job))
    if nonbranch and branch_state() in ("notgit", "missing", "merged"):
        return True
    if info["role"] and info["role"] != "作者":
        return True
    if tree_kind == "root":
        return True
    # 自检夹具会手写 j1/j2/j3 这类合成行，还常备一份无头 j1/brief.md；只有 brief.run.md 或带角色头的
    # 任务书才说明真派过。真派过又在真 git 仓库里没有未合 factory/<job> 分支的陈旧行，不留下来反复叫醒。
    if info["dispatched"] and branch_state() in ("missing", "merged"):
        return True
    return False


def prune_ready(root):
    """待合并表去重；已经 fac land 合掉的划掉，免得下次起泵又拿旧行叫醒。
    独立重验残留：归属活已合入主线且自己没有独立未合工作树（_tmp/wt-<job> 不存在）也划掉。"""
    rows = ready_rows(root)
    landed = landed_jobs(root)
    seen, keep = set(), []
    changed = False
    for r in rows:
        if r["job"] in seen or r["job"] in landed or _ready_superseded_by_base(root, r["job"], landed):
            changed = True
            continue
        seen.add(r["job"])
        keep.append(r)
    if changed:
        write_ready(root, keep)
    return keep


def remove_ready(root, job):
    rows = [r for r in ready_rows(root) if r["job"] != job]
    write_ready(root, rows)


def append_ready(root, job):
    if not _ready_is_mergeable_job(root, job):
        return
    rows = prune_ready(root)
    if any(r["job"] == job for r in rows):
        return
    rows.append({"ts": time.time(), "job": job, "line": "{:.0f}\t{}".format(time.time(), job)})
    write_ready(root, rows)


class Wake(Exception):
    def __init__(self, reason, action, job="", level="notify"):
        self.reason = placing.safe_text(reason)   # 给人看的文字（可能是工人报告里抄来的）：控制字符不走终端
        self.action = placing.safe_text(action)
        self.job = placing.safe_text(job, False)
        self.level = level   # notify 只通知什么都不停；suspend 挂起单件；stop 本项目本轮停试


def wake(reason, action, job="", level="notify"):
    raise Wake(reason, action, job, level)


EVENTS_MAX = wakes.EVENTS_MAX   # 事件文件超过它就轮转成 events.jsonl.1
STOP_RETRY_S = 300   # 项目级停试后，签名没变也再过这么多秒重试一次（冷却到点恢复这类签名看不出来的变化）


def events_path(root):
    return wakes.events_path(root)


def next_event_id(root, st):
    """事件 id 只增不减（判断和生成在 scripts/wakes.py）。"""
    return wakes.next_event_id(root, st)


def wake_fingerprint(reason, action):
    """同一句话的指纹：只差钟点的算同一句（实现只有 wakes.py 一处）。"""
    return wakes.wake_fingerprint(reason, action)


def append_event(root, st, job, reason, action, level="", cat=""):
    """写一行事件（同一件活只留最新一条；同一句没读只更新次数和最后时间；没人读太久只暂存）。
    返回到底写了新行没有；state.json 由这层存（ev_next、ev_dedupe）。"""
    wrote = wakes.append_event(root, st, job, reason, action, level=level, cat=cat)
    if isinstance(st, dict):
        save_state(root, st)
    return wrote


def forget_events(st, *jobs, reason=""):
    """忘掉这几件写过的事件。给了 reason 只忘那一种（队列空了）。不带 reason 只清一小时前的旧账：
    同一件活同一句话一小时最多一次，哪条收尾路都不能拿“新一轮”当理由把这个上限重置掉。"""
    ded = st.get("ev_dedupe") or {}
    for k in list(ded):
        parts = k.split("\x00", 1)
        if len(parts) != 2 or parts[0] not in jobs or (reason and parts[1] != reason):
            continue
        if reason:
            ded.pop(k, None)
            continue
        ent = ded.get(k)
        try:
            old_enough = time.time() - float((ent or {}).get("t", 0) if isinstance(ent, dict) else time.time()) >= enginefault.WAKE_DEDUPE_S
        except (TypeError, ValueError):
            old_enough = True
        if old_enough:
            ded.pop(k, None)


def leftover_note(outcome):
    """活干完了、远程那份没收干净的，跟着通知说一句（证据可能还在远程）。"""
    why = compact(read_text(os.path.join(outcome.get("out") or "", "envfail")), 160) if outcome.get("out") else ""
    return "。远程没收干净（{}），证据可能还在那边：fac health 看恢复命令".format(why) if why else ""


def brief_minutes(text):
    """任务书自己写的时限（“时限：90 分钟”，前面带列表记号的也认），几分钟；没写返回 None。最长 3 小时。"""
    m = re.search(r"(?m)^[-*\s]*时限\s*[：:][^\d\n]{0,8}(\d+)\s*分钟", text)
    return min(int(m.group(1)), 180) if m and int(m.group(1)) > 0 else None


def brief_seconds(text):
    """这件任务书给几秒：自己写了时限照它，没写用 FAC_PUMP_TMO（缺省 30 分钟）。"""
    m = brief_minutes(text)
    return int(os.environ.get("FAC_PUMP_TMO", "1800")) if m is None else m * 60


def read_cursor(root):
    return wakes.read_cursor(root)   # 读数在 wakes.read_cursor 里走 placing.read_uint_text


def unread_in(path, cur):
    return wakes.unread_in(path, cur)


def unread_events(root):
    """没读、还作数的事（同一件活只留最新一条；同一句的次数在 count 里）。"""
    return wakes.unread_events(root)


def mark_read(root, last_id):
    return wakes.mark_read(root, last_id)


def suspend_job(root, st, job, reason):
    """挂起单件：队列里留着，任务书内容没变、闸要的文件（premise.md 这些）也没变就不再试；哪个变了自动解除（dispatch 里认）。"""
    brief = os.path.join(queue_dir(root), job, "brief.md")
    st.setdefault("suspended", {})[job] = {"reason": reason, "hash": brief_hash(read_text(brief)), "files": gate_sig(root, job, reason)}


def emit(root, st, reason, action, job="", level="notify", step_mode=False):
    """要叫醒的事，只有一个出口。老泵：存状态后抛给顶层，进程打印退出。--step：先写成事件再抛，本轮的兜错按级别挂起单件或停试。"""
    if step_mode:
        append_event(root, st, job, reason, action, level=level)
    else:
        save_state(root, st)
    wake(reason, action, job, level)


def rework_note(root, st, job, reason, action, step_mode=False):
    """自动返工的通知事件（scripts/pump_rework.py 调）：--step 写事件、这轮接着走；老泵只打印，不叫醒（老泵一叫醒整个进程就退了，返工就断了）。"""
    if step_mode:
        append_event(root, st, job, reason, action)


def round_note(root, st, reason, action, step_mode):
    """只通知类的整轮叫醒（该合一批、队列空了）：老泵抛给顶层退出；--step 写事件，这轮接着走。"""
    if step_mode:
        append_event(root, st, "", reason, action)
    else:
        emit(root, st, reason, action)


def brief_hash(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def find_author_engine(root, thing, st):
    """写过这条分支的工人（空格隔开的一组）：改动作者、tally 记录、out-* 目录、泵状态里查全，不只记最后一家。"""
    return " ".join(quota.collect_authors(root, thing=thing, st=st))


_JUDGE_SUFFIX_RE = re.compile(r"^(.+?)-(?:审查|验收|走查|accept|review)(?:-r\d+)?$")


def _spec_author_wt(root, spec):
    """任务书头部“作者工作树：”的路径（相对项目根或绝对），规范成绝对路径；没写或写空的返回空串。"""
    raw = str((spec or {}).get("author_wt") or (spec or {}).get("author_tree") or "").strip()
    if not raw:
        return ""
    return os.path.normpath(raw if os.path.isabs(raw) else os.path.join(root, raw))


def author_names(root, thing, spec, st):
    raw = []
    for x in (spec.get("author") or "").split():
        if x and x not in raw:
            raw.append(x)
    got = find_author_engine(root, thing, st)
    if isinstance(got, (list, tuple)):
        vals = got
    else:
        vals = (got or "").split()
    for x in vals:
        if x and x not in raw:
            raw.append(x)
    # 主控手写的审验单（foo-验收-r2）只写了“作者工作树：”、没写“改动作者：”时，thing_of() 剥不掉 -rN，上面查不到作者；
    # 点名的引擎一冷却就被改派回作者同家族，再被 fac accept 跨家硬闸拦停。从活名的 <base> 和作者工作树（wt-<活名>）两头反查，
    # 和 fac accept 用 quota.collect_authors 同一口径；查的过程出错只当没查到，不挡选人
    m = _JUDGE_SUFFIX_RE.match(str(thing or ""))
    wt_path = _spec_author_wt(root, spec)
    bases = [m.group(1) if m else ""]
    wb = os.path.basename(wt_path) if wt_path else ""
    if wb.startswith("wt-") and not wb.startswith("wt-acc-"):
        bases.append(wb[3:])
    for base in dict.fromkeys(bases):
        if base and base != thing:
            for x in (find_author_engine(root, base, st) or "").split():
                if x and x not in raw:
                    raw.append(x)
    if wt_path and os.path.isdir(wt_path):
        try:
            for x in quota.collect_authors(root, wt=wt_path) or []:
                if x and x not in raw:
                    raw.append(x)
        except Exception:
            pass
    return raw


def origin_host(root):
    """项目 origin 的主机名（和 fac next 的写法一致，主机不分大小写）。"""
    try:
        p = subprocess.run(["git", "-C", root, "remote", "get-url", "origin"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    u = (p.stdout or "").strip()
    u = re.sub(r"^[A-Za-z][A-Za-z0-9+.-]*://", "", u)
    u = re.sub(r"^[^/@]*@", "", u)
    return re.split(r"[:/]", u, 1)[0].lower()


def avoided_engine(root, eng):
    """这个项目的地址在 FAC_AVOID 里排掉了这家。看法在 quota.avoided_engine 一处：fac next 的预览和泵同一个答案。"""
    return quota.avoided_engine(root, eng)


def fault_exclusions(st, job):
    """这件活这一茬已经倒过的家，加全厂正歇着/试跑的家。fac next 有“全都冷却也照旧给一个”的额度兜底，工人故障必须显式排除、不吃那个兜底。
    冷却到点还没人试时要放出那一件（哪怕就是原来倒下的这件）；试成以后，试成以前记在单件活上的旧账也不再挡。"""
    bad = st.get("engine_bad", {}).get(job) or {}
    out = set()
    for fam, row in bad.items():
        try:
            ft = float((row or {}).get("t", 0) or 0)
        except (TypeError, ValueError, AttributeError):
            ft = 0.0
        healed = enginefault.healed_at(fam)
        if healed and ft <= healed:
            continue
        if enginefault.needs_trial(fam) and not enginefault.trial_active(fam):
            continue   # 这一件就是候选试用；launch 里登记，全机同时只放一件
        out.add(fam)
    out.update(enginefault.resting_families().keys())
    return out


def known_families():
    """这台机器登记/随带的工人按家折起来。只用于说清“还有没有别家”，选谁仍走 fac next。"""
    forced = (os.environ.get("FAC_ENGINES") or "").replace(",", " ").split()
    names = set(forced)
    here = os.path.dirname(os.path.abspath(__file__))
    if not forced:
        for d in (os.path.join(fac_home(), "engines"), os.path.join(here, "engines")):
            try:
                for n in os.listdir(d):
                    p = os.path.join(d, n)
                    if os.path.isfile(p) and os.access(p, os.X_OK):
                        names.add(n)
            except OSError:
                pass
    return {places.family(n) for n in names if n}


def _prev_author_env(root, job, thing, eng):
    """上轮作者那家的 result.json 是否明确是 ENV（环境问题）：同样的事优先换别家。
    目录里有非空 round 文件时只认同一轮的 result.json；job 与 thing 不同时也看 job 自己的输出目录。"""
    dirs = []
    if thing:
        dirs.append(os.path.join(root, "_tmp", "factory", thing, "out-" + eng))
    if job and job != thing:
        dirs.append(os.path.join(root, "_tmp", "factory", job, "out-" + eng))
    for d in dirs:
        rp = os.path.join(d, forms.RESULT_NAME)
        if not os.path.isfile(rp):
            continue
        want_round = read_text(os.path.join(d, "round")).strip()
        if want_round:
            try:
                res = json.loads(read_text(rp))
            except ValueError:
                continue
            if not isinstance(res, dict) or str(res.get("round") or "").strip() != want_round:
                continue
        rc, status = forms.result_status(rp)
        if rc == 0 and status == "ENV":
            return True
    return False


def same_family_long_cooldown(root, role, typ, excluded, avoid_fams, ff, thing, priority, est_lines, is_rework):
    """审验没点名引擎、异族又暂不可用（strict 下均长冷却 ≥30m 且开关开着；prefer 下短/长冷却、停派、并发满、试跑锁等任一异族不可用）：
    照旧显式退回作者家的新会话（fac accept 同一道闸放行、记“同家验收”）。
    只认 select_engine 自己给出的那条回退（note 带 LONG_COOLDOWN_NOTE 或 PREFER_FALLBACK_NOTE）；别的理由落到作者家的不算，返回空串让泵等冷却。"""
    try:
        res = quota.select_engine(root, role, typ=typ, nots=sorted(excluded), priority=priority, job_thing=thing,
                                  demote_free=sorted(ff), authors=list(avoid_fams), estimate_lines=est_lines, rework=is_rework)
    except Exception:
        return ""
    if quota.is_same_family_fallback_note(res.get("note")):
        return res.get("engine") or ""
    return ""


def choose_engine(root, job, spec, st):
    role = spec.get("role", "")
    thing = thing_of(job)
    authors = author_names(root, thing, spec, st) if role in JUDGE_ROLES else []
    avoid_fams = []
    for a in authors:
        f = places.family(a)
        if f and f not in avoid_fams:
            avoid_fams.append(f)
    spec.pop("_named_switch", None)
    reason = spec.get("engine_reason") or ""
    brief_orig = spec.get("engine") or ""
    orig = brief_orig
    rework_orig = False
    ae = ""
    if spec.get("type") == "返工":
        ae = (st.get("author_engine") or {}).get(thing) or ""
        if not ae:
            auths = author_names(root, thing, spec, st)
            ae = auths[0] if auths else ""
        if ae:
            if not (brief_orig and reason.strip()):
                rework_orig = True
                orig = ae   # 返工回原作者那一家：它最清楚上一轮改到哪；冷却、FAC_AVOID 由下面照 beta 的规矩换
    rework_orig = rework_orig or bool((not ae or brief_orig == ae) and quota.rework_return_reason(reason))
    # 返工判定与预估行数：efficiency 模式下大活与返工优先升给健康订阅（免费只接小活、新活）
    is_rework = bool(rework_orig) or spec.get("type") == "返工" or spec.get("type_raw") == "返工" \
        or int((st.get("rounds") or {}).get(thing, 0) or 0) >= 1
    est_lines = spec.get("estimate_lines")
    pick_mode = quota.pick_mode()
    named_reason = bool(orig and reason.strip())
    only_that = "只有那家能做" in reason
    excluded = fault_exclusions(st, job)
    resting = set(enginefault.resting_families().keys())
    bad_judge = bool(role in JUDGE_ROLES and orig and places.family(orig) in avoid_fams)
    ff = quota.free_failed_families(root, thing)
    priority = bool(spec.get("front") or spec.get("priority_marked"))
    # 带理由点名、理由是“只有那家能做”的等它恢复，不换（作者那家照样避开）
    if orig and only_that and not bad_judge and not avoided_engine(root, orig):
        return orig
    hard = []
    labels = []
    if orig:
        if bad_judge:
            hard.append("作者家")
            labels.append("作者家")
        if avoided_engine(root, orig):
            hard.append("FAC_AVOID")
            labels.append("FAC_AVOID")
        if places.family(orig) in excluded:
            hard.append("工人故障")
            labels.append("在歇" if places.family(orig) in resting else "工人故障")
        if cooling(orig):
            hard.append("额度")
            if places.family(orig) not in excluded:
                labels.append("额度用完")
        if places.family(orig) in ff and quota.cost_of(orig) == "免费":
            hard.append("免费做砸")
            labels.append("免费做砸")
        if not named_reason and near_limit(root, orig):
            hard.append("最近限流")
            labels.append("最近限流")
        s = quota.quota_summary(quota.read_quota(orig))
        warn_pct, stop_pct = quota.quota_thresholds()
        if s and s["max_used"] >= stop_pct:
            hard.append("额度95")
            labels.append("额度用完（{}%）".format(quota._fmt_pct(stop_pct)))
    rework_prev_env = False
    if role == "作者" and rework_orig and orig and not (brief_orig and reason.strip()) \
            and _prev_author_env(root, job, thing, orig):
        rework_prev_env = True
        hard.append("上轮ENV")
        labels.append("上轮环境失败")
    # efficiency 模式：作者返工回的原作者是免费家时不走“回原作者”短路，先看有没有健康订阅能接——
    # 返工是最贵的一轮（要重读上一轮的账），优先给稳态更好的订阅；订阅都冷时下面照旧安全回退到未硬阻断的 orig
    rework_from_free = bool(pick_mode == "efficiency" and role == "作者" and rework_orig and orig
                            and quota.cost_of(orig) == "免费")
    if rework_from_free:
        hard.append("免费返工")
        labels.append("返工优先订阅")
    can_balance = bool(orig) and not bad_judge and not avoided_engine(root, orig) \
        and places.family(orig) not in excluded \
        and not (places.family(orig) in ff and quota.cost_of(orig) == "免费") \
        and not rework_orig and not rework_prev_env

    def family_balance():
        if not can_balance:
            return ""
        bal = quota.balance_family_engine(root, role, orig, reason=reason, priority=priority)
        chosen = bal.get("engine") or ""
        if chosen and chosen != orig:
            why = bal.get("note") or bal.get("why") or "同家族均衡"
            spec["_named_switch"] = {"named": orig, "to": chosen, "why": why}
            return chosen
        return ""

    if orig and not hard:
        # 带理由点名的只是最近限过流不换（只在真用完、故障、避开、免费做砸时才换）
        sib = family_balance()
        if sib:
            return sib
        return orig
    sib = family_balance()
    if sib:
        return sib
    alt_excl = list(excluded)
    if rework_prev_env:
        ofam = places.family(orig)
        if ofam and ofam not in alt_excl:
            alt_excl.append(ofam)
    if orig and named_reason and not rework_orig and hard:
        ofam = places.family(orig)
        if ofam and ofam not in alt_excl:
            alt_excl.append(ofam)   # 不兜底到同家族的按量档或 -fast 变体
    # 审验点名了引擎又得改派：作者那几家是硬排除，不只当软偏好（#200）。以前只传 avoid=，异族都在冷却时 select_engine 退回作者家的新会话，
    # 派出去又被 fac accept 以“就是作者”退回队列，一件活无限弹回。没点名的照旧：异族全长冷却时走 select_engine 自己那条显式回退（第 25 条）。
    # 本机只装一家的回退在 select_engine 里，两种都照旧
    judge = bool(role in JUDGE_ROLES and avoid_fams)
    typ = spec.get("type_raw") or spec.get("type", "")
    long_fb = ""
    if judge and not orig:
        long_fb = same_family_long_cooldown(root, role, typ, alt_excl, avoid_fams, ff, thing, priority, est_lines, is_rework)
    hard_excl = list(alt_excl)
    if judge and orig:
        hard_excl += [f for f in avoid_fams if f not in hard_excl]
    chosen = long_fb
    if not chosen:
        chosen = pick_engine(root, role, "", typ, sorted(hard_excl), priority=priority,
                             thing=thing, demote_free=sorted(ff), avoid=avoid_fams,
                             estimate_lines=est_lines, rework=is_rework)
        if chosen and judge and orig:
            line, kind, _until = quota.engine_block_line(root, chosen, role=role, priority=priority)
            if line and kind in ("cooling", "quota95"):
                chosen = ""   # 异族都在等时间时 select_engine 会放宽放一家还在冷却的：点名改派的审验不当它可用，交回泵等最早恢复的那家（#200）
    fam_c = places.family(chosen) if chosen else ""
    # 审验落到作者家的只认两条明路：上面显式的长冷却回退、或本机只装了这一家（fac accept 同一道闸）；点名了的改派一律不回作者家
    same_ok = bool(long_fb) or bool(fam_c) and {places.family(g) for g in quota.list_engines()} <= {fam_c}
    def remember(chosen):
        if orig and chosen and chosen != orig and not rework_orig:
            why = "、".join(dict.fromkeys(labels)) or reason or "换人"
            spec["_named_switch"] = {"named": orig, "to": chosen, "why": why}
        return chosen
    if chosen and fam_c not in excluded and (not judge or fam_c not in avoid_fams or same_ok):
        return remember(chosen)
    if orig and not bad_judge and places.family(orig) not in excluded and not avoided_engine(root, orig) \
            and not (places.family(orig) in ff and quota.cost_of(orig) == "免费"):
        if "额度95" not in hard:
            return orig   # 警示线（85%–94.9%）不再阻挡独苗：能派就派，不卡死等额度
    return ""


def wait_lease_registered(root, job, proc, seconds=3):
    """等 fac run 把租约写进占用账；不等到就不继续试下一件，防止同一轮重复估价。"""
    end = time.time() + seconds
    while time.time() < end:
        if any(x.get("job") == job for x in active_project_leases(root)):
            return True
        if proc.poll() is not None:
            return False
        time.sleep(0.05)
    return False


def effective_brief(root, spec):
    """类型表给缺省资源：不改队列里的原文，泵生成一份生效稿供试放和工人读。"""
    if not flow.enabled() or spec.get("resource_written") or not spec.get("type_written"):
        return spec["brief"]
    resource = flow.type_info(spec.get("type")).get("resource", "")
    if not re.search(r"(?:^|\s)cpu=\d", resource):
        return spec["brief"]
    text = spec.get("text") or read_text(spec["brief"])
    try:
        path = os.path.join(pump_dir(root), "effective-" + re.sub(r"[^A-Za-z0-9_.\-\u4e00-\u9fff]+", "_", spec.get("name", "job")) + ".md")
        content = "资源：{}\n".format(resource) + text
        if read_text(path) != content:
            tmp = path + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(content)
            os.replace(tmp, path)
        return path
    except OSError:
        return spec["brief"]


def run_timeout_seconds(spec):
    """这件活给几秒。任务书写了“时限：”就照它（brief_seconds，最长 3 小时，说好 90 分钟就给 90 分钟）；没写才轮到下面三样。
    FAC_PUMP_TMO 设了照它；开着流动（类型表）：明写类型的用这类活的上限，写了预估的按预估 1.5 倍、不超过上限；全省的照老默认 30 分。"""
    if brief_minutes(spec.get("text") or read_text(spec.get("brief") or "")) is not None:
        return brief_seconds(spec.get("text") or read_text(spec.get("brief") or ""))
    if os.environ.get("FAC_PUMP_TMO"):
        return int(os.environ["FAC_PUMP_TMO"])
    if flow.enabled():
        limit = float(flow.type_info(spec.get("type")).get("minutes", 60))
        if spec.get("estimate_minutes") is not None:
            minutes = min(float(spec["estimate_minutes"]) * 1.5, limit)
        else:
            minutes = limit if spec.get("type_written") else 30.0   # 六行全省时照老默认 30 分；明写类型没写预估，用这类上限
        return max(1, int(minutes * 60))
    return int(os.environ.get("FAC_PUMP_TMO", "1800"))


def switch_note_for(st, job, eng):
    """这件活自动换过人的话，写给人看的一句：第一家为什么倒、现在换成谁。"""
    rows = st.get("engine_faults", {}).get(job) or []
    if not rows:
        return ""
    fam_now = places.family(eng)
    first = rows[0]
    if fam_now == first.get("family"):
        return ""
    return "{} {}，已换 {}".format(first.get("family") or first.get("engine") or "原工人", first.get("kind") or "故障", eng)


def launch(root, job, spec, st, children, step_mode=False):
    """后台起 fac run（验收走 fac accept，accept 内部再起同一个 fac run）；同一件不起两次。落盘顺序保证被杀在任何一句都不丢不重：
    先把“要派这件”记进 inflight 落盘（任务书指纹、时刻、放哪，还没有 pid）→ 起进程 → 记下 pid 再落盘 → 出队。
    重启后 resolve_launching 拿占用账、running 登记、round 文件核它到底起来没有：起来了接管，没起来才重派。"""
    eng = spec.get("_engine") or choose_engine(root, job, spec, st)
    if not eng:
        emit(root, st, "没有可选的工人", "装一家工人或写好引擎行，再起泵", job=job, level="stop", step_mode=step_mode)
    fam_eng = places.family(eng)
    if enginefault.active_fault_cooling(fam_eng):
        print("派工：{} 的 {} 这家正在冷却，这件留在队列里等下轮".format(job, fam_eng), flush=True)
        return False
    if enginefault.needs_trial(fam_eng) and not enginefault.start_trial(fam_eng, job, eng, root):
        print("派工：{} 这家歇够了，已有一件在试，{} 留在队列里等它出结果".format(fam_eng, job), flush=True)
        return False
    if not tmp_root_ok(root):
        emit(root, st, "工作树建不出", "本项目的 _tmp 是软链接或不在项目里（{}）：写工作树、删和拷回只碰项目里的真 _tmp，换成真目录再来".format(os.path.realpath(os.path.join(root, "_tmp"))), job=job, level="stop", step_mode=step_mode)
    role = spec["role"]
    thing = thing_of(job)
    # 头部点了名的树照用，不另建。点了名还去 _tmp/wt-<活名> 从主线新建一棵，审的就是空改动，照样能判 YES
    named = named_tree(spec)
    if named:
        wt, err = (named if os.path.isabs(named) else os.path.join(root, named)), ""   # 树不在的，scan_queue 已经当任务书写错挂起
    elif role in JUDGE_ROLES and thing != job:
        wt = os.path.join(root, "_tmp", "wt-" + thing)
        if not os.path.exists(os.path.join(wt, ".git")):
            wt, err = make_worktree(root, thing)
        else:
            err = ""
    else:
        wt, err = make_worktree(root, thing if role == "作者" else job)
    if not wt:
        emit(root, st, "工作树建不出", "{} 开工树失败{}{}。修好仓库/分支后任务书还在队列里，再起泵".format(job, "：" if err else "", err), job=job, level="stop", step_mode=step_mode)
    fd = os.path.join(root, "_tmp", "factory", job)
    os.makedirs(fd, exist_ok=True)
    src_orig = read_text(spec["brief"])
    src = read_text(effective_brief(root, spec)) or src_orig
    if GOAL_TRACE_HEADING not in src:
        _gt = goal_trace_context(root=root, wt=wt, ui=(placing.UI_LABEL in brief_need_words(src)))
        if _gt:
            src = src.rstrip() + _gt + "\n"
    with open(os.path.join(fd, "brief.md"), "w", encoding="utf-8") as f:
        f.write(src)
    before_head = ""
    if wt:
        try:
            hp = subprocess.run(["git", "-C", wt, "rev-parse", "HEAD"], capture_output=True, text=True, timeout=10)
            if hp.returncode == 0:
                before_head = (hp.stdout or "").strip()
        except (OSError, subprocess.TimeoutExpired):
            before_head = ""
    try:
        bh = os.path.join(fd, "before_head")
        if before_head:
            with open(bh + ".tmp", "w", encoding="utf-8") as f:
                f.write(before_head + "\n")
            os.replace(bh + ".tmp", bh)
        else:
            os.unlink(bh)
    except OSError:
        pass
    logf = os.path.join(pump_dir(root), job + ".log")
    try:
        log_offset = os.path.getsize(logf)
    except OSError:
        log_offset = 0
    env = dict(os.environ)
    env.pop("FAC_NO_QUEUE", None)   # 泵只起试放通过的活；竞争输了就退出回队，不在 fac run 里排队或硬塞本机
    env.pop("FAC_CROSS_FAMILY_FALLBACK", None)   # 清掉泵环境残留；只按这件活自己的跨家回退判定传
    if spec.get("_cross_family_fallback"):
        env["FAC_CROSS_FAMILY_FALLBACK"] = "1"
    # 内部记号：fac run / fac accept 只认泵发的票（外面敲的转进队列，fac 的 internal_ok）。泵自己环境里带来的不管是谁发的，都换成这一张
    env["FAC_INTERNAL"] = internal_ticket(job)
    # 任务书头部“绕过：”写的理由，由泵在命令行上带给这一次 fac run（fac 只认命令行带来的，配置文件里的不算）：只对这一件、这一版任务书有效。
    # 泵自己环境里带来的不算，先摘掉：那是调度室启动时带的，会让这台机器上所有项目的活一起放行
    for key in BYPASS_GATES.values():
        env.pop(key, None)
    bypass = spec.get("bypass") or {}
    for gate, key in BYPASS_GATES.items():
        if bypass.get(gate):
            env[key] = bypass[gate]
    # 头部“场所：”点名放哪台：和命令行的 FAC_HOST 一样算主控限定（这一处失败了不冷却、不换处），盖过泵自己环境里带的
    if spec.get("place"):
        env["FAC_HOST"] = spec["place"]
    if spec.get("author"):
        env["FAC_AUTHOR"] = spec["author"]
    named_sw = dict(spec.get("_named_switch") or {})
    if named_sw and named_sw.get("to") != eng:
        named_sw = {}
    switch_note = switch_note_for(st, job, eng)
    fault_first = (st.get("engine_faults", {}).get(job) or [{}])[0]
    if not switch_note and named_sw:
        switch_note = "点名 {}，换成 {}：{}".format(named_sw.get("named", ""), eng, named_sw.get("why", ""))
    if switch_note:
        if fault_first.get("engine") or fault_first.get("family"):
            env["FAC_SWITCHED_FROM"] = str(fault_first.get("engine") or fault_first.get("family") or "")
            env["FAC_SWITCHED_FAMILY"] = str(fault_first.get("family") or "")
            env["FAC_SWITCH_WHY"] = str(fault_first.get("kind") or "")
            env["FAC_SWITCH_DETAIL"] = compact(str(fault_first.get("detail") or ""), 120)
        elif named_sw:
            env["FAC_SWITCHED_FROM"] = str(named_sw.get("named") or "")
            env["FAC_SWITCHED_FAMILY"] = str(places.family(named_sw.get("named", "")) or "")
            env["FAC_SWITCH_WHY"] = str(named_sw.get("why") or "")
            env["FAC_SWITCH_DETAIL"] = compact(str(named_sw.get("why") or ""), 120)
    env["FAC_QUEUE_MAX"] = os.environ.get("FAC_PUMP_QUEUE_MAX", "0")
    # E4/E5 会话复用：泵环境里带进来的运行态会话参数先摘掉，只按这一件活的判定结果传；off 恒冷启动
    for _k in ("FAC_SESSION_FILE", "FAC_SESSION_FORK", "FAC_SESSION_SAVE", "FAC_SESSION_MODE"):
        env.pop(_k, None)
    session_dec = {}
    if role == "作者":
        try:
            _mode = session_reuse.effective_mode(root)
            if _mode != "off":
                _is_rework = spec.get("type") == "返工" or spec.get("type_raw") == "返工" or int((st.get("rounds") or {}).get(thing, 0) or 0) > 0
                _rnd = (int((st.get("rounds") or {}).get(thing, 0) or 0) + 1) if _is_rework else 1
                session_dec = session_reuse.decide(root, job=job, role=role, engine=eng, thing=thing, round_no=_rnd, rework=_is_rework)
                for _k, _v in (session_dec.get("env") or {}).items():
                    env[_k] = str(_v)
                env["FAC_SESSION_REUSE"] = _mode
        except Exception as _e:
            print("派工：{} 会话复用判定没成（{}），按冷启动".format(job, compact(str(_e), 120)), flush=True)
            session_dec = {}
    session_ref = ""
    if role == "作者" and session_dec:
        for _k in ("FAC_SESSION_FILE", "FAC_SESSION_FORK"):
            if env.get(_k):
                session_ref = str(env.get(_k))
                break
        if not session_ref:
            for _k in ("session_id", "session_path", "session"):
                if session_dec.get(_k):
                    session_ref = str(session_dec.get(_k))
                    break
    if role == "审查":   # 没出结论的自动重跑不算一轮：重跑那几次不让复审闸把这一轮挡在门外
        _chk = ((st.get("checks") or {}).get(thing) or {}).get("steps") or {}
        _st = _chk.get("审查") or {}
        if int(_st.get("tries", 0) or 0) > 0:
            env["FAC_MAX_REVIEWS"] = "999"
    placement = spec.get("_placement") or {}
    if placement.get("name"):
        env["FAC_PLACE_ONLY"] = placement["name"]
    rcfile = os.path.join(pump_dir(root), job + ".fac-rc")
    try:
        os.unlink(rcfile)
    except OSError:
        pass
    clear_dropped_markers(root, job)   # 新轮开跑前清掉上一轮残留的 --drop 标记，旧轮取消不得误杀新轮
    env["FAC_PUMP_RC"] = rcfile
    secs = str(run_timeout_seconds(spec))
    if role == "验收":
        argv = ["bash", fac_path(), "accept", job, eng, wt, secs] + (["--short"] if spec.get("short") else [])
    else:
        argv = ["bash", fac_path(), "run", eng, job, wt, secs, role]
    # 先落盘“要派这件”（还没有 pid）：被杀在起进程前后，重启都认得出这件派过没有
    st["inflight"][job] = {"pid": 0, "proc_start": "", "launching": True, "engine": eng, "role": role,
                           "started": time.time(), "worktree": wt, "before_head": before_head, "log_offset": log_offset, "brief_hash": brief_hash(src_orig),
                           "place": placement.get("name", ""), "place_type": placement.get("type", ""), "conn": placement.get("conn", ""),
                           "group": placement.get("group", ""), "cpu": placement.get("cpu"), "mem": placement.get("mem"),
                           "author": spec.get("author", ""), "session_mode": session_dec.get("mode", ""),
                           "session_action": session_dec.get("action", ""), "session_ref": session_ref}
    if role == "作者" and session_dec:
        st.setdefault("session_mode_by_thing", {})[thing] = session_dec.get("mode") or "cold"
    if role in JUDGE_ROLES:
        st["inflight"][job]["author_done_at_start"] = max(st.get("author_done", {}).get(thing, 0) or 0,
                                                              st.get("judge_cutoff", {}).get(thing, 0) or 0)
    if role == "作者":
        st.setdefault("author_engine", {})[thing] = eng
        ae = st.setdefault("author_engines", {}).setdefault(thing, [])
        if eng not in ae:
            ae.append(eng)
    if switch_note:
        st.setdefault("switch_note", {})[job] = {"note": switch_note, "t": time.time()}
    save_state(root, st)
    try:
        with open(logf, "ab") as lf:
            p = subprocess.Popen(["bash", "-c", '"$@"; rc=$?; printf "%s\\n" "$rc" > "$FAC_PUMP_RC" 2>/dev/null; exit "$rc"', "fac-pump-run"] + argv,
                                 cwd=root, stdout=lf, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                 env=env, start_new_session=True)
    except OSError as e:
        st["inflight"].pop(job, None)   # 进程根本没起来：撤掉落盘，别挡着重派
        enginefault.release_trial(fam_eng, job)
        emit(root, st, "工人起不来", "{} 的 fac run 没启动：{}。修好本机后任务书还在队列里，再起泵".format(job, e), job=job, level="stop", step_mode=step_mode)
    children[p.pid] = p
    st["inflight"][job].update({"pid": p.pid, "proc_start": placing.process_start(p.pid)})
    st["inflight"][job].pop("launching", None)
    save_state(root, st)
    # 记下 pid 落盘后才出队，别等租约登记完：等的那一小段里用户（或自检）再入队的同名任务书会被当成这一份删掉，改过内容的返工也悄悄丢了；
    # 被杀在“记 pid”和这句之间时，队列里那份和 inflight 同指纹，重启收编时去掉（recover_inflight）
    dequeue(root, job)
    note = ""
    if spec.get("engine_named") and not spec.get("engine"):
        note = "（任务书写了 {} 没写理由，按规矩挑了 {}）".format(spec["engine_named"], eng)
    print("派：{}（{}，{}） pid {}{}{}".format(job, eng, role, p.pid, note, "；" + switch_note if switch_note else ""), flush=True)
    if named_sw:
        why = str(fault_first.get("kind") or named_sw.get("why") or "")
        action = "点名 {}，换成 {}：{}".format(named_sw.get("named", ""), eng, why)
        if step_mode:
            append_event(root, st, job, "换工人", action)
        else:
            defer_wake(st, "换工人", action, job=job)
            save_state(root, st)
    wait_lease_registered(root, job, p)
    # 这一轮的令牌 fac run 已经写在 _tmp/factory/<活名>/round：记下来，收结果只认同一个令牌的 out 目录（read_outcome）
    try:
        rp = os.path.join(fd, "round")   # 只认这次起的进程写的；还没写（等得久）就留空，收的时候按时间认
        round_id = read_text(rp).strip() if os.path.getmtime(rp) >= st["inflight"][job].get("started", 0) - 1 else ""
    except OSError:
        round_id = ""
    if round_id:
        st["inflight"][job]["round"] = round_id
        save_state(root, st)
    return True


class _PlacementCheck(tuple):
    """placement_check 的三元组返回值；放不下时额外带 permanent（是不是 NEVER_WAITS/缺工具这类等不来的）
    和 capfull（各处都因这家工人的账号并发满才放不下时，那几句原因；别的放不下是空串）。"""

    def __new__(cls, ok, why, placement, permanent=False, capfull=""):
        obj = super().__new__(cls, (ok, why, placement))
        obj.permanent = bool(permanent)
        obj.capfull = capfull or ""
        return obj


CAP_FULL_MARK = "账号并发满了"


def _cap_full_reasons(evaluations):
    """各处都因这家工人的「账号并发满了」才出局时，返回那几句原因（去重）；有一处不是因为并发满就返回空。
    账号并发数的是这家工人在跑的件数（placing.cap_count），跟这一件要几核几 G 无关：同一轮里别件同家的不用再试放。
    空出核不够/内存不够是按件算的（换件核要得少的可能放得下），没授权、缺工具这些也各件不同，混着就不算。"""
    evs = [ev for ev in (evaluations or []) if isinstance(ev, dict) and not ev.get("ok")]
    said = []
    for ev in evs:
        caps = [str(r).strip() for r in (ev.get("reasons") or []) if CAP_FULL_MARK in str(r)]
        if not caps:
            return ""
        for c in caps:
            if c and c not in said:
                said.append(c)
    return "；".join(said)


def _capfull_narrowed(spec):
    """这件试放的候选场所是不是被收窄过——和 placement_check 传给 placing.place 的口径一致：任务书「场所：」或 FAC_HOST 的 only，
    或 FAC_LOCAL_RUN=on 的 local_only（place() 按它们过滤 rows，只评其中一处/本机）。
    收窄时那处账号并发满不等于这家工人在别处也满（借来的 account_cap=no 场所不出这句），所以不读、也不记 round_capfull。"""
    only = ((spec or {}).get("place") or "").strip() or os.environ.get("FAC_HOST", "")
    return bool(only) or os.environ.get("FAC_LOCAL_RUN") == "on"


def _remember_capfull(round_capfull, eng, pchk, spec=None):
    """这一轮里记住这家工人账号并发满：同轮后面别件同家的照这次的说，不再起一遍 placing。调用方只在放不下时叫。
    只记评的是这家工人全部候选的试放（收窄过的不记，免得同家没点名的活被短路）。"""
    if _capfull_narrowed(spec) or round_capfull is None or not eng or eng in round_capfull or not getattr(pchk, "capfull", ""):
        return
    permanent = bool(pchk.permanent) if hasattr(pchk, "permanent") else False
    round_capfull[eng] = (pchk.capfull, permanent)


def _cached_placement(round_capfull, eng, spec=None):
    """同轮这家工人已经试出账号并发满：直接拿那次的结果，没有返回 None。收窄过候选的试放不用这份缓存。"""
    if _capfull_narrowed(spec):
        return None
    hit = round_capfull.get(eng) if round_capfull is not None and eng else None
    return _PlacementCheck(False, hit[0], None, permanent=hit[1]) if hit else None


def _permanent_reason_category(reason):
    """一条出局原因的永久类别（NEVER_WAITS 前缀或“缺 ”），不含容量/负载等动态数字。"""
    r = str(reason or "").strip()
    if not r:
        return ""
    for m in placing.NEVER_WAITS:
        if r.startswith(m):
            return m.strip()
    if r.startswith("缺 "):
        return "缺"
    return ""


def _permanent_reason(reason):
    """一条出局原因是不是等不来的：对照 placing.NEVER_WAITS 与缺工具 "缺 "。"""
    return bool(_permanent_reason_category(reason))


def _reason_segments(text):
    t = str(text or "")
    if "放不下：" in t:
        t = t.split("放不下：", 1)[1]
    return [p.strip() for p in re.split(r"[；;\n]", t) if p.strip()]


def _segment_permanent_category(part):
    cat = _permanent_reason_category(part)
    if cat:
        return cat
    m = re.match(r"^[^:：]{1,64}:(.*)$", part)
    if m:
        return _permanent_reason_category(m.group(1).strip())
    return ""


def _placement_failure_permanent(evaluations):
    """所有试过的场所都只剩永久出局原因（没授权/排除/停用/整台装不下/缺工具等）才算永久；混着暂时没空就还能等。"""
    evs = [ev for ev in (evaluations or []) if isinstance(ev, dict)]
    if not evs:
        return False
    for ev in evs:
        reasons = [str(r) for r in (ev.get("reasons") or []) if str(r).strip()]
        if not reasons or not all(_permanent_reason(r) for r in reasons):
            return False
    return True


def _permanent_blocker(text):
    """留队原因是不是全是永久放不下（配置/资源不可能）：每段原因都得是 NEVER_WAITS 前缀或缺工具；混着暂时没空就不算。"""
    t = str(text or "")
    if "放不下：" in t:
        t = t.split("放不下：", 1)[1]
    parts = [p.strip() for p in re.split(r"[；;\n]", t) if p.strip()]
    if not parts:
        return False
    if all(_segment_permanent_category(p) for p in parts):
        return True
    first = parts[0].split(None, 1)
    if len(first) == 2 and _segment_permanent_category(first[1].strip()):
        parts[0] = first[1].strip()
        return all(_segment_permanent_category(p) for p in parts)
    return False


def _permanent_categories(text):
    """留队原因里的永久原因类别（去重排序，不含动态数字），给永久等待的 stuck_key 用。"""
    cats = set()
    for part in _reason_segments(text):
        cat = _segment_permanent_category(part)
        if cat:
            cats.add(cat)
    return sorted(cats)


def placement_check(root, job, eng, spec, extra_leases=None, fair=False):
    """调同一个 place() 试放（不登记）。返回 (放得下, 放不下原因, 选中的位置)。
    fair 只有 --step 的试放传 True（前面有人在等同一处就当放不下，不空起一次 fac run）；老泵不看票，照老样子起 fac run 让它自己去排。"""
    try:
        only = (spec.get("place") or "").strip() or os.environ.get("FAC_HOST", "")
        r = placing.place(root, job, eng, spec["role"], effective_brief(root, spec), register=False, kind="worker",
                          only=only, local_only=os.environ.get("FAC_LOCAL_RUN") == "on",
                          engine_present=True, extra_leases=extra_leases, fair=fair)
    except Exception as e:
        return _PlacementCheck(False, "调度出错：{}".format(type(e).__name__), None)
    sel = r.get("selected")
    req = r.get("requirements") or {}
    if sel:
        return _PlacementCheck(True, "", {"name": sel.get("name", ""), "type": sel.get("type", ""), "conn": sel.get("conn", ""),
                                            "group": sel.get("group", ""), "cpu": req.get("cpu"), "mem": req.get("mem"),
                                            "need_warn": req.get("need_warn") or []})
    if req.get("ui_missing"):
        return _PlacementCheck(False, req["ui_missing"] + "。" + placing.UI_ASK, None)   # 验收任务书没二选一：不派，说清写哪一行
    parts = []
    for ev in r.get("evaluations") or []:
        why = "；".join(ev.get("reasons") or [])
        if why:
            parts.append("{}:{}".format(ev.get("name", "?"), why))
    why = "；".join(parts[:3]) or "各处都放不下"
    if req.get("need_warn"):
        why += "；" + "；".join(req["need_warn"])   # 认不出的需要行：放不下时也说出来，免得以为它已生效
    if req.get("ui"):
        why += "；" + placing.ui_hint(r)   # 要在网页上点的验收哪处都放不下：说清能做界面验收的有几处
    return _PlacementCheck(False, why, None, permanent=_placement_failure_permanent(r.get("evaluations") or []),
                           capfull=_cap_full_reasons(r.get("evaluations") or []))


def child_or_process_alive(info, children):
    pid = int(info.get("pid") or 0)
    p = children.get(pid)
    if p is not None:
        return p.poll() is None
    start = info.get("proc_start", "")
    if start:
        return placing.process_alive(pid, start)
    return False   # 没记下启动时间的旧条目无法防进程号复用，按不在跑收掉


def log_since(root, job, offset):
    path = os.path.join(pump_dir(root), job + ".log")
    try:
        with open(path, "rb") as f:
            f.seek(int(offset or 0))
            return f.read().decode("utf-8", "replace")
    except OSError:
        return ""


def compact(text, limit=500):
    return " ".join(placing.safe_text(text or "").split())[-limit:]


def launch_rc(root, job):
    """泵包的一层 bash 记下的 fac run 退出码；闸门退 2 和工人自己的 rc 要分开。"""
    txt = read_text(os.path.join(pump_dir(root), job + ".fac-rc")).strip()
    try:
        return int(txt)
    except (TypeError, ValueError):
        return None


def worker_ran(root, job, outcome, since=0):
    """这一轮工人真跑过吗：没被闸拦下（这次派起以后 fac 留了 blocked.txt），而且这一轮有自己的结果目录。
    没真跑的（闸挡下、没起来、用法错）不算“免费的做砸”，不记 free-failed。"""
    since = float(since or 0) - 1
    try:
        if os.path.getmtime(os.path.join(root, "_tmp", "factory", job, "blocked.txt")) >= since:
            return False
    except OSError:
        pass
    out = outcome.get("out") or ""
    try:
        return bool(out) and (os.path.getmtime(out) >= since or os.path.getmtime(os.path.join(out, "rc")) >= since)
    except OSError:
        return False


def gate_excerpt(text):
    """闸门拦下和任务书/工作树用法错都不是环境失败。返回泵日志里的原话。"""
    markers = ("目标还没说清", "方案审", "复审闸", "没有这个角色", "没有这家工人", "任务书不存在", "没有这个工作树", "没有验收", "闸门")
    lines = [x.strip() for x in (text or "").splitlines() if x.strip()]
    for i, line in enumerate(lines):
        if any(m in line for m in markers):
            return compact("\n".join(lines[i:i + 5]))
    return ""


def gate_words(root, job, fallback, since=0):
    """闸门拦下怎么叫醒（fac run 退 2，或者没跑起来、泵日志里有闸的原话）：返回 (原因, 要做什么)。
    叫醒的第一句是停住的原因，日志路径放最后。原话取 fac 拦下时留下的 _tmp/factory/<活名>/blocked.txt（第一行闸名，其余是拦下时说的话，
    要这次派起以后写的），取不到退回 fallback（泵日志的末尾）。任务书头部能放行的那几道闸（BYPASS_GATES）不再叫人带环境变量，
    直接给出该加的那一行；任务书正文里写了“绕过：”的，说它为什么不算。"""
    log = os.path.relpath(os.path.join(pump_dir(root), job + ".log"), root)
    said = []
    try:
        if os.path.getmtime(os.path.join(root, "_tmp", "factory", job, "blocked.txt")) >= float(since or 0) - 1:
            said = [x.strip() for x in read_text(os.path.join(root, "_tmp", "factory", job, "blocked.txt")).splitlines() if x.strip()]
    except OSError:
        said = []
    gate = said[0] if said else ""
    said = said[1:]
    todo = ["{} 没跑起来".format(job)]
    if gate in BYPASS_GATES:
        said = [x for x in said if not x.startswith("确要")]   # “带上 FAC_X=理由”那句是写给命令行派的，队列这条路带不了，换成下面这行
        todo.append("确要照这份干：在 .factory/queue/{}/brief.md 头部（角色、引擎那几行里，空行和标题以前）加一行“绕过：{} <理由>”，再起泵".format(job, gate))
        queued = os.path.join(queue_dir(root), job, "brief.md")
        if os.path.isfile(queued):
            outside = parse_brief(queued).get("bypass_outside") or []
            if outside:
                todo.append("任务书第 {} 行有“绕过：”，但不在头部，不算：要和角色、引擎那几行放在一起，写在空行和标题以前".format("、".join(str(x) for x in outside)))
    else:
        todo.append("按这句改好，再起泵")
    todo.append("日志：{}".format(log))
    return " ".join(said) or fallback or "fac run 退出 2", "。".join(todo)


def dedupe_successful_requeue(root, st, job, info):
    """同名同内容在跑时又入队，只算一次；内容改过才当成新的返工。"""
    q = scan_queue(root).get(job)
    if q and brief_hash(read_text(q["brief"])) == info.get("brief_hash"):
        dequeue(root, job)
        print("收：{} 的同名同内容重复入队已去掉，只派一次".format(job), flush=True)


def placement_waited_out(outcome, log):
    """fac run 竞争输了排队到点：这是等位，不是环境失败。"""
    out = outcome.get("out") or ""
    if not out:
        return False
    placement = read_text(os.path.join(out, "placement.err"))
    if "排队超过" in placement:
        return True
    return outcome.get("rc") == 75 and "排队超过" in log and not os.path.exists(os.path.join(out, "stdout.txt"))


def stale_judge_result(root, st, thing, info):
    """返工作者已排队/在这条评审之后开工或交活：这条结果是上一轮的，不能进新一轮。"""
    queued_brief = os.path.join(queue_dir(root), thing, "brief.md")
    if os.path.isfile(queued_brief) and parse_brief(queued_brief).get("role") == "作者":
        return True
    try:
        judge_started = float(info.get("started", 0))
    except (TypeError, ValueError):
        judge_started = 0.0
    for other, other_info in (st.get("inflight") or {}).items():
        if other_info.get("role") != "作者" or thing_of(other) != thing:
            continue
        try:
            if float(other_info.get("started", 0)) > judge_started:
                return True
        except (TypeError, ValueError):
            return True
    done = max(st.get("author_done", {}).get(thing, 0) or 0, st.get("judge_cutoff", {}).get(thing, 0) or 0)
    if not done:
        return False
    base = info.get("author_done_at_start")
    if base is None:
        base = info.get("started", 0)
    try:
        return float(base) < float(done)
    except (TypeError, ValueError):
        return True


def remember_engine_fault(st, job, eng, fault):
    """这件活这一家已经倒过：同一件不再派回这家（按家算），并把原话留给“没有别家”的那句叫醒。"""
    fam = places.family(eng)
    row = {"family": fam, "engine": eng, "kind": fault.get("kind", ""), "detail": compact(fault.get("detail", ""), 120), "t": time.time()}
    st.setdefault("engine_bad", {}).setdefault(job, {})[fam] = row
    rows = [x for x in (st.setdefault("engine_faults", {}).setdefault(job, []) or []) if isinstance(x, dict) and x.get("family") != fam]
    rows.append(dict(row))
    st["engine_faults"][job] = rows[-12:]
    return row


def fault_tried_text(st, job):
    rows = st.get("engine_faults", {}).get(job) or []
    parts = []
    for x in rows:
        detail = compact(x.get("detail", ""), 60)
        parts.append("{}（{}{}）".format(x.get("family") or x.get("engine") or "？", x.get("kind") or "故障", "：{}".format(detail) if detail else ""))
    return "、".join(parts)


def finish_fault_trial(family, job, ok):
    """歇够后只放一件试：这件成了清账；没判成工人毛病的失败也放开试用位（不占新一次故障）。"""
    if not enginefault.trial_active(family) and not enginefault.needs_trial(family):
        return
    if ok:
        enginefault.record_success(family, job)
    else:
        enginefault.release_trial(family, job)


def defer_wake(st, reason, action, job=""):
    """这一轮派完再说的事。老泵的叫醒一抛就退出；登录失效该叫人，但这件先得换好别家。"""
    st.setdefault("deferred_wake", []).append({"reason": reason, "action": action, "job": job})


def flush_deferred_wakes(root, st, step_mode):
    """压到这一轮派完再说的事。要人处理的（登录失效）：老泵照旧一抛就退出。普通通知（换工人，判法在 wakes.is_notice 一处）：
    --step 写进叫醒账；老泵只往日志打一行、接着跑（抛了泵就停在派活这一步，后面的活没人收）。"""
    rows = st.pop("deferred_wake", []) or []
    for x in rows:
        reason, action, job = x.get("reason", ""), x.get("action", ""), x.get("job", "")
        if step_mode:
            append_event(root, st, job, reason, action)
        elif wakes.is_notice({"job": job, "reason": reason, "action": action}):
            print("{}：{}".format(placing.safe_text(reason), placing.safe_text(action)), flush=True)
        else:
            emit(root, st, reason, action, job=job, level="notify")


def handle_engine_fault(root, st, job, info, outcome, fault, step_mode):
    """工人的毛病：这一件排除这家马上回队换工人；够不够冷却由 enginefault 的全机账定。返回 True 表示已经收完。"""
    eng = info.get("engine", "")
    fam = places.family(eng)
    row = remember_engine_fault(st, job, eng, fault)
    rec = enginefault.record_failure(fam, eng, job, row["kind"], row["detail"])
    st.setdefault("env_retries", {}).pop(job, None)   # 工人的毛病不占“换场所重试一次”
    requeue_job(root, job)
    print("收：{} {}（{}），排除 {} 这家，任务书已回队换工人".format(job, row["kind"], row["detail"] or "原因没写清", fam), flush=True)
    if rec.get("cooled"):
        print("工人冷却：{} 这家先歇到 {}（{}）".format(fam, enginefault.cooling_clock(rec.get("until") or time.time()), row["kind"]), flush=True)
    if rec.get("login_notify"):
        defer_wake(st, "登录失效", "{} 的 {} 登录失效（{}）；这件已排除这家回队，能换别家会自动换。只有人能重新登录 {}，登好后这家歇够会先放一件试".format(
            job, eng, row["detail"] or "上游回 401/403", fam), job=job)
    return True


def pump_owned(root, job, info):
    """从占用账收进来的活是不是泵起的。泵起的会写自己的日志和 .fac-rc；主会话自己 fac run 的不写，旧文件也比这次开工早。
    主会话派的它自己收得到结果，泵接过来会重派它刚停掉的活。"""
    if not info.get("recovered"):
        return True
    for ext in (".fac-rc", ".log"):
        try:
            if os.path.getmtime(os.path.join(pump_dir(root), job + ext)) >= float(info.get("started", 0) or 0) - 1:
                return True
        except (OSError, TypeError, ValueError):
            pass
    return False


WRAPUP_S = 600   # 工人的退出码写下这么久、起它的进程还没退：收尾卡住了


def wrapup_stuck(root, st, job):
    """活干完了，收尾（拉回、清理、备份）卡住不退：结果先不收，但得让主会话知道。一轮只说一次。"""
    info = st["inflight"][job]
    if info.get("wrapup_said") or not pump_owned(root, job, info):
        return
    if placing.quota_waiting(root, job, info.get("engine", "")):
        return   # 额度用完在等恢复：上一段的退出码留着，人没走，到点自己接着跑
    out = os.path.join(root, "_tmp", "factory", job, "out-" + str(info.get("engine", "")))
    done = placing.worker_done_at(out, info.get("started", 0))
    secs = time.time() - done if done else 0
    if secs > float(os.environ.get("FAC_PUMP_WRAPUP_S", WRAPUP_S)):
        info["wrapup_said"] = True
        append_event(root, st, job, "收尾卡住", "{} 的工人 {} 分钟前就干完了，收尾一直没完：报告先看 {}；要放掉就停掉进程 {}".format(job, int(secs / 60), out, info.get("pid") or "（没记下）"))


# ── 检查这一段全归工厂：作者交活，泵自己排审查、验收（改了界面加走查）、CI，几道都有结果只叫一次 ──


def proj_config(root, key):
    """项目 .factory/config 里的键（每行 KEY=VALUE，# 开头不算）；命令行带来的优先。"""
    v = (os.environ.get(key) or "").strip()
    if v:
        return v
    for line in read_text(os.path.join(root, ".factory", "config")).splitlines():
        s = line.strip()
        if s.startswith("#") or "=" not in s:
            continue
        k, _, val = s.partition("=")
        if k.strip() == key:
            return val.strip()
    return ""


def author_tree(root, thing):
    """作者干活的那棵树：返工这类改了名的活（foo-r3）任务书头部写了 工作树：_tmp/wt-foo，就用它；
    没写、目录没了、指到仓库外（../ 或软链接逃出去）都回 _tmp/wt-<thing>。读的顺序：_tmp/factory/<thing>/brief.run.md、
    _tmp/factory/<thing>/brief.md、.factory/queue/<thing>/brief.md。读不到、解析出错一律按没写。"""
    default = os.path.join(root, "_tmp", "wt-" + thing)
    declared = ""
    for p in (os.path.join(root, "_tmp", "factory", thing, "brief.run.md"), os.path.join(root, "_tmp", "factory", thing, "brief.md"),
              os.path.join(root, ".factory", "queue", thing, "brief.md")):
        try:
            if not os.path.isfile(p):
                continue
            for line in read_text(p).splitlines():   # 只认头部：碰到空行或 # 标题就停，正文里说事的“工作树：…”不算
                if not line.strip() or line.lstrip().startswith("#"):
                    break
                if line.startswith("工作树："):
                    declared = line[len("工作树："):].strip()
                    break
            if declared:
                break
        except (OSError, ValueError):
            break
    if not declared:
        return default
    try:
        real_root = os.path.realpath(root)
        real = os.path.realpath(os.path.join(root, declared))
        rel = os.path.relpath(real, real_root)
        if rel == os.curdir or rel.startswith(".." + os.sep) or rel == ".." or os.path.isabs(rel):
            return default   # 指到仓库外或就是仓库根本身：不认
        if not os.path.isdir(real):
            return default
        return os.path.join(root, rel)
    except (OSError, ValueError):
        return default


def forge_of(root):
    f = proj_config(root, "FAC_FORGE")
    if f:
        return f
    return "github" if "github.com" in origin_host(root) else "custom"


def has_ci(root, wt):
    """项目有没有 CI：配了 FAC_CHECK（没接 GitHub 的项目在全新检出里跑它），或者接了 GitHub 而且提交里有工作流、或配了 FAC_CI_WORKFLOW。"""
    if proj_config(root, "FAC_CHECK"):
        return True
    if forge_of(root) != "github":
        return False
    if proj_config(root, "FAC_CI_WORKFLOW"):
        return True
    try:
        return any(x.endswith((".yml", ".yaml")) for x in os.listdir(os.path.join(wt, ".github", "workflows")))
    except OSError:
        return False


def ci_prefix(root):
    """临时检查分支的前缀：项目 .factory/config 的 FAC_CI_PREFIX，缺省 fac-check/；没写尾斜杠补一个。"""
    p = proj_config(root, "FAC_CI_PREFIX") or CI_CHECK_PREFIX
    p = p.strip()
    if not p:
        p = CI_CHECK_PREFIX
    if not p.endswith("/"):
        p += "/"
    return p


def auto_ci_why(root, wt):
    """要不要自动跑 CI 那道：返回 (要不要, 为什么跳过)。项目写了 FAC_AUTO_CI=off 一律不跑；
    项目合并本来就要 CI（.factory/land 或 FAC_CHECK 用到 CI，或者接了 GitHub 有工作流/FAC_CI_WORKFLOW）才跑，别给没要 CI 的私有仓库白花分钟数。"""
    off = proj_config(root, "FAC_AUTO_CI").strip().lower()
    if off in ("off", "0", "no", "false"):
        return False, "项目 .factory/config 写了 FAC_AUTO_CI={}，不跑 CI".format(off)
    land = os.path.isfile(os.path.join(root, ".factory", "land"))
    check = bool(proj_config(root, "FAC_CHECK"))
    github = forge_of(root) == "github"
    wf = bool(proj_config(root, "FAC_CI_WORKFLOW"))
    wfs = False
    if github:
        try:
            wfs = any(x.endswith((".yml", ".yaml")) for x in os.listdir(os.path.join(wt, ".github", "workflows")))
        except OSError:
            wfs = False
    if not (land or check or (github and (wf or wfs))):
        return False, "项目合并不用 CI：没有 .factory/land、没配 FAC_CHECK，也没有 GitHub 工作流"
    if not has_ci(root, wt):
        return False, "项目没有 CI：没接 GitHub、没有工作流、也没配 FAC_CHECK"
    return True, ""


def author_of(root, st, thing, job=""):
    """这件活的作者是哪家：派工账记的引擎名；主控自己改的写“主会话”。验收、审查的头部“改动作者”要用。"""
    eng = (st.get("author_engine") or {}).get(thing) or find_author_engine(root, thing, st)
    if not eng and job:
        info = (st.get("inflight") or {}).get(job) or {}
        eng = info.get("engine", "")
    return eng or "主会话"


def step_of(job):
    """这道检查是哪一步：审查、验收、走查；CI 那道是 ci。"""
    for step, suf in SUFFIX_OF.items():
        if job.endswith(suf):
            return "ci" if step == "CI" else step
    return "验收" if job.endswith("-accept") else ("审查" if job.endswith("-review") else "")


def owner_of(job):
    """这件活属于哪件事：连 CI 那道（<活>-ci）一起算。"""
    return job[:-len(SUFFIX_OF["CI"])] if job.endswith(SUFFIX_OF["CI"]) else thing_of(job)


def head_value(text, key):
    m = re.search(r"(?m)^{}：(.*)$".format(key), text)
    return m.group(1).strip() if m else ""


def map_lines(root, files, limit=30):
    """功能地图（.agents/skills/*/features/*.md）里和改动文件碰到的行：改动路径里的词出现在这一行，或者和地图文件同名。"""
    words = set()
    for f in files:
        words.update(p.lower() for p in re.split(r"[^0-9A-Za-z\u4e00-\u9fff]+", f) if len(p) >= 3 and not p.isdigit())
    out = []
    for p in sorted(glob.glob(os.path.join(root, ".agents", "skills", "*", "features", "*.md"))):
        same = os.path.splitext(os.path.basename(p))[0].lower() in words
        for no, line in enumerate(read_text(p).splitlines(), 1):
            low = line.lower()
            if line.strip() and (same and line.startswith("#") or any(w in low for w in words)):
                out.append("{}:{} {}".format(os.path.relpath(p, root), no, line.strip()[:120]))
                if len(out) >= limit:
                    return out
    return out


def branch_key(wt, fallback=""):
    """工作树现在这条分支的键：和 scripts/fac 的 brkey 同一写法（斜线换减号；游离 HEAD 用 fallback）。"""
    try:
        p = subprocess.run(["git", "-C", wt, "symbolic-ref", "-q", "--short", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        p = None
    b = p.stdout.decode("utf-8", "replace").strip() if p is not None and p.returncode == 0 else (fallback or "detached")
    return b.replace("/", "-")


def _commit_in_base(root, base, commit):
    """这个提交的内容是不是已经在 origin/<base> 里（fac 的 inbase：merge-tree 写出的树和主线树一字不差）。"""
    ref = "origin/" + base
    try:
        p = subprocess.run(["git", "-C", root, "merge-tree", "--write-tree", ref, commit], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        q = subprocess.run(["git", "-C", root, "rev-parse", ref + "^{tree}"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return False
    if p.returncode != 0 or q.returncode != 0:
        return False
    return p.stdout.strip() == q.stdout.strip()


def _branch_born(wt, base):
    """这条分支最早一个提交的作者时间（UTC ISO），和 fac 的 born 同一口径；取不到返回空串。"""
    try:
        p = subprocess.run(["git", "-C", wt, "log", "--reverse", "--format=%at", "origin/{}..HEAD".format(base)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    if p.returncode != 0:
        return ""
    rows = [x.strip() for x in p.stdout.decode("utf-8", "replace").splitlines() if x.strip()]
    if not rows:
        return ""
    try:
        ts = int(rows[0])
    except ValueError:
        return ""
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts))


def effective_reviews(root, key, wt, base):
    """这条分支在 _tmp/factory/reviews.tsv 里的有效审轮数，和 scripts/fac 的 reviews 同一口径：
    只算这一代（已经进了主线的、上次说范围变了以前的、land 过以前的旧记录都不算；老五列记录按分支最早提交时间卡）。"""
    fd = os.path.join(root, "_tmp", "factory")
    rows = []
    for line in read_text(os.path.join(fd, "reviews.tsv")).splitlines():
        parts = line.split("\t")
        if parts and parts[0] == key:
            rows.append(parts)
    if not rows:
        return 0
    scope_cut = 0
    for line in read_text(os.path.join(fd, "scope.tsv")).splitlines():
        parts = line.split("\t")
        if parts and parts[0] == key and len(parts) >= 6:
            try:
                scope_cut = int(parts[5])
            except (TypeError, ValueError):
                pass
    landed_at = ""
    for line in read_text(os.path.join(fd, "landed.tsv")).splitlines():
        parts = line.split("\t")
        if len(parts) >= 3 and parts[2] == key:
            landed_at = parts[0]
    born = _branch_born(wt, base)
    times, commits, cut = [], [], 0
    for i, parts in enumerate(rows, 1):
        t = parts[1] if len(parts) > 1 else ""
        c = parts[5] if len(parts) > 5 else ""
        times.append(t)
        commits.append(c)
        if c and c != "?" and _commit_in_base(root, base, c):
            cut = i
    if scope_cut > cut:
        cut = scope_cut
    n = 0
    for j in range(cut, len(rows)):
        t, c = times[j], commits[j]
        if landed_at and not (t > landed_at):
            continue
        if not c and born and t < born:
            continue
        n += 1
    return n


def review_over_limit(root, wt, job):
    """这一轮的审查会不会撞上复审闸：非主线分支、FAC_NEW_SCOPE/FAC_EXTRA_REVIEW 没设、有效审轮数已到 FAC_MAX_REVIEWS。"""
    base = (proj_config(root, "FAC_BASE") or "").strip() or "main"
    key = branch_key(wt, job)
    if key == base.replace("/", "-"):
        return False
    if (os.environ.get("FAC_NEW_SCOPE") or "").strip() or (os.environ.get("FAC_EXTRA_REVIEW") or "").strip():
        return False
    raw = (proj_config(root, "FAC_MAX_REVIEWS") or "").strip() or "2"
    try:
        limit = int(raw)
    except ValueError:
        limit = 2
    return effective_reviews(root, key, wt, base) >= limit


def accept_incr_off(root):
    """FAC_INCR_ACCEPT=off（或 0/no/false）时验收退回原全量文案；缺省 auto。"""
    return impact.off_like(impact.setting(root, "FAC_INCR_ACCEPT", "auto"))


ACCEPT_MIN_TMO = 45   # 自动生成的单件验收任务书时限保底（分钟），FAC_ACCEPT_MIN_TMO 可改，最长 180


def accept_min_tmo(root):
    """自动生成的验收任务书最少给几分钟：项目 .factory/config 或环境变量 FAC_ACCEPT_MIN_TMO（缺省 45），
    写坏或负数按缺省；0 表示保底上限取 0（回到作者时限本身），上限遵守全局 180 分钟。"""
    raw = (proj_config(root, "FAC_ACCEPT_MIN_TMO") or "").strip()
    try:
        v = int(raw) if raw else ACCEPT_MIN_TMO
    except ValueError:
        v = ACCEPT_MIN_TMO
    if v < 0:
        v = ACCEPT_MIN_TMO
    return min(v, 180)


def accept_round_no(st, thing):
    """这件活现在是第几轮（从 1 起）：rounds 记的是已经判没过的轮数，加一就是这一轮。"""
    try:
        rounds = int((st.get("rounds") or {}).get(thing, 0) or 0)
    except (TypeError, ValueError):
        rounds = 0
    return max(1, rounds + 1)


def accept_focus(root, wt, round_no):
    """这一轮验收按什么范围生成：首轮/第 2 轮按影响面增量聚焦；第 3 轮起、影响面全量、开关 off 回到全量。"""
    plan = {"mode": "full", "reason": "", "features": [], "most_likely_to_break": [], "tests": [], "changed_files": []}
    if accept_incr_off(root):
        return {"mode": "full", "reason": "FAC_INCR_ACCEPT=off，退回原全量验收文案", "original": False, "plan": plan, "round": round_no}
    try:
        plan = impact.compute_plan(root, wt, switch_key="FAC_INCR_ACCEPT")
    except Exception as e:
        plan = {"mode": "full", "reason": "影响面算不出来（{}），全量".format(compact(str(e), 160)), "features": [], "most_likely_to_break": [],
                "tests": [], "changed_files": []}
    if round_no >= 3:
        return {"mode": "full", "reason": "第 3 轮及以上返工（第 {} 轮），自动扩大为完整单件全量验收，防局部修补漏回归".format(round_no),
                "original": False, "plan": plan, "round": round_no}
    if plan.get("mode") != "incremental":
        return {"mode": "full", "reason": "影响面为全量（{}），自动扩大为完整单件全量验收，防局部修补漏回归".format(plan.get("reason") or "全量"),
                "original": False, "plan": plan, "round": round_no}
    return {"mode": "incremental", "reason": plan.get("reason") or "", "original": False, "plan": plan, "round": round_no}


def prev_failed_items(plan):
    """上一张检查表里失败/阻断的项（审查、验收等各道），给第 2 轮返工验收聚焦用。"""
    rows = []
    if not isinstance(plan, dict):
        return rows
    steps = plan.get("steps") if isinstance(plan.get("steps"), dict) else {}
    for step in CHECK_STEPS:
        x = steps.get(step) or {}
        if not isinstance(x, dict):
            continue
        if x.get("status") not in ("FAIL", "BLOCKED") and not x.get("block"):
            continue
        for f in x.get("findings") or []:
            if not isinstance(f, dict):
                continue
            txt = "[{}] {}：{}".format(f.get("severity") or "", f.get("where") or "", f.get("what") or "")
            if f.get("expect"):
                txt += "；应该：{}".format(f.get("expect"))
            txt = "{} {}".format(step, compact(txt, 300)).strip()
            if txt and txt not in rows:
                rows.append(txt)
        for p in x.get("problems") or []:
            txt = "{} {}".format(step, compact(str(p), 300)).strip()
            if txt and txt not in rows:
                rows.append(txt)
        if not x.get("findings") and not x.get("problems") and x.get("why"):
            txt = "{} {}".format(step, compact(str(x.get("why")), 300)).strip()
            if txt and txt not in rows:
                rows.append(txt)
        if len(rows) >= 30:
            break
    return rows[:30]


def adjacent_regression_hint(plan, files):
    """增量验收里那 1 条相邻回归路径提示：有命中功能地图条目就沿它相邻路径，否则按受影响测试/改动文件给一条。"""
    feats = [str(x).strip() for x in (plan or {}).get("features") or [] if str(x).strip()]
    tests = [str(x).strip() for x in (plan or {}).get("tests") or [] if str(x).strip()]
    if feats:
        return "沿命中功能地图条目 {} 的相邻条目/主流程再走一遍（1 条）".format(feats[0])
    if tests:
        return "在受影响测试节 {} 对应的功能入口做一次相邻回归（1 条）".format(tests[0])
    if files:
        return "沿改动文件 {} 的相邻入口/同目录主流程做一次回归（1 条）".format(files[0])
    return "沿原任务书主流程最常用的一条相邻路径做一次回归（1 条）"


def accept_sha(root, thing, info=None):
    """单件验收对应的那个提交（作者工作树 HEAD；没有工作树就退回验收信息里记的工作树）。"""
    wt = author_tree(root, thing)
    if not os.path.isdir(wt):
        wt = (info or {}).get("worktree") or ""
    if not wt:
        return ""
    try:
        p = subprocess.run(["git", "-C", wt, "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return p.stdout.decode("utf-8", "replace").strip() if p.returncode == 0 else ""


def record_accept_metric(root, st, thing, job, info, status, plan=None):
    """收完一件单件验收后往 _tmp/factory/metrics-incremental.jsonl 追加一条 kind=accept（job、sha、mode、round、wall_s、result）。"""
    plan = plan if isinstance(plan, dict) else {}
    try:
        started = float((info or {}).get("started", 0) or 0)
    except (TypeError, ValueError):
        started = 0.0
    wall_s = round(max(0.0, time.time() - started), 3) if started else 0
    mode = plan.get("accept_mode") or "full"
    try:
        rnd = int(plan.get("accept_round") or accept_round_no(st, thing))
    except (TypeError, ValueError):
        rnd = accept_round_no(st, thing)
    row = {"kind": "accept", "job": job, "sha": accept_sha(root, thing, info), "mode": mode if mode in ("incremental", "full") else "full",
           "round": rnd, "wall_s": wall_s, "result": status}
    row["est_saved_s"] = est_saved_s(root, row["mode"], wall_s)
    try:
        record_incr_metric(root, row)
    except Exception as e:
        print("收：{} 验收指标账没记上：{}".format(job, compact(str(e), 160)), flush=True)
    return row


AUTHOR_SUMMARY_MAX = 1200   # 内嵌进审查/验收任务书的作者交付摘要上限（字符）


def _redact_author_text(text):
    """作者报告/结果表里抄给人看的摘录：先走 safe_text 去控制字符，再抹掉像密钥的片段。"""
    s = placing.safe_text(text)
    pats = []
    try:
        import leak
        pats = [pat for name, pat in leak.PATTERNS if name == "密钥"]
    except Exception:
        pass
    if not pats:
        pats = [r"github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{16,}|npm_[A-Za-z0-9]{20,}|(AKIA|ASIA)[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30,}|xox[abpr]-[0-9A-Za-z-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----",
                r"(?i)\b(password|passwd|secret|token|api[_-]?key)\b\s*[:=]\s*\S{6,}"]
    for pat in pats:
        s = re.sub(pat, "[已脱敏]", s)
    s = re.sub(r"\bsk-[A-Za-z0-9_-]{6,}", "[已脱敏]", s)
    s = re.sub(r"\bgh[pousr]_[A-Za-z0-9]{10,}", "[已脱敏]", s)
    s = re.sub(r"\bgithub_pat_[A-Za-z0-9_]{10,}", "[已脱敏]", s)
    s = re.sub(r"(?i)(authorization\s*[:=]\s*|bearer\s+)[A-Za-z0-9._~+/=-]{6,}", r"\1[已脱敏]", s)
    s = re.sub(r"://[^/\s@:]+:[^/\s@]+@", "://[已脱敏]@", s)
    return s


def _criteria_section(text):
    """作者任务书里 ## 判据（## 完成判据 / ## 验收判据、带括号或说明后缀也认）那一节的原文行：完整保留，不按编号格式筛。"""
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    start = level = -1
    for i, line in enumerate(lines):
        m = CRITERIA_HEAD_RE.match(line.strip())
        if m:
            start, level = i, len(m.group(1))
            break
    if start < 0:
        return []
    sec = []
    for line in lines[start + 1:]:
        hm = re.match(r"^(#{1,6})\s+\S", line.strip())
        if hm and len(hm.group(1)) <= level:
            break
        sec.append(line.rstrip())
    while sec and not sec[0].strip():
        sec.pop(0)
    while sec and not sec[-1].strip():
        sec.pop()
    return sec


def _result_summary_text(res):
    """把作者输出目录里的 result.json 压成给人看的判定与摘要。"""
    bits = []
    status = res.get("status") if isinstance(res.get("status"), str) else ""
    source = res.get("source") if isinstance(res.get("source"), str) else ""
    head = "判定：{}".format(status or "（没写）")
    if source:
        head += "（来源：{}）".format(source)
    if res.get("valid") is False:
        head += "；有效：否"
    bits.append(head)
    why = res.get("why")
    if isinstance(why, str) and why.strip():
        bits.append("原因：" + compact(why, 240))
    notes = res.get("notes")
    if isinstance(notes, str) and notes.strip():
        bits.append("备注：" + compact(notes, 160))
    items = res.get("items")
    if isinstance(items, list) and items:
        rows = []
        for it in items:
            if not isinstance(it, dict):
                continue
            got = it.get("got") or it.get("where") or ""
            row = "{} {}".format(it.get("id") or "?", it.get("status") or "?")
            if str(got).strip():
                row += "（{}）".format(compact(str(got), 80))
            rows.append(row)
        if rows:
            bits.append("判据：" + "；".join(rows[:20]))
    findings = res.get("findings")
    if isinstance(findings, list) and findings:
        rows = []
        for f in findings:
            if not isinstance(f, dict):
                continue
            row = "{}（{}/{}）{}".format(f.get("id") or "?", f.get("severity") or "", f.get("category") or "",
                                           compact(str(f.get("what") or ""), 120))
            if f.get("where"):
                row += " @{}".format(compact(str(f.get("where")), 60))
            if f.get("expect"):
                row += " → 应该：{}".format(compact(str(f.get("expect")), 80))
            rows.append(row)
        if rows:
            bits.append("问题：" + "；".join(rows[:8]))
    errs = res.get("errors")
    if isinstance(errs, list) and errs:
        bits.append("表格错误：" + "；".join(compact(str(x), 100) for x in errs[:5]))
    return "\n".join(bits)


def _abs_out(root, p):
    if not p:
        return ""
    return p if os.path.isabs(p) else os.path.join(root, p)


def author_summary(root, out, wt):
    """作者工作树/输出目录里最新的有效摘要：优先 result.json 的判定与摘要，其次 stdout.txt 尾部去敏摘录；
    上限 AUTHOR_SUMMARY_MAX 字符，走 safe_text 并抹掉密钥。"""
    outd = _abs_out(root, out)
    dirs = []
    if outd:
        dirs.append(outd)
    if wt and os.path.isdir(wt):
        dirs.append(os.path.join(wt, "_tmp", "evidence"))
    results = []
    stdouts = []
    for d in dirs:
        rp = os.path.join(d, "result.json")
        if os.path.isfile(rp):
            data, err = forms.load_json_file(rp)
            if not err and isinstance(data, dict):
                try:
                    mt = os.path.getmtime(rp)
                except OSError:
                    mt = 0
                results.append((mt, rp, data))
        sp = os.path.join(d, "stdout.txt")
        if os.path.isfile(sp):
            try:
                mt = os.path.getmtime(sp)
            except OSError:
                mt = 0
            stdouts.append((mt, sp))
    if results:
        results.sort(key=lambda x: x[0], reverse=True)
        _mt, _path, data = results[0]
        text = "### 作者结果表（result.json）\n" + _result_summary_text(data)
        text = _redact_author_text(text)
        return text[:AUTHOR_SUMMARY_MAX]
    if stdouts:
        stdouts.sort(key=lambda x: x[0], reverse=True)
        _mt, path = stdouts[0]
        head = "### 作者报告（stdout.txt 尾部摘录）\n"
        budget = max(1, AUTHOR_SUMMARY_MAX - len(head))
        body = " ".join(_redact_author_text(read_text(path)).split())[-budget:]
        return (head + body)[:AUTHOR_SUMMARY_MAX]
    return "（没找到作者结果表 result.json 或 stdout.txt；请按下方判据和改动文件核对）"


def brief_task_summary(brief, limit=1200):
    """从作者任务书里只抽取 ## 起因 与 ## 要做（及其别名如 ## 要做（列全））两个小节正文，
    跳过围栏代码块外的无用空白，走 _redact_author_text 脱敏并截断至 <= limit 字符；
    作者任务书不含这两个小节时返回空串。"""
    if not brief:
        return ""
    text0 = brief.replace("\r\n", "\n").replace("\r", "\n")
    lines = text0.split("\n")
    n = len(lines)
    target_bases = ("起因", "要做")
    heads = []
    in_fence = False
    for idx, line in enumerate(lines):
        s = line.strip()
        if s.startswith("```"):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        m = re.match(r"^(#{1,6})\s+(.+?)\s*$", s)
        if not m:
            continue
        level = len(m.group(1))
        title = m.group(2)
        base = title.split("（")[0].split("(")[0].strip()
        if base in target_bases:
            heads.append((idx, level))
    parts = []
    for idx, level in heads:
        body = []
        fence = False
        for line in lines[idx + 1:]:
            s = line.strip()
            if fence:
                body.append(line)
                if s.startswith("```"):
                    fence = False
                continue
            if s.startswith("```"):
                fence = True
                body.append(line)
                continue
            hm = re.match(r"^(#{1,6})\s+\S", s)
            if hm and len(hm.group(1)) <= level:
                break
            body.append(line)
        while body and not body[0].strip():
            body.pop(0)
        while body and not body[-1].strip():
            body.pop()
        cleaned = []
        fence = False
        for l in body:
            s = l.strip()
            if s.startswith("```"):
                fence = not fence
                cleaned.append(l)
                continue
            if fence:
                cleaned.append(l)
            else:
                if s == "":
                    continue
                cleaned.append(l)
        if not cleaned:
            continue
        parts.append(lines[idx].strip() + "\n" + "\n".join(cleaned))
    out = "\n\n".join(parts)
    out = _redact_author_text(out)
    if len(out) > limit:
        out = out[:limit]
    return out


GOAL_TRACE_HEADING = "## 设计目标链路与术语表（来自 .factory/design/*/goal-trace.json）"


def goal_trace_context(root, wt="", ui=False):
    """把 .factory/design/*/goal-trace.json 的目标链路与术语表摘要拼到任务书正文末尾；
    无 goal-trace.json、坏文件、FAC_UI=no 或当前活不涉及界面且未接入界面设计时返回空串。"""
    if not root or proj_config(root, "FAC_UI").strip().lower() in UI_OFF_VALUES:
        return ""
    if not (ui or brief_context.uigate_design_active(root=root, wt=wt)):
        return ""
    try:
        summary = brief_context.goal_trace_summary(root=root, wt=wt)
    except Exception:
        return ""
    if not summary.strip():
        return ""
    return "\n\n" + GOAL_TRACE_HEADING + "\n" + summary


def _check_resource(step, ui=False):
    """自动生成的下游检查任务书按角色/界面给轻量默认资源档，不照抄作者任务书的重档。"""
    if step == "审查":
        return "cpu=0.5 mem=1"
    if step == "验收":
        return "cpu=1.5 mem=3" if ui else "cpu=1 mem=2"
    if step == "走查":
        return "cpu=1.5 mem=3"
    return "cpu=0.5 mem=1"


def gen_brief(root, thing, step, brief, files, wt, out, ui, author="", round_no=1, prev_failed=None, accept=None):
    """工厂生成的审查、验收、走查任务书：资源按角色给轻量档，时限照作者任务书；正文是作者任务书的判据、功能地图碰到的行、改动文件。
    和主控手写的任务书一样过得了 fac add / fac accept 的闸：需要：二选一、照样要能用的、改动作者、作者工作树都在。
    单件验收按影响面增量聚焦（首轮 / 第 2 轮返工）；第 3 轮起、影响面全量、FAC_INCR_ACCEPT=off 时回到完整单件全量验收。"""
    try:
        crits = forms.parse_criteria_text(brief)
    except ValueError:
        crits = []
    acc = accept
    if step == "验收" and acc is None:
        acc = accept_focus(root, wt, round_no)
    judge = step in ("验收", "走查")
    prio_val = head_value(brief, "优先").strip() if brief else ""
    if not re.match(r"^\d$", prio_val or ""):
        # 作者任务书没写 优先：时，只有正常开启流程模式才默认 8；FAC_FLOW=off 回旧做法，不凭空写
        prio_val = "8" if flow.enabled() else ""
    has_ui_files = ui_files_changed(files)
    auto_no_ui = (brief_needs_no_ui(brief) and not real_ui_files_changed(files)) or ui_off_by_config(root, brief)   # 作者写了 需要：无界面：没改真界面文件就透传，不因为碰了 .ts/.js 改成界面验收；项目写了 FAC_UI=no 的同理
    lines = ["角色：{}".format("验收" if step == "走查" else step), "作者工作树：" + os.path.relpath(wt, root),
             "改动作者：" + (author or "主会话"),
             "资源：" + _check_resource(step, ui)]
    if prio_val:
        lines.append("优先：" + prio_val)
    if judge:
        if step == "走查":
            need = "无界面" if auto_no_ui else "界面验收"
        else:
            need = "无界面" if (not (ui or has_ui_files) or auto_no_ui) else "界面验收"
        lines.append("需要：" + need)
    tmo_val = head_value(brief, "时限") or "30 分钟"
    if step == "验收":   # 作者任务书给得短（如 25 分钟）不能照抄：自动生成的多片自检验收兜底不少于 FAC_ACCEPT_MIN_TMO（缺省 45 分钟）
        auth_min = (brief_minutes(brief) if brief else None) or 30
        tmo_val = "{} 分钟".format(min(180, max(auth_min, accept_min_tmo(root))))
    lines += ["时限：" + tmo_val, "", "# {}：{}".format(step, thing),
              "验的是 {} 这一轮的改动，在 {} 上（分支 factory/{}）。作者报告在 {}。远程沙箱读不到主控机路径，以当前工作树与下方自动摘录为准，不要把主控机路径缺失当阻塞。作者自己交的 PASS 只说明可以送检，不抵这一道。".format(
                  thing, os.path.relpath(wt, root), thing, out or "（没有 out 目录）"), "", "## 判据"]
    crit_lines = _criteria_section(brief) if brief else []
    if crit_lines:
        lines += crit_lines
    else:
        lines += ["- {} [{}] {} → {}".format(c["id"], c["kind"], c["how"], c["expect"]) for c in crits] or [
            "- A1 [人看] 照作者任务书要做的事，在 {} 上逐条用一遍 → 任务书写的每条期望都看到了".format(os.path.relpath(wt, root))]
    _task_summary = brief_task_summary(brief) if brief else ""
    if _task_summary:
        lines += ["", "## 作者任务摘要（自动摘录，供远程沙箱直读）", _task_summary]
    if step in ("审查", "验收", "走查"):
        lines += ["", "## 作者交付摘要（自动摘录，供远程沙箱直读）", author_summary(root, out, wt)]
    incr_accept = bool(step == "验收" and acc and acc.get("mode") == "incremental")
    if incr_accept:
        ip = acc.get("plan") or {}
        if round_no >= 2:
            lines += ["", "## 增量验收范围（第 2 轮返工：聚焦上一轮失败/阻断项 ∪ 本轮新改动影响面；合批/发版仍跑全量走查）",
                      "本轮只验上一轮失败/阻断项 ∪ 本轮新改动影响面，其余无关地图行本轮单件跳过，合批/发版全量走查兜底。",
                      "", "### 上一轮失败/阻断项"]
            lines += ["- " + x for x in (prev_failed or [])] or ["- 上一轮没有留下结构化的失败/阻断项；按本轮影响面和原任务书判据复验"]
            lines += ["", "### 本轮新改动影响面（功能地图条目：规则命中 ∪ 作者 extra_features）"]
        else:
            lines += ["", "## 增量验收范围（仅单件首轮，合批/发版仍跑全量走查）",
                      "本轮只验下面列出的影响面、高风险点和 1 条相邻回归路径，减少盲跑无关长链路。其余无关地图行本轮单件跳过，合批/发版全量走查兜底。",
                      "", "### 影响面命中的功能地图条目（规则命中 ∪ 作者 extra_features）"]
        feats = [str(x).strip() for x in ip.get("features") or [] if str(x).strip()]
        lines += ["- " + x for x in feats] or ["- 本轮没有命中功能地图条目"]
        lines += ["", "### 作者标注的高风险点（most_likely_to_break）"]
        risks = [str(x).strip() for x in ip.get("most_likely_to_break") or [] if str(x).strip()]
        lines += ["- " + x for x in risks] or ["- 作者没有标注高风险点"]
        lines += ["", "### 相邻回归路径提示（1 条）", "- " + adjacent_regression_hint(ip, files)]
    elif step == "验收" and acc and not acc.get("original"):
        lines += ["", "## 验收范围（全量）",
                  "全量验收原因：{}".format(acc.get("reason") or "影响面为全量"),
                  "这是完整单件全量验收，防局部修补漏回归。"]
    excerpt = brief_context.prev_check_excerpt(fd=root, thing=thing, step=step, round_no=round_no)
    if excerpt:
        lines += ["", "## 上轮/同提交 findings 摘录", excerpt]
    if step in ("验收", "走查") and judge and need == "界面验收" and brief_context.uigate_design_active(root=root, wt=wt):
        lines += ["", "## 界面抓图交付要求",
                  "执行 `fac ui shots --list ui.json --out _tmp/evidence` 采集界面证据（`--list` 指定页面清单，`--out` 指定截图与量数输出目录）；交付 `_tmp/evidence/manifest.json`、`_tmp/evidence/measure.json` 与桌面（≥1280px）/移动（≤430px）双宽截图。"]
    maps = map_lines(root, files)
    lines += ["", "## 功能地图碰到的行"] + (["- " + x for x in maps] or ["- 这一轮的改动没碰到功能地图"])
    if incr_accept:
        lines += ["- 其余无关地图行本轮单件跳过，合批/发版全量走查兜底"]
    lines += ["", "## 改了哪些文件"] + (["- " + f for f in files] or ["- 没取到（按 origin/主线到 HEAD 的差）"])
    if judge:
        lines += ["", "## 照样要能用的", "没有收紧：作者没说要收紧什么。逐条对功能地图核，有收紧的写进问题里"]
    _gt = goal_trace_context(root=root, wt=wt, ui=bool(ui or has_ui_files or (judge and need == "界面验收")))
    if _gt:
        lines.append(_gt)
    return "\n".join(lines) + "\n"


def _proc_group_alive(pgid):
    """进程组里还有没有活着的成员（Linux 扫 /proc 时忽略已退出的僵尸；别的系统退回 killpg 0）。"""
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return False
    if os.path.isdir("/proc"):
        try:
            names = os.listdir("/proc")
        except OSError:
            return True
        for n in names:
            if not n.isdigit():
                continue
            try:
                with open("/proc/{}/stat".format(n), encoding="utf-8", errors="replace") as f:
                    text = f.read()
            except OSError:
                continue
            rest = text[text.rfind(")") + 2:].split()
            try:
                if len(rest) > 2 and int(rest[2]) == pgid and rest[0] not in ("Z", "X", "x"):
                    return True
            except ValueError:
                continue
        return False
    return True


def _stop_ci_group(pid, proc_start, wait_s=2.0):
    """旧提交的本地 CI（launch_ci 用 start_new_session 起的）连整棵进程树一起停：
    先按 PID+启动时间确认是本活那一支，再对整组发 SIGTERM，短等退出，没退再补 SIGKILL 并回收。"""
    try:
        pid = int(pid or 0)
    except (TypeError, ValueError):
        return False
    if pid <= 1 or pid == os.getpid():
        return False
    start = str(proc_start or "")
    if not start or not placing.process_alive(pid, start):
        return False
    try:
        pgid = os.getpgid(pid)
    except (ProcessLookupError, PermissionError, OSError):
        pgid = pid
    if pgid <= 1 or pgid == os.getpgrp():
        pgid = 0   # 不把泵自己这一组一起停掉

    def _reap():
        try:
            os.waitpid(pid, os.WNOHANG)
        except (ChildProcessError, OSError):
            pass

    def _alive():
        return _proc_group_alive(pgid) if pgid else placing.process_alive(pid, start)

    def _send(sig):
        if pgid:
            try:
                os.killpg(pgid, sig)
                return True
            except ProcessLookupError:
                return False
            except PermissionError:
                pass
            except OSError:
                pass
        try:
            os.kill(pid, sig)
            return True
        except (ProcessLookupError, PermissionError, OSError):
            return False

    if not _send(signal.SIGTERM):
        _reap()
        return False
    deadline = time.time() + wait_s
    while time.time() < deadline:
        _reap()
        if not _alive():
            return True
        time.sleep(0.05)
    _send(signal.SIGKILL)
    deadline = time.time() + 1.0
    while time.time() < deadline:
        _reap()
        if not _alive():
            return True
        time.sleep(0.05)
    _reap()
    return not _alive()


FORBIDDEN_TEMP_PREFIXES = ("_tmp/", ".factory/pump/", ".factory/queue/")


def _is_forbidden_temp_path(path):
    """明确属于工厂运行临时产物、不应进 Git 的路径：_tmp/、.factory/pump/、.factory/queue/。"""
    p = str(path or "").replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    if not p:
        return False
    if p in ("_tmp", ".factory/pump", ".factory/queue"):
        return True
    if p.startswith(FORBIDDEN_TEMP_PREFIXES):
        return True
    return "/_tmp/" in p or "/.factory/pump/" in p or "/.factory/queue/" in p


def dirty_temp_files(wt, base="origin/main"):
    """检出分支相对基线新增/修改的误追踪临时目录文件（只查 ACMR，放行纯删除 D 清理提交）。
    找不到 origin/<base>/<base> 时对齐 efficiency.measure_wt_diff 回退到 HEAD~1..HEAD；HEAD~1 也不存在时优雅返回 []。"""
    if not wt or not isinstance(wt, str) or not os.path.isdir(wt):
        return []
    base = (base or "origin/main").strip()
    cands = [base]
    if base.startswith("origin/"):
        cands.append(base[len("origin/"):])
    ref = ""
    for c in cands:
        try:
            vp = subprocess.run(["git", "-C", wt, "rev-parse", "--verify", "--quiet", c + "^{commit}"],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            return []
        if vp.returncode == 0:
            ref = c
            break
    specs = (ref + "...HEAD", ref + "..HEAD") if ref else ("HEAD~1..HEAD",)
    out_bytes = b""
    for spec in specs:
        try:
            p = subprocess.run(["git", "-C", wt, "-c", "core.quotePath=false", "diff", "--name-only", "--diff-filter=ACMR", "-z", spec],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=15, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            return []
        if p.returncode == 0:
            out_bytes = p.stdout or b""
            break
    files = [x for x in out_bytes.decode("utf-8", "replace").split("\0") if x]
    return sorted({f for f in files if _is_forbidden_temp_path(f)})


def _diff_size_gate_mode(root):
    val = proj_config(root, "FAC_DIFF_SIZE_GATE")
    return efficiency.diff_size_gate_mode({"FAC_DIFF_SIZE_GATE": val})


def _proj_positive_int(root, key, default_fn):
    raw = proj_config(root, key)
    if raw:
        try:
            n = int(raw)
            if n > 0:
                return n
        except ValueError:
            pass
    return default_fn()


def _measure_and_record_diff(root, st, thing, job, wt, role="作者", skip_zero=False):
    """量取工作树实改体量并记入 metrics-size.jsonl（带轮次 round）；量不出或跳过零改动返回 None。"""
    if not wt:
        return None
    base_name = os.environ.get("FAC_BASE") or proj_config(root, "FAC_BASE") or "main"
    size = efficiency.measure_wt_diff(wt, "origin/" + base_name)
    if size is None:
        return None
    files_n, ins, dels = size
    if skip_zero and files_n == 0 and ins == 0 and dels == 0:
        return None
    br = efficiency._wt_branch(wt) or ("factory/" + thing)
    round_no = accept_round_no(st, thing)
    max_lines = _proj_positive_int(root, "FAC_MAX_DIFF_LINES", efficiency.max_diff_lines)
    max_files = _proj_positive_int(root, "FAC_MAX_DIFF_FILES", efficiency.max_diff_files)
    return efficiency.record_diff_size(root, job, br, files_n, ins, dels, role=role,
                                       round_no=round_no, max_lines=max_lines, max_files=max_files)


def _auto_rework_rounds(raw):
    """FAC_AUTO_REWORK 解析：缺省 2 轮；0/off/false 关，1 允许 1 轮，2/on/true 允许 2 轮，>2 钳位 2，非法告警退回 2。"""
    return pump_rework.auto_rework_rounds(raw)


def _auto_rework_enabled(raw):
    """FAC_AUTO_REWORK 的开关（兼容旧调用）：能自动返工（>=1 轮）为真，0/off/false 为假；缺省 2 轮为真。"""
    return _auto_rework_rounds(raw) > 0


def _auto_rework_raw(root):
    """FAC_AUTO_REWORK 实际生效的原值：命令行带来的优先，没带或是空再读项目 .factory/config。"""
    raw = os.environ.get("FAC_AUTO_REWORK")
    if raw is None or raw == "":
        raw = proj_config(root, "FAC_AUTO_REWORK")
    return str(raw or "").strip()


def _auto_rework_is_round(mark, cur_hash):
    """本次作者提交是不是自动返工派出的那轮：只认任务书指纹和 st.auto_rework 里那份完全一致。
    指纹读不到时保守按是那轮（按 max_rounds 护栏限额）；指纹不同就是主控改过/新派的，名额可以重新给。"""
    if not isinstance(mark, dict):
        return bool(mark)
    want = str(mark.get("hash") or "")
    if not want or not cur_hash:
        return True
    return want == cur_hash


def plan_checks(root, st, thing, job, outcome, wt, diff_row=None, author_brief_hash=""):
    """作者交活，工厂接着排：审查、验收必有；改了界面的加走查；项目有 CI 的加 CI（没有的跳过并写明）。
    主控事先写好的（作者队列目录里的 review.md/accept.md/walk.md、已经排着的同名活）照用；缺的由作者任务书的判据、功能地图碰到的行、改动文件生成。"""
    wt = wt or author_tree(root, thing)
    brief = read_text(os.path.join(root, "_tmp", "factory", job, "brief.md"))
    try:
        files = forms.changed_files(wt, "origin/" + (os.environ.get("FAC_BASE", "main")))
    except Exception:
        files = []
    ui = ui_files_changed(files) or (placing.UI_LABEL in brief_need_words(brief))
    if brief_needs_no_ui(brief) and not real_ui_files_changed(files):
        ui = False   # 作者明说 需要：无界面、又没改真界面文件（改的是说不准的 .ts/.js 这类）：照作者说的，不加走查，验收也写 需要：无界面
    if ui and ui_off_by_config(root, brief):
        ui = False   # 纯命令行项目（FAC_UI=no/off/false/0）：改了 site/index.html 也不加走查，验收写 需要：无界面；作者任务书明写 需要：界面验收 的照作者（#6）
    author = author_of(root, st, thing, job)
    author_group = quota.collect_authors(root, thing=thing, wt=wt, extra="", st=st)
    if author and author != "主会话" and author not in author_group:
        author_group.append(author)
    check_authors = " ".join(author_group) if author_group else author
    auto_cfg = _auto_rework_raw(root)
    old_plan = (st.get("checks") or {}).get(thing)
    ci_job = thing + SUFFIX_OF["CI"]
    ci_path = os.path.join(root, "_tmp", "factory", ci_job, "ci.json")
    saved, _se = forms.load_json_file(ci_path)
    if isinstance(saved, dict) and saved.get("run_id"):
        ci_cancel(root, saved["run_id"])   # 新轮次覆盖旧 ci/ 跑次：旧远端 run 若还在跑，立刻取消释放并发槽
    inflight_ci = (st.get("inflight") or {}).get(ci_job)
    if isinstance(inflight_ci, dict):
        # 旧提交的本地 pump.py --ci 还在跑：先温和收尾（只认记下的 PID+启动时间，避开自己/PID≤1/别的活），
        # 再清掉 inflight 与旧 ci.json/fac-rc，新的提交才能立刻被 launch_ci 拉起。
        if inflight_ci.get("thing") in (None, "", thing):
            try:
                pid = int(inflight_ci.get("pid") or 0)
            except (TypeError, ValueError):
                pid = 0
            _stop_ci_group(pid, str(inflight_ci.get("proc_start") or ""))
        st["inflight"].pop(ci_job, None)
    for stale in (ci_path, os.path.join(pump_dir(root), ci_job + ".fac-rc")):
        try:
            os.unlink(stale)
        except OSError:
            pass
    round_no = accept_round_no(st, thing)
    prev_failed = prev_failed_items(old_plan)
    mark = (st.get("auto_rework") or {}).get(thing)
    auto_round = _auto_rework_is_round(mark, author_brief_hash)
    auto_max = _auto_rework_rounds(auto_cfg)
    mark_round = 0
    if auto_round and isinstance(mark, dict):
        try:
            mark_round = int(mark.get("round") or 0)
        except (TypeError, ValueError):
            mark_round = 0
    plan = {"steps": {}, "author_job": job, "author_out": outcome.get("out", ""), "author": author, "files": files[:200], "ui": ui, "said": False, "planned": time.time(),
            "auto": auto_max > 0 and (not auto_round or mark_round < auto_max),
            "auto_round": auto_round, "auto_cfg": auto_cfg, "auto_max_rounds": auto_max,   # auto_cfg：排检查时生效的原值，自动入队那行日志照它说
            "accept_round": round_no}
    st.setdefault("checks", {})[thing] = plan
    row = diff_row
    if row is None:
        try:
            row = _measure_and_record_diff(root, st, thing, job, wt, role="作者")
            if row is not None and row.get("oversized"):
                print(efficiency._oversize_warning(row), flush=True)
        except Exception:
            row = None   # 量体量失败、记账写不上都不阻断检查排队
    if row is not None:
        plan["diff_size"] = row
        if row.get("oversized") and _diff_size_gate_mode(root) == "block":
            plan["blocked_reason"] = "实改体量超标"
            st.get("checks", {}).pop(thing, None)
            print("收：{} 实改体量超标（{} 文件 / {} 行，阈值 files<={} lines<={}，FAC_DIFF_SIZE_GATE=block），已阻断派生审查与验收".format(
                job, row.get("files", 0), row.get("lines", 0), row.get("max_files", 0), row.get("max_lines", 0)), flush=True)
            return plan
    queued = scan_queue(root)
    accept = None
    for step in CHECK_STEPS:
        names = [thing + SUFFIX_OF[step]] + ({"审查": [thing + "-review"], "验收": [thing + "-accept"]}.get(step) or [])
        x = plan["steps"][step] = {"job": names[0], "status": "", "tries": 0, "source": ""}
        if step == "CI":
            want, why = auto_ci_why(root, wt)
            if not want:
                x.update({"status": "SKIP", "why": why})
            continue
        if step == "走查" and not ui:
            x.update({"status": "SKIP", "why": "这一轮没改界面"})
            continue
        if step == "验收":
            if accept is None:
                accept = accept_focus(root, wt, round_no)
            plan["accept_mode"] = accept.get("mode") or "full"
            plan["accept_reason"] = accept.get("reason") or ""
            plan["accept_round"] = round_no
            x["mode"] = plan["accept_mode"]
            x["round"] = round_no
        pre = next((n for n in names if n in queued), "")
        if pre:
            x.update({"job": pre, "source": "队列里已有的"})
            continue
        own = os.path.join(queue_dir(root), thing, PRE_WRITTEN[step])
        if os.path.isfile(own):
            text = read_text(own)
            if "角色：" not in text:
                text = "角色：{}\n".format(step) + text
            x["source"] = "主控写好的"
        else:
            if step == "审查" and review_over_limit(root, wt, job):
                x.update({"status": "SKIP", "why": "已审满上限，由独立验收复验上一轮阻断项"})
                continue
            text = gen_brief(root, thing, step, brief, files, wt, plan["author_out"], ui, check_authors,
                             round_no=round_no, prev_failed=prev_failed, accept=(accept if step == "验收" else None))
            x["source"] = "工厂生成"
        enqueue(root, names[0], text)
    return plan


def judge_failed(st, thing):
    """同一件事的审查、验收有没有已经判了没过的（判了阻断问题，或结论 FAIL）：返回那一道的名字，没有返回空串。
    CI 这道看它早停：那件活横竖要返工，CI 不再等结果、不再重跑红的（scripts/pump.py 的 ci_main、launch_ci、finalize_ci）。"""
    if not isinstance(st, dict):
        return ""
    plan = (st.get("checks") or {}).get(thing)
    steps = (plan.get("steps") if isinstance(plan, dict) else {}) or {}
    for step in JUDGE_ROLES:
        x = steps.get(step) or {}
        if isinstance(x, dict) and (x.get("status") == "FAIL" or x.get("block")):
            return step
    return ""


def ensure_plan(root, st, thing):
    """这件活的检查表：作者交活时排下的。没有的（作者活是主会话自己派的、或升级前交的）按现在看得见的几道补一张。"""
    plan = (st.get("checks") or {}).get(thing)
    if plan:
        return plan
    plan = {"steps": {}, "author_job": thing, "files": [], "said": False, "auto": False}
    st.setdefault("checks", {})[thing] = plan
    queued = scan_queue(root)
    for step in CHECK_STEPS[:3]:
        name = thing + SUFFIX_OF[step]
        if name in queued or os.path.isdir(os.path.join(root, "_tmp", "factory", name)):
            plan["steps"][step] = {"job": name, "status": "", "tries": 0, "source": "队列里已有的"}
    rp = os.path.join(root, "_tmp", "factory", thing + SUFFIX_OF["CI"], "out-ci", forms.RESULT_NAME)
    if os.path.isfile(rp):
        _rc, status = forms.result_status(rp)
        plan["steps"]["CI"] = {"job": thing + SUFFIX_OF["CI"], "status": status or "BLOCKED", "tries": 0, "out": os.path.dirname(rp)}
    return plan


PROBLEM_RE = re.compile(r"问题|没过|未过|不对|应该|建议|缺|错了|失败|不通过|阻断|失效|越界|应改", re.I)
PROBLEM_SEVERITY_RE = re.compile(
    r"^\s*(?:[-*+]\s+|\d+[.)、]\s*)?(?:[\[【]\s*(?:阻断|严重|中危|blocker|critical|high|major|medium|高|中)\s*[\]】])",
    re.I,
)
_PROSE_NEG_RE = re.compile(
    r"(?:非|无|零|不|没有|没|未|未见|0\s*个?)(?:任何|新增|明显|发现|存在|出现|见到|看到|见)*\s*$"
)


def _prose_line_is_problem(s):
    """散文报告里的一行算不算问题：显式严重度标签前缀直接算；关键词命中排除“无阻断/0 阻断/未见失效/无新增问题”这类否定说法。"""
    if PROBLEM_SEVERITY_RE.match(s):
        return True
    for m in PROBLEM_RE.finditer(s):
        prefix = s[max(0, m.start() - 12):m.start()]
        if not _PROSE_NEG_RE.search(prefix):
            return True
    return False


def prose_problems(out, limit=20):
    """结果表里没有结构化的问题时，从报告正文里挑写着问题的行（结论行、代码块和引用里的不算）。"""
    rows, fence = [], False
    for line in read_text(os.path.join(out or "", "stdout.txt")).splitlines():
        s = line.strip()
        if s.startswith(("```", "~~~")):
            fence = not fence
            continue
        if fence or not s or s.startswith(("结论", "轮次", "体检", ">")):
            continue
        if _prose_line_is_problem(s) and s not in rows:
            rows.append(s[:200])
        if len(rows) >= limit:
            break
    return rows


BLANK_RESCUE_MARK = "【收口兜底】原 stdout 为空，已保留本轮已落盘结论/笔记"


def blank_stdout_rescue(root, job, info, outcome):
    """审验收活时 stdout.txt 是 0 字节/纯空白：主控复核（forms.py）会把它判成“工人 stdout 为空”的笼统 BLOCKED，工人已经交的真实 FAIL/NOT_VERIFIED
    就被吞了（巡园 新25/新114）。先核同一轮 out 目录里已经落盘的结论，有就把一段兜底摘要写回 stdout.txt（返工单、主控看到的都是真结论），
    返回 {"status": "FAIL" 或 "", "first": 结论首行, "kind": 来源}；一样都没有返回 None，照旧按空输出 BLOCKED 拦（空活拦截不放宽）。
    只认这一轮：out 目录的 round 令牌要和这一轮发的一致，没有令牌的 verdict 不认。改判只往 FAIL 走（NOT_VERIFIED、结果表里有 FAIL 条目）：
    VERIFIED、只有 notes 的只留摘要不改判，放行照旧走 fac accept 的机核。"""
    out = outcome.get("out") or ""
    sp = os.path.join(out, "stdout.txt")
    if not out or not os.path.isfile(sp) or not forms.blank_stdout_file(sp):
        return None
    want = str(info.get("round") or "").strip()
    if not want or read_text(os.path.join(out, "round")).strip() != want:
        return None
    res, _err = forms.load_json_file(os.path.join(out, forms.RESULT_NAME))
    res = res if isinstance(res, dict) else {}
    status, kind, first = "", "", ""
    if res.get("source") == "form":
        errs = [e for e in (res.get("errors") or []) if isinstance(e, str)]
        items = [x for x in (res.get("items") or []) if isinstance(x, dict)]
        if res.get("status") in ("PASS", "FAIL") and res.get("valid") is True:
            status, kind = res["status"], "结果表"
        elif res.get("status") == "BLOCKED" and forms.has_blank_stdout_error(errs) \
                and all(forms.has_blank_stdout_error([e]) for e in errs) and any(x.get("status") == "FAIL" for x in items):
            status, kind = "FAIL", "结果表（被空输出盖成 BLOCKED，条目里有 FAIL）"   # 只因 stdout 为空被复核打回的表：条目里的 FAIL 是工人真交的
        if kind:
            first = "结论：{}".format(status or res.get("status"))
            if res.get("why"):
                first += "；" + compact(str(res["why"]), 200)
    cands = []
    rec = accept_record(root, job)
    if rec:
        cands.append(os.path.join(rec.get("evidence") or "", "verdict"))
    cands += [os.path.join(out, n) for n in ("verdict", "verdict.txt", "verdict.md", os.path.join("evidence", "verdict"))]
    verdict = ""
    for p in cands:
        if not p or os.path.islink(p) or not os.path.isfile(p):
            continue
        text = read_text(p)
        words = text.split()
        if words and words[0] in ("NOT_VERIFIED", "VERIFIED") and want in text:
            verdict = words[0]
            cands = [p]
            break
    notes = os.path.join(out, "notes.md")
    has_notes = os.path.isfile(notes) and not os.path.islink(notes) and bool(read_text(notes).strip())
    if not kind and not verdict and not has_notes:
        return None
    lines = [BLANK_RESCUE_MARK]
    if kind:
        lines.append(first)
    if verdict:
        lines.append("verdict：{}（带这一轮令牌）".format(verdict))
        if not kind:
            status = "FAIL" if verdict == "NOT_VERIFIED" else ""
            first = first or "结论：{}".format(verdict)
    if has_notes:
        lines.append("断之前记下的：{}（不算完整报告）".format(os.path.relpath(notes, root)))
    forms.atomic_write(sp, "\n".join(lines) + "\n")
    return {"status": status, "first": first or BLANK_RESCUE_MARK, "kind": kind or ("verdict" if verdict else "notes.md")}


def step_result(root, role, outcome, acc):
    """这一道的结论，只从 out 目录的 result.json 读（forms.py 一处认）。作者自己交的表不算：这里读的是审查、验收人自己的。
    PASS 往下走；FAIL 进合并结论；没写结论、证据没拉回、令牌不对、老式报告的“判不了”都是 ENV（自动重跑）；
    BLOCKED 只认工人用结果表明确交的（任务书矛盾、要决定、要登录、要花钱），马上叫人。"""
    out = outcome.get("out") or ""
    r = {"status": "", "why": "", "findings": [], "problems": [], "block": False, "evidence": "", "out": out}
    res = {}
    rp = os.path.join(out, forms.RESULT_NAME) if out else ""
    if rp:
        _rc, r["status"] = forms.result_status(rp)
        res, _err = forms.load_json_file(rp)
        if not isinstance(res, dict):
            res = {}
    source = res.get("source") or ""
    if res.get("why"):
        r["why"] = compact(str(res["why"]), 200)
    for f in res.get("findings") or []:
        if isinstance(f, dict) and f.get("what"):
            r["findings"].append(f)
            if f.get("severity") == "阻断":
                r["block"] = True   # 判了阻断问题：其余没开工的不再开工
    if not r["findings"]:
        r["problems"] = prose_problems(out)
    if role == "验收":
        if acc:
            r["evidence"] = acc["record"].get("evidence", "")
            detail = acc["file"].get("detail") or ""
            if detail and detail not in r["problems"]:
                r["problems"].insert(0, detail)
            if not r["status"]:
                if acc["mapped"] == "YES":
                    r["status"] = "PASS"
                elif acc["mapped"] == "NO":
                    r["status"] = "FAIL"
                else:
                    r["status"] = "ENV"
                    r["why"] = "判了 INCONCLUSIVE：{}".format(detail or "理由写在 verdict")
            elif r["status"] == "BLOCKED" and source != "form" and source != "factory":
                r["status"] = "ENV"   # 旧散文兜底的“判不了”：证据没拉回、没写结论、令牌不对，自动重跑
                r["why"] = "判了 INCONCLUSIVE：{}".format(detail or "没写出能认的结论")
            elif acc["mapped"] == "NO" and r["status"] not in ("FAIL", "BLOCKED"):
                r["status"] = "FAIL"
            if r["status"] == "PASS":
                try:
                    evn = int(acc["record"].get("evidence_n") or 0)
                except (TypeError, ValueError):
                    evn = 0
                if evn < 1:
                    r["status"] = "ENV"
                    r["why"] = "验收没交证据（证据 0 份），自动重跑"
        elif r["status"] == "BLOCKED" and source not in ("form", "factory"):
            r["status"] = "ENV"
            r["why"] = r["why"] or "验收收尾没写下能认的结论：证据没拉回，或没写出结论"
    if r["status"] == "BLOCKED" and source not in ("form", "factory"):
        r["status"] = "ENV"   # 老式报告里的“判不了”就是没写结论：重跑，不叫人
        if not r["why"] or "旧散文报告兜底" in r["why"]:
            r["why"] = "报告里没写能认的结论"
    elif not r["status"]:
        r["status"] = "ENV"
        r["why"] = r["why"] or "没交结果表，报告里也没写结论"
    if source == "form" and res.get("valid") is not True:
        ferr = form_invalid_reason({"out": out})
        r["why"] = "没写出能认的结论" + ("；结果表未通过主控复核：{}".format(ferr) if ferr else "")
        r["conflict"] = ""
    if r["status"] == "FAIL" and not r["why"]:
        r["why"] = "结果表 FAIL" if res.get("status") == "FAIL" else "判了 NO"
    if r["status"] == "ENV" and not r["why"]:
        r["why"] = "没写出能认的结论"
    fw = form_wake_for(outcome) if source == "form" else None
    if fw:
        r["conflict"] = fw.get("conflict") or ""
        r["next"] = fw.get("next") or ""
        if r["status"] in ("FAIL", "BLOCKED", "ENV") and fw.get("summary"):
            why = "结果表结论 {}：{}".format(fw.get("status") or r["status"], fw["summary"])
            if fw.get("next"):
                why += "；下一步：" + fw["next"]
            if r["status"] == "ENV" and "验收没交证据" in (r.get("why") or ""):
                why = r["why"]
            r["why"] = compact(why, 500)
    return r

def holds_of(root, thing):
    """这件事还挂着什么条件（fac hold 记的，按分支键 factory-<活名>）。"""
    p = os.path.join(root, "_tmp", "factory", "holds", "factory-" + thing)
    try:
        return [x.strip() for x in read_text(p).splitlines() if x.strip() and not x.startswith("#")][:5]
    except OSError:
        return []


def describe_step(step, x):
    s = x.get("status")
    if s == "PASS":
        return "过" + ("（{}）".format(x["conflict"]) if x.get("conflict") else "")
    if s == "FAIL":
        return "没过" + ("（{}）".format(x.get("why")) if x.get("why") else "")
    if s == "BLOCKED":
        return "卡住（{}）".format(x.get("why") or "要人决定")
    if s == "SKIP":
        return "跳过（{}）".format(x.get("why") or "")
    if s == "STOPPED":
        return "没开工（另一道已经判了阻断，不再开工）"
    return "没出结果"


def write_rework(root, st, thing, plan):
    """把几道没过的问题去重合成一份返工任务书草稿（作者任务书的头部照抄，正文只有没过的问题、上一轮改了什么、证据在哪、原判据）。
    返回 (任务书正文, 草稿路径)。主控看完改两笔就能放进队列。"""
    src = os.path.join(root, "_tmp", "factory", plan.get("author_job") or thing, "brief.md")
    brief = read_text(src)
    n = int((st.get("rounds") or {}).get(thing, 0))
    # 头部写上类型：收工时 fac 照这一行把 type 写进 cost.jsonl，复盘按 type 把返工记进 debug（见 scripts/report.py 的 by_kind）
    lines = ["角色：作者", "类型：返工（第 {} 轮）".format(max(n, 1)),
             "工作树：" + os.path.relpath(author_tree(root, thing), root)]
    for key in ("地盘", "预估"):
        val = head_value(brief, key)
        if val:
            lines.append("{}：{}".format(key, val))
    lines += ["资源：" + (head_value(brief, "资源") or "cpu=0.5 mem=1"), "时限：" + (head_value(brief, "时限") or "60 分钟"), "",
              "# 返工：{}（第 {} 轮没过）".format(thing, n),
             "上一轮审查、验收、CI 里有没过的，几道的问题去重合成这一份。只修下面列的，别的不动；修完照下面的判据自己先过一遍，再交活。", "",
             "## 自动返工护栏（锁死原地盘与禁删测试断言）",
             "- 锁死原地盘：只能改原任务书 地盘： 列出的范围（原地盘：{}），不得新增地盘或越界改别的文件。".format(head_value(brief, "地盘") or "按原任务书，没写地盘就不得扩出新目录"),
             "- 禁止删除或弱化测试断言：不许删测试、skip、改断言期望来凑过；修不动就停下交给主控 AI。",
             "- 逐条核销上轮问题（含 [轻]）：对下方列出的每个 F<数字> 问题用 `form resolve F<数字> --as fixed|wontfix --why \"一句话理由\"` 登记去向后再交 PASS。",
             "- 多条独立修复按项分提交：不要把多条独立修复硬压进 1 个提交。",
             "- 交卷后照跑全套跨家审查+验收+CI，不跳步。", "", "## 没过的问题"]
    seen = {}
    for step in CHECK_STEPS:
        x = (plan.get("steps") or {}).get(step) or {}
        if x.get("status") not in ("FAIL", "BLOCKED"):
            continue
        rows = ["{} [{}] {}：{}；应该：{}".format(f.get("id") or "", f.get("severity") or "", f.get("where") or "", f.get("what") or "", f.get("expect") or "")
                for f in x.get("findings") or [] if isinstance(f, dict)]
        rows += [str(p) for p in x.get("problems") or [] if p]
        if not rows:
            rows = [x.get("why") or "{}没过，理由看证据".format(step)]
        for row in rows:
            key = re.sub(r"[\s，。；:：,.;*`\-（）()\[\]]+", "", row).lower()[:160]
            where = re.sub(r"\W+", "", str(row).split("：", 1)[0]).lower()
            k = key or where
            if k in seen:
                if step not in seen[k]["steps"]:
                    seen[k]["steps"].append(step)
                continue
            seen[k] = {"row": row, "step": step, "ev": x.get("evidence") or x.get("out") or "", "steps": [step]}
    for v in seen.values():
        both = "（{}都提到）".format("、".join(v["steps"])) if len(v["steps"]) > 1 else ""
        lines.append("- {}：{}{}（证据 {}）".format(v["step"], v["row"], both, v["ev"] or "见下面的证据在哪"))
    files = plan.get("files") or []
    lines += ["", "## 上一轮改了什么"] + (["- " + f for f in files[:60]] or ["- 没取到"])
    lines += ["", "## 证据在哪（主控机归档路径，远程沙箱以本返工书内嵌问题单与摘要为准）"] + ["- {}：{}".format(s, plan["steps"][s].get("evidence") or plan["steps"][s].get("out"))
                                   for s in CHECK_STEPS if s in plan["steps"] and (plan["steps"][s].get("out") or plan["steps"][s].get("evidence"))]
    # 原任务要求摘要
    _orig_summary = brief_task_summary(brief) if brief else ""
    if _orig_summary:
        lines += ["", "## 原任务要求摘要（自动摘录，供远程沙箱直读）", _orig_summary]
    # 审验结论摘要
    _fail_bits = []
    _fail_total = 0
    for step in CHECK_STEPS:
        x = (plan.get("steps") or {}).get(step) or {}
        if x.get("status") not in ("FAIL", "BLOCKED"):
            continue
        ev = x.get("evidence") or x.get("out") or ""
        outd = _abs_out(root, ev) if ev else ""
        cand_paths = []
        if ev and os.path.isfile(ev):
            cand_paths.append(ev)
        if outd and os.path.isdir(outd):
            cand_paths.append(os.path.join(outd, "stdout.txt"))
            cand_paths.append(os.path.join(outd, "evidence", "verdict"))
            cand_paths.append(os.path.join(outd, "verdict"))
        if ev and os.path.isdir(ev):
            cand_paths.append(os.path.join(ev, "stdout.txt"))
            cand_paths.append(os.path.join(ev, "verdict"))
        text = ""
        for cp in cand_paths:
            if cp and os.path.isfile(cp):
                try:
                    raw = read_text(cp)
                except Exception:
                    raw = ""
                if raw.strip():
                    text = raw
                    break
        if not text.strip():
            continue
        snippet = " ".join(_redact_author_text(text).split())
        if len(snippet) > 400:
            snippet = snippet[-400:]
        if _fail_total + len(snippet) + len(step) + 10 > 1200:
            remain = 1200 - _fail_total
            if remain <= 0:
                break
            snippet = snippet[-remain:] if remain < len(snippet) else snippet
        _fail_bits.append("### {}\n{}".format(step, snippet))
        _fail_total += len(snippet) + len(step) + 10
    if _fail_bits:
        lines += ["", "## 审验结论摘要（自动摘录，供远程沙箱直读）", "\n\n".join(_fail_bits)]
    crits = [l.strip() for l in brief.splitlines() if forms.CRITERION_RE.match(l.strip())]
    if crits:
        lines += ["", "## 判据"] + crits
    lines += ["", "原任务书在 {}，做法照它。".format(os.path.relpath(src, root))]
    text = "\n".join(lines) + "\n"
    path = os.path.join(root, "_tmp", "factory", thing, "rework-{}.md".format(max(n, 1)))
    forms.atomic_write(path, text)
    return text, path


def idle_tail(root, st, thing):
    """这次结论之后项目里没别的活了：“队列空了”并在这一句的末尾说一声，不单独叫。"""
    queue = [n for n in scan_queue(root) if owner_of(n) != thing]
    busy = [j for j in (st.get("inflight") or {}) if owner_of(j) != thing]
    if queue or busy:
        return ""
    st["_idle_noted"] = True
    return "。队列空了：资源空着，写下一批任务书进 .factory/queue/"


def conclude(root, st, thing, step_mode):
    """几道都有结果后只叫一次。全过：“可以合了”，改了什么、各道结果、证据在哪、还挂着什么条件、要敲的一条命令。
    有没过的：“要返工”，几道的问题去重合成一份写好的返工任务书草稿；FAC_AUTO_REWORK（缺省 2）且五道硬护栏全过时自动入队，任一护栏不过升级叫醒主控 AI。
    某一道判了阻断问题：其余还没开工的不再开工，直接出结论；在跑的等它跑完。BLOCKED 马上叫人。
    被 --drop 取消的步绝不等于通过；验收缺/非 PASS，或要求走查但走查非 PASS，绝不写 ready.tsv。"""
    plan = (st.get("checks") or {}).get(thing)
    if not isinstance(plan, dict) or plan.get("said"):
        return False
    raw_steps = plan.get("steps")
    steps = raw_steps if isinstance(raw_steps, dict) else {}

    def row(step):
        x = steps.get(step)
        return x if isinstance(x, dict) else {}

    infl = st.get("inflight") or {}
    blocked = [s for s in steps if row(s).get("status") == "BLOCKED"]
    hard = [s for s in steps if row(s).get("status") == "FAIL" and row(s).get("block")]
    pending = [s for s in steps if isinstance(steps.get(s), dict) and steps[s].get("status", "") == ""]
    if pending and not blocked and not hard:
        return False   # 还有道没出结果，等着
    if pending:
        queue = scan_queue(root)
        for s in list(pending):
            x = steps[s]
            j = str(x.get("job") or x.get("dropped_job") or "")
            if j and j in infl:
                continue
            if j and j in queue:
                dequeue(root, j)
            x["status"] = "STOPPED"
            x["why"] = x.get("why") or "另一道已先出结论，未跑完"
            pending.remove(s)
        if pending:
            return False   # 还在跑的等它跑完再出结论（不管是不是已经有人判了阻断）
    order = [s for s in CHECK_STEPS if s in steps]
    evid_all = "；".join("{} {}".format(s, row(s).get("evidence") or row(s).get("out") or "（没有证据目录）") for s in order if row(s).get("out") or row(s).get("evidence"))
    dropped = [s for s in steps if row(s).get("status") == "DROPPED"]
    if dropped:
        plan["said"] = True
        emit(root, st, "要决定", "{} 有检查已取消（--drop）：{}，未放行、未写 ready.tsv。要重跑就把同名任务书重新入队（fac add），泵清掉旧取消标记接着派。证据在：{}".format(
            thing, "、".join(dropped), evid_all or "（没有证据目录）"), job=thing, level="notify", step_mode=step_mode)
        return True
    results = "；".join("{} {}".format(s, describe_step(s, row(s))) for s in order)
    failed = [s for s in order if row(s).get("status") == "FAIL"]
    evid = "；".join("{} {}".format(s, row(s).get("evidence") or row(s).get("out") or "（没有证据目录）") for s in order if row(s).get("status") == "PASS")
    tail = idle_tail(root, st, thing)
    if not failed and not blocked:
        bad_shape = [s for s in steps if not isinstance(steps.get(s), dict)]
        acc = row("验收")
        acc_why = ""
        if "验收" not in steps:
            acc_why = "缺少验收步"
        elif acc.get("status") != "PASS":
            acc_why = "验收 {}（须 PASS）".format(acc.get("status") or "未出结果")
        walk_why = ""
        if plan.get("ui"):
            w = row("走查")
            if not plan.get("walk_exempt"):   # 没改界面的 plan["ui"] 就是假；要免走查只能由主控在 plan 里显式写 walk_exempt
                if "走查" not in steps:
                    walk_why = "缺少界面走查步"
                elif w.get("status") != "PASS":
                    walk_why = "走查 {}（须 PASS）".format(w.get("status") or "未出结果")
        not_ready = []
        if bad_shape:
            not_ready.append("步骤状态形状不对：{}".format("、".join(bad_shape)))
        if acc_why:
            not_ready.append(acc_why)
        if walk_why:
            not_ready.append(walk_why)
        if not_ready:
            plan["said"] = True
            emit(root, st, "要决定", "{} 必填检查未通过（{}），未放行、未写 ready.tsv。证据在：{}".format(thing, "；".join(not_ready), evid_all or "（没有证据目录）"), job=thing, level="notify", step_mode=step_mode)
            return True
        plan["said"] = True
        if _ready_is_mergeable_job(root, thing):
            append_ready(root, thing)
        wt = author_tree(root, thing)
        try:
            p = subprocess.run(["git", "-C", wt, "log", "-1", "--format=%s", "origin/{}..HEAD".format(os.environ.get("FAC_BASE", "main"))],
                               capture_output=True, text=True, timeout=10)
            title = re.sub(r"[\"`$\\]", "", " ".join((p.stdout or "").split()))[:60]
        except (OSError, subprocess.TimeoutExpired):
            title = ""
        files = plan.get("files") or []
        what = "改了 {} 个文件：{}{}".format(len(files), "、".join(files[:8]), "…" if len(files) > 8 else "") if files else "改动文件没取到，看作者报告"
        holds = holds_of(root, thing)
        body = os.path.join(root, "_tmp", "factory", thing, "merge-body.md")
        forms.atomic_write(body, "# {}\n\n{}\n\n各道结果：{}\n\n证据：{}\n".format(title or thing, what, results, evid_all))
        emit(root, st, "可以合了", "{} 的检查都过了，等你合并。改了什么：{}；各道结果：{}；证据在：{}；还挂着的条件：{}；要敲的一条命令：fac land {} \"{}\" {}{}".format(
            thing, what, results, evid_all or "（没有证据目录）", "、".join(holds) if holds else "没有",
            os.path.relpath(wt, root), title or thing, os.path.relpath(body, root), tail), job=thing, level="notify", step_mode=step_mode)
        print("收：{} 几道都过了，进待合并".format(thing), flush=True)
        return True
    plan["said"] = True
    evid_all = evid_all or "（没有证据目录）"
    if not failed:
        emit(root, st, "要决定", "{} 有检查卡住了，要人处理（任务书矛盾、要决定、要登录、花钱这类）：{}。处理完把 .factory/queue/<活名>/brief.md 改好重新入队，再起泵。证据在：{}{}".format(
            thing, results, evid_all, tail), job=thing, level="notify", step_mode=step_mode)
        return True
    rounds = st.setdefault("rounds", {})
    rounds[thing] = rounds.get(thing, 0) + 1
    text, draft = write_rework(root, st, thing, plan)
    max_rounds = _auto_rework_rounds(plan.get("auto_cfg") if "auto_cfg" in plan else _auto_rework_raw(root))
    auto_ok, auto_why = False, ""
    cur_sig = pump_rework.fail_signature(plan=plan)
    # 手动派出的判件（ensure_plan 补的 auto=False 且不是自动返工轮）照旧只通知主控，不走自动返工
    auto_eligible = plan.get("auto") is True or plan.get("auto_round") is True or "auto" not in plan
    if max_rounds > 0 and auto_eligible:
        prev_sig = pump_rework.stored_last_fail_sig(st, thing)
        brief_path = os.path.join(root, "_tmp", "factory", plan.get("author_job") or thing, "brief.md")
        auto_ok, auto_why = pump_rework.check_auto_rework(
            root=root, st=st, thing=thing, plan=plan, max_rounds=max_rounds,
            rounds=max(0, rounds[thing] - 1), last_fail_sig=prev_sig, fail_sig=cur_sig,
            brief_text=read_text(brief_path), files=plan.get("files"), audit=True)
    # 真实失败轮次一律落盘：只要算出失败指纹，无论 max_rounds=0、自动返工被护栏拦下还是非自动返工路径，
    # 都同步记 last_fail_sig 与累计历史 fail_sig_history（两者正交），保证主控手动重派后的下一轮能读到累计历史
    if cur_sig:
        st.setdefault("last_fail_sig", {})[thing] = cur_sig
        pump_rework.record_fail_sig(st, thing, cur_sig)
        save_state(root, st)
    if auto_ok:
        st.setdefault("auto_rework", {})[thing] = {"hash": brief_hash(text), "round": rounds[thing], "sig": cur_sig, "max_rounds": max_rounds}
        enqueue(root, thing, text)
        # 照排检查时生效的原值说（on、1、true 各写各的）；缺省没写就照实际轮数说 2
        shown = str(plan.get("auto_cfg") or _auto_rework_raw(root) or "").strip() or str(max_rounds)
        print("收：{} 要返工（{}），FAC_AUTO_REWORK{}：返工任务书已自动入队（第 {} 轮），不叫醒（五道护栏通过）".format(
            thing, results, "=" + shown, rounds[thing]), flush=True)
        save_state(root, st)
        return True
    if max_rounds > 0 and auto_eligible:
        extra = "{} 第 {} 轮还没过。".format(thing, rounds[thing]) if rounds[thing] >= 3 else ""
        emit(root, st, "要返工", "【主控技术决策·不甩给用户】{}{} 要返工（{}）。自动返工已停止：{}。几道的问题已去重合成一份返工任务书草稿：{}，请主控 AI 定技术方案/拆分/换层后再放进队列（cp {} .factory/queue/{}/brief.md），不要把技术报错或返工单转给用户。证据在：{}{}".format(
            extra, thing, results, auto_why, os.path.relpath(draft, root), os.path.relpath(draft, root), thing, evid_all, tail), job=thing, level="notify", step_mode=step_mode)
        return True
    extra = "{} 第 3 轮还没过。先审任务书和方案（完成条件够不够、病因对不对、该不该拆），再决定怎么派。".format(thing) if rounds[thing] >= 3 else ""
    emit(root, st, "要返工", "{}{} 要返工（{}）。几道的问题已去重合成一份返工任务书草稿：{}，看完改两笔放进队列：cp {} .factory/queue/{}/brief.md，再起泵；不自动返工。证据在：{}{}".format(
        extra, thing, results, os.path.relpath(draft, root), os.path.relpath(draft, root), thing, evid_all, tail), job=thing, level="notify", step_mode=step_mode)
    return True


def factory_sync_sig(root):
    """主检出 .factory 的同步状态摘要：HEAD 加工作区 .factory（排除运行态 queue/pump）的 porcelain。
    只是把未提交的 .factory 提交进主线、内容字节没变时 HEAD/status 会变，挂起据此自动解除。"""
    head, st = "", ""
    try:
        p = subprocess.run(["git", "-C", root, "rev-parse", "HEAD"], capture_output=True, text=True, timeout=10)
        head = (p.stdout or "").strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    try:
        q = subprocess.run(["git", "-C", root, "status", "--porcelain", "--", ".factory", ":(exclude).factory/queue", ":(exclude).factory/pump"],
                           capture_output=True, text=True, timeout=10)
        st = "\n".join(sorted((q.stdout or "").splitlines()))
    except (OSError, subprocess.TimeoutExpired):
        pass
    return "HEAD={}|STATUS={}".format(head, brief_hash(st)[:16])


def _wt_head_sha(wt):
    """轻量取工作树当前 HEAD SHA；目录或 .git 不存在、git 失败时返回空串。"""
    if not wt or not isinstance(wt, str) or not os.path.exists(os.path.join(wt, ".git")):
        return ""
    try:
        p = subprocess.run(["git", "-C", wt, "rev-parse", "--verify", "--quiet", "HEAD"],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5, stdin=subprocess.DEVNULL)
        return (p.stdout or "").strip() if p.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def gate_sig(root, job, reason=""):
    """闸要的文件现在的样子（共同前提 premise.md、目标的 goal.md、方案、.factory/config 这几份）：补上了、改过了，挂起自动解除，不用再改任务书。
    premise.md 两处都认：fac premise_gate 校验 _tmp/factory/<job>/premise.md，旧写法/主控也可能只写 <thing>/premise.md；
    按路径排序去重，任一路径补上或修改都立即变更签名。
    .factory 不同步造成的挂起另外拼上主检出 HEAD 与 git status --porcelain .factory 摘要：提交并推送 .factory 后内容没变也要能解挂。
    误提交临时文件 / 实改体量超标造成的挂起另外拼上对应工作树 HEAD SHA：清理提交或拆改提交后立即自动解挂。"""
    thing = thing_of(job)
    premises = [os.path.join(root, "_tmp", "factory", thing, "premise.md")]
    if job != thing:
        premises.append(os.path.join(root, "_tmp", "factory", job, "premise.md"))
    paths = sorted(set(premises))
    paths += sorted(glob.glob(os.path.join(root, ".factory", "*.md")) + glob.glob(os.path.join(root, ".factory", "plan", "*.md")))[:40]
    paths.append(os.path.join(root, ".factory", "config"))
    # 开工那几步跑没跑通（fac start 落盘的 _tmp/factory/start.json；老写法 .factory/start.done 也认）、第一件合没合进来
    # （_tmp/factory/landed.tsv）也拼进去：因“开工没过（P6）”挂着的，fac start 跑通或第一条合并落地后签名就变，下一拍自动解除挂起
    paths += [os.path.join(root, "_tmp", "factory", "start.json"), os.path.join(root, ".factory", "start.done"),
              os.path.join(root, "_tmp", "factory", "landed.tsv")]
    sig = "|".join("{}:{}".format(os.path.relpath(p, root), brief_hash(read_text(p))[:12] if os.path.isfile(p) else "-") for p in paths)
    reason_text = reason or ""
    if ".factory" in reason_text:
        sig += "||factory:" + factory_sync_sig(root)
    if "误提交临时文件" in reason_text or "实改体量超标" in reason_text:
        wt_cands = [author_tree(root, job)]
        if thing != job:
            t_wt = author_tree(root, thing)
            if t_wt not in wt_cands:
                wt_cands.append(t_wt)
        wt_head = ""
        for w in wt_cands:
            wt_head = _wt_head_sha(w)
            if wt_head:
                break
        sig += "||wthead:" + wt_head
    return sig


def launch_ci(root, st, step_mode=False):
    """CI 道没有工人、不进队列：作者交活排上以后由泵自己起一个进程（pump.py --ci），推临时检查分支、等结果、删分支，写一份同样的 result.json。"""
    for thing in sorted(st.get("checks") or {}):
        plan = st["checks"][thing]
        x = (plan.get("steps") or {}).get("CI")
        if not x or plan.get("said") or x.get("status", "done") != "":
            continue
        job = x["job"]
        if job in (st.get("inflight") or {}):
            continue
        saved, _se = forms.load_json_file(os.path.join(root, "_tmp", "factory", job, "ci.json"))
        if isinstance(saved, dict) and saved.get("run_id"):
            ci_cancel(root, saved["run_id"])   # 旧跑次还在远端（新轮次覆盖旧 ci/ 跑次，或这次要早停跳过）：先同步尽力取消，释放并发槽
        failed = judge_failed(st, thing)
        if failed:   # 审查或验收已经判了没过：这件横竖要返工，CI 不起（起了就是白等几十分钟）
            wt_ci = author_tree(root, thing)
            ci_cleanup_remote(wt_ci if os.path.isdir(wt_ci) else root, ci_prefix(root), thing)
            x.update({"status": "SKIP", "why": "另一道已判失败，跳过冗余 CI（{}已经没过）".format(failed)})
            save_state(root, st)
            print("排：{} 的 CI 不跑：{} 已经没过，另一道已判失败，跳过冗余 CI".format(job, failed), flush=True)
            conclude(root, st, thing, step_mode)
            continue
        logf = os.path.join(pump_dir(root), job + ".log")
        rcfile = os.path.join(pump_dir(root), job + ".fac-rc")
        try:
            os.unlink(rcfile)
        except OSError:
            pass
        env = dict(os.environ)
        env["FAC_PUMP_RC"] = rcfile
        st.setdefault("inflight", {})[job] = {"pid": 0, "proc_start": "", "launching": True, "engine": "", "role": "CI", "ci": True, "thing": thing,
                                               "started": time.time(), "worktree": author_tree(root, thing), "log_offset": 0, "brief_hash": "",
                                               "planned": plan.get("planned")}
        save_state(root, st)
        try:
            with open(logf, "ab") as lf:
                p = subprocess.Popen(["bash", "-c", '"$@"; rc=$?; printf "%s\\n" "$rc" > "$FAC_PUMP_RC" 2>/dev/null; exit "$rc"', "fac-pump-ci",
                                      sys.executable, os.path.abspath(__file__), "--ci", root, thing, "--root", root], cwd=root, stdout=lf, stderr=subprocess.STDOUT,
                                     stdin=subprocess.DEVNULL, env=env, start_new_session=True)
        except OSError as e:
            st["inflight"].pop(job, None)
            x.update({"status": "BLOCKED", "why": "CI 那道起不来：{}".format(compact(str(e), 120))})
            save_state(root, st)
            continue
        dispatch.children[p.pid] = p
        st["inflight"][job].update({"pid": p.pid, "proc_start": placing.process_start(p.pid)})
        st["inflight"][job].pop("launching", None)
        x["status"] = ""   # 在跑：inflight 里有它，conclude 等它
        save_state(root, st)
        print("派：{}（CI，临时检查分支） pid {}".format(job, p.pid), flush=True)


def _ci_stop_mark(root, job, info):
    """活泵 CI 被 fac stop 停掉的标记：只认活目录 _tmp/factory/<job>/ 里本轮写的（round 令牌，或 epoch/mtime >= started，
    同 dropped_by_user）。dropped_by_user、带“动作：drop”的 stopped_by_user 算 dropped；普通 stopped_by_user 算 stopped；没有返回空。"""
    fd = os.path.join(root, "_tmp", "factory", job)
    try:
        started = float((info or {}).get("started") or 0)
    except (TypeError, ValueError):
        started = 0.0
    cur_round = _current_round_id(root, job, {"out": fd}, info)
    mark = ""
    for name in ("dropped_by_user", "stopped_by_user"):
        path = os.path.join(fd, name)
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                text = f.read(65536)
        except OSError:
            continue
        if not _drop_marker_is_current(path, text, cur_round, started):
            continue
        if name == "dropped_by_user" or DROP_ACTION_RE.search(text):
            return "dropped"
        mark = "stopped"
    return mark


def finalize_ci(root, st, job, info, step_mode=False):
    """CI 那道跑完了：结果只认它写的 result.json。没跑成（推不上去、排队被取消、没等到）自动重跑最多 2 次。
    被 fac stop <活>-ci 停掉的先认用户标记（dropped_by_user / stopped_by_user）：--drop 记 DROPPED，不带记 BLOCKED，都不重跑。"""
    thing = info.get("thing") or owner_of(job)
    out = os.path.join(root, "_tmp", "factory", job, "out-ci")
    _rc, status = forms.result_status(os.path.join(out, forms.RESULT_NAME))
    res, _err = forms.load_json_file(os.path.join(out, forms.RESULT_NAME))
    if not isinstance(res, dict):
        res = {}
    plan = (st.get("checks") or {}).get(thing)
    x = (plan or {}).get("steps", {}).get("CI")
    if x is None:
        print("收：{}（CI）没有检查表，不接下一步".format(job), flush=True)
        return
    if isinstance(plan, dict) and info.get("planned") and plan.get("planned") != info.get("planned"):
        print("收：{}（CI）是上一张检查表起的，作者已经交了新一轮：这个结果不记到这一轮，这一轮的 CI 另起".format(job), flush=True)
        return
    mark = _ci_stop_mark(root, job, info)
    if mark:
        # fac stop <活>-ci 停掉的：按用户标记收口。不看 result.json（被杀时留下的多半是旧的/半截的）、
        # 不自增 tries、不把 status 清空重跑；作者交新一轮才重新排 CI
        if mark == "dropped":
            x.update({"status": "DROPPED", "why": "用户 fac stop --drop 取消，不重跑"})
        else:
            x.update({"status": "BLOCKED", "why": "用户 fac stop 人工停止，不自动重跑；作者交新一轮才重新排 CI"})
        x["out"] = out
        print("收：{}（CI）{}".format(job, "已被用户 --drop 取消，不重跑" if mark == "dropped" else "被用户 fac stop 人工停止，不重跑"), flush=True)
        save_state(root, st)
        conclude(root, st, thing, step_mode)
        return
    x["out"] = out
    logrel = str(res.get("log") or "")
    if not logrel and os.path.isfile(os.path.join(out, "ci.log")):
        logrel = os.path.relpath(os.path.join(out, "ci.log"), root)

    def with_log(text, limit=200):
        text = str(text or "")
        if logrel and "ci.log" not in text:
            text = (text + "；失败日志：{}".format(logrel)) if text else "失败日志：{}".format(logrel)
        return compact(text, limit)

    if res.get("status") == "SKIP" and res.get("source") == "factory":
        status = "SKIP"   # 工厂自己写的“跳过”（另一道已判失败、早停）：是结论，不是没跑成，不重跑
    if status in ("PASS", "FAIL", "SKIP"):
        x.update({"status": status, "why": with_log(res.get("why"), 320), "findings": res.get("findings") or [],
                  "problems": ["{}".format(f.get("where")) for f in res.get("findings") or [] if isinstance(f, dict)]})
        print("收：{}（CI）{}".format(job, status), flush=True)
    elif judge_failed(st, thing):
        x.update({"status": "SKIP", "why": with_log("另一道已判失败，跳过冗余 CI 重跑：CI 没跑成也不重跑了", 320)})
        print("收：{}（CI）没跑成；另一道已判失败，跳过冗余 CI 重跑".format(job), flush=True)
    else:
        x["tries"] = int(x.get("tries", 0)) + 1
        if x["tries"] <= AUTO_RETRIES:
            x["status"] = ""
            print("收：{}（CI）没跑成（{}），自动重跑第 {} 次，不叫醒".format(job, compact(str(res.get("why") or "没留下结果表"), 120), x["tries"]), flush=True)
            save_state(root, st)
            return
        x.update({"status": "BLOCKED", "why": with_log("CI 连 {} 次没跑成：{}".format(x["tries"], compact(str(res.get("why") or "没留下结果表"), 120)), 320)})
    incr = res.get("incr") if isinstance(res.get("incr"), dict) else {}
    br = incr.get("breaker") if isinstance(incr.get("breaker"), dict) else {}
    if incr.get("escaped_at_full") and br.get("tripped") and step_mode:
        append_event(root, st, thing, "增量熔断", "{} 的全量 CI 抓到了增量放过的漏检，熔断已跳：{}。补好以前这个项目的单件 CI 一律全量；把漏的路径→节补进 .factory/impact.json，再敲 python3 scripts/impact.py breaker-reset <项目根> 恢复".format(
            thing, br.get("reason") or ""), level="notify")
    save_state(root, st)
    conclude(root, st, thing, step_mode)


def ci_gh(root, args, timeout=90):
    try:
        p = subprocess.run(["gh"] + args, capture_output=True, text=True, timeout=timeout, cwd=root)
    except (OSError, subprocess.TimeoutExpired):
        return 2, ""
    return p.returncode, (p.stdout or "").strip()


def ci_cancel(root, rid):
    """尽力取消远端 run，释放 GitHub Actions 并发槽：限时、容错、失败不抛异常。"""
    if not rid:
        return False
    try:
        return ci_gh(root, ["run", "cancel", str(rid)], timeout=30)[0] == 0
    except Exception:
        return False


def ci_jobs(root, rid, timeout=30):
    """远端失败/未成功作业的表（作业名 结论 ran/notrun），和 ci_main 里认作业用同一个 jq。"""
    if not rid:
        return []
    _rc, txt = ci_gh(root, ["run", "view", str(rid), "--json", "jobs", "-q", CI_JOBS_JQ], timeout=timeout)
    return [x.strip() for x in (txt or "").splitlines() if x.strip()]


def ci_fetch_log(root, rid, timeout=60):
    """取失败日志：先 gh run view <id> --log-failed；拿不到再按失败作业 ID 取日志末段。全程限时、不抛异常。"""
    if not rid:
        return ""
    _rc, txt = ci_gh(root, ["run", "view", str(rid), "--log-failed"], timeout=timeout)
    if txt:
        return txt
    rc, raw = ci_gh(root, ["run", "view", str(rid), "--json", "jobs"], timeout=min(30, timeout))
    if rc != 0 or not raw:
        return ""
    try:
        data = json.loads(raw)
    except ValueError:
        return ""
    jobs = data.get("jobs") if isinstance(data, dict) else []
    chunks = []
    for j in (jobs if isinstance(jobs, list) else [])[:6]:
        if not isinstance(j, dict) or j.get("conclusion") in ("success", "skipped"):
            continue
        jid = j.get("databaseId") or j.get("id")
        if not jid:
            continue
        _rc, t = ci_gh(root, ["run", "view", str(rid), "--job", str(jid), "--log"], timeout=min(30, timeout))
        if t:
            chunks.append(t)
    return "\n".join(chunks)


def _ci_strip_gha_prefix(line):
    """兼容 GitHub Actions 带 <job>\t<step>\t<ISO时间> 前缀的日志行，返回消息正文。"""
    m = _GHA_PREFIX_RE.match(line or "")
    return m.group(2) if m else (line or "")


_GHA_PREFIX_RE = re.compile(r'^([^\t]+)\t[^\t]+\t\S+\s+(.*)$')   # GitHub Actions 带 <job>\t<step>\t<ISO时间> 前缀的日志行，group1=作业名 group2=消息正文
_CI_PASS_LINE = re.compile(r'^\s*过\s')   # 自检通过行：正文以「过 」开头，描述里带 ##[error]/Traceback/异常名等字样也不算失败
_CI_DUMP_HEAD = re.compile(r'^\s*-- ac .+ --\s*$')   # 自检转储块头（-- ac <模式> --），下面跟的是没跑完那段的原样输出
_CI_FAIL_MARK = re.compile(r'没过[ ：:]')   # 自检失败的三种写法：没过 <描述>、没过：<详情>、没过:<详情>
_CI_EXC_TAIL = re.compile(r'(?:^|[\s:])[A-Za-z_][A-Za-z0-9_.]*(?:Error|Exception|Exit):')   # Python Traceback 末行异常（ValueError: 等）
_CI_FAIL_COUNT = re.compile(r'(?<![0-9])([0-9]+)\s+(failed|errors|failures)\b', re.I)   # 带数字边界的失败计数：10 failed 不会被当成 0 failed
_CI_ZERO_COUNT = re.compile(r'(?<![0-9])0\s+(failed|errors|failures)\b', re.I)


def _ci_is_failure_line(line):
    """判断一行是否为真实失败标记（已兼容 GHA 前缀）。"""
    content = _ci_strip_gha_prefix(line)
    if _CI_PASS_LINE.match(content):
        return False
    # 工厂自检分片汇总行
    if re.search(r'==\s*片「.*」共\s+.*有没过的', content) or re.search(r'==\s*共\s+.*有没过的', content):
        return not ("ok 记了 0 项" in content or "全过" in content)
    if _CI_FAIL_MARK.search(content) or _CI_DUMP_HEAD.match(content):
        return True
    if "Traceback (most recent call last):" in content or "Error: Process completed with exit code" in content:
        return True
    if _CI_EXC_TAIL.search(content):
        return True
    # 零错误汇总（FAIL: 0 failed、##[error] 0 errors）不是失败：整行的失败计数全是 0 才排除，=== 10 failed, 30 passed === 这种带非零数的照算
    if _CI_ZERO_COUNT.search(content) and not any(int(c) for c, _ in _CI_FAIL_COUNT.findall(content)):
        return False
    if "##[error]" in content or "AssertionError" in content:
        return True
    if "FAIL:" in content or re.search(r'\bFAILED\b', content) or any(int(c) for c, _ in _CI_FAIL_COUNT.findall(content)):
        return True
    return False


def _ci_job_of(line):
    """带 GitHub Actions <job>\t<step>\t<时间> 前缀的行按作业名分桶，没有前缀的行归同一桶。"""
    m = _GHA_PREFIX_RE.match(line or "")
    return m.group(1) if m else ""


def _ci_pick_round_robin(lines, hit_idx, budget):
    """命中行超出预算时按作业轮转：每轮给每个失败作业取一个命中及其前后 2 行（命中行自己先放），预算用完为止。"""
    n = len(lines)
    buckets = {}
    for i in hit_idx:
        buckets.setdefault(_ci_job_of(lines[i]), []).append(i)
    kept = set()
    while len(kept) < budget:
        took = False
        for q in buckets.values():
            if not q:
                continue
            took = True
            i = q.pop(0)
            for j in [i] + [j for j in range(max(0, i - 2), min(n, i + 3)) if j != i]:
                if len(kept) >= budget:
                    break
                kept.add(j)
        if not took:
            break
    return kept


def ci_extract_failure_excerpt(log_text, tail_lines=None, max_lines=None):
    """从 CI 日志中摘取真实失败行及其前后最多 2 行上下文（按原序去重）。

    摘录预算 = max(20, max_lines - tail_lines)，缺省取 CI_LOG_LINES 减 CI_TAIL_LINES。命中行超出预算时按作业
    （GHA <job>\\t 前缀）轮转保留，排在后面的失败作业不会被前面整段挤掉。返回 (行列表, 因超预算省掉的行数)；
    未命中任何失败标记时返回 ([], 0)（调用方回退末尾日志）。"""
    if max_lines is None:
        max_lines = CI_LOG_LINES
    if tail_lines is None:
        tail_lines = CI_TAIL_LINES
    lines = (log_text or "").splitlines()
    n = len(lines)
    budget = max(20, max_lines - (tail_lines or 0))
    hit_idx = [i for i, ln in enumerate(lines) if _ci_is_failure_line(ln)]
    if not hit_idx:
        return [], 0
    window = set()
    for i in hit_idx:
        window.update(range(max(0, i - 2), min(n, i + 3)))
    kept = sorted(window) if len(window) <= budget else _ci_pick_round_robin(lines, hit_idx, budget)
    return [lines[i] for i in sorted(kept)], len(window) - len(kept)


def ci_write_failure_log(out, status, why, rid, job_rows, conclusion, log_text):
    """把失败作业名、退出状态与关键失败行摘录/末尾日志落到 out/ci.log，返回写出的路径。"""
    all_lines = (log_text or "").splitlines()
    excerpt, omitted = ci_extract_failure_excerpt(log_text)
    # 整份日志没超预算就整份保留：短日志里离失败行远一些的详情也在，不比只截末尾的旧版看得少
    whole = len(all_lines) <= CI_LOG_LINES
    tail = list(all_lines) if whole else all_lines[-CI_TAIL_LINES:]
    tail_title = ("完整日志（共 {} 行，没超 {} 行预算）：".format(len(tail), CI_LOG_LINES) if whole
                  else "最后 {} 行末尾日志：".format(CI_TAIL_LINES))
    tail100 = list(all_lines) if whole else all_lines[-CI_LOG_LINES:]
    lines = ["CI 失败日志", "状态：{}".format(status), "原因：{}".format(why),
             "运行 ID：{}".format(rid or "（没取到）"), "结论：{}".format(conclusion or "（没取到）"), "失败作业与退出状态："]
    lines += ["  " + str(x) for x in (job_rows or [])] or ["  （没取到作业信息）"]
    if excerpt:
        lines += ["", "关键失败行摘录："] + excerpt
        if omitted:
            lines.append("...（另有 {} 行失败摘录省略）".format(omitted))
        lines += ["", tail_title] + (tail or ["（没取到日志）"])
    else:
        lines += ["", "最后 {} 行核心日志：".format(CI_LOG_LINES)] + (tail100 or ["（没取到日志）"])
    path = os.path.join(out, "ci.log")
    forms.atomic_write(path, "\n".join(lines).rstrip() + "\n")
    return path


def ci_cleanup_remote(wt, pref, thing, br="", pushed=False):
    """清理本次临时检查分支（及本活名精确带 8 位提交号的残留 ci/<活名>-<sha8>）：限时、失败不抛异常，返回没删掉的说明（全删掉为空串）。
    活名互为前缀（foo 与 foo-1）时不能按前缀误删兄弟活的分支。"""
    refs = []
    if pref and thing:
        exact = re.compile(r"^refs/heads/{}-[0-9a-f]{{8}}$".format(re.escape(pref + thing)))
        try:
            p = subprocess.run(["git", "-C", wt, "ls-remote", "--heads", "origin", "refs/heads/{}{}-*".format(pref, thing)],
                               capture_output=True, text=True, timeout=30)
            for line in (p.stdout or "").splitlines():
                parts = line.split()
                if len(parts) >= 2 and exact.match(parts[1]):
                    name = parts[1][len("refs/heads/"):]
                    if name not in refs:
                        refs.append(name)
        except (OSError, subprocess.TimeoutExpired):
            pass
    if br and pushed and br not in refs:
        refs.append(br)
    failed = []
    for name in refs:
        try:
            p = subprocess.run(["git", "-C", wt, "push", "-q", "origin", "--delete", name], capture_output=True, text=True, timeout=60)
            ok = p.returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            ok = False
        if not ok:
            failed.append(name)
    if failed:
        return "临时分支 {} 没删掉：git -C {} push origin --delete {}".format("、".join(failed), wt, " ".join(failed))
    return ""


def ci_write(out, job, round_id, sha, status, why, notes, findings, rc, incr=None, log_path=""):
    """CI 道没有工人：工厂写一份和工人同样的结果表（格式在 forms.py，source 是 factory）。incr 是全量抓到漏检时的附注（escaped_at_full、建议补的映射、熔断器）。"""
    res = {"v": forms.RESULT_V, "job": job, "step": "ci", "round": round_id, "commit": sha, "status": status, "items": [], "findings": findings,
           "why": why, "notes": notes or "", "files": [], "source": "factory", "valid": True, "errors": [], "mismatches": [],
           "machine": {"recorded_by": "factory ci", "commit": sha, "tree": "", "at": forms.utcnow()},
           "controller": {"collected_at": forms.utcnow(), "commit": sha, "tree": "", "files": [], "worker_rc": rc, "base": ""}}
    if incr:
        res["incr"] = incr
    if log_path:
        res["log"] = log_path
    forms.atomic_write(os.path.join(out, forms.RESULT_NAME), forms.canonical(res) + "\n")
    forms.atomic_write(os.path.join(out, "rc"), str(rc) + "\n")
    forms.atomic_write(os.path.join(out, "round"), round_id + "\n")
    forms.atomic_write(os.path.join(out, "stdout.txt"), "CI：{}\n{}{}\n".format(status, why, ("\n" + notes) if notes else ""))


def ci_env_float(name, default):
    v = (os.environ.get(name) or "").strip()
    try:
        return float(v) if v else float(default)
    except ValueError:
        return float(default)


def _duration_seconds(text):
    """把一份耗时（纯数字、12s、1.5m、500ms、1m2s）转成秒；认不出返回 None。"""
    s = str(text or "").strip().lower().replace(" ", "")
    if not s:
        return None
    if s.endswith("ms"):
        n = _safe_float(s[:-2])
        return n / 1000.0 if n is not None else None
    total = 0.0
    got = False
    buf = ""
    for ch in s:
        if ch.isdigit() or ch == ".":
            buf += ch
            continue
        unit = ch
        n = _safe_float(buf)
        if n is None:
            return None
        if unit == "m":
            total += n * 60.0
        elif unit == "h":
            total += n * 3600.0
        elif unit == "s":
            total += n
        else:
            return None
        got = True
        buf = ""
    if buf:
        n = _safe_float(buf)
        if n is None:
            return None
        total += n
        got = True
    return total if got else None


def _safe_float(v):
    try:
        n = float(v)
    except (TypeError, ValueError):
        return None
    if n != n or n < 0:
        return None
    return n


def test_durations_total(root):
    """读项目 scripts/ci/test-durations.txt 的全量估时（秒）。支持 JSON 映射/列表、或每行一个用例耗时。"""
    path = os.path.join(root, "scripts", "ci", "test-durations.txt")
    try:
        with open(path, encoding="utf-8") as f:
            raw = f.read()
    except (OSError, UnicodeDecodeError):
        return None
    txt = raw.strip()
    if not txt:
        return None
    try:
        d = json.loads(txt)
    except ValueError:
        d = None
    if isinstance(d, dict):
        for k in ("total", "total_s", "full_s", "wall_s", "seconds"):
            n = _safe_float(d.get(k))
            if n is not None:
                return n
        tests = d.get("tests") if isinstance(d.get("tests"), dict) else d
        vals = [_safe_float(v if not isinstance(v, dict) else (v.get("s") or v.get("seconds") or v.get("wall_s")))
                for v in tests.values()] if isinstance(tests, dict) else []
        vals = [x for x in vals if x is not None]
        return sum(vals) if vals else None
    if isinstance(d, list):
        vals = []
        for x in d:
            if isinstance(x, (int, float)):
                vals.append(float(x))
            elif isinstance(x, dict):
                for k in ("seconds", "wall_s", "s", "duration"):
                    n = _safe_float(x.get(k))
                    if n is not None:
                        vals.append(n)
                        break
            elif isinstance(x, str):
                n = _duration_seconds(x)
                if n is not None:
                    vals.append(n)
        return sum(vals) if vals else None
    total = 0.0
    found = False
    for line in txt.splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if "=" in s or "\t" in s:
            parts = re.split(r"[=\t]+", s)
            val = None
            for part in reversed(parts):
                val = _duration_seconds(part)
                if val is not None:
                    break
        else:
            toks = s.split()
            val = _duration_seconds(toks[-1]) if toks else None
        if val is not None:
            total += val
            found = True
    return total if found else None


def full_ci_estimate_s(root):
    """全量估时：scripts/ci/test-durations.txt 合计，其次历史 mode==full 行的中位 wall_s；都没有返回 None。"""
    n = test_durations_total(root)
    if n is not None and n > 0:
        return n
    walls = []
    try:
        for row in impact.read_metrics(root):
            if row.get("mode") == "full":
                w = _safe_float(row.get("wall_s"))
                if w is not None:
                    walls.append(w)
    except Exception:
        walls = []
    if walls:
        walls.sort()
        m = len(walls)
        return walls[m // 2] if m % 2 else (walls[m // 2 - 1] + walls[m // 2]) / 2.0
    return None


def est_saved_s(root, mode, wall_s):
    """增量省时估算（整数秒，下限 0）：full 模式恒 0；增量按全量估时减本次实际耗时。"""
    if mode != "incremental":
        return 0
    full = full_ci_estimate_s(root)
    if full is None:
        return 0
    wall = _safe_float(wall_s) or 0.0
    return max(0, int(round(float(full) - wall)))


def record_incr_metric(root, entry):
    """写 metrics-incremental.jsonl 的统一入口：补齐整数 est_saved_s（full 为 0）后落盘。"""
    row = dict(entry) if isinstance(entry, dict) else {}
    if "est_saved_s" not in row:
        row["est_saved_s"] = est_saved_s(root, row.get("mode"), row.get("wall_s"))
    else:
        try:
            row["est_saved_s"] = int(row["est_saved_s"])
        except (TypeError, ValueError):
            row["est_saved_s"] = est_saved_s(root, row.get("mode"), row.get("wall_s"))
    return impact.record_metric(root, row)


class IncrCiSlot(object):
    """本地增量 CI 并发软上限：用 <项目>/_tmp/factory/.incr-ci-locks/ 的 flock 槽，超过上限排队等空槽。"""
    def __init__(self, root):
        self.root = root
        self.fh = None
        self.slot = -1

    def _max(self):
        raw = proj_config(self.root, "FAC_INCR_CI_MAX") or str(int(ci_env_float("FAC_INCR_CI_MAX", 2)))
        try:
            n = int(float(raw))
        except (TypeError, ValueError):
            n = 2
        return max(1, min(64, n))

    def __enter__(self):
        d = os.path.join(self.root, "_tmp", "factory", ".incr-ci-locks")
        os.makedirs(d, exist_ok=True)
        limit = self._max()
        while True:
            for i in range(limit):
                path = os.path.join(d, "slot-{}".format(i))
                try:
                    fh = open(path, "a+")
                except OSError:
                    continue
                try:
                    fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                except OSError:
                    fh.close()
                    continue
                try:
                    fh.seek(0); fh.truncate(); fh.write("{}\n".format(os.getpid())); fh.flush()
                except OSError:
                    pass
                self.fh, self.slot = fh, i
                return self
            time.sleep(0.1)

    def __exit__(self, *exc):
        if self.fh is not None:
            try:
                fcntl.flock(self.fh.fileno(), fcntl.LOCK_UN)
            finally:
                self.fh.close()
                self.fh = None
        return False


def _batch_names(rows):
    return sorted({str(r.get("job") or "") for r in rows if r.get("job")})


def batch_remind_due(root, st, rows, trigger, action, step_mode):
    """`该合一批` 按待合集合去重：同一集合在 FAC_BATCH_REMIND_S（缺省 900 秒）内不重复写；
    有新件加入集合或超时后再提醒一次。state.json 的 batch_remind 记 {names, trigger, ts}。"""
    names = _batch_names(rows)
    now = time.time()
    try:
        ttl = float(proj_config(root, "FAC_BATCH_REMIND_S") or 900)
    except (TypeError, ValueError):
        ttl = 900.0
    last = st.get("batch_remind") if isinstance(st.get("batch_remind"), dict) else {}
    ts = _safe_float(last.get("ts")) or 0.0
    if last.get("names") == names and now - ts < max(0.0, ttl):
        return False
    st["batch_remind"] = {"names": names, "trigger": trigger, "ts": now, "sig": "|".join(names) + "#" + str(trigger)}
    round_note(root, st, "该合一批", action, step_mode)
    return True


def stopped_by_user(root, job, outcome, info, fac_rc=None):
    """主动停活标记：仅在非正常成功退出时，输出目录或活目录里有非软链普通文件且内容含 stopped_by_user 才算。"""
    outcome = outcome or {}
    rc = outcome.get("rc")
    if fac_rc in (0, None) and rc in (0, None):
        return False
    out = outcome.get("out") or ""
    cands = []
    if out:
        cands.append(os.path.join(out, "stopped_by_user"))
    fd = os.path.join(root, "_tmp", "factory", job)
    cands.append(os.path.join(fd, "stopped_by_user"))
    eng = str((info or {}).get("engine") or "")
    if eng:
        cands.append(os.path.join(fd, "out-" + eng, "stopped_by_user"))
    try:
        for n in os.listdir(fd):
            if n.startswith("out-"):
                cands.append(os.path.join(fd, n, "stopped_by_user"))
    except OSError:
        pass
    for p in cands:
        if not p or os.path.islink(p) or not os.path.isfile(p):
            continue
        found = False
        try:
            with open(p, "rb") as f:
                tail = b""
                while True:
                    chunk = f.read(65536)
                    if not chunk:
                        break
                    if b"stopped_by_user" in tail + chunk:
                        found = True
                        break
                    tail = chunk[-len(b"stopped_by_user"):]
        except OSError:
            continue
        if found:
            return True
    return False


def _user_marker_paths(root, job, outcome, info):
    """本轮用户取消标记只看本次运行对应的 out 目录（不扫活目录和别的 out-*，旧轮残留不得误杀新轮）。"""
    out = (outcome or {}).get("out") or ""
    if out:
        return [out]
    eng = str((info or {}).get("engine") or "")
    if eng:
        return [os.path.join(root, "_tmp", "factory", job, "out-" + eng)]
    return []


DROP_ACTION_RE = re.compile(r"动作\s*[:：]\s*drop\b", re.I)


def clear_dropped_markers(root, job):
    """派新轮次前清掉 _tmp/factory/<job>/ 与 out-*/ 里上一轮残留的 dropped_by_user，
    以及带“动作：drop”的 stopped_by_user（旧的 --drop 标记不得误杀新轮）。"""
    fd = os.path.join(root, "_tmp", "factory", job)
    dirs = [fd]
    try:
        dirs += [os.path.join(fd, n) for n in os.listdir(fd) if n.startswith("out-")]
    except OSError:
        pass
    removed = 0
    for d in dirs:
        for name in ("dropped_by_user", "stopped_by_user"):
            p = os.path.join(d, name)
            try:
                if os.path.islink(p) or not os.path.isfile(p):
                    continue
                if name == "stopped_by_user":
                    with open(p, encoding="utf-8", errors="replace") as f:
                        if not DROP_ACTION_RE.search(f.read(65536)):
                            continue
                os.unlink(p)
                removed += 1
            except OSError:
                pass
    return removed


def _marker_round_epoch(text):
    """从用户停活/取消标记里读 round 令牌和 epoch 秒（支持浮点秒；老标记没有就返回空/0.0）。"""
    mr = re.search(r"(?m)^\s*(?:round|轮次)\s*[:：]\s*(\S+)", text or "", re.I)
    me = re.search(r"(?m)^\s*(?:epoch|时间戳)\s*[:：]\s*(\d+(?:\.\d+)?)", text or "", re.I)
    return (mr.group(1).strip() if mr else "", float(me.group(1)) if me else 0.0)


def _current_round_id(root, job, outcome, info):
    r = str((info or {}).get("round") or "").strip()
    if r:
        return r
    out = (outcome or {}).get("out") or ""
    if out:
        t = read_text(os.path.join(out, "round")).strip()
        if t:
            return t
    return read_text(os.path.join(root, "_tmp", "factory", job, "round")).strip()


def _drop_marker_is_current(path, text, cur_round, started):
    """标记是不是本轮写的：有 round 令牌先按令牌核，并且 epoch/mtime 必须 >= 本轮 started；
    新式浮点 epoch 按浮点比；旧式整秒 epoch 同整数秒时回退看高精度 mtime；无 epoch 时按 mtime。"""
    mr, _epoch = _marker_round_epoch(text)
    if cur_round and mr and mr != cur_round:
        return False
    if started <= 0:
        return bool(cur_round and mr and mr == cur_round)
    try:
        mtime = os.path.getmtime(path)
    except OSError:
        return False
    me = re.search(r"(?m)^\s*(?:epoch|时间戳)\s*[:：]\s*(\d+(?:\.\d+)?)", text or "", re.I)
    if me:
        raw = me.group(1)
        if "." in raw:
            return float(raw) >= started
        e_int = int(raw)
        s_int = int(started)
        if e_int < s_int:
            return False
        if e_int > s_int:
            return True
        return float(mtime) >= started
    return float(mtime) >= started


def dropped_by_user(root, job, outcome, info, fac_rc=None):
    """--drop 取消标记：只认本次运行 out 目录里本轮写的 dropped_by_user，或 stopped_by_user 写着“动作：drop”。
    按 round 令牌或 epoch/mtime >= 本轮 started 隔离旧轮；不看退出码：--drop 连已经跑完的这轮也取消、不回队。"""
    cur_round = _current_round_id(root, job, outcome, info)
    try:
        started = float((info or {}).get("started") or 0)
    except (TypeError, ValueError):
        started = 0.0
    for d in _user_marker_paths(root, job, outcome, info):
        for name in ("dropped_by_user", "stopped_by_user"):
            path = os.path.join(d, name)
            if os.path.islink(path) or not os.path.isfile(path):
                continue
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    text = f.read(65536)
            except OSError:
                continue
            if name == "stopped_by_user" and not DROP_ACTION_RE.search(text):
                continue
            if _drop_marker_is_current(path, text, cur_round, started):
                return True
    return False


def _drop_marker_paths(root, job):
    """这件活目录及 out-*/ 里当前算数的 --drop 标记（普通 stopped_by_user 不算）。"""
    fd = os.path.join(root, "_tmp", "factory", job)
    dirs = [fd]
    try:
        dirs += [os.path.join(fd, n) for n in sorted(os.listdir(fd)) if n.startswith("out-")]
    except OSError:
        pass
    out = []
    for d in dirs:
        for name in ("dropped_by_user", "stopped_by_user"):
            p = os.path.join(d, name)
            try:
                if os.path.islink(p) or not os.path.isfile(p):
                    continue
                if name == "stopped_by_user":
                    with open(p, encoding="utf-8", errors="replace") as f:
                        if not DROP_ACTION_RE.search(f.read(65536)):
                            continue
                out.append(p)
            except OSError:
                continue
    return out


def _brief_mtime_ns(root, job):
    p = os.path.join(queue_dir(root), job, "brief.md")
    try:
        if os.path.islink(p):
            return None
        return os.stat(p).st_mtime_ns
    except OSError:
        return None


def _markers_older_than_brief(markers, brief_ns):
    """新任务书严格晚于所有旧 --drop 标记时才算重新入队；任一个标记更新或读不到都保守不算。"""
    if brief_ns is None or not markers:
        return False
    for p in markers:
        try:
            if brief_ns <= os.stat(p).st_mtime_ns:
                return False
        except OSError:
            return False
    return True


def _brief_requeued_after_drop(root, job):
    """队列里这份任务书是 --drop 之后才重新入队的：有旧的取消标记，且任务书比所有标记都晚。
    它不是在跑那轮出队前留下的自己那份，去重不得删。"""
    brief_ns = _brief_mtime_ns(root, job)
    if brief_ns is None:
        return False
    return _markers_older_than_brief(_drop_marker_paths(root, job), brief_ns)


def _reset_dropped_steps(st, job):
    """把被同 job 取消的 DROPPED 检查步恢复成待跑：删掉旧占位的 dropped_job、补回 job，并放开结论。"""
    checks = (st or {}).get("checks") if isinstance(st, dict) else None
    if not isinstance(checks, dict):
        return False
    changed = False
    for t in list(checks):
        plan = checks.get(t)
        if not isinstance(plan, dict):
            continue
        steps = plan.get("steps")
        if not isinstance(steps, dict):
            continue
        reset_plan = False
        for step in list(steps):
            x = steps.get(step)
            if not isinstance(x, dict) or x.get("status") != "DROPPED":
                continue
            owner = x.get("dropped_job") or x.get("job")
            if owner != job:
                continue
            x["job"] = job
            x.pop("dropped_job", None)
            x["status"] = ""
            x["why"] = ""
            reset_plan = True
            changed = True
        if reset_plan:
            plan["said"] = False
    return changed


def _clear_requeued_drop(root, job, st=None):
    """显式入队（fac add）或同 job 重新入队：清掉旧 --drop 标记并恢复 DROPPED 步，不碰新任务书。"""
    own_state = st is None
    if own_state:
        st = None
        sp = os.path.join(root, ".factory", "pump", "state.json")
        if not os.path.islink(sp) and os.path.isfile(sp):
            st = load_state(root)
    if isinstance(st, dict) and job in (st.get("inflight") or {}):
        # 这件上一轮还没收（还在跑，或跑完了泵还没收）：--drop 的标记要留给收尸那一眼认，旧轮才按取消收口。
        # 现在删了，旧轮的 PASS 就被当成这一轮的结果。标记和 DROPPED 步等收口后下一拍 requeue_cleared_dropped 清，新任务书留在队列里
        return False
    changed = False
    for mp in _drop_marker_paths(root, job):
        try:
            os.unlink(mp)
            changed = True
        except OSError:
            pass
    if isinstance(st, dict) and _reset_dropped_steps(st, job):
        changed = True
    if own_state and changed:
        try:
            save_state(root, st)
        except Exception:
            pass
    return changed


def clear_dropped_job(root, st, job):
    """--drop 收尾：取消的检查步保留占位并标 DROPPED，作者活本身被取消才清整个 checks[t]；
    队列里若已有晚于旧 drop 标记的新任务书则留着，绝不误删新入队。"""
    for key in ("suspended", "waiting"):
        try:
            (st.get(key) or {}).pop(job, None)
        except Exception:
            pass
    checks = st.get("checks")
    if isinstance(checks, dict):
        thing = thing_of(job)
        for t in list(checks):
            plan = checks.get(t)
            if not isinstance(plan, dict):
                continue
            is_author = plan.get("author_job") == job or (not plan.get("author_job") and t == thing and t == job)
            if is_author:
                checks.pop(t, None)
                continue
            steps = plan.get("steps")
            if not isinstance(steps, dict):
                continue
            for step in list(steps):
                x = steps.get(step)
                if not isinstance(x, dict):
                    continue
                if x.get("job") != job and x.get("dropped_job") != job:
                    continue
                x["status"] = "DROPPED"
                x["why"] = "用户 --drop 取消"
                x["dropped_job"] = job
                x.pop("job", None)
    qdir = os.path.join(queue_dir(root), job)
    keep_queue = False
    if os.path.isfile(os.path.join(qdir, "brief.md")):
        markers = _drop_marker_paths(root, job)
        brief_ns = _brief_mtime_ns(root, job)
        # 没有可比的取消标记就不动队列：开跑时任务书已出队，队列里这份只能是之后重新入队的
        keep_queue = not markers or _markers_older_than_brief(markers, brief_ns)
    if not keep_queue:
        if os.path.isfile(os.path.join(qdir, "brief.md")):
            try:
                placing.guard_remove(root, qdir)
            except Exception:
                pass
        # 显式取消，没有别人正往里写：没有任务书以后目录真是空的就当场清，不等 scan_queue 的宽限；里面还有文件的一个不动，不递归误删
        _clean_empty_queue_dir(root, job)


def _read_tail_text(path, limit=4000):
    try:
        with open(path, "rb") as f:
            f.seek(0, os.SEEK_END)
            size = f.tell()
            f.seek(max(0, size - int(limit)))
            return f.read().decode("utf-8", "replace")
    except OSError:
        return ""


def author_wip_incomplete(root, job, wt, out_dir, before_head=""):
    """确定性半成品/中途中断检测：分支顶上是 WIP 抢救提交，或尾部畸形截断且无有效结论。返回 (bool, reason)。"""
    head, title = "", ""
    if wt:
        try:
            pr = subprocess.run(["git", "-C", wt, "log", "-1", "--format=%H%x00%s"], capture_output=True, text=True, timeout=10)
            if pr.returncode == 0 and pr.stdout:
                parts = pr.stdout.rstrip("\n").split("\x00", 1)
                head = parts[0].strip()
                title = parts[1].strip() if len(parts) > 1 else ""
        except (OSError, subprocess.TimeoutExpired):
            pass
    # 分支顶上还是 WIP 抢救提交就算没交卷，不看它在不在派工基线之前：自动重派那一轮的基线就是上一轮的 WIP 提交，
    # 第二轮什么都没提交时它既在基线上、也在顶上，照旧是没交卷
    if title.startswith("fac 在被掐断时替工人保存："):
        return True, "作者未正常提交，触发自动 WIP 保存，未送审验"
    if out_dir:
        tail = _read_tail_text(os.path.join(out_dir, "stdout.txt"), 4000)
        if "</｜DSML｜" in tail:
            has_pass = False
            try:
                res = forms.valid_form_result(out_dir)
                if isinstance(res, dict) and res.get("status") == "PASS":
                    has_pass = True
            except Exception:
                has_pass = False
            if not has_pass:
                try:
                    prose = forms.prose_conclusion(os.path.join(out_dir, "stdout.txt"))
                    if isinstance(prose, dict) and prose.get("verdict") == "YES":
                        has_pass = True
                except Exception:
                    pass
            if not has_pass:
                return True, "作者未正常提交，输出畸形截断（</｜DSML｜）且无有效 PASS 结论，未送审验"
    return False, ""


def reap_dropped_checks(root, st):
    """兜底收口排着的检查步：待跑的 step 对应 job 有本轮 --drop 标记（队列还在但任务书不晚于标记，或已不在队列且不在跑），
    按 clear_dropped_job 保留占位标 DROPPED。没有标记的、或已重新入队新任务书的步不误清。"""
    checks = st.get("checks")
    if not isinstance(checks, dict):
        return []
    queued = scan_queue(root)
    inflight = st.get("inflight") or {}
    jobs = []
    for t in sorted(checks):
        plan = checks.get(t)
        if not isinstance(plan, dict):
            continue
        steps = plan.get("steps")
        if not isinstance(steps, dict):
            continue
        for step in sorted(steps):
            x = steps.get(step)
            if not isinstance(x, dict) or x.get("status", "") != "":
                continue
            job = str(x.get("job") or x.get("dropped_job") or "")
            if not job or job in inflight or job in jobs:
                continue
            markers = _drop_marker_paths(root, job)
            if not markers:
                continue
            if job in queued and _markers_older_than_brief(markers, _brief_mtime_ns(root, job)):
                continue
            if step == "CI":
                # CI 不进队列，没有任务书可比：检查表比取消标记新，标记就是上一轮 fac stop <活>-ci --drop 留下的，不是这一轮的取消，不收口
                try:
                    planned_ns = int(float(plan.get("planned") or 0) * 1e9)
                except (TypeError, ValueError):
                    planned_ns = 0
                if planned_ns and _markers_older_than_brief(markers, planned_ns):
                    continue
            jobs.append(job)
    for job in jobs:
        clear_dropped_job(root, st, job)
        print("收：{} 已被用户 --drop 取消（排队检查活），清掉挂起的检查步".format(job), flush=True)
    return jobs


def requeue_cleared_dropped(root, st):
    """队列里重新出现的 brief.md（mtime 晚于旧 drop 标记，或旧标记已由 fac add 清掉）：清旧标记、
    把 DROPPED 步重置等待新一轮并放开 plan["said"]，绝不删新任务书。还在跑、还没收尸的那一轮不动：它的标记要留给收尸认。"""
    queued = scan_queue(root)
    changed = False
    for job in sorted(queued):
        if job in (st.get("inflight") or {}):
            continue   # 这一轮还没收尸：--drop 标记要留给收尸那一眼认（旧轮按取消收口），收口后的下一拍再清标记、重置这一步
        brief_ns = _brief_mtime_ns(root, job)
        if brief_ns is None:
            continue
        markers = _drop_marker_paths(root, job)
        if markers:
            if not _markers_older_than_brief(markers, brief_ns):
                continue
            ok = True
            for mp in markers:
                try:
                    os.unlink(mp)
                except OSError:
                    ok = False
            if not ok:
                continue
            changed = True
        if _reset_dropped_steps(st, job):
            changed = True
    if changed:
        try:
            save_state(root, st)
        except Exception:
            pass
    return changed


SESSION_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:-]{7,127}$")


def _engine_is_claude(engine):
    return str(engine or "").strip().lower().split("-")[0] == "claude"


def _path_inside_out(path, out):
    """真实路径严格位于 out-* 目录内，且路径本身不是软链接。"""
    try:
        if not path or not out or os.path.islink(path):
            return False
        rp, ro = os.path.realpath(path), os.path.realpath(out)
        return rp != ro and rp.startswith(ro.rstrip(os.sep) + os.sep)
    except OSError:
        return False


def _safe_session_file(path, out):
    if not isinstance(path, str) or not path or not os.path.isabs(path):
        return False
    if any(ord(c) < 32 or ord(c) == 127 for c in path):
        return False
    if os.path.islink(path) or not _path_inside_out(path, out):
        return False
    try:
        return os.path.isfile(path)
    except OSError:
        return False


def _read_safe_session_pointer(out):
    """读 $out/session_path 前先核对边界：指针非空、非软链、在 out 内，路径不含控制字符。"""
    p = os.path.join(out, "session_path")
    if not _safe_session_file(p, out):
        return ""
    try:
        if os.path.getsize(p) <= 0:
            return ""
        with open(p, encoding="utf-8", errors="replace") as f:
            line = (f.readline() or "").strip()
    except OSError:
        return ""
    if not line or any(ord(c) < 32 or ord(c) == 127 for c in line):
        return ""
    return line


def record_author_session(root, st, job, thing, info, outcome, fac_rc):
    """作者收尾：先按边界核对 worker 产出的会话，再登记进 sessions.json；envfail/quota/外部超时/停活信号不计会话连错。
    续接/分叉失败时 worker 可能不写 session_path/session.jsonl，回落到本轮登记的 session_ref 记连错，防熔断失效。"""
    try:
        engine = str((info or {}).get("engine") or "")
        out = (outcome or {}).get("out") or os.path.join(root, "_tmp", "factory", job, "out-" + engine)
        out = os.path.abspath(out)
        sp = ""
        canon = os.path.join(out, "session.jsonl")
        if _safe_session_file(canon, out):
            sp = os.path.realpath(canon)
        else:
            txt = _read_safe_session_pointer(out)
            if txt:
                if os.path.isabs(txt):
                    if _safe_session_file(txt, out):
                        sp = os.path.realpath(txt)
                elif _engine_is_claude(engine) and SESSION_ID_RE.match(txt) and not txt.startswith("."):
                    sp = txt
                else:
                    cand = os.path.join(out, txt)
                    if _safe_session_file(cand, out):
                        sp = os.path.realpath(cand)
        envfail = read_text(os.path.join(out, "envfail")).strip()
        rc = (outcome or {}).get("rc")
        handover = read_text(os.path.join(out, "handover.md"))
        timeout = rc == 124 or fac_rc == 124
        if not timeout:
            timeout = bool(re.search(r"(?m)^- 怎么停的：cutoff\s*$", handover))
        stopped = fac_rc in (129, 130, 143) or rc in (129, 130, 143)
        if not stopped:
            stopped = bool(re.search(r"(?m)^- 怎么停的：stopped\s*$", handover))
        user_stopped = stopped_by_user(root, job, outcome, info, fac_rc)
        quota = bool((outcome or {}).get("quota"))
        if not quota and not (rc == 0 and fac_rc in (0, None)):
            for mk in ("cooldown", "quota-exhausted.txt", "ratelimit.txt"):
                try:
                    if os.path.getsize(os.path.join(out, mk)) > 0:
                        quota = True
                        break
                except OSError:
                    pass
        neutral = bool(envfail) or quota or timeout or stopped or user_stopped
        ok = fac_rc in (0, None) and rc in (0, None) and not envfail and not quota and not timeout and not stopped and not user_stopped
        mode = str((info or {}).get("session_mode") or "")
        if not sp:
            ref = str((info or {}).get("session_ref") or "").strip()
            if ref and not ok and not neutral:
                session_reuse.record_outcome(root, job=job, thing=thing, engine=engine, ok=False,
                                             mode_name=mode or "cold", session_ref=ref, count_error=True)
            return {}
        rec = session_reuse.record_session(root, job=job, thing=thing, role="作者", engine=engine,
                                           path=sp, outdir=out, mode_name=mode, ok=ok, count_error=not neutral)
        if rec and ok:
            st.setdefault("author_session", {})[thing] = {"path": sp, "mode": rec.get("mode") or mode, "ts": time.time()}
        return rec
    except Exception as e:
        print("收：{} 会话记录没记上：{}".format(job, compact(str(e), 160)), flush=True)
        return {}


CI_ARCHIVE_NAMES = (forms.RESULT_NAME, "ci.log", "check.log", "stdout.txt", "rc", "round")

# 归档结果表里指向本轮日志的路径：只认完整的一个路径段 out-ci/ci.log、out-ci/check.log（斜杠、反斜杠都认），
# 前后都不能紧挨着路径或文件名字符——out-ci/ci.log.bak、checkout-ci/ci.log 是别的文件，原样保留
_CI_LOG_REF = re.compile(r"(?<![A-Za-z0-9_\-])out-ci([\\/])(ci\.log|check\.log)(?![A-Za-z0-9_.\-/\\])")


def _ci_archive_name(ts, n, name):
    return "%s-%s" % (ts, name) if n == 0 else "%s-%d-%s" % (ts, n, name)


def _rewrite_ci_log_refs(value, archived):
    """归档结果表里的 out-ci/ci.log、out-ci/check.log 指到同批归档后的真实文件；别的字段原样保留。
    按路径边界整段匹配，不做子串替换：out-ci/ci.log.bak 这类只是前缀相同的路径不改。"""
    if isinstance(value, dict):
        return {k: _rewrite_ci_log_refs(v, archived) for k, v in value.items()}
    if isinstance(value, list):
        return [_rewrite_ci_log_refs(v, archived) for v in value]
    if not isinstance(value, str):
        return value

    def _one(m):
        base = archived.get(m.group(2))
        return "out-ci{}old{}{}".format(m.group(1), m.group(1), base) if base else m.group(0)
    return _CI_LOG_REF.sub(_one, value)


def _archive_old_ci(out):
    """重跑 CI 前把上一轮 out-ci 里非空的 result.json / ci.log / check.log / stdout.txt / rc / round 留到 out-ci/old/；
    同一批用同一个时间戳和冲突序号、不覆盖已有归档；result.json 里指向本轮 ci.log/check.log 的路径改指归档后的真路径。
    归档失败只跳过（不阻断重跑），调用方随后照常清理当前路径。返回 {"ts","n","files"}，files 是原文件名到归档路径。"""
    old = os.path.join(out, "old")
    rows = []
    for name in CI_ARCHIVE_NAMES:
        src = os.path.join(out, name)
        try:
            if not os.path.isfile(src) or os.path.getsize(src) <= 0:
                continue
            with open(src, "rb") as f:
                rows.append((name, f.read()))
        except Exception:
            continue
    if not rows:
        return {"ts": "", "n": 0, "files": {}}
    try:
        os.makedirs(old, exist_ok=True)
    except Exception:
        return {"ts": "", "n": 0, "files": {}}
    ts = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
    temps = []
    try:
        for name, data in rows:
            tmp = os.path.join(old, ".tmp-%s-%d-%d" % (name, os.getpid(), time.time_ns()))
            with open(tmp, "wb") as f:
                f.write(data)
            temps.append((name, tmp))
        files = {}
        n = 0
        while n <= 10000:
            made = []
            try:
                for name, tmp in temps:
                    base = _ci_archive_name(ts, n, name)
                    dst = os.path.join(old, base)
                    os.link(tmp, dst)
                    made.append(dst)
                    files[name] = dst
                break
            except FileExistsError:
                files = {}
                for dst in made:
                    try:
                        os.unlink(dst)
                    except OSError:
                        pass
                n += 1
        else:
            return {"ts": ts, "n": n, "files": {}}
    except Exception:
        return {"ts": ts, "n": 0, "files": {}}
    finally:
        for _name, tmp in temps:
            try:
                os.unlink(tmp)
            except OSError:
                pass
    archived_logs = {name: os.path.basename(files[name]) for name in ("ci.log", "check.log") if name in files}
    res_path = files.get(forms.RESULT_NAME)
    if res_path and archived_logs:
        try:
            data, _err = forms.load_json_file(res_path)
            if isinstance(data, dict):
                fixed = _rewrite_ci_log_refs(data, archived_logs)
                tmp = res_path + ".tmp-%d-%d" % (os.getpid(), time.time_ns())
                with open(tmp, "w", encoding="utf-8") as f:
                    f.write(forms.canonical(fixed) + "\n")
                os.replace(tmp, res_path)
        except Exception:
            try:
                os.unlink(tmp)
            except Exception:
                pass
    return {"ts": ts, "n": n, "files": files}


def ci_main(root, thing):
    """CI 那道：把作者工作树的 HEAD 推到一条临时检查分支（前缀 FAC_CI_PREFIX，缺省 fac-check/；只给 CI 用，跑完删，不碰主线、不建合并请求），
    等结果，删分支。同一条红了先重跑没过的那一片一次；一步没跑就被取消（排队超时）算没跑，自动重跑最多 2 次。
    推上去 3 分钟还看不到一趟在跑的，记“CI 没触发”（要工作流放行哪种分支名），不算绿、不干等。进度记在 ci.json，中途被杀重起接着等，不重推。
    单件增量（scripts/impact.py 的 compute_plan 说 mode=incremental，项目又有办法只跑受影响的节）：不推 GitHub，在按这个提交新建的全新检出里
    逐节跑清单里的 tests，跑完删检出；耗时、跑了哪些记进 _tmp/factory/metrics-incremental.jsonl。碰了核心、跨平台文件、超 12 个文件、FAC_INCR_CI=off、
    熔断跳着、推不出必测的节，照旧走下面的全量；合批、发版、主线推送不从这里走，永远全量。全量跑完也记一笔，抓到增量放过的提交失败就记漏检，
    够条件熔断（结果表的 incr 里带着，泵收的时候叫醒主控）。
    早停：同一件事的审查或验收已经判了没过（state.json 的检查表里 FAIL、或判了阻断问题），这件横竖要返工，CI 不等结果、红了也不重跑，写 SKIP。
    结果写成 out-ci/result.json，和工人交的一个格式（source=factory，forms.py 认）。"""
    job = thing + SUFFIX_OF["CI"]
    fd = os.path.join(root, "_tmp", "factory", job)
    out = os.path.join(fd, "out-ci")
    os.makedirs(out, exist_ok=True)
    wt = author_tree(root, thing)
    sp = os.path.join(fd, "ci.json")
    st, _err = forms.load_json_file(sp)
    if not isinstance(st, dict):
        st = {}
    round_id, sha, br, pushed, rid = "", "", "", False, ""
    pref = ci_prefix(root)
    cur_jobs, cur_log, cur_conclusion = [], None, ""
    archived = _archive_old_ci(out)   # 上一轮的非空表/日志/ stdout / rc / round 先留到 out-ci/old/，归档失败也不挡这一轮
    for stale in CI_ARCHIVE_NAMES:
        try:
            os.unlink(os.path.join(out, stale))   # 留档后拿掉上一轮的表/日志/输出/退出码/轮次，收的时候只认这一次的
        except OSError:
            pass
    archived_logs = []
    for name in ("ci.log", "check.log"):
        p = (archived.get("files") or {}).get(name, "")
        if p and os.path.isfile(p):
            archived_logs.append(os.path.relpath(p, root))
    placeholder = CI_PLACEHOLDER + "\n"
    if archived_logs:
        placeholder += "上一轮日志已归档：{}\n".format("、".join(archived_logs))
    try:
        forms.atomic_write(os.path.join(out, "stdout.txt"), placeholder)
    except Exception:
        pass   # 占位写不上不挡这一轮：它只是中途 --drop 时不留上一轮悬空指针

    def save():
        forms.atomic_write(sp, forms.canonical(st) + "\n")

    def finish(status, why, notes="", findings=None, rc=0, incr=None):
        nonlocal cur_log, cur_jobs
        why = compact(why, 200)
        logrel = ""
        if status in ("FAIL", "ENV") and (rid or pushed):   # 只有走了远端 GitHub CI 才取/落 ci.log；本地增量 CI 与 FAC_CHECK 有自己的 check.log
            if cur_log is None or (not cur_log and rid):
                cur_log = ci_fetch_log(root, rid)
            jrows = cur_jobs or (ci_jobs(root, rid) if rid else [])
            cur_jobs = jrows
            p = ci_write_failure_log(out, status, why, rid, jrows, cur_conclusion, cur_log)
            logrel = os.path.relpath(p, root)
            notes = (notes + "；" if notes else "") + "失败日志：{}".format(logrel)
            why = compact(why + "；失败日志：{}".format(logrel), 320)
        if status in ("FAIL", "ENV", "SKIP") or pushed:
            bad = ci_cleanup_remote(wt, pref, thing, br, pushed=pushed)
            if bad:
                notes = (notes + "；" if notes else "") + bad
        ci_write(out, job, round_id, sha, status, why, notes, findings or [], rc, incr=incr, log_path=logrel)
        st["done"] = status
        save()
        print("CI：{} {}".format(status, why), flush=True)
        return rc

    try:
        p = subprocess.run(["git", "-C", wt, "rev-parse", "HEAD"], capture_output=True, text=True, timeout=20)
        sha = (p.stdout or "").strip()
    except (OSError, subprocess.TimeoutExpired):
        sha = ""
    if not forms.hexok(sha):
        return finish("ENV", "取不到 {} 的提交号".format(wt), rc=3)
    round_id = "ci-" + sha[:12]
    old_run = str(st.get("run_id") or "") if st.get("sha") and st.get("sha") != sha else ""
    if old_run:
        ci_cancel(root, old_run)   # 新轮次覆盖旧 ci/ 跑次：旧提交的远端 run 若还在跑，同步尽力取消释放并发槽
    if st.get("sha") != sha:
        st = {"sha": sha}
    if st.get("prefix") != pref and (not st.get("branch") or not st["branch"].startswith(pref)):
        st["branch"] = ""
    br = st.get("branch") or "{}{}-{}".format(pref, thing, sha[:8])
    st.update({"sha": sha, "branch": br, "prefix": pref, "done": ""})
    save()
    t0 = time.time()

    def other_failed():
        return judge_failed(load_state(root), thing)

    def in_checkout(fn):
        """按这个提交新建一份全新检出，在里面跑 fn(检出目录)，跑完删检出（建不出、fn 崩了也删）。"""
        g = os.path.join(root, "_tmp", "wt-cicheck-" + thing)
        subprocess.run(["git", "-C", root, "worktree", "add", "-q", "--detach", g, sha], capture_output=True, timeout=120)
        try:
            if not os.path.isdir(g):
                return 2, "全新检出建不出"
            return fn(g)
        finally:
            subprocess.run(["git", "-C", root, "worktree", "remove", "--force", g], capture_output=True, timeout=120)

    def full_done(status, why, notes="", findings=None, rc=0, failed_tests=None):
        """全量跑完：记一笔指标账。全量抓到失败、而这个提交增量放过过：记漏检（escaped_at_full），够条件就跳熔断；
        建议补的映射写进结果表的附注，熔断跳了泵收的时候叫醒主控。"""
        incr = {}
        try:
            record_incr_metric(root, {"job": job, "sha": sha, "mode": "full", "ran_tests": [], "wall_s": int(time.time() - t0), "result": status, "escaped_at_full": False})
            if status == "FAIL":
                failed = failed_tests if failed_tests is not None else [f.get("where") for f in findings or [] if isinstance(f, dict)]
                sug = impact.record_full_outcome(root, sha, [str(x) for x in failed if x], files)
                if sug:
                    brk = impact.breaker_status(root)
                    incr = {"escaped_at_full": True, "suggestions": sug, "breaker": brk}
                    notes = (notes + "；" if notes else "") + "漏检：这个提交增量 CI 放过、全量抓到失败，把下面的映射补进 .factory/impact.json：" + json.dumps(sug, ensure_ascii=False)[:800]
                    if brk.get("tripped"):
                        why = why + "；增量熔断已跳：{}".format(brk.get("reason") or "")
        except Exception as e:   # 账没记上不影响这次 CI 的结论，但要让人看见
            notes = (notes + "；" if notes else "") + "指标账没记上：{}".format(compact(str(e), 160))
        return finish(status, why, notes, findings, rc, incr=incr)

    def incr_run(tmpl, tests):
        """单件增量：只跑清单里的节，一项一次，都在全新检出里（同 FAC_CHECK 那条路）。合批、发版、主线推送不从这里走，永远全量。
        耗时、跑了哪些、结果记进 _tmp/factory/metrics-incremental.jsonl（scripts/impact.py）。
        单节/整体超时（退出码 124）归 ENV（本地增量 CI 超时，非代码失败）走重试通道；并发受 FAC_INCR_CI_MAX 软上限控制。"""
        blocks, ran, bad, timed_out = [], [], [], []
        limit = ci_env_float("FAC_INCR_TIMEOUT_S", INCR_TIMEOUT_S)

        def go(g):
            for t in tests:
                try:
                    q = subprocess.run(["bash", "-euo", "pipefail", "-c", impact.render(tmpl, t)], cwd=g, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=limit)
                    rc, log = q.returncode, q.stdout.decode("utf-8", "replace")
                except subprocess.TimeoutExpired as e:
                    outb = e.stdout if e.stdout is not None else b""
                    rc, log = 124, "跑了超过 {} 秒，停了\n".format(int(limit)) + (outb.decode("utf-8", "replace") if isinstance(outb, bytes) else str(outb))
                except OSError as e:
                    rc, log = 2, "起不来：{}".format(e)
                if rc == 124:
                    timed_out.append(str(t))
                (ran if rc == 0 else bad).append(str(t))
                blocks.append((str(t), rc, "== {} 退出 {}\n{}\n".format(t, rc, log)))
            return (1 if bad else 0), "".join(b[2] for b in blocks)

        with IncrCiSlot(root):
            rc, log = in_checkout(go)
        secs = int(time.time() - t0)
        if log == "全新检出建不出":
            return finish("ENV", "增量 CI 的全新检出建不出", rc=3)
        forms.atomic_write(os.path.join(out, "check.log"), log[-40000:])
        note = "增量（{}）；日志在 {}/check.log".format(iplan.get("reason") or "", os.path.relpath(out, root))
        try:
            record_incr_metric(root, {"job": job, "sha": sha, "mode": "incremental", "tests": [str(t) for t in tests], "ran_tests": ran + bad, "wall_s": secs,
                                      "result": "ENV" if timed_out else ("PASS" if rc == 0 else "FAIL"),
                                      "escaped_at_full": False, "reason": iplan.get("reason") or "",
                                      "graph_tests": [str(t) for t in (iplan.get("graph_tests") or [])],
                                      "graph": iplan.get("graph") if isinstance(iplan.get("graph"), dict) else {"provider": "none", "fresh": False}})
        except OSError as e:
            note += "；指标账没记上：{}".format(compact(str(e), 160))
        if timed_out:
            return finish("ENV", "本地增量 CI 超时，非代码失败：{}（超过 {} 秒，退出 124）".format("、".join(timed_out), int(limit)), note, rc=3)
        if rc == 0:
            return finish("PASS", "增量 CI 过：{}，用时 {} 秒".format("、".join(ran), secs), note)
        tail = next((b[2] for b in reversed(blocks) if b[1]), "")
        findings = [{"id": "F1", "criterion": "", "severity": "中", "category": "逻辑", "where": "、".join(bad) or "增量 CI",
                     "what": compact(tail[-1500:], 600), "expect": "这些节要过"}]
        return finish("FAIL", "增量 CI 没过：{}".format("、".join(bad) or "跑不了"), note, findings)

    try:
        iplan = impact.compute_plan(root, wt)
    except Exception as e:   # 影响面算不出来不能当成“不用测”：照全量走
        iplan = {"mode": "full", "reason": "影响面算不出来（{}），全量".format(compact(str(e), 160))}
    files = iplan.get("changed_files") or []
    tmpl, tests = impact.runner_for(root, wt, iplan)
    if tmpl:
        return incr_run(tmpl, tests)
    forge, check, wf = forge_of(root), proj_config(root, "FAC_CHECK"), proj_config(root, "FAC_CI_WORKFLOW")
    if forge != "github" or (not wf and not has_ci(root, wt)):
        if not check:
            return finish("SKIP", "项目没有 CI：没接 GitHub、没有工作流、也没配 FAC_CHECK，跳过")
        def fac_check(g):
            limit = ci_env_float("FAC_INCR_TIMEOUT_S", INCR_TIMEOUT_S)
            try:
                p = subprocess.run(["bash", "-euo", "pipefail", "-c", check], cwd=g, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=limit)
                return p.returncode, p.stdout.decode("utf-8", "replace")
            except subprocess.TimeoutExpired as e:
                outb = e.stdout if e.stdout is not None else b""
                return 124, "跑了超过 {} 秒，停了\n".format(int(limit)) + (outb.decode("utf-8", "replace") if isinstance(outb, bytes) else str(outb))
        rc, log = in_checkout(fac_check)
        forms.atomic_write(os.path.join(out, "check.log"), log[-40000:])
        if rc == 124:
            return full_done("ENV", "本地增量 CI 超时，非代码失败：FAC_CHECK 退出 124", "日志在 {}/check.log".format(os.path.relpath(out, root)), rc=3)
        if rc == 0:
            return full_done("PASS", "FAC_CHECK 过了", "日志在 {}/check.log".format(os.path.relpath(out, root)))
        return full_done("FAIL", "FAC_CHECK 退出 {}".format(rc), "日志在 {}/check.log".format(os.path.relpath(out, root)),
                         [{"id": "F1", "criterion": "", "severity": "中", "category": "逻辑", "where": "FAC_CHECK", "what": compact(log[-1500:], 600), "expect": "全量检查要过"}], failed_tests=["FAC_CHECK"])
    try:
        p = subprocess.run(["git", "-C", wt, "push", "-q", "-f", "origin", "HEAD:refs/heads/" + br], capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired):
        p = None
    if p is None or p.returncode != 0:
        return finish("ENV", "临时检查分支 {} 推不上去：{}".format(br, compact((p.stderr if p else "") or "push 没跑完", 160)), rc=3)
    pushed = True
    note = ""
    poll = ci_env_float("FAC_CI_POLL_S", CI_POLL_S)
    wait = ci_env_float("FAC_CI_WAIT_S", CI_WAIT_S)
    trig = ci_env_float("FAC_CI_TRIGGER_S", ci_env_float("FAC_CI_TRIGGER_WAIT_S", CI_TRIGGER_WAIT_S))
    deadline = time.time() + wait
    trigger_deadline = time.time() + trig
    # push 本身可能已触发工作流（如 on.push.branches 放行 ci/**）：先等片刻查一次，没触发才补 workflow_dispatch，避免 push 与 workflow_dispatch 撞 concurrency 互相取消
    dispatched = False
    time.sleep(min(8.0, poll))
    jq = '.[] | select(.headSha=="%s") | (.databaseId|tostring)+" "+.status+" "+(.conclusion//"")' % sha
    settle = 0.0   # 刚发了重跑：等它从“完了”变回“在跑”再接着等
    while True:
        _grc, raw_rows = ci_gh(root, ["run", "list", "--branch", br, "-L", "10", "--json", "databaseId,headSha,status,conclusion", "-q", jq])
        cand_rows = [x.strip() for x in (raw_rows or "").splitlines() if x.strip()]
        # 同一提交多趟并行/前后触发时，优先盯仍在跑或已成功的，不拿被顶掉的 cancelled 误判整趟没跑成
        row = next((x for x in cand_rows if not x.endswith(" cancelled")), cand_rows[0] if cand_rows else "")
        rid, rstatus, conclusion = "", "", ""
        if row:
            parts = row.split(None, 2)
            if len(parts) >= 2:
                rid, rstatus = parts[0], parts[1]
                conclusion = parts[2].strip() if len(parts) > 2 else ""
        now = time.time()
        if rid and st.get("run_id") != rid:
            st["run_id"] = rid
            save()
        # 早停：同一件事的审查或验收已经判了没过，这件横竖要返工，CI 不再干等、不再重跑红的
        if not (rstatus == "completed" and conclusion == "success") and other_failed():
            if rid:
                ci_cancel(root, rid)   # 已有远端 run_id：同步尽力取消，释放并发槽
            return finish("SKIP", "另一道已判失败，跳过冗余 CI 重跑：{}已经没过，不等 {} 的结果了".format(other_failed(), br), note, rc=0)
        if not rid or not rstatus:
            if wf and not dispatched:
                dispatched = True
                if ci_gh(root, ["workflow", "run", wf, "--ref", br])[0] != 0:
                    note = "工作流 {} 没触发出去".format(wf)
                time.sleep(poll)
                continue
            if now >= trigger_deadline:
                why = "CI 没触发：推上去 {} 分钟没看到 {} 上这个提交的一趟运行。工作流的 on.push.branches 要放行 {}** 这类分支（或按工作流改 .factory/config 的 FAC_CI_PREFIX，现在是 {}）；不算绿，不等了".format(
                    int(trig // 60) if trig >= 60 else 1, br, pref, pref)
                notes = "分支 {} 没触发 CI：要在工作流里放行 {}** 分支，或把 .factory/config 的 FAC_CI_PREFIX 改成工作流认的前缀".format(br, pref)
                findings = [{"id": "F1", "criterion": "", "severity": "中", "category": "逻辑", "where": "CI 触发",
                             "what": why, "expect": "工作流要放行 {}** 分支".format(pref)}]
                return finish("FAIL", why, notes, findings, rc=0)
            if now > deadline:
                if rid:
                    ci_cancel(root, rid)   # 超时收 ENV：先同步尽力取消远端 run，再删分支收尾，别让它白占并发槽
                return finish("ENV", "等了 {} 分钟没等到 {} 上这个提交的 CI 结果".format(int(wait // 60), br), note, rc=3)
            time.sleep(poll)
            continue
        if rstatus != "completed":
            if now > deadline:
                if rid:
                    ci_cancel(root, rid)   # 超时收 ENV：先同步尽力取消远端 run，再删分支收尾，别让它白占并发槽
                return finish("ENV", "等了 {} 分钟没等到 {} 上这个提交的 CI 结果".format(int(wait // 60), br), note, rc=3)
            time.sleep(poll)
            continue
        if settle and now < settle and conclusion != "success":
            time.sleep(poll)
            continue
        settle = 0.0
        if conclusion == "success":
            return full_done("PASS", "CI 过了", (note + "；" if note else "") + "临时检查分支 {} 的运行 {}".format(br, rid), rc=0)
        _grc, jobs = ci_gh(root, ["run", "view", rid, "--json", "jobs", "-q", CI_JOBS_JQ])
        jrows = [x.strip() for x in (jobs or "").splitlines() if x.strip()]
        names = [x.rsplit(" ", 2)[0] for x in jrows]
        all_notrun = bool(jrows) and all(x.endswith(" notrun") for x in jrows)
        cur_jobs, cur_conclusion = jrows, conclusion
        if all_notrun or conclusion == "cancelled":
            n = int(st.get("cancels", 0) or 0)
            if (all_notrun or conclusion == "cancelled") and n < AUTO_RETRIES:
                if ci_gh(root, ["run", "rerun", rid, "--failed"])[0] == 0:
                    st["cancels"] = n + 1
                    save()
                    print("CI：一步没跑就被取消（排队超时），算没跑，已重跑第 {} 次".format(n + 1), flush=True)
                    settle = time.time() + poll * 3 + 0.2
                    continue
            cur_log = ci_fetch_log(root, rid)
            return finish("ENV", "CI 排队被取消 {} 次，没跑成（不是没过）：{}".format(n + 1, "、".join(names) or conclusion or "没有作业"), note, rc=3)
        if not st.get("reran"):
            if ci_gh(root, ["run", "rerun", rid, "--failed"])[0] == 0:
                st["reran"] = True
                save()
                print("CI：红了（{}），先重跑没过的那一片一次".format("、".join(names) or conclusion), flush=True)
                settle = time.time() + poll * 3 + 0.2
                continue
        _grc, failed = ci_gh(root, ["run", "view", rid, "--log-failed"], 60)
        cur_log = failed or ""
        lines = [x.strip() for x in (failed or "").splitlines() if re.search(r"FAIL|ERROR|Error|assert|##\[error\]", x)][:20]
        findings = [{"id": "F{}".format(i + 1), "criterion": "", "severity": "中", "category": "逻辑", "where": x.rsplit(" ", 2)[0],
                     "what": "CI 作业没过（{}）：{}".format(x.rsplit(" ", 2)[-2], "；".join(lines)[:400] or "日志里没认出失败处"), "expect": "这个作业要过"}
                    for i, x in enumerate(jrows)]
        if not findings:
            findings = [{"id": "F1", "criterion": "", "severity": "中", "category": "逻辑", "where": "CI",
                         "what": "CI 没过（{}）：{}".format(conclusion or "失败", "；".join(lines)[:400] or "日志里没认出失败处"), "expect": "CI 要过"}]
        return full_done("FAIL", "CI 没过：{}".format("、".join(names) or conclusion), (note + "；" if note else "") + "临时检查分支 {} 的运行 {}".format(br, rid), findings,
                         failed_tests=names or [conclusion or "CI"])

PUSH_FAIL_RE = re.compile(r"(?:敏感内容：)?\s*((?:[A-Za-z]:)?[A-Za-z0-9_./\\-]+\.[A-Za-z0-9_+-]+:\d+)(?=[:：\s]|$)")


def deterministic_push_failure(log, outcome):
    """失败结果是不是确定性推送失败（驱动打的“推送必败：”）：同时看泵日志和 out/driver-push.log。
    是就返回 {reason, push_line, hits, sensitive}，不是返回 None。"""
    out = outcome.get("out") or ""
    extra = read_text(os.path.join(out, "driver-push.log")) if out else ""
    text = "\n".join(x for x in (log, extra) if x)
    if "推送必败：" not in text:
        return None
    lines = [x.strip() for x in text.splitlines() if x.strip()]
    push_line = next((x for x in lines if "推送必败：" in x), "推送必败：")
    hits = []
    for m in PUSH_FAIL_RE.finditer(text):
        hit = m.group(1)
        if hit not in hits:
            hits.append(hit)
    hits = hits[:10]
    sensitive = "脱敏扫描命中" in text or "敏感内容：" in text
    reason = "推送必败：脱敏扫描命中敏感内容" if sensitive else placing.safe_text(push_line).strip()[:160]
    if hits:
        reason = placing.safe_text(reason + "（" + "、".join(hits[:3]) + "）").strip()[:160]
    return {"reason": reason, "push_line": placing.safe_text(push_line).strip()[:200], "hits": hits, "sensitive": sensitive}


def finalize_one(root, st, job, children, step_mode=False):
    """收一件跑完的活，按角色接下一步。要叫醒走 emit：老泵抛出去退出，--step 写事件由外层按级别兜。"""
    info = st["inflight"][job]
    pid = int(info.get("pid") or 0)
    proc = children.get(pid)
    st["inflight"].pop(job, None)
    children.pop(pid, None)
    fac_rc = launch_rc(root, job)
    if fac_rc is None and proc is not None:
        fac_rc = proc.returncode
    outcome = read_outcome(root, job, info.get("started", 0), info.get("round", ""))
    role = info.get("role", "")
    thing = thing_of(job)
    if not pump_owned(root, job, info):
        print("收：{} 是主会话自己派的，泵不接下一步".format(job), flush=True)
        return
    if info.get("ci"):
        finalize_ci(root, st, job, info, step_mode)   # CI 那道没有工人：结果只认它自己写的 result.json
        return
    if dropped_by_user(root, job, outcome, info, fac_rc):
        clear_dropped_job(root, st, job)
        print("收：{} 已被用户 --drop 取消，不再回队".format(job), flush=True)
        return
    if stopped_by_user(root, job, outcome, info, fac_rc):
        requeue_job(root, job)
        print("收：{} 被用户主动停活，不计为环境失败；任务书已放回队列".format(job), flush=True)
        return
    if role == "作者":
        record_author_session(root, st, job, thing, info, outcome, fac_rc)
    # 同一件同一句话 1 小时最多叫一次：这里不再忘掉事件去重账；新一轮结果不同，内容变了自然会再写
    log = log_since(root, job, info.get("log_offset", 0))
    if role == "作者":
        envout = outcome.get("out") or ""
        envwhy = compact(read_text(os.path.join(envout, "envfail")), 200) if envout else ""
        if placement_waited_out(outcome, log):
            # 排队超时也会留 envfail（fac run 排队到点退 75）：那是等位，不是拉回/清理失败，静默回队重试
            requeue_job(root, job)
            print("收：{} 竞争后放不下，回队等位（不占重派名额）".format(job), flush=True)
            return
        if envwhy:
            # 拉回失败：作者输出目录留了 envfail（远程 pull 没成，最新提交可能没取回来）。绝不拿旧提交排审查/验收/CI，任务回队挂着叫人
            st.setdefault("verdicts", {}).pop(thing, None)
            remove_ready(root, thing)
            (st.get("checks") or {}).pop(thing, None)
            requeue_job(root, job)
            emit(root, st, "拉回失败", "{} 的作者结果没拉回：{}；不排审查、验收、CI。任务书已放回队列，恢复远程结果后再起泵".format(job, envwhy),
                 job=job, level="suspend", step_mode=step_mode)
            return
    if info.get("superseded") and fac_rc == 75 and "已经换别家接手" in log:
        # 等额度时队列里的任务书改过了，泵删了等额度登记把这轮顶掉（dispatch_one）：不当失败、不当额度尽，
        # 不叫醒、不占环境失败/额度次数；队列里已经是新任务书，别用 _tmp 里那份旧的盖回去（不在队列里才补回，见下）。
        # 退出码和日志对不上（登记删掉之前它恰好醒了、自己接着跑完了）不走这条：照老办法按这一轮的结果收。
        print("收：{} 旧的一轮被改过的任务书顶了（不是失败、不是额度尽，不占重派名额），按改过的任务书接着派".format(job), flush=True)
        hold = (st.get("quota_hold") or {}).get(job) or {}
        if hold.get("hash") == info.get("brief_hash"):
            st["quota_hold"].pop(job, None)
        if not os.path.isfile(os.path.join(queue_dir(root), job, "brief.md")):
            requeue_job(root, job)   # 队列里那份被谁拿走了才补：补的只能是手头这份，不存在盖掉新任务书一说
        return
    if placement_waited_out(outcome, log):
        requeue_job(root, job)
        print("收：{} 竞争后放不下，回队等位（不占重派名额）".format(job), flush=True)
        return
    switches = st.setdefault("quota_switch", {})
    mid_quota_switch = fac_rc == 75 and ("恢复期间有别家能接" in log or "不在 fac run 里原地等" in log)
    if fac_rc == 75 and ("有别家能接" in log or "不在 fac run 里原地等" in log) and (not outcome.get("quota") or mid_quota_switch) and int(switches.get(job) or 0) < 1:
        # fac run 一开工就看见这家在歇、有别家能接，或 quota_wait 等到一半发现别家恢复：它不原地等，退 75 把活交回来。
        # 回队，下一轮选人看见冷却自己挑别家：不占环境失败名额，不把只是在歇的免费工人记成做砸，也不推高额度次数触发挂起。
        # 同一件只这样白换一次：泵和 fac run 对“别家”的看法要是凑不到一起，再退 75 就落回下面按实际结果收（额度路/环境失败都有次数上限），不会来回打转
        switches[job] = int(switches.get(job) or 0) + 1
        (st.get("quota_hold") or {}).pop(job, None)   # 中途换人的那件可能带着上一轮/这一轮的额度挂起账：既已交回换人，别留着挡住下一轮
        save_state(root, st)   # 记下换过一次：泵重启以后也认，不会又白换
        requeue_job(root, job)
        if mid_quota_switch:
            print("收：{} 等 {} 恢复期间有别家能接，fac run 交回来换人，任务书已放回队列".format(job, info.get("engine", "")), flush=True)
        else:
            print("收：{} 的 {} 在歇，fac run 没等、交回来换人，任务书已放回队列".format(job, info.get("engine", "")), flush=True)
        return
    if outcome.get("quota"):
        # 额度用完不当失败：fac run 自己等恢复（quota_wait）；真退出来了就回队只通知，不挂起、不停轮
        requeue_job(root, job)
        out_dir = outcome.get("out") or ""
        base = os.path.basename(out_dir.rstrip(os.sep)) if out_dir else ""
        info_eng = info.get("engine", "") or ""
        actual_eng = base[len("out-"):] if base.startswith("out-") and len(base) > len("out-") else ""
        eng = actual_eng or info_eng
        times = st.setdefault("quota_times", {}).get(job, 0) + 1
        st["quota_times"][job] = times
        if times >= QUOTA_TIMES:   # 连着几次都这样：多半不只是额度，别一直重跑
            st["quota_times"].pop(job, None)
            emit(root, st, "额度尽第 {} 次".format(times), "{} 连着 {} 次都因为 {} 额度没跑完，先停下，任务书在队列里。换一家或拆小，改了任务书自动再派".format(job, times, eng or "工人"), job=job, level="suspend", step_mode=step_mode)
        # 健康订阅被 substitution 跑进免费引擎（out-<actual> 才是真跑的那家）：实际引擎未冷却时不套 900s 假锁；写 quota_hold 一律记 actual_eng
        if actual_eng and actual_eng != info_eng and not cooling(actual_eng):
            st.setdefault("quota_hold", {}).pop(job, None)
            emit(root, st, "额度尽", "{} 用的 {} 额度用完了，任务书已放回队列；有别家能接会先给别家。急的话把任务书里的引擎换一家".format(
                job, eng or "那家工人"), job=job, level="notify", step_mode=step_mode)
            return
        until = quota_until(eng)
        st.setdefault("quota_hold", {})[job] = {"until": until, "engine": eng, "hash": brief_hash(read_text(os.path.join(queue_dir(root), job, "brief.md")))}
        emit(root, st, "额度尽", "{} 用的 {} 额度用完了，任务书已放回队列，到 {} 自动再派；有别家能接会先给别家。急的话把任务书里的引擎换一家".format(
            job, eng or "那家工人", time.strftime("%m-%d %H:%M", time.localtime(until))), job=job, level="notify", step_mode=step_mode)
        return
    push_fail = deterministic_push_failure(log, outcome)
    if push_fail and (outcome.get("rc") not in (0,) or fac_rc not in (None, 0)):
        requeue_job(root, job)
        bits = ["{} 的推送是确定性失败（{}），换场所重派没用，不计环境失败重试，任务书已放回队列".format(job, push_fail["push_line"])]
        if push_fail["hits"]:
            bits.append("命中：" + "；".join(push_fail["hits"]))
        if push_fail["sensitive"]:
            bits.append("确认无真密钥后在 .factory/sanitize-allow 加白名单或在命中行尾加 # fac-sanitize-ok，再重派")
        else:
            bits.append("按驱动日志排掉后再派")
        emit(root, st, push_fail["reason"], "。".join(bits), job=job, level="suspend", step_mode=step_mode)
        return
    refusal = ""
    if fac_rc in (2, placing.MAT_RC):   # 2：用法错、闸门拦下；77：任务书点名的材料读不到。都不是环境失败：换场所重派没用，照日志里的话叫醒
        refusal = compact(log) or "fac run 退出 {}".format(fac_rc)
    elif not outcome.get("fresh") or outcome.get("rc") is None:
        refusal = gate_excerpt(log)
    if refusal:
        # 不是环境失败，换场所重派没用。叫醒第一句是闸的原话（停住的原因），该做什么、日志路径在后面（gate_words）
        requeue_job(root, job)
        reason, action = gate_words(root, job, refusal, info.get("started", 0))
        emit(root, st, reason, action, job=job, level="suspend", step_mode=step_mode)
        return
    # 旧退出码即使写着 0 也不是本轮结果：按没跑起来处理，绝不能读旧结论
    env_fail = (not outcome.get("fresh")) or outcome.get("rc") != 0
    if env_fail:
        eng_now = info.get("engine", "")
        fam_now = places.family(eng_now)
        fault = enginefault.classify(outcome.get("out") or "", outcome.get("rc"), info.get("started", 0))
        if fault:
            handle_engine_fault(root, st, job, info, outcome, fault, step_mode)
            return
        finish_fault_trial(fam_now, job, False)   # 不是工人毛病：这件试用结束，位置放开；机器的事照旧换场所
        if worker_ran(root, job, outcome, info.get("started", 0)) and quota.cost_of(eng_now) == "免费":   # 免费的没做成（不是工人自己的毛病）：下一件自动升给订阅的
            quota.mark_free_failure(root, thing, [eng_now])
        retries = st.setdefault("env_retries", {}).get(job, 0)
        requeue_job(root, job)
        if retries < AUTO_RETRIES:   # 偶发的环境失败：换场所自动重跑，最多这么多次，不叫醒；工人没跑起来不算一轮没过
            st["env_retries"][job] = retries + 1
            print("收：{} 环境失败（rc={}），换场所重派第 {} 次".format(job, outcome.get("rc"), retries + 1), flush=True)
        else:
            emit(root, st, "环境失败第 {} 次".format(retries + 1), "{} 连派 {} 次都起不来/超时/连不上，任务书已放回队列。看 {} 最后错误；修好机器或换家工人再起泵".format(job, retries + 1, outcome.get("out", "out 目录")), job=job, level="suspend", step_mode=step_mode)
        return
    if outcome.get("rc") == 0:
        quota.note_free_solo_ok(info.get("engine", ""))   # 记下全机首试通过时刻（跨项目收掉免费单飞窗口）
    finish_fault_trial(places.family(info.get("engine", "")), job, True)   # 歇够后那一件试成了：清掉这家的工人故障账
    st.setdefault("env_retries", {}).pop(job, None)   # 正常做完，重派名额清零
    for k in ("quota_times", "quota_hold", "quota_switch"):
        (st.get(k) or {}).pop(job, None)
    if role in JUDGE_ROLES and stale_judge_result(root, st, thing, info):
        print("收：{} 是上一轮{}结果，没算进这一轮".format(job, role), flush=True)
        return
    dedupe_successful_requeue(root, st, job, info)
    if role == "作者":
        author_wt = info.get("worktree") or author_tree(root, thing)
        before_head = str(info.get("before_head") or "").strip()
        if not before_head:
            before_head = read_text(os.path.join(root, "_tmp", "factory", job, "before_head")).strip()
        incomplete, why = author_wip_incomplete(root, job, author_wt, outcome.get("out", ""), before_head)
        if incomplete:
            # WIP 未交卷：只推进旧审验失效水位 judge_cutoff，作者交活信号 author_done 必须清掉，旧检查表/结论/待合并也清掉
            st.setdefault("judge_cutoff", {})[thing] = max(float(st.get("judge_cutoff", {}).get(thing, 0) or 0), time.time())
            st.setdefault("author_done", {}).pop(thing, None)
            st.setdefault("done_briefs", {}).pop(thing, None)
            st.setdefault("checks", {}).pop(thing, None)
            st.setdefault("verdicts", {}).pop(thing, None)
            remove_ready(root, thing)
            retries = st.setdefault("wip_incomplete_retries", {}).get(job, 0) + 1
            st.setdefault("wip_incomplete_retries", {})[job] = retries
            if retries <= 1:
                requeue_job(root, job)
                print("收：{} 作者未正常提交（{}），自动重派第 {} 次，不送审验".format(job, why, retries), flush=True)
                save_state(root, st)
                return
            emit(root, st, "作者未交卷", "{} 连续 {} 次未正常提交（{}），请主控介入，未送审验、未写入 ready.tsv".format(job, retries, why), job=job, level="notify", step_mode=step_mode)
            save_state(root, st)
            return
        st.setdefault("wip_incomplete_retries", {}).pop(job, None)
        base_ref = "origin/" + (os.environ.get("FAC_BASE") or proj_config(root, "FAC_BASE") or "main")
        dirty_hits = dirty_temp_files(author_wt, base_ref)
        if dirty_hits:
            st.setdefault("judge_cutoff", {})[thing] = max(float(st.get("judge_cutoff", {}).get(thing, 0) or 0), time.time())
            st.setdefault("author_done", {}).pop(thing, None)
            st.setdefault("done_briefs", {}).pop(thing, None)
            st.setdefault("checks", {}).pop(thing, None)
            st.setdefault("verdicts", {}).pop(thing, None)
            remove_ready(root, thing)
            requeue_job(root, job)
            sample = "、".join(dirty_hits[:6]) + (" 等 {} 个文件".format(len(dirty_hits)) if len(dirty_hits) > 6 else "")
            print("收：{} 误提交临时目录文件（{}），拦截不派审验，任务书已退回待清理".format(job, sample), flush=True)
            emit(root, st, "误提交临时文件",
                 "{} 分支相对基线误提交了不应进 Git 的临时产物（{}），已拦截、未派生审查与验收；请清理这些临时追踪文件（git rm --cached）并重新提交后再派".format(job, sample),
                 job=job, level="suspend", step_mode=step_mode)
            return
        diff_row = None
        try:
            diff_row = _measure_and_record_diff(root, st, thing, job, author_wt, role="作者")
        except Exception:
            diff_row = None
        if diff_row is not None and diff_row.get("oversized"):
            print(efficiency._oversize_warning(diff_row), flush=True)
            if _diff_size_gate_mode(root) == "block":
                st.setdefault("judge_cutoff", {})[thing] = max(float(st.get("judge_cutoff", {}).get(thing, 0) or 0), time.time())
                st.setdefault("author_done", {}).pop(thing, None)
                st.setdefault("done_briefs", {}).pop(thing, None)
                st.setdefault("checks", {}).pop(thing, None)
                st.setdefault("verdicts", {}).pop(thing, None)
                remove_ready(root, thing)
                requeue_job(root, job)
                print("收：{} 实改体量超标（{} 文件 / {} 行，上限 {} 文件 / {} 行，FAC_DIFF_SIZE_GATE=block），已阻断派生审查与验收，挂起等待主控拆包裁决".format(
                    job, diff_row["files"], diff_row["lines"], diff_row["max_files"], diff_row["max_lines"]), flush=True)
                emit(root, st, "实改体量超标",
                     "{} 实改体量超标（{} 文件 / {} 行，阈值 files<={} lines<={}，FAC_DIFF_SIZE_GATE=block），未派生审查与验收；任务书已退回队列并挂起，请主控按 fac split --graph 拆小或调整阈值后再派".format(
                         job, diff_row["files"], diff_row["lines"], diff_row["max_files"], diff_row["max_lines"]),
                     job=job, level="suspend", step_mode=step_mode)
                return
        # 新一份作者成果：上一轮的 YES 和待合并行都不能带进这一轮；自动返工轮次与护栏由 plan_checks/conclude 管
        author_fw = form_wake_for(outcome)
        author_note = ("；" + author_fw["conflict"]) if author_fw and author_fw.get("conflict") else ""
        now = time.time()
        st.setdefault("author_done", {})[thing] = now
        st.setdefault("judge_cutoff", {})[thing] = max(float(st.get("judge_cutoff", {}).get(thing, 0) or 0), now)
        st.setdefault("done_briefs", {})[thing] = info.get("brief_hash", "")
        st.setdefault("verdicts", {}).pop(thing, None)
        remove_ready(root, thing)
        plan = plan_checks(root, st, thing, job, outcome, author_wt, diff_row=diff_row, author_brief_hash=info.get("brief_hash", ""))
        if not plan.get("auto_round"):
            st.setdefault("auto_rework", {}).pop(thing, None)   # 不是自动返工派出的那轮（主控新派或改过任务书重派）：旧标记清掉，名额重新给
        queued = [s for s, x in plan["steps"].items() if x.get("status", "") == ""]
        if step_mode and author_note:
            append_event(root, st, job, "结果表与散文结论不一", "{}（作者）的结果表与散文结论不一{}。报告在 {}{}".format(job, author_note.lstrip("；"), outcome.get("out", ""), leftover_note(outcome)))
        print("收：{}（作者）交了，工厂接着排：{}{}{}".format(job, "、".join(queued) if queued else "没有要排的",
              "（主控自己写的：{}）".format("、".join(s for s in queued if plan["steps"][s].get("source") == "主控写好的")) if any(plan["steps"][s].get("source") == "主控写好的" for s in queued) else "", author_note), flush=True)
    elif role in JUDGE_ROLES:
        # 结论只认 out 目录的 result.json（forms.py）。PASS 往下走；FAIL 进合并结论；没出结论是偶发的，自动重跑、不算一轮；BLOCKED 马上叫人
        step = step_of(job) or role
        plan = ensure_plan(root, st, thing)
        x = plan["steps"].setdefault(step, {"job": job, "status": "", "tries": 0, "source": "队列里已有的"})
        acc = accept_outcome(root, job, info) if role == "验收" else None
        r = step_result(root, role, outcome, acc)
        rescue = blank_stdout_rescue(root, job, info, outcome)
        if rescue and rescue["status"] == "FAIL" and r["status"] in ("BLOCKED", "ENV"):
            r["status"] = "FAIL"   # 空输出盖掉的真 FAIL 收回来：返工单、叫醒按真结论走
            r["why"] = r["why"] or "原 stdout 为空，按本轮已落盘的 {} 收口".format(rescue["kind"])
            r.setdefault("rescued", rescue["kind"])
        x.update({"out": r["out"], "evidence": r["evidence"], "why": r["why"], "findings": r["findings"], "problems": r["problems"], "block": r["block"],
                  "conflict": r.get("conflict", "")})
        if r["status"] == "ENV":
            x["tries"] = int(x.get("tries", 0)) + 1
            if x["tries"] <= AUTO_RETRIES:
                requeue_job(root, job)
                print("收：{} {}没出结论（{}），自动重跑第 {} 次，不叫醒、不算一轮".format(job, step, r["why"] or "证据没拉回、没写结论", x["tries"]), flush=True)
                save_state(root, st)
                return
            x.update({"status": "BLOCKED", "why": "连 {} 次{}".format(x["tries"], r["why"] or "没出结论"), "problems": [r["why"] or "没出结论"], "block": False})
        else:
            x["status"] = r["status"]
        if step == "验收" and x["status"] == "FAIL":
            auth = quota.collect_authors(root, thing=thing, st=st, extra=info.get("author", ""))
            if auth:
                quota.mark_free_failure(root, thing, auth)
        if step == "验收":
            record_accept_metric(root, st, thing, job, info, x.get("status") or "", plan)
            if x.get("status") in ("PASS", "FAIL"):
                try:
                    _sm = str((st.get("session_mode_by_thing") or {}).get(thing) or "cold")
                    session_reuse.record_outcome(root, job=thing, ok=(x.get("status") == "PASS"), mode_name=_sm)
                except Exception:
                    pass
        st.setdefault("verdicts", {}).setdefault(thing, {})[step] = "YES" if x["status"] == "PASS" else ("NO" if x["status"] == "FAIL" else "判不了")
        print("收：{}（{}）{}{}{}".format(job, step, x["status"], "，自动重跑 {} 次才出结论".format(x["tries"]) if x["tries"] and x["status"] == "PASS" else "",
              "；" + x["conflict"] if x.get("conflict") and x["conflict"] not in (x.get("why") or "") else ""), flush=True)
        save_state(root, st)
        conclude(root, st, thing, step_mode)   # 几道都有结果才叫，只叫一次
    elif role == "设计":
        design_wt = info.get("worktree") or author_tree(root, job)
        if design_wt and os.path.exists(os.path.join(design_wt, ".git")):
            base_ref = "origin/" + (os.environ.get("FAC_BASE") or proj_config(root, "FAC_BASE") or "main")
            dirty_hits = dirty_temp_files(design_wt, base_ref)
            if dirty_hits:
                requeue_job(root, job)
                sample = "、".join(dirty_hits[:6]) + (" 等 {} 个文件".format(len(dirty_hits)) if len(dirty_hits) > 6 else "")
                print("收：{}（设计）误提交临时目录文件（{}），拦截退回待清理".format(job, sample), flush=True)
                emit(root, st, "误提交临时文件",
                     "{}（设计）分支相对基线误提交了不应进 Git 的临时产物（{}），已拦截；请清理这些临时追踪文件（git rm --cached）并重新提交后再派".format(job, sample),
                     job=job, level="suspend", step_mode=step_mode)
                return
            diff_row = None
            try:
                diff_row = _measure_and_record_diff(root, st, thing, job, design_wt, role="设计", skip_zero=True)
            except Exception:
                diff_row = None
            if diff_row is not None and diff_row.get("oversized"):
                print(efficiency._oversize_warning(diff_row), flush=True)
                if _diff_size_gate_mode(root) == "block":
                    requeue_job(root, job)
                    print("收：{}（设计）实改体量超标（{} 文件 / {} 行，上限 {} 文件 / {} 行，FAC_DIFF_SIZE_GATE=block），已阻断并挂起等待主控拆包裁决".format(
                        job, diff_row["files"], diff_row["lines"], diff_row["max_files"], diff_row["max_lines"]), flush=True)
                    emit(root, st, "实改体量超标",
                         "{}（设计）实改体量超标（{} 文件 / {} 行，阈值 files<={} lines<={}，FAC_DIFF_SIZE_GATE=block）；任务书已退回队列并挂起，请主控按 fac split --graph 拆小或调整阈值后再派".format(
                             job, diff_row["files"], diff_row["lines"], diff_row["max_files"], diff_row["max_lines"]),
                         job=job, level="suspend", step_mode=step_mode)
                    return
        if step_mode:
            append_event(root, st, job, "交活了", "{}（{}）做完了：看报告，再决定下一步。报告在 {}{}".format(job, role, outcome.get("out", ""), leftover_note(outcome)))
    elif step_mode:   # 调研：没有下一道，做完就得有人看
        if job.startswith("garden-sweep-"):
            wn = os.path.join(root, "_tmp", "factory", job, "weeds-new.md")
            append_event(root, st, job, "交活了",
                         "【园丁交活·必做落库与改规范，禁止跳过】{}（{}）做完了。报告在 {}，产出在 {}。不要只回“收到”或一笔带过，结束本轮前必须做完 4 步："
                         "(1) 逐条读完 weeds-new.md 与 grades.tsv，识别重复 ≥2 次的返工根因；"
                         "(2) 并入 .factory/weeds.md 并跑 fac said、fac swept；"
                         "(3) 对重复根因当场拔根——能机械拦的进 .factory/brief-check.sh 或 .agents/skills/verify-<项目>/ctl，切法陷阱整节重写进 .agents/skills/split-<项目>/SKILL.md，漏验补进 verify-<项目>，并顺手修正队列里未开工的任务书；"
                         "(4) 把根因和已落地的防复发措施汇报给用户{}".format(job, role, outcome.get("out", ""), wn, leftover_note(outcome)))
        else:
            append_event(root, st, job, "交活了", "{}（{}）做完了：看报告，再决定下一步。报告在 {}{}".format(job, role, outcome.get("out", ""), leftover_note(outcome)))


LAUNCH_GRACE_S = 120   # “要派”落盘后证据（占用账/running/round/.fac-rc）出现的宽限：过了还没有就当进程没起来过


def drop_queue_dup(root, job, info):
    """确认这件已经派出去以后，队列里同指纹的那份是它自己（被杀在出队前留下的），不是新入队：去掉。
    --drop 之后才重新入队的同内容任务书是要重跑的新一轮，不算它自己。"""
    qb = os.path.join(queue_dir(root), job, "brief.md")
    if os.path.isfile(qb) and brief_hash(read_text(qb)) == info.get("brief_hash", "") and not _brief_requeued_after_drop(root, job):
        dequeue(root, job)


def resolve_launching(root, st, leases):
    """inflight 里“要派”还没接上 pid 的条目（被杀在起进程前后那几句）：核真起来没有。
    起来了（占用账有登记，或 running 登记里的进程活着）接管；跑完过（.fac-rc 新鲜）摘掉标记交给收结果；
    起过还在跑（round 文件新鲜）接着等；什么痕迹都没有且过了宽限就当没起来——撤掉条目，任务书还在队列里，照重派。"""
    now = time.time()
    grace = float(os.environ.get("FAC_PUMP_LAUNCH_GRACE_S", LAUNCH_GRACE_S))
    lease_by_job = {x.get("job"): x for x in leases or []}
    for job in list(st.get("inflight", {})):
        info = st["inflight"][job]
        if info.get("pid") or not info.get("launching"):
            continue
        try:
            started = float(info.get("started", 0))
        except (TypeError, ValueError):
            started = 0.0
        x = lease_by_job.get(job)
        if x:
            info.update({"pid": x.get("pid", 0), "proc_start": x.get("proc_start", "")})
            info.pop("launching", None)
            drop_queue_dup(root, job, info)
            continue
        runf = os.path.join(root, "_tmp", "factory", "running", "{}-{}".format(job, info.get("engine", "")))
        parts = read_text(runf).split("\t")
        try:
            rpid, rts = int(parts[0]), float(parts[5])
        except (ValueError, IndexError):
            rpid, rts = 0, 0.0
        if rpid and rts >= started - 1:
            ps = placing.process_start(rpid)
            if ps and placing.process_alive(rpid, ps):   # fac run 起来了还没登记：直接接管它的 pid
                info.update({"pid": rpid, "proc_start": ps})
                info.pop("launching", None)
                drop_queue_dup(root, job, info)
                continue
        try:
            if os.path.getmtime(os.path.join(pump_dir(root), job + ".fac-rc")) >= started - 1:
                info.pop("launching", None)   # 起过且已退出：pid 留 0，收结果照 .fac-rc 和 out 目录收
                drop_queue_dup(root, job, info)
                continue
        except OSError:
            pass
        try:
            if os.path.getmtime(os.path.join(root, "_tmp", "factory", job, "round")) >= started - 1:
                drop_queue_dup(root, job, info)
                continue   # 起过还在跑（round 是这次派的进程写的）：等占用账或 .fac-rc 出现，绝不重派
        except OSError:
            pass
        if started and now - started <= grace:
            continue   # 宽限内：可能刚起，证据还没落盘
        st["inflight"].pop(job, None)   # 没起来过：撤掉，任务书还在队列里，这轮照重派


def ci_stuck_timeout_s():
    return ci_env_float("FAC_CI_STUCK_TIMEOUT_S", CI_STUCK_TIMEOUT_S)


def ci_stuck_closing(root, st, job, info, children):
    """CI 那道悬住了：out-ci 没写 rc、stdout 还停在占位行，而起它的进程已经不在了，或者起了超过 CI_STUCK_TIMEOUT_S 还没写。
    补写 rc（进程没了 3、超时 124）和一份 ENV 结果表（source=factory，说明“CI 轮运行中异常中断/超时未收工”），交给 finalize_ci 照“没跑成”
    自动重跑/收口，不再无限挂在 inflight。还在跑、没超时的不碰；out-ci 已经写出结论的也不碰（那是正收到一半）。
    超时的先按进程号+启动时间确认是这一支，再尽力停掉整组。返回这次补写的原因（空串是没补）。"""
    if _ci_stop_mark(root, job, info):
        return ""   # 用户 fac stop --drop/人工停掉的：绝不再补写假 ENV，交给 finalize_ci 按 DROPPED/BLOCKED 收口
    out = os.path.join(root, "_tmp", "factory", job, "out-ci")
    if os.path.isfile(os.path.join(out, "rc")):
        return ""
    _rc, status = forms.result_status(os.path.join(out, forms.RESULT_NAME))
    if _rc == 0 and status:
        return ""
    if not read_text(os.path.join(out, "stdout.txt")).lstrip().startswith(CI_PLACEHOLDER):
        return ""
    alive = child_or_process_alive(info, children)
    try:
        started = float(info.get("started") or 0)
    except (TypeError, ValueError):
        started = 0.0
    over = bool(started) and time.time() - started > ci_stuck_timeout_s()
    if alive and not over:
        return ""
    pid = int(info.get("pid") or 0)
    if alive:
        _stop_ci_group(pid, info.get("proc_start", ""), wait_s=2.0)
        rc, why = 124, "CI 轮运行中超过 {} 秒还没写出结果，按超时收尾（已尽力终止本地进程 {}）：不算没过，自动重跑".format(int(ci_stuck_timeout_s()), pid)
    else:
        rc, why = 3, "CI 轮运行中异常中断未收工：本地进程 {} 已不在运行，out-ci 没写 rc 和结果表：不算没过，自动重跑".format(pid)
    wt = author_tree(root, info.get("thing") or owner_of(job))
    sha = _wt_head_sha(wt) if wt and os.path.isdir(wt) else ""
    round_id = read_text(os.path.join(out, "round")).strip() or ("ci-" + sha[:12] if sha else "")
    ci_write(out, job, round_id, sha, "ENV", why, "泵收活时补写：out-ci 原先只有占位行、没有 rc", [], rc=rc)
    print("收：{}（CI）悬住了，补写 rc={} 和 ENV 结果：{}".format(job, rc, compact(why, 160)), flush=True)
    return why


def finalize_finished(root, st, children, step_mode=False):
    """看在跑的活哪件结束了，逐件收。--step 里任何一件的错不中止整轮：叫醒按级别兜，别的异常写事件“这件处理出错”。
    返回项目级停试的原因（没有是空）；老泵里叫醒直接抛出去，不会走到返回。"""
    stop = ""
    leases = active_project_leases(root)
    lease_jobs = {x.get("job") for x in leases}
    resolve_launching(root, st, leases)
    try:
        pump_rework.handoff(root, st, pump_rework.ctx_of(emit, step_mode, lease_jobs, requeue_job, save_state, lambda r, s, j, reason, action: rework_note(r, s, j, reason, action, step_mode)))   # 上次被杀在“记了要入队、还没入队”的返工件补上，只补一次
    except Exception as e:
        append_event(root, st, "", "返工件入队出错", "补入返工件时出错（{}：{}）。再看一眼 .factory/pump/state.json 的 rework".format(type(e).__name__, compact(str(e), 200)))
    for job in list(st.get("inflight", {})):
        entry = (st.get("inflight") or {}).get(job)   # 本轮收尾的作者活可能触发 plan_checks 把旧 thing-ci 从 inflight 弹掉
        if not isinstance(entry, dict):
            continue
        if entry.get("launching"):
            continue   # “要派”还没接上进程或证据：resolve_launching 每轮重核，不收不丢不重派
        if entry.get("ci"):
            ci_stuck_closing(root, st, job, entry, children)   # 悬住的 CI（没 rc、进程没了或超时）：补写 rc 和 ENV 结果，下面照常收
        if job in lease_jobs or child_or_process_alive(entry, children):
            if step_mode:
                wrapup_stuck(root, st, job)
            continue
        if not step_mode:
            finalize_one(root, st, job, children)
            continue
        try:
            finalize_one(root, st, job, children, step_mode=True)
        except Wake as w:
            if w.level == "suspend":
                suspend_job(root, st, w.job or job, w.reason)
            elif w.level == "stop":
                stop = stop or w.reason
        except Exception as e:
            append_event(root, st, job, "这件处理出错", "收 {} 的结果时出错（{}：{}）。这件先跳过，别的活照派".format(job, type(e).__name__, compact(str(e), 200)))
    save_state(root, st)
    return stop


QUOTA_WHY = quota.WAIT_WHY
WAIT_STALL_KINDS = set(quota.QUOTA_STALL_KINDS) | {"fault", "solo"}   # 到点自己会恢复的等待：额度短冷却、免费单飞试跑，加工人故障冷却（恢复时刻见 fault_reset）


def fault_reset(engine, now=None):
    """这家工人故障冷却几点恢复（enginefault 侧账，只认还在歇的）；没在歇回 0。"""
    fam = places.family(engine) if engine else ""
    if not fam:
        return 0
    try:
        cool = enginefault.active_fault_cooling(fam, now)
    except Exception:
        cool = None
    try:
        until = float((cool or {}).get("until") or 0)
    except (TypeError, ValueError):
        return 0
    return int(until) if until > (time.time() if now is None else now) else 0


def own_author_done(root, job, role, dep, st, queue, inflight):
    """验收、审查的依赖写了自己验的那件作者活：等的是它交活，不是合并（合并要先过这件验收，照合并等就互相等到永远，#66）。"""
    if role not in JUDGE_ROLES or dep != thing_of(job) or dep == job or dep in queue or dep in inflight:
        return False
    if st.get("author_done", {}).get(dep):
        return True
    if st.get("judge_cutoff", {}).get(dep) or st.get("wip_incomplete_retries", {}).get(dep, 0) > 0:
        return False   # 泵记过这件作者活只到 WIP 未交卷：不能回退看 rc==0 放行
    base = os.path.join(root, "_tmp", "factory", dep)   # 主会话自己派的作者活，泵没记：看最近那家的退出码
    try:
        rcs = [os.path.join(base, x, "rc") for x in os.listdir(base) if x.startswith("out-")]
        return read_text(max(rcs, key=lambda p: os.path.getmtime(os.path.dirname(p)))).strip() == "0"
    except (OSError, ValueError):
        return False


def dependency_known(root, dep, queue, inflight, ready):
    if dep in ready or dep in queue or dep in inflight:
        return True
    return os.path.isdir(os.path.join(root, "_tmp", "factory", dep))


def running_flow_specs(root, st, leases):
    """本项目在跑件的任务书头部（地盘互斥和宽度用）。占用账里接管过来的也算。"""
    jobs = []
    for job in list((st.get("inflight") or {}).keys()) + [x.get("job") for x in leases or []]:
        if job and job not in jobs:
            jobs.append(job)
    out = []
    for job in jobs:
        brief = os.path.join(root, "_tmp", "factory", job, "brief.md")
        row = parse_brief(brief) if os.path.isfile(brief) else {"role": (st.get("inflight", {}).get(job) or {}).get("role", ""),
                                                                 "type": "主活", "territory": [], "text": "", "deps": []}
        row["name"] = job
        out.append(row)
    return out


def remind_territory_once(root, st, spec):
    if spec.get("territory_written") or not width_counts(spec):
        return
    key = brief_hash(spec.get("text") or read_text(spec.get("brief", "")))
    rem = st.setdefault("flow_reminded", {})
    job = spec.get("name", "")
    if rem.get(job) == key:
        return
    rem[job] = key
    print("提醒：{} 没写地盘，不参与互斥；补一行 地盘：<目录或通配>".format(job), flush=True)


def width_counts(spec):
    """这件占不占宽度位、受不受宽度刹车拦。开工自己的活（试跑及其审查、验收）不算宽，也不被等主控处理的 3 件刹车拦住。"""
    return flow.width_counts(spec) and not startmod.self_job((spec or {}).get("name", ""))


def flow_active_projects(root, running):
    """各项目正占着几个工位。本项目按能还原类型的 running 算（返工、验收、审查不占宽度位）；别的项目只能看占用账，保守按一件一位。"""
    proj = project_name(root)
    counts = {proj: sum(1 for x in running if width_counts(x))}
    for lease in placing.active_leases(placing.read_leases()):
        other = lease.get("project") or ""
        if other and other != proj and lease.get("kind") != "build":
            counts[other] = counts.get(other, 0) + 1
    return counts


def prune_suspended(root, st, queue=None):
    """队列里已移走、删掉或完成的历史挂起项自动清掉，避免旧记录永久占满“等主控处理”刹车上限。"""
    sus = st.get("suspended")
    if not isinstance(sus, dict) or not sus:
        return False
    q = queue if queue is not None else scan_queue(root)
    stale = [k for k in list(sus) if k not in q]
    for k in stale:
        sus.pop(k, None)
    return bool(stale)


QUALITY_SWEEP_COOLDOWN_S = 14400


def maybe_queue_quality_sweep(root, st, decision, queue=None, inflight=None):
    """验收一次过严重偏低（<20% 且样本 >=5）时，不限宽，自动排一次本地园丁巡园查根因、补规范。"""
    if (decision or {}).get("quality_level") != "garden":
        return ""
    if os.environ.get("FAC_QUALITY_SWEEP", "on").strip().lower() in ("off", "0", "no", "false"):
        return ""
    weeds = os.path.join(root, ".factory", "weeds.md")
    if not os.path.isfile(weeds):
        return ""
    q = queue if queue is not None else scan_queue(root)
    inf = set((inflight or {}).keys()) if isinstance(inflight, dict) else set(inflight or ())
    leases = {x.get("job") for x in active_project_leases(root) if x.get("job")}
    if any(str(name).startswith("garden-sweep-") for name in (set(q) | inf | leases)):
        return ""
    now = time.time()
    try:
        cd = float(os.environ.get("FAC_QUALITY_SWEEP_COOLDOWN_S", str(QUALITY_SWEEP_COOLDOWN_S)))
    except ValueError:
        cd = float(QUALITY_SWEEP_COOLDOWN_S)
    last_q = float(st.get("quality_sweep_at", 0) or 0)
    last_f = float(placing.read_uint(os.path.join(root, "_tmp", "factory", "last-sweep"), default=0) or 0)
    if max(last_q, last_f) > 0 and (now - max(last_q, last_f)) < cd:
        return ""
    base = "garden-sweep-q" + time.strftime("%m%d-%H%M", time.gmtime(now))
    job, idx = base, 1
    while os.path.exists(os.path.join(queue_dir(root), job)) or os.path.exists(os.path.join(root, "_tmp", "factory", job)):
        idx += 1
        job = "{}-{}".format(base, idx)
    fd = os.path.join(root, "_tmp", "factory", job)
    os.makedirs(fd, exist_ok=True)
    ev = os.path.join(fd, "prod-evidence.txt")
    if not os.path.exists(ev) or os.path.getsize(ev) == 0:
        has_ev = os.path.exists(os.path.join(root, ".factory", "evidence.sh"))
        with open(ev, "w", encoding="utf-8") as f:
            if has_ev:
                f.write("（本次自动巡园未执行 .factory/evidence.sh，无自动线上证据）\n")
            else:
                f.write("（该项目未配置 .factory/evidence.sh，无自动线上证据）\n")
    since_ts = max(last_f, now - 3 * 86400) if last_f > 0 else (now - 3 * 86400)
    since = time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(since_ts))
    skd = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    tpl = read_text(os.path.join(skd, "assets", "templates", "brief-garden-sweep.md"))
    if not tpl.strip():
        tpl = "# 巡园（只读）：<日期>\n\n只读，不改仓库，产出写到 <产出>。\n"
    body = (tpl.replace("<日期>", time.strftime("%Y-%m-%d", time.gmtime(now)))
               .replace("<台账路径>", weeds)
               .replace("<上次>", since)
               .replace("<线上证据>", ev)
               .replace("<产出>", os.path.join(fd, "weeds-new.md")))
    passed, total = decision.get("accept_passed", 0), decision.get("accept_total", 0)
    failed_list = "、".join(decision.get("quality_failed") or []) or "见 _tmp/factory/accepts.tsv"
    head = (
        "角色：调研\n"
        "类型：园丁\n"
        "场所：local\n"
        "工作树：{}\n"
        "时限：45 分钟\n\n"
        "> 自动唤醒园丁：最近 {} 件单件验收一次过 {}/{}（低于 20%，未一次过分支：{}）。工厂不限宽继续并行，请重点排查反复返工的共同根因，并在产出末尾明确分三栏给出可直接落地的改动清单："
        "（1）升硬拦：写进 .factory/brief-check.sh（入队硬拦）或 .agents/skills/verify-<项目>/ctl（验收硬验）；（2）进拆活：整节重写进 .agents/skills/split-<项目>/SKILL.md；（3）进验收：补进已有 .agents/skills/verify-<项目>/ 的 features/ 或 SKILL.md，不另建第二套验收 skill。\n\n"
    ).format(root, total, passed, total, failed_list)
    qjob = os.path.join(queue_dir(root), job)
    os.makedirs(qjob, exist_ok=True)
    brief_text = head + body
    with open(os.path.join(fd, "brief.md"), "w", encoding="utf-8") as f:
        f.write(brief_text)
    with open(os.path.join(qjob, "brief.md"), "w", encoding="utf-8") as f:
        f.write(brief_text)
    st["quality_sweep_at"] = now
    return job


def quality_failure_sig(root):
    """accepts.tsv 里参与质量信号的非 VERIFIED 记录签名：只看失败集合，新增 VERIFIED 不改动它。"""
    rows = []
    for line in read_text(os.path.join(root, "_tmp", "factory", "accepts.tsv")).splitlines():
        cols = line.rstrip("\n").split("\t")
        if len(cols) < 5 or not cols[2] or cols[4] == "VERIFIED":
            continue
        if len(cols) > 5 and cols[5] == "环境失败":
            continue
        rows.append("\x1f".join(cols[:5]))
    if not rows:
        return ""
    return hashlib.sha256("\x1e".join(rows).encode("utf-8", "replace")).hexdigest()


def emit_quality_signal(root, st, decision, queue=None, inflight=None):
    """验收一次过偏低时只发质量提醒或自动唤醒园丁，绝不降并发宽度，也不占“等主控处理”刹车名额。"""
    level = (decision or {}).get("quality_level") or ""
    if not level:
        return ""
    passed, total = decision.get("accept_passed", 0), decision.get("accept_total", 0)
    sig = "{}:{}/{}".format(level, passed, total)
    now = time.time()
    fail_sig = quality_failure_sig(root)
    prev = st.get("quality_alert") if isinstance(st.get("quality_alert"), dict) else {}
    if prev.get("fail_sig") == fail_sig:
        return ""
    failed_list = "、".join(decision.get("quality_failed") or []) or "见 _tmp/factory/accepts.tsv"
    if level == "garden":
        sw = maybe_queue_quality_sweep(root, st, decision, queue=queue, inflight=inflight)
        sw_note = "已自动排入园丁巡园 {}（待其交活后必须按“硬拦截/拆活/验收”三栏落进项目仓）".format(sw) if sw else "请按需跑 fac sweep 唤醒园丁深查"
        action = (
            "【必做反思 + 唤醒园丁·禁止一笔带过】最近 {} 件单件验收一次过 {}/{}（低于 20%，不限宽）。未一次过分支：{}。{}。"
            "不要只回“收到”或干等园丁才反思！结束本轮前必须完成 3 步："
            "(1) 实查账目：逐条核对 _tmp/factory/accepts.tsv 与上述失败分支的任务书/rework-*.md/验收报告，分清是主控漏实查、自验命令不清、缺材料、验收时限过紧还是代码真缺陷；"
            "(2) 向用户汇报：列出 Top 2–3 真实根因及对应任务名；"
            "(3) 当场防复发：立刻修正队列里未开工的任务书；能机械拦的进 .factory/brief-check.sh，切法陷阱进 .agents/skills/split-<项目>/SKILL.md，漏验进 .agents/skills/verify-<项目>/"
        ).format(total, passed, total, failed_list, sw_note)
        append_event(root, st, "", "唤醒园丁", action)
        st["quality_alert"] = {"sig": sig, "t": now, "fail_sig": fail_sig, "sweep": sw}
        return sw or "garden"
    action = (
        "【必做反思·禁止一笔带过】最近 {} 件单件验收一次过 {}/{}（低于 30%，不限宽）。未一次过分支：{}。"
        "不要只回“收到”或直接重挂泵跳过！结束本轮前必须完成 3 步："
        "(1) 实查账目：打开 _tmp/factory/accepts.tsv 及上述失败分支的 rework-*.md / out-*/stdout.txt，区分是主控写任务书漏实查、自验命令缺失、缺材料、验收时限过紧还是代码真缺陷；"
        "(2) 向用户汇报：用大白话列出 Top 2–3 真实根因及对应具体任务名；"
        "(3) 固化防复发：立刻修正队列里未开工的任务书；能机械拦的进 .factory/brief-check.sh，切法陷阱进 .agents/skills/split-<项目>/SKILL.md，漏验进 .agents/skills/verify-<项目>/"
    ).format(total, passed, total, failed_list)
    append_event(root, st, "", "质量提醒", action)
    st["quality_alert"] = {"sig": sig, "t": now, "fail_sig": fail_sig}
    return "warn"


def flow_dispatch_context(root, st, rows, queue=None):
    """这一轮的新派工口径：在跑件、宽度、刹车与质量信号。质量偏低只叫醒/唤醒园丁，绝不降宽度。"""
    prune_suspended(root, st, queue)
    leases = active_project_leases(root)
    running = [r for r in running_flow_specs(root, st, leases) if not startmod.self_job(r.get("name", ""))]
    # 开工自己的活（P6 试跑和它的审查、验收）不计进“等主控处理的件”：它们是主控正跑 fac start 要派的。上一回试跑留下的没读事件要是算上，
    # 满 3 件就刹车、不放新活，下一回试跑起不来，开工流程就卡死在 P6
    landed = landed_jobs(root)
    ready = [r["job"] for r in ready_rows(root) if not startmod.self_job(r.get("job", "")) and r.get("job", "") not in landed]
    susp = {k: v for k, v in (st.get("suspended") or {}).items() if not startmod.self_job(k)}
    evs = [e for e in unread_events(root) if not startmod.self_job(str(e.get("job") or ""))]
    ctrl = flow.control_waiting_count(ready, susp, evs)
    accepts = os.path.join(root, "_tmp", "factory", "accepts.tsv")
    active_projects = flow_active_projects(root, running)
    decision = flow.width_decision(running, rows, ctrl, accepts, project=project_name(root), active_projects=active_projects)
    w = {"limit": decision["limit"], "why": decision["why"]}
    if decision.get("quality_why"):
        w["quality_level"] = decision["quality_level"]
        w["quality_why"] = decision["quality_why"]
    st["width"] = w
    emit_quality_signal(root, st, decision, queue=queue, inflight=st.get("inflight"))
    return {"running": running, "decision": decision, "left": decision["limit"], "control": ctrl}


def territory_block(spec, running):
    terr = list(spec.get("territory") or [])
    if not terr:
        return ""
    for other in running or []:
        if other.get("name") == spec.get("name"):
            continue
        if flow.territory_overlap(terr, other.get("territory") or []):
            return other.get("name", "")
    return ""


def dependency_stopped(root, st, dep):
    """等的那件是不是已经停住：被闸门/错误挂起，或最近一轮结果已经失败而它又不在队列、不在跑。正常排队不算。"""
    sus = st.get("suspended", {}).get(dep)
    if isinstance(sus, dict) and os.path.isfile(os.path.join(queue_dir(root), dep, "brief.md")):
        return sus.get("reason") or "停着"
    base = os.path.join(root, "_tmp", "factory", dep)
    if not os.path.isdir(base):
        return ""
    rows = []
    try:
        for name in os.listdir(base):
            if not name.startswith("out-"):
                continue
            rp = os.path.join(base, name, "rc")
            try:
                rows.append((os.path.getmtime(rp), read_text(rp).strip()))
            except OSError:
                pass
    except OSError:
        return ""
    if not rows:
        return ""
    rows.sort(reverse=True)
    try:
        if int(rows[0][1]) != 0:
            return "最近一轮退出 {}".format(rows[0][1])
    except ValueError:
        pass
    return ""


def dispatch_one(root, st, spec, queue, inflight, ready, landed, step_mode, max_n, launched_n, flow_ctx=None, round_capfull=None):
    """试放一件。返回 ("launched"/"skip"/"waiting", 留队原因)。叫醒走 emit，由 dispatch 按级别兜。
    round_capfull 是 dispatch 这一轮的 {工人: (原因, 永久)}：这一轮里已经试出账号并发满的工人，别件同家的不再起 placing（见 _remember_capfull；
    任务书点了场所/FAC_HOST/FAC_LOCAL_RUN 收窄过候选的那件不读也不记）。"""
    job = spec["name"]
    spec.pop("_wait_permanent", None)
    if spec.get("errors"):
        emit(root, st, "任务书写错", "{}：{}。改 .factory/queue/{}/brief.md 后再起泵".format(job, "；".join(spec["errors"]), job), job=job, level="suspend", step_mode=step_mode)
    info = (st.get("inflight") or {}).get(job)
    if info is not None:
        # 在跑的这件确实只是在等额度恢复（登记还在、等的进程还活着，placing.quota_waiting），而队列里同名任务书的内容和派它时不一样：
        # 删掉那条登记让旧的退出（fac 的 quota_wait 看见登记没了就说“已经换别家接手”退 75），inflight 记下被新的顶了，收它时不当失败（finalize_one）。
        # 内容没变的照旧等。登记已经没了说明它恰好醒了、自己接着跑了：不删不记，等它跑完照老办法收——绝不在它还活着时派第二份。
        # 新的要等旧的退干净（.fac-rc 落盘）以后才由同一轮的收尾+试放起：finalize_finished 没收掉它之前，这里只报在等。
        if brief_hash(read_text(spec["brief"])) != info.get("brief_hash"):
            if info.get("superseded"):
                return "waiting", "{}：旧的一轮不等了，按改过的任务书派".format(QUOTA_WHY)
            if placing.quota_waiting(root, job, info.get("engine", "")):
                qf = os.path.join(root, "_tmp", "factory", "quota-wait", "{}@{}".format(job, info.get("engine", "")))
                try:
                    os.unlink(qf)
                except OSError:
                    pass
                if not os.path.exists(qf):   # 删掉的是还在的那条；它恰好先醒了把登记拿走，这里就不能记成被顶了
                    info["superseded"] = True
                    save_state(root, st)
                    print("派工：{} 在等额度，队列里的任务书改过了：删掉等额度登记，旧的一轮不等了，按改过的任务书派".format(job), flush=True)
                    return "waiting", "{}：旧的一轮不等了，按改过的任务书派".format(QUOTA_WHY)
        return "skip", ""
    if job in inflight:
        return "skip", ""
    if job in ready and spec.get("role") == "作者" and brief_hash(read_text(spec["brief"])) == st.get("done_briefs", {}).get(job, "不可能相同"):
        emit(root, st, "已双 YES，等合并", "{} 已经双 YES 在待合并表里，不用重跑。fac land 合并后再派后续；内容要改就改任务书".format(job), job=job, level="suspend", step_mode=step_mode)
    if not spec.get("role"):
        emit(root, st, "任务书写错", "{} 缺 角色：行。补上后再起泵".format(job), job=job, level="suspend", step_mode=step_mode)
    missing = []
    deps_waiting = []
    deps_stopped = []
    for d in spec.get("deps") or []:
        if d in landed or (not flow.enabled() and d in ready) or own_author_done(root, job, spec.get("role"), d, st, queue, inflight):
            continue
        if dependency_known(root, d, queue, inflight, ready):
            if d in inflight:
                why_stop = ""
            elif d in queue:
                sus = st.get("suspended", {}).get(d)
                why_stop = (sus.get("reason") or "停着") if isinstance(sus, dict) else ""   # 在队里等着是正常排队；只有它自己被挂起才算停着
            else:
                why_stop = dependency_stopped(root, st, d)
            (deps_stopped if why_stop else deps_waiting).append((d, why_stop) if why_stop else d)
        else:
            missing.append(d)
    if missing:
        emit(root, st, "任务书写错", "{} 的依赖写错：{} 不在队列、在跑活或结果目录里。改依赖行后再起泵".format(job, "、".join(missing)), job=job, level="suspend", step_mode=step_mode)
    if deps_stopped:
        names = "、".join(x[0] for x in deps_stopped)
        emit(root, st, "依赖停着", "{} 在等 {}，可它{}。先处理那件；{} 留在队列里，它通了自己会接着派".format(
            job, names, "：" + "；".join("{}（{}）".format(x[0], x[1]) for x in deps_stopped), job), job=job, level="notify", step_mode=step_mode)
        return "waiting", "依赖停着 {}".format(names)
    if deps_waiting:
        return "waiting", "等依赖 {}".format("、".join(deps_waiting))
    okg, gmsg, gwarn = startmod.gate_job(root, job, read_text(spec.get("brief", "")), spec.get("role", ""), source="pump")
    if gwarn:
        print("提示：" + gwarn, file=sys.stderr)
    if not okg:
        suspend_job(root, st, job, "开工没过")
        emit(root, st, "开工没过", "{}。先跑 fac start，过了这一步再来".format(gmsg.replace("\n", "；")[:400]), job=job, level="suspend", step_mode=step_mode)
    if flow.enabled():
        if spec.get("role") == "作者" and spec.get("estimate_minutes") is not None and float(spec["estimate_minutes"]) > flow.MAX_AUTHOR_ESTIMATE:
            emit(root, st, "活太大", "{} 预估 {:g} 分，超过 {:g} 分不收。先派一件开路活：读代码，交拆分清单（件、结果、地盘、依赖、预估）和接口骨架，再按清单入队".format(job, float(spec["estimate_minutes"]), flow.MAX_AUTHOR_ESTIMATE), job=job, level="suspend", step_mode=step_mode)
        remind_territory_once(root, st, spec)
        running = (flow_ctx or {}).get("running") or []
        blocked_by = territory_block(spec, running)
        if blocked_by:
            return "waiting", "地盘和在跑的 {} 重叠".format(blocked_by)
        if width_counts(spec) and flow_ctx is not None and flow_ctx.get("left", 0) <= 0:
            why = (flow_ctx.get("decision") or {}).get("why") or "宽度到顶，或在跑的地盘已占满这波"
            return "waiting", "宽度：{}".format(why)
    if max_n is not None and launched_n >= max_n:
        return "waiting", "本轮派件名额已满（--max {}）".format(max_n)
    eng = choose_engine(root, job, spec, st)
    line, until = "", 0
    if eng and not avoided_engine(root, eng):
        # 点名“只有那家能做”的：额度缓存到 95% 或真在冷却时留在队列里等恢复，不换别家也不起工人；重置到点自动派。
        # 判断只有 quota.pinned_wait 一处，fac next --job 的预览问的是同一个函数
        line, until = quota.pinned_wait(root, spec.get("role", ""), eng, spec.get("engine_reason") or "", now=time.time())
    if line:
        quota.release_free_solo(eng, thing_of(job))
        spec["_wait_until"] = until
        return "waiting", quota.wait_line(line)
    if not eng:
        bad = set((st.get("engine_bad", {}).get(job) or {}))
        rest = set(enginefault.resting_families())
        thing = thing_of(job)
        avoid = author_names(root, thing, spec, st) if spec.get("role") in JUDGE_ROLES else []
        unusable = set(bad)
        for a in avoid:
            unusable.add(places.family(a))
        candidates = known_families() - unusable
        if st.get("engine_faults", {}).get(job) and not candidates:
            tried = fault_tried_text(st, job)
            emit(root, st, "没有别家可派", "{} 试过 {}；没有别家可派，任务书还在队列里。修好其中一家或装一家别家工人后再起泵".format(job, tried), job=job, level="notify", step_mode=step_mode)
        if st.get("engine_faults", {}).get(job) and candidates and candidates <= rest:
            return "waiting", "等工人冷却/试用结束（{}）".format("、".join(sorted(candidates)))
        ur = quota.unavailable_reasons(root, role=spec.get("role", ""), typ=spec.get("type", ""),
                                      priority=bool(spec.get("front") or spec.get("priority_marked")),
                                      job_thing=thing, authors=avoid, exclude_fams=sorted(fault_exclusions(st, job)),
                                      now=time.time())
        if not ur["installed"]:
            emit(root, st, "没有可选的工人", "装一家工人或写好引擎行（fac agents use），{} 留在队列里，再起泵".format(job), job=job, level="stop", step_mode=step_mode)
        now = time.time()
        # 作者家（这件审验自己要避开的）只是“这一件不能用它们”，不是“没工人”：剩下的候选要是全在短冷却或工人故障冷却里，
        # 就等最早恢复的那家，到点自己会派。工人故障冷却到点自动恢复，挂起的话签名不变、永远解不开，所以故障也只等不挂。
        # 不叫停整轮：叫停会把排在后面的作者活一起饿死
        elig = [x for x in ur["items"] if x["kind"] != "author"]
        if elig and all(x["kind"] in WAIT_STALL_KINDS for x in elig):
            resets = [t for t in (fault_reset(x["engine"], now) if x["kind"] == "fault" else int(x.get("until") or 0) for x in elig) if t > now]
            spec["_wait_until"] = min(resets) if resets else 0
            return "waiting", "{}：{}".format(QUOTA_WHY, "；".join(ur["lines"]))
        if ur["lines"]:
            act = "{}。{} 留在队列里，再起泵".format("；".join(ur["lines"]), job)
        else:
            act = "{} 留在队列里，再起泵".format(job)
        if step_mode and ur["items"] and not elig and spec.get("role") in JUDGE_ROLES:
            # --step 里只挂这一件：机器上装了工人，只是这件审验能用的几家全是写过这条分支的（或出了故障）。别的活照派，不连累；
            # 任务书、闸要的文件、开工/合并的账变了自动解除（见 gate_sig）
            emit(root, st, "没有可选的工人", act, job=job, level="suspend", step_mode=step_mode)
        emit(root, st, "没有可选的工人", act, job=job, level="stop", step_mode=step_mode)
    until = quota_held(st, job, eng, read_text(spec["brief"]))
    if until:
        quota.release_free_solo(eng, thing_of(job))
        spec["_wait_until"] = until
        return "waiting", "{}，{} 到 {} 再试".format(QUOTA_WHY, eng, enginefault.cooling_clock(until))
    spec["_engine"] = eng
    extra = inflight_reservations(root, st, active_project_leases(root))
    pchk = _cached_placement(round_capfull, eng, spec) or placement_check(root, job, eng, spec, extra, fair=step_mode)
    ok, why, placement = pchk
    placement_permanent = bool(pchk.permanent) if hasattr(pchk, "permanent") else _permanent_blocker(why)
    if not ok:
        quota.release_free_solo(eng, thing_of(job))
        _remember_capfull(round_capfull, eng, pchk, spec)
        # 验收任务书没二选一是写错，不是放不下：挂起单件，任务书改了自动解除（老泵里保持留队，到时限照旧叫停不动）
        if step_mode and why.endswith(placing.UI_ASK):
            emit(root, st, "ui 没二选一", "{}：{}".format(job, why), job=job, level="suspend", step_mode=step_mode)
        # 审验没点名引擎、异族放不下（并发满/资源等）、非 UI_ASK、且不是 strict：按 prefer 立刻试同家新会话
        if spec.get("role") in JUDGE_ROLES and not spec.get("engine") and not why.endswith(placing.UI_ASK) \
                and quota.cross_family_mode(root) != "strict":
            why0 = why
            thing = thing_of(job)
            authors = author_names(root, thing, spec, st)
            avoid_fams = []
            for a in authors:
                f = places.family(a)
                if f and f not in avoid_fams:
                    avoid_fams.append(f)
            excluded = fault_exclusions(st, job)
            ff = quota.free_failed_families(root, thing)
            est_lines = spec.get("estimate_lines")
            is_rework = bool(spec.get("type") == "返工" or spec.get("type_raw") == "返工"
                             or int((st.get("rounds") or {}).get(thing, 0) or 0) >= 1
                             or quota.rework_return_reason(spec.get("engine_reason") or ""))
            priority = bool(spec.get("front") or spec.get("priority_marked"))
            tried = [eng]
            perms = [placement_permanent]
            for _ in range(len(quota.list_engines())):
                cand = quota.select_engine(root, spec.get("role", ""), nots=sorted(excluded), priority=priority,
                                           job_thing=thing, demote_free=sorted(ff), authors=avoid_fams,
                                           exclude_engines=tried, estimate_lines=est_lines, rework=is_rework)
                cand_eng = cand.get("engine") or ""
                if not cand_eng or cand_eng in tried:
                    break
                if avoided_engine(root, cand_eng) or quota_held(st, job, cand_eng, read_text(spec["brief"])):
                    quota.release_free_solo(cand_eng, thing_of(job))
                    tried.append(cand_eng)
                    continue
                pchk2 = _cached_placement(round_capfull, cand_eng, spec) or placement_check(root, job, cand_eng, spec, extra, fair=step_mode)
                ok2, why2, placement2 = pchk2
                perm2 = bool(pchk2.permanent) if hasattr(pchk2, "permanent") else _permanent_blocker(why2)
                if ok2:
                    eng = cand_eng
                    spec["_engine"] = eng
                    if places.family(eng) in avoid_fams:
                        spec["_cross_family_fallback"] = True
                    ok, why, placement = ok2, why2, placement2
                    break
                # 起成了别的工人也不清记着的旧工人：账号并发按各家自己在跑的件数算，起了一家不占另一家的名额，下一轮再重新试
                _remember_capfull(round_capfull, cand_eng, pchk2, spec)
                quota.release_free_solo(cand_eng, thing_of(job))
                tried.append(cand_eng)
                perms.append(perm2)
            if not ok:
                spec["_wait_permanent"] = all(perms)
                return "waiting", "放不下：{}".format(why0)
        else:
            spec["_wait_permanent"] = placement_permanent
            return "waiting", "放不下：{}".format(why)
    spec["_placement"] = placement
    if launch(root, job, spec, st, dispatch.children, step_mode):   # 出队在 launch 里，起进程后马上做
        for w in placement.get("need_warn") or []:
            print("提醒：{}".format(w), flush=True)   # 需要行没认出来的：派工时说出来，不许静默
        inflight.add(job)
        if flow.enabled() and flow_ctx is not None:
            flow_ctx.setdefault("running", []).append(spec)   # 同一轮后面那件马上看到它的地盘，不等下一轮占用账
            if width_counts(spec):
                flow_ctx["left"] = max(0, int(flow_ctx.get("left", 0)) - 1)
        return "launched", ""
    quota.release_free_solo(eng, thing_of(job))
    return "skip", ""


def dispatch(root, st, step_mode=False, max_n=None):
    """对依赖已满足的，按优先、先来后到逐件试放；放得下就起。--step 里任何一件的错不中止整轮。
    返回 (派出的活名, 留队原因行, 留队结构化 [{job,why,since}], 项目级停试原因)。"""
    queue = scan_queue(root)
    ready = {r["job"] for r in prune_ready(root)}
    landed = landed_jobs(root)
    prune_suspended(root, st, queue)
    leases = active_project_leases(root)
    inflight = set(st.get("inflight", {})) | {x.get("job") for x in leases}
    rows = sorted(queue.values(), key=queue_order)
    if step_mode:
        kept = []
        for spec in rows:
            sus = st.get("suspended", {}).get(spec["name"])
            if sus:
                sig = gate_sig(root, spec["name"], sus.get("reason", ""))
                if brief_hash(read_text(spec["brief"])) == sus.get("hash") and sus.get("files", "") == sig:
                    continue   # 挂起中：任务书和闸要的文件都没变就不再试，也不算进这一波的宽度
                st["suspended"].pop(spec["name"], None)   # 任务书改了，或闸要的文件（premise.md 这些）补上了：自动解除
                print("挂起解除：{}（{}）".format(spec["name"], "任务书改了" if brief_hash(read_text(spec["brief"])) != sus.get("hash") else "闸要的文件补上或改过了"), flush=True)
            kept.append(spec)
        rows = kept
    flow_ctx = None
    if flow.enabled():
        front = [x for x in rows if x.get("front")]
        rest = [x for x in rows if not x.get("front")]
        rows = flow.sort_specs(front) + flow.sort_specs(rest)   # 最前：是 排最前，其余照 0.12 的 flow.sort_specs
        flow_ctx = flow_dispatch_context(root, st, rows, queue=queue)
    else:
        st.pop("width", None)
    launched, waiting, stop = [], [], ""
    round_capfull = {}   # 这一轮里已经试出账号并发满的工人 {工人: (原因, 永久)}：同轮别件同家的不再起 placing（2026-12-30 线上：十几件审验挤同一家满员的工人，逐件起 placing 子进程，单步超 120 秒被掐，排在后面的作者活饿死）；只记评过全部候选的试放，收窄过候选的不读不记
    for spec in rows:
        job = spec["name"]
        sus = st.get("suspended", {}).get(job)
        if sus:
            sig = gate_sig(root, job, sus.get("reason", ""))
            if brief_hash(read_text(spec["brief"])) == sus.get("hash") and sus.get("files", "") == sig:
                continue   # 挂起中：任务书和闸要的文件都没变就不再试
            st["suspended"].pop(job, None)   # 任务书改了，或闸要的文件（premise.md 这些）补上了：自动解除，不用再改任务书
            print("挂起解除：{}（{}）".format(job, "任务书改了" if brief_hash(read_text(spec["brief"])) != sus.get("hash") else "闸要的文件补上或改过了"), flush=True)
        if step_mode:
            pass
        if not step_mode:
            code, why = dispatch_one(root, st, spec, queue, inflight, ready, landed, step_mode, max_n, len(launched), flow_ctx, round_capfull)
        else:
            try:
                code, why = dispatch_one(root, st, spec, queue, inflight, ready, landed, step_mode, max_n, len(launched), flow_ctx, round_capfull)
            except Wake as w:
                if w.level == "suspend":
                    # “没有可选的工人”只是标题，逐家原因（写过这条分支、冷却、故障）在 action 里：挂起记录带上它，
                    # dispatch status 的“停着：…”才说得清是哪几家为什么派不了。只改挂起记录；事件里的 reason 照旧是那句短话
                    why_sus = "{}：{}".format(w.reason, w.action) if w.reason == "没有可选的工人" and w.action else w.reason
                    suspend_job(root, st, w.job or job, why_sus)
                elif w.level == "stop":
                    stop = stop or w.reason
                    break   # 项目本轮停试
                continue   # notify：什么都不停
            except Exception as e:
                append_event(root, st, job, "这件处理出错", "试放 {} 时出错（{}：{}）。这件先跳过，别的活照派".format(job, type(e).__name__, compact(str(e), 200)))
                continue
        if code == "launched":
            launched.append(job)
        elif code == "waiting":
            # until：等额度的那几家最早几点重置（dispatch_one 记在 spec 上）；自己常驻的泵睡到这个点就醒，不多等一整个兜底
            perm = spec.pop("_wait_permanent", None)
            if perm is None:
                perm = _permanent_blocker("{} {}".format(job, why))
            waiting.append({"job": job, "why": why, "since": int(spec.get("mtime", 0)),
                            "until": int(spec.get("_wait_until") or 0), "permanent": bool(perm)})
    blockers = ["{} {}".format(w["job"], w["why"]) for w in waiting if not w["why"].startswith(QUOTA_WHY) and not w["why"].startswith("等依赖 ")]   # 等额度的到点自己会派；依赖在跑/在排是正常排队，都不算“队列派不动”
    return launched, blockers, waiting, stop


dispatch.children = {}


def quick_waiting(root, st, why):
    """本轮停试时不逐件试放，只按队列快照报谁在等：why 就是停试原因。"""
    leases = active_project_leases(root)
    inflight = set(st.get("inflight", {})) | {x.get("job") for x in leases}
    out = []
    for spec in sorted(scan_queue(root).values(), key=lambda x: (-x["prio"], x["mtime"], x["name"])):
        if spec["name"] in inflight or spec["name"] in st.get("suspended", {}):
            continue
        out.append({"job": spec["name"], "why": why, "since": int(spec.get("mtime", 0)),
                    "permanent": _permanent_blocker("{} {}".format(spec["name"], why))})
    return out


def queue_signature(root):
    parts = []
    for base in (placing.leases_dir(), queue_dir(root)):
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames.sort()
            for name in sorted(filenames):
                if name.endswith(".tmp"):
                    continue
                p = os.path.join(dirpath, name)
                try:
                    parts.append("{}:{}".format(os.path.relpath(p, base), os.path.getmtime(p)))
                except OSError:
                    pass
    return "|".join(parts)


def wait_for_trigger(root, seconds):
    """轻量看占用账/队列文件变动；没变就等到兜底秒数。重活仍在下一轮循环里做。"""
    first = queue_signature(root)
    end = time.time() + seconds
    while time.time() < end:
        time.sleep(min(1.0, max(0.05, end - time.time())))
        if queue_signature(root) == first:
            continue
        # 一连串写入时等它安静一下再进下一轮，不让泵空转
        time.sleep(0.2)
        return


def update_stuck(root, st, launched, blockers, step_mode=False, waiting=None):
    busy = bool(st.get("inflight")) or bool(active_project_leases(root))
    if launched or busy or not blockers:
        st.pop("stuck_key", None)
        st.pop("stuck_since", None)
        st.pop("wait_notify_sent", None)
        return ""
    perm_by_job = {}
    why_by_job = {}
    for w in waiting or []:
        if isinstance(w, dict) and w.get("job"):
            job = w["job"]
            why = str(w.get("why") or "")
            why_by_job[job] = why
            if "permanent" in w:
                perm_by_job[job] = bool(w.get("permanent"))
            else:
                perm_by_job[job] = _permanent_blocker(why)
    permanent = []
    blocker_jobs = []
    perm_key_parts = []
    for b in blockers:
        parts = str(b).split(None, 1)
        job = parts[0] if parts else ""
        why_text = parts[1] if len(parts) > 1 else why_by_job.get(job, "")
        if job:
            blocker_jobs.append(job)
        is_perm = perm_by_job[job] if job in perm_by_job else _permanent_blocker(why_text or b)
        if is_perm:
            permanent.append(b)
            cats = _permanent_categories(why_text or why_by_job.get(job, ""))
            perm_key_parts.append("{}:{}".format(job, "+".join(cats) if cats else "永久"))
    now = time.time()
    if not permanent:
        # 可自愈的瞬态等待：不停泵，持续超阈值只发一次 notify；key 只看阻塞活名，不拼实时容量/负载数字
        key = "T:" + ",".join(sorted(blocker_jobs))
        if st.get("stuck_key") != key:
            st["stuck_key"] = key
            st["stuck_since"] = now
            st.pop("wait_notify_sent", None)
            return ""
        try:
            notify_s = float(os.environ.get("FAC_PUMP_WAIT_NOTIFY_S", "900"))
        except (TypeError, ValueError):
            notify_s = 900.0
        if now - float(st.get("stuck_since", now)) >= notify_s and not st.get("wait_notify_sent"):
            st["wait_notify_sent"] = True
            detail = "；".join(blockers[:5])
            action = "有活在等资源释放：{}。持续超过 {} 秒，资源空出后自动再派".format(detail, int(notify_s))
            append_event(root, st, "", "队列在等", action, level="notify")
            print("队列在等：" + action, flush=True)
        return ""
    key = "P:" + "\n".join(sorted(perm_key_parts))
    if st.get("stuck_key") != key:
        st["stuck_key"] = key
        st["stuck_since"] = now
        st.pop("wait_notify_sent", None)
        return ""
    try:
        limit = float(os.environ.get("FAC_PUMP_STUCK_S", "60"))
    except (TypeError, ValueError):
        limit = 60.0
    if now - float(st.get("stuck_since", now)) >= limit:
        detail = "；".join(permanent[:5])
        if step_mode:
            append_event(root, st, "", "队列派不动", "有活但 {} 秒一直派不动：{}。改任务书、资源或场所后再起泵".format(int(limit), detail))
            return "队列派不动"
        emit(root, st, "队列派不动", "有活但 {} 秒一直派不动：{}。改任务书、资源或场所后再起泵".format(int(limit), detail), level="stop")
    return ""


def recover_inflight(root, st):
    """泵（或一步）起动时：占用账里本项目还在跑的活收进 inflight，不重复派、结果照收；
    被杀在“记 pid”和“出队”之间的，队列里那份（同指纹）就是 inflight 里这件自己，去掉，别当新入队。"""
    for x in active_project_leases(root):
        job = x.get("job")
        if job and job not in st["inflight"]:
            old_brief = os.path.join(root, "_tmp", "factory", job, "brief.md")
            st["inflight"][job] = {"pid": x.get("pid", 0), "proc_start": x.get("proc_start", ""), "engine": x.get("engine", ""), "role": x.get("role", ""),
                                   "started": x.get("ts", time.time()), "worktree": "", "before_head": read_text(os.path.join(root, "_tmp", "factory", job, "before_head")).strip(),
                                   "recovered": True, "log_offset": 0, "brief_hash": brief_hash(read_text(old_brief))}
    for job, info in list(st.get("inflight", {}).items()):
        if not info.get("pid"):
            continue   # 还没起来的“要派”：队列里那份留着，核出没起来要靠它重派
        drop_queue_dup(root, job, info)


def pump_round(root, st, step_mode=False, max_n=None):
    """一轮：收结果、整轮通知、试放。老泵的循环和 --step 调同一个函数；老泵里叫醒抛出去退出，行为不变。
    返回 {"launched": [活名], "blockers": [留队原因行], "waiting": [{job,why,since}], "stop": 项目级停试原因}。"""
    try:
        wakes.sweep_running(root)   # 每轮顺手清 running/ 里的死登记（核对启动时间；等额度、远程在跑的不清）
    except Exception:
        pass
    try:
        quota.refresh_due(root)   # 每 10 分钟查一次；查不到不影响派活
    except Exception:
        pass
    stop = finalize_finished(root, st, dispatch.children, step_mode)
    try:
        if requeue_cleared_dropped(root, st):
            save_state(root, st)
    except Exception as e:
        append_event(root, st, "", "这件处理出错", "清旧 --drop 标记时出错（{}：{}）。下一轮再试".format(type(e).__name__, compact(str(e), 200)))
    try:
        if reap_dropped_checks(root, st):
            save_state(root, st)
    except Exception as e:
        append_event(root, st, "", "这件处理出错", "收口已 --drop 的排队检查步时出错（{}：{}）。下一轮再试".format(type(e).__name__, compact(str(e), 200)))
    for thing in list((st.get("checks") or {})):
        plan = (st.get("checks") or {}).get(thing)
        if not isinstance(plan, dict) or plan.get("said"):
            continue
        steps = plan.get("steps")
        if not isinstance(steps, dict) or not any(isinstance(x, dict) and x.get("status") == "DROPPED" for x in steps.values()):
            continue
        try:
            conclude(root, st, thing, step_mode)
        except Wake:
            if not step_mode:
                raise
    if step_mode:
        flush_deferred_wakes(root, st, True)   # 收尾时压着的事先说：这一轮接着派的事（比如没有别家可派）写在后头，同一件活留最新一条时不会把更新的事盖掉
    try:
        launch_ci(root, st, step_mode)   # 排上的 CI 那道：没在跑就起（被杀重起接着等，不重推）
    except Exception as e:
        append_event(root, st, "", "这件处理出错", "起 CI 那道时出错（{}：{}）。下一轮再试".format(type(e).__name__, compact(str(e), 200)))
    rows = prune_ready(root)
    if len(rows) >= 3:
        batch_remind_due(root, st, rows, "pending_ge_3",
                         "待合并攒到 {} 件（{}）：跑一次批量合并（fac land），合完再起泵".format(len(rows), "、".join(r["job"] for r in rows)), step_mode)
    elif rows and time.time() - rows[0]["ts"] >= int(os.environ.get("FAC_PUMP_BATCH_S", "3600")):
        batch_remind_due(root, st, rows, "oldest_60m",
                         "最老的 {} 等了 60 分钟：跑一次批量合并（fac land），合完再起泵".format(rows[0]["job"]), step_mode)
    queue = scan_queue(root)
    if prune_suspended(root, st, queue):
        st.pop("stop", None)
    leases = active_project_leases(root)
    if queue or leases or st.get("inflight"):
        forget_events(st, "", reason="队列空了")   # 又忙起来了：下次再空，照样叫一声
    elif st.pop("_idle_noted", None):
        forget_events(st, "", reason="队列空了")   # 这一轮的合并结论末尾已经带了一句“队列空了”，不单独叫
    else:
        round_note(root, st, "队列空了", "资源空着但没活可派：写下一批任务书进 .factory/queue/，再起泵", step_mode)
    # 收口即落盘：finalize_finished 末尾、launch_ci 各分支本来就各自落盘；这一次多保的是 finalize_finished 之后、
    # 试放之前那几步改的 state（conclude、prune_suspended 清旧挂起/清 stop、forget_events 清叫醒去重、batch_remind_due 提醒这些），
    # 并在进 dispatch 前留一份完整快照。dispatch() 队列一长会被调度室的单步时限掐掉，step() 末尾那次 save_state 就轮不到
    save_state(root, st)
    launched, blockers, waiting = [], [], []
    if step_mode:
        if max_n == 0:
            # 暂停时调度室叫 --max 0 只收结果：不试放、不记“队列派不动”、不记停试（撤了暂停马上能派，不用等重试间隔）
            waiting = quick_waiting(root, st, "本轮派件名额已满（--max 0）")
        else:
            since = time.time()
            if not stop:
                prev = st.get("stop")
                if prev and time.time() - float(prev.get("t", 0) or 0) < float(os.environ.get("FAC_PUMP_STOP_RETRY_S", STOP_RETRY_S)) \
                        and prev.get("sig") == queue_signature(root):
                    stop = prev.get("reason", "")   # 签名没变：本轮不重复试
                    since = prev.get("t")   # 停试从哪一刻算起不许刷新：调度室一两秒叫一步，刷了就永远等不到重试
                else:
                    st.pop("stop", None)   # 签名变了（或够久了）：再试
            if stop:
                waiting = quick_waiting(root, st, stop)
            else:
                launched, blockers, waiting, stop = dispatch(root, st, step_mode=True, max_n=max_n)
                ustuck = update_stuck(root, st, len(launched), blockers, step_mode=True, waiting=waiting)
                stop = stop or ustuck
            if stop:
                st["stop"] = {"reason": stop, "sig": queue_signature(root), "t": since}
    else:
        launched, blockers, waiting, stop = dispatch(root, st)
        update_stuck(root, st, len(launched), blockers, waiting=waiting)
    # fac dispatch status、health 照这个说排着的在等什么（调度室叫的一步、自己常驻的泵都走这里）。--max 0 没试放，上次试出来的原因留着
    old = st.get("waiting") if max_n == 0 and isinstance(st.get("waiting"), dict) else {}
    st["waiting"] = {w["job"]: old.get(w["job"]) or w["why"] for w in waiting}
    if not step_mode:
        flush_deferred_wakes(root, st, step_mode)
    return {"launched": launched, "blockers": blockers, "waiting": waiting, "stop": stop}


def waiting_text(by_job):
    """排着的活在等什么，写成一行（哪件、为什么、几点）：{活名: 原因}。没有在等的返回空。"""
    rows = ["{} {}".format(j, why) for j, why in sorted((by_job or {}).items()) if why]
    return "在等：" + "；".join(rows) if rows else ""


def say_waiting(said, by_job):
    """有活在等、又没东西可派：打一行在等什么。原因变了才再打（返回现在打过的这句），不刷屏；不算叫醒，不退出。"""
    text = waiting_text(by_job)
    if text and text != said:
        print(text, flush=True)
    return text


def pump(root, minutes=0, poll=None):
    lock_fd = lock_pump(root)
    if lock_fd is None:
        print("已有泵在跑：{}".format(os.path.join(pump_dir(root), "lock")), flush=True)
        return 2
    st = load_state(root)
    recover_inflight(root, st)
    save_state(root, st)
    started = time.time()
    poll = float(os.environ.get("FAC_PUMP_POLL", poll or 60))
    deadline = started + minutes * 60 if minutes else None
    old_term = _arm_sigterm()
    try:
        write_listener(root, "pump", started, deadline)
        said = ""
        while True:
            st["loops"] = int(st.get("loops", 0)) + 1
            res = pump_round(root, st) or {}
            st["settled"] = int(st.get("settled", 0)) + 1
            save_state(root, st)
            if deadline and time.time() >= deadline:
                print("泵到点退出（{} 分钟），没叫的事".format(minutes), flush=True)
                return 0
            said = say_waiting(said, {w["job"]: w["why"] for w in res.get("waiting") or []})
            # 等额度的到点自己会派：重置时刻文件变动看不出来，只睡到最早那个重置点，别多等一整个兜底
            rest = min(poll, 60)
            resets = [float(w.get("until") or 0) for w in res.get("waiting") or [] if w.get("until")]
            if resets:
                rest = min(rest, max(0.2, min(resets) - time.time()))
            wait_for_trigger(root, rest)
    finally:
        cleanup_listener(root)
        _disarm_sigterm(old_term)


def project_cpu(root, st):
    """这个项目在用的核数：占用账里登记的，加起了还没登记的（泵自己的预留口径）。"""
    leases = active_project_leases(root)
    total = 0.0
    for row in list(leases) + inflight_reservations(root, st, leases):
        try:
            total += float(row.get("cpu") or 0)
        except (TypeError, ValueError):
            pass
    return round(total, 2)


def step(root, max_n):
    """跑一步：收完的收掉、按队列试放、最多派 max_n 件，打一行 JSON。拿不到泵锁退 11。"""
    lock_fd = lock_pump(root)
    if lock_fd is None:
        return 11
    st = load_state(root)
    recover_inflight(root, st)
    save_state(root, st)
    res = pump_round(root, st, step_mode=True, max_n=max_n)
    save_state(root, st)
    out = {"launched": res["launched"], "waiting": res["waiting"], "inflight": len(st.get("inflight", {})),
           "cpu": project_cpu(root, st), "suspended": sorted(st.get("suspended", {}).keys()),
           "events": len(unread_events(root)), "stop": res["stop"]}
    print(json.dumps(out, ensure_ascii=False, sort_keys=True), flush=True)
    return 0


def dispatch_dir():
    return os.path.join(fac_home(), "dispatch")


def dispatch_alive():
    """调度室在不在跑：alive 的进程活着（pid 加启动时间标识），且最后一轮在 5 分钟内。"""
    parts = read_text(os.path.join(dispatch_dir(), "alive")).split()
    if len(parts) < 3:
        return False
    try:
        last = float(parts[2])   # 写的是 epoch 秒，自检夹具带小数；float() 只认数、不执行字
        pid = int(parts[0])
    except ValueError:
        return False
    if not (last == last and 0 <= last < 10 ** 11) or pid < 0:   # nan、负数、inf 都当没有
        return False
    if time.time() - last > 300:
        return False
    return placing.process_alive(pid, parts[1])


def ensure_registered(root):
    """项目在册：dispatch/projects 一行一个项目根的真实路径，没登记就登记。"""
    d = dispatch_dir()
    os.makedirs(d, exist_ok=True)
    pf = os.path.join(d, "projects")
    real = os.path.realpath(root)
    if real not in read_text(pf).splitlines():
        with open(pf, "a", encoding="utf-8") as f:
            f.write(real + "\n")


def wait_events(root, minutes):
    """调度室在跑时 fac pump 不派活：没读的叫醒事件来了全打出来、记成已读、退出；没有就等到分钟数到点。
    读之前先把主控不在时暂存的叫醒按现在的状态生成；还作数的按“要你决定的 / 没跑起来的 / 可以合的”排，
    一件一条；过期的合成一行「另有 N 条已经过去了」（fac pump --expired 看明细）。
    排着的活在等什么（调度室叫的那一步记在状态里）也打一行，变了才再打：不算叫醒，不退出。"""
    started = time.time()
    deadline = started + minutes * 60 if minutes else None
    grace, gone = float(os.environ.get("FAC_PUMP_DISPATCH_GRACE_S", "120")), None
    old_term = _arm_sigterm()
    try:
        write_listener(root, "wait", started, deadline)
        said = ""
        try:
            wakes.sweep_running(root)
        except Exception:
            pass
        with wakes.event_lock(root):
            wakes.materialize_pending_locked(root)
        wakes.touch_reader(root)
        last_touch = time.time()
        touch_every = min(60.0, max(0.2, wakes.quiet_s() / 3.0))
        while True:
            now_loop = time.time()
            if now_loop - last_touch >= touch_every:
                wakes.touch_reader(root)
                last_touch = now_loop
            if os.path.exists(wakes.pending_path(root)):
                with wakes.event_lock(root):
                    wakes.materialize_pending_locked(root)
            raw = wakes.unread_raw(root)
            if raw:
                eff, exp = wakes.effective_events(root, rows=raw)
                for e in eff:   # 先打印后记已读：打到一半断了，没打出来的下回还是没读（合并同句在 wakes.effective_events 里）
                    reason = placing.safe_text(e.get("reason", ""))   # 给人看的文字（可能是工人报告里抄来的）：控制字符不走终端
                    action = placing.safe_text(e.get("action", ""))
                    try:
                        n = int(e.get("count", 1) or 1)
                    except (TypeError, ValueError):
                        n = 1
                    print("叫醒：{}：{}{}".format(reason, action, "（同样的 {} 条）".format(n) if n > 1 else ""), flush=True)
                if exp:
                    print("另有 {} 条已经过去了（看明细：fac pump --expired）".format(wakes.expired_total(exp)), flush=True)
                    wakes.log_expired(root, exp)
                mark_read(root, max(wakes._as_int(e.get("id"), 0) for e in raw))
                return 0
            if deadline and time.time() >= deadline:
                print("泵到点退出（{} 分钟），没叫的事".format(minutes), flush=True)
                return 0
            said = say_waiting(said, load_state(root).get("waiting") or {})
            # 调度室不给空闲的项目走步子，“队列空了”没人写事件：自己看一眼，没排队、没在跑就照老样子叫醒
            if not scan_queue(root) and not active_project_leases(root) and not (load_state(root).get("inflight") or {}) and not wakes.unread_raw(root):
                print("叫醒：队列空了：资源空着但没活可派：写下一批任务书进 .factory/queue/，再起泵", flush=True)
                return 0
            if dispatch_alive():
                gone = None
            elif gone is None:
                gone = time.time()   # 换版、重启会断几秒到几十秒：接着等，别让主会话以为没事了
            elif time.time() - gone >= grace:
                print("调度室不在跑了：这次没派活也没等到事件。再跑一次 fac pump 就回到老样子自己派", flush=True)
                return 0
            try:
                wakes.sweep_running(root)
            except Exception:
                pass
            time.sleep(1)
    finally:
        cleanup_listener(root)
        _disarm_sigterm(old_term)


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("minutes_pos", nargs="?", type=float, default=None)
    ap.add_argument("--root", required=True)
    ap.add_argument("--minutes", type=float, default=None)
    ap.add_argument("--step", action="store_true")
    ap.add_argument("--max", type=int, default=1)
    ap.add_argument("--add", nargs=2, metavar=("JOB", "BRIEF"), help="fac add：把这份任务书放进队列（先核头部），不派活")
    ap.add_argument("--set", action="append", default=[], metavar="KEY=VALUE", help="跟 --add：命令行带来的头部行，盖过任务书里写的同一行")
    ap.add_argument("--ci", nargs=2, metavar=("ROOT", "活名"), help="内部用：跑 CI 那道（推临时检查分支、等结果、删分支），泵自己起")
    ap.add_argument("--expired", "--old", dest="expired", action="store_true", help="看已经过去（过期）的叫醒明细（含刚读过的）")
    args = ap.parse_args(argv)
    if args.expired:
        with wakes.event_lock(args.root):
            wakes.materialize_pending_locked(args.root)
        rows = wakes.expired_details(args.root)
        if not rows:
            print("没有已经过去的叫醒")
            return 0
        for r in rows:   # 给人看的文字（可能是工人报告里抄来的）：先过边界闸，控制字符不走终端
            cnt = placing.parse_uint(r.get("count"), 1)   # 账里写坏的次数当 1
            print("过期：{}（{}）{}：{}（{}）{}".format(
                placing.safe_text(r.get("t") or "", False), placing.safe_text(r.get("job") or "整个项目", False), placing.safe_text(r.get("reason") or ""),
                placing.safe_text(r.get("action") or ""), placing.safe_text(r.get("why") or "明细"), "，共 {} 条".format(cnt) if cnt > 1 else ""))
        return 0
    if args.add:
        return queue_add(args.root, args.add[0], args.add[1], args.set)
    if args.ci:
        try:
            return ci_main(args.ci[0], args.ci[1])
        except Exception:
            traceback.print_exc()
            return 1
    minutes = args.minutes if args.minutes is not None else (args.minutes_pos or 0)
    if args.step:
        try:
            return step(args.root, args.max)
        except Exception:
            traceback.print_exc()
            return 1
    if dispatch_alive():
        if startmod.can_auto_register(args.root):
            ensure_registered(args.root)
        return wait_events(args.root, minutes)
    try:
        return pump(args.root, minutes)
    except Wake as w:
        print("叫醒：{}：{}".format(w.reason, w.action), flush=True)
        return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
