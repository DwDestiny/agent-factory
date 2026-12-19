echo "== 自动检查：增量验收首轮/返工聚焦、验收耗时遥测、审满上限 SKIP 不挂死"
# 自动检查闭环（E3）：单件首轮验收按影响面增量聚焦（规则∪作者 extra_features + most_likely_to_break + 1 条相邻回归），
# FAC_INCR_ACCEPT=off 或核心改动退回原全量验收；第 2 轮返工聚焦上一轮失败/阻断项∪本轮影响面，第 3 轮自动扩大完整单件全量验收；
# 单件验收收尾写 metrics-incremental.jsonl（kind=accept、job、sha、mode、round、wall_s、result）；
# 分支审满 FAC_MAX_REVIEWS 轮后返工交活，plan_checks 把审查标 SKIP 不入队卡死，独立验收通过自动收束成可以合了，主控手写 review.md 仍优先。
# 负向核对：去掉增量验收分支则首轮/第 2 轮与 full 原因断言红；不记遥测则 metrics 那条红；去掉审满 SKIP 判断则审查入队且卡住、红。
mkdir -p "$T/aclib"
cat > "$T/aclib/run.py" <<'PY'
import json
import os
import shutil
import subprocess
import sys
import time

H, T, MODE = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import impact
import pump

GIT = ["git", "-c", "user.name=t", "-c", "user.email=t@e"]


def sh(*args, cwd=None):
    p = subprocess.run(list(args), cwd=cwd, capture_output=True, text=True)
    if p.returncode:
        raise SystemExit("命令失败 {}：{}".format(args, p.stderr.strip()[:400]))
    return p.stdout


def write(root, rel, text):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def read(root, rel):
    with open(os.path.join(root, rel), encoding="utf-8") as f:
        return f.read()


def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)


def repo(name):
    base = os.path.join(T, "ac-" + name)
    shutil.rmtree(base, ignore_errors=True)
    os.makedirs(base)
    r = os.path.join(base, "r")
    sh("git", "init", "-q", "--bare", os.path.join(base, "o.git"), cwd=base)
    sh("git", "clone", "-q", os.path.join(base, "o.git"), r, cwd=base)
    write(r, ".gitignore", "_tmp/\n")
    write(r, "src/a.py", "def a(): return 1\n")
    write(r, "src/core.py", "x = 1\n")
    write(r, "tests/test_a.py", "import src.a\n")
    write(r, "scripts/selfcheck.sh", "#!/bin/sh\n")
    write(r, ".factory/impact.json", json.dumps({
        "core_full_paths": ["src/core.py"],
        "cross_platform_paths": [],
        "max_incremental_files": 12,
        "rules": [{"paths": ["src/a.py"], "tests": ["sec1"], "features": ["features/a.md"]}],
        "incremental_cmd": "bash scripts/selfcheck.sh --only {tests}",
    }))
    sh("git", "add", "-A", cwd=r)
    sh(*GIT, "commit", "-qm", "init", cwd=r)
    sh("git", "push", "-q", "origin", "HEAD:main", cwd=r)
    sh("git", "fetch", "-q", cwd=r)
    return r


def wt_new(r, name):
    wt = os.path.join(r, "_tmp", "wt-" + name)
    sh("git", "worktree", "add", "-q", "-b", "factory/" + name, wt, "origin/main", cwd=r)
    return wt


def commit(wt, name, rel, text):
    write(wt, rel, text)
    sh("git", "add", "-A", cwd=wt)
    sh(*GIT, "commit", "-qm", name, cwd=wt)


def author_brief(r, thing):
    write(r, "_tmp/factory/{}/brief.md".format(thing),
          "角色：作者\n资源：cpu=0.5 mem=1\n时限：30 分钟\n# 任务：{}\n## 判据\n- A1 [测试] 跑一下 → 过\n".format(thing))


def clear_queue(r):
    shutil.rmtree(os.path.join(r, ".factory", "queue"), ignore_errors=True)


def plan_for(r, wt, thing, st, do_clear=True):
    if do_clear:
        clear_queue(r)
    return pump.plan_checks(r, st, thing, thing, {"out": ""}, wt)


def accept_brief(r, thing):
    return read(r, ".factory/queue/{}-验收/brief.md".format(thing))


def test_focus():
    r = repo("focus")
    wt = wt_new(r, "f1")
    commit(wt, "f1", "src/a.py", "def a(): return 2\n")
    write(wt, "_tmp/evidence/impact.json", json.dumps({"most_likely_to_break": ["下单金额算错"], "extra_features": ["features/x.md"]}))
    author_brief(r, "f1")
    old = os.environ.pop("FAC_INCR_ACCEPT", None)
    st = {"author_engine": {"f1": "zcode"}, "rounds": {}, "checks": {}}
    plan = plan_for(r, wt, "f1", st)
    b = accept_brief(r, "f1")
    chk(plan.get("accept_mode") == "incremental", "非核心小改动首轮应是增量验收，实际 {}".format(plan.get("accept_mode")))
    chk("## 增量验收范围（仅单件首轮，合批/发版仍跑全量走查）" in b, "首轮验收任务书缺「增量验收范围（仅单件首轮，合批/发版仍跑全量走查）」")
    chk("features/a.md" in b and "features/x.md" in b, "未列出规则命中 ∪ 作者 extra_features：{}".format(b[:400]))
    chk("most_likely_to_break" in b and "下单金额算错" in b, "未列出作者 impact.json 的 most_likely_to_break 高风险点")
    chk("相邻回归路径" in b and "（1 条）" in b, "未给出 1 条相邻回归路径提示")
    chk("其余无关地图行本轮单件跳过，合批/发版全量走查兜底" in b, "未标明其余无关地图行本轮跳过")
    # 负向：FAC_INCR_ACCEPT=off 一键退回原全量验收文案（不含增量段、也不加全量原因段）
    os.environ["FAC_INCR_ACCEPT"] = "off"
    plan = plan_for(r, wt, "f1", {"author_engine": {"f1": "zcode"}, "rounds": {}, "checks": {}})
    b = accept_brief(r, "f1")
    chk(plan.get("accept_mode") == "full", "FAC_INCR_ACCEPT=off 应回全量，实际 {}".format(plan.get("accept_mode")))
    chk("增量验收范围" not in b and "全量验收原因" in b and "FAC_INCR_ACCEPT=off" in b and "## 功能地图碰到的行" in b, "opts off 应退回原全量验收文案并写明原因")
    if old is None:
        os.environ.pop("FAC_INCR_ACCEPT", None)
    else:
        os.environ["FAC_INCR_ACCEPT"] = old
    # 负向：核心改动必须退回全量并写明原因
    commit(wt, "core", "src/core.py", "x = 2\n")
    plan = plan_for(r, wt, "f1", {"author_engine": {"f1": "zcode"}, "rounds": {}, "checks": {}})
    b = accept_brief(r, "f1")
    chk(plan.get("accept_mode") == "full", "核心改动应为全量，实际 {}".format(plan.get("accept_mode")))
    chk("增量验收范围" not in b and "全量验收原因" in b and "核心公共文件" in b and "防局部修补漏回归" in b,
        "核心改动应自动放大成完整单件全量验收并写明原因")


def test_rounds():
    r = repo("rounds")
    wt = wt_new(r, "r2")
    commit(wt, "r2", "src/a.py", "def a(): return 2\n")
    author_brief(r, "r2")
    old = {"steps": {
        "审查": {"status": "FAIL", "why": "审查问题：空输入崩了"},
        "验收": {"status": "FAIL", "findings": [{"severity": "阻断", "where": "src/a.py:1", "what": "下单金额算错", "expect": "改对金额"}]},
    }}
    st = {"author_engine": {"r2": "zcode"}, "rounds": {"r2": 1}, "checks": {"r2": old}}
    plan = plan_for(r, wt, "r2", st)
    b = accept_brief(r, "r2")
    chk(plan.get("accept_mode") == "incremental" and plan.get("accept_round") == 2, "第 2 轮返工应是增量聚焦")
    chk("上一轮失败/阻断项" in b and "下单金额算错" in b and "审查问题：空输入崩了" in b, "第 2 轮未列出上一轮失败/阻断项")
    chk("本轮新改动影响面" in b and "features/a.md" in b and "相邻回归路径" in b, "第 2 轮未列出本轮新改动影响面")
    chk("全量验收原因" not in b, "第 2 轮不应提前扩回全量")
    # 第 3 轮自动扩大为完整单件全量验收并标出原因
    st3 = {"author_engine": {"r2": "zcode"}, "rounds": {"r2": 2}, "checks": {}}
    plan = plan_for(r, wt, "r2", st3)
    b = accept_brief(r, "r2")
    chk(plan.get("accept_mode") == "full" and plan.get("accept_round") == 3, "第 3 轮应自动扩大为全量")
    chk("增量验收范围" not in b and "全量验收原因" in b and "第 3 轮" in b and "防局部修补漏回归" in b,
        "第 3 轮全量验收未明确写出原因")


def test_metrics():
    r = repo("metrics")
    wt = wt_new(r, "m1")
    commit(wt, "m1", "src/a.py", "def a(): return 2\n")
    author_brief(r, "m1")
    st = {"author_engine": {"m1": "zcode"}, "rounds": {}, "checks": {}}
    plan = plan_for(r, wt, "m1", st)
    chk(plan.get("accept_mode") == "incremental", "验收遥测场景应先走增量")
    sha = sh("git", "rev-parse", "HEAD", cwd=wt).strip()
    job = "m1-验收"
    outd = os.path.join(r, "_tmp", "factory", job, "out-engb")
    os.makedirs(outd, exist_ok=True)
    write(outd, "result.json", json.dumps({"v": 1, "job": job, "step": "accept", "round": "", "commit": sha, "status": "PASS",
                                           "items": [], "findings": [], "why": "逐条核过", "source": "factory", "valid": True}))
    write(outd, "rc", "0\n")
    write(r, "_tmp/factory/{}/brief.run.md".format(job), "角色：验收\n# 验收\n")
    st["inflight"] = {job: {"pid": 0, "engine": "engb", "role": "验收", "started": time.time() - 3,
                            "worktree": os.path.join(r, "_tmp", "wt-acc-m1-验收"), "recovered": False}}
    plan["steps"]["审查"].update({"status": "PASS", "out": "_tmp/x"})
    try:
        pump.finalize_one(r, st, job, {}, step_mode=True)
    except pump.Wake:
        pass   # 收束后的叫醒（可以合了）是 --step 的预期出口
    rows = [x for x in impact.read_metrics(r) if x.get("kind") == "accept"]
    chk(len(rows) == 1, "验收收尾应向 metrics-incremental.jsonl 追加 1 条 kind=accept，实际 {} 条".format(len(rows)))
    row = rows[0]
    chk(row.get("job") == job and row.get("sha") == sha, "accept 记录的 job/sha 不对：{}".format(row))
    chk(row.get("mode") == "incremental" and row.get("round") == 1 and row.get("result") == "PASS", "accept 记录的 mode/round/result 不对：{}".format(row))
    chk(isinstance(row.get("wall_s"), (int, float)) and row.get("wall_s", 0) >= 2, "accept 记录缺 wall_s 或耗时不对：{}".format(row))


def test_review():
    r = repo("review")
    wt = wt_new(r, "v1")
    commit(wt, "v1", "src/a.py", "def a(): return 2\n")
    author_brief(r, "v1")
    sha = sh("git", "rev-parse", "HEAD", cwd=wt).strip()

    def reviews(n):
        lines = []
        for i in range(n):
            lines.append("factory-v1\t2026-12-18T00:0{}:00Z\tv1-审查\tNO\tx\t{}\tr{}-tok".format(i, i + 1, sha))
        write(r, "_tmp/factory/reviews.tsv", "\n".join(lines) + "\n")

    # 已审满 2 轮：返工交活后审查标 SKIP、不入队；独立验收 PASS 后自动收束为可以合了
    reviews(2)
    st = {"author_engine": {"v1": "zcode"}, "rounds": {"v1": 1}, "checks": {}}
    plan = plan_for(r, wt, "v1", st)
    x = plan["steps"]["审查"]
    chk(x.get("status") == "SKIP" and x.get("why") == "已审满上限，由独立验收复验上一轮阻断项",
        "审满 2 轮后审查应 SKIP 并写原因，实际 {}".format(x))
    chk(not os.path.exists(os.path.join(r, ".factory", "queue", "v1-审查", "brief.md")), "审查标 SKIP 后仍被塞进队列")
    chk(os.path.exists(os.path.join(r, ".factory", "queue", "v1-验收", "brief.md")), "独立验收应照常入队")
    plan["steps"]["验收"].update({"status": "PASS", "out": "_tmp/factory/v1-验收/out-engb", "evidence": "_tmp/evidence"})
    try:
        pump.conclude(r, st, "v1", True)
    except pump.Wake:
        pass
    chk("v1" in read(r, ".factory/queue/ready.tsv") and "可以合了" in read(r, ".factory/pump/events.jsonl"),
        "独立验收通过后没有自动收束成可以合了")
    # 负向：只审了 1 轮不应 SKIP，审查照常入队
    reviews(1)
    st1 = {"author_engine": {"v1": "zcode"}, "rounds": {}, "checks": {}}
    plan = plan_for(r, wt, "v1", st1)
    chk(plan["steps"]["审查"].get("status") == "" and os.path.exists(os.path.join(r, ".factory", "queue", "v1-审查", "brief.md")),
        "未审满上限时审查不应被 SKIP")
    # 负向：FAC_EXTRA_REVIEW 设了照旧放行审查（不被 SKIP）
    reviews(2)
    os.environ["FAC_EXTRA_REVIEW"] = "再审一轮"
    try:
        plan = plan_for(r, wt, "v1", {"author_engine": {"v1": "zcode"}, "rounds": {}, "checks": {}})
    finally:
        os.environ.pop("FAC_EXTRA_REVIEW", None)
    chk(plan["steps"]["审查"].get("status") == "" and os.path.exists(os.path.join(r, ".factory", "queue", "v1-审查", "brief.md")),
        "FAC_EXTRA_REVIEW 设了应照旧排审查")
    # 负向：主控手写 review.md 优先尊重，即使审满 2 轮也不 SKIP
    reviews(2)
    clear_queue(r)
    write(r, ".factory/queue/v1/review.md", "角色：审查\n资源：cpu=0.5 mem=1\n# 主控手写审查 RVMARK\n")
    plan = plan_for(r, wt, "v1", {"author_engine": {"v1": "zcode"}, "rounds": {}, "checks": {}}, do_clear=False)
    rb = read(r, ".factory/queue/v1-审查/brief.md")
    chk(plan["steps"]["审查"].get("status") == "" and plan["steps"]["审查"].get("source") == "主控写好的" and "RVMARK" in rb,
        "主控手写的 review.md 没有被优先尊重：{} {}".format(plan["steps"]["审查"], rb[:160]))


def test_summary():
    r = repo("summary")
    wt = wt_new(r, "s1")
    names = ["f%02d.txt" % i for i in range(65)]   # 改动文件超过 60 个也要完整列出
    for f in names:
        write(wt, f, f)
    sh("git", "add", "-A", cwd=wt)
    sh(*GIT, "commit", "-qm", "many", cwd=wt)
    write(r, "_tmp/factory/s1/brief.md",
          "角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：s1\n## 判据\n"
          "- A1 [测试] 跑一下 → 过\n- 判据补充：原样保留的一整行\n## 其余\n不相关正文\n")
    out = os.path.join(r, "_tmp", "factory", "s1", "out-enga")
    secret = "ghp_" + "A" * 36
    write(out, "result.json", json.dumps({"v": 1, "job": "s1", "step": "build", "round": "", "commit": "x", "status": "PASS",
                                          "items": [{"id": "A1", "status": "PASS", "got": "跑通"}],
                                          "findings": [], "why": "摘要原因MARK " + secret, "notes": "备注MARK", "source": "form", "valid": True},
                                         ensure_ascii=False))
    write(out, "stdout.txt", "作者报告正文\n尾部MARK\n")
    st = {"author_engine": {"s1": "zcode"}, "rounds": {}, "checks": {}}
    pump.plan_checks(r, st, "s1", "s1", {"out": out}, wt)
    for step in ("审查", "验收"):
        b = read(r, ".factory/queue/s1-{}/brief.md".format(step))
        chk("## 作者交付摘要（自动摘录，供远程沙箱直读）" in b, "{}任务书缺作者交付摘要小节".format(step))
        chk("判定：PASS" in b and "摘要原因MARK" in b and "备注MARK" in b and "A1 PASS" in b,
            "{}任务书摘要没带 result.json 的判定/摘要：{}".format(step, b[:600]))
        chk(secret not in b and "[已脱敏]" in b, "{}任务书摘要泄漏密钥或没脱敏".format(step))
        chk("作者报告在 {}。".format(out) in b, "{}任务书丢了作者报告在 <out> 提示".format(step))
        chk("A1 [测试] 跑一下 → 过" in b and "- 判据补充：原样保留的一整行" in b and "不相关正文" not in b,
            "{}任务书没有原样完整内嵌作者 ## 判据 节".format(step))
        chk(all("- " + n in b for n in names), "{}任务书改动文件清单不完整（65 个文件有漏）".format(step))
    # 没有 result.json：退到 stdout.txt 尾部去敏紧凑摘录，上限 1200 字符
    clear_queue(r)
    write(r, "_tmp/factory/s2/brief.md", "角色：作者\n资源：cpu=0.5 mem=1\n# 任务：s2\n## 判据\n- A1 [测试] 跑一下 → 过\n")
    out2 = os.path.join(r, "_tmp", "factory", "s2", "out-enga")
    write(out2, "stdout.txt", "开头\n" + "很长" * 1600 + " TAILMARK " + secret + "\n")
    pump.plan_checks(r, {"author_engine": {"s2": "zcode"}, "rounds": {}, "checks": {}}, "s2", "s2", {"out": out2}, wt)
    b2 = read(r, ".factory/queue/s2-审查/brief.md")
    marker = "## 作者交付摘要（自动摘录，供远程沙箱直读）\n"
    chk(marker in b2 and "TAILMARK" in b2 and secret not in b2 and "[已脱敏]" in b2,
        "没有 result.json 时没从 stdout.txt 尾部摘录并脱敏")
    seg = b2.split(marker, 1)[1].split("\n## ", 1)[0].strip("\n")
    chk(len(seg) <= 1200, "作者交付摘要超过 1200 字符：{}".format(len(seg)))


def test_criteria_heading():
    r = repo("crithead")
    wt = wt_new(r, "ch1")
    commit(wt, "ch1", "src/a.py", "def a(): return 2\n")
    brief = ("角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：ch1\n"
             "## 判据（逐条编号；验法：测试/人看）\n"
             "- A1 [测试] 跑一下 → 过\n"
             "补充说明：判据原文补充行 MARKCRIT 原样保留\n"
             "## 其余\n不相关正文\n")
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}
    for step in ("审查", "验收"):
        b = pump.gen_brief(r, "ch1", step, brief, ["src/a.py"], wt, "", False, accept=acc)
        chk("- A1 [测试] 跑一下 → 过" in b and "补充说明：判据原文补充行 MARKCRIT 原样保留" in b,
            "{}任务书丢了模板标题 ## 判据（逐条编号；验法：测试/人看）下的判据或补充说明行".format(step))
        chk("不相关正文" not in b, "{}任务书把判据节之后的无关正文也带进去了".format(step))


def test_tmo():
    r = repo("tmo")
    wt = wt_new(r, "m1")
    commit(wt, "m1", "src/a.py", "def a(): return 2\n")
    brief = "角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：tmo\n## 判据\n- A1 [测试] 跑一下 → 过\n"
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}

    def header(step, text=brief):
        b = pump.gen_brief(r, "tmo", step, text, ["src/a.py"], wt, "", False, accept=acc)
        for line in b.splitlines():
            if line.startswith("时限："):
                return line
        return ""

    def clean():
        p = os.path.join(r, ".factory", "config")
        if os.path.exists(p):
            os.remove(p)
        os.environ.pop("FAC_ACCEPT_MIN_TMO", None)

    clean()
    old = os.environ.pop("FAC_ACCEPT_MIN_TMO", None)
    try:
        chk(header("验收") == "时限：45 分钟", "25 分钟作者任务书生成的验收任务书应自动抬到 45 分钟，实际 {}".format(header("验收")))
        chk(header("审查") == "时限：25 分钟", "审查任务书应保持原规则照抄作者时限，实际 {}".format(header("审查")))
        os.environ["FAC_ACCEPT_MIN_TMO"] = "60"
        chk(header("验收") == "时限：60 分钟", "FAC_ACCEPT_MIN_TMO=60 应覆盖默认保底，实际 {}".format(header("验收")))
        os.environ.pop("FAC_ACCEPT_MIN_TMO", None)
        write(r, ".factory/config", "FAC_ACCEPT_MIN_TMO=50\n")
        chk(header("验收") == "时限：50 分钟", "项目 .factory/config 的 FAC_ACCEPT_MIN_TMO=50 应生效，实际 {}".format(header("验收")))
        clean()
        long_brief = brief.replace("时限：25 分钟", "时限：90 分钟")
        chk(header("验收", long_brief) == "时限：90 分钟", "作者时限更长时应取作者 90 分钟，实际 {}".format(header("验收", long_brief)))
        os.environ["FAC_ACCEPT_MIN_TMO"] = "200"
        chk(header("验收") == "时限：180 分钟", "FAC_ACCEPT_MIN_TMO=200 应遵守全局 180 分钟上限，实际 {}".format(header("验收")))
    finally:
        clean()
        if old is not None:
            os.environ["FAC_ACCEPT_MIN_TMO"] = old


def test_decouple():
    sys.path.insert(0, os.path.join(H, "scripts"))
    import places
    import placing
    r = repo("decouple")
    wt = wt_new(r, "d1")
    commit(wt, "d1", "src/a.py", "def a(): return 2\n")
    for k in ("FAC_INCR_CI", "FAC_INCR_ACCEPT", "FAC_ACCEPT_MIN_TMO"):
        os.environ.pop(k, None)
    cfg = os.path.join(r, ".factory", "config")
    if os.path.exists(cfg):
        os.remove(cfg)

    def clean():
        for k in ("FAC_INCR_CI", "FAC_INCR_ACCEPT"):
            os.environ.pop(k, None)
        if os.path.exists(cfg):
            os.remove(cfg)

    try:
        chk(pump.accept_focus(r, wt, 1).get("mode") == "incremental", "基线小改动应走增量验收")
        os.environ["FAC_INCR_CI"] = "off"
        chk(pump.accept_focus(r, wt, 1).get("mode") == "incremental", "FAC_INCR_CI=off 不应连带关掉单件增量验收")
        chk("FAC_INCR_CI=off" in (impact.compute_plan(r, wt).get("reason") or ""), "FAC_INCR_CI=off 应让 CI 退回全量")
        os.environ.pop("FAC_INCR_CI", None)
        os.environ["FAC_INCR_ACCEPT"] = "off"
        chk(impact.compute_plan(r, wt).get("mode") == "incremental", "FAC_INCR_ACCEPT=off 不应关掉增量 CI")
        af = pump.accept_focus(r, wt, 1)
        chk(af.get("mode") == "full" and "FAC_INCR_ACCEPT=off" in (af.get("reason") or ""), "FAC_INCR_ACCEPT=off 应让单件验收退回全量")
        clean()
        write(r, ".factory/config", "FAC_INCR_CI=off\nFAC_INCR_ACCEPT=auto\nFAC_ACCEPT_MIN_TMO=55\nFAC_TEST_ACCOUNT=demo\n")
        chk("FAC_INCR_CI=off" in (impact.compute_plan(r, wt).get("reason") or ""), "项目 config 的 FAC_INCR_CI=off 应让 CI 全量")
        chk(pump.accept_focus(r, wt, 1).get("mode") == "incremental", "项目 config 的 FAC_INCR_CI=off 不应关掉单件增量验收")
        chk(pump.accept_min_tmo(r) == 55, "项目 config 的 FAC_ACCEPT_MIN_TMO=55 应生效")
        got = placing.read_project_config(r)
        for k in ("FAC_INCR_CI", "FAC_INCR_ACCEPT", "FAC_ACCEPT_MIN_TMO", "FAC_TEST_ACCOUNT"):
            chk(places.project_key(k) and places.key_class(k) == "project" and k in got,
                "{} 应登记进 PROJECT_KEYS 并从项目 .factory/config 读出".format(k))
        write(r, ".factory/config", "FAC_INCR_CI=auto\nFAC_INCR_ACCEPT=off\n")
        chk(impact.compute_plan(r, wt).get("mode") == "incremental", "项目 config 的 FAC_INCR_ACCEPT=off 不应关掉增量 CI")
        af2 = pump.accept_focus(r, wt, 1)
        chk(af2.get("mode") == "full" and "FAC_INCR_ACCEPT=off" in (af2.get("reason") or ""), "项目 config 的 FAC_INCR_ACCEPT=off 应让单件验收全量")
    finally:
        clean()


def ci_fixture(name, thing, list_line, jobs_line):
    r = repo(name)
    wt = wt_new(r, thing)
    write(wt, ".github/workflows/check.yml", "name: check\non:\n  push:\n    branches: [main, \"ci/**\"]\njobs:\n  check:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n")
    sh("git", "add", "-A", cwd=wt)
    sh(*GIT, "commit", "-qm", "加工作流", cwd=wt)
    write(r, ".factory/config", "FAC_FORGE=github\nFAC_UI=no\nFAC_CI_PREFIX=ci/\n")
    gh = os.path.join(os.path.dirname(r), "gh")
    os.makedirs(gh, exist_ok=True)
    write(gh, "list.txt", list_line)
    write(gh, "jobs.txt", jobs_line)
    write(gh, "gh", "#!/usr/bin/env bash\n"
          "d=\"$FAKE_CI_DIR\"; echo \"$*\" >> \"$d/gh.log\"\n"
          "case \"$*\" in\n"
          "  \"run list --branch \"*) cat \"$d/list.txt\" ;;\n"
          "  \"run view \"*\"--json jobs\"*) cat \"$d/jobs.txt\" ;;\n"
          "  \"run view \"*\"--log-failed\") printf '##[error] assertion failed\\ncheck 末尾 FAIL\\n' ;;\n"
          "  \"run rerun \"*) echo rerun >> \"$d/rerun.log\"; echo ok ;;\n"
          "  \"run cancel \"*) echo cancel >> \"$d/cancel.log\"; echo ok ;;\n"
          "  \"workflow run \"*) echo ok ;;\n"
          "  *) echo 0 ;;\n"
          "esac\n")
    os.chmod(os.path.join(gh, "gh"), 0o755)
    return r, wt, gh


def ci_env(gh):
    old = {k: os.environ.get(k) for k in ("PATH", "FAKE_CI_DIR", "FAC_INCR_CI", "FAC_CI_POLL_S", "FAC_CI_WAIT_S", "FAC_CI_TRIGGER_S")}
    os.environ.update({"PATH": gh + os.pathsep + os.environ.get("PATH", ""), "FAKE_CI_DIR": gh, "FAC_INCR_CI": "off",
                       "FAC_CI_POLL_S": "0.05", "FAC_CI_WAIT_S": "2", "FAC_CI_TRIGGER_S": "0.2"})
    return old


def ci_restore(old):
    for k, v in old.items():
        if v is None:
            os.environ.pop(k, None)
        else:
            os.environ[k] = v


def test_ci_log():
    r, wt, gh = ci_fixture("cilog", "cilj", "101 completed failure\n", "check failure ran\n")
    old = ci_env(gh)
    try:
        rc = pump.ci_main(r, "cilj")
    finally:
        ci_restore(old)
    res = json.load(open(os.path.join(r, "_tmp", "factory", "cilj-ci", "out-ci", "result.json"), encoding="utf-8"))
    chk(rc == 0 and res.get("status") == "FAIL", "CI 一直红应写 FAIL 结果：{} {}".format(rc, res.get("status")))
    logp = os.path.join(r, "_tmp", "factory", "cilj-ci", "out-ci", "ci.log")
    chk(os.path.isfile(logp) and os.path.getsize(logp) > 0, "CI FAIL 应落盘非空 out-ci/ci.log")
    log = read(r, "_tmp/factory/cilj-ci/out-ci/ci.log")
    chk("check" in log and "failure" in log and "assertion failed" in log, "ci.log 应含失败作业名、退出状态与末尾日志：{}".format(log[-300:]))
    raw = read(r, "_tmp/factory/cilj-ci/out-ci/result.json")
    chk("ci.log" in raw and str(res.get("log") or "").endswith("ci.log"), "result.json 应附 ci.log 路径：{}".format(raw[:400]))
    chk("ci.log" in str(res.get("why") or "") or "ci.log" in str(res.get("notes") or ""), "result.json 的 why/notes 应附 ci.log 路径")
    ghl = read(os.path.join(os.path.dirname(r), "gh"), "gh.log")
    chk("run view 101 --log-failed" in ghl, "应调用 gh run view <run_id> --log-failed：{}".format(ghl))
    branches = sh("git", "--git-dir", os.path.join(T, "ac-cilog", "o.git"), "branch", "--list", "ci/*").strip()
    chk(branches == "", "CI 失败后临时检查分支应清理干净：{}".format(branches))


def test_ci_cancel():
    r, wt, gh = ci_fixture("cicancel", "cicj", "101 in_progress \n", "check failure ran\n")
    write(r, ".factory/pump/state.json", json.dumps({"checks": {"cicj": {"planned": 1, "steps": {"审查": {"status": "FAIL", "block": False},
                                                                                  "CI": {"job": "cicj-ci", "status": ""}}}}}))
    old = ci_env(gh)
    try:
        rc = pump.ci_main(r, "cicj")
    finally:
        ci_restore(old)
    res = json.load(open(os.path.join(r, "_tmp", "factory", "cicj-ci", "out-ci", "result.json"), encoding="utf-8"))
    chk(rc == 0 and res.get("status") == "SKIP", "审查已判 FAIL 时 CI 应早停 SKIP：{} {}".format(rc, res.get("status")))
    ghl = read(os.path.join(os.path.dirname(r), "gh"), "gh.log")
    chk("run cancel 101" in ghl, "CI 早停跳过应同步调 gh run cancel <run_id>：{}".format(ghl))
    chk("run rerun" not in ghl, "早停不应重跑：{}".format(ghl))


def test_envfail_guard():
    r = repo("envfail")
    wt = wt_new(r, "g1")
    commit(wt, "g1", "src/a.py", "def a(): return 2\n")
    author_brief(r, "g1")
    write(r, ".factory/config", "FAC_UI=no\n")
    brief_text = read(r, "_tmp/factory/g1/brief.md")
    write(r, "_tmp/factory/g1/out-zcode/rc", "0\n")
    write(r, "_tmp/factory/g1/out-zcode/stdout.txt", "报告\n结论：YES\n")
    write(r, "_tmp/factory/g1/out-zcode/envfail", "拉回失败：拉回或清理没成（驱动退出 3），远程工作目录保留\n")
    st = pump.load_state(r)
    st.setdefault("author_engine", {})["g1"] = "zcode"
    st.setdefault("rounds", {})["g1"] = 0
    st.setdefault("checks", {})["g1"] = {"steps": {}, "author_job": "g1"}
    st.setdefault("inflight", {})["g1"] = {"pid": 0, "engine": "zcode", "role": "作者", "started": time.time() - 3,
                                                   "worktree": wt, "recovered": False, "brief_hash": pump.brief_hash(brief_text)}
    try:
        pump.finalize_one(r, st, "g1", {}, step_mode=True)
    except pump.Wake:
        pass
    chk(not os.path.exists(os.path.join(r, ".factory", "queue", "g1-审查", "brief.md")), "作者输出有 envfail 时不得自动排审查")
    chk(not os.path.exists(os.path.join(r, ".factory", "queue", "g1-验收", "brief.md")), "作者输出有 envfail 时不得自动排验收")
    chk(not st.get("checks", {}).get("g1"), "作者输出有 envfail 时不得留存/新建检查表")
    chk(os.path.isfile(os.path.join(r, ".factory", "queue", "g1", "brief.md")), "作者任务书应放回队列待恢复")
    ev = read(r, ".factory/pump/events.jsonl")
    chk("拉回失败" in ev and "拉回或清理没成" in ev, "事件应记明拉回失败原因：{}".format(ev[-400:]))


def test_ci_local_log():
    r = repo("cilocal")
    wt = wt_new(r, "lci")
    write(wt, "scripts/selfcheck.sh", "#!/bin/sh\necho boom; exit 1\n")
    commit(wt, "lci", "src/a.py", "def a(): return 2\n")
    old = os.environ.pop("FAC_INCR_CI", None)
    try:
        rc = pump.ci_main(r, "lci")
    finally:
        if old is not None:
            os.environ["FAC_INCR_CI"] = old
    out = os.path.join(r, "_tmp", "factory", "lci-ci", "out-ci")
    res = json.load(open(os.path.join(out, "result.json"), encoding="utf-8"))
    chk(rc == 0 and res.get("status") == "FAIL" and str(res.get("why") or "").startswith("增量 CI 没过："), "本地增量 CI 失败结果不对：{} {}".format(rc, res))
    chk(not os.path.exists(os.path.join(out, "ci.log")), "本地增量 CI 失败不得落空 ci.log")
    chk("ci.log" not in str(res.get("why") or "") and "ci.log" not in str(res.get("notes") or ""), "本地增量 CI 的 why/notes 不得指向 ci.log：{}".format(res.get("why")))
    chk(os.path.isfile(os.path.join(out, "check.log")) and os.path.getsize(os.path.join(out, "check.log")) > 0, "本地增量 CI 失败应有 check.log")
    r2 = repo("cifaccheck")
    wt2 = wt_new(r2, "lfc")
    commit(wt2, "lfc", "src/a.py", "def a(): return 2\n")
    write(r2, ".factory/config", "FAC_INCR_CI=off\nFAC_CHECK=echo boom; false\nFAC_UI=no\n")
    rc2 = pump.ci_main(r2, "lfc")
    out2 = os.path.join(r2, "_tmp", "factory", "lfc-ci", "out-ci")
    res2 = json.load(open(os.path.join(out2, "result.json"), encoding="utf-8"))
    chk(rc2 == 0 and res2.get("status") == "FAIL" and res2.get("why") == "FAC_CHECK 退出 1", "FAC_CHECK 失败应保持原 why 格式：{} {}".format(rc2, res2.get("why")))
    chk(not os.path.exists(os.path.join(out2, "ci.log")), "FAC_CHECK 失败不得落空 ci.log")
    chk("ci.log" not in str(res2.get("why") or "") and "ci.log" not in str(res2.get("notes") or ""), "FAC_CHECK 的 why/notes 不得指向 ci.log：{}".format(res2.get("why")))
    chk(os.path.isfile(os.path.join(out2, "check.log")) and os.path.getsize(os.path.join(out2, "check.log")) > 0, "FAC_CHECK 失败应有 check.log")


def test_ci_cleanup():
    r = repo("ciclean")
    wt = wt_new(r, "cln")
    sha8 = sh("git", "-C", wt, "rev-parse", "--short=8", "HEAD").strip()
    siblings = ["ci/foo-" + sha8, "ci/foo-1-" + sha8, "ci/foo-deadbeef"]
    for b in siblings:
        sh("git", "-C", wt, "push", "-q", "origin", "HEAD:refs/heads/" + b)
    err = pump.ci_cleanup_remote(wt, "ci/", "foo", "ci/foo-" + sha8, pushed=True)
    chk(err == "", "清理临时分支不应报错：{}".format(err))
    left = set(sh("git", "--git-dir", os.path.join(T, "ac-ciclean", "o.git"), "branch", "--format=%(refname:short)", "--list", "ci/*").splitlines())
    chk("ci/foo-1-" + sha8 in left, "清理 foo 不得误删兄弟活分支 ci/foo-1-<sha>：{}".format(sorted(left)))
    chk("ci/foo-" + sha8 not in left and "ci/foo-deadbeef" not in left, "本次分支与 8 位提交号残留应删除：{}".format(sorted(left)))


def test_ci_timeout_cancel():
    r, wt, gh = ci_fixture("citmo", "citm", "101 in_progress \n", "check failure ran\n")
    old = ci_env(gh)
    os.environ["FAC_CI_WAIT_S"] = "0.25"
    try:
        rc = pump.ci_main(r, "citm")
    finally:
        ci_restore(old)
    res = json.load(open(os.path.join(r, "_tmp", "factory", "citm-ci", "out-ci", "result.json"), encoding="utf-8"))
    chk(rc == 3 and res.get("status") == "ENV" and "等了" in str(res.get("why") or ""), "CI 等待超时应收 ENV：{} {}".format(rc, res.get("why")))
    ghl = read(os.path.join(os.path.dirname(r), "gh"), "gh.log")
    chk("run cancel 101" in ghl, "CI 超时收 ENV 应先同步调用 gh run cancel <rid>：{}".format(ghl))
    branches = sh("git", "--git-dir", os.path.join(T, "ac-citmo", "o.git"), "branch", "--list", "ci/*").strip()
    chk(branches == "", "CI 超时收尾后临时检查分支应清理干净：{}".format(branches))


{"focus": test_focus, "rounds": test_rounds, "metrics": test_metrics, "review": test_review, "summary": test_summary, "crithead": test_criteria_heading, "tmo": test_tmo, "decouple": test_decouple, "ci_log": test_ci_log, "ci_cancel": test_ci_cancel, "envfail": test_envfail_guard, "ci_local_log": test_ci_local_log, "ci_cleanup": test_ci_cleanup, "ci_timeout_cancel": test_ci_timeout_cancel}[MODE]()
print("ok " + MODE)
PY
ac_run() { python3 "$T/aclib/run.py" "$H" "$T" "$1" > "$T/ac-$1.out" 2>&1; local r=$?; [ $r = 0 ] || { echo "-- ac $1 --"; cat "$T/ac-$1.out"; }; return $r; }
ac_run focus; a=$?
ac_run rounds; b=$?
ac_run metrics; c=$?
ac_run review; d=$?
ac_run summary; e=$?
ac_run crithead; e2=$?
ac_run tmo; f=$?
ac_run decouple; g=$?
ac_run ci_log; h=$?
ac_run ci_cancel; i=$?
ac_run envfail; j=$?
ac_run ci_local_log; j2=$?
ac_run ci_cleanup; j3=$?
ac_run ci_timeout_cancel; j4=$?
ok "增量验收首轮聚焦（FAC_INCR_ACCEPT=auto 的非核心小改动）：列出「增量验收范围（仅单件首轮，合批/发版仍跑全量走查）」、规则∪作者 extra_features 命中条目、most_likely_to_break 高风险点、1 条相邻回归路径，并标明其余无关地图行本轮跳过；负向：FAC_INCR_ACCEPT=off 回到原全量验收文案、核心改动退回完整全量并写明原因" $a
ok "返工验收分级：第 2 轮聚焦「上一轮失败/阻断项 ∪ 本轮新改动影响面」，第 3 轮自动扩回完整单件全量验收并明确标出原因" $b
ok "单件验收收尾写入 _tmp/factory/metrics-incremental.jsonl：kind=accept、job、sha、mode、round、wall_s、result 齐全" $c
ok "审满 2 轮后返工交活：plan_checks 将审查标 SKIP（已审满上限，由独立验收复验上一轮阻断项）不入队卡死，独立验收通过自动收束为可以合了；负向：未满 1 轮、FAC_EXTRA_REVIEW 设置、主控手写 review.md 均照常排审查且手写优先" $d
ok "审查/验收任务书内嵌作者交付摘要（优先 result.json 判定/摘要，其次 stdout.txt 尾部去敏摘录≤1200 字符、走 safe_text 不含密钥），保留作者报告在 <out>，作者 ## 判据 与全部改动文件（65 个）完整内嵌" $e
ok "模板标题 ## 判据（逐条编号；验法：测试/人看）及补充说明行完整进入 gen_brief 生成的审查/验收任务书，不带判据节之后的无关正文" $e2
ok "自动生成的验收任务书时限保底 ≥45 分钟（作者 25 分钟→45、审查照旧 25；FAC_ACCEPT_MIN_TMO 环境变量 60 与项目 .factory/config 50 都能覆盖，作者 90→90，上限 180）" $f
ok "FAC_INCR_CI 与 FAC_INCR_ACCEPT 解耦：FAC_INCR_CI=off 只让 CI 全量、单件验收照走增量，FAC_INCR_ACCEPT=off 只让验收全量、CI 照走增量；项目 .factory/config 写 FAC_INCR_CI/FAC_INCR_ACCEPT/FAC_ACCEPT_MIN_TMO/FAC_TEST_ACCOUNT 都生效且登记在 PROJECT_KEYS" $g
ok "CI FAIL 留证：out-ci/ci.log 落盘非空含失败作业名、退出状态和末尾日志，result.json 与 why/notes 附 ci.log 路径，临时检查分支清理干净" $h
ok "CI 早停释放槽位：审查先判 FAIL 早停 SKIP 时同步调用 gh run cancel <run_id>，不重跑" $i
ok "作者 envfail 拉回失败护栏：不派下游审查/验收，任务书放回队列并记明拉回失败原因待恢复" $j
ok "本地增量 CI / FAC_CHECK 失败不写空 ci.log、why/notes 不指向它，只留 check.log" $j2
ok "CI 临时分支清理：foo 只删本次分支与 8 位提交号残留，不误删兄弟活 ci/foo-1-<sha> 分支" $j3
ok "CI 等待超时收 ENV：先同步尽力 gh run cancel <rid> 再删临时分支收尾" $j4
