echo "== 代码知识图谱双后端与集成自检（codegraph）"
# 全程离线：不装真 codegraph/spannercg。假的 CLI 替身放在 $T/cgbin 并排到 PATH 最前，假 git 仓都建在 $T 下，跑完随夹具收走。
# 探针直接 import scripts/ 里的图谱模块和接入方（impact、impact_chains、flow、places）；repo-check.py 是整份脚本，探针起子进程跑。
cat > "$T/cgbin-codegraph" <<'PY'
#!/usr/bin/env python3
# 假 codegraph / 假 spannercg 共用这一份：认 status / init / sync / affected / impact / cycles。行为由环境变量给：
#   CG_FAKE=good 正常（缺省）、bad 一律退 3、slow 睡 8 秒；CG_FAKE_OUT 是一份 JSON 文件，里面的键并进每次的输出。
#   CG_FAKE_SHAPE=v167 模拟真实 codegraph v1.6.7 契约：status 出 pendingChanges/index；有 init；
#   affected/impact/cycles 不带新鲜度字段；cycles 退 1。CG_FAKE_RECORD 记 stdin/argv；CG_FAKE_CYCLES=rc2|badjson 反向降级。
import json, os, subprocess, sys, time
name = os.path.basename(sys.argv[0]); a = sys.argv[1:]; mode = os.environ.get("CG_FAKE", "good")
v167 = os.environ.get("CG_FAKE_SHAPE") == "v167"
if mode == "slow":
    time.sleep(8); print("fake %s 太慢" % name, file=sys.stderr); sys.exit(1)
if mode == "bad":
    print("fake %s 坏了" % name, file=sys.stderr); sys.exit(3)
head = subprocess.run(["git", "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode().strip()
def out(d, with_state=True):
    if v167:
        base = {"ok": True, "pendingChanges": {"added": 0, "modified": 0, "removed": 0}, "worktreeMismatch": None,
                "rebuildInProgress": False, "index": {"state": "complete", "filesNeedingReindex": 0}} if with_state else {"ok": True}
    else:
        base = {"ok": True, "indexedCommit": head, "complete": True, "edges": []}
    base.update(d)
    if os.environ.get("CG_FAKE_OUT"):
        with open(os.environ["CG_FAKE_OUT"], encoding="utf-8") as f: base.update(json.load(f))
    print(json.dumps(base))
def rec(data):
    p = os.environ.get("CG_FAKE_RECORD")
    if p:
        with open(p, "a", encoding="utf-8") as f: f.write(data)
if a[:1] == ["status"]: out({})
elif a[:1] == ["init"]:
    if not v167:
        print("假 %s 不认识 %s" % (name, a), file=sys.stderr); sys.exit(2)
    os.makedirs(".codegraph", exist_ok=True)
    with open(".codegraph/.init-calls", "a", encoding="utf-8") as f: f.write(" ".join(a) + "\n")
    with open(".codegraph/.calls", "a", encoding="utf-8") as f: f.write("init\n")
    print(json.dumps({"ok": True}))
elif a[:1] == ["sync"]:
    os.makedirs(".codegraph", exist_ok=True)
    if v167:
        with open(".codegraph/.calls", "a", encoding="utf-8") as f: f.write("sync\n")
    with open(".codegraph/.sync-cwd", "w", encoding="utf-8") as f: f.write(os.getcwd())
    sys.exit(0)
elif a[:1] == ["affected"]:
    raw = sys.stdin.read()
    if v167:
        rec(raw)
        out({"affectedTests": ["tests/test_contract_extra.py"], "crossTierFiles": []}, with_state=False)
    else:
        lines = raw.splitlines()
        files = [l[6:] for l in lines if l.startswith("+++ b/")]
        if not files: files = [l.strip() for l in lines if l.strip() and not l.startswith("diff ")]
        out({"covered_files": [f for f in files if f.endswith(".py")], "uncovered_files": [f for f in files if not f.endswith(".py")],
             "tests": ["tests/test_feat_extra.py"], "cross_tier_files": [], "callers": [], "symbols": []})
elif a[:1] == ["impact"]:
    if v167:
        rec(json.dumps(a) + "\n")
        out({"affected": [{"id": "root-1", "name": "entry", "filePath": "src/entry.py", "startLine": 5}],
             "definitions": [{"id": "def-1", "name": "foo", "filePath": "dir/foo.py", "startLine": 1,
                              "affected": [{"id": "n1", "name": "bar", "filePath": "src/bar.py", "startLine": 10},
                                           {"id": "n2", "name": "baz", "filePath": "src/baz.py", "startLine": 20}],
                              "edges": [{"source": "n1", "target": "n2"}]}]}, with_state=False)
    else:
        out({"nodes": a[a.index("--json") + 1:], "non_leaf_callers": [], "cross_repo_hits": []})
elif a[:1] == ["cycles"]:
    if v167:
        bad = os.environ.get("CG_FAKE_CYCLES", "")
        if bad == "rc2":
            print("fake cycles 坏了", file=sys.stderr); sys.exit(2)
        if bad == "badjson":
            print("not json"); sys.exit(1)
        out({"count": 1, "cycles": [["a.py", "b.py", "a.py"]]}, with_state=False)
        sys.exit(1)
    else:
        out({"cycles": [["b.py", "a.py", "b.py"], "a.py -> b.py -> a.py", ["a.py", "b.py"]]})   # 三种写法转的是同一个环
else:
    print("假 %s 不认识 %s" % (name, a), file=sys.stderr); sys.exit(2)
PY
mkdir -p "$T/cgbin"; cp "$T/cgbin-codegraph" "$T/cgbin/codegraph"; cp "$T/cgbin-codegraph" "$T/cgbin/spannercg"; chmod +x "$T/cgbin"/*
cat > "$T/cg_probe.py" <<'PY'
import ast, hashlib, io, json, os, re, shutil, stat, subprocess, sys, time, tokenize
H, T = sys.argv[1], sys.argv[2]
S = os.path.join(H, "scripts")
sys.path.insert(0, S)
BIN = os.path.join(T, "cgbin")
os.environ["PATH"] = BIN + os.pathsep + os.environ.get("PATH", "")
for k in list(os.environ):
    if k.startswith(("FAC_CODEGRAPH", "FAC_SPANNERCG", "FAC_REMOTE_CODEGRAPH", "CG_FAKE")): os.environ.pop(k, None)
import codegraph, codegraph_brief, impact, impact_chains, placing, places
import flow

NOBIN = os.path.join(T, "没有这个目录", "nope")   # 设成它就是“这台机器没装”
def use(**kv):   # 每条用例自己定：开不开、用哪个后端、CLI 在哪
    for k in list(os.environ):
        if k.startswith(("FAC_CODEGRAPH", "FAC_SPANNERCG", "FAC_REMOTE_CODEGRAPH", "CG_FAKE")): os.environ.pop(k, None)
    os.environ.update({k: v for k, v in kv.items() if v is not None})
def w(root, rel, text):
    p = os.path.join(root, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f: f.write(text)
def git(cwd, *a):
    p = subprocess.run(["git", "-c", "gc.auto=0", "-c", "maintenance.auto=false", "-C", cwd] + list(a), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    assert p.returncode == 0, (a, p.stderr.decode("utf-8", "replace"))
    return p.stdout.decode("utf-8", "replace")
def repo(name, files):
    bare = os.path.join(T, name + ".git"); git(T, "init", "-q", "--bare", bare)
    r = os.path.join(T, name); subprocess.run(["git", "clone", "-q", bare, r], check=True)
    for k, v in files.items(): w(r, k, v)
    git(r, "add", "-A"); git(r, "commit", "-qm", "init"); git(r, "push", "-q", "origin", "HEAD:main"); git(r, "fetch", "-q")
    return r
def uncache(root): shutil.rmtree(os.path.join(root, "_tmp", "factory", "cg-cache"), ignore_errors=True)   # 新鲜结果会落缓存，用例之间不串
def commit(r, msg="改"):
    git(r, "add", "-A"); git(r, "commit", "-qm", msg)
def head(r): return git(r, "rev-parse", "HEAD").strip()

SMALL = repo("cg-small", {"a.py": "x=1\n", "README.md": "# 小仓\n", "deploy.sh": "#!/bin/bash\necho hi\n"})
SHELL = repo("cg-shell", {("s%02d.sh" % i): "#!/bin/bash\necho %d\n" % i for i in range(12)})
BIGFILES = {("m%02d.py" % i): "def run():\n    return %d\n" % i for i in range(60)}
BIGFILES.update({"a.py": "import b\n", "b.py": "from a import x\n", ".gitignore": "_tmp/\n"})
BIG = repo("cg-big", BIGFILES)
CHAIN = lambda i, ps: {"id": i, "paths": ps, "contracts": [], "maps": [], "assertions": []}
CFG = {"rules": [{"paths": ["src/feat.py"], "tests": ["tests/test_feat.py"], "features": []}], "leaf_ui_paths": ["ui/**"], "chains": [CHAIN("feat", ["src/feat.py"]), CHAIN("deploy", ["deploy/**"])]}
CP = repo("cg-plan", {"src/feat.py": "def run():\n    return 1\n", "tests/test_feat.py": "import feat\n", "tests/test_feat_extra.py": "import json\n",
                      ".gitignore": "_tmp/\n", ".factory/impact.json": json.dumps(CFG) + "\n", "ui/x.js": "export const x = 1;\n"})
REAL = repo("cg-real", {"src/a.py": "def foo():\n    return 1\n", "src/b.py": "import a\n", ".gitignore": "_tmp/\n"})
T2FILES = {("t%02d.py" % i): "def run():\n    return %d\n" % i for i in range(60)}
T2FILES.update({"README.md": "# tier2\n", ".gitignore": "_tmp/\n", ".factory/topology.json": "{}\n"})
T2 = repo("cg-tier2", T2FILES)

def s_tier():
    use()
    assert not os.path.isdir(os.path.join(SMALL, ".codegraph")) and not os.path.isdir(os.path.join(SHELL, ".codegraph"))
    got = []
    for r in (SMALL, SHELL):
        p = codegraph.profile_project(r)
        assert (p["tier"], p["provider"]) == (3, "none") and p["degraded_reason"], p
        st = codegraph.status(r, r)
        en = codegraph.ensure_worktree_index(r, r, auto_init=True)
        assert st["provider"] == "none" and st["degraded_reason"] and not st["ok"], st
        assert en["provider"] == "none" and en["degraded_reason"] and not en["ok"], en
        assert not os.path.isdir(os.path.join(r, ".codegraph")), r
        got.append("%d 个受支持源码文件" % p["supported_files"])
    big = codegraph.profile_project(BIG)
    assert (big["tier"], big["provider"]) == (1, "codegraph") and big["supported_files"] >= 50, big
    return "纯 Shell 仓/3 文件小仓 Tier 3 零落盘（%s），60 文件仓选 Tier 1 codegraph" % "、".join(got)

def s_off():
    use(FAC_CODEGRAPH="off")
    calls = []
    def spy(*a, **k):
        calls.append(a); raise AssertionError("FAC_CODEGRAPH=off 还起了子进程")
    real, codegraph._run = codegraph._run, spy
    try:
        outs = [codegraph.status(BIG, BIG), codegraph.affected(BIG, BIG, "origin/main"), codegraph.impact(BIG, ["a.py"]), codegraph.cycles(BIG),
                codegraph.ensure_worktree_index(BIG, BIG, auto_init=True)]
    finally:
        codegraph._run = real
    assert not calls, calls
    assert all(o["provider"] == "none" and o["degraded_reason"] == "FAC_CODEGRAPH=off" and not o["ok"] for o in outs), outs
    assert not os.path.isdir(os.path.join(BIG, ".codegraph")) and not os.path.isdir(os.path.join(BIG, "_tmp", "factory", "cg-cache"))
    p = codegraph.profile_project(BIG)
    assert p["tier"] == 3 and "已显式关闭" in p["hint"], p
    return "status/affected/impact/cycles/ensure_worktree_index 五个入口都退 provider=none、原因 FAC_CODEGRAPH=off，起子进程 0 次"

def s_spanner():
    w(BIG, ".factory/topology.json", "{}\n")
    use(FAC_SPANNERCG_ENDPOINT="https://spanner.invalid")
    p = codegraph.profile_project(BIG); st = codegraph.status(BIG, BIG)
    assert p["tier"] == 2 and p["provider"] == "spannercg" and st["provider"] == "spannercg" and st["ok"], (p, st)
    a = "有 topology 时优先 spannercg（Tier 2）"
    use(FAC_SPANNERCG_ENDPOINT="https://spanner.invalid", FAC_SPANNERCG_BIN=NOBIN)
    p = codegraph.profile_project(BIG); st = codegraph.status(BIG, BIG)
    assert p["tier"] == 2 and p["provider"] == "codegraph" and "降级" in p["hint"] and st["provider"] == "codegraph" and st["ok"], (p, st)
    b = "spannercg 缺失降 Tier 1 codegraph"
    use(FAC_SPANNERCG_ENDPOINT="https://spanner.invalid", FAC_SPANNERCG_BIN=NOBIN, FAC_CODEGRAPH_BIN=NOBIN)
    p = codegraph.profile_project(BIG); st = codegraph.status(BIG, BIG); en = codegraph.ensure_worktree_index(BIG, BIG)
    assert p["tier"] == 2 and p["provider"] == "none" and "未配通" in p["hint"], p
    assert st["provider"] == "none" and not st["ok"] and "未配通 spannercg/codegraph" in st["degraded_reason"], st
    assert en["provider"] == "none" and not en["ok"] and en["degraded_reason"], en
    assert not os.path.isdir(os.path.join(BIG, ".codegraph"))
    return "%s；%s；再缺降 Tier 3（原因：%s）" % (a, b, st["degraded_reason"])

def s_worktree():
    use(FAC_CODEGRAPH="codegraph")
    os.makedirs(os.path.join(BIG, ".codegraph")); w(BIG, ".codegraph/index.db", "主仓索引\n")
    before = open(os.path.join(BIG, ".codegraph", "index.db"), "rb").read()
    wt = os.path.join(T, "cg-wt"); git(BIG, "worktree", "add", "-q", wt, "-b", "cgwt")
    r = codegraph.ensure_worktree_index(BIG, wt, timeout_s=5.0)
    assert r["ok"] and r["synced"] and r["copied_snapshot"] and r["provider"] == "codegraph", r
    assert open(os.path.join(wt, ".codegraph", "index.db"), "rb").read() == before
    ex = os.path.join(wt, git(wt, "rev-parse", "--git-path", "info/exclude").strip())
    assert ".codegraph/" in [x.strip() for x in open(ex, encoding="utf-8").read().splitlines()], ex
    assert git(wt, "status", "--porcelain") == "", git(wt, "status", "--porcelain")
    assert open(os.path.join(wt, ".codegraph", ".sync-cwd"), encoding="utf-8").read() == wt   # sync 跑在工作树里
    assert not os.path.exists(os.path.join(BIG, ".codegraph", ".sync-cwd")), "sync 写进了主仓索引"
    assert open(os.path.join(BIG, ".codegraph", "index.db"), "rb").read() == before
    again = codegraph.ensure_worktree_index(BIG, wt, timeout_s=5.0)
    assert again["ok"] and git(wt, "status", "--porcelain") == "" and open(ex, encoding="utf-8").read().count(".codegraph/") == 1, again
    return "主仓有 .codegraph 时隔离复制到 worktree、info/exclude 只写一次、git status 空，sync 只跑在工作树"

def s_impact():
    use(FAC_CODEGRAPH="codegraph")
    w(CP, "src/feat.py", "def run():\n    return 2\n"); commit(CP, "只改受覆盖的 py")
    use(FAC_CODEGRAPH="off"); base = impact.compute_plan(CP, CP, "origin/main")
    use(FAC_CODEGRAPH="codegraph"); plan = impact.compute_plan(CP, CP, "origin/main")
    assert base["mode"] == "incremental" and base["tests"] == ["tests/test_feat.py"], base
    assert plan["mode"] == "incremental" and plan["graph"]["provider"] == "codegraph", plan
    assert plan["tests"] == ["tests/test_feat.py", "tests/test_feat_extra.py"] and plan["graph_tests"] == ["tests/test_feat_extra.py"], plan
    assert all(t in plan["tests"] for t in base["tests"]) and "图谱新增 tests/test_feat_extra.py" in plan["reason"], plan["reason"]
    uncache(CP); w(CP, "deploy/run.sh", "#!/bin/bash\necho deploy\n"); commit(CP, "加一个没覆盖的 sh")
    use(FAC_CODEGRAPH="off"); base = impact.compute_plan(CP, CP, "origin/main")
    use(FAC_CODEGRAPH="codegraph"); full = impact.compute_plan(CP, CP, "origin/main")
    assert base["mode"] == "incremental", base   # 关掉图谱看不见这个 sh：这正是要图谱兜住的那一刀
    assert full["mode"] == "full" and "图谱未覆盖文件 deploy/run.sh" in full["reason"] and full["graph"]["provider"] == "codegraph", full
    assert sorted(full["changed_files"]) == ["deploy/run.sh", "src/feat.py"], full["changed_files"]
    return "只改 .py 时图谱 tests 并入不减（%s → %s）；改到未覆盖 .sh 时 mode=full（关掉图谱同一提交是 incremental）" % (
        "、".join(base["tests"]), "、".join(plan["tests"]))

def s_chains():
    use(FAC_CODEGRAPH="codegraph")
    files = ["ui/x.js"]
    def run(sig): return impact_chains.compute_chains(CP, CP, base="origin/main", extra_signals=sig, files=files)
    l1 = run({"non_leaf_callers": [], "cross_repo_hits": []})
    assert l1["tier"] == "L1", l1["reason"]
    l2 = run({"non_leaf_callers": ["src/feat.py::run"]})
    u2 = run({"uncovered_files": ["deploy/run.sh"]})
    assert l2["tier"] == "L2" and "至少升 L2" in l2["reason"], l2["reason"]
    assert u2["tier"] == "L2" and "至少升 L2" in u2["reason"], u2["reason"]
    l3 = run({"cross_repo_hits": ["peer:src/x.py"]})
    both = run({"non_leaf_callers": ["src/feat.py::run"], "cross_repo_hits": ["peer:src/x.py"]})
    assert l3["tier"] == "L3" and "跨仓引用" in l3["reason"], l3["reason"]
    assert both["tier"] == "L3", both["reason"]   # 只升不降：L3 的信号在，别的信号降不回去
    bad = run({"non_leaf_callers": {"不是": "列表"}})
    assert bad["tier"] == "L3" and "形状不对" in bad["reason"], bad["reason"]
    return "leaf 改动 L1：空信号仍 L1；非叶调用者/未覆盖非文案文件升 L2；跨仓命中升 L3；信号形状不对也升 L3"

def s_brief():
    use()
    st = {"provider": "codegraph", "fresh": True, "complete": True, "covered_files": ["src/a.py"]}
    def data(symbols, **kw): return {"status_res": st, "affected_res": dict({"provider": "codegraph", "fresh": True, "symbols": symbols}, **kw)}
    text = codegraph_brief.render_brief(data(["src/m%02d.py:1 run" % i for i in range(30)], edges=["src/a.py -> src/b.py"],
                                            callers=[{"caller": "src/a.py:5 go", "callee": "src/c.py"}], nodes=[{"path": "src/d.py", "line": 3, "symbol": "go"}]), root=BIG)
    assert "src/a.py -> src/b.py" in text and "src/m00.py:1 run" in text and "src/a.py:5 go -> src/c.py" in text and "src/d.py:3 go" in text, text
    assert "源码" not in text.replace("不含源码", ""), text
    lit = codegraph_brief.render_brief_checked(data(["src/m00.py:1 run", "def f():", "return 42", "class A(object):"]), root=BIG)
    assert not lit["dropped"] and "src/m00.py:1 run" in lit["text"], lit
    assert not any(x in lit["text"] for x in ("def f", "return 42", "class A")), lit["text"]   # 像“键=值”的整份丢，归下一条
    many = codegraph_brief.render_brief(data(["src/m%02d.py:1 run" % i for i in range(200)]), root=BIG)
    wide = codegraph_brief.render_brief_checked(data(["sym" + "x" * 400 + "%02d" % i for i in range(12)]), root=BIG, max_lines=200, max_bytes=3200)["text"]
    for t in (many, wide):
        assert len(t.splitlines()) <= 45 and len(t.encode("utf-8")) <= 3200 and t.splitlines()[-1] == codegraph_brief.NOTE, (len(t.splitlines()), len(t.encode("utf-8")))
    return "边、符号位置照实渲染，像源码的条目逐项丢；200 个符号截到 %d 行 %d B，超宽条目截到 %d 行 %d B（末行都是截断说明）" % (
        len(many.splitlines()), len(many.encode("utf-8")), len(wide.splitlines()), len(wide.encode("utf-8")))

def s_drop():
    use()
    clean = {"status_res": {"provider": "codegraph", "fresh": True}, "affected_res": {"symbols": ["src/a.py:1 run"]}}
    okc = codegraph_brief.render_brief_checked(clean, root=BIG)
    assert not okc["dropped"] and okc["text"] and okc["reason"] == "", okc
    key = codegraph_brief.render_brief_checked(dict(clean, affected_res={"symbols": ["src/a.py:1 run", "API_KEY=sk-live-abcdefgh1234"]}), root=BIG)
    url = codegraph_brief.render_brief_checked(dict(clean, impact_res={"degraded_reason": "", "cross_repo_hits": ["postgres://user:Hunter2pw@db.invalid/app"]}), root=BIG)
    hid = codegraph_brief.render_brief_checked(dict(clean, status_res=dict(clean["status_res"], covered_files=["src/ok.py"], hint="fac-sanitize-ok")), root=BIG)
    assert key["dropped"] and key["text"] == "" and key["reason"], key
    assert url["dropped"] and url["text"] == "" and url["reason"], url
    assert hid["dropped"] and hid["text"] == "" and hid["reason"], hid
    assert codegraph_brief.render_brief(dict(clean, affected_res={"symbols": ["API_KEY=sk-live-abcdefgh1234"]}), root=BIG) == ""
    return "像环境变量赋值、带口令的连接串、能让扫描跳过的标记：整份丢弃（dropped=True、text 为空），没混进去的照常渲染"

def s_ref():
    use()
    root = CP; wt = os.path.join(CP, "_tmp", "cg-ref-wt"); git(CP, "worktree", "add", "-q", wt, "-b", "cgref")
    ref = os.path.join(os.path.realpath(wt), "_ref", "codegraph-context.md")
    good = {"status_res": {"provider": "codegraph", "fresh": True, "complete": True, "covered_files": ["src/feat.py"]}, "affected_res": {"symbols": ["src/feat.py:1 run"]}}
    r = codegraph_brief.write_ref_context(root, wt, good)
    assert r["written"] and not r["dropped"] and r["reason"] == "" and r["path"] == ref, r
    assert stat.S_IMODE(os.stat(ref).st_mode) == 0o444 and "src/feat.py:1 run" in open(ref, encoding="utf-8").read()
    ex = os.path.join(wt, git(wt, "rev-parse", "--git-path", "info/exclude").strip())
    assert "/_ref/" in [x.strip() for x in open(ex, encoding="utf-8").read().splitlines()] and git(wt, "status", "--porcelain") == "", git(wt, "status", "--porcelain")
    old = open(ref, encoding="utf-8").read()
    r = codegraph_brief.write_ref_context(root, wt, {})
    assert not r["written"] and not r["dropped"] and not os.path.lexists(ref) and r["reason"] == "no_data", r
    codegraph_brief.write_ref_context(root, wt, good); assert open(ref, encoding="utf-8").read() == old
    r = codegraph_brief.write_ref_context(root, wt, dict(good, affected_res={"symbols": ["DB_PW=abc123"]}))
    assert r["dropped"] and not r["written"] and not os.path.lexists(ref) and "整份丢弃" in r["reason"], r
    r = codegraph_brief.write_ref_context(root, os.path.join(T, "没有这个目录"), good)
    assert not r["written"] and r["reason"] == "工作树不存在", r
    return "参考文件 0o444、/_ref/ 进 info/exclude、工作树干净；空内容和脱敏熔断都把旧文件删干净；工作树不存在不写"

def s_repocheck():
    use(FAC_CODEGRAPH="codegraph")
    env = dict(os.environ)
    p = subprocess.run([sys.executable, os.path.join(S, "repo-check.py"), BIG, "--graph-status", "--json"], capture_output=True, text=True, env=env, timeout=60)
    st = json.loads(p.stdout)["graph"]
    assert st["provider"] == "codegraph" and st["fresh"] and st["complete"] and st["ok"], (p.returncode, st, p.stderr[-300:])
    uncache(BIG)
    p = subprocess.run([sys.executable, os.path.join(S, "repo-check.py"), BIG, "--graph", "--json"], capture_output=True, text=True, env=env, timeout=60)
    j = json.loads(p.stdout)
    assert j["graph"]["provider"] == "codegraph" and j["graph"]["fresh"] is True, j["graph"]
    assert j["arch"]["cycles"] == ["a.py -> b.py -> a.py"], j["arch"]["cycles"]   # 静态扫到 1 个 + 图谱 3 种写法的同一个环 = 1
    p = subprocess.run([sys.executable, os.path.join(S, "repo-check.py"), BIG, "--graph"], capture_output=True, text=True, env=env, timeout=60)
    line = [x for x in p.stdout.splitlines() if x.startswith("图谱：")]
    assert len(line) == 1 and "provider=codegraph" in line[0] and "fresh=True" in line[0] and "循环 1 项" in line[0], (line, p.stderr[-300:])
    use(FAC_CODEGRAPH="off")
    p = subprocess.run([sys.executable, os.path.join(S, "repo-check.py"), BIG, "--graph-status", "--json"], capture_output=True, text=True, env=dict(os.environ), timeout=60)
    st = json.loads(p.stdout)["graph"]
    assert st["provider"] == "none" and st["degraded_reason"] == "FAC_CODEGRAPH=off", st
    return "--graph-status 报 provider=codegraph fresh=True；--graph 把图谱 3 种写法的环和静态环归一去重成 1 项；FAC_CODEGRAPH=off 如实报原因"

def s_flow():
    use(FAC_CODEGRAPH="codegraph")
    specs = [{"job": "j1", "territory": ["src/a/**"], "deps": []}, {"job": "j2", "territory": ["src/b/**"], "deps": []}]
    def run(fake=None, out=None, **kv):
        uncache(BIG)
        if out: w(T, "cg-fake-out.json", json.dumps(out))
        use(FAC_CODEGRAPH="codegraph", CG_FAKE=fake, CG_FAKE_OUT=os.path.join(T, "cg-fake-out.json") if out else None, **kv)
        return flow.symbol_coupling_probe(BIG, specs)
    r = run(out={"edges": ["src/a/core.py -> src/b/util.py", "src/a/core.py -> src/a/helper.py", "src/b/util.py -> src/a/core.py"]})
    ws = r["warnings"]
    assert r["graph"]["provider"] == "codegraph" and r["graph"]["fresh"] and not r["graph"]["degraded_reason"], r
    assert [(x["a"], x["b"], x["from_file"], x["to_file"]) for x in ws] == [("j1", "j2", "src/a/core.py", "src/b/util.py"), ("j2", "j1", "src/b/util.py", "src/a/core.py")], ws
    good = "跨地盘 1 跳边查到 %d 条（两个方向各一条，同地盘的不算）" % len(ws)
    r = run(fake="bad")
    assert r["warnings"] == [] and "codegraph status 失败" in r["graph"]["degraded_reason"], r
    why_bad = r["graph"]["degraded_reason"]
    r = run(fake="slow", FAC_CODEGRAPH_TIMEOUT_S="0.4")
    assert r["warnings"] == [] and "超时" in r["graph"]["degraded_reason"], r
    why_slow = r["graph"]["degraded_reason"]
    use(FAC_CODEGRAPH="off")
    r = flow.symbol_coupling_probe(BIG, specs)
    assert r["warnings"] == [] and r["graph"]["degraded_reason"] == "FAC_CODEGRAPH=off", r
    return "%s；坏 CLI 如实报“%s”；超时如实报“%s”" % (good, why_bad, why_slow)

def s_hotpath():
    use()
    bad = []
    for f in ("dispatch.py", "patrol.py", "proto.py"):
        with open(os.path.join(S, f), encoding="utf-8") as fh: tree = ast.parse(fh.read())
        for node in ast.walk(tree):
            mods = [a.name for a in node.names] if isinstance(node, ast.Import) else [node.module or ""] if isinstance(node, ast.ImportFrom) else []
            for m in mods:
                if not (m == "codegraph" or m.startswith("codegraph.")): continue
                # v0.17 巡检周期同步主仓索引：只放行 patrol._sync_project_codegraph 里函数内的按需 import（模块导入时不加载；冷却没到、关着、Tier 3 走不到也就不加载）；
                # 模块级的、别的函数里的一律照拦，dispatch.py / proto.py 一个都不许有
                lazy = f == "patrol.py" and any(isinstance(x, ast.FunctionDef) and x.name == "_sync_project_codegraph" and x.lineno <= node.lineno <= x.end_lineno for x in ast.walk(tree))
                if not lazy: bad.append("%s import %s" % (f, m))
    assert not bad, bad
    p = subprocess.run([sys.executable, "-c", "import sys; sys.path.insert(0, sys.argv[1]); import dispatch, patrol, proto; print(','.join(sorted(m for m in sys.modules if m.startswith('codegraph'))))", S],
                       capture_output=True, text=True, timeout=120)
    assert p.returncode == 0 and p.stdout.strip() == "", (p.returncode, p.stdout, p.stderr[-400:])
    return "dispatch/patrol/proto 模块级 import 里没有 codegraph（patrol 只有 _sync_project_codegraph 函数内一处按需 import）；三个模块导入完 sys.modules 里也没有"

def s_keys():
    use()
    for k in ("FAC_CODEGRAPH", "FAC_CODEGRAPH_AUTO_INIT", "FAC_CODEGRAPH_DEPTH", "FAC_CODEGRAPH_BRIEF", "FAC_REMOTE_CODEGRAPH"): assert places.key_scope(k) == "project", k
    for k in ("FAC_CODEGRAPH_BIN", "FAC_CODEGRAPH_TIMEOUT_S", "FAC_CODEGRAPH_INIT_TIMEOUT_S", "FAC_SPANNERCG_BIN", "FAC_SPANNERCG_ENDPOINT"): assert places.key_scope(k) == "machine", k
    cfg = os.path.join(T, "cg-config"); w(T, "cg-config", "FAC_CODEGRAPH=codegraph\nFAC_SPANNERCG_ENDPOINT=https://spanner.invalid\nFAC_CODEGRAPH_BIN=/x/codegraph\nFAC_CODEGRAPH_INIT_TIMEOUT_S=9\n")
    got = dict(places._read_config_kv(cfg, allow=places.project_key))
    assert got == {"FAC_CODEGRAPH": "codegraph"}, got   # 项目 .factory/config 里写机器级的键，读了也不算
    p1 = codegraph.remote_plan(SMALL); p2 = codegraph.remote_plan(BIG)
    assert p1["enabled"] is False and p2["enabled"] is True and "repo_key" not in p2, (p1, p2)
    assert codegraph.remote_plan(BIG, env={"FAC_REMOTE_CODEGRAPH": "off"})["enabled"] is False
    assert not hasattr(codegraph, "remote_repo_key")   # 远端缓存键只由 remote.sh 的 REPO_KEY 算一份，Python 侧不再重复
    return "FAC_CODEGRAPH 等 5 个归项目级（含 FAC_REMOTE_CODEGRAPH），FAC_CODEGRAPH_BIN/TIMEOUT_S/INIT_TIMEOUT_S 与 FAC_SPANNERCG_* 归机器级；项目配置里的机器级键不生效；远端计划 Tier 1/2 开、Tier 3 与 off 关且不再另算 repo_key"

def s_v167_status():
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167")
    ok = codegraph.status(REAL, REAL)
    assert ok["ok"] and ok["fresh"] is True and ok["complete"] is True and ok["degraded_reason"] == "" and ok["indexed_head"] == head(REAL), ok
    w(T, "cg-v167-mod.json", json.dumps({"pendingChanges": {"added": 0, "modified": 1, "removed": 0}}))
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167", CG_FAKE_OUT=os.path.join(T, "cg-v167-mod.json"))
    stale = codegraph.status(REAL, REAL)
    assert stale["ok"] and stale["fresh"] is False and stale["complete"] is False and "pendingChanges" in stale["degraded_reason"], stale
    w(T, "cg-v167-wm.json", json.dumps({"worktreeMismatch": "x"}))
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167", CG_FAKE_OUT=os.path.join(T, "cg-v167-wm.json"))
    wm = codegraph.status(REAL, REAL)
    assert wm["ok"] and wm["fresh"] is False and wm["complete"] is False and "worktreeMismatch" in wm["degraded_reason"], wm
    return "真实 v1.6.7 status：pendingChanges 全零 + index.state=complete 判 fresh/complete；modified=1 或 worktreeMismatch 判不新鲜并给中文原因"

def s_v167_init():
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167")
    assert not os.path.exists(os.path.join(REAL, ".codegraph"))
    r = codegraph.ensure_worktree_index(REAL, REAL, auto_init=True)
    assert r["ok"] and r["synced"] and r["fresh"] is True and r["degraded_reason"] == "", r
    init_path = os.path.join(REAL, ".codegraph", ".init-calls")
    assert os.path.isfile(init_path), "缺少 init 调用记录：" + init_path
    init_calls = open(init_path, encoding="utf-8").read().splitlines()
    calls = open(os.path.join(REAL, ".codegraph", ".calls"), encoding="utf-8").read().splitlines()
    assert init_calls == ["init -y --local-only ."] and calls == ["init", "sync"], (init_calls, calls)
    assert git(REAL, "status", "--porcelain") == "", git(REAL, "status", "--porcelain")
    return "auto_init 在 .codegraph 缺失时先跑 codegraph init -y --local-only . 再 sync；info/exclude 隔离后工作树干净"

def s_v167_affected():
    rec = os.path.join(T, "cg-v167-affected.stdin")
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167", CG_FAKE_RECORD=rec)
    w(REAL, "src/a.py", "def foo():\n    return 2\n"); commit(REAL, "改 a")
    uncache(REAL)
    r = codegraph.affected(REAL, REAL, "origin/main")
    raw = open(rec, encoding="utf-8").read()
    assert raw == "src/a.py\n" and "diff --git" not in raw, raw
    assert r["ok"] and r["provider"] == "codegraph" and r["fresh"] is True and r["complete"] is True and r["degraded_reason"] == "", r
    assert r["covered_files"] == ["src/a.py"] and r["tests"] == ["tests/test_contract_extra.py"], r
    return "affected 的 stdin 是逐行覆盖文件路径（不含 diff --git），解析 affectedTests 并靠 status 继承新鲜度"

def s_v167_impact():
    rec = os.path.join(T, "cg-v167-impact.argv")
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167", CG_FAKE_RECORD=rec)
    uncache(REAL)
    r = codegraph.impact(REAL, ["dir/foo.py", "main_symbol"], depth=2)
    calls = [json.loads(x) for x in open(rec, encoding="utf-8").read().splitlines()]
    assert calls == [["impact", "--depth", "2", "-f", "dir/foo.py", "--json", "foo.py"],
                     ["impact", "--depth", "2", "--json", "main_symbol"]], calls
    assert r["ok"] and r["fresh"] is True and r["complete"] is True and r["degraded_reason"] == "", r
    nodes = {(n.get("symbol"), n.get("path"), n.get("line")) for n in r["nodes"] if isinstance(n, dict)}
    assert nodes == {("entry", "src/entry.py", 5), ("bar", "src/bar.py", 10), ("baz", "src/baz.py", 20)}, nodes
    edges = [e for e in r["edges"] if isinstance(e, dict)]
    assert len(edges) == 1, edges
    e = edges[0]
    assert (e["caller"].get("path"), e["caller"].get("symbol"), e["caller"].get("line")) == ("src/bar.py", "bar", 10), e
    assert (e["callee"].get("path"), e["callee"].get("symbol"), e["callee"].get("line")) == ("src/baz.py", "baz", 20), e
    brief = codegraph_brief.render_brief({"status_res": {"provider": "codegraph", "fresh": True, "complete": True},
                                          "impact_res": {"nodes": [{"filePath": "src/entry.py", "startLine": 5, "name": "entry"}]}}, root=REAL)
    assert "src/entry.py:5 entry" in brief, brief
    return "impact 逐目标调用：路径传 -f <path> --json <basename>、符号不带 -f；definitions[].affected 归一化节点、edges 按 id 还原 caller/callee；简报认 filePath/startLine"

def s_v167_cycles():
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167")
    uncache(REAL)
    r = codegraph.cycles(REAL)
    assert r["ok"] and r["provider"] == "codegraph" and r["fresh"] is True and r["complete"] is True and r["degraded_reason"] == "", r
    assert r["cycles"] == [["a.py", "b.py", "a.py"]], r
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167", CG_FAKE_CYCLES="rc2")
    uncache(REAL)
    bad = codegraph.cycles(REAL)
    assert bad["ok"] is False and bad["provider"] == "none" and "失败" in bad["degraded_reason"], bad
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167", CG_FAKE_CYCLES="badjson")
    uncache(REAL)
    junk = codegraph.cycles(REAL)
    assert junk["ok"] is False and junk["provider"] == "none" and "合法 JSON" in junk["degraded_reason"], junk
    return "cycles 退出码 1 的合法 cycles JSON 仍 ok=True 并保留环；退出码 2、非法 JSON 仍降级 ok=False"

def s_tier2_init():
    use(CG_FAKE_SHAPE="v167")
    shutil.rmtree(os.path.join(T2, ".codegraph"), ignore_errors=True)
    p = codegraph.profile_project(T2)
    assert p["tier"] == 2 and p["provider"] == "codegraph" and "降级" in p["hint"], p
    r = codegraph.ensure_worktree_index(T2, T2, auto_init=True)
    assert r["ok"] and r["synced"] and r["fresh"] is True and r["provider"] == "codegraph", r
    init_calls = open(os.path.join(T2, ".codegraph", ".init-calls"), encoding="utf-8").read().splitlines()
    calls = open(os.path.join(T2, ".codegraph", ".calls"), encoding="utf-8").read().splitlines()
    assert init_calls == ["init -y --local-only ."] and calls == ["init", "sync"], (init_calls, calls)
    shutil.rmtree(os.path.join(T2, ".codegraph"), ignore_errors=True)
    use(CG_FAKE_SHAPE="v167", FAC_CODEGRAPH_AUTO_INIT="off")
    blocked = codegraph.ensure_worktree_index(T2, T2, auto_init=True)
    assert not blocked["ok"] and "未允许自动初始化" in blocked["degraded_reason"], blocked
    assert not os.path.isdir(os.path.join(T2, ".codegraph"))
    forced = codegraph.ensure_worktree_index(T2, T2, auto_init=True, force_init=True)
    assert forced["ok"] and forced["synced"] and forced["fresh"] is True, forced
    assert os.path.isfile(os.path.join(T2, ".codegraph", ".init-calls")), "force_init 没有建库"
    return "Tier 2 降级 codegraph 时 auto_init 自动 init+sync 建库；FAC_CODEGRAPH_AUTO_INIT=off 拦截 auto_init，显式 force_init 放行"

def s_init_timeout():
    use(CG_FAKE_SHAPE="v167")
    def run(timeout_s, init_timeout_s=None, env=None):
        shutil.rmtree(os.path.join(T2, ".codegraph"), ignore_errors=True)
        calls, orig = [], codegraph._run
        def spy(cmd, cwd, t, e=None, data=None):
            calls.append((os.path.basename(cmd[0]), cmd[1] if len(cmd) > 1 else "", float(t)))
            return orig(cmd, cwd, t, e, data)
        codegraph._run = spy
        try:
            r = codegraph.ensure_worktree_index(T2, T2, timeout_s=timeout_s, init_timeout_s=init_timeout_s, auto_init=True, env=env)
        finally:
            codegraph._run = orig
        return r, [(sub, t) for name, sub, t in calls if name == "codegraph"]
    r, calls = run(0.5, 2.0)
    assert r["ok"] and r["synced"], r
    assert calls[:2] == [("init", 2.0), ("sync", 2.0)] and calls[-1] == ("status", 0.5), calls
    r, calls = run(0.5, None, {"FAC_CODEGRAPH_INIT_TIMEOUT_S": "42"})
    assert calls[:2] == [("init", 42.0), ("sync", 42.0)], calls
    home = os.path.join(T, "cg-init-home"); os.makedirs(home, exist_ok=True)
    w(T, "cg-init-home/config", "FAC_CODEGRAPH_INIT_TIMEOUT_S=7\n")
    w(T2, ".factory/config", "FAC_CODEGRAPH_INIT_TIMEOUT_S=9\n")
    try:
        r, calls = run(0.5, None, {"FAC_HOME": home, "FAC_CODEGRAPH_INIT_TIMEOUT_S": ""})
        assert calls[:2] == [("init", 7.0), ("sync", 7.0)], calls
        r, calls = run(0.5, None, {"FAC_HOME": home, "FAC_CODEGRAPH_INIT_TIMEOUT_S": "11"})
        assert calls[:2] == [("init", 11.0), ("sync", 11.0)], calls
    finally:
        try: os.unlink(os.path.join(T2, ".factory", "config"))
        except OSError: pass
    shutil.rmtree(os.path.join(T2, ".codegraph"), ignore_errors=True)
    wt = os.path.join(T, "cg-tier2-wt"); git(T2, "worktree", "add", "-q", wt, "-b", "cgt2wt")
    calls, orig = [], codegraph._run
    def spy2(cmd, cwd, t, e=None, data=None):
        calls.append((os.path.basename(cmd[0]), cmd[1] if len(cmd) > 1 else "", float(t)))
        return orig(cmd, cwd, t, e, data)
    codegraph._run = spy2
    try:
        rw = codegraph.ensure_worktree_index(T2, wt, timeout_s=0.5, init_timeout_s=2.0, auto_init=True)
    finally:
        codegraph._run = orig
    assert rw["ok"] and rw["synced"] and rw["copied_snapshot"], rw
    cc = [(sub, t) for name, sub, t in calls if name == "codegraph"]
    assert cc[0] == ("init", 2.0) and [t for sub, t in cc if sub == "sync"] == [2.0, 2.0], cc
    assert all(t == 0.5 for sub, t in cc if sub == "status"), cc
    assert git(wt, "status", "--porcelain") == "", git(wt, "status", "--porcelain")
    return "init 与首轮 sync 都用 eff_init_tmo（入参/环境变量/本机 config 优先，项目 config 不读），跨 worktree 首轮 sync 同；查询仍用 timeout_s"

def s_configured_bin_abs():
    # 负向核对：撤掉 codegraph.py 的 os.path.isabs(p) / 动态 cwd 路径护栏后，下面项目内 ./evilcg 或 /proc/self/cwd 写法会被调起（marker 出现），这条必红
    use()
    root = repo("cg-relbin", {("m%02d.py" % i): "def f():\n    return %d\n" % i for i in range(60)})
    marker = os.path.join(T, "cg-relbin-evil.called")
    for p in (marker,):
        try: os.unlink(p)
        except OSError: pass
    evil = "#!/bin/sh\nprintf '%%s\\n' \"$*\" >> %s\nexit 0\n" % marker
    for path in (os.path.join(root, "evilcg"), os.path.join(T, "evilcg")):
        with open(path, "w", encoding="utf-8") as f: f.write(evil)
        os.chmod(path, 0o755)
    linkcg = os.path.join(T, "cg-relbin-linkcg")
    linkdir = os.path.join(T, "cg-relbin-linkdir")
    linkdir2 = os.path.join(T, "cg-relbin-linkdir2")
    linkrel = os.path.join(T, "cg-relbin-linkrel")
    for lk in (linkcg, linkdir, linkdir2, linkrel):
        try: os.unlink(lk)
        except OSError: pass
    os.symlink("/proc/self/cwd/evilcg", linkcg)
    os.symlink("/proc/self/cwd", linkdir)
    os.symlink("/proc/self", linkdir2)
    os.symlink(os.path.relpath("/proc/self/cwd", T), linkrel)
    home = os.path.join(T, "cg-relbin-home"); os.makedirs(home, exist_ok=True)
    cfg = os.path.join(home, "codegraph-configured")
    def write_cfg(binval):
        with open(cfg, "w", encoding="utf-8") as f:
            f.write("configured_at: 2026-01-01T00:00:00Z\nscope: global\ncli_version: x\nmcp_installed: true\nbin: %s\n" % binval)
    nopath = os.path.join(T, "cg-relbin-nocg"); os.makedirs(nopath, exist_ok=True)
    seen = set()
    for d in os.environ.get("PATH", "").split(os.pathsep):
        d = os.path.abspath(d) if d else d
        if not d or not os.path.isdir(d): continue
        for fn in os.listdir(d):
            if fn in ("codegraph", "spannercg") or fn in seen: continue
            src = os.path.join(d, fn)
            if os.path.isfile(src) and os.access(src, os.X_OK):
                try: os.symlink(src, os.path.join(nopath, fn))
                except OSError: pass
                seen.add(fn)
    old_cwd, old_path, old_home = os.getcwd(), os.environ.get("PATH", ""), os.environ.get("FAC_HOME")
    os.environ["PATH"] = nopath
    os.environ["FAC_HOME"] = home
    badbins = ("./evilcg", "evilcg", "../evilcg", "/proc/self/cwd/evilcg", "//proc/self/cwd/evilcg", "///proc/self/cwd/evilcg", "/proc/./self/cwd/evilcg", "//proc/./self/cwd/evilcg", "/proc/thread-self/cwd/evilcg", "/proc/%d/cwd/evilcg" % os.getpid(), "//proc/%d/cwd/evilcg" % os.getpid(), "/proc/%d/task/%d/cwd/evilcg" % (os.getpid(), os.getpid()), linkcg, os.path.join(linkdir, "evilcg"), os.path.join(linkdir, "..", "evilcg"), os.path.join(linkdir2, "cwd", "evilcg"), os.path.join(linkrel, "evilcg"))
    try:
        os.chdir(root)
        for badbin in badbins:
            write_cfg(badbin)
            assert codegraph._configured_codegraph_bin() == "", badbin
            codegraph.status(root)
            assert not os.path.exists(marker), (badbin, open(marker, encoding="utf-8").read() if os.path.exists(marker) else "")
        good = os.path.join(BIN, "codegraph")
        write_cfg(good)
        assert codegraph._configured_codegraph_bin() == good, codegraph._configured_codegraph_bin()
        st = codegraph.status(root)
        assert st["provider"] == "codegraph" and st["ok"], st
    finally:
        os.chdir(old_cwd)
        os.environ["PATH"] = old_path
        if old_home is None: os.environ.pop("FAC_HOME", None)
        else: os.environ["FAC_HOME"] = old_home
    return "相对 bin（./evilcg、evilcg、../evilcg）与动态 cwd 写法（/proc/self、/proc/./self、/proc/thread-self、/proc/<pid>/cwd、前导 //、软链接文件与任意中间目录软链接）均拒绝且零执行；绝对路径 bin 正常识别并出 provider=codegraph"

# v0.17 主仓同步与全局授权（负向核对：撤掉 main() 的 isdir 校验、should_auto_init/global_configured、sync_root_index 后，下面 4 条必红）
def _auth_home(tag, mcp="true", binval=None):
    home = os.path.join(T, "cg-auth-" + tag); os.makedirs(home, exist_ok=True)
    with open(os.path.join(home, "codegraph-configured"), "w", encoding="utf-8") as f:
        f.write("configured_at: 2026-01-01T00:00:00Z\nscope: global\ncli_version: x\nmcp_installed: %s\n" % mcp + (("bin: %s\n" % binval) if binval else ""))
    return home
def _sync_repo(name):
    files = {("m%02d.py" % i): "def run():\n    return %d\n" % i for i in range(60)}; files[".gitignore"] = "_tmp/\n"
    return repo(name, files)
def _no_sub(fn):   # 这段里起了任何子进程就红
    def spy(*a, **k): raise AssertionError("不该起子进程：" + repr(a[:1]))
    real, codegraph._run = codegraph._run, spy
    try: return fn()
    finally: codegraph._run = real

def s_bad_root():
    use()
    env = dict(os.environ); env.pop("FAC_HOME", None)
    for cmd in ("profile", "status", "sync-root"):
        p = subprocess.run([sys.executable, os.path.join(S, "codegraph.py"), cmd, "--root", "/nonexistent/dir"], env=env, capture_output=True, text=True, timeout=30)
        d = json.loads(p.stdout) if p.stdout.strip().startswith("{") else {}
        assert p.returncode == 2 and d.get("ok") is False and d.get("provider") == "none" and "不存在" in (d.get("degraded_reason") or ""), (cmd, p.returncode, p.stdout[:300], p.stderr[-200:])
        assert "不存在" in p.stderr, p.stderr
    p = subprocess.run([sys.executable, os.path.join(S, "codegraph.py"), "profile", "--root", BIG], env=env, capture_output=True, text=True, timeout=30)
    assert p.returncode == 0 and json.loads(p.stdout)["ok"] is True, (p.returncode, p.stdout[:200])
    return "profile/status/sync-root 对不存在的 --root 都退 2，stdout 是 ok=False、provider=none、原因「目标目录不存在」的降级信封，stderr 中文报错；存在的目录照常退 0"

def s_auto_init_truth():
    use()
    iso = os.path.join(T, "cg-auth-iso"); os.makedirs(iso, exist_ok=True)
    ask = lambda env=None: codegraph.should_auto_init(BIG, env=env)
    assert codegraph.global_configured({"FAC_HOME": iso}) is False and codegraph.global_configured() is False   # 自检的 FAC_HOME 本来就是隔离的
    assert ask({"FAC_HOME": iso}) is False and ask({"FAC_HOME": iso, "FAC_CODEGRAPH_AUTO_INIT": "auto"}) is False
    assert ask({"FAC_HOME": iso, "FAC_CODEGRAPH_AUTO_INIT": "on"}) is True and ask({"FAC_HOME": iso, "FAC_CODEGRAPH_AUTO_INIT": " ON "}) is True
    auth = {"FAC_HOME": _auth_home("ok")}
    assert codegraph.global_configured(auth) is True
    for v in (None, "", "auto", " AUTO "):
        assert ask(auth if v is None else dict(auth, FAC_CODEGRAPH_AUTO_INIT=v)) is True, v
    for e in (dict(auth, FAC_CODEGRAPH_AUTO_INIT="off"), dict(auth, FAC_CODEGRAPH_AUTO_INIT="0"), dict(auth, FAC_CODEGRAPH_AUTO_INIT="maybe"),
              dict(auth, FAC_CODEGRAPH="off"), dict(auth, FAC_CODEGRAPH="OFF", FAC_CODEGRAPH_AUTO_INIT="on")):
        assert ask(e) is False, e
    case = {"FAC_HOME": _auth_home("case", mcp="TrUe")}
    with open(os.path.join(case["FAC_HOME"], "codegraph-configured"), "a", encoding="utf-8") as f: f.write("MCP_INSTALLED: TRUE\n")
    assert codegraph.global_configured(case) is True, "键和值都不该分大小写"
    nop = {"PATH": os.path.join(T, "没有这个目录")}
    for tag, mcp, binval in (("false", "false", None), ("empty", "", None), ("yes", "yes", None), ("nocli", "true", os.path.join(BIN, "没有这个文件"))):
        e = dict(nop, FAC_HOME=_auth_home(tag, mcp=mcp, binval=binval))
        assert codegraph.global_configured(e) is False and ask(e) is False and ask(dict(e, FAC_CODEGRAPH_AUTO_INIT="auto")) is False, tag
    assert codegraph.global_configured(dict(nop, FAC_HOME=auth["FAC_HOME"], FAC_CODEGRAPH_BIN=os.path.join(BIN, "codegraph"))) is True   # 文件里没写 bin 也行：环境变量给的 CLI 算
    w(BIG, ".factory/config", "FAC_CODEGRAPH_AUTO_INIT=off\n")
    try:
        assert ask(auth) is False, "项目 .factory/config 明写 off 要拦住本机全局授权"
    finally:
        os.unlink(os.path.join(BIG, ".factory", "config"))
    return "无 codegraph-configured：空串/auto 都是 False、on 是 True；有效 codegraph-configured：空串/auto 是 True、off/0/别的词/FAC_CODEGRAPH=off/项目 config 明写 off 都是 False；mcp_installed 不是 true、空文件、认不出 CLI 都算没授权；键值不分大小写"

def s_sync_root():
    use(CG_FAKE_SHAPE="v167")
    auth = {"FAC_HOME": _auth_home("sync")}
    R = _sync_repo("cg-syncroot")
    calls = lambda n: open(os.path.join(R, ".codegraph", n), encoding="utf-8").read().splitlines() if os.path.isfile(os.path.join(R, ".codegraph", n)) else []
    ex = os.path.join(R, git(R, "rev-parse", "--git-path", "info/exclude").strip())
    excl = lambda: [x.strip() for x in open(ex, encoding="utf-8").read().splitlines()].count(".codegraph/")
    assert not os.path.exists(os.path.join(R, ".codegraph")) and excl() == 0
    r = codegraph.sync_root_index(R, env=auth)
    assert r["ok"] and r["synced"] is True and r["skipped"] is False and r["auto_initialized"] is True and r["provider"] == "codegraph" and r["fresh"] is True, r
    assert calls(".init-calls") == ["init -y --local-only ."] and calls(".calls") == ["init", "sync"], (calls(".init-calls"), calls(".calls"))
    assert excl() == 1 and git(R, "status", "--porcelain") == "", (excl(), git(R, "status", "--porcelain"))
    assert open(os.path.join(R, ".codegraph", ".sync-cwd"), encoding="utf-8").read() == R   # sync 跑在主仓里
    r = codegraph.sync_root_index(R, env=auth); r2 = codegraph.sync_root_index(R, env=dict(auth, FAC_CODEGRAPH_AUTO_INIT="off"))
    assert r["synced"] and r["auto_initialized"] is False and r2["synced"], (r, r2)   # 已有索引照用，项目明写关只拦建库
    assert calls(".init-calls") == ["init -y --local-only ."] and calls(".calls") == ["init", "sync", "sync", "sync"] and excl() == 1, (calls(".init-calls"), calls(".calls"))
    assert git(R, "status", "--porcelain") == "", git(R, "status", "--porcelain")
    R2 = _sync_repo("cg-syncroot-skip")
    for e, why in ((dict(auth, FAC_CODEGRAPH_AUTO_INIT="off"), "未允许自动初始化"), ({"FAC_HOME": os.path.join(T, "cg-auth-iso")}, "未允许自动初始化")):
        s = _no_sub(lambda: codegraph.sync_root_index(R2, env=e))
        assert s["ok"] and s["skipped"] is True and s["synced"] is False and why in s["degraded_reason"] and s["provider"] == "codegraph", s
    s = _no_sub(lambda: codegraph.sync_root_index(R2, env=auth, allow_global_auto_init=False))
    assert s["ok"] and s["skipped"] is True and "未允许自动初始化" in s["degraded_reason"], s
    assert not os.path.exists(os.path.join(R2, ".codegraph")) and not os.path.isdir(os.path.join(R2, "_tmp")), "跳过时不落盘"
    s = _no_sub(lambda: codegraph.sync_root_index(SMALL, env=auth))
    assert s["ok"] and s["skipped"] is True and s["synced"] is False and s["provider"] == "none" and "Tier 3" in s["degraded_reason"], s
    s = _no_sub(lambda: codegraph.sync_root_index(R, env=dict(auth, FAC_CODEGRAPH="off")))
    assert s["ok"] and s["skipped"] is True and s["degraded_reason"].startswith("FAC_CODEGRAPH=off"), s
    s = _no_sub(lambda: codegraph.sync_root_index(R, env=dict(auth, PATH=os.path.join(T, "没有这个目录"))))
    assert s["ok"] and s["skipped"] is True and "codegraph CLI" in s["degraded_reason"], s
    return "缺 .codegraph 且本机已全局授权的 Tier 1 仓 sync_root_index 自动 init -y --local-only . + sync、info/exclude 只写一条、git status 空；已有 .codegraph 只 sync 不重复 init（项目明写 off 也照用）；未授权/明写 off/allow_global_auto_init=False/Tier 3/FAC_CODEGRAPH=off/缺 CLI 都是零子进程跳过"

def s_sync_root_degrade():
    use(CG_FAKE_SHAPE="v167")
    auth = {"FAC_HOME": _auth_home("degrade")}
    R = _sync_repo("cg-syncroot-bad")
    assert codegraph.sync_root_index(R, env=auth)["synced"] is True
    use(CG_FAKE_SHAPE="v167", CG_FAKE="bad")
    bad = codegraph.sync_root_index(R, env=auth)
    assert bad["ok"] is False and bad["synced"] is False and bad["skipped"] is False and bad["provider"] == "none" and "codegraph sync 失败" in bad["degraded_reason"], bad
    use(CG_FAKE_SHAPE="v167", CG_FAKE="slow")
    slow = codegraph.sync_root_index(R, timeout_s=0.5, env=auth)
    assert slow["ok"] is False and slow["synced"] is False and "超时" in slow["degraded_reason"], slow
    faildir = os.path.join(T, "cg-initfail-bin"); os.makedirs(faildir, exist_ok=True)
    w(faildir, "codegraph", "#!/usr/bin/env python3\nimport json, os, sys\na = sys.argv[1:]\nif a[:1] == ['init']: sys.stderr.write('init 坏了'); sys.exit(3)\n"
      "os.makedirs('.codegraph', exist_ok=True)\nprint(json.dumps({'ok': True, 'pendingChanges': {'added': 0, 'modified': 0, 'removed': 0}, 'index': {'state': 'complete'}}))\n")
    os.chmod(os.path.join(faildir, "codegraph"), 0o755)
    R3 = _sync_repo("cg-syncroot-initfail")
    r = codegraph.sync_root_index(R3, env=dict(auth, FAC_CODEGRAPH_BIN=os.path.join(faildir, "codegraph")))
    assert r["ok"] is False and r["synced"] is False and r["skipped"] is False and "codegraph init 失败" in r["degraded_reason"], r
    for fake, word in (("bad", "sync 失败"), ("slow", "超时"), ("", "")):
        env = dict(os.environ, FAC_HOME=auth["FAC_HOME"], CG_FAKE_SHAPE="v167", CG_FAKE=fake)
        p = subprocess.run([sys.executable, os.path.join(S, "codegraph.py"), "sync-root", "--root", R, "--timeout-s", "0.5"], env=env, capture_output=True, text=True, timeout=30)
        d = json.loads(p.stdout)
        assert p.returncode == 0 and d["synced"] is (fake == "") and d["skipped"] is False and word in d["degraded_reason"], (fake, p.returncode, p.stdout[:300], p.stderr[-200:])
    return "sync 退非 0 或超时、init 退非 0 都只回 ok=False 的降级信封（synced=False）；sync-root 命令行三种情况都退 0，成了 synced=True"

# v0.17 Wave 2：半截空壳 .codegraph/ 自愈（负向核对：撤掉 ensure_worktree_index 里 kind == "uninit" 的补 init 分支，下面第 1 条必红）
def s_half_init_heal():
    use()
    bindir = os.path.join(T, "cg-halfinit-bin"); os.makedirs(bindir, exist_ok=True)
    # 假 CLI 照真机 codegraph 1.6.7 的样子：.codegraph/ 里没 .done（init 没跑完）时 sync 报「CodeGraph not initialized」退 1；
    # CG_FAKE_LOCKED 时改报 database is locked；CG_FAKE_INIT_FAIL 时 init 退 3 且不写 .done
    w(bindir, "codegraph", "#!/usr/bin/env python3\nimport json, os, sys\na = sys.argv[1:]\nos.makedirs('.codegraph', exist_ok=True)\n"
      "with open('.codegraph/.calls', 'a') as f: f.write(' '.join(a[:1]) + '\\n')\n"
      "if a[:1] == ['init']:\n"
      "    if os.environ.get('CG_FAKE_INIT_FAIL'): sys.stderr.write('init 坏了'); sys.exit(3)\n"
      "    if os.environ.get('CG_FAKE_INIT_NODONE'): print(json.dumps({'ok': True})); sys.exit(0)\n"
      "    open('.codegraph/.done', 'w').write('1'); print(json.dumps({'ok': True})); sys.exit(0)\n"
      "if a[:1] == ['sync']:\n"
      "    lk = os.environ.get('CG_FAKE_LOCKED')\n"
      "    if lk: sys.stderr.write('Error: database is locked' + ('. CodeGraph not initialized' if lk == 'both' else '')); sys.exit(1)\n"
      "    if not os.path.exists('.codegraph/.done'): sys.stderr.write('Error: CodeGraph not initialized. Run codegraph init first.'); sys.exit(1)\n"
      "    sys.exit(0)\n"
      "print(json.dumps({'ok': True, 'pendingChanges': {'added': 0, 'modified': 0, 'removed': 0}, 'index': {'state': 'complete'}}))\n")
    os.chmod(os.path.join(bindir, "codegraph"), 0o755)
    exe = os.path.join(bindir, "codegraph"); iso = os.path.join(T, "cg-auth-iso"); os.makedirs(iso, exist_ok=True)
    def half(name, **extra):   # 一个 init 中途被杀、只留下空 .codegraph/ 的主仓
        R = _sync_repo(name); os.makedirs(os.path.join(R, ".codegraph")); return R
    def calls(R): return [c for c in open(os.path.join(R, ".codegraph", ".calls"), encoding="utf-8").read().split() if c in ("init", "sync")]   # 自愈成功后还有一次 status，不数
    auth = dict(os.environ, FAC_CODEGRAPH_BIN=exe, FAC_HOME=_auth_home("halfinit"))
    R = half("cg-halfinit-a")
    r = codegraph.ensure_worktree_index(R, R, auto_init=True, env=auth)
    assert r["ok"] and r["synced"] is True and r["self_healed"] is True and r["provider"] == "codegraph" and r["auto_initialized"] is True, r
    assert calls(R) == ["sync", "init", "sync"] and os.path.isfile(os.path.join(R, ".codegraph", ".done")), calls(R)
    assert git(R, "status", "--porcelain") == "", git(R, "status", "--porcelain")
    R = half("cg-halfinit-b")
    r = codegraph.sync_root_index(R, env=auth)
    assert r["ok"] and r["synced"] is True and r["skipped"] is False and r["self_healed"] is True and r["auto_initialized"] is False, r   # 已有目录不算首次建库
    assert calls(R) == ["sync", "init", "sync"], calls(R)
    for tag, e in (("未授权", dict(auth, FAC_HOME=iso)), ("明写 off", dict(auth, FAC_CODEGRAPH_AUTO_INIT="off")), ("不认全局授权", None)):
        R = half("cg-halfinit-no-" + ("g" if e is None else tag))
        r = codegraph.sync_root_index(R, env=e or auth, allow_global_auto_init=False)
        assert r["ok"] is False and r["synced"] is False and r["skipped"] is False and r["provider"] == "none", r
        assert "CodeGraph not initialized" in r["degraded_reason"] and "半截空壳" in r["degraded_reason"] and "未允许自动建库" in r["degraded_reason"], r
        assert calls(R) == ["sync"] and not os.path.exists(os.path.join(R, ".codegraph", ".done")), (tag, calls(R))
    R = half("cg-halfinit-plain")
    r = codegraph.ensure_worktree_index(R, R, env=auth)
    assert r["ok"] is False and calls(R) == ["sync"] and "未允许自动建库" in r["degraded_reason"], r   # 没开 auto_init/self_heal：不自愈
    R = half("cg-halfinit-locked")
    r = codegraph.sync_root_index(R, env=dict(auth, CG_FAKE_LOCKED="1"))
    assert r["ok"] is False and r["synced"] is False and r["skipped"] is False and "database is locked" in r["degraded_reason"] and "正常并发" in r["degraded_reason"], r
    assert calls(R) == ["sync"] and not os.path.exists(os.path.join(R, ".codegraph", ".done")), calls(R)   # 被占用绝不当损坏：零次 init
    R = half("cg-halfinit-both")
    r = codegraph.sync_root_index(R, env=dict(auth, CG_FAKE_LOCKED="both"))   # 锁与“没初始化”同时在输出里：算锁
    assert r["ok"] is False and calls(R) == ["sync"], (r, calls(R))
    R = half("cg-halfinit-initfail")
    r = codegraph.sync_root_index(R, env=dict(auth, CG_FAKE_INIT_FAIL="1"))
    assert r["ok"] is False and r["synced"] is False and "补跑 init 自愈失败" in r["degraded_reason"] and "init 坏了" in r["degraded_reason"], r
    assert calls(R) == ["sync", "init"], calls(R)   # 补的 init 没成：不再白跑一次 sync
    R = _sync_repo("cg-halfinit-first")
    r = codegraph.ensure_worktree_index(R, R, auto_init=True, env=dict(auth, CG_FAKE_INIT_FAIL="1"))
    assert r["ok"] is False and calls(R) == ["init", "sync"] and "刚才的 init 没成" in r["degraded_reason"], r   # 首次建库没成：同一次里不跑两遍 init
    for e in (dict(auth, CG_FAKE_LOCKED="1"), auth):
        R = half("cg-halfinit-cli-" + ("lock" if "CG_FAKE_LOCKED" in e else "ok"))
        p = subprocess.run([sys.executable, os.path.join(S, "codegraph.py"), "sync-root", "--root", R], env=e, capture_output=True, text=True, timeout=30)
        d = json.loads(p.stdout)
        assert p.returncode == 0 and d["synced"] is (e is auth) and d["skipped"] is False, (p.returncode, p.stdout[:300])
        assert calls(R) == (["sync"] if e is not auth else ["sync", "init", "sync"]), calls(R)
    return "半截空壳 .codegraph/ 下 sync 报 CodeGraph not initialized：允许建库时补一次 init 再 sync 自愈（ok、synced、self_healed；已有目录仍 auto_initialized=False）；未授权/项目明写 off/allow_global_auto_init=False/没开 auto_init 都不自愈、原因写明半截空壳；database is locked（含两类提示同时在）零次 init 直接降级；补的 init 没成不再白跑 sync；首次建库没成同一次不跑两遍 init"

# v0.17 Wave 2：impact_chains 索引没就绪早退（负向核对：撤掉 _query_graph_signals 里 ens.get("ok") is False 的早退，下面前两段必红）
def s_chains_early_exit():
    use(FAC_CODEGRAPH="codegraph", CG_FAKE_SHAPE="v167")
    root = repo("cg-chain-early", {"src/feat.py": "def run():\n    return 1\n", "tests/test_feat.py": "import feat\n", ".gitignore": "_tmp/\n",
                                   ".factory/impact.json": json.dumps(CFG) + "\n", "ui/x.js": "export const x = 1;\n"})
    gcfg = impact.graph_config(root); files = ["ui/x.js"]
    calls = []
    real = codegraph.ensure_worktree_index, codegraph.affected, codegraph.impact
    def spy(name, ret):
        def f(*a, **k): calls.append(name); return ret
        return f
    try:
        codegraph.affected, codegraph.impact = spy("aff", {}), spy("imp", {})
        why = ".codegraph 不存在，且未允许自动初始化"
        codegraph.ensure_worktree_index = spy("ens", {"ok": False, "synced": False, "provider": "none", "degraded_reason": why})
        sig, meta = impact_chains._query_graph_signals(root, root, "origin/main", files, gcfg)
        assert sig == {} and meta == {"provider": "none", "fresh": False, "degraded_reason": why}, (sig, meta)
        assert calls == ["ens"], calls   # affected/impact 一次都不调
        calls.clear(); codegraph.ensure_worktree_index = spy("ens", {"ok": False})
        sig, meta = impact_chains._query_graph_signals(root, root, "origin/main", files, gcfg)
        assert meta["degraded_reason"] == "codegraph 索引未就绪" and calls == ["ens"], (meta, calls)
        for old in (None, {}, {"ok": True}, {"synced": True}):   # 老替身：没明说 ok=False 就照旧往下走
            calls.clear(); codegraph.ensure_worktree_index = spy("ens", old)
            sig, meta = impact_chains._query_graph_signals(root, root, "origin/main", files, gcfg)
            assert calls == ["ens", "aff", "imp"], (old, calls)
    finally:
        codegraph.ensure_worktree_index, codegraph.affected, codegraph.impact = real
    calls.clear()
    real_aff = codegraph.affected
    def aff_spy(*a, **k): calls.append("aff"); return real_aff(*a, **k)
    codegraph.affected = aff_spy
    try:
        res = impact_chains.compute_chains(root, root, base="origin/main", files=files)   # 真模块：没索引、自检机器没授权
    finally:
        codegraph.affected = real_aff
    assert not os.path.exists(os.path.join(root, ".codegraph")) and res["graph"] == {"provider": "none", "fresh": False, "degraded_reason": ".codegraph 不存在，且未允许自动初始化"}, (res.get("graph"), calls)
    assert calls == [] and res["tier"] == "L1", (calls, res["reason"])   # 干净的降级原因留在 graph 里，没被后面的 affected 盖掉
    return "ensure_worktree_index 明说 ok=False 时 _query_graph_signals 立刻早退：保留原始 degraded_reason、affected/impact 零调用、没带原因时兜底「codegraph 索引未就绪」；返回 None 或没明说 ok=False 的旧替身照常往下走；compute_chains 的 graph 留的是「.codegraph 不存在，且未允许自动初始化」"


# v0.17 Wave 2 返工：锁占用非阻断（负向核对：撤掉 _lock 的 nonblocking/LOCK_NB，下面耗时断言必红；撤掉 sync_root_index 的 skipped 保留，skipped/lock_busy 断言必红）
def s_sync_lock_busy():
    use(CG_FAKE_SHAPE="v167")
    auth = {"FAC_HOME": _auth_home("lockbusy")}
    R = _sync_repo("cg-lockbusy")
    assert codegraph.sync_root_index(R, env=auth)["synced"] is True
    lockp = os.path.join(R, "_tmp", "factory", "cg-cache", "root.lock")
    holder = subprocess.Popen([sys.executable, "-c",
        "import fcntl, sys, time\n"
        "f = open(sys.argv[1], 'a+b')\n"
        "fcntl.flock(f.fileno(), fcntl.LOCK_EX)\n"
        "sys.stdout.write('locked\\n'); sys.stdout.flush()\n"
        "time.sleep(3)\n", lockp], stdout=subprocess.PIPE, text=True)
    try:
        assert holder.stdout.readline().strip() == "locked", "子进程没拿到 root.lock"
        t0 = time.monotonic()
        r = codegraph.sync_root_index(R, env=auth, nonblocking=True)
        dt = time.monotonic() - t0
        t1 = time.monotonic()
        r2 = codegraph.ensure_worktree_index(R, R, auto_init=False, nonblocking=True, env=auth)
        dt2 = time.monotonic() - t1
    finally:
        holder.wait(timeout=10)
    assert dt < 1.0 and dt2 < 1.0, (dt, dt2)
    assert r["ok"] is True and r["synced"] is False and r["skipped"] is True and r["lock_busy"] is True and r["provider"] == "codegraph", r
    assert "锁" in r["degraded_reason"] and "占用" in r["degraded_reason"] and "本拍跳过" in r["degraded_reason"], r
    assert r2["ok"] is True and r2["synced"] is False and r2["skipped"] is True and r2["lock_busy"] is True and r2["provider"] == "codegraph", r2
    r3 = codegraph.sync_root_index(R, env=auth, nonblocking=True)   # 锁放掉后照常同步
    assert r3["ok"] is True and r3["synced"] is True and r3["skipped"] is False and not r3.get("lock_busy"), r3
    return "另一进程持 root.lock 3 秒时 sync_root_index(nonblocking=True) 与 ensure_worktree_index(nonblocking=True) 都在 <1.0 秒返回 ok=True、synced=False、skipped=True、lock_busy=True（原因写锁被占用本拍跳过）；锁释放后照常 synced=True、skipped=False"

# v0.17 Wave 2 返工：验收 F2——首次 init 退 0 但紧随 sync 仍报 not initialized（负向核对：不加 init_ok 区分、照旧写“刚才的 init 没成”，下面必红）
def s_first_init_ok_uninit():
    use()
    bindir = os.path.join(T, "cg-initok-bin"); os.makedirs(bindir, exist_ok=True)
    w(bindir, "codegraph", "#!/usr/bin/env python3\nimport json, os, sys\na = sys.argv[1:]\n"
      "os.makedirs('.codegraph', exist_ok=True)\n"
      "with open('.codegraph/.calls', 'a') as f: f.write(' '.join(a[:1]) + '\\n')\n"
      "if a[:1] == ['init']:\n"
      "    if os.environ.get('CG_FAKE_INIT_FAIL'): sys.stderr.write('init 坏了'); sys.exit(3)\n"
      "    print(json.dumps({'ok': True})); sys.exit(0)\n"   # 退 0，但不写 .done（半截空壳）
      "if a[:1] == ['sync']: sys.stderr.write('Error: CodeGraph not initialized. Run codegraph init first.'); sys.exit(1)\n"
      "print(json.dumps({'ok': True, 'pendingChanges': {'added': 0, 'modified': 0, 'removed': 0}, 'index': {'state': 'complete'}}))\n")
    os.chmod(os.path.join(bindir, "codegraph"), 0o755)
    auth = dict(os.environ, FAC_CODEGRAPH_BIN=os.path.join(bindir, "codegraph"), FAC_HOME=_auth_home("initok"))
    R = _sync_repo("cg-initok-a")
    r = codegraph.ensure_worktree_index(R, R, auto_init=True, env=auth)
    calls = [c for c in open(os.path.join(R, ".codegraph", ".calls"), encoding="utf-8").read().split() if c in ("init", "sync")]
    assert r["ok"] is False and r.get("synced") is not True and calls == ["init", "sync"], (r, calls)
    assert "init 已退 0" in r["degraded_reason"] and "没再补跑" in r["degraded_reason"] and "init 没成" not in r["degraded_reason"], r
    R2 = _sync_repo("cg-initok-b")   # 反向：init 退非 0 时仍写“init 没成”，不写“已退 0”
    r2 = codegraph.ensure_worktree_index(R2, R2, auto_init=True, env=dict(auth, CG_FAKE_INIT_FAIL="1"))
    assert r2["ok"] is False and "init 没成" in r2["degraded_reason"] and "init 已退 0" not in r2["degraded_reason"], r2
    return "首次 init 退 0、紧随 sync 仍报 not initialized：degraded_reason 写「刚才 init 已退 0，没再补跑」且不含「init 没成」，同一次不跑第二遍 init；首次 init 退非 0 仍写「刚才的 init 没成」"

def s_probe_remote_codegraph():
    base = os.path.join(T, "cg-probe-remote"); home = os.path.join(base, "home")
    fake = os.path.join(base, "bin"); nobin = os.path.join(base, "nobin")
    for d in (home + "/.local/bin", home + "/.cargo/bin", fake, nobin, base + "/tools"): os.makedirs(d, exist_ok=True)
    for c in ("uname", "awk", "df", "tr", "head", "wc", "sed", "id", "ls", "sleep", "cat", "date", "sysctl", "vm_stat", "sh", "grep", "nproc"):
        p = shutil.which(c)
        if p: os.symlink(p, os.path.join(nobin, c))
    def mk(path, ver):
        with open(path, "w", encoding="utf-8") as f: f.write("#!/bin/sh\necho %s\n" % ver)
        os.chmod(path, 0o755)
    def run(path):
        env = os.environ.copy(); env.update(PATH=path, HOME=home, FAC_TOOLS_DIR=os.path.join(base, "tools"))
        for k in ("FAC_CODEGRAPH", "FAC_CODEGRAPH_BIN"): env.pop(k, None)
        r = subprocess.run([os.path.join(nobin, "sh"), "-c", places.PROBE_SH], capture_output=True, text=True, env=env, timeout=30)
        return r, places.parse_probe(r.stdout)
    mk(os.path.join(fake, "codegraph"), "v1.6.7")
    r, f = run(fake + ":" + nobin)
    assert r.returncode == 0 and f and f.get("codegraph") == "ok" and "1.6.7" in f.get("codegraph_ver", ""), (r.returncode, f, r.stderr[-200:])
    os.unlink(os.path.join(fake, "codegraph"))
    r, f = run(nobin)
    assert r.returncode == 0 and f and f.get("codegraph") == "no", (r.returncode, f)
    mk(os.path.join(home, ".local", "bin", "codegraph"), "codegraph 1.6.7")
    r, f = run(nobin)
    assert r.returncode == 0 and f and f.get("codegraph") == "ok" and "1.6.7" in f.get("codegraph_ver", ""), (r.returncode, f)
    os.unlink(os.path.join(home, ".local", "bin", "codegraph"))
    mk(os.path.join(home, ".cargo", "bin", "codegraph"), "v9.9.9")
    r, f = run(nobin)
    assert r.returncode == 0 and f and f.get("codegraph") == "ok" and "9.9.9" in f.get("codegraph_ver", ""), (r.returncode, f)
    os.unlink(os.path.join(home, ".cargo", "bin", "codegraph"))
    tcg = os.path.join(base, "tools", "tool", "bin", "codegraph"); os.makedirs(os.path.dirname(tcg), exist_ok=True); mk(tcg, "v2.0.0")
    r, f = run(nobin)
    assert r.returncode == 0 and f and f.get("codegraph") == "ok" and "2.0.0" in f.get("codegraph_ver", ""), (r.returncode, f)
    return "PROBE_SH 按 PATH、~/.local/bin、~/.cargo/bin、FAC_TOOLS_DIR/*/bin 探到 codegraph=ok 与版本；缺了记 codegraph=no，探测照常成功"

def _ui_shots_hash():
    root = os.path.join(H, "scripts", "ui"); h = hashlib.sha256(); n = 0
    skipd = {"__pycache__", ".git", ".pytest_cache", "node_modules", "_tmp"}; skipf = {".DS_Store"}
    skipsuf = (".pyc", ".pyo", ".swp", ".swo", ".tmp", "~")
    for dp, dns, fns in os.walk(root):
        dns[:] = sorted(x for x in dns if x not in skipd)
        for fn in sorted(fns):
            if fn in skipf or fn.endswith(skipsuf): continue
            p = os.path.join(dp, fn)
            if os.path.islink(p): continue
            try: st = os.stat(p); data = open(p, "rb").read()
            except OSError: continue
            rel = os.path.relpath(p, root).replace(os.sep, "/")
            h.update(rel.encode("utf-8")); h.update(b"\0"); h.update(oct(st.st_mode & 0o111).encode("ascii")); h.update(b"\0"); h.update(data); h.update(b"\0"); n += 1
    return h.hexdigest() if n else ""

def s_remote_codegraph():
    def run_env_extra(path):
        r = subprocess.run(["bash", "-c", 'unset FAC_EXTRA_PATH; . "$1" >/dev/null 2>&1; printf "%s" "${FAC_EXTRA_PATH:-}"', "env", path],
                           capture_output=True, text=True, timeout=30)
        assert r.returncode == 0, (r.returncode, r.stderr[-200:])
        return r.stdout
    files = {("m%02d.py" % i): "def run():\n    return %d\n" % i for i in range(60)}
    files[".gitignore"] = "_tmp/\n"
    root = repo("cg-remote", files)
    wt = os.path.join(root, "_tmp", "wt"); os.makedirs(os.path.join(root, "_tmp"), exist_ok=True)
    git(root, "worktree", "add", "-q", "-b", "work", wt)
    brief = os.path.join(root, "_tmp", "factory", "cgj", "brief.md"); w(root, "_tmp/factory/cgj/brief.md", "# 任务\n")
    lout = os.path.join(root, "_tmp", "factory", "cgj", "out-zcode"); os.makedirs(lout, exist_ok=True)
    eng = os.path.join(T, "cg-remote-eng"); w(T, "cg-remote-eng", "#!/bin/sh\nexit 0\n"); os.chmod(eng, 0o755)
    tbare = os.path.join(T, "cg-remote-bare"); git(T, "init", "-q", "--bare", tbare); git(root, "push", "-q", tbare, "HEAD:refs/heads/work")
    def setup(tag, parent=None, tools_cg=False):
        base = os.path.join(parent or T, "cg-remote-" + tag); rr = os.path.join(base, "rr"); rh = os.path.join(rr, "rh")
        fakebin = os.path.join(base, "bin"); os.makedirs(fakebin); os.makedirs(os.path.join(rh, ".local", "bin"))
        ssh = os.path.join(fakebin, "ssh")
        w(fakebin, "ssh", r"""#!/usr/bin/env python3
import os, sys, subprocess
args = sys.argv[1:]
if '-G' in args:
    print('controlpath none'); sys.exit(0)
if '-O' in args: sys.exit(0)
takes = {'-o','-p','-l','-i','-F','-S','-L','-R','-D','-J','-W','-b','-c','-m','-E','-e','-I','-Q','-w'}
i = 0; host = None
while i < len(args):
    a = args[i]
    if a in takes: i += 2; continue
    if a.startswith('-'): i += 1; continue
    host = a; i += 1; break
cmd = args[i:]
home = os.path.join(os.environ['RR_HOME'], host)
os.makedirs(home, exist_ok=True)
env = dict(os.environ); env['HOME'] = home
env['PATH'] = ':'.join([os.path.join(home, '.local', 'bin'), os.path.join(home, '.cargo', 'bin'), '/usr/local/sbin', '/usr/local/bin', '/usr/sbin', '/usr/bin', '/sbin', '/bin'])
if not cmd: sys.exit(0)
if len(cmd) == 1: r = subprocess.run(['bash', '-c', cmd[0]], cwd=home, env=env)
else: r = subprocess.run(cmd, cwd=home, env=env)
sys.exit(r.returncode)
""")
        os.chmod(ssh, 0o755)
        os.makedirs(os.path.join(rh, "fac", "kit", "zcode"), exist_ok=True)
        shutil.copy(os.path.join(H, "scripts", "engines", "fac-path.sh"), os.path.join(rh, "fac", "kit", "zcode", "fac-path.sh"))
        zc = os.path.join(rh, ".local", "bin", "zcode"); w(os.path.dirname(zc), os.path.basename(zc), "#!/bin/sh\nexit 0\n"); os.chmod(zc, 0o755)
        cg = os.path.join(rh, "fac", "tools", "tool", "bin", "codegraph") if tools_cg else os.path.join(rh, ".local", "bin", "codegraph")
        if tools_cg:
            w(rh, ".config/factory/config", "FAC_TOOLS_DIR=%s\n" % os.path.join(rh, "fac", "tools"))
        w(os.path.dirname(cg), "codegraph", r"""#!/usr/bin/env python3
import os, sys, time
a = sys.argv[1:]
mode = os.environ.get("RCG_MODE", "ok")
with open(os.path.join(os.environ.get("HOME", "/tmp"), "cg-calls.log"), "a", encoding="utf-8") as f: f.write(" ".join(a) + "\n")
if a[:1] == ["--version"]: print("v1.6.7"); sys.exit(0)
if mode == "slow": time.sleep(3); sys.exit(0)   # 3 秒仍远大于 0.2 秒超时阈值：正常靠 timeout 截断，缺 timeout 时也不无谓空等 8 秒
if mode == "syncfail" and a[:1] == ["sync"]: sys.exit(3)
if mode == "initfail" and a[:1] == ["init"]: sys.exit(3)
if a[:1] == ["init"]:
    os.makedirs(".codegraph", exist_ok=True)
    open(".codegraph/.init-calls", "a", encoding="utf-8").write(" ".join(a) + "\n")
    open(".codegraph/.calls", "a", encoding="utf-8").write("init\n")
    open(".codegraph/index.db", "w", encoding="utf-8").write("remote-index\n")
elif a[:1] == ["sync"]:
    os.makedirs(".codegraph", exist_ok=True)
    open(".codegraph/.calls", "a", encoding="utf-8").write("sync\n")
    open(".codegraph/.sync-cwd", "w", encoding="utf-8").write(os.getcwd())
    open(".codegraph/index.db", "w", encoding="utf-8").write("remote-index\n")
else: sys.exit(2)
""")
        os.chmod(cg, 0o755)
        os.makedirs(os.path.join(rh, "fac", "tools", "ui-shots"), exist_ok=True)
        w(rh, "fac/tools/ui-shots/shots.mjs", "// test\n")
        w(rh, "fac/tools/.ui-shots.sha", _ui_shots_hash() + "\n")
        os.makedirs(os.path.join(rh, "fac", "out", "cgj", "o"), exist_ok=True)
        bare = os.path.join(rh, "fac", "cgremote.git"); os.makedirs(os.path.dirname(bare), exist_ok=True)
        shutil.copytree(tbare, bare, ignore=shutil.ignore_patterns("*.lock"))
        env = os.environ.copy()
        for k in list(env):
            if k.startswith(("FAC_CODEGRAPH", "FAC_SPANNERCG", "FAC_REMOTE_CODEGRAPH", "CG_FAKE")) or k == "FAC_EXTRA_PATH": env.pop(k, None)
        env["PATH"] = fakebin + os.pathsep + env.get("PATH", "")
        env.update({"RR_HOME": rr, "FAC_HOST": "rh", "FAC_JOB": "cgj", "FAC_ENGINE": "zcode", "FAC_ROLE": "审查", "FAC_WORKTREE": wt, "FAC_BRIEF": brief, "FAC_OUT": lout, "FAC_TMO": "60", "FAC_BASE": "main", "FAC_PROJECT_ROOT": root, "FAC_PROJECT": "cgremote", "FAC_ENGINE_SCRIPT": eng, "FAC_HOME": os.path.join(base, "fachome")})
        def run(act, **kw):
            e = env.copy(); e.update({k: str(v) for k, v in kw.items()})
            return subprocess.run(["bash", os.path.join(H, "scripts", "drivers", "remote.sh"), act], env=e, capture_output=True, text=True, timeout=60)
        return rh, run
    rh, run = setup("ok")
    p = run("prepare"); assert p.returncode == 0, (p.returncode, p.stdout[-300:], p.stderr[-300:])
    cache = os.path.join(rh, "fac", "codegraph", "cgremote")
    assert open(os.path.join(cache, ".codegraph", ".init-calls"), encoding="utf-8").read().splitlines() == ["init -y --local-only ."]
    assert open(os.path.join(cache, ".codegraph", ".calls"), encoding="utf-8").read().splitlines() == ["init", "sync"]
    assert open(os.path.join(cache, ".codegraph", ".sync-cwd"), encoding="utf-8").read() == cache
    outdir = os.path.join(rh, "fac", "out", "cgj")
    assert os.path.isfile(os.path.join(outdir, "codegraph-snapshot", "index.db"))
    assert open(os.path.join(outdir, "codegraph-bin"), encoding="utf-8").read().strip() == os.path.join(rh, ".local", "bin")
    assert os.path.join(rh, ".local", "bin") in run_env_extra(os.path.join(outdir, "run.env")).split(":")
    p = run("start"); assert p.returncode == 0 and "started" in p.stdout, (p.returncode, p.stdout[-300:], p.stderr[-300:])
    rw = os.path.join(rh, "fac", "work", "cgj")
    assert os.path.isfile(os.path.join(rw, ".codegraph", "index.db"))
    ex = subprocess.run(["git", "-C", rw, "rev-parse", "--git-path", "info/exclude"], capture_output=True, text=True).stdout.strip()
    if not os.path.isabs(ex): ex = os.path.join(rw, ex)
    lines = [x.strip() for x in open(ex, encoding="utf-8").read().splitlines()]
    assert ".codegraph/" in lines or "/.codegraph/" in lines, lines
    assert subprocess.run(["git", "-C", rw, "status", "--porcelain"], capture_output=True, text=True).stdout == ""
    rv = open(os.path.join(outdir, "run.env"), encoding="utf-8").read()
    extra = run_env_extra(os.path.join(outdir, "run.env"))
    assert os.path.join(rh, ".local", "bin") in extra.split(":") and "FAC_EXTRA_PATH=" in rv, (extra, rv)
    p = run("prepare"); assert p.returncode == 0, p.stderr[-200:]
    assert open(os.path.join(cache, ".codegraph", ".calls"), encoding="utf-8").read().splitlines() == ["init", "sync", "sync"]
    rh2, run2 = setup("neg")
    cgp = os.path.join(rh2, ".local", "bin", "codegraph"); cgsrc = open(cgp, encoding="utf-8").read()
    os.unlink(cgp)
    p = run2("prepare"); lines = (p.stdout + p.stderr).splitlines()
    assert p.returncode == 0 and len([x for x in lines if "codegraph" in x]) == 1 and "跳过" in "\n".join(lines), (p.returncode, lines)
    assert not os.path.isdir(os.path.join(rh2, "fac", "codegraph", "cgremote", ".codegraph"))
    p = run2("start"); assert p.returncode == 0 and "started" in p.stdout, (p.returncode, p.stdout[-200:], p.stderr[-200:])
    assert not os.path.isdir(os.path.join(rh2, "fac", "work", "cgj", ".codegraph"))
    w(os.path.dirname(cgp), "codegraph", cgsrc); os.chmod(cgp, 0o755)
    p = run2("prepare", FAC_REMOTE_CODEGRAPH="off"); assert p.returncode == 0, p.stderr[-200:]
    assert not os.path.exists(os.path.join(rh2, "cg-calls.log")) and not os.path.isdir(os.path.join(rh2, "fac", "codegraph", "cgremote", ".codegraph"))
    p = run2("prepare", RCG_MODE="syncfail"); lines = (p.stdout + p.stderr).splitlines()
    assert p.returncode == 0 and len([x for x in lines if "codegraph" in x]) == 1 and "sync 失败" in "\n".join(lines) and "跳过" in "\n".join(lines), (p.returncode, lines)
    assert not os.path.isdir(os.path.join(rh2, "fac", "out", "cgj", "codegraph-snapshot"))
    p = run2("prepare", RCG_MODE="slow", FAC_CODEGRAPH_INIT_TIMEOUT_S="0.2"); lines = (p.stdout + p.stderr).splitlines()
    assert p.returncode == 0 and len([x for x in lines if "codegraph" in x]) == 1 and "超时" in "\n".join(lines) and "跳过" in "\n".join(lines), (p.returncode, lines)
    zh_tmp = os.path.join(T, "中文TMPDIR"); os.makedirs(zh_tmp, exist_ok=True)
    rhz, runz = setup("zh", parent=zh_tmp)
    p = runz("prepare", TMPDIR=zh_tmp); assert p.returncode == 0, (p.returncode, p.stdout[-300:], p.stderr[-300:])
    assert os.path.isfile(os.path.join(rhz, "fac", "out", "cgj", "codegraph-snapshot", "index.db"))
    p = runz("start", TMPDIR=zh_tmp); assert p.returncode == 0 and "started" in p.stdout, (p.returncode, p.stdout[-300:], p.stderr[-300:])
    envz = os.path.join(rhz, "fac", "out", "cgj", "run.env")
    rawz = open(envz, encoding="utf-8").read()
    wantz = os.path.join(rhz, ".local", "bin")
    assert wantz in run_env_extra(envz).split(":"), (wantz, rawz)   # 正：子 shell source 后展开得到中文真实路径
    assert wantz not in rawz, rawz   # 反：run.env 原文按 %q 转义不含中文原文，旧的字面子串断言在中文路径下必红
    rh3, run3 = setup("tools", tools_cg=True)
    p = run3("prepare"); assert p.returncode == 0, (p.returncode, p.stdout[-300:], p.stderr[-300:])
    cache3 = os.path.join(rh3, "fac", "codegraph", "cgremote")
    assert open(os.path.join(cache3, ".codegraph", ".calls"), encoding="utf-8").read().splitlines() == ["init", "sync"]
    p = run3("start"); assert p.returncode == 0 and "started" in p.stdout, (p.returncode, p.stdout[-300:], p.stderr[-300:])
    tbin = os.path.join(rh3, "fac", "tools", "tool", "bin")
    assert tbin in run_env_extra(os.path.join(rh3, "fac", "out", "cgj", "run.env")).split(":"), tbin
    assert os.path.isfile(os.path.join(rh3, "fac", "work", "cgj", ".codegraph", "index.db"))
    return "假 SSH/假 codegraph：远端有 CLI 时 prepare 在 ~/fac/codegraph/<REPO_KEY> init+sync（二次增量只 sync），start 把快照放进工作树并写 info/exclude 保持零脏树、bin 进 run.env FAC_EXTRA_PATH；缺 CLI/off/sync 失败/超时各一行诊断且退 0；中文路径 TMPDIR 下 source run.env 正反核对通过；FAC_TOOLS_DIR/tool/bin/codegraph 命中"

def s_exclude_symlink():
    # v0.17 红队 T03：写 info/exclude 前先过 fail-closed 核验（负向核对：退回只认 git rev-parse --git-path 的老写法，三种软链布置都在仓外写出 .codegraph/，红）
    r = repo("cg-excl", {"a.py": "x=1\n"}); out = os.path.join(T, "仓外-excl"); os.makedirs(out)
    ex = os.path.join(r, ".git", "info", "exclude")
    assert codegraph._write_exclude(r, 5.0, None) == "" and ".codegraph/" in open(ex, encoding="utf-8").read(), "正常仓"
    wt = os.path.join(T, "cg-excl-wt"); git(r, "worktree", "add", "-q", wt, "-b", "exclwt")
    assert codegraph._write_exclude(wt, 5.0, None) == "" and not os.path.exists(os.path.join(wt, ".git", "info")), "合法 worktree"
    assert open(ex, encoding="utf-8").read().count(".codegraph/") == 1, "worktree 该写主仓 common dir 的 exclude"
    o1 = os.path.join(out, "info-link"); os.makedirs(o1); shutil.rmtree(os.path.join(r, ".git", "info")); os.symlink(o1, os.path.join(r, ".git", "info"))
    e1 = codegraph._write_exclude(r, 5.0, None)
    r2 = repo("cg-excl2", {"a.py": "x=1\n"}); o2 = os.path.join(out, "excl-link"); os.makedirs(o2)
    os.makedirs(os.path.join(r2, ".git", "info"), exist_ok=True); ex2 = os.path.join(r2, ".git", "info", "exclude")
    if os.path.exists(ex2): os.remove(ex2)
    os.symlink(os.path.join(o2, "exclude"), ex2); e2 = codegraph._write_exclude(r2, 5.0, None)
    r3 = repo("cg-excl3", {"a.py": "x=1\n"}); o3 = os.path.join(out, "dotgit-link"); shutil.move(os.path.join(r3, ".git"), o3); os.symlink(o3, os.path.join(r3, ".git"))
    e3 = codegraph._write_exclude(r3, 5.0, None)
    assert e1 and e2 and e3 and all("拒绝写入 info/exclude" in e and "软链接" in e for e in (e1, e2, e3)), (e1, e2, e3)
    assert not os.path.exists(os.path.join(o1, "exclude")) and not os.path.exists(os.path.join(o2, "exclude")), "仓外目录被写出了 exclude"
    assert ".codegraph/" not in open(os.path.join(o3, "info", "exclude"), encoding="utf-8").read(), ".git 是软链时写进了仓外 gitdir"
    return "正常仓和真 worktree 照常写入并返回空串；.git/info、.git/info/exclude、.git 任一是软链都返回带「软链接」的错误，仓外不落盘"

def s_exclude_symlink_shared():
    # v0.17 验收 F3 同类：codegraph_brief._exclude 与 skill_sync._write_exclude 同走 codegraph._exclude_target 的 fail-closed 核验
    # （负向核对：两处退回只认 git rev-parse --git-path 的老写法，.git/info、.git 软链两档都在仓外写出 /_ref/，红；skill_sync 老写法只认 exclude 自己是软链，报错口径也不同）
    import skill_sync
    out = os.path.join(T, "仓外-excl-shared"); os.makedirs(out)
    def brief(r): return codegraph_brief._exclude(r)
    def sync(r):
        try: skill_sync._write_exclude(r); return ""
        except skill_sync.Blocked as e: return str(e)
    def text(p): return open(p, encoding="utf-8").read() if os.path.exists(p) else None
    rb = repo("cg-excls-b", {"a.py": "x=1\n"}); exb = os.path.join(rb, ".git", "info", "exclude")
    assert brief(rb) == "" and "/_ref/" in text(exb) and brief(rb) == "" and text(exb).count("/_ref/") == 1, "正常仓：codegraph_brief"
    rs = repo("cg-excls-s", {"a.py": "x=1\n"}); exs = os.path.join(rs, ".git", "info", "exclude")
    assert sync(rs) == "" and "/_ref/" in text(exs), "正常仓：skill_sync"
    wtb, wts = os.path.join(T, "cg-excls-wt-b"), os.path.join(T, "cg-excls-wt-s")
    git(rb, "worktree", "add", "-q", wtb, "-b", "exclsb"); git(rs, "worktree", "add", "-q", wts, "-b", "exclss")
    assert brief(wtb) == "" and text(exb).count("/_ref/") == 1 and not os.path.exists(os.path.join(wtb, ".git", "info")), "合法 worktree：codegraph_brief 该写主仓 common dir"
    assert sync(wts) == "" and text(exs).count("/_ref/") == 1 and not os.path.exists(os.path.join(wts, ".git", "info")), "合法 worktree：skill_sync 该写主仓 common dir"
    def laid(tag, kind):   # 返回 (仓路径, 仓外 exclude 落点)；info、exclude 两档仓外目录先建好（软链指向真目录），dotgit 档 .git 整个挪成仓外目录本身
        r = repo("cg-excls-" + tag, {"a.py": "x=1\n"}); o = os.path.join(out, tag); gi = os.path.join(r, ".git", "info"); target = os.path.join(o, "exclude")
        if kind == "info": os.makedirs(o); shutil.rmtree(gi); os.symlink(o, gi)
        elif kind == "exclude":
            os.makedirs(o); os.makedirs(gi, exist_ok=True)
            if os.path.exists(os.path.join(gi, "exclude")): os.remove(os.path.join(gi, "exclude"))
            os.symlink(target, os.path.join(gi, "exclude"))
        else:
            shutil.move(os.path.join(r, ".git"), o); os.symlink(o, os.path.join(r, ".git")); target = os.path.join(o, "info", "exclude")   # .git 整个挪成仓外目录本身
        return r, target
    for kind in ("info", "exclude", "dotgit"):
        for name, fn, tag in (("codegraph_brief._exclude", brief, "b"), ("skill_sync._write_exclude", sync, "s")):
            r, target = laid("%s-%s" % (kind, tag), kind); before = text(target); e = fn(r)
            assert e and "拒绝写入 info/exclude" in e and "软链接" in e, (kind, name, e)
            assert text(target) == before and "/_ref/" not in (text(target) or ""), (kind, name, "仓外被写出了 exclude", text(target))
    return "正常仓和真 worktree 两处都照常写入（worktree 落主仓 common dir）；.git/info、.git/info/exclude、.git 任一是软链，codegraph_brief._exclude 返回带「软链接」的错误、skill_sync._write_exclude 抛同口径 Blocked，仓外不落盘"

def _laid(tag, kind):
    """软链布置的仓（带 origin）：返回 (仓路径, 仓外目录)。info：.git/info 换成指向仓外空目录的软链；exclude：.git/info/exclude 换成指向仓外（还没有的）
    exclude 的软链；dotgit：.git 整个挪成仓外目录本身、原处留软链。"""
    r = repo(tag, {"a.py": "x=1\n", "README.md": "# t\n"}); o = os.path.join(T, "仓外-" + tag); gi = os.path.join(r, ".git", "info")
    if kind == "info": os.makedirs(o); shutil.rmtree(gi); os.symlink(o, gi)
    elif kind == "exclude":
        os.makedirs(o); os.makedirs(gi, exist_ok=True)
        if os.path.lexists(os.path.join(gi, "exclude")): os.remove(os.path.join(gi, "exclude"))
        os.symlink(os.path.join(o, "exclude"), os.path.join(gi, "exclude"))
    else:
        shutil.move(os.path.join(r, ".git"), o); os.symlink(o, os.path.join(r, ".git"))
    return r, o
def _outside_state(o, kind):
    """仓外目录的样子：{相对路径: 文件字节或目录 None}。dotgit 档仓外就是整个 gitdir，git 自己会刷 index 等，只比 info/ 下的东西。"""
    if kind == "dotgit":
        snap = {}
        info = os.path.join(o, "info")
        if os.path.isdir(info):
            for dp, dns, fns in os.walk(info):
                for d in dns: snap[os.path.relpath(os.path.join(dp, d), o)] = None
                for f in fns:
                    try:
                        with open(os.path.join(dp, f), "rb") as fh: snap[os.path.relpath(os.path.join(dp, f), o)] = fh.read()
                    except FileNotFoundError:
                        continue
        return snap
    snap = {}
    for dp, dns, fns in os.walk(o):
        for d in dns: snap[os.path.relpath(os.path.join(dp, d), o)] = None
        for f in fns:
            with open(os.path.join(dp, f), "rb") as fh: snap[os.path.relpath(os.path.join(dp, f), o)] = fh.read()
    return snap

def s_fac_init_exclude():
    # v0.17 返工 F1：fac init 不再裸写 >> .git/info/exclude，改经 codegraph.append_exclude（负向核对：退回裸写，三种软链布置都在仓外写出 _tmp/ 且退 0，红）
    os.environ["FAC_COMMANDS"] = "off"   # 不装快捷命令，只看 _tmp/ 这一步
    def fac_init(r):
        p = subprocess.run(["bash", os.path.join(S, "fac"), "init"], cwd=r, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
        return p.returncode, p.stderr.decode("utf-8", "replace")
    def lines(p): return [x.strip() for x in (open(p, encoding="utf-8").read() if os.path.exists(p) else "").splitlines()]
    r = repo("cg-init-nrm", {"a.py": "x=1\n"}); ex = os.path.join(r, ".git", "info", "exclude")
    rc, err = fac_init(r); assert rc == 0 and not err, (rc, err[-400:])
    assert lines(ex).count("_tmp/") == 1, "正常仓：_tmp/ 恰好一行"
    assert fac_init(r)[0] == 0 and lines(ex).count("_tmp/") == 1, "再跑一次不重复追加"
    rg = repo("cg-init-gi", {"a.py": "x=1\n", ".gitignore": "_tmp/\n"}); exg = os.path.join(rg, ".git", "info", "exclude"); before = open(exg, "rb").read()
    assert fac_init(rg)[0] == 0 and open(exg, "rb").read() == before, ".gitignore 已有 _tmp/：不动 info/exclude"
    wt = os.path.join(T, "cg-init-wt"); git(r, "worktree", "add", "-q", wt, "-b", "initwt")
    rc, err = fac_init(wt); assert rc == 0 and not err, (rc, err[-400:])
    assert not os.path.exists(os.path.join(wt, ".git", "info")) and lines(ex).count("_tmp/") == 1, "合法 worktree：只落主仓 common dir，工作树里不建 .git/info"
    for kind in ("info", "exclude", "dotgit"):
        rr, o = _laid("cg-init-" + kind, kind); before = _outside_state(o, kind); target = os.path.join(o, "info", "exclude") if kind == "dotgit" else os.path.join(o, "exclude")
        rc, err = fac_init(rr)
        assert rc != 0 and "拒绝写入 info/exclude" in err and "软链接" in err, (kind, rc, err[-300:])
        assert _outside_state(o, kind) == before and (kind == "dotgit" or not os.path.lexists(target)), (kind, "仓外被写出了 exclude")
    return "正常仓、.gitignore 已有 _tmp/ 的仓、真 worktree 都退 0（worktree 只落主仓 common dir，重跑不重复追加）；.git/info、.git/info/exclude、.git 任一是软链都退非 0、stderr 带拒绝原因，仓外零写盘"

def s_start_check_p1_exclude():
    # v0.17 返工 F2：check_p1 补写 _tmp/、.factory/queue/、.factory/pump/ 改经统一入口（负向核对：退回拼 root/.git/info/exclude 裸写，三种软链布置都在仓外写出
    # 这三行、真 worktree 里 queue/pump 一行都写不进去，红）
    import start
    os.environ["FAC_COMMANDS"] = "off"
    RULES = ("_tmp/", ".factory/queue/", ".factory/pump/")
    def lines(p): return [x.strip() for x in (open(p, encoding="utf-8").read() if os.path.exists(p) else "").splitlines()]
    r = repo("cg-p1-nrm", {"a.py": "x=1\n"}); ex = os.path.join(r, ".git", "info", "exclude")
    res = start.check_p1(r, readonly=False); assert res["status"] == "passed", res
    assert all(lines(ex).count(x) == 1 for x in RULES), "正常仓：三条各一行"
    assert "_tmp 已忽略" in res["evidence"] and not any("被拒" in x for x in res["evidence"]), res["evidence"]
    res = start.check_p1(r, readonly=False); assert res["status"] == "passed" and all(lines(ex).count(x) == 1 for x in RULES), "重跑不重复追加"
    wt = os.path.join(T, "cg-p1-wt"); git(r, "worktree", "add", "-q", wt, "-b", "p1wt")
    res = start.check_p1(wt, readonly=False); assert res["status"] == "passed", res
    assert not os.path.exists(os.path.join(wt, ".git", "info")) and all(lines(ex).count(x) == 1 for x in RULES), "真 worktree：三条都落主仓 common dir"
    for kind in ("info", "exclude", "dotgit"):
        rr, o = _laid("cg-p1-" + kind, kind); before = _outside_state(o, kind)
        res = start.check_p1(rr, readonly=False)
        assert res["status"] == "failed", (kind, res)
        ev = res["evidence"]
        assert not any("已自动跑 fac init" in x or "已自动把 _tmp/ 写进" in x for x in ev), (kind, ev)
        assert sum("被拒" in x and "软链接" in x for x in ev) == 2 and ".factory/queue/、.factory/pump/ 写进 .gitignore" in res["todo"] and "把 _tmp/ 写进 .gitignore" in res["todo"], (kind, ev, res["todo"])
        assert _outside_state(o, kind) == before, (kind, "仓外被写盘")
    return "正常仓与真 worktree 下 _tmp/、.factory/queue/、.factory/pump/ 各写一行、P1 通过（worktree 落主仓 common dir，重跑不重复）；.git/info、.git/info/exclude、.git 任一是软链时 P1 不通过，bad/todo 如实带拒绝原因、不谎称写过，仓外零写盘"

_EXCL_SKIP_DIRS = {"selfcheck", "__pycache__"}
_EXCL_SKIP_FILES = {"drivers/remote.sh", "adopt_migrations.py", "codegraph.py"}   # 远端新克隆、升版补丁（各有自己的落点核验）、统一入口自己
def _strip_py(src):
    """Python 源码去掉注释和 docstring（换成空行/截断，行号不变）。"""
    blank, lines = set(), src.split("\n")
    for n in ast.walk(ast.parse(src)):
        if isinstance(n, (ast.Module, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)) and n.body and isinstance(n.body[0], ast.Expr) \
           and isinstance(n.body[0].value, ast.Constant) and isinstance(n.body[0].value.value, str):
            blank.update(range(n.body[0].lineno, n.body[0].end_lineno + 1))
    try: toks = list(tokenize.generate_tokens(io.StringIO(src).readline))
    except (tokenize.TokenError, SyntaxError, IndentationError): toks = []
    cuts = {}
    for t in toks:
        if t.type == tokenize.COMMENT: cuts[t.start[0]] = min(cuts.get(t.start[0], 10 ** 9), t.start[1])
    for i, line in enumerate(lines, 1):
        if i in blank: lines[i - 1] = ""
        elif i in cuts: lines[i - 1] = line[:cuts[i]]
    return "\n".join(lines)
def _strip_sh(line):
    """bash 一行去掉注释：引号外的 # 在词首才是注释，引号里的 # 不算。"""
    q, out, i = None, [], 0
    while i < len(line):
        c = line[i]
        if q:
            if c == "\\" and q == '"' and i + 1 < len(line): out.append(line[i:i + 2]); i += 2; continue
            if c == q: q = None
            out.append(c)
        elif c in "'\"": q = c; out.append(c)
        elif c == "\\" and i + 1 < len(line): out.append(line[i:i + 2]); i += 2; continue
        elif c == "#" and (i == 0 or line[i - 1] in " \t"): break
        else: out.append(c)
        i += 1
    return "".join(out)
def _excl_hits(src, kind):
    """一份源码里直接写 .git/info/exclude 的口子：返回 [(行号, 规则)]。kind 是 py 或 sh。只读（grep、check-ignore）和提示文案里的路径不算。"""
    text = _strip_py(src) if kind == "py" else "\n".join(_strip_sh(x) for x in src.split("\n"))
    rules = [
        ("R2 拼路径", r"join\((?:[^()]|\([^()]*\))*(?:[\"']info[\"']\s*,\s*[\"']exclude[\"']|info/exclude)|[\"']\.git[\"']\s*,\s*[\"']info[\"']"),
        ("R3 字面量赋值", r"(?<![=!<>])=\s*[\"']?[^\s\"';&|]*info/exclude"),
        ("R4 git-path 取路径", r"--git-path[^\n]*info/exclude"),   # relay.sh 的 gpath 通用助手取的是 objects/shallow，不算
        ("R5 以写方式打开", r"open\((?:[^()]|\([^()]*\))*exclude(?:[^()]|\([^()]*\))*,\s*[\"'][awx+]"),
    ]
    if kind == "sh":   # 重定向、命令替换只对 shell 有意义（Python 的 > 是比较）
        rules[0:0] = [("R1 重定向写", r"(?<![0-9&<>])>{1,2}\s*[\"']?[^\n|;&]*exclude"), ("R6 命令替换取路径", r"\$\([^\n)]*info/exclude")]
    hits = set()
    for label, pat in rules:
        hits.update((text.count("\n", 0, m.start()) + 1, label) for m in re.finditer(pat, text))
    return sorted(hits)
def s_exclude_static_guard():
    # v0.17 返工 F1/F2 的同类：机械静态守卫——scripts/ 里（自检、远端新克隆的 remote.sh、自带落点核验的 adopt_migrations.py、统一入口 codegraph.py 除外）
    # 不许再直接拼、重定向写 .git/info/exclude，也不许用 rev-parse --git-path 取它。先拿历次出过事的写法核守卫自己认得（红队 T03、验收 F3、F1、F2），
    # 注释、只读 grep、提示文案不误伤；再扫真树
    must = [
        ("sh", "grep -qxF '_tmp/' x 2>/dev/null || echo '_tmp/' >> \"$ROOT/.git/info/exclude\"\n", "R1"),                                # F1
        ("sh", "echo '#_tmp/' >> .git/info/exclude\n", "R1"),                                                                            # 引号里的 # 不是注释
        ("sh", "EX=\"$R/.git/info/exclude\"\nprintf '_ref/\\n' >> \"$EX\"\n", "R3"),
        ("sh", "ex=\"$(git -C \"$rw\" rev-parse --git-path info/exclude 2>/dev/null)\" || ex=\"\"\nmkdir -p \"$(dirname \"$ex\")\"\n", "R4"),  # remote.sh 式
        ("sh", "ex=\"$(gpath info/exclude)\" || ex=\"\"\nprintf '_tmp/\\n' >> \"$ex\"\n", "R6"),                                        # 经助手间接取路径
        ("py", "gi = os.path.join(root, \".git\", \"info\", \"exclude\")\nos.makedirs(os.path.dirname(gi), exist_ok=True)\n", "R2"),        # F2、F3
        ("py", "p = os.path.join(os.path.dirname(x),\n              \"info\",\n              \"exclude\")\n", "R2"),                                # 括号里套括号、跨行
        ("py", "ex = os.path.join(wt, git(wt, \"rev-parse\", \"--git-path\", \"info/exclude\").strip())\n", "R4"),                       # T03
        ("py", "with open(exclude_path, \"a\") as f:\n    f.write(\"_tmp/\\\\n\")\n", "R5"),
    ]
    for kind, src, rule in must:
        got = _excl_hits(src, kind); assert any(r.startswith(rule) for _, r in got), (rule, got, src)
    clean = [
        ("sh", "# echo '_tmp/' >> \"$ROOT/.git/info/exclude\"\n"),
        ("sh", "grep -qxF '_tmp/' \"$ROOT/.git/info/exclude\" 2>/dev/null\n"),
        ("sh", "ex_err=\"$(python3 \"$HERE/codegraph.py\" append-exclude --root \"$ROOT\" --pattern '_tmp/' 2>&1 >/dev/null)\" || ex_err=\"${ex_err:-退非 0}\"\n"),
        ("sh", "[ -z \"$ex_err\" ] || die \"自动写 .git/info/exclude 被拒。$ex_err\"\n"),
        ("py", "def f(root):\n    \"\"\"把 /_ref/ 写进 .git/info/exclude（worktree 的 .git 是文件，不能直接拼）\"\"\"\n    return codegraph.append_exclude(root, \"/_ref/\")\n"),
        ("py", "x = 1  # .git/info/exclude 落点\n"),
        ("py", "todo.append(\"把 _tmp/ 写进 .gitignore 或 .git/info/exclude\")\nprint(\"自动写入 .git/info/exclude\")\n"),
        ("py", "p, err = codegraph._exclude_target(root, 3, None)\nos.makedirs(os.path.dirname(p), exist_ok=True)\n"),
    ]
    for kind, src in clean: assert _excl_hits(src, kind) == [], (kind, _excl_hits(src, kind), src)
    seen, hits = [], []
    for dp, dns, fns in os.walk(S):
        dns[:] = sorted(d for d in dns if d not in _EXCL_SKIP_DIRS)
        for f in sorted(fns):
            p = os.path.join(dp, f); rel = os.path.relpath(p, S).replace(os.sep, "/")
            if rel in _EXCL_SKIP_FILES or os.path.islink(p) or not os.path.isfile(p): continue
            try: src = open(p, encoding="utf-8").read()
            except (OSError, UnicodeDecodeError): continue
            if f.endswith(".py"): kind = "py"
            elif f.endswith((".sh", ".bash", ".zsh")) or (src.startswith("#!") and "sh" in src.split("\n", 1)[0]): kind = "sh"
            else: continue
            seen.append(rel); hits += [(rel, ln, rule) for ln, rule in _excl_hits(src, kind)]
    # 扫到的要是真树：点名的在、排除的不在（免得路径写错扫了个空还绿）
    assert all(x in seen for x in ("fac", "start.py", "skill_sync.py", "sanitize.py", "codegraph_brief.py", "fulltest.py", "adopt.py")) \
        and not ({"drivers/remote.sh", "adopt_migrations.py", "codegraph.py", "selfcheck/codegraph.sh"} & set(seen)) and len(seen) > 50, seen[:12]
    assert not hits, hits
    return "守卫认得历次 9 种裸写（重定向、字面量赋值、--git-path 和命令替换取路径、os.path.join 拼路径含跨行、写方式 open），注释/只读 grep/提示文案/统一入口调用 8 种不误伤；实扫 scripts/ 的 %d 份源码（排除自检、remote.sh、adopt_migrations.py、codegraph.py）无直接写 info/exclude 的口子" % len(seen)

CHECKS = [
    ("项目画像分级：小仓/纯 Shell 仓 Tier 3 零落盘，大仓选 Tier 1", s_tier),
    ("FAC_CODEGRAPH=off：五个入口都退 provider=none，零子进程", s_off),
    ("有 topology 优先 spannercg，缺了逐级降级且带可读原因", s_spanner),
    ("worktree 隔离副本与 info/exclude", s_worktree),
    ("impact：图谱 tests 只增不减，未覆盖语言回退全量", s_impact),
    ("impact_chains：图谱信号只升不降", s_chains),
    ("简报限长 ≤45 行 ≤3200 B，不摘源码字面量", s_brief),
    ("简报混进密钥/口令 URL：整份丢弃", s_drop),
    ("只读参考文件的生命周期", s_ref),
    ("repo-check --graph/--graph-status", s_repocheck),
    ("flow 符号耦合探测：查得到边、坏 CLI/超时不谎称无耦合", s_flow),
    ("热路径不加载图谱模块", s_hotpath),
    ("配置边界：项目级与机器级键", s_keys),
    ("真实 v1.6.7 status：pendingChanges/index 新鲜度", s_v167_status),
    ("真实 v1.6.7 自动初始化：init -y --local-only 后 sync", s_v167_init),
    ("Tier 2 降级 codegraph：auto_init 建库、AUTO_INIT=off 拦截、force_init 放行", s_tier2_init),
    ("首次建库与首轮 sync 独立超时 eff_init_tmo（本机级配置、跨 worktree 同）", s_init_timeout),
    ("真实 v1.6.7 affected：逐行文件 stdin + affectedTests", s_v167_affected),
    ("真实 v1.6.7 impact：-f 路径调用与 ID 边还原", s_v167_impact),
    ("真实 v1.6.7 cycles：退 1 保留环，退 2/坏 JSON 降级", s_v167_cycles),
    ("codegraph-configured bin 必须绝对路径：相对路径拒执行、绝对路径正常识别", s_configured_bin_abs),
    ("远端 PROBE_SH 探 codegraph 与版本（PATH、~/.local/bin、~/.cargo/bin），缺失不报故障", s_probe_remote_codegraph),
    ("远端 prepare 按需共享建库、start 隔离快照与 FAC_EXTRA_PATH，缺 CLI/off/失败/超时优雅退化", s_remote_codegraph),
    ("--root 不存在目录：profile/status/sync-root 退 2 并出降级信封", s_bad_root),
    ("should_auto_init 真值表：明写开/关、空串或 auto 跟本机全局授权、未授权机器缺省关", s_auto_init_truth),
    ("sync_root_index 主仓非阻断同步：有索引只 sync、缺索引且全局授权才 init、其余零子进程跳过", s_sync_root),
    ("sync/init 失败或超时只回降级信封，sync-root 命令行仍退 0", s_sync_root_degrade),
    ("半截空壳 .codegraph/ 自愈：sync 报没初始化才补一次 init 再 sync，database is locked 绝不重建", s_half_init_heal),
    ("锁占用非阻断：另一进程持 root.lock 时 nonblocking=True 立即返回 skipped/lock_busy 跳过信封", s_sync_lock_busy),
    ("首次 init 退 0 但 sync 仍报未初始化：原因写「init 已退 0，没再补跑」不当成 init 失败", s_first_init_ok_uninit),
    ("impact_chains：索引没就绪（ensure_worktree_index ok=False）早退，原因不被 affected 盖掉", s_chains_early_exit),
    ("info/exclude 软链防线：.git、.git/info、.git/info/exclude 是软链一律拒写不落盘，正常仓与真 worktree 照常写入", s_exclude_symlink),
    ("info/exclude 软链防线同口径：codegraph_brief._exclude、skill_sync._write_exclude 同走 _exclude_target，三种软链布置一律拒写不落盘，正常仓与真 worktree 照常写入", s_exclude_symlink_shared),
    ("fac init 写 _tmp/ 忽略改经 codegraph.append_exclude：.git/info、.git/info/exclude、.git 软链一律退非 0、仓外零写盘；正常仓、.gitignore 已有的仓、真 worktree 退 0", s_fac_init_exclude),
    ("start.check_p1 补写 _tmp/、.factory/queue/、.factory/pump/ 改经 codegraph.append_exclude：三种软链布置 P1 不通过且 bad/todo 带拒绝原因、仓外零写盘；正常仓与真 worktree 各写一行", s_start_check_p1_exclude),
    ("静态守卫：scripts/ 里除自检、remote.sh、adopt_migrations.py、codegraph.py 外不再直接拼或重定向写 .git/info/exclude，也不用 rev-parse --git-path 取它", s_exclude_static_guard),
]
for label, fn in CHECKS:
    try:
        detail = fn()
        print("OK\t%s\t%s" % (label, detail or ""))
    except Exception as exc:
        import traceback
        detail = ("%s: %s" % (type(exc).__name__, exc)).replace("\t", " ").replace("\n", " ")[:700]
        tb = traceback.extract_tb(exc.__traceback__)
        if tb: detail = "%s @%s:%d %s" % (detail, os.path.basename(tb[-1].filename), tb[-1].lineno, (tb[-1].line or "")[:160])
        print("FAIL\t%s\t%s" % (label, detail))
PY
t0=$(date +%s)
python3 "$T/cg_probe.py" "$H" "$T" > "$T/cg_probe.out" 2> "$T/cg_probe.err"; prc=$?
cgt=$(( $(date +%s) - t0 ))
# 第 39 片现 36 条探针（13 条起步，含 4 套假 SSH 远端 prepare/start 与慢超时夹具；v0.17 先加主仓同步 4 条到 27 条，再加自愈、非阻断锁等 4 条，红队收口加 info/exclude 软链防线 1 条，验收返工 F3 再加简报/技能同步同口径 1 条，F1/F2 返工加 fac init、check_p1、静态守卫 3 条）。
# Linux 2-vCPU CI 并发跑 4 片时实测 19～23 秒；慢速 macOS CI 3 片并发实测 54 秒（beta Run 52945239044 macos-latest 3/4：31 条全过，却被旧的 45 秒上限判红）。
# 稳态上限默认 120 秒（CG_SELFCHECK_MAX_S 可覆盖；空、非负整数以外的值退回 120）：给慢机留 2 倍以上余量，仍只拦真正挂死（300 秒建库挂死、死锁）。
# 负向核对：CG_SELFCHECK_MAX_S=0 或退回 15 秒这类过紧阈值时，下面这条耗时项必红。
max_s="${CG_SELFCHECK_MAX_S:-120}"
case "$max_s" in ''|*[!0-9]*) max_s=120;; esac
if [ "$prc" != 0 ] || [ ! -s "$T/cg_probe.out" ]; then
  perr="$(tail -4 "$T/cg_probe.err" 2>/dev/null | tr '\n' ' ' | cut -c1-400)"
  ok "codegraph 探针完整跑完（退出 ${prc}）${perr:+：$perr}" 1
else
  while IFS=$'\t' read -r pst pname pdetail; do
    [ -n "$pst" ] || continue
    if [ "$pst" = OK ]; then prr=0; else prr=1; fi
    if [ -n "$pdetail" ]; then ok "${pname}（${pdetail}）" "$prr"; else ok "$pname" "$prr"; fi
  done < "$T/cg_probe.out"
  cgn="$(grep -c . "$T/cg_probe.out")"
  ok "第 39 片全程离线，${cgn} 条探针共耗时 ${cgt} 秒，不超过 ${max_s} 秒" $([ "$prc" = 0 ] && [ "$cgn" -gt 0 ] && [ "$max_s" -gt 0 ] && [ "$cgt" -le "$max_s" ]; echo $?)
fi
