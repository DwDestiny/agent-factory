#!/usr/bin/env python3
"""完整测试：大版本发版前、结束工厂任务前、用户说「完整测试」时，调项目验收 skill，用专用测试账户走遍全流程。

Input:  项目根（缺省当前 git 仓库）；--ver/--account/--engine/--dry-run；
        fulltest check <证据目录> --round <令牌> [--sha/--ver/--account/--engine] [--record]；
        fulltest status [--sha/--ver] [--json]。
Output: 任务书写到 _tmp/factory/fulltest/brief.md（默认走 fac add 入队；--dry-run 只打印/落盘不入队）；
        核验结果写 _tmp/factory/fulltest.tsv（ts、ver、sha、engine、verdict、dims、account、evidence_dir）。
Pos:     scripts/fac 的 fulltest 分支调用；任务书模板在 assets/examples/brief-fulltest.md。
"""
import argparse
import glob
import json
import os
import re
import subprocess
import sys

DIMS = ("能通", "能用", "好用", "好看")
VERDICTS = ("VERIFIED", "NOT_VERIFIED", "INCONCLUSIVE")
TSV_NAME = os.path.join("_tmp", "factory", "fulltest.tsv")
BRIEF_REL = os.path.join("_tmp", "factory", "fulltest", "brief.md")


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
    base = os.path.abspath(explicit) if explicit else None
    cmd = ["git"] + (["-C", base] if base else []) + ["rev-parse", "--path-format=absolute", "--git-common-dir"]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        if r.returncode == 0 and r.stdout.strip():
            gd = r.stdout.strip().rstrip("/") or r.stdout.strip()
            if os.path.basename(gd) == ".git":
                parent = os.path.dirname(gd)
                if parent:
                    return os.path.abspath(parent)
            parent = os.path.dirname(gd)
            return os.path.abspath(parent if parent else gd)
    except (OSError, subprocess.SubprocessError):
        pass
    return base or os.path.abspath(os.getcwd())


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


def resolve_ui(root):
    v = config_value(root, "FAC_UI").lower()
    if v == "no":
        return False, True
    if v == "yes":
        return True, True
    return True, False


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


def cmd_generate(root, ver, account, engine, dry_run):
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
    acc = resolve_account(root, account)
    if not acc and not ui:
        acc = "本地临时夹具"
        print("提示：纯命令行项目（FAC_UI=no）没写测试账户，本次按“本地临时夹具”记；建议在 .factory/config 写 FAC_TEST_ACCOUNT=<测试账号或夹具说明>", file=sys.stderr)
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
    skill_rel = [os.path.relpath(s, root).replace(os.sep, "/") for s in skills]
    tpl, tpl_path = load_template()
    if not tpl:
        return die("任务书模板读不到：%s" % tpl_path, 2)
    engine_line = ("引擎：%s 完整测试点名" % engine) if engine else ""
    ui_need = "界面验收" if ui else "无界面"
    if ui:
        ui_note = "界面：有界面（FAC_UI=yes）；「好看」按真实页面核布局、文字、空态/错态，截图留证。"
    else:
        ui_note = "界面：无界面（FAC_UI=no，纯命令行项目）；「好看」核终端排版可读性（对齐、长行、乱码、报错和提示是否清楚），不按网页截图验。"
    body = tpl
    repl = {
        "VER": ver,
        "SHA": sha,
        "ACCOUNT": acc,
        "SKILLS": "、".join(skill_rel),
        "MAPS": "\n".join("- " + m for m in maps),
        "ENGINE_LINE": engine_line,
        "UI_NEED": ui_need,
        "UI_NOTE": ui_note,
    }
    for k, v in repl.items():
        body = body.replace("{{" + k + "}}", v)
    if not body.endswith("\n"):
        body += "\n"
    path = os.path.join(root, BRIEF_REL)
    write_atomic(path, body)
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
    rows = []
    for line in read_text(os.path.join(root, TSV_NAME)).splitlines():
        line = line.rstrip("\r")
        if not line.strip():
            continue
        c = line.split("\t")
        if len(c) < 8:
            c += [""] * (8 - len(c))
        rows.append({
            "ts": c[0], "ver": c[1], "sha": c[2], "engine": c[3],
            "verdict": c[4], "dims": c[5], "account": c[6], "evidence_dir": c[7],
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


def cmd_check(root, evdir, round_tok, sha, ver, account, engine, record):
    root = os.path.abspath(root)
    ev = evdir
    if not os.path.isabs(ev) and not os.path.isdir(ev) and os.path.isdir(os.path.join(root, ev)):
        ev = os.path.join(root, ev)
    ev = os.path.abspath(ev)
    ui, _ui_declared = resolve_ui(root)
    res = check_verdict(ev, round_tok, account or "", config_value(root, "FAC_TEST_ACCOUNT"), ui)
    sha = (sha or "").strip() or git_head(root)
    ver = (ver or "").strip() or current_version(root)
    account = res.get("account", "")
    engine = (engine or "").strip()
    dims_str = format_dims(res["dims"])
    print("完整测试核验：%s" % res["verdict"])
    if res["raw"] and res["raw"] != res["verdict"]:
        print("首行写的是 %s，按机器核验降级为 %s" % (res["raw"], res["verdict"]))
    print("轮次：%s（%s）" % (round_tok, "匹配" if res["token_ok"] else "不匹配"))
    print("体检：%s（%s）" % (field_value(read_text(res["vf"]), "体检") or "没写", "0" if res["check_ok"] else "不是 0"))
    print("证据：%s 份" % res["evidence"])
    for d in DIMS:
        st = res["dims"].get(d, "缺")
        note = (res.get("notes") or {}).get(d, "")
        print("%s：%s%s" % (d, st, ("（%s）" % note[2:].strip("，,：:。；; ")) if note and note not in ("过", "不过") and note.startswith(("过", "不过")) else ""))
    print("提交：%s" % (sha or "未知"))
    print("版本：%s" % (ver or "未知"))
    print("测试账号：%s" % (account or "未提供"))
    print("证据目录：%s" % ev)
    if res["why"]:
        print("原因：%s" % res["why"])
    if record:
        p = os.path.join(root, TSV_NAME)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        def clean(x):
            return re.sub(r"\s+", " ", str(x or "").replace("\t", " ")).strip()
        row = "\t".join([clean(res_ts()), clean(ver), clean(sha), clean(engine), clean(res["verdict"]), clean(dims_str), clean(account), clean(ev)])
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


def cmd_status(root, sha_arg, ver_arg, as_json):
    root = os.path.abspath(root)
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
        if row and row["ts"]:
            print("记录时间：%s" % row["ts"])
    return 0 if passed else 1


def cmd_gate(root, sha):
    root = os.path.abspath(root)
    last = status_row(root, sha, None)
    if not last:
        return 1, "没有当前提交 %s 的完整测试记录" % sha
    allok, d = dims_all_pass(last["dims"])
    if last["verdict"] != "VERIFIED":
        return 1, "最近一条记录是 %s（%s），不是 VERIFIED" % (last["verdict"], last["dims"] or "四维缺")
    if not allok:
        return 1, "四维没有全过：%s" % format_dims(d)
    ui, _ui_declared = resolve_ui(root)
    if not account_ok(last["account"], ui):
        return 1, "最近一条记录没写有效测试账户：%s" % (last["account"] or "空")
    return 0, ""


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
    p.add_argument("--dry-run", action="store_true")
    sub = p.add_subparsers(dest="cmd", metavar="{check,status}")
    c = sub.add_parser("check")
    c.add_argument("evdir")
    c.add_argument("--round", required=True)
    c.add_argument("--sha", default=None)
    c.add_argument("--ver", default=None)
    c.add_argument("--account", default=None)
    c.add_argument("--engine", default=None)
    c.add_argument("--record", action="store_true")
    s = sub.add_parser("status")
    s.add_argument("--sha", default=None)
    s.add_argument("--ver", default=None)
    s.add_argument("--json", action="store_true")
    # gate 仅供 fac ready 内部调用，不列进 --help（和 SKILL.md 对外只写 check/status 一致）
    g = sub.add_parser("gate")
    g.add_argument("--sha", required=True)
    args = p.parse_args(argv)
    root = project_root(root_opt)
    if args.cmd is None:
        return cmd_generate(root, args.ver, args.account, args.engine, args.dry_run)
    if args.cmd == "check":
        return cmd_check(root, args.evdir, args.round, args.sha, args.ver, args.account, args.engine, args.record)
    if args.cmd == "status":
        return cmd_status(root, args.sha, args.ver, args.json)
    if args.cmd == "gate":
        rc, why = cmd_gate(root, args.sha)
        if rc != 0:
            print(why, file=sys.stderr)
        return 0 if rc == 0 else 1
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
