#!/usr/bin/env python3
"""持续派活的泵：主管不守着一件件等。只做机械的事——派、收、按规则接下一步；要人判断就退出叫醒。

Input:  .factory/queue/<活名>/brief.md（头部行：角色：、引擎：、资源：、需要：、依赖：、优先：）；
        占用账 ~/.config/factory/leases/；out 目录的 rc 和结论行
Output: 后台起 fac run；.factory/queue/ready.tsv 记验收审查双 YES；.factory/pump/state.json 泵的状态
Pos:    调度改造第 9 步。场所决定只调 placing.place()，不自己算。触发：一件结束、队列新增、60 秒兜底。
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import placing  # noqa: E402

ROLES = ("作者", "审查", "验收", "设计", "调研")
JUDGE_ROLES = ("审查", "验收")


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
            return json.load(f)
    except (OSError, ValueError):
        return {"inflight": {}, "env_retries": {}, "verdicts": {}, "rounds": {}, "place_fails": {}, "dispatched": {}}


def save_state(root, st):
    p = state_path(root)
    tmp = p + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(json.dumps(st, ensure_ascii=False, sort_keys=True) + "\n")
    os.replace(tmp, p)


def parse_brief(path):
    """读队列任务书头部：角色/引擎/资源/需要/依赖/优先。"""
    text = read_text(path)
    out = {"role": "", "engine": "", "deps": [], "prio": 5, "brief": path}
    m = re.search(r"^角色：\s*(\S+)", text, re.M)
    if m:
        out["role"] = m.group(1)
    m = re.search(r"^引擎：\s*(\S+)", text, re.M)
    if m:
        out["engine"] = m.group(1)
    m = re.search(r"^依赖：\s*(.+)$", text, re.M)
    if m:
        out["deps"] = [x for x in re.split(r"[,\s]+", m.group(1).strip()) if x]
    m = re.search(r"^优先：\s*(\d)", text, re.M)
    if m:
        out["prio"] = int(m.group(1))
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


def out_dir(root, job, engine):
    return os.path.join(root, "_tmp", "factory", job, "out-" + engine)


def read_outcome(root, job, engine):
    """读一件活的结果：rc、verdict（YES/NO/判不了/空）、额度尽、stderr 尾部。照 fac 的 verdict() 口径。"""
    base = os.path.join(root, "_tmp", "factory", job)
    outs = []
    try:
        outs = sorted((x for x in os.listdir(base) if x.startswith("out-")), key=lambda x: os.path.getmtime(os.path.join(base, x)), reverse=True)
    except OSError:
        pass
    if not outs:
        return {"rc": None, "verdict": "", "quota": False}
    o = os.path.join(base, outs[0])
    rc_txt = read_text(os.path.join(o, "rc")).strip()
    try:
        rc = int(rc_txt)
    except ValueError:
        rc = None
    quota = os.path.exists(os.path.join(o, "quota-exhausted.txt")) or os.path.exists(os.path.join(o, "ratelimit.txt"))
    verdict = ""
    if rc == 0:
        lines = [x for x in read_text(os.path.join(o, "stdout.txt")).splitlines() if "结论：" in x or "结论:" in x]
        if lines:
            last = lines[-1].strip().strip("*# \r").rstrip("。")
            if last in ("结论：YES", "结论:YES"):
                verdict = "YES"
            elif last in ("结论：NO", "结论:NO"):
                verdict = "NO"
            else:
                verdict = "判不了"
    return {"rc": rc, "verdict": verdict, "quota": quota, "out": o}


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
    if os.path.isdir(w):
        return w
    base = os.environ.get("FAC_BASE", "main")
    br = "factory/" + job
    subprocess.run(["git", "-C", root, "fetch", "-q", "origin"], capture_output=True, timeout=60)
    p = subprocess.run(["git", "-C", root, "worktree", "add", "-q", "-b", br, w, "origin/" + base], capture_output=True, text=True, timeout=120)
    if p.returncode != 0:
        # 分支已存在（返工重派）：直接用现有分支开工作树
        p = subprocess.run(["git", "-C", root, "worktree", "add", "-q", w, br], capture_output=True, text=True, timeout=120)
    return w if os.path.isdir(w) else ""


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


def enqueue(root, name, brief_text, role, engine="", deps=None, prio=5):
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


def ready_path(root):
    return os.path.join(queue_dir(root), "ready.tsv")


def ready_rows(root):
    rows = []
    for line in read_text(ready_path(root)).splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            rows.append({"ts": float(parts[0]), "job": parts[1], "line": line})
    return rows


class Wake(Exception):
    def __init__(self, reason, action):
        self.reason = reason
        self.action = action


def wake(reason, action):
    raise Wake(reason, action)


def launch(root, job, spec, st):
    """后台起 fac run；同一件不起两次。返回是否起来了。"""
    eng = spec.get("engine") or pick_engine(root, spec["role"], st.get("author_engine", {}).get(thing_of(job), "") if spec["role"] in JUDGE_ROLES else "")
    if not eng:
        wake("没有可选的工人", "装一家工人或写好引擎行，再起泵")
    role = spec["role"]
    thing = thing_of(job)
    if role in JUDGE_ROLES and thing != job:
        wt = os.path.join(root, "_tmp", "wt-" + thing)
        if not os.path.isdir(wt):
            wt = make_worktree(root, thing)
    else:
        wt = make_worktree(root, thing if role == "作者" else job)
    if not wt:
        return False
    # 任务书落到 _tmp/factory/<活>/brief.md（fac run 从这里读）
    fd = os.path.join(root, "_tmp", "factory", job)
    os.makedirs(fd, exist_ok=True)
    src = read_text(spec["brief"])
    with open(os.path.join(fd, "brief.md"), "w", encoding="utf-8") as f:
        f.write(src)
    logf = os.path.join(pump_dir(root), job + ".log")
    env = dict(os.environ)
    env.setdefault("FAC_NO_QUEUE", "")   # 留空=不设；真正的不排队靠下面 max
    env["FAC_QUEUE_MAX"] = os.environ.get("FAC_PUMP_QUEUE_MAX", "120")   # 泵测过放得下才起；万一竞争输了，fac 自己最多再等 2 分钟
    with open(logf, "ab") as lf:
        p = subprocess.Popen(["bash", fac_path(), "run", eng, job, wt, str(int(os.environ.get("FAC_PUMP_TMO", "1800"))), role],
                             cwd=root, stdout=lf, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                             env=env, start_new_session=True)
    st["inflight"][job] = {"pid": p.pid, "engine": eng, "role": role, "started": time.time(), "worktree": wt}
    if role == "作者":
        st.setdefault("author_engine", {})[thing] = eng
    save_state(root, st)
    print("派：{}（{}，{}） pid {}".format(job, eng, role, p.pid), flush=True)
    return True


def fits(root, job, spec):
    """调同一个 place() 试放（不登记）。放得下返回 True。"""
    eng = spec.get("engine") or "devin"   # 试放只问资源面；引擎缺省不影响工具/资源
    try:
        r = placing.place(root, job, eng, spec["role"], spec["brief"], register=False, kind="worker", engine_present=True)
    except Exception:
        return False
    return bool(r.get("selected"))


def pid_alive(pid):
    # 僵尸也算死：泵收的子进程退出后没被 wait 之前，kill(pid,0) 照样成功
    try:
        os.kill(int(pid), 0)
    except (OSError, ValueError):
        return False
    try:
        with open("/proc/{}/stat".format(int(pid))) as f:
            if f.read().rsplit(")", 1)[1].split()[0] == "Z":
                return False
    except (OSError, IndexError):
        pass
    return True


def finalize_finished(root, st):
    """看在跑的活哪件结束了，按角色接下一步。"""
    leases = active_project_leases(root)
    lease_jobs = {x.get("job") for x in leases}
    for job in list(st.get("inflight", {})):
        info = st["inflight"][job]
        if job in lease_jobs:
            continue
        # 登记没了但 fac run 本体可能还在收尾：进程还活着就再等等
        if pid_alive(info.get("pid", 0)):
            continue
        st["inflight"].pop(job, None)
        outcome = read_outcome(root, job, info.get("engine", ""))
        role = info.get("role", "")
        thing = thing_of(job)
        place_fails = st.setdefault("place_fails", {})
        if outcome.get("quota"):
            save_state(root, st)
            wake("额度尽", "{} 的额度用尽了，照 cost.jsonl 看哪家；换一家或等额度恢复再起泵".format(job))
        env_fail = (outcome.get("rc") not in (0,)) and outcome.get("verdict") not in ("YES", "NO")
        if env_fail:
            retries = st.setdefault("env_retries", {}).get(job, 0)
            if retries < 1:
                st["env_retries"][job] = retries + 1
                # 环境失败不算一轮：任务书放回队列换场所重派一次
                brief = os.path.join(root, "_tmp", "factory", job, "brief.md")
                if os.path.isfile(brief):
                    enqueue(root, job, read_text(brief), role)
                print("收：{} 环境失败（rc={}），换场所重派一次".format(job, outcome.get("rc")), flush=True)
            else:
                place = ""
                save_state(root, st)
                wake("环境失败第 2 次", "{} 连派两次都起不来/超时/连不上。看 {} 最后错误；修好机器或换家工人再起泵".format(job, outcome.get("out", "out 目录")))
            continue
        place_fails.clear()   # 有活正常走完，连续失败清零
        if role == "作者":
            # 作者交了：验收和审查同时入队（任务书事先放在队列目录里），同一个提交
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
            if verdict == "NO":
                rounds = st.setdefault("rounds", {})
                rounds[thing] = rounds.get(thing, 0) + 1
                save_state(root, st)
                if rounds[thing] >= 3:
                    wake("第 3 轮还不过", "{} 第 3 轮返工还没过。先审任务书和方案（完成条件够不够、病因对不对、该不该拆），再决定怎么派".format(thing))
                wake("{} NO".format(role), "{} 的{}判了 NO。把两边意见合成一份返工任务书重新入队，再起泵。意见在 {}".format(thing, role, outcome.get("out", "")))
            if verdict == "YES":
                st.setdefault("verdicts", {}).setdefault(thing, {})[role] = "YES"
                both = all(st["verdicts"][thing].get(r) == "YES" for r in JUDGE_ROLES)
                have = {s for s in ("-验收", "-审查") if st["verdicts"][thing].get(s)}
                if both:
                    with open(ready_path(root), "a", encoding="utf-8") as f:
                        f.write("{:.0f}\t{}\n".format(time.time(), thing))
                    print("收：{} 验收审查双 YES，进待合并".format(thing), flush=True)
            save_state(root, st)
    save_state(root, st)


def dispatch(root, st):
    """对依赖已满足的，按优先、先来后到逐件试放；放得下就起。"""
    queue = scan_queue(root)
    ready = {r["job"] for r in ready_rows(root)}
    inflight = set(st.get("inflight", {})) | {x.get("job") for x in active_project_leases(root)}
    rows = sorted(queue.values(), key=lambda x: (-x["prio"], x["mtime"], x["name"]))
    for spec in rows:
        job = spec["name"]
        if job in inflight:
            continue
        if not spec.get("role"):
            print("留队：{} 没写角色行".format(job), flush=True)
            continue
        deps = [d for d in spec.get("deps") or []]
        if any(d not in ready for d in deps):
            continue
        # 审查/验收两边齐了才判双 YES；另一半还在跑或还没派就不算依赖没完
        if not fits(root, job, spec):
            continue
        st["dispatched"][job] = time.time()
        if launch(root, job, spec, st):
            dequeue(root, job)
            inflight.add(job)


def pump(root, minutes=0, poll=None):
    st = load_state(root)
    # 重起的泵：占用账里这个项目还在跑的，补回 inflight（不重复起）
    leases = active_project_leases(root)
    for x in leases:
        job = x.get("job")
        if job and job not in st["inflight"]:
            st["inflight"][job] = {"pid": x.get("pid", 0), "engine": x.get("engine", ""), "role": x.get("role", ""),
                                   "started": x.get("ts", time.time()), "worktree": "", "recovered": True}
    save_state(root, st)
    started = time.time()
    poll = float(os.environ.get("FAC_PUMP_POLL", poll or 5))
    deadline = started + minutes * 60 if minutes else None
    last_sig = None
    while True:
        finalize_finished(root, st)
        # 批次合并叫醒：攒到 3 件或最老等了 60 分钟
        rows = ready_rows(root)
        if len(rows) >= 3:
            wake("该合一批", "待合并攒到 {} 件（{}）：跑一次批量合并（fac land），合完再起泵".format(len(rows), "、".join(r["job"] for r in rows)))
        if rows and time.time() - rows[0]["ts"] >= int(os.environ.get("FAC_PUMP_BATCH_S", "3600")):
            wake("该合一批", "最老的 {} 等了 60 分钟：跑一次批量合并（fac land），合完再起泵".format(rows[0]["job"]))
        # 队列空而资源空：该写下一批任务书
        queue = scan_queue(root)
        leases = active_project_leases(root)
        if not queue and not leases and not st.get("inflight"):
            wake("队列空了", "资源空着但没活可派：写下一批任务书进 .factory/queue/，再起泵")
        dispatch(root, st)
        save_state(root, st)
        if deadline and time.time() >= deadline:
            print("泵到点退出（{} 分钟），没叫的事".format(minutes), flush=True)
            return 0
        # 触发：占用账或队列有变动就提前醒，60 秒兜底
        sig_parts = []
        try:
            sig_parts.append(str(os.path.getmtime(placing.leases_dir())))
        except OSError:
            pass
        try:
            sig_parts.append(str(os.path.getmtime(queue_dir(root))))
        except OSError:
            pass
        sig = "|".join(sig_parts)
        if last_sig is not None and sig != last_sig:
            last_sig = sig
            continue
        last_sig = sig
        time.sleep(min(poll, 60))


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
