echo "== 闸门（续·派工和项目配置）"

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
# 默认角色是作者，查工人以前先过目标闸，要有目标（.factory/goal.md）。以前这一片开头先跑 gates.sh，是它留下的；
# 现在只给这一条搭，用完就拿走，后面的用例照旧没有目标（负向核对：不搭，这条报的是“目标还没说清”）
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
bash "$F" run 没这家 j1 "$X" 60 > "$T/o" 2>&1; has "$(cat "$T/o")" 没有这家工人; ok "没接的工人说清怎么接" $?
rm -f .factory/goal.md; commit_factory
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
# 无 origin / 远端不可达且无本地缓存时跳过 remote 比对，不误报拉最新；停在别的分支仍按本地 BASE 查 branch
# （负向核对：恢复旧 elif 分支，a、b 红；branch 不再看本地 BASE，c 红；第 306 行早退漏查 refs/heads/$BASE，d 红）
sync_setup; git remote remove origin; git update-ref -d refs/remotes/origin/main
bash "$F" health > "$T/o" 2>&1; a=$?; ! grep -q '主检出的 .factory' "$T/o" && ! grep -q '拉最新' "$T/o"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "无 origin 的纯本地仓库：.factory 已提交在 main 上，health 退 0 不误报 remote $a$b" $?
sync_setup; git update-ref -d refs/remotes/origin/main; git remote set-url origin "$T/no-such-remote"
! git rev-parse -q --verify refs/remotes/origin/main >/dev/null 2>&1; p=$?
bash "$F" health > "$T/o" 2>&1; a=$?; ! grep -q '主检出的 .factory' "$T/o" && ! grep -q '拉最新' "$T/o"; b=$?
[ $p = 0 ] && [ $a = 0 ] && [ $b = 0 ]; ok "远端 URL 不可达且从未 fetch（无 origin/main 缓存）：health 退 0 不报 remote $p$a$b" $?
sync_setup; git remote remove origin; git update-ref -d refs/remotes/origin/main; git checkout -q -b side; echo '# side' >> .factory/config; git add .factory/config; git commit -qm side配置不同
bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '切回 main' "$T/o" && ! grep -q '拉最新' "$T/o"; b=$?
[ $a -ne 0 ] && [ $b = 0 ]; ok "无 origin 时停在 side 且 .factory 改了：health 非 0 报切回 main，不报拉最新" $?
sync_setup; git remote remove origin; git update-ref -d refs/remotes/origin/main; git checkout -q -b side; git rm -rq .factory; git commit -qm side删掉factory
bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '切回 main' "$T/o" && ! grep -q '拉最新' "$T/o"; b=$?
bash "$F" sync > "$T/o2" 2>&1; d=$?; [ $d = 0 ] && has "$(cat "$T/o2")" '切回 main'; d=$?
[ $a -ne 0 ] && [ $b = 0 ] && [ $d = 0 ]; ok "无 origin 时 main 有 .factory、side 删掉 .factory 并提交：health 非 0 报切回 main，fac sync 有输出" $?
sync_setup; git remote remove origin; git update-ref -d refs/remotes/origin/main; echo '# 未提交' >> .factory/config
bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '没进主线提交' "$T/o" && ! grep -q '拉最新' "$T/o"; b=$?
[ $a -ne 0 ] && [ $b = 0 ]; ok "无 origin 时有未提交 .factory 修改：health 仍非 0 报没进主线提交" $?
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
