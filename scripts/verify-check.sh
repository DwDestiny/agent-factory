#!/usr/bin/env bash
# 查一个项目的验收 skill 结构齐不齐。用法：check.sh <verify-项目 的目录>。只查结构，跑不跑得通要真跑。fac accept 靠它判能不能派验收。
set -u
d="${1:?目录}"; f="$d/SKILL.md"; bad=0
no() { echo "缺：$*"; bad=1; }
# 仓库根下 .claude/skills 若存在且指向 .agents/skills（含下面的 verify-* 软链接），必须是相对软链接：写死本机绝对路径换台机器就断
link_bad() { local l="$1" t
  [ -L "$l" ] || return 0
  t="$(readlink "$l" 2>/dev/null)" || return 0
  case "$t" in
    /*) case "$t" in *.agents/skills|*.agents/skills/*) echo "软链接用了本机绝对路径：${l} -> ${t}（改成相对路径，如 .claude/skills/verify-<项目> -> ../../.agents/skills/verify-<项目>，防跨机器失效）"; bad=1;; esac;;
  esac
}
case "$d" in
  */.agents/skills/*) root="${d%%/.agents/skills/*}";;
  */.claude/skills/*) root="${d%%/.claude/skills/*}";;
  .agents/skills/*|.claude/skills/*) root=".";;
  *) root="";;
 esac
if [ -n "$root" ] && [ -e "$root/.claude/skills" ]; then
  link_bad "$root/.claude/skills"
  if [ -d "$root/.claude/skills" ]; then for _l in "$root/.claude/skills"/*; do [ -e "$_l" ] || [ -L "$_l" ] || continue; link_bad "$_l"; done; fi
fi
# 某一节有没有写内容：到同级或更高一级的标题为止，下面的小标题和正文都算这一节的
filled() { LC_ALL=C awk -v re="$2" '/^#+ /{l=index($0," ")-1; if(p&&l>lv)next; p=($0~re); if(p)lv=l; next} p&&NF{f=1} END{exit !f}' "$1"; }
[ -s "$f" ] || { echo "没有 $f"; exit 1; }
[ "$(head -1 "$f")" = --- ] && grep -q '^name:' "$f" && grep -q '^description:' "$f" || no "开头的 name 和 description"
for s in '启动|Launch' '体检|Doctor' '操作|Drive' '证据|Evidence' '收尾|Cleanup' '替身|Fakes'; do
  grep -qE "^#+ .*($s)" "$f" || { no "“${s%%|*}”一节"; continue; }
  filled "$f" "^#+ .*($s)" || no "“${s%%|*}”一节是空的"; done
m="$d/features/README.md"; [ -s "$m" ] || no "功能地图目录 features/README.md"
n=0; for x in "$d"/features/*.md; do [ -e "$x" ] || continue; b="$(basename "$x")"; [ "$b" = README.md ] && continue; n=$((n+1))
  grep -qF "($b)" "$m" 2>/dev/null || no "目录里没有链接 $b"
  for s in '子功能|Sub' '怎么到|How to' '怎么操作|Driving' '容易看错|Pitfall'; do
    filled "$x" "^## .*($s)" || no "$b 的“${s%%|*}”一节没写"; done; done
[ $n -ge 1 ] || no "至少一个功能文件"
for l in $(grep -oE '\]\([a-z0-9-]+\.md\)' "$m" 2>/dev/null | tr -d ']()'); do [ -e "$d/features/$l" ] || no "目录里链接的 $l 不存在"; done
[ $bad = 0 ] && echo "结构齐，$n 个功能"; exit $bad
