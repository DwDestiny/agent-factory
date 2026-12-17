#!/usr/bin/env bash
# 沙箱里统一的禁用命令拦截：git 的危险子命令和按名字杀进程。
# 用法：git-guard.sh [--real <真 git 路径>] <git|pkill|killall> [参数…]；沙箱 PATH 里的 shim 调它，别的命令原样交给真命令。
# 退出码：拦下或真命令失败都非 0（拦下固定 2）；放行的原样带回真命令的退出码。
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
args=("$@"); i=0; n=${#args[@]}; cmd=""; skip=0
while [ $i -lt $n ]; do
  a="${args[$i]}"; i=$((i+1))
  if [ -z "$cmd" ]; then
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    case "$a" in
      -C|-c|--git-dir|--work-tree|--namespace|--exec-path) skip=1;;
      -*) ;;
      *) cmd="$a";;
    esac
    continue
  fi
  case "$cmd" in
    push) deny "git push" "不许 push；改动留在本地工作树或提交，由主幕僚合并。";;
    stash) deny "git stash" "不许 stash；改动留在工作树或提交，要对照基线用临时工作树。";;
    reset)
      [ "$a" = --hard ] && deny "git reset --hard" "不许丢弃改动；改坏文件请用明确修改，别用 git reset --hard。";;
    checkout)
      [ "$a" = -- ] && deny "git checkout --" "不许丢弃文件改动；改坏文件请用明确修改，别用 git checkout --。";;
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
esac
if [ -z "$real" ]; then
  oldifs="$IFS"; IFS=:
  for d in $PATH; do
    [ -n "$d" ] || d=.
    if [ -x "$d/$tool" ] && [ "$d/$tool" != "$0" ]; then real="$d/$tool"; break; fi
  done
  IFS="$oldifs"
fi
[ -n "$real" ] || { echo "git-guard.sh：找不到真的 $tool 命令" >&2; exit 127; }
exec "$real" "$@"
