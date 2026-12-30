#!/usr/bin/env python3
"""工厂升版版本化幂等迁移补丁引擎（由 scripts/adopt.py 调用）。

Input:  项目根路径（.factory/、.agents/skills/、.claude/skills/、.agent/skills/、.codegraph/、.git/info/exclude）、
        本机 <FAC_HOME>（factory-local 等）与官方 skill 目录
Output: 版本化迁移注册表检查与幂等安全补丁结果（applied / planned / skipped / blocked / git_add_paths），
        并汇总 scripts/adopt_deep_audit.py 的只读深度体检结果（dormant_features / engine_drift / place_parity / needs_decision / warnings）
Pos:    scripts/adopt.py 的版本化迁移补丁模块；100% 纯标准库、零网络/SSH 阻塞，
        严格分级 fail-closed（safe 迁移幂等无损；manual 开关/架构决策与引擎漂移/远程缺口绝不擅自改写）。
"""
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(HERE)
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import placing  # noqa: E402
try:
    import adopt_deep_audit  # noqa: E402
except ImportError:
    adopt_deep_audit = None

_OFF_VALUES = ("off", "no", "false", "0")
_ON_VALUES = ("on", "yes", "true", "1")


def ver_tuple(ver):
    """与 scripts/adopt.py 同口径的版本比较键：0.15.0-beta.1 < 0.15.0 < 0.16.0-beta.1 < 0.16.0。"""
    m = re.match(r"(\d+)\.(\d+)(?:\.(\d+))?(?:-beta\.(\d+))?", (ver or "").strip())
    if not m:
        return (0, 0, 0, 0, 0)
    base = (int(m.group(1)), int(m.group(2)), int(m.group(3) or 0))
    return base + ((0, int(m.group(4))) if m.group(4) else (1, 0))


def _safe(text):
    return placing.safe_text(str(text if text is not None else ""), False).strip()


def _read_text(path, limit=None):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read() if limit is None else f.read(limit)
    except OSError:
        return ""


def _read_bytes_strict(path):
    """严格按原始字节读文件：仅 FileNotFoundError 视为空；权限拒绝等返回错误，绝不做有损 UTF-8 替换。"""
    try:
        with open(path, "rb") as f:
            return f.read(), ""
    except FileNotFoundError:
        return b"", ""
    except OSError as e:
        return b"", "读取 {} 失败：{}".format(_safe(path), _safe(e))


def _atomic_write_bytes(path, data):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp_path = "%s.%d.%d.tmp" % (path, os.getpid(), time.time_ns())
    try:
        with open(tmp_path, "wb") as f:
            f.write(data)
        os.replace(tmp_path, path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def _kv_file(path):
    out = {}
    for line in _read_text(path).splitlines():
        s = line.strip()
        if s and not s.startswith("#") and "=" in s:
            k, v = (s[7:].strip() if s.startswith("export ") else s).split("=", 1)
            out[k.strip()] = v.strip().strip("'\"")
    return out


def _res(status, summary, actions=None, conflicts=None, fix="", **extra):
    return {"status": status, "summary": summary, "actions": actions or [], "conflicts": conflicts or [], "fix": fix, **extra}
def _apply_res(status, summary, applied=None, planned=None, blocked=None, **extra):
    return {"status": status, "applied": applied or [], "planned": planned or [], "blocked": blocked or [], "summary": summary, **extra}
def _git_run(root, args, timeout_s=5):
    try:
        p = subprocess.run(["git", "-C", root] + list(args), stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, text=True, timeout=timeout_s, stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout or "", p.stderr or ""
    except (OSError, subprocess.SubprocessError) as e:
        return 127, "", str(e)
def _within_root(path, root_real):
    real = os.path.realpath(path)
    return real == root_real or real.startswith(root_real + os.sep)
def _git_is_ignored(root, rel_path):
    return _git_run(root, ["check-ignore", "-q", "--", rel_path])[0] == 0
def _git_is_tracked(root, rel_path):
    return _git_run(root, ["ls-files", "--error-unmatch", "--", rel_path])[0] == 0
def _manual_noop_apply(ctx, dry_run=False):
    return _apply_res("manual", "人工拍板项，不自动修改")
def _mig(mid, since, title, tier, check, apply_fn=_manual_noop_apply, persistent=False, dormant_id=""):
    return {"id": mid, "since": since, "title": title, "tier": tier,
            "persistent": persistent, "dormant_id": dormant_id, "check": check, "apply": apply_fn}
def inspect_engine_drift(fac_home, skill_dir=None):
    return adopt_deep_audit.inspect_engine_drift(fac_home, skill_dir) if adopt_deep_audit else []
def inspect_place_parity(fac_home, skill_dir=None, root=None):
    return adopt_deep_audit.inspect_place_parity(fac_home, skill_dir, root=root) if adopt_deep_audit else []


def is_git_repo(root):
    """核验 root 本身即是 git 仓库根目录（realpath(show-toplevel) == realpath(root)），拒绝普通子目录。"""
    if not root or not os.path.isdir(root):
        return False
    rc, out, _ = _git_run(root, ["rev-parse", "--show-toplevel"])
    top = out.strip() if rc == 0 else ""
    try:
        return bool(top) and os.path.realpath(top) == os.path.realpath(root)
    except OSError:
        return False


def _git_info_exclude_path(root):
    """取真实 common_dir 下的 info/exclude；拒绝 root/.git 为软链，逐级拒绝 info 或 info/exclude 为软链或越出 common_dir。"""
    if os.path.islink(os.path.join(root, ".git")):
        return "", "拒绝写入：.git 是软链接，可能写向仓库外部"
    rc, out, err = _git_run(root, ["rev-parse", "--path-format=absolute", "--git-common-dir"])
    if rc != 0:
        rc, out, err2 = _git_run(root, ["rev-parse", "--git-common-dir"])
        if rc != 0:
            return "", "git rev-parse --git-common-dir 失败：{}".format(_safe(err2 or err)[:160])
        raw = out.strip()
        common_dir = raw if os.path.isabs(raw) else os.path.join(root, raw)
    else:
        common_dir = out.strip()
    if not common_dir:
        return "", "git rev-parse --git-common-dir 返回空"
    common_real = os.path.realpath(common_dir)
    if not os.path.isdir(common_real):
        return "", "git common dir 不存在或不是目录：{}".format(_safe(common_dir))
    info_dir = os.path.join(common_real, "info")
    ex_path = os.path.join(info_dir, "exclude")
    for p, label, want_dir in ((info_dir, ".git/info", True), (ex_path, ".git/info/exclude", False)):
        if os.path.islink(p):
            return "", "拒绝写入：{} 是软链接，可能写向仓库外部".format(label)
        if os.path.exists(p) and (not os.path.isdir(p) if want_dir else os.path.isdir(p)):
            return "", "拒绝写入：{} 类型异常（期望{}）".format(label, "目录" if want_dir else "文件")
        if not _within_root(p, common_real):
            return "", "拒绝写入：{} 真实路径越出 git common dir".format(label)
    return ex_path, ""


def _ensure_exclude_patterns(root, patterns, dry_run=False):
    """幂等向 .git/info/exclude 追加排除规则；按原始字节保留既有非 UTF-8 规则，软链/越界/不可读均 fail-closed。"""
    want = [p.strip() for p in patterns if p and p.strip()]
    if not want:
        return [], ""
    ex_path, err = _git_info_exclude_path(root)
    if err:
        return [], err
    existing_raw, read_err = _read_bytes_strict(ex_path)
    if read_err:
        return [], "拒绝覆写不可读的 exclude 文件（{}）".format(read_err)
    existing = {bline.strip() for bline in existing_raw.splitlines() if bline.strip() and not bline.strip().startswith(b"#")}
    to_add = [p for p in want if p.encode("utf-8") not in existing]
    if not to_add or dry_run:
        return to_add, ""
    prefix = existing_raw + (b"\n" if existing_raw and not existing_raw.endswith(b"\n") else b"")
    new_bytes = prefix + b"".join((p + "\n").encode("utf-8") for p in to_add)
    try:
        _atomic_write_bytes(ex_path, new_bytes)
    except OSError as e:
        return [], "写 {} 失败：{}".format(_safe(ex_path), _safe(e))
    return to_add, ""


def is_factory_local(root, fac_home):
    """与 scripts/fac:factory_local 同口径：检查项目根真实路径是否登记在 <FAC_HOME>/factory-local。"""
    lf = os.path.join(fac_home, "factory-local") if (root and fac_home) else ""
    if not lf or not os.path.isfile(lf):
        return False
    try:
        root_real = os.path.realpath(root)
    except OSError:
        return False
    return any(line.split("\t", 1)[0].strip() == root_real for line in _read_text(lf).splitlines() if line.strip())


def _skill_names(root):
    """返回 (names, blocked_reason)。拒绝 .agents 或 .agents/skills 为软链或越界。"""
    root_real, agents_dir = os.path.realpath(root), os.path.join(root, ".agents")
    skills_dir = os.path.join(agents_dir, "skills")
    if not os.path.exists(skills_dir) and not os.path.islink(skills_dir):
        return [], ""
    if os.path.islink(agents_dir) or os.path.islink(skills_dir):
        return [], ".agents 或 .agents/skills 是软链接，为防止路径逃逸拒绝自动补齐技能软链"
    if not os.path.isdir(skills_dir) or not _within_root(skills_dir, root_real):
        return [], ".agents/skills 不是仓库内真实目录，拒绝自动补齐技能软链"
    try:
        entries = sorted(os.listdir(skills_dir))
    except OSError as e:
        return [], "读取 .agents/skills 失败：{}".format(_safe(e))
    return [n for n in entries if n and not n.startswith(".") and "/" not in n and os.sep not in n
            and not os.path.islink(os.path.join(skills_dir, n)) and os.path.isdir(os.path.join(skills_dir, n))], ""


def _inspect_skill_links(ctx):
    """检查 .agents/skills/* -> .claude/skills/* 与 .agent/skills/* 相对软链与 local 仓 exclude。"""
    root, local_repo = ctx["root"], ctx["is_factory_local"]
    root_real = os.path.realpath(root)
    names, err = _skill_names(root)
    if err:
        return _res("blocked", err, conflicts=[{"path": ".agents/skills", "reason": err}],
                    fix="检查 .agents/skills 目录结构并确保为仓库内真实目录", exclude_patterns=[])
    if not names:
        return _res("skip", "项目无 .agents/skills/* 目录，无需补齐技能软链", exclude_patterns=[])

    actions, conflicts, exclude_patterns = [], [], []
    skills_real = os.path.realpath(os.path.join(root, ".agents", "skills"))
    need_ex = lambda rel: local_repo and ctx["is_git"] and not _git_is_tracked(root, rel) and not _git_is_ignored(root, rel)

    for base in (".claude", ".agent"):
        base_dir = os.path.join(root, base)
        if os.path.islink(base_dir):
            reason = ("{} 是指向仓库外的越界软链接，拒绝触碰" if not _within_root(base_dir, root_real)
                      else "{} 是软链接（固定相对层级可能指向错误位置），拒绝自动写入").format(base)
            conflicts.append({"path": base, "reason": reason})
            continue
        if os.path.exists(base_dir) and not os.path.isdir(base_dir):
            conflicts.append({"path": base, "reason": "{} 已存在非目录文件，拒绝覆盖".format(base)})
            continue

        sdir = os.path.join(base_dir, "skills")
        if os.path.islink(sdir):
            try:
                raw_s = os.readlink(sdir)
            except OSError:
                raw_s = ""
            if not _within_root(sdir, root_real):
                conflicts.append({"path": base + "/skills", "reason": "{}/skills 是指向仓库外的越界软链接，拒绝触碰".format(base)})
            elif not os.path.isabs(raw_s) and os.path.realpath(sdir) == skills_real:
                if need_ex(base + "/skills"):
                    exclude_patterns.append("/" + base + "/skills")
            else:
                conflicts.append({"path": base + "/skills", "reason": "{}/skills 是非标准软链接（{}），拒绝覆盖".format(base, _safe(raw_s))})
            continue
        if os.path.exists(sdir) and not os.path.isdir(sdir):
            conflicts.append({"path": base + "/skills", "reason": "{}/skills 已存在非目录文件，拒绝覆盖".format(base)})
            continue

        for name in names:
            rel_link = "{}/skills/{}".format(base, name)
            link_path, want_target = os.path.join(root, base, "skills", name), "../../.agents/skills/{}".format(name)
            src_real = os.path.realpath(os.path.join(root, ".agents", "skills", name))
            if os.path.islink(link_path):
                try:
                    raw_t = os.readlink(link_path)
                except OSError as e:
                    conflicts.append({"path": rel_link, "reason": "读取软链失败：{}".format(_safe(e))})
                    continue
                if raw_t == want_target:
                    if need_ex(rel_link):
                        exclude_patterns.append("/" + rel_link)
                    continue
                resolved = os.path.realpath(os.path.join(os.path.dirname(link_path), raw_t))
                if resolved == src_real and _within_root(resolved, root_real):
                    actions.append({"kind": "relink", "path": rel_link, "target": want_target, "previous": _safe(raw_t)})
                    if need_ex(rel_link):
                        exclude_patterns.append("/" + rel_link)
                else:
                    conflicts.append({"path": rel_link, "reason": "软链指向非预期目标（{}），可能越界或为用户自定义链接，拒绝覆盖".format(_safe(raw_t))})
                continue
            if os.path.exists(link_path):
                conflicts.append({"path": rel_link, "reason": "已存在非软链实体目录/文件，拒绝覆盖（请手动确认后处理）"})
                continue
            actions.append({"kind": "symlink", "path": rel_link, "target": want_target})
            if need_ex(rel_link):
                exclude_patterns.append("/" + rel_link)

    dedup_ex = list(dict.fromkeys(exclude_patterns))
    if dedup_ex and ctx["is_git"]:
        ex_path, ex_err = _git_info_exclude_path(root)
        if ex_err:
            conflicts.append({"path": ".git/info/exclude", "reason": ex_err})
            dedup_ex = []
        else:
            ex_raw, read_err = _read_bytes_strict(ex_path)
            if read_err:
                conflicts.append({"path": ".git/info/exclude", "reason": "拒绝覆写不可读的 exclude 文件（{}）".format(read_err)})
                dedup_ex = []
            else:
                ex_lines = {x.strip() for x in ex_raw.splitlines() if x.strip() and not x.strip().startswith(b"#")}
                keep_ex = []
                for p in dedup_ex:
                    if p.encode("utf-8") in ex_lines:
                        conflicts.append({"path": p.lstrip("/"), "reason": ".git/info/exclude 已有 {} 但仍未被 git 忽略（可能被 .gitignore 反排除规则覆盖）".format(p)})
                    else:
                        keep_ex.append(p)
                dedup_ex = keep_ex

    if conflicts and not actions and not dedup_ex:
        status, summary = "blocked", "发现 {} 处技能软链冲突/越界保护拦截，拒绝自动覆盖".format(len(conflicts))
    elif actions or dedup_ex:
        status = "needed"
        parts = ([p for p in (
            "补齐 {} 条相对软链".format(len(actions)) if actions else "",
            "同步 {} 条 local 仓排除规则至 .git/info/exclude".format(len(dedup_ex)) if dedup_ex else "",
            "另有 {} 处冲突保留不动".format(len(conflicts)) if conflicts else "",
        ) if p])
        summary = "；".join(parts)
    else:
        status, summary = "ok", "全部 {} 个技能的 .claude/.agent 相对软链已对齐".format(len(names))

    fix = ("运行 fac adopt --patch 补齐安全相对软链" if status == "needed"
           else ("先手动处理冲突/越界软链后再运行 fac adopt --patch" if status == "blocked" else ""))
    return _res(status, summary, actions=actions, conflicts=conflicts, fix=fix, exclude_patterns=dedup_ex)


def _apply_skill_links(ctx, dry_run=False):
    chk = _inspect_skill_links(ctx)
    actions, conflicts, exclude_patterns = chk["actions"], list(chk["conflicts"]), chk["exclude_patterns"]
    if dry_run:
        planned = (["{} -> {}".format(a["path"], a["target"]) for a in actions]
                   + [".git/info/exclude += {}".format(p) for p in exclude_patterns])
        return _apply_res(chk["status"], chk["summary"], planned=planned, blocked=conflicts, git_add_paths=[])

    root, root_real = ctx["root"], os.path.realpath(ctx["root"])
    applied, git_add_paths = [], []
    for a in actions:
        rel_link, target = a["path"], a["target"]
        link_path = os.path.join(root, rel_link)
        parent = os.path.dirname(link_path)
        base_dir = os.path.dirname(parent)
        try:
            # 严格在 os.makedirs(parent) 之前核验软链与 _within_root，防止沿软链在仓外建目录
            if os.path.islink(base_dir) or os.path.islink(parent) or not _within_root(parent, root_real):
                conflicts.append({"path": rel_link, "reason": "父目录为软链或真实路径越出仓库根，拒绝写入"})
                continue
            os.makedirs(parent, exist_ok=True)
            if os.path.islink(parent) or not _within_root(parent, root_real):
                conflicts.append({"path": rel_link, "reason": "父目录真实路径越出仓库根，拒绝写入"})
                continue
            if a["kind"] == "relink":
                if not os.path.islink(link_path):
                    conflicts.append({"path": rel_link, "reason": "目标状态已变化为非软链，拒绝覆盖"})
                    continue
                os.unlink(link_path)
            elif os.path.lexists(link_path):
                conflicts.append({"path": rel_link, "reason": "目标路径已存在，拒绝覆盖"})
                continue
            os.symlink(target, link_path)
            applied.append("{} -> {}".format(rel_link, target))
            if not ctx["is_factory_local"] and ctx["is_git"] and not _git_is_ignored(root, rel_link):
                git_add_paths.append(rel_link)
        except OSError as e:
            conflicts.append({"path": rel_link, "reason": "创建软链失败（权限或文件系统限制）：{}".format(_safe(e))})

    if exclude_patterns and ctx["is_git"]:
        added, ex_err = _ensure_exclude_patterns(root, exclude_patterns, dry_run=False)
        if ex_err:
            conflicts.append({"path": ".git/info/exclude", "reason": ex_err})
        else:
            applied.extend(".git/info/exclude += {}".format(p) for p in added)
            for p in exclude_patterns:
                rel = p.lstrip("/")
                if not _git_is_ignored(root, rel):
                    conflicts.append({"path": rel, "reason": "已写入 .git/info/exclude 但 {} 仍未被 git 忽略（可能被 .gitignore 反排除规则覆盖）".format(rel)})

    status = "blocked" if conflicts else ("applied" if applied else chk["status"])
    summary = ("已应用 {} 项{}".format(len(applied), "，另有 {} 项冲突被拦截".format(len(conflicts)) if conflicts else "")
               if applied else chk["summary"])
    return _apply_res(status, summary, applied=applied, blocked=conflicts, git_add_paths=git_add_paths)


def _inspect_codegraph_exclude(ctx):
    root = ctx["root"]
    cg_path = os.path.join(root, ".codegraph")
    if not os.path.lexists(cg_path):
        return _res("skip", "仓库无 .codegraph/，跳过排除项检查")
    if os.path.islink(cg_path) and not _within_root(cg_path, os.path.realpath(root)):
        return _res("blocked", ".codegraph 是指向仓库外的越界软链，拒绝自动修改",
                    conflicts=[{"path": ".codegraph", "reason": "越界软链，拒绝自动处理"}], fix="检查 .codegraph 链接指向")
    if not ctx["is_git"]:
        return _res("skip", "非 git 仓库，跳过 .git/info/exclude 检查")
    if _git_is_ignored(root, ".codegraph/"):
        return _res("ok", ".codegraph/ 已被 git 忽略（.gitignore 或 .git/info/exclude）")
    ex_path, err = _git_info_exclude_path(root)
    if err:
        return _res("blocked", err, conflicts=[{"path": ".git/info/exclude", "reason": err}],
                    fix="检查 .git/info/exclude（禁止为软链或指向仓外）")
    ex_raw, read_err = _read_bytes_strict(ex_path)
    if read_err:
        msg = "拒绝覆写不可读的 exclude 文件（{}）".format(read_err)
        return _res("blocked", msg, conflicts=[{"path": ".git/info/exclude", "reason": msg}],
                    fix="检查并修复 .git/info/exclude 文件读权限后再运行 fac adopt --patch")
    lines = {x.strip() for x in ex_raw.splitlines() if x.strip() and not x.strip().startswith(b"#")}
    if lines & {b".codegraph/", b"/.codegraph/", b".codegraph"}:
        msg = ".git/info/exclude 已包含 .codegraph/ 但仍未被 git 忽略（可能被 .gitignore 中的反排除规则覆盖）"
        return _res("blocked", msg, conflicts=[{"path": ".codegraph/", "reason": msg}],
                    fix="检查 .gitignore 中是否有 !/.codegraph/ 等反排除规则，调整后再运行 fac adopt --patch")
    return _res("needed", "存在 .codegraph/ 但未排除，建议写入 .git/info/exclude",
                actions=[{"kind": "exclude", "pattern": ".codegraph/"}],
                fix="运行 fac adopt --patch 自动向 .git/info/exclude 补写 .codegraph/")


def _apply_codegraph_exclude(ctx, dry_run=False):
    chk = _inspect_codegraph_exclude(ctx)
    if chk["status"] != "needed":
        return _apply_res(chk["status"], chk["summary"], blocked=list(chk["conflicts"]))
    if dry_run:
        return _apply_res("needed", chk["summary"], planned=[".git/info/exclude += .codegraph/"])
    added, err = _ensure_exclude_patterns(ctx["root"], [".codegraph/"], dry_run=False)
    if err:
        return _apply_res("blocked", err, blocked=[{"path": ".git/info/exclude", "reason": err}])
    applied = [".git/info/exclude += {}".format(p) for p in added]
    if not _git_is_ignored(ctx["root"], ".codegraph/"):
        msg = "已写入 .git/info/exclude 但 .codegraph/ 仍未被 git 忽略（可能被 .gitignore 反排除规则覆盖）"
        return _apply_res("blocked", msg, applied=applied, blocked=[{"path": ".codegraph/", "reason": msg}])
    return _apply_res("applied" if applied else "ok", "已将 .codegraph/ 写入 .git/info/exclude" if applied else "无需变更", applied=applied)


def _has_ui_assets(root):
    design_dir = os.path.join(root, ".factory", "design")
    if os.path.isdir(design_dir):
        try:
            for name in sorted(os.listdir(design_dir)):
                mod = os.path.join(design_dir, name)
                if not name.startswith(".") and os.path.isdir(mod) and any(
                    os.path.isfile(os.path.join(mod, f)) for f in ("tokens.json", "tokens.css")
                ):
                    return ".factory/design/{}/tokens.*".format(name)
        except OSError:
            pass
    return next((r for r in (".factory/ui.tsv", ".factory/ui-host.json") if os.path.isfile(os.path.join(root, r))), "")


def _inspect_ui_design_dormant(ctx):
    root = ctx["root"]
    cfg = _kv_file(os.path.join(root, ".factory", "config"))
    if str(cfg.get("FAC_UI", "")).strip().lower() in _OFF_VALUES:
        return _res("skip", "FAC_UI=no，非界面项目跳过")
    asset = _has_ui_assets(root)
    if not asset:
        return _res("skip", "尚未建界面设计资产，跳过空转检测")
    design_flag = str(cfg.get("FAC_UI_DESIGN", "")).strip().lower()
    if design_flag in _OFF_VALUES:
        return _res("needed", "已存在界面设计资产（{}），但 .factory/config 中 FAC_UI_DESIGN={} 处于关闭状态（开关空转）".format(asset, design_flag),
                    fix="如需启用界面严格设计闸，请用户确认后将 .factory/config 改为 FAC_UI_DESIGN=on（或移除 FAC_UI_DESIGN=off）")
    return _res("ok", "界面设计资产与 FAC_UI_DESIGN 开关状态一致")


def _inspect_impact_chains(ctx):
    impact_path = os.path.join(ctx["root"], ".factory", "impact.json")
    if not os.path.isfile(impact_path):
        return _res("skip", "无 .factory/impact.json，交由基础缺口审计处理")
    try:
        cfg = json.loads(_read_text(impact_path))
    except ValueError:
        return _res("skip", ".factory/impact.json 不可解析，交由基础缺口审计处理")
    if not isinstance(cfg, dict):
        return _res("skip", ".factory/impact.json 不是 JSON 对象")
    chains = cfg.get("chains")
    if isinstance(chains, list) and chains:
        return _res("ok", ".factory/impact.json 已配置 {} 条 chains 分级链路".format(len(chains)))
    return _res("needed", ".factory/impact.json 缺少 0.14 分级链路字段 chains（验收将默认回退全量 L3）",
                fix="按项目核心用户链路在 .factory/impact.json 中补充 chains/leaf_ui_paths 启用 L1/L2/L3 增量分级验收")


def _inspect_split_bypass_lock(ctx):
    cfg_path = os.path.join(ctx["root"], ".factory", "config")
    if not os.path.isfile(cfg_path):
        return _res("skip", "无 .factory/config，跳过拆活绕闸锁检查")
    cfg = _kv_file(cfg_path)
    if str(cfg.get("FAC_SPLIT_GATE", "")).strip().lower() in _OFF_VALUES:
        return _res("skip", "项目显式设 FAC_SPLIT_GATE=off，跳过绕闸锁检查")
    raw = str(cfg.get("FAC_SPLIT_ALLOW_BYPASS", "")).strip().lower()
    if raw:
        msg = ("用户已显式拍板允许绕过拆活硬闸（FAC_SPLIT_ALLOW_BYPASS={}）" if raw in _ON_VALUES
               else "拆活硬闸已锁死绕过（FAC_SPLIT_ALLOW_BYPASS={}）").format(raw)
        return _res("ok", msg)
    return _res("needed", ".factory/config 未显式配置 FAC_SPLIT_ALLOW_BYPASS（默认允许任务书头部绕过拆活硬闸）",
                fix="如希望明确拍板，请在 .factory/config 写入 FAC_SPLIT_ALLOW_BYPASS=off（锁死）或 on（放行）")


# 版本化迁移注册表：按 (ver_tuple(since), id) 确定性排序。
# safe=无损幂等可自动执行；manual=只报不改，persistent=False 的选配建议仅跨版本首次提醒一次。
MIGRATIONS = sorted([
    _mig("0.14.0-impact-chains", "0.14.0", "impact.json 分级链路 chains 配置", "manual",
         _inspect_impact_chains, persistent=False, dormant_id="impact_no_chains"),
    _mig("0.15.0-codegraph-exclude", "0.15.0", ".codegraph/ 写入 .git/info/exclude", "safe",
         _inspect_codegraph_exclude, _apply_codegraph_exclude),
    _mig("0.15.0-ui-design-dormant", "0.15.0", "界面设计资产与 FAC_UI_DESIGN 开关一致性", "manual",
         _inspect_ui_design_dormant, persistent=True, dormant_id="ui_design_off"),
    _mig("0.15.0-split-bypass-lock", "0.15.0", "拆活硬闸 FAC_SPLIT_ALLOW_BYPASS 锁死状态", "manual",
         _inspect_split_bypass_lock, persistent=False, dormant_id="split_bypass_unlocked"),
    _mig("0.16.0-skill-links", "0.16.0", ".agents/skills/* 相对软链同步至 .claude/.agent", "safe",
         _inspect_skill_links, _apply_skill_links),
], key=lambda m: (ver_tuple(m["since"]), m["id"]))


def make_context(root, fac_home, skill_dir=None, synced_version=None):
    abs_root = os.path.abspath(os.path.expanduser(root))
    if synced_version is None:
        synced_version = _read_text(os.path.join(abs_root, ".factory", "pump", "synced-version")).strip()
    return {
        "root": abs_root, "fac_home": fac_home, "skill_dir": skill_dir or SKILL_DIR,
        "is_git": is_git_repo(abs_root), "is_factory_local": is_factory_local(abs_root, fac_home),
        "synced_version": synced_version,
    }


def inspect_all(root, fac_home, skill_dir=None, synced_version=None):
    """只读执行全量版本化迁移检查与三类深度体检（零写盘、零网络/SSH）。"""
    ctx = make_context(root, fac_home, skill_dir, synced_version=synced_version)
    synced = ctx["synced_version"]
    synced_t = ver_tuple(synced) if synced else None
    migrations, dormant, needs_decision, warnings = [], [], [], []
    safe_patch_count = 0

    for mig in MIGRATIONS:
        res = mig["check"](ctx)
        status, summary, fix = res["status"], _safe(res.get("summary", "")), _safe(res.get("fix", ""))
        if (mig["tier"] == "manual" and not mig.get("persistent", False)
                and status == "needed" and synced_t is not None and synced_t >= ver_tuple(mig["since"])):
            status = "acknowledged"
            summary = "项目已对齐 {}（≥ {}），选配建议已确认不再重复提醒".format(_safe(synced), mig["since"])
            fix = ""

        entry = {"id": mig["id"], "since": mig["since"], "title": mig["title"],
                 "tier": mig["tier"], "status": status, "summary": summary, "fix": fix}
        if res.get("conflicts"):
            entry["conflicts"] = [{"path": _safe(c.get("path", "")), "reason": _safe(c.get("reason", ""))} for c in res["conflicts"]]
            for c in entry["conflicts"]:
                warnings.append({"kind": "migration_conflict", "migration": mig["id"], "path": c["path"],
                                 "detail": "[{}] {}：{}".format(mig["id"], c["path"], c["reason"]), "suggestion": fix})
        migrations.append(entry)
        if mig["tier"] == "safe" and status == "needed":
            safe_patch_count += 1
        elif mig["tier"] == "manual" and status == "needed":
            d_item = {"id": mig.get("dormant_id") or mig["id"], "migration": mig["id"], "since": mig["since"],
                      "title": mig["title"], "detail": summary, "suggestion": fix, "tier": "manual"}
            dormant.append(d_item)
            needs_decision.append(d_item)

    engine_drift = inspect_engine_drift(fac_home, ctx["skill_dir"])
    place_parity = inspect_place_parity(fac_home, ctx["skill_dir"], root=ctx["root"])
    warnings.extend(engine_drift)
    warnings.extend(place_parity)
    return {
        "is_git": ctx["is_git"], "is_factory_local": ctx["is_factory_local"],
        "migrations": migrations, "dormant_features": dormant, "engine_drift": engine_drift,
        "place_parity": place_parity, "needs_decision": needs_decision, "warnings": warnings,
        "safe_patch_count": safe_patch_count,
    }


def run_patches(root, fac_home, skill_dir=None, dry_run=False, synced_version=None):
    """按版本顺序执行全部 tier=='safe' 幂等迁移补丁；tier=='manual' 只汇报绝不自动篡改。"""
    ctx = make_context(root, fac_home, skill_dir, synced_version=synced_version)
    applied, planned, skipped, blocked, git_add_paths = [], [], [], [], []
    for mig in MIGRATIONS:
        if mig["tier"] != "safe":
            continue
        res = mig["apply"](ctx, dry_run=dry_run)
        applied.extend({"id": mig["id"], "since": mig["since"], "title": mig["title"], "action": _safe(a)} for a in res.get("applied") or [])
        planned.extend({"id": mig["id"], "since": mig["since"], "title": mig["title"], "action": _safe(a)} for a in res.get("planned") or [])
        blocked.extend({"id": mig["id"], "since": mig["since"], "title": mig["title"],
                        "path": _safe(b.get("path", "")), "reason": _safe(b.get("reason", ""))} for b in res.get("blocked") or [])
        for gp in res.get("git_add_paths") or []:
            if gp not in git_add_paths:
                git_add_paths.append(gp)
        if not res.get("applied") and not res.get("planned") and not res.get("blocked"):
            skipped.append({"id": mig["id"], "since": mig["since"], "title": mig["title"],
                            "status": res.get("status", "ok"), "summary": _safe(res.get("summary", ""))})

    post = inspect_all(root, fac_home, ctx["skill_dir"], synced_version=ctx["synced_version"])
    return {
        "is_git": ctx["is_git"], "is_factory_local": ctx["is_factory_local"], "dry_run": bool(dry_run),
        "applied": applied, "planned": planned, "skipped": skipped, "blocked": blocked,
        "git_add_paths": git_add_paths, "migrations": post["migrations"], "dormant_features": post["dormant_features"],
        "engine_drift": post["engine_drift"], "place_parity": post["place_parity"],
        "needs_decision": post["needs_decision"], "warnings": post["warnings"],
        "safe_patch_count": post["safe_patch_count"],
    }
