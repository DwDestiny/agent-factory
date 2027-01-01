echo "== 结果表（本机、远程、沙箱都是假工人；不改真服务）"
CF="$HOME/.config/factory"; cd "$T/r" || exit 2
rm -rf "$CF/leases" "$CF/probe" "$CF/dispatch" .factory/queue .factory/pump; rm -f "$CF/places" "$CF/migrate" "$CF/policy" "$CF/ext/remote.sh"
export FAC_ENGINES="zcode enga engb"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory

# f1. 判据语法只在 forms.py 一份：两种行首都认，缩进/别的种类不认；重复编号同一处报错。fac 只调 forms.py，不另写一份解析
#     （负向核对：缩进的 A3、种类写错的 A4 也认，rows 变长，红；fac 里再写解析正则，红）
python3 - "$H" <<'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import forms
text = 'A1 [测试] python3 -c "print(1)" → 退出 0\n- A2 [界面] 打开页面看按钮 → 按钮显示\n  A3 [测试] 缩进的不算 → 不算\nA4 [别的] 种类不对 → 不算\n'
rows = forms.parse_criteria_text(text)
assert [r["id"] for r in rows] == ["A1", "A2"], rows
assert rows[0]["kind"] == "测试" and rows[0]["how"] == 'python3 -c "print(1)"' and rows[0]["expect"] == "退出 0"
assert rows[1]["kind"] == "界面" and rows[1]["line"] == 2
assert forms.parse_criteria_text('前言\n没有判据\n') == []
assert forms.command_depends_tmp('bash _tmp/helper.sh', '/w')
assert forms.command_depends_tmp('python3 ./_tmp/helper.py', '/w')
assert forms.command_depends_tmp('bash /w/_tmp/helper.sh', '/w')
assert forms.command_depends_tmp('cd _tmp && bash helper.sh', '/w')
assert forms.command_depends_tmp('cd _tmp&&bash helper.sh', '/w')
assert forms.command_depends_tmp('bash -c "cat _tmp/x"', '/w')
assert forms.command_depends_tmp('echo x 2>_tmp/log', '/w')
assert forms.command_depends_tmp('python3 -c \'open("_tmp/x")\'', '/w')
assert forms.command_depends_tmp('bash /w/_tmp/wt/_tmp/helper.sh', '/w/_tmp/wt')
assert not forms.command_depends_tmp('printf not_tmp/helper.sh', '/w')
assert not forms.command_depends_tmp('python3 /w/_tmp/wt/tests/test_x.py', '/w/_tmp/wt')
assert not forms.command_depends_tmp('true', '/w')
try:
    forms.parse_criteria_text('A1 [测试] x → y\n- A1 [界面] x → y\n')
    raise AssertionError('重复编号没报')
except ValueError as e:
    assert 'A1' in str(e) and '第 1 行' in str(e) and '第 2 行' in str(e), e
fac = open(sys.argv[1] + "/scripts/fac", encoding="utf-8").read()
assert 'CRITERION_RE' not in fac and 'parse_criteria_text' not in fac
PY
ok "判据语法只在 forms.py 一份：两种行首认、缩进和错种类不认、重复编号同一处报" $?

# f1b. #111：判据 → 两侧允许 0 个或多个水平空白（中文标点紧贴、完全无空格都认）；
#      空做法、空期望、错类型 [实测]、漏 → 必报解析错，且箭头两侧的空白不吃换行
python3 - "$H" <<'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import forms
text = (
    "## 判据\n"
    "- A1 [界面] 启动隔离服务（1280 与 390）→ 0 报错\n"
    "A2 [测试] 做法→期望\n"
    "- A3 [测试] 做法\t→\t期望\n"
)
rows = forms.parse_criteria_text(text)
assert [r["id"] for r in rows] == ["A1", "A2", "A3"], rows
assert rows[0]["how"] == "启动隔离服务（1280 与 390）" and rows[0]["expect"] == "0 报错", rows[0]
assert rows[1]["how"] == "做法" and rows[1]["expect"] == "期望", rows[1]
assert rows[2]["how"] == "做法" and rows[2]["expect"] == "期望", rows[2]
assert forms.criteria_parse_errors(text) == [], forms.criteria_parse_errors(text)
bad = (
    "## 判据\n"
    "- A1 [测试] → 期望\n"
    "- A2 [测试] 做法 → \n"
    "- A3 [实测] 做法 → 期望\n"
    "- A4 [测试] 做法 期望\n"
)
errs = forms.criteria_parse_errors(bad)
assert len(errs) == 4 and all("第 %d 行" % n in e and "A%d" % (n - 1) in e for n, e in zip(range(2, 6), errs)), errs
assert any("空做法" in e for e in errs) and any("空期望" in e for e in errs), errs
assert any("实测" in e or "五类" in e for e in errs), errs
assert any("缺少「→」" in e for e in errs), errs
assert forms.parse_criteria_text("A1 [测试] 做法\n→ 期望\n") == []
assert forms.parse_criteria_text("A1 [测试] 做法 →\n期望\n") == []
PY
ok "#111 判据 → 两侧空格容错（中文标点紧贴、无空格也解析）且空做法/空期望/错类型/漏 → 必报解析错" $?

# 本节的替身工人：按活名走正路、坏路、只提交不交表、远程路。每条命令的失败先写进 out，不让工人自己提前失败——那样测的是 fac 不是 form
cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
set -u
job="$(basename "$(dirname "$3")")"
cd "$1" || exit 2
mkdir -p "$3"
case "$job" in
  fok)
    command -v form > "$3/formpath" || exit 8
    echo "作者改动 $RANDOM" >> fokw; git add fokw; git commit -qm 'fok 作者改动' || exit 8
    form check A1 -- python3 -c 'print(1)' > "$3/fcheck.log" 2>&1 || exit 9
    printf '按钮显示\n' > _tmp/evidence/a2.txt
    form item A2 PASS --got '按钮显示' --evidence _tmp/evidence/a2.txt > "$3/fitem.log" 2>&1 || exit 9
    printf '人看记录\n' > _tmp/evidence/a3.txt
    form item A3 PASS --got '人也看过' --evidence _tmp/evidence/a3.txt > "$3/fitem3.log" 2>&1 || exit 9
    form submit PASS --why '三条都过' > "$3/fsubmit.log" 2>&1 || exit 9 ;;
  noform)
    echo "只提交 $RANDOM" >> noformw; git add noformw; git commit -qm 'noform 作者改动' || exit 8 ;;
  tamper)
    form check A1 -- false >/dev/null 2>&1
    printf '看过\n' > _tmp/evidence/a2.txt
    form item A2 PASS --got '看过' --evidence _tmp/evidence/a2.txt >/dev/null 2>&1
    printf '人看记录\n' > _tmp/evidence/a3.txt
    form item A3 PASS --got '看过' --evidence _tmp/evidence/a3.txt >/dev/null 2>&1
    form submit FAIL --why 'A1 没过' >/dev/null 2>&1 || exit 9
    python3 - <<'PYT'
import json
p = '_tmp/evidence/result.json'
x = json.load(open(p, encoding='utf-8'))
x['status'] = 'PASS'
for it in x.get('items', []): it['status'] = 'PASS'
open(p, 'w', encoding='utf-8').write(json.dumps(x, ensure_ascii=False, indent=2) + '\n')
PYT
    ;;
  unicode)
    form check A1 -- python3 -c $'import os\nos.write(1,b"x"*70000+b"\\xff"+"中文\\"q\\"\\n".encode())' > "$3/fcheck.log" 2>&1 || exit 9
    printf '截图\n' > _tmp/evidence/u2.txt
    form item A2 PASS --got $'看到“引号”\n第二行' --evidence _tmp/evidence/u2.txt > "$3/fitem.log" 2>&1 || exit 9
    printf '人看记录\n' > _tmp/evidence/u3.txt
    form item A3 PASS --got '人看正常' --evidence _tmp/evidence/u3.txt >/dev/null 2>&1 || exit 9
    form finding F1 --criterion A2 --severity 轻 --category 文案 --where '页面/首页' --what $'文案有句“引号”\n第二行' --expect '不改结论' > "$3/ffinding.log" 2>&1 || exit 9
    form submit PASS --why $'为什么带“引号”\n第二行' > "$3/fsubmit.log" 2>&1 || exit 9 ;;
  rform)
    command -v form > "$3/formpath" || exit 8
    echo "远程改动 $RANDOM" >> rformw; git add rformw; git commit -qm 'rform 远程改动' || exit 8
    form check A1 -- python3 -c 'print(7)' > "$3/fcheck.log" 2>&1 || exit 9
    form submit PASS --why '远程一条过' > "$3/fsubmit.log" 2>&1 || exit 9 ;;
esac
printf '报告\n' > "$3/stdout.txt"
echo 0 > "$3/rc"
exit 0
E
chmod +x "$EN/zcode"

# f2. A1 本机正路端到端：任务书里的三条判据进运行时任务书，form/form.json 送到工作树；工人逐条填、提交；
#     主控收 result.json，提交号/改的文件以主控 git 为准，机器记录的退出码、输出末尾、证据路径都在
#     （负向核对：脚本没送到，formpath 空，红；主控不重核提交号，断言 commit 红；少一条 item，valid 不真，红）
mk fokw seed
mkdir -p _tmp/factory/fok
cat > _tmp/factory/fok/brief.md <<'E'
# 作者活
资源：cpu=0.1 mem=0.1。

A1 [测试] python3 -c "print(1)" → 退出 0
A2 [界面] 打开页面看按钮 → 按钮显示
- A3 [人看] 人工看一遍 → 没别扭
E
FAC_LOCAL_RUN=on bash "$F" run zcode fok _tmp/wt-fokw 60 作者 > "$T/fok.out" 2>&1; a=$?
python3 - "$PWD" <<'PY'
import json, os, subprocess, sys
root = sys.argv[1]
out = os.path.join(root, '_tmp/factory/fok/out-zcode')
wt = os.path.join(root, '_tmp/wt-fokw')
x = json.load(open(os.path.join(out, 'result.json'), encoding='utf-8'))
head = subprocess.check_output(['git', '-C', wt, 'rev-parse', 'HEAD'], text=True).strip()
assert x['source'] == 'form' and x['valid'] is True and x['status'] == 'PASS', x
assert x['job'] == 'fok' and x['step'] == 'build' and x['commit'] == head and x['controller']['commit'] == head
assert 'fokw' in x['files'], x['files']
assert len(x['items']) == 3 and [i['status'] for i in x['items']] == ['PASS', 'PASS', 'PASS']
a1 = x['items'][0]
assert a1['check']['exit_code'] == 0 and '1' in a1['check']['output_tail'] and a1['check']['duration_seconds'] >= 0
for it in x['items']:
    ep = it.get('evidence') or it.get('check', {}).get('log')
    assert ep and os.path.exists(os.path.join(wt, ep)), (it, ep)
runbrief = open(os.path.join(root, '_tmp/factory/fok/brief.run.md'), encoding='utf-8').read()
assert '## 结果表' in runbrief and 'form check A1 --' in runbrief
nd = os.path.join(wt, '_tmp/notes/fok-zcode')
assert os.path.exists(os.path.join(nd, 'form')) and os.path.exists(os.path.join(nd, 'forms.py')) and os.path.exists(os.path.join(nd, 'form.json'))
fp = open(os.path.join(out, 'formpath'), encoding='utf-8').read()
assert '/_tmp/bin/form' in fp, fp
PY
b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--fok rc=$a 核=$b--"; tail -25 "$T/fok.out" | cut -c1-240; cat _tmp/factory/fok/out-zcode/fsubmit.log 2>/dev/null; cat _tmp/factory/fok/out-zcode/form-collect.log 2>/dev/null; }
ok "A1 本机端到端：脚本和判据送到、工人逐条填、主控 git 重核、三份证据链回 result.json" $r

# f2b. 新1/新25/新80/新76：工人 stdout 0 字节或全空白时，哪怕工作树里残留了能通过复核的 result.json，collect 也必须标 valid=false
#      并写明“工人 stdout 为空，未产生有效本轮交付”；同目录 stdout.txt 不存在或有真内容、显式 --stdout 有真内容时照旧有效。
#      没交结果表的空输出轮不许被 --prose-verdict 或 mark-prose 翻成散文兜底；非空合法散文照旧能落 prose
#      另含括号/标点散文结论与 rc=75/not-sent/envfail 未派出强制 source=none/valid=false 的回归（负向核对见块内）
#      （负向核对：不看 stdout 或只看 0 字节不看全空白，empty/blank 两条 valid 仍 true，红；把无 stdout 也判 invalid，none 那条红；
#       空输出还落 prose，prose-empty/prose-blank/mark-prose 断言红）
python3 - "$H" "$PWD" <<'PYF2B'
import json, os, shutil, subprocess, sys
H, root = sys.argv[1:3]
wt = os.path.join(root, "_tmp", "wt-fokw")
raw = json.load(open(os.path.join(wt, "_tmp", "evidence", "result.json"), encoding="utf-8"))
brief = os.path.join(root, "_tmp", "factory", "fok", "brief.md")
box = os.path.join(root, "_tmp", "form-stdout-cases")
shutil.rmtree(box, ignore_errors=True)
os.makedirs(box)
def collect(name, content, explicit=False, prose=False):
    outd = os.path.join(box, name)
    os.makedirs(outd)
    if content is not None:
        open(os.path.join(outd, "stdout.txt"), "wb").write(content)
    cmd = ["python3", os.path.join(H, "scripts", "forms.py"), "collect", "--job", raw["job"], "--step", raw["step"],
           "--round", raw["round"], "--out", os.path.join(outd, "result.json"), "--brief", brief,
           "--worktree", wt, "--base", "origin/main", "--worker-rc", "0"]
    if explicit:
        ext = os.path.join(box, name + "-explicit-empty")
        open(ext, "wb").write(b"")
        cmd += ["--stdout", ext]
    if prose:
        cmd += ["--prose-verdict", "YES"]
    p = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert p.returncode == 0, (name, p.returncode, p.stdout)
    return json.load(open(os.path.join(outd, "result.json"), encoding="utf-8")), p.stdout
none, nout = collect("none", None)
filled, fout = collect("filled", "报告\n".encode())
empty, eout = collect("empty", b"")
blank, bout = collect("blank", b" \n\t\r\n")
explicit, xout = collect("explicit", "有内容\n".encode(), explicit=True)
assert none["valid"] is True and none["errors"] == [], (none["valid"], none["errors"])
assert filled["valid"] is True and filled["errors"] == [], (filled["valid"], filled["errors"])
for name, x in (("empty", empty), ("blank", blank), ("explicit", explicit)):
    assert x["source"] == "form" and x["valid"] is False and x["status"] == "BLOCKED", (name, x["source"], x["valid"], x["status"], x["errors"])
    assert any("工人 stdout 为空，未产生有效本轮交付" in e for e in x["errors"]), (name, x["errors"])
assert "valid=false" in eout and "valid=false" in bout and "valid=false" in xout, (eout, bout, xout)

# 没有结果表时，空输出轮即使带 --prose-verdict YES 也只能 source=none/BLOCKED/valid=false；非空散文照旧 prose/PASS
try:
    os.unlink(os.path.join(wt, "_tmp", "evidence", "result.json"))
except FileNotFoundError:
    pass
prose_empty, _ = collect("prose-empty", b"", prose=True)
prose_blank, _ = collect("prose-blank", b" \n\t\r\n", prose=True)
prose_filled, _ = collect("prose-filled", "报告\n结论：YES\n".encode(), prose=True)
for name, x in (("prose-empty", prose_empty), ("prose-blank", prose_blank)):
    assert x["source"] == "none" and x["valid"] is False and x["status"] == "BLOCKED", (name, x)
    assert x["why"] == "工人输出为空（0B），未产生有效交付", (name, x["why"])
assert prose_filled["source"] == "prose" and prose_filled["valid"] is True and prose_filled["status"] == "PASS", prose_filled

# mark-prose 同样不许翻空输出；非空 stdout 的 source=none 照旧能按报告落 prose（旧兜底行为不变）
def mark(name):
    path = os.path.join(box, name, "result.json")
    p = subprocess.run(["python3", os.path.join(H, "scripts", "forms.py"), "mark-prose", path, "YES"],
                       text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert p.returncode == 0, (name, p.returncode, p.stdout)
    return json.load(open(path, encoding="utf-8"))
for name in ("prose-empty", "prose-blank"):
    x = mark(name)
    assert x["source"] == "none" and x["valid"] is False and x["status"] == "BLOCKED", (name, x)
    assert x["why"] == "工人输出为空（0B），未产生有效交付", (name, x["why"])
    assert sum(1 for e in x.get("errors", []) if isinstance(e, str) and "stdout 为空" in e) == 1, (name, x.get("errors"))
mark_filled, _ = collect("mark-filled", "报告\n结论：YES\n".encode())
assert mark_filled["source"] == "none" and mark_filled["valid"] is False and mark_filled["status"] == "BLOCKED", mark_filled
x = mark("mark-filled")
assert x["source"] == "prose" and x["valid"] is True and x["status"] == "PASS", x

# 散文括号/标点附注结论：结论：后接 PASS/YES/VERIFIED 等词及括号、逗号、星号附注照认；非结论词仍判不了
# （负向核对：退回旧版整行去符号后只认纯词，带括号的三条 verdict 变空/判不了，红；把非结论词也当 PASS，红）
sys.path.insert(0, os.path.join(H, "scripts"))
import forms
def prose(text):
    p = os.path.join(box, "prose-scan.txt")
    open(p, "w", encoding="utf-8").write(text)
    return forms.prose_conclusion(p)
for text, want_v in (("报告\n**结论：PASS**（5/5 判据通过）\n", "YES"),
                     ("报告\n结论：YES (0 findings)\n", "YES"),
                     ("报告\n结论：VERIFIED，全过\n", "YES"),
                     ("报告\n结论：还要再看看\n", "判不了")):
    r = prose(text)
    assert r["verdict"] == want_v and r["words"], (text, r)

# 结论词两侧的残余加粗/反引号不进 words（**结论：PASS**、结论：**PASS**、带括号附注、整行加粗），结论照认；
# 括号开头的（YES）含加粗写法仍保守判不了（负向核对：words 照旧取整段 val，前四条 words 带 ** 或 `，红；把（YES）也认成 YES，红）
for text, want_w in (("报告\n**结论：PASS**\n", "PASS"),
                     ("报告\n结论：**PASS**\n", "PASS"),
                     ("报告\n结论：**PASS**（已复核）\n", "PASS（已复核）"),
                     ("报告\n结论：`PASS`\n", "PASS"),
                     ("报告\n**结论：PASS（已核）**\n", "PASS（已核）")):
    r = prose(text)
    assert r["verdict"] == "YES" and r["words"] == want_w and "**" not in r["words"] and "`" not in r["words"], (text, r)
for text in ("报告\n结论：（YES）\n", "报告\n结论：**（YES）**\n"):
    r = prose(text)
    assert r["verdict"] == "判不了" and "（YES）" in r["words"], (text, r)

# 结果表 PASS 对散文 NO/FAIL/NOT_VERIFIED 照旧报冲突；括号 PASS 与表 PASS 零冲突
# （负向核对：括号附注没认成 PASS，零冲突三条变冲突，红；不认 FAIL/NOT_VERIFIED，冲突三条变 None，红）
for text in ("报告\n结论：NO\n", "报告\n结论：FAIL\n", "报告\n结论：NOT_VERIFIED\n"):
    c = forms.prose_conflict_for("PASS", prose(text))
    assert isinstance(c, dict) and c.get("table") == "PASS" and c.get("prose_verdict") == "NO", (text, c)
for text in ("报告\n**结论：PASS**（5/5 判据通过）\n", "报告\n结论：YES (0 findings)\n", "报告\n结论：VERIFIED，全过\n"):
    assert forms.prose_conflict_for("PASS", prose(text)) is None, text

# 未派出：rc=75 + --prose-verdict 判不了、not-sent、envfail（没派出去/排队超时）三路都强制 source=none/valid=false/BLOCKED，
# 不记工作树既有 commit/files，mark-prose 拒绝翻案
# （负向核对：保留 source=prose 豁免，这三路 source 变 prose/valid 变 true/commit/files 非空，红；
#   mark-prose 去掉未派出拦截，source 被改成 prose，红）
def collect_unlaunched(name, worker_rc=0, prose_verdict=None, not_sent=False, envfail=None):
    outd = os.path.join(box, name)
    os.makedirs(outd)
    if not_sent:
        open(os.path.join(outd, "not-sent"), "w").close()
    if envfail is not None:
        open(os.path.join(outd, "envfail"), "w", encoding="utf-8").write(envfail)
    cmd = ["python3", os.path.join(H, "scripts", "forms.py"), "collect", "--job", raw["job"], "--step", raw["step"],
           "--round", raw["round"], "--out", os.path.join(outd, "result.json"), "--brief", brief,
           "--worktree", wt, "--base", "origin/main", "--worker-rc", str(worker_rc)]
    if prose_verdict is not None:
        cmd += ["--prose-verdict", prose_verdict]
    p = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert p.returncode == 0, (name, p.returncode, p.stdout)
    return json.load(open(os.path.join(outd, "result.json"), encoding="utf-8"))
assert raw["commit"] and forms.changed_files(wt, "origin/main"), (raw.get("commit"), forms.changed_files(wt, "origin/main"))
cases = (("unlaunched-rc75", dict(worker_rc=75, prose_verdict="判不了")),
         ("unlaunched-notsent", dict(prose_verdict="判不了", not_sent=True)),
         ("unlaunched-envfail1", dict(prose_verdict="判不了", envfail="没派出去：驱动说这一轮没派出去\n")),
         ("unlaunched-envfail2", dict(prose_verdict="判不了", envfail="排队超时\n")))
for name, kw in cases:
    x = collect_unlaunched(name, **kw)
    assert x["source"] == "none" and x["valid"] is False and x["status"] == "BLOCKED", (name, x)
    assert x["commit"] == "" and x["files"] == [] and x["controller"]["commit"] == "" and x["controller"]["files"] == [], (name, x)
    assert any(isinstance(e, str) and ("没派出去" in e or "排队超时" in e) for e in x["errors"]), (name, x["errors"])
    y = mark(name)
    assert y["source"] == "none" and y["valid"] is False and y["status"] == "BLOCKED", (name, y)
    assert y["commit"] == "" and y["files"] == [], (name, y)
    assert any(isinstance(e, str) and ("没派出去" in e or "排队超时" in e) for e in y["errors"]), (name, y["errors"])
# 本轮有合法 form submit（source=form 且无 errors）时，未派出信号不覆盖它
# （负向核对：把合法 form 豁免也去掉，这条 source 变 none，红）
evp = os.path.join(wt, "_tmp", "evidence", "result.json")
open(evp, "w", encoding="utf-8").write(json.dumps(raw, ensure_ascii=False, indent=2) + "\n")
guard = collect_unlaunched("unlaunched-valid-form", worker_rc=75, prose_verdict="判不了")
assert guard["source"] == "form" and guard["valid"] is True and guard["status"] == "PASS", guard
os.unlink(evp)
PYF2B
ok "新1/新25/新80/新76 空 stdout 收口：0 字节/全空白 stdout 强制 valid=false；无表空轮 collect/mark-prose 不落 prose、mark-prose 不重复追加空输出错误、非空散文兜底不变；括号结论（结论词两侧残余加粗、反引号不进 words）与 rc=75/not-sent/envfail 未派出强制 source=none/valid=false、mark-prose 不翻案" $?

# f3. A2 立即拒：少编号、没证据、枚举错、编号不认识、测试项手写、FAIL 夹在 PASS 里、记完后代码又改；
#     每次退出非零并写清怎么补/能选什么（负向核对：哪一条照常收下，对应 rc 变 0，红）
python3 - "$PWD" <<'PY'
import os, shutil, subprocess, sys
root = sys.argv[1]
wt = os.path.join(root, '_tmp/wt-fokw')
src = os.path.join(wt, '_tmp/notes/fok-zcode')
box = os.path.join(root, '_tmp/form-cli')
shutil.rmtree(box, ignore_errors=True); os.makedirs(box)
for n in ('form', 'forms.py', 'form.json'): shutil.copy2(os.path.join(src, n), os.path.join(box, n))
env = dict(os.environ); env['PATH'] = box + os.pathsep + env.get('PATH', '')
for oldf in ('form-state.json', 'result.json'):
    try: os.unlink(os.path.join(wt, '_tmp/evidence', oldf))
    except FileNotFoundError: pass
def run(*args):
    p = subprocess.run(args, cwd=wt, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return p.returncode, p.stdout
def bad(args, *words):
    rc, out = run(*args)
    assert rc != 0, (args, out)
    for w in words: assert w in out, (args, w, out)
    return out
bad(['form', 'submit', 'PASSX', '--why', '写错值'], '能选', 'PASS|FAIL|BLOCKED|ENV')
bad(['form', 'submit', 'FAIL', '--why', '长' * 201], '200')
bad(['form', 'submit', 'PASS', '--why', '空表'], '少编号', 'A1', '逐条补')
bad(['form', 'item', 'A9', 'PASS', '--got', 'x'], '没有这个判据编号', 'A9')
bad(['form', 'item', 'A2', 'BAD', '--got', 'x'], '能选', 'PASS|FAIL|SKIP')
bad(['form', 'item', 'A2', 'PASS', '--got', 'x', '--evidence', '_tmp/evidence/no-such'], '证据文件不在')
bad(['form', 'item', 'A2', 'PASS', '--got', 'x', '--evidence', '_tmp/evidence/../x.txt'], '爬出工作树')
bad(['form', 'item', 'A1', 'PASS', '--got', '我跑了'], '是[测试]', 'form check A1')
bad(['form', 'finding', 'F1', '--criterion', 'A9', '--severity', '轻', '--category', '界面', '--where', 'x', '--what', 'x', '--expect', 'x'], 'criterion', 'A1')
bad(['form', 'finding', 'F1', '--criterion', 'A1', '--severity', '极低', '--category', '界面', '--where', 'x', '--what', 'x', '--expect', 'x'], 'severity', '阻断|中|轻')
bad(['form', 'finding', 'F1', '--criterion', 'A1', '--severity', '轻', '--category', '别的', '--where', 'x', '--what', 'x', '--expect', 'x'], 'category', '界面|逻辑|缺功能|交互|文案|安全')
bad(['form', 'finding', 'F1', '--criterion', 'A1', '--severity', '轻', '--category', '界面', '--where', 'x'], '缺', '--what')
rc, out = run('form', 'check', 'A1', '--', 'false')
assert rc == 0, out   # check 命令本身没过也记账成功；最后 submit 才拦
open(os.path.join(wt, '_tmp/evidence/a2.txt'), 'w', encoding='utf-8').write('看过\n')
open(os.path.join(wt, '_tmp/evidence/a3.txt'), 'w', encoding='utf-8').write('人看\n')
for a in (['form', 'item', 'A2', 'PASS', '--got', '看过', '--evidence', '_tmp/evidence/a2.txt'], ['form', 'item', 'A3', 'PASS', '--got', '看过', '--evidence', '_tmp/evidence/a3.txt']):
    rc, out = run(*a); assert rc == 0, (a, out)
bad(['form', 'submit', 'PASS', '--why', '混着说'], 'PASS 里夹着没过的', 'A1')
open(os.path.join(wt, 'fokw'), 'a', encoding='utf-8').write('记完又改\n')
bad(['form', 'submit', 'PASS', '--why', '代码动了'], '记完后代码又改过', '重跑或重填')
assert not os.path.exists(os.path.join(wt, '_tmp/evidence/result.json'))
PY
ok "A2 立即拒：少编号、没证据、枚举错、编号不认识、测试项手写、FAIL 夹 PASS、记完又改，都写清怎么补" $?

# f3b. 新31：任务书判据节（## 判据 / ## 完成判据 / ## 验收判据 / ## 完成/验收判据）里判据行验法非法导致有效 criteria 为空时，
#     form.json 记 parse_errors，form submit PASS 被拒（FAIL 照常能交）；合法写法照样解析（负向核对：config 不记 parse_errors、
#     不认 ## 完成/验收判据、不跳过围栏代码块，任一条 rc 变 0 / form.json 断言红）
#     F1：只扫判据节（到下一个 ^## 标题为止、跳过围栏代码块）；## 作者报告 / 作者交付摘要里的 A1 PASS（退出 0）等摘录不报解析错，
#         审查/验收任务书仍能正常 form submit PASS（负向核对：扫全篇或扫描围栏，parse_errors 非空、submit PASS rc 非 0，红）
#     新33：记了 [中]/[阻断] finding 后 form submit PASS 被拒并明说只能交 FAIL 或先修完复验；只有 [轻] finding 照常允许 PASS
#     （负向核对：submit 不看 findings，中/阻断那条 rc 变 0 红；把所有 finding 都禁掉，轻那条 rc 非 0 红；同义 blocker 也要拦）
python3 - "$H" "$PWD" <<'PYF33'
import json, os, shlex, shutil, subprocess, sys
H, root = sys.argv[1:3]
wt = os.path.join(root, "_tmp", "wt-fokw")
box = os.path.join(root, "_tmp", "form-gates")
shutil.rmtree(box, ignore_errors=True); os.makedirs(box)
for n in ("form", "forms.py"):
    shutil.copy2(os.path.join(H, "scripts", n), os.path.join(box, n))
sys.path.insert(0, box)
import forms as forms_mod  # noqa: E402
env = dict(os.environ); env["PATH"] = box + os.pathsep + env.get("PATH", "")
def clean():
    for fn in ("form-state.json", "result.json"):
        try: os.unlink(os.path.join(wt, "_tmp", "evidence", fn))
        except FileNotFoundError: pass
def cfg(job, rnd, brief, step="build"):
    clean()
    bp = os.path.join(box, job + ".md")
    open(bp, "w", encoding="utf-8").write("# 任务\n资源：cpu=0.1 mem=0.1。\n\n" + brief)
    p = subprocess.run(["python3", os.path.join(box, "forms.py"), "config", "--brief", bp, "--job", job,
                        "--step", step, "--round", rnd, "--dir", box], cwd=wt, text=True,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert p.returncode == 0, (job, p.returncode, p.stdout)
    return json.load(open(os.path.join(box, "form.json"), encoding="utf-8"))
def run(*args):
    p = subprocess.run(args, cwd=wt, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return p.returncode, p.stdout
# 新29/31：非法验法/标准别名节（## 验收标准/## 完成标准/## 交付标准）让有效判据为空；只扫判据节（含 完成/验收 与斜杠标题），
# 跳过围栏代码块，节外摘录不报；标准节有实质条目却 0 条有效判据必拦并点名行号/节名/格式示例
malformed = [
    ("f31", "## 判据\n- A1 [机跑] 看页面 → 正常\n"),
    ("f31done", "## 完成判据\n- A1 [机跑] 看页面 → 正常\n"),
    ("f31acc", "## 验收判据\n- A1 [机跑] 看页面 → 正常\n"),
    ("f31both", "## 完成/验收判据\n- A1 [机跑] 看页面 → 正常\n"),
    ("f29std-cmd", "## 验收标准\n- A1 [命令] 跑一遍 → 退出 0\n"),
    ("f29std-nokind", "## 完成标准：\n- A1 跑一遍 → 退出 0\n"),
    ("f29std-noa1", "## 交付标准（必须）\n- 跑一遍测试全部通过\n"),
    ("f29std-paren", "## 验收标准（含界面）\n* A1 [测试] 缺箭头\n"),
]
for job, brief in malformed:
    c = cfg(job, "r-" + job, brief)
    assert c["criteria"] == [] and c["parse_errors"], (job, c)
    assert "A<数字>" in c["parse_errors"][0] and "A1 [测试]" in c["parse_errors"][0], (job, c["parse_errors"])
    title = brief.splitlines()[0].lstrip("#").strip().split("：")[0].split("（")[0]
    assert title.split()[-1] in " ".join(c["parse_errors"]), (job, title, c["parse_errors"])
    rc, out = run("form", "submit", "PASS", "--why", "想按 0 条判据过")
    assert rc != 0 and "parse_errors" in out and "PASS" in out, (job, rc, out)
    rc, out = run("form", "submit", "FAIL", "--why", "判据写错先交 FAIL")
    assert rc == 0, (job, rc, out)
for job, brief in (("f31ok", "## 完成判据\n- A1 [测试] true → 退出 0\n"),
                   ("f31ok2", "## 验收判据\nA1 [测试] true → 退出 0\n"),
                   ("f31ok3", "## 判据\n- A1 [测试] true → 退出 0\n```\nA1 PASS（退出 0）\nA2 [机跑] 围栏里的不算 → 嗯\n```\n"),
                   ("f29ok", "## 验收标准\n- A1 [测试] true → 退出 0\n"),
                   ("f29ok2", "## 完成标准：\nA1 [测试] true → 退出 0\n"),
                   ("f29ok3", "## 交付标准（必须）\n- A1 [界面] 打开页面 → 按钮显示\n")):
    c = cfg(job, "r-" + job, brief)
    assert len(c["criteria"]) == 1 and c["parse_errors"] == [], (job, c)
# 新29/31：没有判据节的旧简短任务书不误拦；标准别名节里空节/只有围栏不算实质条目也不误拦
for job, brief in (("f29old", ""), ("f29empty", "## 验收标准\n\n"), ("f29fence", "## 验收标准\n```\n- 例子 → 输出\n```\n")):
    c = cfg(job, "r-" + job, brief)
    assert c["criteria"] == [] and c["parse_errors"] == [], (job, c)
# F1：审查/验收任务书里 ## 作者报告 / 作者交付摘要 的 A1 摘录不算判据解析错，正常交 PASS
outside = ("## 判据\n- A1 [测试] true → 退出 0\n"
           "## 作者报告\nA1 PASS（退出 0）\nA2 [机跑] 摘录里的坏行也不算 → 嗯\n"
           "## 作者交付摘要（自动摘录，供远程沙箱直读）\nA1 PASS（退出 0）\n")
for step in ("review", "accept"):
    job = "f1-" + step
    c = cfg(job, "r-" + job, outside, step)
    assert len(c["criteria"]) == 1 and c["parse_errors"] == [], (step, c)
    rc, out = run("form", "check", "A1", "--", "true"); assert rc == 0, (step, rc, out)
    rc, out = run("form", "submit", "PASS", "--why", "审查/验收一条过")
    assert rc == 0, (step, rc, out)
    res = json.load(open(os.path.join(wt, "_tmp", "evidence", "result.json"), encoding="utf-8"))
    assert res["status"] == "PASS" and res["step"] == step and len(res["items"]) == 1, (step, res)
    outp = os.path.join(box, "collect-" + job + ".json")
    p = subprocess.run(["python3", os.path.join(box, "forms.py"), "collect", "--job", job, "--step", step,
                        "--round", "r-" + job, "--out", outp, "--brief", os.path.join(box, job + ".md"),
                        "--worktree", wt], cwd=wt, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert p.returncode == 0, (step, p.returncode, p.stdout)
    x = json.load(open(outp, encoding="utf-8"))
    assert x["valid"] is True and x["status"] == "PASS" and x["errors"] == [], (step, x)
# 新33：中 / 阻断 / 同义词拦 PASS，轻放行
def complete(job, sev):
    cfg(job, "r-" + job, "A1 [测试] true → 退出 0\n")
    rc, out = run("form", "check", "A1", "--", "true"); assert rc == 0, (job, rc, out)
    rc, out = run("form", "finding", "F1", "--criterion", "A1", "--severity", sev, "--category", "逻辑",
                  "--where", "a.py:1", "--what", "有个问题", "--expect", "改好")
    assert rc == 0, (job, sev, rc, out)
    return run("form", "submit", "PASS", "--why", "想带问题交 PASS")
for sev in ("中", "阻断", "blocker"):
    rc, out = complete("f33-" + sev, sev)
    assert rc != 0 and "存在中/阻断问题，结论只能交 FAIL 或先修完复验，不得交 PASS" in out, (sev, rc, out)
rc, out = complete("f33light", "轻")
assert rc == 0, (rc, out)
res = json.load(open(os.path.join(wt, "_tmp", "evidence", "result.json"), encoding="utf-8"))
assert res["status"] == "PASS" and len(res["findings"]) == 1 and res["findings"][0]["severity"] == "轻", res

# 新54：审查步骤的手工一致表（receipt 对得上）带 中/阻断 findings 也不能 PASS 落盘；只有 轻 仍放行。
# 这里不用 form submit（它本来就会拦），直接由 build_result 造出机核字段一致的表，专测 collect/validate_result 服务端复核。
def crafted_review(job, sev):
    c = cfg(job, "r-" + job, "A1 [测试] true → 退出 0\n", "review")
    rc, out = run("form", "check", "A1", "--", "true"); assert rc == 0, (job, rc, out)
    rc, out = run("form", "finding", "F1", "--criterion", "A1", "--severity", sev, "--category", "逻辑",
                  "--where", "a.py:1", "--what", "有个问题", "--expect", "改好")
    assert rc == 0, (job, sev, rc, out)
    st = forms_mod.load_state(wt, c)
    oldpwd = os.getcwd()
    os.chdir(wt)
    try:
        res2 = forms_mod.build_result(c, st, "PASS", "审查想交 PASS", "")
    finally:
        os.chdir(oldpwd)
    forms_mod.atomic_write(os.path.join(wt, "_tmp", "evidence", "result.json"), forms_mod.canonical(res2) + "\n")
    outd = os.path.join(box, "collect-review-" + job)
    os.makedirs(outd)
    open(os.path.join(outd, "stdout.txt"), "w", encoding="utf-8").write("审查报告\n")
    outp = os.path.join(outd, "result.json")
    p = subprocess.run(["python3", os.path.join(box, "forms.py"), "collect", "--job", job, "--step", "review",
                        "--round", "r-" + job, "--out", outp, "--brief", os.path.join(box, job + ".md"),
                        "--worktree", wt], cwd=wt, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert p.returncode == 0, (job, p.returncode, p.stdout)
    return json.load(open(outp, encoding="utf-8"))
for sev in ("中", "阻断"):
    x = crafted_review("f54-" + sev, sev)
    assert x["source"] == "form" and x["valid"] is False and x["status"] == "BLOCKED", (sev, x)
    assert any("审查记了阻断/中级问题" in e and "不能交 PASS" in e for e in x["errors"]), (sev, x["errors"])
x = crafted_review("f54-light", "轻")
assert x["source"] == "form" and x["valid"] is True and x["status"] == "PASS" and x["errors"] == [], x

# 新59：同轮同树同命令且上次 exit_code=0 的 form check 复用证据；--force、树变化、上次失败或命令变了都重跑
cfg("freuse", "r-freuse", "A1 [测试] true → 退出 0\n")
counter = os.path.join(root, "reuse-count")
open(counter, "w", encoding="utf-8").close()
cmd = "printf x >> " + shlex.quote(counter)
def count():
    return len(open(counter, encoding="utf-8").read())
rc, out = run("form", "check", "A1", "--", cmd); assert rc == 0 and count() == 1, (rc, out, count())
rc, out2 = run("form", "check", "A1", "--", cmd)
assert rc == 0 and count() == 1 and "复用证据" in out2 and "--force" in out2, (rc, out2, count())
assert "若命令依赖 `_tmp/` 等被忽略文件请加 `--force`" in out2, out2
rc, out = run("form", "check", "--force", "A1", "--", cmd); assert rc == 0 and count() == 2, (rc, out, count())
rc, out = run("form", "check", "A1", "--force", "--", cmd); assert rc == 0 and count() == 3, (rc, out, count())
open(os.path.join(wt, "reuse-tree-change"), "w", encoding="utf-8").write("树变了\n")
rc, out = run("form", "check", "A1", "--", cmd); assert rc == 0 and count() == 4, (rc, out, count())
rc, out = run("form", "check", "A1", "--", cmd + " ")
assert rc == 0 and count() == 5, (rc, out, count())   # 命令字符串不同不复用
cfg("freusefail", "r-freusefail", "A1 [测试] true → 退出 0\n")
failcounter = os.path.join(root, "reuse-fail-count")
open(failcounter, "w", encoding="utf-8").close()
failcmd = "printf x >> " + shlex.quote(failcounter) + "; exit 1"
rc, out = run("form", "check", "A1", "--", failcmd); assert rc == 0, (rc, out)
rc, out = run("form", "check", "A1", "--", failcmd)
assert rc == 0 and len(open(failcounter, encoding="utf-8").read()) == 2, (rc, out)

# _tmp/ 下的辅助脚本不进树指纹：同树同命令也不能复用旧 PASS，改坏后必须真重跑并记 FAIL
cfg("freusetmp", "r-freusetmp", "A1 [测试] true → 退出 0\n")
tmphelper = os.path.join(wt, "_tmp", "reuse-helper.sh")
tmpcount = os.path.join(wt, "_tmp", "reuse-helper-count")
open(tmphelper, "w", encoding="utf-8").write("printf x >> _tmp/reuse-helper-count\nexit 0\n")
open(tmpcount, "w", encoding="utf-8").close()
def tmpn():
    return len(open(tmpcount, encoding="utf-8").read())
tmpcmd = "bash _tmp/reuse-helper.sh"
rc, out = run("form", "check", "A1", "--", tmpcmd)
assert rc == 0 and "A1 PASS" in out and tmpn() == 1, (rc, out, tmpn())
open(tmphelper, "w", encoding="utf-8").write("printf x >> _tmp/reuse-helper-count\nexit 1\n")
rc, out = run("form", "check", "A1", "--", tmpcmd)
assert rc == 0 and "A1 FAIL" in out and "复用证据" not in out and tmpn() == 2, (rc, out, tmpn())
PYF33
ok "新29/31/F1 判据解析只扫判据节（含完成/验收判据与验收/完成/交付标准别名节、跳过围栏）空判据禁交 PASS；标准节缺 [测试]/用 [命令]/无 A1 条目必拦，合法标准节与无判据节旧简短任务书放行；审查/验收的 ## 作者报告 里 A1 PASS（退出 0）不误报、正常交 PASS；新33/新54 中/阻断问题在 submit 与审查 collect 复核都禁 PASS、只有轻问题照常 PASS；新59 同树同命令 check 复用、force/树变/失败/命令变重跑，_tmp 辅助脚本改坏不复用旧 PASS 而真重跑记 FAIL" $?

# f4. A4 兜底一：作者提交了代码但没交 result.json 照收，source=none、不算 PASS；旧散文 YES/NO 仍照原样判并标 source=prose
#     （负向核对：没表也硬当 PASS，source/status 变，红；散文被漏标，source 不是 prose，红）
mk noformw seed; mkdir -p _tmp/factory/noform; printf '# 作者活\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/noform/brief.md
FAC_LOCAL_RUN=on bash "$F" run zcode noform _tmp/wt-noformw 60 作者 > "$T/noform.out" 2>&1; a=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/noform/out-zcode/result.json', encoding='utf-8'))
assert x['source'] == 'none' and x['valid'] is False and x['status'] == 'BLOCKED', x
PY
b=$?
mkdir -p _tmp/factory/lry _tmp/factory/lrn; printf '# 审查\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/lry/brief.md; cp _tmp/factory/lry/brief.md _tmp/factory/lrn/brief.md
FAKE_SAY='结论：YES' FAC_LOCAL_RUN=on bash "$F" run engb lry "$X" 60 审查 > /dev/null 2>&1; c=$?
FAKE_SAY='结论：NO' FAC_LOCAL_RUN=on bash "$F" run engb lrn "$X" 60 审查 > /dev/null 2>&1; d=$?
python3 - <<'PY'
import json
y = json.load(open('_tmp/factory/lry/out-engb/result.json', encoding='utf-8'))
n = json.load(open('_tmp/factory/lrn/out-engb/result.json', encoding='utf-8'))
assert (y['source'], y['status']) == ('prose', 'PASS'), y
assert (n['source'], n['status']) == ('prose', 'FAIL'), n
PY
e=$?
ry="$(bash "$F" result lry 2>/dev/null | awk -F'\t' '{print $2}')"; rn="$(bash "$F" result lrn 2>/dev/null | awk -F'\t' '{print $2}')"; bash "$F" result noform >/dev/null 2>&1
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/noform/out-zcode/result.json', encoding='utf-8'))
assert x['source'] == 'none' and x['commit'] and 'noformw' in x['files'], x
PY
g=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ] && [ "$e" = 0 ] && [ "$g" = 0 ] && [ "$ry" = YES ] && [ "$rn" = NO ]; r=$?
[ $r = 0 ] || { echo "--兜底 a=$a b=$b c=$c d=$d e=$e g=$g ry=$ry rn=$rn--"; cat "$T/noform.out"; cat _tmp/factory/noform/out-zcode/form-collect.log 2>/dev/null; }
ok "A4 兜底：作者没交表照收不硬算 PASS；旧散文 YES/NO 判定不变，结果标 source=none/prose" $r

# f5. A4 兜底二：verdict、verdict.txt 验收旧路判定不变并标 prose；有结构表时它优先，写 VERIFIED 的旧文件不能把 FAIL 兜底翻过来
#     （负向核对：verdict.txt 不认、或结构表无效/FAIL 还落回 VERIFIED，结论断言红）
mkdir -p _tmp/factory/lacc; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/lacc/brief.md
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept lacc enga "$X" 60 > "$T/lacc.out" 2>&1; a=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/lacc/out-enga/result.json', encoding='utf-8'))
assert x['source'] == 'prose' and x['status'] == 'PASS', x
PY
b=$?
v1="$(cut -f6 _tmp/factory/lacc/accept.tsv 2>/dev/null)"
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED FAKE_VNAME=verdict.txt bash "$F" accept lacc enga "$X" 60 > "$T/lacct.out" 2>&1; c=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/lacc/out-enga/result.json', encoding='utf-8'))
assert x['source'] == 'prose' and x['status'] == 'PASS', x
PY
d=$?
v2="$(cut -f6 _tmp/factory/lacc/accept.tsv 2>/dev/null)"
cat > "$EN/engf" <<'E'
#!/usr/bin/env bash
cd "$1" || exit 2
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
mkdir -p _tmp/evidence
printf 'VERIFIED\n轮次：%s\n体检：0\n' "$tok" > _tmp/evidence/verdict
echo 截图 > _tmp/evidence/1.txt
form check A1 -- false >/dev/null 2>&1
form submit FAIL --why '机器记录没过' >/dev/null 2>&1 || exit 9
printf '报告\n' > "$3/stdout.txt"; echo 0 > "$3/rc"; exit 0
E
chmod +x "$EN/engf"
mkdir -p _tmp/factory/sacc; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n\nA1 [测试] false → 退出 0\n' > _tmp/factory/sacc/brief.md
FAC_AUTHOR=engb bash "$F" accept sacc engf "$X" 60 > "$T/sacc.out" 2>&1; e=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/sacc/out-engf/result.json', encoding='utf-8'))
assert x['source'] == 'form' and x['valid'] is True and x['status'] == 'FAIL', x
PY
f=$?
v3="$(cut -f6 _tmp/factory/sacc/accept.tsv 2>/dev/null)"
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ] && [ "$e" != 0 ] && [ "$f" = 0 ] && [ "$v1" = VERIFIED ] && [ "$v2" = VERIFIED ] && [ "$v3" = NOT_VERIFIED ]; r=$?
[ $r = 0 ] || { echo "--验收旧路 ${a}${b}${c}${d}${e}${f} v=${v1}/${v2}/${v3}--"; tail -8 "$T/lacc.out" "$T/lacct.out" "$T/sacc.out" 2>/dev/null | cut -c1-240; cat _tmp/factory/sacc/out-engf/form-collect.log 2>/dev/null; }
ok "verdict、verdict.txt 旧验收路判定不变并标 prose；结构表 FAIL 优先于写着 VERIFIED 的旧 verdict" $r

# f6. A3 篡改结果表：工人把 FAIL 改成 PASS，主控按机器回执/状态指纹认出无效，结论判不了，不落回散文也不按 PASS 算
#     （负向核对：只信 JSON 字段，valid 变真或 fac result 变 YES，红）
mk tamperw seed; mkdir -p _tmp/factory/tamper; cp _tmp/factory/fok/brief.md _tmp/factory/tamper/brief.md
FAC_LOCAL_RUN=on bash "$F" run zcode tamper _tmp/wt-tamperw 60 作者 > "$T/tamper.out" 2>&1; a=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/tamper/out-zcode/result.json', encoding='utf-8'))
assert x['source'] == 'form' and x['valid'] is False and x['status'] == 'BLOCKED', x
assert x['errors'] and any(('回执' in e or '对不上' in e) for e in x['errors']), x['errors']
PY
b=$?
tv="$(bash "$F" result tamper 2>/dev/null | awk -F'\t' '{print $2}')"
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$tv" = 判不了 ]; r=$?
[ $r = 0 ] || { echo "--tamper a=$a b=$b tv=$tv--"; cat _tmp/factory/tamper/out-zcode/form-collect.log 2>/dev/null; cat _tmp/factory/tamper/out-zcode/result.json 2>/dev/null | head -20; }
ok "A3 篡改结果表：主控复核认无效，结论判不了，不按 PASS 算也不落回散文" $r

# f7. A6 中文、引号、换行、非 UTF-8 字节、7 万字节输出：JSON 照解析，输出末尾限长，日志明说截断，证据路径不写坏
#     （负向核对：按字节 decode 抛错或 JSON 写坏，json.load/assert 红；不截尾，长度断言红）
mk unicodew seed; mkdir -p _tmp/factory/unicode; cp _tmp/factory/fok/brief.md _tmp/factory/unicode/brief.md
FAC_LOCAL_RUN=on bash "$F" run zcode unicode _tmp/wt-unicodew 60 作者 > "$T/unicode.out" 2>&1; a=$?
python3 - "$PWD" <<'PY'
import json, os, sys
root = sys.argv[1]
x = json.load(open('_tmp/factory/unicode/out-zcode/result.json', encoding='utf-8'))
assert x['valid'] is True and x['status'] == 'PASS', x.get('errors')
a1 = x['items'][0]
t = a1['check']['output_tail']
assert len(t) <= 4000 and '中文"q"' in t and '\ufffd' in t, repr(t[-100:])
assert x['items'][1]['got'] == '看到“引号”\n第二行'
assert x['why'] == '为什么带“引号”\n第二行'
assert x['findings'][0]['what'] == '文案有句“引号”\n第二行'
log = os.path.join(root, '_tmp/wt-unicodew', a1['evidence'])
s = open(log, encoding='utf-8').read()
assert len(s) < 70000 and '输出超过' in s and '中文"q"' in s
json.load(open(os.path.join(root, '_tmp/wt-unicodew/_tmp/evidence/result.json'), encoding='utf-8'))
PY
b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--unicode a=$a b=$b--"; cat _tmp/factory/unicode/out-zcode/fcheck.log 2>/dev/null; cat _tmp/factory/unicode/out-zcode/form-collect.log 2>/dev/null; }
ok "A6 中文引号换行、非 UTF-8、超长输出：JSON 不炸、输出末尾限长、日志明说截断" $r

# f8. A5 远程：假 ssh/rsync 把 form、forms.py、form.json 带过去，工人在远程填表；pull 把 evidence/result.json 拿回，主控重核有效
#     （负向核对：只带 note.sh 不带 form，远程 command -v form 空，工人退 8，红；pull 拿不回，result.json 不存在，红）
mk rformw seed; mkdir -p _tmp/factory/rform; cat > _tmp/factory/rform/brief.md <<'E'
# 远程审查
资源：cpu=0.5 mem=1。

A1 [测试] python3 -c "print(7)" → 退出 0
E
DRH="$T/forms-remote-home"; mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\necho x\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"   # 假远程自己的 ~/.local/bin 里要有工人命令（prepare 认它）；PCLI_ZCODE 只管探测那个临时家，运行时给了也不认，机器上没装 zcode 时就靠这个
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -rf "$CF/probe" "$CF/leases"; DRH="$T/forms-remote-home"
mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\nexit 0\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"   # 假远程得真有工人命令，prepare 才过（和 sched.sh 的假远程同法）
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PPYTHON3=ok PATH="$PB:$PATH" FAC_HOST=fh bash "$F" run zcode rform _tmp/wt-rformw 60 审查 > "$T/rform.out" 2>&1; a=$?
python3 - "$PWD" <<'PY'
import json, os, sys
root = sys.argv[1]
out = os.path.join(root, '_tmp/factory/rform/out-zcode')
x = json.load(open(os.path.join(out, 'result.json'), encoding='utf-8'))
assert x['source'] == 'form' and x['valid'] is True and x['status'] == 'PASS', x
assert x['items'][0]['check']['exit_code'] == 0 and '7' in x['items'][0]['check']['output_tail']
fp = open(os.path.join(out, 'formpath'), encoding='utf-8').read()
assert '/_tmp/bin/form' in fp, fp
wt = os.path.join(root, '_tmp/wt-rformw')
assert os.path.exists(os.path.join(wt, '_tmp/evidence/result.json'))
PY
b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--rform a=$a b=$b--"; tail -30 "$T/rform.out" | cut -c1-260; cat _tmp/factory/rform/out-zcode/placement.txt 2>/dev/null | cut -c1-260; cat _tmp/factory/rform/out-zcode/driver-start.log 2>/dev/null | tail -20 | cut -c1-260; cat _tmp/factory/rform/out-zcode/form-collect.log 2>/dev/null; }
ok "A5 远程假 ssh/rsync：填表脚本带到、结果和证据拿回，主控重核有效" $r

# f9. A5 沙箱：box/devin 里 form 可执行，结果写回本活工作树；出来以后主控 collect 复核有效。bwrap 起不了的机器照老规矩跳过并明说
#     （负向核对：沙箱里看不到 form，工人退 8，红；结果没落回工作树，collect 没表，红）
mk boxw seed
if bwrap --dev-bind / / --dev /dev --die-with-parent -- /bin/true >/dev/null 2>&1; then
  BW="$T/forms-box"; mkdir -p "$BW/home/.local/bin"
  nd="_tmp/wt-boxw/_tmp/notes/boxz-zcode"; mkdir -p "$nd" "_tmp/wt-boxw/_tmp/bin"
  cp "$H/scripts/form" "$H/scripts/forms.py" "$nd/"; chmod +x "$nd/form"; ln -sfn "../notes/boxz-zcode/form" "_tmp/wt-boxw/_tmp/bin/form"
  cat > "$T/boxbrief.md" <<'E'
A1 [测试] python3 -c "print(9)" → 退出 0
E
  python3 "$H/scripts/forms.py" config --job boxz --step review --round r-box --brief "$T/boxbrief.md" --dir "$nd"
  cat > "$BW/home/.local/bin/devin" <<'E'
#!/usr/bin/env bash
command -v form >/dev/null || exit 8
form check A1 -- python3 -c 'print(9)' || exit 9
form submit PASS --why '沙箱里一条过' || exit 9
echo 沙箱结果表写完
E
  chmod +x "$BW/home/.local/bin/devin"
  (cd "_tmp/wt-boxw" && HOME="$BW/home" PATH="$PWD/_tmp/bin:$PATH" bash "$H/scripts/box/devin" x) > "$T/box.out" 2>&1; a=$?
  python3 "$H/scripts/forms.py" collect --job boxz --step review --round r-box --out "$T/box-result.json" --brief "$T/boxbrief.md" --worktree "_tmp/wt-boxw" --base origin/main --worker-rc 0 > "$T/box-collect.log" 2>&1; b=$?
  python3 - "$T/box-result.json" <<'PY'
import json, sys
x = json.load(open(sys.argv[1], encoding='utf-8'))
assert x['valid'] is True and x['status'] == 'PASS' and x['items'][0]['check']['exit_code'] == 0, x
PY
  c=$?
  [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?; [ $r = 0 ] || { echo "--box a=$a b=$b c=$c--"; cat "$T/box.out" "$T/box-collect.log" 2>/dev/null | cut -c1-260; }
  ok "A5 沙箱：box/devin 里 form 可执行，结果写回工作树，主控 collect 复核有效" $r
else
  ok "跳过 A5 沙箱结果表：这台机器的 bwrap 起不了沙箱，没核；有 bwrap 的机器上 CI 会跑" 0
fi

# f10. 场景 7：验收交 FAIL / BLOCKED / ENV 结果表时，泵叫醒按有效的 result.json 写清状态、原因、失败项/问题与下一步，
#      不套旧散文兜底话；ENV 说清修环境重跑（不算一轮），不加轮数
#      （负向核对：pump 不读结果表，FAIL 叫回“verdict 没写‘没过：’那一条”，BLOCKED/ENV 叫回“没写出能认的结论”，三条断言红；ENV 照加轮数，rounds 断言红）
cat > "$EN/engform" <<'E'
#!/usr/bin/env bash
set -u
wt="$1"; out="$3"; job="$(basename "$(dirname "$out")")"
cd "$wt" || exit 2
mkdir -p _tmp/evidence
say=""
case "$job" in
  *pformfail-验收)
    form check A1 -- false >/dev/null 2>&1 || exit 9
    printf '失败证据\n' > _tmp/evidence/f1.txt
    form finding F1 --criterion A1 --severity 阻断 --category 逻辑 --where 'scripts/x.py:1' --what '下单走不通' --expect '能下单' >/dev/null 2>&1 || exit 9
    form submit FAIL --why 'A1 挂了，下单走不通' >/dev/null 2>&1 || exit 9 ;;
  *pformblock-验收)
    form check A1 -- true >/dev/null 2>&1 || exit 9
    form submit BLOCKED --why '等主控给接口权限才能验' >/dev/null 2>&1 || exit 9 ;;
  *pformenv-验收)
    form check A1 -- true >/dev/null 2>&1 || exit 9
    form submit ENV --why '本机缺 Chrome，界面验不了' >/dev/null 2>&1 || exit 9 ;;
  *pformconf-验收)
    form check A1 -- true >/dev/null 2>&1 || exit 9
    form submit PASS --why '表说这条过了' >/dev/null 2>&1 || exit 9
    say='结论：NO' ;;
  *pformconf2-验收)
    form check A1 -- false >/dev/null 2>&1 || exit 9
    form submit FAIL --why '机器 check 没过' >/dev/null 2>&1 || exit 9
    say='结论：YES' ;;
  *pformconf3-验收)
    form check A1 -- true >/dev/null 2>&1 || exit 9
    form submit PASS --why '表说这条过了' >/dev/null 2>&1 || exit 9
    say='结论：NO' ;;
  *pformbad-验收)
    form check A1 -- false >/dev/null 2>&1
    form submit FAIL --why 'A1 没过' >/dev/null 2>&1 || exit 9
    python3 - <<'PYT'
import json
p = '_tmp/evidence/result.json'
x = json.load(open(p, encoding='utf-8'))
x['status'] = 'PASS'
for it in x.get('items', []): it['status'] = 'PASS'
open(p, 'w', encoding='utf-8').write(json.dumps(x, ensure_ascii=False, indent=2) + '\n')
PYT
    ;;
esac
printf '报告\n%s\n' "$say" > "$out/stdout.txt"
echo 0 > "$out/rc"
exit 0
E
chmod +x "$EN/engform"
legacy_start_ready
fwf() { local i; for i in $(seq 1 900); do eval "$1" && return 0; sleep 0.1; done; return 1; }
fmkacc() { mk "$1" "$1"; mkdir -p _tmp/factory; printf '{"t":"x","job":"%s","engine":"zcode","role":"作者","br":"factory-%s","ver":"x"}\n' "$1" "$1" >> _tmp/factory/tally.jsonl; mkdir -p ".factory/queue/$1-验收"; printf '角色：验收\n引擎：engform 自检\n资源：cpu=0.5 mem=1\n需要：无界面\n# 任务\n## 照样要能用的\n没有收紧\n\nA1 [测试] false → 退出 0\n' > ".factory/queue/$1-验收/brief.md"; }
fclean() { rm -rf .factory/queue .factory/pump "$CF/leases" "_tmp/factory/$1-验收" "_tmp/wt-$1" "_tmp/wt-acc-$1-验收"; git -C "$PWD" branch -qD "factory/$1" >/dev/null 2>&1 || :; git -C "$PWD" branch -qD "acc/$1-验收" >/dev/null 2>&1 || :; }
frunpump() { FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/$1.out" 2>&1 & FP="$!"; fwf '! kill -0 "$FP" 2>/dev/null'; local r=$?; kill "$FP" 2>/dev/null || :; wait "$FP" 2>/dev/null || :; return $r; }

fmkacc pformfail; frunpump pformfail; a=$?
fgrep() { local f="$T/$1.out"; shift; local q; for q in "$@"; do grep -q -- "$q" "$f" || return 1; done; return 0; }
fgrep pformfail '^叫醒：要返工' '结果表结论 FAIL' 'A1 挂了，下单走不通' 'A1 FAIL' 'F1' '返工' && ! grep -q '结果表结论 BLOCKED' "$T/pformfail.out" && ! grep -q 'verdict 没写' "$T/pformfail.out"; b=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/pformfail-验收/out-engform/result.json', encoding='utf-8'))
assert x['source'] == 'form' and x['valid'] is True and x['status'] == 'FAIL', x.get('errors')
PY
c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f10 FAIL a=$a b=$b c=$c--"; cat "$T/pformfail.out"; cat _tmp/factory/pformfail-验收/out-engform/form-collect.log 2>/dev/null; }; fclean pformfail
ok "场景 7 FAIL：泵叫醒带结果表的失败原因/条目/问题与返工下一步，不报 verdict 没写‘没过：’那一条" $r

fmkacc pformblock; frunpump pformblock; a=$?
fgrep pformblock '^叫醒：要决定' '结果表结论 BLOCKED' '等主控给接口权限才能验' '解除阻塞' && ! grep -q '没写出能认的结论' "$T/pformblock.out"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f10 BLOCKED a=$a b=$b--"; cat "$T/pformblock.out"; }; fclean pformblock
ok "场景 7 BLOCKED：泵叫醒带阻塞状态、原因与主控/外部解除阻塞的下一步" $r

fmkacc pformenv; frunpump pformenv; a=$?
fgrep pformenv '^叫醒：要决定' '结果表结论 ENV' '本机缺 Chrome，界面验不了' '修环境' '不算一轮' && ! grep -q '没写出能认的结论' "$T/pformenv.out" && [ "$(grep -c '^派：pformenv-验收' "$T/pformenv.out")" = 3 ]; b=$?
python3 -c 'import json,sys; st=json.load(open(".factory/pump/state.json")); sys.exit(0 if st.get("rounds",{}).get("pformenv",0)==0 else 1)'; c=$?
[ "$(cut -f6 _tmp/factory/accepts.tsv 2>/dev/null | tail -1)" = 环境失败 ]; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f10 ENV a=$a b=$b c=$c d=$d--"; cat "$T/pformenv.out"; }; fclean pformenv
ok "场景 7 ENV：泵叫醒带环境失败原因与修环境重跑（不算一轮），不加轮数" $r

# f11. 场景 5：结果表有效而 stdout.txt 散文写相反结论时，result.json 记 conflict，fac result 输出和泵叫醒都说明以机核过的结果表为准
#      （负向核对：不记 prose_conflict，JSON 断言红；fac result 不带冲突说明，第 4 段断言红；FAIL 表配 YES 散文的泵叫醒少了说明，wake 断言红）
mk pformconf pformconf; mkdir -p _tmp/factory; printf '{"t":"x","job":"pformconf","engine":"zcode","role":"作者","br":"factory-pformconf","ver":"x"}\n' >> _tmp/factory/tally.jsonl; mkdir -p _tmp/factory/pformconf-验收
printf '角色：验收\n资源：cpu=0.5 mem=1\n需要：无界面\n# 任务\n## 照样要能用的\n没有收紧\n\nA1 [测试] false → 退出 0\n' > _tmp/factory/pformconf-验收/brief.md
FAC_AUTHOR=zcode bash "$F" accept pformconf-验收 engform _tmp/wt-pformconf 60 > "$T/pformconf.out" 2>&1; a=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/pformconf-验收/out-engform/result.json', encoding='utf-8'))
assert x['source'] == 'form' and x['valid'] is True and x['status'] == 'PASS', x.get('errors')
pc = x.get('prose_conflict') or {}
assert pc.get('table') == 'PASS' and pc.get('prose') == 'NO', pc
assert '结果表与散文结论不一（表：PASS，散文：NO），按规矩以机核过的结果表为准' in (pc.get('text') or ''), pc
assert x.get('prose_verdict') == 'NO', x.get('prose_verdict')
PY
b=$?
rr="$(bash "$F" result pformconf-验收 2>/dev/null)"; rv="$(printf '%s\n' "$rr" | cut -f2)"; [ "$rv" = YES ] && has "$rr" '结果表与散文结论不一（表：PASS，散文：NO），按规矩以机核过的结果表为准'; c=$?
rm -rf _tmp/factory/pformconf-验收 _tmp/wt-pformconf; git branch -qD factory/pformconf >/dev/null 2>&1 || :
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f11 PASS/NO a=$a b=$b c=$c rv=$rv--"; cat "$T/pformconf.out"; cat _tmp/factory/pformconf-验收/out-engform/form-collect.log 2>/dev/null; }; ok "场景 5：表 PASS 散文 NO 时 result.json 记冲突，fac result 以表为准并说明" $r

fmkacc pformconf2; frunpump pformconf2; a=$?
fgrep pformconf2 '^叫醒：要返工' '结果表与散文结论不一（表：FAIL，散文：YES），按规矩以机核过的结果表为准' '机器 check 没过'; b=$?
rr="$(bash "$F" result pformconf2-验收 2>/dev/null)"; rv="$(printf '%s\n' "$rr" | cut -f2)"; [ "$rv" = NO ] && has "$rr" '结果表与散文结论不一（表：FAIL，散文：YES），按规矩以机核过的结果表为准'; c=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/pformconf2-验收/out-engform/result.json', encoding='utf-8'))
assert x['source'] == 'form' and x['valid'] is True and x['status'] == 'FAIL', x.get('errors')
assert (x.get('prose_conflict') or {}).get('prose') == 'YES', x.get('prose_conflict')
PY
d=$?; [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f11 FAIL/YES a=$a b=$b c=$c d=$d rv=$rv--"; cat "$T/pformconf2.out"; }; fclean pformconf2
ok "场景 5：表 FAIL 散文 YES 时表优先，泵叫醒也说明结果表与散文结论不一" $r

# f12. 验收结果表 PASS 但一份证据都没交：泵这一道判 ENV（自动重跑、不算一轮），不当作过；配合 pump 的 ENV 重跑用例走完自动重跑两次
#      （负向核对：step_result 去掉 evidence_n<1 那段，这里状态变 PASS，红）
python3 - "$H" <<'PY'
import json, os, sys, tempfile
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
d = tempfile.mkdtemp(); out = os.path.join(d, "out-devin"); os.makedirs(out)
json.dump({"source": "form", "valid": True, "status": "PASS", "why": "表说通过了", "items": [], "findings": [], "errors": [], "mismatches": []},
          open(os.path.join(out, "result.json"), "w", encoding="utf-8"), ensure_ascii=False)
r = pump.step_result(d, "验收", {"out": out}, {"record": {"evidence": "/x", "evidence_n": 0}, "file": {"detail": ""}, "mapped": "YES"})
assert r["status"] == "ENV" and "验收没交证据（证据 0 份），自动重跑" in r["why"], r
PY
ok "验收没交证据：结果表 PASS 也判 ENV 自动重跑，不算过" $?


# f12. 场景 5 续：单独一道验收、非 step_mode 普通 fac pump 遇到表 PASS 散文 NO 时，叫醒显式带冲突；fac receipt 也提醒但仍按表开回执
#      （负向核对：pump 单验收通过不输出冲突，叫醒断言红；receipt 不查 result.json 的冲突，提醒断言红）
fmkacc pformconf3; frunpump pformconf3; a=$?
fgrep pformconf3 '^叫醒：' '结果表与散文结论不一（表：PASS，散文：NO），按规矩以机核过的结果表为准'; b=$?
n0="$(ls _tmp/factory/receipts/v2-* 2>/dev/null | wc -l | tr -d ' ')"
bash "$F" receipt _tmp/wt-pformconf3 pformconf3-验收 > "$T/pformconf3-receipt.out" 2>&1; c=$?
n1="$(ls _tmp/factory/receipts/v2-* 2>/dev/null | wc -l | tr -d ' ')"
has "$(cat "$T/pformconf3-receipt.out")" '提醒：结果表与散文结论不一（表：PASS，散文：NO），按规矩以机核过的结果表为准，请复核'; d=$?
[ "$n1" = $((n0 + 1)) ]; e=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ] && [ "$e" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f12 a=$a b=$b c=$c d=$d e=$e n=$n0/$n1--"; cat "$T/pformconf3.out"; cat "$T/pformconf3-receipt.out"; }; fclean pformconf3
ok "场景 5：单独一道验收非 step_mode 普通泵遇表 PASS 散文 NO 也叫醒冲突，fac receipt 提醒后照表开回执" $r

# f13. 结果表没通过主控复核时，泵叫醒（统一合并结论“要决定”）带出 result.json 的第一条 errors 原因，不只说“没写出能认的结论”
#      （负向核对：叫醒不带 errors 第一条，断言红）
fmkacc pformbad; frunpump pformbad; a=$?
fgrep pformbad '^叫醒：要决定' '没写出能认的结论' '结果表未通过主控复核：A1 PASS 但 form check 记的退出码是 1'; b=$?
python3 - <<'PY'
import json
x = json.load(open('_tmp/factory/pformbad-验收/out-engform/result.json', encoding='utf-8'))
assert x['source'] == 'form' and x['valid'] is False and x['errors'], x
assert 'A1 PASS 但 form check 记的退出码是 1' in x['errors'][0], x['errors']
PY
c=$?; [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f13 a=$a b=$b c=$c--"; cat "$T/pformbad.out"; cat _tmp/factory/pformbad-验收/out-engform/result.json 2>/dev/null | head -20; }; fclean pformbad
ok "结果表未通过主控复核：泵叫醒带出 result.json 第一条 errors 原因" $r

# f14. 共享工作树里旧阶段遗留的 result.json 不串轮污染：作者 build 的表被审查 review 读到，且不是这一轮的 round
#      （负向核对：不判旧表遗留，source 仍为 form、valid=false 把审查判卡住，正向断言红；
#       反伪造：job/step 都对、只是 round 不对的表仍必须 source=form、valid=false 严格拦截，忽略它就红）
mk staleformw seed; mkdir -p _tmp/factory/staleform
printf '# 审查\n资源：cpu=0.1 mem=0.1\nA1 [测试] true → 退出 0\n' > _tmp/factory/staleform/brief.md
python3 - _tmp/wt-staleformw/_tmp/evidence <<'PY'
import json, os, sys
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
json.dump({"v": 1, "job": "feat1", "step": "build", "round": "r1-old", "status": "PASS", "why": "作者旧表",
           "items": [], "findings": []}, open(os.path.join(d, "result.json"), "w", encoding="utf-8"), ensure_ascii=False)
json.dump({"v": 1, "job": "feat1", "step": "build", "round": "r1-old", "items": {}, "findings": {}},
          open(os.path.join(d, "form-state.json"), "w", encoding="utf-8"), ensure_ascii=False)
PY
python3 "$H/scripts/forms.py" collect --job feat1-审查 --step review --round r1-new --out "$T/stale-old.json" --brief _tmp/factory/staleform/brief.md --worktree _tmp/wt-staleformw --prose-verdict YES > "$T/stale-old.log" 2>&1; a=$?
python3 - "$T/stale-old.json" <<'PY'
import json, sys
x = json.load(open(sys.argv[1], encoding="utf-8"))
assert x["source"] == "prose" and x["valid"] is True and x["status"] == "PASS", (x["source"], x["valid"], x["status"], x["errors"])
assert any("忽略共享工作树遗留的旧阶段结果表" in m and "job=feat1 step=build round=r1-old" in m for m in x["mismatches"]), x["mismatches"]
assert not x["errors"], x["errors"]
PY
b=$?
python3 - _tmp/wt-staleformw/_tmp/evidence <<'PY'
import json, os, sys
d = sys.argv[1]
json.dump({"v": 1, "job": "feat1-审查", "step": "review", "round": "r1-old", "status": "PASS", "why": "旧轮次重放",
           "items": [], "findings": []}, open(os.path.join(d, "result.json"), "w", encoding="utf-8"), ensure_ascii=False)
PY
python3 "$H/scripts/forms.py" collect --job feat1-审查 --step review --round r1-new --out "$T/stale-forge.json" --brief _tmp/factory/staleform/brief.md --worktree _tmp/wt-staleformw --prose-verdict YES > "$T/stale-forge.log" 2>&1; c=$?
python3 - "$T/stale-forge.json" <<'PY'
import json, sys
x = json.load(open(sys.argv[1], encoding="utf-8"))
assert x["source"] == "form" and x["valid"] is False, (x["source"], x["valid"])
assert any("round 对不上" in e and "r1-old" in e for e in x["errors"]), x["errors"]
PY
d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; r=$?; [ $r = 0 ] || { echo "--f14 a=$a b=$b c=$c d=$d--"; cat "$T/stale-old.log" "$T/stale-forge.log" 2>/dev/null; }
ok "旧阶段遗留结果表不串轮：别的活/另一阶段的旧表被忽略、落回散文兜底并记 mismatches；同 job/step 只差轮次的表仍严格拦截（valid=false）" $r

# f15. /dev/null 证据拒收（直接写 /dev/null 与 _tmp/evidence/ 里指向 /dev/null 的软链接）与 form resolve 正反向：
#      form resolve F1 --as fixed --why "已修" / F2 --as wontfix --why "刻意保留" 成功并落盘；非法 --as maybe、空 --why 退 2
#      （负向核对：norm_evidence 去掉 /dev/null 检查或 resolve 不校验 --as/--why，对应 rc 断言红）
mk formnullw seed
fnull_out="$(python3 - "$H" "$PWD" <<'PYFORMNULL' 2>&1
import json, os, shutil, subprocess, sys
H, root = sys.argv[1], sys.argv[2]
wt = os.path.join(root, "_tmp", "wt-formnullw")
box = os.path.join(root, "_tmp", "form-null-box")
shutil.rmtree(box, ignore_errors=True); os.makedirs(box)
for n in ("form", "forms.py"):
    shutil.copy2(os.path.join(H, "scripts", n), os.path.join(box, n))
os.chmod(os.path.join(box, "form"), 0o755)
env = dict(os.environ); env["PATH"] = box + os.pathsep + env.get("PATH", "")
brief = "角色：作者\n资源：cpu=0.1 mem=0.1\n# 任务\n## 判据\n- A1 [测试] true → 退出 0\n- A2 [界面] 看按钮 → 按钮显示\n"
bp = os.path.join(box, "brief.md")
open(bp, "w", encoding="utf-8").write(brief)
for fn in ("form-state.json", "result.json"):
    try: os.unlink(os.path.join(wt, "_tmp", "evidence", fn))
    except FileNotFoundError: pass
p = subprocess.run(["python3", os.path.join(box, "forms.py"), "config", "--brief", bp, "--job", "formnull",
                    "--step", "build", "--round", "r-null", "--dir", box], cwd=wt, text=True,
                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
assert p.returncode == 0, (p.returncode, p.stdout)
def run(*args):
    q = subprocess.run(args, cwd=wt, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return q.returncode, q.stdout
rc, out = run("form", "check", "A1", "--", "true"); assert rc == 0, (rc, out)
evdir = os.path.join(wt, "_tmp", "evidence"); os.makedirs(evdir, exist_ok=True)
rc, out = run("form", "item", "A2", "PASS", "--got", "按钮", "--evidence", "/dev/null")
assert rc == 2 and "/dev/null" in out, ("直接 /dev/null 应退 2 拒收", rc, out)
lnk = os.path.join(evdir, "devnull-link")
if os.path.lexists(lnk): os.unlink(lnk)
os.symlink("/dev/null", lnk)
rc, out = run("form", "item", "A2", "PASS", "--got", "按钮", "--evidence", "_tmp/evidence/devnull-link")
assert rc == 2 and "/dev/null" in out, ("指向 /dev/null 的软链接应退 2 拒收", rc, out)
open(os.path.join(evdir, "a2.txt"), "w", encoding="utf-8").write("按钮显示\n")
rc, out = run("form", "item", "A2", "PASS", "--got", "按钮显示", "--evidence", "_tmp/evidence/a2.txt")
assert rc == 0, (rc, out)
rc, out = run("form", "resolve", "F1", "--as", "maybe", "--why", "x")
assert rc == 2 and "fixed" in out and "wontfix" in out, ("非法 --as 应退 2", rc, out)
rc, out = run("form", "resolve", "F1", "--as", "fixed", "--why", "")
assert rc == 2, ("空 --why 应退 2", rc, out)
rc, out = run("form", "resolve", "F1", "--as", "fixed", "--why", "已修")
assert rc == 0, (rc, out)
rc, out = run("form", "resolve", "F2", "--as", "wontfix", "--why", "刻意保留")
assert rc == 0, (rc, out)
st = json.load(open(os.path.join(evdir, "form-state.json"), encoding="utf-8"))
res = st.get("resolutions") or {}
assert res.get("F1", {}).get("disposition") == "fixed" and res.get("F1", {}).get("why") == "已修", res
assert res.get("F2", {}).get("disposition") == "wontfix" and res.get("F2", {}).get("why") == "刻意保留", res
print("FORMNULLOK")
PYFORMNULL
)"; a=$?
case "$fnull_out" in *FORMNULLOK*) b=0;; (*) b=1;; esac
[ "$a$b" = 00 ] || { echo "--f15 /dev/null 与 form resolve--"; printf '%s\n' "$fnull_out" | tail -35; }
ok "form item 拒收 /dev/null 与 _tmp/evidence/ 指向 /dev/null 的软链接（退 2）；form resolve 正反向：fixed/wontfix 落盘、非法 --as 与空 --why 退 2 $a$b" $(( a | b ))

# f16. 真实 write_rework 格式（## 没过的问题 含 F1 [中] 与 F2 [轻]）生成 form.json 的 prior_findings 核销正反向：
#      只核销 F1 漏 F2 时 form submit PASS 退 2 并提示 form resolve F2；补齐 F2 后 submit PASS 退 0，collect 报 valid=true、resolutions 含 F1/F2；
#      无 prior_findings 的普通任务书仍照旧直接 form submit PASS 退 0
#      （负向核对：parse_prior_findings_text 不认 write_rework 的「## 没过的问题」节，prior_findings 空、漏 F2 也退 0，红）
mk formpriow seed
fprio_out="$(python3 - "$H" "$PWD" "$T" <<'PYFORMPRIO' 2>&1
import json, os, shutil, subprocess, sys, tempfile
H, root, T = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import pump, forms as forms_mod
assert forms_mod.parse_prior_findings_text("## 没过的问题\n- 审查：F10 [中] 甲\n- 验收：F2 [轻] 乙\n- 审查：F1 无级别也认\n") == ["F1", "F2", "F10"]
assert forms_mod.parse_prior_findings_text("## 审查/验收 判了\n- 验收：F2 [轻] 乙\n- 审查：F1 [中] 甲\n") == ["F1", "F2"]
assert forms_mod.parse_prior_findings_text("待处置问题：F2, F1, F2\n") == ["F1", "F2"]
assert forms_mod.parse_prior_findings_text("# 普通任务书\nA1 [测试] x → y\n") == []
assert forms_mod.parse_prior_findings_text("# 普通任务书\n- 说明：示例 F9 [中]；1. [阻断] F8\n") == []
assert forms_mod.parse_prior_findings_text("# 普通任务书\n说明：上一轮审查判了 NO，参考 F7。\n") == []
wt = os.path.join(root, "_tmp", "wt-formpriow")
box = os.path.join(root, "_tmp", "form-prio-box")
shutil.rmtree(box, ignore_errors=True); os.makedirs(box)
for n in ("form", "forms.py"):
    shutil.copy2(os.path.join(H, "scripts", n), os.path.join(box, n))
os.chmod(os.path.join(box, "form"), 0o755)
env = dict(os.environ); env["PATH"] = box + os.pathsep + env.get("PATH", "")
def run(*args):
    q = subprocess.run(args, cwd=wt, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return q.returncode, q.stdout
def config(job, rnd, brief):
    for fn in ("form-state.json", "result.json"):
        try: os.unlink(os.path.join(wt, "_tmp", "evidence", fn))
        except FileNotFoundError: pass
    bp = os.path.join(box, job + ".md")
    open(bp, "w", encoding="utf-8").write(brief)
    p = subprocess.run(["python3", os.path.join(box, "forms.py"), "config", "--brief", bp, "--job", job,
                        "--step", "build", "--round", rnd, "--dir", box], cwd=wt, text=True,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert p.returncode == 0, (job, p.returncode, p.stdout)
    return bp, json.load(open(os.path.join(box, "form.json"), encoding="utf-8"))
evdir = os.path.join(wt, "_tmp", "evidence"); os.makedirs(evdir, exist_ok=True)
open(os.path.join(evdir, "a2.txt"), "w", encoding="utf-8").write("按钮显示\n")
rwroot = tempfile.mkdtemp(dir=T)
bd = os.path.join(rwroot, "_tmp", "factory", "rwgen"); os.makedirs(bd)
open(os.path.join(bd, "brief.md"), "w", encoding="utf-8").write(
    "角色：作者\n资源：cpu=0.1 mem=0.1\n# 任务\n## 判据\n- A1 [测试] true → 退出 0\n- A2 [界面] 看按钮 → 按钮显示\n")
plan = {"author_job": "rwgen", "files": ["scripts/a.py"], "steps": {
    "审查": {"status": "FAIL", "out": "/tmp/o1", "findings": [
        {"id": "F2", "severity": "轻", "where": "scripts/a.py:2", "what": "问题二", "expect": "改好"}]},
    "验收": {"status": "FAIL", "out": "/tmp/o2", "findings": [
        {"id": "F1", "severity": "中", "where": "scripts/a.py:1", "what": "问题一", "expect": "改好"}]}}}
rwtext, _ = pump.write_rework(rwroot, {"rounds": {"rwgen": 1}}, "rwgen", plan)
assert "## 没过的问题" in rwtext and "F1 [中]" in rwtext and "F2 [轻]" in rwtext, rwtext
assert rwtext.index("F2 [轻]") < rwtext.index("F1 [中]"), rwtext
bp, cfg = config("formprior", "r-prior", rwtext)
assert cfg.get("prior_findings") == ["F1", "F2"], cfg.get("prior_findings")
rc, out = run("form", "check", "A1", "--", "true"); assert rc == 0, (rc, out)
rc, out = run("form", "item", "A2", "PASS", "--got", "按钮显示", "--evidence", "_tmp/evidence/a2.txt")
assert rc == 0, (rc, out)
rc, out = run("form", "resolve", "F1", "--as", "fixed", "--why", "已修"); assert rc == 0, (rc, out)
rc, out = run("form", "submit", "PASS", "--why", "只核销了 F1")
assert rc == 2 and "form resolve F2" in out, ("漏 F2 应退 2 并提示 form resolve F2", rc, out)
rc, out = run("form", "resolve", "F2", "--as", "wontfix", "--why", "刻意保留"); assert rc == 0, (rc, out)
rc, out = run("form", "submit", "PASS", "--why", "两条都核销")
assert rc == 0, (rc, out)
outp = os.path.join(T, "formprior-collect.json")
p = subprocess.run(["python3", os.path.join(box, "forms.py"), "collect", "--job", "formprior", "--step", "build",
                    "--round", "r-prior", "--out", outp, "--brief", bp, "--worktree", wt],
                   cwd=wt, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
assert p.returncode == 0, (p.returncode, p.stdout)
x = json.load(open(outp, encoding="utf-8"))
assert x.get("valid") is True and x.get("status") == "PASS", x
rids = sorted(r.get("id") for r in (x.get("resolutions") or []))
assert rids == ["F1", "F2"], x.get("resolutions")
plain = "角色：作者\n资源：cpu=0.1 mem=0.1\n# 任务\n## 判据\n- A1 [测试] true → 退出 0\n- A2 [界面] 看按钮 → 按钮显示\n"
bp2, cfg2 = config("formplain", "r-plain", plain)
assert cfg2.get("prior_findings") == [], cfg2.get("prior_findings")
rc, out = run("form", "check", "A1", "--", "true"); assert rc == 0, (rc, out)
rc, out = run("form", "item", "A2", "PASS", "--got", "按钮显示", "--evidence", "_tmp/evidence/a2.txt")
assert rc == 0, (rc, out)
rc, out = run("form", "submit", "PASS", "--why", "普通任务书照旧过")
assert rc == 0, (rc, out)
print("FORMPRIOOK")
PYFORMPRIO
)"; a=$?
case "$fprio_out" in *FORMPRIOOK*) b=0;; (*) b=1;; esac
[ "$a$b" = 00 ] || { echo "--f16 write_rework prior_findings 核销--"; printf '%s\n' "$fprio_out" | tail -35; }
ok "真实 write_rework 的「## 没过的问题」节生成 form.json：prior_findings 含 F1/F2；只核销 F1 漏 F2 时 submit PASS 退 2 并提示 form resolve F2；补齐后 submit PASS 退 0、collect valid=true 且 resolutions 含 F1/F2；普通任务书无 prior_findings 照旧 PASS 退 0 $a$b" $(( a | b ))

# f17. T03：严重度别名 低 -> 轻
python3 - "$H" <<'PYLOW'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import forms
assert forms.canonical_severity("低") == "轻", forms.canonical_severity("低")
assert forms.canonical_severity("轻") == "轻"
PYLOW
ok "canonical_severity(\"低\") == \"轻\"" $?

# f18. T06：_tmp 或 _tmp/evidence 本身是软链接时 norm_evidence 拒绝并返回清晰错误
python3 - "$H" "$T" <<'PYFEVID'
import os, shutil, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import forms
# 1) _tmp/evidence 指向工作树外
wt = tempfile.mkdtemp(dir=T)
outside = tempfile.mkdtemp(dir=T)
open(os.path.join(outside, "a.txt"), "w", encoding="utf-8").write("x")
os.makedirs(os.path.join(wt, "_tmp"), exist_ok=True)
os.symlink(outside, os.path.join(wt, "_tmp", "evidence"))
rel, real, why = forms.norm_evidence("_tmp/evidence/a.txt", wt)
assert rel is None and real is None and "软链接" in why and "工作树外" in why, (rel, real, why)
# 2) _tmp 本身是软链接
wt2 = tempfile.mkdtemp(dir=T)
outside2 = tempfile.mkdtemp(dir=T)
os.makedirs(os.path.join(outside2, "evidence"))
open(os.path.join(outside2, "evidence", "a.txt"), "w", encoding="utf-8").write("x")
os.symlink(outside2, os.path.join(wt2, "_tmp"))
rel, real, why = forms.norm_evidence("_tmp/evidence/a.txt", wt2)
assert rel is None and real is None and "软链接" in why, (rel, real, why)
# 3) _tmp/evidence 指向工作树内也仍按软链接拒绝
wt3 = tempfile.mkdtemp(dir=T)
os.makedirs(os.path.join(wt3, "_tmp", "real-evidence"))
open(os.path.join(wt3, "_tmp", "real-evidence", "a.txt"), "w", encoding="utf-8").write("x")
os.symlink(os.path.join(wt3, "_tmp", "real-evidence"), os.path.join(wt3, "_tmp", "evidence"))
rel, real, why = forms.norm_evidence("_tmp/evidence/a.txt", wt3)
assert rel is None and real is None and "软链接" in why, (rel, real, why)
# 4) 正常目录照放行
wt4 = tempfile.mkdtemp(dir=T)
os.makedirs(os.path.join(wt4, "_tmp", "evidence"))
open(os.path.join(wt4, "_tmp", "evidence", "a.txt"), "w", encoding="utf-8").write("x")
rel, real, why = forms.norm_evidence("_tmp/evidence/a.txt", wt4)
assert rel == "_tmp/evidence/a.txt" and why == "", (rel, real, why)
print("FORMEVIDOK")
PYFEVID
r=$?
[ "$r" = 0 ] || echo "--f18 norm_evidence 软链证据根--"
ok "norm_evidence 拒绝 _tmp 或 _tmp/evidence 本身为软链接（含指到仓外及仓内），正常证据仍通过" "$r"
