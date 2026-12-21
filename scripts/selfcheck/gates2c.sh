echo "== 闸门（续·合并）"

legacy_start_ready() {   # 0.14.0 起老项目缺的开工步骤也拦：普通业务夹具照“已经补齐开工”的成熟老项目搭；加 local 参数时登记 .factory 只放本地
  local local_factory="${1:-}"
  bash "$F" init > "$T/legacy-init.out" 2>&1 || { cat "$T/legacy-init.out"; exit 1; }
  mkdir -p .factory
  awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md
  cat > .factory/versions.md <<'E'
# 版本规划：自检夹具

| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 能用 | 1 | 走通 | 在做 |
E
  mkdir -p _tmp/factory/receipts
  grep -qF $'2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0' _tmp/factory/landed.tsv 2>/dev/null || \
    printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0\n' >> _tmp/factory/landed.tsv
  printf 'VERIFIED\t2026-01-02T00:00:00Z\tfactory-legacy-ready\tenga\tv2\t1\thash\tsha\n' > _tmp/factory/receipts/v2-legacy-ready
  if [ "$local_factory" = local ]; then
    cat > .factory/rules.md <<'E'
# 完整测试夹具的工厂规矩

- CI：自检替身，不联网。
- 验收：.agents/skills/verify-ft。
- 分支：main。
- 发版：只测 fac ready 的闸门。
E
    bash "$F" factory local --ack '用户说完整测试夹具的 .factory 只放本地' >> "$T/legacy-init.out" 2>&1 || { cat "$T/legacy-init.out"; exit 1; }
  else
    commit_factory
  fi
  env -u FAC_INTERNAL FAC_ENGINES='enga engb' bash "$F" start > "$T/legacy-start.out" 2>&1 || { cat "$T/legacy-start.out"; exit 1; }   # 真核一遍：M2 缓存和现实证据都留下，fac add 的 gate_mode 才算合规开工
  [ "$local_factory" = local ] || commit_factory   # fac start 的 P1 会补 .factory/config 草稿：开工核完再提交一次，泵派的活不撞“项目配置没进主线”
}
legacy_start_ready

# 这一节自己搭最小状态：factory-x 是 engb 写的，已有一份 VERIFIED 验收和回执；不靠前两节喂状态
printf '{"t":"%s","job":"setup","engine":"engb","role":"作者","br":"factory-x","ver":"%s"}\n' "$(date -u +%FT%TZ)" "自检" >> _tmp/factory/tally.jsonl
mkdir -p _tmp/factory/a1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/a1/brief.md
FAKE_VERDICT=VERIFIED bash "$F" accept a1 enga "$X" 60 >/dev/null 2>&1
bash "$F" receipt "$X" a1 >/dev/null 2>&1
land() { bash "$F" land "$X" 标题 "$T/body" > "$T/o" 2>&1; }
acc() { FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
rcp() { bash "$F" receipt "$X" "$@" > "$T/o" 2>&1; }
echo 0 > _tmp/factory/last-sweep; land; has "$(cat "$T/o")" 园丁门禁; ok "没巡园不合" $?; date +%s > _tmp/factory/last-sweep
FAC_FORGE=github FAKE_MAIN=failure land; has "$(cat "$T/o")" "主线 CI 是红的"; ok "主线红不合" $?
land; has "$(cat "$T/o")" .factory/land; ok "没接代码平台时说清怎么接" $?
printf '#!/usr/bin/env bash\ngit -C "$1" push -q origin "HEAD:main"\n' > .factory/land; chmod +x .factory/land; commit_factory
echo 'FAC_CHECK=false' > .factory/config; commit_factory; land; has "$(cat "$T/o")" 全新检出里没过; ok "全新检出没过不合" $?
echo 'FAC_CHECK=test -f x' > .factory/config; commit_factory; echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep
# 主线往前走一步再变基：改动内容没变，回执仍有效
echo b > b; git add b; git commit -qm b; git push -q origin HEAD:main; git fetch -q
git -C "$X" -c user.name=Ubuntu commit -q --amend --no-edit --reset-author; land; has "$(cat "$T/o")" 署名不对; rcsg=$?; [ $rcsg = 0 ] || { echo "--署名 land out--"; cat "$T/o"; git -C "$X" log --format='%an <%ae>' origin/main..HEAD 2>&1 | head -3; }
ok "机器默认署名不合" $rcsg
git -C "$X" commit -q --amend --no-edit --reset-author; git branch feat/under factory/x; land; has "$(cat "$T/o")" 叠在没合的分支上; ok "叠分支不合" $?; git branch -qD feat/under
(if command -v flock >/dev/null 2>&1; then flock 9; sleep 4; else python3 -c 'import fcntl,time; fcntl.flock(9, fcntl.LOCK_EX); time.sleep(4)'; fi) 9>_tmp/factory/land.lock & sleep 1; land; has "$(cat "$T/o")" 一次只合一件; ok "两件不同时合" $?; wait
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/noop"; cp .factory/land "$T/land"; cp "$T/noop" .factory/land; chmod +x .factory/land; commit_factory; land; has "$(cat "$T/o")" 主线; [ $? = 0 ] && [ -d "$X" ]; ok "嘴上说合了、主线上没有，不收尾" $?; cp "$T/land" .factory/land; commit_factory
git -C "$X" commit -q --allow-empty -m 多一个提交; land; r=$?; git fetch -q; [ $r = 0 ] && git cat-file -e origin/main:x && [ "$(grep -F '合进 main：' "$T/o")" = "合进 main：$(git log -1 --format=%h origin/main) 标题" ]; ok "变基后回执仍有效，合并成功；合完说清合进了什么（主线新提交号和 land 给的标题）" $?
[ "$(git rev-list --count HEAD..origin/main)" = 1 ]; ok "多个提交压成一个" $?
V_="$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$H/SKILL.md" | head -1)"; [ "$(awk -F'\t' -v v="$V_" 'NF==6 && $2==v && $3=="factory-x"' _tmp/factory/landed.tsv | wc -l | tr -d ' ')" = 1 ] && grep -q "\"ver\":\"$V_\"" _tmp/factory/cost.jsonl; ok "派工和合并都记了版本" $?
bash "$F" stats > "$T/o"; grep -q "^$V_" "$T/o" && has "$(cat "$T/o")" 还不稳; ok "stats 按版本出数，样本少会提醒" $?
[ ! -d "$X" ] && ! git rev-parse -q --verify refs/heads/factory/x >/dev/null; ok "合完删工作树和分支" $?
mk y two; X="$T/r/_tmp/wt-y"; FAC_AUTHOR=主会话 acc VERIFIED enga; rcp a1; ok "说明作者是谁后能验" $?
sed 's/^/    /' "$X/y" > "$X/y.tmp" && mv "$X/y.tmp" "$X/y"; git -C "$X" commit -qam indent; rcp a1; has "$(cat "$T/o")" 改动变过; ok "只改缩进也要重验" $?
# 验收后又改了几行：land 指到短验收；短验收只带上次 VERIFIED 到现在的差异，VERIFIED 自动给现在这份改动开回执、能合（负向核对：不注入差异或不自动开回执，红）
land; lrc=$?; has "$(cat "$T/o")" --short; lq=$?
YS="$X"; mk sh sh; X="$T/r/_tmp/wt-sh"; FAC_AUTHOR=主会话 acc VERIFIED enga
echo more >> "$X/sh"; git -C "$X" commit -qam more
mkdir -p _tmp/factory/asht; cp _tmp/factory/a1/brief.md _tmp/factory/asht/brief.md
FAC_AUTHOR=主会话 FAKE_VERDICT=VERIFIED bash "$F" accept asht enga "$X" 60 --short > "$T/o" 2>&1; a=$?; oa="$(cat "$T/o")"
grep -q '^## 短验收：只验上次 VERIFIED 以后改的几行' _tmp/factory/asht/out-enga/got.md && grep -q '^+more' _tmp/factory/asht/out-enga/got.md && grep -q '证据在 .*evidence-' _tmp/factory/asht/out-enga/got.md; b=$?
land; c=$?; date +%s > _tmp/factory/last-sweep; X="$YS"
[ $lrc -ne 0 ] && [ $lq = 0 ] && [ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && has "$oa" '短验收 VERIFIED，已记现在这份改动的回执' && [ ! -d _tmp/wt-sh ] && [ -d "$X" ]; r=$?
[ $r = 0 ] || { echo "--短验收 $lrc/$a/$b/$c--"; cat "$T/o"; }
ok "VERIFIED 后只改几行：land 提示短验收；短验收带差异和上次证据，VERIFIED 自动开回执并能合" $r
# 短验收自动开回执也认证据：这轮 VERIFIED 没留证据就不开（负向核对：不查证据数，这份会开出回执，红）
mk sev sev; mkdir -p _tmp/factory/asev; cp _tmp/factory/a1/brief.md _tmp/factory/asev/brief.md
FAC_AUTHOR=主会话 FAKE_VERDICT=VERIFIED bash "$F" accept asev enga _tmp/wt-sev 60 >/dev/null 2>&1
echo more >> _tmp/wt-sev/sev; git -C _tmp/wt-sev commit -qam more
mkdir -p _tmp/factory/asev2; cp _tmp/factory/a1/brief.md _tmp/factory/asev2/brief.md
nr=$(ls _tmp/factory/receipts/v2-* 2>/dev/null | wc -l | tr -d ' ')
FAC_AUTHOR=主会话 FAKE_NOEV=1 FAKE_VERDICT=VERIFIED bash "$F" accept asev2 enga _tmp/wt-sev 60 --short > "$T/o" 2>&1; a=$?; oa="$(cat "$T/o")"
nr2=$(ls _tmp/factory/receipts/v2-* 2>/dev/null | wc -l | tr -d ' ')
[ $a = 0 ] && has "$oa" '没留下证据，回执没开' && [ "$nr2" = "$nr" ]; r=$?
ok "短验收 VERIFIED 没留证据：不自动开回执" $r
git worktree remove --force _tmp/wt-sev 2>/dev/null; git branch -qD factory/sev 2>/dev/null; rm -rf _tmp/factory/asev _tmp/factory/asev2
# 上次不是 VERIFIED、或根本没验过：不许走短验收（负向核对：accept_last 不看结论，这两条会派出去，红）
mk sn sn; mkdir -p _tmp/factory/asn; cp _tmp/factory/a1/brief.md _tmp/factory/asn/brief.md
FAC_AUTHOR=主会话 FAKE_VERDICT=NOT_VERIFIED bash "$F" accept asn enga _tmp/wt-sn 60 >/dev/null 2>&1
echo more >> _tmp/wt-sn/sn; git -C _tmp/wt-sn commit -qam more
mkdir -p _tmp/factory/asn2; cp _tmp/factory/a1/brief.md _tmp/factory/asn2/brief.md
FAC_AUTHOR=主会话 FAKE_VERDICT=VERIFIED bash "$F" accept asn2 enga _tmp/wt-sn 60 --short > "$T/o" 2>&1; a=$?; oa="$(cat "$T/o")"
mk snv snv; mkdir -p _tmp/factory/asn0; cp _tmp/factory/a1/brief.md _tmp/factory/asn0/brief.md
FAC_AUTHOR=主会话 FAKE_VERDICT=VERIFIED bash "$F" accept asn0 enga _tmp/wt-snv 60 --short > "$T/o" 2>&1; b=$?; ob="$(cat "$T/o")"
[ $a = 2 ] && [ $b = 2 ] && has "$oa" '上一次验收是 NOT_VERIFIED，不是 VERIFIED' && has "$ob" '上次没有验收记录' && [ ! -e _tmp/factory/asn2/accept.tsv ] && [ ! -e _tmp/factory/asn0/accept.tsv ]; r=$?
ok "上次不是 VERIFIED、或没验过的分支走不了短验收" $r
for x in sn snv; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; rm -rf _tmp/factory/asn _tmp/factory/asn2 _tmp/factory/asn0
# 叠在没合的分支上验过：下面那条压成一个提交合了、这条搬到新主线，内容一字没变，回执照开；搬完又改了一个字，照样要重验（负向核对：拿掉 same_moved，前一条说改动变过，红）
XO="$X"; mk st0 底下那条; mk st 上面这条; X="$T/r/_tmp/wt-st"; git -C "$X" rebase -q factory/st0; FAC_AUTHOR=主会话 acc VERIFIED enga
c="$(git commit-tree "$(git merge-tree --write-tree origin/main factory/st0)" -p origin/main -m 压成一个)"; git push -q origin "$c:main"; git fetch -q; git -C "$X" rebase -q --onto origin/main factory/st0; rcp a1; a=$?; [ $a = 0 ] || cat "$T/o"
echo 改 >> "$X/st"; git -C "$X" commit -qam 改一个字; rcp a1; has "$(cat "$T/o")" 改动变过; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "叠着验过的，下面那条合了、搬到新主线内容没变，回执照开；改了一个字就要重验（${a}${b}）" $?
git worktree remove --force _tmp/wt-st; git branch -qD factory/st
# 两条改到同一处（上面那条接着改下面那条新加的文件），下面那条合了、主线又多了别的：三方合并报冲突，也要认得出没变过（负向核对：same_moved 只留三方合并那一句，说改动变过，红）
m0="$(git rev-parse origin/main)"; mk st1 又一条底下的; mk st 上面这条; X="$T/r/_tmp/wt-st"; git -C "$X" rebase -q factory/st1; echo 接着改 >> "$X/st1"; git -C "$X" commit -qam 接着改; FAC_AUTHOR=主会话 acc VERIFIED enga
c="$(git commit-tree "$(git merge-tree --write-tree origin/main factory/st1)" -p origin/main -m 压成一个)"; git push -q origin "$c:main"; mk st2 不相干的; git push -q origin factory/st2:main; git fetch -q; git -C "$X" rebase -q --onto origin/main factory/st1; rcp a1; a=$?; [ $a = 0 ] || cat "$T/o"
echo 改 >> "$X/st1"; git -C "$X" commit -qam 改一个字; rcp a1; has "$(cat "$T/o")" 改动变过; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "上下两条改到同一处的，下面那条合了以后回执也照开；改了一个字就要重验（${a}${b}）" $?
git push -qf origin "$m0:main"; git fetch -q   # 主线退回去：多推的提交会让后面碰上园丁门禁的个数
for x in st st0 st1 st2; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; X="$XO"
rcp --user 我用过了可以; ok "用户本人验过也算" $?
FAKE_SAY='结论：NO' bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; land; has "$(cat "$T/o")" '审查判的是 NO'; ok "审查判 NO，没改就不合" $?
echo x >> "$X/y"; git -C "$X" commit -qam x; land; ! has "$(cat "$T/o")" '审查判的是 NO'; ok "审查判 NO，改过就不拦" $?; git -C "$X" reset -q --hard HEAD~1
grep -q 审查守则 _tmp/factory/j1/out-engb/got.md; ok "审查人拿到守则" $?
# 审查任务书里行首的“轮次：”只有一行，就是 fac 写的真令牌，说明文字紧跟在它后面：守则报告示例里那一行排在真令牌前面，工人容易照抄示例
# （负向核对：把示例那一行加回 review.md，就不止一行，红）
g="_tmp/factory/j1/out-engb/got.md"; [ "$(grep -c '^轮次：' "$g")" = 1 ] && [ "$(sed -n 's/^轮次：//p' "$g")" = "$(cat _tmp/factory/j1/round)" ] && grep -A1 '^轮次：' "$g" | sed -n '2p' | grep -q '报告第一行照抄上面的'; ok "审查任务书里行首的“轮次：”只有 fac 写的那一行真令牌，说明文字在它后面" $?
FAKE_SAY='结论：YES' bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; cp _tmp/factory/last-sweep "$T/ls"; echo 0 > _tmp/factory/last-sweep; FAC_URGENT=用户付不了款 land; a=$?; b="$(cat "$T/o")"; cp "$T/ls" _tmp/factory/last-sweep; ! has "$b" '审查判的是' && has "$b" 急修 && ! has "$b" 园丁门禁 && grep -q 急：用户付不了款 _tmp/factory/bypass.tsv; ok "急修免巡园，留记录" $?
bash "$F" gates > "$T/o"; grep -qE $'^验收\t[1-9]' "$T/o" && grep -qE $'^巡园\t(1\t0\t1|1\t1\t1|2\t1\t1)' "$T/o"; ok "每道闸的拦截和绕过都算得出" $?
mk y three; X="$T/r/_tmp/wt-y"; rcp --user 又用过了可以; echo more >> "$X/y"; git -C "$X" commit -qam more; land; has "$(cat "$T/o")" 没有验收回执; ok "改了内容回执作废" $?
mkdir -p "$T/v/features"; V="$H/scripts/verify-check.sh"; printf -- '---\nname: v\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 替身盖不住的\nx\n' > "$T/v/SKILL.md"; printf '[a](a.md)\n' > "$T/v/features/README.md"; printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > "$T/v/features/a.md"
bash "$V" "$T/v" >/dev/null; [ $? -ne 0 ]; ok "验收 skill 缺节查得出" $?
echo '## 收尾' >> "$T/v/SKILL.md"; bash "$V" "$T/v" >/dev/null && bad=1; echo 只关自己起的 >> "$T/v/SKILL.md"; bash "$V" "$T/v" >/dev/null; a=$?; printf '## 子功能\n## 怎么到这里\n## 怎么操作\n## 容易看错的地方\n' > "$T/v/features/b.md"; echo '[b](b.md)' >> "$T/v/features/README.md"; bash "$V" "$T/v" >/dev/null; b=$?; rm "$T/v/features/b.md"; sed '$d' "$T/v/features/README.md" > "$T/s" && cp "$T/s" "$T/v/features/README.md"
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\n### 操作步骤\n### 网页入口\n点下单\n## 容易看错的地方\nx\n' > "$T/v/features/a.md"; bash "$V" "$T/v" >/dev/null; c=$?
[ $a = 0 ] && [ $b -ne 0 ] && [ $c = 0 ]; ok "验收 skill 齐了放行；只有标题没内容的空壳不放；按入口分小标题写的算写了" $?

# 范围清单棘轮：land 只看本分支相对主线新加的 .md 行；命中就拦，写理由才合并进 bypass.tsv
# （负向核对：land_item 不调 scope_gate，第一次就合上，前半红；扫整份文件而不是新增行，后面的棘轮用例红；FAC_SCOPE_OK 不记账，后半红）
mcnt() { git fetch -q; git rev-list --count origin/main; }
sl() { local xw="$T/r/_tmp/wt-$1"; echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; bash "$F" land "$xw" 标题 "$T/body" > "$T/o" 2>&1; }
mk sc1 sc1; W="$T/r/_tmp/wt-sc1"; printf '# 说明\n\n本版不做：后台\n' > "$W/note.md"; git -C "$W" add note.md; git -C "$W" commit -qm 范围说法
bash "$F" receipt wt-sc1 --user 看过了 >/dev/null; q=$?
n0=$(mcnt); sl sc1; a=$?; r="$(cat "$T/o")"; has "$r" 'note.md:3' && has "$r" '本版不做：后台' && has "$r" '范围只写在' && has "$r" '这里放链接'; b=$?; n1=$(mcnt)
FAC_SCOPE_OK=用户确认保留 sl sc1; c=$?; n2=$(mcnt); grep -q $'\t范围清单\tfactory-sc1\t用户确认保留$' _tmp/factory/bypass.tsv; d=$?
[ $q = 0 ] && [ $a -ne 0 ] && [ $b = 0 ] && [ "$n1" = "$n0" ] && [ $c = 0 ] && [ "$n2" = $((n0+1)) ] && [ $d = 0 ] && [ ! -d "$W" ]; ok "land 拦新增的范围清单说法，列出文件行号和原文；FAC_SCOPE_OK 放行并记账（${a}${b}${c}${d}，主线 ${n0}/${n1}/${n2}）" $?
# 只认写成清单的：列表项、行首词带冒号、表格格、标题，和这类标题下面的列表项；句子中间顺口带到的、“下一版本号”不算（负向核对：词表改回裸子串匹配，这条红）
SS="$T/ss"; git init -q "$SS"; cat > "$SS/a.md" <<'SSE'
修完随下一版发出去。
版本号：下一版本号由 release 算。
- 排进下一版再说
- 下一版做登录
本版不做：导出
| 后置 | 报表 |
## 本版不做
- 导出报表
普通一段话。
SSE
git -C "$SS" add a.md; r="$(python3 "$H/scripts/scope-scan.py" --root "$SS" --scope-file "$SS/none.md" --tree | cut -f1 | cut -d: -f2 | tr '\n' ' ')"
[ "$r" = "4 5 6 7 8 " ]; ok "范围清单只认写成清单的行，正常叙述不拦（命中 ${r}）" $?
# 放行规则：范围表本身（这里是 FAC_SCOPE 指到的共享表）、CHANGELOG.md、.factory 台账、行里或所在小节标题带“历史”的
# （负向核对：豁免名单漏一类，这一类所在的这一件就合不上，红）
printf '# 共享范围\n' > scope-table.md
mk sc2 sc2; W="$T/r/_tmp/wt-sc2"
cat > "$W/CHANGELOG.md" <<'E'
# 变更

## 下一版

- 记一下
E
cat > "$W/scope-table.md" <<'E'
# 共享范围

本版不做：写在这里是允许的
E
cat > "$W/history.md" <<'E'
# 记录

## 历史

后置：以前就是这样写
E
cat > "$W/inline.md" <<'E'
# 说明

这一行是历史：next release 只作记录
E
mkdir -p "$W/.factory"; cat > "$W/.factory/weeds.md" <<'E'
# 台账

deferred：旧台账
E
git -C "$W" add CHANGELOG.md scope-table.md history.md inline.md .factory/weeds.md; git -C "$W" commit -qm 放行规则
bash "$F" receipt wt-sc2 --user 看过了 >/dev/null; q=$?
n0=$(mcnt); FAC_SCOPE=scope-table.md sl sc2; a=$?; r="$(cat "$T/o")"; n1=$(mcnt); rm -f scope-table.md; git rebase -q origin/main; rb=$?
[ $q = 0 ] && [ $a = 0 ] && [ "$n1" = $((n0+1)) ] && [ $rb = 0 ] && ! has "$r" '范围清单'; ok "land 放行范围表、CHANGELOG、.factory 台账、行内和历史小节里的范围说法" $?
# 棘轮：主线上本来有的范围说法不拦；这次只加一行普通说明，照合
mk sc3 sc3; W="$T/r/_tmp/wt-sc3"; printf '补充说明\n' >> "$W/note.md"; git -C "$W" add note.md; git -C "$W" commit -qm 补充说明
bash "$F" receipt wt-sc3 --user 看过了 >/dev/null; q=$?
n0=$(mcnt); sl sc3; a=$?; n1=$(mcnt)
[ $q = 0 ] && [ $a = 0 ] && [ "$n1" = $((n0+1)) ]; ok "land 棘轮：老文档里本来就有的范围说法不拦，只查这次新增行" $?
# fac health 用同一套放行规则扫全仓库跟踪的 .md，列条数和前 5 处，只报告不改退出码
# （负向核对：health 不调 scope_health，条数行没有，红；只扫 diff 不扫全仓库，两处都列不出来，红；把结果接进 bad，退出码变非 0，红）
bash "$F" health > "$T/hscope" 2>&1; a=$?; hs="$(cat "$T/hscope")"; has "$hs" '范围清单说法：全仓库 2 处' && has "$hs" 'note.md:3' && has "$hs" 'scope-table.md:3'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "fac health 列出全仓库范围清单说法的条数和位置，只报告不改退出码" $?


# 11. 完整测试：scripts/fulltest.py 与 fac fulltest/check/status；fac ready 正式大版本硬闸
# （负向核对：缺验收 skill 不拦、UI 缺账户不拦、四维缺/不过 不降级、ready 不看 fulltest.tsv、--beta 拦都是红）
FT="$T/ft"; FTO="$T/ft.git"; git init -q --bare "$FTO"; git clone -q "$FTO" "$FT" 2>/dev/null; cd "$FT" || exit 2
printf '_tmp/\n.factory/\n' > .gitignore
echo MIT > LICENSE
python3 -c 'print("说明 " * 100)' > README.md
printf 'x=1\n' > i.js
printf '{"name":"ft","version":"1.0.0","description":"d","license":"MIT","repository":"x","main":"i.js"}\n' > package.json
mkdir -p .agents/skills/verify-ft/features
printf -- '---\nname: verify-ft\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-ft/SKILL.md
printf '# 功能地图\n- [流程](flow.md)\n- [别的](other.md)\n' > .agents/skills/verify-ft/features/README.md
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-ft/features/flow.md
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-ft/features/other.md
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
legacy_start_ready local

# 11a0. --help 只列对外子命令 check/status（与 SKILL.md 一致），不公开内部 gate；gate --help 照旧可用
fth="$(bash "$F" fulltest --help 2>&1)"; ft_h=$?; ftg="$(bash "$F" fulltest gate --help 2>&1)"; ft_g=$?
[ "$ft_h" = 0 ] && has "$fth" 'check' && has "$fth" 'status' && ! has "$fth" 'gate' && [ "$ft_g" = 0 ] && has "$ftg" '--sha'; ft_r=$?
ok "完整测试 --help：只列对外子命令 check/status（与 SKILL.md 一致），不公开内部 gate；fac fulltest gate --help 照旧可用" $ft_r

# 11a. 缺验收 skill：非 0 拦下，提示先 fac verifier，不写任务书
FTN="$T/ftn"; mkdir -p "$FTN"; git -C "$FTN" init -q; cd "$FTN" || exit 2
o="$(bash "$F" fulltest --account tester@example.invalid --dry-run 2>&1)"; ft_a=$?
[ "$ft_a" -ne 0 ] && has "$o" '缺项目验收 skill' && has "$o" 'fac verifier' && [ ! -e _tmp/factory/fulltest/brief.md ]; ft_r=$?
ok "完整测试：缺验收 skill 时 fac fulltest 非 0 拦下并提示先 fac verifier（rc=${ft_a}）" $ft_r

# 11b. 有界面项目缺测试账户拦下；提供 --account 后 --dry-run 生成含全部地图、四维、账户、全量标记的任务书且不入队
cd "$FT" || exit 2; mkdir -p .factory; printf 'FAC_UI=yes\n' > .factory/config
o="$(bash "$F" fulltest --dry-run --ver 1.0.0 2>&1)"; ft_a=$?
[ "$ft_a" -ne 0 ] && has "$o" '缺测试账户' && has "$o" 'FAC_TEST_ACCOUNT'; ft_b=$?
o="$(bash "$F" fulltest --dry-run --ver 1.0.0 --account tester@example.invalid 2>&1)"; ft_c=$?
FTB="$FT/_tmp/factory/fulltest/brief.md"; ft_bf="$(cat "$FTB" 2>/dev/null)"
has "$ft_bf" 'FAC_INCR_ACCEPT=off' && has "$ft_bf" '.agents/skills/verify-ft/SKILL.md' && has "$ft_bf" 'features/README.md' && has "$ft_bf" 'features/flow.md' && has "$ft_bf" 'features/other.md' && has "$ft_bf" '能通：' && has "$ft_bf" '能用：' && has "$ft_bf" '好用：' && has "$ft_bf" '好看：' && has "$ft_bf" 'tester@example.invalid' && has "$ft_bf" '1.0.0' && [ ! -e .factory/queue/fulltest ]; ft_d=$?
# 纯 CLI 项目（FAC_UI=no）缺账户时允许本地临时夹具
printf 'FAC_UI=no\n' > .factory/config
o="$(bash "$F" fulltest --dry-run --ver 1.0.0 2>&1)"; ft_e=$?
has "$(cat "$FTB")" '本地临时夹具'; ft_f=$?
printf 'FAC_UI=yes\n' > .factory/config
[ "$ft_a" -ne 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" = 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" = 0 ] && [ "$ft_f" = 0 ]; ft_r=$?
[ $ft_r = 0 ] || { echo "--fulltest dry-run a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f--"; printf '%s\n' "$o"; [ -f "$FTB" ] && head -30 "$FTB"; }
ok "完整测试：有界面项目缺测试账户拦下，提供 --account 后 --dry-run 生成含全部地图/四维/账户/FAC_INCR_ACCEPT=off 的任务书且不入队；FAC_UI=no 可用本地临时夹具" $ft_r

# 11c. check 机器核四维：全过+体检 0+令牌+证据才 VERIFIED 进 fulltest.tsv；缺一维或一维不过降级拒收 VERIFIED
FTE="$T/ft-ev"; mkdir -p "$FTE"; echo 截图 > "$FTE/1.txt"
cat > "$FTE/verdict" <<'E'
VERIFIED
轮次：tok-ft
体检：0
能通：过，主流程走通
能用：过，事项办成
好用：过，提示清楚
好看：过，排版清楚
E
o="$(bash "$F" fulltest check "$FTE" --round tok-ft --ver 1.0.0 --account tester@example.invalid --engine engb --record 2>&1)"; ft_a=$?
FTT="$FT/_tmp/factory/fulltest.tsv"; ft_tsv="$(cat "$FTT" 2>/dev/null)"
has "$o" '完整测试核验：VERIFIED' && [ "$ft_a" = 0 ] && [ -s "$FTT" ] && [ "$(awk -F'\t' 'END{print NF}' "$FTT")" = 8 ] && grep -qF 'VERIFIED	能通=过;能用=过;好用=过;好看=过	tester@example.invalid' "$FTT" && grep -qF "$FTE" "$FTT"; ft_b=$?
FTM="$T/ft-ev-miss"; mkdir -p "$FTM"; echo 证据 > "$FTM/1.txt"
cat > "$FTM/verdict" <<'E'
VERIFIED
轮次：tok-ft
体检：0
能通：过
能用：过
好用：过
E
o="$(bash "$F" fulltest check "$FTM" --round tok-ft 2>&1)"; ft_c=$?
has "$o" '四维缺 好看' && ! has "$o" '完整测试核验：VERIFIED'; ft_d=$?
FTX="$T/ft-ev-fail"; mkdir -p "$FTX"; echo 证据 > "$FTX/1.txt"
cat > "$FTX/verdict" <<'E'
VERIFIED
轮次：tok-ft
体检：0
能通：不过，点进去就报错
能用：过
好用：过
好看：过
E
o="$(bash "$F" fulltest check "$FTX" --round tok-ft 2>&1)"; ft_e=$?
has "$o" '完整测试核验：NOT_VERIFIED' && has "$o" '能通' && ! has "$o" '完整测试核验：VERIFIED'; ft_f=$?
# status 看当前提交/版本结果（JSON 合法、四维、账号、证据目录）
FTS="$T/ft-status.json"
bash "$F" fulltest status --sha "$(git rev-parse HEAD)" --json > "$FTS" 2>&1; ft_g=$?
python3 - "$FTS" "$FTE" <<'PYFT'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["passed"] is True and d["verdict"] == "VERIFIED", d
assert all(d["dims"][k] == "过" for k in ("能通", "能用", "好用", "好看")), d
assert d["account"] == "tester@example.invalid" and d["evidence_dir"] == sys.argv[2], d
PYFT
ft_h=$?
[ "$ft_a" = 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" -ne 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" -ne 0 ] && [ "$ft_f" = 0 ] && [ "$ft_g" = 0 ] && [ "$ft_h" = 0 ]; ft_r=$?
[ $ft_r = 0 ] || { echo "--fulltest check a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f g=$ft_g h=$ft_h--"; cat "$FTT" 2>/dev/null; cat "$FTS" 2>/dev/null; }
ok "完整测试 check：四维全过+体检0+令牌+证据记 VERIFIED 进 fulltest.tsv；缺一维降级 INCONCLUSIVE、一维不过降级 NOT_VERIFIED；status --json 结果齐" $ft_r

# 11d. fac ready 正式大版本硬闸：无 VERIFIED 拦截、--beta 只提醒、FAC_NO_FULLTEST 不拦并记 bypass.tsv、有记录放行
mkdir -p _tmp/factory/rel _tmp/factory/trial .factory/trial
printf '| 版本 | 状态 |\n|---|---|\n| 2.0.0 | 在做 |\n' > .factory/versions.md
printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：YES' FAC_NO_QUEUE=1 bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1
rm -f "$FTT"
o="$(bash "$F" ready rel 2>&1)"; ft_a=$?
has "$o" '完整测试' && has "$o" 'fac fulltest' && [ "$ft_a" -ne 0 ]; ft_b=$?
o="$(bash "$F" ready rel --beta 2>&1)"; ft_c=$?
has "$o" '转正式版前要补：完整测试（fac fulltest）' && [ "$ft_c" = 0 ]; ft_d=$?
o="$(FAC_NO_FULLTEST=先跳过完整测试 bash "$F" ready rel 2>&1)"; ft_e=$?
grep -qF '完整测试' _tmp/factory/bypass.tsv && grep -qF '先跳过完整测试' _tmp/factory/bypass.tsv; ft_f=$?
cat > .factory/trial/2.0.0.md <<'E'
## 走的人
住户
## 这版修
| 编号 | 在哪一步、看到什么 | 类别 | 级别 | 来源 | 状态 |
|---|---|---|---|---|---|
| T1 | 看到 | 逻辑 | 中 | 住户#1 | 复验过 |
## 以后修
无
## 要用户定
无
## 核实过不修
无
## 告诉用户
12-18 说过了
E
bash "$F" fulltest check "$FTE" --round tok-ft --ver 2.0.0 --account tester@example.invalid --engine engb --record >/dev/null 2>&1
o="$(bash "$F" ready rel 2>&1)"; ft_g=$?
has "$o" '放行：' && [ "$ft_g" = 0 ]; ft_h=$?
[ "$ft_a" -ne 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" = 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" -ne 0 ] && [ "$ft_f" = 0 ] && [ "$ft_g" = 0 ] && [ "$ft_h" = 0 ]; ft_r=$?
[ $ft_r = 0 ] || { echo "--fulltest ready a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f g=$ft_g h=$ft_h--"; printf '%s\n' "$o"; cat _tmp/factory/bypass.tsv 2>/dev/null; }
ok "完整测试接 fac ready：正式大版本无记录拦下，--beta 只提醒不拦，FAC_NO_FULLTEST 绕闸记 bypass.tsv，记录 VERIFIED 后放行" $ft_r


# 12. 返工回归：F1 完整测试任务书动态段写真实轮次令牌，端到端走通生成→派工→verdict→check VERIFIED→ready 放行
cd "$FT" || exit 2
echo e2e >> i.js; git add i.js; git commit -qm "完整测试端到端"
H2="$(git rev-parse HEAD)"
printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$H2" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：YES' FAC_NO_QUEUE=1 bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1
printf 'FAC_UI=yes\n' > .factory/config; mkdir -p _tmp/factory
o="$(bash "$F" fulltest --ver 2.0.0 --account tester@example.invalid 2>&1)"; ft_a=$?
FTB2="$FT/_tmp/factory/fulltest/brief.md"; [ -s "$FTB2" ]; ft_b=$?
FVD=$'VERIFIED\n能通：过，主流程走通\n能用：过，事项办成\n好用：过，提示清楚\n好看：过，排版清楚'
o2="$(FAKE_VERDICT="$FVD" bash "$F" run engb fulltest "$FT" 60 调研 2>&1)"; ft_c=$?
FTRT="$(cat _tmp/factory/fulltest/round 2>/dev/null)"
grep -qxF "轮次：$FTRT" _tmp/factory/fulltest/brief.run.md 2>/dev/null && grep -qE '^轮次：r[0-9]+-' _tmp/factory/fulltest/brief.run.md && [ -n "$FTRT" ] && grep -qxF "轮次：$FTRT" _tmp/evidence/verdict 2>/dev/null; ft_d=$?
o3="$(bash "$F" fulltest check _tmp/evidence --round "$FTRT" --account tester@example.invalid --ver 2.0.0 --engine engb --record 2>&1)"; ft_e=$?
o4="$(bash "$F" ready rel 2>&1)"; ft_f=$?
has "$o3" '完整测试核验：VERIFIED' && has "$o4" '放行：'; ft_g=$?
[ "$ft_a" = 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" = 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" = 0 ] && [ "$ft_f" = 0 ] && [ "$ft_g" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F1 ft_a=$ft_a ft_b=$ft_b ft_c=$ft_c ft_d=$ft_d ft_e=$ft_e ft_f=$ft_f ft_g=$ft_g--"; printf '%s\n' "$o" "$o2" "$o3" "$o4"; [ -f _tmp/factory/fulltest/brief.run.md ] && grep -n '^轮次：' _tmp/factory/fulltest/brief.run.md; cat _tmp/evidence/verdict 2>/dev/null; }
ok "完整测试 F1：fac fulltest 生成任务书→fac run 派工出的 brief.run.md 含真实轮次令牌→工人写 verdict→check --record 判 VERIFIED→fac ready 放行（${FTRT}）" $r


# 13. 返工回归 F2：同一提交先记 VERIFIED、再记 NOT_VERIFIED，status 和 fac ready 都按最新一条拦下
FTNV="$T/ft-ev-nv"; mkdir -p "$FTNV"; echo 证据 > "$FTNV/1.txt"
cat > "$FTNV/verdict" <<'E'
NOT_VERIFIED
轮次：tok-ftnv
体检：0
测试账户：tester@example.invalid
能通：过
能用：过
好用：过
好看：过
E
grep -qE $'\tVERIFIED\t' _tmp/factory/fulltest.tsv; ft_v=$?
o="$(bash "$F" fulltest check "$FTNV" --round tok-ftnv --ver 2.0.0 --account tester@example.invalid --engine engb --record 2>&1)"; ft_a=$?
o2="$(bash "$F" fulltest status --sha "$H2" --json 2>&1)"; ft_b=$?
python3 - "$o2" <<'PYF2'
import json, sys
d = json.loads(sys.argv[1])
assert d["passed"] is False and d["verdict"] == "NOT_VERIFIED", d
PYF2
ft_c=$?
o3="$(bash "$F" ready rel 2>&1)"; ft_d=$?
bash "$F" fulltest gate --sha "$H2" >/dev/null 2>&1; ft_e=$?
has "$o3" '完整测试' && has "$o3" 'NOT_VERIFIED' && has "$o" 'NOT_VERIFIED'; ft_f=$?
[ "$ft_v" = 0 ] && [ "$ft_a" = 1 ] && [ "$ft_b" = 1 ] && [ "$ft_c" = 0 ] && [ "$ft_d" -ne 0 ] && [ "$ft_e" -ne 0 ] && [ "$ft_f" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F2 v=$ft_v a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f--"; printf '%s\n' "$o" "$o2" "$o3"; }
ok "完整测试 F2：同一提交历史有 VERIFIED 后最新一条是 NOT_VERIFIED，status 与 fac ready/gate 一致拦下" $r


# 14. 返工回归 F3：模板原文四行“过/不过”（含空格写法）放进 verdict，四维全部无效、拒收 VERIFIED
FTPL="$T/ft-ev-pl"; mkdir -p "$FTPL"; echo 证据 > "$FTPL/1.txt"
cat > "$FTPL/verdict" <<'E'
VERIFIED
轮次：tok-ftpl
体检：0
测试账户：tester@example.invalid
能通：过/不过 + 简要证据（主流程从头到尾走通，入口和关键操作都能到）
能用：过 / 不过 + 简要证据（按真实场景把功能真正办成，数据/副作用正确）
好用：过/不过 + 简要证据（提示、错误处理、边界和手滑用法是否顺手，不迷路）
好看：过/不过 + 简要证据（界面核布局、文字、空态/错态，截图留证）
E
o="$(bash "$F" fulltest check "$FTPL" --round tok-ftpl --ver 2.0.0 --account tester@example.invalid 2>&1)"; ft_a=$?
has "$o" '四维缺 能通、能用、好用、好看' && ! has "$o" '完整测试核验：VERIFIED'; ft_b=$?
[ "$ft_a" -ne 0 ] && [ "$ft_b" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F3 a=$ft_a b=$ft_b--"; printf '%s\n' "$o"; }
ok "完整测试 F3：模板原文“过/不过”和“过 / 不过”不会被判成过，四维全无效并拒收 VERIFIED" $r


# 15. 返工回归 F4：linked worktree 里跑 fac fulltest/check --record/status 与主检出共用同一份 fulltest/ 和 fulltest.tsv
git push -q origin HEAD:main; git fetch -q
FTW="$T/ft-wt"; git worktree add -q --detach "$FTW" HEAD
rm -f "$FT/_tmp/factory/fulltest/brief.md"
( cd "$FTW" && bash "$F" fulltest --dry-run --ver 2.0.0 --account tester@example.invalid >"$T/o" 2>&1 ); ft_a=$?
[ -s "$FT/_tmp/factory/fulltest/brief.md" ] && [ ! -e "$FTW/_tmp/factory/fulltest/brief.md" ]; ft_b=$?
FTEW="$T/ft-ev-wt"; mkdir -p "$FTEW"; echo 证据 > "$FTEW/1.txt"
cat > "$FTEW/verdict" <<'E'
VERIFIED
轮次：tok-ftwt
体检：0
测试账户：tester@example.invalid
能通：过
能用：过
好用：过
好看：过
E
( cd "$FTW" && bash "$F" fulltest check "$FTEW" --round tok-ftwt --ver 2.0.0 --account tester@example.invalid --engine engb --record >"$T/o2" 2>&1 ); ft_c=$?
grep -qF "$FTEW" "$FT/_tmp/factory/fulltest.tsv" && [ ! -e "$FTW/_tmp/factory/fulltest.tsv" ]; ft_d=$?
( cd "$FTW" && bash "$F" fulltest status --sha "$H2" --json >"$T/wt-status.json" 2>&1 ); ft_e=$?
python3 - "$T/wt-status.json" "$FTEW" <<'PYF4'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["passed"] is True and d["evidence_dir"] == sys.argv[2], d
PYF4
ft_f=$?
( cd "$FTW" && bash "$F" ready rel >"$T/o3" 2>&1 ); ft_g=$?
has "$(cat "$T/o3")" '放行：'; ft_h=$?
git worktree remove --force "$FTW" >/dev/null 2>&1
[ "$ft_a" = 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" = 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" = 0 ] && [ "$ft_f" = 0 ] && [ "$ft_g" = 0 ] && [ "$ft_h" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F4 a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f g=$ft_g h=$ft_h--"; printf '%s\n' "$(cat "$T/o" 2>/dev/null)" "$(cat "$T/o2" 2>/dev/null)" "$(cat "$T/o3" 2>/dev/null)"; cat "$T/wt-status.json" 2>/dev/null; }
ok "完整测试 F4：linked worktree 执行 fac fulltest/check --record/status 与主检出共用同一份任务书目录和 fulltest.tsv，fac ready 也认" $r


# 16. 返工回归 F5：有界面项目缺有效测试账户（空值/<...> 占位）拒收 VERIFIED；支持 --account、verdict 的 测试账户： 行、FAC_TEST_ACCOUNT；gate/status 核账户非空
F5A="$T/ft-f5a"; mkdir -p "$F5A"; echo 证据 > "$F5A/1.txt"
cat > "$F5A/verdict" <<'E'
VERIFIED
轮次：tok-f5a
体检：0
能通：过
能用：过
好用：过
好看：过
E
o="$(FAC_TEST_ACCOUNT= bash "$F" fulltest check "$F5A" --round tok-f5a --ver 2.0.0 2>&1)"; ft_a=$?
has "$o" '测试账户' && ! has "$o" '完整测试核验：VERIFIED'; ft_b=$?
F5B="$T/ft-f5b"; mkdir -p "$F5B"; echo 证据 > "$F5B/1.txt"
cat > "$F5B/verdict" <<'E'
VERIFIED
轮次：tok-f5b
体检：0
测试账户：<实际使用的测试账户>
能通：过
能用：过
好用：过
好看：过
E
o="$(FAC_TEST_ACCOUNT= bash "$F" fulltest check "$F5B" --round tok-f5b --ver 2.0.0 2>&1)"; ft_c=$?
has "$o" '测试账户' && ! has "$o" '完整测试核验：VERIFIED'; ft_d=$?
F5C="$T/ft-f5c"; mkdir -p "$F5C"; echo 证据 > "$F5C/1.txt"
cat > "$F5C/verdict" <<'E'
VERIFIED
轮次：tok-f5c
体检：0
测试账户：verdict-acct@example.invalid
能通：过
能用：过
好用：过
好看：过
E
o="$(FAC_TEST_ACCOUNT= bash "$F" fulltest check "$F5C" --round tok-f5c --ver 2.0.0 2>&1)"; ft_e=$?
has "$o" '完整测试核验：VERIFIED' && has "$o" '测试账号：verdict-acct@example.invalid'; ft_f=$?
F5D="$T/ft-f5d"; mkdir -p "$F5D"; echo 证据 > "$F5D/1.txt"
cat > "$F5D/verdict" <<'E'
VERIFIED
轮次：tok-f5d
体检：0
能通：过
能用：过
好用：过
好看：过
E
o="$(FAC_TEST_ACCOUNT=env-acct@example.invalid bash "$F" fulltest check "$F5D" --round tok-f5d --ver 2.0.0 2>&1)"; ft_g=$?
has "$o" '完整测试核验：VERIFIED' && has "$o" '测试账号：env-acct@example.invalid'; ft_h=$?
cp _tmp/factory/fulltest.tsv "$T/ft-tsv.bak"
printf '%s\t%s\t%s\t%s\t%s\t%s\t\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED '能通=过;能用=过;好用=过;好看=过' "$F5C" >> _tmp/factory/fulltest.tsv
o="$(bash "$F" fulltest gate --sha "$H2" 2>&1)"; ft_i=$?
has "$o" '测试账户'; ft_j=$?
bash "$F" fulltest status --sha "$H2" --json >"$T/f5-status.json" 2>&1; ft_k=$?
python3 - "$T/f5-status.json" <<'PYF5'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["passed"] is False, d
PYF5
ft_l=$?
cp "$T/ft-tsv.bak" _tmp/factory/fulltest.tsv
bash "$F" fulltest gate --sha "$H2" >/dev/null 2>&1; ft_m=$?
[ "$ft_a" -ne 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" -ne 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" = 0 ] && [ "$ft_f" = 0 ] && [ "$ft_g" = 0 ] && [ "$ft_h" = 0 ] && [ "$ft_i" -ne 0 ] && [ "$ft_j" = 0 ] && [ "$ft_k" -ne 0 ] && [ "$ft_l" = 0 ] && [ "$ft_m" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F5 a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f g=$ft_g h=$ft_h i=$ft_i j=$ft_j k=$ft_k l=$ft_l m=$ft_m--"; printf '%s\n' "$o"; cat "$T/f5-status.json" 2>/dev/null; }
ok "完整测试 F5：有界面项目缺账户或 <...> 占位拒收 VERIFIED，--account/verdict 行/FAC_TEST_ACCOUNT 都能读；记录 account 为空时 gate 和 status 也拦" $r


# 17. 返工回归 F6：完整测试模板写清远程分工（工人写工作树证据目录、本地只自检不 --record，主控拿回证据后带 --account/--ver/--engine/--record 落盘）
FTT18="$H/assets/examples/brief-fulltest.md"
has "$(cat "$FTT18")" '工作树 `_tmp/evidence/`（远程 pull 会完整带回）' && has "$(cat "$FTT18")" '不依赖在远程写台账' && has "$(cat "$FTT18")" 'fac fulltest check _tmp/evidence --round <令牌>' && has "$(cat "$FTT18")" 'fac fulltest check <证据目录> --round <令牌> --account <账号> --ver <版本> --engine <引擎> --record' && has "$(cat "$FTT18")" 'common-dir' && has "$(cat "$FTT18")" '测试账户：<实际使用的测试账户>'; r=$?
ok "完整测试 F6：模板写清远程执行时 verdict 与证据写工作树 _tmp/evidence、工人只本地自检，主控带 --account/--ver/--engine/--record 落盘同一台账" $r


# 18. 返工回归 F7：gates.py 统计完整测试闸（拦下与绕过），places.py 把 FAC_NO_FULLTEST 登记为机器级键
python3 - "$H" <<'PYF7'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import places
assert places.key_class("FAC_NO_FULLTEST") == "machine", places.key_class("FAC_NO_FULLTEST")
assert places.project_key("FAC_NO_FULLTEST") is False
PYF7
ft_a=$?
bash "$F" gates > "$T/g7.out" 2>&1; ft_b=$?
LC_ALL=C awk -F'\t' '$1=="完整测试" && $2>=1 && $4>=1 {ok=1} END{exit !ok}' "$T/g7.out"; ft_c=$?
[ "$ft_a" = 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F7 a=$ft_a b=$ft_b c=$ft_c--"; cat "$T/g7.out"; }
ok "完整测试 F7：fac gates 统计完整测试闸的拦下与绕过，FAC_NO_FULLTEST 登记在 places.py 的机器级键" $r


# 19. 返工回归 F8：SKILL.md 恢复既有触发词和谁做什么核心规矩，主桶/SKILL.md/trial 字节不超限
SKF="$H/SKILL.md"; sk="$(cat "$SKF")"
has "$sk" '开工厂' && has "$sk" '用工厂推进' && has "$sk" '画业务图' && has "$sk" '值不值得做' && has "$sk" '完整测试' && has "$sk" '同家验收' && has "$sk" '额度用完等不降级' && has "$sk" '合并前要用户原话' && has "$sk" '一个项目一个'; ft_a=$?
tot18="$(find "$H/references" "$H/assets/templates" -name '*.md' | grep -vE '/(references|assets/templates)/plan/|/references/trial\.md$|/references/issue\.md$|/references/visibility-checklist\.md$|/assets/templates/trial\.md$|/assets/templates/brief-trial\.md$' | xargs cat "$SKF" | wc -c | tr -d ' ')"
tr18="$(cd "$H" && cat references/trial.md assets/templates/trial.md assets/templates/brief-trial.md | wc -c)"
[ "$tot18" -le 38000 ] && [ "$(wc -c < "$SKF")" -le 9000 ] && [ "$tr18" -le 3200 ]; ft_b=$?
[ "$ft_a" = 0 ] && [ "$ft_b" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F8 a=$ft_a b=$ft_b total=$tot18 skill=$(wc -c < "$SKF") trial=$tr18--"; }
ok "完整测试 F8：SKILL.md 保留开工厂/用工厂推进/画业务图/值不值得做/完整测试触发词与同家验收、额度用完等不降级、合并前要用户原话、一个项目一个，主桶 ${tot18}≤38000、SKILL.md $(wc -c < "$SKF")≤9000、trial ${tr18}≤3200" $r


# 20. 返工回归 F1：纯 CLI 项目（FAC_UI=no）不传 --account，生成任务书、check --record、status、fac ready 账户口径一致
FTC="$T/ft-cli"; FTC0="$T/ft-cli.git"; git init -q --bare "$FTC0"; git clone -q "$FTC0" "$FTC" 2>/dev/null; cd "$FTC" || exit 2
printf '_tmp/\n.factory/\n' > .gitignore
echo MIT > LICENSE
python3 -c 'print("说明 " * 100)' > README.md
printf 'x=1\n' > i.js
printf '{"name":"ftcli","version":"1.0.0","description":"d","license":"MIT","repository":"x","main":"i.js"}\n' > package.json
mkdir -p .agents/skills/verify-ft/features
printf -- '---\nname: verify-ft\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-ft/SKILL.md
printf '# 功能地图\n- [流程](flow.md)\n' > .agents/skills/verify-ft/features/README.md
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-ft/features/flow.md
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
mkdir -p .factory _tmp/factory/rel .factory/trial
legacy_start_ready local
printf 'FAC_UI=no\n' > .factory/config
printf '| 版本 | 状态 |\n|---|---|\n| 2.0.0 | 在做 |\n' > .factory/versions.md
cat > .factory/trial/2.0.0.md <<'E'
## 走的人
住户
## 这版修
| 编号 | 在哪一步、看到什么 | 类别 | 级别 | 来源 | 状态 |
|---|---|---|---|---|---|
| T1 | 看到 | 逻辑 | 中 | 住户#1 | 复验过 |
## 以后修
无
## 要用户定
无
## 核实过不修
无
## 告诉用户
12-18 说过了
E
printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：YES' FAC_NO_QUEUE=1 bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1
o="$(bash "$F" fulltest --ver 2.0.0 2>&1)"; ft_a=$?
FTBC="$FTC/_tmp/factory/fulltest/brief.md"
grep -qF '测试账户：本地临时夹具' "$FTBC" && grep -qF '需要：无界面' "$FTBC"; ft_b=$?
FTEV="$T/ft-cli-ev"; mkdir -p "$FTEV"; echo 证据 > "$FTEV/1.txt"
cat > "$FTEV/verdict" <<'E'
VERIFIED
轮次：tok-ftcli
体检：0
能通：过
能用：过
好用：过
好看：过
E
o2="$(bash "$F" fulltest check "$FTEV" --round tok-ftcli --ver 2.0.0 --engine engb --record 2>&1)"; ft_c=$?
has "$o2" '完整测试核验：VERIFIED' && grep -qF $'VERIFIED\t能通=过;能用=过;好用=过;好看=过\t\t' _tmp/factory/fulltest.tsv; ft_d=$?
o3="$(bash "$F" fulltest status --sha "$(git rev-parse HEAD)" --json 2>&1)"; ft_e=$?
python3 - "$o3" <<'PYFC'
import json, sys
d = json.loads(sys.argv[1])
assert d["passed"] is True and d["verdict"] == "VERIFIED", d
assert d["account"] == "", d
PYFC
ft_f=$?
bash "$F" fulltest gate --sha "$(git rev-parse HEAD)" >/dev/null 2>&1; ft_g=$?
o4="$(bash "$F" ready rel 2>&1)"; ft_h=$?
has "$o4" '放行：'; ft_i=$?
# F2（同一纯 CLI 项目）：生成任务书拦下 --account 和 FAC_TEST_ACCOUNT 的 <...> 占位符，不写任务书
rm -f "$FTBC"
o5="$(bash "$F" fulltest --dry-run --ver 2.0.0 --account '<测试账号>' 2>&1)"; ft_j=$?
has "$o5" '占位符' && [ ! -e "$FTBC" ]; ft_k=$?
printf 'FAC_UI=no\nFAC_TEST_ACCOUNT=<测试账号>\n' > .factory/config
o6="$(bash "$F" fulltest --dry-run --ver 2.0.0 2>&1)"; ft_l=$?
has "$o6" '占位符' && [ ! -e "$FTBC" ]; ft_m=$?
o7="$(FAC_TEST_ACCOUNT='<测试账号>' bash "$F" fulltest --dry-run --ver 2.0.0 2>&1)"; ft_n=$?
has "$o7" '占位符' && [ ! -e "$FTBC" ]; ft_o=$?
printf 'FAC_UI=no\n' > .factory/config
[ "$ft_a" = 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" = 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" = 0 ] && [ "$ft_f" = 0 ] && [ "$ft_g" = 0 ] && [ "$ft_h" = 0 ] && [ "$ft_i" = 0 ] && [ "$ft_j" -ne 0 ] && [ "$ft_k" = 0 ] && [ "$ft_l" -ne 0 ] && [ "$ft_m" = 0 ] && [ "$ft_n" -ne 0 ] && [ "$ft_o" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F1/F2 a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f g=$ft_g h=$ft_h i=$ft_i j=$ft_j k=$ft_k l=$ft_l m=$ft_m n=$ft_n o=$ft_o--"; printf '%s\n' "$o" "$o2" "$o3" "$o4" "$o5" "$o6" "$o7"; }
ok "完整测试 F1/F2：纯 CLI 项目（FAC_UI=no）不传 --account 走通 fac fulltest→check --record（空账户记 VERIFIED）→status→gate→fac ready；生成任务书拦下 --account/FAC_TEST_ACCOUNT 的 <...> 占位符且不写任务书" $r


# 21. 返工回归 F4：四维只接受明确单一结论，过、不过 / 过 或 不过 / 过|不过 等模糊占位一律无效
F4P="$T/ft-ev-pl2"; mkdir -p "$F4P"; echo 证据 > "$F4P/1.txt"
cat > "$F4P/verdict" <<'E'
VERIFIED
轮次：tok-ftpl2
体检：0
测试账户：tester@example.invalid
能通：过、不过
能用：过 或 不过
好用：过|不过
好看：过 或 不过 + 简要证据
E
o="$(bash "$F" fulltest check "$F4P" --round tok-ftpl2 --ver 2.0.0 --account tester@example.invalid 2>&1)"; ft_a=$?
has "$o" '四维缺 能通、能用、好用、好看' && ! has "$o" '完整测试核验：VERIFIED'; ft_b=$?
[ "$ft_a" -ne 0 ] && [ "$ft_b" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F4 变体 a=$ft_a b=$ft_b--"; printf '%s\n' "$o"; }
ok "完整测试 F4：四维拒绝 过、不过 / 过 或 不过 / 过|不过 / 带证据的模糊占位，全部判无效并拒收 VERIFIED" $r
