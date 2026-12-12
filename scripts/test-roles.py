"""Exercise the real CLI with three isolated, offline workers."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

fac = Path(__file__).resolve().parents[1] / "fac"


def call(*args, ok=True, stdin="", **config):
    r = subprocess.run([str(fac), *args], env={**env, **config}, cwd=repo,
                       input=stdin, capture_output=True, text=True, timeout=15)
    assert (r.returncode == 0) == ok, (args, r.stdout, r.stderr)
    return r.stdout if ok else r.stderr


def change(*pairs):
    msg = call("roles", "preview", *pairs)
    return msg.split("fac roles confirm ")[1].split()[0]


def apply(*pairs):
    call("roles", "confirm", change(*pairs), *pairs)


with tempfile.TemporaryDirectory() as tmp:
    repo = Path(tmp).resolve()
    cfg = repo / "home"
    config = cfg / "roles.json"
    env = dict(os.environ, HOME=str(repo), FAC_HOME=str(cfg), FAC_ENGINES="alpha beta gamma",
               FAC_NO_QUEUE="1", FAC_UPDATE_CHECK="off", FAC_FORGE="custom",
               FAC_CLOUD="off", FAC_NO_GOAL="fixture", FAC_NO_DESIGN="fixture")
    for key in ("FAC_AUTHOR", "FAC_HOST", "FAC_BASE"):
        env.pop(key, None)
    (cfg / "engines").mkdir(parents=True)
    for name in ("alpha", "beta", "gamma"):
        worker = cfg / "engines" / name
        worker.write_text("""#!/bin/sh
cp "$2" "$3/brief"
echo "$FAC_WORKER_ROLE" > "$3/stdout.txt"
""")
        worker.chmod(0o755)
    assert "alpha" in call("灵活调岗")
    assert call("roles", "show") == call("灵活调岗")
    assert "未保存" in call("roles", "preview", "主力=beta")
    assert "取消" in call("roles", "edit", stdin="beta\n取消\n")
    for bad in ("主力=alpha,beta", "主力=missing", "执行=alpha,alpha", "生图=../alpha",
                "执行=alpha;echo", "作者=auto", "坏/岗=alpha"):
        call("roles", "preview", bad, ok=False)
    call("roles", "confirm", "invalid", "主力=beta", ok=False)
    assert not config.exists()
    def git(*args):
        subprocess.run(["git", *args], cwd=repo, env=env, capture_output=True, check=True)
    git("init", "-q", "-b", "main")
    git("-c", "user.name=fixture", "-c", "user.email=test@example.invalid",
        "commit", "--allow-empty", "-qm", "fixture")
    git("update-ref", "refs/remotes/origin/main", "HEAD")
    git("switch", "-qc", "sample")
    job = repo / "_tmp/factory/sample"
    job.mkdir(parents=True)
    (job / "brief.md").write_text("任务")
    def run(role, name="auto", **kwargs):
        return call("run", name, "sample", str(repo), "10", role, **kwargs)
    call("next", "生图", ok=False)
    stale = change("生图=alpha")
    apply("主力=beta", "执行=alpha,beta", "生图=gamma", "配音=alpha", "验收=beta")
    assert config.stat().st_mode & 0o777 == 0o600
    call("roles", "confirm", stale, "生图=alpha", ok=False)
    assert "主力：beta" in call("roles")
    assert call("next", "配音").startswith("alpha ")
    assert call("next", "验收", "--not", "alpha").startswith("beta ")
    call("next", "验收", "--not", "beta-cloud", ok=False)
    call("next", "生图", FAC_ENGINES="alpha beta", ok=False)
    call("plan", "sample", "alpha", "生图", ok=False)
    call("go", "alpha", "sample", str(repo), "10", "生图", ok=False)
    run("生图", "beta", ok=False)
    run("主力")
    assert "主力负责" in (job / "out-beta/brief").read_text()
    run("生图")
    assert "生成图片" in (job / "out-gamma/brief").read_text()
    run("执行")
    assert (job / "out-alpha/stdout.txt").read_text().strip() == "作者"
    assert call("next", "作者").startswith("beta ")
    run("审查", "alpha", ok=False)
    run("审查")
    assert (job / "out-beta/stdout.txt").read_text().strip() == "审查"
    apply("生图=alpha")
    assert call("next", "生图").startswith("alpha ")
    assert call("next", "主力").startswith("beta ")
    apply("生图=-")
    run("生图", ok=False)
    before = config.read_bytes()
    assert "已取消" in call("roles", "edit", stdin="alpha\n" + "\n"*8 + "否\n")
    assert config.read_bytes() == before
    apply("重置")
    assert "尚未调岗" in call("roles")
    assert not config.exists()
    assert "已保存" in call("roles", "edit", stdin="alpha\n" + "\n"*8 + "确认\n")
    assert json.loads(config.read_text()) == {"主力": ["alpha"]}
    config.write_text("broken")
    run("作者", ok=False)
    print("调岗预览、确认、取消、换岗、回避、真实派工流程与恢复默认通过（离线替身）")
