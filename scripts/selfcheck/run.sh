#!/usr/bin/env bash
# 自检的一片：调度器 scripts/selfcheck.sh 起的，一片一个进程——自己的临时目录、假家目录，和别的片不共享。
# 不单独跑；只跑一节用 fac selfcheck --only <节名或编号>。用法：run.sh <编号> <状态文件>
set -u
. "$(cd "$(dirname "$0")" && pwd -P)/common.sh"
[ $# = 2 ] || { echo "用法：run.sh <编号> <状态文件>" >&2; exit 2; }
SC_ID="$1"; SC_STATUS="$2"; SC_TFILE="$2.T"
row="$(sc_shards | awk -F'\t' -v id="$SC_ID" '$1==id{print; exit}')"
row="${row#*$'\t'}"; row="${row%%$'\t'*}"   # 只要节列表那一栏（后面还有一栏估计秒数）
[ -n "$row" ] || { echo "分片表（scripts/selfcheck/common.sh 的 sc_shards）里没有第 $SC_ID 片" >&2; exit 2; }
# 这一片报结果的那一节叫什么：节名就是它第一行 echo 出来的，合计那一行写它
SC_SHARD="$SC_ID"
for sec in $row; do
  case "$sec" in +*) ;; *) SC_SHARD="$(awk '/^echo "== /{sub(/^echo "== /,""); sub(/"$/,""); print; exit}' "$H/scripts/selfcheck/${sec#+}")";; esac
done
SC_OK="$(declare -f ok)"; first=1
for sec in $row; do
  f="$H/scripts/selfcheck/${sec#+}"
  case "$sec" in +*) ok() { :; };; *) eval "$SC_OK";; esac   # 带 + 的只搭状态：ok 换成空的，不计数、不打行
  # 文字那节在夹具以前跑（看真的家目录），闸门那节自己建夹具；别的片开头先建
  if [ "$first" = 1 ] && [ "${sec#+}" != text.sh ] && [ "${sec#+}" != gates.sh ]; then sc_fixture; fi
  first=0
  . "$f"
  case "$sec" in +*) bad=0;; esac   # 搭状态那几节红不红，由报它们的那一片去报，这里不计
done
sc_wrap
