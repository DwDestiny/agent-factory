#!/usr/bin/env python3
# Input: 直接跑 python3 -m unittest scripts/ci_kit_test.py。
# Output: 每条用例的结果；全过退出 0，有失败退出非 0。
# Pos: scripts/ci_kit.py 的正负向回归测试：init 产物与相对软链接、隔离 HOME 零写入、audit 三段占比与失衡比、
#      precheck 失败即停、check 超并发墙拦截、本仓试点产物与 check 通过。
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "ci_kit.py"


def run_kit(args, cwd=None, env=None):
    return subprocess.run([sys.executable, str(SCRIPT)] + list(args), cwd=str(cwd) if cwd else None,
                          env=env, capture_output=True, text=True)


def write_json(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, ensure_ascii=False, indent=2), encoding="utf-8")


def fake_gh_bin(base, payload):
    """在 base/bin 下放一个假 gh：repo view 给可见性，run list / run view 从 payload 文件里取。"""
    binp = base / "bin"
    binp.mkdir(parents=True, exist_ok=True)
    data = base / "gh-data.json"
    data.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    gh = binp / "gh"
    gh.write_text(
        "#!/usr/bin/env python3\n"
        "import json, sys\n"
        "d = json.load(open(%r, encoding='utf-8'))\n"
        "a = sys.argv[1:]\n"
        "if a[:2] == ['repo', 'view']:\n"
        "    print(json.dumps(d.get('repo', {})))\n"
        "elif a[:2] == ['run', 'list']:\n"
        "    print(json.dumps(d.get('runs', [])))\n"
        "elif a[:2] == ['run', 'view']:\n"
        "    print(json.dumps(d.get('views', {}).get(a[2], {})))\n"
        "else:\n"
        "    sys.exit(3)\n" % str(data), encoding="utf-8")
    gh.chmod(0o755)
    return binp


def env_with(binp=None, home=None):
    env = dict(os.environ)
    if home is not None:
        env["HOME"] = str(home)
    if binp is not None:
        env["PATH"] = str(binp) + os.pathsep + env.get("PATH", "")
    return env


def tree_snapshot(root):
    return sorted(str(p.relative_to(root)) for p in root.rglob("*"))


class InitTest(unittest.TestCase):
    def test_init_creates_budget_skill_and_relative_links_without_home_writes(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "demo-app"
            root.mkdir()
            (root / "package.json").write_text(json.dumps({"name": "demo-app", "scripts": {"test": "echo ok"}}))
            (root / "scripts").mkdir()
            for name in ("repo-check.py", "orphans.py", "portability.py", "selfcheck.sh"):
                (root / "scripts" / name).write_text("# fixture\n")
            (root / ".github" / "workflows").mkdir(parents=True)
            (root / ".github" / "workflows" / "ci.yml").write_text(
                "name: ci\non: [push]\njobs:\n"
                "  test:\n"
                "    strategy:\n"
                "      matrix:\n"
                "        include:\n"
                "          - {os: ubuntu-latest, part: 1/2}\n"
                "          - {os: macos-latest, part: 2/2}\n"
                "    runs-on: ${{ matrix.os }}\n"
                "    steps:\n"
                "      - run: echo hi\n")
            home = base / "home"
            home.mkdir()
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            env = env_with(binp, home)
            before = tree_snapshot(home)
            p = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertTrue(out["ok"])
            self.assertEqual(tree_snapshot(home), before, "init 不应在隔离 HOME 下新建任何文件")

            budget_path = root / ".factory" / "ci-budget.json"
            self.assertTrue(budget_path.is_file())
            budget = json.loads(budget_path.read_text(encoding="utf-8"))
            self.assertEqual(budget["schema"], 1)
            self.assertEqual(budget["project"], "demo-app")
            self.assertEqual(budget["visibility"], "public")
            self.assertEqual(budget["account_limits"], {"max_total_jobs": 20, "max_macos_jobs": 5})
            for key in ("runners", "recommended_shards", "local_precheck", "detected_entries", "generated_at"):
                self.assertIn(key, budget)
            self.assertIn("scripts/selfcheck.sh", budget["detected_entries"])
            self.assertIn("package.json scripts.test", budget["detected_entries"])
            self.assertTrue(budget["generated_at"].endswith("Z"))
            for cmd in ("python3 scripts/repo-check.py .", "python3 scripts/orphans.py .",
                        "python3 scripts/portability.py .", "npm test"):
                self.assertIn(cmd, budget["local_precheck"])
            self.assertFalse(any("selfcheck.sh" in c for c in budget["local_precheck"]))

            skill = root / ".agents" / "skills" / "ci-demo-app" / "SKILL.md"
            self.assertTrue(skill.is_file())
            text = skill.read_text(encoding="utf-8")
            self.assertTrue(text.startswith("---\nname: ci-demo-app\ndescription:"))
            self.assertIn("推送前本地必跑", text)
            self.assertIn("分片上限红线", text)
            self.assertIn("等 CI 与排障 SOP", text)
            self.assertNotIn("{{", text)
            self.assertIn("$HOME/.claude/skills/factory/scripts/ci_kit.py", text)
            self.assertIn("$HOME/.agents/skills/factory/scripts/ci_kit.py", text)
            self.assertIn("$HOME/.agent/skills/factory/scripts/ci_kit.py", text)
            self.assertNotIn("/home/", text)

            target = "../../.agents/skills/ci-demo-app"
            for base_rel in (".claude/skills", ".agent/skills"):
                link = root / base_rel / "ci-demo-app"
                self.assertTrue(os.path.islink(str(link)), "%s 应是软链接" % base_rel)
                got = os.readlink(str(link))
                self.assertEqual(got, target)
                self.assertFalse(os.path.isabs(got), "软链接必须是相对路径")
                self.assertTrue((link.parent / got).resolve().is_dir())
                self.assertEqual((link.parent / got).resolve(), skill.parent.resolve())

            # 幂等：再跑一次保留同指向软链接，退出 0
            p2 = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertEqual(p2.returncode, 0, p2.stderr)
            self.assertEqual(json.loads(p2.stdout)["links"][0]["status"], "kept")
            self.assertEqual(tree_snapshot(home), before)

            # 非同指向的已有软链接：不带 --force 提示且不覆盖；带 --force 才替换
            link = root / ".claude" / "skills" / "ci-demo-app"
            link.unlink()
            os.symlink("../../somewhere/else", str(link))
            p3 = run_kit(["init", "--root", str(root)], env=env)
            self.assertNotEqual(p3.returncode, 0)
            self.assertIn("未传 --force", p3.stderr)
            self.assertEqual(os.readlink(str(link)), "../../somewhere/else")
            p4 = run_kit(["init", "--root", str(root), "--force"], env=env)
            self.assertEqual(p4.returncode, 0, p4.stderr)
            self.assertEqual(os.readlink(str(link)), target)
            self.assertEqual(tree_snapshot(home), before)

    def test_init_rejects_parent_symlink_escaping_project(self):
        for parent_name in (".claude", ".agents", ".agent", ".factory"):
            with self.subTest(parent=parent_name), tempfile.TemporaryDirectory() as d:
                base = Path(d)
                root = base / "repo"; root.mkdir()
                outside = base / "outside"; outside.mkdir()
                os.symlink(str(outside), str(root / parent_name))
                binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
                env = env_with(binp, base / "home")
                before_root = tree_snapshot(root)
                p = run_kit(["init", "--root", str(root), "--json"], env=env)
                self.assertNotEqual(p.returncode, 0, "%s 指向项目外时必须拒绝" % parent_name)
                out = json.loads(p.stdout)
                self.assertFalse(out["ok"])
                self.assertIn("项目根目录内部", out["error"])
                self.assertEqual(tree_snapshot(outside), [], "不应向外部目录写任何文件或软链接")
                self.assertEqual(tree_snapshot(root), before_root, "拒绝时不应在项目内留下写入")

    def test_external_root_skill_commands_run_from_generated_skill(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "ext-repo"
            root.mkdir()
            subprocess.run(["git", "-C", str(root), "init", "-q"], check=True)
            subprocess.run(["git", "-C", str(root), "remote", "add", "origin",
                            "https://github.com/example/ext-repo.git"], check=True)
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False},
                                      "runs": [], "views": {}})
            os.symlink(str(ROOT / "fac"), str(binp / "fac"))
            env = env_with(binp, base / "home")
            p = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            skill = root / ".agents" / "skills" / "ci-ext-repo" / "SKILL.md"
            text = skill.read_text(encoding="utf-8")
            self.assertNotIn("python3 scripts/ci_kit.py", text)
            blocks = re.findall(r"```(?:sh|bash|shell)?\n(.*?)```", text, re.S)
            locator = "\n".join(b.strip() for b in blocks if "CI_KIT=" in b)
            self.assertIn("command -v fac", locator)
            self.assertIn("$HOME/.claude/skills/factory", locator)
            self.assertIn("$HOME/.agents/skills/factory", locator)
            self.assertIn("$HOME/.agent/skills/factory", locator)
            self.assertIn("scripts/ci_kit.py", locator)
            cmds = re.findall(r'`(python3 "\$CI_KIT" (?:precheck|check|audit)[^`]*)`', text)
            self.assertEqual(len(cmds), 3, cmds)
            for verb in ("precheck", "check", "audit"):
                self.assertTrue(any(" %s " % verb in c for c in cmds), verb)
            for cmd in cmds:
                script = locator + "\n" + cmd + "\n"
                r = subprocess.run(["sh", "-c", script], cwd=str(root), env=env,
                                   capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, "%s\n%s%s" % (cmd, r.stdout, r.stderr))

    def test_generated_skill_commands_run_without_fac_using_standard_install_dirs(self):
        payload = {"repo": {"visibility": "PUBLIC", "isPrivate": False}, "runs": [], "views": {}}
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "proj"; root.mkdir()
            subprocess.run(["git", "-C", str(root), "init", "-q"], check=True)
            subprocess.run(["git", "-C", str(root), "remote", "add", "origin",
                            "https://github.com/example/proj.git"], check=True)
            binp = fake_gh_bin(base, payload)
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "genhome"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            skill = root / ".agents" / "skills" / "ci-proj" / "SKILL.md"
            text = skill.read_text(encoding="utf-8")
            blocks = re.findall(r"```(?:sh|bash|shell)?\n(.*?)```", text, re.S)
            locator = "\n".join(b.strip() for b in blocks if "CI_KIT=" in b)
            cmds = re.findall(r'`(python3 "\$CI_KIT" (?:precheck|check|audit)[^`]*)`', text)
            self.assertEqual(len(cmds), 3, cmds)
            # 最小 PATH：只有测试用的 gh、python3、git 和定位块用到的 dirname/readlink，没有 fac
            for name in ("python3", "git", "dirname", "readlink"):
                src = sys.executable if name == "python3" else shutil.which(name)
                self.assertIsNotNone(src, name)
                os.symlink(src, str(binp / name))
            self.assertIsNone(shutil.which("fac", path=str(binp)))
            for idx, install_rel in enumerate((".claude/skills/factory",
                                               ".agents/skills/factory",
                                               ".agent/skills/factory")):
                home = base / ("home%d" % idx); home.mkdir()
                target = home / install_rel / "scripts" / "ci_kit.py"
                target.parent.mkdir(parents=True)
                shutil.copyfile(str(SCRIPT), str(target))
                env = dict(os.environ, HOME=str(home), PATH=str(binp))
                for cmd in cmds:
                    r = subprocess.run(["/bin/sh", "-c", locator + "\n" + cmd + "\n"],
                                       cwd=str(root), env=env, capture_output=True, text=True)
                    self.assertEqual(r.returncode, 0,
                                     "%s via %s failed:\n%s%s" % (cmd, install_rel, r.stdout, r.stderr))

    def test_init_matches_self_hosted_custom_runner_label(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / ".github" / "workflows").mkdir(parents=True)
            (root / ".github" / "workflows" / "ci.yml").write_text(
                "name: ci\non: [push]\njobs:\n"
                "  custom:\n"
                "    runs-on: [self-hosted, my-box]\n"
                "    steps:\n      - run: echo hi\n"
                "  plain:\n"
                "    runs-on: [self-hosted]\n"
                "    steps:\n      - run: echo hi\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PRIVATE", "isPrivate": True}})
            env = env_with(binp, base / "home")
            p = run_kit(["init", "--root", str(root), "--self-hosted", "my-box=4",
                         "--self-hosted", "self-hosted=2", "--json"], env=env)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            runners = {r["label"]: r for r in out["budget"]["runners"]}
            self.assertIn("my-box", runners)
            self.assertEqual(runners["my-box"]["type"], "self-hosted")
            self.assertEqual(runners["my-box"]["max_concurrency"], 4)
            self.assertEqual(runners["my-box"]["jobs_in_workflows"], 1)
            self.assertEqual(runners["self-hosted"]["max_concurrency"], 2)
            self.assertEqual(runners["self-hosted"]["jobs_in_workflows"], 1)
            jobs = {j["name"]: j for w in out["budget"]["workflows"] for j in w["jobs"]}
            self.assertEqual(jobs["custom"]["count"], 1)
            self.assertIn("my-box", jobs["custom"]["runners"])
            self.assertIn("self-hosted", jobs["custom"]["runners"])
            skill = (root / ".agents" / "skills" / "ci-repo" / "SKILL.md").read_text(encoding="utf-8")
            self.assertIn("| `my-box` | self-hosted | unknown | 4 | 1 |", skill)

    def test_init_counts_all_custom_self_hosted_labels(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / ".github" / "workflows").mkdir(parents=True)
            (root / ".github" / "workflows" / "ci.yml").write_text(
                "name: ci\non: [push]\njobs:\n"
                "  custom:\n"
                "    runs-on: [self-hosted, gpu, highmem]\n"
                "    steps:\n      - run: echo hi\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PRIVATE", "isPrivate": True}})
            env = env_with(binp, base / "home")
            p = run_kit(["init", "--root", str(root), "--self-hosted", "gpu=4",
                         "--self-hosted", "highmem=2", "--json"], env=env)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            runners = {r["label"]: r for r in out["budget"]["runners"]}
            for label, cap in (("gpu", 4), ("highmem", 2)):
                self.assertIn(label, runners)
                self.assertEqual(runners[label]["type"], "self-hosted")
                self.assertEqual(runners[label]["max_concurrency"], cap)
                self.assertEqual(runners[label]["jobs_in_workflows"], 1, runners)
            skill = (root / ".agents" / "skills" / "ci-repo" / "SKILL.md").read_text(encoding="utf-8")
            self.assertIn("| `gpu` | self-hosted | unknown | 4 | 1 |", skill)
            self.assertIn("| `highmem` | self-hosted | unknown | 2 | 1 |", skill)

    def test_init_rejects_claude_regular_file_without_partial_writes(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / ".claude").write_text("not a directory\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            env = env_with(binp, base / "home")
            before = tree_snapshot(root)
            p = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertNotEqual(p.returncode, 0)
            self.assertNotIn("Traceback", p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertIn(".claude", out["error"])
            self.assertIn("普通文件", out["error"])
            self.assertFalse((root / ".factory" / "ci-budget.json").exists())
            self.assertEqual(list(root.glob(".agents/skills/ci-*")), [])
            self.assertEqual(tree_snapshot(root), before, "预检失败时不应留下任何半初始化文件")
            p2 = run_kit(["init", "--root", str(root)], env=env)
            self.assertNotEqual(p2.returncode, 0)
            self.assertNotIn("Traceback", p2.stderr + p2.stdout)
            self.assertIn(".claude", p2.stderr)
            self.assertEqual(tree_snapshot(root), before)

    def test_reinit_keeps_manual_local_precheck(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "scripts").mkdir()
            (root / "scripts" / "repo-check.py").write_text("# fixture\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            env = env_with(binp, base / "home")
            p = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget_path = root / ".factory" / "ci-budget.json"
            budget = json.loads(budget_path.read_text(encoding="utf-8"))
            self.assertIn("python3 scripts/repo-check.py .", budget["local_precheck"])
            budget["local_precheck"] = ["python3 -m custom.lint", "python3 scripts/repo-check.py .",
                                        "python3 -m custom.lint"]
            budget_path.write_text(json.dumps(budget, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            p2 = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertEqual(p2.returncode, 0, p2.stderr + p2.stdout)
            out = json.loads(p2.stdout)
            merged = out["budget"]["local_precheck"]
            self.assertIn("python3 -m custom.lint", merged)
            self.assertIn("python3 scripts/repo-check.py .", merged)
            self.assertEqual(len(merged), len(set(merged)), "local_precheck 不应有重复项")
            saved = json.loads(budget_path.read_text(encoding="utf-8"))
            self.assertEqual(saved["local_precheck"], merged)
            skill = (root / ".agents" / "skills" / "ci-repo" / "SKILL.md").read_text(encoding="utf-8")
            self.assertIn("`python3 -m custom.lint`", skill)

    def test_init_detects_unittest_when_python_tests_have_no_pytest_marker(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_sample.py").write_text(
                "import unittest\n\nclass T(unittest.TestCase):\n    def test_ok(self):\n        pass\n",
                encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertIn("unittest", budget["detected_entries"])
            self.assertNotIn("pytest", budget["detected_entries"])
            self.assertIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            self.assertNotIn("python3 -m pytest -q", budget["local_precheck"])

    def test_init_detects_pytest_only_when_marked(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_sample.py").write_text("def test_ok():\n    assert True\n", encoding="utf-8")
            (root / "pyproject.toml").write_text("[tool.pytest.ini_options]\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertIn("pytest", budget["detected_entries"])
            self.assertNotIn("unittest", budget["detected_entries"])
            self.assertIn("python3 -m pytest -q", budget["local_precheck"])
            self.assertNotIn("python3 -m unittest discover -s tests", budget["local_precheck"])

    def test_init_unittest_style_generated_command_really_runs_fail_then_pass(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            test_file = root / "tests" / "test_u.py"
            test_file.write_text(
                "import unittest\n\nclass T(unittest.TestCase):\n    def test_eq(self):\n        self.assertEqual(1, 2)\n",
                encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertIn("unittest", budget["detected_entries"])
            self.assertEqual(budget["local_precheck"], ["python3 -m unittest discover -s tests"])
            # 真跑：失败的 assertEqual 必须让 precheck 非 0，不能被当成全过
            bad = run_kit(["precheck", "--root", str(root), "--json"])
            self.assertNotEqual(bad.returncode, 0, bad.stdout + bad.stderr)
            self.assertFalse(json.loads(bad.stdout)["ok"])
            # 改成通过后应全过，且回执说的就是真发生了的事。换一个新文件名，免得同一秒内等长重写时
            # Python 复用上一轮的 .pyc
            test_file.unlink()
            (root / "tests" / "test_u_ok.py").write_text(
                "import unittest\n\nclass T(unittest.TestCase):\n    def test_eq(self):\n        self.assertEqual(1, 1)\n",
                encoding="utf-8")
            good = run_kit(["precheck", "--root", str(root)])
            self.assertEqual(good.returncode, 0, good.stdout + good.stderr)
            self.assertIn("precheck 全过（1 条）", good.stdout)

    def test_init_bare_pytest_style_file_never_generates_unittest_discover(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_p.py").write_text("def test_fail():\n    assert False\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertNotIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            self.assertIn("python3 -m pytest -q", budget["local_precheck"])
            self.assertEqual(budget["detected_entries"], ["pytest"])

    def test_init_plain_directory_at_link_path_reports_conflict_label_without_force_hint(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            blocker = root / ".claude" / "skills" / "ci-repo"
            blocker.mkdir(parents=True)
            (blocker / "keep.txt").write_text("keep\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            env = env_with(binp, base / "home")
            for extra in ([], ["--force"]):
                with self.subTest(force=bool(extra)):
                    p = run_kit(["init", "--root", str(root)] + extra, env=env)
                    self.assertNotEqual(p.returncode, 0)
                    self.assertIn("目标已是普通目录，不自动覆盖，请手动移走后再运行 `fac ci init`", p.stderr)
                    self.assertNotIn("--force", p.stdout + p.stderr)
                    self.assertIn("失败软链接：", p.stdout)
                    self.assertNotIn("conflict软链接", p.stdout + p.stderr)
                    self.assertNotIn("error软链接", p.stdout + p.stderr)
                    self.assertTrue((blocker / "keep.txt").is_file(), "普通目录不应被替换或删除")
            pj = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertNotEqual(pj.returncode, 0)
            out = json.loads(pj.stdout)
            self.assertFalse(out["ok"])
            link = [l for l in out["links"] if l["path"] == ".claude/skills/ci-repo"][0]
            self.assertEqual(link["status"], "error")
            self.assertTrue(any("目标已是普通目录" in w for w in out["warnings"]))

    def test_init_mock_only_file_is_pytest_not_unittest(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_mock.py").write_text(
                "from unittest.mock import patch\n\ndef test_x():\n    with patch('os.getcwd'):\n        pass\n",
                encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertNotIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            self.assertIn("python3 -m pytest -q", budget["local_precheck"])
            self.assertEqual(budget["detected_entries"], ["pytest"])

    def test_init_mixed_unittest_and_bare_pytest_dir_is_pytest(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_a.py").write_text(
                "import unittest\n\nclass T(unittest.TestCase):\n    def test_ok(self):\n        pass\n",
                encoding="utf-8")
            (root / "tests" / "test_b.py").write_text("def test_fail():\n    assert False\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertNotIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            self.assertIn("python3 -m pytest -q", budget["local_precheck"])
            self.assertEqual(budget["detected_entries"], ["pytest"])

    def test_init_pytest_marker_without_tests_dir_keeps_pytest_entry(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "pyproject.toml").write_text("[tool.pytest.ini_options]\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertIn("pytest", budget["detected_entries"])
            self.assertNotIn("unittest", budget["detected_entries"])

    def test_init_same_file_pytest_plain_class_forces_pytest(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_mix.py").write_text(
                "import unittest\n\n"
                "class U(unittest.TestCase):\n"
                "    def test_ok(self):\n"
                "        pass\n\n"
                "class TestPlain:\n"
                "    def test_red(self):\n"
                "        assert False\n",
                encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertIn("python3 -m pytest -q", budget["local_precheck"])
            self.assertNotIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            self.assertEqual(budget["detected_entries"], ["pytest"])

    def test_init_nested_non_package_test_dir_forces_pytest(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests" / "sub").mkdir(parents=True)
            (root / "tests" / "test_ok.py").write_text(
                "import unittest\n\nclass T(unittest.TestCase):\n    def test_ok(self):\n        pass\n",
                encoding="utf-8")
            (root / "tests" / "sub" / "test_nested.py").write_text(
                "import unittest\n\nclass N(unittest.TestCase):\n    def test_ok(self):\n        pass\n",
                encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertIn("python3 -m pytest -q", budget["local_precheck"])
            self.assertNotIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            self.assertEqual(budget["detected_entries"], ["pytest"])

    def test_init_suffix_test_file_forces_pytest(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_a.py").write_text(
                "import unittest\n\nclass T(unittest.TestCase):\n    def test_ok(self):\n        pass\n",
                encoding="utf-8")
            (root / "tests" / "foo_test.py").write_text("def test_red():\n    assert False\n", encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertIn("python3 -m pytest -q", budget["local_precheck"])
            self.assertNotIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            self.assertEqual(budget["detected_entries"], ["pytest"])

    def test_reinit_replaces_stale_auto_test_command_but_keeps_manual_command(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            test_file = root / "tests" / "test_u.py"
            test_file.write_text(
                "import unittest\n\nclass T(unittest.TestCase):\n    def test_ok(self):\n        pass\n",
                encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            env = env_with(binp, base / "home")
            p = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget_path = root / ".factory" / "ci-budget.json"
            budget = json.loads(budget_path.read_text(encoding="utf-8"))
            self.assertIn("python3 -m unittest discover -s tests", budget["local_precheck"])
            budget["local_precheck"].append("echo custom")
            budget_path.write_text(json.dumps(budget, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

            test_file.unlink()
            (root / "tests" / "test_now_pytest.py").write_text(
                "def test_ok():\n    assert True\n", encoding="utf-8")
            p2 = run_kit(["init", "--root", str(root), "--json"], env=env)
            self.assertEqual(p2.returncode, 0, p2.stderr + p2.stdout)
            merged = json.loads(budget_path.read_text(encoding="utf-8"))["local_precheck"]
            self.assertIn("python3 -m pytest -q", merged)
            self.assertNotIn("python3 -m unittest discover -s tests", merged)
            self.assertIn("echo custom", merged)

    def test_init_unittest_aliases_detect_unittest_and_precheck_really_runs(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            (root / "tests").mkdir()
            (root / "tests" / "test_alias.py").write_text(
                "import unittest as u\n\n"
                "class T(u.TestCase):\n"
                "    def test_one(self):\n"
                "        self.assertEqual(1, 1)\n",
                encoding="utf-8")
            (root / "tests" / "test_import_alias.py").write_text(
                "from unittest import TestCase as TC\n\n"
                "class T2(TC):\n"
                "    def test_two(self):\n"
                "        self.assertEqual(2, 2)\n",
                encoding="utf-8")
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            self.assertEqual(budget["detected_entries"], ["unittest"])
            self.assertEqual(budget["local_precheck"], ["python3 -m unittest discover -s tests"])
            good = run_kit(["precheck", "--root", str(root), "--json"])
            self.assertEqual(good.returncode, 0, good.stdout + good.stderr)
            out = json.loads(good.stdout)
            self.assertTrue(out["ok"])
            self.assertEqual(out["total"], 1)
            self.assertIn("Ran 2 tests", out["results"][0]["output"])

    def test_template_and_repo_skill_drop_wave2_wording(self):
        for name, rel in (("template", "assets/examples/ci-skill-template.md"),
                          ("repo-skill", ".agents/skills/ci-agent-factory/SKILL.md")):
            text = (ROOT / rel).read_text(encoding="utf-8")
            with self.subTest(file=name):
                self.assertNotIn("Wave 2", text)
                self.assertIn("CI_KIT=", text)
                self.assertIn('python3 "$CI_KIT" precheck --root .', text)
                self.assertIn("fac ci precheck/check/audit --root .", text)
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"; root.mkdir()
            binp = fake_gh_bin(base, {"repo": {"visibility": "PUBLIC", "isPrivate": False}})
            p = run_kit(["init", "--root", str(root), "--json"], env=env_with(binp, base / "home"))
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            rendered = (root / ".agents" / "skills" / "ci-repo" / "SKILL.md").read_text(encoding="utf-8")
            self.assertNotIn("Wave 2", rendered)
            self.assertIn('python3 "$CI_KIT" precheck --root .', rendered)
            self.assertIn("fac ci precheck/check/audit --root .", rendered)

    def test_unknown_subcommand_and_arg_exit_2(self):
        p = run_kit(["nosuch"])
        self.assertEqual(p.returncode, 2)
        p2 = run_kit(["check", "--bogus"])
        self.assertEqual(p2.returncode, 2)
        with tempfile.TemporaryDirectory() as d:
            p3 = run_kit(["init", "--root", d, "--self-hosted", "bad"])
            self.assertEqual(p3.returncode, 2)


class AuditTest(unittest.TestCase):
    def test_audit_three_stage_shares_imbalance_and_waste(self):
        now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
        base = now - datetime.timedelta(days=1)

        def ts(sec):
            return (base + datetime.timedelta(seconds=sec)).isoformat().replace("+00:00", "Z")

        runs = [
            {"databaseId": 10, "workflowName": "ci", "name": "ci", "headSha": "aaa1111",
             "headBranch": "main", "status": "completed", "conclusion": "failure",
             "createdAt": ts(0), "updatedAt": ts(12)},
            {"databaseId": 11, "workflowName": "ci", "name": "ci", "headSha": "aaa1111",
             "headBranch": "main", "status": "completed", "conclusion": "success",
             "createdAt": ts(20), "updatedAt": ts(150)},
        ]
        views = {
            "10": {"workflowName": "ci", "name": "ci", "headSha": "aaa1111", "headBranch": "main",
                   "conclusion": "failure", "createdAt": ts(0), "updatedAt": ts(12), "jobs": []},
            "11": {"workflowName": "ci", "name": "ci", "headSha": "aaa1111", "headBranch": "main",
                   "conclusion": "success", "createdAt": ts(20), "updatedAt": ts(150), "jobs": [
                       {"name": "test (ubuntu, 1/2)", "createdAt": ts(20), "startedAt": ts(30), "completedAt": ts(75),
                        "steps": [{"name": "Set up job", "startedAt": ts(30), "completedAt": ts(35)},
                                  {"name": "Run tests", "startedAt": ts(35), "completedAt": ts(75)}]},
                       {"name": "test (ubuntu, 2/2)", "createdAt": ts(20), "startedAt": ts(30), "completedAt": ts(105),
                        "steps": [{"name": "Set up job", "startedAt": ts(30), "completedAt": ts(35)},
                                  {"name": "Run tests", "startedAt": ts(35), "completedAt": ts(105)}]},
                   ]},
        }
        with tempfile.TemporaryDirectory() as d:
            base_dir = Path(d)
            root = base_dir / "repo"
            root.mkdir()
            subprocess.run(["git", "-C", str(root), "init", "-q"], check=True)
            subprocess.run(["git", "-C", str(root), "remote", "add", "origin",
                            "https://github.com/example/repo.git"], check=True)
            binp = fake_gh_bin(base_dir, {"runs": runs, "views": views})
            env = env_with(binp, base_dir / "home")
            p = run_kit(["audit", "--root", str(root), "--days", "7", "--json"], env=env)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertTrue(out["ok"])
            wf = out["workflows"]["ci"]
            self.assertEqual(wf["stages"]["queue"], {"seconds": 20.0, "pct": 14.3})
            self.assertEqual(wf["stages"]["prepare"], {"seconds": 10.0, "pct": 7.1})
            self.assertEqual(wf["stages"]["run"], {"seconds": 110.0, "pct": 78.6})
            self.assertEqual(wf["imbalance"]["ratio"], 1.67)
            self.assertEqual(wf["imbalance"]["max_seconds"], 75.0)
            self.assertEqual(wf["imbalance"]["min_seconds"], 45.0)
            self.assertEqual(wf["imbalance"]["group"], "test")
            self.assertEqual(wf["waste"], {"seconds": 12.0, "runs": 1})

            # 人看的输出也点名三段占比与失衡比
            p2 = run_kit(["audit", "--root", str(root), "--days", "7"], env=env)
            self.assertEqual(p2.returncode, 0, p2.stderr)
            self.assertIn("排队 20.0 秒（14.3%）", p2.stdout)
            self.assertIn("准备 10.0 秒（7.1%）", p2.stdout)
            self.assertIn("运行 110.0 秒（78.6%）", p2.stdout)
            self.assertIn("矩阵分片失衡比 max/min 1.67", p2.stdout)

    def test_audit_non_github_repo_structured_error(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d) / "plain"
            root.mkdir()
            p = run_kit(["audit", "--root", str(root), "--json"])
            self.assertNotEqual(p.returncode, 0)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertIn("GitHub", out["error"])


class PrecheckTest(unittest.TestCase):
    def _root_with(self, base, commands):
        root = base / "repo"
        root.mkdir()
        write_json(root / ".factory" / "ci-budget.json", {
            "schema": 1, "project": "p", "visibility": "unknown",
            "account_limits": {"max_total_jobs": 20, "max_macos_jobs": 5},
            "runners": [], "recommended_shards": {}, "local_precheck": commands,
            "generated_at": "2026-01-01T00:00:00Z"})
        return root

    def test_precheck_all_pass_exit_0(self):
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), [
                "true",
                "python3 -c \"open('done.txt','w').write('ok')\"",
            ])
            p = run_kit(["precheck", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertTrue(out["ok"])
            self.assertEqual(out["total"], 2)
            self.assertTrue((root / "done.txt").is_file())

    def test_precheck_empty_commands_reports_not_configured(self):
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), [])
            p = run_kit(["precheck", "--root", str(root)])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertIn("未配置本地预检项（0 条），未执行验证", p.stdout)
            self.assertNotIn("precheck 全过", p.stdout)
            pj = run_kit(["precheck", "--root", str(root), "--json"])
            self.assertEqual(pj.returncode, 0, pj.stderr + pj.stdout)
            out = json.loads(pj.stdout)
            self.assertTrue(out["ok"])
            self.assertEqual(out["total"], 0)
            self.assertEqual(out["results"], [])
            self.assertTrue(out["skipped"])
            self.assertEqual(out["note"], "未配置本地预检项（0 条），未执行验证")

    def test_precheck_stops_at_first_failing_command(self):
        with tempfile.TemporaryDirectory() as d:
            fail_cmd = "python3 -c \"import sys; sys.exit(3)\""
            root = self._root_with(Path(d), [
                "python3 -c \"open('before.txt','w').write('1')\"",
                fail_cmd,
                "python3 -c \"open('after.txt','w').write('1')\"",
            ])
            p = run_kit(["precheck", "--root", str(root), "--json"])
            self.assertNotEqual(p.returncode, 0)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertEqual(out["failed"], fail_cmd)
            self.assertEqual(out["returncode"], 3)
            self.assertTrue((root / "before.txt").is_file())
            self.assertFalse((root / "after.txt").exists(), "失败后不应继续执行后面的命令")
            p2 = run_kit(["precheck", "--root", str(root)])
            self.assertNotEqual(p2.returncode, 0)
            self.assertIn(fail_cmd, p2.stderr)
            self.assertIn("后续命令不再执行", p2.stderr)

    def test_precheck_rejects_unittest_zero_tests_fake_green(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = self._root_with(base, ["python3 -m unittest discover -s tests"])
            (root / "tests").mkdir()
            (root / "tests" / "test_p.py").write_text("def test_fail():\n    assert False\n", encoding="utf-8")
            p = run_kit(["precheck", "--root", str(root)])
            self.assertNotEqual(p.returncode, 0, "Ran 0 tests 且退 0 不算全过")
            self.assertIn("0 个用例", p.stderr)
            self.assertNotIn("precheck 全过", p.stdout)
            pj = run_kit(["precheck", "--root", str(root), "--json"])
            self.assertNotEqual(pj.returncode, 0)
            out = json.loads(pj.stdout)
            self.assertFalse(out["ok"])
            self.assertIn("0 个用例", out["message"])
            # 空 tests/ 目录同样必须拦下
            (root / "tests" / "test_p.py").unlink()
            empty = run_kit(["precheck", "--root", str(root)])
            self.assertNotEqual(empty.returncode, 0)
            self.assertIn("0 个用例", empty.stderr)

    def test_precheck_rejects_unittest_zero_tests_when_exit_code_is_5(self):
        """Python 3.12+ 的 unittest 收集 0 个用例退 5（旧版退 0），两种都得报“0 个用例”。"""
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            for code in (0, 5):
                with self.subTest(exit_code=code):
                    fake = ("python3 -c \"import sys; sys.stderr.write('Ran 0 tests in 0.001s\\n\\nNO TESTS RAN\\n'); "
                            "sys.exit(%d)\" unittest" % code)
                    target = base / ("exit%d" % code)
                    target.mkdir(parents=True, exist_ok=True)
                    root = self._root_with(target, [fake])
                    p = run_kit(["precheck", "--root", str(root)])
                    self.assertEqual(p.returncode, 1, p.stdout + p.stderr)
                    self.assertIn("0 个用例", p.stderr)
                    pj = run_kit(["precheck", "--root", str(root), "--json"])
                    self.assertEqual(pj.returncode, 1, pj.stdout + pj.stderr)
                    out = json.loads(pj.stdout)
                    self.assertFalse(out["ok"])
                    self.assertIn("0 个用例", out["message"])

    def test_precheck_missing_config_exit_2_and_hints_init(self):
        with tempfile.TemporaryDirectory() as d:
            p = run_kit(["precheck", "--root", d])
            self.assertEqual(p.returncode, 2)
            self.assertIn("init", p.stderr)
            self.assertIn("ci-budget.json", p.stderr)
            self.assertIn("fac ci init --root .", p.stderr)
            self.assertNotIn("python3 scripts/ci_kit.py", p.stderr)


class CheckTest(unittest.TestCase):
    def _root_with(self, base, workflow_text):
        root = base / "repo"
        root.mkdir()
        write_json(root / ".factory" / "ci-budget.json", {
            "schema": 1, "project": "p", "visibility": "unknown",
            "account_limits": {"max_total_jobs": 20, "max_macos_jobs": 5},
            "runners": [], "recommended_shards": {}, "local_precheck": [],
            "generated_at": "2026-01-01T00:00:00Z"})
        wfdir = root / ".github" / "workflows"
        wfdir.mkdir(parents=True)
        (wfdir / "ci.yml").write_text(workflow_text, encoding="utf-8")
        return root

    def test_check_missing_config_exit_2_and_hints_fac_ci_init(self):
        with tempfile.TemporaryDirectory() as d:
            p = run_kit(["check", "--root", d])
            self.assertEqual(p.returncode, 2)
            self.assertIn("fac ci init --root .", p.stderr)
            self.assertNotIn("python3 scripts/ci_kit.py", p.stderr)

    def test_check_blocks_macos_over_five(self):
        entries = "\n".join("          - {os: macos-latest, part: %d/6}" % i for i in range(1, 7))
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
              "        include:\n" + entries + "\n    runs-on: ${{ matrix.os }}\n"
              "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertNotEqual(p.returncode, 0)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertEqual(out["totals"]["macos_jobs"], 6)
            self.assertTrue(any("macOS" in v and "5" in v for v in out["violations"]))
            self.assertTrue(any("压到" in s for s in out["suggestions"]))
            p2 = run_kit(["check", "--root", str(root)])
            self.assertNotEqual(p2.returncode, 0)
            self.assertIn("超标", p2.stdout)
            self.assertIn("建议", p2.stdout)

    def test_check_blocks_total_over_twenty(self):
        shards = ", ".join(str(i) for i in range(1, 22))
        wf = ("name: ci\non:\n  push:\n    branches: [main]\njobs:\n  test:\n    strategy:\n"
              "      matrix:\n        shard: [%s]\n    runs-on: ubuntu-latest\n"
              "    steps:\n      - run: echo hi\n" % shards)
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertNotEqual(p.returncode, 0)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertEqual(out["totals"]["jobs"], 21)
            self.assertTrue(any("总 job 21" in v and "20" in v for v in out["violations"]))
            self.assertTrue(any("至少减 1" in s for s in out["suggestions"]))

    def test_matrix_include_extra_keys_do_not_add_phantom_job(self):
        shards = ", ".join(str(i) for i in range(1, 21))
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
              "        os: [ubuntu-latest]\n"
              "        shard: [%s]\n"
              "        include:\n"
              "          - {os: ubuntu-latest, environment: prod}\n"
              "    runs-on: ${{ matrix.os }}\n"
              "    steps:\n      - run: echo hi\n" % shards)
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertTrue(out["ok"])
            self.assertEqual(out["totals"], {"jobs": 20, "macos_jobs": 0})
            self.assertEqual(out["workflows"][0]["jobs"][0]["count"], 20)
            p2 = run_kit(["check", "--root", str(root)])
            self.assertEqual(p2.returncode, 0, p2.stderr + p2.stdout)
            self.assertIn("合规", p2.stdout)

    def test_matrix_exclude_then_include_can_readd_excluded_combo(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
              "        os: [ubuntu-latest, macos-latest]\n"
              "        exclude:\n"
              "          - os: macos-latest\n"
              "        include:\n"
              "          - {os: macos-latest, note: back}\n"
              "    runs-on: ${{ matrix.os }}\n"
              "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertEqual(out["totals"], {"jobs": 2, "macos_jobs": 1})
            self.assertEqual(out["workflows"][0]["jobs"][0]["count"], 2)

    def test_matrix_all_excluded_yields_zero_jobs(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
              "        os: [ubuntu-latest]\n"
              "        exclude:\n"
              "          - os: ubuntu-latest\n"
              "    runs-on: ${{ matrix.os }}\n"
              "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertEqual(out["totals"], {"jobs": 0, "macos_jobs": 0})
            self.assertEqual(out["workflows"][0]["jobs"][0]["count"], 0)

    def test_check_accepts_leading_and_trailing_yaml_document_markers(self):
        wf = ("---\nname: ci\non: [push]\njobs:\n  test:\n"
              "    runs-on: ubuntu-latest\n"
              "    steps:\n      - run: echo hi\n...\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertTrue(out["ok"])
            self.assertTrue(out["workflows"][0]["push"])
            self.assertEqual(out["totals"], {"jobs": 1, "macos_jobs": 0})

    def test_check_parses_multiline_flow_on_matrix_include(self):
        entries = ",\n".join("          {os: %s, part: %d/7}" % (
            "ubuntu-latest" if i == 1 else "macos-latest", i) for i in range(1, 8))
        wf = ("name: ci\non: [\n  push,\n  pull_request\n]\njobs:\n  test:\n"
              "    strategy:\n"
              "      matrix: {\n"
              "        include: [\n" + entries + "\n        ]\n      }\n"
              "    runs-on: ${{ matrix.os }}\n"
              "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertNotEqual(p.returncode, 0)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertTrue(out["workflows"][0]["push"])
            self.assertEqual(out["totals"], {"jobs": 7, "macos_jobs": 6})
            self.assertTrue(any("macOS" in v and "6" in v for v in out["violations"]))

    def test_check_errors_on_unsupported_yaml_syntax(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n"
              "    runs-on: &box ubuntu-latest\n"
              "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertNotEqual(p.returncode, 0)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertIn("解析失败", out["error"])

    def test_check_compliant_workflow_exit_0(self):
        mac = "\n".join("          - {os: macos-latest, part: %d/4}" % i for i in range(1, 5))
        ubu = "\n".join("          - {os: ubuntu-latest, part: %d/3}" % i for i in range(1, 4))
        wf = ("name: ci\non:\n  push:\n    branches: [main]\njobs:\n  test:\n    strategy:\n"
              "      matrix:\n        include:\n" + ubu + "\n" + mac + "\n"
              "    runs-on: ${{ matrix.os }}\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertTrue(out["ok"])
            self.assertEqual(out["totals"], {"jobs": 7, "macos_jobs": 4})
            p2 = run_kit(["check", "--root", str(root)])
            self.assertEqual(p2.returncode, 0)
            self.assertIn("合规", p2.stdout)

    def _check_workflow_json(self, workflow_text):
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), workflow_text)
            p = run_kit(["check", "--root", str(root), "--json"])
            return p, json.loads(p.stdout)

    def test_check_evaluates_static_runs_on_expressions_for_six_macos_jobs(self):
        variants = [
            ("ternary", '"${{ matrix.vm == \'macos-latest\' && \'macos-latest\' || \'ubuntu-latest\' }}"'),
            ("neq", '"${{ matrix.vm != \'ubuntu-latest\' && \'macos-latest\' || \'ubuntu-latest\' }}"'),
            ("bracket", '"${{ matrix[\'vm\'] }}"'),
            ("bracket-double", "'${{ matrix[\"vm\"] }}'"),
            ("fallback", '"${{ matrix.vm || \'ubuntu-latest\' }}"'),
            ("format", '"${{ format(\'{0}\', matrix.vm) }}"'),
        ]
        for label, runs_on_yaml in variants:
            with self.subTest(label=label):
                wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
                      "        vm: [macos-latest]\n"
                      "        part: [1, 2, 3, 4, 5, 6]\n"
                      "    runs-on: " + runs_on_yaml + "\n"
                      "    steps:\n      - run: echo hi\n")
                p, out = self._check_workflow_json(wf)
                self.assertEqual(p.returncode, 1, label + p.stderr + p.stdout)
                self.assertFalse(out["ok"])
                self.assertEqual(out["totals"], {"jobs": 6, "macos_jobs": 6})
                self.assertTrue(any("macOS" in v and "6" in v for v in out["violations"]))

    def test_check_compares_runner_expressions_case_insensitively(self):
        cases = [
            ("eq-macos", "${{ matrix.vm == 'MacOS-Latest' && 'macos-latest' || 'ubuntu-latest' }}",
             "macos-latest", 6, 6, 1),
            ("eq-ubuntu", "${{ matrix.vm == 'MacOS-Latest' && 'macos-latest' || 'ubuntu-latest' }}",
             "ubuntu-latest", 6, 0, 0),
            ("neq-macos", "${{ matrix.vm != 'UBUNTU-LATEST' && 'macos-latest' || 'ubuntu-latest' }}",
             "macos-latest", 6, 6, 1),
            ("neq-ubuntu", "${{ matrix.vm != 'UBUNTU-LATEST' && 'macos-latest' || 'ubuntu-latest' }}",
             "ubuntu-latest", 6, 0, 0),
        ]
        for label, expr, vm, jobs, macos_jobs, rc in cases:
            with self.subTest(label=label):
                wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
                      "        vm: [%s]\n"
                      "        part: [1, 2, 3, 4, 5, 6]\n"
                      "    runs-on: \"%s\"\n"
                      "    steps:\n      - run: echo hi\n" % (vm, expr))
                p, out = self._check_workflow_json(wf)
                self.assertEqual(p.returncode, rc, label + p.stderr + p.stdout)
                self.assertEqual(out["ok"], rc == 0, label)
                self.assertEqual(out["totals"], {"jobs": jobs, "macos_jobs": macos_jobs}, label)

    def test_check_flattens_list_runs_on_result_into_runner_labels(self):
        entries = "\n".join(
            "          - {os: macos-latest, part: %d/6, runners: [macos-latest, x64]}" % i for i in range(1, 7))
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
              "        include:\n" + entries + "\n"
              "    runs-on: ${{ matrix.runners }}\n"
              "    steps:\n      - run: echo hi\n")
        p, out = self._check_workflow_json(wf)
        self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
        self.assertFalse(out["ok"])
        self.assertEqual(out["totals"], {"jobs": 6, "macos_jobs": 6})

    def test_check_fails_closed_on_unresolved_runs_on_expressions(self):
        for expr in ("${{ inputs.runner }}", "${{ needs.prep.outputs.os }}"):
            with self.subTest(expr=expr):
                wf = ("name: ci\non: [push]\njobs:\n  test:\n"
                      "    runs-on: " + expr + "\n"
                      "    steps:\n      - run: echo hi\n")
                p, out = self._check_workflow_json(wf)
                self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
                self.assertFalse(out["ok"])
                self.assertTrue(out["violations"])
                self.assertTrue(out["suggestions"])
                self.assertTrue(any(expr in v for v in out["violations"]))
                unresolved = out["workflows"][0]["jobs"][0]["unresolved"]
                self.assertEqual(unresolved[0]["file"], "ci.yml")
                self.assertEqual(unresolved[0]["job"], "test")
                self.assertEqual(unresolved[0]["expression"], expr)

    def test_check_ignores_unreferenced_matrix_os_runner_keys_for_fixed_runs_on(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
              "        os: [macos-latest]\n"
              "        runner: [macos-latest]\n"
              "        runs-on: [macos-latest]\n"
              "        shard: [1, 2, 3, 4, 5, 6]\n"
              "    runs-on: ubuntu-latest\n"
              "    steps:\n      - run: echo hi\n")
        p, out = self._check_workflow_json(wf)
        self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
        self.assertTrue(out["ok"])
        self.assertEqual(out["totals"], {"jobs": 6, "macos_jobs": 0})
        self.assertEqual(out["workflows"][0]["jobs"][0]["count"], 6)

    def test_check_expands_static_fromjson_matrix_and_blocks_six_macos(self):
        payload = '{"vm":["macos-latest"],"needle":["it\'\'s"],"part":[1,2,3,4,5,6]}'
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n"
              "      matrix: ${{ fromJSON('[payload]') }}\n"
              "    runs-on: ${{ matrix.vm }}\n"
              "    steps:\n      - run: echo hi\n").replace("[payload]", payload)
        p, out = self._check_workflow_json(wf)
        self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
        self.assertFalse(out["ok"])
        self.assertEqual(out["totals"], {"jobs": 6, "macos_jobs": 6})
        self.assertTrue(any("macOS" in v and "6" in v for v in out["violations"]))

    def test_check_fails_closed_on_dynamic_matrix_and_axis_expressions(self):
        cases = {
            "dynamic-matrix": (
                "name: ci\non: [push]\njobs:\n  test:\n    strategy:\n"
                "      matrix: ${{ fromJSON(needs.plan.outputs.matrix) }}\n"
                "    runs-on: ubuntu-latest\n"
                "    steps:\n      - run: echo hi\n",
                "${{ fromJSON(needs.plan.outputs.matrix) }}"),
            "dynamic-axis": (
                "name: ci\non: [push]\njobs:\n  test:\n    strategy:\n      matrix:\n"
                "        vm: [macos-latest]\n"
                "        part: ${{ fromJSON(needs.plan.outputs.parts) }}\n"
                "    runs-on: ${{ matrix.vm }}\n"
                "    steps:\n      - run: echo hi\n",
                "${{ fromJSON(needs.plan.outputs.parts) }}"),
        }
        for label, (wf, expr) in cases.items():
            with self.subTest(label=label):
                p, out = self._check_workflow_json(wf)
                self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
                self.assertFalse(out["ok"])
                self.assertTrue(out["violations"])
                self.assertTrue(out["suggestions"])
                self.assertTrue(any(expr in v for v in out["violations"]))

    def test_init_budget_notes_warn_about_unresolved_expressions(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    strategy:\n"
              "      matrix: ${{ fromJSON(inputs.matrix) }}\n"
              "    runs-on: ubuntu-latest\n"
              "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with(Path(d), wf)
            p = run_kit(["init", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            budget = json.loads((root / ".factory" / "ci-budget.json").read_text(encoding="utf-8"))
            notes = budget["recommended_shards"]["notes"]
            self.assertTrue(any("未解析" in n and "inputs.matrix" in n for n in notes))



class CiWaitLinkageTest(unittest.TestCase):
    def _root_with_pump(self, d, workflow_text, ci_wait_s, timeout_minutes=35, pump_text=None,
                        config=None, extra_workflows=None, workflow_name="ci.yml"):
        root = Path(d) / "repo"
        root.mkdir()
        write_json(root / ".factory" / "ci-budget.json", {
            "schema": 1, "project": "p", "visibility": "unknown",
            "account_limits": {"max_total_jobs": 20, "max_macos_jobs": 5},
            "runners": [], "recommended_shards": {}, "local_precheck": [],
            "generated_at": "2026-01-01T00:00:00Z"})
        wfdir = root / ".github" / "workflows"
        wfdir.mkdir(parents=True)
        wf = workflow_text.replace("__TIMEOUT__", str(timeout_minutes))
        (wfdir / workflow_name).write_text(wf, encoding="utf-8")
        for name, text in (extra_workflows or {}).items():
            (wfdir / name).write_text(text, encoding="utf-8")
        (root / "scripts").mkdir()
        text = pump_text if pump_text is not None else ("CI_WAIT_S = %d\n" % ci_wait_s)
        (root / "scripts" / "pump.py").write_text(text, encoding="utf-8")
        if config is not None:
            (root / ".factory" / "config").write_text(config, encoding="utf-8")
        return root

    def _run_check(self, root):
        p = run_kit(["check", "--root", str(root), "--json"])
        return p, json.loads(p.stdout)

    def test_no_pump_unaffected_exit_0(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d) / "repo"
            root.mkdir()
            write_json(root / ".factory" / "ci-budget.json", {
                "schema": 1, "project": "p", "visibility": "unknown",
                "account_limits": {"max_total_jobs": 20, "max_macos_jobs": 5},
                "runners": [], "recommended_shards": {}, "local_precheck": [],
                "generated_at": "2026-01-01T00:00:00Z"})
            wfdir = root / ".github" / "workflows"
            wfdir.mkdir(parents=True)
            (wfdir / "ci.yml").write_text("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n    timeout-minutes: 35\n    steps:\n      - run: echo hi\n", encoding="utf-8")
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            out = json.loads(p.stdout)
            self.assertIsNone(out["ci_wait_check"])

    def test_pump_pass(self):
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, "name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n    timeout-minutes: __TIMEOUT__\n    steps:\n      - run: echo hi\n", 3600, 35)
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertTrue(out["ci_wait_check"]["ok"] is True)

    def test_pump_fail_2400(self):
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, "name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n    timeout-minutes: __TIMEOUT__\n    steps:\n      - run: echo hi\n", 2400, 35)
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 1)
            self.assertTrue(any("CI_WAIT_S" in v and "2700" in v for v in out["violations"]))

    def test_pump_fail_55(self):
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, "name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n    timeout-minutes: __TIMEOUT__\n    steps:\n      - run: echo hi\n", 3600, 55)
            p, _out = self._run_check(root)
            self.assertEqual(p.returncode, 1)

    def test_pump_parsing_ignores_comment_string_and_prefix_and_supports_annotation(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
              "    timeout-minutes: 35\n    steps:\n      - run: echo hi\n")
        cases = [
            ("comment-99999-before-real", "# CI_WAIT_S = 99999\nFAC_CI_WAIT_S = 99999\nCI_WAIT_S = 2400\n", 2400, 1),
            ("comment-2400-before-real", "# CI_WAIT_S = 2400\nCI_WAIT_S = 3600\n", 3600, 0),
            ("string-literal", "NOTE = 'CI_WAIT_S = 99999'\nCI_WAIT_S = 2400\n", 2400, 1),
            ("annotation-pass", "CI_WAIT_S: int = 3600\n", 3600, 0),
            ("annotation-fail", "CI_WAIT_S: int = 2400\n", 2400, 1),
            ("nested-not-top", "def f():\n    CI_WAIT_S = 99999\nCI_WAIT_S = 2400\n", 2400, 1),
        ]
        for label, pump, want_s, rc in cases:
            with self.subTest(label=label), tempfile.TemporaryDirectory() as d:
                root = self._root_with_pump(d, wf, 0, pump_text=pump)
                p, out = self._run_check(root)
                self.assertEqual(p.returncode, rc, label + p.stderr + p.stdout)
                self.assertEqual(out["ci_wait_check"]["ci_wait_s"], want_s, label)

    def test_timeout_minutes_empty_string_fails_closed(self):
        for label, raw in (("empty", '""'), ("blank", '"   "')):
            wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
                  "    timeout-minutes: %s\n    steps:\n      - run: echo hi\n" % raw)
            with self.subTest(label=label), tempfile.TemporaryDirectory() as d:
                root = self._root_with_pump(d, wf, 3600)
                p, out = self._run_check(root)
                self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
                self.assertFalse(out["ok"])
                self.assertFalse(out["ci_wait_check"]["ok"])
                self.assertTrue(any("timeout-minutes" in v for v in out["violations"]))

    def test_pump_non_literal_ci_wait_s_fails_closed(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
              "    timeout-minutes: 35\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            pump = "import os\nCI_WAIT_S = int(os.environ.get('CI_WAIT_S', '3600'))\n"
            root = self._root_with_pump(d, wf, 0, pump_text=pump)
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
            self.assertFalse(out["ok"])
            self.assertTrue(any("CI_WAIT_S" in v for v in out["violations"]))

    def test_pump_non_utf8_returns_json_fail_closed_without_traceback(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
              "    timeout-minutes: 35\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, wf, 3600)
            (root / "scripts" / "pump.py").write_bytes(b"\xff\xfeCI_WAIT_S = 3600\n")
            p = run_kit(["check", "--root", str(root), "--json"])
            self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
            self.assertNotIn("Traceback", p.stderr)
            out = json.loads(p.stdout)
            self.assertFalse(out["ok"])
            self.assertTrue(out["violations"])
            self.assertFalse(out["ci_wait_check"]["ok"])

    def test_pump_without_ci_wait_s_returns_none(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
              "    timeout-minutes: 35\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, wf, 0, pump_text="OTHER = 1\n")
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertIsNone(out["ci_wait_check"])

    def test_missing_timeout_minutes_counts_as_github_default_360(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
              "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, wf, 100)
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
            self.assertFalse(out["ok"])
            self.assertEqual(out["ci_wait_check"]["max_timeout_minutes"], 360)
            self.assertTrue(any("360" in v for v in out["violations"]))

    def test_timeout_minutes_expression_static_and_fail_closed(self):
        wf_static = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
                     "    timeout-minutes: ${{ 35 }}\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, wf_static, 3600)
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertEqual(out["ci_wait_check"]["max_timeout_minutes"], 35)
        wf_bad = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
                  "    timeout-minutes: ${{ fromJSON(needs.plan.outputs.timeout) }}\n"
                  "    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, wf_bad, 1)
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
            self.assertFalse(out["ok"])
            self.assertFalse(out["ci_wait_check"]["ok"])
            self.assertTrue(any("timeout-minutes" in v for v in out["violations"]))

    def test_ci_wait_floor_3600_matches_pump_b(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
              "    timeout-minutes: 35\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, wf, 2700)
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
            self.assertTrue(any("3600" in v for v in out["violations"]))

    def test_ci_wait_scope_skips_push_workflow_not_triggered_by_pump(self):
        wf = ("name: check\non:\n  push:\n    branches: [main, 'ci/**']\njobs:\n  test:\n"
              "    runs-on: ubuntu-latest\n    timeout-minutes: 35\n    steps:\n      - run: echo hi\n")
        pages = ("name: pages\non:\n  push:\n    branches: [main]\njobs:\n  deploy:\n"
                 "    runs-on: ubuntu-latest\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(
                d, wf, 3600, config="FAC_CI_WORKFLOW=check.yml\nFAC_CI_PREFIX=ci/\n",
                extra_workflows={"pages.yml": pages}, workflow_name="check.yml")
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertEqual(out["ci_wait_check"]["max_timeout_minutes"], 35)

    def test_ci_wait_floor_enforced_without_push_or_with_dispatch_only_workflow(self):
        dispatch = ("name: dispatch-ci\non: workflow_dispatch\njobs:\n  test:\n"
                    "    runs-on: ubuntu-latest\n    timeout-minutes: __TIMEOUT__\n"
                    "    steps:\n      - run: echo hi\n")
        cases = [
            ("no-push-low", dispatch, 100, None, "dispatch.yml", 1),
            ("no-push-floor-ok", dispatch, 3600, None, "dispatch.yml", 0),
            ("dispatch-target-low", dispatch, 100, "FAC_CI_WORKFLOW=dispatch.yml\n", "dispatch.yml", 1),
            ("dispatch-target-floor-ok", dispatch, 3600, "FAC_CI_WORKFLOW=dispatch.yml\n", "dispatch.yml", 0),
            ("dispatch-target-by-name", dispatch, 3600, "FAC_CI_WORKFLOW=dispatch-ci\n", "dispatch.yml", 0),
            ("dispatch-target-timeout-too-long", dispatch, 3600, "FAC_CI_WORKFLOW=dispatch.yml\n", "dispatch.yml", 1),
        ]
        for label, wf, wait_s, cfg, name, rc in cases:
            timeout = 55 if label == "dispatch-target-timeout-too-long" else 35
            with self.subTest(label=label), tempfile.TemporaryDirectory() as d:
                root = self._root_with_pump(d, wf, wait_s, timeout_minutes=timeout,
                                            config=cfg, workflow_name=name)
                p, out = self._run_check(root)
                self.assertEqual(p.returncode, rc, label + p.stderr + p.stdout)
                self.assertEqual(out["ok"], rc == 0, label)
                if rc == 1:
                    self.assertTrue(any("CI_WAIT_S" in v for v in out["violations"]), label + str(out))
                if cfg:
                    self.assertEqual(out["ci_wait_check"]["max_timeout_minutes"], timeout, label)

    def test_ci_wait_missing_target_workflow_fails_closed(self):
        wf = ("name: ci\non: [push]\njobs:\n  test:\n    runs-on: ubuntu-latest\n"
              "    timeout-minutes: 35\n    steps:\n      - run: echo hi\n")
        with tempfile.TemporaryDirectory() as d:
            root = self._root_with_pump(d, wf, 3600, config="FAC_CI_WORKFLOW=missing.yml\n")
            p, out = self._run_check(root)
            self.assertEqual(p.returncode, 1, p.stderr + p.stdout)
            self.assertFalse(out["ok"])
            self.assertTrue(any("FAC_CI_WORKFLOW" in v and "missing.yml" in v for v in out["violations"]))


class EvidenceShTest(unittest.TestCase):
    def _run_evidence(self, root):
        env = dict(os.environ)
        env["FAC_PROJECT_ROOT"] = str(root)
        return subprocess.run(["bash", str(ROOT / ".factory" / "evidence.sh")], env=env, capture_output=True, text=True)

    def test_evidence_sh_skip_and_detail(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            root = base / "repo"
            root.mkdir()
            (root / "scripts").mkdir()
            fd = root / "_tmp" / "factory"
            for sub in ("receipts", "cg-cache", "fulltest", "sessions", "start-m2"):
                (fd / sub).mkdir(parents=True)
            (fd / "realjob").mkdir(parents=True)
            import json as _j, time as _t
            now = _t.time()
            def ts(x): return _t.strftime("%Y-%m-%dT%H:%M:%SZ", _t.gmtime(x))
            rows = [{"t": ts(now-100), "ph": "end", "rc": 1} for _ in range(3)] + [{"t": ts(now-100), "ph": "end", "rc": 137}, {"t": ts(now-100), "ph": "end", "rc": 0}]
            (fd / "cost.jsonl").write_text("".join(_j.dumps(r)+"\n" for r in rows), encoding="utf-8")
            p = self._run_evidence(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertIn("其他退出码 4 件（rc=1 3 件、rc=137 1 件）", p.stdout)
            self.assertIn("1 件活", p.stdout)

    def test_evidence_sh_keeps_fulltest_live_job_and_skips_metadata_dirs(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d) / "repo"
            root.mkdir()
            (root / "scripts").mkdir()
            fd = root / "_tmp" / "factory"
            for sub in ("receipts", "cg-cache", "fulltest"):
                (fd / sub).mkdir(parents=True)
            (fd / "fulltest" / "out-1").mkdir()
            (fd / "fulltest" / "out-1" / "rc").write_text("0\n", encoding="utf-8")
            p = self._run_evidence(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertIn("1 件活", p.stdout)
            self.assertIn("fulltest", p.stdout)
            self.assertNotIn("receipts", p.stdout)
            self.assertNotIn("cg-cache", p.stdout)
            (fd / "fulltest" / "brief.md").write_text("角色：作者\n", encoding="utf-8")
            p = self._run_evidence(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertIn("1 件活", p.stdout)
            self.assertIn("fulltest", p.stdout)

    def test_evidence_sh_other_zero_and_non_scalar_rc(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d) / "repo"
            root.mkdir()
            (root / "scripts").mkdir()
            fd = root / "_tmp" / "factory"
            fd.mkdir(parents=True)
            import json as _j, time as _t
            now = _t.time()
            def ts(x): return _t.strftime("%Y-%m-%dT%H:%M:%SZ", _t.gmtime(x))
            rows = [{"t": ts(now-100), "ph": "end", "rc": 0}, {"t": ts(now-100), "ph": "end", "rc": 0}]
            (fd / "cost.jsonl").write_text("".join(_j.dumps(r)+"\n" for r in rows), encoding="utf-8")
            p = self._run_evidence(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertIn("其他退出码 0 件", p.stdout)
            bad = [{"t": ts(now-100), "ph": "end", "rc": [1, 2], "fail_kind": {"a": 1}},
                   {"t": ts(now-100), "ph": "end", "rc": {"code": 9}}]
            (fd / "cost.jsonl").write_text("".join(_j.dumps(r)+"\n" for r in bad), encoding="utf-8")
            p = self._run_evidence(root)
            self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
            self.assertNotIn("Traceback", p.stderr)
            self.assertIn("其他退出码 2 件", p.stdout)

class PilotTest(unittest.TestCase):
    def test_repo_pilot_artifacts_exist_and_check_passes(self):
        budget_path = ROOT / ".factory" / "ci-budget.json"
        self.assertTrue(budget_path.is_file(), "本仓试点 .factory/ci-budget.json 不存在")
        budget = json.loads(budget_path.read_text(encoding="utf-8"))
        self.assertEqual(budget["schema"], 1)
        self.assertEqual(budget["project"], "agent-factory")
        for cmd in ("python3 scripts/repo-check.py .", "python3 scripts/orphans.py .",
                    "python3 scripts/portability.py ."):
            self.assertIn(cmd, budget["local_precheck"])
        self.assertFalse(any("selfcheck" in c for c in budget["local_precheck"]))
        skill = ROOT / ".agents" / "skills" / "ci-agent-factory" / "SKILL.md"
        self.assertTrue(skill.is_file())
        text = skill.read_text(encoding="utf-8")
        self.assertTrue(text.startswith("---\nname: ci-agent-factory\ndescription:"))
        for bad in ("/home/", "DwDestiny"):
            self.assertNotIn(bad, text)
            self.assertNotIn(bad, budget_path.read_text(encoding="utf-8"))
        self.assertIn("$HOME/.claude/skills/factory/scripts/ci_kit.py", text)
        target = "../../.agents/skills/ci-agent-factory"
        for base_rel in (".claude/skills", ".agent/skills"):
            link = ROOT / base_rel / "ci-agent-factory"
            self.assertTrue(os.path.islink(str(link)), "%s/ci-agent-factory 应是软链接" % base_rel)
            self.assertEqual(os.readlink(str(link)), target)
            self.assertFalse(os.path.isabs(os.readlink(str(link))))
            self.assertTrue((link.parent / target).resolve().is_dir())
        p = run_kit(["check", "--root", str(ROOT), "--json"], cwd=ROOT)
        self.assertEqual(p.returncode, 0, p.stderr + p.stdout)
        out = json.loads(p.stdout)
        self.assertTrue(out["ok"])
        p2 = run_kit(["check"], cwd=ROOT)
        self.assertEqual(p2.returncode, 0, p2.stderr + p2.stdout)


if __name__ == "__main__":
    unittest.main()
