#!/usr/bin/env python3
"""开工流程：一条命令，一次一步，过了才有下一步（fac start）。

Input:  项目根（git 仓库；由 fac 传入）。可选 --json、--小活、--user/--ack <用户原话>。
Output: _tmp/factory/start.json（每步编号、状态、证据、时间、指纹）；贵的 M2、P6 结果记在本机
        ~/.config/factory/start/ 下，带指纹和 7 天有效期（一台机器一次）。
Pos:     fac start 调它；fac add / 直接放进队列 / 泵收活走同一处 job_gate()；fac/pump 不重写检查：
         M1 真跑工具、M2 真派一句话、P1 调 fac init + 查主线/config/_tmp/CI、P2 fac align --check（有才查）、
         P3 fac goal + 用户点头原话、P4 versions.md 一行在做、P5 verify-check、P6 真跑一件到审验 CI。
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import placing  # noqa: E402   # scripts/placing.py：边界闸——从文件读数、删和拷回各走一个入口
import places  # noqa: E402   # scripts/places.py：“# 用的命令：”和本机 CLI 策略护栏（YCP_BLOCKED_HARNESSES / FAC_BLOCKED_CLIS）的同一套名字解析
try:
    import issue_report  # noqa: E402   # scripts/issue_report.py：工厂自身 Bug 授权档位、首次向导与上报草稿
except ImportError:  # 旧副本只拷了部分脚本时降级：不影响开工主流程
    issue_report = None

SKILL = os.path.dirname(HERE)
GATE_EXIT = 78
CACHE_TTL = 7 * 86400
LEGACY_BLOCK_FROM = "0.14.0"   # 从这一版起，老项目缺的开工步骤也拦（这一版只提示）
STEPS_FULL = ("M1", "M2", "P1", "P2", "P3", "P4", "P5", "P6")
STEPS_SMALL = ("M1", "M2", "P1", "P3")
SELF_JOBS = ("verifier", "start-trial", "start-p6", "fac-start-trial", "fac-start-p6")
STEP_NAMES = {
    "M1": "工具齐", "M2": "工人能用", "P1": "仓库接好", "P2": "提示词不打架",
    "P3": "目标", "P4": "这一版做什么", "P5": "验收手段", "P6": "试跑一件",
}
CODEGRAPH_INSTALL_CMD = "curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh"
CODEGRAPH_NPM_CMD = "npm i -g @colbymchenry/codegraph"
CODEGRAPH_MCP_CMD = "codegraph install -y"
CODEGRAPH_INIT_CMD = "codegraph init -y --local-only ."


def now_iso():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def write_json(path, data):
    d = os.path.dirname(path)
    try:
        os.makedirs(d, exist_ok=True)
    except OSError:
        pass
    tmp = path + ".tmp.%d" % os.getpid()
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=True)
            f.write("\n")
        os.replace(tmp, path)
        return True
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        return False



def tmp_ok(root):
    """本项目的 _tmp 和 _tmp/factory 必须是真目录（不能是软链接指到外面）：写完、拷回、删都只碰它们下面。"""
    rr = os.path.realpath(root)
    tmp = os.path.join(rr, "_tmp")
    tr = os.path.realpath(os.path.join(root, "_tmp"))
    fr = os.path.realpath(os.path.join(root, "_tmp", "factory"))
    return (tr == tmp or tr.startswith(tmp + os.sep)) and (fr == os.path.join(tmp, "factory") or fr.startswith(os.path.join(tmp, "factory") + os.sep))

def fp_of(parts):
    h = hashlib.sha256()
    if isinstance(parts, str):
        parts = [parts]
    for p in parts:
        h.update(str(p).encode("utf-8", "replace"))
        h.update(b"\0")
    return h.hexdigest()


def file_fp(path):
    try:
        with open(path, "rb") as f:
            return hashlib.sha256(f.read()).hexdigest()
    except OSError:
        return ""


def fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def cache_path(name="m2.json"):
    return os.path.join(fac_home(), "start", name)


def load_cache(name="m2.json"):
    try:
        return json.load(open(cache_path(name), encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def save_cache(name, obj):
    write_json(cache_path(name), obj)


def run(cmd, cwd=None, timeout=30, env=None):
    e = dict(os.environ)
    if env:
        e.update(env)
    try:
        p = subprocess.run(cmd, cwd=cwd, env=e, stdin=subprocess.DEVNULL,
                           capture_output=True, text=True, errors="replace", timeout=timeout)
        return p.returncode, (p.stdout or ""), (p.stderr or "")
    except subprocess.TimeoutExpired:
        return 124, "", "超时"
    except OSError as ex:
        return 127, "", str(ex)


def current_version():
    t = read_text(os.path.join(SKILL, "SKILL.md"))
    m = re.search(r"^> ([0-9][^ ]*) ", t, re.M)
    return m.group(1) if m else "0.0.0"


def ver_tuple(v):
    m = re.match(r"(\d+)\.(\d+)(?:\.(\d+))?", v or "")
    if not m:
        return (0, 0, 0)
    return (int(m.group(1)), int(m.group(2)), int(m.group(3) or 0))


def ver_key(v):
    """版本排序：0.11.0-beta.9 < 0.11.0；认不出的算最老（老项目）。"""
    v = (v or "").strip()
    m = re.match(r"(\d+)\.(\d+)(?:\.(\d+))?(?:-beta\.(\d+))?", v)
    if not m:
        return (0, 0, 0, 0, 0)
    base = (int(m.group(1)), int(m.group(2)), int(m.group(3) or 0))
    if m.group(4):
        return base + (0, int(m.group(4)))
    return base + (1, 0)


def legacy_blocked():
    """到了 LEGACY_BLOCK_FROM 才拦；测试版（x.y.z-beta.n）排在同号正式版前面，还不算到了：测试期只提示，转正式版才拦。"""
    return ver_key(current_version()) >= ver_key(LEGACY_BLOCK_FROM)


def start_file(root):
    return os.path.join(root, "_tmp", "factory", "start.json")   # 运行记录，不进 Git：放 .factory 会被一起提交，之后每跑一次都改它，拉不动主线


def load_start(root):
    try:
        d = json.load(open(start_file(root), encoding="utf-8"))
        if isinstance(d, dict):
            return d
    except (OSError, ValueError):
        pass
    return {}


def save_start(root, data):
    if not tmp_ok(root):   # 运行记录写进 _tmp/factory：_tmp 是软链接指到外面的不写
        return False
    try:
        os.makedirs(os.path.dirname(start_file(root)), exist_ok=True)
    except OSError:
        return False
    return write_json(start_file(root), data)


def is_old_project(root):
    """在这个版本之前就有 landed 记录的项目。landed.tsv 在 _tmp/factory/ 下（旧项目本来就有的账本）；
    .factory/landed.tsv 也认（手工搬过去的），自检夹具用 _tmp/factory/.legacy-start 标明自己模拟老项目。
    这一版自己合出来的 landed 记录（版本等于当前版）不算老项目。"""
    cur = ver_key(current_version())
    for p in (os.path.join(root, "_tmp", "factory", "landed.tsv"),
              os.path.join(root, ".factory", "landed.tsv")):
        for line in read_text(p).splitlines():
            if not line.strip():
                continue
            cols = line.split("\t")
            v = cols[1] if len(cols) > 1 else ""
            if ver_key(v) < cur:
                return cols
    if os.path.isfile(os.path.join(root, "_tmp", "factory", ".legacy-start")):
        return ["legacy"]
    return None


def old_allowed(root):
    return bool(is_old_project(root)) and not legacy_blocked()


def engine_dirs():
    cfg = fac_home()
    return [os.path.join(cfg, "engines"), os.path.join(HERE, "engines")]


def engine_script(name):
    for d in engine_dirs():
        p = os.path.join(d, name)
        if os.access(p, os.X_OK) and os.path.isfile(p):
            return p
    return ""


def _config_engines():
    """本机 config（$FAC_HOME/config）里的 FAC_ENGINES：没写返回 None，写了（含空值）原样返回。"""
    try:
        with open(os.path.join(fac_home(), "config"), encoding="utf-8", errors="replace") as f:
            for line in f:
                k, sep, v = line.rstrip("\n").partition("=")
                if sep and k.strip() == "FAC_ENGINES":
                    return v.strip()
    except OSError:
        pass
    return None


def engine_candidates():
    """本机候选工人：FAC_ENGINES 指定的，或者配置目录里的脚本；随带的脚本要有对应命令才算。
    FAC_ENGINES（环境或本机 config）优先；里面只有 none（大小写无关）就是全关，直接返回 []，
    绝不回退去扫 engines/ 目录，也不把 none 当引擎名。"""
    names = []
    raw = os.environ.get("FAC_ENGINES")
    if raw is None:
        raw = _config_engines() or None   # 本机 config 写了空值当没写（和 quota.list_engines 同一口径）
    if raw is not None:
        for x in re.split(r"[,\s]+", raw.strip()):
            if x and x.lower() != "none" and x not in names:
                names.append(x)
        return names
    for d in engine_dirs():
        try:
            for n in sorted(os.listdir(d)):
                p = os.path.join(d, n)
                if n.startswith(".") or not os.path.isfile(p) or not os.access(p, os.X_OK):
                    continue
                if d.endswith(os.sep + "engines") and os.path.realpath(d) == os.path.realpath(os.path.join(HERE, "engines")):
                    if not shutil.which(n):
                        continue
                if n not in names:
                    names.append(n)
        except OSError:
            pass
    return names


def family(name):
    n = name or ""
    if n.endswith("-cloud"):
        return n[:-6]
    base = n.rsplit("-", 1)[0]
    if base != n and (engine_script(base) or os.path.isfile(os.path.join(HERE, "engines", base))):
        return base
    return n


def engine_fingerprint(cands):
    parts = ["FAC_ENGINES=" + os.environ.get("FAC_ENGINES", "")]
    for k in sorted(os.environ):
        if k.startswith("FAC_") and any(x in k for x in ("MODEL", "PROVIDER", "THINKING", "MODE", "TOOLSEARCH")):
            parts.append(k + "=" + os.environ[k])
    for n in cands:
        p = engine_script(n)
        parts.append("%s|%s|%s" % (n, p, file_fp(p) if p else ""))
    return fp_of(parts)


def _blocked_cli(name):
    """这家工人命中的本机 CLI 是否被策略挡住：和 scripts/quota.py 的 blocked_local_cli 同一套口径（改一处就改两处）。
    places.resolve_blocked_local_harness() 有了就先用它；没有就按同一套口径读环境变量：CLI 取 places.cli_of()
    （“# 用的命令：”优先），只比命令名，路径和软链写法归一成末段；名单没配就是不拦。"""
    fn = getattr(places, "resolve_blocked_local_harness", None)
    if callable(fn):
        try:
            r = fn(engine=name or "")
            if r is not None:
                return bool(r)
        except Exception:   # 新接口口径不同（参数个数/返回结构）：不赌，回到下面按环境变量查
            pass
    names = set()
    for key in ("YCP_BLOCKED_HARNESSES", "FAC_BLOCKED_CLIS"):
        for x in re.split(r"[,\s]+", (os.environ.get(key) or "").strip()):
            x = x.strip().strip("'\"")
            if x:
                names.add(os.path.basename(x).lower())
    if not names:
        return False
    try:
        cli = places.cli_of(name or "")
    except Exception:
        cli = name or ""
    return os.path.basename(str(cli or "")).strip().strip("'\"").lower() in names


def engine_probe(root, name):
    """真派一句话的活：成功返回 (ok, detail, kind)。kind: ok / login / missing / other。
    本机 CLI 被策略挡住（YCP_BLOCKED_HARNESSES / FAC_BLOCKED_CLIS）时前置短路：不执行、不试活。"""
    p = engine_script(name)
    if not p:
        if os.path.isfile(os.path.join(HERE, "engines", name)) and not shutil.which(name):
            return False, "缺命令 " + name, "missing"
        return False, "没有启动脚本", "missing"
    if _blocked_cli(name):
        return False, "本机 CLI 被策略挡住（YCP_BLOCKED_HARNESSES/FAC_BLOCKED_CLIS），不试活", "other"
    if not tmp_ok(root):
        return False, "本项目的 _tmp 是软链接或不在项目里：写、删、拷回只碰真 _tmp，换成真目录再来", "other"
    base = os.path.join(root, "_tmp", "factory", "start-m2")
    wd = os.path.join(base, "work")
    out = os.path.join(base, "out-" + re.sub(r"[^A-Za-z0-9_-]", "_", name))
    try:
        os.makedirs(wd, exist_ok=True)
        os.makedirs(out, exist_ok=True)
    except OSError:
        pass
    brief = os.path.join(base, "brief.md")
    try:
        with open(brief, "w", encoding="utf-8") as f:
            f.write("# 一句话的活\n\n只回一句话：好的。不要改任何文件。\n")
    except OSError:
        return False, "写不出试活任务书", "other"
    try:
        with open(os.path.join(out, "stdout.txt"), "w", encoding="utf-8"):
            pass
        with open(os.path.join(out, "stderr.txt"), "w", encoding="utf-8"):
            pass
    except OSError:
        pass
    try:
        tmo = int(float(os.environ.get("FAC_START_PROBE_TMO", "120")))
    except ValueError:
        tmo = 120
    cmd = [p, wd, brief, out, str(tmo)]
    try:
        pr = subprocess.run(cmd, cwd=root, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                            errors="replace", timeout=max(5, tmo + 15), env=dict(os.environ))
        rc = pr.returncode
        so = (pr.stdout or "")
        se = (pr.stderr or "")
    except subprocess.TimeoutExpired:
        rc, so, se = 124, "", "试活超时"
    except OSError as ex:
        rc, so, se = 127, "", str(ex)
    reply = read_text(os.path.join(out, "stdout.txt")).strip()
    if rc == 0 and reply:
        return True, reply.splitlines()[0][:80], "ok"
    se = se + "\n" + read_text(os.path.join(out, "stderr.txt"))
    txt = (reply + "\n" + so + "\n" + se).lower()
    if re.search(r"未登录|没登录|未授权|需要登录|请登录|登录已过期|login|log in|auth|401|403|api[ _-]?key|token|credential|unauthor", txt):
        return False, (se.strip() or reply.strip() or "没登录")[:160], "login"
    if re.search(r"not found|no such file|command not found|缺命令|没有这个命令|127", txt):
        return False, (se.strip() or reply.strip() or "缺命令")[:160], "missing"
    if rc == 0:
        return False, "回了空话（没有写报告）", "other"
    return False, (se.strip() or reply.strip() or ("退出 %s" % rc))[:160], "other"


def check_m2(root, do_probe=False, cache_only=False):
    cands = engine_candidates()
    fp = engine_fingerprint(cands)
    c = load_cache("m2.json")
    if c.get("fingerprint") == fp and c.get("pass"):
        at = float(c.get("at") or 0)
        if 0 <= time.time() - at < CACHE_TTL:
            ev = ["缓存：%s 核过（有效期 7 天）" % c.get("iso", "")]
            ev += c.get("evidence") or []
            return {"status": "passed", "evidence": ev, "fingerprint": fp,
                    "summary": c.get("summary", "工人能用"), "warning": c.get("warning", "")}
    # 一家都没有的说明，cache_only 和真核两条路说同一句：工人脚本目录是这次用的 FAC_HOME/engines，装法指到仓库 README 的绝对路径
    none_detail = "一家都没有：没装工人（%s 没有脚本，FAC_ENGINES 也没定）。装一家：见 %s" % (
        os.path.join(fac_home(), "engines"), os.path.join(HERE, "engines", "README.md"))
    if not do_probe:
        if cache_only:
            detail = "工人能用还没核过（机器上没有有效期内的结果）：先跑 fac start"
            todo = "跑 fac start 核一下已装工人（会真派一句话的活）"
            if not cands:
                detail = none_detail
                todo = "至少装一家工人（见 %s），再跑 fac start（会真派一句话的活）" % os.path.join(HERE, "engines", "README.md")
            return {"status": "failed", "evidence": ["M2 没核过"], "fingerprint": fp,
                    "detail": detail, "todo": todo,
                    "command": "fac start", "expect": "至少一家真回了一句话"}
        return {"status": "failed", "evidence": ["M2 没核"], "fingerprint": fp, "detail": "还没核过", "todo": "跑 fac start", "command": "fac start", "expect": "至少一家真回话"}
    if not cands:
        return {"status": "failed", "evidence": ["一家都没有"], "fingerprint": fp,
                "detail": none_detail,
                "todo": "至少装一家工人并登录，再跑 fac start；免费的 opencode 不用登录",
                "command": "fac agents", "expect": "至少一家真回了一句话"}
    usable, failed = [], []
    ev = []
    for n in cands:
        ok, detail, kind = engine_probe(root, n)
        if ok:
            usable.append(n)
            ev.append("%s：回了一句话（%s）" % (n, detail))
        else:
            failed.append((n, detail, kind))
            ev.append("%s：%s" % (n, detail))
    if not usable:
        if all(k == "login" for _, _, k in failed):
            detail = "装了但没登录：" + "；".join("%s（%s）" % (n, d) for n, d, _ in failed)
            todo = "登录这些工人（看 %s 对应的 CLI），再跑 fac start" % os.path.join(HERE, "engines", "README.md")
        elif all(k == "missing" for _, _, k in failed):
            detail = "装了但没登录（或缺命令）：" + "；".join("%s（%s）" % (n, d) for n, d, _ in failed)
            todo = "装上工人命令或登录，再跑 fac start"
        else:
            detail = "装了但都不能用：" + "；".join("%s（%s）" % (n, d) for n, d, _ in failed)
            todo = "按上面的原因修好工人登录/命令，再跑 fac start"
        out = {"status": "failed", "evidence": ev, "fingerprint": fp, "detail": detail,
               "todo": todo, "command": "fac start", "expect": "至少一家真回了一句话"}
        # 失败不缓存：登录态变了（脚本指纹没变）要能马上重核
        return out
    fams = []
    for n in usable:
        f = family(n)
        if f not in fams:
            fams.append(f)
    warn = ""
    if len(fams) < 2:
        warn = "只有一家能用（%s）。可以再装一家免费的 opencode（不用登录），不拦；只有一家时验收用同家新开的会话，回执标“同家验收”" % "、".join(usable)
        ev.append(warn)
    summary = "工人能用：%s（%d 家）" % ("、".join(usable), len(fams))
    save_cache("m2.json", {"at": time.time(), "iso": now_iso(), "fingerprint": fp, "pass": True,
                           "usable": usable, "families": fams, "evidence": ev, "summary": summary, "warning": warn})
    return {"status": "passed", "evidence": ev, "fingerprint": fp, "summary": summary, "warning": warn}


def check_m1(root):
    ev, bad, todo, cmd = [], [], [], "fac start"
    rc, so, se = run(["git", "--version"], cwd=root)
    if rc == 0 and so.strip():
        ev.append(so.strip())
    else:
        bad.append("git 不可用")
        todo.append("装上 git")
    rc, so, se = run(["python3", "--version"], cwd=root)
    if rc == 0 and (so.strip() or se.strip()):
        ev.append((so or se).strip())
    else:
        bad.append("python3 不可用")
        todo.append("装上 python3")
    rc, url, _ = run(["git", "-C", root, "remote", "get-url", "origin"], cwd=root)
    url = url.strip()
    forge = ""
    try:
        for line in read_text(os.path.join(root, ".factory", "config")).splitlines():
            if line.strip().startswith("FAC_FORGE="):
                forge = line.split("=", 1)[1].strip()
    except OSError:
        pass
    is_gh = ("github.com" in url) or forge.lower() == "github"
    gh = shutil.which("gh")
    if is_gh:
        if gh:
            grc, gso, gse = run([gh, "auth", "status"], cwd=root, timeout=20)
            if grc == 0:
                ev.append("代码平台：gh 已登录")
            else:
                bad.append("代码平台没登录：%s" % ((gse or gso or "gh auth status 失败").strip().splitlines()[-1][:120]))
                todo.append("登录代码平台（gh auth login）")
                cmd = "gh auth login"
        else:
            bad.append("代码平台没登录：没装 gh，仓库在 GitHub 上")
            todo.append("装 gh 并 gh auth login")
            cmd = "gh auth login"
    else:
        if gh:
            grc, _, _ = run([gh, "auth", "status"], cwd=root, timeout=20)
            ev.append("代码平台：gh 已登录" if grc == 0 else "代码平台：远端不是 GitHub，跳过 gh 登录检查（没登录也不拦）")
        else:
            ev.append("代码平台：远端不是 GitHub，没有 gh 也能走")
    nrc, name, _ = run(["git", "-C", root, "config", "user.name"], cwd=root)
    erc, email, _ = run(["git", "-C", root, "config", "user.email"], cwd=root)
    if nrc == 0 and erc == 0 and name.strip() and email.strip():
        ev.append("署名：%s <%s>" % (name.strip(), email.strip()))
    else:
        bad.append("没配提交署名（git config user.name、user.email）")
        todo.append("配提交署名：git config user.name <名字>；git config user.email <邮箱>")
        cmd = "git config user.name <名字> && git config user.email <邮箱>"
    fp = fp_of(ev + bad)
    if bad:
        return {"status": "failed", "evidence": ev + bad, "fingerprint": fp,
                "detail": "工具不齐：" + "；".join(bad), "todo": "；".join(todo),
                "command": cmd, "expect": "git、python3、代码平台登录、署名逐个真跑都过"}
    return {"status": "passed", "evidence": ev, "fingerprint": fp, "summary": "；".join(ev)}


def cfg_base(root):
    b = os.environ.get("FAC_BASE", "").strip()
    return b or "main"


def config_valid(root):
    """检查 .factory/config 合法：一行一个 FAC_ 键，项目能写的键（机器级的键写进项目不算）。"""
    p = os.path.join(root, ".factory", "config")
    if not os.path.isfile(p) or not read_text(p).strip():
        return False, "没有 .factory/config"
    try:
        sys.path.insert(0, HERE)
        import places
        project_only = set(places.PROJECT_KEYS)
    except Exception:
        project_only = set()
    bad = []
    for no, line in enumerate(read_text(p).splitlines(), 1):
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if not re.match(r"^FAC_[A-Z0-9_]+=", s):
            bad.append("第 %d 行不是 FAC_键=值" % no)
            continue
        k = s.split("=", 1)[0]
        if project_only and k not in project_only:
            bad.append("第 %d 行 %s 不是项目能写的键（机器级的放 ~/.config/factory/config）" % (no, k))
    if bad:
        return False, "；".join(bad)
    return True, ""


def _norm_local_path(path):
    p = (path or "").strip()
    if not p:
        return ""
    try:
        p = os.path.realpath(os.path.abspath(os.path.expanduser(p)))
    except Exception:
        p = p.rstrip("/")
    p = p.rstrip("/")
    if p.endswith(".git"):
        p = p[:-4].rstrip("/")
    return p or "/"


def _strip_userinfo(authority):
    return authority.rsplit("@", 1)[1] if "@" in authority else authority


def _norm_origin_url(url):
    """把 origin 归一成可比较的串：file:// 与本地裸路径归一到同一绝对路径；主机名小写、本地路径保留大小写；
    去尾部 .git 和 /；剥离 user:pass@ 凭据（返回值里永远不带凭据）。"""
    s = (url or "").strip()
    if not s:
        return ""
    m = re.match(r"^([a-zA-Z][a-zA-Z0-9+.-]*)://(.*)$", s)
    if m:
        scheme = m.group(1).lower()
        rest = m.group(2)
        if "/" in rest:
            auth, tail = rest.split("/", 1)
            path = "/" + tail
        else:
            auth, path = rest, ""
        auth = _strip_userinfo(auth)
        if scheme == "file":
            host = auth.split(":", 1)[0].lower() if auth else ""
            if host in ("", "localhost"):
                try:
                    import urllib.parse
                    path = urllib.parse.unquote(path or "/")
                except Exception:
                    path = path or "/"
                return _norm_local_path(path)
            pth = path.strip("/")
            if pth.endswith(".git"):
                pth = pth[:-4].rstrip("/")
            return (host + "/" + pth) if pth else host
        host = auth.strip().lower()
        path = path.strip().strip("/")
        if path.endswith(".git"):
            path = path[:-4].rstrip("/")
        return host + ("/" + path if path else "")
    # scp 风格 [user[:pass]@]host:path；本地路径（带 /、./、../、~/ 或没有冒号）不按它拆
    if not s.startswith(("/", "./", "../", "~")) and re.match(r"^([^/@]+@)?[^/:]+:", s):
        t = s
        if "@" in t:
            t = t.rsplit("@", 1)[1]
        host, path = t.split(":", 1)
        host = host.strip().lower()
        path = path.strip().strip("/")
        if path.endswith(".git"):
            path = path[:-4].rstrip("/")
        return host + ("/" + path if path else "")
    return _norm_local_path(s)


def _git_dir_pair(path):
    """path 处仓库的 (git-dir, common-dir) 真实路径；不是仓库返回 ("", "")。"""
    p = path or "."
    def rp(args):
        rc, so, _ = run(["git", "rev-parse"] + args, cwd=p)
        return so.strip() if rc == 0 else ""
    gd = rp(["--path-format=absolute", "--git-dir"])
    gcd = rp(["--path-format=absolute", "--git-common-dir"])
    if not gd:
        gd = rp(["--git-dir"])
        if gd and not os.path.isabs(gd):
            gd = os.path.join(p, gd)
    if not gcd:
        gcd = rp(["--git-common-dir"])
        if gcd and not os.path.isabs(gcd):
            gcd = os.path.join(p, gcd)
    if not gd or not gcd:
        return "", ""
    return os.path.realpath(gd), os.path.realpath(gcd)


def _main_root_from_common(gcd, hint=""):
    if not gcd:
        return ""
    p = gcd.rstrip("/")
    if os.path.basename(p) == ".git":
        return os.path.dirname(p) or "/"
    rc, so, _ = run(["git", "worktree", "list", "--porcelain"], cwd=hint or os.getcwd())
    if rc == 0:
        for line in (so or "").splitlines():
            if line.startswith("worktree "):
                v = line[len("worktree "):].strip()
                if v:
                    return os.path.realpath(v)
    return ""


def _main_repo_root(path):
    gd, gcd = _git_dir_pair(path)
    return _main_root_from_common(gcd, path) if gcd else ""


def _record_started_project(root):
    """非只读 fac start 记下真实主仓根：原子写、幂等；不记子工作树，只读 --status 不调用。"""
    main = _main_repo_root(root)
    if not main and os.path.isdir(root):
        main = root
    if not main:
        return
    rp = os.path.realpath(main)
    base = fac_home()
    p = os.path.join(base, "started-projects")
    lockf = None
    try:
        os.makedirs(base, exist_ok=True)
        try:
            import fcntl
            lockf = open(p + ".lock", "a+", encoding="utf-8")
            fcntl.flock(lockf.fileno(), fcntl.LOCK_EX)
        except Exception:
            lockf = None
        lines = [x.strip() for x in read_text(p).splitlines() if x.strip()]
        if rp in lines:
            return
        lines.append(rp)
        tmp = p + ".tmp.%d" % os.getpid()
        with open(tmp, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        os.replace(tmp, p)
    except OSError:
        pass
    finally:
        if lockf is not None:
            try:
                import fcntl
                fcntl.flock(lockf.fileno(), fcntl.LOCK_UN)
            except Exception:
                pass
            try:
                lockf.close()
            except Exception:
                pass


def repo_warns(root):
    """子工作树与同 origin 重复克隆预警；只读，不依赖 M2/P1 是否跑过。"""
    warns = []
    # linked worktree 预警（只提示，不硬拦）：检查调用方当前目录 os.getcwd()，不是 --root 归一后的主仓
    try:
        cwd = os.getcwd()
        cwd_gd, cwd_gcd = _git_dir_pair(cwd)
        root_gd, root_gcd = _git_dir_pair(root)
        if cwd_gd and cwd_gcd and root_gcd and cwd_gcd == root_gcd and cwd_gd != cwd_gcd:
            main_path = _main_root_from_common(cwd_gcd, cwd) or os.path.realpath(root)
            warns.append("警告：当前目录是 Git 子工作树，请切回唯一主仓 %s 开主控会话（不要在 worktree 里另开主控；并行 worktree 全由工厂自动管）。" % main_path)
    except Exception:
        pass
    # 同 origin 重复克隆预警（读 <FAC_HOME>/dispatch/projects 与 <FAC_HOME>/started-projects）
    try:
        cur_url = run(["git", "-C", root, "remote", "get-url", "origin"], cwd=root)[1].strip()
        cur_norm = _norm_origin_url(cur_url)
        if cur_norm:
            base = fac_home()
            root_common = root_gcd if 'root_gcd' in locals() else ""
            if not root_common:
                root_common = _git_dir_pair(root)[1]
            main_root = _main_root_from_common(root_common, root) if root_common else ""
            skip_paths = set()
            for x in (root, main_root):
                if x:
                    skip_paths.add(os.path.realpath(x))
            seen_other = set()
            for pf in (os.path.join(base, "dispatch", "projects"), os.path.join(base, "started-projects")):
                if not os.path.isfile(pf):
                    continue
                for line in read_text(pf).splitlines():
                    other = line.strip()
                    if not other:
                        continue
                    try:
                        other_r = os.path.realpath(other)
                    except Exception:
                        other_r = other
                    if other_r in skip_paths or other_r in seen_other:
                        continue
                    ogd, ogcd = _git_dir_pair(other_r)
                    if root_common and ogcd == root_common:
                        continue
                    seen_other.add(other_r)
                    try:
                        other_url = run(["git", "-C", other_r, "remote", "get-url", "origin"], cwd=other_r)[1].strip()
                    except Exception:
                        other_url = ""
                    if _norm_origin_url(other_url) == cur_norm:
                        warns.append("警告：同一远端仓库已在 %s 登记，一个项目只需保留唯一主仓和 1 个主控会话，不必重复克隆。" % other)
    except Exception:
        pass
    return warns


def _append_exclude(root, pattern):
    """本地 info/exclude 只从 codegraph.append_exclude 写（落点先过软链/越界核验，核不过不建目录、不写盘）。
    函数内才 import codegraph：模块导入时不加载图谱模块；导不进来也按拦处理，带回说明。"""
    try:
        import codegraph
    except Exception as e:
        return "codegraph 模块导入失败：%s" % e
    return codegraph.append_exclude(root, pattern)


def check_p1(root, readonly=False):
    ev, bad, todo = [], [], []
    warns = repo_warns(root)
    if not readonly:
        irc, iso, ise = run(["bash", os.path.join(HERE, "fac"), "init"], cwd=root, timeout=60)
        if irc == 0:
            ev.append("已自动跑 fac init（_tmp 忽略、快捷命令）")
    else:
        irc = 1
    # _tmp 忽略（fac init 没写成也经统一入口补到 info/exclude）：被拒就把原因如实记下，不谎称写过
    irc, _, _ = run(["git", "-C", root, "check-ignore", "-q", "_tmp/"], cwd=root)
    refused = ""
    if irc != 0 and not readonly:
        refused = _append_exclude(root, "_tmp/")
        if not refused:
            ev.append("已自动把 _tmp/ 写进 .git/info/exclude")
            irc, _, _ = run(["git", "-C", root, "check-ignore", "-q", "_tmp/"], cwd=root)
    if irc == 0:
        ev.append("_tmp 已忽略")
    else:
        if refused:
            bad.append("自动把 _tmp/ 写进 .git/info/exclude 被拒：%s" % refused)
        lrc, lso, _ = run(["git", "-C", root, "ls-files", "--", "_tmp"], cwd=root)
        tracked = [x.strip() for x in (lso or "").splitlines() if x.strip()] if lrc == 0 else []
        if tracked:
            bad.append("`_tmp/` 内有文件已被 Git 追踪（例如 %s），忽略规则对已追踪文件不生效" % "、".join("`%s`" % x for x in tracked[:3]))
            todo.append("`git rm -r --cached "
                        "_tmp`（保留本地文件，只取消 Git 追踪），再提交后重跑 `fac start`")
        else:
            bad.append("_tmp 没被忽略")
            todo.append("把 _tmp/ 写进 .gitignore" + ("" if refused else " 或 .git/info/exclude"))
    # 队列和泵的状态是本机运行态，不进 Git：不写进忽略，下面叫人敲的 git add .factory 会把它们一起提交
    if not readonly:
        denied = []
        for d in (".factory/queue/", ".factory/pump/"):
            if run(["git", "-C", root, "check-ignore", "-q", d], cwd=root)[0] != 0:
                err = _append_exclude(root, d)
                if err: denied.append("%s（%s）" % (d, err))
        if denied:
            bad.append("自动写进 .git/info/exclude 被拒，%s 没被忽略" % "、".join(denied))
            todo.append("把 .factory/queue/、.factory/pump/ 写进 .gitignore（本机运行态不进 Git）")
    # config 草稿
    cp = os.path.join(root, ".factory", "config")
    if (not readonly) and (not os.path.isfile(cp) or not read_text(cp).strip()):
        try:
            os.makedirs(os.path.dirname(cp), exist_ok=True)
            with open(cp, "w", encoding="utf-8") as f:
                f.write("# 项目自己的工厂设置（fac start 生成草稿）。机器级的键放 ~/.config/factory/config\n")
                f.write("FAC_BASE=%s\n" % cfg_base(root))
            ev.append("已自动生成 .factory/config 草稿（FAC_BASE=%s）" % cfg_base(root))
        except OSError:
            bad.append("写不出 .factory/config")
    okc, why = config_valid(root)
    if okc:
        ev.append(".factory/config 合法")
    else:
        bad.append(".factory/config 不合法：%s" % why)
        todo.append("照 " + skill_file("templates/project-rules.md") + " 改 .factory/config，一行一个 FAC_键=值")
    # 主线名在远端
    base = cfg_base(root)
    rc, url, _ = run(["git", "-C", root, "remote", "get-url", "origin"], cwd=root)
    if rc != 0 or not url.strip():
        bad.append("没有 origin 远端")
        todo.append("建一个远端并推上主线 %s：git remote add origin <地址> && git push -u origin HEAD:%s" % (base, base))
    else:
        env = {"GIT_TERMINAL_PROMPT": "0"}
        lrc, lso, lse = run(["git", "-C", root, "ls-remote", "--exit-code", "origin", "refs/heads/" + base],
                            cwd=root, timeout=20, env=env)
        if lrc != 0 and lrc != 2:
            # 远端连不上不自动猜，直接报
            bad.append("问不到远端 origin：%s" % ((lse or lso).strip()[:120] or ("退出 %s" % lrc)))
            todo.append("确认 origin 地址和权限可连")
        elif lrc != 0:
            # 远端还没有主线：本地有提交就自动推一次
            hrc, hso, _ = run(["git", "-C", root, "rev-parse", "--verify", "HEAD"], cwd=root)
            if hrc == 0 and not readonly:
                prc, pso, pse = run(["git", "-C", root, "push", "-q", "origin", "HEAD:refs/heads/" + base],
                                    cwd=root, timeout=30, env=env)
                if prc == 0:
                    ev.append("已自动把主线推到远端 origin/%s" % base)
                    lrc = 0
                else:
                    bad.append("主线 %s 不在远端 origin，自动推也没成：%s" % (base, (pse or pso).strip()[:120]))
            elif hrc == 0 and readonly:
                bad.append("主线 %s 还没推到远端；本次只读模式未推送，跑 `fac start` 会自动推" % base)
            else:
                bad.append("主线 %s 不在远端 origin（本地还没有提交）" % base)
            if lrc != 0:
                todo.append("把主线推上远端：git push -u origin HEAD:%s" % base)
        if lrc == 0:
            ev.append("主线 %s 在远端 origin" % base)
    # CI：有没有如实写明
    wfs = []
    for d in (os.path.join(root, ".github", "workflows"), os.path.join(root, ".gitlab")):
        if os.path.isdir(d):
            for f in sorted(os.listdir(d)):
                if f.endswith((".yml", ".yaml")):
                    wfs.append(os.path.relpath(os.path.join(d, f), root))
    fcheck = ""
    if os.path.isfile(cp):
        for line in read_text(cp).splitlines():
            if line.strip().startswith("FAC_CHECK="):
                fcheck = line.split("=", 1)[1].strip()
    if os.path.isfile(os.path.join(root, ".gitlab-ci.yml")):
        wfs.append(".gitlab-ci.yml")
    if wfs or fcheck:
        ev.append("CI：有" + ("（" + "、".join(wfs) + "）" if wfs else "（FAC_CHECK）"))
    else:
        ev.append("CI：没有（没有工作流，也没写 FAC_CHECK；要合并得自己配 .factory/land 或 CI）")
    fp = fp_of(ev + bad + [file_fp(cp)])
    wtxt = "\n".join(warns)
    if warns:
        ev = ev + warns
    if bad:
        return {"status": "failed", "evidence": ev + bad, "fingerprint": fp,
                "detail": "仓库没接好：" + "；".join(bad), "todo": "；".join(todo),
                "command": "git push -u origin HEAD:%s" % cfg_base(root),
                "expect": "主线在远端、.factory/config 合法、_tmp 已忽略、有没有 CI 写明",
                "warning": wtxt}
    return {"status": "passed", "evidence": ev, "fingerprint": fp, "summary": "；".join(ev), "warning": wtxt}


def check_p2(root):
    fac = os.path.join(HERE, "fac")
    src = read_text(fac)
    if not re.search(r"(^|\n)\s*align\)", src):
        return {"status": "passed", "evidence": ["没有 fac align 命令，跳过（有才查）"],
                "fingerprint": fp_of("no-align"), "summary": "提示词不打架：没有 fac align 命令，跳过"}
    rc, so, se = run(["bash", fac, "align", "--check"], cwd=root, timeout=60)
    out = (so + se).strip()
    if rc == 0:
        return {"status": "passed", "evidence": ["fac align --check 通过" + (("：" + out[:200]) if out else "")],
                "fingerprint": fp_of(out), "summary": "提示词不打架：fac align --check 通过"}
    return {"status": "failed", "evidence": [out[:300] or ("退出 %s" % rc)], "fingerprint": fp_of(out),
            "detail": "提示词打架：fac align --check 没过", "todo": "照 fac align --check 说的改提示词",
            "command": "fac align --check", "expect": "fac align --check 退出 0"}


def user_nod_ok(path):
    t = read_text(path)
    m = re.search(r"^## 用户点头\s*$([\s\S]*?)(?=^## |\Z)", t, re.M)
    if not m:
        return False, "没有“## 用户点头”一节"
    body = m.group(1)
    for line in body.splitlines():
        s = line.strip().lstrip("-* ").strip()
        if not s or s.startswith("<") or s in ("无", "没有"):
            continue
        if re.search(r"原话和日期|待补|待定|还没", s):
            continue
        return True, s[:160]
    return False, "用户点头那一节没写用户原话"


def _plan_skips(plan_dir):
    skipped = {}
    sp = os.path.join(plan_dir, "skip.tsv")
    if os.path.isfile(sp):
        for line in read_text(sp).splitlines():
            c = line.split("\t")
            if len(c) >= 3:
                skipped[c[1].strip()] = c[2].strip()
    return skipped


def check_p3(root, small=False):
    plan_dir = os.path.join(root, ".factory", "plan")
    skipped = _plan_skips(plan_dir)
    core_done = all(os.path.isfile(os.path.join(plan_dir, s + ".md")) or s in skipped
                    for s in ("define", "map", "design"))
    warn = ""
    if (not small) and not core_done:
        warn = ("4 步导航：/factory-define → /factory-map → /factory-design（必要性 /factory-worth 可选）；"
               "跳过用 fac stage skip <步骤> <理由>。"
               "1 项目 = 1 主控会话：一个完整项目只需在主仓开这 1 个主控会话持续迭代所有需求，"
               "别手动多开会话或重复 git clone、手建 worktree；并行 worktree 全由工厂自动建、自动合、自动清。")
    goal = os.path.join(root, ".factory", "goal.md")
    if not os.path.isfile(goal):
        return {"status": "failed", "evidence": ["没有 .factory/goal.md"] + ([warn] if warn else []), "fingerprint": "",
                "detail": "还没有 .factory/goal.md", "warning": warn,
                "todo": "照 %s 写 .factory/goal.md，把用户点头的原话写进“## 用户点头”；样子见 %s" % (
                    os.path.join(SKILL, "assets", "templates", "goal.md"), os.path.join(SKILL, "assets", "examples", "goal.md")),
                "command": "fac goal", "expect": "fac goal 通过，且“用户点头”里有用户原话"}
    rc, so, se = run(["bash", os.path.join(HERE, "fac"), "goal"], cwd=root, timeout=30)
    gout = (so + se).strip()
    nod_ok, nod_say = user_nod_ok(goal)
    if rc == 0 and nod_ok:
        return {"status": "passed", "evidence": ["fac goal 通过", "用户点头：" + nod_say] + ([warn] if warn else []),
                "fingerprint": file_fp(goal), "summary": "目标写清楚了；用户点头有原话", "warning": warn}
    if small:
        txt = read_text(goal)
        head = "\n".join(x for x in txt.splitlines()[:3] if x.strip() and not x.strip().startswith(">"))
        if nod_ok and head.strip() and len(re.sub(r"^#\s*目标[：:]?", "", head).strip()) >= 2:
            return {"status": "passed", "evidence": ["小活：目标一句话在", "用户点头：" + nod_say] + ([warn] if warn else []),
                    "fingerprint": file_fp(goal), "summary": "目标一句话；用户点头有原话", "warning": warn}
    why = gout.splitlines()[0] if rc != 0 and gout else ""
    if not nod_ok:
        why = (why + "；" if why else "") + nod_say
    return {"status": "failed", "evidence": ([gout[:300]] if gout else []) + [nod_say] + ([warn] if warn else []),
            "fingerprint": file_fp(goal), "detail": "目标还没说清：" + (why or "没过"), "warning": warn,
            "todo": "照 %s 写全 .factory/goal.md（“用户点头”写用户原话）；样子见 %s" % (skill_file("templates/goal.md"), skill_file("examples/goal.md")),
            "command": "fac goal", "expect": "fac goal 通过，且“用户点头”里有用户原话"}


def scope_path(root):
    s = os.environ.get("FAC_SCOPE", "").strip()
    if s:
        return s if os.path.isabs(s) else os.path.join(root, s.lstrip("./"))
    return os.path.join(root, ".factory", "versions.md")


def check_p4(root):
    p = scope_path(root)
    if not os.path.isfile(p):
        return {"status": "failed", "evidence": ["没有 .factory/versions.md"], "fingerprint": "",
                "detail": "还没有版本规划 .factory/versions.md",
                "todo": "照 %s 建 .factory/versions.md，版本表里有一行最后一格写“在做”；样子见 %s" % (skill_file("templates/plan/versions.md"), skill_file("examples/versions.md")),
                "command": "fac start", "expect": ".factory/versions.md 里恰好一行状态是“在做”"}
    doing = []
    for line in read_text(p).splitlines():
        if not line.strip().startswith("|"):
            continue
        cols = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cols) >= 2 and cols[-1] == "在做":
            doing.append(cols[0])
    if doing:
        return {"status": "passed", "evidence": ["versions.md 在做：" + "、".join(doing)],
                "fingerprint": file_fp(p), "summary": "这一版在做：" + "、".join(doing)}
    return {"status": "failed", "evidence": ["versions.md 没有一行“在做”"], "fingerprint": file_fp(p),
            "detail": ".factory/versions.md 的版本表里没有一行状态是“在做”",
            "todo": "在 .factory/versions.md 版本表加一行（最后一格写“在做”）；模板 %s，样子 %s" % (skill_file("templates/plan/versions.md"), skill_file("examples/versions.md")),
            "command": "fac start", "expect": "versions.md 有一行最后一格是“在做”"}


def skill_file(rel):
    """模板、样子给绝对路径：用户在自己项目里，相对路径找不到。"""
    return os.path.join(os.path.dirname(HERE), "assets", rel)


def unpushed_factory(root):
    """.factory 和远端主线对不上（写了没提交、提交了没推）时 fac sync 说的话；一致或只放本地的项目是空。
    到要派工人的那一步（P5 起）先看它：工人看不到没推的文件，派工那道闸也会拦。"""
    rc, so, se = run(["bash", os.path.join(HERE, "fac"), "sync"], cwd=root, timeout=30)
    return so.strip() if rc == 0 else ""


def pull_cmd(root):
    """推之前先接上远端主线（远端还没有主线就不拉）；本地别的没提交的改动自动收起再放回。"""
    base = cfg_base(root)
    if run(["git", "-C", root, "rev-parse", "-q", "--verify", "refs/remotes/origin/" + base], timeout=20)[0] != 0:
        return ""
    return "git pull --rebase --autostash origin %s && " % base


def mainline_ready(root):
    """派工人之前（P5、P6）都先过这里：主检出在主线上、.factory 和远端一致。好了返回 None，没好返回这一步该敲的命令。"""
    base = cfg_base(root)
    br = run(["git", "-C", root, "symbolic-ref", "-q", "--short", "HEAD"], timeout=20)[1].strip()
    if br != base:
        return {"status": "failed", "evidence": ["主检出在 " + (br or "游离 HEAD")], "fingerprint": fp_of(br),
                "detail": "主检出停在 %s，不在主线 %s 上" % (br or "游离 HEAD", base), "todo": "先切回主线，再接着走",
                "command": "git switch %s" % base, "expect": "git branch --show-current 是 %s" % base}
    why = unpushed_factory(root)
    return need_push(root, why) if why else None


def need_push(root, why):
    """fac sync 说对不上时，给出这一种情形真走得通的一条命令；照着敲完再跑 fac start 能往下走。"""
    base = cfg_base(root)
    flat = " ".join(why.split("确要照这份干")[0].split())
    res = {"status": "failed", "evidence": [flat[:300]], "fingerprint": fp_of(why), "expect": "fac sync 什么都不打"}
    if "只放本地" in why and "两头打架" not in why:
        miss = re.search(r"缺 ([^：]+)：", why)
        res.update(detail="只放本地的 .factory 还不全：缺 %s" % (miss.group(1) if miss else "几样东西"),
                   todo="照模板补上，把里面的说明换成这个项目自己的规矩（不用推到远端）",
                   command="cp %s .factory/rules.md" % skill_file("templates/project-rules.md")
                   if miss and "rules.md" in miss.group(1) else "fac sync")
    elif "两头打架" in why:
        res.update(detail="这个项目登记了 .factory 只放本地，主线上却有一份，要用户定一边",
                   todo="问用户：只放本地，就把它从主线上拿掉（敲下面这条，本机的文件还在）；要放主线，就撤掉登记：fac factory rm",
                   command="git rm -rq --cached .factory && git commit -qm '.factory 只放本地' && git push origin HEAD:%s" % base)
    elif "主检出现在" in why:
        res.update(detail="主检出不在主线 %s 上" % base, todo="先切回主线，再接着走。现在：" + flat,
                   command="git switch %s" % base)
    elif "没进主线提交" in why:
        res.update(detail=".factory 里写好的东西还没提交、推上主线 %s，工人看不到，派工会被拦" % base,
                   todo="把目标、版本这些 .factory 文件提交并推上主线，再接着走。现在：" + flat,
                   command="git add .factory && git commit -m '开工：目标和版本' -- .factory && %sgit push origin HEAD:%s" % (pull_cmd(root), base))
    elif ".gitignore" in why:
        res.update(detail=".factory 整个被 .gitignore 忽略了", todo="从 .gitignore 里去掉 .factory 那一行。现在：" + flat, command="fac sync")
    else:
        res.update(detail=".factory 和远端主线 %s 不一致" % base, todo="先拉最新，再把本地的提交推上去。现在：" + flat,
                   command="%sgit push origin HEAD:%s" % (pull_cmd(root), base))
    return res


def built_verifier(root):
    """fac verifier 建好的验收 skill 在分支 factory/verifier 上、还没进主线时，说怎么合。
    只动了验收 skill 自己的文件就直接合：它不是产品代码，试跑那一步会真用它；还动了别的照普通改动走。没建过、建得不齐返回 None。"""
    wt = os.path.join(root, "_tmp", "wt-verifier")
    base = cfg_base(root)
    if not os.path.isdir(wt) or run(["git", "-C", root, "merge-base", "--is-ancestor", "factory/verifier", "HEAD"], timeout=20)[0] != 1:
        return None
    import glob
    dirs = [d for d in glob.glob(os.path.join(wt, ".agents/skills/verify-*")) if os.path.isdir(d)]
    if not dirs or any(run(["bash", os.path.join(HERE, "verify-check.sh"), d], cwd=wt, timeout=30)[0] != 0 for d in dirs):
        return None
    if run(["git", "-C", wt, "status", "--porcelain"], timeout=20)[1].strip():
        return {"status": "failed", "evidence": ["_tmp/wt-verifier 有没提交的改动"], "fingerprint": "",
                "detail": "验收 skill 建好了，可工作树里还有没提交的改动",
                "todo": "看一眼 _tmp/wt-verifier 里的改动，要的提交", "command": "git -C _tmp/wt-verifier add -A && git -C _tmp/wt-verifier commit -m '验收 skill'",
                "expect": "再跑 fac start，它会叫你合进主线"}
    names = [x for x in run(["git", "-C", root, "-c", "core.quotepath=off", "diff", "--name-only", "HEAD...factory/verifier"], timeout=20)[1].splitlines() if x.strip()]
    other = [x for x in names if not re.match(r"\.(agents|claude)/skills/verify-", x)]
    if other:
        return {"status": "failed", "evidence": ["还动了：" + "、".join(other[:5])], "fingerprint": fp_of(names),
                "detail": "验收 skill 建好了，在分支 factory/verifier 上，但它还动了别的文件：" + "、".join(other[:5]),
                "todo": "先看一遍：git diff HEAD...factory/verifier。用不着的在 _tmp/wt-verifier 里去掉并提交，都用得着再敲下面这条合进主线",
                "command": "%sgit merge --no-ff -m '验收手段：验收 skill' factory/verifier && git push origin HEAD:%s" % (pull_cmd(root), base),
                "expect": "主线上有 .agents/skills/verify-*"}
    return {"status": "failed", "evidence": ["factory/verifier 上建好了，还没进主线"], "fingerprint": fp_of(names),
            "detail": "验收 skill 建好了，在分支 factory/verifier 上，还没合进主线",
            "todo": "看一眼功能地图认不认得出你的产品，没问题就合进主线、推上去（只有验收 skill 的文件，不用走验收）",
            "command": "%sgit merge --no-ff -m '验收手段：验收 skill 和功能地图' factory/verifier && git push origin HEAD:%s" % (pull_cmd(root), base),
            "expect": "主线上有 .agents/skills/verify-*，verify-check 过"}


def skill_off_mainline(root, d):
    """验收 skill 齐了，可只在本地（自己拷进来没提交、提交了没推）：工人的工作树从远端主线建，看不到它。在主线上就返回 None。"""
    base = cfg_base(root)
    rel = os.path.relpath(os.path.realpath(d), os.path.realpath(root))
    if rel.startswith(".."):
        return None
    if run(["git", "-C", root, "check-ignore", "-q", rel], timeout=20)[0] == 0:
        return {"status": "failed", "evidence": [rel + " 被忽略"], "fingerprint": fp_of(rel), "detail": "验收 skill（%s）被 .gitignore 忽略了，进不了主线，工人看不到" % rel,
                "todo": "从 .gitignore 里去掉忽略它的那一行", "command": "git check-ignore -v %s" % rel, "expect": "git check-ignore %s 什么都不打" % rel}
    dirty = run(["git", "-C", root, "status", "--porcelain", "--", rel], timeout=20)[1].strip()
    ref = "origin/" + base if pull_cmd(root) else "HEAD"
    there = run(["git", "-C", root, "cat-file", "-e", "%s:%s/SKILL.md" % (ref, rel)], timeout=20)[0] == 0
    if there and not dirty:
        return None
    br = run(["git", "-C", root, "symbolic-ref", "-q", "--short", "HEAD"], timeout=20)[1].strip()
    if br != base:
        return mainline_ready(root)
    return {"status": "failed", "evidence": ["%s 还没进主线" % rel], "fingerprint": fp_of(dirty),
            "detail": "验收 skill（%s）齐了，但只在本地，还没进主线 %s，工人看不到" % (rel, base), "todo": "提交并推上主线",
            "command": "%s%sgit push origin HEAD:%s" % ("git add %s && git commit -m '验收手段：验收 skill 和功能地图' -- %s && " % (rel, rel) if dirty else "", pull_cmd(root), base),
            "expect": "主线上有 %s" % rel}


def check_p5(root):
    dirs = []
    for pat in (".agents/skills/verify-*", ".claude/skills/verify-*"):
        import glob
        dirs += [d for d in glob.glob(os.path.join(root, pat)) if os.path.isdir(d)]
    if not dirs:
        ready = mainline_ready(root)
        if ready:
            return ready
        built = built_verifier(root)
        if built:
            return built
        return {"status": "failed", "evidence": ["没有 .agents/skills/verify-*"], "fingerprint": "",
                "detail": "还没有验收 skill（.agents/skills/verify-*）",
                "todo": "派一家工人照 references/acceptance-build.md 建验收 skill 和功能地图",
                "command": "fac verifier <引擎>", "expect": "verify-check.sh 对 .agents/skills/verify-* 退出 0"}
    outs = []
    for d in dirs:
        rc, so, se = run(["bash", os.path.join(HERE, "verify-check.sh"), d], cwd=root, timeout=30)
        txt = (so + se).strip()
        outs.append((d, rc, txt))
        if rc == 0:
            off = skill_off_mainline(root, d)
            if off:
                return off
            return {"status": "passed", "evidence": ["%s 过 verify-check：%s" % (os.path.relpath(d, root), txt)],
                    "fingerprint": fp_of([file_fp(d), txt]), "summary": "验收手段齐：" + txt}
    rel = os.path.relpath(dirs[0], root)
    txt = outs[0][2] if outs else "verify-check 没过"
    return {"status": "failed", "evidence": ["%s：%s" % (rel, txt[:300])], "fingerprint": fp_of(txt),
            "detail": "验收 skill 不齐（%s）：%s" % (rel, txt.splitlines()[0] if txt else "没过"),
            "todo": "补齐验收 skill：照 references/acceptance-build.md，fac verifier <引擎> 可以派人建",
            "command": "fac verifier <引擎>", "expect": "verify-check.sh 对它退出 0"}


def _p6_same_branch(a, b):
    a, b = (a or "").strip(), (b or "").strip()
    if not a or not b:
        return False
    if a == b:
        return True
    na = a[len("factory-"):] if a.startswith("factory-") else a
    nb = b[len("factory-"):] if b.startswith("factory-") else b
    return na == nb and bool(na)


def _p6_git_mature_evidence(root):
    """成熟仓库新克隆：当 _tmp/factory/landed.tsv 与 .factory/landed.tsv 均为空/不存在时，
    检查 origin/<BASE> 主线树上的可核验交付历史。任一条件不满足返回 [], []（fail-closed）。"""
    base = cfg_base(root)
    ref = "origin/%s" % base
    rc, _, _ = run(["git", "-C", root, "rev-parse", "--git-dir"], cwd=root)
    if rc != 0:
        return [], []
    rc, sha, _ = run(["git", "-C", root, "rev-parse", "--verify", ref], cwd=root)
    if rc != 0 or not sha.strip():
        return [], []
    sha = sha.strip()
    rc, out, _ = run(["git", "-C", root, "ls-tree", "-r", "--name-only", ref], cwd=root)
    if rc != 0:
        return [], []
    paths = [x.strip() for x in (out or "").splitlines() if x.strip()]
    if ".factory/goal.md" not in paths:
        return [], []
    if ".factory/versions.md" not in paths:
        return [], []
    if not any(re.match(r"\.(agents|claude)/skills/verify-[^/]+/SKILL\.md", p) for p in paths):
        return [], []
    rc, vtxt, _ = run(["git", "-C", root, "show", "%s:.factory/versions.md" % ref], cwd=root)
    if rc != 0:
        return [], []
    version_evidence = None
    found_delivered = False
    for line in (vtxt or "").splitlines():
        if not line.strip().startswith("|"):
            continue
        cols = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cols) < 2:
            continue
        last = cols[-1]
        if (last == "已发" or last == "已合"
                or last.startswith("已发（") or last.startswith("已合（")
                or last.startswith("测试版（")):
            found_delivered = True
            version_evidence = "%s / %s" % (cols[0], last)
            break
    if not found_delivered:
        return [], []
    # 交付历史：tag 或 log 痕迹
    rc, tags, _ = run(["git", "-C", root, "tag", "--merged", ref, "v*"], cwd=root)
    has_tag = (rc == 0 and bool((tags or "").strip()))
    has_trace = False
    if not has_tag:
        rc, log, _ = run(["git", "-C", root, "log", "-n", "50", "--format=%H%x09%s%x09%b%x1e", ref], cwd=root)
        if rc == 0:
            for entry in (log or "").split("\x1e"):
                if "开工试跑" in entry:
                    has_trace = True
                    break
                if "VERIFIED" in entry and ("验收" in entry or "回执" in entry):
                    has_trace = True
                    break
    if not (has_tag or has_trace):
        return [], []
    kind = "tag" if has_tag else "trace"
    lines = ["git-mature: %s %s %s" % (ref, sha, kind)]
    recs = ["git-versions: %s" % (version_evidence or "已发")]
    return lines, recs


def p6_evidence(root):
    """P6 通过的现实证据：先认 landed.tsv 里 start-trial 的合并记录及回执；
    没有时，认成熟仓库的真实合并行 + 分支匹配的 VERIFIED v2 回执；
    两者 landed 均空时，再认 Git 主线上的成熟交付历史。"""
    landed = read_text(os.path.join(root, "_tmp", "factory", "landed.tsv")).splitlines()
    lines = [l for l in landed if l.strip() and "factory-start-trial" in l]
    rdir = os.path.join(root, "_tmp", "factory", "receipts")
    all_rec = []
    try:
        for f in sorted(os.listdir(rdir)):
            if f.startswith("v2-"):
                all_rec.append(read_text(os.path.join(rdir, f)).strip())
    except OSError:
        pass
    rec = [t for t in all_rec if "start-trial" in t or "开工试跑" in t]
    if lines and rec:
        return lines, rec
    merged = []
    for l in landed:
        cols = l.split("\t")
        if len(cols) >= 3 and cols[0].startswith("20") and cols[2].strip():
            merged.append((l, cols[2].strip()))
    verified = []
    for t in all_rec:
        cols = t.split("\t")
        if len(cols) >= 7 and cols[0] == "VERIFIED" and cols[2].strip():
            verified.append((t, cols[2].strip()))
    mlines = [l for l, br in merged if any(_p6_same_branch(br, rbr) for _, rbr in verified)]
    mrecs = [t for t, rbr in verified if any(_p6_same_branch(br, rbr) for _, br in merged)]
    if mlines and mrecs:
        return mlines, mrecs
    # 优先级 3：仅当两处 landed 均不存在或为空时，才查 Git 主线成熟交付历史
    tmp_landed = os.path.join(root, "_tmp", "factory", "landed.tsv")
    dot_landed = os.path.join(root, ".factory", "landed.tsv")
    def _empty_or_absent(p):
        try:
            return (not os.path.isfile(p)) or (not read_text(p).strip())
        except OSError:
            return True
    if _empty_or_absent(tmp_landed) and _empty_or_absent(dot_landed):
        ml, mr = _p6_git_mature_evidence(root)
        if ml and mr:
            return ml, mr
    return [], []


def p6_fingerprint(root):
    lines, rec = p6_evidence(root)
    return fp_of([os.path.realpath(root)] + lines + rec)


def _p6_landed_cleared(root):
    for p in (os.path.join(root, "_tmp", "factory", "landed.tsv"),
              os.path.join(root, ".factory", "landed.tsv")):
        if not os.path.lexists(p):
            continue
        try:
            with open(p, encoding="utf-8", errors="replace") as f:
                if f.read().strip():
                    return False
        except OSError:
            return False
    return True


def p6_cache_ok(root):
    fp = p6_fingerprint(root)
    c = load_cache("p6.json")
    if not isinstance(c, dict):
        c = {}
    e = c.get(os.path.realpath(root)) or {}
    if not isinstance(e, dict):
        e = {}
    try:
        at = float(e.get("at") or 0)
    except (TypeError, ValueError):
        at = 0
    if e.get("pass") and e.get("fingerprint") and 0 <= time.time() - at < CACHE_TTL:
        if e.get("fingerprint") == fp:
            return True, fp, e
        if _p6_landed_cleared(root):
            return True, fp, e
    return False, fp, e


def save_p6_cache(root, fp, evidence):
    c = load_cache("p6.json")
    if not isinstance(c, dict):
        c = {}
    c[os.path.realpath(root)] = {"at": time.time(), "iso": now_iso(), "fingerprint": fp, "pass": True,
                                 "evidence": evidence[:6]}
    save_cache("p6.json", c)


def next_engine(root, role, not_engine=""):
    cmd = ["bash", os.path.join(HERE, "fac"), "next", role]
    if not_engine:
        cmd += ["--not", not_engine]
    rc, so, se = run(cmd, cwd=root, timeout=30)
    first = (so or "").strip().split()
    return first[0] if rc == 0 and first else ""


def pick_author_engine(root):
    rc, so, se = run(["bash", os.path.join(HERE, "fac"), "next", "作者"], cwd=root, timeout=30)
    first = (so or "").strip().split()
    if rc == 0 and first:
        return first[0]
    cs = engine_candidates()
    return cs[0] if cs else ""


def _trial_has_out(root, tj):
    try:
        return any(n.startswith("out-") for n in os.listdir(os.path.join(root, "_tmp", "factory", tj)))
    except OSError:
        return False


def _trial_is_live(root, tj):
    names = (tj, tj + "-验收", tj + "-审查")
    for name in names:
        if os.path.isfile(os.path.join(root, ".factory", "queue", name, "brief.md")):
            return True
    try:
        pat = re.compile(re.escape(tj) + r"(-验收|-审查)?-[A-Za-z0-9._]+(-fast|-cloud)?\Z")
        if any(pat.match(n) for n in os.listdir(os.path.join(root, "_tmp", "factory", "running"))):
            return True
    except OSError:
        pass
    for line in read_text(os.path.join(root, ".factory", "queue", "ready.tsv")).splitlines():
        if line.strip() and line.split("\t")[-1] in names:
            return True
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}
    if not isinstance(state, dict):
        state = {}
    for key in ("inflight", "waiting"):
        bucket = state.get(key)
        if isinstance(bucket, dict):
            live = bucket.keys()
        elif isinstance(bucket, list):
            live = [x.get("job") if isinstance(x, dict) else x for x in bucket]
        else:
            live = ()
        if any(str(j) in names for j in live):
            return True
    return False


def trial_started(root):
    """这个活名的试跑是否真的还在排/在跑/待合：只认队列任务书、running、ready、泵状态；
    历史遗留的孤儿 out-* 目录不算在跑。"""
    return _trial_is_live(root, trial_job(root))


def write_trial_briefs(root):
    if not tmp_ok(root):
        return "", "本项目的 _tmp 是软链接或不在项目里：写、删、拷回只碰真 _tmp，换成真目录再来"
    tj = trial_job(root)
    au = pick_author_engine(root)
    if not au:
        return "", "没有可选的工人（先过 M2）"
    acc = next_engine(root, "验收", au)
    rev = next_engine(root, "审查", au)
    if not acc:
        acc = au
    if not rev:
        rev = au
    qd = os.path.join(root, ".factory", "queue", tj)
    try:
        os.makedirs(qd, exist_ok=True)
    except OSError as e:
        return "", str(e)
    author_brief = (
        "角色：作者\n"
        "引擎：%s 开工试跑\n"
        "资源：cpu=0.1 mem=0.1\n"
        "类型：小改\n"
        "时限：10 分钟\n"
        "\n# 任务：开工试跑\n"
        "这是开工流程 P6 的最小真活：在仓库根新建文件 START-TRIAL.md，写一行“开工试跑”，提交。不要改别的文件。\n" % au
    )
    accept_brief = (
        "角色：验收\n"
        "引擎：%s 开工试跑\n"
        "作者工作树：_tmp/wt-%s\n"
        "资源：cpu=0.1 mem=0.1\n"
        "需要：无界面\n"
        "时限：10 分钟\n"
        "\n# 验收：开工试跑\n"
        "确认 START-TRIAL.md 里写了“开工试跑”，留 verdict（VERIFIED / NOT_VERIFIED / INCONCLUSIVE）。\n"
        "\n## 照样要能用的\n没有收紧\n" % (acc, tj)
    )
    review_brief = (
        "角色：审查\n"
        "引擎：%s 开工试跑\n"
        "工作树：_tmp/wt-%s\n"
        "资源：cpu=0.1 mem=0.1\n"
        "时限：10 分钟\n"
        "\n# 审查：开工试跑\n"
        "只审这一件最小改动：START-TRIAL.md 写了“开工试跑”。最后一行写结论：YES 或 NO。\n" % (rev, tj)
    )
    # 写进 _tmp/factory/start-trial 作为源，再走 fac add 放进队列（保持派活只走队列）
    fd = os.path.join(root, "_tmp", "factory", tj)
    try:
        os.makedirs(fd, exist_ok=True)
        with open(os.path.join(fd, "brief.md"), "w", encoding="utf-8") as f:
            f.write(author_brief)
    except OSError as e:
        return "", str(e)
    with open(os.path.join(qd, "accept.md"), "w", encoding="utf-8") as f:
        f.write(accept_brief)
    with open(os.path.join(qd, "review.md"), "w", encoding="utf-8") as f:
        f.write(review_brief)
    # 如果队列里已有同样的 brief（中途断了），不重复加
    qb = os.path.join(qd, "brief.md")
    if not os.path.isfile(qb):
        rc, so, se = run(["bash", os.path.join(HERE, "fac"), "add", tj], cwd=root, timeout=60)
        if rc != 0:
            return "", ((so + se).strip() or ("fac add 退出 %s" % rc))
    return au, ""


BAD_EVENTS = ("要返工", "要决定", "验收 判不了", "验收 NO", "审查 NO", "审查 判不了", "任务书写错", "没有可选的工人", "开工没过", "工作树建不出", "环境失败第 2 次")


def trial_events(root):
    out = []
    for l in read_text(os.path.join(root, ".factory", "pump", "events.jsonl")).splitlines():
        try:
            e = json.loads(l)
        except ValueError:
            continue
        if isinstance(e, dict) and of_trial(root, e.get("job")):
            out.append(e)
    return out


def trial_job(root):
    """这一回试跑的活名：头一次 start-trial，重试是 start-trial-2、-3……换了名字，审查、验收的轮数和“共同前提”都从头算。"""
    n = placing.parse_uint(read_text(os.path.join(root, "_tmp", "factory", "start-trial.attempt")).strip(), 1)   # 从文件读数走边界闸：只收非负整数，读不到、写坏的、负的当第 1 回
    return "start-trial" if n < 2 else "start-trial-%d" % n


def of_trial(root, name):
    j = trial_job(root)
    return str(name or "") in (j, j + "-验收", j + "-审查")


def retry_trial(root):
    """上一回试跑停在了某一步，或只剩历史孤儿的 out-* 目录（已无排队/在跑/待合），人照提示修好后再跑 fac start，就是要重试：换个活名从头来。
    没停过的不动（还在走的接着走，已经审验过的接着合）。"""
    if not tmp_ok(root):
        return   # 本项目的 _tmp 是软链接指到外面的：不往里写回数，也不删东西
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as f:
            state = json.load(f)
    except (OSError, ValueError):
        state = {}
    if not isinstance(state, dict):
        state = {}
    old = trial_job(root)
    stopped = any(of_trial(root, j) for j in (state.get("suspended") or {})) or \
        any(e.get("reason") in BAD_EVENTS for e in trial_events(root))
    stale = _trial_has_out(root, old) and not _trial_is_live(root, old)
    if not (stopped or stale):
        return
    n = int(old.rsplit("-", 1)[1]) if old != "start-trial" else 1
    for j in (old, old + "-验收", old + "-审查"):   # 上一回还排着的撤掉，免得和这一回一起跑
        placing.guard_remove(root, os.path.join(root, ".factory", "queue", j))   # 先过边界闸：取真路径，在用的、看不清的留着
    nf = os.path.join(root, "_tmp", "factory", "start-trial.attempt")
    os.makedirs(os.path.dirname(nf), exist_ok=True)
    with open(nf, "w", encoding="utf-8") as f:
        f.write("%d\n" % (n + 1))


def drop_old_trials(root, landed):
    """试跑走完后，把前几回没合的试跑工作树和分支收掉（都是工厂自己建的）；还在跑的不碰。"""
    import glob
    running = " ".join(os.listdir(os.path.join(root, "_tmp", "factory", "running"))) if os.path.isdir(os.path.join(root, "_tmp", "factory", "running")) else ""
    for w in glob.glob(os.path.join(root, "_tmp", "wt-start-trial*")):
        j = os.path.basename(w)[3:]
        if j == landed or not re.match(r"start-trial(-\d+)?\Z", j) or j in running:
            continue
        ok, real, why = placing.guard_path(root, w, "delete")   # 和 fac 的 safe_worktree_rm 同一道闸：软链接、在用的、看不清的留着（分支也跟着留）
        if not ok:
            continue
        run(["git", "-C", root, "worktree", "remove", "--force", w], timeout=30)
        run(["git", "-C", root, "branch", "-q", "-D", "factory/" + j], timeout=30)


def trial_ready(root):
    ready = read_text(os.path.join(root, ".factory", "queue", "ready.tsv"))
    return any(l.strip() and l.split("\t")[-1] == trial_job(root) for l in ready.splitlines())


def run_p6(root, log=None):
    """真跑一件最小活到写、审、验、CI（合并）。返回 (ok, detail, evidence, stage)。
    同一个项目同时只有一个在盯：后来的等前一个走完再看结果，免得两个都去开回执、合并。"""
    import fcntl
    fd = os.path.join(root, "_tmp", "factory")
    os.makedirs(fd, exist_ok=True)
    with open(os.path.join(fd, "start-trial.lock"), "w") as lk:
        said, end = False, time.time() + p6_timeout()
        while True:
            try:
                fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                if not said:
                    print("试跑正在走，另一个 fac start 在盯着：等它走完", file=sys.stderr, flush=True)
                    said = True
                if time.time() > end:
                    return False, "试跑还在走，另一个 fac start 在盯着；过一会再敲 fac start 看结果", [], "试跑"
                time.sleep(0.5)
        return run_p6_locked(root, log)


def p6_timeout():
    try:
        return int(float(os.environ.get("FAC_START_P6_TMO", "300")))
    except ValueError:
        return 300


def run_p6_locked(root, log=None):
    log = log or []
    # 已有现实证据（中途断了/已合过）：直接算过
    lines, rec = p6_evidence(root)
    if lines and rec:
        return True, "开工试跑已合并（现实证据在）", ["landed: " + lines[-1][:160], "回执在 _tmp/factory/receipts/"], ""
    retry_trial(root)
    tj = trial_job(root)
    qd = os.path.join(root, ".factory", "queue", tj)
    ready_ok0 = trial_ready(root) and os.path.isfile(os.path.join(root, "_tmp", "factory", tj + "-验收", "accept.tsv"))
    ready_ok = ready_ok0
    if not ready_ok and not trial_started(root):
        au, err = write_trial_briefs(root)
        if err:
            return False, "准备试跑任务书失败：" + err, [], "准备"
    tmo = p6_timeout()
    start = time.time()
    seen_events = len(trial_events(root))   # 只看这一回新出的：上一回的错修好了还留在文件里
    last_progress = start
    last_sig = ""
    stage = "写"
    if not ready_ok0:
        ready_ok = False
    while (not ready_ok) and time.time() - start < tmo:
        # 看 done/失败
        if not os.path.isfile(os.path.join(qd, "brief.md")) and not any(
                of_trial(root, name) for name in _queue_names(root)):
            # 作者已出队，进入审/验阶段
            stage = "审验"
        # 试跑不自动返工（0.12 的泵判了没过会自己派返工）：试跑是拿来证明流水线通不通的一件最小活，审查、验收判了没过就停下来报给主控，
        # 修好再敲 fac start 换个活名重来；让它自己返工，两轮以后报出来的是复审闸、共同前提闸，不是没过的原因
        rc, so, se = run([sys.executable, os.path.join(HERE, "pump.py"), "--root", root, "--step", "--max", "2"],
                         cwd=root, timeout=60, env={"FAC_AUTO_REWORK": "off"})
        line = ""
        for l in (so or "").splitlines():
            if l.strip():
                line = l
        try:
            js = json.loads(line) if line else {}
        except ValueError:
            js = {}
        # ready.tsv 有 start-trial：审验过了
        ready_ok = trial_ready(root)
        # 检查错误事件（只认 start-trial 相关）
        bad_ev = ""
        for e in trial_events(root)[seen_events:]:
            if e.get("reason") in BAD_EVENTS:
                bad_ev = "%s：%s" % (e.get("reason"), str(e.get("action") or "")[:300])
                break
        if bad_ev:
            stg = stage
            if any(k in bad_ev for k in ("验收 没过", "验收 判不了", "验收 NO", "验收 卡住")):
                stg = "验收"
            elif any(k in bad_ev for k in ("审查 没过", "审查 判不了", "审查 NO", "审查 卡住")):
                stg = "审查"
            elif "验收" in bad_ev:
                stg = "验收"
            elif "审查" in bad_ev:
                stg = "审查"
            elif "任务书" in bad_ev or "工人" in bad_ev or "工作树" in bad_ev:
                stg = "写"
            return False, "试跑走不通（%s）：%s" % (stg, bad_ev), [bad_ev], stg
        # 看 worker out 失败（作者/验收/审查 rc 非 0 且没有后续）
        if js.get("suspended"):
            sus = [x for x in js.get("suspended") if of_trial(root, x)]
            if sus:
                stg = "验收" if any("验收" in str(x) for x in sus) else ("审查" if any("审查" in str(x) for x in sus) else "写")
                old = [e for e in trial_events(root) if str(e.get("job")) in sus]
                why = "%s：%s" % (old[-1].get("reason"), str(old[-1].get("action") or "")[:300]) if old else "看 .factory/pump/events.jsonl"
                return False, "试跑停在%s（%s）" % (stg, why), [], stg
        if js.get("stop"):
            return False, "试跑停了：" + str(js.get("stop"))[:300], [], stage
        if ready_ok:
            break
        sig = json.dumps(js, ensure_ascii=False, sort_keys=True)
        if js.get("launched") or not js.get("waiting"):
            last_progress = time.time()
        if sig != last_sig:
            last_sig = sig
        # 所有件都没了也不是 ready：可能 author 没配审验/出错；继续 pump 几步后看
        time.sleep(float(os.environ.get("FAC_START_P6_POLL", "0.2")))
    if not ready_ok and time.time() - start >= tmo:
        return False, "试跑还在走（现在到“%s”），这回等了 %s 秒；过一会再敲 fac start 接着看，不会从头来" % (stage, tmo), [], stage
    if not ready_ok:
        return False, "试跑没走到待合并（审验没全过）", [], stage
    # 开回执
    rc, so, se = run(["bash", os.path.join(HERE, "fac"), "receipt", "_tmp/wt-" + tj, tj + "-验收"],
                     cwd=root, timeout=60)
    if rc != 0:
        return False, "试跑验收过了但开不了回执：" + ((so + se).strip()[:300]), [], "回执"
    # 合并（CI 在 land 里跑）
    body = os.path.join(root, "_tmp", "factory", tj, "land.md")
    try:
        with open(body, "w", encoding="utf-8") as f:
            f.write("开工试跑：最小真活\n\n开工流程 P6 的试跑：新建 START-TRIAL.md，作者、审查、验收走完，过 CI 合并。\n")
    except OSError as e:
        return False, "写不出试跑合并说明：" + str(e), [], "CI"
    rc, so, se = run(["bash", os.path.join(HERE, "fac"), "land", "_tmp/wt-" + tj, "开工试跑：最小真活", body],
                     cwd=root, timeout=180)
    out = (so + se).strip()
    if rc != 0:
        stage = "CI" if re.search(r"CI|全新检出|没全绿|跑完|land 脚本|FAC_CHECK", out) else "合并"
        return False, "试跑停在%s：%s" % (stage, out[-400:]), [out[-300:]], stage
    drop_old_trials(root, tj)
    lines, rec = p6_evidence(root)
    if not lines:
        return False, "试跑说合了，但 landed.tsv 里没有 start-trial 的记录", [], "合并"
    ev = ["开工试跑从写到审、验、CI 合并走完：" + lines[-1][:160]]
    if rec:
        ev.append("回执：" + rec[-1][:200])
    return True, "试跑一件走完", ev, ""


def _queue_names(root):
    qd = os.path.join(root, ".factory", "queue")
    try:
        return [n for n in os.listdir(qd) if os.path.isdir(os.path.join(qd, n))]
    except OSError:
        return []


def check_p6(root, run_it=True, readonly=False):
    cache_ok, fp, ce = p6_cache_ok(root)
    lines, rec = p6_evidence(root)
    if lines and rec:
        mature = any("git-mature" in (l or "") for l in lines)
        ev = ["开工试跑已合并：" + lines[-1][:160]] + (["回执：" + rec[-1][:200]] if rec else [])
        if mature:
            ev = ev + ["成熟仓库已有主线交付历史（新克隆免重复试跑）"]
        if not cache_ok and not readonly:
            save_p6_cache(root, fp, ev)
        if run_it:
            pass
        summary = "成熟仓库已有主线交付历史（新克隆免重复试跑）" if mature else "试跑一件走完"
        return {"status": "passed", "evidence": ev, "fingerprint": fp, "summary": summary}
    if cache_ok:
        return {"status": "passed", "evidence": ["缓存：" + now_iso() + " 前核过（有效期 7 天）"] + (ce.get("evidence") or []),
                "fingerprint": fp, "summary": "试跑一件走完（缓存）"}
    if not run_it:
        return {"status": "failed", "evidence": ["P6 还没试跑过"], "fingerprint": fp,
                "detail": "还没试跑过一件（P6）",
                "todo": "跑 fac start，工厂会自动派一件最小的真活，从写到审、验、CI 走完",
                "command": "fac start", "expect": "start-trial 走完写、审、验、CI 并合并"}
    ready = mainline_ready(root)
    if ready:
        return ready
    ok, detail, ev, stage = run_p6(root)
    if ok:
        lines, rec = p6_evidence(root)
        fp2 = p6_fingerprint(root)
        if not readonly:
            save_p6_cache(root, fp2, ev)
        # 试跑那件合进了远端主线，本地主线跟上；跟不上（本地有分叉）不碰，留给 fac sync 说
        run(["git", "-C", root, "fetch", "-q", "origin", cfg_base(root)], timeout=30)
        run(["git", "-C", root, "merge", "-q", "--ff-only", "origin/" + cfg_base(root)], timeout=30)
        return {"status": "passed", "evidence": ev, "fingerprint": fp2, "summary": "试跑一件走完"}
    return {"status": "failed", "evidence": ev or [detail], "fingerprint": p6_fingerprint(root),
            "detail": detail, "todo": "照提示修好停在的那一步（%s），再跑 fac start" % (stage or "试跑"),
            "command": "fac start", "expect": "最小的真活从写到审、验、CI 走完"}


def step_check(root, sid, small=False, run_expensive=True, gate_mode=False, readonly=False):
    if sid == "M1":
        return check_m1(root)
    if sid == "M2":
        return check_m2(root, do_probe=run_expensive and not gate_mode, cache_only=gate_mode)
    if sid == "P1":
        return check_p1(root, readonly=readonly)
    if sid == "P2":
        return check_p2(root)
    if sid == "P3":
        return check_p3(root, small=small)
    if sid == "P4":
        return check_p4(root)
    if sid == "P5":
        return check_p5(root)
    if sid == "P6":
        return check_p6(root, run_it=run_expensive and not gate_mode, readonly=readonly)
    return {"status": "failed", "evidence": ["未知步骤 " + sid], "fingerprint": ""}


def fill_step(root, sid, res):
    st = {"id": sid, "name": STEP_NAMES.get(sid, sid),
          "status": res.get("status", "failed"),
          "evidence": res.get("evidence") or [],
          "at": now_iso(), "fingerprint": res.get("fingerprint", "")}
    for k in ("detail", "todo", "command", "expect", "summary", "warning"):
        if res.get(k):
            st[k] = res[k]
    return st


def evaluate(root, tier=None, run_expensive=True, gate_mode=False, save=True, readonly=False):
    prev = load_start(root)
    if tier is None:
        tier = prev.get("tier") if prev.get("tier") in ("full", "small") else "full"
    small = tier == "small"
    ids = STEPS_SMALL if small else STEPS_FULL
    steps = []
    first_fail = None
    for sid in ids:
        if first_fail:
            steps.append({"id": sid, "name": STEP_NAMES.get(sid, sid), "status": "pending", "evidence": [], "at": now_iso(), "fingerprint": ""})
            continue
        res = step_check(root, sid, small=small, run_expensive=run_expensive, gate_mode=gate_mode, readonly=readonly)
        st = fill_step(root, sid, res)
        steps.append(st)
        if st["status"] != "passed":
            first_fail = st
    old = bool(is_old_project(root))
    data = {"version": 1, "fac_version": current_version(), "tier": tier,
            "project": os.path.realpath(root), "updated_at": now_iso(), "steps": steps,
            "legacy": old, "legacy_block_from": LEGACY_BLOCK_FROM,
            "next": first_fail["id"] if first_fail else ""}
    # M2 等前置没过时 P1 暂挂 pending，子工作树/重复克隆预警仍要算出来并输出
    p1 = next((st for st in steps if st.get("id") == "P1"), None)
    if p1 and p1.get("status") == "pending":
        rw = repo_warns(root)
        if rw:
            p1["warning"] = "\n".join(rw)
            data["warnings"] = rw
    # 保留已记录的用户原话（只读出来展示；放行以 bypass.tsv 为准）
    if prev.get("user_consent"):
        data["user_consent"] = prev["user_consent"]
    if save and (first_fail is None or run_expensive or old or os.path.isdir(os.path.join(root, ".factory"))):
        save_start(root, data)
    return data, first_fail


def describe(step, small=False, with_warning=True):
    sid = step.get("id", "")
    name = step.get("name", "")
    lines = []
    if step.get("status") == "failed":
        lines.append("停在 %s %s：%s" % (sid, name, step.get("detail") or "没过"))
        if step.get("todo"):
            lines.append("要做：%s" % step["todo"])
        if step.get("command"):
            lines.append("敲：%s" % step["command"])
        if step.get("expect"):
            lines.append("过了的样子：%s" % step["expect"])
        if with_warning and step.get("warning"):
            lines.append("提示：%s" % step["warning"])
    else:
        lines.append("%s %s：%s" % (sid, name, step.get("detail") or "没过"))
    return "\n".join(lines)


def _print_step_warnings(data):
    seen = set()
    for st in data.get("steps", []):
        w = st.get("warning") or ""
        for line in str(w).splitlines():
            line = line.strip()
            if not line or line in seen:
                continue
            seen.add(line)
            if line.startswith(("警告：", "提示：")):
                print(line)
            else:
                print("提示：" + line)


def bypass_file(root):
    return os.path.join(root, "_tmp", "factory", "bypass.tsv")


def append_bypass(root, gate, target, reason, when=None):
    if not tmp_ok(root):
        return
    p = bypass_file(root)
    try:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "a", encoding="utf-8") as f:
            f.write("%s\t%s\t%s\t%s\n" % (when or now_iso(), gate, target, str(reason).replace("\t", " ").replace("\n", " ")))
    except OSError:
        pass


def consent_rows(root):
    rows = []
    for line in read_text(bypass_file(root)).splitlines():
        c = line.split("\t")
        if len(c) >= 4 and c[1] == "开工":
            rows.append((c[0], c[2], c[3]))
    return rows


def has_consent(root, job=None, need_user=False):
    rows = consent_rows(root)
    # 项目级：fac start --user 记 target=开工
    for _, target, reason in rows:
        if target in ("开工", "*", os.path.basename(root)):
            if need_user:
                if reason.startswith("用户原话："):
                    return True, reason
            else:
                if reason.startswith("用户原话：") or reason.startswith("急："):
                    return True, reason
    if job:
        for _, target, reason in rows:
            if target == job:
                if need_user:
                    if reason.startswith("用户原话："):
                        return True, reason
                else:
                    if reason.startswith("用户原话：") or reason.startswith("急："):
                        return True, reason
    return False, ""


def record_user(root, quote, job=""):
    q = (quote or "").strip()
    if not q:
        return False, "用户原话是空的，不收"
    target = job or "开工"
    append_bypass(root, "开工", target, "用户原话：" + q)
    data = load_start(root)
    data.setdefault("user_consent", []).append({"at": now_iso(), "target": target, "quote": q})
    try:
        os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
    except OSError:
        pass
    save_start(root, data)
    return True, q


def self_job(job):
    j = job or ""
    for k in SELF_JOBS:
        if j == k or j.startswith(k + "-"):
            return True
    return False


def thing_name(job):
    for suf in ("-审查", "-验收", "-accept", "-review"):
        if job.endswith(suf):
            return job[:-len(suf)]
    return job


def small_running_things(root):
    things = set()
    qd = os.path.join(root, ".factory", "queue")
    try:
        for n in os.listdir(qd):
            if os.path.isfile(os.path.join(qd, n, "brief.md")) and not self_job(n):
                things.add(thing_name(n))
    except OSError:
        pass
    try:
        st = json.load(open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8"))
    except (OSError, ValueError):
        st = {}
    for job in (st.get("inflight") or {}) if isinstance(st, dict) else {}:
        if not self_job(job):
            things.add(thing_name(job))
    ready = read_text(os.path.join(root, ".factory", "queue", "ready.tsv"))
    for line in ready.splitlines():
        cols = line.split("\t")
        if cols and cols[-1].strip() and not self_job(cols[-1].strip()):
            things.add(thing_name(cols[-1].strip()))
    for line in read_text(os.path.join(root, "_tmp", "factory", "landed.tsv")).splitlines():
        cols = line.split("\t")
        if len(cols) >= 3 and cols[2].strip():
            b = cols[2].strip()
            if b.startswith("factory-"):
                b = b[len("factory-"):]
            if not self_job(b):
                things.add(thing_name(b))
    return things


def can_auto_register(root):
    """没过的项目不自动登记进调度室：只有老项目或真的全过才自动登记。"""
    if os.path.isdir(os.path.join(root, ".factory")):
        prev = load_start(root)
        if prev.get("legacy") and old_allowed(root):
            return True
    if old_allowed(root):
        return True
    data, fail = evaluate(root, run_expensive=False, gate_mode=True, save=False)
    return fail is None


def project_gate(root, tier=None, gate_mode=True):
    """给 fac add、直接放队列、泵收活共用的判定。返回 (allowed, steps, first_fail, warning, legacy)。"""
    data, first_fail = evaluate(root, tier=tier, run_expensive=False, gate_mode=gate_mode, save=True)
    legacy = data.get("legacy")
    warn = ""
    if not first_fail:
        return True, data.get("steps", []), None, warn, legacy
    if legacy and old_allowed(root):
        warn = "老项目（%s 之前就有 landed 记录）：开工流程还差 %s %s，这一版只提示不拦；%s 起会拦。先跑 fac start 补齐。" % (
            current_version(), first_fail.get("id"), first_fail.get("name"), LEGACY_BLOCK_FROM)
        return True, data.get("steps", []), first_fail, warn, legacy
    return False, data.get("steps", []), first_fail, warn, legacy


def gate_job(root, job, brief_text="", role="", source="pump", user_quote=""):
    """job 放行判定：返回 (ok, message, warning)。没过的项目只放行开工自己要的活（建验收 skill、P6 试跑）。"""
    if user_quote:
        okq, q = record_user(root, user_quote, job if source in ("add", "queue") else "")
        if not okq:
            return False, q, ""
    if self_job(job):
        return True, "", ""
    ok, steps, first_fail, warn, legacy = project_gate(root, gate_mode=True)
    if ok:
        # 小活一档：一共只许一件在跑（同一件的验收、审查算一件），第二件不收
        sd = load_start(root)
        if sd.get("tier") == "small" and not self_job(job):
            have = small_running_things(root)
            th = thing_name(job)
            if have and th not in have:
                msg = ("小活一档（fac start --小活）：一共只许一件在跑，现在已经有：%s。第二件不收。\n"
                       "要接着做别的，改用全量开工流程：fac start --full" % "、".join(sorted(have)))
                return False, msg, warn
        if os.environ.get("FAC_URGENT"):
            append_bypass(root, "开工", job, "急：" + os.environ["FAC_URGENT"].strip())
        return True, "", warn
    # 用户原话 / 急修：只认这两样，写理由不算
    has, why = has_consent(root, job)
    if not has and os.environ.get("FAC_URGENT"):
        append_bypass(root, "开工", job, "急：" + os.environ["FAC_URGENT"].strip())
        has, why = True, "急：" + os.environ["FAC_URGENT"].strip()
    if has:
        return True, "", "已记账（%s）：这次的活照走，开工流程还差 %s %s" % (why, first_fail.get("id"), first_fail.get("name"))
    sid = first_fail.get("id", "")
    name = first_fail.get("name", "")
    detail = first_fail.get("detail") or "没过"
    msg = ("开工流程没过，停在 %s %s：%s\n"
           "先跑 fac start，过了这一步再来；开工这几步不能写理由绕过。\n"
           "%s" % (sid, name, detail, describe(first_fail)))
    return False, msg, warn


def auto_issue_mode():
    return issue_report.get_mode() if issue_report is not None else "ask"


def ask_auto_issue_mode():
    """首次启动三选一授权（只在交互终端且未设 FAC_NONINTERACTIVE=1 时调用）。"""
    out = sys.stdout
    print("首次启动：工厂自身 Bug 上报授权（只问这一次）", file=out)
    print("  1. ask  （推荐默认：生成脱敏草稿，经你确认后一键提 Issue）", file=out)
    print("  2. auto （通过四道安全脱敏闸门后自动向 DwDestiny/agent-factory 提交 Issue）", file=out)
    print("  3. off  （仅留本地草稿，不对外上报）", file=out)
    while True:
        print("请选择 [1/2/3，直接回车默认 ask]：", end="", file=out, flush=True)
        try:
            raw = sys.stdin.readline()
        except (OSError, KeyboardInterrupt):
            raw = ""
        choice = (raw or "").strip().lower()
        if choice in ("", "1", "ask"):
            return "ask"
        if choice in ("2", "auto"):
            return "auto"
        if choice in ("3", "off"):
            return "off"
        print("没听懂：%s；写 1/2/3（或 ask/auto/off），直接回车默认 ask" % choice, file=out)


def codegraph_decline_file():
    return os.path.join(fac_home(), "codegraph-declined")


def codegraph_configured_file():
    return os.path.join(fac_home(), "codegraph-configured")


def _codegraph_mcp_wired(home=None):
    try:
        if os.path.exists(codegraph_configured_file()):
            with open(codegraph_configured_file(), encoding="utf-8", errors="replace") as f:
                for line in f:
                    k, sep, v = line.partition(":")
                    if sep and k.strip() == "mcp_installed" and v.strip().lower() == "true":
                        return True
    except OSError:
        pass
    root = os.path.abspath(home) if home else os.path.expanduser("~")
    candidates = (".claude.json", ".gemini/config/mcp_config.json",
                  ".pi/agent/mcp.json", ".config/opencode/opencode.jsonc",
                  ".cursor/mcp.json")
    for rel in candidates:
        path = os.path.join(root, rel)
        try:
            if os.path.isfile(path):
                with open(path, encoding="utf-8", errors="replace") as f:
                    if "codegraph" in f.read():
                        return True
        except OSError:
            pass
    return False


def _codegraph_prompt(root):
    """只读轻量提示：Tier 1/2、未关 FAC_CODEGRAPH、缺 codegraph CLI 且未记免打扰时 needed=True；异常安全回退。"""
    decline_file = codegraph_decline_file()
    configured = _codegraph_mcp_wired()
    out = {"needed": False, "tier": None, "installed": False, "declined": False,
           "install_cmd": CODEGRAPH_INSTALL_CMD, "npm_cmd": CODEGRAPH_NPM_CMD,
           "decline_file": decline_file, "reason": "",
           "scope": "global", "configured": configured,
           "configure_file": codegraph_configured_file(),
           "mcp_cmd": CODEGRAPH_MCP_CMD, "init_cmd": CODEGRAPH_INIT_CMD,
           "setup_cmd": "fac start --setup-codegraph",
           "decline_cmd": "fac start --decline-codegraph"}
    try:
        import codegraph
        prof = codegraph.profile_project(root)
        tier, mode, provider = prof.get("tier"), prof.get("mode"), prof.get("provider") or "none"
        installed = bool(prof.get("codegraph_bin"))
        declined = os.path.exists(decline_file)
        needed = tier in (1, 2) and mode != "off" and provider == "none" and not declined
        if needed:
            reason = prof.get("hint") or prof.get("degraded_reason") or "未检测到 codegraph CLI"
        elif declined:
            reason = "已记 %s，不再提示" % decline_file
        elif mode == "off":
            reason = "FAC_CODEGRAPH=off"
        elif tier not in (1, 2):
            reason = "项目画像 Tier %s 不需要 CodeGraph" % tier
        elif provider != "none":
            reason = "已有可用图谱后端：%s" % provider
        else:
            reason = prof.get("hint") or prof.get("degraded_reason") or ""
        out.update({"needed": needed, "tier": tier, "installed": installed,
                    "declined": declined, "reason": reason,
                    "configured": _codegraph_mcp_wired(),
                    "configure_file": codegraph_configured_file()})
    except Exception as e:
        out["reason"] = "代码图谱画像探测失败：%s" % str(e)[:160]
    return out


def _print_codegraph_status(p):
    out = sys.stdout
    print("【可选增强待确认】项目画像为 Tier %s，未安装 codegraph CLI（当前用内置基线，不会静默略过）" % p.get("tier"), file=out)
    print("  CodeGraph 是 100% 本地免费开源（MIT）代码知识图谱：给工人注入调用链简报、拆活符号耦合预警与增量测试扩面。", file=out)
    print("  安装：%s" % p.get("install_cmd"), file=out)
    print("  或：%s" % p.get("npm_cmd"), file=out)
    print("  本机全局配置：用户授权后运行 %s（或暂不启用 %s）" % (p.get("setup_cmd"), p.get("decline_cmd")), file=out)
    print("  主控请先向用户确认是否启用本机全局 CodeGraph 配置；用户暂不启用时设 FAC_CODEGRAPH=off，或交互式 fac start 选 2 写 %s" % p.get("decline_file"), file=out)


def _print_codegraph_confirm_block(p):
    out = sys.stdout
    print("【可选增强待确认】项目画像为 Tier %s，未安装 codegraph CLI（不会偷偷下载）" % p.get("tier"), file=out)
    print("  CodeGraph 是 100% 本地免费开源（MIT）代码知识图谱：给工人注入调用链简报、拆活符号耦合预警与增量测试扩面。", file=out)
    print("  安装：%s" % p.get("install_cmd"), file=out)
    print("  或：%s" % p.get("npm_cmd"), file=out)
    print("  本机全局配置：用户授权后运行 %s（或暂不启用 %s）" % (p.get("setup_cmd"), p.get("decline_cmd")), file=out)
    print("  主控请先向用户确认是否安装 codegraph CLI；用户暂不启用时写 %s 或设 FAC_CODEGRAPH=off。" % p.get("decline_file"), file=out)


def ask_codegraph_action(p):
    """交互终端三选一：安装 / 本机不再提示 / 跳过本次（只在交互终端调用）。"""
    out = sys.stdout
    print("【可选增强待确认】项目画像为 Tier %s，未安装 codegraph CLI" % p.get("tier"), file=out)
    print("  CodeGraph 是 100% 本地免费开源（MIT）代码知识图谱：给工人注入调用链简报、拆活符号耦合预警与增量测试扩面。", file=out)
    print("  1) 授权完成本机全局 CodeGraph 配置（安装本地 CLI + 全局接入各 AI 助手 MCP + 为当前仓建本地索引）", file=out)
    print("  2) 暂不安装，本机全局不再提示（写入 %s）" % p.get("decline_file"), file=out)
    print("  3) 跳过本次", file=out)
    while True:
        print("请选择 [1/2/3，直接回车默认 3]：", end="", file=out, flush=True)
        try:
            raw = sys.stdin.readline()
        except (OSError, KeyboardInterrupt):
            raw = ""
        choice = (raw or "").strip().lower()
        if choice in ("", "3", "skip"):
            return "skip"
        if choice in ("1", "install"):
            return "install"
        if choice in ("2", "decline"):
            return "decline"
        print("没听懂：%s；写 1/2/3（或 install/decline/skip），直接回车默认 3" % choice, file=out)


def _write_codegraph_declined(decline_file, reason):
    tmp = ""
    try:
        os.makedirs(os.path.dirname(decline_file), exist_ok=True)
        tmp = "%s.tmp.%d.%d" % (decline_file, os.getpid(), time.time_ns())
        with open(tmp, "w", encoding="utf-8") as f:
            f.write("declined_at: %s\nreason: %s\n" % (now_iso(), reason))
        os.replace(tmp, decline_file)
        return True
    except OSError as e:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass
        print("写不进 %s：%s" % (decline_file, e))
        return False


def _install_codegraph():
    if not shutil.which("curl"):
        print("没找到 curl，请手动安装：%s" % CODEGRAPH_NPM_CMD)
        return False
    print("正在运行官方安装脚本：%s" % CODEGRAPH_INSTALL_CMD)
    try:
        p = subprocess.run(["sh", "-c", CODEGRAPH_INSTALL_CMD], stdin=subprocess.DEVNULL)
    except OSError as e:
        print("安装命令执行失败：%s；可改用：%s" % (e, CODEGRAPH_NPM_CMD))
        return False
    if p.returncode != 0:
        print("安装脚本退出 %s；可改用：%s" % (p.returncode, CODEGRAPH_NPM_CMD))
        return False
    cg_bin = _resolve_codegraph_bin()
    if not cg_bin:
        print("安装脚本已跑完，但没找到 codegraph 可执行文件；可改用：%s" % CODEGRAPH_NPM_CMD)
        return False
    rc, so, se = run([cg_bin, "--version"], timeout=10)
    if rc == 0:
        print("已安装 codegraph：%s" % (so.strip().splitlines()[0] if so.strip() else "codegraph --version 通过"))
        return True
    print("安装脚本已跑完，但 codegraph --version 未通过（%s）；可改用：%s" % ((se or so or ("退出 %s" % rc)).strip()[:160], CODEGRAPH_NPM_CMD))
    return False


def _read_codegraph_configured_bin():
    try:
        with open(codegraph_configured_file(), encoding="utf-8", errors="replace") as f:
            for line in f:
                k, sep, v = line.partition(":")
                if sep and k.strip() == "bin":
                    p = v.strip()
                    if p and os.path.isabs(p):
                        if p.startswith("/proc/self/") or p.startswith("/proc/thread-self/"):
                            return None
                        rp = os.path.realpath(p)
                        if rp.startswith("/proc/self/") or rp.startswith("/proc/thread-self/"):
                            return None
                        if os.path.isfile(rp) and os.access(rp, os.X_OK):
                            return rp
    except OSError:
        pass
    return None


def _resolve_codegraph_bin():
    env_bin = str(os.environ.get("FAC_CODEGRAPH_BIN", "") or "").strip()
    if env_bin:
        if os.path.isfile(env_bin) and os.access(env_bin, os.X_OK):
            return os.path.abspath(env_bin)
        p = shutil.which(env_bin)
        return os.path.abspath(p) if p else None
    p = shutil.which("codegraph")
    if p:
        return os.path.abspath(p)
    p = _read_codegraph_configured_bin()
    if p:
        return p
    for cand in ("~/.local/bin/codegraph", "~/.codegraph/bin/codegraph"):
        ap = os.path.expanduser(cand)
        if os.path.isfile(ap) and os.access(ap, os.X_OK):
            return os.path.abspath(ap)
    return None


def _write_codegraph_configured(path, cli_ver, mcp_ok, cg_bin):
    tmp = ""
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = "%s.tmp.%d.%d" % (path, os.getpid(), time.time_ns())
        with open(tmp, "w", encoding="utf-8") as f:
            f.write("configured_at: %s\nscope: global\ncli_version: %s\nmcp_installed: %s\nbin: %s\n" % (now_iso(), cli_ver, "true" if mcp_ok else "false", cg_bin))
        os.replace(tmp, path)
        return True
    except OSError as e:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass
        print("写不进 %s：%s" % (path, e))
        return False


def _setup_codegraph_global(root):
    root = os.path.abspath(root)
    cg_bin = _resolve_codegraph_bin()
    if not cg_bin:
        if not _install_codegraph():
            print("可改用：%s" % CODEGRAPH_NPM_CMD)
            return 1
        cg_bin = _resolve_codegraph_bin()
    if not cg_bin:
        print("未找到 codegraph CLI；可改用：%s" % CODEGRAPH_NPM_CMD)
        return 1
    cg_bin = os.path.abspath(cg_bin)
    # 全局 MCP 接入：失败不得假成功或写 configured
    try:
        proc = subprocess.run([cg_bin, "install", "-y"], cwd=root, stdin=subprocess.DEVNULL)
    except OSError as e:
        print("运行 codegraph install -y 失败：%s" % e)
        return 1
    if proc.returncode != 0:
        print("codegraph install -y 失败（退出 %s）；未写入全局配置标记" % proc.returncode)
        return 1
    print("codegraph install -y 完成：已接入本机全局 MCP")
    rc, so, se = run([cg_bin, "--version"], timeout=10)
    cli_ver = (so.strip().splitlines()[0] if (rc == 0 and so.strip()) else "unknown")
    if not _write_codegraph_configured(codegraph_configured_file(), cli_ver, True, cg_bin):
        return 1
    # 清理旧 decline
    try:
        os.unlink(codegraph_decline_file())
    except OSError:
        pass
    # 当前仓本地索引
    tier = None
    try:
        import codegraph as _cg
        prof = _cg.profile_project(root)
        tier = prof.get("tier")
    except Exception:
        tier = None
    is_git = os.path.exists(os.path.join(root, ".git"))
    if not is_git:
        index_status = "跳过（非 git 仓）"
    elif os.path.isdir(os.path.join(root, ".codegraph")):
        index_status = "跳过（已有 .codegraph）"
    elif tier not in (1, 2):
        index_status = "跳过（非 Tier 1/2）"
    else:
        try:
            proc2 = subprocess.run([cg_bin, "init", "-y", "--local-only", "."], cwd=root, stdin=subprocess.DEVNULL)
        except OSError as e:
            print("当前仓索引初始化失败：%s" % e)
            return 1
        if proc2.returncode != 0:
            print("当前仓索引初始化失败（codegraph init 退出 %s）" % proc2.returncode)
            return 1
        index_status = "已完成"
    print("CodeGraph 本机全局配置完成")
    print("  CLI 版本：%s" % cli_ver)
    print("  全局 MCP：ok")
    print("  全局配置标记：%s" % codegraph_configured_file())
    print("  当前仓索引：%s" % index_status)
    return 0


def _handle_codegraph_human(root, p=None):
    if p is None:
        p = _codegraph_prompt(root)
    if not p.get("needed"):
        return p
    if sys.stdin.isatty() and os.environ.get("FAC_NONINTERACTIVE") != "1":
        choice = ask_codegraph_action(p)
        if choice == "install":
            _setup_codegraph_global(root)
        elif choice == "decline":
            if _write_codegraph_declined(p.get("decline_file"), "用户在 fac start 选择暂不启用本机全局 CodeGraph 配置"):
                print("已记：本机不再提示 CodeGraph 安装（%s）" % p.get("decline_file"))
        else:
            print("已跳过本次 CodeGraph 安装；以后要装：%s" % p.get("install_cmd"))
    else:
        _print_codegraph_confirm_block(p)
    return p


def _plan_progress(root):
    plan_dir = os.path.join(root, ".factory", "plan")
    steps = ("define", "worth", "map", "design")
    names = {"define": "定义业务", "worth": "必要性分析", "map": "梳理业务", "design": "方案设计"}
    skipped = _plan_skips(plan_dir)
    out = {}
    lst = []
    for s in steps:
        p = os.path.join(plan_dir, s + ".md")
        if s in skipped:
            st = "跳过：%s" % skipped[s]
        elif os.path.isfile(p):
            st = "已写（%s）" % ("可选" if s == "worth" else "在写/写全")
        elif s == "worth":
            st = "可选"
        else:
            st = "没做"
        out[s] = st
        lst.append({"step": s, "name": names[s], "status": st})
    return out, lst


def _ui_design_present(root):
    for rel in (".factory/design", ".factory/ui.tsv", ".factory/ui-host.json"):
        if os.path.exists(os.path.join(root, rel)):
            return True
    return False


def uigate_accept_strict(root, src=None):
    """与 scripts/fac 的 uigate_accept_strict 同一判定：FAC_UI/FAC_UI_DESIGN 未关时，显式开启或已有设计包三件之一才严格拦。"""
    v = (os.environ.get("FAC_UI") or "").strip().lower()
    if v in ("no", "off", "false", "0"):
        return False
    d = (os.environ.get("FAC_UI_DESIGN") or "").strip().lower()
    if d in ("off", "no", "false", "0"):
        return False
    if d in ("on", "yes", "true", "1", "strict"):
        return True
    for base in (root, src):
        if base and _ui_design_present(base):
            return True
    return False


def _print_ui_migration_hint(root, as_json=False):
    """老界面仓迁移提示：含界面文件、界面设计包三件都没有且未配 FAC_UI_DESIGN、FAC_UI 未关时给一行提示；--json 时写 stderr，不污染 stdout。"""
    try:
        v = (os.environ.get("FAC_UI") or "").strip().lower()
        if v in ("no", "off", "false", "0"):
            return
        if _ui_design_present(root) or os.environ.get("FAC_UI_DESIGN"):
            return
        has_ui = False
        for dp, dn, fn in os.walk(root):
            if any(x in dp.split(os.sep) for x in (".git", "_tmp", ".factory", "node_modules")):
                dn[:] = []
                continue
            for f in fn:
                if f.endswith((".tsx", ".jsx", ".css", ".scss", ".html")) or (os.path.relpath(dp, root).replace(os.sep, "/").startswith("site/js") and f.endswith(".js")):
                    has_ui = True
                    break
            if has_ui:
                break
        if has_ui:
            print("迁移提示：老界面仓未接入 .factory/design/（界面硬闸已降级放行）：接入 .factory/design/ 启用严格闸，或设 FAC_UI_DESIGN=off 明确关闭", file=sys.stderr if as_json else sys.stdout)
    except Exception:
        pass


def main(argv):
    root = os.path.abspath(os.getcwd())
    args = list(argv)
    if "--root" in args:
        i = args.index("--root")
        if i + 1 < len(args):
            root = os.path.abspath(args[i + 1])
        del args[i:i + 2]
    if args and args[0] == "gate":
        # 内部用：start.py gate --job <活名> [--role <角色>] [--source add|queue|pump] [--user <原话>] [--brief <文件>]
        job, role, source, uq, brief = "", "", "pump", "", ""
        a = args[1:]
        i = 0
        while i < len(a):
            if a[i] == "--job" and i + 1 < len(a):
                job = a[i + 1]; i += 2
            elif a[i] == "--role" and i + 1 < len(a):
                role = a[i + 1]; i += 2
            elif a[i] == "--source" and i + 1 < len(a):
                source = a[i + 1]; i += 2
            elif a[i] == "--user" and i + 1 < len(a):
                uq = a[i + 1]; i += 2
            elif a[i] == "--brief" and i + 1 < len(a):
                brief = a[i + 1]; i += 2
            else:
                i += 1
        ok, msg, warn = gate_job(root, job, read_text(brief) if brief else "", role, source, uq)
        if msg:
            print(msg, file=sys.stderr)
        if warn:
            print("提示：" + warn, file=sys.stderr)
        return 0 if ok else GATE_EXIT
    if args and args[0] == "consent":
        uq = ""
        job = ""
        a = args[1:]
        for i, x in enumerate(a):
            if x in ("--user", "--ack") and i + 1 < len(a):
                uq = a[i + 1]
            if x == "--job" and i + 1 < len(a):
                job = a[i + 1]
        ok, why = record_user(root, uq, job)
        if not ok:
            print(why, file=sys.stderr)
            return 2
        print("已记：开工流程按用户原话放行（%s）。记在 _tmp/factory/bypass.tsv" % why)
        return 0
    # 正常 fac start：解析 --json / --小活 / --user / --ack / --tier / --auto-issue
    as_json = False
    status = False
    small = False
    tier = None
    uq = ""
    auto_issue = None
    setup_cg = False
    decline_cg = False
    a = list(args)
    i = 0
    while i < len(a):
        x = a[i]
        if x == "--json":
            as_json = True; i += 1
        elif x == "--status":
            status = True; i += 1
        elif x == "--setup-codegraph":
            setup_cg = True; i += 1
        elif x == "--decline-codegraph":
            decline_cg = True; i += 1
        elif x in ("--小活", "--small"):
            small = True; tier = "small"; i += 1
        elif x in ("--全量", "--full"):
            tier = "full"; i += 1
        elif x in ("--user", "--ack") and i + 1 < len(a):
            uq = a[i + 1]; i += 2
        elif x.startswith("--user=") or x.startswith("--ack="):
            uq = x.split("=", 1)[1]; i += 1
        elif x == "--auto-issue" and i + 1 < len(a):
            auto_issue = a[i + 1]; i += 2
        elif x.startswith("--auto-issue="):
            auto_issue = x.split("=", 1)[1]; i += 1
        elif x in ("-h", "--help"):
            _print_ui_migration_hint(root, as_json=as_json)
            print("用法：fac start [--json] [--小活] [--status] [--user <用户原话>] [--auto-issue ask|auto|off] [--setup-codegraph|--decline-codegraph]")
            return 0
        else:
            print("不认识的参数：%s。用法：fac start [--json] [--小活] [--status] [--user <用户原话>] [--auto-issue ask|auto|off] [--setup-codegraph|--decline-codegraph]" % x, file=sys.stderr)
            return 2
    if setup_cg and decline_cg:
        print("参数互斥：--setup-codegraph 与 --decline-codegraph 不能同时使用", file=sys.stderr)
        return 2
    if auto_issue is not None and auto_issue not in ("ask", "auto", "off"):
        print("--auto-issue 只能是 ask、auto 或 off（收到：%s）" % auto_issue, file=sys.stderr)
        return 2
    if setup_cg:
        return _setup_codegraph_global(root)
    if decline_cg:
        if _write_codegraph_declined(codegraph_decline_file(), "用户选择暂不启用 CodeGraph"):
            print("已记：本机全局不再提示 CodeGraph（%s）" % codegraph_decline_file())
        return 0
    # --status 非 JSON 时迁移提示挪到状态摘要后面（见下），别把主状态摘要挤下去；其余入口照旧先提示
    if as_json or not status:
        _print_ui_migration_hint(root, as_json=as_json)
    if status:
        data, first_fail = evaluate(root, tier=tier, run_expensive=False, gate_mode=True, save=False, readonly=True)
        plan_map, plan_list = _plan_progress(root)
        data["plan"] = plan_map
        data["plan_progress"] = plan_list
        data["readonly"] = True
        cg_prompt = _codegraph_prompt(root)
        data["codegraph_prompt"] = cg_prompt
        if uq:
            data["readonly_note"] = "只读模式不记用户原话"
        if as_json:
            print(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True))
        else:
            print("开工状态（只读，不写文件）")
            if uq:
                print("提示：只读模式不记用户原话（未写 bypass.tsv，也未改动项目或本机配置）")
            for st in data.get("steps", []):
                print("%s %s：%s" % (st.get("id"), st.get("name"), st.get("status")))
            print("规划四步：")
            for item in plan_list:
                print("%s：%s" % (item.get("name"), item.get("status")))
            if first_fail:
                print(describe(first_fail, with_warning=False))
            _print_step_warnings(data)
            if cg_prompt.get("needed"):
                _print_codegraph_status(cg_prompt)
            _print_ui_migration_hint(root, as_json=False)
        return 0
    cg_prompt = _codegraph_prompt(root)
    if issue_report is not None:
        if auto_issue is not None:
            try:
                issue_report.set_mode(auto_issue)
            except ValueError as e:
                print(str(e), file=sys.stderr)
                return 2
            if not as_json:
                print("已记录：自动上报工厂 Bug 的授权档位 %s（写入本机配置）" % auto_issue)
        elif not as_json and not issue_report.is_mode_configured():
            bad_mode = ""
            if hasattr(issue_report, "invalid_mode_value"):
                bad_mode = issue_report.invalid_mode_value() or ""
            if bad_mode and not as_json:
                print("提示：自动上报工厂 Bug 的档位值 %s 不是合法值（只能是 ask、auto、off），按未配置处理" % bad_mode)
            if sys.stdin.isatty() and os.environ.get("FAC_NONINTERACTIVE") != "1":
                choice = ask_auto_issue_mode()
                issue_report.set_mode(choice)
                print("已记录：自动上报工厂 Bug 的授权档位 %s（写入本机配置）" % choice)
                print("提示：可用 --auto-issue ask|auto|off 修改")
            else:
                issue_report.set_mode("ask")
                print("提示：自动上报工厂 Bug 默认 ask（非交互模式）；可用 --auto-issue ask|auto|off 修改")
    if not as_json:
        _handle_codegraph_human(root, cg_prompt)
    _record_started_project(root)
    if uq:
        ok, why = record_user(root, uq)
        if not ok:
            print(why, file=sys.stderr)
            return 2
        print("已记：开工流程按用户原话放行（%s）。记在 _tmp/factory/bypass.tsv" % why)
        data, first_fail = evaluate(root, tier=tier, run_expensive=False, gate_mode=False, save=False)
        if as_json:
            data["auto_issue_mode"] = auto_issue_mode()
            data["codegraph_prompt"] = _codegraph_prompt(root)
            print(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True))
        else:
            print("开工流程按用户原话放行；还没补的步骤：%s" % (
                ("停在 " + first_fail["id"] + " " + first_fail["name"] + "：" + (first_fail.get("detail") or "")) if first_fail else "没有"))
        return 0
    # 记住这一档
    if tier is not None:
        data0 = load_start(root)
        data0["tier"] = tier
        if os.path.isdir(os.path.join(root, ".factory")):
            save_start(root, data0)
    elif small:
        tier = "small"
    data, first_fail = evaluate(root, tier=tier, run_expensive=True, gate_mode=False, save=True)
    legacy = bool(data.get("legacy"))
    old_ok = legacy and old_allowed(root)
    urgent = bool(os.environ.get("FAC_URGENT"))
    if urgent and first_fail:
        append_bypass(root, "开工", "开工", "急：" + os.environ["FAC_URGENT"].strip())
    if as_json:
        data["auto_issue_mode"] = auto_issue_mode()
        data["codegraph_prompt"] = _codegraph_prompt(root)
        print(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True))
    else:
        if not first_fail:
            if data.get("tier") == "small":
                print("开工流程全过（小活一档：M1 M2 P1 P3）。一共只许一件在跑，不许发版。可以开工：fac add <活名>")
            else:
                print("开工流程全过（%s）。可以开工：fac add <活名>" % " ".join(STEPS_FULL))
        elif old_ok:
            print("开工流程：老项目（%s 之前就有 landed 记录），这一版只提示不拦，%s 起会拦。" % (current_version(), LEGACY_BLOCK_FROM))
            print(describe(first_fail, with_warning=False))
        elif urgent:
            print("FAC_URGENT=%s：急修照走，开工流程还没收完。" % os.environ["FAC_URGENT"])
            print(describe(first_fail, with_warning=False))
        else:
            print(describe(first_fail, with_warning=False))
            print("过了再跑：fac start")
        _print_step_warnings(data)
    if not first_fail:
        return 0
    if old_ok or urgent:
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
