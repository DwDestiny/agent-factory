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
import re
import shutil
import subprocess
import sys
import time

H, T, MODE = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import impact
import pump
import session_reuse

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
    secret = "ghp_" + "A" * 36
    write(r, "_tmp/factory/s1/brief.md",
          "角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：s1\n## 起因\n起因MARK " + secret + "\n## 要做\n要做MARK\n## 判据\n"
          "- A1 [测试] 跑一下 → 过\n- 判据补充：原样保留的一整行\n## 其余\n不相关正文\n")
    out = os.path.join(r, "_tmp", "factory", "s1", "out-enga")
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
        chk("## 作者任务摘要（自动摘录，供远程沙箱直读）" in b, "{}任务书缺作者任务摘要小节".format(step))
        tmarker = "## 作者任务摘要（自动摘录，供远程沙箱直读）\n"
        tseg = b.split(tmarker, 1)[1].split("\n## 作者交付摘要", 1)[0]
        chk("起因MARK" in tseg and "要做MARK" in tseg, "{}任务摘要没带起因/要做：{}".format(step, tseg[:200]))
        chk("不相关正文" not in tseg, "{}任务摘要把 ## 其余 带进去了".format(step))
        chk(secret not in tseg and "[已脱敏]" in tseg, "{}任务摘要泄漏密钥或没脱敏".format(step))
        chk("远程沙箱读不到主控机路径" in b, "{}任务书首段缺远程沙箱提示".format(step))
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
    # write_rework 内嵌原任务摘要与失败审验摘要（脱敏、上限控制）
    clear_queue(r)
    write(r, "_tmp/factory/s3/brief.md", "角色：作者\n资源：cpu=0.5 mem=1\n时限：25 分钟\n# 任务：s3\n## 起因\n原起因MARK " + secret + "\n## 要做\n原要做MARK\n## 判据\n- A1 [测试] 跑一下 → 过\n## 其余\n不相关正文\n")
    out3r = os.path.join(r, "_tmp", "factory", "s3", "out-enga")
    write(out3r, "stdout.txt", "失败输出MARK " + secret + "\n")
    evdir = os.path.join(r, "_tmp", "factory", "s3", "ev")
    write(evdir, "verdict", "审验结论MARK " + secret + "\n")
    plan = {"author_job": "s3", "files": [], "steps": {
        "审查": {"status": "FAIL", "findings": [], "problems": ["问题MARK"], "out": out3r, "evidence": evdir}}}
    rtext, rpath = pump.write_rework(r, {"rounds": {"s3": 1}, "checks": {}}, "s3", plan)
    chk("主控机归档路径，远程沙箱以本返工书内嵌问题单与摘要为准" in rtext, "write_rework 证据在哪没标远程沙箱提示")
    om = "## 原任务要求摘要（自动摘录，供远程沙箱直读）\n"
    chk(om in rtext, "write_rework 缺原任务要求摘要小节")
    oseg = rtext.split(om, 1)[1].split("\n## 审验结论摘要", 1)[0]
    chk("原起因MARK" in oseg and "原要做MARK" in oseg, "原任务摘要没带起因/要做")
    chk("不相关正文" not in oseg, "原任务摘要把 ## 其余 带进去了")
    chk(secret not in oseg and "[已脱敏]" in oseg, "原任务摘要泄漏密钥或没脱敏")
    chk(len(oseg) <= 1200, "原任务摘要超 1200：{}".format(len(oseg)))
    am = "## 审验结论摘要（自动摘录，供远程沙箱直读）\n"
    chk(am in rtext, "write_rework 缺审验结论摘要小节")
    aseg = rtext.split(am, 1)[1].split("\n## ", 1)[0]
    chk("失败输出MARK" in aseg or "审验结论MARK" in aseg, "审验结论摘要没带 stdout/verdict 内容")
    chk(secret not in aseg and "[已脱敏]" in aseg, "审验结论摘要泄漏密钥或没脱敏")
    chk(len(aseg) <= 1200, "审验结论摘要超 1200：{}".format(len(aseg)))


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


def test_ci_fail_excerpt():
    r = repo("cife")
    out = os.path.join(r, "_tmp", "factory", "cife-ci", "out-ci")
    os.makedirs(out, exist_ok=True)
    # 构造 250 行偏移的长日志：前面埋真实失败，后面 250 行正常噪音
    log_lines = []
    log_lines.append("  没过 pstep 第 42 项炸了")
    log_lines.append("== 片「14」共 53 项，有没过的（ok 记了 1 项，bad=1）")
    log_lines.append("##[error]Process completed with exit code 1")
    log_lines.append("Traceback (most recent call last):")
    for i in range(250):
        log_lines.append("  过 第 {} 项".format(i))
    log_lines.append("0 failed")
    log_lines.append("0 errors")
    log_text = "\n".join(log_lines)
    pump.ci_write_failure_log(out, "FAIL", "boom", "101", ["check 1"], "failure", log_text)
    log = read(r, "_tmp/factory/cife-ci/out-ci/ci.log")
    chk("没过 pstep 第 42 项炸了" in log, "应保留 250 行之前的失败行：{}".format(log[-200:]))
    chk("== 片「14」共 53 项，有没过的" in log, "应保留分片汇总失败行")
    chk("##[error]Process completed with exit code 1" in log, "应保留 ##[error]")
    chk("Traceback (most recent call last):" in log, "应保留 Traceback")
    chk(log.count("\n") + 1 <= 160, "ci.log 总行数应受控：{}".format(log.count("\n") + 1))
    # 零计数噪音不应进入关键失败行摘录段
    excerpt_part = log.split("最后 30 行末尾日志：")[0].split("关键失败行摘录：")[-1]
    chk("0 failed" not in excerpt_part and "0 errors" not in excerpt_part, "0 failed/0 errors 不应进摘录")
    chk("关键失败行摘录：" in log and "最后 30 行末尾日志：" in log, "应分段输出摘录与末尾日志")
    # 末尾日志应含最后一行
    chk("0 errors" in log.split("最后 30 行末尾日志：")[-1], "末尾日志应含末尾行")
    # 空日志回退
    out2 = os.path.join(r, "_tmp", "factory", "cife2-ci", "out-ci")
    os.makedirs(out2, exist_ok=True)
    pump.ci_write_failure_log(out2, "FAIL", "boom", "102", [], "failure", "")
    log2 = open(os.path.join(out2, "ci.log"), encoding="utf-8").read()
    chk("最后 100 行核心日志：" in log2, "空日志应回退末 100 行：{}".format(log2))
    # 短纯文本日志回退
    out3 = os.path.join(r, "_tmp", "factory", "cife3-ci", "out-ci")
    os.makedirs(out3, exist_ok=True)
    pump.ci_write_failure_log(out3, "FAIL", "boom", "103", [], "failure", "assertion failed")
    log3 = open(os.path.join(out3, "ci.log"), encoding="utf-8").read()
    chk("最后 100 行核心日志：" in log3 and "assertion failed" in log3, "短日志应回退末 100 行：{}".format(log3))
    # 独立 -- ac iso -- 转储块头，与其它失败行间隔 > 5 行：撤掉 _CI_DUMP_HEAD 规则必红
    out4 = os.path.join(r, "_tmp", "factory", "cife4-ci", "out-ci")
    os.makedirs(out4, exist_ok=True)
    iso_lines = ["-- ac iso --"] + ["noise {}".format(i) for i in range(10)] + ["  没过 其它失败"]
    pump.ci_write_failure_log(out4, "FAIL", "boom", "104", ["check 1"], "failure", "\n".join(iso_lines))
    log4 = read(r, "_tmp/factory/cife4-ci/out-ci/ci.log")
    ex4 = log4.split("关键失败行摘录：", 1)[1].lstrip("\n").split("\n\n", 1)[0] if "关键失败行摘录：" in log4 else None
    chk(ex4 is not None and "-- ac iso --" in ex4, "独立 -- ac iso -- 转储块头应进入摘录：{}".format(log4))


def test_ci_fail_markers():
    r = repo("cifm")

    def ci_log(tag, log_lines):
        out = os.path.join(r, "_tmp", "factory", "cifm-" + tag + "-ci", "out-ci")
        os.makedirs(out, exist_ok=True)
        pump.ci_write_failure_log(out, "FAIL", "boom", "101", ["check 1"], "failure", "\n".join(log_lines))
        return read(r, "_tmp/factory/cifm-{}-ci/out-ci/ci.log".format(tag))

    def excerpt(log):
        """关键失败行摘录段的正文（带省略提示行）；没产生摘录返回 None。"""
        return log.split("关键失败行摘录：", 1)[1].lstrip("\n").split("\n\n", 1)[0] if "关键失败行摘录：" in log else None

    # ① 自检的真实失败写法埋在离结尾 250 行处：-- ac <模式> -- 转储块头、没过：<详情>、Traceback 末行异常都要进摘录
    marks = ["-- ac demo --", "Traceback (most recent call last):", '  File "aclib/run.py", line 46, in chk',
             "没过：真实断言详情", "ValueError: bad"]
    ex = excerpt(ci_log("deep", marks + ["  过 第 {} 项".format(i) for i in range(250)]))
    for m in ("-- ac demo --", "没过：真实断言详情", "ValueError: bad"):
        chk(ex is not None and m in ex, "离结尾 250 行的 {!r} 应进摘录".format(m))
    for exc in ("KeyError: 'x'", "RuntimeError: boom", "SystemExit: 退出 1"):
        chk(excerpt(ci_log("exc" + exc[:3], ["noise", exc])) is not None, "Traceback 末行异常 {!r} 应进摘录".format(exc))
    chk(excerpt(ci_log("half", ["没过:半角冒号详情"])) is not None, "没过:<详情> 应进摘录")
    # ② 53 行真实单节失败日志：整份没超 CI_LOG_LINES，全文保留，不比只截末尾的旧版看得少
    real = ["$ ./fac selfcheck --only autocheck"] + ["  过 前面第 {} 项".format(i) for i in range(9)] + [
        "-- ac ci_log --",
        "Traceback (most recent call last):",
        '  File "/home/ubuntu/fac/scripts/selfcheck/aclib/run.py", line 1169, in <module>',
        '    {"ci_log": test_ci_log}[MODE]()',
        '  File "/home/ubuntu/fac/scripts/selfcheck/aclib/run.py", line 46, in chk',
        '    raise SystemExit("没过：" + msg)',
        "SystemExit: 没过：CI FAIL 应写 FAIL 结果：0 1",
    ]
    real += ["  过 中间第 {} 项".format(i) for i in range(53 - len(real) - 2)]
    real += ["  没过 CI FAIL 留证：out-ci/ci.log 落盘非空", "== 片「autocheck」共 53 项，有没过的（ok 记了 51 项，bad=1）"]
    chk(len(real) == 53, "夹具应是 53 行：{}".format(len(real)))
    log = ci_log("real53", real)
    chk("没过：CI FAIL 应写 FAIL 结果" in log and "完整日志（共 53 行，没超 100 行预算）：" in log, "53 行短日志应整份保留：{}".format(log[:200]))
    lost = [ln for ln in real if ln not in log]
    chk(not lost, "53 行短日志比旧版少看了 {} 行，如 {!r}".format(len(lost), lost[:1]))
    # ③ 非零失败计数照算失败；零计数汇总带着 FAIL/##[error] 字样也不进摘录
    ex = excerpt(ci_log("counts", ["=== 10 failed, 30 passed ===", "FAILED 20 errors"]))
    chk(ex is not None and "=== 10 failed, 30 passed ===" in ex and "FAILED 20 errors" in ex, "非零失败计数应进摘录：{}".format(ex))
    log = ci_log("zero", ["FAIL: 0 failed", "##[error] 0 errors", "FAILED: 0 failed", "0 failed", "0 errors", "0 failures"])
    chk("关键失败行摘录：" not in log and "最后 100 行核心日志：" in log, "零计数汇总不应进摘录：{}".format(log))
    # ④ 自检通过行描述里带失败字样：不算失败行，纯通过日志不产生摘录
    passing = ["  过 某用例：##[error]/Traceback", "  过 ValueError: 的处理", "  过 含 FAILED 字样的替身"]
    log = ci_log("pass", passing)
    chk("关键失败行摘录：" not in log and all(ln in log for ln in passing), "通过行带失败字样不应误判成失败：{}".format(log))
    # ⑤ 真 GitHub Actions <job>\t<step>\t<时间> 前缀：过/没过 都要靠剥前缀才认得出
    ts = "2026-12-27T15:00:00Z"
    gha = ["job-a\trun\t" + ts + "   过 描述含 ##[error]"] + ["noise {}".format(i) for i in range(8)] + ["job-b\trun\t" + ts + "   没过：GHA 失败详情"]
    ex = excerpt(ci_log("gha", gha))
    chk(ex is not None and gha[-1] in ex, "GHA 前缀后的 没过： 应进摘录：{}".format(ex))
    chk(ex is not None and "描述含 ##[error]" not in ex, "GHA 前缀后的通过行不应进摘录（要靠剥前缀认出「过」）：{}".format(ex))
    # ⑥ 3 个作业各 30 条失败、超出摘录预算：按作业轮转都留得下代表行，截断处显式写省略了多少行
    gha = []
    for job in ("job-a", "job-b", "job-c"):
        for i in range(30):
            gha += [job + "\trun\t" + ts + "   没过：{} 第 {} 条".format(job, i), job + "\trun\t" + ts + "   noise-a", job + "\trun\t" + ts + "   noise-b"]
    log = ci_log("jobs", gha)
    body = (excerpt(log) or "").split("\n")
    notice = [ln for ln in body if "行失败摘录省略" in ln]
    chk(len(notice) == 1 and re.search(r"^\.\.\.（另有 [1-9][0-9]* 行失败摘录省略）$", notice[0]) is not None, "超预算截断应显式给省略提示行：{}".format(log[-300:]))
    kept = [ln for ln in body if "行失败摘录省略" not in ln]
    for job in ("job-a", "job-b", "job-c"):
        chk(any(ln.startswith(job + "\t") and "没过：" in ln for ln in kept), "多作业超预算时 {} 应留有失败行".format(job))
    chk(len(kept) <= pump.CI_LOG_LINES - pump.CI_TAIL_LINES, "摘录行数应守预算：{}".format(len(kept)))
    chk(log.count("\n") + 1 <= pump.CI_LOG_LINES + pump.CI_TAIL_LINES + 15, "多作业 ci.log 总行数应受控：{}".format(log.count("\n") + 1))
    full = len({j for i, ln in enumerate(gha) if pump._ci_is_failure_line(ln) for j in range(max(0, i - 2), min(len(gha), i + 3))})
    chk(len(kept) + int(re.search(r"另有 ([0-9]+) 行", notice[0]).group(1)) == full, "省略提示的行数应与实际省掉的一致：{} + {} != {}".format(len(kept), notice[0], full))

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


def test_session_reuse():
    base = os.path.join(T, "sr")
    shutil.rmtree(base, ignore_errors=True)
    os.makedirs(base)
    keys = ("FAC_HOME", "FAC_SESSION_REUSE", "FAC_SESSION_TTL_S", "FAC_SESSION_MAX_CTX", "FAC_SESSION_MAX_ERRORS", "FAC_SESSION_WARM_MAX_JOBS")
    old = {k: os.environ.get(k) for k in keys}
    try:
        home = os.path.join(base, "home"); os.makedirs(home)
        os.environ["FAC_HOME"] = home
        for k in keys[1:]:
            os.environ.pop(k, None)
        root = os.path.join(base, "r1"); os.makedirs(root)
        st = session_reuse.status(root)
        chk(st["effective_mode"] == "rework" and st["warm_enabled"] is False and st["warm_default_off"] is True, st)
        d = session_reuse.decide(root, job="j1", role="作者", engine="enga")
        chk(d["action"] == "cold" and "FAC_SESSION_SAVE" in d["env"], d)
        os.environ["FAC_SESSION_REUSE"] = "off"
        d = session_reuse.decide(root, job="j1", role="作者", engine="enga", rework=True, round_no=2)
        chk(d["action"] == "cold" and not d["env"], "FAC_SESSION_REUSE=off 应恒冷启动：%s" % d)
        os.environ.pop("FAC_SESSION_REUSE")
        sp = os.path.join(session_reuse.sessions_dir(root), "j1-r1.jsonl")
        os.makedirs(os.path.dirname(sp), exist_ok=True); open(sp, "w", encoding="utf-8").write("x\n")
        usage = os.path.join(base, "usage.json"); open(usage, "w", encoding="utf-8").write('{"input_tokens": 1000}\n')
        rec = session_reuse.record_session(root, job="j1", thing="j1", role="作者", engine="enga", path=sp, usage_path=usage, ok=True)
        chk(rec and rec.get("path") == sp, rec)
        d = session_reuse.decide(root, job="j1", thing="j1", engine="enga", rework=True, round_no=2)
        chk(d["action"] == "resume" and d["mode"] == "rework_resume" and d["env"].get("FAC_SESSION_FILE") == sp, d)
        d = session_reuse.decide(root, job="j1", thing="j1", engine="enga", rework=True, round_no=3)
        chk(d["action"] == "cold" and "第 3 轮" in d["reason"], d)
        os.environ["FAC_SESSION_TTL_S"] = "10"
        d = session_reuse.decide(root, job="j1", thing="j1", engine="enga", rework=True, round_no=2, now=time.time() + 20)
        chk(d["action"] == "cold" and "TTL" in d["reason"], d)
        os.environ.pop("FAC_SESSION_TTL_S")
        # 上下文 55% 熔断
        r_ctx = os.path.join(base, "rctx"); os.makedirs(r_ctx)
        spc = os.path.join(session_reuse.sessions_dir(r_ctx), "c.jsonl"); os.makedirs(os.path.dirname(spc), exist_ok=True); open(spc, "w").write("x\n")
        big = os.path.join(base, "big.json"); open(big, "w").write('{"input_tokens": 150000}\n')
        session_reuse.record_session(r_ctx, job="c1", thing="c1", role="作者", engine="enga", path=spc, usage_path=big, ok=True)
        d = session_reuse.decide(r_ctx, job="c1", thing="c1", engine="enga", rework=True, round_no=2, usage_path=big)
        chk(d["action"] == "cold" and "上下文" in d["reason"], d)
        # 同一会话连错 2 轮熔断
        r_err = os.path.join(base, "rerr"); os.makedirs(r_err)
        spe = os.path.join(session_reuse.sessions_dir(r_err), "e.jsonl"); os.makedirs(os.path.dirname(spe), exist_ok=True); open(spe, "w").write("x\n")
        small = os.path.join(base, "small.json"); open(small, "w").write('{"input_tokens": 100}\n')
        session_reuse.record_session(r_err, job="e1", thing="e1", role="作者", engine="enga", path=spe, usage_path=small, ok=True)
        session_reuse.record_session(r_err, job="e1", thing="e1", role="作者", engine="enga", path=spe, ok=False)
        session_reuse.record_session(r_err, job="e1", thing="e1", role="作者", engine="enga", path=spe, ok=False)
        d = session_reuse.decide(r_err, job="e1", thing="e1", engine="enga", rework=True, round_no=2)
        chk(d["action"] == "cold" and "连错" in d["reason"], d)
        # 同项目最近 10 件一次过率跌破基线 >5pp 熔断
        rq = os.path.join(base, "rq"); os.makedirs(rq)
        for i in range(10):
            session_reuse.record_outcome(rq, job="c%d" % i, ok=True, mode_name="cold")
        for i in range(10):
            session_reuse.record_outcome(rq, job="n%d" % i, ok=False, mode_name="rework_resume")
        d = session_reuse.decide(rq, job="q1", role="作者", engine="enga")
        chk(d["action"] == "cold" and ("质量熔断" in d["reason"] or "一次过率" in d["reason"]), d)
        session_reuse.reset_quality(rq)
        chk(session_reuse.status(rq)["quality_tripped"] is False, "reset 后质量熔断应解除")
        # E5 warm 只有显式配置才生效，温工位池可复用
        os.environ["FAC_SESSION_REUSE"] = "warm"
        rw = os.path.join(base, "rw"); os.makedirs(rw)
        d0 = session_reuse.decide(rw, job="w1", role="作者", engine="enga")
        chk(d0["action"] == "cold" and "FAC_SESSION_SAVE" in d0["env"], d0)
        spw = os.path.join(session_reuse.sessions_dir(rw), "w.jsonl"); os.makedirs(os.path.dirname(spw), exist_ok=True); open(spw, "w").write("x\n")
        session_reuse.record_session(rw, job="w1", thing="w1", role="作者", engine="enga", path=spw, usage_path=small, ok=True, mode_name="warm_pool")
        dw = session_reuse.decide(rw, job="w2", thing="w2", role="作者", engine="enga")
        chk(dw["action"] == "warm" and dw["mode"] == "warm_pool" and dw["env"].get("FAC_SESSION_FILE") == spw, dw)
        # F4 项目 .factory/config 按 --root 从任意 cwd 生效；环境变量优先；TTL 缺省 1200 秒
        os.environ.pop("FAC_SESSION_REUSE", None)
        cfg = os.path.join(base, "rcfg"); os.makedirs(os.path.join(cfg, ".factory"))
        open(os.path.join(cfg, ".factory", "config"), "w", encoding="utf-8").write(
            "# 注释\nFAC_SESSION_REUSE=fork\nFAC_SESSION_TTL_S=77\nFAC_SESSION_MAX_CTX=0.33\nFAC_SESSION_MAX_ERRORS=4\nFAC_SESSION_WARM_MAX_JOBS=5\n")
        os.makedirs(os.path.join(cfg, "service", "sub"))
        oldcwd = os.getcwd()
        sub_env = {k: v for k, v in os.environ.items() if not k.startswith("FAC_SESSION_")}
        try:
            os.chdir(os.path.join(cfg, "service", "sub"))
            stc = session_reuse.status(cfg)
            chk(stc["effective_mode"] == "fork" and stc["ttl_s"] == 77.0 and abs(stc["max_ctx"] - 0.33) < 1e-9 and stc["max_errors"] == 4 and stc["warm_max_jobs"] == 5,
                "项目 config 按 --root 从任意 cwd 读不到：%s" % stc)
            p = subprocess.run([sys.executable, os.path.join(H, "scripts", "session_reuse.py"), "status", "--root", cfg, "--json"],
                               cwd=os.path.join(cfg, "service", "sub"), env=sub_env, capture_output=True, text=True)
            stj = json.loads(p.stdout) if p.returncode == 0 and p.stdout.strip() else {}
            chk(p.returncode == 0 and stj.get("ttl_s") == 77.0 and abs(stj.get("max_ctx", 0) - 0.33) < 1e-9 and stj.get("max_errors") == 4 and stj.get("warm_max_jobs") == 5 and stj.get("effective_mode") == "fork",
                "CLI 从任意 cwd --root 读项目配置失败：%s %s" % (p.returncode, p.stdout[:300]))
        finally:
            os.chdir(oldcwd)
        fresh = os.path.join(base, "rfresh"); os.makedirs(fresh)
        stf = session_reuse.status(fresh)
        chk(stf["ttl_s"] == 1200.0 and abs(stf["max_ctx"] - 0.55) < 1e-9 and stf["max_errors"] == 2 and stf["warm_max_jobs"] == 3,
            "TTL/熔断默认值不对（TTL 应为 1200 秒=20 分钟）：%s" % stf)
        os.environ["FAC_SESSION_TTL_S"] = "99"
        try:
            chk(session_reuse.ttl_s(cfg) == 99.0 and session_reuse.status(cfg)["ttl_s"] == 99.0, "环境变量应优先于项目配置")
            os.environ["FAC_SESSION_REUSE"] = "off"
            df = session_reuse.decide(cfg, job="cf1", role="作者", engine="enga")
            chk(df["action"] == "cold" and not df["env"], "环境变量 FAC_SESSION_REUSE=off 应盖过项目配置 fork：%s" % df)
        finally:
            os.environ.pop("FAC_SESSION_TTL_S", None)
            os.environ.pop("FAC_SESSION_REUSE", None)
        # F2 fork 不写假 {} 基座；无真实基座/假基座退回冷启动；合法 JSONL 基座才 fork，且 fork 不带 SAVE
        rf = os.path.join(base, "rfork"); os.makedirs(rf)
        os.environ.pop("FAC_SESSION_REUSE", None)
        chk(session_reuse.ensure_fork_base(rf) == "" and not os.path.exists(session_reuse.fork_base_path(rf)), "ensure_fork_base 不应写假基座文件")
        os.environ["FAC_SESSION_REUSE"] = "fork"
        d = session_reuse.decide(rf, job="f1", role="作者", engine="pi")
        chk(d["action"] == "cold" and "无已初始化洁净基座，退回冷启动" in d["reason"] and "FAC_SESSION_FORK" not in d["env"],
            "无真实基座应退冷启动并写明原因：%s" % d)
        bp = session_reuse.fork_base_path(rf); os.makedirs(os.path.dirname(bp), exist_ok=True)
        open(bp, "w", encoding="utf-8").write("{}\n")
        chk(session_reuse.ensure_fork_base(rf) == "", "假 {} 基座不算合法")
        d = session_reuse.decide(rf, job="f1", role="作者", engine="pi")
        chk(d["action"] == "cold" and "无已初始化洁净基座，退回冷启动" in d["reason"] and "FAC_SESSION_FORK" not in d["env"],
            "假 {} 基座也应退冷启动：%s" % d)
        open(bp, "w", encoding="utf-8").write('{"type":"session","version":3,"id":"base-ok","timestamp":"2026-12-19T00:00:00Z"}\n{"type":"message","id":"m1"}\n')
        chk(session_reuse.ensure_fork_base(rf) == bp, "合法 JSONL 会话头应认作真实基座")
        d = session_reuse.decide(rf, job="f1", role="作者", engine="pi")
        chk(d["action"] == "fork" and d["mode"] == "fork_warm" and d["env"].get("FAC_SESSION_FORK") == bp and "FAC_SESSION_SAVE" not in d["env"],
            "有真实基座才 fork，且 fork 与 save 互斥：%s" % d)
        os.environ.pop("FAC_SESSION_REUSE", None)
        # F5 pump 会话边界与连错口径：out/session.jsonl 才登记；越界/软链/空不登记；envfail/quota/超时不计连错，代码失败才计
        rp = os.path.join(base, "rpump"); os.makedirs(rp)
        o1 = os.path.join(rp, "_tmp", "factory", "j1", "out-pi"); os.makedirs(o1)
        sp1 = os.path.join(o1, "session.jsonl")
        open(sp1, "w", encoding="utf-8").write('{"type":"session","version":3,"id":"sx"}\nround=1\n')
        rec = pump.record_author_session(rp, {}, "j1", "j1", {"engine": "pi"}, {"out": o1, "rc": 0, "quota": False}, 0)
        proj = session_reuse.load_registry()["projects"][session_reuse._project_key(rp)]
        chk(rec and rec.get("path") == sp1 and proj["sessions"].get(rec.get("sid"), {}).get("consecutive_errors") == 0,
            "out/session.jsonl 应登记进 sessions.json：%s" % rec)
        for nm, files, outcome, frc in (
            ("envfail", {"envfail": "拉回失败\n"}, {"rc": 1, "quota": False}, 1),
            ("quota", {"cooldown": "9999999999 额度用完\n"}, {"rc": 1, "quota": True}, 1),
            ("timeout", {}, {"rc": 124, "quota": False}, 124),
        ):
            for k in list(files):
                open(os.path.join(o1, k), "w", encoding="utf-8").write(files[k])
            pump.record_author_session(rp, {}, "j1", "j1", {"engine": "pi"}, dict(outcome, out=o1), frc)
            for k in files:
                os.remove(os.path.join(o1, k))
            srec = session_reuse.load_registry()["projects"][session_reuse._project_key(rp)]["sessions"].get(rec["sid"], {})
            chk(int(srec.get("consecutive_errors") or 0) == 0 and not srec.get("degraded"), "%s 不应计入会话质量连错：%s" % (nm, srec))
        pump.record_author_session(rp, {}, "j1", "j1", {"engine": "pi"}, {"out": o1, "rc": 1, "quota": False}, 1)
        pump.record_author_session(rp, {}, "j1", "j1", {"engine": "pi"}, {"out": o1, "rc": 1, "quota": False}, 1)
        srec = session_reuse.load_registry()["projects"][session_reuse._project_key(rp)]["sessions"].get(rec["sid"], {})
        chk(int(srec.get("consecutive_errors") or 0) == 2 and srec.get("degraded"), "代码失败应计会话连错并熔断：%s" % srec)
        for i, kind in enumerate(("outside", "symlink", "empty", "ptrlink", "symlink_jsonl")):
            rpb = os.path.join(base, "rbad%d" % i); os.makedirs(rpb)
            ob = os.path.join(rpb, "_tmp", "factory", "jb", "out-pi"); os.makedirs(ob)
            ext = os.path.join(base, "bad-%d-%s" % (i, kind))
            if kind == "outside":
                open(ext, "w", encoding="utf-8").write('{"type":"session","version":3,"id":"x"}\n')
                open(os.path.join(ob, "session_path"), "w", encoding="utf-8").write(ext + "\n")
            elif kind == "symlink":
                open(ext, "w", encoding="utf-8").write("x\n")
                os.symlink(ext, os.path.join(ob, "session_path"))
            elif kind == "empty":
                open(os.path.join(ob, "session_path"), "w", encoding="utf-8").write("\n")
            elif kind == "ptrlink":
                open(os.path.join(ob, "s.jsonl"), "w", encoding="utf-8").write('{"type":"session","version":3,"id":"x"}\n')
                open(ext, "w", encoding="utf-8").write(os.path.join(ob, "s.jsonl") + "\n")
                os.symlink(ext, os.path.join(ob, "session_path"))
            else:
                open(ext, "w", encoding="utf-8").write('{"type":"session","version":3,"id":"x"}\n')
                os.symlink(ext, os.path.join(ob, "session.jsonl"))
            recb = pump.record_author_session(rpb, {}, "jb", "jb", {"engine": "pi"}, {"out": ob, "rc": 0, "quota": False}, 0)
            chk(not recb, "%s 的 session_path 不应被登记：%s" % (kind, recb))
        open(os.path.join(o1, "stopped_by_user"), "w", encoding="utf-8").write("状态：stopped_by_user（用户主动停止）\n")
        chk(pump.stopped_by_user(rp, "j1", {"out": o1, "rc": 1}, {"engine": "pi"}, 1) is True, "stopped_by_user 识别应保留（非 0 退出且内容含标记）")
        os.remove(os.path.join(o1, "stopped_by_user"))
        open(os.path.join(o1, "stopped_by_user"), "w", encoding="utf-8").write("")
        chk(pump.stopped_by_user(rp, "j1", {"out": o1, "rc": 1}, {"engine": "pi"}, 1) is False, "空 stopped_by_user 文件不应算用户停活")
        open(os.path.join(o1, "stopped_by_user"), "w", encoding="utf-8").write("状态：stopped_by_user（用户主动停止）\n")
        chk(pump.stopped_by_user(rp, "j1", {"out": o1, "rc": 0}, {"engine": "pi"}, 0) is False, "rc=0 正常交活时伪造 stopped_by_user 不应算用户停活")
        os.remove(os.path.join(o1, "stopped_by_user"))
        # claude 会话标识（UUID）也可登记并在返工时以 FAC_SESSION_FILE 续接
        rcl = os.path.join(base, "rclaude"); os.makedirs(rcl)
        ocl = os.path.join(rcl, "_tmp", "factory", "jc", "out-claude"); os.makedirs(ocl)
        cid = "12345678-1234-4234-8234-123456789abc"
        open(os.path.join(ocl, "session_path"), "w", encoding="utf-8").write(cid + "\n")
        recc = pump.record_author_session(rcl, {}, "jc", "jc", {"engine": "claude"}, {"out": ocl, "rc": 0, "quota": False}, 0)
        chk(recc and recc.get("path") == cid, "claude 真实会话标识应登记：%s" % recc)
        dc = session_reuse.decide(rcl, job="jc", thing="jc", role="作者", engine="claude", rework=True, round_no=2)
        chk(dc["action"] == "resume" and dc["env"].get("FAC_SESSION_FILE") == cid, "claude 返工应以会话标识续接：%s" % dc)
    finally:
        for k, v in old.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


def test_stop_signals():
    base = os.path.join(T, "stopsig")
    shutil.rmtree(base, ignore_errors=True); os.makedirs(base)
    keys = ("FAC_HOME", "FAC_SESSION_REUSE")
    old = {k: os.environ.get(k) for k in keys}
    try:
        home = os.path.join(base, "home"); os.makedirs(home)
        os.environ["FAC_HOME"] = home
        os.environ.pop("FAC_SESSION_REUSE", None)
        # F3 正向：真 stopped_by_user（非 0 退出）正常回队、不增 env_retries
        r = repo("stopsig1")
        wt = wt_new(r, "ss1")
        commit(wt, "ss1", "src/a.py", "def a(): return 2\n")
        author_brief(r, "s1")
        write(r, "_tmp/factory/s1/out-engb/rc", "143\n")
        write(r, "_tmp/factory/s1/out-engb/stdout.txt", "报告\n")
        write(r, "_tmp/factory/s1/out-engb/stopped_by_user", "原因：用户停\n状态：stopped_by_user（主动停止）\n")
        write(r, ".factory/pump/s1.fac-rc", "143\n")
        st = pump.load_state(r)
        st["inflight"]["s1"] = {"pid": 0, "engine": "engb", "role": "作者", "started": time.time() - 3,
                                "worktree": wt, "recovered": False, "brief_hash": pump.brief_hash(read(r, "_tmp/factory/s1/brief.md"))}
        st["env_retries"] = {}
        try:
            pump.finalize_one(r, st, "s1", {}, step_mode=True)
        except pump.Wake:
            pass
        chk(os.path.isfile(os.path.join(r, ".factory", "queue", "s1", "brief.md")), "真 stopped_by_user 非 0 退出应正常回队")
        chk(not (st.get("env_retries") or {}).get("s1"), "真 stopped_by_user 回队不应增加 env_retries：%s" % st.get("env_retries"))

        # F3 反向：rc=0 正常交活时伪造空/带字 stopped_by_user 都不触发回队
        r2 = repo("stopsig2")
        wt2 = wt_new(r2, "ss2")
        commit(wt2, "ss2", "src/a.py", "def a(): return 2\n")
        author_brief(r2, "s2")
        write(r2, "_tmp/factory/s2/out-engb/rc", "0\n")
        write(r2, "_tmp/factory/s2/out-engb/stdout.txt", "报告\n结论：YES\n")
        write(r2, "_tmp/factory/s2/out-engb/stopped_by_user", "")
        write(r2, ".factory/pump/s2.fac-rc", "0\n")
        out2 = os.path.join(r2, "_tmp", "factory", "s2", "out-engb")
        chk(pump.stopped_by_user(r2, "s2", {"out": out2, "rc": 0}, {"engine": "engb"}, 0) is False,
            "rc=0 正常交活时空 stopped_by_user 不应算停活")
        write(r2, "_tmp/factory/s2/out-engb/stopped_by_user", "状态：stopped_by_user\n")
        chk(pump.stopped_by_user(r2, "s2", {"out": out2, "rc": 0}, {"engine": "engb"}, 0) is False,
            "rc=0 正常交活时带字 stopped_by_user 也不应算停活")
        st2 = pump.load_state(r2)
        st2["inflight"]["s2"] = {"pid": 0, "engine": "engb", "role": "作者", "started": time.time() - 3,
                                 "worktree": wt2, "recovered": False, "brief_hash": pump.brief_hash(read(r2, "_tmp/factory/s2/brief.md"))}
        st2["env_retries"] = {}
        try:
            pump.finalize_one(r2, st2, "s2", {}, step_mode=True)
        except pump.Wake:
            pass
        chk(not os.path.isfile(os.path.join(r2, ".factory", "queue", "s2", "brief.md")),
            "rc=0 正常交活时伪造 stopped_by_user 不应回队")
        chk(not (st2.get("env_retries") or {}).get("s2"), "正常交活不应记 env_retries：%s" % st2.get("env_retries"))

        # F3 中性停活：handover stopped / rc=143 不增加 consecutive_errors
        r3 = os.path.join(base, "neutral"); os.makedirs(r3)
        write(r3, "_tmp/factory/jn/out-pi/session.jsonl", '{"type":"session","version":3,"id":"sx"}\nround=1\n')
        o3 = os.path.join(r3, "_tmp", "factory", "jn", "out-pi")
        rec = pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                                         {"out": o3, "rc": 0, "quota": False}, 0)
        chk(bool(rec), "中性停活测试前应能登记会话：%s" % rec)
        sid = rec["sid"]

        def errs():
            proj = session_reuse.load_registry()["projects"][session_reuse._project_key(r3)]
            return int((proj["sessions"].get(sid) or {}).get("consecutive_errors") or 0)

        write(r3, "_tmp/factory/jn/out-pi/handover.md", "# 交接清单\n\n- 怎么停的：stopped\n")
        pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                                   {"out": o3, "rc": 1, "quota": False}, 1)
        chk(errs() == 0, "handover stopped 不应增加 consecutive_errors：%s" % errs())
        os.remove(os.path.join(o3, "handover.md"))
        pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                                   {"out": o3, "rc": 143, "quota": False}, 143)
        chk(errs() == 0, "rc=143 信号停活不应增加 consecutive_errors：%s" % errs())
        pump.record_author_session(r3, {}, "jn", "jn", {"engine": "pi", "session_mode": "rework_resume"},
                                   {"out": o3, "rc": 1, "quota": False}, 1)
        chk(errs() == 1, "普通失败仍应增加 consecutive_errors：%s" % errs())
    finally:
        for k, v in old.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


def test_incr_timeout_batch():
    chk(pump.INCR_TIMEOUT_S == 1800, "INCR_TIMEOUT_S 缺省应为 1800：%s" % pump.INCR_TIMEOUT_S)
    r = repo("inctmo")
    wt = wt_new(r, "it")
    write(wt, "scripts/selfcheck.sh", "#!/bin/sh\nsleep 3\n")
    commit(wt, "it", "src/a.py", "def a(): return 2\n")
    write(r, "scripts/ci/test-durations.txt", "sec1 120\n")
    old = os.environ.pop("FAC_INCR_CI", None)
    old_t = os.environ.get("FAC_INCR_TIMEOUT_S")
    os.environ["FAC_INCR_TIMEOUT_S"] = "0.2"
    try:
        rc = pump.ci_main(r, "it")
    finally:
        if old is not None:
            os.environ["FAC_INCR_CI"] = old
        if old_t is None:
            os.environ.pop("FAC_INCR_TIMEOUT_S", None)
        else:
            os.environ["FAC_INCR_TIMEOUT_S"] = old_t
    out = os.path.join(r, "_tmp", "factory", "it-ci", "out-ci")
    res = json.load(open(os.path.join(out, "result.json"), encoding="utf-8"))
    chk(rc == 3 and res.get("status") == "ENV" and "本地增量 CI 超时，非代码失败" in str(res.get("why") or ""), "本地增量 CI 超时应判 ENV：%s %s" % (rc, res))
    rows = [x for x in impact.read_metrics(r) if x.get("mode") == "incremental"]
    chk(rows and isinstance(rows[-1].get("est_saved_s"), int) and rows[-1]["est_saved_s"] > 0, "增量指标应写非零整数 est_saved_s：%s" % (rows[-1] if rows else None))
    br = os.path.join(T, "batchrem"); os.makedirs(br, exist_ok=True)
    st = {}
    rows3 = [{"job": "j1", "ts": 0}, {"job": "j2", "ts": 0}, {"job": "j3", "ts": 0}]
    os.environ.pop("FAC_BATCH_REMIND_S", None)
    chk(pump.batch_remind_due(br, st, rows3, "pending_ge_3", "x", True) is True, "第一次该合一批应提醒")
    chk(pump.batch_remind_due(br, st, rows3, "pending_ge_3", "x", True) is False, "同一待合集合 15 分钟内不应重复提醒")
    rows4 = rows3 + [{"job": "j4", "ts": 0}]
    chk(pump.batch_remind_due(br, st, rows4, "pending_ge_4", "x", True) is True, "新件加入待合集合应再提醒")
    st["batch_remind"]["ts"] = time.time() - 1000
    chk(pump.batch_remind_due(br, st, rows4, "pending_ge_4", "x", True) is True, "超过 FAC_BATCH_REMIND_S 应再提醒")
def test_gate_sig_paths():
    base = os.path.join(T, "gsig-paths")
    shutil.rmtree(base, ignore_errors=True)
    os.makedirs(os.path.join(base, ".factory"), exist_ok=True)
    job, thing = "foo-验收", "foo"
    s0 = pump.gate_sig(base, job)
    write(base, "_tmp/factory/foo/premise.md", "共同前提 1\n")
    s1 = pump.gate_sig(base, job)
    chk(s1 != s0, "写 <thing>/premise.md 应变更 gate_sig")
    write(base, "_tmp/factory/foo-验收/premise.md", "共同前提 2\n")
    s2 = pump.gate_sig(base, job)
    chk(s2 != s1, "写 <job>/premise.md 应变更 gate_sig（负向：只认 thing 路径就红）")
    write(base, "_tmp/factory/foo-验收/premise.md", "共同前提 3\n")
    s3 = pump.gate_sig(base, job)
    chk(s3 != s2, "修改 <job>/premise.md 应变更 gate_sig")
    same = pump.gate_sig(base, "foo")
    chk(same.count("_tmp/factory/foo/premise.md:") == 1, "job==thing 时 premise 只应出现一次：%s" % same)


def test_prune_ready_superseded():
    root = os.path.join(T, "prune-ready")
    shutil.rmtree(root, ignore_errors=True)
    os.makedirs(os.path.join(root, ".factory", "queue"), exist_ok=True)
    os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
    os.makedirs(os.path.join(root, "_tmp", "wt-baz-reacc"), exist_ok=True)
    os.makedirs(os.path.join(root, "_tmp", "wt-rel-keep"), exist_ok=True)
    rows = ["foo", "foo-reacc", "foo-recheck", "foo-acc2", "foo-验收",
            "bar-reacc", "baz-reacc", "rel-foo", "rel-old", "rel-keep", "live"]
    write(root, ".factory/queue/ready.tsv",
          "\n".join("%d\t%s" % (100 + i, j) for i, j in enumerate(rows)) + "\n")
    write(root, "_tmp/factory/landed.tsv",
          "1\tv\tfactory-foo\t0\t1\t0\n2\tv\tfactory-baz\t0\t1\t0\n3\tv\tfactory-qux\t0\t1\t0\n")
    keep = [r["job"] for r in pump.prune_ready(root)]
    chk(keep == ["bar-reacc", "baz-reacc", "rel-keep", "live"],
        "已合 foo 的 reacc/recheck/acc2/验收 与独立发版审查 rel-* 残留应划掉，未合 bar-reacc/仍有独立工作树的 baz-reacc 与 rel-keep 保留：%s" % keep)
    on_disk = [line.split("\t")[1] for line in read(root, ".factory/queue/ready.tsv").splitlines() if line.strip()]
    chk(on_disk == keep, "ready.tsv 应写回清理后的记录：%s" % on_disk)


def test_plan_checks_ci_stale():
    r, wt, gh = ci_fixture("ciold", "cc1", "101 in_progress \n", "check failure ran\n")
    author_brief(r, "cc1")
    old = ci_env(gh)
    p_bad = p_main = None
    try:
        # 负向安全：启动时间对不上（像 PID 复用）不杀
        p_bad = subprocess.Popen(["sleep", "60"])
        write(r, "_tmp/factory/cc0/brief.md",
              "角色：作者\n资源：cpu=0.5 mem=1\n时限：30 分钟\n# 任务：cc0\n## 判据\n- A1 [测试] 跑一下 → 过\n")
        st_bad = {"author_engine": {"cc0": "zcode"}, "rounds": {}, "checks": {},
                  "inflight": {"cc0-ci": {"pid": p_bad.pid, "proc_start": "wrong-start", "ci": True, "thing": "cc0",
                                          "role": "CI", "started": time.time()}}}
        pump.plan_checks(r, st_bad, "cc0", "cc0", {"out": ""}, wt)
        chk(p_bad.poll() is None, "启动时间对不上的进程（非本活）不得被误杀")
        # 目标：旧提交的本地 pump.py --ci 仍在 inflight，另有旧 run_id 与陈旧 ci.json/fac-rc
        write(r, "_tmp/factory/cc1-ci/ci.json", json.dumps({"sha": "a" * 40, "run_id": "999", "branch": "ci/cc1-old"}))
        write(r, ".factory/pump/cc1-ci.fac-rc", "1\n")
        p_main = subprocess.Popen(["sleep", "60"])
        ps = pump.placing.process_start(p_main.pid)
        st = {"author_engine": {"cc1": "zcode"}, "rounds": {}, "checks": {},
              "inflight": {"cc1-ci": {"pid": p_main.pid, "proc_start": ps, "ci": True, "thing": "cc1",
                                      "role": "CI", "started": time.time()}}}
        plan = pump.plan_checks(r, st, "cc1", "cc1", {"out": ""}, wt)
        ended = False
        for _ in range(150):
            if p_main.poll() is not None:
                ended = True
                break
            time.sleep(0.02)
        chk(ended, "旧的 inflight CI 进程应收到 SIGTERM 退出")
        chk("cc1-ci" not in (st.get("inflight") or {}), "应清理 st['inflight'][ci_job]：%s" % st.get("inflight"))
        chk(not os.path.exists(os.path.join(r, "_tmp", "factory", "cc1-ci", "ci.json")), "应清理陈旧 ci.json")
        chk(not os.path.exists(os.path.join(r, ".factory", "pump", "cc1-ci.fac-rc")), "应清理陈旧 fac-rc")
        chk("run cancel 999" in read(gh, "gh.log"), "应先取消旧 ci.json 的 run_id：%s" % read(gh, "gh.log"))
        chk(plan["steps"].get("CI", {}).get("status", "") == "", "新轮 CI 应保持可启动（status 空）：%s" % plan["steps"].get("CI"))
    finally:
        ci_restore(old)
        for p in (p_bad, p_main):
            if p is not None and p.poll() is None:
                p.terminate()
                try:
                    p.wait(timeout=2)
                except Exception:
                    pass


def _proc_dead(pid):
    if pid <= 0:
        return True
    if os.path.isdir("/proc"):
        try:
            with open("/proc/%d/stat" % pid, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            return True
        rest = text[text.rfind(")") + 2:].split()
        return not rest or rest[0] in ("Z", "X", "x")
    try:
        os.kill(pid, 0)
        return False
    except OSError:
        return True


def test_plan_checks_group_kill():
    r, wt, gh = ci_fixture("cigroup", "cg1", "101 in_progress \n", "check failure ran\n")
    author_brief(r, "cg1")
    old = ci_env(gh)
    marker = os.path.join(T, "group-kill-marker")
    childpidf = os.path.join(T, "group-kill-child")
    p = None
    try:
        script = ("python3 -c 'import sys,time\n"
                  "f=open(sys.argv[1], \"a\")\n"
                  "while True:\n"
                  "    f.write(\"x\"); f.flush(); time.sleep(0.02)' \"$1\" & "
                  "c=$!; printf '%s\\n' \"$c\" > \"$2\"; wait \"$c\"")
        p = subprocess.Popen(["bash", "-c", script, "wrap", marker, childpidf], start_new_session=True)
        deadline = time.time() + 5
        while time.time() < deadline:
            if (os.path.isfile(childpidf) and os.path.getsize(childpidf) > 0
                    and os.path.isfile(marker) and os.path.getsize(marker) > 0):
                break
            time.sleep(0.02)
        chk(os.path.isfile(childpidf) and os.path.getsize(marker) > 0, "bash -c 包装层和写标记子进程没起来")
        cpid = int(open(childpidf, encoding="utf-8").read().strip())
        cstart = pump.placing.process_start(cpid)
        chk(pump.placing.process_alive(cpid, cstart), "子进程一开始应活着")
        write(r, "_tmp/factory/cg1-ci/ci.json", json.dumps({"sha": "a" * 40, "run_id": "999", "branch": "ci/cg1-old"}))
        write(r, ".factory/pump/cg1-ci.fac-rc", "1\n")
        st = {"author_engine": {"cg1": "zcode"}, "rounds": {}, "checks": {},
              "inflight": {"cg1-ci": {"pid": p.pid, "proc_start": pump.placing.process_start(p.pid), "ci": True,
                                      "thing": "cg1", "role": "CI", "started": time.time()}}}
        pump.plan_checks(r, st, "cg1", "cg1", {"out": ""}, wt)
        p.poll()
        chk(p.poll() is not None, "旧 CI 的 bash -c 外壳应退出")
        chk(_proc_dead(cpid), "旧 CI 的写标记子进程应随进程组一起退出（负向：只杀外壳时它还活着）")
        size0 = os.path.getsize(marker)
        time.sleep(0.3)
        chk(os.path.getsize(marker) == size0, "子进程退出后不得再写标记文件")
        chk("cg1-ci" not in (st.get("inflight") or {}), "应清理 st['inflight'][ci_job]")
        chk(not os.path.exists(os.path.join(r, "_tmp", "factory", "cg1-ci", "ci.json")), "应清理陈旧 ci.json")
        chk(not os.path.exists(os.path.join(r, ".factory", "pump", "cg1-ci.fac-rc")), "应清理陈旧 fac-rc")
    finally:
        ci_restore(old)
        if p is not None and p.poll() is None:
            try:
                os.killpg(p.pid, 9)
            except OSError:
                pass
            try:
                p.wait(timeout=2)
            except Exception:
                pass


def test_light_resources():
    r = repo("lightres")
    wt = wt_new(r, "lr1")
    commit(wt, "lr1", "src/a.py", "def a(): return 2\n")
    brief = "角色：作者\n资源：cpu=2 mem=4\n时限：30 分钟\n# 任务：lr1\n## 判据\n- A1 [测试] 跑一下 → 过\n"
    acc = {"mode": "full", "reason": "影响面为全量", "original": False}

    def res(step, ui=False):
        b = pump.gen_brief(r, "lr1", step, brief, ["src/a.py"], wt, "", ui, accept=acc)
        rows = [x for x in b.splitlines() if x.startswith("资源：")]
        chk(rows, "{} 任务书缺 资源： 行".format(step))
        return rows[0]

    chk(res("审查") == "资源：cpu=0.5 mem=1", "审查默认资源应为 cpu=0.5 mem=1：%s" % res("审查"))
    chk(res("验收", False) == "资源：cpu=1 mem=2", "无界面验收默认资源应为 cpu=1 mem=2：%s" % res("验收", False))
    chk(res("验收", True) == "资源：cpu=1.5 mem=3", "有界面验收默认资源应为 cpu=1.5 mem=3：%s" % res("验收", True))
    chk(res("走查", True) == "资源：cpu=1.5 mem=3", "走查默认资源应为 cpu=1.5 mem=3：%s" % res("走查", True))
    # 主控手写的 review.md 不走 gen_brief，资源原样保留
    clear_queue(r)
    write(r, ".factory/queue/lr1/review.md", "角色：审查\n资源：cpu=9 mem=9\n# 主控手写审查\n")
    write(r, "_tmp/factory/lr1/brief.md", brief)
    pump.plan_checks(r, {"author_engine": {"lr1": "zcode"}, "rounds": {}, "checks": {}}, "lr1", "lr1", {"out": ""}, wt)
    rb = read(r, ".factory/queue/lr1-审查/brief.md")
    chk("资源：cpu=9 mem=9" in rb, "主控手写的 review.md 资源不应被 gen_brief 覆盖：%s" % rb[:200])


def test_push_fail_deterministic():
    def run_case(name, job, log_text, driver_text, retries0):
        r = repo("pf-" + name)
        wt = wt_new(r, job)
        commit(wt, job, "src/a.py", "def a(): return 2\n")
        author_brief(r, job)
        write(r, ".factory/config", "FAC_UI=no\n")
        outd = os.path.join(r, "_tmp", "factory", job, "out-engb")
        write(outd, "rc", "1\n")
        if driver_text is not None:
            write(outd, "driver-push.log", driver_text)
        if log_text is not None:
            write(r, ".factory/pump/%s.log" % job, log_text)
        brief_text = read(r, "_tmp/factory/%s/brief.md" % job)
        st = pump.load_state(r)
        st.setdefault("inflight", {})[job] = {"pid": 0, "engine": "engb", "role": "作者", "started": time.time() - 3,
                                              "worktree": wt, "recovered": False, "log_offset": 0,
                                              "brief_hash": pump.brief_hash(brief_text)}
        st["env_retries"] = dict(retries0)
        evfile = os.path.join(r, ".factory", "pump", "events.jsonl")
        before = len(read(r, ".factory/pump/events.jsonl").splitlines()) if os.path.exists(evfile) else 0
        woke = None
        try:
            pump.finalize_one(r, st, job, {}, step_mode=True)
        except pump.Wake as w:
            woke = w
        chk(woke is not None, "{}：确定性推送失败应立即叫醒".format(name))
        chk(woke.level == "suspend" and woke.job == job, "{}：应 suspend 挂起这件：{} {}".format(name, woke.level, woke.job))
        chk("scripts/foo.py:42" in woke.action and ".factory/sanitize-allow" in woke.action and "# fac-sanitize-ok" in woke.action,
            "{}：叫醒正文应带命中行与修复指引：{}".format(name, woke.action))
        chk(st.get("env_retries", {}) == retries0, "{}：env_retries 不应递增：{}".format(name, st.get("env_retries")))
        chk(os.path.isfile(os.path.join(r, ".factory", "queue", job, "brief.md")), "{}：任务书应放回队列".format(name))
        lines = read(r, ".factory/pump/events.jsonl").splitlines() if os.path.exists(evfile) else []
        chk(len(lines) == before + 1, "{}：应只写 1 条叫醒，实际 {} 条".format(name, len(lines) - before))
        chk("scripts/foo.py:42" in lines[-1] and ".factory/sanitize-allow" in lines[-1], "{}：事件应带命中行与白名单提示".format(name))

    hit = "推送必败：脱敏扫描命中敏感内容，没往外推\n敏感内容：scripts/foo.py:42: token/API key\n"
    run_case("pumplog", "pl1", hit, None, {"pl1": 1})
    run_case("driverlog", "dl1", "收：远程推送阶段失败\n", hit, {"dl1": 0})

    # 反向：普通非确定性环境失败仍按原逻辑自动重试一次，不 suspend 叫醒
    r = repo("pf-normal")
    wt = wt_new(r, "nf1")
    commit(wt, "nf1", "src/a.py", "def a(): return 2\n")
    author_brief(r, "nf1")
    write(r, ".factory/config", "FAC_UI=no\n")
    outd = os.path.join(r, "_tmp", "factory", "nf1", "out-engb")
    write(outd, "rc", "1\n")
    write(outd, "stdout.txt", "开始处理\n")
    write(r, ".factory/pump/nf1.log", "收：临时连接中断\n")
    st = pump.load_state(r)
    st.setdefault("inflight", {})["nf1"] = {"pid": 0, "engine": "engb", "role": "作者", "started": time.time() - 3,
                                            "worktree": wt, "recovered": False, "log_offset": 0,
                                            "brief_hash": pump.brief_hash(read(r, "_tmp/factory/nf1/brief.md"))}
    st["env_retries"] = {}
    woke = None
    try:
        pump.finalize_one(r, st, "nf1", {}, step_mode=True)
    except pump.Wake as w:
        woke = w
    chk(woke is None, "普通环境失败不应 suspend 叫醒：{} {}".format(getattr(woke, "reason", ""), getattr(woke, "action", "")))
    chk((st.get("env_retries") or {}).get("nf1") == 1, "普通环境失败仍应自动重试记 1 次：{}".format(st.get("env_retries")))
    chk(os.path.isfile(os.path.join(r, ".factory", "queue", "nf1", "brief.md")), "普通环境失败任务书应回队")


{"focus": test_focus, "rounds": test_rounds, "metrics": test_metrics, "review": test_review, "summary": test_summary, "crithead": test_criteria_heading, "tmo": test_tmo, "decouple": test_decouple, "ci_log": test_ci_log, "ci_fail_excerpt": test_ci_fail_excerpt, "ci_fail_markers": test_ci_fail_markers, "ci_cancel": test_ci_cancel, "envfail": test_envfail_guard, "ci_local_log": test_ci_local_log, "ci_cleanup": test_ci_cleanup, "ci_timeout_cancel": test_ci_timeout_cancel, "session_reuse": test_session_reuse, "stop_signals": test_stop_signals, "incr_timeout_batch": test_incr_timeout_batch, "gate_sig_paths": test_gate_sig_paths, "prune_ready_superseded": test_prune_ready_superseded, "plan_checks_ci_stale": test_plan_checks_ci_stale, "plan_checks_group": test_plan_checks_group_kill, "light_resources": test_light_resources, "push_fail": test_push_fail_deterministic}[MODE]()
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
ac_run ci_fail_excerpt; he=$?
ac_run ci_fail_markers; hem=$?
ac_run ci_cancel; i=$?
ac_run envfail; j=$?
ac_run ci_local_log; j2=$?
ac_run ci_cleanup; j3=$?
ac_run ci_timeout_cancel; j4=$?
ac_run session_reuse; j5=$?
ac_run stop_signals; j7=$?
ac_run incr_timeout_batch; j6=$?
ac_run gate_sig_paths; gs=$?
ac_run prune_ready_superseded; pr=$?
ac_run plan_checks_ci_stale; pcs=$?
ac_run plan_checks_group; pcg=$?
ac_run light_resources; lr=$?
ac_run push_fail; pfu=$?
ok "增量验收首轮聚焦（FAC_INCR_ACCEPT=auto 的非核心小改动）：列出「增量验收范围（仅单件首轮，合批/发版仍跑全量走查）」、规则∪作者 extra_features 命中条目、most_likely_to_break 高风险点、1 条相邻回归路径，并标明其余无关地图行本轮跳过；负向：FAC_INCR_ACCEPT=off 回到原全量验收文案、核心改动退回完整全量并写明原因" $a
ok "返工验收分级：第 2 轮聚焦「上一轮失败/阻断项 ∪ 本轮新改动影响面」，第 3 轮自动扩回完整单件全量验收并明确标出原因" $b
ok "单件验收收尾写入 _tmp/factory/metrics-incremental.jsonl：kind=accept、job、sha、mode、round、wall_s、result 齐全" $c
ok "审满 2 轮后返工交活：plan_checks 将审查标 SKIP（已审满上限，由独立验收复验上一轮阻断项）不入队卡死，独立验收通过自动收束为可以合了；负向：未满 1 轮、FAC_EXTRA_REVIEW 设置、主控手写 review.md 均照常排审查且手写优先" $d
ok "审查/验收任务书内嵌作者交付摘要（优先 result.json 判定/摘要，其次 stdout.txt 尾部去敏摘录≤1200 字符、走 safe_text 不含密钥），保留作者报告在 <out>，作者 ## 判据 与全部改动文件（65 个）完整内嵌" $e
ok "模板标题 ## 判据（逐条编号；验法：测试/人看）及补充说明行完整进入 gen_brief 生成的审查/验收任务书，不带判据节之后的无关正文" $e2
ok "自动生成的验收任务书时限保底 ≥45 分钟（作者 25 分钟→45、审查照旧 25；FAC_ACCEPT_MIN_TMO 环境变量 60 与项目 .factory/config 50 都能覆盖，作者 90→90，上限 180）" $f
ok "FAC_INCR_CI 与 FAC_INCR_ACCEPT 解耦：FAC_INCR_CI=off 只让 CI 全量、单件验收照走增量，FAC_INCR_ACCEPT=off 只让验收全量、CI 照走增量；项目 .factory/config 写 FAC_INCR_CI/FAC_INCR_ACCEPT/FAC_ACCEPT_MIN_TMO/FAC_TEST_ACCOUNT 都生效且登记在 PROJECT_KEYS" $g
ok "CI FAIL 留证：out-ci/ci.log 落盘非空含失败作业名、退出状态和末尾日志，result.json 与 why/notes 附 ci.log 路径，临时检查分支清理干净" $h
ok "CI 失败日志关键摘录：埋入 250 行之前的没过/GHA error 标记/Traceback 等仍保留、总行数<=160、0 failed/0 errors 不误收、空/短日志回退末 100 行" $he
ok "CI 失败行识别与分桶：离结尾 250 行的 -- ac <模式> -- 转储块头、没过：<详情>、ValueError 等末行异常进摘录；53 行短日志整份保留、不比旧版少看；=== 10 failed, 30 passed === 进而 FAIL: 0 failed、GHA error 标记 0 errors 不进；通过行带 GHA error 标记/异常字样不误判；GHA <job> 前缀靠剥前缀认出过/没过；3 作业各 30 条失败超预算按作业轮转都留代表行并写明「另有 N 行失败摘录省略」" $hem
ok "CI 早停释放槽位：审查先判 FAIL 早停 SKIP 时同步调用 gh run cancel <run_id>，不重跑" $i
ok "作者 envfail 拉回失败护栏：不派下游审查/验收，任务书放回队列并记明拉回失败原因待恢复" $j
ok "本地增量 CI / FAC_CHECK 失败不写空 ci.log、why/notes 不指向它，只留 check.log" $j2
ok "CI 临时分支清理：foo 只删本次分支与 8 位提交号残留，不误删兄弟活 ci/foo-1-<sha> 分支" $j3
ok "CI 等待超时收 ENV：先同步尽力 gh run cancel <rid> 再删临时分支收尾" $j4
ok "E4/E5 会话复用：默认 rework 且 warm 默认严格关闭、FAC_SESSION_REUSE=off 恒冷启动；TTL/上下文>55%/同会话连错2轮/最近10件一次过率跌破基线>5pp 三条硬熔断退回 cold；显式 warm 才进温工位池" $j5
ok "F3 停活信号：真 stopped_by_user（非 0 退出）正常回队且不增 env_retries；rc=0 正常交活时伪造空/带字 stopped_by_user 不触发回队；handover stopped / rc=143 信号停活不增 consecutive_errors，普通失败照增" $j7
ok "新38：INCR_TIMEOUT_S=1800，本地增量 CI 超时判 ENV 并写明「本地增量 CI 超时，非代码失败」、指标写非零 est_saved_s；该合一批按待合集合 15 分钟去重、新件或超时后再提醒" $j6
ok "gate_sig 双路径：<thing>/premise.md 与 <job>/premise.md 任一处补上或修改都立即变更签名（同活去重不重复）" $gs
ok "prune_ready 清理已合独立重验与发版审查残留：foo-reacc/foo-recheck/foo-acc2/foo-验收 与 rel-* 随归属活已合或无工作树划掉，未合 bar-reacc、仍有 _tmp/wt-<job> 的 baz-reacc 与 rel-keep 保留" $pr
ok "plan_checks 清理旧 SHA 残留 CI：先取消旧 ci.json 的 run_id，对仍在本活 inflight[ci_job] 的本地 pid 温和 SIGTERM（校验启动时间，不误杀非本活），清 inflight/陈旧 ci.json/fac-rc 并保持新轮 CI 可启" $pcs
ok "plan_checks 按进程组终止旧 SHA CI 整棵进程树：bash -c 外壳与写标记子进程 SIGTERM/SIGKILL 后双双退出且子进程不再写入，清 inflight/ci.json/.fac-rc（负向：只杀外壳时子进程继续写、就红）" $pcg
ok "gen_brief 轻量资源档：作者任务书写 资源：cpu=2 mem=4 时，审查→cpu=0.5 mem=1，无界面验收→cpu=1 mem=2，有界面验收/走查→cpu=1.5 mem=3；主控手写的 review.md 资源不被覆盖（负向：照抄作者重档或覆盖手写就红）" $lr
ok "确定性推送失败立即叫醒不重试：泵日志或 driver-push.log 出现 推送必败：脱敏扫描命中敏感内容 + scripts/foo.py:42 命中行时，1 次即 suspend 叫醒、env_retries 不递增、叫醒含命中行与 .factory/sanitize-allow / # fac-sanitize-ok 指引；普通环境失败仍自动重试记 1 次（负向：当环境失败空转重派或不叫醒就红）" $pfu

# 新：fac health 顶部巡检告警摘要（高优告警/待确认草稿各 1 行，无告警零额外行）
HF="$T/hhealth"; mkdir -p "$HF/patrol/issue-drafts"
FAKE_MAIN=success TMPDIR="$T" FAC_HOME="$HF" bash "$F" health > "$T/hd-empty" 2>&1; he=$?
printf '{"alerts":[{"level":"low","title":"低优"}]}' > "$HF/patrol/alerts.json"
printf '{"status":"sent"}' > "$HF/patrol/issue-drafts/s.json"
FAKE_MAIN=success TMPDIR="$T" FAC_HOME="$HF" bash "$F" health > "$T/hd-quiet" 2>&1; hq=$?
cmp -s "$T/hd-empty" "$T/hd-quiet"; hc=$?
printf '{"alerts":[{"level":"high","project":"p","kind":"卡住","title":"卡住了"}]}' > "$HF/patrol/alerts.json"
FAKE_MAIN=success TMPDIR="$T" FAC_HOME="$HF" bash "$F" health > "$T/hd-hi" 2>&1; hh=$?
hn="$(grep -c '巡检告警 1 条' "$T/hd-hi")"
printf '{"status":"draft","body":"SECRET-BODY"}' > "$HF/patrol/issue-drafts/d.json"
printf '{"alerts":[{"level":"low","title":"低优"}]}' > "$HF/patrol/alerts.json"
FAKE_MAIN=success TMPDIR="$T" FAC_HOME="$HF" bash "$F" health > "$T/hd-dr" 2>&1; hd=$?
has "$(cat "$T/hd-dr")" 'issue-report list' && ! has "$(cat "$T/hd-dr")" 'SECRET-BODY'; hg=$?
[ "$he" = 0 ] && [ "$hq" = 0 ] && [ "$hc" = 0 ] && [ "$hh" = 0 ] && [ "$hn" = 1 ] && [ "$hd" = 0 ] && [ "$hg" = 0 ]
ok "fac health 顶部巡检告警摘要：缺文件/低优/已发送草稿零额外行，高优告警输出 1 行巡检告警，待确认草稿输出含 issue-report list 的 1 行且不泄正文（负向：多输出或漏告警就红）" $?

# 新：PT1/PT2 真脚本端到端（临时 FAC_HOME 真调 fac patrol / issue-report / health）
AC_E2E="$T/ac-e2e"; mkdir -p "$AC_E2E/home" "$AC_E2E/cf/dispatch"
printf '999999 bogus 1\n' > "$AC_E2E/cf/dispatch/alive"
HOME="$AC_E2E/home" FAC_HOME="$AC_E2E/cf" bash "$F" patrol --once --json > "$T/ac-patrol.json" 2> "$T/ac-patrol.err"; p1=$?
HOME="$AC_E2E/home" FAC_HOME="$AC_E2E/cf" bash "$F" patrol --once --quiet > /dev/null 2>&1; p2=$?
cat > "$T/ac-tb.txt" <<'E2ETB'
Traceback (most recent call last):
  File "scripts/pump.py", line 42, in run
    tick()
AssertionError: boom
E2ETB
HOME="$AC_E2E/home" FAC_HOME="$AC_E2E/cf" FAC_AUTO_ISSUE=off bash "$F" issue-report record --source scripts/pump.py --error "$(cat "$T/ac-tb.txt")" > "$T/ac-rec.out" 2>&1; p3=$?
HOME="$AC_E2E/home" FAC_HOME="$AC_E2E/cf" bash "$F" issue-report list --json > "$T/ac-list.json" 2> "$T/ac-list.err"; p4=$?
python3 - "$T/ac-patrol.json" "$T/ac-list.json" "$AC_E2E/cf" <<'PYAC'
import glob, json, os, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
assert isinstance(p.get("alerts"), list) and p["alerts"], p
a = p["alerts"][0]
assert a.get("level") == "high" and all(a.get(k) for k in ("title", "detail", "action", "message")), a
l = json.load(open(sys.argv[2], encoding="utf-8"))
assert l.get("pending") == 1 and len(l.get("drafts") or []) == 1, l
d = os.path.join(sys.argv[3], "patrol", "issue-drafts")
drafts = [f for f in glob.glob(os.path.join(d, "*.json")) if json.load(open(f, encoding="utf-8")).get("status") == "draft"]
assert len(drafts) == 1, drafts
PYAC
p5=$?
FAKE_MAIN=success TMPDIR="$T" HOME="$AC_E2E/home" FAC_HOME="$AC_E2E/cf" bash "$F" health > "$T/ac-health.out" 2>&1; p6=$?
has "$(cat "$T/ac-health.out")" '巡检告警 1 条' && has "$(cat "$T/ac-health.out")" 'fac patrol' && has "$(cat "$T/ac-health.out")" '待确认的工厂 Bug 草稿 1 条' && has "$(cat "$T/ac-health.out")" 'fac issue-report list'; p7=$?
[ "$p1" = 0 ] && [ "$p2" = 0 ] && [ "$p3" = 0 ] && [ "$p4" = 0 ] && [ "$p5" = 0 ] && [ "$p6" = 0 ] && [ "$p7" = 0 ]
ok "PT1/PT2 真脚本端到端：临时 FAC_HOME 真调 fac patrol --once --json、fac issue-report record/list --json、fac health；告警含 title/detail/action/message，草稿数 status==draft 与 issue-report list 一致，health 顶部提示含 fac patrol / fac issue-report list（负向：真脚本退出非 0 或字段/计数对不上就红）" $?

# 新：fac said --reviewed 在 Claude/Codex 下都能确认，非正整数参数清晰报错退 2
rm -f _tmp/factory/last-said
bash "$F" said --reviewed > "$T/sr1" 2>&1; sr1=$?
c1=1; [ "$sr1" = 0 ] && [ -s _tmp/factory/last-said ] && has "$(cat "$T/sr1")" '已记下' && ! has "$(cat "$T/sr1")" 'Traceback' && c1=0
rm -f _tmp/factory/last-said
FAC_LEAD=codex bash "$F" said --reviewed > "$T/sr2" 2>&1; sr2=$?
c2=1; [ "$sr2" = 0 ] && [ -s _tmp/factory/last-said ] && has "$(cat "$T/sr2")" '已记下' && c2=0
rm -f _tmp/factory/last-said
FAC_LEAD=codex bash "$F" said > "$T/sr3" 2>&1; sr3=$?
c3=1; [ "$sr3" != 0 ] && [ ! -e _tmp/factory/last-said ] && has "$(cat "$T/sr3")" '--reviewed' && c3=0
rm -f _tmp/factory/last-said
bash "$F" said 0 > "$T/sr4a" 2>&1; sr4a=$?
bash "$F" said abc > "$T/sr4b" 2>&1; sr4b=$?
bash "$F" said --bogus > "$T/sr4c" 2>&1; sr4c=$?
c4=1; [ "$sr4a" = 2 ] && [ "$sr4b" = 2 ] && [ "$sr4c" = 2 ] && [ ! -e _tmp/factory/last-said ] && has "$(cat "$T/sr4a")" '正整数' && has "$(cat "$T/sr4b")" '正整数' && has "$(cat "$T/sr4c")" '正整数' && c4=0
[ "$c1" = 0 ] && [ "$c2" = 0 ] && [ "$c3" = 0 ] && [ "$c4" = 0 ]
ok "fac said --reviewed：Claude 与 Codex 主管下都直接写 last-said、打印确认并退出 0，不再把 --reviewed 传给 audit.py 崩溃；Codex 裸 said 仍拒绝；0/非数字/--bogus 等非正整数参数给清晰用法错误退 2 且不写 last-said（负向：崩溃、误写或退 0 就红）" $?

# 排队超时没派出去的验收不往 accepts.tsv 追加失败行（工人压根没启动）；工人真跑过的失败、NOT_VERIFIED 照常记
# （负向核对：不看 envfail 一律记，正向那条红；没派出去也记成“没结论”，负向那条红）
acq() {
  local tag="$1"; shift
  bash "$F" wt "accq-$tag" >/dev/null 2>&1 || return 1
  echo "$tag" > "_tmp/wt-accq-$tag/accqw"; git -C "_tmp/wt-accq-$tag" add -A; git -C "_tmp/wt-accq-$tag" commit -qm "accq $tag" || return 1
  mkdir -p "_tmp/factory/accq-$tag"
  printf '# 验收\n资源：%s。\n需要：无界面\n## 照样要能用的\n没有收紧\n' "${ACCQ_RES:-cpu=0.1 mem=0.1}" > "_tmp/factory/accq-$tag/brief.md"
  FAC_AUTHOR=engb bash "$F" accept "accq-$tag" "$@" "_tmp/wt-accq-$tag" 60 > "$T/accq-$tag.out" 2>&1
}
rows() { LC_ALL=C awk -F'\t' -v j="accq-$1" '$7==j{c++}END{print c+0}' _tmp/factory/accepts.tsv 2>/dev/null || echo 0; }
# ① 正向：本机满载、试放退 75、envfail 写“排队超时没派出去”：不追加新行，但 envfail 和单件记录照留
n0="$(rows notsent)"
( unset FAC_NO_QUEUE; FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.1" FAC_QUEUE_MAX=0 FAC_QUEUE_POLL=0.2 ACCQ_RES="cpu=4 mem=1" FAKE_VERDICT=VERIFIED acq notsent enga ); e=$?; n1="$(rows notsent)"
[ "$e" = 1 ] && [ "$n0" = "$n1" ] && [ -s _tmp/factory/accq-notsent/out-enga/envfail ] && [ -f _tmp/factory/accq-notsent/accept.tsv ] && [ "$(cat _tmp/factory/accq-notsent/out-enga/rc)" = 75 ]; a=$?
# ② 负向：工人真跑过、交了 NOT_VERIFIED：照常追加一行，结论原样
n2="$(rows realfail)"
( FAKE_VERDICT=NOT_VERIFIED acq realfail enga )
e=$?; n3="$(rows realfail)"
[ "$e" = 1 ] && [ "$n3" = $((n2 + 1)) ] && LC_ALL=C awk -F'\t' -v j=accq-realfail '$7==j{last=$5 FS $6}END{exit !(last=="NOT_VERIFIED" FS "")}' _tmp/factory/accepts.tsv; b=$?
# ③ 负向：工人真启动过、跑了但失败（退出 1），没有“没派出去”的 envfail：照常追加
n4="$(rows crash75)"
( FAKE_VERDICT=VERIFIED FAKE_RC=1 acq crash75 enga )
e=$?; n5="$(rows crash75)"
[ "$n5" = $((n4 + 1)) ]; c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?; [ $r = 0 ] || { echo "--accq a=$a b=$b c=$c e=$e n=$n0/$n1/$n2/$n3/$n4/$n5--"; LC_ALL=C awk -F'\t' '$7 ~ /^accq-/{print $5, $6, $7}' _tmp/factory/accepts.tsv 2>/dev/null; tail -5 "$T/accq-notsent.out" "$T/accq-realfail.out" "$T/accq-crash75.out" 2>/dev/null | cut -c1-240; }
ok "排队超时没派出去的验收不记 accepts.tsv（envfail、单件记录照留）；工人真跑过的 NOT_VERIFIED 和启动后失败的照常记（负向）" $r
