#!/usr/bin/env python3
"""工厂场所盘点：探测、规则推标签、登记、授权记录。被 scripts/fac 的 resources 调用，也直接 python3 跑。

Input:  ~/.config/factory/ 的 places（一行一处：<名> <类型> <连接方式> [选项]）、hosts（旧，每行当一个 host）、
        cloud-slots（旧，每行当一个云端位）、migrate、policy；scripts/places/rules（规则表）
Output: 场所表、工人表、批处理额度、没记录的授权项；--grant 写授权；探测缓存写 ~/.config/factory/probe/<场所>
Pos:    调度改造第 1 步：只盘点、探测、规则、登记和授权，不做派工决定。接法细节见 scripts/places/README.md
"""
import concurrent.futures as cf
import json
import os
import re
import shlex
import subprocess
import sys
import time

CFG = os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "factory")
HERE = os.path.dirname(os.path.abspath(__file__))
STATIC_TTL = 24 * 3600   # 静态项缓存 24 小时：工具、核数、系统、总内存
DYNAMIC_TTL = 2 * 60     # 动态项缓存 2 分钟：空闲内存、磁盘、steal、网络、负载
COOLDOWN = 5 * 60        # 连不上冷却 5 分钟
PROBE_TIMEOUT = 12       # 每处 12 秒超时（含 ssh 握手；远端脚本本身控制在几秒内）
MARK = "FACPROBE1"
TYPES = ("local", "host", "shared", "devin-box", "devin-agent", "batch", "ci")

# 远端探测脚本：先补 PATH（非交互 ssh 不带 ~/.local/bin），逐个工具真跑一遍，最后输出一行 FACPROBE1 键=值。
# 只输出一行带标记的：登录欢迎语混进来也认得出来。键值里不出空格（值内部用逗号和下划线）。
PROBE_SH = r'''
export PATH="$HOME/.local/bin:$HOME"/fac/tools/*/bin:"$PATH"
kv() { printf ' %s=%s' "$1" "$2"; }
have() { command -v "$1" >/dev/null 2>&1 && echo yes || echo no; }
runok() { command -v "$1" >/dev/null 2>&1 && "$@" >/dev/null 2>&1 && echo ok || echo no; }
os=linux; arch=$(uname -m 2>/dev/null || echo '?')
case "$(uname -s 2>/dev/null)" in Darwin*) os=macos;; esac
if [ "$os" = macos ]; then
  cpu=$(sysctl -n hw.ncpu 2>/dev/null || echo 0); memtot=$(($(sysctl -n hw.memsize 2>/dev/null || echo 0)/1073741824))
else
  cpu=$(nproc 2>/dev/null || echo 0); memtot=$(awk '/MemTotal/{printf "%d", $2/1048576}' /proc/meminfo 2>/dev/null || echo 0)
fi
if [ "$os" = macos ]; then
  psize=$(sysctl -n vm.pagesize 2>/dev/null || sysctl -n hw.pagesize 2>/dev/null || echo 4096)
  freep=$(vm_stat 2>/dev/null | awk '/^Pages free:/{gsub(/\./,"",$3); print $3+0}')
  inact=$(vm_stat 2>/dev/null | awk '/^Pages inactive:/{gsub(/\./,"",$3); print $3+0}')
  case "$psize" in ''|*[!0-9]*) psize=4096;; esac
  case "$freep" in ''|*[!0-9]*) freep=0;; esac
  case "$inact" in ''|*[!0-9]*) inact=0;; esac
  memfree=$(( (freep+inact)*psize/1073741824 ))
else
  memfree=$(awk '/MemAvailable/{printf "%d", $2/1048576}' /proc/meminfo 2>/dev/null || echo 0)
fi
diskfree=$(df -k "$HOME" 2>/dev/null | awk 'NR==2{printf "%d", $4/1048576}' || echo 0)
if [ "$os" = macos ]; then
  load1=$(sysctl -n vm.loadavg 2>/dev/null | awk '{print $2}')
else
  load1=$(awk '{print $1}' /proc/loadavg 2>/dev/null || echo '')
fi
loadfree=$(awk -v c="$cpu" -v l="$load1" 'BEGIN{ if (l=="" || l+0!=l) l=c; x=c-l; if (x<0) x=0; printf "%.1f", x }' 2>/dev/null || echo 0)
yieldfree=ok
if [ -n "${FAC_YIELD:-}" ]; then
  if command -v pgrep >/dev/null 2>&1; then
    if pgrep -f "$FAC_YIELD" >/dev/null 2>&1; then yieldfree=no; else yieldfree=ok; fi
  else
    yieldfree=no
  fi
fi
steal=0
if [ -r /proc/stat ]; then
  read c1 rest < /proc/stat; set -- $rest; s1=$8; t1=0; for x in $@; do t1=$((t1+x)); done; sleep 1
  read c2 rest < /proc/stat; set -- $rest; s2=$8; t2=0; for x in $@; do t2=$((t2+x)); done
  [ $((t2-t1)) -gt 0 ] && steal=$(( (s2-s1)*100/(t2-t1) ))
fi
net=no
if command -v curl >/dev/null 2>&1; then
  netout=$(
    for u in https://pypi.org https://registry.npmjs.org https://github.com; do
      (curl -s -o /dev/null -m 2 -w '%{http_code}' "$u" 2>/dev/null | grep -qE '^[23]' && echo ok) &
    done
    wait
  )
  case "$netout" in *ok*) net=ok;; esac
fi
printf 'FACPROBE1'
kv os "$os"; kv arch "$arch"; kv cpu "$cpu"; kv memtot "$memtot"; kv memfree "$memfree"; kv diskfree "$diskfree"; kv steal "$steal"; kv net "$net"; kv loadfree "$loadfree"; kv yieldfree "$yieldfree"
chrome=no
for c in chrome google-chrome chromium chromium-browser; do
  if command -v "$c" >/dev/null 2>&1 && "$c" --version >/dev/null 2>&1; then chrome=ok; break; fi
done
kv chrome "$chrome"
for t in node npm pnpm mvn uv bwrap; do kv "$t" "$(runok $t --version)"; done
kv docker "$(runok docker info)"
kv java "$(runok java -version)"
kv python3 "$(runok python3 --version)"
kv sandbox-exec "$(have sandbox-exec | sed s/yes/ok/)"
kv claude "$(have claude)"
for w in devin zcode agy codex pi; do kv "cli.$w" "$(have $w)"; done
[ -d "$HOME/fac/ws" ] && kv ws "$(ls "$HOME/fac/ws" 2>/dev/null | wc -l | tr -d ' ')" || kv ws 0
echo
'''.strip()


def remote_cmd(script):
    """探测脚本打包成一行远程命令：base64 后走命令行传（不能从标准输入喂——ssh 写死 -n，stdin 是 /dev/null）。
    解码兼容 macOS（base64 -D）和 Linux（base64 -d）。"""
    import base64
    b64 = base64.b64encode(script.encode("utf-8")).decode("ascii")
    return f"(echo {b64} | base64 -d 2>/dev/null || echo {b64} | base64 -D) | sh"


def rsh(target, script, timeout=PROBE_TIMEOUT):
    """ssh 包装：写死 -n -o BatchMode=yes -o ConnectTimeout=6；脚本放在命令行参数里（-n 下 stdin 是 /dev/null，喂不进去）。
    返回 (退出码, 输出)。超时当连不上。"""
    cmd = ["ssh", "-n", "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", target, remote_cmd(script)]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout
    except (subprocess.TimeoutExpired, OSError):
        return -1, ""


def clean_pty_output(out):
    """script/devin ssh 出来的输出可能带 NUL 和 \\r：解析前去掉。"""
    return (out or "").replace("\x00", "").replace("\r", "")


def rsh_devin_box(session, script, timeout=20):
    """云端位不是普通 ssh 名：走 devin ssh，一定要 pty（没 pty 报 No such device or address），用 script 包一层。
    要拿到子进程的真退出码（问远端登记还在不在靠它）：linux 的 script 不带 -e 一律退出 0，远端已经结束也会被当成还在；
    macOS 自带的 script 本来就带回子进程的退出码，也没有 -e 这个参数。
    macOS 的参数形状不同（script -q /dev/null 命令…），linux 是 script -e -qc 命令 /dev/null。第一次连可能慢，给 20 秒。"""
    inner = "devin ssh " + session + " '" + remote_cmd(script) + "'"
    if sys.platform == "darwin":
        cmd = ["script", "-q", "/dev/null", "devin", "ssh", session, remote_cmd(script)]
    else:
        cmd = ["script", "-e", "-qc", inner, "/dev/null"]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return p.returncode, clean_pty_output(p.stdout)
    except (subprocess.TimeoutExpired, OSError):
        return -1, ""


def parse_probe(output):
    """只认带 FACPROBE1 标记的那一行：解析成 键->值；没有这行、字段不对都返回 None（当连不上）。"""
    line = None
    for x in (output or "").splitlines():
        if x.startswith(MARK):
            line = x
    if not line:
        return None
    facts = {}
    for part in line[len(MARK):].split():
        k, eq, v = part.partition("=")
        if not eq or not re.fullmatch(r"[A-Za-z0-9_.-]+", k):
            return None
        facts[k] = v
    if "os" not in facts or "cpu" not in facts:
        return None
    return facts


def probe_dir():
    d = os.path.join(CFG, "probe")
    os.makedirs(d, exist_ok=True)
    return d


def cache_path(name, conn="", typ=""):
    # 云端位的连接方式就是会话号：同名位换了会话，旧缓存不能接着用
    key = name.replace("/", "_")
    if typ in ("devin-box", "devin-agent") and conn:
        key += "__" + re.sub(r"[^A-Za-z0-9_.-]+", "_", conn)
    return os.path.join(probe_dir(), key)


DYNAMIC_KEYS = {"memfree", "diskfree", "steal", "net", "loadfree", "yieldfree", "ws"}

# 自检专用口子：FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" 把本机这四项读数钉成给的数，
# 自检的结论只取决于钉的数，不取决于跑自检那台机器忙不忙。平时不设。四个键要给全、值要是非负数，写错直接报错，不悄悄退回真读数。
SELF_LOCAL_KEYS = ("cpu", "memtot", "memfree", "loadfree")


def self_local_pin():
    """本机探测的钉值。没设 FAC_SELF_LOCAL 就是空字典，探测照常读真机器。"""
    raw = (os.environ.get("FAC_SELF_LOCAL") or "").strip()
    if not raw:
        return {}
    pin = {}
    for part in raw.split():
        k, eq, v = part.partition("=")
        if not eq or k not in SELF_LOCAL_KEYS or not re.fullmatch(r"\d+(?:\.\d+)?", v):
            raise ValueError("FAC_SELF_LOCAL 只认 cpu/memtot/memfree/loadfree=非负数，收到：" + part)
        pin[k] = v
    if sorted(pin) != sorted(SELF_LOCAL_KEYS):
        raise ValueError("FAC_SELF_LOCAL 四个键要给全，缺：" + "、".join(k for k in SELF_LOCAL_KEYS if k not in pin))
    return pin


def split_facts(facts):
    """探测事实拆成静态/动态两份：静态一天内不重复采信，动态两分钟一刷。"""
    static, dynamic = {}, {}
    for k, v in (facts or {}).items():
        if k == "type":
            continue
        if k in DYNAMIC_KEYS:
            dynamic[k] = v
        else:
            static[k] = v
    return static, dynamic


def normalize_cache(data):
    """兼容老的整份缓存：按键拆成两份；合并视图仍放 facts，给工人在哪里、health 这类只读调用用。"""
    if not isinstance(data, dict):
        return None
    d = dict(data)
    if d.get("state") != "ok":
        return d
    if "static" not in d or "dynamic" not in d:
        st, dy = split_facts(d.get("facts") or {})
        ts = d.get("ts", 0)
        d["static"] = st
        d["dynamic"] = dy
        d["static_ts"] = d.get("static_ts", ts)
        d["dynamic_ts"] = d.get("dynamic_ts", ts)
    d["facts"] = dict(d.get("static") or {}, **(d.get("dynamic") or {}))
    return d


def read_cache(name, conn="", typ=""):
    try:
        with open(cache_path(name, conn, typ), encoding="utf-8") as f:
            return normalize_cache(json.load(f))
    except (OSError, ValueError):
        return None


def write_cache(name, data, conn="", typ=""):
    # 先写临时文件再换名：探测被打断时，读者不会拿到半份 JSON
    path = cache_path(name, conn, typ)
    tmp = path + ".tmp-" + str(os.getpid())
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False)
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass


def net_probe():
    """本机网络探测：优先走 curl（自检能用替身拦住，不真联网）；没有 curl 才用 urllib。"""
    import shutil
    urls = ("https://pypi.org", "https://registry.npmjs.org", "https://github.com")
    curl = shutil.which("curl")
    if curl:
        def one(u):
            try:
                p = subprocess.run([curl, "-s", "-o", "/dev/null", "-m", "2", "-w", "%{http_code}", u],
                                   capture_output=True, text=True, timeout=3)
                return bool(re.fullmatch(r"[23]\d\d", (p.stdout or "").strip()))
            except (OSError, subprocess.TimeoutExpired):
                return False
        with cf.ThreadPoolExecutor(max_workers=len(urls)) as ex:
            return "ok" if any(ex.map(one, urls)) else "no"
    for u in urls:
        try:
            import urllib.request
            if urllib.request.urlopen(u, timeout=2).status < 400:
                return "ok"
        except (OSError, Exception):
            pass
    return "no"


def local_facts(yield_pat=""):
    """本机探测：同一套键，直接跑不出网探测的本地版（net 照探）。"""
    import shutil
    facts = {"os": "macos" if sys.platform == "darwin" else "linux", "arch": os.uname().machine}
    facts["cpu"] = str(os.cpu_count() or 0)

    def cmd_out(args):
        try:
            return subprocess.run(args, capture_output=True, text=True, timeout=5).stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            return ""

    if sys.platform == "darwin":
        try:
            c = cmd_out(["sysctl", "-n", "hw.ncpu"])
            if c:
                facts["cpu"] = str(int(float(c)))
            membytes = int(float(cmd_out(["sysctl", "-n", "hw.memsize"]) or "0"))
            facts["memtot"] = str(membytes // 1073741824)
            psize = int(float(cmd_out(["sysctl", "-n", "vm.pagesize"]) or cmd_out(["sysctl", "-n", "hw.pagesize"]) or "4096"))
            vm = cmd_out(["vm_stat"])
            freep = int(re.search(r"Pages free:\s+(\d+)", vm).group(1)) if re.search(r"Pages free:\s+(\d+)", vm) else 0
            inact = int(re.search(r"Pages inactive:\s+(\d+)", vm).group(1)) if re.search(r"Pages inactive:\s+(\d+)", vm) else 0
            facts["memfree"] = str((freep + inact) * psize // 1073741824)
        except (ValueError, AttributeError):
            facts.setdefault("memtot", "0"); facts.setdefault("memfree", "0")
    else:
        try:
            with open("/proc/meminfo") as f:
                mi = f.read()
            facts["memtot"] = str(int(int(re.search(r"MemTotal:\s+(\d+)", mi).group(1)) / 1048576))
            facts["memfree"] = str(int(int(re.search(r"MemAvailable:\s+(\d+)", mi).group(1)) / 1048576))
        except (OSError, AttributeError):
            facts.setdefault("memtot", "0"); facts.setdefault("memfree", "0")
    try:
        st = os.statvfs(os.path.expanduser("~"))
        facts["diskfree"] = str(int(st.f_bavail * st.f_frsize / 1073741824))
    except OSError:
        facts["diskfree"] = "0"
    facts["steal"] = "0"
    try:
        load1 = os.getloadavg()[0]
        free = max(0.0, float(facts.get("cpu") or 0) - load1)
        facts["loadfree"] = str(int(free)) if free == int(free) else f"{free:.1f}"
    except (OSError, AttributeError, ValueError):
        facts["loadfree"] = "0"
    facts["yieldfree"] = "ok"
    if yield_pat:
        pgrep = shutil.which("pgrep")
        if not pgrep:
            facts["yieldfree"] = "no"
        else:
            try:
                facts["yieldfree"] = "no" if subprocess.run([pgrep, "-f", yield_pat], capture_output=True, timeout=5).returncode == 0 else "ok"
            except (OSError, subprocess.TimeoutExpired):
                facts["yieldfree"] = "no"
    chrome = "no"
    for c in ("chrome", "google-chrome", "chromium", "chromium-browser"):
        exe = shutil.which(c)
        if exe:
            try:
                if subprocess.run([exe, "--version"], capture_output=True, timeout=5).returncode == 0:
                    chrome = "ok"; break
            except (OSError, subprocess.TimeoutExpired):
                pass
    facts["chrome"] = chrome
    for t, args in (("node", ["--version"]), ("npm", ["--version"]), ("pnpm", ["--version"]), ("java", ["-version"]),
                    ("mvn", ["--version"]), ("python3", ["--version"]), ("uv", ["--version"]), ("docker", ["info"]),
                    ("bwrap", ["--version"]), ("sandbox-exec", [])):
        exe = shutil.which(t)
        ok = False
        if exe and args:
            try:
                ok = subprocess.run([exe, *args], capture_output=True, timeout=5).returncode == 0
            except (OSError, subprocess.TimeoutExpired):
                ok = False
        elif exe:
            ok = True
        facts[t] = "ok" if ok else "no"
    facts["claude"] = "yes" if shutil.which("claude") else "no"
    for w in ("devin", "zcode", "agy", "codex", "pi"):
        facts["cli." + w] = "yes" if shutil.which(w) else "no"
    facts["net"] = net_probe()
    facts.update(self_local_pin())   # 自检钉了本机容量就用钉的数
    return facts


def yield_pattern(place):
    """shared 这类共用机器可在 places 选项里写 yield=<进程模式>：模式有进程在跑就要让路。"""
    for opt in place.get("opts") or []:
        if opt.startswith("yield="):
            return opt[len("yield="):]
    return ""


def probe_script(place):
    pat = yield_pattern(place)
    return ("FAC_YIELD=" + shlex.quote(pat) + "\n" + PROBE_SH) if pat else PROBE_SH


def probe_place(place, fresh=False, now=time.time):
    """探一处：静态/动态两份缓存各自看时效；连不上记冷却。返回 {state, facts, static, dynamic, ts...}"""
    name, typ, conn = place["name"], place["type"], place["conn"]
    nowt = now()
    if typ in ("batch", "ci"):
        # 批处理和 ci 不是机器，不探测；不留探测时间，免得表里像刚探过。批处理额度只是一行事实，调度拿来硬过滤。
        facts = {"type": typ}
        if typ == "batch":
            try:
                txt = subprocess.run([conn, "usage"], capture_output=True, text=True, timeout=8).stdout
                hit = re.search(r"Current balance:\s*([0-9.]+)", txt)
                if hit:
                    facts["balance"] = hit.group(1)
            except (OSError, subprocess.SubprocessError):
                pass
        return {"state": "ok", "facts": facts, "ts": nowt, "static": {}, "dynamic": {}}
    if typ == "devin-agent":
        # 派 Devin 会话的逻辑位不按 ssh 名探：它不是一个 ssh 地址；能不能用由占用账和云端扩展判断。
        return {"state": "ok", "ts": nowt, "type": typ,
                "facts": {"type": typ, "cpu": "4", "memtot": "16", "memfree": "16", "loadfree": "4", "steal": "0", "yieldfree": "ok"},
                "static": {"cpu": "4", "memtot": "16"}, "dynamic": {"memfree": "16", "loadfree": "4", "steal": "0", "yieldfree": "ok"},
                "static_ts": nowt, "dynamic_ts": nowt}
    raw_cached = read_cache(name, conn, typ)
    if raw_cached and raw_cached.get("state") == "unreachable" and nowt - raw_cached.get("ts", 0) < COOLDOWN:
        return dict(raw_cached, state="cooldown")
    cached = None if fresh else raw_cached
    static_fresh = dynamic_fresh = False
    if cached:
        if cached.get("state") == "ok":
            static_fresh = nowt - cached.get("static_ts", 0) < STATIC_TTL
            dynamic_fresh = nowt - cached.get("dynamic_ts", 0) < DYNAMIC_TTL
            if static_fresh and dynamic_fresh:
                return cached
    script = probe_script(place)
    if typ == "local":
        facts = local_facts(yield_pattern(place))
    elif typ == "devin-box":
        rc, out = rsh_devin_box(conn, script)
        facts = parse_probe(out) if rc >= 0 else None
    else:
        rc, out = rsh(conn, script)
        facts = parse_probe(out) if rc >= 0 else None
    if facts is None:
        data = {"state": "unreachable", "ts": nowt, "type": typ, "facts": {}}
        write_cache(name, data, conn, typ)
        return data
    probed_static, dynamic = split_facts(facts)
    if cached and cached.get("state") == "ok" and static_fresh:
        static = dict(cached.get("static") or {})
        static_ts = cached.get("static_ts", nowt)
    else:
        static = probed_static
        static_ts = nowt
    merged = dict(static, **dynamic)
    data = {"state": "ok", "ts": nowt, "type": typ, "facts": merged,
            "static": static, "dynamic": dynamic, "static_ts": static_ts, "dynamic_ts": nowt}
    write_cache(name, data, conn, typ)
    return data


def read_places():
    """登记：places 一行一处 <名> <类型> <连接方式> [选项…]；兼容旧文件：hosts 每行当 host、cloud-slots 每行当 devin-box 云端位。"""
    out = []
    def add(name, typ, conn, *opts):
        out.append({"name": name, "type": typ, "conn": conn, "opts": list(opts)})
    p = os.path.join(CFG, "places")
    if os.path.isfile(p):
        with open(p, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                parts = line.split()
                if len(parts) >= 3 and parts[1] in TYPES:
                    add(parts[0], parts[1], parts[2], *parts[3:])
    h = os.path.join(CFG, "hosts")
    if os.path.isfile(h):
        with open(h, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                hn = line.split()[0]
                if hn and not any(x["name"] == hn for x in out):
                    add(hn, "host", hn)
    c = os.path.join(CFG, "cloud-slots")
    if os.path.isfile(c):
        with open(c, encoding="utf-8") as f:
            for i, line in enumerate(f, 1):
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                parts = line.split()
                nm = parts[0]
                sess = parts[1] if len(parts) > 1 else nm   # 会话号在第二列（形如 devin-<32位十六进制>）
                if not any(x["name"] == nm for x in out):
                    add(nm, "devin-box", sess)
    return out


def read_rules(path=None):
    """规则表：一行「标签<TAB>条件」；条件是 | 分股、逗号分隔的 键<比较>值。"""
    path = path or os.path.join(HERE, "places", "rules")
    rules = []
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                parts = re.split(r"\s+", line, maxsplit=1)
                if len(parts) != 2:
                    continue
                label, cond = parts
                arms = []
                for arm in cond.split("|"):
                    install = arm.lstrip().startswith("+")
                    if install:
                        arm = arm.lstrip()[1:]
                    checks = []
                    for c in arm.split(","):
                        m = re.fullmatch(r"([A-Za-z0-9_.]+)(>=|<=|!=|=|>|<)([A-Za-z0-9_.-]+)", c.strip())
                        if m:
                            checks.append((m.group(1), m.group(2), m.group(3)))
                    if checks:
                        arms.append((checks, install))
                if arms:
                    rules.append((label, arms))
    except OSError:
        pass
    return rules


def num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def check_one(facts, key, op, want):
    have = facts.get(key)
    if have is None:
        return False
    hn, wn = num(have), num(want)
    if hn is not None and wn is not None and op not in ("=", "!="):
        return {">=": hn >= wn, "<=": hn <= wn, ">": hn > wn, "<": hn < wn}[op]
    if op == "=":
        return have == want
    if op == "!=":
        return have != want
    if hn is not None and wn is not None:
        return {">=": hn >= wn, "<=": hn <= wn, ">": hn > wn, "<": hn < wn}[op]
    return False


def eval_rules(facts, rules):
    """按事实推标签。返回 (能接标签, {不能接标签: 差哪一条的简述})。
    不带 + 的几股是“已经能跑”的或；+ 开头的是“可装”股，只差装东西时写“没装，可装”。"""
    yes, miss = [], {}
    for label, arms in rules:
        direct = [checks for checks, install in arms if not install]
        installable = [checks for checks, install in arms if install]
        if any(not [c for c in checks if not check_one(facts, *c)] for checks in direct):
            yes.append(label)
            continue
        if any(not [c for c in checks if not check_one(facts, *c)] for checks in installable):
            miss[label] = "没装，可装"
            continue
        parts = []
        if direct:
            for key, op, want in [c for c in direct[0] if not check_one(facts, *c)]:
                parts.append(human_miss(label, key, op, want, facts.get(key, "没探到")))
        blocked = []
        for checks in installable:
            # 可装股第一项是“工具确实没装”的前提；前提都不合（比如工具已装但资源不够），这股不用解释。
            if not checks or not check_one(facts, *checks[0]):
                continue
            for key, op, want in [c for c in checks if not check_one(facts, *c)]:
                text = human_miss(label, key, op, want, facts.get(key, "没探到"))
                if text not in blocked and text not in parts:
                    blocked.append(text)
        if blocked:
            parts.append("装不了：" + "、".join(blocked))
        miss[label] = "、".join(parts) or "条件不够"
    return yes, miss


def read_migrate():
    """migrate 每行 <工人> <场所类型或名字|*> <自动|先问|不许>。返回 {工人: 决定}（* 行兜底）。"""
    out = {}
    p = os.path.join(CFG, "migrate")
    if os.path.isfile(p):
        with open(p, encoding="utf-8") as f:
            for line in f:
                parts = line.split()
                if len(parts) >= 3 and not line.startswith("#"):
                    out.setdefault(parts[0], {})[parts[1]] = parts[2]
    return out


def migrate_decision(decisions, typ, name):
    """授权判定：任何合用行说“不许”就先否掉；其余按名字 > 类型 > * 取最具体的一行。"""
    dec = decisions or {}
    hit = [dec[k] for k in (name, typ, "*") if k in dec]
    if "不许" in hit:
        return "不许"
    for k in (name, typ, "*"):
        if k in dec:
            return dec[k]
    return None


def read_policy():
    out = {}
    p = os.path.join(CFG, "policy")
    if os.path.isfile(p):
        with open(p, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if "=" in line and not line.startswith("#"):
                    k, v = line.split("=", 1)
                    out[k.strip()] = v.strip().split("#", 1)[0].strip()
    return out


WORKERS = ("devin", "zcode", "agy", "codex", "pi")
POLICY_KEYS = ("code-to-devin-cloud", "code-to-colab", "code-to-kaggle", "devin-box-as-machine")


def workers_seen(probed):
    """探到装了的工人（缓存的探测结果也算）。"""
    seen = set()
    for r in (probed or {}).values():
        facts = r.get("facts") or {}
        for w in WORKERS:
            if facts.get("cli." + w) == "yes":
                seen.add(w)
    return seen


def cached_probe_results(places):
    """只读缓存不新探：给 health 这类不想等探测的调用用。"""
    out = {}
    for p in places:
        c = read_cache(p["name"], p.get("conn", ""), p.get("type", ""))
        if c:
            out[p["name"]] = c
    return out


def missing_grants(places, probed=None):
    """还没有记录的授权项，一项一行带建议值。只问哪里探到装了的工人（没装的不烦用户）；policy 的四个键照列。"""
    if probed is None:
        probed = cached_probe_results(places)
    seen = workers_seen(probed)
    mig, pol = read_migrate(), read_policy()
    out = []
    for w in WORKERS:
        if seen and w not in seen:
            continue
        if w not in mig or not any(v in ("自动", "先问", "不许") for v in mig[w].values()):
            out.append(("migrate", f"{w} * 先问", f"工人 {w} 能不能迁移到别的场所（建议先问）"))
    for k in POLICY_KEYS:
        if k not in pol:
            out.append(("policy", f"{k}=no", f"{k}（建议先 no，问过再改）"))
    return out


def inline_comment(line):
    """配置行尾 `# …` 注释：替换授权时保留。"""
    m = re.search(r"\s+#.*$", line)
    return m.group(0) if m else ""


def write_grant(kv):
    """--grant <键>=<值>：带 = 的写 policy；三段（工人 场所 决定）写 migrate。值不合法不写。返回写进哪个文件。"""
    os.makedirs(CFG, exist_ok=True)
    if "=" in kv:
        k, v = (x.strip() for x in kv.split("=", 1))
        if k not in POLICY_KEYS or v not in ("yes", "no"):
            return None
        normalized = f"{k}={v}"
        p = os.path.join(CFG, "policy")
        lines = []
        if os.path.isfile(p):
            with open(p, encoding="utf-8") as f:
                lines = f.read().splitlines()
        done = False
        for i, line in enumerate(lines):
            if line.split("=")[0].strip() == k:
                lines[i] = normalized + inline_comment(line)
                done = True
        if not done:
            lines.append(normalized)
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return "policy"
    parts = kv.split()
    if len(parts) == 3 and parts[0] in WORKERS and parts[2] in ("自动", "先问", "不许"):
        normalized = " ".join(parts)
        p = os.path.join(CFG, "migrate")
        lines = []
        if os.path.isfile(p):
            with open(p, encoding="utf-8") as f:
                lines = f.read().splitlines()
        done = False
        for i, line in enumerate(lines):
            lp = line.split()
            if len(lp) >= 2 and lp[0] == parts[0] and lp[1] == parts[1]:
                lines[i] = normalized + inline_comment(line)
                done = True
        if not done:
            lines.append(normalized)
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return "migrate"
    return None


def probe_all(places, fresh=False):
    """并行探测，每处 12 秒超时；多处并行，整体不随着处数线性变长。"""
    out = {}
    if not places:
        return out
    with cf.ThreadPoolExecutor(max_workers=min(8, len(places))) as ex:
        futs = {ex.submit(probe_place, p, fresh): p for p in places}
        for fut in cf.as_completed(futs, timeout=None):
            p = futs[fut]
            try:
                out[p["name"]] = fut.result()
            except Exception as e:
                out[p["name"]] = {"state": "unreachable", "facts": {}, "ts": time.time(), "error": type(e).__name__}
    return out


def batch_rows():
    """批处理额度：本机有 CLI 就列；余额能查的查，查不到写“要在网页看”。"""
    import shutil
    rows = []
    for name in ("colab", "kaggle"):
        exe = shutil.which(name)
        if not exe:
            rows.append((name, "本机没装 CLI"))
            continue
        if name == "colab":
            try:
                p = subprocess.run([exe, "usage"], capture_output=True, text=True, timeout=10)
                txt = p.stdout or ""
                bal = re.search(r"Current balance:\s*([0-9.]+)", txt)
                rate = re.search(r"Usage rate:\s*([0-9.]+)", txt)
                act = re.search(r"Active assignments:\s*(\d+)", txt)
                if bal:
                    rows.append((name, f"余额 {bal.group(1)} 单元，每小时 {rate.group(1) if rate else '?'}，{act.group(1) if act else '?'} 个在跑"))
                else:
                    rows.append((name, "要在网页看"))
            except (OSError, subprocess.TimeoutExpired):
                rows.append((name, "要在网页看"))
        else:
            rows.append((name, "GPU 周额度：要在网页看"))
    return rows


def dw(s):
    """显示宽度：中文等宽字符占 2 格。"""
    import unicodedata
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in str(s))


def pad(s, width):
    s = str(s)
    return s + " " * (width - dw(s) + 2)


def clip(s, width):
    if dw(s) <= width:
        return str(s)
    out = ""
    for c in str(s):
        if dw(out + c) + 1 > width:
            break
        out += c
    return out + "…"


def fmt_probe_clock(ts):
    """探测时间：当天只写时分，隔天带月日，表格里一眼看得出是不是旧数据。"""
    try:
        lt = time.localtime(float(ts))
    except (TypeError, ValueError, OSError):
        return "-"
    today = time.localtime()
    if (lt.tm_year, lt.tm_mon, lt.tm_mday) == (today.tm_year, today.tm_mon, today.tm_mday):
        return time.strftime("%H:%M", lt)
    return time.strftime("%m-%d %H:%M", lt)


def probe_cell(r):
    """表格的探测时间列：动态/静态各一个时刻。"""
    st, dy = r.get("static_ts"), r.get("dynamic_ts")
    if not st or not dy:
        return "-"
    return fmt_probe_clock(dy) + "/" + fmt_probe_clock(st)


# 差因写成人话：键 → 含义。够不着的默认写法兜底
HUMAN = {
    "node": "Node 不能跑", "java": "Java 不能跑", "docker": "Docker 不能跑（docker info 不通，不自动装）",
    "python3": "python3 不能跑", "memfree": "空闲内存不够", "diskfree": "磁盘剩余不够", "net": "出不了网",
    "cpu": "核数不够", "loadfree": "空闲核不够", "chrome": "没有能跑的 Chrome、也不是带桌面的 macOS",
    "os": "系统不对", "steal": "被宿主机收走的 CPU 太多", "type": "场所类型不符",
}


def human_value(v):
    return {"macos": "macOS", "linux": "Linux", "ok": "能跑", "yes": "有", "no": "没有"}.get(str(v), str(v))


def human_miss(label, key, op, want, have):
    """差因一律写人话：不出现 net=ok、cli.devin=yes 这种键值碎片。"""
    if key == "chrome":
        return "没有能跑的 Chrome，也不是带桌面的 macOS"
    if key.startswith("cli."):
        w = key[len("cli."):]
        return f"{w} 不在 PATH" if have == "no" else f"{w} 没探到"
    if key.startswith("perm.worker."):
        w = key[len("perm.worker."):]
        return f"没授权 {w} 自动迁移到这个场所"
    if key == "net":
        return "出不了网" if have != "没探到" else "没探到网络"
    if key == "yieldfree":
        return "让路进程在跑" if have == "no" else "没探到让路信号"
    base = HUMAN.get(key, f"{key} 不够")
    if key in ("memfree", "diskfree", "cpu", "loadfree", "steal"):
        return f"{base}（要 {op}{want}，此刻 {have}）"
    if key in ("node", "java", "docker", "python3"):
        return base if have == "no" else f"{base}（此刻 {have}）"
    if key in ("os", "type"):
        return f"{base}（要 {human_value(want)}，此刻 {human_value(have)}）"
    return f"{base}（要 {human_value(want)}，此刻 {human_value(have)}）"


def render_now(places, probed, rules):
    """--now：只出场所表和工人表。按显示宽度对齐（中文 2 格），列间至少两空格，名字超长截断。"""
    lines = ["== 场所"]
    rows = []
    mig = read_migrate()
    for p in places:
        r = probed.get(p["name"], {})
        facts = dict(r.get("facts") or {}, type=p["type"])
        for w in WORKERS:
            facts["perm.worker." + w] = "ok" if migrate_decision(mig.get(w), p["type"], p["name"]) == "自动" else "no"
        if r.get("state") == "ok":
            yes, miss = eval_rules(facts, rules)
            hw = "-" if p["type"] in ("batch", "ci") else f"{facts.get('cpu', '?')}/{facts.get('memtot', '?')}G"
            parts = []
            if p["type"] not in ("batch", "ci"):
                for k, v in sorted(miss.items()):
                    if not k.startswith(("构建", "界面")):
                        continue
                    parts.append(f"{k}：{v}")
            no = "；".join(parts) or "-"
            if facts.get("claude") == "yes" and p["type"] != "local":
                no = ("要核对：远程有 claude 命令；" + no) if no != "-" else "要核对：远程有 claude 命令"
            rows.append((p["name"], p["type"], hw, " ".join(yes) or "-", probe_cell(r), no))
        else:
            st = "冷却中（5 分钟内不再探）" if r.get("state") == "cooldown" else "连不上"
            rows.append((p["name"], p["type"], "-", "-", "-", st))
    heads = ("名字", "类型", "核/内存", "能接", "探测(动/静)", "不能接")
    table = [heads] + rows
    cols = len(heads) - 1
    widths = [max(dw(row[col]) for row in table) for col in range(cols)]   # 最后一列不 padding
    widths[0] = min(widths[0], 16)   # 名字最多 16 格，超了截断
    lines.append("".join(pad(clip(heads[i], widths[i]), widths[i]) for i in range(cols)) + heads[-1])
    for row in rows:
        lines.append("".join(pad(clip(row[i], widths[i]), widths[i]) for i in range(cols)) + row[-1])
    lines.append("== 工人")
    for w in WORKERS:
        where = [p["name"] for p in places if (probed.get(p["name"], {}).get("facts") or {}).get("cli." + w) == "yes"]
        lines.append(f"{w:<14}{('、'.join(where)) if where else '哪里都没探到（没装或 PATH 没补上）'}")
    return "\n".join(lines)


def main(argv):
    if "--grants-missing-count" in argv:
        print(len(missing_grants(read_places())))
        return 0
    fresh = "--fresh" in argv
    if "--grant" in argv:
        i = argv.index("--grant")
        kvs = argv[i + 1:]
        if not kvs:
            print("用法：resources --grant <键>=<值>… 或 --grant '<工人> <场所> <自动|先问|不许>'", file=sys.stderr)
            return 2
        for kv in kvs:
            where = write_grant(kv)
            if not where:
                print(f"写不进去：{kv}。policy 只认 {'、'.join(POLICY_KEYS)}，值 yes/no；migrate 只认工人 {'、'.join(WORKERS)}，决定 自动/先问/不许", file=sys.stderr)
                return 2
            print(f"已写进 {where}：{kv}")
        return 0
    places = read_places()
    if not any(p["type"] == "local" for p in places):
        places.insert(0, {"name": "本机", "type": "local", "conn": "", "opts": []})
    probed = probe_all(places, fresh=fresh)
    rules = read_rules()
    if "--now" in argv:
        print(render_now(places, probed, rules))
        return 0
    # 全量：场所表 + 批处理额度 + 没记录的授权项
    print(render_now(places, probed, rules))
    print("== 批处理额度")
    for name, note in batch_rows():
        print(f"{name:<14}{note}")
    missing = missing_grants(places, probed)
    if missing:
        print("== 还没有记录的授权（一项一行带建议值；用户答完用 fac resources --grant 写进）")
        for where, sug, note in missing:
            print(f"  {sug}    # {note}")
    else:
        print("== 授权都有记录")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
