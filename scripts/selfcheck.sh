#!/usr/bin/env bash
# 工厂 skill 自检：先查文字（够不够通用、引用断没断、入口长不长），再在一次性仓库里跑闸门。不联网、不跑真工人。
# 改了 skill 里任何文件都跑一遍：fac selfcheck；只跑一节（连同它要的夹具）：fac selfcheck --only <节名或编号>；看有哪些节：fac selfcheck --list
# CI 上分几台机器跑：fac selfcheck --part <第几份>/<共几份>（每份是匀开的几节，见下面 --part 那一段）
set -u
# 外面带进来的 FAC_ 变量先全清掉（派工环境里有 FAC_NO_VERIFIER 这类绕闸的，留着自检会误红）：下面用到的都是自己设的
SC_JOBS="${FAC_SC_JOBS:-}"; SC_MAX="${FAC_SC_MAX:-}"   # 片数、单片时限要在清以前记下
unset ${!FAC_@}
H="$(cd "$(dirname "$0")/.." && pwd -P)"
# 认不出仓库根就不跑：H 下要有 SKILL.md、scripts/fac、scripts/selfcheck.sh，H 不是 /、不是家目录。有人把这一份拷到别处跑，H 推成了 /，
# 下面“把整个 skill 拷进临时目录”那一步把整盘（连 /proc）拷了进去，一台机器的 inode 就是这么用光的。核不过就退出 2，这以前不建任何文件
# （负向核对：拿掉这一段，下面“拷到别处跑自检”那条用例红）
hc="$(cd "$HOME" 2>/dev/null && pwd -P)"
case "$H" in /) echo "自检不跑：按脚本位置推出来的目录是 /（这份自检被拷到了别处）。在仓库根目录跑 ./fac selfcheck" >&2; exit 2;; esac
if [ -n "$hc" ] && [ "$H" = "$hc" ]; then echo "自检不跑：按脚本位置推出来的目录是家目录 ${hc}（这份自检被拷到了别处）。在仓库根目录跑 ./fac selfcheck" >&2; exit 2; fi
if [ ! -f "$H/SKILL.md" ] || [ ! -f "$H/scripts/fac" ] || [ ! -f "$H/scripts/selfcheck.sh" ]; then echo "自检不跑：${H} 下没有 SKILL.md、scripts/fac、scripts/selfcheck.sh，不是这个 skill 的根目录（这份自检被拷到了别处）。在仓库根目录跑 ./fac selfcheck" >&2; exit 2; fi
. "$(cd "$(dirname "$0")" && pwd -P)/selfcheck/common.sh"
# 整份按节切片并行跑：每一节的正文在 scripts/selfcheck/<节>.sh，哪一片按什么顺序跑哪几节见 common.sh 的 sc_shards。
# 每片自己的临时目录、假家目录，互不共享；输出按片的固定顺序打，不交错；哪一片没跑到结尾算没过。
# 片数缺省 min(核数, 8)，FAC_SC_JOBS 可改，设成 1 就是串行，结果一样。
command -v python3 >/dev/null 2>&1 || { echo "自检要 python3" >&2; exit 2; }

usage() { echo "用法：fac selfcheck [--only <节名或编号>] [--part <第几份>/<共几份>] [--list]"; echo "--only 只跑一节（连同它要的夹具）；--part 只跑按估计秒数匀开来的第几份（CI 一台机器跑一份，各份合起来每一节正好一次）；--list 列出各节。整份分片并行跑，片数缺省 min(核数, 8)，FAC_SC_JOBS 可改，设成 1 就是串行"; }
only=""; part=""; do_list=0
while [ $# -gt 0 ]; do
  case "$1" in
    --only) [ $# -ge 2 ] || { echo "--only 后面要写节名或编号（--list 看有哪些）" >&2; exit 2; }; only="$2"; shift;;
    --only=*) only="${1#--only=}";;
    --part) [ $# -ge 2 ] || { echo "--part 后面要写 <第几份>/<共几份>，如 2/3" >&2; exit 2; }; part="$2"; shift;;
    --part=*) part="${1#--part=}";;
    --list) do_list=1;;
    -h|--help) usage; exit 0;;
    *) echo "不认识的参数：$1" >&2; usage >&2; exit 2;;
  esac
  shift
done

# # --only ui：任务书/CI 里沿用下来的简称，指「量数（uimeasure）」这一片
if [ "$only" = "ui" ]; then only="uimeasure"; fi

--part i/n：按分片表的估计秒数把各节匀成 n 份，只跑第 i 份（scripts/selfcheck/partition.py：长的先放、放到最空的一份，同样的表、同样的 n 永远分得一样）。
# n 份合起来每一节正好一次，各份的用例数加起来就是整份的。CI 就是一台机器跑一份，再由汇总作业 ci-ok 核每份都过了（.github/workflows/check.yml）
pno=0; ptn=0
if [ -n "$part" ]; then
  [ -z "$only" ] || { echo "--only 和 --part 不能一起写：--only 挑一节，--part 挑一份" >&2; exit 2; }
  case "$part" in ''|*[!0-9/]*|*/*/*|/*|*/) echo "--part 要写 <第几份>/<共几份>，如 2/3（--list 看每份有哪几节：fac selfcheck --part 2/3 --list）" >&2; exit 2;; esac
  pno="${part%%/*}"; ptn="${part#*/}"
  [ "$pno" -ge 1 ] && [ "$pno" -le "$ptn" ] || { echo "--part 的份数不对：${part}（第几份从 1 起，共几份不能比它小）" >&2; exit 2; }
fi

# 分片表读进几个按下标对齐的数组（表的顺序就是输出的顺序）：编号、节名、这一片的节、估计秒数
ids=(); names=(); stems=(); secs=(); est=(); pids=(); t0=(); pick=-1; N=0
table="$(sc_shards)" || { echo "分片表读不出来（scripts/selfcheck/common.sh 的 sc_shards）" >&2; exit 2; }
# 表先核一遍（scripts/selfcheck/partition.py --check）：每一节正好在一片里报结果、写的节文件都在、目录里的节都在表里。漏了一节、重了一节都不跑，退出 2
# （负向核对：从 sc_shards 拿掉一片，这条报“在目录里，分片表没有它”）
sc_py="$H/scripts/selfcheck/partition.py"; mine=""
chk="$(printf '%s\n' "$table" | python3 "$sc_py" --dir "$H/scripts/selfcheck" --check 2>&1)" || { echo "$chk" >&2; exit 2; }
[ -z "$part" ] || { mine="$(printf '%s\n' "$table" | python3 "$sc_py" --dir "$H/scripts/selfcheck" --part "$part" 2>&1)" || { echo "$mine" >&2; exit 2; }; }   # 这一份有哪几片：一行一个编号
inpart() { [ -z "$mine" ] && return 0; printf '%s\n' "$mine" | grep -qxF -- "$1"; }
while IFS=$'\t' read -r id list guess; do
  [ -n "$id" ] || continue
  inpart "$id" || continue
  own=""; for s in $list; do case "$s" in +*) ;; *) own="${s#+}";; esac; done
  [ -n "$own" ] || { echo "分片表第 $id 片没有报结果的节（scripts/selfcheck/common.sh 的 sc_shards）" >&2; exit 2; }
  ids[N]="$id"; secs[N]="$list"; est[N]="${guess:-0}"; pids[N]=""; t0[N]=""; stems[N]="${own%.sh}"
  names[N]="$(awk '/^echo "== /{sub(/^echo "== /,""); sub(/"$/,""); print; exit}' "$H/scripts/selfcheck/$own")"
  [ -n "${names[N]}" ] || names[N]="${stems[N]}"   # 节文件里没有标题行（或者文件不在）：合计里写文件名
  N=$((N + 1))
done <<<"$table"
[ "$N" -gt 0 ] || { echo "分片表是空的（scripts/selfcheck/common.sh 的 sc_shards）" >&2; exit 2; }

if [ "$do_list" = 1 ]; then
  echo "自检的节（--only 后面写编号、文件名或节名）"
  [ -z "$part" ] || echo "--part ${part}：共 $ptn 份里的第 $pno 份，$N 节（整份各节：fac selfcheck --list）"
  for ((i = 0; i < N; i++)); do
    pre=""; for s in ${secs[$i]}; do case "$s" in +*) pre="$pre ${s#+}";; esac; done
    printf '  %s  %s（%s）' "${ids[$i]}" "${names[$i]}" "${stems[$i]}"; [ -z "$pre" ] || printf '先搭状态：%s ' "${pre# }"; echo
  done
  exit 0
fi

# --only：编号、文件名、全名精确对上一个；不然节名开头对得上的只能有一节（“闸门”是“闸门”和“闸门（续）”的开头，算不止一节）
if [ -n "$only" ]; then
  cand=""
  for ((i = 0; i < N; i++)); do
    if [ "${ids[$i]}" = "$only" ] || [ "${stems[$i]}" = "$only" ] || [ "${names[$i]}" = "$only" ]; then pick=$i; break; fi
    case "${names[$i]}" in "$only"*) cand="$cand ${ids[$i]}";; esac
  done
  if [ "$pick" -lt 0 ] && [ -n "$cand" ]; then
    first=""; second=""
    for c in $cand; do [ -n "$first" ] && second="$c" || first="$c"; done
    if [ -z "$second" ]; then
      for ((i = 0; i < N; i++)); do [ "${ids[$i]}" = "$first" ] && pick=$i; done
    else echo "--only 写的“${only}”不止一节对得上：${cand# }（写全名或编号）" >&2; exit 2; fi
  fi
  [ "$pick" -ge 0 ] || { echo "--only 没有这一节：${only}（--list 看有哪些）" >&2; exit 2; }
fi

# 先用现在这个 bash 过一遍语法；机器上有 bash3.2（macOS 自带的那版）的再用它过一遍。语法错的 fac 一启动就退，后面的片会一直等它写不出来的文件：
# 2026-12-15 苹果机上两片各等了二十多分钟，被 CI 掐掉，日志里一个字没有
synbad=""
for shx in bash bash3.2; do command -v "$shx" >/dev/null 2>&1 || continue
  for f in "$H"/scripts/fac "$H"/scripts/release "$H"/scripts/*.sh "$H"/scripts/*/*.sh; do [ -f "$f" ] || continue
    e="$("$shx" -n "$f" 2>&1)" || synbad="${synbad}${shx}：${e}"$'\n'; done; done
[ -z "$synbad" ] || { printf '  没过 脚本有语法错，后面的不跑了：\n%s' "$synbad"; exit 1; }

cores="$(getconf _NPROCESSORS_ONLN 2>/dev/null)"
case "$cores" in ''|*[!0-9]*|0) cores=4;; esac
count=0
for ((i = 0; i < N; i++)); do if [ "$pick" -lt 0 ] || [ "$i" = "$pick" ]; then count=$((count + 1)); fi; done
SC_JOBS="${SC_JOBS:-$(( cores < 8 ? cores : 8 ))}"
case "$SC_JOBS" in ''|*[!0-9]*|0) echo "FAC_SC_JOBS 要写 1 或更大的整数，现在是：${SC_JOBS}" >&2; exit 2;; esac
[ "$SC_JOBS" -le "$count" ] || SC_JOBS="$count"

SC_OUT="$(mktemp -d)"; tab=$'\t'; alive=0
sc_alive() { local i; alive=0; for ((i = 0; i < N; i++)); do [ -n "${pids[$i]}" ] && kill -0 "${pids[$i]}" 2>/dev/null && alive=$((alive + 1)); done; return 0; }
sc_launch() {   # 起一片。各占一个进程组（python3 的 setsid，macOS 也有）：停的时候整组停，带得走片起的泵、替身这些
  local i="$1"
  python3 -c 'import os,sys; os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])' bash "$H/scripts/selfcheck/run.sh" "${ids[$i]}" "$SC_OUT/${ids[$i]}.status" > "$SC_OUT/${ids[$i]}.out" 2>&1 &
  pids[$i]=$!; t0[$i]="$(date +%s)"
}
sc_progress() {   # 哪一片跑完就报一声用了多久（走错误输出，不混进结果里）
  local i="$1" st
  st="$(cat "$SC_OUT/${ids[$i]}.status" 2>/dev/null)"
  case "$st" in *[!0-9"$tab"]*|'') st="没写到结尾";; *) st="共 ${st%%"$tab"*} 项";; esac
  echo "   片「${names[$i]}」用了 $(( $(date +%s) - ${t0[$i]} )) 秒，${st}" >&2
}
sc_stop() {   # Ctrl-C、被 kill：叫每片整组停（片自己的收尾会删它的临时目录），十秒还不退的硬杀
  local i t
  for ((i = 0; i < N; i++)); do [ -n "${pids[$i]}" ] && kill -TERM -- "-${pids[$i]}" 2>/dev/null; done
  for ((t = 0; t < 100; t++)); do sc_alive; [ "$alive" = 0 ] && return 0; sleep 0.1; done
  for ((i = 0; i < N; i++)); do [ -n "${pids[$i]}" ] && kill -KILL -- "-${pids[$i]}" 2>/dev/null; done
  return 0
}
sc_cleanup() {   # 收尾：删输出目录。各片的临时目录片自己退的时候自己删；被硬杀的片靠这里（片一建临时目录就把路径写进 .T）
  local f
  for f in "$SC_OUT"/*.T; do [ -s "$f" ] && rm -rf "$(cat "$f")"; done
  rm -rf "$SC_OUT" "$SC_LINES"
}
trap 'sc_stop; sc_cleanup' EXIT
trap 'sc_stop; exit 130' INT TERM
export PYTHONUNBUFFERED=1   # 片的输出先各进各的文件：python 的标准输出照在终端上那样逐行刷，和错误输出先后的次序不乱

SC_MAX="${SC_MAX:-1500}"; case "$SC_MAX" in ''|*[!0-9]*|0) SC_MAX=1500;; esac   # 一片最多跑这么久（秒）：卡死的整组停掉，它的输出照打、算没跑到结尾，不干等到 CI 掐（掐了什么都看不到）
sc_overdue() { local i now; now="$(date +%s)"; for ((i = 0; i < N; i++)); do
  if [ -n "${pids[$i]}" ] && [ $((now - ${t0[$i]})) -gt "$SC_MAX" ] && kill -0 "${pids[$i]}" 2>/dev/null; then echo "   片「${names[$i]}」跑了超过 ${SC_MAX} 秒，停掉" >&2; echo "  （跑了超过 ${SC_MAX} 秒被停掉，上面最后一条之后的那条卡住了）" >> "$SC_OUT/${ids[$i]}.out"; kill -KILL -- "-${pids[$i]}" 2>/dev/null; fi; done; return 0; }

# 估计秒数长的先起，几路排得匀；输出的次序不看这里
order=()
for ((i = 0; i < N; i++)); do
  if [ "$pick" -ge 0 ] && [ "$i" != "$pick" ]; then continue; fi
  j=${#order[@]}
  while [ "$j" -gt 0 ] && [ "${est[$i]}" -gt "${est[${order[j-1]}]}" ]; do order[j]="${order[j-1]}"; j=$((j - 1)); done
  order[j]="$i"
done
if [ -n "$part" ]; then echo "== 自检：--part ${part}，这一份 $count 节，同时跑 $SC_JOBS 片（FAC_SC_JOBS 可改，设成 1 就是串行）" >&2
else echo "== 自检：分 $count 片，同时跑 $SC_JOBS 片（FAC_SC_JOBS 可改，设成 1 就是串行）" >&2; fi
T_ALL="$(date +%s)"
for i in "${order[@]}"; do
  while :; do   # 满了就等一路空出来（bash 3.2 没有 wait -n，按片号问一句）
    sc_alive; [ "$alive" -lt "$SC_JOBS" ] && break; sc_overdue; sleep 0.1
  done
  sc_launch "$i"
done
while :; do
  sc_alive; [ "$alive" = 0 ] && break
  for ((i = 0; i < N; i++)); do   # 刚退的那一片报一声
    if [ -n "${pids[$i]}" ] && ! kill -0 "${pids[$i]}" 2>/dev/null; then pids[$i]=""; sc_progress "$i"; fi
  done
  sc_overdue
  sleep 0.1
done

# 按分片表的顺序打各片收好的输出，再合计。状态文件是片的结尾写的：没有，就是这一片中途崩了，算没过
for ((i = 0; i < N; i++)); do
  if [ "$pick" -ge 0 ] && [ "$i" != "$pick" ]; then continue; fi
  cat "$SC_OUT/${ids[$i]}.out"
  st="$(cat "$SC_OUT/${ids[$i]}.status" 2>/dev/null)"
  case "$st" in
    *[!0-9"$tab"]*|'') echo "  没过 片「${names[$i]}」没跑到结尾，没写合计就退了：这一片算没过"; n=$((n + 1)); SC_FAILS=$((SC_FAILS + 1)); bad=1;;
    0\t*) echo "  没过 片「${names[$i]}」一条用例都没跑到（节文件没找到、没 source 上），这一片算没过"; n=$((n + 1)); SC_FAILS=$((SC_FAILS + 1)); bad=1;;   # 状态写的是 0 项：节没跑起来，不算全过
    0"$tab"*) echo "  没过 片「${names[$i]}」一条用例都没跑到（节文件没找到、没 source 上）：这一片算没过"; n=$((n + 1)); SC_FAILS=$((SC_FAILS + 1)); bad=1;;   # 写的是 0 项：节没跑起来，不算全过
    *) IFS="$tab" read -r k f b <<<"$st"; n=$((n + k)); SC_FAILS=$((SC_FAILS + f)); [ "$b" = 0 ] || bad=1;;
  esac
done
echo "== 共 $n 项，$([ "$SC_FAILS" = 0 ] && [ "$bad" = 0 ] && echo 全过 || echo "有没过的（ok 记了 $SC_FAILS 项，bad=${bad}）")"
echo "自检用时 $(( $(date +%s) - T_ALL )) 秒（分 $count 片，同时跑 $SC_JOBS 片${part:+，--part $part}）" >&2
[ "$SC_FAILS" = 0 ] && [ "$bad" = 0 ]
