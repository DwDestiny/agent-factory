#!/usr/bin/env python3
# OpenCode 工人的执行器（由同目录的 opencode 启动脚本调用）：参数 工作树 任务书 输出目录 限时秒数 模型。
# 用 opencode run --pure --auto -m <模型> --format json 跑一轮；把每条原始事件追加进 raw.ndjson，
# 最后的非空 text 写 stdout.txt，用量写 usage.json，错误写 stderr.txt。
# 短限流（429）隔一会儿用 -s <sessionID> 接着跑（最多 4 次，间隔递增，不越过总时限），最后还不行就写 cooldown 和 quota-exhausted.txt。
# 看到最后一条 step_finish 且 reason=stop 后 FAC_OPENCODE_EXIT_GRACE（缺省 60）秒还不退，收掉这一组进程，按做成算。
import datetime
import fcntl
import json
import os
import queue
import re
import signal
import subprocess
import sys
import threading
import time

wt, brief, outdir, tmo_s, model = sys.argv[1:6]
try:
    tmo = float(tmo_s)
except ValueError:
    tmo = 3600.0
os.makedirs(outdir, exist_ok=True)
os.chdir(wt)

RAW = os.path.join(outdir, "raw.ndjson")
STDOUT = os.path.join(outdir, "stdout.txt")
STDERR = os.path.join(outdir, "stderr.txt")
USAGE = os.path.join(outdir, "usage.json")
RATELIMIT = os.path.join(outdir, "ratelimit.txt")
COOLDOWN = os.path.join(outdir, "cooldown")
QUOTA = os.path.join(outdir, "quota-exhausted.txt")
ENGINE_FAULT = os.path.join(outdir, "engine-fault.txt")


def engine_name():
    """当前工人名：FAC_ENGINE 的安全 basename（排除路径分隔符与 ..），没写或非法退回 opencode。"""
    raw = (os.environ.get("FAC_ENGINE") or "").strip()
    if not raw or ".." in raw or not re.match(r"^[A-Za-z0-9][A-Za-z0-9._-]*$", raw):
        return "opencode"
    return raw


ENGINE_NAME = engine_name()


def free_base_dir():
    home = os.environ.get("FAC_HOME", "").strip()
    if not home:
        home = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")
    return home


def free_streak_path():
    """全机共用的免费额度阶梯计数：优先 FAC_FREE_STREAK_FILE，其次 FAC_HOME / XDG 配置目录下的 free-streak/<eng>。
    不放 cooldown/：那里的文件名就是工人名，放进去会被当成一台叫 opencode.free-streak 的工人。
    包装引擎（如 opencode-ember）按 FAC_ENGINE 各记各的，不和 opencode 串台。"""
    explicit = os.environ.get("FAC_FREE_STREAK_FILE", "").strip()
    if explicit:
        return explicit
    return os.path.join(free_base_dir(), "free-streak", ENGINE_NAME)


FREE_STREAK = free_streak_path()
FREE_STREAK_OK = os.path.join(free_base_dir(), "free-streak", ENGINE_NAME + ".ok")

try:
    exit_grace = float(os.environ.get("FAC_OPENCODE_EXIT_GRACE", "60"))
except ValueError:
    exit_grace = 60.0


def env_s(name, default):
    """环境里写的秒数；没写、写坏了用默认。"""
    try:
        return float(os.environ.get(name, "") or default)
    except ValueError:
        return float(default)

try:
    retry_base = float(os.environ.get("FAC_OPENCODE_RETRY_BASE", "15"))
except ValueError:
    retry_base = 15.0
if retry_base < 0:
    retry_base = 0.0
MAX_RETRIES = 4

variant = os.environ.get("FAC_OPENCODE_VARIANT") or "max"   # 思考档，缺省最高：low、high、max

# 一次性探测 opencode CLI 能力（每次进程缓存，不在每轮重试时重复执行）
_CLI_CAPS = None

def cli_caps():
    global _CLI_CAPS
    if _CLI_CAPS is not None:
        return _CLI_CAPS
    help_text = ""
    ok = False
    try:
        r = subprocess.run(["opencode", "run", "--help"], stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=5)
        help_text = r.stdout or ""
        ok = True
    except Exception:
        help_text = ""
        ok = False
    has_pure = "--pure" in help_text
    has_standalone = "--standalone" in help_text
    has_archived = "--archived" in help_text
    has_variant = "--variant" in help_text
    lower_error = "error" in help_text  # 小写 error 选项
    if not ok:
        # 默认回退到现代 v2 风格
        caps = {"pure": False, "standalone": True, "archived": True, "variant": False,
                "lower_error": True, "v2": True}
    else:
        v1 = has_pure and not lower_error
        caps = {"pure": has_pure, "standalone": (not has_pure) and (has_standalone or True),
                "archived": (not has_pure) and has_archived, "variant": has_variant,
                "lower_error": lower_error, "v1": v1}
    _CLI_CAPS = caps
    return caps

start_mono = time.monotonic()
deadline = start_mono + tmo


def now_epoch():
    return time.time()


def write_text(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def write_text_atomic(path, text):
    d = os.path.dirname(path)
    if d:
        os.makedirs(d, exist_ok=True)
    tmp = path + ".tmp-" + str(os.getpid())
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def free_backoff_steps():
    raw = os.environ.get("FAC_OPENCODE_FREE_BACKOFF_S", "3600,10800,21600")
    vals = []
    for part in re.split(r"[,，\s]+", raw.strip()):
        if not part:
            continue
        try:
            x = float(part)
        except ValueError:
            continue
        if x > 0:
            vals.append(x)
    return vals or [3600.0, 10800.0, 21600.0]


def free_backoff_seconds(times):
    steps = free_backoff_steps()
    try:
        n = int(times)
    except (TypeError, ValueError):
        n = 1
    n = max(1, n)
    return steps[min(n, len(steps)) - 1]


def backoff_text(seconds):
    if seconds % 3600 == 0:
        return "%d 小时" % int(seconds // 3600)
    if seconds % 60 == 0:
        return "%d 分钟" % int(seconds // 60)
    return "%d 秒" % int(seconds)


def free_streak_today(now):
    day = time.strftime("%Y-%m-%d", time.gmtime(now))
    try:
        with open(FREE_STREAK, encoding="utf-8", errors="replace") as f:
            parts = f.read().split()
        if len(parts) >= 2 and parts[0] == day:
            return day, max(0, int(parts[1]))
    except (OSError, ValueError):
        pass
    return day, 0


def lock_free_streak():
    """同一台机器上多件活同时撞免费额度：读改写串起来，免得都写成第 1 次。"""
    d = os.path.dirname(FREE_STREAK) or "."
    lf = None
    try:
        os.makedirs(d, exist_ok=True)
        lf = open(os.path.join(d, "." + os.path.basename(FREE_STREAK) + ".lock"), "a+", encoding="utf-8")
        fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
        return lf
    except OSError:
        if lf is not None:
            try:
                lf.close()
            except OSError:
                pass
        return None


def unlock_free_streak(lf):
    if lf is None:
        return
    try:
        fcntl.flock(lf.fileno(), fcntl.LOCK_UN)
    except OSError:
        pass
    try:
        lf.close()
    except OSError:
        pass


def bump_free_streak(now):
    """累加当日阶梯计数并记下本轮冷却的 until（第 3 列），quota 同步时认同一 until 不双计。"""
    lf = lock_free_streak()
    try:
        day, n = free_streak_today(now)
        n += 1
        delay = free_backoff_seconds(n)
        until = int(now + delay)
        try:
            write_text_atomic(FREE_STREAK, "%s %d %d\n" % (day, n, until))
        except OSError:
            pass
        return n, delay, until
    finally:
        unlock_free_streak(lf)


def mark_free_streak_ok(now):
    """跑通只记首试通过标记，不清当日累计限流计数（quota 用它判断当天是否已用坏）。"""
    try:
        write_text_atomic(FREE_STREAK_OK, str(now) + "\n")
    except OSError:
        pass


def read_text_file(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def say_err(text):
    try:
        with open(STDERR, "a", encoding="utf-8") as f:
            f.write(text if text.endswith("\n") else text + "\n")
    except OSError:
        pass


def write_engine_fault(kind, detail):
    """工人/上游的毛病明说给泵（约定见 scripts/engines/README.md）：一行“<种类> <原话>”，不抄密钥。"""
    try:
        detail = " ".join(str(detail).split())
        detail = re.sub(r"sk-[A-Za-z0-9_-]{8,}", "sk-…", detail)
        detail = re.sub(r"(?i)\b(api[\s_-]?key|token|authorization|bearer)([=:\s]+)[^\s,;]+", r"\1\2…", detail)[:240]
        write_text(ENGINE_FAULT, "{} {}\n".format(kind, detail or kind))
    except OSError:
        pass


def classify_engine_fault(text):
    low = (text or "").lower()
    def line():
        for x in (text or "").splitlines():
            if x.strip():
                return " ".join(x.split())[:220]
        return ""
    if re.search(r"model[_ -]?not[_ -]?found", low) or ("404" in low and "model" in low and ("not found" in low or "does not exist" in low)):
        return "下架", line() or "404 model_not_found"
    if re.search(r"\b401\b|unauthorized|invalid[\s_-]*(?:api[\s_-]*)?key|authentication|token[\s_-]*expired", low):
        return "登录失效", line() or "401"
    if re.search(r"\b403\b|forbidden", low):
        return "登录失效", line() or "403"
    if re.search(r"\b5\d\d\b|bad[\s_-]*gateway|service[\s_-]*unavailable|model[\s_-]*is[\s_-]*(?:currently[\s_-]*)?unavailable|temporarily[\s_-]*unavailable|overloaded|upstream|internal[\s_-]*server[\s_-]*error", low):
        return "上游故障", line() or "上游 5xx"
    if re.search(r"connection[\s_-]*(?:refused|reset|timed?[\s_-]*out)|could[\s_-]*not[\s_-]*connect|network[\s_-]*unreachable|econnrefused|etimedout", low):
        return "上游故障", line() or "连不上上游"
    return "", ""


def note_engine_fault(events=(), extra=""):
    """最后几个事件和 stderr 一起看，认得出上游明说的毛病就写 engine-fault.txt；认不出、普通错误不写。返回种类。"""
    fk, fd = classify_engine_fault("\n".join([json.dumps(x, ensure_ascii=False) for x in list(events)[-3:]] + [extra or ""]))
    if fk:
        write_engine_fault(fk, fd)
    return fk


# 配置文件内容（OPENCODE_CONFIG_CONTENT）：把这一轮锁死在选定的模型上。
# 键名依据官方配置文档 https://opencode.ai/docs/config （沙箱不联网，按已知的 1.19.x schema 写）：
#   model、small_model 选默认模型；agent.compaction / agent.title（以及 summary）是压缩、起标题等内建 agent 的模型；
#   enabled_providers 是 provider 白名单，只放行这个模型所在的 provider。不写用户自己的配置文件，只通过环境变量传这份内容。
config_model = model.split("#", 1)[0]
provider = config_model.split("/", 1)[0] if "/" in config_model else "opencode"
config = {
    "$schema": "https://opencode.ai/config.json",
    "model": config_model,
    "small_model": config_model,
    "enabled_providers": [provider],
    "agent": {
        "compaction": {"model": config_model},
        "title": {"model": config_model},
        "summary": {"model": config_model},
    },
}
child_env = os.environ.copy()
child_env["OPENCODE_CONFIG_CONTENT"] = json.dumps(config, ensure_ascii=False, separators=(",", ":"))

try:
    with open(brief, encoding="utf-8", errors="replace") as f:
        brief_text = f.read()
except OSError as e:
    say_err("读不了任务书：%s" % e)
    sys.exit(2)
brief_abs = os.path.abspath(brief)
if len(brief_text.encode("utf-8")) < 120000:
    prompt = brief_text
else:
    prompt = "请阅读并严格执行任务书文件 %s 中的全部要求。" % brief_abs

# 清掉上一轮留在同一输出目录里的这些文件（fac 通常会换新目录，手动跑时也能重来）
for p in (RAW, STDOUT, STDERR, USAGE, RATELIMIT, COOLDOWN, QUOTA, ENGINE_FAULT):
    try:
        os.remove(p)
    except OSError:
        pass
open(STDOUT, "w", encoding="utf-8").close()
open(STDERR, "w", encoding="utf-8").close()
raw_f = open(RAW, "w", encoding="utf-8")

usage_total = 0
usage_input = 0
usage_output = 0
usage_cache_read = 0
usage_steps = []


def num(v):
    try:
        return int(v)
    except (TypeError, ValueError):
        try:
            return int(float(v))
        except (TypeError, ValueError):
            return 0


def add_usage(tokens):
    global usage_total, usage_input, usage_output, usage_cache_read
    if not isinstance(tokens, dict):
        return
    inp = num(tokens.get("input"))
    outp = num(tokens.get("output"))
    reasoning = num(tokens.get("reasoning"))
    cache = tokens.get("cache") if isinstance(tokens.get("cache"), dict) else {}
    cr = num(cache.get("read", tokens.get("cache_read", tokens.get("cacheRead", 0))))
    cw = num(cache.get("write", tokens.get("cache_write", tokens.get("cacheWrite", 0))))
    raw_total = tokens.get("total")
    if raw_total is None or num(raw_total) == 0:
        if inp or outp or reasoning or cr or cw:
            total = inp + outp + reasoning + cr + cw
        else:
            total = 0
    else:
        total = num(raw_total)
    usage_total += total
    usage_input += inp
    usage_output += outp
    usage_cache_read += cr
    usage_steps.append({"total": total, "input": inp, "output": outp, "cache": {"read": cr}})


def write_usage():
    obj = {
        "total": usage_total,
        "input": usage_input,
        "output": usage_output,
        "cache": {"read": usage_cache_read},
        "steps": usage_steps,
    }
    try:
        write_text(USAGE, json.dumps(obj, ensure_ascii=False, indent=2) + "\n")
    except OSError:
        pass


def find_session(obj):
    if isinstance(obj, dict):
        for k in ("sessionID", "sessionId", "session_id"):
            v = obj.get(k)
            if isinstance(v, str) and v:
                return v
        for v in obj.values():
            if isinstance(v, (dict, list)):
                r = find_session(v)
                if r:
                    return r
    elif isinstance(obj, list):
        for v in obj:
            r = find_session(v)
            if r:
                return r
    return ""


def is_synthetic(ev):
    """opencode 自己塞进去的话（不是模型说的）。"""
    part = ev.get("part") if isinstance(ev.get("part"), dict) else {}
    return part.get("synthetic") is True


def is_compaction_continue(ev):
    """上下文满了自动压缩：先出一段摘要、一条 stop，再由 opencode 自己塞一句“接着干”，然后开新的一步。"""
    part = ev.get("part") if isinstance(ev.get("part"), dict) else {}
    meta = part.get("metadata") if isinstance(part.get("metadata"), dict) else {}
    return bool(meta.get("compaction_continue"))


# 免费额度用完（按机器的出口地址算，别的机器可能还能用）：opencode 自己会一直等，这里认出来就收手
FREE_RE = re.compile(r"(?i)free usage limit reached|usage limit reached")
RL_RE = re.compile(r"(?i)(\b429\b|rate[\s_-]*limit|too[\s_-]*many[\s_-]*requests)")
ISO_RE = re.compile(r"\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d\d:?\d\d)?")


def parse_iso(s):
    try:
        x = s.strip().replace("Z", "+00:00")
        if " " in x and "T" not in x:
            x = x.replace(" ", "T", 1)
        d = datetime.datetime.fromisoformat(x)
        if d.tzinfo is None:
            d = d.replace(tzinfo=datetime.timezone.utc)
        return d.timestamp()
    except Exception:
        pass
    for fmt in ("%Y-%m-%dT%H:%M:%S", "%Y-%m-%d %H:%M:%S"):
        try:
            d = datetime.datetime.strptime(s.strip().replace("Z", ""), fmt).replace(tzinfo=datetime.timezone.utc)
            return d.timestamp()
        except Exception:
            continue
    return None


def time_value(v, now):
    """把重试/恢复时刻的值换成 epoch 秒；看不懂返回 None。"""
    if isinstance(v, bool):
        return None
    if isinstance(v, (int, float)):
        x = float(v)
        if x > 1e12:
            x /= 1000.0
        if x > 1e9:
            return x
        if x >= 0:
            return now + x
        return None
    if isinstance(v, str):
        s = v.strip()
        if not s:
            return None
        if re.fullmatch(r"\d+(?:\.\d+)?", s):
            return time_value(float(s), now)
        t = parse_iso(s)
        if t is not None:
            return t
    return None


def parse_recovery(events, stderr_text, now):
    """从 429 的错误事件 / stderr 里找恢复时刻：有就用，没有返回 None（调用方记一小时后）。"""
    found = []

    def walk(o):
        if isinstance(o, dict):
            for k, v in o.items():
                kl = str(k).lower()
                if any(w in kl for w in ("retry", "reset", "resume", "until", "expire", "recover")):
                    t = time_value(v, now)
                    if t is not None:
                        found.append(t)
                if isinstance(v, (dict, list)):
                    walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)

    for ev in events:
        walk(ev)
    blobs = [json.dumps(ev, ensure_ascii=False) for ev in events] + [stderr_text or ""]
    for blob in blobs:
        for m in re.finditer(r"(?i)retry[\s_-]*after[^0-9]{0,12}(\d+(?:\.\d+)?)", blob):
            found.append(now + float(m.group(1)))
        for m in re.finditer(r"(?i)(?:try[\s_-]*again|resets?|available)[^0-9]{0,24}(\d+(?:\.\d+)?)\s*(s|sec|secs|seconds?|m|min|mins|minutes?|h|hours?)?", blob):
            n = float(m.group(1))
            unit = (m.group(2) or "s").lower()
            if unit.startswith("h"):
                n *= 3600
            elif unit.startswith("m"):
                n *= 60
            found.append(now + n)
        for m in ISO_RE.finditer(blob):
            t = parse_iso(m.group(0))
            if t is not None:
                found.append(t)
        for m in re.finditer(r"(?<![\d.])(1\d{9})(?![\d.])", blob):
            found.append(float(m.group(1)))
    good = []
    for t in found:
        if t is None:
            continue
        if t <= now + 1:
            continue
        if t > now + 691200:
            t = now + 690000
        good.append(t)
    if not good:
        return None
    return int(max(good))


def kill_proc(proc):
    if proc is None or proc.poll() is not None:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except (ProcessLookupError, PermissionError):
        pass
    try:
        proc.wait(timeout=2)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            pass


current_proc = None


def on_signal(sig, _frame):
    kill_proc(current_proc)
    write_usage()
    os._exit(128 + sig)


for _s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
    try:
        signal.signal(_s, on_signal)
    except (ValueError, OSError):
        pass

last_text = ""
plain_out = []   # 不是事件的输出（起不来、参数不认时的报错原文），没有报告时留给人看
exit_rc = 0
stop_seen = False
last_event_type = None
session_id = ""
rate_limited_any = False
retries_done = 0
last_rl_events = []
last_rl_stderr = ""
timed_out = False
exhausted = False
free_out = False
free_grace = env_s("FAC_OPENCODE_FREE_GRACE", 60)    # 看到“额度用完”以后再等这么久，没动静才收
silent_s = env_s("FAC_OPENCODE_SILENT_S", 900)       # 开跑这么久一个事件都没有，当没起来

while True:
    if time.monotonic() >= deadline:
        timed_out = True
        break
    attempt = retries_done + 1
    caps = cli_caps()
    args = ["opencode", "run"]
    if caps.get("pure"):
        args += ["--pure"]
    else:
        args += ["--standalone"]
        if caps.get("archived"):
            args += ["--archived"]
    args += ["--auto"]
    if caps.get("variant"):
        args += ["-m", model, "--variant", variant]
    else:
        if variant and "#" not in model:
            args += ["-m", "%s#%s" % (model, variant)]
        else:
            args += ["-m", model]
    if caps.get("pure") and not caps.get("lower_error"):
        log_level = "ERROR"
    else:
        log_level = "error"
    args += ["--format", "json", "--print-logs", "--log-level", log_level]   # 免费额度用完时它不报错、不退出，只在日志里写一句就干等
    if session_id:
        args += ["-s", session_id]
    elif attempt > 1:
        args += ["-c"]
    args.append(prompt)
    try:
        proc = subprocess.Popen(
            args,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
            env=child_env,
            start_new_session=True,
        )
    except OSError as e:
        say_err("起不来 opencode：%s" % e)
        write_engine_fault("起不来", "opencode 启动失败：%s" % e)
        write_usage()
        sys.exit(127)
    current_proc = proc
    q = queue.Queue()

    def read_out(p=proc):
        try:
            for line in p.stdout:
                q.put(("out", line))
        except Exception:
            pass
        finally:
            q.put(("out_eof", ""))

    def read_err(p=proc):
        try:
            for line in p.stderr:
                q.put(("err", line))
        except Exception:
            pass
        finally:
            q.put(("err_eof", ""))

    to = threading.Thread(target=read_out, daemon=True)
    te = threading.Thread(target=read_err, daemon=True)
    to.start()
    te.start()

    stop_seen_at = None
    out_done = False
    err_done = False
    attempt_stop_finished = False
    hung_after_stop = False
    attempt_events = []
    attempt_rl_event = False
    attempt_rl_stderr = ""
    attempt_stderr_all = ""
    attempt_last_type = None
    free_at = None          # 最近一次看到“额度用完”的时刻；之后又有动静就不算
    free_line = ""
    free_limited = False
    silent = False
    attempt_t0 = time.monotonic()

    while True:
        mono = time.monotonic()
        alive = proc.poll() is None
        if alive and mono >= deadline:
            timed_out = True
            kill_proc(proc)
            break
        if alive and stop_seen_at is not None and mono - stop_seen_at >= exit_grace:
            hung_after_stop = True
            kill_proc(proc)
            break
        if free_at is not None and (mono - free_at >= free_grace or not alive):
            free_limited = True
            kill_proc(proc)
            break
        if alive and not attempt_events and mono - attempt_t0 >= silent_s:
            silent = True
            kill_proc(proc)
            break
        if (not alive) and out_done and err_done:
            break
        try:
            kind, line = q.get(timeout=0.2)
        except queue.Empty:
            if (not alive) and not to.is_alive() and not te.is_alive():
                out_done = err_done = True
            continue
        if kind == "out":
            line_s = line.rstrip("\n").rstrip("\r")
            if line_s.strip():
                raw_f.write(line_s + "\n")
                raw_f.flush()
                ev = None
                try:
                    ev = json.loads(line_s)
                except ValueError:
                    ev = None
                if isinstance(ev, dict):
                    attempt_events.append(ev)
                    sid = find_session(ev)
                    if sid:
                        session_id = sid
                    typ = ev.get("type")
                    attempt_last_type = typ
                    last_event_type = typ
                    if typ != "error":
                        free_at = None
                    elif FREE_RE.search(line_s):
                        free_at, free_line = time.monotonic(), line_s
                    if typ == "text":
                        part = ev.get("part")
                        txt = None
                        if isinstance(part, dict):
                            txt = part.get("text")
                        if txt is None:
                            txt = ev.get("text")
                        if is_compaction_continue(ev):
                            last_text = ""          # 前一句是压缩摘要，不是报告；后面还要接着干
                            stop_seen_at = None
                            attempt_stop_finished = False
                        elif isinstance(txt, str) and txt.strip() and not is_synthetic(ev):
                            last_text = txt
                    elif typ in ("step_start", "tool_use"):
                        stop_seen_at = None         # 说完以后又开始干活（上下文满了自动压缩就是这样）：没做完，不倒计时
                        attempt_stop_finished = False
                    elif typ == "step_finish":
                        part = ev.get("part") if isinstance(ev.get("part"), dict) else {}
                        if isinstance(part.get("tokens"), dict):
                            add_usage(part["tokens"])
                        reason = part.get("reason", ev.get("reason"))
                        if reason == "stop":
                            attempt_stop_finished = True
                            if stop_seen_at is None:
                                stop_seen_at = time.monotonic()
                    elif typ == "error":
                        blob = json.dumps(ev, ensure_ascii=False)
                        if RL_RE.search(blob):
                            attempt_rl_event = True
                            last_rl_events.append(ev)
                else:
                    plain_out.append(line_s)
                    if RL_RE.search(line_s):
                        attempt_rl_event = True
        elif kind == "err":
            line_s = line.rstrip("\n").rstrip("\r")
            attempt_stderr_all += line_s + "\n"
            with open(STDERR, "a", encoding="utf-8") as ef:
                ef.write(line_s + "\n")
            if RL_RE.search(line_s):
                attempt_rl_stderr += line_s + "\n"
            if FREE_RE.search(line_s) and free_at is None:
                free_at, free_line = time.monotonic(), line_s
        elif kind == "out_eof":
            out_done = True
        elif kind == "err_eof":
            err_done = True
    # 收尾：把已经排队的行读完（被收掉时也可能还有最后几条）
    while True:
        try:
            kind, line = q.get_nowait()
        except queue.Empty:
            break
        if kind == "out":
            line_s = line.rstrip("\n").rstrip("\r")
            if line_s.strip():
                raw_f.write(line_s + "\n")
                raw_f.flush()
                try:
                    ev = json.loads(line_s)
                except ValueError:
                    ev = None
                if isinstance(ev, dict):
                    attempt_events.append(ev)
                    sid = find_session(ev)
                    if sid:
                        session_id = sid
                    typ = ev.get("type")
                    attempt_last_type = typ
                    last_event_type = typ
                    if typ == "text":
                        part = ev.get("part") if isinstance(ev.get("part"), dict) else {}
                        txt = part.get("text", ev.get("text"))
                        if is_compaction_continue(ev):
                            last_text = ""
                            attempt_stop_finished = False
                        elif isinstance(txt, str) and txt.strip() and not is_synthetic(ev):
                            last_text = txt
                    elif typ in ("step_start", "tool_use"):
                        attempt_stop_finished = False
                    elif typ == "step_finish":
                        part = ev.get("part") if isinstance(ev.get("part"), dict) else {}
                        if isinstance(part.get("tokens"), dict):
                            add_usage(part["tokens"])
                        reason = part.get("reason", ev.get("reason"))
                        if reason == "stop":
                            attempt_stop_finished = True
                    elif typ == "error":
                        blob = json.dumps(ev, ensure_ascii=False)
                        if RL_RE.search(blob):
                            attempt_rl_event = True
                            last_rl_events.append(ev)
                else:
                    plain_out.append(line_s)
        elif kind == "err":
            line_s = line.rstrip("\n").rstrip("\r")
            attempt_stderr_all += line_s + "\n"
            with open(STDERR, "a", encoding="utf-8") as ef:
                ef.write(line_s + "\n")
            if RL_RE.search(line_s):
                attempt_rl_stderr += line_s + "\n"
    try:
        rc = proc.wait(timeout=1)
    except Exception:
        rc = proc.poll()
        if rc is None:
            kill_proc(proc)
            rc = proc.poll()
    current_proc = None
    exit_rc = rc if isinstance(rc, int) and rc > 0 else (1 if rc else 0)
    stop_seen = attempt_stop_finished

    if timed_out:
        say_err("限时 %s 秒到了，收掉 opencode" % tmo_s)
        if last_text:
            write_text(STDOUT, last_text if last_text.endswith("\n") else last_text + "\n")
        write_usage()
        sys.exit(124)

    if free_limited and not attempt_stop_finished:
        rate_limited_any = True
        exhausted = True
        free_out = True
        last_rl_stderr = free_line
        try:
            with open(RATELIMIT, "a", encoding="utf-8") as f:
                f.write("%s %s\n" % (int(now_epoch()), free_line[:500]))
        except OSError:
            pass
        break
    if silent:
        say_err("开跑 %d 秒一个字都没有，收掉了，不算做成" % int(silent_s))
        write_engine_fault("上游故障", "opencode 开跑 %d 秒没有任何输出" % int(silent_s))
        raw_f.close()
        write_usage()
        sys.exit(1)

    # 判断这次是不是撞了限流：error 事件明说 429；或者进程没做成且 stderr 里有 429
    succeeded_attempt = bool(last_text) and last_event_type != "error" and attempt_last_type != "error"
    attempt_rl = attempt_rl_event
    if (not attempt_rl) and attempt_rl_stderr and not (succeeded_attempt and attempt_stop_finished):
        attempt_rl = True

    if attempt_rl:
        rate_limited_any = True
        if attempt_rl_stderr:
            last_rl_stderr = attempt_rl_stderr
        detail = (attempt_rl_stderr or json.dumps(attempt_events[-1] if attempt_events else {}, ensure_ascii=False)).strip()
        try:
            with open(RATELIMIT, "a", encoding="utf-8") as f:
                f.write("%s %s\n" % (int(now_epoch()), detail[:500]))
        except OSError:
            pass
        if succeeded_attempt and attempt_stop_finished:
            # 撞过限流但这一轮最后还是做成了：留下 ratelimit.txt，照做成算，不再重跑
            break
        if retries_done < MAX_RETRIES:
            delay = retry_base * (2 ** retries_done)
            remaining = deadline - time.monotonic()
            if delay <= remaining - 0.2:
                say_err("撞到限流（429），%.1f 秒后用 -s 接着跑（第 %d 次）" % (delay, retries_done + 1))
                time.sleep(delay)
                retries_done += 1
                continue
        exhausted = True
        break

    # 正常结束（或看到 stop 后超时收掉，按做成算）
    if hung_after_stop:
        say_err("回复完 %s 秒进程还没退，收掉了，按做成算" % (exit_grace if exit_grace != int(exit_grace) else int(exit_grace)))
    break

if exhausted:
    if free_out:
        say_err("免费额度用完了（按这台机器算），不干等；写 cooldown 和 quota-exhausted.txt")
    else:
        say_err("连续限流（429），最多接了 %d 次仍不行；写 cooldown 和 quota-exhausted.txt" % MAX_RETRIES)
    now = now_epoch()
    recover = parse_recovery(last_rl_events, last_rl_stderr, now)
    if recover is None:
        if free_out:
            streak, delay, recover = bump_free_streak(now)
            why = "免费额度用完（按机器算，UTC 当日第 {} 次，{}后重试）".format(streak, backoff_text(delay))
        else:
            recover = int(now + 3600)
            why = "限流，一小时后重试"
    else:
        why = "限流，到点恢复"
    try:
        write_text(COOLDOWN, "%d %s\n" % (recover, why))
    except OSError:
        pass
    try:
        write_text(QUOTA, ("opencode %s；恢复时刻 %d。\n" % (why, recover)) if free_out else
                   "opencode 被限流（429），最多接 %d 次仍不行；恢复时刻 %d（%s）。\n" % (MAX_RETRIES, recover, why))
    except OSError:
        pass
    raw_f.close()
    write_usage()
    sys.exit(75)

# 没走到正常收尾（step_finish 且 reason=stop）就带着错误码退了：不算做成，退出码原样带回。说过几句话也不算
if exit_rc and not stop_seen:
    say_err("opencode 中途退出，退出码 %d，不算做成" % exit_rc)
    said = last_text or "\n".join(plain_out)
    if said.strip():
        write_text(STDOUT, said if said.endswith("\n") else said + "\n")
    if last_event_type == "error":   # 上游回 404/401/502 时 opencode 就是带着错误码退的：这一条也要明说，泵才不会只当成“一步没干就退”
        note_engine_fault(attempt_events)
    raw_f.close()
    write_usage()
    sys.exit(exit_rc)
if last_event_type == "error":
    say_err("最后一个是 error 事件，不算做成。请看 raw.ndjson 和 stderr.txt")
    note_engine_fault(attempt_events)
    raw_f.close()
    write_usage()
    sys.exit(1)
if not last_text.strip():
    say_err("opencode 没有返回报告（没有非空的 text 事件），不算做成")
    note_engine_fault((), read_text_file(STDERR))
    raw_f.close()
    write_usage()
    sys.exit(1)
write_text(STDOUT, last_text if last_text.endswith("\n") else last_text + "\n")
raw_f.close()
write_usage()
mark_free_streak_ok(now_epoch())
sys.exit(0)
