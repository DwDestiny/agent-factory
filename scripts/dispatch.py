#!/usr/bin/env python3
"""调度室：全厂一个常驻循环，对在册的每个项目叫一次“走一步”（fac pump --step），按份额决定谁先派。

Input:  ~/.config/factory/dispatch/{projects,alive,pause,lock}、~/.config/factory/shares、占用账 leases/、各项目 .factory/queue/
Output: alive 每轮刷新；状态行给 fac dispatch 和 fac health；一步超时/出错时往项目 .factory/pump/events.jsonl 追加一行
Pos:    调度改造“调度室”这一半。泵那一半（--step、事件、挂起、fac pump 只等事件）在 scripts/pump.py 和 scripts/fac。

调度室不在自己进程里碰项目的活：每步是一个子进程，在那个项目的根目录、带那个项目自己的配置跑；
一个项目出错不拖垮别的。测试不等泵那一半：FAC_DISPATCH_STEP 指到别的可执行文件就改叫 <它> --step --max N（cwd=项目根）。

两半写死的接口（不许单边改）：
- bash scripts/fac pump --step --max N：标准输出最后一行 JSON
  {"launched":[活名…],"waiting":[{"job","why","since":进队 epoch}],"inflight":N,"cpu":这个项目在用的核数（含起了还没登记的）,
   "suspended":[活名…],"events":没读的事件数,"stop":"本轮整个项目停试的原因，没有就空"}；
  退出 0 正常，11 是拿不到本项目的泵锁，其它非 0 是这一步自己出错。
- 事件文件 <项目>/.factory/pump/events.jsonl，一行 {"id":递增整数,"t":"UTC 时间","job":"","reason":"","action":""}；
  已读游标 <项目>/.factory/pump/events.read 只有一个整数（写临时文件再换名）。
- 调度室在不在跑：dispatch/alive 一行 “<pid> <启动时间标识> <最后一轮 epoch>”，判活用 placing.process_alive，且最后一轮在 5 分钟内。
- 项目在不在册：dispatch/projects，一行一个项目根的真实路径。
- 暂停标记 dispatch/pause，两种写法：一串 “<pid> <启动时间标识> <原因>”（fac update --drain，写它的进程还在才算），
  或 “manual <epoch> <原因>”（dispatch.set_paused 写的跨连接持久暂停，不看进程）。有它调度室只收结果（--max 0）不派新活；
  进程没了标记不算（fac update --drain 中途被杀也不留死标记）。
"""
import argparse
import fcntl
import getpass
import hashlib
import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import placing  # noqa: E402
import enginefault  # noqa: E402   # scripts/enginefault.py：工人故障冷却和试用
import quota  # noqa: E402   # scripts/quota.py：收费方式、额度和选人共用
import wakes  # noqa: E402   # scripts/wakes.py：叫醒账和过期判断（和 pump.py 共用一处）
try:   # scripts/adopt.py：工厂升级增量叫醒（隔离夹具没拷它时跳过叫醒，不拦调度室）
    import adopt  # noqa: E402
except Exception:   # pragma: no cover
    adopt = None
try:   # scripts/report.py：统一复盘/冷却时间格式；隔离夹具没拷它时用下面的同口径兜底
    import report as report_mod  # noqa: E402
except ImportError:   # pragma: no cover
    report_mod = None
try:   # scripts/cli_ui.py：终端呈现（TTY 配色、对齐表格、截断）。老自检夹具只拷了部分脚本时退回朴素排版，不拦住调度室
    import cli_ui  # noqa: E402
except ImportError:   # pragma: no cover
    class _PlainUI(object):
        @staticmethod
        def trunc(text, n):
            text = " ".join(str(text).splitlines())
            return text if len(text) <= n else text[:max(0, n - 1)] + "…"

        @staticmethod
        def table(headers, rows, max_width=None):
            rows = [[str(c) for c in r] for r in (rows or [])]
            heads = [str(h) for h in (headers or [])]
            cols = max([len(heads)] + [len(r) for r in rows]) if (heads or rows) else 0
            widths = [0] * cols
            for i in range(cols):
                widths[i] = max([len(heads[i]) if i < len(heads) else 0] + [len(r[i]) if i < len(r) else 0 for r in rows])
            out = []
            if heads:
                out.append("  ".join((heads[i] if i < len(heads) else "").ljust(widths[i]) for i in range(cols)).rstrip())
            for r in rows:
                out.append("  ".join((r[i] if i < len(r) else "").ljust(widths[i]) for i in range(cols)).rstrip())
            return "\n".join(out)
    cli_ui = _PlainUI()

ROUND_S = 20.0       # 没变化多少秒一轮（FAC_DISPATCH_ROUND_S 可改，自检调小）
POLL_S = 1.0         # 等变化时每多少秒看一眼签名（FAC_DISPATCH_POLL 可改）
STEP_TMO = 120.0     # 一步最长多少秒，超了杀掉这一步（不杀活），记事件，下一轮再来（FAC_DISPATCH_STEP_TMO 可改）
STARVE_S = 1800.0    # 一件活等位超过多少秒，它的项目提到最前（FAC_DISPATCH_STARVE_S 可改，自检调小）
ALIVE_S = 300.0      # 最后一轮超过这么多秒没动，算调度室没在跑
EVENTS_OLD_S = 7200  # 没读的叫醒最老超过这么多秒，fac health 标【要处理】
PROJ_MAX = 20         # 一轮里一个项目最多派几件，到了就让别的项目先走，下一轮接着派
STEP_MAX = 3          # 单拍（一步）最多派几件；FAC_DISPATCH_STEP_MAX 可改，钳位 1..8
STEP_MAX_MIN = 1
STEP_MAX_MAX = 8
ROUND_MAX = 300      # 一轮最多叫几步（兜底防死循环；FAC_DISPATCH_ROUND_MAX 可改）
RUNNING_SAMPLE_S = 60.0   # 在跑件数采样：每一轮都看，最多每分钟落一行
RUNNING_KEEP_S = 8 * 86400   # running.tsv 只留 8 天


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def cooldown_reason(engine):
    """~/.config/factory/cooldown/<工人> 一行里的冷却原因（洗过控制字符）。"""
    try:
        with open(os.path.join(fac_home(), "cooldown", engine), encoding="utf-8", errors="replace") as f:
            line = f.readline().strip()
    except OSError:
        return ""
    parts = line.split(None, 1)
    return placing.safe_text(parts[1], False).strip() if len(parts) > 1 else ""


def fmt_cooldown(until, reason="", now=None):
    """冷却恢复时刻：当天 HH:MM；跨本地日期 MM-DD HH:MM（原因）。"""
    if report_mod is not None:
        try:
            return report_mod.format_cooldown(until, reason, now)
        except Exception:
            pass
    nw = time.time() if now is None else now
    try:
        ts = float(until)
        if time.strftime("%Y-%m-%d", time.localtime(ts)) == time.strftime("%Y-%m-%d", time.localtime(float(nw))):
            return time.strftime("%H:%M", time.localtime(ts))
        base = time.strftime("%m-%d %H:%M", time.localtime(ts))
    except (TypeError, ValueError, OverflowError, OSError):
        return ""
    why = placing.safe_text(reason or "", False).strip()
    return base + ("（{}）".format(why) if why else "")


def xdg_config():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")


def dispatch_dir(create=False):
    d = os.path.join(fac_home(), "dispatch")
    if create:
        os.makedirs(d, exist_ok=True)
    return d


def projects_path():
    return os.path.join(dispatch_dir(), "projects")


def alive_path():
    return os.path.join(dispatch_dir(), "alive")


def running_path():
    return os.path.join(dispatch_dir(), "running.tsv")


def pause_path():
    return os.path.join(dispatch_dir(), "pause")


def off_path():
    return os.path.join(dispatch_dir(), "off")


def mark_off():
    """显式 fac dispatch off 的停用标记：巡检 --fix 看到它就绝不自动拉起。"""
    try:
        atomic_write(off_path(), "%d\n" % int(time.time()))
    except OSError:
        pass


def clear_off():
    try:
        os.unlink(off_path())
    except OSError:
        pass


def shares_path():
    return os.path.join(fac_home(), "shares")


def fac_path():
    return os.path.join(os.path.dirname(os.path.abspath(__file__)), "fac")


def proj_name(root):
    return os.path.basename(root)


class StateDirError(Exception):
    """调度室的目录写不了：main 把它变成一句人话、非 0 退出，不留 Traceback。"""


def atomic_write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "{}.{}.{}.tmp".format(path, os.getpid(), time.time_ns())   # 并发写同一处（alive、shares 等）时各写各的临时文件，别互相换走/删掉
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _state_dir_message(d, err):
    why = getattr(err, "strerror", None) or str(err) or type(err).__name__
    return ("调度室的目录写不了：{}（{}）。改法：确认这个目录在能写的盘上、有剩余空间，"
            "用 chmod u+rwx {} 放行（或换一个能写的目录：FAC_HOME=/可写的目录 或 XDG_CONFIG_HOME=/可写的目录），再起调度室").format(d, why, d)


def read_projects():
    try:
        with open(projects_path(), encoding="utf-8") as f:
            return [l.strip() for l in f if l.strip() and not l.lstrip().startswith("#")]
    except OSError:
        return []


def write_projects(roots):
    atomic_write(projects_path(), "".join(r + "\n" for r in roots))


def read_shares():
    out = {}
    try:
        with open(shares_path(), encoding="utf-8") as f:
            for line in f:
                parts = line.split()
                if len(parts) >= 2 and not line.lstrip().startswith("#"):
                    try:
                        out[parts[0]] = float(parts[1])
                    except ValueError:
                        pass
    except OSError:
        pass
    return out


def write_alive():
    try:
        atomic_write(alive_path(), "%d %s %d\n" % (os.getpid(), placing.process_start(os.getpid()), int(time.time())))
    except OSError as e:
        try:
            if os.path.exists(alive_path() + ".tmp"):
                os.unlink(alive_path() + ".tmp")
        except OSError:
            pass
        # 一句人话、退出码非 0，不留 Traceback（直接调 write_alive 也一样）
        print(_state_dir_message(dispatch_dir(), e), file=sys.stderr)
        raise SystemExit(2)


def read_running_rows(path=None):
    """running.tsv 里的 (时刻, 件数)。坏行跳过；时刻是 Unix 秒。"""
    rows = []
    try:
        with open(path or running_path(), encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return rows
    for line in lines:
        parts = line.split()
        if len(parts) < 2:
            continue
        try:
            t = float(parts[0])
            n = int(float(parts[1]))
        except (TypeError, ValueError):
            continue
        if math.isfinite(t) and 0 < t < 10 ** 10 and n >= 0:
            rows.append((t, n))
    rows.sort(key=lambda x: x[0])
    return rows


def live_lease_count():
    """占用账里还真在干的件数：失联的远程活算；只留着待恢复文件的 held/idle 不算。"""
    n = 0
    for row in placing.active_leases(placing.read_leases()):
        if row.get("idle"):
            continue
        alive_proc = placing.process_alive(row.get("pid", 0), row.get("proc_start", ""))
        if row.get("held") and not alive_proc:
            continue
        n += 1
    return n


def append_running_sample(now=None):
    """每一轮采一次在跑件数，最多每分钟一行，只留 8 天。任何写失败都不许影响派活。"""
    try:
        now = float(time.time() if now is None else now)
        rows = read_running_rows()
        if rows and now - max(t for t, _n in rows) < RUNNING_SAMPLE_S:
            return False
        count = live_lease_count()
        cutoff = now - RUNNING_KEEP_S
        rows = [(t, n) for t, n in rows if t >= cutoff]
        rows.append((now, count))
        text = "".join("{:.3f}\t{}\n".format(t, n) for t, n in rows)
        try:
            atomic_write(running_path(), text)
        except OSError:
            return False
        return True
    except Exception:
        return False


def dispatch_alive():
    """在跑返回 (pid, 最后一轮 epoch)，不然 None。最后一轮超过 5 分钟没动也算没在跑。"""
    try:
        with open(alive_path(), encoding="utf-8") as f:
            parts = f.read().split()
    except OSError:
        return None
    if len(parts) < 3:
        return None
    try:
        pid = int(parts[0])
        last = float(parts[2])
    except ValueError:
        return None
    if not placing.process_alive(pid, parts[1]):
        return None
    if time.time() - last > ALIVE_S:
        return None
    return pid, last


def _drain_active():
    """有没有活跃的数字 <pid> 排水锁（fac update --drain）：写它的进程还在才算，manual 不算。"""
    try:
        with open(pause_path(), encoding="utf-8") as f:
            parts = f.read().split(None, 2)
    except OSError:
        return False
    if len(parts) < 2 or parts[0].lower() == "manual":
        return False
    try:
        pid = int(parts[0])
    except ValueError:
        return False
    return placing.process_alive(pid, parts[1])


def pause_reason():
    """暂停派新活的原因；没在暂停返回空串。
    manual <epoch> <原因> 是跨连接持久暂停（dispatch.set_paused）：首词 manual 就认，不看进程；
    数字写法是 fac update --drain 的排水锁，写它的进程没了（中途被杀）标记不算。"""
    try:
        with open(pause_path(), encoding="utf-8") as f:
            parts = f.read().split(None, 2)
    except OSError:
        return ""
    if not parts:
        return ""
    if parts[0].lower() == "manual":
        return parts[2].strip() if len(parts) > 2 and parts[2].strip() else "暂停派新活"
    if len(parts) < 2:
        return ""
    try:
        pid = int(parts[0])
    except ValueError:
        return ""
    if placing.process_alive(pid, parts[1]):
        return parts[2].strip() if len(parts) > 2 else "暂停派新活"
    return ""


def set_paused(paused, reason=""):
    """跨连接持久暂停派新活（proto 的 dispatch.set_paused）：写/删 dispatch/pause 的 manual 标记，返回当前暂停原因。
    paused=True 写 “manual <epoch> <原因>”（原因缺省“已暂停派新活”）；paused=False 删标记（本来没有也算成功）。
    活跃的排水锁（fac update --drain 写的数字 <pid>）不覆盖、不删：升排水现场还在，抛 RuntimeError("CONFLICT:drain_active")。
    并发：写和删都只碰这一个文件（atomic_write 临时文件加改名；删是原子的），同时来以最后一个动作为准，
    做到一半被杀最多留旧的或新的完整标记，不会留半行。"""
    if _drain_active():
        raise RuntimeError("CONFLICT:drain_active")
    if paused:
        text = "manual %d %s\n" % (int(time.time()), str(reason or "").strip() or "已暂停派新活")
        atomic_write(pause_path(), text)
    else:
        try:
            os.unlink(pause_path())
        except OSError:
            if os.path.exists(pause_path()):   # 删不掉且还在：照实报错，别谎说已恢复派活
                raise
    return pause_reason()


def queue_entries(root):
    """队列里的活：(名, brief 的 mtime)。只看目录和文件时间，不读项目配置。"""
    qd = os.path.join(root, ".factory", "queue")
    out = []
    try:
        names = os.listdir(qd)
    except OSError:
        return out
    for n in names:
        b = os.path.join(qd, n, "brief.md")
        try:
            if os.path.isfile(b):
                out.append((n, os.path.getmtime(b)))
        except OSError:
            pass
    return out


def inflight_jobs(root):
    """泵状态里还没收掉的活。读泵的状态文件（运行态，不是项目配置）。"""
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        return set()
    fl = st.get("inflight") if isinstance(st, dict) else None
    return set(fl) if isinstance(fl, dict) else set()


def lease_marks():
    """占用账的文件名清单（不读内容）：文件名里带着项目名。"""
    try:
        return [n for n in os.listdir(placing.leases_dir()) if not n.startswith(".") and not n.endswith(".tmp") and n != "queue"]
    except OSError:
        return []


def project_busy(root):
    """这个项目有没有要调度室管的事：排队、占用账里有它、泵没收完。只看文件时间和目录，不起子进程、不读项目配置。
    宁可误判成忙（多叫一步，一步自己发现没事就完）不放过真忙。"""
    if queue_entries(root):
        return True
    mark = "__" + proj_name(root) + "__"
    if any(mark in n for n in lease_marks()):
        return True
    return bool(inflight_jobs(root))


def active_project_leases(proj):
    return [x for x in placing.active_leases(placing.read_leases()) if x.get("project") == proj]


def cpu_from_leases(proj):
    """全机占用账里这个项目的 cpu 预留合计（还没叫到第一步时的估计；叫到以后用 --step 回的 cpu，含起了还没登记的）。"""
    total = 0.0
    for x in active_project_leases(proj):
        try:
            total += float(x.get("cpu") or 0)
        except (TypeError, ValueError):
            pass
    return total


def signature(roots):
    """轻量变动签名：占用账、各项目队列、登记表、暂停标记与工人冷却到期状态。泵的状态文件不算（一步自己也写它，算进去会自己叫醒自己）。"""
    parts = []
    now = time.time()
    bases = [placing.leases_dir()]
    for r in roots:
        bases.append(os.path.join(r, ".factory", "queue"))
    for base in bases:
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames.sort()
            for name in sorted(filenames):
                if name.endswith(".tmp"):
                    continue
                p = os.path.join(dirpath, name)
                try:
                    parts.append("{}:{}".format(p, os.path.getmtime(p)))
                except OSError:
                    pass
    cd_dir = os.path.join(fac_home(), "cooldown")
    if os.path.isdir(cd_dir):
        for name in sorted(os.listdir(cd_dir)):
            if not quota.is_cooldown_file(name):
                continue
            p = os.path.join(cd_dir, name)
            try:
                mt = os.path.getmtime(p)
                tok = open(p, encoding="utf-8").read().split()
                until = float(tok[0]) if tok else 0.0
                state = "expired" if until <= now else "cooling"
                parts.append("cd:{}:{}:{}".format(name, mt, state))
            except (OSError, ValueError):
                pass
    ef_p = os.path.join(fac_home(), "engine-faults.json")
    if os.path.isfile(ef_p):
        try:
            mt = os.path.getmtime(ef_p)
            data = json.load(open(ef_p, encoding="utf-8"))
            ex = sum(1 for v in (data.values() if isinstance(data, dict) else []) if isinstance(v, dict) and float(v.get("until", 0) or 0) <= now)
            parts.append("ef:{}:{}".format(mt, ex))
        except (OSError, ValueError, TypeError):
            pass
    for tag, p in (("proj", projects_path()), ("pause", pause_path())):
        try:
            parts.append("{}:{}".format(tag, os.path.getmtime(p)))
        except OSError:
            pass
    return "|".join(parts)


def step_argv(root, maxn):
    step = os.environ.get("FAC_DISPATCH_STEP")
    if step:
        return [step, "--step", "--max", str(maxn)]
    return ["bash", fac_path(), "pump", "--step", "--max", str(maxn)]


def read_tail(path, limit=65536):
    """只读文件末尾 limit 字节：一步的输出整份读进内存，替身吐几百 MB 时调度室跟着胖。要的是末尾那行 JSON，开头被截掉的半行无碍。"""
    try:
        with open(path, "rb") as f:
            f.seek(0, os.SEEK_END)
            size = f.tell()
            f.seek(max(0, size - limit))
            data = f.read()
    except OSError:
        return ""
    return data.decode("utf-8", "replace")


def run_step(root, maxn):
    """对项目叫一次“走一步”。超了 STEP_TMO 杀掉这一步（它起的活各开一个会话，不在它这一棵进程里，不受影响）。
    输出进临时文件不进管道：管道会被它起的活（独立会话）攥住，杀掉这一步以后还占着写端，communicate 就得等活做完。"""
    tmo = float(os.environ.get("FAC_DISPATCH_STEP_TMO", STEP_TMO))
    outp = os.path.join(dispatch_dir(create=True), "step.%d.out" % os.getpid())
    errp = outp[:-4] + ".err"
    try:
        of = open(outp, "w", encoding="utf-8")
        ef = open(errp, "w", encoding="utf-8")
    except OSError as e:
        return {"error": "临时文件开不了：{}".format(e)}
    try:
        try:
            p = subprocess.Popen(step_argv(root, maxn), cwd=root, stdin=subprocess.DEVNULL, stdout=of, stderr=ef)
        except OSError as e:
            return {"error": "步子起不来：{}".format(e)}
        timed_out = False
        try:
            p.wait(timeout=tmo)
        except subprocess.TimeoutExpired:
            timed_out = True
            p.terminate()
            try:
                p.wait(timeout=3)
            except subprocess.TimeoutExpired:
                p.kill()
                try:
                    p.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    return {"error": "步子杀不掉（多半卡在挂死的盘上），先不等它"}   # 卡在系统调用里的进程杀不死，等它就把全厂的循环也卡住
    finally:
        of.close()
        ef.close()
    out = read_tail(outp)
    err = read_tail(errp)
    for x in (outp, errp):
        try:
            os.unlink(x)
        except OSError:
            pass
    if timed_out:
        return {"tmo": True, "out": out}
    if p.returncode == 11:
        return {"lockbusy": True}
    line = ""
    for l in (out or "").splitlines():
        if l.strip():
            line = l
    try:
        d = json.loads(line)
    except ValueError:
        d = None
    if p.returncode != 0 or not isinstance(d, dict):
        tail = " ".join((err or out or "").split())[-300:]
        return {"error": "退出 {}{}{}".format(p.returncode, "：" if tail else "", tail)}
    d.setdefault("launched", [])
    d.setdefault("waiting", [])
    d.setdefault("suspended", [])
    d.setdefault("stop", "")
    return d


def events_paths(root):
    d = os.path.join(root, ".factory", "pump")
    return os.path.join(d, "events.jsonl"), os.path.join(d, "events.read")


def read_cursor(root):
    return wakes.read_cursor(root)


def events_rows(root):
    return wakes.all_rows(root)


def append_event(root, reason, action, job=""):
    """调度室写的事件（一步超时、一步出错）。和泵写的一样（判断和去重都在 scripts/wakes.py）：
    一行一条、id 递增；同一件同一原因还没读的不再写新行，只更新次数和最后时间；同一件活只留最新一条。
    项目目录没了不写更不建：建回去目录就划不掉了，永远在册。"""
    if not os.path.isdir(root):
        return False
    try:
        return wakes.append_event(root, None, job, reason, action)
    except OSError:
        return False


def events_unread(root):
    """没读的、还作数的叫醒数和最老那条的 epoch（认不出写的时间就用文件时间）。供状态和 health。
    过期的不数（判断只在 wakes.py 一处）。"""
    try:
        count = wakes.unread_count(root)
        oldest = wakes.unread_oldest(root) if count else None
        if count and oldest is None:
            try:
                oldest = os.path.getmtime(events_paths(root)[0])
            except OSError:
                oldest = None
        return count, oldest
    except Exception:
        return 0, None


def fmt_dur(sec):
    m = int(max(0, sec) // 60)
    if m < 1:
        return "不到 1 分钟"
    if m < 120:
        return "%d 分钟" % m
    return "%d 小时" % (m // 60)


def weight_of(weights, root):
    try:
        w = float(weights.get(proj_name(root), 1.0))
    except (TypeError, ValueError):
        w = 1.0
    return w if w > 0 else 1.0


_WARNED_STEP_MAX = set()   # 常驻调度每拍都读 FAC_DISPATCH_STEP_MAX：同一个原值一进程只提示一次；换了新值是新键，照提示


def _step_max_hint(raw, line):
    if raw in _WARNED_STEP_MAX:
        return
    _WARNED_STEP_MAX.add(raw)
    print(line, file=sys.stderr)


def step_max_cap():
    """单拍上限：FAC_DISPATCH_STEP_MAX（缺省 3），钳位 1..8；写坏的按缺省。
    越界、写坏都往 stderr 提示一行（同一个原值一进程只提一次）；合法值和空值不出声。"""
    raw = os.environ.get("FAC_DISPATCH_STEP_MAX")
    if raw is None or not str(raw).strip():
        return STEP_MAX
    try:
        n = int(str(raw).strip())
    except (TypeError, ValueError):
        _step_max_hint(raw, "警告：FAC_DISPATCH_STEP_MAX={!r} 认不出，退回默认 {}（支持 {}..{}）".format(raw, STEP_MAX, STEP_MAX_MIN, STEP_MAX_MAX))
        return STEP_MAX
    if STEP_MAX_MIN <= n <= STEP_MAX_MAX:
        return n
    clamped = max(STEP_MAX_MIN, min(STEP_MAX_MAX, n))
    _step_max_hint(raw, "提示：FAC_DISPATCH_STEP_MAX={!r} 越界，已钳位到 {}（范围 {}..{}）".format(raw, clamped, STEP_MAX_MIN, STEP_MAX_MAX))
    return clamped


def _clamp_step_max(sm):
    """调用方显式给的单拍上限也收进 1..8（与环境变量同一个口径）：是整数就钳位，0、负数、超大都拦在边界上；认不出的按缺省。"""
    try:
        n = int(str(sm).strip()) if isinstance(sm, str) else int(sm)
    except (TypeError, ValueError, OverflowError):
        return STEP_MAX
    return max(STEP_MAX_MIN, min(STEP_MAX_MAX, n))


def project_share_cap(weights, root, step_max=None, projects=None):
    """项目份额槽位：单拍上限按各项目份额权重分给本项目的那一份（floor，至少 1 份，不超过单拍上限）。
    只有一个项目时就是整个单拍上限；两个等份项目时各 1 份，保持跨项目份额公平。
    step_max 没给读环境变量；显式给了也照 1..8 钳位，调用方传 0、负数、超大绕不过边界。
    参与分的项目按目录名去重，当前项目一定算在份里；权重写坏、非正的按 1 算。"""
    sm = step_max_cap() if step_max is None else _clamp_step_max(step_max)
    names = set()
    if projects:
        for x in projects:
            n = proj_name(str(x))
            if n:
                names.add(n)
    elif isinstance(weights, dict) and weights:
        names.update(str(k) for k in weights)
    names.add(proj_name(str(root)))
    total = 0.0
    for n in names:
        total += weight_of(weights, n)
    w = weight_of(weights, root)
    try:
        share = (w / total) if total > 0 else 1.0
        return max(1, min(sm, int(math.floor(sm * share + 1e-9))))
    except (TypeError, ValueError, OverflowError):
        return max(1, sm)


def project_running_count(root, info):
    """项目现在算在跑的件数：优先用 --step 回的数，没叫过就看占用账和泵 inflight。"""
    d = info.get(root) if isinstance(info, dict) else None
    if isinstance(d, dict) and d.get("inflight") is not None:
        try:
            return max(0, int(d.get("inflight") or 0))
        except (TypeError, ValueError):
            pass
    try:
        return len(active_project_leases(proj_name(root))) + len(inflight_jobs(root))
    except Exception:
        return 0


def step_max_for(root, weights, info, paused=False, projects=None):
    """这一步给这个项目最多派几件：暂停 0；否则 min(单拍上限, max(1, share_cap - running))。
    结果落在 1..单拍上限：在跑的没到份额就补到份额，到了或超了也至少给 1（份额管公平，不封死项目），单项目、多项目同一口径。"""
    if paused:
        return 0
    sm = step_max_cap()
    cap = project_share_cap(weights, root, sm, projects=projects)
    running = project_running_count(root, info)
    return max(1, min(sm, max(1, cap - running)))


def order_key(root, info, weights):
    """份额排序键：在用的核数除以权重，小的先派一件；派完重算。平手让最久没派的先来（只按项目名的话，名字靠前的会连占两个位子），再平手按项目名。"""
    cpu = (info.get(root) or {}).get("cpu")
    if cpu is None:
        cpu = cpu_from_leases(proj_name(root))
    try:
        cpu = float(cpu)
    except (TypeError, ValueError):
        cpu = 0.0
    return (cpu / weight_of(weights, root), (info.get(root) or {}).get("last", 0.0), proj_name(root))


def pick_boost(choices, info, now, starve_s, consumed):
    """一件活等位超过 STARVE_S，它的项目提到最前；一次只提一个（等得最久的那个），派出一件就回到正常次序。"""
    best = None
    best_since = None
    for r in choices:
        if r in consumed:
            continue
        for w in ((info.get(r) or {}).get("waiting") or []):
            try:
                since = float(w.get("since"))
            except (TypeError, ValueError):
                continue
            if now - since >= starve_s and (best_since is None or since < best_since):
                best, best_since = r, since
    return best


_RECOVER = {"proc": None, "lease": "", "started": 0.0, "job": ""}


def held_lease_rows():
    """占用账里标着保留的（远程还有没回本机的东西）。带 idle 的也在：登记还护着远程目录。"""
    try:
        rows = placing.read_leases()
    except Exception:
        return []
    return [x for x in placing.active_leases(rows) if x.get("held")]


def _recover_lock(path):
    """非阻塞拿一把 flock；拿不到返回 None。"""
    try:
        fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    except OSError:
        return None
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None
    return fd


def _recover_can(row):
    """这条保留占用能不能走仓库 remote.sh 的恢复命令（和 fac held_recov 的规矩一致）。"""
    if not row.get("wt") or not row.get("tmo"):
        return False
    if os.path.isfile(os.path.join(placing.CFG, "ext", "remote.sh")):
        return False
    try:
        d = placing.driver_for(row.get("place_type") or "")
    except Exception:
        return False
    drv = d.get("driver") or ""
    repo_drv = os.path.join(os.path.dirname(os.path.abspath(__file__)), "drivers", "remote.sh")
    return bool(drv) and os.path.realpath(drv) == os.path.realpath(repo_drv)


def _git_root_ok(path):
    return bool(path) and os.path.isdir(path) and (os.path.isdir(os.path.join(path, ".git")) or os.path.isfile(os.path.join(path, ".git")))


def _lease_root(row, roots=None):
    """这条登记属于哪个项目根（仓库主检出）。"""
    r = row.get("root") or ""
    if _git_root_ok(r):
        return r
    proj = row.get("project") or ""
    cands = list(roots or [])
    for rr in read_projects():
        if rr not in cands:
            cands.append(rr)
    for rr in cands:
        if _git_root_ok(rr) and (not proj or proj_name(rr) == proj):
            return rr
    wt = row.get("wt") or ""
    if "/_tmp/" in wt:
        p = wt.split("/_tmp/", 1)[0]
        if _git_root_ok(p):
            return p
    return ""


def _held_same_lease(a, b):
    """同一个登记文件可能被释放后又被同名新活占上：按身份字段对一遍，只许关原来那一条。"""
    if not isinstance(a, dict) or not isinstance(b, dict):
        return False
    keys = ("job", "engine", "place", "project", "ts", "pid", "held_ts")
    return all(str(a.get(k) or "") == str(b.get(k) or "") for k in keys)


def _append_held_close_audit(row, reason):
    """死租约自动结案的审计行：只在登记真的释放以后写；写不进也不把释放撤回去。"""
    line = "{} 自动结案死租约：活 {}，场所 {}，角色 {}，工人 {}，项目 {}；{}\n".format(
        time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        placing.safe_text(row.get("job") or "（没记）", False),
        placing.safe_text(row.get("place") or "（没记）", False),
        placing.safe_text(row.get("role") or "（没记）", False),
        placing.safe_text(row.get("engine") or "（没记）", False),
        placing.safe_text(row.get("project") or "（没记）", False),
        placing.safe_text(reason, False))
    try:
        with open(os.path.join(dispatch_dir(create=True), "recover.log"), "a", encoding="utf-8") as f:
            f.write(line)
    except OSError as e:
        print("死租约自动结案审计写不进 recover.log：{}".format(e), file=sys.stderr)


def close_unrecoverable_held(lf, row, roots=None, verbose=False):
    """核对是不可恢复的死 held 租约才释放登记并写审计；看不准、登记变了、工作树还在都保留。释放了就返回 True。"""
    if not lf or not isinstance(row, dict):
        return False
    root = _lease_root(row, roots) or str(row.get("root") or "")
    rlog = os.path.join(dispatch_dir(), "recover.log")
    if not placing.held_unrecoverable(row, root=root, recover_log=rlog):
        return False
    with placing.lease_lock():
        fresh = placing.read_json_line(lf)
        if not isinstance(fresh, dict) or not fresh.get("held") or not _held_same_lease(row, fresh):
            return False
        reason = placing.held_unrecoverable(fresh, root=root, recover_log=rlog)
        if not reason or not placing.release_lease(lf):
            return False
    _append_held_close_audit(fresh, reason)
    if verbose:
        print("保留占用自动结案：{}（{}）在 {}，{}".format(fresh.get("job"), fresh.get("engine"), fresh.get("place"), reason), flush=True)
    return True


def recover_due_held(roots=None, now=None, verbose=False):
    """保留的占用到点了就自动再收一次：头一次 5 分钟后，之后翻倍拉长。
    一次只收一件、另起子进程不挡别的步子；连不上的机器失败后把下次时间推远，不会每轮都试。
    本机工作树和远程目录都没有的无头死租约、或只读角色连续不可恢复的死租约先自动结案：
    两种结案都释放那条保留登记；登记没标 idle（工人没确认停干净）的，连它计着的核数、内存一起放掉。
    实际干活的还是 fac held-recover（走驱动 pull 同一条路）。返回这次起的登记文件，没有返回空串。"""
    global _RECOVER
    now = float(time.time() if now is None else now)
    p = _RECOVER.get("proc")
    if p is not None:
        rc = p.poll()
        if rc is None:
            try:
                tmo = float(os.environ.get("FAC_DISPATCH_RECOVER_TMO", "600"))
            except ValueError:
                tmo = 600.0
            if now - _RECOVER.get("started", now) > tmo:
                try:
                    p.terminate()
                    p.wait(timeout=3)
                except Exception:
                    try:
                        p.kill()
                    except Exception:
                        pass
                rc = p.poll()
            if rc is None:
                return ""
        if verbose:
            print("保留占用自动再收结束：{}（退出 {}）".format(_RECOVER.get("job") or _RECOVER.get("lease"), rc), flush=True)
        done_lf = _RECOVER.get("lease") or ""
        if rc != 0 and done_lf:
            done_row = placing.read_json_line(done_lf)
            if isinstance(done_row, dict):
                close_unrecoverable_held(done_lf, done_row, roots, verbose)
        _RECOVER = {"proc": None, "lease": "", "started": 0.0, "job": ""}
    rows = [x for x in held_lease_rows() if placing.held_next_time(x, now) <= now]
    if not rows:
        return ""
    rows.sort(key=lambda x: (float(x.get("held_ts") or 0), str(x.get("job") or "")))
    for row in rows:
        lf = row.get("file") or ""
        if not lf or not os.path.exists(lf):
            continue
        if close_unrecoverable_held(lf, row, roots, verbose):
            continue
        if not _recover_can(row):
            continue
        root = _lease_root(row, roots)
        if not root:
            # 找不到项目根，收不了：先把下次推远，别每轮空看
            with placing.lease_lock():
                fresh = placing.read_json_line(lf)
                if isinstance(fresh, dict) and fresh.get("held"):
                    tries = int(fresh.get("recov_tries") or 0) + 1
                    placing.update_lease(lf, recov_tries=tries, recov_last=int(now),
                                         recov_next=round(now + placing.held_backoff(tries), 3))
            continue
        tag = hashlib.sha1(os.path.abspath(lf).encode("utf-8")).hexdigest()[:16]
        lpath = os.path.join(dispatch_dir(create=True), "recover-lease-" + tag + ".lock")
        lfd = _recover_lock(lpath)
        if lfd is None:
            continue   # 另一个调度循环正在收这一件
        sfd = _recover_lock(os.path.join(dispatch_dir(create=True), "recover.lock"))
        if sfd is None:
            os.close(lfd)
            return ""   # 一次只收一件；别的已经有一件在收
        with placing.lease_lock():
            fresh = placing.read_json_line(lf)
            if not isinstance(fresh, dict) or not fresh.get("held") or placing.held_next_time(fresh, now) > now:
                os.close(lfd)
                os.close(sfd)
                continue
            tries = int(fresh.get("recov_tries") or 0) + 1
            placing.update_lease(lf, recov_tries=tries, recov_last=int(now),
                                 recov_next=round(now + placing.held_backoff(tries), 3))
        # 先在 driver-recover.log 里划一道：fac held-recover 抄的是这份日志的 tail -n 20，当次输出不足 20 行时上一轮的输出还留在里面，
        # 只读角色判“最近一次拉回”只认这道标记以后的那一段。写不进去不挡恢复
        placing.mark_held_attempt(root, fresh.get("job"), fresh.get("engine"), tries)
        logp = os.path.join(dispatch_dir(create=True), "recover.log")
        try:
            logfh = open(logp, "a", encoding="utf-8")
        except OSError:
            logfh = None
        env = dict(os.environ)
        env.setdefault("FAC_PULL_TIMEOUT", "600")
        try:
            child = subprocess.Popen(["bash", fac_path(), "held-recover", lf], cwd=root,
                                     stdin=subprocess.DEVNULL,
                                     stdout=logfh if logfh else subprocess.DEVNULL,
                                     stderr=subprocess.STDOUT if logfh else subprocess.DEVNULL,
                                     start_new_session=True, pass_fds=(lfd, sfd), env=env)
        except OSError as e:
            if logfh:
                logfh.close()
            os.close(lfd)
            os.close(sfd)
            if verbose:
                print("保留占用自动再收起不来：{}（{}）".format(lf, e), flush=True)
            return ""
        if logfh:
            logfh.close()
        os.close(lfd)
        os.close(sfd)
        _RECOVER = {"proc": child, "lease": lf, "started": time.time(), "job": str(fresh.get("job") or "")}
        if verbose:
            print("保留占用自动再收：{}（{}）在 {}，第 {} 次".format(fresh.get("job"), fresh.get("engine"),
                                                             fresh.get("place"), tries), flush=True)
        return lf
    return ""


def held_status_lines(now=None):
    """fac dispatch status 的保留占用行：哪件、哪台、多久了、下次什么时候再试。"""
    now = float(time.time() if now is None else now)
    out = []
    for row in held_lease_rows():
        job = "".join(c if c.isprintable() else " " for c in str(row.get("job") or ""))
        place = "".join(c if c.isprintable() else " " for c in str(row.get("place") or ""))
        eng = "".join(c if c.isprintable() else " " for c in str(row.get("engine") or ""))
        try:
            ts = float(row.get("held_ts") or row.get("ts") or 0)
        except (TypeError, ValueError):
            ts = 0.0
        dur = fmt_dur(now - ts) if ts else "不知多久"
        nxt = placing.held_next_time(row, now)
        if _RECOVER.get("lease") == row.get("file") and _RECOVER.get("proc") is not None and _RECOVER["proc"].poll() is None:
            when = "正在再收"
        elif nxt <= now:
            when = "下次再试：马上"
        else:
            when = "下次再试：{}（还有 {}）".format(enginefault.cooling_clock(nxt, now), fmt_dur(nxt - now))
        line = "保留的占用：{}（{}）在 {}，保留了 {}，{}".format(job, eng or "?", place, dur, when)
        if row.get("idle"):
            line += "（只记远程目录，不占核和内存）"
        out.append(line)
    return out


def one_round(roots, weights, info, paused, verbose):
    """一整圈：小的先派一件、派完重算，直到谁都派不出去（或都在暂停/停试/出错）。返回 (派了几件, 叫了几步)。"""
    now = time.time()
    recover_due_held(roots, now, verbose)
    starve_s = float(os.environ.get("FAC_DISPATCH_STARVE_S", STARVE_S))
    max_steps = int(os.environ.get("FAC_DISPATCH_ROUND_MAX", ROUND_MAX))
    cands = []
    for r in roots:
        if not os.path.isdir(r):
            continue   # 一轮里目录没了：这轮不叫它，下一轮开头划掉
        if not project_busy(r):
            continue   # 没排队也没在跑的项目跳过，不起子进程
        d = info.setdefault(r, {})
        d["cpu"] = cpu_from_leases(proj_name(r))   # 每轮先从占用账重估；叫过一步的马上被 --step 回的数盖掉
        cands.append(r)
    if not cands:
        return 0, 0
    shelved = set()
    consumed = set()
    seen = set()    # 这一轮派过的（项目，活名）
    taken = {}      # 这一轮每个项目派了几件
    called = set()
    launched_total = 0
    steps = 0
    while steps < max_steps:
        choices = [r for r in cands if r not in shelved]
        if not choices:
            break
        target = pick_boost(choices, info, now, starve_s, consumed)
        boosted = bool(target)
        if not target:
            for r in choices:
                if r not in called:
                    info[r]["cpu"] = cpu_from_leases(proj_name(r))   # 这轮还没叫到的：它的活可能刚做完，选之前再看一眼账，别拿开头那一眼排
            target = min(choices, key=lambda r: order_key(r, info, weights))
        called.add(target)
        maxn = step_max_for(target, weights, info, paused, projects=cands)
        steps += 1
        if verbose:
            print("步：{}（--max {}{}）".format(proj_name(target), maxn, "，提到最前" if boosted else ""), flush=True)
        write_alive()   # 每走一步报一次活着：一轮长的时候，别的项目不会误以为调度室停了
        res = run_step(target, maxn)
        if res.get("tmo"):
            append_event(target, "一步超时", "这一步跑了 %d 秒没完，已杀掉这一步（在跑的活没动），下一轮再来；总超时的看 .factory/pump/ 里这件的日志" % int(float(os.environ.get("FAC_DISPATCH_STEP_TMO", STEP_TMO))))
            print("一步超时：{}，已杀掉这一步（在跑的活没动），记了事件".format(proj_name(target)), flush=True)
            shelved.add(target)
            continue
        if res.get("lockbusy"):
            if verbose:
                print("步：{} 拿不到泵锁，本轮跳过".format(proj_name(target)), flush=True)
            shelved.add(target)
            continue
        if res.get("error"):
            append_event(target, "这一步出错", "fac pump --step 没跑成：{}。这个项目这轮先不试，别的项目照派；修好它再看".format(res["error"]))
            print("这一步出错：{}（{}），记了事件，本轮先跳过这个项目".format(proj_name(target), res["error"][:120]), flush=True)
            shelved.add(target)
            continue
        info[target].update(res)
        if paused or res.get("stop"):
            shelved.add(target)   # 暂停只收结果（--max 0 一件不派）；项目本轮停试
            continue
        n = len(res.get("launched") or [])
        again = [j for j in res.get("launched") or [] if (target, j) in seen]
        seen.update((target, j) for j in res.get("launched") or [])
        taken[target] = taken.get(target, 0) + n
        if again:   # 同一轮里又派了同一件：它一起来就退，再派还是这样。这个项目本轮先放下，别把别的项目一起拖住
            append_event(target, "一件活反复起", "{} 这一轮派出去又马上退回来。别的项目先走，下一轮再试；看 .factory/pump/{}.log 为什么起不住".format("、".join(again), again[0]))
            print("一件活反复起：{} 的 {}，这个项目本轮先放下".format(proj_name(target), "、".join(again)), flush=True)
        if again or taken[target] >= PROJ_MAX:
            shelved.add(target)
        launched_total += n
        if n:
            info[target]["last"] = time.time()
            if boosted:
                consumed.add(target)   # 提到最前的派出一件，回到正常次序
        else:
            shelved.add(target)   # 派不出去的本轮不再试
    return launched_total, steps


def lock_dispatch():
    """全机一把锁：只有一个调度室。锁随进程退出自动释放。"""
    d = dispatch_dir()
    try:
        os.makedirs(d, exist_ok=True)
        path = os.path.join(d, "lock")
        fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    except OSError as e:
        raise StateDirError(_state_dir_message(d, e))
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None
    return fd


WATCHED_FILES = ("dispatch.py", "placing.py", "places.py", "pump.py", "enginefault.py", "quota.py", "wakes.py", "flow.py", "pump_rework.py", "health_score.py", "start.py", "forms.py", "fac", "patrol.py", "issue_report.py", "adopt.py")   # 换版本盯这几个的修改时间


def self_sig():
    """换版本签名：SKILL.md 的版本行 + scripts 下调度室这一半和泵那一半、放置、场所、fac 的修改时间。
    fac update 换新版时至少一个变（只盯 dispatch.py 自己的话，新版没动它就换不了旧的 placing.py）。"""
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    parts = []
    try:
        with open(os.path.join(root, "SKILL.md"), encoding="utf-8") as f:
            for line in f:
                if line.startswith(">"):
                    parts.append("ver:" + line.strip())
                    break
    except OSError:
        pass
    for name in WATCHED_FILES:
        try:
            st = os.stat(os.path.join(root, "scripts", name))
            parts.append("{}:{}:{}".format(name, st.st_mtime_ns, st.st_size))
        except OSError:
            parts.append(name + ":-")
    return "|".join(parts)


def cmd_run(service=False):
    lock_fd = lock_dispatch()
    if lock_fd is None:
        print("已有调度室在跑：{}".format(os.path.join(dispatch_dir(), "lock")))
        return 2
    clear_off()
    info = {}
    selfsig = self_sig()
    verbose = bool(os.environ.get("FAC_DISPATCH_VERBOSE"))
    round_s = float(os.environ.get("FAC_DISPATCH_ROUND_S", ROUND_S))
    poll = float(os.environ.get("FAC_DISPATCH_POLL", POLL_S))
    write_alive()
    print("调度室在跑：pid {}，登记在 {}（off 停掉；在跑的活不受影响）".format(os.getpid(), projects_path()), flush=True)
    existing = [r for r in read_projects() if os.path.isdir(r)]
    if adopt is not None:
        try:
            adopt.notify_projects_on_upgrade(existing)
        except Exception as e:   # 叫醒失败只记一行，绝不阻断调度室启动
            print("升级叫醒跳过：{}".format(str(e)[:200]), file=sys.stderr, flush=True)
    try:
        while True:
            roots = read_projects()
            existing = [r for r in roots if os.path.isdir(r)]
            if len(existing) != len(roots):
                write_projects(existing)   # 目录没了自动划掉
            weights = read_shares()
            paused = pause_reason()
            try:
                quota.probe_expired_cooldowns()
            except Exception:
                pass
            launched, steps = one_round(existing, weights, info, paused, verbose)
            append_running_sample()
            write_alive()
            metrics_tick(existing, info)
            patrol_tick(existing, info)
            if verbose or launched:
                print("一轮完：{} 步，派 {} 件{}".format(steps, launched, "（暂停中，只收结果）" if paused else ""), flush=True)
            if self_sig() != selfsig:
                if service:   # 认单元启动命令带的 --service。不认 INVOCATION_ID：从别的 systemd 服务里开的终端（云主机、CI 常这样）也带着它，前台跑的会谎称有人拉起
                    print("调度室的文件变了（多半是 fac update 换了新版），这一轮完退出；systemd 会拉起新的", flush=True)
                else:
                    print("调度室的文件变了（多半是 fac update 换了新版），这一轮完退出。前台跑的不会自己起来：重新起一次（fac dispatch run，或 fac dispatch on 装常驻）", flush=True)
                return 0
            sig = signature(existing)
            end = time.time() + round_s
            while time.time() < end:
                time.sleep(min(poll, max(0.05, end - time.time())))
                recover_due_held(existing, None, verbose)
                if signature(existing) != sig:
                    time.sleep(0.2)   # 一连串写入时等它安静一下再进下一轮
                    break
    finally:
        try:
            os.unlink(alive_path())
        except OSError:
            pass


def project_summary(root, weights):
    name = proj_name(root)
    q = queue_entries(root)
    running = {x.get("job") for x in active_project_leases(name)} | inflight_jobs(root)
    now = time.time()
    longest = max((now - mt for _n, mt in q), default=None)
    unread, oldest = events_unread(root)
    return {"name": name, "root": root, "queued": len(q), "running": len(running),
            "longest": longest, "weight": weight_of(weights, root), "unread": unread, "oldest_unread": oldest}


def held(root):
    """队列里停着的、排着的各在等什么。停着的：被拦下，任务书没改就一直不派。排着的：泵上一步试放时没放下的原因。
    只数“排队 1、等了 39 分钟”的话，看着像没机器或卡死了。"""
    st = {}
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as fh:
            st = json.load(fh)
    except (OSError, ValueError):
        pass
    sus, wai, fl = [x if isinstance(x, dict) else {} for x in ((st.get(k) if isinstance(st, dict) else {}) for k in ("suspended", "waiting", "inflight"))]
    swn = st.get("switch_note") if isinstance(st, dict) else {}
    if not isinstance(swn, dict):
        swn = {}

    def clean(s):
        s = " ".join(placing.safe_text(s).split())   # 控制字符（工人报告里抄来的）不进终端：和别处同一个函数
        return s if len(s) <= 160 else s[:160] + "…"
    out = []
    try:   # 等额度的：fac run 自己在等恢复，占着名字没在干。不说的话看着像跑了几个小时、卡死了
        names = sorted(os.listdir(os.path.join(root, "_tmp", "factory", "quota-wait")))
    except OSError:
        names = []
    for name in names:
        try:
            with open(os.path.join(root, "_tmp", "factory", "quota-wait", name), encoding="utf-8") as fh:
                f = fh.read().rstrip("\n").split("\t")
            at = fmt_cooldown(int(f[0]), cooldown_reason(f[2]) or "额度用完", now=time.time())
            if not placing.quota_row_alive(f):
                out.append("  等额度的 {} 没人等了（{} 到 {} 恢复，等的进程不在）：重派一次，进度在工作树里".format(clean(f[3]), clean(f[2]), at))
                continue
            out.append("  等额度：{}，{} 额度用完，到 {} 自动接着跑".format(clean(f[3]), clean(f[2]), at))
        except (OSError, ValueError, IndexError, OverflowError):   # 写坏的一行跳过，不拖垮整张状态
            continue
    now = time.time()
    for n, x in sorted(swn.items()):
        note = x.get("note") if isinstance(x, dict) else str(x)
        try:
            ts = float(x.get("t", now) if isinstance(x, dict) else now)
        except (TypeError, ValueError):
            ts = now
        if note and now - ts < 86400:
            out.append("  换工人：{}，{}".format(clean(n), clean(note)))
    def block_reasons(n):
        """队列里这一件按同一处（quota.engine_block_line）逐家说清为什么派不了；能派或读不出返回空。"""
        try:
            brief = os.path.join(root, ".factory", "queue", n, "brief.md")
            meta = quota._brief_meta(brief)
            role = meta.get("role") or ""
            if not role:
                return ""
            stt = st if isinstance(st, dict) else {}
            authors = quota.authors_for_job(root, role, job=n, brief=brief, st=stt)
            exfams = sorted(set((stt.get("engine_bad") or {}).get(n) or {}))
            ur = quota.unavailable_reasons(root, role=role, typ=meta.get("type", ""),
                                           priority=bool(meta.get("priority")), job_thing=quota._thing_of(n),
                                           authors=authors, exclude_fams=exfams)
            if ur["items"] and all(x["kind"] in quota.QUOTA_STALL_KINDS for x in ur["items"]):
                return "等额度恢复：{}".format("；".join(ur["lines"]))
            if ur["lines"]:
                return "；".join(ur["lines"])
        except Exception:
            pass
        return ""

    for n, _mt in queue_entries(root):
        if isinstance(sus.get(n), dict):
            out.append("  停着：{}，{}".format(clean(n), clean(sus[n].get("reason") or "没写原因")))
        elif wai.get(n) and "旧的一轮不等了" in str(wai[n]):
            out.append("  排着：{}，{}".format(clean(n), clean(wai[n])))   # 等额度那轮被改过的任务书顶了：登记已删、旧进程在退，别再按“没人等”说
        elif wai.get(n) and n not in fl:
            why = str(wai[n])
            if why.startswith("等依赖 "):   # 依赖的活在跑就说在跑：是在等人交活，不是没机器
                why = "等 " + "、".join(d + ("（在跑）" if d in fl else "") for d in why[4:].split("、")) + " 先做完"
            elif why == "没有可选的工人":
                why = block_reasons(n) or why
            out.append("  排着：{}，{}".format(clean(n), clean(why)))
        elif n not in fl and not isinstance(sus.get(n), dict):
            why = block_reasons(n)
            if why:
                out.append("  排着：{}，{}".format(clean(n), clean(why)))
    return out


_METRICS_SAID = False


def metrics_tick(roots, info):
    """监控采样（metrics.py：每 5 分钟采一次、每小时写一行，FAC_METRICS=off 关）。到点才真采；那边自己兜住所有错，不拖循环。"""
    global _METRICS_SAID
    try:
        import metrics
        metrics.tick(roots, info)
    except Exception as e:   # 连 import 都不成：说一次，别每轮刷一屏
        if not _METRICS_SAID:
            _METRICS_SAID = True
            print("监控采样起不来：{}".format(str(e)[:200]), file=sys.stderr, flush=True)


_PATROL_LAST = {"home": None, "ts": None}
_PATROL_WARNED = {"home": None}


def patrol_tick(roots, info, now=None):
    """同进程按 FAC_PATROL_INTERVAL_S 节流跑一轮巡检（FAC_PATROL=off 关）。任何异常只警告一次，绝不拖垮派活。"""
    home = fac_home()
    try:
        import patrol
    except ImportError:
        return None
    except Exception as e:
        if _PATROL_WARNED.get("home") != home:
            _PATROL_WARNED["home"] = home
            print("巡检模块起不来（不影响派活）：{}".format(str(e)[:200]), file=sys.stderr, flush=True)
        return None
    try:
        if not patrol.patrol_enabled(home):
            return None
    except Exception:
        return None
    now = float(time.time() if now is None else now)
    if _PATROL_LAST.get("home") != home:
        _PATROL_LAST.update({"home": home, "ts": None})
        _PATROL_WARNED["home"] = None
    try:
        interval = float(patrol.interval_s(home))
    except Exception:
        interval = 300.0
    last = _PATROL_LAST.get("ts")
    if last is not None and interval > 0 and now - last < interval:
        return None
    _PATROL_LAST["ts"] = now
    try:
        return patrol.run_cycle(roots=roots, fix=True, notify=True)
    except Exception as e:
        if _PATROL_WARNED.get("home") != home:
            _PATROL_WARNED["home"] = home
            print("巡检出错（不影响派活）：{}".format(str(e)[:200]), file=sys.stderr, flush=True)
        return None


def width_info(root, queued=0, running=0, unread=0, full=False):
    """读 state.json 的 width：返给 status 展示的 dict（limit/why/kind/message/quality），没这个键、写坏了都不吭声（None）。
    队列空且只是在降宽、不是真被刹车拦住时，不再误报「不放新活：宽度 0」；suspended 已清空、无在跑、无未读叫醒时，
    缓存里过期的「等主控处理」旧快照也不展示。quality_why（质量提醒，不限宽）单独保留，和真刹车分开。"""
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as fh:
            st = json.load(fh)
    except (OSError, ValueError, AttributeError):
        return None
    if not isinstance(st, dict):
        return None
    w = st.get("width")
    if not isinstance(w, dict):
        return None
    why = "".join(c if c.isprintable() else " " for c in str(w.get("why") or "")).strip()
    qwhy = "".join(c if c.isprintable() else " " for c in str(w.get("quality_why") or "")).strip()
    if not why and not qwhy:
        return None
    lim = w.get("limit")
    sus = st.get("suspended")
    susp_empty = not sus
    qshow = None
    if qwhy:
        qshow = "质量提醒：" + (qwhy if full else cli_ui.trunc(qwhy, 160))
    info = None
    if why:
        if not (queued == 0 and running == 0 and unread == 0 and susp_empty and "等主控处理" in why):
            why_show = why if full else cli_ui.trunc(why, 160)
            lim_show = lim if isinstance(lim, int) else "?"
            if queued == 0 and "等主控处理" not in why and lim == 0:
                m = re.search(r"宽度降到\s*(\d+)", why)
                if m and ("验收" in why or "一次过" in why or "不到 3" in why):
                    info = {"limit": lim, "why": why, "kind": "cap",
                            "message": "宽度上限降到 {}（验收一次过偏低）".format(m.group(1))}
                elif "验收" in why or "一次过" in why or "不到 3" in why:
                    info = {"limit": lim, "why": why, "kind": "cap",
                            "message": "宽度上限降到 2（验收一次过偏低）"}
            if info is None and not (queued == 0 and "等主控处理" not in why and lim == 0):
                kind = "brake" if lim == 0 or "等主控处理" in why else "cap"
                info = {"limit": lim, "why": why, "kind": kind,
                        "message": "不放新活：宽度 {}，{}".format(lim_show, why_show)}
    if info is None:
        if not qshow:
            return None
        info = {"limit": lim, "why": why, "kind": "quality", "message": ""}
    if qshow:
        info["quality"] = qshow
    return info


def width_why(root, queued=None, running=None, unread=None, full=False):
    """兼容旧调用：返回带两格缩进的行；宽窄判断和新 status 用同一份 width_info。
    没给队列/在跑/未读数时按项目此刻状态算（和 cmd_status 的 project_summary 同一处）。"""
    if queued is None or running is None or unread is None:
        try:
            s = project_summary(root, read_shares())
            if queued is None:
                queued = s["queued"]
            if running is None:
                running = s["running"]
            if unread is None:
                unread = s["unread"]
        except Exception:
            queued = 0 if queued is None else queued
            running = 0 if running is None else running
            unread = 0 if unread is None else unread
    info = width_info(root, queued, running, unread, full)
    if not info:
        return []
    out = []
    if info.get("message"):
        out.append("  " + info["message"])
    if info.get("quality"):
        out.append("  " + info["quality"])
    return out

UNREAPED_S = 300   # 工人的退出码写下这么久、泵还记着它在跑：收尾漏了


def unreaped(root, now):
    """干完了却没收的活：(活名, 干完多久)。只看泵状态里在跑的几件和它们这一轮的 worker-rc、rc 文件。"""
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as fh:
            fl = json.load(fh).get("inflight") or {}
    except (OSError, ValueError, AttributeError):
        return []
    out = []
    for n, info in sorted(fl.items()):
        try:
            if placing.quota_waiting(root, n, info.get("engine", "")):
                continue   # 在等额度恢复，不是没人收
            mt = placing.worker_done_at(os.path.join(root, "_tmp", "factory", n, "out-" + str(info.get("engine", ""))), info.get("started", 0))
            if mt and now - mt > UNREAPED_S:
                out.append((n, now - mt))
        except (OSError, TypeError, ValueError, AttributeError):
            continue
    return out


def engine_names():
    names = {x for x in (os.environ.get("FAC_ENGINES") or "").replace(",", " ").split() if x and x.lower() != "none"}   # none 是全关哨兵词，不是引擎名
    here = os.path.dirname(os.path.abspath(__file__))
    for d in (os.path.join(fac_home(), "engines"), os.path.join(here, "engines")):
        try:
            for n in os.listdir(d):
                if n.endswith((".sh", ".py", ".md")):
                    continue
                p = os.path.join(d, n)
                if os.path.isfile(p) and os.access(p, os.X_OK):
                    names.add(n)
        except OSError:
            pass
    return names


def today_engine_counts(extra_root=""):
    """今天（按 UTC 或本机日期）各个工人接了几件：各登记项目派工账 tally.jsonl 里今天的派工行。"""
    todays = {time.strftime("%Y-%m-%d", time.gmtime()), time.strftime("%Y-%m-%d")}
    counts = {}
    roots = [r for r in read_projects() if os.path.isdir(r)]
    if extra_root and os.path.isdir(extra_root) and extra_root not in roots:
        roots.append(extra_root)
    for r in roots:
        p = os.path.join(r, "_tmp", "factory", "tally.jsonl")
        try:
            with open(p, encoding="utf-8") as f:
                for line in f:
                    try:
                        row = json.loads(line)
                    except ValueError:
                        continue
                    if not isinstance(row, dict) or row.get("stall_min") is not None:
                        continue
                    eng = row.get("engine") or ""
                    if not eng or str(row.get("t", ""))[:10] not in todays:
                        continue
                    counts[eng] = counts.get(eng, 0) + 1
        except OSError:
            pass
    return counts


def say(text):
    print(placing.safe_text(str(text)))   # 给人看的行：控制字符 / 转义序列不进终端


def check_lines(root, full=False):
    """检查走到哪了，一件事一行：“改完 → 审查过 → 验收在跑 → CI 绿”。读泵的检查表（.factory/pump/state.json 的 checks，pump.py 的 plan_checks 排的）。"""
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        return []
    if not isinstance(st, dict):
        return []   # 写坏成列表、字符串这类：状态行不多打，也不崩
    landed = set()
    try:
        with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), encoding="utf-8") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) >= 3:
                    landed.add(parts[2])
    except OSError:
        pass
    infl = st.get("inflight") if isinstance(st.get("inflight"), dict) else {}
    checks = st.get("checks") if isinstance(st.get("checks"), dict) else {}
    out = []
    for thing, plan in sorted(checks.items()):
        steps = plan.get("steps") if isinstance(plan, dict) else None
        if not steps or ({thing, "factory-" + thing, "factory/" + thing} & landed):
            continue
        if not full and isinstance(plan, dict) and plan.get("said"):
            step_busy = any(isinstance(x, dict) and x.get("job") in infl for x in steps.values())
            if not step_busy and not os.path.isdir(os.path.join(root, "_tmp", "wt-" + thing)):
                continue
        words = []
        for step in ("审查", "验收", "走查", "CI"):
            x = steps.get(step)
            if not isinstance(x, dict):
                continue
            s = x.get("status")
            if step == "CI" and s in ("PASS", "FAIL"):
                words.append("CI 绿" if s == "PASS" else "CI 红")
                continue
            words.append(step + {"PASS": "过", "FAIL": "没过", "BLOCKED": "卡住", "SKIP": "跳过", "STOPPED": "没开工"}.get(
                s, "在跑" if x.get("job") in infl else "排队"))
        bad = [x for x in steps.values() if isinstance(x, dict) and x.get("status") in ("FAIL", "BLOCKED")]
        end = (" → 要返工（草稿在 _tmp/factory/{}/）".format(thing) if bad else " → 可以合了（fac land）") if plan.get("said") else ""
        out.append("  {}：改完 → {}{}".format(thing, " → ".join(words), end))
    return out




def cmd_status(root="", args=None):
    try:
        import hook   # scripts/hook.py：监听判活和无人接听告警（按需进口，旧版脚本副本没有它也不影响其它命令）
    except Exception:
        hook = None
    full = False
    as_json = False
    for a in (args or []):
        if a in ("--full", "--verbose"):
            full = True
        elif a == "--json":
            as_json = True
        else:
            print("不认识的参数：{}。用法：fac dispatch status [--full|--verbose] [--json]".format(a), file=sys.stderr)
            return 2
    patrol_mod = None
    patrol_doc = {}
    try:
        import patrol as patrol_mod
        got = patrol_mod.read_alerts()
        if isinstance(got, dict):
            patrol_doc = got
    except Exception:
        patrol_mod = None
        patrol_doc = {}
    patrol_all = patrol_doc.get("alerts") if isinstance(patrol_doc.get("alerts"), list) else []
    patrol_high = [a for a in patrol_all if isinstance(a, dict) and a.get("level") == "high"]
    try:
        patrol_pending = int(patrol_doc.get("pending_issues") or 0)
    except (TypeError, ValueError):
        patrol_pending = 0
    patrol_summary = ""
    if patrol_high or patrol_pending > 0:
        bits = []
        if patrol_high:
            shown = []
            for a in patrol_high[:3]:
                shown.append("{} {}".format(a.get("project") or "全机", a.get("title") or a.get("kind") or "告警"))
            bits.append("高优 {} 条：{}".format(len(patrol_high), "；".join(shown)))
        if patrol_pending > 0:
            bits.append("待处理工厂问题 {} 条".format(patrol_pending))
        patrol_summary = placing.safe_text("【巡检】" + "，".join(bits), False)
    weights = read_shares()
    roots = [r for r in read_projects() if os.path.isdir(r)]
    if root and os.path.isdir(root):
        rr = os.path.realpath(root)
        if rr not in [os.path.realpath(r) for r in roots] and (
                os.path.isdir(os.path.join(root, ".factory", "queue")) or os.path.isdir(os.path.join(root, ".factory", "pump"))):
            roots.append(root)   # 当前项目还没 join 也把它排着的活和原因显出来
    alive = dispatch_alive()
    paused = pause_reason()
    projects = []
    for r in roots:
        s = project_summary(r, weights)
        w = width_info(r, s["queued"], s["running"], s["unread"], full=full)
        unatt = bool(hook is not None and hook.unattended(r))
        projects.append({"summary": s, "held": held(r), "width": w, "unattended": unatt})
    rows = enginefault.status_rows()
    counts = today_engine_counts(root)
    names = sorted(set(engine_names()) | set(counts))
    if as_json:
        obj = {
            "alive": ({"pid": alive[0], "last": alive[1], "age": round(time.time() - alive[1], 1)}
                      if alive else None),
            "paused": paused,
            "full": full,
            "projects": [
                {"name": p["summary"]["name"], "root": p["summary"]["root"],
                 "running": p["summary"]["running"], "queued": p["summary"]["queued"],
                 "longest": p["summary"]["longest"], "weight": p["summary"]["weight"],
                 "unread": p["summary"]["unread"], "held": p["held"], "width": p["width"],
                 "unattended": p.get("unattended", False)}
                for p in projects
            ],
            "engine_faults": rows,
            "today_engines": dict((n, counts.get(n, 0)) for n in names),
            "today_engine_names": names,
            "patrol": {
                "alerts": patrol_all,
                "high": len(patrol_high),
                "pending_issues": patrol_pending,
                "summary": patrol_summary,
            },
        }
        print(json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True))
        return 0
    if patrol_summary:
        say(patrol_summary)
    if alive:
        say("调度室在跑：pid {}，最后一轮 {} 前".format(alive[0], fmt_dur(time.time() - alive[1])))
    elif roots:
        say("调度室没在跑（在册 {} 个项目）：fac dispatch on 常驻，或前台 fac dispatch run".format(len(roots)))
    else:
        say("调度室没在跑，也没有在册的项目：项目里跑 fac dispatch join 登记")
    if paused:
        pshow = paused if full else cli_ui.trunc(paused, 120)
        say("暂停派新活中：{}".format(pshow))
    if projects:
        headers = ["项目", "在跑", "排队", "权重", "最久等待", "没读叫醒"]
        trows = []
        for p in projects:
            s2 = p["summary"]
            longest = fmt_dur(s2["longest"]) if s2["longest"] is not None else "-"
            trows.append([placing.safe_text(s2["name"]), str(s2["running"]), str(s2["queued"]),
                          "{:g}".format(s2["weight"]), longest, str(s2["unread"])])
        print(cli_ui.table(headers, trows, 100))
        for p in projects:
            for x in p["held"]:
                say(x)
            if p["width"]:
                if p["width"].get("message"):
                    say("  " + p["width"]["message"])
                if p["width"].get("quality"):
                    say("  " + p["width"]["quality"])
            if p.get("unattended"):
                say("无人接听：有在跑/排队或未读叫醒，但没挂 fac pump 监听")
            for x in check_lines(p["summary"]["root"], full=full):   # 检查走到哪：改完 → 审查过 → 验收在跑 → CI 绿
                say(x)
    for x in held_status_lines():
        say(x)
    try:
        recent = quota.recent_recovered()
    except Exception:
        recent = []
    if recent:
        say("刚自动复工：{}".format("、".join(recent)))
    if rows:
        say("工人故障冷却：{}".format("；".join(rows)))
    if names:
        say("今天各家接的件数：{}".format("，".join("{} {} 件".format(n, counts.get(n, 0)) for n in names)))
        for n in names:
            say("{}：{}".format(n, quota.report_line(n)))
    else:
        say("今天各家接的件数：还没有")
    return 0


def cmd_health(args=None):
    """fac health 的那几行：有【要处理】的退出 1。不带参数；未知参数退 2 并提示合法用法。"""
    for a in (args or []):
        print("不认识的参数：{}。用法：fac dispatch health（不带参数）".format(a), file=sys.stderr)
        return 2
    weights = read_shares()
    roots = [r for r in read_projects() if os.path.isdir(r)]
    if not roots and not os.path.exists(alive_path()):
        return 0
    rc = 0
    if roots and not dispatch_alive():
        say("【要处理】在册 {} 个项目但调度室没在跑（或最后一轮超过 5 分钟没动）：fac dispatch on 常驻，或前台 fac dispatch run".format(len(roots)))
        rc = 1
    now = time.time()
    for r in roots:
        s = project_summary(r, weights)
        longest = "，最久等了 {}".format(fmt_dur(s["longest"])) if s["longest"] is not None else ""
        say("调度·{}：在跑 {}，排队 {}{}，权重 {:g}".format(s["name"], s["running"], s["queued"], longest, s["weight"]))
        for x in held(r):
            say(x)
        for n, secs in unreaped(r, now):
            say("【要处理】{} 的 {} 干完 {} 了还没人收，主会话不知道：看 .factory/pump/{}.log，报给工厂维护的人".format(s["name"], n, fmt_dur(secs), n))
            rc = 1
        if s["oldest_unread"] is not None and now - s["oldest_unread"] > EVENTS_OLD_S:
            say("【要处理】{} 有没读的叫醒，最老的 {} 了：到这个项目里跑 fac pump 看".format(s["name"], fmt_dur(now - s["oldest_unread"])))
            rc = 1
    for x in held_status_lines(now):
        say(x)
    return rc


def factory_mismatch(root):
    """主检出的 .factory 和 FAC_BASE 主线对不上时 fac 说的话（bash fac sync：和派作者的那道闸、fac health 同一处判断）。
    一致、或者问不到（不是 git 仓库、fac 起不来、超时）返回空，不碍着 join。"""
    try:
        p = subprocess.run(["bash", fac_path(), "sync"], cwd=root, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=40)
    except (OSError, subprocess.TimeoutExpired, ValueError):
        return ""
    return (p.stdout or "").strip() if p.returncode == 0 else ""


def join_say(root):
    """登记时先把派作者要过的“项目配置”一致检查跑一遍：对不上当场说清（别等第一件作者活被拦下、在队列里停着才发现），
    join 本身照样成功；一致时什么都不多说。退出码照旧是 0。"""
    said = factory_mismatch(root)
    if said:
        print("【要处理】这个项目的作者活会被“项目配置”闸拦下，队列里排着也派不出去：")
        for line in said.splitlines():
            print("  " + line)
    return 0


def cmd_join(root):
    if not root:
        print("要在项目里跑（git 仓库里）", file=sys.stderr)
        return 2
    root = os.path.realpath(root)
    roots = read_projects()
    existing = [r for r in roots if os.path.isdir(r)]
    if len(existing) != len(roots):
        write_projects(existing)
    if root in existing:
        print("已在册：{}".format(root))
        return join_say(root)
    name = proj_name(root)
    for r in existing:
        if proj_name(r) == name:
            print("登记不上：{} 和在册的 {} 目录同名。占用账按目录名记项目，同名的分不出谁占的，调度会乱。改一个项目的目录名，或先 fac dispatch leave 另一个".format(root, r), file=sys.stderr)
            return 2
    write_projects(existing + [root])
    print("已登记：{}。{}".format(root, "调度室在跑就会往里派活" if dispatch_alive() else "调度室没在跑：fac dispatch on 常驻，或前台 fac dispatch run"))
    return join_say(root)


def cmd_leave(root):
    if not root:
        print("要在项目里跑（git 仓库里）", file=sys.stderr)
        return 2
    root = os.path.realpath(root)
    roots = read_projects()
    write_projects([r for r in roots if r != root])
    print("已退出：{}（在跑的活不受影响；这个项目的泵回到老样子）".format(root))
    return 0


def cmd_share(args):
    if len(args) != 2:
        print("用法：fac dispatch share <项目> <权重>。权重没写的是 1；调度室按 在用核数/权重 排，小的先派一件", file=sys.stderr)
        return 2
    name, raw = args
    try:
        w = float(raw)
    except ValueError:
        print("权重是个数：{} 认不出".format(raw), file=sys.stderr)
        return 2
    if not (0 < w <= 1000):
        print("权重要大于 0、不超过 1000：{}".format(raw), file=sys.stderr)
        return 2
    # 路径形态：把整条路径归一成已登记项目的项目名，避免写进 shares 后 weight_of() 按项目名查不到、静默失效
    is_path = ("/" in name or os.sep in name or name in (".", "..") or name.startswith("~"))
    if is_path:
        target = os.path.realpath(os.path.expanduser(name))
        registered = read_projects()
        matched = None
        for r in registered:
            try:
                if os.path.realpath(r) == target:
                    matched = r
                    break
            except (OSError, ValueError):
                continue
        if matched is None and os.path.isdir(target):
            try:
                p = subprocess.run(["git", "-C", target, "rev-parse", "--show-toplevel"],
                                   capture_output=True, text=True, timeout=10)
                if p.returncode == 0 and p.stdout.strip():
                    toplevel = os.path.realpath(p.stdout.strip())
                    for r in registered:
                        try:
                            if os.path.realpath(r) == toplevel:
                                matched = r
                                break
                        except (OSError, ValueError):
                            continue
            except (OSError, subprocess.TimeoutExpired):
                matched = None
        if matched is None:
            print("这个路径尚未登记到调度室：{}。先 fac dispatch join 登记，或传已登记的项目名。".format(name), file=sys.stderr)
            return 2
        key = proj_name(matched)
        shares = read_shares()
        shares[key] = w
        atomic_write(shares_path(), "".join("{} {:g}\n".format(k, v) for k, v in sorted(shares.items())))
        print("记下了：{} 权重 {:g}（由路径 {} 解析；没写的是 1）".format(key, w, name))
        return 0
    shares = read_shares()
    shares[name] = w
    atomic_write(shares_path(), "".join("{} {:g}\n".format(k, v) for k, v in sorted(shares.items())))
    print("记下了：{} 权重 {:g}（没写的是 1）".format(name, w))
    return 0


def systemctl_user_ok():
    """systemd 用户总线通不通（show-environment 成不成）。用户管理器 degraded（有单元失败过）也算通：
    is-system-running 那种判法按手册退 1，会把 degraded 错当成没有会话。"""
    try:
        p = subprocess.run(["systemctl", "--user", "show-environment"], capture_output=True, text=True, timeout=10)
        return p.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def linger_on():
    try:
        user = os.environ.get("USER") or getpass.getuser()
    except Exception:
        user = ""
    if not user:
        return False
    try:
        p = subprocess.run(["loginctl", "show-user", user, "--property=Linger"], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return False
    for line in p.stdout.splitlines():
        line = line.strip()
        if line.startswith("Linger="):
            return line == "Linger=yes"
    return False


def unit_path():
    return os.path.join(xdg_config(), "systemd", "user", "factory-dispatch.service")


UNIT_ENV_KEYS = ("PATH", "XDG_RUNTIME_DIR",
                 "http_proxy", "https_proxy", "all_proxy", "no_proxy",
                 "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY")


def systemd_escape(v):
    return v.replace("\\", "\\\\").replace('"', '\\"').replace("%", "%%")


def env_for_unit(k, v):
    """这个变量能不能写进单元文件：名字带令牌/密钥类字眼的不写；代理地址带口令（://…@）的不写——单元文件可能被别的用户读到。"""
    if not v:
        return False
    ku = k.upper()
    if any(t in ku for t in ("TOKEN", "KEY", "SECRET", "PASS", "CRED")):
        return False
    if "://" in v and "@" in v.split("://", 1)[1].split("/")[0]:
        return False
    return True


def write_unit():
    """写用户服务单元。Restart=always 常驻；KillMode=process：重启调度室只停它自己，不杀在跑的活（活用 systemd-run --scope 起时本来就不在它的组里）。
    Environment 只写当时的 PATH、代理变量、XDG_RUNTIME_DIR——令牌、密钥类变量、带口令的代理一律不进单元文件；单元文件 0600 只自己可读。
    返回没写进去的变量名清单（cmd_on 说给用户）。"""
    python3 = shutil.which("python3") or "/usr/bin/python3"
    env_parts = []
    skipped = []
    for k in UNIT_ENV_KEYS:
        v = os.environ.get(k)
        if not v:
            continue
        if env_for_unit(k, v):
            env_parts.append('"%s=%s"' % (k, systemd_escape(v)))
        else:
            skipped.append(k)
    text = """[Unit]
Description=agent-factory 调度室（全厂一个常驻调度）
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart={} {} --service run
Restart=always
RestartSec=3
KillMode=process
Environment={}

[Install]
WantedBy=default.target
""".format(python3, os.path.abspath(__file__), " ".join(env_parts))
    path = unit_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "{}.{}.{}.tmp".format(path, os.getpid(), time.time_ns())
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    os.chmod(path, 0o600)
    return skipped


def cmd_on():
    if not systemctl_user_ok():
        print("这台机器没有 systemd 用户会话，装不了常驻服务。用自己的常驻方式跑前台：fac dispatch run")
        return 1
    if not linger_on():
        user = os.environ.get("USER") or ""
        print("没开 linger：登出后用户服务会被停，调度室常驻不了。开：loginctl enable-linger {}；或者用前台方式跑 fac dispatch run".format(user))
        return 1
    alive = dispatch_alive()
    if alive:   # 前台那个攥着锁，服务起来就退、systemd 每 3 秒再拉一次：先说清，不装
        act = subprocess.run(["systemctl", "--user", "is-active", "factory-dispatch.service"], capture_output=True, text=True, timeout=30)
        if act.stdout.strip() != "active":
            print("已有前台的调度室在跑（pid {}）：先停掉它（在跑的活不受影响），再 fac dispatch on".format(alive[0]))
            return 1
    skipped = write_unit()
    if skipped:
        print("注意：{} 没写进单元文件（名字像密钥或代理地址带口令，落了别人可能读到）。调度室要用代理：口令写进 ~/.config/factory/config 由泵自己带，或改用不带口令的本地代理".format("、".join(skipped)))
    for argv in (["systemctl", "--user", "daemon-reload"],
                 ["systemctl", "--user", "enable", "--now", "factory-dispatch.service"]):
        p = subprocess.run(argv, capture_output=True, text=True, timeout=30)
        if p.returncode != 0:
            print("装上了单元但起服务没成：{}".format(" ".join((p.stderr or p.stdout or "").split())[:200]), file=sys.stderr)
            return 1
    clear_off()
    print("调度室已常驻：systemd 用户服务 factory-dispatch.service（重启只停调度室自己，在跑的活不受影响）。停掉：fac dispatch off")
    return 0


def cmd_off():
    did = False
    mark_off()
    if os.path.exists(unit_path()):
        bus = systemctl_user_ok()   # degraded 也算通；真不通才停不了服务本体
        if bus:
            subprocess.run(["systemctl", "--user", "disable", "--now", "factory-dispatch.service"], capture_output=True, text=True, timeout=30)
        try:
            os.unlink(unit_path())
        except OSError:
            pass
        if bus:
            subprocess.run(["systemctl", "--user", "daemon-reload"], capture_output=True, text=True, timeout=30)
        else:
            print("单元文件删了，但 systemd 用户总线不通，停不了服务本体：服务真在跑的话还会按 Restart=always 拉起调度室", file=sys.stderr)
        did = True
    alive = dispatch_alive()
    if alive:
        try:
            os.kill(alive[0], signal.SIGTERM)   # 前台跑的调度室自己退；在跑的活不受影响
        except OSError:
            pass
        did = True
        for _ in range(50):   # 核进程真退了：SIGTERM 后给它几秒收尾
            if not dispatch_alive():
                break
            time.sleep(0.1)
        if dispatch_alive():
            print("调度室进程 {} 还没退：再看一眼或 kill {}".format(alive[0], alive[0]), file=sys.stderr)
    if did:
        print("调度室停了：在跑的活不受影响，各项目的泵回到老样子（fac pump 自己派）")
    else:
        print("调度室没在跑，也没装服务")
    return 0


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="")
    ap.add_argument("--service", action="store_true")   # 只有 on 写的用户服务单元带它
    ap.add_argument("cmd", nargs="?", default="status")
    ap.add_argument("args", nargs="*")
    args, extra = ap.parse_known_args(argv)
    args.args = list(args.args) + list(extra)   # status 的 --full/--verbose/--json 跟在子命令后面，交 cmd_status 自己认
    root = os.path.abspath(args.root) if args.root else ""
    if args.service and args.cmd != "run":
        print("--service 只给 fac dispatch run 用（systemd 单元启动时带）。用法：fac dispatch {}".format(args.cmd), file=sys.stderr)
        return 2
    if args.cmd in ("run", "on", "off", "join", "leave") and args.args:
        print("fac dispatch {} 不带参数（多出来：{}）。用法：fac dispatch {}".format(args.cmd, " ".join(args.args), args.cmd), file=sys.stderr)
        return 2
    if args.cmd in ("status", ""):
        return cmd_status(root, args.args)
    if args.cmd == "health":
        return cmd_health(args.args)
    if args.cmd == "run":
        try:
            return cmd_run(args.service)
        except StateDirError as e:
            print(str(e), file=sys.stderr)
            return 2
        except OSError as e:
            print(_state_dir_message(dispatch_dir(), e), file=sys.stderr)
            return 2
    if args.cmd == "on":
        return cmd_on()
    if args.cmd == "off":
        return cmd_off()
    if args.cmd == "join":
        return cmd_join(root)
    if args.cmd == "leave":
        return cmd_leave(root)
    if args.cmd == "share":
        return cmd_share(args.args)
    if args.cmd == "report":
        # 效率基线（scripts/efficiency.py）：--eff 打头才认，天数、--json、--root 由它自己核，不合法也是退 2。别的写法照旧按小时出那份
        if args.args[:1] == ["--eff"]:
            import efficiency
            return efficiency.cmd_report_eff(args.args[1:], fallback_root=root)
        if len(args.args) > 1:
            print("fac dispatch report 只收一个参数：小时（多出来：{}）。效率基线要写 --eff 打头：fac dispatch report --eff [天数] [--json] [--root <项目根>]".format(" ".join(args.args[1:])), file=sys.stderr)
            return 2
        import metrics
        return metrics.cmd_report(args.args)
    print("不认识的 dispatch 子命令：{}。用法：fac dispatch [status] | report [小时] | report --eff [天数] [--json] [--root <项目根>] | on | off | run | join | leave | share <项目> <权重>".format(args.cmd), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
