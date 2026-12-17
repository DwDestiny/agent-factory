#!/usr/bin/env bash
# 沙箱里统一的禁用命令拦截：git 的危险子命令（丢弃改动、push/stash、worktree 记录）和按名字杀进程。
# 用法：git-guard.sh [--real <真 git 路径>] <git|pkill|killall> [参数…]；沙箱 PATH 里的 shim 调它，别的命令原样交给真命令。
# 退出码：拦下或真命令失败都非 0（拦下固定 2）；放行的原样带给真命令的退出码。
set -u
real=""
if [ "${1:-}" = --real ]; then real="${2:-}"; shift 2; fi
tool="${1:-}"; [ $# -gt 0 ] && shift
[ -n "$tool" ] || { echo "用法：git-guard.sh [--real <真命令>] <git|pkill|killall> [参数…]" >&2; exit 2; }
deny() { echo "沙箱禁止此命令（$1）：$2" >&2; exit 2; }
case "$tool" in
  pkill|killall)
    deny "$tool" "不许按名字杀进程；只按记下的进程号用 kill <PID> 结束自己启动的进程。";;
  git) ;;
  *) echo "git-guard.sh：不认识的命令 $tool" >&2; exit 2;;
esac
# 真 git 的路径在查参数以前就定下来：查 git checkout <文件> 是不是索引里的跟踪文件要问它
if [ -z "$real" ]; then
  oldifs="$IFS"; IFS=:
  for d in $PATH; do
    [ -n "$d" ] || d=.
    if [ -x "$d/$tool" ] && [ "$d/$tool" != "$0" ]; then real="$d/$tool"; break; fi
  done
  IFS="$oldifs"
fi
[ -n "$real" ] || { echo "git-guard.sh：找不到真的 $tool 命令" >&2; exit 127; }
# 这个路径在不在索引里（工作树里删了的跟踪文件，git checkout <文件> 会从索引里悄悄恢复）。带着 -C、--git-dir 这些全局选项问；
# 问不出来（不在仓库里、真命令失败）当不是，只按原来“文件存不存在”判
tracked() { "$real" ${gopts[@]+"${gopts[@]}"} ls-files --error-unmatch -- "$1" >/dev/null 2>&1; }
# longish <写的> <完整长选项> <最短缩写>：写的是完整长选项的前缀，又不短于 git 认得出的最短缩写，git 就照完整的那条执行
longish() { case "$1" in "$3"*) ;; *) return 1;; esac; case "$2" in "$1"*) return 0;; esac; return 1; }
args=("$@"); i=0; n=${#args[@]}; cmd=""; skip=0; gopts=()
chk_branch=0; chk_dash=0; chk_path=0; chk_pos=0
rstaged=0; rworktree=0; rhelp=0
clean_dry=0; clean_help=0
while [ $i -lt $n ]; do
  a="${args[$i]}"; i=$((i+1))
  # 上一个是单写、值另起一个参数的选项（全局的 -C <目录>，或 checkout -qb <分支>、switch -qc <分支>）：这个参数是它的值，不查
  if [ "$skip" = 1 ]; then skip=0; [ -n "$cmd" ] || gopts+=("$a"); continue; fi
  if [ -z "$cmd" ]; then
    case "$a" in
      -C|-c|--git-dir|--work-tree|--namespace|--exec-path) skip=1; gopts+=("$a");;
      -*) ;;
      *) cmd="$a";;
    esac
    continue
  fi
  case "$cmd" in
    push) deny "git push" "不许 push；改动留在本地工作树或提交，由主幕僚合并。";;
    stash) deny "git stash" "不许 stash；改动留在工作树或提交，要对照基线用临时工作树。";;
    reset)
      # --hard 连 git 认的缩写（--h、--ha、--har）一起拦
      longish "$a" --hard --h && deny "git reset $a" "不许丢弃改动；改坏文件请用明确修改，别用 git reset --hard。";;
    checkout)
      [ "$a" = -- ] && deny "git checkout --" "不许丢弃文件改动；改坏文件请用明确修改，别用 git checkout --。"
      # --force 连 git 认的缩写（--f…）和带 f 的短参数组合（-qf、-fq）丢改动；短参数组合里只有 b、B 的值是分支名（-qbfoo 是建分支 bfoo），查到就停。
      # 照真 git checkout -h：l 是不带值的开关，-lf、-qlf 里的 f 就是 --force，一路查到底；-U 的值是行数、-t 的可选值只有 direct/inherit，都带不上 f，查了也不误拦
      case "$a" in
        -f|--force) deny "git checkout $a" "不许强制切分支丢掉改动；改坏文件请用明确修改。";;
        --**) longish "$a" --force --f && deny "git checkout $a" "这是 --force 的缩写，同样不许强制切分支丢掉改动；改坏文件请用明确修改。";;
        -b|-B|--orphan) chk_branch=1; skip=1;;
        -b?*|-B?*|--orphan=*) chk_branch=1;;
        .|..|./|../|./*|../*) chk_dash=1;;
        -[!-]*) s="${a#-}"
          while [ -n "$s" ]; do case "$s" in f*) deny "git checkout $a" "带 f（--force）的短参数组合不许用：它会强制切分支丢掉改动；改坏文件请用明确修改。";; b*|B*) chk_branch=1; [ "${#s}" -gt 1 ] || skip=1; break;; esac; s="${s#?}"; done;;
        -*) ;;
        *) chk_pos=$((chk_pos+1))
           if [ "$chk_branch" = 0 ]; then [ "$a" = "." ] || [ -e "$a" ] || tracked "$a" && chk_path=1; fi;;
      esac;;
    switch)
      # 只看 -- 以前的选项。-f、--force、--discard-changes（连 git 认的缩写 --f、--di… 都算）和带 f 的短参数组合丢改动；
      # 短参数组合里只有 c、C 的值是分支名（-cfeature、-cf 是建分支），查到就停；t 照查（真 git 里 -t 的可选值只有 direct/inherit，带不上 f），-tf、-qtf 里的 f 就是 --force
      [ "$a" = -- ] && break
      case "$a" in
        -f|--force|--discard-changes) deny "git switch $a" "不许强制切分支丢掉改动；改坏文件请用明确修改，要对照基线用临时工作树。";;
        --*) longish "$a" --force --f || longish "$a" --discard-changes --di && deny "git switch $a" "这是 --force / --discard-changes 的缩写，同样不许强制切分支丢掉改动；改坏文件请用明确修改，要对照基线用临时工作树。";;
        -[!-]*) s="${a#-}"
          while [ -n "$s" ]; do case "$s" in f*) deny "git switch $a" "带 f（--force）的短参数组合不许用：它会强制切分支丢掉改动；改坏文件请用明确修改。";; c*|C*) [ "${#s}" -gt 1 ] || skip=1; break;; esac; s="${s#?}"; done;;
      esac;;
    restore)
      case "$a" in
        --help|-h) rhelp=1;;
        --staged) rstaged=1;;
        --worktree) rworktree=1;;
        -[!-]*)
          case "$a" in *S*) rstaged=1;; esac
          case "$a" in *W*) rworktree=1;; esac;;
      esac;;
    clean)
      case "$a" in
        --help|-h) clean_help=1;;
        --dry-run) clean_dry=1;;
        -[!-]*) case "$a" in *n*) clean_dry=1;; esac;;
      esac;;
    worktree)
      case "$a" in
        -*) ;;
        prune|repair) deny "git worktree $a" "别动共享工作树记录；要对照基线用 git worktree add 建临时工作树，收尾用 git worktree remove <路径>。";;
        *) ;;
      esac;;
    *) ;;
  esac
done
case "$cmd" in
  push) deny "git push" "不许 push；改动留在本地工作树或提交，由主幕僚合并。";;
  stash) deny "git stash" "不许 stash；改动留在工作树或提交，要对照基线用临时工作树。";;
  checkout)
    if [ "$chk_dash" = 1 ] || { [ "$chk_branch" = 0 ] && [ "$chk_pos" -gt 1 ]; }; then
      deny "git checkout 丢弃改动" "不许丢弃文件改动；改坏文件请用明确修改，别用 git checkout .、git checkout <提交> <文件> 或 git checkout -- <文件>。"
    fi
    [ "$chk_path" = 0 ] || deny "git checkout 丢弃改动" "不许丢弃文件改动；改坏文件请用明确修改，别用 git checkout <文件>。";;
  restore)
    if [ "$rhelp" = 0 ] && { [ "$rstaged" = 0 ] || [ "$rworktree" = 1 ]; }; then
      deny "git restore" "不许丢弃文件改动；要撤暂存用 git restore --staged <文件>，改坏文件请用明确修改。"
    fi;;
  clean)
    if [ "$clean_help" = 0 ] && [ "$clean_dry" = 0 ]; then
      deny "git clean" "不许删未跟踪文件；要预览用 git clean -n，别用 -f/-fd。"
    fi;;
esac
exec "$real" "$@"
