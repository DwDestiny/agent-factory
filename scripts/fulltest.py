#!/usr/bin/env python3
"""完整测试：大版本发版前、结束工厂任务前、用户说「完整测试」时，调项目验收 skill，用专用测试账户走遍全流程。

Input:  项目根（缺省当前 git 仓库）；--ver/--account/--engine/--tier/--base/--dry-run；
        fulltest check <证据目录> --round <令牌> [--sha/--ver/--account/--engine/--must-walk/--tier/--chains/--peer-shas] [--record]；
        fulltest status [--sha/--ver] [--json]；内部 gate/waterline/verify-must-walk 给 fac ready、health 和验收复用。
Output: 任务书写到 _tmp/factory/fulltest/brief.md（默认走 fac add 入队；--dry-run 只打印/落盘不入队）；
        必走清单原子写到 _tmp/factory/fulltest/must-walk.json，并在安全时同步一份到工作树 _ref/fulltest/must-walk.json 给远程打工机兜底
        （写以前先把 /_ref/ 写进这棵工作树的 info/exclude，不让 git status 变脏；没有 _tmp/factory 的远端沙箱：要求了清单就回退读它，
        按模板原命令自检、没带 --must-walk 时副本记的提交号对得上要核的提交也自动按它核；主检出和本地夹具绝不回退）；
        核验结果写 _tmp/factory/fulltest.tsv（8/11/12 列兼容（第 12 列为可选 ux_score）：旧 8 列、分级/带链路元数据 11 列、带体验分的 12 列）。
Pos:     scripts/fac 的 fulltest 分支调用；任务书模板在 assets/examples/brief-fulltest.md。
"""
import argparse
import contextlib
import glob
import json
import os
import posixpath
import re
import subprocess
import sys

DIMS = ("能通", "能用", "好用", "好看")
VERDICTS = ("VERIFIED", "NOT_VERIFIED", "INCONCLUSIVE")
TSV_NAME = os.path.join("_tmp", "factory", "fulltest.tsv")
BRIEF_REL = os.path.join("_tmp", "factory", "fulltest", "brief.md")
MUST_WALK_REL = os.path.join("_tmp", "factory", "fulltest", "must-walk.json")
REF_MUST_WALK_REL = os.path.join("_ref", "fulltest", "must-walk.json")
LEDGER_REL = os.path.join("_tmp", "factory")
TIER_ORDER = {"L1": 1, "L2": 2, "L3": 3}
ASSERTION_TYPES = ("ui_hard", "e2e_flow", "cli_exec", "restart_persist")


def die(msg, rc=2):
    print(msg, file=sys.stderr)
    return rc


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def read_project_config(root):
    cfg = {}
    for line in read_text(os.path.join(root, ".factory", "config")).splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip()
        if re.match(r"^FAC_[A-Z_]+$", k):
            cfg[k] = v.strip()
    return cfg


def config_value(root, key):
    v = os.environ.get(key)
    if v is not None and v.strip() != "":
        return v.strip()
    return (read_project_config(root).get(key) or "").strip()


def project_root(explicit=None):
    """git common-dir 对应的主工作树；--separate-git-dir 时 gitdir 不是 .git，绝不起它的父目录当项目根。"""
    base = os.path.abspath(explicit) if explicit else None
    cmd = ["git"] + (["-C", base] if base else []) + ["rev-parse", "--path-format=absolute", "--git-common-dir"]
    gd = ""
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        if r.returncode == 0 and r.stdout.strip():
            gd = r.stdout.strip().rstrip("/") or r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        gd = ""
    if gd:
        if os.path.basename(gd) == ".git":
            parent = os.path.dirname(gd)
            if parent:
                return os.path.abspath(parent)
        wt = _main_worktree(base, gd)
        if wt:
            return wt
        top = _show_toplevel(base)
        if top:
            return top
    return base or os.path.abspath(os.getcwd())


def _git_out(args):
    try:
        r = subprocess.run(["git"] + args, capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return ""
    return r.stdout if r.returncode == 0 else ""


def _main_worktree(base=None, gitdir=""):
    """worktree list --porcelain 的第一条 worktree 就是主工作树（Git 保证）；目录不在、或它本身就是独立 gitdir
    （--separate-git-dir 时 Git 把 gitdir 当成主工作树报）都返回空串，交给 --show-toplevel 回退。"""
    out = _git_out((["-C", base] if base else []) + ["worktree", "list", "--porcelain"])
    for line in out.splitlines():
        if line.startswith("worktree "):
            wt = line[len("worktree "):].strip()
            if not wt or not os.path.isdir(wt):
                return ""
            if gitdir and os.path.abspath(wt) == os.path.abspath(gitdir):
                return ""
            return os.path.abspath(wt)
    return ""


def _show_toplevel(base=None):
    out = _git_out((["-C", base] if base else []) + ["rev-parse", "--show-toplevel"]).strip()
    return os.path.abspath(out) if out and os.path.isdir(out) else ""


def git_head(root):
    try:
        r = subprocess.run(["git", "-C", root, "rev-parse", "HEAD"], capture_output=True, text=True, timeout=10)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def doing_version(root):
    """范围表里唯一一版“在做”的版本；没有或不止一版返回空。"""
    p = os.path.join(root, ".factory", "versions.md")
    text = read_text(p)
    if not text:
        return ""
    vs = []
    for line in text.splitlines():
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) >= 2 and cells[-1] == "在做":
            vs.append(cells[0])
    return vs[0] if len(vs) == 1 else ""


def current_version(root):
    v = doing_version(root)
    if v:
        return v
    for name in ("VERSION",):
        v = read_text(os.path.join(root, name)).strip().splitlines()
        if v and v[0].strip():
            return v[0].strip()
    try:
        pkg = json.loads(read_text(os.path.join(root, "package.json")))
        if isinstance(pkg, dict) and pkg.get("version"):
            return str(pkg["version"]).strip()
    except ValueError:
        pass
    m = re.search(r"(?m)^>\s*([0-9][^\s]*)\s", read_text(os.path.join(root, "SKILL.md")))
    return m.group(1) if m else ""


def find_skills(root):
    return [p for p in sorted(glob.glob(os.path.join(root, ".agents", "skills", "verify-*", "SKILL.md"))) if os.path.isfile(p)]


def find_maps(root, skills):
    maps = []
    for skill in skills:
        feat = os.path.join(os.path.dirname(skill), "features")
        if not os.path.isdir(feat):
            continue
        for dp, ds, fns in os.walk(feat):
            ds[:] = sorted(d for d in ds if d not in (".git", "_tmp", "__pycache__"))
            for fn in sorted(fns):
                if fn.endswith(".md"):
                    maps.append(os.path.relpath(os.path.join(dp, fn), root).replace(os.sep, "/"))
    seen, uniq = set(), []
    for m in sorted(maps):
        if m not in seen:
            seen.add(m)
            uniq.append(m)
    return uniq


UI_OFF_VALUES = ("no", "off", "false", "0")


def resolve_ui(root):
    v = config_value(root, "FAC_UI").strip().lower()
    if v in UI_OFF_VALUES:
        return False, True
    if v == "yes":
        return True, True
    return True, False


def _has_design_modules(root):
    """项目根下 .factory/design 是否存在至少一个非隐藏子目录（界面模块）。"""
    d = os.path.join(root, ".factory", "design")
    if not os.path.isdir(d):
        return False
    try:
        for name in os.listdir(d):
            if name.startswith("."):
                continue
            if os.path.isdir(os.path.join(d, name)):
                return True
    except OSError:
        return False
    return False


def resolve_account(root, explicit):
    a = (explicit or "").strip()
    if a:
        return a
    a = config_value(root, "FAC_TEST_ACCOUNT")
    return a


def valid_account(a):
    a = (a or "").strip()
    if not a:
        return False
    if re.match(r"^<.*>$", a):
        return False
    return True


def account_ok(account, ui_required):
    """check/status/gate 共用：有界面项目必须有有效账户；纯 CLI 项目允许空账户，占位符一概不算。"""
    a = (account or "").strip()
    if not a:
        return not ui_required
    return valid_account(a)


def fail_text(title, details):
    lines = [title] + ["  " + d for d in details]
    return "\n".join(lines)


def write_atomic(path, text):
    parent = os.path.dirname(path)
    os.makedirs(parent, exist_ok=True)
    tmp = path + ".tmp.%s" % os.getpid()
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def load_template():
    d = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    p = os.path.join(d, "assets", "examples", "brief-fulltest.md")
    return read_text(p), p


def compact_json(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def dedupe_json(items):
    out, seen = [], set()
    for x in items or []:
        try:
            key = compact_json(x)
        except (TypeError, ValueError):
            key = str(x)
        if key not in seen:
            seen.add(key)
            out.append(x)
    return out


def last_verified_sha(root):
    for row in reversed(read_tsv(root)):
        if row.get("verdict") == "VERIFIED" and (row.get("sha") or "").strip():
            return row["sha"].strip()
    return ""


def clean_rel_path(path):
    p = (path or "").strip().replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return p.strip("/")


def normalize_chain_maps(root, chain_maps, project_maps):
    """链路里写的逻辑地图路径归一到项目里真实的 features/*.md；认不出原样保留，绝不静默丢掉。"""
    root = os.path.abspath(root)
    project_maps = [clean_rel_path(x) for x in project_maps or []]
    out = []
    for raw in chain_maps or []:
        if not isinstance(raw, str) or not raw.strip():
            continue
        item = raw.strip()
        if os.path.isabs(item):
            try:
                item = os.path.relpath(item, root)
            except ValueError:
                pass
        item = clean_rel_path(item)
        candidates = []
        if item in project_maps:
            candidates = [item]
        else:
            suffix = "/" + item
            candidates = [m for m in project_maps if m.endswith(suffix)]
            if not candidates and item.startswith("features/"):
                candidates = [m for m in project_maps if m.endswith(suffix) or m.endswith("/" + item)]
        if not candidates:
            candidates = [item]
        for c in candidates:
            if c not in out:
                out.append(c)
    return out


def assertion_parts(item):
    """机械断言统一成 (类型, 内容, 展示文字)。字符串断言没有类型，仍按原文核对。"""
    if isinstance(item, dict):
        key = next((k for k in ASSERTION_TYPES if k in item), "")
        if not key and item.get("type") in ASSERTION_TYPES:
            key = item.get("type")
        detail = ""
        if key:
            detail = str(item.get(key, "")).strip()
        if not detail:
            vals = [str(v).strip() for k, v in sorted(item.items()) if k != "type" and str(v).strip()]
            detail = vals[0] if vals else key
        label = ("%s：%s" % (key, detail)) if key else detail
        return key, detail, label or compact_json(item)
    text = str(item or "").strip()
    return "", text, text


def must_walk_payload(root, plan, sha, base, all_maps):
    chain_ids = []
    for c in plan.get("chains") or []:
        cid = c.get("id", "") if isinstance(c, dict) else ""
        if cid and cid not in chain_ids:
            chain_ids.append(cid)
    tier = plan.get("tier") if plan.get("tier") in TIER_ORDER else "L3"
    reason = plan.get("reason") or ""
    if tier == "L2":
        maps = normalize_chain_maps(root, plan.get("maps") or [], all_maps)
        if not maps:
            tier = "L3"
            reason = (reason + "；" if reason else "") + "命中链路没有可机核的必走地图，回退 L3 全量"
            maps = list(all_maps)
    elif tier == "L3":
        maps = list(all_maps)
    else:
        maps = []
    return {
        "schema": 1,
        "tier": tier,
        "reason": reason,
        "sha": sha,
        "base": base,
        "chains": chain_ids,
        "maps": maps,
        "assertions": dedupe_json(plan.get("assertions") or []),
        "peer_shas": plan.get("peer_shas") or {},
        "missing_peers": plan.get("missing_peers") or [],
        "doc_only": bool(plan.get("doc_only")),
        "graph": plan.get("graph", {"provider": "none", "fresh": False}),
    }


def write_must_walk(path, payload):
    write_atomic(path, json.dumps(payload, ensure_ascii=False, indent=1, sort_keys=True) + "\n")


def _strictly_inside(path, rootreal):
    try:
        real = os.path.realpath(path)
        return real != rootreal and os.path.commonpath([rootreal, real]) == rootreal
    except (OSError, ValueError):
        return False


def _ref_must_walk_candidate(root, create=False):
    """工作树 _ref/fulltest/must-walk.json 的安全落点。返回 (路径, 风险)；风险非空就绝不写、也绝不拿它当清单。"""
    if not root:
        return "", ""
    rootreal = os.path.realpath(root)
    if not os.path.isdir(rootreal):
        return "", "项目根不在"
    ref = os.path.join(rootreal, "_ref")
    sub = os.path.join(ref, "fulltest")
    target = os.path.join(sub, "must-walk.json")
    risk = ""
    for path, label in ((ref, "参考目录 _ref"), (sub, "参考目录 _ref/fulltest"), (target, "must-walk.json 参考副本")):
        if os.path.islink(path):
            risk = label + " 是软链接"
            break
    if not risk:
        for path, label in ((ref, "参考目录 _ref"), (sub, "参考目录 _ref/fulltest")):
            if os.path.lexists(path) and not os.path.isdir(path):
                risk = label + " 不是目录"
                break
    if not risk and not _strictly_inside(target, rootreal):
        risk = "must-walk.json 参考副本真路径越出项目根"
    if create and not risk:
        try:
            os.makedirs(sub, exist_ok=True)
        except OSError as e:
            risk = "参考目录建不了：%s" % e
        else:
            if os.path.islink(ref) or os.path.islink(sub) or os.path.islink(target):
                risk = "参考目录或 must-walk.json 参考副本是软链接"
            elif not _strictly_inside(target, rootreal):
                risk = "must-walk.json 参考副本真路径越出项目根"
    return target, risk


def exclude_ref_dir(root):
    """把 /_ref/ 写进 info/exclude。codegraph_brief 往工作树 _ref 写只读参考用的是同一份写法，直接复用，两处不漂移。
    不写进去，参考副本就是未跟踪文件，git status 变脏，会拦下 fac ready 和 scripts/release。出错返回说明，空串是写成了。"""
    import codegraph_brief
    return codegraph_brief._exclude(root)


def _ref_shows_in_status(root):
    """参考目录在 git status 里露出来了（True）。核不了（没装 git、超时、不是 git 仓）也算露出来：宁可不留副本，不让树变脏。"""
    try:
        p = subprocess.run(["git", "-C", root, "status", "--porcelain", "--", "_ref"], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           stdin=subprocess.DEVNULL, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return True
    return p.returncode != 0 or bool(p.stdout.decode("utf-8", "replace").strip())


def write_must_walk_reference(root, payload):
    """把同一份必走清单写到工作树只读参考目录 _ref。写以前先把 /_ref/ 写进这棵工作树的 info/exclude，写不进去就不写副本；
    写完 git status 里还露出来就撤回刚写的这一份。不安全或写不了只回报原因，主路径已经落盘的生成不失败。"""
    path, risk = _ref_must_walk_candidate(root, create=False)
    if risk:
        return "", risk
    why = exclude_ref_dir(root)
    if why:
        return "", why
    path, risk = _ref_must_walk_candidate(root, create=True)
    if risk:
        return "", risk
    try:
        write_must_walk(path, payload)
    except OSError as e:
        return "", "must-walk.json 参考副本写不了：%s" % e
    if os.path.islink(path) or not _strictly_inside(path, os.path.realpath(root)):
        return "", "must-walk.json 参考副本写入后安全复核没过"
    if _ref_shows_in_status(root):
        with contextlib.suppress(OSError):
            os.unlink(path)
        return "", "参考副本会让 git status 变脏（info/exclude 没生效），已撤回不写"
    return path, ""


def _same_path(a, b):
    try:
        return os.path.abspath(a) == os.path.abspath(b) or os.path.realpath(a) == os.path.realpath(b)
    except (OSError, ValueError):
        return False


def _no_ledger(root):
    """是不是“远端、没有主控台账”的环境：<ROOT>/_tmp/factory 目录本身不在。主检出和本地测试夹具里都有这个目录。"""
    ledger = os.path.join(os.path.abspath(root), LEDGER_REL)
    return bool(root) and not os.path.lexists(ledger)


def _ref_copy_sha_matches(ref, sha):
    """参考副本记的提交号要对得上要核的提交。不知道要核哪个提交就核不了（放行，其余安全检查照做）；
    知道时副本没记提交号、读不出、对不上都算对不上。"""
    want = (sha or "").strip()
    if not want:
        return True
    return sha_matches(str(read_must_walk(ref).get("sha") or ""), want)


def _remote_ref_copy_required(root, sha):
    """远端沙箱里不带 --must-walk 的原命令（fac fulltest check <证据> --round <令牌>）要不要自动按必走清单核。
    只有四件事同时成立才要：主清单 <ROOT>/_tmp/factory/fulltest/must-walk.json 不在、没有 _tmp/factory（远程打工机的沙箱没有主控台账；
    主检出和本地夹具有这个目录，绝不在这时自动要求清单）、工作树 _ref/fulltest/must-walk.json 这份参考副本安全（不是软链接、
    真路径严格在项目根内、读得出）、副本自己记了提交号且对得上要核的这个提交。副本是别的提交的旧副本、是软链接、读不出、没记提交号，
    或者不知道要核哪个提交，都不要：旧活照旧按没有清单放行，也不拿旧副本来核。"""
    if not root or not _no_ledger(root) or os.path.lexists(os.path.join(os.path.abspath(root), MUST_WALK_REL)):
        return False
    ref, ref_risk = _ref_must_walk_candidate(root, create=False)
    if ref_risk or not ref or os.path.islink(ref) or not os.path.isfile(ref):
        return False
    if not _strictly_inside(ref, os.path.realpath(root)):
        return False
    rec = str(read_must_walk(ref).get("sha") or "").strip()
    return bool(rec) and sha_matches(rec, sha)


def locate_must_walk(must_walk_path, root="", require_exists=False, sha=""):
    """定位必走清单，返回 (路径, 安全风险, 项目根)。
    主路径不在时，只有三件事同时成立才回退到工作树 _ref/fulltest/must-walk.json：调用方要求这份清单（require_exists）、
    <ROOT>/_tmp/factory 目录不在（远程打工机的沙箱没有主控台账；主检出和本地夹具有这个目录，删了主清单绝不回退，照缺失拦）、
    副本不是软链接、真路径严格在项目根内、记的提交号对得上要核的提交（sha 已知时）。不要求清单的旧活不回退：参考目录里
    留着旧副本还是软链接都跟它无关，照旧按没有清单放行。"""
    if not must_walk_path:
        return must_walk_path, "", ""
    path = os.path.abspath(must_walk_path)
    if not root:
        # 没传项目根时只从主路径本身推根，不替任意 --must-walk 路径找兜底
        marker = os.sep + MUST_WALK_REL
        if path.endswith(marker) and len(path) > len(marker):
            root = path[:-len(marker)]
    rootreal = os.path.realpath(root) if root else ""
    main = os.path.join(os.path.abspath(root), MUST_WALK_REL) if root else ""
    ref, ref_risk = _ref_must_walk_candidate(root, create=False) if root else ("", "")
    if os.path.islink(path):
        return path, "must-walk.json 是软链接", root
    if root and _same_path(path, main):
        if os.path.exists(path):
            if not _strictly_inside(path, rootreal):
                return path, "must-walk.json 真路径越出项目根", root
            return path, "", root
        if not require_exists or not _no_ledger(root):
            return path, "", root
        if ref_risk:
            return ref or path, ref_risk, root
        if ref and os.path.isfile(ref):
            if os.path.islink(ref):
                return ref, "must-walk.json 参考副本是软链接", root
            if not _strictly_inside(ref, rootreal):
                return ref, "must-walk.json 参考副本真路径越出项目根", root
            if not _ref_copy_sha_matches(ref, sha):
                return ref, "must-walk.json 参考副本是别的提交（副本记的提交号对不上要核的 %s）" % (sha or "").strip(), root
            return ref, "", root
        return path, "", root
    if root and ref and _same_path(path, ref):
        if ref_risk:
            return path, ref_risk, root
        if not os.path.exists(path):
            return path, "", root
        if not _strictly_inside(path, rootreal):
            return path, "must-walk.json 参考副本真路径越出项目根", root
        return path, "", root
    return path, "", root


def resolve_must_walk_path(must_walk_path, root=""):
    return locate_must_walk(must_walk_path, root=root)[0]


def strip_skip_item(line):
    s = strip_field_prefix(line).strip()
    s = s.strip("`*_ \t")
    if s.startswith(("「", "“", '"')) and len(s) > 1:
        s = s[1:]
    if s.endswith(("」", "”", '"')) and len(s) > 1:
        s = s[:-1]
    return s.strip().rstrip("。；;")


def skipped_map_lines(text):
    """verdict 里“跳过的地图行：/跳过：”这一段的条目；同一段后面缩进或列表行也算。"""
    out, active = [], False
    for raw in (text or "").splitlines():
        s = strip_field_prefix(raw).strip()
        m = re.match(r"^(?:跳过的地图行|跳过)\s*[：:]\s*(.*)$", s)
        if m:
            active = True
            rest = m.group(1).strip()
            if rest and rest not in ("无", "没有", "无。"):
                out.append(strip_skip_item(rest))
            continue
        if not active:
            continue
        if not s:
            active = False
            continue
        lstripped = raw.lstrip()
        indented = raw[:1].isspace() or lstripped.startswith(("-", "*", "+", "•"))
        if indented:
            item = strip_skip_item(raw)
            if item and item not in ("无", "没有"):
                out.append(item)
            continue
        active = False
    return [x for x in out if x]


PATH_WRAP_CHARS = " \t\r\n`*_<>()[]\"'“”「」（）。、，,；;：:！？"
LINE_NO_TAIL_RE = re.compile(r":\d+(?:[-–—]\d+)?$")
MD_TOKEN_RE = re.compile(r"[^\s\[\]\(\)<>`,*\"'“”「」（）、，；;。！？：—]+")
MD_LEAD_SUBJECT_RE = re.compile(
    r"^([^\s\[\]\(\)<>`,*\"'“”「」（）、，；;。！？：:—]+?\.md"
    r"(?:#[^\s\[\]\(\)<>`,*\"'“”「」（）、，；;。！？：:—]*)?"
    r"(?::\d+(?:[-–—]\d+)?)?)(?=\s*[：:,，])"
)
SKIP_WORDS = ("没走到", "未走到", "跳过", "未走")


def _strip_wrapping_chars(t):
    old = None
    while old != t:
        old = t
        t = t.strip(PATH_WRAP_CHARS)
    return t


def _strip_line_no(t):
    m = LINE_NO_TAIL_RE.search(t)
    return (t[:m.start()], True) if m else (t, False)


def _clean_path_token(raw_tok):
    t = (raw_tok or "").strip()
    if t.split():
        t = t.split()[0]
    t = _strip_wrapping_chars(t)
    had_line = False
    t, hit = _strip_line_no(t)
    had_line = had_line or hit
    if "#" in t:
        t = t.split("#", 1)[0]
    t, hit = _strip_line_no(t)
    had_line = had_line or hit
    t = _strip_wrapping_chars(t)
    t = t.replace("\\", "/")
    while t.startswith("./"):
        t = t[2:]
    t = _strip_wrapping_chars(t)
    return t, had_line


def _path_matches_map(tok, mp, feat_suffix, skill_suffix, bare_base, *, had_line=False, allow_bare_readme=False):
    t, cleaned_had_line = _clean_path_token(tok)
    had_line = had_line or cleaned_had_line
    mp = clean_rel_path(mp)
    if not t or not mp:
        return False
    if t == mp or t.endswith("/" + mp):
        return True
    feat_suffix = clean_rel_path(feat_suffix)
    skill_suffix = clean_rel_path(skill_suffix)
    if feat_suffix and t == feat_suffix:
        return True
    if skill_suffix and (t == skill_suffix or t.endswith("/" + skill_suffix)):
        return True
    bare_base = (bare_base or "").strip().replace("\\", "/")
    if "/" not in t and bare_base and t == bare_base:
        if bare_base.lower() == "readme.md":
            return bool(had_line or allow_bare_readme)
        return True
    return False


def _boundary_char(ch):
    return not ch or ch.isspace() or not ch.isalnum()


def _skip_word_at(text, pos):
    return any(text.startswith(v, pos) for v in SKIP_WORDS)


def _full_alias_hit(text, alias):
    if not text or not alias:
        return False
    start = 0
    while True:
        pos = text.find(alias, start)
        if pos < 0:
            return False
        before = text[:pos].rstrip()
        before_ok = pos == 0 or _boundary_char(text[pos - 1]) or any(before.endswith(v) for v in SKIP_WORDS)
        end = pos + len(alias)
        after_ok = end == len(text) or _boundary_char(text[end]) or _skip_word_at(text, end)
        if before_ok and after_ok:
            return True
        start = pos + 1


def _aliases_full_hit(text, alias_set):
    return any(_full_alias_hit(text, a) for a in alias_set)


def _short_alias_name(alias):
    parts = re.split(r"[：:]", alias or "", 1)
    if len(parts) != 2:
        return ""
    short = parts[0].strip().strip("`*_ \t")
    return short if len(short) >= 3 else ""


def _short_alias_at_start(text, short):
    s = (text or "").strip()
    after = None
    if s.startswith(short):
        after = s[len(short):]
    else:
        for verb in sorted(SKIP_WORDS, key=len, reverse=True):
            if not s.startswith(verb):
                continue
            rest = s[len(verb):]
            if rest[:1].isspace():
                rest = rest.lstrip()
                if rest.startswith(short):
                    after = rest[len(short):]
                    break
    if after is None:
        return False
    return (not after or after[0].isspace() or after[0] in ":：（(—-"
            or after.startswith(SKIP_WORDS))


def _short_alias_hit(whole, alias_set):
    pieces = [whole] + [x for x in re.split(r"[、]", whole or "") if x]
    for alias in alias_set:
        short = _short_alias_name(alias)
        if short and any(_short_alias_at_start(piece, short) for piece in pieces):
            return True
    return False


def _strip_md_target(target):
    t, _line = _clean_path_token(target)
    return clean_rel_path(t)


def _map_readme_aliases(root, map_path):
    if not root:
        return set()
    mp = clean_rel_path(map_path)
    rel_dir = os.path.dirname(mp)
    readme = os.path.join(root, rel_dir, "README.md") if rel_dir else os.path.join(root, "README.md")
    text = read_text(readme)
    aliases = set()
    if not text:
        return aliases
    for title, target in re.findall(r"\[([^\]]*)\]\(([^)]+)\)", text):
        title = title.strip().strip("`*_ \t")
        if not title:
            continue
        t = _strip_md_target(target)
        if not t or "://" in t:
            continue
        resolved = posixpath.normpath(posixpath.join(rel_dir, t) if rel_dir else t)
        if clean_rel_path(resolved) == mp or t == mp:
            aliases.add(title)
    return aliases


def _must_walk_root(must_walk_path, root=""):
    if root:
        return os.path.abspath(root)
    p = os.path.abspath(must_walk_path) if must_walk_path else ""
    s = p.replace("\\", "/")
    # 主路径 _tmp/factory/fulltest/must-walk.json 和参考副本 _ref/fulltest/must-walk.json 都能反推出项目根
    for marker in ("/_tmp/factory/", "/" + REF_MUST_WALK_REL.replace(os.sep, "/")):
        idx = s.rfind(marker)
        if idx >= 0:
            return s[:idx] or "/"
    return ""


def _feature_suffix(mp):
    if mp.startswith("features/"):
        return mp
    idx = mp.rfind("/features/")
    return mp[idx + 1:] if idx >= 0 else ""


def _skill_suffix(mp):
    m = re.search(r"(?:^|/)skills/([^/]+)/(features/.+)$", mp)
    return m.group(1) + "/" + m.group(2) if m else ""


def _link_text_hits(text, mp, feat_suffix, skill_suffix, bare_base, alias_set):
    value = (text or "").strip().strip("`*_ \t")
    if not value:
        return False
    cleaned, had_line = _clean_path_token(value)
    if ".md" in cleaned and _path_matches_map(
            cleaned, mp, feat_suffix, skill_suffix, bare_base,
            had_line=had_line, allow_bare_readme=True):
        return True
    return _aliases_full_hit(value, alias_set) or _short_alias_hit(value, alias_set)


def _explicit_subject_state(whole, mp, feat_suffix, skill_suffix, bare_base, alias_set):
    link = re.match(r"^\[([^\]]*)\]\(([^)]+)\)", whole)
    if link:
        text, target = link.group(1), link.group(2)
        cleaned, had_line = _clean_path_token(target)
        target_hit = _path_matches_map(
            cleaned, mp, feat_suffix, skill_suffix, bare_base,
            had_line=had_line, allow_bare_readme=True)
        if target_hit or _link_text_hits(text, mp, feat_suffix, skill_suffix, bare_base, alias_set):
            return True
        rest = whole[link.end():]
        if cleaned.lower().endswith(".md") and re.match(r"^\s*[：:，,（(]", rest):
            return "skip"
    first = MD_LEAD_SUBJECT_RE.match(whole)
    if first:
        cleaned, had_line = _clean_path_token(first.group(1))
        hit = _path_matches_map(
            cleaned, mp, feat_suffix, skill_suffix, bare_base,
            had_line=had_line, allow_bare_readme=True)
        rest = whole[first.end():]
        if not hit and re.match(r"^\s*[：:,，]", rest):
            return "skip"
    return None


def _allow_bare_readme_here(whole, start, end):
    prefix = whole[:start].strip()
    prefix = re.sub(r"^[-*+•\s`*_<>()\[\]\"'“”「」（）]+", "", prefix).strip()
    context_ok = not prefix or any(prefix == v or prefix.endswith(v) for v in SKIP_WORDS)
    if not context_ok:
        return False
    return not re.match(r"^\s*(?:里写|里的|中)", whole[end:])


def map_is_skipped(map_path, skipped, *, aliases=None):
    mp = clean_rel_path(map_path)
    if not mp:
        return False
    bare_base = os.path.basename(mp)
    feat_suffix = _feature_suffix(mp)
    skill_suffix = _skill_suffix(mp)
    alias_set = {str(a).strip().strip("`*_ \t") for a in (aliases or []) if str(a).strip()}

    for raw in skipped or []:
        whole = strip_skip_item(str(raw or ""))
        if not whole:
            continue

        state = _explicit_subject_state(whole, mp, feat_suffix, skill_suffix, bare_base, alias_set)
        if state is True:
            return True
        if state == "skip":
            continue

        for _text, target in re.findall(r"\[([^\]]*)\]\(([^)]+)\)", whole):
            cleaned, had_line = _clean_path_token(target)
            if _path_matches_map(
                    cleaned, mp, feat_suffix, skill_suffix, bare_base,
                    had_line=had_line, allow_bare_readme=True):
                return True

        scan_whole = re.sub(r":(?!\d)", " ", whole)
        for tok in MD_TOKEN_RE.finditer(scan_whole):
            if ".md" not in tok.group(0):
                continue
            cleaned, had_line = _clean_path_token(tok.group(0))
            allow_bare = _allow_bare_readme_here(scan_whole, tok.start(), tok.end())
            if _path_matches_map(
                    cleaned, mp, feat_suffix, skill_suffix, bare_base,
                    had_line=had_line, allow_bare_readme=allow_bare):
                return True

        if mp in whole:
            return True

        if _aliases_full_hit(whole, alias_set):
            return True
        if _short_alias_hit(whole, alias_set):
            return True
    return False

def evidence_files(evdir):
    out = []
    if not os.path.isdir(evdir):
        return out
    for dp, ds, fns in os.walk(evdir):
        ds[:] = sorted(d for d in ds if d not in (".git", "__pycache__"))
        for fn in sorted(fns):
            if fn in ("verdict", "verdict.txt", "verdict.md", "load.txt", "must-real.txt"):
                continue
            p = os.path.join(dp, fn)
            try:
                if os.path.isfile(p) and os.path.getsize(p) > 0:
                    out.append(p)
            except OSError:
                pass
    return out


def assertion_token(text):
    return re.sub(r"[^0-9A-Za-z_]+", "_", (text or "").lower()).strip("_")


# 机械断言的实跑/通过记录：verdict 里的断言行、证据文件的正文行共用这一套（line_proves_pass），不再各写一套正则
_HAN = r"[\u4e00-\u9fff]"
# 英文词的边界：正向要整词（前后不贴英文字母和下划线，PAY_OK、NOT_VERIFIED、bypassed 里的 passed 都不算）；
# 否定/失败词只要求不贴英文字母（test_failed、is_error 照样要拦）
_WP = r"(?<![A-Za-z_])"
_WN = r"(?![A-Za-z_])"
_EW = r"(?<![A-Za-z])"
# 带工具/进程前缀的退出码正向记录（CHROME_EXIT=0 / CLI_EXIT=0 / APP_RC=0）放行；假/否定前缀（mocked_exit=0 等）仍拦
_BAD_EXIT_PFX = r"(?:" + "|".join((
    "not", "no", "none", "zero", "never", "fake", "faked", "mock", "mocked", "dummy",
    "stub", "stubbed", "skip", "skipped", "bypass", "bypassed", "ignore", "ignored",
    "disable", "disabled", "suppress", "suppressed", "omit", "omitted", "empty",
    "blank", "void", "hollow", "noop", "bogus", "phony", "sham", "unrun", "unexecuted",
    "untested", "unverified", "uncalled", "unvalidated", "undone",
)) + r")_"
_SAFE_EXIT_LEAD = (
    r"(?:(?<![A-Za-z_])|(?<![A-Za-z0-9_])(?!" + _BAD_EXIT_PFX + r")[A-Za-z0-9]+_)"
)
# 英文默认拒绝 un* 否定前缀：LINE_NEG_RE 与原始证据 _RAW_NEG_RE 复用同一模式串
_UN_NEG_PREFIX = (
    _WP + r"un(?!it(?:s|test(?:s)?)?\b|ix\b|icode\b|ique(?:ly|ness)?\b|if(?:y|ied|ies|ying|orm(?:ly)?)\b|ion(?:s)?\b|ivers(?:al|ally|e)\b"
    r"|til\b|der(?:lying|stand(?:s|ing)?|stood|score(?:s|d)?|line(?:d)?|neath)?\b|do(?:ing)?\b"
    r"|block(?:ed|s|ing)?\b|changed\b|modified\b|broken\b|damaged\b|harmed\b|corrupted\b|touched\b"
    r"|lock(?:ed|s|ing)?\b|pack(?:ed|s|ing)?\b|wrap(?:ped|s|ping)?\b|zip(?:ped|s|ping)?\b"
    r"|share(?:d|s|ing)?\b|set(?:s|ting)?\b|track(?:ed|s|ing)?\b|claim(?:ed|s|ing)?\b|pin(?:ned|s|ning)?\b|quote(?:d|s)?\b|escape(?:d|s)?\b"
    r"|install(?:ed|s|ing)?\b|mount(?:ed|s|ing)?\b|link(?:ed|s|ing)?\b|subscribe(?:d|s|ing)?\b"
    r"|register(?:ed|s|ing)?\b|bind(?:s|ing)?\b|bound\b|mask(?:ed|s|ing)?\b|stage(?:d|s|ing)?\b"
    r"|compress(?:ed|es|ing)?\b|archive(?:d|s|ing)?\b|fold(?:ed|s|ing)?\b|mute(?:d|s|ing)?\b|select(?:ed|s|ing)?\b"
    r"|buffer(?:ed)?\b|clamp(?:ed)?\b|marshal(?:ed|led|ing|ling)?\b|serialize(?:d|s|ing)?\b"
    r")[a-z]{2,}" + _WN
)
# 第 10 轮换层：闭合坏状态名词表、闭合双否定良性短语、英文坏词后置能力名词保护
_CN_BAD_NOUN = (
    r"(?:卡点|卡顿|卡死|卡住|白屏|黑屏|花屏|闪屏|闪退|崩溃|死锁|死循环|假死|超时"
    r"|异常|出异常|问题|出问题|故障|出故障|差错|失误|瑕疵|毛刺|破损|损坏|残缺"
    r"|报错|错误|出错|有误|失败|告警|警告"
    r"|阻塞|阻断|遗漏|漏项|缺漏|缺失|退化|劣化|回归"
    r"|死链|断链|坏链|孤儿|残留|脏数据|冲突|泄露|泄漏|溢出|越界"
    r"|乱码|截断|遮挡|重叠|错位|变形|抖动|闪烁|掉线"
    r"|丢失|丢包|丢数据|误报|误拦|误判|误伤|误杀"
    r"|副作用|污染|噪音|噪声|缺陷|漏洞|风险|隐患|违例|违规|票?否决|一票否决"
    r"|伪造|作假)"
)
_CN_DOUBLE_NEG_PHRASE = (
    r"(?:(?:无任何|没有任何|没有|没|无|零|未见|未发现|未出现|未发生|未|不会|不再|并未|绝不|从不|不|毫无)" + _CN_BAD_NOUN
    + r"|无误|无损|不错|不慢|不会错|不崩)(?![\u4e00-\u9fff])"
)
_EN_CAP_AFTER_ERR = (
    r"(?:handling|handler|handlers|message|messages|msg|prompt|prompts|toast|alert|alerts|"
    r"fallback|recovery|retry|retries|check|checks|checking|validation|protection|interception|"
    r"guard|boundary|code|codes|page|pages|state|states|branch|path|paths|case|cases|test|tests)"
)
# 第二阶段：默认拒绝任意剩余中英文否定词素与通用零执行/零结果计数（第一阶段已剥掉闭合良性短语）
LINE_NEG_RE = re.compile("|".join([
    # 1. 中文默认拒绝否定词素：第一阶段剥离闭合良性双否定后，任何残留否定/缺失/待定字一律判 fail
    r"[不没未无非欠缺漏忘丢待否零勿毋甭]",
    # 2. 不含上述 16 字的显式失败/未跑/空跑/劣质/假实现/比较级未达标词
    (r"跳过|略过|忽略|取消|中止|中断|搁置|推迟|延后|暂缓|暂略|尚需|还需|仍需|亟需|计划"
     r"|失败|失效|失去|失灵|报错|错误|出错|有错|有误|失误|错了|写错|算错|判错|搞错|弄错|配错|选错|走错|错位|错乱|差错"
     r"|异常|故障|残缺|损坏|受损|有缺陷|有漏洞|有问题|出问题|还有问题|存在问题|仍有问题|出\s*bug|有\s*bug"
     r"|崩溃|崩了|坏了|挂了|炸了|废了|瘫痪|作废|报废|卡死|卡住|卡顿|死循环|死锁|假死|白屏|黑屏|花屏|闪退|超时|乱码|受阻|被阻塞"
     r"|难以|难说|成疑|存疑|可疑|徒劳|走过场|形同虚设|落空|泡汤|告吹|白搭|白费|白跑|空转|空跑|空测|空测试|空套件|空用例|空集|空结果|空白"
     r"|(?:测试|用例|单测|套件|结果|输出|断言|证据|列表)(?:都|均|全)?为空"
     r"|走样|跑偏|翻车|禁用"
     r"|假的|假实现|假数据|假通过|假跑|伪造|伪实现|空壳|桩代码|仅占位"
     r"|仅部分|部分生效|部分通过|半成品"
     r"|(?:低|弱|劣|差|少)于(?:预期|要求|标准|阈值|基线|目标|及格线)"
     r"|差一点|还差|差远|很差|太差|极差|较差|差劲"),
    # 3. 英文默认拒绝否定词素、空/零执行/假通过状态词与准否定/延期执行短语（整词 _WP/_WN 保护蛇形用例名）
    _WP + r"(?:not|no|never|none|nothing|neither|nor|without|zero|nil|naught|nought|zilch|nada"
    r"|(?:did|does|is|was|are|were|can|won|has|have|had|could|would|should|must)n['\u2019]t|cannot"
    r"|yet\s+to|(?:remains|still)\s+to\s+be|to\s+be\s+(?:run|ran|executed|tested|verified|checked|done|completed|implemented|built|validated)"
    r"|awaiting\s+(?:run|execution|test(?:s|ing)?|verification|check(?:s|ing)?|completion)"
    r"|short\s+of|far\s+from|devoid\s+of|instead\s+of"
    r"|below\s+(?:expectation|requirement|standard|threshold|target)s?"
    r"|empty|blank|void|hollow|dummy|mocked|faked|bypassed|stubbed|ignored|disabled|suppressed|skipped|omitted"
    r"|unable|incapable|impossible|hardly|scarcely|barely|seldom|noop|vacuous|bogus|phony|sham|futile|useless|worthless|pointless|meaningless|fruitless)" + _WN,
    r"(?<![A-Za-z0-9_])(?:not|no|none|zero|never)_(?!color\b|open\b|cache\b|fix\b|pager\b|tty\b|wrap\b)[A-Za-z0-9_]+",
    _EW + r"non-(?!zero\b|empty\b|blank\b|null\b|blocking\b|interactive\b|tty\b)[A-Za-z]+",
    # 3b. 英文默认拒绝 un* 否定前缀（整词 _WP/_WN 保护蛇形用例名；闭合白名单仅放行非否定英文词，绝不放行 unrun/unexecuted/undone/untested 等）
    _UN_NEG_PREFIX,
    # 4. 英文显式失败/错误/未完成状态词（不碰 bad/dead/invalid 与 unblocked）
    _EW + r"(?:FAIL(?:ED|URES?|ING|S)?|ERRORS?|ERR|SKIP(?:PED|PING|S)?|TIMEOUT|TIMED\s+OUT"
    r"|PENDING|DEFERRED|POSTPONED|CANCELL?ED|ABORT(?:ED)?|CRASH(?:ED|ES)?|PANIC(?:KED)?|HUNG|STUCK|FROZEN"
    r"|ABSENT|MISSING|MISSED|OMITTED|OMIT|LACKS?|LACKING|LACKED|GONE|LOST|BROKEN|WRONG|MISMATCH(?:ED|ES)?|CORRUPT(?:ED)?"
    r"|FAKE|STUB|PLACEHOLDER|PARTIAL(?:LY)?|SUBSTANDARD|UNDERPERFORM(?:ED|ING|S)?"
    r"|INCOMPLETE|INEFFECTIVE|INCONCLUSIVE|INACTIVE|INOPERATIVE|INSUFFICIENT|INADEQUATE|DEFECTIVE"
    r"|NOT_VERIFIED|BLOCKED|REJECTED|DENIED|REFUSED"
    r"|TODO|FIXME|WIP|TBD)(?![A-Za-z])",
    # 5. 非 0 退出码与显式 false 键值
    _EW + r"rc\s*[=:：]?\s*[\"']?[1-9]\d*",
    _EW + r"exit(?:\s+|\s*[:=：]\s*)[\"']?[1-9]\d*",
    r"退出\s*[\"']?[1-9]\d*",
    _EW + r"(?:exit|return)[_ ]?code[\"']?\s*(?:[:=]\s*|\s+)[\"']?[1-9]\d*",
    _WP + r"[\"']?(?:ok|passed|success|ran|run|executed|verified)[\"']?\s*[:=]\s*[\"']?false" + _WN,
]), re.IGNORECASE)
# 正向只认两种：机器记录（退出码 0、ok/passed/success 为 true、整词的 PASS/OK/VERIFIED），
# 或前后都不贴汉字的中文状态词（：过、过。、：通过、全过、已实跑）——测试过程、经过、完成情况、通过邮件 这种嵌在词里的不算；
# 核验通过/验证通过/检查通过 是 gate.py verify / freeze.py 的标准输出（视觉证据核验通过：…、设计冻结核验通过：…）
LINE_POS_RE = re.compile("|".join([
    r"退出\s*0(?!\d)", _SAFE_EXIT_LEAD + r"rc\s*[=:：]?\s*0(?!\d)", _SAFE_EXIT_LEAD + r"exit(?:\s+|\s*[:=：]\s*)0(?!\d)",
    _SAFE_EXIT_LEAD + r"(?:exit|return)[_ ]?code[\"']?\s*[:=]\s*[\"']?0(?!\d)",
    _WP + r"[\"']?(?:ok|passed|success)[\"']?\s*[:=]\s*[\"']?true" + _WN,
    _WP + r"(?:PASS(?:ED)?|OK|SUCCESS(?:FUL)?|VERIFIED)" + _WN,
    r"(?:核验通过|验证通过|检查通过)(?!%s)" % _HAN,
    r"(?<!%s)(?:过|全过|已过|都过|均过|通过|已通过|全部通过|已跑|已实跑|实跑|完成|已完成|成功|跑通)(?:了)?(?!%s)" % (_HAN, _HAN),
]), re.IGNORECASE)
# 第一阶段：闭合正向双否定/零错/技术良性短语替换（中文替中性汉字「良」防粘连，英文/技术标志替单空格）
LINE_BENIGN_SUBS = [
    # 1. JSON/键值空错误/空告警字段
    (re.compile(r"[\"']?(?:error|err|errors|failure|failures|warning|warnings|missing_peers|goals_missing|missing)[\"']?\s*[:=]\s*(?:(?:null|none|false)(?![A-Za-z0-9_])|\"\"|''|\{\}|\[\]|0+(?:\.0+)?(?![\d.]))", re.IGNORECASE), " "),
    # 2. 良性技术 CLI 选项、HTTP 头、路径、环境配置词与正向 non-* 复合词
    (re.compile(r"(?:^|(?<=\s))--no-(?:open|color|colour|cache|pager|fix|browser|tty|ansi|banner|header|input|interactive|progress|daemon|wrap|sandbox|first-run|zygote|default-browser-check|gpu-sandbox|shm-usage|buffer|keepalive|cov|summary)(?![A-Za-z0-9_-])", re.IGNORECASE), " "),
    (re.compile(r"(?<![A-Za-z0-9_-])no-(?:cache|store|transform|referrer|wrap)(?![A-Za-z0-9_-])", re.IGNORECASE), " "),
    (re.compile(r"(?<![A-Za-z0-9_-])non-(?:zero|empty|blank|null|blocking|interactive|tty)(?![A-Za-z0-9_-])", re.IGNORECASE), " "),
    (re.compile(r"(?:(?<=/)(?:not-found|no-cache)(?=[/.\s,;:)\]}]|$)|(?<![A-Za-z0-9_-])not-found(?=(?:\.[A-Za-z0-9]+|\s*(?:页|页面|路由|组件|分支|场景|用例|状态))))", re.IGNORECASE), " "),
    (re.compile(r"(?<![A-Za-z0-9_])(?:FAC_UI=(?:no|off|false|0)|NO_COLOR(?:=[01A-Za-z]+)?)(?![A-Za-z0-9_])", re.IGNORECASE), " "),
    # 3. 英文零错误率、零坏状态计数与无错误短语（防 0/0%/no/without error handling 复合能力名词被误剥）
    (re.compile(r"(?<![A-Za-z_])(?:error|failure|crash|drop|loss|fail|defect|bug|miss|skip)\s+rate\s*(?:(?:is|of)\s+|[:=]\s*)?0+(?:\.0+)?(?:\s*(?:%|(?:percent|pct)(?![A-Za-z_])))?(?![0-9A-Za-z_.])", re.IGNORECASE), " "),
    (re.compile(r"(?<![0-9A-Za-z_.:])0+(?:\.0+)?\s*(?:%|(?:percent|pct)(?![A-Za-z_]))\s*(?:(?:error|failure|crash|drop|loss|fail|defect|bug|miss|skip)\s+rate|(?:failed|errored|skipped|ignored|blocked|failures?|errors?|warnings?|issues?|blockers?|regressions?|crashes?|bugs?|defects?|leaks?|conflicts?|timeouts?|exceptions?|panics?)(?!\s+" + _EN_CAP_AFTER_ERR + r"\b))(?![A-Za-z_])", re.IGNORECASE), " "),
    (re.compile(r"(?<![0-9A-Za-z_.:])(?:0+(?:\.0+)?|zero)\s*(?:(?:tests?|cases?)\s+)?(?:failed|errored|skipped|ignored|blocked|failures?|errors?|warnings?|issues?|blockers?|regressions?|crashes?|bugs?|defects?|leaks?|conflicts?|timeouts?|exceptions?|panics?)(?!\s+" + _EN_CAP_AFTER_ERR + r"\b)(?![A-Za-z_])", re.IGNORECASE), " "),
    (re.compile(r"(?<![A-Za-z_])(?:no|without)\s+(?:failed\s+tests?|failures|errors|warnings|issues|blockers|regressions|crashes|bugs|defects|leaks|conflicts|timeouts|exceptions|panics)(?![A-Za-z_])", re.IGNORECASE), " "),
    (re.compile(r"(?<![A-Za-z_])(?:no|without)\s+(?:any\s+)?(?:error|failure|warning|issue|blocker|regression|crash|bug|defect|leak|conflict|timeout|exception)(?:\s+(?:occurred|found|detected|reported|seen|observed|logged|thrown|raised))?(?=$|[ \t]*[,.;:()\[\]{}!，。；：、（）/—\-]|(?=[ \t]+(?:rc\b|exit\b|in\b|on\b|at\b|after\b|during\b|and\b|with\b)))", re.IGNORECASE), " "),
    # 3b. 显式耗时/延迟 0 秒/0 毫秒（不放行 0 tests / 0 passed）
    (re.compile(r"(?:(?:用时|耗时|时间)\s*[:=：]?\s*0+(?:\.0+)?\s*(?:毫秒|秒|ms|s(?![A-Za-z_]))|(?<![A-Za-z_])(?:elapsed|took|duration|latency|delay)\s*[:=]?\s*0+(?:\.0+)?\s*(?:ms|s|secs?|seconds?)(?![A-Za-z_]))", re.IGNORECASE), " "),
    # 4. 死循环检查/核验/验证通过：只剥前缀「死循环」，保留「检查通过」正向信号
    (re.compile(r"死循环(?=(?:检查|核验|验证)通过)"), "良"),
    # 5. 中文零缺陷率与零需改/零孤儿/零违规计数（出错率 0 / 必须改 0 项 / 孤儿 0 个）
    (re.compile(r"(?:出错|报错|错误|失败|异常|故障|崩溃|闪退|白屏|卡死|卡顿|超时|丢包|丢失|误报|误拦|误判|冲突|泄露|泄漏)率\s*(?:为\s*|[=:：]\s*)?0+(?:\.0+)?%?(?![\d.])"), "良"),
    (re.compile(r"(?:必须改|需改|待改|孤儿|违规|违例|越界|阻断|卡点|报错|错误|失败|告警|警告)\s*[:=：]?\s*0+(?:\.0+)?\s*(?:项|处|个|条|件|例|份)?(?![0-9A-Za-z_.\u4e00-\u9fff%])"), "良"),
    # 6. 中文数值 0/0.0 + 缺陷名词（0 报错 / 0.0 错误 / 0 失败 / 0 卡点 / 0 异常）
    (re.compile(r"(?<![0-9A-Za-z_.:])0+(?:\.0+)?\s*(?:个|条|处|项|次|份|例|票)?\s*" + _CN_BAD_NOUN + r"(?![\u4e00-\u9fff])"), "良"),
    # 7. 中文闭合正向双否定短语
    (re.compile(_CN_DOUBLE_NEG_PHRASE), "良"),
    # 8. 中文闭合技术与不变量修饰词
    (re.compile(
        r"(?:无界面|无状态|无头|无障碍|无钥匙|无\s*ESC(?:\s*色码|\s*乱码)?|无\s*U\+FFFD"
        r"|无需(?:登录|鉴权|认证|授权|配置|重启|手动|人工|额外|联网|网络|密钥|账号|账户|依赖|安装)"
        r"|非空|非阻塞|非\s*TTY|缺省(?:值|配置|参数|模式|档位|行为)"
        r"|非常(?:清楚|清晰|顺手|流畅|稳定|准确|完整|友好|合理|正常|快|好)"
        r"|不碰(?:真服务|真机|生产|线上|外网|真\s*HOME)"
        r"|不依赖(?:外网|远程|联网|真服务|在远程写台账)"
        r"|互不影响|不影响(?:主流程|主路径|既有|现有|其他|其它|别的|正常|使用|功能|性能|结果|退出码)"
        r"|(?:保持|结果|状态|顺序|配置|契约|解析|行为|输出|行数|字段)不变(?![\u4e00-\u9fff])"
        r"|(?:(?:空态?|加载态?|正常态?)\s*[/／、]\s*)+(?:出错态?|错态)(?:\s*[/／、]\s*(?:加载态?|正常态?|边界态?|窄屏))+态?)"
    ), "良"),
]
LINE_BENIGN_RES = [pat for pat, _ in LINE_BENIGN_SUBS]
# Issue #269：负向用例功能描述短语（失败不兜底/失败保草稿/失败回退/失败提示/失败报错/失败拦截/失败处理/失败告警…）
# 换层收口：严格结构白名单。仅当整行括号前已有明确正向通过结论（过/通过/全过/PASS/OK/VERIFIED），
# 且括号内按分隔符拆出的每个子项都严格匹配结构白名单、整段不含任何否定/失败残词时，才允许剥离括号段里的负向能力名词；
# 任何子项多出 1 个白名单外的词（未能生效/没有生效/不生效/错误/异常/无效/缺失…），整段括号一字不剥，交否定检测拦截；
# 能力名词前的领域名词前缀只认闭合中文领域名词白名单（零通配符、零英文前缀），不再用黑名单打地鼠。
_UX269_DOMAIN_NOUN = (
    r"(?:选址|提交|网络|接口|表单|审批|开关|登录|注册|鉴权|认证|权限|账户|账号|请求|调用|连接|通信|"
    r"拉取|推送|同步|轮询|回调|上传|下载|导入|导出|加载|保存|写入|读取|解析|渲染|页面|弹窗|按钮|"
    r"列表|输入|字段|参数|配置|文件|目录|数据库|缓存|队列|任务|进程|脚本|命令|订单|支付|账单|结算|"
    r"库存|服务|节点|客户端|服务端|前端|后端|远端|远程|本地|本机|沙箱|构建|部署|发布|安装|启动|"
    r"重启|合并|派工|调度)"
)
_UX269_CAP_NON_ERR = (
    r"(?:失败(?:不兜底(?:本机)?|保草稿|回退|回滚|重试|兜底|降级|恢复|保护|提示|拦截|处理|告警)"
    r"|报错(?:提示|拦截|兜底|处理|校验)"
    r"|错误(?:处理|提示|恢复|兜底|拦截|校验))"
)
_UX269_CAP_SUFFIX = r"(?:校验|验证|测试|单测|实测|实拍|用例|路径|分支|逻辑|保护|机制|场景|功能|能力|流程)"
_UX269_ITEM_LEAD = r"(?:(?:含|覆盖|包括|涵盖|实测|已测|已验|验证|测试|测)[ \t]*)?"
UX269_NEG_DESC_RE = re.compile(_UX269_CAP_NON_ERR + r"|失败报错")
PAREN_GROUP_RE = re.compile(r"（[^（）]*）|\([^()]*\)")
PAREN_POS_BEFORE_RE = re.compile(
    r"(?<![\u4e00-\u9fff])(?:全过|过|通过)(?:了)?(?![\u4e00-\u9fff])"
    r"|(?:核验通过|验证通过|检查通过|实跑通过)(?![\u4e00-\u9fff])"
    r"|" + _WP + r"(?:PASS(?:ED)?|OK|SUCCESS(?:FUL)?|VERIFIED)" + _WN,
    re.IGNORECASE)
PAREN_POS_ADJ_RE = re.compile(r"(?:" + PAREN_POS_BEFORE_RE.pattern + r")[ \t]*$")
CONTRAST_TAIL_RE = re.compile(r"^[ \t]*[，,；;]?[ \t]*(?:但|却|然而|可惜)")
UX269_ITEM_SPLIT_RE = re.compile(r"[、，,；;/与和]")
UX269_ITEM_WHITELIST_RE = re.compile(
    _UX269_ITEM_LEAD + r"(?:" + _UX269_DOMAIN_NOUN + r"){0,2}" + _UX269_CAP_NON_ERR + _UX269_CAP_SUFFIX + r"?"
    + r"|" + _UX269_ITEM_LEAD + r"失败报错" + _UX269_CAP_SUFFIX + r"?"
    + r"|" + _UX269_ITEM_LEAD + r"(?:" + _UX269_DOMAIN_NOUN + r"){1,2}失败报错" + _UX269_CAP_SUFFIX
)
PAREN_REAL_FAIL_RE = re.compile(
    r"不(?!兜底)|[缺少无没未非忘漏丢错坏否零]|跳过|忽略|取消|无效|失效|异常|崩溃|超时"
    r"|失败$|报错$|错误$|不过|不通过|fail|error|rc=|exit",
    re.IGNORECASE)
UX269_EN_NEG_RE = re.compile(
    r"(?<![A-Za-z])(?:no|not|lack|miss(?:ing)?|without|skip(?:ped)?|fail(?:ed|ure)?|err(?:or)?s?)(?![A-Za-z])",
    re.IGNORECASE)
ZERO_WIDTH_RE = re.compile(r"[\u200b-\u200f\u202a-\u202e\u2060-\u2064\ufeff]")
_UNPAREN_ANCHOR_RE = re.compile(
    r"(?<![\u4e00-\u9fff])(?:全过|过|通过)(?:了)?(?![\u4e00-\u9fff])"
    r"|(?:核验通过|验证通过|检查通过|实跑通过)(?![\u4e00-\u9fff])"
    r"|退出\s*0(?!\d)"
    r"|" + _WP + r"rc\s*[=:：]?\s*0(?!\d)"
    r"|" + _WP + r"(?:PASS(?:ED)?|OK|SUCCESS(?:FUL)?|VERIFIED)" + _WN,
    re.IGNORECASE)
_UNPAREN_PREFIX_RE = re.compile(
    r"^[ \t]*[+＋，,；;、：:][ \t]*(?:(?:含|覆盖|包括|涵盖)[ \t]*)?"
    r"(?:" + _UX269_DOMAIN_NOUN + r"){0,2}$"
)
_UNPAREN_POS_PRED_RE = re.compile(
    r"(?:功能|逻辑|机制|路径|分支|流程|用例|场景)?"
    r"(?:(?:单测|测试|实测|实跑|验证|核验|检查|校验|截图|录屏)?"
    r"(?:(?:很|较|均|都|已)[ \t]*)?"
    r"(?:已实拍|已截图|已留证|已验证|已核验|已实测|已实跑|已通过|已覆盖|实拍|截图留证|留证|通过|全过|均过|生效|正常"
    r"|清楚|清晰|准确|完整|顺手|友好|到位|合规|符合预期|符合要求|无误|无异常|无问题|没问题|已就绪|可用|有效))"
)
_UNPAREN_CAP_RE = re.compile(_UX269_CAP_NON_ERR)


def _parens_clean_flat(line):
    """整行括号成对闭合、全半角不混配、最大嵌套深度 ≤ 1；不合规整行不做括号剥离（封死嵌套/混配绕过）。"""
    stack = []
    for ch in line:
        if ch in "（(":
            if stack and stack[-1] != ch:
                return False
            stack.append(ch)
            if len(stack) > 1:
                return False
        elif ch in "）)":
            if not stack:
                return False
            open_ch = stack.pop()
            if (open_ch == "（") != (ch == "）"):
                return False
    return not stack


def _paren_all_whitelisted(content):
    """括号内每个子项都必须严格匹配结构白名单，且剔掉白名单能力短语后的残词不含否定/缺失/遗漏字或英文否定词；空段不算。"""
    raw_items = [x.strip(" \t") for x in UX269_ITEM_SPLIT_RE.split(content)]
    if not raw_items or any(not x for x in raw_items):
        return False
    if not all(UX269_ITEM_WHITELIST_RE.fullmatch(item) for item in raw_items):
        return False
    residue = UX269_NEG_DESC_RE.sub("", content)
    if PAREN_REAL_FAIL_RE.search(residue) or UX269_EN_NEG_RE.search(residue):
        return False
    return True


# 返工第 5 轮 F1：括号剥离后的尾部只允许为空/纯收尾标点，或分隔符 + 明确正向收尾短语的闭合组合；
# 返工第 6 轮 F1：括号外并列正态子句剥离后的残余尾部也复用同一闭合正向白名单；
# 其余任何尾部（通过不了/没上线/待确认/仅部分生效/但…）一律拒剥，让失败词留下交否定检测拦截。
PAREN_POS_TAIL_ITEM = (
    r"(?:退出\s*0(?!\d)"
    + r"|" + _WP + r"rc\s*[=:：]?\s*0(?!\d)"
    + r"|" + _WP + r"exit(?:\s+|\s*[:=：]\s*)0(?!\d)"
    + r"|" + _WP + r"(?:PASS(?:ED)?|OK|SUCCESS(?:FUL)?|VERIFIED)" + _WN
    + r"|(?:单测|测试|实测|实跑|验证|核验|检查)?(?:过|通过|全过|均过|已实拍|已截图|已留证|已验证|已核验|已通过|截图留证|主流程走完)"
    + r"|(?<![\d.])0\s*(?:个|条|处|项|次)?\s*" + _CN_BAD_NOUN + r"(?![\u4e00-\u9fff])"
    + r"|" + _CN_DOUBLE_NEG_PHRASE
    + r")"
)
PAREN_POS_TAIL_RE = re.compile(
    r"^[ \t。；;!！]*$"
    + r"|^[ \t，,。；;+＋:：]+" + PAREN_POS_TAIL_ITEM
    + r"(?:[ \t，,。；;+＋:：]+" + PAREN_POS_TAIL_ITEM + r")*[ \t。；;!！]*$"
)


def _strip_issue269_paren_desc(line):
    """仅在明确正向结论紧贴的括号说明段里剥掉 Issue #269 负向用例功能描述短语；
    整行括号必须平铺闭合，从首个紧贴正向结论的括号起后续每对括号只许用分隔符隔开且全部通过结构白名单，
    右括号后残余文本只允许为空/纯收尾标点，或分隔符后接明确正向收尾短语（闭合正向白名单）；
    其余任何尾部文本一律拒剥，让括号内的失败词留下交否定检测拦截；任一条件不满足整行一字不剥。"""
    if not _parens_clean_flat(line):
        return line
    matches = list(PAREN_GROUP_RE.finditer(line))
    if not matches:
        return line
    first = None
    for i, m in enumerate(matches):
        if PAREN_POS_ADJ_RE.search(line[:m.start()]):
            first = i
            break
    if first is None:
        return line
    prev_end = matches[first].end()
    for j in range(first, len(matches)):
        m = matches[j]
        if j > first:
            gap = line[prev_end:m.start()]
            if not re.fullmatch(r"[ \t、，,；;]*", gap):
                return line
        if not _paren_all_whitelisted(m.group(0)[1:-1]):
            return line
        prev_end = m.end()
    tail = line[prev_end:]
    if not PAREN_POS_TAIL_RE.fullmatch(tail):
        return line
    out = line[:matches[first].start()]
    for j in range(first, len(matches)):
        m = matches[j]
        if j > first:
            out += line[matches[j - 1].end():m.start()]
        content = m.group(0)
        out += content[0] + UX269_NEG_DESC_RE.sub("", content[1:-1]) + content[-1]
    out += line[matches[-1].end():]
    return out


def _unparen_tail_ok(tail):
    if CONTRAST_TAIL_RE.match(tail):
        return False
    if tail == "":
        return True
    if re.match(r"^[ \t]*[。；;，,、+＋]", tail):
        return True
    return bool(re.match(r"^[ \t]+(?:退出\s*0(?!\d)|rc\s*[=:：]?\s*0(?!\d)|exit\s*0(?!\d))", tail))


def _strip_unparen_benign_cap(line):
    """#238 并列正态子句：明确正向结论 + 分隔符 + 可选引导词/领域名词 + 能力短语 + 必须紧跟的闭合正态核验谓词，
    循环内允许相邻并列正态子句连续链式匹配；循环结束后最后一个命中子句之后的整段残余尾部必须匹配
    PAREN_POS_TAIL_RE（闭合正向白名单），否则整行一字不剥，交否定检测拦截。"""
    anchors = [m.end() for m in _UNPAREN_ANCHOR_RE.finditer(line)]
    prev_clause_end = None
    strip_spans = []
    last_consumed = -1
    for m in _UNPAREN_CAP_RE.finditer(line):
        start, end = m.start(), m.end()
        if start < last_consumed:
            continue
        anchor_ok = False
        for a in anchors + ([prev_clause_end] if prev_clause_end is not None else []):
            if a is None or a > start:
                continue
            if _UNPAREN_PREFIX_RE.match(line[a:start]):
                anchor_ok = True
                break
        if not anchor_ok:
            continue
        pm = _UNPAREN_POS_PRED_RE.match(line, end)
        if not pm:
            continue
        if not _unparen_tail_ok(line[pm.end():]):
            continue
        strip_spans.append((start, end))
        prev_clause_end = pm.end()
        last_consumed = pm.end()
    if not strip_spans:
        return line
    tail = line[prev_clause_end:]
    if not PAREN_POS_TAIL_RE.fullmatch(tail):
        return line
    out = []
    pos = 0
    for a, b in strip_spans:
        out.append(line[pos:a])
        pos = b
    out.append(line[pos:])
    return "".join(out)


_LEADING_BENIGN_CAP_RE = re.compile(
    r"^[ \t]*(?:" + _UX269_DOMAIN_NOUN + r"){0,2}" + _UX269_CAP_NON_ERR
)
_LEADING_COLON_RE = re.compile(r"^[ \t]*[：:]")
_LEADING_TESTED_RE = re.compile(r"^[ \t]*已测")


def _strip_leading_benign_cap(line):
    """只剥行首闭合安全能力短语：能力短语 + 冒号正态，或能力短语 + 已测 + 闭合正向尾部；
    尾部必须严格全匹配 PAREN_POS_TAIL_RE，否则一字不剥，交否定检测拦截。"""
    m = _LEADING_BENIGN_CAP_RE.match(line)
    if not m:
        return line
    rest = line[m.end():]
    if _LEADING_COLON_RE.match(rest):
        return rest if PAREN_POS_TAIL_RE.fullmatch(rest) else line
    t = _LEADING_TESTED_RE.match(rest)
    if t:
        tail = rest[t.end():]
        return tail if PAREN_POS_TAIL_RE.fullmatch(tail) else line
    return line


def _clean_line_for_verdict(line):
    """line_proves_pass 的待判副本：先剥终端颜色转义与 BOM，再按 Issue #269 规则剥括号/并列正态子句里的负向用例功能描述短语，
    再剥行首闭合安全能力短语，然后去掉零宽字符（在未去零宽的原文上先做剥离，使（\u200b失败提示）拒剥），最后剔掉明确无错/非结论片段，避免把合法通过日志误判为失败。"""
    line = ANSI_RE.sub("", line).lstrip("\ufeff")
    line = _strip_issue269_paren_desc(line)
    line = _strip_unparen_benign_cap(line)
    line = _strip_leading_benign_cap(line)
    line = ZERO_WIDTH_RE.sub("", line)
    for pat, repl in LINE_BENIGN_SUBS:
        line = pat.sub(repl, line)
    return line


# 终端颜色/光标转义：ESC [ 参数(数字;) 中间字节 终结字节；ESC 用 chr(27) 拼，不在源码里写转义序列
ANSI_RE = re.compile(chr(27) + r"\[[0-9;?]*[ -/]*[@-~]")
_NUM_ZERO = r"(?<![0-9A-Za-z_.:])(?:0+(?:\.0+)?|\.0+)(?![0-9A-Za-z_.:])"
_ZERO_PCT_RE = re.compile(
    r"(?<![0-9A-Za-z_.:])(?:0+(?:\.0+)?|\.0+)\s*(?:%|(?:percent|pct)(?![A-Za-z_]))",
    re.IGNORECASE,
)
_ZERO_FRAC_RE = re.compile(
    _NUM_ZERO + r"\s*(?:/\s*(?:0+(?:\.0+)?|[1-9]\d*(?:\.\d+)?)(?![0-9A-Za-z_])|(?:out\s+)?of\s+(?:[1-9]\d*(?:\.\d+)?(?![0-9A-Za-z_])|[A-Za-z]+(?![A-Za-z_])))",
    re.IGNORECASE,
)
_NUM_ZERO_RE = re.compile(_NUM_ZERO)
_EXIT_ZERO_BEFORE_RE = re.compile(
    r"(?:" + _SAFE_EXIT_LEAD + r"rc\s*[=:：]?\s*"
    r"|" + _SAFE_EXIT_LEAD + r"exit(?:\(\s*|[\s:=：]+)"
    r"|(?:退出码|返回码|状态码|退出|退)\s*[=:：]?\s*"
    r"|" + _SAFE_EXIT_LEAD + r"(?:exit|return|status)[_ ]?code[\"']?\s*(?:[:=：]\s*|\s+)"
    r"|(?<![A-Za-z_])(?:status|code|check)\s*=\s*"
    r"|体检\s*[：:]\s*"
    r"|[\"']?(?:rc|steal|added|modified|removed|deleted|filesNeedingReindex|pending|orphans?|untracked|retries|offset|index|page|depth|diff|delta|violations?)[\"']?\s*[:=：]\s*"
    r")[\"']?\s*$",
    re.IGNORECASE,
)


def _zero_pass_count(line):
    if _ZERO_PCT_RE.search(line) or _ZERO_FRAC_RE.search(line):
        return True
    for m in _NUM_ZERO_RE.finditer(line):
        if "." in m.group(0) or not _EXIT_ZERO_BEFORE_RE.search(line[:m.start()]):
            return True
    return False


def _classify_line_for_verdict(line):
    """单行三态：fail（明确否定/失败/零通过）、pass（真跑过且过了）、neutral（其余）。
    verdict 断言行、证据文件正文行与多行 fail-closed 结算共用这一套判法。"""
    cleaned = _clean_line_for_verdict(line)
    if _zero_pass_count(cleaned) or LINE_NEG_RE.search(cleaned):
        return "fail"
    if LINE_POS_RE.search(cleaned):
        return "pass"
    return "neutral"


def line_is_explicit_fail(line):
    return _classify_line_for_verdict(line) == "fail"


def line_proves_pass(line):
    """一行算不算「这条断言真跑过、且过了」的记录。verdict 里的断言行和证据文件的正文行都只走这一个判法。
    两阶段：先剥 ANSI/BOM、#269 括号与 #238 并列正态子句，再按 LINE_BENIGN_SUBS 闭合替换良性双否定/零错/技术短语
    （中文替中性汉字「良」防粘连，英文/技术标志替单空格）；随后默认拒绝任意剩余中英文否定词素
    （[不没未无非欠缺漏忘丢待否零勿毋甭] 与独立英文否定词）、显式失败/未执行状态词、非 0 退出码与通用数值 0/0% 零执行/零结果计数
    （退出码 0 紧跟 rc=/exit/退出 前导豁免）；最后才认正向。
    正向只认机器记录（rc=0、exit 0/EXIT:0/exit=0、退出 0、"ok": true、整词的 PASS/VERIFIED），
    或前后都不贴汉字的中文状态词（cli_exec：过，退出 0 的「过」前面是冒号、后面是逗号；视觉证据核验通过：…）。
    状态词嵌在词里的不算：测试过程、经过、四维全过、测试通过。、完成情况、通过邮件、计划实跑。"""
    return _classify_line_for_verdict(line) == "pass"


# 原始证据文件正文的分层分类器：断言头声明行转严格默认拒绝 _classify_line_for_verdict；
# 其余原始日志先剥良性 CSS/HTML/JSON 噪声，再只拦显式失败/未执行/零执行计数，最后认机器正向凭据。
_NON_EXEC_NOTE_RE = re.compile(r"^[ \t]*(?:这)?不是(?:执行|实跑|测试)记录[ \t。！!]*$")
_CHROMIUM_BENIGN_DBUS_RE = re.compile(
    r"^\s*\[\d+:\d+:\d{4}/\d{6}\.\d+:ERROR:dbus/(?:bus|object_proxy)\.cc:\d+\]\s+"
    r"Failed to (?:connect to the bus:|call method:\s*org\.freedesktop\.(?:DBus|UPower|login1|portal)\b)",
    re.IGNORECASE,
)
_ASSERTION_CLAIM_HEAD_RE = re.compile(
    r"^\s*(?:[-*+•]\s*)?(?:ui_hard|e2e_flow|cli_exec|restart_persist)(?![A-Za-z0-9_-])(?:\s*[:：]|\s+|$)",
    re.IGNORECASE,
)
_RAW_CSS_VAL = (
    r"(?:#[0-9A-Fa-f]{3,8}|rgba?\([^)\n]*\)|hsla?\([^)\n]*\)|var\([^)\n]*\)|(?:calc|min|max|clamp)\([^)\n]*\)"
    r"|-?(?:\d+(?:\.\d+)?|\.\d+)(?:px|rem|em|%|vh|vw|vmin|vmax|ms|s|deg|fr)?"
    r"|\"[^\"\n]*\"|'[^'\n]*'"
    r"|(?:none|auto|inherit|initial|unset|revert|solid|dashed|dotted|double|bold|normal|italic|oblique"
    r"|transparent|currentcolor|block|inline|inline-block|flex|inline-flex|grid|inline-grid|hidden|visible"
    r"|scroll|clip|absolute|relative|fixed|sticky|static|center|left|right|top|bottom|pointer|default"
    r"|ellipsis|nowrap|wrap|pre|pre-wrap|break-word|cover|contain|repeat|no-repeat|space|around|between"
    r"|sans-serif|serif|monospace|red|blue|green|white|black|gray|grey|yellow|orange|purple|pink"
    r"|border-box|content-box|smooth|ease|ease-in|ease-out|linear))"
)
_RAW_BENIGN_SUBS = [
    # CSS var(--...) 引用（--color-error 里的 error 不是失败）
    (re.compile(r"\bvar\(\s*--[A-Za-z0-9_-]+\s*(?:,[^)\n]*)?\)", re.IGNORECASE), " "),
    # CSS 自定义属性声明（--foo: #xxx / 12px）
    (re.compile(
        r"(?<![A-Za-z0-9_-])--[A-Za-z_][A-Za-z0-9_-]*\s*:\s*" + _RAW_CSS_VAL
        + r"(?:\s*[,/ ]\s*" + _RAW_CSS_VAL + r")*\s*;?",
        re.IGNORECASE), " "),
    # CSS 属性值 none（display/border/outline/background/.../max-height: none）
    (re.compile(
        r"(?<![A-Za-z0-9_-])(?:-webkit-|-moz-)?(?:display|border(?:-[A-Za-z-]+)?|outline(?:-[A-Za-z-]+)?"
        r"|background(?:-[A-Za-z-]+)?|box-shadow|text-shadow|text-decoration(?:-[A-Za-z-]+)?"
        r"|list-style(?:-[A-Za-z-]+)?|content|float|clear|max-height|max-width|min-height|min-width"
        r"|transform|transition|animation|filter|appearance|resize|user-select|pointer-events|cursor"
        r"|overflow(?:-[xy])?|visibility|opacity|fill|stroke|columns|column-rule|border-radius)"
        r"\s*:\s*none(?![A-Za-z0-9_-])\s*;?",
        re.IGNORECASE), " "),
    # JSON 令牌定义（token/csrfToken/jwt 等可能带任意 base64 噪音）
    (re.compile(
        r"[\"'](?:[A-Za-z0-9_-]*(?:token|jwt))[\"']\s*:\s*(?:\"(?:[^\"\\\n]|\\.)*\"|'[^'\n]*'|[^,}\]\s]+)",
        re.IGNORECASE), " "),
    # HTML 常见属性（只剥属性本身，绝不剥元素正文）
    (re.compile(
        r"(?<![A-Za-z0-9_-])(?:placeholder|class|id|for|name|data-[A-Za-z0-9_-]*|aria-[A-Za-z0-9_-]*)"
        r"\s*=\s*(?:\"[^\"]*\"|'[^']*'|[^\s>]+)",
        re.IGNORECASE), " "),
    # 表单控件开标签（<button disabled> 等）
    (re.compile(r"<\s*(?:button|input|select|textarea|option|fieldset)\b[^>]*>", re.IGNORECASE), " "),
    (re.compile(r"跳过(?:的?地图行)?\s*[：:]\s*无"), " "),
]

_ZERO_TOK = r"(?:0+(?:\.0+)?|\.0+|zero)"
_RAW_ZERO_EXEC_RE = re.compile(
    r"(?P<z1>(?<![0-9A-Za-z_.:])" + _ZERO_TOK + r"(?![0-9A-Za-z_.]))"
    r"(?:"
    r"\s*(?:%|(?:percent|pct)(?![A-Za-z_]))\s*(?:pass(?:ed|es|ing)?|ok|verif(?:y|ies|ied|ication)?|exec(?:uted)?|ran|run(?:ning)?|test(?:s|ed|ing)?|通过)"
    r"|\s*(?:个|条|处|项|次|份|例)?\s*(?:tests?|cases?|specs?|suites?|checks?|assertions?|items?|endpoints?|passed|succeeded|verified|executed|ran|通过|成功|实跑|执行|运行|测试|用例|单测|断言)"
    r")"
    r"|(?:(?:tests?|cases?|specs?|suites?|checks?|assertions?|items?|endpoints?)(?:\s+(?:passed|succeeded|verified|executed|ran|were\s+run))?"
    r"|passed|succeeded|verified|executed|ran|通过|成功|实跑|执行|运行|测试|用例|单测|断言|(?:pass|success|ok)\s+rate)"
    r"\s*[:=：]?\s*(?P<z2>" + _ZERO_TOK + r")(?![0-9A-Za-z_.])",
    re.IGNORECASE,
)
_RAW_PENDING_PAT = (
    r"^\s*(?:\d+\s+)?pending(?:\s+(?:tests?|cases?|specs?|checks?|assertions?|verification|execution))?\s*[.!。]?\s*$"
    r"|(?<![A-Za-z0-9_])\d+\s+pending(?![A-Za-z0-9_])"
    r"|(?<![A-Za-z0-9_])pending\s+(?:tests?|cases?|specs?|checks?|assertions?|verification|execution)(?![A-Za-z0-9_])"
    r"|(?<![A-Za-z0-9_])(?:tests?|results?|verdict)\s*[:=：]\s*[\"']?pending(?![A-Za-z0-9_])"
)
_RAW_NEG_RE = re.compile("|".join([
    _RAW_PENDING_PAT,
    # 中文显式失败 / 未执行 / 跳过 / 待测 / 空测 / 假实现 / 报错 / 崩溃（不设单字默认拒绝，避免误伤「待发货」「无持久化存储」等业务文案）
    (r"未(?:执行|运行|实跑|测试|测|验证|核验|检查|跑|调用|生效|通过|完成|开始|做|留证|覆盖|触发|拦截|启动|加载|显示|返回|响应)"
     r"|没(?:有)?(?:执行|运行|实跑|测试|测|验证|核验|检查|跑|调用|生效|通过|成功|完成|开始|做|留证|覆盖|触发|拦截|启动|加载|显示|输出|作用|效果|达到|产生)"
     r"|尚未(?:执行|运行|实跑|测试|验证|核验|通过|完成|开始)"
     r"|并未(?:执行|运行|实跑|测试|验证|通过|完成|开始)"
     r"|不是|并非|绝非|不能|无法|未能|判不了|判不出来|看不出|无法判断|不能确定|难说|成疑|存疑|可疑"
     r"|不通过|没通过|没有通过"
     r"|跳过|略过"
     r"|待(?:测|测试|执行|运行|验证|实跑|完成|开始|补测|补跑|复核)"
     r"|失败|失效|报错|错误|出错|有误|失误|异常|故障|崩溃|崩了|闪退|白屏|黑屏|花屏|卡死|卡住|卡顿|死锁|死循环|超时|乱码"
     r"|残缺|损坏|受损|缺失|缺漏|遗漏|错位|重叠|遮挡|丢失|阻断|阻塞|告警|警告"
     r"|假的|假实现|假数据|假通过|假跑|伪造|作假|空壳|桩代码|仅占位|占位符"
     r"|空测|空测试|空跑|空套件|空用例|空集|空结果|空转"
     r"|(?:测试|用例|单测|套件|结果|输出|断言|证据|列表)(?:都|均|全)?为空"
     r"|(?:低|弱|劣|差|少)于(?:预期|要求|标准|阈值|基线|目标|及格线)"
     r"|达不到(?:预期|要求|标准|效果)|未达(?:预期|要求|标准|效果)|结果有误|有误"
     r"|无(?:法|测试|执行|通过|结果|证据|断言|响应|输出|进展)"
     r"|无(?:丝毫|任何|半点|一丁点)?(?:作用|效果|输出|结果|进展)"
     r"|没(?:有)?(?:丝毫|任何|半点|一丁点)?(?:作用|效果|输出|结果|进展)"
     r"|未带来[^，。；\s]{0,4}(?:效果|作用)|不起(?:任何)?作用"
     r"|退出(?:码)?\s*(?:非|不是|!=)\s*0"),
    # 英文显式否定/失败/未执行/假实现（pending 已单独限定，不误伤 STATUS=pending）
    r"(?<![A-Za-z0-9_-])(?:not|no|never|none|nothing|neither|nor|without|zero|nil|naught|nought|zilch|nada"
    r"|(?:did|does|is|was|are|were|can|won|has|have|had|could|would|should|must)n['\u2019]t|cannot"
    r"|unable|incapable|impossible|hardly|scarcely|barely|seldom|noop|vacuous|bogus|phony|sham|futile|useless|worthless|pointless|meaningless|fruitless)"
    r"(?![A-Za-z0-9_-])",
    r"(?<![A-Za-z0-9_])(?:not|no|none|zero|never)_(?!color\b|open\b|cache\b|fix\b|pager\b|tty\b|wrap\b)[A-Za-z0-9_]+",
    _UN_NEG_PREFIX,
    r"(?<![A-Za-z0-9_-])(?:empty|blank|void|hollow|dummy|mocked|faked|bypassed|stubbed|ignored|disabled|suppressed)(?![A-Za-z0-9_-])",
    r"(?<![A-Za-z0-9_])" + _BAD_EXIT_PFX + r"(?:rc|exit|return|status|code)(?![A-Za-z0-9_])",
    _EW + r"(?:FAIL(?:ED|URES?|ING|S)?|ERRORS?|ERR|SKIP(?:PED|PING|S)?|TIMEOUT|TIMED\s+OUT"
    r"|DEFERRED|POSTPONED|CANCELL?ED|ABORT(?:ED)?|CRASH(?:ED|ES)?|PANIC(?:KED)?|HUNG|STUCK|FROZEN"
    r"|ABSENT|MISSING|MISSED|OMITTED|OMIT|LACKS?|LACKING|LACKED|GONE|LOST|BROKEN|WRONG|MISMATCH(?:ED|ES)?|CORRUPT(?:ED)?"
    r"|FAKE(?:D)?|MOCK(?:ED)?|STUB(?:BED)?|PLACEHOLDER|PARTIAL(?:LY)?|SUBSTANDARD|UNDERPERFORM(?:ED|ING|S)?"
    r"|INCOMPLETE|INEFFECTIVE|INCONCLUSIVE|INACTIVE|INOPERATIVE|INSUFFICIENT|INADEQUATE|DEFECTIVE"
    r"|NOT_VERIFIED|BLOCKED|REJECTED|DENIED|REFUSED|TRACEBACK"
    r"|TODO|FIXME|WIP|TBD)(?![A-Za-z])",
    # 非 0 退出码与显式 false 键值
    _EW + r"rc\s*[=:：]?\s*[\"']?[1-9]\d*",
    _EW + r"exit(?:\s+|\s*[:=：]\s*)[\"']?[1-9]\d*",
    r"退出\s*[\"']?[1-9]\d*",
    _EW + r"(?:exit|return)[_ ]?code[\"']?\s*(?:[:=：]\s*|\s+)[\"']?[1-9]\d*",
    r"退出码\s*[:=：]?\s*[1-9]\d*",
    r"返回码\s*[:=：]?\s*[1-9]\d*",
    _EW + r"status[_ ]?code[\"']?\s*(?:[:=：]\s*|\s+)[\"']?[1-9]\d*",
    _WP + r"[\"']?(?:ok|passed|success|ran|run|executed|verified|pass)[\"']?\s*[:=]\s*[\"']?false" + _WN,
    r"(?<![A-Za-z])No\s+module\s+named(?![A-Za-z])",
    r"(?<![A-Za-z])no\s+tests?\s+(?:ran|were\s+run|run|executed)(?![A-Za-z])",
]), re.IGNORECASE)
_HTML_TAG_LINE_RE = re.compile(r"^\s*<(?:!DOCTYPE\b|/?[A-Za-z][A-Za-z0-9-]*\b)", re.IGNORECASE)
_RAW_ZERO_END = r"0(?!\d)(?!\.\d)"
_RAW_MACHINE_POS_RE = re.compile("|".join([
    r"退出(?:码)?\s*[:=：]?\s*" + _RAW_ZERO_END,
    r"返回码\s*[:=：]?\s*" + _RAW_ZERO_END,
    _SAFE_EXIT_LEAD + r"rc\s*[=:：]?\s*" + _RAW_ZERO_END,
    _SAFE_EXIT_LEAD + r"exit(?:\s+|\s*[:=：]\s*)" + _RAW_ZERO_END,
    _SAFE_EXIT_LEAD + r"(?:exit|return|status)[_ ]?code[\"']?\s*(?:[:=：]\s*|\s+)[\"']?" + _RAW_ZERO_END,
    _WP + r"[\"']?(?:ok|passed|success)[\"']?\s*[:=]\s*[\"']?true" + _WN,
    _WP + r"PASS(?:ED)?" + _WN,
]), re.IGNORECASE)


def _raw_zero_pass_count(line):
    if _ZERO_FRAC_RE.search(line):
        return True
    for m in _RAW_ZERO_EXEC_RE.finditer(line):
        pos = m.start("z1") if m.group("z1") is not None else m.start("z2")
        if _EXIT_ZERO_BEFORE_RE.search(line[:pos]):
            continue
        return True
    return False


def _classify_line_for_evidence(line):
    """原始证据文件正文三态：断言头声明行走严格默认拒绝 _classify_line_for_verdict；
    其余原始日志剥良性 CSS/HTML/JSON 噪声后只拦显式失败/未执行/零执行计数，HTML 标签行只判中性，
    最后认机器正向凭据（退出码 0 / ok:true / 整词 PASS）或严格判法的 pass。"""
    raw = line
    plain = ANSI_RE.sub("", raw).lstrip("\ufeff")
    if _NON_EXEC_NOTE_RE.match(plain) or _CHROMIUM_BENIGN_DBUS_RE.match(plain):
        return "neutral"
    if _ASSERTION_CLAIM_HEAD_RE.match(plain):
        return _classify_line_for_verdict(raw)
    cleaned = plain
    for pat, repl in _RAW_BENIGN_SUBS:
        cleaned = pat.sub(repl, cleaned)
    cleaned = _clean_line_for_verdict(cleaned)
    if _raw_zero_pass_count(cleaned) or _RAW_NEG_RE.search(cleaned):
        return "fail"
    if _HTML_TAG_LINE_RE.match(plain):
        return "neutral"
    if _classify_line_for_verdict(raw) == "pass" or _RAW_MACHINE_POS_RE.search(cleaned):
        return "pass"
    return "neutral"


# 截图、录屏：扩展名在册的，文件头得是真文件的魔数；只改扩展名的纯文本伪造品不算
MEDIA_EXTS = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".mp4", ".mov", ".m4v", ".webm", ".mkv")
MEDIA_MAGICS = (b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"GIF8", b"BM", b"\x1a\x45\xdf\xa3")   # PNG/JPEG/GIF/BMP/WebM(MKV)；WEBP 看 RIFF…WEBP，MP4/MOV 看 …ftyp


_ASSERTION_SKIP_FIELD_RE = re.compile(r"^(?:轮次|体检|测试账户|能通|能用|好用|好看)\s*[：:]")
_SKIP_SECTION_RE = re.compile(r"^(?:跳过的地图行|跳过)\s*[：:]\s*(.*)$")


def _is_assertion_head(s, key, detail):
    for head in (key, detail):
        if head and re.match(r"^" + re.escape(head) + r"(?:\s*[：:]|\s|$)", s, re.IGNORECASE):
            return True
    return False


def assertion_in_verdict(text, key, detail):
    """verdict 里的断言记录：跳过固定头/四维字段行与链外地图跳过条目（伪装成断言头的绝不跳过），
    对其余命中断言的行按 fail-closed 结算：任一行 fail 立即 False，否则至少一行 pass 才 True。"""
    kt = assertion_token(key)
    dt = assertion_token(detail)
    seen_pass = False
    skip_active = False
    for raw in (text or "").splitlines():
        s = strip_field_prefix(raw).strip()
        if _ASSERTION_SKIP_FIELD_RE.match(s):
            continue
        m = _SKIP_SECTION_RE.match(s)
        if m:
            skip_active = True
            rest = m.group(1).strip()
            if not rest or not _is_assertion_head(rest, key, detail):
                continue
            # 段头条目本身以断言头开头：绝不跳过，按断言行继续结算
        elif skip_active:
            if not s:
                skip_active = False
                continue
            lstripped = raw.lstrip()
            indented = raw[:1].isspace() or lstripped.startswith(("-", "*", "+", "•"))
            if indented:
                if not _is_assertion_head(s, key, detail):
                    continue
            else:
                skip_active = False
        lt = assertion_token(raw)
        hit = bool(kt and kt in lt)
        if not hit and dt and len(dt) >= 4 and dt in lt:
            hit = True
        if not hit and key and key.lower() in raw.lower():
            hit = True
        if not hit and detail and detail in raw:
            hit = True
        if not hit:
            continue
        state = _classify_line_for_verdict(raw)
        if state == "fail":
            return False
        if state == "pass":
            seen_pass = True
    return seen_pass


def assertion_file_named(files, key, detail):
    """文件名带断言类型（kt）或断言名（detail）的证据文件，不看正文。"""
    kt = assertion_token(key)
    dt = assertion_token(detail)
    out = []
    for path in files:
        base = assertion_token(os.path.basename(path))
        if (kt and kt in base) or (dt and len(dt) >= 4 and dt in base) or (detail and detail in os.path.basename(path)):
            out.append(path)
    return out


def evidence_file_proves(path):
    """证据文件算不算真跑过的记录。查不出、读不到都算拦。
    截图、录屏（MEDIA_EXTS）：文件头是在册的魔数才算；文本：逐行三态分类（_classify_line_for_evidence），
    任一行 fail 立即 False，否则至少有一行 pass 才 True（多行 fail-closed，纯空白不算）；
    既不是在册媒体、开头又带 NUL 的二进制不算（看不出内容）。"""
    try:
        with open(path, "rb") as f:
            head = f.read(16)
    except OSError:
        return False
    if path.lower().endswith(MEDIA_EXTS):
        return head.startswith(MEDIA_MAGICS) or (head[:4] == b"RIFF" and head[8:12] == b"WEBP") or head[4:8] == b"ftyp"
    if b"\x00" in head:
        return False
    seen_pass = False
    for line in read_text(path).splitlines():
        state = _classify_line_for_evidence(line)
        if state == "fail":
            return False
        if state == "pass":
            seen_pass = True
    return seen_pass


def _evidence_file_has_explicit_fail(path):
    """证据文件正文里有没有显式失败/未执行行：二进制/媒体文件跳过，符号/元说明句在分类器里判 neutral，任一行 fail 即 True。"""
    try:
        with open(path, "rb") as f:
            head = f.read(16)
    except OSError:
        return False
    if path.lower().endswith(MEDIA_EXTS):
        return False
    if b"\x00" in head:
        return False
    for line in read_text(path).splitlines():
        if _classify_line_for_evidence(line) == "fail":
            return True
    return False


def assertion_evidence_file(files, key, detail):
    """能证明断言真跑过的证据文件：文件名对得上，正文也核过；同名多份全量 fail-closed，任一份带显式失败即不认。"""
    named = assertion_file_named(files, key, detail)
    for path in named:
        if _evidence_file_has_explicit_fail(path):
            return ""
    for path in named:
        if evidence_file_proves(path):
            return path
    return ""


def verify_must_walk(evdir, must_walk_path, *, verdict_text="", root="", require_exists=False, sha=""):
    """机核 must-walk.json 的必走地图与机械断言。清单文件不在：require_exists（任务书要求了清单，或调用方点名了这份清单）
    按 fail-closed 拦，否则按没有清单的旧活放行；清单坏了、档位不对、被清空都 fail-closed。
    主路径不在时，只有要求了清单、又处在没有 _tmp/factory 的远端沙箱，才回退到工作树 _ref/fulltest/must-walk.json，
    且副本不是软链接、真路径严格在项目根内、记的提交号对得上 sha；软链接、越出项目根、副本是别的提交一律 fail-closed。
    别名表和“跳过的地图行”按项目根解析，根从主路径或参考副本路径都能反推出来。"""
    ok_empty = {"ok": True, "missing_maps": [], "missing_assertions": [], "reasons": []}
    fail = {"ok": False, "missing_maps": [], "missing_assertions": []}
    must_walk_path, risk, root = locate_must_walk(must_walk_path, root=root, require_exists=require_exists, sha=sha)
    if risk:
        return dict(fail, reasons=["must-walk.json 不安全，按 fail-closed 拦截：%s（%s）" % (risk, must_walk_path)])
    if not must_walk_path or not os.path.exists(must_walk_path):
        if require_exists:
            return dict(fail, reasons=["must-walk.json 已缺失，按 fail-closed 拦截：%s（任务书要求了必走清单，或调用方点名了这份清单；删掉、改名清单不能免验）"
                                       % (must_walk_path or "（没给路径）")])
        return dict(ok_empty)
    try:
        with open(must_walk_path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, UnicodeDecodeError, ValueError) as e:
        return dict(fail, reasons=["must-walk.json 读不了或不是合法 JSON：%s" % e])
    if not isinstance(data, dict) or data.get("schema") != 1:
        return dict(fail, reasons=["must-walk.json 不是 schema 1 的对象"])
    maps = [str(x) for x in data.get("maps") or [] if str(x).strip()]
    assertions = data.get("assertions") or []
    tier, doc_only = data.get("tier"), data.get("doc_only") is True
    # 档位只能是不写或 L1/L2/L3：小写 l2、空串、L9、不是字符串的都拦
    if tier is not None and not (isinstance(tier, str) and tier in TIER_ORDER):
        return dict(fail, reasons=["must-walk.json 的档位不对（tier=%r），按 fail-closed 拦截：只能写 L1、L2、L3" % (tier,)])
    # 没有必走地图：只有纯文档（doc_only: true）或显式 L1 局部清单才合法；没写档位、L2/L3 被清空的一律拦，留着机械断言也拦（断言代替不了必走地图）
    if not maps and not doc_only and tier != "L1":
        if assertions:
            return dict(fail, reasons=["must-walk.json 的必走地图是空的（tier=%s，还有 %d 条机械断言），按 fail-closed 拦截：没写档位或 L2/L3 的清单至少要有一条必走地图，机械断言代替不了；只有纯文档（doc_only: true）或 L1 局部清单可以没有必走地图"
                                       % (tier, len(assertions))])
        return dict(fail, reasons=["must-walk.json 的必走地图和机械断言都是空的（tier=%s，doc_only=%s），按 fail-closed 拦截：只有纯文档（doc_only: true）或显式 L1 局部清单才允许空清单"
                                   % (tier, data.get("doc_only"))])
    if not verdict_text:
        vf = find_verdict(evdir)
        verdict_text = read_text(vf) if vf else ""
    reasons, missing_maps, missing_assertions = [], [], []
    skipped = skipped_map_lines(verdict_text)
    base_root = _must_walk_root(must_walk_path, root)
    for m in maps:
        aliases = _map_readme_aliases(base_root, m) if base_root else set()
        if map_is_skipped(m, skipped, aliases=aliases):
            missing_maps.append(m)
    if missing_maps:
        reasons.append("必走地图被标为跳过：%s" % "、".join(missing_maps))
    files = evidence_files(evdir)
    if not files:
        reasons.append("没有非空证据文件（verdict/load.txt/must-real.txt 不算证据）")
    if assertions:
        weak = []
        for item in assertions:
            key, detail, label = assertion_parts(item)
            if not label:
                continue
            named_paths = assertion_file_named(files, key, detail)
            conflict_paths = [p for p in named_paths if _evidence_file_has_explicit_fail(p)]
            if conflict_paths:
                missing_assertions.append(label)
                weak.append("%s 的证据文件 %s 正文没有实跑/通过信号或带着显式失败/未执行记录（冲突，不认）"
                            % (label, "、".join(os.path.basename(p) for p in conflict_paths)))
                continue
            if assertion_evidence_file(files, key, detail) or assertion_in_verdict(verdict_text, key, detail):
                continue
            missing_assertions.append(label)
            named = [os.path.basename(p) for p in named_paths]
            if named:
                weak.append("%s 的证据文件 %s 正文没有实跑/通过信号或带着失败/否定词，不认" % (label, "、".join(named)))
        if missing_assertions:
            reasons.append("机械断言没有实跑记录或对应证据：%s" % "、".join(missing_assertions + weak))
    return {"ok": not reasons, "missing_maps": missing_maps,
            "missing_assertions": missing_assertions, "reasons": reasons}


def read_must_walk(path):
    try:
        obj = json.loads(read_text(path))
        return obj if isinstance(obj, dict) else {}
    except ValueError:
        return {}


def cmd_generate(root, ver, account, engine, dry_run, tier="auto", base=None):
    root = os.path.abspath(root if root else project_root())
    skills = find_skills(root)
    if not skills:
        return die(fail_text(
            "缺项目验收 skill，完整测试拦下（没自划范围）：",
            [os.path.join(root, ".agents/skills/verify-*/SKILL.md") + " 一份都没有",
             "先跑 fac verifier <引擎> 建验收 skill，再跑 fac fulltest"]), 2)
    maps = find_maps(root, skills)
    if not maps:
        return die(fail_text(
            "项目验收 skill 缺功能地图，完整测试拦下（没自划范围）：",
            [", ".join(os.path.relpath(s, root) for s in skills) + " 下 features/ 没有地图文件",
             "先跑 fac verifier <引擎> 把功能地图补齐，再跑 fac fulltest"]), 2)
    ui, ui_declared = resolve_ui(root)
    _ui_raw = (os.environ.get("FAC_UI") or config_value(root, "FAC_UI") or "no").strip()
    ui_label = _ui_raw if _ui_raw.lower() in UI_OFF_VALUES else "no"
    acc = resolve_account(root, account)
    if not acc and not ui:
        acc = "本地临时夹具"
        print("提示：纯命令行项目（FAC_UI=%s）没写测试账户，本次按“本地临时夹具”记；建议在 .factory/config 写 FAC_TEST_ACCOUNT=<测试账号或夹具说明>" % ui_label, file=sys.stderr)
    if not valid_account(acc):
        if not acc:
            return die(fail_text(
                "有界面项目缺测试账户，完整测试拦下：",
                ["必须显式提供专用测试账户：--account <测试账号或夹具说明>，或设置 FAC_TEST_ACCOUNT",
                 "不得使用生产账号、真实客户账号；测试数据也用专用/夹具数据",
                 "例：fac fulltest --account tester@example.invalid --dry-run"]), 2)
        return die(fail_text(
            "测试账户是占位符，完整测试拦下：",
            ["%s 是 <...> 占位符，不能当测试账户" % acc,
             "必须显式提供专用测试账户：--account <测试账号或夹具说明>，或设置 FAC_TEST_ACCOUNT",
             "例：fac fulltest --account tester@example.invalid --dry-run"]), 2)
    if not ver:
        ver = current_version(root)
    if not ver:
        ver = "当前版本"
    sha = git_head(root) or "未知"
    try:
        import impact
        import impact_chains
    except Exception as e:
        return die("分级链路影响面引擎读不了，完整测试拦下：%s" % e, 2)
    base_ref = (base or "").strip() or last_verified_sha(root) or impact.default_base(root)
    try:
        plan = impact_chains.compute_chains(root, root, base=base_ref, force_tier=None if tier == "auto" else tier)
    except Exception as e:
        plan = {"tier": "L3", "reason": "分级链路定档跑了异常，Fail-Closed 全量：%s" % e,
                "chains": [], "maps": [], "assertions": [], "peer_shas": {}, "missing_peers": [],
                "doc_only": False, "graph": {"provider": "none", "fresh": False}}
    payload = must_walk_payload(root, plan, sha, base_ref, maps)
    mw_path = os.path.join(root, MUST_WALK_REL)
    write_must_walk(mw_path, payload)
    ref_mw, ref_mw_why = write_must_walk_reference(root, payload)
    if ref_mw_why:
        print("提醒：must-walk.json 没写进只读参考目录 _ref（%s）；本机主路径不受影响，远程打工机拿不到兜底副本" % ref_mw_why, file=sys.stderr)
    skill_rel = [os.path.relpath(s, root).replace(os.sep, "/") for s in skills]
    tpl, tpl_path = load_template()
    if not tpl:
        return die("任务书模板读不到：%s" % tpl_path, 2)
    engine_line = ("引擎：%s 完整测试点名" % engine) if engine else ""
    ui_need = "界面验收" if ui else "无界面"
    if ui:
        ui_note = "界面：有界面（FAC_UI=yes）；「好看」按真实页面核布局、文字、空态/错态，截图留证。"
    else:
        ui_note = "界面：无界面（FAC_UI=%s，纯命令行项目）；「好看」核终端排版可读性（对齐、长行、乱码、报错和提示是否清楚），不按网页截图验。" % ui_label
    tier_now = payload["tier"]
    if tier_now == "L3":
        tier_note = "L3 全量成品验：功能地图全部走到；FAC_INCR_ACCEPT=off，不按增量验收裁剪。定档原因：%s" % (payload["reason"] or "未写明")
    elif tier_now == "L2":
        tier_note = "L2 链路成品验：只许裁剪到 must-walk.json 列出的命中链路地图；链外与本改动无关的地图可说明无关，必走项不得跳过。定档原因：%s" % (payload["reason"] or "未写明")
    else:
        tier_note = "L1 局部成品验：只改叶路径/纯文档，按 must-walk.json 的局部范围验；不得把它当成跳过机械断言和证据的理由。定档原因：%s" % (payload["reason"] or "未写明")
    chains_text = "\n".join("- " + x for x in payload["chains"]) or "- 无"
    assertions = []
    for item in payload["assertions"]:
        _k, _d, label = assertion_parts(item)
        if label:
            assertions.append(label)
    assertions_text = "\n".join("- " + x for x in assertions) or "- 无"
    if payload["missing_peers"]:
        missing_note = "缺兄弟仓本地目录：%s。这些仓的跨仓契约链路本机盖不住，验收人必须在 `_tmp/evidence/must-real.txt` 逐行写清要真机/对应仓复验的事项；任务书生成处也会提示，绝不静默漏验。\n" % "、".join(payload["missing_peers"]) + "\n".join("- missing_peer:%s" % x for x in payload["missing_peers"])
    else:
        missing_note = "无缺失兄弟仓。"
    brief_maps = payload["maps"]
    maps_text = "\n".join("- " + m for m in brief_maps) if brief_maps else "- 无（L1 局部范围；以 must-walk.json 为准）"
    import glob as _glob
    _design_on = bool(ui) and _has_design_modules(root)
    _design_traces = []
    if _design_on:
        for _p in sorted(_glob.glob(os.path.join(root, ".factory", "design", "*", "goal-trace.json"))):
            if os.path.basename(os.path.dirname(_p)).startswith("."):
                continue
            _design_traces.append(_p)
    _ux_cmd = ("fac ui ux check _tmp/evidence/ux-review.json --stage product "
               "--expect-sha %s --expect-round <令牌>" % sha)
    if _design_on:
        _rels = [os.path.relpath(x, root).replace(os.sep, "/") for x in _design_traces]
        if _rels:
            _trace_note = "各模块 goal-trace：\n" + "\n".join("- " + r for r in _rels) + "\n"
        else:
            _trace_note = ("模块目标链路：`.factory/design/` 下未找到 `goal-trace.json`，交付前请补齐/核对各模块目标链路"
                           "（用 `fac ui ux schema` 查格式，用 `fac ui ux init-trace` 建链路）。\n")
        ux_acceptance_note = (
            "成品体验对抗验收（环节 3 硬闸）：本项目启用 `.factory/design/`，交付前必须提交 `_tmp/evidence/ux-review.json`，"
            "`stage=\"product\"`，绑定当前 `head_sha`（" + sha + "）与 `round` 令牌，总分 ≥ 85、6 维均 ≥ 75%、0 票否决、0 阻断/中 finding、Q1–Q10 全答。\n"
            "体验标准与 JSON schema 入口：`fac ui ux schema`（可在任意业务项目直接运行）。\n"
            + _trace_note +
            "自检命令：`" + _ux_cmd + "`"
        )
    elif not ui:
        ux_acceptance_note = (
            "成品体验对抗验收（环节 3，CLI 轻量口径）：纯命令行项目（FAC_UI=" + ui_label + "）可按 `--cli-mode` 3 维轻量口径"
            "（D1_goal:35 / D2_flow:35 / D3_copy:30 + Q1/Q2/Q3/Q8/Q9 + V1–V10）自查，并可选落盘 `_tmp/evidence/ux-review.json`（`--cli-mode`）。\n"
            "体验标准与 JSON schema 查法：`fac ui ux schema`。\n"
            "自检命令：`" + _ux_cmd + " --cli-mode`"
        )
    else:
        ux_acceptance_note = ""

    body = tpl
    repl = {
        "VER": ver,
        "SHA": sha,
        "ACCOUNT": acc,
        "SKILLS": "、".join(skill_rel),
        "MAPS": maps_text,
        "ENGINE_LINE": engine_line,
        "UI_NEED": ui_need,
        "UI_NOTE": ui_note,
        "TIER": tier_now,
        "TIER_NOTE": tier_note,
        "CHAINS": chains_text,
        "ASSERTIONS": assertions_text,
        "MUST_WALK_PATH": MUST_WALK_REL.replace(os.sep, "/"),
        "MISSING_PEERS_NOTE": missing_note,
        "UX_ACCEPTANCE_NOTE": ux_acceptance_note,
    }
    for k, v in repl.items():
        body = body.replace("{{" + k + "}}", v)
    if not body.endswith("\n"):
        body += "\n"
    path = os.path.join(root, BRIEF_REL)
    write_atomic(path, body)
    if payload["missing_peers"]:
        print("提醒：缺兄弟仓本地目录（%s）；任务书已要求写进 must-real.txt，验收不补齐就算漏验" % "、".join(payload["missing_peers"]), file=sys.stderr)
    print("必走清单：%s（tier=%s）" % (mw_path, tier_now), flush=True)
    if dry_run:
        print("完整测试任务书（dry-run，只落盘不入队）：%s" % path, flush=True)
        sys.stdout.write(body)
        sys.stdout.flush()
        return 0
    fac = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fac")
    print("完整测试任务书已生成：%s" % path, flush=True)
    r = subprocess.run(["bash", fac, "add", "fulltest"], cwd=root)
    return r.returncode


def strip_field_prefix(line):
    return re.sub(r"^[ \t]*(?:[-*+•][ \t]*|[0-9]+[.)][ \t]*)?", "", line)


def field_value(text, name):
    for line in text.splitlines():
        s = strip_field_prefix(line)
        m = re.match(r"^" + re.escape(name) + r"\s*[：:]\s*(.*)$", s)
        if m:
            return m.group(1).strip()
    return None


TOKEN_MARK_RE = re.compile(r"^[ \t*#`]+|[ \t*#`]+$")


def token_line(line):
    """#78 宽松轮次令牌：去掉首尾空白与 Markdown 的 * / # / 反引号。"""
    return TOKEN_MARK_RE.sub("", line)


def verdict_token(text, round_tok):
    """verdict 里的轮次令牌：有“轮次：<令牌>”字段按字段认；字段空/没有时，单独一整行精确等于本轮令牌也认。"""
    if not round_tok:
        return False
    field = (field_value(text, "轮次") or "").strip()
    if field:
        return field == round_tok
    return any(token_line(line) == round_tok for line in text.splitlines())


def seen_token(text):
    field = (field_value(text, "轮次") or "").strip()
    if field:
        return field
    for line in text.splitlines():
        s = token_line(line)
        if re.match(r"^r[0-9]+-\S+$", s):
            return s
    return ""


def parse_dims(text):
    """返回 {维度: '过'|'不过'|'缺'|'无效'} 和对应的说明。"""
    out = {d: "缺" for d in DIMS}
    notes = {}
    for line in text.splitlines():
        s = strip_field_prefix(line)
        m = re.match(r"^(" + "|".join(DIMS) + r")\s*[：:]\s*(.*)$", s)
        if not m:
            continue
        d, val = m.group(1), m.group(2).strip()
        notes[d] = val
        val_norm = re.sub(r"\s+", "", val)
        edge = r"[\s，,。；;：:（(、/／|｜或和与—\-]"
        rest = val_norm.replace("不过", "") if "不过" in val_norm else val_norm
        ambiguous = "不过" in val_norm and re.search(r"(?:^|" + edge + r")过(?=$|" + edge + r")", rest) is not None
        binary = any(x in val_norm for x in ("/不过", "过/", "|不过", "不过|", "｜不过", "不过｜"))
        if ambiguous or binary:
            out[d] = "无效"
        elif re.match(r"^不过(?=$|[\s，,。；;：:（(、—\-])", val):
            out[d] = "不过"
        elif re.match(r"^过(?=$|[\s，,。；;：:（(、—\-])", val):
            out[d] = "过"
        else:
            out[d] = "无效"
    return out, notes


def parse_dims_tsv(raw):
    """读 TSV dims 列，兼容带标签的 能通=过;... 和 过/过/过/过。"""
    raw = (raw or "").strip()
    if not raw:
        return {d: "缺" for d in DIMS}
    try:
        obj = json.loads(raw)
        if isinstance(obj, dict):
            return {d: str(obj.get(d, "缺")) for d in DIMS}
    except ValueError:
        pass
    out = {d: "缺" for d in DIMS}
    found = False
    for d in DIMS:
        m = re.search(re.escape(d) + r"\s*[=:：]\s*(不过|过|缺|无效)", raw)
        if m:
            out[d] = m.group(1)
            found = True
    if found:
        return out
    parts = [p.strip() for p in re.split(r"[/,，;；|、\s]+", raw) if p.strip()]
    if len(parts) == 4:
        for d, p in zip(DIMS, parts):
            out[d] = p
    return out


def dims_all_pass(raw):
    d = parse_dims_tsv(raw)
    return all(d.get(x) == "过" for x in DIMS), d


def format_dims(d):
    return ";".join("%s=%s" % (x, d.get(x, "缺")) for x in DIMS)


def find_verdict(ev):
    for name in ("verdict", "verdict.txt", "verdict.md"):
        p = os.path.join(ev, name)
        if os.path.isfile(p) and os.path.getsize(p) > 0:
            return p
    found = []
    for dp, ds, fns in os.walk(ev):
        ds[:] = sorted(d for d in ds if d not in (".git", "__pycache__"))
        for fn in sorted(fns):
            if fn in ("verdict", "verdict.txt", "verdict.md"):
                p = os.path.join(dp, fn)
                if os.path.isfile(p) and os.path.getsize(p) > 0:
                    found.append(p)
    return found[0] if found else ""


def evidence_count(ev):
    n = 0
    if not os.path.isdir(ev):
        return 0
    for dp, ds, fns in os.walk(ev):
        ds[:] = sorted(d for d in ds if d not in (".git", "__pycache__"))
        for fn in fns:
            if fn in ("verdict", "verdict.txt", "verdict.md", "load.txt", "must-real.txt"):
                continue
            p = os.path.join(dp, fn)
            try:
                if os.path.isfile(p) and os.path.getsize(p) > 0:
                    n += 1
            except OSError:
                pass
    return n


def check_account(explicit_account, verdict_account, fallback_account):
    a = (explicit_account or "").strip()
    if not a:
        a = (verdict_account or "").strip()
    if not a:
        a = (fallback_account or "").strip()
    return a


def check_verdict(ev, round_tok, explicit_account="", fallback_account="", require_account=False):
    acct0 = check_account(explicit_account, None, fallback_account)
    if not os.path.isdir(ev):
        why = "证据目录不存在：%s" % ev
        if require_account and not valid_account(acct0):
            why += "；有界面项目缺有效测试账户"
        return {"verdict": "INCONCLUSIVE", "raw": "", "dims": {d: "缺" for d in DIMS}, "why": why,
                "evidence": 0, "token_ok": False, "check_ok": False, "vf": "", "account": acct0}
    vf = find_verdict(ev)
    if not vf:
        why = "证据目录里没有 verdict（verdict、verdict.txt、verdict.md 都没有）"
        if require_account and not valid_account(acct0):
            why += "；有界面项目缺有效测试账户"
        return {"verdict": "INCONCLUSIVE", "raw": "", "dims": {d: "缺" for d in DIMS}, "why": why,
                "evidence": evidence_count(ev), "token_ok": False, "check_ok": False, "vf": "", "account": acct0}
    text = read_text(vf)
    lines = text.splitlines()
    first = lines[0].lstrip("\ufeff").strip() if lines else ""
    dims, notes = parse_dims(text)
    ev_n = evidence_count(ev)
    tok = field_value(text, "轮次")
    ck = field_value(text, "体检")
    account = check_account(explicit_account, field_value(text, "测试账户"), fallback_account)
    token_ok = verdict_token(text, round_tok)
    shown_tok = seen_token(text)
    check_ok = (ck == "0")
    missing = [d for d in DIMS if dims[d] in ("缺", "无效")]
    failed = [d for d in DIMS if dims[d] == "不过"]
    reasons = []
    if first not in VERDICTS:
        reasons.append("verdict 第一行不是 VERIFIED/NOT_VERIFIED/INCONCLUSIVE 之一（读到：%s）" % (first or "空"))
    if not token_ok:
        reasons.append("verdict 轮次不对：这一轮令牌是 %s，这份写的是 %s" % (round_tok or "（没给）", shown_tok or "没写"))
    if not check_ok:
        reasons.append("体检不是 0：%s" % (ck if ck is not None else "没写体检："))
    if ev_n < 1:
        reasons.append("没有非空证据文件（verdict/load.txt/must-real.txt 不算证据）")
    if missing:
        reasons.append("四维缺 %s" % "、".join(missing))
    if failed:
        reasons.append("四维不过：%s" % "、".join(failed))
    if require_account and not valid_account(account):
        reasons.append("有界面项目缺有效测试账户：%s" % (account or "没写（--account、verdict 的 测试账户： 或 FAC_TEST_ACCOUNT）"))
    elif not account_ok(account, require_account):
        reasons.append("测试账户是占位符：%s" % account)
    # 取最差的结论：NOT_VERIFIED > INCONCLUSIVE > VERIFIED，且任何硬条件不满足都不能是 VERIFIED
    if first == "NOT_VERIFIED" or failed:
        v = "NOT_VERIFIED"
    elif first == "INCONCLUSIVE" or reasons:
        v = "INCONCLUSIVE"
    else:
        v = "VERIFIED"
    if failed and first in ("VERIFIED", "INCONCLUSIVE"):
        v = "NOT_VERIFIED"
    why = "；".join(reasons)
    return {"verdict": v, "raw": first, "dims": dims, "notes": notes, "why": why, "evidence": ev_n,
            "token_ok": token_ok, "check_ok": check_ok, "vf": vf, "account": account}


def read_tsv(root):
    """读 fulltest.tsv：8/11/12 列兼容（第 12 列为可选 ux_score）：精确 8 列的旧记录按默认 tier=L3 照收；
    11 列及以上且档位列合法才认该档位，12 列再读可选 ux_score。
    列数 <8（如 7 列缺证据目录）、9/10 列残缺、或档位列写坏（l1、带空格、空串）一律置空串 tier，
    下游 cmd_gate / waterline_data 按无效记录 fail-closed 拦下，绝不默认升成 L3。"""
    rows = []
    for line in read_text(os.path.join(root, TSV_NAME)).splitlines():
        line = line.rstrip("\r")
        if not line.strip():
            continue
        c = line.split("\t")
        ncol = len(c)
        if ncol < 8:
            c += [""] * (8 - ncol)
        tier, chains, peer_shas, tier_raw, ux_score = "L3", "", "{}", "", ""
        if ncol == 8:
            tier = "L3"
        elif ncol >= 11:
            tier_raw = c[8]
            tier = c[8] if c[8] in TIER_ORDER else ""
            chains, peer_shas = c[9], c[10] or "{}"
            if ncol >= 12:
                ux_score = c[11] or ""
        else:
            # 7 列以内连档位列都没有：tier_raw 留空，tier 置空由下游 fail-closed 拦
            tier_raw = c[8] if ncol > 8 else ""
            tier = ""
        rows.append({
            "ts": c[0], "ver": c[1], "sha": c[2], "engine": c[3],
            "verdict": c[4], "dims": c[5], "account": c[6], "evidence_dir": c[7],
            "tier": tier, "tier_raw": tier_raw, "chains": chains, "peer_shas": peer_shas,
            "ux_score": ux_score,
        })
    return rows


def sha_matches(a, b):
    a, b = (a or "").strip(), (b or "").strip()
    if not a or not b:
        return False
    if a == b:
        return True
    if len(a) >= 7 and b.startswith(a):
        return True
    if len(b) >= 7 and a.startswith(b):
        return True
    return False


def cmd_check(root, evdir, round_tok, sha, ver, account, engine, record,
              must_walk=None, tier=None, chains=None, peer_shas=None, require_ux=False, cli_mode=False):
    root = os.path.abspath(root)
    ev = evdir
    if not os.path.isabs(ev) and not os.path.isdir(ev) and os.path.isdir(os.path.join(root, ev)):
        ev = os.path.join(root, ev)
    ev = os.path.abspath(ev)
    ui, _ui_declared = resolve_ui(root)
    cli_mode = bool(cli_mode) or (not ui)
    res = check_verdict(ev, round_tok, account or "", config_value(root, "FAC_TEST_ACCOUNT"), ui)
    sha = (sha or "").strip() or git_head(root)
    ver = (ver or "").strip() or current_version(root)
    account = res.get("account", "")
    engine = (engine or "").strip()
    mw_arg = os.path.abspath(must_walk) if must_walk else os.path.join(root, MUST_WALK_REL)
    verdict_text = read_text(res.get("vf", ""))
    # 显式点了 --must-walk，或任务书正文提到了 must-walk.json：这一活要求必走清单，清单被删不能当旧活放行
    mw_required = bool(must_walk) or "must-walk.json" in read_text(os.path.join(root, BRIEF_REL))
    if not mw_required and _remote_ref_copy_required(root, sha):
        mw_required = True   # 远端沙箱按模板原命令自检：工作树只读参考副本记的提交号对得上，就照它机核必走地图和机械断言
    mw_path, mw_risk, _mw_root = locate_must_walk(mw_arg, root=root, require_exists=mw_required, sha=sha)
    mw = verify_must_walk(ev, mw_arg, verdict_text=verdict_text, root=root, require_exists=mw_required, sha=sha)
    if not mw["ok"]:
        res["why"] = (res["why"] + "；" if res["why"] else "") + "；".join(mw["reasons"])
        if res["verdict"] == "VERIFIED":
            res["verdict"] = "INCONCLUSIVE"
            if res.get("raw") == "VERIFIED":
                res["raw"] = "VERIFIED"
    mw_data = read_must_walk(mw_path) if not mw_risk and os.path.isfile(mw_path) and not os.path.islink(mw_path) else {}
    mw_tier = mw_data.get("tier")   # 清单是别人交上来的：档位可能不是字符串（数组进不了 in TIER_ORDER），只认字符串
    tier_rec = (tier or "").strip() or (mw_tier if isinstance(mw_tier, str) and mw_tier in TIER_ORDER else "") or "L3"
    if chains is not None and chains.strip():
        chains_rec = ",".join(x.strip() for x in chains.split(",") if x.strip())
    else:
        chains_rec = ",".join(str(x) for x in mw_data.get("chains") or [] if str(x).strip())
    if peer_shas is not None and peer_shas.strip():
        try:
            peer_obj = json.loads(peer_shas)
            if not isinstance(peer_obj, dict):
                raise ValueError("要是 JSON 对象")
            peer_rec = compact_json(peer_obj)
        except ValueError as e:
            return die("--peer-shas 不是合法 JSON 对象：%s" % e, 2)
    else:
        peer_rec = compact_json(mw_data.get("peer_shas") or {})
    ux_score = ""
    ux_path = os.path.join(ev, "ux-review.json")
    design_ui = ui and _has_design_modules(root)
    ux_needed = bool(require_ux) or design_ui or os.path.isfile(ux_path)
    if ux_needed:
        if not os.path.isfile(ux_path):
            msg = "缺少成品体验对抗审查报告 ux-review.json（含 .factory/design/ 的界面项目交付前必交）"
            res["why"] = (res["why"] + "；" if res["why"] else "") + msg
            if res["verdict"] == "VERIFIED":
                res["verdict"] = "NOT_VERIFIED"
        else:
            try:
                import sys as _sys
                _ui_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ui")
                if _ui_dir not in _sys.path:
                    _sys.path.insert(0, _ui_dir)
                import ux as _uxmod
            except Exception as e:
                msg = "体验审查引擎读不了：%s" % e
                res["why"] = (res["why"] + "；" if res["why"] else "") + msg
                if res["verdict"] == "VERIFIED":
                    res["verdict"] = "NOT_VERIFIED"
                _uxmod = None
            if _uxmod is not None:
                ux_res = _uxmod.evaluate_review(review_path=ux_path, root=root, stage="product",
                                                expected_sha=sha, expected_round=round_tok,
                                                cli_mode=cli_mode, respect_bypass=False)
                if not ux_res.get("ok"):
                    msg = "成品体验对抗审查未通过（总分=%s，弱维度=%s，veto=%s，阻断/中 finding=%d，缺题=%s）：%s" % (
                        ux_res.get("total_score"), ",".join(ux_res.get("weak_dims") or []) or "无",
                        ",".join(ux_res.get("vetos") or []) or "无", ux_res.get("blocking_findings", 0),
                        ",".join(ux_res.get("missing_questions") or []) or "无",
                        "；".join(ux_res.get("reasons") or []))
                    res["why"] = (res["why"] + "；" if res["why"] else "") + msg
                    if res["verdict"] == "VERIFIED":
                        res["verdict"] = "NOT_VERIFIED"
                else:
                    ux_score = "%d/100" % int(ux_res.get("total_score", 0))
                    print("体验审查：通过（%s）" % ux_score)

    dims_str = format_dims(res["dims"])
    print("完整测试核验：%s" % res["verdict"])
    if res["raw"] and res["raw"] != res["verdict"]:
        print("首行写的是 %s，按机器核验降级为 %s" % (res["raw"], res["verdict"]))
    print("轮次：%s（%s）" % (round_tok, "匹配" if res["token_ok"] else "不匹配"))
    print("体检：%s（%s）" % (field_value(verdict_text, "体检") or "没写", "0" if res["check_ok"] else "不是 0"))
    print("证据：%s 份" % res["evidence"])
    print("必走清单：%s（%s）" % (mw_path, "通过" if mw["ok"] else "不过"))
    for d in DIMS:
        st = res["dims"].get(d, "缺")
        note = (res.get("notes") or {}).get(d, "")
        print("%s：%s%s" % (d, st, ("（%s）" % note[2:].strip("，,：:。；; ")) if note and note not in ("过", "不过") and note.startswith(("过", "不过")) else ""))
    print("提交：%s" % (sha or "未知"))
    print("版本：%s" % (ver or "未知"))
    print("测试账号：%s" % (account or "未提供"))
    print("证据目录：%s" % ev)
    print("档位：%s" % tier_rec)
    if res["why"]:
        print("原因：%s" % res["why"])
    if record:
        p = os.path.join(root, TSV_NAME)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        def clean(x):
            return re.sub(r"\s+", " ", str(x or "").replace("\t", " ")).strip()
        cols = [clean(res_ts()), clean(ver), clean(sha), clean(engine), clean(res["verdict"]), clean(dims_str), clean(account), clean(ev)]
        if ux_score or tier_rec != "L3" or chains_rec or peer_rec != "{}":
            cols += [clean(tier_rec), clean(chains_rec), clean(peer_rec)]
            if ux_score:
                cols += [clean(ux_score)]
        row = "\t".join(cols)
        with open(p, "a", encoding="utf-8") as f:
            f.write(row + "\n")
        print("已记录：%s" % p)
    return 0 if res["verdict"] == "VERIFIED" else 1


def res_ts():
    import time
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def status_row(root, sha_arg, ver_arg):
    rows = read_tsv(root)
    if sha_arg:
        rows = [r for r in rows if sha_matches(r["sha"], sha_arg)]
    elif not ver_arg:
        h = git_head(root)
        if h:
            rows = [r for r in rows if sha_matches(r["sha"], h)]
    if ver_arg:
        rows = [r for r in rows if r["ver"] == ver_arg]
    return rows[-1] if rows else None


def is_git_repo(root):
    """root 在不在 git 工作树里（自己的根、子目录、linked worktree 都算）；普通目录、裸仓、目录不存在都算不在。"""
    rc, out, _err = git_run(root, ["rev-parse", "--is-inside-work-tree"])
    return rc == 0 and out == "true"


def not_git_repo_text(root):
    return "当前目录不是 git 仓库（检查路径：%s），请切到项目根目录后再运行" % root


def cmd_status(root, sha_arg, ver_arg, as_json):
    root = os.path.abspath(root)
    if not is_git_repo(root):
        return die(not_git_repo_text(root), 2)
    row = status_row(root, sha_arg, ver_arg)
    cur_sha = sha_arg or git_head(root)
    cur_ver = ver_arg or current_version(root)
    passed = False
    dims = {d: "缺" for d in DIMS}
    dims_raw = ""
    ui, _ui_declared = resolve_ui(root)
    if row:
        dims_raw = row["dims"]
        allok, dims = dims_all_pass(dims_raw)
        passed = row["verdict"] == "VERIFIED" and allok and account_ok(row["account"], ui)
    try:
        peer_obj = json.loads(row.get("peer_shas", "{}") or "{}") if row else {}
        if not isinstance(peer_obj, dict):
            peer_obj = {}
    except ValueError:
        peer_obj = {}
    data = {
        "passed": bool(passed), "ok": bool(passed), "verified": bool(passed),
        "verdict": row["verdict"] if row else "",
        "sha": row["sha"] if row else cur_sha,
        "ver": row["ver"] if row else cur_ver,
        "engine": row["engine"] if row else "",
        "dims": dims,
        "dims_raw": dims_raw,
        "account": row["account"] if row else "",
        "evidence_dir": row["evidence_dir"] if row else "",
        "ts": row["ts"] if row else "",
        "tier": row.get("tier", "L3") if row else "",
        "chains": [x for x in (row.get("chains", "") if row else "").split(",") if x],
        "chains_raw": row.get("chains", "") if row else "",
        "peer_shas": peer_obj,
        "peer_shas_raw": row.get("peer_shas", "{}") if row else "{}",
        "ux_score": row.get("ux_score", "") if row else "",
        "recorded": bool(row),
    }
    if as_json:
        print(json.dumps(data, ensure_ascii=False, sort_keys=True))
    else:
        print("完整测试：%s" % ("通过" if passed else ("未通过（%s）" % row["verdict"] if row else "未通过（没有记录）")))
        if row:
            print("结论：%s" % row["verdict"])
        print("提交：%s" % (data["sha"] or "未知"))
        print("版本：%s" % (data["ver"] or "未知"))
        print("四维：%s" % (dims_raw if dims_raw else format_dims(dims)))
        print("测试账号：%s" % (data["account"] or "未记录"))
        print("证据目录：%s" % (data["evidence_dir"] or "未记录"))
        uxv = data.get("ux_score", "")
        if uxv:
            print("体验分：%s" % uxv)
        if row and row["ts"]:
            print("记录时间：%s" % row["ts"])
    return 0 if passed else 1


def git_run(root, args, timeout=10):
    try:
        r = subprocess.run(["git", "-C", root] + list(args), capture_output=True, text=True,
                           timeout=timeout, stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout.strip(), r.stderr.strip()
    except (OSError, subprocess.SubprocessError) as e:
        return 1, "", str(e)


def rev_parse(root, ref):
    rc, out, _err = git_run(root, ["rev-parse", "--verify", ref])
    return out if rc == 0 else ""


def ref_exists(root, ref):
    rc, _out, _err = git_run(root, ["rev-parse", "--verify", ref])
    return rc == 0


def is_ancestor(root, older, newer):
    if not older or not newer:
        return False
    rc, _out, _err = git_run(root, ["merge-base", "--is-ancestor", older, newer])
    return rc == 0


def commit_shas(root, base_sha, head_sha):
    if not base_sha or not head_sha:
        return []
    rc, out, _err = git_run(root, ["rev-list", "--reverse", base_sha + ".." + head_sha], timeout=20)
    return [x.strip() for x in out.splitlines() if x.strip()] if rc == 0 else []


def commit_paths(root, sha):
    parent = rev_parse(root, sha + "^")
    if parent:
        rng = sha + "^.." + sha
        rc, out, _err = git_run(root, ["diff", "--name-only", "-z", rng, "--"], timeout=20)
    else:
        rng = ""
        rc, out, _err = git_run(root, ["diff-tree", "--root", "--no-commit-id", "--name-only", "-z", "-r", sha], timeout=20)
    if rc != 0:
        return [], ""
    return [x for x in out.split("\0") if x], rng


def commit_is_doc(root, sha):
    try:
        import receiptid
    except Exception:
        return False
    paths, rng = commit_paths(root, sha)
    if not paths:
        return True
    # .factory/versions.md 是版本规划台账（主幕僚在开发间隙直接维护），只在水位线直推告警这一层豁免【无回执直推】；fac land 合并闸的 receiptid.classify 照旧从严
    if all((x == ".factory/versions.md") or (receiptid.is_doc(x) and not receiptid.behavior_doc(x)) for x in paths):
        return True
    if not rng:
        return all(receiptid.is_doc(x) and not receiptid.behavior_doc(x) for x in paths)
    try:
        return receiptid.classify(root, rng, paths) in ("docs", "version")
    except Exception:
        return False


def commit_info(root, sha):
    rc, out, _err = git_run(root, ["log", "-1", "--format=%h%x00%s", sha])
    if rc != 0:
        return {"sha": (sha or "")[:12], "title": ""}
    short, _sep, title = out.partition("\x00")
    return {"sha": short or (sha or "")[:12], "title": title}


def commit_epoch(root, sha):
    rc, out, _err = git_run(root, ["log", "-1", "--format=%ct", sha])
    try:
        return int(out) if rc == 0 else 0
    except ValueError:
        return 0


def receipt_covers_commit(root, sha):
    if not rev_parse(root, sha + "^"):
        return False
    try:
        import receiptid
    except Exception:
        return False
    try:
        parts = (receiptid.ids(root, sha + "^.." + sha).split("\x1f") + ["", "", "", ""])[:4]
    except Exception:
        return False
    zero = parts[0].strip()
    if not zero:
        return False
    path = os.path.join(root, "_tmp", "factory", "receipts", "v2-" + zero)
    first = read_text(path).splitlines()[0] if read_text(path).splitlines() else ""
    cols = first.split("\t")
    if len(cols) < 4 or cols[0] != "VERIFIED":
        return False
    return "同家验收" not in cols[3]


def iso_epoch(text):
    import datetime
    try:
        return int(datetime.datetime.strptime((text or "").strip(), "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc).timestamp())
    except (ValueError, TypeError, AttributeError):
        return 0


def landed_covers_commit(root, sha):
    """landed.tsv 不带提交号，只作近距离合入佐证：落地账在主线提交之后 15 分钟内记下才算。"""
    ep = commit_epoch(root, sha)
    if not ep:
        return False
    path = os.path.join(root, "_tmp", "factory", "landed.tsv")
    for line in read_text(path).splitlines():
        cols = line.split("\t")
        if len(cols) < 3:
            continue
        lep = iso_epoch(cols[0])
        if lep and 0 <= lep - ep <= 900:
            return True
    return False


def audit_unreceipted_commits(root, base_sha, head_sha):
    """base..head 里没有异族 VERIFIED 回执、也没有 close-in-time 合入账的非纯文档提交。"""
    root = os.path.abspath(root)
    out = []
    for sha in commit_shas(root, base_sha, head_sha):
        paths, _rng = commit_paths(root, sha)
        if not paths or commit_is_doc(root, sha):
            continue
        if receipt_covers_commit(root, sha) or landed_covers_commit(root, sha):
            continue
        out.append(commit_info(root, sha))
    return out


def verified_record_problem(root, row):
    if not row:
        return "没有完整测试记录"
    allok, d = dims_all_pass(row["dims"])
    if row["verdict"] != "VERIFIED":
        return "最近一条记录是 %s（%s），不是 VERIFIED" % (row["verdict"], row["dims"] or "四维缺")
    if not allok:
        return "四维没有全过：%s" % format_dims(d)
    ui, _ui_declared = resolve_ui(root)
    if not account_ok(row["account"], ui):
        return "最近一条记录没写有效测试账户：%s" % (row.get("account") or "空")
    return ""


def verified_ancestor_rows(root, target_sha):
    rows = []
    for row in read_tsv(root):
        if row.get("verdict") != "VERIFIED" or not (row.get("sha") or "").strip():
            continue
        if is_ancestor(root, row["sha"], target_sha):
            rows.append(row)
    return rows


def verified_ancestor_row(root, target_sha):
    rows = verified_ancestor_rows(root, target_sha)
    return rows[-1] if rows else None


def same_git_commit(root, a, b):
    aa, bb = rev_parse(root, a), rev_parse(root, b)
    return bool(aa and bb and aa == bb)


def effective_waterline_row(root, target_sha):
    """最近一条真覆盖当前验收面的 VERIFIED 水位线；同提交低档记录盖不住所需档位时不当水位线。"""
    rows = verified_ancestor_rows(root, target_sha)
    while rows:
        water = rows[-1]
        prior = None
        for row in reversed(rows[:-1]):
            if not same_git_commit(root, row["sha"], water["sha"]):
                prior = row
                break
        if prior is None:
            return water
        if water.get("tier") not in TIER_ORDER:
            return water   # 档位列写坏：不拿它当水位线悄悄降到旧记录，交回 cmd_gate 按 fail-closed 拦
        plan = compute_required_plan(root, prior["sha"])
        required = plan.get("tier") if plan.get("tier") in TIER_ORDER else "L3"
        have = water.get("tier")
        if TIER_ORDER[have] >= TIER_ORDER[required]:
            return water
        rows = rows[:-1]
    return None


def compute_required_plan(root, base_sha):
    try:
        import impact_chains
        return impact_chains.compute_chains(root, root, base=base_sha)
    except Exception as e:
        return {"tier": "L3", "reason": "分级链路定档跑了异常，Fail-Closed 全量：%s" % e,
                "chains": [], "maps": [], "assertions": [], "peer_shas": {}, "missing_peers": [],
                "doc_only": False, "graph": {"provider": "none", "fresh": False}}


def unreceipted_text(items):
    if not items:
        return ""
    detail = "、".join((x.get("sha", "") + " " + x.get("title", "")).strip() for x in items[:8])
    if len(items) > 8:
        detail += " 等 %d 个" % len(items)
    return "【无回执直推】%s" % detail


def tier_problem(row):
    """档位列 fail-closed：读不到、写坏（l1、带空格、空串、残缺列）一律当无效，绝不默认升成 L3。"""
    if not row:
        return ""
    if row.get("tier") in TIER_ORDER:
        return ""
    raw = row.get("tier_raw")
    shown = repr(raw) if raw != "" else "空"
    return ("完整测试记录档位列无效（%s），按 fail-closed 拦截；请重记一条带合法档位（L1/L2/L3）的记录"
            % shown)


def cmd_gate(root, sha, *, tier="L3", check_direct_push=False):
    """退 (退出码, 原因)：0 放行；1 没过；2 不在 git 仓库里（不算“没有 VERIFIED 水位线”，说清检查的是哪个路径）。"""
    root = os.path.abspath(root)
    if not is_git_repo(root):
        return 2, not_git_repo_text(root)
    if tier != "auto":
        last = status_row(root, sha, None)
        if not last:
            return 1, "没有当前提交 %s 的完整测试记录" % sha
        problem = verified_record_problem(root, last)
        if problem:
            return 1, problem
        bad_tier = tier_problem(last)
        if bad_tier:
            return 1, bad_tier
        have_tier = last.get("tier")
        if TIER_ORDER[have_tier] < TIER_ORDER[tier]:
            return 1, "当前提交 %s 的完整测试记录档位为 %s，低于所需档位 %s；请补跑 fac fulltest --tier %s" % (str(sha)[:12], have_tier, tier, tier)
        if check_direct_push:
            water = verified_ancestor_row(root, sha)
            if water:
                bad = audit_unreceipted_commits(root, water["sha"], sha)
                if bad:
                    return 1, unreceipted_text(bad) + "；要补齐对应档位成品验"
        return 0, ""
    target = rev_parse(root, sha) or sha
    water = effective_waterline_row(root, target)
    if not water:
        return 1, "没有当前提交 %s 或其祖先的完整测试 VERIFIED 水位线" % sha
    bad_tier = tier_problem(water)
    if bad_tier:
        return 1, bad_tier
    base = water["sha"]
    commits = commit_shas(root, base, target)
    nondoc = [c for c in commits if not commit_is_doc(root, c)]
    if not nondoc:
        problem = verified_record_problem(root, water)
        return (1, problem) if problem else (0, "")
    plan = compute_required_plan(root, base)
    required = plan.get("tier") if plan.get("tier") in TIER_ORDER else "L3"
    bad = audit_unreceipted_commits(root, base, target)
    exact = status_row(root, target, None)
    if exact and exact.get("verdict") == "VERIFIED":
        problem = verified_record_problem(root, exact)
        bad_exact_tier = tier_problem(exact)
        have_tier = exact.get("tier")
        if not problem and not bad_exact_tier and TIER_ORDER[have_tier] >= TIER_ORDER[required]:
            return 0, ""
        if bad_exact_tier and not problem:
            problem = bad_exact_tier
    else:
        problem = "主线领先最近一次完整测试水位线 %s，当前提交 %s 还没有 VERIFIED 成品验（需要 %s）" % (base[:12], str(target)[:12], required)
    bits = []
    direct = unreceipted_text(bad)
    if direct:
        bits.append(direct + "；要补齐对应档位成品验")
    bits.append(problem)
    return 1, "；".join(x for x in bits if x)


def resolve_waterline_target(root, base_branch=None):
    branch = (base_branch or "").strip() or config_value(root, "FAC_BASE") or "main"
    if branch.startswith(("origin/", "refs/")):
        ref = branch
    else:
        ref = "origin/" + branch
    if ref_exists(root, ref):
        return ref, rev_parse(root, ref)
    return "HEAD", git_head(root)


def waterline_active(root):
    """成品水位线是否启用：统一归一到 git common-dir 的主检出；只读，绝不落盘。"""
    if not root:
        return False
    root = project_root(root)
    try:
        if os.path.isfile(os.path.join(root, TSV_NAME)) and os.path.getsize(os.path.join(root, TSV_NAME)) > 0:
            return True
    except OSError:
        pass
    if not find_skills(root):
        return False
    try:
        ui, _ui_declared = resolve_ui(root)
    except Exception:
        ui = True
    if ui and _has_design_modules(root):
        return True
    try:
        with open(os.path.join(root, ".factory", "impact.json"), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, UnicodeDecodeError, ValueError):
        return False
    chains = data.get("chains") if isinstance(data, dict) else None
    return isinstance(chains, list) and len(chains) > 0


def waterline_data(root, base_branch=None):
    root = project_root(os.path.abspath(root))
    target_ref, target = resolve_waterline_target(root, base_branch)
    water = effective_waterline_row(root, target) if target else None
    last = water["sha"] if water else ""
    data = {"ahead": False, "active": waterline_active(root), "last_verified_sha": last, "target_sha": target,
            "required_tier": "L3", "unreceipted": [], "reason": ""}
    if not target:
        data.update({"ahead": True, "reason": "目标分支提交取不到，Fail-Closed 按领先水位线处理"})
        return data
    if not water:
        data.update({"ahead": True, "required_tier": "L3",
                     "reason": "没有 %s 祖先链上的完整测试 VERIFIED 水位线" % target_ref})
        return data
    commits = commit_shas(root, last, target)
    nondoc = [c for c in commits if not commit_is_doc(root, c)]
    if not commits:
        data.update({"required_tier": "L1", "reason": "%s 没有领先完整测试水位线" % target_ref})
        return data
    if not nondoc:
        data.update({"required_tier": "L1", "reason": "%s 领先水位线的提交都是纯文档/版本号，放行" % target_ref})
        return data
    plan = compute_required_plan(root, last)
    required = plan.get("tier") if plan.get("tier") in TIER_ORDER else "L3"
    bad = audit_unreceipted_commits(root, last, target)
    reason = "%s 领先完整测试水位线 %s 个非文档提交，需要 %s 成品验" % (target_ref, len(nondoc), required)
    direct = unreceipted_text(bad)
    if direct:
        reason = direct + "；" + reason + "，先补齐对应档位成品验"
    data.update({"ahead": True, "required_tier": required, "unreceipted": bad, "reason": reason})
    return data


def cmd_waterline(root, base_branch=None, as_json=False):
    data = waterline_data(root, base_branch)
    if as_json:
        print(json.dumps(data, ensure_ascii=False, sort_keys=True))
    else:
        print("成品水位线：%s" % ("领先" if data["ahead"] else "未领先"))
        print("最近 VERIFIED：%s" % (data["last_verified_sha"] or "无"))
        print("目标提交：%s" % (data["target_sha"] or "未知"))
        print("需要档位：%s" % data["required_tier"])
        if data["unreceipted"]:
            print(unreceipted_text(data["unreceipted"]))
        if data["reason"]:
            print("原因：%s" % data["reason"])
    return 0


def extract_root(argv):
    out, val = [], None
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--root":
            if i + 1 >= len(argv):
                raise SystemExit(die("--root 后面要跟项目目录", 2))
            val = argv[i + 1]
            i += 2
        elif a.startswith("--root="):
            val = a.split("=", 1)[1]
            i += 1
        else:
            out.append(a)
            i += 1
    return out, val


def main(argv):
    argv, root_opt = extract_root(list(argv))
    p = argparse.ArgumentParser(prog="fac fulltest")
    p.add_argument("--ver", default=None)
    p.add_argument("--account", default=None)
    p.add_argument("--engine", default=None)
    p.add_argument("--tier", default="auto", choices=("auto", "L1", "L2", "L3"))
    p.add_argument("--base", default=None)
    p.add_argument("--dry-run", action="store_true")
    sub = p.add_subparsers(dest="cmd", metavar="{check,status}")
    c = sub.add_parser("check")
    c.add_argument("evdir")
    c.add_argument("--round", required=True)
    c.add_argument("--sha", default=None)
    c.add_argument("--ver", default=None)
    c.add_argument("--account", default=None)
    c.add_argument("--engine", default=None)
    c.add_argument("--must-walk", default=None)
    c.add_argument("--tier", default=None, choices=("L1", "L2", "L3"))
    c.add_argument("--chains", default=None)
    c.add_argument("--peer-shas", default=None)
    c.add_argument("--record", action="store_true")
    c.add_argument("--require-ux", action="store_true")
    c.add_argument("--cli-mode", action="store_true")
    s = sub.add_parser("status")
    s.add_argument("--sha", default=None)
    s.add_argument("--ver", default=None)
    s.add_argument("--json", action="store_true")
    # gate 仅供 fac ready 内部调用，不列进 --help（和 SKILL.md 对外只写 check/status 一致）
    g = sub.add_parser("gate")
    g.add_argument("--sha", required=True)
    g.add_argument("--tier", default="L3", choices=("auto", "L1", "L2", "L3"))
    g.add_argument("--check-direct-push", action="store_true")
    v = sub.add_parser("verify-must-walk")
    v.add_argument("evdir")
    v.add_argument("--must-walk", required=True)
    v.add_argument("--json", action="store_true")
    w = sub.add_parser("waterline")
    w.add_argument("--base", default=None)
    w.add_argument("--json", action="store_true")
    args = p.parse_args(argv)
    root = project_root(root_opt)
    if args.cmd is None:
        return cmd_generate(root, args.ver, args.account, args.engine, args.dry_run, args.tier, args.base)
    if args.cmd == "check":
        return cmd_check(root, args.evdir, args.round, args.sha, args.ver, args.account, args.engine, args.record,
                         args.must_walk, args.tier, args.chains, args.peer_shas, args.require_ux, args.cli_mode)
    if args.cmd == "status":
        return cmd_status(root, args.sha, args.ver, args.json)
    if args.cmd == "gate":
        rc, why = cmd_gate(root, args.sha, tier=args.tier, check_direct_push=args.check_direct_push)
        if rc != 0:
            print(why, file=sys.stderr)
        return rc
    if args.cmd == "verify-must-walk":
        ev = args.evdir
        if not os.path.isabs(ev) and not os.path.isdir(ev) and os.path.isdir(os.path.join(root, ev)):
            ev = os.path.join(root, ev)
        # 命令行点名了 --must-walk：清单不在就拦（fac accept 只在清单存在时才调到这里）；回退到 _ref 副本时按当前 HEAD 核副本的提交号
        res = verify_must_walk(os.path.abspath(ev), args.must_walk, root=root, require_exists=True, sha=git_head(root))
        if args.json:
            print(json.dumps(res, ensure_ascii=False, sort_keys=True))
        else:
            print("必走清单机核：%s" % ("通过" if res["ok"] else "不过"))
            for r in res["reasons"]:
                print("原因：%s" % r)
        return 0 if res["ok"] else 1
    if args.cmd == "waterline":
        return cmd_waterline(root, args.base, args.json)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
