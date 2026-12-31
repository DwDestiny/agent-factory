#!/usr/bin/env python3
"""全机单实例跨项目巡检与安全自愈引擎（PT1）。

Input:  <FAC_HOME>/dispatch/{projects,alive,pause}、<FAC_HOME>/leases/、cooldown/、engine-faults/、quota/、
        已登记项目的 .factory/queue、.factory/pump/state.json、_tmp/factory/{landed.tsv,last-sweep,blocked.tsv}；
        <FAC_HOME>/patrol/lock、notify-state.json
Output: <FAC_HOME>/patrol/{alerts.json,patrol.jsonl,notify-state.json}；对应项目 .factory/pump/events.jsonl 的“巡检阻塞”事件
Pos:    scripts/dispatch.py 主循环同进程按 FAC_PATROL_INTERVAL_S 调 run_cycle()；手动入口 fac patrol / scripts/patrol.py。
        单实例靠 patrol/lock 的 fcntl.flock(LOCK_EX|LOCK_NB)，绝不按项目派生子进程、线程或定时器。
"""
import argparse
import calendar
import contextlib
import errno
import fcntl
import hashlib
import json
import math
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
import traceback
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import placing  # noqa: E402
import enginefault  # noqa: E402
import quota  # noqa: E402
try:
    import wakes  # noqa: E402
except Exception:   # pragma: no cover
    wakes = None
try:
    import hook  # noqa: E402
except Exception:   # pragma: no cover
    hook = None

SCHEMA = 1
# 巡检自己写的 / 空闲收尾的提示不是阻塞：扫 stuck 和算 unattended 时都不算真实未读
_NON_BLOCKING_REASONS = frozenset({"巡检阻塞", "队列空了", "工厂已升级"})
__all__ = ["patrol_dir", "run_cycle", "read_alerts", "patrol_enabled", "interval_s", "config_value"]


def default_fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def _home(fac_home=None):
    return os.path.abspath(fac_home) if fac_home else default_fac_home()


def patrol_dir(fac_home=None):
    return os.path.join(_home(fac_home), "patrol")


def _safe(value, keep_newlines=True):
    try:
        return placing.safe_text(value, keep_newlines=keep_newlines)
    except Exception:
        return str(value if value is not None else "")


def _clean(obj):
    if isinstance(obj, dict):
        return {_safe(str(k), False): _clean(v) for k, v in obj.items()}
    if isinstance(obj, (list, tuple)):
        return [_clean(v) for v in obj]
    if isinstance(obj, str):
        return _safe(obj)
    if isinstance(obj, float) and not math.isfinite(obj):
        return 0
    return obj


def _read_json(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            data = json.load(f)
        return data if isinstance(data, (dict, list)) else None
    except (OSError, ValueError):
        return None


def _atomic_write(path, text):
    d = os.path.dirname(path)
    if d:
        os.makedirs(d, exist_ok=True)
    tmp = "{}.{}.{}.tmp".format(path, os.getpid(), time.time_ns())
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


def _read_config(home):
    out = {}
    try:
        with open(os.path.join(home, "config"), encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, v = s.split("=", 1)
                out[k.strip()] = v.strip().strip("'\"")
    except OSError:
        pass
    return out


def config_value(key, default="", fac_home=None):
    env = os.environ.get(key)
    if env is not None and env.strip() != "":
        return env.strip()
    cfg = _read_config(_home(fac_home))
    return cfg.get(key, default)


def patrol_enabled(fac_home=None):
    v = str(config_value("FAC_PATROL", "on", fac_home) or "on").strip().lower()
    return v not in ("off", "0", "no", "false", "关")


def _cfg_float(key, default, fac_home=None, minimum=0.0):
    raw = config_value(key, "", fac_home)
    if str(raw).strip() == "":
        return float(default)
    try:
        v = float(str(raw).strip())
    except (TypeError, ValueError):
        return float(default)
    return v if math.isfinite(v) and v >= minimum else float(default)


def interval_s(fac_home=None):
    return _cfg_float("FAC_PATROL_INTERVAL_S", 300.0, fac_home, 0.0)


def _parse_ts(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        v = float(value)
        return v if math.isfinite(v) and v > 0 else None
    s = str(value or "").strip()
    if not s:
        return None
    try:
        v = float(s)
        return v if math.isfinite(v) and v > 0 else None
    except ValueError:
        pass
    for fmt in ("%Y-%m-%dT%H:%M:%SZ", "%Y-%m-%dT%H:%M:%S.%fZ",
                "%Y-%m-%dT%H:%M:%S+00:00", "%Y-%m-%dT%H:%M:%S.%f+00:00"):
        try:
            return float(calendar.timegm(time.strptime(s, fmt)))
        except (ValueError, TypeError, OverflowError):
            continue
    return None


def _queue_jobs(root):
    out = {}
    qd = os.path.join(root, ".factory", "queue")
    try:
        names = sorted(os.listdir(qd))
    except OSError:
        return out
    for name in names:
        brief = os.path.join(qd, name, "brief.md")
        try:
            if os.path.isfile(brief):
                out[name] = os.path.getmtime(brief)
        except OSError:
            pass
    return out


def _leases_dir(home):
    return os.path.join(home, "leases")


def _read_lease_files(home):
    out = []
    d = _leases_dir(home)
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return out
    for name in names:
        if name.startswith(".") or name == "queue" or name.endswith(".tmp"):
            continue
        p = os.path.join(d, name)
        if not os.path.isfile(p):
            continue
        row = placing.read_json_line(p)
        if isinstance(row, dict):
            row["file"] = p
            row["lease_name"] = name
            out.append(row)
    return out


def _under(p, root):
    return p == root or p.startswith(root.rstrip(os.sep) + os.sep)


@contextlib.contextmanager
def _lease_lock(home):
    d = _leases_dir(home)
    os.makedirs(d, exist_ok=True)
    fd = os.open(os.path.join(d, ".lock"), os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def _pid_dead(pid):
    if isinstance(pid, bool):
        return False
    try:
        pid = int(pid)
    except (TypeError, ValueError):
        return False
    if pid <= 0 or pid == os.getpid():
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return True
    except PermissionError:
        return False
    except OSError as e:
        return getattr(e, "errno", None) == errno.ESRCH
    return False


def _append_jsonl(path, row):
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a", encoding="utf-8") as f:
            f.write(json.dumps(_clean(row), ensure_ascii=False, sort_keys=True) + "\n")
    except OSError:
        pass


def _log_healed(home, cycle_id, now, rec):
    row = dict(rec)
    row.setdefault("ts", int(now))
    row.setdefault("cycle_id", cycle_id)
    _append_jsonl(os.path.join(patrol_dir(home), "patrol.jsonl"), row)


def _note_log(home, cycle_id, now, kind, detail, project=""):
    _append_jsonl(os.path.join(patrol_dir(home), "patrol.jsonl"), {
        "ts": int(now), "cycle_id": cycle_id, "kind": kind, "scope": "global",
        "project": project or "", "detail": detail})


def _notify_log(home, text):
    try:
        p = os.path.join(patrol_dir(home), "notify.log")
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "a", encoding="utf-8") as f:
            f.write("{} {}\n".format(int(time.time()), _safe(text, False)))
    except OSError:
        pass


def _state_path(home):
    return os.path.join(patrol_dir(home), "notify-state.json")


def _load_state(home):
    d = _read_json(_state_path(home))
    if not isinstance(d, dict):
        d = {}
    d["schema"] = 1
    for k in ("wakes", "notify", "notify_keys", "sweep_due"):
        if not isinstance(d.get(k), dict):
            d[k] = {}
    return d


def _save_state(home, state):
    try:
        _atomic_write(_state_path(home), json.dumps(_clean(state), ensure_ascii=False, sort_keys=True, indent=2) + "\n")
    except OSError:
        pass


def read_alerts(fac_home=None):
    d = _read_json(os.path.join(patrol_dir(fac_home), "alerts.json"))
    return d if isinstance(d, dict) else {}


def _pending_issues(home):
    try:
        import issue_report
    except Exception:
        issue_report = None
    if issue_report is not None and callable(getattr(issue_report, "summary", None)):
        try:
            s = issue_report.summary(home)
        except TypeError:
            try:
                s = issue_report.summary()
            except Exception:
                s = None
        except Exception:
            s = None
        if isinstance(s, dict):
            v = s.get("pending")
            if isinstance(v, list):
                return len(v)
            if isinstance(v, (int, float)) and not isinstance(v, bool):
                return max(0, int(v))
        elif isinstance(s, (int, float)) and not isinstance(s, bool):
            return max(0, int(s))
    n = 0
    d = os.path.join(patrol_dir(home), "issue-drafts")
    try:
        names = os.listdir(d)
    except OSError:
        return 0
    for name in names:
        if not name.endswith(".json"):
            continue
        row = _read_json(os.path.join(d, name))
        if isinstance(row, dict) and row.get("status") == "draft":
            n += 1
    return n


def _record_internal(home, now, exc_text, project=""):
    try:
        import issue_report
    except Exception:
        return
    rec = getattr(issue_report, "record_candidate", None)
    if not callable(rec):
        return
    payload = {"source": "patrol", "where": "scripts/patrol.py", "kind": "traceback",
               "traceback": _safe(exc_text), "project": project, "fac_home": home, "ts": int(now)}
    try:
        try:
            rec(payload)
        except TypeError:
            try:
                rec(traceback_text=_safe(exc_text), source="patrol", project=project,
                    path="scripts/patrol.py", now=now)
            except TypeError:
                rec(_safe(exc_text))
    except Exception:
        pass


def _registered_roots(home):
    out = []
    try:
        with open(os.path.join(home, "dispatch", "projects"), encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.strip()
                if s and not s.startswith("#") and os.path.isdir(s):
                    out.append(s)
    except OSError:
        pass
    return out


def _dispatch_state(home, now):
    ap = os.path.join(home, "dispatch", "alive")
    pp = os.path.join(home, "dispatch", "pause")
    paused = ""
    try:
        with open(pp, encoding="utf-8", errors="replace") as f:
            parts = f.read().split(None, 2)
        if parts and parts[0].lower() == "manual":
            paused = parts[2].strip() if len(parts) > 2 and parts[2].strip() else "暂停派新活"   # 跨连接持久暂停（dispatch.set_paused），不看写它的进程
        elif len(parts) >= 2:
            try:
                pid = int(parts[0])
            except ValueError:
                pid = 0
            if pid > 0 and placing.process_alive(pid, parts[1]):
                paused = parts[2].strip() if len(parts) > 2 else "暂停派新活"
    except OSError:
        pass
    info = {"alive": False, "pid": 0, "last": 0, "missing": not os.path.exists(ap), "paused": paused}
    if info["missing"]:
        return info
    try:
        with open(ap, encoding="utf-8", errors="replace") as f:
            parts = f.read().split()
        if len(parts) >= 3:
            pid = int(parts[0])
            last = float(parts[2])
            info["pid"] = pid
            info["last"] = last
            info["alive"] = bool(placing.process_alive(pid, parts[1]) and now - last <= 300.0)
    except (OSError, ValueError):
        pass
    return info


def _local_space():
    pin = {}
    raw = (os.environ.get("FAC_SELF_LOCAL") or "").strip()
    for part in raw.split():
        k, eq, v = part.partition("=")
        if eq and k in ("diskfree", "inodefree", "cpu"):
            try:
                pin[k] = float(v)
            except ValueError:
                pass
    st = None
    try:
        st = os.statvfs(os.path.expanduser("~"))
    except OSError:
        st = None
    if "diskfree" in pin:
        disk = pin["diskfree"]
    elif st is not None:
        disk = st.f_bavail * st.f_frsize / 1073741824.0
    else:
        disk = None
    if "inodefree" in pin:
        inode = pin["inodefree"]
    elif st is not None and st.f_files:
        inode = st.f_favail * 100.0 / st.f_files
    else:
        inode = None
    return disk, inode, pin


def _engines(home):
    """启用引擎：和 quota.list_engines() / fac engines() 同一套并集去重口径。
    FAC_ENGINES（环境或本机 config）优先；只有 none（大小写无关）就是全关：直接返回 []，绝不回退扫 engines/，
    也不把 none 当引擎名（混排时过滤掉）；否则 home/engines ∪ scripts/engines（仓库那半要命令在 PATH 里），
    同名只留一份（启动脚本解析顺序 home 优先）。"""
    raw = None
    if "FAC_ENGINES" in os.environ:
        raw = os.environ.get("FAC_ENGINES") or ""
    else:
        cfg = _read_config(home)
        if "FAC_ENGINES" in cfg:
            raw = cfg.get("FAC_ENGINES") or ""
    if raw is not None:
        forced = []
        for x in raw.replace(",", " ").split():
            if x and x.lower() != "none" and x not in forced:
                forced.append(x)
        return sorted(forced)
    names = []
    here = os.path.dirname(os.path.abspath(__file__))
    for d, need_cmd in ((os.path.join(home, "engines"), False), (os.path.join(here, "engines"), True)):
        try:
            entries = sorted(os.listdir(d))
        except OSError:
            continue
        for n in entries:
            p = os.path.join(d, n)
            if not os.path.isfile(p) or not os.access(p, os.X_OK):
                continue
            if need_cmd and not shutil.which(n):
                continue
            if n not in names:
                names.append(n)
    return sorted(names)


def _alert(scope, project, level, kind, aid, title, detail, action, now):
    """一条告警的唯一构造口：id/level/kind/scope/project/title/detail/action/ts 齐，message 兼容旧读法。"""
    lv = "high" if str(level or "").strip().lower() == "high" else "warn"
    kind = str(kind or "").strip() or "alert"
    aid = str(kind if aid in (None, "") else aid)
    project = str(project or "").strip()
    sc = "project" if scope == "project" else "global"
    title = _safe(str(title or kind), False).strip() or kind
    detail = _safe(str(detail or title), False).strip() or title
    action = _safe(str(action or "fac health --full"), False).strip() or "fac health --full"
    try:
        ts = float(now)
        if not math.isfinite(ts):
            ts = float(time.time())
    except (TypeError, ValueError):
        ts = float(time.time())
    return {"id": aid, "level": lv, "kind": kind, "scope": sc, "project": project,
            "title": title, "detail": detail, "action": action, "ts": ts,
            "message": title if title == detail else title + "：" + detail}


def _normalize_alert(a, now):
    """出口兜底：老格式或漏字段的告警补齐契约字段，level 只留 high/warn，message 统一由 title/detail 生成。"""
    if not isinstance(a, dict):
        return None
    kind = str(a.get("kind") or "").strip() or "alert"
    aid = a.get("id")
    if aid in (None, ""):
        aid = kind
    level = "high" if str(a.get("level") or "").strip().lower() == "high" else "warn"
    scope = "project" if a.get("scope") == "project" else "global"
    project = str(a.get("project") or "")
    title = str(a.get("title") or "").strip()
    detail = str(a.get("detail") or "").strip()
    message = str(a.get("message") or "").strip()
    if not title:
        title = message or kind
        if "：" in title and not detail:
            head, _, tail = title.partition("：")
            if head.strip():
                title, detail = head.strip(), tail.strip()
    if not detail:
        detail = message if message and message != title else title
    if not title:
        title = detail or kind
    action = str(a.get("action") or "").strip() or "fac health --full"
    ts = a.get("ts")
    try:
        ts = float(ts)
    except (TypeError, ValueError):
        ts = float(now)
    if not math.isfinite(ts) or ts <= 0:
        ts = float(now)
    return _alert(scope, project, level, kind, aid, title, detail, action, ts)


def _cooling_until(home, engine, now):
    """这一家冷却到什么时候：直接复用派工唯一真源 quota.engine_block_line（cooldown/、家族故障、
    quota.read_quota 精确名 + 订阅同家族回退 + 免费不串读 + 30 分钟新鲜度），再补查本家自身故障账本。
    home 可能与进程环境不同：临时绑定 FAC_HOME/places.CFG，finally 还原。"""
    if not engine:
        return 0
    home = os.path.abspath(home)
    old_env = os.environ.get("FAC_HOME")
    places_mod = getattr(placing, "places_mod", None)
    old_places_cfg = getattr(places_mod, "CFG", None) if places_mod is not None else None
    try:
        os.environ["FAC_HOME"] = home
        if places_mod is not None and old_places_cfg is not None:
            places_mod.CFG = home
        _line, kind, until = quota.engine_block_line("", engine, priority=True, now=now)
        if kind in ("cooling", "quota95"):
            try:
                t = float(until)
            except (TypeError, ValueError):
                t = 0.0
            if not math.isfinite(t):
                t = 0.0
            if t > now:
                return t
            if t == 0:
                return now + 1
        # engine_block_line 的家族故障只在 fam != engine 时查；本家自己的 engine-faults/<engine>.json 也要认
        cool = enginefault.active_fault_cooling(engine, now)
        if cool:
            try:
                t = float(cool.get("until") or 0)
            except (TypeError, ValueError):
                t = 0.0
            if math.isfinite(t) and t > now:
                return t
        return 0
    finally:
        if old_env is None:
            os.environ.pop("FAC_HOME", None)
        else:
            os.environ["FAC_HOME"] = old_env
        if places_mod is not None and old_places_cfg is not None:
            places_mod.CFG = old_places_cfg


def _remote_idle_places(home, lease_rows, now):
    places = []
    for fn in ("places", "hosts"):
        try:
            with open(os.path.join(home, fn), encoding="utf-8", errors="replace") as f:
                for line in f:
                    s = line.strip()
                    if not s or s.startswith("#"):
                        continue
                    parts = s.split()
                    if fn == "places" and len(parts) >= 2:
                        places.append((parts[0], parts[1]))
                    elif fn == "hosts" and parts:
                        places.append((parts[0], "host"))
        except OSError:
            pass
    try:
        for fn in sorted(os.listdir(os.path.join(home, "probe"))):
            p = os.path.join(home, "probe", fn)
            if not os.path.isfile(p):
                continue
            d = _read_json(p)
            if not isinstance(d, dict) or d.get("state") != "ok":
                continue
            typ = str(d.get("type") or "")
            if not typ or typ in ("local", "batch", "ci"):
                continue
            name = fn.replace("__", " ").split()[0]
            if name:
                places.append((name, typ))
    except OSError:
        pass
    seen, out = set(), []
    for name, typ in places:
        if (name, typ) in seen or typ in ("local", "batch", "ci"):
            continue
        seen.add((name, typ))
        busy = False
        for row in lease_rows:
            if row.get("place") != name:
                continue
            if row.get("held"):
                continue
            if placing.process_alive(row.get("pid", 0), row.get("proc_start", "")):
                busy = True
                break
        if not busy:
            out.append(name)
    return out


def _dispatch_off_path(home):
    return os.path.join(home, "dispatch", "off")


def _dispatch_lock_free(home):
    """试探 dispatch.lock_dispatch()：锁能拿到（随即释放）说明没有活实例在跑。拿不到或判不了都算有实例（不拉起）。"""
    old = os.environ.get("FAC_HOME")
    fd = None
    try:
        os.environ["FAC_HOME"] = home
        try:
            import dispatch as dispatch_mod
        except Exception:
            return False
        try:
            fd = dispatch_mod.lock_dispatch()
        except Exception:
            return False
        return fd is not None
    finally:
        if fd is not None:
            try:
                os.close(fd)
            except OSError:
                pass
        if old is None:
            os.environ.pop("FAC_HOME", None)
        else:
            os.environ["FAC_HOME"] = old


def _systemd_unit_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "systemd", "user", "factory-dispatch.service")


def _restart_dispatch(home):
    """--fix 单实例拉起调度室。返回 (是否成功, 说明)。
    优先用 FAC_PATROL_RESTART_CMD（离线自检/自定义启动）；没配时只在 systemd 用户服务确已启用时跑 dispatch.py on。"""
    raw = config_value("FAC_PATROL_RESTART_CMD", "", home).strip()
    if raw:
        try:
            argv = shlex.split(raw, posix=True)
        except ValueError:
            return False, "FAC_PATROL_RESTART_CMD 引号不成对，未执行"
        if not argv:
            return False, "FAC_PATROL_RESTART_CMD 是空的，未执行"
        env = dict(os.environ)
        env["FAC_HOME"] = home
        try:
            p = subprocess.run(argv, capture_output=True, text=True, timeout=30, env=env)
        except Exception as e:
            return False, "拉起命令失败：{}".format(type(e).__name__)
        out = " ".join(((p.stdout or "") + " " + (p.stderr or "")).split())[:160]
        if p.returncode == 0:
            return True, "FAC_PATROL_RESTART_CMD 成功" + ("：" + out if out else "")
        return False, "拉起命令退出 {}".format(p.returncode) + ("：" + out if out else "")
    try:
        p = subprocess.run(["systemctl", "--user", "is-enabled", "factory-dispatch.service"],
                           capture_output=True, text=True, timeout=5)
    except Exception:
        return False, ""
    if p.returncode != 0:
        return False, ""
    enabled_out = (p.stdout or "").strip().lower()
    if not enabled_out.startswith("enabled") and not os.path.isfile(_systemd_unit_path()):
        return False, ""
    dispatch_py = os.path.join(os.path.dirname(os.path.abspath(__file__)), "dispatch.py")
    env = dict(os.environ)
    env["FAC_HOME"] = home
    try:
        p = subprocess.run([sys.executable, dispatch_py, "on"], capture_output=True, text=True, timeout=30, env=env)
    except Exception as e:
        return False, "dispatch.py on 失败：{}".format(type(e).__name__)
    if p.returncode == 0:
        return True, "dispatch.py on 成功"
    out = " ".join(((p.stdout or "") + " " + (p.stderr or "")).split())[:160]
    return False, "dispatch.py on 退出 {}".format(p.returncode) + ("：" + out if out else "")


def _job_in_running(roots, job):
    for root in roots:
        rd = os.path.join(root, "_tmp", "factory", "running")
        try:
            names = os.listdir(rd)
        except OSError:
            continue
        for name in names:
            if name == job or name.startswith(job + "-"):
                p = os.path.join(rd, name)
                if os.path.isfile(p) and not os.path.islink(p):
                    return True
    return False


def _cleanup_orphan_trials(home, roots, lease_rows, fix, now, cycle_id, healed):
    """清理 enginefault 里活跃但已不在 running、也没有对应活跃租约的孤儿试用锁。"""
    released = []
    try:
        active_jobs = {str(x.get("job") or "") for x in placing.active_leases(lease_rows)}
    except Exception:
        active_jobs = set()
    d = os.path.join(home, "engine-faults")
    try:
        names = sorted(os.listdir(d))
    except OSError:
        return released
    for name in names:
        if name.startswith(".") or not name.endswith(".json"):
            continue
        family = name[:-5]
        if not family:
            continue
        try:
            tr = enginefault.trial_active(family, now)
        except Exception:
            continue
        if not isinstance(tr, dict):
            continue
        job = str(tr.get("job") or "")
        if not job or job in active_jobs:
            continue
        check_roots = list(roots)
        rt = str(tr.get("root") or "")
        if rt and os.path.isdir(rt):
            rr = os.path.realpath(rt)
            if not any(os.path.realpath(x) == rr for x in check_roots):
                check_roots.append(rt)
        if _job_in_running(check_roots, job):
            continue
        if not fix:
            continue
        try:
            enginefault.release_trial(family, job)
            after = enginefault.trial_active(family, now)
        except Exception:
            continue
        if after and after.get("job") == job:
            continue
        rec = {"kind": "orphan_trial", "scope": "global",
               "project": _safe(os.path.basename(rt.rstrip(os.sep)) if rt else "", False),
               "job": _safe(job), "id": _safe(family, False),
               "detail": _safe("释放失活孤儿试用锁（不在 running、无活跃租约）", False)}
        healed.append(rec)
        _log_healed(home, cycle_id, now, rec)
        released.append({"family": family, "job": job})
    return released


def _scan_global(home, roots, queue_map, lease_rows, fix, now, cycle_id, healed, cfg):
    alerts = []
    disk, inode, pin = _local_space()
    dst = _dispatch_state(home, now)
    off_marker = os.path.exists(_dispatch_off_path(home))
    info = {"dispatch_alive": bool(dst["alive"]), "dispatch_paused": dst["paused"],
            "dispatch_off": bool(off_marker),
            "diskfree": disk, "inodefree": inode, "lease_count": len(lease_rows)}
    if dst["paused"]:
        info["paused"] = dst["paused"]
    if not dst["missing"] and not dst["alive"]:
        alerts.append(_alert("global", "", "high", "dispatch_down", "dispatch_down",
                             "调度室失活", "唯一调度室失活或被停（未在 {} 秒内刷新 alive）".format(300),
                             "fac dispatch status；确认后 fac dispatch on 或前台 fac dispatch run", now))
    if not dst["alive"] and fix and not dst["paused"] and not off_marker and patrol_enabled(home):
        if _dispatch_lock_free(home):
            ok, how = _restart_dispatch(home)
            if ok:
                rec = {"kind": "dispatch_restart", "scope": "global", "project": "",
                       "id": "dispatch", "detail": _safe(how or "单实例拉起成功", False)}
                healed.append(rec)
                _log_healed(home, cycle_id, now, rec)
            else:
                why = how or "未配可用拉起方式（避免多实例），请确认后单实例启动"
                _note_log(home, cycle_id, now, "dispatch_down", "调度室未在跑；未自动拉起（{}）".format(why))
        else:
            _note_log(home, cycle_id, now, "dispatch_down", "调度室未在跑；已有调度室持锁，不拉起")
    elif not dst["alive"] and fix and patrol_enabled(home):
        why = "已暂停（pause）" if dst["paused"] else "已显式停用（fac dispatch off）"
        _note_log(home, cycle_id, now, "dispatch_down", "调度室未在跑；{}，不拉起".format(why))
    dmin = _cfg_float("FAC_DISK_MIN", 5.0, home, 0.0)
    imin = _cfg_float("FAC_INODE_MIN", 10.0, home, 0.0)
    low = []
    if disk is not None and disk < dmin:
        low.append("磁盘剩余不够（要 ≥{:g}G，此刻 {:g}G）".format(dmin, disk))
    if inode is not None and inode < imin:
        low.append("inode 剩余不够（要 ≥{:g}%，此刻 {:g}%）".format(imin, inode))
    if low:
        alerts.append(_alert("global", "", "high", "disk", "disk", "磁盘/inode 剩余不足",
                             "；".join(low), "清理磁盘空间或调整 FAC_DISK_MIN / FAC_INODE_MIN 后 fac health --full", now))
    engines = _engines(home)
    if engines:
        cool = [e for e in engines if _cooling_until(home, e, now) > 0]
        info["engines"] = engines
        info["cooling_engines"] = cool
        if len(cool) == len(engines):
            alerts.append(_alert("global", "", "high", "all_workers_cooling", "all_workers_cooling",
                                 "全部启用引擎都在冷却中", "全部启用引擎都在冷却中：{}".format("、".join(engines)),
                                 "fac dispatch status / 各引擎额度查询，等冷却恢复或补配引擎", now))
    stuck_s = _cfg_float("FAC_PATROL_STUCK_MIN", 15.0, home, 0.0) * 60.0
    starved = []
    for root in roots:
        name = os.path.basename(root.rstrip(os.sep))
        jobs = [j for j, mt in sorted(queue_map.get(root, {}).items()) if now - mt > stuck_s]
        if jobs:
            starved.append((name, jobs))
    if starved:
        total_cpu = pin.get("cpu")
        if total_cpu is None:
            try:
                total_cpu = float(os.cpu_count() or 0)
            except Exception:
                total_cpu = 0.0
        used_cpu = 0.0
        for row in lease_rows:
            if row.get("held"):
                continue
            if not placing.process_alive(row.get("pid", 0), row.get("proc_start", "")):
                continue
            try:
                used_cpu += float(row.get("cpu") or 0)
            except (TypeError, ValueError):
                pass
        if total_cpu > 0 and used_cpu < total_cpu - 0.001:
            for name, jobs in starved:
                alerts.append(_alert("global", name, "warn", "cross_project_starvation", name,
                                     "项目排队饿死", "{} 排队超过门限（{}）且全机有空闲容量".format(name, "、".join(jobs)),
                                     "fac dispatch status；检查工位与引擎是否够", now))
        idle_remote = _remote_idle_places(home, lease_rows, now)
        if idle_remote:
            for place in idle_remote:
                alerts.append(_alert("global", "", "warn", "place_imbalance", place,
                                     "远程场所闲置",
                                     "远程场所 {} 闲置而项目 {} 有排队".format(place, "、".join(n for n, _ in starved)),
                                     "fac places / fac dispatch status 查看场所分配", now))
    # 跨项目死租约安全自愈（只删本机、非 held、PID 确实已死的租约）
    for row in lease_rows:
        if row.get("held") or row.get("place_type") != "local":
            continue
        if not _pid_dead(row.get("pid")):
            continue
        path = row.get("file") or ""
        if not path:
            continue
        if fix:
            try:
                with _lease_lock(home):
                    fresh = placing.read_json_line(path)
                    if not isinstance(fresh, dict):
                        continue
                    if fresh.get("held") or fresh.get("place_type") != "local":
                        continue
                    if not _pid_dead(fresh.get("pid")):
                        continue
                    root_dir = os.path.realpath(_leases_dir(home))
                    real = os.path.realpath(path)
                    if os.path.islink(path) or not _under(real, root_dir):
                        continue
                    os.unlink(path)
            except OSError:
                continue
            rec = {"kind": "dead_lease", "scope": "global",
                   "project": _safe(row.get("project") or row.get("lease_name") or ""),
                   "job": _safe(row.get("job") or ""), "id": _safe(row.get("lease_name") or "")}
            healed.append(rec)
            _log_healed(home, cycle_id, now, rec)
    trials = _cleanup_orphan_trials(home, roots, lease_rows, fix, now, cycle_id, healed)
    if trials:
        info["trials_released"] = trials
    return info, alerts


def _landed_names(root):
    out = set()
    try:
        with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) >= 3:
                    key = parts[2].strip()
                    if key:
                        out.add(key)
                        if key.startswith("factory-"):
                            out.add(key[len("factory-"):])
                        else:
                            out.add("factory-" + key)
    except OSError:
        pass
    return out


def _landed_hit(job, landed):
    if job in landed:
        return True
    if "factory-" + job in landed:
        return True
    if job.startswith("factory-") and job[len("factory-"):] in landed:
        return True
    return False


@contextlib.contextmanager
def _project_pump_lock(root):
    """和 pump.py 共用项目泵锁：拿到 yield True，有泵在跑（或拿不到）yield False，绝不盲写。"""
    pm = None
    try:
        import pump as pm
    except Exception:
        pm = None
    fd = None
    if pm is not None and callable(getattr(pm, "lock_pump", None)):
        try:
            fd = pm.lock_pump(root)
        except OSError:
            fd = None
    if fd is None:
        yield False
        return
    try:
        yield True
    finally:
        try:
            os.close(fd)
        except OSError:
            pass


def _read_ready_lines(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read().splitlines()
    except OSError:
        return None


def _ready_stale_jobs(root, lines):
    landed = _landed_names(root)
    stale = []
    for line in lines:
        if not line.strip():
            continue
        parts = line.split("\t")
        job = parts[1].strip() if len(parts) >= 2 else ""
        drop = False
        if job and _landed_hit(job, landed):
            drop = True
        if job.endswith("-reacc"):
            base = job[:-len("-reacc")]
            if _landed_hit(base, landed):
                wt1 = os.path.join(root, "_tmp", "wt-" + base)
                wt2 = os.path.join(root, "_tmp", "wt-" + job)
                if not os.path.isdir(wt1) and not os.path.isdir(wt2):
                    drop = True
        if drop and job and job not in stale:
            stale.append(job)
    return stale


def _prune_ready(root, fix, now, cycle_id, name, healed, home):
    path = os.path.join(root, ".factory", "queue", "ready.tsv")
    lines = _read_ready_lines(path)
    if not lines:
        return []
    stale = _ready_stale_jobs(root, lines)
    if not stale or not fix:
        return stale
    removed = []
    with _project_pump_lock(root) as locked:
        if not locked:
            return stale
        fresh = _read_ready_lines(path)
        if fresh is None:
            return []
        targets = set(stale)
        keep = []
        for line in fresh:
            if not line.strip():
                continue
            parts = line.split("\t")
            job = parts[1].strip() if len(parts) >= 2 else ""
            if job and job in targets:
                if job not in removed:
                    removed.append(job)
                continue
            keep.append(line)
        if removed:
            try:
                _atomic_write(path, ("\n".join(keep) + "\n") if keep else "")
            except OSError:
                removed = []
    if removed:
        rec = {"kind": "stale_ready", "scope": "project", "project": name, "jobs": removed,
               "id": "ready:" + ",".join(removed)}
        healed.append(rec)
        _log_healed(home, cycle_id, now, rec)
    return removed or stale


def _prune_suspended(root, state, fix, now, cycle_id, name, healed, home):
    sus = state.get("suspended") if isinstance(state, dict) else None
    q = _queue_jobs(root)
    stale = [k for k in list(sus) if k not in q] if isinstance(sus, dict) else []
    if not stale or not fix:
        return state, q
    removed = []
    path = os.path.join(root, ".factory", "pump", "state.json")
    with _project_pump_lock(root) as locked:
        if not locked:
            return state, q
        fresh = _read_json(path)
        if not isinstance(fresh, dict):
            return state, q
        fsus = fresh.get("suspended")
        if isinstance(fsus, dict):
            q2 = _queue_jobs(root)
            for k in list(fsus):
                if k not in q2:
                    fsus.pop(k, None)
                    removed.append(k)
            q = q2
            if removed:
                try:
                    _atomic_write(path, json.dumps(fresh, ensure_ascii=False, sort_keys=True, indent=2) + "\n")
                except OSError:
                    removed = []
        state = fresh
    if removed:
        rec = {"kind": "stale_suspended", "scope": "project", "project": name, "jobs": removed,
               "id": "suspended:" + ",".join(removed)}
        healed.append(rec)
        _log_healed(home, cycle_id, now, rec)
    return state, q


def _count_landed_since(root, last_sweep):
    n = 0
    try:
        with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if not parts:
                    continue
                t = _parse_ts(parts[0])
                if t is not None and t > last_sweep:
                    n += 1
    except OSError:
        pass
    return n


def _security_burst_count(root, now):
    keywords = ("脱敏", "越界", "越权", "安全", "权限", "范围", "sanitize", "secret", "leak", "security", "denied", "deny")
    files = []
    candidates = [
        os.path.join(root, "_tmp", "factory", "blocked.tsv"),
        os.path.join(root, "_tmp", "factory", "security.log"),
        os.path.join(root, "_tmp", "factory", "sanitize.log"),
        os.path.join(root, "_tmp", "factory", "leaks.log"),
        os.path.join(root, "_tmp", "factory", "denied.log"),
        os.path.join(root, ".factory", "pump", "security.log"),
    ]
    for p in candidates:
        if os.path.isfile(p):
            files.append(p)
    for d in (os.path.join(root, "_tmp", "factory"), os.path.join(root, ".factory", "logs"),
              os.path.join(root, ".factory")):
        try:
            for fn in sorted(os.listdir(d)):
                low = fn.lower()
                if not any(w in low for w in ("block", "sanitize", "security", "leak", "deny", "denied")):
                    continue
                p = os.path.join(d, fn)
                if os.path.isfile(p) and p not in files and os.path.splitext(fn)[1].lower() in (".tsv", ".log", ".jsonl", ".txt"):
                    files.append(p)
        except OSError:
            pass
    count = 0
    seen_paths = set()
    for p in files:
        real = os.path.realpath(p)
        if real in seen_paths:
            continue
        seen_paths.add(real)
        try:
            mtime = os.path.getmtime(p)
            with open(p, encoding="utf-8", errors="replace") as f:
                lines = f.readlines()
        except OSError:
            continue
        is_tsv = p.lower().endswith(".tsv")
        for line in lines:
            if is_tsv:
                parts = line.rstrip("\r\n").split("\t")
                if len(parts) >= 2:
                    # <ts>\t<gate>\t<job>[\t<extra>...]：只核闸门列与附加说明列，不核第 3 列作业/分支名
                    text = "\t".join([parts[1]] + parts[3:])
                else:
                    text = line
            else:
                text = line
            low = text.lower()
            if not any(k.lower() in low for k in keywords):
                continue
            tok = line.strip().split(None, 1)[0] if line.strip() else ""
            t = _parse_ts(tok)
            if t is None:
                try:
                    obj = json.loads(line)
                    if isinstance(obj, dict):
                        for k in ("t", "ts", "time", "at"):
                            t = _parse_ts(obj.get(k))
                            if t is not None:
                                break
                except ValueError:
                    pass
            if t is None:
                m = re.search(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z", line)
                if m:
                    t = _parse_ts(m.group(0))
            if t is None:
                t = mtime
            if now - t <= 3600.0 and t <= now + 60.0:
                count += 1
    return count


def _heartbeat_stale(root, now, threshold):
    row = _read_json(os.path.join(root, ".factory", "pump", "lead-heartbeat.json"))
    if not isinstance(row, dict):
        return False
    if str(row.get("state") or "working") == "idle":
        return False
    t = _parse_ts(row.get("ts"))
    return bool(t is not None and now - t > threshold)


def _raw_unread_rows(root):
    rows = []
    try:
        cur = wakes.read_cursor(root)
        for r in wakes.all_rows(root):
            if isinstance(r, dict):
                try:
                    eid = int(r.get("id") or 0)
                except (TypeError, ValueError):
                    eid = 0
                if eid > cur:
                    rows.append(r)
    except Exception:
        try:
            with open(os.path.join(root, ".factory", "pump", "events.jsonl"),
                      encoding="utf-8", errors="replace") as f:
                cur = placing.read_uint(os.path.join(root, ".factory", "pump", "events.read"), 1, 0) or 0
                for line in f:
                    try:
                        r = json.loads(line)
                    except ValueError:
                        continue
                    if isinstance(r, dict) and int(r.get("id") or 0) > cur:
                        rows.append(r)
        except OSError:
            pass
    return rows


def _is_real_unread(row):
    """真实未读：跳过巡检自产的 巡检阻塞、空闲提示 队列空了、升级提示 工厂已升级 和已合入（state=merged）的事件。"""
    if not isinstance(row, dict):
        return False
    if str(row.get("reason") or "").strip() in _NON_BLOCKING_REASONS:
        return False
    if str(row.get("state") or "").strip() == "merged":
        return False
    return True



def _strip_cfg_value(raw):
    """项目 config 的一行值：去掉引号与行尾注释；值里带 # 的用引号包起来。"""
    v = str(raw or "").strip()
    if not v:
        return ""
    q = v[0]
    if q in ("'", '"'):
        end = v.find(q, 1)
        if end > 0:
            return v[1:end].strip()
    for i, ch in enumerate(v):
        if ch == "#" and i > 0 and v[i - 1].isspace():
            v = v[:i]
            break
    return v.strip()


def _project_cfg_value(root, key):
    """<root>/.factory/config 的 key=值（只读一行，读不到算没有）。"""
    p = os.path.join(root, ".factory", "config")
    try:
        with open(p, encoding="utf-8", errors="replace") as f:
            lines = f.read().splitlines()
    except OSError:
        return ""
    for line in lines:
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, val = s.split("=", 1)
        if k.strip() != key:
            continue
        v = _strip_cfg_value(val)
        if v:
            return v
    return ""


def _base_branch(root):
    """主线分支名：环境变量 FAC_BASE 优先，其次项目 .factory/config 的 FAC_BASE，最后看 origin/HEAD、main、master。

    只认 origin/HEAD 会让配了 FAC_BASE=beta/develop 的仓库静默退回 main：已合入 origin/beta 的过期干净工作树就永远收不了。
    """
    v = os.environ.get("FAC_BASE", "").strip()
    if v:
        return v[2:] if v.startswith("origin/") else v
    v = _project_cfg_value(root, "FAC_BASE")
    if v:
        return v[2:] if v.startswith("origin/") else v
    try:
        out = subprocess.check_output(
            ["git", "-C", root, "symbolic-ref", "refs/remotes/origin/HEAD"],
            stderr=subprocess.DEVNULL, text=True).strip()
        if out.startswith("refs/remotes/origin/"):
            return out[len("refs/remotes/origin/"):]
    except Exception:
        pass
    for name in ("main", "master"):
        try:
            subprocess.run(["git", "-C", root, "rev-parse", "--verify", "-q", "refs/heads/" + name],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            continue
        return name
    return "main"


def _is_merged_into_base(root, base, sha):
    """sha 的内容是否已全在 origin/<base> 上（普通合入、祖先提交、squash 压合入都认）。

    先比 merge-tree --write-tree 合出的树与 origin/<base> 的树是否相同；只有旧版 git
    不认 --write-tree 时才退回 merge-base --is-ancestor。出错、冲突、没合入一律 False。
    """
    ref = "origin/" + base
    try:
        bp = subprocess.run(["git", "-C", root, "rev-parse", ref + "^{tree}"],
                            capture_output=True, text=True)
    except Exception:
        return False
    if bp.returncode != 0:
        return False
    base_tree = bp.stdout.strip()
    if not base_tree:
        return False
    try:
        mp = subprocess.run(["git", "-C", root, "merge-tree", "--write-tree", ref, sha],
                            capture_output=True, text=True)
    except Exception:
        return False
    if mp.returncode == 0:
        merged_tree = mp.stdout.strip()
        return bool(merged_tree) and merged_tree == base_tree
    err = ((mp.stderr or "") + (mp.stdout or "")).lower()
    if not (mp.returncode == 129 or "unknown option" in err or "usage: git merge-tree" in err):
        return False
    try:
        return subprocess.run(["git", "-C", root, "merge-base", "--is-ancestor", sha, ref],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    except Exception:
        return False


def _active_lease_rows(lease_rows):
    try:
        return placing.active_leases(lease_rows)
    except Exception:
        return list(lease_rows or [])


def _reclaim_project_artifacts(root, lease_rows, fix, now, cycle_id, name, healed, home):
    if not fix:
        return
    if not patrol_enabled(home):
        return
    active = _active_lease_rows(lease_rows)
    qjobs = _queue_jobs(root)
    base = _base_branch(root)
    wt_age_s = _cfg_float("FAC_PATROL_WT_AGE_S", 86400.0, home, 0.0)
    raw_age_s = _cfg_float("FAC_PATROL_RAW_AGE_S", 604800.0, home, 0.0)
    raw_min_bytes = int(_cfg_float("FAC_PATROL_RAW_MIN_BYTES", 1048576.0, home, 0.0))

    # ① 已合且干净的过期工作树回收
    wt_glob = os.path.join(root, "_tmp", "wt-*")
    import glob as _glob
    for w in sorted(_glob.glob(wt_glob)):
        if not os.path.isdir(w) and not os.path.islink(w):
            continue
        if os.path.islink(w):
            continue
        job = os.path.basename(w)
        if job.startswith("wt-"):
            job = job[3:]
        # guard
        try:
            ok, real, why = placing.guard_path(root, w, "delete")
        except Exception:
            ok = False
        if not ok:
            continue
        # not in running/*
        if _job_in_running([root], job):
            continue
        try:
            rd = os.path.join(root, "_tmp", "factory", "running")
            for rn in os.listdir(rd):
                rp = os.path.join(rd, rn)
                if os.path.isfile(rp) and not os.path.islink(rp):
                    try:
                        if w in open(rp, encoding="utf-8", errors="replace").read():
                            raise RuntimeError("in running")
                    except RuntimeError:
                        raise
                    except OSError:
                        pass
        except RuntimeError:
            continue
        except OSError:
            pass
        # active leases
        in_lease = False
        for row in active:
            wt = row.get("wt") or row.get("worktree") or ""
            if wt and os.path.realpath(str(wt)) == os.path.realpath(w):
                in_lease = True
                break
            if str(row.get("project") or "") == name and str(row.get("job") or "") == job:
                in_lease = True
                break
        if in_lease:
            continue
        # queue
        if job in qjobs:
            continue
        # git status 必须退出 0 且完全为空；--untracked-files=all 防止仓库配置隐藏未跟踪文件
        try:
            cp = subprocess.run(["git", "-C", w, "status", "--porcelain", "--untracked-files=all"],
                                capture_output=True, text=True)
        except Exception:
            continue
        if cp.returncode != 0 or cp.stdout != "":
            continue
        # merged into origin/<base>
        try:
            sha = subprocess.check_output(["git", "-C", w, "rev-parse", "HEAD"], stderr=subprocess.DEVNULL, text=True).strip()
        except Exception:
            continue
        if not _is_merged_into_base(root, base, sha):
            continue
        # mtime age
        try:
            age = now - os.stat(w).st_mtime
        except OSError:
            continue
        if age <= wt_age_s:
            continue
        # action
        branch = ""
        try:
            branch = subprocess.check_output(["git", "-C", w, "symbolic-ref", "-q", "--short", "HEAD"], stderr=subprocess.DEVNULL, text=True).strip()
        except Exception:
            branch = ""
        try:
            subprocess.run(["git", "-C", root, "worktree", "remove", "--force", w], check=True,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            continue
        if branch and branch != base:
            try:
                subprocess.run(["git", "-C", root, "branch", "-D", branch], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except Exception:
                pass
        try:
            subprocess.run(["git", "-C", root, "worktree", "prune"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
        rec = {"kind": "stale_worktree", "scope": "project", "project": name,
               "path": w, "id": "stale_worktree:" + os.path.basename(w)}
        healed.append(rec)
        _log_healed(home, cycle_id, now, rec)

    # ② 超期超大 raw.ndjson 回收
    raw_glob = os.path.join(root, "_tmp", "factory", "*", "out-*", "raw.ndjson")
    for pth in sorted(_glob.glob(raw_glob)):
        if os.path.islink(pth):
            continue
        # located under root/_tmp/factory
        real = os.path.realpath(pth)
        base_factory = os.path.realpath(os.path.join(root, "_tmp", "factory"))
        if not (real == base_factory or real.startswith(base_factory + os.sep)):
            continue
        # guard
        try:
            ok, rreal, why = placing.guard_path(root, pth, "delete")
        except Exception:
            ok = False
        if not ok:
            continue
        # live name：相对 _tmp/factory 的第一段就是活名。不能按 "factory" 字符串取段：项目根自身可能含 factory
        # （真实安装路径 …/skills/factory/_tmp/factory/<job>/…），那样会错解成 _tmp，正在跑的活就被当成死的删掉
        try:
            rel = os.path.relpath(real, base_factory)
        except Exception:
            continue
        if rel == "." or rel.startswith(".."):
            continue
        job = rel.split(os.sep, 1)[0]
        if not job or job in (".", "..") or os.sep not in rel:
            continue
        if _job_in_running([root], job):
            continue
        in_lease = False
        for row in active:
            if str(row.get("project") or "") == name and str(row.get("job") or "") == job:
                in_lease = True
                break
        if in_lease:
            continue
        if job in qjobs:
            continue
        # also running files contain job? covered
        # mtime & size
        try:
            st = os.stat(pth)
        except OSError:
            continue
        age = now - st.st_mtime
        if age <= raw_age_s:
            continue
        if st.st_size < raw_min_bytes:
            continue
        # unlink
        try:
            os.unlink(pth)
        except OSError:
            continue
        rec = {"kind": "stale_raw_log", "scope": "project", "project": name,
               "path": pth, "bytes": st.st_size,
               "id": "stale_raw_log:" + pth}
        healed.append(rec)
        _log_healed(home, cycle_id, now, rec)


def _scan_project(root, home, cfg, queue_jobs, lease_rows, fix, now, cycle_id, healed, state):
    name = os.path.basename(root.rstrip(os.sep))
    alerts = []
    info = {"root": root, "alerts": []}
    st = _read_json(os.path.join(root, ".factory", "pump", "state.json"))
    if not isinstance(st, dict):
        st = {}
    st, _ = _prune_suspended(root, st, fix, now, cycle_id, name, healed, home)
    _prune_ready(root, fix, now, cycle_id, name, healed, home)
    _reclaim_project_artifacts(root, lease_rows, fix, now, cycle_id, name, healed, home)
    sus = st.get("suspended") if isinstance(st.get("suspended"), dict) else {}
    waiting = st.get("waiting") if isinstance(st.get("waiting"), dict) else {}
    inflight = st.get("inflight") if isinstance(st.get("inflight"), dict) else {}
    stuck_s = _cfg_float("FAC_PATROL_STUCK_MIN", 15.0, home, 0.0) * 60.0
    stuck = {}
    for job, mt in sorted(queue_jobs.items()):
        if job in inflight:
            continue
        busy = False
        for row in lease_rows:
            if row.get("project") != name or row.get("job") != job or row.get("held"):
                continue
            if placing.process_alive(row.get("pid", 0), row.get("proc_start", "")):
                busy = True
                break
        if busy:
            continue
        ages = [now - mt]
        for src in (sus.get(job), waiting.get(job)):
            if isinstance(src, dict):
                for k in ("since", "ts", "t", "started"):
                    t = _parse_ts(src.get(k))
                    if t is not None:
                        ages.append(now - t)
        age = max(ages) if ages else 0.0
        if age > stuck_s:
            why = ""
            if isinstance(sus.get(job), dict):
                why = "（{}）".format(sus[job].get("reason") or "挂起")
            elif isinstance(waiting.get(job), dict):
                why = "（{}）".format(waiting[job].get("why") or "排着")
            elif waiting.get(job):
                why = "（{}）".format(waiting[job])
            stuck[job] = (age, why)
    try:
        stats = hook.project_stats(root) if hook is not None else {}
    except Exception:
        stats = {}
    raw_unread = _raw_unread_rows(root)
    real_unread_rows = []
    seen_unread = set()
    for row in list(stats.get("unread_rows") or []) + raw_unread:
        if not _is_real_unread(row):
            continue
        rid = row.get("id")
        if rid is not None:
            key = str(rid)
            if key in seen_unread:
                continue
            seen_unread.add(key)
        real_unread_rows.append(row)
    for row in (stats.get("unread_rows") or []):
        if not _is_real_unread(row):
            continue
        t = _parse_ts(row.get("t")) or _parse_ts(row.get("last"))
        if t is None or now - t <= stuck_s:
            continue
        job = str(row.get("job") or "").strip() or "event-{}".format(row.get("id") or "?")
        if job not in stuck:
            stuck[job] = (now - t, "（未读叫醒：{}）".format(row.get("reason") or ""))
    for job, (age, why) in sorted(stuck.items()):
        alerts.append(_alert("project", name, "warn", "stuck", job,
                             "任务挂起/阻塞", "{} 的任务 {} 挂起/阻塞超过 {:.0f} 分钟{}".format(
                                 name, job, age / 60.0, why),
                             "fac health --full；查任务 {} 的任务书/队列/泵状态（fac pump）".format(job), now))
    last_sweep = placing.read_uint(os.path.join(root, "_tmp", "factory", "last-sweep"), 1, 0) or 0
    merged = _count_landed_since(root, float(last_sweep))
    sweep_n = int(_cfg_float("FAC_PATROL_SWEEP_MERGES", 6.0, home, 0.0))
    info["landed_since_sweep"] = merged
    if sweep_n > 0 and merged >= sweep_n:
        alerts.append(_alert("project", name, "warn", "sweep_due", "sweep_due",
                             "该安排巡园", "{} 距上次巡园已合入 {} 件（≥{}），该安排巡园了".format(name, merged, sweep_n),
                             "fac sweep；巡完 fac swept", now))
    unatt_s = _cfg_float("FAC_PATROL_UNATTENDED_MIN", 15.0, home, 0.0) * 60.0
    listener = bool(stats.get("listener"))
    running = int(stats.get("running") or 0)
    queued = int(stats.get("queued") or 0)
    has_work = bool(real_unread_rows) or running > 0 or queued > 0
    unattended = False
    if has_work and not listener:
        if unatt_s <= 0:
            unattended = True
        else:
            oldest_unread = None
            for row in real_unread_rows:
                t = _parse_ts(row.get("t")) or _parse_ts(row.get("last"))
                if t is not None and (oldest_unread is None or t < oldest_unread):
                    oldest_unread = t
            oldest_queue = min(queue_jobs.values()) if queue_jobs else None
            oldest_inflight = None
            for info in inflight.values():
                if isinstance(info, dict):
                    t = _parse_ts(info.get("started"))
                    if t is not None and (oldest_inflight is None or t < oldest_inflight):
                        oldest_inflight = t
            for t in (oldest_unread, oldest_queue, oldest_inflight):
                if t is not None and now - t > unatt_s:
                    unattended = True
                    break
            if not unattended:
                times = []
                try:
                    for x in hook._activity_times(root):
                        times.append(float(x))
                except Exception:
                    pass
                if times and now - max(times) > unatt_s:
                    unattended = True
    if _heartbeat_stale(root, now, unatt_s) and has_work:
        unattended = True
    if unattended:
        alerts.append(_alert("project", name, "high", "unattended", "unattended",
                             "无人接听", "{} 有未读叫醒/阻塞但无人接听超过 {:.0f} 分钟".format(name, unatt_s / 60.0),
                             "fac health --full；进项目接叫醒/处理阻塞（fac pump）", now))
    burst = _security_burst_count(root, now)
    if burst >= 3:
        alerts.append(_alert("project", name, "high", "security_burst", "security_burst",
                             "安全拦截突发", "{} 近 1 小时脱敏/越界拦截 {} 次".format(name, burst),
                             "查看项目 _tmp/factory/blocked.tsv 与脱敏/越界记录，fac health --full", now))
    info["alerts"] = alerts
    return info, alerts


def _wake_project(root, alert, state, now, cooldown, home, cycle_id):
    key = "{}|{}|{}".format(alert.get("project") or "", alert.get("kind") or "", alert.get("id") or "")
    try:
        last = float(state["wakes"].get(key))
    except (TypeError, ValueError):
        last = None
    if last is not None and now - last < cooldown:
        return False
    if wakes is None or not os.path.isdir(root):
        return False
    job = str(alert.get("id") or "") if alert.get("kind") == "stuck" else ""
    msg = _safe(alert.get("message") or alert.get("kind") or "巡检异常")
    action = "{}。请在项目里查看并处理（fac patrol / fac pump）；30 分钟内同一问题不重复提醒".format(msg)
    old = os.environ.get("FAC_WAKE_QUIET_S")
    try:
        os.environ["FAC_WAKE_QUIET_S"] = "31536000"
        wakes.append_event(root, None, job, "巡检阻塞", action)
    except Exception as e:
        _notify_log(home, "写项目叫醒失败：{}".format(type(e).__name__))
        return False
    finally:
        if old is None:
            os.environ.pop("FAC_WAKE_QUIET_S", None)
        else:
            os.environ["FAC_WAKE_QUIET_S"] = old
    state["wakes"][key] = now
    return True


def _summary_text(alerts, healed):
    groups = {}
    glob = []
    for a in alerts:
        if a.get("scope") == "project" and a.get("project"):
            groups.setdefault(str(a["project"]), []).append(a)
        else:
            glob.append(a)
    lines = ["巡检发现 {} 条告警（已自愈 {} 项）".format(len(alerts), len(healed))]
    if glob:
        lines.append("全机：")
        for a in glob:
            lines.append("  - [{}] {}".format(a.get("kind") or "", a.get("message") or ""))
    for proj in sorted(groups):
        lines.append("项目 {}：".format(proj))
        for a in groups[proj]:
            lines.append("  - [{}] {}".format(a.get("kind") or "", a.get("message") or ""))
    return _safe("\n".join(lines))


def _desktop_notify_enabled(home):
    v = str(config_value("FAC_PATROL_DESKTOP_NOTIFY", "on", home) or "on").strip().lower()
    return v not in ("off", "0", "no", "false", "关", "disable", "disabled")


def _desktop_notify(home, text, alerts):
    """桌面通知回退：Linux 要 notify-send 且有 DISPLAY/WAYLAND_DISPLAY，macOS 要 osascript。
    找不到命令/失败/被 FAC_PATROL_DESKTOP_NOTIFY=off 关掉都安全返回 False，不抛异常。"""
    if not _desktop_notify_enabled(home):
        return False
    title = "agent-factory 巡检告警"
    first = alerts[0] if alerts else {}
    if isinstance(first, dict) and (first.get("title") or first.get("kind")):
        title = "agent-factory 巡检：{}".format(first.get("title") or first.get("kind"))
    body = str(text or title)
    try:
        if sys.platform == "darwin":
            exe = shutil.which("osascript")
            if not exe:
                return False
            def aq(s):
                return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
            script = "display notification {} with title {}".format(aq(body[:500]), aq(title[:120]))
            p = subprocess.run([exe, "-e", script], capture_output=True, text=True, timeout=5)
            return p.returncode == 0
        if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
            return False
        exe = shutil.which("notify-send")
        if not exe:
            return False
        p = subprocess.run([exe, "--app-name=agent-factory", title[:120], body[:500]],
                           capture_output=True, text=True, timeout=5)
        return p.returncode == 0
    except Exception as e:
        try:
            _notify_log(home, "桌面通知失败：{}".format(type(e).__name__))
        except Exception:
            pass
        return False


def _deliver_owner(home, text, alerts, now, state, cooldown):
    keys = sorted({"{0}|{1}|{2}|{3}".format(a.get("scope") or "", a.get("project") or "",
                                            a.get("kind") or "", a.get("id") or "") for a in alerts})
    fresh = []
    for k in keys:
        try:
            last = float(state["notify_keys"].get(k))
        except (TypeError, ValueError):
            last = None
        if last is None or now - last >= cooldown:
            fresh.append(k)
    if not fresh:
        return False
    digest = hashlib.sha256("|".join(keys).encode("utf-8")).hexdigest()[:16]
    jtxt = json.dumps(_clean({"alerts": alerts, "text": text}), ensure_ascii=False)
    cmd = config_value("FAC_NOTIFY_CMD", "", home).strip()
    delivered = False
    # 出口顺序严格固定：FAC_NOTIFY_CMD → FAC_NOTIFY_WEBHOOK → 桌面通知回退
    if cmd:
        try:
            argv = shlex.split(cmd, posix=True)
        except ValueError:
            argv = []
            _notify_log(home, "FAC_NOTIFY_CMD 引号不成对，未执行")
        if argv:
            env = dict(os.environ)
            env["FAC_ALERT_TEXT"] = text
            env["FAC_ALERT_JSON"] = jtxt
            try:
                p = subprocess.run(argv, input=text, text=True, capture_output=True, timeout=10, env=env)
                delivered = p.returncode == 0
            except Exception as e:
                _notify_log(home, "通知命令失败：{}".format(type(e).__name__))
    if not delivered:
        webhook = config_value("FAC_NOTIFY_WEBHOOK", "", home).strip()
        if webhook:
            try:
                import urllib.request
                req = urllib.request.Request(webhook, data=jtxt.encode("utf-8"),
                                             headers={"Content-Type": "application/json"}, method="POST")
                urllib.request.urlopen(req, timeout=5).close()
                delivered = True
            except Exception as e:
                _notify_log(home, "Webhook 投递失败：{}".format(type(e).__name__))
    if not delivered:
        delivered = _desktop_notify(home, text, alerts)
    # 只有真投递成功才记冷却；全部失败/没出口时不记，补配出口后立刻能补发
    if delivered:
        for k in keys:
            state["notify_keys"][k] = now
        state["notify"][digest] = now
    return delivered


def _sync_project_codegraph(root, state, now, home, cycle_id, healed):
    """巡检周期里给一个已登记项目的主仓 .codegraph/ 做非阻断增量 sync（fix=True 才调）。按项目冷却：FAC_PATROL_CG_SYNC_S 缺省 900 秒，0 关；
    上次同步时间按项目路径记在 state["codegraph_sync"]。冷却没到、没有 .git（文件或目录都算，兼容 worktree / --separate-git-dir）、
    没有既有 .codegraph/ 目录、Tier 3（含 FAC_CODEGRAPH=off）的都在起子进程前跳过。

    巡检只做「已有 .codegraph/ 的非阻断增量 sync」：调 sync_root_index 时显式传 allow_global_auto_init=False, nonblocking=True，
    不做短超时建库、不做半截空壳自愈（首次建库与自愈统一交给 fac land / fac run / sync-root 的 300 秒预算）；别的进程正占着主仓
    索引锁时当拍跳过（skipped=True、lock_busy=True），立刻返回 None、不写时间戳，下一拍再试。真跑了同步（成没成都算）才记时间戳；
    单次超时钉在巡检间隔和 15 秒里较小的那个，绝不拖住调度室主循环；任何异常都吞掉，失败不告警，只记一行 patrol.jsonl。"""
    cooldown = _cfg_float("FAC_PATROL_CG_SYNC_S", 900.0, home, 0.0)
    if cooldown <= 0:
        return None
    root = os.path.abspath(root)
    if not os.path.exists(os.path.join(root, ".git")):
        return None
    syncs = state.get("codegraph_sync")
    if not isinstance(syncs, dict):   # 老状态文件没这个键、或存坏了：当没同步过
        syncs = {}
        state["codegraph_sync"] = syncs
    try:
        last = float(syncs.get(root))
    except (TypeError, ValueError):
        last = None
    if last is not None and 0 <= now - last < cooldown:
        return None
    env = dict(os.environ)
    try:
        import codegraph
        if not os.path.isdir(os.path.join(root, ".codegraph")):
            return None   # 没有既有 .codegraph/：巡检不建库，交给 fac land / fac run / sync-root
        if codegraph.profile_project(root, env).get("tier") == 3:
            return None
        tmo = max(1.0, min(15.0, interval_s(home)))
        r = codegraph.sync_root_index(root, timeout_s=tmo, init_timeout_s=tmo, allow_global_auto_init=False, nonblocking=True, env=env)
    except Exception:
        return None
    if not isinstance(r, dict) or r.get("skipped") is True:
        return None   # 锁被占着或没真跑同步：不记时间戳，下拍再按当时情况判断
    syncs[root] = now
    name = _safe(os.path.basename(root.rstrip(os.sep)), False)
    if r.get("synced") is not True:
        _note_log(home, cycle_id, now, "codegraph_sync", "主仓 CodeGraph 索引没同步成（不告警）：{}".format(_safe(r.get("degraded_reason") or "未知原因", False)), project=name)
        return r
    if r.get("self_healed") is True or r.get("auto_initialized") is True:
        rec = {"kind": "codegraph_self_heal" if r.get("self_healed") is True else "codegraph_init", "scope": "project",
               "project": name, "detail": _safe("主仓 .codegraph/ 是半截空壳，补跑 init 后已自愈并同步" if r.get("self_healed") is True
                                                 else "主仓 .codegraph/ 不存在，已自动建库并同步", False)}
        healed.append(rec)
        _log_healed(home, cycle_id, now, rec)
    else:
        _note_log(home, cycle_id, now, "codegraph_sync", "主仓 CodeGraph 索引已增量同步", project=name)
    return r


def _acquire_lock(home):
    pdir = patrol_dir(home)
    os.makedirs(pdir, exist_ok=True)
    path = os.path.join(pdir, "lock")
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


def run_cycle(roots=None, fix=True, notify=True, fac_home=None, now=None):
    home = _home(fac_home)
    now = float(time.time() if now is None else now)
    if not patrol_enabled(home):
        return {"skipped": True, "reason": "off"}
    fd = _acquire_lock(home)
    if fd is None:
        return {"skipped": True, "reason": "locked"}
    old_env_home = os.environ.get("FAC_HOME")
    old_placing_cfg = getattr(placing, "CFG", None)
    places_mod = getattr(placing, "places_mod", None)
    old_places_cfg = getattr(places_mod, "CFG", None) if places_mod is not None else None
    try:
        os.environ["FAC_HOME"] = home
        if old_placing_cfg is not None:
            placing.CFG = home
        if places_mod is not None and old_places_cfg is not None:
            places_mod.CFG = home
        cycle_id = "cyc-{}-{}-{}".format(int(now), os.getpid(), uuid.uuid4().hex[:8])
        cfg = {"stuck_s": _cfg_float("FAC_PATROL_STUCK_MIN", 15.0, home, 0.0) * 60.0,
               "unattended_s": _cfg_float("FAC_PATROL_UNATTENDED_MIN", 15.0, home, 0.0) * 60.0,
               "sweep_n": int(_cfg_float("FAC_PATROL_SWEEP_MERGES", 6.0, home, 0.0)),
               "cooldown_s": _cfg_float("FAC_PATROL_WAKE_COOLDOWN_S", 1800.0, home, 0.0)}
        if roots is None:
            root_list = _registered_roots(home)
        else:
            root_list = [os.path.abspath(str(r)) for r in roots if r and os.path.isdir(str(r))]
        queue_map = {r: _queue_jobs(r) for r in root_list}
        lease_rows = _read_lease_files(home)
        state = _load_state(home)
        alerts, healed = [], []
        global_info = {}
        try:
            global_info, galerts = _scan_global(home, root_list, queue_map, lease_rows,
                                                fix, now, cycle_id, healed, cfg)
            alerts.extend(galerts)
        except Exception:
            _record_internal(home, now, traceback.format_exc())
        projects_info = {}
        root_by_name = {}
        for root in root_list:
            name = os.path.basename(root.rstrip(os.sep))
            root_by_name[name] = root
            try:
                info, palerts = _scan_project(root, home, cfg, queue_map.get(root, {}),
                                              lease_rows, fix, now, cycle_id, healed, state)
                projects_info[name] = info
                alerts.extend(palerts)
            except Exception:
                _record_internal(home, now, traceback.format_exc(), name)
                projects_info[name] = {"root": root, "alerts": [], "error": True}
            if fix:
                try:
                    _sync_project_codegraph(root, state, now, home, cycle_id, healed)
                except Exception:
                    _record_internal(home, now, traceback.format_exc(), name)
        kept = []
        for a in alerts:
            if a.get("kind") == "sweep_due":
                key = str(a.get("project") or "")
                try:
                    last = float(state["sweep_due"].get(key))
                except (TypeError, ValueError):
                    last = None
                if last is not None and now - last < 86400.0:
                    continue
                state["sweep_due"][key] = now
            kept.append(a)
        alerts = kept
        alerts = [x for x in (_normalize_alert(a, now) for a in alerts) if x]
        if notify:
            for a in alerts:
                if a.get("scope") != "project" or not a.get("project"):
                    continue
                root = root_by_name.get(a["project"])
                if root:
                    _wake_project(root, a, state, now, cfg["cooldown_s"], home, cycle_id)
            if alerts:
                _deliver_owner(home, _summary_text(alerts, healed), alerts, now, state, cfg["cooldown_s"])
        projects_out = {}
        for name, info in projects_info.items():
            pa = [a for a in alerts if a.get("project") == name]
            projects_out[name] = {"root": info.get("root") or root_by_name.get(name, ""),
                                  "alerts": pa, "alert_count": len(pa),
                                  "landed_since_sweep": info.get("landed_since_sweep", 0)}
        result = {
            "schema": SCHEMA, "ts": int(now), "cycle_id": cycle_id,
            "global": _clean(global_info), "projects": _clean(projects_out),
            "alerts": _clean(alerts), "healed": _clean(healed),
            "pending_issues": int(_pending_issues(home)),
        }
        try:
            _atomic_write(os.path.join(patrol_dir(home), "alerts.json"),
                          json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n")
        except OSError:
            pass
        _save_state(home, state)
        return result
    finally:
        if old_env_home is None:
            os.environ.pop("FAC_HOME", None)
        else:
            os.environ["FAC_HOME"] = old_env_home
        if old_placing_cfg is not None:
            placing.CFG = old_placing_cfg
        if places_mod is not None and old_places_cfg is not None:
            places_mod.CFG = old_places_cfg
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)


def _human_summary(res):
    if res.get("skipped"):
        return _safe("巡检已跳过（{}）".format(res.get("reason") or "未知"), False)
    alerts = res.get("alerts") or []
    healed = res.get("healed") or []
    lines = ["巡检完成（{}）：告警 {} 条，自愈 {} 项，待处理工厂问题 {} 条".format(
        res.get("cycle_id") or "", len(alerts), len(healed), res.get("pending_issues") or 0)]
    for a in alerts[:20]:
        tag = "高优" if a.get("level") == "high" else "提醒"
        proj = a.get("project") or "全机"
        lines.append("  [{}] {} {}：{}".format(tag, proj, a.get("kind") or "", a.get("message") or ""))
    for h in healed[:20]:
        lines.append("  自愈：{} {}".format(h.get("kind") or "", h.get("project") or ""))
    return _safe("\n".join(lines))


def main(argv=None):
    ap = argparse.ArgumentParser(description="全机单实例跨项目巡检与安全自愈")
    ap.add_argument("--once", action="store_true", help="跑一轮巡检（默认就是跑一轮）")
    ap.add_argument("--fix", action="store_true", help="执行 L1 安全自愈（默认开启）")
    ap.add_argument("--no-fix", action="store_true", help="只看不修复")
    ap.add_argument("--quiet", action="store_true", help="不打印中文汇总")
    ap.add_argument("--json", action="store_true", help="输出结构化 JSON")
    ap.add_argument("--root", default="", help="只巡检指定项目")
    args = ap.parse_args(argv)
    fix = not args.no_fix
    roots = [args.root] if args.root else None
    try:
        res = run_cycle(roots=roots, fix=fix, notify=True)
    except Exception:
        txt = traceback.format_exc()
        _record_internal(_home(None), time.time(), txt)
        print("巡检出错：{}".format(_safe(txt.strip().splitlines()[-1] if txt.strip() else "未知", False)), file=sys.stderr)
        return 1
    if args.json:
        print(json.dumps(_clean(res), ensure_ascii=False, sort_keys=True, indent=2))
    elif not args.quiet:
        print(_human_summary(res))
    return 0


if __name__ == "__main__":
    sys.exit(main())
