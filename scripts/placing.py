#!/usr/bin/env python3
"""工厂派工调度：一个 place() 选场所，占用账、锁、排队票都在这里。

Input:  场所表（places.py）、任务书资源/需要行、项目 .factory 配置、~/.config/factory/leases/、项目 origin 的地址（只读本地 git 配置，不联网）
Output: place() 的结构化决定；wait 循环帮 fac run 排队；leases/ 下一行一条 JSON 占用登记
Pos:    调度改造第 2 步。fac plan 调它不登记，fac run 调它登记；fac go 只是 fac run 的别名。
"""
import argparse
import contextlib
import fcntl
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import places as places_mod  # noqa: E402
try:   # scripts/efficiency.py：同项目软亲和的热表。老自检夹具只拷了部分脚本时没有它：软亲和配置当关掉，照常选场所，不崩
    import efficiency  # noqa: E402
except ImportError:   # pragma: no cover
    efficiency = None

CFG = places_mod.CFG
stage_failure_verdict = places_mod.stage_failure_verdict   # 兼容直接跟着 placing 调冷却判定的调用方；实现只在 places.py 一处
HERE = os.path.dirname(os.path.abspath(__file__))
QUEUE_POLL = 30
QUEUE_MAX = 3600
STARTING_MEM_S = 60
# 工人活的 CPU：起步这么多秒按登记全扣，之后按登记的这个比例扣（机器实测占用更高就按实测，见 free_detail）。
# 依据（2026-12-15，9 个项目 793 件活的账）：作者活登记 2 核，平均用量中位 0.15 到 0.41 核、九成不到 0.91 核，大半时间在等模型；
# 一直按登记扣，机器七成闲着也排队。按 0.45 扣了半天再看 176 件：不管登记 1 核还是 2 核，九成不到 0.5 核，账上订满 7 核的机器实测只用 1.2 核，改成 0.3。构建活照登记扣到底
# 起步窗可由机器级 FAC_STARTING_CPU_S / FAC_STARTING_MEM_S 覆盖（环境变量 > 本机 config > 缺省），非法/负值回退缺省
STARTING_CPU_S = 90
SETTLED_CPU_SHARE = 0.3
# 账号并发上限（用户 2026-12-14）：devin 在自己机器上同时最多 6 个；zcode 不设，交给资源。
# 插件 meta 写 account_cap=no 的场所（借来的别家机器）不算进来。要改就配 FAC_CAP_<工人>=N（环境变量或这台机器的 ~/.config/factory/config；账号并发是机器级的，项目 config 里写了不算），或在启动脚本头部写“# 账号并发上限：N”（优先级 FAC_CAP > WORKER_CAPS > 脚本头部，唯一真源 static_cap_limit）。
WORKER_CAPS = {"devin": 6}
DRIVER_TYPES = {"host", "shared"}


def plugin_of(typ):
    """场所插件（仓库不认识的类型由本机 ext/places/<类型>/ 接）；仓库自己的类型返回空字典。"""
    return places_mod.plugin(typ) or {}


def plugin_meta(typ):
    """插件 meta 的键值（仓库自己的类型、没装插件的返回空字典）。"""
    return plugin_of(typ).get("meta") or {}


def group_key(place, meta):
    """同一处的几种用法（登记里同名不同类型）共用一份占用：组名加场所名。插件 meta 没写 group 的不共用。"""
    g = meta.get("group")
    return g + "/" + place["name"] if g else ""


def driver_for(typ):
    """这类场所由谁驱动：插件自带 driver 就用它；否则（host、shared，和只有 connect 或只改排序授权的插件类型）用仓库的 remote.sh。
    connect 是插件的备通道脚本，remote.sh 的 ssh、rsync、git 都走它。local 返回都是空的。"""
    plug = plugin_of(typ)
    d = {"driver": "", "connect": plug.get("connect") or ""}
    if plug.get("driver"):
        d["driver"] = plug["driver"]
    elif typ in DRIVER_TYPES or plug:
        d["driver"] = os.path.join(HERE, "drivers", "remote.sh")
    return d


def leases_dir(create=False):
    d = os.path.join(CFG, "leases")
    if create:
        os.makedirs(d, exist_ok=True)
        os.makedirs(os.path.join(d, "queue"), exist_ok=True)
    return d


def _part(x):
    return re.sub(r"[^A-Za-z0-9_.\-\u4e00-\u9fff]+", "_", str(x or ""))


def lease_name(place, project, job, engine):
    """占用登记文件名的唯一出处：登记、查询、释放都只许调它。"""
    return "{}__{}__{}-{}".format(_part(place), _part(project), _part(job), _part(engine))


def lease_path(place, project, job, engine):
    return os.path.join(leases_dir(), lease_name(place, project, job, engine))


def process_start(pid):
    """进程启动时间。Linux 用 /proc 的 boot 后滴答数；别的系统用 ps 的启动时间文本。
    返回值一定是一个词：alive、pause 这些文件按空格分栏，ps 的“Mon Dec 15 …”带空格，原样写进去就分错栏，
    Mac 上的调度室会永远被当成没在跑（2026-12-15 CI 抓到的）。语言和时区写死：systemd 和终端里设的不同，比出来会对不上。"""
    pid = int(pid)
    stat = "/proc/{}/stat".format(pid)
    try:
        with open(stat, encoding="utf-8") as f:
            text = f.read()
        return text[text.rfind(")") + 2:].split()[19]
    except (OSError, IndexError):
        pass
    try:
        p = subprocess.run(["ps", "-o", "lstart=", "-p", str(pid)], capture_output=True, text=True, timeout=3,
                           env=dict(os.environ, LC_ALL="C", TZ="UTC"))
        return "_".join((p.stdout or "").split())
    except (OSError, subprocess.TimeoutExpired):
        return ""


def process_alive(pid, start):
    """进程号加启动时间都对上才算还活着，防进程号复用。"""
    try:
        os.kill(int(pid), 0)
    except (OSError, ValueError):
        return False
    return bool(start) and process_start(pid) == str(start)


def read_json_line(path):
    try:
        with open(path, encoding="utf-8") as f:
            line = f.readline()
        d = json.loads(line)
        return d if isinstance(d, dict) else None
    except (OSError, ValueError):
        return None


def read_leases():
    out = []
    d = leases_dir()
    try:
        names = os.listdir(d)
    except OSError:
        return out
    for name in names:
        if name.startswith(".") or name == "queue" or name.endswith(".tmp"):
            continue
        path = os.path.join(d, name)
        if not os.path.isfile(path):
            continue
        row = read_json_line(path)
        if row:
            row["file"] = path
            row["lease_name"] = name
            out.append(row)
    return out


def write_lease(row):
    """登记一条占用。文件必须不存在；调用方已经握着锁。"""
    leases_dir(create=True)
    path = lease_path(row["place"], row["project"], row["job"], row["engine"])
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    return path


def find_lease(place, project, job, engine):
    """查询登记也走 lease_name()，不和登记处各拼各的。"""
    row = read_json_line(lease_path(place, project, job, engine))
    if row:
        row["file"] = lease_path(place, project, job, engine)
    return row


def release_lease(path, pid=None):
    """释放登记。pid 给了就对上才删，避免迟到进程删掉新登记。"""
    row = read_json_line(path)
    if row is None:
        return False
    if pid is not None and str(row.get("pid")) != str(pid):
        return False
    try:
        os.unlink(path)
        return True
    except OSError:
        return False


def quota_waiting(root, job, engine):
    """这件活是不是真有进程在等额度恢复：登记在，等的那个进程还活着，恢复时刻也没过去太久。进程被强杀会留下登记，光看文件在不在，真卡住的就被瞒掉了。"""
    try:
        with open(os.path.join(root, "_tmp", "factory", "quota-wait", "{}@{}".format(job, engine)), encoding="utf-8") as fh:
            f = fh.read().rstrip("\n").split("\t")
        return quota_row_alive(f)
    except (OSError, UnicodeDecodeError):
        return False


def quota_row_alive(f, grace=900):
    """等额度登记的一行（恢复时刻、进程号、…）还算不算数。到点以后有一两分钟错开，宽放一刻钟。"""
    try:
        until, pid = int(f[0]), int(f[1])
    except (ValueError, IndexError):
        return False
    if not 0 < until < 10 ** 10:
        return False   # 时刻写坏了
    start = process_start(pid) if pid > 0 else ""
    if len(f) > 7 and f[7] and start != f[7]:
        return False   # 进程号被别的进程顶了：等的那个早不在了
    return start != "" and time.time() <= until + grace


def worker_done_at(out, since=0):
    """工人这一轮什么时候干完的（时间戳，没干完是 0）。远程的活先写 worker-rc，拉回、清理全完才写 rc，所以两个都看，取早的。"""
    ts = []
    for f in ("worker-rc", "rc"):
        try:
            mt = os.path.getmtime(os.path.join(out, f))
            if mt >= float(since or 0) - 1:
                ts.append(mt)
        except (OSError, TypeError, ValueError):
            pass
    return min(ts) if ts else 0


HELD_RETRY_FIRST_S = 300      # 保留的占用头一次多久后自动再收：5 分钟
HELD_RETRY_MAX_S = 6 * 3600   # 之后每次翻倍，最长隔 6 小时


def held_retry_first():
    """头一次自动再收的间隔（秒）。环境变量可调短，只认 1 到 86400 的整数。"""
    for k in ("FAC_DISPATCH_HELD_FIRST_S", "FAC_DISPATCH_HELD_RETRY_S", "FAC_DISPATCH_HELD_S",
              "FAC_DISPATCH_HELD_RETRY_FIRST_S", "FAC_HELD_RETRY_FIRST_S", "FAC_HELD_RETRY_S",
              "FAC_HELD_FIRST_S", "FAC_HELD_RETRY_BASE_S", "FAC_HELD_RECHECK_S", "FAC_HELD_RECOVER_S",
              "FAC_RECOVER_RETRY_S", "FAC_DISPATCH_RECOVER_FIRST_S", "FAC_DISPATCH_RECOVER_S",
              "FAC_DISPATCH_RETRY_S"):
        v = os.environ.get(k)
        if v:
            try:
                n = float(v)
            except ValueError:
                n = 0.0
            if 0 < n <= 86400:
                return n
    return float(HELD_RETRY_FIRST_S)


def held_next_time(row, now=None):
    """这条保留的占用下次什么时候再试（epoch）。记了 recov_next 就按它；没记的按 held_ts（或 ts）加头一次间隔。"""
    try:
        nxt = float(row.get("recov_next") or 0)
        if nxt > 0:
            return nxt
    except (TypeError, ValueError):
        pass
    try:
        base = float(row.get("held_ts") or row.get("ts") or 0)
    except (TypeError, ValueError):
        base = 0.0
    if base <= 0:
        base = time.time()
    return base + held_retry_first()


def held_backoff(attempt):
    """第 attempt 次失败以后隔多久再试：头一次 5 分钟起，之后每次翻倍，封顶 6 小时。"""
    n = max(1, int(attempt or 1))
    return min(HELD_RETRY_MAX_S, held_retry_first() * (2 ** n))


def update_lease(path, **fields):
    """改登记里的字段（调用方握 lease_lock）。"""
    row = read_json_line(path)
    if row is None:
        return False
    for k, v in fields.items():
        if v is None:
            row.pop(k, None)
        else:
            row[k] = v
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, path)
    return True


def hold_lease(path, why, idle=False, **extra):
    """标保留：远程还有没回本机的东西（拉回失败、重派保护拦下）。带 held 的登记不会过期，只有恢复命令核对通过后释放。
    extra（工作树、时限、角色）记进登记，fac health 拼恢复命令要用；已经有了的不覆盖。
    idle 表示工人已经停干净，只剩远程目录待收：登记不再占核、内存和名额。"""
    row = read_json_line(path)
    if row is None:
        return False
    row["held"] = why
    if idle:
        row["idle"] = True   # 工人已经停干净，只剩文件没收回：留着登记护住那份目录，不再占核、内存和名额（free_detail、cap_count 都跳过它）
    row.setdefault("held_ts", int(time.time()))
    for k, v in extra.items():
        if not v:
            continue
        if k in ("wt", "tmo", "role"):
            row.setdefault(k, v)
        else:
            row[k] = v
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, path)
    return True


READONLY_HELD_ROLES = ("审查", "调研")
HELD_REMOTE_MISSING_MARKS = ("远程工作目录不在", "远程目录不在", "远程目录缺失", "没有头可取")
HELD_LOG_TAIL_BYTES = 131072
HELD_LOG_SEGMENT_LINES = 20   # 同 fac held-recover 给人看的 tail -n 20：一份追加写的日志只拿末尾这么多行当最近一次
HELD_TIMEOUT_MARKS = ("秒内没返回", "没返回（超时）", "连接超时", "timed out")


def _read_tail_text(path, limit=HELD_LOG_TAIL_BYTES):
    """只读日志末尾。读不到按空串：能不能结案由调用方按 fail-closed 判。"""
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as f:
            if size > limit:
                f.seek(-limit, os.SEEK_END)
            data = f.read()
        return data.decode("utf-8", "replace")
    except (OSError, UnicodeError):
        return ""


def _log_name_safe(x):
    s = str(x or "")
    return bool(s) and "/" not in s and "\\" not in s and s not in (".", "..") and ".." not in s


def held_pull_log_paths(row, root="", recover_log=""):
    """这条 held 租约相关的拉回日志：这件活 out 目录里的原始/再收日志，加调度室 recover.log 里属于它的段。"""
    out = []
    job, engine = str(row.get("job") or ""), str(row.get("engine") or "")
    if root and _log_name_safe(job) and _log_name_safe(engine):
        od = os.path.join(root, "_tmp", "factory", job, "out-" + engine)
        for name in ("driver-recover.log", "driver-pull.log", "driver-pull-retry.log"):
            out.append((os.path.join(od, name), False))
    if recover_log:
        out.append((recover_log, True))
    return out


def _recover_log_for_job(path, job, engine, latest=False):
    """dispatch/recover.log 是全部租约共用的：有“这件保留的占用”段落标记时只取这件的段；
    测试夹具或手工截出来的单件日志没有段落标记，整份按这件的日志看。latest=True 只取最后一段：每段是一次拉回尝试，最后一段就是最近一次。"""
    text = _read_tail_text(path)
    if not text:
        return ""
    # 自动结案审计也写在 recover.log：它只是结论，不是那一次拉回失败的证据；留着会把“没有头可取”传染给后面的租约
    text = "\n".join(x for x in text.splitlines() if "自动结案死租约" not in x)
    if not text:
        return ""
    marker = "这件保留的占用："
    if marker not in text:
        return text
    want = "这件保留的占用：{}（{}）".format(job, engine)
    blocks, cur, take = [], [], False
    for line in text.splitlines():
        if line.startswith(marker):
            if take and cur:
                blocks.append("\n".join(cur))
            cur = [line]
            take = want in line
            continue
        if take:
            cur.append(line)
    if take and cur:
        blocks.append("\n".join(cur))
    if latest:
        return blocks[-1] if blocks else ""
    return "\n".join(blocks)


def _tail_lines(text, n=HELD_LOG_SEGMENT_LINES):
    lines = (text or "").splitlines()
    return "\n".join(lines[-n:])


HELD_ATTEMPT_MARK = "--- held-recover attempt "   # 调度室每起一次 fac held-recover 以前追加进 driver-recover.log 的尝试标记的开头


def _latest_attempt_segment(text):
    """只留最近一次拉回尝试的那一段：从最后一条尝试标记（HELD_ATTEMPT_MARK，行首几个空格不管：fac held-recover 把它缩进两格抄进 recover.log）
    起到文本末尾，末尾的「自动再收…」结果行也留着。文本里没有标记（旧日志、单次的 driver-pull.log、老夹具）原样返回。
    为什么要切：driver-recover.log 是追加写的，fac held-recover 只抄它的 tail -n 20；当次输出不足 20 行时上一轮的输出还留在那 20 行里。"""
    lines = (text or "").splitlines()
    start = 0
    for i, line in enumerate(lines):
        if line.lstrip(" ").startswith(HELD_ATTEMPT_MARK):
            start = i
    return "\n".join(lines[start:]) + ("\n" if lines and text.endswith("\n") else "")


def mark_held_attempt(root, job, engine, tries, when=None):
    """往 <root>/_tmp/factory/<job>/out-<engine>/driver-recover.log 追加一行「--- held-recover attempt <第几次> <UTC 时刻> ---」，
    把这次尝试和以前各次分开。活名、工人名不安全（带路径、是 . 或 ..）或写不进去都不挡恢复，返回空串；写成了返回这一行的文字。
    上一行没以换行结尾就先补一个换行，不让标记跟上一轮的最后一行粘在一起（粘上了就不在行首，切片认不出）。"""
    if not root or not _log_name_safe(job) or not _log_name_safe(engine):
        return ""
    path = os.path.join(root, "_tmp", "factory", job, "out-" + engine, "driver-recover.log")
    line = "{}{} {} ---".format(HELD_ATTEMPT_MARK, tries,
                                 time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() if when is None else when)))
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        ends_with_nl = True
        if os.path.exists(path) and os.path.getsize(path):
            with open(path, "rb") as f:
                f.seek(-1, os.SEEK_END)
                ends_with_nl = f.read(1) == b"\n"
        with open(path, "a", encoding="utf-8") as f:
            f.write(("" if ends_with_nl else "\n") + line + "\n")
    except (OSError, ValueError):
        return ""
    return line


def held_pull_log_text(row, root="", recover_log="", latest=False):
    """这条 held 租约的拉回日志。缺省是全部：活目录里的原始/再收日志，加调度室 recover.log 里属于它的各段。
    latest=True 只看最近一次拉回尝试：调度室 recover.log 里有这件的段落就取最后一段（带那一次的结果行）；
    没有就取活目录里最新改动的那份日志的末尾几行（driver-recover.log 是追加写的，早先那次失败的输出还在上面，不能整份算）。
    两处都再按尝试标记切一次（_latest_attempt_segment）：fac held-recover 抄的是 driver-recover.log 的 tail -n 20，当次输出不足 20 行时
    上一轮的输出还留在里面，不切就会把上一轮的 rsync 23 或超时算到这一次头上。"""
    job, engine = str(row.get("job") or ""), str(row.get("engine") or "")
    paths = held_pull_log_paths(row, root=root, recover_log=recover_log)
    own = [p for p, shared in paths if not shared and os.path.isfile(p)]
    shared = [p for p, is_shared in paths if is_shared and os.path.isfile(p)]
    if latest:
        for path in shared:
            block = _recover_log_for_job(path, job, engine, latest=True)
            if block:
                return _latest_attempt_segment(block)
        return _latest_attempt_segment(_tail_lines(_read_tail_text(max(own, key=os.path.getmtime)))) if own else ""
    parts = []
    for path in own + shared:
        text = _recover_log_for_job(path, job, engine) if path in shared else _read_tail_text(path)
        if text:
            parts.append(text)
    return "\n".join(parts)


def held_log_has_remote_missing(text):
    return any(mark in (text or "") for mark in HELD_REMOTE_MISSING_MARKS)


def held_log_is_timeout(text):
    """最近一次拉回是不是单纯没返回、连接超时（含驱动退出 124）。是就还谈不上不可恢复，登记照留。"""
    compact = re.sub(r"\s+", " ", (text or "").lower())
    if any(mark in compact for mark in HELD_TIMEOUT_MARKS):
        return True
    return bool(re.search(r"(?:驱动)?退出(?:码)?\s*[:：]?\s*124(?![0-9])", compact))


def held_log_has_rsync23(text):
    """拉回日志里的 rsync 23（写法有“退出 23”“退出码 23”“code 23”“rsync 23”几种）。只按明确命中判，连接超时不算。"""
    compact = re.sub(r"\s+", " ", (text or "").lower())
    if re.search(r"rsync\s*[:：]?\s*23(?![0-9])", compact):
        return True
    return bool(re.search(r"(?:退出码?|exit(?:ed)?(?:\s+with)?(?:\s+code)?|code|rc|status)\s*[:=：]?\s*23(?![0-9])", compact))


def held_unrecoverable(row, root="", recover_log=""):
    """这条 held 租约是不是已经不可恢复、可以自动结案。只读判断，不改任何状态。
    红线：本机工作树路径还在（哪怕只是空目录）一律不自动结案；日志读不出、没明确命中也一律保留。
    两种可结案：①本机工作树没了，且拉回日志明确说远程工作目录也不在/没有头可取，结案释放的是这条保留登记（两头都没东西可收了）；
    ②审查、调研这类只读角色连续两次拉回没成，且只看最近一次拉回尝试的日志段，命中 rsync 23、远程目录缺失或无头可取这类
    不是单纯超时的不可恢复错。
    两种结案都释放那条保留登记；登记没标 idle（工人没确认停干净）的，连它计着的核数、内存一起放掉。"""
    if not isinstance(row, dict) or not row.get("held"):
        return ""
    wt = str(row.get("wt") or "")
    if wt and os.path.lexists(wt):
        return ""
    text = held_pull_log_text(row, root=root, recover_log=recover_log)
    if not text:
        return ""
    remote_missing = held_log_has_remote_missing(text)
    if wt and remote_missing:
        return "无头死租约：本机工作树不存在，拉回日志确认远程工作目录也不在（没有头可取）；结案释放的是这条保留登记"
    role = str(row.get("role") or "")
    try:
        tries = int(row.get("recov_tries") or 0)
    except (TypeError, ValueError):
        tries = 0
    # 只读角色只看最近一次拉回尝试：早先那次错过 rsync 23、最近一次只是连接超时的，仍按可恢复保留
    latest = held_pull_log_text(row, root=root, recover_log=recover_log, latest=True)
    if role in READONLY_HELD_ROLES and tries >= 2 and latest and not held_log_is_timeout(latest):
        if held_log_has_rsync23(latest):
            detail = "rsync 退出 23"
        elif held_log_has_remote_missing(latest):
            detail = "远程工作目录缺失或没有头可取"
        else:
            return ""
        return "只读角色连续不可恢复：{} 第 {} 次拉回仍失败，最近一次日志命中 {}（不是单纯连接超时）；结案释放登记，没标 idle 的连它计着的核数、内存一起放掉".format(role, tries, detail)
    return ""


@contextlib.contextmanager
def lease_lock():
    """占用账唯一一把锁。fcntl/flock 是同一个内核锁；没有 flock 命令的 macOS 也能用。"""
    leases_dir(create=True)
    path = os.path.join(leases_dir(), ".lock")
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        if shutil.which("flock"):
            subprocess.run(["flock", "-x", str(fd)], pass_fds=(fd,), check=True)
        else:
            fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def _f(x, default=0.0):
    try:
        return float(x)
    except (TypeError, ValueError):
        return default


def leases_of_place(place, meta, leases):
    """属于这处场所的占用登记：同名场所，或插件 meta 写了 group 的同组登记（占用核算和活跃件数同一口径）。"""
    name = (place or {}).get("name")
    try:
        g = group_key(place or {}, meta or {})
        return [x for x in (leases or []) if isinstance(x, dict) and (x.get("place") == name or (g and x.get("group") == g))]
    except Exception:
        return []


def active_jobs_of(rows):
    """这处正在跑的活跃任务件数：非 held 保留态、非 idle 的登记；读不了、坏了都降级 0。"""
    try:
        return sum(1 for x in (rows or []) if isinstance(x, dict) and not x.get("held") and not x.get("idle"))
    except Exception:
        return 0


def _seconds_cfg(key, default):
    """机器级秒数设置：环境变量优先，其次本机 <FAC_HOME>/config；绝不读项目 .factory/config。非法/负值/非有限值回退缺省。"""
    raw = _cfg(key)
    if not raw:
        return default
    try:
        v = float(raw)
    except (TypeError, ValueError):
        return default
    if v != v or v == float("inf") or v == float("-inf") or v < 0:
        return default
    return v


def starting_cpu_s():
    """工人活起步全额预留窗（秒）：FAC_STARTING_CPU_S，缺省 90；只认机器级设置。"""
    return _seconds_cfg("FAC_STARTING_CPU_S", STARTING_CPU_S)


def starting_mem_s():
    """工人活内存预留窗（秒）：FAC_STARTING_MEM_S，缺省 60；只认机器级设置。"""
    return _seconds_cfg("FAC_STARTING_MEM_S", STARTING_MEM_S)


def free_detail(facts, leases, now=None):
    """预留口径唯一出处。CPU 取实测占用和预留合计的大者，跑稳的工人活预留打折（STARTING_CPU_S 缺省 90 秒、SETTLED_CPU_SHARE）；内存只扣登记不满 STARTING_MEM_S 缺省 60 秒、还没起来的预留。
    返回 (cpu 空出, mem 空出, 明细)，明细给 plan 写清每一项怎么扣的。"""
    now = time.time() if now is None else now
    start_cpu_s = starting_cpu_s()
    start_mem_s = starting_mem_s()
    total_cpu = _f((facts or {}).get("cpu"), 0.0)
    probe_free_cpu = _f((facts or {}).get("loadfree"), total_cpu)
    measured_used = max(0.0, total_cpu - probe_free_cpu)
    mem_total_free = _f((facts or {}).get("memfree"), 0.0)
    reserved_mem = reserved_cpu = 0.0
    res_by = []
    for row in leases or []:
        if row.get("idle"):
            continue
        rc = _f(row.get("cpu"))
        try:
            age = now - float(row["ts"])
        except (KeyError, TypeError, ValueError):
            age = 0.0   # 没写登记时间的当刚起步，全扣
        if age >= start_cpu_s and row.get("kind") != "build":
            rc *= SETTLED_CPU_SHARE
        reserved_cpu += rc
        if rc:
            res_by.append("{} {:.1f}".format(row.get("job") or "?", rc))
        if age < start_mem_s:
            reserved_mem += _f(row.get("mem"))
    cpu_free = max(0.0, total_cpu - max(measured_used, reserved_cpu))
    mem_free = mem_total_free - reserved_mem
    detail = {"total_cpu": total_cpu, "measured_used": measured_used, "reserved_cpu": reserved_cpu,
              "reserved_by": res_by, "memfree_probe": mem_total_free, "reserved_mem": reserved_mem}
    return round(cpu_free, 2), round(max(0.0, mem_free), 2), detail


def _parse_reserve(raw, total):
    """解析保留阈值：支持绝对值（如 1、2.0、0）或百分比（如 10%）。"""
    s = str(raw or "").strip()
    if not s:
        return 0.0
    try:
        if s.endswith("%"):
            pct = float(s[:-1].strip())
            return max(0.0, total * pct / 100.0)
        return max(0.0, float(s))
    except ValueError:
        return 0.0


def place_reserve(place_type, facts):
    """每台机的安全保留阈值（防打爆主控或打工机 OOM）。
    - 本机默认：1 核 / 2G 内存（总核 <=1.5 或总内存 <4G 的极小机器不强扣，免得派不动）；可用 FAC_LOCAL_RESERVE_CPU/MEM 或 FAC_RESERVE_CPU/MEM 覆盖，设 0 即跑满。
    - 远程打工机默认：10% 核 / 1G 内存（总核 <2 或总内存 <3G 的极小机器不强扣）；可用 FAC_REMOTE_RESERVE_CPU/MEM 或 FAC_RESERVE_CPU/MEM 覆盖。
    """
    total_cpu = _f((facts or {}).get("cpu"), 0.0)
    total_mem = _f((facts or {}).get("memtot"), 0.0)
    is_local = place_type == "local"
    cpu_raw = _cfg("FAC_LOCAL_RESERVE_CPU") if is_local else _cfg("FAC_REMOTE_RESERVE_CPU")
    if cpu_raw is None or cpu_raw == "":
        cpu_raw = _cfg("FAC_RESERVE_CPU")
    mem_raw = _cfg("FAC_LOCAL_RESERVE_MEM") if is_local else _cfg("FAC_REMOTE_RESERVE_MEM")
    if mem_raw is None or mem_raw == "":
        mem_raw = _cfg("FAC_RESERVE_MEM")
    if cpu_raw is not None and cpu_raw != "":
        rcpu = _parse_reserve(cpu_raw, total_cpu)
    else:
        rcpu = (1.0 if total_cpu > 1.5 else 0.0) if is_local else (total_cpu * 0.10 if total_cpu >= 2.0 else 0.0)
    if mem_raw is not None and mem_raw != "":
        rmem = _parse_reserve(mem_raw, total_mem)
    else:
        rmem = (2.0 if total_mem >= 4.0 else 0.0) if is_local else (1.0 if total_mem >= 3.0 else 0.0)
    return round(rcpu, 2), round(rmem, 2)


def free_after_leases(facts, leases, now=None):
    cpu_free, mem_free, _d = free_detail(facts, leases, now)
    return cpu_free, mem_free


def read_project_config(root):
    """项目 .factory/config。只带回项目能写的键（名单在 places.PROJECT_KEYS）：机器级的键这里不认，fac 读这份时也不导出。"""
    out = {}
    p = os.path.join(root, ".factory", "config")
    try:
        with open(p, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if "=" in line and not line.startswith("#"):
                    k, v = line.split("=", 1)
                    if places_mod.project_key(k.strip()):
                        out[k.strip()] = v.strip()
    except OSError:
        pass
    return out


def project_denies(root):
    """项目不许去的场所。支持 FAC_PLACE_DENY=a,b（环境变量优先，其次 .factory/config）和 .factory/places 里 deny <名|类型|*>。"""
    cfg = read_project_config(root)
    out = set(x for x in re.split(r"[,\s]+", os.environ.get("FAC_PLACE_DENY") or cfg.get("FAC_PLACE_DENY", "")) if x)
    p = os.path.join(root, ".factory", "places")
    try:
        with open(p, encoding="utf-8") as f:
            for line in f:
                parts = line.split()
                if len(parts) >= 2 and parts[0] in ("deny", "不许"):
                    out.add(parts[1])
    except OSError:
        pass
    return out


GARDEN_LOCAL_NOTE = "园丁任务读本机台账，豁免项目本机排除"


def head_lines(brief):
    """任务书开头的头部行（第一条空行、标题以前，至多 80 行）：和泵读头部的范围一致。读不到、不是 UTF-8 的返回空表。"""
    try:
        with open(brief, encoding="utf-8") as f:
            text = f.read()
    except (OSError, UnicodeDecodeError):
        return []
    out = []
    for i, line in enumerate(text.splitlines(), 1):
        if i > 80 or not line.strip() or line.lstrip().startswith("#"):
            break
        out.append(line)
    return out


def garden_local_task(brief):
    """任务书头部同时写了 类型：园丁 且显式指定本机（场所：local 或 场所：本机）才算：读不到、行写歪、缺一样都不算豁免。"""
    typ = ""
    place = ""
    for line in head_lines(brief):
        m = re.match(r"^类型：[ \t]*(\S.*)$", line)
        if m and not typ:
            typ = re.split(r"[\s。，,；;（(]", m.group(1).strip())[0]
            continue
        m = re.match(r"^场所：[ \t]*(\S.*)$", line)
        if m and not place:
            place = m.group(1).strip()
    return typ == "园丁" and (place == "本机" or place.lower() == "local")


def project_tools(root):
    """项目登记的构建工具：.factory/build-tools 空白分隔，或 .factory/config 的 FAC_BUILD_TOOLS。"""
    cfg = read_project_config(root)
    text = cfg.get("FAC_BUILD_TOOLS", "")
    p = os.path.join(root, ".factory", "build-tools")
    try:
        with open(p, encoding="utf-8") as f:
            text += " " + f.read()
    except OSError:
        pass
    tools = [x for x in re.split(r"[,\s]+", text) if x]
    if tools:
        return tools
    # 没登记就按项目里的构建文件认：package.json 要 node，Maven/Gradle 要 java，Dockerfile 要 docker。
    # 这一步只筛“已经有”的工具；规则表里标了“可装”的那股第 4 步才用。
    guesses = []
    if os.path.exists(os.path.join(root, "package.json")):
        guesses.append("node")
    if os.path.exists(os.path.join(root, "pom.xml")) or os.path.exists(os.path.join(root, "build.gradle")) or os.path.exists(os.path.join(root, "build.gradle.kts")):
        guesses.append("java")
    if os.path.exists(os.path.join(root, "Dockerfile")):
        guesses.append("docker")
    if os.path.exists(os.path.join(root, "pyproject.toml")) or os.path.exists(os.path.join(root, "requirements.txt")):
        guesses.append("python")
    return guesses


# ── 项目 origin 在哪、要不要 GitHub 中转：判断只在这一处，relay.sh 也问这里 ──
RELAY_OUT = "那边拉不到这个项目的代码；要用得开 GitHub 中转（先问用户）"


def origin_url(root):
    """项目 origin 的地址（git remote get-url origin，只读本地配置，不联网）；没有 origin 返回空串。"""
    try:
        r = subprocess.run(["git", "-C", root, "remote", "get-url", "origin"], capture_output=True, text=True, timeout=10, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return r.stdout.strip() if r.returncode == 0 else ""


def origin_kind(url):
    """origin 在哪，三种：github（主机名是 github.com）、local（本地路径，含 file:// 和 Windows 盘符路径）、
    other（别的代码平台，或者根本没有 origin）。地址里带的用户名、口令不影响判断。"""
    u = (url or "").strip()
    if not u:
        return "other"
    if re.match(r"^[A-Za-z]:[\\/]", u):
        return "local"
    m = re.match(r"^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#]*)", u)
    if m:
        if m.group(1).lower() == "file":
            return "local"
        host = m.group(2).rsplit("@", 1)[-1]
    elif "://" not in u and ":" in u.split("/", 1)[0]:   # scp 的写法：git@主机:路径
        host = u.split(":", 1)[0].rsplit("@", 1)[-1]
    else:
        return "local"
    host = host.lower().rstrip(".")
    if host.startswith("["):   # [IPv6 地址]:端口
        return "github" if host[1:].split("]", 1)[0] == "github.com" else "other"
    name, port = (host.rsplit(":", 1) + [""])[:2]   # 没带 :端口 的，端口是空
    if name == "ssh.github.com":   # GitHub 官方的 ssh over https 端口写法：ssh://git@ssh.github.com:443/o/r
        return "github" if port in ("", "443") else "other"
    return "github" if name == "github.com" else "other"


def github_slug(url):
    """GitHub 地址里的 owner/repo（https://github.com/o/r.git、git@github.com:o/r、ssh.github.com:443、带端口和用户名的都认）；不是 github.com 上的仓库返回空串。"""
    if origin_kind(url) != "github":
        return ""
    u = url.strip()
    m = re.match(r"^[A-Za-z][A-Za-z0-9+.-]*://[^/]+/([^?#]*)", u)
    path = (m.group(1) if m else u.split(":", 1)[1]).strip("/")
    path = path[:-4] if path.endswith(".git") else path
    parts = path.split("/")
    return path if len(parts) == 2 and all(re.fullmatch(r"[A-Za-z0-9_.-]+", x) for x in parts) else ""


ISSUE_MD_LINK_RE = re.compile(r"\[([^\]]*)\]\(([^)\s]+)[^)]*\)")
ISSUE_URL_RE = re.compile(r"(?i)https?://(?:www\.)?github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/issues/(\d+)")
ANY_ISSUE_URL_RE = re.compile(r"(?i)https?://[^\s<>()\[\]\"'`]+/issues/(\d+)")
ISSUE_WORD_RE = re.compile(r"(?i)(?<![A-Za-z0-9_])issue\s*#?\s*(\d+)")
REPO_HASH_RE = re.compile(r"([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)#(\d+)")
HASH_ISSUE_RE = re.compile(r"#(\d+)")


def brief_issue_numbers(text, root="", open_numbers=None, require_open=True):
    """从任务书里认本仓库的 issue 编号（一行一个整数，升序去重）。别的仓库名/别的仓库 issue 网址/紧挨着前面有“上游”的不算。
    issue #N、issue N（以及指向本仓库的 issue 网址）一定算；别的 #N（含 owner/repo#N）只有 gh 可用（require_open）且 N 是本仓库打开的 issue 才算。
    认不出的 URL 或别的仓库的链接整段不算，连带里面的 [issue #N](网址) 也不按文字算。"""
    text = text or ""
    slug = ""
    if root:
        slug = github_slug(origin_url(root)).lower()
    if not slug:
        env_slug = (os.environ.get("FAC_ISSUE_REPO") or "").strip().lower()
        if re.fullmatch(r"[a-z0-9_.-]+/[a-z0-9_.-]+", env_slug):
            slug = env_slug

    def norm(x):
        x = (x or "").lower()
        return x[:-4] if x.endswith(".git") else x

    def own(x):
        return bool(slug) and norm(x) == norm(slug)

    open_set = set(str(int(x)) for x in (open_numbers or []) if str(x).strip().isdigit())
    hidden = [False] * len(text)

    def hide(a, b):
        for i in range(max(0, a), min(len(text), b)):
            hidden[i] = True

    def covered(a, b):
        return any(hidden[i] for i in range(max(0, a), min(len(text), b)))

    found = set()

    # Markdown 链接：指向 issue 网址的整段按网址算；别的仓库链接把链接文字也遮掉，免得 [issue #2](外仓网址) 按文字算
    for m in ISSUE_MD_LINK_RE.finditer(text):
        url = m.group(2).strip("<>")
        g = ISSUE_URL_RE.search(url)
        g2 = ANY_ISSUE_URL_RE.search(url)
        if not g and not g2:
            continue
        if g:
            if own(g.group(1) + "/" + g.group(2)):
                found.add(str(int(g.group(3))))
        hide(m.start(), m.end())

    # 裸的 issue 网址
    for m in ANY_ISSUE_URL_RE.finditer(text):
        if covered(m.start(), m.end()):
            continue
        g = ISSUE_URL_RE.search(m.group(0))
        if g and own(g.group(1) + "/" + g.group(2)):
            found.add(str(int(g.group(3))))
        hide(m.start(), m.end())

    # issue #N / issue N：紧挨着前面是“上游”、或点了别的仓库名的，不算
    for m in ISSUE_WORD_RE.finditer(text):
        if covered(m.start(), m.end()):
            continue
        hide(m.start(), m.end())
        before = text[max(0, m.start() - 80):m.start()]
        if re.search(r"上游[的\s：:，,]*$", before):
            continue
        rm = re.search(r"([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)\s*$", before)
        if rm and not own(rm.group(1)):
            continue
        found.add(str(int(m.group(1))))

    # 别的仓库名加 #N：别的仓库不算；本仓库的照旧按 gh 打开清单核
    for m in REPO_HASH_RE.finditer(text):
        if covered(m.start(), m.end()):
            continue
        hide(m.start(), m.end())
        if not own(m.group(1)):
            continue
        if not require_open or str(int(m.group(2))) in open_set:
            found.add(str(int(m.group(2))))

    # 光杆 #N：紧挨着前面有“上游”或连着仓库名的（别的仓库名#N）不算；其余按 gh 打开清单核
    for m in HASH_ISSUE_RE.finditer(text):
        if covered(m.start(), m.end()):
            continue
        start = m.start()
        if start > 0:
            prev = text[start - 1]
            if prev.isalnum() or prev in "_./:-":
                continue
        before = text[max(0, start - 40):start]
        if re.search(r"上游[的\s：:，,]*$", before):
            continue
        n = str(int(m.group(1)))
        if require_open and n not in open_set:
            continue
        found.add(n)

    return sorted(found, key=lambda x: int(x))


def relay_prefix(root, name):
    """中转仓里这个项目的分支前缀：<清洗过的项目名>-<项目根真实路径的短散列>。名字只留字母数字点横线下划线（开头的点和横线去掉，当不了分支名的用 proj-散列）；
    散列不管清洗前后变没变都加——两个项目清洗以后撞成同一个名字也不会互相覆盖、取错、删错。"""
    base = (name or "").rstrip("/")
    n = re.sub(r"[^A-Za-z0-9._-]", "", os.path.basename(base)).lstrip(".-")
    if not n or n.endswith(".lock"):
        n = "proj-" + hashlib.sha1(os.path.basename(base).encode("utf-8")).hexdigest()[:8]
    return n + "-" + hashlib.sha1(os.path.realpath(root).encode("utf-8")).hexdigest()[:8]


def relay_needed(meta, ctx):
    """这处是“那边自己去 origin 拉代码”的场所（插件 meta 写 needs_origin=yes），而这个项目的 origin 它拉不到：
    不在 github.com 上、也不是本地路径（那边没有公司代码平台的凭据）。这种场所要有 GitHub 中转的有效授权才放。"""
    return meta.get("needs_origin") == "yes" and ctx.get("origin_kind", "other") == "other"


UI_LABEL = "界面验收"   # 规则表里的标签：有能跑的 Chrome，或是带桌面的 macOS
UI_OFF = "无界面"       # 任务书“需要：”行里写它：这件验收不在网页上点
UI_WORDS = (UI_LABEL, UI_OFF)
IMG_LABEL = "生图"         # 任务书“需要：”行里写它：工人要能用沙箱外的生图转发（不是构建工具）
UI_ON_WHY = "任务书写了 " + UI_LABEL
UI_CFG = "FAC_UI"         # 被验项目 .factory/config：FAC_UI=yes 要界面验收，FAC_UI=no/off/false/0 不要（纯命令行项目写一次就好）
UI_OFF_VALUES = ("no", "off", "false", "0")   # FAC_UI 写成这些都说“无界面”（大小写不敏感）
UI_ON_VALUES = ("yes", "on", "true", "1")      # FAC_UI 写成这些都要界面验收（大小写不敏感）
UI_ASK = "验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一；项目 .factory/config 写了 FAC_UI=yes 或 no 的可以不写（任务书写了以任务书为准）"
UI_FIX = "；这件验收确实不用点网页：单件的在任务书写“需要：无界面”，纯命令行项目在 .factory/config 写 FAC_UI=no"
# 需要行：行首的空白（含全角空格）去掉再认，只认行首，正文转述不算；词到句号为止
NEED_RE = re.compile(r"^[\s\u200b\ufeff]*需要：([^。\n]*)")
# 看着像需要行、写法却不认的（半角冒号、前面带列表符号或加粗或反引号、没冒号直接跟英文工具名）：不许静默，派工时提示
NEED_LIKE_RE = re.compile(r"^[\s\u200b\ufeff]*(?:(?:[-*+•`|>]|\d{1,2}[.)])\s*)*需要(?:[*`]*\s*[:：]|[ \t]+[A-Za-z])")


def need_lines(brief):
    """任务书所有“需要：”行的词（多行合并，一行一个都不丢）和认不出的行。返回 (词或 None, 提示的列表)；
    没有“需要：”行时词是 None（和有一行、没写词分开）。读不到任务书两样都是空。"""
    try:
        with open(brief, encoding="utf-8") as f:
            lines = f.read().split("\n")
    except OSError:
        return None, []
    words, unknown = None, []
    for n, line in enumerate(lines, 1):
        m = NEED_RE.match(line)
        if m:
            words = (words or []) + [x for x in re.split(r"[,，、;；\s]+", m.group(1).strip()) if x and x not in ("无", "没有", "none")]   # “需要：无”就是不要工具，不是一种叫“无”的工具
        elif NEED_LIKE_RE.match(line):
            unknown.append("任务书第 {} 行这行没认出来（没生效）：{}。需要：写在行首（前面可以有空白），冒号用全角的“：”，词用空格分开".format(n, line.strip().rstrip("。")))
    return words, unknown


def need_line(brief):
    """任务书所有“需要：”行合并起来的词。没有这一行返回 None。"""
    return need_lines(brief)[0]


def _split_tool_names(text):
    return [x for x in re.split(r"[,\s]+", text or "") if x]


def registered_tool_names(root=None):
    """显式登记过的构建工具名（不是按构建文件猜的）：项目 .factory/build-tools、项目 .factory/config 的 FAC_BUILD_TOOLS、
    本机 ~/.config/factory/config 的 FAC_BUILD_TOOLS（也读环境里的，fac 会把配置导进去）。"""
    names = []

    def add(text):
        for x in _split_tool_names(text):
            if x not in names:
                names.append(x)

    add(os.environ.get("FAC_BUILD_TOOLS", ""))
    if root:
        add(read_project_config(root).get("FAC_BUILD_TOOLS", ""))
        try:
            with open(os.path.join(root, ".factory", "build-tools"), encoding="utf-8") as f:
                add(f.read())
        except OSError:
            pass
    try:
        with open(os.path.join(CFG, "config"), encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("FAC_BUILD_TOOLS="):
                    add(line.split("=", 1)[1].split("#", 1)[0])
    except OSError:
        pass
    return names


def known_need_words(root=None):
    """“需要：”认得的词：直接从现有的工具名单（TOOLS 的标签名和事实键）、界面二选一和生图取的，外加显式登记过的工具名。"""
    words = []
    for t in places_mod.TOOLS:
        for w in (t[1], t[0]):
            if w and w not in words:
                words.append(w)
    for w in UI_WORDS + (IMG_LABEL,) + tuple(registered_tool_names(root)):
        if w and w not in words:
            words.append(w)
    return words


def need_suggestion(word, known):
    """最像的认得词；浏览器这类明显指界面验收的给界面验收。"""
    low = word.lower()
    if any(x in low for x in ("浏览", "网页", "前端", "browser", "chrome")) and UI_LABEL in known:
        return UI_LABEL
    import difflib
    tools = [x for x in known if x not in UI_WORDS] or list(known)
    hits = difflib.get_close_matches(word, tools, n=1, cutoff=0.45) or difflib.get_close_matches(word, list(known), n=1, cutoff=0.6)
    return hits[0] if hits else ""


def need_word_message(word, known, suggestion):
    if suggestion:
        tip = "最像的是：{}".format(suggestion)
        if suggestion == UI_LABEL:
            tip += "（要在网页上点就写“界面验收”；不用就删掉这个词，不用写）"
        else:
            tip += "（要用就写“{}”；不用就删掉这个词，不用写）".format(suggestion)
    else:
        tip = "最像的：没有（不用就删掉这个词，不用写）"
    return "“需要：”里的“{}”不认识。{}。认得的词：{}".format(word, tip, "、".join(known))


def need_errors(brief, root=None):
    """任务书“需要：”行里不认识的词（不在工具名单、界面二选一里，也没在配置里显式登记过）。每个词一条说明。"""
    words = need_line(brief) or []
    known = known_need_words(root)
    out, seen = [], set()
    for w in words:
        if w in known or w in seen:
            continue
        seen.add(w)
        out.append(need_word_message(w, known, need_suggestion(w, known)))
    return out


# ── 任务书点名的材料：工作树外的路径、提交、分支。派之前核读不读得到（本机派以前核，远程在驱动的 prepare 里核），fac plan 说得出 ──
MAT_RC = 77   # fac run 的退出码：材料读不到，没派（70、73–76、124 另有主，见 scripts/fac run 的注释）
MAT_MARK = "FACMAT1"   # 启动脚本的 --probe 跑材料核对时打的标记行
MAT_FIX = "拷进工作树的 _ref/ 再派；改任务书；确要派写 FAC_NO_MATERIAL_CHECK=理由"
MAT_REMOTE_WHY = "任务书点名的 {ps}在工作树外，远程读不到：拷进工作树（_ref/）提交上去，或只在本机派"
MAT_READ_WHY = "材料读不到：{items}"
MAT_PROBE_FAIL = "{e} 的 --probe 没跑起来（退出 {rc}）：材料读没读到不知道，按读不到算"
MAT_NO_PROBE = "{e} 没实现 --probe，沙箱里能不能读到没核"
MAT_SKIP_WHY = "任务书点名的 {what}远程克隆里没有（prepare 核的，材料的事，不冷却）"
MAT_EMPTY = {"paths": [], "commits": [], "branches": []}
MAT_RO_STATE = ("CLAUDE_CONFIG_DIR", "CODEX_HOME", "XDG_CONFIG_HOME", "FAC_HOME")   # 工人登录态、机器登记挪到别处时写的变量（没写就在家目录下点开头的目录里）
# 路径从哪儿起头：家目录、临时目录（macOS 的在 /private/…、/var/folders/…）、常见的数据盘（光杆的 /tmp、~/ 不算：说的是一类地方，不是一份材料）
MAT_HEAD = r"(?:~/|/home/|/Users/|/root/|/tmp/|/private/|/var/folders/|/var/tmp/|/data/|/mnt/|/media/|/srv/|/opt/|/Volumes/)"
MAT_HEAD_RE = re.compile(MAT_HEAD)
# 中文标点：引号、破折号、省略号、句读、括号。引号里的路径到它为止，空格和中英文括号不断
MAT_CJK = r"\u2010-\u2027\u3000-\u303f\uff00-\uffef"
MAT_CJK_RE = re.compile("[" + MAT_CJK + "]")
# 裸写的路径到这儿为止：空白、中文标点、反引号、引号、中英文括号、<> | *（这几个字符在引号里不断）；前面紧挨着路径字符的不算（/var/home/u 里的 /home/u）
MAT_BARE_RE = re.compile(r"(?<![A-Za-z0-9_./\\~\-])" + MAT_HEAD + r"[^\s" + MAT_CJK + r"`\"'()\[\]{}<>|*]+")
MAT_QUOTES = {"`": "`", '"': '"', "'": "'", "\u201c": "\u201d", "\u2018": "\u2019"}   # 开引号 → 闭引号
# 前面紧挨着这些话的路径是要躲开的，不是材料（“不读 /x/y（线上实例，有凭据）”）
MAT_SKIP_BEFORE = ("不读", "不要读", "别读", "不许读", "不用读", "不看", "不要看", "别碰", "不碰", "不要碰", "不进", "不删", "不要删")
MAT_SKIP_TAIL = re.compile(r"[\s:：，,、" + "".join(MAT_QUOTES) + r"]+$")   # “不读”和路径之间的空白、标点、引号都去掉再比（“不读 `/x/y`”和裸写的一样躲开）
MAT_HEX_RE = re.compile(r"(?<![0-9A-Za-z])[0-9a-fA-F]{7,40}(?![0-9A-Za-z])")   # 像提交号的词：前后不紧挨字母数字（提交3c1319c，也认）
MAT_WORD_RE = re.compile(r"[A-Za-z0-9._/\-]+")   # 分支名由这些字符组成
# 控制字符（换行、制表、退格这些）和两种行分隔符：文件名里带了，一行一个的 FAC_RO_PATHS 写不下（带换行的会被截成两条），日志、tsv 也给截坏——当读不到
MAT_CTRL = re.compile("[\x00-\x1f\x7f-\x9f\u2028\u2029]")


def _git(root, args, inp=None):
    """在项目主检出里跑一条只读的 git，返回标准输出；跑不起来、不是仓库、出错都返回 None。"""
    cmd = ["git", "-C", root] + list(args)
    try:
        if inp is None:
            p = subprocess.run(cmd, capture_output=True, text=True, timeout=20, stdin=subprocess.DEVNULL)
        else:
            p = subprocess.run(cmd, capture_output=True, text=True, timeout=20, input=inp)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return p.stdout if p.returncode == 0 else None


def _cfg(key):
    """本机 ~/.config/factory/config 里的一个值：环境里有了用环境的（fac 已经读过这份、导出了），没有自己读一遍（直接调 placing.py 的时候）。"""
    v = (os.environ.get(key) or "").strip()
    if v:
        return v
    try:
        with open(os.path.join(CFG, "config"), encoding="utf-8") as f:
            for line in f:
                k, sep, val = line.rstrip("\n").partition("=")
                if sep and k.strip() == key:
                    return val.strip()
    except OSError:
        pass
    return ""


def _in(p, d):
    """p 在 d 里面（含相等）。"""
    return p == d or p.startswith(d.rstrip(os.sep) + os.sep)


def ro_home():
    """家目录的真路径（realpath、软链接解开以后的）：家目录本身是软链接的机器上，判断两头都要用解开以后的。"""
    return os.path.realpath(os.path.expanduser("~"))


def ro_never(p, home=None):
    """一律不挂的路径，返回是哪一样，不是返回空串。p 要先解开成真路径。白名单怎么写都不管用（box/devin 里另有一份，两处都能单独挡住）：
    /；家目录本身和它的上级（挂了就连家目录一起挂进去）；家目录里紧挨家目录那一级点开头的目录和文件（~/.config、~/.ssh、各家的登录态、.netrc 都在里面）；
    /etc/ssh；登录态、机器登记挪到别处时写的变量（MAT_RO_STATE）指到的目录"""
    home = home or ro_home()
    if p == os.sep:
        return "/"
    if _in(home, p):
        return "家目录"
    if _in(p, home) and os.path.relpath(p, home).split(os.sep)[0].startswith("."):
        return "家目录下点开头的目录"
    states = [os.path.realpath(os.environ[k]) for k in MAT_RO_STATE if os.path.isabs(os.environ.get(k) or "")]
    if _in(p, "/etc/ssh"):
        return "ssh 目录"
    if any(_in(p, d) for d in states):
        return "工人登录态"
    return ""


def ro_allow(root, home=None):
    """只读挂载的白名单（都是真路径，软链接解开以后的目录），只有两处来，任务书写不进来：
    ① 缺省一类：本项目 _tmp/factory/ 下面的某个具体任务目录（不含 _tmp/factory 本身，ro_verdict 里要求比它深一级）；
    ② 本机 ~/.config/factory/config 的 FAC_RO_ALLOW（冒号分隔的绝对路径；环境里给了用环境的）。一律不挂的条目不收。"""
    home = home or ro_home()
    fac = os.path.join(os.path.realpath(root), "_tmp", "factory")
    out = [fac]   # 照字面拼：_tmp 或 _tmp/factory 自己是软链接（指到家目录就等于整个家目录都放了），真路径不在它下面，一条也不挂
    for x in _cfg("FAC_RO_ALLOW").split(":"):
        if x.startswith("/") and not ro_never(os.path.realpath(x), home):
            out.append(os.path.realpath(x))
    return out


def ro_verdict(full, real, home, allow):
    """这条路径只读挂不挂，只有这一处判，返回 (挂不挂, 为什么)：mount 挂；allow 白名单里（本机没有就只是没得挂）；never 一律不挂；outside 白名单外，不挂。
    full 是任务书里写的（~ 展开过），real 是它的真路径（realpath、软链接解开以后的）。先看一律不挂的——两个样子有一个踩上就不挂；再看真路径在不在白名单里，软链接指出去的不算。"""
    for p in (full, real):
        why = ro_never(p, home)
        if why:
            return "never", why
    fac = allow[0]
    if real != fac and _in(real, fac):   # _tmp/factory/<活名>/…：紧挨着的那一级得是个在的目录（才是任务目录；直接搁在 _tmp/factory 下面的文件不算）
        first = os.path.relpath(real, fac).split(os.sep)[0]
        return ("mount", "") if os.path.isdir(os.path.join(fac, first)) else ("outside", "白名单外")
    if any(_in(real, d) for d in allow[1:]):
        return "mount", ""
    return "outside", "白名单外"


def mat_path_info(full, home, allow):
    """一条工作树外的路径：本机有没有、只读挂不挂（ro_verdict）。path 是展开过 ~ 的，核对、试读、挂载都用它；real 是真路径（realpath），挂载挂它。"""
    real = os.path.realpath(full)
    ro, why = ro_verdict(full, real, home, allow)
    exists = os.path.exists(full)
    if ro == "mount" and not exists:
        ro = "allow"
    return {"path": full, "real": real, "exists": exists, "ro": ro, "why": why}


def mat_paths(line):
    """任务书一行里像路径的词：(写在任务书里的样子, 它前面的文字)。只有这一处认。
    反引号、引号里整段是一条，原样取：闭引号找到了，到闭引号为止（可带空格、中文标点；两头的空白不算）；闭引号没找到的不算引号里，照裸写的到中文标点为止（跨行的见 mat_cross）。
    引号里不是整条路径的（句子里带的引号）也照裸写的找：遇空白、中英文括号和标点结束。引号里那条词前面的话留在第二项里（“不读 `/x/y`”和裸写的一样躲开）。"""
    out = []
    i, stop, n = 0, len(line), len(line)
    while i < n:
        if i == stop:   # 闭引号：跳过它接着往下
            i, stop = i + 1, n
            continue
        c = line[i]
        if c in MAT_QUOTES:
            j = line.find(MAT_QUOTES[c], i + 1, stop)
            shut = j >= 0   # 闭引号找到了
            j = stop if j < 0 else j
            k = i + 1
            while k < j and line[k] in " \t":
                k += 1
            if k < j and MAT_HEAD_RE.match(line, k):
                hit = MAT_CJK_RE.search(line, k, j)
                e = j if shut or hit is None else hit.start()
                out.append((line[k:e].rstrip(), line[:k]))
                i, stop = e, j   # 引号里中文标点后面的照裸写的找，找到闭引号为止
                continue
            i += 1
            continue
        m = MAT_BARE_RE.match(line, i)
        if m:
            e = min(m.end(), stop)
            out.append((line[i:e], line[:i]))
            i = e
            continue
        i += 1
    return out


def mat_cross(text):
    """引号里的路径跨了行（开引号在这行、闭引号在后面几行）：整段原样算一条，里面的换行是文件名的一部分。按行扫的那遍（mat_paths）到行尾就断了，
    会把它认成一个短的、别的路径，所以先在这儿找出来。返回 (这种段 [(整段, 开引号前面的文字)], {行号: [这一行从哪一列起扫, 扫到哪一列止]}；跨在引号里的行不扫)"""
    lines, starts, off, out, cut = text.split("\n"), [], 0, [], {}
    for l in lines:
        starts.append(off)
        off += len(l) + 1
    for o, c in MAT_QUOTES.items():
        for m in re.finditer(re.escape(o) + "([^" + re.escape(c) + "]*)" + re.escape(c), text):
            k = m.start(1)
            while k < m.end(1) and text[k] in " \t":
                k += 1
            if "\n" not in m.group(1) or not MAT_HEAD_RE.match(text, k):
                continue
            a = max(n for n, s in enumerate(starts) if s <= m.start())   # 开引号所在的行
            b = max(n for n, s in enumerate(starts) if s <= m.end() - 1)   # 闭引号所在的行
            out.append((text[k:m.end(1)].rstrip(), lines[a][:m.start() - starts[a]]))
            for n in range(a + 1, b):
                cut[n] = [len(lines[n]), len(lines[n])]   # 整行都在引号里
            cut[a] = [0, min(cut.get(a, [0, len(lines[a])])[1], m.start() - starts[a])]
            cut[b] = [max(cut.get(b, [0, 0])[0], m.end() - starts[b]), len(lines[b])]
    return out, cut


def mat_ctrl(tok):
    """路径里带控制字符的，返回是哪一种，没有返回空串。"""
    if not MAT_CTRL.search(tok):
        return ""
    return "名字里带换行" if "\n" in tok else "名字里带控制字符"


def mat_show(p):
    """路径写给人看的样子：控制字符写成反斜杠转义（原样打出来，一行一个的日志、tsv 就断了）"""
    return "".join("\\n" if ch == "\n" else "\\r" if ch == "\r" else "\\t" if ch == "\t" else "\\x%02x" % ord(ch) if MAT_CTRL.match(ch) else ch
                   for ch in p)


def mat_path_say(p):
    """fac plan 的“材料：”一行里，每条路径后面括号里的话：挂不挂、本机有没有。"""
    if p.get("ro") == "bad":
        return "（" + p["why"] + "：不挂，当读不到）"
    if not p["exists"]:
        return "（本机也没有）" if p["ro"] == "allow" else "（本机也没有，不挂）"
    return {"mount": "（只读挂进沙箱）", "allow": "（白名单里）",
            "never": "（一律不挂：" + p["why"] + "；沙箱里读得到才派）"}.get(p["ro"], "（白名单外，不挂；沙箱里读得到才派）")


# 材料要明写才算：行首（可带列表记号）“材料：”起一段，到空行、标题、下一个“某某：”行为止。正文里顺带提到的路径、提交、分支不算——复审任务书引上一轮的例子、
# 写“绝不碰 ~/.config/…”、写还没生成的输出路径都是平常事，猜着拦会把这些活全拦下，还会让它们去不了远程（2026-12-15 审查 g1r3 拿真任务书试出来的）
# 冒号全角半角都认，小标题加粗也认。“- 参考资料：<路径>”这种带小标题的列表项：材料那行自己不是列表项时，它是材料里的一条；自己也是列表项时，它是并列的下一项，到此为止
MAT_LINE = re.compile(r"^[ \t]*([-*][ \t]+)?(?:\*\*)?材料(?:\*\*)?[：:]")
MAT_STOP = re.compile(r"^(?:[ \t]*$|[ \t]*#|[ \t]*```|[ \t]*(?:\*\*)?[\u4e00-\u9fff]{1,8}(?:\*\*)?[：:])")
MAT_ITEM = re.compile(r"^[ \t]*[-*][ \t]+(?:\*\*)?[\u4e00-\u9fff]{1,8}(?:\*\*)?[：:]")


def mat_split(text):
    """(明写成材料的那几段, 其余的文字)：行数都不变，不归自己的行留空。"""
    hard, rest, on, item = [], [], False, False
    for line in text.lstrip("\ufeff").split("\n"):
        m = MAT_LINE.match(line)
        if m:
            on, item = True, bool(m.group(1))
        elif on and (MAT_STOP.match(line) or (item and MAT_ITEM.match(line))):
            on = False
        hard.append(line if on else "")
        rest.append("" if on else line)
    return "\n".join(hard), "\n".join(rest)


def mat_hint(root, job, brief, wt=""):
    """正文里顺带提到、本机真有的工作树外路径：工人多半看不到。只提醒，不拦、不影响放哪。返回一行话，没有就是空串。"""
    try:
        with open(brief, encoding="utf-8") as f:
            rest = mat_split(f.read())[1]
    except OSError:
        return ""
    inside = [os.path.normpath(x) for x in (wt, root, os.path.expanduser("~/.config/factory")) if x]
    out = []
    for line in rest.split("\n"):
        for tok, before in mat_paths(line):
            p = os.path.normpath(os.path.expanduser(re.sub(r":\d+(-\d+)?$", "", tok).rstrip(".,;:!?'")))
            if "$" in tok or mat_ctrl(tok) or p in out or any(_in(p, i) for i in inside) or any(MAT_SKIP_TAIL.sub("", before).endswith(w) for w in MAT_SKIP_BEFORE):
                continue
            if os.path.isfile(p):
                out.append(p)
    if not out:
        return ""
    return "提醒：任务书提到工作树外的 " + "、".join(out[:3]) + ("等 {} 个文件".format(len(out)) if len(out) > 3 else "") + "，工人多半看不到。要它读的，单起一行“材料：<路径>”，派前会试读；或拷进工作树的 _ref/"


def brief_materials(root, job, brief, wt=""):
    """任务书点名的材料（“材料：”那几段，见 mat_split），只有这一处认。返回 {"paths": [{"path", "real", "exists", "ro", "why"}], "commits": [{"name", "sha"}], "branches": [{"name", "ref", "sha"}]}。
    (a) 路径：~、/home、/Users、/tmp 开头的（怎么断词见 mat_paths：引号里原样取；~ 当场展开，核对、试读、挂载是同一条）；本活工作树里（wt）、本活自己的 _tmp/factory/<活名>/ 里的不算外部。
        每条带只读挂不挂（ro_verdict）：缺省只挂本项目 _tmp/factory/<活名>/… 里的，别的要在本机 config 的 FAC_RO_ALLOW 里；一律不挂的（家目录、/、~/.config、登录态、ssh）白名单怎么写都不挂；
        名字里带换行、控制字符的 ro=bad：一行一个的只读清单写不下，不核、不挂，mat_local 当读不到。
    (b) 提交：7–40 位十六进制、本机仓库 git cat-file -e <X>^{commit} 认得的；认不得的当普通文字，不拦（issue 号、颜色值不误拦）。
    (c) 分支：本机 refs/heads 或 refs/remotes 认得的名字（含 origin/beta 这种写法），带当时的提交号（远程推成 fac/mat-<提交号>，用它核）。
    设了 FAC_NO_MATERIAL_CHECK（确要派）一样都不认：不核、远程也不出局，理由由 fac run 记进 bypass.tsv。"""
    try:
        with open(brief, encoding="utf-8") as f:
            text = mat_split(f.read())[0]
    except OSError:
        return {"paths": [], "commits": [], "branches": []}
    if os.environ.get("FAC_NO_MATERIAL_CHECK"):
        return {"paths": [], "commits": [], "branches": []}
    # 本活的工作树：fac run 给了 wt 就只算它；fac plan 不知道是哪个，项目登记的工作树（主检出、_tmp/wt-*）里的都算在里面
    wtlist = _git(root, ["worktree", "list", "--porcelain"]) or "" if not wt else ""
    inside = [os.path.normpath(x) for x in ([wt] if wt else [l[len("worktree "):] for l in wtlist.split("\n") if l.startswith("worktree ")])
               + [os.path.join(root, "_tmp", "factory", job)] if x]
    home, allow = ro_home(), ro_allow(root)
    paths, seen = [], []
    cross, cut = mat_cross(text)

    def add(tok, before):
        if "$" in tok or any(MAT_SKIP_TAIL.sub("", before).endswith(w) for w in MAT_SKIP_BEFORE):
            return   # 带变量的到哪儿才知道；前面紧挨着“不读”“别碰”的是要躲开的
        bad = mat_ctrl(tok)
        p = tok if bad else re.sub(r":\d+(-\d+)?$", "", tok).rstrip(".,;:!?'" + "。")   # 文件:行 的行号、结尾的标点
        full = os.path.normpath(os.path.expanduser(p))
        if full in seen or any(_in(full, i) for i in inside):
            return
        seen.append(full)
        if bad:   # 名字里带换行、控制字符的：一行一个的只读清单写不下。不核、不挂（ro 不是 mount），mat_local 当读不到
            full = mat_show(full)
            paths.append({"path": full, "real": full, "exists": False, "ro": "bad", "why": bad})
            return
        paths.append(mat_path_info(full, home, allow))

    for n, line in enumerate(text.split("\n")):
        a, e = cut.get(n, [0, len(line)])
        for tok, before in mat_paths(line[a:e]):
            add(tok, line[:a] + before)
    for tok, before in cross:
        add(tok, before)
    words = MAT_WORD_RE.findall(text)
    commits, branches = [], []
    if MAT_HEX_RE.search(text) or words:
        refs = (_git(root, ["for-each-ref", "--format=%(refname) %(objectname)", "refs/heads", "refs/remotes"]) or "").split("\n")
        names, shas = {}, {}
        for r in refs:
            parts = r.strip().split()
            if parts:
                for n in dict.fromkeys((re.sub(r"^refs/(heads|remotes)/", "", parts[0]), parts[0])):
                    names.setdefault(n, parts[0])
                shas[parts[0]] = parts[1] if len(parts) > 1 else ""
        hexes = list(dict.fromkeys(MAT_HEX_RE.findall(text)))
        out = _git(root, ["cat-file", "--batch-check"], inp="".join(x + "^{commit}\n" for x in hexes)) if hexes else None
        rows = (out or "").split("\n")
        for i, x in enumerate(hexes):
            if i < len(rows) and re.fullmatch(r"[0-9a-f]{40} commit( [0-9]+)?", rows[i].strip()):
                commits.append({"name": x, "sha": rows[i].split()[0]})
        for w in words:
            w = w.lstrip("-").rstrip(".")
            if w in names and not any(b["name"] == w for b in branches):
                branches.append({"name": w, "ref": names[w], "sha": shas.get(names[w], "")})
    return {"paths": paths, "commits": commits, "branches": branches}


def mat_items(mat):
    """要逐条试读的：(路径|提交|分支, 写在任务书里的样子)。"""
    return ([("路径", p["path"]) for p in mat.get("paths") or []] + [("提交", c["name"]) for c in mat.get("commits") or []]
            + [("分支", b["name"]) for b in mat.get("branches") or []])


def mat_script(items, repo):
    """给启动脚本的 --probe 跑的一条命令：逐条试读，打一行 FACMAT1 0=ok 1=no…（路径 test -r，提交和分支在工作树里 git rev-parse --verify）。"""
    lines = ["r() { if \"$@\" >/dev/null 2>&1; then echo ok; else echo no; fi; }", "printf '%s'" % MAT_MARK]
    for i, (kind, x) in enumerate(items):
        cmd = ["test", "-r", x] if kind == "路径" else ["git", "-C", repo, "rev-parse", "--verify", "-q", x + "^{commit}"]
        lines.append("printf ' %s=%s' %d \"$(r %s)\"" % ("%s", "%s", i, " ".join(shlex.quote(c) for c in cmd)))
    return "\n".join(lines) + "\necho\n"


def mat_probe(script, items, repo, ro=()):
    """在工人自己的沙箱里一次跑完（别一条一叫）。要挂的只读清单（ro_paths）在这里交给沙箱，不靠调用的人先导出：fac plan、fac run 算出来才一样。命令退出 0、标记行每条都有才算探到；没跑起来当都读不到（不认识当不行）。"""
    rc, out, _err = places_mod.run_out([script, "--probe", mat_script(items, repo)], places_mod.BOX_TIMEOUT,
                                       env=dict(os.environ, FAC_PATH_SH=os.path.join(HERE, "engines", "fac-path.sh"), FAC_RO_PATHS="\n".join(ro)))
    facts = places_mod.parse_marked(out, MAT_MARK)
    if rc == 0 and facts and all(str(i) in facts for i in range(len(items))):
        return {"state": "ok", "bad": [x for i, x in enumerate(items) if facts[str(i)] != "ok"]}
    return {"state": "fail", "bad": list(items), "rc": rc}


def readable_here(kind, x, repo):
    p = os.path.expanduser(x) if kind == "路径" else ""
    return os.access(p, os.R_OK) if kind == "路径" else _git(repo, ["rev-parse", "--verify", "-q", x + "^{commit}"]) is not None


def mat_local(engine, mat, repo):
    """本机派之前核对材料读不读得到。启动脚本实现了 --probe 的，在它自己的沙箱里逐条试读；没实现的在本机直接试读，并带一句“沙箱里能不能读到没核”。
    返回 None（没材料，或都读得到、也不用提醒）或 {"why": 本机的出局原因（读得到时是空串）, "note": 提醒}。"""
    items = mat_items(mat)
    named = [("路径", p["path"]) for p in mat.get("paths") or [] if p.get("ro") == "bad"]   # 名字里带换行、控制字符的：一行一个的清单写不下，不试读，当读不到
    items = [x for x in items if x not in named]
    if not items and not named:
        return None
    script = places_mod.engine_script(engine)
    probed = bool(script and places_mod.engine_probes(script))
    if probed and items:
        res = mat_probe(script, items, repo, ro_paths(mat))
        if res["state"] != "ok":
            return {"why": MAT_READ_WHY.format(items="、".join(k + " " + x for k, x in items)) + "（" + MAT_PROBE_FAIL.format(e=engine, rc=res["rc"]) + "）", "note": ""}
        bad = res["bad"]
    elif not probed:
        bad = [x for x in items if not readable_here(x[0], x[1], repo)]
    else:
        bad = []
    bad = named + bad

    def how(kind, x):   # 在哪读不到：本机就没有的路径；挂了的在沙箱里读不到；不挂的说清为什么不挂（白名单外、一律不挂的）；名字带控制字符的当读不到
        where = "在 {} 的沙箱里读不到".format(engine) if probed else "本机读不到"
        if kind != "路径":
            return where
        p = next((q for q in mat.get("paths") or [] if q["path"] == x), {})
        if p.get("ro") == "bad":
            return p["why"] + "，一行一个的只读清单写不下，当读不到"
        if not p.get("exists"):
            return "本机就没有"
        if p.get("ro") == "mount":
            return where
        return ("一律不挂（" + p["why"] + "）：" if p.get("ro") == "never" else p.get("why", "白名单外") + "，不挂：") + where
    if bad:
        return {"why": MAT_READ_WHY.format(items="、".join(k + " " + x + "（" + how(k, x) + "）" for k, x in bad)), "note": ""}
    if probed:
        return None
    return {"why": "", "note": "任务书点名的 " + "、".join(k + " " + x for k, x in items) + " 本机都读得到；" + MAT_NO_PROBE.format(e=engine)}


def ro_paths(mat):
    """FAC_RO_PATHS，一行一个：任务书点名的、本机有的、白名单里的工作树外路径（ro=mount）。缺省只认本项目 _tmp/factory/<活名>/…，别的要本机 config 的 FAC_RO_ALLOW；
    一律不挂的（ro_never）不在里面，box/devin 还会自己再拦一遍。白名单外的路径不挂：沙箱里读得到就照派，读不到拦（mat_local）。"""
    return [p["real"] for p in mat.get("paths") or [] if p.get("ro") == "mount"]


def mat_skip():
    """这一轮远程克隆里没有材料的场所（prepare 核出来的；fac run 换处时经 FAC_MAT_SKIP 带过来）：{场所名: 缺了什么}。材料的事不冷却，只是这件活不再选它。"""
    out = {}
    for line in (os.environ.get("FAC_MAT_SKIP") or "").split("\n"):
        name, sep, what = line.partition("\t")
        if sep and name.strip():
            out[name.strip()] = what
    return out


def mat_text(req):
    """fac plan 的“材料：”一行：任务书点名了什么、在哪儿核。"""
    m = req.get("mat") or {}
    bits = []
    if m.get("paths"):
        bits.append("工作树外的路径 " + "、".join(p["path"] + mat_path_say(p) for p in m["paths"]) + "（远程一律出局，只在本机派）")
    if m.get("commits") or m.get("branches"):
        bits.append("、".join(["提交 " + c["name"] for c in m["commits"]] + ["分支 " + b["name"] for b in m["branches"]])
                    + "（本机派以前核；远程到了那边在 prepare 里核，缺了不冷却、换处或排队）")
    return "材料：任务书点名了 " + "；".join(bits) if bits else ""


def brief_needs(brief):
    cpu = mem = None
    try:
        with open(brief, encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return cpu, mem, []
    # 只认行首（前面可以有空白、列表符号），和“需要：”一个规矩：正文引用别的任务书、复现命令里的“资源：cpu=99”不是这件活要的
    # （2026-12-15 一件审查引了一句，要等一台 99 核全空的机器，白排 18 分钟）
    m = re.search(r"^[\s\u200b\ufeff]*(?:[-*+•][ \t]*)?资源：([^。\n]*)", text, re.M)
    if m:
        c = re.search(r"cpu=([0-9.]+)", m.group(1))
        n = re.search(r"mem=([0-9.]+)", m.group(1))
        cpu = float(c.group(1)) if c else None
        mem = float(n.group(1)) if n else None
    # 界面验收、无界面说的是要不要在网页上点（ui_need），生图说的是要不要生图能力，都不是构建工具
    return cpu, mem, [x for x in need_line(brief) or [] if x not in UI_WORDS + (IMG_LABEL,)]


def ui_need(root, brief, role):
    """这件活要不要“界面验收”（要在网页上真点）。验收活（fac accept、复验的角色都是验收）二选一，别的活一律不要。
    验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一；被验项目的 .factory/config 写了 FAC_UI=yes/on/true/1|no/off/false/0（大小写不敏感）的可以不写，任务书写了以任务书为准。
    不设默认（方案审：默认全要界面过保守，纯命令行项目会被无故卡住）：两样都没有返回 (None, 原因)，fac accept 不派、fac plan 提示写哪一行。
    不按依赖、index.html、功能地图的文字猜。“需要：”行里的构建工具照这一行硬过滤（brief_needs），和界面这一项互不影响。
    返回 (要不要, 依据)；依据给 fac plan 说清为什么这么判。规则写在 scripts/places/README.md「这件活要什么」。"""
    if role != "验收":
        return False, ""
    words = need_line(brief) or []
    if UI_LABEL in words:
        return True, UI_ON_WHY
    if UI_OFF in words:
        return False, "任务书写了 " + UI_OFF
    cfg = read_project_config(root).get(UI_CFG, "").strip().lower()
    if cfg in UI_OFF_VALUES:
        return False, "项目 .factory/config 写了 " + UI_CFG + "=" + cfg
    if cfg in UI_ON_VALUES:
        return True, "项目 .factory/config 写了 " + UI_CFG + "=" + cfg
    return None, "任务书没写 界面验收 还是 无界面，项目 .factory/config 也没写 " + UI_CFG


LIGHT_ROLES = ("审查", "调研")   # 轻活完全不看构建工具：第 4 步自动装之前远程都没 node，硬筛就哪都去不了


def requirements(root, brief, role, kind="worker"):
    """工具分软硬：任务书明写 需要： 或构建活（kind=build，缺省按项目工具猜）才硬过滤；
    项目构建文件猜出来的只是排序偏好（远程没装不拦，派得动才谈得上第 4 步自动装）。"""
    cpu, mem, tools = brief_needs(brief)
    if cpu is None or mem is None:
        cpu = 0.5 if role in ("审查", "验收", "调研") else 2.0
        mem = 1.0 if role in ("审查", "验收", "调研") else 3.0
    hard = list(tools)
    soft = []
    if kind == "build" and not hard:
        hard = project_tools(root)
    elif not hard and role not in LIGHT_ROLES:
        soft = project_tools(root)
    ui, ui_why = ui_need(root, brief, role)
    image = IMG_LABEL in (need_line(brief) or [])
    return {"cpu": float(cpu), "mem": float(mem), "tools": hard, "soft_tools": soft, "kind": kind, "role": role,
            "ui": ui_why if ui else "", "ui_missing": ui_why if ui is None else "", "image": image, "need_warn": need_lines(brief)[1],
            "need_errors": need_errors(brief, root)}


def eval_direct_rules(facts, rules):
    """调度只认“已经有”：规则表 + 开头的可装股这里不算，第 4 步才自动装。"""
    yes, miss = [], {}
    for label, arms in rules:
        direct = [checks for checks, install in arms if not install]
        if any(not [c for c in checks if not places_mod.check_one(facts, *c)] for checks in direct):
            yes.append(label)
            continue
        parts = []
        if direct:
            for key, op, want in [c for c in direct[0] if not places_mod.check_one(facts, *c)]:
                parts.append(places_mod.human_miss(label, key, op, want, facts.get(key, "没探到")))
        miss[label] = "、".join(parts) or "条件不够"
    return yes, miss


def group_conflict(place, meta, req, leases, facts):
    """同一处的几种用法共用一份占用（插件 meta 的 group 加 share）。share 说这种用法怎么和同组的占用相处：
    one：这种用法一处同时只放一件（例：一处只开得了一个会话），别的用法照常；exclusive：这处有任何占用就不放；
    不写：只看资源。别的用法写了 exclusive 且正占着时，这种用法也不放。
    用户 2026-12-14：一处开着会话时，别的工人照常按剩余容量用这台机器；累不累交给探到的负载和登记的占用（按大者扣）。
    返回出局原因，能放返回空串。"""
    g = group_key(place, meta)
    rows = [x for x in leases if g and x.get("group") == g and not x.get("idle")]
    if not rows:
        return ""
    share = meta.get("share", "")
    if share == "exclusive":
        return "这处已有占用，{} 不能和别的用法同时用".format(place["type"])
    if share == "one" and any(x.get("place_type") == place["type"] for x in rows):
        return "这处已经有一件 {} 在跑（一处一件）".format(place["type"])
    if any(x.get("place_type") != place["type"] and plugin_meta(x.get("place_type", "")).get("share") == "exclusive" for x in rows):
        return "这处正被一种不能和别的用法同时用的用法占着"
    return ""


def cap_count(engine, leases):
    """账号并发数的是自己机器上这家工人在跑的件数：构建活不算，插件 meta 写了 account_cap=no 的场所（借来的别家机器）不算。"""
    return sum(1 for x in leases if x.get("engine") == engine and x.get("kind") != "build" and not x.get("idle")
               and plugin_meta(x.get("place_type", "")).get("account_cap") != "no")


def _health_score_module():
    """软导入 scripts/health_score.py：老自检夹具只拷部分脚本或没装它时当动态并发关掉，退回静态上限。"""
    try:
        import health_score  # noqa: F401
    except ImportError:   # pragma: no cover
        return None
    return health_score


CAP_RE = re.compile(r"^#\s*账号并发上限[：:]\s*(\d+)\s*$")


def _script_cap_limit(engine):
    """启动脚本头部“# 账号并发上限：N”里的正整数上限（同原先 CAP_RE 的读法）：找不到脚本、读不到、
    没写或非法值（非正整数）都返回 None。"""
    try:
        path = places_mod.engine_script(engine)
    except Exception:
        return None
    if not path:
        return None
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read(4000)
    except OSError:
        return None
    for line in text.splitlines():
        m = CAP_RE.match(line)
        if m:
            try:
                n = int(m.group(1))
            except (TypeError, ValueError):
                return None
            return n if n > 0 else None
    return None


def static_cap_limit(engine):
    """静态的账号并发上限（唯一真源）：FAC_CAP_<工人>（环境变量优先，其次本机 config）> WORKER_CAPS 的缺省
    > 启动脚本头部“# 账号并发上限：N”（~/.config/factory/engines 优先，再仓库 scripts/engines）；都没有返回 None。"""
    if not engine:
        return None
    cap = WORKER_CAPS.get(engine)
    v = _cfg("FAC_CAP_" + str(engine).upper().replace("-", "_"))
    if v:
        try:
            cap = int(v)
        except ValueError:
            pass
    if cap is not None:
        return cap
    return _script_cap_limit(engine)


def _effective_cap_for(engine, static, root=None, now=None, snapshot=None):
    """实际并发上限 = min(static_cap, health_score.effective_cap)；没配静态上限但处于限流收缩态时取
    effective_cap；FAC_DYN_PICK=off、没有 health_score 模块或算不出来时原样退回 static。"""
    hs = _health_score_module()
    if hs is None:
        return static
    try:
        if not hs.enabled():
            return static
        if now is None:
            now = time.time()
        eff = hs.effective_cap(engine, static, root=root, now=now, snapshot=snapshot)
    except Exception:
        return static
    if eff is None:
        return static
    try:
        eff = int(eff)
    except (TypeError, ValueError):
        return static
    if static is not None:
        try:
            return min(int(static), eff)
        except (TypeError, ValueError):
            return eff
    return eff


def cap_limit(engine, root=None, now=None, snapshot=None):
    """这家工人的实际账号并发上限：静态上限（FAC_CAP_<工人>/WORKER_CAPS/启动脚本头部“# 账号并发上限：N”）与 health_score.effective_cap 取 min；
    未配静态上限但处于限流收缩态时取 effective_cap；FAC_DYN_PICK=off 或没有 health_score 时退回静态上限。"""
    base = static_cap_limit(engine)
    return _effective_cap_for(engine, base, root=root, now=now, snapshot=snapshot)


def cap_full_engines(root=None):
    """同时上限已满的工人（给 fac next 选人时绕开）；按 min(静态上限, 动态 effective_cap) 判断。"""
    names = set(WORKER_CAPS)
    names.update((os.environ.get("FAC_ENGINES") or "").replace(",", " ").split())
    for k in list(os.environ) + _cfg_keys():
        if k.startswith("FAC_CAP_"):
            names.add(k[8:].lower().replace("_", "-"))
    leases = active_leases(read_leases())
    for x in leases:
        if x.get("engine"):
            names.add(x["engine"])
    now = time.time()
    hs = _health_score_module()
    snap = None
    try:
        if hs is not None and hs.enabled():
            snap = hs.build_snapshot(root=root, now=now)
            names.update(str(e) for e in (snap.get("runs") or {}).keys() if e)
    except Exception:
        snap = None
    full = []
    for n in sorted(names):
        if not n or n.lower() == "none":   # 哨兵 none（“这台没有要派的工人”这类写法）不是工人名，不拿它去比账号并发
            continue
        cap = _effective_cap_for(n, static_cap_limit(n), root=root, now=now, snapshot=snap)
        if cap is not None and cap_count(n, leases) >= cap:
            full.append(n)
    return full


def _cfg_keys():
    try:
        with open(os.path.join(CFG, "config"), encoding="utf-8") as f:
            return [line.split("=", 1)[0].strip() for line in f if "=" in line]
    except OSError:
        return []

def pid_rows(rows):
    return [x for x in rows or [] if process_alive(x.get("pid", 0), x.get("proc_start", ""))]


def active_leases(rows):
    return [x for x in rows or [] if process_alive(x.get("pid", 0), x.get("proc_start", "")) or x.get("lost") or x.get("held")]


def own_held(leases, project, job, engine):
    """同名活上次没收干净留下的保留占用（拉回失败、远程工人没停干净）。它属于这件活自己：不会过期，
    重派同名活时它把这处占着，排队等到超时也轮不到。调用方拿它当场说清、不空等。"""
    return [x for x in leases or [] if x.get("held") and (x.get("project"), x.get("job"), x.get("engine")) == (project, job, engine)]


AUTO = object()   # eval_place 的 box 没给：自己去找这处的沙箱结果（远程只读缓存，不连远端）
BOX_NONE = "{e} 的启动脚本没实现 --probe：远程的沙箱里看得到什么不知道，按不能接"
BOX_NOGATE = "这处的驱动在 prepare 里不探 {e} 的沙箱：看得到什么不知道，按不能接"
BOX_FAIL = "{e} 的 --probe 没跑起来（退出 {rc}）：沙箱里看得到什么不知道，按没有算"
BOX_TIMEOUT = "{e} 的 --probe 超时：沙箱里看得到什么不知道，按没有算"
BOX_LACK = "机器上探到能跑，{e} 的沙箱里 {lack}"
BOX_UNPROBED = "沙箱还没探过：到了那边启动模型以前先探，探不到就冷却、换一处"


def box_gate(typ):
    """这处的驱动在 prepare 里探不探工人的沙箱（标准输出打一行 FACBOXJSON，fac run 转手记进缓存）。
    仓库的 remote.sh 探；插件自带的 driver 看它 meta 有没有 probe=yes——是声明，不扫源码（注释里带着这个词、实际没打出来的，以前也当成探）。
    声明了却不打，要构建工具的活在 prepare 就失败（fac run 的 boxput 核）。本机 ext/remote.sh 的旧接法没有单独的 prepare 这一步，当它不探。"""
    plug = plugin_of(typ)
    if plug.get("driver"):
        return (plug.get("meta") or {}).get("probe") == "yes"
    if typ in DRIVER_TYPES:
        return not os.path.isfile(os.path.join(CFG, "ext", "remote.sh"))
    return bool(plug)   # 只带 connect（或两个都没带）的插件类型照旧由仓库的 remote.sh 驱动；local、batch、ci 和没插件的类型没有驱动


def box_view(place, engine, row=AUTO):
    """这家工人在这一处自己的沙箱里看得到什么（places.box_result 探的，只有工具这几项）。四种：
    没实现 --probe：none——本机照机器探测算，和以前一样；远程要构建工具的活不知道，按不能接。
    还没探到：unknown——远程头一回派，探在驱动的 prepare 里（启动模型以前）；本机不会到这一步（缓存不作数当场探）。
    探到了：取它的事实；探了没跑起来（沙箱起不来、超时、出错）：工具全当没有——不认识当不行，原因里说明。"""
    script = places_mod.engine_script(engine)
    if not script or not places_mod.engine_probes(script):
        return {"state": "none", "engine": engine}
    if row is AUTO:
        row = places_mod.box_result(place, engine)
    if not row:
        return {"state": "unknown", "engine": engine, "gate": box_gate(place.get("type", ""))}
    if row.get("state") == "ok":
        return {"engine": engine, "state": "ok", "facts": {k: v for k, v in (row.get("facts") or {}).items() if k in places_mod.TOOL_KEYS}}
    return {"engine": engine, "state": "fail", "rc": row.get("rc"), "facts": dict.fromkeys(places_mod.TOOL_KEYS, "no")}


def box_why(box, tool, label, facts, machine, typ):
    """缺的工具和这家工人的沙箱有关系时，原因里说出来（没实现、探不了、探失败、沙箱里缺）；其余返回空串，照机器探测的说法。"""
    e = box.get("engine", "")
    key = places_mod.fact_key(tool)   # 标签里的名换成事实里的键（python → python3），只从 places.fact_key 走
    if box.get("state") == "fail":
        return (BOX_TIMEOUT if box.get("rc") in (124, -1) else BOX_FAIL).format(e=e, rc=box.get("rc"))
    if box.get("state") == "ok" and facts.get(key) == "no" and machine.get(key) != "no":
        return BOX_LACK.format(e=e, lack=places_mod.human_miss(label, key, "=", "ok", "no"))
    # 机器上本来就没有的，说机器的原因；“不知道”只在机器上有、沙箱里又说不准时才拦。本机没实现 --probe 的照机器探测算，和以前一样
    if typ == "local" or machine.get(key) != "ok":
        return ""
    if box.get("state") == "none":
        return BOX_NONE.format(e=e)
    if box.get("state") == "unknown" and not box.get("gate"):
        return BOX_NOGATE.format(e=e)
    return ""


def dead_place(place, why):
    """连评价都不用的一处：FAC_DISABLED_PLACES 停用的、本机策略禁用这家 CLI 的。和 eval_place 返回同一个形状，hard 是 False（不该它等）。"""
    return {"name": place.get("name"), "type": place.get("type"), "conn": place.get("conn", ""), "facts": {}, "labels": [],
            "plugin": plugin_of(place.get("type")) or {}, "hard": False, "ok": False, "reasons": [why], "hard_reasons": [why],
            "garden_exempt": False, "free_cpu": 0.0, "free_mem": 0.0, "hot": False, "active_jobs": 0, "box": "",
            "box_unknown": False, "probe_note": ""}


def eval_place(place, probe, req, ctx, leases, box=AUTO):
    """硬过滤 8 条。返回字典：hard（资源以外是否过）、ok、reasons、free。
    box 是这家工人在这处沙箱里探到的（places.box_result；本机的由调用方在锁外探好传进来，没给远程只读缓存）。
    头两条先看开关，不看资源：这处被停用了（FAC_DISABLED_PLACES）、本机这处这家人被本机策略封了（YCP_BLOCKED_HARNESSES/FAC_BLOCKED_CLIS）——
    两者都当场硬淘汰，排队等不来；远端场所（host/shared/插件）不看本机的封禁名单，照常放行。"""
    typ, name = place.get("type"), place.get("name")
    if not place.get("enabled", True):
        return dead_place(place, "已停用")
    if typ == "local" and places_mod.resolve_blocked_local_harness(engine=req.get("engine", "")):
        return dead_place(place, "本机策略禁用该 CLI（policy_blocked）")
    plug = plugin_of(typ)
    meta = plug.get("meta") or {}
    machine = (probe or {}).get("facts") or {}
    facts = dict(machine)
    facts["type"] = typ
    # 这家工人自己的沙箱里探到了工具的，以它为准：机器上有不算，工人看得到才算
    box = box_view(place, req.get("engine", ""), box)
    facts.update(box.get("facts") or {})
    reasons = []
    hard = []
    state = (probe or {}).get("state")
    if state != "ok":
        # 探不到/冷却/主控机慢的这处没有可信事实：只报连不上（或慢）和几点再试，不拿空事实推“差 工人/差 构建/核不够”的假原因
        if state == "cooldown":
            left = int((probe or {}).get("cooldown_remaining") or (probe or {}).get("cooldown") or 0)
            why = "连不上，{} 秒后再试".format(left) if left else "连不上"
        elif state == "slow":
            why = (probe or {}).get("probe_note") or places_mod.MASTER_SLOW_NOTE
        elif state == "noplugin":
            why = "没有 {} 插件".format(typ)
        else:
            left = int((probe or {}).get("cooldown_remaining") or (probe or {}).get("cooldown") or 0)
            why = "连不上" + ("，{} 秒后再试".format(left) if left else "")
        return {"name": name, "type": typ, "conn": place.get("conn", ""), "facts": {}, "labels": [], "plugin": meta,
                "hard": False, "ok": False, "reasons": [why], "hard_reasons": [why],
                "free_cpu": 0.0, "free_mem": 0.0, "hot": False, "active_jobs": 0, "box": "", "box_unknown": False,
                "probe_note": (probe or {}).get("probe_note") or ""}
    cool = cooldown_reason(name, ctx.get("project", ""), ctx.get("now"))
    if cool:
        hard.append(cool)
    # 任务书点了工作树外的路径：远程只同步 git 提交，读不到，一律出局——本机有没有都一样（本机没有的写明），不然解析歪了的路径会让远程带着缺材料照派。
    # 提交、分支不让远程出局：推到那边（fac/mat-<提交号>），prepare 里核
    outside = [p["path"] + ("" if p.get("exists") else "（" + (p["why"] if p.get("ro") == "bad" else "本机也没有") + "）") for p in (req.get("mat") or {}).get("paths") or []]
    if typ != "local" and outside:
        hard.append(MAT_REMOTE_WHY.format(ps="、".join(outside) + ("" if outside[-1].endswith("）") else " ")))   # 末条带着括号的，后面不空格
    if typ == "local" and (ctx.get("mat_local") or {}).get("why"):
        hard.append(ctx["mat_local"]["why"])
    if typ == "ci":
        hard.append("只列不调度")
    if typ == "batch" and req["kind"] != "build":
        hard.append("批处理只收构建活")
    if (typ in DRIVER_TYPES or (plug and not plug.get("driver"))) and not ctx.get("remote_driver"):
        hard.append("远程驱动没接")

    # 2. 工人/工具链。engine_present 是 fac 已经核对过本机启动脚本，本地 cli 探测没 PATH 也不误伤。
    # 插件类型装没装这家工人看它的探测事实（connect 的照普通 ssh 探，自带 driver 的问它的 probe）。
    labels, label_miss = eval_direct_rules(facts, ctx.get("rules") or [])
    # 要构建工具的远程活，“不知道”就按不能接：没实现 --probe、这处还没探到而驱动也不探，机器上有也不放（探在 prepare 里，启动模型以前）
    # 没有工人的构建活（fac check）没有工人沙箱这一层，按机器探测算
    for tool in req.get("tools") or []:
        label = "构建:" + tool
        blind = req["kind"] != "build" and typ != "local" and (box.get("state") == "none" or (box.get("state") == "unknown" and not box.get("gate")))
        if label in labels and not blind:
            continue
        why = box_why(box, tool, label, facts, machine, typ) or label_miss.get(label)
        if not why and places_mod.fact_key(tool) in places_mod.TOOL_BY_KEY and label not in {r[0] for r in ctx.get("rules") or []}:
            why = places_mod.human_miss(label, places_mod.fact_key(tool), "=", "ok", facts.get(places_mod.fact_key(tool), "没探到"))   # 只探不立标签的工具（npm 这些）：说它自己不能跑
        hard.append("差 " + label + ("（" + why + "）" if why else ""))
    # 验收活要在网页上真点的（requirements 的 ui 写着依据）：这处得有“界面验收”，没有就出局，不送去白跑
    if req.get("ui") and UI_LABEL not in labels:
        hard.append("缺 " + UI_LABEL + (("（" + label_miss[UI_LABEL] + "）") if label_miss.get(UI_LABEL) else ""))
    # 生图只认主控机 image.env 配好的能力（places.local_facts 探成 image=ok）；别处写明“没有生图”，不是调度程序失败
    if req.get("image") and facts.get("image") != "ok":
        hard.append("没有生图")
    if req["kind"] != "build":
        if typ == "local" and req.get("engine") == ctx.get("engine") and ctx.get("engine_present"):
            has_worker = True
        else:
            has_worker = facts.get("cli." + places_mod.cli_of(req.get("engine"))) == "yes"
        if not has_worker:
            hard.append("差 工人:" + req.get("engine", ""))

    # 3. 仓库上得去。插件类型问插件 meta 的 repo=：要 policy 里哪个键为 yes；其余看第一步“能放仓库”标签。
    if plug:
        repo_ok = bool(meta.get("repo")) and ctx.get("policy", {}).get(meta.get("repo")) == "yes"
        if not repo_ok:
            hard.append("仓库上不去" + ("（要 {}=yes）".format(meta["repo"]) if meta.get("repo") else "（插件 meta 没写 repo）"))
    elif "能放仓库" not in labels:
        hard.append("仓库上不去")
    # 那边自己去 origin 拉代码的场所（插件 meta 写 needs_origin=yes）：origin 不在 github.com 上、又不是本地路径的，那边没有凭据、拉不到代码，
    # 活派过去白占一个位。要有 GitHub 中转的有效授权（places.relay_grant：policy 里 yes 且带着用户同意的原话）才放
    if relay_needed(meta, ctx) and not ctx.get("relay"):
        hard.append(RELAY_OUT)

    # 4. 授权和项目排除。本机不算迁移；远程工人要 migrate 写“自动”。
    if typ != "local" and req["kind"] != "build":
        mig = places_mod.migrate_decision(ctx.get("migrate", {}).get(places_mod.auth_key(req.get("engine"))), typ, name)
        if mig != "自动":
            hard.append("没授权 " + req.get("engine", "") + " 自动迁移到这个场所")
    # 插件类型要 policy 里哪个键为 yes 才能用，键名由插件 meta 的 policy= 定
    if plug and meta.get("policy") and ctx.get("policy", {}).get(meta["policy"]) != "yes":
        hard.append("没授权用 {}（要 {}=yes）".format(typ, meta["policy"]))
    if typ == "batch":
        key = "code-to-" + (place.get("conn") or name)
        if ctx.get("policy", {}).get(key) != "yes":
            hard.append("没授权代码进 " + (place.get("conn") or name))
    denies = ctx.get("denies") or set()
    garden_exempt = False
    if "*" in denies or name in denies or typ in denies:
        # 园丁巡园读的是本机台账，带不到远程：只对 类型：园丁 且显式写 场所：local/本机 的任务在本机放行，别的照拦
        if typ == "local" and ctx.get("garden_local") and "*" not in denies:
            garden_exempt = True
        else:
            hard.append("项目排除了这个场所")

    place_lease_rows = leases_of_place(place, meta, leases)
    active_jobs = active_jobs_of(place_lease_rows)
    free_cpu, free_mem, fdet = free_detail(facts, place_lease_rows, ctx.get("now"))
    conflict = group_conflict(place, meta, req, leases, facts)
    if conflict:
        hard.append(conflict)

    # 5. 资源。小机器特例：要超过整机七成，就只有完全空着才接。
    total_cpu, total_mem = _f(facts.get("cpu")), _f(facts.get("memtot"))
    place_rows = place_lease_rows
    whole = (total_cpu and req["cpu"] > total_cpu * 0.7) or (total_mem and req["mem"] > total_mem * 0.7)
    resource = []
    if whole:
        if (total_cpu and req["cpu"] > total_cpu) or (total_mem and req["mem"] > total_mem):
            resource.append("整台都装不下（要 {:g} 核、{:g}G，整台 {:g} 核、{:g}G）".format(req["cpu"], req["mem"], total_cpu or 0, total_mem or 0))
        elif place_rows:
            resource.append("要超过整机七成，整台空着才接")
        elif free_cpu < req["cpu"] or free_mem < req["mem"]:
            resource.append("整台不够空")
    else:
        res_cpu, res_mem = place_reserve(typ, facts)
        avail_cpu = round(max(0.0, free_cpu - res_cpu), 2)
        avail_mem = round(max(0.0, free_mem - res_mem), 2)
        if avail_cpu < req["cpu"]:
            res_txt = "、".join(fdet["reserved_by"]) if fdet["reserved_by"] else "无"
            keep_txt = " − 保留阈值 {:.1f}".format(res_cpu) if res_cpu > 0 else ""
            resource.append("空出核不够（要 {:.1f}，扣后 {:.1f}：容量 {:.1f} − 此刻在用 {:.1f}、登记预留 {:.1f}（{}），按大者扣{}）".format(
                req["cpu"], avail_cpu, fdet["total_cpu"], fdet["measured_used"], fdet["reserved_cpu"], res_txt, keep_txt))
        if avail_mem < req["mem"]:
            keep_m = " − 保留阈值 {:.1f}G".format(res_mem) if res_mem > 0 else ""
            resource.append("空出内存不够（要 {:.1f}G，扣后 {:.1f}G：实测可用 {:.1f}G − 未起来预留 {:.1f}G{}）".format(
                req["mem"], avail_mem, fdet["memfree_probe"], fdet["reserved_mem"], keep_m))

    # 剩余空间和 inode 都有下限（places.low_space，只此一处）：低于下限的不派，原因写清是哪一样、要多少、此刻多少
    resource.extend(places_mod.low_space(facts))

    # 6. 账号并发：自己机器上合计（构建活、account_cap=no 的场所不算）。
    cap = ctx.get("caps", {}).get(req.get("engine"))
    if cap is not None and req["kind"] != "build" and meta.get("account_cap") != "no":
        count = cap_count(req.get("engine"), leases)
        if count >= cap:
            resource.append("{} 账号并发满了（{} 件）".format(req.get("engine"), cap))

    # 7. 让路和 steal。
    if facts.get("yieldfree") != "ok":
        resource.append("让路信号亮着")
    if typ == "local" and req["kind"] != "build" and _f(facts.get("steal")) >= 20 and req["cpu"] > 0.5:
        resource.append("本机 steal 高，只收 cpu≤0.5 的工人活")

    # 8. 批处理额度。colab 余额由调用方预先放进 facts.balance，避免调度时联网。
    if typ == "batch" and (place.get("conn") or name) == "colab":
        floor = _f(ctx.get("batch_floor"), 30.0)
        bal = facts.get("balance")
        if bal is not None and _f(bal, -1) < floor:
            resource.append("批处理余额低于保底线")

    hard_ok = not hard
    ok = hard_ok and not resource
    return {"name": name, "type": typ, "conn": place.get("conn", ""), "facts": facts, "labels": labels, "plugin": meta,
            "hard": hard_ok, "ok": ok, "reasons": hard + resource, "hard_reasons": hard, "garden_exempt": garden_exempt,
            "free_cpu": free_cpu, "free_mem": free_mem, "hot": _f(facts.get("ws")) > 0, "active_jobs": active_jobs,
            "box": box["engine"] if box.get("state") == "ok" else "", "box_unknown": typ != "local" and box.get("state") == "unknown",
            "probe_note": (probe or {}).get("probe_note") or ""}


def tier(req):
    """活的档：构建活；作者活和要 2 核以上的是重活；其余（审查、验收、调研）是轻活。排序和说明行都按它说话。"""
    if req["kind"] == "build":
        return "build"
    return "heavy" if req.get("role") == "作者" or req["cpu"] >= 2 else "light"


TIER_TEXT = {"build": "构建活先共享机、再远程打工机、最后本机",
             "heavy": "作者活和要 2 核以上的活先远程打工机、再共享机、最后本机",
             "light": "审查、验收、调研这类轻活，本机不忙时先本机，再远程打工机、共享机"}


def layer_for(ev, req):
    typ = ev["type"]
    heavy = tier(req) == "heavy"
    steal = _f(ev.get("facts", {}).get("steal"))
    # 场所插件的名次读它的 meta：order.build（构建活）、order.worker（作者活和要 ≥2 核的活）、order.light（轻活），数字小的先
    if typ not in places_mod.TYPES:
        rank = _f((ev.get("plugin") or {}).get("order." + ("build" if req["kind"] == "build" else "worker" if heavy else "light")), None)
        if rank is not None:
            return rank
    if req["kind"] == "build":
        order = {"shared": 1, "host": 3, "local": 4, "batch": 5}
        if typ == "local" and steal >= 20:
            return 7
        return order.get(typ, 6)
    if heavy:
        order = {"host": 1, "shared": 2, "local": 4}
        return order.get(typ, 5)
    # 轻活：本机 steal 低时最前，否则 host/shared 先；别的类型排最后，除非别处都放不下。
    if typ == "local":
        return 0 if steal < 20 else 2
    if steal < 20:
        order = {"host": 1, "shared": 2, "batch": 5}
    else:
        order = {"host": 0, "shared": 1, "batch": 5}
    return order.get(typ, 5)


def sort_key(ev, req):
    # 软偏好：猜出来的构建工具这只场所缺几样，缺得多的往后靠（不硬拦，只是排序）
    labels = set(ev.get("labels") or [])
    soft_miss = sum(1 for t in req.get("soft_tools") or [] if ("构建:" + t) not in labels)
    return (layer_for(ev, req), soft_miss, 0 if ev.get("hot") else 1, -ev.get("free_cpu", 0), ev.get("active_jobs", 0), ev.get("name", ""))


def cooldown_dir():
    return os.path.join(leases_dir(create=True), "cooldowns")


def cooldown_path(place, project):
    return os.path.join(cooldown_dir(), _part(place) + "__" + _part(project))


def mark_cooldown(place, project, seconds=600, reason="启动失败"):
    os.makedirs(cooldown_dir(), exist_ok=True)
    row = {"until": time.time() + seconds, "reason": reason, "ts": time.time()}
    path = cooldown_path(place, project)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, path)


def cooldown_reason(place, project, now=None):
    row = read_json_line(cooldown_path(place, project))
    if not row:
        return ""
    now = time.time() if now is None else now
    try:
        left = float(row.get("until", 0)) - now
    except (TypeError, ValueError):
        return ""
    return "{}；这个项目在这处冷却 {} 秒".format(row.get("reason") or "启动失败", int(left)) if left > 0 else ""


def queue_dir():
    return os.path.join(leases_dir(create=True), "queue")


def ticket_name(job, engine, pid, created):
    return "{}-{}-{}-{}".format(str(int(created * 1000000)), int(pid), _part(job), _part(engine))


def read_tickets():
    out = []
    try:
        names = os.listdir(queue_dir())
    except OSError:
        return out
    for name in names:
        path = os.path.join(queue_dir(), name)
        row = read_json_line(path)
        if row:
            row["file"] = path
            out.append(row)
    return out


def write_ticket(ticket):
    os.makedirs(queue_dir(), exist_ok=True)
    path = ticket.get("file") or os.path.join(queue_dir(), ticket_name(ticket["job"], ticket["engine"], ticket["pid"], ticket["created"]))
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(ticket, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, path)
    ticket["file"] = path
    return path


TICKET_INHERIT_S = 600   # 排队票续命：前一张的进程没了、10 分钟内的，新票继承它最早的 created


def clean_tickets(rows):
    out = []
    now = time.time()
    for row in rows or []:
        if process_alive(row.get("pid", 0), row.get("proc_start", "")):
            out.append(row)
        else:
            # 死票留 10 分钟当墓碑再删：排队票续命（inherit_created）还要读它最早的 created——
            # 试放的 clean 跑在新 fac run 继承之前，删了就续不上。墓碑不在返回里，先来后到只算活票
            try:
                c = float(row.get("created", 0))
            except (TypeError, ValueError):
                c = 0.0
            if not c or now - c > TICKET_INHERIT_S:
                try:
                    os.unlink(row["file"])
                except OSError:
                    pass
    return out


def inherit_created(job, engine, project, now):
    """同项目同活同工人的旧票：进程没了、10 分钟内的，继承它最早的 created（排队位置不丢，不从头排）。"""
    best = None
    for row in read_tickets():
        if row.get("job") != job or row.get("engine") != engine:
            continue
        if (row.get("project") or "") != (project or ""):
            continue
        if process_alive(row.get("pid", 0), row.get("proc_start", "")):
            continue   # 还在排队的票不算：它自己排着
        try:
            c = float(row.get("created", 0))
        except (TypeError, ValueError):
            continue
        if now - c > TICKET_INHERIT_S:
            continue
        best = c if best is None else min(best, c)
    return best


def fair_reason(ev, req, tickets, self_pid, self_created=None):
    """先来后到就一条规矩：票按 created 比（同刻比 pid），早的先。比我早的票列了这个场所，就给它留资源；
    扣掉它的需求还放得下才许我上。晚于我的票不挡我——两张活票各让一步互等就是这么来的。
    self_created 是 None 的试放（泵 --step 没票的）当最晚：凡是列了这处的活票都算早票。
    早票的活自己在这处都放不下（大活等大地方）时不算：让了它也上不去，别拉着后来放得下的小活一起等到超时。"""
    earlier = []
    for x in tickets or []:
        if int(x.get("pid", 0)) == int(self_pid):
            continue
        if self_created is not None and (x.get("created", 0), x.get("pid", 0)) >= (self_created, self_pid):
            continue   # 晚票（或同刻 pid 更大的）不挡早的
        earlier.append(x)
    earlier.sort(key=lambda x: (x.get("created", 0), x.get("pid", 0)))
    for t in earlier:
        if ev["name"] not in (t.get("places") or []):
            continue
        if _f(t.get("cpu")) > ev.get("free_cpu", 0) or _f(t.get("mem")) > ev.get("free_mem", 0):
            continue
        left_cpu = ev.get("free_cpu", 0) - _f(t.get("cpu"))
        left_mem = ev.get("free_mem", 0) - _f(t.get("mem"))
        if left_cpu < req["cpu"] or left_mem < req["mem"]:
            return "排在 {} 后面".format(t.get("job"))
    return ""


def poll_remote_lease(row, place_by_name):
    """锁外问远端这条登记还在不在。返回 True/False；没法问返回 None。
    普通远程和带 connect 的插件场所走 ssh；插件自带 driver 的问不了，保守保留。"""
    place = place_by_name.get((row.get("place"), row.get("place_type")), {})
    pidfile = row.get("remote_pid") or ""
    if not pidfile:
        # 没有 pid 文件就问不了远端。走到这里的登记属主（fac 进程）已经不在，没人会来释放它：
        # 直接当不在。保守留下的话，同一个活重派到同一处永远“登记失败”，这处也永远算在用。
        return False
    script = '[ -f "$1" ] && kill -0 "$(cat "$1" 2>/dev/null)" 2>/dev/null'
    script = 'PIDFILE={}; if [ -f "$PIDFILE" ]; then kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null; else exit 1; fi'.format(places_mod.shlex.quote(pidfile))
    typ = place.get("type")
    plug = plugin_of(typ)
    if typ in DRIVER_TYPES or (plug and not plug.get("driver")):
        opts, target = (), place.get("conn")
        if plug.get("connect"):
            opts, target = places_mod.connect_ssh(plug, place)
            if opts is None:
                return None
        rc, out = places_mod.rsh(target, script, timeout=8, ssh_opts=opts)
        return rc == 0
    return None


def reap_leases(place_rows, probed):
    """过期回收。进程号+启动时间对不上才查远端；远端还在就标失联，不在才进锁删。"""
    rows = read_leases()
    if not rows:
        return
    by_name = {(p["name"], p["type"]): p for p in place_rows}
    dead = [x for x in rows if not x.get("held") and not process_alive(x.get("pid", 0), x.get("proc_start", ""))]
    for row in dead:
        running = poll_remote_lease(row, by_name)
        if running is True:
            row["lost"] = True
            with lease_lock():
                if read_json_line(row["file"]) == {k: v for k, v in row.items() if k not in ("file", "lease_name", "lost")}:
                    tmp = row["file"] + ".tmp"
                    with open(tmp, "w", encoding="utf-8") as f:
                        f.write(json.dumps({k: v for k, v in row.items() if k not in ("file", "lease_name")}, ensure_ascii=False, sort_keys=True) + "\n")
                    os.replace(tmp, row["file"])
        elif running is False:
            with lease_lock():
                now = read_json_line(row["file"])
                if now and str(now.get("pid")) == str(row.get("pid")) and str(now.get("ts")) == str(row.get("ts")):
                    release_lease(row["file"], row.get("pid"))
        # None：问不到，保守保留；fac health 之后报失联/人工收


def driver_flags():
    return {"remote_driver": os.path.isfile(os.path.join(CFG, "ext", "remote.sh")) or os.path.isfile(os.path.join(HERE, "drivers", "remote.sh"))}


def base_context(root, engine, engine_present):
    names = set(WORKER_CAPS)
    if engine:
        names.add(engine)
    for k in list(os.environ) + _cfg_keys():
        if k.startswith("FAC_CAP_"):
            names.add(k[8:].lower().replace("_", "-"))
    statics = {w: static_cap_limit(w) for w in names}
    now = time.time()
    hs = _health_score_module()
    snap = None
    try:
        if hs is not None and hs.enabled():
            snap = hs.build_snapshot(root=root, now=now)
    except Exception:
        snap = None
    dyn_caps = {}
    for w in sorted(names):
        eff = _effective_cap_for(w, statics.get(w), root=root, now=now, snapshot=snap)
        if eff is not None:
            dyn_caps[w] = eff
    cfg = read_project_config(root)
    return {"rules": places_mod.read_rules(), "migrate": places_mod.read_migrate(), "policy": places_mod.read_policy(),
            "denies": project_denies(root), "caps": dyn_caps, "engine": engine, "engine_present": engine_present,
            "batch_floor": os.environ.get("FAC_BATCH_FLOOR", cfg.get("FAC_BATCH_FLOOR", "30")), "now": now,
            "health_snapshot": snap,
            "origin_kind": origin_kind(origin_url(root)), "relay": places_mod.relay_grant()[0]}   # 锁外算一次（只读本地 git 配置和授权文件）；eval_place 里不跑 git


FAULT_AVOID_WHY = "避让故障场所：同一工人在此场所近 6 小时连续非额度故障，且该工人在其他场所正常"


def _apply_place_fault_avoid(evs, engine, ctx):
    """候选场所里按 (engine, host) 单点避让：有别的健康场所可放时剔掉故障机；所有候选都命中时保持原样优雅回退，不堵死。
    复用 base_context 已建好的健康快照；FAC_DYN_PICK=off 或快照缺失时全中性。"""
    hs = _health_score_module()
    snap = (ctx or {}).get("health_snapshot")
    if hs is None or not isinstance(snap, dict) or not engine:
        return evs
    try:
        ok_evs = [ev for ev in evs if ev.get("ok")]
        if len(ok_evs) < 2:
            return evs
        hits = []
        for ev in ok_evs:
            label = target_label(ev)   # 与 fac 落盘 cost.jsonl 的 host 同口径：local / type:name / 场所名
            info = hs.place_fault_avoid(engine, label, now=(ctx or {}).get("now"), snapshot=snap)
            if isinstance(info, dict) and info.get("avoid"):
                hits.append((ev, info))
        if hits and len(hits) < len(ok_evs):
            for ev, info in hits:
                ev["ok"] = False
                why = info.get("reason") or FAULT_AVOID_WHY
                ev.setdefault("reasons", []).append("避让故障场所：" + why)
    except Exception:
        pass
    return evs


def evaluate_all(root, job, engine, role, brief, kind="worker", only="", local_only=False, engine_present=True, fresh=False, extra_leases=None):
    req = requirements(root, brief, role, kind)
    req["engine"] = engine
    if req.get("need_errors") or req.get("ui_missing"):
        return req, [], {}, []
    rows = places_mod.read_places()
    places_mod.ensure_local_place(rows)   # 没显式登记本机就补一条合成的“本机”，enabled 照 FAC_DISABLED_PLACES 判
    if local_only:
        rows = [p for p in rows if p["type"] == "local"]
        only = ""   # FAC_LOCAL_RUN=on 就是只在本机；这时 FAC_HOST 不再收窄
    if only:
        rows = [p for p in rows if p["name"] == only or (only in ("local", "本机") and p["type"] == "local")]
    # 探测全在锁外。probe_all 自己并行；调度循环每轮 fresh，远程、插件场所、本机空出来都能重新接上。
    probed = places_mod.probe_all(rows, fresh=fresh, root=root)
    boxes = box_rows(rows, engine)   # 这家工人在本机沙箱里看得到什么：单独缓存，不作数才探，也在这儿探完（锁外）
    reap_leases(rows, probed)
    ctx = base_context(root, engine, engine_present)
    ctx.update(driver_flags())
    ctx["project"] = os.path.basename(os.path.abspath(root))
    ctx["garden_local"] = garden_local_task(brief)
    with lease_lock():
        leases = active_leases(read_leases()) + list(extra_leases or [])
        tickets = clean_tickets(read_tickets())
        evs = [eval_place(p, probed.get((p["name"], p["type"]), {}), req, ctx, leases, boxes.get((p["name"], p["type"]), AUTO)) for p in rows]
    _apply_place_fault_avoid(evs, engine, ctx)
    return req, rows, probed, evs


def box_rows(rows, engine):
    """本机那几处的沙箱结果（places.box_result：缓存不作数就现在探）。远程的不在这儿探，eval_place 里只读缓存。"""
    return {(p["name"], p["type"]): places_mod.box_result(p, engine) for p in rows if p["type"] == "local"}


def no_place(root, req):
    """验收任务书没二选一、项目也没声明：不探测、不选场所，把要写哪一行带回给 fac plan / fac run。"""
    return {"requirements": req, "evaluations": [], "selected": None, "project": os.path.basename(os.path.abspath(root))}


def place(root, job, engine, role, brief, register=False, kind="worker", only="", local_only=False,
          engine_present=True, fresh=False, ticket=None, owner_pid=None, extra_leases=None, note="", wt="", fair=False, skip_local=False):
    """选场所。register=True 时过滤、排序、登记在同一把锁里完成；fac plan 调同一个函数只是不登记。
    note 是调用方说的这次为什么要收窄（FAC_HOST、FAC_LOCAL_RUN、泵钉的），写进说明行。
    wt 是本活的工作树：任务书点名它里面的路径不算外部，提交、分支也在它里面试读（没给就在项目主检出里）。
    fair：没票的试放要不要也看排队票。只有泵 --step 的试放传 True（不空起一次 fac run）；fac plan 和老泵不看票，保持老行为。
    skip_local：本机不进候选（fac check 缺省不退回本机）。"""
    queue = {}
    req = requirements(root, brief, role, kind)
    req["engine"] = engine
    req["mat"] = brief_materials(root, job, brief, wt)
    if req.get("need_errors") or req.get("ui_missing"):
        return no_place(root, req)
    rows = places_mod.read_places()
    places_mod.ensure_local_place(rows)   # 没显式登记本机就补一条合成的“本机”，enabled 照 FAC_DISABLED_PLACES 判
    if local_only:
        rows = [p for p in rows if p["type"] == "local"]
        only = ""   # FAC_LOCAL_RUN=on 就是只在本机；这时 FAC_HOST 不再收窄
    if only:
        rows = [p for p in rows if p["name"] == only or (only in ("local", "本机") and p["type"] == "local")]
    if skip_local:
        rows = [p for p in rows if p["type"] != "local"]
    skip = mat_skip()   # 远程克隆里没有材料的场所不再探、不再选（材料的事，不冷却）
    probed = places_mod.probe_all([p for p in rows if p["name"] not in skip], fresh=fresh, root=root)   # 锁外探测，锁里绝不 ssh
    boxes = box_rows(rows, engine)   # 工人沙箱里的也在锁外探；结果自己缓存（10 分钟），排队的 fresh 重估只重探机器，不重探沙箱
    # 任务书点名的材料在本机读不读得到，也在锁外核（起了沙箱的 --probe 一次跑完）；有本机这处、有材料才核
    matl = mat_local(engine, req["mat"], wt or root) if req["mat"] != MAT_EMPTY and any(p["type"] == "local" for p in rows) else None
    if (matl or {}).get("note"):
        req["need_warn"] = list(req.get("need_warn") or []) + [matl["note"]]
    reap_leases(rows, probed)
    ctx = base_context(root, engine, engine_present)
    ctx.update(driver_flags())
    ctx["mat_local"] = matl
    ctx["garden_local"] = garden_local_task(brief)
    project = os.path.basename(os.path.abspath(root))
    ctx["project"] = project
    selected = None
    held = []
    warm = ""
    with lease_lock():
        leases = active_leases(read_leases()) + list(extra_leases or [])
        held = own_held(leases, project, job, engine)   # 照旧算在用（远程的东西确实还占着），只是带回给调用方
        tickets = clean_tickets(read_tickets())
        evs = [eval_place(p, probed.get((p["name"], p["type"]), {}), req, ctx, leases, boxes.get((p["name"], p["type"]), AUTO)) for p in rows]
        for ev in evs:
            if ev["name"] in skip:
                why = MAT_SKIP_WHY.format(what=skip[ev["name"]].strip() + " ")
                ev.update(hard=False, ok=False, reasons=[why], hard_reasons=[why])
        if ticket is not None:
            ticket.update({"cpu": req["cpu"], "mem": req["mem"], "engine": engine, "job": job,
                           "places": [x["name"] for x in evs if x.get("hard")], "ts": time.time()})
            write_ticket(ticket)
            tickets = clean_tickets(read_tickets())
            # 我排在第几位：活的票按来的先后（和 fair_reason 同一个顺序），我前面有几张
            rank = sorted(tickets, key=lambda x: (x.get("created", 0), x.get("pid", 0)))
            queue = {"pos": sum(1 for x in rank if (x.get("created", 0), x.get("pid", 0)) < (ticket["created"], ticket["pid"])) + 1,
                     "total": len(rank)}
        good = []
        self_pid = int(ticket.get("pid", 0)) if ticket is not None else int(owner_pid or 0)
        self_created = float(ticket.get("created", 0)) if ticket is not None else None
        for ev in evs:
            if not ev.get("ok"):
                continue
            # 有票的排队（fac run 等位）一定要看票；没票的试放只有泵 --step 点名才看，fac plan 和老泵不看（保持老行为）
            why = fair_reason(ev, req, tickets, self_pid, self_created) if (ticket is not None or fair) else ""
            if why:
                ev["ok"] = False
                ev["reasons"].append(why)
                continue
            good.append(ev)
        _apply_place_fault_avoid(evs, engine, ctx)
        good = [ev for ev in good if ev.get("ok")]
        if good:
            selected = None
            # 同项目软亲和（scripts/efficiency.py 的热表）：硬约束都过了才进 good。只在真平手附近亲和：同一档、猜的工具缺得一样多、工作区有无一样，
            # 且最空的机器比热的那处多空出的核数不超过 FAC_AFFINITY_MAX_SKEW_CPU（缺省 1.0 核），热的那处活跃件数不比最空的多 2 件及以上；
            # 任一失衡就立刻放弃亲和、按排序选最空的，不等。说明行里带一句，凭什么选它说真的
            ranked = sorted(good, key=lambda x: sort_key(x, req))
            hot = affinity_host(project, req)
            if hot:
                top = ranked[0]
                same = [x for x in ranked if sort_key(x, req)[:3] == sort_key(top, req)[:3] and x["name"] == hot]
                if same:
                    cand = same[0]
                    skew = max(0.0, affinity_max_skew_cpu(root))   # <=0 只认完全平手（空余核差 0）
                    free_gap = _f(top.get("free_cpu", 0)) - _f(cand.get("free_cpu", 0))
                    try:
                        jobs_gap = int(cand.get("active_jobs", 0) or 0) - int(top.get("active_jobs", 0) or 0)
                    except (TypeError, ValueError):
                        jobs_gap = 0
                    if free_gap <= skew and jobs_gap <= 1:
                        ranked = [cand] + [x for x in ranked if x is not cand]
                        warm = "，同项目 {} 分钟内刚在这跑过，平手优先".format(int(max(1, round(efficiency.ttl() / 60))))
            for ev in ranked:
                # 占用按场所登记；插件 meta 写了 group 的，同一处的几种用法共用一份（组名加场所名）
                selected = {"name": ev["name"], "type": ev["type"], "conn": ev["conn"],
                            "group": group_key({"name": ev["name"]}, ev.get("plugin") or {})}
                selected.update(driver_for(ev["type"]))
                if not register:
                    break
                now = time.time()
                row = {"kind": "build" if kind == "build" else "worker",
                       "cpu": req["cpu"], "mem": req["mem"], "pid": owner_pid or os.getpid(), "proc_start": process_start(owner_pid or os.getpid()),
                       "ts": now, "remote_pid": os.environ.get("FAC_REMOTE_PIDFILE", ""),
                       "job": job, "engine": engine, "role": role, "project": project, "root": os.path.abspath(root), "place": ev["name"],
                       "place_type": ev["type"], "conn": ev["conn"], "group": selected["group"]}
                try:
                    selected["lease_file"] = write_lease(row)
                    break
                except OSError as e:
                    # 这处登记不上（多半是同名的旧登记文件还在）：标出来，按排序接着试下一处，不空等
                    ev["ok"] = False
                    ev["reasons"].append("登记失败：" + type(e).__name__)
                    selected = None
    if selected:
        # 说明行的材料：选中的那处、能用的几处按排序（同档里比什么压过后面的）、别处的出局摘要
        ev = next(x for x in evs if (x["name"], x["type"]) == (selected["name"], selected["type"]))
        beat = beat_text(ev, req, sorted((x for x in evs if x.get("ok")), key=lambda x: sort_key(x, req)))
        note_val = note
        if ev.get("garden_exempt"):
            note_val = (note_val + "；" if note_val else "") + GARDEN_LOCAL_NOTE
        selected["why"] = dict({"note": note_val, "rule": "规则：" + order_text(ev, req) + ("，" + beat if beat else "") + warm,
                                "grant": "授权：" + grant_text(ev, req, ctx)}, **out_digest([x for x in evs if x is not ev]))
        if ev.get("box"):   # 选中的这处，工具是这家工人沙箱里探到的：说明行里带一句，别让人拿 fac resources 的机器探测来对
            selected["why"]["box"] = "工具按 {} 沙箱里探的算".format(ev["box"])
        if ev.get("probe_note"):
            selected["why"]["probe_note"] = ev["probe_note"]
        selected["say"] = say_line(selected)
        if register and kind != "build" and efficiency is not None:   # 真派定了才记（fac plan 的试放不记）：下一件同项目的活选机时拿它做平手加分。关着（FAC_AFFINITY_TTL<=0）它自己不记
            efficiency.record_affinity(project, engine, selected["name"])
    return {"requirements": req, "evaluations": evs, "selected": selected, "project": project, "queue": queue, "held": held}


def affinity_host(project, req):
    """这个项目此刻热的那处场所名（软亲和热表，scripts/efficiency.py）；构建活不用、关着、读不了都返回空串"""
    if efficiency is None or req.get("kind") == "build" or not project:
        return ""
    try:
        return efficiency.get_affinity(project).get("host") or ""
    except Exception:
        return ""


def _affinity_cfg(key, root=""):
    """机器级软亲和设置的读取：环境变量优先，其次本机 <FAC_HOME>/config；绝不读项目 .factory/config（root 参数仅为兼容旧调用保留）。"""
    return _cfg(key)


def affinity_max_skew_cpu(root=""):
    """选机软亲和的失衡让步阈值（核）：机器级 FAC_AFFINITY_MAX_SKEW_CPU，缺省 1.0；非法值回退 1.0；<=0 表示仅完全平手才亲和。"""
    raw = _affinity_cfg("FAC_AFFINITY_MAX_SKEW_CPU", root)
    if not raw:
        return 1.0
    try:
        n = float(raw)
    except (TypeError, ValueError):
        return 1.0
    if n != n or n == float("inf") or n == float("-inf"):
        return 1.0
    return n


def place_label(typ, name):
    """plan 里一处场所怎么称呼：本机、远程/共享 <名>；插件场所写“<类型> <名>”，仓库不猜它是什么。"""
    if typ == "local":
        return "本机"
    if typ not in places_mod.TYPES:
        return typ + " " + name
    return ("共享 " if typ == "shared" else "远程 ") + name


# 说明行里“怎么改”的三个设置，只有这一份：fac run 打的、fac plan 打的、文档里说的都照它
HOWTO = "改法：FAC_LOCAL_RUN=on 只在本机；FAC_HOST=名 限定一处；FAC_PLACE_DENY=名,类型,* 禁去"
# 这些出局原因等一等不会自己变，要改设置或装东西；其余（资源、占用、冷却、让路、先来后到）等得到
NEVER_WAITS = ("没授权", "项目排除了", "差 工人", "差 构建", "仓库上不去", "只列不调度", "批处理只收", "远程驱动没接", "没有 ", RELAY_OUT, "任务书点名", "材料读不到", "整台都装不下",
               "已停用", "本机策略禁用")   # 场所停用、本机策略封 CLI：都是改设置的事，全部停用时也不傻等排队
TOO_BIG = "整台都装不下"
# 这两条出局原因等到 QUEUE_MAX 也不会自己变好：都是改设置的事（FAC_DISABLED_PLACES 去掉停用、FAC_BLOCKED_CLIS 放行）
SETTINGS_DEAD = ("已停用", "本机策略禁用")
SETTINGS_FIX = "改设置再派：FAC_DISABLED_PLACES 去掉停用的场所，FAC_BLOCKED_CLIS 放行这家 CLI"


def settings_dead(reasons):
    """这处的原因全是“停用/本机策略封了这家 CLI”：等不来，要改设置。混着别的（资源、占用）就不算——那些等得到。"""
    return bool(reasons) and all(r.startswith(SETTINGS_DEAD) for r in reasons)


def nowhere_fits(evaluations):
    """每一处要么嫌活太大、要么是设置上就不让去，其中有嫌大的：再等也没用，当场停。只是差工人、差工具的那处不算——装得下，装上或再探一次就能放，照旧排着。
    还有一种：一处也不剩，且每处的原因全是停用/本机策略封 CLI——这两条等到 QUEUE_MAX 也不会变，同样当场停。其余死因（没授权、项目排除、资源、占用）照旧排队。"""
    fixable = ("差 ", "没有 ")
    reasons = [ev.get("reasons") or [] for ev in evaluations]
    bad = [[r for r in rs if r.startswith(NEVER_WAITS) and not r.startswith(fixable)] for rs in reasons]
    if bad and all(bad) and any(r.startswith(TOO_BIG) for rs in bad for r in rs):
        return True
    return bool(reasons) and all(settings_dead(rs) for rs in reasons)


def no_fit_reason(evaluations):
    """一处也放不下、等也等不来时那半句话：哪几处停用/被本机策略挡着（只报这几条原因）。"""
    items = []
    for ev in evaluations:
        why = "、".join(dict.fromkeys(brief_reason(r) for r in ev.get("reasons") or [] if r.startswith(SETTINGS_DEAD))) or "出局"
        items.append("{}（{}）".format(place_label(ev["type"], ev["name"]), why))
    more = "等，共 {} 处".format(len(items)) if len(items) > 4 else ""
    return "、".join(items[:4]) + more


def brief_reason(text):
    """出局原因的摘要：括号里的数字明细留给 fac plan；“要 某键=yes”是改法，留着。"""
    if text.startswith("任务书点名"):
        return text   # 怎么办写在括号里（_ref/），不截
    head, sep, tail = text.partition("（")
    return text if sep and tail.startswith("要 ") and "=yes" in tail else head


def out_digest(evs):
    """没选上的几处怎么说法，分成两组：也能放（过得去、只是排在后面）只列名；出局的写原因，同一处去重，最多 6 处。
    返回 {"also": …, "out": …}，是说明行里那两段。"""
    ok = [place_label(x["type"], x["name"]) for x in evs if x.get("ok")]
    items = []
    for x in evs:
        if x.get("ok"):
            continue
        why = "、".join(dict.fromkeys(brief_reason(r) for r in x.get("reasons") or [])) or "出局"
        items.append("{}（{}）".format(place_label(x["type"], x["name"]), why))
    more = "等，共 {} 处".format(len(items)) if len(items) > 6 else ""
    return {"also": "也能放：" + "、".join(ok[:4]) + ("等" if len(ok) > 4 else "") if ok else "",
            "out": "、".join(items[:6]) + more}


def order_text(ev, req):
    """这处凭什么排在前头：插件场所的名次读它的 meta；其余按活的档（和 layer_for 同一套数）。"""
    t = tier(req)
    if ev["type"] not in places_mod.TYPES:
        key = "order." + ("build" if t == "build" else "worker" if t == "heavy" else "light")
        rank = (ev.get("plugin") or {}).get(key)
        if rank is not None:
            return "插件 meta 的 {}={}".format(key, rank)
    return TIER_TEXT[t]


def beat_text(ev, req, ranked):
    """同一档里凭什么压过排在后面的那处：猜的工具缺得少、已有工作区、空出核多、在跑件数更少、名字在前。它在更前的一档就返回空串。"""
    for other in ranked:
        if (other["name"], other["type"]) == (ev["name"], ev["type"]):
            continue
        mine, theirs = sort_key(ev, req), sort_key(other, req)
        if mine[0] != theirs[0]:
            break
        for i, text in enumerate(("猜的工具缺得少", "已有工作区", "空出核多", "在跑件数更少", "名字在前")):
            if mine[i + 1] != theirs[i + 1]:
                if mine[i + 1] > theirs[i + 1]:
                    return ""   # 排在别的能放场所后面（比如靠软亲和选上的），不能反过来说赢了它
                return "同档里比 {} {}".format(place_label(other["type"], other["name"]), text)
    return ""


def grant_text(ev, req, ctx):
    """这处靠哪项授权才用得上：本机不算迁移；其余看 migrate 的哪一行说“自动”（构建活不用）；插件、批处理另看 policy 的哪个键是 yes。"""
    typ, meta = ev["type"], ev.get("plugin") or {}
    if typ == "local":
        return "本机不用授权"
    got = []
    dec = (ctx.get("migrate") or {}).get(places_mod.auth_key(req.get("engine"))) or {}
    if req["kind"] != "build" and places_mod.migrate_decision(dec, typ, ev["name"]) == "自动":
        got.append("migrate 里“{} {} 自动”".format(places_mod.auth_key(req.get("engine")), next(k for k in (ev["name"], typ, "*") if k in dec)))
    if typ not in places_mod.TYPES:
        got += ["policy 里 {}=yes".format(k) for k in (meta.get("policy"), meta.get("repo")) if k]
        if relay_needed(meta, ctx):   # 靠中转才进得去的场所，授权这一段也点出来
            got.append("policy 里 {}=yes".format(places_mod.RELAY_KEY))
    if typ == "batch":
        got.append("policy 里 code-to-{}=yes".format(ev.get("conn") or ev["name"]))
    return "、".join(got) or ("构建活不算迁移，不用授权" if req["kind"] == "build" else "不用授权")


def say_line(sel, with_out=True):
    """选定场所后打的那一行：放哪、哪条规则、哪项授权、别处为什么出局、怎么改。"""
    why = sel.get("why") or {}
    parts = ["放置：" + place_label(sel["type"], sel["name"])] + [why[k] for k in ("note", "probe_note", "rule", "grant", "box", "also") if why.get(k)]
    if with_out:   # 别处都过得去就不写出局；一处别的都没有才说一声
        if why.get("out"):
            parts.append("出局：" + why["out"])
        elif not why.get("also"):
            parts.append("出局：没有别的场所")
    return "。".join(parts + [HOWTO])


def queue_line(last):
    """排队时打的那一行：第几位、在等什么。等空位等得来的和要改设置才进得去的分开写。"""
    wait, never = [], []
    for ev in last["evaluations"]:
        if ev.get("ok"):
            continue
        reasons = ev.get("reasons") or []
        (wait if any(not r.startswith(NEVER_WAITS) for r in reasons) else never).append("{}（{}）".format(
            place_label(ev["type"], ev["name"]), "、".join(dict.fromkeys(brief_reason(r) for r in reasons)) or "出局"))
    q = last.get("queue") or {}
    return "。".join(["排队：第 {} 位（共 {} 件在等）".format(q.get("pos", 0), q.get("total", 0))]
                    + (["在等空位：" + "、".join(wait)] if wait else []) + (["要改设置才进得去：" + "、".join(never)] if never else []))


def notice(text, fd=0):
    """排队提示两边都到：stderr 留档（fac 把它收进 placement.err，泵读它），fd 实时打给等结果的人。"""
    print(text, file=sys.stderr, flush=True)
    if fd:
        with os.fdopen(fd, "w", encoding="utf-8", closefd=False) as f:
            f.write(text + "\n")


def ui_hint(result):
    """要界面验收的活哪处都放不下时多说一句：能做界面验收的有几处。一处都没有是机器的问题（装 Chrome），有但放不下看上面各处的出局原因。"""
    # 项目排除了、没授权的场所装了 Chrome 也用不上，不算（本机常装着 Chrome，算进去就成了“只有 1 处……放不下”，误导）
    n = sum(1 for ev in result.get("evaluations") or [] if UI_LABEL in (ev.get("labels") or [])
            and not any(r.startswith(("项目排除了", "没授权")) for r in ev.get("reasons") or []))
    if n:
        return "只有 {} 处能做界面验收，此刻也放不下（原因见上）".format(n) + UI_FIX
    return "只有 0 处能做界面验收：给一处装上能跑的 Chrome，或用带桌面的 macOS" + UI_FIX


def mat_unreadable(result):
    """本机因为“材料读不到”出局的。读不到是定下的事，等也不会变：fac run 这时不排队、照 77 退，fac plan 照实说不派（两个说法只有这一处判）。"""
    rows = (result or {}).get("evaluations") or []
    if any(x["type"] == "local" and any(r.startswith("材料读不到") for r in x.get("reasons") or []) for x in rows):
        return True
    # 限定了只去远程（FAC_HOST）、点名的又是工作树外的路径：远程读不到也是定下的事，别当成“现在放不下”去排队
    return bool(rows) and not (result or {}).get("selected") and all(any(r.startswith(("材料读不到", "任务书点名")) for r in x.get("reasons") or []) for x in rows)


def human_plan(result, queue_ok=True):
    """各处为什么出局、决定去哪。queue_ok=False：调用方会当场退出、不排队，就不写“决定：排队”那一行。"""
    req = result["requirements"]
    lines = ["这件活：{}（{}，{}）要 cpu {} 核、内存 {}G{}".format(
        req.get("job", ""), req.get("engine", ""), req.get("role", ""), req["cpu"], req["mem"],
        ("、界面验收（" + req["ui"] + "）" if req.get("ui") else "") + ("、生图" if req.get("image") else ""))]
    if mat_text(req):
        lines.append(mat_text(req))
    lines += req.get("need_warn") or []
    lines += req.get("need_errors") or []
    if req.get("need_errors"):
        return "\n".join(lines + ["决定：不派（先把“需要：”行里不认识的词改掉或删掉，不用写）"])
    if req.get("ui_missing"):
        # 验收任务书没二选一、项目也没声明：不派，说清写哪一行
        return "\n".join(lines + [req["ui_missing"] + "。" + UI_ASK, "决定：不派（先在任务书写上这一行）"])
    for ev in result["evaluations"]:
        label = place_label(ev["type"], ev["name"])
        if ev.get("ok"):
            lines.append("{}：空出 cpu {:.1f}、内存 {:.1f}G{}{}".format(label, ev.get("free_cpu", 0), ev.get("free_mem", 0),
                                                                      "（工具按 {} 沙箱里探的算）".format(ev["box"]) if ev.get("box") else "（{}）".format(BOX_UNPROBED) if ev.get("box_unknown") else "",
                                                                      "（{}）".format(ev["probe_note"]) if ev.get("probe_note") else ""))
        else:
            lines.append("{}：{}".format(label, "；".join(ev.get("reasons") or []) or "出局"))
    sel = result.get("selected")
    if mat_unreadable(result):
        # 本机读不到材料等不来（fac run 这时不排队、照 77 退，远程选上了也不派）：不说排队，照实说不派、怎么办
        lines.append("决定：不派：材料读不到（等也不会变，不排队；" + MAT_FIX + "）")
    elif sel:
        target = "local" if sel["type"] == "local" else (sel["type"] + ":" + sel["name"] if sel["type"] not in places_mod.TYPES else "host:" + sel["name"])
        lines.append("决定：" + target)
        lines.append(say_line(sel, with_out=False))   # 各处为什么出局上面逐处写全了，这里只说规则、授权和改法
    else:
        if queue_ok:
            lines.append("决定：排队（各处都放不下，30 秒后重估）")
        if req.get("ui"):
            lines.append(ui_hint(result))
    return "\n".join(lines)


def target_label(sel):
    """这件活落在哪：本机 local；仓库自己的远程场所写场所名；插件场所写 <类型>:<名>（cost.jsonl 的 host 就是它）。"""
    if sel["type"] == "local":
        return "local"
    return sel["type"] + ":" + sel["name"] if sel["type"] not in places_mod.TYPES else sel["name"]


def wait_place(args):
    started = time.time()
    pid = os.getpid()
    ticket = {"job": args.job, "engine": args.engine, "pid": pid, "proc_start": process_start(pid), "created": started, "places": []}
    project = os.path.basename(os.path.abspath(args.root))
    ticket["project"] = project
    inherited = inherit_created(args.job, args.engine, project, started)
    if inherited is not None:
        ticket["created"] = inherited   # 排队票续命：上次排到一半进程没了（10 分钟内），不从头排
    poll = float(os.environ.get("FAC_QUEUE_POLL", args.poll))
    maximum = float(os.environ.get("FAC_QUEUE_MAX", args.max_wait))
    last = None
    shown = ""
    try:
        while True:
            last = place(args.root, args.job, args.engine, args.role, args.brief, register=True, kind=args.kind,
                         only=args.only, local_only=args.local_only, engine_present=not args.no_engine,
                         fresh=True, ticket=ticket, owner_pid=args.owner_pid, note=args.note, wt=args.wt)
            if last["requirements"].get("need_errors"):
                # “需要：”写了不认识的词：不排队、不派，说清改哪个词就退
                print(human_plan(last), file=sys.stderr)
                print("没派出去：任务书的“需要：”行里有不认识的词。改掉或删掉那个词再派", file=sys.stderr)
                return 2
            if last["requirements"].get("ui_missing"):
                # 验收任务书没二选一、项目也没声明：不排队、不派，说清写哪一行就退
                print(human_plan(last), file=sys.stderr)
                print("没派出去：" + UI_ASK, file=sys.stderr)
                return 2
            if last.get("held"):
                # 同名活上次没收干净留下的保留占用不会过期：接着循环只会空等到超时。当场停下（恢复命令由 fac run 打）
                h = last["held"][0]
                print("没派出去：这件活上次没收干净（{}），{} 的占用还保留着（{}），重派只会排队空等。先恢复再重派".format(
                    h.get("held"), h.get("place"), h.get("file")), file=sys.stderr)
                return 74
            if not last.get("evaluations"):
                print("没派出去：没有这个场所，或收窄后一处也不剩", file=sys.stderr)
                return 2
            # 任务书点名的材料在本机读不到：等不来，不排队。没登记、没占位，说清哪一条、怎么办，照材料读不到的退出码退
            if mat_unreadable(last):
                print(human_plan(last), file=sys.stderr)
                print("没派出去：任务书点名的材料在本机读不到。" + MAT_FIX, file=sys.stderr)
                return MAT_RC
            if last.get("selected"):
                sel = last["selected"]
                sel["queued_s"] = int(time.time() - started)
                sel["host"] = target_label(sel)
                sel["say"] += "；细看 fac plan {} {} {}".format(args.job, args.engine, args.role)
                print(json.dumps({"ok": True, "selected": sel, "requirements": last["requirements"]}, ensure_ascii=False, sort_keys=True))
                return 0
            if nowhere_fits(last["evaluations"]):
                big = any(r.startswith(TOO_BIG) for ev in last["evaluations"] for r in ev.get("reasons") or [])
                # 当场退出、不排队：plan 里别再写一句“决定：排队”（装不下那条照旧，别处测试看着它）
                print(human_plan(last) if big else human_plan(last, queue_ok=False), file=sys.stderr)
                if big:
                    print("没派出去：要 cpu {:g} 核、内存 {:g}G，没有一处整台装得下，排队也等不来。改任务书的“资源：”一行".format(
                        last["requirements"]["cpu"], last["requirements"]["mem"]), file=sys.stderr)
                else:
                    # 全是停用/本机策略封 CLI：等 QUEUE_MAX 也不会变好，当场退 2，说清是哪几处、改哪个设置
                    print("没派出去：{}，排队也等不来。{}".format(no_fit_reason(last["evaluations"]), SETTINGS_FIX), file=sys.stderr)
                return 2
            if os.environ.get("FAC_NO_QUEUE"):
                # 自检和紧急替身用：显式说不要排队时退回本机，不让测试真等。正常派工不设这个键。
                rows = [x for x in last["evaluations"] if x["type"] == "local"]
                if rows:
                    ev = rows[0]
                    sel = {"name": ev["name"], "type": ev["type"], "conn": ev["conn"], "group": "", "queued_s": int(time.time() - started), "host": "local"}
                    sel["why"] = dict({"note": (args.note + "；" if args.note else "") + "设了 FAC_NO_QUEUE，不等，直接放本机", "grant": "授权：本机不用授权"},
                                      **out_digest([x for x in last["evaluations"] if x is not ev]))
                    sel["say"] = say_line(sel)
                    with lease_lock():
                        row = {"kind": "worker", "cpu": last["requirements"]["cpu"], "mem": last["requirements"]["mem"], "pid": args.owner_pid or os.getpid(),
                               "proc_start": process_start(args.owner_pid or os.getpid()), "ts": time.time(), "remote_pid": "", "job": args.job,
                               "engine": args.engine, "role": args.role, "project": last["project"], "root": os.path.abspath(args.root),
                               "place": ev["name"], "place_type": ev["type"], "conn": ev["conn"], "group": ""}
                        try:
                            sel["lease_file"] = write_lease(row)
                        except OSError:
                            pass
                    print(json.dumps({"ok": True, "selected": sel, "requirements": last["requirements"], "forced": True}, ensure_ascii=False, sort_keys=True))
                    return 0
            # 排队提示：头一回和内容变了才打。stderr 留档，args.notice_fd（fac 把自己的 stderr 存在那儿）实时给人看
            line = queue_line(last) + "，{} 秒后再看，最多等 {} 分钟".format("{:g}".format(poll), int(maximum / 60))
            if line != shown:
                shown = line
                notice(line, args.notice_fd)
            if time.time() - started >= maximum:
                print(human_plan(last), file=sys.stderr)
                # 最后一行必须一眼看出没派出去：主幕僚只看末尾，以前退出码又是 0，空等过一小时
                print("没派出去：排队超过 {} 分钟，各处都放不下".format(int(maximum / 60)), file=sys.stderr)
                return 75
            time.sleep(poll)
    finally:
        if ticket.get("file"):
            try:
                os.unlink(ticket["file"])
            except OSError:
                pass


# ── 边界闸：给人看的文字、从文件读数、删和拷回，各走一个入口（全仓只此一份，别处绕开的逐条列在自检名单里） ──
_ANSI_RE = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)|[@-Z\\-_])|\x9b[0-?]*[ -/]*[@-~]")


def safe_text(value, keep_newlines=True):
    """给人看的文字去掉控制字符和 ANSI 转义序列：换行保留（keep_newlines），制表换成空格，别的控制字符（ESC、退格、清屏、C1、行分隔符）删掉。"""
    s = _ANSI_RE.sub("", str(value if value is not None else ""))
    s = s.replace("\r\n", "\n")
    out = []
    for ch in s:
        o = ord(ch)
        if ch == "\n":
            if keep_newlines:
                out.append(ch)
        elif ch == "\t":
            out.append(" ")
        elif o < 32 or 0x7f <= o <= 0x9f or ch in "\u2028\u2029":
            continue
        else:
            out.append(ch)
    return "".join(out)


clean_text = safe_text   # 有人按旧名字叫：同一份写法


def parse_uint(value, default=None):
    """一个值只收非负整数（十进制数字串），别的当没有（返回 default）。不把文件里的字拿去算账、展开。"""
    if isinstance(value, bool):
        return default
    if isinstance(value, int):
        return value if value >= 0 else default
    s = str(value if value is not None else "").strip()
    return int(s) if re.fullmatch(r"[0-9]+", s) else default


def read_uint_text(text, col=1, default=None, last=False):
    """从一段文字里取第 col 列（从 1 起）：只收非负整数，别的当没有。"""
    lines = [x for x in str(text if text is not None else "").splitlines() if x.strip()]
    if last:
        lines = list(reversed(lines))
    for line in lines:
        parts = line.split()
        if len(parts) >= col:
            v = parse_uint(parts[col - 1], None)
            if v is not None:
                return v
            if not last:
                return default
    return default


def read_uint(path, col=1, default=None, last=False):
    """从文件里读一个非负整数（文件读不到、写坏、不是纯数字都当没有，返回 default）。全仓从文件读数只走这个。"""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return read_uint_text(f.read(), col=col, default=default, last=last)
    except OSError:
        return default


def _under(p, d):
    return p == d or p.startswith(d.rstrip(os.sep) + os.sep)


def boundary_roots(root, remote=False):
    """删和拷回只许落在这些真路径里：本项目 _tmp、.factory；remote=True 时再加工厂自己的远程目录（~/fac/out/<活名>、~/fac/work/<活名>、/tmp/fac-<uid>/<活名>，由远程驱动用）。"""
    rr = os.path.realpath(os.path.abspath(root or "."))
    out = [os.path.join(rr, "_tmp"), os.path.join(rr, ".factory")]
    if remote:
        hr = os.path.realpath(os.path.expanduser("~"))
        out += [os.path.join(hr, "fac", "out"), os.path.join(hr, "fac", "work"),
                os.path.join(os.path.realpath("/tmp"), "fac-%d" % os.getuid())]
    return out


def _is_git_ro_helper(cmdline):
    """只读的 git 后台助手（和 drivers/remote.sh 的 githelper 同一认法）：git cat-file --batch…、git check-ignore … --stdin…，
    git 可以带绝对路径；别的（git commit、git status、bash、python3…）都不算。cmdline 是参数列表、/proc/<pid>/cmdline 那样的
    NUL 分隔串，或 ps 打的那一行。云端机器的自带服务看到新克隆就往里放这些助手，一停几个小时，只读对象，不是工人"""
    if isinstance(cmdline, (bytes, bytearray)):
        cmdline = bytes(cmdline).replace(b"\0", b" ").decode("utf-8", "replace")
    elif not isinstance(cmdline, str):
        cmdline = " ".join(str(x) for x in cmdline)
    a = cmdline.split()
    if len(a) < 3 or os.path.basename(a[0]) != "git":
        return False
    if a[1] == "cat-file":
        return a[2].startswith("--batch")
    if a[1] == "check-ignore":
        return any("--stdin" in x for x in a[2:])
    return False


def _proc_cwds():
    """所有进程的工作目录（真路径），停在里面的只读 git 后台助手不算（_is_git_ro_helper），不然已合并、临时的工作树删不掉；
    命令行读不到的不知道是什么，照算。有 /proc 用 /proc，没有（macOS）用 lsof 和 ps；两样都列不出东西就返回 None（看不清，按有人在用算）。"""
    me = str(os.getpid())
    if os.path.isdir("/proc/self"):
        out = []
        try:
            names = os.listdir("/proc")
        except OSError:
            return None
        if me not in names:
            return None   # 替身 /proc 读不到自己：看不清，别当没人用
        for n in names:
            if not n.isdigit():
                continue
            try:
                c = os.readlink("/proc/%s/cwd" % n)
            except OSError:
                continue
            try:
                with open("/proc/%s/cmdline" % n, "rb") as f:
                    helper = _is_git_ro_helper(f.read())
            except OSError:
                helper = False
            if helper:
                continue
            out.append(os.path.realpath(c[:-10] if c.endswith(" (deleted)") else c))
        return out
    lsof = shutil.which("lsof") or next((p for p in ("/usr/sbin/lsof", "/usr/bin/lsof") if os.path.isfile(p)), "")
    if not lsof:
        return None
    try:
        p = subprocess.run([lsof, "-a", "-d", "cwd", "-Fpn"], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return None
    rows, pids, pid = [], set(), ""
    for line in (p.stdout or "").splitlines():
        if line.startswith("p"):
            pid = line[1:]
            pids.add(pid)
        elif line.startswith("n") and line[1:]:
            rows.append((pid, line[1:]))
    if not pids:
        return None   # lsof 什么都没列出来：看不清，留着
    # 命令行一次问全（ps -axo pid=,command=，输出不是终端时参数不截断）；ps 问不到就一条都不跳过
    cmds = {}
    try:
        q = subprocess.run(["ps", "-axo", "pid=,command="], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        q = None
    for line in ((q.stdout if q else "") or "").splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and parts[0].isdigit():
            cmds[parts[0]] = parts[1]
    out = [os.path.realpath(c) for pid, c in rows if not (pid in cmds and _is_git_ro_helper(cmds[pid]))]
    # lsof 有时不列自己；自己此刻的 cwd 是知道的，补上，别把能看清的当成看不清
    try:
        out.append(os.path.realpath(os.getcwd()))
    except OSError:
        pass
    return out


def _proc_ppid(pid):
    """父进程号，读不到给 0。Linux 读 /proc/<pid>/stat（进程名里可能有空格和括号，取最后一个 ) 以后的）；别的系统问 ps"""
    if os.path.isdir("/proc/self"):
        try:
            with open("/proc/%s/stat" % pid, "rb") as f:
                st = f.read()
        except OSError:
            return 0
        rest = st[st.rfind(b")") + 2:].split()
        return parse_uint(rest[1].decode("ascii", "replace"), 0) if len(rest) > 1 else 0
    try:
        p = subprocess.run(["ps", "-o", "ppid=", "-p", str(pid)], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return 0
    a = (p.stdout or "").split()
    return parse_uint(a[0], 0) if a else 0


def _my_ancestors():
    """自己和一路向上的父进程（字符串进程号）。问到 1 或读不到为止；最多 64 层，防成环"""
    out, pid = set(), os.getpid()
    for _ in range(64):
        out.add(str(pid))
        if pid <= 1:
            break
        pid = _proc_ppid(str(pid))
    return out


def _proc_cmdlines():
    """所有进程的命令行 {进程号: 参数串}：有 /proc 读 /proc/<pid>/cmdline（NUL 换成空格），没有（macOS）问 ps -axo pid=,args=。
    单个进程读不到（别的用户的、刚退出的、内核线程）跳过；整个问不到返回 None——命令行这一路没证据，不替别的路下结论"""
    out = {}
    if os.path.isdir("/proc/self"):
        try:
            names = os.listdir("/proc")
        except OSError:
            return None
        for n in names:
            if not n.isdigit():
                continue
            try:
                with open("/proc/%s/cmdline" % n, "rb") as f:
                    c = f.read().replace(b"\0", b" ").decode("utf-8", "replace").strip()
            except OSError:
                continue
            if c:
                out[n] = c
        return out
    try:
        p = subprocess.run(["ps", "-axo", "pid=,args="], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return None
    for line in (p.stdout or "").splitlines():
        a = line.strip().split(None, 1)
        if len(a) == 2 and a[0].isdigit():
            out[a[0]] = a[1]
    return out


def _cmdline_hits(cmdline, path):
    """命令行里有没有把这个目录当路径用：目录本身或它下面的东西（后面是结尾、/ 或别的分隔符）。
    “键=路径”“--选项 路径”“路径/子文件”都算；只差后缀的兄弟目录（/x/wt-ab）、同名文件（/x/wt-a.txt）不算"""
    i = cmdline.find(path)
    while i >= 0:
        j = i + len(path)
        before_ok = i == 0 or not (cmdline[i - 1].isalnum() or cmdline[i - 1] in "_.-/")
        after_ok = j == len(cmdline) or not (cmdline[j].isalnum() or cmdline[j] in "_-.")
        if before_ok and after_ok:
            return True
        i = cmdline.find(path, i + 1)
    return False


def path_in_use(root, real, skip_pid=0, skip_out=""):
    """这个目录/文件现在是不是在用：在用或看不清都返回一句人话，没用返回空串。
    skip_out：一件活的 out 目录——它自己的在跑登记不算在用（驱动拉回时清的就是这件活上一轮的证据，登记的是正在收尾的它自己）。"""
    rr = os.path.realpath(os.path.abspath(root or "."))
    so = os.path.realpath(os.path.abspath(skip_out)) if skip_out else ""
    # 本项目正在跑的活：running/* 记着 pid、工作树、out 目录；pump 状态里还有 inflight
    try:
        names = os.listdir(os.path.join(rr, "_tmp", "factory", "running"))
    except OSError:
        names = []
    for n in names:
        try:
            with open(os.path.join(rr, "_tmp", "factory", "running", n), encoding="utf-8", errors="replace") as f:
                parts = f.read().rstrip("\n").split("\t")
            pid = parse_uint(parts[0] if parts else "", 0)
            if not pid or pid == os.getpid() or (skip_pid and pid == int(skip_pid)):
                continue
            try:
                os.kill(pid, 0)
            except OSError:
                continue
            if so and len(parts) > 4 and parts[4] and os.path.realpath(parts[4]) == so:
                continue
            out_real = os.path.realpath(parts[4]) if len(parts) > 4 and parts[4] else ""
            for i in (3, 4):
                if len(parts) > i and parts[i]:
                    rp = os.path.realpath(parts[i])
                    if _under(rp, real):
                        return "在用：进程 %d（%s）还在这件活里" % (pid, n)
                    if _under(real, rp):
                        # 登记在仓根 rr 本身（根仓巡园/只读调研）不占 rr/_tmp/ 下独立的子工作树或证据目录；
                        # 目标就是 rr 本身、或恰好等于/包含这件活的 out 目录，照旧拦
                        in_tmp = real != rr and (
                            _under(real, os.path.join(rr, "_tmp"))
                            or _under(real, os.path.join(rr, ".factory", "pump"))
                        )
                        hits_out = bool(out_real) and _under(out_real, real)
                        if not (rp == rr and in_tmp and not hits_out):
                            return "在用：进程 %d（%s）还在这件活里" % (pid, n)
        except OSError:
            continue
    # 进程当前工作目录在里面也算在用（只读 git 后台助手不算，见 _proc_cwds）；没有 /proc 也没有 lsof 就是看不清，留着
    cw = _proc_cwds()
    if cw is None:
        return "看不清有没有进程在用（没有 /proc，也没有 lsof）"
    for c in cw:
        if c and _under(c, real):
            return "在用：有进程的工作目录在里面"
    # 命令行里带着这个目录的别的活进程也算在用（会话、编辑器、按路径起的工人）：cwd 不在里面也拦。自己和祖先链不算——祖先就是来收拾它的这条命令；
    # 只读 git 后台助手不算（同上）。命令行问不到就没有这一路的证据，不替上面 cwd 那路下结论
    rp = os.path.realpath(real)
    try:
        cmds = _proc_cmdlines() or {}
        anc = _my_ancestors() if cmds else set()
        for pid, c in cmds.items():
            if pid in anc or _is_git_ro_helper(c):
                continue
            if _cmdline_hits(c, real) or (rp != real and _cmdline_hits(c, rp)):
                return "在用：进程 %s 的命令行里有这个目录（%s）" % (pid, c[:120])
    except Exception:
        pass   # 容器、受限环境里 /proc 读一半断掉：查不到不崩，当这一路没证据
    return ""


def guard_path(root, path, op="delete", remote=False, skip_pid=0, skip_out=""):
    """删和拷回走同一个函数：取真路径，必须在本项目 _tmp、.factory 或工厂自己的远程目录里；在用的、看不清的留着。
    返回 (行不行, 真路径, 为什么不行/留着的说明)。op：delete 删除，copy 拷回/写入。"""
    if op not in ("delete", "copy", "copy-back", "write"):
        return False, "", "不认识的动作：%s" % op
    p = os.path.abspath(str(path or ""))
    if not path:
        return False, "", "路径为空"
    real = os.path.realpath(p)
    roots = boundary_roots(root, remote=remote)
    if not any(_under(real, d) for d in roots):
        return False, real, "不在本项目 _tmp、.factory 或工厂自己的远程目录里（真路径 %s）" % real
    if op == "delete":
        why = path_in_use(root, real, skip_pid=skip_pid, skip_out=skip_out)
        if why:
            return False, real, why
        # 目标本身是软链接：删链接不删目标，但说不清它指哪就留着（远程删目录那套也不碰软链接）
        if os.path.islink(p):
            return False, real, "是软链接，删下去会删到别处：%s" % p
    return True, real, ""


def guard_remove(root, path, skip_pid=0, skip_out=""):
    """按 guard_path 核过再删。返回 (删没删成, 说明)。不存在当成功。"""
    if not os.path.lexists(path):
        return True, ""
    ok, real, why = guard_path(root, path, "delete", skip_pid=skip_pid, skip_out=skip_out)
    if not ok:
        return False, why
    try:
        if os.path.islink(path):
            os.unlink(path)
        elif os.path.isdir(path):
            shutil.rmtree(path)
        else:
            os.unlink(path)
        return True, ""
    except OSError as e:
        return False, "删不掉：%s" % e


def guard_write(root, path):
    """拷回/写入前的核对（和删除同一个 guard_path）。返回 (行不行, 真路径, 说明)。"""
    return guard_path(root, path, "copy")


def add_common(p):
    p.add_argument("--root", required=True)
    p.add_argument("--job", required=True)
    p.add_argument("--engine", required=True)
    p.add_argument("--role", default="作者")
    p.add_argument("--brief", required=True)
    p.add_argument("--kind", default="worker", choices=("worker", "build"))
    p.add_argument("--only", default="")
    p.add_argument("--local-only", action="store_true")
    p.add_argument("--no-engine", action="store_true")
    p.add_argument("--owner-pid", type=int, default=0)
    p.add_argument("--note", default="")
    p.add_argument("--notice-fd", type=int, default=0)
    p.add_argument("--wt", default="")   # 本活的工作树：任务书点名它里面的路径不算外部


def main(argv):
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("plan")
    add_common(p)
    p = sub.add_parser("place")
    add_common(p)
    p.add_argument("--register", action="store_true")
    p = sub.add_parser("wait")
    add_common(p)
    p.add_argument("--poll", type=float, default=QUEUE_POLL)
    p.add_argument("--max-wait", type=float, default=QUEUE_MAX)
    p = sub.add_parser("capfull")   # fac next 选人前问：哪些家同时上限满了（一行一个名字）
    p.add_argument("--root", default="")
    p = sub.add_parser("cooldown")
    p.add_argument("--place", required=True)
    p.add_argument("--project", required=True)
    p.add_argument("--seconds", type=int, default=600)
    p.add_argument("--reason", default="启动失败")
    p.add_argument("--check-log", default="")   # fac run 的 push/prepare/start 失败：先按同一个判断看要不要冷却
    p.add_argument("--root", default="")
    p.add_argument("--stage", default="")
    p.add_argument("--rc", type=int, default=None)
    p = sub.add_parser("release")
    p.add_argument("--path", required=True)
    p.add_argument("--pid")
    p = sub.add_parser("tools")   # fac run 问这件活明写要的构建工具，交给远程驱动的 prepare 去核对
    p.add_argument("--root", required=True)
    p.add_argument("--brief", required=True)
    p.add_argument("--role", default="作者")
    p = sub.add_parser("needs")   # fac add / 泵收活时问：“需要：”里有没有不认识的词（不在工具名单、界面二选一，也没登记过）
    p.add_argument("--root", required=True)
    p.add_argument("--brief", required=True)
    p = sub.add_parser("boxput")   # fac run 在驱动的 prepare 之后调：远程沙箱里探到的（标准输入里那行 FACBOXJSON）记进缓存
    for k in ("place", "engine", "script"):
        p.add_argument("--" + k, required=True)
    p.add_argument("--type", default="host")
    p.add_argument("--conn", default="")
    p.add_argument("--need", default="")   # 这件活明写要的构建工具。非空、这家工人又实现了 --probe 时，没有一行有效的结果就不算过（退出 1），fac run 当 prepare 失败
    p = sub.add_parser("material")   # fac run 问任务书点名的材料：FAC_RO_PATHS 只读挂哪些（RO 一行一个）、推到远程并在 prepare 里核的提交和分支（JSON 一行）
    for k in ("root", "job", "brief"):
        p.add_argument("--" + k, required=True)
    p.add_argument("--wt", default="")
    p = sub.add_parser("ui")   # fac accept 建验收工作树之前先问：这件验收要不要界面定了没有
    p.add_argument("--root", required=True)
    p.add_argument("--brief", required=True)
    p = sub.add_parser("placetype")   # fac sweep 用：这个名字的场所是哪一类（local 是本机；没登记的名字打空行，由 fac run 去说没有这个场所）
    p.add_argument("--name", required=True)
    p = sub.add_parser("held")   # 同名活有没有保留着的占用：有一行 JSON（登记各项加这处由谁驱动），没有退出 1；--all 列出全部保留的占用，一行一个
    p.add_argument("--root", required=True)
    p.add_argument("--job", default="")
    p.add_argument("--engine", default="")
    p.add_argument("--all", action="store_true")
    p = sub.add_parser("hold")   # 标保留：驱动和 fac run 都走它，--wt/--tmo/--role 记进登记，fac health 拼恢复命令用
    p.add_argument("--path", required=True)
    p.add_argument("--why", required=True)
    p.add_argument("--wt", default="")
    p.add_argument("--tmo", default="")
    p.add_argument("--role", default="")
    p.add_argument("--remote-dir", default="")   # 远程目录还留着时记下它在哪（fac health 写明）
    p.add_argument("--saved-ref", default="")   # 取回的提交存在本机哪个引用（本机工作树没了时）
    p.add_argument("--saved-sha", default="")
    p.add_argument("--saved-patch", default="")   # 没提交的改动存成补丁的路径
    p.add_argument("--left-note", default="")
    p.add_argument("--woke-ref", default="")   # 已经叫醒过主控的引用（只叫一次）
    p.add_argument("--idle", action="store_true")   # 工人确认停了才带
    p = sub.add_parser("safe-text")   # 给人看的文字走同一个函数去掉控制字符（换行保留）：标准输入到标准输出，给 shell 用
    p = sub.add_parser("read-uint")   # 从文件或 --text 里读非负整数：读不到或写坏退 1，不打数
    p.add_argument("--text", default=None)
    p.add_argument("--col", type=int, default=1)
    p.add_argument("--last", action="store_true")
    p.add_argument("path", nargs="?")
    p = sub.add_parser("guard")   # 删和拷回走同一个函数：--op delete 删除（--apply 真删），--op copy 核拷回目标
    p.add_argument("--root", required=True)
    p.add_argument("--op", default="delete")
    p.add_argument("--path", required=True)
    p.add_argument("--apply", action="store_true")
    p.add_argument("--remote", action="store_true")
    p.add_argument("--skip-pid", type=int, default=0)   # 这件活自己的 run 进程：它登记的 running 不算把旧证据当“在用”留下
    p.add_argument("--skip-out", default="")   # 同上，按这件活的 out 目录认（驱动是 fac 另起的进程，拿不到 fac 的进程号）
    args = ap.parse_args(argv)
    if args.cmd == "safe-text":
        sys.stdout.write(safe_text(sys.stdin.buffer.read().decode("utf-8", "replace")))
        return 0
    if args.cmd == "read-uint":
        if args.text is not None:
            n = read_uint_text(args.text, col=args.col, default=None, last=args.last)
        elif args.path:
            n = read_uint(args.path, col=args.col, default=None, last=args.last)
        else:
            return 1
        if n is None:
            return 1
        print(n)
        return 0
    if args.cmd == "guard":
        if args.op == "delete" and args.apply:
            ok, real, why = guard_path(args.root, args.path, "delete", remote=args.remote, skip_pid=args.skip_pid, skip_out=args.skip_out)
            if ok:
                ok, why = guard_remove(args.root, args.path, skip_pid=args.skip_pid, skip_out=args.skip_out)
            if not ok:
                print(why, file=sys.stderr)
                return 1
            return 0
        ok, real, why = guard_path(args.root, args.path, args.op, remote=args.remote)
        if not ok:
            print(why, file=sys.stderr)
            return 1
        print(real)
        return 0
    if args.cmd == "release":
        return 0 if release_lease(args.path, args.pid) else 1
    if args.cmd == "placetype":
        # local（fac run 也认这个写法）就是本机；别的按登记里的名字找，同名几类的都打出来（一行一类）。没登记的不在这儿报错
        rows = places_mod.read_places()
        types = ["local"] if args.name == "local" else sorted({x["type"] for x in rows if x["name"] == args.name})
        for t in types:
            print(t)
        return 0
    if args.cmd == "capfull":
        for n in cap_full_engines(root=args.root or None):
            print(n)
        return 0
    if args.cmd == "material":
        saved = os.environ.pop("FAC_NO_MATERIAL_CHECK", None)
        try:
            n = len(mat_items(brief_materials(args.root, args.job, args.brief, args.wt)))   # 数材料不看绕闸：点了材料又写 FAC_NO_MATERIAL_CHECK 的，fac run 要记一笔
            if saved is not None:
                os.environ["FAC_NO_MATERIAL_CHECK"] = saved
            mat = brief_materials(args.root, args.job, args.brief, args.wt)
        except (UnicodeDecodeError, OSError, ValueError, KeyError, IndexError) as e:
            # 没核成就是没核：退非 0，fac run 拒派、带出这一行原文，不当成没有材料
            print("材料核对没跑起来，没核成（任务书 {} 读不成：{}）".format(args.brief, e), file=sys.stderr)
            return 1
        print("材料数={}".format(n))
        for x in ro_paths(mat):
            print("RO\t" + x)
        print("JSON\t" + json.dumps({"commits": mat["commits"], "branches": mat["branches"]}, ensure_ascii=False))
        hint = mat_hint(args.root, args.job, args.brief, args.wt)
        if hint:
            print("HINT\t" + hint)
        return 0
    if args.cmd == "ui":
        need, why = ui_need(args.root, args.brief, "验收")
        if need is None:
            print(why + "。" + UI_ASK, file=sys.stderr)
            return 2
        return 0
    if args.cmd == "hold":
        with lease_lock():
            return 0 if hold_lease(args.path, args.why, idle=args.idle, wt=args.wt, tmo=args.tmo, role=args.role,
                                   remote_dir=args.remote_dir, saved_ref=args.saved_ref, saved_sha=args.saved_sha,
                                   saved_patch=args.saved_patch, left_note=args.left_note, woke_ref=args.woke_ref) else 1
    if args.cmd == "held":
        project = os.path.basename(os.path.abspath(args.root))
        if getattr(args, "all", False):
            with lease_lock():
                rows = [x for x in active_leases(read_leases()) if x.get("held")]
            for row in rows:
                row = {k: v for k, v in row.items() if k != "lease_name"}
                row.update(driver_for(row.get("place_type", "")))
                print(json.dumps(row, ensure_ascii=False, sort_keys=True))
            return 0
        with lease_lock():
            rows = own_held(active_leases(read_leases()), project, args.job, args.engine)
        if not rows:
            return 1
        row = {k: v for k, v in rows[0].items() if k != "lease_name"}
        row.update(driver_for(row.get("place_type", "")))
        print(json.dumps(row, ensure_ascii=False, sort_keys=True))
        return 0
    if args.cmd == "needs":
        errs = need_errors(args.brief, args.root)
        for e in errs:
            print(e, file=sys.stderr)
        return 2 if errs else 0
    if args.cmd == "tools":
        print(" ".join(requirements(args.root, args.brief, args.role)["tools"]))
        return 0
    if args.cmd == "boxput":
        line = next((x for x in sys.stdin.read().splitlines() if x.startswith(places_mod.BOX_JSON_MARK)), "")
        try:
            res = json.loads(line[len(places_mod.BOX_JSON_MARK):])
        except ValueError:
            res = None
        if isinstance(res, dict):
            places_mod.box_put(args.place, args.conn, args.type, args.engine, res, places_mod.file_sig(args.script))
        # 闸：要构建工具、这家工人又实现了 --probe 的，结果得是一行探到了的（state=ok、带工具事实）。没打、打的不成 JSON、说没探起来，都不算过
        valid = isinstance(res, dict) and res.get("state") == "ok" and isinstance(res.get("facts"), dict) and bool(res["facts"])
        return 1 if args.need.strip() and places_mod.engine_probes(args.script) and not valid else 0
    if args.cmd == "cooldown":
        if getattr(args, "check_log", ""):
            try:
                with open(args.check_log, encoding="utf-8", errors="replace") as f:
                    log_text = f.read()
            except OSError:
                log_text = ""
            verdict = places_mod.stage_failure_verdict(args.place, log_text, args.rc, args.root, args.stage)
            if not verdict.get("cool"):
                print(verdict.get("note") or places_mod.MASTER_SLOW_NOTE)
                return 3
        mark_cooldown(args.place, args.project, args.seconds, args.reason)
        return 0
    if args.cmd == "wait":
        return wait_place(args)
    result = place(args.root, args.job, args.engine, args.role, args.brief, register=(args.cmd == "place" and args.register),
                   kind=args.kind, only=args.only, local_only=args.local_only, engine_present=not args.no_engine, fresh=False, note=args.note, wt=args.wt)
    if args.cmd == "plan":
        result["requirements"]["job"] = args.job
        result["requirements"]["engine"] = args.engine
        result["requirements"]["role"] = args.role
        print(human_plan(result))
        return MAT_RC if mat_unreadable(result) else 0 if result.get("selected") else 1   # 材料读不到照 fac run 的 77 退
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    return 0 if result.get("selected") else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
