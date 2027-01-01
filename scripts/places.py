#!/usr/bin/env python3
"""工厂场所盘点：探测、规则推标签、登记、授权记录。被 scripts/fac 的 resources 调用，也直接 python3 跑。

Input:  ~/.config/factory/ 的 places（一行一处：<名> <类型> <连接方式> [选项]；同名不同类型是同一处的几种用法）、
        hosts（旧，每行当一个 host）、migrate、policy（GitHub 中转的有效授权 relay_grant 一处判断：这一行带的时间记号和 policy.ack 里对得上的原话）；
        本机策略开关：config 或环境变量的 FAC_DISABLED_PLACES（停用哪些场所，写名字或类型，local/本机 算本机这处）、
        YCP_BLOCKED_HARNESSES / FAC_BLOCKED_CLIS（本机不许跑哪些 CLI；判断只在 disabled_place_names、is_place_disabled、blocked_local_clis、resolve_blocked_local_harness 四处）；
        scripts/places/rules（规则表）；
        ext/places/<类型>/（场所插件：仓库不认识的类型由本机插件接）
Output: 场所表、工人表、批处理额度、没记录的授权项；--grant 写授权；--status 给 fac health 列插件场所的空着/在用；--space 给 fac health 报磁盘、inode 剩余；
        init <名> [--json] [--apply]：D8 新打工机初始化体检（SSH、基础工具、磁盘/inode、~/fac 可写性、工人 CLI、补齐建议；--apply 只建 ~/fac 目录）；
        探测缓存写 ~/.config/factory/probe/<场所>
Pos:    调度改造第 1 步：只盘点、探测、规则、登记和授权，不做派工决定。接法细节见 scripts/places/README.md
"""
import argparse
import calendar
import concurrent.futures as cf
import json
import math
import os
import re
import shlex
import shutil
import subprocess
import sys
import time


def cfg_dir():
    return os.environ.get("FAC_HOME") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "factory")


CFG = cfg_dir()
HERE = os.path.dirname(os.path.abspath(__file__))
STATIC_TTL = 24 * 3600   # 静态项缓存 24 小时：工具、核数、系统、总内存
DYNAMIC_TTL = 2 * 60     # 动态项缓存 2 分钟：空闲内存、磁盘、steal、网络、负载
COOLDOWN = 5 * 60        # 连不上冷却 5 分钟
FIRST_COOLDOWN = 60      # 第一次、第二次连着探不到只冷却 60 秒
FULL_FAILS = 3           # 连着 3 次探不到才冷却 5 分钟
HEARTBEAT_FRESH_S = 3 * 60   # 占用账里这台机器上的活心跳在最近 3 分钟内更新过，就不算连不上
MASTER_SLOW_NOTE = "主控机太忙，探测慢"
TIMEOUT_ALIVE_NOTE = "探测超时，但上面的活还在动"
PROBE_TIMEOUT = 12       # 每处 12 秒超时（含 ssh 握手；远端脚本本身控制在几秒内）
CONNECT_TIMEOUT = 25     # 场所插件的 connect 备通道：第一次连可能慢
STATUS_TIMEOUT = 10      # 场所插件的 status
MARK = "FACPROBE1"
INIT_MARK = "FACINIT1"   # places.py init 远程体检的标记行（和探测同一趟连接）
INIT_APPLY_MARK = "FACAPPLY1"
BASIC_TOOLS = "git python3 rsync bash timeout".split()   # D8 打工机基础工具；timeout 写进字符串，避开跨平台脚本检查把列表元素当命令


ENV_WARNED = set()


def env_seconds(name, default):
    """秒数环境变量：正的有限数才采信，没设或写错用默认；写错在 stderr 提一次。"""
    raw = (os.environ.get(name) or "").strip()
    if not raw:
        return default
    try:
        v = float(raw)
    except ValueError:
        v = None
    if v is None or not math.isfinite(v) or v <= 0:
        if name not in ENV_WARNED:
            print("{}={} 不是有效秒数，按没设算（默认 {} 秒）".format(name, raw, default), file=sys.stderr)
            ENV_WARNED.add(name)
        return default
    return v


def probe_timeout():
    return env_seconds("FAC_PROBE_TIMEOUT", PROBE_TIMEOUT)


def probe_cooldown():
    cool = env_seconds("FAC_PROBE_COOLDOWN", COOLDOWN)
    timeout = probe_timeout()
    if cool <= timeout:
        key = "FAC_PROBE_COOLDOWN<=FAC_PROBE_TIMEOUT"
        if key not in ENV_WARNED:
            print("FAC_PROBE_COOLDOWN 不能小于等于 FAC_PROBE_TIMEOUT，按超时的两倍 {} 秒算".format(timeout * 2), file=sys.stderr)
            ENV_WARNED.add(key)
        return timeout * 2
    return cool


def duration_text(seconds):
    if seconds % 60 == 0:
        return "{} 分钟".format(int(seconds // 60))
    return "{} 秒".format(int(seconds) if seconds == int(seconds) else seconds)


TYPES = ("local", "host", "shared", "batch", "ci")   # 仓库认识的类型；别的类型要有本机插件 ext/places/<类型>/
TYPE_RE = re.compile(r"[a-z0-9][a-z0-9_.-]*")

# 工具名单，只在这一份：机器探测（远端的 shell、本机的 python）、工人沙箱里的探测（BOX_SH）、规则表的 构建:<工具>、
# 出局原因里的人话，都从它生成或读它。加一样工具只加一行（要说它的事再加规则表里别的标签）。
#   事实里的键  规则表里的名（空：不生成 构建: 标签，只是探）  命令  参数（空：在 PATH 上就算有）  人话  直接股里工具以外还要过的  可装股里“确实没装”以外还要过的（None：没有可装股）
TOOLS = (
    ("node", "node", "node", ("--version",), "Node 不能跑", "memfree>=2", "net=ok,diskfree>=5,memfree>=2"),
    ("npm", "", "npm", ("--version",), "npm 不能跑", "", None),
    ("pnpm", "", "pnpm", ("--version",), "pnpm 不能跑", "", None),
    ("mvn", "", "mvn", ("--version",), "Maven 不能跑", "", None),
    ("uv", "", "uv", ("--version",), "uv 不能跑", "", None),
    ("bwrap", "", "bwrap", ("--version",), "bwrap 不能跑", "", None),
    ("java", "java", "java", ("-version",), "Java 不能跑", "memfree>=3", "net=ok,diskfree>=5,memfree>=3"),
    ("docker", "docker", "docker", ("info",), "Docker 不能跑（docker info 不通，不自动装）", "", None),
    ("python3", "python", "python3", ("--version",), "python3 不能跑", "memfree>=1", None),
    ("sandbox-exec", "", "sandbox-exec", (), "sandbox-exec 没有", "", None),
)
TOOL_KEYS = tuple(t[0] for t in TOOLS)
TOOL_BY_KEY = {t[0]: t for t in TOOLS}
# 标签里的名 → 事实里的键，只在这一处对上：任务书“需要：”、规则表的 构建:<工具> 写的是标签里的名（python），探测事实里的键是命令名（python3）。
# 远程 prepare 核对工具、出局原因里找事实都问 fact_key()，别处不许拿标签的名直接去 facts 里取
TOOL_LABELS = {t[1]: t[0] for t in TOOLS if t[1]}


def fact_key(tool):
    """工具在标签里的名（需要：python）换成探测事实里的键（python3）。认不出的原样带回。"""
    return TOOL_LABELS.get(tool, tool)


def simple_env_file(path):
    """按文本读 KEY=VALUE（不当 shell 执行）：生图配置只看齐不齐，不把密钥内容放进任何输出。"""
    out = {}
    try:
        with open(path, encoding="utf-8") as f:
            for raw in f:
                line = raw.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k, v = k.strip(), v.strip()
                if len(v) >= 2 and v[0] == v[-1] and v[0] in ("'", '"'):
                    v = v[1:-1]
                if re.fullmatch(r"[A-Za-z0-9_]+", k):
                    out[k] = v
    except (OSError, UnicodeDecodeError):
        pass
    return out


def env_pick(data, names):
    for k in names:
        if (data.get(k) or "").strip():
            return data[k].strip()
    return ""


def image_configured():
    """这台主控机配没配生图：只核 image.env 的上游、密钥文件、型号三样齐不齐；密钥内容不读进探测事实。"""
    path = os.path.join(CFG, "image.env")
    if not os.path.isfile(path):
        return False
    data = simple_env_file(path)
    upstream = env_pick(data, ("UPSTREAM", "BASE_URL", "IMAGE_UPSTREAM", "FAC_IMAGE_UPSTREAM", "FAC_IMG_UPSTREAM"))
    key_file = env_pick(data, ("KEY_FILE", "IMAGE_KEY_FILE", "FAC_IMAGE_KEY_FILE", "FAC_IMG_KEY_FILE"))
    models = env_pick(data, ("MODELS", "IMAGE_MODELS", "FAC_IMAGE_MODELS", "FAC_IMG_MODELS", "MODEL", "IMAGE_MODEL", "FAC_IMAGE_MODEL", "FAC_IMG_MODEL"))
    if not upstream or not key_file or not models or not upstream.startswith(("http://", "https://")):
        return False
    key_file = os.path.expanduser(key_file)
    if not os.path.isabs(key_file):
        key_file = os.path.join(os.path.dirname(path), key_file)
    try:
        return os.path.isfile(key_file) and os.path.getsize(key_file) > 0
    except OSError:
        return False


def tool_checks_sh():
    """机器探测和工人沙箱里的探测共用的这一段：每样工具真跑一遍，打 键=ok|no。从工具名单生成，两边不会走散。"""
    return "".join('kv {} "$(runok {} {})"\n'.format(k, c, " ".join(a)) if a else 'kv {} "$(have {} | sed s/yes/ok/)"\n'.format(k, c)
                   for k, _l, c, a, *_ in TOOLS)


def tool_rules():
    """规则表里 构建:<工具> 的几条：直接股是“工具真跑得起来”加门槛；写了可装门槛的多一股“可装”（只差装东西时说“没装，可装”）。"""
    def checks(text):
        return [tuple(m.groups()) for c in text.split(",") if c
                for m in [re.fullmatch(r"([A-Za-z0-9_.]+)(>=|<=|!=|=|>|<)([A-Za-z0-9_.-]+)", c)] if m]
    out = []
    for key, label, _c, _a, _h, need, install in TOOLS:
        if not label:
            continue
        arms = [(checks(key + "=ok" + ("," + need if need else "")), False)]
        if install is not None:
            arms.append((checks(key + "=no," + install), True))
        out.append(("构建:" + label, arms))
    return out


# PATH 怎么补只写在一处（engines/fac-path.sh）：启动脚本 source 它，下面机器探测的远端脚本把它整个内嵌，远程的 runner 也 source 它。
# 工具目录 FAC_TOOLS_DIR 的有效值（环境变量 > 这台机器的 ~/.config/factory/config > 缺省）也只由那份里的 fac_tools_dir 算：这里不另写一份，起个 bash 问它。
# 以前这里自己算、只认环境变量和缺省，全局 config 里写的进不了沙箱缓存的键
PATH_SH = open(os.path.join(HERE, "engines", "fac-path.sh"), encoding="utf-8").read()
# 有效值要进探测那一行（键值里不出空格）：空格、制表、百分号百分号编码，Python 这边 unquote 回来。机器探测的 tools= 和 prepare 的 FACBOXDIR 用同一段
TOOLS_ENC_SH = 'fac_tools_enc() { printf \'%s\' "$1" | sed \'s/%/%25/g; s/ /%20/g; s/\t/%09/g\'; }\n'


def tools_unquote(v):
    from urllib.parse import unquote
    return unquote(v or "")


def tools_dir():
    """FAC_TOOLS_DIR 的有效值（这台机器上的）：环境变量 > 全局 config > 缺省，只由 engines/fac-path.sh 的 fac_tools_dir 算（同 fac 给工人补 PATH 的那一份）。
    这里起个 bash 问它，不另写一份。相对路径按当前目录补全；问不出来返回 None（缓存键不比工具目录）。"""
    rc, out, _err = run_out([shutil.which("bash") or "/bin/bash", "-c", '. "$1"; fac_tools_dir; printf %s "$FAC_TOOLS_DIR"', "fac",
                             os.path.join(HERE, "engines", "fac-path.sh")], PROBE_TIMEOUT)
    v = out.strip() if rc == 0 else ""
    return (v if os.path.isabs(v) else os.path.abspath(v)) if v else None


# 工人沙箱里的探测：叫启动脚本的 --probe 跑这一段，只认带 FACBOX1 的那一行。不补 PATH——工人看得到什么就是什么
# （机器探测补 ~/.local/bin、工具目录是为了找工人 CLI 和工具；工人自己的 PATH 由启动脚本给）。
BOX_SH = (
    'kv() { printf \' %s=%s\' "$1" "$2"; }\n'
    'have() { command -v "$1" >/dev/null 2>&1 && echo yes || echo no; }\n'
    'runok() { command -v "$1" >/dev/null 2>&1 && "$@" >/dev/null 2>&1 && echo ok || echo no; }\n'
    "printf 'FACBOX1'\n" + tool_checks_sh() + "echo\n")
BOX_MARK = "FACBOX1"
BOX_JSON_MARK = "FACBOXJSON"   # 远程驱动 prepare 里的探测结果：标准输出一行 FACBOXJSON {…}，fac run 转手记进缓存
BOX_TIMEOUT = 30       # 启动脚本自己 20 秒封顶（FAC_PROBE_TIMEOUT），这里多留 10 秒给起沙箱
BOX_TTL = 10 * 60      # 沙箱探测结果自己的有效期：起一次沙箱约半秒，排队每 30 秒重估不重探，10 分钟内跨活共用

# 远端探测脚本：先补 PATH（内嵌的 fac-path.sh：非交互 ssh 不带 ~/.local/bin），逐个工具真跑一遍，最后输出一行 FACPROBE1 键=值。
# 只输出一行带标记的：登录欢迎语混进来也认得出来。键值里不出空格（值内部用逗号和下划线）。
PROBE_SH = (PATH_SH + "\nfac_path cli\n" + TOOLS_ENC_SH + r'''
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
# inode 剩余（百分比）。df -i 的列 macOS 和 Linux 不一样，但末尾四列都是 已用、可用、已用百分比、挂载点：从右往左数。
# 文件系统不按 inode 记的（btrfs，或数字是 - 的）当不知道（na），不据此出局。真机出过：磁盘只用 25%，inode 用光 100%
ifree=na
di=$(df -i "$HOME" 2>/dev/null | awk 'END{print $(NF-3), $(NF-2)}')
case "$di" in ''|*[!0-9\ ]*) ;; *) ifree=$(printf '%s\n' "$di" | awk '{ if ($1+$2 > 0) printf "%d", $2*100/($1+$2); else print "na" }');; esac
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
kv os "$os"; kv arch "$arch"; kv cpu "$cpu"; kv memtot "$memtot"; kv memfree "$memfree"; kv diskfree "$diskfree"; kv inodefree "$ifree"; kv steal "$steal"; kv net "$net"; kv loadfree "$loadfree"; kv yieldfree "$yieldfree"
chrome=no
for c in chrome google-chrome chromium chromium-browser; do
  if command -v "$c" >/dev/null 2>&1 && "$c" --version >/dev/null 2>&1; then chrome=ok; break; fi
done
kv chrome "$chrome"
kv tools "$(fac_tools_enc "$FAC_TOOLS_DIR")"   # 远程那边的工具目录按它自己的值算出来的有效值：沙箱缓存的键要比它
kv node_ver "$(command -v node >/dev/null 2>&1 && node --version 2>/dev/null | head -n 1 | tr -d '\r\n ' || true)"   # 缺 node 记空，不报错
cgbin=""
if command -v codegraph >/dev/null 2>&1; then cgbin="$(command -v codegraph)"
elif [ -x "$HOME/.local/bin/codegraph" ]; then cgbin="$HOME/.local/bin/codegraph"
elif [ -x "$HOME/.cargo/bin/codegraph" ]; then cgbin="$HOME/.cargo/bin/codegraph"
fi
if [ -n "$cgbin" ]; then
  cgver="$("$cgbin" --version 2>/dev/null | head -n 1 | tr -d '\r\n\t ' || true)"
  kv codegraph ok; kv codegraph_ver "$cgver"; kv codegraph_version "$cgver"
else
  kv codegraph no; kv codegraph_ver ""; kv codegraph_version ""
fi
'''.lstrip() + tool_checks_sh() + r'''kv claude "$(have claude)"
for w in devin zcode agy codex pi dsh opencode; do kv "cli.$w" "$(have $w)"; done
[ -d "$HOME/fac/ws" ] && kv ws "$(ls "$HOME/fac/ws" 2>/dev/null | wc -l | tr -d ' ')" || kv ws 0
echo
'''.strip())


INIT_SH = PROBE_SH + r'''
printf 'FACINIT1'
for t in git python3 rsync bash timeout; do printf ' %s=%s' "tool.$t" "$(have $t)"; done
fr="$HOME/fac"
if [ -d "$fr" ]; then printf ' facexists=yes'; else printf ' facexists=no'; fi
if [ -d "$fr" ] && [ -w "$fr" ] && [ -x "$fr" ]; then printf ' facroot=yes'; else printf ' facroot=no'; fi
if [ -w "$HOME" ]; then printf ' homew=yes'; else printf ' homew=no'; fi
for d in work out kit; do
  if [ -d "$fr/$d" ] && [ -w "$fr/$d" ] && [ -x "$fr/$d" ]; then printf ' fac.%s=yes' "$d"; else printf ' fac.%s=no' "$d"; fi
done
echo
'''


APPLY_SH = ('mkdir -p "$HOME/fac/work" "$HOME/fac/out" "$HOME/fac/kit" && '
            'if [ -d "$HOME/fac/work" ] && [ -w "$HOME/fac" ] && [ -w "$HOME/fac/work" ] '
            '&& [ -w "$HOME/fac/out" ] && [ -w "$HOME/fac/kit" ]; then printf "FACAPPLY1 ok=yes\\n"; '
            'else printf "FACAPPLY1 ok=no\\n"; exit 1; fi')


def _init_remote_run(place, script, timeout=None):
    """走 places.py 已有的连接能力跑一条远程脚本：插件 connect -> ssh，插件 driver -> probe，普通 remote -> rsh。
    返回 (rc, out, err_text)；连不上时 rc 为 -1。"""
    typ = place.get("type")
    plug = plugin(typ)
    tmo = probe_timeout() if timeout is None else timeout
    if plug and plug.get("connect"):
        opts, host = connect_ssh(plug, place)
        if opts is None:
            return -1, "", host or "connect 没备好通道"
        rc, out = rsh(host, script, timeout=tmo, ssh_opts=opts)
        return rc, out, ""
    if plug and not plug.get("connect"):
        return -1, "", "插件场所不支持 SSH 初始化体检/建目录（没有 connect 通道，不能把脚本丢给 driver probe）"
    rc, out = rsh(place.get("conn", ""), script, timeout=tmo)
    return rc, out, ""


def _init_local_probe():
    facts = local_facts()
    tools = {t: bool(shutil.which(t)) for t in BASIC_TOOLS}
    home = os.path.expanduser("~")
    root = os.path.join(home, "fac")

    def wdir(p):
        return os.path.isdir(p) and os.access(p, os.W_OK | os.X_OK)
    initf = {"facexists": "yes" if os.path.isdir(root) else "no",
             "facroot": "yes" if wdir(root) else "no",
             "homew": "yes" if os.access(home, os.W_OK) else "no"}
    for d in ("work", "out", "kit"):
        initf["fac." + d] = "yes" if wdir(os.path.join(root, d)) else "no"
    return {"connected": None, "ssh_detail": "本机，无需 SSH", "facts": facts, "tools": tools, "initf": initf, "errors": []}


def _init_remote_probe(place):
    rc, out, err = _init_remote_run(place, INIT_SH)
    facts = parse_probe(out) if rc == 0 else None
    initf = parse_marked(out, INIT_MARK) if rc == 0 else None
    connected = bool(rc == 0 and (initf is not None or facts is not None))
    if connected:
        conn = place.get("conn", "")
        detail = "已连通" + ("（{}）".format(conn) if conn else "")
        return {"connected": True, "ssh_detail": detail, "facts": facts or {}, "initf": initf or {}, "errors": []}
    if rc == 0:
        why = "SSH 输出里没有可识别的体检标记"
    elif rc < 0:
        why = err or "SSH 连不上（超时或启动失败）"
    else:
        why = err or "SSH 退出 {}".format(rc)
    return {"connected": False, "ssh_detail": why, "facts": {}, "initf": {}, "errors": [why]}


def _init_probe(place):
    if place.get("type") == "local":
        return _init_local_probe()
    raw = _init_remote_probe(place)
    if raw["connected"]:
        initf = raw["initf"]
        raw["tools"] = {t: (initf.get("tool." + t) == "yes") for t in BASIC_TOOLS}
    else:
        raw["tools"] = {t: False for t in BASIC_TOOLS}
    return raw


def _init_apply_local():
    home = os.path.expanduser("~")
    root = os.path.join(home, "fac")
    created = []
    try:
        for path in (root, os.path.join(root, "work"), os.path.join(root, "out"), os.path.join(root, "kit")):
            if not os.path.isdir(path):
                os.makedirs(path, exist_ok=True)
                created.append(path)
        ok = all(os.path.isdir(p) and os.access(p, os.W_OK | os.X_OK)
                 for p in (root, os.path.join(root, "work"), os.path.join(root, "out"), os.path.join(root, "kit")))
        return ok, ("已创建 ~/fac/work、~/fac/out、~/fac/kit" if ok else "建了但目录仍不可写"), created
    except OSError as e:
        return False, "创建 ~/fac 目录失败：{}：{}".format(type(e).__name__, e), created


def _init_apply_remote(place):
    rc, out, err = _init_remote_run(place, APPLY_SH)
    facts = parse_marked(out, INIT_APPLY_MARK) or {}
    ok = rc == 0 and facts.get("ok") == "yes"
    if ok:
        return True, "已在远端创建 ~/fac/work、~/fac/out、~/fac/kit"
    return False, err or "远程创建 ~/fac 目录失败（退出 {}）".format(rc)


def init_find_place(name):
    """按名字找登记过的远程打工机或本机；local/本机 没登记也合成一个本机。"""
    places = read_places()
    matches = [p for p in places if p["name"] == name]
    if name in ("local", "本机"):
        for p in matches:
            if p.get("type") == "local":
                return dict(p)
        return {"name": name, "type": "local", "conn": "", "opts": [],
                "enabled": not is_place_disabled(name, "local")}
    for typ in ("host", "shared"):
        for p in matches:
            if p.get("type") == typ:
                return dict(p)
    for p in matches:
        if p.get("type") not in ("batch", "ci", "local"):
            return dict(p)
    for p in matches:
        if p.get("type") == "local":
            return dict(p)
    for p in matches:
        if p.get("type") in ("batch", "ci"):
            return dict(p)
    return None


def init_build_report(name, place, raw, applied=False, apply_note=""):
    typ = place.get("type", "")
    remote = typ != "local"
    connected = raw.get("connected")
    facts = raw.get("facts") or {}
    initf = raw.get("initf") or {}
    tools = raw.get("tools") or {}
    probe_ok = (not remote) or bool(connected)
    ssh_ok = True if not remote else bool(connected)
    missing_tools = [t for t in BASIC_TOOLS if not tools.get(t)]
    found_tools = [t for t in BASIC_TOOLS if tools.get(t)]
    tools_ok = bool(probe_ok and not missing_tools)

    disk = facts.get("diskfree")
    inode = facts.get("inodefree")
    low = low_space(facts) if probe_ok and facts else []
    space_ok = bool(probe_ok and facts and not low and (disk not in (None, "") or inode not in (None, "")))
    root_writable = initf.get("facroot") == "yes"
    root_exists = initf.get("facexists") == "yes"
    home_writable = initf.get("homew") == "yes"
    dirs = {d: initf.get("fac." + d) == "yes" for d in ("work", "out", "kit")}
    work_ok = bool(probe_ok and root_writable and all(dirs.values()))
    clis = init_installed_clis(facts) if probe_ok else []
    clis_ok = bool(clis)

    def space_value(v):
        if v in (None, ""):
            return "未知"
        if str(v) == "na":
            return "不按 inode 计（未知）"
        return str(v)
    if not probe_ok:
        ssh_detail = raw.get("ssh_detail") or "连不上"
        tools_detail = space_detail = work_detail = clis_detail = "SSH 连不上，没探到"
        space_detail = "SSH 连不上，磁盘和 inode 余量未知"
    else:
        ssh_detail = raw.get("ssh_detail") or ("本机，无需 SSH" if not remote else "已连通")
        tools_detail = ("齐全（{}）".format("、".join(found_tools)) if not missing_tools
                        else "缺：{}（已有：{}）".format("、".join(missing_tools), "、".join(found_tools) or "无"))
        if not facts:
            space_detail = "磁盘和 inode 余量没探到"
        elif low:
            space_detail = "不够：{}（磁盘剩 {}G、inode 剩 {}%）".format("；".join(low), space_value(disk), space_value(inode))
        else:
            space_detail = "正常（磁盘剩 {}G、inode 剩 {}%，下限 {}G / {}%）".format(
                space_value(disk), space_value(inode), _show(floor_number("FAC_DISK_MIN", DISK_MIN_GB)),
                _show(floor_number("FAC_INODE_MIN", INODE_MIN_PCT)))
        if work_ok:
            work_detail = "可写（~/fac 以及 work、out、kit 都在）"
        else:
            miss = [d for d in ("work", "out", "kit") if not dirs.get(d)]
            if not root_writable:
                miss = ["~/fac"] + ["~/fac/" + d for d in ("work", "out", "kit")]
            work_detail = "不可写或缺少目录：{}（可用 --apply 创建 ~/fac/{{work,out,kit}}）".format("、".join(miss) or "~/fac")
        clis_detail = "、".join(clis) if clis else "没探到编程工人 CLI"

    suggestions = []
    if remote and not connected:
        suggestions.append("先检查 SSH 连通性：确认登记（{}）和密钥能用，能 ssh 登录后再重跑 python3 scripts/places.py init {}".format(
            place.get("conn") or name, name))
    else:
        if missing_tools:
            pkg_map = {"git": "git", "python3": "python3", "rsync": "rsync", "bash": "bash", "timeout": "coreutils"}
            pkgs = " ".join(pkg_map[t] for t in missing_tools)
            suggestions.append("在{}安装缺失的基础工具（{}）：sudo apt-get update && sudo apt-get install -y {}（按系统换 yum/dnf/brew；体检不会自动装系统包）".format(
                "远程打工机" if remote else "本机", "、".join(missing_tools), pkgs))
        if low:
            suggestions.append("磁盘或 inode 余量不够（{}）：清理旧工作目录、输出或缓存，或换更大的盘".format("；".join(low)))
        if not work_ok:
            if remote and place.get("conn"):
                mk = "ssh {} 'mkdir -p ~/fac/work ~/fac/out ~/fac/kit'".format(shlex.quote(place.get("conn")))
            else:
                mk = "mkdir -p ~/fac/work ~/fac/out ~/fac/kit"
            suggestions.append("创建 ~/fac 工作根目录：{}（或跑 python3 scripts/places.py init {} --apply 自动创建）".format(mk, name))
        if not clis:
            suggestions.append("安装至少一家编程工人 CLI（{}），装好放进 PATH 后重跑 python3 scripts/places.py init {} 体检".format(
                "、".join(WORKERS + ("claude",)), name))

    checks = [
        {"key": "ssh", "name": "SSH 连通性", "ok": ssh_ok, "status": "skip" if not remote else ("ok" if connected else "fail"),
         "detail": ssh_detail},
        {"key": "tools", "name": "基础工具", "ok": tools_ok,
         "status": "ok" if tools_ok else "fail", "detail": tools_detail,
         "missing": missing_tools, "found": found_tools},
        {"key": "space", "name": "磁盘与 inode", "ok": space_ok,
         "status": "ok" if space_ok else "fail", "detail": space_detail,
         "diskfree": disk, "inodefree": inode, "low": low},
        {"key": "workdir", "name": "~/fac 工作根目录可写性", "ok": work_ok,
         "status": "ok" if work_ok else "fail", "detail": work_detail,
         "path": "~/fac", "exists": root_exists, "writable": root_writable, "dirs": dirs, "home_writable": home_writable},
        {"key": "clis", "name": "已安装编程工人 CLI", "ok": clis_ok,
         "status": "ok" if clis_ok else "fail", "detail": clis_detail, "installed": clis},
        {"key": "suggestions", "name": "缺失项补齐建议", "ok": not suggestions,
         "status": "ok" if not suggestions else "todo",
         "detail": "无（已就绪）" if not suggestions else "有 {} 条一键补齐建议（不会自动装系统包）".format(len(suggestions)),
         "items": suggestions},
    ]
    ready = bool(ssh_ok and tools_ok and space_ok and work_ok and clis_ok)
    return {
        "name": name, "type": typ, "conn": place.get("conn", ""), "ready": ready,
        "checks": checks, "tools": tools, "missing_tools": missing_tools,
        "diskfree": disk, "inodefree": inode, "space_ok": space_ok, "space_low": low,
        "workdir": {"path": "~/fac", "exists": root_exists, "writable": root_writable, "dirs": dirs, "ok": work_ok},
        "clis": clis, "suggestions": suggestions, "applied": bool(applied),
        "apply_note": apply_note, "errors": list(raw.get("errors") or []),
    }


def init_installed_clis(facts):
    out = []
    for w in WORKERS:
        v = str(facts.get("cli." + w) or "").strip().lower()
        if v in ("yes", "ok", "true", "1"):
            out.append(w)
    v = str(facts.get("claude") or "").strip().lower()
    if v in ("yes", "ok", "true", "1") and "claude" not in out:
        out.append("claude")
    return out


def init_unsupported_report(name, place, apply_note=""):
    """插件场所（带 driver、没有 connect SSH 通道）的 init 结果：明确不支持，不拿未探项目报缺失。"""
    typ = place.get("type", "")
    plug = plugin(typ)
    why = "插件场所（类型 {}）不支持 SSH 初始化体检/建目录：{}".format(
        typ, "它由本机插件 driver 接，没有 connect 的 SSH 通道" if (plug and plug.get("driver")) else "没有 connect 的 SSH 通道")
    return {
        "name": name, "type": typ, "conn": place.get("conn", ""), "ready": False,
        "supported": False, "checks": [], "tools": {}, "missing_tools": [],
        "diskfree": None, "inodefree": None, "space_ok": False, "space_low": [],
        "workdir": {"path": "~/fac", "exists": False, "writable": False, "dirs": {}, "ok": False},
        "clis": [], "suggestions": [], "applied": False, "apply_note": apply_note,
        "reason": why, "errors": [why],
    }


def format_init_text(report):
    if report.get("supported") is False:
        lines = ["初始化体检：{}（{}{}）".format(report["name"], report["type"],
                                             " " + report["conn"] if report.get("conn") else ""),
                 "不支持：{}".format(report.get("reason") or report.get("apply_note") or "该插件场所不支持 SSH 初始化体检/建目录"),
                 "结论：不支持"]
        if report.get("apply_note"):
            lines.append("apply：{}".format(report["apply_note"]))
        return "\n".join(lines)
    lines = ["初始化体检：{}（{}{}）".format(report["name"], report["type"],
                                         " " + report["conn"] if report.get("conn") else "")]
    for i, chk in enumerate(report.get("checks") or [], 1):
        lines.append("{}. {}：{}".format(i, chk.get("name"), chk.get("detail")))
        if chk.get("key") == "suggestions":
            for item in chk.get("items") or []:
                lines.append("   - {}".format(item))
    lines.append("结论：{}".format("已就绪" if report.get("ready") else "未就绪"))
    if report.get("apply_note"):
        lines.append("apply：{}".format(report.get("apply_note")))
    return "\n".join(lines)


def cmd_init(argv):
    ap = argparse.ArgumentParser(prog="places.py init", description="D8 新打工机一键初始化体检（只读；--apply 只创建 ~/fac 目录）")
    ap.add_argument("name", nargs="?", help="登记过的远程打工机名；本机写 local 或 本机")
    ap.add_argument("--json", action="store_true", dest="as_json", help="输出 JSON")
    ap.add_argument("--apply", action="store_true", help="创建 ~/fac/work、~/fac/out、~/fac/kit（不装系统包）")
    args = ap.parse_args(argv)
    if not args.name:
        ap.print_usage(sys.stderr)
        print("少了场所名：用法 places.py init <名> [--json] [--apply]", file=sys.stderr)
        return 2
    load_env_config(find_project_root(os.getcwd()))
    place = init_find_place(args.name)
    if place is None:
        print("没有登记这个打工机：{}（先在 ~/.config/factory/places 登记，或写 local/本机）".format(args.name), file=sys.stderr)
        return 2
    if place.get("type") in ("batch", "ci"):
        print("{} 是 {}，不是能初始化的远程打工机或本机".format(args.name, place.get("type")), file=sys.stderr)
        return 2
    typ = place.get("type")
    plug = plugin(typ)
    if typ not in TYPES and not plug:
        print("没有 {} 插件：{} 是未知的场所类型，不能做初始化体检（插件要放在 ~/.config/factory/ext/places/{}/）".format(typ, args.name, typ), file=sys.stderr)
        return 2
    if plug and not plug.get("connect"):
        why = "该插件场所（类型 {}）不支持 SSH 初始化体检/建目录：{}".format(
            typ, "它由本机插件 driver 接，没有 connect 的 SSH 通道" if plug.get("driver") else "没有 connect 的 SSH 通道")
        note = "不支持 --apply：插件场所没有 connect 的 SSH 通道，未建 ~/fac 目录" if args.apply else ""
        if args.as_json:
            print(json.dumps(init_unsupported_report(args.name, place, note), ensure_ascii=False, indent=2))
        else:
            print("初始化体检：{}（{}）".format(args.name, place.get("type")))
            print(why)
            if note:
                print("apply：{}".format(note))
            print("结论：不支持")
        return 2
    raw = _init_probe(place)
    applied, apply_note, apply_failed = False, "", False
    if args.apply:
        if place.get("type") == "local":
            ok, apply_note, _created = _init_apply_local()
            applied = bool(ok)
            if ok:
                raw = _init_probe(place)
            else:
                apply_failed = True
        elif not raw.get("connected"):
            apply_note = "SSH 连不上，未创建 ~/fac 目录"
            apply_failed = True
        else:
            ok, apply_note = _init_apply_remote(place)
            applied = bool(ok)
            if ok:
                raw = _init_probe(place)
            else:
                apply_failed = True
    report = init_build_report(args.name, place, raw, applied=applied, apply_note=apply_note)
    if args.as_json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        print(format_init_text(report))
    if apply_failed:
        print("初始化体检失败：{}".format(apply_note), file=sys.stderr)
        return 1
    return 0


def remote_cmd(script):
    """探测脚本打包成一行远程命令：base64 后走命令行传（不能从标准输入喂——ssh 写死 -n，stdin 是 /dev/null）。
    解码兼容 macOS（base64 -D）和 Linux（base64 -d）。"""
    import base64
    b64 = base64.b64encode(script.encode("utf-8")).decode("ascii")
    return f"(echo {b64} | base64 -d 2>/dev/null || echo {b64} | base64 -D) | sh"


def clean_pty_output(out):
    """经 pty 的输出：\\r\\n 换回 \\n，孤立的 \\r 和 NUL 去掉。不洗的话带标记的那一行会被切开，解析不出。"""
    return (out or "").replace("\r\n", "\n").replace("\x00", "").replace("\r", "")


def run_out(cmd, timeout, env=None):
    """跑一个子进程拿它的标准输出，返回 (退出码, 洗过的标准输出, 标准错误)；超时、跑不起来都是 (-1, "", "")。
    按字节读再自己转文本：text=True 会把孤立的 \\r 当换行，包了一层 pty 的通道（场所插件的 connect）吐的标记行就被切断了。"""
    try:
        p = subprocess.run(cmd, capture_output=True, timeout=timeout, stdin=subprocess.DEVNULL, env=env)
    except (subprocess.TimeoutExpired, OSError):
        return -1, "", ""
    return p.returncode, clean_pty_output(p.stdout.decode("utf-8", "replace")), (p.stderr or b"").decode("utf-8", "replace")


def rsh(target, script, timeout=None, ssh_opts=()):
    """ssh 包装：写死 -n -o BatchMode=yes -o ConnectTimeout=6；脚本放在命令行参数里（-n 下 stdin 是 /dev/null，喂不进去）。
    ssh_opts 是场所插件 connect 打出来的选项，接在写死的几项后面。返回 (退出码, 输出)。超时当连不上。"""
    cmd = ["ssh", "-n", "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", *list(ssh_opts), target, remote_cmd(script)]
    rc, out, _err = run_out(cmd, probe_timeout() if timeout is None else timeout)
    return rc, out


def plugin(typ):
    """场所插件：仓库不认识的类型，看本机 ext/places/<类型>/ 在不在。返回 {dir, meta, connect, driver, status}，没有返回 None。
    meta 是键值行；connect、driver、status 可选，要是可执行文件才认。"""
    if typ in TYPES or not TYPE_RE.fullmatch(typ or ""):
        return None
    d = os.path.join(CFG, "ext", "places", typ)
    if not os.path.isdir(d):
        return None

    def exe(n):
        p = os.path.join(d, n)
        return p if os.path.isfile(p) and os.access(p, os.X_OK) else ""
    return {"type": typ, "dir": d, "meta": read_meta(d), "connect": exe("connect"), "driver": exe("driver"), "status": exe("status")}


def read_meta(d):
    """插件的 meta：一行一键值（键=值），# 开头是注释，值后面也可以带 # 注释。"""
    out = {}
    try:
        with open(os.path.join(d, "meta"), encoding="utf-8") as f:
            for line in f:
                m = re.fullmatch(r"\s*([A-Za-z0-9_.-]+)\s*=\s*(.*?)\s*", line.split("#", 1)[0])
                if m and m.group(1):
                    out[m.group(1)] = m.group(2)
    except OSError:
        pass
    return out


def plugin_env(place):
    """调插件的 connect、driver、status 时带的环境：连接方式、场所名、仓库的 scripts 目录（插件的 status 要读占用账就从这儿 import）。"""
    env = dict(os.environ)
    env.update({"FAC_PLACE_CONN": place.get("conn", ""), "FAC_PLACE": place.get("name", ""), "FAC_SCRIPTS": HERE})
    return env


def connect_ssh(plug, place):
    """插件的 connect <连接方式> 备好一条能用的 ssh 通道，标准输出一行 ssh 选项、一行主机名（通道自己吐的东西在前面，取末尾两行）。
    返回 (选项列表, 主机名)；没备好返回 (None, 原因)。"""
    rc, out, err = run_out([plug["connect"], place.get("conn", "")], CONNECT_TIMEOUT, env=plugin_env(place))
    lines = [x.strip() for x in out.splitlines() if x.strip()]
    if rc == 0 and len(lines) >= 2:
        return shlex.split(lines[-2]), lines[-1]
    errs = [x for x in err.splitlines() if x.strip()]
    return None, "connect 没备好通道（退出 {}）{}".format(rc, "：" + errs[-1] if errs else "")


def driver_probe(plug, place):
    """插件自己带 driver（没有 connect）的类型：探测问它的 probe，契约同 drivers/remote.sh——标准输出是远端探测输出。"""
    rc, out, _err = run_out([plug["driver"], "probe"], probe_timeout(), env=plugin_env(place))
    return parse_probe(out) if rc == 0 else None


def plugins_installed():
    """装了的场所插件（按类型名排）。"""
    d = os.path.join(CFG, "ext", "places")
    try:
        names = sorted(x for x in os.listdir(d) if plugin(x))
    except OSError:
        return []
    return [plugin(x) for x in names]


def status_lines(places):
    """fac health 用：登记了的场所，类型插件带 status 的每处调一次（参数是连接方式），它打出的几行“空着/在用”原样给。"""
    out = []
    for p in places:
        plug = plugin(p["type"])
        if not plug or not plug["status"]:
            continue
        try:
            r = subprocess.run([plug["status"], p["conn"]], capture_output=True, text=True,
                               timeout=STATUS_TIMEOUT, stdin=subprocess.DEVNULL, env=plugin_env(p))
        except (OSError, subprocess.TimeoutExpired):
            continue
        if r.returncode == 0 and r.stdout.strip():
            out.append(r.stdout.strip("\n"))
    return "".join(x + "\n" for x in out)


def parse_marked(output, mark):
    """只认带标记的那一行（输出里最后一条）：解析成 键->值；没有这行、字段不对都返回 None。"""
    line = None
    for x in (output or "").splitlines():
        if x.startswith(mark):
            line = x
    if not line:
        return None
    facts = {}
    for part in line[len(mark):].split():
        k, eq, v = part.partition("=")
        if not eq or not re.fullmatch(r"[A-Za-z0-9_.-]+", k):
            return None
        facts[k] = v
    return facts


def parse_probe(output):
    """远端探测输出：只认带 FACPROBE1 标记的那一行；没有这行、字段不对都返回 None（当连不上）。"""
    facts = parse_marked(output, MARK)
    if not facts or "os" not in facts or "cpu" not in facts:
        return None
    if "tools" in facts:
        facts["tools"] = tools_unquote(facts["tools"])
    return facts


def engine_script(name):
    """这家工人的启动脚本在哪：先本机 ~/.config/factory/engines，再仓库的 engines/（同 fac 的 engine()）。没有返回空串。"""
    for d in (os.path.join(CFG, "engines"), os.path.join(HERE, "engines")):
        p = os.path.join(d, name or "")
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return ""


def engine_probes(path):
    """这家启动脚本实现了 --probe 没有：只看脚本里有没有这个词，不执行（老脚本没有这个词，就不拿 --probe 去叫它）。"""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return "--probe" in f.read()
    except OSError:
        return False


def file_sig(path):
    """启动脚本的指纹（内容散列）：脚本改了，沙箱里上一次探到的就不作数（缓存键里有它）。"""
    import hashlib
    try:
        with open(path, "rb") as f:
            return hashlib.sha1(f.read()).hexdigest()[:12]
    except OSError:
        return ""


def box_probe(script):
    """在本机这家工人自己的环境（沙箱）里把工具真跑一遍：叫启动脚本的 --probe 跑 BOX_SH。
    命令的退出码是 0、输出里有 FACBOX1 那一行才算探到；沙箱起不来、超时、脚本没照约定回话都是 fail（按工具都没有算）。"""
    rc, out, _err = run_out([script, "--probe", BOX_SH], BOX_TIMEOUT, env=dict(os.environ, FAC_PATH_SH=os.path.join(HERE, "engines", "fac-path.sh")))
    facts = parse_marked(out, BOX_MARK)
    if rc == 0 and facts:
        return {"state": "ok", "facts": {k: facts[k] for k in TOOL_KEYS if k in facts}}
    return {"state": "fail", "rc": rc}


def box_cache_path(name, conn="", typ="", engine=""):
    return os.path.join(probe_dir(), "box", os.path.basename(cache_path(name, conn, typ)) + "__" + engine)


def box_read(name, conn="", typ="", engine=""):
    """这一处这家工人上一次在沙箱里探到的（缓存里原样那份；新不新鲜、键还对不对，由 box_result 判）。没有返回 None。"""
    try:
        with open(box_cache_path(name, conn, typ, engine), encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else None
    except (OSError, ValueError):
        return None


def box_write(name, conn, typ, engine, row):
    path = box_cache_path(name, conn, typ, engine)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp-" + str(os.getpid())
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(row, f, ensure_ascii=False)
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass


def machine_tools(name, conn="", typ=""):
    """沙箱缓存键里工具目录的有效值：本机的现在算；远程的用机器探测带回来的那边的值（facts 里的 tools，每次重探机器都刷新），
    没带回来的（探测缓存是老的、插件驱动不打这个键）就不比。"""
    if typ == "local":
        return tools_dir()
    cached = read_cache(name, conn, typ)
    return ((cached or {}).get("facts") or {}).get("tools") or None


def box_fresh(row, sig, tools=None):
    """这份缓存还能不能用：在有效期内、启动脚本的指纹对得上、工具目录的有效值对得上（tools 是 None 时不比）。"""
    if not row or row.get("state") not in ("ok", "fail") or not sig or row.get("sig") != sig:
        return False
    if time.time() - row.get("ts", 0) >= BOX_TTL:
        return False
    return tools is None or row.get("tools") == tools


def box_put(name, conn, typ, engine, res, sig):
    """把一次探测结果记进缓存（远程的 prepare 探完由 fac run 转交）。res 是驱动打的那行 FACBOXJSON 后面的 JSON。"""
    row = {"state": res.get("state") if res.get("state") in ("ok", "fail") else "fail", "rc": res.get("rc"),
           "facts": {k: v for k, v in (res.get("facts") or {}).items() if k in TOOL_KEYS}, "tools": res.get("tools", ""), "sig": sig, "ts": time.time()}
    box_write(name, conn, typ, engine, row)
    return row


# ── 本机策略的两个开关：哪些场所停用了（FAC_DISABLED_PLACES）、本机不许跑哪些 CLI（YCP_BLOCKED_HARNESSES 通用接法、FAC_BLOCKED_CLIS）──
# 都从环境变量和这台机器的 config（~/.config/factory/config）读，判断只在这里一处：read_places、local_facts、box_result、placing.eval_place 都问这些函数。
# 它们是收窄用的开关，不是安全边界：没设、文件读不到、值写歪都算没开，照旧放行（真读不到 config 不等于把整台机器停掉）。
LOCAL_PLACE_NAMES = ("local", "本机")


def _cfg_value(key):
    """这台机器的 ~/.config/factory/config 里一个 FAC_ 键的值（只按文本读，不当 shell 执行）；没写、读不到返回空串。
    fac 会把 config 导进环境；直接 import 这里的调用方没有，所以自己读一遍。同一个键写了几行按第一行（和 fac 的读法一样）。"""
    for k, v in _read_config_kv(os.path.join(CFG, "config")):
        if k == key:
            return v
    return ""


def _name_tokens(raws):
    """几串用空白或逗号分隔的名字 -> 名字集合（去空、去重）。大小写照原样收，要按小写比的时候调用方自己转。"""
    return {x for r in raws for x in re.split(r"[\s,]+", r or "") if x}


def disabled_place_names():
    """停用了哪些场所：FAC_DISABLED_PLACES（环境变量、这台机器的 config；空格或逗号分隔，写名字、类型或 local/本机）。
    没设、读不到是空集合——停用是收窄用的开关，读不到不当成全停。"""
    return _name_tokens((os.environ.get("FAC_DISABLED_PLACES") or "", _cfg_value("FAC_DISABLED_PLACES")))


def is_place_disabled(name, typ=""):
    """这处停没停用：名字或类型（都不分大小写；类型如 host、shared）任一个在 FAC_DISABLED_PLACES 里；
    本机这处另外还认 local、本机 这两个词（登记里叫什么、合成的那条都算）；别的场所不拿 local 去关远程。"""
    off = disabled_place_names()
    if not off:
        return False
    low = {x.lower() for x in off}
    if (name or "").lower() in low:
        return True
    if typ and typ.lower() in low:
        return True
    if typ == "local" or (name or "").lower() in LOCAL_PLACE_NAMES:
        return bool(low & set(LOCAL_PLACE_NAMES))
    return False


def blocked_local_clis():
    """本机不许用的 CLI（小写集合）：YCP_BLOCKED_HARNESSES（YCP 那边的通用名字）、FAC_BLOCKED_CLIS（环境变量、这台机器的 config），
    逗号或空白分隔。路径条目另外归一到去掉目录的名字、展开 ~ / 解开软链后的真文件名，软链别名绕不过去。没设、读不到是空集合。"""
    out = set()
    for x in _name_tokens((os.environ.get("YCP_BLOCKED_HARNESSES") or "",
                           os.environ.get("FAC_BLOCKED_CLIS") or "",
                           _cfg_value("FAC_BLOCKED_CLIS"))):
        out.add(x.lower())
        if "/" in x or "\\" in x or x.startswith("~"):
            out |= {n.lower() for n in _exe_names(x)}
    return out


def _command_words(text):
    """一条命令行拆成词：按 shell 的引号规矩（shlex）；引号没合上就按空白粗拆——这是本机策略，宁可多认一个名字，不因拆不开就放过。"""
    text = (text or "").strip()
    if not text:
        return []
    try:
        return shlex.split(text)
    except ValueError:
        return text.split()


_ENV_ARG_OPTS = ("-u", "--unset", "-C", "--chdir", "-S", "--split-string")   # env 里带参数的选项：跳两个词


def _command_exe(words):
    """前导的 env 包装和 VAR=VAL 赋值剥掉，剩下第一个词就是要执行的命令；空命令行返回空串。
    env FOO=1 alias-runner、FOO=1 alias-runner、env -u FOO alias-runner 都落到 alias-runner 上。"""
    i = 0
    while i < len(words):
        w = words[i]
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", w):
            i += 1
        elif w.startswith("-"):
            i += 2 if w in _ENV_ARG_OPTS else 1
        elif os.path.basename(w) == "env":
            i += 1
        else:
            return w
    return ""


def _exe_names(exe):
    """一条命令能指到的所有名字（小写）：本身、去掉目录的名字、which 或展开 ~ 之后解开软链的真文件名。
    软链改名（alias-runner -> fakeblk）和写绝对路径都照真文件算。"""
    exe = (exe or "").strip()
    if not exe:
        return set()
    real = shutil.which(exe) or os.path.expanduser(exe)
    return {x.lower() for x in (os.path.basename(exe), exe, os.path.basename(real), os.path.basename(os.path.realpath(real))) if x}


def _engine_env_pair(engine, key):
    """这台机器的 ~/.config/factory/engines.d/<engine>.env 里有没有这个键、值是什么（只按文本读，不当 shell 执行）。
    同一个键写了几行按第一行（engine-lib.sh 也是先读到的管用）。engine 只认名字，带目录的不读。"""
    if not engine or "/" in engine or engine in (".", ".."):
        return False, ""
    try:
        with open(os.path.join(CFG, "engines.d", engine + ".env"), encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                if k.strip() == key:
                    return True, v.strip()
    except OSError:
        pass
    return False, ""


def _engine_env_value(engine, key):
    """engines.d/<engine>.env 里一个键的值；没写、读不到返回空串（同一个键写了几行按第一行）。"""
    return _engine_env_pair(engine, key)[1]


def _engine_wrapper_targets(engine):
    """包装脚本正文（去掉注释行）引用的目标本家脚本名：路径里的 engines/<名>，以及 exec/命令位置上的已知启动脚本名。
    例：pi-ember 的 `exec .../scripts/engines/pi "$@"` 或 `exec pi "$@"` -> ["pi"]；型号字符串里的同名单词不算。"""
    p = _engine_file(engine or "")
    if not p:
        return []
    try:
        with open(p, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return []
    names = set(WORKERS)
    for d in (os.path.join(CFG, "engines"), os.path.join(HERE, "engines")):
        try:
            names |= set(os.listdir(d))
        except OSError:
            pass
    known = {n for n in names if _engine_file(n)}
    out = []

    def add(n):
        if n and n != engine and n not in out and "/" not in n and n not in (".", ".."):
            out.append(n)
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        for m in re.finditer(r"engines/([A-Za-z0-9][A-Za-z0-9._-]*)", line):
            add(m.group(1))
        for m in re.finditer(r"(?:^|[;&|]\s*|\bexec\s+)(?:[A-Za-z_][A-Za-z0-9_]*=\S+\s+)*[\"']?(?:\S*/)?([A-Za-z0-9][A-Za-z0-9._-]*)", line):
            if m.group(1) in known:
                add(m.group(1))
    return out


def _engine_env_sources(engine):
    """这家工人本机实际会加载的 engines.d 配置名，按生效先后去重：<engine> 自己 > cli_of(engine)（“# 用的命令：”/本家命令）
    > 包装脚本引用的目标本家脚本名 > family(engine)（“# 同一家：”或短横前缀）。engine-lib.sh 由实际执行的本家脚本加载它的 .env。"""
    out = []

    def add(n):
        if n and n not in out and "/" not in n and n not in (".", ".."):
            out.append(n)
    if not engine:
        return out
    add(engine)
    add(cli_of(engine))
    for n in _engine_wrapper_targets(engine):
        add(n)
    add(family(engine))
    return out


def _engine_env_lookup(engine, key):
    """这家工人本机实际生效的 ENGINE_* 键，复刻 engine-lib.sh 的 faceng_init/faceng_load_one 顺序：
    环境变量已经设了就用它（设成空串也算设了，不当 shell 执行）；否则按 _engine_env_sources：
    engines.d/<engine>.env > engines.d/<cli_of(engine)>.env（及包装脚本引用的目标本家脚本名）> engines.d/<family(engine)>.env。
    都没有返回 (False, "")。"""
    if key in os.environ:
        return True, os.environ.get(key) or ""
    for name in _engine_env_sources(engine):
        found, val = _engine_env_pair(name, key)
        if found:
            return True, val
    return False, ""


def resolve_blocked_local_harness(harness="", command="", engine=""):
    """本机策略禁用的 CLI 叫什么（返回封的那个名字，没封返回空串）。候选名：harness、入参 command（一条要执行的命令行）、
    engine 在本机实际生效的 ENGINE_CMD / ENGINE_CMD_PREFIX——按 engine-lib.sh 的真实生效顺序：环境变量 > engines.d/<engine>.env >
    engines.d/<cli_of(engine)> / 包装脚本引用的目标本家脚本 .env > engines.d/<family(engine)>.env，
    都没给才回退启动脚本“用的命令”/cli_of(engine)/目标本家脚本/引擎名本身。
    每个候选都按名字、去掉目录的名字、which/展开 ~ 后解开软链的真文件名比：软链改名、写绝对路径、env 包装都绕不过去。"""
    blocked = blocked_local_clis()
    if not blocked:
        return ""
    names = _exe_names(harness)
    if engine:
        found, cmd = _engine_env_lookup(engine, "ENGINE_CMD")
        if found and cmd:
            names |= _exe_names(_command_exe(_command_words(cmd)))
        else:
            # 高优先层都没给 ENGINE_CMD（或给的是空串，engine-lib.sh 会落到家名）：回退启动脚本“用的命令”、cli_of、目标本家脚本、引擎名本身
            names |= _exe_names(cli_of(engine))
            for t in _engine_wrapper_targets(engine):
                names |= _exe_names(t)
            names |= _exe_names(engine)
        found, prefix = _engine_env_lookup(engine, "ENGINE_CMD_PREFIX")
        if found and prefix:
            names |= _exe_names(_command_exe(_command_words(prefix)))
    if command:
        names |= _exe_names(_command_exe(_command_words(command)))
    hit = sorted(names & blocked)
    return hit[0] if hit else ""


def box_result(place, engine, sig=None):
    """这家工人在这处自己的沙箱里看得到什么：{"state": ok|fail, facts, rc}，没有返回 None。
    单独缓存、自己的有效期（BOX_TTL）、跨活共用；键是这处、这家工人、启动脚本的指纹、FAC_TOOLS_DIR 的有效值（本机的现在算，远程的是机器探测带回来的）——哪个变了就重探。
    本机的缓存不作数就现在探一遍（起沙箱约半秒）；远程选场所在推 kit 之前，探不了，只读缓存：驱动 prepare 探完 fac run 记进来，没有就是 None。
    启动脚本没实现 --probe 的不探、不读，返回 None（派工照机器探测走）。
    本机这处、这家工人在本机策略里被封了（places.blocked_local_clis）：前置短路，连 --probe 都不起，绝不在本机执行被禁的 CLI。"""
    if place.get("type") == "local" and resolve_blocked_local_harness(engine=engine):
        return None
    script = engine_script(engine)
    if not script or not engine_probes(script):
        return None
    name, typ, conn = place["name"], place["type"], place.get("conn", "")
    sig = sig or file_sig(script)
    tools = machine_tools(name, conn, typ)
    row = box_read(name, conn, typ, engine)
    if box_fresh(row, sig, tools):
        return row
    if typ != "local":
        return None
    row = dict(box_probe(script), tools=tools, sig=sig, ts=time.time())
    box_write(name, conn, typ, engine, row)
    return row


def probe_dir():
    d = os.path.join(CFG, "probe")
    os.makedirs(d, exist_ok=True)
    return d


def cache_path(name, conn="", typ=""):
    # 插件类型：连接方式多半是会话号这类会换的东西，同名位换了连接方式旧缓存不能接着用；
    # 同一处的几种用法是同名不同类型，键里不带类型会互相读到对方的缓存
    key = name.replace("/", "_")
    if typ not in TYPES:
        key += "__" + typ + ("__" + re.sub(r"[^A-Za-z0-9_.-]+", "_", conn) if conn else "")
    return os.path.join(probe_dir(), key)


DYNAMIC_KEYS = {"memfree", "diskfree", "inodefree", "steal", "net", "loadfree", "yieldfree", "ws", "tools", "image"}   # tools：远程改了 FAC_TOOLS_DIR，两分钟内带回来新值，沙箱缓存对不上就作数；image 是本机生图配置，改了不该等一天

# 自检专用口子：FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" 把本机这四项读数钉成给的数，
# 自检的结论只取决于钉的数，不取决于跑自检那台机器忙不闲、磁盘空不空。平时不设。四个键要给全、值要是非负数，写错直接报错，不悄悄退回真读数；
# diskfree（G）、inodefree（%）两个键可选，钉了才测得出“不够就不派”
SELF_LOCAL_KEYS = ("cpu", "memtot", "memfree", "loadfree")
SELF_LOCAL_OPT = ("diskfree", "inodefree", "steal", "load")


def self_local_pin():
    """本机探测的钉值。没设 FAC_SELF_LOCAL 就是空字典，探测照常读真机器。"""
    raw = (os.environ.get("FAC_SELF_LOCAL") or "").strip()
    if not raw:
        return {}
    pin = {}
    for part in raw.split():
        k, eq, v = part.partition("=")
        if not eq or k not in SELF_LOCAL_KEYS + SELF_LOCAL_OPT or not re.fullmatch(r"\d+(?:\.\d+)?", v):
            raise ValueError("FAC_SELF_LOCAL 只认 cpu/memtot/memfree/loadfree=非负数（另可带 diskfree、inodefree、steal、load），收到：" + part)
        pin[k] = v
    if any(k not in pin for k in SELF_LOCAL_KEYS):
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
        # inode 剩余（百分比）；文件系统不按 inode 记的（f_files 是 0）当不知道
        facts["inodefree"] = str(int(st.f_favail * 100 / st.f_files)) if st.f_files else "na"
    except OSError:
        facts["diskfree"] = "0"
        facts["inodefree"] = "na"
    facts["steal"] = _num_text(_local_steal_pct(with_sample=True))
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
    facts["image"] = "ok" if image_configured() else "no"
    blocked = blocked_local_clis()   # 本机策略封掉的 CLI（含 node 这些工具名）：连 which 都不查、更不起进程，一律记 no
    for t, _label, _cmd, aargs, *_ in TOOLS:
        if t.lower() in blocked:
            facts[t] = "no"
            continue
        args = list(aargs)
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
    blocked = blocked_local_clis()   # 上面已前置短路：不查 which、不起进程；这里只管 claude 与各工人命令的事实
    facts["claude"] = "no" if "claude" in blocked else ("yes" if shutil.which("claude") else "no")
    for w in WORKERS:
        if w.lower() in blocked:
            facts["cli." + w] = "no"
            continue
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


def _fnum(v, default=0.0):
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def _num_text(v):
    return str(int(v)) if float(v).is_integer() else "{:.1f}".format(v)


def probe_fail_cooldown(fails):
    """连着探不到几次冷却多久：1、2 次只 60 秒，连着 3 次起按配置的满冷却（默认 5 分钟）。
    配置的满冷却本身比 60 秒还短时，短的几次不能反比它长。"""
    cool = probe_cooldown()
    return cool if fails >= FULL_FAILS else min(FIRST_COOLDOWN, cool)


def slow_marker_path():
    return os.path.join(CFG, "probe", ".master-slow")


def master_slow_until(nowt=None):
    nowt = time.time() if nowt is None else nowt
    try:
        with open(slow_marker_path(), encoding="utf-8") as f:
            return float(f.read().strip()) > nowt
    except (OSError, ValueError):
        return False


def mark_master_slow(nowt=None, ttl=120):
    nowt = time.time() if nowt is None else nowt
    try:
        os.makedirs(os.path.dirname(slow_marker_path()), exist_ok=True)
        with open(slow_marker_path(), "w", encoding="utf-8") as f:
            f.write(str(nowt + ttl) + "\n")
    except OSError:
        pass


_STEAL_CACHE = {"t": 0.0, "v": 0.0}


def _local_steal_pct(with_sample=True):
    raw = (os.environ.get("FAC_SELF_STEAL") or "").strip()
    if raw:
        try:
            return float(raw)
        except ValueError:
            pass
    try:
        pin = self_local_pin()
    except ValueError:
        pin = {}
    if "steal" in pin:
        return _fnum(pin.get("steal"))
    if pin or not with_sample:
        return 0.0
    nowf = time.time()
    if nowf - _STEAL_CACHE["t"] < 2.0:
        return _STEAL_CACHE["v"]
    try:
        def read_stat():
            with open("/proc/stat", encoding="utf-8") as f:
                parts = f.readline().split()[1:]
            steal = int(parts[7]) if len(parts) > 7 else 0
            total = sum(int(x) for x in parts[:8] if x.isdigit())
            return steal, total
        s1, t1 = read_stat()
        time.sleep(0.1)
        s2, t2 = read_stat()
        if t2 > t1:
            v = max(0.0, (s2 - s1) * 100.0 / (t2 - t1))
            _STEAL_CACHE.update({"t": nowf, "v": v})
            return v
    except (OSError, ValueError, IndexError):
        pass
    return 0.0


def master_stats(with_steal=True):
    """主控机自己的核数、负载、steal：自检钉值（FAC_SELF_LOCAL）、FAC_LOADAVG / FAC_SELF_STEAL 优先。"""
    try:
        pin = self_local_pin()
    except ValueError:
        pin = {}
    cores = _fnum(pin.get("cpu")) or float(os.cpu_count() or 1)
    load = None
    raw = (os.environ.get("FAC_LOADAVG") or "").strip()
    if raw:
        try:
            load = float(raw.split()[0])
        except (ValueError, IndexError):
            load = None
    if load is None and "load" in pin:
        load = _fnum(pin.get("load"))
    if load is None and "loadfree" in pin:
        load = max(0.0, cores - _fnum(pin.get("loadfree")))
    if load is None:
        try:
            load = float(os.getloadavg()[0])
        except (OSError, AttributeError, ValueError):
            try:
                with open("/proc/loadavg", encoding="utf-8") as f:
                    load = float(f.read().split()[0])
            except (OSError, ValueError, IndexError):
                load = 0.0
    steal = _local_steal_pct(with_steal)
    return {"cores": cores, "load": load, "steal": steal}


def master_busy(with_steal=True):
    """主控机自己太忙：负载超过核数两倍，或宿主机收走的 CPU 高（≥20%）。"""
    st = master_stats(with_steal)
    return st["load"] > 2 * st["cores"] or st["steal"] >= 20


LOCAL_MUX_FAIL_RE = re.compile(r"mm_send_fd|mux_client_request_session|send fds failed|ControlSocket|control socket|ssh 本机复用套接字故障", re.I)
CONN_FAIL_RE = re.compile(r"秒内没返回（超时）|超时|timed out|timeout|连不上|不通|Connection|connection|ssh: connect|kex_exchange|Broken pipe|Could not resolve|No route|Network is unreachable|Operation timed out|connect 没备好通道|ssh 主连接|hung up|unexpectedly closed", re.I)


def log_is_local_mux_failure(text):
    """这段日志是不是本机 ssh ControlMaster 复用套接字坏了（远程机器没收到命令，不该冷却远端场所）。"""
    return bool(LOCAL_MUX_FAIL_RE.search(text or ""))


def log_is_connection_failure(text, stage=""):
    """驱动 push/prepare/start 的输出是不是连不上/超时这一类。材料、沙箱探测、推送必败、重派保护不算。"""
    t = text or ""
    if stage == "prepare" and any(x in t for x in ("--probe", "沙箱里", "FACBOX", "FACMAT", "材料缺", "远程缺工人命令")):
        return False
    if "推送必败" in t or "重派保护" in t:
        return False
    return bool(CONN_FAIL_RE.search(t))


def stage_failure_verdict(place_name, log_text, rc=None, root="", stage="", now=None):
    """fac run 的 push/prepare/start 失败了要不要冷却这处：本机 ssh 复用套接字故障先排除（远程没收到命令）；
    其余的连不上和探测同一个判断——这台机器上占用账里的活心跳还在最近 3 分钟内，或主控机自己太忙，就别当成机器连不上冷却。"""
    t = log_text or ""
    if log_is_local_mux_failure(t):
        return {"cool": False, "note": "本机 ssh 复用套接字故障，不是这台机器的问题，不冷却"}
    if "推送必败" in t:
        return {"cool": False, "note": "推送必败，不是这台机器的问题，不冷却"}
    if "重派保护" in t:
        return {"cool": False, "note": "重派保护，不是这台机器的问题，不冷却"}
    conn = log_is_connection_failure(t, stage) or (rc == 124 and stage in ("push", "start"))
    if not conn:
        return {"cool": True, "note": ""}
    nowt = time.time() if now is None else now
    hb_ts, _row = place_heartbeat(place_name, root, nowt)
    if hb_ts is not None:
        return {"cool": False, "note": TIMEOUT_ALIVE_NOTE}
    if master_busy():
        mark_master_slow(nowt)
        return {"cool": False, "note": MASTER_SLOW_NOTE}
    return {"cool": True, "note": ""}


def _lease_rows():
    d = os.path.join(CFG, "leases")
    out = []
    try:
        names = os.listdir(d)
    except OSError:
        return out
    for n in names:
        if n.startswith(".") or n == "queue" or n.endswith(".tmp"):
            continue
        path = os.path.join(d, n)
        if not os.path.isfile(path):
            continue
        try:
            with open(path, encoding="utf-8") as f:
                row = json.loads(f.readline())
            if isinstance(row, dict):
                out.append(row)
        except (OSError, ValueError):
            pass
    return out


def _heartbeat_ts(path):
    """心跳文件的时刻：最后一条有效的第一列（Unix 秒），没有可解析的行才退回文件修改时间。"""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = [x.strip() for x in f if x.strip()]
    except OSError:
        return None
    import placing   # 从文件读非负整数走同一个函数（这里延迟导入，避免 placing↔places 循环）
    for line in reversed(lines):
        if line.startswith("hb "):
            line = line[3:].strip()
        tok = line.split()[0] if line.split() else ""
        ts = placing.parse_uint(tok, None)
        if ts is None:
            continue
        if ts > 10 ** 12:
            ts = ts / 1000.0
        if 0 < ts < 10 ** 11:
            return ts
        break
    try:
        return os.path.getmtime(path)
    except OSError:
        return None


def place_heartbeat(place_name, root="", now=None):
    """占用账里这台机器上有没有活、它的心跳最近 3 分钟内更新过。返回 (心跳时刻, 登记行) 或 (None, None)。
    心跳文件按项目根找：显式 root、登记行的 root/out、dispatch/projects 在册项目、当前目录。"""
    nowt = time.time() if now is None else now
    rows = [r for r in _lease_rows() if r.get("place") == place_name and not r.get("idle")]
    if not rows:
        return None, None
    roots = []
    def add_root(x):
        if x and os.path.isdir(str(x)):
            p = os.path.abspath(str(x))
            if p not in roots:
                roots.append(p)
    add_root(root)
    add_root(os.environ.get("FAC_PROJECT_ROOT"))
    add_root(os.getcwd())
    try:
        with open(os.path.join(CFG, "dispatch", "projects"), encoding="utf-8") as f:
            for line in f:
                if line.strip() and not line.lstrip().startswith("#"):
                    add_root(line.strip())
    except OSError:
        pass
    for r in rows:
        for k in ("root", "project_root", "root_path"):
            add_root(r.get(k))
        if str(r.get("project") or "").startswith("/"):
            add_root(r.get("project"))
    best_ts, best_row = None, None
    for r in rows:
        for k in ("heartbeat", "heartbeat_ts", "hb"):
            try:
                ts = float(r.get(k))
            except (TypeError, ValueError):
                continue
            if nowt - ts <= HEARTBEAT_FRESH_S and (not best_ts or ts > best_ts):
                best_ts, best_row = ts, r
        job, eng = r.get("job") or "", r.get("engine") or ""
        cands = []
        if r.get("heartbeat_file"):
            cands.append(r["heartbeat_file"])
        for k in ("out", "out_dir"):
            if r.get(k):
                cands.append(os.path.join(r[k], "heartbeat"))
        if job:
            for base in roots:
                if eng:
                    cands.append(os.path.join(base, "_tmp", "factory", job, "out-" + eng, "heartbeat"))
                try:
                    tf = os.path.join(base, "_tmp", "factory", job)
                    for d in os.listdir(tf):
                        if d.startswith("out-"):
                            cands.append(os.path.join(tf, d, "heartbeat"))
                except OSError:
                    pass
        for p in cands:
            ts = _heartbeat_ts(p)
            if ts is not None and nowt - ts <= HEARTBEAT_FRESH_S and (not best_ts or ts > best_ts):
                best_ts, best_row = ts, r
    return best_ts, best_row


def place_lease_rows(place_name):
    return [r for r in _lease_rows() if r.get("place") == place_name and not r.get("idle")]


def _dynamic_from_leases(place_name, static, prev_dynamic=None):
    """重置静态结果时动态项按占用账算：空闲核/内存扣掉这台机器上登记的活，其余沿用上一份动态。"""
    dyn = dict(prev_dynamic or {})
    rows = place_lease_rows(place_name)
    cpu = _fnum(static.get("cpu"), None)
    memtot = _fnum(static.get("memtot"), None)
    used_cpu = sum(_fnum(r.get("cpu")) for r in rows)
    used_mem = sum(_fnum(r.get("mem")) for r in rows)
    if cpu is not None:
        dyn["loadfree"] = _num_text(max(0.0, cpu - used_cpu))
    if memtot is not None:
        dyn["memfree"] = _num_text(max(0.0, memtot - used_mem))
    dyn.setdefault("steal", "0")
    dyn.setdefault("yieldfree", "ok")
    return dyn


def _cached_static(raw):
    static, ts = {}, 0
    if not isinstance(raw, dict):
        return static, ts
    if isinstance(raw.get("static"), dict):
        static = dict(raw["static"])
        ts = raw.get("static_ts", raw.get("ts", 0))
    elif raw.get("state") == "ok" and isinstance(raw.get("facts"), dict):
        static, _dyn = split_facts(raw.get("facts") or {})
        ts = raw.get("static_ts", raw.get("ts", 0))
    return static, ts


def _cached_dynamic(raw):
    if isinstance(raw, dict) and isinstance(raw.get("dynamic"), dict):
        return dict(raw["dynamic"])
    if isinstance(raw, dict) and raw.get("state") == "ok" and isinstance(raw.get("facts"), dict):
        _st, dyn = split_facts(raw.get("facts") or {})
        return dyn
    return {}


def _store_cache(name, data, conn, typ):
    write_cache(name, {k: v for k, v in data.items() if not str(k).startswith("_")}, conn, typ)


def _rescue_data(place, nowt, raw_cached, hb_ts):
    name, typ, conn = place["name"], place["type"], place["conn"]
    static, static_ts = _cached_static(raw_cached)
    if not static:
        return None
    dyn = _dynamic_from_leases(name, static, _cached_dynamic(raw_cached))
    data = {"state": "ok", "ts": nowt, "type": typ, "facts": dict(static, **dyn),
            "static": static, "dynamic": dyn, "static_ts": static_ts or nowt, "dynamic_ts": nowt,
            "probe_note": TIMEOUT_ALIVE_NOTE, "heartbeat_ts": hb_ts}
    _store_cache(name, data, conn, typ)
    return data


def _slow_data(place, nowt, raw_cached, fails_prev=0):
    name, typ, conn = place["name"], place["type"], place["conn"]
    static, static_ts = _cached_static(raw_cached)
    dyn = _cached_dynamic(raw_cached)
    data = {"state": "slow", "ts": nowt, "type": typ, "facts": dict(static, **dyn),
            "probe_note": MASTER_SLOW_NOTE}
    if static:
        data.update({"static": static, "static_ts": static_ts or nowt, "dynamic": dyn})
    if fails_prev:
        data["fails"] = fails_prev
    data["_timed_out"] = True
    data["_prev_fails"] = fails_prev
    _store_cache(name, data, conn, typ)
    return data


def _probe_attempt(place, script, timeout, plug):
    """探一次。返回 (facts 或 None, 是不是超时, 退出码)。"""
    typ = place.get("type")
    if typ == "local":
        return local_facts(yield_pattern(place)), False, 0
    if plug and plug.get("connect"):
        opts, host = connect_ssh(plug, place)
        if opts is None:
            return None, ("退出 -1" in host or "超时" in host), -1
        rc, out = rsh(host, script, timeout=timeout, ssh_opts=opts)
        return (parse_probe(out) if rc >= 0 else None), rc in (-1, 124), rc
    if plug and plug.get("driver"):
        rc, out, _err = run_out([plug["driver"], "probe"], timeout, env=plugin_env(place))
        return (parse_probe(out) if rc == 0 else None), rc in (-1, 124), rc
    rc, out = rsh(place.get("conn", ""), script, timeout=timeout)
    return (parse_probe(out) if rc >= 0 else None), rc in (-1, 124), rc


def probe_place(place, fresh=False, now=time.time, root="", timeout=None):
    """探一处：静态/动态两份缓存各自看时效；连不上记冷却。返回 {state, facts, static, dynamic, ts...}。
    第一次失败立刻用两倍限时再探一次；连着三次才冷却满时长。探不到时先看占用账：这台机器上有活、心跳在最近 3 分钟内，
    不算连不上，沿用上一份静态结果、动态按占用账算。同一轮两台以上超时或主控机自己太忙，按主控机慢处理、不冷却。
    只探机器。工人在自己沙箱里看得到什么另算（box_result），它有自己的缓存和有效期。"""
    name, typ, conn = place["name"], place["type"], place["conn"]
    nowt = now()
    if typ in ("batch", "ci"):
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
    plug = plugin(typ)
    if typ not in TYPES and plug is None:
        return {"state": "noplugin", "ts": nowt, "type": typ, "facts": {}}
    raw_cached = read_cache(name, conn, typ)
    if raw_cached and raw_cached.get("state") == "unreachable":
        cool_s = _fnum(raw_cached.get("cooldown"), probe_cooldown())
        if cool_s <= 0:
            cool_s = probe_cooldown()
        elapsed = nowt - _fnum(raw_cached.get("ts"), 0)
        if elapsed < cool_s:
            rem = max(1, int(math.ceil(cool_s - elapsed)))
            return dict(raw_cached, state="cooldown", cooldown=cool_s, cooldown_remaining=rem)
    cached = None if fresh else raw_cached
    static_fresh = dynamic_fresh = False
    if cached:
        if cached.get("state") == "ok":
            static_fresh = nowt - cached.get("static_ts", 0) < STATIC_TTL
            dynamic_fresh = nowt - cached.get("dynamic_ts", 0) < DYNAMIC_TTL
            if static_fresh and dynamic_fresh and not cached.get("probe_note"):
                if typ == "local":
                    cached = dict(cached)
                    facts_now = dict(cached.get("facts") or {})
                    facts_now["image"] = "ok" if image_configured() else "no"   # 生图配置派工时现看，不吃两分钟缓存
                    cached["facts"] = facts_now
                return cached
    script = probe_script(place)
    base_timeout = timeout if timeout is not None else probe_timeout() * (2 if master_slow_until(nowt) else 1)
    facts, timed_out, rc = _probe_attempt(place, script, base_timeout, plug)
    hb_ts = None
    if facts is None:
        hb_ts, _hb_row = place_heartbeat(name, root, nowt)
        if hb_ts is not None:
            rescued = _rescue_data(place, nowt, raw_cached, hb_ts)
            if rescued is not None:
                return rescued
        facts, timed_out2, rc2 = _probe_attempt(place, script, base_timeout * 2, plug)
        timed_out = timed_out or timed_out2
        if facts is None:
            hb_ts, _hb_row = place_heartbeat(name, root, nowt)
            if hb_ts is not None:
                rescued = _rescue_data(place, nowt, raw_cached, hb_ts)
                if rescued is not None:
                    return rescued
    if facts is None:
        fails_prev = int(_fnum((raw_cached or {}).get("fails"), 1 if (raw_cached or {}).get("state") == "unreachable" else 0))
        if timed_out and (master_busy() or master_slow_until(nowt)):
            mark_master_slow(nowt)
            return _slow_data(place, nowt, raw_cached, fails_prev)
        fails = fails_prev + 1
        cool_s = probe_fail_cooldown(fails)
        data = {"state": "unreachable", "ts": nowt, "type": typ, "facts": {}, "fails": fails,
                "cooldown": cool_s, "cooldown_remaining": int(math.ceil(cool_s))}
        static, static_ts = _cached_static(raw_cached)
        if static:
            data.update({"static": static, "static_ts": static_ts or nowt,
                         "dynamic": _cached_dynamic(raw_cached)})
        data["_timed_out"] = timed_out
        data["_prev_fails"] = fails_prev
        _store_cache(name, data, conn, typ)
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
    _store_cache(name, data, conn, typ)
    return data


def read_places():
    """登记：places 一行一处 <名> <类型> <连接方式> [选项…]；同名不同类型是同一处的几种用法（共用一份占用，怎么共由插件 meta 定）。
    兼容旧文件：hosts 每行当 host。仓库不认识的类型也读进来，没有本机插件的当这处不可用（resources 里写明）。"""
    out = []
    def add(name, typ, conn, *opts):
        if not any(x["name"] == name and x["type"] == typ for x in out):
            out.append({"name": name, "type": typ, "conn": conn, "opts": list(opts), "enabled": not is_place_disabled(name, typ)})
    p = os.path.join(CFG, "places")
    if os.path.isfile(p):
        with open(p, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                parts = line.split()
                if len(parts) >= 3 and TYPE_RE.fullmatch(parts[1]):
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
    return out


def ensure_local_place(rows):
    """场所表里没显式登记本机（类型 local）就补一条合成的“本机”：名字、类型、连接、选项和 read_places 的一样，
    enabled 也照 FAC_DISABLED_PLACES 判。登记里写了自己的 local 行就不动它——停用与否在 read_places 里已经标好。返回传进来的这份表。"""
    rows = rows if rows is not None else []
    if not any((r or {}).get("type") == "local" for r in rows):
        rows.insert(0, {"name": "本机", "type": "local", "conn": "", "opts": [],
                        "enabled": not is_place_disabled("本机", "local")})
    return rows


def read_rules(path=None):
    """规则表：一行「标签<TAB>条件」；条件是 | 分股、逗号分隔的 键<比较>值。构建:<工具> 这几条不在文件里手写，由工具名单生成（tool_rules）。"""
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
    return tool_rules() + rules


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


WORKERS = ("devin", "zcode", "agy", "codex", "pi", "dsh", "opencode")

SAME_FAMILY_RE = re.compile(r"^#\s*同一家[：:]\s*([A-Za-z0-9._-]+)\s*$")
CLI_LINE_RE = re.compile(r"^#\s*用的命令[：:]\s*([A-Za-z0-9._-]+)\s*$")


def _engine_file(engine):
    """这家工人自己的启动脚本（可执行的），先本机再随带的。"""
    for d in (CFG, HERE):
        p = os.path.join(d, "engines", engine)
        if os.path.isfile(p) and os.access(p, os.X_OK):   # 只认普通文件：engines/ 下的可执行目录（__pycache__）不当启动脚本
            return p
    return None


def _header_match(path, rx):
    """启动脚本开头（前 4000 字符）里第一条匹配：和“# 用的命令：”同一种读法。"""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f.read(4000).splitlines():
                m = rx.match(line)
                if m:
                    return m.group(1)
    except OSError:
        pass
    return ""


def same_family_marker(engine):
    """启动脚本里写了“# 同一家：某人”的返回那个人；没写返回空串。"""
    p = _engine_file(engine or "")
    return _header_match(p, SAME_FAMILY_RE) if p else ""


def family(engine):
    """同一家的不同档（<家>-<档>，如 devin-fast）用的是同一个命令、同一份登录和迁移授权，按家查；账号并发按档各算各的。
    启动脚本开头写了“# 同一家：X”的以写的为准（甲写乙、乙写丙跟着链走；指向自己或转圈不死循环，圈里取名字最小的那个）。"""
    cur = engine or ""
    path = []
    tier_done = False
    while True:
        if cur in path:
            cyc = path[path.index(cur):]
            return min(cyc)
        path.append(cur)
        p = _engine_file(cur)
        nxt = _header_match(p, SAME_FAMILY_RE) if p else ""
        if nxt:
            cur = nxt
            continue
        if not tier_done:
            if cur.endswith("-cloud"):
                cur = cur[:-len("-cloud")]
                tier_done = True
                continue
            base = cur.rsplit("-", 1)[0]
            if base != cur and _engine_file(base):
                cur = base
                tier_done = True
                continue
        return cur


def avoid_matches(entry, engine):
    """FAC_AVOID、FAC_PREFER 里写的一个名字（已去掉 @主机）管不管得到 engine：
    有自己启动脚本的按 family()（脚本里的“同一家：”优先）；没有脚本的只按这个名字本身比，不退到 <家> 前缀那家。"""
    entry = entry or ""
    engine = engine or ""
    if not entry or not engine:
        return False
    if _engine_file(entry):
        fam = family(entry)
        return bool(fam) and family(engine) == fam
    return engine == entry


def auth_key(engine):
    """迁移授权按哪个名字查：写了“# 同一家：”的工人按自己的名字查（命令和登录各是各的），其余照旧按家查。"""
    return (engine or "") if same_family_marker(engine or "") else family(engine)


def cli_of(engine):
    """这家工人在机器上用的是哪个命令。缺省就是家名；启动脚本里写了“# 用的命令：pi”的听它——
    自己加的工人（同一个 CLI 换个模型、换个账号）名字和命令不一样，照名字去远程找，永远是“差 工人”。
    写了“# 同一家：”的按自己的脚本查，不拿别家（如 pi）的命令去远程找。"""
    own = _engine_file(engine or "")
    if own:
        cmd = _header_match(own, CLI_LINE_RE)
        if cmd:
            return cmd
        if _header_match(own, SAME_FAMILY_RE):
            return engine
    fam = family(engine)
    for d in (CFG, HERE):
        try:
            with open(os.path.join(d, "engines", fam), encoding="utf-8", errors="replace") as f:
                for line in f.read(4000).splitlines():
                    m = CLI_LINE_RE.match(line)
                    if m:
                        return m.group(1)
            return fam
        except OSError:
            continue
    return fam


def own_workers():
    """本机自己加的、写明了用哪个命令的工人：{名字: 命令}。"""
    out = {}
    try:
        names = sorted(os.listdir(os.path.join(CFG, "engines")))
    except OSError:
        return out
    for n in names:
        if n not in WORKERS and (family(n) == n or same_family_marker(n)) and os.path.isfile(os.path.join(CFG, "engines", n)) and os.access(os.path.join(CFG, "engines", n), os.X_OK):
            c = cli_of(n)
            if c != n and c in WORKERS:
                out[n] = c
    return out


POLICY_KEYS = ("code-to-colab", "code-to-kaggle", "relay-github")   # 仓库自己的；场所插件 meta 里 policy=、repo= 的键另算，键名由插件定
KEY_RE = re.compile(r"[a-z0-9][a-z0-9-]*")
# GitHub 中转（relay-github）：把项目派活用的分支连提交历史推到用户自己 GitHub 账号下的私有仓库，缺省关、没记录等于 no。
# 开它要用户点头：--grant relay-github=yes 必须带 --relay-ack <用户同意时说的话>，原话和时间记进 policy.ack；不带就拒绝、打这段警告。
# 警告全文只有这一份：fac resources 末尾列建议值的说明、--grant 被拒时打的，都是它。中转怎么用在 scripts/relay.sh 文件头
RELAY_KEY = "relay-github"
RELAY_ACK_FILE = "policy.ack"   # 一行一条：<开它那一次的时间>\t<用户原话>
RELAY_STAMP = "%Y-%m-%dT%H:%M:%SZ"
RELAY_WHY = ("要开 GitHub 中转（relay-github=yes），先看清楚这几件事：\n"
             "1. 会把这个项目派活用的分支，连同它的提交历史，推到你自己 GitHub 账号下的一个私有仓库。\n"
             "2. 代码因此离开公司的代码平台。公司可能有规定，你自己确认能不能这样做。\n"
             "3. 用完会删分支，但 GitHub 可能保留一段时间的旧对象，删分支不等于彻底抹掉。\n"
             "4. 随时可以 fac resources --grant relay-github=no 关掉。")


def relay_stamp():
    """policy 里 relay-github 这一行行尾的 ack=<时间>（开它那一次由 write_grant 记的；关它时抹掉）。没有返回空串。"""
    p = os.path.join(CFG, "policy")
    stamp = ""
    try:
        with open(p, encoding="utf-8") as f:
            for line in f:
                k, _, rest = line.partition("=")
                if k.strip() == RELAY_KEY:
                    m = re.search(r"(?:^|\s)ack=(\S+)", rest.split("#", 1)[1]) if "#" in rest else None
                    stamp = m.group(1) if m else ""
    except OSError:
        pass
    return stamp


def relay_grant():
    """GitHub 中转有没有有效授权：判断只在这一处，relay.sh、placing.py 都问它，别处不许只看 policy 里的 yes。
    返回 (有没有, 缺了什么)。三样都要有：policy 里 relay-github=yes；这一行行尾带着开它那一次的时间（ack=…，fac resources --grant --relay-ack 写的，
    手工写的、旧文件留下的没有）；policy.ack 里有一行时间一样、原话不是空白、时间不晚于现在。缺一样都算没授权。
    改成 no 时记号抹掉，旧的同意作废，再开要新原话。"""
    pol = read_policy()
    if pol.get(RELAY_KEY) != "yes":
        return False, "policy 里 relay-github={}，没开".format(pol.get(RELAY_KEY) or "没记录")
    stamp = relay_stamp()
    if not stamp:
        return False, "policy 里 relay-github=yes，可这一行没带同意的记号（不是 fac resources --grant relay-github=yes --relay-ack 写的；手工写的不算）"
    quote, found = "", False
    try:
        with open(os.path.join(CFG, RELAY_ACK_FILE), encoding="utf-8") as f:
            for line in f:
                t, _, q = line.rstrip("\n").partition("\t")
                if t == stamp:
                    quote, found = q, True
                    break
    except OSError:
        pass
    if not found:
        return False, "policy.ack 里没有对得上的原话（要 {} 这一条）".format(stamp)
    if not quote.strip():
        return False, "policy.ack 里那一条原话是空白"
    try:
        t = calendar.timegm(time.strptime(stamp, RELAY_STAMP))
    except (ValueError, OverflowError):
        return False, "policy.ack 里那一条时间不对（{}）".format(stamp)
    if t > time.time() + 300:   # 写下的是 UTC；比现在还晚的不算（留 5 分钟给时钟的小偏差）
        return False, "policy.ack 里那一条时间比现在还晚（{}）".format(stamp)
    return True, ""


# 项目 .factory/config 能写哪些 FAC_ 键：名单只有这一份，fac 读项目配置、placing.read_project_config 都按它筛。
# PROJECT_KEYS 说的是这个项目自己：主线、CI、验收、范围、合并习惯、能去哪（只会收窄，不会放宽授权）。
# MACHINE_KEYS 是机器级的：指向本机路径、授权、账号、模型、场所、工人启动的，闸的绕过理由（只认命令行带来的），和 fac 给子进程传的运行态——
# 项目写了不算、提示一行，放到 ~/.config/factory/config 或命令行上给。新加的键两处都要归：没归的按机器级算。
# FAC_NO_ACCEPT、FAC_ACCEPT 还留在表里只是为了认出旧配置：验收闸这两个口子已经关了，写了不起作用，fac 会明说
PROJECT_KEYS = ("FAC_BASE", "FAC_FORGE", "FAC_CHECK", "FAC_CI_WORKFLOW", "FAC_CI_PREFIX", "FAC_AUTO_CI", "FAC_AUTO_REWORK", "FAC_CI_RERUN", "FAC_CI_MIN", "FAC_CI_WAIT_S", "FAC_CI_WAIT", "FAC_BATCH_BISECT", "FAC_BATCH_FLOOR", "FAC_BATCH_FLAKE_RERUN", "FAC_BATCH_FLAKE_MAX",
                "FAC_INCR_CI", "FAC_INCR_ACCEPT", "FAC_INCR_CI_MAX", "FAC_INCR_TIMEOUT_S", "FAC_ACCEPT_MIN_TMO", "FAC_TEST_ACCOUNT",
                "FAC_BATCH_REMIND_S", "FAC_SESSION_REUSE", "FAC_LEAD_STALE_S",
                "FAC_SPLIT_GATE", "FAC_SPLIT_MAX_LINES", "FAC_SPLIT_MAX_SCOPES", "FAC_SPLIT_ALLOW_BYPASS",
                "FAC_DIFF_SIZE_GATE", "FAC_MAX_DIFF_LINES", "FAC_MAX_DIFF_FILES",
                "FAC_MAX_REVIEWS", "FAC_PUBLIC", "FAC_SCOPE", "FAC_UI", "FAC_UI_TOKEN_GATE", "FAC_UI_DESIGN", "FAC_BUILD_TOOLS", "FAC_PR_FOOTER", "FAC_BACKUP_REMOTE",
                "FAC_PLACE_DENY", "FAC_HOST", "FAC_LOCAL_RUN", "FAC_NO_QUEUE", "FAC_SAMPLES", "FAC_CLOUD",
                "FAC_CODEGRAPH", "FAC_CODEGRAPH_AUTO_INIT", "FAC_CODEGRAPH_DEPTH", "FAC_CODEGRAPH_BRIEF", "FAC_REMOTE_CODEGRAPH", "FAC_CROSS_FAMILY",
                "FAC_NODE_MIN")
MACHINE_KEYS = ("FAC_HOME", "FAC_RO_ALLOW", "FAC_RO_PATHS", "FAC_MATERIAL", "FAC_NO_MATERIAL_CHECK", "FAC_RELAY_REPO", "FAC_RELAY_TIMEOUT", "FAC_TOOLS_DIR", "FAC_ENGINES", "FAC_PREFER", "FAC_AVOID", "FAC_LEAD", "FAC_LEAD_NOTIFY_CMD", "FAC_LEAD_NOTIFY_COOLDOWN_S", "FAC_LEAD_NOTIFY_TIMEOUT_S", "FAC_CAP_", "FAC_COST_", "FAC_QUOTA_",   # FAC_CAP_<工人>：账号并发；FAC_COST_<家>：收费方式；FAC_QUOTA_*：额度查询
                 "FAC_PICK_MODE", "FAC_FREE_", "FAC_DYN_", "FAC_LONG_COOLDOWN_", "FAC_CROSS_FAMILY_FALLBACK",   # 选人模式、免费池有效率与体量门槛、动态健康窗口/回收、长冷却、泵跨家回退运行态：机器级，项目 .factory/config 写了不算
                "FAC_AFFINITY_TTL", "FAC_AFFINITY_MAX_SKEW_CPU", "FAC_STARTING_CPU_S", "FAC_STARTING_MEM_S",   # 软亲和与起步预留窗：机器级，项目 .factory/config 写了不算
                "FAC_PATROL", "FAC_UPGRADE_WAKE", "FAC_PATROL_", "FAC_AUTO_ISSUE", "FAC_AUTO_ISSUE_", "FAC_NOTIFY_", "FAC_UPSTREAM_REPO",   # 巡检、升级叫醒、自动开单、通知出口与上游仓
                "FAC_PLACE", "FAC_PLACE_CONN", "FAC_PLACE_CONNECT", "FAC_PLACE_ONLY", "FAC_DISABLED_PLACES", "FAC_BLOCKED_CLIS", "FAC_YIELD", "FAC_SELF_LOCAL", "FAC_AUTO_UPDATE", "FAC_UPDATE_CHECK",
                "FAC_CHANNEL", "FAC_COMMANDS", "FAC_FACTORY_MISMATCH", "FAC_URGENT", "FAC_OVERRULE", "FAC_NO_ACCEPT", "FAC_NO_DESIGN", "FAC_NO_GOAL",
                "FAC_NO_INTAKE", "FAC_NO_TRIAL", "FAC_NO_FULLTEST", "FAC_NO_VERIFIER", "FAC_EXTRA_REVIEW", "FAC_FIX_MAIN", "FAC_SKIP_SWEEP_GATE", "FAC_ISSUE_REPO",
                "FAC_PROBE_TIMEOUT", "FAC_PROBE_COOLDOWN", "FAC_CONNECT_TIMEOUT", "FAC_SSH_TIMEOUT", "FAC_PULL_TIMEOUT", "FAC_XFER_TIMEOUT",
                "FAC_ALIVE_TIMEOUT", "FAC_STALL_MIN", "FAC_DRIVER_POLL", "FAC_QUEUE_MAX", "FAC_QUEUE_POLL", "FAC_STEP_POLL", "FAC_WATCH_POLL",
                "FAC_PUMP_POLL", "FAC_PUMP_QUEUE_MAX", "FAC_PUMP_TMO", "FAC_PUMP_RC", "FAC_PUMP_STUCK_S", "FAC_PUMP_BATCH_S", "FAC_RETRY", "FAC_POLL_RETRY",
                "FAC_AGY_MODEL", "FAC_CLAUDE_MODEL", "FAC_CODEX_MODEL", "FAC_DEVIN_MODEL", "FAC_PI_MODEL", "FAC_PI_PROVIDER", "FAC_PI_THINKING",
                "FAC_ZCODE_MODE", "FAC_ZCODE_MODEL", "FAC_ZCODE_TOOLSEARCH",
                "FAC_ACCEPT", "FAC_AUTHOR", "FAC_ENGINE", "FAC_ENGINE_SCRIPT", "FAC_JOB", "FAC_ROLE", "FAC_BRIEF", "FAC_OUT", "FAC_WORKTREE",
                "FAC_TMO", "FAC_PROJECT", "FAC_PROJECT_ROOT", "FAC_NEED_TOOLS", "FAC_STAGE", "FAC_ROUND", "FAC_GRADE_N", "FAC_SLICE", "FAC_RECOVER",
                "FAC_SAVE_WIP", "FAC_RUN_TOKEN", "FAC_LEASE_FILE", "FAC_REMOTE_PIDFILE", "FAC_NOTE_DIR", "FAC_EVIDENCE_DIR", "FAC_KIT_LOCK_WAIT",
                "FAC_INVOKED", "FAC_PATH_SH", "FAC_SCRIPTS", "FAC_SKILL_ROOT", "FAC_SCOPE_OK", "FAC_NEW_SCOPE", "FAC_WORKER_ROLE", "FAC_RW", "FAC_RWT",
                "FAC_PUSHRC", "FAC_DEV", "FAC_DIRTY", "FAC_BOX_CMD", "FAC_BOX_ENGINE", "FAC_BOX_KIT", "FAC_BOX_OUT",
                "FAC_CODEGRAPH_", "FAC_SPANNERCG_")   # CodeGraph 本机路径/超时；Spanner 全部端点与本机参数：机器级，项目 .factory/config 写了不算


def key_class(k):
    """一个 FAC_ 键归哪类：project（项目能写）、machine（只有本机能写；FAC_CAP_ 这种带下划线结尾的是前缀）、空串（名单里还没归）。"""
    if k in PROJECT_KEYS:
        return "project"
    return "machine" if k in MACHINE_KEYS or any(k.startswith(x) for x in MACHINE_KEYS if x.endswith("_")) else ""


def key_scope(k):
    """键归哪类（project/machine/空串）；和 key_class 同一处判断。"""
    return key_class(k)


def project_key(k):
    """项目 .factory/config 里这一行键名许不许。没归进名单的也按不许算。"""
    return key_class(k) == "project"


def find_project_root(start=None):
    """从 start（默认当前目录）向上找最近带 .git 或 .factory 的项目根；找不到返回 None。"""
    p = os.path.abspath(start or os.getcwd())
    if os.path.isfile(p):
        p = os.path.dirname(p)
    while True:
        if os.path.exists(os.path.join(p, ".git")) or os.path.isdir(os.path.join(p, ".factory")):
            return p
        parent = os.path.dirname(p)
        if parent == p:
            return None
        p = parent


def _read_config_kv(path, allow=None):
    """按文本读 KEY=VALUE（不当 shell 执行）：只收 FAC_ 键，键名规则同 scripts/fac；allow 为 None 收全部。"""
    out = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for raw in f:
                line = raw.rstrip("\r\n")
                if "=" not in line or line.lstrip().startswith("#"):
                    continue
                k, v = line.split("=", 1)
                if not re.fullmatch(r"FAC_[A-Z_]+", k):
                    continue
                if allow is not None and not allow(k):
                    continue
                out.append((k, v))
    except OSError:
        return out
    return out


def load_env_config(root=None):
    """给独立入口（hook.py 的各子命令、places.py 的 init）自行加载配置：
    命令行环境变量 > 项目 .factory/config（只认 PROJECT_KEYS，机器级键越权不算）> 机器 CFG/config（FAC_ 键）> 缺省。
    和 scripts/fac 的读法同一套名单（PROJECT_KEYS/MACHINE_KEYS 只有这里一份）。
    机器 config 里写了 FAC_HOME 时同步刷新模块级 CFG，后续读 places/缓存/台账都落在新目录。"""
    global CFG
    if root:
        for k, v in _read_config_kv(os.path.join(root, ".factory", "config"), allow=project_key):
            if not os.environ.get(k):
                os.environ[k] = v
    cfg = cfg_dir()
    for k, v in _read_config_kv(os.path.join(cfg, "config"), allow=lambda k: k != "FAC_INTERNAL"):
        if not os.environ.get(k):
            os.environ[k] = v
    CFG = cfg_dir()


def policy_keys():
    """policy 认哪些键：仓库自己的，加上装了的场所插件在 meta 里声明的（policy=、repo=）。"""
    out = list(POLICY_KEYS)
    for plug in plugins_installed():
        for k in (plug["meta"].get("policy"), plug["meta"].get("repo")):
            if k and KEY_RE.fullmatch(k) and k not in out:
                out.append(k)
    return tuple(out)


def workers_seen(probed):
    """探到装了的工人（缓存的探测结果也算）。"""
    seen = set()
    for r in (probed or {}).values():
        facts = r.get("facts") or {}
        for w in WORKERS:
            if facts.get("cli." + w) == "yes":
                seen.add(w)
        seen.update(n for n, c in own_workers().items() if facts.get("cli." + c) == "yes")
    return seen


def cached_probe_results(places):
    """只读缓存不新探：给 health 这类不想等探测的调用用。"""
    out = {}
    for p in places:
        c = read_cache(p["name"], p.get("conn", ""), p.get("type", ""))
        if c:
            out[(p["name"], p["type"])] = c
    return out


def missing_grants(places, probed=None):
    """还没有记录的授权项，一项一行带建议值。只问哪里探到装了的工人（没装的不烦用户）；policy 的键照列（含场所插件声明的）。"""
    if probed is None:
        probed = cached_probe_results(places)
    seen = workers_seen(probed)
    mig, pol = read_migrate(), read_policy()
    out = []
    for w in WORKERS + tuple(own_workers()):
        if seen and w not in seen:
            continue
        if w not in mig or not any(v in ("自动", "先问", "不许") for v in mig[w].values()):
            out.append(("migrate", f"{w} * 先问", f"工人 {w} 能不能迁移到别的场所（建议先问）"))
    for k in policy_keys():
        if k in pol:
            continue
        # 中转只有装了 needs_origin 插件的机器才用得上：没装的不问。这一项的说明就是警告全文（多行，fac resources 接着这一行往下列）
        if k == RELAY_KEY and not relay_used():
            continue
        out.append(("policy", f"{k}=no", RELAY_WHY if k == RELAY_KEY else f"{k}（建议先 no，问过再改）"))
    return out


def relay_used():
    """这台机器装了“那边自己去 origin 拉代码”的场所插件（meta 写 needs_origin=yes）没有：只有装了才用得上 GitHub 中转。"""
    return any(p["meta"].get("needs_origin") == "yes" for p in plugins_installed())


def is_relay_yes(kv):
    """这一项 --grant 是不是开 GitHub 中转。"""
    k, _, v = (x.strip() for x in kv.partition("="))
    return (k, v) == (RELAY_KEY, "yes")


def grant_refusal(kv, ack=""):
    """--grant 某一项该不该拒：只有 relay-github=yes 要带用户同意的原话（--relay-ack）。拒就返回要打给用户的话，不拒返回空串。"""
    if is_relay_yes(kv) and not (ack or "").strip():
        return "没写进去：--grant relay-github=yes 必须同时带 --relay-ack <用户同意时说的话>。\n" + RELAY_WHY
    return ""


def inline_comment(line):
    """配置行尾 `# …` 注释：替换授权时保留。"""
    m = re.search(r"\s+#.*$", line)
    return m.group(0) if m else ""


def write_grant(kv, ack=""):
    """--grant <键>=<值>：带 = 的写 policy；三段（工人 场所 决定）写 migrate。值不合法不写。返回写进哪个文件。
    relay-github=yes 带了原话的，原话和时间另记进 policy.ack（调用方先问过 grant_refusal，没带原话的到不了这里）。"""
    os.makedirs(CFG, exist_ok=True)
    if "=" in kv:
        k, v = (x.strip() for x in kv.split("=", 1))
        keys = policy_keys()
        if k not in keys or v not in ("yes", "no"):
            return None
        normalized = f"{k}={v}"
        p = os.path.join(CFG, "policy")
        lines = []
        if os.path.isfile(p):
            with open(p, encoding="utf-8") as f:
                lines = f.read().splitlines()
        stamp = time.strftime(RELAY_STAMP, time.gmtime()) if (k, v) == (RELAY_KEY, "yes") else ""
        done = False
        for i, line in enumerate(lines):
            if line.split("=")[0].strip() == k:
                c = inline_comment(line)
                if k == RELAY_KEY:   # 行尾的 ack 记号只有这一种写法：开它（带原话）时记下这次的时间，关它时抹掉——改成 no 以后旧的同意作废，再开要新原话
                    c = re.sub(r"\s*ack=\S*", "", c)
                    c = c if c.strip(" #\t") else ""
                    if stamp:
                        c = (c or " #") + " ack=" + stamp
                lines[i] = normalized + c
                done = True
        if not done:
            lines.append(normalized + (" # ack=" + stamp if stamp else ""))
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        if stamp:
            quote = " ".join((ack or "").split())   # 原话压成一行：这个文件一行一条
            with open(os.path.join(CFG, RELAY_ACK_FILE), "a", encoding="utf-8") as f:
                f.write(f"{stamp}\t{quote}\n")
        return "policy"
    parts = kv.split()
    if len(parts) == 3 and (parts[0] in WORKERS or parts[0] in own_workers()) and parts[2] in ("自动", "先问", "不许"):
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


def probe_all(places, fresh=False, root=""):
    """并行探测，每处按 probe_timeout() 超时；多处并行，整体不随着处数线性变长。
    同一轮两台以上超时、或主控机自己 steal 高/负载超过核数两倍：按主控机慢处理，自动放宽限时，不冷却这些机器。"""
    out = {}
    if not places:
        return out
    busy0 = master_busy(with_steal=False)
    base = probe_timeout() * (2 if (busy0 or master_slow_until()) else 1)
    with cf.ThreadPoolExecutor(max_workers=min(8, len(places))) as ex:
        futs = {ex.submit(probe_place, p, fresh, time.time, root, base): p for p in places}
        for fut in cf.as_completed(futs, timeout=None):
            p = futs[fut]
            try:
                out[(p["name"], p["type"])] = fut.result()
            except Exception as e:
                out[(p["name"], p["type"])] = {"state": "unreachable", "facts": {}, "ts": time.time(), "error": type(e).__name__}
    timed = [k for k, v in out.items() if v.get("_timed_out") and v.get("state") != "ok"]
    nowt = time.time()
    busy = busy0 or master_busy(with_steal=bool(timed))
    already_slow = any((out.get(k) or {}).get("state") == "slow" for k in timed)
    if timed and (len(timed) >= 2 or busy or already_slow):
        mark_master_slow(nowt)
        by_key = {(p["name"], p["type"]): p for p in places}
        for k in timed:
            if (out.get(k) or {}).get("state") == "slow":
                continue
            p = by_key.get(k)
            v = out.get(k) or {}
            prev_fails = int(_fnum(v.get("_prev_fails"), 0))
            raw = {"state": "slow", "static": v.get("static") or {},
                   "static_ts": v.get("static_ts", 0), "dynamic": v.get("dynamic") or {}}
            out[k] = _slow_data(p, nowt, raw, prev_fails)
    for v in out.values():
        for k in list(v):
            if str(k).startswith("_"):
                v.pop(k, None)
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
HUMAN = dict({t[0]: t[4] for t in TOOLS}, **{
    "memfree": "空闲内存不够", "diskfree": "磁盘剩余不够", "inodefree": "inode 剩余不够", "net": "出不了网",
    "cpu": "核数不够", "loadfree": "空闲核不够", "chrome": "没有能跑的 Chrome、也不是带桌面的 macOS",
    "os": "系统不对", "steal": "被宿主机收走的 CPU 太多", "type": "场所类型不符", "image": "没有生图",
})


def floor_number(name, default):
    """下限类的环境变量（FAC_DISK_MIN、FAC_INODE_MIN）：非负的有限数才采信，没设或写错用默认；写错在 stderr 提一次。"""
    raw = (os.environ.get(name) or "").strip()
    if not raw:
        return default
    try:
        v = float(raw)
    except ValueError:
        v = None
    if v is None or not math.isfinite(v) or v < 0:
        if name not in ENV_WARNED:
            print("{}={} 不是非负数，按没设算（默认 {}）".format(name, raw, default), file=sys.stderr)
            ENV_WARNED.add(name)
        return default
    return v


DISK_MIN_GB = 5        # 磁盘剩余下限（G），和规则表里 构建:<工具> 的门槛同一个数；FAC_DISK_MIN 可改
INODE_MIN_PCT = 10     # inode 剩余下限（%）；FAC_INODE_MIN 可改


def _num(v):
    try:
        return float(v) if v not in (None, "") else None
    except (TypeError, ValueError):
        return None


def _show(v):
    return str(int(v)) if float(v).is_integer() else "{:.1f}".format(v)


def low_space(facts):
    """这台机器的磁盘剩余、inode 剩余够不够派活（下限见 DISK_MIN_GB、INODE_MIN_PCT）。不够的一条一句原因，写清是哪一样、要多少、此刻多少；
    够了、探不到的（键没有，或值是 na）不说。探测和体检只看剩余空间不看 inode 的毛病出过：磁盘才用 25%，inode 已经 100%"""
    out = []
    d, dm = _num((facts or {}).get("diskfree")), floor_number("FAC_DISK_MIN", DISK_MIN_GB)
    if d is not None and d < dm:
        out.append("磁盘剩余不够（要 ≥{}G，此刻 {}G）".format(_show(dm), _show(d)))
    i, im = _num((facts or {}).get("inodefree")), floor_number("FAC_INODE_MIN", INODE_MIN_PCT)
    if i is not None and i < im:
        out.append("inode 剩余不够（要 ≥{}%，此刻 {}%）".format(_show(im), _show(i)))
    return out


def space_line(name, facts):
    """fac health 的一行：这处剩多少磁盘、inode；低于下限的写清哪一样、要多少。返回 (行, 低于下限没有)"""
    d, i = _num((facts or {}).get("diskfree")), _num((facts or {}).get("inodefree"))
    have = "磁盘剩 {}、inode 剩 {}".format(_show(d) + "G" if d is not None else "不知道",
                                        _show(i) + "%" if i is not None else "不知道")
    low = low_space(facts)
    return ("【要处理】磁盘和 inode：{} {}（下限 {}G、{}%）".format(name, "；".join(low), _show(floor_number("FAC_DISK_MIN", DISK_MIN_GB)), _show(floor_number("FAC_INODE_MIN", INODE_MIN_PCT))) if low
            else "磁盘和 inode：{} {}".format(name, have)), bool(low)


def space_report(fresh=False):
    """--space：本机和各处的磁盘、inode 剩余各一行，低于下限的标【要处理】并退出 1。探测走缓存（动态项两分钟），不另起一轮；
    缓存没有了（头一回、--fresh）逐处并行探：连不上的每处要等满探测超时，串着一处处问，场所多了就慢"""
    places = ensure_local_place(read_places())
    todo = [p for p in places if p["type"] not in ("batch", "ci")]
    got = {}
    if todo:
        with cf.ThreadPoolExecutor(max_workers=min(8, len(todo))) as ex:
            for p, r in zip(todo, ex.map(lambda p: probe_place(p, fresh=fresh), todo)):
                got[id(p)] = r
    bad = 0
    for p in places:
        if p["type"] in ("batch", "ci"):
            continue
        r = got.get(id(p)) or {}
        if r.get("state") != "ok":
            print("磁盘和 inode：{} 连不上，剩多少不知道".format(p["name"]))
            continue
        line, low = space_line(p["name"], r.get("facts") or {})
        print(line)
        bad += int(low)
    return 1 if bad else 0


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
    if key in ("memfree", "diskfree", "inodefree", "cpu", "loadfree", "steal"):
        return f"{base}（要 {op}{want}，此刻 {have}）"
    if key in TOOL_BY_KEY:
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
        r = probed.get((p["name"], p["type"]), {})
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
            if r.get("probe_note"):
                no = r["probe_note"] if no == "-" else no + "；" + r["probe_note"]
            rows.append((p["name"], p["type"], hw, " ".join(yes) or "-", probe_cell(r), no))
        elif r.get("state") == "noplugin":
            rows.append((p["name"], p["type"], "-", "-", "-", f"没有 {p['type']} 插件"))
        elif r.get("state") == "slow":
            rows.append((p["name"], p["type"], "-", "-", "-", r.get("probe_note") or MASTER_SLOW_NOTE))
        else:
            if r.get("state") == "cooldown":
                left = int(r.get("cooldown_remaining") or probe_cooldown())
                st = "连不上，冷却中（{} 秒后再试）".format(left)
            else:
                left = int(r.get("cooldown_remaining") or r.get("cooldown") or 0)
                st = "连不上" + ("，{} 秒后再试".format(left) if left else "")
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
    own = own_workers()
    for w in WORKERS + tuple(own):
        where = [p["name"] for p in places if (probed.get((p["name"], p["type"]), {}).get("facts") or {}).get("cli." + own.get(w, w)) == "yes"]
        lines.append(f"{w:<14}{('、'.join(where)) if where else '哪里都没探到（没装或 PATH 没补上）'}")
    return "\n".join(lines)


def main(argv):
    if argv and argv[0] == "init":
        return cmd_init(argv[1:])
    if "--grants-missing-count" in argv:
        print(len(missing_grants(read_places())))
        return 0
    if "--space" in argv:
        # fac health 用：本机、各处的磁盘和 inode 剩余，低于下限的标出来（退出 1）
        return space_report(fresh="--fresh" in argv)
    if "--status" in argv:
        # fac health 用：插件场所的空着/在用，原样打出
        sys.stdout.write(status_lines(read_places()))
        return 0
    fresh = "--fresh" in argv
    if "--grant" in argv:
        i = argv.index("--grant")
        # --grant 后面一项一个 键=值；--relay-ack <原话> 是给 relay-github=yes 带的用户同意原话，不占键值的位置
        kvs, ack, want_ack = [], "", False
        for a in argv[i + 1:]:
            if want_ack:
                ack, want_ack = a, False
            elif a == "--relay-ack":
                want_ack = True
            elif a.startswith("-"):
                print(f"不认识的参数：{a}。--grant 后面一项一个 <键>=<值>，relay-github=yes 另带 --relay-ack <用户同意时说的话>", file=sys.stderr)
                return 2
            else:
                kvs.append(a)
        if not kvs:
            print("用法：resources --grant <键>=<值>… 或 --grant '<工人> <场所> <自动|先问|不许>'；开 GitHub 中转要 --grant relay-github=yes --relay-ack <用户同意时说的话>", file=sys.stderr)
            return 2
        if want_ack:
            print("没写进去：--relay-ack 后面要跟用户同意时说的话", file=sys.stderr)
            return 2
        # 先核完再写：有一项要拒（relay-github=yes 没带原话）就一项都不写，警告打给用户
        for kv in kvs:
            why = grant_refusal(kv, ack)
            if why:
                print(why, file=sys.stderr)
                return 2
        for kv in kvs:
            where = write_grant(kv, ack)
            if not where:
                print(f"写不进去：{kv}。policy 只认 {'、'.join(policy_keys())}，值 yes/no；migrate 只认工人 {'、'.join(list(WORKERS) + sorted(own_workers()))}，决定 自动/先问/不许", file=sys.stderr)
                return 2
            print(f"已写进 {where}：{kv}")
        if ack and any(is_relay_yes(kv) for kv in kvs):
            print(f"用户同意的原话和时间记进了 {RELAY_ACK_FILE}")
        return 0
    places = ensure_local_place(read_places())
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
            head, *rest = note.split("\n")   # 中转那项的说明是整段警告：第一行跟着建议值，其余的缩进往下列
            print(f"  {sug}    # {head}")
            for line in rest:
                print("      " + line)
    else:
        print("== 授权都有记录")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
