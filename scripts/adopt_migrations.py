#!/usr/bin/env python3
"""工厂升版版本化迁移补丁与深度体检（由 scripts/adopt.py 调用）。

Input:  项目根路径（.factory/、.agents/skills/、.claude/skills/、.agent/skills/、.codegraph/、.git/info/exclude）、
        本机 <FAC_HOME>（config、places、hosts、factory-local、engines/、probe/*）、官方 skill 目录（scripts/engines/）
Output: 版本化迁移注册表检查与幂等安全补丁结果（applied / planned / skipped / blocked），
        以及只读深度体检结果（dormant_features / engine_drift / place_parity / needs_decision / warnings）
Pos:    scripts/adopt.py 的迁移补丁与深度体检引擎；100% 纯标准库、只读复用 probe 缓存不触发 SSH/网络，
        严格分级 fail-closed（safe 迁移幂等无损；manual 开关/架构决策与引擎漂移/远程缺口绝不擅自改写）。
"""
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(HERE)
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import placing  # noqa: E402

_OFF_VALUES = ("off", "no", "false", "0")
_ON_VALUES = ("on", "yes", "true", "1")
_TYPE_RE = re.compile(r"[a-z0-9][a-z0-9_.-]*")
_PLACE_BUILTIN_TYPES = ("local", "host", "shared", "batch", "ci")
_CLI_LINE_RE = re.compile(r"^\s*#\s*用的命令[：:]\s*([A-Za-z0-9._-]+)\s*$")
_SAME_FAMILY_RE = re.compile(r"^\s*#\s*同一家[：:]\s*([A-Za-z0-9._-]+)\s*$")
_CHARGE_LINE_RE = re.compile(r"^\s*#\s*收费[：:]\s*\S+", re.M)
_HELPER_ENGINE_FILES = frozenset((
    "engine-lib.sh",
    "fac-path.sh",
    "git-guard.sh",
    "engine-classify.py",
    "engine-prompt.py",
    "engine-relay.py",
    "opencode-run.py",
))


def ver_tuple(ver):
    """与 scripts/adopt.py 同口径的版本比较键：0.15.0-beta.1 < 0.15.0 < 0.16.0-beta.1 < 0.16.0。"""
    s = (ver or "").strip()
    m = re.match(r"(\d+)\.(\d+)(?:\.(\d+))?(?:-beta\.(\d+))?", s)
    if not m:
        return (0, 0, 0, 0, 0)
    base = (int(m.group(1)), int(m.group(2)), int(m.group(3) or 0))
    if m.group(4):
        return base + (0, int(m.group(4)))
    return base + (1, 0)


def _safe(text):
    return placing.safe_text(str(text if text is not None else ""), False).strip()


def _read_text(path, limit=None):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read() if limit is None else f.read(limit)
    except OSError:
        return ""


def _read_text_strict(path):
    """严格读文本：仅 FileNotFoundError 视为空；权限拒绝等其他 OSError 返回错误，防止覆盖擦除既有文件内容。"""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read(), ""
    except FileNotFoundError:
        return "", ""
    except OSError as e:
        return "", "读取 {} 失败：{}".format(_safe(path), _safe(e))


def _atomic_write(path, text):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp_path = "%s.%d.%d.tmp" % (path, os.getpid(), time.time_ns())
    try:
        with open(tmp_path, "w", encoding="utf-8") as f:
            f.write(text)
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
        if not s or s.startswith("#") or "=" not in s:
            continue
        if s.startswith("export "):
            s = s[7:].strip()
        k, v = s.split("=", 1)
        out[k.strip()] = v.strip().strip("'\"")
    return out


def _git_run(root, args, timeout_s=5):
    try:
        p = subprocess.run(
            ["git", "-C", root] + list(args),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout_s,
            stdin=subprocess.DEVNULL,
        )
        return p.returncode, p.stdout or "", p.stderr or ""
    except (OSError, subprocess.SubprocessError) as e:
        return 127, "", str(e)


def is_git_repo(root):
    if not root or not os.path.isdir(root):
        return False
    rc, out, _ = _git_run(root, ["rev-parse", "--is-inside-work-tree"])
    return rc == 0 and out.strip().lower() == "true"


def _git_info_exclude_path(root):
    rc, out, err = _git_run(root, ["rev-parse", "--git-path", "info/exclude"])
    if rc != 0:
        return "", "git rev-parse --git-path info/exclude 失败：{}".format(_safe(err)[:160])
    rel = out.strip()
    if not rel:
        return "", "git rev-parse --git-path info/exclude 返回空"
    full = rel if os.path.isabs(rel) else os.path.join(root, rel)
    return full, ""


def _git_is_ignored(root, rel_path):
    rc, _, _ = _git_run(root, ["check-ignore", "-q", "--", rel_path])
    return rc == 0


def _git_is_tracked(root, rel_path):
    rc, _, _ = _git_run(root, ["ls-files", "--error-unmatch", "--", rel_path])
    return rc == 0


def _ensure_exclude_patterns(root, patterns, dry_run=False):
    """幂等向 .git/info/exclude 追加排除规则；不可读已有文件时 fail-closed 绝不覆盖。返回 (added_patterns, error_msg)。"""
    want = [p.strip() for p in patterns if p and p.strip()]
    if not want:
        return [], ""
    ex_path, err = _git_info_exclude_path(root)
    if err:
        return [], err
    existing_raw, read_err = _read_text_strict(ex_path)
    if read_err:
        return [], "拒绝覆写不可读的 exclude 文件（{}）".format(read_err)
    lines = existing_raw.splitlines()
    existing = {line.strip() for line in lines if line.strip() and not line.strip().startswith("#")}
    to_add = [p for p in want if p not in existing]
    if not to_add:
        return [], ""
    if dry_run:
        return to_add, ""
    new_lines = list(lines) + to_add
    try:
        _atomic_write(ex_path, "\n".join(new_lines) + "\n")
    except OSError as e:
        return [], "写 {} 失败：{}".format(_safe(ex_path), _safe(e))
    return to_add, ""


def is_factory_local(root, fac_home):
    """与 scripts/fac:factory_local 同口径：检查项目根真实路径是否登记在 <FAC_HOME>/factory-local。"""
    if not root or not fac_home:
        return False
    lf = os.path.join(fac_home, "factory-local")
    if not os.path.isfile(lf):
        return False
    try:
        root_real = os.path.realpath(root)
    except OSError:
        return False
    for line in _read_text(lf).splitlines():
        if not line.strip():
            continue
        first = line.split("\t", 1)[0].strip()
        if first and first == root_real:
            return True
    return False


def _within_root(path, root_real):
    real = os.path.realpath(path)
    return real == root_real or real.startswith(root_real + os.sep)


def _skill_names(root):
    """返回 (names, blocked_reason)。拒绝 .agents 或 .agents/skills 为软链或越界。"""
    root_real = os.path.realpath(root)
    agents_dir = os.path.join(root, ".agents")
    skills_dir = os.path.join(agents_dir, "skills")
    if not os.path.exists(skills_dir) and not os.path.islink(skills_dir):
        return [], ""
    if os.path.islink(agents_dir) or os.path.islink(skills_dir):
        return [], ".agents 或 .agents/skills 是软链接，为防止路径逃逸拒绝自动补齐技能软链"
    if not os.path.isdir(skills_dir) or not _within_root(skills_dir, root_real):
        return [], ".agents/skills 不是仓库内真实目录，拒绝自动补齐技能软链"
    names = []
    try:
        entries = sorted(os.listdir(skills_dir))
    except OSError as e:
        return [], "读取 .agents/skills 失败：{}".format(_safe(e))
    for name in entries:
        if not name or name.startswith(".") or "/" in name or os.sep in name:
            continue
        p = os.path.join(skills_dir, name)
        if os.path.islink(p) or not os.path.isdir(p):
            continue
        names.append(name)
    return names, ""


def _inspect_skill_links(ctx):
    """检查 .agents/skills/* -> .claude/skills/* 与 .agent/skills/* 相对软链与 local 仓 exclude。"""
    root = ctx["root"]
    root_real = os.path.realpath(root)
    local_repo = ctx["is_factory_local"]
    names, err = _skill_names(root)
    if err:
        return {
            "status": "blocked",
            "summary": err,
            "actions": [],
            "conflicts": [{"path": ".agents/skills", "reason": err}],
            "exclude_patterns": [],
            "fix": "检查 .agents/skills 目录结构并确保为仓库内真实目录",
        }
    if not names:
        return {
            "status": "skip",
            "summary": "项目无 .agents/skills/* 目录，无需补齐技能软链",
            "actions": [],
            "conflicts": [],
            "exclude_patterns": [],
            "fix": "",
        }

    actions = []
    conflicts = []
    exclude_patterns = []
    skills_real = os.path.realpath(os.path.join(root, ".agents", "skills"))

    for base in (".claude", ".agent"):
        base_dir = os.path.join(root, base)
        if os.path.islink(base_dir):
            if not _within_root(base_dir, root_real):
                conflicts.append({"path": base, "reason": "{} 是指向仓库外的越界软链接，拒绝触碰".format(base)})
            else:
                conflicts.append({"path": base, "reason": "{} 是软链接（固定相对层级可能指向错误位置），拒绝自动写入".format(base)})
            continue
        elif os.path.exists(base_dir) and not os.path.isdir(base_dir):
            conflicts.append({"path": base, "reason": "{} 已存在非目录文件，拒绝覆盖".format(base)})
            continue

        sdir = os.path.join(base_dir, "skills")
        if os.path.islink(sdir):
            raw_s = ""
            try:
                raw_s = os.readlink(sdir)
            except OSError:
                pass
            if not _within_root(sdir, root_real):
                conflicts.append({"path": base + "/skills", "reason": "{}/skills 是指向仓库外的越界软链接，拒绝触碰".format(base)})
                continue
            if not os.path.isabs(raw_s) and os.path.realpath(sdir) == skills_real:
                # 整体相对软链（如 .claude/skills -> ../.agents/skills）已覆盖全部技能，保留不动
                if local_repo and ctx["is_git"]:
                    rel_whole = base + "/skills"
                    if not _git_is_tracked(root, rel_whole) and not _git_is_ignored(root, rel_whole):
                        exclude_patterns.append("/" + rel_whole)
                continue
            conflicts.append({"path": base + "/skills", "reason": "{}/skills 是非标准软链接（{}），拒绝覆盖".format(base, _safe(raw_s))})
            continue
        elif os.path.exists(sdir) and not os.path.isdir(sdir):
            conflicts.append({"path": base + "/skills", "reason": "{}/skills 已存在非目录文件，拒绝覆盖".format(base)})
            continue

        for name in names:
            rel_link = "{}/skills/{}".format(base, name)
            link_path = os.path.join(root, base, "skills", name)
            want_target = "../../.agents/skills/{}".format(name)
            src_real = os.path.realpath(os.path.join(root, ".agents", "skills", name))

            if os.path.islink(link_path):
                try:
                    raw_t = os.readlink(link_path)
                except OSError as e:
                    conflicts.append({"path": rel_link, "reason": "读取软链失败：{}".format(_safe(e))})
                    continue
                if raw_t == want_target:
                    if local_repo and ctx["is_git"]:
                        if not _git_is_tracked(root, rel_link) and not _git_is_ignored(root, rel_link):
                            exclude_patterns.append("/" + rel_link)
                    continue
                # 仅当旧软链指向本仓同一技能源（典型绝对路径软链遗留）时允许安全转为相对软链；越界或其他目标一律拒绝
                resolved = os.path.realpath(os.path.join(os.path.dirname(link_path), raw_t))
                if resolved == src_real and _within_root(resolved, root_real):
                    actions.append({"kind": "relink", "path": rel_link, "target": want_target, "previous": _safe(raw_t)})
                    if local_repo and ctx["is_git"] and not _git_is_tracked(root, rel_link):
                        exclude_patterns.append("/" + rel_link)
                else:
                    conflicts.append({
                        "path": rel_link,
                        "reason": "软链指向非预期目标（{}），可能越界或为用户自定义链接，拒绝覆盖".format(_safe(raw_t)),
                    })
                continue

            if os.path.exists(link_path):
                conflicts.append({
                    "path": rel_link,
                    "reason": "已存在非软链实体目录/文件，拒绝覆盖（请手动确认后处理）",
                })
                continue

            actions.append({"kind": "symlink", "path": rel_link, "target": want_target})
            if local_repo and ctx["is_git"] and not _git_is_tracked(root, rel_link):
                exclude_patterns.append("/" + rel_link)

    # 去重保持顺序
    dedup_ex = []
    for p in exclude_patterns:
        if p not in dedup_ex:
            dedup_ex.append(p)

    if conflicts and not actions and not dedup_ex:
        status = "blocked"
        summary = "发现 {} 处技能软链冲突/越界保护拦截，拒绝自动覆盖".format(len(conflicts))
    elif actions or dedup_ex:
        status = "needed"
        parts = []
        if actions:
            parts.append("补齐 {} 条相对软链".format(len(actions)))
        if dedup_ex:
            parts.append("同步 {} 条 local 仓排除规则至 .git/info/exclude".format(len(dedup_ex)))
        if conflicts:
            parts.append("另有 {} 处冲突保留不动".format(len(conflicts)))
        summary = "；".join(parts)
    else:
        status = "ok"
        summary = "全部 {} 个技能的 .claude/.agent 相对软链已对齐".format(len(names))

    return {
        "status": status,
        "summary": summary,
        "actions": actions,
        "conflicts": conflicts,
        "exclude_patterns": dedup_ex,
        "fix": "运行 fac adopt --patch 补齐安全相对软链" if status == "needed" else (
            "先手动处理冲突/越界软链后再运行 fac adopt --patch" if status == "blocked" else ""
        ),
    }


def _apply_skill_links(ctx, dry_run=False):
    chk = _inspect_skill_links(ctx)
    actions = chk["actions"]
    conflicts = list(chk["conflicts"])
    exclude_patterns = chk["exclude_patterns"]
    if dry_run:
        planned = []
        for a in actions:
            planned.append("{} -> {}".format(a["path"], a["target"]))
        for p in exclude_patterns:
            planned.append(".git/info/exclude += {}".format(p))
        return {
            "status": chk["status"],
            "applied": [],
            "planned": planned,
            "blocked": conflicts,
            "summary": chk["summary"],
        }

    root = ctx["root"]
    root_real = os.path.realpath(root)
    applied = []
    for a in actions:
        rel_link = a["path"]
        target = a["target"]
        link_path = os.path.join(root, rel_link)
        parent = os.path.dirname(link_path)
        try:
            os.makedirs(parent, exist_ok=True)
            if not _within_root(parent, root_real):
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
        except OSError as e:
            conflicts.append({"path": rel_link, "reason": "创建软链失败（权限或文件系统限制）：{}".format(_safe(e))})

    if exclude_patterns and ctx["is_git"]:
        added, ex_err = _ensure_exclude_patterns(root, exclude_patterns, dry_run=False)
        if ex_err:
            conflicts.append({"path": ".git/info/exclude", "reason": ex_err})
        else:
            for p in added:
                applied.append(".git/info/exclude += {}".format(p))

    status = "blocked" if conflicts else ("applied" if applied else chk["status"])
    return {
        "status": status,
        "applied": applied,
        "planned": [],
        "blocked": conflicts,
        "summary": "已应用 {} 项{}".format(len(applied), "，另有 {} 项冲突被拦截".format(len(conflicts)) if conflicts else "") if applied else chk["summary"],
    }


def _inspect_codegraph_exclude(ctx):
    root = ctx["root"]
    root_real = os.path.realpath(root)
    cg_path = os.path.join(root, ".codegraph")
    if not os.path.lexists(cg_path):
        return {
            "status": "skip",
            "summary": "仓库无 .codegraph/，跳过排除项检查",
            "actions": [],
            "conflicts": [],
            "fix": "",
        }
    if os.path.islink(cg_path) and not _within_root(cg_path, root_real):
        return {
            "status": "blocked",
            "summary": ".codegraph 是指向仓库外的越界软链，拒绝自动修改",
            "actions": [],
            "conflicts": [{"path": ".codegraph", "reason": "越界软链，拒绝自动处理"}],
            "fix": "检查 .codegraph 链接指向",
        }
    if not ctx["is_git"]:
        return {
            "status": "skip",
            "summary": "非 git 仓库，跳过 .git/info/exclude 检查",
            "actions": [],
            "conflicts": [],
            "fix": "",
        }
    if _git_is_ignored(root, ".codegraph/"):
        return {
            "status": "ok",
            "summary": ".codegraph/ 已被 git 忽略（.gitignore 或 .git/info/exclude）",
            "actions": [],
            "conflicts": [],
            "fix": "",
        }
    ex_path, err = _git_info_exclude_path(root)
    if err:
        return {
            "status": "blocked",
            "summary": err,
            "actions": [],
            "conflicts": [{"path": ".git/info/exclude", "reason": err}],
            "fix": "检查 git 仓库完整性",
        }
    ex_raw, read_err = _read_text_strict(ex_path)
    if read_err:
        return {
            "status": "blocked",
            "summary": "拒绝覆写不可读的 exclude 文件（{}）".format(read_err),
            "actions": [],
            "conflicts": [{"path": ".git/info/exclude", "reason": "拒绝覆写不可读的 exclude 文件（{}）".format(read_err)}],
            "fix": "检查并修复 .git/info/exclude 文件读权限后再运行 fac adopt --patch",
        }
    lines = {x.strip() for x in ex_raw.splitlines() if x.strip() and not x.strip().startswith("#")}
    if ".codegraph/" in lines or "/.codegraph/" in lines or ".codegraph" in lines:
        return {
            "status": "ok",
            "summary": ".git/info/exclude 已包含 .codegraph/",
            "actions": [],
            "conflicts": [],
            "fix": "",
        }
    return {
        "status": "needed",
        "summary": "存在 .codegraph/ 但未排除，建议写入 .git/info/exclude",
        "actions": [{"kind": "exclude", "pattern": ".codegraph/"}],
        "conflicts": [],
        "fix": "运行 fac adopt --patch 自动向 .git/info/exclude 补写 .codegraph/",
    }


def _apply_codegraph_exclude(ctx, dry_run=False):
    chk = _inspect_codegraph_exclude(ctx)
    if chk["status"] != "needed":
        return {
            "status": chk["status"],
            "applied": [],
            "planned": [],
            "blocked": list(chk["conflicts"]),
            "summary": chk["summary"],
        }
    if dry_run:
        return {
            "status": "needed",
            "applied": [],
            "planned": [".git/info/exclude += .codegraph/"],
            "blocked": [],
            "summary": chk["summary"],
        }
    added, err = _ensure_exclude_patterns(ctx["root"], [".codegraph/"], dry_run=False)
    if err:
        return {
            "status": "blocked",
            "applied": [],
            "planned": [],
            "blocked": [{"path": ".git/info/exclude", "reason": err}],
            "summary": err,
        }
    applied = [".git/info/exclude += {}".format(p) for p in added]
    return {
        "status": "applied" if applied else "ok",
        "applied": applied,
        "planned": [],
        "blocked": [],
        "summary": "已将 .codegraph/ 写入 .git/info/exclude" if applied else "无需变更",
    }


def _has_ui_assets(root):
    design_dir = os.path.join(root, ".factory", "design")
    if os.path.isdir(design_dir):
        try:
            for name in sorted(os.listdir(design_dir)):
                if name.startswith("."):
                    continue
                mod_dir = os.path.join(design_dir, name)
                if os.path.isdir(mod_dir) and (
                    os.path.isfile(os.path.join(mod_dir, "tokens.json"))
                    or os.path.isfile(os.path.join(mod_dir, "tokens.css"))
                ):
                    return ".factory/design/{}/tokens.*".format(name)
        except OSError:
            pass
    for rel in (".factory/ui.tsv", ".factory/ui-host.json"):
        if os.path.isfile(os.path.join(root, rel)):
            return rel
    return ""


def _inspect_ui_design_dormant(ctx):
    root = ctx["root"]
    cfg = _kv_file(os.path.join(root, ".factory", "config"))
    ui = str(cfg.get("FAC_UI", "")).strip().lower()
    if ui in _OFF_VALUES:
        return {"status": "skip", "summary": "FAC_UI=no，非界面项目跳过", "actions": [], "conflicts": [], "fix": ""}
    asset = _has_ui_assets(root)
    if not asset:
        return {"status": "skip", "summary": "尚未建界面设计资产，跳过空转检测", "actions": [], "conflicts": [], "fix": ""}
    design_flag = str(cfg.get("FAC_UI_DESIGN", "")).strip().lower()
    if design_flag in _OFF_VALUES:
        return {
            "status": "needed",
            "summary": "已存在界面设计资产（{}），但 .factory/config 中 FAC_UI_DESIGN={} 处于关闭状态（开关空转）".format(asset, design_flag),
            "actions": [],
            "conflicts": [],
            "fix": "如需启用界面严格设计闸，请用户确认后将 .factory/config 改为 FAC_UI_DESIGN=on（或移除 FAC_UI_DESIGN=off）",
        }
    return {"status": "ok", "summary": "界面设计资产与 FAC_UI_DESIGN 开关状态一致", "actions": [], "conflicts": [], "fix": ""}


def _inspect_impact_chains(ctx):
    root = ctx["root"]
    impact_path = os.path.join(root, ".factory", "impact.json")
    if not os.path.isfile(impact_path):
        return {"status": "skip", "summary": "无 .factory/impact.json，交由基础缺口审计处理", "actions": [], "conflicts": [], "fix": ""}
    try:
        with open(impact_path, encoding="utf-8") as f:
            cfg = json.load(f)
    except (OSError, ValueError):
        return {"status": "skip", "summary": ".factory/impact.json 不可解析，交由基础缺口审计处理", "actions": [], "conflicts": [], "fix": ""}
    if not isinstance(cfg, dict):
        return {"status": "skip", "summary": ".factory/impact.json 不是 JSON 对象", "actions": [], "conflicts": [], "fix": ""}
    chains = cfg.get("chains")
    if isinstance(chains, list) and len(chains) > 0:
        return {"status": "ok", "summary": ".factory/impact.json 已配置 {} 条 chains 分级链路".format(len(chains)), "actions": [], "conflicts": [], "fix": ""}
    return {
        "status": "needed",
        "summary": ".factory/impact.json 缺少 0.14 分级链路字段 chains（验收将默认回退全量 L3）",
        "actions": [],
        "conflicts": [],
        "fix": "按项目核心用户链路在 .factory/impact.json 中补充 chains/leaf_ui_paths 启用 L1/L2/L3 增量分级验收",
    }


def _inspect_verify_ctl(ctx):
    root = ctx["root"]
    skills = sorted(glob.glob(os.path.join(root, ".agents", "skills", "verify-*", "SKILL.md")))
    if not skills:
        return {"status": "skip", "summary": "无 verify-* 验收 skill，跳过 ctl 检查", "actions": [], "conflicts": [], "fix": ""}
    missing_dirs = []
    for sk in skills:
        d = os.path.dirname(sk)
        ctl = os.path.join(d, "ctl")
        if not (os.path.isfile(ctl) and os.access(ctl, os.X_OK)):
            missing_dirs.append(os.path.relpath(d, root).replace(os.sep, "/"))
    if missing_dirs:
        return {
            "status": "needed",
            "summary": "验收 skill 缺少可执行 ctl 脚本：{}".format("、".join(missing_dirs)),
            "actions": [],
            "conflicts": [],
            "fix": "在验收 skill 目录补齐可执行 ctl（启动/健康检查/停服入口）并 chmod +x，减少验收环境踩坑",
        }
    return {"status": "ok", "summary": "全部验收 skill 均具备可执行 ctl 脚本", "actions": [], "conflicts": [], "fix": ""}


def _inspect_split_bypass_lock(ctx):
    root = ctx["root"]
    cfg_path = os.path.join(root, ".factory", "config")
    if not os.path.isfile(cfg_path):
        return {"status": "skip", "summary": "无 .factory/config，跳过拆活绕闸锁检查", "actions": [], "conflicts": [], "fix": ""}
    cfg = _kv_file(cfg_path)
    gate = str(cfg.get("FAC_SPLIT_GATE", "")).strip().lower()
    if gate in _OFF_VALUES:
        return {"status": "skip", "summary": "项目显式设 FAC_SPLIT_GATE=off，跳过绕闸锁检查", "actions": [], "conflicts": [], "fix": ""}
    raw = str(cfg.get("FAC_SPLIT_ALLOW_BYPASS", "")).strip().lower()
    if raw and raw not in _ON_VALUES:
        return {"status": "ok", "summary": "拆活硬闸已锁死绕过（FAC_SPLIT_ALLOW_BYPASS={}）".format(raw), "actions": [], "conflicts": [], "fix": ""}
    return {
        "status": "needed",
        "summary": ".factory/config 未锁死 FAC_SPLIT_ALLOW_BYPASS（当前允许任务书头部绕过拆活硬闸）",
        "actions": [],
        "conflicts": [],
        "fix": "如希望严格禁止绕过拆活硬闸，经确认后在 .factory/config 加入 FAC_SPLIT_ALLOW_BYPASS=off",
    }


def _manual_noop_apply(ctx, dry_run=False):
    return {"status": "manual", "applied": [], "planned": [], "blocked": [], "summary": "人工拍板项，不自动修改"}


# 版本化迁移注册表：按 (ver_tuple(since), id) 确定性排序。
# tier:
#   "safe"   -> 100% 无损、幂等、绝不覆盖用户真实文件，fac adopt --patch 可安全执行
#   "manual" -> 只检查汇报，需用户拍板，绝不自动改写
MIGRATIONS = sorted(
    [
        {
            "id": "0.14.0-impact-chains",
            "since": "0.14.0",
            "title": "impact.json 分级链路 chains 配置",
            "tier": "manual",
            "dormant_id": "impact_no_chains",
            "check": _inspect_impact_chains,
            "apply": _manual_noop_apply,
        },
        {
            "id": "0.15.0-codegraph-exclude",
            "since": "0.15.0",
            "title": ".codegraph/ 写入 .git/info/exclude",
            "tier": "safe",
            "dormant_id": "",
            "check": _inspect_codegraph_exclude,
            "apply": _apply_codegraph_exclude,
        },
        {
            "id": "0.15.0-ui-design-dormant",
            "since": "0.15.0",
            "title": "界面设计资产与 FAC_UI_DESIGN 开关一致性",
            "tier": "manual",
            "dormant_id": "ui_design_off",
            "check": _inspect_ui_design_dormant,
            "apply": _manual_noop_apply,
        },
        {
            "id": "0.15.0-verify-ctl",
            "since": "0.15.0",
            "title": "验收 skill 自动化 ctl 入口",
            "tier": "manual",
            "dormant_id": "verify_missing_ctl",
            "check": _inspect_verify_ctl,
            "apply": _manual_noop_apply,
        },
        {
            "id": "0.15.0-split-bypass-lock",
            "since": "0.15.0",
            "title": "拆活硬闸 FAC_SPLIT_ALLOW_BYPASS 锁死状态",
            "tier": "manual",
            "dormant_id": "split_bypass_unlocked",
            "check": _inspect_split_bypass_lock,
            "apply": _manual_noop_apply,
        },
        {
            "id": "0.16.0-skill-links",
            "since": "0.16.0",
            "title": ".agents/skills/* 相对软链同步至 .claude/.agent",
            "tier": "safe",
            "dormant_id": "",
            "check": _inspect_skill_links,
            "apply": _apply_skill_links,
        },
    ],
    key=lambda m: (ver_tuple(m["since"]), m["id"]),
)


def _official_engines(skill_dir):
    """扫描官方 scripts/engines/ 下的可执行工人启动脚本（排除库与辅助脚本）。"""
    edir = os.path.join(skill_dir or SKILL_DIR, "scripts", "engines")
    out = {}
    try:
        names = sorted(os.listdir(edir))
    except OSError:
        return out
    for name in names:
        if name.startswith(".") or name in _HELPER_ENGINE_FILES or name.endswith((".md", ".py", ".sh", ".kit", ".env")):
            continue
        p = os.path.join(edir, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            out[name] = p
    return out


def _engine_markers(text):
    return {
        "# 收费：": bool(_CHARGE_LINE_RE.search(text)),
        "--quota": "--quota" in text,
        "--probe": "--probe" in text,
        "engine-lib.sh": "engine-lib.sh" in text,
    }


def _header_match(text, pattern):
    for line in text[:4096].splitlines():
        m = pattern.match(line)
        if m:
            return m.group(1)
    return ""


def inspect_engine_drift(fac_home, skill_dir=None):
    """只读对比 <FAC_HOME>/engines/* 与官方 scripts/engines/*，检测能力标记缺失与脚本漂移。绝不改动任何文件。"""
    if not fac_home:
        return []
    user_dir = os.path.join(fac_home, "engines")
    if not os.path.isdir(user_dir):
        return []
    skill = skill_dir or SKILL_DIR
    official = _official_engines(skill)
    official_dir_real = os.path.realpath(os.path.join(skill, "scripts", "engines"))
    out = []
    try:
        entries = sorted(os.listdir(user_dir))
    except OSError:
        return out

    for name in entries:
        if name.startswith(".") or name.endswith((".md", ".kit", ".env", ".bak", ".tmp")):
            continue
        p = os.path.join(user_dir, name)
        if os.path.isdir(p) or not os.access(p, os.X_OK):
            continue
        # 指向官方 scripts/engines/ 的软链直接复用官方正本，不存在覆盖漂移
        if os.path.islink(p):
            rp = os.path.realpath(p)
            if rp.startswith(official_dir_real + os.sep):
                continue
        user_txt = _read_text(p, limit=65536)
        user_mk = _engine_markers(user_txt)
        cmd_hint = _header_match(user_txt, _CLI_LINE_RE)
        ref_name = name if name in official else (cmd_hint if cmd_hint in official else "")

        missing = []
        lag_lib = False
        if ref_name:
            ref_txt = _read_text(official[ref_name], limit=65536)
            ref_mk = _engine_markers(ref_txt)
            for key in ("# 收费：", "--quota", "--probe"):
                if ref_mk[key] and not user_mk[key]:
                    missing.append(key)
            if ref_mk["engine-lib.sh"] and not user_mk["engine-lib.sh"] and missing:
                lag_lib = True
        else:
            # 独立自定义脚本：仅提示通用契约必需标记缺失
            for key in ("# 收费：", "--quota", "--probe"):
                if not user_mk[key]:
                    missing.append(key)

        if not missing:
            continue
        if ref_name:
            detail = "自定义引擎 {} 覆盖了官方 scripts/engines/{}，但缺少能力标记：{}".format(
                _safe(name), _safe(ref_name), "、".join(missing)
            )
            if lag_lib:
                detail += "（且未接入 engine-lib.sh 共享层，可能已落后新版能力）"
            suggestion = (
                "对比 diff -u {} {} 后合并新版能力；如仅改模型/线路建议改为软链指向官方脚本并在 engines.d/{}.env 配置"
            ).format(_safe(p), _safe(official[ref_name]), _safe(name))
        else:
            detail = "自定义引擎 {} 缺少通用工人契约标记：{}".format(_safe(name), "、".join(missing))
            suggestion = "参考 scripts/engines/README.md 补齐 # 收费： 与 --quota / --probe 接口"
        out.append({
            "kind": "engine_drift",
            "engine": _safe(name),
            "path": _safe(p),
            "official": _safe(ref_name),
            "missing_markers": missing,
            "detail": detail,
            "suggestion": suggestion,
        })
    return out


def _split_tokens(raw):
    if not raw:
        return []
    return [x.strip() for x in re.split(r"[\s,]+", str(raw)) if x.strip()]


def _cfg_or_env(key, fac_home):
    v = os.environ.get(key)
    if v is not None and str(v).strip() != "":
        return str(v).strip()
    return _kv_file(os.path.join(fac_home, "config")).get(key, "").strip()


def _read_places_readonly(fac_home):
    """只读读取 <FAC_HOME>/places 与 hosts，严格遵循 scripts/places.py:read_places 口径，不修改全局 CFG。"""
    disabled = set(_split_tokens(_cfg_or_env("FAC_DISABLED_PLACES", fac_home)))
    out = []

    def is_disabled(name, typ):
        if not disabled:
            return False
        if name in disabled or typ in disabled:
            return True
        if typ == "local" and ("local" in disabled or "本机" in disabled):
            return True
        return False

    def add(name, typ, conn, *opts):
        if not any(x["name"] == name and x["type"] == typ for x in out):
            out.append({
                "name": name,
                "type": typ,
                "conn": conn,
                "opts": list(opts),
                "enabled": not is_disabled(name, typ),
            })

    pfile = os.path.join(fac_home, "places")
    for line in _read_text(pfile).splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        parts = s.split()
        if len(parts) >= 3 and _TYPE_RE.fullmatch(parts[1]):
            add(parts[0], parts[1], parts[2], *parts[3:])

    hfile = os.path.join(fac_home, "hosts")
    for line in _read_text(hfile).splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        hn = s.split()[0]
        if hn and not any(x["name"] == hn for x in out):
            add(hn, "host", hn)
    return out


def _probe_cache_path(fac_home, name, conn="", typ=""):
    key = name.replace("/", "_")
    if typ not in _PLACE_BUILTIN_TYPES:
        key += "__" + typ + ("__" + re.sub(r"[^A-Za-z0-9_.-]+", "_", conn) if conn else "")
    return os.path.join(fac_home, "probe", key)


def _read_probe_facts(fac_home, place):
    path = _probe_cache_path(fac_home, place["name"], place.get("conn", ""), place.get("type", ""))
    if not os.path.isfile(path):
        return None
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict) or data.get("state") != "ok":
        return None
    facts = {}
    if isinstance(data.get("facts"), dict):
        facts.update(data["facts"])
    if isinstance(data.get("static"), dict):
        facts.update(data["static"])
    if isinstance(data.get("dynamic"), dict):
        facts.update(data["dynamic"])
    return facts


def _engine_script_path(engine, fac_home, skill_dir):
    for d in (os.path.join(fac_home, "engines"), os.path.join(skill_dir, "scripts", "engines")):
        p = os.path.join(d, engine)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return ""


def _engine_cli_name(engine, fac_home, skill_dir):
    """与 places.py:cli_of 同口径解析引擎对应的远程 CLI 命令名。"""
    p = _engine_script_path(engine, fac_home, skill_dir)
    if p:
        txt = _read_text(p, limit=4096)
        cmd = _header_match(txt, _CLI_LINE_RE)
        if cmd:
            return cmd
        if _header_match(txt, _SAME_FAMILY_RE):
            return engine
    base = engine[:-len("-cloud")] if engine.endswith("-cloud") else engine
    if "-" in base:
        prefix = base.rsplit("-", 1)[0]
        if _engine_script_path(prefix, fac_home, skill_dir):
            base = prefix
    bp = _engine_script_path(base, fac_home, skill_dir)
    if bp:
        cmd = _header_match(_read_text(bp, limit=4096), _CLI_LINE_RE)
        if cmd:
            return cmd
    return base


def _enabled_local_engines(fac_home, skill_dir):
    """与 scripts/quota.py:list_engines 同口径：FAC_ENGINES 显式设置优先（支持 none 全关）；
    未设置时仅纳入 <FAC_HOME>/engines 下可执行文件，以及 CLI 真在 PATH 上的官方 scripts/engines/*。"""
    if "FAC_ENGINES" in os.environ:
        return [x for x in _split_tokens(os.environ.get("FAC_ENGINES") or "") if x.lower() != "none"]
    cfg_raw = _kv_file(os.path.join(fac_home, "config")).get("FAC_ENGINES", "").strip()
    if cfg_raw:
        return [x for x in _split_tokens(cfg_raw) if x.lower() != "none"]
    names = []
    seen = set()
    for d, need_cmd in (
        (os.path.join(fac_home, "engines"), False),
        (os.path.join(skill_dir, "scripts", "engines"), True),
    ):
        try:
            for n in sorted(os.listdir(d)):
                if n.startswith(".") or n in _HELPER_ENGINE_FILES or n.endswith((".md", ".py", ".sh", ".kit", ".env")):
                    continue
                p = os.path.join(d, n)
                if not (os.path.isfile(p) and os.access(p, os.X_OK)):
                    continue
                if need_cmd and not shutil.which(n):
                    continue
                if n not in seen:
                    seen.add(n)
                    names.append(n)
        except OSError:
            continue
    return sorted(names)


def _origin_host(root):
    """与 scripts/quota.py:_origin_host 同口径提取仓库 origin 主机名（小写）。"""
    if not root or not os.path.isdir(root):
        return ""
    rc, out, _ = _git_run(root, ["remote", "get-url", "origin"])
    if rc != 0:
        return ""
    u = out.strip()
    if not u:
        return ""
    u = re.sub(r"^[A-Za-z][A-Za-z0-9+.-]*://", "", u)
    u = re.sub(r"^[^/@]*@", "", u)
    return re.split(r"[:/]", u, 1)[0].lower()


def _parse_avoid(fac_home, origin_host=""):
    """与 scripts/quota.py:avoided_engine 同口径解析 FAC_AVOID（带 @host 时按项目 origin 主机匹配）。"""
    avoided = set()
    ohost = (origin_host or "").strip().lower()
    for tok in _split_tokens(_cfg_or_env("FAC_AVOID", fac_home)):
        name, sep, host = tok.partition("@")
        if not name:
            continue
        if sep and (not ohost or host.lower() != ohost):
            continue
        avoided.add(name)
    return avoided


def inspect_place_parity(fac_home, skill_dir=None, root=None):
    """只读复用 <FAC_HOME>/probe/* 缓存对比本机启用引擎与各远程场所的能力差额，绝不发 SSH 或网络请求。"""
    if not fac_home:
        return []
    skill = skill_dir or SKILL_DIR
    places = [p for p in _read_places_readonly(fac_home) if p.get("type") != "local" and p.get("enabled")]
    if not places:
        return []
    engines = _enabled_local_engines(fac_home, skill)
    if not engines:
        return []
    ohost = _origin_host(root) if root else ""
    avoided = _parse_avoid(fac_home, origin_host=ohost)
    out = []
    for pl in places:
        facts = _read_probe_facts(fac_home, pl)
        if not facts:
            continue
        has_cli_facts = any(k.startswith("cli.") for k in facts)
        if not has_cli_facts:
            continue
        pname = pl["name"]
        missing = []
        available = []
        for eng in engines:
            if eng in avoided:
                continue
            cli = _engine_cli_name(eng, fac_home, skill)
            if cli in avoided:
                continue
            if facts.get("cli." + cli) == "yes":
                available.append(eng)
            else:
                missing.append(eng)
        if not missing:
            continue
        out.append({
            "kind": "place_parity",
            "place": _safe(pname),
            "type": _safe(pl.get("type", "")),
            "missing_engines": [_safe(x) for x in missing],
            "available_engines": [_safe(x) for x in available],
            "detail": "远程场所 {}（{}）探测缓存显示缺少本机已启用引擎：{}".format(
                _safe(pname), _safe(pl.get("type", "")), "、".join(_safe(x) for x in missing)
            ),
            "suggestion": "在 {} 上安装缺失 CLI（或通过 FAC_DISABLED_PLACES 停用该场所），之后运行 fac resources 刷新探测缓存".format(
                _safe(pname)
            ),
        })
    return out


def make_context(root, fac_home, skill_dir=None):
    abs_root = os.path.abspath(os.path.expanduser(root))
    git_ok = is_git_repo(abs_root)
    return {
        "root": abs_root,
        "fac_home": fac_home,
        "skill_dir": skill_dir or SKILL_DIR,
        "is_git": git_ok,
        "is_factory_local": is_factory_local(abs_root, fac_home),
    }


def inspect_all(root, fac_home, skill_dir=None):
    """只读执行全量版本化迁移检查与三类深度体检（零写盘、零网络/SSH）。"""
    ctx = make_context(root, fac_home, skill_dir)
    migrations = []
    dormant = []
    needs_decision = []
    warnings = []
    safe_patch_count = 0

    for mig in MIGRATIONS:
        res = mig["check"](ctx)
        entry = {
            "id": mig["id"],
            "since": mig["since"],
            "title": mig["title"],
            "tier": mig["tier"],
            "status": res["status"],
            "summary": _safe(res.get("summary", "")),
            "fix": _safe(res.get("fix", "")),
        }
        if res.get("conflicts"):
            entry["conflicts"] = [
                {"path": _safe(c.get("path", "")), "reason": _safe(c.get("reason", ""))}
                for c in res["conflicts"]
            ]
            for c in entry["conflicts"]:
                warnings.append({
                    "kind": "migration_conflict",
                    "migration": mig["id"],
                    "path": c["path"],
                    "detail": "[{}] {}：{}".format(mig["id"], c["path"], c["reason"]),
                    "suggestion": entry["fix"],
                })
        migrations.append(entry)
        if mig["tier"] == "safe" and res["status"] == "needed":
            safe_patch_count += 1
        elif mig["tier"] == "manual" and res["status"] == "needed":
            d_item = {
                "id": mig.get("dormant_id") or mig["id"],
                "migration": mig["id"],
                "since": mig["since"],
                "title": mig["title"],
                "detail": entry["summary"],
                "suggestion": entry["fix"],
                "tier": "manual",
            }
            dormant.append(d_item)
            needs_decision.append(d_item)

    engine_drift = inspect_engine_drift(fac_home, ctx["skill_dir"])
    place_parity = inspect_place_parity(fac_home, ctx["skill_dir"], root=ctx["root"])
    warnings.extend(engine_drift)
    warnings.extend(place_parity)

    return {
        "is_git": ctx["is_git"],
        "is_factory_local": ctx["is_factory_local"],
        "migrations": migrations,
        "dormant_features": dormant,
        "engine_drift": engine_drift,
        "place_parity": place_parity,
        "needs_decision": needs_decision,
        "warnings": warnings,
        "safe_patch_count": safe_patch_count,
    }


def run_patches(root, fac_home, skill_dir=None, dry_run=False):
    """按版本顺序执行全部 tier=='safe' 幂等迁移补丁；tier=='manual' 只汇报绝不自动篡改。"""
    ctx = make_context(root, fac_home, skill_dir)
    applied = []
    planned = []
    skipped = []
    blocked = []

    for mig in MIGRATIONS:
        if mig["tier"] != "safe":
            continue
        res = mig["apply"](ctx, dry_run=dry_run)
        for act in res.get("applied") or []:
            applied.append({
                "id": mig["id"],
                "since": mig["since"],
                "title": mig["title"],
                "action": _safe(act),
            })
        for act in res.get("planned") or []:
            planned.append({
                "id": mig["id"],
                "since": mig["since"],
                "title": mig["title"],
                "action": _safe(act),
            })
        for blk in res.get("blocked") or []:
            blocked.append({
                "id": mig["id"],
                "since": mig["since"],
                "title": mig["title"],
                "path": _safe(blk.get("path", "")),
                "reason": _safe(blk.get("reason", "")),
            })
        if not res.get("applied") and not res.get("planned") and not res.get("blocked"):
            skipped.append({
                "id": mig["id"],
                "since": mig["since"],
                "title": mig["title"],
                "status": res.get("status", "ok"),
                "summary": _safe(res.get("summary", "")),
            })

    # 补丁后再做一次只读深度体检，反映最新真实状态
    post = inspect_all(root, fac_home, ctx["skill_dir"])
    return {
        "is_git": ctx["is_git"],
        "is_factory_local": ctx["is_factory_local"],
        "dry_run": bool(dry_run),
        "applied": applied,
        "planned": planned,
        "skipped": skipped,
        "blocked": blocked,
        "migrations": post["migrations"],
        "dormant_features": post["dormant_features"],
        "engine_drift": post["engine_drift"],
        "place_parity": post["place_parity"],
        "needs_decision": post["needs_decision"],
        "warnings": post["warnings"],
        "safe_patch_count": post["safe_patch_count"],
    }
