echo "== 闸门（续）"

[ "$(bash "$F" next 验收 --not engb | cut -d" " -f1)" = enga ]; ok "next 会避开作者那家" $?
printf '# 活\n需要：无\n' > "$T/nb.md"; python3 -c 'import sys; sys.path.insert(0,sys.argv[1]); import placing; w=placing.brief_needs(sys.argv[2])[2]; sys.exit(0 if w==[] else 1)' "$H/scripts" "$T/nb.md"; ok "“需要：无”当不要工具，不会排队等一台有“无”的机器" $?
# 同一家的快速档、优先给谁、额度用完到点接着跑（用户 2026-12-15）
cp "$EN/engb" "$EN/engb-fast"; a=1; b=1; d=1
[ "$(bash "$F" next 作者 --fast | cut -d" " -f1)" = engb-fast ] && a=0
! bash "$F" next 验收 --not engb-fast | grep -q '^engb' && bash "$F" next 验收 --not engb --fast 2>&1 | grep -q '没有能用的快速档' && b=0
bash "$F" agents | grep -q 'engb-fast.*快速档' && ! FAC_ENGINES="enga engb" bash "$F" next 作者 | grep -q fast && d=0
FAC_ENGINES="enga engb" python3 - "$H/scripts" <<'PYFAM' || b=1   # 泵里写死同一家的另一档去验，也要换一家
import sys; sys.path.insert(0, sys.argv[1]); import places, pump
assert places.family("engb-fast") == "engb" and places.family("no-such") == "no-such"
pump.find_author_engine = lambda *a: "engb"; assert pump.choose_engine(".", "xv", {"role": "验收", "engine": "engb-fast"}, {}) == "enga"
PYFAM
[ "$a$b$d" = 000 ]; ok "快速档：--fast 才选，按本家避开作者，不进自动候选 $a$b$d" $?; rm -f "$EN/engb-fast"
a=1; b=1; [ "$(FAC_PREFER='走查=engb 验收=engb' bash "$F" next 验收 | cut -d" " -f1)" = engb ] && [ "$(FAC_PREFER='走查=enga' bash "$F" next 走查 | cut -d" " -f1)" = enga ] && a=0
[ "$(FAC_PREFER='验收=engb' bash "$F" next 验收 --not engb | cut -d" " -f1)" = enga ] && b=0
[ "$a$b" = 00 ]; ok "FAC_PREFER：这类活先给点名的那家，是作者就让开 $a$b" $?
bash "$F" run enga nosuch "$X" 30m > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '时限要写整数秒' && [ "$a" = 2 ] && bash "$F" run enga nosuch "$X" 审查 2>&1 | grep -q '任务书不存在'; ok "fac run：秒写错当场说，不等推完代码才报；秒省了直接写角色也认" $?
nx() { bash "$F" next 验收 2>"$T/o" | cut -d" " -f1; }; oo="$(git remote get-url origin 2>/dev/null)"; [ -n "$oo" ] || git remote add origin x; r=""
for u in https://u:p@Code.Example.com/a/b.git git@code.example.com:a/b.git ssh://git@code.example.com:22/a/b; do git remote set-url origin "$u"
  [ "$(FAC_PREFER='验收=engb@github.com 验收=enga' nx)" = enga ] && r="${r}1"; [ "$(FAC_AVOID='enga@code.example.com' nx)" = engb ] && has "$(cat "$T/o")" '不自动选：enga' && r="${r}1"; [ "$(FAC_AVOID='engb@code.example.com' nx)" = enga ] && r="${r}1"; done
git remote set-url origin https://github.com/a/b; [ "$(FAC_PREFER='验收=engb@github.com 验收=enga' nx)" = engb ] && r="${r}1"; FAC_AVOID='enga@code.example.com' nx >/dev/null; has "$(cat "$T/o")" 不自动选 || r="${r}1"
git remote set-url origin https://code.example.com/a/b; [ "$(FAC_AVOID='enga@code.example.com engb@code.example.com' nx)" != '' ] && has "$(cat "$T/o")" 没有别家了 && r="${r}1"
printf '#!/bin/sh\n' > "$EN/enga-fast"; chmod +x "$EN/enga-fast"; [ "$(FAC_AVOID='enga@Code.Example.COM' bash "$F" next 验收 --fast 2>/dev/null | cut -d" " -f1)" = engb ] && r="${r}1"; rm -f "$EN/enga-fast"
if [ -n "$oo" ]; then git remote set-url origin "$oo"; else git remote remove origin; fi
[ "$r" = 1111111111111 ]; ok "FAC_PREFER、FAC_AVOID 带 @主机名的只管 origin 在那儿的项目（三种地址写法都认、主机不分大小写、快速档也避开）；全被排掉时照旧选一家 $r" $?
cp _tmp/factory/tally.jsonl "$T/tally.keep" 2>/dev/null; python3 -c 'import sys
for i in range(40): print("{\"t\":\"x\",\"job\":\"o%d\",\"engine\":\"enga\",\"role\":\"调研\"}"%i)
for i in range(24): print("{\"t\":\"x\",\"job\":\"n%d\",\"engine\":\"engb\",\"role\":\"调研\"}"%i)' > _tmp/factory/tally.jsonl
[ "$(bash "$F" next 调研 | cut -d" " -f1)" = enga ]; ok "均着派只数最近的：老账再多，最近派得少的那家先来" $?; mv "$T/tally.keep" _tmp/factory/tally.jsonl 2>/dev/null || rm -f _tmp/factory/tally.jsonl
QC="$HOME/.config/factory/cooldown"; mkdir -p "$QC"; echo "$(( $(date +%s)+900 )) 五小时额度" > "$QC/engb"; a=1; b=1; c=1; d=1
[ "$(FAC_PREFER='作者=engb' bash "$F" next 作者 2>"$T/o" | cut -d" " -f1)" = enga ] && has "$(cat "$T/o")" 'engb 先不选：到 ' && a=0
echo "$(( $(date +%s)-5 )) 过期了" > "$QC/engb"; [ "$(FAC_PREFER='作者=engb' bash "$F" next 作者 | cut -d" " -f1)" = engb ] && b=0
echo "$(( $(date +%s)+90000 )) 周额度" > "$QC/engb"; FAC_ENGINES=engb FAC_QUOTA_WAIT_H=6 bash "$F" run engb j1 "$X" 60 调研 > "$T/o" 2>&1; [ $? = 75 ] && has "$(cat "$T/o")" '等不到那么久' && c=0
echo "garbage" > "$QC/engb"; bash "$F" next 作者 >/dev/null 2>&1 && d=0; echo "$(( $(date +%s)+9000000 )) 写坏了" > "$QC/engb"; [ "$(FAC_PREFER='作者=engb' bash "$F" next 作者 | cut -d" " -f1)" = engb ] || d=1; rm -f "$QC/engb"
[ "$a$b$c$d" = 0000 ]; ok "额度用完：fac next 绕开、过点自动恢复、等太久就不等、坏文件不碍事 $a$b$c$d" $?
cat > "$EN/engz" <<'ZZ'
#!/usr/bin/env bash
cd "$1"; mkdir -p "$3"
if [ -f _tmp/half ]; then grep -q '## 接着上次' "$2" && echo "接上了 $(cat _tmp/half)" > "$3/stdout.txt"; exit 0; fi
mkdir -p _tmp; echo 做了一半 > _tmp/half; cp "$3/round" _tmp/round1; echo "$(( $(date +%s)+6 )) 五小时额度" > "$3/cooldown"; echo 额度没了 > "$3/stderr.txt"; exit 1
ZZ
chmod +x "$EN/engz"; mkdir -p _tmp/factory/qz; printf '# 查\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/qz/brief.md; a=1; b=1; c=1
FAC_ENGINES=engz FAC_LOCAL_RUN=on FAC_QUOTA_JITTER=1 FAC_QUOTA_POLL=1 bash "$F" run engz qz "$X" 60 调研 > "$T/o" 2>&1; [ $? = 0 ] && has "$(cat "$T/o")" '到点自动接着跑' && has "$(cat "$T/o")" '接上了 做了一半' && [ -z "$(ls _tmp/factory/quota-wait 2>/dev/null)" ] && [ -s "$X/_tmp/round1" ] && cmp -s "$X/_tmp/round1" _tmp/factory/qz/out-engz/round && a=0 || cat "$T/o"   # 恢复以后还是原来那一轮的令牌：换了泵会当没跑起来、再派一遍
rm -f "$X/_tmp/half"; echo "$(( $(date +%s)+600 )) 五小时额度" > "$QC/engz"
FAC_ENGINES=engz FAC_LOCAL_RUN=on FAC_QUOTA_POLL=1 bash "$F" run engz qz "$X" 60 调研 > "$T/o2" 2>&1 & qp=$!
for i in $(seq 50); do [ -f _tmp/factory/quota-wait/qz@engz ] && break; sleep 0.1; done; bash "$F" health 2>&1 | grep -q '等额度：qz（engz' && b=0
# 进程号被别的进程顶了、登记写坏了：health 说没人等着了，不说“自动接着跑”（负向核对：只 kill -0，红）
printf '4102444800\t%s\tengz\tqzp\t%s\t60\t调研\t别的时候起的\n' "$$" "$X" > _tmp/factory/quota-wait/qzp@engz; printf '坏的\t%s\tengz\tqzq\t%s\t60\t调研\n' "$$" "$X" > _tmp/factory/quota-wait/qzq@engz; printf '999999999999999999999\t%s\tengz\tqzr\t%s\t60\t调研\n' "$$" "$X" > _tmp/factory/quota-wait/qzr@engz
bash "$F" health > "$T/oq" 2>&1; has "$(cat "$T/oq")" '等额度的 qzp（engz）没人等着了' && has "$(cat "$T/oq")" '等额度的 qzq（engz）没人等着了' && has "$(cat "$T/oq")" '等额度的 qzr（engz）没人等着了' || b=1; rm -f _tmp/factory/quota-wait/qzr@engz _tmp/factory/quota-wait/qzp@engz _tmp/factory/quota-wait/qzq@engz
printf '%s\t1\tengz\tqz@b\t%s\t60\t调研\n' "$(date +%s)" "$X" > _tmp/factory/quota-wait/qz@b@engz
FAC_LOCAL_RUN=on bash "$F" run enga qz "$X" 60 调研 > "$T/o" 2>&1; wait "$qp"; [ $? = 75 ] && has "$(cat "$T/o2")" '已经换别家接手' && [ ! -f "$X/_tmp/half" ] && [ -f _tmp/factory/quota-wait/qz@b@engz ] && c=0; rm -f _tmp/factory/quota-wait/qz@b@engz "$X/_tmp/round1"
d=1; FAC_ENGINES=engz FAC_LOCAL_RUN=on FAC_QUOTA_POLL=1 bash "$F" run engz qz "$X" 60 调研 > "$T/o2" 2>&1 & qp=$!
for i in $(seq 50); do [ -f _tmp/factory/quota-wait/qz@engz ] && break; sleep 0.1; done; kill -TERM "$qp"; wait "$qp"; [ $? = 143 ] && [ -z "$(ls _tmp/factory/quota-wait 2>/dev/null)" ] && has "$(cat "$T/o2")" '不等了' && d=0   # 等的时候被停，登记带走（负向核对：不删登记就红）
[ "$a$b$c$d" = 0000 ]; ok "额度用完的活：到点自己接着跑、health 看得到、换一家接手这边就退、被停不留登记 $a$b$c$d" $?
rm -f "$EN/engz" "$QC/engz" "$X/_tmp/half"; rm -rf _tmp/factory/qz
bash "$F" 没这个 > "$T/o" 2>&1; a=$?; bash "$F" wt > "$T/o2" 2>&1; b=$?; bash "$F" hold 没有 条件 >/dev/null 2>&1; c=$?; bash "$F" run engb j1 "$X" 60 作着 >/dev/null 2>&1; d=$?; [ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ $d -ne 0 ] && has "$(cat "$T/o2")" '用法：fac wt'; ok "敲错命令、参数、路径、角色都报错" $?
bash "$F" run 没这家 j1 "$X" 60 > "$T/o" 2>&1; has "$(cat "$T/o")" 没有这家工人; ok "没接的工人说清怎么接" $?
mkdir -p "$T/keep"; bads=""; for j in ../../keep ../x .x; do bash "$F" run engb "$j" "$X" 60 > "$T/o" 2>&1 && bads+="$j "; has "$(cat "$T/o")" 活名不对 || bads+="$j "; done; for c in "accept ../x enga $X" "go engb ../x $X" "fits local ../x" "plan ../x engb" "ready ../x" "receipt $X ../x"; do bash "$F" $c > "$T/o" 2>&1 && bads+="[$c] "; has "$(cat "$T/o")" 活名不对 || bads+="[$c] "; done
bash "$F" plan 中文-活_1 engb 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" 活名不对 && bads+=正常名被拦; [ -z "$bads" ] && [ -d "$T/keep" ]; ok "活名带 / 或 .. 会报错，不会删到别处 $bads" $?
# 探远程机的 ssh 不能吃掉 hosts 后面的行（替身没带 -n 就读光标准输入，和真 ssh 一样）
CF="$HOME/.config/factory"; mkdir -p "$CF/ext" "$T/sbin"; cat > "$T/sbin/ssh" <<'E'
#!/usr/bin/env bash
nf=0; last=""; for a in "$@"; do [ "$a" = "-n" ] && nf=1; last="$a"; done
tgt="${@:(-2):1}"; echo "$tgt nf=$nf" >> "$SSH_MINI_LOG"
[ "$nf" = 0 ] && cat >/dev/null 2>&1 || true
printf 'FACPROBE1 os=linux arch=x86_64 cpu=4 memtot=8 memfree=8 loadfree=4 steal=0 yieldfree=ok diskfree=40 net=ok node=ok java=ok python3=ok docker=no chrome=no cli.engb=yes cli.devin=no cli.zcode=no cli.agy=no cli.codex=no cli.pi=no\n'
E
chmod +x "$T/sbin/ssh"; printf 'fh engb
fh2 engb
' > "$CF/hosts"; : > "$CF/ext/remote.sh"; export SSH_MINI_LOG="$T/sshmini-log"; : > "$SSH_MINI_LOG"
PATH="$T/sbin:$PATH" bash "$F" plan j1 engb 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" '远程 fh2：' && ! grep '^远程 fh2' "$T/o" | grep -q '连不上' && [ "$(wc -l < "$SSH_MINI_LOG" | tr -d " ")" -ge 2 ] && ! grep -q 'nf=0' "$SSH_MINI_LOG"; ok "登记了几台远程就探几台" $?; rm -f "$CF/hosts" "$CF/ext/remote.sh"

# 主检出读的 .factory 必须就是主线那份：三种不一致，health 报、land 拦，写理由才过；只有清单里的运行态（queue、pump）不算
SVR="$PWD"
sync_setup() {
  rm -rf "$T/fs.git" "$T/fs" "$T/fs-up"
  git init -q --bare "$T/fs.git"; git clone -q "$T/fs.git" "$T/fs" 2>/dev/null; cd "$T/fs" || exit 2
  if [ "${1:-}" = ignoreall ]; then printf '_tmp/\n.factory/\n' > .gitignore; else printf '_tmp/\n.factory/local.tmp\n' > .gitignore; fi; mkdir -p .factory
  printf 'FAC_CHECK=true\n' > .factory/config
  cat > .factory/land <<'E'
#!/usr/bin/env bash
git -C "$1" push -q origin "HEAD:main"
E
  chmod +x .factory/land
  [ "${1:-}" = noskill ] || { mkdir -p .agents/skills/verify-x; echo x > .agents/skills/verify-x/SKILL.md; }
  awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md
  git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
  bash "$F" wt x >/dev/null 2>&1; echo x > _tmp/wt-x/x; git -C _tmp/wt-x add x; git -C _tmp/wt-x commit -qm x
  bash "$F" receipt wt-x --user 看过了 >/dev/null 2>&1; date +%s > _tmp/factory/last-sweep
  mkdir -p _tmp/factory/sj; printf '资源：cpu=0.1 mem=0.1。\n# 任务\n' > _tmp/factory/sj/brief.md; echo 正文 > "$T/sync-body"
}
sync_expect() {
  bash "$F" health > "$T/o" 2>&1; h=$?; has "$(cat "$T/o")" "$1"; a=$?
  bash "$F" land _tmp/wt-x 标题 "$T/sync-body" > "$T/o2" 2>&1; l=$?; has "$(cat "$T/o2")" '主检出的 .factory'; b=$?
  FAC_FACTORY_MISMATCH=试 bash "$F" land _tmp/wt-x 标题 "$T/sync-body" > "$T/o3" 2>&1; r=$?; grep -q 项目配置不一致 _tmp/factory/bypass.tsv; g=$?; bash "$F" gates 2>/dev/null | grep -q '^项目配置	'; p=$?
  [ $h -ne 0 ] && [ $a = 0 ] && [ $l -ne 0 ] && [ $b = 0 ] && [ $r = 0 ] && [ $g = 0 ] && [ $p = 0 ]
}
sync_setup; mkdir -p .factory/queue/rt .factory/pump; echo x > .factory/queue/rt/brief.md; echo x > .factory/pump/state.json
bash "$F" health > "$T/o" 2>&1; a=$?; ! grep -q '主检出的 .factory' "$T/o"; b=$?; FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 >/dev/null 2>&1; c=$?; bash "$F" land _tmp/wt-x 标题 "$T/sync-body" >/dev/null 2>&1; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok ".factory 和主线一致时不报不拦；queue、pump 运行态不算没入库（${a}${b}${c}${d}）" $?
sync_setup; echo x > .factory/local.tmp; sync_expect '没进主线提交'; ok "被 .gitignore 排除的非运行态 .factory 文件照样算没入库（退回豁免忽略文件这条红）" $?
sync_setup ignoreall; sync_expect '先去掉忽略规则'; ok ".factory 被 .gitignore 整个忽略、从没入库：health 报先去掉忽略规则，land 拒" $?
sync_setup; git checkout -q -b side; echo '# side' >> .factory/config; git add .factory/config; git commit -qm side配置不同
bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/ro" 2>&1; rr=$?; has "$(cat "$T/ro")" '主检出的 .factory'; ra=$?; FAC_FACTORY_MISMATCH=试 FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 >/dev/null 2>&1; rg=$?
[ $rr -ne 0 ] && [ $ra = 0 ] && [ $rg = 0 ]; ra=$?; sync_expect '切回 main'; rb=$?; [ $ra = 0 ] && [ $rb = 0 ]; ok "主检出在别的分支：health 报怎么切回，派作者和 land 拦，写理由能过" $?
sync_setup; git checkout -q -b side; printf 'FAC_FACTORY_MISMATCH=永久\n' >> .factory/config
FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/ro" 2>&1; rr=$?; has "$(cat "$T/ro")" '主检出的 .factory'; ra=$?
FAC_FACTORY_MISMATCH=一次 FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 >/dev/null 2>&1; rg=$?
[ $rr -ne 0 ] && [ $ra = 0 ] && [ $rg = 0 ]; ok ".factory/config 里的 FAC_FACTORY_MISMATCH 不放行；只有这一次命令行环境变量放行" $?
# 项目配置闸拦下时的话不再只叫人带环境变量：队列走的直接说该在任务书头部加哪一行；.factory/config 里那个键的提示也不叫人挪进机器配置；
# 写进机器配置（~/.config/factory/config）照样不放行——那会让这台机器上所有项目一起放行
# （负向核对：factory_gate 的话改回只写 FAC_FACTORY_MISMATCH=理由，c 红；pk_gate 那段提示拿掉，和机器配置那个键合回去，d 红；
#   fac 开头不 unset 机器配置里的 FAC_FACTORY_MISMATCH，e 红）
sync_setup; git checkout -q -b side; printf 'FAC_FACTORY_MISMATCH=项目里写的\n' >> .factory/config
FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/ro" 2>&1; rr=$?
has "$(cat "$T/ro")" '别挪过去' && has "$(cat "$T/ro")" '绕过：项目配置 理由' && has "$(cat "$T/ro")" '主检出的 .factory' && ! has "$(cat "$T/ro")" '要设放在'; c=$?
mcfg="$HOME/.config/factory/config"; [ -f "$mcfg" ] && cp "$mcfg" "$T/mcfg.keep"; printf 'FAC_FACTORY_MISMATCH=机器级\n' >> "$mcfg"
FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/rm" 2>&1; rm_=$?; [ -f "$T/mcfg.keep" ] && mv "$T/mcfg.keep" "$mcfg" || rm -f "$mcfg"
[ "$rm_" -ne 0 ] && has "$(cat "$T/rm")" '主检出的 .factory' && ! grep -q 项目配置不一致 _tmp/factory/bypass.tsv && bash "$F" sync > "$T/rs" 2>&1 && has "$(cat "$T/rs")" '切回 main' && has "$(cat "$T/rs")" '绕过：项目配置 <理由>'; e=$?
printf 'FAC_CHECK=true\n' > .factory/config; git checkout -q main; bash "$F" sync > "$T/rs" 2>&1; [ ! -s "$T/rs" ]; f=$?
[ $c = 0 ] && [ $e = 0 ] && [ $f = 0 ]; ok "项目配置闸的话：队列走的说该加“绕过：项目配置 理由”，不叫人挪进机器配置；机器配置里写了也不放行；fac sync 一致时不啰嗦 $c$e$f" $?
sync_setup; echo x > .factory/new.md; sync_expect '没进主线提交'; ok ".factory 有没入库的文件：health 报提交 .factory，land 拦，写理由能过" $?
sync_setup; echo local > local.md; git add local.md; git commit -qm local; git clone -q "$T/fs.git" "$T/fs-up"; cd "$T/fs-up" || exit 2; echo up > .factory/upstream.md; git add -A; git commit -qm upstream; git push -q origin HEAD:main; cd "$T/fs" || exit 2
sync_expect '拉最新'; ok ".factory 和远端不一致（分叉，不能自动快进）：health 报拉最新，land 拦，写理由能过" $?
# 只是落后远端、本地 .factory 没改过：自动快进对齐，不叫人写理由
sync_setup; git clone -q "$T/fs.git" "$T/fs-up2"; cd "$T/fs-up2" || exit 2; echo up > .factory/up2.md; git add -A; git commit -qm up2; git push -q origin HEAD:main; cd "$T/fs" || exit 2
FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/ro" 2>&1; lr=$?
FAC_CHECK=true bash "$F" land _tmp/wt-x 标题 "$T/sync-body" > "$T/o" 2>&1; la=$?
! grep -q '主检出的 .factory' "$T/ro" && [ $lr = 0 ] && [ $la = 0 ]; r=$?; [ $r = 0 ] || { echo "--autoalign la=$la lr=$lr--"; cat "$T/o" "$T/ro"; }; ok "只是落后远端主线：能自动对齐的直接快进对齐（派作者、合并都不用写理由）" $r; rm -rf "$T/fs-up2"
git fetch -q origin; git remote set-url origin "$T/no-such-remote"; bash "$F" health > "$T/o" 2>&1; a=$?; ! grep -q '主检出的 .factory' "$T/o"; b=$?; [ $a = 0 ] && [ $b = 0 ]; ok "远端拿不到时跳过和远端一致这一项，不拿旧缓存报错" $?
# .factory 只放本地的项目（公开仓库，.factory 不进 Git）：用户点头后 fac factory local --ack <用户原话> 记进本机 ~/.config/factory/factory-local（一行一个：项目根的真实路径、日期、原话）。
# 记了以后派作者、合并、批合不用写理由，bypass.tsv 不多一行，调度室接入（fac dispatch join 先问 fac sync）不多话，health 显示一行；同一台机器上别的项目照旧拦；
# 写在项目 .factory/config 里的不算；撤了以后照拦；主线上也有一份时照拦并说清；本地那份缺该有的文件时也拦
# （负向核对：factory_sync 不看声明，a、f 红；factory_local 不解真实路径，d 红；pk_loc 那段提示拿掉，e 红）
FLF="$HOME/.config/factory/factory-local"
loc_setup() { sync_setup ignoreall; rm -f "$FLF"; echo '# 项目规矩' > .factory/rules.md; : > _tmp/factory/bypass.tsv; }
loc_wtx() { git worktree remove --force _tmp/wt-x >/dev/null 2>&1; rm -rf _tmp/wt-x; git branch -qD factory/x >/dev/null 2>&1; bash "$F" wt x >/dev/null 2>&1; echo "x $RANDOM" > _tmp/wt-x/x; git -C _tmp/wt-x add x; git -C _tmp/wt-x commit -qm x; bash "$F" receipt wt-x --user 自检 >/dev/null 2>&1; }   # 每回换一份新改动、开一张回执：合完的主线上原来那份已经在了
loc_run() { (cd "$1" && FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/lo" 2>&1); echo "$? $(grep -c . "$1/_tmp/factory/bypass.tsv" 2>/dev/null)"; }
loc_setup; bash "$F" factory local > "$T/lo" 2>&1; x1=$?; bash "$F" factory local --ack $' \t ' > "$T/lo2" 2>&1; x2=$?; [ ! -s "$FLF" ]; x3=$?
[ "$(loc_run "$T/fs")" = "2 0" ]; x4=$?   # 没声明：.factory 被忽略，照拦，不记 bypass
bash "$F" factory local --ack '仓库公开，.factory 不进 Git，就这么办' > "$T/lo3" 2>&1; x5=$?; grep -qx "$T/fs	$(date +%F)	仓库公开，.factory 不进 Git，就这么办" "$FLF"; x6=$?
[ "$x1$x2$x3$x4$x5$x6" = 220000 ]; ok "fac factory：缺用户原话不收；没声明的项目 .factory 被忽略时派作者照拦、不记 bypass；带了原话记进本机登记（项目根的真实路径、日期、原话）$x1$x2$x3$x4$x5$x6" $?
[ "$(loc_run "$T/fs")" = "0 0" ] && ! has "$(cat "$T/lo")" '主检出的 .factory'; a=$?   # 声明了：不带理由派得出去，bypass.tsv 不多一行
bash "$F" land _tmp/wt-x 标题 "$T/sync-body" > "$T/ll" 2>&1; l1=$?; loc_wtx; bash "$F" wt y >/dev/null 2>&1; echo y > _tmp/wt-y/y; git -C _tmp/wt-y add y; git -C _tmp/wt-y commit -qm y; bash "$F" receipt wt-y --user 看过了 >/dev/null 2>&1
printf '标题-x\n\n做了 x\n' > "$T/lm-x"; printf '标题-y\n\n做了 y\n' > "$T/lm-y"; bash "$F" land --batch "_tmp/wt-x=$T/lm-x" "_tmp/wt-y=$T/lm-y" > "$T/lb" 2>&1; l2=$?; [ "$(grep -c . _tmp/factory/bypass.tsv)" = 0 ]; b=$?   # 批合走的也是同一道闸
bash "$F" health > "$T/lh" 2>&1; grep -q '^\.factory 只放本地（用户 [0-9-]* 定）' "$T/lh" && ! grep -q '主检出的 .factory' "$T/lh"; c=$?
bash "$F" sync > "$T/ls" 2>&1 && [ ! -s "$T/ls" ]; s1=$?; dj="$(python3 - "$H" "$PWD" <<'PY'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import dispatch
dispatch.join_say(sys.argv[2])
PY
)"; [ -z "$dj" ]; s2=$?
[ $a = 0 ] && [ $l1 = 0 ] && [ $l2 = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $s1 = 0 ] && [ $s2 = 0 ] || { echo "--只放本地 a=$a l1=$l1 l2=$l2 b=$b c=$c s1=$s1 s2=$s2--"; tail -5 "$T/lo" "$T/ll" "$T/lb" 2>/dev/null; }
[ $a = 0 ] && [ $l1 = 0 ] && [ $l2 = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $s1 = 0 ] && [ $s2 = 0 ]; ok "声明了只放本地：作者活不带理由派得出去，land、批合不用理由，bypass.tsv 不多一行；health 显示“.factory 只放本地（用户某日定）”；fac sync、调度室接入不再多话（$a $l1 $l2 $b $c $s1 ${s2}）" $?
loc_wtx; rm -f .factory/rules.md; [ "$(loc_run "$T/fs")" = "2 0" ] && has "$(cat "$T/lo")" '不全' && has "$(cat "$T/lo")" 'rules.md'; t1=$?; bash "$F" health > "$T/lh" 2>&1; grep -q '【要处理】只放本地的 .factory 不全' "$T/lh"; t2=$?; echo '# 项目规矩' > .factory/rules.md; [ "$(loc_run "$T/fs")" = "0 0" ]; t3=$?
[ $t1 = 0 ] && [ $t2 = 0 ] && [ $t3 = 0 ]; ok "只放本地就不和主线比了，只查本地那份齐不齐：缺 rules.md 时 health 报缺哪个、派作者拦；补上就过 $t1$t2$t3" $?
# 同一台机器上没声明的项目照旧拦：登记里只有 $T/fs，隔壁 fs2 同样的 .factory 被忽略，派作者照样拦
git clone -q "$T/fs.git" "$T/fs2"; (cd "$T/fs2" && bash "$F" wt x >/dev/null 2>&1 && mkdir -p .factory _tmp/factory/sj && echo x > .factory/config && printf '资源：cpu=0.1 mem=0.1。\n# 任务\n' > _tmp/factory/sj/brief.md && : > _tmp/factory/bypass.tsv)
[ "$(loc_run "$T/fs2")" = "2 0" ] && has "$(cat "$T/lo")" '先去掉忽略规则'; a1=$?; rm -rf "$T/fs2"
# 按真实路径认：从软链接进来的目录登记、别的工作树里查，认得出同一份，登记里还是一行；列表里标出当前项目
ln -sfn "$T/fs" "$T/fs-link"; (cd "$T/fs-link" && bash "$F" factory local --ack '从软链接进来说的' > /dev/null 2>&1); git worktree add -q "$T/fs-wt" origin/main >/dev/null 2>&1
(cd "$T/fs-wt" && bash "$F" sync > "$T/ls" 2>&1); [ ! -s "$T/ls" ]; d1=$?; git worktree remove --force "$T/fs-wt" >/dev/null 2>&1; [ "$(grep -c . "$FLF")" = 1 ]; d2=$?; rm -f "$T/fs-link"
bash "$F" factory > "$T/lls" 2>&1; has "$(cat "$T/lls")" "$T/fs	$(date +%F)	从软链接进来说的" && has "$(cat "$T/lls")" '← 这个项目'; d3=$?
bash "$F" factory rm "$T/nope" > "$T/lo" 2>&1; d4=$?
[ $a1 = 0 ] && [ $d1 = 0 ] && [ $d2 = 0 ] && [ $d3 = 0 ] && [ $d4 -ne 0 ]; ok "同一台机器上没声明的项目照旧拦；按项目根的真实路径认（软链接进来的目录登记、别的工作树里查，是同一份），列表里标出当前项目 $a1$d1$d2$d3$d4" $?
# 写在项目里的不算：.factory/config 里写 FAC_FACTORY_LOCAL=1，没在本机登记，照样拦，并说该写哪
bash "$F" factory rm > /dev/null 2>&1; printf 'FAC_FACTORY_LOCAL=1\n' >> .factory/config; [ "$(loc_run "$T/fs")" = "2 0" ]; e1=$?; has "$(cat "$T/lo")" 'FAC_FACTORY_LOCAL' && has "$(cat "$T/lo")" 'fac factory local --ack' && has "$(cat "$T/lo")" '先去掉忽略规则'; e2=$?
[ $e1 = 0 ] && [ $e2 = 0 ]; ok "项目自己的 .factory/config 里写这个声明不算数：照样拦，说出该在本机怎么记 $e1$e2" $?
printf 'FAC_CHECK=true\n' > .factory/config; bash "$F" factory local --ack '用户点头了' > /dev/null 2>&1; [ "$(loc_run "$T/fs")" = "0 0" ]; f1=$?; bash "$F" factory rm > "$T/lo" 2>&1; f2=$?; [ ! -s "$FLF" ]; f3=$?; [ "$(loc_run "$T/fs")" = "2 0" ]; f4=$?
[ $f1$f2$f3$f4 = 0000 ]; ok "撤了以后照拦：fac factory rm 拿掉那一行，派作者又被拦 $f1$f2$f3$f4" $?
# 两头打架：声明了只放本地，主线上却有一份 .factory：health 报、派作者和 land 拦，说清两头各是什么、怎么收场
bash "$F" factory local --ack '用户点头了' > /dev/null 2>&1; git clone -q "$T/fs.git" "$T/fs-up"; (cd "$T/fs-up" && mkdir -p .factory && echo x > .factory/up.md && git add -f .factory && git commit -qm 把factory提上去 && git push -q origin HEAD:main); git fetch -q origin
[ "$(loc_run "$T/fs")" = "2 0" ]; g1=$?; has "$(cat "$T/lo")" '两头打架' && has "$(cat "$T/lo")" 'fac factory rm'; g2=$?
bash "$F" health > "$T/lh" 2>&1; grep -q '【要处理】主检出的 .factory' "$T/lh" && has "$(cat "$T/lh")" '两头打架'; g3=$?
bash "$F" land _tmp/wt-x 标题 "$T/sync-body" > "$T/ll" 2>&1; g4=$?; has "$(cat "$T/ll")" '两头打架'; g5=$?
[ $g1 = 0 ] && [ $g2 = 0 ] && [ $g3 = 0 ] && [ $g4 -ne 0 ] && [ $g5 = 0 ]; ok "声明了只放本地，主线上又有一份 .factory：两头打架说出来，照没声明的拦（派作者、land、health）$g1$g2$g3$g4$g5" $?
bash "$F" factory rm > /dev/null 2>&1; rm -rf "$T/fs-up"; cd "$SVR" || exit 2
sync_setup noskill; git clone -q "$T/fs.git" "$T/fs-up"; cd "$T/fs-up" || exit 2; mkdir -p .agents/skills/verify-x; echo x > .agents/skills/verify-x/SKILL.md; git add -A; git commit -qm verifier; git push -q origin HEAD:main; cd "$T/fs" || exit 2
bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '主检出落后' "$T/o"; b=$?; ! grep -q '还没有验收 skill' "$T/o"; c=$?; [ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "主线上已有验收 skill、主检出落后时，health 不说没有，说主检出落后" $?
sync_setup noskill; git rm -rq .factory; git commit -qm nofactory; git push -q origin HEAD:main; git fetch -q origin
rm -rf "$T/fs-up"; git clone -q "$T/fs.git" "$T/fs-up"; cd "$T/fs-up" || exit 2; mkdir -p .agents/skills/verify-x; echo x > .agents/skills/verify-x/SKILL.md; git add -A; git commit -qm verifier; git push -q origin HEAD:main; cd "$T/fs" || exit 2
bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '主检出落后' "$T/o"; b=$?; ! grep -q '还没有验收 skill' "$T/o"; c=$?; [ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "没有 .factory 的项目判断验收 skill 前也先 fetch，主检出落后不说没有" $?
git checkout -q -b side; bash "$F" health > "$T/o" 2>&1; ! grep -q '主检出的 .factory' "$T/o"; ok "没有 .factory 的项目停在别的分支也不受这道闸影响" $?
sync_setup; FAC_BASE=nosuch bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '可能拼错，本地和远端都没有 nosuch' "$T/o"; b=$?; [ $a -ne 0 ] && [ $b = 0 ]; ok "FAC_BASE 写成不存在的分支：health 提示可能拼错" $?
FAC_BASE=nosuch bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/o" 2>&1; a=$?; grep -q '可能拼错，本地和远端都没有 nosuch' "$T/o"; b=$?; grep -q '切回 nosuch' "$T/o"; c=$?; [ $a -ne 0 ] && [ $b = 0 ] && [ $c != 0 ]; ok "FAC_BASE 拼错时派作者的拒绝也说可能拼错，不叫人切回不存在的分支" $?
cd "$SVR" || exit 2

land() { bash "$F" land "$X" 标题 "$T/body" > "$T/o" 2>&1; }
land; has "$(cat "$T/o")" 没有验收回执; ok "没验收不合" $?
mkdir -p _tmp/factory/a1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/a1/brief.md
acc() { FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
rcp() { bash "$F" receipt "$X" "$@" > "$T/o" 2>&1; }
# 验收任务书没写界面要不要、项目也没声明：fac accept 不建验收工作树、不派、不记回执，说清写哪一行
mkdir -p _tmp/factory/ax; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ax/brief.md
FAC_AUTHOR=enga bash "$F" accept ax enga "$X" 60 > "$T/o" 2>&1; a=$?
[ "$a" = 2 ] && has "$(cat "$T/o")" '验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一' && [ ! -e _tmp/wt-acc-ax ] && [ ! -e _tmp/factory/ax/accept.tsv ] && ! grep -q ax _tmp/factory/accepts.tsv 2>/dev/null; b=$?
[ "$a" = 2 ] && [ "$b" = 0 ] || { echo "--二选一缺失 rc=$a--"; cat "$T/o"; }; rm -rf _tmp/factory/ax _tmp/wt-acc-ax; git branch -D acc/ax >/dev/null 2>&1
[ "$a" = 2 ] && [ "$b" = 0 ]; ok "验收任务书没写界面要不要、项目 .factory/config 也没声明：fac accept 不派，提示写“需要：界面验收”或“需要：无界面”" $?
# “照样要能用的”是必填：缺这一节、这一节空的都不开工；拒的时候把能照抄的两行和队列老任务书怎么补写清（负向核对：fac accept 不查这一节，这两条会派出去，红）
mkdir -p _tmp/factory/ams; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n' > _tmp/factory/ams/brief.md
FAC_AUTHOR=enga bash "$F" accept ams enga "$X" 60 > "$T/o" 2>&1; a=$?; oa="$(cat "$T/o")"
printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n\n## 用户场景\n空\n' > _tmp/factory/ams/brief.md
FAC_AUTHOR=enga bash "$F" accept ams enga "$X" 60 > "$T/o" 2>&1; b=$?; ob="$(cat "$T/o")"
[ $a = 2 ] && [ $b = 2 ] && has "$oa" '缺“照样要能用的”一节' && has "$oa" '没有收紧写“没有收紧”' && has "$oa" '## 照样要能用的' && has "$oa" '队列里已有的老任务书' && has "$ob" '这一节是空的' && [ ! -e _tmp/wt-acc-ams ] && [ ! -e _tmp/factory/ams/accept.tsv ]; r=$?
[ $r = 0 ] || { echo "--照样要能用的 $a/$b--"; cat "$T/o"; }
ok "验收任务书缺“照样要能用的”（或空节）不开工，说清怎么补、队列老任务书照着加哪两行" $r
rm -rf _tmp/factory/ams
# 任务书点名的材料读不到：accept 把 fac run 的 77 原样交出去，泵才认得出是“改了任务书再来”（负向核对：收尾照旧折成 1，红）
mkdir -p _tmp/factory/axm; printf '# 验\n需要：无界面\n材料：%s/没有这份.txt\n## 照样要能用的\n没有收紧\n' "$T" > _tmp/factory/axm/brief.md
FAC_AUTHOR=enga bash "$F" accept axm engb "$X" 60 > "$T/o" 2>&1; a=$?
[ "$a" = 77 ] && has "$(cat "$T/o")" 材料读不到 && [ ! -e _tmp/factory/axm/accept.tsv ] && [ ! -e _tmp/wt-acc-axm ] && [ ! -s _tmp/factory/accepts.tsv ]; r=$?; [ $r = 0 ] || { echo "--axm a=$a--"; tail -12 "$T/o"; }; ok "验收的材料读不到：fac accept 退出 77，不折成 1，不记台账、不算没过一轮" $r; git worktree remove --force _tmp/wt-acc-axm 2>/dev/null; git branch -qD acc/axm 2>/dev/null; rm -rf _tmp/factory/axm
rcp a1; [ $? -ne 0 ]; ok "没派过验收，开不了回执" $?
rcp VERIFIED "$T/body"; [ $? -ne 0 ]; ok "主幕僚不能自己记一张" $?
acc VERIFIED engb; has "$(cat "$T/o")" 就是作者; ok "作者那家不能验" $?
cp "$EN/engb" "$EN/engb-fast"; FAC_AUTHOR=engb acc VERIFIED engb-fast; has "$(cat "$T/o")" '就是作者那一家（作者是 engb）'; ok "作者本家的快速档也不能验" $?; rm -f "$EN/engb-fast"
acc INCONCLUSIVE enga; rcp a1; has "$(cat "$T/o")" INCONCLUSIVE; ok "INCONCLUSIVE 不算过" $?
land; ilrc=$?; ilmsg="$(cat "$T/o")"
FAKE_SAY='第 3 条没过。verdict：NOT_VERIFIED' bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; a="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" 'verdict: No such file'; b=$?
[ "$a" = INCONCLUSIVE ] && [ $b != 0 ] && has "$(cat "$T/o")" '报告正文里写的是 NOT_VERIFIED，只当参考'; rcv=$?; [ $rcv = 0 ] || { echo "--只在正文里写结论 out--"; tail -5 "$T/o"; cat _tmp/factory/a1/accept.tsv; cat _tmp/factory/a1/out-enga/stdout.txt; }
ok "没有 verdict 文件：正文里写了结论也不算数，判 INCONCLUSIVE、把正文写的带一句给人参考（负向核对：从正文补 verdict，判成 NOT_VERIFIED，红）" $rcv
# 上一轮审查的阻断和中，原样附进验收任务书（复审闸转交验收时，验收人要知道重跑哪些复现）：这条分支最近一轮审查的报告里，行首 [阻断]、[中] 的附上（带列表记号的也算），[低] 的不附。
# 上面两轮审的都是 j1，报告里没有阻断和中：这一节照写，说没有（负向核对：拿掉 accept 往 run 传 FAC_REVIEW_ITEMS 那一处，任务书里没有这一节，红）
cp _tmp/factory/reviews.tsv "$T/rev.bak"
has "$(cat _tmp/factory/a1/out-enga/got.md)" '上一轮审查报告（j1）里没有'; a=$?; [ "$(grep -c '^## 上一轮审查的阻断项，逐条重跑复现' _tmp/factory/a1/out-enga/got.md)" = 1 ]; b=$?
ok "上一轮审查报告里没有阻断和中：验收任务书里这一节照写，说没有，一节只出一遍（${a}${b}）" $(( a | b ))
mkdir -p _tmp/factory/rvb/out-enga; printf 'r9-bbbb\n' > _tmp/factory/rvb/round; printf 'r9-bbbb\n' > _tmp/factory/rvb/out-enga/round
printf '轮次：r9-bbbb\n看了全部\n[阻断] a.py:3 空输入 → 崩。跑 python a.py 空。加判空\n- [中] b.py:4 文案看错。截图对照\n[低] c.py:5 命名\n结论：NO\n' > _tmp/factory/rvb/out-enga/stdout.txt
printf 'factory-x\t%s\trvb\tNO\tx\t%s\n' "$(date -u +%FT%TZ)" "$(git -C "$X" rev-parse HEAD)" >> _tmp/factory/reviews.tsv
# 第 3 次不过：同一分支在 accepts.tsv 里已有 2 轮没过，再派先写 _tmp/factory/<活名>/premise.md 的共同前提；没写拦下、点出三条规矩（负向核对：拿掉 accept 里的 premise_gate 那一行，头一条照样派出去，红）
nb0="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; na0="$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')"
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸：factory-x 已经 2 轮验收没过，这是第 3 次' && has "$(cat "$T/o")" '环境失败不算一轮' && has "$(cat "$T/o")" '常规测试不做耗时判断' && has "$(cat "$T/o")" '同处错两次换层' && has "$(cat "$T/o")" 'premise.md'; b=$?
[ "$a" = 2 ] && [ "$b" = 0 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = "$nb0" ] && [ "$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')" = "$na0" ] && grep -q $'\t共同前提\tfactory-x$' _tmp/factory/blocked.tsv; ok "第 3 次验收没写共同前提：拦下不派、不记派工和轮次，点出三条规矩，说清写哪个文件（${a}${b}）" $?
printf '# 这几轮的共同前提\n前两轮都假定替身一定写 verdict。\n' > _tmp/factory/a1/premise.md
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸'; b=$?
bt='[阻断] a.py:3 空输入 → 崩。跑 python a.py 空。加判空'; zm='- [中] b.py:4 文案看错。截图对照'
grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md && ! grep -qF 'c.py:5' _tmp/factory/a1/out-enga/got.md; c=$?
ok "写了共同前提放行，三条规矩照点；上一轮审查的阻断和中（带列表记号的也算）原样附进验收任务书，[低] 的不附（${a}${b}${c}）" $(( a | b | c ))
# 上一轮审查完成后同名审查又被派（这一轮没跑完或还在跑）：上一轮的报告和令牌已经挪进 old/，当前 round 是新一轮的。reviews.tsv 记着完成那一轮的令牌，照它到 old/ 里找，
# 阻断和中照样附进验收任务书（负向核对：prev_review 退回只看当前 round、只查顶层 out-*，头一条红）；老记录没令牌的挑 old/ 里最新的一份；真找不到才说找不到
mv _tmp/factory/rvb/out-enga/stdout.txt _tmp/factory/rvb/out-enga/round "$T/"; mkdir -p _tmp/factory/rvb/out-enga/old/0101-000000; mv "$T/stdout.txt" "$T/round" _tmp/factory/rvb/out-enga/old/0101-000000/
printf 'r10-cccc\n' > _tmp/factory/rvb/out-enga/round; printf 'r10-cccc\n' > _tmp/factory/rvb/round
awk -F'\t' -v OFS='\t' '$1=="factory-x"&&$3=="rvb"{$7="r9-bbbb"} 1' _tmp/factory/reviews.tsv > "$T/rev2"; cp "$T/rev2" _tmp/factory/reviews.tsv
acc VERIFIED enga; a=$?; grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md && ! has "$(cat _tmp/factory/a1/out-enga/got.md)" '没找到上一轮审查报告'; b=$?
awk -F'\t' -v OFS='\t' '$1=="factory-x"&&$3=="rvb"{$7=""; NF=6} 1' _tmp/factory/reviews.tsv > "$T/rev2"; cp "$T/rev2" _tmp/factory/reviews.tsv
acc VERIFIED enga; c=$?; grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "上一轮审查报告：同名审查被重派、报告挪进 old/ 以后照 reviews.tsv 记的令牌照样找得到，阻断和中不漏；老记录没令牌的挑最新的一份（${a}${b}${c}${d}）" $?
rm -f _tmp/factory/a1/premise.md; FAKE_VERDICT=VERIFIED FAC_NO_PREMISE=夹具里连着验 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; a=$?; grep -q $'\t没写共同前提\tfactory-x\t夹具里连着验$' _tmp/factory/bypass.tsv; b=$?
ok "写了理由直接派：放行，理由进 bypass.tsv（${a}${b}）" $(( a | b ))
# 只数没过的：VERIFIED 的不算；行尾标了“环境失败”的也不算一轮（修环境重跑），没标的全算（负向核对：数轮次时不看结论、不看行尾的标记，头两条也被拦，红）
cp _tmp/factory/accepts.tsv "$T/acc.bak"; printf 't\tv\tfactory-x\te\tVERIFIED\nt\tv\tfactory-x\te\tVERIFIED\n' > _tmp/factory/accepts.tsv
acc VERIFIED enga; a=$?; ! has "$(cat "$T/o")" '共同前提闸'; printf 't\tv\tfactory-x\te\tNOT_VERIFIED\nt\tv\tfactory-x\te\tNOT_VERIFIED\t环境失败\n' > _tmp/factory/accepts.tsv
acc VERIFIED enga; b=$?; ! has "$(cat "$T/o")" '共同前提闸'; printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' >> _tmp/factory/accepts.tsv; acc VERIFIED enga; c=$?; has "$(cat "$T/o")" '共同前提闸'; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 2 ] && [ "$d" = 0 ]; ok "数验收轮次只数没过的：VERIFIED 的不算，标了环境失败的不算，两轮没过才拦（${a}${b}${c}）" $?
cp "$T/acc.bak" _tmp/factory/accepts.tsv; printf '# 这几轮的共同前提\n自检后面的用例接着用这条分支验。\n' > _tmp/factory/a1/premise.md
# 共同前提绑轮次：放行时把“当时没过几轮”和 premise.md 的指纹记进 premise.tsv（按分支记）。之后又没过一轮，文件一个字没改就拦（第 4 次），改过才放行；第 5 次同理；
# 换个活名把旧文件原样拷过去也算原样；写了理由照旧放行、记 bypass.tsv（负向核对：premise_gate 退回只核“非空存在”，第 4 次、换活名两条红）
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸'; e=$?                                       # 第 3 次放行：记下当时 2 轮、这份文件的指纹
printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' >> _tmp/factory/accepts.tsv                                 # 第 3 次也没过
nb1="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; acc VERIFIED enga; b=$?; has "$(cat "$T/o")" '又没过了 1 轮' && has "$(cat "$T/o")" '一个字没改' && ! has "$(cat "$T/o")" '还没写'; f=$?
[ "$b" = 2 ] && [ "$nb1" = "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" ] && grep -q $'\t共同前提\tfactory-x$' _tmp/factory/blocked.tsv; g=$?
mkdir -p _tmp/factory/a2; cp _tmp/factory/a1/brief.md _tmp/factory/a2/brief.md; cp _tmp/factory/a1/premise.md _tmp/factory/a2/premise.md   # 换个活名，旧文件原样拷过去
nb2="$(grep -c '"job":"a2"' _tmp/factory/tally.jsonl)"; FAKE_VERDICT=VERIFIED bash "$F" accept a2 enga "$X" 60 > "$T/o" 2>&1; c=$?; has "$(cat "$T/o")" '又没过了 1 轮' && [ "$nb2" = "$(grep -c '"job":"a2"' _tmp/factory/tally.jsonl)" ] && [ ! -e _tmp/factory/a2/accept.tsv ]; h=$?
rm -rf _tmp/factory/a2
printf '\n这次改了：第 3 次没过是因为任务书没写清要带令牌。\n' >> _tmp/factory/a1/premise.md                   # 照新没过的那一轮更新过
acc VERIFIED enga; d=$?; has "$(cat "$T/o")" '共同前提闸'; i=$?                                         # 第 4 次放行：记下 3 轮、新指纹
printf 't\tv\tfactory-x\te\tINCONCLUSIVE\n' >> _tmp/factory/accepts.tsv                                 # 第 4 次也没过
acc VERIFIED enga; j=$?; has "$(cat "$T/o")" '又没过了 1 轮'; k=$?                                       # 第 5 次：原样再派又拦
nb3="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; FAKE_VERDICT=VERIFIED FAC_NO_PREMISE=第5次夹具 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; l=$?
grep -q $'\t没写共同前提\tfactory-x\t第5次夹具$' _tmp/factory/bypass.tsv && [ "$l" = 0 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = $((nb3+1)) ]; m=$?
[ "$a" = 0 ] && [ "$b" = 2 ] && [ "$c" = 2 ] && [ "$d" = 0 ] && [ "$j" = 2 ] && [ "${e}${f}${g}${h}${i}${k}${m}" = 0000000 ]; ok "共同前提绑轮次：第 3 次放行时记下没过几轮和文件指纹，第 3 次也没过后原样再派（第 4 次）拦下，更新过才放行，第 5 次同理；换活名拷旧文件一样拦；写了理由放行并记 bypass.tsv（${a}${b}${c}${d}${j}）" $?
cp "$T/acc.bak" _tmp/factory/accepts.tsv
# 这道闸验完了：后面的用例验的是 verdict 怎么核，同一条分支还会没过好几轮，每次派之前换一份共同前提（闸要求每多一轮没过就更新）
prem() { pc=$(( ${pc:-0} + 1 )); printf '# 这几轮的共同前提\n自检夹具：第 %s 次派验收，每派一次换一份。\n' "$pc" > _tmp/factory/a1/premise.md; }
acc() { prem; FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
# 找不到上一轮审查报告（这条分支没审过）：任务书里说一句，不拦（负向核对：找不到就拦，红）
grep -v $'^factory-x\t' _tmp/factory/reviews.tsv > "$T/rev"; cp "$T/rev" _tmp/factory/reviews.tsv   # 不接 &&：表里只有这条分支的行时 grep 一行没选中、退出 1，照换空表
acc VERIFIED enga; a=$?; has "$(cat _tmp/factory/a1/out-enga/got.md)" '没找到上一轮审查报告'; b=$?
cp "$T/rev.bak" _tmp/factory/reviews.tsv; rm -rf _tmp/factory/rvb; ok "找不到上一轮审查报告：验收任务书里说一句，照派不拦（${a}${b}）" $(( a | b ))
# 受控样板：.factory/config 写 FAC_SAMPLES=<项目根相对或绝对路径>，验收任务书头部列出来（只读）；路径不存在停下说清、不派（负向核对：拿掉 run 里那一行，头部没有这一行，红）
mkdir -p _tmp/samples; printf 'FAC_SAMPLES=_tmp/samples\n' > .factory/config; acc VERIFIED enga; a=$?
root="$(pwd -P)/_tmp"   # 证据目录只写工作树的相对路径；项目根下的 _tmp 就是受控样板所在
grep -qF "受控样板：$root/samples（只读，不改、不拷出仓库）" _tmp/factory/a1/out-enga/got.md && [ "$(grep -n '^受控样板：' _tmp/factory/a1/out-enga/got.md | cut -d: -f1)" -lt "$(grep -n -x -F '# 验收' _tmp/factory/a1/out-enga/got.md | cut -d: -f1)" ]; b=$?
printf 'FAC_SAMPLES=%s\n' "$root/samples" > .factory/config; acc VERIFIED enga; grep -qF "受控样板：$root/samples（只读，不改、不拷出仓库）" _tmp/factory/a1/out-enga/got.md; c=$?
printf 'FAC_SAMPLES=_tmp/no-such-samples\n' > .factory/config; nb0="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; d=$?; has "$(cat "$T/o")" '受控样板的路径不存在' && [ "$d" = 2 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = "$nb0" ]; e=$?; d=0
rm -f .factory/config; acc VERIFIED enga; ! grep -q '^受控样板：' _tmp/factory/a1/out-enga/got.md; f=$?
ok "受控样板：项目根相对、绝对路径都写进验收任务书头部；路径不存在停下说清、不派；没设不写（${a}${b}${c}${d}${e}${f}）" $(( a | b | c | d | e | f ))
# 验收起止的负载记进证据目录 load.txt：时间、loadavg、核数、正在跑的 fac 活，起止各一条；结束时负载超过核数提醒、行尾记环境失败；工人没派出去也记（负向核对：拿掉 load_note 那两行，load.txt 不在，红）
mkdir -p _tmp/factory/slp; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/slp/brief.md; FAKE_SLEEP=8 bash "$F" run engb slp "$X" 60 调研 >/dev/null 2>&1 &
for i in 1 2 3 4 5 6 7 8 9 10; do [ -f _tmp/factory/running/slp-engb ] && break; sleep 1; done
acc VERIFIED enga; wait; ev="$(ls -td _tmp/factory/a1/evidence-* | head -1)"
read -r badl _ < <(LC_ALL=C awk -F'\t' 'NF!=6||$2!="本机"||$4!~/^[0-9.]+ [0-9.]+ [0-9.]+$/||$5!~/^[0-9]+$/||$1=="开始"&&index($6,"slp（调研）")==0' "$ev/load.txt" | wc -l)   # load.txt 每行六段：起止、机器（本机验收是“本机”）、时间、loadavg、核数、在跑的活
[ "$(cut -f1 "$ev/load.txt" | tr '\n' ' ')" = "开始 结束 " ] && [ "$badl" -eq 0 ]; a=$?
! has "$(cat "$T/o")" '验收时机器忙'; b=$?
FAC_LOADAVG='9999 1 1' acc VERIFIED enga; has "$(cat "$T/o")" '验收时机器忙，结果可能受影响：结束时负载 9999' && has "$(cat "$T/o")" "核数 $(getconf _NPROCESSORS_ONLN)（本机）" && LC_ALL=C awk -F'\t' 'END{exit !($5=="VERIFIED" && $6=="环境失败")}' _tmp/factory/accepts.tsv; c=$?
# 环境失败只认 fac run 自己写下的原因，不按退出码一概而论：本地工人自己退 75 不算（工人契约只说失败退非零），照算一轮（负向核对：accept 退回 case "$rc" in 75|76|73，这条红）
FAKE_RC=75 acc VERIFIED enga; awk -F'\t' 'END{exit !($5=="VERIFIED" && $6=="")}' _tmp/factory/accepts.tsv && ! has "$(cat "$T/o")" '记了一笔环境失败'; d=$?
# fac 自己写下的原因之一：排队到点没派出去（placing 退 75、末行“没派出去：排队超过”）→ out 目录里有 envfail，记环境失败、不算一轮；没派出去就没有执行机，load.txt 的机器写“没派出去”、负载写“读不到”
# （负向核对：fac run 不写 envfail，这条红）
cp _tmp/factory/a1/brief.md "$T/a1brief"; printf '# 验收\n资源：cpu=4 mem=1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/a1/brief.md; prem
env -u FAC_NO_QUEUE FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.1" FAC_QUEUE_MAX=0 FAC_QUEUE_POLL=0.2 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; e=$?; cp "$T/a1brief" _tmp/factory/a1/brief.md
[ "$e" = 1 ] && [ "$(cat _tmp/factory/a1/out-enga/rc)" = 75 ] && grep -q '^没派出去：排队超过 0 分钟，各处都放不下$' "$T/o" && [ -s _tmp/factory/a1/out-enga/envfail ] && has "$(cat "$T/o")" '记了一笔环境失败（排队超时没派出去：排队超过 0 分钟' && LC_ALL=C awk -F'\t' 'END{exit !($5=="INCONCLUSIVE" && $6=="环境失败")}' _tmp/factory/accepts.tsv; f=$?   # fac accept 自己的退出码：不是 VERIFIED 就是 1；工人的 75 在 rc 里
ev="$(ls -td _tmp/factory/a1/evidence-* | head -1)"; [ "$(cut -f1,2 "$ev/load.txt" | tr '\n\t' '  ')" = "开始 没派出去 结束 没派出去 " ] && [ "$(LC_ALL=C awk -F'\t' '$1=="结束"{print $4}' "$ev/load.txt")" = 读不到 ]; g=$?
[ $(( a | b | c | d | f | g )) = 0 ]; ok "验收起止各记一次负载进 load.txt（起止、机器、时间、loadavg、核数、在跑的 fac 活）；结束时执行机负载超过核数提醒、记环境失败。环境失败只认 fac 自己写下的原因：排队到点没派出去记、本地工人自己退 75 不记；没派出去的 load.txt 写“没派出去”“读不到”（${a}${b}${c}${d}${f}${g}）" $?
# 远程验收的 load.txt：远程那台自己记的两行原样抄进来，没带回来的行写“读不到”，不拿主控机的顶替（真远程那一段另验；负向核对：load_lines 缺行时不补“读不到”，这条红）
ll="$(d="$(mktemp -d)"; mkdir -p "$d/ro" "$d/ev"; printf '开始\tfh\t2026-01-01T00:00:00Z\t9.5 1 1\t4\t在跑的 fac 活：远程机上看不到\n' > "$d/ro/load.txt"
bash -c "$(sed -n '/^load_lines() {/,/^}/p' "$H/scripts/fac")
load_lines \"\$1/ev\" \"\$1/ro\" fh host \"\$2\" \"\$3\"; cat \"\$1/ev/load.txt\"; rm -rf \"\$1\"" _ "$d" $'t0\t1 1 1\t8\t无' $'t1\t1 1 1\t8\t无')"
[ "$(printf '%s\n' "$ll" | cut -f1,2,4 | tr '\n\t' '  ')" = "开始 fh 9.5 1 1 结束 fh 读不到 " ]; ok "远程验收的 load.txt：远程自己记的行原样抄进来，没带回来的行写“读不到”，不拿主控机的顶替 $ll" $?
rm -rf _tmp/factory/slp
FAKE_RC=3 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没跑完; ok "验收人跑挂了不算过" $?
FAKE_NOEV=1 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没留下证据; ok "没证据不算过" $?
FAKE_REAL=真机试登录 acc VERIFIED enga; [ -s _tmp/factory/holds/factory-x ]; ok "替身验不出的自动挂成条件" $?
# fac accept 机器核 verdict（references/acceptance.md「fac accept 怎么核」）。任务书头部只写工作树的相对路径 _tmp/evidence/，不出现主控机绝对路径
evd="$(sed -n 's/^证据目录：//p' _tmp/factory/a1/out-enga/got.md | head -1)"; grep -q '^轮次：r[0-9]*-' _tmp/factory/a1/out-enga/got.md && [ "$evd" = '_tmp/evidence/' ] && ! grep -q "$PWD" _tmp/factory/a1/out-enga/got.md && [ -d "$(ls -td _tmp/factory/a1/evidence-* | head -1)" ]; ok "验收任务书头部只给工作树的相对路径 _tmp/evidence/，不出现主控机绝对路径（${evd}）" $?
# 派验收前把验收工作树的 _tmp/evidence 清掉，上一轮的不混进来（负向核对：拿掉 fac run 里清 _tmp/evidence 那一行，这条红）
mk ce ce; mkdir -p _tmp/factory/ce _tmp/wt-ce/_tmp/evidence; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/ce/brief.md; echo 上一轮 > _tmp/wt-ce/_tmp/evidence/old.txt
bash "$F" run engb ce _tmp/wt-ce 60 验收 > "$T/o" 2>&1; a=$?
[ ! -e _tmp/wt-ce/_tmp/evidence/old.txt ] && [ "$a" = 0 ]; rcce=$?; [ "$rcce" = 0 ] || { echo "--清证据 a=$a--"; cat "$T/o"; ls -la _tmp/wt-ce/_tmp/evidence 2>&1; }
ok "派验收前清掉验收工作树的 _tmp/evidence，上一轮的不混进来" $rcce
rm -rf _tmp/wt-ce; git branch -qD factory/ce 2>/dev/null || :
# 没带这一轮令牌的 verdict 不算：带别的轮的令牌、没带令牌，都记 INCONCLUSIVE 并说为什么（负向核对：拿掉 accept 里查令牌那一段，前两条仍判 VERIFIED，红）
FAKE_NOTOK=1 acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; q=$?; FAKE_NOTOK=none acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ]; ok "verdict 带别的轮的令牌、没带令牌：不算这一轮的，记 INCONCLUSIVE（${p}、${r}）" $?
# VERIFIED 还要体检退出码是 0：不是 0、没写都降成 INCONCLUSIVE；NOT_VERIFIED 写了非 0 照收（负向核对：拿掉查体检那一段，前两条仍判 VERIFIED，红）
FAKE_CHECK=2 acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '体检退出码是 2，不是 0'; q=$?; FAKE_CHECK=none acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没写体检的退出码'; s2=$?
FAKE_CHECK=1 acc NOT_VERIFIED enga; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ] && [ "$s2" = 0 ] && [ "$t" = NOT_VERIFIED ]; ok "VERIFIED 但体检退出码不是 0、没写：降成 INCONCLUSIVE；NOT_VERIFIED 不降（${p}、${r}、${t}）" $?
mv _tmp/factory/holds/factory-x "$T/holdx-nv"; land; nvrc=$?; nvmsg="$(cat "$T/o")"; mv "$T/holdx-nv" _tmp/factory/holds/factory-x
[ $ilrc -ne 0 ] && [ $nvrc -ne 0 ] && has "$ilmsg" '没有验收回执' && has "$nvmsg" '没有验收回执'; rnv=$?
ok "末轮是 INCONCLUSIVE、NOT_VERIFIED 的分支没有回执，land 一样拒绝" $rnv
# 写了没走到的地图行：照收 VERIFIED，每行挂成合并前条件（负向核对：拿掉 vskip 那一行，holds 里没有这一行，红）
FAKE_SKIP='下单｜小程序入口' acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; grep -qx '没走到的功能地图行：下单｜小程序入口' _tmp/factory/holds/factory-x; q=$?; [ "$p" = VERIFIED ] && [ "$q" = 0 ]; ok "verdict 写了没走到的地图行：照收 VERIFIED，每行挂成合并前条件" $?
# 没走到的地图行里原因写着“与本改动无关”的合成一条（验收人判定无关的地图行（N 行）：甲、乙），开回执前主幕僚兑现这一条就行；没写原因的、写走不到的、地图里对不上这一行的照旧逐条挂；
# 改动碰到的文件在地图那一行（README 那一行和它指向的说明）里列着却写成无关的，不并进汇总、单独挂并点名改动碰到了哪个文件；汇总那条没兑现合并照拦
# （负向核对：hold_skips 换回逐条挂，汇总那条没有，第一句红；去掉查文件那一步，“改动碰到了 x”那句红；合并不拦，后两句红）
mk sk1 sk1; echo 两遍 > _tmp/wt-sk1/x; printf -- '- [支付](pay.md)\n- [登录](login.md)\n' >> _tmp/wt-sk1/.agents/skills/verify-x/features/README.md
for fd in pay login; do printf '## 子功能\n走一遍\n## 怎么到这里\ny\n## 怎么操作\ny\n## 容易看错的地方\ny\n' > "_tmp/wt-sk1/.agents/skills/verify-x/features/$fd.md"; done
git -C _tmp/wt-sk1 add -A; git -C _tmp/wt-sk1 commit -qm 地图
mkdir -p _tmp/factory/sk1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/sk1/brief.md
skacc() { rm -f _tmp/factory/holds/factory-sk1; FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED FAKE_SKIP="$1" bash "$F" accept sk1 enga _tmp/wt-sk1 60 > "$T/o" 2>&1; }
skn() { grep -c . _tmp/factory/holds/factory-sk1 2>/dev/null || echo 0; }
skacc $'支付：与本改动无关\n- 下单：与本改动无关\n- 登录：环境起不来\n- 退款：与本改动无关'; ra=$?
[ "$(skn)" = 4 ] && grep -qx '验收人判定无关的地图行（1 行）：支付' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：下单：与本改动无关（改动碰到了 x）' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：登录：环境起不来' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：退款：与本改动无关' _tmp/factory/holds/factory-sk1 && has "$(cat "$T/o")" '合成了一条合并前条件' && has "$(cat "$T/o")" '改动碰到了地图那一行里列着的文件' && has "$(cat "$T/o")" '地图里对不上这几行'; ra=$?
skacc $'支付: 与本改动无关\n- 登录：与本改动无关\n- 下单：环境起不来'
[ "$(skn)" = 2 ] && grep -qx '验收人判定无关的地图行（2 行）：支付、登录' _tmp/factory/holds/factory-sk1 && grep -qx '没走到的功能地图行：下单：环境起不来' _tmp/factory/holds/factory-sk1 && [ "$(cut -f6 _tmp/factory/sk1/accept.tsv)" = VERIFIED ] && has "$(cat "$T/o")" '验收人判定无关的地图行（2 行）：支付、登录'; rb=$?
bash "$F" land _tmp/wt-sk1 标题 "$T/body" > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" 有条件没兑现; c1=$?
bash "$F" hold factory/sk1 --done '没走到的功能地图行：下单：环境起不来 → 起来了 → 做到' >/dev/null 2>&1; [ "$(skn)" = 1 ]
bash "$F" land _tmp/wt-sk1 标题 "$T/body" > "$T/o" 2>&1; a2=$?; has "$(cat "$T/o")" '验收人判定无关的地图行（2 行）：支付、登录'; c2=$?
[ $ra = 0 ] && [ $rb = 0 ] && [ $a -ne 0 ] && [ $c1 = 0 ] && [ $a2 -ne 0 ] && [ $c2 = 0 ]; r=$?
[ $r = 0 ] || { echo "--地图行汇总 $ra/$rb/$a/$c1/$a2/$c2--"; cat "$T/o"; cat _tmp/factory/holds/factory-sk1 2>&1; }
ok "没走到的地图行写着“与本改动无关”的合成一条，其余照旧逐条挂；改动碰到地图那一行里列着的文件的不并进汇总、点名；汇总那条没兑现合并照拦" $r
git worktree remove --force _tmp/wt-sk1 2>/dev/null; git branch -qD factory/sk1 2>/dev/null; rm -rf _tmp/factory/sk1 _tmp/factory/holds/factory-sk1
# verdict 找两处：写进被验收的工作树 _tmp/evidence 也收得到，搬进证据目录并说一声（负向核对：pick_verdict 不看被验收的工作树，红）
FAKE_EVD="$X/_tmp/evidence" acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '已搬进证据目录'; q=$?; [ "$(cut -f7 _tmp/factory/a1/accept.tsv)" -ge 1 ] && [ "$p" = VERIFIED ] && [ "$q" = 0 ]; ok "verdict 写在被验收的工作树 _tmp/evidence：搬进证据目录、说一声，照收" $?
# 上一轮留在被验收的工作树里的 verdict（旧令牌），这一轮验收人没写 verdict：不能拿它顶（负向核对：同查令牌那一段）
acc "" enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; q=$?; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ]; ok "上一轮留下的 verdict 不算这一轮的：这一轮没写就记 INCONCLUSIVE" $?
# must-real.txt 不论结论是什么都挂成合并前条件，放在证据子目录里的也挂（负向核对：只收顶层的 must-real.txt，红）
FAKE_SUB=sub FAKE_REAL=真机再走一遍 acc NOT_VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; grep -qx '真机再走一遍' _tmp/factory/holds/factory-x; q=$?; [ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ]; ok "must-real.txt 不论结论是什么都挂成合并前条件，证据子目录里的也挂" $?
# must-real.txt 行首“发版前：”经 fac accept 挂到发版前，不挂合并前（负向核对：accept 不认行首“发版前：”，就挂成合并前，红）
mk rlz rlz; RZ="$T/r/_tmp/wt-rlz"
FAC_AUTHOR=engb FAKE_VERDICT=NOT_VERIFIED FAKE_REAL='发版前：真机看新版' bash "$F" accept a1 enga "$RZ" 60 > "$T/o" 2>&1; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"
grep -qx '真机看新版' _tmp/factory/holds/factory-rlz.release; q=$?; ! grep -qx '真机看新版' _tmp/factory/holds/factory-rlz 2>/dev/null; r=$?
rm -f _tmp/factory/holds/factory-rlz _tmp/factory/holds/factory-rlz.release; git worktree remove --force "$RZ" 2>/dev/null; git branch -qD factory/rlz 2>/dev/null
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = 0 ]; ok "must-real.txt 行首“发版前：”经 fac accept 挂到发版前，不挂合并前" $?
FAKE_SKIP='下单｜小程序入口' acc VERIFIED enga; [ "$(cut -f6 _tmp/factory/a1/accept.tsv)" = VERIFIED ]; ok "照规矩写的 VERIFIED 收得到" $?
grep -q 验收守则 _tmp/factory/a1/out-enga/got.md; ok "验收人拿到守则" $?
# 出了结论，验收工作树和 acc/ 分支就收掉（结论、报告、台账在 _tmp/factory/<活名> 下留着）：验的是哪份提交看 accept.tsv 第 2 列（负向核对：accept 结尾不收工作树，“工作树不在了”红）
[ "$(cut -f2 _tmp/factory/a1/accept.tsv)" = "$(git -C "$X" rev-parse HEAD)" ] && [ ! -e _tmp/wt-acc-a1 ] && ! git rev-parse -q --verify refs/heads/acc/a1 >/dev/null 2>&1 && [ -s _tmp/factory/a1/accept.tsv ] && [ -n "$(ls -d _tmp/factory/a1/evidence-*/ 2>/dev/null)" ]; ok "验的是作者那份提交（记在 accept.tsv）；出了结论验收工作树和分支收掉，证据和台账留着" $?
rcp a1; ok "真验过的能开回执" $?
# 同一轮出现两种结论不放行，取最差的（NOT_VERIFIED > INCONCLUSIVE > VERIFIED），说明“结论冲突”：同一份 verdict 里先写 VERIFIED 后写 NOT_VERIFIED；
# 顶层 VERIFIED、证据子目录里带同一轮令牌的 NOT_VERIFIED（或 INCONCLUSIVE）；只在报告正文里写的不算 verdict。只认带这一轮令牌的 verdict，别的轮留下的不进来
# （负向核对：拿掉 accept 里查冲突那一段，头两条仍判 VERIFIED，红）
# 同一份里两个词的走 accv，不走 acc：acc 会把 FAKE_VERDICT 换成自己的第一个参数
accv() { prem; FAKE_VERDICT="$1" bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; }
accv $'VERIFIED\nNOT_VERIFIED'; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; q=$?
FAKE_SUBV=NOT_VERIFIED acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; s2=$?
FAKE_SUBV=INCONCLUSIVE acc VERIFIED enga; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"
rm -rf "$X/_tmp/evidence"   # 被验收的工作树里上一轮留下的 verdict 先清掉：不留着混淆下一条
FAKE_SAY=$'先 verdict：NOT_VERIFIED，重跑后 verdict：VERIFIED' acc "" enga; u="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '只当参考'; s3=$?
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = NOT_VERIFIED ] && [ "$s2" = 0 ] && [ "$t" = INCONCLUSIVE ] && [ "$u" = INCONCLUSIVE ] && [ "$s3" = 0 ]; ok "同一轮出现两种结论（同一份里、顶层和证据子目录）：不放行，取最差的，说明结论冲突；只写在正文里的不算（${p}、${r}、${t}、${u}）" $?
# verdict 只认行首的结论词：说明句里提到别的结论词不算冲突（负向核对：vwords 改回“整词出现就算”，红）
vw="$(bash -c "$(sed -n '/^vwords() {/p' "$H/scripts/fac")"'; d=$(mktemp -d); printf "VERIFIED\n说明：上一轮是 NOT_VERIFIED，这轮修好了\n" > "$d/a"; vwords "$d/a"; rm -rf "$d"')"; [ "$vw" = VERIFIED ]; ok "verdict 说明句里提到别的结论词不算冲突，只认行首的（${vw}）" $?
accv $'VERIFIED\n再说一遍：VERIFIED'; w="$(cut -f6 _tmp/factory/a1/accept.tsv)"; ! has "$(cat "$T/o")" '结论冲突' && [ "$w" = VERIFIED ]; ok "同一轮写的都是同一个结论词（写了两遍）不算冲突，照收" $?
# 验收人把结论文件写成 verdict.txt、verdict.md：照样认。归档成证据目录里的 verdict（泵的 verdict_file_info 读的就是它），不另算一份证据；回执照开
# （负向核对：pick_verdict 的候选名单改回只有 verdict，记 INCONCLUSIVE，红；证据份数不排除 verdict.txt，份数成了 2，红）
accn() { prem; FAKE_VERDICT="$1" FAKE_VNAME="$2" bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; }
accn VERIFIED verdict.txt; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; en="$(cut -f7 _tmp/factory/a1/accept.tsv)"; evd="$(cut -f8 _tmp/factory/a1/accept.tsv)"
[ -s "$evd/verdict" ] && [ "$(sed -n 1p "$evd/verdict")" = VERIFIED ] && [ "$(sed -n 1p "$evd/verdict.txt")" = VERIFIED ]; q=$?
pvi="$(python3 - "$H" "$PWD" <<'PY'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
info = pump.verdict_file_info(pump.accept_record(sys.argv[2], "a1"))
tok = open(os.path.join(sys.argv[2], "_tmp", "factory", "a1", "round")).read().strip()
print(int(bool(info["exists"])), info["first"], int(info["round"] == tok), info["detail"] or "-")
PY
)"
[ "$pvi" = '1 VERIFIED 1 -' ]; r=$?; rcp a1; s=$?
[ "$p" = VERIFIED ] && [ "$en" = 1 ] && [ "$q" = 0 ] && [ "$r" = 0 ] && [ "$s" = 0 ]; ok "只有一份合格的 verdict.txt：记成它写的结论，归档成证据目录里的 verdict（泵读得到这一轮的令牌），不算证据份数，回执照开（${p}、${en} 份、泵=${pvi}）" $?
accn NOT_VERIFIED verdict.md; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; evd="$(cut -f8 _tmp/factory/a1/accept.tsv)"; [ "$p" = NOT_VERIFIED ] && [ -s "$evd/verdict" ] && [ "$(sed -n 1p "$evd/verdict")" = NOT_VERIFIED ]; q=$?
FAKE_NOTOK=1 accn VERIFIED verdict.txt; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; u=$?
FAKE_CHECK=2 accn VERIFIED verdict.md; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '体检退出码是 2，不是 0'; v=$?
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ] && [ "$t" = INCONCLUSIVE ] && [ "$u" = 0 ] && [ "$v" = 0 ]; ok "verdict.md 一样认；写成 verdict.txt、verdict.md 的，令牌不对、体检不是 0 照样不算 VERIFIED（${p}、${r}、${t}）" $?
# 多份冲突照样核：verdict.txt 写 VERIFIED、证据子目录的 verdict 写 NOT_VERIFIED（同一轮令牌），取最差的；名字正好叫 verdict、令牌却是旧轮的，输给带这一轮令牌的 verdict.txt（verdict 优先让位给令牌对得上）
FAKE_SUBV=NOT_VERIFIED accn VERIFIED verdict.txt; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; q=$?
cat > "$EN/engc" <<'E'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; mkdir -p "$1/_tmp/evidence"; cp "$2" "$3/got.md"
printf 'VERIFIED\n轮次：%s\n体检：0\n' "$tok" > "$1/_tmp/evidence/verdict.txt"; printf 'NOT_VERIFIED\n轮次：r0-旧的\n体检：0\n' > "$1/_tmp/evidence/verdict"
echo 截图 > "$1/_tmp/evidence/1.txt"; echo 0 > "$3/rc"
E
chmod +x "$EN/engc"; prem; bash "$F" accept a1 engc "$X" 60 > "$T/o" 2>&1; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; ! has "$(cat "$T/o")" '结论冲突'; s=$?; rm -f "$EN/engc"
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = VERIFIED ] && [ "$s" = 0 ]; ok "verdict.txt 和子目录的 verdict 同一轮写了两种结论：照样算冲突，取最差的（${p}）；名字叫 verdict 但带的是旧令牌的，输给带这一轮令牌的 verdict.txt（${r}）" $?
# 名字写成 result.txt：不认，记 INCONCLUSIVE，提示里点名这个文件、说清该叫什么；派验收的任务书头部写明文件名是 verdict、不带扩展名
# （负向核对：认名字像结论的文件当 verdict，记成 VERIFIED，红；提示不列像结论的文件，第一句红；头部那句拿掉，第三句红）
accn VERIFIED result.txt; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '像结论的文件没认出来' && has "$(cat "$T/o")" 'result.txt（第一行是 VERIFIED）' && has "$(cat "$T/o")" '结论文件名要叫 verdict（不带扩展名'; u=$?
grep -q '^结论文件名就是 verdict、不带扩展名（写成 verdict.txt、verdict.md 也认）' _tmp/factory/a1/out-enga/got.md; v=$?
[ "$p" = INCONCLUSIVE ] && [ "$u" = 0 ] && [ "$v" = 0 ]; ok "名字写成 result.txt：不认，记 INCONCLUSIVE，提示里点名它、说清该叫什么（${p}）；任务书头部写明文件名是 verdict、不带扩展名" $?
bash "$F" hold "$X" --done $'真机试登录 → 试过 → 做到\n真机再走一遍 → 试过 → 做到\n没走到的功能地图行：下单｜小程序入口 → 走过 → 做到' >/dev/null
bash "$F" hold "$X" 实机走一遍 >/dev/null; land; has "$(cat "$T/o")" 有条件没兑现; ok "答应过的条件没兑现不合" $?
bash "$F" hold "$X" --done '实机走一遍 → 走过了 → 做到' >/dev/null
# fac health 把挂着的几条条件接成一行，用全角分号隔开：tr 按字节切，三字节的全角分号只剩头一个字节，是乱码（负向核对：换回 tr '\n' '；'，这行对不上，红）
bash "$F" hold "$X" 实机下单 >/dev/null; bash "$F" hold "$X" 再看一眼退款 >/dev/null
[ "$(bash "$F" health 2>/dev/null | grep '^挂着的条件：factory-x：')" = "挂着的条件：factory-x：实机下单；再看一眼退款" ]; ok "fac health 挂着的几条条件接成一行，全角分号不乱码" $?
bash "$F" hold "$X" --done $'实机下单 → 做了 → 做到\n再看一眼退款 → 看了 → 做到' >/dev/null
# 条件按分支记：工作树、分支删了还能看、能挂、能退；旧记录（holds/<分支键>）认得到（负向核对：先删工作树和分支再操作，路径式写法会红）
mk hb hb; bash "$F" hold wt-hb 实机下单 >/dev/null; bash "$F" hold wt-hb 再看一眼退款 >/dev/null; bash "$F" hold wt-hb --release 装上新版看一眼 >/dev/null
git worktree remove --force _tmp/wt-hb; git branch -qD factory/hb
bash "$F" hold factory/hb > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" 实机下单 && has "$(cat "$T/o")" 装上新版看一眼; b=$?
bash "$F" hold factory/hb 补一条 >/dev/null; c=$?; grep -qx 补一条 _tmp/factory/holds/factory-hb; d=$?
bash "$F" hold factory/hb --done $'实机下单 → 做了 → 做到\n再看一眼退款 → 看了 → 做到\n补一条 → 做了 → 做到\n装上新版看一眼 → 看了 → 做到' >/dev/null; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ ! -e _tmp/factory/holds/factory-hb ] && [ ! -e _tmp/factory/holds/factory-hb.release ]; ok "条件按分支记：工作树和分支都删了，还能看、能挂、能逐条退" $?
rm -f _tmp/factory/holds/factory-old; echo 旧条件原话 > _tmp/factory/holds/factory-old
bash "$F" health > "$T/o" 2>&1; grep -q '^挂着的条件：factory-old：旧条件原话$' "$T/o"; a=$?
bash "$F" hold factory/old --done '旧条件原话 → 做了 → 做到' >/dev/null; b=$?; [ $a = 0 ] && [ $b = 0 ] && [ ! -e _tmp/factory/holds/factory-old ]; ok "旧记录（holds/分支键）读得到，自动认到分支上，能退" $?
# --done 逐条对照原话：漏一条、改一个字、没写做到/没做到、空格理由、没写去向都拒，记录不动（负向核对：每条坏输入都真跑，并 cmp 原记录）
mk hd hd; bash "$F" hold wt-hd 条件甲 >/dev/null; bash "$F" hold wt-hd 条件乙 >/dev/null; cp _tmp/factory/holds/factory-hd "$T/hd.bak"
badf=""
bash "$F" hold factory/hd --done '条件甲 → 做了 → 做到' > "$T/o" 2>&1 && badf+="漏一条也过 "; has "$(cat "$T/o")" 漏了 && has "$(cat "$T/o")" 条件乙 || badf+="漏了没说清 "
bash "$F" hold factory/hd --done $'条件甲 → 做了 → 做到\n条件已 → 做了 → 做到' > "$T/o" 2>&1 && badf+="改字也过 "; has "$(cat "$T/o")" 原话对不上 || badf+="改字没说清 "
bash "$F" hold factory/hd --done $'条件甲 → 做了 → 完成了\n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="没写做到也过 "; has "$(cat "$T/o")" 没写“做到” || badf+="没写做到没说清 "
bash "$F" hold factory/hd --done $'条件甲 →    → 做到\n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="空格理由也过 "; has "$(cat "$T/o")" 只写空格不算写了 || badf+="空格没说清 "
bash "$F" hold factory/hd --done '   ' > "$T/o" 2>&1 && badf+="全空格也过 "; has "$(cat "$T/o")" 只写空格不算写了 || badf+="全空格没说清 "
bash "$F" hold factory/hd --done $'条件甲 → 没做 → 没做到   \n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="没去向也过 "; has "$(cat "$T/o")" 去向 || badf+="去向没说清 "
for st in 没完全做到 未做到 部分做到 差不多; do
  bash "$F" hold factory/hd --done $'条件甲 → 做了 → '"$st"$'\n条件乙 → 做了 → 做到' > "$T/o" 2>&1 && badf+="$st 也过 "
  has "$(cat "$T/o")" '只认“做到”' || badf+="$st 没说清 "
done
cmp -s "$T/hd.bak" _tmp/factory/holds/factory-hd || badf+="坏输入改了记录 "
[ -z "$badf" ]; ok "--done 逐条核：漏一条、改一个字、没写做到/没做到、空格理由、没写去向、状态不是两种写法都拒且记录不动 $badf" $?
# 没做到写了去向（挂到发版前）才收，真转进发版前条件
bash "$F" hold factory/hd --done $'条件甲 → 没做 → 没做到（挂到发版前）\n条件乙 → 做了 → 做到' > "$T/o" 2>&1; a=$?
grep -qx 条件甲 _tmp/factory/holds/factory-hd.release; b=$?; [ $a = 0 ] && [ $b = 0 ] && [ ! -e _tmp/factory/holds/factory-hd ]; ok "没做到写了去向（挂到发版前）：收下并转进发版前条件" $?
bash "$F" hold factory/hd --done '条件甲 → 做了 → 做到' >/dev/null; [ ! -e _tmp/factory/holds/factory-hd.release ]; ok "转进发版前的那条也能用 --done 退掉" $?
# 原话里带 →：按最后两个 → 切，原话照得上（负向核对：按全部 → 切，原话就多了后半截，红）
mk hw hw; bash "$F" hold wt-hw '机器 A → 机器 B 通' >/dev/null
bash "$F" hold factory/hw --done '机器 A → 机器 B 通 → 试过 → 做到' > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ ! -e _tmp/factory/holds/factory-hw ]; ok "原话里带 → 的条件能兑现（按最后两个 → 切）" $?
# 原话里的制表符换成空格再存（负向核对：不换，存进去带制表符，红）
mk ht ht; bash "$F" hold wt-ht $'原话\t带制表符' >/dev/null
grep -qx '原话 带制表符' _tmp/factory/holds/factory-ht; a=$?
bash "$F" hold factory/ht --done '原话 带制表符 → 做了 → 做到' >/dev/null; b=$?
printf '老记录\t带制表符\n' > _tmp/factory/holds/factory-ht; bash "$F" hold factory/ht --done '老记录 带制表符 → 做了 → 做到' >/dev/null 2>&1; c=$?   # 老版本存下的带制表符，也退得掉
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ ! -e _tmp/factory/holds/factory-ht ]; ok "原话里的制表符换成空格再存，老版本存下的也能兑现" $?
# 并发 --done 同一份发版清单（不同分支各一行）：加锁排队写，6 条都兑现，不丢更新（负向核对：去掉锁，后写的盖掉先写的，红）
: > _tmp/factory/release-v9.tsv
for x in 甲 乙 丙 丁 戊 己; do printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "factory/c$x" 7 "并发条件$x" 欠着 >> _tmp/factory/release-v9.tsv; done
pids=""
for x in 甲 乙 丙 丁 戊 己; do bash "$F" hold "factory/c$x" --done "并发条件$x → 做了$x → 做到" > "$T/cc-$x" 2>&1 & pids="$pids $!"; done
allrc=0; for pid in $pids; do wait "$pid" || allrc=1; done
[ $allrc = 0 ] && [ "$(LC_ALL=C awk -F'\t' '$5=="已兑现"' _tmp/factory/release-v9.tsv | wc -l | tr -d ' ')" = 6 ] && [ "$(grep -l 已解除 "$T"/cc-* | wc -l | tr -d ' ')" = 6 ]; ok "并发 --done 同一份清单：加锁排队，6 条都兑现、都报已解除，不丢更新" $?
rm -f _tmp/factory/release-v9.tsv
# 同时挂同一条：加锁去重，只留一行（负向核对：去掉锁，grep 后 append 可能重复，红）
mk hz hz; pids=""
for i in 1 2 3 4 5 6 7 8; do bash "$F" hold wt-hz 同一条 > "$T/hzout$i" 2>&1 & pids="$pids $!"; done
allrc=0; for pid in $pids; do wait "$pid" || allrc=1; done
[ $allrc = 0 ] && [ "$(wc -l < _tmp/factory/holds/factory-hz | tr -d ' ')" = 1 ] && grep -qx 同一条 _tmp/factory/holds/factory-hz; a=$?
[ $allrc = 0 ] && [ $a = 0 ]; ok "并发挂同一条条件：加锁去重，只留一行" $?
# “没做到 挂到发版前”说“转去发版前”，日志照实记；已经是发版前条件时仍欠着，不报已解除、不记条件已兑现（负向核对：照旧说挂到发版前/已解除/条件已兑现，红）
mk hdef hdef; bash "$F" hold wt-hdef 没做到的甲 >/dev/null
bash "$F" hold factory/hdef --done '没做到的甲 → 试了 → 没做到 挂到发版前' > "$T/o" 2>&1; a=$?
grep -qx 没做到的甲 _tmp/factory/holds/factory-hdef.release; b=$?
has "$(cat "$T/o")" 转去发版前 && ! has "$(cat "$T/o")" 挂到发版前 && ! has "$(cat "$T/o")" 已解除 && grep -q $'\t条件转去发版前\t.*没做到的甲' _tmp/factory/bypass.tsv && ! grep -q $'\t条件已兑现\t.*没做到的甲' _tmp/factory/bypass.tsv; c=$?
bash "$F" hold factory/hdef --done '没做到的甲 → 又试了 → 没做到 挂到发版前' > "$T/o" 2>&1; d=$?
grep -qx 没做到的甲 _tmp/factory/holds/factory-hdef.release; e=$?
has "$(cat "$T/o")" 转去发版前 && ! has "$(cat "$T/o")" 已解除 && ! has "$(cat "$T/o")" 挂到发版前 && grep -q $'\t条件转去发版前\t.*又试了' _tmp/factory/bypass.tsv && ! grep -q $'\t条件已兑现\t.*又试了' _tmp/factory/bypass.tsv; f=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ]; ok "“没做到 挂到发版前”说“转去发版前”，日志照实写；已经是发版前条件时仍欠着、不报已解除" $?
rm -f _tmp/factory/holds/factory-hdef.release
for x in hd hw ht hz hdef; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; rm -f _tmp/factory/holds/factory-hz; true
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

# 攒一批合（fac land --batch）：每件照单件过闸，整批一次 CI，主线一件一个提交、顺序同参数；红了二分剔一件重跑一次
