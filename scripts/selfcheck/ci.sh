
# 等 CI：一趟结论是失败、可不成功的作业都一步没跑就被取消的（排队超时）是“没跑完”，不算红：自动重跑接着等，每次说一行；重跑几次还这样，报“没跑完”、不报“没过”，退出码和红分开。
# 真红（有作业跑了步骤才失败）照旧不合、打失败处；主线最近一趟没跑完的跳过去看上一趟；工作流对 pull_request 有触发时 land 只等合并请求那一趟，不另触发
echo "== 等 CI：没跑完不算红"
cok() { [ "$2" = 0 ] || { tail -12 "$T/o" 2>/dev/null | sed 's/^/      |/' | head -12; }; ok "$@"; }
cok2() { [ "$2" = 0 ] || { tail -8 "$T/o" "$T/o2" 2>/dev/null | sed 's/^/      |/'; }; ok "$@"; }   # 两个输出都看一眼
# 替身 gh：每条分支的 CI 怎么走在 $CI_Q/<分支，/ 换成 -> 里，一次查询走一行：in_progress 还在跑、fail0 一步没跑就被取消（整趟结论 failure）、red 跑了步骤才失败、ok 全绿；
# 走完停在最后一行。运行号就是分支名，gh run view 按它当前走到哪一行答；主线最近几趟由 $CI_MAINLIST 给（运行号 结论 提交号）。每次调用记进 $CI_LOG
# 可选的 CI_JOBS_JSON 给 run view --json jobs 返回多作业表；CI_BATCH_SEQ 给整批分支（batch/*，不含 -k 前缀分支）共用一份剧本文件；不设时照旧
mkdir -p "$T/cbin" "$T/ciq"; : > "$T/ciprs"; printf '#!/usr/bin/env bash\nexit 0\n' > "$T/cbin/sleep"   # 等 CI 不真等
cat > "$T/cbin/gh" <<'GHEND'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'; args="$*"; echo "$args" >> "$CI_LOG"; br=""; sha=""; ti=""; id=""; pr=""; wf=""
while [ $# -gt 0 ]; do case "$1" in -b|--branch|--head|--ref) br="$2";; -w|--workflow) wf="$2";; --match-head-commit) sha="$2";; --title) ti="$2";; --body-file) cp "$2" "$CI_BODY";; view|rerun) id="$2";; merge) pr="$3";; esac; shift; done
st() { [ -f "$CI_Q/$1.state" ] && cat "$CI_Q/$1.state" || echo "${CI_DEFAULT:-ok}"; }   # 这趟运行现在走到剧本的哪一行
con() { case "$1" in fail0|red) echo failure;; *) echo success;; esac; }
case "$args" in
  "api repos/{owner}/{repo}") echo "$R";;
  "run list -b main"*) echo "$CI_MAINLIST";;
  "run list -b "*) [ -n "${CI_RUNS:-}" ] && python3 -c 'import json,sys; print(sum(1 for r in json.load(open(sys.argv[1])) if r.get("headSha")==sys.argv[2] and r.get("conclusion")=="success"))' "$CI_RUNS" "${CI_SHA:-}" || echo 0;;   # 这个提交全绿过没有：$CI_RUNS 给了原始清单（运行号、状态、结论、提交号）就照 jq 那句数，结论是 success 的才算；没给就当没有
  "run list --branch $br"*) id="${br//\//-}"
    if [ -n "${CI_WF_REQUIRE:-}" ] && [ "$wf" != "$CI_WF_REQUIRE" ]; then
      echo "$id completed failure"
    else
      q="$CI_Q/$id"; case "$br" in (batch/*-k*) ;; (batch/*) [ -z "${CI_BATCH_SEQ:-}" ] || q="$CI_BATCH_SEQ";; esac
      n=1; [ -f "$CI_Q/$id.pos" ] && n=$(( $(cat "$CI_Q/$id.pos") + 1 ))
      if [ -s "$q" ]; then l="$(sed -n "${n}p" "$q")"; [ -n "$l" ] || { n=$((n-1)); l="$(sed -n "${n}p" "$q")"; }; echo "$n" > "$CI_Q/$id.pos"; else l="${CI_DEFAULT:-ok}"; fi
      echo "$l" > "$CI_Q/$id.state"; case "$l" in in_progress) echo "$id in_progress ";; cancelled) ;; *) echo "$id completed $(con "$l")";; esac
    fi;;
  "run view $id --json jobs,conclusion"*) case "$(st "$id")" in fail0) echo "notrun check (macos-latest)";; *) con "$(st "$id")";; esac;;
  "run view $id --json jobs") [ -z "${CI_JOBS_JSON:-}" ] || printf '%s\n' "$CI_JOBS_JSON";;   # 未设时像原来一样没有输出，既有的非矩阵替身照旧
  "run view $id --log-failed") [ "$(st "$id")" = red ] && echo '##[error]断言坏了：assert 1 == 2';;
  "run rerun "*) [ -z "${CI_RERUN_FAIL:-}" ] || { echo "rerun 发不出去" >&2; exit 1; };;
  "workflow run"*) ;;
  "pr list --head $br"*) { [ -n "${GH_PR_EXISTS:-}" ] || grep -qxF "$br" "$CI_PRS"; } && echo "${GH_PR_EXISTS:-https://github.com/x/y/pull/7}";;
  "pr create"*" --head $br "*) echo "$br" >> "$CI_PRS"; echo "$ti" > "$CI_TITLE"; echo "https://github.com/x/y/pull/7";;
  "pr merge"*) git -C "$CI_GIT" update-ref refs/heads/main "$sha"; echo merged;;
  "pr view"*) echo MERGED;;
esac; exit 0
GHEND
chmod +x "$T/cbin/"*
CIR() { echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; ( export PATH="$T/cbin:$PATH" FAC_FORGE=github CI_Q="$T/ciq" CI_LOG="$T/cilog" CI_PRS="$T/ciprs" CI_GIT="$T/o.git" CI_BODY="$T/cibody" CI_TITLE="$T/cititle" CI_MAINLIST="${CI_MAINLIST:-901 success abc1234}" CI_RUNS="${CI_RUNS:-}" CI_SHA="${CI_SHA:-}" CI_JOBS_JSON="${CI_JOBS_JSON:-}" CI_BATCH_SEQ="${CI_BATCH_SEQ:-}"; : > "$CI_LOG"; : > "$CI_PRS"; "$@" > "$T/o" 2>&1 ); }   # GitHub 上跑一趟，输出在 $T/o，gh 的调用在 $T/cilog
cq() { printf '%s' "$2" > "$T/ciq/factory-$1"; rm -f "$T/ciq/factory-$1.pos" "$T/ciq/factory-$1.state"; }   # 给分支 factory/<名> 换剧本，从头走
first() { grep '^pr create\|^run list --branch\|^workflow run' "$T/cilog" | head -1 | cut -d' ' -f1-2; }   # 推上去以后头一件做的是什么：开合并请求、等，还是另触发
# 1. 一趟 0 步取消：自动重跑一次，过了照常合（主线最近一趟也没跑完、上一趟绿：land 前查主线不算红）
mkb r1; n0=$(cnt); cq r1 $'fail0\nok\n'; printf 'fail0\n' > "$T/ciq/902.state"; printf 'ok\n' > "$T/ciq/901.state"
CI_MAINLIST=$'902 failure def5678\n901 success abc1234' CIR bash "$F" land wt-r1 标题-r1 "$T/body"; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && has "$(cat "$T/o")" 'check (macos-latest) 一步没跑就被取消（排队超时），算没跑，已重跑第 1 次' && ! has "$(cat "$T/o")" '第 2 次' && [ "$(grep -c '^run rerun factory-r1 --failed$' "$T/cilog")" = 1 ] && has "$(cat "$T/o")" 'PR #7 MERGED' && ! has "$(cat "$T/o")" '主线 CI 是红的' && [ ! -d _tmp/wt-r1 ]
cok "一趟 0 步就被取消：算没跑，自动重跑一次，过了照常合；主线最近一趟没跑完、上一趟绿，land 前查主线不算红" $?
# 2. 连续 3 次 0 步取消：重跑 2 次（缺省）还这样，报“没跑完（排队被取消 3 次）”、不报“没过”，不合，工作树留着
mkb r2; n0=$(cnt); cq r2 $'fail0\nfail0\nfail0\n'; CIR bash "$F" land wt-r2 标题-r2 "$T/body"; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '没跑完（排队被取消 3 次），不是没过' && has "$(cat "$T/o")" '已重跑第 2 次' && ! has "$(cat "$T/o")" '第 3 次' && ! has "$(cat "$T/o")" 'CI 没过' && [ "$(grep -c '^run rerun ' "$T/cilog")" = 2 ] && ! grep -q '^pr ' "$T/cilog" && [ "$(cnt)" = "$n0" ] && [ -d _tmp/wt-r2 ]
cok "连续 3 次 0 步就被取消：重跑 2 次还这样，报“没跑完（排队被取消 3 次），不是没过”，不报没过，不合、不开合并请求" $?
# fac ci 的退出码：没跑完 4，和红（1，打出失败处）、没等到（3）分开；FAC_CI_RERUN=0 一次也不重跑，照实报
cq r2 $'fail0\nfail0\nfail0\n'; CIR bash "$F" ci wt-r2; a=$?; has "$(cat "$T/o")" '没跑完（排队被取消 3 次）'; b=$?
cq r2 $'red\n'; CIR bash "$F" ci wt-r2; c=$?; has "$(cat "$T/o")" '断言坏了'; d=$?
cq r2 $'in_progress\n'; FAC_CI_MIN=1 CIR bash "$F" ci wt-r2; e=$?; has "$(cat "$T/o")" 'in_progress'; f=$?
cq r2 $'fail0\n'; FAC_CI_RERUN=0 CIR bash "$F" ci wt-r2; g=$?; has "$(cat "$T/o")" '排队被取消 1 次' && ! has "$(cat "$T/o")" '已重跑'; h=$?
[ $a = 4 ] && [ $b = 0 ] && [ $c = 1 ] && [ $d = 0 ] && [ $e = 3 ] && [ $f = 0 ] && [ $g = 4 ] && [ $h = 0 ]; cok "fac ci 的退出码：没跑完 4，红 1（打出失败处），没等到 3；FAC_CI_RERUN=0 一次也不重跑（${a}${b}${c}${d}${e}${f}${g}${h}）" $?
# 3. 真红：有作业跑了步骤才失败，不算没跑完，不重跑、照旧不合，打失败处
mkb r3; n0=$(cnt); cq r3 $'red\n'; CIR bash "$F" land wt-r3 标题-r3 "$T/body"; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" 'CI 没过，不合并' && has "$(cat "$T/o")" '断言坏了' && ! has "$(cat "$T/o")" '没跑完' && ! grep -q '^run rerun' "$T/cilog" && ! grep -q '^pr ' "$T/cilog" && [ "$(cnt)" = "$n0" ] && [ -d _tmp/wt-r3 ]
cok "真红（作业跑了步骤才失败）：不重跑、照旧不合，打出失败处" $?
# 4. 主线：最近一趟没跑完的跳过去看上一趟，上一趟绿就算绿；最近一趟真红照报；有结论的一趟都没有就报查不到
printf 'fail0\n' > "$T/ciq/902.state"; printf 'ok\n' > "$T/ciq/901.state"; CI_MAINLIST=$'902 failure def5678\n901 success abc1234' CIR bash "$F" health
has "$(cat "$T/o")" '主线 CI：绿（success abc1234）' && ! has "$(cat "$T/o")" '【要处理】主线 CI' && ! grep -q '^run view 901 ' "$T/cilog"; b=$?
printf 'red\n' > "$T/ciq/902.state"; CI_MAINLIST=$'902 failure def5678\n901 success abc1234' CIR bash "$F" health; has "$(cat "$T/o")" '【要处理】主线 CI：failure def5678'; d=$?
printf 'fail0\n' > "$T/ciq/903.state"; printf 'fail0\n' > "$T/ciq/902.state"; CI_MAINLIST=$'903 failure aaa1111\n902 failure bbb2222' CIR bash "$F" health; has "$(cat "$T/o")" '主线 CI：查不到' && ! has "$(cat "$T/o")" '【要处理】主线 CI'; f=$?
[ $b = 0 ] && [ $d = 0 ] && [ $f = 0 ]; cok "主线最近一趟没跑完、上一趟绿：主线算绿；最近一趟真红照报要处理；有结论的一趟都没有就报查不到（${b}${d}${f}）" $?
# 5. 工作流对 pull_request 有触发：land 先推、开合并请求，只等它那一趟，不另触发（单件、批次都是）；没有 pull_request 触发的、单独跑的 fac ci（不开合并请求）照旧触发
git worktree add -q --detach "$T/fwt" origin/main; mkdir -p "$T/fwt/.github/workflows"
printf 'name: ci\non:\n  push:\n    branches: [main]\n  pull_request:\n  workflow_dispatch:\njobs: {}\n' > "$T/fwt/.github/workflows/ci.yml"
printf 'name: ci2\non:\n  push:\n    branches: [main]\n  workflow_dispatch:\njobs: {}\n' > "$T/fwt/.github/workflows/ci2.yml"
git -C "$T/fwt" add -A; git -C "$T/fwt" commit -qm 加工作流; git -C "$T/fwt" push -q origin HEAD:main; git worktree remove --force "$T/fwt"; git fetch -q
mkb r4; n0=$(cnt); cq r4 $'ok\n'; FAC_CI_WORKFLOW=ci.yml CIR bash "$F" land wt-r4 标题-r4 "$T/body"; a=$?; f1="$(first)"
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$f1" = 'pr create' ] && ! grep -q '^workflow run' "$T/cilog" && [ "$(grep -c '^run list --branch ' "$T/cilog")" = 1 ] && [ "$(head -1 "$T/cibody")" = 正文 ] && [ "$(cat "$T/ciprs")" = factory/r4 ] && has "$(cat "$T/o")" 'PR #7 MERGED'
cok "工作流有 pull_request 触发：land 先推、开合并请求，只等它那一趟（按提交号找），不调 gh workflow run" $?
mkb r6; mkb r7; n0=$(cnt); FAC_CI_WORKFLOW=ci.yml CIR bash "$F" land --batch wt-r6 wt-r7; a=$?; f1="$(first)"
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && [ "$f1" = 'pr create' ] && ! grep -q '^workflow run' "$T/cilog" && [ "$(grep -c '^pr create ' "$T/cilog")" = 1 ] && [ "$(grep -c '^run list --branch ' "$T/cilog")" = 1 ] && has "$(cat "$T/o")" 'CI 跑了 1 次' && grep -q '^pr edit 7 --title 合 2 件：标题-r6、标题-r7' "$T/cilog" && [ "$(subs 2)" = "$(printf '标题-r6\n标题-r7')" ]
cok "批次同单件：整批那一趟先开合并请求再等，不另触发；合并请求还是 1 个、CI 1 次，标题正文换成这一批的" $?
mkb r5; n0=$(cnt); cq r5 $'ok\n'; FAC_CI_WORKFLOW=ci2.yml CIR bash "$F" land wt-r5 标题-r5 "$T/body"; a=$?; f1="$(first)"
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$f1" = 'workflow run' ] && grep -qxF 'workflow run ci2.yml --ref factory/r5' "$T/cilog"
cok "工作流没有 pull_request 触发：land 照旧手动触发（cifire），等那一趟" $?
mk c1 ci1; FAC_CI_WORKFLOW=ci.yml CIR bash "$F" ci wt-c1; a=$?; grep -qxF 'workflow run ci.yml --ref factory/c1' "$T/cilog" && ! grep -q '^pr ' "$T/cilog"; b=$?
[ $a = 0 ] && [ $b = 0 ]; cok "单独跑 fac ci 不开合并请求：工作流有 pull_request 触发也照旧手动触发，不然没东西可等" $?
# 5b. Issue #103：ciwait 的 gh run list 在 --branch 之后按 FAC_CI_WORKFLOW 带 -w，过滤掉同提交别的 workflow 失败；没设时不带
mkb r11; cq r11 $'ok\n'; CI_WF_REQUIRE=ci.yml FAC_CI_WORKFLOW=ci.yml CIR bash "$F" ci wt-r11; a=$?
wl="$(grep '^run list --branch factory/r11 ' "$T/cilog" | head -1)"
m1=1; case "$wl" in *"--branch factory/r11 -w ci.yml "*) m1=0;; esac
mkb r12; cq r12 $'ok\n'; CI_WF_REQUIRE=ci.yml CIR bash "$F" ci wt-r12; c=$?
wl2="$(grep '^run list --branch factory/r12 ' "$T/cilog" | head -1)"
m2=0; case "$wl2" in *" -w "*) m2=1;; esac
[ "$a" = 0 ] && [ "$c" != 0 ] && [ "$m1" = 0 ] && [ "$m2" = 0 ] && [ -n "$wl2" ]; b=$?
cok "Issue #103 ciwait 按 FAC_CI_WORKFLOW 过滤 workflow：设了时调用日志在 --branch 之后带 -w 并取到本 workflow 成功（同提交别的 workflow 失败被过滤），未设时不带 -w（负向：位置放错或漏 -w 就红）" $b
# 6. 批次整批没跑完：不是哪一件引起的，不查元凶、不剔件，一件不合、工作树留着，说的是没跑完不是没过
mkb r8; mkb r9; n0=$(cnt); CI_DEFAULT=fail0 CIR bash "$F" land --batch wt-r8 wt-r9; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '整批 CI 没跑完（排队被取消），不是没过' && ! has "$(cat "$T/o")" 'CI 红' && ! has "$(cat "$T/o")" '剔出' && ! grep -q -- '--branch batch/.*-k[0-9]' "$T/cilog" && [ "$(grep -c '^run rerun ' "$T/cilog")" = 2 ] && ! grep -q '^pr ' "$T/cilog" && [ "$(cnt)" = "$n0" ] && [ -d _tmp/wt-r8 ] && [ -d _tmp/wt-r9 ]
cok "批次整趟没跑完：重跑 2 次还这样，停下报“没跑完”，不查元凶、不剔件，一件不合" $?
# 6b. 合批 CI 少量分片失败先自动重跑失败分片 1 次再二分（0.12.0-beta.9 E3）：
# 只认 GitHub、整批首次真红（brc=1）且失败分片数 1～FAC_BATCH_FLAKE_MAX（缺省 2）、总分片数 ≥3；
# 重跑绿直接合并（0 条 -k 分支）；重跑仍红只重跑 1 次后照旧二分；3/7 失败或 FAC_BATCH_FLAKE_RERUN=0 不重跑直接二分
bqueue() { printf '%s\n' "$1" > "$T/cibatch.q"; rm -f "$T/ciq"/batch-*.pos "$T/ciq"/batch-*.state; }   # 整批分支带时间戳：用共用剧本文件给整批这一趟（前缀分支仍走 CI_DEFAULT）
shardsj() { python3 -c 'import json,sys
P=["selfcheck (ubuntu-latest, 1/3)","selfcheck (ubuntu-latest, 2/3)","selfcheck (ubuntu-latest, 3/3)","selfcheck (macos-latest, 1/4)","selfcheck (macos-latest, 2/4)","selfcheck (macos-latest, 3/4)","selfcheck (macos-latest, 4/4)"]
nf=int(sys.argv[1]); jobs=[{"name":n,"conclusion":"failure" if i<nf else "success"} for i,n in enumerate(P)]
jobs += [{"name":"skip-me","conclusion":"skipped"},{"name":"cancel-me","conclusion":"cancelled"},{"name":"ci-ok","conclusion":"success"}]
print(json.dumps({"jobs":jobs}))' "$1"; }
mkb sr1; mkb sr2; n0=$(cnt); bqueue $'red\nok\n'
CI_JOBS_JSON="$(shardsj 1)" CI_BATCH_SEQ="$T/cibatch.q" CIR bash "$F" land --batch wt-sr1 wt-sr2; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && has "$(cat "$T/o")" '整批 CI 仅 1/7 个分片失败' && has "$(cat "$T/o")" '先重跑失败分片 1 次排抖，仍红再二分' && has "$(cat "$T/o")" '整批 CI 重跑失败分片通过，跳过二分直接合并' && [ "$(grep -c '^run rerun batch-.* --failed$' "$T/cilog")" = 1 ] && ! grep -q -- '--branch batch/.*-k[0-9]' "$T/cilog" && [ "$(grep -c '^run list --branch ' "$T/cilog")" = 2 ] && has "$(cat "$T/o")" 'PR #7 MERGED' && [ ! -d _tmp/wt-sr1 ] && [ ! -d _tmp/wt-sr2 ]
cok "合批 CI 7 分片里 1 份失败：先 gh run rerun <id> --failed 1 次排抖，重跑绿后直接合并，0 条 -k 二分分支，PR #7 MERGED" $?
mkb sr3; mkb sr4; n0=$(cnt); bqueue $'red\nred\nok\n'
CI_DEFAULT=red CI_JOBS_JSON="$(shardsj 1)" CI_BATCH_SEQ="$T/cibatch.q" CIR bash "$F" land --batch wt-sr3 wt-sr4; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && has "$(cat "$T/o")" '整批 CI 仅 1/7 个分片失败' && [ "$(grep -c '^run rerun ' "$T/cilog")" = 1 ] && ! has "$(cat "$T/o")" '整批 CI 重跑失败分片通过' && has "$(cat "$T/o")" '整批 CI 红，查是哪件' && grep -q -- '--branch batch/.*-k1' "$T/cilog" && has "$(cat "$T/o")" '剔出 sr3：整批 CI 红是它引起的' && has "$(cat "$T/o")" 'PR #7 MERGED' && [ -d _tmp/wt-sr3 ] && [ ! -d _tmp/wt-sr4 ]
cok "合批 CI 7 分片里 1 份失败、重跑后仍失败：只重跑 1 次不死循环，随后照常进入二分剔掉元凶 sr3，剩下 sr4 合并" $?
mkb sr5; mkb sr6; n0=$(cnt); bqueue $'red\nok\n'
FAC_BATCH_FLAKE_MAX=2 CI_DEFAULT=red CI_JOBS_JSON="$(shardsj 3)" CI_BATCH_SEQ="$T/cibatch.q" CIR bash "$F" land --batch wt-sr5 wt-sr6; a=$?
[ $a = 0 ] && ! grep -q '^run rerun ' "$T/cilog" && ! has "$(cat "$T/o")" '先重跑失败分片' && has "$(cat "$T/o")" '整批 CI 红，查是哪件' && grep -q -- '--branch batch/.*-k1' "$T/cilog" && has "$(cat "$T/o")" '剔出 sr5：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+1)) ] && has "$(cat "$T/o")" 'PR #7 MERGED'
cok "合批 CI 7 分片里 3 份失败（超 FAC_BATCH_FLAKE_MAX=2）：不重跑 --failed，直接进入二分剔掉 sr5" $?
mkb sr7; mkb sr8; n0=$(cnt); bqueue $'red\nok\n'
FAC_BATCH_FLAKE_RERUN=0 CI_DEFAULT=red CI_JOBS_JSON="$(shardsj 1)" CI_BATCH_SEQ="$T/cibatch.q" CIR bash "$F" land --batch wt-sr7 wt-sr8; a=$?
[ $a = 0 ] && ! grep -q '^run rerun ' "$T/cilog" && ! has "$(cat "$T/o")" '先重跑失败分片' && has "$(cat "$T/o")" '整批 CI 红，查是哪件' && grep -q -- '--branch batch/.*-k1' "$T/cilog" && has "$(cat "$T/o")" '剔出 sr7：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+1)) ] && has "$(cat "$T/o")" 'PR #7 MERGED'
cok "FAC_BATCH_FLAKE_RERUN=0 时即便 7 分片里 1 份失败也不重跑 --failed，直接进入二分剔掉 sr7" $?
mkb sr9; mkb sr10; n0=$(cnt); bqueue $'red\nok\n'
FAC_BATCH_FLAKE_MAX=2 CI_JOBS_JSON="$(shardsj 2)" CI_BATCH_SEQ="$T/cibatch.q" CIR bash "$F" land --batch wt-sr9 wt-sr10; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && has "$(cat "$T/o")" '整批 CI 仅 2/7 个分片失败' && has "$(cat "$T/o")" '先重跑失败分片 1 次排抖，仍红再二分' && has "$(cat "$T/o")" '整批 CI 重跑失败分片通过，跳过二分直接合并' && [ "$(grep -c '^run rerun batch-.* --failed$' "$T/cilog")" = 1 ] && ! grep -q -- '--branch batch/.*-k[0-9]' "$T/cilog" && [ "$(grep -c '^run list --branch ' "$T/cilog")" = 2 ] && has "$(cat "$T/o")" 'PR #7 MERGED' && [ ! -d _tmp/wt-sr9 ] && [ ! -d _tmp/wt-sr10 ]
cok "合批 CI 7 分片里恰 2 份失败（FAC_BATCH_FLAKE_MAX=2 边界上界）：恰触发 1 次 --failed 重跑并合并成功，0 条 -k 二分分支" $?
# 7. 汇总作业 ci-ok（scripts/ci-ok.py；.github/workflows/check.yml 最后一个作业，名字固定）：自检拆成 Ubuntu 3 份、macOS 4 份，一份一台机器，一份没过不掐别份。
# 每一份都要有、都要 success：哪一份没过、被取消、跳过、超时、还在跑，或者这一趟里没有，汇总都红（假作业表在本地验，不真跑 GitHub）；作业表读不懂也红
mkjobs() { python3 - "$@" <<'PYJ'
import json, sys
P = [("ubuntu-latest","1/3"),("ubuntu-latest","2/3"),("ubuntu-latest","3/3"),("macos-latest","1/4"),("macos-latest","2/4"),("macos-latest","3/4"),("macos-latest","4/4")]
over = dict(a.split("=", 1) for a in sys.argv[1:]); jobs = []
for o, p in P:
    st = over.get("%s %s" % (o, p))
    if st == "missing": continue
    jobs.append({"name": "selfcheck (%s, %s)" % (o, p), "status": "in_progress" if st == "running" else "completed", "conclusion": None if st == "running" else (st or "success")})
jobs.append({"name": "ci-ok", "status": "in_progress", "conclusion": None}); print(json.dumps({"jobs": jobs}))
PYJ
}
ckj() { ckjout="$(python3 "$H/scripts/ci-ok.py" jobs <<<"$(mkjobs "$@")" 2>&1)"; ckjrc=$?; }
ckj; r0=$ckjrc; o0="$ckjout"; ckj "ubuntu-latest 2/3=failure"; r1=$ckjrc; o1="$ckjout"; ckj "macos-latest 3/4=cancelled"; r2=$ckjrc; o2="$ckjout"
ckj "macos-latest 1/4=skipped"; r3=$ckjrc; o3="$ckjout"; ckj "ubuntu-latest 1/3=running"; r4=$ckjrc; o4="$ckjout"; ckj "macos-latest 4/4=missing"; r5=$ckjrc; o5="$ckjout"; ckj "ubuntu-latest 3/3=timed_out"; r6=$ckjrc; o6="$ckjout"
[ "$r0" = 0 ] && has "$o0" '7 份自检全过' && [ "$r1" = 1 ] && has "$o1" 'ubuntu-latest 2/3：没过' && [ "$r2" = 1 ] && has "$o2" 'macos-latest 3/4：被取消' && [ "$r3" = 1 ] && has "$o3" '跳过' && [ "$r4" = 1 ] && has "$o4" '还在跑' && [ "$r5" = 1 ] && has "$o5" '这一趟里没有' && [ "$r6" = 1 ] && has "$o6" '超时'
rs="$(printf '%s' "$o1|$o2|$o4|$o5" | tr '\n' ' ')"; cok "汇总作业 ci-ok：七份都过才绿；一份没过、被取消、跳过、超时、还在跑、这一趟里没有，都红（${r0}${r1}${r2}${r3}${r4}${r5}${r6}）$rs" $?
printf '不是作业表' | python3 "$H/scripts/ci-ok.py" jobs >/dev/null 2>&1; [ $? != 0 ]; cok "作业表读不懂：汇总红，不蒙成绿" $?
printf 'jobs: {}\n' > "$T/nowf.yml"; printf '{"jobs":[]}' | python3 "$H/scripts/ci-ok.py" jobs --workflow "$T/nowf.yml" 2>&1 | grep -q '矩阵里读不出'; cok "工作流里读不出有哪几份：汇总红" $?
w="$H/.github/workflows/check.yml"
grep -q 'fail-fast: false' "$w" && [ "$(grep -E '^  [A-Za-z0-9_-]+:$' "$w" | tail -1)" = '  ci-ok:' ] && grep -q '^    needs: \[selfcheck\]' "$w" && [ "$(grep -cE 'os: ubuntu-latest, part: [0-9]+/3\}' "$w")" = 3 ] && [ "$(grep -cE 'os: macos-latest, part: [0-9]+/4\}' "$w")" = 4 ] && grep -q 'run: ./fac selfcheck --part "${{ matrix.part }}"' "$w" && grep -q 'python3 scripts/ci-ok.py jobs' "$w" && grep -q '^  actions: read' "$w"
cok "check.yml：Ubuntu 3 份、macOS 4 份，一份没过不掐别份；汇总作业 ci-ok 排在最后、等每一份都成功才跑，再核一遍作业表" $?
pbad=""; for p in 1/3 2/3 3/3 1/4 2/4 3/4 4/4; do bash "$H/scripts/selfcheck.sh" --part "$p" --list >/dev/null 2>&1 || pbad="$pbad $p"; done; [ -z "$pbad" ]; cok "check.yml 写的每一份，fac selfcheck --part 都认得（份数没超出节的总数）$pbad" $?
# 8. 自检拆成几份以后，认 CI 绿的地方照旧认整趟的结论：一份还在跑，整趟就没有结论，不算绿。
# 发版（scripts/release 走 scripts/ci-ok.py verdict）：还在跑的不算绿；同一提交绿过一趟的照旧认；有一趟红的不认
v1="$(printf '[{"conclusion":""}]' | python3 "$H/scripts/ci-ok.py" verdict)"; v2="$(printf '[{"conclusion":"success"},{"conclusion":""}]' | python3 "$H/scripts/ci-ok.py" verdict)"; v3="$(printf '[{"conclusion":"failure"},{"conclusion":"success"}]' | python3 "$H/scripts/ci-ok.py" verdict)"
[ -z "$v1" ] && [ "$v2" = success ] && [ "$v3" = '有一趟红的' ] && grep -q 'python3 scripts/ci-ok.py verdict' "$H/scripts/release" && ! grep -q -- '--json conclusion -q' "$H/scripts/release"
cok "发版认 CI（scripts/release）：这个提交的一趟还在跑、还没有结论，不算绿（$v1|$v2|${v3}）" $?
# 合以前查“这个提交全绿过没有”（fac land 不重跑 CI 的前提）：这个提交的一趟还在跑，不算全绿，照旧去等它；等不到不合。绿过一趟的才不重跑
mkb r10; n0=$(cnt); sha10="$(git -C _tmp/wt-r10 rev-parse HEAD)"; cq r10 $'in_progress\n'
printf '[{"databaseId":777,"headSha":"%s","status":"in_progress","conclusion":""}]' "$sha10" > "$T/ciruns.json"
CI_RUNS="$T/ciruns.json" CI_SHA="$sha10" CIR bash "$F" land wt-r10 标题-r10 "$T/body"; a=$?
[ $a -ne 0 ] && ! has "$(cat "$T/o")" '已全绿' && has "$(cat "$T/o")" 'CI 没等到结果，不合并' && ! grep -q '^pr merge' "$T/cilog" && [ "$(cnt)" = "$n0" ] && [ -d _tmp/wt-r10 ]; b=$?
printf '[{"databaseId":777,"headSha":"%s","status":"completed","conclusion":"success"}]' "$sha10" > "$T/ciruns.json"
CI_RUNS="$T/ciruns.json" CI_SHA="$sha10" CIR bash "$F" land wt-r10 标题-r10 "$T/body"; c=$?
[ $c = 0 ] && has "$(cat "$T/o")" '已全绿，不重跑' && [ "$(cnt)" = $((n0+1)) ]; d=$?
[ $b = 0 ] && [ $d = 0 ]; cok "合以前查这个提交全绿过没有：一趟还在跑的不算全绿，照旧等它、等不到不合；绿过一趟的才不重跑" $?
for x in r2 r3 r8 r9 r10 c1 sr1 sr2 sr3 sr4 sr5 sr6 sr7 sr8 sr9 sr10; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; date +%s > _tmp/factory/last-sweep; true


mkdir -p _tmp/factory/garden-sweep-1; echo t > .factory/weeds.md; commit_factory; sleep 1.1; echo w > _tmp/factory/garden-sweep-1/weeds-new.md; touch_rel 2 _tmp/factory/garden-sweep-1/weeds-new.md
bash "$F" tidy > "$T/o"; has "$(cat "$T/o")" '可删 wt-acc-a1' || has "$(cat "$T/o")" '留 wt-acc-a1'; has "$(cat "$T/o")" '留 wt-y'; ok "tidy 不动没合的" $?
git worktree add -q -b done "$T/r/_tmp/wt-done" HEAD; git -C _tmp/wt-done commit -q --allow-empty -m 空; bash "$F" tidy >/dev/null; [ -d _tmp/wt-done ]; a=$?; bash "$F" tidy --yes >/dev/null; [ $a = 0 ] && [ ! -d _tmp/wt-done ] && [ -d _tmp/wt-y ]; ok "tidy 默认只列，--yes 只删合完的" $?
# 只有 .gitignore 忽略的东西（_tmp/ 下的垃圾）不算没提交：已合、干净的那个照样收、分支清掉；
# 有没提交的改动的照留——改过跟踪文件的、有没忽略的新文件的，两种都留
# （尸体：.gitignore 里只有 _tmp/，所以 wt-igdone 的 _tmp/junk.log 不进 status，wt-igunt 的 new.txt 进）
git worktree add -q -b igdone "$T/r/_tmp/wt-igdone" HEAD; git -C _tmp/wt-igdone commit -q --allow-empty -m 空
mkdir -p _tmp/wt-igdone/_tmp; echo junk > _tmp/wt-igdone/_tmp/junk.log
git worktree add -q -b igdirty "$T/r/_tmp/wt-igdirty" HEAD; echo 改 > _tmp/wt-igdirty/a
git worktree add -q -b igunt "$T/r/_tmp/wt-igunt" HEAD; echo 新 > _tmp/wt-igunt/new.txt
[ -z "$(git -C _tmp/wt-igdone status --porcelain)" ] && [ -n "$(git -C _tmp/wt-igdirty status --porcelain)" ] && [ -n "$(git -C _tmp/wt-igunt status --porcelain --untracked-files=all)" ]; a=$?
bash "$F" tidy --yes > "$T/o"; b=$?
[ $a = 0 ] && [ $b = 0 ] && [ ! -d _tmp/wt-igdone ] && ! git rev-parse -q --verify refs/heads/igdone >/dev/null && [ -d _tmp/wt-igdirty ] && [ -d _tmp/wt-igunt ] && has "$(cat "$T/o")" '已删 wt-igdone' && has "$(cat "$T/o")" '留 wt-igdirty：有没提交的东西' && has "$(cat "$T/o")" '留 wt-igunt：有没提交的东西'
ok "tidy：只有忽略文件（_tmp/junk.log）的已合工作树照样删、分支清掉；改过跟踪文件的、有没忽略新文件的都留" $?
# F2：仓库配置 status.showUntrackedFiles=no 会隐藏未跟踪文件；tidy 必须显式 --untracked-files=all 看见并保留工作树
git worktree add -q -b igcfg "$T/r/_tmp/wt-igcfg" HEAD; git -C _tmp/wt-igcfg commit -q --allow-empty -m 空; echo note > _tmp/wt-igcfg/local-notes.txt
git -C "$T/r" config status.showUntrackedFiles no
bash "$F" tidy --yes > "$T/o"; b=$?
git -C "$T/r" config --unset status.showUntrackedFiles
[ $b = 0 ] && [ -d _tmp/wt-igcfg ] && [ "$(cat _tmp/wt-igcfg/local-notes.txt)" = note ] && has "$(cat "$T/o")" '留 wt-igcfg：有没提交的东西'
ok "tidy：status.showUntrackedFiles=no 隐藏未跟踪文件时仍用 --untracked-files=all 看见并保留工作树与 local-notes.txt" $?
# F2：git status 非 0 且 stdout 为空（损坏索引）时 fail-closed 保留工作树与 local-notes.txt
git worktree add -q -b igbad "$T/r/_tmp/wt-igbad" HEAD; echo note > _tmp/wt-igbad/local-notes.txt
badidx="$(git -C _tmp/wt-igbad rev-parse --git-path index)"; case "$badidx" in /*) ;; *) badidx="_tmp/wt-igbad/$badidx";; esac
printf 'broken index' > "$badidx"
bash "$F" tidy --yes > "$T/o"; b=$?
[ $b = 0 ] && [ -d _tmp/wt-igbad ] && [ "$(cat _tmp/wt-igbad/local-notes.txt)" = note ] && has "$(cat "$T/o")" '留 wt-igbad：有没提交的东西'
ok "tidy：损坏索引导致 git status 非 0 且无输出时 fail-closed 保留工作树与 local-notes.txt" $?
# HEAD == origin/main 的空工作树刚从主线开的先留（报“刚从主线开的”），超了 FAC_TIDY_FRESH_S 才删、分支清掉
git branch -qD freshw 2>/dev/null; git worktree add -q -b freshw "$T/r/_tmp/wt-fresh" origin/main; touch_rel 0 _tmp/wt-fresh   # 刚开的：年龄钉死在 0，不看文件系统给的 mtime
bash "$F" tidy --yes > "$T/o"; a=$?; [ -d _tmp/wt-fresh ] && kept=1 || kept=0   # 第一趟的结果当场记下：第二趟会把它删掉
FAC_TIDY_FRESH_S=0 bash "$F" tidy --yes > "$T/o2"; b=$?
[ $a = 0 ] && [ $kept = 1 ] && has "$(cat "$T/o")" '留 wt-fresh：刚从主线开的' && [ $b = 0 ] && has "$(cat "$T/o2")" '已删 wt-fresh' && [ ! -d _tmp/wt-fresh ] && ! git rev-parse -q --verify refs/heads/freshw >/dev/null
cok2 "tidy：HEAD == origin/main 的空工作树 24h 内留（刚从主线开的），FAC_TIDY_FRESH_S=0 到期就删、分支清掉" $?   # 两趟的输出都看
bash "$F" swept >/dev/null 2>&1; [ $? -ne 0 ]; ok "台账没更新不给记巡园" $?
cp .factory/weeds.md "$T/weeds"; touch_rel 9 .factory/weeds.md; bash "$F" swept > "$T/o" 2>&1; has "$(cat "$T/o")" 'fac said'; ok "没看用户说过的话不给记巡园" $?
unset CLAUDE_CONFIG_DIR; L="$HOME/.claude/projects/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$L"; now="$(date -u +%FT%TZ)"
python3 - "$(pwd -P)" "$now" > "$L/a.jsonl" <<'E'
import json,sys
r,t=sys.argv[1:]
def p(**k): print(json.dumps(dict(timestamp=t,cwd=r,**k),ensure_ascii=False,separators=(",",":")))
p(type="user",uuid="1",origin={"kind":"human"},message={"content":"说过了别用表格"})
p(type="user",uuid="2",message={"content":"系统塞进来的 human"})
p(type="user",uuid="3",origin={"kind":"human"},message={"content":"旧话"},**{}) if 0 else print(json.dumps(dict(type="user",uuid="3",timestamp="2020-01-01T00:00:00Z",cwd=r,origin={"kind":"human"},message={"content":"很久以前的话"}),ensure_ascii=False))
p(type="assistant",message={"content":[{"type":"tool_use","input":{"file_path":"/x/skills/sk-used/SKILL.md"}}]})
p(type="assistant",message={"content":[{"type":"tool_use","input":{"command":"说说 sk-idle 是什么"}}]})
E
bash "$F" said > "$T/o"; has "$(cat "$T/o")" 别用表格 && ! has "$(cat "$T/o")" 系统塞 && ! has "$(cat "$T/o")" 很久以前; ok "said 只列用户最近亲口说的" $?
bash "$F" swept >/dev/null 2>&1; ok "看过之后能记巡园" $?; cp "$T/weeds" .factory/weeds.md; touch_rel -9 .factory/weeds.md; echo 0 > _tmp/factory/last-sweep
for s in used idle named; do mkdir -p "$HOME/.claude/skills/sk-$s"; printf -- '---\nname: sk-%s\ndescription: 干活用\n---\n' $s > "$HOME/.claude/skills/sk-$s/SKILL.md"; done
python3 -c 'import sys; p=sys.argv[1]; ls=open(p).readlines(); ls.insert(3,"disable-model-invocation: true\n"); open(p,"w").writelines(ls)' "$HOME/.claude/skills/sk-named/SKILL.md"; touch_rel -5184000 "$HOME"/.claude/skills/sk-*/SKILL.md
bash "$F" skills > "$T/o"; grep -q $'^用过\t.*sk-used' "$T/o" && grep -q $'^可删\t.*sk-idle' "$T/o" && grep -q $'^不占\t0\t.*sk-named' "$T/o"; ok "skills 分得清用过、没用过、不占地方" $?
bash "$F" health > "$T/o"; [ $? = 1 ] && has "$(cat "$T/o")" 巡园结果没读; ok "health 报没读的巡园" $?
# 等登记上、再稳一小段（2 秒）让启动输出安静下来，再跑 watch；替身工人睡 14 秒，留足慢机余量
wait_run_settled() {
  local i=0
  while [ ! -f _tmp/factory/running/j1-engb ] && [ "$i" -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
  sleep 2
}
FAKE_SLEEP=14 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 &
wait_run_settled
FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1; [ $? = 1 ] && has "$(cat "$T/o")" 没动静; ok "watch 抓到没动静的活" $?; wait
FAC_WATCH_POLL=1 bash "$F" watch 1 1 >/dev/null 2>&1; ok "没活时 watch 正常退出" $?
# 干完才写报告的工人：步数在涨就不算没动静
mkdir -p "$HOME/.config/factory/ext"; printf '#!/bin/sh\npython3 -c "import time; print(time.time_ns(), int(time.time()))"\n' > "$HOME/.config/factory/ext/pulse-engb"; chmod +x "$HOME/.config/factory/ext/pulse-engb"
FAKE_SLEEP=14 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 &
wait_run_settled
bash "$F" health | grep -q 'j1.*走了'; a=$?; FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1 && ! has "$(cat "$T/o")" 没动静; ok "步数在涨，watch 不误报" $(( $? + a )); wait; rm "$HOME/.config/factory/ext/pulse-engb"
# 卡住的工人：只有时间在变、步数不涨，要报出来
printf '#!/bin/sh\ndate +"5 %%s"\n' > "$HOME/.config/factory/ext/pulse-engb"; chmod +x "$HOME/.config/factory/ext/pulse-engb"
FAKE_SLEEP=14 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 &
wait_run_settled
FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1; [ $? = 1 ] && has "$(cat "$T/o")" 没动静; ok "只是重试、步数不涨，watch 报得出" $?; wait
# 只读的活被掐断：记下的要留得住
printf '#!/usr/bin/env bash\nn="$1/_tmp/notes/cutoff-engn/note.sh"; bash "$n" 第一条 >/dev/null; echo 0 > "$(dirname "$n")/limit"; bash "$n" 第二条 > "$3/said"; python3 -c "import os,sys,time; t=time.time()-330; os.utime(sys.argv[1],(t,t))" "${n%%/note.sh}/notes.md"; sleep 2; exit 124\n' > "$EN/engn"; chmod +x "$EN/engn"; printf '#!/bin/sh\necho 5 $(($(date +%%s)-330))\n' > "$HOME/.config/factory/ext/pulse-engn"; chmod +x "$HOME/.config/factory/ext/pulse-engn"
mkdir -p _tmp/factory/cutoff; cp _tmp/factory/j1/brief.md _tmp/factory/cutoff/; FAC_STEP_POLL=1 FAC_ENGINES=engn bash "$F" run engn cutoff "$X" 60 调研 > "$T/o" 2>&1; a=$?; b="$(cat "$T/o")"
[ $a = 124 ] && has "$b" 第一条 && has "$b" 第二条 && has "$b" "掐断前 5 分钟" && has "$b" 别续原会话 && [ -s _tmp/factory/cutoff/out-engn/steps ]; ok "超时也交得出已查到的，说清最后什么时候动手" $?
grep -q 到点了 _tmp/factory/cutoff/out-engn/said && grep -q 边查边记 _tmp/factory/cutoff/brief.run.md; ok "到七成就提醒工人收尾" $?; rm "$HOME"/.config/factory/ext/pulse-*
# 停本机 fac run：同一套收尾——脱组孙进程按本轮令牌清掉、WIP 和 handover 回本机、占用释放
# （负向核对：TERM 只退出不收尾，或不按令牌清孙进程，这条红）
# 用 here-doc 写：printf 的格式串里写 \" 时，macOS 的 bash 3.2 会把它转成 "，python 拿到 [sleep,90] 当场报错退出，这条就看运气
cat > "$EN/engs" <<'ENGS'
#!/usr/bin/env bash
cd "$1" || exit 2
echo wip-local > wip.txt
python3 -c "import os,time; os.setsid(); time.sleep(90)" >/dev/null 2>&1 &
python3 -c 'import subprocess,sys
try: subprocess.run(["sleep","90"],timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired: sys.exit(124)' "$4"
ENGS
chmod +x "$EN/engs"
git worktree add -q _tmp/wt-stop -b stopw 2>/dev/null || git worktree add -q _tmp/wt-stop
mkdir -p _tmp/factory/lstop; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/lstop/brief.md
FAC_LOCAL_RUN=on FAC_ENGINES=engs bash "$F" run engs lstop _tmp/wt-stop 60 审查 > "$T/o" 2>&1 & lp=$!
i=0; while [ ! -s _tmp/factory/running/lstop-engs ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
tok="$(cut -f7 _tmp/factory/running/lstop-engs 2>/dev/null)"
i=0; while [ ! -f _tmp/wt-stop/wip.txt ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
kill "$lp"; wait "$lp"; a=$?
wip="$(cat _tmp/factory/lstop/out-engs/fac-wip.sha 2>/dev/null)"
[ "$a" = 143 ] && [ -n "$wip" ] && git -C _tmp/wt-stop merge-base --is-ancestor "$wip" HEAD 2>/dev/null && grep -q 'wip.txt' _tmp/factory/lstop/out-engs/fac-wip-status.txt && [ -s _tmp/factory/lstop/out-engs/handover.md ] && token_gone "$tok" && ! find "$HOME/.config/factory/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rcstop=$?
[ "$rcstop" = 0 ] || { echo "--local stop fac=$a tok=$tok wip=$wip--"; cat "$T/o"; ls -la _tmp/factory/lstop/out-engs 2>&1; }
ok "本机场所被停：同一套收尾（WIP、handover、脱组孙进程清掉、占用释放）" $rcstop
# 过程打分：抽别家做的活；差评没写怎样避免就不收
mkdir -p _tmp/factory/gj/out-enga; echo r > _tmp/factory/gj/out-enga/stdout.txt; printf '{"t":"%s","job":"gj","engine":"enga","role":"作者","rc":0,"ver":"9.9.9"}\n' "$(date -u +%FT%TZ)" >> _tmp/factory/cost.jsonl
python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 engb > "$T/s1"; python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 enga > "$T/s2"; grep -q '^gj' "$T/s1" && ! grep -q '^gj' "$T/s2"; ok "打分要换一家" $?
S=_tmp/factory/garden-sweep-2; mkdir -p "$S"; echo w > "$S/weeds-new.md"; touch_rel 3 "$S/weeds-new.md"; cp "$T/s1" "$S/sample.tsv"; touch_rel 9 .factory/weeds.md; date +%s > _tmp/factory/last-said
printf 'gj\tenga\t效率\t不过\t重复读五次\t\n' > "$S/grades.tsv"; bash "$F" swept > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 怎样能避免; ok "差评没写怎样避免，不给记巡园" $?
printf 'gj\tenga\t效率\t不过\t重复读五次\t任务书里给出文件位置\n' > "$S/grades.tsv"; bash "$F" swept > "$T/o" 2>&1 && bash "$F" stats | grep -q '^9.9.9.*0%(0/1)' && ! python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 engb | grep -q '^gj'; ok "打分进总账，不重复打" $?
printf '2026-12-18T00:00:00Z\t9.9.9\tfactory-short\n' >> _tmp/factory/landed.tsv; printf '2026-12-18T00:00:00Z\t9.9.9\tfactory-env\tengb\t环境失败\t0\t\n2026-12-18T00:00:01Z\t9.9.9\tfactory-env\tengb\tVERIFIED\t1\t\n' >> _tmp/factory/accepts.tsv; so="$(bash "$F" stats 2>&1)"; sr=$?; [ "$sr" = 0 ] && has "$so" '100%(1/1)'; ok "fac stats 容忍缺列 landed 行，且环境失败不计入验收一次过" $?
bash "$F" weeds | grep -q '过程差评·效率：任务书里给出文件位置'; ok "差评自动进台账" $?
# 随带的每家工人都守约定：在工作树里跑、读到任务书、报告和错误分开写、退出码原样带回、超时 124
mkdir -p "$T/ebin" "$T/ewt"; echo 任务书正文 > "$T/eb.md"; printf '#!/usr/bin/env bash\n[ "$1" = --help ] && { echo "$FAKE_HELP"; exit; }\nsleep "${FAKE_SLEEP:-0}"; { basename "$PWD"; echo "$@"; cat; }; echo 出错 >&2; exit 7\n' > "$T/ebin/cli"; chmod +x "$T/ebin/cli"; bads=""; export FAKE_HELP=
engines_obey() {   # <工人启动脚本>...：每家各跑一遍，不守约定的记进 bads。只认可执行的普通文件：同一片里别的节导入 scripts/engines/*.py 会留下带执行位的 __pycache__ 目录，目录不当工人脚本执行
for e in "$@"; do [ -f "$e" ] && [ -x "$e" ] || continue; b="${e##*/}"; case "$b" in *.sh|*.py) continue;; esac; if [ "$b" = agy ]; then
    cp "$H/scripts/fake-agy.py" "$T/ebin/agy"; chmod +x "$T/ebin/agy"
    old_path="$PATH"; export PATH="$T/ebin:$H/scripts/compat:$PATH"
    FAC_AGY_MODEL=fixture "$e" "$T/ewt" "$T/eb.md" "$T/eo-agy" 10 && grep -Fxq 'ewt 任务书正文' "$T/eo-agy/stdout.txt" || bads+="agy "
    echo PERMISSION_TEST > "$T/agy.md"; "$e" "$T/ewt" "$T/agy.md" "$T/eo-agy" 10 && [ -s "$T/eo-agy/stdout.txt" ] || bads+="agy-PERMISSION "
    for scenario in NOALLOW EMPTY CANCEL FAIL DELAY; do
      want=1; limit=10
      if [ "$scenario" = DELAY ]; then want=124; limit=1; fi
      echo "${scenario}_TEST" > "$T/agy.md"; "$e" "$T/ewt" "$T/agy.md" "$T/eo-agy" "$limit"; r=$?
      [ "$r" = "$want" ] && [ ! -s "$T/eo-agy/stdout.txt" ] || bads+="agy-$scenario(rc=$r) "
    done
    export PATH="$old_path"; continue
  fi
  cp "$T/ebin/cli" "$T/ebin/$b"; PATH="$T/ebin:$H/scripts/compat:$PATH" "$e" "$T/ewt" "$T/eb.md" "$T/eo-$b" 20; r=$?; o="$(cat "$T/eo-$b/stdout.txt")"
  [ $r = 7 ] && has "$o" ewt && { has "$o" 任务书正文 || has "$o" eb.md; } && has "$(cat "$T/eo-$b/stderr.txt")" 出错 || bads+="$b "
  FAKE_SLEEP=5 PATH="$T/ebin:$H/scripts/compat:$PATH" "$e" "$T/ewt" "$T/eb.md" "$T/eo-$b" 1; [ $? = 124 ] || bads+="${b}超时 "; done; }
bads=""; engines_obey "$H"/scripts/engines/*; [ -z "$bads" ]; ok "随带的工人都守约定 $bads" $?
# 回归（负向核对：上面循环里去掉 [ -f "$e" ]，这条红）：工人目录里混进带执行位的目录（__pycache__），跳过它，别家照常过；codex 真跑过（stdout.txt 重新写出）才算数
mkdir -p -m 755 "$T/engx/__pycache__"; rm -f "$T/eo-codex/stdout.txt"; bads=""; engines_obey "$H/scripts/engines/codex" "$T/engx/__pycache__"
[ -z "$bads" ] && [ -f "$T/eo-codex/stdout.txt" ]; ok "工人目录里的目录（如 __pycache__）不当工人脚本执行 $bads" $?
# 两份工作树，两份报告。只用替身和一次性仓库，配置过备份和远程也不外派。
(
  export PATH="$T/ebin:$PATH" FAC_CODEX_MODEL=test-model FAC_LOCAL_RUN=on FAC_HOST=unused
  git init -q --bare "$T/backup.git" && git remote add backup "$T/backup.git" || exit 1
  for i in 1 2; do
    git worktree add -qb "probe$i" "$T/slot $i" || exit 1
    mkdir -p "_tmp/factory/probe$i"; echo "task$i" > "_tmp/factory/probe$i/brief.md"
    FAKE_SLEEP=1 bash "$F" run codex "probe$i" "$T/slot $i" 20 调研 >/dev/null 2>&1 &
  done
  wait
  for i in 1 2; do
    o="_tmp/factory/probe$i/out-codex"; [ "$(cat "$o/rc")" = 7 ] && grep -Fxq "slot $i" "$o/stdout.txt" &&
      grep -Fxq "task$i" "$o/stdout.txt" && grep -Fxq 'exec --ephemeral --dangerously-bypass-approvals-and-sandbox --model test-model -' "$o/stdout.txt" || exit 1
  done
  [ -z "$(git -C "$T/backup.git" for-each-ref)" ]
); ok "Codex 并行派工不串任务、模型参数和退出码正确、本机模式不推备份" $?
git remote remove backup
# 用确有差异的分支验证，防止空改动先被拦。
echo change > "$T/slot 1/change"; git -C "$T/slot 1" add change; git -C "$T/slot 1" commit -qm change
! FAC_AUTHOR=codex PATH="$T/ebin:$PATH" bash "$F" accept a1 codex "$T/slot 1" > "$T/o" 2>&1 && grep -q '就是作者' "$T/o"; ok "Codex 不能给自己验收" $?
PATH="$T/ebin:$H/scripts/compat:$PATH" "$H/scripts/engines/zcode" "$T/ewt" "$T/eb.md" "$T/eo-zcode" 20; grep -q yolo "$T/eo-zcode/stdout.txt" && ! grep -q toolsearch "$T/eo-zcode/stdout.txt"; a=$?; FAKE_HELP='--toolsearch-mode' PATH="$T/ebin:$H/scripts/compat:$PATH" "$H/scripts/engines/zcode" "$T/ewt" "$T/eb.md" "$T/eo-zcode" 20; grep -q 'toolsearch-mode auto' "$T/eo-zcode/stdout.txt" && [ $a = 0 ]; ok "旧版 ZCode 不带它不认识的参数" $?
"$H/scripts/compat/timeout" 1 bash -c "(sleep 3; echo 还活着 > '$T/leak') & wait"; r=$?; sleep 3; [ $r = 124 ] && [ ! -e "$T/leak" ]; ok "没有 timeout 的机器，超时也停得干净" $?
mk nv nv; : > _tmp/wt-nv/.agents/skills/verify-x/features/README.md; git -C _tmp/wt-nv commit -qam 功能地图是空的; mk nv2 nv2; git -C _tmp/wt-nv2 rm -rqf .agents && git -C _tmp/wt-nv2 commit -qm 没验收skill; mkdir -p _tmp/factory/nv2acc; printf '验收\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/nv2acc/brief.md; FAC_AUTHOR=enga bash "$F" accept nv2acc engb wt-nv2 > "$T/o2" 2>&1 && bad=1; mkdir -p _tmp/factory/nvacc; printf '验收\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/nvacc/brief.md
FAC_AUTHOR=enga bash "$F" accept nvacc engb wt-nv > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '验收 skill 和功能地图还不齐' && has "$(cat "$T/o2")" '验收 skill 和功能地图还不齐'; b=$?; FAC_NO_VERIFIER=空仓库 FAC_AUTHOR=enga bash "$F" accept nvacc engb wt-nv > "$T/o" 2>&1; ! has "$(cat "$T/o")" '还不齐' && [ $a -ne 0 ] && [ $b = 0 ] && grep -q 没有验收skill _tmp/factory/bypass.tsv; ok "验收 skill 没有或不齐（空功能地图）不派验收，绕过要写理由" $?
for w in nv nv2 acc-nvacc acc-nv2acc; do git worktree remove --force _tmp/wt-$w 2>/dev/null; done; git branch -qD nv nv2 2>/dev/null; true

# 9. 影响面引擎和单件增量 CI（scripts/impact.py、.factory/impact.json；一次性仓库、假 gh、假自检，不联网）：
#    清单 = 映射规则 ∪ 同名/引用推导 ∪ 作者加的，作者减不掉底线；核心、跨平台、超 12 文件、FAC_INCR_CI=off、要求全量、映射坏了、取不到改动、熔断跳着，一律全量；
#    漏检记账，最近 20 件里漏 2 件或连着 2 件跳熔断，人工恢复后重新数；泵的 CI 那道按清单只跑受影响的节，在全新检出里跑，跑完删检出，记指标账；
#    另一道已判没过的 CI 早停：不等、不重跑；全量抓到增量放过的失败记漏检，熔断跳了叫醒主控
#    （负向核对：compute_plan 里把作者的 extra_tests 直接当最终清单，1 红；拿掉 max_incremental_files 的判断，4 红；熔断改成漏 1 件就跳，5 红；
#      ci_main 的 in_checkout 拿掉 finally 里的删检出，6 红；轮询循环里拿掉早停那一段，7 等满 FAC_CI_WAIT_S 才退、7 红；finalize_ci 不认工厂写的 SKIP，9 红）
IR="$T/incr"; mkdir -p "$IR" "$T/incrbin"
python3 - "$H" "$IR" > "$T/incr-a.out" 2>&1 <<'PYINC'
import json, os, subprocess, sys
H, IR = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import impact
R = os.path.join(IR, "r")
def sh(*a, cwd=R):
    p = subprocess.run(list(a), cwd=cwd, capture_output=True, text=True)
    assert p.returncode == 0, (a, p.stderr)
    return p.stdout
def w(rel, text):
    p = os.path.join(R, rel); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "w", encoding="utf-8").write(text)
def edit(p, rel, text):
    q = os.path.join(p, rel); os.makedirs(os.path.dirname(q), exist_ok=True); open(q, "w", encoding="utf-8").write(text)
def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)
sh("git", "init", "-q", "--bare", os.path.join(IR, "o.git"), cwd=IR)
sh("git", "clone", "-q", os.path.join(IR, "o.git"), R, cwd=IR)
w(".gitignore", "_tmp/\n"); w("src/a.py", "def a(): return 1\n"); w("src/b.py", "def b(): return 2\n"); w("src/c.py", "def c(): return 3\n")
w("src/core.py", "x\n"); w("scripts/sec1.py", "x\n"); w("scripts/refsrc.py", "r\n")
w("scripts/ci_kit.py", "def kit(): return 1\n"); w("scripts/ci_kit_test.py", "def test_kit(): assert True\n")
w("scripts/selfcheck.sh", '#!/usr/bin/env bash\nprintf "%s %s\\n" "$(basename "$PWD")" "$*" >> "$INC_RAN"\n[ "$2" != sec2 ] || { echo "断言坏了：sec2"; exit 1; }\n')
rows = [("1", "sec1.sh", "2"), ("2", "+sec1.sh sec2.sh", "3"), ("3", "sec3.sh", "1")]
lines = ["set -u", "sc_shards() {", "  printf '%s" + "\\" + "n' " + "\\"]
lines += ['    "%s\t%s\t%s"%s' % (a, b, c, " " + "\\" if i < len(rows) - 1 else "") for i, (a, b, c) in enumerate(rows)] + ["}"]
w("scripts/selfcheck/common.sh", "\n".join(lines) + "\n")
for s in ("sec1", "sec2", "sec3"):
    body = "#!/usr/bin/env bash\necho %s\n" % s
    if s == "sec2": body += "# see scripts/refsrc.py\n"
    w("scripts/selfcheck/%s.sh" % s, body)
w(".factory/config", "FAC_FORGE=github\nFAC_CI_PREFIX=ci/\n")
w(".github/workflows/check.yml", "name: check\non:\n  push:\n    branches: [main, \"ci/**\"]\njobs: {}\n")
CFG = {"core_full_paths": ["src/core.py", "src/drv/**"], "cross_platform_paths": ["src/win*"], "max_incremental_files": 12,
       "rules": [{"paths": ["src/a.py"], "tests": ["sec1"], "features": ["features/a.md"]}, {"paths": ["src/c.py"], "tests": ["sec1"]}],
       "incremental_cmd": "bash scripts/selfcheck.sh --only {tests}"}
def cfg(): w(".factory/impact.json", json.dumps(CFG))
cfg()
sh("git", "add", "-A"); sh("git", "commit", "-qm", "init"); sh("git", "push", "-q", "origin", "HEAD:main"); sh("git", "fetch", "-q")
def wt(name, edits):
    p = os.path.join(IR, "wt-" + name)
    sh("git", "worktree", "add", "-q", "-b", "factory/" + name, p, "origin/main")
    edits(p); sh("git", "add", "-A", cwd=p); sh("git", "commit", "-qm", name, cwd=p)
    return p
def plan(w, **kw): return impact.compute_plan(R, w, **kw)
# 1. 规则命中走增量；作者只能并集；底线减不掉
w1 = wt("inc1", lambda p: edit(p, "src/a.py", "def a(): return 2\n"))
p = plan(w1)
chk(p["mode"] == "incremental" and p["tests"] == ["sec1"] and "features/a.md" in p["features"], "规则命中 → 增量：%s" % json.dumps(p, ensure_ascii=False))
chk(p["changed_files"] == ["src/a.py"], "改动文件以 git diff 为准")
w_der = wt("incder", lambda p: (edit(p, "scripts/sec1.py", "x2\n"), edit(p, "scripts/refsrc.py", "r2\n")))
p = plan(w_der)
chk(p["mode"] == "incremental" and p["tests"] == ["sec1", "sec2"], "同名/引用推导 → 增量：%s" % json.dumps(p, ensure_ascii=False))
edit(w1, "_tmp/evidence/impact.json", json.dumps({"changed_files": [], "most_likely_to_break": ["a 的返回值"], "extra_tests": ["sec3"], "extra_features": ["features/x.md"],
                                                   "tests": [], "rules": [], "mode": "full", "core_full_paths": []}))
p = plan(w1)
chk(p["mode"] == "incremental" and "sec1" in p["tests"] and "sec3" in p["tests"] and p["most_likely_to_break"] == ["a 的返回值"] and "features/x.md" in p["features"],
    "作者只能加面，减不掉底线：%s" % json.dumps(p, ensure_ascii=False))
edit(w1, "_tmp/evidence/impact.json", "{坏 json")
p = plan(w1)
chk(p["mode"] == "incremental" and "sec1" in p["tests"] and "sec3" not in p["tests"], "作者的评估坏了静默忽略，回到底线")
edit(w1, "_tmp/evidence/impact.json", json.dumps({"extra_tests": "sec3", "most_likely_to_break": [1]}))
p = plan(w1)
chk(p["tests"] == ["sec1"] and p["most_likely_to_break"] == [], "形状不对的当没写")
os.remove(os.path.join(w1, "_tmp", "evidence", "impact.json"))
# 2. 没配映射：只按推导；推不出测试就全量
os.rename(os.path.join(R, ".factory", "impact.json"), os.path.join(R, ".factory", "impact.json.off"))
p = plan(w_der)
chk(p["mode"] == "incremental" and p["tests"] == ["sec1", "sec2"], "没配映射只按推导：%s" % json.dumps(p, ensure_ascii=False))
p = plan(wt("incb", lambda p: edit(p, "src/b.py", "def b(): return 4\n")))
chk(p["mode"] == "full" and "推不出必测的节" in p["reason"], "推不出确定性测试 → 全量")
chk(impact.runner_for(R, w1, {"mode": "incremental", "tests": ["sec1", "sec2"]}) == ("bash scripts/selfcheck.sh --only {tests}", ["sec1", "sec2"]), "没配 incremental_cmd、节名都真有 → 内置逐节跑")
chk(impact.runner_for(R, w1, {"mode": "incremental", "tests": ["sec1", "nope"]})[0] == "" and impact.runner_for(R, w1, {"mode": "incremental", "tests": ["tests/test_a.py"]})[0] == "",
    "节名不是 scripts/selfcheck 里真有的节、又没配命令 → 跑不了，泵照旧全量")
os.rename(os.path.join(R, ".factory", "impact.json.off"), os.path.join(R, ".factory", "impact.json"))
# 2b. 改了 scripts/selfcheck/common.sh（辅助脚本，不在分片表节名里）：即使配了 incremental_cmd 含 --only，
#     compute_plan/runner_for 也要用 sections(wt) 校验并回退全量，绝不输出 --only common / run 这类辅助节名
def touch_common(p):
    with open(os.path.join(p, "scripts", "selfcheck", "common.sh"), "a", encoding="utf-8") as f:
        f.write("# changed\n")
wt_common = wt("inccommon", touch_common)
chk(plan(wt_common)["mode"] == "full", "改 common.sh 要回退全量：%s" % json.dumps(plan(wt_common), ensure_ascii=False))
chk(impact.runner_for(R, wt_common, {"mode": "incremental", "tests": ["common"]})[0] == "", "runner_for 不得输出 --only common")
chk(impact.runner_for(R, wt_common, {"mode": "incremental", "tests": ["run", "partition"]})[0] == "", "runner_for 不得输出辅助脚本节名")
chk(impact.runner_for(R, wt_common, {"mode": "incremental", "tests": ["sec1"]})[0] == "bash scripts/selfcheck.sh --only {tests}", "合法节名仍照旧可增量")
# 2c. 模板含 --only 时，任何不在 sections(wt) 里的名字（含 scripts/ci_kit_test.py、tests/test_a.py 这类 .py 单测路径）
#     都判非法并回退全量，绝不拼出 --only scripts/ci_kit_test.py 假红；不含 --only 的自定义命令照常保留文件路径
w_ck = wt("incck", lambda p: edit(p, "scripts/ci_kit.py", "def kit(): return 2\n"))
p = plan(w_ck)
chk(p["mode"] == "full" and "scripts/ci_kit_test.py" in p["reason"], "--only 下 .py 单测路径回退全量：%s" % json.dumps(p, ensure_ascii=False))
chk(impact._bad_sections(w_ck, ["scripts/ci_kit_test.py", "tests/test_a.py"], "bash scripts/selfcheck.sh --only {tests}") == ["scripts/ci_kit_test.py", "tests/test_a.py"],
    "--only 下任何非节名都进 bad")
chk(impact._bad_sections(w_ck, ["scripts/ci_kit_test.py", "tests/test_a.py"], "pytest {tests}") == [], "非 --only 命令保留 .py 路径")
chk(impact.runner_for(R, w_ck, {"mode": "incremental", "tests": ["scripts/ci_kit_test.py"]})[0] == "", "--only 下 .py 路径不得进增量命令")
w(".factory/impact.json", json.dumps(dict(CFG, incremental_cmd="pytest {tests}")))
p = plan(w_ck)
chk(p["mode"] == "incremental" and "scripts/ci_kit_test.py" in p["tests"], "非 --only 自定义测试命令照常保留文件路径：%s" % json.dumps(p, ensure_ascii=False))
chk(impact.runner_for(R, w_ck, {"mode": "incremental", "tests": ["scripts/ci_kit_test.py", "tests/test_a.py"]}) == ("pytest {tests}", ["scripts/ci_kit_test.py", "tests/test_a.py"]),
    "pytest {tests} 路径透传")
cfg()
# 3. 核心文件、核心目录、跨平台文件 → 全量
chk("核心公共文件" in plan(wt("inccore", lambda p: edit(p, "src/core.py", "y\n")))["reason"], "改了核心公共文件 → 全量")
chk(plan(wt("incdrv", lambda p: edit(p, "src/drv/x/y.sh", "z\n")))["mode"] == "full", "核心目录 ** 下的文件 → 全量")
pw = plan(wt("incwin", lambda p: edit(p, "src/win.py", "z\n")))
chk(pw["mode"] == "full" and pw["cross_platform"] is True, "改了跨平台文件 → 全量、cross_platform 为真")
# 4. 超 12 个文件、FAC_INCR_CI=off、要求全量、映射坏了、取不到改动 → 全量
chk("超过 max_incremental_files" in plan(wt("incmany", lambda p: [edit(p, "src/f%02d.py" % i, "x\n") for i in range(13)]))["reason"], "改了 13 个文件 → 全量")
os.environ["FAC_INCR_CI"] = "off"
chk("FAC_INCR_CI=off" in plan(w1)["reason"], "FAC_INCR_CI=off → 全量")
os.environ.pop("FAC_INCR_CI")
chk(plan(w1, force_full=True)["reason"].startswith("要求全量"), "要求全量")
chk("取不到改动文件" in plan(w1, base="origin/nope")["reason"], "git diff 跑不了 → 全量")
w(".factory/impact.json", "{坏")
chk("映射坏了" in plan(w1)["reason"], "映射文件坏了不能当没配 → 全量")
cfg()
# 5. 漏检和熔断：一件漏检不跳；最近 20 件里漏 2 件（不相连）跳；连着 2 件跳；人工恢复后重新数
bp = impact.breaker_path(R)
def rec(sha, **kw):
    e = {"job": "j-" + sha, "sha": sha, "mode": "incremental", "ran_tests": ["sec1"], "wall_s": 1, "result": "PASS", "escaped_at_full": False}
    e.update(kw); impact.record_metric(R, e)
def rows(): return [json.loads(l) for l in open(impact.metrics_path(R), encoding="utf-8") if l.strip().startswith("{")]
for i in range(20): rec("s%02d" % i)
b = impact.breaker_status(R)
chk(b["tripped"] is False and b["window"] == 20 and not os.path.exists(bp), "20 件没漏检不跳：%s" % b)
chk(impact.record_full_outcome(R, "s03", [], ["src/a.py"]) == [] and impact.record_full_outcome(R, "no-inc", ["sec2"], ["x"]) == [], "全量没有失败节、或这个提交没增量放过，不算漏检")
sug = impact.record_full_outcome(R, "s03", ["sec2", "sec3"], ["src/a.py", "src/b.py"])
chk(sug == [{"paths": ["src/a.py"], "tests": ["sec2", "sec3"]}, {"paths": ["src/b.py"], "tests": ["sec2", "sec3"]}], "漏检建议是 路径→失败节：%s" % sug)
chk(any(r.get("escaped_at_full") and r.get("sha") == "s03" for r in rows()), "账上记了 escaped_at_full: true")
b = impact.breaker_status(R)
chk(b["tripped"] is False and b["escaped"] == 1, "一件漏检不跳：%s" % b)
for i in range(20, 32): rec("s%02d" % i)
chk(impact.breaker_status(R)["escaped"] == 0, "漏检的提交出了最近 20 件就不再数")
impact.record_full_outcome(R, "s20", ["sec2"], ["x"]); rec("s40"); impact.record_full_outcome(R, "s30", ["sec2"], ["x"])
b = impact.breaker_status(R)
chk(b["tripped"] is True and b["escaped"] == 2 and "超过 5%" in b["reason"] and "连着" not in b["reason"] and os.path.isfile(bp), "最近 20 件里漏 2 件（不相连）→ 跳：%s" % b)
chk("增量熔断" in plan(w1)["reason"], "熔断跳着 → 全量")
chk(impact.reset_breaker(R)["tripped"] is False, "人工恢复：写下 tripped=false")
chk(impact.breaker_status(R)["tripped"] is False and impact.breaker_status(R)["window"] == 0, "人工恢复：松开、重新数：%s" % impact.breaker_status(R))
chk(plan(w1)["mode"] == "incremental", "人工恢复：又能走增量：%s" % plan(w1)["reason"])
rec("n1"); impact.record_full_outcome(R, "n1", ["sec2"], ["x"]); rec("n2"); impact.record_full_outcome(R, "n2", ["sec2"], ["x"])
b = impact.breaker_status(R)
chk(b["tripped"] is True and "连着 2 件" in b["reason"] and b["window"] == 2, "连着 2 件漏检 → 跳（恢复以前的不算）：%s" % b)
open(impact.metrics_path(R), "a").write('{"写到一半\n不是 json\n')
chk(len(impact.read_metrics(R)) >= 40, "账里有坏行、半行不崩")
# 6. 命令行和作者评估骨架
def cli(*a):
    p = subprocess.run([sys.executable, os.path.join(H, "scripts", "impact.py")] + list(a), capture_output=True, text=True)
    return p.returncode, p.stdout
rc, out = cli("breaker-status", "--root", R)
chk(rc == 0 and json.loads(out)["tripped"] is True, "breaker-status 打得出熔断原因")
rc, out = cli("plan", "--root", R, "--wt", w1)
chk(rc == 0 and json.loads(out)["mode"] == "full", "plan：熔断时是全量")
rc, out = cli("breaker-reset", "--root", R)
chk(rc == 0 and json.loads(out)["tripped"] is False, "breaker-reset")
rc, out = cli("record-full", "--sha", "n1", "--failed", "sec2", "--changed", "src/a.py", "--root", R)
chk(rc == 0 and json.loads(out) and impact.breaker_status(R)["tripped"] is False, "record-full：恢复以后的老漏检不再把熔断器跳起来")
rc, out = cli("emit-author", "--root", R, "--wt", w1)
a = open(os.path.join(w1, "_tmp", "evidence", "impact.json"), encoding="utf-8").read()
chk(rc == 0 and a.count("\n") <= 20 and '"src/a.py"' in a and "extra_tests" in a, "emit-author：改动文件由脚本填，不超过 20 行")
os.remove(os.path.join(w1, "_tmp", "evidence", "impact.json"))
print("incr-ab ok")
PYINC
r=$?; [ $r = 0 ] || cat "$T/incr-a.out"; ok "影响面清单：规则∪推导∪作者、作者减不掉底线；核心/跨平台/超 12 文件/开关/要求全量/映射坏了/取不到改动/熔断跳着一律全量；漏检记账、窗口内 2 件或连着 2 件跳熔断、恢复后重新数；命令行和作者评估骨架" $r
cat > "$T/incrbin/gh" <<'GHX'
#!/usr/bin/env bash
echo "$*" >> "$INC_GHLOG"
case "$*" in
  "run list --branch "*) case "${INC_GH_MODE:-wait}" in green) echo "101 completed success";; red) echo "101 completed failure";; *) echo "101 in_progress ";; esac;;
  "run view "*"--json jobs"*) echo "check failure ran";;
  "run view "*"--log-failed") echo "##[error] assertion failed";;
esac
exit 0
GHX
chmod +x "$T/incrbin/gh"
: > "$IR/ran.log"; : > "$IR/gh.log"
incrci() { rm -f "$IR/r/_tmp/factory/$1-ci/ci.json"; ( export PATH="$T/incrbin:$PATH" INC_GH_MODE="${2:-wait}" INC_RAN="$IR/ran.log" INC_GHLOG="$IR/gh.log" FAC_CI_POLL_S=0.05 FAC_CI_WAIT_S=3 FAC_CI_TRIGGER_S=0.3 FAC_INCR_TIMEOUT_S=60 ${3:+FAC_INCR_CI=$3}; python3 "$H/scripts/pump.py" --ci "$IR/r" "$1" --root "$IR/r" > "$IR/$1.out" 2>&1 ); }
mkwt() { git -C "$IR/r" worktree add -q -b "factory/$1" "$IR/r/_tmp/wt-$1" origin/main 2>/dev/null; echo y >> "$IR/r/_tmp/wt-$1/src/c.py"; git -C "$IR/r/_tmp/wt-$1" commit -qam "$1"; }   # 泵认的作者工作树：<项目根>/_tmp/wt-<活名>
cires() { python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["status"], "|", r.get("why", ""), "|", r.get("notes", ""))' "$IR/r/_tmp/factory/$1-ci/out-ci/result.json" 2>&1; }
# 7. 泵的 CI 那道走增量：只跑受影响的节，在全新检出里跑，跑完删检出，不碰 GitHub，记指标账；作者加的节没过就 FAIL 并说出哪一节
mkwt ci1; incrci ci1; a=$?; c1="$(cires ci1)"
[ $a = 0 ] && [ "$(wc -l < "$IR/ran.log" | tr -d ' ')" = 1 ] && has "$(cat "$IR/ran.log")" 'wt-cicheck-ci1 --only sec1' && [ ! -s "$IR/gh.log" ] && [ ! -d "$IR/r/_tmp/wt-cicheck-ci1" ] && ! git -C "$IR/r" worktree list | grep -q cicheck && has "$c1" 'PASS | 增量 CI 过：sec1，用时' && has "$c1" '秒 |'; b=$?
m1="$(python3 -c 'import json,sys; r=json.loads(open(sys.argv[1]).read().strip().splitlines()[-1]); print(r["mode"], r["result"], r["ran_tests"], r["sha"] == sys.argv[2])' "$IR/r/_tmp/factory/metrics-incremental.jsonl" "$(git -C "$IR/r/_tmp/wt-ci1" rev-parse HEAD)")"
[ "$m1" = "incremental PASS ['sec1'] True" ]; d=$?
mkwt ci2; mkdir -p "$IR/r/_tmp/wt-ci2/_tmp/evidence"; printf '{"most_likely_to_break": ["c 的返回值"], "extra_tests": ["sec2"], "extra_features": []}\n' > "$IR/r/_tmp/wt-ci2/_tmp/evidence/impact.json"; : > "$IR/ran.log"
incrci ci2; e=$?; c2="$(cires ci2)"
c2f="$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["findings"][0]["what"])' "$IR/r/_tmp/factory/ci2-ci/out-ci/result.json")"
[ $e = 0 ] && [ "$(wc -l < "$IR/ran.log" | tr -d ' ')" = 2 ] && has "$c2" 'FAIL | 增量 CI 没过：sec2 |' && has "$c2f" '断言坏了：sec2' && [ ! -d "$IR/r/_tmp/wt-cicheck-ci2" ]; f=$?
r=0; [ $a$b$d$e$f = 00000 ] || { r=1; echo "--9-7 a=$a b=$b d=$d e=$e f=$f c1=$c1 m1=$m1 c2=$c2"; cat "$IR/ci1.out" "$IR/ci2.out" 2>/dev/null | head -20; }
ok "泵的 CI 那道走单件增量：只跑受影响的节（sec1）、在全新检出里跑、跑完删检出、不碰 GitHub、记指标账；作者加的节没过就 FAIL 并说出哪一节（${a}${b}${d}${e}${f}）" $r
# 8. 另一道已判没过：CI 早停，不等、不重跑；没有另一道判没过时照旧（红了先重跑一次再报没过）
mkwt ci3; mkdir -p "$IR/r/.factory/pump"; printf '%s\n' '{"checks": {"ci3": {"planned": 1, "steps": {"审查": {"status": "FAIL", "block": false}, "CI": {"job": "ci3-ci", "status": ""}}}}}' > "$IR/r/.factory/pump/state.json"
t0i=$(date +%s); incrci ci3 wait off; g=$?; t1i=$(date +%s); c3="$(cires ci3)"
[ $g = 0 ] && [ $((t1i-t0i)) -lt 3 ] && has "$c3" 'SKIP | 另一道已判失败，跳过冗余 CI 重跑：审查已经没过' && ! grep -q 'run rerun' "$IR/gh.log" && [ -z "$(git --git-dir="$IR/o.git" branch --list 'ci/*')" ]; h=$?
: > "$IR/gh.log"; rm -f "$IR/r/.factory/pump/state.json"; incrci ci3 red off; i=$?; c4="$(cires ci3)"
[ $i = 0 ] && has "$c4" 'FAIL | CI 没过' && [ "$(grep -c '^run rerun ' "$IR/gh.log")" = 1 ]; j=$?
: > "$IR/gh.log"; printf '%s\n' '{"checks": {"ci3": {"planned": 1, "steps": {"验收": {"status": "PASS"}, "审查": {"status": "FAIL", "block": true}, "CI": {"job": "ci3-ci", "status": ""}}}}}' > "$IR/r/.factory/pump/state.json"
incrci ci3 red off; k=$?; c5="$(cires ci3)"
[ $k = 0 ] && has "$c5" 'SKIP | 另一道已判失败，跳过冗余 CI 重跑' && ! grep -q 'run rerun' "$IR/gh.log"; l=$?
r=0; [ $g$h$i$j$k$l = 000000 ] || { r=1; echo "--9-8 g=$g h=$h i=$i j=$j k=$k l=$l c3=$c3 c4=$c4 c5=$c5"; head -5 "$IR/gh.log"; }
ok "早停：另一道已判没过，CI 不等（${t1i}−${t0i} 秒内退）、红了也不重跑；没有另一道判没过时照旧红了先重跑一次再报没过（${g}${h}${i}${j}${k}${l}）" $r
rm -f "$IR/r/.factory/pump/state.json"
python3 - "$H" "$IR" "$T/incrbin" > "$T/incr-d.out" 2>&1 <<'PYINCD'
import json, os, subprocess, sys, time
H, IR, BIN = sys.argv[1:4]
sys.path.insert(0, os.path.join(H, "scripts"))
import impact, pump, wakes
R = os.path.join(IR, "r")
def sh(*a, cwd=R):
    p = subprocess.run(list(a), cwd=cwd, capture_output=True, text=True)
    assert p.returncode == 0, (a, p.stderr)
    return p.stdout
def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)
def wt(name):
    p = os.path.join(R, "_tmp", "wt-" + name)
    sh("git", "worktree", "add", "-q", "-b", "factory/" + name, p, "origin/main")
    open(os.path.join(p, "src", "c.py"), "a").write("y\n"); sh("git", "commit", "-qam", name, cwd=p)
    return p
def ci(name, mode, incr=None):
    env = dict(os.environ, PATH=BIN + os.pathsep + os.environ["PATH"], INC_GH_MODE=mode, INC_RAN=os.path.join(IR, "ran.log"), INC_GHLOG=os.path.join(IR, "gh.log"),
               FAC_CI_POLL_S="0.05", FAC_CI_WAIT_S="3", FAC_CI_TRIGGER_S="0.3", PYTHONUNBUFFERED="1")
    if incr is not None:
        env["FAC_INCR_CI"] = incr
    fd = os.path.join(R, "_tmp", "factory", name + "-ci")
    try: os.remove(os.path.join(fd, "ci.json"))
    except OSError: pass
    p = subprocess.run([sys.executable, os.path.join(H, "scripts", "pump.py"), "--ci", R, name, "--root", R], env=env, capture_output=True, text=True, timeout=60)
    return p.returncode, json.load(open(os.path.join(fd, "out-ci", "result.json"), encoding="utf-8"))
def last(): return json.loads(open(impact.metrics_path(R), encoding="utf-8").read().strip().splitlines()[-1])
# 9. 全量抓到增量放过的失败：记漏检、给出要补的映射；两件就跳熔断，泵收的时候叫醒主控
for name in ("ci4", "ci5"):
    p = wt(name)
    rc, res = ci(name, "wait", incr=None)
    chk(rc == 0 and res["status"] == "PASS" and last()["mode"] == "incremental" and last()["result"] == "PASS", "%s 先走增量放过：%s %s" % (name, rc, res.get("why")))
rc, res = ci("ci4", "red", incr="off")
chk(rc == 0 and res["status"] == "FAIL" and res.get("incr", {}).get("escaped_at_full") is True and res["incr"]["suggestions"] == [{"paths": ["src/c.py"], "tests": ["check"]}] and res["incr"]["breaker"]["tripped"] is False,
    "全量抓到这个提交的失败：记漏检、给出 路径→失败节，一件不跳：%s" % json.dumps(res.get("incr"), ensure_ascii=False))
chk(any(r.get("sha") == json.loads(open(os.path.join(R, "_tmp", "factory", "ci4-ci", "ci.json")).read())["sha"] and r.get("escaped_at_full") for r in impact.read_metrics(R)), "指标账上有 escaped_at_full: true")
rc, res = ci("ci5", "red", incr="off")
br = res.get("incr", {}).get("breaker") or {}
chk(rc == 0 and res["status"] == "FAIL" and br.get("tripped") is True and "增量熔断已跳" in res["why"], "第二件漏检：熔断跳了，结果表里说得明白：%s" % res.get("why"))
st = pump.load_state(R)
sha5 = json.loads(open(os.path.join(R, "_tmp", "factory", "ci5-ci", "ci.json")).read())["sha"]
st["checks"] = {"ci5": {"planned": 5.0, "steps": {"审查": {"status": "PASS"}, "CI": {"job": "ci5-ci", "status": "", "tries": 0}}}}
st["inflight"] = {"ci5-ci": {"thing": "ci5", "planned": 5.0}}
try:
    pump.finalize_ci(R, st, "ci5-ci", st["inflight"]["ci5-ci"], step_mode=True)
except pump.Wake:
    pass
ev = open(wakes.events_path(R), encoding="utf-8").read() if os.path.isfile(wakes.events_path(R)) else ""
chk("增量熔断" in ev and st["checks"]["ci5"]["steps"]["CI"]["status"] == "FAIL", "泵收的时候写一条“增量熔断”叫醒主控：%s" % ev[:200])
chk(impact.compute_plan(R, os.path.join(R, "_tmp", "wt-ci5"))["mode"] == "full", "熔断以后这个项目的单件 CI 一律全量")
impact.reset_breaker(R)
# 10. 泵收 CI：另一道判了没过就不起 CI；CI 没跑成也不重试；工厂写的 SKIP 是结论；上一张检查表起的结果不记到这一张
def write(name, status, why, source="factory"):
    pump.ci_write(os.path.join(R, "_tmp", "factory", name + "-ci", "out-ci"), name + "-ci", "r", "abc", status, why, "", [], 0)
st = {"inflight": {}, "checks": {"ci6": {"planned": 6.0, "steps": {"审查": {"status": "FAIL"}, "CI": {"job": "ci6-ci", "status": "", "tries": 0}}}}}
try: pump.launch_ci(R, st)   # 这件只有审查一道、已经没过：排完就出结论，老泵抛 Wake 叫人（泵的顶层接）
except pump.Wake: pass
chk(st["checks"]["ci6"]["steps"]["CI"]["status"] == "SKIP" and "另一道已判失败，跳过冗余 CI" in st["checks"]["ci6"]["steps"]["CI"]["why"] and not st["inflight"], "另一道判了没过：不起 CI")
write("ci6", "ENV", "临时检查分支推不上去")
st = {"inflight": {"ci6-ci": {"thing": "ci6", "planned": 6.0}}, "checks": {"ci6": {"planned": 6.0, "steps": {"审查": {"status": "FAIL"}, "CI": {"job": "ci6-ci", "status": "", "tries": 0}}}}}
try: pump.finalize_ci(R, st, "ci6-ci", st["inflight"]["ci6-ci"])
except pump.Wake: pass
chk(st["checks"]["ci6"]["steps"]["CI"]["status"] == "SKIP" and st["checks"]["ci6"]["steps"]["CI"]["tries"] == 0, "CI 没跑成、另一道已判没过：不重试")
write("ci7", "SKIP", "另一道已判失败，跳过冗余 CI 重跑")
st = {"inflight": {"ci7-ci": {"thing": "ci7", "planned": 7.0}}, "checks": {"ci7": {"planned": 7.0, "steps": {"CI": {"job": "ci7-ci", "status": "", "tries": 0}}}}}
try: pump.finalize_ci(R, st, "ci7-ci", st["inflight"]["ci7-ci"])
except pump.Wake: pass
chk(st["checks"]["ci7"]["steps"]["CI"]["status"] == "SKIP" and st["checks"]["ci7"]["steps"]["CI"]["tries"] == 0, "工厂写的 SKIP 是结论，不当没跑成去重跑")
write("ci8", "PASS", "CI 过了")
st = {"inflight": {"ci8-ci": {"thing": "ci8", "planned": 8.0}}, "checks": {"ci8": {"planned": 9.0, "steps": {"CI": {"job": "ci8-ci", "status": "", "tries": 0}}}}}
try: pump.finalize_ci(R, st, "ci8-ci", st["inflight"]["ci8-ci"])
except pump.Wake: pass
chk(st["checks"]["ci8"]["steps"]["CI"]["status"] == "" and st["checks"]["ci8"]["steps"]["CI"]["tries"] == 0, "上一张检查表起的 CI 结果不记到这一张")
write("ci8", "ENV", "推不上去")
st = {"inflight": {"ci8-ci": {"thing": "ci8", "planned": 9.0}}, "checks": {"ci8": {"planned": 9.0, "steps": {"CI": {"job": "ci8-ci", "status": "", "tries": 0}}}}}
try: pump.finalize_ci(R, st, "ci8-ci", st["inflight"]["ci8-ci"])
except pump.Wake: pass
chk(st["checks"]["ci8"]["steps"]["CI"]["tries"] == 1 and st["checks"]["ci8"]["steps"]["CI"]["status"] == "", "没有另一道判没过：没跑成照旧自动重跑")
print("incr-d ok")
PYINCD
r=$?; [ $r = 0 ] || cat "$T/incr-d.out"; ok "全量抓到增量放过的失败：记漏检、给出要补的映射；两件就跳熔断，泵收的时候叫醒主控；另一道判了没过就不起 CI、没跑成也不重试；工厂写的 SKIP 是结论；上一张检查表起的结果不记到这一张" $r
# 11. 本仓的映射 .factory/impact.json：JSON 合法，字段齐，映射的节名都是 scripts/selfcheck/ 里真有的节
python3 - "$H" > "$T/incr-e.out" 2>&1 <<'PYINCE'
import json, os, sys
H = sys.argv[1]
sys.path.insert(0, os.path.join(H, "scripts"))
import impact
cfg, err = impact.load_config(H)
assert not err, err
for k in ("core_full_paths", "cross_platform_paths", "max_incremental_files", "rules", "incremental_cmd"):
    assert k in cfg, "缺 " + k
secs = impact.sections(H)
bad = sorted({t for r in cfg["rules"] for t in r.get("tests", []) if t not in secs})
assert secs and not bad, "映射到了不存在的节：%s（有 %d 个节）" % (bad, len(secs))
assert cfg["max_incremental_files"] == 12 and "scripts/fac" in cfg["core_full_paths"] and "scripts/pump.py" in cfg["core_full_paths"] and ".github/**" in cfg["core_full_paths"], "核心名单缺了该有的"
assert "{tests}" in cfg["incremental_cmd"] and "selfcheck.sh --only" in cfg["incremental_cmd"], cfg["incremental_cmd"]
miss = sorted(p for p in sum([r["paths"] for r in cfg["rules"]], []) if not os.path.exists(os.path.join(H, p)))
assert not miss, "规则指向不存在的文件：" + "、".join(miss)
print("incr-e ok")
PYINCE
r=$?; [ $r = 0 ] || cat "$T/incr-e.out"; ok "本仓映射 .factory/impact.json：合法、字段齐，映射的节名都是真有的节，规则指向的文件都在" $r

# 12. 分级链路影响面（scripts/impact_chains.py）：L1 局部展示、L2 契约链路成品验、L3 Fail-Closed 全量；
#     同仓 contract:// 联动、跨仓 topology 记 peer_shas/missing_peers；graph 双接缝和 extra_signals 只升不降；
#     旧项目没配 chains 时小范围纯展示 L1、业务文件安全回退 L3 并提示 emit-chains
#     （本轮实测负向核对：撤 core 守卫则核心独立用例红、撤 cross 守卫则跨平台独立用例红、撤盲区守卫则链路+盲区混合用例红；恢复后全块绿）
#     全程离线：两个 *_BIN 指到不存在的路径（codegraph.py 的 _bin 设了就不再沿 PATH 找）、清掉 FAC_CODEGRAPH/FAC_CODEGRAPH_AUTO_INIT、换上隔离的空 FAC_HOME，
#     宿主机 PATH 上装没装真 codegraph/spannercg、全局授没授权，这块的 graph 槽位都是默认值（v0.17 返工：装了真 CLI 的宿主机上第 3 步写 topology 后升 Tier 2 调到真 CLI）
mkdir -p "$T/chains-home"
env -u FAC_CODEGRAPH -u FAC_CODEGRAPH_AUTO_INIT FAC_HOME="$T/chains-home" FAC_CODEGRAPH_BIN="$T/no-codegraph" FAC_SPANNERCG_BIN="$T/no-spannercg" \
  python3 - "$H" "$T/chains" > "$T/chains.out" 2>&1 <<'PYCHAINS'
import json, os, subprocess, sys, tempfile
H, BASE = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import impact, impact_chains

def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)

def run(*a, cwd=None):
    p = subprocess.run(list(a), cwd=cwd, capture_output=True, text=True, timeout=20)
    if p.returncode != 0:
        raise SystemExit("命令没过 {}：{}".format(a, p.stderr[-400:]))
    return p.stdout.strip()

os.makedirs(BASE, exist_ok=True)
T = tempfile.mkdtemp(prefix="chains-", dir=BASE)
R = os.path.join(T, "r"); os.makedirs(R)
def w(rel, text, root=R):
    p = os.path.join(root, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f: f.write(text)
CFG = {
    "core_full_paths": ["src/core.py"],
    "cross_platform_paths": ["src/win*"],
    "max_incremental_files": 5,
    "leaf_ui_paths": ["ui/*.css", "ui/*.html"],
    "max_incremental_chains": 2,
    "chains": [
        {"id": "pay-ui", "paths": ["src/pay/**"], "contracts": ["contract://pay"], "maps": ["features/pay.md"],
         "assertions": [{"cli_exec": "python3 -m pay"}, {"ui_hard": "pay-button"}]},
        {"id": "pay-api", "paths": ["src/api/**"], "contracts": ["contract://pay"], "maps": ["features/pay-api.md"],
         "assertions": ["restart-persist-check", {"e2e_flow": "pay"}]},
        {"id": "search", "paths": ["src/search/**"], "contracts": [], "maps": ["features/search.md"],
         "assertions": [{"cli_exec": "search-test"}]},
        {"id": "core-cross-cover", "paths": ["src/core.py", "src/win32.py"], "contracts": [], "maps": ["features/core-cross.md"],
         "assertions": [{"cli_exec": "core-cross-test"}]}
    ]
}
def cfg_text(): return json.dumps(CFG, ensure_ascii=False, sort_keys=True) + "\n"
w(".factory/impact.json", cfg_text())
for rel in ("src/pay/upstream.py", "src/api/downstream.py", "src/search/x.py", "src/core.py", "src/win32.py", "ui/a.css", "ui/b.css", "docs/guide.md"):
    w(rel, "x\n")
run("git", "init", "-q", cwd=R); run("git", "config", "user.name", "t", cwd=R); run("git", "config", "user.email", "t@x", cwd=R)
run("git", "add", "-A", cwd=R); run("git", "commit", "-qm", "init", cwd=R)
# 1. 局部展示文件 → L1；无命中链路
leaf_files = ["ui/a.css", "ui/b.css"]
r = impact_chains.compute_chains(R, R, files=leaf_files)
chk(r["tier"] == "L1" and r["chains"] == [] and r["blind_files"] == [] and r["doc_only"] is False, "两个 leaf 样式文件应 L1：%s" % json.dumps(r, ensure_ascii=False))
# 2. 上游契约文件 → L2；同 contract 的本仓链路扩展进去，无关链不进；地图和断言精确
r = impact_chains.compute_chains(R, R, files=["src/pay/upstream.py"])
ids = [c["id"] for c in r["chains"]]
exp_assert = [{"cli_exec": "python3 -m pay"}, {"ui_hard": "pay-button"}, "restart-persist-check", {"e2e_flow": "pay"}]
chk(r["tier"] == "L2" and ids == ["pay-ui", "pay-api"] and r["maps"] == ["features/pay.md", "features/pay-api.md"] and r["assertions"] == exp_assert,
    "契约联动链不精确：ids=%s maps=%s assertions=%s" % (ids, r["maps"], json.dumps(r["assertions"], ensure_ascii=False)))
chk("features/search.md" not in r["maps"], "无关链路进了必走地图")
# 3. 跨仓 topology：存在的兄弟仓记 HEAD、同契约链路并入；缺失的进 missing_peers
P = os.path.join(T, "peer"); os.makedirs(P)
peer_cfg = json.dumps({"chains": [{"id": "peer-pay", "paths": ["server/**"], "contracts": ["contract://pay"],
    "maps": ["features/peer-pay.md"], "assertions": [{"cli_exec": "peer-pay-test"}]}]})
w(".factory/impact.json", peer_cfg, root=P)
w("server/pay.py", "x\n", root=P)
run("git", "init", "-q", cwd=P); run("git", "config", "user.name", "t", cwd=P); run("git", "config", "user.email", "t@x", cwd=P)
run("git", "add", "-A", cwd=P); run("git", "commit", "-qm", "peer", cwd=P)
peer_sha = run("git", "rev-parse", "HEAD", cwd=P)
topology_text = json.dumps({"peers": [{"name": "good", "path": "../peer"}, {"name": "gone", "path": "../gone"}]})
w(".factory/topology.json", topology_text)
r = impact_chains.compute_chains(R, R, files=["src/pay/upstream.py"])
ids = [c["id"] for c in r["chains"]]
chk(r["tier"] == "L2" and ids == ["pay-ui", "pay-api", "peer-pay"] and r["peer_shas"].get("good") == peer_sha and r["missing_peers"] == ["gone"] and "features/peer-pay.md" in r["maps"],
    "跨仓契约联动不对：tier=%s ids=%s shas=%s missing=%s maps=%s" % (r["tier"], ids, r["peer_shas"], r["missing_peers"], r["maps"]))
# 兄弟仓目录存在但 impact.json 损坏：不是 missing_peers，和本仓坏配置一样 fail-closed 升 L3；本机没有的 gone 仍只记 missing_peers
w(".factory/impact.json", "{坏 json", root=P)
r = impact_chains.compute_chains(R, R, files=["src/pay/upstream.py"])
chk(r["tier"] == "L3" and "兄弟仓 good 的 .factory/impact.json 坏了" in r["reason"] and r["missing_peers"] == ["gone"],
    "兄弟仓坏配置应 L3 且 reason 写明：tier=%s missing=%s reason=%s" % (r["tier"], r["missing_peers"], r["reason"]))
w(".factory/impact.json", peer_cfg, root=P)
# 兄弟仓 impact.json 读不了（这里是同名目录占位，和权限无关）同样 fail-closed
ip = os.path.join(P, ".factory", "impact.json")
os.rename(ip, ip + ".keep")
os.mkdir(ip)
r = impact_chains.compute_chains(R, R, files=["src/pay/upstream.py"])
chk(r["tier"] == "L3" and "兄弟仓 good 的 .factory/impact.json 坏了" in r["reason"],
    "兄弟仓配置读不了应 L3：%s" % r["reason"])
os.rmdir(ip)
os.rename(ip + ".keep", ip)
# 损坏 topology.json：即使输入本身是 leaf、没有命中链路，也不能被跳过校验
w(".factory/topology.json", "{坏 json")
r = impact_chains.compute_chains(R, R, files=leaf_files)
chk(r["tier"] == "L3" and "topology.json" in r["reason"], "损坏 topology.json 应独立升 L3：%s" % json.dumps(r, ensure_ascii=False))
w(".factory/topology.json", topology_text)
r = impact_chains.compute_chains(R, R, files=["src/pay/upstream.py"])
chk(r["tier"] == "L2" and r["missing_peers"] == ["gone"], "恢复兄弟仓配置和 topology 后仍应 L2：%s" % r["reason"])
# 4. Fail-Closed：核心、跨平台、盲区、行为文档、坏 topology、坏配置、非法 extra_signals 都由“只被这一条守卫挡着”的输入钉死；
#    太多文件、太多链、git 失败、断言形状坏、熔断跳着也 L3
r = impact_chains.compute_chains(R, R, files=["src/core.py"])
chk(r["tier"] == "L3" and "核心公共文件" in r["reason"] and "盲区" not in r["reason"],
    "核心守卫独立输入应 L3（撤掉 core 守卫时因命中 core-cross-cover 链而变 L2）：%s" % json.dumps(r, ensure_ascii=False))
r = impact_chains.compute_chains(R, R, files=["src/win32.py"])
chk(r["tier"] == "L3" and "跨平台文件" in r["reason"] and "盲区" not in r["reason"],
    "跨平台守卫独立输入应 L3（撤掉 cross 守卫时因命中 core-cross-cover 链而变 L2）：%s" % json.dumps(r, ensure_ascii=False))
r = impact_chains.compute_chains(R, R, files=["src/pay/upstream.py", "src/other.py"])
chk(r["tier"] == "L3" and "盲区文件" in r["reason"] and "核心公共文件" not in r["reason"] and "跨平台文件" not in r["reason"],
    "链路命中文件+盲区文件混合应 L3（撤掉盲区守卫时两条 pay 链不超上限、变 L2）：%s" % json.dumps(r, ensure_ascii=False))
r = impact_chains.compute_chains(R, R, files=["AGENTS.md"])
chk(r["tier"] == "L3" and r["doc_only"] is False and "盲区文件" in r["reason"],
    "行为规范文档 AGENTS.md 不得按纯文档放水（若误认 doc_only 会变 L1）：%s" % json.dumps(r, ensure_ascii=False))
for files, why in ((["ui/f%d.css" % i for i in range(6)], "太多文件"), (["src/pay/upstream.py", "src/search/x.py"], "太多链")):
    r = impact_chains.compute_chains(R, R, files=files)
    chk(r["tier"] == "L3", "%s 应 L3：%s" % (why, json.dumps(r, ensure_ascii=False)))
r = impact_chains.compute_chains(R, R, base="origin/nope")
chk(r["tier"] == "L3" and "取不到改动文件" in r["reason"], "git diff 失败应 L3")
orig = open(os.path.join(R, ".factory", "impact.json"), encoding="utf-8").read()
w(".factory/impact.json", "{坏 json")
r = impact_chains.compute_chains(R, R, files=leaf_files)
chk(r["tier"] == "L3" and "项目映射坏了" in r["reason"], "impact.json 损坏应 L3")
bad = json.loads(orig); bad["chains"][0]["assertions"] = [{"unknown": "x"}]
w(".factory/impact.json", json.dumps(bad))
r = impact_chains.compute_chains(R, R, files=leaf_files)
chk(r["tier"] == "L3" and "assertions" in r["reason"], "断言对象形状坏应 L3：%s" % r["reason"])
w(".factory/impact.json", orig)
os.makedirs(os.path.join(R, ".factory", "pump"), exist_ok=True)
w(".factory/pump/incr-breaker.json", json.dumps({"tripped": True, "reason": "测试跳闸"}))
r = impact_chains.compute_chains(R, R, files=leaf_files)
chk(r["tier"] == "L3" and "熔断" in r["reason"], "熔断跳着应 L3")
os.remove(os.path.join(R, ".factory", "pump", "incr-breaker.json"))
# 5. 旧项目无 chains：1..3 个不可能内嵌脚本的样式/位图/字体文件 L1；.html/.svg、超过 3 个和业务文件安全回退 L3
w(".factory/impact.json", json.dumps({"max_incremental_files": 12}))
r1 = impact_chains.compute_chains(R, R, files=["a.css", "b.css"])
r2 = impact_chains.compute_chains(R, R, files=["src/biz.py"])
chk(r1["tier"] == "L1" and r1["legacy_no_chains"] is True, "旧项目两个小样式文件应 L1：%s" % r1)
chk(r2["tier"] == "L3" and "emit-chains" in r2["reason"], "旧项目业务文件应回退 L3 并提示 emit-chains：%s" % r2["reason"])
for f in ("page.html", "icon.svg"):
    r = impact_chains.compute_chains(R, R, files=[f])
    chk(r["tier"] == "L3" and "emit-chains" in r["reason"], "旧项目改一个 %s 应回退 L3：%s" % (f, r["reason"]))
r = impact_chains.compute_chains(R, R, files=["a.css", "b.css", "c.css", "d.css"])
chk(r["tier"] == "L3" and "emit-chains" in r["reason"], "旧项目改 4 个 css 超过小范围应回退 L3：%s" % r["reason"])
r = impact_chains.compute_chains(R, R, files=["a.css", "b.scss"])
chk(r["tier"] == "L1", "旧项目两个样式文件仍应 L1：%s" % r["reason"])
w(".factory/impact.json", json.dumps({"max_incremental_files": 12, "leaf_ui_paths": ["ui/*.html", "ui/*.svg"]}))
for f in ("ui/page.html", "ui/icon.svg"):
    r = impact_chains.compute_chains(R, R, files=[f])
    chk(r["tier"] == "L1", "旧项目显式 leaf_ui_paths 里的 %s 才算叶、应 L1：%s" % (f, r["reason"]))
w(".factory/impact.json", orig)
# 6. 纯文档；graph 双接缝；force/extra_signals 单调只升不降
r = impact_chains.compute_chains(R, R, files=["docs/guide.md"])
chk(r["tier"] == "L1" and r["doc_only"] is True, "纯文档应 L1")
g = {"provider": "none", "fresh": False}
chk(r["graph"] == g and impact.compute_plan(R, R, base="HEAD").get("graph") == g, "graph 槽位缺失或不是默认值")
base_l1 = impact_chains.compute_chains(R, R, files=leaf_files)["tier"]
chk(base_l1 == "L1", "升档用例前提应是 L1")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"non_leaf_callers": ["app"]})["tier"] == "L2", "L1+non_leaf_callers 应升 L2")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"uncovered_files": ["src/pay/deploy.sh"]})["tier"] == "L2", "L1+链路内未覆盖文件应升 L2")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"uncovered_files": ["docs/guide.md"]})["tier"] == "L1", "纯文档未覆盖文件不该升档")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"uncovered_files": ["scripts/x.sh"]})["tier"] == "L3", "L1+盲区未覆盖文件应升 L3")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"cross_tier_files": ["src/pay/upstream.py"]})["tier"] == "L2", "L1+链路内跨层文件应升 L2")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"cross_tier_files": ["src/other.py"]})["tier"] == "L3", "盲区跨层文件应升 L3")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"cross_tier_files": ["src/core.py"]})["tier"] == "L3", "cross_tier 命中核心应升 L3")
chk(impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"cross_repo_hits": ["peer:src/pay"]})["tier"] == "L3", "L1+cross_repo_hits 应升 L3")
for sig in ([], "bad", {"non_leaf_callers": 123}, {"non_leaf_callers": {"a": 1}}, {"non_leaf_callers": ["ok", 1]}):
    r = impact_chains.compute_chains(R, R, files=leaf_files, extra_signals=sig)
    chk(r["tier"] == "L3" and "extra_signals 形状不对" in r["reason"], "非法 extra_signals 应 fail-closed 升 L3：sig=%r result=%s" % (sig, json.dumps(r, ensure_ascii=False)))
r = impact_chains.compute_chains(R, R, files=leaf_files, extra_signals={"non_leaf_callers": None, "future_signal": "ok"})
chk(r["tier"] == "L1", "null/字符串形状合法的 extra_signals 不应误升档：%s" % json.dumps(r, ensure_ascii=False))
for sig in (None, {}, {"non_leaf_callers": []}, {"non_leaf_callers": ["x"], "cross_repo_hits": []}):
    r = impact_chains.compute_chains(R, R, files=["src/core.py"], extra_signals=sig)
    chk(r["tier"] == "L3", "静态 L3 传入 extra_signals 绝不降档：%s" % json.dumps(r, ensure_ascii=False))
chk(impact_chains.compute_chains(R, R, files=leaf_files, force_tier="L2")["tier"] == "L2", "force L2 应升 L2")
chk(impact_chains.compute_chains(R, R, files=leaf_files, force_tier="L3")["tier"] == "L3", "force L3 应升 L3")
chk(impact_chains.compute_chains(R, R, files=["src/pay/upstream.py"], force_tier="L1")["tier"] == "L2", "force L1 不许降档")
# 7. CLI：chains --json 合法、摘要出口 0；emit-chains 合法且不覆写配置
with open(os.path.join(R, "ui", "a.css"), "a", encoding="utf-8") as f: f.write("/* x */\n")
run("git", "add", "ui/a.css", cwd=R); run("git", "commit", "-qm", "ui", cwd=R)
p = subprocess.run([sys.executable, os.path.join(H, "scripts", "impact.py"), "chains", "--root", R, "--wt", R, "--base", "HEAD~1", "--json"], capture_output=True, text=True, timeout=20)
chk(p.returncode == 0 and json.loads(p.stdout)["tier"] == "L1", "chains --json 出口不对：rc=%s out=%s err=%s" % (p.returncode, p.stdout[:200], p.stderr[:200]))
p = subprocess.run([sys.executable, os.path.join(H, "scripts", "impact.py"), "chains", "--root", R, "--wt", R, "--base", "HEAD~1"], capture_output=True, text=True, timeout=20)
chk(p.returncode == 0 and "档位：L1" in p.stdout, "chains 摘要出口不对：%s" % p.stdout[:200])
before = open(os.path.join(R, ".factory", "impact.json"), encoding="utf-8").read()
p = subprocess.run([sys.executable, os.path.join(H, "scripts", "impact.py"), "emit-chains", "--root", R], capture_output=True, text=True, timeout=20)
skel = json.loads(p.stdout) if p.returncode == 0 else {}
after = open(os.path.join(R, ".factory", "impact.json"), encoding="utf-8").read()
skel_leaf = skel.get("leaf_ui_paths") or []
chk(p.returncode == 0 and "leaf_ui_paths" in skel and "max_incremental_chains" in skel and isinstance(skel.get("chains"), list) and before == after,
    "emit-chains 出口或不覆写不对：rc=%s err=%s" % (p.returncode, p.stderr[:200]))
chk(any(impact.match("site/top.css", x) for x in skel_leaf) and any(impact.match("site/deep/top.css", x) for x in skel_leaf) and "site/*.css" in skel_leaf and "site/**/*.css" in skel_leaf,
    "emit-chains 的 leaf_ui_paths 要同时能配顶层和嵌套目录：%s" % skel_leaf)
print("impact-chains ok")
PYCHAINS
r=$?; [ $r = 0 ] || cat "$T/chains.out"; ok "分级链路影响面：L1/L2/L3 自动定档、契约同仓/跨仓联动、盲区与坏配置 Fail-Closed、旧项目兼容、graph 双接缝、extra_signals 只升不降、CLI 出口" $r

# 13. CodeGraph 接影响面与 #157 升档（scripts/impact.py、scripts/impact_chains.py；本地假 provider，不联网）：
#     graph_tests 严格并集且不进 baseline；FAC_CODEGRAPH=off/0/false/no 零调用短路并留降级原因；
#     图谱异常/超时吞掉回退原增量结果；compute_chains 入边反证与命中链路只升档不降档、空图谱不降档、图谱写回 out["graph"]；
#     假 provider 严格照 scripts/codegraph.py affected()/impact() 的真信封出数（affected() 没有“受影响文件”这种键）：
#     covered_files/cross_tier_files/callers("路径::符号"、{"file": ...}) 经规则与 derive 推导，tests() 映射成节名并入；
#     uncovered_files 里规则/推导都不管的文件（deploy/config.yml）回退 full 并点名；FAC_CODEGRAPH_AUTO_INIT 未设时 auto_init 为 False（没授权的隔离 FAC_HOME）；
#     本机有有效的 codegraph-configured（全局授权）后未设/空串/auto 都是 True，明写 off/0 仍是 False，mcp_installed: false 不算授权；
#     compute_chains 传四键 extra_signals：波及路径命中链路升 L2 并并入地图断言，命中盲区/核心/跨平台/链路超限升 L3 且写 blind_files
#     （负向核对：撤掉真键解析或 uncovered_files 回退则新用例红；恢复后全绿）
#     进入前先换上隔离的空 FAC_HOME：下面“未设时应为 False”“换回没授权的隔离 FAC_HOME”两组靠它成立，不认宿主机 ~/.config/factory/codegraph-configured 的全局授权
#     （*_BIN 不在这里隔：授权那组要靠文件里的 bin: 或 PATH 上的 codegraph 解析出 CLI 才算授权；图谱四个函数整块都是替身，真 CLI 不会被调到）
mkdir -p "$T/cgwire-home"
FAC_HOME="$T/cgwire-home" python3 - "$H" "$T/cgwire" > "$T/cgwire.out" 2>&1 <<'PYCGWIRE'
import json, os, subprocess, sys, tempfile
H, BASE = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import impact, impact_chains, codegraph

def chk(cond, msg):
    if not cond:
        raise SystemExit("没过：" + msg)

def run(*a, cwd=None):
    p = subprocess.run(list(a), cwd=cwd, capture_output=True, text=True, timeout=20)
    if p.returncode != 0:
        raise SystemExit("命令没过 {}：{}".format(a, p.stderr[-400:]))
    return p.stdout.strip()

os.makedirs(BASE, exist_ok=True)
T = tempfile.mkdtemp(prefix="cgwire-", dir=BASE)
R = os.path.join(T, "r"); os.makedirs(R)
def w(rel, text):
    p = os.path.join(R, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f: f.write(text)
CFG = {
    "core_full_paths": ["src/core.py"],
    "cross_platform_paths": ["src/win*"],
    "max_incremental_files": 12,
    "leaf_ui_paths": ["ui/*.css"],
    "max_incremental_chains": 2,
    "rules": [
        {"paths": ["src/a.py"], "tests": ["sec1"], "features": ["features/a.md"]},
        {"paths": ["src/g.py"], "tests": ["sec2"], "features": []},
        {"paths": ["deploy/**"], "tests": ["sec3"], "features": []}
    ],
    "chains": [
        {"id": "pay-ui", "paths": ["src/pay/**"], "contracts": ["contract://pay"], "maps": ["features/pay.md"],
         "assertions": [{"cli_exec": "pay-test"}]},
        {"id": "pay-api", "paths": ["src/api/**"], "contracts": ["contract://pay"], "maps": ["features/api.md"],
         "assertions": ["api-check"]},
        {"id": "search", "paths": ["src/search/**"], "contracts": [], "maps": ["features/search.md"],
         "assertions": ["search-test"]}
    ],
    "incremental_cmd": "bash scripts/selfcheck.sh --only {tests}"
}
w(".gitignore", "_tmp/\n")
w(".factory/config", "FAC_BASE=main\n")
w(".factory/impact.json", json.dumps(CFG, ensure_ascii=False, sort_keys=True) + "\n")
for rel in ("src/a.py", "src/g.py", "src/core.py", "src/pay/x.py", "src/api/x.py", "src/search/x.py", "src/win32.py", "ui/a.css", "docs/guide.md"):
    w(rel, "x\n")
w("scripts/selfcheck.sh", "#!/usr/bin/env bash\nexit 0\n")
tab = chr(9)
w("scripts/selfcheck/common.sh", "sc_shards() {" + chr(10) + '  "1' + tab + 'sec1.sh' + tab + '1"' + chr(10) + '  "2' + tab + 'sec2.sh' + tab + '1"' + chr(10) + '  "3' + tab + 'sec3.sh' + tab + '1"' + chr(10) + "}" + chr(10))
for s in ("sec1", "sec2", "sec3"):
    w("scripts/selfcheck/%s.sh" % s, "#!/usr/bin/env bash\nexit 0\n")
run("git", "init", "-q", cwd=R); run("git", "config", "user.name", "t", cwd=R); run("git", "config", "user.email", "t@x", cwd=R)
run("git", "add", "-A", cwd=R); run("git", "commit", "-qm", "init", cwd=R); run("git", "branch", "-M", "main", cwd=R)
WT = os.path.join(T, "wt")
run("git", "worktree", "add", "-q", "-b", "factory/cg", WT, "main", cwd=R)
with open(os.path.join(WT, "src/a.py"), "w", encoding="utf-8") as f: f.write("a = 2\n")
run("git", "add", "src/a.py", cwd=WT); run("git", "commit", "-qm", "chg", cwd=WT)

orig = (codegraph.status, codegraph.ensure_worktree_index, codegraph.affected, codegraph.impact)
def none(): return {"provider": "none", "fresh": False, "complete": False, "degraded_reason": "无可用后端"}
def envelope(**kw):   # scripts/codegraph.py affected() 的真信封：只有这些键
    return dict({"schema": 1, "provider": "codegraph", "ok": True, "fresh": True, "complete": True, "degraded_reason": "", "elapsed_ms": 1,
                 "indexed_head": "a" * 40, "target_head": "a" * 40, "covered_files": [], "uncovered_files": [], "tests": [],
                 "cross_tier_files": [], "callers": [], "symbols": [], "cached": False}, **kw)
def impact_envelope(**kw):   # scripts/codegraph.py impact() 的真信封
    return dict({"schema": 1, "provider": "codegraph", "ok": True, "fresh": True, "complete": True, "degraded_reason": "", "elapsed_ms": 1,
                 "indexed_head": "a" * 40, "target_head": "a" * 40, "covered_files": [], "uncovered_files": [], "nodes": [],
                 "non_leaf_callers": [], "cross_repo_hits": [], "edges": [], "cached": False}, **kw)
state = {"provider": "codegraph", "aff": envelope(), "imp": impact_envelope(), "raise": "", "calls": []}
def fake_status(root, wt=None, *, timeout_s=3.0, env=None):
    state["calls"].append(("status", timeout_s, env))
    if state["raise"] == "status": raise TimeoutError("status timed out")
    return none() if state["provider"] == "none" else {"provider": "codegraph", "fresh": True, "complete": True, "degraded_reason": ""}
def fake_ensure(root, wt, *, timeout_s=5.0, auto_init=False, env=None):
    state["calls"].append(("ensure", auto_init, env))
    if state["raise"] == "ensure": raise RuntimeError("ensure boom")
    return {"provider": "codegraph", "fresh": True, "complete": True, "degraded_reason": ""}
def fake_affected(root, wt, base_ref=None, *, timeout_s=5.0, env=None):
    state["calls"].append(("affected", base_ref, env))
    if state["raise"] == "affected": raise TimeoutError("affected timed out")
    return none() if state["provider"] == "none" else dict(state["aff"])
def fake_impact(root, targets, *, depth=2, repos=(), wt=None, timeout_s=5.0, env=None):
    state["calls"].append(("impact", list(targets), depth))
    if state["raise"] == "impact": raise TimeoutError("impact timed out")
    return none() if state["provider"] == "none" else dict(state["imp"])
codegraph.status, codegraph.ensure_worktree_index, codegraph.affected, codegraph.impact = fake_status, fake_ensure, fake_affected, fake_impact
os.environ.pop("FAC_CODEGRAPH", None)
os.environ.pop("FAC_CODEGRAPH_TIMEOUT_S", None)
os.environ.pop("FAC_CODEGRAPH_AUTO_INIT", None)
plan = lambda: impact.compute_plan(R, WT, base="main")
chains = lambda sig=None, files=["ui/a.css"]: impact_chains.compute_chains(R, WT, files=files, extra_signals=sig)
show = lambda r: json.dumps(r, ensure_ascii=False)

# 1. 真信封形状：covered_files 经既有规则推导出 graph_tests，严格并集、不进 baseline；配置的 timeout 真传下去；
#    FAC_CODEGRAPH_AUTO_INIT 未设、off、auto 时传给 ensure_worktree_index 的 auto_init 都是 False，明写 on/1/true/yes 才是 True
state.update({"provider": "codegraph", "aff": envelope(covered_files=["src/g.py"]), "raise": ""}); state["calls"].clear()
os.environ["FAC_CODEGRAPH_TIMEOUT_S"] = "2.5"
p = plan()
chk(p["mode"] == "incremental" and p["baseline_tests"] == ["sec1"] and p["tests"] == ["sec1", "sec2"] and p["graph_tests"] == ["sec2"],
    "图谱并集不对：%s" % show(p))
chk(p["graph"]["provider"] == "codegraph" and p["graph"]["fresh"] is True, "plan graph 元数据不对：%s" % p["graph"])
chk(("status", 2.5, None) in state["calls"] and ("ensure", False, None) in state["calls"] and ("affected", "main", None) in state["calls"],
    "图谱调用参数不对：%s" % state["calls"])
os.environ.pop("FAC_CODEGRAPH_TIMEOUT_S")
for v, exp in (("on", True), ("1", True), ("true", True), ("yes", True), ("off", False), ("auto", False)):
    os.environ["FAC_CODEGRAPH_AUTO_INIT"] = v; state["calls"].clear(); plan()
    chk(("ensure", exp, None) in state["calls"], "FAC_CODEGRAPH_AUTO_INIT=%s 时 auto_init 应为 %s：%s" % (v, exp, state["calls"]))
os.environ.pop("FAC_CODEGRAPH_AUTO_INIT"); state["calls"].clear(); plan()
chk(("ensure", False, None) in state["calls"], "FAC_CODEGRAPH_AUTO_INIT 未设时 auto_init 应为 False：%s" % state["calls"])
# v0.17：本机全局授权（有效的 <FAC_HOME>/codegraph-configured：mcp_installed: true + 绝对路径可执行的 bin）后，没设/空串/auto 都自动允许 auto_init=True，
#    明写 off/0 仍是 False；mcp_installed 不是 true 的不算授权；换回没授权的隔离 FAC_HOME 立刻回 False（负向核对：impact.py 改回只认 ON_LIKE，下面授权那组红）
_auth, _bin_dir = os.path.join(T, "auth-home"), os.path.join(T, "fakebin")
os.makedirs(_auth, exist_ok=True); os.makedirs(_bin_dir, exist_ok=True)
with open(os.path.join(_bin_dir, "codegraph"), "w", encoding="utf-8") as f: f.write("#!/bin/sh\nexit 0\n")
os.chmod(os.path.join(_bin_dir, "codegraph"), 0o755)
def _auth_file(mcp):
    with open(os.path.join(_auth, "codegraph-configured"), "w", encoding="utf-8") as f:
        f.write("configured_at: 2026-01-01T00:00:00Z\nscope: global\nmcp_installed: %s\nbin: %s\n" % (mcp, os.path.join(_bin_dir, "codegraph")))
_old_home = os.environ.get("FAC_HOME")
try:
    _auth_file("true"); os.environ["FAC_HOME"] = _auth
    for v, exp in ((None, True), ("", True), ("auto", True), ("on", True), ("off", False), ("OFF", False), ("0", False)):
        if v is None: os.environ.pop("FAC_CODEGRAPH_AUTO_INIT", None)
        else: os.environ["FAC_CODEGRAPH_AUTO_INIT"] = v
        state["calls"].clear(); plan()
        chk(("ensure", exp, None) in state["calls"], "全局授权后 FAC_CODEGRAPH_AUTO_INIT=%r 时 auto_init 应为 %s：%s" % (v, exp, state["calls"]))
    os.environ.pop("FAC_CODEGRAPH_AUTO_INIT")
    _auth_file("false"); state["calls"].clear(); plan()
    chk(("ensure", False, None) in state["calls"], "mcp_installed: false 不算授权，未设时应为 False：%s" % state["calls"])
finally:
    os.environ.pop("FAC_CODEGRAPH_AUTO_INIT", None)
    if _old_home is None: os.environ.pop("FAC_HOME", None)
    else: os.environ["FAC_HOME"] = _old_home
state["calls"].clear(); plan()
chk(("ensure", False, None) in state["calls"], "换回没授权的隔离 FAC_HOME 后未设时应为 False：%s" % state["calls"])
state["aff"] = envelope(covered_files=["src/a.py"], cross_tier_files=["src/g.py:12 btn"],
                        callers=["src/g.py::btn", {"file": "src/g.py", "symbol": "btn"}], tests=["scripts/selfcheck/sec2.sh", "sec3", "common", "nosuch"])
p = plan()
chk(p["mode"] == "incremental" and p["tests"] == ["sec1", "sec2", "sec3"] and p["baseline_tests"] == ["sec1"] and p["graph_tests"] == ["sec2", "sec3"],
    "cross_tier_files/callers(tests) 要按真键取到并并集，辅助脚本和不存在的节不要：%s" % show(p))
# 2. uncovered_files：规则/推导都不管的 deploy/config.yml → 回退 full 并点名，graph 元数据保留；规则管到的照旧增量
cfg0 = open(os.path.join(R, ".factory", "impact.json"), encoding="utf-8").read()
badcfg = json.loads(cfg0); badcfg["rules"] = [r for r in badcfg["rules"] if r["paths"] != ["deploy/**"]]
w(".factory/impact.json", json.dumps(badcfg, ensure_ascii=False) + "\n")
state["aff"] = envelope(covered_files=["src/a.py"], uncovered_files=["deploy/config.yml"]); p = plan()
chk(p["mode"] == "full" and "图谱未覆盖文件 deploy/config.yml" in p["reason"] and p["graph"]["provider"] == "codegraph" and p["graph"]["fresh"] is True,
    "没人管的未覆盖文件要回退 full 并点名、留 graph 元数据：%s" % show(p))
w(".factory/impact.json", cfg0)
p = plan()
chk(p["mode"] == "incremental" and p["tests"] == ["sec1"] and "未覆盖" not in p["reason"], "规则管到的未覆盖文件不该回退：%s" % show(p))
# 图谱新增未知自检节名：回退全量
badcfg = json.loads(cfg0); badcfg["rules"].append({"paths": ["src/u.py"], "tests": ["nosuch"], "features": []})
w(".factory/impact.json", json.dumps(badcfg, ensure_ascii=False) + "\n")
state["aff"] = envelope(covered_files=["src/u.py"]); p = plan()
chk(p["mode"] == "full" and "nosuch" in p["reason"], "未知自检节名要回退全量：%s" % show(p))
w(".factory/impact.json", cfg0)
# 3. FAC_CODEGRAPH=off/0/false/no 零子进程短路、降级原因准确；未覆盖文件再多也不查图谱、不回退
for offv in ("off", "0", "false", "no"):
    os.environ["FAC_CODEGRAPH"] = offv; state["calls"].clear()
    state["aff"] = envelope(uncovered_files=["deploy/config.yml"]); p = plan()
    chk(p["mode"] == "incremental" and p["tests"] == ["sec1"] and p["graph_tests"] == []
        and p["graph"] == {"provider": "none", "fresh": False, "degraded_reason": "FAC_CODEGRAPH=off"} and not state["calls"],
        "FAC_CODEGRAPH=%s 没短路：%s calls=%s" % (offv, p["graph"], state["calls"]))
    r = chains()
    chk(r["tier"] == "L1" and r["graph"] == {"provider": "none", "fresh": False, "degraded_reason": "FAC_CODEGRAPH=off"} and not state["calls"],
        "FAC_CODEGRAPH=%s 时 chains 没短路：%s calls=%s" % (offv, r["graph"], state["calls"]))
os.environ.pop("FAC_CODEGRAPH")
# 4. 图谱异常/超时无损降级：回退原增量结果、记录原因、不崩
for where in ("status", "ensure", "affected"):
    state.update({"provider": "codegraph", "aff": envelope(covered_files=["src/g.py"]), "raise": where}); state["calls"].clear()
    p = plan()
    chk(p["mode"] == "incremental" and p["tests"] == ["sec1"] and p["graph_tests"] == [] and p["graph"]["degraded_reason"],
        "%s 异常没无损降级：%s" % (where, show(p)))
    r = chains()
    chk(r["tier"] == "L1" and r["graph"].get("degraded_reason"), "%s 异常时 chains 没降级：%s" % (where, r))
state["raise"] = ""
# 5. compute_chains 吃四键 extra_signals（build_extra_signals 的形状）：命中链路并入地图断言升 L2；盲区/核心/跨平台/链路超限升 L3 并写 blind_files；
#    非纯文档、非 leaf 的未覆盖文件不许判 L1；空图谱绝不降档
G = {"provider": "codegraph", "fresh": True, "degraded_reason": ""}
r = chains({"non_leaf_callers": ["src/pay/x.py:10 btn"], "graph": G})
chk(r["tier"] == "L2" and "features/pay.md" in r["maps"] and r["graph"]["provider"] == "codegraph", "L1+链路内非叶调用者应升 L2：%s" % show(r))
r = chains({"non_leaf_callers": ["src/pay/x.py:10 btn"]}, files=["docs/guide.md"])
chk(r["tier"] == "L2" and r["doc_only"] is True, "doc_only L1+链路内非叶调用者应升 L2：%s" % show(r))
r = chains({"non_leaf_callers": ["src/pay/x.py:12 f"], "callers": ["src/pay/x.py::btn"]})
ids = [c["id"] for c in r["chains"]]
chk(r["tier"] == "L2" and ids == ["pay-ui", "pay-api"] and "features/pay.md" in r["maps"] and "features/api.md" in r["maps"]
    and {"cli_exec": "pay-test"} in r["assertions"] and "api-check" in r["assertions"],
    "图谱波及命中成品链路要并入链路/地图/断言并升 L2：%s" % show(r))
for sig, why in (({"non_leaf_callers": ["src/core.py:1 f"]}, "核心"), ({"cross_tier_files": ["src/win32.py"]}, "跨平台"),
                 ({"callers": ["src/unknown.py:3 btn"]}, "盲区"), ({"non_leaf_callers": ["src/pay/x.py:1 f", "src/search/x.py:1 f"]}, "超链路数")):
    r = chains(sig)
    chk(r["tier"] == "L3", "图谱波及%s 应升 L3：%s" % (why, show(r)))
r = chains({"callers": ["src/unknown.py:3 btn"]})
chk(r["tier"] == "L3" and "src/unknown.py" in r["blind_files"] and "盲区" in r["reason"], "入边命中盲区文件要升 L3 并写进 blind_files：%s" % show(r))
r = chains({"non_leaf_callers": ["src/core.py:1 f"]})
chk(r["tier"] == "L3" and "src/core.py" in r["blind_files"] and "核心" in r["reason"], "波及命中核心文件要升 L3 并写进 blind_files：%s" % show(r))
r = chains({"uncovered_files": ["deploy/config.yml"]})
chk(r["tier"] == "L3" and "deploy/config.yml" in r["blind_files"], "盲区未覆盖文件应升 L3 并写进 blind_files：%s" % show(r))
r = chains({"uncovered_files": ["src/pay/deploy.sh"]})
chk(r["tier"] == "L2" and "pay-ui" in [c["id"] for c in r["chains"]], "链路内未覆盖文件至少升 L2 并并入链路：%s" % show(r))
r = chains({"uncovered_files": ["docs/guide.md"]})
chk(r["tier"] == "L1", "纯文档未覆盖文件不该升档：%s" % show(r))
r = chains({"non_leaf_callers": ["app"]})
chk(r["tier"] == "L2", "单个符号名的非叶调用者至少升 L2：%s" % show(r))
r = chains(files=["src/pay/x.py"], sig={"callers": ["src/core.py:1 f"]})
chk(r["tier"] == "L3", "L2+图谱核心文件应升 L3：%s" % show(r))
E = {"non_leaf_callers": [], "cross_tier_files": [], "cross_repo_hits": [], "uncovered_files": [], "callers": [], "graph": {"provider": "none", "fresh": False}}
for files_, exp, why in ((["src/core.py"], "L3", "空图谱不降 L3"), (["src/pay/x.py"], "L2", "空图谱不降 L2"), (["ui/a.css"], "L1", "空图谱保持 L1")):
    r = chains(E, files=files_)
    chk(r["tier"] == exp, "%s：%s" % (why, show(r)))
r = chains({"non_leaf_callers": ["ok", 1]})
chk(r["tier"] == "L3" and "extra_signals 形状不对" in r["reason"], "非法 extra_signals 应 fail-closed L3：%s" % show(r))
# 6. extra_signals 为 None 时按需查图谱（status→ensure→affected→impact），真信封经 build_extra_signals 取四键，callers 兼容 "路径::符号" 与 {"file": ...}；
#    auto_init 未设为 False
state.update({"provider": "codegraph", "aff": envelope(covered_files=["ui/a.css"], callers=["src/pay/x.py::btn", {"file": "src/api/x.py", "symbol": "b"}]),
              "imp": impact_envelope(non_leaf_callers=[{"path": "src/api/x.py", "line": 4, "symbol": "btn"}]), "raise": ""}); state["calls"].clear()
r = chains()
chk(r["tier"] == "L2" and "features/pay.md" in r["maps"] and "features/api.md" in r["maps"] and r["graph"]["provider"] == "codegraph",
    "自动查图谱没并入信号：%s" % show(r))
chk(all(any(c[0] == k for c in state["calls"]) for k in ("status", "ensure", "affected", "impact")) and ("ensure", False, None) in state["calls"],
    "自动查图谱调用不全或 auto_init 不为 False：%s" % state["calls"])
state["aff"] = envelope(covered_files=["ui/a.css"], callers=["src/nowhere.py::btn"]); state["imp"] = impact_envelope()
r = chains()
chk(r["tier"] == "L3" and "src/nowhere.py" in r["blind_files"], "自动查图谱：入边命中盲区文件要升 L3 并写进 blind_files：%s" % show(r))
codegraph.status, codegraph.ensure_worktree_index, codegraph.affected, codegraph.impact = orig
print("codegraph impact ok")
print("codegraph impact ok")
PYCGWIRE
r=$?; [ $r = 0 ] || cat "$T/cgwire.out"; ok "CodeGraph 接影响面与 #157 升档：真信封键名出 graph_tests 单调并集、未覆盖文件回退全量、auto_init 缺省关、关闭零调用短路、异常超时无损降级、波及路径命中链路/盲区只升不降、自动查图谱（print 见上）" $r
