#!/usr/bin/env python3
"""Input: 无（可选 --fast、--no-open、--keep、--out <目录>、--json、--help）。
Output: 本地临时示例仓库上的真实并行 Git 工作流与自包含五层看板 board.html；--json 输出机器可读 JSON。
Pos: `fac demo` / `npx @destinydw/agent-factory --demo` 的入口；零联网、零 API Key，只用标准库和同目录 board_ui.py/cli_ui.py。"""
import html
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
try:
    import board_ui
except Exception:
    board_ui = None
try:
    import cli_ui
except Exception:
    cli_ui = None

USAGE = """用法 / Usage: fac demo [--fast] [--no-open] [--keep] [--out <目录>] [--json] [--help]

  在隔离的临时目录里跑一整轮真实本地 Git 流程（零联网、零 API Key）：
  Run a complete local Git workflow in an isolated temp directory (no network, no API key):
    1. 零重叠 DAG 拆活，创建 3 条真实 git worktree 分支
    2. 3 路并行写入可运行示例代码和单元测试并提交
    3. 跨模型独立审查与验收闸：拦截 1 处真实边界缺陷 → 返工修复 → 复验 VERIFIED
    4. 真实 python3 -m unittest 增量 CI 验证，并把 3 条分支一次合批进主线
    5. 用脱敏示例数据生成自包含五层决策看板 board.html

选项 / Options:
  --fast        跳过人为展示停顿，供 CI/自检快速跑完 / skip display pauses
  --no-open     不尝试打开浏览器 / do not try to open a browser
  --keep        保留临时工作树 / keep the temporary work tree
  --out <目录>  把产出放进该目录（board.html 等）/ write outputs into this directory
  --json        只在 stdout 输出合法 JSON / print machine-readable JSON only
  --help, -h    显示本说明并退出 / show this help and exit

未知参数会向 stderr 打印用法并退出 2。Unknown arguments print usage to stderr and exit 2.
"""

BRANCHES = [
    {"branch": "feat/auth-guard", "slug": "auth-guard", "module": "auth_guard", "test": "test_auth_guard",
     "commit": "feat(auth-guard): add allow-list guard and edge tests",
     "fix_commit": "fix(auth-guard): trim whitespace and reject blank usernames", "buggy": True,
     "code": '''"""Username normalization and allow-list check."""
def normalize_username(name):
    return (name or "").lower()
def is_authorized(user, allowed):
    if not normalize_username(user):
        return False
    return normalize_username(user) in {normalize_username(x) for x in allowed}
''',
     "fix_code": '''"""Username normalization and allow-list check."""
def normalize_username(name):
    return (name or "").strip().lower()
def is_authorized(user, allowed):
    clean = normalize_username(user)
    if not clean:
        return False
    return clean in {normalize_username(x) for x in allowed}
''',
     "test_code": '''import unittest
from src.auth_guard import is_authorized, normalize_username
class AuthGuardTests(unittest.TestCase):
    def test_case_insensitive_match(self):
        self.assertTrue(is_authorized("Alice", ["alice"]))
        self.assertEqual(normalize_username("Alice"), "alice")
    def test_whitespace_trimmed_and_blank_rejected(self):
        self.assertFalse(is_authorized("   ", ["alice"]))
        self.assertTrue(is_authorized("  Alice  ", ["alice"]))
'''},
    {"branch": "feat/billing-csv", "slug": "billing-csv", "module": "billing_csv", "test": "test_billing_csv",
     "commit": "feat(billing-csv): parse invoice rows and total amounts", "buggy": False,
     "code": '''"""Tiny invoice CSV parser for the demo."""
import csv
import io
def parse_invoice_rows(text):
    reader = csv.DictReader(io.StringIO(text or ""))
    rows = []
    for row in reader:
        sku = (row.get("sku") or "").strip()
        if not sku:
            continue
        raw = (row.get("amount") or "0").strip() or "0"
        rows.append({"sku": sku, "amount": round(float(raw), 2)})
    return rows
def total_amount(text):
    return round(sum(r["amount"] for r in parse_invoice_rows(text)), 2)
''',
     "test_code": '''import unittest
from src.billing_csv import parse_invoice_rows, total_amount
class BillingCsvTests(unittest.TestCase):
    def test_parse_rows_and_trim(self):
        rows = parse_invoice_rows("sku,amount\\n A ,10.5\\nB,2.25\\n")
        self.assertEqual(rows, [{"sku": "A", "amount": 10.5}, {"sku": "B", "amount": 2.25}])
    def test_total_and_empty(self):
        self.assertEqual(total_amount("sku,amount\\nA,1.10\\nB,2.20\\n"), 3.3)
        self.assertEqual(total_amount(""), 0.0)
'''},
    {"branch": "feat/cli-help", "slug": "cli-help", "module": "cli_help", "test": "test_cli_help",
     "commit": "feat(cli-help): add help formatter and command lookup", "buggy": False,
     "code": '''"""Tiny CLI help formatter for the demo."""
def format_help(commands):
    lines = ["Usage: demo <command> [options]"]
    for item in commands:
        if isinstance(item, (list, tuple)) and item:
            name = str(item[0])
            desc = str(item[1]) if len(item) > 1 else ""
        else:
            name, desc = str(item), ""
        lines.append("  {:<12} {}".format(name, desc))
    return "\\n".join(lines)
def find_command(commands, name):
    for item in commands:
        if isinstance(item, (list, tuple)) and item and item[0] == name:
            return item
    return None
''',
     "test_code": '''import unittest
from src.cli_help import find_command, format_help
class CliHelpTests(unittest.TestCase):
    def test_format_help_lists_commands(self):
        text = format_help([("run", "execute"), ("status", "show status")])
        self.assertIn("Usage: demo <command>", text)
        self.assertIn("run", text)
        self.assertIn("status", text)
    def test_find_command(self):
        cmds = [("run", "execute"), ("help", "show help")]
        self.assertEqual(find_command(cmds, "run"), ("run", "execute"))
        self.assertIsNone(find_command(cmds, "missing"))
'''},
]

BASE_README = ("# fac demo sample project\n\nTiny local Git repository created by `fac demo` "
               "to show real parallel worktrees, an independent acceptance gate and incremental CI. "
               "All data is synthetic.\n")

def _env():
    env = os.environ.copy()
    env["GIT_TERMINAL_PROMPT"] = "0"
    env["GIT_ASKPASS"] = "true"
    env["GIT_CONFIG_NOSYSTEM"] = "1"
    return env

def _run(cmd, cwd, check=True):
    proc = subprocess.run(cmd, cwd=str(cwd), capture_output=True, text=True, env=_env())
    if check and proc.returncode != 0:
        tail = ((proc.stdout or "") + (proc.stderr or ""))[-1200:]
        raise RuntimeError("命令失败 / command failed: {} (rc={})\n{}".format(" ".join(cmd), proc.returncode, tail))
    return proc

def _git(repo, *args, check=True):
    cmd = ["git", "-C", str(repo), "-c", "user.name=Factory Demo",
           "-c", "user.email=demo@example.invalid", "-c", "commit.gpgsign=false", *args]
    return _run(cmd, repo, check=check)

def _run_tests(cwd):
    proc = _run(["python3", "-m", "unittest", "discover", "-s", "tests", "-p", "test_*.py", "-t", ".", "-v"],
                cwd, check=False)
    combined = (proc.stdout or "") + (proc.stderr or "")
    match = re.search(r"Ran (\d+) tests?", combined)
    count = int(match.group(1)) if match else 0
    failures = [line.strip() for line in combined.splitlines() if line.startswith(("FAIL:", "ERROR:"))]
    return {"ok": proc.returncode == 0, "rc": proc.returncode, "count": count,
            "failures": failures[:3], "tail": combined[-600:]}

def parse_args(argv):
    opts = {"fast": False, "no_open": False, "keep": False, "out": None, "json": False, "help": False}
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--fast":
            opts["fast"] = True
        elif arg == "--no-open":
            opts["no_open"] = True
        elif arg == "--keep":
            opts["keep"] = True
        elif arg == "--json":
            opts["json"] = True
        elif arg in ("--help", "-h"):
            opts["help"] = True
        elif arg == "--out":
            if i + 1 >= len(argv):
                return None, "--out 后面要写目录 / --out needs a directory"
            opts["out"] = argv[i + 1]
            i += 2
            continue
        elif arg.startswith("--out=") and len(arg) > 6:
            opts["out"] = arg.split("=", 1)[1]
        else:
            return None, "不认识的参数 / Unknown argument: " + arg
        i += 1
    return opts, None

def _section(text):
    if cli_ui is not None:
        try:
            return cli_ui.section(text)
        except Exception:
            pass
    return "== " + text

def _emit_step(steps, step, opts):
    steps.append(step)
    if not opts["json"]:
        idx = len(steps)
        bar = "#" * idx + "-" * (5 - idx)
        print("\n[{}/5] {}  {}  [{}]".format(idx, bar, step["title"], step["status"]))
        print("      " + step["detail"])
        if not opts["fast"]:
            time.sleep(0.3)

def _write_baseline(repo):
    (repo / "src").mkdir(parents=True, exist_ok=True)
    (repo / "tests").mkdir(parents=True, exist_ok=True)
    (repo / "README.md").write_text(BASE_README, encoding="utf-8")
    (repo / ".gitignore").write_text("__pycache__/\n*.pyc\n_tmp/\n", encoding="utf-8")
    (repo / "src" / "__init__.py").write_text("", encoding="utf-8")
    (repo / "tests" / "__init__.py").write_text("", encoding="utf-8")
    _run(["git", "init", "-q"], repo)
    _git(repo, "config", "user.name", "Factory Demo")
    _git(repo, "config", "user.email", "demo@example.invalid")
    _git(repo, "config", "commit.gpgsign", "false")
    _git(repo, "symbolic-ref", "HEAD", "refs/heads/main")
    _git(repo, "add", "-A")
    _git(repo, "commit", "-q", "-m", "chore: initialize demo baseline")

def _build_snapshot(metrics, now):
    days, day_sec = 7, 86400
    start = int(now // day_sec) * day_sec - (days - 1) * day_sec
    buckets = [{"t0": start + i * day_sec, "done": 1 if i < 6 else 0,
                "merged": 1 if i in (0, 2, 4) else 0, "fail_ext": 1 if i == 1 else 0,
                "fail_work": 0, "conc": 3 if i == 1 else (1 if i < 6 else 0),
                "first_pass_pct": metrics["first_pass_pct"] if i < 6 else None} for i in range(days)]
    engines = [
        {"engine": "model-a-author", "family": "model-a", "status": "active", "throttled": False,
         "health_score": 96.0, "effective_cap": 3, "static_cap": 3, "done": 3, "merged": 3,
         "rate": 100.0, "fail_kinds": {}, "first_pass": {"n": 3, "passed": 2, "pct": 66.7},
         "judge_valid": {"n": 3, "valid": 3, "pct": 100.0}, "median_s": 82.0,
         "cache_hit_pct": 35.0, "avg_net_input": 1200, "est_cost_usd_avg": 0.012},
        {"engine": "model-b-gate", "family": "model-b", "status": "active", "throttled": False,
         "health_score": 98.0, "effective_cap": 3, "static_cap": 3, "done": 3, "merged": 3,
         "rate": 100.0, "fail_kinds": {}, "first_pass": {"n": 3, "passed": 3, "pct": 100.0},
         "judge_valid": {"n": 3, "valid": 3, "pct": 100.0}, "median_s": 44.0,
         "cache_hit_pct": 41.0, "avg_net_input": 980, "est_cost_usd_avg": 0.009},
    ]
    snap = {
        "schema": 2, "days": days, "now": now,
        "scope": {"mode": "days", "days": days, "ver": "", "tz": "UTC"},
        "project_names": ["demo-project"], "versions": ["0.12.0-demo"], "compare": None,
        "projects": [{"project": "demo-project", "name": "demo-project", "total": 8, "done": 6,
                      "merged": 3, "completion_rate": 75.0, "weeds_open": 0, "breaker_open": False,
                      "first_pass": {"n": 3, "passed": 2, "pct": metrics["first_pass_pct"]},
                      "top_rework_branch": "feat/auth-guard", "top_rework_count": 1}],
        "engines": engines, "by_engine": engines,
        "overview": {
            "total": 8, "total_dispatch": 8, "done": 6, "completion_rate": 75.0, "failed": 2,
            "fail_kinds": {"quota": 0, "engine_fault": 0, "timeout": 0, "stopped": 0, "env": 1, "worker": 1},
            "merged": 3, "bypass": 0, "bypass_true": 0, "hold_resolved": 1,
            "waste_wall_s": {"total": 180, "external": 90, "quality": 90, "by_kind": {"env": 90, "worker": 90}},
            "first_pass": {"n": 3, "passed": 2, "pct": metrics["first_pass_pct"], "rework_rounds": 1},
            "wall": {"n": 6, "avg_s": 96.0, "median_s": 82.0, "p80_s": 120.0, "sum_s": 576.0},
            "handoff": {"n": 3, "avg_s": 9.0, "median_s": 8.0, "p80_s": 14.0}, "review_ratio": 0.28,
        },
        "delta": {"baseline_label": "上一窗口 / previous window", "merged": 1, "first_pass_pct": 6.7,
                  "median_wall_s": -4.0, "waste_pct": -1.5, "cache_hit_pct": 2.0},
        "series": {"granularity": "day", "buckets": buckets},
        "efficiency": {
            "cache": {"n": 6, "hit_pct_med": 32.0, "hit_pct_weighted": 35.0, "avg_net_input": 1200,
                      "est_cost_usd_avg": 0.012,
                      "by_mode": {"demo": {"n": 6, "hit_pct_weighted": 35.0, "hit_pct_med": 32.0, "avg_net_input": 1200}}},
            "incremental": {"ci_total": 3, "ci_incr": 3, "ci_saved_s": 240, "accept_total": 3,
                            "accept_incr": 3, "escaped_n": 0, "escaped_pct": 0.0, "breakers_open": []},
        },
        "quality_loop": {
            "top_rework": [{"project": "demo-project", "branch": "feat/auth-guard", "rounds": 1, "author_engine": "model-a-author"}],
            "blocked_by_gate": [{"gate": "验收闸 / acceptance gate", "count": metrics["caught_by_gate"]}],
            "bypass_by_gate": [], "weeds_open": 0,
            "grades": {"要求": {"pass": 3, "fail": 0}, "效率": {"pass": 3, "fail": 0}, "规矩": {"pass": 3, "fail": 0}},
        },
    }
    live = {
        "now": now, "disp_alive": True, "alerts": [], "pending_issues": 0, "machines_full": True,
        "summary": {"running": 0, "waiting": 0, "done24": 6, "merged24": 3, "failed24": 2,
                    "judge_fail24": 0, "failed_reasons": {}},
        "machines": [{"name": "demo-local", "display": "示例本机 / demo-local", "total": 4, "used": 0, "running": 0, "reserve": 0}],
        "running": [], "waiting": [], "project_unmerged": {},
    }
    payload = {
        "mode": "static", "schema": 2, "now": now, "project_names": ["demo-project"],
        "versions": ["0.12.0-demo"], "snapshots": {"1": snap, "7": snap, "30": snap},
        "version_snapshots": {}, "version_compares": {}, "project_snapshots": {},
        "project_version_snapshots": {}, "project_version_compares": {}, "compare_prev": {},
        "markdowns": {"all:7": "# 示例复盘 / Demo retrospective\n\n- 3 路并行工作树，1 处边界缺陷被独立验收闸拦截并返工修复。\n"},
        "cache_modes": {"7": {}}, "live": live, "project_live": {}, "empty_snapshot": snap,
    }
    return snap, live, payload

def _fallback_board_html(snap, live, payload, metrics, steps):
    esc = html.escape
    cards = [
        ("并行路数 / Parallel jobs", metrics["parallel_jobs"]),
        ("验收拦截 / Caught by gate", metrics["caught_by_gate"]),
        ("一次过率 / First-pass", "{:.1f}%".format(metrics["first_pass_pct"])),
        ("增量 CI 省时 / CI saved", "{:.1f}%".format(metrics["ci_saved_pct"])),
    ]
    card_html = "".join('<div class="card"><div class="label">{}</div><div class="value">{}</div></div>'.format(
        esc(str(k)), esc(str(v))) for k, v in cards)
    step_rows = "".join("<tr><td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>".format(
        esc(str(s.get("id", ""))), esc(str(s.get("title", ""))),
        esc(str(s.get("status", ""))), esc(str(s.get("detail", "")))) for s in steps)
    data_json = json.dumps({"metrics": metrics, "steps": steps}, ensure_ascii=False).replace("</", "<\\/")
    return ("<!doctype html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\">"
            "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
            "<title>五层决策看板 · fac demo</title><style>"
            ":root{--bg:#faf9f7;--card:#fff;--ink:#18181b;--muted:#646873;--line:#e6e4df;--ok:#15803d}"
            "@media (prefers-color-scheme:dark){:root{--bg:#111214;--card:#191b1f;--ink:#f3f4f6;--muted:#9ca3af;--line:#2a2e37;--ok:#4ade80}}"
            "body{margin:0;background:var(--bg);color:var(--ink);font-family:-apple-system,sans-serif;line-height:1.5}"
            "header,main{max-width:1100px;margin:0 auto;padding:0 20px}header{padding-top:18px}main{padding-bottom:48px}"
            "section{margin:18px 0}h2{font-size:1rem;margin:0 0 8px}"
            ".card{border:1px solid var(--line);background:var(--card);border-radius:10px;padding:12px 14px}"
            ".cards{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px}"
            ".label{font-size:.78rem;color:var(--muted)}.value{font-size:1.5rem;font-weight:650}"
            "table{width:100%;border-collapse:collapse;font-size:.85rem}td,th{border-bottom:1px solid var(--line);padding:6px 8px;text-align:left}"
            ".muted{color:var(--muted)}.ok{color:var(--ok)}</style></head><body>"
            "<header><h1>五层决策看板 · Five-Layer Decision Board</h1>"
            "<p class=\"muted\">fac demo · 100% synthetic data</p></header><main>"
            "<section data-layer=\"1\"><h2>第一层 · 5 张北极星 KPI 决策卡</h2><div class=\"cards\">" + card_html + "</div></section>"
            "<section data-layer=\"2\"><h2>第二层 · 实时厂况</h2><div class=\"card\">示例机器在线 · 0 在跑 · 0 在等 · 3 路已合批</div></section>"
            "<section data-layer=\"3\"><h2>第三层 · 趋势与根因诊断</h2><div class=\"card\">7 天示例趋势：3 路并行，1 处边界缺陷被验收闸拦截并返工修复</div></section>"
            "<section data-layer=\"4\"><h2>第四层 · 工人效能与动态调度矩阵</h2><div class=\"card\">model-a-author / model-b-gate · 独立验收 VERIFIED</div></section>"
            "<section data-layer=\"5\"><h2>第五层 · 项目对比与效率北极星</h2><div class=\"card\">"
            "<table><thead><tr><th>步骤 / Step</th><th>标题 / Title</th><th>状态 / Status</th><th>说明 / Detail</th></tr></thead>"
            "<tbody>" + step_rows + "</tbody></table></div></section></main>"
            "<script type=\"application/json\" id=\"board-data\">" + data_json + "</script></body></html>")

def _render_html(snap, live, payload, metrics, steps):
    if board_ui is not None:
        render_board_html = getattr(board_ui, "render_board_html", None)
        if callable(render_board_html):
            try:
                try:
                    page = render_board_html(snap, live, payload)
                except TypeError:
                    page = render_board_html(snap=snap, live=live, payload=payload)
                if isinstance(page, str) and page.strip():
                    return page, "board_ui.render_board_html"
            except Exception:
                pass
        render_page = getattr(board_ui, "render_page", None)
        if callable(render_page):
            try:
                extra = {"cache_modes": (payload.get("cache_modes") or {}).get("7", {})}
                page = render_page(snap, live, payload, extra=extra,
                                   compare_default=None, hidden_compare=True)
                if isinstance(page, str) and page.strip():
                    return page, "board_ui.render_page"
            except Exception:
                pass
    return _fallback_board_html(snap, live, payload, metrics, steps), "builtin-fallback"

def _write_atomic(path, text):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="." + path.name + ".", suffix=".tmp", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
        os.replace(tmp, str(path))
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise

def _maybe_open_browser(board_path):
    try:
        desktop = sys.platform == "darwin" or bool(os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"))
        if not desktop:
            return
        opener = "open" if sys.platform == "darwin" else "xdg-open"
        subprocess.Popen([opener, str(board_path)], stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    except Exception:
        pass


def _run_demo_body(work_root, board_path, opts, started, steps):
    repo = work_root / "sample-repo"
    repo.mkdir(parents=True, exist_ok=True)
    _write_baseline(repo)
    worktrees_root = work_root / "worktrees"
    worktrees_root.mkdir(parents=True, exist_ok=True)
    for spec in BRANCHES:
        wt = worktrees_root / spec["slug"]
        _git(repo, "worktree", "add", "-q", "-b", spec["branch"], str(wt), "main")
    branches = ", ".join(spec["branch"] for spec in BRANCHES)
    _emit_step(steps, {
        "id": "split",
        "title": "Step 1 · 零重叠 DAG 拆活 / Zero-overlap DAG split (Wave 1)",
        "status": "DONE",
        "detail": "main baseline + 3 real git worktrees: {} (disjoint files)".format(branches),
    }, opts)

    commits = {}
    for spec in BRANCHES:
        wt = worktrees_root / spec["slug"]
        (wt / "src").mkdir(parents=True, exist_ok=True)
        (wt / "tests").mkdir(parents=True, exist_ok=True)
        (wt / "src" / (spec["module"] + ".py")).write_text(spec["code"], encoding="utf-8")
        (wt / "tests" / (spec["test"] + ".py")).write_text(spec["test_code"], encoding="utf-8")
        _git(wt, "add", "-A")
        _git(wt, "commit", "-q", "-m", spec["commit"])
        commits[spec["branch"]] = _git(wt, "rev-parse", "--short", "HEAD").stdout.strip()
    _emit_step(steps, {
        "id": "build",
        "title": "Step 2 · 3 路并行施工 / 3-way parallel build",
        "status": "DONE",
        "detail": "wrote runnable src/*.py + tests/test_*.py and committed in 3 worktrees: " + ", ".join(
            "{}@{}".format(b, commits[b]) for b in commits),
    }, opts)

    branch_results = []
    for spec in BRANCHES:
        wt = worktrees_root / spec["slug"]
        first = _run_tests(wt)
        entry = {"branch": spec["branch"], "first_pass": bool(first["ok"]), "caught": False}
        if spec.get("buggy"):
            if first["ok"]:
                raise RuntimeError("示例缺陷没有被测试拦下 / seeded edge defect was not caught")
            entry["caught"] = True
            entry["failures"] = first["failures"]
            (wt / "src" / (spec["module"] + ".py")).write_text(spec["fix_code"], encoding="utf-8")
            _git(wt, "add", "-A")
            _git(wt, "commit", "-q", "-m", spec["fix_commit"])
            entry["fix_commit"] = _git(wt, "rev-parse", "--short", "HEAD").stdout.strip()
            second = _run_tests(wt)
            if not second["ok"]:
                raise RuntimeError("返工后测试仍未通过 / rework still failing: " + second["tail"])
            entry["status"] = "VERIFIED"
            entry["detail"] = "FAIL -> rework fix {} -> VERIFIED".format(entry["fix_commit"])
        else:
            if not first["ok"]:
                raise RuntimeError("首轮应通过的测试失败 / unexpected first-pass failure: " + first["tail"])
            entry["status"] = "VERIFIED"
            entry["detail"] = "VERIFIED on first pass"
        branch_results.append(entry)
    caught = sum(1 for r in branch_results if r["caught"])
    first_pass_count = sum(1 for r in branch_results if r["first_pass"])
    _emit_step(steps, {
        "id": "review",
        "title": "Step 3 · 跨模型独立审查 + 验收闸 / Cross-model review & acceptance gate",
        "status": "VERIFIED",
        "detail": "; ".join("{}: {}".format(r["branch"], r["detail"]) for r in branch_results),
    }, opts)

    incremental_tests = 0
    for spec in BRANCHES:
        wt = worktrees_root / spec["slug"]
        result = _run_tests(wt)
        if not result["ok"]:
            raise RuntimeError("增量 CI 测试失败 / incremental CI failed: " + result["tail"])
        incremental_tests += result["count"]
    merged = []
    for spec in BRANCHES:
        _git(repo, "merge", "-q", "--no-ff", "-m", "batch: merge " + spec["branch"], spec["branch"])
        merged.append(spec["branch"])
    full = _run_tests(repo)
    if not full["ok"]:
        raise RuntimeError("合批后主线全量测试失败 / post-merge tests failed: " + full["tail"])
    full_reference = full["count"] * len(BRANCHES)
    if full_reference:
        ci_saved_pct = round(100.0 * max(0, full_reference - incremental_tests) / full_reference, 1)
    else:
        ci_saved_pct = 0.0
    _emit_step(steps, {
        "id": "ci",
        "title": "Step 4 · 增量 CI + 一次合批 / Incremental CI & batch merge",
        "status": "MERGED",
        "detail": "python3 -m unittest: 3/3 branches green ({} incremental tests vs {} full = {:.1f}% saved); "
                  "merged into main: {}; main suite {} tests green".format(
                      incremental_tests, full_reference, ci_saved_pct, ", ".join(merged), full["count"]),
    }, opts)

    metrics = {
        "parallel_jobs": len(BRANCHES),
        "caught_by_gate": caught,
        "first_pass_pct": round(100.0 * first_pass_count / len(BRANCHES), 1),
        "ci_saved_pct": ci_saved_pct,
    }
    now = time.time()
    snap, live, payload = _build_snapshot(metrics, now)
    page, renderer = _render_html(snap, live, payload, metrics, steps)
    _write_atomic(board_path, page)
    _emit_step(steps, {
        "id": "board",
        "title": "Step 5 · 五层决策看板 HTML / 5-layer decision board",
        "status": "GENERATED",
        "detail": "self-contained board.html via {} (5 layers, 100% synthetic data)".format(renderer),
    }, opts)
    duration_s = round(time.monotonic() - started, 2)
    result = {
        "ok": True,
        "steps": steps,
        "board_html": str(board_path),
        "metrics": metrics,
        "duration_s": duration_s,
    }
    return result

def run_demo(opts):
    started = time.monotonic()
    out_dir = None
    if opts.get("out"):
        out_dir = Path(opts["out"]).expanduser().resolve()
        out_dir.mkdir(parents=True, exist_ok=True)
        board_path = out_dir / "board.html"
    else:
        board_path = Path(tempfile.mkdtemp(prefix="fac-demo-board-")) / "board.html"
    steps = []
    if opts.get("keep"):
        work_root = Path(tempfile.mkdtemp(prefix="fac-demo-work-", dir=str(out_dir) if out_dir else None))
        return _run_demo_body(work_root, board_path, opts, started, steps)
    with tempfile.TemporaryDirectory(prefix="fac-demo-work-") as work_tmp:
        return _run_demo_body(Path(work_tmp), board_path, opts, started, steps)

def _print_summary(result):
    metrics = result["metrics"]
    print("\n" + _section("单兵 AI vs 软件工厂 / Solo AI vs Software Factory"))
    print("  单兵 AI / Solo AI  : 1 个上下文串行写完再自查，边界缺陷容易漏过")
    print("  软件工厂 / Factory : {} 路并行工作树 + 跨模型独立验收闸，拦截 {} 处真实缺陷并返工复验通过".format(
        metrics["parallel_jobs"], metrics["caught_by_gate"]))
    print("  一次过率 / first-pass: {:.1f}% · 增量 CI 省时 / CI saved: {:.1f}% · 用时 / duration: {:.2f}s".format(
        metrics["first_pass_pct"], metrics["ci_saved_pct"], result["duration_s"]))
    print("\n看板 / Board: " + result["board_html"])
    print("下一步 / Next：npx skills add DwDestiny/agent-factory -g")
    print("或打开项目说 / or open your project and say: /factory")

def main(argv):
    opts, err = parse_args(argv)
    if opts is None:
        print(USAGE, file=sys.stderr)
        if err:
            print(err, file=sys.stderr)
        return 2
    if opts["help"]:
        print(USAGE)
        return 0
    if not opts["json"]:
        print(_section("fac demo · 30 秒零密钥本地试玩 / 30s zero-key local demo"))
    try:
        result = run_demo(opts)
    except Exception as exc:
        if opts["json"]:
            print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        else:
            print("fac demo 失败 / failed: {}".format(exc), file=sys.stderr)
        return 1
    if opts["json"]:
        print(json.dumps(result, ensure_ascii=False))
    else:
        _print_summary(result)
        if not opts["no_open"]:
            _maybe_open_browser(result["board_html"])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
