#!/usr/bin/env python3
"""停掉正在跑的活：本机停整棵进程树并释放租约；远程先停工人进程树、再拉回核对，两步都成功才释放占用（任一步失败保留 lease/running/远程目录并给恢复提示）。

Input:  fac stop <活名> [--reason <说明>] [--json]（scripts/fac 传入 --root）。
Output: 停止结果；写入 stopped_by_user 标记供调度泵识别，不写 envfail（原因 + 时间戳，不算环境失败）；--json 输出结构化结果。
Pos:    新 #76 停活命令的独立模块，入口 scripts/fac 的 stop 分支。
"""
import argparse
import json
import os
import re
import signal
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import placing  # noqa: E402
import enginefault  # noqa: E402

BAD_CHARS = set("$`\"'\\;&|<>()*?")


def die(msg, as_json=False, rc=2):
    if as_json:
        print(json.dumps({"ok": False, "error": msg}, ensure_ascii=False, sort_keys=True))
    else:
        print(msg, file=sys.stderr)
    return rc


def valid_job(job):
    """和 fac 的 okjob 同一套活名规矩：拒绝 ../、/、空格、引号和命令行记号。"""
    if not job:
        return False, "活名不能为空"
    if job.startswith(".") or job.startswith("-"):
        return False, "不能以 . 或 - 开头"
    if "/" in job or ".." in job:
        return False, "不能带 / 和 .."
    if any(ch.isspace() for ch in job) or "\x00" in job:
        return False, "不能带空格或控制字符"
    if any(ch in BAD_CHARS for ch in job):
        return False, "不能带引号、$ 和别的命令行记号"
    return True, ""


def parse_pid(val):
    s = str(val or "").strip()
    if not s.isdigit():
        return 0
    n = int(s)
    return n if n > 0 else 0


def proc_state(pid):
    """进程状态码的首字符（S/R/Z…）。Linux 读 /proc/<pid>/stat；没有 /proc（macOS）用 ps -o stat=；查不到返回空串。"""
    pid = parse_pid(pid)
    if pid <= 0:
        return ""
    try:
        with open("/proc/%d/stat" % pid, encoding="utf-8", errors="replace") as f:
            text = f.read()
        tail = text[text.rfind(")") + 2:].split()
        return tail[0] if tail else ""
    except OSError:
        if os.path.isdir("/proc"):
            return ""   # 有 /proc 却读不到就是这个号没了，不用再问 ps
    try:
        r = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True, timeout=3,
                           env=dict(os.environ, LC_ALL="C"))
    except (OSError, subprocess.SubprocessError):
        return ""
    parts = (r.stdout or "").split()
    return parts[0][:1] if parts else ""


def pid_alive(pid, start=""):
    """进程还在跑：号杀得着（kill 0）、不是僵尸；带启动时间时还得对得上（进程号被别的进程复用就不算）。
    读不到启动时间也算不在：对不上和看不清一样不动这个号。Linux、macOS 同一套，不按有没有 /proc 分。"""
    pid = parse_pid(pid)
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    if proc_state(pid) == "Z":
        return False
    if start:
        try:
            now = placing.process_start(pid)
        except Exception:
            return False
        if not now or now != str(start):
            return False
    return True


def proc_map():
    """pid -> (ppid, state)，Linux 读 /proc，别的系统用 ps。僵尸不算在跑。"""
    out = {}
    if os.path.isdir("/proc"):
        for name in os.listdir("/proc"):
            if not name.isdigit():
                continue
            pid = parse_pid(name)
            try:
                with open("/proc/%s/stat" % name, encoding="utf-8", errors="replace") as f:
                    text = f.read()
                tail = text[text.rfind(")") + 2:].split()
                if len(tail) < 2:
                    continue
                ppid = parse_pid(tail[1])
                state = tail[0]
            except OSError:
                continue
            if pid and state != "Z":
                out[pid] = (ppid, state)
        return out
    try:
        r = subprocess.run(["ps", "-axo", "pid=,ppid=,stat="], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return out
    for line in (r.stdout or "").splitlines():
        parts = line.split()
        if len(parts) < 3:
            continue
        pid, ppid = parse_pid(parts[0]), parse_pid(parts[1])
        state = parts[2]
        if pid and state[:1] != "Z":
            out[pid] = (ppid, state)
    return out


def token_pids(tok):
    if not tok or not os.path.isdir("/proc"):
        return set()
    key = ("FAC_RUN_TOKEN=" + str(tok)).encode("utf-8", "replace")
    out = set()
    try:
        names = os.listdir("/proc")
    except OSError:
        return out
    for name in names:
        if not name.isdigit():
            continue
        try:
            with open("/proc/%s/environ" % name, "rb") as f:
                data = f.read()
        except OSError:
            continue
        if key in data.split(b"\0"):
            pid = parse_pid(name)
            if pid:
                out.add(pid)
    return out


def tree_pids(roots, tok=""):
    pmap = proc_map()
    children = {}
    for pid, (ppid, _state) in pmap.items():
        children.setdefault(ppid, set()).add(pid)
    out = set()
    stack = [p for p in roots if p > 1]
    stack.extend(token_pids(tok))
    mine = {os.getpid(), os.getppid()}
    while stack:
        pid = stack.pop()
        if pid <= 1 or pid in mine or pid in out:
            continue
        out.add(pid)
        for cid in children.get(pid, ()):
            if cid not in out:
                stack.append(cid)
    return out


def stop_tree(roots, tok=""):
    """礼貌 TERM 整棵子进程，等 2 秒再 KILL 剩下的。返回实际动手停过的 pid。"""
    roots = {p for p in roots if p > 1}
    pids = tree_pids(roots, tok)
    live = {p for p in pids if pid_alive(p)}
    if not live:
        return []
    seen = set(live)
    for pid in sorted(live, reverse=True):
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    deadline = time.time() + 2.0
    while time.time() < deadline:
        cur = {p for p in tree_pids(roots, tok) if pid_alive(p)}
        for pid in cur - live:
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError:
                pass
        live = cur
        seen |= cur
        if not live:
            break
        time.sleep(0.05)
    if live:
        for pid in sorted(live, reverse=True):
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
        end = time.time() + 0.5
        while time.time() < end:
            live = {p for p in live if pid_alive(p)}
            if not live:
                break
            time.sleep(0.05)
        seen |= live
    return sorted(seen)


def read_running(fd, job):
    d = os.path.join(fd, "running")
    rows = []
    try:
        names = os.listdir(d)
    except OSError:
        return rows
    for name in sorted(names):
        if not name.startswith(job + "-"):
            continue
        path = os.path.join(d, name)
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                line = f.readline().rstrip("\n")
        except OSError:
            continue
        parts = line.split("\t")
        if len(parts) < 2 or parts[1] != job:
            continue
        row = {
            "file": path, "name": name, "pid": parse_pid(parts[0]),
            "job": parts[1],
            "role": parts[2] if len(parts) > 2 else "",
            "wt": parts[3] if len(parts) > 3 else "",
            "out": parts[4] if len(parts) > 4 else "",
            "t0": parts[5] if len(parts) > 5 else "",
            "tok": parts[6] if len(parts) > 6 else "",
            "start": parts[7] if len(parts) > 7 else "",
            "engine": name[len(job) + 1:],
        }
        row["alive"] = pid_alive(row["pid"], row["start"])
        rows.append(row)
    return rows


def read_quota_waits(fd, job):
    """扫描 <fd>/quota-wait/* 里等额度的登记，匹配活名 job。忽略隐藏文件与软链接；解析 TSV（第 2 列 pid、第 4 列 job、第 8 列 proc_start），
    兼容旧格式 7 列（没有 proc_start 按空处理）与缺第 4 列时按文件名 <job>@* 兜底匹配；核验 pid_alive。"""
    d = os.path.join(fd, "quota-wait")
    rows = []
    try:
        names = os.listdir(d)
    except OSError:
        return rows
    for name in sorted(names):
        if not name or name.startswith("."):
            continue
        path = os.path.join(d, name)
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                line = f.readline().rstrip("\n")
        except OSError:
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        row_job = str(parts[3]).strip() if len(parts) > 3 else ""
        if row_job:
            if row_job != str(job):
                continue
        elif not (name == job or name.startswith(job + "@")):
            continue
        pid = parse_pid(parts[1])
        start = parts[7] if len(parts) > 7 else ""
        engine = parts[2] if len(parts) > 2 and parts[2] else ""
        if not engine and name.startswith(job + "@"):
            engine = name[len(job) + 1:]
        rows.append({
            "file": path, "name": name, "pid": pid,
            "engine": engine, "job": row_job or str(job),
            "wt": parts[4] if len(parts) > 4 else "",
            "tmo": parts[5] if len(parts) > 5 else "",
            "role": parts[6] if len(parts) > 6 else "",
            "start": start, "alive": pid_alive(pid, start),
        })
    return rows


def matching_leases(cfg, root, job):
    proj = os.path.basename(os.path.abspath(root))
    root_real = os.path.realpath(root)
    rows = []
    try:
        all_rows = placing.read_leases()
    except Exception:
        all_rows = []
    for row in all_rows:
        if str(row.get("job") or "") != job:
            continue
        if str(row.get("project") or "") == proj:
            rows.append(row)
            continue
        rr = row.get("root")
        if rr and os.path.realpath(str(rr)) == root_real:
            rows.append(row)
    return rows


def lease_safe_path(cfg, path):
    if not path:
        return ""
    leases = os.path.realpath(os.path.join(cfg, "leases"))
    real = os.path.realpath(path)
    if os.path.dirname(real) != leases:
        return ""
    if os.path.islink(path) or not os.path.isfile(path):
        return ""
    return path


def release_lease_safe(cfg, row):
    raw = str(row.get("file") or "")
    if not raw:
        return False
    leases = os.path.realpath(os.path.join(cfg, "leases"))
    real = os.path.realpath(raw)
    if os.path.dirname(real) != leases:
        return False
    if not os.path.lexists(raw):
        return True
    path = lease_safe_path(cfg, raw)
    if not path:
        return False
    try:
        with placing.lease_lock():
            return bool(placing.release_lease(path, row.get("pid")))
    except Exception:
        return False


def is_local_lease(row):
    typ = str(row.get("place_type") or "").strip().lower()
    place = str(row.get("place") or "").strip().lower()
    return typ == "local" or (not typ and place == "local")


def project_base(root):
    v = os.environ.get("FAC_BASE", "").strip()
    if v:
        return v
    try:
        with open(os.path.join(root, ".factory", "config"), encoding="utf-8", errors="replace") as f:
            for raw in f:
                line = raw.strip()
                if line.startswith("FAC_BASE="):
                    val = line.split("=", 1)[1].strip().strip("\"'")
                    if val:
                        return val
    except OSError:
        pass
    return "main"


def safe_out_dir(root, out_dir):
    if not out_dir:
        return ""
    p = os.path.abspath(out_dir)
    if os.path.islink(p):
        return ""
    try:
        ok, real, _why = placing.guard_write(root, p)
    except Exception:
        return ""
    if not ok:
        return ""
    fd = os.path.realpath(os.path.join(root, "_tmp", "factory"))
    if not (real == fd or real.startswith(fd + os.sep)):
        return ""
    if os.path.exists(p) and not os.path.isdir(p):
        return ""
    return p


def _write_text_marker(path, text):
    if os.path.islink(path):
        return False
    tmp = path + ".tmp.%d" % os.getpid()
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
        return True
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        return False


def current_round(out_dir):
    """当前轮次令牌：先看这一轮 out 目录的 round，再看活目录的 round；都没有返回空。"""
    if not out_dir:
        return ""
    cands = [os.path.join(out_dir, "round"),
             os.path.join(os.path.dirname(os.path.abspath(out_dir)), "round")]
    for p in cands:
        try:
            if os.path.islink(p) or not os.path.isfile(p):
                continue
            with open(p, encoding="utf-8", errors="replace") as f:
                t = f.read(200).strip()
            if t:
                return t
        except OSError:
            continue
    return ""


def write_marker(root, out_dir, reason, drop=False):
    p = safe_out_dir(root, out_dir)
    if not p:
        return ""
    try:
        if not os.path.isdir(p):
            os.makedirs(p, exist_ok=True)
        marker = os.path.join(p, "stopped_by_user")
        if os.path.islink(marker):
            return ""
        now = time.time()
        ts = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now))
        epoch = f"{now:.6f}"
        rnd = current_round(p)
        head = "原因：%s\n时间：%s\nepoch：%s\n" % (reason or "用户要求停止", ts, epoch)
        if rnd:
            head += "round：%s\n" % rnd
        text = head + "状态：stopped_by_user（用户主动停止；非 envfail，不算环境失败，不连累重派计数）\n"
        if drop:
            text += "动作：drop\n"
        if not _write_text_marker(marker, text):
            return ""
        if drop:
            dropped = os.path.join(p, "dropped_by_user")
            if not os.path.islink(dropped):
                dtext = head + "状态：dropped_by_user（用户 --drop 取消，不再回队）\n动作：drop\n"
                _write_text_marker(dropped, dtext)
        return marker
    except OSError:
        return ""


def write_dropped_marker(root, job, reason):
    """排队活 --drop：在 _tmp/factory/<job>/dropped_by_user 写本轮取消标记（时间戳 + 动作：drop）。"""
    fd = os.path.join(root, "_tmp", "factory")
    p = safe_out_dir(root, os.path.join(fd, job))
    if not p:
        return ""
    try:
        if not os.path.isdir(p):
            os.makedirs(p, exist_ok=True)
        marker = os.path.join(p, "dropped_by_user")
        if os.path.islink(marker):
            return ""
        now = time.time()
        ts = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now))
        epoch = f"{now:.6f}"
        rnd = current_round(p)
        head = "原因：%s\n时间：%s\nepoch：%s\n" % (reason or "用户要求取消", ts, epoch)
        if rnd:
            head += "round：%s\n" % rnd
        text = head + "状态：dropped_by_user（用户 --drop 取消，不再回队）\n动作：drop\n"
        return marker if _write_text_marker(marker, text) else ""
    except OSError:
        return ""


def clean_dropped_state(root, job):
    """排队活 --drop 后同步按 pump.clear_dropped_job 同口径收口 state.json 的检查步/挂起/等待项。返回警告或空。"""
    path = os.path.join(root, ".factory", "pump", "state.json")
    if os.path.islink(path) or not os.path.isfile(path):
        return ""
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        return "读不出 .factory/pump/state.json（%s），检查链状态没同步收口" % e
    if not isinstance(data, dict):
        return "读不出 .factory/pump/state.json（不是对象），检查链状态没同步收口"
    try:
        import pump
        pump.clear_dropped_job(root, data, job)
        tmp = path + ".tmp.%d" % os.getpid()
        try:
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(json.dumps(data, ensure_ascii=False, sort_keys=True) + "\n")
            os.replace(tmp, path)
        except OSError:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise
    except Exception as e:
        return "同步清理 .factory/pump/state.json 失败：%s" % e
    return ""


def drop_queue_dir(root, job):
    """--drop 清队列目录：走 placing.guard_remove 的边界闸，返回 (成功, 原来有没有, 原因)。"""
    qdir = os.path.join(root, ".factory", "queue", job)
    existed = os.path.lexists(qdir)
    if not existed:
        return True, False, ""
    ok, why = placing.guard_remove(root, qdir)
    return bool(ok), existed, why


def remote_env(root, job, row, rr, fd):
    engine = str(row.get("engine") or (rr or {}).get("engine") or "")
    out_dir = (rr or {}).get("out") or os.path.join(fd, job, "out-" + engine)
    wt = (rr or {}).get("wt") or str(row.get("wt") or "")
    if not wt:
        wt = os.path.join(root, "_tmp", "wt-" + job)
    brief = os.path.join(fd, job, "brief.run.md")
    if not os.path.isfile(brief):
        brief = os.path.join(fd, job, "brief.md")
    if not os.path.isfile(brief):
        brief = "/dev/null"
    conn = str(row.get("conn") or row.get("place") or "")
    env = os.environ.copy()
    env.pop("FAC_RECOVER", None)
    env.update({
        "FAC_JOB": job,
        "FAC_ENGINE": engine,
        "FAC_ROLE": str(row.get("role") or "作者"),
        "FAC_WORKTREE": wt,
        "FAC_BRIEF": brief,
        "FAC_OUT": out_dir,
        "FAC_TMO": str(row.get("tmo") or 3600),
        "FAC_BASE": project_base(root),
        "FAC_PROJECT_ROOT": root,
        "FAC_PROJECT": os.path.basename(os.path.abspath(root)),
        "FAC_NOTE_DIR": os.path.join(wt, "_tmp", "notes", "%s-%s" % (job, engine)),
        "FAC_PLACE": str(row.get("place") or ""),
        "FAC_PLACE_CONN": conn,
        "FAC_HOST": conn,
        "FAC_SAVE_WIP": "1",
    })
    if row.get("file"):
        env["FAC_LEASE_FILE"] = str(row["file"])
    try:
        drv = placing.driver_for(str(row.get("place_type") or ""))
        if drv.get("connect"):
            env["FAC_PLACE_CONNECT"] = drv["connect"]
    except Exception:
        pass
    return env, out_dir


def hold_lease_safe(cfg, row, why):
    raw = str(row.get("file") or "")
    path = lease_safe_path(cfg, raw)
    if not path:
        return False
    try:
        with placing.lease_lock():
            return bool(placing.hold_lease(path, why))
    except Exception:
        return False


def remote_failure_hint(job, row, stage, rc, out):
    lines = out.strip().splitlines() if out.strip() else []
    summary = ""
    rest = []
    for i, raw in enumerate(lines):
        s = raw.strip()
        if s.startswith(("拉回失败：", "重派保护：", "错误")):
            summary = s
            rest = [ln.strip() for ln in lines[i + 1:] if ln.strip()]
            break
    if summary:
        detail = " ".join([summary] + rest)
    else:
        detail = lines[-1].strip() if lines else "没有输出"
    rec = next((ln.strip() for ln in lines if "remote.sh pull" in ln), "")
    if rec and rec not in detail:
        detail = (detail + " " + rec).strip()
    if not summary and not rec:
        detail = detail[-300:]
    return ("远程活 %s（%s）%s失败（退出 %s）：%s。占用、运行登记和远程目录都已保留；"
            "重连后重跑 fac stop %s，或按恢复命令执行 remote.sh pull（FAC_RECOVER=1）核对拉回"
            % (job, row.get("place") or "远程", stage, rc, detail, job))


def stop_remote(root, job, row, rr, fd):
    """先停远程工人，再拉回核对、删远程目录。全部成功才释放占用；任一步失败都保留 lease/running/远程目录。"""
    env, out_dir = remote_env(root, job, row, rr, fd)
    driver = os.path.join(HERE, "drivers", "remote.sh")
    outs = []
    try:
        r1 = subprocess.run(["bash", driver, "destroy", "stop"], cwd=root, env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            universal_newlines=True, timeout=300)
        outs.append(r1.stdout or "")
        if r1.returncode != 0:
            return r1.returncode, "".join(outs), out_dir, False, "停远程进程树"
        env2 = dict(env)
        env2.pop("FAC_RECOVER", None)
        env2["FAC_SAVE_WIP"] = "1"
        r2 = subprocess.run(["bash", driver, "pull"], cwd=root, env=env2,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            universal_newlines=True, timeout=300)
        outs.append(r2.stdout or "")
        if r2.returncode != 0:
            return r2.returncode, "".join(outs), out_dir, False, "拉回核对"
        r3 = subprocess.run(["bash", driver, "destroy", "files"], cwd=root, env=env2,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            universal_newlines=True, timeout=300)
        outs.append(r3.stdout or "")
        if r3.returncode != 0:
            return r3.returncode, "".join(outs), out_dir, False, "清理远程目录"
    except (OSError, subprocess.SubprocessError) as e:
        outs.append("调用远程驱动失败：%s" % e)
        return 1, "".join(outs), out_dir, False, "停远程进程树/拉回核对"
    released = release_lease_safe(placing.CFG, row)
    if not released:
        return 1, "".join(outs), out_dir, False, "释放占用"
    return 0, "".join(outs), out_dir, released, ""


def release_job_trial(job, engine):
    """停活成功后按引擎家族释放挂在这件活上的恢复试用锁；返回记录给 JSON/人看。"""
    fam = enginefault.family_of(str(engine or ""))
    if not fam:
        return None
    try:
        before = enginefault.trial_active(fam)
        had = bool(before and before.get("job") == job)
        enginefault.release_trial(fam, job)
        after = enginefault.trial_active(fam)
        cleared = not (after and after.get("job") == job)
    except Exception:
        had = False
        cleared = False
    return {"family": fam, "job": job, "had": had, "released": bool(had and cleared)}


def write_state_atomic(path, data):
    """state.json 原子写回：临时文件再改名。写不成抛 OSError，由调用方报出来，不当没事。"""
    tmp = path + ".tmp.%d" % os.getpid()
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, sort_keys=True)
            f.write("\n")
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def close_ci_inflight(root, job, state_data, info, drop):
    """活泵 CI 的 inflight 条目由 fac stop 清掉时（进程号已被复用、还没接上进程）：泵收尾见不到它了，
    这里按 fac stop 的标记把这一道记成结果，口径同 pump.finalize_ci——
    --drop 同 pump.clear_dropped_job（保留占位标 DROPPED，泵下一步见到 DROPPED 自己出结论），不带 --drop 记 BLOCKED（人工停止）并接着调 pump.conclude：
    inflight 一弹泵收尾再见不着这条，没人调 conclude，said 就一直卡着。两样都不重跑 CI。
    返回叫人的那句原因（结论已出、事件已写）；没到出结论的时候是空串。"""
    state_data["inflight"].pop(job, None)
    if drop:
        import pump
        pump.clear_dropped_job(root, state_data, job)
        return ""
    thing = str((info or {}).get("thing") or (job[:-3] if job.endswith("-ci") else job))
    checks = state_data.get("checks")
    plan = checks.get(thing) if isinstance(checks, dict) else None
    x = (plan.get("steps") or {}).get("CI") if isinstance(plan, dict) else None
    said = ""
    if isinstance(x, dict):
        x.update({"status": "BLOCKED", "why": "用户 fac stop 人工停止 CI，不自动重跑"})
        import pump
        try:
            pump.conclude(root, state_data, thing, True)   # --step 口径：事件先写进 events.jsonl 再抛 Wake；命令行里没人在等叫醒，接住
        except pump.Wake as w:
            said = w.reason
    return said


REMOTE_CI_PROTECTED_BRANCHES = {"main", "master", "beta", "hotfix", "stable"}
REMOTE_CI_BRANCH_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._/-]*$")


def _empty_remote_ci():
    return {"remote_run_cancelled": "", "remote_branch_deleted": "", "notes": []}


def _remote_ci_env():
    env = dict(os.environ)
    env["GIT_TERMINAL_PROMPT"] = "0"
    return env


def cleanup_remote_ci(root, job):
    """停 CI 时尽力取消 ci.json 记下的远端 run、删临时 ci/* 分支：纯标准库、安全受限、失败只记温和提示、绝不抛异常。
    拒绝软链接、坏 JSON、危险分支名或前缀（防误删真分支和参数注入）；没有/读不到 ci.json 时静默返回空结果。"""
    res = _empty_remote_ci()
    notes = res["notes"]
    ok_job, _why = valid_job(str(job or ""))
    if not ok_job:
        return res
    path = root
    for part in ("_tmp", "factory", str(job), "ci.json"):
        path = os.path.join(path, part)
        if os.path.islink(path):
            notes.append("跳过远端 CI 清理：ci.json 是软链接（拒绝读取）")
            return res
    try:
        with open(path, encoding="utf-8") as f:
            ci_state = json.load(f)
    except (OSError, ValueError):
        return _empty_remote_ci()
    if not isinstance(ci_state, dict):
        return _empty_remote_ci()
    res = _empty_remote_ci()
    notes = res["notes"]
    env = _remote_ci_env()

    run_id = str(ci_state.get("run_id") or "").strip()
    if run_id:
        if re.fullmatch(r"[0-9]+", run_id):
            try:
                p = subprocess.run(["gh", "run", "cancel", run_id], cwd=root, env=env, capture_output=True,
                                   text=True, timeout=20, stdin=subprocess.DEVNULL)
                rc = p.returncode
            except (OSError, subprocess.TimeoutExpired) as e:
                notes.append("未取消远端 CI run %s：%s（跳过，不阻断停活）" % (run_id, e.__class__.__name__))
            else:
                if rc == 0:
                    res["remote_run_cancelled"] = run_id
                    notes.append("已取消远端 CI run %s" % run_id)
                else:
                    notes.append("未取消远端 CI run %s：gh 退出 %s（跳过，不阻断停活）" % (run_id, rc))
        else:
            notes.append("未取消远端 CI run：run_id 不是纯数字，拒绝执行（%s）" % run_id[:80])

    branch = str(ci_state.get("branch") or "")
    prefix = str(ci_state.get("prefix") or "").strip()
    if branch:
        reason = ""
        if not prefix:
            reason = "prefix 为空"
        elif prefix.startswith("-") or ".." in prefix:
            reason = "prefix 不安全"
        elif branch == prefix or not branch.startswith(prefix):
            reason = "branch 不在 prefix 下（或就是前缀本身）"
        elif ".." in branch or not REMOTE_CI_BRANCH_RE.fullmatch(branch):
            reason = "branch 名字不符合安全约束"
        elif branch in REMOTE_CI_PROTECTED_BRANCHES:
            reason = "branch 是主线保护名"
        if reason:
            notes.append("未删远端分支 %s：%s，拒绝执行" % (branch[:120], reason))
        else:
            try:
                p = subprocess.run(["git", "-C", root, "push", "--no-verify", "origin", "--delete", branch], cwd=root,
                                   env=env, capture_output=True, text=True, timeout=20, stdin=subprocess.DEVNULL)
                rc = p.returncode
            except (OSError, subprocess.TimeoutExpired) as e:
                notes.append("未删远端临时 CI 分支 %s：%s（跳过，不阻断停活）" % (branch, e.__class__.__name__))
            else:
                if rc == 0:
                    res["remote_branch_deleted"] = branch
                    notes.append("已删远端临时 CI 分支 %s" % branch)
                else:
                    notes.append("未删远端临时 CI 分支 %s：git push 退出 %s（可能已删或离线，跳过）" % (branch, rc))
    return res


def stop_inflight_ci(root, job, state_path, state_data, info, reason, drop):
    """停活泵起的 CI（pump.py --ci，挂在 state.json["inflight"]）。先按进程号 + 启动时间核对再动手杀；
    标记落在 _tmp/factory/<job>/，泵收尾（pump.finalize_ci）见了标记记 DROPPED/BLOCKED、不重跑——
    所以真停掉的、进程已经退出的条目留给泵自己收，这里不弹。返回 (退出码, 给人看的话, JSON 字典)。"""
    pid = parse_pid(info.get("pid"))
    start = str(info.get("proc_start") or "")
    warnings, killed, notes = [], [], []
    reused = exited = False
    if pid <= 0:
        notes.append("%s 还没接上进程（没有进程号），没动手杀" % job)
    elif pid_alive(pid) and not pid_alive(pid, start):
        reused = True   # 进程号已经被别的进程复用：严禁按这个号杀
        notes.append("%s 登记的 pid %s 启动时间对不上（登记 %s，现在 %s）：进程号已被别的进程复用，没动手杀进程"
                     % (job, pid, start or "?", placing.process_start(pid) or "?"))
    elif pid_alive(pid, start):
        killed = stop_tree({pid}, "")
        notes.append("停了 CI 活：%s（pid %s）" % (job, pid))
    else:
        exited = True
        notes.append("%s 的进程（pid %s）已经退出，没动手杀" % (job, pid))
    marker = write_marker(root, os.path.join(root, "_tmp", "factory", job), reason, drop=drop)
    if not marker:
        warnings.append("写停止标记失败：_tmp/factory/%s/stopped_by_user" % job)
    status = "DROPPED" if drop else "BLOCKED"
    if reused or pid <= 0:
        # 过期登记泵收尾也见不着了：这里清掉，并按标记把这一道记成结果；写不成照实说，泵下次收尾见到登记再按标记收口
        try:
            said = close_ci_inflight(root, job, state_data, info, drop)
            write_state_atomic(state_path, state_data)
            notes.append("已清掉这条过期登记，CI 这道按 fac stop 记为 %s，不重跑" % status)
            if said:
                notes.append("结论已出，已写事件等人来读：%s（.factory/pump/events.jsonl）" % said)
        except Exception as e:
            warnings.append("清掉 .factory/pump/state.json 里 %s 的过期登记失败：%s" % (job, e))
    else:
        notes.append("泵收尾时按标记把 CI 这道记为 %s，不重跑" % status)
    if marker:
        notes.append("已写标记：%s" % marker)
    try:
        remote_ci = cleanup_remote_ci(root, job)
    except Exception as e:
        remote_ci = _empty_remote_ci()
        remote_ci["notes"].append("远端 CI 清理异常（忽略，不阻断停活）：%s" % e)
    for n in remote_ci.get("notes") or []:
        if n:
            notes.append(str(n))
    data = {"ok": not warnings, "job": job,
            "stopped": [{"kind": "ci", "job": job, "engine": "CI", "pid": pid, "proc_start": start, "active": bool(killed),
                         "killed": killed, "pid_reused": reused, "already_exited": exited, "marker": marker}],
            "inflight_stopped": True, "pid": pid, "not_found": False, "pid_reused": reused,
            "dropped": bool(drop), "reason": reason, "warnings": warnings,
            "remote_ci": remote_ci, "message": "；".join(notes)}
    return (0 if not warnings else 1), "；".join(notes), data


def cmd_stop(args):
    as_json = bool(args.json)
    ok, why = valid_job(args.job)
    if not ok:
        return die("活名不对：%s。%s" % (args.job, why), as_json)
    root = os.path.abspath(args.root or os.getcwd())
    cfg = placing.CFG
    fd = os.path.join(root, "_tmp", "factory")
    job = args.job
    reason = (args.reason or "").strip()
    drop = bool(getattr(args, "drop", False))

    # state.json["inflight"] 里挂着的 -ci 后台进程也照停（fac pump --ci 起的）
    state_path = os.path.join(root, ".factory", "pump", "state.json")
    inflight_info = None
    state_data = None
    if os.path.isfile(state_path) and not os.path.islink(state_path):
        try:
            with open(state_path, encoding="utf-8") as _f:
                state_data = json.load(_f)
        except (OSError, ValueError):
            state_data = None
    if isinstance(state_data, dict):
        inflight_map = state_data.get("inflight")
        if isinstance(inflight_map, dict) and job in inflight_map and isinstance(inflight_map.get(job), dict):
            _info = inflight_map.get(job)
            if job.endswith("-ci") or (isinstance(_info, dict) and _info.get("ci")):
                inflight_info = _info
    if inflight_info is not None:
        rc, msg, data = stop_inflight_ci(root, job, state_path, state_data, inflight_info, reason, drop)
        if as_json:
            print(json.dumps(data, ensure_ascii=False, sort_keys=True))
        else:
            for w in data["warnings"]:
                print("提醒：" + w)
            print(msg)
        return rc

    leases = matching_leases(cfg, root, job)
    running = read_running(fd, job)
    quota_waits = read_quota_waits(fd, job)
    running_by_engine = {r.get("engine"): r for r in running}
    matched_engines = set()
    stopped = []
    markers = []
    warnings = []
    local_roots = set()
    local_toks = set()
    local_entries = []
    remote_entries = []
    trial_targets = []

    for row in leases:
        engine = str(row.get("engine") or "")
        rr = running_by_engine.get(engine)
        if rr:
            matched_engines.add(engine)
        if is_local_lease(row):
            local_entries.append((row, rr))
        else:
            remote_entries.append((row, rr))

    for rr in running:
        if rr.get("engine") in matched_engines:
            continue
        # 没有租约的本地运行登记也照停（比如登记刚被清掉、进程还在）
        local_entries.append((None, rr))

    # 先处理远程：停远程工人进程树、尽量拉回 WIP、释放占用，再收本机这边的 fac 进程
    for row, rr in remote_entries:
        engine = str(row.get("engine") or "")
        rc, out, out_dir, released, stage = stop_remote(root, job, row, rr, fd)
        remote_ok = rc == 0
        if not remote_ok:
            why = stage + "失败"
            hold_lease_safe(placing.CFG, row, why)
            warnings.append(remote_failure_hint(job, row, stage, rc, out))
        if out.strip():
            for line in out.strip().splitlines()[-20:]:
                if not as_json:
                    print(line)
        if remote_ok:
            markers.append((out_dir, engine))
        stopped.append({
            "kind": "remote", "job": job, "engine": engine,
            "place": row.get("place") or "", "lease": row.get("file") or "",
            "released": released, "rc": rc, "ok": remote_ok,
        })
        if not remote_ok:
            continue   # 保留 lease、running 登记、远程目录和本机这轮的驱动进程，等恢复
        if released:
            trial_targets.append((stopped[-1], engine))
        if rr and rr.get("alive"):
            if rr.get("pid"):
                local_roots.add(rr["pid"])
            if rr.get("tok"):
                local_toks.add(rr["tok"])
        if rr and rr.get("file"):
            placing.guard_remove(root, rr["file"])

    # 本机：整棵进程树 TERM -> 等 2 秒 -> KILL，再安全释放租约
    local_active = False
    local_meta = []
    for row, rr in local_entries:
        row_pid = parse_pid((row or {}).get("pid"))
        row_start = str((row or {}).get("proc_start") or "")
        row_alive = bool(row) and pid_alive(row_pid, row_start)
        rr_alive = bool(rr and rr.get("alive"))
        engine = str((row or {}).get("engine") or (rr or {}).get("engine") or "")
        out_dir = (rr or {}).get("out") or ""
        if not out_dir and engine:
            out_dir = os.path.join(fd, job, "out-" + engine)
        was_active = row_alive or rr_alive
        if row_alive and row_pid:
            local_roots.add(row_pid)
        if rr_alive:
            if rr.get("pid"):
                local_roots.add(rr["pid"])
            if rr.get("tok"):
                local_toks.add(rr["tok"])
        if was_active:
            local_active = True
        local_meta.append({"row": row, "rr": rr, "engine": engine, "out_dir": out_dir, "was_active": was_active})
        if out_dir:
            markers.append((out_dir, engine))

    if local_roots or local_toks:
        killed = stop_tree(local_roots, next(iter(local_toks), "") if len(local_toks) == 1 else "")
        # 多个令牌逐个再扫一遍，防脱组子进程
        for tok in local_toks:
            extra = stop_tree(set(), tok)
            if extra:
                killed = sorted(set(killed) | set(extra))
    else:
        killed = []

    for meta in local_meta:
        row, rr = meta["row"], meta["rr"]
        engine, out_dir, was_active = meta["engine"], meta["out_dir"], meta["was_active"]
        released = False
        if row:
            released = release_lease_safe(cfg, row)
        rr_removed = True
        if rr and rr.get("file"):
            rr_removed = bool(placing.guard_remove(root, rr["file"])[0])
        if was_active or row:
            rec = {
                "kind": "local", "job": job, "engine": engine,
                "pid": (row or {}).get("pid") or (rr or {}).get("pid") or "",
                "lease": (row or {}).get("file") or "",
                "released": released, "active": bool(was_active),
                "killed": killed if was_active else [],
            }
            stopped.append(rec)
            if (released if row else True) and rr_removed:
                trial_targets.append((rec, engine))
        if was_active:
            local_active = True

    # 等额度登记（quota-wait）：停睡眠进程树、安全删除登记文件，记入 stopped，避免误报“没有在跑的活”
    for qw in quota_waits:
        qkilled = []
        if qw.get("alive") and qw.get("pid"):
            qkilled = stop_tree({qw["pid"]}, "")
        qremoved = True
        if qw.get("file"):
            qremoved = bool(placing.guard_remove(root, qw["file"])[0])
            if not qremoved:
                warnings.append("清理 quota-wait 登记失败：%s" % os.path.relpath(qw["file"], root))
        qeng = str(qw.get("engine") or "")
        qrec = {
            "kind": "quota_wait", "job": job, "engine": qeng,
            "pid": qw.get("pid") or "", "proc_start": qw.get("start") or "",
            "active": bool(qw.get("alive")), "killed": qkilled,
            "file": qw.get("file") or "", "removed": qremoved,
        }
        stopped.append(qrec)
        # 停止标记与普通本地停活一致落在本轮 out-<引擎>，泵收尾 dropped_by_user 才认得出（写活目录会被当成普通 stopped_by_user 回队）
        markers.append((os.path.join(fd, job, "out-" + qeng) if qeng else os.path.join(fd, job), qeng))

    trials = []
    for rec, engine in trial_targets:
        fam = enginefault.family_of(str(engine or ""))
        if not fam:
            continue
        info = next((x for x in trials if x.get("family") == fam and x.get("job") == job), None)
        if info is None:
            info = release_job_trial(job, engine) or {}
            if info:
                trials.append(info)
        if info:
            rec["trial_released"] = bool(info.get("released"))
            rec["trial_family"] = info.get("family") or fam

    # 去重写 stopped_by_user 标记（只写在输出目录里，不写 envfail）
    seen_dirs = set()
    for out_dir, _engine in markers:
        if not out_dir:
            continue
        real = os.path.realpath(os.path.abspath(out_dir))
        if real in seen_dirs:
            continue
        seen_dirs.add(real)
        marker = write_marker(root, out_dir, reason, drop=drop)
        if marker:
            # 给对应结果补上标记路径
            for rec in reversed(stopped):
                if rec.get("kind") and rec.get("engine") == _engine:
                    rec["marker"] = marker
                    break

    queue_removed = False
    if drop:
        okq, existed, whyq = drop_queue_dir(root, job)
        if not okq:
            warnings.append("清理队列目录失败：%s" % (whyq or "边界闸没让删"))
        elif existed:
            queue_removed = True

    if drop and queue_removed and not stopped and not local_active and not warnings:
        if not write_dropped_marker(root, job, reason):
            warnings.append("写 drop 标记失败：_tmp/factory/%s/dropped_by_user" % job)
        w = clean_dropped_state(root, job)
        if w:
            warnings.append(w)

    if not stopped and not local_active:
        if drop and warnings:
            msg = "取消失败：%s（%s）" % (job, "；".join(warnings))
            if as_json:
                print(json.dumps({"ok": False, "job": job, "dropped": False, "stopped": [], "not_found": False,
                                  "queue_removed": queue_removed, "message": msg, "warnings": warnings,
                                  "trials_released": []}, ensure_ascii=False, sort_keys=True))
            else:
                print(msg)
            return 1
        if drop and not warnings and queue_removed:
            msg = "已取消排队活：%s（队列目录已清理，不再回队）" % job
            if as_json:
                print(json.dumps({"ok": True, "job": job, "dropped": True, "stopped": [], "not_found": False,
                                  "message": msg, "trials_released": []}, ensure_ascii=False, sort_keys=True))
            else:
                print(msg)
            return 0
        msg = "没有在跑的活：%s（无需停止）" % job if not drop else "没有在跑的活：%s（也没有排队，无需取消）" % job
        if as_json:
            print(json.dumps({"ok": True, "job": job, "dropped": False, "stopped": [], "not_found": True, "message": msg,
                              "trials_released": [], "warnings": warnings}, ensure_ascii=False, sort_keys=True))
        else:
            print(msg)
        return 0

    if as_json:
        data = {"ok": not warnings, "job": job, "stopped": stopped, "not_found": False,
                "warnings": warnings, "reason": reason, "trials_released": trials,
                "dropped": bool(drop and not warnings), "queue_removed": queue_removed}
        print(json.dumps(data, ensure_ascii=False, sort_keys=True))
    else:
        for rec in stopped:
            if rec["kind"] == "remote":
                if rec.get("ok", True):
                    print("停了远程活：%s（%s）%s" % (job, rec.get("engine") or "工人", "，租约已释放" if rec.get("released") else ""))
                else:
                    print("远程活没停成：%s（%s），占用、运行登记和远程目录保留，等恢复" % (job, rec.get("engine") or "工人"))
            else:
                if rec.get("active"):
                    lnote = "已释放" if rec.get("released") else ("无租约" if not rec.get("lease") else "未释放或已不在")
                    print("停了本机活：%s（%s，pid %s），租约%s" % (
                        job, rec.get("engine") or "工人", rec.get("pid") or "?", lnote))
                else:
                    print("清掉过期记录：%s（%s）" % (job, rec.get("engine") or "工人"))
            if rec.get("marker"):
                print("已写标记：%s" % rec["marker"])
        if drop and not warnings:
            print("已按 --drop 取消：%s（不再回队）" % job)
        for tr in trials:
            if tr.get("released"):
                print("已释放试用锁：%s（%s）" % (tr.get("family") or "", job))
        for w in warnings:
            print("提醒：" + w)
    return 0 if not warnings else 1


def main(argv):
    ap = argparse.ArgumentParser(
        prog="fac stop",
        usage="fac stop <活名> [--drop] [--reason <说明>] [--json]",
        description="停掉正在跑的活：本机停整棵进程树并安全释放租约；远程先停远程工人进程树，再拉回核对，两步都成功才释放占用（失败保留 lease/running/远程目录并非 0 退出）；写入 `stopped_by_user` 标记供调度泵识别，不写 `envfail`。未找到在跑的活时提示并退出 0（幂等）。带 `--drop` 时写 dropped_by_user / 动作：drop，清掉队列目录且不再回队；排队检查活还会同步收口泵检查表里指向它的待跑步与挂起/等待项。活泵起的 CI（fac pump 自己起的 <活>-ci）照样停：先按进程号加启动时间核对再杀，停止标记写在 _tmp/factory/<活>-ci/，泵收尾见标记记 DROPPED（--drop）或 BLOCKED（人工停止），都不重跑 CI。",
    )
    ap.add_argument("--root", default="", help=argparse.SUPPRESS)
    ap.add_argument("--drop", action="store_true", help="彻底取消这件活：不回队，清理 .factory/queue/<活名> 并写 dropped_by_user 标记")
    ap.add_argument("--reason", default="", metavar="<说明>", help="停活原因（写进 stopped_by_user 标记）")
    ap.add_argument("--json", action="store_true", help="输出结构化 JSON")
    ap.add_argument("job", metavar="<活名>", help="要停的活名")
    args = ap.parse_args(argv)
    return cmd_stop(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
