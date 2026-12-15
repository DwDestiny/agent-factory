# fac plan：验收要不要在网页上点是二选一，没写怎么提示、放哪

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × 任务书写 `需要：界面验收` | 本文件覆盖 |
| 本机命令行 × 任务书写 `需要：无界面` | 本文件覆盖 |
| 本机命令行 × 任务书没写、项目 `.factory/config` 写 `FAC_UI=yes` 或 `no` | 本文件覆盖 |
| 本机命令行 × 任务书没写、项目也没声明 | 本文件覆盖 |
| 本机命令行 × 需要行写了几行、行首带全角空格、写成认不出的样子 | 本文件覆盖 |
| 远程、插件场所 × 一处有 Chrome、一处没有 | 还没写，改了先补（替身只有本机这一处，见“容易看错的地方”） |

## 怎么到这里

主幕僚写完 `_tmp/factory/<活名>/brief.md`，派验收之前在项目根目录跑 `fac plan <活名> <引擎> 验收`：只预演放哪，不登记、不起工人。验收要不要“界面验收”是二选一：任务书写 `需要：界面验收` 或 `需要：无界面`，项目 `.factory/config` 写了 `FAC_UI=yes|no` 的可以不写（任务书优先）。两样都没有不派，提示写哪一行。不设默认，不按依赖、`index.html`、功能地图猜。判断在 `scripts/placing.py` 的 `ui_need()`，需要行在同一个文件的 `need_lines()`，规则在 `scripts/places/README.md`「这件活要什么」。

## 怎么操作

先照 `../SKILL.md` 的“启动”建好夹具、`source` 了 `_tmp/verify-factory/env`。全在本机，不派工人：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
bad=0
facrun() { HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' bash "$FACTORY_ROOT/scripts/fac" "$@"; }
# 0. 规则本身，直接问 ui_need、need_lines：二选一不设默认；任务书优先于项目 FAC_UI=yes/no；有前端迹象也不替任务书定；多行合并、行首空白去掉再认；认不出的指到行
u="$VF/work/uiproj"; rm -rf "$u"; mkdir -p "$u/.factory" "$u/_tmp/factory/u"
python3 - "$FACTORY_ROOT" "$u" > "$VF_EV/ui0.txt" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing
root = sys.argv[2]; brief = root + "/_tmp/factory/u/brief.md"; cfg = root + "/.factory/config"
ui = lambda: placing.ui_need(root, brief, "验收")
NONE = "任务书没写 界面验收 还是 无界面，项目 .factory/config 也没写 FAC_UI"
open(brief, "w").write("需要：java\n")
print(ui()); assert ui() == (None, NONE)   # 只写了工具、项目没声明：没定，不设默认
open(root + "/package.json", "w").write('{"name":"x","devDependencies":{"vite":"5"}}')
assert ui() == (None, NONE) and placing.brief_needs(brief)[2] == ["java"]   # 有前端迹象也不替任务书定；java 照旧是构建工具
open(cfg, "w").write("FAC_UI=no\n")
assert ui() == (False, "项目 .factory/config 写了 FAC_UI=no")   # 项目声明不要：任务书写了别的也不改
assert placing.ui_need(root, root + "/_tmp/factory/u/none.md", "验收") == (False, "项目 .factory/config 写了 FAC_UI=no")   # 任务书连需要行都没有也行
open(cfg, "w").write("FAC_UI=YES\n")
assert ui() == (True, "项目 .factory/config 写了 FAC_UI=yes")   # 项目声明要
open(brief, "w").write("需要：无界面\n")
assert ui() == (False, "任务书写了 无界面")   # 任务书写了以任务书为准
open(brief, "w").write("需要：界面验收\n\u3000需要：java\n\t需要：node\n")
assert ui() == (True, "任务书写了 界面验收") and placing.brief_needs(brief)[2] == ["java", "node"]   # 多行合并；行首的全角空格、制表符去掉再认
open(brief, "w").write("需要：java\n需要:node\n")
assert placing.need_line(brief) == ["java"] and "这行没认出来" in placing.need_lines(brief)[1][0]   # 半角冒号认不出：指到行，不当工具，不静默
print("UI_RULE_OK")
PY
grep -q 'UI_RULE_OK' "$VF_EV/ui0.txt" || bad=$((bad+1)); rm -rf "$u"
facrun resources --now > "$VF_EV/resources.txt" 2>&1
# 本机能不能做界面验收看 resources.txt 的“能接”一栏，下面 plan1、plan5 两种都对
if LC_ALL=C awk '$1=="本机"{for(i=4;i<=NF;i++) if($i=="界面验收") f=1} END{exit !f}' "$VF_EV/resources.txt"; then localui=1; else localui=0; fi
mkdir -p "$VF_PROJECT/_tmp/factory/uip"
# 1. 任务书写 界面验收：要界面，只去有浏览器的地方
printf '# 验收 uip\n资源：cpu=0.1 mem=0.1。\n需要：界面验收\n' > "$VF_PROJECT/_tmp/factory/uip/brief.md"
facrun plan uip fakealpha 验收 > "$VF_EV/plan1.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/plan1.rc"; cat "$VF_EV/plan1.txt"
grep -q '界面验收（任务书写了 界面验收）' "$VF_EV/plan1.txt" || bad=$((bad+1))
if [ "$localui" = 1 ]; then [ "$a" = 0 ] && grep -q '^决定：local' "$VF_EV/plan1.txt" || bad=$((bad+1))
else grep -q '^本机：缺 界面验收' "$VF_EV/plan1.txt" && grep -q '^决定：排队' "$VF_EV/plan1.txt" && grep -q '只有 0 处能做界面验收' "$VF_EV/plan1.txt" || bad=$((bad+1)); fi
# 2. 任务书写 无界面：不看界面，落本机
printf '# 验收 uip\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n' > "$VF_PROJECT/_tmp/factory/uip/brief.md"
facrun plan uip fakealpha 验收 > "$VF_EV/plan2.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/plan2.rc"; cat "$VF_EV/plan2.txt"
[ "$a" = 0 ] && grep -q '^决定：local' "$VF_EV/plan2.txt" && ! grep -q '界面验收' "$VF_EV/plan2.txt" || bad=$((bad+1))
# 3. 任务书只写了工具、项目也没声明：不派，提示写哪一行
printf '# 验收 uip\n资源：cpu=0.1 mem=0.1。\n需要：java\n' > "$VF_PROJECT/_tmp/factory/uip/brief.md"
facrun plan uip fakealpha 验收 > "$VF_EV/plan3.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/plan3.rc"; cat "$VF_EV/plan3.txt"
[ "$a" = 1 ] && grep -q '验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一' "$VF_EV/plan3.txt" && grep -q '^决定：不派' "$VF_EV/plan3.txt" || bad=$((bad+1))
# 4. 任务书没写、项目 .factory/config 声明：FAC_UI=no 不要界面、FAC_UI=yes 要
mkdir -p "$VF_PROJECT/.factory"; printf 'FAC_UI=no\n' > "$VF_PROJECT/.factory/config"
printf '# 验收 uip\n资源：cpu=0.1 mem=0.1。\n' > "$VF_PROJECT/_tmp/factory/uip/brief.md"
facrun plan uip fakealpha 验收 > "$VF_EV/plan4.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/plan4.rc"; cat "$VF_EV/plan4.txt"
[ "$a" = 0 ] && grep -q '^决定：local' "$VF_EV/plan4.txt" && ! grep -q '界面验收' "$VF_EV/plan4.txt" || bad=$((bad+1))
printf 'FAC_UI=yes\n' > "$VF_PROJECT/.factory/config"
facrun plan uip fakealpha 验收 > "$VF_EV/plan5.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/plan5.rc"; cat "$VF_EV/plan5.txt"
grep -q '界面验收（项目 .factory/config 写了 FAC_UI=yes）' "$VF_EV/plan5.txt" || bad=$((bad+1))
if [ "$localui" = 1 ]; then [ "$a" = 0 ] && grep -q '^决定：local' "$VF_EV/plan5.txt" || bad=$((bad+1))
else grep -q '^决定：排队' "$VF_EV/plan5.txt" && grep -q '只有 0 处能做界面验收' "$VF_EV/plan5.txt" || bad=$((bad+1)); fi
rm -f "$VF_PROJECT/.factory/config"
# 5. 需要行写成认不出的样子（半角冒号）：不算数，但 fac plan 指到行说“这行没认出来”，不静默丢掉
printf '# 验收 uip\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n需要:java\n' > "$VF_PROJECT/_tmp/factory/uip/brief.md"
facrun plan uip fakealpha 验收 > "$VF_EV/plan6.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/plan6.rc"; cat "$VF_EV/plan6.txt"
grep -q '^任务书第 4 行这行没认出来（没生效）：需要:java' "$VF_EV/plan6.txt" || bad=$((bad+1))
mkdir -p "$FACTORY_ROOT/_tmp/evidence"; cp "$VF_EV"/ui0.txt "$VF_EV"/plan*.txt "$VF_EV"/plan*.rc "$VF_EV"/resources.txt "$FACTORY_ROOT/_tmp/evidence/"
[ "$bad" = 0 ]
```

六段依次是：直接问规则——只写了工具、项目没声明是“没定”（不设默认），有网页前端迹象（`package.json` 里有 vite）也不替任务书定；项目写 `FAC_UI=no` 不要、`FAC_UI=yes` 要，任务书写了以任务书为准；多行需要行合并，行首的全角空格、制表符去掉再认，半角冒号的行认不出、指到行。任务书写 `界面验收`——第一行写“界面验收（任务书写了 界面验收）”，本机能做界面验收就落本机，不能就出局、排队并说清“只有 0 处能做界面验收”；写 `无界面`——不看界面、落本机；只写了 `需要：java`——退出 1，写明必须二选一、“决定：不派”；项目写 `FAC_UI=no`、`FAC_UI=yes`——各按声明；需要行用半角冒号——输出里有“任务书第 4 行这行没认出来”。块末 `[ "$bad" = 0 ]` 通过才算过。

## 容易看错的地方

- `plan1`、`plan5` 落本机还是排队，看跑验收的这台机器能不能做界面验收（`resources.txt`），两种都对；块里按它分了支，不能看输出的样子挑一边。
- `fac plan` 放得下退出 0，排队退出 1，任务书没二选一也退出 1。排队不是出错，输出里有“决定：排队”；没二选一是任务书要改，输出里有“决定：不派”和要写的那一行。
- 只看 `plan1` 不算验过：装了 Chrome 的机器上，规则退回“任务书没说就不要界面”时它照样落本机。这种改坏由第 0 步直接问 `ui_need` 和第 3、5 段看出来；一处有 Chrome、一处没有时只落有的那处，由 `fac selfcheck` 的 12b 用假 ssh 验。真远程、真 Chrome 要到真机器复验。
