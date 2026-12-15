echo "== 体检和放行"
git init -q "$T/p"; pushd "$T/p" >/dev/null; printf '_tmp/\n' > .gitignore; echo MIT > LICENSE; { echo '[图](没有.png)'; head -c 900 /dev/zero | tr '\0' a; } > README.md
echo '{"name":"p","version":"1.0.0","description":"d","license":"MIT","repository":"x","main":"没有.js"}' > package.json; echo 'x=1' > i.js; git add -A; git commit -qm a
bash "$F" repo > "$T/o"; r=$?; [ $r -ne 0 ] && has "$(cat "$T/o")" '没有.png' && has "$(cat "$T/o")" 'main → 没有.js'; ok "体检查得出死链接和坏入口" $?
echo "k=npm_$(head -c 36 /dev/zero | tr '\0' b)" >> i.js; git commit -qam b; bash "$F" repo > "$T/o"; has "$(cat "$T/o")" '\[密钥\] i.js'; ok "体检查得出密钥" $?
echo 'x=1' > i.js; sed 1d README.md > "$T/r1" && mv "$T/r1" README.md; sed 's/没有.js/i.js/' package.json > "$T/p1" && mv "$T/p1" package.json; git commit -qam c; bash "$F" repo >/dev/null; ok "改好了体检就过" $?
bash "$F" ready > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 还差外人审; ok "没有外人审不放行" $?
mkdir -p _tmp/factory/rel; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：NO' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" "结论是：NO"; ok "外人判 NO 就不放行" $?
FAKE_SAY='**结论：YES**' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; ok "外人判 YES 就放行" $?
has "$(cat "$T/o")" '没做过发版前体验'; ok "没排版本也没做过体验的，放行时提醒一句" $?
echo .factory/ >> .git/info/exclude; mkdir -p .factory; printf '| 版本 | 状态 |\n|---|---|\n| v1 | 在做 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; FAC_NO_TRIAL=急 bash "$F" ready rel >/dev/null 2>&1; [ $? = 0 ] && [ $a -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v1 还没过'; ok "有版本规划的，发版前体验没过不放行" $?
printf '| 版本 | 状态 |\n|---|---|\n| v1 | 已发 |\n| v2 | 没开始，在做准备 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; printf '| v3 | 在做 |\n| v4 | 在做 |\n' >> .factory/versions.md; bash "$F" ready rel > "$T/o2" 2>&1; b=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && has "$(cat "$T/o")" '恰好一版' && has "$(cat "$T/o2")" 'v3 v4'; ok "版本规划里没有或有两版“在做”，都不放行" $?; rm -f .factory/versions.md
mkdir -p .factory/trial; printf '## 这版修\n| 编号 | 状态 |\n|---|---|\n| T1 | 待修 |\n' > .factory/trial/v9.md; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v9'; ok "没有版本规划、做过体验的，体验没过也不放行" $?; rm -rf .factory
echo b >> i.js; git commit -qam d; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 不是现在这个提交; ok "审完又改过要重审" $?; popd >/dev/null
