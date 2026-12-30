#!/usr/bin/env bash
# Input: update [stable|beta] | channel <stable|beta> | notice | version。Output: 升级本 skill，或一行新版提醒。Pos: 由 fac 和 npx 安装脚本调用；只连本仓库的 origin。
set -u
URL="https://github.com/DwDestiny/agent-factory.git"
# 本文件所在的 skill 根目录的真路径：自己是软链接就逐级解开，目录里的软链接交给 cd 和 pwd -P。不用 readlink -f：旧 macOS 没有
_self() { local p="$0" d r n=0; while [ -L "$p" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$p")" && pwd -P)" || break; r="$(readlink "$p")" || break
  case "$r" in /*) p="$r";; *) p="$d/$r";; esac; n=$((n+1)); done; cd "$(dirname "$p")/.." && pwd -P; }
main() {
  HERE="$(_self)"; CFG="$(printf %s "${FAC_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/factory}")"
  export GIT_TERMINAL_PROMPT=0; command -v timeout >/dev/null 2>&1 || export PATH="$HERE/scripts/compat:$PATH"
  VER="$(ver)"; CH="${FAC_CHANNEL:-$(conf FAC_CHANNEL)}"; [ "$CH" = beta ] || CH=stable
  case "${1:-version}" in
  version) echo "${VER}（$([ "$CH" = beta ] && echo 测试版 || echo 正式版)通道）" ;;
  channel) setch "${2:-}" ;;
  notice) notice ;;
  update) dr=0; ch=""
    for a in "${@:2}"; do case "$a" in --drain) dr=1;; stable|beta) ch="$a";; *) echo "用法：fac update [stable|beta] [--drain] | fac version" >&2; exit 2;; esac; done
    [ -z "$ch" ] || setch "$ch"; update "$dr" ;;
  *) echo "用法：fac update [stable|beta] [--drain] | fac version" >&2; exit 2 ;;
  esac
}
ver() { sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$HERE/SKILL.md" | head -1; }
conf() { sed -n "s/^$1=//p" "$CFG/config" 2>/dev/null | tail -1; }
setch() { case "$1" in stable|beta) ;; *) echo "通道只有 stable（正式版）和 beta（测试版）" >&2; exit 2;; esac
  mkdir -p "$CFG"; touch "$CFG/config"; [ -z "$(tail -c1 "$CFG/config")" ] || echo >> "$CFG/config"
  grep -v '^FAC_CHANNEL=' "$CFG/config" > "$CFG/config.tmp" 2>/dev/null || true; mv "$CFG/config.tmp" "$CFG/config"; echo "FAC_CHANNEL=$1" >> "$CFG/config"; CH="$1"; }
# 从小到大排：0.6.0-beta.2 小于 0.6.0
order() { sed 's/-beta/~beta/' | sort -V | sed 's/~beta/-beta/'; }
newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | order | tail -1)" = "$1" ]; }
latest() { timeout "${1:-30}" git ls-remote --tags --refs "$(copied && echo "$URL" || git -C "$HERE" remote get-url origin)" 2>/dev/null | sed 's#.*refs/tags/v##' | grep -E "^[0-9]+\.[0-9]+\.[0-9]+$([ "$CH" = beta ] && echo '(-beta\.[0-9]+)?')\$" | order | tail -1; }
# 开发用的检出：自己用 git 管，不自动切版本
dev() { [ "$(conf FAC_DEV)" = on ]; }
# 用 npx skills add 装的：只有文件，没有 git，由那个工具更新
copied() { [ ! -e "$HERE/.git" ]; }
SKU="npx skills update factory -g"
# 后台 drain 失败的原因存进这个文件，下次 fac health（走 notice）或 fac update 说出来、说完删掉
drainfail_log() { echo "$CFG/update-drain.log"; }
drainfail_say() { local f; f="$(drainfail_log)"; [ -s "$f" ] || return 0
  echo "上次后台自动更新没成："; sed 's/^/  /' "$f"; rm -f "$f"; }
# 调度室在不在跑：没开就别说“已暂停派新活”——没开什么都没暂停
disp_alive() { python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import dispatch; sys.exit(0 if dispatch.dispatch_alive() else 1)' "$HERE/scripts" 2>/dev/null; }
notice() { # 一天最多联网一次，连不上就算了
  [ "${FAC_UPDATE_CHECK:-$(conf FAC_UPDATE_CHECK)}" = off ] && return 0; local c new
  drainfail_say
  if dev; then devnotice; return 0; fi
  c="$CFG/latest-$CH"; mkdir -p "$CFG"
  [ -n "$(find "$c" -mmin -1440 2>/dev/null)" ] || latest 8 > "$c"
  new="$(cat "$c")"; [ -n "$new" ] && newer "$new" "$VER" || return 0
  if [ "${FAC_AUTO_UPDATE:-$(conf FAC_AUTO_UPDATE)}" = on ] && ! copied; then
    if busy; then
      # 常驻调度室开着时几乎总有活：走同一条 drain，放后台等（不挡 health）；已经在等的不再起一个
      pause_active || {
        if disp_alive; then echo "工厂有新版 ${new}：已暂停派新活，在跑的干完后台更新（最多等 $(( ($(drain_secs) + 59) / 60 )) 分钟，到点没空就不更新）"
        else echo "工厂有新版 ${new}：在跑的干完后台更新（最多等 $(( ($(drain_secs) + 59) / 60 )) 分钟，到点没空就不更新）。调度室没开，谈不上暂停派新活"; fi
        ( o="$(bash "$HERE/scripts/update.sh" update --drain 2>&1)"; a=$?
          [ "$a" = 0 ] || printf '# %s 后台 drain 退出 %s\n%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$a" "$o" > "$(drainfail_log)" ) & }
    else update; fi
  else echo "工厂有新版 ${new}（现在 ${VER}）。告诉用户，点头后跑 $(copied && echo "$SKU" || echo fac update)"; fi; }
# drain 最长等多少秒：FAC_UPDATE_DRAIN_S 可改，缺省 2 小时
drain_secs() { local s="${FAC_UPDATE_DRAIN_S:-7200}"; case "$s" in ''|*[!0-9]*) s=7200;; esac; echo "$s"; }
# 暂停标记一行 “<pid> <启动时间标识> <原因>”：调度室有它只收结果不派新活。写它的进程没了标记不算——
# drain 中途被杀也不留死标记（调度室那边的判断在 scripts/dispatch.py 的 pause_reason）
pause_mark() {
  mkdir -p "$CFG/dispatch"; local ps0
  ps0="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import placing; print(placing.process_start(int(sys.argv[2])))' "$HERE/scripts" "$$" 2>/dev/null)"
  printf '%s %s %s\n' "$$" "$ps0" "fac update --drain：暂停派新活，等在跑的做完" > "$CFG/dispatch/pause.tmp" && mv "$CFG/dispatch/pause.tmp" "$CFG/dispatch/pause"
}
pause_unmark() { local mp rest; read -r mp rest 2>/dev/null < "$CFG/dispatch/pause" || return 0
  [ "$mp" = "$$" ] && rm -f "$CFG/dispatch/pause"; }   # 只撤自己写的
pause_active() { local mp ps0 rest; read -r mp ps0 rest 2>/dev/null < "$CFG/dispatch/pause" || return 1
  case "$mp" in ''|*[!0-9]*) return 1;; esac
  python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import placing; sys.exit(0 if placing.process_alive(int(sys.argv[2]), sys.argv[3]) else 1)' "$HERE/scripts" "$mp" "$ps0" 2>/dev/null; }
drain_wait() { local end
  pause_mark
  if disp_alive; then echo "已暂停派新活（调度室只收结果），等在跑的活做完，最多 $(( ($(drain_secs) + 59) / 60 )) 分钟" >&2
  else echo "等在跑的活做完，最多 $(( ($(drain_secs) + 59) / 60 )) 分钟（调度室没开，派新活本来就没人在派）" >&2; fi
  end=$(( $(date +%s) + $(drain_secs) ))
  while busy; do
    [ "$(date +%s)" -lt "$end" ] || { pause_unmark; return 1; }
    sleep 5
  done; }
busy() { local p; for p in "$CFG"/running/*; do [ -f "$p" ] || continue; ps -p "${p##*/}" -o args= 2>/dev/null | grep -q 'fac run ' && return 0; rm -f "$p"; done
  [ -n "$(systemctl --user list-units --type=scope --state=running --no-legend 'fac-*' 2>/dev/null)" ]; }
devnotice() { local b t; b="$(git -C "$HERE" tag -l 'v*' 2>/dev/null | sed 's/^v//' | order | tail -1)"; case "$b" in *-beta.*) ;; *) return 0;; esac
  t="$(git -C "$HERE" log -1 --format=%ct "v$b")"; [ $(( $(date +%s) - t )) -lt 259200 ] || echo "工厂测试版 $b 已经用满 3 天，提醒用户可以转正式版"; }
update() { local new old drain="${1:-0}" adopt_sum=""
  drainfail_say
  dev && { echo "这份是开发用的检出，用 git 更新"; exit 2; }
  copied && { echo "这份是 npx skills 装的，更新用：$SKU"; exit 2; }
  [ -z "$(git -C "$HERE" status --porcelain)" ] || { echo "$HERE 里有你自己改过的东西，没动。先收好再更新：" >&2; git -C "$HERE" status --short >&2; exit 2; }
  new="$(latest)"; [ -n "$new" ] || { echo "连不上仓库，没更新" >&2; exit 1; }
  newer "$new" "$VER" || { echo "已经是最新：$VER"; return 0; }
  if busy; then
    [ "$drain" = 1 ] || { echo "还有工人在跑，等干完再更新（现在 ${VER}，新版 ${new}）。开了调度室的：fac update --drain 暂停派新活、等在跑的做完再更新" >&2; exit 2; }
    drain_wait || { echo "等了 $(( ($(drain_secs) + 59) / 60 )) 分钟还有活在跑，没更新（暂停标记已撤，调度室照常派活）" >&2; exit 2; }
  fi
  old="$(git -C "$HERE" rev-parse HEAD)"
  git -C "$HERE" fetch -q --depth 1 origin "refs/tags/v$new:refs/tags/v$new" && git -C "$HERE" -c advice.detachedHead=false checkout -q --detach "v$new" || { pause_unmark; echo "更新没成，还是 $VER" >&2; exit 1; }
  if [ "$(ver)" = "$new" ] && bash -n "$HERE/scripts/fac" && bash "$HERE/fac" help >/dev/null; then
    bash "$HERE/fac" commands >/dev/null 2>&1; pause_unmark; echo "已更新：$VER → $new"; awk -v v="## $new" 'index($0,v" ")==1||$0==v{p=1;print;next} /^## /{p=0} p' "$HERE/CHANGELOG.md" 2>/dev/null
    echo "开着的会话说一句“重读工厂 skill”才会用上新版；开着调度室的：它发现自己的文件变了会在一轮结束时退出，systemd 会拉起新版"
    if [ -f "$HERE/scripts/adopt.py" ]; then
      adopt_sum="$(FAC_HOME="$CFG" python3 "$HERE/scripts/adopt.py" --summary-all 2>/dev/null || true)"
      if [ -n "$adopt_sum" ]; then
        printf '%s\n' "$adopt_sum"
        case "$adopt_sum" in
          待对齐项目*) echo "进入各项目可执行 fac adopt --patch --dry-run 预览升版体检与安全迁移补丁" ;;
        esac
      fi
    fi
  else git -C "$HERE" -c advice.detachedHead=false checkout -q --detach "$old"; pause_unmark; echo "新版 $new 有问题，已退回 $VER" >&2; exit 1; fi; }
main "$@"; exit
