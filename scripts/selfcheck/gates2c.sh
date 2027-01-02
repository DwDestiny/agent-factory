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


# 10b. v014-b5 返工回归：fac accept 共用 must-walk.json 必走清单机核——跳过必走地图、缺机械断言证据、损坏 JSON 都降 INCONCLUSIVE 且拒开回执；补齐后 VERIFIED；无清单旧活兼容
mk mw mw; MWW="$T/r/_tmp/wt-mw"
mw_brief() { mkdir -p "_tmp/factory/$1"; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > "_tmp/factory/$1/brief.md"; }
mw_json() { cat > "_tmp/factory/$1/must-walk.json" <<'E'
{"schema":1,"tier":"L1","maps":[".agents/skills/verify-x/features/order.md"],"assertions":[{"cli_exec":"mw-proof"}]}
E
}
mw_acc() { if [ $# -ge 3 ]; then FAC_AUTHOR=engb FAKE_VERDICT="$2" FAKE_SKIP="$3" bash "$F" accept "$1" enga "$MWW" 60 > "$T/mw-acc.out" 2>&1
  else FAC_AUTHOR=engb FAKE_VERDICT="$2" bash "$F" accept "$1" enga "$MWW" 60 > "$T/mw-acc.out" 2>&1; fi; }
mw_brief mwskip; mw_json mwskip
mw_acc mwskip VERIFIED '.agents/skills/verify-x/features/order.md'; mw_a=$?
mw_v1="$(cut -f6 _tmp/factory/mwskip/accept.tsv 2>/dev/null)"; mw_o1="$(cat "$T/mw-acc.out")"
bash "$F" receipt "$MWW" mwskip > "$T/mw-rcp.out" 2>&1; mw_r1=$?
has "$mw_o1" '必走清单机核没过' && has "$mw_o1" '必走地图被标为跳过'; mw_x1=$?
mkdir -p _tmp/factory/mwbase _tmp/factory/mwbase-验收; mw_json mwbase; mw_brief mwbase-验收
mw_acc mwbase-验收 VERIFIED; mw_b=$?
mw_v2="$(cut -f6 _tmp/factory/mwbase-验收/accept.tsv 2>/dev/null)"; mw_o2="$(cat "$T/mw-acc.out")"
bash "$F" receipt "$MWW" mwbase-验收 > "$T/mw-rcp2.out" 2>&1; mw_r2=$?
has "$mw_o2" '必走清单机核没过' && has "$mw_o2" '机械断言没有实跑记录'; mw_x2=$?
mw_brief mwbroke; printf '{bad\n' > _tmp/factory/mwbroke/must-walk.json
mw_acc mwbroke VERIFIED; mw_c=$?
mw_v3="$(cut -f6 _tmp/factory/mwbroke/accept.tsv 2>/dev/null)"; mw_o3="$(cat "$T/mw-acc.out")"
bash "$F" receipt "$MWW" mwbroke > "$T/mw-rcp3.out" 2>&1; mw_r3=$?
has "$mw_o3" '读不了或不是合法 JSON'; mw_x3=$?
mw_brief mwok; mw_json mwok
mw_acc mwok $'VERIFIED\ncli_exec：过，退出 0'; mw_d=$?
mw_v4="$(cut -f6 _tmp/factory/mwok/accept.tsv 2>/dev/null)"; mw_o4="$(cat "$T/mw-acc.out")"
bash "$F" receipt "$MWW" mwok > "$T/mw-rcp4.out" 2>&1; mw_r4=$?
mw_brief mwold
mw_acc mwold VERIFIED; mw_e=$?
mw_v5="$(cut -f6 _tmp/factory/mwold/accept.tsv 2>/dev/null)"
[ "$mw_a" -ne 0 ] && [ "$mw_v1" = INCONCLUSIVE ] && [ "$mw_r1" -ne 0 ] && [ "$mw_x1" = 0 ] \
  && [ "$mw_b" -ne 0 ] && [ "$mw_v2" = INCONCLUSIVE ] && [ "$mw_r2" -ne 0 ] && [ "$mw_x2" = 0 ] \
  && [ "$mw_c" -ne 0 ] && [ "$mw_v3" = INCONCLUSIVE ] && [ "$mw_r3" -ne 0 ] && [ "$mw_x3" = 0 ] \
  && [ "$mw_d" = 0 ] && [ "$mw_v4" = VERIFIED ] && [ "$mw_r4" = 0 ] \
  && [ "$mw_e" = 0 ] && [ "$mw_v5" = VERIFIED ]; r=$?
[ $r = 0 ] || { echo "--accept mustwalk a=$mw_a/$mw_v1/$mw_r1/$mw_x1 b=$mw_b/$mw_v2/$mw_r2/$mw_x2 c=$mw_c/$mw_v3/$mw_r3/$mw_x3 d=$mw_d/$mw_v4/$mw_r4 e=$mw_e/$mw_v5--"; printf '%s\n' '--skip--' "$mw_o1" '--assert--' "$mw_o2" '--badjson--' "$mw_o3" '--ok--' "$mw_o4" '--receipt--' "$(cat "$T/mw-rcp.out" 2>/dev/null)"; }
ok "fac accept 接入 must-walk.json：<job> 与 <job%-验收> 都能找到清单，跳过必走地图/缺机械断言/损坏 JSON 降 INCONCLUSIVE 且 receipt 拒开；补齐证据 VERIFIED 可开回执；无清单旧活兼容" $r
# 10c. v014 发版前体验 T02：清单被清空（没写档位的空壳）经 fac accept 降 INCONCLUSIVE 且拒开回执，说明按 fail-closed 拦；doc_only 的 L1 空清单照旧 VERIFIED
# （负向核对：verify_must_walk 不加空清单判断，空清单那条红）
mw_brief mwempty; printf '{"schema":1,"maps":[],"assertions":[]}\n' > _tmp/factory/mwempty/must-walk.json; mw_acc mwempty VERIFIED; mw_f=$?
mw_v6="$(cut -f6 _tmp/factory/mwempty/accept.tsv 2>/dev/null)"; mw_o5="$(cat "$T/mw-acc.out")"
bash "$F" receipt "$MWW" mwempty > "$T/mw-rcp5.out" 2>&1; mw_r5=$?
mw_brief mwl1; printf '{"schema":1,"tier":"L1","maps":[],"assertions":[],"doc_only":true}\n' > _tmp/factory/mwl1/must-walk.json; mw_acc mwl1 VERIFIED; mw_g=$?
mw_v7="$(cut -f6 _tmp/factory/mwl1/accept.tsv 2>/dev/null)"; bash "$F" receipt "$MWW" mwl1 > "$T/mw-rcp6.out" 2>&1; mw_r6=$?
has "$mw_o5" '必走清单机核没过' && has "$mw_o5" '都是空的' && has "$mw_o5" 'fail-closed'; mw_x5=$?
[ "$mw_f" -ne 0 ] && [ "$mw_v6" = INCONCLUSIVE ] && [ "$mw_r5" -ne 0 ] && [ "$mw_x5" = 0 ] && [ "$mw_g" = 0 ] && [ "$mw_v7" = VERIFIED ] && [ "$mw_r6" = 0 ]; r=$?
[ $r = 0 ] || { echo "--accept 空清单 $mw_f/$mw_v6/$mw_r5/$mw_x5 l1=$mw_g/$mw_v7/$mw_r6--"; printf '%s\n' '--empty--' "$mw_o5" '--l1--' "$(cat "$T/mw-acc.out")"; }
ok "fac accept 必走清单：清单被清空（没写档位的空壳）降 INCONCLUSIVE、拒开回执并说明按 fail-closed 拦；doc_only 的 L1 空清单照旧 VERIFIED" $r
git worktree remove --force _tmp/wt-mw 2>/dev/null; git branch -qD factory/mw 2>/dev/null


# 11. 完整测试：scripts/fulltest.py 与 fac fulltest/check/status；fac ready 正式大版本硬闸
# （负向核对：缺验收 skill 不拦、UI 缺账户不拦、四维缺/不过 不降级、ready 不看 fulltest.tsv、--beta 不拦都是红）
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
# 有真技能目录就得有 .claude/.agent 的相对软链（skill_links_check 这块 fail-closed，缺了 fac ready 先拦软链）；这条验的不是软链，夹具补齐
mkdir -p .claude/skills .agent/skills; ln -s ../../.agents/skills/verify-ft .claude/skills/verify-ft; ln -s ../../.agents/skills/verify-ft .agent/skills/verify-ft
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

# 11c2. v014 发版前体验 T01：文件名带断言名、正文是假文本/失败记录的证据文件不认（check 降 INCONCLUSIVE、verify-must-walk 退非 0 并点名哪份），换成真执行记录才 VERIFIED
# 返工 F1：正文里的「过」只在结果词的位置算数——测试过程见附件、经过确认、测试全过程 这类词里的「过」不算，cli_exec：过，退出 0 / 已通过 / 全过 才算
# 返工第 2 轮：verdict 的断言行和证据正文共用 line_proves_pass（否定优先；正向只认机器记录或前后都不贴汉字的状态词）——
# 完成情况见附件、通过邮件发送附件、成功与否详见附件、计划实跑时间、尚未实跑、测试待完成、测试没有通过、测试没有完成、没有成功 当正文、当 verdict 行都不认
# （负向核对：assertion_evidence_file 退回只看文件名，假文本那几条红；line_proves_pass 退回无边界子串「过|通过|完成」，第 2 轮那几条红）
FTMW="$H/scripts/fulltest.py"; FTT1="$T/ft-ev-t1"; mkdir -p "$FTT1"
printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FTT1/verdict"
printf '{"schema":1,"tier":"L2","maps":[".agents/skills/verify-ft/features/flow.md"],"assertions":[{"cli_exec":"pay-test"}]}\n' > "$T/ft-mw-t1.json"
t1_bad=""
for body in '这不是执行记录' 'not an execution record' 'rc=1 FAIL' '未执行' '测试过程见附件' '经过确认' '测试全过程见附件' 'cli_exec：测试过程见附件，截图留证' 'cli_exec：经过确认' \
  '完成情况见附件' '通过邮件发送附件' '成功与否详见附件' '计划实跑时间' '尚未实跑' '测试待完成' '测试没有通过' '测试没有完成' '没有成功' '退出非 0' 'TIMED OUT'; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t1_a=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t1_b=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$t1_a" -ne 0 ] && [ "$t1_b" -ne 0 ] && has "$o2" '机械断言没有实跑记录' || t1_bad="$t1_bad [$body rc=$t1_a/$t1_b]"; done
t1_ok=""
for body in '$ pay-test
rc=0 PASS' 'cli_exec：过，退出 0' 'cli_exec：过' '已通过' 'cli_exec：全过' 'cli_exec：通过。' 'ui_hard：过，截图留证' 'e2e_flow：已实跑，主流程走完'; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t1_c=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t1_c" = 0 ] || t1_ok="$t1_ok [$body rc=$t1_c]"; done
[ -z "$t1_bad" ] && [ -z "$t1_ok" ]; r=$?
[ $r = 0 ] || { echo "--T01 证据正文 bad=$t1_bad ok=$t1_ok--"; printf '%s\n' "$o"; }
ok "T01 证据文件要核正文：文件名带断言名、正文是假文本/失败记录的不认，check 降 INCONCLUSIVE、verify-must-walk 退非 0 并点名哪份；换成 rc=0 PASS 或 cli_exec：过，退出 0 才 VERIFIED；「过」只在结果词位置算，测试过程/经过/全过程 里的不算" $r
# 返工第 2 轮 T01b：同样的短语写成 verdict 行（cli_exec：完成情况见附件）也不算实跑记录——以前 verdict 行用无边界的 过|通过|完成，一个「完成」就放行；
# 只留中性证据 1.txt，断言只能靠 verdict 行过；标准写法（cli_exec：过，退出 0、e2e_flow：已实跑，主流程走完、rc=0 PASS）照旧 VERIFIED
# （负向核对：assertion_in_verdict 退回旧的 ASSERT_POS/ASSERT_NEG，完成情况见附件、通过邮件发送附件、计划实跑时间、尚未实跑 那几条红）
rm -f "$FTT1/cli_exec-pay-test.txt"; printf '证据\n' > "$FTT1/1.txt"
t1_bad=""
for line in '跳过' 'rc=1 FAIL' '测试过程见附件' '经过确认' '完成情况见附件' '通过邮件发送附件' '成功与否详见附件' '计划实跑时间' '尚未实跑' '测试待完成' '测试没有通过' '测试没有完成' '没有成功'; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t1_a=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t1_b=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" '机械断言没有实跑记录' && [ "$t1_a" -ne 0 ] && [ "$t1_b" -ne 0 ] && has "$o2" '机械断言没有实跑记录' || t1_bad="$t1_bad [$line rc=$t1_a/$t1_b]"; done
t1_ok=""
for line in '过，退出 0' '已实跑，主流程走完' 'rc=0 PASS' '过了' '通过'; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t1_c=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t1_c" = 0 ] || t1_ok="$t1_ok [$line rc=$t1_c]"; done
printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FTT1/verdict"; rm -f "$FTT1/1.txt"
[ -z "$t1_bad" ] && [ -z "$t1_ok" ]; r=$?
[ $r = 0 ] || { echo "--T01b verdict 行 bad=$t1_bad ok=$t1_ok--"; printf '%s\n' "$o"; }
ok "T01b verdict 的断言行和证据正文共用一套判法：完成情况见附件、通过邮件发送附件、成功与否、计划实跑、尚未实跑、待完成、没有通过/完成/没有成功 写成 cli_exec：… 降 INCONCLUSIVE；cli_exec：过，退出 0、已实跑、rc=0 PASS 照旧 VERIFIED" $r
# #238：line_proves_pass 不再把合法通过日志误判为 False（零错误/空错误 JSON 字段、零计数统计、能力名里的 失败/报错、
# 核验通过/验证通过/检查通过、EXIT:0/exit=0），同时守住对称缺口（EXIT:1 冒号/等号、复数 errors/failures、未核验通过 等）
# 负向核对（#238）：撤掉零错误/空错误/场景短语剔除，HTTP 200 ...、0 failed、ui_hard 等正例必红；
# 撤掉 EXIT:0/核验通过 正向补充，EXIT:0、视觉证据核验通过 正例必红；
# 撤掉 EXIT:1 冒号/等号否定或复数 errors/failures 否定，EXIT:1 PASS、1 errors、2 failures 负例必红。
# 返工 F1/F2：零通过/零成功计数（0 failed, 0 passed、0 失败, 0 通过、Tests: 0 failed, 0 passed、0 passed、0 通过、0 项通过）
# 和「不是/并非/绝非 + 核验/验证/检查 + 通过」判 False；退出码 0 紧跟正向词（rc=0 PASS、exit 0 ok、exit 0 passed、退出 0 通过）照旧判 True。
# 负向核对（F1/F2）：去掉零通过否定，0 failed, 0 passed 等必红；去掉退出码前缀豁免，rc=0 PASS、exit 0 passed、退出 0 通过 必红；
# 去掉「不是/并非/绝非」否定前导，不是核验通过、并非验证通过、不是通过 必红。
FT238_POS=(
  'HTTP 200 {"ok": true, "data": {}, "error": null}'
  '视觉证据核验通过：双宽截图齐（桌面 1440 / 移动 390），measure 无卡点'
  '设计冻结核验通过：checkout'
  'EXIT:0' 'exit=0'
  'gate verify 退出 0，0 卡点、0 报错'
  '0 failed, 12 passed' '0 errors, 5 passed'
  'ui_hard：过 + 审批失败回滚已实拍'
  'restart_persist：过 + 开关失败回滚单测通过'
  'rc=0 PASS' 'exit 0 ok' 'exit 0 passed' '退出 0 通过'
)
FT238_NEG=(
  'HTTP 500 {"ok": false, "error": "boom"}'
  'HTTP 200 {"ok": false, "error": null}'
  '1 failed, 10 passed' '10 failed, 10 passed'
  '1 errors, 10 passed' '2 failures, 5 passed'
  '10 报错，退出 0'
  'EXIT:1' 'EXIT:1 PASS' 'exit=1 ok'
  '跳过未跑' '未核验通过' '核验未通过'
  '不是核验通过' '并非验证通过' '不是通过'
  '审批失败回滚失败' '开关失败回滚：跳过' '失败回滚' '0 报错'
  '测试通过。' '四维全过'
  '0 failed, 0 passed' '0 失败, 0 通过' 'Tests: 0 failed, 0 passed' '0 passed' '0 通过' '0 项通过'
)
python3 - "$H" "${FT238_POS[@]}" -- "${FT238_NEG[@]}" <<'PY238'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
args = sys.argv[2:]
i = args.index("--")
pos, neg = args[:i], args[i + 1:]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("line_proves_pass 判错：%r" % bad)
PY238
t238_lp=$?
t238_bad=""
# 证据正文侧：#238 正负行分别写进 cli_exec 证据文件，verify_must_walk 与 check 端到端结论一致
for body in "${FT238_POS[@]}"; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_a=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_b=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t238_a" = 0 ] && [ "$t238_b" = 0 ] && has "$o2" '必走清单机核：通过' || t238_bad="$t238_bad [证据+:$body rc=$t238_a/$t238_b]"; done
for body in "${FT238_NEG[@]}"; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_a=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_b=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$t238_a" -ne 0 ] && [ "$t238_b" -ne 0 ] && has "$o2" '机械断言没有实跑记录' || t238_bad="$t238_bad [证据-:$body rc=$t238_a/$t238_b]"; done
rm -f "$FTT1/cli_exec-pay-test.txt"; printf '证据\n' > "$FTT1/1.txt"
# verdict 行侧：只靠 cli_exec 断言行，同样跑 verify_must_walk 与 check 端到端
for line in "${FT238_POS[@]}"; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_c=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_d=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t238_c" = 0 ] && [ "$t238_d" = 0 ] && has "$o2" '必走清单机核：通过' || t238_bad="$t238_bad [verdict+:$line rc=$t238_c/$t238_d]"; done
for line in "${FT238_NEG[@]}"; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_c=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t238_d=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" '机械断言没有实跑记录' && [ "$t238_c" -ne 0 ] && [ "$t238_d" -ne 0 ] && has "$o2" '机械断言没有实跑记录' || t238_bad="$t238_bad [verdict-:$line rc=$t238_c/$t238_d]"; done
printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FTT1/verdict"; rm -f "$FTT1/1.txt"
[ -z "$t238_bad" ] && [ "$t238_lp" = 0 ]; r=$?
[ $r = 0 ] || { echo "--#238 bad=$t238_bad line_proves_pass=$t238_lp--"; printf '%s\n' "$o"; }
ok "#238 合法通过日志不误判：空错误 JSON/零计数/能力名里的失败报错/核验通过/EXIT:0 在证据正文和 verdict 行两边都 VERIFIED；EXIT:1 冒号等号、复数 errors/failures、未核验通过等负例照旧 INCONCLUSIVE" $r
# v0.16 发版前体验 T02：line_proves_pass 严格否定与 ANSI 清洗——
# 无冒号/等号的 exit code 1 PASS、returned exit code 1 PASS 漏拦；同行混合终结否定词 exit 0; NOT_VERIFIED、PASS INCONCLUSIVE、BLOCKED exit 0、exit 0 判不了 漏拦；
# 英文否定 not passed / tests not passed / not verified、零分子分数 0/10 tests passed、后置零计数 tests passed: 0 / 通过 0 / 成功 0 漏拦；
# ANSI 颜色转义 \x1b[32mrc=0\x1b[0m、\x1b[32mPASS\x1b[0m 误判 False。rc=0 PASS、exit 0 passed、退出 0 通过、10 passed、0 errors passed 照常为 True
# （负向核对：不剥 ANSI，两条颜色正例必红；不放宽 exit code 分隔符、不加 NOT_VERIFIED/判不了/not passed 否定、不加零分数/后置零计数，对应负例必红）
FT16_NEG=(
  'exit code 1 PASS' 'returned exit code 1 PASS' 'return code 2' 'Process exit code 1'
  'exit 0; NOT_VERIFIED' 'PASS NOT_VERIFIED' 'exit 0 INCONCLUSIVE' 'exit 0 判不了' 'BLOCKED exit 0' 'VERIFIED INCONCLUSIVE'
  'not passed' 'tests not passed' 'not verified' 'Test run not succeeded' 'not ok'
  '0/10 tests passed' '0/3 passed' 'tests passed: 0' 'passed=0' '通过 0' '成功 0' 'verified: 0'
)
FT16_POS=(
  $'\x1b[32mrc=0\x1b[0m' $'\x1b[32mPASS\x1b[0m' $'\x1b[1;32mcli_exec\x1b[0m：\x1b[32m过\x1b[0m，退出 0'
  'exit code 0 PASS' 'exit code: 0' 'returned exit code 0 ok' '10 passed' 'passed: 10' 'tests passed: 10' '10/10 tests passed' '通过 10' '成功 3 项'
  'rc=0 PASS' 'exit 0 passed' '退出 0 通过' '0 errors passed' 'unblocked exit 0' 'note: exit 0 passed'
)
python3 - "$H" "${FT16_POS[@]}" -- "${FT16_NEG[@]}" <<'PY16'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
args = sys.argv[2:]
i = args.index("--")
pos, neg = args[:i], args[i + 1:]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("line_proves_pass 判错：%r" % bad)
PY16
t16_lp=$?
t16_bad=""
# 证据正文/verdict 行端到端抽样：ANSI 颜色的 rc=0 要 VERIFIED，exit code 1 PASS、0/10 tests passed、exit 0; NOT_VERIFIED 要 INCONCLUSIVE
FT16_POS2=( $'\x1b[32mrc=0\x1b[0m' $'\x1b[32mPASS\x1b[0m' 'exit code 0 PASS' 'tests passed: 10' )
FT16_NEG2=( 'exit code 1 PASS' 'returned exit code 1 PASS' '0/10 tests passed' 'exit 0; NOT_VERIFIED' 'BLOCKED exit 0' 'tests not passed' '通过 0' )
for body in "${FT16_POS2[@]}"; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t16_a=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t16_b=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t16_a" = 0 ] && [ "$t16_b" = 0 ] || t16_bad="$t16_bad [证据+:$body rc=$t16_a/$t16_b]"; done
for body in "${FT16_NEG2[@]}"; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t16_a=$?
  o2="$(python3 "$FTMW" --root "$FT" verify-must-walk "$FTT1" --must-walk "$T/ft-mw-t1.json" 2>&1)"; t16_b=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && [ "$t16_a" -ne 0 ] && [ "$t16_b" -ne 0 ] || t16_bad="$t16_bad [证据-:$body rc=$t16_a/$t16_b]"; done
rm -f "$FTT1/cli_exec-pay-test.txt"; printf '证据\n' > "$FTT1/1.txt"
for line in $'\x1b[32mrc=0\x1b[0m' 'exit code 0 PASS' 'tests passed: 10'; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t16_c=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t16_c" = 0 ] || t16_bad="$t16_bad [verdict+:$line rc=$t16_c]"; done
for line in 'exit code 1 PASS' '0/10 tests passed' 'exit 0; NOT_VERIFIED' 'tests not passed' '成功 0'; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; t16_c=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && [ "$t16_c" -ne 0 ] || t16_bad="$t16_bad [verdict-:$line rc=$t16_c]"; done
printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FTT1/verdict"; rm -f "$FTT1/1.txt"
[ -z "$t16_bad" ] && [ "$t16_lp" = 0 ]; r=$?
[ $r = 0 ] || { echo "--T02 bad=$t16_bad line_proves_pass=$t16_lp--"; printf '%s\n' "$o"; }
ok "T02 line_proves_pass 严格否定与 ANSI 清洗：exit code 1、同行 NOT_VERIFIED/INCONCLUSIVE/BLOCKED/判不了、not passed、0/10 passed、passed: 0 都判 False；带颜色的 rc=0/PASS 照常判 True，rc=0 PASS、exit 0 passed、10 passed 零退化" $r
# 返工第 3 轮（验收 F2）：零通过按数值认——前导零 00 passed / 000 passed / tests passed: 00 / passed=00 / 00/10 tests passed / 通过 00
# 和英文整词 zero passed / Zero tests passed / tests passed: zero / passed: zero 以前漏拦（line_proves_pass 判 True，fac fulltest check 端到端 VERIFIED）；
# rc=0 PASS、exit 0 passed、退出 0 通过、10 passed、passed: 10、nonzero passed、0.5 passed、005 passed 照常 True
# （负向核对：_ZERO_NUM 退回单个 0 且不认 zero，00 passed、zero passed、tests passed: 00、00/10 tests passed、passed: zero 必红；
#   把 0+ 写成 0\d* 或去掉 \b，nonzero passed、0.5 passed、10 passed 正例必红）
FTZ_NEG=(
  '00 passed' '000 passed' 'zero passed' 'Zero tests passed' 'ZERO passed' 'tests passed: 00' 'passed: 00' 'passed=00' 'tests passed: zero'
  'passed: zero' '00/10 tests passed' 'zero/10 tests passed' '通过 00' '通过 zero' 'succeeded: 00' 'zero verified'
)
FTZ_POS=(
  'rc=0 PASS' 'exit 0 passed' '退出 0 通过' '10 passed' 'passed: 10' 'nonzero passed' '0.5 passed' '1.0 passed' 'passed: 0.5'
  '005 passed' 'passed: 005' '10/10 tests passed' '通过 10' 'tests passed: 10'
)
python3 - "$H" "${FTZ_POS[@]}" -- "${FTZ_NEG[@]}" <<'PYZ'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
args = sys.argv[2:]
i = args.index("--")
pos, neg = args[:i], args[i + 1:]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("line_proves_pass 判错：%r" % bad)
PYZ
tz_lp=$?
tz_bad=""
# 端到端：零通过计数写成证据正文或 verdict 断言行，fac fulltest check 降 INCONCLUSIVE、退非 0 并点名；正数/退出码 0 照旧 VERIFIED
for body in 'tests passed: 00' 'zero passed' '00/10 tests passed' 'passed: zero'; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; tz_a=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$tz_a" -ne 0 ] || tz_bad="$tz_bad [证据-:$body rc=$tz_a]"; done
for body in 'rc=0 PASS' 'exit 0 passed' '10 passed' 'passed: 10' 'nonzero passed'; do
  printf '%s\n' "$body" > "$FTT1/cli_exec-pay-test.txt"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; tz_a=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$tz_a" = 0 ] || tz_bad="$tz_bad [证据+:$body rc=$tz_a]"; done
rm -f "$FTT1/cli_exec-pay-test.txt"; printf '证据\n' > "$FTT1/1.txt"
for line in 'tests passed: 00' 'zero passed' '00/10 tests passed' 'passed: zero'; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; tz_c=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" '机械断言没有实跑记录' && [ "$tz_c" -ne 0 ] || tz_bad="$tz_bad [verdict-:$line rc=$tz_c]"; done
for line in 'rc=0 PASS' 'exit 0 passed' '10 passed' 'passed: 10'; do
  printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\ncli_exec：%s\n' "$line" > "$FTT1/verdict"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-t1.json" 2>&1)"; tz_c=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$tz_c" = 0 ] || tz_bad="$tz_bad [verdict+:$line rc=$tz_c]"; done
printf 'VERIFIED\n轮次：tok-t1\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FTT1/verdict"; rm -f "$FTT1/1.txt"
[ -z "$tz_bad" ] && [ "$tz_lp" = 0 ]; r=$?
[ $r = 0 ] || { echo "--验收F2 bad=$tz_bad line_proves_pass=$tz_lp--"; printf '%s\n' "$o"; }
ok "验收F2 零通过按数值认：00 passed、zero passed、tests passed: 00、passed: zero、00/10 tests passed、通过 00 判 False，写成证据正文或 verdict 行 fac fulltest check 降 INCONCLUSIVE；rc=0 PASS、exit 0 passed、退出 0 通过、10 passed、passed: 10、nonzero passed、0.5 passed 照常 True/VERIFIED" $r
# 返工第 2 轮：scripts/fulltest.py 的可执行位（100755）不能丢，不经 python3 直接跑 --help 退 0
"$FTMW" --help > "$T/ft-help.out" 2>&1; t1_x=$?
[ -x "$FTMW" ] && [ "$t1_x" = 0 ] && has "$(cat "$T/ft-help.out")" 'check'; t1_y=$?
ok "scripts/fulltest.py 保留可执行位：test -x 且直接跑 --help 退 0" $t1_y
# 返工 F2：L2/L3 清单的必走地图被清空（只剩机械断言、或地图只剩空白项）也按 fail-closed 拦，check 降 INCONCLUSIVE 并说明；
# L1 没有必走地图、doc_only: true 的 L2 空地图、带地图的 L3 清单，证据是真的照旧 VERIFIED
# 返工第 2 轮：空 maps 只看一条——不是 doc_only 也不是显式 L1 就拦，缺 tier 但留着断言的照拦；档位不是 L1/L2/L3（小写 l2、空串、L9）直接拦，带着地图也拦
# （负向核对：verify_must_walk 去掉「必走地图是空的」那条判断，L2/L3 两条红；空 maps 条件退回 and not assertions、档位检查拿掉，缺 tier / l2 那几条红）
printf '$ pay-test\nrc=0 PASS\n' > "$FTT1/cli_exec-pay-test.txt"
t2_bad=""
for spec in '{"schema":1,"tier":"L2","maps":[],"assertions":[{"cli_exec":"pay-test"}]}|必走地图是空的' \
  '{"schema":1,"tier":"L3","maps":["  "],"assertions":[{"cli_exec":"pay-test"}]}|必走地图是空的' \
  '{"schema":1,"maps":[],"assertions":[{"cli_exec":"pay-test"}]}|必走地图是空的' \
  '{"schema":1,"tier":"L3","maps":[],"assertions":[]}|都是空的' \
  '{"schema":1,"tier":"l2","maps":[],"assertions":[{"cli_exec":"pay-test"}]}|档位不对' \
  '{"schema":1,"tier":"","maps":[],"assertions":[{"cli_exec":"pay-test"}]}|档位不对' \
  '{"schema":1,"tier":"L9","maps":[".agents/skills/verify-ft/features/flow.md"],"assertions":[{"cli_exec":"pay-test"}]}|档位不对'; do
  body="${spec%|*}"; why="${spec##*|}"
  printf '%s\n' "$body" > "$T/ft-mw-f2.json"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-f2.json" 2>&1)"; t2_a=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" "$why" && has "$o" 'fail-closed' && [ "$t2_a" -ne 0 ] || t2_bad="$t2_bad [$body rc=$t2_a]"; done
t2_ok=""
for body in '{"schema":1,"tier":"L1","maps":[],"assertions":[{"cli_exec":"pay-test"}]}' '{"schema":1,"tier":"L2","maps":[],"assertions":[],"doc_only":true}' '{"schema":1,"tier":"L3","maps":[".agents/skills/verify-ft/features/flow.md"],"assertions":[{"cli_exec":"pay-test"}]}' '{"schema":1,"maps":[],"assertions":[],"doc_only":true}'; do
  printf '%s\n' "$body" > "$T/ft-mw-f2.json"
  o="$(bash "$F" fulltest check "$FTT1" --round tok-t1 --account tester@example.invalid --must-walk "$T/ft-mw-f2.json" 2>&1)"; t2_b=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t2_b" = 0 ] || t2_ok="$t2_ok [$body rc=$t2_b]"; done
[ -z "$t2_bad" ] && [ -z "$t2_ok" ]; r=$?
[ $r = 0 ] || { echo "--F2 必走地图为空 bad=$t2_bad ok=$t2_ok--"; printf '%s\n' "$o"; }
ok "F2 必走地图被清空：没写 tier、L2/L3 清单 maps 为空（只剩机械断言、或地图只剩空白项）降 INCONCLUSIVE 并说明按 fail-closed 拦；tier 写成 l2、空串、L9 直接拦（档位不对）；L1 没有必走地图、doc_only: true（含没写 tier）、带地图的完整清单，证据是真的照旧 VERIFIED" $r
# T02：任务书（_tmp/factory/fulltest/brief.md）要求了清单，清单被删就降 INCONCLUSIVE 并点名；清单在照旧 VERIFIED；--must-walk 点名的清单不在也拦；没清单也没要求清单的旧活照旧 VERIFIED
# （负向核对：cmd_check 不看任务书，清单被删那条红）
MWF="$FT/_tmp/factory/fulltest/must-walk.json"
[ -s "$MWF" ] && has "$(cat "$FT/_tmp/factory/fulltest/brief.md" 2>/dev/null)" 'must-walk.json'; t2_has=$?
o="$(bash "$F" fulltest check "$FTE" --round tok-ft --account tester@example.invalid 2>&1)"; t2_a=$?
mv "$MWF" "$T/ft-mw.keep"; o2="$(bash "$F" fulltest check "$FTE" --round tok-ft --account tester@example.invalid 2>&1)"; t2_b=$?; mv "$T/ft-mw.keep" "$MWF"
o3="$(bash "$F" fulltest check "$FTE" --round tok-ft --account tester@example.invalid --must-walk "$T/ft-mw-nothere.json" 2>&1)"; t2_d=$?
has "$o2" '完整测试核验：INCONCLUSIVE' && has "$o2" 'must-walk.json 已缺失，按 fail-closed 拦截'; t2_c=$?
has "$o3" '完整测试核验：INCONCLUSIVE' && has "$o3" 'must-walk.json 已缺失，按 fail-closed 拦截'; t2_e=$?
o4="$(bash "$F" fulltest --root "$FTN" check "$FTE" --round tok-ft --account tester@example.invalid 2>&1)"; t2_f=$?   # FTN：只 git init 过的旧仓，没清单、没任务书；没声明界面按有界面，带上账户
has "$o" '完整测试核验：VERIFIED' && [ "$t2_a" = 0 ] && [ "$t2_b" -ne 0 ] && [ "$t2_c" = 0 ] && [ "$t2_d" -ne 0 ] && [ "$t2_e" = 0 ] && has "$o4" '完整测试核验：VERIFIED' && [ "$t2_f" = 0 ]; r=$?
[ $r = 0 ] || { echo "--T02 has=$t2_has 在=$t2_a 删=$t2_b/$t2_c 点名=$t2_d/$t2_e 旧活=$t2_f--"; printf '%s\n' '--删--' "$o2" '--点名--' "$o3" '--旧活--' "$o4"; }
ok "T02 清单被删不再当旧活放行：任务书要求了清单而 must-walk.json 不在、--must-walk 点名的清单不在，都降 INCONCLUSIVE 并点名缺失；清单在、没清单也没要求清单的旧活照旧 VERIFIED" $r
# T03：不在 git 仓库里跑 gate/status 明说“不是 git 仓库”并带检查路径、退 2，不再误报没有 VERIFIED 水位线；git 仓里照旧（11c 的 status --json）
# （负向核对：cmd_gate / cmd_status 不检 is_git_repo，gate 那条退 1 报水位线，红）
NG="$T/ft-nongit"; mkdir -p "$NG"
o="$(python3 "$FTMW" --root "$NG" gate --sha HEAD --tier auto 2>&1)"; t3_a=$?
o2="$(bash "$F" fulltest --root "$NG" status 2>&1)"; t3_b=$?
o3="$(python3 "$FTMW" --root "$NG" status --json 2>&1)"; t3_c=$?
has "$o" '当前目录不是 git 仓库（检查路径：'"$NG"'），请切到项目根目录后再运行' && ! has "$o" '水位线' && [ "$t3_a" = 2 ] && has "$o2" '不是 git 仓库' && [ "$t3_b" = 2 ] && has "$o3" '不是 git 仓库' && [ "$t3_c" = 2 ]; r=$?
[ $r = 0 ] || { echo "--T03 gate=$t3_a status=$t3_b/$t3_c--"; printf '%s\n' "$o" "$o2" "$o3"; }
ok "T03 非 git 目录：gate --sha HEAD --tier auto 退 2 并明说“当前目录不是 git 仓库（检查路径：…），请切到项目根目录后再运行”，status（含 --json）同样退 2；不再误报没有 VERIFIED 水位线" $r

# 11d. fac ready 正式大版本硬闸与 --beta 分级硬闸：无 VERIFIED/无水位线拦截、FAC_NO_FULLTEST 不拦并记 bypass.tsv、有记录放行
mkdir -p _tmp/factory/rel _tmp/factory/trial .factory/trial
printf '| 版本 | 状态 |\n|---|---|\n| 2.0.0 | 在做 |\n' > .factory/versions.md
printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：YES' FAC_NO_QUEUE=1 bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1
rm -f "$FTT"
o="$(bash "$F" ready rel 2>&1)"; ft_a=$?
has "$o" '完整测试' && has "$o" 'fac fulltest' && [ "$ft_a" -ne 0 ]; ft_b=$?
o="$(bash "$F" ready rel --beta 2>&1)"; ft_c=$?
has "$o" 'fac fulltest --tier auto' && [ "$ft_c" -ne 0 ]; ft_d=$?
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
[ "$ft_a" -ne 0 ] && [ "$ft_b" = 0 ] && [ "$ft_c" -ne 0 ] && [ "$ft_d" = 0 ] && [ "$ft_e" -ne 0 ] && [ "$ft_f" = 0 ] && [ "$ft_g" = 0 ] && [ "$ft_h" = 0 ]; ft_r=$?
[ $ft_r = 0 ] || { echo "--fulltest ready a=$ft_a b=$ft_b c=$ft_c d=$ft_d e=$ft_e f=$ft_f g=$ft_g h=$ft_h--"; printf '%s\n' "$o"; cat _tmp/factory/bypass.tsv 2>/dev/null; }
ok "完整测试接 fac ready：正式大版本无记录拦下，ready --beta 无水位线也硬拦，FAC_NO_FULLTEST 绕闸记 bypass.tsv，记录 VERIFIED 后放行" $ft_r

# 11e. fac trial 机核“这版修”点名的修复提交都在当前 HEAD 的祖先里：清单可以先于修复合入就写“复验过”，只看最后一格的字面会放行（v0.16 收口时漏过一次）。
# 另一支上没合入的提交、仓库里没有的提交都拦下，点名提交号、行号和编号；合入 HEAD 的、老式不写提交号的照过；“走的人”里的基线提交、PR 号、日期、隔开写的英文词不当提交号
# （负向核对：拿掉 trial_check 里的 trial_ancestors 那一行，头两条红；正则不认 commit、或把“走的人”也扫进去，后两条红）
TUN="$(printf '另一支上没合入的修复\n' | git commit-tree 'HEAD^{tree}' -p HEAD)"; git branch -q factory/trial-unmerged "$TUN"; TUN8="$(git rev-parse --short=8 "$TUN")"; THD="$(git rev-parse --short=8 HEAD)"; TFK=deadbe00
t9() { printf '%s\n' '## 走的人' "$1" '## 这版修' '| 编号 | 在哪一步、看到什么 | 类别 | 级别 | 来源 | 状态 |' '|---|---|---|---|---|---|' "$2" '## 以后修' '无' '## 要用户定' '无' '## 核实过不修' '无' '## 告诉用户' '12-30 说过了' > .factory/trial/9.9.md; o="$(bash "$F" trial 9.9 2>&1)"; }
t9 '住户' '| T01 | 修了（`v016-x` 提交 '"$TUN8"'） | 逻辑 | 中 | 住户#1 | 复验过 |'; ta=$?; has "$o" "修复提交未合入当前 HEAD：${TUN8}（行：6，T01）：仓库里有，但不在 HEAD 的历史里"; tb=$?
t9 '住户' '| T01 | 修了（提交：'"$TFK"'） | 逻辑 | 中 | 住户#1 | 复验过 |'; tc=$?; has "$o" "修复提交未合入当前 HEAD：${TFK}（行：6，T01）：当前仓库里没有这个提交"; td=$?
t9 '住户（提交 '"$TFK"'，`trial-x` 提交 '"$TUN8"'）' '| T01 | 修了（`v016-x` 提交 '"$THD"'，PR #257） | 逻辑 | 中 | 住户#1 | 复验过 |
| T02 | 老式不写提交号（提交 #257，2026-12-30，commit acceded） | 逻辑 | 中 | 住户#2 | 复验过 |'; te=$?; has "$o" '发版前体验 9.9：过了'; tf=$?
t9 '住户' '| T01 | 修了（提交 `'"$TFK"'`，Commit '"$TUN8"' 与提交'"$TFK"'） | 逻辑 | 中 | 住户#1 | 复验过 |'; tg=$?; has "$o" "修复提交未合入当前 HEAD：${TFK}（行：6，T01）"; th=$?; has "$o" "修复提交未合入当前 HEAD：${TUN8}（行：6，T01）"; ti=$?; has "$o" "HEAD：$THD"; tj=$?
[ $ta -ne 0 ] && [ $tb = 0 ] && [ $tc -ne 0 ] && [ $td = 0 ] && [ $te = 0 ] && [ $tf = 0 ] && [ $tg -ne 0 ] && [ $th = 0 ] && [ $ti = 0 ] && [ $tj -ne 0 ]; tr_r=$?
[ "$tr_r" = 0 ] || echo "--trial 祖先链 ${ta}${tb}/${tc}${td}/${te}${tf}/${tg}${th}${ti}${tj}：$(printf '%s' "$o" | head -3)--"
ok "fac trial 机核修复提交：“这版修”点名的提交在另一支上没合入、仓库里没有，都报“修复提交未合入当前 HEAD”带行号和编号、退非 0；合入 HEAD 的和老式不写提交号的照过，“走的人”里的基线提交、PR 号、日期、隔开写的英文词不算；反引号、全角冒号、Commit、一行点两个都认" "$tr_r"
git branch -qD factory/trial-unmerged; rm -f .factory/trial/9.9.md

# 11f. v0.17 红队 T01：纯字母十六进制的假提交号照核。以前“隔着记号又一位数字都没有”就当英文词跳过，提交 deadbeef / commit: deadbeef 全放行
# （负向核对：把 trial_ancestors 的跳过条件改回“gap 非空且 sha 没数字就跳”，头五条红；改成中文“提交”也跳，t6 的 cafebabe 那条红；
#  改回“英文 commit 隔纯空白跟 7 位无数字就跳”，t8 的 abcdefa 红）
# 英文 commit 隔着纯空白跟的 7 位串只认写死的英文词白名单（acceded、deceded、defaced、effaced、faceted），其余照核（v0.17 验收 F1：按“7 位无数字”放，commit abcdefa 漏过）；真实祖先短 SHA 照过
T9R="$(git rev-parse --short=7 HEAD)"
t9 '住户' '| T01 | 修了（提交 deadbeef） | 逻辑 | 中 | 住户#1 | 复验过 |'; t1a=$?; has "$o" '修复提交未合入当前 HEAD：deadbeef（行：6，T01）：当前仓库里没有这个提交'; t1b=$?
t9 '住户' '| T01 | 修了（提交 cafebabe） | 逻辑 | 中 | 住户#1 | 复验过 |'; t2a=$?; has "$o" '修复提交未合入当前 HEAD：cafebabe（行：6，T01）'; t2b=$?
t9 '住户' '| T01 | 修了（commit: deadbeef） | 逻辑 | 中 | 住户#1 | 复验过 |'; t3a=$?; has "$o" '修复提交未合入当前 HEAD：deadbeef（行：6，T01）'; t3b=$?
t9 '住户' '| T01 | 修了（commit `deadbeef`） | 逻辑 | 中 | 住户#1 | 复验过 |'; t4a=$?; has "$o" '修复提交未合入当前 HEAD：deadbeef（行：6，T01）'; t4b=$?
t9 '住户' '| T01 | 修了（commit deadbeef） | 逻辑 | 中 | 住户#1 | 复验过 |'; t5a=$?; has "$o" '修复提交未合入当前 HEAD：deadbeef（行：6，T01）'; t5b=$?
t9 '住户' '| T01 | 修了（`v017-x` 提交 cafebabe，Commit `abcdefa`） | 逻辑 | 中 | 住户#1 | 复验过 |'; t6a=$?; has "$o" '修复提交未合入当前 HEAD：cafebabe（行：6，T01）'; t6b=$?; has "$o" '修复提交未合入当前 HEAD：abcdefa（行：6，T01）'; t6c=$?
t9 '住户' '| T01 | 修了（提交 '"$T9R"'，commit acceded） | 逻辑 | 中 | 住户#1 | 复验过 |'; t7a=$?; has "$o" '发版前体验 9.9：过了'; t7b=$?
t9 '住户' '| T01 | 修了（commit abcdefa） | 逻辑 | 中 | 住户#1 | 复验过 |'; t8a=$?; has "$o" '修复提交未合入当前 HEAD：abcdefa（行：6，T01）：当前仓库里没有这个提交'; t8b=$?
[ $t1a -ne 0 ] && [ $t1b = 0 ] && [ $t2a -ne 0 ] && [ $t2b = 0 ] && [ $t3a -ne 0 ] && [ $t3b = 0 ] && [ $t4a -ne 0 ] && [ $t4b = 0 ] && [ $t5a -ne 0 ] && [ $t5b = 0 ] && [ $t6a -ne 0 ] && [ $t6b = 0 ] && [ $t6c = 0 ] && [ $t7a = 0 ] && [ $t7b = 0 ] && [ $t8a -ne 0 ] && [ $t8b = 0 ]; tr2_r=$?
[ "$tr2_r" = 0 ] || echo "--trial 纯字母假提交号 ${t1a}${t1b}/${t2a}${t2b}/${t3a}${t3b}/${t4a}${t4b}/${t5a}${t5b}/${t6a}${t6b}${t6c}/${t7a}${t7b}/${t8a}${t8b}：$(printf '%s' "$o" | head -3)--"
ok "fac trial 机核纯字母假提交号（红队 T01）：中文“提交 deadbeef / cafebabe”、带冒号或反引号的 commit: deadbeef、8 位的 commit deadbeef 都报“修复提交未合入当前 HEAD”退非 0；一行点两个都认；英文 commit 隔纯空白跟的 7 位串只放行英文词白名单（验收 F1：commit abcdefa 照拦），真实祖先短 SHA 和英文散文 commit acceded 照过" "$tr2_r"
rm -f .factory/trial/9.9.md


# 12. 返工回归：F1 完整测试任务书动态段写真实轮次令牌，端到端走通生成→派工→verdict→check VERIFIED→ready 放行
cd "$FT" || exit 2
FT_SHARED_EV_BEFORE="$(cat "$H/_tmp/evidence/verdict" 2>/dev/null || true)"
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
rm -rf "$FT/_tmp/evidence"
FT_SHARED_EV_AFTER="$(cat "$H/_tmp/evidence/verdict" 2>/dev/null || true)"
[ ! -e "$FT/_tmp/evidence" ] && [ "$FT_SHARED_EV_BEFORE" = "$FT_SHARED_EV_AFTER" ]; ft_iso=$?
[ "$ft_iso" = 0 ] || echo "--新123 隔离：夹具 evidence 残留=$(ls -A "$FT/_tmp/evidence" 2>/dev/null | tr '\n' ' ') 共享证据变化=${FT_SHARED_EV_BEFORE:+有}->${FT_SHARED_EV_AFTER:+有}--"
ok "新123 隔离：F1 端到端派工写出的夹具 _tmp/evidence 已清理不残留，共享仓库 _tmp/evidence/verdict 不被自检夹具覆盖" $ft_iso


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


# 16b. v014-b5 返工回归：正式大版本 L3 硬闸认真比较记录档位，L1/L2 不能顶替；补旧 8 列 L3 兼容记录后放行
ft_dims='能通=过;能用=过;好用=过;好看=过'
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid /ev-low L1 '' '{}' >> _tmp/factory/fulltest.tsv
o="$(bash "$F" fulltest gate --sha "$H2" --tier L3 2>&1)"; tg_a=$?
has "$o" '低于所需档位 L3' && has "$o" 'fac fulltest --tier L3'; tg_b=$?
o2="$(bash "$F" ready rel 2>&1)"; tg_c=$?
has "$o2" '低于所需档位 L3' && has "$o2" 'fac fulltest --tier L3'; tg_d=$?
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid /ev-low2 L2 '' '{}' >> _tmp/factory/fulltest.tsv
o4="$(bash "$F" fulltest gate --sha "$H2" --tier L3 2>&1)"; tg_h=$?
has "$o4" '记录档位为 L2，低于所需档位 L3' && has "$o4" 'fac fulltest --tier L3'; tg_i=$?
o5="$(bash "$F" ready rel 2>&1)"; tg_j=$?
has "$o5" '记录档位为 L2，低于所需档位 L3' && has "$o5" 'fac fulltest --tier L3'; tg_k=$?
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid /ev-l3-old8 >> _tmp/factory/fulltest.tsv
bash "$F" fulltest gate --sha "$H2" --tier L3 >/dev/null 2>&1; tg_e=$?
o3="$(bash "$F" ready rel 2>&1)"; tg_f=$?
has "$o3" '放行：'; tg_g=$?
[ "$tg_a" -ne 0 ] && [ "$tg_b" = 0 ] && [ "$tg_c" -ne 0 ] && [ "$tg_d" = 0 ] && [ "$tg_h" -ne 0 ] && [ "$tg_i" = 0 ] && [ "$tg_j" -ne 0 ] && [ "$tg_k" = 0 ] && [ "$tg_e" = 0 ] && [ "$tg_f" = 0 ] && [ "$tg_g" = 0 ]; r=$?
[ $r = 0 ] || { echo "--tier gate a=$tg_a b=$tg_b c=$tg_c d=$tg_d h=$tg_h i=$tg_i j=$tg_j k=$tg_k e=$tg_e f=$tg_f g=$tg_g--"; printf '%s\n' "$o" "$o2" "$o4" "$o5" "$o3"; tail -5 _tmp/factory/fulltest.tsv; }
ok "完整测试档位硬闸：HEAD 只有 L1/L2 记录时 gate --tier L3 与正式 fac ready 都拦并点名补 L3；补旧 8 列 VERIFIED（默认 L3）后放行" $r


# 16d. v014-b5 第 2 轮回归：fulltest.tsv 档位列严格 fail-closed。11 列写 l1 / L1 加空格 / 空串、
#      10 列残缺、7 列残缺（缺证据目录）的 VERIFIED 行，fulltest.py gate --tier L3 与 fac ready 一律非 0 拦截并点名档位列无效；
#      旧 8 列 VERIFIED 记录照旧按默认 L3 放行。
ft_bad_prep() {   # ft_bad_prep <档位原文> <列数：11|10|7>：把一条畸形记录写进 fulltest.tsv（档位列按 11 列口径摆）
  cp "$T/ft-tsv-clean.bak" _tmp/factory/fulltest.tsv
  if [ "$2" = 7 ]; then   # 7 列：缺证据目录，连档位列都没有（以前会被补成 8 列默认升 L3，现在必须拦）
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid >> _tmp/factory/fulltest.tsv
  elif [ "$2" = 10 ]; then
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid /ev-broken "$1" >> _tmp/factory/fulltest.tsv
  else
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid /ev-broken "$1" '' '{}' >> _tmp/factory/fulltest.tsv
  fi
}
cp _tmp/factory/fulltest.tsv "$T/ft-tsv-clean.bak"   # 补一条干净的旧 8 列记录，后面每个畸形样本都从它复制
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid /ev-broken-base >> _tmp/factory/fulltest.tsv
cp _tmp/factory/fulltest.tsv "$T/ft-tsv-clean.bak"
tb_bad=""
for tb_case in 'l1|11' 'L1 |11' '|11' 'L3|10' 'l2|10' 'VERIFIED|7'; do
  tb_val="${tb_case%|*}"; tb_cols="${tb_case#*|}"
  ft_bad_prep "$tb_val" "$tb_cols"
  o="$(bash "$F" fulltest gate --sha "$H2" --tier L3 2>&1)"; tb_a=$?
  has "$o" '档位列无效' && has "$o" 'fail-closed'; tb_b=$?
  o2="$(bash "$F" fulltest gate --sha "$H2" --tier auto 2>&1)"; tb_c=$?
  o3="$(bash "$F" ready rel 2>&1)"; tb_d=$?
  has "$o3" '档位列无效' && has "$o3" 'fail-closed'; tb_e=$?
  [ "$tb_a" -ne 0 ] && [ "$tb_b" = 0 ] && [ "$tb_c" -ne 0 ] && [ "$tb_d" -ne 0 ] && [ "$tb_e" = 0 ] || { tb_bad="$tb_bad [${tb_cols}列/${tb_val}]"; echo "--tier broken ${tb_cols}列/[${tb_val}] gate=$tb_a/$tb_b auto=$tb_c ready=$tb_d/$tb_e--"; printf '%s\n' "$o" "$o2" "$o3"; }
done
[ -z "$tb_bad" ]; tb_r1=$?
# 对照：旧 8 列 VERIFIED 记录照旧放行（档位列默认 L3，不因为上面收紧被误拦）
cp "$T/ft-tsv-clean.bak" _tmp/factory/fulltest.tsv
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" 2.0.0 "$H2" engb VERIFIED "$ft_dims" tester@example.invalid /ev-8col >> _tmp/factory/fulltest.tsv
bash "$F" fulltest gate --sha "$H2" --tier L3 >/dev/null 2>&1; tb_f=$?
o4="$(bash "$F" ready rel 2>&1)"; tb_g=$?
has "$o4" '放行：'; tb_h=$?
cp "$T/ft-tsv-clean.bak" _tmp/factory/fulltest.tsv
[ $tb_r1 = 0 ] && [ "$tb_f" = 0 ] && [ "$tb_g" = 0 ] && [ "$tb_h" = 0 ]; r=$?
[ $r = 0 ] || { echo "--tier fail-closed 8列=$tb_f ready=$tb_g/$tb_h--"; printf '%s\n' "$o4"; }
ok "完整测试档位列 fail-closed：11 列写 l1 / L1 带空格 / 空串、10 列残缺（含 L3）、7 列残缺（缺证据目录）的记录，gate --tier L3、gate --tier auto 与 fac ready 一律非 0 拦下并点名档位列无效；旧 8 列 VERIFIED 记录照旧按默认 L3 放行${tb_bad}" $r


# 16c. v014-b5 返工回归：ready --beta 分级硬闸与队空 health 水位线——纯文档放行；非文档无回执直推拦；FAC_NO_FULLTEST 记账；未启用仓不误红
ft_rel_review() { printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$1" > _tmp/factory/rel/brief.md; FAKE_SAY='结论：YES' FAC_NO_QUEUE=1 bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; }
echo beta-docs >> README.md; git add README.md; git commit -qm 文档直推; git push -q origin HEAD:main; git fetch -q
HBD="$(git rev-parse HEAD)"; ft_rel_review "$HBD"
o="$(bash "$F" ready rel --beta 2>&1)"; bd_a=$?
has "$o" '放行（只够发测试版）' && has "$o" '转正式版前要补：完整测试'; bd_b=$?
bash "$F" dispatch leave >/dev/null 2>&1   # fac fulltest 入队时顺手登记过；本节只核水位线，不让“调度室没在跑”混进退出码
rm -rf .factory/queue; date +%s > _tmp/factory/last-sweep
bash "$F" health > "$T/ft-health-doc.out" 2>&1; bd_c=$?
hdtxt="$(cat "$T/ft-health-doc.out")"; ! has "$hdtxt" '【无回执直推】' && ! has "$hdtxt" '成品水位线'; bd_d=$?
echo beta-code >> i.js; git add i.js; git commit -qm 代码直推; git push -q origin HEAD:main; git fetch -q
HBC="$(git rev-parse HEAD)"; ft_rel_review "$HBC"
o="$(bash "$F" ready rel --beta 2>&1)"; bd_e=$?
has "$o" '【无回执直推】' && has "$o" 'fac fulltest --tier auto'; bd_f=$?
o="$(FAC_NO_FULLTEST=先跳过测试版完整测试 bash "$F" ready rel --beta 2>&1)"; bd_g=$?
grep -qF '先跳过测试版完整测试' _tmp/factory/bypass.tsv; bd_h=$?
rm -rf .factory/queue; date +%s > _tmp/factory/last-sweep
bash "$F" health > "$T/ft-health-code.out" 2>&1; bd_i=$?
hctxt="$(cat "$T/ft-health-code.out")"; has "$hctxt" '【要处理】' && has "$hctxt" '【无回执直推】'; bd_j=$?
mv _tmp/factory/fulltest.tsv "$T/ft-fulltest-off.tsv"
rm -rf .factory/queue; date +%s > _tmp/factory/last-sweep
bash "$F" health > "$T/ft-health-off.out" 2>&1; bd_k=$?
hotxt="$(cat "$T/ft-health-off.out")"; ! has "$hotxt" '【无回执直推】' && ! has "$hotxt" '成品水位线'; bd_l=$?
if [ -f .factory/impact.json ]; then cp .factory/impact.json "$T/ft-impact.bak"; bd_imp=1; else bd_imp=0; fi
cat > .factory/impact.json <<'EIMP'
{"chains":[{"id":"pay","paths":["i.js"],"contracts":[],"maps":["features/flow.md"],"assertions":[]}]}
EIMP
rm -rf .factory/queue; date +%s > _tmp/factory/last-sweep
bash "$F" health > "$T/ft-health-impact.out" 2>&1; bd_m=$?
hitxt="$(cat "$T/ft-health-impact.out")"; has "$hitxt" '【要处理】' && has "$hitxt" '完整测试 VERIFIED 水位线'; bd_n=$?
if [ "$bd_imp" = 1 ]; then cp "$T/ft-impact.bak" .factory/impact.json; else rm -f .factory/impact.json; fi
mv "$T/ft-fulltest-off.tsv" _tmp/factory/fulltest.tsv
[ "$bd_a" = 0 ] && [ "$bd_b" = 0 ] && [ "$bd_c" = 0 ] && [ "$bd_d" = 0 ] && [ "$bd_e" -ne 0 ] && [ "$bd_f" = 0 ] && [ "$bd_g" = 0 ] && [ "$bd_h" = 0 ] && [ "$bd_i" -ne 0 ] && [ "$bd_j" = 0 ] && [ "$bd_k" = 0 ] && [ "$bd_l" = 0 ] && [ "$bd_m" -ne 0 ] && [ "$bd_n" = 0 ]; r=$?
[ $r = 0 ] || { echo "--beta/health a=$bd_a b=$bd_b c=$bd_c d=$bd_d e=$bd_e f=$bd_f g=$bd_g h=$bd_h i=$bd_i j=$bd_j k=$bd_k l=$bd_l m=$bd_m n=$bd_n--"; echo '--ready beta--'; printf '%s\n' "$o"; echo '--health doc--'; cat "$T/ft-health-doc.out"; echo '--health code--'; cat "$T/ft-health-code.out"; echo '--health off--'; cat "$T/ft-health-off.out"; echo '--health impact--'; cat "$T/ft-health-impact.out"; }
ok "ready --beta 分级硬闸与 health 水位线：纯文档领先放行并提醒补 L3，非文档无回执直推拦且 health 队空红告警，verify-* 加非空 chains 也启用，FAC_NO_FULLTEST 绕闸记 bypass.tsv，未启用仓不误报" $r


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


ftfx() { local d="$1"; shift; ( cd "$d" && env -u FAC_UI -u FAC_TEST_ACCOUNT -u FAC_UI_DESIGN bash "$F" fulltest "$@" ); }
# 20a. v018 返工 F1/F5：Issue #269 括号负例边界（F1 结构白名单正反样本 + 真实失败状态词/括号内失败词边界，正反机核与端到端）
FT269_POS=(
  'cli_exec：过，实跑通过（含选址失败不兜底本机、提交失败保草稿、网络失败回退与失败提示、失败报错校验）'
  'cli_exec：过（含失败提示、失败回退、失败保草稿、失败不兜底、失败报错、失败拦截、失败处理、失败告警）'
  'cli_exec：过（含失败回滚、失败重试、失败兜底、失败降级、失败恢复、失败保护）'
  'cli_exec：过（含失败不兜底本机、提交失败保草稿）'
  'cli_exec：过（覆盖失败保草稿/失败回退；失败提示）'
  'cli_exec：过（含报错提示、报错拦截、报错兜底、报错处理、报错校验、错误处理、错误提示、错误恢复、错误兜底、错误拦截、错误校验）'
  'cli_exec：PASS（含失败提示）'
  'cli_exec：OK（含失败提示）'
  'cli_exec：VERIFIED（含失败提示）'
  # 返工第 5 轮 F1/F2：括号尾部正向白名单与 #238 正态清晰度形容词正例
  'cli_exec：过 + 错误处理清楚'
  'cli_exec：过，报错提示清楚'
  'cli_exec：过，报错提示清楚，退出 0'
  'cli_exec：过（含失败提示），退出 0'
  # 返工第 8 轮 F1：组合否定语法防误伤正例
  'cli_exec：过，没出错 rc=0'
  'cli_exec：过，无异常 rc=0'
)
FT269_NEG=(
  'cli_exec：过，失败提示缺失'
  'cli_exec：过，失败回退未生效'
  'cli_exec：过，提交失败保草稿未生效'
  'cli_exec：选址失败'
  'cli_exec：过，rc=1 失败提示'
  'cli_exec：过，失败提示未能生效'
  'cli_exec：过（含失败提示，未能生效）'
  'cli_exec：过（含失败提示，没有生效）'
  'cli_exec：过（含失败提示，不生效）'
  'cli_exec：过（含失败提示，未生效）'
  'cli_exec：过（含失败提示，没生效）'
  'cli_exec：过（含失败提示，失效）'
  'cli_exec：过（含失败提示，缺失）'
  'cli_exec：过（含失败提示，缺漏）'
  'cli_exec：过（含失败提示，无效）'
  'cli_exec：过（含失败提示，错误）'
  'cli_exec：过（含失败提示，异常）'
  'cli_exec：过（含失败提示，崩溃）'
  'cli_exec：过（含失败提示，未通过）'
  'cli_exec：过（含失败提示，不通过）'
  'cli_exec：过（含失败提示，多一个词）'
  'cli_exec：过（含失败提示，fail）'
  'cli_exec：过（含失败提示，rc=1）'
  'cli_exec：过（含失败提示，exit 1）'
  'cli_exec：过（含失败提示缺失）'
  'cli_exec：过（含失败回退未生效）'
  'cli_exec：过（含失败提示，未触发）'
  'cli_exec：过（含失败提示，没出来）'
  'cli_exec：过（含失败提示，没拦截）'
  'cli_exec：过（含失败提示，未保住）'
  'cli_exec：过（含失败提示，丢失）'
  'cli_exec：过（含失败提示，exit 2）'
  'cli_exec：过（含失败提示，ERROR）'
  'cli_exec：失败（含失败提示）'
  'cli_exec：过，失败提示缺失（含失败回退）'
  'cli_exec：过，失败回退未生效（含失败提示）'
  'cli_exec：实跑（含失败提示）'
  'cli_exec：过（错误）'
  # 返工第 3 轮 F1：能力名词前的否定/缺失/遗漏前缀与英文否定前缀一律不得被剥掉，端到端降级为 INCONCLUSIVE（绝非 VERIFIED）
  'cli_exec：过（缺少失败提示）'
  'cli_exec：过（无失败提示）'
  'cli_exec：过（不支持失败提示）'
  'cli_exec：过（忘了失败提示）'
  'cli_exec：过（漏了失败提示）'
  'cli_exec：过（no失败提示）'
  # 返工第 5 轮 F1/F2：括号尾部非白名单一律拒剥，以及不了/没上线与正态形容词否定边界
  'cli_exec：过（含失败提示），通过不了'
  'cli_exec：过（含失败提示），没上线'
  'cli_exec：过（含失败提示），待确认'
  'cli_exec：过 + 错误处理不清楚'
  'cli_exec：过 + 错误处理清楚，通过不了'
  'cli_exec：过 + 错误处理清楚，没上线'
  'cli_exec：过，错误处理没做'
  # 返工第 6 轮 F1：并列正态子句剥离后的残余尾部非闭合正向白名单一律拒剥并降级 INCONCLUSIVE
  'cli_exec：过 + 错误处理清楚，待确认'
  'cli_exec：过 + 错误处理清楚，仅部分生效'
  'cli_exec：过 + 错误处理清楚，未确认'
  'cli_exec：过 + 错误处理清楚，还有问题'
  'cli_exec：过，报错提示清楚，待确认'
  'cli_exec：过 + 审批失败回滚已实拍，待确认'
  # 返工第 8 轮 F1：组合否定语法典型负例
  'cli_exec：过，出错了'
  'cli_exec：过，没效果'
  'cli_exec：过，不起效'
  'cli_exec：过，tests not run'
  'cli_exec：过，not executed'
  'cli_exec：过，never ran'
  'cli_exec：过，no effect'
  'cli_exec：过，无响应'
  'cli_exec：过，打不开'
  'cli_exec：过，走不通'
  'cli_exec：过，不达标'
  'cli_exec：过，出问题了'
)
python3 - "$H" "${FT269_POS[@]}" -- "${FT269_NEG[@]}" <<'PY269'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
args = sys.argv[2:]
i = args.index("--")
pos, neg = args[:i], args[i + 1:]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("line_proves_pass 判错：%r" % bad)
PY269
t269_lp=$?
FT269="$T/ft269"; mkdir -p "$FT269/.factory" "$FT269/ev"; git -C "$FT269" init -q
printf 'FAC_UI=no\n' > "$FT269/.factory/config"
printf '证据\n' > "$FT269/ev/1.txt"
t269_bad=""
for body in "${FT269_NEG[@]}"; do
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; t269_a=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && ! has "$o" '完整测试核验：VERIFIED' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$t269_a" -ne 0 ] || t269_bad="$t269_bad [证据-:$body rc=$t269_a]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; t269_b=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && ! has "$o" '完整测试核验：VERIFIED' && has "$o" '机械断言没有实跑记录' && [ "$t269_b" -ne 0 ] || t269_bad="$t269_bad [verdict-:$body rc=$t269_b]"
done
for body in "${FT269_POS[@]}"; do
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; t269_c=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t269_c" = 0 ] || t269_bad="$t269_bad [verdict+:$body rc=$t269_c]"
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; t269_d=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$t269_d" = 0 ] || t269_bad="$t269_bad [证据+:$body rc=$t269_d]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
done
[ -z "$t269_bad" ] && [ "$t269_lp" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F5 #269 lp=$t269_lp bad=$t269_bad--"; printf '%s\n' "$o"; }
ok "v018 F5 #269 括号负例边界（结构白名单）：括号内每个子项严格匹配白名单且无否定/失败残词才剥离，正向括号说明全判 True；未能生效/没有生效/不生效/未生效/没生效/失效/缺失/错误/异常/无效/多一个词等任一子项不合规整段不剥、全判 False；缺少/无/不支持/忘了/漏了/no 前缀与端到端证据正文均降级 INCONCLUSIVE（绝非 VERIFIED）" $r

# 20a2. v018 返工第 4 轮：F1 闭合正向领域名词白名单/平铺括号、F2 闭合正态子句与否定词加固、F3 多行 fail-closed 结算回归
FT269_F1_POS=(
  'cli_exec：过，实跑通过（含选址失败不兜底本机、提交失败保草稿、网络失败回退与失败提示、失败报错校验）'
  'cli_exec：过（覆盖接口失败重试、表单提交失败保草稿）'
)
ZWSP="$(python3 -c 'import sys; sys.stdout.write("\u200b")')"
FT269_F1_NEG=(
  'cli_exec：过（absent失败提示）'
  'cli_exec：过（missed失败提示）'
  'cli_exec：过（none失败提示）'
  'cli_exec：过（lacks失败提示）'
  'cli_exec：过（omit失败提示）'
  'cli_exec：过（gone失败提示）'
  'cli_exec：过（lost失败提示）'
  'cli_exec：过（失去失败提示）'
  'cli_exec：过（匮乏失败提示）'
  'cli_exec：过（删除失败提示）'
  'cli_exec：过（按失败处理）'
  'cli_exec：过（命令失败报错）'
  'cli_exec：过（absent（含失败提示））'
  'cli_exec：过（含失败提示）（absent）'
  'cli_exec：过，absent（含失败提示）'
  'cli_exec：过（、失败提示）'
  'cli_exec：过（失败提示、）'
  "cli_exec：过（${ZWSP}失败提示）"
  "测试${ZWSP}通过。"
  'cli_exec：过（含失败提示）gone'
  'cli_exec：过（含失败提示），但没上线'
  'cli_exec：过（）（含失败提示）'
  'cli_exec：过（含失败提示)'
  'cli_exec：过(含失败提示）'
)
FT269_F2_POS=(
  'ui_hard：过 + 审批失败回滚已实拍'
  'restart_persist：过 + 开关失败回滚单测通过'
  'cli_exec：过 + 审批失败回滚已实拍'
  'cli_exec：过 + 开关失败回滚单测通过'
  'cli_exec：过，account=tester@example.invalid rc=0'
  'cli_exec：过，commit bad12345 deadbeef rc=0'
  'ui_hard：过，页面无白屏、无闪退、不卡死'
  'cli_exec：过，页面无白屏、无闪退、不卡死'
  'cli_exec：过 + 审批失败回滚已实拍 + 开关失败重试单测通过'
  'cli_exec：过，失败回滚已实拍'
)
FT269_F2_NEG=(
  'cli_exec：过，失败重试没做'
  'cli_exec：过，失败兜底不可用'
  'cli_exec：过，缺失败回滚'
  'cli_exec：过，无失败兜底'
  'cli_exec：过 + 无审批失败回滚已实拍'
  'cli_exec：过，失败回滚未实现'
  'cli_exec：过，坏了'
  'cli_exec：过，未测'
  'cli_exec：过，失败重试形同虚设'
  'cli_exec：过 + 审批失败回滚通过不了'
)
python3 - "$H" "${FT269_F1_POS[@]}" "${FT269_F2_POS[@]}" -- "${FT269_F1_NEG[@]}" "${FT269_F2_NEG[@]}" <<'PY269F12'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
args = sys.argv[2:]
i = args.index("--")
pos, neg = args[:i], args[i + 1:]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("line_proves_pass 判错：%r" % bad)
PY269F12
t269f12_lp=$?
python3 - "$H" <<'PY269F3'
import pathlib, shutil, sys, tempfile
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
assert fulltest._classify_line_for_verdict('cli_exec：过，退出 0') == 'pass'
assert fulltest._classify_line_for_verdict('cli_exec：失败提示未能生效') == 'fail'
assert fulltest._classify_line_for_verdict('0 报错') == 'neutral'
assert fulltest.line_is_explicit_fail('cli_exec：失败提示未能生效')
d = pathlib.Path(tempfile.mkdtemp())
try:
    p1 = d / 'a.txt'; p1.write_text('cli_exec：过，退出 0\ncli_exec：失败提示未能生效\n', encoding='utf-8')
    p2 = d / 'b.txt'; p2.write_text('cli_exec：失败提示未能生效\ncli_exec：过，退出 0\n', encoding='utf-8')
    p3 = d / 'c.txt'; p3.write_text('$ pay-test\n0 报错\nrc=0 PASS\n', encoding='utf-8')
    p4 = d / 'd.txt'; p4.write_text('cli_exec：过，退出 0\nrc=1 FAIL\n', encoding='utf-8')
    p5 = d / 'e.txt'; p5.write_text('cli_exec：过，退出 0\n0 failed, 0 passed\n', encoding='utf-8')
    assert not fulltest.evidence_file_proves(str(p1))
    assert not fulltest.evidence_file_proves(str(p2))
    assert fulltest.evidence_file_proves(str(p3))
    assert not fulltest.evidence_file_proves(str(p4))
    assert not fulltest.evidence_file_proves(str(p5))
finally:
    shutil.rmtree(d)
assert not fulltest.assertion_in_verdict('cli_exec：过，退出 0\ncli_exec：失败提示未能生效\n', 'cli_exec', 'pay-test')
assert not fulltest.assertion_in_verdict('cli_exec：失败提示未能生效\ncli_exec：过，退出 0\n', 'cli_exec', 'pay-test')
assert not fulltest.assertion_in_verdict('跳过的地图行：\n- cli_exec：跳过\ncli_exec：过，退出 0\n', 'cli_exec', 'pay-test')
assert fulltest.assertion_in_verdict('好用：过 + 错误处理清楚\n跳过的地图行：\n- docs/pay-test-old.md：跳过\ncli_exec：过，退出 0\n', 'cli_exec', 'pay-test')
PY269F3
t269f3_lp=$?
t269b_bad=""
for body in "${FT269_F1_NEG[@]}" "${FT269_F2_NEG[@]}"; do
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$rc" -ne 0 ] || t269b_bad="${t269b_bad} [证据-:${body} rc=${rc}]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" '机械断言没有实跑记录' && [ "$rc" -ne 0 ] || t269b_bad="${t269b_bad} [verdict-:${body} rc=${rc}]"
done
for body in "${FT269_F1_POS[@]}" "${FT269_F2_POS[@]}"; do
  case "$body" in
    cli_exec*)
      printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
      o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
      has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || t269b_bad="${t269b_bad} [verdict+:${body} rc=${rc}]"
      ;;
  esac
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || t269b_bad="${t269b_bad} [证据+:${body} rc=${rc}]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
done
ft269_f3_bad=""
ft269_verdict_head='VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n'
for content in $'cli_exec：过，退出 0\ncli_exec：失败提示未能生效' $'cli_exec：失败提示未能生效\ncli_exec：过，退出 0' $'cli_exec：过，退出 0\nrc=1 FAIL' $'cli_exec：过，退出 0\n0 failed, 0 passed'; do
  printf '%s\n' "$content" > "$FT269/ev/cli_exec-pay-test.txt"
  printf '%b' "$ft269_verdict_head" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$rc" -ne 0 ] || ft269_f3_bad="${ft269_f3_bad} [多行证据-:${content} rc=${rc}]"
done
printf '%s\n' '$ pay-test' '0 报错' 'rc=0 PASS' > "$FT269/ev/cli_exec-pay-test.txt"
printf '%b' "$ft269_verdict_head" > "$FT269/ev/verdict"
o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || ft269_f3_bad="${ft269_f3_bad} [多行证据+ rc=${rc}]"
rm -f "$FT269/ev/cli_exec-pay-test.txt"
for content in $'cli_exec：过，退出 0\ncli_exec：失败提示未能生效' $'cli_exec：失败提示未能生效\ncli_exec：过，退出 0' $'跳过的地图行：\n- cli_exec：跳过\ncli_exec：过，退出 0'; do
  printf '%b%s\n' "$ft269_verdict_head" "$content" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" '机械断言没有实跑记录' && [ "$rc" -ne 0 ] || ft269_f3_bad="${ft269_f3_bad} [verdict多行-:${content} rc=${rc}]"
done
printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过 + 错误处理清楚\n好看：过\n跳过的地图行：\n- docs/pay-test-old.md：跳过\ncli_exec：过，退出 0\n' > "$FT269/ev/verdict"
o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || ft269_f3_bad="${ft269_f3_bad} [合法verdict+ rc=${rc}]"
[ -z "$t269b_bad" ] && [ "$t269f12_lp" = 0 ] && [ "$t269f3_lp" = 0 ] && [ -z "$ft269_f3_bad" ]; r=$?
[ $r = 0 ] || { echo "--F1/F2/F3 第4轮 lp=$t269f12_lp/$t269f3_lp bad=$t269b_bad f3=$ft269_f3_bad--"; printf '%s\n' "$o"; }
ok "v018 第4轮 F1/F2/F3：闭合正向领域名词白名单与平铺括号封死 absent/missed/none/lacks/omit/gone/lost/失去/匮乏/删除失败提示/按失败处理/命令失败报错/嵌套括号/双括号走私/括号前夹带私货/空子项/零宽字符/尾转折；闭合正态子句剥离与 LINE_NEG_RE 加固拦住失败重试没做/失败兜底不可用/缺失败回滚/无失败兜底/无审批失败回滚已实拍/失败回滚未实现/坏了/未测/形同虚设/通过不了，并保留 #238 并列正态子句与 tester@example.invalid、bad12345、页面无白屏、不卡死 正例；多行证据与 verdict fail-closed 结算（正反序混贴、rc=1 FAIL、0 failed, 0 passed、跳过的地图行藏断言头全降 INCONCLUSIVE，合法多行证据与好用：过 + 错误处理清楚 + 链外跳过照常 VERIFIED）" $r

# 20a3. v018 返工第 9/10 轮：F1 组合否定补全 + F2 双字否定回顾/零率/检查通过 + 第 10 轮 R9 F1–F4 漏放与两阶段默认拒绝全矩阵
FT9_F1_NEG=(
  'cli_exec：过，没有作用'
  'cli_exec：过，无作用'
  'cli_exec：过，毫无作用'
  'cli_exec：过，没有发挥任何作用'
  'cli_exec：过，未发挥任何作用'
  'cli_exec：过，不起任何作用'
  'cli_exec：过，未产生效果'
  'cli_exec：过，没有产生效果'
  'cli_exec：过，不产生效果'
  'cli_exec：过，没有达到效果'
  'cli_exec：过，没达到标准'
  'cli_exec：过，未达到要求'
  'cli_exec：过，没有跑成功'
  'cli_exec：过，不能通过'
  'cli_exec：过，没启动'
  'cli_exec：过，未启动'
  'cli_exec：过，没开始'
  'cli_exec：过，未开始'
  'cli_exec：过，not yet run'
  'cli_exec：过，has not been run'
  'cli_exec：过，has not been tested'
  'cli_exec：过，no tests were run'
  'cli_exec：过，0 tests ran'
  'cli_exec：过，none passed'
  'cli_exec：过，没有产生输出'
  'cli_exec：过，0 of 5 passed'
)
FT9_F2_POS=(
  'cli_exec：过，没有出错'
  'cli_exec：过，没有出错 rc=0'
  'cli_exec：过，没有出问题'
  'cli_exec：过，没有卡住'
  'cli_exec：过，不会出错'
  'cli_exec：过，不会卡住'
  'cli_exec：过，出错率 0'
  'cli_exec：过，死循环检查通过'
)
# 第 10 轮 R9 F1–F4 全部 23 条漏放样本
FT9_R9_NEG=(
  'cli_exec：过，0 tests were run'
  'cli_exec：过，0 tests were executed'
  'cli_exec：过，zero tests were run'
  'cli_exec：过，0 tests have been run'
  'cli_exec：过，none of the tests ran'
  'cli_exec：过，has yet to be run'
  'cli_exec：过，0 项测试被执行'
  'cli_exec：过，0 条用例执行'
  'cli_exec：过，0 次实跑'
  'cli_exec：过，未达预期'
  'cli_exec：过，没达预期'
  'cli_exec：过，不达预期'
  'cli_exec：过，未达要求'
  'cli_exec：过，达不到要求'
  'cli_exec：过，达不到预期'
  'cli_exec：过，达不到标准'
  'cli_exec：过，达不到效果'
  'cli_exec：过，无丝毫效果'
  'cli_exec：过，无丝毫作用'
  'cli_exec：过，没有半点效果'
  'cli_exec：过，没半点作用'
  'cli_exec：过，未带来丝毫效果'
  'cli_exec：过，没有一丁点效果'
)
# 第 10 轮：粘连/复合词/三重否定/无否定字比较级红线 + 纯良性片段无通过词判 False
FT9_R9_RED_NEG=(
  'cli_exec：过，没有出错过'
  'cli_exec：过，没有出错但没跑'
  'cli_exec：过，没有问题但失败了'
  'cli_exec：过，无卡点，丝毫没有作用'
  'cli_exec：过，并非没有出错'
  'cli_exec：过，无错误处理'
  'cli_exec：过，no error handling'
  'cli_exec：过，0 error handling'
  'cli_exec：过，Ran 0 tests in 0.000s OK'
  'cli_exec：过，低于预期'
  'cli_exec：过，结果有误'
  '没有出错'
  'no errors'
  '0 报错'
)
# 第 10 轮：日常正例防误伤样本
FT9_R9_POS=(
  'cli_exec：过，completed without error (HTTP 200, port 8080, v0.18.0, 2027-01-01 00:00:00)'
  'cli_exec：过，0 tests failed, 12 passed, 0 skipped'
  'cli_exec：过，体验不错、响应不慢、结果不会错、无需登录、输出非空'
  'cli_exec：过， --no-open --no-color'
  'cli_exec：过，Cache-Control: no-cache 与 GET /api/not-found 404 校验通过'
  'cli_exec：过，FAC_UI=no NO_COLOR=1 无界面终端输出无乱码、结果不变'
  'cli_exec：过，fac fulltest check=0（VERIFIED）'
  'test_init_mock_only_file_is_pytest_not_unittest ... ok'
  'returned exit code 0 ok'
  '0 errors passed'
  'nonzero passed'
  '0.5 passed'
)
# 第 11 轮 R11 F1/F2：剩余数值零与零百分比 + 英文 un* 否定前缀与空/假执行状态默认拒绝
FT11_NEG=(
  # R11 F1 零数值负例
  'cli_exec：过，0.0 tests were run'
  'cli_exec：过，0.00 tests passed'
  'cli_exec：过，.0 tests passed'
  'cli_exec：过，0 out of five passed'
  'cli_exec：过，0 of ten passed'
  'cli_exec：过，0 out of all passed'
  'cli_exec：过，0.0/5 passed'
  'cli_exec：过，0/0 passed'
  'cli_exec：过，0 percent passed'
  'cli_exec：过，0.0 percent passed'
  'cli_exec：过，0 pct passed'
  'cli_exec：过，0% pass rate'
  'cli_exec：过，0.0% pass rate'
  'cli_exec：过，pass rate: 0'
  'cli_exec：过，0 endpoints hit'
  'cli_exec：过，exit 0, 0.0 tests were run'
  'cli_exec：过，exit 0.0 ok'
  'cli_exec：过，0% error handling'
  # R11 F2 空/未执行状态负例
  'cli_exec：过，empty test suite passed'
  'cli_exec：过，tests empty'
  'cli_exec：过，tests remain unrun'
  'cli_exec：过，tests unexecuted'
  'cli_exec：过，checks uncalled'
  'cli_exec：过，assertions unvalidated'
  'cli_exec：过，work undone'
  'cli_exec：过，blank test suite passed'
  'cli_exec：过，void test run ok'
  'cli_exec：过，hollow check passed'
  'cli_exec：过，dummy test passed'
  'cli_exec：过，mocked pass'
  'cli_exec：过，faked pass'
  'cli_exec：过，bypassed check ok'
  'cli_exec：过，tests ignored, passed'
  'cli_exec：过，tests disabled, passed'
  'cli_exec：过，tests to be run, ok'
  'cli_exec：过，awaiting execution, ok'
  'cli_exec：过，空测试套件通过'
  'cli_exec：过，测试为空，通过'
  'cli_exec：过，空跑通过'
  'cli_exec：过，空白结果，通过'
)
FT11_POS=(
  'cli_exec：过，0.0 errors, 12 passed'
  'cli_exec：过，error rate 0.0% passed'
  'cli_exec：过，error rate 0 percent passed'
  'cli_exec：过，0% error rate, 100% pass rate OK'
  'cli_exec：过，ran 5 tests in 0.000s OK'
  'cli_exec：过，用时 0 秒，全部通过'
  'cli_exec：过，必须改 0 项，退出 0'
  'cli_exec：过，non-empty response ok'
  'cli_exec：过，unblocked flow passed'
  'cli_exec：过，unchanged config verified'
  'cli_exec：过，unittest suite passed'
  'cli_exec：过，unclaim ok'
  'cli_exec：过，listening on 0.0.0.0:8080 OK'
  'cli_exec：过，返回码 0，通过'
)
python3 - "$H" "${FT9_F2_POS[@]}" "${FT9_R9_POS[@]}" -- "${FT9_F1_NEG[@]}" "${FT9_R9_NEG[@]}" "${FT9_R9_RED_NEG[@]}" <<'PY9'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
args = sys.argv[2:]
i = args.index("--")
pos, neg = args[:i], args[i + 1:]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("line_proves_pass 判错：%r" % bad)
PY9
t9_lp=$?
t9_bad=""
# 端到端抽样：4 条 F1 负例 + 4 条第 10 轮代表性 R9 负例在证据正文与 verdict 行都降 INCONCLUSIVE；3 条 F2 正例 + 1 条第 10 轮代表性正例都 VERIFIED
for body in 'cli_exec：过，没有作用' 'cli_exec：过，没有产生效果' 'cli_exec：过，not yet run' 'cli_exec：过，0 tests ran' 'cli_exec：过，0 tests were run' 'cli_exec：过，has yet to be run' 'cli_exec：过，未达预期' 'cli_exec：过，达不到要求'; do
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$rc" -ne 0 ] || t9_bad="${t9_bad} [证据-:${body} rc=${rc}]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" '机械断言没有实跑记录' && [ "$rc" -ne 0 ] || t9_bad="${t9_bad} [verdict-:${body} rc=${rc}]"
done
for body in 'cli_exec：过，没有出错 rc=0' 'cli_exec：过，出错率 0' 'cli_exec：过，死循环检查通过' 'cli_exec：过，completed without error (HTTP 200, v0.18.0, 00:00:00)'; do
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || t9_bad="${t9_bad} [证据+:${body} rc=${rc}]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || t9_bad="${t9_bad} [verdict+:${body} rc=${rc}]"
done
printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
[ -z "$t9_bad" ] && [ "$t9_lp" = 0 ]; r=$?
[ $r = 0 ] || { echo "--第9轮 F1/F2 lp=$t9_lp bad=$t9_bad--"; printf '%s\n' "$o"; }
ok "v018 返工第 9/10 轮 F1/F2/R9：组合否定补齐中文动词+效果/作用/输出/标准/要求、情态+启动/开始/通过、英文 yet/been/no tests were run/none passed、零执行计数 0 tests ran/0 of 5 passed；第 10 轮两阶段默认拒绝全矩阵（23 条 R9 漏放 + 11 条粘连/复合词/三重否定/比较级红线 + 3 条纯良性片段判 False + 12 条日常正例防误伤判 True）；端到端抽样 8 负 4 正在证据正文与 verdict 行结论一致" $r

# 第 11 轮 R11 F1/F2：剩余数值零/零百分比与英文 un* 否定前缀/空假执行状态默认拒绝全矩阵 + 端到端抽样
python3 - "$H" "${FT11_POS[@]}" -- "${FT11_NEG[@]}" <<'PY11'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
args = sys.argv[2:]
i = args.index("--")
pos, neg = args[:i], args[i + 1:]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("R11 line_proves_pass 判错：%r" % bad)
PY11
t11_lp=$?
t11_bad=""
# 端到端抽样：5 条代表性 R11 负例在证据正文与 verdict 行都降 INCONCLUSIVE；1 条代表性 R11 正例都 VERIFIED
for body in 'cli_exec：过，0.0 tests were run' 'cli_exec：过，0 out of five passed' 'cli_exec：过，0% pass rate' 'cli_exec：过，empty test suite passed' 'cli_exec：过，tests remain unrun'; do
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" 'cli_exec-pay-test.txt 正文没有实跑/通过信号' && [ "$rc" -ne 0 ] || t11_bad="${t11_bad} [证据-:${body} rc=${rc}]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：INCONCLUSIVE' && has "$o" '机械断言没有实跑记录' && [ "$rc" -ne 0 ] || t11_bad="${t11_bad} [verdict-:${body} rc=${rc}]"
done
for body in 'cli_exec：过，0% error rate, 100% pass rate, non-empty response, ran 5 tests in 0.000s OK'; do
  printf '%s\n' "$body" > "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || t11_bad="${t11_bad} [证据+:${body} rc=${rc}]"
  rm -f "$FT269/ev/cli_exec-pay-test.txt"
  printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n%s\n' "$body" > "$FT269/ev/verdict"
  o="$(ftfx "$FT269" check "$FT269/ev" --round tok-269 --must-walk "$T/ft-mw-t1.json" 2>&1)"; rc=$?
  has "$o" '完整测试核验：VERIFIED' && [ "$rc" = 0 ] || t11_bad="${t11_bad} [verdict+:${body} rc=${rc}]"
done
printf 'VERIFIED\n轮次：tok-269\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT269/ev/verdict"
[ -z "$t11_bad" ] && [ "$t11_lp" = 0 ]; r=$?
[ $r = 0 ] || { echo "--第11轮 R11 lp=$t11_lp bad=$t11_bad--"; printf '%s\n' "$o"; }
ok "v018 返工第 11 轮 R11：F1 剩余数值零/零百分比（0.0/0.00/.0/0 out of five/0 of ten/0.0 分数/0 pct/0%/pass rate:0/0 endpoints/exit 0.0）与 F2 英文 un* 否定前缀/空假执行状态（unrun/unexecuted/uncalled/unvalidated/undone/empty/blank/void/hollow/dummy/mocked/faked/bypassed/ignored/disabled/to be run/awaiting execution/空测试套件/为空/空跑/空白结果）40 条负例全拦；18 条零错误率/零坏状态/耗时 0 秒/必须改 0 项/non-empty/unblocked/unchanged/unittest/unclaim/0.0.0.0/返回码 0 正例全放；端到端抽样 5 负 1 正在证据正文与 verdict 行结论一致" $r

# 20b. v018 返工 F2/F3/F4/F5：任务书生成一致性——有 .factory/design/home/ 即使缺 goal-trace.json 也出环节 3 段，含真实 sha、0 处 {{SHA}}、fac ui ux check（0 处 scripts/ui/ux.py / ux.py score）
FTBU="$T/ft-brief-ux"; mkdir -p "$FTBU/.agents/skills/verify-ux/features" "$FTBU/.factory/design/home"
git -C "$FTBU" init -q
printf '_tmp/\n.factory/\n' > "$FTBU/.gitignore"; echo x > "$FTBU/a"
printf -- '---\nname: verify-ux\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > "$FTBU/.agents/skills/verify-ux/SKILL.md"
printf '# 功能地图\n- [流程](flow.md)\n' > "$FTBU/.agents/skills/verify-ux/features/README.md"
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > "$FTBU/.agents/skills/verify-ux/features/flow.md"
printf 'FAC_UI=yes\n' > "$FTBU/.factory/config"
git -C "$FTBU" add -A; git -C "$FTBU" -c user.name=x -c user.email=x@example.invalid commit -qm init
FTBU_SHA="$(git -C "$FTBU" rev-parse HEAD)"
o="$(ftfx "$FTBU" --dry-run --ver 1.0.0 --account tester@example.invalid 2>&1)"; ftbu_a=$?
FTBU_BRIEF="$FTBU/_tmp/factory/fulltest/brief.md"; ftbu_bf="$(cat "$FTBU_BRIEF" 2>/dev/null)"
has "$ftbu_bf" '成品体验对抗验收（环节 3 硬闸）' && has "$ftbu_bf" 'goal-trace.json' && has "$ftbu_bf" '补齐' && has "$ftbu_bf" 'fac ui ux check' && has "$ftbu_bf" "expect-sha $FTBU_SHA " && has "$ftbu_bf" 'fac ui ux schema' && ! has "$ftbu_bf" '{{SHA}}' && ! has "$ftbu_bf" 'scripts/ui/ux.py' && ! has "$ftbu_bf" 'ux.py score'; ftbu_b=$?
printf '{"v":1}\n' > "$FTBU/.factory/design/home/goal-trace.json"
o2="$(ftfx "$FTBU" --dry-run --ver 1.0.0 --account tester@example.invalid 2>&1)"; ftbu_c=$?
has "$(cat "$FTBU_BRIEF" 2>/dev/null)" '.factory/design/home/goal-trace.json'; ftbu_d=$?
[ "$ftbu_a" = 0 ] && [ "$ftbu_b" = 0 ] && [ "$ftbu_c" = 0 ] && [ "$ftbu_d" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F5 brief a=$ftbu_a b=$ftbu_b c=$ftbu_c d=$ftbu_d--"; printf '%s\n' "$o" "$o2"; grep -n '环节 3\|{{SHA}}\|ux.py\|fac ui ux\|goal-trace' "$FTBU_BRIEF" 2>/dev/null | head -20; }
ok "v018 F5 任务书生成一致性：有 .factory/design/home/（无 goal-trace.json）仍出环节 3 成品体验段并提示补齐模块目标链路，含真实 sha、0 处 {{SHA}}、命令为 fac ui ux check、schema 指引 fac ui ux schema、0 处 scripts/ui/ux.py 与 ux.py score；补上 goal-trace.json 后列出路径" $r

# 20c. v018 返工 F5：环节 3 成品体验硬闸（含 .factory/design/home/）：缺件/84 分/veto V3/单维<75%/错 sha/错 round 全降 NOT_VERIFIED；合法合格判 VERIFIED 并记 12 列 ux_score、status --json 透出体验分
FTUX="$T/ft-ux-gate"; mkdir -p "$FTUX/.factory/design/home"; git -C "$FTUX" init -q
printf '_tmp/\n.factory/\n' > "$FTUX/.gitignore"; echo x > "$FTUX/a"
printf 'FAC_UI=yes\nFAC_TEST_ACCOUNT=tester@example.invalid\n' > "$FTUX/.factory/config"
git -C "$FTUX" add -A; git -C "$FTUX" -c user.name=x -c user.email=x@example.invalid commit -qm init
FTUX_SHA="$(git -C "$FTUX" rev-parse HEAD)"
FTUX_EV="$T/ft-ux-ev"; mkdir -p "$FTUX_EV"
printf '证据\n' > "$FTUX_EV/1.txt"
printf 'VERIFIED\n轮次：tok-ux\n体检：0\n测试账户：tester@example.invalid\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FTUX_EV/verdict"
python3 - "$T" "$FTUX_SHA" <<'PYUXV'
import copy, json, sys
t, sha = sys.argv[1], sys.argv[2]
base = {
  "v": 1, "stage": "product",
  "dimensions": {
    "D1_goal": {"max": 18, "score": 16, "evidence": "目标链路核过"},
    "D2_flow": {"max": 16, "score": 14, "evidence": "主流程走通"},
    "D3_copy": {"max": 16, "score": 14, "evidence": "文案清楚"},
    "D4_ux": {"max": 15, "score": 13, "evidence": "交互无卡点"},
    "D5_visual": {"max": 15, "score": 13, "evidence": "视觉一致"},
    "D6_reality": {"max": 20, "score": 17, "evidence": "成品真可用"},
  },
  "vetos": [], "veto_triggered": False, "findings": [],
  "goals_checked": ["G1"], "goals_missing": [],
  "questions_answered": {q: "有" for q in ("Q1","Q2","Q3","Q4","Q5","Q6","Q7","Q8","Q9","Q10")},
  "head_sha": sha, "round": "tok-ux",
}
variants = {"ok": base}
d = copy.deepcopy(base); d["dimensions"]["D1_goal"]["score"] = 15; d["dimensions"]["D6_reality"]["score"] = 15; variants["low84"] = d
d = copy.deepcopy(base); d["vetos"] = ["V3"]; variants["veto"] = d
d = copy.deepcopy(base)
d["dimensions"] = {
  "D1_goal": {"max": 18, "score": 18, "evidence": "e"}, "D2_flow": {"max": 16, "score": 16, "evidence": "e"},
  "D3_copy": {"max": 16, "score": 16, "evidence": "e"}, "D4_ux": {"max": 15, "score": 10, "evidence": "e"},
  "D5_visual": {"max": 15, "score": 15, "evidence": "e"}, "D6_reality": {"max": 20, "score": 20, "evidence": "e"},
}
variants["weak"] = d
d = copy.deepcopy(base); d["head_sha"] = "deadbeef"; variants["badsha"] = d
d = copy.deepcopy(base); d["round"] = "tok-other"; variants["badround"] = d
for name, obj in variants.items():
    open(t + "/ux-var-" + name + ".json", "w", encoding="utf-8").write(json.dumps(obj, ensure_ascii=False))
PYUXV
tux_bad=""
rm -f "$FTUX_EV/ux-review.json"
o="$(ftfx "$FTUX" check "$FTUX_EV" --round tok-ux --sha "$FTUX_SHA" --ver 1.0.0 2>&1)"; tux_a=$?
has "$o" '完整测试核验：NOT_VERIFIED' && has "$o" '缺少成品体验对抗审查报告 ux-review.json' && [ "$tux_a" -ne 0 ] || tux_bad="$tux_bad [缺件 rc=$tux_a]"
for spec in 'low84|总分 84' 'veto|vetos 非空' 'weak|未达 75%' 'badsha|head_sha 不匹配' 'badround|round 不匹配'; do
  name="${spec%|*}"; why="${spec##*|}"
  cp "$T/ux-var-$name.json" "$FTUX_EV/ux-review.json"
  o="$(ftfx "$FTUX" check "$FTUX_EV" --round tok-ux --sha "$FTUX_SHA" --ver 1.0.0 2>&1)"; tux_n=$?
  has "$o" '完整测试核验：NOT_VERIFIED' && has "$o" "$why" && [ "$tux_n" -ne 0 ] || tux_bad="$tux_bad [$name rc=$tux_n]"
done
cp "$T/ux-var-ok.json" "$FTUX_EV/ux-review.json"
o="$(ftfx "$FTUX" check "$FTUX_EV" --round tok-ux --sha "$FTUX_SHA" --ver 1.0.0 --record 2>&1)"; tux_ok=$?
has "$o" '完整测试核验：VERIFIED' && has "$o" '体验审查：通过（87/100）' && [ "$tux_ok" = 0 ] || tux_bad="$tux_bad [合格 rc=$tux_ok]"
FTUX_TSV="$FTUX/_tmp/factory/fulltest.tsv"
[ -s "$FTUX_TSV" ] && [ "$(awk -F'\t' 'END{print NF}' "$FTUX_TSV")" = 12 ] && [ "$(awk -F'\t' 'END{print $12}' "$FTUX_TSV")" = '87/100' ] || tux_bad="$tux_bad [12列 tsv 不符：$(tail -1 "$FTUX_TSV" 2>/dev/null)]"
ftfx "$FTUX" status --sha "$FTUX_SHA" --ver 1.0.0 --json > "$T/ux-status.json" 2>&1; tux_st=$?
python3 - "$T/ux-status.json" <<'PYUXS'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["passed"] is True and d["ux_score"] == "87/100", d
PYUXS
tux_sj=$?
[ "$tux_st" = 0 ] && [ "$tux_sj" = 0 ] || tux_bad="$tux_bad [status st=$tux_st sj=$tux_sj]"
[ -z "$tux_bad" ]; r=$?
[ $r = 0 ] || { echo "--F5 UX硬闸 bad=$tux_bad--"; printf '%s\n' "$o"; cat "$FTUX_TSV" 2>/dev/null; cat "$T/ux-status.json" 2>/dev/null; }
ok "v018 F5 环节 3 成品体验硬闸：含 .factory/design/home/ 缺 ux-review.json 降 NOT_VERIFIED，总分 84/veto V3/单维<75%/错 head_sha/错 round 全降 NOT_VERIFIED；合法合格 ux-review.json 判 VERIFIED 并写入 12 列 fulltest.tsv（ux_score=87/100）、status --json 返回 ux_score" $r

# 20d. v018 返工 F5/F6：FAC_UI=no CLI 项目 --cli-mode 精简核验正反（合法 3 维过、缺 Q8/低分降级、--require-ux 缺件降级）
FTCLI="$T/ft-ux-cli"; mkdir -p "$FTCLI/.factory"; git -C "$FTCLI" init -q
printf '_tmp/\n.factory/\n' > "$FTCLI/.gitignore"; echo x > "$FTCLI/a"
printf 'FAC_UI=no\n' > "$FTCLI/.factory/config"
git -C "$FTCLI" add -A; git -C "$FTCLI" -c user.name=x -c user.email=x@example.invalid commit -qm init
FTCLI_SHA="$(git -C "$FTCLI" rev-parse HEAD)"
FTCLI_EV="$T/ft-cli-ev"; mkdir -p "$FTCLI_EV"
printf '证据\n' > "$FTCLI_EV/1.txt"
printf 'VERIFIED\n轮次：tok-cli\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FTCLI_EV/verdict"
python3 - "$T" "$FTCLI_SHA" <<'PYCLIV'
import copy, json, sys
t, sha = sys.argv[1], sys.argv[2]
base = {
  "v": 1, "stage": "product",
  "dimensions": {
    "D1_goal": {"max": 35, "score": 32, "evidence": "目标核过"},
    "D2_flow": {"max": 35, "score": 32, "evidence": "流程走通"},
    "D3_copy": {"max": 30, "score": 27, "evidence": "文案清楚"},
  },
  "vetos": [], "veto_triggered": False, "findings": [],
  "goals_checked": ["G1"], "goals_missing": [],
  "questions_answered": {q: "有" for q in ("Q1","Q2","Q3","Q8","Q9")},
  "head_sha": sha, "round": "tok-cli",
}
variants = {"ok": base}
d = copy.deepcopy(base); d["questions_answered"].pop("Q8"); variants["noq8"] = d
d = copy.deepcopy(base); d["dimensions"]["D1_goal"]["score"] = 28; d["dimensions"]["D2_flow"]["score"] = 30; d["dimensions"]["D3_copy"]["score"] = 24; variants["low82"] = d
for name, obj in variants.items():
    open(t + "/cli-var-" + name + ".json", "w", encoding="utf-8").write(json.dumps(obj, ensure_ascii=False))
PYCLIV
tcli_bad=""
cp "$T/cli-var-ok.json" "$FTCLI_EV/ux-review.json"
o="$(ftfx "$FTCLI" check "$FTCLI_EV" --round tok-cli --sha "$FTCLI_SHA" --ver 1.0.0 --record 2>&1)"; tcli_a=$?
has "$o" '完整测试核验：VERIFIED' && has "$o" '体验审查：通过（91/100）' && [ "$tcli_a" = 0 ] || tcli_bad="$tcli_bad [合法 rc=$tcli_a]"
FTCLI_TSV="$FTCLI/_tmp/factory/fulltest.tsv"
[ -s "$FTCLI_TSV" ] && [ "$(awk -F'\t' 'END{print NF}' "$FTCLI_TSV")" = 12 ] && [ "$(awk -F'\t' 'END{print $12}' "$FTCLI_TSV")" = '91/100' ] || tcli_bad="$tcli_bad [12列 tsv 不符]"
for spec in 'noq8|缺题=Q8' 'low82|总分 82'; do
  name="${spec%|*}"; why="${spec##*|}"
  cp "$T/cli-var-$name.json" "$FTCLI_EV/ux-review.json"
  o="$(ftfx "$FTCLI" check "$FTCLI_EV" --round tok-cli --sha "$FTCLI_SHA" --ver 1.0.0 2>&1)"; tcli_n=$?
  has "$o" '完整测试核验：NOT_VERIFIED' && has "$o" "$why" && [ "$tcli_n" -ne 0 ] || tcli_bad="$tcli_bad [$name rc=$tcli_n]"
done
rm -f "$FTCLI_EV/ux-review.json"
o="$(ftfx "$FTCLI" check "$FTCLI_EV" --round tok-cli --sha "$FTCLI_SHA" --ver 1.0.0 --require-ux 2>&1)"; tcli_r=$?
has "$o" '完整测试核验：NOT_VERIFIED' && has "$o" '缺少成品体验对抗审查报告 ux-review.json' && [ "$tcli_r" -ne 0 ] || tcli_bad="$tcli_bad [require-ux rc=$tcli_r]"
o="$(ftfx "$FTCLI" check "$FTCLI_EV" --round tok-cli --sha "$FTCLI_SHA" --ver 1.0.0 2>&1)"; tcli_o=$?
has "$o" '完整测试核验：VERIFIED' && [ "$tcli_o" = 0 ] || tcli_bad="$tcli_bad [无件可选 rc=$tcli_o]"
[ -z "$tcli_bad" ]; r=$?
[ $r = 0 ] || { echo "--F5 CLI轻量 bad=$tcli_bad--"; printf '%s\n' "$o"; cat "$FTCLI_TSV" 2>/dev/null; }
ok "v018 F5 FAC_UI=no CLI --cli-mode：合法 3 维 ux-review.json 判 VERIFIED 并写 12 列 ux_score=91/100；缺 Q8 与总分 82 降 NOT_VERIFIED；--require-ux 缺件降 NOT_VERIFIED，不传且无文件时仍按可选放行" $r

# 20e. v018 返工 F5：waterline_active 含 .factory/design/home/ 且 ui=True 返回 True、FAC_UI=no 返回 False；fulltest.tsv 向下兼容 8/11 列旧记录与 12 列 ux_score
FTWL="$T/ft-waterline"; mkdir -p "$FTWL/.agents/skills/verify-wl" "$FTWL/.factory/design/home"; git -C "$FTWL" init -q
printf -- '---\nname: verify-wl\ndescription: d\n---\n' > "$FTWL/.agents/skills/verify-wl/SKILL.md"
printf 'FAC_UI=yes\n' > "$FTWL/.factory/config"
python3 - "$H" "$FTWL" <<'PYWL'
import pathlib, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
root = sys.argv[2]
assert fulltest.waterline_active(root) is True, "有 .factory/design/home/ 且 ui=True 应启用"
pathlib.Path(root, ".factory", "config").write_text("FAC_UI=no\n", encoding="utf-8")
assert fulltest.waterline_active(root) is False, "FAC_UI=no 不应启用"
PYWL
twl_a=$?
FTCMP="$T/ft-compat"; mkdir -p "$FTCMP/.factory" "$FTCMP/_tmp/factory"; git -C "$FTCMP" init -q
printf '_tmp/\n.factory/\n' > "$FTCMP/.gitignore"; echo x > "$FTCMP/a"
printf 'FAC_UI=no\n' > "$FTCMP/.factory/config"
git -C "$FTCMP" add -A; git -C "$FTCMP" -c user.name=x -c user.email=x@example.invalid commit -qm init
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' '2027-01-01T00:00:00Z' 1.0.0 aaaaaaa1 eng VERIFIED '能通=过;能用=过;好用=过;好看=过' '' /ev8 > "$FTCMP/_tmp/factory/fulltest.tsv"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' '2027-01-01T00:00:00Z' 1.0.0 bbbbbbb2 eng VERIFIED '能通=过;能用=过;好用=过;好看=过' '' /ev11 L2 '' '{}' >> "$FTCMP/_tmp/factory/fulltest.tsv"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' '2027-01-01T00:00:00Z' 1.0.0 ccccccc3 eng VERIFIED '能通=过;能用=过;好用=过;好看=过' '' /ev12 L3 '' '{}' '91/100' >> "$FTCMP/_tmp/factory/fulltest.tsv"
o8="$(ftfx "$FTCMP" status --sha aaaaaaa1 --ver 1.0.0 --json 2>&1)"; tc8=$?
o11="$(ftfx "$FTCMP" status --sha bbbbbbb2 --ver 1.0.0 --json 2>&1)"; tc11=$?
o12="$(ftfx "$FTCMP" status --sha ccccccc3 --ver 1.0.0 --json 2>&1)"; tc12=$?
python3 - "$o8" "$o11" "$o12" <<'PYCMP'
import json, sys
d8, d11, d12 = (json.loads(x) for x in sys.argv[1:4])
assert d8["passed"] and d8["tier"] == "L3" and d8["ux_score"] == "", d8
assert d11["passed"] and d11["tier"] == "L2" and d11["ux_score"] == "", d11
assert d12["passed"] and d12["tier"] == "L3" and d12["ux_score"] == "91/100", d12
PYCMP
tcmp_p=$?
[ "$twl_a" = 0 ] && [ "$tc8" = 0 ] && [ "$tc11" = 0 ] && [ "$tc12" = 0 ] && [ "$tcmp_p" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F5 waterline/compat a=$twl_a rc=$tc8/$tc11/$tc12 py=$tcmp_p--"; printf '%s\n' "$o8" "$o11" "$o12"; }
ok "v018 F5 waterline_active 与台账兼容：含 .factory/design/home/ 且 ui=True 启用、FAC_UI=no 不启用；fulltest.tsv 8 列旧记录默认 L3、11 列认档位、12 列透出 ux_score 且 status --json 正确读取" $r

# 20f. v018 返工 F2：非 agent-factory 普通业务项目（根目录无 scripts/ui/ux.py / assets/ux-standard/）
# 任务书生成的环节 3 自检命令必须是项目内可执行的工厂统一入口 fac ui ux check，且从外部业务仓实跑 fac ui ux check 退 0
FTEXT="$T/ft-ext-biz"; mkdir -p "$FTEXT/.agents/skills/verify-ext/features" "$FTEXT/.factory/design/home"
git -C "$FTEXT" init -q
printf '_tmp/\n.factory/\n' > "$FTEXT/.gitignore"
printf 'console.log("biz");\n' > "$FTEXT/app.js"
printf '{"name":"ext-biz","version":"1.0.0"}\n' > "$FTEXT/package.json"
printf -- '---\nname: verify-ext\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > "$FTEXT/.agents/skills/verify-ext/SKILL.md"
printf '# 功能地图\n- [流程](flow.md)\n' > "$FTEXT/.agents/skills/verify-ext/features/README.md"
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > "$FTEXT/.agents/skills/verify-ext/features/flow.md"
printf 'FAC_UI=yes\nFAC_TEST_ACCOUNT=tester@example.invalid\n' > "$FTEXT/.factory/config"
git -C "$FTEXT" add -A; git -C "$FTEXT" -c user.name=x -c user.email=x@example.invalid commit -qm init
FTEXT_SHA="$(git -C "$FTEXT" rev-parse HEAD)"
[ ! -e "$FTEXT/scripts/ui/ux.py" ] && [ ! -e "$FTEXT/assets/ux-standard" ]; ftext_nofiles=$?
o="$(ftfx "$FTEXT" --dry-run --ver 1.0.0 --account tester@example.invalid 2>&1)"; ftext_a=$?
FTEXT_BRIEF="$FTEXT/_tmp/factory/fulltest/brief.md"; ftext_bf="$(cat "$FTEXT_BRIEF" 2>/dev/null)"
has "$ftext_bf" 'fac ui ux check' && has "$ftext_bf" "expect-sha $FTEXT_SHA " && has "$ftext_bf" 'fac ui ux schema' && ! has "$ftext_bf" 'scripts/ui/ux.py' && ! has "$ftext_bf" '{{SHA}}'; ftext_b=$?
mkdir -p "$FTEXT/_tmp/evidence"
python3 - "$FTEXT/_tmp/evidence/ux-review.json" "$FTEXT_SHA" <<'PYEXTUX'
import json, sys
out, sha = sys.argv[1], sys.argv[2]
d = {
  "v": 1, "stage": "product",
  "dimensions": {
    "D1_goal": {"max": 18, "score": 16, "evidence": "目标链路核过"},
    "D2_flow": {"max": 16, "score": 14, "evidence": "主流程走通"},
    "D3_copy": {"max": 16, "score": 14, "evidence": "文案清楚"},
    "D4_ux": {"max": 15, "score": 13, "evidence": "交互无卡点"},
    "D5_visual": {"max": 15, "score": 13, "evidence": "视觉一致"},
    "D6_reality": {"max": 20, "score": 17, "evidence": "成品真可用"},
  },
  "vetos": [], "veto_triggered": False, "findings": [],
  "goals_checked": ["G1"], "goals_missing": [],
  "questions_answered": {q: "有" for q in ("Q1","Q2","Q3","Q4","Q5","Q6","Q7","Q8","Q9","Q10")},
  "head_sha": sha, "round": "tok-ext",
}
json.dump(d, open(out, "w", encoding="utf-8"), ensure_ascii=False)
PYEXTUX
ftext_py=$?
o="$( ( cd "$FTEXT" && env -u FAC_UI -u FAC_TEST_ACCOUNT -u FAC_UI_DESIGN bash "$F" ui ux check _tmp/evidence/ux-review.json --stage product --expect-sha "$FTEXT_SHA" --expect-round tok-ext ) 2>&1 )"; ftext_c=$?
has "$o" 'ok=True'; ftext_d=$?
o2="$( ( cd "$FTEXT" && env -u FAC_UI -u FAC_TEST_ACCOUNT -u FAC_UI_DESIGN bash "$F" ui ux schema --json ) 2>&1 )"; ftext_e=$?
[ "$ftext_nofiles" = 0 ] && [ "$ftext_a" = 0 ] && [ "$ftext_b" = 0 ] && [ "$ftext_py" = 0 ] && [ "$ftext_c" = 0 ] && [ "$ftext_d" = 0 ] && [ "$ftext_e" = 0 ]; r=$?
[ $r = 0 ] || { echo "--F5 外部业务仓 nofiles=$ftext_nofiles a=$ftext_a b=$ftext_b py=$ftext_py c=$ftext_c d=$ftext_d e=$ftext_e--"; printf '%s\n' "$o" "$o2"; grep -n 'fac ui ux\|scripts/ui/ux.py\|{{SHA}}' "$FTEXT_BRIEF" 2>/dev/null | head -20; }
ok "v018 返工 F2 外部业务仓：非 agent-factory 普通业务项目（根目录无 scripts/ui/ux.py / assets/ux-standard/）跑 fac fulltest --dry-run，任务书含 fac ui ux check 与 fac ui ux schema、不含 scripts/ui/ux.py；从该外部仓实跑 fac ui ux check 与 fac ui ux schema 均退 0" $r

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
# 有真技能目录就得有 .claude/.agent 的相对软链（skill_links_check 这块 fail-closed，缺了 fac ready 先拦软链）；这条验的不是软链，夹具补齐
mkdir -p .claude/skills .agent/skills; ln -s ../../.agents/skills/verify-ft .claude/skills/verify-ft; ln -s ../../.agents/skills/verify-ft .agent/skills/verify-ft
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


# 22. v014-b4 四处小修：fac accept 同家回退留用没写过代码的点名工人、替补不升按量；ciran_state 把只被取消、没有失败步的作业算没跑；
#     fac health --drop 读 leases 下的占用登记不崩；26 天的冷却收进来时钳到 8 天记，读只认 8 天以内的（fac agents 和 quota.py 同口径）。全用本地假工人和假 gh（真 jq 照 gh --json -q 的样子算 fac 给的筛选）
# （负向核对：accept 去掉“点名的不是作者、自己能用就留用”，b4a 红；去掉收费档比较，b4b、b4g 红；ciran_state 的 bad 换回“跑没跑过”，b4d1 红；
#   $CFG 换回 $CF，b4i、b4j 红；fac run 去掉钳位 b4k、b4m 红；钳位落回正好 8 天（不留 60 秒），b4m 的落盘范围和落盘那一秒连读 10 次红；cooling_file 的读上限放宽到 1 年，b4m 红）
cd "$T/r" || exit 2
mke2() {   # 假工人 <名字> <同一家（空=自己是一家）> <收费>：起一次身把自己的名字记进 $T/b4ran；验收活照 enga 写结论
  { printf '#!/usr/bin/env bash\n'; [ -z "$2" ] || printf '# 同一家：%s\n' "$2"; printf '# 收费：%s\necho %s >> "%s/b4ran"\n' "$3" "$1" "$T"; tail -n +2 "$EN/enga"; } > "$EN/$1"; chmod +x "$EN/$1"; }
mke2 pi "" 订阅; mke2 pi2 pi 订阅; mke2 pi-ant pi 按量; mke2 opencode pi 免费
mk fc 同家回退; FX="$T/r/_tmp/wt-fc"; mkdir -p _tmp/factory/fca
printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/fca/brief.md
CDDL="$HOME/.config/factory/cooldown"
cool1() { mkdir -p "$CDDL"; printf '%s %s\n' "$1" "${3:-额度用完}" > "$CDDL/$2"; }   # cool1 <恢复时刻 epoch> <工人> [原因]
acco() { local a r=""; rm -f "$T/b4ran"; FAC_AUTHOR="$1" FAC_ENGINES="$3" FAKE_VERDICT=VERIFIED bash "$F" accept fca "$2" "$FX" 60 > "$T/b4o" 2>&1; a=$?
  [ -f "$T/b4ran" ] && r="$(tr '\n' ' ' < "$T/b4ran")"; echo "$a $r"; }   # acco <作者> <点名的工人> <本机装的工人>：验一遍，输出“退出码 起身了的工人”（没起身是空，没有文件不去读）
# a. 作者是 opencode（和 pi 同一家），点名订阅档 pi：pi 没写过代码、自己能用，留用；同家的按量 pi-ant 可用也不切过去
acco opencode pi "pi pi-ant opencode" > "$T/b4r"; r="$(cat "$T/b4r")"; [ "$r" = "0 pi " ] && has "$(cat "$T/b4o")" '同家验收'; b4a=$?
[ $b4a = 0 ] || echo "--b4a ${r}-- $(head -6 "$T/b4o")"
ok "b4a accept 同家回退：点名的工人不是作者、自己能用，留用，不切到同家的按量档（${r}）" $b4a
# b. 作者是 pi，同家的 pi2 在冷却：同家只剩按量的 pi-ant，不升档，就用 pi 另开会话
cool1 "$(( $(date +%s) + 7200 ))" pi2; acco pi pi "pi pi2 pi-ant" > "$T/b4r"; r="$(cat "$T/b4r")"; [ "$r" = "0 pi " ]; b4b=$?
[ $b4b = 0 ] || echo "--b4b ${r}-- $(head -6 "$T/b4o")"
ok "b4b accept 同家回退：没有不高于它的收费档的替补，就用点名的这家另开会话，不把订阅升到按量（${r}）" $b4b
# c. 同档（pi2 订阅）、更低档（opencode 免费）的替补没写过代码、能用：照旧换过去
rm -f "$CDDL/pi2"; acco pi pi "pi pi2 pi-ant" > "$T/b4r"; c1="$(cat "$T/b4r")"; [ "$c1" = "0 pi2 " ]; x1=$?
acco pi pi "pi opencode" > "$T/b4r"; c2="$(cat "$T/b4r")"; [ "$c2" = "0 opencode " ]; x2=$?
[ $x1 = 0 ] && [ $x2 = 0 ]; b4c=$?; [ $b4c = 0 ] || echo "--b4c ${c1}/${c2}-- $(head -6 "$T/b4o")"
ok "b4c accept 同家回退：有同档或更低档、没写过代码的替补，照旧换过去（${c1}/${c2}）" $b4c
# e. 有异族能用：照旧拒绝同家验收，一个工人都不起
acco pi pi "pi enga" > "$T/b4r"; r="$(cat "$T/b4r")"; [ "${r%% *}" != 0 ] && [ -z "${r#* }" ] && has "$(cat "$T/b4o")" '换一家验'; b4e=$?
[ $b4e = 0 ] || echo "--b4e ${r}-- $(head -6 "$T/b4o")"
ok "b4e 有异族能用时照旧拒绝同家验收（${r}）" $b4e
# f. 异族只是短冷却：等它，不降级同家验收
cool1 "$(( $(date +%s) + 600 ))" enga; FAC_CROSS_FAMILY=strict acco pi pi "pi enga" > "$T/b4r"; r="$(cat "$T/b4r")"; [ "${r%% *}" != 0 ] && [ -z "${r#* }" ] && has "$(cat "$T/b4o")" '不降级同家验收'; b4f=$?
[ $b4f = 0 ] || echo "--b4f ${r}-- $(head -6 "$T/b4o")"
ok "b4f 异族只是短冷却时照旧不降级同家验收（${r}）" $b4f
# g. 异族全长冷却才临时退回同家：同家只剩按量就不升档、用点名的这家；有同档替补照旧换过去
cool1 "$(( $(date +%s) + 7200 ))" enga; acco pi pi "pi pi-ant enga" > "$T/b4r"; r="$(cat "$T/b4r")"; [ "$r" = "0 pi " ]; b4g=$?
acco pi pi "pi pi2 enga" > "$T/b4r"; g2="$(cat "$T/b4r")"; rm -f "$CDDL/enga"; [ $b4g = 0 ] && [ "$g2" = "0 pi2 " ]; b4g2=$?
[ $b4g2 = 0 ] || echo "--b4g ${r}/${g2}-- $(head -6 "$T/b4o")"
ok "b4g 异族全长冷却退回同家：不升按量（${r}），有同档替补照旧换（${g2}）" $b4g2
# h. 默认 prefer：异族短冷却或泵回退标记放行并记同家验收；同家免费替补 opencode 并发满（FAC_CAP_OPENCODE=1）时 eng_free 跳过它留用 pi
cool1 "$(( $(date +%s) + 600 ))" enga; acco pi pi "pi enga" > "$T/b4r"; r="$(cat "$T/b4r")"; [ "$r" = "0 pi " ] && has "$(cat "$T/b4o")" '同家验收'; h1=$?
rm -f "$CDDL/enga"; FAC_CROSS_FAMILY_FALLBACK=1 acco pi pi "pi enga" > "$T/b4r"; r2="$(cat "$T/b4r")"; [ "$r2" = "0 pi " ] && has "$(cat "$T/b4o")" '同家验收'; h2=$?
mkdir -p "$HOME/.config/factory/leases"; printf '{"engine":"opencode","kind":"worker","held":"自检","place_type":"local"}\n' > "$HOME/.config/factory/leases/b4h-opencode.json"
FAC_CAP_OPENCODE=1 acco pi pi "pi opencode" > "$T/b4r"; r3="$(cat "$T/b4r")"; [ "$r3" = "0 pi " ] && has "$(cat "$T/b4o")" '同家验收'; h3=$?
rm -f "$HOME/.config/factory/leases/b4h-opencode.json"
[ $h1 = 0 ] && [ $h2 = 0 ] && [ $h3 = 0 ]; b4h=$?
[ $b4h = 0 ] || echo "--b4h ${r}/${r2}/${r3}-- $(head -8 "$T/b4o")"
ok "b4h accept 默认 prefer：异族短冷却或泵回退标记放行同家验收；同家免费替补 opencode 并发满时 eng_free 跳过它留用 pi（${r}/${r2}/${r3}）" $b4h

# d. ciran_state：被取消的作业没有一步失败/超时，算没跑（跑过 Set up job、checkout 也算）；作业自己失败/超时、或有一步失败/超时，照实报结论
mkdir -p "$T/b4jq"; cat > "$T/b4jq/gh" <<'EGH'
#!/usr/bin/env bash
# 假 gh：run view <运行号> --json jobs,conclusion 把 $CI_JOBS 的作业表交给真 jq，照 gh --json -q 的样子算 fac 给的筛选；别的照答 0
[ "$1 $2 $4 $5 $6" = "run view --json jobs,conclusion -q" ] && [ -n "${CI_JOBS:-}" ] || { echo 0; exit 0; }
printf '%s\n' "$CI_JOBS" | jq -r "$7"
EGH
chmod +x "$T/b4jq/gh"
{ sed -n '/^ciran_state() {/,/^ciran_failed_jobs()/p' "$H/scripts/fac" | sed '$d'; printf 'ciran_state "%s" 9\n' "$T/r"; } > "$T/b4cifn.sh"
cst() { ( export PATH="$T/b4jq:$PATH" CI_JOBS="$1"; bash "$T/b4cifn.sh" ); }   # cst <一趟运行的作业表 JSON>：照 fac 的 ciran_state 判
SUP='{"name":"Set up job","status":"completed","conclusion":"success"},{"name":"Checkout","status":"completed","conclusion":"success"}'
FAIL='{"name":"Run tests","status":"completed","conclusion":"failure"}'
d1="$(cst '{"conclusion":"cancelled","jobs":[{"name":"check (macos-latest)","conclusion":"cancelled","steps":['"$SUP"',{"name":"Run tests","status":"cancelled","conclusion":"cancelled"}]}]}')"
d2="$(cst '{"conclusion":"failure","jobs":[{"name":"check (ubuntu-latest)","conclusion":"cancelled","steps":['"$SUP","$FAIL"']}]}')"
d3="$(cst '{"conclusion":"failure","jobs":[{"name":"check (ubuntu-latest)","conclusion":"failure","steps":['"$SUP","$FAIL"']}]}')"
d4="$(cst '{"conclusion":"timed_out","jobs":[{"name":"check (ubuntu-latest)","conclusion":"timed_out","steps":['"$SUP"',{"name":"Run tests","status":"completed","conclusion":"cancelled"}]}]}')"
d5="$(cst '{"conclusion":"cancelled","jobs":[{"name":"a","conclusion":"cancelled","steps":['"$SUP"']},{"name":"b","conclusion":"cancelled","steps":['"$SUP"']}]}')"
d6="$(cst '{"conclusion":"failure","jobs":[{"name":"a","conclusion":"cancelled","steps":['"$SUP"']},{"name":"b","conclusion":"failure","steps":['"$SUP","$FAIL"']}]}')"
d7="$(cst '{"conclusion":"cancelled","jobs":[{"name":"c","conclusion":"cancelled","steps":['"$SUP"',{"name":"Run tests","status":"completed","conclusion":"timed_out"}]}]}')"
[ "$d1" = "notrun check (macos-latest)" ]; b4d1=$?; [ $b4d1 = 0 ] || echo "--b4d1 ${d1}（jq: $(command -v jq || echo 没装)）--"
ok "b4d1 CI 作业被取消、跑过 Set up job 和 checkout 但没有一步失败：算没跑（notrun）" $b4d1
[ "$d2" = failure ] && [ "$d3" = failure ] && [ "$d4" = timed_out ] && [ "$d6" = failure ] && [ "$d7" = cancelled ]; b4d2=$?
[ $b4d2 = 0 ] || echo "--b4d2 ${d2}/${d3}/${d4}/${d6}/${d7}--"
ok "b4d2 CI 作业自己失败/超时、被取消可有一步失败/超时、或别的作业真失败：照实报结论，不当没跑（${d2}/${d3}/${d4}/${d6}/${d7}）" $b4d2
[ "$d5" = "notrun a、b" ]; b4d3=$?
ok "b4d3 一趟里几个作业都是干干净净被取消的：一起列进没跑（${d5}）" $b4d3

# i. fac health --drop：记录里的占用登记在本机 leases 目录下，不崩，过得了 fac 这边的核对（往下交给驱动，驱动见本机没有要丢的引用才拒）；不在的照旧拒
D="$T/r/_tmp/factory/dj/out-wk"; mkdir -p "$D" "$HOME/.config/factory/leases"; : > "$HOME/.config/factory/leases/dj-wk.json"; : > "$T/b4-elsewhere.json"
drec() { printf 'FAC_PLACE_CONN=pc\nFAC_JOB=dj\nFAC_ENGINE=wk\nFAC_WORKTREE=%s\nFAC_DROP_SHA=%s\nFAC_LEASE_FILE=%s\n' "$FX" "$(git -C "$FX" rev-parse HEAD)" "$1" > "$D/discard.env"; }
drec "$HOME/.config/factory/leases/dj-wk.json"; bash "$F" health --drop dj wk > "$T/b4o" 2>&1; a=$?; oa="$(cat "$T/b4o")"
has "$oa" '本机没有 refs/fac/dj' && ! has "$oa" 'unbound variable' && ! has "$oa" '不丢：记录里的占用登记'; b4i=$?
[ $b4i = 0 ] || echo "--b4i rc=${a}-- $(head -6 "$T/b4o")"
ok "b4i health --drop：占用登记在本机 leases 目录下的，不报 CF: unbound variable，过得了核对交到驱动（rc=${a}）" $b4i
drec "$T/b4-elsewhere.json"; bash "$F" health --drop dj wk > "$T/b4o" 2>&1; a=$?; oa="$(cat "$T/b4o")"
has "$oa" '不在本机 leases 目录里' && ! has "$oa" 'unbound variable' && [ $a -ne 0 ]; b4j=$?
[ $b4j = 0 ] || echo "--b4j rc=${a}-- $(head -6 "$T/b4o")"
ok "b4j health --drop：占用登记不在本机 leases 目录里的照旧拒下，远程没动（rc=${a}）" $b4j
rm -rf "$T/r/_tmp/factory/dj"

# k. fac run 收冷却：工人报 26 天（月度重置），钳到 8 天记、原因照留、说一声；报 1 年以外的、非数字的、过去时刻的才是写坏了，不记
cat > "$EN/cool26" <<'ECD'
#!/usr/bin/env bash
printf '%s 月度重置\n' "${FAKE_CD:-$(( $(date +%s) + 2246400 ))}" > "$3/cooldown"; echo 1 > "$3/rc"; exit 1
ECD
chmod +x "$EN/cool26"; mkdir -p _tmp/factory/cj; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/cj/brief.md
rm -f "$CDDL/cool26"; FAC_ENGINES=cool26 bash "$F" run cool26 cj "$FX" 60 审查 > "$T/b4o" 2>&1; a=$?
now=$(date +%s); t="$(awk '{print $1}' "$CDDL/cool26" 2>/dev/null)"; w="$(cut -s -d' ' -f2- "$CDDL/cool26" 2>/dev/null)"
[ -n "$t" ] && [ "$t" -gt "$now" ] && [ "$t" -le $(( now + 691200 )) ] && [ "$w" = 月度重置 ] && has "$(cat "$T/b4o")" '最多按 8 天记'; b4k=$?
[ $b4k = 0 ] || echo "--b4k rc=${a} t=${t} w=${w}-- $(head -6 "$T/b4o")"
ok "b4k fac run 收到 26 天的冷却：钳到 8 天记下，原因照留，说一声最多按 8 天记（到 ${t}）" $b4k
b4l=0; for g in 99999999999 abc 1; do rm -f "$CDDL/cool26"; FAKE_CD=$g FAC_ENGINES=cool26 bash "$F" run cool26 cj "$FX" 60 审查 > "$T/b4o" 2>&1
  [ ! -e "$CDDL/cool26" ] || { b4l=1; echo "--b4l ${g} 记下了: $(cat "$CDDL/cool26")--"; }; done
ok "b4l fac run 收到 1 年以外的、非数字的、过去时刻的冷却：当写坏了，不记" $b4l
# m. 冷却读口径只有一个：fac agents 和 quota.py（fac next、泵、dispatch 共用的 engine_block_line）都只认 8 天以内的冷却文件，谁也不多认，不会一边报冷却、一边派进去。
#    b4k 落盘的（26 天钳到 8 天以内，离上限留 60 秒）：两边都算冷却中，到点时刻都照文件上写的；手写 8 天以内的：两边都算；手写上去的超 8 天的：两边都不算在冷却；
#    报 1 年以外的垃圾时刻：fac run 不记，两边都不算在冷却。落盘那一秒里连着读 10 次也一样：读侧只认严格小于 8 天的，正好落在 8 天上限上的那份同一秒读不到
arow() { FAC_ENGINES="$1" bash "$F" agents > "$T/b4o" 2>&1; grep "^$1：" "$T/b4o"; }   # fac agents 里这家的那一行（表格按空格对齐）
mkdir -p "$T/b4dt"; printf '#!/usr/bin/env bash\n[ "$*" = "+%%s" ] && [ -n "${FAKE_NOW:-}" ] && { printf "%%s\\n" "$FAKE_NOW"; exit 0; }\nexec "%s" "$@"\n' "$(command -v date)" > "$T/b4dt/date"; chmod +x "$T/b4dt/date"   # 假 date：只接 +%s，答 ${FAKE_NOW}；别的照转真 date
arow_at() { PATH="$T/b4dt:$PATH" FAKE_NOW="$2" FAC_ENGINES="$1" bash "$F" agents > "$T/b4o" 2>&1; grep "^$1：" "$T/b4o"; }   # 同 arow，读的那一秒钉成 <落盘的那一秒>
acool_at() { has "$(arow_at "$1" "$2")" "冷却中：额度用完，到 $3 恢复（月度重置）"; }   # 钉在 $2 那一秒读，fac agents 报它冷却中、到点照文件上写的
afree() { local r; r="$(arow "$1")"; [[ "$r" =~ ^"$1："[[:space:]]+可用[[:space:]] ]]; }   # fac agents 报它可用（状态列是“可用”）
acool() { has "$(arow "$1")" "冷却中：额度用完，到 $2 恢复（月度重置）"; }   # fac agents 报它冷却中、到点时刻照文件上写的（acool <工人> <MM-DD HH:MM>）
qcool() { python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import quota; b = quota.engine_block_line("", sys.argv[2], priority=True); print("cat=%s until=%s say=%s" % (b[1], b[2], b[0]))' "$H/scripts" "$1" 2>&1; }   # quota.py 读侧的判定：类别、恢复时刻、整行
qat() { python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import quota; b = quota.engine_block_line("", sys.argv[2], priority=True, now=float(sys.argv[3]) + int(sys.argv[4]) / 10.0); print("cat=%s until=%s" % (b[1], b[2]))' "$H/scripts" "$1" "$2" "$3" 2>&1; }   # 同 qcool，读的时刻钉在 $2 那一秒过了 $3/10 秒
qfree() { case "$(qcool "$1")" in cat=cooling*) return 1;; cat=*) return 0;; *) return 1;; esac; }   # quota.py 跑出了结果、且不因冷却挡
wfile() { python3 -c 'import sys,time; print(time.strftime("%m-%d %H:%M", time.localtime(int(sys.argv[1]))))' "$1"; }   # 跨天的恢复时刻 → MM-DD HH:MM（fac 的 fmt_when 和 quota.py 的 cooling_clock 都这么写）
msec() { python3 -c 'import os,sys; print(int(os.stat(sys.argv[1]).st_mtime))' "$1" 2>/dev/null; }   # 文件落盘的那一秒
rm -f "$CDDL/cool26"; FAC_ENGINES=cool26 bash "$F" run cool26 cj "$FX" 60 审查 > "$T/b4o" 2>&1   # 再收一次 26 天的（b4l 收尾时把 b4k 落盘的那份删了）
t="$(awk '{print $1}' "$CDDL/cool26")"; w8="$(wfile "$t")"; now=$(date +%s); land="$(msec "$CDDL/cool26")"
[ -n "$t" ] && [ "$t" -ge $(( now + 691200 - 120 )) ] && [ "$t" -le $(( now + 691200 - 1 )) ]; m0=$?   # 落盘的离 8 天上限 60 秒（fac run 落盘后一会儿才回到这儿，下限放宽到 120 秒）
[ -n "$t" ] && acool cool26 "$w8"; m1=$?
[ "$(qcool cool26)" = "cat=cooling until=${t} say=cool26 先不选：到 ${w8} 恢复（月度重置）" ]; m2=$?
# 落盘那一秒里连着读 10 次（不 sleep 避开临界秒）：fac agents 的钟钉在落盘那一秒，quota.py 的钟在这一秒里从 0 走到 0.9；每次两边都算冷却中、到点同一个
m6=0; m6w=""; for i in 0 1 2 3 4 5 6 7 8 9; do q6="$(qat cool26 "$land" "$i")"
  acool_at cool26 "$land" "$w8" && [ "$q6" = "cat=cooling until=${t}" ] || { m6=$(( m6 + 1 )); m6w="${m6w} 第${i}次 fac=[$(arow_at cool26 "$land" | cut -f1-2)] quota=${q6}；"; }; done
[ "$m6" = 0 ]; m6=$?
t2=$(( $(date +%s) + 172800 )); w2="$(wfile "$t2")"; cool1 "$t2" pi 月度重置
acool pi "$w2" && [ "$(qcool pi)" = "cat=cooling until=${t2} say=pi 先不选：到 ${w2} 恢复（月度重置）" ]; m3=$?
cool1 "$(( $(date +%s) + 2246400 ))" pi 月度重置; f4="$(arow pi)"; q4="$(qcool pi)"; afree pi && qfree pi; m4=$?
rm -f "$CDDL/pi" "$CDDL/cool26"; FAKE_CD=99999999999 FAC_ENGINES=cool26 bash "$F" run cool26 cj "$FX" 60 审查 > "$T/b4o" 2>&1
[ ! -e "$CDDL/cool26" ] && afree cool26 && qfree cool26; m5=$?
[ $m0 = 0 ] && [ $m1 = 0 ] && [ $m2 = 0 ] && [ $m3 = 0 ] && [ $m4 = 0 ] && [ $m5 = 0 ] && [ $m6 = 0 ]; b4m=$?
[ $b4m = 0 ] || echo "--b4m 落盘离 8 天上限 60 秒 ${m0}（t=${t} now=${now} 落盘那一秒 ${land}）/ 钳位落盘 fac=${m1} quota=${m2} / 落盘那一秒连读 10 次 ${m6}${m6w} / 手写 2 天 ${m3} / 手写 26 天 fac=${f4} quota=${q4} ${m4} / 1 年外 ${m5}--"
ok "b4m 冷却读口径一致：经 fac run 钳到 8 天以内（离上限 60 秒）落盘的、手写 8 天以内的，fac agents 和 quota.py 都算冷却中、到点照文件上写的（${w8}），落盘那一秒里连读 10 次也一样；手写超 8 天的、报 1 年以外没记的，两边都不算在冷却" $b4m
b4n=0; for g in 99999999999 abc 1; do cool1 "$g" pi 月度重置; afree pi && qfree pi || { b4n=1; echo "--b4n ${g} fac=$(arow pi) quota=$(qcool pi)--"; }; done; rm -f "$CDDL/pi" "$CDDL/pi2"
ok "b4n 已有的 1 年以外的、非数字的、过去时刻的冷却：不算在冷却，fac agents 报可用，quota.py 也不算" $b4n
# 23. v017 合进主线后非阻断同步主仓代码图谱（land_sync_codegraph）与 fac run 尾段复用 codegraph.should_auto_init
# 全程离线：FAC_HOME 隔离、假的 FAC_CODEGRAPH_BIN 每次调用记一行「子命令 目录」、FAC_SPANNERCG_BIN 指向不存在的路径、不继承 FAC_CODEGRAPH / FAC_CODEGRAPH_AUTO_INIT；
# 夹具放一份 .factory/topology.json 画成 Tier 2（auto 下 provider 才是 codegraph；小仓默认 Tier 3 会整个跳过、CLI 一次都不调）
# （负向核对：拿掉 land 里两处 land_sync_codegraph，a1、a4 必红；拿掉 land_sync_codegraph 里的快进，a1、a3、a4 必红（sync 被调时主检出 HEAD 还落后、刚合入文件未落盘）；
#   fac run 尾段改回手写 auto_raw，b2 必红；off 判断拿掉，a2 红（python3 包装记到 codegraph.py 调用）；脏树不快进也不 sync，a6 红；非阻断的 || true 和丢输出拿掉，a3 红）
printf '{}\n' > .factory/topology.json; grep -v '^FAC_CHECK=' .factory/config > "$T/cgcfg"; echo 'FAC_CHECK=true' >> "$T/cgcfg"; cp "$T/cgcfg" .factory/config; commit_factory
CG_HOME="$HOME/.config/factory"; mkdir -p "$T/cgbin" "$CG_HOME"; printf '.codegraph/\n' >> .git/info/exclude   # 隔离的 FAC_HOME 用夹具自己的假家目录配置（开工闸的 M2 缓存在这里；宿主机的授权文件带不进来）
cat > "$T/cgbin/codegraph" <<'E'
#!/usr/bin/env python3
# 假 codegraph：认 status / init / sync / affected / impact，每次调用往 CG_LOG 记一行「子命令 目录」；
# sync 另外往 CG_SYNC_LOG 记一行「HEAD|目录|CG_WATCH 里已落盘的文件（逗号分隔）」，用来核 sync 被调那一刻主检出已快进到 origin/main、新合入文件已落盘；
# CG_FAIL=1 时输出 JSON 和 Traceback 噪音、退 1
import os, subprocess, sys
a = sys.argv[1:]
head = ""
try:
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], stderr=subprocess.DEVNULL, text=True).strip()
except Exception:
    pass
have = ",".join(x for x in os.environ.get("CG_WATCH", "").split() if os.path.exists(x))
if os.environ.get("CG_LOG"):   # 先记账再看坏不坏：退 1 的那次调用也要数得出来
    with open(os.environ["CG_LOG"], "a", encoding="utf-8") as f: f.write("%s %s\n" % (a[0] if a else "", os.getcwd()))
if a[:1] == ["sync"] and os.environ.get("CG_SYNC_LOG"):
    with open(os.environ["CG_SYNC_LOG"], "a", encoding="utf-8") as f: f.write("%s|%s|%s\n" % (head, os.getcwd(), have))
if os.environ.get("CG_FAIL"):
    print('{"ok": false, "degraded_reason": "fake codegraph 崏了"}'); sys.stderr.write("Traceback (most recent call last):\nfake codegraph 崏了\n"); sys.exit(1)
if a[:1] == ["status"]: print('{"ok": true, "pendingChanges": {"added": 0, "modified": 0, "removed": 0}, "worktreeMismatch": null, "rebuildInProgress": false, "index": {"state": "complete", "filesNeedingReindex": 0}}')
elif a[:1] == ["init"]: os.makedirs(".codegraph", exist_ok=True); print('{"ok": true}')
elif a[:1] == ["sync"]: os.makedirs(".codegraph", exist_ok=True)
elif a[:1] == ["affected"]: sys.stdin.read(); print('{"ok": true, "affectedTests": [], "crossTierFiles": []}')
elif a[:1] == ["impact"]: print('{"ok": true, "affected": [], "definitions": []}')
else: sys.stderr.write("假 codegraph 不认识 %s\n" % a); sys.exit(2)
E
chmod +x "$T/cgbin/codegraph"; CGLOG="$T/cg.log"; CGSYNC="$T/cgsync.log"
cge() { env -u FAC_CODEGRAPH -u FAC_CODEGRAPH_AUTO_INIT FAC_HOME="$CG_HOME" FAC_CODEGRAPH_BIN="$T/cgbin/codegraph" FAC_SPANNERCG_BIN="$T/没有这个目录/spannercg" CG_LOG="$CGLOG" CG_SYNC_LOG="$CGSYNC" "$@"; }   # 隔离后的环境里跑
cgcalls() { if [ $# -ge 2 ]; then grep -cxF -- "$1 $2" "$CGLOG" 2>/dev/null || true; else grep -c -- "^$1 " "$CGLOG" 2>/dev/null || true; fi; }   # 日志里的调用行数：cgcalls <子命令> 数这个子命令调了几次，cgcalls <子命令> <目录> 只数在这个目录里调的（没有日志算 0）
cgsyncat() { local dir="$1" exp="$2" want="" f h d have lh="" lv=""; shift 2; for f in "$@"; do want="${want:+$want,}$f"; done   # 最后一次在主仓目录的 sync 调用：当时 HEAD、已落盘文件
  [ -s "$CGSYNC" ] || return 1
  while IFS='|' read -r h d have; do [ "$d" = "$dir" ] && { lh="$h"; lv="$have"; }; done < "$CGSYNC"
  [ "$lh" = "$exp" ] && [ "$lv" = "$want" ]; }
cgnonoise() { ! grep -qE 'Traceback|degraded_reason|"ok"' "$1"; }   # 这份输出里没有 Traceback / 图谱 JSON
# 用例 B：fac run 尾段备工作树图谱时，建不建主仓索引问 codegraph.should_auto_init——未授权不建；本机全局授权（codegraph-configured 的 mcp_installed: true）且 CLI 找得到就建；明写 AUTO_INIT=off 不建
cgrun() { local j="$1"; shift; rm -f "$CGLOG"; mkdir -p "_tmp/factory/$j"; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse --short HEAD)" > "_tmp/factory/$j/brief.md"; cge "$@" FAKE_SAY='结论：YES' bash "$F" run engb "$j" "$PWD" 60 审查 > "$T/cgr-$j.out" 2>&1; p="$?"; cp "$CGLOG" "$T/cgr-$j.log" 2>/dev/null; true; }   # cgrun <活名> [VAR=值...]：审查活走一遍 fac run，退出码记在 p
rm -f "$CG_HOME/codegraph-configured"; cgrun cgr1; p1=$p; [ $p1 = 0 ] && [ "$(cgcalls init)" = 0 ]; b1=$?
printf 'configured_at: 2026-01-01T00:00:00Z\nmcp_installed: true\n' > "$CG_HOME/codegraph-configured"; cgrun cgr2; p2=$p; [ $p2 = 0 ] && [ "$(cgcalls init)" -ge 1 ] && [ "$(cgcalls sync)" -ge 1 ]; b2=$?
rm -rf .codegraph; cgrun cgr3 FAC_CODEGRAPH_AUTO_INIT=off; p3=$p; [ $p3 = 0 ] && [ "$(cgcalls init)" = 0 ]; b3=$?
[ $b1 = 0 ] && [ $b2 = 0 ] && [ $b3 = 0 ]; b=$?
[ $b = 0 ] || { echo "--cgr run 退出码 ${p1}/${p2}/${p3} 断言 ${b1}/${b2}/${b3}--"; for i in 1 2 3; do echo "--cgr$i CLI 日志：$(tr '\n' ';' 2>/dev/null < "$T/cgr-cgr$i.log") 降级：$(grep -o '【代码图谱.*' "$T/cgr-cgr$i.out" 2>/dev/null | head -2 | tr '\n' ';')--"; done; }
ok "b4o fac run 尾段备工作树图谱复用 should_auto_init：隔离 FAC_HOME 未授权不调 init（status 照问）；本机已全局授权（codegraph-configured）自动 init + sync；已授权但明写 FAC_CODEGRAPH_AUTO_INIT=off 不调 init" $b
mkdir -p .codegraph   # 主仓已有索引目录（配合 sync-root 只 sync 不建库的路径）
# 用例 A：fac land 单件 / --batch 合进主线后各同步一次主仓图谱（sync-root，CLI 在主仓目录里跑 sync）；FAC_CODEGRAPH=off 不调；CLI 退 1 合入照旧退 0、输出里不带噪音
cgmk() { mk "$1" "$1"; bash "$F" receipt "wt-$1" --user 看过了 >/dev/null 2>&1; }   # 一件能合的活：工作树 + 用户回执
cgkeep() { local n="$1"; local j; for j in out err; do cp "$T/cgl.$j" "$T/cgl-$n.$j" 2>/dev/null; done; cp "$CGLOG" "$T/cgl-$n.log" 2>/dev/null; cp "$CGSYNC" "$T/cgl-$n.sync" 2>/dev/null; true; }   # 这一件的输出和 CLI 日志留一份（cgl-<号>），红了好查
cgland() { rm -f "$CGLOG" "$CGSYNC"; echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; cge "$@" > "$T/cgl.out" 2> "$T/cgl.err"; q="$?"; cgkeep "$CGN"; }   # 单件 land：stdout / stderr 分开存，退出码记在 q
# 假 python3 包装（只给 a2 用）：参数里带 codegraph.py 就记账，随后 exec 真 python3；用来证明 FAC_CODEGRAPH=off 时根本不起 codegraph.py
REALPY="$(command -v python3)"; mkdir -p "$T/cgpybin"
printf '#!/bin/sh\ncase " $* " in *codegraph.py*) printf "%%s\\n" "$*" >> "%s" ;; esac\nexec "%s" "$@"\n' "$T/cgpy.log" "$REALPY" > "$T/cgpybin/python3"; chmod +x "$T/cgpybin/python3"
CGN=1; cgmk cga1; cgland CG_FAIL=1 CG_WATCH=cga1 bash "$F" land "$T/r/_tmp/wt-cga1" 标题 "$T/body"; q1=$q; [ $q1 = 0 ] && [ "$(cgcalls sync "$T/r")" = 1 ] && cgsyncat "$T/r" "$(git -C "$T/r" rev-parse origin/main)" cga1 && cgnonoise "$T/cgl.out" && cgnonoise "$T/cgl.err" && [ ! -d "$T/r/_tmp/wt-cga1" ]; a1=$?
CGN=2; rm -f "$T/cgpy.log"; cgmk cga2; cgland PATH="$T/cgpybin:$PATH" FAC_CODEGRAPH=off bash "$F" land "$T/r/_tmp/wt-cga2" 标题 "$T/body"; q2=$q; [ $q2 = 0 ] && [ ! -e "$CGLOG" ] && [ ! -e "$T/cgpy.log" ]; a2=$?   # 关着：连日志文件都不该有（python 都不起）
CGN=3; cgmk cga3; cgland CG_WATCH=cga3 bash "$F" land "$T/r/_tmp/wt-cga3" 标题 "$T/body"; q3=$q; [ $q3 = 0 ] && [ "$(cgcalls sync "$T/r")" = 1 ] && cgsyncat "$T/r" "$(git -C "$T/r" rev-parse origin/main)" cga3 && cgnonoise "$T/cgl.out" && [ ! -d "$T/r/_tmp/wt-cga3" ]; a3=$?
cgbatch() { local a="$1" b="$2"; shift 2; rm -f "$CGLOG" "$CGSYNC"; echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep   # 两件的说明文件（第一行标题、空一行、正文）
  printf '合 %s\n\n正文\n' "$a" > "$T/cglm-$a"; printf '合 %s\n\n正文\n' "$b" > "$T/cglm-$b"; cge "$@" bash "$F" land --batch "$T/r/_tmp/wt-$a=$T/cglm-$a" "$T/r/_tmp/wt-$b=$T/cglm-$b" > "$T/cgl.out" 2> "$T/cgl.err"; q="$?"; cgkeep "$CGN"; }   # cgbatch <活1> <活2> [VAR=值...]
CGN=4; cgmk cgb1; cgmk cgb2; cgbatch cgb1 cgb2 "CG_WATCH=cgb1 cgb2"; q4=$q; [ $q4 = 0 ] && [ "$(cgcalls sync "$T/r")" = 1 ] && cgsyncat "$T/r" "$(git -C "$T/r" rev-parse origin/main)" cgb1 cgb2 && has "$(cat "$T/cgl.out")" '合了 2 件' && cgnonoise "$T/cgl.out" && cgnonoise "$T/cgl.err"; a4=$?
CGN=5; cgmk cgb3; cgmk cgb4; cgbatch cgb3 cgb4 CG_FAIL=1; q5=$q; [ $q5 = 0 ] && has "$(cat "$T/cgl.out")" '合了 2 件' && cgnonoise "$T/cgl.out" && cgnonoise "$T/cgl.err"; a5=$?
# 脏树保护：主检出有未跟踪文件时不动树、不快进、不 sync，合入照常退 0，文件原样留着
CGN=6; cgmk cga6; cgh0="$(git -C "$T/r" rev-parse HEAD)"; echo 保留 > "$T/r/dirty_keep.txt"; cgland bash "$F" land "$T/r/_tmp/wt-cga6" 标题 "$T/body"; q6=$q; [ $q6 = 0 ] && [ "$(cat "$T/r/dirty_keep.txt" 2>/dev/null)" = "保留" ] && [ "$(git -C "$T/r" rev-parse HEAD)" = "$cgh0" ] && [ ! -e "$CGLOG" ]; a6=$?; rm -f "$T/r/dirty_keep.txt"
[ $a1 = 0 ] && [ $a2 = 0 ] && [ $a3 = 0 ] && [ $a4 = 0 ] && [ $a5 = 0 ] && [ $a6 = 0 ]; a=$?
[ $a = 0 ] || { echo "--cga land 退出码 ${q1}/${q2}/${q3}/${q4}/${q5}/${q6} 断言 ${a1}/${a2}/${a3}/${a4}/${a5}/${a6}--"; for i in 1 2 3 4 5 6; do echo "--cga$i 日志：$(tr '\n' ';' 2>/dev/null < "$T/cgl-$i.log") sync状态：$(tr '\n' ';' 2>/dev/null < "$T/cgl-$i.sync") 输出尾：$(tail -n 3 "$T/cgl-$i.out" 2>/dev/null | tr '\n' ';') 错误尾：$(tail -n 3 "$T/cgl-$i.err" 2>/dev/null | tr '\n' ';')--"; done; }
ok "b4p fac land 合进主线后非阻断同步主仓图谱：单件 land 先静默快进主检出到 origin/main 再在主仓跑 sync（sync 被调时 HEAD 已等于 origin/main、新合入文件已落盘）、CLI 退 1 照旧合进、stdout/stderr 不带 Traceback/JSON；FAC_CODEGRAPH=off 不起 python（连 codegraph.py 都不调）；land --batch 两件合完同样同步一次、CLI 退 1 也照旧合进；主检出脏树时不动树不快进不 sync" $a

# 24. v017 回归：scripts/fac 注入段对未定义 should_auto_init 的最小替身 codegraph 模块（flow.sh fCG3/fCG4 那种）不抛 AttributeError 静默吞掉，
#     照显式 FAC_CODEGRAPH_AUTO_INIT 开关回落并走完 provider==none 分支；面对真 codegraph.py 时照常用 should_auto_init（单一真源）
# （负向核对：2075 改回直调 codegraph.should_auto_init，无该属性的替身必抛 AttributeError 被外层 except 吞掉、stderr 空、b4q 红；搬走 getattr 兼容后同样红）
cat > "$T/b4q.py" <<'PY'
import os, shutil, subprocess, sys, tempfile
H, T = sys.argv[1], sys.argv[2]
def need(name, cond, detail=""):
    if not cond: raise AssertionError(name + "：" + str(detail)[:600])
    print("过 " + name)
src = open(H + "/scripts/fac", encoding="utf-8").read().splitlines()
mark = 'python3 - "$HERE" "$ROOT" "$wt" "$role" "$BASE" <<\'PY\' || true'
si = next((i for i, l in enumerate(src) if l.strip() == mark), -1)
need("找得到 scripts/fac 里的代码图谱注入段", si >= 0, mark)
ei = next((j for j in range(si + 1, len(src)) if src[j].strip() == "PY"), -1)
need("找得到注入段结尾", ei > si, ei)
src_txt = "\n".join(src[si + 1:ei]) + "\n"
need("注入段用 getattr 兼容没有 should_auto_init 的替身模块", "getattr(codegraph, \"should_auto_init\", None)" in src_txt, src_txt[-400:])
base = tempfile.mkdtemp(dir=T)
snip = base + "/fac-cg.py"
open(snip, "w", encoding="utf-8").write(src_txt)
sys.path.insert(0, H + "/scripts")
import codegraph_brief as cb
wt = base + "/wt"; os.makedirs(wt)
subprocess.run(["git", "-C", wt, "init", "-q"], check=True)
mod = base + "/modnone"; os.makedirs(mod)
open(mod + "/codegraph.py", "w", encoding="utf-8").write(
    "def status(root, wt=None, **kw): return {'ok': True, 'provider': 'none', 'fresh': False, 'complete': False, 'degraded_reason': '没有可用后端'}\n")
for nm in ("codegraph_brief.py", "placing.py", "sanitize.py"):
    os.symlink(os.path.join(H, "scripts", nm), os.path.join(mod, nm))
data = {"status_res": {"provider": "codegraph", "fresh": True, "complete": True, "covered_files": ["scripts/a.py"]}}
r = cb.write_ref_context(wt, wt, data, max_lines=200, max_bytes=16384)
need("用例前只读参考就位", r.get("written") is True, r)
refdir = os.path.join(wt, "_ref")
os.chmod(refdir, 0o555)
env = dict(os.environ)
env["FAC_CODEGRAPH"] = "codegraph"
env.pop("FAC_CODEGRAPH_BRIEF", None)
env["PYTHONPATH"] = mod + os.pathsep + H + "/scripts"
def run(snippet_text, name):
    p = subprocess.run([sys.executable, snippet_text, mod, wt, wt, "作者", "main"], cwd=wt, env=env,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL)
    return p.returncode, p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")
try:
    rc, out, err = run(snip, "修后")
finally:
    os.chmod(refdir, 0o755)
need("修后：无 should_auto_init 的替身不抛 AttributeError，provider==none 分支 stderr 报未写入原因",
     rc == 0 and "【代码图谱】只读参考文件未写入：no_data；旧文件没删掉" in err, (rc, out[-300:], err[-500:]))
# 负向：把注入段开头那句 getattr 兼容改回直调 codegraph.should_auto_init 的老写法，同一条用例必红
old_line = "    auto_fn = getattr(codegraph, \"should_auto_init\", None)\n    auto_init = bool(auto_fn(root, env=env)) if callable(auto_fn) else (str(env.get(\"FAC_CODEGRAPH_AUTO_INIT\", \"\") or \"\").strip().lower() in (\"on\", \"1\", \"yes\", \"true\"))"
need("负向替换在注入段命中且只命中 1 处", src_txt.count(old_line) == 1, src_txt.count(old_line))
buggy = base + "/fac-cg-bug.py"
open(buggy, "w", encoding="utf-8").write(src_txt.replace(old_line,
    "    auto_init = codegraph.should_auto_init(root, env=env)"))
os.chmod(refdir, 0o555)
try:
    rc2, out2, err2 = run(buggy, "修前")
finally:
    os.chmod(refdir, 0o755)
need("修前对照：直调 codegraph.should_auto_init 遇到无该属性的替身抛 AttributeError 被吞掉，stderr 空（b4q 必红）",
     rc2 == 0 and "【代码图谱】只读参考文件未写入" not in err2, (rc2, out2[-300:], err2[-500:]))
print("ALL_OK")
PY
python3 "$T/b4q.py" "$H" "$T" > "$T/b4q.out" 2>&1
b4qout="$(cat "$T/b4q.out")"
echo "$b4qout" | tail -10
has "$b4qout" "ALL_OK" && b4qok=0 || b4qok=1
[ "$b4qok" = 0 ]; ok "b4q fac 注入段对没有 should_auto_init 的最小替身 codegraph 模块（flow.sh fCG3/fCG4 那类）不抛 AttributeError 静默吞掉，照显式开关回落并走完 provider==none 分支；改回直调 codegraph.should_auto_init 的修前对照 stderr 空、必红" $b4qok

# 25. v018 发版前体验 T11–T14/F5 回归（独立切片，只验 fulltest 口径）
# 25a T11：FAC_UI=off/false/0 与大写 NO/OFF 经 resolve_ui、LINE_BENIGN_SUBS、cmd_generate、check 对齐
FTUI="$T/ft-t11-ui"; mkdir -p "$FTUI/.agents/skills/verify-ui/features" "$FTUI/.factory"
git -C "$FTUI" init -q
printf '_tmp/\n.factory/\n' > "$FTUI/.gitignore"; echo x > "$FTUI/a"
printf -- '---\nname: verify-ui\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > "$FTUI/.agents/skills/verify-ui/SKILL.md"
printf '# 功能地图\n- [流程](flow.md)\n' > "$FTUI/.agents/skills/verify-ui/features/README.md"
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > "$FTUI/.agents/skills/verify-ui/features/flow.md"
git -C "$FTUI" add -A; git -C "$FTUI" -c user.name=x -c user.email=x@example.invalid commit -qm init
t11_bad=""
for ui_v in off false 0 NO OFF; do
  printf 'FAC_UI=%s\n' "$ui_v" > "$FTUI/.factory/config"
  python3 - "$H" "$FTUI" "$ui_v" <<'PYT11' || t11_bad="$t11_bad [$ui_v resolve_ui]"
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
root, val = sys.argv[2], sys.argv[3]
assert fulltest.resolve_ui(root) == (False, True), fulltest.resolve_ui(root)
for v in (val, val.upper(), val.lower()):
    assert fulltest.line_proves_pass("FAC_UI=%s 退出 0" % v), v
PYT11
  o="$(ftfx "$FTUI" --dry-run --ver 1.0.0 2>&1)"; rc=$?
  bf="$(cat "$FTUI/_tmp/factory/fulltest/brief.md" 2>/dev/null)"
  [ "$rc" = 0 ] && has "$bf" '需要：无界面' && has "$bf" "FAC_UI=$ui_v" && has "$o" "FAC_UI=$ui_v" && has "$bf" '本地临时夹具' || t11_bad="$t11_bad [$ui_v rc=$rc]"
  ev="$T/ft-t11-ev-$ui_v"; rm -rf "$ev"; mkdir -p "$ev"
  printf '证据\n' > "$ev/1.txt"
  printf 'VERIFIED\n轮次：tok-t11-%s\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' "$ui_v" > "$ev/verdict"
  co="$(ftfx "$FTUI" check "$ev" --round "tok-t11-$ui_v" --ver 1.0.0 2>&1)"; crc=$?
  has "$co" '完整测试核验：VERIFIED' && [ "$crc" = 0 ] || t11_bad="$t11_bad [$ui_v check rc=$crc]"
done
[ -z "$t11_bad" ]; r=$?
[ $r = 0 ] || { echo "--T11 bad=$t11_bad--"; printf '%s\n' "$o" "$co"; cat "$FTUI/_tmp/factory/fulltest/brief.md" 2>/dev/null | grep -n '无界面\|FAC_UI' | head; }
ok "v018 T11 FAC_UI 关闭开关口径：FAC_UI=off/false/0/NO/OFF 经 resolve_ui 按无界面、LINE_BENIGN_SUBS 放行大小写开关值，cmd_generate 任务书与提示展示实际生效的 FAC_UI=<值>，check 无账户无 ux-review 仍 VERIFIED" $r

# 25b T12 + F5：同名多份证据全量 fail-closed，冲突失败禁被 verdict 救回；单独 PASS 或兄弟「这不是执行记录」照常 VERIFIED
FT12="$T/ft-t12"; FT12EV="$T/ft-t12-ev"; mkdir -p "$FT12/.factory" "$FT12EV"
git -C "$FT12" init -q
printf '_tmp/\n.factory/\n' > "$FT12/.gitignore"; echo x > "$FT12/a"
printf 'FAC_UI=no\n' > "$FT12/.factory/config"
git -C "$FT12" add -A; git -C "$FT12" -c user.name=x -c user.email=x@example.invalid commit -qm init
printf '{"schema":1,"tier":"L1","maps":[],"assertions":[{"cli_exec":"pay-test"}]}\n' > "$T/ft-mw-t12.json"
printf '证据\n' > "$FT12EV/1.txt"
t12_write_vd() { { printf 'VERIFIED\n轮次：tok-t12\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n'; [ -z "$1" ] || printf '%s\n' "$1"; } > "$FT12EV/verdict"; }
t12_bad=""
for fail_line in '未执行' 'rc=1 FAIL' 'not executed'; do
  printf '$ pay-test\nrc=0 PASS\n' > "$FT12EV/a-cli_exec.txt"
  printf '%s\n' "$fail_line" > "$FT12EV/z-cli_exec.txt"
  for extra in '' 'cli_exec pay-test：过'; do
    t12_write_vd "$extra"
    o="$(python3 "$FTMW" --root "$FT12" verify-must-walk "$FT12EV" --must-walk "$T/ft-mw-t12.json" --json 2>&1)"; vrc=$?
    has "$o" '"ok": false' && has "$o" 'z-cli_exec.txt' && [ "$vrc" -ne 0 ] || t12_bad="$t12_bad [verify-:$fail_line|$extra rc=$vrc]"
    o="$(ftfx "$FT12" check "$FT12EV" --round tok-t12 --must-walk "$T/ft-mw-t12.json" 2>&1)"; crc=$?
    has "$o" '完整测试核验：INCONCLUSIVE' && ! has "$o" '完整测试核验：VERIFIED' && has "$o" 'z-cli_exec.txt' && [ "$crc" -ne 0 ] || t12_bad="$t12_bad [check-:$fail_line|$extra rc=$crc]"
  done
done
rm -f "$FT12EV/z-cli_exec.txt"; t12_write_vd ''
o="$(python3 "$FTMW" --root "$FT12" verify-must-walk "$FT12EV" --must-walk "$T/ft-mw-t12.json" --json 2>&1)"; v1=$?
o2="$(ftfx "$FT12" check "$FT12EV" --round tok-t12 --must-walk "$T/ft-mw-t12.json" 2>&1)"; c1=$?
has "$o" '"ok": true' && [ "$v1" = 0 ] && has "$o2" '完整测试核验：VERIFIED' && [ "$c1" = 0 ] || t12_bad="$t12_bad [only-a v=$v1 c=$c1]"
printf '这不是执行记录\n' > "$FT12EV/z-cli_exec.txt"
o="$(python3 "$FTMW" --root "$FT12" verify-must-walk "$FT12EV" --must-walk "$T/ft-mw-t12.json" --json 2>&1)"; v2=$?
o2="$(ftfx "$FT12" check "$FT12EV" --round tok-t12 --must-walk "$T/ft-mw-t12.json" 2>&1)"; c2=$?
has "$o" '"ok": true' && [ "$v2" = 0 ] && has "$o2" '完整测试核验：VERIFIED' && [ "$c2" = 0 ] || t12_bad="$t12_bad [note-sibling v=$v2 c=$c2]"
rm -f "$FT12EV/a-cli_exec.txt"
o2="$(ftfx "$FT12" check "$FT12EV" --round tok-t12 --must-walk "$T/ft-mw-t12.json" 2>&1)"; c3=$?
has "$o2" '完整测试核验：INCONCLUSIVE' && [ "$c3" -ne 0 ] || t12_bad="$t12_bad [note-only rc=$c3]"
[ -z "$t12_bad" ]; r=$?
[ $r = 0 ] || { echo "--T12/F5 bad=$t12_bad--"; printf '%s\n' "$o" "$o2"; }
ok "v018 T12/F5 同名多份证据全量 fail-closed：a-cli_exec PASS + z-cli_exec 显式失败/未执行（中英文）时，无论 verdict 有无 cli_exec pay-test：过，verify-must-walk 均 ok=False 且 check 降 INCONCLUSIVE 并点名冲突文件；仅 a-cli_exec 或兄弟为「这不是执行记录」照常 VERIFIED，单剩该元说明句仍不认" $r

# 25c T13：3 类良性正例放行，全部对抗负例继续拦截
python3 - "$H" <<'PYT13'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
pos = ["失败重试：过", "接口失败重试：通过", "接口失败重试已测，通过", "通过：无任何异常", "通过：没有任何错误", "通过：错误处理已实测"]
neg = ["选址失败：过", "失败提示缺失：过", "失败重试：不过", "失败重试：过，但没跑", "接口失败重试未测，通过"]
bad = [s for s in pos if not fulltest.line_proves_pass(s)] + [s for s in neg if fulltest.line_proves_pass(s)]
if bad:
    raise SystemExit("T13 line_proves_pass 判错：%r" % bad)
PYT13
r=$?
ok "v018 T13 良性正向表达与对抗负例：失败重试：过、接口失败重试：通过、接口失败重试已测，通过、通过：无任何异常、通过：没有任何错误、通过：错误处理已实测 均判 True；选址失败：过、失败提示缺失：过、失败重试：不过、失败重试：过，但没跑、接口失败重试未测，通过 均判 False" $r

# 25d T14：fulltest check --require-ux --cli-mode 在有界面项目显式启用 3 维 CLI 口径核验通过；不带 --cli-mode 仍按 6 维界面口径拦下
FT14="$T/ft-t14-ui"; FT14EV="$T/ft-t14-ev"; mkdir -p "$FT14/.factory/design/home" "$FT14EV"
git -C "$FT14" init -q
printf '_tmp/\n.factory/\n' > "$FT14/.gitignore"; echo x > "$FT14/a"
printf 'FAC_UI=yes\nFAC_TEST_ACCOUNT=tester@example.invalid\n' > "$FT14/.factory/config"
git -C "$FT14" add -A; git -C "$FT14" -c user.name=x -c user.email=x@example.invalid commit -qm init
FT14_SHA="$(git -C "$FT14" rev-parse HEAD)"
printf '证据\n' > "$FT14EV/1.txt"
printf 'VERIFIED\n轮次：tok-t14\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$FT14EV/verdict"
python3 - "$FT14EV/ux-review.json" "$FT14_SHA" <<'PYT14'
import json, sys
out, sha = sys.argv[1], sys.argv[2]
d = {
  "v": 1, "stage": "product",
  "dimensions": {
    "D1_goal": {"max": 35, "score": 32, "evidence": "目标核过"},
    "D2_flow": {"max": 35, "score": 32, "evidence": "流程走通"},
    "D3_copy": {"max": 30, "score": 27, "evidence": "文案清楚"},
  },
  "vetos": [], "veto_triggered": False, "findings": [],
  "goals_checked": ["G1"], "goals_missing": [],
  "questions_answered": {q: "有" for q in ("Q1", "Q2", "Q3", "Q8", "Q9")},
  "head_sha": sha, "round": "tok-t14",
}
json.dump(d, open(out, "w", encoding="utf-8"), ensure_ascii=False)
PYT14
t14_py=$?
o="$(ftfx "$FT14" check "$FT14EV" --round tok-t14 --ver 1.0.0 --account tester@example.invalid --require-ux --cli-mode 2>&1)"; t14_a=$?
has "$o" '完整测试核验：VERIFIED' && has "$o" '体验审查：通过（91/100）' && [ "$t14_a" = 0 ]; t14_b=$?
o2="$(ftfx "$FT14" check "$FT14EV" --round tok-t14 --ver 1.0.0 --account tester@example.invalid --require-ux 2>&1)"; t14_c=$?
has "$o2" '完整测试核验：NOT_VERIFIED' && [ "$t14_c" -ne 0 ]; t14_d=$?
[ "$t14_py" = 0 ] && [ "$t14_b" = 0 ] && [ "$t14_d" = 0 ]; r=$?
[ $r = 0 ] || { echo "--T14 py=$t14_py a=$t14_a b=$t14_b c=$t14_c d=$t14_d--"; printf '%s\n' "$o" "$o2"; }
ok "v018 T14 fulltest check --cli-mode：有界面项目（FAC_UI=yes）显式 --require-ux --cli-mode 按 3 维 CLI 口径核验 ux-review.json 判 VERIFIED（91/100）；不带 --cli-mode 仍按 6 维界面口径降 NOT_VERIFIED" $r

# 25e v018 修问题回归：verdict 严格判法与原始证据分层判法（真实工人正例 + 纯中性/HTML真错误/同名冲突/前缀退出码对抗）
FT25E="$T/ft-25e"; FT25EEV="$T/ft-25e-ev"; FT25EN="$T/ft-25e-neg"; mkdir -p "$FT25E/.factory" "$FT25EEV" "$FT25EN"
git -C "$FT25E" init -q
printf '_tmp/\n.factory/\n' > "$FT25E/.gitignore"; echo x > "$FT25E/a"
printf 'FAC_UI=no\n' > "$FT25E/.factory/config"
git -C "$FT25E" add -A; git -C "$FT25E" -c user.name=x -c user.email=x@example.invalid commit -qm init
printf '{"schema":1,"tier":"L1","maps":[],"assertions":[{"ui_hard":"home"},{"e2e_flow":"flow"},{"cli_exec":"cli"},{"restart_persist":"restart"}]}\n' > "$T/ft-mw-25e.json"
printf '{"schema":1,"tier":"L1","maps":[],"assertions":[{"cli_exec":"pay-test"}]}\n' > "$T/ft-mw-25e-cli.json"
t25_png() { python3 -c 'import sys; open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + b"\x00" * 32)' "$1"; }
t25_vd() { { printf 'VERIFIED\n轮次：tok-25e\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n跳过的地图行：无\n'; [ -z "$1" ] || printf '%s\n' "$1"; } > "$2/verdict"; }
t25_reset() { rm -rf "$FT25EN"; mkdir -p "$FT25EN"; }
cat > "$FT25EEV/ui_hard-dom.log" <<'E'
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<style>.card { margin: 0; display: none; border: 0; color: var(--color-error); } :root { --color-error: #dc2626; }</style>
</head>
<body class="ok">
<div class="error-banner" id="banner" aria-live="polite">订单查询</div>
<button disabled>提交</button>
<form><input name="order" placeholder="订单号"><select name="status"><option>待发货</option></select></form>
<table><tr><td>待发货</td></tr></table>
<script>window.__TOKEN__ = {"csrfToken":"eyJabcERROR123unrun"};</script>
<!-- 真实执行，不伪造 -->
<pre>--no-sandbox</pre>
<!-- CHROME_EXIT=0 -->
[PASS] ui_hard 首页 待发货
空态/加载/出错/边界/窄屏 ... PASS
</body>
</html>
E
cat > "$FT25EEV/ui_hard-screenshot.log" <<'E'
[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Could not parse server address: Unknown address type "unix" (failure)
[123:123:0102/062812.199203:ERROR:dbus/object_proxy.cc:572] Failed to call method: org.freedesktop.DBus.Properties.Get: object_path= /: UnknownMethod
[123:123:0102/062812.199204:ERROR:dbus/object_proxy.cc:573] Failed to call method: org.freedesktop.UPower.PowerProfiles: not available
[123:123:0102/062812.199205:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Failed to connect to socket /run/user/1001/bus: No such file or directory
[123:123:0102/062812.199206:ERROR:dbus/object_proxy.cc:572] Failed to call method: org.freedesktop.DBus.Properties.Get: object_path= /: unknown error type:
[123:123:0102/062812.199207:ERROR:dbus/object_proxy.cc:572] Failed to call method: org.freedesktop.UPower.PowerProfiles: ServiceUnknown: The name org.freedesktop.UPower was not provided by any .service files
E
t25_png "$FT25EEV/ui_hard-home.png"; t25_png "$FT25EEV/ui_hard-narrow-390.png"
printf 'ACCOUNT=qa-orders@demo.example.invalid CREATED=ORD-1001 AMOUNT=12800 STATUS=pending\n' > "$FT25EEV/cli_exec-cli.log"
printf 'Ran 3 tests in 0.001s\n\nOK\n' > "$FT25EEV/cli_exec-unittest.log"
printf '3 passed in 0.02s\n' > "$FT25EEV/cli_exec-pytest.log"
printf 'EXIT=2\nERROR: invalid order status rejected\n' > "$FT25EEV/neg-cases.log"
printf '重启前 STATUS=pending ACCOUNT=qa-orders@demo.example.invalid\n浏览器无持久化存储：刷新后从台账恢复\n重启后数据仍在 STATUS=pending\nEXIT=0\n' > "$FT25EEV/restart_persist.log"
t25_vd 'e2e_flow：过，CHROME_EXIT=0，空/加载/出错/边界态' "$FT25EEV"
t25_bad=""
o="$(python3 "$FTMW" --root "$FT25E" verify-must-walk "$FT25EEV" --must-walk "$T/ft-mw-25e.json" --json 2>&1)"; v25a=$?
o2="$(ftfx "$FT25E" check "$FT25EEV" --round tok-25e --must-walk "$T/ft-mw-25e.json" 2>&1)"; c25a=$?
has "$o" '"ok": true' && [ "$v25a" = 0 ] && has "$o2" '完整测试核验：VERIFIED' && [ "$c25a" = 0 ] || t25_bad="$t25_bad [真实工人正例 v=$v25a c=$c25a]"
# 真实工人正例逐文件证明（不是靠 verdict 顶过）：DOM/测试日志/重启日志/真 PNG 都要自己证通过，D-Bus 日志中性不毒死同组
python3 - "$H" "$FT25EEV" <<'PY25EP' || t25_bad="$t25_bad [正例文件证明]"
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
ev = sys.argv[2]
for fn in ("ui_hard-dom.log", "ui_hard-home.png", "ui_hard-narrow-390.png", "cli_exec-unittest.log", "cli_exec-pytest.log", "restart_persist.log"):
    assert fulltest.evidence_file_proves(os.path.join(ev, fn)), fn
assert not fulltest._evidence_file_has_explicit_fail(os.path.join(ev, "ui_hard-screenshot.log"))
assert fulltest.assertion_evidence_file(fulltest.evidence_files(ev), "ui_hard", "home"), "ui_hard 同组应认真实证据"
assert fulltest.assertion_evidence_file(fulltest.evidence_files(ev), "cli_exec", "cli"), "cli_exec 同组应认真实证据"
PY25EP
# 纯中性原始产物不可单独伪造通过：D-Bus 日志 / 纯 HTML OK+PASS / 无通过信号业务 stdout
for neutral in dbus html stdout; do
  t25_reset
  case "$neutral" in
    dbus) cp "$FT25EEV/ui_hard-screenshot.log" "$FT25EN/ui_hard-screenshot.log" ;;
    html) printf '<html><body><button>OK</button><td>PASS</td></body></html>\n' > "$FT25EN/ui_hard-dom.log" ;;
    stdout) printf 'ACCOUNT=qa-orders@demo.example.invalid CREATED=ORD-1001 AMOUNT=12800 STATUS=pending\n' > "$FT25EN/cli_exec-cli.log" ;;
  esac
  t25_vd '' "$FT25EN"
  o="$(python3 "$FTMW" --root "$FT25E" verify-must-walk "$FT25EN" --must-walk "$T/ft-mw-25e.json" --json 2>&1)"; v25b=$?
  o2="$(ftfx "$FT25E" check "$FT25EN" --round tok-25e --must-walk "$T/ft-mw-25e.json" 2>&1)"; c25b=$?
  has "$o" '"ok": false' && [ "$v25b" -ne 0 ] && has "$o2" '完整测试核验：INCONCLUSIVE' && ! has "$o2" '完整测试核验：VERIFIED' && [ "$c25b" -ne 0 ] || t25_bad="$t25_bad [纯中性:$neutral v=$v25b c=$c25b]"
done
python3 - "$H" "$T" <<'PY25EN' || t25_bad="$t25_bad [纯中性文件直判]"
import os, sys, tempfile
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
lines = {
    "dbus": "[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: x\n",
    "html": "<html><body><button>OK</button><td>PASS</td></body></html>\n",
    "stdout": "ACCOUNT=qa-orders@demo.example.invalid CREATED=ORD-1001 AMOUNT=12800 STATUS=pending\n",
}
for k, body in lines.items():
    p = os.path.join(sys.argv[2], "pure-" + k + ".txt")
    open(p, "w", encoding="utf-8").write(body)
    assert not fulltest.evidence_file_proves(p), k
PY25EN
# HTML / Chromium 真错误不可绕过：毒死同组 PNG/PASS，且禁被 verdict 救回
for err in '<html>未执行</html>' '<html><body>rc=1 FAIL</body></html>' '<div class="ok">ERROR: 500 Internal Server Error</div>' '[340:340:0102/062812.199202:ERROR:headless_shell.cc:123] net::ERR_CONNECTION_REFUSED'; do
  t25_reset
  t25_png "$FT25EN/ui_hard-home.png"
  printf '%s\n[PASS] ui_hard 首页\n' "$err" > "$FT25EN/ui_hard-dom.log"
  t25_vd 'ui_hard：过，home 已通过' "$FT25EN"
  o="$(python3 "$FTMW" --root "$FT25E" verify-must-walk "$FT25EN" --must-walk "$T/ft-mw-25e.json" --json 2>&1)"; v25c=$?
  o2="$(ftfx "$FT25E" check "$FT25EN" --round tok-25e --must-walk "$T/ft-mw-25e.json" 2>&1)"; c25c=$?
  has "$o" '"ok": false' && has "$o" 'ui_hard-dom.log' && [ "$v25c" -ne 0 ] && has "$o2" '完整测试核验：INCONCLUSIVE' && ! has "$o2" '完整测试核验：VERIFIED' && has "$o2" 'ui_hard-dom.log' && [ "$c25c" -ne 0 ] || t25_bad="$t25_bad [真错误:$err v=$v25c c=$c25c]"
done
# 同名多文件冲突全集：a-cli_exec rc=0 PASS 配 z-cli_exec 各种失败/未执行写法，全量 INCONCLUSIVE 且禁被 verdict 救回
for fail_line in '跳过' 'cli_exec：跳过' '未运行' '没有运行' '尚未实跑' '0.0 tests were run' '0 passed' '0/10 passed' 'Ran 0 tests in 0.000s' 'no tests ran' 'No module named pytest' 'EXIT=1' 'PENDING' '2 pending' 'tests: pending' 'verdict: pending' '功能不生效' '无效' '未成功' '不成功' '不可用' '待跑' '没出来' '未保住' \
  'PASS=0' 'pass: 0' '0 scenarios passed' '0 examples passed' '0 steps passed' \
  '[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Failed to connect to socket /run/user/1001/bus: No such file or directory; 功能不生效' \
  '[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Failed to connect to socket /run/user/1001/bus: No such file or directory; FAIL unrun rc=1' \
  'CHROME_UNRUN_EXIT=0' 'CHROME_MOCKED_EXIT=0' 'CHROME_NOT_EXIT=0' 'FAKECHROME_EXIT=0' 'CHROMEUNRUN_EXIT=0' 'NOTCHROME_EXIT=0' \
  'mock-chrome_exit=0' 'MOCK CHROME EXIT=0' 'mock chrome_exit=0' 'bypass-chrome_exit=0' 'ignore/rc=0' 'disable:chrome_exit=0' 'suppress.chrome_exit=0' 'bad chrome_exit=0' 'invalid chrome_exit=0'; do
  t25_reset
  printf '$ pay-test\nrc=0 PASS\n' > "$FT25EN/a-cli_exec.txt"
  printf '%s\n' "$fail_line" > "$FT25EN/z-cli_exec.txt"
  t25_vd 'cli_exec：过（verdict 不能救回冲突证据）' "$FT25EN"
  o="$(python3 "$FTMW" --root "$FT25E" verify-must-walk "$FT25EN" --must-walk "$T/ft-mw-25e-cli.json" --json 2>&1)"; v25d=$?
  o2="$(ftfx "$FT25E" check "$FT25EN" --round tok-25e --must-walk "$T/ft-mw-25e-cli.json" 2>&1)"; c25d=$?
  has "$o" '"ok": false' && has "$o" 'z-cli_exec.txt' && [ "$v25d" -ne 0 ] && has "$o2" '完整测试核验：INCONCLUSIVE' && ! has "$o2" '完整测试核验：VERIFIED' && has "$o2" 'z-cli_exec.txt' && [ "$c25d" -ne 0 ] || t25_bad="$t25_bad [冲突:$fail_line v=$v25d c=$c25d]"
done
# 前缀退出码、行内否定与第一阶段小修正的对称性
python3 - "$H" "$T" <<'PY25E2' || t25_bad="$t25_bad [前缀/行内否定/第一阶段]"
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import fulltest
pos_v = [
    "CHROME_EXIT=0", "CLI_EXIT=0", "APP_RC=0", "CHROME_HEADLESS_EXIT=0", "UNITTEST_EXIT=0", "PYTEST_RC=0",
    "不伪造 PASS", "无伪造 PASS",
    "missing: [] PASS", "goals_missing: [] ok", "missing_peers: null PASS",
    "空/加载/出错/边界态 PASS", "空态/加载/出错/边界/窄屏 ... PASS",
    "--no-sandbox --no-zygote --no-first-run --no-default-browser-check --no-gpu-sandbox --no-shm-usage --no-buffer --no-keepalive --no-cov --no-summary PASS",
]
pos_e = [
    "CHROME_EXIT=0", "CLI_EXIT=0", "APP_RC=0", "CHROME_HEADLESS_EXIT=0", "UNITTEST_EXIT=0", "PYTEST_RC=0",
    "<!-- CHROME_EXIT=0 -->",
    "空态/加载/出错/边界/窄屏 ... PASS", "[PASS] ... 待发货",
]
neg = [
    "mocked_exit=0", "fake_exit=0", "not_exit=0", "unrun_rc=0", "CHROME_EXIT=1",
    "chrome_fake_exit=0", "fake_chrome_exit=0",
    "PASS=0", "pass: 0", "0 scenarios passed", "0 examples passed", "0 steps passed",
    "CHROME_UNRUN_EXIT=0", "CHROME_MOCKED_EXIT=0", "CHROME_NOT_EXIT=0",
    "FAKECHROME_EXIT=0", "CHROMEUNRUN_EXIT=0", "NOTCHROME_EXIT=0",
    "mock-chrome_exit=0", "MOCK CHROME EXIT=0", "mock chrome_exit=0",
    "bypass-chrome_exit=0", "ignore/rc=0", "disable:chrome_exit=0",
    "suppress.chrome_exit=0", "bad chrome_exit=0", "invalid chrome_exit=0",
    "[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Failed to connect to socket /run/user/1001/bus: No such file or directory; 功能不生效",
    "[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Failed to connect to socket /run/user/1001/bus: No such file or directory; FAIL unrun rc=1",
    "not [PASS]", "并非 EXIT=0", "不是 PASS", "PASS without running", "never ran, PASS",
    '功能不生效 [PASS]', '无效 [PASS]', '未成功 [PASS]', '不成功 [PASS]',
    '不可用 [PASS]', '待跑 [PASS]', '没出来 [PASS]', '未保住 [PASS]',
    'data-status="failed" PASS', 'name=FAILED PASS', 'id="ERROR: 500" PASS', 'class="unrun" PASS',
]
neg_v = ["伪造 PASS", "并非不伪造 PASS", "missing: [1] PASS", "页面出错 PASS", "空态出错 PASS"]
bad = [s for s in pos_v if not fulltest.line_proves_pass(s)]
if fulltest._classify_line_for_evidence("<!-- 真实执行，不伪造 -->") != "neutral":
    bad.append("comment_not_neutral")
bad += [s for s in pos_e if not fulltest._classify_line_for_evidence(s) == "pass"]
bad += [s for s in neg if fulltest.line_proves_pass(s)]
bad += [s for s in neg_v if fulltest.line_proves_pass(s)]
for i, s in enumerate(neg):
    p = os.path.join(sys.argv[2], "neg-%d.txt" % i)
    open(p, "w", encoding="utf-8").write(s + "\n")
    if fulltest.evidence_file_proves(p):
        bad.append("evidence:" + s)
    if fulltest._classify_line_for_evidence(s) != "fail":
        bad.append("evidence_not_fail:" + s)
if fulltest._classify_line_for_evidence("body { margin: 0; border: 0; }") != "neutral":
    bad.append("css_zero_not_neutral")
for dbus_ok in (
    '[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Could not parse server address: Unknown address type "unix" (failure)',
    '[123:123:0102/062812.199202:ERROR:dbus/bus.cc:405] Failed to connect to the bus: Failed to connect to socket /run/user/1001/bus: No such file or directory',
    '[123:123:0102/062812.199203:ERROR:dbus/object_proxy.cc:572] Failed to call method: org.freedesktop.DBus.Properties.Get: object_path= /: UnknownMethod',
    '[123:123:0102/062812.199204:ERROR:dbus/object_proxy.cc:573] Failed to call method: org.freedesktop.UPower.PowerProfiles: not available',
    '[123:123:0102/062812.199205:ERROR:dbus/object_proxy.cc:572] Failed to call method: org.freedesktop.DBus.Properties.Get: object_path= /: unknown error type:',
    '[123:123:0102/062812.199206:ERROR:dbus/object_proxy.cc:572] Failed to call method: org.freedesktop.UPower.PowerProfiles: ServiceUnknown: The name org.freedesktop.UPower was not provided by any .service files',
):
    if fulltest._classify_line_for_evidence(dbus_ok) != "neutral":
        bad.append("dbus_not_neutral:" + dbus_ok)
for html_neutral in (
    '<div class="error-banner" id="banner" aria-live="polite">订单查询</div>',
    '<button disabled>提交</button>',
    '<input name="order" placeholder="订单号">',
):
    if fulltest._classify_line_for_evidence(html_neutral) != "neutral":
        bad.append("html_not_neutral:" + html_neutral)
if bad:
    raise SystemExit("25e 判错：%r" % bad)
PY25E2
[ -z "$t25_bad" ]; r=$?
[ $r = 0 ] || { echo "--25e bad=$t25_bad--"; printf '%s\n' "$o" "$o2"; }
ok "v018 证据分层修问题：真实工人 ui_hard/cli_exec/restart_persist 正例（CSS margin/border 0、var(--color-error)、display:none、真实 HTML 标签内属性、待发货、不伪造、--no-sandbox、CHROME_EXIT=0/CHROME_HEADLESS_EXIT=0/CLI_EXIT=0/APP_RC=0/UNITTEST_EXIT=0/PYTEST_RC=0、六态词、Chromium D-Bus 沙箱噪音含 unknown error type/ServiceUnknown、STATUS=pending、无持久化存储）端到端 VERIFIED；纯中性 D-Bus/HTML/业务 stdout 不能伪证通过；HTML/Chromium 真错误与同名冲突（含功能不生效/无效/未成功/不成功/不可用/待跑/没出来/未保住、data-status/name/id/class 不在标签内等）全拦并禁被 verdict 救回；F1 零通过计数（PASS=0/pass: 0/0 scenarios|examples|steps passed）、F2 拼接 D-Bus 行、F3 非白名单前缀退出码（CHROME_UNRUN/MOCKED/NOT、FAKECHROME、CHROMEUNRUN、NOTCHROME）与验收 F1 假修饰词变体（mock-chrome_exit=0/MOCK CHROME EXIT=0/mock chrome_exit=0/bypass-chrome_exit=0/ignore/rc=0/disable:chrome_exit=0/suppress.chrome_exit=0/bad chrome_exit=0/invalid chrome_exit=0）在 line_proves_pass/evidence_file_proves 均判 False，同名冲突与端到端 check 降 INCONCLUSIVE" $r
