echo "== 安装和更新"
V="$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$H/SKILL.md" | head -1)"
[ -n "$V" ] && grep -qF "\"version\": \"$V\"" "$H/package.json" && grep -q "^## $V\( \|\$\)" "$H/CHANGELOG.md"; ok "三处版本号一致（${V}）" $?
U="$T/up"; mkdir -p "$U"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp --exclude=assets .) | tar -x -C "$U"; cd "$U"; git init -q; unset FAC_CHANNEL FAC_AUTO_UPDATE FAC_UPDATE_CHECK FAC_DEV
# 从软链接叫 update.sh 和 scripts/release，认的是真文件所在的目录（去掉 readlink -f 那一版认错了：读错 SKILL.md、在错的目录读版本）。软链接旁边放一份假版本号，认错就露馅
SL="$T/slink"; mkdir -p "$SL/real/scripts" "$SL/via/bin"; cp "$H/SKILL.md" "$SL/real/"; cp "$H/scripts/update.sh" "$H/scripts/release" "$SL/real/scripts/"; (cd "$SL/real" && git init -q)
printf '> 假的 ·\n' > "$SL/via/SKILL.md"; ln -s "$SL/real/scripts/update.sh" "$SL/via/bin/factory-update"; ln -s ../real/scripts/release "$SL/via/release"; ln -s ../release "$SL/via/bin/factory-release"; ln -s real "$SL/linkreal"
a="$(bash "$SL/via/bin/factory-update" version | sed 's/（.*//')"; b="$(bash "$SL/linkreal/scripts/update.sh" version | sed 's/（.*//')"; bash "$SL/via/bin/factory-release" > "$T/o" 2>&1; c=$?
[ "$a" = "$V" ] && [ "$b" = "$V" ] && [ $c -ne 0 ] && has "$(cat "$T/o")" 要在 beta 分支上发; ok "从软链接（绝对的、相对的、套两层的、目录是软链接的）叫 update.sh 和 scripts/release，读的是真目录里的版本" $?
rel() { sed "s/^> [0-9][^ ]* ·/> $1 ·/" SKILL.md > SKILL.md.tmp && mv SKILL.md.tmp SKILL.md; printf '# x\n\n## %s\n新的%s\n' "$1" "$1" > CHANGELOG.md; git add -A; git commit -qm "$1"; git tag "v$1"; }
rel 0.9.0; rel 0.10.0-beta.2; export CLAUDE_CONFIG_DIR="$T/cc" FACTORY_REPO="file://$U"; D="$CLAUDE_CONFIG_DIR/skills/factory"; ni() { node "$H/scripts/install.mjs" "$@"; }
CDX="$HOME/.agents/skills/factory"
mkdir -p "$T/other/.agents/skills/factory/scripts"
echo 'touch "$HOME/ran"' > "$T/other/.agents/skills/factory/scripts/update.sh"
! HOME="$T/other" ni --codex > "$T/o" 2>&1 && [ ! -e "$T/other/ran" ]; ok "不运行同名目录里的陌生更新脚本" $?
mkdir -p "$T/legacy/.agents/skills/factory/scripts" "$T/legacy/.agents/skills/factory/.git"
printf '{"name":"agent-factory"}\n' > "$T/legacy/.agents/skills/factory/package.json"
printf '#!/bin/sh\necho LEGACY_UPDATE_OK\n' > "$T/legacy/.agents/skills/factory/scripts/update.sh"
HOME="$T/legacy" ni --codex > "$T/o" 2>&1 && has "$(cat "$T/o")" LEGACY_UPDATE_OK && [ ! -e "$T/legacy/.claude" ]; ok "install.mjs 仍认可旧目录 package.json name=agent-factory 并交给更新脚本" $?
ni --codex > "$T/o" 2>&1 && grep -Fq '$factory' "$T/o" && [ -x "$CDX/fac" ] && grep -Fq '$factory' "$CDX/agents/openai.yaml" && [ ! -e "$CLAUDE_CONFIG_DIR" ]; ok "只装 Codex，不写 Claude 目录" $?
ni > "$T/o" 2>&1 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "npx 装的是正式版，不是测试版" $?
bash "$D/fac" update > "$T/o" 2>&1 && has "$(cat "$T/o")" 已经是最新; ok "没有新正式版就不动" $?
mkdir -p "$HOME/.config/factory/running"; rel 0.10.0; rm -f "$HOME/.config/factory/latest-"*; bash "$D/scripts/update.sh" notice | grep -q '新版 0.10.0' && bash "$D/scripts/update.sh" notice | grep -q '新版 0.10.0'; ok "自动发现新版" $?
ls "$HOME/.config/factory/running/"* >/dev/null 2>&1; a=$?; echo > "$HOME/.config/factory/running/999999999"; bash -c 'exec -a "fac run x" sleep 30' & fp=$!; sleep 1; : > "$HOME/.config/factory/running/$fp"; bash "$D/fac" update > "$T/o" 2>&1; [ $? -ne 0 ] && [ $a -ne 0 ] && has "$(cat "$T/o")" 还有工人在跑 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "有活在跑不换版本，干完了不留登记" $?; kill $fp; wait 2>/dev/null
CLAUDE_CONFIG_DIR="$T/no-cc" ni --codex > "$T/o" 2>&1 && [ "$(bash "$CDX/fac" version | sed 's/（.*//')" = 0.10.0 ] && [ ! -e "$T/no-cc" ]; ok "Codex 重装能更新，不装 Claude 快捷命令" $?
mv "$CDX" "$T/linked"; ln -s "$T/linked" "$CDX"
! ni --codex > "$T/o" 2>&1 && grep -q 软链接 "$T/o" && [ -L "$CDX" ]; ok "安装器不切换软链接指向的检出" $?
echo x >> "$D/SKILL.md"; bash "$D/fac" update > "$T/o" 2>&1; [ $? -ne 0 ] && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "用户改过的文件不覆盖" $?; git -C "$D" checkout -q -- SKILL.md
sleep 30 & op=$!; : > "$HOME/.config/factory/running/$op"   # 登记过的进程号被别的程序占了，不算有活在跑
ni > "$T/o" 2>&1 && has "$(cat "$T/o")" 新的0.10.0 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.10.0 ]; ok "再跑一次 npx 就是更新" $?
echo 'if (' >> scripts/fac; rel 0.11.0-beta.1; bash "$D/fac" update beta > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 已退回 && [ "$(bash "$D/fac" version)" = "0.10.0（测试版通道）" ]; ok "换到测试版；新版是坏的就退回" $?
mkdir -p "$T/cc2/skills/factory"; echo 别动 > "$T/cc2/skills/factory/a"; CLAUDE_CONFIG_DIR="$T/cc2" ni >/dev/null 2>&1; [ $? -ne 0 ] && [ "$(ls "$T/cc2/skills/factory")" = a ]; ok "不覆盖别人的目录" $?
mkdir -p "$T/cc3/skills"; chmod 555 "$T/cc3/skills"; CLAUDE_CONFIG_DIR="$T/cc3" ni > "$T/o" 2>&1; r=$?; chmod 755 "$T/cc3/skills"; [ $r -ne 0 ] && has "$(cat "$T/o")" 写权限 && ! has "$(cat "$T/o")" fatal; ok "装不进去时一句话说清" $?
kill $op 2>/dev/null; unset CLAUDE_CONFIG_DIR FACTORY_REPO
# 修 bug 直接发正式版，但不许把 beta 上没转正的功能带出去
mkdir -p "$T/rb" "$T/rbin"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp .) | tar -x -C "$T/rb"; cd "$T/rb"; printf '#!/bin/sh\n[ "$1" = run ] && echo '"'"'[{"conclusion":"success"}]'"'"'\nexit 0\n' > "$T/rbin/gh"; chmod +x "$T/rbin/gh"   # run list 回原始清单（一趟 success）：release 把它交给 scripts/ci-ok.py verdict 判
sed 's/^> [0-9][^ ]* ·/> 1.2.3 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.3"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.3\n修\n' > CHANGELOG.md; git init -q; git add -A; git commit -qm a; git init -q --bare "$T/rb.git"; git remote add origin "$T/rb.git"; git push -q origin HEAD:main HEAD:beta
rls() { READY_OK=x README_OK=x PATH="$T/rbin:$PATH" bash scripts/release > "$T/o" 2>&1; }
git checkout -q -b beta; git commit -q --allow-empty -m 新功能; git push -q origin beta; rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 没转正; ok "没转正的功能不会跟着修 bug 发出去" $?
git checkout -q -b hotfix origin/main; git commit -q --allow-empty -m 修; git push -q origin hotfix; rls && [ "$(git ls-remote origin refs/heads/main | cut -f1)" = "$(git rev-parse HEAD)" ]; ok "修 bug 不等测试期，直接发正式版" $?
cat > "$T/rbin/gh" <<'GHFAKE'
#!/bin/sh
case "$1 $2" in
  "run "*) echo '[{"conclusion":"success"}]' ;;
  "repo view") echo me ;;
  "pr list") [ -n "$GH_PRFAIL" ] && exit 1; [ -n "${GH_PRRAW:-}" ] && { printf '%s\n' "$GH_PRRAW"; exit 0; }; boid="${GH_BETAONLY_OID:-0000000000000000000000000000000000000000}"; bbase="${GH_BETAONLY_BASE:-beta}"; if [ -n "${GH_BETAONLY_NOOID:-}" ]; then bmc='{}'; else bmc="{\"oid\":\"$boid\"}"; fi; printf '[{"author":{"login":"stranger"},"baseRefName":"hotfix","mergeCommit":{"oid":"%s"}},{"author":{"login":"betaonly"},"baseRefName":"%s","mergeCommit":%s},{"author":{"login":"me"},"baseRefName":"main","mergeCommit":{"oid":"%s"}}]\n' "$(git rev-parse HEAD)" "$bbase" "$bmc" "$(git rev-parse HEAD)" ;;
  "release create")
    shift 2
    while [ $# -gt 0 ]; do
      if [ "$1" = --notes ] && [ -n "${GH_NOTES_OUT:-}" ]; then printf '%s\n' "$2" > "$GH_NOTES_OUT"; fi
      shift
    done ;;
esac
exit 0
GHFAKE
chmod +x "$T/rbin/gh"
sed 's/^> [0-9][^ ]* ·/> 1.2.4 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.4"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.4\n双语变更正文 1.2.4\n' > CHANGELOG.md; git commit -qam b; git push -q origin hotfix
rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 贡献者墙; a=$?; GH_PRFAIL=1 rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 查不到; b=$?
echo '<a href="https://github.com/stranger">' >> README.md; git commit -qam c1; git push -q origin hotfix
rls; m1=$?; has "$(cat "$T/o")" 'README.zh-CN.md 的贡献者墙上还没有他'; m2=$?
[ "$m1" -ne 0 ] && [ "$m2" = 0 ]; m=$?
[ "$m" = 0 ] || { echo "--贡献者墙中间态 $m1/$m2--"; cat "$T/o"; }
ok "贡献者墙只补 README.md 仍拦 README.zh-CN.md，补上后放行" $m
echo '<a href="https://github.com/stranger">' >> README.zh-CN.md; git commit -qam c; git push -q origin hotfix
mkdir -p _tmp/factory; relnotes="$T/relnotes.txt"; rlr() { README_OK=x GH_NOTES_OUT="$relnotes" PATH="$T/rbin:$PATH" bash scripts/release > "$T/o" 2>&1; }
printf 'x\t%s\trel\t测试版\n' "$(git rev-parse HEAD)" > _tmp/factory/ready.tsv; rlr; [ $? -ne 0 ] && has "$(cat "$T/o")" 还没放行; d=$?
# 贡献者墙按发版分支和“上一版之后”的可达性筛 PR。stranger 已上墙，betaonly 没上：它的 mergeCommit.oid 是不在 v1.2.3..HEAD 里的提交、或缺 oid 而 base=beta，
# hotfix 发版不替 beta 拦（过了贡献者墙，走到放行检查）；oid 在里面、或缺 oid 而 base=hotfix，必拦并点名 betaonly；gh pr list 退出 0 却回非 JSON、顶层不是清单，必拦，不当“没有别人的 PR”放行
# （负向核对：release 不按可达性筛、缺 oid 不看 base，两条正例红；不按 base 兜底，两条反例红；非 JSON 照旧放行，最后两条红）
out="$(git rev-parse "v1.2.3^{commit}")"
GH_BETAONLY_OID="$out" rlr; p1=$?; has "$(cat "$T/o")" 还没放行 && ! has "$(cat "$T/o")" betaonly; p1b=$?
GH_BETAONLY_NOOID=1 GH_BETAONLY_BASE=beta rlr; p2=$?; has "$(cat "$T/o")" 还没放行 && ! has "$(cat "$T/o")" betaonly; p2b=$?
GH_BETAONLY_OID="$(git rev-parse HEAD~1)" rlr; n1=$?; has "$(cat "$T/o")" 'betaonly 的 PR 合进来了'; n1b=$?
GH_BETAONLY_NOOID=1 GH_BETAONLY_BASE=hotfix rlr; n2=$?; has "$(cat "$T/o")" 'betaonly 的 PR 合进来了'; n2b=$?
GH_PRRAW='这不是 JSON' rlr; n3=$?; has "$(cat "$T/o")" '不是合法 JSON' && ! has "$(cat "$T/o")" 还没放行; n3b=$?
GH_PRRAW='{"author":"x"}' rlr; n4=$?; has "$(cat "$T/o")" '顶层不是清单' && ! has "$(cat "$T/o")" 还没放行; n4b=$?
[ "$p1" -ne 0 ] && [ "$p1b" = 0 ] && [ "$p2" -ne 0 ] && [ "$p2b" = 0 ] && [ "$n1" -ne 0 ] && [ "$n1b" = 0 ] && [ "$n2" -ne 0 ] && [ "$n2b" = 0 ] && [ "$n3" -ne 0 ] && [ "$n3b" = 0 ] && [ "$n4" -ne 0 ] && [ "$n4b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--贡献者墙筛 PR：不可达 $p1/${p1b}，缺 oid+beta $p2/${p2b}，可达 $n1/${n1b}，缺 oid+hotfix $n2/${n2b}，非 JSON $n3/${n3b}，非清单 $n4/$n4b--"; cat "$T/o"; }
ok "贡献者墙按发版分支和可达性筛 PR：betaonly 没上墙，oid 不在上一版之后的提交里、缺 oid 而 base=beta，hotfix 发版不替 beta 拦；oid 在里面、缺 oid 而 base=hotfix，必拦并点名；gh pr list 回非 JSON、顶层不是清单，必拦不放行" $r
printf 'x\t%s\trel\n' "$(git rev-parse HEAD)" >> _tmp/factory/ready.tsv
rlr; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "合了别人的 PR、没上贡献者墙不让发；gh 查不了也不让发；上了墙就能发" $?
[ $d = 0 ] && [ $c = 0 ]; ok "按测试版放行的提交不能当正式版发，重新放行以后才能" $?
# 发版说明：双语模板（标题 + Quick Try 命令 + 对应版本 README/README.zh-CN/CHANGELOG 链接 + CHANGELOG 正文）
rn="$(cat "$relnotes" 2>/dev/null)"
has "$rn" '## Highlights · 本版亮点 (v1.2.4)' && has "$rn" '### Quick Try · 30 秒本地试玩 & 升级' \
  && has "$rn" 'npx @destinydw/agent-factory --demo' && has "$rn" 'npx skills add DwDestiny/agent-factory -g' && has "$rn" 'fac update' \
  && has "$rn" 'README.zh-CN.md' && has "$rn" 'CHANGELOG.md' && has "$rn" '双语变更正文 1.2.4'; rn_r=$?
[ "$rn_r" = 0 ] || { echo "--Release Notes--"; printf '%s\n' "$rn"; }
ok "发版 Release Notes 为双语模板：Highlights · 本版亮点、Quick Try 命令、对应版本 README/README.zh-CN/CHANGELOG 链接与 CHANGELOG 正文都在" $rn_r
# README 同步校验针对 README.md + README.zh-CN.md：改了功能只动一个不放行，两个都更新才放行
rlsn() { GH_NOTES_OUT="$relnotes" READY_OK=x PATH="$T/rbin:$PATH" bash scripts/release "$@" > "$T/o" 2>&1; }
echo 'export const feature = 1;' > feature.js
sed 's/^> [0-9][^ ]* ·/> 1.2.5 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md
sed 's/"version": "[^"]*"/"version": "1.2.5"/' package.json > "$T/s" && mv "$T/s" package.json
printf '# x\n\n## 1.2.5\n双语同步校验正文\n' > CHANGELOG.md
git add -A; git commit -qm 1.2.5; git push -q origin hotfix
rlsn; e1=$?; has "$(cat "$T/o")" 'README.md 没更新'; e2=$?
echo '<a href="https://github.com/stranger">' >> README.md; git commit -qam r1; git push -q origin hotfix
rlsn; e3=$?; has "$(cat "$T/o")" 'README.zh-CN.md 没更新'; e4=$?
echo '<a href="https://github.com/stranger">' >> README.zh-CN.md; git commit -qam r2; git push -q origin hotfix
rlsn --now 自检双语同步; e5=$?
has "$(cat "$relnotes" 2>/dev/null)" '没走测试期：自检双语同步'; e6=$?
[ "$e1" -ne 0 ] && [ "$e2" = 0 ] && [ "$e3" -ne 0 ] && [ "$e4" = 0 ] && [ "$e5" = 0 ] && [ "$e6" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--README 同步 $e1/$e2/$e3/$e4/$e5/$e6--"; cat "$T/o"; }
ok "README 同步校验针对 README.md + README.zh-CN.md：缺 README.md 不放行，补上后缺 README.zh-CN.md 仍不放行，两个都更新才放行；--now 理由原样进发版说明" $r
grep -q 'python3 scripts/ci-ok.py verdict' "$H/scripts/release" && grep -q -- '--json conclusion |' "$H/scripts/release"; jw=$?; jr=""
for c in '"success"' '"","success"' '"cancelled","success"' '"failure","success"' '"success","timed_out"' '"cancelled"' '""' ''; do o="$(printf '%s' "$c" | sed 's/"[a-z_]*"/{"conclusion":&}/g')"; [ "$(echo "[$o]" | python3 "$H/scripts/ci-ok.py" verdict)" = success ] && jr="${jr}1" || jr="${jr}0"; done
[ "$jw" = 0 ] && [ "$jr" = 11100000 ]; ok "同一提交的 CI 绿过一次就认，取消的、没跑完的不碍事；有一趟红的、超时的不认，一趟都没绿的不认（${jr}）" $?
# npx skills add 这类工具会解开软链接、不带 .git
mkdir -p "$T/cp"; (cd "$H" && tar -ch --exclude=.git --exclude=_tmp --exclude=assets .) | tar -x -C "$T/cp"; bash "$T/cp/fac" version | grep -q "^$V" && bash "$T/cp/fac" update | grep -q 'npx skills update'; ok "被别的工具复制安装也能用" $?
# G2：fac demo / npx @destinydw/agent-factory --demo / npm 公开元数据（全程零联网）
demo_check() {
python3 - "$@" <<'PYDEMO'
import json, os, sys
jf, outp, hroot, home, tmp = sys.argv[1:6]
d = json.load(open(jf, encoding="utf-8"))
assert d.get("ok") is True, d
steps = d.get("steps") or []
assert isinstance(steps, list) and len(steps) >= 5, steps
for s in steps:
    assert isinstance(s, dict) and all(k in s for k in ("id", "title", "status", "detail")), s
joined = " ".join(str(s.get("status", "")) + " " + str(s.get("detail", "")) for s in steps)
assert "FAIL" in joined and "VERIFIED" in joined, joined
p = d.get("board_html") or ""
assert os.path.isabs(p) and os.path.isfile(p) and os.path.getsize(p) > 0, p
assert os.path.realpath(p) == os.path.realpath(os.path.join(outp, "board.html")), p
page = open(p, encoding="utf-8").read()
low = page.lower()
assert "<html" in low and "</html>" in low, "not html"
assert all(('data-layer="%d"' % i) in page for i in range(1, 6)), "missing 5 layers"
m = d.get("metrics") or {}
assert m.get("parallel_jobs") == 3 and m.get("caught_by_gate") == 1, m
for k in ("first_pass_pct", "ci_saved_pct"):
    assert isinstance(m.get(k), (int, float)) and 0 <= m[k] <= 100, (k, m)
assert isinstance(d.get("duration_s"), (int, float)) and d["duration_s"] >= 0, d.get("duration_s")
banned = [tmp, hroot, os.path.realpath(hroot), home, "/home/", "/tmp/", "/Users/"]
pw = os.path.join(hroot, ".factory", "private-words")
if os.path.isfile(pw):
    for line in open(pw, encoding="utf-8"):
        w = line.strip()
        if w and not w.startswith("#"):
            banned.append(w)
for w in banned:
    if w and w in page:
        raise AssertionError("sensitive/private text in board.html: " + w)
print("demo ok:", p)
PYDEMO
}
DM_NG="$T/demo-nogit"; mkdir -p "$DM_NG" "$T/demo-home"
( cd "$DM_NG" && GIT_CEILING_DIRECTORIES="$T" bash "$H/fac" demo --fast --no-open --json --out "$T/demo-out" > "$T/demo.json" 2> "$T/demo.err" ); dm_rc=$?
demo_check "$T/demo.json" "$T/demo-out" "$H" "$HOME" "$T" > "$T/demo.chk" 2>&1; dm_chk=$?
[ "$dm_rc" = 0 ] && [ "$dm_chk" = 0 ]; dm_ok=$?
[ "$dm_ok" = 0 ] || { echo "-- fac demo rc=$dm_rc chk=$dm_chk --"; cat "$T/demo.err" "$T/demo.chk"; }
ok "fac demo 非 git 目录 --fast --no-open --json --out 跑通：合法 JSON、5 步、board.html 非空含五层且无敏感/私有词" $dm_ok
[ "$(ls -A "$T/demo-out")" = "board.html" ] && [ -z "$(find "$T/demo-out" -maxdepth 1 -name 'fac-demo-work-*')" ]; dm_out_clean=$?
ok "fac demo --out 未带 --keep：输出目录只留 board.html，无 fac-demo-work-* 工作树残留" $dm_out_clean
( cd "$DM_NG" && GIT_CEILING_DIRECTORIES="$T" bash "$H/fac" demo --bogus > "$T/demo_bad.out" 2> "$T/demo_bad.err" ); dm_bad=$?
[ "$dm_bad" = 2 ] && [ -s "$T/demo_bad.err" ] && grep -q -- '--out' "$T/demo_bad.err"; dm_bad_ok=$?
ok "fac demo 未知参数 --bogus 向 stderr 打印用法并退出 2" $dm_bad_ok
( cd "$DM_NG" && GIT_CEILING_DIRECTORIES="$T" HOME="$T/demo-home" CLAUDE_CONFIG_DIR="$T/demo-cc" FACTORY_REPO="https://127.0.0.1:9/never.git" node "$H/scripts/install.mjs" --demo --fast --no-open --json --out "$T/demo-out2" > "$T/demo2.json" 2> "$T/demo2.err" ); dm2_rc=$?
demo_check "$T/demo2.json" "$T/demo-out2" "$H" "$T/demo-home" "$T" > "$T/demo2.chk" 2>&1; dm2_chk=$?
[ "$dm2_rc" = 0 ] && [ "$dm2_chk" = 0 ] && [ ! -e "$T/demo-cc" ] && [ ! -e "$T/demo-home/.claude" ] && [ ! -e "$T/demo-home/.agents" ]; dm2_ok=$?
[ "$dm2_ok" = 0 ] || { echo "-- install --demo rc=$dm2_rc chk=$dm2_chk --"; cat "$T/demo2.err" "$T/demo2.chk"; }
ok "install.mjs --demo 零联网独立跑通（不碰安装目录），产出合法 JSON 与 board.html" $dm2_ok
node "$H/scripts/install.mjs" --help > "$T/inst_help.out" 2>&1; dmh_rc=$?
grep -Fq -- '--demo' "$T/inst_help.out" && grep -Fq -- '--codex' "$T/inst_help.out" && grep -Fq -- '--antigravity' "$T/inst_help.out" && grep -Fq -- '--beta' "$T/inst_help.out"; dmh_has=$?
[ "$dmh_rc" = 0 ] && [ "$dmh_has" = 0 ]; dmh_ok=$?
ok "install.mjs --help 退出 0，包含 --demo/--codex/--antigravity/--beta" $dmh_ok
node "$H/scripts/install.mjs" --bogus > "$T/inst_bogus.out" 2>&1; dm_bogus=$?
node "$H/scripts/install.mjs" --demo=1 > "$T/inst_demo_eq.out" 2>&1; dm_demo_eq=$?
[ "$dm_bogus" = 2 ] && [ "$dm_demo_eq" = 2 ] && grep -Fq -- '--demo' "$T/inst_bogus.out" && grep -Fq -- '--demo' "$T/inst_demo_eq.out"; dm_bogus_ok=$?
ok "install.mjs 未知参数 --bogus / --demo=1 打印用法并退出 2，不静默走安装" $dm_bogus_ok
node "$H/scripts/install.mjs" --demo --help > "$T/inst_dh.out" 2>&1; dm_dh=$?
[ "$dm_dh" = 0 ] && grep -Fq '用法 / Usage: fac demo' "$T/inst_dh.out" && grep -Fq -- '--out' "$T/inst_dh.out"; dm_dh_ok=$?
ok "install.mjs --demo --help 透传 demo.py --help，退出 0 并输出 fac demo 用法" $dm_dh_ok
DM_AG="$T/aghome"; mkdir -p "$DM_AG"
HOME="$DM_AG" XDG_CONFIG_HOME="$DM_AG/.config" FACTORY_REPO="file://$U" node "$H/scripts/install.mjs" --antigravity > "$T/ag.out" 2>&1; dm_ag_rc=$?
[ "$dm_ag_rc" = 0 ] && [ -x "$DM_AG/.agents/skills/factory/fac" ] && grep -q 'Antigravity' "$T/ag.out" && grep -q '在 Antigravity 里说“开工厂”' "$T/ag.out" && [ ! -e "$DM_AG/.claude" ]; dm_ag_ok=$?
ok "install.mjs --antigravity 装入 ~/.agents/skills/factory 并提示在 Antigravity 里说开工厂" $dm_ag_ok
python3 - "$H" <<'PYPKG'
import json, os, sys
root = sys.argv[1]
pkg = json.load(open(os.path.join(root, "package.json"), encoding="utf-8"))
assert pkg.get("name") == "@destinydw/agent-factory", pkg.get("name")
assert pkg.get("private") is not True, "private must be removed"
desc = pkg.get("description") or ""
assert ("Multi-agent software factory" in desc and "Claude Code" in desc and "Codex" in desc
        and "Antigravity" in desc and not any("\u4e00" <= c <= "\u9fff" for c in desc)), desc
kws = pkg.get("keywords") or []
assert isinstance(kws, list) and len(kws) >= 15, len(kws)
assert pkg.get("homepage") and pkg.get("bugs"), (pkg.get("homepage"), pkg.get("bugs"))
files = pkg.get("files") or []
need = ["scripts/install.mjs", "scripts/demo.py", "scripts/board_ui.py", "scripts/cli_ui.py"]
assert all(n in files for n in need), files
for f in files:
    assert os.path.exists(os.path.join(root, f)), f
print("package ok:", len(kws), "keywords")
PYPKG
dm_pkg=$?
ok "package.json 公开就绪：无 private、英文 description、keywords>=15、homepage/bugs 与 files 齐全且路径都存在" $dm_pkg
# 首次安装的 gh 权限引导（纯追加）：PATH 里没有 gh / 假 gh 未登录时退出码仍是 0，并提示 gh auth login -s repo；--demo --json 不受影响
NG="$T/nogh15"; rm -rf "$NG"; mkdir -p "$NG"; ifs15="$IFS"; IFS=:
for d15 in $PATH; do [ -d "$d15" ] || continue; for f15 in "$d15"/*; do [ -f "$f15" ] && [ -x "$f15" ] || continue; b15="${f15##*/}"; [ "$b15" = gh ] && continue; [ -e "$NG/$b15" ] && continue; ln -s "$f15" "$NG/$b15" 2>/dev/null || :; done; done
IFS="$ifs15"; mkdir -p "$T/home15a" "$T/xdg15a"
PATH="$NG" HOME="$T/home15a" XDG_CONFIG_HOME="$T/xdg15a" CLAUDE_CONFIG_DIR="$T/cc15a" FACTORY_REPO="file://$U" node "$H/scripts/install.mjs" > "$T/o15a" 2>&1; n15a=$?
[ "$n15a" = 0 ] && has "$(cat "$T/o15a")" '装好了' && has "$(cat "$T/o15a")" 'gh auth login -s repo'; n15a_ok=$?
GB="$T/gh15bin"; rm -rf "$GB"; mkdir -p "$GB" "$T/home15b" "$T/xdg15b"
cat > "$GB/gh" <<'GH15'
#!/bin/sh
case "$1" in --version) echo "gh version 2.0.0"; exit 0;; auth) echo "You are not logged into any GitHub hosts." >&2; exit 1;; esac
exit 0
GH15
chmod +x "$GB/gh"
PATH="$GB:$PATH" HOME="$T/home15b" XDG_CONFIG_HOME="$T/xdg15b" CLAUDE_CONFIG_DIR="$T/cc15b" FACTORY_REPO="file://$U" node "$H/scripts/install.mjs" > "$T/o15b" 2>&1; n15b=$?
[ "$n15b" = 0 ] && has "$(cat "$T/o15b")" '装好了' && has "$(cat "$T/o15b")" 'gh auth login -s repo'; n15b_ok=$?
[ "$n15a_ok" = 0 ] && [ "$n15b_ok" = 0 ]; n15_ok=$?
ok "首次安装完成给 gh 引导：PATH 缺 gh 或假 gh 未登录都退出 0 且提示 gh auth login -s repo（3 秒超时、失败静默）" $n15_ok
rm -rf "$T/demo15out"
( cd "$DM_NG" && GIT_CEILING_DIRECTORIES="$T" node "$H/scripts/install.mjs" --demo --fast --no-open --json --out "$T/demo15out" > "$T/demo15.json" 2> "$T/demo15.err" ); n15c=$?
python3 - "$T/demo15.json" <<'PY15'
import json, sys
raw = open(sys.argv[1], encoding="utf-8").read()
d = json.loads(raw)
assert d.get("ok") is True, d
assert "gh auth login" not in raw
PY15
n15c_ok=$?
[ "$n15c" = 0 ] && [ "$n15c_ok" = 0 ]; n15d_ok=$?
ok "install.mjs --demo --fast --no-open --json 输出纯 JSON（可 json.loads，不含 gh 引导污染）" $n15d_ok
# CodeGraph 首次安装引导（纯追加）：PATH 无 codegraph 时非交互（stdin 非 TTY）不阻塞，输出中英文提示与安装/关闭方法；PATH 有假 codegraph 时静默
NCG="$T/nocg15"; rm -rf "$NCG"; mkdir -p "$NCG"; ifs15="$IFS"; IFS=:
for d15 in $PATH; do [ -d "$d15" ] || continue; for f15 in "$d15"/*; do [ -f "$f15" ] && [ -x "$f15" ] || continue; b15="${f15##*/}"; case "$b15" in codegraph|spannercg) continue;; esac; [ -e "$NCG/$b15" ] && continue; ln -s "$f15" "$NCG/$b15" 2>/dev/null || :; done; done
IFS="$ifs15"; mkdir -p "$T/home15cg" "$T/xdg15cg"
PATH="$NCG" HOME="$T/home15cg" XDG_CONFIG_HOME="$T/xdg15cg" CLAUDE_CONFIG_DIR="$T/cc15cg" FACTORY_REPO="file://$U" "$H/scripts/compat/timeout" 20 node "$H/scripts/install.mjs" < /dev/null > "$T/o15cg" 2>&1; n15cg=$?
FIFO15="$T/cg15.fifo"; rm -f "$FIFO15"; mkfifo "$FIFO15"; sleep 30 > "$FIFO15" & w15=$!
mkdir -p "$T/home15cg3" "$T/xdg15cg3"
PATH="$NCG" HOME="$T/home15cg3" XDG_CONFIG_HOME="$T/xdg15cg3" CLAUDE_CONFIG_DIR="$T/cc15cg3" FACTORY_REPO="file://$U" "$H/scripts/compat/timeout" 15 node "$H/scripts/install.mjs" < "$FIFO15" > "$T/o15cg3" 2>&1; n15cg3=$?
kill $w15 2>/dev/null; wait $w15 2>/dev/null
[ "$n15cg3" = 0 ] && has "$(cat "$T/o15cg3")" '可选增强' && has "$(cat "$T/o15cg3")" 'FAC_CODEGRAPH=off'; n15cg3_ok=$?
[ "$n15cg" = 0 ] && has "$(cat "$T/o15cg")" '可选增强' && has "$(cat "$T/o15cg")" 'CodeGraph' && has "$(cat "$T/o15cg")" 'Optional enhancement' && has "$(cat "$T/o15cg")" 'curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh' && has "$(cat "$T/o15cg")" 'npm i -g @colbymchenry/codegraph' && has "$(cat "$T/o15cg")" 'FAC_CODEGRAPH=off'; n15cg_ok=$?
CB="$T/cg15bin"; mkdir -p "$CB" "$T/home15cg2" "$T/xdg15cg2"
printf '#!/bin/sh\necho "codegraph 1.0.0"\n' > "$CB/codegraph"; chmod +x "$CB/codegraph"
PATH="$CB:$NCG" HOME="$T/home15cg2" XDG_CONFIG_HOME="$T/xdg15cg2" CLAUDE_CONFIG_DIR="$T/cc15cg2" FACTORY_REPO="file://$U" "$H/scripts/compat/timeout" 20 node "$H/scripts/install.mjs" < /dev/null > "$T/o15cg2" 2>&1; n15cg2=$?
[ "$n15cg2" = 0 ] && has "$(cat "$T/o15cg2")" '装好了' && ! has "$(cat "$T/o15cg2")" '可选增强' && ! has "$(cat "$T/o15cg2")" 'CodeGraph CLI'; n15cg2_ok=$?
[ "$n15cg_ok" = 0 ] && [ "$n15cg3_ok" = 0 ] && [ "$n15cg2_ok" = 0 ]; n15cg_all=$?
[ "$n15cg_all" = 0 ] || { echo "--codegraph install hint--"; head -30 "$T/o15cg" "$T/o15cg3" "$T/o15cg2"; }
ok "首次安装完成给 CodeGraph 可选增强引导：PATH 无 codegraph 非交互（含 stdin 管道保持打开）不阻塞并输出中英文提示/官方安装命令/FAC_CODEGRAPH=off；PATH 有假 codegraph 时静默不输出" $n15cg_all

# v015-cg-global-onboard 补充：本机全局免打扰静默、非交互全局配置提示、PTY 一次授权完成全局配置
CGD15="$T/cg15decl"; rm -rf "$CGD15"; mkdir -p "$CGD15/home" "$CGD15/xdg" "$CGD15/fac"
printf 'declined_at: 2026-01-01T00:00:00Z\nreason: 自检夹具\n' > "$CGD15/fac/codegraph-declined"
PATH="$NCG" HOME="$CGD15/home" XDG_CONFIG_HOME="$CGD15/xdg" FAC_HOME="$CGD15/fac" CLAUDE_CONFIG_DIR="$CGD15/cc" FACTORY_REPO="file://$U" "$H/scripts/compat/timeout" 20 node "$H/scripts/install.mjs" < /dev/null > "$T/o15cgd" 2>&1; n15cgd=$?
[ "$n15cgd" = 0 ] && has "$(cat "$T/o15cgd")" '装好了' && ! has "$(cat "$T/o15cgd")" '可选增强' && [ ! -e "$CGD15/fac/codegraph-configured" ]; n15cgd_ok=$?
[ "$n15cgd_ok" = 0 ] || { echo "--codegraph declined hint--"; head -30 "$T/o15cgd"; }
ok "install.mjs 遇到本机 codegraph-declined 时静默不输出可选增强（即使 PATH 无 codegraph，也不写 codegraph-configured）" $n15cgd_ok
has "$(cat "$T/o15cg")" 'codegraph install -y' && has "$(cat "$T/o15cg")" 'fac start --setup-codegraph' && has "$(cat "$T/o15cg")" '本机全局配置' && [ ! -e "$T/xdg15cg/factory/codegraph-configured" ]; n15cg_glob_ok=$?
[ "$n15cg_glob_ok" = 0 ] || { echo "--codegraph global hint--"; head -30 "$T/o15cg"; }
ok "install.mjs 非交互无 codegraph 时提示本机全局配置（codegraph install -y / fac start --setup-codegraph），未授权不写 codegraph-configured" $n15cg_glob_ok
CGP15="$T/cg15pty"; rm -rf "$CGP15"; mkdir -p "$CGP15/bin" "$CGP15/home" "$CGP15/fac" "$CGP15/xdg" "$CGP15/cc"
cat > "$CGP15/bin/curl" <<'CURL15'
#!/bin/sh
if [ "$1" = "--version" ]; then echo "curl 8.0.0"; exit 0; fi
cat <<'INST15'
mkdir -p "$HOME/.local/bin"
cat > "$HOME/.local/bin/codegraph" <<'CG15'
#!/bin/sh
echo "codegraph $*" >> "$CG_LOG"
if [ "$1" = "--version" ]; then echo "codegraph 9.9.9"; exit 0; fi
exit 0
CG15
chmod +x "$HOME/.local/bin/codegraph"
echo "install-script" >> "$CG_LOG"
INST15
CURL15
chmod +x "$CGP15/bin/curl"
python3 - "$H/scripts/install.mjs" "$CGP15" "$NCG" "$U" "$T/o15cgpty" <<'PYCG15'
import os, pty, select, subprocess, sys, time
install, base, nocg, up, out = sys.argv[1:6]
m, s = pty.openpty()
env = dict(os.environ, HOME=os.path.join(base, "home"), XDG_CONFIG_HOME=os.path.join(base, "xdg"),
           FAC_HOME=os.path.join(base, "fac"), CLAUDE_CONFIG_DIR=os.path.join(base, "cc"),
           FACTORY_REPO="file://" + up, PATH=os.path.join(base, "bin") + ":" + nocg,
           CG_LOG=os.path.join(base, "log"))
for k in ("FAC_NONINTERACTIVE", "FAC_INSTALL_CODEGRAPH", "FAC_CODEGRAPH"):
    env.pop(k, None)
p = subprocess.Popen(["node", install], stdin=s, stdout=s, stderr=s, cwd=base, env=env, close_fds=True)
os.close(s)
os.write(m, b"y\n")
buf = b""
deadline = time.time() + 60
while time.time() < deadline:
    r, _, _ = select.select([m], [], [], 0.2)
    if r:
        try:
            d = os.read(m, 4096)
        except OSError:
            break
        if not d:
            break
        buf += d
    elif p.poll() is not None:
        break
if p.poll() is None:
    p.kill()
rc = p.wait()
os.close(m)
open(out, "wb").write(buf)
sys.exit(0 if rc == 0 else 2)
PYCG15
n15cgpty_rc=$?
cg15_log="$(cat "$CGP15/log" 2>/dev/null || :)"
cg15_i="$(grep -n '^install-script$' "$CGP15/log" 2>/dev/null | head -1 | cut -d: -f1)"
cg15_m="$(grep -n '^codegraph install -y$' "$CGP15/log" 2>/dev/null | head -1 | cut -d: -f1)"
[ "$n15cgpty_rc" = 0 ] && [ -n "$cg15_i" ] && [ -n "$cg15_m" ] && [ "$cg15_i" -lt "$cg15_m" ] && [ -f "$CGP15/fac/codegraph-configured" ] && has "$(cat "$CGP15/fac/codegraph-configured")" 'scope: global' && has "$(cat "$CGP15/fac/codegraph-configured")" 'mcp_installed: true' && has "$(cat "$CGP15/fac/codegraph-configured")" 'cli_version: codegraph 9.9.9'; n15cgpty_ok=$?
[ "$n15cgpty_ok" = 0 ] || { echo "--codegraph PTY setup--"; echo "rc=$n15cgpty_rc log=$cg15_log"; head -40 "$T/o15cgpty" 2>/dev/null; cat "$CGP15/fac/codegraph-configured" 2>/dev/null; }
ok "install.mjs PTY 交互输入 y 一次授权：先跑安装脚本再跑 codegraph install -y，原子落盘 codegraph-configured（全程离线假 curl）" $n15cgpty_ok
has "$(cat "$CGP15/fac/codegraph-configured")" "bin: $CGP15/home/.local/bin/codegraph"; n15cgbin_ok=$?
ok "v015cgglobal r2：install.mjs 成功写入 codegraph-configured 的 bin 为 codegraph 绝对路径" $n15cgbin_ok
CGP15F="$T/cg15ptyf"; rm -rf "$CGP15F"; mkdir -p "$CGP15F/bin" "$CGP15F/home" "$CGP15F/fac" "$CGP15F/xdg" "$CGP15F/cc"
cat > "$CGP15F/bin/curl" <<'CURL15F'
#!/bin/sh
if [ "$1" = "--version" ]; then echo "curl 8.0.0"; exit 0; fi
cat <<'INST15F'
mkdir -p "$HOME/.local/bin"
cat > "$HOME/.local/bin/codegraph" <<'CG15F'
#!/bin/sh
echo "codegraph $*" >> "$CG_LOG"
if [ "$1" = "--version" ]; then echo "codegraph 7.7.7"; exit 0; fi
if [ "$1" = "install" ]; then echo "fake install fail" >&2; exit 7; fi
exit 0
CG15F
chmod +x "$HOME/.local/bin/codegraph"
echo "install-script" >> "$CG_LOG"
INST15F
CURL15F
chmod +x "$CGP15F/bin/curl"
python3 - "$H/scripts/install.mjs" "$CGP15F" "$NCG" "$U" "$T/o15cgptyf" <<'PYCG15F'
import os, pty, select, subprocess, sys, time
install, base, nocg, up, out = sys.argv[1:6]
m, s = pty.openpty()
env = dict(os.environ, HOME=os.path.join(base, "home"), XDG_CONFIG_HOME=os.path.join(base, "xdg"),
           FAC_HOME=os.path.join(base, "fac"), CLAUDE_CONFIG_DIR=os.path.join(base, "cc"),
           FACTORY_REPO="file://" + up, PATH=os.path.join(base, "bin") + ":" + nocg,
           CG_LOG=os.path.join(base, "log"))
for k in ("FAC_NONINTERACTIVE", "FAC_INSTALL_CODEGRAPH", "FAC_CODEGRAPH"):
    env.pop(k, None)
p = subprocess.Popen(["node", install], stdin=s, stdout=s, stderr=s, cwd=base, env=env, close_fds=True)
os.close(s)
os.write(m, b"y\n")
buf = b""
deadline = time.time() + 60
while time.time() < deadline:
    r, _, _ = select.select([m], [], [], 0.2)
    if r:
        try:
            d = os.read(m, 4096)
        except OSError:
            break
        if not d:
            break
        buf += d
    elif p.poll() is not None:
        break
if p.poll() is None:
    p.kill()
rc = p.wait()
os.close(m)
open(out, "wb").write(buf)
sys.exit(0 if rc == 0 else 2)
PYCG15F
n15cgptyf_rc=$?
cg15f_log="$(cat "$CGP15F/log" 2>/dev/null || :)"
[ "$n15cgptyf_rc" = 0 ] && [ -n "$cg15f_log" ] && printf '%s\n' "$cg15f_log" | grep -qxF 'codegraph install -y' && has "$(cat "$T/o15cgptyf")" '失败' && has "$(cat "$T/o15cgptyf")" '未写入' && [ ! -e "$CGP15F/fac/codegraph-configured" ]; n15cgptyf_ok=$?
[ "$n15cgptyf_ok" = 0 ] || { echo "--codegraph PTY setup fail--"; echo "rc=$n15cgptyf_rc log=$cg15f_log"; head -40 "$T/o15cgptyf" 2>/dev/null; ls -la "$CGP15F/fac" 2>/dev/null; }
ok "v015cgglobal r2：install.mjs PTY 输入 y 后 codegraph install -y 退 7，明确打印失败告警且不写 codegraph-configured" $n15cgptyf_ok

# 升版收尾已登记项目只读对齐汇总（update.sh 调 adopt.py --summary-all）
UPS="$T/up_sum"; mkdir -p "$UPS/home/.config/factory/dispatch" "$UPS/lag/.factory/pump"
printf '0.9.0\n' > "$UPS/lag/.factory/pump/synced-version"
printf '%s\n' "$UPS/lag" > "$UPS/home/.config/factory/dispatch/projects"
git -C "$U" checkout -q v0.10.0 -- scripts/fac; (cd "$U" && rel 0.12.0)
(
  export HOME="$UPS/home" FAC_HOME="$UPS/home/.config/factory" CLAUDE_CONFIG_DIR="$UPS/cc"
  export FAC_AGY_HOOKS_FILE="$UPS/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$UPS/no-claude.json"
  bash "$D/fac" update stable > "$UPS/out.txt" 2>&1
); r_ups1=$?
[ "$r_ups1" = 0 ] && has "$(cat "$UPS/out.txt")" '已更新：0.10.0 → 0.12.0' && has "$(cat "$UPS/out.txt")" '待对齐项目（共 1/1 个' && has "$(cat "$UPS/out.txt")" 'lag' && [ "$(cat "$UPS/lag/.factory/pump/synced-version")" = '0.9.0' ]; r_ups_ok=$?
[ "$r_ups_ok" = 0 ] || { echo "--update summary--"; cat "$UPS/out.txt"; }
ok "fac update 升版收尾输出已登记项目只读对齐汇总：发现落后/缺口项目并提示跑 fac adopt，且不改动项目文件" $r_ups_ok

# fac commands 兼容已存在的 Gemini 命令目录（零侵入未装环境、同名用户文件保护、--rm 清理、FAC_LEAD=agy 允许创建、codex 两处不动）
GC="$T/gcmd"; mkdir -p "$GC/h1" "$GC/h2/.gemini" "$GC/h3" "$GC/h4/.gemini"
cmd_cnt="$(ls "$H/assets/commands"/*.md | wc -l | tr -d ' ')"
# 1) 无 ~/.gemini 且未设 GEMINI_CONFIG_DIR：只装 Claude，绝不凭空创建 ~/.gemini
( HOME="$GC/h1" CLAUDE_CONFIG_DIR="$GC/cc1" bash "$H/fac" commands ) > "$GC/o1" 2>&1; g1a=$?
[ "$g1a" = 0 ] && [ "$(ls "$GC/cc1/commands" | wc -l | tr -d ' ')" = "$cmd_cnt" ] && [ ! -e "$GC/h1/.gemini" ]; g1b=$?
( HOME="$GC/h1" CLAUDE_CONFIG_DIR="$GC/cc1" bash "$H/fac" commands --rm ) > "$GC/o1rm" 2>&1; g1c=$?
[ "$g1c" = 0 ] && [ -z "$(ls "$GC/cc1/commands")" ] && [ ! -e "$GC/h1/.gemini" ]; g1d=$?
[ "$g1b" = 0 ] && [ "$g1d" = 0 ]; g1=$?
ok "fac commands 无 ~/.gemini 时仅同步 Claude 目录，安装与 --rm 均绝不凭空创建 ~/.gemini" $g1

# 2) 已存在 ~/.gemini（以及 GEMINI_CONFIG_DIR 覆盖）：同步安装两处，同名非本 skill 文件两处均保护不动，--rm 只移除带标记文件
mkdir -p "$GC/cc2/commands" "$GC/h2/.gemini/commands"
printf '我的Claude命令\n' > "$GC/cc2/commands/factory-map.md"
printf '我的Gemini命令\n' > "$GC/h2/.gemini/commands/factory-define.md"
( HOME="$GC/h2" CLAUDE_CONFIG_DIR="$GC/cc2" bash "$H/fac" commands ) > "$GC/o2" 2>&1; g2a=$?
[ "$g2a" = 0 ] \
  && [ "$(ls "$GC/cc2/commands" | wc -l | tr -d ' ')" = "$cmd_cnt" ] \
  && [ "$(ls "$GC/h2/.gemini/commands" | wc -l | tr -d ' ')" = "$cmd_cnt" ] \
  && [ "$(cat "$GC/cc2/commands/factory-map.md")" = '我的Claude命令' ] \
  && [ "$(cat "$GC/h2/.gemini/commands/factory-define.md")" = '我的Gemini命令' ] \
  && grep -qF "$H/references/plan/define.md" "$GC/cc2/commands/factory-define.md" \
  && grep -qF "$H/references/plan/map.md" "$GC/h2/.gemini/commands/factory-map.md"; g2b=$?
( HOME="$GC/h2" CLAUDE_CONFIG_DIR="$GC/cc2" bash "$H/fac" commands --rm ) > "$GC/o2rm" 2>&1; g2c=$?
[ "$g2c" = 0 ] \
  && [ "$(ls "$GC/cc2/commands")" = 'factory-map.md' ] \
  && [ "$(ls "$GC/h2/.gemini/commands")" = 'factory-define.md' ]; g2d=$?
[ "$g2b" = 0 ] && [ "$g2d" = 0 ]; g2=$?
ok "fac commands 已有 ~/.gemini 时同步安装两处，保护两处同名非本 skill 文件，--rm 只清带标记命令" $g2

# 3) GEMINI_CONFIG_DIR + FAC_LEAD=agy（允许创建不存在的目录）与 FAC_LEAD=codex（两处都不写）
( HOME="$GC/h3" FAC_LEAD=agy CLAUDE_CONFIG_DIR="$GC/cc3" GEMINI_CONFIG_DIR="$GC/g3" bash "$H/fac" commands ) > "$GC/o3" 2>&1; g3a=$?
[ "$g3a" = 0 ] && [ "$(ls "$GC/g3/commands" | wc -l | tr -d ' ')" = "$cmd_cnt" ] && [ "$(ls "$GC/cc3/commands" | wc -l | tr -d ' ')" = "$cmd_cnt" ]; g3b=$?
( HOME="$GC/h4" FAC_LEAD=codex CLAUDE_CONFIG_DIR="$GC/cc4" bash "$H/fac" commands ) > "$GC/o4" 2>&1; g3c=$?
[ "$g3c" = 0 ] && [ ! -e "$GC/cc4" ] && [ ! -e "$GC/h4/.gemini/commands" ]; g3d=$?
[ "$g3b" = 0 ] && [ "$g3d" = 0 ]; g3=$?
ok "fac commands：FAC_LEAD=agy 支持创建并同步 GEMINI_CONFIG_DIR/commands；FAC_LEAD=codex 仍两处均不写" $g3
