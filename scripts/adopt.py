#!/usr/bin/env python3
"""工厂升级增量对齐：叫醒活跃项目、体检本项目规范缺口、记录已对齐版本（fac adopt）。

Input:  SKILL.md 版本行、CHANGELOG.md、项目 .factory/{goal.md,versions.md,weeds.md,impact.json,brief-check.sh,config,design/<模块>/tokens.json|tokens.css,pump/listener.json,pump/state.json,pump/synced-version,queue/}、
        .agents/skills/{verify-*,split-*}/SKILL.md、<FAC_HOME>/{config,dispatch/last-version,dispatch/prev-version,dispatch/projects,issue-report-mode}、本机 leases/
Output: <FAC_HOME>/dispatch/last-version 与升级前进度 <FAC_HOME>/dispatch/prev-version；活跃项目 .factory/pump/events.jsonl 的“工厂已升级”叫醒；项目 .factory/pump/synced-version；
        带缺口强制 `--done --force --reason` 时追加 4 列绕闸记录到 `_tmp/factory/bypass.tsv`；
        CLI（fac adopt [--root] [--patch [--dry-run]] [--done [--force --reason <理由>]] [--summary-all] [--json]）输出增量日志、缺失清单、版本化安全迁移与深度体检、已登记项目只读对齐汇总与需重读入口
Pos:    scripts/dispatch.py 调度室启动时调用 notify_projects_on_upgrade；scripts/update.sh 升版收尾调用 --summary-all 输出已登记项目只读汇总；
        scripts/wakes.py 判“工厂已升级”是否过期；scripts/adopt_migrations.py 与 scripts/adopt_deep_audit.py 提供版本化幂等迁移补丁与深度体检；
        scripts/fac 的 adopt 子命令与 health 被动提示调用这里的同一套判断。
"""
import calendar
import glob
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import placing  # noqa: E402
import wakes  # noqa: E402
try:
    import adopt_migrations  # noqa: E402
except ImportError:
    adopt_migrations = None
try:
    import adopt_deep_audit  # noqa: E402
except ImportError:
    adopt_deep_audit = None

USAGE = "用法：fac adopt [--root <项目根>] [--patch [--dry-run] | --done [--force --reason <理由>] | --summary-all] [--json]"
HELP = """用法：fac adopt [选项]

工厂升级增量对齐：体检项目规范缺口、记录已对齐版本，或执行版本化安全迁移补丁。

选项：
  --root <项目根>      指定项目根目录（默认当前目录）
  --patch              执行版本化幂等迁移补丁，补齐项目规范
  --dry-run            配合 --patch 使用：只预览迁移计划，不写盘
  --done               确认已补齐规范缺口并记录已对齐版本
  --force              配合 --done 使用：强制确认对齐（有缺口时需 --reason）
  --reason <理由>      配合 --done --force 使用：写明强制绕过的理由
  --summary-all        只读汇总所有已登记项目的对齐状态
  --json               以 JSON 格式输出结果
  -h, --help           显示这份中文帮助并退出

示例：
  fac adopt --root <项目根>
  fac adopt --patch --dry-run
  fac adopt --done
  fac adopt --summary-all --json
"""
REREAD = ("SKILL.md、references/principles.md 及对应变更章节")
_WAKE_OFF = ("off", "0", "false", "no", "关")


def default_fac_home():
    return os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "factory")


def _atomic_write(path, text):
    d = os.path.dirname(path)
    if d:
        os.makedirs(d, exist_ok=True)
    tmp = "%s.%d.%d.tmp" % (path, os.getpid(), time.time_ns())
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def _kv_file(path):
    out = {}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                if s.startswith("export "):
                    s = s[7:].strip()
                k, v = s.split("=", 1)
                out[k.strip()] = v.strip().strip("'\"")
    except OSError:
        pass
    return out


def current_version(skill_dir=None):
    """从 SKILL.md 的 `> <版本> · ...` 行读当前版本号。"""
    d = skill_dir or SKILL_DIR
    for line in _read_text(os.path.join(d, "SKILL.md")).splitlines():
        m = re.match(r"^>\s*([0-9][^\s·]*)", line)
        if m:
            return m.group(1)
    return "0.0.0"


def ver_tuple(ver):
    """版本比较键，与 scripts/start.py 的 ver_key 同口径：0.12.0-beta.8 < 0.12.0-beta.9 < 0.12.0。"""
    s = (ver or "").strip()
    m = re.match(r"(\d+)\.(\d+)(?:\.(\d+))?(?:-beta\.(\d+))?", s)
    if not m:
        return (0, 0, 0, 0, 0)
    base = (int(m.group(1)), int(m.group(2)), int(m.group(3) or 0))
    if m.group(4):
        return base + (0, int(m.group(4)))
    return base + (1, 0)


def synced_version_path(root):
    return os.path.join(root, ".factory", "pump", "synced-version")


def read_synced_version(root):
    return _read_text(synced_version_path(root)).strip()


def _factory_pump_ok(root):
    """本项目的 .factory、.factory/pump、synced-version 均不能是软链接且真实路径必须落在 root 内。"""
    if not root or not os.path.isdir(root):
        return False
    rr = os.path.realpath(root)
    fac_dir = os.path.join(root, ".factory")
    pump_dir = os.path.join(fac_dir, "pump")
    sv_path = os.path.join(pump_dir, "synced-version")
    for p in (fac_dir, pump_dir, sv_path):
        if os.path.islink(p):
            return False
    if os.path.exists(fac_dir) and not os.path.isdir(fac_dir):
        return False
    if os.path.exists(pump_dir) and not os.path.isdir(pump_dir):
        return False
    if os.path.exists(sv_path) and os.path.isdir(sv_path):
        return False
    want_fac = os.path.join(rr, ".factory")
    want_pump = os.path.join(want_fac, "pump")
    want_sv = os.path.join(want_pump, "synced-version")
    return (os.path.realpath(fac_dir) == want_fac
            and os.path.realpath(pump_dir) == want_pump
            and os.path.realpath(sv_path) == want_sv)


def write_synced_version(root, ver):
    if not _factory_pump_ok(root):
        raise OSError("拒绝写入 synced-version：.factory、.factory/pump 或 synced-version 为软链接或越出仓库根")
    _atomic_write(synced_version_path(root), str(ver).strip() + "\n")


def _tmp_ok(root):
    """本项目的 _tmp 和 _tmp/factory 必须是真目录（不能是软链接指到外面）：写绕闸账只碰它们下面。"""
    rr = os.path.realpath(root)
    tmp = os.path.join(rr, "_tmp")
    tr = os.path.realpath(os.path.join(root, "_tmp"))
    fr = os.path.realpath(os.path.join(root, "_tmp", "factory"))
    return ((tr == tmp or tr.startswith(tmp + os.sep))
            and (fr == os.path.join(tmp, "factory") or fr.startswith(os.path.join(tmp, "factory") + os.sep)))


def bypass_path(root):
    return os.path.join(root, "_tmp", "factory", "bypass.tsv")


def _tsv_cell(value):
    s = str(value if value is not None else "")
    s = s.replace("\r\n", " ").replace("\r", " ").replace("\n", " ").replace("\t", " ")
    return placing.safe_text(s, False).strip()


def append_bypass(root, gate, target, reason, when=None):
    """追加一条 4 列绕闸记录到 <root>/_tmp/factory/bypass.tsv（与 start.py:append_bypass / fac:skiplog 同口径）。"""
    if not _tmp_ok(root):
        return False
    p = bypass_path(root)
    ts = when or time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    line = "%s\t%s\t%s\t%s\n" % (ts, _tsv_cell(gate), _tsv_cell(target), _tsv_cell(reason))
    try:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "a", encoding="utf-8") as f:
            f.write(line)
        return True
    except OSError:
        return False


def last_version_path(fac_home=None):
    return os.path.join(fac_home or default_fac_home(), "dispatch", "last-version")


def read_last_version(fac_home=None):
    return _read_text(last_version_path(fac_home)).strip()


def prev_version_path(fac_home=None):
    return os.path.join(fac_home or default_fac_home(), "dispatch", "prev-version")


def read_prev_version(fac_home=None):
    return _read_text(prev_version_path(fac_home)).strip()


def registered_projects_path(fac_home=None):
    return os.path.join(fac_home or default_fac_home(), "dispatch", "projects")


def read_registered_projects(fac_home=None):
    """只读读取 <FAC_HOME>/dispatch/projects 中的已登记项目路径（保留顺序、按真实路径去重）。"""
    out, seen = [], set()
    for line in _read_text(registered_projects_path(fac_home)).splitlines():
        p = line.strip()
        if not p:
            continue
        key = os.path.realpath(p) if os.path.exists(p) else os.path.abspath(p)
        if key in seen:
            continue
        seen.add(key)
        out.append(p)
    return out


def resolve_prev_version(root, cur_ver, fac_home=None):
    """fac adopt 的旧版起点：项目已对齐版本优先，其次升级前记录，最后空串（只取当前版本最新一段）。"""
    synced = read_synced_version(root)
    if synced:
        return synced
    prev = read_prev_version(fac_home)
    if prev and ver_tuple(prev) < ver_tuple(cur_ver):
        return prev
    return ""


def changelog_delta(prev_ver, cur_ver, skill_dir=None):
    """截取 CHANGELOG.md 的版本段落：prev 到 cur（含 cur 不含 prev）；prev 为空只取最新 cur 一段。"""
    d = skill_dir or SKILL_DIR
    sections = []
    cur = None
    for line in _read_text(os.path.join(d, "CHANGELOG.md")).splitlines():
        m = re.match(r"^##\s+(\S+)(?:\s+·\s*(.*?))?\s*$", line)
        if m:
            cur = {"version": m.group(1), "date": (m.group(2) or "").strip(), "points": []}
            sections.append(cur)
            continue
        if cur is None:
            continue
        s = line.strip()
        if s.startswith("- ") or s.startswith("* "):
            point = s[2:].strip()
            if point:
                cur["points"].append(point)
    cur_t = ver_tuple(cur_ver)
    if prev_ver:
        prev_t = ver_tuple(prev_ver)
        return [s for s in sections if prev_t < ver_tuple(s["version"]) <= cur_t]
    for s in sections:
        if s["version"] == cur_ver or ver_tuple(s["version"]) == cur_t:
            return [s]
    return [sections[0]] if sections else []


def _issue_report_configured(home):
    p = os.path.join(home, "issue-report-mode")
    if os.path.isfile(p):
        return True
    try:
        import issue_report
        return bool(issue_report.is_mode_configured(home))
    except Exception:
        env = (os.environ.get("FAC_AUTO_ISSUE") or "").strip().lower()
        if env in ("ask", "auto", "off"):
            return True
        cfg = _kv_file(os.path.join(home, "config")).get("FAC_AUTO_ISSUE", "").strip().lower()
        return cfg in ("ask", "auto", "off")


def _ci_project_name(root):
    """和 scripts/ci_kit.py 的 detect_project 同口径：package.json name、origin 仓库名、目录名，取首个能用的。"""
    try:
        import ci_kit
        from pathlib import Path
        return ci_kit.detect_project(Path(root))
    except Exception:
        cands = []
        pkg = os.path.join(root, "package.json")
        if os.path.isfile(pkg):
            try:
                data = json.loads(_read_text(pkg))
                if isinstance(data, dict) and data.get("name"):
                    cands.append(str(data["name"]).split("/")[-1])
            except (ValueError, TypeError):
                pass
        try:
            p = subprocess.run(["git", "-C", root, "remote", "get-url", "origin"],
                               capture_output=True, text=True, timeout=5)
            if p.returncode == 0 and p.stdout.strip():
                base = p.stdout.strip().rstrip("/").split("/")[-1].split(":")[-1]
                if base.endswith(".git"):
                    base = base[:-4]
                cands.append(base)
        except (OSError, subprocess.SubprocessError):
            pass
        cands.append(os.path.basename(os.path.abspath(root)))
        for c in cands:
            name = re.sub(r"[^a-z0-9]+", "-", str(c or "").lower()).strip("-")
            if name:
                return name
        return "project"


def _ci_relative_link_ok(root, rel, target_dir):
    p = os.path.join(root, rel)
    if not os.path.islink(p):
        return False
    try:
        raw = os.readlink(p)
    except OSError:
        return False
    if os.path.isabs(raw):
        return False
    real = os.path.realpath(os.path.join(os.path.dirname(p), raw))
    return real == os.path.realpath(target_dir)


def _design_frozen_module(root):
    """按 scripts/ui/gate_lib/freeze.py 的口径找已冻结模块：.factory/design/<模块>/ 含 tokens.json 或 tokens.css。"""
    design = os.path.join(root, ".factory", "design")
    modules = None
    try:
        ui_dir = os.path.join(HERE, "ui")
        if ui_dir not in sys.path:
            sys.path.insert(0, ui_dir)
        from gate_lib import freeze
        modules = freeze.discover_modules(root, None)
    except Exception:
        modules = None
    if modules is None:
        try:
            modules = sorted(name for name in os.listdir(design)
                             if not name.startswith(".") and os.path.isdir(os.path.join(design, name)))
        except OSError:
            modules = []
    for name in modules:
        mod_dir = os.path.join(design, name)
        if os.path.isfile(os.path.join(mod_dir, "tokens.json")) or os.path.isfile(os.path.join(mod_dir, "tokens.css")):
            return name
    return ""


def audit_project(root, fac_home=None):
    """逐项实查本项目还缺哪些新版规范入口，返回 [{id,status,title,fix}]。"""
    home = fac_home or default_fac_home()
    out = []

    def add(i, status, title, fix=""):
        out.append({"id": i, "status": status, "title": title, "fix": fix})

    def missing(i, title, fix):
        add(i, "missing", title, fix)

    def ok(i, title):
        add(i, "ok", title, "")

    goal = os.path.join(root, ".factory", "goal.md")
    if os.path.isfile(goal) and _read_text(goal).strip():
        ok("goal", "目标说明 .factory/goal.md")
    else:
        missing("goal", "目标说明 .factory/goal.md 存在且非空", "照 assets/templates/goal.md 写 .factory/goal.md 并跑 fac goal")

    versions = os.path.join(root, ".factory", "versions.md")
    if os.path.isfile(versions) and "在做" in _read_text(versions):
        ok("versions", "版本范围表 .factory/versions.md")
    else:
        missing("versions", "版本范围表 .factory/versions.md 含“在做”行", "照 assets/templates/plan/versions.md 建 .factory/versions.md 并写一行在做")

    weeds = os.path.join(root, ".factory", "weeds.md")
    if os.path.isfile(weeds):
        ok("weeds", "草类台账 .factory/weeds.md")
    else:
        missing("weeds", "草类台账 .factory/weeds.md", "照 assets/templates/weeds.md 建 .factory/weeds.md")

    impact = os.path.join(root, ".factory", "impact.json")
    impact_ok = False
    if os.path.isfile(impact):
        try:
            with open(impact, encoding="utf-8") as f:
                json.load(f)
            impact_ok = True
        except (OSError, ValueError):
            impact_ok = False
    if impact_ok:
        ok("impact", "影响面映射 .factory/impact.json")
    else:
        missing("impact", "影响面映射 .factory/impact.json 为合法 JSON", "补 .factory/impact.json（合法 JSON 影响面映射）")

    bc = os.path.join(root, ".factory", "brief-check.sh")
    if os.path.isfile(bc) and os.access(bc, os.X_OK):
        ok("brief_check", "入队任务书检查 .factory/brief-check.sh")
    else:
        missing("brief_check", "入队任务书检查 .factory/brief-check.sh 可执行", "建 .factory/brief-check.sh 并 chmod +x")

    verify = glob.glob(os.path.join(root, ".agents", "skills", "verify-*", "SKILL.md"))
    if any(os.path.isfile(p) for p in verify):
        ok("verify_skill", "验收 skill .agents/skills/verify-*/SKILL.md")
    else:
        missing("verify_skill", "验收 skill .agents/skills/verify-*/SKILL.md", "跑 fac verifier <引擎> 建验收 skill")

    split = glob.glob(os.path.join(root, ".agents", "skills", "split-*", "SKILL.md"))
    if any(os.path.isfile(p) for p in split):
        ok("split_skill", "拆活 skill .agents/skills/split-*/SKILL.md")
    else:
        missing("split_skill", "拆活 skill .agents/skills/split-*/SKILL.md", "照 assets/examples/split-skill.md 建 .agents/skills/split-<项目>/SKILL.md")

    cfg = _kv_file(os.path.join(root, ".factory", "config"))
    ui = str(cfg.get("FAC_UI", "")).strip().lower()
    if ui in ("no", "off", "false", "0"):
        add("ui_design", "skip", "设计冻结 .factory/design/<模块>/tokens.json|tokens.css（FAC_UI=no，跳过）", "")
    else:
        mod = _design_frozen_module(root)
        if mod:
            ok("ui_design", "设计冻结 .factory/design/{}/tokens.json|tokens.css".format(mod))
        else:
            missing("ui_design", "设计冻结 .factory/design/<模块>/tokens.json|tokens.css",
                    "按 assets/design-team/dual-track.md 在 .factory/design/<模块>/ 建好冻结包（tokens.json/tokens.css、states.md 等），再跑 fac ui gate freeze <模块> 校验")

    # 体验标准只读体检（FAC_UI=no 或无 .factory/design/<模块>/ 自动跳过）
    cfg2 = cfg
    ui2 = str(cfg2.get("FAC_UI", "")).strip().lower()
    env_ui = os.environ.get("FAC_UI")
    if env_ui is not None and str(env_ui).strip() != "":
        ui2 = str(env_ui).strip().lower()
    design_dir = os.path.join(root, ".factory", "design")
    has_modules = False
    try:
        has_modules = any(not n.startswith(".") and os.path.isdir(os.path.join(design_dir, n))
                          for n in os.listdir(design_dir))
    except OSError:
        has_modules = False
    if ui2 in ("no", "off", "false", "0") or not has_modules:
        add("ux_standard", "skip", "体验标准 .factory/design/<模块>/goal-trace.json 与 ux-review.json（FAC_UI=no 或无模块，跳过）", "")
    else:
        findings = []
        if adopt_deep_audit is not None:
            try:
                findings = adopt_deep_audit.inspect_ux_standard(root) or []
            except Exception:
                findings = []
        if not findings:
            ok("ux_standard", "体验标准 .factory/design/<模块>/goal-trace.json 与 ux-review.json")
        else:
            mods = ", ".join(f.get("module", "") for f in findings if f.get("module"))
            missing("ux_standard", "体验标准 .factory/design/<模块>/goal-trace.json 与 ux-review.json",
                    "模块 {} 缺体验标准；运行 fac ui ux init-trace <模块> 填写真实泳道目标，跑 /factory-ux 后用 fac ui ux check 核验 ux-review.json，再用 fac ui gate freeze <模块> 冻结".format(mods))

    try:
        import hook
        installed = bool(hook.agy_installed(hook.agy_hooks_path()) or hook.claude_installed(hook.claude_settings_path()))
        if installed:
            ok("hooks", "主管 Stop 叫醒钩子")
        else:
            missing("hooks", "主管 Stop 叫醒钩子未安装", "fac hook install")
    except Exception:
        add("hooks", "skip", "主管 Stop 叫醒钩子（hook 模块不可用，跳过检查）", "fac hook install")

    if _issue_report_configured(home):
        ok("issue_report", "工厂 Bug 上报授权档位")
    else:
        missing("issue_report", "工厂 Bug 上报授权档位未设", "fac issue-report mode ask")

    if os.path.isdir(os.path.join(root, ".github", "workflows")):
        proj = _ci_project_name(root)
        budget = os.path.join(root, ".factory", "ci-budget.json")
        skill_dir = os.path.join(root, ".agents", "skills", "ci-{}".format(proj))
        skill = os.path.join(skill_dir, "SKILL.md")
        links_ok = all(_ci_relative_link_ok(root, os.path.join(base, "ci-{}".format(proj)), skill_dir)
                       for base in (".claude/skills", ".agent/skills"))
        title = "项目内 CI Skill 与预算 .factory/ci-budget.json、.agents/skills/ci-{}/SKILL.md 及 .claude/.agent 相对软链接".format(proj)
        if os.path.isfile(budget) and os.path.isfile(skill) and links_ok:
            ok("ci_skill", title)
        else:
            missing("ci_skill", title, "fac ci init")
    return out


def upgrade_wake_enabled(fac_home=None):
    raw = os.environ.get("FAC_UPGRADE_WAKE")
    if raw is None or str(raw).strip() == "":
        home = fac_home or default_fac_home()
        raw = _kv_file(os.path.join(home, "config")).get("FAC_UPGRADE_WAKE", "")
    return str(raw or "").strip().lower() not in _WAKE_OFF


def _listener_deadline_ok(row):
    """listener.json 的 deadline：None 表示不限时；过期或写坏都不算活。"""
    if not isinstance(row, dict) or "deadline" not in row:
        return False
    raw = row.get("deadline")
    if raw is None or str(raw).strip() == "":
        return True
    try:
        t = time.strptime(str(raw).strip(), "%Y-%m-%dT%H:%M:%SZ")
    except (ValueError, TypeError, OverflowError):
        return False
    return time.time() < calendar.timegm(t)


def _cmdline_is_pump(pid):
    """回退判活：pid 活着、不是僵尸，命令行里确实有 pump.py。"""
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
                stat = f.read()
            rest = stat[stat.rfind(")") + 2:].split()
            if not rest or rest[0] in ("Z", "X", "x"):
                return False
            with open("/proc/{}/cmdline".format(pid), "rb") as f:
                cmd = f.read().replace(b"\0", b" ").decode("utf-8", "replace")
            return "pump.py" in cmd
        except OSError:
            return False
    try:
        out = subprocess.run(["ps", "-p", str(pid), "-o", "stat=,command="],
                             capture_output=True, text=True, timeout=2)
    except (OSError, subprocess.SubprocessError):
        return False
    if out.returncode != 0:
        return False
    lines = (out.stdout or "").strip().splitlines()
    if not lines:
        return False
    parts = lines[0].strip().split(None, 1)
    if len(parts) < 2 or parts[0].startswith("Z"):
        return False
    return "pump.py" in parts[1]


def _listener_alive_fallback(root):
    """导不到 pump 时的安全回退：核对命令行含 pump.py 与未超期的 deadline。"""
    p = os.path.join(root, ".factory", "pump", "listener.json")
    try:
        with open(p, encoding="utf-8") as f:
            row = json.load(f)
    except (OSError, ValueError):
        return False
    if not isinstance(row, dict) or not _listener_deadline_ok(row):
        return False
    try:
        pid = int(row.get("pid") or 0)
    except (TypeError, ValueError):
        return False
    return _cmdline_is_pump(pid)


def _listener_alive(root):
    try:
        import pump
    except Exception:
        return _listener_alive_fallback(root)
    if not pump.listener_alive(root):
        return False
    row = pump.listener_info(root)
    return isinstance(row, dict) and _listener_deadline_ok(row)


def _state_or_lease_active(root):
    try:
        with open(os.path.join(root, ".factory", "pump", "state.json"), encoding="utf-8") as f:
            st = json.load(f)
        if isinstance(st, dict) and st.get("inflight"):
            return True
    except (OSError, ValueError):
        pass
    try:
        proj = os.path.basename(os.path.abspath(root))
        rr = os.path.realpath(root)
        for row in placing.active_leases(placing.read_leases()):
            if not isinstance(row, dict):
                continue
            if row.get("project") == proj:
                return True
            rt = row.get("root") or ""
            if rt and os.path.realpath(str(rt)) == rr:
                return True
    except Exception:
        pass
    return False


def _queue_active(root):
    qd = os.path.join(root, ".factory", "queue")
    try:
        for n in os.listdir(qd):
            if os.path.isfile(os.path.join(qd, n, "brief.md")):
                return True
    except OSError:
        pass
    return False


def is_project_active(root):
    if not root or not os.path.isdir(root):
        return False
    return _listener_alive(root) or _state_or_lease_active(root) or _queue_active(root)


def notify_projects_on_upgrade(roots, fac_home=None, cur_ver=None, skill_dir=None):
    """调度室启动发现 SKILL.md 版本升高时，只向正在运行的活跃项目发一条去重叫醒。"""
    home = fac_home or default_fac_home()
    skill = skill_dir or SKILL_DIR
    cur = cur_ver or current_version(skill)
    lp = last_version_path(home)
    last = _read_text(lp).strip()
    if not last:
        _atomic_write(lp, cur + "\n")
        return {"triggered": False, "reason": "init", "woken": [], "deferred": []}
    if ver_tuple(cur) <= ver_tuple(last):
        return {"triggered": False, "reason": "unchanged", "woken": [], "deferred": []}
    _atomic_write(prev_version_path(home), last + "\n")
    _atomic_write(lp, cur + "\n")
    if not upgrade_wake_enabled(home):
        return {"triggered": True, "disabled": True, "woken": [], "deferred": []}
    action = ("工厂已升级 {} -> {}。1) 跑 fac adopt 查看增量变更与缺失清单；"
              "2) 重读 SKILL.md、references/principles.md 及对应变更章节；"
              "3) 补齐后执行 fac adopt --done 确认对齐").format(last, cur)
    skill_r = os.path.realpath(skill)
    woken, deferred = [], []
    cur_t = ver_tuple(cur)
    for root in roots or []:
        try:
            if not root or not os.path.isdir(root):
                continue
            if os.path.realpath(root) == skill_r:
                continue
            synced = read_synced_version(root)
            if synced and ver_tuple(synced) >= cur_t:
                continue
            if is_project_active(root):
                try:
                    wakes.append_event(root, None, "", "工厂已升级", action)
                    woken.append(root)
                except Exception:
                    pass
            else:
                deferred.append(root)
        except Exception:
            continue
    return {"triggered": True, "woken": woken, "deferred": deferred}


def pending_hint(root, fac_home=None, skill_dir=None):
    """空闲项目下次 fac health 的一行轻量提示；隔离环境/已对齐/自身仓返回空串。"""
    home = fac_home or default_fac_home()
    skill = skill_dir or SKILL_DIR
    if not root or not os.path.isdir(root):
        return ""
    if not os.path.isfile(last_version_path(home)):
        return ""
    if not os.path.isdir(os.path.join(root, ".factory")):
        return ""
    if os.path.realpath(root) == os.path.realpath(skill):
        return ""
    cur = current_version(skill)
    synced = read_synced_version(root)
    if synced and ver_tuple(synced) >= ver_tuple(cur):
        return ""
    return "本项目还没按新版工厂规范对齐：跑 fac adopt 查看 {} 的增量变更与缺失清单，补齐后执行 fac adopt --done".format(cur)


def build_report(root, fac_home=None, cur_ver=None, skill_dir=None):
    """fac adopt 的文本/JSON 共用报告：先按 synced-version、prev-version、空串定旧版起点。"""
    home = fac_home or default_fac_home()
    cur = cur_ver or current_version(skill_dir)
    prev = resolve_prev_version(root, cur, home)
    delta = changelog_delta(prev, cur, skill_dir)
    audit = audit_project(root, home)
    missing = [x for x in audit if x.get("status") == "missing"]
    report = {"root": root, "prev_version": prev, "cur_version": cur, "changelog": delta,
              "audit": audit, "missing": missing, "reread": REREAD,
              "synced_version": read_synced_version(root)}
    if adopt_migrations is not None:
        deep = adopt_migrations.inspect_all(
            root, home, skill_dir or SKILL_DIR, synced_version=report["synced_version"]
        )
        report["migrations"] = deep["migrations"]
        report["dormant_features"] = deep["dormant_features"]
        report["engine_drift"] = deep["engine_drift"]
        report["place_parity"] = deep["place_parity"]
        report["needs_decision"] = deep["needs_decision"]
        report["warnings"] = deep["warnings"]
        report["safe_patch_count"] = deep["safe_patch_count"]
    return report


def summarize_registered_projects(fac_home=None, cur_ver=None, skill_dir=None):
    """只读扫描 <FAC_HOME>/dispatch/projects 中有效的已登记项目，统计未对齐或仍有规范缺口的项目清单。"""
    home = fac_home or default_fac_home()
    skill = skill_dir or SKILL_DIR
    cur = cur_ver or current_version(skill)
    cur_t = ver_tuple(cur)
    skill_r = os.path.realpath(skill)
    projects, pending = [], []
    for raw in read_registered_projects(home):
        if not raw or not os.path.isdir(raw):
            continue
        if os.path.realpath(raw) == skill_r:
            continue
        synced = read_synced_version(raw)
        version_outdated = (not synced) or (ver_tuple(synced) < cur_t)
        audit = audit_project(raw, home)
        missing = [x for x in audit if x.get("status") == "missing"]
        missing_ids = [x["id"] for x in missing]
        needs_adopt = bool(version_outdated or missing)
        item = {
            "root": raw,
            "name": os.path.basename(os.path.abspath(raw)) or raw,
            "synced_version": synced,
            "version_outdated": version_outdated,
            "missing_count": len(missing),
            "missing_ids": missing_ids,
            "needs_adopt": needs_adopt,
        }
        projects.append(item)
        if needs_adopt:
            pending.append(item)
    return {
        "cur_version": cur,
        "total": len(projects),
        "pending_count": len(pending),
        "aligned_count": len(projects) - len(pending),
        "projects": projects,
        "pending": pending,
    }


def format_registered_summary(summary, limit=8):
    """将已登记项目对齐汇总渲染为简洁文本；无登记项目时返回空串。"""
    total = int(summary.get("total") or 0)
    if total <= 0:
        return ""
    cur = summary.get("cur_version") or ""
    pending = summary.get("pending") or []
    pending_count = int(summary.get("pending_count") or len(pending))
    if pending_count <= 0:
        return "已登记项目（{} 个）均已对齐 {}，无规范缺口".format(total, cur)
    lines = ["待对齐项目（共 {}/{} 个未对齐 {} 或有规范缺口，进入项目跑 fac adopt）：".format(
        pending_count, total, cur)]
    shown = pending[:max(1, int(limit))]
    for item in shown:
        name = placing.safe_text(item.get("name") or "", False)
        root = placing.safe_text(item.get("root") or "", False)
        synced = item.get("synced_version") or ""
        outdated = bool(item.get("version_outdated"))
        mids = item.get("missing_ids") or []
        mc = len(mids)
        if mc:
            preview = ", ".join(mids[:5]) + ("…" if mc > 5 else "")
            miss_txt = "缺 {} 项（{}）".format(mc, preview)
        else:
            miss_txt = ""
        if outdated:
            ver_txt = "版本 {} → {}".format(synced, cur) if synced else "未记录对齐版本"
            detail = "{}，{}".format(ver_txt, miss_txt) if miss_txt else "{}（无缺项，可直接 fac adopt --done）".format(ver_txt)
        else:
            detail = "已记录 {}，仍{}".format(synced, miss_txt)
        lines.append("  - {}（{}）：{}".format(name, root, detail))
    if pending_count > len(shown):
        lines.append("  …其余 {} 个项目未展开，可运行 fac adopt --summary-all --json 查看全部".format(
            pending_count - len(shown)))
    return "\n".join(lines)


def _print_patch_text(payload):
    mode = "预览（--dry-run，不写盘）" if payload.get("dry_run") else "执行"
    print("工厂升版迁移补丁 [{}]：{} → {}".format(
        mode, payload.get("prev_version") or "未知", payload.get("cur_version") or ""))
    if payload.get("is_factory_local"):
        print("仓库形态：fac factory local 纯本地工厂仓（新增治理软链自动写入 .git/info/exclude）")
    planned = payload.get("planned") or []
    applied = payload.get("applied") or []
    blocked = payload.get("blocked") or []
    needs_decision = payload.get("needs_decision") or []
    warnings = payload.get("warnings") or []
    missing = payload.get("missing") or []

    if payload.get("dry_run"):
        print("待执行安全补丁（{} 项）：".format(len(planned)))
        if planned:
            for item in planned:
                print("  - [{} / {}] {}".format(item["since"], item["id"], item["action"]))
        else:
            print("  无（安全迁移项均已对齐）")
    else:
        print("已自动安全补齐（{} 项）：".format(len(applied)))
        if applied:
            for item in applied:
                print("  - [{} / {}] {}".format(item["since"], item["id"], item["action"]))
        else:
            print("  无（所有安全迁移项已幂等对齐）")

    if blocked:
        print("安全阻断 / 冲突（{} 项，已拒绝覆盖）：".format(len(blocked)))
        for item in blocked:
            print("  - [{}] {}：{}".format(item["id"], item["path"], item["reason"]))

    if needs_decision:
        print("需用户拍板（{} 项，绝不自动篡改）：".format(len(needs_decision)))
        for item in needs_decision:
            print("  - [{} / {}] {}；建议：{}".format(item["since"], item["id"], item["detail"], item["suggestion"]))

    if warnings:
        print("漂移与多场所提醒（{} 项）：".format(len(warnings)))
        for item in warnings:
            sug = item.get("suggestion") or ""
            print("  - [{}] {}{}".format(item.get("kind", "warn"), item.get("detail", ""),
                                         "；建议：" + sug if sug else ""))

    if payload.get("git_add_hint"):
        print("后续提交提示：{}".format(payload["git_add_hint"]))

    if payload.get("synced_version_updated"):
        print("已自动对齐 synced-version：{}".format(payload.get("synced_version")))
    elif payload.get("dry_run") and payload.get("would_sync_version"):
        print("正式执行 fac adopt --patch 后将同步写入 synced-version：{}".format(payload.get("cur_version")))
    elif missing:
        print("仍有 {} 项基础规范缺口（未更新 synced-version）：{}".format(
            len(missing), "、".join(m["id"] for m in missing)))
        print("运行 fac adopt 查看各项说明与补齐方式，补齐后执行 fac adopt --done 确认对齐")
    elif needs_decision:
        print("存在 {} 项待拍板决策（未自动更新 synced-version），确认后可执行 fac adopt --done".format(len(needs_decision)))
    elif blocked:
        print("存在安全冲突阻断（未更新 synced-version），请先手动处理冲突后再运行 fac adopt --patch")


def cmd_adopt(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    root, done, as_json = "", False, False
    force, reason, reason_set, summary_all = False, "", False, False
    patch_mode, dry_run = False, False
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            print(HELP, end="")
            return 0
        if a == "--root":
            if i + 1 >= len(argv):
                print("缺少 --root 的路径。" + USAGE, file=sys.stderr)
                return 2
            root = argv[i + 1]
            i += 2
            continue
        if a.startswith("--root="):
            root = a.split("=", 1)[1]
            i += 1
            continue
        if a == "--done":
            done = True
            i += 1
            continue
        if a == "--force":
            force = True
            i += 1
            continue
        if a == "--reason":
            if i + 1 >= len(argv):
                print("缺少 --reason 的理由。" + USAGE, file=sys.stderr)
                return 2
            reason = argv[i + 1]
            reason_set = True
            i += 2
            continue
        if a.startswith("--reason="):
            reason = a.split("=", 1)[1]
            reason_set = True
            i += 1
            continue
        if a == "--summary-all":
            summary_all = True
            i += 1
            continue
        if a == "--patch":
            patch_mode = True
            i += 1
            continue
        if a == "--dry-run":
            dry_run = True
            i += 1
            continue
        if a == "--json":
            as_json = True
            i += 1
            continue
        print("不认识的参数：{}。{}".format(a, USAGE), file=sys.stderr)
        return 2
    if dry_run and not patch_mode:
        print("--dry-run 仅可配合 --patch 使用。" + USAGE, file=sys.stderr)
        return 2
    if patch_mode and (done or force or reason_set or summary_all):
        print("--patch 不能与 --done/--force/--reason/--summary-all 同时使用。" + USAGE, file=sys.stderr)
        return 2
    if summary_all and (done or force or reason_set):
        print("--summary-all 不能与 --done/--force/--reason 同时使用。" + USAGE, file=sys.stderr)
        return 2
    if not done and (force or reason_set):
        print("--force 和 --reason 仅可配合 --done 使用。" + USAGE, file=sys.stderr)
        return 2
    if reason_set and not force:
        print("--reason 需配合 --done --force 使用。" + USAGE, file=sys.stderr)
        return 2
    cur = current_version()
    home = default_fac_home()
    if summary_all:
        summary = summarize_registered_projects(fac_home=home, cur_ver=cur)
        if as_json:
            print(json.dumps(summary, ensure_ascii=False, indent=2, sort_keys=True))
        else:
            txt = format_registered_summary(summary)
            if txt:
                print(txt)
        return 0
    if not root:
        root = os.getcwd()
    root = os.path.abspath(os.path.expanduser(root))
    if patch_mode:
        if adopt_migrations is None:
            err = "缺少 scripts/adopt_migrations.py，无法运行 --patch"
            if as_json:
                print(json.dumps({"ok": False, "error": err, "root": root}, ensure_ascii=False, indent=2, sort_keys=True))
            else:
                print(err, file=sys.stderr)
            return 2
        if not os.path.isdir(root) or not adopt_migrations.is_git_repo(root):
            err = "目标路径不是 git 仓库根目录，拒绝执行 fac adopt --patch：{}".format(placing.safe_text(root, False))
            if as_json:
                print(json.dumps({
                    "ok": False,
                    "dry_run": bool(dry_run),
                    "error": err,
                    "root": root,
                    "cur_version": cur,
                }, ensure_ascii=False, indent=2, sort_keys=True))
            else:
                print(err, file=sys.stderr)
            return 2
        prev = resolve_prev_version(root, cur, home)
        synced_before = read_synced_version(root)
        res = adopt_migrations.run_patches(
            root, fac_home=home, skill_dir=SKILL_DIR, dry_run=dry_run, synced_version=synced_before
        )
        audit = audit_project(root, home)
        missing = [x for x in audit if x.get("status") == "missing"]
        version_outdated = (not synced_before) or (ver_tuple(synced_before) < ver_tuple(cur))
        can_sync = (not missing) and (not res["blocked"]) and (not res["needs_decision"]) and version_outdated
        if can_sync and not _factory_pump_ok(root):
            res["blocked"].append({
                "id": "synced-version",
                "since": cur,
                "title": "写入 .factory/pump/synced-version",
                "path": ".factory/pump/synced-version",
                "reason": ".factory、.factory/pump 或 synced-version 为软链接或越出仓库根，拒绝写入",
            })
            can_sync = False
        synced_updated = False
        synced_after = synced_before
        if can_sync and not dry_run:
            try:
                write_synced_version(root, cur)
                synced_updated = True
                synced_after = cur
            except OSError as e:
                res["blocked"].append({
                    "id": "synced-version",
                    "since": cur,
                    "title": "写入 .factory/pump/synced-version",
                    "path": ".factory/pump/synced-version",
                    "reason": "写入 synced-version 失败：{}".format(placing.safe_text(str(e), False)),
                })
        git_add_paths = list(res.get("git_add_paths") or [])
        git_add_hint = ""
        if git_add_paths and not dry_run:
            git_add_hint = "已新建/更新 {} 条技能软链（非 factory local 仓），请按需执行 git add -- {} 并提交以保持工作树干净".format(
                len(git_add_paths), " ".join(git_add_paths)
            )
        has_block = bool(res["blocked"])
        payload = {
            "ok": not has_block,
            "dry_run": bool(dry_run),
            "root": root,
            "is_factory_local": res["is_factory_local"],
            "prev_version": prev,
            "cur_version": cur,
            "synced_version": synced_after,
            "synced_version_updated": synced_updated,
            "would_sync_version": bool(can_sync and dry_run),
            "git_add_paths": git_add_paths,
            "git_add_hint": git_add_hint,
            "applied": res["applied"],
            "planned": res["planned"],
            "skipped": res["skipped"],
            "blocked": res["blocked"],
            "migrations": res["migrations"],
            "needs_decision": res["needs_decision"],
            "warnings": res["warnings"],
            "dormant_features": res["dormant_features"],
            "engine_drift": res["engine_drift"],
            "place_parity": res["place_parity"],
            "missing": missing,
        }
        if as_json:
            print(json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True))
        else:
            _print_patch_text(payload)
        return 1 if (has_block and not dry_run) else 0
    if done:
        obj = build_report(root, fac_home=home, cur_ver=cur)
        missing = obj["missing"]
        clean_reason = reason.strip()
        if force and not clean_reason:
            err = "使用 --force 强制确认对齐必须通过 --reason <理由> 提供非空理由"
            if as_json:
                print(json.dumps({
                    "done": False,
                    "blocked": True,
                    "forced": False,
                    "reason": "",
                    "error": err,
                    "root": root,
                    "synced_version": obj["synced_version"],
                    "cur_version": cur,
                    "missing": missing,
                }, ensure_ascii=False, indent=2, sort_keys=True))
            else:
                print("拒绝强制确认对齐：{}（未写入 synced-version）。".format(err), file=sys.stderr)
                print("用法：fac adopt --done --force --reason <理由>", file=sys.stderr)
            return 2
        if missing and not force:
            if as_json:
                print(json.dumps({
                    "done": False,
                    "blocked": True,
                    "forced": False,
                    "root": root,
                    "synced_version": obj["synced_version"],
                    "cur_version": cur,
                    "missing": missing,
                    "audit": obj["audit"],
                    "reread": REREAD,
                }, ensure_ascii=False, indent=2, sort_keys=True))
            else:
                print("不能确认对齐：仍有 {} 项规范缺口未补齐（未写入 synced-version）：".format(len(missing)),
                      file=sys.stderr)
                for m in missing:
                    print("  - [{}] {}：{}".format(m["id"], m["title"], m["fix"]), file=sys.stderr)
                print("请补齐上述缺口后再执行 fac adopt --done；如确需跳过缺口强制确认，请附理由：", file=sys.stderr)
                print("  fac adopt --done --force --reason <理由>", file=sys.stderr)
            return 2
        try:
            write_synced_version(root, cur)
        except OSError as e:
            err = "写入 synced-version 失败：{}".format(placing.safe_text(str(e), False))
            if as_json:
                print(json.dumps({
                    "done": False,
                    "blocked": True,
                    "forced": bool(force),
                    "error": err,
                    "root": root,
                    "synced_version": obj["synced_version"],
                    "cur_version": cur,
                    "missing": missing,
                }, ensure_ascii=False, indent=2, sort_keys=True))
            else:
                print(err, file=sys.stderr)
            return 2
        if missing and force:
            target = "{}({})".format(cur, ",".join(m["id"] for m in missing))
            append_bypass(root, "对齐确认", target, clean_reason)
        if as_json:
            payload = {
                "done": True,
                "blocked": False,
                "forced": bool(force),
                "root": root,
                "synced_version": cur,
                "cur_version": cur,
                "missing": missing,
            }
            if force:
                payload["reason"] = clean_reason
            print(json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True))
        elif force:
            if missing:
                mids = ", ".join(m["id"] for m in missing)
                print("已记录本项目对齐版本：{}（{}；强制确认，理由：{}，跳过 {} 项缺口：{}）".format(
                    cur, synced_version_path(root), clean_reason, len(missing), mids))
            else:
                print("已记录本项目对齐版本：{}（{}；强制确认，理由：{}）".format(
                    cur, synced_version_path(root), clean_reason))
        else:
            print("已记录本项目对齐版本：{}（{}）".format(cur, synced_version_path(root)))
        return 0
    obj = build_report(root, fac_home=home, cur_ver=cur)
    prev = obj["prev_version"]
    delta = obj["changelog"]
    missing = obj["missing"]
    audit = obj["audit"]
    if as_json:
        print(json.dumps(obj, ensure_ascii=False, indent=2, sort_keys=True))
        return 0
    print("工厂规范对齐（旧版 → 新版）：{} → {}".format(prev or "未知", cur))
    print("CHANGELOG 增量：")
    if delta:
        for sec in delta:
            print("  ## {} · {}".format(sec["version"], sec["date"]))
            for p in sec.get("points") or []:
                print("    - " + p)
    else:
        print("  （没有找到 {} 到 {} 的更新记录）".format(prev or "起点", cur))
    print("缺失项清单（{} 项）：".format(len(missing)))
    if missing:
        for m in missing:
            print("  - [{}] {}：{}".format(m["id"], m["title"], m["fix"]))
    else:
        print("  无")
    skips = [x for x in audit if x.get("status") == "skip"]
    if skips:
        print("  跳过：" + "；".join(x["title"] for x in skips))
    safe_cnt = int(obj.get("safe_patch_count") or 0)
    needs_dec = obj.get("needs_decision") or []
    warns = obj.get("warnings") or []
    if safe_cnt or needs_dec or warns:
        print("升版深度体检（可安全补齐 {} 项，需拍板 {} 项，漂移/多场所提醒 {} 项）：".format(
            safe_cnt, len(needs_dec), len(warns)))
        if safe_cnt:
            print("  - 运行 fac adopt --patch --dry-run 预览安全迁移补丁（确认后去掉 --dry-run 执行）")
        for item in needs_dec:
            print("  - [待拍板/{}] {}；建议：{}".format(item["id"], item["detail"], item["suggestion"]))
        for item in warns:
            sug = item.get("suggestion") or ""
            print("  - [提醒/{}] {}{}".format(item.get("kind", "warn"), item.get("detail", ""),
                                             "；建议：" + sug if sug else ""))
    print("需重读入口：" + REREAD)
    print("补齐后执行 fac adopt --done 确认对齐")
    return 0


def main(argv=None):
    return cmd_adopt(argv)


if __name__ == "__main__":
    sys.exit(main())
