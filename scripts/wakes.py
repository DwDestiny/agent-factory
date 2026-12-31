#!/usr/bin/env python3
"""叫醒账：一条叫醒记下它说的是哪件事的哪个状态，读的时候按现在的真实状态判还作不作数。

Input:  <项目>/.factory/pump/events.jsonl（+ .1 轮转）、events.read（已读游标）、events.pending.json（主控不在时的暂存）、
        项目运行态（.factory/queue/、.factory/pump/state.json、_tmp/factory/、占用账 ~/.config/factory/leases/）
Output: 判过还作数的叫醒（按“要你决定的 / 没跑起来的 / 可以合的”排）、过期的条数和明细；写/改事件、暂存、已读游标
Pos:    scripts/pump.py（fac pump 等叫醒、--step、写事件）和 scripts/dispatch.py（status、health）共用；
        判断只在 judge_event / snapshot 这一处，别处不许自己认状态。旧格式（没有 state/snap/count/last 的）照读，按现在的状态判。
"""
import calendar
import contextlib
import fcntl
import hashlib
import json
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import placing  # noqa: E402

EVENTS_MAX = 1024 * 1024
QUIET_S = 1800.0   # 主控多久没读（秒）：超过了同样的事只暂存，不再往账里加；有人读了再按当时的状态生成
RUNNING_GRACE_S = 120.0   # running/ 登记刚写这么久的先不当死登记清
KEY_ORDER = ("id", "t", "job", "reason", "action", "state", "thing", "cat", "level", "snap", "count", "last")
SINGLETON_PROJECT_REASONS = ("该合一批",)


def _env_float(name, default):
    try:
        v = float(os.environ.get(name, default))
        return v if v > 0 else default
    except (TypeError, ValueError):
        return default


def quiet_s():
    return _env_float("FAC_WAKE_QUIET_S", QUIET_S)


def running_grace_s():
    return _env_float("FAC_PUMP_RUNNING_GRACE_S", RUNNING_GRACE_S)


def read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                return f.read()
        except OSError:
            return ""


def pump_dir(root):
    return os.path.join(root, ".factory", "pump")


def events_path(root):
    return os.path.join(pump_dir(root), "events.jsonl")


def read_path(root):
    return os.path.join(pump_dir(root), "events.read")


def pending_path(root):
    return os.path.join(pump_dir(root), "events.pending.json")


def expired_path(root):
    return os.path.join(pump_dir(root), "events.expired.jsonl")


def lock_path(root):
    return os.path.join(pump_dir(root), "events.lock")


@contextlib.contextmanager
def event_lock(root):
    d = pump_dir(root)
    try:
        os.makedirs(d, exist_ok=True)
        fd = os.open(lock_path(root), os.O_RDWR | os.O_CREAT, 0o600)
    except OSError:
        yield
        return
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        except OSError:
            pass
        try:
            os.close(fd)
        except OSError:
            pass


def thing_of(job):
    """事情名：审查/验收的队列名 <活>-审查/<活>-验收 回到本体。"""
    for suf in ("-审查", "-验收", "-accept", "-review"):
        if job.endswith(suf):
            return job[:-len(suf)]
    return job


def parse_time(s):
    if s is None:
        return None
    if isinstance(s, (int, float)):
        return float(s)
    s = str(s).strip()
    if not s:
        return None
    try:
        return float(s)
    except ValueError:
        pass
    for fmt in ("%Y-%m-%dT%H:%M:%SZ", "%Y-%m-%dT%H:%M:%S", "%Y-%m-%d %H:%M:%S"):
        try:
            return float(calendar.timegm(time.strptime(s[:len(time.strftime(fmt, time.gmtime(0)))], fmt)))
        except (ValueError, OverflowError):
            continue
    try:
        return float(time.mktime(time.strptime(s, "%Y-%m-%dT%H:%M:%SZ")))
    except (ValueError, OverflowError, TypeError):
        return None


def iso(t=None):
    if t is None:
        t = time.time()
    elif isinstance(t, str):
        v = parse_time(t)
        t = v if v is not None else time.time()
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))


def _as_int(v, default=0):
    try:
        return int(v)
    except (TypeError, ValueError):
        return default


def dumps_row(row):
    """事件一行的写法：老的四个键顺序照旧（id,t,job,reason,action，测试按 job 紧跟 reason 找），新键跟在后面。"""
    order = [k for k in KEY_ORDER if k in row] + [k for k in row if k not in KEY_ORDER]
    return json.dumps({k: row[k] for k in order}, ensure_ascii=False)


def read_cursor(root):
    return placing.read_uint_text(read_text(read_path(root)), 1, 0)   # 从文件读数只走边界闸：只收非负整数，写坏的当没有


def _atomic_write(path, text):
    tmp = "{}.tmp.{}".format(path, os.getpid())
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    finally:
        try:
            if os.path.exists(tmp):
                os.unlink(tmp)
        except OSError:
            pass


def mark_read(root, last_id):
    """已读游标：写临时文件再换名，只增不减。两个泵同时读也不许回退。"""
    last_id = _as_int(last_id, 0)
    with event_lock(root):
        cur = read_cursor(root)
        if last_id <= cur:
            return
        _atomic_write(read_path(root), str(last_id) + "\n")


def rows_from_file(path, include_bad=False):
    out = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.rstrip("\n")
                if not line.strip():
                    continue
                try:
                    d = json.loads(line)
                except ValueError:
                    if include_bad:
                        out.append(None)
                    continue
                if isinstance(d, dict):
                    out.append(d)
                elif include_bad:
                    out.append(None)
    except OSError:
        pass
    return out


def all_rows(root):
    # .1 是旧的一份，按时间在前；当前文件在后
    return rows_from_file(events_path(root) + ".1") + rows_from_file(events_path(root))


def unread_in(path, cur):
    return [r for r in rows_from_file(path) if _as_int(r.get("id", 0), 0) > cur]


def unread_raw(root):
    cur = read_cursor(root)
    return [r for r in all_rows(root) if _as_int(r.get("id", 0), 0) > cur]


def max_event_id(root):
    last = 0
    for r in all_rows(root):
        last = max(last, _as_int(r.get("id", 0), 0))
    return last


def next_event_id(root, st=None):
    """事件 id 只增不减：state.json 写坏了也不许从 1 重来。"""
    nid = 1
    if isinstance(st, dict):
        try:
            nid = int(st.get("ev_next", 1) or 1)
        except (TypeError, ValueError):
            nid = 1
    return max(nid, read_cursor(root) + 1, max_event_id(root) + 1)


def wake_fingerprint(reason, action):
    text = str(reason or "") + "\n" + str(action or "")
    text = re.sub(r"\d{1,2}-\d{1,2} \d{1,2}:\d{2}", "某时", text)
    text = re.sub(r"\d{1,2}:\d{2}(?::\d{2})?", "某时", text)
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def _match_job(name, job, thing):
    if not job:
        return bool(name)
    return name == job or thing_of(name) == thing


class ProjectState:
    """项目此刻的运行态快照（一次读盘的缓存）：队列、在跑、停着、待合并、已合并、结果目录、工作树。"""

    def __init__(self, root, now=None):
        self.root = root
        self.now = time.time() if now is None else now
        self.project = os.path.basename(os.path.abspath(root))
        self.queue = {}
        qd = os.path.join(root, ".factory", "queue")
        try:
            names = sorted(os.listdir(qd))
        except OSError:
            names = []
        for name in names:
            b = os.path.join(qd, name, "brief.md")
            try:
                if not os.path.isfile(b):
                    continue
                txt = read_text(b)
                self.queue[name] = {"mtime": os.path.getmtime(b), "hash": hashlib.sha256(txt.encode("utf-8")).hexdigest(),
                                    "brief": b, "text": txt}
            except OSError:
                pass
        self.ready = {}
        rp = os.path.join(qd, "ready.tsv")
        for line in read_text(rp).splitlines():
            parts = line.split("\t")
            if len(parts) >= 2:
                try:
                    ts = float(parts[0])
                except ValueError:
                    ts = self.now
                job = parts[1]
                self.ready[job] = max(ts, self.ready.get(job, 0.0))
        self.landed = {}
        lp = os.path.join(root, "_tmp", "factory", "landed.tsv")
        for line in read_text(lp).splitlines():
            parts = line.split("\t")
            if len(parts) >= 3:
                ts = parse_time(parts[0]) or 0.0
                key = parts[2]
                self.landed[key] = max(ts, self.landed.get(key, 0.0))
                if key.startswith("factory-"):
                    k2 = key[len("factory-"):]
                    self.landed[k2] = max(ts, self.landed.get(k2, 0.0))
        self.st = {}
        try:
            with open(os.path.join(pump_dir(root), "state.json"), encoding="utf-8") as f:
                d = json.load(f)
            if isinstance(d, dict):
                self.st = d
        except (OSError, ValueError):
            pass
        self.inflight = self.st.get("inflight") if isinstance(self.st.get("inflight"), dict) else {}
        self.suspended = self.st.get("suspended") if isinstance(self.st.get("suspended"), dict) else {}
        self.verdicts = self.st.get("verdicts") if isinstance(self.st.get("verdicts"), dict) else {}
        self.leases = []
        try:
            for row in placing.read_leases():
                proj = row.get("project")
                rt = row.get("root")
                if proj not in (self.project, None) and not (rt and os.path.realpath(rt) == os.path.realpath(root)):
                    continue
                if proj is None and rt and os.path.realpath(rt) != os.path.realpath(root):
                    continue
                alive = placing.process_alive(row.get("pid", 0), row.get("proc_start", ""))
                if row.get("held") and not alive:
                    continue   # 标保留、进程已退：不是还在跑
                if alive or row.get("lost") or row.get("held"):
                    self.leases.append(row)
        except Exception:
            self.leases = []
        self.quota_wait = set()
        qwd = os.path.join(root, "_tmp", "factory", "quota-wait")
        try:
            qnames = sorted(os.listdir(qwd))
        except OSError:
            qnames = []
        for name in qnames:
            p = os.path.join(qwd, name)
            if not os.path.isfile(p):
                continue
            try:
                f = read_text(p).rstrip("\n").split("\t")
                if placing.quota_row_alive(f):
                    self.quota_wait.add(f[3] if len(f) > 3 and f[3] else name.split("@", 1)[0])
            except Exception:
                continue
        self.running = []
        rd = os.path.join(root, "_tmp", "factory", "running")
        try:
            rnames = sorted(os.listdir(rd))
        except OSError:
            rnames = []
        for name in rnames:
            p = os.path.join(rd, name)
            if not os.path.isfile(p):
                continue
            try:
                f = read_text(p).split("\t")
                if len(f) < 6:
                    continue
                pid, job, t0 = _as_int(f[0]), f[1], _as_int(f[5])
                if not job:
                    continue
                if _running_alive(p, pid, t0, f[7] if len(f) > 7 else ""):
                    self.running.append({"job": job, "t0": t0 or os.path.getmtime(p), "token": f[6] if len(f) > 6 else ""})
            except (OSError, ValueError):
                continue
        self.out_ts = {}
        base = os.path.join(root, "_tmp", "factory")
        try:
            jnames = sorted(os.listdir(base))
        except OSError:
            jnames = []
        for jn in jnames:
            jd = os.path.join(base, jn)
            try:
                outs = sorted(os.listdir(jd))
            except OSError:
                continue
            ts = 0.0
            for on in outs:
                if not on.startswith("out-"):
                    continue
                for fn in ("rc", "worker-rc"):
                    fp = os.path.join(jd, on, fn)
                    try:
                        ts = max(ts, os.path.getmtime(fp))
                    except OSError:
                        pass
            if ts:
                self.out_ts[jn] = ts

    def _worktree(self, job, thing):
        wt = ""
        texts = []
        for p in (os.path.join(self.root, ".factory", "queue", job, "brief.md"),
                  os.path.join(self.root, "_tmp", "factory", job, "brief.md")):
            if os.path.isfile(p):
                texts.append(read_text(p))
        info = self.inflight.get(job) if isinstance(self.inflight, dict) else None
        if isinstance(info, dict) and info.get("worktree"):
            wt = str(info.get("worktree"))
        if not wt:
            for txt in texts:
                m = re.search(r"(?m)^[-*\s]*(?:作者)?工作树\s*[:：]\s*(\S+)", txt)
                if m:
                    wt = m.group(1)
                    break
        if not wt:
            guess = os.path.join(self.root, "_tmp", "wt-" + thing)
            if os.path.exists(guess):
                wt = guess
        if wt and not os.path.isabs(wt):
            wt = os.path.join(self.root, wt)
        return wt

    def snapshot(self, job):
        job = str(job or "")
        thing = thing_of(job) if job else ""
        queue_names = sorted(self.queue.keys())
        if job:
            queue_jobs = [n for n in queue_names if _match_job(n, job, thing)]
            exact_brief = self.queue.get(job)
            brief_hash = exact_brief["hash"] if exact_brief else ""
            if not brief_hash:
                for n in queue_jobs:
                    if self.queue[n]["hash"]:
                        brief_hash = self.queue[n]["hash"]
                        break
            stopped = any(k == job or thing_of(k) == thing for k in self.suspended)
            active = []
            active_started = 0.0
            for k, info in self.inflight.items():
                if not _match_job(k, job, thing):
                    continue
                info = info if isinstance(info, dict) else {}
                started = 0.0
                try:
                    started = float(info.get("started", 0) or 0)
                except (TypeError, ValueError):
                    started = 0.0
                if started:
                    active_started = max(active_started, started)
                active.append("{}|{}|{}".format(k, info.get("round") or "", info.get("started") or 0))
            for row in self.leases:
                if not _match_job(str(row.get("job") or ""), job, thing):
                    continue
                try:
                    started = float(row.get("ts", 0) or 0)
                except (TypeError, ValueError):
                    started = 0.0
                if started:
                    active_started = max(active_started, started)
                active.append("lease|{}|{}|{}".format(row.get("job") or "", row.get("pid") or 0, row.get("ts") or 0))
            for r in self.running:
                if not _match_job(r["job"], job, thing):
                    continue
                active.append("run|{}|{}|{}".format(r["job"], r["t0"], r["token"]))
                if r.get("t0"):
                    active_started = max(active_started, float(r["t0"]))
            active.sort()
            ready_names = sorted(n for n in self.ready if _match_job(n, job, thing) or n == thing)
            ready_ts = max([self.ready.get(n, 0.0) for n in ready_names] or [0.0])
            if ready_names and not ready_ts:
                ready_ts = self.now
            ready = bool(ready_names)
            keys = [job, thing, "factory-" + job, "factory-" + thing]
            landed_ts = max([self.landed.get(k, 0.0) for k in keys] or [0.0])
            out_names = {job, thing, thing + "-验收", thing + "-审查", thing + "-accept", thing + "-review"}
            out_vals = [v for k, v in self.out_ts.items() if k in out_names]
            out_ts = max(out_vals) if out_vals else 0.0
            v = self.verdicts.get(thing) if isinstance(self.verdicts, dict) else None
            both_yes = isinstance(v, dict) and v.get("验收") == "YES" and v.get("审查") == "YES"
            if active:
                phase = "running"
            elif ready:
                phase = "ready"
            elif stopped:
                phase = "stopped"
            elif queue_jobs:
                phase = "queued"
            elif landed_ts:
                phase = "merged"
            elif out_ts:
                phase = "done"
            else:
                phase = "gone"
            wt = self._worktree(job, thing)
            return {"job": job, "thing": thing, "phase": phase, "queue_jobs": queue_jobs,
                    "queued": bool(queue_jobs), "stopped": stopped, "brief": brief_hash,
                    "active": active, "active_started": active_started,
                    "ready": ready, "ready_jobs": ready_names, "ready_ts": ready_ts,
                    "landed_ts": landed_ts, "out_ts": out_ts, "both_yes": both_yes,
                    "quota_wait": job in self.quota_wait or thing in self.quota_wait,
                    "wt": wt, "wt_present": bool(wt and os.path.exists(wt))}
        # 项目级（job 为空）：队列空了 / 队列派不动 / 该合一批 / 一步出错
        active = []
        for k, info in self.inflight.items():
            info = info if isinstance(info, dict) else {}
            active.append("{}|{}|{}".format(k, info.get("round") or "", info.get("started") or 0))
        for row in self.leases:
            active.append("lease|{}|{}".format(row.get("job") or "", row.get("ts") or 0))
        for r in self.running:
            active.append("run|{}|{}".format(r["job"], r["t0"]))
        busy = bool(queue_names) or bool(active) or bool(self.quota_wait)
        return {"job": "", "thing": "", "phase": "idle" if not busy else "busy",
                "queue_names": queue_names, "queue_jobs": queue_names, "active": sorted(active),
                "active_started": 0.0, "ready_jobs": sorted(self.ready.keys()), "ready_ts": 0.0,
                "landed_ts": 0.0, "out_ts": 0.0, "both_yes": False, "busy": busy,
                "steady": False, "queued": bool(queue_names)}


def snapshot(root, job, ps=None):
    return (ps or ProjectState(root)).snapshot(job)


CI_FAILURE_TOKENS = ("CI 没过", "CI 红", "CI 卡住")
CI_FAIL_STATUSES = ("FAIL", "ENV", "BLOCKED")


def checks_ci_status(checks, job, thing=""):
    """从泵状态 checks 取这件活 CI 那道的状态：checks[<活>]["steps"]["CI"]["status"]（CI 活名 -*-ci 也照本体找）。"""
    if not isinstance(checks, dict):
        return ""
    keys = []
    for k in (job, thing):
        if k and k not in keys:
            keys.append(k)
    if job and job.endswith("-ci") and job[:-3] not in keys:
        keys.append(job[:-3])
    for k in keys:
        plan = checks.get(k)
        if not isinstance(plan, dict):
            continue
        steps = plan.get("steps")
        if not isinstance(steps, dict):
            continue
        ci = steps.get("CI")
        if isinstance(ci, dict):
            status = str(ci.get("status") or "").strip()
            if status:
                return status
    return ""


def event_mentions_ci_failure(ev):
    """当前泵写的叫醒事件里只有 reason/action 两句给人看的话：明确写着 CI 没过 / CI 红 / CI 卡住才算。"""
    if not isinstance(ev, dict):
        return False
    for key in ("reason", "action"):
        text = str(ev.get(key) or "")
        if any(tok in text for tok in CI_FAILURE_TOKENS):
            return True
    return False


def current_ci_status(ps, job, thing=""):
    st = None
    if ps is not None:
        st = ps.st if hasattr(ps, "st") else (ps if isinstance(ps, dict) else None)
    if isinstance(st, dict):
        return checks_ci_status(st.get("checks"), job, thing).upper()
    return ""


def is_merge_like(ev):
    r = str(ev.get("reason") or "")
    if ev.get("cat") == "merge":
        return True
    return any(k in r for k in ("可以合了", "已双 YES", "等合并", "该合一批", "验收 YES", "审查 YES"))


def cat_of(ev):
    c = ev.get("cat")
    if c in ("decide", "notstart", "merge"):
        return c
    r = str(ev.get("reason") or "")
    a = str(ev.get("action") or "")
    if is_merge_like(ev):
        return "merge"
    if any(k in r or k in a for k in ("没跑起来", "环境失败", "没有可选的工人", "没有别家可派", "工作树建不出", "工人起不来",
                                      "任务书写错", "依赖停着", "依赖写错", "ui 没二选一", "开工没过", "闸门", "按这句改好")):
        return "notstart"
    return "decide"


def level_of(ev):
    lv = ev.get("level")
    if lv in ("stop", "suspend", "notify"):
        return lv
    r = str(ev.get("reason") or "")
    if any(k in r for k in ("没有可选的工人", "工作树建不出", "工人起不来", "队列派不动")):
        return "stop"
    if any(k in r for k in ("任务书写错", "依赖停着", "依赖写错", "ui 没二选一", "开工没过", "环境失败第 2 次",
                            "已双 YES", "额度尽第", "闸门", "没跑起来")):
        return "suspend"
    return "notify"


HUMAN_KW = ("登录失效",)   # 级别只是 notify、可只有人修得好的：普通通知顶不掉它


def is_conclusion(ev):
    """这件活有了结果的叫醒：交活了、可以合了（is_merge_like）、工厂合并结论（要返工 / 要决定）、
    验收审查的结论（YES / NO / 判不了 / 第 3 轮还不过）。它一来，这件活前面的叫醒都过去了，只留它这一条。"""
    r = str(ev.get("reason") or "")
    return (is_merge_like(ev) or r in ("交活了", "要返工", "要决定")
            or "NO" in r or "判不了" in r or "第 3 轮" in r)


def needs_human(ev):
    """要人动手才过得去的叫醒：停派、挂起、没跑起来的那类（cat notstart），或登录失效这种只有人能修的。"""
    if level_of(ev) in ("stop", "suspend"):
        return True
    if cat_of(ev) == "notstart":
        return True
    return any(k in str(ev.get("reason") or "") for k in HUMAN_KW)


def is_notice(ev):
    """普通通知：不要人处理，也不是这件活的结果（换工人这类顺带说一声的）。
    它顶不掉同一件活里要人处理的那条；老泵只往日志打一行，不抛、不退出。"""
    return not needs_human(ev) and not is_conclusion(ev)


QUEUE_BLOCKING_KW = ("任务书写错", "依赖停着", "依赖写错", "队列派不动", "ui 没二选一", "开工没过", "环境失败第 2 次",
                     "没有别家可派", "没有可选的工人", "工作树建不出", "工人起不来", "没跑起来", "闸门")


def _reason_was_queued(ev):
    r = str(ev.get("reason") or "")
    a = str(ev.get("action") or "")
    return any(k in r for k in QUEUE_BLOCKING_KW) or "按这句改好" in a or "没跑起来" in a


def judge_event(ev, cur, ps=None, now=None):
    """按现在的真实状态判一条叫醒还作不作数。返回 (还作数, 为什么过期)。拿不准当还作数。

    判断只写这一处：pump 等叫醒、dispatch status、fac health 的条数都调它。
    """
    try:
        job = str(ev.get("job") or "")
        reason = str(ev.get("reason") or "")
        action = str(ev.get("action") or "")
        snap = ev.get("snap") if isinstance(ev.get("snap"), dict) else None
        last_t = parse_time(ev.get("last")) or parse_time(ev.get("t"))
        t = cur
        if reason == "工厂已升级":
            m = re.search(r"(?:->|→)\s*([0-9][0-9A-Za-z.\-]*)", action)
            target = m.group(1) if m else ""
            if not target:
                vers = re.findall(r"\d+\.\d+(?:\.\d+)?(?:-beta\.\d+)?", action)
                target = vers[-1] if vers else ""
            try:
                import adopt
            except Exception:
                adopt = None
            if not target and adopt is not None:
                try:
                    target = adopt.current_version()
                except Exception:
                    target = ""
            root = getattr(ps, "root", None) if ps is not None else None
            if not root and isinstance(ps, dict):
                root = ps.get("root")
            if root and target and adopt is not None:
                try:
                    synced = adopt.read_synced_version(root)
                except Exception:
                    synced = ""
                if synced and adopt.ver_tuple(synced) >= adopt.ver_tuple(target):
                    return False, "已完成新版规范增量对齐"
            return True, ""
        if job and "active" not in t and isinstance(ps, dict):
            pass
        if reason == "队列空了" or (snap and snap.get("phase") == "idle"):
            if t.get("busy") or t.get("queue_names") or t.get("active"):
                return False, "队列空了以后又有活在跑在排"
            return True, ""
        if reason == "该合一批":
            ready = t.get("ready_jobs") or []
            if not ready:
                return False, "待合并的已经合完或拿走了"
            s0 = snap.get("ready_jobs") if snap else None
            if s0 and not (set(s0) & set(ready)):
                return False, "那批待合并的已经合完或拿走了"
            return True, ""
        if reason == "队列派不动":
            q0 = snap.get("queue_names") if snap else (snap.get("queue_jobs") if snap else None)
            if q0:
                if not any(n in (t.get("queue_names") or []) for n in q0):
                    return False, "队列里的活已经派了或拿走了"
                # 这些活里已经有在跑/双 YES 的，派不动已经过去
                act = set(x.split("|", 1)[0] for x in (t.get("active") or []))
                if any(n in act for n in q0):
                    return False, "队列里那件已经派出去在跑"
                return True, ""
            if not (t.get("queue_names") or []) and not (t.get("active") or []):
                return False, "队列已经空了"
            if t.get("active") or []:
                return False, "队列已经派出去/在跑"
            return True, ""
        if not job:
            return True, ""
        # 已合并（phase=merged）的事情：旧的「要决定」/CI 类叫醒一律过期，不再叫醒主控
        if t.get("phase") == "merged":
            action = str(ev.get("action") or "")
            if reason == "要决定" or "CI" in reason or "CI" in action:
                return False, "那件活已经合并"
        # 1) 已经合并（合并发生在这次叫醒记下的状态之后）
        landed_ts = float(t.get("landed_ts") or 0)
        base_landed = float((snap or {}).get("landed_ts") or 0)
        if landed_ts and landed_ts > base_landed + 0.0001:
            if last_t is None or landed_ts >= last_t - 1:
                # 旧格式没有 snap：如果上一轮合完以后又排了/跑起了新一轮，而这条叫醒是新一轮起来以后写的，不算过期
                keep_new = False
                if snap is None and ps is not None:
                    nts = float(t.get("active_started") or 0)
                    for n in (t.get("queue_jobs") or []):
                        try:
                            nts = max(nts, float((ps.queue.get(n) or {}).get("mtime", 0)))
                        except (TypeError, ValueError):
                            pass
                    if nts and nts > landed_ts + 0.5 and last_t and last_t >= nts - 2:
                        keep_new = True
                if not keep_new:
                    return False, "那件活已经合并"
        # 2) 已经过了（双 YES / 在待合并表里）
        #    CI 失败写出“要返工”时，若事件明确提到 CI 没过、检查表里 CI 仍是 FAIL/ENV/BLOCKED 且还没合进 landed.tsv，
        #    不得只因先前验收/审查通过（accepts.tsv 的 VERIFIED）就判过期；等 CI 变 PASS 或合入后再照常判。
        merge_like = is_merge_like(ev)
        thing_now = str(t.get("thing") or thing_of(job))
        ci_guard = (event_mentions_ci_failure(ev)
                    and current_ci_status(ps, job, thing_now) in CI_FAIL_STATUSES
                    and float(t.get("landed_ts") or 0) <= 0)
        if t.get("ready"):
            if not merge_like:
                if not snap or snap.get("phase") != "ready":
                    ready_ts = float(t.get("ready_ts") or 0)
                    if (not last_t or ready_ts >= last_t - 1 or ready_ts == 0) and not ci_guard:
                        return False, "那件活已经过了（双 YES）"
            else:
                return True, ""
        elif merge_like and snap and snap.get("phase") == "ready":
            return False, "已经不合了或开了新一轮"
        if t.get("both_yes") and not merge_like and not ci_guard:
            ready_ts = float(t.get("ready_ts") or 0)
            if not last_t or ready_ts >= last_t - 1 or ready_ts == 0:
                return False, "那件活已经过了"
        # 3) 后来又派了 / 正在跑（比叫醒时记下的是新的一轮）
        base_active = set((snap or {}).get("active") or [])
        cur_active = set(t.get("active") or [])
        if cur_active - base_active:
            if not snap:
                started = float(t.get("active_started") or 0)
                if started and last_t and started < last_t - 1 and reason in ("收尾卡住",) or reason.startswith("额度尽"):
                    return True, ""   # 老格式在跑的这条：开始时已经在了，拿不准当还作数
            return False, "那件活后来又派了/在跑"
        if not snap and cur_active and reason not in ("收尾卡住",) and not reason.startswith("额度尽"):
            return False, "那件活在跑"
        # 4) 工作树已经收走（交活了 / 可以合了这类）
        if snap and snap.get("wt_present") and snap.get("wt") and not os.path.exists(snap.get("wt")):
            if snap.get("phase") in ("done", "ready") or merge_like or reason in ("交活了",):
                return False, "工作树已经收走了"
        if not snap and t.get("wt") and not t.get("wt_present"):
            if merge_like or reason in ("交活了",):
                return False, "工作树已经收走了"
        # 5) 从队列拿走了（本来在队列里停着/排着的）
        was_queued = False
        if snap:
            was_queued = snap.get("phase") in ("queued", "stopped") or bool(snap.get("queue_jobs"))
        else:
            was_queued = _reason_was_queued(ev)
        if was_queued:
            qj = t.get("queue_jobs") or []
            act = t.get("active") or []
            ready = t.get("ready")
            landed = float(t.get("landed_ts") or 0)
            if not qj and not act and not ready and not landed:
                out_ts = float(t.get("out_ts") or 0)
                if not out_ts or (last_t and out_ts >= last_t - 1) or not last_t:
                    return False, "从队列拿走了"
            # 出队并干完了（可能没走 ready/landed）：也算过期
            if not qj and not act and not ready and not landed:
                out_ts = float(t.get("out_ts") or 0)
                if out_ts and (not last_t or out_ts >= last_t - 1):
                    return False, "已经派过并做完了"
        # 6) 当时在跑的（收尾卡住等），现在不在跑了；结论性叫醒（交活了/要返工/可以合了等）是在收尾清空 inflight 前写的，不算过期
        if snap and snap.get("phase") == "running" and not (t.get("active") or []):
            if reason not in ("额度尽",) and not reason.startswith("额度尽") and not is_conclusion(ev):
                return False, "那件已经不在跑了"
        # 7) 交活了/过了的旧通知，又来了新一轮排着/在跑（旧格式也按这个判）
        if (snap and snap.get("phase") in ("done", "ready")) or (not snap and is_conclusion(ev)):
            if t.get("active") or []:
                return False, "又来新一轮了"
            if t.get("queue_jobs") or []:
                qts = 0.0
                if ps is not None:
                    for n in (t.get("queue_jobs") or []):
                        qts = max(qts, float((ps.queue.get(n) or {}).get("mtime", 0)))
                if qts and last_t and qts >= last_t - 1:
                    return False, "又来新一轮了"
                if snap is None and not last_t:
                    return False, "又来新一轮了"
        return True, ""
    except Exception:
        return True, ""   # 拿不准一律当还作数


def event_valid(root, ev, ps=None, now=None):
    if ps is None:
        ps = ProjectState(root)
    cur = ps.snapshot(str(ev.get("job") or ""))
    ok, why = judge_event(ev, cur, ps, now)
    return ok, why


def _read_pending(root):
    try:
        with open(pending_path(root), encoding="utf-8") as f:
            d = json.load(f)
        if isinstance(d, list):
            return [x for x in d if isinstance(x, dict)]
        if isinstance(d, dict):
            return [x for x in (d.get("rows") or []) if isinstance(x, dict)]
    except (OSError, ValueError):
        pass
    return []


def _write_pending(root, rows):
    p = pending_path(root)
    if not rows:
        ok, _ = placing.guard_remove(root, p)   # 先过边界闸：取真路径，在用的、看不清的留着（没有当成功）
        # 没删成但文件还在（例如边界闸因环境原因拦住）：兜底写空数组，保证已物化的暂存事件不会在下一拍重复物化死循环
        if not ok and os.path.lexists(p):
            _atomic_write(p, "[]\n")
        return
    _atomic_write(p, json.dumps(rows, ensure_ascii=False, sort_keys=True) + "\n")


def _reader_last_activity(root, now, rows=None, cur=None):
    rows = unread_raw(root) if rows is None else rows
    cur = read_cursor(root) if cur is None else cur
    rp = read_path(root)
    exists = os.path.exists(rp)
    if exists:
        try:
            mtx = os.path.getmtime(rp)
        except OSError:
            mtx = None
        if cur <= 0 and rows:
            # 游标还在 0：看最老的没读是不是早就过了 30 分钟（测试/现场常这么模拟没人读）
            ts = [parse_time(r.get("t")) for r in rows]
            ts = [x for x in ts if x]
            if ts:
                return min(ts)
            return mtx if mtx is not None else now
        if mtx is not None:
            return mtx
    if rows:
        ts = [parse_time(r.get("t")) for r in rows]
        ts = [x for x in ts if x]
        if ts:
            return min(ts)
    pend = _read_pending(root)
    if pend:
        ts = [parse_time(x.get("t")) for x in pend]
        ts = [x for x in ts if x]
        if ts:
            return min(ts)
    return now


def reader_absent(root, now=None, rows=None, cur=None):
    now = time.time() if now is None else now
    last = _reader_last_activity(root, now, rows, cur)
    return (now - last) > quiet_s()


def _update_row_by_id(root, eid, new_row=None):
    """把某条事件原地改掉（new_row 给 None 就是删掉）。坏行、别的行原样保留。"""
    eid = _as_int(eid, -1)
    for path in (events_path(root) + ".1", events_path(root)):
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                lines = f.read().splitlines()
        except OSError:
            continue
        changed = False
        out = []
        for line in lines:
            if not line.strip():
                continue
            try:
                d = json.loads(line)
            except ValueError:
                out.append(line)   # 写坏的行原样留着，不因改别的行丢掉
                continue
            if isinstance(d, dict) and _as_int(d.get("id"), -1) == eid:
                changed = True
                if new_row is not None:
                    out.append(dumps_row(new_row))
                continue
            out.append(line)
        if changed:
            _atomic_write(path, ("\n".join(out) + "\n") if out else "")


def _remove_unread_job(root, job, cur, keep_id=None, keep=None):
    """同一件活只留最新一条：删掉这条活以前没读的别的行（跨 .1 和当前文件，坏行保留）。keep 给了判断：它说留下的（要人处理的）不删。"""
    if not job:
        return
    for path in (events_path(root) + ".1", events_path(root)):
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                lines = f.read().splitlines()
        except OSError:
            continue
        changed = False
        out = []
        for line in lines:
            if not line.strip():
                continue
            try:
                d = json.loads(line)
            except ValueError:
                out.append(line)
                continue
            if isinstance(d, dict) and _as_int(d.get("id"), 0) > cur and str(d.get("job") or "") == job \
                    and (keep_id is None or _as_int(d.get("id"), -1) != keep_id) and not (keep and keep(d)):
                changed = True
                continue
            out.append(line)
        if changed:
            _atomic_write(path, ("\n".join(out) + "\n") if out else "")


def _ensure_rotated(root, cur):
    p = events_path(root)
    try:
        if os.path.getsize(p) > EVENTS_MAX and not unread_in(p + ".1", cur):
            os.replace(p, p + ".1")
    except OSError:
        pass


def _new_row(root, st, job, reason, action, ps, now, level="", cat="", count=1, t=None, last=None, existing_snap=None):
    cur_snap = ps.snapshot(job)
    t_iso = iso(t if t is not None else now)
    last_iso = iso(last if last is not None else now)
    row = {"id": next_event_id(root, st), "t": t_iso, "job": job or "", "reason": reason, "action": action,
           "state": cur_snap.get("phase", ""), "thing": cur_snap.get("thing", ""),
           "cat": cat or cat_of({"reason": reason, "action": action}),
           "level": level or level_of({"reason": reason, "action": action}),
           "snap": existing_snap if isinstance(existing_snap, dict) else cur_snap,
           "count": int(count or 1), "last": last_iso}
    return row


def _put_event_locked(root, st, job, reason, action, ps, now, level="", cat="", count=1, t=None, last=None,
                      snap=None, force_replace=False):
    """写一条事件（已持锁）。同一件活同一句话没读 -> 只更新次数和最后时间；同一件活换了话 -> 只留最新一条。
    返回 (写了新行?, 事件 dict)。"""
    job = str(job or "")
    cur = read_cursor(root)
    fp = wake_fingerprint(reason, action)
    rows = all_rows(root)
    same = None
    for r in rows:
        if _as_int(r.get("id"), 0) <= cur:
            continue
        if str(r.get("job") or "") != job:
            continue
        if wake_fingerprint(r.get("reason", ""), r.get("action", "")) != fp:
            continue
        same = r
        break
    if same is not None and not force_replace:
        new = dict(same)
        try:
            oldn = int(same.get("count", 1) or 1)
        except (TypeError, ValueError):
            oldn = 1
        new["count"] = oldn + int(count or 1)
        new["last"] = iso(last if last is not None else now)
        if level and not same.get("level"):
            new["level"] = level
        if cat and not same.get("cat"):
            new["cat"] = cat
        _update_row_by_id(root, same.get("id"), new)
        return False, new
    # 同一件活只留最新一条（job 为空的是项目级，不同的话各留一条）；普通通知（换工人这类）顶不掉要人处理的那条（登录失效、停派、没跑起来），两样各留一条
    if job:
        _remove_unread_job(root, job, cur, keep=needs_human if is_notice({"reason": reason, "action": action, "level": level, "cat": cat}) else None)
    elif same is not None:
        _update_row_by_id(root, same.get("id"), None)
    cur = read_cursor(root)
    _ensure_rotated(root, cur)
    row = _new_row(root, st, job, reason, action, ps, now, level=level, cat=cat, count=count, t=t, last=last,
                   existing_snap=snap)
    with open(events_path(root), "a", encoding="utf-8") as f:
        f.write(dumps_row(row) + "\n")
    return True, row


def _materialize_pending_locked(root, st=None, now=None, ps=None):
    pend = _read_pending(root)
    if not pend:
        return []
    now = time.time() if now is None else now
    ps = ps or ProjectState(root, now=now)
    out = []
    for item in pend:
        job = str(item.get("job") or "")
        reason = str(item.get("reason") or "")
        action = str(item.get("action") or "")
        snap0 = item.get("snap") if isinstance(item.get("snap"), dict) else None
        cur = ps.snapshot(job)
        probe = {"job": job, "reason": reason, "action": action, "snap": snap0, "t": item.get("t"), "last": item.get("last"),
                 "cat": item.get("cat") or cat_of({"reason": reason, "action": action}),
                 "level": item.get("level") or level_of({"reason": reason, "action": action})}
        ok, _why = judge_event(probe, cur, ps, now)
        if not ok:
            continue
        # 按有人读这一刻的真实状态生成
        cnt = _as_int(item.get("count"), 1) or 1
        wrote, row = _put_event_locked(root, st, job, reason, action, ps, now,
                                       level=item.get("level", ""), cat=item.get("cat", ""), count=cnt,
                                       t=item.get("t"), last=now, snap=None)
        out.append(row)
    _write_pending(root, [])
    return out


def materialize_pending_locked(root, st=None, now=None, ps=None):
    """有人来读时：把主控不在时暂存的叫醒按此刻的真实状态生成（已持锁）。"""
    return _materialize_pending_locked(root, st, now=now, ps=ps)


def touch_reader(root):
    """记一下有人在读：刷新已读游标文件的时间（游标不动）；没有文件就写 0 建一个。"""
    with event_lock(root):
        p = read_path(root)
        try:
            os.makedirs(pump_dir(root), exist_ok=True)
            if os.path.exists(p):
                os.utime(p, None)
            else:
                _atomic_write(p, "0\n")
        except OSError:
            pass


def _pending_put_locked(root, st, job, reason, action, ps, now, level="", cat=""):
    pend = _read_pending(root)
    job = str(job or "")
    singleton = (not job) and reason in SINGLETON_PROJECT_REASONS
    fp = wake_fingerprint(reason, action)
    notice = is_notice({"job": job, "reason": reason, "action": action, "level": level, "cat": cat})
    if singleton:
        # 项目级单例原因（如 "该合一批"）：同 reason 只留一条，用最新 action/snap/last 覆写，累加 count
        matches = [x for x in pend if not str(x.get("job") or "") and x.get("reason") == reason]
        if matches:
            found = matches[0]
            found["action"] = action
            found["snap"] = ps.snapshot(job)
            found["last"] = iso(now)
            if level:
                found["level"] = level
            if cat:
                found["cat"] = cat
            try:
                total = sum(int(x.get("count", 1) or 1) for x in matches)
            except (TypeError, ValueError):
                total = len(matches)
            found["count"] = total + 1
            gone = {id(x) for x in matches[1:]}
            pend[:] = [x for x in pend if id(x) not in gone]
            _write_pending(root, pend)
            return
        fresh = {"job": job, "reason": reason, "action": action, "t": iso(now), "last": iso(now), "count": 1,
                 "level": level, "cat": cat, "snap": ps.snapshot(job)}
        pend.append(fresh)
        _write_pending(root, pend)
        return
    mine = [x for x in pend if str(x.get("job") or "") == job] if job else \
        [x for x in pend if not str(x.get("job") or "") and wake_fingerprint(x.get("reason", ""), x.get("action", "")) == fp]
    fresh = {"job": job, "reason": reason, "action": action, "t": iso(now), "last": iso(now), "count": 1,
             "level": level, "cat": cat, "snap": ps.snapshot(job)}
    # 同一件活换了话只留最新一条：用新的盖掉旧的。新的是普通通知（换工人这类）时，要人处理的旧条（登录失效这类）留着，通知另占一条；
    # job 为空的是项目级，不同的话各留一条
    old = [x for x in mine if wake_fingerprint(x.get("reason", ""), x.get("action", "")) != fp]
    drop = [x for x in old if not (notice and needs_human(x))]
    if drop:
        pend[pend.index(drop[0])] = fresh
        gone = {id(x) for x in drop[1:]}
        pend[:] = [x for x in pend if id(x) not in gone]
        _write_pending(root, pend)
        return
    same = [x for x in mine if x not in old]
    if same:
        found = same[0]
        try:
            found["count"] = int(found.get("count", 1) or 1) + 1
        except (TypeError, ValueError):
            found["count"] = 2
        found["last"] = iso(now)
    else:
        pend.append(fresh)
    _write_pending(root, pend)


def append_event(root, st, job, reason, action, level="", cat="", now=None, materialize=True):
    """写一条叫醒（对外唯一入口）。

    没人读超过 30 分钟：不往账里加，放进暂存（events.pending.json），等有人读了按当时的状态生成。
    读着的人：同一件活只留最新一条；同一句话没读只更新次数和最后时间。旧的一小时去重账（state.json ev_dedupe）照旧认。
    """
    now = time.time() if now is None else now
    # 给人看的文字（可能是工人报告里抄来的）：先过边界闸，控制字符不进账、不走终端
    job = placing.safe_text(str(job or ""), False)
    reason, action = placing.safe_text(reason), placing.safe_text(action)
    with event_lock(root):
        rows = unread_raw(root)
        cur = read_cursor(root)
        if reader_absent(root, now, rows, cur):
            ps = ProjectState(root, now=now)
            _pending_put_locked(root, st, job, reason, action, ps, now, level=level, cat=cat)
            return False
        ps = ProjectState(root, now=now)
        if materialize:
            _materialize_pending_locked(root, st, now=now, ps=ps)
        # 同一件活同一句话还没读：只更新次数和最后时间（哪怕超了一小时）
        fp = wake_fingerprint(reason, action)
        singleton = (not job) and reason in SINGLETON_PROJECT_REASONS
        same = [r for r in all_rows(root)
                if _as_int(r.get("id"), 0) > read_cursor(root) and str(r.get("job") or "") == job]
        if singleton:
            same = [r for r in same if r.get("reason") == reason]
        else:
            same = [r for r in same if wake_fingerprint(r.get("reason", ""), r.get("action", "")) == fp]
        r = None
        if same:
            # 单例原因按 reason 认、话会被换成最新的：老账本里留了几条未读的，只能改 id 最大的那条。
            # effective_events 挑文案看的就是最大 id；改了最老的那条，旧话还留在最新那条里
            r = max(same, key=lambda x: _as_int(x.get("id"), 0)) if singleton else same[0]
        if r is not None:
            new = dict(r)
            try:
                oldn = int(r.get("count", 1) or 1)
            except (TypeError, ValueError):
                oldn = 1
            new["count"] = oldn + 1
            new["last"] = iso(now)
            if singleton:
                new["action"] = action
                new["snap"] = ps.snapshot(job)
            _update_row_by_id(root, r.get("id"), new)
            if isinstance(st, dict):
                st.setdefault("ev_dedupe", {})[job + "\x00" + str(reason)] = {"content": fp, "t": now}
                st["ev_next"] = max(_as_int(st.get("ev_next", 1), 1), _as_int(r.get("id"), 0) + 1)
            return False
        # 老的一小时去重账：同一件活同一句话（内容没变）一小时最多写一次
        if isinstance(st, dict):
            key = job + "\x00" + str(reason)
            ded = st.setdefault("ev_dedupe", {})
            ent = ded.get(key)
            if isinstance(ent, dict):
                same = ent.get("content") == fp
                try:
                    age = now - float(ent.get("t", 0) or 0)
                except (TypeError, ValueError):
                    age = 3700
            else:
                same = ent == fp
                age = 3700
            if same and age < 3600:
                return False
        wrote, row = _put_event_locked(root, st, job, reason, action, ps, now, level=level, cat=cat, count=1)
        if isinstance(st, dict):
            st["ev_next"] = max(_as_int(st.get("ev_next", 1), 1), _as_int(row.get("id"), 0) + 1)
            st.setdefault("ev_dedupe", {})[job + "\x00" + str(reason)] = {"content": fp, "t": now}
        return wrote


def effective_events(root, rows=None, ps=None, now=None):
    """没读的里还作数的：同一件活只留最新一条，同一句话的次数合起来。返回 (作数的列表, 过期的列表)。

    列表里的元素是事件 dict（可能复制一份，count 合并了重复行的次数）。
    """
    now = time.time() if now is None else now
    ps = ps or ProjectState(root, now=now)
    raw = unread_raw(root) if rows is None else rows
    valid, expired = [], []
    for r in raw:
        cur = ps.snapshot(str(r.get("job") or ""))
        ok, why = judge_event(r, cur, ps, now)
        if ok:
            valid.append(dict(r))
        else:
            x = dict(r)
            x["_why"] = why
            expired.append(x)
    # 同一句话聚合（老账本里可能直接写了好多行一样的）：按 job + 句子指纹
    # 项目级单例原因（如 "该合一批"）：按 job + reason 聚合，action 变了也算同一件，只留最新一条
    grouped = {}
    order = []
    for r in valid:
        job = str(r.get("job") or "")
        if (not job) and r.get("reason") in SINGLETON_PROJECT_REASONS:
            key = (job, "SINGLETON:" + str(r.get("reason") or ""))
        else:
            key = (job, wake_fingerprint(r.get("reason", ""), r.get("action", "")))
        if key not in grouped:
            x = dict(r)
            try:
                x["count"] = int(r.get("count", 1) or 1)
            except (TypeError, ValueError):
                x["count"] = 1
            grouped[key] = x
            order.append(key)
        else:
            g = grouped[key]
            try:
                n = int(r.get("count", 1) or 1)
            except (TypeError, ValueError):
                n = 1
            g["count"] = int(g.get("count", 1) or 1) + n
            r_rank = (_as_int(r.get("id"), 0), parse_time(r.get("last")) or parse_time(r.get("t")) or 0)
            g_rank = (_as_int(g.get("id"), 0), parse_time(g.get("last")) or parse_time(g.get("t")) or 0)
            if r_rank > g_rank:
                g["id"] = r.get("id")
                g["last"] = r.get("last") or r.get("t")
                g["t"] = r.get("t") if r.get("t") is not None else g.get("t")
                g["action"] = r.get("action")
                if "snap" in r:
                    g["snap"] = r.get("snap")
    eff = []
    if True:
        # 同一件活只留最新一条（job 非空）；job 为空的按不同的话各留一条
        by_job = {}
        for key in order:
            r = grouped[key]
            job = str(r.get("job") or "")
            if not job:
                eff.append(r)
                continue
            prev = by_job.get(job)
            if prev is None:
                by_job[job] = r
                continue
            a = (_as_int(r.get("id"), 0), parse_time(r.get("last")) or parse_time(r.get("t")) or 0)
            b = (_as_int(prev.get("id"), 0), parse_time(prev.get("last")) or parse_time(prev.get("t")) or 0)
            if a > b:
                by_job[job] = r
        eff.extend(by_job.values())
    def _urg(r):
        rr = str(r.get("reason") or "")
        if any(k in rr for k in ("NO", "判不了", "第 3 轮")):
            return 0
        if any(k in rr for k in ("队列派不动", "队列空了", "收尾卡住", "额度尽", "没有别家")):
            return 1
        if any(k in rr for k in ("没跑起来", "环境失败", "工作树建不出", "工人起不来", "没有可选的工人", "任务书写错", "依赖", "开工没过", "ui 没二选一")):
            return 0
        if any(k in rr for k in ("可以合了", "已双 YES", "YES", "该合一批")):
            return 1
        return 2

    def sk(r):
        c = cat_of(r)
        cat_rank = {"decide": 0, "notstart": 1, "merge": 2}.get(c, 3)
        lv = level_of(r)
        lv_rank = {"stop": 0, "suspend": 1, "notify": 2}.get(lv, 3)
        ts = parse_time(r.get("t")) or 0
        return (cat_rank, lv_rank, _urg(r), ts, _as_int(r.get("id"), 0))
    eff.sort(key=sk)
    # 过期聚合也做同样的合并，便于只数条数
    exp_keys = {}
    exp = []
    for r in expired:
        job = str(r.get("job") or "")
        fp = wake_fingerprint(r.get("reason", ""), r.get("action", ""))
        key = (job, fp)
        if key in exp_keys:
            g = exp_keys[key]
            try:
                g["count"] = int(g.get("count", 1) or 1) + int(r.get("count", 1) or 1)
            except (TypeError, ValueError):
                g["count"] = int(g.get("count", 1) or 1) + 1
            continue
        x = dict(r)
        try:
            x["count"] = int(r.get("count", 1) or 1)
        except (TypeError, ValueError):
            x["count"] = 1
        exp_keys[key] = x
        exp.append(x)
    return eff, exp


def expired_total(exp):
    n = 0
    for x in exp or []:
        try:
            n += int(x.get("count", 1) or 1)
        except (TypeError, ValueError):
            n += 1
    return n


def unread_events(root):
    """没读的、还作数的事（同一件活只留最新一条，同一句话的次数合在 count 里）。"""
    eff, _ = effective_events(root)
    return eff


def unread_count(root):
    eff, _ = effective_events(root)
    return len(eff)


def unread_oldest(root):
    eff, _ = effective_events(root)
    if not eff:
        return None
    # 用第一次叫醒的时间（t），没有就 last/file mtime
    p = events_path(root)
    try:
        fm = os.path.getmtime(p)
    except OSError:
        fm = time.time()
    ts = []
    for r in eff:
        v = parse_time(r.get("t")) or parse_time(r.get("last")) or fm
        if v and v > 0:
            ts.append(v)
    return min(ts) if ts else None


def log_expired(root, rows, now=None):
    now = time.time() if now is None else now
    if not rows:
        return
    path = expired_path(root)
    try:
        os.makedirs(pump_dir(root), exist_ok=True)
        with open(path, "a", encoding="utf-8") as f:
            for r in rows:
                rec = {"read_at": iso(now), "id": r.get("id"), "t": r.get("t"), "job": r.get("job") or "",
                       "reason": r.get("reason") or "", "action": r.get("action") or "",
                       "count": r.get("count", 1), "why": r.get("_why", "")}
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        # 留最后 500 行，别一直长
        try:
            if os.path.getsize(path) > 512 * 1024:
                lines = read_text(path).splitlines()[-500:]
                _atomic_write(path, "\n".join(lines) + "\n")
        except OSError:
            pass
    except OSError:
        pass


def expired_details(root, limit=200):
    out = []
    # 还没读的过期的（看明细这个命令本身不一定是读叫醒的路）
    try:
        eff, exp = effective_events(root)
        for r in exp:
            out.append(r)
    except Exception:
        pass
    # 已经读过、记在明细账里的
    for line in read_text(expired_path(root)).splitlines()[-limit:]:
        try:
            d = json.loads(line)
            if isinstance(d, dict):
                d["_logged"] = True
                out.append(d)
        except ValueError:
            continue
    return out


# ── running/ 死登记清理 ──
def _proc_start_epoch(pid):
    """进程启动时刻（Unix 秒）。Linux 读 /proc；别的系统用 ps 的 lstart（UTC）。拿不到返回 None。"""
    try:
        pid = int(pid)
    except (TypeError, ValueError):
        return None
    if pid <= 0:
        return None
    try:
        with open("/proc/stat", encoding="utf-8") as f:
            btime = None
            for line in f:
                if line.startswith("btime "):
                    btime = float(line.split()[1])
                    break
        if btime is None:
            return None
        with open("/proc/{}/stat".format(pid), encoding="utf-8") as f:
            text = f.read()
        rest = text[text.rfind(")") + 2:].split()
        ticks = float(rest[19])
        clk = float(os.sysconf("SC_CLK_TCK"))
        return btime + ticks / clk
    except (OSError, ValueError, IndexError, AttributeError):
        pass
    try:
        import subprocess
        p = subprocess.run(["ps", "-o", "lstart=", "-p", str(pid)], capture_output=True, text=True, timeout=3,
                           env=dict(os.environ, LC_ALL="C", TZ="UTC"))
        s = " ".join((p.stdout or "").split())
        if not s:
            return None
        return calendar.timegm(time.strptime(s, "%a %b %d %H:%M:%S %Y"))
    except (OSError, ValueError, subprocess.TimeoutExpired, AttributeError):
        return None


def _running_alive(path, pid, t0, proc_start=""):
    try:
        os.kill(int(pid), 0)
    except (OSError, ValueError):
        return False
    if proc_start:
        return placing.process_start(pid) == str(proc_start)
    if not t0:
        try:
            t0 = os.path.getmtime(path)
        except OSError:
            return True
    pe = _proc_start_epoch(pid)
    if pe is not None:
        # 进程比登记晚太多才起来：进程号被别的进程顶了，不算这件活还在跑
        if pe > float(t0) + 5.0:
            return False
        return True
    return True   # 拿不到启动时刻：宁可留着


def _quota_wait_for(root, job):
    qd = os.path.join(root, "_tmp", "factory", "quota-wait")
    try:
        names = os.listdir(qd)
    except OSError:
        return False
    for name in names:
        p = os.path.join(qd, name)
        if not os.path.isfile(p):
            continue
        try:
            f = read_text(p).rstrip("\n").split("\t")
        except OSError:
            continue
        rj = f[3] if len(f) > 3 and f[3] else name.split("@", 1)[0]
        if rj != job:
            continue
        try:
            if placing.quota_row_alive(f):
                return True
        except Exception:
            pass
        # 格式不齐但活名对得上、登记里的进程还活着，也算在等额度
        try:
            qpid = int(f[1]) if len(f) > 1 else 0
            if qpid and placing.process_start(qpid):
                return True
        except (TypeError, ValueError, IndexError):
            pass
    return False


def _remote_lease_for(root, job):
    proj = os.path.basename(os.path.abspath(root))
    try:
        for row in placing.read_leases():
            rp = row.get("project")
            rt = row.get("root")
            if rp and rp != proj and not (rt and os.path.realpath(rt) == os.path.realpath(root)):
                continue
            if str(row.get("job") or "") != job:
                continue
            pt = str(row.get("place_type") or "")
            if pt and pt != "local":
                return True
    except Exception:
        pass
    return False


def _out_is_remote(root, job, eng, out):
    cand = []
    if out:
        cand.append(os.path.join(out, "placement.json"))
    cand.append(os.path.join(root, "_tmp", "factory", job, "out-" + eng, "placement.json"))
    for p in cand:
        try:
            with open(p, encoding="utf-8") as f:
                d = json.load(f)
            sel = d.get("selected") if isinstance(d, dict) else None
            if isinstance(sel, dict):
                if str(sel.get("type") or "") not in ("", "local"):
                    return True
                if sel.get("connect") or sel.get("driver"):
                    return True
        except (OSError, ValueError):
            pass
        txt = read_text(os.path.join(os.path.dirname(p), "placement.txt"))
        if "（host）" in txt or "（shared）" in txt or "(host)" in txt or "(shared)" in txt:
            return True
    return _remote_lease_for(root, job)


def sweep_running(root, now=None):
    """清掉 _tmp/factory/running/ 里进程已经没了的登记。返回清掉的文件名列表。

    - 核对进程启动时间：进程号被别的进程顶了（新进程比登记时间晚很多）的登记算死登记，清掉；
    - 刚起来（登记不到 RUNNING_GRACE_S 秒）的不清；
    - 等额度恢复的（quota-wait 里有它、等着的进程还在）不清；
    - 远程活还在跑的（placement 不是本机，或占用账里还有它）不清；
    - 现有规矩照旧：别的目录、quota-wait 本身不动。
    """
    now = time.time() if now is None else now
    rd = os.path.join(root, "_tmp", "factory", "running")
    removed = []
    try:
        names = sorted(os.listdir(rd))
    except OSError:
        return removed
    for name in names:
        if name.startswith("."):
            continue
        path = os.path.join(rd, name)
        if not os.path.isfile(path):
            continue
        try:
            f = read_text(path).split("\t")
            if len(f) < 6:
                # 写坏的行不动，别误删刚写到一半的登记（满一小时后再说）
                try:
                    if now - os.path.getmtime(path) > 3600 and placing.guard_remove(root, path)[0]:   # 先过边界闸：在用的、看不清的留着
                        removed.append(name)
                except OSError:
                    pass
                continue
            pid = _as_int(f[0], 0)
            job = f[1]
            eng = ""
            head, sep, eng = name.partition("-") if "-" in name else (name, "", "")
            if not eng and len(f) > 1:
                eng = ""
            try:
                # 文件名是 <job>-<eng>；活名本身可能带减号，从 out 目录名推 eng 更稳
                out = f[4] if len(f) > 4 else ""
                base_out = os.path.basename(out.rstrip("/"))
                if base_out.startswith("out-"):
                    eng = base_out[4:]
                else:
                    eng = name[len(job) + 1:] if name.startswith(job + "-") else ""
            except Exception:
                eng = ""
            t0 = _as_int(f[5], 0)
            if not t0:
                try:
                    t0 = os.path.getmtime(path)
                except OSError:
                    t0 = now
            try:
                age = now - max(float(t0), 0.0)
            except (TypeError, ValueError):
                age = 0.0
            if age < running_grace_s():
                continue   # 刚起来：宽限内不清
            proc_start = f[7] if len(f) > 7 else ""
            if _running_alive(path, pid, t0, proc_start):
                continue   # 进程还在（启动时间也对得上）
            if _quota_wait_for(root, job):
                continue   # 等额度恢复的不清
            out = f[4] if len(f) > 4 else ""
            if _out_is_remote(root, job, eng, out):
                continue   # 远程活还在跑的不清
            if placing.guard_remove(root, path)[0]:   # 先过边界闸：取真路径，在用的、看不清的留着
                removed.append(name)
        except Exception:
            continue
    return removed
