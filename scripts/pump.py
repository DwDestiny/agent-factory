#!/usr/bin/env python3
"""持续派活的泵：主管不守着一件件等。只做机械的事——派、收、按规则接下一步；要人判断就退出叫醒。

Input:  .factory/queue/<活名>/brief.md（头部行：角色：、引擎：、资源：、需要：、依赖：、优先：）；
        占用账 ~/.config/factory/leases/；out 目录本轮新写的 rc 和结论行
Output: 后台起 fac run；.factory/queue/ready.tsv 记验收审查双 YES；.factory/pump/state.json 泵的状态
Pos:    调度改造第 9 步。场所决定只调 placing.place()，不自己算。触发：一件结束、队列新增、60 秒兜底。
"""
import argparse
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import places  # noqa: E402
import placing  # noqa: E402

ROLES = ("作者", "审查", "验收", "设计", "调研")
JUDGE_ROLES = ("审查", "验收")
HEADER_KEYS = ("角色", "引擎", "资源", "依赖", "优先")   # “需要：”不在这里认：几行合并、认不出的提醒，只由 placing.need_lines 一处说了算


def read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def queue_dir(root):
    return os.path.join(root, ".factory", "queue")


def pump_dir(root):
    d = os.path.join(root, ".factory", "pump")
    os.makedirs(d, exist_ok=True)
    return d


def state_path(root):
    return os.path.join(pump_dir(root), "state.json")


def load_state(root):
    try:
        with open(state_path(root), encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        st = {}
    for key, default in (("inflight", {}), ("env_retries", {}), ("verdicts", {}), ("rounds", {}), ("author_done", {}), ("done_briefs", {})):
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


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def cooling(name):
    """这家额度用完还没恢复（scripts/fac 的 cooling 同一份文件：<恢复时刻> <原因>）。"""
    try:
        with open(os.path.join(fac_home(), "cooldown", name), encoding="utf-8") as f:
            return time.time() < int(f.read().split()[0]) < time.time() + 691200   # 超过 8 天的是写坏了，不算
    except (OSError, ValueError, IndexError):
        return False


def engine_known(name):
    if not name or not re.match(r"^[A-Za-z0-9_-]+$", name):
        return False
    here = os.path.dirname(os.path.abspath(__file__))
    for d in (os.path.join(fac_home(), "engines"), os.path.join(here, "engines")):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return True
    return False


def parse_brief(path):
    """读队列任务书头部。头部行写错要指到行，不让它静默排队或掉进环境失败。"""
    text = read_text(path)
    out = {"role": "", "engine": "", "deps": [], "prio": 5, "brief": path, "errors": [], "text": text}
    seen = {}
    malformed = {}
    key_re = "|".join(HEADER_KEYS)
    for no, line in enumerate(text.splitlines(), 1):
        if no > 80:
            break
        m = re.match(r"^({})：\s*(\S.*)?$".format(key_re), line)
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
        out["engine"] = val.split()[0] if val.split() else ""
        if not engine_known(out["engine"]):
            out["errors"].append("第 {} 行引擎写错：{}（没有这个工人的启动脚本）".format(no, val))
    if "依赖" in seen:
        out["deps"] = [x for x in re.split(r"[,\s]+", seen["依赖"][1]) if x]
    if "优先" in seen:
        no, val = seen["优先"]
        if re.match(r"^\d$", val):
            out["prio"] = int(val)
        else:
            out["errors"].append("第 {} 行优先写错：{}（要 0-9 一位数）".format(no, val))
    if "资源" in seen:
        no, val = seen["资源"]
        rval = val.split("。", 1)[0]
        if not (re.search(r"(?:^|\s)cpu=\d+(?:\.\d+)?(?:\s|$)", rval) and re.search(r"(?:^|\s)mem=\d+(?:\.\d+)?(?:\s|$)", rval)):
            out["errors"].append("第 {} 行资源写错：{}（要有 cpu=<核> mem=<GB>）".format(no, val))
    return out


def scan_queue(root):
    """队列里所有活：.factory/queue/<活名>/brief.md。"""
    qd = queue_dir(root)
    out = {}
    try:
        names = sorted(os.listdir(qd))
    except OSError:
        return out
    for name in names:
        b = os.path.join(qd, name, "brief.md")
        if os.path.isfile(b):
            row = parse_brief(b)
            row["name"] = name
            row["mtime"] = os.path.getmtime(b)
            out[name] = row
    return out


def project_name(root):
    return os.path.basename(os.path.abspath(root))


def active_project_leases(root):
    proj = project_name(root)
    return [x for x in placing.active_leases(placing.read_leases()) if x.get("project") == proj]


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
    quota = os.path.exists(os.path.join(o, "quota-exhausted.txt")) or os.path.exists(os.path.join(o, "ratelimit.txt"))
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


def fac_path():
    return os.path.join(os.path.dirname(os.path.abspath(__file__)), "fac")


def pick_engine(root, role, not_engine=""):
    """没写引擎就问 fac next；审查、验收不选作者那家。"""
    cmd = ["bash", fac_path(), "next", role]
    if not_engine:
        cmd += ["--not", not_engine]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=15, cwd=root)
        first = (p.stdout or "").strip().split()
        return first[0] if first else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def make_worktree(root, job):
    """作者活开工树：照 fac wt 从远端主线开分支。已有就直接用（返工/续派）。"""
    w = os.path.join(root, "_tmp", "wt-" + job)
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
    """事情名：审查/验收的队列名 <活>-审查/<活>-验收 回到本体。"""
    for suf in ("-审查", "-验收", "-accept", "-review"):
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


def prune_ready(root):
    """待合并表去重；已经 fac land 合掉的划掉，免得下次起泵又拿旧行叫醒。"""
    rows = ready_rows(root)
    landed = landed_jobs(root)
    seen, keep = set(), []
    changed = False
    for r in rows:
        if r["job"] in seen or r["job"] in landed:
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
    rows = prune_ready(root)
    if any(r["job"] == job for r in rows):
        return
    rows.append({"ts": time.time(), "job": job, "line": "{:.0f}\t{}".format(time.time(), job)})
    write_ready(root, rows)


class Wake(Exception):
    def __init__(self, reason, action):
        self.reason = reason
        self.action = action


def wake(reason, action):
    raise Wake(reason, action)


def brief_hash(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def find_author_engine(root, thing, st):
    eng = st.get("author_engine", {}).get(thing, "")
    if eng:
        return eng
    tally = os.path.join(root, "_tmp", "factory", "tally.jsonl")
    for line in reversed(read_text(tally).splitlines()):
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if row.get("job") == thing and row.get("role") == "作者":
            return row.get("engine", "")
    return ""


def choose_engine(root, job, spec, st):
    role = spec.get("role", "")
    thing = thing_of(job)
    avoid = find_author_engine(root, thing, st) if role in JUDGE_ROLES else ""
    eng = spec.get("engine") or ""
    if role in JUDGE_ROLES and eng and avoid and places.family(eng) == places.family(avoid):
        eng = ""   # 验收审查写回作者那家也无效：换一家
    if not eng or cooling(eng):
        eng = pick_engine(root, role, avoid) or eng   # 写死的那家额度用完了，先给别家；都没有才照写的，由 fac run 等到恢复
    return eng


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


def launch(root, job, spec, st, children):
    """后台起 fac run；同一件不起两次。"""
    eng = spec.get("_engine") or choose_engine(root, job, spec, st)
    if not eng:
        wake("没有可选的工人", "装一家工人或写好引擎行，再起泵")
    role = spec["role"]
    thing = thing_of(job)
    if role in JUDGE_ROLES and thing != job:
        wt = os.path.join(root, "_tmp", "wt-" + thing)
        if not os.path.exists(os.path.join(wt, ".git")):
            wt, err = make_worktree(root, thing)
        else:
            err = ""
    else:
        wt, err = make_worktree(root, thing if role == "作者" else job)
    if not wt:
        wake("工作树建不出", "{} 开工树失败{}{}。修好仓库/分支后任务书还在队列里，再起泵".format(job, "：" if err else "", err))
    fd = os.path.join(root, "_tmp", "factory", job)
    os.makedirs(fd, exist_ok=True)
    src = read_text(spec["brief"])
    with open(os.path.join(fd, "brief.md"), "w", encoding="utf-8") as f:
        f.write(src)
    logf = os.path.join(pump_dir(root), job + ".log")
    try:
        log_offset = os.path.getsize(logf)
    except OSError:
        log_offset = 0
    env = dict(os.environ)
    env.pop("FAC_NO_QUEUE", None)   # 泵只起试放通过的活；竞争输了就退出回队，不在 fac run 里排队或硬塞本机
    env["FAC_QUEUE_MAX"] = os.environ.get("FAC_PUMP_QUEUE_MAX", "0")
    placement = spec.get("_placement") or {}
    if placement.get("name"):
        env["FAC_PLACE_ONLY"] = placement["name"]
    rcfile = os.path.join(pump_dir(root), job + ".fac-rc")
    try:
        os.unlink(rcfile)
    except OSError:
        pass
    env["FAC_PUMP_RC"] = rcfile
    argv = ["bash", fac_path(), "run", eng, job, wt, str(int(os.environ.get("FAC_PUMP_TMO", "1800"))), role]
    try:
        with open(logf, "ab") as lf:
            p = subprocess.Popen(["bash", "-c", '"$@"; rc=$?; printf "%s\\n" "$rc" > "$FAC_PUMP_RC" 2>/dev/null; exit "$rc"', "fac-pump-run"] + argv,
                                 cwd=root, stdout=lf, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                 env=env, start_new_session=True)
    except OSError as e:
        wake("工人起不来", "{} 的 fac run 没启动：{}。修好本机后任务书还在队列里，再起泵".format(job, e))
    children[p.pid] = p
    # 起了就出队，别等租约登记完：等的那一小段里用户（或自检）再入队的同名任务书会被当成这一份删掉，改过内容的返工也悄悄丢了
    dequeue(root, job)
    st["inflight"][job] = {"pid": p.pid, "proc_start": placing.process_start(p.pid), "engine": eng, "role": role,
                           "started": time.time(), "worktree": wt, "log_offset": log_offset, "brief_hash": brief_hash(src),
                           "place": placement.get("name", ""), "place_type": placement.get("type", ""), "conn": placement.get("conn", ""),
                           "group": placement.get("group", ""), "cpu": placement.get("cpu"), "mem": placement.get("mem")}
    if role in JUDGE_ROLES:
        st["inflight"][job]["author_done_at_start"] = st.get("author_done", {}).get(thing, 0)
    if role == "作者":
        st.setdefault("author_engine", {})[thing] = eng
    save_state(root, st)
    print("派：{}（{}，{}） pid {}".format(job, eng, role, p.pid), flush=True)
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


def placement_check(root, job, eng, spec, extra_leases=None):
    """调同一个 place() 试放（不登记）。返回 (放得下, 放不下原因, 选中的位置)。"""
    try:
        r = placing.place(root, job, eng, spec["role"], spec["brief"], register=False, kind="worker",
                          only=os.environ.get("FAC_HOST", ""), local_only=os.environ.get("FAC_LOCAL_RUN") == "on",
                          engine_present=True, extra_leases=extra_leases)
    except Exception as e:
        return False, "调度出错：{}".format(type(e).__name__), None
    sel = r.get("selected")
    req = r.get("requirements") or {}
    if sel:
        return True, "", {"name": sel.get("name", ""), "type": sel.get("type", ""), "conn": sel.get("conn", ""),
                          "group": sel.get("group", ""), "cpu": req.get("cpu"), "mem": req.get("mem"),
                          "need_warn": req.get("need_warn") or []}
    if req.get("ui_missing"):
        return False, req["ui_missing"] + "。" + placing.UI_ASK, None   # 验收任务书没二选一：不派，说清写哪一行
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
    return False, why, None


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
    return " ".join((text or "").split())[-limit:]


def launch_rc(root, job):
    """泵包的一层 bash 记下的 fac run 退出码；闸门退 2 和工人自己的 rc 要分开。"""
    txt = read_text(os.path.join(pump_dir(root), job + ".fac-rc")).strip()
    try:
        return int(txt)
    except (TypeError, ValueError):
        return None


def gate_excerpt(text):
    """闸门拦下和任务书/工作树用法错都不是环境失败。返回泵日志里的原话。"""
    markers = ("目标还没说清", "方案审", "复审闸", "没有这个角色", "没有这家工人", "任务书不存在", "没有这个工作树", "没有验收", "闸门")
    lines = [x.strip() for x in (text or "").splitlines() if x.strip()]
    for i, line in enumerate(lines):
        if any(m in line for m in markers):
            return compact("\n".join(lines[i:i + 5]))
    return ""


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


def save_and_wake(root, st, reason, action):
    save_state(root, st)
    wake(reason, action)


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
    done = st.get("author_done", {}).get(thing, 0)
    if not done:
        return False
    base = info.get("author_done_at_start")
    if base is None:
        base = info.get("started", 0)
    try:
        return float(base) < float(done)
    except (TypeError, ValueError):
        return True


def finalize_finished(root, st, children):
    """看在跑的活哪件结束了，按角色接下一步。"""
    leases = active_project_leases(root)
    lease_jobs = {x.get("job") for x in leases}
    for job in list(st.get("inflight", {})):
        info = st["inflight"][job]
        if job in lease_jobs:
            continue
        if child_or_process_alive(info, children):
            continue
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
        log = log_since(root, job, info.get("log_offset", 0))
        if placement_waited_out(outcome, log):
            requeue_job(root, job)
            print("收：{} 竞争后放不下，回队等位（不占重派名额）".format(job), flush=True)
            continue
        if outcome.get("quota"):
            requeue_job(root, job)
            save_and_wake(root, st, "额度尽", "{} 的额度用尽了，任务书已放回队列。照 cost.jsonl 看哪家；换一家或等额度恢复再起泵".format(job))
        refusal = ""
        if fac_rc in (2, placing.MAT_RC):   # 2：用法错、闸门拦下；77：任务书点名的材料读不到。都不是环境失败：换场所重派没用，照日志里的话叫醒
            refusal = compact(log) or "fac run 退出 {}".format(fac_rc)
        elif not outcome.get("fresh") or outcome.get("rc") is None:
            refusal = gate_excerpt(log)
        if refusal:
            requeue_job(root, job)
            if fac_rc == 2:
                save_and_wake(root, st, refusal, "{} 没跑起来。按这句改好，再起泵".format(job))
            save_and_wake(root, st, "闸门拦下", "{} 没跑起来：{}。按这句改好，再起泵".format(job, refusal))
        # 旧退出码即使写着 0 也不是本轮结果：按没跑起来处理，绝不能读旧结论
        env_fail = (not outcome.get("fresh")) or outcome.get("rc") != 0
        if env_fail:
            retries = st.setdefault("env_retries", {}).get(job, 0)
            requeue_job(root, job)
            if retries < 1:
                st["env_retries"][job] = retries + 1
                print("收：{} 环境失败（rc={}），换场所重派一次".format(job, outcome.get("rc")), flush=True)
            else:
                save_and_wake(root, st, "环境失败第 2 次", "{} 连派两次都起不来/超时/连不上，任务书已放回队列。看 {} 最后错误；修好机器或换家工人再起泵".format(job, outcome.get("out", "out 目录")))
            continue
        st.setdefault("env_retries", {}).pop(job, None)   # 正常做完，重派名额清零
        if role in JUDGE_ROLES and stale_judge_result(root, st, thing, info):
            print("收：{} 是上一轮{}结果，没算进这一轮".format(job, role), flush=True)
            continue
        dedupe_successful_requeue(root, st, job, info)
        if role == "作者":
            # 新一份作者成果：上一轮的 YES 和待合并行都不能带进这一轮
            st.setdefault("author_done", {})[thing] = time.time()
            st.setdefault("done_briefs", {})[thing] = info.get("brief_hash", "")
            st.setdefault("verdicts", {}).pop(thing, None)
            remove_ready(root, thing)
            enqueued = []
            for kind, suffix, rname in (("accept.md", "-验收", "验收"), ("review.md", "-审查", "审查")):
                src = copy_brief_src(root, thing, kind)
                if not src:
                    continue
                text = read_text(src)
                if "角色：" not in text:
                    text = "角色：{}\n".format(rname) + text
                enqueue(root, thing + suffix, text, rname)
                enqueued.append(rname)
            print("收：{}（作者）交了{}{}".format(job, "，入队" if enqueued else "", "、".join(enqueued) if enqueued else "；队列目录没有 accept.md/review.md，不接下一步"), flush=True)
        elif role in JUDGE_ROLES:
            verdict = outcome.get("verdict") or "判不了"
            if verdict != "YES":
                rounds = st.setdefault("rounds", {})
                rounds[thing] = rounds.get(thing, 0) + 1
                save_state(root, st)
                if rounds[thing] >= 3:
                    wake("第 3 轮还不过", "{} 第 3 轮返工还没过。先审任务书和方案（完成条件够不够、病因对不对、该不该拆），再决定怎么派".format(thing))
                if verdict == "NO":
                    wake("{} NO".format(role), "{} 的{}判了 NO。把两边意见合成一份返工任务书重新入队，再起泵。意见在 {}".format(thing, role, outcome.get("out", "")))
                wake("{} 判不了".format(role), "{} 的{}没写出能认的结论（算没过）。看 {}，补齐证据或改任务书后重新入队，再起泵".format(thing, role, outcome.get("out", "")))
            st.setdefault("verdicts", {}).setdefault(thing, {})[role] = "YES"
            both = all(st["verdicts"][thing].get(r) == "YES" for r in JUDGE_ROLES)
            if both:
                append_ready(root, thing)
                print("收：{} 验收审查双 YES，进待合并".format(thing), flush=True)
            save_state(root, st)
    save_state(root, st)


def dependency_known(root, dep, queue, inflight, ready):
    if dep in ready or dep in queue or dep in inflight:
        return True
    return os.path.isdir(os.path.join(root, "_tmp", "factory", dep))


def dispatch(root, st):
    """对依赖已满足的，按优先、先来后到逐件试放；放得下就起。返回 (派了几件, 留队原因)。"""
    queue = scan_queue(root)
    ready = {r["job"] for r in prune_ready(root)}
    landed = landed_jobs(root)
    leases = active_project_leases(root)
    inflight = set(st.get("inflight", {})) | {x.get("job") for x in leases}
    rows = sorted(queue.values(), key=lambda x: (-x["prio"], x["mtime"], x["name"]))
    launched, blockers = 0, []
    for spec in rows:
        job = spec["name"]
        if spec.get("errors"):
            wake("任务书写错", "{}：{}。改 .factory/queue/{}/brief.md 后再起泵".format(job, "；".join(spec["errors"]), job))
        if job in inflight:
            continue
        if job in ready and spec.get("role") == "作者" and brief_hash(read_text(spec["brief"])) == st.get("done_briefs", {}).get(job, "不可能相同"):
            wake("已双 YES，等合并", "{} 已经双 YES 在待合并表里，不用重跑。fac land 合并后再派后续；内容要改就改任务书".format(job))
        if not spec.get("role"):
            wake("任务书写错", "{} 缺 角色：行。补上后再起泵".format(job))
        missing = []
        waiting = []
        for d in spec.get("deps") or []:
            if d in ready or d in landed:
                continue
            if dependency_known(root, d, queue, inflight, ready):
                waiting.append(d)
            else:
                missing.append(d)
        if missing:
            wake("任务书写错", "{} 的依赖写错：{} 不在队列、在跑活或结果目录里。改依赖行后再起泵".format(job, "、".join(missing)))
        if waiting:
            blockers.append("{} 等依赖 {}".format(job, "、".join(waiting)))
            continue
        eng = choose_engine(root, job, spec, st)
        if not eng:
            blockers.append("{} 没有可选的工人".format(job))
            continue
        spec["_engine"] = eng
        extra = inflight_reservations(root, st, active_project_leases(root))
        ok, why, placement = placement_check(root, job, eng, spec, extra)
        if not ok:
            blockers.append("{} 放不下：{}".format(job, why))
            continue
        spec["_placement"] = placement
        if launch(root, job, spec, st, dispatch.children):   # 出队在 launch 里，起进程后马上做
            for w in placement.get("need_warn") or []:
                print("提醒：{}".format(w), flush=True)   # 需要行没认出来的：派工时说出来，不许静默
            inflight.add(job)
            launched += 1
    return launched, blockers


dispatch.children = {}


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


def update_stuck(root, st, launched, blockers):
    busy = bool(st.get("inflight")) or bool(active_project_leases(root))
    if launched or busy or not blockers:
        st.pop("stuck_key", None)
        st.pop("stuck_since", None)
        return
    key = "\n".join(blockers)
    now = time.time()
    if st.get("stuck_key") != key:
        st["stuck_key"] = key
        st["stuck_since"] = now
        return
    limit = float(os.environ.get("FAC_PUMP_STUCK_S", "60"))
    if now - float(st.get("stuck_since", now)) >= limit:
        detail = "；".join(blockers[:5])
        save_and_wake(root, st, "队列派不动", "有活但 {} 秒一直派不动：{}。改任务书、资源或场所后再起泵".format(int(limit), detail))


def pump(root, minutes=0, poll=None):
    lock_fd = lock_pump(root)
    if lock_fd is None:
        print("已有泵在跑：{}".format(os.path.join(pump_dir(root), "lock")), flush=True)
        return 2
    st = load_state(root)
    leases = active_project_leases(root)
    for x in leases:
        job = x.get("job")
        if job and job not in st["inflight"]:
            old_brief = os.path.join(root, "_tmp", "factory", job, "brief.md")
            st["inflight"][job] = {"pid": x.get("pid", 0), "proc_start": x.get("proc_start", ""), "engine": x.get("engine", ""), "role": x.get("role", ""),
                                   "started": x.get("ts", time.time()), "worktree": "", "recovered": True, "log_offset": 0, "brief_hash": brief_hash(read_text(old_brief))}
    save_state(root, st)
    started = time.time()
    poll = float(os.environ.get("FAC_PUMP_POLL", poll or 60))
    deadline = started + minutes * 60 if minutes else None
    while True:
        st["loops"] = int(st.get("loops", 0)) + 1
        finalize_finished(root, st, dispatch.children)
        rows = prune_ready(root)
        if len(rows) >= 3:
            wake("该合一批", "待合并攒到 {} 件（{}）：跑一次批量合并（fac land），合完再起泵".format(len(rows), "、".join(r["job"] for r in rows)))
        if rows and time.time() - rows[0]["ts"] >= int(os.environ.get("FAC_PUMP_BATCH_S", "3600")):
            wake("该合一批", "最老的 {} 等了 60 分钟：跑一次批量合并（fac land），合完再起泵".format(rows[0]["job"]))
        queue = scan_queue(root)
        leases = active_project_leases(root)
        if not queue and not leases and not st.get("inflight"):
            wake("队列空了", "资源空着但没活可派：写下一批任务书进 .factory/queue/，再起泵")
        launched, blockers = dispatch(root, st)
        update_stuck(root, st, launched, blockers)
        st["settled"] = int(st.get("settled", 0)) + 1
        save_state(root, st)
        if deadline and time.time() >= deadline:
            print("泵到点退出（{} 分钟），没叫的事".format(minutes), flush=True)
            return 0
        wait_for_trigger(root, min(poll, 60))


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--minutes", type=float, default=0)
    args = ap.parse_args(argv)
    try:
        return pump(args.root, args.minutes)
    except Wake as w:
        print("叫醒：{}：{}".format(w.reason, w.action), flush=True)
        return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
