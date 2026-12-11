#!/usr/bin/env bash
# 从第一次跑它开始计时：有的工人开跑前要排队，从派活算会早早误报“到点”。
# Input: 一条查到的结果（参数）；同目录 limit 是限时秒数。Output: 追加进同目录 notes.md，并回一句还剩多久。Pos: fac run 给只读的活放进 _tmp/notes/<活名>-<工人>/，工人边查边记，被掐断也留得下。
d="$(cd "$(dirname "$0")" && pwd)"; now=$(date +%s)
[ -f "$d/start" ] || echo "$now" > "$d/start"
[ -n "$*" ] && printf -- '- %s %s\n' "$(date +%H:%M)" "$*" >> "$d/notes.md"
left=$(( $(cat "$d/limit") * 7 / 10 - (now - $(cat "$d/start")) ))
if [ "$left" -gt 0 ]; then echo "记下了。还能查 $(( (left+59)/60 )) 分钟"; else echo "到点了：别再查，现在就写最后的报告，没查的列出来"; fi
