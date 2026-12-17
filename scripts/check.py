#!/usr/bin/env python3
"""fac check：把一条检查命令（整套测试、全量 CI 这类重活）送去有空位的打工机上跑，主控机不跑重活。
用法：fac check [--in <工作树>] [--cpu N --mem N] [--need node,docker,…] [--committed] [--local] -- <命令>

怎么走：
1. 打包：Git 跟踪的文件加未提交的改动（--committed 只要已提交的，读的是 HEAD）。被 Git 忽略的不传；没提交过的文件里带密钥的（.env、*.pem、私钥，或内容里有真密钥的）、改动里新写进去的密钥不传，打了说明。
2. 挑机器：用 placing 现成的挑法（kind=build：构建活不要工人，--need 的工具硬筛），授权规则照旧——仓库上不去、没授权、项目排除的场所出局；
   占用账登记，收工释放。没登记远程打工机就在本机跑；--local 才在本机跑，限一件、降优先级。
3. 远程：tar 走 ssh 的标准输入传过去，解到 ~/fac/check/<项目>-<散列>/src；依赖缓存留在同目录 cache/ 下按项目放，锁文件没变就复用；
   跑完删 src。命令的输出实时带回，退出码照原样。
4. 连不上、中途断线：换一台重跑，最多 4 次；命令自己失败照实算没过。没有一台能用退 78；被 Ctrl-C 停退 130，远程进程停掉、占用释放。

退出码：命令自己的；78 没有一台机器能跑（都连不上、没授权、排队到头）；130 被停；2 用法错。
命令自己退 255 的会被当成断线（ssh 的连接错误也是 255），要区分就在命令里把它换成别的码。
可调（环境变量或 ~/.config/factory/config）：FAC_CHECK_CACHE_GB（缺省 5）每项目缓存上限；FAC_CHECK_CACHE_DAYS（缺省 7）几天没用过的缓存清掉；
FAC_QUEUE_POLL、FAC_QUEUE_MAX 排队多久再看一次、最多等多久（秒），同派工。"""
import argparse
import base64
import fcntl
import hashlib
import io
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import leak  # noqa: E402
import placing  # noqa: E402
import places as places_mod  # noqa: E402

NOWHERE = 78
TRIES = 4
COOL_S = 600
ENG, ROLE = "check", "检查"
# 看名字就是带密钥的文件；.env.example 这类占位的样例不算
SECRET_NAME = re.compile(r"(^|/)(\.env(\.[^/]+)?|\.netrc|_netrc|\.git-credentials|id_(rsa|dsa|ecdsa|ed25519)"
                         r"|[^/]*\.(pem|key|p12|pfx|jks|keystore|kdbx)|credentials[^/]*|secrets?\.[^/]*"
                         r"|service-account[^/]*|\.htpasswd|\.pgpass)$")
SECRET_OK = (".example", ".sample", ".template", ".dist")
SECRET_TEXT = re.compile(next(p for name, p in leak.PATTERNS if name == "密钥"))   # 真密钥的形状只在 leak.py 一处
# 依赖缓存：项目目录里的 (目录名, 锁文件，有哪个按哪个)；~ 开头的是家目录下的，用环境变量把位置指过去
CACHES = [("node_modules", ("package-lock.json", "pnpm-lock.yaml", "yarn.lock", "npm-shrinkwrap.json", "bun.lockb", "package.json")),
          (".venv", ("uv.lock", "poetry.lock", "Pipfile.lock", "requirements.txt", "pyproject.toml")),
          ("vendor", ("go.sum", "go.mod"))]
HOME_CACHES = [("~/.m2", ("pom.xml",), "MAVEN_OPTS", "${MAVEN_OPTS:-} -Dmaven.repo.local="),
               ("~/.gradle", ("gradle.lockfile", "build.gradle.kts", "build.gradle"), "GRADLE_USER_HOME", "")]
BIG = 2 << 20   # 内容查密钥只看这么大的文件（字节）

stop = {"on": False, "sig": 0}


def say(text):
    print("fac check：" + text, file=sys.stderr, flush=True)


def num(text, default):
    try:
        return float(text)
    except (TypeError, ValueError):
        return default


def on_sig(signum, _frame):
    stop["on"] = True
    stop["sig"] = signum


def sh(s):
    return "'" + str(s).replace("'", "'\\''") + "'"


def b64(text):
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


def decode(name, text):
    return '{0}="$(printf %s {1} | base64 -d 2>/dev/null || printf %s {1} | base64 -D)"'.format(name, b64(text))


# ── 打包 ──
def secret(rel, data):
    base = rel.rsplit("/", 1)[-1]
    if SECRET_NAME.search(rel) and not base.endswith(SECRET_OK):
        return True
    return len(data) <= BIG and bool(SECRET_TEXT.search(data.decode("utf-8", "replace")))


def snapshot(tree, committed):
    """打包成 tar.gz，返回 (路径, {没传的原因: [文件]})。"""
    out = tempfile.NamedTemporaryFile(prefix="fac-check-", suffix=".tgz", delete=False)
    skipped = {"带密钥的文件": [], "被 Git 忽略的": []}
    if committed:
        raw = subprocess.run(["git", "-C", tree, "archive", "--format=tar", "HEAD"], capture_output=True, stdin=subprocess.DEVNULL)
        if raw.returncode:
            raise OSError("git archive 没跑成：" + raw.stderr.decode("utf-8", "replace").strip())
        dst = tarfile.open(fileobj=out, mode="w:gz", compresslevel=1)
        src = tarfile.open(fileobj=io.BytesIO(raw.stdout), mode="r:")
        for m in src:
            data = src.extractfile(m).read() if m.isreg() else b""
            dst.addfile(m, io.BytesIO(data) if m.isreg() else None)   # 全是已经提交的，不按密钥筛（理由见下面 blocked）
        src.close()
        dst.close()
        out.close()
        return out.name, skipped
    def names(*args):
        return [x for x in subprocess.run(["git", "-C", tree, "ls-files", "-z"] + list(args), capture_output=True, stdin=subprocess.DEVNULL).stdout.split(b"\0") if x]
    # 已经提交进仓库的不按密钥筛：派工时整条分支本来就推到那台机器上，这里拦只会让检查缺文件（credentials.ts、测试里的假密钥）。
    # 改过的，只拦这次新写进去的密钥；没提交过的照旧按名字和内容拦
    in_head = set(x for x in subprocess.run(["git", "-C", tree, "ls-tree", "-r", "-z", "--name-only", "HEAD"], capture_output=True, stdin=subprocess.DEVNULL).stdout.split(b"\0") if x)
    changed = set(x for x in subprocess.run(["git", "-C", tree, "diff", "-z", "--name-only", "--no-renames", "HEAD"], capture_output=True, stdin=subprocess.DEVNULL).stdout.split(b"\0") if x)

    def blocked(raw, rel, data):
        if raw not in in_head:
            return secret(rel, data)
        if raw not in changed or not SECRET_TEXT.search(data[:BIG].decode("utf-8", "replace")):
            return False
        old = subprocess.run(["git", "-C", tree, "show", "HEAD:" + rel], capture_output=True, stdin=subprocess.DEVNULL).stdout
        have = set(m.group(0) for m in SECRET_TEXT.finditer(old.decode("utf-8", "replace")))
        return any(m.group(0) not in have for m in SECRET_TEXT.finditer(data.decode("utf-8", "replace")))
    ignored = set(names("-ci", "--exclude-standard"))   # 跟踪着的、又被忽略规则配上的
    dst = tarfile.open(fileobj=out, mode="w:gz", compresslevel=1)
    for raw in sorted(set(names("--cached")) | set(names("--others", "--exclude-standard"))):
        rel = raw.decode("utf-8", "replace")
        full = os.path.join(tree, rel)
        if raw in ignored:
            skipped["被 Git 忽略的"].append(rel)
            continue
        try:
            if os.path.islink(full):
                if blocked(raw, rel, os.readlink(full).encode("utf-8", "replace")):
                    raise ValueError("secret")
                dst.add(full, arcname=rel, recursive=False)
            elif os.path.isfile(full):
                with open(full, "rb") as f:
                    data = f.read(BIG + 1)
                if blocked(raw, rel, data):
                    raise ValueError("secret")
                dst.add(full, arcname=rel, recursive=False)
        except ValueError:
            skipped["带密钥的文件"].append(rel)
        except (OSError, UnicodeEncodeError):
            skipped.setdefault("读不了的", []).append(rel)   # 删掉的、名字编不成的
    dst.close()
    out.close()
    return out.name, skipped


def lock_hash(tree, name, committed):
    """锁文件内容的散列，没有锁文件是空串。--committed 的读 HEAD 里的。"""
    if committed:
        got = subprocess.run(["git", "-C", tree, "show", "HEAD:" + name], capture_output=True, stdin=subprocess.DEVNULL)
        data = got.stdout if got.returncode == 0 else b""
    else:
        try:
            with open(os.path.join(tree, name), "rb") as f:
                data = f.read()
        except OSError:
            data = b""
    return hashlib.sha1(data).hexdigest()[:16] if data else ""


def cache_plan(tree, committed):
    """这次接哪些缓存：[(缓存目录名, 锁文件散列, 环境变量名, 值的前缀)]，没有锁文件的不接。"""
    plan = []
    for name, locks in CACHES:
        plan.append((name, locks, "", ""))
    plan.extend(HOME_CACHES)
    out = []
    for name, locks, env, pre in plan:
        h = next((x for x in (lock_hash(tree, n, committed) for n in locks) if x), "")
        if h:
            out.append((name.lstrip("~/"), h, env, pre))
    return out


# ── 远程脚本（POSIX sh，Linux 和 macOS 都能跑）──
def head(rid):
    return 'RD="$HOME/fac/check/' + rid + '"'


def setup_script(rid, plan):
    caps = num(os.environ.get("FAC_CHECK_CACHE_GB"), 5)
    days = int(num(os.environ.get("FAC_CHECK_CACHE_DAYS"), 7))
    old = int(num(os.environ.get("FAC_CHECK_CACHE_OLD_DAYS"), 14))
    L = ["set -e", head(rid), "mkdir -p \"$RD/cache\"", "rm -f \"$RD/run.rc\"", "T=\"$RD/src.tgz\"", "cat > \"$T.tmp\"", "mv \"$T.tmp\" \"$T\"",
         "rm -rf \"$RD/src.new\"", "mkdir \"$RD/src.new\"", "tar -xzf \"$T\" -C \"$RD/src.new\"", "rm -f \"$T\"", ": > \"$RD/env.sh\""]
    for name, h, env, pre in plan:
        L += ['c="$RD/cache/' + name + '"',
              "if [ -e \"$c/.lock\" ] && [ \"$(cat \"$c/.lock\")\" = " + sh(h) + " ]; then :; else rm -rf \"$c\"; mkdir -p \"$c\"; printf %s " + sh(h) + " > \"$c/.lock\"; fi",
              "touch \"$c/.used\""]
        if env:
            L.append("printf 'export %s=\"%s%s\"\\n' " + sh(env) + " " + sh(pre) + " \"$c\" >> \"$RD/env.sh\"")
        else:
            L += ["rm -rf \"$RD/src.new/" + name + "\"", "ln -s \"$c\" \"$RD/src.new/" + name + "\""]
    L += ["rm -rf \"$RD/src\"", "mv \"$RD/src.new\" \"$RD/src\"",
          "# 别的缓存：几天没用的、别个项目的老目录，顺手清",
          "find \"$RD/cache\" -mindepth 1 -maxdepth 1 -type d -mtime +" + str(max(days, 1)) + " -exec rm -rf {} + 2>/dev/null",
          "find \"$HOME/fac/check\" -mindepth 1 -maxdepth 1 -type d -mtime +" + str(max(old, 1)) + " -exec rm -rf {} + 2>/dev/null",
          "# 上限：超了从最久没用的删起",
          "used=$(du -sk \"$RD/cache\" 2>/dev/null | cut -f1)",
          "if [ \"${used:-0}\" -gt " + str(int(caps * 1048576)) + " ]; then",
          "  for d in $(ls -1tr \"$RD/cache\" 2>/dev/null); do rm -rf \"$RD/cache/$d\"; used=$(du -sk \"$RD/cache\" 2>/dev/null | cut -f1); [ \"${used:-0}\" -le " + str(int(caps * 1048576)) + " ] && break; done",
          "fi"]
    return "\n".join(L)


def run_script(rid, cmd):
    return "\n".join([
        head(rid), "cd \"$RD/src\" || exit 127", "[ -f \"$RD/env.sh\" ] && . \"$RD/env.sh\"", decode("CMD", cmd),
        'if command -v setsid >/dev/null 2>&1; then setsid sh -c "$CMD" < /dev/null & elif command -v python3 >/dev/null 2>&1; then python3 -c "import os,sys; os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])" sh -c "$CMD" < /dev/null & else sh -c "$CMD" < /dev/null & fi',
        "pid=$!", "echo \"$pid\" > \"$RD/run.pid\"; rm -f \"$RD/run.rc\" \"$RD/run.drop\"",
        "# 看门狗：这条连接没了（父进程换了）就停掉它，不留远程孤儿；先写 run.drop，防止被看门狗 TERM 后的 143 误写成命令正常退出的 run.rc",
        'p0="$PPID"',
        "( while kill -0 \"$pid\" 2>/dev/null; do [ \"$(ps -o ppid= -p $$ 2>/dev/null | tr -d ' ')\" = \"$p0\" ] || { : > \"$RD/run.drop\"; kill -s TERM -- \"-$pid\" 2>/dev/null || kill -s TERM \"$pid\" 2>/dev/null; break; }; sleep 2; done ) &",
        "wait \"$pid\"; rc=$?", "[ -f \"$RD/run.drop\" ] || echo \"$rc\" > \"$RD/run.rc\"", "exit \"$rc\""])


def kill_script(rid):
    return "\n".join([
        head(rid), "[ -f \"$RD/run.pid\" ] || exit 0", "[ -f \"$RD/run.rc\" ] && exit 0", "pid=$(cat \"$RD/run.pid\")",   # 写了 run.rc 的是自己跑完的，没什么可停
        "case \"$pid\" in ''|*[!0-9]*) exit 0;; esac",
        "kids() { ps -eo pid=,ppid= 2>/dev/null | awk -v p=\"$1\" '$2==p{print $1}'; }",
        "tree() { for c in $(kids \"$1\"); do tree \"$c\"; done; printf '%s\\n' \"$1\"; }",
        "list=\"$(tree \"$pid\")\"",
        "kill -s TERM -- \"-$pid\" 2>/dev/null; for p in $list; do kill -s TERM -- \"-$p\" 2>/dev/null; kill -s TERM \"$p\" 2>/dev/null; done",
        "i=0; while [ \"$i\" -lt 20 ]; do left=0; kill -0 -- \"-$pid\" 2>/dev/null && left=1; for p in $list; do kill -0 \"$p\" 2>/dev/null && left=1; done; [ \"$left\" = 0 ] && break; sleep 0.25; i=$((i+1)); done",
        "kill -s KILL -- \"-$pid\" 2>/dev/null; for p in $list; do kill -0 \"$p\" 2>/dev/null && { kill -s KILL -- \"-$p\" 2>/dev/null; kill -s KILL \"$p\" 2>/dev/null; }; done",
        "rm -f \"$RD/run.pid\""])


def clean_script(rid):
    return "\n".join([head(rid), "rm -rf \"$RD/src\" \"$RD/src.new\" \"$RD/src.tgz\" \"$RD/run.pid\" \"$RD/run.rc\" \"$RD/run.drop\" \"$RD/env.sh\""])


def rc_script(rid):
    """把远程写下的 run.rc 读回来：没有或不是整数就退非 0。"""
    return "\n".join([
        head(rid), "[ -f \"$RD/run.rc\" ] || exit 1",
        "c=$(cat \"$RD/run.rc\" 2>/dev/null)",
        "case \"$c\" in ''|*[!0-9]*) exit 2;; esac",
        "printf %s \"$c\"", "exit 0"])


# ── ssh ──
def ssh_base(sel):
    opts, host = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=6"], sel.get("conn") or sel["name"]
    if sel.get("connect"):
        plug = places_mod.plugin_of(sel["type"]) or {}
        got, why = places_mod.connect_ssh(plug, sel)
        if got is None:
            raise ConnectionError("connect 没备好通道：" + why)
        opts, host = opts + got, why
    return ["ssh"] + opts + [host]


def run_quiet(cmd, data=None):
    """一条不带回输出的远程命令：退出码。data 给了就走标准输入传过去。"""
    try:
        if data is None:
            p = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True)
        else:
            with open(data, "rb") as f:
                p = subprocess.run(cmd, stdin=f, capture_output=True)
    except OSError as e:
        return "跑不起来：" + str(e), 127
    return p.stderr.decode("utf-8", "replace").strip(), p.returncode


def run_out(cmd):
    """一条取标准输出的远程命令：返回 (输出, 退出码)。"""
    try:
        p = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True)
    except OSError:
        return "", 127
    return p.stdout.decode("utf-8", "replace").strip(), p.returncode


def pump(src, dst):
    while True:
        b = src.read1(65536)
        if not b:
            break
        dst.write(b)
        dst.flush()


def run_stream(cmd, cwd=None):
    """起一条命令，输出实时转给自己的标准输出、标准错误，返回退出码。stop 置位了就按进程号停它。"""
    p = subprocess.Popen(cmd, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    threads = [threading.Thread(target=pump, args=(p.stdout, sys.stdout.buffer), daemon=True),
               threading.Thread(target=pump, args=(p.stderr, sys.stderr.buffer), daemon=True)]
    for t in threads:
        t.start()
    while p.poll() is None:
        if stop["on"]:
            p.terminate()
            try:
                p.wait(5)
            except subprocess.TimeoutExpired:
                p.kill()
        time.sleep(0.05)
    for t in threads:
        t.join(10)
    return p.returncode


def far(sel, script, data=None):
    try:
        return run_quiet(ssh_base(sel) + [script], data)
    except ConnectionError as e:
        return str(e), 255


# ── 挑机器 ──
def pick(root, job, brief, ticket, pid, local_only):
    last = placing.place(root, job, ENG, ROLE, brief, register=True, kind="build", local_only=local_only, skip_local=not local_only,
                         fresh=True, ticket=ticket, owner_pid=pid, note="")
    return last


def choose(root, job, brief, pid, local_only):
    """选一处，登记占用，返回 (选中的那处, "")；选不到返回 (整数退出码, 说明)，被停是 (130, "")。"""
    started = time.time()
    poll = num(os.environ.get("FAC_QUEUE_POLL"), 15)
    maximum = num(os.environ.get("FAC_QUEUE_MAX"), 3600)
    ticket = {"job": job, "engine": ENG, "pid": pid, "proc_start": placing.process_start(pid), "created": started, "places": [],
              "project": os.path.basename(root)}
    try:
        while True:
            last = pick(root, job, brief, ticket, pid, local_only)
            req = last["requirements"]
            for e in req.get("need_errors") or []:
                say(e)
            if req.get("need_errors"):
                return 2, "“--need”里有不认识的词"
            sel = last.get("selected")
            if sel:
                sel["queued_s"] = int(time.time() - started)
                return sel, ""
            evs = last.get("evaluations") or []
            if local_only:
                return None, ""   # --local：本机忙不排队，照跑
            if not evs:
                print(placing.human_plan(last, queue_ok=False), file=sys.stderr)
                return NOWHERE, "没有登记远程打工机，也没有一处能去"
            if placing.nowhere_fits(evs):
                print(placing.human_plan(last, queue_ok=False), file=sys.stderr)
                return NOWHERE, "没有一处整台装得下"
            if all(not ev.get("hard") for ev in evs):
                print(placing.human_plan(last, queue_ok=False), file=sys.stderr)
                return NOWHERE, "各处都连不上、没授权或缺工具，等不来"
            line = placing.queue_line(last) + "，{:g} 秒后再看，最多等 {} 分钟".format(poll, int(maximum / 60))
            if line != getattr(choose, "shown", ""):
                choose.shown = line
                say(line)
            if stop["on"]:
                return 130, ""
            if time.time() - started >= maximum:
                say(line)
                return NOWHERE, "排队超过 {} 分钟，没有一处放得下".format(int(maximum / 60))
            time.sleep(poll)
    finally:
        if ticket.get("file"):
            try:
                os.unlink(ticket["file"])
            except OSError:
                pass


def remote_run(sel, rid, plan, cmd, tree_tar):
    """在这一处跑完。返回 (退出码或 None, 怎么收的: done|lost|stop, 说明)。"""
    try:
        base = ssh_base(sel)
    except ConnectionError as e:
        return None, "lost", str(e)
    err, rc = run_quiet(base + [setup_script(rid, plan)], tree_tar)
    if rc:
        return None, "lost", "传不上去（{}）{}".format(rc, "：" + err.splitlines()[-1] if err else "")
    if stop["on"]:
        far(sel, kill_script(rid))
        far(sel, clean_script(rid))
        return 130, "stop", ""
    rc = run_stream(base + [run_script(rid, cmd)])
    lost = False
    if rc == 255 and not stop["on"]:
        # 远程的 run.rc 才算数：写了就是命令自己退 255，没写才是连接断了（ssh 的连接错误也是 255）
        got, grc = run_out(base + [rc_script(rid)])
        if grc == 0 and got.isdigit():
            rc = int(got)
        else:
            lost = True
    if rc == 255 or rc != 0 or stop["on"]:
        # 没正常收尾的（断线、被停、没过）都补一刀：远程那边可能还在跑。看门狗两秒内也会停它，这里不等它
        far(sel, kill_script(rid))
    err, crc = far(sel, clean_script(rid))
    if crc:
        say("远程目录没清掉：~/fac/check/{}（{}）。下次在这台跑会顺手清".format(rid, sel["name"]))
    if lost:
        return None, "lost", "连接断了"
    return (130 if stop["on"] or rc == 130 else rc), ("stop" if stop["on"] else "done"), ""


def local_run(tree, cmd):
    """在本机跑：限一件（内核锁），降优先级。"""
    os.makedirs(places_mod.CFG, exist_ok=True)
    fd = os.open(os.path.join(places_mod.CFG, "check-local.lock"), os.O_RDWR | os.O_CREAT, 0o600)
    told = False
    try:
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                if not told:
                    told = True
                    say("本机已有一件检查在跑（限一件），等它完")
                if stop["on"]:
                    return 130
                time.sleep(0.5)
        nice = ["nice", "-n", "19"] if shutil.which("nice") else []
        return run_stream(nice + ["sh", "-c", cmd], cwd=tree)
    finally:
        os.close(fd)


def usage():
    return ("用法：fac check [--in <工作树>] [--cpu N --mem N] [--need node,docker,…] [--committed] [--local] -- <命令>\n"
            "       整套测试、全量 CI 这类重活送去有空位的打工机跑；本机只跑单个测试文件。退出码：命令自己的；78 没有一台机器能跑；130 被停")


def main(argv):
    if "--" in argv:
        i = argv.index("--")
        head_args, words = argv[:i], argv[i + 1:]
    else:
        head_args, words = argv, []
    ap = argparse.ArgumentParser(prog="fac check", usage=usage())
    ap.add_argument("--in", dest="tree", default="")
    ap.add_argument("--cpu", type=float, default=2.0)
    ap.add_argument("--mem", type=float, default=3.0)
    ap.add_argument("--need", default="")
    ap.add_argument("--committed", action="store_true")
    ap.add_argument("--local", action="store_true")
    ap.add_argument("--root", default="", help=argparse.SUPPRESS)
    ap.add_argument("--scripts", default="", help=argparse.SUPPRESS)
    args = ap.parse_args(head_args)
    if not words:
        print(usage(), file=sys.stderr)
        return 2
    cmd = words[0] if len(words) == 1 else " ".join(shlex.quote(w) for w in words)
    for sig in ("SIGINT", "SIGTERM", "SIGHUP"):
        if hasattr(signal, sig):
            signal.signal(getattr(signal, sig), on_sig)
    root = os.path.abspath(args.root) if args.root else ""
    if not root:
        top = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], capture_output=True, stdin=subprocess.DEVNULL, text=True)
        if top.returncode:
            print("不在 git 仓库里", file=sys.stderr)
            return 2
        root = top.stdout.strip()
        if os.path.basename(root) == ".git":
            root = os.path.dirname(root)
    tree = os.path.abspath(args.tree) if args.tree else os.getcwd()
    got = subprocess.run(["git", "-C", tree, "rev-parse", "--show-toplevel"], capture_output=True, stdin=subprocess.DEVNULL, text=True)
    if got.returncode:
        print("fac check：{} 不是 Git 工作树".format(tree), file=sys.stderr)
        return 2
    tree = got.stdout.strip()
    if args.need:
        need = [x for x in re.split(r"[,\s]+", args.need) if x]
    else:
        need = []
    if args.cpu <= 0 or args.mem <= 0:
        print("fac check：--cpu、--mem 要写正数", file=sys.stderr)
        return 2
    project = os.path.basename(root)
    job = "check-" + str(os.getpid())
    pid = os.getpid()
    try:
        tree_tar, skipped = snapshot(tree, args.committed)
    except OSError as e:
        print("fac check：打包没成：" + str(e), file=sys.stderr)
        return 2
    brief = None
    try:
        for why, items in skipped.items():
            if items:
                say("没传（{}）：{}".format(why, "、".join(items[:20]) + ("…共 {} 个".format(len(items)) if len(items) > 20 else "")))
        remotes = [p for p in places_mod.read_places() if p["type"] != "local"]
        brief = tempfile.NamedTemporaryFile(prefix="fac-check-brief-", suffix=".md", delete=False, mode="w", encoding="utf-8")
        brief.write("# fac check\n资源：cpu={:g} mem={:g}\n".format(args.cpu, args.mem) + ("需要：" + " ".join(need) + "\n" if need else ""))
        brief.close()
        if args.local or not remotes:
            say("在本机跑" + ("（限一件、降优先级）" if args.local else "：没登记远程打工机"))
            return local_run(tree, cmd)
        plan = cache_plan(tree, args.committed)
        rid = "c-{}-{}".format(re.sub(r"[^A-Za-z0-9._-]", "_", project)[:40], hashlib.sha1(root.encode("utf-8")).hexdigest()[:8])
        fails = []
        for n in range(1, TRIES + 1):
            if stop["on"]:
                return 130
            sel, why = choose(root, job, brief.name, pid, False)
            if not isinstance(sel, dict):
                # 末行一眼看出没跑成、为什么：主幕僚只看末尾
                print("没有一台机器能跑这个检查{}：{}".format("（试了 {} 次）".format(n - 1) if fails else "", why), file=sys.stderr) if why else None
                return sel
            lease = sel.get("lease_file")
            try:
                say("第 {} 次：{}{}".format(n, placing.place_label(sel["type"], sel["name"]), "（排了 {} 秒）".format(sel["queued_s"]) if sel.get("queued_s") else ""))
                rc, how, text = remote_run(sel, rid, plan, cmd, tree_tar)
            finally:
                if lease:
                    placing.release_lease(lease, pid)
            if how != "lost":
                return rc
            fails.append("{}：{}".format(sel["name"], text))
            placing.mark_cooldown(sel["name"], project, COOL_S, "fac check 连不上")
            if stop["on"]:
                return 130
            say("第 {} 次没跑成（{}），换一台重跑".format(n, text))
        print("没有一台机器能跑这个检查（试了 {} 次）：{}".format(len(fails), "；".join(fails)), file=sys.stderr)
        return NOWHERE
    finally:
        for path in (tree_tar, brief.name if brief else ""):
            if path:
                try:
                    os.unlink(path)
                except OSError:
                    pass


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        sys.exit(130)
