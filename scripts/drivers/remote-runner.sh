#!/usr/bin/env bash
# 远程工作区里的工人包装：remote.sh push 拷入，start 后台启动。只读 run.env，不直接和 fac 说话。
set -u
out="$1"
. "$out/run.env"
cd "$HOME/$RW" || { echo 2 > "$out/rc"; exit 2; }
export PATH="$HOME/.local/bin:$PATH"
for d in "$HOME"/fac/tools/*/bin; do [ -d "$d" ] && PATH="$d:$PATH"; done
export FAC_WORKER_ROLE FAC_DEVIN_MODEL FAC_ZCODE_MODEL FAC_ZCODE_MODE FAC_PI_PROVIDER FAC_PI_MODEL FAC_AGY_MODEL FAC_CODEX_MODEL
bash "$HOME/$KIT/engine" "$HOME/$RW" "$out/brief.run.md" "$out/o" "$TMO"
wrc=$?
printf '%s\n' "$wrc" > "$out/rc"
git push -q -f origin "HEAD:refs/heads/$BRANCH" || echo $? > "$out/push.rc"
exit "$wrc"
