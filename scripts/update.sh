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
  update) [ -z "${2:-}" ] || setch "$2"; update ;;
  *) echo "用法：fac update [stable|beta] | fac version" >&2; exit 2 ;;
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
notice() { # 一天最多联网一次，连不上就算了
  [ "${FAC_UPDATE_CHECK:-$(conf FAC_UPDATE_CHECK)}" = off ] && return 0; local c new
  if dev; then devnotice; return 0; fi
  c="$CFG/latest-$CH"; mkdir -p "$CFG"
  [ -n "$(find "$c" -mmin -1440 2>/dev/null)" ] || latest 8 > "$c"
  new="$(cat "$c")"; [ -n "$new" ] && newer "$new" "$VER" || return 0
  if [ "${FAC_AUTO_UPDATE:-$(conf FAC_AUTO_UPDATE)}" = on ] && ! copied && ! busy; then update
  else echo "工厂有新版 ${new}（现在 ${VER}）。告诉用户，点头后跑 $(copied && echo "$SKU" || echo fac update)"; fi; }
busy() { local p; for p in "$CFG"/running/*; do [ -f "$p" ] || continue; ps -p "${p##*/}" -o args= 2>/dev/null | grep -q 'fac run ' && return 0; rm -f "$p"; done
  [ -n "$(systemctl --user list-units --type=scope --state=running --no-legend 'fac-*' 2>/dev/null)" ]; }
devnotice() { local b t; b="$(git -C "$HERE" tag -l 'v*' 2>/dev/null | sed 's/^v//' | order | tail -1)"; case "$b" in *-beta.*) ;; *) return 0;; esac
  t="$(git -C "$HERE" log -1 --format=%ct "v$b")"; [ $(( $(date +%s) - t )) -lt 259200 ] || echo "工厂测试版 $b 已经用满 3 天，提醒用户可以转正式版"; }
update() { local new old
  dev && { echo "这份是开发用的检出，用 git 更新"; exit 2; }
  copied && { echo "这份是 npx skills 装的，更新用：$SKU"; exit 2; }
  [ -z "$(git -C "$HERE" status --porcelain)" ] || { echo "$HERE 里有你自己改过的东西，没动。先收好再更新：" >&2; git -C "$HERE" status --short >&2; exit 2; }
  new="$(latest)"; [ -n "$new" ] || { echo "连不上仓库，没更新" >&2; exit 1; }
  newer "$new" "$VER" || { echo "已经是最新：$VER"; return 0; }
  busy && { echo "还有工人在跑，等干完再更新（现在 ${VER}，新版 ${new}）" >&2; exit 2; }
  old="$(git -C "$HERE" rev-parse HEAD)"
  git -C "$HERE" fetch -q --depth 1 origin "refs/tags/v$new:refs/tags/v$new" && git -C "$HERE" -c advice.detachedHead=false checkout -q --detach "v$new" || { echo "更新没成，还是 $VER" >&2; exit 1; }
  if [ "$(ver)" = "$new" ] && bash -n "$HERE/scripts/fac" && bash "$HERE/fac" help >/dev/null; then
    bash "$HERE/fac" commands >/dev/null 2>&1; echo "已更新：$VER → $new"; awk -v v="## $new" 'index($0,v" ")==1||$0==v{p=1;print;next} /^## /{p=0} p' "$HERE/CHANGELOG.md" 2>/dev/null
    echo "开着的会话说一句“重读工厂 skill”才会用上新版"
  else git -C "$HERE" -c advice.detachedHead=false checkout -q --detach "$old"; echo "新版 $new 有问题，已退回 $VER" >&2; exit 1; fi; }
main "$@"; exit
