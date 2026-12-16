#!/usr/bin/env bash
# GitHub 中转（给场所插件的 driver 调，也能手动跑）。有的场所不是主控机把代码推过去，而是那边自己去 origin 拉代码（插件 meta 写 needs_origin=yes）；
# origin 在公司内部代码平台上时那边没有凭据、拉不到代码，活派过去白占一个位。中转把要派的那一支推到用户自己 GitHub 账号下的一个私有仓库，
# 那边从这儿拉、把结果推回这儿，用完删分支。
# 缺省关、用户同意才开：
#   有效授权只有一个判断（places.py 的 relay_grant，fac plan 也问它）：policy 里 relay-github=yes，这一行带着开它那一次的时间，policy.ack 里有一行对得上的原话和时间。
#   开：fac resources --grant relay-github=yes --relay-ack <用户同意时说的话>——原话和时间记进 ~/.config/factory/policy.ack；不带原话写不进去，会打出警告
#   （全文在 scripts/places.py 的 RELAY_WHY）。手工写的 yes、旧的 policy.ack 都不算。关：fac resources --grant relay-github=no，随时；再开要新原话。
#   push、ensure 每次都先核：有效授权；gh 查到的中转仓真是当前登录账号自己的（组织账号暂不支持）、PRIVATE、不是 fork。查不到、有一样不对，一律拒绝，不推。
#   push 只推这一条分支：不带标签、不跑钩子、不读项目自己的 git 配置（push.*、remote.*、url.*.insteadOf 都不算数），全局配置把地址换到别处的拒绝；推完用 ls-remote 核一遍自己名下只多了这一条，多了的删掉并报错。
# 中转仓：origin 在 github.com 上就是 origin 自己；否则 FAC_RELAY_REPO（只能是自己账号下的），缺省 <gh 的登录账号>/fac-relay。地址、名字都以 gh 查到的为准（改名、转移过也对）
# 动作：
#   url                              打出中转仓地址（不带用户名口令）
#   check                            一站式依赖与 GitHub 权限体检：逐项查 gh 安装、登录、repo 权限，项目 origin 类型，有效授权和候选私有中转仓状态；都就绪退出 0，缺东西退出 1 并列出修复命令
#   resolve                          给 needs_origin=yes 场所插件 driver 的统一入口：origin 已在 GitHub 上输出 mode=origin + 脱敏 URL + 空前缀；否则校验授权，没有中转仓就建私有仓（带默认分支），输出 mode=relay + URL + 项目前缀
#   ensure                           中转仓没有就用 gh 建一个私有的（带 README 生成默认分支，临时分支才能干净删掉）；已经有了、或 origin 本来就在 GitHub 上：只核不放。打出一行中转仓地址
#   push <本地提交> <分支> [--force]  推到中转仓的 <项目前缀>/<分支>，打出一行“<中转仓里的分支> <提交号>”。--force 只许用在自己项目前缀下的这一条
#   fetch <分支> [--force]           把中转仓的 <项目前缀>/<分支> 取到本地 refs/fac/relay/<分支>，打出一行“<本地引用> <提交号>”。不看授权：关了以后也要能把那边推回来的东西取走
#   drop <分支>…                     删中转仓里这个项目的这几条分支，只删 <项目前缀>/ 前缀下的；已经不在的说一声算成功，删不掉说出来、退出非 0。不看授权
#   stale                            给 fac health 用：有效授权在时列出这个项目在中转仓还剩几条分支、最老多少天（按分支头那个提交的时间），满 3 天提醒清掉；没开不出声
# 项目前缀 <项目名>-<散列>：名字只留字母数字点横线下划线（一个都不剩、或是当不了分支名的用 proj-<散列>），散列取项目根真实路径的前 8 位，一律加——名字清洗后撞在一起的
#   两个项目也不会互相覆盖、取错、删错。分支名先过 git check-ref-format。
# 任何输出不打凭据：地址里带的用户名口令一律抹掉，git、gh 的报错也先抹再打；不让 git、gh 交互式问口令。
# 中转仓走 http、https 时只认 gh 的登录态（credential.helper 只留 gh auth git-credential）；origin 自己带着凭据的，照它的用。
# 环境变量：FAC_PROJECT_ROOT（项目根，缺省当前仓库的根）、FAC_PROJECT（项目名，缺省根目录名）、FAC_RELAY_REPO（中转仓，owner/repo 或 repo；也可以写在
#   ~/.config/factory/config）、FAC_RELAY_TIMEOUT（一条 gh、git 几秒没返回算失败，缺省 60，1 到 86400 的整数；没设环境变量时读 ~/.config/factory/config）。
set -u
# 文件所在目录的真路径：文件本身是软链接就逐级解开。不用 readlink -f：旧 macOS 没有
rdir() { local p="$1" d r n=0; while [ -L "$p" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$p")" && pwd -P)" || break; r="$(readlink "$p")" || break
  case "$r" in /*) p="$r";; *) p="$d/$r";; esac; n=$((n+1)); done; cd "$(dirname "$p")" && pwd -P; }
HERE="$(rdir "$0")"
CFG="${FAC_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/factory}"
command -v timeout >/dev/null 2>&1 || export PATH="$HERE/compat:$PATH"
act="${1:-help}"
case "$act" in help|-h|--help) sed -n '2,/^set -u$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0;; esac
shift
export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1
WD="$(mktemp -d)"; trap 'rm -rf "$WD"' EXIT   # git、gh 的报错先落在这儿，抹掉口令再打；退出就删
mkdir "$WD/nohooks"   # 推的时候 core.hooksPath 指到这个空目录：pre-push 这些钩子一个都不跑
say() { if [ "$act" = stale ]; then printf '%s\n' "$*"; else printf '%s\n' "$*" >&2; fi; }   # stale 的结果给 fac health 原样列出，走标准输出
die() { say "中转：$*"; exit 1; }
# 地址里的用户名口令抹掉：https://用户:口令@主机/… → https://主机/…
redact() { sed -E 's#://[^/@ ]+@#://#g; s#([Hh][Tt][Tt][Pp][Ss]?://[^[:space:]?#]+)[?#][^[:space:]]*#\1#g'; }
# 一条 gh、git 最多 FAC_RELAY_TIMEOUT 秒，到点退出 124 当失败。只许 1 到 86400 的整数：0 会被 timeout 当成不限时，负数、小数让它退 125
if [ -n "${FAC_RELAY_TIMEOUT:-}" ]; then T_RELAY="$FAC_RELAY_TIMEOUT"; T_SHOW="$FAC_RELAY_TIMEOUT"
else
  T_RELAY="$(grep -m1 '^FAC_RELAY_TIMEOUT=' "$CFG/config" 2>/dev/null | cut -d= -f2- | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  T_SHOW="${T_RELAY:-空}"
  [ -n "$T_RELAY" ] || T_RELAY=60
fi
case "$T_RELAY" in *[!0-9]*|'') say "超时变量不合法：FAC_RELAY_TIMEOUT=${T_SHOW}。要 1 到 86400 的整数（秒），空着用默认值 60"; exit 2;; esac
if [ "$T_RELAY" -lt 1 ] || [ "$T_RELAY" -gt 86400 ]; then say "超时变量不合法：FAC_RELAY_TIMEOUT=${T_RELAY}。要 1 到 86400 的整数（秒），空着用默认值 60"; exit 2; fi
g() { timeout "$T_RELAY" "$@"; }
twhy() { if [ "$1" = 124 ]; then printf '%s 秒内没返回（超时）' "$T_RELAY"; else printf '退出 %s' "$1"; fi; }
command -v python3 >/dev/null 2>&1 || die "缺 python3"
# 规矩只有一份，在 places.py、placing.py 里：授权有没有效（relay_grant）、origin 在哪算 GitHub、地址里的 owner/repo、项目前缀怎么算，这里只问，不另写
ask() { python3 -c "$1" "$HERE" "${@:2}" 2>"$WD/perr"; }
granted() {   # 有效授权有没有（判断只在 places.relay_grant）：设 G_OK=yes|no、G_WHY=缺了什么。问不到按没有算
  G_OK=no; G_WHY=""
  { IFS= read -r G_OK; IFS= read -r G_WHY; } < <(ask 'import sys; sys.path.insert(0, sys.argv[1]); import places
ok, why = places.relay_grant(); print("yes" if ok else "no"); print(why)')
  [ "$G_OK" = yes ] && return 0
  [ -n "$G_WHY" ] || G_WHY="问不到授权状态（places.py 跑不起来）"
  return 1
}
py_kind() { ask 'import sys; sys.path.insert(0, sys.argv[1]); import placing; print(placing.origin_kind(sys.argv[2]))' "$1"; }
py_slug() { ask 'import sys; sys.path.insert(0, sys.argv[1]); import placing; print(placing.github_slug(sys.argv[2]))' "$1"; }
py_pref() { ask 'import sys; sys.path.insert(0, sys.argv[1]); import placing; print(placing.relay_prefix(sys.argv[2], sys.argv[3]))' "$1" "$2"; }
# 最老那条分支隔了多少天（GitHub 给的时间是 2026-12-15T03:00:00Z 这样的，取到秒）
py_days() { python3 -c 'import calendar,sys,time; t = calendar.timegm(time.strptime(sys.argv[1][:19], "%Y-%m-%dT%H:%M:%S")); print(max(0, int((time.time() - t) // 86400)))' "$1"; }

ROOT="${FAC_PROJECT_ROOT:-}"
[ -n "$ROOT" ] || ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "不在 git 仓库里。在项目里跑，或用 FAC_PROJECT_ROOT 指定项目根"
P="$(py_pref "$ROOT" "${FAC_PROJECT:-$(basename "$ROOT")}")" || die "项目前缀算不出来"
[ -n "$P" ] || die "项目前缀算不出来"
origin="$(git -C "$ROOT" remote get-url origin 2>/dev/null || true)"
kind="$(py_kind "$origin")" || die "origin 在哪判不了"
SLUG="" URL="" LOGIN="" OWNER="" NAME="" VIS="" FORK="" RC=0
# 连中转仓的 git 一律从这个临时空仓发：对象库借项目的，配置不读项目的。项目自己的 .git/config 写一句 url.<别处>.insteadOf，
# 显式给的地址也会被换成别处，代码推到别人那儿、推完的核对也在别人那儿过；http.proxy、remote.* 这些同理
unset GIT_DIR GIT_COMMON_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT GIT_CONFIG
ISO="$WD/iso.git"; GITC=(--git-dir="$ISO")
gpath() { local p; p="$(git -C "$ROOT" rev-parse --git-path "$1")" || return 1; case "$p" in /*) printf '%s' "$p";; *) printf '%s/%s' "$(cd "$ROOT" && pwd -P)" "$p";; esac; }
fmt="$(git -C "$ROOT" rev-parse --show-object-format 2>/dev/null || true)"; case "$fmt" in sha256) fmt=--object-format=sha256;; *) fmt="";; esac
git init -q --bare --template= ${fmt:+"$fmt"} "$ISO" 2>/dev/null && mkdir -p "$ISO/objects/info" && gpath objects > "$ISO/objects/info/alternates" || die "临时仓建不起来"
shf="$(gpath shallow)"; [ ! -f "$shf" ] || cp "$shf" "$ISO/shallow"
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

relay_slug() {   # 中转仓的候选 owner/repo：origin 在 github.com 上就是 origin；FAC_RELAY_REPO 没写 owner 的用 gh 的登录账号补上，都没写就是 <登录账号>/fac-relay。真实的是哪个，lookup 问 gh
  local r
  if [ "$kind" = github ]; then
    SLUG="$(py_slug "$origin")"; [ -n "$SLUG" ] || die "origin 的地址里认不出 owner/repo：$(printf '%s' "$origin" | redact)"
    return 0
  fi
  r="${FAC_RELAY_REPO:-}"
  [ -n "$r" ] || r="$(grep -m1 '^FAC_RELAY_REPO=' "$CFG/config" 2>/dev/null | cut -d= -f2- | tr -d '\r')"
  r="$(printf '%s' "$r" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  case "$r" in
    *://*|*@*) die "FAC_RELAY_REPO 只写 owner/repo 或 repo，不写地址，更别带令牌";;
    */*) SLUG="$r";;
    *) gh_login || die "gh 没登录，问不到登录账号，定不了中转仓（$(tail -n 1 "$WD/err" | redact)）。先 gh auth login，或用 FAC_RELAY_REPO 写全 owner/repo"; SLUG="$LOGIN/${r:-fac-relay}";;
  esac
}
gh_login() { LOGIN="$(g gh api user -q .login 2>"$WD/err")"; RC=$?; [ "$RC" = 0 ] && [ -n "$LOGIN" ] || { say "问不到 gh 的登录账号（$(twhy "$RC")）$(tail -n 1 "$WD/err" | redact)。不动"; return 1; }; }
lookup() {   # 问 gh 中转仓的真相（改名、转移过以后以 gh 说的为准）：真实 owner、名字、可见性、是不是 fork、地址 → SLUG、URL、OWNER、VIS、FORK。查不到返回 1
  g gh repo view "$SLUG" --json name,nameWithOwner,owner,visibility,isFork,url >"$WD/info" 2>"$WD/err"; RC=$?
  [ "$RC" = 0 ] || return 1
  ask 'import json,sys
d = json.load(open(sys.argv[2])); o = d.get("owner") or {}
print("|".join([o.get("login") or "", d.get("name") or "", d.get("visibility") or "", "yes" if d.get("isFork") else "no", d.get("url") or ""]))' "$WD/info" >"$WD/info.tsv" 2>/dev/null || return 1
  IFS='|' read -r OWNER NAME VIS FORK URL < "$WD/info.tsv"
  [ -n "$OWNER" ] && [ -n "$NAME" ] && [ -n "$URL" ] || return 1
  SLUG="$OWNER/$NAME"
  case "$URL" in http://*|https://*) GITC+=(-c credential.helper= -c 'credential.helper=!gh auth git-credential');; esac   # 走 http、https 的只认 gh 的登录态
}
not_found_err() { grep -qiE 'HTTP 404|404: Not Found|Could not resolve to a Repository' "$WD/err" 2>/dev/null; }   # 明确是仓库不存在，不是 5xx/超时/网络/权限异常
relay_url() { lookup || die "查不到中转仓 ${SLUG}（$(twhy "$RC")）$(tail -n 1 "$WD/err" | redact)。先 relay.sh ensure，或看 gh 登录了没有"; same_place; }
same_place() {   # 全局 git 配置里的 insteadOf、pushInsteadOf 也会换地址：换成 ssh 这类、还是同一个仓库的放行，换到别处的不动
  local u k s
  for k in insteadOf pushInsteadOf; do
    git "${GITC[@]}" config --remove-section remote.relay 2>/dev/null || :; git "${GITC[@]}" config remote.relay.url "$URL"
    if [ "$k" = insteadOf ]; then u="$(git "${GITC[@]}" remote get-url relay 2>/dev/null)"; else u="$(git "${GITC[@]}" remote get-url --push relay 2>/dev/null)"; fi
    [ "$u" = "$URL" ] && continue
    s="$(py_slug "$u")"; [ -n "$s" ] && [ "$(lower "$s")" = "$(lower "$SLUG")" ] && continue
    die "git 配置里的 $k 把中转仓的地址换到了别处（$(printf '%s' "$u" | redact)），不动。删掉那条配置再来"
  done
}
repo_ok() {   # 中转仓靠不靠得住：gh 查到的真实 owner 就是当前登录账号（组织账号暂不支持）、PRIVATE、不是 fork。靠不住说出来
  relay_url || return 1
  gh_login || return 1
  if [ "$(lower "$OWNER")" != "$(lower "$LOGIN")" ]; then
    if [ "$(g gh api "users/$OWNER" -q .type 2>/dev/null)" = Organization ]; then say "中转仓 ${SLUG} 在组织 ${OWNER} 名下：组织账号的中转暂不支持，不动。用你自己账号下的私有仓库（FAC_RELAY_REPO=${LOGIN}/<仓库名>）"
    else say "中转仓 $SLUG 在 $OWNER 名下，不是当前 gh 登录账号 $LOGIN 的，不动"; fi
    return 1
  fi
  [ "$FORK" = no ] || { say "中转仓 $SLUG 是个 fork，不当中转仓，不动"; return 1; }
  [ "$VIS" = PRIVATE ] || { say "中转仓 $SLUG 不是私有仓库（gh 查到是 ${VIS}），不动"; return 1; }
}
gitr() { timeout "$T_RELAY" git "${GITC[@]}" "$@"; }
# 推的时候只认这一条 refspec：git 配置里的 push.* 一律盖掉（followTags、autoSetupRemote、recurseSubmodules、gpgSign、negotiate），钩子目录指到空目录
GITP=(-c push.followTags=false -c push.autoSetupRemote=false -c push.recurseSubmodules=no -c push.gpgSign=false -c push.negotiate=false -c core.hooksPath="$WD/nohooks")
lsr() {   # 中转仓里自己名下的分支和所有标签，一行“<引用> <提交号>”，写进 $WD/lsr（带 ^{} 的是注释过的标签指向的提交，不是引用，不算）
  gitr ls-remote "$URL" "refs/heads/$P/*" "refs/tags/*" >"$WD/lsraw" 2>"$WD/err"; RC=$?
  [ "$RC" = 0 ] || return 1
  awk -v p="refs/heads/$P/" '{ if (index($2, p) == 1 || index($2, "refs/tags/") == 1) print $2, $1 }' "$WD/lsraw" | sort > "$WD/lsr"
}
# 闸：push、ensure 每次都过。第一样有效授权；第二样中转仓真是当前登录账号自己的、私有、不是 fork
gate() {
  granted || { say "没开 GitHub 中转（${G_WHY}），不动。要用得先问用户，再 fac resources --grant relay-github=yes --relay-ack <用户同意时说的话>"; return 1; }
  repo_ok
}
ref_for() { printf 'refs/heads/%s/%s' "$P" "$1"; }
check_ref() {   # 只认自己项目前缀下的、git 认可的分支名
  case "$1" in "refs/heads/$P/"*) ;; *) die "不是自己项目前缀下的分支：$1";; esac
  git check-ref-format "$1" 2>/dev/null || die "分支名不能用：$2"
}
gitfail() {   # git 没成：把它的话抹掉口令打出来（最后几行），再说清哪一步、为什么
  redact < "$WD/err" | tail -n 5 | sed 's/^/  /' > "$WD/tail"
  if [ "$act" = stale ]; then cat "$WD/tail"; else cat "$WD/tail" >&2; fi
  if [ -n "${3:-}" ]; then die "$1（$(twhy "$2")）：$3"; else die "$1（$(twhy "$2")）"; fi
}

case "$act" in
url)
  relay_slug; relay_url; printf '%s\n' "$(printf '%s' "$URL" | redact)";;
ensure)
  granted || { say "没开 GitHub 中转（${G_WHY}），不动。要用得先问用户，再 fac resources --grant relay-github=yes --relay-ack <用户同意时说的话>"; exit 1; }
  relay_slug
  if [ "$kind" = github ]; then relay_url; repo_ok || exit 1; say "origin 本来就在 GitHub 上，不用另建中转仓"
  elif lookup; then relay_url; repo_ok || exit 1; say "中转仓已经有了"
  elif not_found_err; then
    # 建以前先核名字：只许建在当前登录账号自己名下（组织账号暂不支持），别人的、组织的建不了也不去试
    case "$SLUG" in */*) ;; *) gh_login || exit 1; SLUG="$LOGIN/${SLUG:-fac-relay}";; esac
    gh_login || exit 1
    [ "$(lower "${SLUG%%/*}")" = "$(lower "$LOGIN")" ] || die "中转仓只能建在当前 gh 登录账号 ${LOGIN} 自己名下，FAC_RELAY_REPO 给的是 ${SLUG}；组织账号的中转暂不支持"
    g gh repo create "$SLUG" --private --add-readme --description 'fac 中转：派活用的分支，用完就删' >"$WD/out" 2>"$WD/err" </dev/null; rc=$?
    [ "$rc" = 0 ] || { redact < "$WD/err" | tail -n 5 >&2; die "建不了中转仓 ${SLUG}（$(twhy "$rc")）"; }
    relay_url; repo_ok || exit 1; say "建好了私有中转仓"
  else
    die "查不到中转仓 ${SLUG}（$(twhy "$RC")）$(tail -n 1 "$WD/err" | redact)。不是 404，先确认网络和 gh 服务正常，不盲目建仓"
  fi
  printf '%s\n' "$(printf '%s' "$URL" | redact)";;
check)
  fail=0
  say "GitHub 中转体检："
  if command -v gh >/dev/null 2>&1; then
    say "  gh：已安装"
    g gh auth status >"$WD/auth" 2>&1; arc=$?
    if [ "$arc" = 0 ]; then
      say "  gh 登录：已登录"
      if grep -q 'Token scopes:' "$WD/auth"; then
        if grep 'Token scopes:' "$WD/auth" | grep -qE "'repo'|(^|[^[:alnum:]_:])repo([^[:alnum:]_:]|$)"; then
          say "  Token 权限：包含 repo"
          scope_ok=1
        else
          say "  Token 权限：缺少 repo（请跑 gh auth refresh -s repo，否则无法自动建私有中转仓）"
          scope_ok=0; fail=1
        fi
      else
        say "  Token 权限：未列出 scopes（细粒度令牌），请确认具备私有仓创建与读写权限"
        scope_ok=1
      fi
      gh_ready=1
    else
      say "  gh 登录：未登录（请跑 gh auth login -s repo）"
      gh_ready=0; scope_ok=0; fail=1
    fi
  else
    say "  gh：未安装（先装：brew install gh，或看 https://cli.github.com/ ，再跑 gh auth login -s repo）"
    gh_ready=0; scope_ok=0; fail=1
  fi
  if [ "$kind" = github ]; then
    slug="$(py_slug "$origin")"
    if [ -z "$slug" ]; then
      say "  项目 origin：在 GitHub 上，但地址缺少 owner/repo，无法识别仓库"
      fail=1
    else
      say "  项目 origin：已在 GitHub，无需中转"
      exit 0
    fi
  fi
  if granted; then
    say "  中转授权：已开启"
  else
    say "  中转授权：未开启（${G_WHY}）。需要时先问用户，再跑 fac resources --grant relay-github=yes --relay-ack \"<用户同意时说的话>\""
    fail=1
  fi
  if [ "$gh_ready" = 1 ] && [ "$scope_ok" = 1 ]; then
    gh_login || { say "  中转仓：问不到登录账号，先修好 gh 登录"; fail=1; }
    if [ -n "${LOGIN:-}" ]; then
      r="${FAC_RELAY_REPO:-}"
      [ -n "$r" ] || r="$(grep -m1 '^FAC_RELAY_REPO=' "$CFG/config" 2>/dev/null | cut -d= -f2- | tr -d '\r')"
      r="$(printf '%s' "$r" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
      case "$r" in
        *://*|*@*) say "  中转仓：FAC_RELAY_REPO 只写 owner/repo 或 repo，不写地址和令牌"; fail=1;;
        */*) SLUG="$r";;
        *) SLUG="$LOGIN/${r:-fac-relay}";;
      esac
      if [ -n "${SLUG:-}" ]; then
        if lookup; then
          if repo_ok; then say "  中转仓 ${SLUG}：已存在且合规（私有、不是 fork、在当前登录账号名下）"
          else say "  中转仓 ${SLUG}：不合规，按上面提示处理（或换一个自己的私有仓库 FAC_RELAY_REPO=${LOGIN}/<仓库名>）"; fail=1; fi
        elif not_found_err; then
          if [ "$(lower "${SLUG%%/*}")" = "$(lower "$LOGIN")" ]; then
            say "  中转仓 ${SLUG}：尚未创建，将在首次 ensure/resolve 时通过 GitHub API 自动新建私有仓（自带默认分支）"
          else
            say "  中转仓 ${SLUG}：不在当前 gh 登录账号自己名下，建不了；用 ${LOGIN}/<仓库名>"; fail=1
          fi
        else
          say "  中转仓 ${SLUG}：查询失败（$(twhy "$RC")）$(tail -n 1 "$WD/err" | redact)。不是仓库不存在，先确认网络和 gh 服务正常"; fail=1
        fi
      fi
    fi
  else
    say "  中转仓：先修好 gh 安装、登录和 repo 权限，再看候选中转仓状态"
  fi
  if [ "$fail" = 0 ]; then say " 全部就绪：可直接用 GitHub 中转"; exit 0; fi
  say " 还有没就绪的，按上面提示修："
  say "  - 装 gh：brew install gh（macOS）或 https://cli.github.com/ （Linux）"
  say "  - 首次授权：gh auth login -s repo；已登录缺权限：gh auth refresh -s repo"
  say "  - 开中转授权（先问用户）：fac resources --grant relay-github=yes --relay-ack \"<用户同意时说的话>\""
  exit 1;;
resolve)
  if [ "$kind" = github ]; then
    SLUG="$(py_slug "$origin")" || die "origin 在哪判不了"
    [ -n "$SLUG" ] || die "origin 的地址里认不出 owner/repo：$(printf '%s' "$origin" | redact)"
    printf 'mode=origin\nurl=%s\nprefix=\n' "$(printf '%s' "$origin" | redact)"; exit 0
  fi
  granted || { say "没开 GitHub 中转（${G_WHY}），不动。要用得先问用户，再 fac resources --grant relay-github=yes --relay-ack <用户同意时说的话>"; exit 1; }
  relay_slug
  if lookup; then relay_url; repo_ok || exit 1
  elif not_found_err; then
    case "$SLUG" in */*) ;; *) gh_login || exit 1; SLUG="$LOGIN/${SLUG:-fac-relay}";; esac
    gh_login || exit 1
    [ "$(lower "${SLUG%%/*}")" = "$(lower "$LOGIN")" ] || die "中转仓只能建在当前 gh 登录账号 ${LOGIN} 自己名下，FAC_RELAY_REPO 给的是 ${SLUG}；组织账号的中转暂不支持"
    g gh repo create "$SLUG" --private --add-readme --description 'fac 中转：派活用的分支，用完就删' >"$WD/out" 2>"$WD/err" </dev/null; rc=$?
    [ "$rc" = 0 ] || { redact < "$WD/err" | tail -n 5 >&2; die "建不了中转仓 ${SLUG}（$(twhy "$rc")）"; }
    relay_url; repo_ok || exit 1
  else
    die "查不到中转仓 ${SLUG}（$(twhy "$RC")）$(tail -n 1 "$WD/err" | redact)。不是 404，先确认网络和 gh 服务正常，不盲目建仓"
  fi
  printf 'mode=relay\nurl=%s\nprefix=%s\n' "$(printf '%s' "$URL" | redact)" "$P";;
push)
  [ $# -ge 2 ] && [ $# -le 3 ] || die "用法：relay.sh push <本地提交> <分支> [--force]"
  force=""; if [ -n "${3:-}" ]; then [ "$3" = --force ] || die "push 只认 --force"; force=+; fi   # --force 只加在这一条的前面，不波及别的引用
  ref="$(ref_for "$2")"; check_ref "$ref" "$2"
  sha="$(git -C "$ROOT" rev-parse --verify --quiet "$1^{commit}")" || die "本地没有这个提交：$1"
  [ ! -f "$ISO/shallow" ] || die "这个仓库是浅克隆，GitHub 不收浅克隆推的分支。先补全历史：git fetch --unshallow"
  relay_slug; gate || exit 1
  lsr || gitfail "推以前列不出中转仓 ${SLUG} 里自己名下的分支" "$RC" ""; cp "$WD/lsr" "$WD/before"
  gitr "${GITP[@]}" push --no-verify --no-follow-tags "$URL" "$force$sha:$ref" >"$WD/out" 2>"$WD/err"; RC=$?
  [ "$RC" = 0 ] || gitfail "没推上去" "$RC" "$ref"
  # 推完核一遍：自己名下（这个前缀下的分支和所有标签）只许多出这一条、指向就是这个提交；多出来的删掉并报错
  lsr || gitfail "推完列不出中转仓 ${SLUG} 里自己名下的分支，核不了" "$RC" ""
  extra="$(awk -v me="$ref $sha" 'NR == FNR { old[$0] = 1; next } $0 != me && !($0 in old)' "$WD/before" "$WD/lsr")"
  [ -z "$extra" ] || { refs="$(printf '%s\n' "$extra" | awk '{ print $1 }')"; gitr "${GITP[@]}" push --no-verify --no-follow-tags "$URL" --delete $refs >/dev/null 2>&1; rc=$?
    if [ "$rc" = 0 ]; then how=已删掉; else how=没删掉; say "多出来的没删掉，自己删：$(printf '%s' "$refs" | tr '\n' ' ')"; fi
    die "推完核对：中转仓 ${SLUG} 自己名下多出了不该有的引用（${how}）：$(printf '%s' "$refs" | tr '\n' ' ')"; }
  awk -v me="$ref $sha" '$0 == me { f = 1 } END { exit f ? 0 : 1 }' "$WD/lsr" || die "推完核对：中转仓 ${SLUG} 里 $ref 不是 $sha"
  printf '%s %s\n' "$ref" "$sha";;
fetch)
  [ $# -ge 1 ] && [ $# -le 2 ] || die "用法：relay.sh fetch <分支> [--force]"
  force=""; if [ -n "${2:-}" ]; then [ "$2" = --force ] || die "fetch 只认 --force"; force=-f; fi
  ref="$(ref_for "$1")"; check_ref "$ref" "$1"; dst="refs/fac/relay/$1"
  git check-ref-format "$dst" 2>/dev/null || die "分支名不能用：$1"
  relay_slug; relay_url
  gitr fetch --no-tags "$URL" "+$ref:refs/heads/got" >"$WD/out" 2>"$WD/err"; RC=$?
  [ "$RC" = 0 ] || gitfail "没取到" "$RC" "$ref"
  got="$(git "${GITC[@]}" rev-parse refs/heads/got)"
  git -C "$ROOT" fetch -q --no-tags $force "$ISO" "refs/heads/got:$dst" >"$WD/out" 2>"$WD/err"; RC=$?
  [ "$RC" = 0 ] || gitfail "取到了，放不进本地仓库" "$RC" "$dst"
  [ "$(git -C "$ROOT" rev-parse "$dst")" = "$got" ] || die "放进本地的不是取到的那个提交：$dst"
  printf '%s %s\n' "$dst" "$(git -C "$ROOT" rev-parse "$dst")";;
drop)
  [ $# -ge 1 ] || die "用法：relay.sh drop <分支>…"
  refs=""; for b in "$@"; do r="$(ref_for "$b")"; check_ref "$r" "$b"; refs="${refs:+$refs }$r"; done
  relay_slug; relay_url
  lsr || gitfail "连不上中转仓 ${SLUG}，没删" "$RC" ""
  del=""; gone=""
  for r in $refs; do
    if awk -v r="$r" '$1 == r { f = 1 } END { exit f ? 0 : 1 }' "$WD/lsr"; then del="${del:+$del }$r"; else gone="${gone:+$gone }$r"; fi
  done
  [ -z "$gone" ] || say "已经不在了：$gone"
  [ -n "$del" ] || exit 0
  gitr "${GITP[@]}" push --no-verify --no-follow-tags "$URL" --delete $del >"$WD/out" 2>"$WD/err"; RC=$?
  [ "$RC" = 0 ] || gitfail "没删掉" "$RC" "$del"
  say "已删：$del";;
stale)
  granted || exit 0   # 没开不出声
  relay_slug; relay_url
  o="${SLUG%%/*}"; r="${SLUG#*/}"
  # 列全：--paginate 一页一页翻到底（不翻只拿到头 100 条，老的分支排在后面就漏了）
  brs="$(g gh api --paginate "repos/$o/$r/branches?per_page=100" --jq '.[] | .name + " " + .commit.sha' 2>"$WD/err")"; RC=$?
  [ "$RC" = 0 ] || gitfail "中转仓 ${SLUG} 还剩几条分支查不到" "$RC" ""
  mine="$(printf '%s\n' "$brs" | awk -v p="$P/" 'index($1, p) == 1')"
  n="$(printf '%s' "$mine" | grep -c .)"
  [ "$n" -gt 0 ] || { say "中转仓 ${SLUG}：这个项目没有剩分支"; exit 0; }
  oldest=0; got=0; names=""
  while read -r name sha; do
    [ -n "$name" ] || continue
    names="${names:+$names }${name#"$P/"}"
    d="$(g gh api "repos/$o/$r/commits/$sha" --jq .commit.committer.date 2>/dev/null)" || continue
    [ -n "$d" ] || continue
    a="$(py_days "$d")" || continue
    got=1; [ "$a" -le "$oldest" ] || oldest=$a
  done <<<"$mine"
  if [ "$got" = 1 ]; then how="最老的一条分支，头上的提交在 $oldest 天前"; else how="最老多少天查不到"; fi
  say "中转仓 ${SLUG}：这个项目还剩 $n 条分支（$names ），$how"
  [ "$got" = 1 ] && [ "$oldest" -ge 3 ] && say "提醒清掉：中转仓里有满 3 天的分支，用完的删掉：bash $HERE/relay.sh drop $names"
  exit 0;;
*) sed -n '2,/^set -u$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; echo "中转：没有这个动作：$act" >&2; exit 2;;
esac
