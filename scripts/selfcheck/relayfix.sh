# 不是一节，不进分片表：假的 gh 和中转仓。sched.sh 的中转那几条、pump.sh 结尾“fac health 列中转仓”都引它（两片各建各的，互不相干）
RL="$T/rlbin"; mkdir -p "$RL"
cat > "$RL/gh" <<'E'
#!/usr/bin/env bash
# 假 gh：仓库在不在看 FAKE_SLUG（环境里给了，或假建仓留下的 FAKE_MADE 文件在）；gh 查到的真实 owner FAKE_OWNER、名字 FAKE_NAME（改名、转移的用例改它，缺照传进去的那个）；
# 可见性 FAKE_VIS；是不是 fork FAKE_FORK；地址 FAKE_URL；账号类型 FAKE_OTYPE；登录账号 FAKE_LOGIN。分支、提交时间问本地裸库 FAKE_BARE，列分支不翻页只给 FAKE_PAGE 条（缺省 100）。每次调用记进 GH_LOG
# 认不出的子命令交给 PATH 上下一个 gh（fac health 还要问 CI 这些）
fields=""; prev=""; pag=no
for a in "$@"; do [ "$prev" = --json ] && fields="$a"; [ "$a" = --paginate ] && pag=yes; prev="$a"; done
printf '%s\n' "$*" >> "${GH_LOG:-/dev/null}"
ep=""; skip=no
if [ "$1" = api ]; then for a in "${@:2}"; do   # 端点：--paginate 这些开关后头第一个不是选项的词（带值的选项把它的值跳过）
  if [ "$skip" = yes ]; then skip=no; continue; fi
  case "$a" in --paginate|--slurp) ;; -*) case "$a" in -q|--jq|-H|--header|-f|-F|--field|--cache|--method|-X|--input) skip=yes;; esac;; *) ep="$a"; break;; esac
done; fi
have() { [ -n "${FAKE_SLUG:-}" ] || [ -e "${FAKE_MADE:-/nonexistent}" ]; }
no404() { echo "HTTP 404: Not Found (https://api.github.com/repos/$1)" >&2; exit 1; }
fo="${FAKE_OWNER:-fakeuser}"; fn="${FAKE_NAME:-${3##*/}}"
c="$1 $2"; [ "$1" = api ] && c="$1 $ep"
if [ "$c" = "auth status" ]; then
  if [ "${FAKE_GH_AUTH:-yes}" = no ]; then echo "You are not logged into any GitHub hosts." >&2; exit 1; fi
  echo "Logged in to github.com account ${FAKE_LOGIN:-fakeuser}"
  echo "Token scopes: '${FAKE_GH_SCOPES:-repo, read:org}'"
  exit 0
fi
if [ "$c" = "repo view" ] && [ -n "${FAKE_VIEW_ERR:-}" ]; then
  case "$FAKE_VIEW_ERR" in
    dns) echo "error connecting to api.github.com: dial tcp: lookup api.github.com: no such host" >&2; exit 1;;
    404) echo "HTTP 404: Not Found (https://api.github.com/repos/$3)" >&2; exit 1;;
    502) echo "HTTP 502: Bad Gateway (https://api.github.com/repos/$3)" >&2; exit 1;;
    *) echo "HTTP 500: Internal Server Error (https://api.github.com/repos/$3)" >&2; exit 1;;
  esac
fi
case "$c" in
  "api user") echo "${FAKE_LOGIN:-fakeuser}";;
  "api users/"*) echo "${FAKE_OTYPE:-User}";;
  "api repos/"*) have || no404 "$ep"
    case "$ep" in */commits/*) TZ=UTC git -C "$FAKE_BARE" log -1 --format=%cd --date=format-local:%Y-%m-%dT%H:%M:%SZ "${ep##*/}" 2>/dev/null; exit $?;; esac
    git -C "$FAKE_BARE" for-each-ref --format='%(refname:lstrip=2) %(objectname)' refs/heads | { n=0; while read -r l; do n=$((n+1)); if [ "$pag" = yes ] || [ "$n" -le "${FAKE_PAGE:-100}" ]; then printf '%s\n' "$l"; fi; done; }; exit 0;;   # 一行“分支 提交号”，照 --jq '.[] | .name + " " + .commit.sha' 的样子
  "repo create") : > "$FAKE_MADE"; echo "https://github.com/$3";;
  "auth git-credential") exit 1;;   # 不给 git 任何凭据：推到 github.com 的那一步在这台机器上不许真连
  "repo view") have || no404 "$3"; case "$fields" in
    # 真 gh 只给点了名的字段：没要 name 就没有它（以前替身总是给，漏要的在真 GitHub 上一律“查不到中转仓”）
    *nameWithOwner*) o=""; add() { case ",$fields," in *",$1,"*) o="$o${o:+,}\"$1\":$2";; esac; }
      add name "\"$fn\""; add nameWithOwner "\"$fo/$fn\""; add owner "{\"login\":\"$fo\"}"; add visibility "\"${FAKE_VIS:-PRIVATE}\""; add isFork "${FAKE_FORK:-false}"; add url "\"$FAKE_URL\""; echo "{$o}";;
    *visibility*) echo "${FAKE_VIS:-PRIVATE}";; *url*) echo "$FAKE_URL";; *) echo '{"name":"fac-relay"}';; esac;;
  *) PATH="${PATH#*:}" exec gh "$@";;
esac
E
chmod +x "$RL/gh"; export GH_LOG="$T/rlghlog"
REnv() { PATH="$RL:$PATH" FAC_RELAY_REPO="${FAC_RELAY_REPO-fakeuser/fac-relay}" FAKE_SLUG="${FAKE_SLUG-fakeuser/fac-relay}" FAKE_MADE="$T/rl.made" FAKE_URL="${FAKE_URL-$T/rl.git}" FAKE_BARE="$T/rl.git" FAC_RELAY_TIMEOUT="${FAC_RELAY_TIMEOUT:-20}" "$@"; }
RLY="$H/scripts/relay.sh"; RLB="$T/rl.git"; rm -rf "$RLB" "$T/rl.made"; : > "$GH_LOG"; git init -q --bare "$RLB"
