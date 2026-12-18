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
# 首次安装后的 GitHub 权限引导：模拟没有 gh / gh 未登录，安装照常成功（退出 0），并提示 gh auth login -s repo
NG="$T/nogh"; rm -rf "$NG"; mkdir -p "$NG"; gr_ifs="$IFS"; IFS=:
for gr_d in $PATH; do
  [ -d "$gr_d" ] || continue
  for gr_f in "$gr_d"/*; do
    gr_n="${gr_f##*/}"; [ "$gr_n" = gh ] && continue
    [ -f "$gr_f" ] && [ -x "$gr_f" ] || continue
    [ -e "$NG/$gr_n" ] && continue
    ln -s "$gr_f" "$NG/$gr_n" 2>/dev/null || :
  done
done
IFS="$gr_ifs"
PATH="$NG" CLAUDE_CONFIG_DIR="$T/cc-nogh" ni > "$T/o" 2>&1; gr_i1=$?
[ "$gr_i1" = 0 ] && has "$(cat "$T/o")" 'gh auth login -s repo' && grep -q '装好了' "$T/o"; gr_i1b=$?
GB="$T/ghbin"; rm -rf "$GB"; mkdir -p "$GB"
cat > "$GB/gh" <<'E'
#!/bin/sh
case "$1" in
  --version) echo "gh version 2.0.0"; exit 0;;
  auth) echo "You are not logged into any GitHub hosts." >&2; exit 1;;
esac
exit 0
E
chmod +x "$GB/gh"
PATH="$GB:$PATH" CLAUDE_CONFIG_DIR="$T/cc-nogh-auth" ni > "$T/o2" 2>&1; gr_i2=$?
[ "$gr_i2" = 0 ] && has "$(cat "$T/o2")" 'gh auth login -s repo' && has "$(cat "$T/o2")" '装好了'; gr_i2b=$?
[ "$gr_i1" = 0 ] && [ "$gr_i1b" = 0 ] && [ "$gr_i2" = 0 ] && [ "$gr_i2b" = 0 ]; ok "首次安装的 GitHub 权限引导：没有 gh 或 gh 未登录都照常装完退出 0，并提示 gh auth login -s repo" $?
kill $op 2>/dev/null; unset CLAUDE_CONFIG_DIR FACTORY_REPO
# 修 bug 直接发正式版，但不许把 beta 上没转正的功能带出去
mkdir -p "$T/rb" "$T/rbin"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp .) | tar -x -C "$T/rb"; cd "$T/rb"; printf '#!/bin/sh\n[ "$1" = run ] && echo '"'"'[{"conclusion":"success"}]'"'"'\nexit 0\n' > "$T/rbin/gh"; chmod +x "$T/rbin/gh"   # run list 回原始清单（一趟 success）：release 把它交给 scripts/ci-ok.py verdict 判
sed 's/^> [0-9][^ ]* ·/> 1.2.3 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.3"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.3\n修\n' > CHANGELOG.md; git init -q; git add -A; git commit -qm a; git init -q --bare "$T/rb.git"; git remote add origin "$T/rb.git"; git push -q origin HEAD:main HEAD:beta
rls() { READY_OK=x README_OK=x PATH="$T/rbin:$PATH" bash scripts/release > "$T/o" 2>&1; }
git checkout -q -b beta; git commit -q --allow-empty -m 新功能; git push -q origin beta; rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 没转正; ok "没转正的功能不会跟着修 bug 发出去" $?
git checkout -q -b hotfix origin/main; git commit -q --allow-empty -m 修; git push -q origin hotfix; rls && [ "$(git ls-remote origin refs/heads/main | cut -f1)" = "$(git rev-parse HEAD)" ]; ok "修 bug 不等测试期，直接发正式版" $?
printf '#!/bin/sh\ncase "$1 $2" in "run "*) echo '"'"'[{"conclusion":"success"}]'"'"';; "repo view") echo me;; "pr list") [ -n "$GH_PRFAIL" ] && exit 1; echo stranger; echo me;; esac\nexit 0\n' > "$T/rbin/gh"
sed 's/^> [0-9][^ ]* ·/> 1.2.4 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.4"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.4\n修\n' > CHANGELOG.md; git commit -qam b; git push -q origin hotfix
rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 贡献者墙; a=$?; GH_PRFAIL=1 rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 查不到; b=$?
for f in README.md README.en.md; do echo '<a href="https://github.com/stranger">' >> $f; done; git commit -qam c; git push -q origin hotfix
mkdir -p _tmp/factory; rlr() { README_OK=x PATH="$T/rbin:$PATH" bash scripts/release > "$T/o" 2>&1; }
printf 'x\t%s\trel\t测试版\n' "$(git rev-parse HEAD)" > _tmp/factory/ready.tsv; rlr; [ $? -ne 0 ] && has "$(cat "$T/o")" 还没放行; d=$?; printf 'x\t%s\trel\n' "$(git rev-parse HEAD)" >> _tmp/factory/ready.tsv
rlr; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "合了别人的 PR、没上贡献者墙不让发；gh 查不了也不让发；上了墙就能发" $?
[ $d = 0 ] && [ $c = 0 ]; ok "按测试版放行的提交不能当正式版发，重新放行以后才能" $?
grep -q 'python3 scripts/ci-ok.py verdict' "$H/scripts/release" && grep -q -- '--json conclusion |' "$H/scripts/release"; jw=$?; jr=""
for c in '"success"' '"","success"' '"cancelled","success"' '"failure","success"' '"success","timed_out"' '"cancelled"' '""' ''; do o="$(printf '%s' "$c" | sed 's/"[a-z_]*"/{"conclusion":&}/g')"; [ "$(echo "[$o]" | python3 "$H/scripts/ci-ok.py" verdict)" = success ] && jr="${jr}1" || jr="${jr}0"; done
[ "$jw" = 0 ] && [ "$jr" = 11100000 ]; ok "同一提交的 CI 绿过一次就认，取消的、没跑完的不碍事；有一趟红的、超时的不认，一趟都没绿的不认（${jr}）" $?
# npx skills add 这类工具会解开软链接、不带 .git
mkdir -p "$T/cp"; (cd "$H" && tar -ch --exclude=.git --exclude=_tmp --exclude=assets .) | tar -x -C "$T/cp"; bash "$T/cp/fac" version | grep -q "^$V" && bash "$T/cp/fac" update | grep -q 'npx skills update'; ok "被别的工具复制安装也能用" $?
