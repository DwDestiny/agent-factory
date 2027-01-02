echo "== 单项目质量闭环（入队硬检查、拆活要点、园丁三栏、质量去重）"

cd "$T/r" || exit 2
legacy_start_ready
plbrief() {   # plbrief <项目根> <活名>：一份能进队列的调研任务书
  local rr="$1" j="$2"
  rm -rf "$rr/_tmp/factory/$j" "$rr/.factory/queue/$j"
  mkdir -p "$rr/_tmp/factory/$j"
  printf '角色：调研\n资源：cpu=0.1 mem=0.1\n时限：2 分钟\n地盘：projloop/**\n预估：10 分 50 行\n# %s\n' "$j" > "$rr/_tmp/factory/$j/brief.md"
}

# 1. 没有 .factory/brief-check.sh 的项目照旧入队（负向核对：有钩子就会写记录，这里不能有）
rm -f .factory/brief-check.sh .factory/check-args
plbrief "$T/r" plnone
o="$(cd "$T/r" && bash "$F" add plnone 2>&1)"; r=$?
[ "$r" = 0 ] && has "$o" '已放进队列：plnone' && [ -f .factory/queue/plnone/brief.md ] && [ ! -e .factory/check-args ]; a=$?
[ "$a" = 0 ] || { echo "--plnone rc=$r--"; printf '%s\n' "$o"; }
ok "入队硬检查·没有 .factory/brief-check.sh 时 fac add 正常放行" $a
rm -rf .factory/queue/plnone

# 2. 可执行钩子退出 0 放行；它拿到的位置参数、工作目录和 FAC_* 环境变量都正确（负向核对：参数传错，下面逐行比对红）
cat > .factory/brief-check.sh <<'E'
#!/usr/bin/env bash
{
  printf 'arg1=%s\n' "$1"
  printf 'arg2=%s\n' "$2"
  printf 'arg3=%s\n' "$3"
  printf 'pwd=%s\n' "$PWD"
  printf 'eroot=%s\n' "$FAC_PROJECT_ROOT"
  printf 'ejob=%s\n' "$FAC_JOB"
  printf 'erole=%s\n' "$FAC_ROLE"
} > .factory/check-args
printf '钩子 stdout 原样\n'
exit 0
E
chmod +x .factory/brief-check.sh
plbrief "$T/r" plok
o="$(cd "$T/r" && bash "$F" add plok 2>&1)"; r=$?
exp="$T/r/_tmp/factory/plok/brief.md"
[ "$r" = 0 ] && [ -f .factory/queue/plok/brief.md ] && has "$o" '钩子 stdout 原样' \
  && [ "$(sed -n '1p' .factory/check-args)" = "arg1=$exp" ] \
  && [ "$(sed -n '2p' .factory/check-args)" = "arg2=plok" ] \
  && [ "$(sed -n '3p' .factory/check-args)" = "arg3=调研" ] \
  && [ "$(sed -n '4p' .factory/check-args)" = "pwd=$T/r" ] \
  && [ "$(sed -n '5p' .factory/check-args)" = "eroot=$T/r" ] \
  && [ "$(sed -n '6p' .factory/check-args)" = "ejob=plok" ] \
  && [ "$(sed -n '7p' .factory/check-args)" = "erole=调研" ]; a=$?
[ "$a" = 0 ] || { echo "--plok rc=$r--"; printf '%s\n' "$o"; cat .factory/check-args 2>&1; }
ok "入队硬检查·可执行钩子退出 0 放行，并收到 <任务书绝对路径> <活名> <角色>、项目根工作目录和 FAC_PROJECT_ROOT/FAC_JOB/FAC_ROLE" $a
rm -rf .factory/queue/plok

# 3. 可执行钩子退出非 0：拒绝入队、不留空队列目录，stdout/stderr 原样透出并带固定提示（负向核对：不拦或漏一边输出，红）
cat > .factory/brief-check.sh <<'E'
#!/usr/bin/env bash
printf '钩子 stdout：这条必须看到\n'
printf '钩子 stderr：这条也必须看到\n' >&2
exit 7
E
chmod +x .factory/brief-check.sh
plbrief "$T/r" plbad
o="$(cd "$T/r" && bash "$F" add plbad 2>&1)"; r=$?
[ "$r" != 0 ] && has "$o" '钩子 stdout：这条必须看到' && has "$o" '钩子 stderr：这条也必须看到' \
  && has "$o" '被项目自定任务书检查拦下（.factory/brief-check.sh），按上面提示改好再 fac add' \
  && [ ! -e .factory/queue/plbad ]; a=$?
[ "$a" = 0 ] || { echo "--plbad rc=$r--"; printf '%s\n' "$o"; ls -la .factory/queue/plbad 2>&1; }
ok "入队硬检查·钩子非 0 拒绝入队、不留 .factory/queue/<活名>，stdout/stderr 完整透出并指明 brief-check.sh" $a

# 4. chmod +x 提示的正反两面：没有执行权限只提醒且放行（钩子内容再坏也不跑）；加上 +x 后同一个钩子真生效拦下
chmod 0644 .factory/brief-check.sh
plbrief "$T/r" plnox
o="$(cd "$T/r" && bash "$F" add plnox 2>&1)"; r=$?
[ "$r" = 0 ] && [ -f .factory/queue/plnox/brief.md ] && has "$o" '没有执行权限' && has "$o" 'chmod +x .factory/brief-check.sh' && ! has "$o" '钩子 stdout：这条必须看到'; a=$?
[ "$a" = 0 ] || { echo "--plnox rc=$r--"; printf '%s\n' "$o"; }
ok "入队硬检查·脚本存在但无 +x：一行温和提醒并照常放行，提示 chmod +x .factory/brief-check.sh" $a
chmod +x .factory/brief-check.sh
plbrief "$T/r" plnox2
o="$(cd "$T/r" && bash "$F" add plnox2 2>&1)"; r=$?
[ "$r" != 0 ] && has "$o" '被项目自定任务书检查拦下' && [ ! -e .factory/queue/plnox2 ]; b=$?
[ "$b" = 0 ] || { echo "--plnox2 rc=$r--"; printf '%s\n' "$o"; }
ok "入队硬检查·照提醒 chmod +x 后同一钩子真生效（反向证明提示和代码一致）" $b
rm -rf .factory/queue/plnox

# 5. FAC_BRIEF_CHECK_TMO 的正反两面：短超时把慢钩子按非 0 拦下；按提示放宽后同一路径放行
cat > .factory/brief-check.sh <<'E'
#!/usr/bin/env bash
sleep 5
exit 0
E
chmod +x .factory/brief-check.sh
plbrief "$T/r" pltmo
o="$(cd "$T/r" && FAC_BRIEF_CHECK_TMO=0.2 bash "$F" add pltmo 2>&1)"; r=$?
[ "$r" != 0 ] && has "$o" '项目任务书检查超时' && has "$o" 'FAC_BRIEF_CHECK_TMO' && has "$o" '被项目自定任务书检查拦下' && [ ! -e .factory/queue/pltmo ]; a=$?
[ "$a" = 0 ] || { echo "--pltmo rc=$r--"; printf '%s\n' "$o"; }
ok "入队硬检查·钩子超时按非 0 拦下，提示可用 FAC_BRIEF_CHECK_TMO 调整" $a
cat > .factory/brief-check.sh <<'E'
#!/usr/bin/env bash
sleep 0.1
exit 0
E
chmod +x .factory/brief-check.sh
plbrief "$T/r" pltmok
o="$(cd "$T/r" && FAC_BRIEF_CHECK_TMO=3 bash "$F" add pltmok 2>&1)"; r=$?
[ "$r" = 0 ] && [ -f .factory/queue/pltmok/brief.md ] && ! has "$o" '项目任务书检查超时'; b=$?
[ "$b" = 0 ] || { echo "--pltmok rc=$r--"; printf '%s\n' "$o"; }
ok "入队硬检查·按提示设置 FAC_BRIEF_CHECK_TMO 放宽后钩子放行（反向证明提示和代码一致）" $b
rm -rf .factory/queue/pltmok

# 6. 项目根路径带空格和中文、从子目录调用 fac add：钩子仍按项目根解析，任务书路径绝对且安全传递
P2="$T/项目 空格"
git clone -q "$T/o.git" "$P2" 2>/dev/null
mkdir -p "$P2/.factory" "$P2/_tmp/factory" "$P2/子 目录"
legacy_start_ready --root "$P2"
cat > "$P2/.factory/brief-check.sh" <<'E'
#!/usr/bin/env bash
{
  printf 'arg1=%s\n' "$1"
  printf 'pwd=%s\n' "$PWD"
  printf 'eroot=%s\n' "$FAC_PROJECT_ROOT"
} > .factory/check-args
exit 0
E
chmod +x "$P2/.factory/brief-check.sh"
plbrief "$P2" plspace
o="$(cd "$P2/子 目录" && bash "$F" add plspace 2>&1)"; r=$?
[ "$r" = 0 ] && [ -f "$P2/.factory/queue/plspace/brief.md" ] \
  && [ "$(sed -n '1p' "$P2/.factory/check-args")" = "arg1=$P2/_tmp/factory/plspace/brief.md" ] \
  && [ "$(sed -n '2p' "$P2/.factory/check-args")" = "pwd=$P2" ] \
  && [ "$(sed -n '3p' "$P2/.factory/check-args")" = "eroot=$P2" ]; a=$?
[ "$a" = 0 ] || { echo "--plspace rc=$r--"; printf '%s\n' "$o"; cat "$P2/.factory/check-args" 2>&1; }
ok "入队硬检查·项目根含空格和中文、从子目录调用 fac add：钩子按 <项目根> 解析且参数安全引用" $a
rm -f .factory/brief-check.sh .factory/check-args

# 7. fac split 没有单项目 split-* skill 时，末尾给建模板引导；模板本身不超过 1200 字节且有固定三节
rm -rf .agents/skills/split-* .claude
o="$(cd "$T/r" && bash "$F" split 2>&1)"; r=$?
sz="$(wc -c < "$H/assets/examples/split-skill.md" | tr -d ' ')"
tpl="$(cat "$H/assets/examples/split-skill.md")"
[ "$r" = 0 ] && has "$o" '还没有单项目拆活 skill，可从 assets/examples/split-skill.md 建到 .agents/skills/split-<项目名>/SKILL.md，并在 .claude/skills/ 建相对软链' \
  && [ "$sz" -le 1200 ] && has "$tpl" '模块地盘切法' && has "$tpl" '任务书必查清单' && has "$tpl" '常见返工陷阱' && has "$tpl" '.factory/brief-check.sh' && has "$tpl" '反例' && has "$tpl" '正例'; a=$?
[ "$a" = 0 ] || { echo "--split missing rc=$r size=$sz--"; printf '%s\n' "$o"; }
ok "fac split·没有 split-* 时给建模板引导；split-skill 模板 ≤1200 字节且固定三节、提醒能升硬拦先升" $a

# 8. .agents 里匹配项目名的优先；.claude 软链指同一份不重复读。删掉 .agents 后能回退读 .claude
mkdir -p .agents/skills/split-r .agents/skills/split-other .claude
printf '# r 项目要点\n哨兵-匹配项目名\n' > .agents/skills/split-r/SKILL.md
printf '# 别的\n哨兵-不该优先\n' > .agents/skills/split-other/SKILL.md
ln -s ../.agents/skills .claude/skills
o="$(cd "$T/r" && bash "$F" split 2>&1)"; r=$?
cnt="$(printf '%s\n' "$o" | grep -c '本项目拆活要点（来自')"
[ "$r" = 0 ] && has "$o" '本项目拆活要点（来自 `.agents/skills/split-r/SKILL.md`）' && has "$o" '哨兵-匹配项目名' && ! has "$o" '哨兵-不该优先' && ! has "$o" '已超 4 KB' && [ "$cnt" = 1 ]; a=$?
[ "$a" = 0 ] || { echo "--split agents rc=$r cnt=$cnt--"; printf '%s\n' "$o"; }
ok "fac split·.agents/skills/split-<项目名> 优先打印摘要且不报超限；.claude 软链指同一份不重复读" $a
rm -rf .agents/skills/split-r .agents/skills/split-other .claude
mkdir -p .claude/skills/split-r
printf '# 兼容路径\n哨兵-claude\n' > .claude/skills/split-r/SKILL.md
o="$(cd "$T/r" && bash "$F" split 2>&1)"; r=$?
[ "$r" = 0 ] && has "$o" '本项目拆活要点（来自 `.claude/skills/split-r/SKILL.md`）' && has "$o" '哨兵-claude'; b=$?
[ "$b" = 0 ] || { echo "--split claude rc=$r--"; printf '%s\n' "$o"; }
ok "fac split·.agents 没有 split-* 时回退读 .claude/skills/split-*" $b

# 9. 体积闸按 UTF-8 文件字节数：4096 字节不告警，4097 字节告警；FAC_SPLIT_SKILL_MAX_B 覆盖后也按新边界正反向生效
rm -rf .claude .agents/skills/split-*
mkdir -p .agents/skills/split-r
skf="$T/r/.agents/skills/split-r/SKILL.md"
python3 - "$skf" <<'PY'
import sys
open(sys.argv[1], "w", encoding="utf-8").write("x" * 4096)
PY
o="$(cd "$T/r" && bash "$F" split 2>&1)"; r=$?
[ "$r" = 0 ] && ! has "$o" '已超 4 KB'; a=$?
python3 - "$skf" <<'PY'
import sys
open(sys.argv[1], "w", encoding="utf-8").write("x" * 4097)
PY
o2="$(cd "$T/r" && bash "$F" split 2>&1)"; r2=$?
[ "$r2" = 0 ] && has "$o2" '项目拆活 skill 已超 4 KB，请先把能机械判定的条目升成 `.factory/brief-check.sh` 硬拦截脚本，再精简散文'; b=$?
python3 - "$skf" <<'PY'
import sys
open(sys.argv[1], "w", encoding="utf-8").write("汉" * 1365)   # 4095 字节，1365 字符
PY
o_cn_ok="$(cd "$T/r" && bash "$F" split 2>&1)"; r_cn_ok=$?
python3 - "$skf" <<'PY'
import sys
open(sys.argv[1], "w", encoding="utf-8").write("汉" * 1366)   # 4098 字节，1366 字符（按字符数判会误放行）
PY
o_cn_hi="$(cd "$T/r" && bash "$F" split 2>&1)"; r_cn_hi=$?
[ "$r_cn_ok" = 0 ] && ! has "$o_cn_ok" '已超 4 KB' && [ "$r_cn_hi" = 0 ] && has "$o_cn_hi" '已超 4 KB'; cn=$?
python3 - "$skf" <<'PY'
import sys
open(sys.argv[1], "w", encoding="utf-8").write("x" * 100)
PY
o3="$(cd "$T/r" && FAC_SPLIT_SKILL_MAX_B=200 bash "$F" split 2>&1)"; r3=$?
o4="$(cd "$T/r" && FAC_SPLIT_SKILL_MAX_B=50 bash "$F" split 2>&1)"; r4=$?
[ "$r3" = 0 ] && ! has "$o3" '已超 4 KB' && [ "$r4" = 0 ] && has "$o4" '已超 4 KB' && has "$o4" '当前上限 50 字节（FAC_SPLIT_SKILL_MAX_B 可改）'; c=$?
[ "$(( a | b | c | cn ))" = 0 ] || { echo "--split size a=$a b=$b c=$c cn=$cn--"; printf '%s\n' "$o2" "$o_cn_hi" "$o3" "$o4" | tail -30; }
ok "fac split·skill 体积按文件字节数：4096 B 放、4097 B 醒目提醒先升 brief-check 再精简；多字节中文 4095/4098 B 与 FAC_SPLIT_SKILL_MAX_B 覆盖正反向一致" $(( a | b | c | cn ))
rm -rf .agents/skills/split-*

# 10. 园丁模板固定三栏和路径；质量提醒/唤醒园丁按 accepts.tsv 失败集合去重：满 1 小时、只新增 VERIFIED 都不重复，新增非 VERIFIED 才再叫
gtpl="$(cat "$H/assets/templates/brief-garden-sweep.md")"
has "$gtpl" '升硬拦' && has "$gtpl" '.factory/brief-check.sh' && has "$gtpl" '.agents/skills/verify-<项目>/ctl' \
  && has "$gtpl" '进拆活' && has "$gtpl" '切法/上下文陷阱' && has "$gtpl" '.agents/skills/split-<项目>/SKILL.md' && has "$gtpl" '≤4 KB' \
  && has "$gtpl" '进验收' && has "$gtpl" 'features/' && has "$gtpl" '不另建第二套验收 skill'; a=$?
ok "园丁模板·末尾固定三栏：升硬拦进 brief-check/verify ctl、进拆活进 split 且 ≤4 KB、进验收补已有 verify features/SKILL" $a
qout="$(python3 - "$H" <<'PY' 2>&1
import json, os, sys, tempfile, shutil
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import pump

def write_rows(path, rows):
    with open(path, "w", encoding="utf-8") as f:
        for row in rows:
            f.write("\t".join(row) + "\n")

def read_events(root):
    p = os.path.join(root, ".factory", "pump", "events.jsonl")
    try:
        return open(p, encoding="utf-8").read()
    except OSError:
        return ""

# 质量提醒：同一批失败满 1 小时不重复；只新增 VERIFIED 也不重复；新增 NOT_VERIFIED 才再叫
root = tempfile.mkdtemp(prefix="plq-")
os.makedirs(os.path.join(root, "_tmp", "factory"))
acc = os.path.join(root, "_tmp", "factory", "accepts.tsv")
write_rows(acc, [("t1", "v", "wr1", "e", "NOT_VERIFIED"), ("t2", "v", "wr2", "e", "NOT_VERIFIED"), ("t3", "v", "wr3", "e", "NOT_VERIFIED")])
st = {}
d = {"quality_level": "warn", "accept_passed": 0, "accept_total": 3, "quality_failed": ["wr1(NOT_VERIFIED)"]}
r1 = pump.emit_quality_signal(root, st, d)
st["quality_alert"]["t"] -= 7200
r2 = pump.emit_quality_signal(root, st, d)
with open(acc, "a", encoding="utf-8") as f:
    f.write("t4\tv\twrpass\te\tVERIFIED\n")
    f.write("t4b\tv\twrenv\te\tNOT_VERIFIED\t环境失败\n")
d.update({"accept_passed": 1, "accept_total": 4})
r3 = pump.emit_quality_signal(root, st, d)
with open(acc, "a", encoding="utf-8") as f:
    f.write("t5\tv\twr4\te\tNOT_VERIFIED\n")
d.update({"accept_total": 5, "quality_failed": ["wr1(NOT_VERIFIED)", "wr4(NOT_VERIFIED)"]})
r4 = pump.emit_quality_signal(root, st, d)
ev = read_events(root)
assert (r1, r2, r3, r4) == ("warn", "", "", "warn"), (r1, r2, r3, r4)
assert sum(1 for line in ev.splitlines() if json.loads(line).get("reason") == "质量提醒") == 2, ev
assert ".factory/brief-check.sh" in ev and "split-<项目>" in ev and "verify-<项目>" in ev and "必做反思" in ev and "wr1(NOT_VERIFIED)" in ev, ev
shutil.rmtree(root)

# 唤醒园丁：同样去重；自动排出的巡园任务书带三栏和三个落点
root = tempfile.mkdtemp(prefix="plg-")
os.makedirs(os.path.join(root, "_tmp", "factory"))
os.makedirs(os.path.join(root, ".factory"))
open(os.path.join(root, ".factory", "weeds.md"), "w", encoding="utf-8").write("# 台账\n")
acc = os.path.join(root, "_tmp", "factory", "accepts.tsv")
write_rows(acc, [("t%d" % i, "v", "gr%d" % i, "e", "NOT_VERIFIED") for i in range(5)])
st = {}
d = {"quality_level": "garden", "accept_passed": 0, "accept_total": 5, "quality_failed": ["gr0(NOT_VERIFIED)"]}
r1 = pump.emit_quality_signal(root, st, d)
assert r1, "garden first not emitted"
st["quality_alert"]["t"] -= 7200
r2 = pump.emit_quality_signal(root, st, d)
with open(acc, "a", encoding="utf-8") as f:
    f.write("tp\tv\tgrpass\te\tVERIFIED\n")
d.update({"accept_passed": 1, "accept_total": 6})
r3 = pump.emit_quality_signal(root, st, d)
with open(acc, "a", encoding="utf-8") as f:
    f.write("t6\tv\tgr5\te\tNOT_VERIFIED\n")
d.update({"accept_total": 7, "quality_failed": ["gr0(NOT_VERIFIED)", "gr5(NOT_VERIFIED)"]})
r4 = pump.emit_quality_signal(root, st, d)
ev = read_events(root)
assert (r2, r3) == ("", ""), (r1, r2, r3, r4)
assert r4, "new failure did not emit"
assert sum(1 for line in ev.splitlines() if json.loads(line).get("reason") == "唤醒园丁") == 2, ev
qdir = os.path.join(root, ".factory", "queue")
briefs = []
if os.path.isdir(qdir):
    for name in os.listdir(qdir):
        p = os.path.join(qdir, name, "brief.md")
        if name.startswith("garden-sweep-q") and os.path.isfile(p):
            briefs.append(open(p, encoding="utf-8").read())
assert briefs, "no garden sweep brief"
gb = briefs[0]
for needle in ("升硬拦", "进拆活", "进验收", ".factory/brief-check.sh", "split-<项目>", "verify-<项目>"):
    assert needle in gb, needle
shutil.rmtree(root)
print("quality-dedupe-ok warn-events=2 garden-events=2")
PY
)"; qr=$?
[ "$qr" = 0 ] && has "$qout" 'quality-dedupe-ok warn-events=2 garden-events=2'; b=$?
[ "$b" = 0 ] || { echo "--quality dedupe rc=$qr--"; printf '%s\n' "$qout"; }
ok "质量信号·满 1 小时或只新增 VERIFIED 不拿同一批失败重复叫；新增非 VERIFIED 才再叫，叫醒和园丁任务书都点明 brief-check/split/verify 三落点" $b

# 11. 新56：判据里显式引用的本仓 scripts/、references/、.agents/skills/ 路径必须真实存在；
#      作者活本轮要新建的文件可用 地盘： 声明豁免，_tmp/ 与 /tmp/ 里的反例/临时目录示例不误拦
#      （负向核对：不扫仓内路径，missing/multi 两条退 0 红；不看 地盘： 声明，declared 退 2 红；
#       把 _tmp/、/tmp/ 示例也当仓内路径，tmp 那条退 2 红）
mkdir -p "$T/n56"
cat > "$T/n56/missing.md" <<'E56'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] python3 scripts/no_such_file.py → 退出 0
E56
cat > "$T/n56/multi.md" <<'E56'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] test -f `.agents/skills/verify-factory/features/no_such.md` -a -f "references/no_such.md" → 退出 0
E56
cat > "$T/n56/declared.md" <<'E56'
角色：作者
地盘：scripts/no_such_file.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] python3 scripts/no_such_file.py → 退出 0
E56
cat > "$T/n56/declared-dir.md" <<'E56'
角色：作者
地盘：scripts/newfan/
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] python3 scripts/newfan/no_such_file.py → 退出 0
E56
cat > "$T/n56/real.md" <<'E56'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] python3 scripts/forms.py --help → 退出 0
- A2 [测试] test -f .agents/skills/verify-factory/features/ci-kit.md -a -f references/learn.md → 退出 0
E56
cat > "$T/n56/tmp.md" <<'E56'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] ls _tmp/scripts/no_such_file.py /tmp/scripts/no_such_file.py → 退出 0
E56
(cd "$H" && bash .factory/brief-check.sh "$T/n56/missing.md" testjob 作者) > "$T/n56/missing.out" 2>&1; a=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/multi.md" testjob 作者) > "$T/n56/multi.out" 2>&1; b=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/declared.md" testjob 作者) > "$T/n56/declared.out" 2>&1; c=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/declared-dir.md" testjob 作者) > "$T/n56/declared-dir.out" 2>&1; d=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/real.md" testjob 作者) > "$T/n56/real.out" 2>&1; e=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/tmp.md" testjob 作者) > "$T/n56/tmp.out" 2>&1; f=$?
[ "$a" = 2 ] && has "$(cat "$T/n56/missing.out")" '判据引用的仓库路径不存在' && has "$(cat "$T/n56/missing.out")" 'scripts/no_such_file.py' \
  && [ "$b" = 2 ] && has "$(cat "$T/n56/multi.out")" '.agents/skills/verify-factory/features/no_such.md' && has "$(cat "$T/n56/multi.out")" 'references/no_such.md' \
  && [ "$c" = 0 ] && [ ! -s "$T/n56/declared.out" ] \
  && [ "$d" = 0 ] && [ ! -s "$T/n56/declared-dir.out" ] \
  && [ "$e" = 0 ] && [ ! -s "$T/n56/real.out" ] \
  && [ "$f" = 0 ] && [ ! -s "$T/n56/tmp.out" ]; r=$?
[ $r = 0 ] || { echo "--n56 a=$a b=$b c=$c d=$d e=$e f=$f--"; cat "$T/n56/missing.out" "$T/n56/multi.out" "$T/n56/declared.out" "$T/n56/declared-dir.out" "$T/n56/real.out" "$T/n56/tmp.out" 2>/dev/null; }
ok "入队硬检查·新56：判据引用不存在 scripts/references/.agents 路径退 2 并点名；地盘声明新文件、真实存在路径与 _tmp//tmp 示例退 0" $r

# 12. 新56 补：无扩展名脚本与 ./ 前缀同样做路径预检；地盘： 通配符豁免本轮新建文件
#     （负向核对：只认 .py/.sh/.mjs/.md 白名单，extless 两条退 0 红；不剥 ./ 前缀，dotslash 退 0 红；
#      地盘不认 fnmatch 通配，wildcard 退 2 红；把真实存在无扩展名 scripts/fac 误判缺失，real-extless 退 2 红）
cat > "$T/n56/extless.md" <<'E56'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] python3 .agents/skills/verify-factory/scripts/ctl --help → 退出 0
- A2 [测试] bash scripts/no_such_script → 退出 0
E56
cat > "$T/n56/dotslash.md" <<'E56'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] python3 ./scripts/no_such_dotslash.py → 退出 0
- A2 [测试] test -f ./.agents/skills/verify-factory/scripts/ctl → 退出 0
- A3 [测试] cat ./references/no_such.md → 退出 0
E56
cat > "$T/n56/wildcard.md" <<'E56'
角色：作者
地盘：scripts/newfan/*.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] python3 scripts/newfan/tool.py --help → 退出 0
E56
cat > "$T/n56/real-extless.md" <<'E56'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] bash scripts/fac --help → 退出 0
- A2 [测试] test -f ./scripts/forms.py -a -f .agents/skills/verify-factory/features/health-score.md → 退出 0
E56
(cd "$H" && bash .factory/brief-check.sh "$T/n56/extless.md" testjob 作者) > "$T/n56/extless.out" 2>&1; a=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/dotslash.md" testjob 作者) > "$T/n56/dotslash.out" 2>&1; b=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/wildcard.md" testjob 作者) > "$T/n56/wildcard.out" 2>&1; c=$?
(cd "$H" && bash .factory/brief-check.sh "$T/n56/real-extless.md" testjob 作者) > "$T/n56/real-extless.out" 2>&1; d=$?
[ "$a" = 2 ] && has "$(cat "$T/n56/extless.out")" '判据引用的仓库路径不存在' && has "$(cat "$T/n56/extless.out")" '.agents/skills/verify-factory/scripts/ctl' && has "$(cat "$T/n56/extless.out")" 'scripts/no_such_script' \
  && [ "$b" = 2 ] && has "$(cat "$T/n56/dotslash.out")" 'scripts/no_such_dotslash.py' && has "$(cat "$T/n56/dotslash.out")" '.agents/skills/verify-factory/scripts/ctl' && has "$(cat "$T/n56/dotslash.out")" 'references/no_such.md' \
  && [ "$c" = 0 ] && [ ! -s "$T/n56/wildcard.out" ] \
  && [ "$d" = 0 ] && [ ! -s "$T/n56/real-extless.out" ]; r=$?
[ $r = 0 ] || { echo "--n56b a=$a b=$b c=$c d=$d--"; cat "$T/n56/extless.out" "$T/n56/dotslash.out" "$T/n56/wildcard.out" "$T/n56/real-extless.out" 2>/dev/null; }
ok "入队硬检查·新56补：无扩展名脚本与 ./ 前缀缺失路径退 2 并点名；地盘通配符豁免新建文件、真实存在无扩展名 scripts/fac 与已有文件退 0" $r

# 13. brief-check：origin/<分支> 两点/三点 diff 一律拦，合法基线 diff 放行；split-factory/SKILL.md ≤ 4096 B
mkdir -p "$T/nbc"
cat > "$T/nbc/three.md" <<'EBC'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] git diff --name-only origin/beta...HEAD → 退出 0
EBC
cat > "$T/nbc/two.md" <<'EBC'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] git diff origin/main → 退出 0
EBC
cat > "$T/nbc/stat.md" <<'EBC'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] git diff --stat origin/main..HEAD → 退出 0
EBC
cat > "$T/nbc/legit1.md" <<'EBC'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] git diff --name-only 06210167...HEAD | grep -q . → 退出 0
EBC
cat > "$T/nbc/legit2.md" <<'EBC'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] git diff --exit-code HEAD^..HEAD → 退出 0
EBC
cat > "$T/nbc/log.md" <<'EBC'
角色：作者
地盘：scripts/forms.py
预估：5 分 10 行
# 任务
## 判据
- A1 [测试] git log --oneline origin/beta..HEAD → 退出 0
EBC
(cd "$H" && bash .factory/brief-check.sh "$T/nbc/three.md" testjob 作者) > "$T/nbc/three.out" 2>&1; a=$?
(cd "$H" && bash .factory/brief-check.sh "$T/nbc/two.md" testjob 作者) > "$T/nbc/two.out" 2>&1; b=$?
(cd "$H" && bash .factory/brief-check.sh "$T/nbc/stat.md" testjob 作者) > "$T/nbc/stat.out" 2>&1; c=$?
(cd "$H" && bash .factory/brief-check.sh "$T/nbc/legit1.md" testjob 作者) > "$T/nbc/legit1.out" 2>&1; d=$?
(cd "$H" && bash .factory/brief-check.sh "$T/nbc/legit2.md" testjob 作者) > "$T/nbc/legit2.out" 2>&1; e=$?
(cd "$H" && bash .factory/brief-check.sh "$T/nbc/log.md" testjob 作者) > "$T/nbc/log.out" 2>&1; f=$?
skbytes=$(wc -c < "$H/.agents/skills/split-factory/SKILL.md" | tr -d ' ')
[ "$a" = 2 ] && has "$(cat "$T/nbc/three.out")" '判据中避免写 `git diff origin/<分支>`' \
  && [ "$b" = 2 ] && has "$(cat "$T/nbc/two.out")" '判据中避免写 `git diff origin/<分支>`' \
  && [ "$c" = 2 ] && has "$(cat "$T/nbc/stat.out")" '判据中避免写 `git diff origin/<分支>`' \
  && [ "$d" = 0 ] && [ ! -s "$T/nbc/legit1.out" ] \
  && [ "$e" = 0 ] && [ ! -s "$T/nbc/legit2.out" ] \
  && [ "$f" = 0 ] && [ ! -s "$T/nbc/log.out" ] \
  && [ "$skbytes" -le 4096 ]; r=$?
[ $r = 0 ] || { echo "--nbc a=$a b=$b c=$c d=$d e=$e f=$f sk=$skbytes--"; cat "$T/nbc"/*.out 2>/dev/null; }
ok "入队硬检查·origin diff 两点/三点一律拦、合法基线与 git log 放行、split-factory SKILL.md ≤ 4096 B" $r

# 14. 新91/新84：过程打分抽样跳过远程环境失败、额度耗尽、超时未起跑和空轮；第 5 列优先当轮留存的 out-<引擎>/brief.full.md，
#     老目录没有 brief.full.md 仍回退 brief.run.md。非空真失败（rc=1）仍排前面；打分同家、7 天前和已打过分仍排除
#     （负向核对：不过滤 rc=73/75/76/124/quota/空轮， rows 多出对应活名红；不优先 brief.full.md，第 5 列断言红）
python3 - "$H" <<'PYAUDITSAMPLE'
import contextlib, io, json, os, shutil, sys, tempfile, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import audit

fd = tempfile.mkdtemp(prefix="audit-sample-")
try:
    now = time.time()
    def iso(ts):
        return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts))
    def add(job, eng="enga", rc=0, stdout=b"report\n", raw=b"{}\n", quota=False, ts=None, full=None):
        out = os.path.join(fd, job, "out-" + eng)
        os.makedirs(os.path.join(fd, job), exist_ok=True)
        os.makedirs(out, exist_ok=True)
        if stdout is not None:
            open(os.path.join(out, "stdout.txt"), "wb").write(stdout)
        if raw is not None:
            open(os.path.join(out, "raw.ndjson"), "wb").write(raw)
        if quota:
            open(os.path.join(out, "quota-exhausted.txt"), "w", encoding="utf-8").write("quota\n")
        if full is not None:
            open(os.path.join(out, "brief.full.md"), "w", encoding="utf-8").write(full)
        open(os.path.join(fd, job, "brief.run.md"), "w", encoding="utf-8").write("# 返工后的新任务书\n")
        row = {"t": iso(now if ts is None else ts), "job": job, "engine": eng, "rc": rc, "role": "作者", "ver": "v-test"}
        with open(os.path.join(fd, "cost.jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
        return row

    bad = add("plbad", rc=1)
    good = add("plgood", rc=0, full="# 当轮留存任务书\n")
    add("plrc73", rc=73)
    add("plrc75", rc=75)
    add("plrc76", rc=76)
    add("plrc124", rc=124)
    add("plquota", quota=True)
    add("plemptyzero", stdout=b"", raw=b"")
    add("plemptyblank", stdout=b" \n\t\r\n", raw=None)
    done = add("pldone")
    add("plold", ts=now - 8 * 86400)
    add("plsame", eng="graderx")
    with open(os.path.join(fd, "grades.tsv"), "w", encoding="utf-8") as f:
        f.write("\t".join([done["t"], done["ver"], done["job"], done["engine"], "要求", "过", "证据", "避免"]) + "\n")

    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        audit.sample(fd, "20", "graderx")
    rows = [line.split("\t") for line in buf.getvalue().splitlines() if line.strip()]
    names = [r[0] for r in rows]
    assert names == ["plbad", "plgood"], (names, buf.getvalue())
    assert rows[0][4] == os.path.join(fd, "plbad", "brief.run.md"), rows[0]
    assert rows[1][4] == os.path.join(fd, "plgood", "out-enga", "brief.full.md"), rows[1]
    for skipped in ("plrc73", "plrc75", "plrc76", "plrc124", "plquota", "plemptyzero", "plemptyblank", "pldone", "plold", "plsame"):
        assert skipped not in names, (skipped, names)
finally:
    shutil.rmtree(fd)
PYAUDITSAMPLE
ok "过程打分抽样·新91/新84：跳过 rc=73/75/76/124、quota-exhausted 与 0B/空白 stdout 且空 raw 的空轮；brief.full.md 优先、老目录回退 brief.run.md，真失败排前且原过滤不变" $?

# 15. 新115：发版/体验文档活（地盘含 CHANGELOG.md 或 .factory/trial/）正文写的提交号必须在目标工作树 HEAD 祖先链里：
#     没合入的子提交、仓库里没有的提交都退 2 拦下并给出路；祖先提交放行；地盘不沾发版文档、或提交号只在 ```sh 程序代码块里，不查（markdown/无语言围栏照查，见 20）。
#     目标工作树按头部 工作树： 取（和 pump._brief_tree_root 同口径），点名的树不在就看当前仓库根。
#     （负向核对见 A1 撤修：去掉新115 那段，child/ghost/fallback 三条退 2 红）
mkdir -p "$T/n115"; N115W="$T/n115/wt"
rm -rf "$N115W"; git init -q "$N115W"
git -C "$N115W" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m base
n115_bsha="$(git -C "$N115W" rev-parse HEAD)"
n115_csha="$(git -C "$N115W" -c user.name=t -c user.email=t@example.invalid commit-tree 'HEAD^{tree}' -p HEAD -m child)"   # HEAD 的子提交，没并在任何分支上
n115brief() { printf '角色：作者\n工作树：%s\n地盘：%s\n预估：5 分 10 行\n# 任务\n\n%s\n\n## 判据\n- A1 [测试] echo ok → 退出 0\n' "$1" "$2" "$3" > "$T/n115/$4.md"; }
n115brief "$N115W" "CHANGELOG.md" "发版说明写：修复提交 \`$n115_csha\` 已合入。" child
n115brief "$N115W" ".factory/trial/0.16.md" "体验记录 commit: deadbeefcafe1234。" ghost
n115brief "_tmp/wt-n115-none" "CHANGELOG.md" "修复提交：deadbeefcafe1234 已合入。" fallback
n115brief "$N115W" "CHANGELOG.md" "发版说明写：修复提交 \`$n115_bsha\` 已合入。" ancestor
n115brief "$N115W" "scripts/forms.py" "修复提交 \`$n115_csha\` 已合入。" notdoc
n115brief "$N115W" "CHANGELOG.md" "说明：
\`\`\`sh
提交 $n115_csha
\`\`\`
完。" fenced
for nm in child ghost fallback ancestor notdoc fenced; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n115/$nm.md" testjob 作者) > "$T/n115/$nm.out" 2>&1; echo $? > "$T/n115/$nm.rc"
done
n115_c="$(cat "$T/n115/child.out")"; n115_g="$(cat "$T/n115/ghost.out")"; n115_f="$(cat "$T/n115/fallback.out")"
[ "$(cat "$T/n115/child.rc")" = 2 ] && has "$n115_c" "$n115_csha" && has "$n115_c" '不在 HEAD 祖先链里' \
  && has "$n115_c" '先合入依赖提交或变基到含该提交的基线再入队' && has "$n115_c" 'git merge-base --is-ancestor' \
  && [ "$(cat "$T/n115/ghost.rc")" = 2 ] && has "$n115_g" 'deadbeefcafe1234' && has "$n115_g" '这个仓库里没有这个提交' \
  && [ "$(cat "$T/n115/fallback.rc")" = 2 ] && has "$n115_f" '先合入依赖提交或变基到含该提交的基线再入队' \
  && [ "$(cat "$T/n115/ancestor.rc")" = 0 ] && [ ! -s "$T/n115/ancestor.out" ] \
  && [ "$(cat "$T/n115/notdoc.rc")" = 0 ] && [ ! -s "$T/n115/notdoc.out" ] \
  && [ "$(cat "$T/n115/fenced.rc")" = 0 ] && [ ! -s "$T/n115/fenced.out" ]; r=$?
[ $r = 0 ] || { echo "--n115--"; for nm in child ghost fallback ancestor notdoc fenced; do echo "# $nm rc=$(cat "$T/n115/$nm.rc")"; cut -c1-240 "$T/n115/$nm.out"; done; }
ok "入队硬检查·新115：发版/体验文档活引用没合入或不存在的提交退 2 并指路（先合入依赖提交或变基，判据加 merge-base --is-ancestor）；祖先提交放行，地盘不沾发版文档与只在 \`\`\`sh 程序代码块里的提交号不查，点名的工作树不在时看当前仓库根" $r

# 16. 新113：地盘动主桶而主桶余量 < 1000 B：退 0 不拦，stderr 写明当前字节数与余量，并提醒先做零信息损失精简或把示例挪到 assets/examples/；
#     余量够、或地盘不沾主桶时不提醒。（负向核对见 A1 撤修：把新113 那句改回旧文案，hint 断言红）
for p in "$T/n113/big" "$T/n113/small"; do mkdir -p "$p/references" "$p/assets/templates" "$p/scripts/selfcheck"; cp "$H/scripts/selfcheck/common.sh" "$p/scripts/selfcheck/"; done   # 带上分片表，项目根才认这份临时项目
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 37600)' "$T/n113/big/SKILL.md"   # 主桶 37600 B：余 400 B
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 20000)' "$T/n113/small/SKILL.md"
n113brief() { printf '角色：作者\n地盘：%s\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n\n## 判据\n- A1 [测试] ./fac selfcheck --only gates_hard → 退出 0\n' "$1" > "$T/n113/$2.md"; }
n113brief "SKILL.md" tight; n113brief "SKILL.md" roomy; n113brief "scripts/forms.py" other
FAC_PROJECT_ROOT="$T/n113/big" bash "$H/.factory/brief-check.sh" "$T/n113/tight.md" testjob 作者 > "$T/n113/tight.out" 2> "$T/n113/tight.err"; a=$?
FAC_PROJECT_ROOT="$T/n113/small" bash "$H/.factory/brief-check.sh" "$T/n113/roomy.md" testjob 作者 > "$T/n113/roomy.out" 2> "$T/n113/roomy.err"; b=$?
FAC_PROJECT_ROOT="$T/n113/big" bash "$H/.factory/brief-check.sh" "$T/n113/other.md" testjob 作者 > "$T/n113/other.out" 2> "$T/n113/other.err"; c=$?
[ "$a" = 0 ] && [ ! -s "$T/n113/tight.out" ] && has "$(cat "$T/n113/tight.err")" 'brief-check 提醒：主桶文字' \
  && has "$(cat "$T/n113/tight.err")" '37600 / 38000 字节，只剩 400 B' && has "$(cat "$T/n113/tight.err")" '零信息损失精简' \
  && has "$(cat "$T/n113/tight.err")" 'assets/examples/' \
  && [ "$b" = 0 ] && [ ! -s "$T/n113/roomy.err" ] && [ "$c" = 0 ] && [ ! -s "$T/n113/other.err" ]; r=$?
[ $r = 0 ] || { echo "--n113 a=$a b=$b c=$c--"; cat "$T/n113"/*.err "$T/n113"/*.out 2>/dev/null | cut -c1-300; }
ok "入队硬检查·新113：主桶余 400 B 且地盘动它时退 0，stderr 写明 37600/38000 字节、只剩 400 B 并提醒先做零信息损失精简或把示例挪到 assets/examples/；余量够或地盘不沾主桶不提醒" $r

# 16b. 新113 1000 B 预警边界：主桶与 plan 桶余量 950 B 触发、1200 B 不触发（阈值统一 < 1000 B）
for p in "$T/n113/edge950" "$T/n113/edge1200" "$T/n113/plan950" "$T/n113/plan1200"; do
  mkdir -p "$p/references/plan" "$p/assets/templates/plan" "$p/scripts/selfcheck"
  cp "$H/scripts/selfcheck/common.sh" "$p/scripts/selfcheck/"
done
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 37050)' "$T/n113/edge950/SKILL.md"   # 主桶余 950 B
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 36800)' "$T/n113/edge1200/SKILL.md"  # 主桶余 1200 B
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 200)' "$T/n113/plan950/SKILL.md"
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 200)' "$T/n113/plan1200/SKILL.md"
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 15050)' "$T/n113/plan950/references/plan/p.md"   # plan 桶余 950 B
python3 -c 'import sys; open(sys.argv[1], "wb").write(b"x" * 14800)' "$T/n113/plan1200/references/plan/p.md"  # plan 桶余 1200 B
n113brief "SKILL.md" edge950; n113brief "SKILL.md" edge1200
n113brief "references/plan/p.md" plan950; n113brief "references/plan/p.md" plan1200
FAC_PROJECT_ROOT="$T/n113/edge950" bash "$H/.factory/brief-check.sh" "$T/n113/edge950.md" testjob 作者 > "$T/n113/edge950.out" 2> "$T/n113/edge950.err"; a=$?
FAC_PROJECT_ROOT="$T/n113/edge1200" bash "$H/.factory/brief-check.sh" "$T/n113/edge1200.md" testjob 作者 > "$T/n113/edge1200.out" 2> "$T/n113/edge1200.err"; b=$?
FAC_PROJECT_ROOT="$T/n113/plan950" bash "$H/.factory/brief-check.sh" "$T/n113/plan950.md" testjob 作者 > "$T/n113/plan950.out" 2> "$T/n113/plan950.err"; c=$?
FAC_PROJECT_ROOT="$T/n113/plan1200" bash "$H/.factory/brief-check.sh" "$T/n113/plan1200.md" testjob 作者 > "$T/n113/plan1200.out" 2> "$T/n113/plan1200.err"; d=$?
[ "$a" = 0 ] && [ ! -s "$T/n113/edge950.out" ] && has "$(cat "$T/n113/edge950.err")" '只剩 950 B（不足 1000 B）' && has "$(cat "$T/n113/edge950.err")" '主桶文字' \
  && [ "$b" = 0 ] && [ ! -s "$T/n113/edge1200.err" ] \
  && [ "$c" = 0 ] && [ ! -s "$T/n113/plan950.out" ] && has "$(cat "$T/n113/plan950.err")" 'plan 桶文字' && has "$(cat "$T/n113/plan950.err")" '只剩 950 B（不足 1000 B）' \
  && [ "$d" = 0 ] && [ ! -s "$T/n113/plan1200.err" ]; r=$?
[ $r = 0 ] || { echo "--n113-edge a=$a b=$b c=$c d=$d--"; cat "$T/n113"/edge*.err "$T/n113"/plan*.err 2>/dev/null | cut -c1-300; }
ok "入队硬检查·新113 1000 B 边界：主桶余 950 B 触发提醒、1200 B 不触发；plan 桶余 950 B 触发提醒、1200 B 不触发（不足 1000 B 文案一致）" $r

# 17. 新97：地盘点名自检节脚本（scripts/selfcheck/<节>.sh、通配、整目录）只提醒不拦：先实测耗时再同步校准 common.sh 估时；
#     分片表件 common.sh/partition.py、*_lib.sh 公共夹具与子目录里的 .py 不提醒；显式点名的节脚本未登记分片表或估时 <= 0 另行提醒。
#     （负向核对见 A1 撤修：去掉新97 那段，sc/wild 提醒红）
mkdir -p "$T/n97"
n97brief() { printf '角色：作者\n地盘：%s\n预估：5 分 10 行\n\n# 任务\n\n加用例。\n\n## 判据\n- A1 [测试] echo ok → 退出 0\n' "$1" > "$T/n97/$2.md"; }
n97brief "scripts/selfcheck/projloop.sh" sc
n97brief "scripts/selfcheck/*.sh scripts/selfcheck" wild
n97brief "scripts/selfcheck/common.sh scripts/selfcheck/partition.py scripts/selfcheck/aclib/run.py" none
for nm in sc wild none; do (cd "$H" && bash .factory/brief-check.sh "$T/n97/$nm.md" testjob 作者) > "$T/n97/$nm.out" 2> "$T/n97/$nm.err"; echo $? > "$T/n97/$nm.rc"; done
[ "$(cat "$T/n97/sc.rc")" = 0 ] && [ ! -s "$T/n97/sc.out" ] && has "$(cat "$T/n97/sc.err")" '地盘点名了自检节脚本 scripts/selfcheck/projloop.sh' \
  && has "$(cat "$T/n97/sc.err")" '实测耗时' && has "$(cat "$T/n97/sc.err")" 'scripts/selfcheck/common.sh' \
  && [ "$(cat "$T/n97/wild.rc")" = 0 ] && has "$(cat "$T/n97/wild.err")" 'scripts/selfcheck/*.sh、scripts/selfcheck' \
  && [ "$(cat "$T/n97/none.rc")" = 0 ] && [ ! -s "$T/n97/none.err" ]; r=$?
[ $r = 0 ] || { echo "--n97--"; for nm in sc wild none; do echo "# $nm rc=$(cat "$T/n97/$nm.rc")"; cut -c1-300 "$T/n97/$nm.out" "$T/n97/$nm.err"; done; }
ok "入队硬检查·新97：地盘点名 scripts/selfcheck/<节>.sh、通配或整目录时退 0 并提醒先实测耗时再校准 common.sh 估时；common.sh/partition.py 与子目录 .py 不提醒" $r

# 17b. 新97 分片表登记核对：未登记 scripts/selfcheck/foo_new.sh 提醒同步登记并实测填估时；common.sh/pstep_lib.sh 与已登记分片不误报；已登记但估时 <= 0 提醒改正
n97brief "scripts/selfcheck/foo_new.sh" unreg
n97brief "scripts/selfcheck/common.sh scripts/selfcheck/pstep_lib.sh" libs
n97brief "scripts/selfcheck/text.sh" reg
for nm in unreg libs reg; do (cd "$H" && bash .factory/brief-check.sh "$T/n97/$nm.md" testjob 作者) > "$T/n97/$nm.out" 2> "$T/n97/$nm.err"; echo $? > "$T/n97/$nm.rc"; done
mkdir -p "$T/n97/zero/scripts/selfcheck"
printf 'sc_shards(){ printf "32\\tprojloop.sh\\t0\\n"; }\n' > "$T/n97/zero/scripts/selfcheck/common.sh"
n97brief "scripts/selfcheck/projloop.sh" zeroest
FAC_PROJECT_ROOT="$T/n97/zero" bash "$H/.factory/brief-check.sh" "$T/n97/zeroest.md" testjob 作者 > "$T/n97/zeroest.out" 2> "$T/n97/zeroest.err"; z=$?
[ "$(cat "$T/n97/unreg.rc")" = 0 ] && [ ! -s "$T/n97/unreg.out" ] && has "$(cat "$T/n97/unreg.err")" '未在 scripts/selfcheck/common.sh 分片表登记' \
  && has "$(cat "$T/n97/unreg.err")" '同步登记' && has "$(cat "$T/n97/unreg.err")" '实测' && has "$(cat "$T/n97/unreg.err")" '估时' \
  && [ "$(cat "$T/n97/libs.rc")" = 0 ] && [ ! -s "$T/n97/libs.out" ] && [ ! -s "$T/n97/libs.err" ] \
  && [ "$(cat "$T/n97/reg.rc")" = 0 ] && [ ! -s "$T/n97/reg.out" ] && ! has "$(cat "$T/n97/reg.err")" '未在 scripts/selfcheck/common.sh 分片表登记' && ! has "$(cat "$T/n97/reg.err")" '<= 0' \
  && [ "$z" = 0 ] && [ ! -s "$T/n97/zeroest.out" ] && has "$(cat "$T/n97/zeroest.err")" '估时 0 秒（<= 0，非法）' && has "$(cat "$T/n97/zeroest.err")" '实测' && has "$(cat "$T/n97/zeroest.err")" 'common.sh'; r=$?
[ $r = 0 ] || { echo "--n97-reg z=$z--"; for nm in unreg libs reg zeroest; do echo "# $nm rc=$(cat "$T/n97/$nm.rc" 2>/dev/null)"; cut -c1-300 "$T/n97/$nm.out" "$T/n97/$nm.err" 2>/dev/null; done; }
ok "入队硬检查·新97 分片表登记：地盘含未登记 scripts/selfcheck/foo_new.sh 提醒同步登记 common.sh 并实测填估时；common.sh/pstep_lib.sh 与已登记分片不误报；已登记估时 <= 0 提醒改正整数" $r

# 18. 新115/新113/新68 没有判据节也照查（返工 F1 与复验时补的 F4）：这几段以前包在 if crit_body: 里，任务书没有「## 判据」节就整段绕过。
#     地盘含 CHANGELOG.md 或 .factory/trial/、正文引用没合入的子提交或不存在的提交、没有判据节 → 退 2 必拦并指路；祖先提交、不沾发版文档放行。
#     地盘动主桶而余量 < 1000 B、没有判据节 → 退 0 但 stderr 照样提醒；余量够、地盘不沾主桶不提醒。
#     发版活正文反引号里点名不存在的脚本路径（新68）没有判据节同样退 2，点名的路径真实存在放行。
#     （负向核对见 A1 撤修：把新115/新113 两段挪回 if crit_body: 里面，ncchild/nctrial/nctight 三条红；把新68 挪回去，ncghost 红）
ncbrief() { printf '角色：作者\n工作树：%s\n地盘：%s\n预估：5 分 10 行\n# 任务\n\n%s\n' "$1" "$2" "$3" > "$T/n115/$4.md"; }   # 与 n115brief 同形，只是不带「## 判据」节
ncbrief "$N115W" "CHANGELOG.md" "发版说明写：修复提交 \`$n115_csha\` 已合入。" ncchild
ncbrief "$N115W" ".factory/trial/0.16.md" "体验记录 commit: deadbeefcafe1234。" nctrial
ncbrief "$N115W" "CHANGELOG.md" "发版说明写：修复提交 \`$n115_bsha\` 已合入。" ncanc
ncbrief "$N115W" "scripts/forms.py" "修复提交 \`$n115_csha\` 已合入。" ncnotdoc
ncbrief "$N115W" "CHANGELOG.md" "发版说明写上 \`scripts/nope-ghost.py\` 修了什么。" ncghost   # 新68 发版活幽灵路径同理，没有判据节也拦
ncbrief "$N115W" "CHANGELOG.md" "发版说明写上 \`scripts/orphans.py\` 修了什么。" ncghostok
for nm in ncchild nctrial ncanc ncnotdoc ncghost ncghostok; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n115/$nm.md" testjob 作者) > "$T/n115/$nm.out" 2>&1; echo $? > "$T/n115/$nm.rc"
done
printf '角色：作者\n地盘：SKILL.md\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n' > "$T/n113/nctight.md"   # 用 16 建的 big（余 400 B）/ small（余量够）两个临时项目
printf '角色：作者\n地盘：scripts/forms.py\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n' > "$T/n113/ncother.md"
FAC_PROJECT_ROOT="$T/n113/big" bash "$H/.factory/brief-check.sh" "$T/n113/nctight.md" testjob 作者 > "$T/n113/nctight.out" 2> "$T/n113/nctight.err"; a=$?
FAC_PROJECT_ROOT="$T/n113/small" bash "$H/.factory/brief-check.sh" "$T/n113/nctight.md" testjob 作者 > "$T/n113/nctight2.out" 2> "$T/n113/nctight2.err"; b=$?
FAC_PROJECT_ROOT="$T/n113/big" bash "$H/.factory/brief-check.sh" "$T/n113/ncother.md" testjob 作者 > "$T/n113/ncother.out" 2> "$T/n113/ncother.err"; c=$?
[ "$(cat "$T/n115/ncchild.rc")" = 2 ] && has "$(cat "$T/n115/ncchild.out")" "$n115_csha" && has "$(cat "$T/n115/ncchild.out")" '不在 HEAD 祖先链里' \
  && has "$(cat "$T/n115/ncchild.out")" '先合入依赖提交或变基到含该提交的基线再入队' \
  && [ "$(cat "$T/n115/nctrial.rc")" = 2 ] && has "$(cat "$T/n115/nctrial.out")" 'deadbeefcafe1234' && has "$(cat "$T/n115/nctrial.out")" '这个仓库里没有这个提交' \
  && [ "$(cat "$T/n115/ncanc.rc")" = 0 ] && [ ! -s "$T/n115/ncanc.out" ] \
  && [ "$(cat "$T/n115/ncnotdoc.rc")" = 0 ] && [ ! -s "$T/n115/ncnotdoc.out" ] \
  && [ "$(cat "$T/n115/ncghost.rc")" = 2 ] && has "$(cat "$T/n115/ncghost.out")" '发版活正文（反引号里）点名的仓库路径不存在' && has "$(cat "$T/n115/ncghost.out")" 'scripts/nope-ghost.py' \
  && [ "$(cat "$T/n115/ncghostok.rc")" = 0 ] && [ ! -s "$T/n115/ncghostok.out" ] \
  && [ "$a" = 0 ] && [ ! -s "$T/n113/nctight.out" ] && has "$(cat "$T/n113/nctight.err")" 'brief-check 提醒：主桶文字' \
  && has "$(cat "$T/n113/nctight.err")" '37600 / 38000 字节，只剩 400 B' \
  && [ "$b" = 0 ] && [ ! -s "$T/n113/nctight2.err" ] \
  && [ "$c" = 0 ] && [ ! -s "$T/n113/ncother.err" ]; r=$?
[ $r = 0 ] || { echo "--n115-nc a=$a b=$b c=$c--"; for nm in ncchild nctrial ncanc ncnotdoc ncghost ncghostok; do echo "# $nm rc=$(cat "$T/n115/$nm.rc")"; cut -c1-240 "$T/n115/$nm.out"; done; cut -c1-300 "$T/n113"/nctight*.err "$T/n113/ncother.err" 2>/dev/null; }
ok "入队硬检查·新115/新113/新68 没有判据节也照查：地盘含 CHANGELOG.md 或 .factory/trial/、正文引用没合入或不存在的提交、无判据节 → 退 2 并指路；祖先提交与不沾发版文档放行；无判据节而主桶余 400 B 时退 0 且 stderr 照样提醒，余量够或地盘不沾主桶不提醒；无判据节而发版活正文反引号点名不存在的脚本路径同样退 2" $r

# 19. 新115 认链接写法 /commit/<sha>（返工 F2）：以前正则只认「提交 <sha>」「commit <sha>」，CHANGELOG 常见的
#     https://github.com/org/repo/commit/<sha> 提不到提交号、退 0 放行。现在没合入的子提交、仓库里没有的提交照拦，祖先提交放行；链接只在 ```sh 程序代码块里不查。
#     （负向核对见 A1 撤修：把 sha_re 的 [：:\s`/] 改回 [：:\s`]，urlchild/urlghost 红）
n115brief "$N115W" "CHANGELOG.md" "见 https://github.com/org/repo/commit/$n115_csha 已修。" urlchild
n115brief "$N115W" "CHANGELOG.md" "见 https://github.com/org/repo/commit/$n115_bsha 已修。" urlanc
n115brief "$N115W" ".factory/trial/0.16.md" "见 https://github.com/org/repo/commit/deadbeefcafe1234 已修。" urlghost
n115brief "$N115W" "CHANGELOG.md" "说明：
\`\`\`sh
https://github.com/org/repo/commit/$n115_csha
\`\`\`
完。" urlfenced
for nm in urlchild urlanc urlghost urlfenced; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n115/$nm.md" testjob 作者) > "$T/n115/$nm.out" 2>&1; echo $? > "$T/n115/$nm.rc"
done
[ "$(cat "$T/n115/urlchild.rc")" = 2 ] && has "$(cat "$T/n115/urlchild.out")" "$n115_csha" && has "$(cat "$T/n115/urlchild.out")" '不在 HEAD 祖先链里' \
  && has "$(cat "$T/n115/urlchild.out")" '先合入依赖提交或变基到含该提交的基线再入队' \
  && [ "$(cat "$T/n115/urlghost.rc")" = 2 ] && has "$(cat "$T/n115/urlghost.out")" 'deadbeefcafe1234' && has "$(cat "$T/n115/urlghost.out")" '这个仓库里没有这个提交' \
  && [ "$(cat "$T/n115/urlanc.rc")" = 0 ] && [ ! -s "$T/n115/urlanc.out" ] \
  && [ "$(cat "$T/n115/urlfenced.rc")" = 0 ] && [ ! -s "$T/n115/urlfenced.out" ]; r=$?
[ $r = 0 ] || { echo "--n115-url--"; for nm in urlchild urlanc urlghost urlfenced; do echo "# $nm rc=$(cat "$T/n115/$nm.rc")"; cut -c1-240 "$T/n115/$nm.out"; done; }
ok "入队硬检查·新115 认链接写法 /commit/<sha>：没合入的子提交、仓库里没有的提交退 2 并指路；祖先提交放行；链接只在 \`\`\`sh 程序代码块里不查" $r

# 20. 新115/新68 围栏只跳过程序/命令代码块（返工 F1）：以前所有围栏整块跳过，CHANGELOG 草稿放进 markdown 或无语言围栏就绕过祖先链和幽灵路径检查。
#     现在 markdown/无语言/不认识的标签（查不出算拦）照当正文查：里面写没合入的子提交、点名不存在的脚本路径都退 2；祖先提交放行；
#     ```sh、大写 ```BASH 这类程序代码块照旧跳过不误拦。
#     （负向核对见 A1 撤修：sed -i 's/_open_lang in CODE_LANGS/True/g' 回到所有围栏都跳过，mdchild/plainchild/ghostmd 红）
n115brief "$N115W" "CHANGELOG.md" "草稿：
\`\`\`markdown
## 0.16.1
- 修复提交 $n115_csha 已合入。
\`\`\`" mdchild
n115brief "$N115W" "CHANGELOG.md" "草稿：
\`\`\`
- 修复提交 $n115_csha 已合入。
\`\`\`" plainchild
n115brief "$N115W" ".factory/trial/0.16.md" "草稿：
\`\`\`Markdown
- commit: $n115_csha
\`\`\`" capfchild
n115brief "$N115W" "CHANGELOG.md" "草稿：
\`\`\`elixir
- 提交：$n115_csha
\`\`\`" unkchild
n115brief "$N115W" "CHANGELOG.md" "示例：
\`\`\`sh
提交 $n115_csha
\`\`\`
完。" shchild
n115brief "$N115W" "CHANGELOG.md" "示例：
\`\`\`BASH
提交 $n115_csha
\`\`\`
完。" capfsh
n115brief "$N115W" "CHANGELOG.md" "草稿：
\`\`\`markdown
- 修复提交 $n115_bsha 已合入。
\`\`\`" mdanc
n115brief "$N115W" "CHANGELOG.md" "草稿：
\`\`\`
- 修复提交 $n115_bsha 已合入。
\`\`\`" plainanc
n115brief "$N115W" "CHANGELOG.md" "草稿：
\`\`\`markdown
- \`scripts/nope-ghost.py\` 修了泄漏。
\`\`\`" ghostmd
n115brief "$N115W" "CHANGELOG.md" "示例：
\`\`\`sh
python3 \`scripts/nope-ghost.py\`
\`\`\`" ghostsh
n115f_names="mdchild plainchild capfchild unkchild shchild capfsh mdanc plainanc ghostmd ghostsh"
for nm in $n115f_names; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n115/$nm.md" testjob 作者) > "$T/n115/$nm.out" 2>&1; echo $? > "$T/n115/$nm.rc"
done
n115f_bad=0
for nm in mdchild plainchild capfchild unkchild; do
  { [ "$(cat "$T/n115/$nm.rc")" = 2 ] && has "$(cat "$T/n115/$nm.out")" "$n115_csha" && has "$(cat "$T/n115/$nm.out")" '不在 HEAD 祖先链里'; } || n115f_bad=1
done
{ [ "$(cat "$T/n115/shchild.rc")" = 0 ] && [ ! -s "$T/n115/shchild.out" ] && [ "$(cat "$T/n115/capfsh.rc")" = 0 ] && [ ! -s "$T/n115/capfsh.out" ] \
  && [ "$(cat "$T/n115/mdanc.rc")" = 0 ] && [ ! -s "$T/n115/mdanc.out" ] && [ "$(cat "$T/n115/plainanc.rc")" = 0 ] && [ ! -s "$T/n115/plainanc.out" ] \
  && [ "$(cat "$T/n115/ghostmd.rc")" = 2 ] && has "$(cat "$T/n115/ghostmd.out")" '发版活正文（反引号里）点名的仓库路径不存在' && has "$(cat "$T/n115/ghostmd.out")" 'scripts/nope-ghost.py' \
  && [ "$(cat "$T/n115/ghostsh.rc")" = 0 ] && [ ! -s "$T/n115/ghostsh.out" ]; } || n115f_bad=1
[ "$n115f_bad" = 0 ] || { echo "--n115-fence--"; for nm in $n115f_names; do echo "# $nm rc=$(cat "$T/n115/$nm.rc")"; cut -c1-240 "$T/n115/$nm.out"; done; }
ok "入队硬检查·新115/新68 围栏只跳过程序代码块：CHANGELOG 草稿放进 markdown/无语言/不认识的围栏，里面没合入的子提交、不存在的脚本路径照样退 2；祖先提交放行；\`\`\`sh 与大写 \`\`\`BASH 代码块不误拦" $n115f_bad

# 21. 新115 认不分大小写、复数和连写的多个提交号（返工 F2）：以前正则区分大小写、只认单数 commit，Release notes: Commit <未合入> 和
#     Includes commits <祖先> <未合入> 都提不到提交号、退 0 放行。现在 Commits/COMMIT、链接 /COMMIT/ 同样核；前缀后面用空白、逗号、顿号、and/&、反引号
#     连着的提交号逐个核，混进没合入的就退 2 并只点名坏的；全是祖先放行；遇到别的文本就停，没有前缀的裸词不碰。
#     （负向核对见 A1 撤修：把 sha_re 改回区分大小写的 (?:提交|commit)[：:\s\`/]*([0-9a-f]{7,40})(?![0-9a-fA-F]) 并去掉后面的连写提取，capchild/manychild 红）
git -C "$N115W" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m base2   # 再叠一个祖先提交，凑两个祖先
n115_h2="$(git -C "$N115W" rev-parse HEAD)"
n115brief "$N115W" "CHANGELOG.md" "Release notes: Commit $n115_csha" capchild
n115brief "$N115W" "CHANGELOG.md" "见 https://github.com/org/repo/COMMIT/$n115_csha 已修。" caplink
n115brief "$N115W" "CHANGELOG.md" "Includes commits $n115_bsha $n115_csha" manychild
n115brief "$N115W" "CHANGELOG.md" "Includes commits $n115_bsha $n115_h2" manyok
n115brief "$N115W" "CHANGELOG.md" "Includes commits $n115_bsha then $n115_csha" stoptext
n115brief "$N115W" "CHANGELOG.md" "占位词 deadbeefcafe1234 不是提交号。" bareword
n115_i=0
for n115_sep in '、' ',' ' and ' '&'; do
  n115_i=$((n115_i + 1))
  n115brief "$N115W" "CHANGELOG.md" "Includes commits $n115_bsha${n115_sep}$n115_csha" "sep$n115_i"
done
n115brief "$N115W" "CHANGELOG.md" "Includes commits \`$n115_bsha\`, \`$n115_csha\`" sepbt
n115m_names="capchild caplink manychild manyok stoptext bareword sep1 sep2 sep3 sep4 sepbt"
for nm in $n115m_names; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n115/$nm.md" testjob 作者) > "$T/n115/$nm.out" 2>&1; echo $? > "$T/n115/$nm.rc"
done
n115m_bad=0
for nm in $n115m_names; do
  case "$nm" in manyok|stoptext|bareword) continue ;; esac   # 这三条是放行的
  { [ "$(cat "$T/n115/$nm.rc")" = 2 ] && has "$(cat "$T/n115/$nm.out")" "$n115_csha" && has "$(cat "$T/n115/$nm.out")" '不在 HEAD 祖先链里' && ! has "$(cat "$T/n115/$nm.out")" "$n115_bsha"; } || n115m_bad=1
done
{ [ "$(cat "$T/n115/manyok.rc")" = 0 ] && [ ! -s "$T/n115/manyok.out" ] && [ "$(cat "$T/n115/stoptext.rc")" = 0 ] && [ ! -s "$T/n115/stoptext.out" ] \
  && [ "$(cat "$T/n115/bareword.rc")" = 0 ] && [ ! -s "$T/n115/bareword.out" ]; } || n115m_bad=1
[ "$n115m_bad" = 0 ] || { echo "--n115-multi--"; for nm in $n115m_names; do echo "# $nm rc=$(cat "$T/n115/$nm.rc")"; cut -c1-240 "$T/n115/$nm.out"; done; }
ok "入队硬检查·新115 认不分大小写的 Commit/COMMIT、复数 commits 和连写的多个提交号：大写 Commit、链接 /COMMIT/、commits 后混进没合入的提交（空白、逗号、顿号、and/&、反引号分隔）都退 2 且只点名坏的；全是祖先放行；遇别的文本就停，没前缀的裸词不碰" $n115m_bad

# 22. 新118：[测试] 判据里无断言、恒退 0 的裸 git status / 展示型 git diff 一律退 2 并指路，真断言与 [人看] 放行：
#     裸 git status（含 git -C . status --porcelain、与前半段 && 串写、整段被反引号/单双引号/圆括号/花括号包住）一律拦；
#     展示型 git diff（--name-only/--name-status/--stat/--numstat/--shortstat/--raw/--dirstat）不带 --exit-code/--quiet 且无真断言，
#     不看期望文案用词（包括只写「退出 0」）一律拦。
#     bash/sh -c "…" 里的复合命令按 && / || / ; 拆段逐个看；test -z "$(…)"、[ -z "$(…)" ]、管道 grep、python3 -c "... assert ..."、--exit-code、[人看] 放行。
#     F1 前后带散文（跑 `git status --short` 看输出、运行 git status --short 并确认无输出）、F2 段里有 $( 但不是真断言（echo/printf/cat <<<）、
#     F3 管道末端不是真断言（| cat / | head / | wc -l / | awk 1 / | test 1 = 1 / | python3 -c "import sys" / | jq -R . / | perl -pe 1）、
#     外层包装（timeout/nice）、bash -x -c、绝对路径 /usr/bin/git、全角引号、--raw/--dirstat、范围同义词（只有/没有多余/在地盘里）、
#     间接 git（$(command -v git) / `command -v git` / ${GIT:-git} / $GIT 后跟 status 或展示型 diff）以及段首 python3 -c 列表调 git（无 assert）一律退 2；
#     列表里的选项带引号和逗号（['git','diff','--name-only',…]、[\"git\", \"diff\", \"--name-only\", …]）照样认；列表里带 --exit-code 与直接写 --exit-code 同样放行。
#     第 4 轮 F1/F2/F3/F5：真断言白名单 A 认 if/elif、! 与 跑/运行/执行 前导；同行先存变量再断言（VAR="$(git status …)" && [ -z "$VAR" ]、
#     后续段 printf "$VAR" | grep）放行，后续段只有 echo 展示或断言的是别的变量仍拦；管道末端认 cmp；awk/perl/node/ruby 要显式非 0 退出
#     （| awk 'END{exit}'、| perl -ne 'exit if 0' 拦，| awk 'END{exit(1)}' 放）；[接口] 与 [测试] 同口径拦；
#     不带 --exit-code/--quiet 的任意 git diff（裸 diff、--summary、--patch-with-stat、--patch-with-raw）一律拦，
#     --exit-code 后面接管道（退出码被吞）也拦，带 --exit-code 再接真断言管道不误拦。
#     真断言对照（test "$(git status --short | wc -l)" = 0、[ -z "$(git status --porcelain)" ]、
#     git diff ... | grep -q、[ "$(git diff ... | wc -l)" = 1 ] && ... | grep -qx、awk exit、jq -Re、python3 -c assert）放行。
#     （负向核对见 A1 撤修：去掉新118 那段，st_chain/st_clean/st_porcelain/diff_scope/diff_stat/plain 等退 2 红；
#      把管道白名单退回只看动词或恢复 N118_SCOPE，f2_pipe_* / diff_limited 红；去掉间接 git 识别，f3_* 红；
#      git diff 判定退回只认七个展示选项，bad_diff_* 红；去掉 var/if/! 放行，ok_if_n/ok_var_*/ok_not_bracket 红；
#      管道末端退回「有 exit 就算」，bad_awk_bare/bad_perl_if0 红；判据种类退回只看 测试，bad_api_* 红）
mkdir -p "$T/n118"
n118brief() { { printf '角色：作者\n地盘：scripts/forms.py\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n\n## 判据\n'; cat; } > "$T/n118/$1.md"; }
n118brief st_chain <<'E'
- A3 [测试] git diff --name-only 25be47f8..HEAD && git status --short → 退出 0
E
n118brief st_clean <<'E'
- A3 [测试] git status --short → 工作树干净
E
n118brief st_porcelain <<'E'
- A3 [测试] git -C . status --porcelain → 无输出
E
n118brief diff_scope <<'E'
- A3 [测试] git diff --name-only 25be47f8..HEAD → 仅限 scripts/fac
E
n118brief diff_stat <<'E'
- A3 [测试] git diff --stat HEAD^..HEAD → 只改地盘内 2 个文件
E
n118brief tz <<'E'
- A3 [测试] test -z "$(git status --short)" → 退出 0
E
n118brief pipe <<'E'
- A3 [测试] git diff --name-only 25be47f8..HEAD | grep -qx scripts/fac → 退出 0
E
n118brief py <<'E'
- A3 [测试] python3 -c "import subprocess; f=subprocess.check_output(['git','diff','--name-only','25be47f8..HEAD'],text=True).splitlines(); assert set(f)<={'scripts/fac'}" && test -z "$(git status --short)" → 退出 0
E
n118brief exitcode <<'E'
- A3 [测试] git diff --exit-code --stat HEAD^..HEAD → 退出 0
E
n118brief bracket <<'E'
- A3 [测试] [ -z "$(git status --porcelain)" ] → 退出 0
E
n118brief human <<'E'
- A3 [人看] git status --short → 工作树干净
E
n118brief plain <<'E'
- A3 [测试] git diff --name-only 25be47f8..HEAD → 退出 0
E
n118brief tick <<'E'
- A3 [测试] `git status --short` → 工作树干净
E
n118brief dquote <<'E'
- A3 [测试] "git status --short" → 工作树干净
E
n118brief squote <<'E'
- A3 [测试] 'git status --short' → 工作树干净
E
n118brief paren <<'E'
- A3 [测试] (git status --short) → 工作树干净
E
n118brief brace <<'E'
- A3 [测试] { git status --short; } → 工作树干净
E
n118brief bashc_and <<'E'
- A3 [测试] bash -c "true && git status --short" → 退出 0
E
n118brief tick_diff <<'E'
- A3 [测试] `git diff --name-only 25be47f8..HEAD` → 仅限 scripts/fac
E
n118brief shc_and_diff <<'E'
- A3 [测试] sh -c 'true && git diff --name-only HEAD^..HEAD' → 只改 1 个文件
E
n118brief tick_testz <<'E'
- A3 [测试] `test -z "$(git status --short)"` → 退出 0
E
n118brief bashc_testz <<'E'
- A3 [测试] bash -c 'test -z "$(git status --short)"' → 退出 0
E
n118brief tick_pipe <<'E'
- A3 [测试] `git diff --name-only 25be47f8..HEAD | grep -qx scripts/fac` → 退出 0
E
n118brief f1_runtilde <<'E'
- A3 [测试] 跑 `git status --short` 看输出 → 工作树干净
E
n118brief f1_runplain <<'E'
- A3 [测试] 运行 git status --short 并确认无输出 → 工作树干净
E
n118brief f2_echo <<'E'
- A3 [测试] echo "$(git status --short)" → 输出为空
E
n118brief f2_printf <<'E'
- A3 [测试] printf '%s\n' "$(git diff --name-only 25be47f8..HEAD)" → 仅限 scripts/fac
E
n118brief f2_cathere <<'E'
- A3 [测试] cat <<<"$(git status --short)" → 无输出
E
n118brief f3_pipecat <<'E'
- A3 [测试] git status --short | cat → 无输出
E
{ printf '角色：作者\n地盘：scripts/forms.py\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n\n## 判据\n'; printf -- '- A3 [测试] %s 5 git status --short → 工作树干净\n' time''out; } > "$T/n118/f3_timeout.md"
n118brief f3_niceabs <<'E'
- A3 [测试] nice -n 5 /usr/bin/git status --short → 工作树干净
E
n118brief f3_bashxc <<'E'
- A3 [测试] bash -x -c "true && git status --short" → 退出 0
E
n118brief f3_fullquote <<'E'
- A3 [测试] “git status --short” → 工作树干净
E
n118brief f3_diffraw <<'E'
- A3 [测试] git diff --raw 25be47f8..HEAD → 只有 scripts/fac 没有多余改动
E
n118brief diff_limited <<'E'
- A3 [测试] git diff --name-only 25be47f8..HEAD → 限于 scripts/fac
E
n118brief f2_pipe_awk1 <<'E'
- A3 [测试] git status --short | awk 1 → 无输出
E
n118brief f2_pipe_test <<'E'
- A3 [测试] git status --short | test 1 = 1 → 退出 0
E
n118brief f2_pipe_pysys <<'E'
- A3 [测试] git status --short | python3 -c "import sys" → 退出 0
E
n118brief f2_pipe_jq <<'E'
- A3 [测试] git status --short | jq -R . → 无输出
E
n118brief f2_pipe_perl <<'E'
- A3 [测试] git status --short | perl -pe 1 → 无输出
E
n118brief f3_py_list <<'E'
- A3 [测试] python3 -c "import subprocess; print(subprocess.check_output(['git','status','--short']))" → 输出为空
E
n118brief f3_cmdv <<'E'
- A3 [测试] $(command -v git) status --short → 工作树干净
E
n118brief f3_cmdv_bt <<'E'
- A3 [测试] `command -v git` status --short → 工作树干净
E
n118brief f3_gitvar <<'E'
- A3 [测试] ${GIT:-git} status --short → 工作树干净
E
n118brief f3_gitvar_diff <<'E'
- A3 [测试] $GIT diff --name-only 25be47f8..HEAD → 退出 0
E
n118brief f3_py_list_diff <<'E'
- A3 [测试] python3 -c "import subprocess; print(subprocess.check_output(['git','diff','--name-only','25be47f8..HEAD']))" → 仅限 scripts/fac
E
n118brief f3_py_list_diff_esc <<'E'
- A3 [测试] python3 -c "import subprocess; print(subprocess.check_output([\"git\", \"diff\", \"--name-only\", \"25be47f8..HEAD\"]))" → 退出 0
E
n118brief ok_py_list_exitcode <<'E'
- A3 [测试] python3 -c "import subprocess; subprocess.check_output(['git','diff','--exit-code','--name-only','25be47f8..HEAD'])" → 退出 0
E
n118brief ok_awk_exit <<'E'
- A3 [测试] git status --short | awk 'END{if(NR>0) exit 1}' → 退出 0
E
n118brief ok_jq_e <<'E'
- A3 [测试] git status --short | jq -Re 'length==0' → 退出 0
E
n118brief ok_py_assert <<'E'
- A3 [测试] python3 -c "import subprocess; f=subprocess.check_output(['git','status','--short'],text=True); assert f == ''" → 退出 0
E
printf -- '- A3 [测试] [ "$(git diff --name-only 25be47f8..HEAD | %s -l)" = 1 ] && git diff --name-only 25be47f8..HEAD | grep -qx scripts/fac → 退出 0\n' w''c | n118brief ok_wc_pipe
{ printf '角色：作者\n地盘：scripts/forms.py\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n\n## 判据\n'; printf -- '- A3 [测试] test "$(git status --short | %s -l)" = 0 → 退出 0\n' w''c; } > "$T/n118/ok_wccount.md"
n118brief ok_bracket2 <<'E'
- A3 [测试] [ -z "$(git status --porcelain)" ] → 退出 0
E
# 第 4 轮 F1/F2/F3/F5 正反回归
n118brief ok_if_n <<'E'
- A3 [测试] if [ -n "$(git status --short)" ]; then echo dirty; exit 1; fi → 退出 0
E
n118brief ok_not_bracket <<'E'
- A3 [测试] ! [ -n "$(git status --short)" ] → 退出 0
E
n118brief ok_var_bracket <<'E'
- A3 [测试] S="$(git status --short)"; [ -z "$S" ] → 退出 0
E
n118brief ok_var_diff <<'E'
- A3 [测试] F="$(git diff --name-only 25be47f8..HEAD)" && [ "$F" = "scripts/fac" ] → 退出 0
E
n118brief ok_run_test <<'E'
- A3 [测试] 跑 test -z "$(git status --short)" → 退出 0
E
n118brief ok_cmp <<'E'
- A3 [测试] git status --porcelain | cmp - /dev/null → 退出 0
E
n118brief ok_var_pf_grep <<'E'
- A3 [测试] S="$(git status --porcelain)"; printf '%s' "$S" | grep -qx "" → 退出 0
E
n118brief ok_awk_exit_paren <<'E'
- A3 [测试] git status --short | awk 'END{if(NR>0) exit(1)}' → 退出 0
E
n118brief ok_perl_exit1 <<'E'
- A3 [测试] git status --short | perl -ne 'END{exit 1 if $. > 0}' → 退出 0
E
n118brief ok_exitcode_pipe_grep <<'E'
- A3 [测试] git diff --exit-code --name-only HEAD^..HEAD | grep -q . → 有输出
E
n118brief bad_var_echo <<'E'
- A3 [测试] S="$(git status --short)"; echo "$S" → 输出为空
E
n118brief bad_var_other <<'E'
- A3 [测试] S="$(git status --short)"; [ -z "$T" ] → 退出 0
E
n118brief bad_api_status <<'E'
- A3 [接口] git status --short → 工作树干净
E
n118brief bad_api_diff <<'E'
- A3 [接口] git diff --name-only 25be47f8..HEAD → 仅限 scripts/fac
E
n118brief bad_diff_bare <<'E'
- A3 [测试] git diff 25be47f8..HEAD → 只改 scripts/fac
E
n118brief bad_diff_summary <<'E'
- A3 [测试] git diff --summary 25be47f8..HEAD → 退出 0
E
n118brief bad_diff_pws <<'E'
- A3 [测试] git diff --patch-with-stat 25be47f8..HEAD → 退出 0
E
n118brief bad_diff_pwr <<'E'
- A3 [测试] git diff --patch-with-raw 25be47f8..HEAD → 退出 0
E
n118brief bad_awk_bare <<'E'
- A3 [测试] git status --short | awk 'END{exit}' → 退出 0
E
n118brief bad_perl_if0 <<'E'
- A3 [测试] git status --short | perl -ne 'exit if 0' → 退出 0
E
n118brief bad_exitcode_pipe_cat <<'E'
- A3 [测试] git diff --exit-code --stat HEAD^..HEAD | cat → 退出 0
E
# 第 5 轮 F1/F2 正反回归：bash -c/eval 转义引号载荷、(( ... )) 算术断言、${S:-}/${#S} 参数展开
n118brief f1_esc_dq <<'E'
- A3 [测试] bash -c "echo \"==\" && git status --short" → 退出 0
E
n118brief f1_esc_var <<'E'
- A3 [测试] bash -c "cd \"$D\" && git status --short" → 退出 0
E
n118brief f1_eval_esc <<'E'
- A3 [测试] eval "echo \"ok\"; git status --short" → 退出 0
E
n118brief f1_esc_ok <<'E'
- A3 [测试] bash -c "test -z \"\$(git status --short)\"" → 退出 0
E
n118brief f1_rem <<'E'
- A3 [测试] bash -c "ok" $(git status --short) → 退出 0
E
n118brief f1_unclosed <<'E'
- A3 [测试] bash -c "git status --short → 退出 0
E
n118brief f2_arith_cmd <<'E'
- A3 [测试] (( $(git status --short | wc -l) == 0 )) → 退出 0
E
n118brief f2_arith_not <<'E'
- A3 [测试] ((! $(git status --short | wc -l))) → 退出 0
E
n118brief f2_arith_var <<'E'
- A3 [测试] S="$(git status --short | wc -l)"; (( S == 0 )) → 退出 0
E
n118brief f2_arith_bad <<'E'
- A3 [测试] ((git status --short)) → 退出 0
E
n118brief f2_arith_and <<'E'
- A3 [测试] (( 1 )) && git status --short → 退出 0
E
n118brief f2_param_default <<'E'
- A3 [测试] S="$(git status --short)"; [ -z "${S:-}" ] → 退出 0
E
n118brief f2_param_len <<'E'
- A3 [测试] S="$(git status --short)"; [ "${#S}" -eq 0 ] → 退出 0
E
n118brief f2_param_other <<'E'
- A3 [测试] S="$(git status --short)"; [ -z "${S2:-}" ] → 退出 0
E
n118_names="st_chain st_clean st_porcelain diff_scope diff_stat tz pipe py exitcode bracket human plain tick dquote squote paren brace bashc_and tick_diff shc_and_diff tick_testz bashc_testz tick_pipe f1_runtilde f1_runplain f2_echo f2_printf f2_cathere f3_pipecat f3_timeout f3_niceabs f3_bashxc f3_fullquote f3_diffraw diff_limited f2_pipe_awk1 f2_pipe_test f2_pipe_pysys f2_pipe_jq f2_pipe_perl f3_py_list f3_py_list_diff f3_py_list_diff_esc f3_cmdv f3_cmdv_bt f3_gitvar f3_gitvar_diff ok_wccount ok_awk_exit ok_jq_e ok_py_assert ok_py_list_exitcode ok_wc_pipe ok_bracket2 ok_if_n ok_not_bracket ok_var_bracket ok_var_diff ok_run_test ok_cmp ok_var_pf_grep ok_awk_exit_paren ok_perl_exit1 ok_exitcode_pipe_grep bad_var_echo bad_var_other bad_api_status bad_api_diff bad_diff_bare bad_diff_summary bad_diff_pws bad_diff_pwr bad_awk_bare bad_perl_if0 bad_exitcode_pipe_cat f1_esc_dq f1_esc_var f1_eval_esc f1_esc_ok f1_rem f1_unclosed f2_arith_cmd f2_arith_not f2_arith_var f2_arith_bad f2_arith_and f2_param_default f2_param_len f2_param_other"
for nm in $n118_names; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n118/$nm.md" testjob 作者) > "$T/n118/$nm.out" 2>&1; echo $? > "$T/n118/$nm.rc"
done
n118_bad=0
for nm in st_chain st_clean st_porcelain tick dquote squote paren brace bashc_and f1_runtilde f1_runplain f2_echo f2_cathere f3_pipecat f3_timeout f3_niceabs f3_bashxc f3_fullquote f2_pipe_awk1 f2_pipe_test f2_pipe_pysys f2_pipe_jq f2_pipe_perl f3_py_list f3_cmdv f3_cmdv_bt f3_gitvar bad_var_echo bad_var_other bad_api_status bad_awk_bare bad_perl_if0 f1_esc_dq f1_esc_var f1_eval_esc f1_rem f1_unclosed f2_arith_bad f2_arith_and f2_param_other; do
  { [ "$(cat "$T/n118/$nm.rc")" = 2 ] && has "$(cat "$T/n118/$nm.out")" '无断言的 `git status`' && has "$(cat "$T/n118/$nm.out")" '仍恒退 0' \
    && has "$(cat "$T/n118/$nm.out")" 'test -z "$(git status --short)"'; } || n118_bad=1
done
for nm in diff_scope diff_stat tick_diff shc_and_diff f2_printf f3_diffraw plain diff_limited f3_gitvar_diff f3_py_list_diff f3_py_list_diff_esc bad_api_diff bad_diff_bare bad_diff_summary bad_diff_pws bad_diff_pwr bad_exitcode_pipe_cat; do
  { [ "$(cat "$T/n118/$nm.rc")" = 2 ] && has "$(cat "$T/n118/$nm.out")" '无断言的 `git diff --name-only`/`--stat`' && has "$(cat "$T/n118/$nm.out")" '不会拦越界文件' \
    && has "$(cat "$T/n118/$nm.out")" 'assert set(files) <= {' && has "$(cat "$T/n118/$nm.out")" '仅限'; } || n118_bad=1
done
for nm in tz pipe py exitcode bracket human tick_testz bashc_testz tick_pipe ok_wccount ok_awk_exit ok_jq_e ok_py_assert ok_py_list_exitcode ok_wc_pipe ok_bracket2 ok_if_n ok_not_bracket ok_var_bracket ok_var_diff ok_run_test ok_cmp ok_var_pf_grep ok_awk_exit_paren ok_perl_exit1 ok_exitcode_pipe_grep f1_esc_ok f2_arith_cmd f2_arith_not f2_arith_var f2_param_default f2_param_len; do
  { [ "$(cat "$T/n118/$nm.rc")" = 0 ] && [ ! -s "$T/n118/$nm.out" ]; } || n118_bad=1
done
[ "$n118_bad" = 0 ] || { echo "--n118--"; for nm in $n118_names; do echo "# $nm rc=$(cat "$T/n118/$nm.rc")"; cut -c1-240 "$T/n118/$nm.out"; done; }
ok "入队硬检查·新118：[测试] 判据写无断言的裸 git status（含 git -C . status、与前半段 && 串写、反引号/单双引号/全角引号/圆括号/花括号整段包裹、bash/sh -c 内复合段、前后带散文、timeout/nice/绝对路径、echo/printf/cat 里的 \$( 非断言、管道末端 cat/awk 1/test 1 = 1/python3 -c import sys/jq -R ./perl -pe 1 等非断言、\$(command -v git) / \`command -v git\` / \${GIT:-git} / \$GIT 间接调用、python3 -c 列表调 git 无 assert）、或展示型 git diff --name-only/--stat/--raw（含反引号/整段引号/sh -c 内复合段、只写退出 0 或 限于 等任何期望文案）→ 退 2 并指路（test -z 包命令替换、python3 assert、能证明仅限的管道 grep）；test 与 [ -z ] 包命令替换、管道 grep、python3 -c assert、awk exit、jq -Re、--exit-code、人看验法都放行；第 4 轮 F1/F2/F3/F5：if [ … ]; then …; fi、! [ … ]、跑 test、先存变量再断言（S=\"\$(git status --short)\"; [ -z \"\$S\" ]、F=\"\$(git diff --name-only …)\" && [ \"\$F\" = … ]、printf \"\$S\" | grep）、| cmp - /dev/null、| awk 'END{exit(1)}'、| perl -ne 'END{exit 1 if \$. > 0}'、--exit-code 接真断言管道放行；变量后续只有 echo 或断言的是别的变量、接口验法的 git status 与 git diff、裸 git diff / --summary / --patch-with-stat / --patch-with-raw、--exit-code 后接管道、| awk 'END{exit}'、| perl -ne 'exit if 0' → 退 2；第 5 轮 F1/F2：bash -c / eval 转义引号载荷（\\\" 截断）、载荷外剩余正文、未闭合引号兜底与 (( ... )) 算术断言（(( \$(git status … | wc -l) == 0 ))、((! \$(…)))、先存变量 (( S == 0 ))）放行，((git status --short))、(( 1 )) && git status --short、\${S2:-} 仍拦；\${S:-}/\${#S} 参数展开放行" $n118_bad

# 23. 新118 换层（返工第 1 轮）：引号/空引号/反斜杠/变量赋值/命令替换/参数缺省展开与 python3 -c 常量拼接折叠
#     引号拆词（"git"、g''it、g""it）、反斜杠（g\it）、变量赋值（g=git; $g）、命令替换（$(echo git)、$(echo -n git)、
#     $(printf %s git)、g$()it、g``it）、参数缺省展开（${GIT-git}、${GIT:-git}、${GIT:=git}、${GIT=git}）、
#     bash -c 里带引号的 git、python3 -c 列表里 "g"+"it" 常量拼接的 status / 展示型 diff 一律退 2；
#     ${S-} 先存变量再断言、test -z 包命令替换、git diff --exit-code、python3 -c assert 全放行退 0。
#     （负向核对见 A1 撤修：去掉空引号/空命令替换/echo -n/printf %s/参数缺省归一化或 ast 常量折叠，对应 bad 用例退 0 红）
mkdir -p "$T/n118r2"
n118r2brief() { { printf '角色：作者\n地盘：scripts/forms.py\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n\n## 判据\n'; cat; } > "$T/n118r2/$1.md"; }
n118r2brief q_git <<'E'
- A3 [测试] "git" status → 退出 0
E
n118r2brief empty_sq <<'E'
- A3 [测试] g''it status → 退出 0
E
n118r2brief empty_dq <<'E'
- A3 [测试] g""it status → 退出 0
E
n118r2brief backslash <<'E'
- A3 [测试] g\it diff --stat → 退出 0
E
n118r2brief var_assign <<'E'
- A3 [测试] g=git; $g status → 退出 0
E
n118r2brief cmdsub_echo <<'E'
- A3 [测试] $(echo git) diff --name-only → 退出 0
E
n118r2brief cmdsub_echo_n <<'E'
- A3 [测试] $(echo -n git) status → 退出 0
E
n118r2brief cmdsub_printf_s <<'E'
- A3 [测试] $(printf %s git) status → 退出 0
E
n118r2brief empty_cmdsub <<'E'
- A3 [测试] g$()it status → 退出 0
E
n118r2brief empty_bt <<'E'
- A3 [测试] g``it status → 退出 0
E
n118r2brief param_dash <<'E'
- A3 [测试] ${GIT-git} status → 退出 0
E
n118r2brief param_colon_dash <<'E'
- A3 [测试] ${GIT:-git} status → 退出 0
E
n118r2brief param_assign_colon <<'E'
- A3 [测试] ${GIT:=git} status → 退出 0
E
n118r2brief param_assign_eq <<'E'
- A3 [测试] ${GIT=git} status → 退出 0
E
n118r2brief bashc_quoted_git <<'E'
- A3 [测试] bash -c '"git" status' → 退出 0
E
n118r2brief py_concat_status <<'E'
- A3 [测试] python3 -c 'import subprocess; subprocess.run(["g"+"it", "status"])' → 退出 0
E
n118r2brief py_concat_diff <<'E'
- A3 [测试] python3 -c 'import subprocess; subprocess.run(("g"+"it", "diff", "--name-only"))' → 退出 0
E
n118r2brief ok_param_dash <<'E'
- A3 [测试] S="$(git status --short)"; [ -z "${S-}" ] → 退出 0
E
n118r2brief ok_test_z <<'E'
- A3 [测试] test -z "$(git status --short)" → 退出 0
E
n118r2brief ok_diff_exitcode <<'E'
- A3 [测试] git diff --exit-code → 退出 0
E
n118r2brief ok_py_assert <<'E'
- A3 [测试] python3 -c "import subprocess; subprocess.run(['git','status']); assert True" → 退出 0
E
n118r2brief ok_py_concat_exitcode <<'E'
- A3 [测试] python3 -c 'import subprocess; subprocess.run(["g"+"it", "diff", "--exit-code"])' → 退出 0
E
n118r2_names="q_git empty_sq empty_dq backslash var_assign cmdsub_echo cmdsub_echo_n cmdsub_printf_s empty_cmdsub empty_bt param_dash param_colon_dash param_assign_colon param_assign_eq bashc_quoted_git py_concat_status py_concat_diff ok_param_dash ok_test_z ok_diff_exitcode ok_py_assert ok_py_concat_exitcode"
for nm in $n118r2_names; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n118r2/$nm.md" testjob 作者) > "$T/n118r2/$nm.out" 2>&1; echo $? > "$T/n118r2/$nm.rc"
done
n118r2_bad=0
for nm in q_git empty_sq empty_dq var_assign cmdsub_echo_n cmdsub_printf_s empty_cmdsub empty_bt param_dash param_colon_dash param_assign_colon param_assign_eq bashc_quoted_git py_concat_status; do
  { [ "$(cat "$T/n118r2/$nm.rc")" = 2 ] && has "$(cat "$T/n118r2/$nm.out")" '无断言的 `git status`'; } || n118r2_bad=1
done
for nm in backslash cmdsub_echo py_concat_diff; do
  { [ "$(cat "$T/n118r2/$nm.rc")" = 2 ] && has "$(cat "$T/n118r2/$nm.out")" '无断言的 `git diff --name-only`/`--stat`'; } || n118r2_bad=1
done
for nm in ok_param_dash ok_test_z ok_diff_exitcode ok_py_assert ok_py_concat_exitcode; do
  { [ "$(cat "$T/n118r2/$nm.rc")" = 0 ] && [ ! -s "$T/n118r2/$nm.out" ]; } || n118r2_bad=1
done
[ "$n118r2_bad" = 0 ] || { echo "--n118-r2--"; for nm in $n118r2_names; do echo "# $nm rc=$(cat "$T/n118r2/$nm.rc")"; cut -c1-240 "$T/n118r2/$nm.out"; done; }
ok "入队硬检查·新118 换层：引号拆词/空引号/反斜杠/变量赋值/命令替换（echo、echo -n、printf %s、空 $()、空反引号）/参数缺省展开（-、:-、:=、=）/bash -c 引号 git/python3 -c 常量拼接 status 与展示型 diff 一律退 2；\${S-} 断言、test -z、git diff --exit-code、python3 -c assert 放行退 0" $n118r2_bad

# 24. 新97 多节求和硬拦（返工第 1 轮）：单条判据串 3 节必拦退 2；串 2 长节估时和 >300s 必拦退 2；
#     拆成两条独立判据每条 1 节（两条都 <240 秒，不触发新27 提醒）必绿退 0；单条单节 >=240s（pstep）只出提醒不拦（退 0）。
#     估时和从 common.sh 的 sc_shards 现算（新128：不写死字面量，校准估时后仍自洽）。
#     （负向核对见 A1 撤修：去掉新97 多节求和段，three/long 退 0 红）
mkdir -p "$T/n97r2"
n97r2brief() { { printf '角色：作者\n地盘：scripts/forms.py\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n\n## 判据\n'; cat; } > "$T/n97r2/$1.md"; }
n97r2brief three <<'E'
- A1 [测试] ./fac selfcheck --only metrics && ./fac selfcheck --only uipair && ./fac selfcheck --only uishots → 退出 0
E
n97r2brief long2 <<'E'
- A1 [测试] ./fac selfcheck --only gates2a && ./fac selfcheck --only gates2b → 退出 0
E
n97r2brief split2 <<'E'
- A1 [测试] ./fac selfcheck --only gates2a → 退出 0
- A2 [测试] ./fac selfcheck --only gates → 退出 0
E
n97r2brief single_slow <<'E'
- A1 [测试] ./fac selfcheck --only pstep → 退出 0
E
for nm in three long2 split2 single_slow; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n97r2/$nm.md" testjob 作者) > "$T/n97r2/$nm.out" 2> "$T/n97r2/$nm.err"; echo $? > "$T/n97r2/$nm.rc"
done
n97r2_sum="$(bash -c '. "$1" >/dev/null 2>&1; sc_shards' _ "$H/scripts/selfcheck/common.sh" | awk -F'\t' '$2=="gates2a.sh"||$2=="gates2b.sh"{s+=$3} END{print s+0}')"
n97r2_bad=0
[ "$n97r2_sum" -gt 300 ] || { echo "--n97-r2-- 分片表 gates2a+gates2b 估时和 ${n97r2_sum}（应 >300）"; n97r2_bad=1; }

{ [ "$(cat "$T/n97r2/three.rc")" = 2 ] && has "$(cat "$T/n97r2/three.out")" '单条判据点名了 3 个自检节' && has "$(cat "$T/n97r2/three.out")" '拆成独立判据'; } || n97r2_bad=1
{ [ "$(cat "$T/n97r2/long2.rc")" = 2 ] && has "$(cat "$T/n97r2/long2.out")" '单条判据点名了 2 个自检节' && has "$(cat "$T/n97r2/long2.out")" "估时求和 ${n97r2_sum} 秒（>300）" && has "$(cat "$T/n97r2/long2.out")" '拆成独立判据'; } || n97r2_bad=1
{ [ "$(cat "$T/n97r2/split2.rc")" = 0 ] && [ ! -s "$T/n97r2/split2.out" ] && [ ! -s "$T/n97r2/split2.err" ]; } || n97r2_bad=1
{ [ "$(cat "$T/n97r2/single_slow.rc")" = 0 ] && [ ! -s "$T/n97r2/single_slow.out" ] && has "$(cat "$T/n97r2/single_slow.err")" '分片表估时' && has "$(cat "$T/n97r2/single_slow.err")" '（>=240）'; } || n97r2_bad=1
[ "$n97r2_bad" = 0 ] || { echo "--n97-r2--"; for nm in three long2 split2 single_slow; do echo "# $nm rc=$(cat "$T/n97r2/$nm.rc")"; cut -c1-260 "$T/n97r2/$nm.out" "$T/n97r2/$nm.err"; done; }
ok "入队硬检查·新97 多节求和：单条判据串 3 节（metrics+uipair+uishots）与串 2 长节求和 >300s（gates2a+gates2b=${n97r2_sum}s）退 2 并提示拆成独立判据；拆成两条各 1 节退 0；单条单节 >=240s（pstep）退 0 只出提醒" $n97r2_bad

# 25. 新117 符号与缺省值核对（返工第 1 轮）：不存在的符号出提醒、存在的符号零提醒；
#     CI_WAIT_S/FAC_AUTO_REWORK 缺省值写错（缺省/默认值/默认 等写法）出提醒，正确默认值零提醒；
#     同行多常量只报真正写错的那个常量，绝不跨常量串配误报。
#     （负向核对见 A1 撤修：缺省值正则只认 默认、不按子句隔离跨常量，que/defval/ar_bad/multi_bad 红）
mkdir -p "$T/n117r2"
n117r2brief() { { printf '角色：作者\n地盘：scripts/flow.py\n预估：5 分 10 行\n\n# 任务\n\n'; cat; printf '\n\n## 判据\n- A1 [测试] echo ok → 退出 0\n'; } > "$T/n117r2/$1.md"; }
n117r2brief sym_bad <<'E'
核对 scripts/forms.py::no_such_func_xyz 的行为。
E
n117r2brief sym_ok <<'E'
核对 scripts/forms.py::parse_criteria_text 的行为。
E
n117r2brief ci_que <<'E'
CI_WAIT_S 缺省 2400 秒
E
n117r2brief ci_defval <<'E'
CI_WAIT_S 默认值 2400 秒
E
n117r2brief ar_bad <<'E'
FAC_AUTO_REWORK 默认 5
E
n117r2brief ok_defaults <<'E'
CI_WAIT_S 默认 3600 秒，FAC_AUTO_REWORK 默认 2，DEFAULT_SPLIT_MAX_LINES 默认 600 行
E
n117r2brief multi_ok <<'E'
CI_WAIT_S 默认 3600 秒，DEFAULT_SPLIT_MAX_LINES 默认 600 行
E
n117r2brief multi_bad <<'E'
CI_WAIT_S 默认 2400 秒，DEFAULT_SPLIT_MAX_LINES 默认 600 行
E
for nm in sym_bad sym_ok ci_que ci_defval ar_bad ok_defaults multi_ok multi_bad; do
  (cd "$H" && bash .factory/brief-check.sh "$T/n117r2/$nm.md" testjob 作者) > "$T/n117r2/$nm.out" 2> "$T/n117r2/$nm.err"; echo $? > "$T/n117r2/$nm.rc"
done
n117r2_bad=0
{ [ "$(cat "$T/n117r2/sym_bad.rc")" = 0 ] && has "$(cat "$T/n117r2/sym_bad.err")" 'scripts/forms.py::no_such_func_xyz 在该文件中不存在'; } || n117r2_bad=1
{ [ "$(cat "$T/n117r2/sym_ok.rc")" = 0 ] && ! has "$(cat "$T/n117r2/sym_ok.err")" '在该文件中不存在'; } || n117r2_bad=1
{ [ "$(cat "$T/n117r2/ci_que.rc")" = 0 ] && has "$(cat "$T/n117r2/ci_que.err")" 'CI_WAIT_S 默认值写成 2400'; } || n117r2_bad=1
{ [ "$(cat "$T/n117r2/ci_defval.rc")" = 0 ] && has "$(cat "$T/n117r2/ci_defval.err")" 'CI_WAIT_S 默认值写成 2400'; } || n117r2_bad=1
{ [ "$(cat "$T/n117r2/ar_bad.rc")" = 0 ] && has "$(cat "$T/n117r2/ar_bad.err")" 'FAC_AUTO_REWORK 默认值写成 5'; } || n117r2_bad=1
{ [ "$(cat "$T/n117r2/ok_defaults.rc")" = 0 ] && ! has "$(cat "$T/n117r2/ok_defaults.err")" '默认值写成'; } || n117r2_bad=1
{ [ "$(cat "$T/n117r2/multi_ok.rc")" = 0 ] && ! has "$(cat "$T/n117r2/multi_ok.err")" '默认值写成'; } || n117r2_bad=1
{ [ "$(cat "$T/n117r2/multi_bad.rc")" = 0 ] && has "$(cat "$T/n117r2/multi_bad.err")" 'CI_WAIT_S 默认值写成 2400' \
  && ! has "$(cat "$T/n117r2/multi_bad.err")" 'DEFAULT_SPLIT_MAX_LINES 默认值写成' \
  && [ "$(grep -c '默认值写成' "$T/n117r2/multi_bad.err")" = 1 ]; } || n117r2_bad=1
[ "$n117r2_bad" = 0 ] || { echo "--n117-r2--"; for nm in sym_bad sym_ok ci_que ci_defval ar_bad ok_defaults multi_ok multi_bad; do echo "# $nm rc=$(cat "$T/n117r2/$nm.rc")"; cut -c1-260 "$T/n117r2/$nm.out" "$T/n117r2/$nm.err"; done; }
ok "入队硬检查·新117：不存在符号 scripts/forms.py::no_such_func_xyz 出提醒、存在符号零提醒；缺省/默认值写错出提醒、正确默认值零提醒；同行多常量只报写错的那个、绝不跨常量误报" $n117r2_bad

# 26. ux.py 子命令实证拦截正反回归（返工第 1 轮 F1/F2；第 2 轮封死尾标点路径边界与标准不做小节；第 3 轮收口 F1 围栏/缩进/标题级别状态机、F2 shell 反斜杠续行合并、F3 引号脱壳；第 4 轮收口 F1 中文标点/中文引号脱壳、F2 POSIX 无缝删除反斜杠续行、F3 CommonMark §4.5 围栏开闭）：逐行扫描，合法子命令/选项/占位符/中文标点后合法子命令/
#     中文散文/地盘头部单行与多文件/跨行头部一律放行退 0；非法子命令（score/trace/evaluate_review，含 fac ui ux、ASCII 句点/斜线尾标点、引号包裹、中文标点/中文引号与反斜杠续行）必拦退 2
#     并列出合法子命令；`scripts/ui/ux.py a.py`、`scripts/ui/ux.py scripts/flow.py`、`scripts/ui/ux.py docs/ux.md` 等路径续写不误拦退 0；
#     `## 不做、不许碰、改一处要同步的` / `## 不做什么` 不做区内提及禁用命令放行退 0，围栏内 `## 不做`、4 空格缩进 `    ## 不做`、`## 不做` 后跟一级标题复位后写 `ux.py score` 均照常退 2；
#     撤掉这段校验后非法样本退 0，把尾标点剥离、不做标题判定、围栏/缩进识别、标题级别复位、反斜杠续行合并或引号脱壳改回旧写法后对应样本也必红（负向核对，证明本条回归真覆盖该段）。
#     （负向核对见 A1 撤修：把 brief-check.sh 的 ux.py 校验段删掉后 b_score 退 0 红；
#       去掉尾标点剥离后 b_dot 退 0 红；把不做标题判定改回旧写法后 g_buzuo_std 退 2 红；
#       围栏/缩进/标题级别/续行/引号/中文标点/CommonMark 围栏任一修复撤掉后对应 F1/F2/F3 样本也退 0 或 2 红）
mkdir -p "$T/uxsub"
nuxbrief() {   # nuxbrief <名> <地盘> <正文>
  { printf '角色：作者\n时限：20 分钟\n地盘：%s\n\n# 任务\n\n%s\n\n## 判据\n- A1 [测试] true → 退出 0\n' "$2" "$3"; } > "$T/uxsub/$1.md"
}
nuxbrief_sec() {   # nuxbrief_sec <名> <小节标题> <正文>
  { printf '角色：作者\n时限：20 分钟\n地盘：a.py\n\n# 任务\n\n## %s\n%s\n\n## 判据\n- A1 [测试] true → 退出 0\n' "$2" "$3"; } > "$T/uxsub/$1.md"
}
nuxbrief b_score a.py '跑 python3 scripts/ui/ux.py score x.json'
nuxbrief b_trace a.py '跑 scripts/ui/ux.py trace'
nuxbrief b_eval a.py '跑 scripts/ui/ux.py evaluate_review'
nuxbrief b_fac a.py '跑 fac ui ux score'
nuxbrief b_cn a.py '跑 python3 scripts/ui/ux.py score，确认退 0。'
nuxbrief b_dot a.py '跑 python3 scripts/ui/ux.py score.'
nuxbrief b_slash a.py '跑 python3 scripts/ui/ux.py score/'
nuxbrief b_trace_dot a.py '跑 fac ui ux trace.'
nuxbrief g_all a.py '跑 python3 scripts/ui/ux.py check、scripts/ui/ux.py digest、scripts/ui/ux.py validate-trace、scripts/ui/ux.py init-trace、scripts/ui/ux.py schema'
nuxbrief g_opt a.py '跑 scripts/ui/ux.py -h、scripts/ui/ux.py --help、scripts/ui/ux.py <子命令>'
nuxbrief g_cn a.py '跑 python3 scripts/ui/ux.py check，确认退 0。'
nuxbrief g_check_dot a.py '跑 python3 scripts/ui/ux.py check.'
nuxbrief g_prose a.py 'scripts/ui/ux.py 的说明；fac ui ux 子命令跑分'
nuxbrief g_terr1 scripts/ui/ux.py '改一行'
nuxbrief g_terr2 'scripts/ui/ux.py scripts/flow.py' '改一行'
nuxbrief g_path_a a.py '改 scripts/ui/ux.py a.py'
nuxbrief g_path_flow a.py '改 scripts/ui/ux.py scripts/flow.py'
nuxbrief g_path_docs a.py '改 scripts/ui/ux.py docs/ux.md'
nuxbrief_sec g_buzuo_std '不做、不许碰、改一处要同步的' '- 不跑 python3 scripts/ui/ux.py score x.json'
nuxbrief_sec g_buzuo_sm '不做什么' '- 不跑 python3 scripts/ui/ux.py score x.json'
# 第 3 轮 F1：围栏内 ## 不做、4 空格缩进 ## 不做、## 不做 后跟一级标题复位，全部必须照常拦
cat > "$T/uxsub/b_f1_fence.md" <<'UXF1'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

```
## 不做
```

跑 python3 scripts/ui/ux.py score x.json

## 判据
- A1 [测试] true → 退出 0
UXF1
cat > "$T/uxsub/b_f1_indent.md" <<'UXF2'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

    ## 不做
跑 python3 scripts/ui/ux.py score x.json

## 判据
- A1 [测试] true → 退出 0
UXF2
cat > "$T/uxsub/b_f1_reset.md" <<'UXF3'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

## 不做
- 不碰

# 一级标题
跑 python3 scripts/ui/ux.py score x.json

## 判据
- A1 [测试] true → 退出 0
UXF3
cat > "$T/uxsub/g_f1_real.md" <<'UXF4'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

## 不做、不许碰、改一处要同步的
- 不跑 python3 scripts/ui/ux.py score x.json

## 判据
- A1 [测试] true → 退出 0
UXF4
# 第 3 轮 F2：反斜杠续行合并（score / "score" 退 2，check 退 0）
cat > "$T/uxsub/b_f2_cont.md" <<'UXF5'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

跑 python3 scripts/ui/ux.py \
  score x.json

## 判据
- A1 [测试] true → 退出 0
UXF5
cat > "$T/uxsub/b_f2_cont_q.md" <<'UXF6'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

跑 python3 scripts/ui/ux.py \
  "score" x.json

## 判据
- A1 [测试] true → 退出 0
UXF6
cat > "$T/uxsub/g_f2_cont_check.md" <<'UXF7'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

跑 python3 scripts/ui/ux.py \
  check x.json

## 判据
- A1 [测试] true → 退出 0
UXF7
# 第 3 轮 F3：引号包裹子命令脱壳（"score"/'score'/`trace` 退 2，"check"/'digest' 与路径 a.py/scripts/flow.py 退 0）
nuxbrief b_f3_dq a.py '跑 python3 scripts/ui/ux.py "score" x.json'
nuxbrief b_f3_sq a.py "跑 python3 scripts/ui/ux.py 'score' x.json"
nuxbrief b_f3_bt a.py '跑 python3 scripts/ui/ux.py `trace` x.json'
nuxbrief g_f3_dq_check a.py '跑 python3 scripts/ui/ux.py "check" x.json'
nuxbrief g_f3_sq_digest a.py "跑 python3 scripts/ui/ux.py 'digest' x.json"
nuxbrief g_f3_paths a.py '跑 python3 scripts/ui/ux.py a.py 与 python3 scripts/ui/ux.py scripts/flow.py'
# 第 4 轮 F1：中文标点/中文引号脱壳（score、/score？/score！/score】/“score” 退 2，check、/“check” 退 0）
nuxbrief b_f1_cn_enum a.py '跑 python3 scripts/ui/ux.py score、'
nuxbrief b_f1_cn_q a.py '跑 python3 scripts/ui/ux.py score？'
nuxbrief b_f1_cn_excl a.py '跑 python3 scripts/ui/ux.py score！'
nuxbrief b_f1_cn_br a.py '跑 python3 scripts/ui/ux.py score】'
nuxbrief b_f1_cn_quote a.py '跑 python3 scripts/ui/ux.py “score”'
nuxbrief g_f1_cn_check a.py '跑 python3 scripts/ui/ux.py check、'
nuxbrief g_f1_cn_quote_check a.py '跑 python3 scripts/ui/ux.py “check”'
# 第 4 轮 F2：POSIX 续行无缝删除反斜杠（ux.\+py、sc\+ore 退 2，ch\+eck 退 0）
cat > "$T/uxsub/b_f2_posix_dot.md" <<'UXF8'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

跑 python3 scripts/ui/ux.\
py score x.json

## 判据
- A1 [测试] true → 退出 0
UXF8
cat > "$T/uxsub/b_f2_posix_sc.md" <<'UXF9'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

跑 python3 scripts/ui/ux.py sc\
ore x.json

## 判据
- A1 [测试] true → 退出 0
UXF9
cat > "$T/uxsub/g_f2_posix_check.md" <<'UXF10'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

跑 python3 scripts/ui/ux.py ch\
eck x.json

## 判据
- A1 [测试] true → 退出 0
UXF10
# 第 4 轮 F3：CommonMark 围栏（外围栏内 ```python 不闭合，其内 ## 不做 不生效；同行 ```foo``` 不算开围栏）
cat > "$T/uxsub/b_f3_nested_fence.md" <<'UXF11'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

```
```python
## 不做
```
跑 python3 scripts/ui/ux.py score x.json

## 判据
- A1 [测试] true → 退出 0
UXF11
cat > "$T/uxsub/g_f3_inline_fence.md" <<'UXF12'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

```foo```
## 不做
- 不跑 python3 scripts/ui/ux.py score x.json

## 判据
- A1 [测试] true → 退出 0
UXF12
cat > "$T/uxsub/g_cross.md" <<'E2'
角色：作者
时限：20 分钟
地盘：scripts/ui/ux.py
预估：20 分

# 任务

改一行

## 判据
- A1 [测试] true → 退出 0
E2
cat > "$T/uxsub/b_after_buzuo.md" <<'E3'
角色：作者
时限：20 分钟
地盘：a.py

# 任务

## 不做、不许碰、改一处要同步的
- 不跑 python3 scripts/ui/ux.py score x.json

## 判据
- A1 [测试] 跑 python3 scripts/ui/ux.py score x.json → 退出 0
E3
nux_names="b_score b_trace b_eval b_fac b_cn b_dot b_slash b_trace_dot b_after_buzuo b_f1_fence b_f1_indent b_f1_reset b_f2_cont b_f2_cont_q b_f3_dq b_f3_sq b_f3_bt b_f1_cn_enum b_f1_cn_q b_f1_cn_excl b_f1_cn_br b_f1_cn_quote b_f2_posix_dot b_f2_posix_sc b_f3_nested_fence g_all g_opt g_cn g_check_dot g_prose g_terr1 g_terr2 g_path_a g_path_flow g_path_docs g_buzuo_std g_buzuo_sm g_cross g_f1_real g_f2_cont_check g_f3_dq_check g_f3_sq_digest g_f3_paths g_f1_cn_check g_f1_cn_quote_check g_f2_posix_check g_f3_inline_fence"
for nm in $nux_names; do
  (cd "$H" && bash .factory/brief-check.sh "$T/uxsub/$nm.md" testjob 作者) > "$T/uxsub/$nm.out" 2> "$T/uxsub/$nm.err"; echo $? > "$T/uxsub/$nm.rc"
done
nux_bad=0
for nm in b_score b_trace b_eval b_fac b_cn b_dot b_slash b_trace_dot b_after_buzuo b_f1_fence b_f1_indent b_f1_reset b_f2_cont b_f2_cont_q b_f3_dq b_f3_sq b_f3_bt b_f1_cn_enum b_f1_cn_q b_f1_cn_excl b_f1_cn_br b_f1_cn_quote b_f2_posix_dot b_f2_posix_sc b_f3_nested_fence; do
  { [ "$(cat "$T/uxsub/$nm.rc")" = 2 ] && has "$(cat "$T/uxsub/$nm.out" "$T/uxsub/$nm.err")" 'validate-trace'; } || nux_bad=1
done
for nm in g_all g_opt g_cn g_check_dot g_prose g_terr1 g_terr2 g_path_a g_path_flow g_path_docs g_buzuo_std g_buzuo_sm g_cross g_f1_real g_f2_cont_check g_f3_dq_check g_f3_sq_digest g_f3_paths g_f1_cn_check g_f1_cn_quote_check g_f2_posix_check g_f3_inline_fence; do
  { [ "$(cat "$T/uxsub/$nm.rc")" = 0 ] && ! has "$(cat "$T/uxsub/$nm.out" "$T/uxsub/$nm.err")" 'brief-check:'; } || nux_bad=1
done
has "$(cat "$T/uxsub/b_f2_posix_sc.out" "$T/uxsub/b_f2_posix_sc.err")" '不存在的 scripts/ui/ux.py 子命令 score：' || nux_bad=1
python3 - "$H/.factory/brief-check.sh" "$T/uxsub/brief-no-ux.sh" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
start = s.index("# ux.py 子命令实证拦截")
end = s.index("for w in warns:")
assert start < end
open(sys.argv[2], "w", encoding="utf-8").write(s[:start] + s[end:])
PY
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-no-ux.sh" "$T/uxsub/b_score.md" testjob 作者) > "$T/uxsub/no_ux.out" 2>&1; echo $? > "$T/uxsub/no_ux.rc"
{ [ "$(cat "$T/uxsub/no_ux.rc")" = 0 ] && ! has "$(cat "$T/uxsub/no_ux.out")" 'validate-trace'; } || nux_bad=1
python3 - "$H/.factory/brief-check.sh" "$T/uxsub" <<'PY'
import os, sys
src = open(sys.argv[1], encoding="utf-8").read()
out = sys.argv[2]
def mut(name, old, new):
    assert src.count(old) == 1, (name, src.count(old))
    open(os.path.join(out, name), "w", encoding="utf-8").write(src.replace(old, new))
mut("brief-old-f1.sh", r'''def _ux_strip_tail(_tok):
    _m = re.match(r"^(.+?)([.,;:/!?]+)$", _tok)
    if _m and not _ux_pathlike(_m.group(1)):
        return _m.group(1)
    return _tok''', r'''def _ux_strip_tail(_tok):
    return _tok''')
mut("brief-old-f2.sh", r'''            if _htext.startswith("不做"):
                _ux_skip_level = _lvl
                continue''', r'''            if _htext.startswith("不做") and not _htext[2:].strip():
                _ux_skip_level = _lvl
                continue''')
mut("brief-old-fence.sh", r'''    if not _in_fence:
        _head_m''', r'''    if True:
        _head_m''')
mut("brief-old-indent.sh", r'''_ux_head_re = re.compile(r"^ {0,3}(#{1,6})[ \t]+(.*)$")''', r'''_ux_head_re = re.compile(r"^\s*(#{1,6})[ \t]+(.*)$")''')
mut("brief-old-reset.sh", r'''            if _ux_skip_level and _lvl <= _ux_skip_level:''', r'''            if _ux_skip_level and _lvl == _ux_skip_level:''')
mut("brief-old-cont.sh", r'''        _nbs = len(_logical) - len(_logical.rstrip("\\"))''', r'''        _nbs = 0''')
mut("brief-old-quote.sh", r'''    _tok = _ux_unquote(_tok)''', r'''    _tok = _tok''')
mut("brief-old-cn-dequote.sh", r'''def _ux_dequote(_tok):
    _tok = _tok.lstrip("“”‘’【「『《（([{")
    _tok = re.split(r"[^\x20-\x7e]|[,;()\[\]{}]", _tok, maxsplit=1)[0]
    _tok = _ux_unquote(_tok)
    return _ux_strip_tail(_tok)''', r'''def _ux_dequote(_tok):
    _tok = _ux_strip_tail(_tok)
    _tok = _ux_unquote(_tok)
    return _ux_strip_tail(_tok)''')
mut("brief-old-f2-join.sh", r'''        _logical = _logical[:-1] + _nxt''', r'''        _logical = _logical.rstrip(" \t")[:-1] + " " + _nxt.lstrip(" \t")''')
mut("brief-old-f3-close.sh", r'''_ux_fence_close_re = re.compile(r"^ {0,3}(`{3,}|~{3,})[ \t]*$")''', r'''_ux_fence_close_re = re.compile(r"^ {0,3}(`{3,}|~{3,})")''')
mut("brief-old-f3-open.sh", r'''            if _marker[0] != "`" or "`" not in _open_m.group(2):''', r'''            if True:''')
PY
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-f1.sh" "$T/uxsub/b_dot.md" testjob 作者) > "$T/uxsub/old_f1.out" 2>&1; echo $? > "$T/uxsub/old_f1.rc"
{ [ "$(cat "$T/uxsub/old_f1.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_f1.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-f2.sh" "$T/uxsub/g_buzuo_std.md" testjob 作者) > "$T/uxsub/old_f2.out" 2>&1; echo $? > "$T/uxsub/old_f2.rc"
{ [ "$(cat "$T/uxsub/old_f2.rc")" = 2 ] && has "$(cat "$T/uxsub/old_f2.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-fence.sh" "$T/uxsub/b_f1_fence.md" testjob 作者) > "$T/uxsub/old_fence.out" 2>&1; echo $? > "$T/uxsub/old_fence.rc"
{ [ "$(cat "$T/uxsub/old_fence.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_fence.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-indent.sh" "$T/uxsub/b_f1_indent.md" testjob 作者) > "$T/uxsub/old_indent.out" 2>&1; echo $? > "$T/uxsub/old_indent.rc"
{ [ "$(cat "$T/uxsub/old_indent.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_indent.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-reset.sh" "$T/uxsub/b_f1_reset.md" testjob 作者) > "$T/uxsub/old_reset.out" 2>&1; echo $? > "$T/uxsub/old_reset.rc"
{ [ "$(cat "$T/uxsub/old_reset.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_reset.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-cont.sh" "$T/uxsub/b_f2_cont.md" testjob 作者) > "$T/uxsub/old_cont.out" 2>&1; echo $? > "$T/uxsub/old_cont.rc"
{ [ "$(cat "$T/uxsub/old_cont.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_cont.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-quote.sh" "$T/uxsub/b_f3_dq.md" testjob 作者) > "$T/uxsub/old_quote.out" 2>&1; echo $? > "$T/uxsub/old_quote.rc"
{ [ "$(cat "$T/uxsub/old_quote.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_quote.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-cn-dequote.sh" "$T/uxsub/b_f1_cn_enum.md" testjob 作者) > "$T/uxsub/old_cn.out" 2>&1; echo $? > "$T/uxsub/old_cn.rc"
{ [ "$(cat "$T/uxsub/old_cn.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_cn.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-f2-join.sh" "$T/uxsub/b_f2_posix_dot.md" testjob 作者) > "$T/uxsub/old_f2j.out" 2>&1; echo $? > "$T/uxsub/old_f2j.rc"
{ [ "$(cat "$T/uxsub/old_f2j.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_f2j.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-f3-close.sh" "$T/uxsub/b_f3_nested_fence.md" testjob 作者) > "$T/uxsub/old_f3c.out" 2>&1; echo $? > "$T/uxsub/old_f3c.rc"
{ [ "$(cat "$T/uxsub/old_f3c.rc")" = 0 ] && ! has "$(cat "$T/uxsub/old_f3c.out")" 'validate-trace'; } || nux_bad=1
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/uxsub/brief-old-f3-open.sh" "$T/uxsub/g_f3_inline_fence.md" testjob 作者) > "$T/uxsub/old_f3o.out" 2>&1; echo $? > "$T/uxsub/old_f3o.rc"
{ [ "$(cat "$T/uxsub/old_f3o.rc")" = 2 ] && has "$(cat "$T/uxsub/old_f3o.out")" 'validate-trace'; } || nux_bad=1
[ "$nux_bad" = 0 ] || { echo "--ux-subcmd--"; for nm in $nux_names no_ux old_f1 old_f2 old_fence old_indent old_reset old_cont old_quote old_cn old_f2j old_f3c old_f3o; do echo "# $nm rc=$(cat "$T/uxsub/$nm.rc" 2>/dev/null)"; cut -c1-260 "$T/uxsub/$nm.out" "$T/uxsub/$nm.err" 2>/dev/null; done; }
ok "入队硬检查·ux.py 子命令：非法 score/trace/evaluate_review（含 fac ui ux、ASCII 句点/斜线尾标点、中文标点/中文引号、反斜杠续行、引号包裹）退 2 并列出 validate-trace 等合法子命令；5 个合法子命令/-h/--help/<子命令>/中文标点后合法子命令/路径续写/中文散文/地盘头部单行多文件与跨行/引号包裹合法子命令与路径均退 0；标准不做小节「## 不做、不许碰、改一处要同步的」与「## 不做什么」内提及禁用命令放行、围栏内「## 不做」、4 空格缩进「    ## 不做」、「## 不做」后跟一级标题复位与正文/判据同样命令仍拦；第 4 轮 F1/F2/F3 中文标点与中文引号脱壳、POSIX 无缝续行与 CommonMark 围栏开闭正反样本全过；撤掉校验段、去掉尾标点剥离、改回旧不做标题判定、撤掉围栏/缩进/标题级别复位/续行合并/引号脱壳/中文标点脱壳/POSIX 续行/CommonMark 围栏开闭任一修复均必红（负向核对）" $nux_bad

# 27. T15 收口：ux.py POSIX 引号上下文脱壳、无断言 git 配置注入约定形状直拦、git diff -- 选项终点与取反。
#     ux.py：未引用上下文反斜杠还原下一字符（sc\ore/bog\us 拦、ch\eck 放），单引号内字面保留（'ch\eck' 拦），
#     双引号内只脱 " \ $ `（"ch\eck" 拦，"check"/'check' 放）；负向核对：退回全局去反斜杠变异时 'ch\eck' 放行退 0 必红。
#     git：无断言段里的 -c / --config-env / GIT_CONFIG* / git config alias.* 一律退 2 并指路，只豁免 -c core.quotepath=false 且非 status、非缺有效退出码的 diff；
#     git diff 切词扫到 -- 立即停止，--no-exit-code/--no-quiet 按顺序取反；非 git 的 bash -c 位置参数写法零误伤。
mkdir -p "$T/t15"
python3 - "$T/t15" <<'PYT15'
import os, sys
d = sys.argv[1]
def ux(name, tok):
    open(os.path.join(d, name + ".md"), "w", encoding="utf-8").write(
        "角色：作者\n时限：20 分钟\n地盘：a.py\n\n# 任务\n\n跑 python3 scripts/ui/ux.py %s x.json\n\n## 判据\n- A1 [测试] true → 退出 0\n" % tok)
for name, tok in [
    ("t15a_sc", "sc\\ore"), ("t15a_bog", "bog\\us"),
    ("t15a_sq", "'ch\\eck'"), ("t15a_dq", '"ch\\eck"'),
    ("t15a_ch", "ch\\eck"), ("t15a_check", "check"),
    ("t15a_dq_ok", '"check"'), ("t15a_sq_ok", "'check'"),
]:
    ux(name, tok)
def crit(name, cmd):
    open(os.path.join(d, name + ".md"), "w", encoding="utf-8").write(
        "角色：作者\n时限：20 分钟\n地盘：scripts/forms.py\n预估：5 分 10 行\n\n# 任务\n\n改一行。\n\n## 判据\n- A1 [测试] %s → 退出 0\n" % cmd)
for name, cmd in [
    ("t15b_c1", "git -c alias.st=status st"),
    ("t15b_c2", "git -c 'alias.st=status' st"),
    ("t15b_c3", "git -c alias.d=diff d"),
    ("t15b_c4", "git -c alias.ST=status ST"),
    ("t15b_env", "git --config-env=alias.st=A st"),
    ("t15b_gitenv", "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=alias.st GIT_CONFIG_VALUE_0=status git st"),
    ("t15b_alias", "git config alias.st status && git st"),
    ("t15b_ok1", "git -c core.quotepath=false diff --exit-code"),
    ("t15b_ok2", "git -c core.quotepath=false log -n 1"),
    ("t15b_ok3", 'test -z "$(git -c alias.st=status st)"'),
    ("t15b_ok4", "git config --list"),
    ("t15c_dash_exit", "git diff -- --exit-code"),
    ("t15c_dash_quiet", "git diff -- --quiet"),
    ("t15c_neg_exit", "git diff --exit-code --no-exit-code"),
    ("t15c_neg_quiet", "git diff --quiet --no-quiet"),
    ("t15c_py", "python3 -c \"import subprocess; subprocess.run(['git','diff','--','--exit-code'])\""),
    ("t15c_ok1", "git diff --exit-code -- scripts/forms.py"),
    ("t15c_ok2", "git diff --quiet -- scripts/forms.py"),
    ("t15c_ok3", "git diff --cached --quiet"),
    ("t15_ng1", "bash -c 'cd \"$1\" && pytest -q' _ \"$DIR\""),
    ("t15_ng2", "bash -c 'echo \"$1\"' _ \"$X\""),
]:
    crit(name, cmd)
PYT15
t15_names="t15a_sc t15a_bog t15a_sq t15a_dq t15a_ch t15a_check t15a_dq_ok t15a_sq_ok t15b_c1 t15b_c2 t15b_c3 t15b_c4 t15b_env t15b_gitenv t15b_alias t15b_ok1 t15b_ok2 t15b_ok3 t15b_ok4 t15c_dash_exit t15c_dash_quiet t15c_neg_exit t15c_neg_quiet t15c_py t15c_ok1 t15c_ok2 t15c_ok3 t15_ng1 t15_ng2"
for nm in $t15_names; do
  (cd "$H" && FAC_PROJECT_ROOT="$H" bash .factory/brief-check.sh "$T/t15/$nm.md" testjob 作者) > "$T/t15/$nm.out" 2>&1; echo $? > "$T/t15/$nm.rc"
done
t15_bad=0
for nm in t15a_sc t15a_bog t15a_sq t15a_dq; do
  { [ "$(cat "$T/t15/$nm.rc")" = 2 ] && has "$(cat "$T/t15/$nm.out")" 'validate-trace'; } || t15_bad=1
done
for nm in t15a_ch t15a_check t15a_dq_ok t15a_sq_ok; do
  { [ "$(cat "$T/t15/$nm.rc")" = 0 ] && [ ! -s "$T/t15/$nm.out" ]; } || t15_bad=1
done
for nm in t15b_c1 t15b_c2 t15b_c3 t15b_c4 t15b_env t15b_gitenv t15b_alias; do
  { [ "$(cat "$T/t15/$nm.rc")" = 2 ] && has "$(cat "$T/t15/$nm.out")" '判据里无断言的 git 配置注入' \
    && has "$(cat "$T/t15/$nm.out")" '仅豁免 -c core.quotepath=false'; } || t15_bad=1
done
for nm in t15b_ok1 t15b_ok2 t15b_ok3 t15b_ok4; do
  { [ "$(cat "$T/t15/$nm.rc")" = 0 ] && [ ! -s "$T/t15/$nm.out" ]; } || t15_bad=1
done
for nm in t15c_dash_exit t15c_dash_quiet t15c_neg_exit t15c_neg_quiet t15c_py; do
  { [ "$(cat "$T/t15/$nm.rc")" = 2 ] && has "$(cat "$T/t15/$nm.out")" '不会拦越界文件'; } || t15_bad=1
done
for nm in t15c_ok1 t15c_ok2 t15c_ok3 t15_ng1 t15_ng2; do
  { [ "$(cat "$T/t15/$nm.rc")" = 0 ] && [ ! -s "$T/t15/$nm.out" ]; } || t15_bad=1
done
python3 - "$H/.factory/brief-check.sh" "$T/t15/brief-old-unquote.sh" <<'PY'
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = r'''def _ux_dequote(_tok):
    _tok = _tok.lstrip("“”‘’【「『《（([{")
    _tok = re.split(r"[^\x20-\x7e]|[,;()\[\]{}]", _tok, maxsplit=1)[0]
    _tok = _ux_unquote(_tok)
    return _ux_strip_tail(_tok)'''
new = r'''def _ux_dequote(_tok):
    _tok = _tok.lstrip(" \"'`“”‘’【「『《（([{")
    _tok = re.split(r"[^\x20-\x7e]|[,;()\[\]{}]", _tok, maxsplit=1)[0]
    _tok = re.sub(r"[\"'`\\]", "", _tok)
    return _ux_strip_tail(_tok)'''
assert src.count(old) == 1, src.count(old)
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, new))
PY
(cd "$H" && FAC_PROJECT_ROOT="$H" bash "$T/t15/brief-old-unquote.sh" "$T/t15/t15a_sq.md" testjob 作者) > "$T/t15/old_unquote.out" 2>&1; echo $? > "$T/t15/old_unquote.rc"
{ [ "$(cat "$T/t15/old_unquote.rc")" = 0 ] && ! has "$(cat "$T/t15/old_unquote.out")" 'validate-trace'; } || t15_bad=1
[ "$t15_bad" = 0 ] || { echo "--t15--"; for nm in $t15_names old_unquote; do echo "# $nm rc=$(cat "$T/t15/$nm.rc" 2>/dev/null)"; cut -c1-260 "$T/t15/$nm.out" 2>/dev/null; done; }
ok "入队硬检查·T15：ux.py POSIX 引号上下文脱壳（未引用反斜杠还原、单引号字面保留、双引号仅脱 \" \\ \$ \`）正反全过，退回全局去反斜杠变异时 'ch\eck' 放行必红；无断言 git -c/--config-env/GIT_CONFIG*/git config alias.* 约定形状直拦并指路（仅豁免 -c core.quotepath=false 且非 status/缺有效退出码 diff），真断言与 git config --list 放行；git diff 认 -- 选项终点与 --no-exit-code/--no-quiet 取反（直写与 python3 列表同口径）；非 git 的 bash -c 位置参数写法零误伤" $t15_bad
