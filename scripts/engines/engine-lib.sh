# 三家工人启动脚本共用的一份。只被 source，不直接执行；bash 3.2 也能跑。
# 配置：~/.config/factory/engines.d/<工人>.env（KEY=VALUE，不当 shell 执行）。键的写法见 README.md。
faceng_selfdir() { local p="$1" d r n=0; while [ -L "$p" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$p")" && pwd -P)" || break; r="$(readlink "$p")" || break
  case "$r" in /*) p="$r";; *) p="$d/$r";; esac; n=$((n+1)); done; cd "$(dirname "$p")" && pwd -P; }
faceng_realp() { local p="${1:-.}" d r n=0
  [ "$p" != / ] || { echo /; return 0; }
  while [ -L "$p" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$p")" && pwd -P)" || return 1; r="$(readlink "$p")" || return 1
    case "$r" in /*) p="$r";; *) p="$d/$r";; esac; n=$((n+1)); done
  d="$(cd "$(dirname "$p")" && pwd -P)" || return 1; printf '%s/%s\n' "${d%/}" "$(basename "$p")"; }
faceng_trim() { printf '%s' "$1" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'; }
faceng_assign() { local q; q=$(printf '%s' "$2" | sed "s/'/'\\\\''/g"); eval "$1='${q}'"; }
faceng_xpath() { case "$1" in "~") echo "$HOME";; "~/"*) echo "$HOME/${1#\~/}";; *) echo "$1";; esac; }

# 会话文件边界：绝对路径、无控制字符和 .. 段、常规文件（读）或可写父目录（存），真实路径落在
# 工作树/输出目录/FAC_HOME/家目录/临时目录/项目目录这些根里；系统敏感目录一律不放。
faceng_session_ok() {   # <路径> <工作树> <输出目录> [file|save]
  local p="$1" wt="${2:-}" out="${3:-}" kind="${4:-file}" orig par tailp pr root base
  [ -n "$p" ] || return 1
  p="$(faceng_xpath "$p")"; orig="$p"
  case "$p" in /*) ;; *) return 1;; esac
  (LC_ALL=C; case "$p" in *[[:cntrl:]]*) exit 1;; esac) || return 1
  case "/$p/" in */../*|*/./*) return 1;; esac
  base="${p##*/}"; par="$(dirname "$p")"; tailp=""
  if [ "$kind" = save ]; then
    [ ! -L "$orig" ] || return 1
    while [ ! -d "$par" ] && [ "$par" != "/" ] && [ -n "$par" ]; do tailp="/${par##*/}${tailp}"; par="$(dirname "$par")"; done
    [ -d "$par" ] || return 1
    pr="$(faceng_realp "$par")" || return 1
    p="${pr%/}${tailp}/${base}"
    [ ! -d "$p" ] || return 1
  else
    [ -d "$par" ] || return 1
    pr="$(faceng_realp "$par")" || return 1
    p="${pr%/}/${base}"
    [ -f "$p" ] && [ ! -L "$orig" ] || return 1
  fi
  case "$p" in /etc|/etc/*|/proc|/proc/*|/sys|/sys/*|/dev|/dev/*|/root|/root/*|*/.ssh|*/.ssh/*|*/.gnupg|*/.gnupg/*) return 1;; esac
  for root in "$wt" "$out" "$(dirname "${wt:-/}")" "$(dirname "${out:-/}")" "${FAC_HOME:-}" "${XDG_CONFIG_HOME:+$XDG_CONFIG_HOME/factory}" "$HOME" "${TMPDIR:-/tmp}" "${FAC_SESSION_ROOT:-}" "$PWD"; do
    [ -n "$root" ] || continue
    root="$(faceng_realp "$root" 2>/dev/null)" || continue
    root="${root%/}"; [ -n "$root" ] || root=/
    case "$p" in "$root"|"$root"/*) return 0;; esac
  done
  return 1
}

faceng_session_target() {   # <输出目录>：本轮会话一律落在可写输出目录的 session.jsonl
  local out="${1:-}" o
  [ -n "$out" ] || return 1
  mkdir -p "$out" 2>/dev/null || return 1
  o="$(cd "$out" 2>/dev/null && pwd -P)" || return 1
  printf '%s/session.jsonl\n' "${o%/}"
}

faceng_session_prepare() {   # <工作树> <输出目录>：复续已有合法会话时安全复制到 $out/session.jsonl；冷启动清掉残留，绝不跟随软链
  local wt="$1" out="$2" dst tmp src
  FACENG_SESSION_TARGET=""
  dst="$(faceng_session_target "$out")" || return 1
  [ ! -L "$dst" ] || return 1
  rm -f "$out/session_path" 2>/dev/null || :
  if [ -n "${FAC_SESSION_FILE:-}" ] && faceng_session_ok "$FAC_SESSION_FILE" "$wt" "$out" file; then
    src="$(faceng_xpath "$FAC_SESSION_FILE")"
    if [ "$src" != "$dst" ]; then
      tmp="$out/.session.copy.$$"
      rm -f "$tmp" 2>/dev/null || :
      [ ! -L "$tmp" ] || return 1
      cat "$src" > "$tmp" 2>/dev/null || { rm -f "$tmp" 2>/dev/null || :; return 1; }
      [ ! -L "$dst" ] || { rm -f "$tmp" 2>/dev/null || :; return 1; }
      mv -f "$tmp" "$dst" 2>/dev/null || { rm -f "$tmp" 2>/dev/null || :; return 1; }
    fi
    FACENG_SESSION_TARGET="$dst"
    return 0
  fi
  if [ -n "${FAC_SESSION_SAVE:-}" ]; then
    [ ! -L "$dst" ] || return 1
    rm -f "$dst" 2>/dev/null || :
    FACENG_SESSION_TARGET="$dst"
    return 0
  fi
  return 1
}

faceng_session_pick_fork() {   # <输出目录>：pi --fork 在 $out/sessions 下产出新会话，成功后挑最新一份复制到 $out/session.jsonl
  local out="$1" dir f newest=""
  dir="$out/sessions"
  [ -d "$dir" ] && [ ! -L "$dir" ] || return 1
  if [ -n "$(faceng_realp "$dir" 2>/dev/null)" ]; then
    case "$(faceng_realp "$dir" 2>/dev/null)/" in "$(faceng_realp "$out" 2>/dev/null)/"*) ;; *) return 1;; esac
  else return 1; fi
  for f in "$dir"/*.jsonl; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    if [ -z "$newest" ] || [ "$f" -nt "$newest" ]; then newest="$f"; fi
  done
  [ -n "$newest" ] || return 1
  local dst="$out/session.jsonl" tmp="$out/.session.fork.$$"
  [ ! -L "$dst" ] || return 1
  rm -f "$tmp" 2>/dev/null || :
  cat "$newest" > "$tmp" 2>/dev/null || { rm -f "$tmp" 2>/dev/null || :; return 1; }
  [ ! -L "$dst" ] || { rm -f "$tmp" 2>/dev/null || :; return 1; }
  mv -f "$tmp" "$dst" 2>/dev/null || { rm -f "$tmp" 2>/dev/null || :; return 1; }
  return 0
}

faceng_session_mode() {   # 本次会话对应的缓存 mode：优先显式 FAC_SESSION_MODE，再按会话参数推
  local sm="${FAC_SESSION_MODE:-}"
  case "$sm" in rework_resume|fork_warm|warm_pool|cold|prefix_warm) echo "$sm"; return 0;; esac
  if [ -n "${FAC_SESSION_FORK:-}" ]; then echo fork_warm
  elif [ "${FAC_SESSION_REUSE:-}" = warm ]; then echo warm_pool
  elif [ -n "${FAC_SESSION_FILE:-}" ] || [ -n "${FAC_SESSION_SAVE:-}" ]; then echo rework_resume
  else echo "${FAC_CACHE_MODE:-cold}"; fi
}

faceng_session_note() {   # 工人收尾：只有本轮退出 0 且 $out/session.jsonl 真实存在、非软链、严格在 out 里才写 session_path；mode 照记
  local out="$1" rc="${2:-0}" p sm or rp o
  [ -n "${FAC_SESSION_SAVE:-}" ] || [ -n "${FAC_SESSION_FILE:-}" ] || [ -n "${FAC_SESSION_FORK:-}" ] || [ -n "${FAC_SESSION_MODE:-}" ] || return 0
  mkdir -p "$out" 2>/dev/null || return 0
  sm="$(faceng_session_mode)"
  printf '%s\n' "$sm" > "$out/session_mode" 2>/dev/null || :
  [ "$rc" = 0 ] || return 0
  p="${FACENG_SESSION_TARGET:-$out/session.jsonl}"
  [ -n "$p" ] && [ ! -L "$p" ] && [ -f "$p" ] || return 0
  or="$(faceng_realp "$out" 2>/dev/null)" || return 0
  rp="$(faceng_realp "$p" 2>/dev/null)" || return 0
  case "$rp" in "$or"/*) ;; *) return 0;; esac
  o="$out/.session.path.$$"
  [ ! -L "$out/session_path" ] || rm -f "$out/session_path" 2>/dev/null || :
  printf '%s\n' "$rp" > "$o" 2>/dev/null || { rm -f "$o" 2>/dev/null || :; return 0; }
  mv -f "$o" "$out/session_path" 2>/dev/null || rm -f "$o" 2>/dev/null || :
  return 0
}
faceng_cfgdir() { echo "${FAC_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/factory}"; }

faceng_scrub_env() {   # 环境里的令牌不进工人、不进沙箱。FAC_RUN_TOKEN 是 fac 清进程用的记号，不是凭据，留下
  local n
  for n in $(compgen -A export 2>/dev/null); do
    case "$n" in
      *KEY*|*TOKEN*|*SECRET*|*PASSWORD*|*PASSWD*|*CREDENTIAL*|*COOKIE*|*AUTH*)
        case "$n" in FAC_RUN_TOKEN|FAC_ROUND) ;; *) unset "$n";; esac ;;
    esac
  done
}

faceng_load_one() {   # faceng_load_one <文件>：只认白名单键；值不当 shell 执行。已设的（环境、变体配置）不盖
  local f="$1" k v keys
  [ -f "$f" ] || return 0
  keys=' ENGINE_CMD ENGINE_CMD_PREFIX ENGINE_INSTALL ENGINE_MODEL ENGINE_PROVIDER ENGINE_THINKING ENGINE_MODE ENGINE_TOOLSEARCH ENGINE_DISPLAY_NAME ENGINE_EXTRA_ARGS ENGINE_BASE_ENV ENGINE_TOKEN_ENV ENGINE_AUTH_HEADER ENGINE_AUTH_PREFIX ENGINE_MODELS ENGINE_UPSTREAM ENGINE_KEY_FILE ENGINE_RELAY ENGINE_SANDBOX ENGINE_HIDDEN ENGINE_CPU_LIMIT ENGINE_MEM_MB ENGINE_RATE_RETRIES ENGINE_RATE_WAIT ENGINE_COOLDOWN_SECONDS ENGINE_REQUIRE_MODEL ENGINE_LEGACY '
  while IFS='=' read -r k v || [ -n "$k" ]; do
    k=$(faceng_trim "$k"); case "$k" in ''|\#*) continue;; esac
    v=$(printf '%s' "${v:-}" | sed 's/\r$//')
    case "$k" in
      ENGINE_LINE) FACENG_LINES="${FACENG_LINES}${v}
";;
      ENGINE_ENV) FACENG_ENV_LINES="${FACENG_ENV_LINES}${v}
";;
      ENGINE_HIDE) FACENG_HIDE_LINES="${FACENG_HIDE_LINES}${v}
";;
      ENGINE_KEY_REF) FACENG_KEY_REFS="${FACENG_KEY_REFS}${v}
";;
      *)
        case "$keys" in *" $k "*) ;; *) echo "engines.d：不认识的键 ${k}（${f}），没生效" >&2; continue;; esac
        if [ -z "${!k+x}" ]; then faceng_assign "$k" "$v"; fi ;;
    esac
  done < "$f"
}

faceng_init() {   # faceng_init <家> [输出目录]：定工人名、读配置、清环境。输出目录末段 out-<名字> 才认出变体名（远程那份叫 engine）
  local fam="$1" outd="${2:-}" base cf ob
  FACENG_FAMILY="$fam"
  base="${0##*/}"
  if [ -z "${FACENG_NAME:-}" ]; then
    ob="${outd%/}"; ob="${ob##*/}"
    case "$ob" in out-*) FACENG_NAME="${ob#out-}";; *) FACENG_NAME="$base";; esac
  fi
  case "${FACENG_NAME}" in ''|engine|pi|zcode|devin) ;; *) ;; esac
  [ -n "${FACENG_NAME}" ] || FACENG_NAME="$fam"
  [ "${FACENG_NAME}" = engine ] && FACENG_NAME="$fam"
  FACENG_CFG="$(faceng_cfgdir)"
  FACENG_LINES=""; FACENG_ENV_LINES=""; FACENG_HIDE_LINES=""; FACENG_KEY_REFS=""
  cf="$FACENG_CFG/engines.d"
  [ "${FACENG_NAME}" = "$fam" ] || faceng_load_one "$cf/${FACENG_NAME}.env"
  faceng_load_one "$cf/$fam.env"
  case "$fam" in
    pi) [ -z "${ENGINE_MODEL+x}" ] && [ -n "${FAC_PI_MODEL:-}" ] && ENGINE_MODEL="$FAC_PI_MODEL"; [ -z "${ENGINE_PROVIDER+x}" ] && [ -n "${FAC_PI_PROVIDER:-}" ] && ENGINE_PROVIDER="$FAC_PI_PROVIDER"; [ -z "${ENGINE_THINKING+x}" ] && [ -n "${FAC_PI_THINKING:-}" ] && ENGINE_THINKING="$FAC_PI_THINKING" ;;
    zcode) [ -z "${ENGINE_MODEL+x}" ] && [ -n "${FAC_ZCODE_MODEL:-}" ] && ENGINE_MODEL="$FAC_ZCODE_MODEL"; [ -z "${ENGINE_MODE+x}" ] && [ -n "${FAC_ZCODE_MODE:-}" ] && ENGINE_MODE="$FAC_ZCODE_MODE"; [ -z "${ENGINE_TOOLSEARCH+x}" ] && [ -n "${FAC_ZCODE_TOOLSEARCH:-}" ] && ENGINE_TOOLSEARCH="$FAC_ZCODE_TOOLSEARCH" ;;
    devin) [ -z "${ENGINE_MODEL+x}" ] && [ -n "${FAC_DEVIN_MODEL:-}" ] && ENGINE_MODEL="$FAC_DEVIN_MODEL" ;;
  esac
  : "${ENGINE_CMD:=$fam}" "${ENGINE_RELAY:=auto}" "${ENGINE_SANDBOX:=auto}" "${ENGINE_RATE_RETRIES:=1}" "${ENGINE_RATE_WAIT:=2}" "${ENGINE_COOLDOWN_SECONDS:=3600}" "${ENGINE_AUTH_HEADER:=Authorization}" "${ENGINE_AUTH_PREFIX:=Bearer }"
  faceng_scrub_env
  case "$ENGINE_RATE_RETRIES$ENGINE_RATE_WAIT$ENGINE_COOLDOWN_SECONDS" in *[!0-9]*) echo "${FACENG_NAME}：ENGINE_RATE_RETRIES、ENGINE_RATE_WAIT、ENGINE_COOLDOWN_SECONDS 都要是非负整数" >&2; return 2;; esac
  export FACENG_NAME FACENG_FAMILY
}

faceng_split_words() { python3 - "$1" <<'PYFW'
import shlex,sys
try:
    for x in shlex.split(sys.argv[1]): print(x)
except ValueError as e:
    print("配置里的命令参数引号没合上：%s"%e,file=sys.stderr); sys.exit(2)
PYFW
}
faceng_make_words() {   # faceng_make_words <串>：结果在 FACENG_WORDS。空串也是空数组；引号错了返回非 0
  FACENG_WORDS=(); local x f
  f="$(mktemp)" || return 2
  faceng_split_words "$1" > "$f" || { rm -f "$f"; return 2; }
  while IFS= read -r x || [ -n "$x" ]; do [ -n "$x" ] && FACENG_WORDS+=("$x"); done < "$f"
  rm -f "$f"
}

faceng_timeout_cmd() { local fp="${FAC_PATH_SH:-}" c
  if command -v timeout >/dev/null 2>&1; then echo timeout; return 0; fi
  for c in "${fp%/*}/compat/timeout" "${fp%/*}/../compat/timeout" "$FACENG_LIBDIR/compat/timeout" "$FACENG_LIBDIR/../compat/timeout"; do [ -n "$c" ] && [ -x "$c" ] && { echo "$c"; return 0; }; done
  echo timeout; return 0
}

faceng_prompt() {   # faceng_prompt <任务书> <输出目录>：补上安全规则头里任务书还没有的行，结果路径放 FACENG_PROMPT
  local b="$1" out="$2" lib="$FACENG_LIBDIR"
  mkdir -p "$out/tmp" || return 2
  FACENG_PROMPT="$out/tmp/brief.engine.${b##*/}"
  python3 "$lib/engine-prompt.py" "$lib/safety-header.md" "$b" "$FACENG_PROMPT" 2>"$out/tmp/prompt.err" || { cp "$b" "$FACENG_PROMPT" 2>/dev/null || return 2; }
}

faceng_git_shim() {   # 沙箱禁用命令统一拦：git push/stash/reset --hard/checkout --|.|<提交> 文件/restore/clean -fd/worktree prune|repair、pkill、killall；别的原样转给真命令
  local out="$1" gd real q guard gq sh
  gd="$out/tmp/shim"; mkdir -p "$gd" || return 2
  real="$(command -v git 2>/dev/null)" || real=""
  guard="${FACENG_LIBDIR:-$(dirname "$0")}/git-guard.sh"
  q=$(printf '%s' "$real" | sed "s/'/'\\\\''/g")
  gq=$(printf '%s' "$guard" | sed "s/'/'\\\\''/g")
  cat > "$gd/git" <<EOSH
#!/bin/sh
exec '$gq' --real '$q' git "\$@"
EOSH
  for sh in pkill killall; do
    cat > "$gd/$sh" <<EOSH
#!/bin/sh
exec '$gq' $sh "\$@"
EOSH
  done
  chmod +x "$gd/git" "$gd/pkill" "$gd/killall" 2>/dev/null || :
  FACENG_SHIM="$gd"
}

faceng_notes_link() {   # 笔记目录指到输出目录：沙箱内外是同一条绝对路径，工人被掐断也拿得回
  local wt="$1" out="$2" name="$3" nd base
  nd="${FAC_NOTE_DIR:-}"
  if [ -z "$nd" ]; then
    base="$(basename "$out")"; case "$base" in out-*) nd="$wt/_tmp/notes/$(basename "$(dirname "$out")")-${base#out-}";; esac
  fi
  [ -n "$nd" ] || return 0
  case "$nd" in /*) ;; *) nd="$wt/$nd";; esac
  [ -d "$nd" ] || return 0
  [ -L "$nd" ] && return 0
  [ -e "$out/notes" ] && return 0
  mv "$nd" "$out/notes" 2>/dev/null || return 0
  ln -s "$out/notes" "$nd" 2>/dev/null || :
}

faceng_list_file() { [ -f "$1" ] && sed -e '/^#/d' -e '/^[[:space:]]*$/d' -e "s#^~#$HOME#" "$1"; }

FACENG_STATES="CLAUDE_CONFIG_DIR CODEX_HOME XDG_CONFIG_HOME FAC_HOME"
faceng_ro_never() { local r="$1" home rel v x
  home="$(cd "$HOME" 2>/dev/null && pwd -P)" || return 1
  [ "$r" != / ] || return 0
  case "$home/" in "$r/"*) return 0;; esac
  case "$r" in "$home"/*) rel="${r#"$home"/}"; case "$rel" in .*) return 0;; esac;; esac
  case "$r" in /etc/ssh|/etc/ssh/*) return 0;; esac
  for v in $FACENG_STATES; do x="${!v:-}"; case "$x" in /*) x="$(faceng_realp "$x")" || x="${!v}";; *) continue;; esac
    case "$r" in "$x"|"$x"/*) return 0;; esac; done
  return 1; }
faceng_ro_ok() { local r="$1" fac d x rel allow nl
  [ -n "${FACENG_ROOT:-}" ] || return 1
  fac="$(cd "$FACENG_ROOT" 2>/dev/null && pwd -P)/_tmp/factory"
  [ -n "$fac" ] && [ "$r" != "$fac" ] && case "$r" in "$fac"/*) rel="${r#"$fac"/}"; [ -d "$fac/${rel%%/*}" ] && return 0;; esac
  allow="${FAC_RO_ALLOW:-}"
  [ -n "$allow" ] || allow="$(sed -n 's/^FAC_RO_ALLOW=//p' "$FACENG_CFG/config" 2>/dev/null | sed -n 1p | sed 's/[[:space:]]*$//')"
  nl=$'\n'
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    x="$(faceng_realp "$(faceng_xpath "$d")")" || continue
    faceng_ro_never "$x" && continue
    case "$r" in "$x"|"$x"/*) return 0;; esac
  done <<< "${allow//:/$nl}"
  return 1; }

faceng_sandbox_available() {
  case "${ENGINE_SANDBOX:-auto}" in off|no|0|false) return 1;; esac
  command -v bwrap >/dev/null 2>&1 || return 1
  bwrap --dev-bind / / -- true >/dev/null 2>&1 || return 1
}

faceng_add_bind() { FACENG_BWRAP+=("$@"); }
faceng_sandbox_setup() {   # faceng_sandbox_setup <工作树> <输出目录> <提示文件> <命令路径>；挂载参数放 FACENG_BWRAP，假家目录放 FACENG_FAKEHOME
  local wt="$1" out="$2" prompt="$3" cmdp="$4" gitdir root ro p rp home fake inst tools
  FACENG_BWRAP=(--die-with-parent --dev-bind / /)
  gitdir="$(git -C "$wt" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || gitdir=""
  root=""; case "$gitdir" in */.git) root="${gitdir%/.git}";; esac; FACENG_ROOT="$root"
  ro="$(faceng_list_file "$FACENG_CFG/box-readonly")"; [ -n "$ro" ] || [ -z "$root" ] || ro="$(dirname "$root")"
  while IFS= read -r p; do [ -d "$p" ] && faceng_add_bind --ro-bind "$p" "$p"; done <<< "$ro"
  home="$(cd "$HOME" 2>/dev/null && pwd -P)" || home="$HOME"
  fake="$out/tmp/home"; mkdir -p "$fake"
  FACENG_FAKEHOME="$home"
  faceng_add_bind --tmpfs "$home" --bind "$fake" "$home"
  # 任务书点名的只读材料：自己再按白名单拦一遍；控制字符、相对路径、一律不挂和白名单外的都不挂并照实说
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    if (LC_ALL=C; case "$p" in *[[:cntrl:]]*) exit 0;; esac; exit 1); then echo "${FACENG_NAME}：不挂 $(LC_ALL=C; printf '%s' "${p//[[:cntrl:]]/?}")：名字里带控制字符" >&2; continue; fi
    case "$p" in /*) ;; *) echo "${FACENG_NAME}：不挂 ${p}：不是绝对路径" >&2; continue;; esac
    [ -e "$p" ] || continue
    rp="$(faceng_realp "$p")" || rp="$p"
    if faceng_ro_never "$rp"; then echo "${FACENG_NAME}：不挂 ${p}：一律不挂的路径" >&2
    elif faceng_ro_ok "$rp"; then faceng_add_bind --ro-bind "$rp" "$rp"
    else echo "${FACENG_NAME}：不挂 ${p}：白名单外" >&2; fi
  done <<< "${FAC_RO_PATHS:-}"
  # 安装位置：配了 ENGINE_INSTALL 就照它挂；没配，命令在家目录下就把解开的本体只读挂进去。家目录已经盖成假的，不挂就找不到命令
  inst="${ENGINE_INSTALL:-}"; [ -z "$inst" ] || inst="$(faceng_xpath "$inst")"
  if [ -n "$inst" ] && [ -e "$inst" ]; then rp="$(faceng_realp "$inst")" || rp="$inst"; faceng_add_bind --ro-bind "$rp" "$rp"
  elif [ -n "$cmdp" ]; then rp="$(faceng_realp "$cmdp" 2>/dev/null)" || rp="$cmdp"; case "$rp" in "$home"/*) [ -e "$rp" ] && faceng_add_bind --ro-bind "$rp" "$rp";; esac; fi
  [ -z "$prompt" ] || [ ! -e "$prompt" ] || faceng_add_bind --ro-bind "$prompt" "$prompt"
  fac_tools_dir 2>/dev/null || :; tools="${FAC_TOOLS_DIR:-}"
  [ -z "$tools" ] || [ ! -d "$tools" ] || faceng_add_bind --ro-bind "$tools" "$tools"
  faceng_add_bind --bind "$wt" "$wt"
  if [ -n "$gitdir" ] && [ -d "$gitdir" ]; then
    faceng_add_bind --bind "$gitdir" "$gitdir"
    [ -e "$gitdir/config" ] && faceng_add_bind --ro-bind "$gitdir/config" "$gitdir/config"
    [ -d "$gitdir/hooks" ] && faceng_add_bind --ro-bind "$gitdir/hooks" "$gitdir/hooks"
  fi
  faceng_add_bind --bind "$out" "$out"
  # 要盖住的路径：通用凭据、~/.config/factory/box-hidden、engines.d 里的 ENGINE_HIDE/ENGINE_HIDDEN。放最后，别的工作挂载盖不开
  { printf '%s\n' "$HOME/.ssh" "$HOME/.config/gh" "$HOME/.npmrc" "$HOME/.git-credentials" "$HOME/.netrc"; faceng_list_file "$FACENG_CFG/box-hidden"; printf '%s\n' "$FACENG_HIDE_LINES"; printf '%s\n' "${ENGINE_HIDDEN:-}" | tr ':' '\n';
    while IFS= read -r line || [ -n "$line" ]; do [ -n "$line" ] || continue; IFS='|' read -r _ln _lu lk _rest <<< "$line"; [ -z "$lk" ] || { kp="$(faceng_xpath "$lk")"; printf '%s\n' "$kp"; kr="$(faceng_realp "$kp" 2>/dev/null)" && [ "$kr" != "$kp" ] && printf '%s\n' "$kr"; }; done <<< "$FACENG_LINES"
    [ -z "${ENGINE_KEY_FILE:-}" ] || { kp="$(faceng_xpath "$ENGINE_KEY_FILE")"; printf '%s\n' "$kp"; kr="$(faceng_realp "$kp" 2>/dev/null)" && [ "$kr" != "$kp" ] && printf '%s\n' "$kr"; }
    while IFS= read -r line || [ -n "$line" ]; do
      [ -n "$line" ] || continue
      kp="${line#*:}"; [ -n "$kp" ] || continue
      kp="$(faceng_xpath "$kp")"; printf '%s\n' "$kp"
      kr="$(faceng_realp "$kp" 2>/dev/null)" && [ "$kr" != "$kp" ] && printf '%s\n' "$kr"
    done <<< "${FACENG_KEY_REFS:-}"
  } | while IFS= read -r p; do
    [ -n "$p" ] || continue
    p="$(faceng_xpath "$p")"
    if [ -d "$p" ]; then printf '%s\n' "D $p"; elif [ -e "$p" ]; then printf '%s\n' "F $p"; fi
  done > "$out/tmp/hidden.list"
  while IFS= read -r p; do case "$p" in D\ *) faceng_add_bind --tmpfs "${p#D }";; F\ *) faceng_add_bind --ro-bind /dev/null "${p#F }";; esac; done < "$out/tmp/hidden.list"
}

faceng_env_build() {   # faceng_env_build <家目录> <沙箱1/0> [转发地址]：环境放 FACENG_ENVV；只放明确要给的令牌变量
  local home="$1" sand="$2" relay="${3:-}" line n v
  FACENG_ENVV=("HOME=$home" "PATH=$FACENG_SHIM:$PATH" "FACENG_SANDBOXED=$sand")
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    n="${line%%=*}"; v="${line#*=}"
    case "$n" in ''|*[!A-Za-z0-9_]*) echo "${FACENG_NAME}：ENGINE_ENV 要写 NAME=VALUE，跳过：$line" >&2; continue;; esac
    FACENG_ENVV+=("$n=$v")
  done <<< "$FACENG_ENV_LINES"
  if [ -n "$relay" ]; then
    [ -z "${ENGINE_BASE_ENV:-}" ] || FACENG_ENVV+=("$ENGINE_BASE_ENV=$relay")
    [ -z "${ENGINE_TOKEN_ENV:-}" ] || FACENG_ENVV+=("$ENGINE_TOKEN_ENV=factory-relay")
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    n="${line%%:*}"; v="${line#*:}"
    case "$n" in [ABCDEFGHIJKLMNOPQRSTUVWXYZ]*) ;; *) echo "${FACENG_NAME}：ENGINE_KEY_REF 的变量名要符合 ^[A-Z][A-Z0-9_]*$，跳过：${n}" >&2; continue;; esac
    case "$n" in *[!ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_]*) echo "${FACENG_NAME}：ENGINE_KEY_REF 的变量名要符合 ^[A-Z][A-Z0-9_]*$，跳过：${n}" >&2; continue;; esac
    case "$n" in PATH|HOME|IFS|BASH_ENV|ENV|PYTHONPATH|LD_*|DYLD_*|FAC_*|YCP_*)
      echo "${FACENG_NAME}：ENGINE_KEY_REF 不许注入系统变量 ${n}，跳过" >&2; continue;; esac
    [ -n "$v" ] || { echo "${FACENG_NAME}：ENGINE_KEY_REF 要写 键名:文件路径，跳过：${n}" >&2; continue; }
    v="$(faceng_xpath "$v")"
    [ -f "$v" ] && [ -r "$v" ] || { echo "${FACENG_NAME}：ENGINE_KEY_REF 的密钥文件读不到：${v}" >&2; continue; }
    local kv; kv=""
    IFS= read -r kv < "$v" || :
    kv="${kv%$'\r'}"
    FACENG_ENVV+=("$n=$kv")
  done <<< "${FACENG_KEY_REFS:-}"
}

faceng_relay_spec_write() {   # 行格式：名字|上游|密钥文件。密钥文件只写路径，转发进程在沙箱外读，值不进命令行、不进日志
  local spec="$1" line n u k first
  : > "$spec" || return 2; chmod 600 "$spec" 2>/dev/null || :
  printf 'auth_header\t%s\nauth_prefix\t%s\nmodels\t%s\nstate\t%s\n' "$ENGINE_AUTH_HEADER" "$ENGINE_AUTH_PREFIX" "${ENGINE_MODELS:-}" "$FACENG_RELAY_STATE" >> "$spec" || return 2
  first=1
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    first=0
    IFS='|' read -r n u k _rest <<< "$line"
    [ -n "$n" ] && [ -n "$u" ] && [ -n "$k" ] || { echo "${FACENG_NAME}：ENGINE_LINE 要写 名字|上游地址|密钥文件：$line" >&2; return 2; }
    k="$(faceng_xpath "$k")"
    [ -r "$k" ] || { echo "${FACENG_NAME}：密钥文件读不到：${k}" >&2; return 2; }
    printf 'line\t%s\t%s\t%s\n' "$n" "$u" "$k" >> "$spec" || return 2
  done <<< "$FACENG_LINES"
  [ "$first" = 0 ]
}

faceng_model_allowed() { local m allowed x bad=1
  allowed="${ENGINE_MODELS:-}"; [ -n "$allowed" ] || return 0
  m="${ENGINE_MODEL:-}"
  [ -n "$m" ] || { echo "${FACENG_NAME}：配了型号白名单 ENGINE_MODELS，就要配 ENGINE_MODEL；不启动" >&2; return 2; }
  while IFS= read -r x; do [ "$x" = "$m" ] && bad=0; done <<< "$(printf '%s\n' "$allowed" | tr ',' '\n' | sed 's/[[:space:]]//g;/^$/d')"
  [ "$bad" = 0 ] || { echo "${FACENG_NAME}：ENGINE_MODEL=${m} 不在白名单（${allowed}）里；配错就不启动" >&2; return 2; }
}

faceng_relay_start() {   # 有线路才起。密钥文件不存在、白名单和型号不配、监听起不来：不启动工人
  local out="$1" line spec boot port i
  FACENG_RELAY_URL=""; FACENG_RELAY_PID=""
  if [ -z "$FACENG_LINES" ] && [ -n "${ENGINE_UPSTREAM:-}" ] && [ -n "${ENGINE_KEY_FILE:-}" ]; then FACENG_LINES="default|${ENGINE_UPSTREAM}|${ENGINE_KEY_FILE}
"; fi
  [ -n "$FACENG_LINES" ] || return 1
  [ "${ENGINE_RELAY:-auto}" != off ] || return 1
  [ -n "${ENGINE_BASE_ENV:-}" ] || { echo "${FACENG_NAME}：配了线路就要配 ENGINE_BASE_ENV（工人命令用哪个环境变量拿转发地址）" >&2; return 2; }
  faceng_model_allowed || return 2
  mkdir -p "$out/tmp" || return 2
  spec="$out/tmp/relay.spec"; FACENG_RELAY_STATE="$out/tmp/relay-state.json"
  faceng_relay_spec_write "$spec" || return 2
  boot="$out/tmp/relay.boot"; : > "$boot"
  python3 "$FACENG_LIBDIR/engine-relay.py" --spec "$spec" --port-file "$out/tmp/relay.port" --pid-file "$out/tmp/relay.pid" --log "$out/relay.log" --state "$FACENG_RELAY_STATE" >"$boot" 2>&1 &
  FACENG_RELAY_PID=$!
  port=""; i=0
  while [ "$i" -lt 300 ]; do
    port="$(cat "$out/tmp/relay.port" 2>/dev/null | tr -d '[:space:]')"
    case "$port" in ''|*[!0-9]*) port="";; *) break;; esac
    kill -0 "$FACENG_RELAY_PID" 2>/dev/null || break
    sleep 0.1; i=$((i+1))
  done
  case "$port" in ''|*[!0-9]*) echo "${FACENG_NAME}：转发进程没起来：$(tail -3 "$boot" 2>/dev/null | tr '\n' ' ')" >&2; kill "$FACENG_RELAY_PID" 2>/dev/null; wait "$FACENG_RELAY_PID" 2>/dev/null; FACENG_RELAY_PID=""; return 2;; esac
  FACENG_RELAY_URL="http://127.0.0.1:$port"
}
faceng_relay_stop() { [ -z "${FACENG_RELAY_PID:-}" ] || { kill "$FACENG_RELAY_PID" 2>/dev/null; wait "$FACENG_RELAY_PID" 2>/dev/null; FACENG_RELAY_PID=""; }; }

faceng_classify() { python3 "$FACENG_LIBDIR/engine-classify.py" "$@" 2>/dev/null; }
faceng_billing_reason() {   # 原因串命中付费钱包/计费令牌就算，不区分大小写（真实响应可能回 WALLET_REQUIRED 这类大写码）
  local low
  low="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  case "$low" in *wallet_required*|*payment_required*|*insufficient_balance*|*billing_error*|*'payment required'*|*'insufficient balance'*|*付费钱包*) return 0;; esac
  return 1
}

faceng_exec_once() {   # 参数已经全在全局里；FACENG_USE_BOX=1 走 bwrap，0 直接跑
  local tmo="$1" secs="$2" wt="$3" stdin_file="$4"
  if [ "$FACENG_USE_BOX" = 1 ]; then
    if [ -n "$stdin_file" ]; then "$tmo" "$secs" bwrap "${FACENG_BWRAP[@]}" --chdir "$wt" -- env "${FACENG_ENVV[@]}" "${FACENG_CMDLINE[@]}" < "$stdin_file"; else "$tmo" "$secs" bwrap "${FACENG_BWRAP[@]}" --chdir "$wt" -- env "${FACENG_ENVV[@]}" "${FACENG_CMDLINE[@]}" < /dev/null; fi
  else
    if [ -n "$stdin_file" ]; then (cd "$wt" && "$tmo" "$secs" env "${FACENG_ENVV[@]}" "${FACENG_CMDLINE[@]}" < "$stdin_file"); else (cd "$wt" && "$tmo" "$secs" env "${FACENG_ENVV[@]}" "${FACENG_CMDLINE[@]}" < /dev/null); fi
  fi
}

faceng_run() {   # faceng_run <工作树> <任务书> <输出目录> <秒> <stdin|nostdin> <命令…>；命令参数里用到的提示文件由脚本先 faceng_prompt 生成
  local wt="$1" brief="$2" out="$3" tmo="$4" inmode="$5"; shift 5
  local cmd0="$1" cmdpath prompt tmo_cmd prefix extra i rc cl kind sec reset reason attempt max start now remain stdin_file home relay msg sz
  wt="$(cd "$wt" 2>/dev/null && pwd -P)" || { echo "${FACENG_NAME}：工作树进不去：$1" >&2; return 2; }
  mkdir -p "$out" || return 2
  FACENG_SESSION_WT="$wt"
  out="$(cd "$out" && pwd -P)" || return 2
  faceng_prompt "$brief" "$out" || return 2
  prompt="$FACENG_PROMPT"
  faceng_git_shim "$out" || return 2
  faceng_notes_link "$wt" "$out" "${FACENG_NAME}"
  cmdpath="$cmd0"; case "$cmdpath" in /*) [ -x "$cmdpath" ] || { echo "${FACENG_NAME}：命令不存在或不可执行：$cmdpath" >&2; return 127; };; *) cmdpath="$(command -v "$cmdpath" 2>/dev/null)" || { echo "${FACENG_NAME}：找不到命令：$cmd0" >&2; return 127; };; esac
  FACENG_CMDLINE=()
  if [ -n "${ENGINE_CMD_PREFIX:-}" ]; then faceng_make_words "$ENGINE_CMD_PREFIX" || { echo "${FACENG_NAME}：ENGINE_CMD_PREFIX 引号没合上，不启动" >&2; return 2; }; for x in "${FACENG_WORDS[@]}"; do FACENG_CMDLINE+=("$x"); done; fi
  for x in "$@"; do FACENG_CMDLINE+=("$x"); done
  if [ -n "${ENGINE_EXTRA_ARGS:-}" ]; then faceng_make_words "$ENGINE_EXTRA_ARGS" || { echo "${FACENG_NAME}：ENGINE_EXTRA_ARGS 引号没合上，不启动" >&2; return 2; }; for x in "${FACENG_WORDS[@]}"; do FACENG_CMDLINE+=("$x"); done; fi
  # 资源上限是每机配置：ENGINE_MEM_MB 用 ulimit -v（KiB），ENGINE_CPU_LIMIT 用 ulimit -t（CPU 秒）。没配不加；macOS 的 bash 也认这两个 ulimit
  if [ -n "${ENGINE_MEM_MB:-}" ] || [ -n "${ENGINE_CPU_LIMIT:-}" ]; then
    case "${ENGINE_MEM_MB:-0}${ENGINE_CPU_LIMIT:-0}" in *[!0-9]*) echo "${FACENG_NAME}：ENGINE_MEM_MB、ENGINE_CPU_LIMIT 要写正整数" >&2; return 2;; esac
    lim=""
    [ -z "${ENGINE_MEM_MB:-}" ] || lim="ulimit -v $((ENGINE_MEM_MB*1024)) 2>/dev/null || :; "
    [ -z "${ENGINE_CPU_LIMIT:-}" ] || lim="${lim}ulimit -t $ENGINE_CPU_LIMIT 2>/dev/null || :; "
    FACENG_CMDLINE=(bash -c "${lim}"'exec "$@"' faceng-resource "${FACENG_CMDLINE[@]}")
  fi
  relay=""
  faceng_relay_start "$out"; rr=$?
  case "$rr" in 0) relay="$FACENG_RELAY_URL";; 1) ;; *) return "$rr";; esac
  FACENG_USE_BOX=0
  if faceng_sandbox_available; then FACENG_USE_BOX=1; faceng_sandbox_setup "$wt" "$out" "$prompt" "$cmdpath"; home="$FACENG_FAKEHOME"
  else
    case "${ENGINE_SANDBOX:-auto}" in on|yes|1|true) faceng_relay_stop; echo "${FACENG_NAME}：ENGINE_SANDBOX=on，但 bwrap 起不了沙箱；不启动" >&2; return 2;; esac
    home="$HOME"
    echo "${FACENG_NAME}：没有 bwrap 或它起不了沙箱，退回直接跑（没上沙箱）" >&2
  fi
  faceng_env_build "$home" "$FACENG_USE_BOX" "$relay"
  tmo_cmd="$(faceng_timeout_cmd)"
  start=$(date +%s); attempt=0; max=$((ENGINE_RATE_RETRIES+1)); rc=1
  while [ "$attempt" -lt "$max" ]; do
    attempt=$((attempt+1)); now=$(date +%s); remain=$((tmo-(now-start)))
    [ "$remain" -gt 0 ] || { rc=124; break; }
    stdin_file=""; [ "$inmode" = stdin ] && stdin_file="$prompt"
    faceng_exec_once "$tmo_cmd" "$remain" "$wt" "$stdin_file" > "$out/stdout.txt" 2> "$out/stderr.txt"; rc=$?
    if [ "$rc" = 0 ]; then
      sz="$(wc -c < "$out/stdout.txt" 2>/dev/null | tr -d ' ')"
      case "${sz:-}" in ''|*[!0-9]*) sz=0;; esac
      # 额度耗尽：转发状态标了 quota 就算，不看报告长短（工人可能把报错吞了照常交报告）；
      # 2KB 以内的短输出再看文本：响应正文命中 billing 时优先判上游故障（不管有没有转发状态），
      # 长报告里提到额度/故障字样是正常的，只看转发状态；直连 rc=0 传 FAC_CLASSIFY_RC=0，
      # 分类器只在整份流是纯原始错误响应（或显式协议错误头+计费 JSON 特例）时才改判上游故障
      cl="$(faceng_classify /dev/null /dev/null "$out/tmp/relay-state.json")"
      IFS=$'\t' read -r kind sec reset reason <<< "$cl" 2>/dev/null || kind=""
      if [ "$sz" -le 2048 ]; then
        cl="$(FAC_CLASSIFY_RC=0 faceng_classify "$out/stdout.txt" "$out/stderr.txt" "$out/tmp/relay-state.json")"
        IFS=$'\t' read -r kind sec reset reason <<< "$cl" 2>/dev/null || kind=""
      fi
      [ "$kind" = quota ] && rc=75
      if [ "$kind" = "上游故障" ] && faceng_billing_reason "$reason"; then printf '上游故障 %s\n' "$reason" > "$out/engine-fault.txt"; rc=1; fi
    fi
    if [ "$rc" = 0 ] && [ ! -s "$out/stdout.txt" ]; then
      printf '%s\n' "${FACENG_NAME}：工人自己退 0 但没出报告，按失败处理" >> "$out/stderr.txt"; rc=41
    fi
    cl="$(FAC_CLASSIFY_RC="$rc" faceng_classify "$out/stdout.txt" "$out/stderr.txt" "$out/tmp/relay-state.json")"
    IFS=$'\t' read -r kind sec reset reason <<< "$cl" 2>/dev/null || kind=""
    if [ "$rc" != 0 ] && [ "$kind" = rate ] && [ "$attempt" -lt "$max" ]; then
      cp "$out/stdout.txt" "$out/stdout.attempt$attempt" 2>/dev/null || :; cp "$out/stderr.txt" "$out/stderr.attempt$attempt" 2>/dev/null || :
      # 进程退出后在原工作树上重跑：已提交的进度和未提交的改动都还在。提示文件是固定路径，补一行接着做；正文已经拼进命令参数的（zcode 短文）拿不到这一行，也仍有原任务书和现场
      printf '\n## 限流后接着跑\n上一次因为限流中断。先看 git log、git status、git diff 和已有输出弄清做到哪，从那里接着做；已经完成的不重做。\n' >> "$prompt" 2>/dev/null || :
      sleep "$ENGINE_RATE_WAIT"
      continue
    fi
    break
  done
  if [ "$rc" != 0 ]; then
    cl="$(FAC_CLASSIFY_RC="$rc" faceng_classify "$out/stdout.txt" "$out/stderr.txt" "$out/tmp/relay-state.json")"
    IFS=$'\t' read -r kind sec reset reason <<< "$cl" 2>/dev/null || kind=""
    if [ "$kind" = "上游故障" ] && faceng_billing_reason "$reason"; then printf '上游故障 %s\n' "$reason" > "$out/engine-fault.txt"; fi
    if [ "$kind" = quota ]; then
      # 上游没给恢复时刻：按本机配的 ENGINE_COOLDOWN_SECONDS 冷却；没配、配坏了或是 0 才退回缺省 21600
      case "$sec" in ''|*[!0-9]*) sec=0;; esac
      case "$reset" in ''|*[!0-9]*) reset=0;; esac
      now=$(date +%s)
      if ! [ "$reset" -gt "$now" ] 2>/dev/null; then
        sec="${ENGINE_COOLDOWN_SECONDS:-}"; case "$sec" in ''|*[!0-9]*|0) sec=21600;; esac
        reset=$((now+sec)); reason="${reason:-额度用完}；上游没给恢复时刻，按配置冷却 ${sec} 秒"
      fi
      # fac 只收 8 天（691200 秒）以内的恢复时刻，再久就整个丢掉：月度这类更长的钳到 8 天以内，原因里留原话
      if [ $((reset-now)) -gt 691000 ]; then
        reason="${reason:-额度用完}；原本要等 $(( (reset-now+43200)/86400 )) 天，超过 8 天上限，按 8 天记"
        reset=$((now+691000))
      fi
      printf '%s %s\n' "$reset" "${reason:-额度用完}" > "$out/cooldown"
      printf 'quota exhausted: %s reset=%s\n' "${reason:-额度用完}" "$reset" > "$out/quota-exhausted.txt"
      rc=75
    fi
  fi
  faceng_relay_stop
  if [ "$rc" = 0 ] && [ -n "${FAC_SESSION_FORK:-}" ]; then faceng_session_pick_fork "$out" || :; fi
  faceng_session_note "$out" "$rc"
  faceng_record_cache "$out" "$start"
  return "$rc"
}

faceng_record_cache() {   # 工人收尾记一笔缓存用量（scripts/efficiency.py record-cache，写进 <FAC_ROOT>/_tmp/factory/metrics-cache.jsonl）：
                         # 环境里带 FAC_ROOT、找得到那个脚本才调，尽力一次，成不成都不碰工人的退出码（子 shell 里跑，输出不要）
  local out="$1" start="$2" eff tc
  [ "${FAC_CACHE_FROM_FAC:-}" = 1 ] && return 0   # fac run 派下来的：主控收尾会记一次，别再写一行（单独直调本脚本没这个标志，照旧记）
  [ -n "${FAC_ROOT:-}" ] && [ -n "${FAC_JOB:-}" ] || return 0
  eff="${FAC_SCRIPTS:-${FACENG_LIBDIR:-}/..}/efficiency.py"; [ -f "$eff" ] || return 0
  command -v python3 >/dev/null 2>&1 || return 0
  tc="$(faceng_timeout_cmd)"
  local mode="${FAC_CACHE_MODE:-cold}" sm=""
  if [ -f "$out/session_mode" ]; then sm="$(sed -n 1p "$out/session_mode" 2>/dev/null | tr -d "[:space:]")"; else sm="$(faceng_session_mode 2>/dev/null || :)" ; fi
  case "$sm" in rework_resume|fork_warm|warm_pool|cold|prefix_warm) mode="$sm";; esac
  ( "$tc" 10 python3 "$eff" record-cache --root "$FAC_ROOT" --project "${FAC_PROJECT:-}" --job "$FAC_JOB" --role "${FAC_ROLE:-}" --engine "$FACENG_NAME" \
      --host "${FAC_HOST:-}" --out "$out" --mode "$mode" --wall-s "$(( $(date +%s) - start ))" ) >/dev/null 2>&1 || :
}

faceng_probe() {   # faceng_probe <命令>：和正式跑同一个沙箱、同一条 PATH、同一份清洗后的环境；输出和退出码原样带回
  local cmd="${1:-:}" T out wt home relay tmo_cmd rc cmdpath tbase i
  # 不用 mktemp：远程 prepare 给的 PATH 很薄也有 mkdir；TMPDIR 末尾多一个斜杠无碍
  tbase="${TMPDIR:-/tmp}"; T="$tbase/faceng-probe.$$"; i=0
  while ! mkdir "$T" 2>/dev/null; do i=$((i+1)); [ "$i" -lt 20 ] || return 2; T="$tbase/faceng-probe.$$.$i"; done
  out="$T/out"; mkdir -p "$out"; wt="$(pwd -P)"
  faceng_git_shim "$out" || { rm -rf "$T"; return 2; }
  cmdpath="$(command -v "$ENGINE_CMD" 2>/dev/null)" || cmdpath=""
  relay=""
  faceng_relay_start "$out"; rr=$?
  case "$rr" in 0) relay="$FACENG_RELAY_URL";; 1) ;; *) rm -rf "$T"; return "$rr";; esac
  FACENG_USE_BOX=0
  if faceng_sandbox_available; then FACENG_USE_BOX=1; faceng_sandbox_setup "$wt" "$out" "" "$cmdpath"; home="$FACENG_FAKEHOME"
  else case "${ENGINE_SANDBOX:-auto}" in on|yes|1|true) faceng_relay_stop; rm -rf "$T"; echo "${FACENG_NAME}：ENGINE_SANDBOX=on，但 bwrap 起不了沙箱" >&2; return 2;; esac; home="$HOME"; fi
  faceng_env_build "$home" "$FACENG_USE_BOX" "$relay"
  FACENG_CMDLINE=(bash -c "$cmd")
  tmo_cmd="$(faceng_timeout_cmd)"
  if [ "$FACENG_USE_BOX" = 1 ]; then "$tmo_cmd" "${FAC_PROBE_TIMEOUT:-20}" bwrap "${FACENG_BWRAP[@]}" --chdir "$wt" -- env "${FACENG_ENVV[@]}" bash -c "$cmd"; rc=$?
  else (cd "$wt" && "$tmo_cmd" "${FAC_PROBE_TIMEOUT:-20}" env "${FACENG_ENVV[@]}" bash -c "$cmd"); rc=$?; fi
  faceng_relay_stop; rm -rf "$T"
  return "$rc"
}
