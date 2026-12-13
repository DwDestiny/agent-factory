#!/usr/bin/env bash
# Devin 云端位驱动。契约（fac run ↔ 七个动作）：
# 输入只用环境变量：FAC_PLACE_CONN/FAC_CLOUD_SLOT=位号或 devin-会话号；FAC_JOB、FAC_WORKTREE、FAC_BRIEF、FAC_OUT、FAC_TMO、FAC_BASE、FAC_PROJECT_ROOT、FAC_ROLE、FAC_SKILL_ROOT。
# push/prepare/start 返回 0 才算这步成功；poll 输出 running、done rc=N 或 missing；pull 取回 cloud/<活名> 分支和报告；destroy 清本驱动状态。
# FAC_PLACE_CONN 两种都认：位号（cloud-slots 第一列）或会话号（第二列 devin-…）；run/wait 是兼容旧接法的组合命令。驱动不写 out/rc、不写 cost.jsonl，fac run 主体统一写。
# 会话号、位号只读 ~/.config/factory/cloud-slots；模型和 guard 只读环境或 ~/.config/factory，不写死。
set -u
act="${1:?动作}"; shift || :
CFG="${FAC_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/factory}"
JOB="${FAC_JOB:-}"; WT="${FAC_WORKTREE:-}"; BRIEF="${FAC_BRIEF:-}"; OUT="${FAC_OUT:-}"
TMO="${FAC_TMO:-3600}"; BASE="${FAC_BASE:-main}"; ROOT="${FAC_PROJECT_ROOT:-${WT:-}}"; ROLE="${FAC_ROLE:-作者}"; SKD="${FAC_SKILL_ROOT:-}"
case "$act" in probe|status|free) ;; *) [ -n "$JOB" ] && [ -n "$WT" ] && [ -n "$BRIEF" ] && [ -n "$OUT" ] || { echo "缺 FAC_JOB/FAC_WORKTREE/FAC_BRIEF/FAC_OUT" >&2; exit 2; };; esac
SL="$CFG/cloud-slots"; STATE="$OUT/cloud-driver"; [ -z "$OUT" ] || mkdir -p "$STATE" 2>/dev/null || :
die() { echo "$*" >&2; exit 2; }
slot_session() {
  local want="${FAC_PLACE_CONN:-${FAC_CLOUD_SLOT:-}}" n sid line
  [ -f "$SL" ] || die "没有云端位登记：$SL"
  case "$want" in
    devin-*) line=$(awk -v s="$want" '$2==s{print; exit}' "$SL") ;;
    '') line=$(grep -v '^#' "$SL" | awk 'NF{print; exit}') ;;
    *) line=$(awk -v n="$want" '$1==n{print; exit}' "$SL") ;;
  esac
  [ -n "$line" ] || die "云端位登记里没有：$want"
  n=$(printf '%s\n' "$line" | awk '{print $1}'); sid=$(printf '%s\n' "$line" | awk '{print $2}')
  printf '%s %s\n' "$n" "$sid"
}
write_prompt() {
  local full="$STATE/brief.cloud.md" url base br
  url=$(git -C "$ROOT" remote get-url origin 2>/dev/null) || die "项目没有 origin"
  base="${FAC_CLOUD_BASE:-$BASE}"
  { printf '%s\n\n' "# 新任务：$JOB（和这个会话里之前的任务无关，按下面的来）"
    printf '%s\n' "## 在云端机器上的做法" \
      "- 代码：git clone $url ~/work/$(basename "$ROOT")（已有就 cd 进去 git fetch origin）；git checkout -B cloud/$JOB origin/$base。" \
      "- 每条改动一个提交（中文说明）。做完后最后再加一个空提交：git commit --allow-empty -m '[cloud-done] $JOB：<一句话结论>'，然后 git push -f origin cloud/$JOB。任务书里说的“不要 push”指别的分支，这个 cloud/$JOB 分支一定要推，主幕僚只从它取结果。" \
      "- 报告全文写进仓库外的 ~/out/$JOB.md，同时把它作为那个空提交的说明正文（git commit --allow-empty -F 文件）。" \
      "- push 失败就把失败原文写进报告并停下，不换别的办法上传。" \
      "- 这台机器上不许安装或登录 claude。"
    echo; cat "$BRIEF"; echo; echo "## 最后再说一遍"
    echo "上面任何“不要 push”都不管 cloud/$JOB：做完一定按开头的做法加 [cloud-done] 空提交并 git push -f origin cloud/$JOB，不推主幕僚就拿不到结果。"
  } > "$full"
  printf '%s\n' "$full"
}
case "$act" in
probe)
  read -r slot sid < <(slot_session); [ -n "$sid" ] || exit 1
  echo "FACPROBE1 type=devin-agent cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok" ;;
push)
  br="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"
  git -C "$WT" push -q -f origin "HEAD:$br" || exit 1
  git -C "$WT" push -q origin ":refs/heads/cloud/$JOB" 2>/dev/null || :   # 同名再派：上一轮的旧结果分支先删掉，免得新活还没做完 poll 就把旧结果当 done
  write_prompt >/dev/null ;;
prepare)
  command -v devin >/dev/null 2>&1 || { echo "缺 devin 命令" >&2; exit 1; } ;;
start)
  read -r slot sid < <(slot_session); full="$STATE/brief.cloud.md"; [ -s "$full" ] || full="$(write_prompt)"
  [ -n "$sid" ] || die "云端位 $slot 没登记会话号"
  if [ -f "$STATE/cli.pid" ] && kill -0 "$(cat "$STATE/cli.pid")" 2>/dev/null; then echo running; exit 0; fi
  args=(--cloud -r "$sid" --permission-mode dangerous)
  [ -n "${FAC_DEVIN_MODEL:-}" ] && args+=(--model "$FAC_DEVIN_MODEL")
  guard="${FAC_DEVIN_GUARD:-$CFG/devin-guard.json}"; [ -f "$guard" ] && args+=(--config "$guard")
  args+=(--prompt-file "$full" -p)
  rm -f "$STATE/stdout.txt" "$STATE/stderr.txt" "$STATE/cli.pid" "$STATE/sent"
  # devin --cloud 启动就看到 stdin EOF 会立刻退出、活其实没发出去；用 fifo 撑住确认窗口，确认后无论它 EOF 退出与否都不按“没发出去”误放。
  fifo="$STATE/stdin.fifo"; rm -f "$fifo"; mkfifo "$fifo"
  hold="${FAC_CLOUD_CLI_HOLD:-120}"
  sleep "$hold" > "$fifo" & holdpid=$!
  timeout $((hold+5)) devin "${args[@]}" < "$fifo" > "$STATE/stdout.txt" 2> "$STATE/stderr.txt" &
  cpid=$!; echo "$cpid" > "$STATE/cli.pid"
  confirm="${FAC_CLOUD_CONFIRM:-8}"; left=$((confirm*5+1))
  while [ "$left" -gt 0 ]; do left=$((left-1))
    zst="$(ps -o stat= -p "$cpid" 2>/dev/null | tr -d ' ')"
    if ! kill -0 "$cpid" 2>/dev/null || [ "${zst#Z}" != "$zst" ]; then
      wait "$cpid" 2>/dev/null; prc=$?; kill "$holdpid" 2>/dev/null || :
      if [ "$prc" = 0 ] && { [ -s "$STATE/stdout.txt" ] || [ -s "$STATE/stderr.txt" ]; }; then : > "$STATE/sent"; echo sent; exit 0; fi
      echo "云端命令立刻返回且没有输出，按没发出去算（rc=$prc）" >&2
      [ -s "$STATE/stderr.txt" ] && tail -5 "$STATE/stderr.txt" >&2
      exit 1
    fi
    sleep 0.2
  done
  # 确认窗口后也让 holder 自然跑满 FAC_CLOUD_CLI_HOLD：提前收掉会把 stdin EOF 重新带给 devin。
  : > "$STATE/sent"; echo sent ;;
poll)
  sha=$(git -C "$ROOT" ls-remote origin "refs/heads/cloud/$JOB" 2>/dev/null | cut -f1)
  [ -n "$sha" ] || { echo running; exit 0; }
  git -C "$ROOT" fetch -q origin "cloud/$JOB" 2>/dev/null || { echo running; exit 0; }
  if git -C "$ROOT" log -1 --format=%s FETCH_HEAD 2>/dev/null | grep -q '^\[cloud-done\]'; then echo "done rc=0"; else echo running; fi ;;
pull)
  mkdir -p "$OUT"
  if git -C "$ROOT" fetch -q origin "cloud/$JOB" 2>/dev/null; then
    git -C "$ROOT" log -1 --format=%B FETCH_HEAD > "$OUT/stdout.txt" 2>/dev/null || :
    # 和远程一致：结果快进并回作者工作树，以后验收、审查拿到的就是新代码；不能快进留在 refs/fac/<活名> 报出来
    if [ -n "$WT" ] && [ -d "$WT" ]; then
      git -C "$WT" fetch -q origin "cloud/$JOB" 2>/dev/null || :
      if ! git -C "$WT" merge -q --ff-only FETCH_HEAD 2>/dev/null; then
        git -C "$WT" update-ref "refs/fac/$JOB" FETCH_HEAD 2>/dev/null || :
        echo "取回的提交不能快进并回作者工作树，留在 refs/fac/$JOB" >&2
      fi
    fi
  fi
  [ -s "$STATE/stdout.txt" ] && cat "$STATE/stdout.txt" >> "$OUT/cloud-cli-stdout.txt"
  [ -s "$STATE/stderr.txt" ] && cat "$STATE/stderr.txt" >> "$OUT/cloud-cli-stderr.txt"
  : ;;
destroy)
  [ -f "$STATE/cli.pid" ] && kill "$(cat "$STATE/cli.pid")" 2>/dev/null || :
  rm -rf "$STATE" ;;
status)
  [ -f "$SL" ] && python3 - "$(cd "$(dirname "$(readlink -f "$0")")" && pwd)/.." "$SL" <<'PYST'
import sys
sys.path.insert(0, sys.argv[1])
try:
    import placing
    busy = set()
    for r in placing.active_leases(placing.read_leases()):
        for k in ("conn", "group", "place"):
            if r.get(k): busy.add(str(r[k]))
except Exception:
    busy = set()
for line in open(sys.argv[2], encoding="utf-8"):
    line = line.strip()
    if not line or line.startswith("#"): continue
    parts = line.split()
    n, sid = parts[0], parts[1] if len(parts) > 1 else ""
    free = " 空闲" if sid not in busy and n not in busy else ""
    print("位 {} {}{}".format(n, sid, free))
PYST
  ;;
run)   # 兼容旧本机接法：push+prepare+start，仍不写 rc/cost
  "$0" push && "$0" prepare && "$0" start ;;
wait)  # 兼容旧本机接法：阻塞到 done，pull 后返回里面的 rc；位置参数位号也认
  [ -z "${2:-}" ] || export FAC_PLACE_CONN="$2"
  maxs="${FAC_TMO:-14400}"; end=$(( $(date +%s) + maxs ))
  while [ "$(date +%s)" -lt "$end" ]; do
    line=$("$0" poll) || exit $?
    case "$line" in done\ rc=*) rc=${line#done rc=}; "$0" pull; exit "$rc";; missing) exit 76;; esac
    sleep "${FAC_DRIVER_POLL:-5}"
  done
  echo "等了 $((maxs/60)) 分钟还没完成：cloud/$JOB" >&2; exit 124 ;;
free) : ;;
*) echo "用法：cloud.sh probe|push|prepare|start|poll|pull|destroy|status|run|wait|free" >&2; exit 2 ;;
esac
