#!/usr/bin/env python3
"""工厂派工调度：一个 place() 选场所，占用账、锁、排队票都在这里。

Input:  场所表（places.py）、任务书资源/需要行、项目 .factory 配置、~/.config/factory/leases/
Output: place() 的结构化决定；wait 循环帮 fac run 排队；leases/ 下一行一条 JSON 占用登记
Pos:    调度改造第 2 步。fac plan 调它不登记，fac run 调它登记；fac go 只是 fac run 的别名。
"""
import argparse
import contextlib
import fcntl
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
# 账号并发上限（用户 2026-12-14）：devin 在自己机器上同时最多 6 个会话，借来的云端位不算进来（那边一处一个会话另有 slot_conflicts 管）；
# zcode 不设上限，交给资源。要改就配 FAC_CAP_<工人>=N（环境变量或项目 config）。
WORKER_CAPS = {"devin": 6}
DRIVER_TYPES = {"host", "shared", "devin-box"}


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
    """预留口径唯一出处。CPU 取实测占用和预留合计的大者；内存只扣登记不满 120 秒、还没起来的预留。
    返回 (cpu 空出, mem 空出, 明细)，明细给 plan 写清每一项怎么扣的。"""
    now = time.time() if now is None else now
    total_cpu = _f((facts or {}).get("cpu"), 0.0)
    probe_free_cpu = _f((facts or {}).get("loadfree"), total_cpu)
    measured_used = max(0.0, total_cpu - probe_free_cpu)
    reserved_cpu = sum(_f(x.get("cpu")) for x in leases or [])
    cpu_free = max(0.0, total_cpu - max(measured_used, reserved_cpu))
    mem_total_free = _f((facts or {}).get("memfree"), 0.0)
    reserved_mem = 0.0
    res_by = []
    for row in leases or []:
        rc = _f(row.get("cpu"))
        if rc:
            res_by.append("{} {:.1f}".format(row.get("job") or "?", rc))
        try:
            age = now - float(row.get("ts", 0))
        except (TypeError, ValueError):
            age = 0.0
        if age < STARTING_MEM_S:
            reserved_mem += _f(row.get("mem"))
    mem_free = mem_total_free - reserved_mem
    detail = {"total_cpu": total_cpu, "measured_used": measured_used, "reserved_cpu": reserved_cpu,
              "reserved_by": res_by, "memfree_probe": mem_total_free, "reserved_mem": reserved_mem}
    return round(cpu_free, 2), round(max(0.0, mem_free), 2), detail


def free_after_leases(facts, leases, now=None):
    cpu_free, mem_free, _d = free_detail(facts, leases, now)
    return cpu_free, mem_free


def read_project_config(root):
    out = {}
    p = os.path.join(root, ".factory", "config")
    try:
        with open(p, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if "=" in line and not line.startswith("#"):
                    k, v = line.split("=", 1)
                    out[k.strip()] = v.strip()
    except OSError:
        pass
    return out


def project_denies(root):
    """项目不许去的场所。支持 .factory/config 的 FAC_PLACE_DENY=a,b 和 .factory/places 里 deny <名|类型|*>。"""
    cfg = read_project_config(root)
    out = set(x for x in re.split(r"[,\s]+", cfg.get("FAC_PLACE_DENY", "")) if x)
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


def brief_needs(brief):
    cpu = mem = None
    tools = []
    try:
        with open(brief, encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return cpu, mem, tools
    m = re.search(r"资源：([^。\n]*)", text)
    if m:
        c = re.search(r"cpu=([0-9.]+)", m.group(1))
        n = re.search(r"mem=([0-9.]+)", m.group(1))
        cpu = float(c.group(1)) if c else None
        mem = float(n.group(1)) if n else None
    m = re.search(r"^需要：([^。\n]*)", text, re.M)
    if m:
        tools = [x for x in re.split(r"[,\s]+", m.group(1).strip()) if x]
    return cpu, mem, tools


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
    return {"cpu": float(cpu), "mem": float(mem), "tools": hard, "soft_tools": soft, "kind": kind, "role": role}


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


def expand_slot_rows(rows):
    """云端位（devin-box）一处两种用法：整位当机器 + 派 Devin 会话（devin-agent）。
    影子行和本体同名同连接，占用互斥靠 slot_conflicts 按组挡；探测继承本体的结果（同一台机器）。"""
    out = []
    for p in rows:
        out.append(p)
        if p.get("type") == "devin-box":
            out.append({"name": p["name"], "type": "devin-agent", "conn": p.get("conn", ""),
                        "opts": list(p.get("opts") or []), "shadow": True})
    return out


def probe_for_row(place, probed):
    """影子 devin-agent 行继承本体 devin-box 的探测：同一台机器，探不到它也上不去；
    事实照本体（真实核数内存），只把类型换成 devin-agent。"""
    if not place.get("shadow"):
        return probed.get(place["name"], {})
    base = probed.get(place["name"], {}) or {}
    if base.get("state") != "ok":
        return {"state": base.get("state") or "unreachable", "facts": {"type": "devin-agent"}, "ts": base.get("ts", 0)}
    facts = dict(base.get("facts") or {})
    facts["type"] = "devin-agent"
    return dict(base, facts=facts)


def slot_group(place):
    return place.get("conn") or place.get("name") or ""


def lease_group(place):
    return slot_group(place)


def slot_conflicts(place, row, leases):
    """一处只开一个派出去的智能体会话（平台限制）。会话开着时别的工人、构建照常按剩余容量用这台机器：
    2026-12-14 实测两台 8 核 31G 的位各开着一个会话，负载 0.5–2.1、内存用 2G；整台互斥白白空着 6 核 25G。
    累不累由探到的负载和登记的占用一起算（free_detail 按大者扣），不在这里写死。"""
    if place.get("type") not in ("devin-box", "devin-agent"):
        return ""
    group = lease_group(place)
    if row.get("kind") == "devin-session" and any(x.get("group") == group and x.get("kind") == "devin-session" for x in leases):
        return "这处已经开着一个会话（一处一个）"
    return ""
    group = lease_group(place)
    rows = [x for x in leases if x.get("group") == group]
    if not rows:
        return ""
    kinds = {x.get("kind") for x in rows}
    want = row.get("kind")
    if want == "devin-session":
        if rows:
            return "云端位已有占用，不能派 Devin"
    elif want == "build":
        if "worker" in kinds:
            return "云端位整台当着机器"
        if "devin-session" in kinds and (row.get("cpu", 0) > 4 or row.get("mem", 0) > 16):
            return "云端位有 Devin 会话，构建只剩 4 核 16G"
    elif want == "worker":
        if "devin-session" in kinds:
            return "云端位有 Devin 会话，别家工人不能整位当机器"
    return ""


def pid_rows(rows):
    return [x for x in rows or [] if process_alive(x.get("pid", 0), x.get("proc_start", ""))]


def active_leases(rows):
    return [x for x in rows or [] if process_alive(x.get("pid", 0), x.get("proc_start", "")) or x.get("lost")]


def eval_place(place, probe, req, ctx, leases):
    """硬过滤 8 条。返回字典：hard（资源以外是否过）、ok、reasons、free。"""
    typ, name = place.get("type"), place.get("name")
    facts = dict((probe or {}).get("facts") or {})
    facts["type"] = typ
    reasons = []
    hard = []
    state = (probe or {}).get("state")
    if state != "ok":
        hard.append("连不上" if state != "cooldown" else "冷却中")
    cool = cooldown_reason(name, ctx.get("project", ""), ctx.get("now"))
    if cool:
        hard.append(cool)
    if typ == "ci":
        hard.append("只列不调度")
    if typ == "batch" and req["kind"] != "build":
        hard.append("批处理只收构建活")
    if typ in DRIVER_TYPES and not ctx.get("remote_driver"):
        hard.append("远程驱动没接")
    if typ == "devin-agent" and not ctx.get("cloud_driver"):
        hard.append("云端驱动没接")

    # 2. 工人/工具链。engine_present 是 fac 已经核对过本机启动脚本，本地 cli 探测没 PATH 也不误伤。
    labels, label_miss = eval_direct_rules(facts, ctx.get("rules") or [])
    for tool in req.get("tools") or []:
        label = "构建:" + tool
        if label not in labels:
            hard.append("差 " + label + (("（" + label_miss.get(label) + "）") if label_miss.get(label) else ""))
    if req["kind"] != "build":
        has_worker = False
        if typ == "devin-agent":
            has_worker = req.get("engine") == "devin"
        elif typ == "local" and req.get("engine") == ctx.get("engine") and ctx.get("engine_present"):
            has_worker = True
        else:
            has_worker = facts.get("cli." + req.get("engine", "")) == "yes"
        if not has_worker:
            hard.append("差 工人:" + req.get("engine", ""))

    # 3. 仓库上得去。devin-agent 由 policy 单独表达；其余看第一步“能放仓库”标签。
    repo_ok = "能放仓库" in labels
    if typ == "devin-agent":
        repo_ok = ctx.get("policy", {}).get("code-to-devin-cloud") == "yes"
    if not repo_ok:
        hard.append("仓库上不去")

    # 4. 授权和项目排除。本机不算迁移；远程工人要 migrate 写“自动”。
    if typ != "local" and req["kind"] != "build" and not (typ == "devin-agent" and req.get("engine") == "devin"):
        mig = places_mod.migrate_decision(ctx.get("migrate", {}).get(req.get("engine")), typ, name)
        if mig != "自动":
            hard.append("没授权 " + req.get("engine", "") + " 自动迁移到这个场所")
    if typ == "devin-box":
        if ctx.get("policy", {}).get("devin-box-as-machine") != "yes":
            hard.append("没授权云端位当机器")
    if typ == "batch":
        key = "code-to-" + (place.get("conn") or name)
        if ctx.get("policy", {}).get(key) != "yes":
            hard.append("没授权代码进 " + (place.get("conn") or name))
    denies = ctx.get("denies") or set()
    if "*" in denies or name in denies or typ in denies:
        hard.append("项目排除了这个场所")

    place_lease_rows = [x for x in leases if x.get("place") == name]
    free_cpu, free_mem, fdet = free_detail(facts, place_lease_rows, ctx.get("now"))
    row = {"kind": "devin-session" if typ == "devin-agent" else ("build" if req["kind"] == "build" else "worker"),
           "cpu": req["cpu"], "mem": req["mem"]}
    conflict = slot_conflicts(place, row, leases)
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

    # 6. 账号并发：自己机器上合计；借来的云端位不算，那边一处一个会话由 slot_conflicts 管。
    cap = ctx.get("caps", {}).get(req.get("engine"))
    if cap is not None and req["kind"] != "build" and typ not in ("devin-box", "devin-agent"):
        count = sum(1 for x in leases if x.get("engine") == req.get("engine") and x.get("kind") == "worker"
                    and x.get("place_type") not in ("devin-box", "devin-agent"))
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
    return {"name": name, "type": typ, "conn": place.get("conn", ""), "facts": facts, "labels": labels,
            "hard": hard_ok, "ok": ok, "reasons": hard + resource, "hard_reasons": hard,
            "free_cpu": free_cpu, "free_mem": free_mem, "hot": _f(facts.get("ws")) > 0}


def layer_for(ev, req):
    typ = ev["type"]
    engine = req.get("engine")
    heavy = req["kind"] == "build" or req.get("role") == "作者" or req["cpu"] >= 2
    steal = _f(ev.get("facts", {}).get("steal"))
    if req["kind"] == "build":
        order = {"shared": 1, "devin-box": 2, "host": 3, "local": 4, "batch": 5, "devin-agent": 6}
        if typ == "local" and steal >= 20:
            return 7
        return order.get(typ, 6)
    if heavy:
        order = {"host": 1, "shared": 2, "devin-box": 3, "local": 4}
        if typ == "devin-agent":
            return 0 if engine == "devin" else 6
        return order.get(typ, 5)
    # 轻活：本机 steal 低时最前，否则 host/shared 先；云端位永远最后，除非别处都放不下。
    if typ == "local":
        return 0 if steal < 20 else 2
    if steal < 20:
        order = {"host": 1, "shared": 2, "devin-box": 3, "devin-agent": 4, "batch": 5}
    else:
        order = {"host": 0, "shared": 1, "devin-box": 3, "devin-agent": 4, "batch": 5}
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
    """锁外问远端这条登记还在不在。返回 True/False；没法问返回 None。"""
    place = place_by_name.get(row.get("place"), {})
    pidfile = row.get("remote_pid") or ""
    if not pidfile:
        # 没有 pid 文件就问不了远端。走到这里的登记属主（fac 进程）已经不在，没人会来释放它：
        # 直接当不在。保守留下的话，同一个活重派到同一处永远“登记失败”，云端位也永远算在用。
        return False
    script = '[ -f "$1" ] && kill -0 "$(cat "$1" 2>/dev/null)" 2>/dev/null'
    script = 'PIDFILE={}; if [ -f "$PIDFILE" ]; then kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null; else exit 1; fi'.format(places_mod.shlex.quote(pidfile))
    typ = place.get("type")
    if typ in ("host", "shared"):
        rc, out = places_mod.rsh(place.get("conn"), script, timeout=8)
        return rc == 0
    if typ == "devin-box":
        rc, out = places_mod.rsh_devin_box(place.get("conn"), script, timeout=12)
        return rc == 0
    return None


def reap_leases(place_rows, probed):
    """过期回收。进程号+启动时间对不上才查远端；远端还在就标失联，不在才进锁删。"""
    rows = read_leases()
    if not rows:
        return
    by_name = {p["name"]: p for p in place_rows}
    dead = [x for x in rows if not process_alive(x.get("pid", 0), x.get("proc_start", ""))]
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
    return {"remote_driver": os.path.isfile(os.path.join(CFG, "ext", "remote.sh")) or os.path.isfile(os.path.join(HERE, "drivers", "remote.sh")),
            "cloud_driver": os.path.isfile(os.path.join(CFG, "ext", "cloud.sh")) or os.path.isfile(os.path.join(HERE, "drivers", "cloud.sh"))}


def base_context(root, engine, engine_present):
    caps = dict(WORKER_CAPS)
    cfg = read_project_config(root)
    for w in set(caps) | ({engine} if engine else set()):
        try:
            v = os.environ.get("FAC_CAP_" + w.upper()) or cfg.get("FAC_CAP_" + w.upper())
            if v:
                caps[w] = int(v)
        except ValueError:
            pass
    return {"rules": places_mod.read_rules(), "migrate": places_mod.read_migrate(), "policy": places_mod.read_policy(),
            "denies": project_denies(root), "caps": caps, "engine": engine, "engine_present": engine_present,
            "batch_floor": os.environ.get("FAC_BATCH_FLOOR", cfg.get("FAC_BATCH_FLOOR", "30")), "now": time.time()}


def evaluate_all(root, job, engine, role, brief, kind="worker", only="", local_only=False, engine_present=True, fresh=False, extra_leases=None):
    req = requirements(root, brief, role, kind)
    req["engine"] = engine
    rows = places_mod.read_places()
    if not any(p["type"] == "local" for p in rows):
        rows.insert(0, {"name": "本机", "type": "local", "conn": "", "opts": []})
    if local_only:
        rows = [p for p in rows if p["type"] == "local"]
        only = ""   # FAC_LOCAL_RUN=on 就是只在本机；这时 FAC_HOST 不再收窄
    if only:
        rows = [p for p in rows if p["name"] == only or (only == "local" and p["type"] == "local")]
    # 探测全在锁外。probe_all 自己并行；调度循环每轮 fresh，云端/远程/本机空出来都能重新接上。
    probed = places_mod.probe_all(rows, fresh=fresh)
    reap_leases(rows, probed)
    rows = expand_slot_rows(rows)   # 探测之后再加影子行：同一位不重复探
    ctx = base_context(root, engine, engine_present)
    ctx.update(driver_flags())
    ctx["project"] = os.path.basename(os.path.abspath(root))
    with lease_lock():
        leases = active_leases(read_leases()) + list(extra_leases or [])
        tickets = clean_tickets(read_tickets())
        evs = [eval_place(p, probe_for_row(p, probed), req, ctx, leases) for p in rows]
    return req, rows, probed, evs


def place(root, job, engine, role, brief, register=False, kind="worker", only="", local_only=False,
          engine_present=True, fresh=False, ticket=None, owner_pid=None, extra_leases=None):
    """选场所。register=True 时过滤、排序、登记在同一把锁里完成；fac plan 调同一个函数只是不登记。"""
    req = requirements(root, brief, role, kind)
    req["engine"] = engine
    rows = places_mod.read_places()
    if not any(p["type"] == "local" for p in rows):
        rows.insert(0, {"name": "本机", "type": "local", "conn": "", "opts": []})
    if local_only:
        rows = [p for p in rows if p["type"] == "local"]
        only = ""   # FAC_LOCAL_RUN=on 就是只在本机；这时 FAC_HOST 不再收窄
    if only:
        rows = [p for p in rows if p["name"] == only or (only == "local" and p["type"] == "local")]
    probed = places_mod.probe_all(rows, fresh=fresh)   # 锁外探测，锁里绝不 ssh
    reap_leases(rows, probed)
    rows = expand_slot_rows(rows)   # 探测之后再加影子行：同一位不重复探
    ctx = base_context(root, engine, engine_present)
    ctx.update(driver_flags())
    project = os.path.basename(os.path.abspath(root))
    ctx["project"] = project
    selected = None
    with lease_lock():
        leases = active_leases(read_leases()) + list(extra_leases or [])
        tickets = clean_tickets(read_tickets())
        evs = [eval_place(p, probe_for_row(p, probed), req, ctx, leases) for p in rows]
        if ticket is not None:
            ticket.update({"cpu": req["cpu"], "mem": req["mem"], "engine": engine, "job": job,
                           "places": [x["name"] for x in evs if x.get("hard")], "ts": time.time()})
            write_ticket(ticket)
            tickets = clean_tickets(read_tickets())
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
                selected = {"name": ev["name"], "type": ev["type"], "conn": ev["conn"], "group": lease_group({"name": ev["name"], "conn": ev["conn"]})}
                if not register:
                    break
                now = time.time()
                row = {"kind": "devin-session" if ev["type"] == "devin-agent" else ("build" if kind == "build" else "worker"),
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
    return {"requirements": req, "evaluations": evs, "selected": selected, "project": project}


def human_plan(result):
    req = result["requirements"]
    lines = ["这件活：{}（{}，{}）要 cpu {} 核、内存 {}G".format(
        req.get("job", ""), req.get("engine", ""), req.get("role", ""), req["cpu"], req["mem"])]
    for ev in result["evaluations"]:
        label = "本机" if ev["type"] == "local" else ("云端位 " + ev["name"] if ev["type"].startswith("devin") else ("共享 " if ev["type"] == "shared" else "远程 ") + ev["name"])
        if ev["type"] == "devin-agent":
            label += "（派 Devin）"
        elif ev["type"] == "devin-box":
            label += "（当机器）"
        if ev.get("ok"):
            lines.append("{}：空出 cpu {:.1f}、内存 {:.1f}G".format(label, ev.get("free_cpu", 0), ev.get("free_mem", 0)))
        else:
            lines.append("{}：{}".format(label, "；".join(ev.get("reasons") or []) or "出局"))
    sel = result.get("selected")
    if sel:
        target = "local" if sel["type"] == "local" else ("cloud:" + sel["name"] if sel["type"] == "devin-agent" else "host:" + sel["name"])
        lines.append("决定：" + target)
    else:
        lines.append("决定：排队（各处都放不下，30 秒后重估）")
    return "\n".join(lines)


def wait_place(args):
    started = time.time()
    pid = os.getpid()
    ticket = {"job": args.job, "engine": args.engine, "pid": pid, "proc_start": process_start(pid), "created": started, "places": []}
    poll = float(os.environ.get("FAC_QUEUE_POLL", args.poll))
    maximum = float(os.environ.get("FAC_QUEUE_MAX", args.max_wait))
    last = None
    try:
        while True:
            last = place(args.root, args.job, args.engine, args.role, args.brief, register=True, kind=args.kind,
                         only=args.only, local_only=args.local_only, engine_present=not args.no_engine,
                         fresh=True, ticket=ticket, owner_pid=args.owner_pid)
            if not last.get("evaluations"):
                print("没派出去：没有这个场所，或收窄后一处也不剩", file=sys.stderr)
                return 2
            if last.get("selected"):
                sel = last["selected"]
                sel["queued_s"] = int(time.time() - started)
                sel["host"] = "local" if sel["type"] == "local" else ("cloud:" + sel["name"] if sel["type"] == "devin-agent" else sel["name"])
                print(json.dumps({"ok": True, "selected": sel, "requirements": last["requirements"]}, ensure_ascii=False, sort_keys=True))
                return 0
            if os.environ.get("FAC_NO_QUEUE"):
                # 自检和紧急替身用：显式说不要排队时退回本机，不让测试真等。正常派工不设这个键。
                rows = [x for x in last["evaluations"] if x["type"] == "local"]
                if rows:
                    ev = rows[0]
                    sel = {"name": ev["name"], "type": ev["type"], "conn": ev["conn"], "group": "", "queued_s": int(time.time() - started), "host": "local"}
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
    args = ap.parse_args(argv)
    if args.cmd == "release":
        return 0 if release_lease(args.path, args.pid) else 1
    if args.cmd == "cooldown":
        mark_cooldown(args.place, args.project, args.seconds, args.reason)
        return 0
    if args.cmd == "wait":
        return wait_place(args)
    result = place(args.root, args.job, args.engine, args.role, args.brief, register=(args.cmd == "place" and args.register),
                   kind=args.kind, only=args.only, local_only=args.local_only, engine_present=not args.no_engine, fresh=False)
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
