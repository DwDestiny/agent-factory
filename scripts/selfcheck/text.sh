echo "== 文字"
# 跨平台写法：只在 Linux 的 GNU 工具、bash 4/5 下对、macOS 自带的 bash 3.2 和 BSD 工具下不对的写法，一条条登记在 scripts/portability.py，自检扫全仓库。
# 挨了新坑先登记再修；一时改不了的写进 scripts/portability.allow，名单只许减：名单外的新命中红，名单里已经不命中的行也红
port="$(python3 "$H/scripts/portability.py" "$H" 2>&1)"; rc=$?
[ $rc = 0 ]; ok "脚本不用 macOS 自带的 bash 3.2 和 BSD 工具下不对的写法（登记表 scripts/portability.py，名单 scripts/portability.allow）$port" $?
python3 "$H/scripts/portability.py" --selftest "$H/scripts/fac" 2>&1; ok "跨平台登记表负向核对：往 scripts/fac 的副本里插一条 bash 3.2 没有的写法就红，报错里写了正确写法；名单按文件、规则、指纹认，行号只是提示（写错了照样过）；名单一条只放行一处（照抄名单内的那一行，副本照红）；.md 第二段 bash 代码块里的也红（第一段关上以后曾经整段不扫）；登记表补的几样（case 落到下一支的两种写法、typeset 的变量引用、touch 的 --date、sed 的 --in-place 和 -i 带空后缀）各写一行都报；引号里、echo 后面说的 sed -i、date -d 这些不报，真跑的（sh -c 后面、命令替换里的）照报；.py 里当参数名、变量名、键名用的 timeout（判空、赋默认值那种写法）不报，嵌在字符串里要到 shell 里跑的 timeout 命令照报，带引号的 timeout 单独成一个元素的、字符串只装了个 timeout 再往下拼的也报；补 PATH 兜底只认 shell 脚本代码行里那一种固定写法，注释里、python 和 markdown 里写的都不算，timeout 照红" $?
# heredoc-cmdsub-rparen 正反核对：$(bash <<'E' 正文里的未配对 case 分支 ) 必红；配对括号 $(python3 - <<'PY' ...) 放行
DH="$(mktemp -d)"; mkdir -p "$DH/scripts"
python3 - "$DH" <<'PYH'
import os, sys
d = sys.argv[1]
open(os.path.join(d, "scripts", "bad.sh"), "w", encoding="utf-8").write("#!/usr/bin/env bash\nx=$(bash <<'E'\ncase x in a) echo 1;; esac\nE\n)\n")
open(os.path.join(d, "scripts", "good.sh"), "w", encoding="utf-8").write("#!/usr/bin/env bash\nx=$(python3 - <<'PY'\nprint(1)\nPY\n)\n")
open(os.path.join(d, "scripts", "cross_bad.sh"), "w", encoding="utf-8").write("#!/usr/bin/env bash\nx=$(\n  python3 - <<'PY'\n  value = 1\n)\nPY\n)\n")
open(os.path.join(d, "scripts", "cross_good.sh"), "w", encoding="utf-8").write("#!/usr/bin/env bash\nx=$(\n  python3 - <<'PY'\n  print((1, 2))\n  s = \") had \"\"\"\nPY\n)\ny=$((\n  1 +\n  2\n))\n")
PYH
outb="$(python3 "$H/scripts/portability.py" "$DH" --only scripts/bad.sh 2>&1)"; rb=$?
outg="$(python3 "$H/scripts/portability.py" "$DH" --only scripts/good.sh 2>&1)"; rg=$?
outx="$(python3 "$H/scripts/portability.py" "$DH" --only scripts/cross_bad.sh 2>&1)"; rx=$?
outy="$(python3 "$H/scripts/portability.py" "$DH" --only scripts/cross_good.sh 2>&1)"; ry=$?
rm -rf "$DH"
[ "$rb" = 1 ] && has "$outb" "[heredoc-cmdsub-rparen]" && [ "$rg" = 0 ] && [ -z "$outg" ] && [ "$rx" = 1 ] && has "$outx" "[heredoc-cmdsub-rparen]" && [ "$ry" = 0 ] && [ -z "$outy" ]; r=$?
ok "portability heredoc-cmdsub-rparen 正反：heredoc 命令替换正文里的未配对 case 分支右括号必红并给出修复建议，括号配对的 heredoc 命令替换放行；命令替换开在上一行、下一行才写 <<TAG 的跨行写法也必红，算术展开与成对括号放行（负向：漏拦或误报就红）" $r
# heredoc-cmdsub-quote 正反核对（PR #211 复发门禁）：双引号包着的命令替换里嵌 here-doc，正文写 sed \'s/^/  /\' 必红、未配对单引号必红、${{ 必红；here-doc 移出 $( ) 重定向到文件再读回必绿；正常配对单引号放行
DQ="$(mktemp -d)"; mkdir -p "$DQ/scripts"
python3 - "$DQ" <<'PYQ'
import os, sys
d = sys.argv[1]
w = lambda name, s: open(os.path.join(d, "scripts", name), "w", encoding="utf-8").write(s)
w("q_esc.sh", "#!/usr/bin/env bash\no=\"$(python3 - <<'PY'\nsed \\'s/^/  /\\' < in.txt\nPY\n)\"\n")
w("q_odd.sh", "#!/usr/bin/env bash\no=\"$(python3 - <<'PY'\necho it" + "'" + "s broken\nPY\n)\"\n")
w("q_brace.sh", "#!/usr/bin/env bash\no=\"$(python3 - <<'PY'\necho ${{ matrix.x }}\nPY\n)\"\n")
w("q_good.sh", "#!/usr/bin/env bash\no=\"$(python3 - <<'PY'\nprint('paired')\nsed 's/^/  /'\nPY\n)\"\n")
w("q_out.sh", "#!/usr/bin/env bash\npython3 - <<'PY' > tmp.txt\nsed \\'s/^/  /\\' < in.txt\nPY\no=\"$(cat tmp.txt)\"\n")
PYQ
qe="$(python3 "$H/scripts/portability.py" "$DQ" --only scripts/q_esc.sh 2>&1)"; re1=$?
qo="$(python3 "$H/scripts/portability.py" "$DQ" --only scripts/q_odd.sh 2>&1)"; re2=$?
qb="$(python3 "$H/scripts/portability.py" "$DQ" --only scripts/q_brace.sh 2>&1)"; re3=$?
qg="$(python3 "$H/scripts/portability.py" "$DQ" --only scripts/q_good.sh 2>&1)"; re4=$?
qt="$(python3 "$H/scripts/portability.py" "$DQ" --only scripts/q_out.sh 2>&1)"; re5=$?
rm -rf "$DQ"
[ "$re1" = 1 ] && has "$qe" "[heredoc-cmdsub-quote]" && has "$qe" "重定向到临时文件" && [ "$re2" = 1 ] && has "$qo" "[heredoc-cmdsub-quote]" && [ "$re3" = 1 ] && has "$qb" "[heredoc-cmdsub-quote]" && [ "$re4" = 0 ] && [ -z "$qg" ] && [ "$re5" = 0 ] && [ -z "$qt" ]; r=$?
ok "portability heredoc-cmdsub-quote 正反（PR #211 复发门禁）：双引号包着的命令替换里嵌 here-doc，正文写 \\' 转义单引号（sed \\'s/^/  /\\'）、未配对单引号、\${{ 三样必红并给出改法；here-doc 移出命令替换、重定向到临时文件再读回必绿，正常配对单引号放行（负向：撤掉这条规则这三处必漏过，见 A3 撤修核对）" $r
# <<< here-string 正反核对：<<< 不是 <<TAG here-doc。独立行后面真有 heredoc-cmdsub-quote/rparen 必须照报；命令替换里写 <<< 后接普通 case 不得误报
HS="$(mktemp -d)"; mkdir -p "$HS/scripts"
python3 - "$HS" <<'PYHS'
import os, sys
d = sys.argv[1]
w = lambda name, s: open(os.path.join(d, "scripts", name), "w", encoding="utf-8").write(s)
w("hs_q.sh", r"""#!/usr/bin/env bash
grep -q x <<< "foo"
o="$(python3 - <<'PY'
sed \'s/^/  /\' < in.txt
PY
)"
""")
w("hs_r.sh", r"""#!/usr/bin/env bash
grep -q x <<<foo
x=$(bash <<'E'
case x in a) echo 1;; esac
E
)
""")
w("hs_good.sh", r"""#!/usr/bin/env bash
x="$(grep -q x <<< "foo")"
case x in a) echo 1;; esac
""")
PYHS
hq="$(python3 "$H/scripts/portability.py" "$HS" --only scripts/hs_q.sh 2>&1)"; rh1=$?
hr="$(python3 "$H/scripts/portability.py" "$HS" --only scripts/hs_r.sh 2>&1)"; rh2=$?
hg="$(python3 "$H/scripts/portability.py" "$HS" --only scripts/hs_good.sh 2>&1)"; rh3=$?
rm -rf "$HS"
[ "$rh1" = 1 ] && has "$hq" "[heredoc-cmdsub-quote]" && [ "$rh2" = 1 ] && has "$hr" "[heredoc-cmdsub-rparen]" && [ "$rh3" = 0 ] && [ -z "$hg" ]; r=$?
ok "portability <<< here-string 正反：独立行 grep -q x <<< \"foo\" 或 <<<foo 不吞后续行，后面的 heredoc-cmdsub-quote/rparen 真违规照红；命令替换里 x=\"$(grep -q x <<< \"foo\")\" 后接普通 case 0 误报（负向：撤掉 <<< 排除这三处必红，见 A3 撤修核对）" $r
# sed-inline-iac 正反核对
SI="$(mktemp -d)"; mkdir -p "$SI/scripts"
python3 - "$SI" <<'PYSI'
import os, sys
d = sys.argv[1]
red = ("#!/usr/bin/env bash\n"
       "sed '/pat/i\\inserted'\n"
       'sed "1a\\added"\n'
       "sed -e '2c\\changed'\n"
       "sed '1,3i\\line'\n"
       "sed -n '/x/i\\y' f\n"
       "sed -E '1a\\text' f\n"
       "sed -i.bak '1i\\text' f\n"
       "sed -ne '2c\\text' f\n"
       "sed '/a/,/b/i\\text' f\n"
       "sed --expression='/a/,/b/i\\text' f\n"
       "sed '/x/!a\\text' f\n"
       "sh -c \"sed '/x/i\\y' f\"\n"
       "eval \"sed '/x/i\\y' f\"\n"
       "x=" + "$" + "(sed '/x/i\\y' f)\n"
       "sed '1i text' f\n"
       "sed '1a some text' f\n"
       "sed '1i\\ text' f\n"
       "sed '/pat/c replacement' f\n"
       "sudo sed '1i text' f\n"
       "sudo -n sed '1i foo' f\n"
       "sudo -u root sed '1i foo' f\n"
       "find . -exec sed '1i text' {} \\;\n"
       "sed '1atext' f\n"
       "sed '1itext' f\n"
       "sed '1ctext' f\n"
       "sed '/pat/atext' f\n"
       "sed '1,3ctext' f\n"
       'git ls-files "*.sh" | xargs sed -i "1i\\#!/usr/bin/env bash"\n'
       'grep -l foo f | xargs sed "1a text"\n'
       "xargs -0 -n 1 sed -e '1i\\x' f\n"
       "xargs -I{} sed '1a text' {}\n"
       "sed -e '1i\\foo' -e '2a\\bar' f\n")
green = ("#!/usr/bin/env bash\n"
         "sed 's/pat/new\\npat/'\n"
         "sed 's|a/i\\b|c|'\n"
         "echo \"sed '/x/i\\y'\"\n"
         "grep -n -e 'xargs -r' f\n"
         "grep -e 'sed -i ' f\n"
         "sed 's/x/ date -d 明天 /' f\n"
         "sed -e 's/x/ sed -i s/a/b/ /' f\n"
         "sed '/x/i" + "\\" + "\ntext' 文件\n"
         "xargs sed 's/a/b/' f\n"
         "xargs -0 -n 1 sed 's/a/b/' f\n"
         "sed '1p' f\n"
         "sed '1d' f\n"
         "sed ':a' f\n"
         "sed 'ba' f\n"
         "sed 'ta' f\n"
         "sed '1s/a/b/' f\n"
         "sed '1y/a/b/' f\n"
         "sed '3r file;i stuff' f\n"
         'sed "/a/i' + "\\\\" + '\ntext" f\n'
         "sed -e '/x/i\\' -e 'text' f\n"
         "sed -E -e '/x/a\\' -e 'text' f\n"
         "sed --expression='/x/c\\' --expression='text' f\n"
         "sed -e '/x/i\\' -e 'line1\\' -e 'line2' f\n")
apos_sh = ("#!/usr/bin/env bash\n"
           "rm -f old # don't keep stale files\n"
           "sed '1i foo' f\n"
           "cat <<'EOF'\n"
           "Usage: don't run as root\n"
           "EOF\n"
           "sed '1i foo' f\n")
apos_md = ("# t\n```bash\n"
           "rm -f old # don't keep stale files\n"
           "sed '1i foo' f\n"
           "cat <<'EOF'\n"
           "Usage: don't run as root\n"
           "EOF\n"
           "sed '1i foo' f\n"
           "```\n")
open(os.path.join(d, "scripts", "red.sh"), "w", encoding="utf-8").write(red)
open(os.path.join(d, "scripts", "green.sh"), "w", encoding="utf-8").write(green)
open(os.path.join(d, "scripts", "apos.sh"), "w", encoding="utf-8").write(apos_sh)
open(os.path.join(d, "scripts", "apos.md"), "w", encoding="utf-8").write(apos_md)
PYSI
outr="$(python3 "$H/scripts/portability.py" "$SI" --only scripts/red.sh 2>&1)"; rr=$?
outg="$(python3 "$H/scripts/portability.py" "$SI" --only scripts/green.sh 2>&1)"; rg=$?
outa="$(python3 "$H/scripts/portability.py" "$SI" --only scripts/apos.sh 2>&1)"; ra=$?
outm="$(python3 "$H/scripts/portability.py" "$SI" --only scripts/apos.md 2>&1)"; rm=$?
rm -rf "$SI"
[ "$rr" = 1 ] && has "$outr" "[sed-inline-iac]" && [ "$rg" = 0 ] && [ -z "$outg" ] && [ "$ra" = 1 ] && has "$outa" "apos.sh:3 [sed-inline-iac]" && has "$outa" "apos.sh:7 [sed-inline-iac]" && [ "$rm" = 1 ] && has "$outm" "apos.md:4 [sed-inline-iac]" && has "$outm" "apos.md:8 [sed-inline-iac]" ]; r=$?
ok "portability sed-inline-iac 正反：GNU 单行 sed i\\/a\\/c\\ 以及 i\\ 加空白、i 加空白后接正文、地址后粘连 i/a/c 接正文（含 -n/-E/-i.bak/-ne、单/双/反选地址、sh -c/eval/命令替换、sudo 及 -n/-u 等短选项、find -exec、xargs 及 -0 -n 1/-I{} 选项）必红并给出修复建议；s/y 替换、p/d/q/:a/ba/ta 等合法单字母命令、r/w 文件名里的分号、xargs sed 's/a/b/'、单双引号跨行 BSD i\\ 换行写法、echo 说明文字与 grep -e 零误伤（负向：漏拦或误报就红）" $r
if [ "$(uname -s)" = Darwin ]; then
# macOS 真 BSD /usr/bin/sed 实跑：把 GNU 单行 i/a/c 写法与跨行/安全写法放在 python3 里逐条跑，避免 .sh 裸 sed 字面量被 portability.py 扫到，也避开 bash 3.2 引号差异
python3 - <<'PYBSD'
import os, shlex, subprocess, sys, tempfile

SED = "/usr/bin/sed"
ENV = dict(os.environ, LC_ALL="C")
failures = []

def fresh(work):
    p = os.path.join(work, "f")
    with open(p, "w", encoding="utf-8") as fh:
        fh.write("a\nb\n")
    return p

def run(argv):
    return subprocess.run(argv, capture_output=True, text=True, env=ENV, timeout=10)

def bsd_error(r):
    err = (r.stderr or "").strip()
    low = err.lower()
    if r.returncode == 0:
        return False
    return ("extra characters" in low
            or ("sed:" in low and any(k in low for k in ("command", "syntax", "unterminated", "invalid", "expected", "extra"))))

with tempfile.TemporaryDirectory(prefix="bsd-sed-") as work:
    red = [
        ("/x/i\\inserted", ["/x/i\\inserted"]),
        ("1a\\added", ["1a\\added"]),
        ("-e 2c\\changed", ["-e", "2c\\changed"]),
        ("-n /x/i\\y", ["-n", "/x/i\\y"]),
        ("1i text", ["1i text"]),
        ("1i\\ text", ["1i\\ text"]),
        ("1atext", ["1atext"]),
    ]
    red_total = len(red) + 1
    red_ok = 0
    for name, args in red:
        r = run([SED] + args + [fresh(work)])
        if bsd_error(r):
            red_ok += 1
        else:
            failures.append("必红 %s: rc=%s err=%r" % (name, r.returncode, r.stderr[:200]))

    f = fresh(work)
    shcmd = "printf '%s\\n' \"$1\" | xargs /usr/bin/sed -i '' '1a text'"
    r = subprocess.run(["/bin/sh", "-c", shcmd, "sh", f], capture_output=True, text=True, env=ENV, timeout=10)
    if bsd_error(r):
        red_ok += 1
    else:
        failures.append("必红 xargs: rc=%s err=%r" % (r.returncode, r.stderr[:200]))

    green_total = 4
    green_ok = 0
    def green(label, r, want):
        if r.returncode == 0 and r.stdout == want:
            return True
        failures.append("必绿 %s: rc=%s out=%r err=%r" % (label, r.returncode, r.stdout[:120], r.stderr[:200]))
        return False

    r = run([SED, "/a/i\\\ninserted", fresh(work)])
    if green("跨行直接参数", r, "inserted\na\nb\n"):
        green_ok += 1

    single = "sed '/a/i\\\ntext' " + shlex.quote(fresh(work))
    r = subprocess.run(["/bin/sh", "-c", single], capture_output=True, text=True, env=ENV, timeout=10)
    if green("sh 单引号跨行", r, "text\na\nb\n"):
        green_ok += 1

    double = 'sed "/a/i\\\\\ntext" ' + shlex.quote(fresh(work))
    r = subprocess.run(["/bin/sh", "-c", double], capture_output=True, text=True, env=ENV, timeout=10)
    if green("sh 双引号跨行", r, "text\na\nb\n"):
        green_ok += 1

    r = run([SED, "s/a/A/", fresh(work)])
    if green("s///", r, "A\nb\n"):
        green_ok += 1

print("BSD sed 实跑：必红 %d/%d，必绿 %d/%d" % (red_ok, red_total, green_ok, green_total))
if failures:
    for x in failures:
        print("FAIL " + x)
    sys.exit(1)
PYBSD
rc_bsd=$?
ok "macOS BSD /usr/bin/sed 单行 i/a/c 实跑必报错、跨行写法与 s/// 正常通过" $rc_bsd
fi
bash -n "$H/fac" && bash -n "$H/scripts/fac" && bash -n "$H/scripts/update.sh" && bash -n "$H/scripts/verify-check.sh" && ( for e in "$H"/scripts/engines/*; do [ -f "$e" ] && [ -x "$e" ] || continue; bash -n "$e" || exit 1; done ); ok "fac 语法" $?
hp=0; for i in $(seq 1 20); do (set -o pipefail; bash "$H/fac" help | grep -q 'fac add') || hp=$((hp+1)); done
[ "$hp" = 0 ]; ok "fac help 在 pipefail 管道提前关上时不带 SIGPIPE 退（连跑 20 次）" $?
bash -n "$H/.agents/skills/verify-factory/ctl"; ok "验收 skill 的 ctl 过 bash -n" $?
[ -d "$H/.agents/skills/verify-factory" ] && bash "$H/scripts/verify-check.sh" "$H/.agents/skills/verify-factory" >/dev/null 2>&1; ok "本仓库这份 verify-factory 过 verify-check 结构体检" $?
[ "$(wc -c < "$H/SKILL.md")" -le 9000 ]; ok "SKILL.md 不超过 9000 字节" $?
trial="$(cd "$H" && cat references/trial.md assets/templates/trial.md assets/templates/brief-trial.md | wc -c)"   # 发版前体验单独算：发版前才读
issue="$(wc -c < "$H/references/issue.md")"   # 提 issue 的指引也单独算：出了毛病才读
# 递归算：references、templates 下的子目录都算进来（以前只数顶层，designs/ 这种子目录里放多长都没人管）；开工前几步那两份子目录有自己的额度，不重复算
total="$(find "$H/references" "$H/assets/templates" -name '*.md' | grep -vE '/(references|assets/templates)/plan/|/references/trial\.md$|/references/issue\.md$|/references/visibility-checklist\.md$|/assets/templates/trial\.md$|/assets/templates/brief-trial\.md$' | xargs cat "$H/SKILL.md" | wc -c | tr -d ' ')"
[ "$total" -le 38000 ]; ok "文字总量 $total 字节，不超过 38000（超了先删，别调高）" $?
plan="$(cat "$H"/references/plan/*.md "$H"/assets/templates/plan/*.md | wc -c)"   # 开工前几步单独算：用到才读，不占开发那份的额度
[ "$plan" -le 16000 ]; ok "开工前几步的文字 $plan 字节，不超过 16000（超了先删，别调高）" $?
[ "$trial" -le 3200 ]; ok "发版前体验的文字 $trial 字节，不超过 3200（超了先删，别调高）" $?
[ "$issue" -le 1600 ]; ok "提 issue 的指引 $issue 字节，不超过 1600" $?
if [ -f "$H/references/visibility-checklist.md" ]; then
  vc="$(wc -c < "$H/references/visibility-checklist.md")"
  [ "$vc" -le 3200 ]; ok "公开仓可见度清单 $vc 字节，不超过 3200（超了先删，别调高）" $?
fi
# 排版本先跟老板对齐：做法里对齐排在定结论前面；评审表有“老板原话”一栏；示例和本仓库的评审表每行都填了（原话或“无需问：理由”），本仓库没有待补、待评审的占位
bossrows() { LC_ALL=C awk -F'|' -v h="## 需求评审" '$0==h{p=1;next} /^## /{p=0} p&&/^\|/&&!/^\|[-| ]+$/{ if(!hd){hd=1;next} d++; s=$7; gsub(/^ +| +$/,"",s); if(s==""||s~/^</) printf "row%s ", d } END{ if(!hd) printf "no-table "; else if(!d) printf "no-rows "}' "$1"; }   # 表头之后一条数据行都没有也算没填：空表不许绿
ba="$(grep -n '先跟老板对齐' "$H/references/replan.md" | head -1 | cut -d: -f1)"; bb="$(grep -n '逐条定结论' "$H/references/replan.md" | head -1 | cut -d: -f1)"
[ -n "$ba" ] && [ -n "$bb" ] && [ "$ba" -lt "$bb" ] && grep -q '先跟老板对齐' "$H/SKILL.md" && grep -q '^| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 | 老板原话 |$' "$H/assets/templates/plan/versions.md" && ! grep -qE '待补|待评审|还没有行|还没填|先留空' "$H/.factory/versions.md"; a=$?
b="$(bossrows "$H/assets/examples/versions.md")$(bossrows "$H/.factory/versions.md")"
[ "$a" = 0 ] && [ -z "$b" ]; ok "排版本先跟老板对齐：对齐排在定结论前面，评审表有“老板原话”一栏，示例和本仓库的每行都填了、不是空表或占位 $b" $?
e="$(bossrows /dev/stdin <<<'## 需求评审
| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 | 老板原话 |
|---|---|---|---|---|---|
')"; has "$e" no-rows; ok "只有表头和分隔行的评审表算没填，不放行 $e" $?
# 通用性：skill 里不许出现本机工厂项目的名字。名单从登记的项目目录现取，skill 里不写死
# 泵的队列任务书“需要：”只由 placing.need_lines 一处认：写两行有效需要行不算头部写错（负向核对：HEADER_KEYS 加回“需要”，红）
pq="$(python3 - "$H" <<'PY' 2>&1
import os, sys, tempfile
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
d = tempfile.mkdtemp(); p = os.path.join(d, "brief.md")
open(p, "w").write("角色：作者\n引擎：zcode 自检\n资源：cpu=1 mem=1\n需要：node\n需要：java\n# 任务\n")
print("errors=%d" % len(pump.parse_brief(p)["errors"]))
PY
)"; has "$pq" errors=0; ok "泵·队列任务书写两行“需要：”照派，不当重复头部拒绝 $pq" $?
# 泵试放放不下时，认不出的需要行接在原因后面（负向核对：拿掉 placement_check 里接 need_warn 那两行，红）
pw="$(python3 - "$H" <<'PY' 2>&1
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump, placing
placing.place = lambda *a, **k: {"selected": None, "requirements": {"need_warn": ["第 4 行“需要:java”认不出"]}, "evaluations": [{"name": "fh", "reasons": ["空出核不够"]}]}
ok, why, _ = pump.placement_check("/nonexistent", "j", "zcode", {"role": "作者", "brief": "/dev/null"})
print(ok, why)
PY
)"; has "$pw" '认不出' && has "$pw" '空出核不够'; ok "泵·放不下时叫醒原因里写出认不出的需要行 $pw" $?
# 泵收结果只认这一轮令牌的 out 目录：fac run 每派一次换一个令牌，别的轮留下的 rc=0、YES 不算（负向核对：read_outcome 不按 round 过滤，读到上一轮的 0，红）
pr="$(python3 - "$H" <<'PY' 2>&1
import os, sys, tempfile, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
d = tempfile.mkdtemp(); base = os.path.join(d, "_tmp", "factory", "j")
for name, tok, rc in (("out-enga", "r1-aaaa", "0"), ("out-engb", "r2-bbbb", "3")):
    o = os.path.join(base, name); os.makedirs(o)
    for f, c in (("round", tok + "\n"), ("rc", rc + "\n"), ("stdout.txt", "结论：YES\n")):
        open(os.path.join(o, f), "w").write(c)
now = time.time()
os.utime(os.path.join(base, "out-enga"), (now, now))   # 上一轮的目录改得更晚：按时间挑会挑到它
r = pump.read_outcome(d, "j", 0, "r2-bbbb")
print("got", r.get("rc"), r.get("verdict") or "-", os.path.basename(r.get("out") or "-"))
PY
)"; has "$pr" 'got 3 - out-engb'; ok "泵·收结果只认这一轮令牌的 out 目录：上一轮的 rc=0、YES 留在别的 out 目录（哪怕改得更晚）也不算 $pr" $?
# 泵读结论走 fac 的 round_result（fac result），不自己解析报告：报告第一行写着别的轮的“轮次：”、末尾“结论：YES”，这一轮记判不了；轮次对得上才是 YES
# （负向核对：read_outcome 退回自己解析 stdout.txt，前半读到 YES，红）
pr2="$(python3 - "$H" <<'PY' 2>&1
import os, sys, tempfile, subprocess
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
d = tempfile.mkdtemp(); subprocess.run(["git", "init", "-q", d], check=True)   # fac result 按 git 仓库认项目根
base = os.path.join(d, "_tmp", "factory", "j"); o = os.path.join(base, "out-enga"); os.makedirs(o)
for f, c in (("round", "r1-true\n"), ("rc", "0\n")):
    open(os.path.join(o, f), "w").write(c)
open(os.path.join(base, "round"), "w").write("r1-true\n")
vs = []
for rep in ("轮次：r0-别的轮\n看了全部\n结论：YES\n", "轮次：r1-true\n结论：YES\n", "结论：判不了\n"):
    open(os.path.join(o, "stdout.txt"), "w").write(rep)
    vs.append(pump.read_outcome(d, "j", 0, "r1-true").get("verdict") or "-")
print("got", " ".join(vs))
PY
)"; has "$pr2" 'got 判不了 YES 判不了'; ok "泵·结论走 round_result：报告里写着别的轮的轮次，这一轮记判不了，不记 YES $pr2" $?
# 本仓库自己也带 .factory/：skill 自己的检出不算工厂项目，不然 CI 的目录名 agent-factory 被拿去搜，README 里就有，误红
names="$(python3 - "$H" "$HOME/work" <<'PYN'
import os,sys
own=os.path.realpath(os.path.join(sys.argv[1],".factory"))   # 本仓库自己的检出不算工厂项目，同一台机器上的另一份克隆（里面有 scripts/fac）也不算
for dp,ds,fs in os.walk(sys.argv[2]):
    if dp.count(os.sep)-sys.argv[2].rstrip("/").count(os.sep)>=3: ds[:]=[]   # 只看三层，同 find -maxdepth 3
    for d in ds:
        if d == ".factory": p = os.path.realpath(os.path.join(dp, d)); p != own and not os.path.isfile(os.path.join(dp, "scripts", "fac")) and print(os.path.basename(os.path.dirname(p)))
PYN
cat "$HOME/.config/factory/project-terms" 2>/dev/null)"
hit=""; while read -r t; do [ -n "$t" ] && hit+="$(grep -rnIiF --exclude-dir=.git --exclude-dir=_tmp --exclude-dir=_ref --exclude-dir=queue --exclude-dir=pump --exclude=README.md -- "$t" "$H" | cut -c1-120)"; done <<<"$names"
[ -z "$hit" ]; ok "没有项目专属的名字 $hit" $?
# 验收要不要界面是二选一（任务书 需要：界面验收/无界面，或项目 .factory/config 写 FAC_UI=yes|no）；本仓库自己是纯命令行，写 FAC_UI=no 声明，验收任务书不用每份都写（负向核对：拿掉那一行，红）
selfui="$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; print(placing.ui_need(sys.argv[1],sys.argv[1]+"/_tmp/no-such-brief.md","验收")[0])' "$H" 2>&1)"; [ "$selfui" = False ]; ok "本仓库 .factory/config 写了 FAC_UI=no：纯命令行，任务书没写时自己的验收不要界面" $?
miss=""; for p in $(grep -rohE '(references|scripts|assets)/[a-z/-]+\.(md|sh)' "$H" --include=*.md --exclude-dir=_tmp --exclude-dir=_ref --exclude-dir=queue --exclude-dir=pump | sort -u); do [ -e "$H/$p" ] || miss+="$p "; done
[ -z "$miss" ]; ok "引用的文件都在 $miss" $?
# 文里写的 fac 命令：只认独立的 fac <子命令>（前面是行首、空白、反引号、引号、括号等；scripts/fac append_cost 这类路径前的斜杠、字母数字连字符下划线都不算），再查 scripts/fac 的 case 分支有没有
fac_doc_cmds() { grep -rhoE '(^|[^/[:alnum:]_-])fac [a-z]+' "$1" --include=*.md --exclude-dir=_tmp --exclude-dir=_ref --exclude-dir=queue --exclude-dir=pump | awk '{print $NF}' | sort -u; }
miss=""; for c in $(fac_doc_cmds "$H"); do grep -qE "^([a-z]+\|)*$c(\|[a-z]+)*\)" "$H/scripts/fac" || [ "$c" = selfcheck ] || [ "$c" = help ] || miss+="$c "; done   # help 不走 case 分支（上面直接打印 SKILL.md 的命令一节）
[ -z "$miss" ]; ok "文里写的 fac 命令都存在 $miss" $?
tdoc="$(mktemp -d)"; printf '%s\n' '跑 `fac nosuchcmd` 要抓出来' '看 scripts/fac append_cost 和 ./fac append_cost 不算' '独立行首 fac nosuchtwo' '正常写 `fac fulltest`、"(fac status)"' > "$tdoc/t.md"
tgot="$(fac_doc_cmds "$tdoc" | tr '\n' ' ')"; tmiss=""; for c in $(fac_doc_cmds "$tdoc"); do grep -qE "^([a-z]+\|)*$c(\|[a-z]+)*\)" "$H/scripts/fac" || [ "$c" = selfcheck ] || [ "$c" = help ] || tmiss+="$c "; done
rm -rf "$tdoc"
[ "$tgot" = "fulltest nosuchcmd nosuchtwo status " ] && [ "$tmiss" = "nosuchcmd nosuchtwo " ]; ok "fac 命令检查正反校验：路径里 scripts/fac 函数名不算，独立写的 fac nosuchcmd / nosuchtwo 照抓（命中：${tgot}；不存在：${tmiss}）" $?
# 文里写的 fac ui <子命令>（新37）：二级子命令也在 scripts/ui/ 下有同名入口（.py 或 .mjs），measure.js 这种别的后缀不算；含 .factory/plan/ 与 .factory/versions.md
fac_ui_doc_cmds() { grep -rhoE '(^|[^/[:alnum:]_-])fac ui [A-Za-z0-9_-]+' "$1" --include=*.md --exclude-dir=_tmp --exclude-dir=_ref --exclude-dir=queue --exclude-dir=pump | awk '{print $NF}' | sort -u; }
miss=""; for c in $(fac_ui_doc_cmds "$H"); do [ -f "$H/scripts/ui/$c.py" ] || [ -f "$H/scripts/ui/$c.mjs" ] || miss+="$c "; done
[ -z "$miss" ]; ok "文里写的 fac ui 二级子命令都在 scripts/ui/<子命令>.py 或 .mjs $miss" $?
tu="$(mktemp -d)"; printf '%s\n' '正常写 `fac ui shots` 和 `fac ui gate`' '插回的 `fac ui measure` 要抓出来' '没有的 `fac ui nosuchui` 也抓' '看 scripts/fac ui bogus 和 ./fac ui bogus 不算' '占位写 `fac ui <子命令>` 不算' > "$tu/t.md"
tugot="$(fac_ui_doc_cmds "$tu" | tr '\n' ' ')"; tumiss=""; for c in $(fac_ui_doc_cmds "$tu"); do [ -f "$H/scripts/ui/$c.py" ] || [ -f "$H/scripts/ui/$c.mjs" ] || tumiss+="$c "; done
rm -rf "$tu"
[ "$tugot" = "gate measure nosuchui shots " ] && [ "$tumiss" = "measure nosuchui " ]; ok "fac ui 二级子命令检查正反校验：shots/gate 有入口；插回 fac ui measure 和虚构 nosuchui 照抓（命中：${tugot}；不存在：${tumiss}）" $?
# 自检开头先把外面带进来的 FAC_ 变量全清掉：派工环境里有 FAC_NO_VERIFIER 这类绕闸的，留着会误红（负向核对：拿掉那行 unset，这条红）
sed -n '1,8p' "$H/scripts/selfcheck.sh" | grep -q '^unset \${!FAC_@}'; ok "自检开头把 FAC_ 开头的变量全清掉，外面带来的绕闸变量不让自检误红" $?

# 借用别家平台机器的接法不进公开仓库，只放本机插件：仓库里（不含 _tmp、_ref、.git，和 .factory 下被忽略的运行日志 pump、queue）出现这些词就红。词拆开拼，守卫自己不能带着它们
dw=devin; leak="$(grep -rnIiE --exclude-dir=_tmp --exclude-dir=_ref --exclude-dir=.git --exclude-dir=pump --exclude-dir=queue -- "${dw}-box|${dw}-agent|cloud""-slots|${dw} ssh|${dw} --cloud|云端""位" "$H" | cut -c1-120)"
[ -z "$leak" ]; ok "仓库里没有借用别家平台机器的专属接法（类型名、旧登记文件、命令、说法都不出现）$leak" $?
readme_bad=""; readme_n=0
for f in "$H"/README*.md; do [ -f "$f" ] || continue
  readme_n=$((readme_n + 1))
  if grep -hoE '(src="|\]\()https?://[^")]*' "$f" | LC_ALL=C grep -q '[^ -~]'; then readme_bad="${readme_bad}${f##*/}:image-url "; fi
  if ! head -30 "$f" | grep -q '^npx '; then readme_bad="${readme_bad}${f##*/}:install-command "; fi
done
[ "$readme_n" -ge 1 ] && [ -z "$readme_bad" ]; ok "README 图片地址没夹中文，安装命令在最前面（扫描 ${readme_n} 份 README*.md）$readme_bad" $?

# 标准 skill 结构：正文 SKILL.md，脚本进 scripts/，流程进 references/，模板和图片进 assets/
# 根目录白名单 + _ref 不能进 Git：$1 仓库根；白名单外的杂文件或 _ref 被 git 跟踪都算红（打印原因、退出 1）
root_ok() {
  local h="$1" p miss="" tracked=""
  for p in "$h"/*; do case "${p##*/}" in SKILL.md|README*.md|AGENTS.md|CHANGELOG.md|NOTICE.md|LICENSE|CONTRIBUTING.md|SECURITY.md|CODE_OF_CONDUCT.md|CITATION.cff|package.json|fac|scripts|references|assets|agents|site|_tmp|_ref|.factory) ;; *) [ -L "$p" ] || miss+="${p##*/} ";; esac; done
  if [ -e "$h/.git" ]; then tracked="$(git -C "$h" ls-files -- _ref 2>/dev/null)" || tracked="git 查询失败"; fi
  if [ -n "$miss" ] || [ -n "$tracked" ]; then printf '%s%s' "$miss" "${tracked:+_ref 被 Git 跟踪：$tracked }"; return 1; fi
  return 0
}
root_msg="$(root_ok "$H" 2>&1)"; root_rc=$?
[ "$root_rc" = 0 ]; ok "根目录没有乱放的东西 $root_msg" $?

# 临时仓正反核对：未跟踪 _ref（含不跨平台样例 .sh 与 must-walk.json）时根目录白名单、orphans/portability/boundary/repo-check 全放行；
# 根目录多出白名单外杂文件，或把 _ref 里文件 git add 进索引时，对应校验必红；非 git 回退遍历也不扫 _ref
ref_case() {
  local d bd r_setup r_root r_orph r_port r_bnd r_repo r_stray r_track r_repo_track r_nf r=1
  d="$(mktemp -d)"; bd="$(mktemp -d)"; mkdir -p "$bd/scripts"
  cp "$H/scripts/boundary.py" "$bd/scripts/boundary.py"; printf '# 上限：0\n' > "$bd/scripts/boundary.allow"
  python3 - "$d" <<'PYREF'
import os, subprocess, sys
d = sys.argv[1]
def w(rel, s):
    p = os.path.join(d, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as fh:
        fh.write(s)
w("README.md", "# 临时仓\n\n" + "这是临时目录白名单核对用的说明。" * 20 + "\n")
w("_ref/sample.sh", "#!/usr/bin/env bash\n" + "map" + "file -t lines < f\n" + "TOKEN=gh" + "p_" + "A" * 36 + "\n")
w("_ref/fulltest/must-walk.json", '{"items": []}\n')
subprocess.run(["git", "-C", d, "init", "-q"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run(["git", "-C", d, "add", "README.md"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PYREF
  r_setup=$?
  root_ok "$d" >/dev/null 2>&1; r_root=$?
  python3 "$H/scripts/orphans.py" "$d" >/dev/null 2>&1; r_orph=$?
  python3 "$H/scripts/portability.py" "$d" --only _ref/sample.sh >/dev/null 2>&1; r_port=$?
  python3 "$bd/scripts/boundary.py" "$d" >/dev/null 2>&1; r_bnd=$?
  python3 "$H/scripts/repo-check.py" "$d" >/dev/null 2>&1; r_repo=$?
  : > "$d/stray.txt"
  root_ok "$d" >/dev/null 2>&1; r_stray=$?
  rm -f "$d/stray.txt"
  git -C "$d" add _ref/sample.sh _ref/fulltest/must-walk.json >/dev/null 2>&1
  root_ok "$d" >/dev/null 2>&1; r_track=$?
  python3 "$H/scripts/repo-check.py" "$d" >/dev/null 2>&1; r_repo_track=$?
  rm -rf "$d/.git"
  root_ok "$d" >/dev/null 2>&1; r_root_nf=$?
  : > "$d/stray2.txt"
  root_ok "$d" >/dev/null 2>&1; r_stray_nf=$?
  rm -f "$d/stray2.txt"
  python3 "$H/scripts/repo-check.py" "$d" --json >/dev/null 2>&1; r_nf=$?
  rm -rf "$d" "$bd"
  if [ "$r_setup" = 0 ] && [ "$r_root" = 0 ] && [ "$r_orph" = 0 ] && [ "$r_port" = 0 ] && [ "$r_bnd" = 0 ] && [ "$r_repo" = 0 ] && [ "$r_stray" != 0 ] && [ "$r_track" != 0 ] && [ "$r_repo_track" != 0 ] && [ "$r_nf" = 0 ] && [ "$r_root_nf" = 0 ] && [ "$r_stray_nf" != 0 ]; then r=0; fi
  [ "$r" = 0 ] || echo "临时仓 _ref 核对：setup=$r_setup root=$r_root orphans=$r_orph portability=$r_port boundary=$r_bnd repo=$r_repo stray=$r_stray tracked=$r_track repo_tracked=$r_repo_track fallback=$r_nf"
  ok "临时仓 _ref 正反核对：未跟踪 _ref（含不跨平台样例 .sh 与 must-walk.json）时根目录白名单、orphans/portability/boundary/repo-check 全放行；根目录杂文件或 _ref 入索引时对应校验必红，非 git 回退也不扫 _ref" $r
}
ref_case

grep -q '"darwin"' "$H/package.json" && grep -q darwin "$H/scripts/install.mjs"; ok "安装配置和说明里支持的系统一致" $?
python3 - "$H/scripts/selfcheck.sh" <<'PY'
import sys
needle = 'p' + 'kill'
lines = [(i, x.rstrip()) for i, x in enumerate(open(sys.argv[1], encoding='utf-8'), 1) if needle in x]
for i, x in lines:
    print('{}:{}'.format(i, x))
sys.exit(1 if lines else 0)
PY
ok "自检只按记下的进程号收尾" $?
grep -q 'poll or 60' "$H/scripts/pump.py" && grep -q 'min(poll, 60)' "$H/scripts/pump.py"; ok "泵兜底节拍是六十秒" $?
! grep -qE 'place_fails|^[[:space:]]*have[[:space:]]*=|st\["dispatched"\]' "$H/scripts/pump.py"; ok "泵里没有死代码字段" $?

# 自检分份（fac selfcheck --part i/n，scripts/selfcheck/partition.py）：按分片表的估计秒数把各节匀成 n 份，同样的表、同样的 n 永远分得一样；
# n 份合起来每一节正好一次（份数正好 n，节的清单和整份 --list 一样），用例总数就是各份的和、和不分一样。n=1 到 6 各算一遍
scp="$H/scripts/selfcheck/partition.py"; tbl="$(sc_shards)"; want="$(printf '%s\n' "$tbl" | cut -f1 | sort | tr '\n' ' ')"; pa=""; k=0; alln="$(printf '%s\n' "$tbl" | grep -c .)"
for nn in 1 2 3 4 5 6; do k=$((k + 1))
  p1="$(printf '%s\n' "$tbl" | python3 "$scp" --dir "$H/scripts/selfcheck" --all $nn 2>&1)" || pa="$pa n=${nn}核对没过"
  p2="$(printf '%s\n' "$tbl" | python3 "$scp" --dir "$H/scripts/selfcheck" --all $nn 2>&1)"
  [ "$p1" = "$p2" ] || pa="$pa n=${nn}两遍分得不一样"
  [ "$(printf '%s\n' "$p1" | cut -f1 | sort -u | wc -l | tr -d ' ')" = "$nn" ] || pa="$pa n=${nn}份数不对"
  got="$(printf '%s\n' "$p1" | cut -f2- | tr -s ' \n' '\n' | sort | tr '\n' ' ')"; [ "$got" = "$want" ] || pa="$pa n=${nn}有节漏了或重了"
done
# 接进 fac selfcheck 的：--part 2/3 --list 列的就是分法里那一份，--list 列的是整份
l1="$(bash "$H/scripts/selfcheck.sh" --part 2/3 --list 2>&1 | awk 'NR>2{print $1}' | sort | tr '\n' ' ')"; l2="$(printf '%s\n' "$tbl" | python3 "$scp" --dir "$H/scripts/selfcheck" --part 2/3 2>&1 | sort | tr '\n' ' ')"
l3="$(bash "$H/scripts/selfcheck.sh" --list 2>&1 | awk 'NR>1{print $1}' | sort | tr '\n' ' ')"
[ "$l1" = "$l2" ] || pa="$pa selfcheck的份和分法不一样($l1|$l2)"; [ "$l3" = "$want" ] || pa="$pa --list和分片表不一样"
[ -z "$pa" ]; ok "自检分份 --part i/n：n=1 到 6 每份合起来每节正好一次、份数正好 n，同样的表两遍分得一样；fac selfcheck --part 列的就是分法里那一份 $pa" $?
# 负向：分片表漏了一节（表里少一行，或者目录里有、表里没有）、一节报了两遍结果：核对不过（退出 2，说出是哪一节），自检开头就停、一节不跑
# （负向核对：拿掉 scripts/selfcheck.sh 开头那一行 --check，目录里多出一节照样跑，这条红）
d="$(mktemp -d)"; cp "$H"/scripts/selfcheck/*.sh "$d/"; printf 'echo "== 新加的节"\n' > "$d/zz-new.sh"
o1="$(printf '%s\n' "$tbl" | grep -v 'gates2c.sh' | python3 "$scp" --dir "$H/scripts/selfcheck" --check 2>&1)"; r1=$?
o2="$(printf '%s\n' "$tbl" | python3 "$scp" --dir "$d" --check 2>&1)"; r2=$?
o3="$(printf '%s\n' "$tbl" | awk -F'\t' 'BEGIN{OFS="\t"} $1==18{$2="queue.sh"} {print}' | python3 "$scp" --dir "$H/scripts/selfcheck" --check 2>&1)"; r3=$?
r4="$(grep -c -- '--dir "$H/scripts/selfcheck" --check' "$H/scripts/selfcheck.sh")"; rm -rf "$d"
[ "$r1" = 2 ] && has "$o1" 'gates2c.sh 在目录里，分片表没有它' && [ "$r2" = 2 ] && has "$o2" 'zz-new.sh 在目录里，分片表没有它' && [ "$r3" = 2 ] && has "$o3" 'queue.sh 在第 16 行和第 18 行都报结果' && [ "$r4" -ge 1 ]; ok "分片表漏了一节、一节报了两遍结果：核对不过（退出 2，说出是哪一节），自检开头就停（${r1}${r2}${r3}）$o1|$o2|$o3" $?

# 边界闸：新写的代码绕开三个函数就红，老的逐条列在 scripts/boundary.allow
# （负向核对：往副本里插 rm -rf "$wt/_tmp/evidence"、$(( $(cat 文件) ))、原样打 ESC 各一条都红；名单一条只放行一处）
bout="$(python3 "$H/scripts/boundary.py" "$H" 2>&1)"; rc=$?
[ $rc = 0 ]; ok "边界闸棘轮：删和拷回走 guard、从文件读数走 read_uint、给人看的文字走 safe_text，绕开的新代码红，老的例外逐条列 scripts/boundary.allow $bout" $?
python3 "$H/scripts/boundary.py" --selftest "$H" 2>&1; r=$?; ok "边界闸负向核对：临时副本里插一条绕开边界闸的写法（rmtree、算术里用 \$(cat)、原样 ESC）就红，报错里写明怎么改；原样不插是绿的；名单一条只放行一处（照抄名单里的行照样红）" $r

# 三个入口的行为：删/拷回取真路径（_tmp、out 目录、工作树三处是软链接指到外面都不碰，在用的、没有 /proc 看不清的留着）；
# 从文件读数只收非负整数（x[$(touch 标记)] 当没有，标记不出现）；给人看的文字去掉控制字符、换行保留
# （负向核对：guard_path 不核真路径 → 三处外面文件少/被删，红；read_uint 用 shell 展开或 float → 标记出现，红；safe_text 不删 ESC → 红）
python3 - "$H" <<'PYB'
import os, sys, tempfile, subprocess, shutil
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import placing, pump

def noesc(s):
    return "\x1b" not in s and all((ord(c) >= 32 or c == "\n") for c in s)

# 文字：ESC 序列、退格、CR 去掉，换行保留
t = placing.safe_text("第一行\x1b[31m红\x1b[0m\x1b[2J\b\r\n第二行\t完")
assert "第一行红" in t and "第二行 完" in t and t.count("\n") == 1 and noesc(t), repr(t)
assert noesc(pump.compact("坏\x1b[31m报告\x1b[0m"))
assert noesc(pump.Wake("验收 NO：坏\x1b[31m报告", "看看\x1b[2J").reason)

d = tempfile.mkdtemp(prefix="edgegate-")
try:
    root = os.path.join(d, "proj"); out = os.path.join(d, "outside")
    os.makedirs(os.path.join(root, "_tmp", "factory", "j", "out-e", "sub")); os.makedirs(out)
    open(os.path.join(out, "KEEP"), "w").write("K")
    # A2 读数：x[$(touch 标记)] 当没有，不执行
    mark = os.path.join(d, "MARK")
    bad = os.path.join(d, "n"); open(bad, "w").write("x[$(touch %s)] 原因\n" % mark)
    assert placing.read_uint(bad) is None and placing.read_uint(bad, col=2) is None and not os.path.exists(mark), "read_uint 不该执行文件里的字"
    good = os.path.join(d, "g"); open(good, "w").write("42 原因\n")
    assert placing.read_uint(good) == 42 and placing.read_uint(good, col=2) is None
    # A1 三处软链接指到外面：guard 不碰外面
    realtmp = os.path.join(d, "realtmp"); os.rename(os.path.join(root, "_tmp"), realtmp)
    os.symlink(realtmp, os.path.join(root, "_tmp"))
    assert not placing.guard_path(root, os.path.join(root, "_tmp", "factory", "j", "out-e", "sub"), "delete")[0]
    os.unlink(os.path.join(root, "_tmp")); os.makedirs(os.path.join(root, "_tmp", "factory", "j"))
    os.symlink(out, os.path.join(root, "_tmp", "factory", "j", "out-e"))
    assert not placing.guard_path(root, os.path.join(root, "_tmp", "factory", "j", "out-e"), "delete")[0]
    assert not placing.guard_write(root, os.path.join(root, "_tmp", "factory", "j", "out-e", "new"))[0]
    realwt = os.path.join(d, "realwt"); os.makedirs(realwt); open(os.path.join(realwt, "KEEP"), "w").write("K")
    os.symlink(realwt, os.path.join(root, "_tmp", "wt-j"))
    assert not placing.guard_path(root, os.path.join(root, "_tmp", "wt-j"), "delete")[0]
    # 正常目录能删
    okd = os.path.join(root, "_tmp", "factory", "j", "ok"); os.makedirs(okd); open(os.path.join(okd, "x"), "w").write("x")
    assert placing.guard_remove(root, okd)[0] and not os.path.exists(okd)
    # A3 在用的目录不删；没有 /proc 又没 lsof（看不清）也不删
    busy = os.path.join(root, "_tmp", "factory", "j", "busy"); os.makedirs(busy)
    p = subprocess.Popen(["sleep", "30"], cwd=busy)
    try:
        r = placing.guard_path(root, busy, "delete")
        assert not r[0] and ("在用" in r[2] or "看不清" in r[2]), r
    finally:
        p.terminate(); p.wait()
    old = placing._proc_cwds; placing._proc_cwds = lambda: None
    try:
        r = placing.guard_path(root, busy, "delete")
        assert not r[0] and "看不清" in r[2], r
    finally:
        placing._proc_cwds = old
    assert os.path.exists(os.path.join(out, "KEEP")) and os.path.exists(os.path.join(realwt, "KEEP"))
finally:
    shutil.rmtree(d, ignore_errors=True)
print("gate-ok")
PYB
r=$?; ok "边界闸三个入口：文字去控制字符保留换行；从文件读数只收非负整数、x[\$(touch 标记)] 不执行；删/拷回取真路径，_tmp/out/工作树软链接指外面不碰，在用和没有 /proc 看不清的留着" $r

# 调度室目录写不进去（只读、满了、alive 是目录）：write_alive() 不再抛 PermissionError 留 Traceback，改成一句人话（哪个目录、怎么改）、退出码非 0
# （负向核对：write_alive 不包 OSError 或照旧抛出去 → Traceback 出来、退出码还是 0，红）
walive="$(python3 - "$H" <<'PYW'
import os, subprocess, sys, tempfile
d = tempfile.mkdtemp(prefix="walive-"); home = os.path.join(d, "home"); cfg = os.path.join(d, "cfg")
os.makedirs(os.path.join(cfg, "dispatch", "alive")); os.makedirs(home)
env = dict(os.environ, HOME=home, FAC_HOME=cfg, XDG_CONFIG_HOME=cfg)
p = subprocess.run([sys.executable, os.path.join(sys.argv[1], "scripts", "dispatch.py"), "run"], env=env,
                   capture_output=True, text=True, timeout=10)
out = (p.stdout or "") + (p.stderr or "")
bad = []
if p.returncode == 0: bad.append("退出码是 0")
if "Traceback" in out: bad.append("有 Traceback")
if os.path.join(cfg, "dispatch") not in out: bad.append("没说哪个目录")
if "chmod" not in out and "FAC_HOME" not in out: bad.append("没说怎么改")
print("walive-ok" if not bad else "walive-bad：" + "、".join(bad) + "；输出=" + out[:200])
PYW
)"; [ "$walive" = walive-ok ]; ok "调度室目录写不进去：一句人话说清哪个目录写不了、怎么改，退出码非 0，不留 Traceback $walive" $?

# 开源社区信任模板：Issue 表单、PR 模板和根目录社区文件都要存在、非空、结构合法
community_bad=""
for p in .github/ISSUE_TEMPLATE/bug_report.yml .github/ISSUE_TEMPLATE/feature_request.yml .github/ISSUE_TEMPLATE/install_help.yml .github/ISSUE_TEMPLATE/config.yml .github/PULL_REQUEST_TEMPLATE.md CONTRIBUTING.md SECURITY.md CODE_OF_CONDUCT.md CITATION.cff; do
  [ -s "$H/$p" ] || community_bad="${community_bad}${p} 缺或空；"
done
for p in bug_report feature_request install_help; do
  f="$H/.github/ISSUE_TEMPLATE/${p}.yml"
  [ -s "$f" ] || continue
  if ! grep -q '^name:' "$f" || ! grep -q '^body:' "$f"; then community_bad="${community_bad}${p}.yml 缺 name 或 body；"; fi
done
if [ -s "$H/.github/ISSUE_TEMPLATE/config.yml" ] && ! grep -q '^contact_links:' "$H/.github/ISSUE_TEMPLATE/config.yml"; then community_bad="${community_bad}config.yml 缺 contact_links；"; fi
if [ -s "$H/CITATION.cff" ] && ! grep -q '^cff-version:' "$H/CITATION.cff"; then community_bad="${community_bad}CITATION.cff 缺 cff-version；"; fi
[ -z "$community_bad" ]; ok "开源社区信任模板齐全、非空、结构合法（Issue 表单含 name/body，config 含 contact_links，CITATION 含 cff-version）$community_bad" $?

# npm Trusted Publishing 工作流：静态安全/OIDC 核验（release published、无 push、OIDC 权限、Node 22、固定 npm@11.5.1 且保留 >=11.5.1 强校验、查重写 GITHUB_OUTPUT 并门控 pack/publish、--provenance/--access public、beta 路由、无 NPM_TOKEN、run 中无表达式注入）；复用 scripts/ci_kit.py 的标准库兜底解析，python3 -S 模拟无 PyYAML
# 输出先落临时文件再读回来，不把 here-doc 包在 $( ... ) 里：macOS 自带的 bash 3.2 解析命令替换里的 here-doc 会把正文中的 ${ 当成没闭合的参数展开，报 unexpected EOF
# 文字这节在夹具以前跑，没有 $T，临时目录自己建
npmwf_td="$(mktemp -d)"; npmwf_of="$npmwf_td/out"
python3 -S - "$H" > "$npmwf_of" 2>&1 <<'PY'
import re, sys

def run_blocks(raw):
    lines = raw.splitlines(); out = []; i = 0
    def ind(line): return len(line) - len(line.lstrip(" "))
    while i < len(lines):
        if not re.match(r"^\s*run:\s*[|>][+-]?\s*$", lines[i]):
            i += 1; continue
        base = ind(lines[i]); i += 1; buf = []
        while i < len(lines):
            line = lines[i]
            if line.strip() and ind(line) <= base: break
            buf.append(line); i += 1
        while buf and not buf[-1].strip(): buf.pop()
        mi = min((ind(x) for x in buf if x.strip()), default=base + 1)
        vals = [x[mi:] if x.strip() else "" for x in buf]
        out.append("\n".join(vals) + ("\n" if vals else ""))
    return out

def is_false(v):
    return v is False or str(v).lower() == "false"

def validate(raw):
    errs = []
    try: doc = ci_kit._load_workflow_doc(raw, "npm-publish.yml")
    except Exception as e: return ["parse: %s" % e]
    if not isinstance(doc, dict): return ["top not map"]
    onv = doc.get("on")
    if not isinstance(onv, dict): errs.append("on not map")
    else:
        if "push" in onv: errs.append("has push trigger")
        rel = onv.get("release")
        if not (isinstance(rel, dict) and "published" in (rel.get("types") or [])): errs.append("release published missing")
        wd = onv.get("workflow_dispatch")
        if not isinstance(wd, dict): errs.append("no workflow_dispatch")
        else:
            ref = ((wd.get("inputs") or {}).get("ref") or {})
            if not is_false(ref.get("required")): errs.append("ref not optional")
            if ref.get("type") != "string": errs.append("ref type not string")
            if "Tag ref to publish" not in str(ref.get("description", "")): errs.append("ref description missing")
    if doc.get("name") != "Publish npm Package (OIDC)": errs.append("name mismatch")
    conc = doc.get("concurrency") or {}
    if not is_false(conc.get("cancel-in-progress")): errs.append("cancel-in-progress not false")
    if "npm-publish-" not in str(conc.get("group", "")): errs.append("concurrency group missing")
    perms = doc.get("permissions") or {}
    if perms.get("contents") != "read": errs.append("contents perm")
    if perms.get("id-token") != "write": errs.append("id-token perm")
    job = ((doc.get("jobs") or {}).get("publish") or {})
    if not job: errs.append("no publish job"); return errs
    if job.get("runs-on") != "ubuntu-latest": errs.append("runs-on")
    steps = job.get("steps") or []
    blocks = run_blocks(raw)
    want_blocks = [s for s in steps if isinstance(s, dict) and str(s.get("run", "")) in ("|", "|-", "|+", ">", ">-", ">+")]
    if len(blocks) != len(want_blocks): errs.append("run block parse mismatch")
    else:
        for s, b in zip(want_blocks, blocks): s["run"] = b
    byname = {}
    for s in steps:
        if isinstance(s, dict): byname[str(s.get("name"))] = s
    checkout = [s for s in steps if isinstance(s, dict) and str(s.get("uses", "")).startswith("actions/checkout@")]
    checkout_ref = "$" + "{{ github.event.release.tag_name || inputs.ref || github.ref }}"
    if not checkout or checkout_ref not in str((checkout[0].get("with") or {}).get("ref", "")):
        errs.append("checkout ref")
    setup = [s for s in steps if isinstance(s, dict) and str(s.get("uses", "")).startswith("actions/setup-node@")]
    if not setup: errs.append("no setup-node")
    else:
        w = setup[0].get("with") or {}
        if str(w.get("node-version")) != "22": errs.append("node version")
        if w.get("registry-url") != "https://registry.npmjs.org": errs.append("registry url")
    uprun = str((byname.get("Upgrade and verify npm") or {}).get("run", ""))
    if "npm@latest" in raw: errs.append("floating npm@latest")
    if not re.search(r"npm\s+install\s+-g\s+npm@11\.5\.1(?:\s|$)", uprun): errs.append("fixed npm@11.5.1 install missing")
    if "npm_ver" not in uprun or "exit 1" not in uprun or "npm >= 11.5.1 is required" not in uprun:
        errs.append("npm >=11.5.1 strong check missing")
    valrun = str((byname.get("Validate version and derive dist-tag") or {}).get("run", ""))
    for needle, err in (("@destinydw/agent-factory", "package name pin missing"), ("DIST_TAG", "dist tag missing"), ('DIST_TAG="beta"', "beta assignment missing"), ('DIST_TAG="latest"', "latest assignment missing"), ('dist_tag=${DIST_TAG}', "dist-tag output missing")):
        if needle not in valrun: errs.append(err)
    chk = byname.get("Check if version already published") or {}
    chkrun = str(chk.get("run", ""))
    if chk.get("id") != "check_published": errs.append("check_published id missing")
    for value in ("true", "false"):
        if not re.search(r"published=%s[^\n]*GITHUB_OUTPUT|GITHUB_OUTPUT[^\n]*published=%s" % (value, value), chkrun):
            errs.append("published=%s GITHUB_OUTPUT missing" % value)
    gate = "steps.check_published.outputs.published != 'true'"
    for name in ("Pack dry run", "Publish"):
        step = byname.get(name) or {}
        if step.get("if") != gate: errs.append(name + " if gate missing")
    packrun = str((byname.get("Pack dry run") or {}).get("run", ""))
    pubrun = str((byname.get("Publish") or {}).get("run", ""))
    if "npm pack --dry-run" not in packrun: errs.append("pack dry-run missing")
    if "npm publish" not in pubrun: errs.append("publish missing")
    if "--provenance" not in pubrun: errs.append("provenance missing")
    if "--access public" not in pubrun: errs.append("access public exact missing")
    if "--tag \"$DIST_TAG\"" not in pubrun: errs.append("dist-tag publish argument missing")
    if "NPM_TOKEN" in raw: errs.append("NPM_TOKEN present")
    for s in steps:
        if isinstance(s, dict) and ("$" + "{{ github.event.") in str(s.get("run", "")):
            errs.append("expr injection in run"); break
    return errs

root = sys.argv[1]
sys.path.insert(0, root + "/scripts")
import ci_kit
path = root + "/.github/workflows/npm-publish.yml"
try: raw = open(path, encoding="utf-8").read()
except OSError as e:
    print("missing: %s" % e); sys.exit(1)
errs = validate(raw)
neg = []
def expect_bad(label, old, new, needle):
    if old not in raw:
        neg.append(label + " mutation source missing"); return
    bad = validate(raw.replace(old, new, 1))
    if not any(needle in x for x in bad): neg.append(label + " not caught")
expect_bad("pack gate", "        if: steps.check_published.outputs.published != 'true'\n        run: npm pack --dry-run", "        run: npm pack --dry-run", "Pack dry run if gate missing")
expect_bad("publish gate", "        if: steps.check_published.outputs.published != 'true'\n        env:\n          DIST_TAG", "        env:\n          DIST_TAG", "Publish if gate missing")
expect_bad("output true", '            echo "published=true" >> "$GITHUB_OUTPUT"\n', "", "published=true GITHUB_OUTPUT missing")
expect_bad("output false", '            echo "published=false" >> "$GITHUB_OUTPUT"\n', "", "published=false GITHUB_OUTPUT missing")
expect_bad("floating npm", "npm install -g npm@11.5.1", "npm install -g npm@latest", "floating npm@latest")
expect_bad("check id", "        id: check_published\n", "", "check_published id missing")
if neg: errs.append("negative checks failed: " + ", ".join(neg))
if errs:
    print("; ".join(errs)); sys.exit(1)
print("OK ci_kit fallback/no-PyYAML, negative 6/6")
PY
npmwf_rc=$?
npmwf_out="$(cat "$npmwf_of")"; rm -rf "$npmwf_td"
[ "$npmwf_rc" = 0 ]; ok "npm-publish.yml 静态安全/OIDC 核验（release published、无 push、OIDC 权限、Node 22、固定 npm@11.5.1 且保留 >=11.5.1 强校验、查重写 GITHUB_OUTPUT 并门控 pack/publish、--provenance/--access public、beta 路由、无 NPM_TOKEN、run 中无表达式注入；python3 -S 无 PyYAML 解析，正反向样例）$npmwf_out" $?
