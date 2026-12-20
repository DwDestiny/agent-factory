# 开工前几步：只报告，不拦。这时 .factory/goal.md 已经写全
echo "== 开工前几步"
PL=.factory/plan; bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '下一步：/factory-define'; ok "什么都没做时，从定义业务开始" $?
bash "$F" stage skip define > "$T/o" 2>&1; a=$?; bash "$F" stage skip 没这步 理由 >/dev/null 2>&1; b=$?; bash "$F" stage 没这步 >/dev/null 2>&1; c=$?; [ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ ! -e $PL/skip.tsv ]; ok "跳过要写理由，步骤名敲错会报错" $?
bash "$F" stage skip define 老板定了 不用分析 >/dev/null; CLAUDE_CONFIG_DIR="$T/cmd0" bash "$F" commands --帮助 >/dev/null 2>&1 && bad=1; bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '跳过：老板定了 不用分析' && has "$(cat "$T/o")" '下一步：/factory-map'; ok "跳过一步，接着下一步；可选的不催" $?
awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$H/assets/templates/plan/versions.md" > .factory/versions.md
ins() { LC_ALL=C awk -v h="$1" -v l="$2" '{print} $0==h{print l}' $PL/$3.md > "$T/s" && cp "$T/s" $PL/$3.md; }
bads=""; for s in define worth map design; do t="$H/assets/templates/plan/$s.md"; cp "$t" $PL/$s.md; bash "$F" stage $s >/dev/null 2>&1 && bads+="${s}没填也过 "
  awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$t" > $PL/$s.md
  [ $s = map ] && { bash "$F" stage map >/dev/null 2>&1 && bads+="泳道图没放图也过 "; awk '{print} /^## 泳道图$/{print "![现在](now.png)"}' $PL/map.md > "$T/s" && cp "$T/s" $PL/map.md; bash "$F" stage map >/dev/null 2>&1 && bads+="图片文件不在也过 "; : > $PL/now.png; bash "$F" stage map >/dev/null 2>&1 && bads+="空图片也过 "; echo x > $PL/now.png; ins '## 泳道图' '![以后](later.png)' map; bash "$F" stage map >/dev/null 2>&1 && bads+="两张图缺一张也过 "; echo x > $PL/later.png; bash "$F" stage map >/dev/null 2>&1 && bads+="场景没编号也过 "; ins '## 场景' '| S1 | x | x | x |' map; }
  [ $s = design ] && { ins '## 系统和模块' '```mermaid\nflowchart LR\n  A --> B\n```' design; bash "$F" stage design >/dev/null 2>&1 && bads+="没页面流程图也过 "; ins '## 页面和流程' '```mermaid\nflowchart LR\n  A --> B\n```' design; }
  bash "$F" stage $s >/dev/null 2>&1 || bads+="${s}填了不过 "
  echo '待定：这条' >> $PL/$s.md; bash "$F" stage $s >/dev/null 2>&1 && bads+="${s}待定也过 "; sed '$d' $PL/$s.md > "$T/s" && cp "$T/s" $PL/$s.md; done
mv .factory/goal.md "$T/goal"; bash "$F" stage design >/dev/null 2>&1 && bads+="没写目标也过 "; mv "$T/goal" .factory/goal.md
mv .factory/versions.md "$T/ver"; bash "$F" stage design >/dev/null 2>&1 && bads+="没排版本也过 "; mv "$T/ver" .factory/versions.md
{ cat $PL/define.md; echo '> 例：没删的例子'; } > "$T/s"; cp $PL/define.md "$T/d"; cp "$T/s" $PL/define.md; bash "$F" stage define >/dev/null 2>&1 && bads+="例子没删也过 "; cp "$T/d" $PL/define.md
[ -z "$bads" ]; ok "四份模板：没填、待定的不过，填完的过 $bads" $?
bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '下一步：/factory 开工'; ok "前面都好了，提示开工" $?; rm -rf $PL
( E="$H/assets/examples"; mkdir -p "$T/ex/.factory/plan" && cd "$T/ex" && git init -q && cp "$E"/define.md "$E"/worth.md "$E"/map.md "$E"/design.md "$E"/*.webp .factory/plan/ && cp "$E"/goal.md "$E"/versions.md .factory/ && for s in define worth map design; do bash "$F" stage $s || exit 1; done && bash "$F" goal ) > "$T/o" 2>&1; r=$?; ok "示例照着 fac stage 都过（模板改了示例要跟上） $(grep -v '写全了\|写清楚了' "$T/o" | head -3 | tr '\n' ' ')" $r
lost="$(python3 "$H/scripts/orphans.py" "$H")"; r=$?; ok "没有孤儿文件：每个文件都能从 SKILL.md、fac、快捷命令顺着引用找到 $(echo $lost)" $r
O="$T/orph"; mkdir -p "$O/references" "$O/scripts" "$O/assets/commands"; echo '照 references/a.md 做，别看 references/b.md.bak' > "$O/SKILL.md"; : > "$O/scripts/fac"; echo 1 > "$O/references/a.md"; echo 1 > "$O/references/b.md"; echo 1 > "$O/references/c.md"
[ "$(python3 "$H/scripts/orphans.py" "$O" | tr '\n' ' ')" = "references/b.md references/c.md " ]; ok "孤儿查得出：没人提的、只被更长路径蹭到的都算" $?
r=""; for s in define worth map design; do grep -qF "assets/examples/$s.md" "$H/references/plan/$s.md" || r+="$s "; done; for s in goal versions; do grep -qF "assets/examples/$s.md" "$H/references/start.md" || r+="$s "; done
[ -z "$r" ]; ok "每一步的做法里都写了它的示例在哪 $r" $?
TV=.factory/trial; mkdir -p $TV; awk '/^\| 写好了 \|$/{print (n++ ? "| v2 | 没开始 |" : "| v1 | 在做 |"); next} 1' .factory/versions.md > "$T/tv" && cp "$T/tv" .factory/versions.md; bash "$F" trial >/dev/null 2>&1; a=$?
cp "$H/assets/templates/trial.md" $TV/v1.md; bash "$F" trial >/dev/null 2>&1; b=$?; awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$H/assets/templates/trial.md" > $TV/v1.md; bash "$F" trial > "$T/o" 2>&1; c=$?
sed 's/^| 写好了 |$/| T01 | 连点出两单，还没复验过 | 逻辑 | 中 | 住户#1 | 已修 |/' $TV/v1.md > "$T/tv" && cp "$T/tv" $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0
sed 's/已修 |$/复验过 |/' $TV/v1.md > "$T/tv" && cp "$T/tv" $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0; echo '找出 1 条，没回' >> $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0; echo '12-12 说过，没回' >> $TV/v1.md; bash "$F" trial >/dev/null 2>&1; d=$?; bash "$F" trial ../x >/dev/null 2>&1; e=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && has "$(cat "$T/o")" 没复验 && [ $d = 0 ] && [ $e -ne 0 ]; ok "发版前体验：没清单、没填完、没复验、没写哪天告诉用户的都不过" $?; rm -rf $TV .factory/versions.md
mkdir -p "$T/cmd/commands"; echo 我的 > "$T/cmd/commands/factory-map.md"; (cd / && CLAUDE_CONFIG_DIR="$T/cmd" bash "$F" commands) > "$T/o"; C="$T/cmd/commands"
[ "$(ls "$C" | wc -l | tr -d ' ')" = "$(ls "$H/assets/commands"/*.md | wc -l | tr -d ' ')" ] && [ "$(cat "$C/factory-map.md")" = 我的 ] && grep -qF "$H/references/plan/define.md" "$C/factory-define.md" && CLAUDE_CONFIG_DIR="$T/cmd" bash "$F" commands --rm >/dev/null && [ "$(ls "$C")" = factory-map.md ]; ok "快捷命令装得上、拿得掉，不动你自己的" $?
# Codex 主管也可以通过软链接使用。不能读 Claude 历史、写 Claude 命令或把空记录当成核对过。
mkdir -p "$HOME/.agents/skills"; ln -s "$H" "$HOME/.agents/skills/factory"; CX="$HOME/.agents/skills/factory/fac"
(
  export CLAUDE_CONFIG_DIR="$T/untouched" FAC_UPDATE_CHECK=off
  bash "$CX" init && bash "$CX" health > "$T/health" && ! grep -q '快捷命令还没装' "$T/health" &&
    bash "$CX" stage | grep -Fq '$factory 定义业务' && [ ! -e "$CLAUDE_CONFIG_DIR" ]
) > "$T/o" 2>&1; ok "Codex 软链接入口、初始化、健康检查和步骤提示" $?
! bash "$CX" said > "$T/o" 2>&1 && [ ! -e _tmp/factory/last-said ] && ! bash "$CX" skills >> "$T/o" 2>&1 &&
  bash "$CX" said --reviewed && [ -s _tmp/factory/last-said ]; ok "Codex 主管自己核对用户纠正" $?
mkdir -p "$HOME/.claude/skills"; ln -s ../../.agents/skills/factory "$HOME/.claude/skills/factory"
bash "$HOME/.claude/skills/factory/fac" stage | grep -Fq '/factory-define' && CLAUDECODE=1 bash "$CX" stage | grep -Fq '/factory-define' && ln -s "$HOME" "$T/homelink" && HOME="$T/homelink" bash "$CX" stage | grep -Fq '$factory' && rm "$T/homelink"; ok "npx skills 的装法（正本在 ~/.agents、软链接给 Claude）下，Claude 不被认成 Codex" $?
rm -f "$HOME/.claude/skills/factory"
rm -f _tmp/factory/last-said "$HOME/.agents/skills/factory"
printf '# 某处不对\n## 现象\nx\n## 判断\nx\n## 建议改法\nx\n## 怎么算修好\nx\n## 来源\n12-12\n' > "$T/iss"; bash "$F" issue "$T/iss" > "$T/o" 2>&1 && grep -q -- '--send' "$T/o" && grep -q '工厂 ' "$T/o"; a=$?
sed '/## 来源/,$d' "$T/iss" > "$T/iss2"; bash "$F" issue "$T/iss2" >/dev/null 2>&1; b=$?; { cat "$T/iss"; echo '日志在 /home/me/proj/x.log'; } > "$T/iss3"; bash "$F" issue "$T/iss3" >/dev/null 2>&1; c=$?
lk=""; for x in 'token: github_pat_11ABCDEFG0123456789abcdef' 'AKIA''ABCDEFGHIJKLMNOP' '-----BEGIN OPENSSH PRIVATE KEY-----' '连到 192.168.1.20 上' 'password=hunter22' 'ASIA''ABCDEFGHIJKLMNOP' '在 fd12:3456::1 上' '连 fe80::1.' '是 fd00::.' '是 fd00:::' '是 fd00:abcd:::' '连 fd00::1:'; do { cat "$T/iss"; echo "$x"; } > "$T/iss4"; bash "$F" issue "$T/iss4" >/dev/null 2>&1 && lk+="$x "; done
mkdir -p "$HOME/.config/factory"; printf '\n\n' > "$HOME/.config/factory/project-terms"; bash "$F" issue "$T/iss" >/dev/null 2>&1 || lk+="空词表误报 "; rm -f "$HOME/.config/factory/project-terms"
[ $a = 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ -z "$lk" ]; ok "提 issue：少一节、没脱敏（路径、密钥、私钥、内网地址）的不让发，默认只预览不发 $lk" $?
( unset FAC_ENGINES; export FAC_HOME="$T/newuser"; mkdir -p "$FAC_HOME"; cp -r "$EN" "$FAC_HOME/"; bash "$F" health 2>&1 | grep -q '第一次用' && bash "$F" agents use enga nosuch >/dev/null 2>&1; [ $? -ne 0 ] && bash "$F" agents use enga engb >/dev/null && grep -qx 'FAC_ENGINES=enga engb' "$FAC_HOME/config" && ! bash "$F" health 2>&1 | grep -q '第一次用' ); ok "新用户第一次用先列资源，用户定了用哪些才记下" $?
FAC_ENGINES='enga enga unknown' bash "$F" agents > "$T/o" && grep -q '没有启动脚本' "$T/o" && grep -q '不足两家' "$T/o"; ok "重复和缺失的工人不凑数" $?
