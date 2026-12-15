#!/usr/bin/env bash
# 远程工作区里的工人包装：remote.sh push 拷入（和 fac-path.sh 一起在 kit 里），start 后台启动。只读 run.env，不直接和 fac 说话。
# run.env 里的 FAC_TMP 是这件活自己的临时目录：建得了、写得了就导出成 TMPDIR 给工人（干完自动清理，见 remote.sh 文件头）。
set -u
out="$1"
. "$out/run.env"
cd "$HOME/$RW" || { echo 2 > "$out/rc"; exit 2; }
. "$HOME/$KIT/fac-path.sh"; fac_path cli   # PATH 怎么补只写在一处（fac-path.sh，kit 里那份）：工具目录按远程自己的 FAC_TOOLS_DIR
command -v timeout >/dev/null 2>&1 || PATH="$HOME/$KIT/compat:$PATH"; export PATH   # macOS 没有 timeout：本机由 fac 起工人以前补了 scripts/compat，远程没有，kit 里带了 compat（push 凑 kit 时拷的）；启动脚本照写的 timeout 才找得到
export FAC_PATH_SH="$HOME/$KIT/fac-path.sh"   # 启动脚本从这儿补它的 PATH，和 --probe 探的时候是同一条
export FAC_WORKER_ROLE FAC_DEVIN_MODEL FAC_ZCODE_MODEL FAC_ZCODE_MODE FAC_PI_PROVIDER FAC_PI_MODEL FAC_AGY_MODEL FAC_CODEX_MODEL FAC_RUN_TOKEN
mkdir -p "$out/o"
# 这件活的临时文件关进自己的目录：FAC_TMP 由 remote.sh start 写在 run.env（~/fac/out/<活名>/tmp，太长时换 /tmp/fac-<uid>/<活名>）。建得了、写得了才导出成 TMPDIR，
# 工人和它的子孙认 TMPDIR 的都落在这里，活结束连目录一起删（散在系统临时目录的，进程被强杀就没人收）。建不了、写不进（工人自己的沙箱把它遮住了之类）
# 就不设，照旧落系统临时目录，这里说一行
if [ -n "${FAC_TMP:-}" ] && mkdir -p "$FAC_TMP" 2>/dev/null && [ -w "$FAC_TMP" ]; then export TMPDIR="$FAC_TMP"
else echo "临时目录 ${FAC_TMP:-（没给）} 建不了或写不进，工人的临时文件照旧落系统临时目录" >&2; fi
snap() { pct="$1"
  { echo "## git status --short"; GIT_OPTIONAL_LOCKS=0 git status --short 2>/dev/null; echo; echo "## git diff --stat"; git diff --stat 2>/dev/null; git diff --cached --stat 2>/dev/null; } > "$out/o/snapshot-$pct.txt"
}
beat() {
  now=$(date +%s)
  ch=$(GIT_OPTIONAL_LOCKS=0 git status --short 2>/dev/null | wc -l | tr -d ' ')
  osz=$(find "$out/o" -type f ! -name 'snapshot-*.txt' -exec cat {} + 2>/dev/null | wc -c | tr -d ' ')   # 输出总字节数：cat 加 wc -c 两边都对，不分 GNU、BSD 的 stat
  head=$(git rev-parse HEAD 2>/dev/null || echo -)
  printf '%s %s %s %s\n' "$now" "$ch" "$osz" "$head" >> "$out/heartbeat"
}
# 心跳每分钟追加一行（时间、工作树改动数、输出大小、HEAD）；半程、七成只写快照，不碰暂存区和 HEAD。
( start=$(date +%s); last=0; s50=0; s70=0
  while :; do
    now=$(date +%s)
    [ "$last" = 0 ] || [ $((now-last)) -ge 60 ] && { beat; last=$now; }
    [ $s50 = 0 ] && [ $((now-start)) -ge $((TMO/2)) ] && { snap 50; s50=1; }
    [ $s70 = 0 ] && [ $((now-start)) -ge $((TMO*7/10)) ] && { snap 70; s70=1; }
    sleep 5
  done ) & hbpid=$!
bash "$HOME/$KIT/engine" "$HOME/$RW" "$out/brief.run.md" "$out/o" "$TMO"
wrc=$?
kill "$hbpid" 2>/dev/null; wait "$hbpid" 2>/dev/null || :
printf '%s\n' "$wrc" > "$out/rc"
git push -q -f origin "HEAD:refs/heads/$BRANCH" || echo $? > "$out/push.rc"
exit "$wrc"
