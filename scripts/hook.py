#!/usr/bin/env python3
"""主管会话的 Stop 钩子和叫醒监听检查，以及宿主无关的主幕僚心跳看门狗。

Input:  fac hook stop [--format agy|claude|plain] [--root <dir>]（stdin 读 JSON）
        fac hook status [--root <dir>]
        fac hook install [--target agy|claude|both] [--uninstall]
        fac hook heartbeat [--root <dir>] [--state working|idle] [--pid <PID>]
        fac hook watchdog [--root <dir>] [--stale-s <秒>] [--notify-cmd <命令>] [--json]
Output: stop：agy/claude 输出 protojson（{} 或 decision/reason），plain 输出告警并用退出 2 表示触发；
        status：项目监听、失联告警、主幕僚心跳、本机两处钩子安装状态；install：幂等写入/删除本机钩子配置；
        heartbeat：写 <项目根>/.factory/pump/lead-heartbeat.json（ts、state、host；显式 --pid 或环境变量 FAC_LEAD_PID 时另记 pid）；watchdog：主幕僚疑似断流退 3，正常退 0，--json 输出判定。
Pos:    常设规则“有活必挂叫醒”的机械保障。监听落盘和判活在 scripts/pump.py；Watchdog 只读项目状态和心跳文件，只在配置回调时写冷却记录。
"""
import argparse
import calendar
import json
import math
import os
import shlex
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import places  # noqa: E402   # scripts/places.py：PROJECT_KEYS/MACHINE_KEYS 名单与配置读法只在那里
import pump  # noqa: E402

AGY_KEY = "fac-wake-guard"
CLAUDE_MARKER = "hook stop --format claude"
AGY_MARKER = "hook stop --format agy"
DEFAULT_UNATTENDED_S = 300.0
DEFAULT_WAKE_GRACE_S = 0.0   # Stop 钩子换棒宽限默认关闭；仅 FAC_WAKE_GRACE_S 显式设正数才开启
DEFAULT_LEAD_STALE_S = 1800.0   # 主幕僚心跳多久没更新算卡死（FAC_LEAD_STALE_S 改）
DEFAULT_LEAD_NOTIFY_COOLDOWN_S = 1800.0   # 卡死回调冷却秒数，期间不重复告警（FAC_LEAD_NOTIFY_COOLDOWN_S 改）
LEAD_HEARTBEAT_NAME = "lead-heartbeat.json"
LEAD_WATCHDOG_NAME = "lead-watchdog.json"


def fac_entry():
    return os.path.realpath(os.path.join(os.path.dirname(os.path.realpath(__file__)), "fac"))


def hook_command(fmt):
    return "{} hook stop --format {}".format(shlex.quote(fac_entry()), fmt)


def agy_hooks_path():
    return os.environ.get("FAC_AGY_HOOKS_FILE") or os.path.join(os.path.expanduser("~"), ".gemini", "config", "hooks.json")


def claude_settings_path():
    return os.environ.get("FAC_CLAUDE_SETTINGS_FILE") or os.path.join(os.path.expanduser("~"), ".claude", "settings.json")


def find_project_root(start):
    """从 start 向上找最近 Git 根，或直接带 .factory/ 的目录。"""
    if not start:
        return None
    p = os.path.abspath(start)
    if os.path.isfile(p):
        p = os.path.dirname(p)
    while True:
        if os.path.exists(os.path.join(p, ".git")) or os.path.isdir(os.path.join(p, ".factory")):
            return p
        parent = os.path.dirname(p)
        if parent == p:
            return None
        p = parent


def resolve_root(cli_root, payload):
    if cli_root:
        return find_project_root(cli_root)
    if isinstance(payload, dict) and isinstance(payload.get("cwd"), str) and payload.get("cwd"):
        root = find_project_root(payload.get("cwd"))
        if root:
            return root
    return find_project_root(os.getcwd())


def is_factory(root):
    if not root:
        return False
    return (os.path.exists(os.path.join(root, ".factory", "queue"))
            or os.path.exists(os.path.join(root, ".factory", "pump")))


def read_payload():
    """读 stdin 的 JSON；空、非法、非对象都按空上下文处理，不崩也不出声。"""
    try:
        if sys.stdin.isatty():
            return {}
        raw = sys.stdin.read()
    except Exception:
        return {}
    if not raw or not raw.strip():
        return {}
    try:
        data = json.loads(raw)
    except (ValueError, TypeError):
        return {}
    return data if isinstance(data, dict) else {}


def _state_inflight(root):
    path = os.path.join(root, ".factory", "pump", "state.json")
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return {}
    if not isinstance(data, dict):
        return {}
    fl = data.get("inflight")
    return fl if isinstance(fl, dict) else {}


def project_stats(root):
    """只读统计：在跑（占用账和 state.inflight 按活名去重）、排队、未读叫醒、监听是否活着。"""
    jobs = set()
    try:
        for row in pump.active_project_leases(root):
            if isinstance(row, dict) and row.get("job"):
                jobs.add(row.get("job"))
    except Exception:
        pass
    jobs |= {k for k in _state_inflight(root).keys() if k}
    try:
        queued = len(pump.scan_queue(root))
    except Exception:
        queued = 0
    try:
        unread_rows = pump.unread_events(root)
    except Exception:
        unread_rows = []
    try:
        alive = bool(pump.listener_alive(root))
    except Exception:
        alive = False
    return {"root": root, "running": len(jobs), "queued": queued, "unread": len(unread_rows),
            "unread_rows": unread_rows, "listener": alive}


def stop_triggered(stats):
    if stats.get("unread", 0) > 0:
        return True
    return (stats.get("running", 0) > 0 or stats.get("queued", 0) > 0) and not stats.get("listener")


def stop_reason(stats):
    msg = "在跑 {} 件，排队 {} 件，未读叫醒 {} 条".format(
        stats.get("running", 0), stats.get("queued", 0), stats.get("unread", 0))
    if not stats.get("listener"):
        msg += "，没有活着的 fac pump 监听"
    elif stats.get("unread", 0) > 0:
        msg += "，有未读叫醒事件待处理"
    msg += "；请用后台任务启动 ./fac pump 55 监听叫醒再结束本轮"
    return msg


def _json_out(obj):
    print(json.dumps(obj, ensure_ascii=False, separators=(",", ":")))


def no_wake_hook():
    """FAC_NO_WAKE_HOOK=1/on/true：无头、子代理脚本直接放行 Stop 钩子。"""
    return (os.environ.get("FAC_NO_WAKE_HOOK") or "").strip().lower() in ("1", "on", "true")


def wake_grace_s():
    """换棒宽限秒数：FAC_WAKE_GRACE_S 默认 0（关闭），显式设正数才开启；0/负数/非法值都按 0 关闭。"""
    raw = (os.environ.get("FAC_WAKE_GRACE_S") or "").strip()
    if not raw:
        return DEFAULT_WAKE_GRACE_S
    try:
        v = float(raw)
    except ValueError:
        return DEFAULT_WAKE_GRACE_S
    if not math.isfinite(v):
        return DEFAULT_WAKE_GRACE_S
    return v if v > 0 else 0.0


def _parse_hook_ts(s):
    """认 ISO UTC（可带小数秒 / +00:00）和 epoch 数值/字符串，认不出返回 None。"""
    t = s.strip()
    if not t:
        return None
    v = _parse_iso_utc(t)
    if v is not None:
        return v
    try:
        f = float(t)
        return f if math.isfinite(f) else None
    except ValueError:
        pass
    for fmt in ("%Y-%m-%dT%H:%M:%S.%fZ", "%Y-%m-%dT%H:%M:%S.%f+00:00", "%Y-%m-%dT%H:%M:%SZ", "%Y-%m-%dT%H:%M:%S+00:00"):
        try:
            return calendar.timegm(time.strptime(t, fmt))
        except (ValueError, TypeError, OverflowError):
            continue
    return None


def _listener_ts(row, path):
    """listener.json 里 updated_at / exited_at（取较晚的）优先；都没写或写坏退回文件 mtime。"""
    vals = []
    for key in ("updated_at", "exited_at"):
        v = row.get(key)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(float(v)):
            vals.append(float(v))
        elif isinstance(v, str) and v.strip():
            t = _parse_hook_ts(v)
            if t is not None:
                vals.append(float(t))
    if vals:
        return max(vals)
    return _mtime(path)


def _grace_within(ts, now, grace):
    if ts is None:
        return False
    delta = now - ts
    return -60.0 <= delta <= grace


def _read_json_row(path):
    try:
        with open(path, encoding="utf-8") as f:
            row = json.load(f)
    except (OSError, ValueError):
        return None
    return row if isinstance(row, dict) else None


def lead_heartbeat_path(root):
    return os.path.join(root, ".factory", "pump", LEAD_HEARTBEAT_NAME)


def lead_watchdog_path(root):
    return os.path.join(root, ".factory", "pump", LEAD_WATCHDOG_NAME)


def resolve_lead_root(cli_root):
    """心跳和看门狗的项目根：先按现有规则向上找，给了 --root 时找不到也认那个目录（便于先落心跳）。"""
    root = find_project_root(cli_root) if cli_root else find_project_root(os.getcwd())
    if root:
        return root
    if cli_root:
        return os.path.abspath(cli_root)
    return None


def _lead_ts_value(v):
    if isinstance(v, bool):
        return None
    if isinstance(v, (int, float)):
        f = float(v)
        return f if math.isfinite(f) else None
    if isinstance(v, str) and v.strip():
        return _parse_hook_ts(v.strip())
    return None


def _lead_heartbeat_read(root):
    """返回 (心跳行, missing|bad|ok)；读不到、写坏都当没有心跳，不崩。"""
    if not root:
        return None, "missing"
    path = lead_heartbeat_path(root)
    if not os.path.exists(path):
        return None, "missing"
    row = _read_json_row(path)
    if row is None:
        return None, "bad"
    return row, "ok"


def _lead_seconds(raw, default):
    try:
        v = float(str(raw).strip()) if isinstance(raw, str) else float(raw)
    except (TypeError, ValueError):
        return default
    if not math.isfinite(v) or v < 0:
        return default
    return v


def lead_stale_s(cli_value=None):
    if cli_value is not None:
        v = _lead_seconds(cli_value, None)
        if v is not None:
            return v
    return _lead_seconds(os.environ.get("FAC_LEAD_STALE_S"), DEFAULT_LEAD_STALE_S)


def _lead_num_out(v):
    return int(v) if float(v).is_integer() else float(v)


def _lead_age_text(v):
    v = float(v)
    return str(int(v)) if v.is_integer() else "{:.1f}".format(v)


def _local_hostname():
    try:
        return socket.gethostname()
    except OSError:
        return "localhost"


def _lead_pid_alive(pid):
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
                st = f.read()
            rest = st[st.rfind(")") + 2:].split()
            if not rest or rest[0] in ("Z", "X", "x"):
                return False
        except OSError:
            return False
    return True


def lead_recovery_hint():
    return ("先确认主幕僚会话是否还活着；恢复后在项目里跑 `fac hook heartbeat --state working` 记一次心跳，"
            "并在后台任务里起 `./fac pump 55` 接听叫醒；主幕僚已停就 `fac hook heartbeat --state idle` 关闭看门狗")


def lead_watchdog_eval(root, stale_s=None, now=None, stats=None):
    """只读判定主幕僚心跳：working 且超过 stale_s 未更新，同时有未读叫醒、缺监听且有在跑/排队、或本机记录的 PID 已死，就算卡死。"""
    if stale_s is None:
        stale_s = lead_stale_s()
    now = time.time() if now is None else now
    out = {"enabled": False, "stalled": False, "stale_s": stale_s, "reason": "", "heartbeat": None}
    if not root:
        out["reason"] = "找不到项目根（不在工厂项目）"
        return out
    row, how = _lead_heartbeat_read(root)
    if row is None:
        out["reason"] = "没有主幕僚心跳（未启用）" if how == "missing" else "主幕僚心跳文件读不了（按未启用算）"
        return out
    out["enabled"] = True
    out["heartbeat"] = row
    state = str(row.get("state") or "").strip().lower()
    out["state"] = state
    if state != "working":
        out["reason"] = "主幕僚心跳状态为 {}（看门狗只在 working 时判）".format(state or "空")
        return out
    ts = _lead_ts_value(row.get("ts"))
    if ts is None:
        out["reason"] = "主幕僚心跳时间戳读不了（不判卡死）"
        return out
    age = now - ts
    out["age"] = age
    if age <= stale_s:
        out["reason"] = "心跳正常（{} 秒前更新，阈值 {} 秒）".format(_lead_age_text(age), _lead_age_text(stale_s))
        return out
    st = stats if stats is not None else project_stats(root)
    out["stats"] = st
    triggers = []
    if st.get("unread", 0) > 0:
        triggers.append("有 {} 条未读叫醒待处理".format(st.get("unread", 0)))
    if not st.get("listener") and (st.get("running", 0) > 0 or st.get("queued", 0) > 0):
        triggers.append("没有活着的 fac pump 监听，且有在跑 {} 件、排队 {} 件".format(st.get("running", 0), st.get("queued", 0)))
    dead_pid = False
    try:
        pid = int(row.get("pid"))
    except (TypeError, ValueError):
        pid = 0
    host = str(row.get("host") or "").strip()
    same_host = bool(host) and host == _local_hostname()
    if pid > 0 and same_host and not _lead_pid_alive(pid):
        dead_pid = True
        triggers.append("心跳记录的本机进程 PID {} 已不存在".format(pid))
    out["dead_pid"] = dead_pid
    if not triggers:
        if pid > 0 and not same_host:
            pid_note = "心跳记录的主机是 {}，不是本机，未核验 PID".format(host or "空")
        elif pid > 0:
            pid_note = "记录的进程还活着"
        else:
            pid_note = "没有记 PID"
        out["reason"] = "心跳已 {} 秒没有更新（阈值 {} 秒），但当前没有未读叫醒、没有缺监听的活（{}）".format(
            _lead_age_text(age), _lead_age_text(stale_s), pid_note)
        return out
    out["stalled"] = True
    out["reason"] = "主幕僚疑似断流/卡死：心跳停在 working 已 {} 秒（阈值 {} 秒），且{}。恢复：{}".format(
        _lead_age_text(age), _lead_age_text(stale_s), "；".join(triggers), lead_recovery_hint())
    return out


def lead_notify_command(cli_cmd=None):
    if cli_cmd is not None and str(cli_cmd).strip():
        return str(cli_cmd).strip()
    return (os.environ.get("FAC_LEAD_NOTIFY_CMD") or "").strip()


def _lead_notify_plan(raw):
    """回调命令校验：先按 shell 词法拆成 argv；带管道/重定向这类 shell 语法才交给 sh -c，不把项目数据插进命令。"""
    s = (raw or "").strip()
    if not s:
        return None, "回调命令为空"
    if len(s) > 4096:
        return None, "回调命令太长"
    if any((ord(c) < 32 and c != "\t") or ord(c) == 127 for c in s):
        return None, "回调命令含控制字符"
    try:
        argv = shlex.split(s, posix=True)
    except ValueError:
        return None, "回调命令引号不成对"
    if not argv:
        return None, "回调命令为空"
    try:
        lx = shlex.shlex(s, posix=True, punctuation_chars=True)
        lx.whitespace_split = True
        toks = list(lx)
    except ValueError:
        toks = []
    ops = {"(", ")", ";", "<", ">", "|", "&", "&&", "||", ";;", ">>", "<<", "<&", ">&", ">|", "&>"}
    need_shell = ("`" in s or "$(" in s or any(t in ops or t.startswith(("2>", "1>", "2>&")) for t in toks))
    if need_shell:
        sh = shutil.which("sh") or "/bin/sh"
        return [sh, "-c", s], None
    return argv, None


def _lead_run_notify_argv(argv, root, reason):
    env = dict(os.environ)
    env["FAC_LEAD_ROOT"] = root
    env["FAC_PROJECT_ROOT"] = root
    env["FAC_LEAD_REASON"] = reason
    timeout_s = _lead_seconds(os.environ.get("FAC_LEAD_NOTIFY_TIMEOUT_S"), 10.0)
    if timeout_s <= 0:
        timeout_s = 10.0
    try:
        p = subprocess.run(argv, cwd=root if os.path.isdir(root) else None, env=env,
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout_s)
    except (OSError, subprocess.SubprocessError) as e:
        print("主幕僚看门狗回调没跑起来：{}".format(type(e).__name__), file=sys.stderr)
        return False
    if p.returncode != 0:
        print("主幕僚看门狗回调退出 {}（不影响卡死判定）".format(p.returncode), file=sys.stderr)
    return p.returncode == 0


def lead_maybe_notify(root, now, result, cli_cmd=None):
    """卡死时按冷却触发一次外部回调；返回是否执行，失败只提示不改变退出码。"""
    raw = lead_notify_command(cli_cmd)
    if not raw or not result.get("stalled"):
        return False
    cooldown = _lead_seconds(os.environ.get("FAC_LEAD_NOTIFY_COOLDOWN_S"), DEFAULT_LEAD_NOTIFY_COOLDOWN_S)
    last = None
    row = _read_json_row(lead_watchdog_path(root))
    if row is not None:
        last = _lead_ts_value(row.get("last_notify_ts"))
    if last is not None and 0 <= now - last < cooldown:
        return False
    argv, err = _lead_notify_plan(raw)
    if argv is None:
        print("主幕僚看门狗回调未执行：{}".format(err), file=sys.stderr)
        return False
    try:
        _atomic_write_json(lead_watchdog_path(root), {"last_notify_ts": now})
    except OSError as e:
        print("主幕僚看门狗记不了回调冷却时间：{}".format(type(e).__name__), file=sys.stderr)
    _lead_run_notify_argv(argv, root, result.get("reason") or "")
    return True


def lead_status_line(root, now=None):
    res = lead_watchdog_eval(root, stale_s=lead_stale_s(), now=now)
    if not res.get("enabled"):
        return "主幕僚心跳：未启用"
    if res.get("stalled"):
        return "主幕僚心跳：疑似断流（{}）".format(res.get("reason") or "")
    hb = res.get("heartbeat") or {}
    state = hb.get("state") or "?"
    age = res.get("age")
    if res.get("state") == "working" and age is not None:
        return "主幕僚心跳：正常（状态 working，{} 秒前更新）".format(_lead_age_text(age))
    return "主幕僚心跳：正常（状态 {}）".format(state)


def _last_exit_ts(row):
    """listener.last.json 的 exited_at：认数值 epoch 或 ISO 字符串，认不出返回 None。"""
    v = row.get("exited_at")
    if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(float(v)):
        return float(v)
    if isinstance(v, str) and v.strip():
        return _parse_hook_ts(v)
    return None


def listener_grace_ok(root, now=None):
    """换棒宽限（默认关闭，仅 FAC_WAKE_GRACE_S 显式设正数时开启）：listener.json 的 PID 已不活跃但
    updated_at/exited_at（或文件 mtime）还在宽限内，或正常退出删掉 listener.json 后留下的 listener.last.json
    的 exited_at 还在宽限内，且无未读叫醒：Stop 钩子先不拦。宽限为 0、读不到、解析不了、时间对不上都返回 False（按原规则拦）。"""
    grace = wake_grace_s()
    if grace <= 0:
        return False
    try:
        if pump.unread_events(root):
            return False
    except Exception:
        return False
    try:
        if pump.listener_alive(root):
            return False
    except Exception:
        return False
    now = time.time() if now is None else now
    path = pump.listener_path(root)
    if os.path.isfile(path):
        row = _read_json_row(path)
        ts = _listener_ts(row, path) if row is not None else None
        if _grace_within(ts, now, grace):
            return True
    last_path = pump.listener_last_path(root)
    if os.path.isfile(last_path):
        row = _read_json_row(last_path)
        if row is not None and _grace_within(_last_exit_ts(row), now, grace):
            return True
    return False


def cmd_stop(args):
    fmt = args.format
    payload = read_payload()
    root = resolve_root(args.root, payload)
    places.load_env_config(root)
    if no_wake_hook():
        if fmt in ("agy", "claude"):
            _json_out({})
        else:
            print("已跳过：FAC_NO_WAKE_HOOK 开着，Stop 钩子免检")
        return 0
    if fmt == "agy":
        if payload.get("continuationActive"):
            _json_out({})
            return 0
        tr = payload.get("terminationReason")
        if tr and tr != "NO_TOOL_CALL":
            _json_out({})
            return 0
    elif fmt == "claude":
        if payload.get("stop_hook_active"):
            _json_out({})
            return 0
    if not is_factory(root):
        if fmt in ("agy", "claude"):
            _json_out({})
        else:
            print("正常：不在工厂项目，无需监听")
        return 0
    stats = project_stats(root)
    if not stop_triggered(stats):
        if fmt in ("agy", "claude"):
            _json_out({})
        else:
            print("正常：没有在跑/排队，也没有未读叫醒")
        return 0
    if stats.get("unread", 0) == 0 and listener_grace_ok(root):
        if fmt in ("agy", "claude"):
            _json_out({})
        else:
            print("正常：fac pump 监听刚退出，还在换棒宽限期内（{} 秒），先不拦".format(int(wake_grace_s())))
        return 0
    reason = stop_reason(stats)
    if fmt == "agy":
        _json_out({"decision": "continue", "reason": reason})
        return 0
    if fmt == "claude":
        _json_out({"decision": "block", "reason": reason})
        return 0
    print("无人接听：{}".format(reason))
    return 2


def _load_json_object(path):
    """返回 (exists, data, err)。err 只说路径和格式，不包含文件内容。"""
    try:
        with open(path, encoding="utf-8") as f:
            raw = f.read()
    except FileNotFoundError:
        return False, {}, None
    except OSError:
        return True, None, "读不了配置文件：{}".format(path)
    if not raw.strip():
        return True, {}, None
    try:
        data = json.loads(raw)
    except ValueError:
        return True, None, "配置文件不是合法 JSON：{}".format(path)
    if not isinstance(data, dict):
        return True, None, "配置文件顶层不是 JSON 对象：{}".format(path)
    return True, data, None


def _atomic_write_json(path, data):
    d = os.path.dirname(path) or "."
    os.makedirs(d, exist_ok=True)
    mode = None
    try:
        mode = stat.S_IMODE(os.stat(path).st_mode)
    except OSError:
        pass
    fd, tmp = tempfile.mkstemp(prefix=".tmp.", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
            f.write("\n")
            f.flush()
            os.fsync(f.fileno())
        if mode is not None:
            os.chmod(tmp, mode)
        os.replace(tmp, path)
    finally:
        try:
            if os.path.exists(tmp):
                os.unlink(tmp)
        except OSError:
            pass


def _is_ours_claude_cmd(cmd):
    if not isinstance(cmd, str):
        return False
    s = " ".join(cmd.split())
    return "fac-wake-guard" in s or CLAUDE_MARKER in s


def _iter_stop_commands(stop):
    if not isinstance(stop, list):
        return
    for item in stop:
        if not isinstance(item, dict):
            continue
        hooks = item.get("hooks")
        if isinstance(hooks, list):
            for h in hooks:
                if isinstance(h, dict) and isinstance(h.get("command"), str):
                    yield h["command"]
        elif isinstance(item.get("command"), str):
            yield item["command"]


def _remove_ours_from_stop(stop):
    if not isinstance(stop, list):
        return stop, False
    removed = False
    out = []
    for item in stop:
        if not isinstance(item, dict):
            out.append(item)
            continue
        hooks = item.get("hooks")
        if isinstance(hooks, list):
            kept = []
            item_removed = False
            for h in hooks:
                if isinstance(h, dict) and _is_ours_claude_cmd(h.get("command")):
                    removed = True
                    item_removed = True
                else:
                    kept.append(h)
            if item_removed:
                if kept:
                    new_item = dict(item)
                    new_item["hooks"] = kept
                    out.append(new_item)
            else:
                out.append(item)
        elif _is_ours_claude_cmd(item.get("command")):
            removed = True
        else:
            out.append(item)
    return out, removed


def agy_installed(path):
    _exists, data, err = _load_json_object(path)
    return bool(err is None and isinstance(data, dict) and AGY_KEY in data)


def claude_installed(path):
    _exists, data, err = _load_json_object(path)
    if err is not None or not isinstance(data, dict):
        return False
    hooks = data.get("hooks")
    if not isinstance(hooks, dict):
        return False
    stop = hooks.get("Stop")
    return any(_is_ours_claude_cmd(cmd) for cmd in _iter_stop_commands(stop))


def _command_entry_exists(cmd):
    """钩子命令的第一段是不是一个还在的路径（工作树删了以后要能提示重装）。"""
    try:
        parts = shlex.split(cmd)
    except (TypeError, ValueError):
        return False
    return bool(parts) and os.path.exists(parts[0])


def _agy_our_commands(path):
    _exists, data, err = _load_json_object(path)
    if err is not None or not isinstance(data, dict):
        return []
    guard = data.get(AGY_KEY)
    if not isinstance(guard, dict):
        return []
    stop = guard.get("Stop")
    if not isinstance(stop, list):
        return []
    return [item.get("command") for item in stop
            if isinstance(item, dict) and isinstance(item.get("command"), str)]


def _claude_our_commands(path):
    _exists, data, err = _load_json_object(path)
    if err is not None or not isinstance(data, dict):
        return []
    hooks = data.get("hooks")
    if not isinstance(hooks, dict):
        return []
    return [cmd for cmd in _iter_stop_commands(hooks.get("Stop")) if _is_ours_claude_cmd(cmd)]


def _installed_desc(path, kind):
    installed = agy_installed(path) if kind == "agy" else claude_installed(path)
    if not installed:
        return "未安装"
    cmds = _agy_our_commands(path) if kind == "agy" else _claude_our_commands(path)
    if not cmds or any(not _command_entry_exists(cmd) for cmd in cmds):
        return "已安装（入口不存在，请重新 fac hook install）"
    return "已安装"


def _install_agy(uninstall):
    path = agy_hooks_path()
    exists, data, err = _load_json_object(path)
    if err is not None:
        return 1, err
    if uninstall:
        if not exists or AGY_KEY not in data:
            return 0, "Antigravity 钩子（{}）：未安装，未改动".format(path)
        data.pop(AGY_KEY, None)
        _atomic_write_json(path, data)
        return 0, "已卸载 Antigravity 钩子：{}".format(path)
    data[AGY_KEY] = {"Stop": [{"type": "command", "command": hook_command("agy"), "timeout": 10}]}
    _atomic_write_json(path, data)
    return 0, "已安装 Antigravity 钩子：{}".format(path)


def _install_claude(uninstall):
    path = claude_settings_path()
    exists, data, err = _load_json_object(path)
    if err is not None:
        return 1, err
    if uninstall:
        if not exists:
            return 0, "Claude 钩子（{}）：未安装，未改动".format(path)
        hooks = data.get("hooks")
        if not isinstance(hooks, dict):
            return 0, "Claude 钩子（{}）：未安装，未改动".format(path)
        stop = hooks.get("Stop")
        new_stop, removed = _remove_ours_from_stop(stop)
        if not removed:
            return 0, "Claude 钩子（{}）：未安装，未改动".format(path)
        if new_stop:
            hooks["Stop"] = new_stop
        else:
            hooks.pop("Stop", None)
        if not hooks:
            data.pop("hooks", None)
        _atomic_write_json(path, data)
        return 0, "已卸载 Claude 钩子：{}".format(path)
    hooks = data.get("hooks")
    if hooks is None:
        hooks = {}
        data["hooks"] = hooks
    elif not isinstance(hooks, dict):
        return 1, "Claude 配置的 hooks 不是对象，未改动：{}".format(path)
    stop = hooks.get("Stop")
    if stop is None:
        stop = []
    elif not isinstance(stop, list):
        return 1, "Claude 配置的 hooks.Stop 不是数组，未改动：{}".format(path)
    new_stop, _removed = _remove_ours_from_stop(stop)
    new_stop.append({"matcher": "", "hooks": [{"type": "command", "command": hook_command("claude"), "timeout": 10}]})
    hooks["Stop"] = new_stop
    _atomic_write_json(path, data)
    return 0, "已安装 Claude 钩子：{}".format(path)


def cmd_install(args):
    places.load_env_config(find_project_root(os.getcwd()))
    order = ["agy", "claude"] if args.target == "both" else [args.target]
    rc = 0
    for target in order:
        try:
            if target == "agy":
                r, msg = _install_agy(args.uninstall)
            else:
                r, msg = _install_claude(args.uninstall)
        except OSError:
            r, msg = 1, "写不了 {} 钩子配置".format("Antigravity" if target == "agy" else "Claude")
        if r:
            rc = r
            print(msg, file=sys.stderr)
        else:
            print(msg)
    return rc


def _parse_iso_utc(s):
    try:
        return calendar.timegm(time.strptime(str(s), "%Y-%m-%dT%H:%M:%SZ"))
    except (ValueError, TypeError, OverflowError):
        return None


def _mtime(path):
    try:
        return os.path.getmtime(path)
    except OSError:
        return None


def _activity_times(root):
    """这个项目最近可能的活动时刻：队列任务书、泵状态和事件文件、在跑占用和 inflight 的起跑时间。"""
    times = []
    qd = os.path.join(root, ".factory", "queue")
    try:
        for name in os.listdir(qd):
            mt = _mtime(os.path.join(qd, name, "brief.md"))
            if mt is not None:
                times.append(mt)
    except OSError:
        pass
    pd = os.path.join(root, ".factory", "pump")
    for name in ("state.json", "events.jsonl", "events.jsonl.1"):
        mt = _mtime(os.path.join(pd, name))
        if mt is not None:
            times.append(mt)
    try:
        for row in pump.active_project_leases(root):
            try:
                t = float(row.get("ts"))
                if t > 0:
                    times.append(t)
            except (TypeError, ValueError):
                pass
            if isinstance(row, dict):
                mt = _mtime(row.get("file") or "")
                if mt is not None:
                    times.append(mt)
    except Exception:
        pass
    for info in _state_inflight(root).values():
        if isinstance(info, dict):
            try:
                t = float(info.get("started"))
                if t > 0:
                    times.append(t)
            except (TypeError, ValueError):
                pass
    return times


def unattended(root, now=None):
    """看板用：有在跑/排队或未读叫醒、没挂监听，且最近活动或最早未读已过宽限期。"""
    if not root:
        return False
    stats = project_stats(root)
    if stats.get("listener"):
        return False
    if not (stats.get("running", 0) > 0 or stats.get("queued", 0) > 0 or stats.get("unread", 0) > 0):
        return False
    try:
        grace = float(os.environ.get("FAC_UNATTENDED_S", "{}".format(DEFAULT_UNATTENDED_S)))
    except (TypeError, ValueError):
        grace = DEFAULT_UNATTENDED_S
    if grace < 0:
        grace = 0.0
    if grace == 0:
        return True
    now = time.time() if now is None else now
    if stats.get("unread", 0) > 0:
        unread_times = []
        fallback = _mtime(os.path.join(root, ".factory", "pump", "events.jsonl"))
        for row in stats.get("unread_rows") or []:
            t = _parse_iso_utc(row.get("t")) if isinstance(row, dict) else None
            if t is None:
                t = fallback
            if t is not None:
                unread_times.append(t)
        if unread_times and now - min(unread_times) > grace:
            return True
    activity = _activity_times(root)
    if activity and now - max(activity) > grace:
        return True
    return False


def cmd_status(args):
    root = resolve_root(args.root, {})
    places.load_env_config(root)
    if is_factory(root):
        print("项目：{}".format(root))
        info = pump.listener_info(root)
        if info:
            print("监听：活着 PID={} 启动时间={} 到期时间={} 模式={}".format(
                info.get("pid"), info.get("started_at"), info.get("deadline") or "无", info.get("mode") or ""))
        else:
            print("监听：没有活着")
        stats = project_stats(root)
        state = "触发" if stop_triggered(stats) else "未触发"
        print("失联告警：{}（在跑 {} 件，排队 {} 件，未读叫醒 {} 条，监听={}）".format(
            state, stats["running"], stats["queued"], stats["unread"], "活着" if stats["listener"] else "没有"))
    else:
        print("项目：不在工厂项目")
    print(lead_status_line(root))
    ap = agy_hooks_path()
    cp = claude_settings_path()
    print("Antigravity 钩子（{}）：{}".format(ap, _installed_desc(ap, "agy")))
    print("Claude 钩子（{}）：{}".format(cp, _installed_desc(cp, "claude")))
    return 0


def cmd_heartbeat(args):
    root = resolve_lead_root(args.root)
    places.load_env_config(root)
    if not root:
        print("找不到项目根：先 cd 到项目里，或用 --root 指定", file=sys.stderr)
        return 2
    state = args.state or "working"
    pid = args.pid
    if pid is None:
        raw_pid = (os.environ.get("FAC_LEAD_PID") or "").strip()
        if raw_pid:
            try:
                pid = int(raw_pid)
            except ValueError:
                print("FAC_LEAD_PID 要写非负整数（0 表示不记 PID），收到：{}".format(raw_pid), file=sys.stderr)
                return 2
        else:
            pid = 0
    if pid < 0:
        label = "--pid" if args.pid is not None else "FAC_LEAD_PID"
        print("{} 要写非负整数（0 表示不记 PID），收到：{}".format(label, pid), file=sys.stderr)
        return 2
    row = {"ts": time.time(), "state": state, "host": _local_hostname()}
    if pid > 0:
        row["pid"] = pid
    try:
        _atomic_write_json(lead_heartbeat_path(root), row)
    except OSError as e:
        print("写不了主幕僚心跳：{}（{}）".format(lead_heartbeat_path(root), type(e).__name__), file=sys.stderr)
        return 1
    if pid > 0:
        print("主幕僚心跳：已记 {}（PID {}，{}）".format(state, pid, root))
    else:
        print("主幕僚心跳：已记 {}（未记 PID，{}）".format(state, root))
    return 0


def cmd_watchdog(args):
    root = resolve_lead_root(args.root)
    places.load_env_config(root)
    stale_s = None
    if args.stale_s is not None:
        try:
            v = float(args.stale_s)
        except (TypeError, ValueError):
            v = float("nan")
        if not math.isfinite(v) or v < 0:
            print("--stale-s 要写非负秒数，收到：{}".format(args.stale_s), file=sys.stderr)
            return 2
        stale_s = v
    if stale_s is None:
        stale_s = lead_stale_s()
    now = time.time()
    res = lead_watchdog_eval(root, stale_s=stale_s, now=now)
    if res.get("stalled"):
        lead_maybe_notify(root, now, res, args.notify_cmd)
    if args.json:
        _json_out({"stalled": bool(res.get("stalled")), "reason": res.get("reason") or "",
                   "stale_s": _lead_num_out(stale_s)})
    elif res.get("stalled"):
        print("主幕僚心跳：疑似断流/卡死：{}".format(res.get("reason") or ""))
    elif not res.get("enabled"):
        print("主幕僚心跳：未启用（{}）".format(res.get("reason") or ""))
    else:
        print("主幕僚心跳：正常（{}）".format(res.get("reason") or ""))
    return 3 if res.get("stalled") else 0


def main(argv):
    ap = argparse.ArgumentParser(prog="fac hook")
    sub = ap.add_subparsers(dest="cmd")
    p = sub.add_parser("stop")
    p.add_argument("--format", choices=("agy", "claude", "plain"), default="plain")
    p.add_argument("--root", default="")
    p = sub.add_parser("status")
    p.add_argument("--root", default="")
    p = sub.add_parser("install")
    p.add_argument("--target", choices=("agy", "claude", "both"), default="both")
    p.add_argument("--uninstall", action="store_true")
    p = sub.add_parser("heartbeat")
    p.add_argument("--root", default="")
    p.add_argument("--state", choices=("working", "idle"), default="working")
    p.add_argument("--pid", type=int, default=None, help="记录哪个本机进程的 PID（缺省不记，也可用环境变量 FAC_LEAD_PID；0 表示不记 PID）")
    p = sub.add_parser("watchdog")
    p.add_argument("--root", default="")
    p.add_argument("--stale-s", type=float, default=None)
    p.add_argument("--notify-cmd", default="")
    p.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)
    if args.cmd == "stop":
        return cmd_stop(args)
    if args.cmd == "status":
        return cmd_status(args)
    if args.cmd == "install":
        return cmd_install(args)
    if args.cmd == "heartbeat":
        return cmd_heartbeat(args)
    if args.cmd == "watchdog":
        return cmd_watchdog(args)
    ap.print_usage(sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
