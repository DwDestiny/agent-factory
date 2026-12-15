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
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import places as places_mod  # noqa: E402

CFG = places_mod.CFG
HERE = os.path.dirname(os.path.abspath(__file__))
QUEUE_POLL = 30
QUEUE_MAX = 3600
STARTING_MEM_S = 120
# 工人活的 CPU：起步这么多秒按登记全扣，之后按登记的这个比例扣（机器实测占用更高就按实测，见 free_detail）。
# 依据（2026-12-15，9 个项目 793 件活的账）：作者活登记 2 核，平均用量中位 0.15 到 0.41 核、九成不到 0.91 核，大半时间在等模型；
# 一直按登记扣，机器七成闲着也排队。构建活照登记扣到底
STARTING_CPU_S = 300
SETTLED_CPU_SHARE = 0.45
# 账号并发上限（用户 2026-12-14）：devin 在自己机器上同时最多 6 个；zcode 不设，交给资源。
# 插件 meta 写 account_cap=no 的场所（借来的别家机器）不算进来。要改就配 FAC_CAP_<工人>=N（环境变量或这台机器的 ~/.config/factory/config；账号并发是机器级的，项目 config 里写了不算）。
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
    """进程启动时间。Linux 用 /proc 的 boot 后滴答数；别的系统用 ps 的启动时间文本。"""
    pid = int(pid)
    stat = "/proc/{}/stat".format(pid)
    try:
        with open(stat, encoding="utf-8") as f:
            text = f.read()
        return text[text.rfind(")") + 2:].split()[19]
    except (OSError, IndexError):
        pass
    try:
        p = subprocess.run(["ps", "-o", "lstart=", "-p", str(pid)], capture_output=True, text=True, timeout=3)
        return " ".join((p.stdout or "").split())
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


def hold_lease(path, why, **extra):
    """标保留：远程还有没回本机的东西（拉回失败、重派保护拦下）。带 held 的登记不会过期，只有恢复命令核对通过后释放。
    extra（工作树、时限、角色）记进登记，fac health 拼恢复命令要用；已经有了的不覆盖。"""
    row = read_json_line(path)
    if row is None:
        return False
    row["held"] = why
    row.setdefault("held_ts", int(time.time()))
    for k, v in extra.items():
        if v:
            row.setdefault(k, v)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, path)
    return True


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


def free_detail(facts, leases, now=None):
    """预留口径唯一出处。CPU 取实测占用和预留合计的大者，跑稳的工人活预留打折（STARTING_CPU_S、SETTLED_CPU_SHARE）；内存只扣登记不满 120 秒、还没起来的预留。
    返回 (cpu 空出, mem 空出, 明细)，明细给 plan 写清每一项怎么扣的。"""
    now = time.time() if now is None else now
    total_cpu = _f((facts or {}).get("cpu"), 0.0)
    probe_free_cpu = _f((facts or {}).get("loadfree"), total_cpu)
    measured_used = max(0.0, total_cpu - probe_free_cpu)
    mem_total_free = _f((facts or {}).get("memfree"), 0.0)
    reserved_mem = reserved_cpu = 0.0
    res_by = []
    for row in leases or []:
        rc = _f(row.get("cpu"))
        try:
            age = now - float(row["ts"])
        except (KeyError, TypeError, ValueError):
            age = 0.0   # 没写登记时间的当刚起步，全扣
        if age >= STARTING_CPU_S and row.get("kind") != "build":
            rc *= SETTLED_CPU_SHARE
        reserved_cpu += rc
        if rc:
            res_by.append("{} {:.1f}".format(row.get("job") or "?", rc))
        if age < STARTING_MEM_S:
            reserved_mem += _f(row.get("mem"))
    cpu_free = max(0.0, total_cpu - max(measured_used, reserved_cpu))
    mem_free = mem_total_free - reserved_mem
    detail = {"total_cpu": total_cpu, "measured_used": measured_used, "reserved_cpu": reserved_cpu,
              "reserved_by": res_by, "memfree_probe": mem_total_free, "reserved_mem": reserved_mem}
    return round(cpu_free, 2), round(max(0.0, mem_free), 2), detail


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
UI_ON_WHY = "任务书写了 " + UI_LABEL
UI_CFG = "FAC_UI"         # 被验项目 .factory/config：FAC_UI=yes 要界面验收，FAC_UI=no 不要（纯命令行项目写一次就好）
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


def brief_needs(brief):
    cpu = mem = None
    try:
        with open(brief, encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return cpu, mem, []
    m = re.search(r"资源：([^。\n]*)", text)
    if m:
        c = re.search(r"cpu=([0-9.]+)", m.group(1))
        n = re.search(r"mem=([0-9.]+)", m.group(1))
        cpu = float(c.group(1)) if c else None
        mem = float(n.group(1)) if n else None
    # 界面验收、无界面说的是要不要在网页上点（ui_need），不是构建工具
    return cpu, mem, [x for x in need_line(brief) or [] if x not in UI_WORDS]


def ui_need(root, brief, role):
    """这件活要不要“界面验收”（要在网页上真点）。验收活（fac accept、复验的角色都是验收）二选一，别的活一律不要。
    验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一；被验项目的 .factory/config 写了 FAC_UI=yes|no 的可以不写，任务书写了以任务书为准。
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
    cfg = read_project_config(root).get(UI_CFG, "").lower()
    if cfg in ("yes", "no"):
        return cfg == "yes", "项目 .factory/config 写了 " + UI_CFG + "=" + cfg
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
    return {"cpu": float(cpu), "mem": float(mem), "tools": hard, "soft_tools": soft, "kind": kind, "role": role,
            "ui": ui_why if ui else "", "ui_missing": ui_why if ui is None else "", "need_warn": need_lines(brief)[1]}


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
    rows = [x for x in leases if g and x.get("group") == g]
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
    return sum(1 for x in leases if x.get("engine") == engine and x.get("kind") != "build"
               and plugin_meta(x.get("place_type", "")).get("account_cap") != "no")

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


def eval_place(place, probe, req, ctx, leases, box=AUTO):
    """硬过滤 8 条。返回字典：hard（资源以外是否过）、ok、reasons、free。
    box 是这家工人在这处沙箱里探到的（places.box_result；本机的由调用方在锁外探好传进来，没给远程只读缓存）。"""
    typ, name = place.get("type"), place.get("name")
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
        hard.append({"cooldown": "冷却中", "noplugin": "没有 {} 插件".format(typ)}.get(state, "连不上"))
    cool = cooldown_reason(name, ctx.get("project", ""), ctx.get("now"))
    if cool:
        hard.append(cool)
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
    for tool in req.get("tools") or []:
        label = "构建:" + tool
        blind = typ != "local" and (box.get("state") == "none" or (box.get("state") == "unknown" and not box.get("gate")))
        if label in labels and not blind:
            continue
        why = box_why(box, tool, label, facts, machine, typ) or label_miss.get(label)
        if not why and places_mod.fact_key(tool) in places_mod.TOOL_BY_KEY and label not in {r[0] for r in ctx.get("rules") or []}:
            why = places_mod.human_miss(label, places_mod.fact_key(tool), "=", "ok", facts.get(places_mod.fact_key(tool), "没探到"))   # 只探不立标签的工具（npm 这些）：说它自己不能跑
        hard.append("差 " + label + ("（" + why + "）" if why else ""))
    # 验收活要在网页上真点的（requirements 的 ui 写着依据）：这处得有“界面验收”，没有就出局，不送去白跑
    if req.get("ui") and UI_LABEL not in labels:
        hard.append("缺 " + UI_LABEL + (("（" + label_miss[UI_LABEL] + "）") if label_miss.get(UI_LABEL) else ""))
    if req["kind"] != "build":
        if typ == "local" and req.get("engine") == ctx.get("engine") and ctx.get("engine_present"):
            has_worker = True
        else:
            has_worker = facts.get("cli." + places_mod.family(req.get("engine"))) == "yes"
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
        mig = places_mod.migrate_decision(ctx.get("migrate", {}).get(places_mod.family(req.get("engine"))), typ, name)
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
    if "*" in denies or name in denies or typ in denies:
        hard.append("项目排除了这个场所")

    place_lease_rows = [x for x in leases if x.get("place") == name]
    free_cpu, free_mem, fdet = free_detail(facts, place_lease_rows, ctx.get("now"))
    conflict = group_conflict(place, meta, req, leases, facts)
    if conflict:
        hard.append(conflict)

    # 5. 资源。小机器特例：要超过整机七成，就只有完全空着才接。
    total_cpu, total_mem = _f(facts.get("cpu")), _f(facts.get("memtot"))
    place_rows = [x for x in leases if x.get("place") == name]
    whole = (total_cpu and req["cpu"] > total_cpu * 0.7) or (total_mem and req["mem"] > total_mem * 0.7)
    resource = []
    if whole:
        if place_rows:
            resource.append("要超过整机七成，整台空着才接")
        elif free_cpu < req["cpu"] or free_mem < req["mem"]:
            resource.append("整台不够空")
    else:
        if free_cpu < req["cpu"]:
            res_txt = "、".join(fdet["reserved_by"]) if fdet["reserved_by"] else "无"
            resource.append("空出核不够（要 {:.1f}，扣后 {:.1f}：容量 {:.1f} − 此刻在用 {:.1f}、登记预留 {:.1f}（{}），按大者扣）".format(
                req["cpu"], free_cpu, fdet["total_cpu"], fdet["measured_used"], fdet["reserved_cpu"], res_txt))
        if free_mem < req["mem"]:
            resource.append("空出内存不够（要 {:.1f}G，扣后 {:.1f}G：实测可用 {:.1f}G − 未起来预留 {:.1f}G）".format(
                req["mem"], free_mem, fdet["memfree_probe"], fdet["reserved_mem"]))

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
            "hard": hard_ok, "ok": ok, "reasons": hard + resource, "hard_reasons": hard,
            "free_cpu": free_cpu, "free_mem": free_mem, "hot": _f(facts.get("ws")) > 0,
            "box": box["engine"] if box.get("state") == "ok" else "", "box_unknown": typ != "local" and box.get("state") == "unknown"}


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
    return (layer_for(ev, req), soft_miss, 0 if ev.get("hot") else 1, -ev.get("free_cpu", 0), ev.get("name", ""))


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


def clean_tickets(rows):
    out = []
    for row in rows or []:
        if process_alive(row.get("pid", 0), row.get("proc_start", "")):
            out.append(row)
        else:
            try:
                os.unlink(row["file"])
            except OSError:
                pass
    return out


def fair_reason(ev, req, tickets, self_pid):
    """先来后到：更早的票列了这个场所，就给它留资源；扣掉它的需求还放得下才许后来的上。
    早票的活自己在这处都放不下（大活等大地方）时不算：让了它也上不去，别拉着后来放得下的小活一起等到超时。"""
    earlier = sorted((x for x in tickets or [] if int(x.get("pid", 0)) != int(self_pid)), key=lambda x: (x.get("created", 0), x.get("pid", 0)))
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
    caps = dict(WORKER_CAPS)
    cfg = read_project_config(root)
    for w in set(caps) | ({engine} if engine else set()):
        try:
            key = "FAC_CAP_" + w.upper().replace("-", "_")
            v = os.environ.get(key) or cfg.get(key)
            if v:
                caps[w] = int(v)
        except ValueError:
            pass
    return {"rules": places_mod.read_rules(), "migrate": places_mod.read_migrate(), "policy": places_mod.read_policy(),
            "denies": project_denies(root), "caps": caps, "engine": engine, "engine_present": engine_present,
            "batch_floor": os.environ.get("FAC_BATCH_FLOOR", cfg.get("FAC_BATCH_FLOOR", "30")), "now": time.time(),
            "origin_kind": origin_kind(origin_url(root)), "relay": places_mod.relay_grant()[0]}   # 锁外算一次（只读本地 git 配置和授权文件）；eval_place 里不跑 git


def evaluate_all(root, job, engine, role, brief, kind="worker", only="", local_only=False, engine_present=True, fresh=False, extra_leases=None):
    req = requirements(root, brief, role, kind)
    req["engine"] = engine
    if req.get("ui_missing"):
        return req, [], {}, []
    rows = places_mod.read_places()
    if not any(p["type"] == "local" for p in rows):
        rows.insert(0, {"name": "本机", "type": "local", "conn": "", "opts": []})
    if local_only:
        rows = [p for p in rows if p["type"] == "local"]
        only = ""   # FAC_LOCAL_RUN=on 就是只在本机；这时 FAC_HOST 不再收窄
    if only:
        rows = [p for p in rows if p["name"] == only or (only == "local" and p["type"] == "local")]
    # 探测全在锁外。probe_all 自己并行；调度循环每轮 fresh，远程、插件场所、本机空出来都能重新接上。
    probed = places_mod.probe_all(rows, fresh=fresh)
    boxes = box_rows(rows, engine)   # 这家工人在本机沙箱里看得到什么：单独缓存，不作数才探，也在这儿探完（锁外）
    reap_leases(rows, probed)
    ctx = base_context(root, engine, engine_present)
    ctx.update(driver_flags())
    ctx["project"] = os.path.basename(os.path.abspath(root))
    with lease_lock():
        leases = active_leases(read_leases()) + list(extra_leases or [])
        tickets = clean_tickets(read_tickets())
        evs = [eval_place(p, probed.get((p["name"], p["type"]), {}), req, ctx, leases, boxes.get((p["name"], p["type"]), AUTO)) for p in rows]
    return req, rows, probed, evs


def box_rows(rows, engine):
    """本机那几处的沙箱结果（places.box_result：缓存不作数就现在探）。远程的不在这儿探，eval_place 里只读缓存。"""
    return {(p["name"], p["type"]): places_mod.box_result(p, engine) for p in rows if p["type"] == "local"}


def no_place(root, req):
    """验收任务书没二选一、项目也没声明：不探测、不选场所，把要写哪一行带回给 fac plan / fac run。"""
    return {"requirements": req, "evaluations": [], "selected": None, "project": os.path.basename(os.path.abspath(root))}


def place(root, job, engine, role, brief, register=False, kind="worker", only="", local_only=False,
          engine_present=True, fresh=False, ticket=None, owner_pid=None, extra_leases=None, note=""):
    """选场所。register=True 时过滤、排序、登记在同一把锁里完成；fac plan 调同一个函数只是不登记。
    note 是调用方说的这次为什么要收窄（FAC_HOST、FAC_LOCAL_RUN、泵钉的），写进说明行。"""
    queue = {}
    req = requirements(root, brief, role, kind)
    req["engine"] = engine
    if req.get("ui_missing"):
        return no_place(root, req)
    rows = places_mod.read_places()
    if not any(p["type"] == "local" for p in rows):
        rows.insert(0, {"name": "本机", "type": "local", "conn": "", "opts": []})
    if local_only:
        rows = [p for p in rows if p["type"] == "local"]
        only = ""   # FAC_LOCAL_RUN=on 就是只在本机；这时 FAC_HOST 不再收窄
    if only:
        rows = [p for p in rows if p["name"] == only or (only == "local" and p["type"] == "local")]
    probed = places_mod.probe_all(rows, fresh=fresh)   # 锁外探测，锁里绝不 ssh
    boxes = box_rows(rows, engine)   # 工人沙箱里的也在锁外探；结果自己缓存（10 分钟），排队的 fresh 重估只重探机器，不重探沙箱
    reap_leases(rows, probed)
    ctx = base_context(root, engine, engine_present)
    ctx.update(driver_flags())
    project = os.path.basename(os.path.abspath(root))
    ctx["project"] = project
    selected = None
    held = []
    with lease_lock():
        leases = active_leases(read_leases()) + list(extra_leases or [])
        held = own_held(leases, project, job, engine)   # 照旧算在用（远程的东西确实还占着），只是带回给调用方
        tickets = clean_tickets(read_tickets())
        evs = [eval_place(p, probed.get((p["name"], p["type"]), {}), req, ctx, leases, boxes.get((p["name"], p["type"]), AUTO)) for p in rows]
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
        for ev in evs:
            if not ev.get("ok"):
                continue
            if ticket is not None:
                why = fair_reason(ev, req, tickets, ticket.get("pid", 0))
                if why:
                    ev["ok"] = False
                    ev["reasons"].append(why)
                    continue
            good.append(ev)
        if good:
            selected = None
            for ev in sorted(good, key=lambda x: sort_key(x, req)):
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
                       "job": job, "engine": engine, "role": role, "project": project, "place": ev["name"],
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
        selected["why"] = dict({"note": note, "rule": "规则：" + order_text(ev, req) + ("，" + beat if beat else ""),
                                "grant": "授权：" + grant_text(ev, req, ctx)}, **out_digest([x for x in evs if x is not ev]))
        if ev.get("box"):   # 选中的这处，工具是这家工人沙箱里探到的：说明行里带一句，别让人拿 fac resources 的机器探测来对
            selected["why"]["box"] = "工具按 {} 沙箱里探的算".format(ev["box"])
        selected["say"] = say_line(selected)
    return {"requirements": req, "evaluations": evs, "selected": selected, "project": project, "queue": queue, "held": held}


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
NEVER_WAITS = ("没授权", "项目排除了", "差 工人", "差 构建", "仓库上不去", "只列不调度", "批处理只收", "远程驱动没接", "没有 ", RELAY_OUT)


def brief_reason(text):
    """出局原因的摘要：括号里的数字明细留给 fac plan；“要 某键=yes”是改法，留着。"""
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
    """同一档里凭什么压过排在后面的那处：猜的工具缺得少、已有工作区、空出核多、名字在前。它在更前的一档就返回空串。"""
    for other in ranked:
        if (other["name"], other["type"]) == (ev["name"], ev["type"]):
            continue
        mine, theirs = sort_key(ev, req), sort_key(other, req)
        if mine[0] != theirs[0]:
            break
        for i, text in enumerate(("猜的工具缺得少", "已有工作区", "空出核多", "名字在前")):
            if mine[i + 1] != theirs[i + 1]:
                return "同档里比 {} {}".format(place_label(other["type"], other["name"]), text)
    return ""


def grant_text(ev, req, ctx):
    """这处靠哪项授权才用得上：本机不算迁移；其余看 migrate 的哪一行说“自动”（构建活不用）；插件、批处理另看 policy 的哪个键是 yes。"""
    typ, meta = ev["type"], ev.get("plugin") or {}
    if typ == "local":
        return "本机不用授权"
    got = []
    dec = (ctx.get("migrate") or {}).get(places_mod.family(req.get("engine"))) or {}
    if req["kind"] != "build" and places_mod.migrate_decision(dec, typ, ev["name"]) == "自动":
        got.append("migrate 里“{} {} 自动”".format(places_mod.family(req.get("engine")), next(k for k in (ev["name"], typ, "*") if k in dec)))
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
    parts = ["放置：" + place_label(sel["type"], sel["name"])] + [why[k] for k in ("note", "rule", "grant", "box", "also") if why.get(k)]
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


def human_plan(result):
    req = result["requirements"]
    lines = ["这件活：{}（{}，{}）要 cpu {} 核、内存 {}G{}".format(
        req.get("job", ""), req.get("engine", ""), req.get("role", ""), req["cpu"], req["mem"],
        "、界面验收（" + req["ui"] + "）" if req.get("ui") else "")]
    lines += req.get("need_warn") or []
    if req.get("ui_missing"):
        # 验收任务书没二选一、项目也没声明：不派，说清写哪一行
        return "\n".join(lines + [req["ui_missing"] + "。" + UI_ASK, "决定：不派（先在任务书写上这一行）"])
    for ev in result["evaluations"]:
        label = place_label(ev["type"], ev["name"])
        if ev.get("ok"):
            lines.append("{}：空出 cpu {:.1f}、内存 {:.1f}G{}".format(label, ev.get("free_cpu", 0), ev.get("free_mem", 0),
                                                                      "（工具按 {} 沙箱里探的算）".format(ev["box"]) if ev.get("box") else "（{}）".format(BOX_UNPROBED) if ev.get("box_unknown") else ""))
        else:
            lines.append("{}：{}".format(label, "；".join(ev.get("reasons") or []) or "出局"))
    sel = result.get("selected")
    if sel:
        target = "local" if sel["type"] == "local" else (sel["type"] + ":" + sel["name"] if sel["type"] not in places_mod.TYPES else "host:" + sel["name"])
        lines.append("决定：" + target)
        lines.append(say_line(sel, with_out=False))   # 各处为什么出局上面逐处写全了，这里只说规则、授权和改法
    else:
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
    poll = float(os.environ.get("FAC_QUEUE_POLL", args.poll))
    maximum = float(os.environ.get("FAC_QUEUE_MAX", args.max_wait))
    last = None
    shown = ""
    try:
        while True:
            last = place(args.root, args.job, args.engine, args.role, args.brief, register=True, kind=args.kind,
                         only=args.only, local_only=args.local_only, engine_present=not args.no_engine,
                         fresh=True, ticket=ticket, owner_pid=args.owner_pid, note=args.note)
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
            if last.get("selected"):
                sel = last["selected"]
                sel["queued_s"] = int(time.time() - started)
                sel["host"] = target_label(sel)
                sel["say"] += "；细看 fac plan {} {} {}".format(args.job, args.engine, args.role)
                print(json.dumps({"ok": True, "selected": sel, "requirements": last["requirements"]}, ensure_ascii=False, sort_keys=True))
                return 0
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
                               "engine": args.engine, "role": args.role, "project": last["project"], "place": ev["name"],
                               "place_type": ev["type"], "conn": ev["conn"], "group": ""}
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
    p = sub.add_parser("cooldown")
    p.add_argument("--place", required=True)
    p.add_argument("--project", required=True)
    p.add_argument("--seconds", type=int, default=600)
    p.add_argument("--reason", default="启动失败")
    p = sub.add_parser("release")
    p.add_argument("--path", required=True)
    p.add_argument("--pid")
    p = sub.add_parser("tools")   # fac run 问这件活明写要的构建工具，交给远程驱动的 prepare 去核对
    p.add_argument("--root", required=True)
    p.add_argument("--brief", required=True)
    p.add_argument("--role", default="作者")
    p = sub.add_parser("boxput")   # fac run 在驱动的 prepare 之后调：远程沙箱里探到的（标准输入里那行 FACBOXJSON）记进缓存
    for k in ("place", "engine", "script"):
        p.add_argument("--" + k, required=True)
    p.add_argument("--type", default="host")
    p.add_argument("--conn", default="")
    p.add_argument("--need", default="")   # 这件活明写要的构建工具。非空、这家工人又实现了 --probe 时，没有一行有效的结果就不算过（退出 1），fac run 当 prepare 失败
    p = sub.add_parser("ui")   # fac accept 建验收工作树之前先问：这件验收要不要界面定了没有
    p.add_argument("--root", required=True)
    p.add_argument("--brief", required=True)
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
    args = ap.parse_args(argv)
    if args.cmd == "release":
        return 0 if release_lease(args.path, args.pid) else 1
    if args.cmd == "ui":
        need, why = ui_need(args.root, args.brief, "验收")
        if need is None:
            print(why + "。" + UI_ASK, file=sys.stderr)
            return 2
        return 0
    if args.cmd == "hold":
        with lease_lock():
            return 0 if hold_lease(args.path, args.why, wt=args.wt, tmo=args.tmo, role=args.role) else 1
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
        mark_cooldown(args.place, args.project, args.seconds, args.reason)
        return 0
    if args.cmd == "wait":
        return wait_place(args)
    result = place(args.root, args.job, args.engine, args.role, args.brief, register=(args.cmd == "place" and args.register),
                   kind=args.kind, only=args.only, local_only=args.local_only, engine_present=not args.no_engine, fresh=False, note=args.note)
    if args.cmd == "plan":
        result["requirements"]["job"] = args.job
        result["requirements"]["engine"] = args.engine
        result["requirements"]["role"] = args.role
        print(human_plan(result))
        return 0 if result.get("selected") else 1
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    return 0 if result.get("selected") else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
