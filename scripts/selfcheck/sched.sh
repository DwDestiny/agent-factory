echo "== 调度（占用账、唯一循环、排队票；假场所不连真机器）"
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"   # 这节里有真跑的 timeout；各片开头（common.sh）已经补过，这里是按文件认的那一行
SC_SCHEDPROJ_SKIP_START=1   # 本节只跑 fac run/plan（不过开工闸），保留“还没写 .factory/config”的断言
. "$H/scripts/selfcheck/schedproj.sh"

# 12. 猜的构建工具只做排序偏好不硬拦：项目有 package.json、远程没 node，审查活照样派得出去（真机第三轮全排队的根因）；
#     明写 需要： 才硬过滤（负向核对：偏好升回硬过滤，前半红；需要行不硬，后半红）
echo '{"name":"x"}' > package.json
rm -rf "$CF/probe" "$CF/leases"
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" plan sq1 zcode 审查 > "$T/o" 2>&1
grep -q '^决定：host:fh' "$T/o" && ! grep '^远程 fh' "$T/o" | grep -q '差 构建:node'; a=$?
printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：node\n' > _tmp/factory/sq1/brief.md
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" plan sq1 zcode 审查 > "$T/o2" 2>&1
grep '^远程 fh' "$T/o2" | grep -q '差 构建:node' && grep -q '^决定：排队' "$T/o2"; b=$?
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "猜的工具只当偏好不硬拦，明写 需要： 才硬过滤" $?
rm package.json

# 12b. 验收要不要界面是二选一：任务书必须写“需要：界面验收”或“需要：无界面”其中之一，项目 .factory/config 写了 FAC_UI=yes|no 的可以不写（任务书写了以任务书为准）。
#      这台的替身工人带着 --probe 这个词：远程要构建工具的活只放给探得了沙箱的工人（12f），头一回派过去、由驱动的 prepare 探；这里量的是界面和工具怎么一起判
printf '\n# --probe（替身只带这个词，真探在驱动的 prepare 里）\n' >> "$EN/zcode"
rm -f "$CF/ext/remote.sh"   # 这几条量的是选场所：远程由仓库的 remote.sh 驱动（prepare 里探沙箱，头一回派过去才探），要构建工具的活才放得下去。本机的旧接法（只回退出码、
#      没有单独的 prepare）当它不探，要构建工具的远程活不放（12f 量的就是它），所以这里不挂；只有下面真派到 fh 的那一条临时挂一个，派完就摘
#      两样都没有：fac plan 提示写哪一行、决定不派，fac run 退出 2、工人不起（fac accept 的拦在主项目那一节验）。不设默认（方案审：默认全要界面过保守，
#      纯命令行项目会被无故卡住），也不按依赖、index.html、功能地图猜。判断在 placing.ui_need 一个函数里。替身两处：fh 没有 Chrome、fc 有；本机不许去，
#      结论不看跑自检的机器装没装 Chrome。“需要：”行：多行都算（只认第一行时“需要：java”被静默丢掉，没 Java 的地方仍显示可放）；行首的全角空格、
#      不换行空格、制表符去掉再认；看着像需要行、写法不认的（半角冒号、带列表符号）派工时提示“这行没认出来”。
#      （负向核对：need_line 退回只认第一行或不去行首空白，u、m 红；ui_need 退回默认要或默认不要，u、b 红；place 照常选场所，b、c 红；不提示认不出的行，n 红）
mkdir -p "$PB/hostenv"; printf 'PCHROME=ok\n' > "$PB/hostenv/fc"
printf 'fh host fh\nfc host fc\n' > "$CF/places"; printf 'deny 本机\n' > .factory/places
rm -rf "$CF/probe" "$CF/leases"; mkdir -p _tmp/factory/ua; printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：界面验收\n' > _tmp/factory/ua/brief.md
UPL() { PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan ua zcode 验收 > "$T/o" 2>&1; }
python3 - "$H" "$SP" <<'PYUNIT'
import sys,os,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
root=sys.argv[2]; fd,name=tempfile.mkstemp(); os.close(fd)
NONE="任务书没写 界面验收 还是 无界面，项目 .factory/config 也没写 FAC_UI"
def ui(text,role="验收",proj=root):
    open(name,"w").write(text); return placing.ui_need(proj,name,role)
assert ui("需要：java\n")==(None,NONE)                # 只写了工具、项目没声明：没定，不设默认
assert ui("正文转述 需要：界面验收\n")==(None,NONE)    # 只认行首：正文转述的不算
assert ui("需要：java\n","作者")==(False,"")           # 别的角色一律不看
assert ui("需要：界面验收\n")==(True,"任务书写了 界面验收")
assert ui("需要：无界面 node\n")==(False,"任务书写了 无界面") and placing.brief_needs(name)[2]==["node"]   # 无界面不是构建工具
front=tempfile.mkdtemp()   # 有网页前端迹象的项目（依赖里有 vite、index.html、功能地图页面行）写“需要：java”：也不替任务书定，不看这些迹象
open(os.path.join(front,"package.json"),"w").write('{"name":"x","dependencies":{"express":"1"},"devDependencies":{"vite":"5"}}')
open(os.path.join(front,"index.html"),"w").write("<html></html>")
os.makedirs(os.path.join(front,".agents/skills/verify-x/features"))
open(os.path.join(front,".agents/skills/verify-x/features/order.md"),"w").write("## 子功能\n| 形态 × 入口 | 状态 |\n|---|---|\n| 网页 × 下单 | 本文件覆盖 |\n")
assert ui("需要：java\n",proj=front)==(None,NONE) and placing.brief_needs(name)[2]==["java"]
cfg=os.path.join(root,".factory","config"); assert not os.path.exists(cfg)
open(cfg,"w").write("# 纯命令行\nFAC_UI=no\n")
assert ui("资源：cpu=1 mem=1。\n")==(False,"项目 .factory/config 写了 FAC_UI=no")   # 项目声明不要：任务书可以不写
assert ui("需要：界面验收\n")==(True,"任务书写了 界面验收")                        # 任务书写了以任务书为准，排在 FAC_UI=no 前面
open(cfg,"w").write("FAC_UI=YES\n")
assert ui("需要：node\n")==(True,"项目 .factory/config 写了 FAC_UI=yes")
assert ui("\u3000需要：无界面\n")==(False,"任务书写了 无界面")                         # 行首全角空格：去掉再认；任务书优先于 FAC_UI=yes
os.remove(cfg); os.unlink(name)
PYUNIT
u=$?
python3 - "$H" "$SP" <<'PYUNIT'
import sys,os,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
fd,name=tempfile.mkstemp(); os.close(fd)
open(name,"w").write("需要：无界面\n\u3000需要：java\n\t 需要：node\n\u00a0需要：docker\n")
assert placing.need_line(name)==["无界面","java","node","docker"]   # 多行都算，一行一个都不丢；行首的全角空格、制表符、不换行空格去掉再认
assert placing.ui_need(sys.argv[2],name,"验收")==(False,"任务书写了 无界面")
open(name,"w").write("需要：java\n需要:node\n- 需要：python\n需要先看结果。\n")
assert placing.need_line(name)==["java"]   # 认不出的不当工具
assert [x.split("：",1)[0] for x in placing.need_lines(name)[1]]==["任务书第 2 行这行没认出来（没生效）","任务书第 3 行这行没认出来（没生效）"]   # 半角冒号、带列表符号：指到行；正文“需要先看…”不算
os.unlink(name)
PYUNIT
m=$?
# a. 任务书写了 界面验收：只落 fc，出局原因写“缺 界面验收”
UPL; grep -q '、界面验收（任务书写了 界面验收）' "$T/o" && grep -q '^远程 fh：缺 界面验收（没有能跑的 Chrome，也不是带桌面的 macOS）' "$T/o" && grep -q '^远程 fc：空出' "$T/o" && grep -q '^决定：host:fc' "$T/o"; a=$?
# 多行合并：“需要：无界面”后面跟一行行首全角空格的“需要：java”，两处都没 Java 照样硬拦（只认第一行时这行被丢掉，两处显示可放）
python3 -c 'import sys; sys.stdout.write("需要：无界面\n\u3000需要：java\n")' > _tmp/factory/ua/brief.md
rm -rf "$CF/probe"; PJAVA=no PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan ua zcode 验收 > "$T/o2" 2>&1; mp=$?
grep -q '^远程 fh：差 构建:java' "$T/o2" && grep -q '^远程 fc：差 构建:java' "$T/o2" && grep -q '^决定：排队' "$T/o2" && [ "$mp" = 1 ] && ! grep -q '界面验收' "$T/o2"; mq=$?
[ "${u}${m}${a}${mq}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12b 规则 ${u}${m}${a}${mq}--"; cat "$T/o" "$T/o2"; }
ok "验收界面二选一：任务书写 界面验收 只落有 Chrome 那处、写 无界面 不要，任务书优先于项目 FAC_UI=yes/no，两样都没有不设默认；需要：行多行合并、行首空白去掉再认，后面几行里的工具照样硬过滤" $r
# b、c. 两样都没有：fac plan 提示写哪一行、决定不派；fac run 退出 2，不起工人、不登记
printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/ua/brief.md
UPL; b1=$?
grep -q '任务书没写 界面验收 还是 无界面，项目 .factory/config 也没写 FAC_UI。验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一' "$T/o" && grep -q '^决定：不派' "$T/o" && ! grep -qE '决定：排队|空出' "$T/o" && [ "$b1" = 1 ]; b2=$?
mkdir -p _tmp/factory/uc; cp _tmp/factory/ua/brief.md _tmp/factory/uc/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" run zcode uc "$SP" 60 验收 > "$T/o2" 2>&1; c1=$?
[ "$c1" = 2 ] && grep -q '^没派出去：验收任务书必须写' "$T/o2" && [ "$(cat _tmp/factory/uc/out-zcode/rc 2>/dev/null)" = 2 ] && [ ! -e _tmp/factory/uc/out-zcode/stdout.txt ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; c2=$?
[ "${b1}${b2}${c1}${c2}" = 1020 ]; r=$?; [ $r = 0 ] || { echo "--12b 二选一缺失 ${b1}${b2}${c1}${c2}--"; cat "$T/o" "$T/o2"; }
ok "验收任务书没写界面要不要、项目 .factory/config 也没声明：fac plan 提示写“需要：界面验收”或“需要：无界面”并决定不派；fac run 退出 2，工人不起、不登记" $r
# 认不出的需要行（半角冒号）不静默：fac plan 指到行，fac run 派工时也说“这行没认出来”
printf '# 任务\n资源：cpu=0.5 mem=1。\n需要:java\n' > _tmp/factory/ua/brief.md
rm -rf "$CF/probe"; PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan ua zcode 审查 > "$T/o" 2>&1
grep -q '^任务书第 3 行这行没认出来（没生效）：需要:java。需要：写在行首' "$T/o"; n1=$?
mkdir -p _tmp/factory/un; cp _tmp/factory/ua/brief.md _tmp/factory/un/brief.md
printf 'rc=0\n' > "$CF/ext/remote.sh"   # 真派到 fh：挂个只回退出码的旧驱动，不真推 kit
PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_HOST=fh bash "$F" run zcode un "$SP" 60 调研 > "$T/o2" 2>&1
grep -q '提醒：任务书第 3 行这行没认出来（没生效）：需要:java' "$T/o2"; n2=$?; rm -f "$CF/ext/remote.sh"
[ "${n1}${n2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12b 没认出来 ${n1}${n2}--"; cat "$T/o" "$T/o2"; }
ok "需要行写成认不出的样子（半角冒号、带列表符号）：fac plan 和派工时都提示“这行没认出来”并指到行，不静默丢掉" $r
# 项目 .factory/config 写 FAC_UI=no：任务书不写也不要界面，两处都可
printf '# 验收\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/ua/brief.md; printf '# 纯命令行\nFAC_UI=no\n' > .factory/config
UPL; d1=$?
! grep -q '界面验收' "$T/o" && grep -q '^远程 fh：空出' "$T/o" && grep -q '^远程 fc：空出' "$T/o" && [ "$d1" = 0 ]; d=$?
rm -f .factory/config; [ "${d1}${d}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12b FAC_UI=no ${d1}${d}--"; cat "$T/o"; }
ok "项目 .factory/config 写 FAC_UI=no（纯命令行项目写一次）：验收任务书不写需要行也不要界面，没有 Chrome 的场所也能放" $r
# 项目写 FAC_UI=yes：任务书不写也要界面，只落有 Chrome 那处
printf 'FAC_UI=yes\n' > .factory/config
rm -rf "$CF/probe"; UPL; e1=$?
grep -q '、界面验收（项目 .factory/config 写了 FAC_UI=yes）' "$T/o" && grep -q '^远程 fh：缺 界面验收' "$T/o" && grep -q '^决定：host:fc' "$T/o" && [ "$e1" = 0 ]; e=$?
rm -f .factory/config; [ "${e1}${e}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12b FAC_UI=yes ${e1}${e}--"; cat "$T/o"; }
ok "项目 .factory/config 写 FAC_UI=yes：验收任务书不写需要行也要界面，只落有 Chrome 那处" $r
# “需要：界面验收 node”：工具照这一行硬过滤，界面看同一个词，两样互不影响（负向核对：brief_needs 把界面的词也当工具，i 红）
printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：界面验收 node\n' > _tmp/factory/ua/brief.md
python3 - "$H" "$SP" <<'PYUNIT'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
assert placing.ui_need(sys.argv[2],"_tmp/factory/ua/brief.md","验收")==(True,"任务书写了 界面验收")
assert placing.brief_needs("_tmp/factory/ua/brief.md")[2]==["node"]   # 界面验收不是构建工具，node 照这一行硬过滤
PYUNIT
i=$?
UPL; grep -q '、界面验收（任务书写了 界面验收）' "$T/o" && grep -q '^远程 fh：缺 界面验收' "$T/o" && grep -q '^决定：host:fc' "$T/o"; j=$?
rm -rf "$CF/probe"; PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan ua zcode 验收 > "$T/o2" 2>&1
grep -q '^远程 fh：差 构建:node' "$T/o2" && grep -q '^远程 fc：差 构建:node' "$T/o2" && grep -q '^决定：排队' "$T/o2"; k=$?
[ "${i}${j}${k}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12b 界面加工具 ${i}${j}${k}--"; cat "$T/o" "$T/o2"; }
ok "需要行同时写 界面验收 和构建工具：只落有 Chrome 的那处；工具照这一行硬过滤，两处都缺 node 照样排队" $r
# 要界面、哪处都做不了：fac plan 排队并提示只有几处能做界面验收、怎么关；fac run 排队到点也带着这句（负向核对：human_plan 不加提示，红）
mkdir -p _tmp/factory/ub; cp _tmp/factory/ua/brief.md _tmp/factory/ub/brief.md
printf 'PCHROME=ok\nPCLI_ZCODE=no\n' > "$PB/hostenv/fc"; rm -rf "$CF/probe"
UPL; grep -q '^决定：排队' "$T/o" && grep -q '^远程 fc：差 工人:zcode' "$T/o" && grep -q '只有 1 处能做界面验收' "$T/o"; f=$?
rm -f "$PB/hostenv/fc"; rm -rf "$CF/probe"
UPL; grep -q '^决定：排队' "$T/o" && grep -q '只有 0 处能做界面验收' "$T/o" && grep -q '需要：无界面' "$T/o" && grep -q 'FAC_UI=no' "$T/o"; g=$?
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=0 FAC_HOST=fc bash "$F" run zcode ub "$SP" 60 验收 > "$T/o2" 2>&1; h=$?
[ "$h" = 75 ] && [ "$(cat _tmp/factory/ub/out-zcode/rc 2>/dev/null)" = 75 ] && grep -q '没派出去：排队超过' "$T/o2" && grep -q '缺 界面验收' "$T/o2" && grep -q '只有 0 处能做界面验收' "$T/o2"; [ $? = 0 ] && [ ! -e _tmp/factory/ub/out-zcode/stdout.txt ]; h2=$?
[ "$f$g$h2" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12b 排队 $f$g rc=$h--"; cat "$T/o" "$T/o2"; }
# 项目排除了的场所装着 Chrome 也不算“能做界面验收”（负向核对：ui_hint 不跳过项目排除的场所，红）
ux="$(python3 - "$H" <<'PY' 2>&1
import sys; sys.path.insert(0, sys.argv[1] + "/scripts"); import placing
print(placing.ui_hint({"evaluations": [{"name": "本机", "labels": ["界面验收"], "reasons": ["项目排除了这个场所"]}, {"name": "fc", "labels": [], "reasons": ["缺 界面验收"]}]}))
PY
)"; has "$ux" '只有 0 处能做界面验收'; ok "界面验收计数不算项目排除了的场所（本机装着 Chrome 也不算） $ux" $?
ok "要界面验收、能做的场所放不下或一处都没有：排队，提示“只有 N 处能做界面验收”和怎么写（任务书写“需要：无界面”，或项目 .factory/config 写 FAC_UI=no）；fac run 排队到点退出 75 也带着这句" $r
# 开头写的 .factory/places（deny 本机）必须收走：后面泵那一节全在本机派活，漏下去就一处也放不下、整节红（负向核对：拿掉这一行，泵一节从“新入队”起红）
rm -f .factory/places "$PB/hostenv/fc"; rmdir "$PB/hostenv" 2>/dev/null
printf 'fh host fh\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/ua _tmp/factory/ub _tmp/factory/uc _tmp/factory/un   # 旧驱动挂回来：12c、12d 照旧（远程当它不探，活只看本机）

# 替身沙箱的 PATH 只放点名的几个命令。macOS 没有原生 timeout，PATH 里那个是 scripts/compat/timeout（python3 脚本）：
# 只链它的话沙箱里没有 python3，一跑就 127。这时写个小包装，用绝对路径叫 python3，沙箱里照样看不到 python3
sysln() { local d="$1" c p py; shift; py="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; case "$py" in /*) ;; *) py="$(command -v python3)";; esac   # pyenv 的 shim 自己还要 grep/awk/tr，受控 PATH 里跑不起来；放解释器真身
  mkdir -p "$d"; for c in "$@"; do p="$(command -v "$c")"; [ "$c" = python3 ] && p="$py"
  if [ "$c" = timeout ] && { [ -z "$p" ] || [ "$p" = "$H/scripts/compat/timeout" ]; }; then rm -f "$d/timeout"; printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "$py" "$H/scripts/compat/timeout" > "$d/timeout"; chmod +x "$d/timeout"
  else ln -sf "$p" "$d/$c"; fi; done; }
# 12c. 机器上有 Java、工人的沙箱里看不到（家目录被遮住）：探测进这家工人自己的环境里跑（启动脚本的 --probe）。fac plan 报“沙箱里 Java 不能跑”、不放活；
#      工具放进 FAC_TOOLS_DIR 就放，说明行写明“工具按 zcode 沙箱里探的算”；探测没跑起来当工具都没有；启动脚本没实现 --probe 的照机器探测走，和老行为一样。
#      替身沙箱不靠跑自检的机器装了什么：工人只看得到开放的工具目录（FAC_TOOLS_DIR 下的 */bin）和旁边 sys/ 里的几个核心命令，
#      机器上的 java、node 一律看不到——不用真 bwrap、不碰真凭据。
#      （负向核对：placing 不拿沙箱结果盖工具，a 红；没实现 --probe 的启动脚本也去叫，c 红；探测没跑起来仍照机器算，d 红；
#        fac resources 又去探工人沙箱、表里又注“沙箱里缺”，e 红；随带的 zcode 的 --probe 不带 FAC_TOOLS_DIR、不原样回退出码、或去调模型，f 红）
ZT="$T/boxt"; ZB="$T/zb"; mkdir -p "$HOME/sdk/jdk/bin" "$ZT/sys" "$ZB/tools/jdk/bin" "$ZB/bin"
printf '#!/bin/sh\nexit 0\n' > "$HOME/sdk/jdk/bin/java"; chmod +x "$HOME/sdk/jdk/bin/java"
sysln "$ZT/sys" bash sh sed timeout
cat > "$ZT/zcode" <<'E'
#!/usr/bin/env bash
# 替身沙箱：工人只看得到开放的工具目录（FAC_TOOLS_DIR 下的 */bin）和 FAKE_BOX_SYS 里的几个核心命令；--probe 在同一个沙箱里跑
set -u
np="${FAKE_BOX_SYS:?替身沙箱要 FAKE_BOX_SYS 指给它的核心命令目录}"
for d in "${FAC_TOOLS_DIR:-$HOME/fac/tools}"/*/bin; do [ -d "$d" ] && np="$np:$d"; done
[ "${1:-}" = --probe ] || { echo "替身沙箱只接 --probe" >&2; exit 2; }
PATH="$np"; export PATH
timeout "${FAC_PROBE_TIMEOUT:-20}" bash -c "${2:-:}"
E
chmod +x "$ZT/zcode"; cp "$ZT/zcode" "$EN/zcode"
mkdir -p _tmp/factory/bx1; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/bx1/brief.md
BX() { rm -rf "$CF/probe" "$CF/leases"; env PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZT/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_LOCAL_RUN=on "$@" bash "$F" plan bx1 zcode 审查 > "$T/o" 2>&1; }
BX; a1=$?
grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o" && grep -q '^决定：排队' "$T/o" && [ "$a1" = 1 ]; a=$?
BX FAC_TOOLS_DIR="$HOME/sdk"; b1=$?
grep -q '^本机：空出 cpu 4.0、内存 8.0G（工具按 zcode 沙箱里探的算）' "$T/o" && grep -q '^决定：local' "$T/o" && [ "$b1" = 0 ]; b=$?
[ "${a1}${b1}${a}${b}" = 1000 ]; r=$?; [ $r = 0 ] || { echo "--12c 沙箱 ${a1}${b1}${a}${b}--"; cat "$T/o"; }
ok "机器上有 Java、工人的沙箱里看不到：fac plan 报“沙箱里 Java 不能跑”不放活；工具放进 FAC_TOOLS_DIR 就放，并写明工具按沙箱里探的算" $r
# c. 没实现 --probe 的启动脚本（老脚本）：不拿 --probe 去叫它，工具照机器探测算（负向核对：engine_probes 恒真，c 红）
cp "$EN/engb" "$EN/zcode"; BX; c1=$?
grep -q '^本机：空出 cpu 4.0、内存 8.0G$' "$T/o" && grep -q '^决定：local' "$T/o" && ! grep -q '沙箱' "$T/o" && [ "$c1" = 0 ]; c=$?
[ "${c1}${c}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12c 老脚本 ${c1}${c}--"; cat "$T/o"; }
ok "启动脚本没实现 --probe：fac 不叫它，派工照原来的机器探测走" $r
# d. 探测没跑起来（沙箱起不来）：不认识当不行，原因里写明
printf '#!/usr/bin/env bash\n[ "$1" = --probe ] && exit 3\nexit 2\n' > "$EN/zcode"; chmod +x "$EN/zcode"; BX; d1=$?
grep -q '^本机：差 构建:java（zcode 的 --probe 没跑起来（退出 3）：沙箱里看得到什么不知道，按没有算）' "$T/o" && grep -q '^决定：排队' "$T/o" && [ "$d1" = 1 ]; d=$?
[ "${d1}${d}" = 10 ]; r=$?; [ $r = 0 ] || { echo "--12c 探测失败 ${d1}${d}--"; cat "$T/o"; }
ok "工人的 --probe 没跑起来：工具当都没有，不放活，原因写明退出码" $r
# e. fac resources 不探工人沙箱、表里不留“沙箱里缺”的注记：沙箱结果单独缓存，只在派工判 构建:… 时用（负向核对：probe_all 再探工人沙箱、render_now 再注一行，e 红）
cp "$ZT/zcode" "$EN/zcode"; rm -rf "$CF/probe"
PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZT/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" python3 "$H/scripts/places.py" --now > "$T/o2" 2>&1
grep '^本机' "$T/o2" | grep -q '构建:java' && ! grep '^本机' "$T/o2" | grep -q '沙箱' && [ ! -e "$CF/probe/box" ]; e=$?
ok "fac resources 不探工人沙箱，表里不留“沙箱里缺”的旧注记" $e
# f. 随带的 zcode 的 --probe：FAC_TOOLS_DIR 下的 */bin 进 PATH；输出、退出码原样带回；不调模型（PATH 上放一个会留记号的假 zcode）
printf '#!/bin/sh\necho fake-fac-tool\n' > "$ZB/tools/jdk/bin/facfake"; printf '#!/bin/sh\necho called >> "%s/called"\n' "$ZB" > "$ZB/bin/zcode"; chmod +x "$ZB/tools/jdk/bin/facfake" "$ZB/bin/zcode"
PATH="$ZB/bin:/usr/bin:/bin" FAC_TOOLS_DIR="$ZB/tools" "$H/scripts/engines/zcode" --probe 'facfake; echo 看得到' > "$T/o3" 2>&1; f1=$?
grep -qx 'fake-fac-tool' "$T/o3" && grep -qx '看得到' "$T/o3" && [ "$f1" = 0 ]; f2=$?
PATH="$ZB/bin:/usr/bin:/bin" "$H/scripts/engines/zcode" --probe 'facfake' >/dev/null 2>&1; [ $? = 127 ]; f3=$?   # 没设 FAC_TOOLS_DIR：工具目录不放进来
PATH="$ZB/bin:/usr/bin:/bin" "$H/scripts/engines/zcode" --probe 'echo err >&2; exit 7' > "$T/o4" 2> "$T/e4"; [ $? = 7 ] && grep -qx err "$T/e4"; f4=$?
FAC_PROBE_TIMEOUT=1 "$H/scripts/engines/zcode" --probe 'sleep 3'; [ $? = 124 ]; f5=$?
[ ! -e "$ZB/called" ]; f6=$?
[ "${f1}${f2}${f3}${f4}${f5}${f6}" = 000000 ]; r=$?; [ $r = 0 ] || { echo "--12c zcode ${f1}${f2}${f3}${f4}${f5}${f6}--"; cat "$T/o3" "$T/o4" "$T/e4" 2>/dev/null; }
ok "随带的 zcode 的 --probe：FAC_TOOLS_DIR 进 PATH，输出和退出码原样带回，超时 124，不调模型" $r
# g. 远程 prepare 在 kit 里起 --probe：没有 fac 补的 PATH（远程可能是 macOS：没有 timeout 命令，readlink 也没有 -f）。走 kit 里带的 compat
#    （fac-path.sh 旁边的 compat/timeout，push 凑 kit 时拷的），经软链接叫也找得到 fac-path.sh（负向核对：--probe 照写 timeout、拿 readlink -f 找目录，g 红）
KG="$ZB/kitg"; mkdir -p "$KG/compat" "$ZB/gbin" "$ZB/gbin2" "$ZB/glink"
cp "$H/scripts/engines/fac-path.sh" "$KG/"; cp "$H/scripts/compat/timeout" "$KG/compat/"; cp "$H/scripts/engines/zcode" "$KG/engine"; cp "$H/scripts/engines/engine-lib.sh" "$H/scripts/engines/engine-relay.py" "$H/scripts/engines/engine-prompt.py" "$H/scripts/engines/engine-classify.py" "$H/scripts/engines/safety-header.md" "$KG/"
for b in gbin gbin2; do sysln "$ZB/$b" bash sed dirname sleep python3 cat mkdir env rm; done; ln -s "$(command -v readlink)" "$ZB/gbin/readlink"   # 探测自己建的临时目录收尾要用 rm（engine-lib.sh 的 faceng_probe），薄 PATH 里也得有
printf '#!/bin/sh\nfor a in "$@"; do case "$a" in -f) echo "readlink: illegal option -- f" >&2; exit 1;; esac; done\nexec %s "$@"\n' "$(command -v readlink)" > "$ZB/gbin2/readlink-nof"; chmod +x "$ZB/gbin2/readlink-nof"; ln -s "$ZB/gbin2/readlink-nof" "$ZB/gbin2/readlink"
ln -s "$KG/engine" "$ZB/glink/zc"
PATH="$ZB/gbin" bash "$ZB/glink/zc" --probe 'echo 看得到; exit 5' > "$T/o5" 2> "$T/e5"; [ $? = 5 ] && grep -qx '看得到' "$T/o5" && [ ! -s "$T/e5" ]; g1=$?   # PATH 里没有 timeout：走 kit 里的 compat
PATH="$ZB/gbin2" bash "$ZB/glink/zc" --probe 'echo 看得到' > "$T/o6" 2>&1; [ $? = 0 ] && grep -qx '看得到' "$T/o6"; g3=$?   # readlink 没有 -f（旧 macOS 的样子）
PATH="$ZB/gbin" FAC_PROBE_TIMEOUT=1 bash "$ZB/glink/zc" --probe 'sleep 3'; [ $? = 124 ]; g4=$?   # 封顶还是 124（compat 的 timeout 超时也退 124）
PATH="$ZB/gbin" FAC_PATH_SH="$H/scripts/engines/fac-path.sh" bash "$H/scripts/engines/zcode" --probe 'echo 看得到; exit 6' > "$T/o7" 2>&1; [ $? = 6 ] && grep -qx '看得到' "$T/o7"; g5=$?   # 本机：PATH 里也没有 timeout（macOS），fac 给的 fac-path.sh 是仓库那份——compat 在它上一级（scripts/compat），不在 engines/ 旁边
[ "${g1}${g3}${g4}${g5}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12c kit 里的 --probe ${g1}${g3}${g4}${g5}--"; cat "$T/o5" "$T/e5" "$T/o6" "$T/o7" 2>/dev/null; }
ok "远程在 kit 里起 --probe（没有 fac 补的 PATH，readlink 没有 -f）：走 kit 里带的 compat，输出和退出码原样带回，超时 124；本机没有 timeout 命令时找仓库里的 scripts/compat" $r
cp "$EN/engb" "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/bx1 "$HOME/sdk" "$ZT" "$ZB"

# 12d. 沙箱结果单独缓存：自己的有效期（10 分钟）、跨活共用，键含这处、这家工人、FAC_TOOLS_DIR 的有效值、启动脚本的指纹。
#      排队每轮 fresh 重估只重探机器，不重探沙箱；工具目录换了、启动脚本改了才重探（负向核对：fresh 也重探沙箱，g 红；缓存键不带工具目录，h 红；不带指纹，i 红）
mkdir -p "$HOME/sdk/jdk/bin" "$HOME/sdk2"; printf '#!/bin/sh\nexit 0\n' > "$HOME/sdk/jdk/bin/java"; chmod +x "$HOME/sdk/jdk/bin/java"
ZD="$T/boxd"; mkdir -p "$ZD/sys" "$ZD/eng"; sysln "$ZD/sys" bash sh sed timeout mkdir
# 替身沙箱（本机和远程 kit 里同一份）：工人只看得到开放的工具目录和几个核心命令（本机 FAKE_BOX_SYS，远程 ~/fac/sys），PATH 照 fac-path.sh 补；--probe 在同一个沙箱里跑，每叫一次记一笔
mkzd() { cat > "$ZD/eng/zcode" <<E
#!/usr/bin/env bash
# $1
set -u
[ "\${1:-}" != --probe ] || echo probe >> "\${BOX_LOG:-/dev/null}"
fp="\${FAC_PATH_SH:-\$(cd "\$(dirname "\$0")" && pwd -P)/fac-path.sh}"
PATH="\${FAKE_BOX_SYS:-\$HOME/fac/sys}"; export PATH   # 家目录整个遮住：PATH 里只剩几个核心命令，再照 fac-path.sh 把工具目录加进来
. "\$fp"
fac_path
[ "\${1:-}" = --probe ] || { mkdir -p "\$3"; echo 替身工人报告 > "\$3/stdout.txt"; exit 0; }
if [ -e "\$HOME/.probe-hang" ]; then timeout 2 bash -c "sleep 9"; else timeout 2 bash -c "\${2:-:}"; fi   # 挂了标记的家：探测命令卡住，靠启动脚本自己的封顶超时退出 124
E
chmod +x "$ZD/eng/zcode"; cp "$ZD/eng/zcode" "$EN/zcode"; }
mkzd "替身沙箱"
# mkhome <假远程的家> <沙箱里看得到的核心命令>：这台假远程有工人命令；工人只看得到 ~/fac/sys 里列的几个命令
mkhome() { d="$1"; shift; mkdir -p "$d/.local/bin" "$d/fac/sys" "$d/.config/factory"; printf '#!/bin/sh\necho x\n' > "$d/.local/bin/zcode"; chmod +x "$d/.local/bin/zcode"; sysln "$d/fac/sys" "$@"; }
mkdir -p _tmp/factory/bx1; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/bx1/brief.md
BXD() { rm -rf "$CF/leases"; env PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" BOX_LOG="$T/boxlog" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_LOCAL_RUN=on "$@" bash "$F" plan bx1 zcode 审查 > "$T/o" 2>&1; }
cnt() { wc -l < "$T/boxlog" | tr -d ' '; }
: > "$T/boxlog"; rm -rf "$CF/probe"; BXD FAC_TOOLS_DIR="$HOME/sdk"; [ "$(cnt)" = 1 ] && grep -q '^决定：local' "$T/o"; f=$?
BXD FAC_TOOLS_DIR="$HOME/sdk"; [ "$(cnt)" = 1 ]; g=$?   # 换了工具目录、改了启动脚本才重探；排队的每轮重估走的也是这个 box_result，它没有 fresh
BXD FAC_TOOLS_DIR="$HOME/sdk2"; [ "$(cnt)" = 2 ] && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o"; h=$?   # sdk2 里没有 java：缓存键变了重探，不放，说沙箱里缺
mkzd "替身沙箱，改过一行"; BXD FAC_TOOLS_DIR="$HOME/sdk2"; [ "$(cnt)" = 3 ]; i=$?   # 启动脚本改了：指纹变了，重探
python3 - "$H" <<'PYBOXD'
import inspect,sys
sys.path.insert(0,sys.argv[1]+"/scripts"); import places, placing
sys.exit(0 if "fresh" not in inspect.signature(places.box_result).parameters and "box" not in inspect.signature(places.probe_all).parameters and "box" not in inspect.signature(places.probe_place).parameters else 1)
PYBOXD
j=$?   # 沙箱探测不从机器探测走：机器探测的 fresh、缓存文件都碰不到它（负向核对：box_result 认 fresh，或 probe_place 又带 box，红）
# 全局 config 里的 FAC_TOOLS_DIR 也进有效值：没给环境变量时读它（只由 fac-path.sh 的 fac_tools_dir 算，places.tools_dir 问的是同一个函数），沙箱缓存的键跟着变
#      （负向核对：places.tools_dir 退回自己算、只认环境变量，n 红；box_result 的键不带它，m 红）
mv "$CF/config" "$T/config.keep" 2>/dev/null || :; rm -rf "$CF/probe"; : > "$T/boxlog"; printf 'FAC_TOOLS_DIR=%s\n' "$HOME/sdk" > "$CF/config"
BXD; [ "$(cnt)" = 1 ] && grep -q '^决定：local' "$T/o"; k=$?   # 没给环境变量：读全局 config，沙箱里看得到 java，放
BXD; [ "$(cnt)" = 1 ]; l=$?   # 值没变：缓存命中，不重探
printf 'FAC_TOOLS_DIR=%s\n' "$HOME/sdk2" > "$CF/config"; : > "$T/boxlog"; BXD; [ "$(cnt)" = 1 ] && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o"; m=$?   # 改了全局 config：同一处的缓存不再命中，重探，sdk2 里没有 java
env -u FAC_TOOLS_DIR python3 -c 'import sys; sys.path.insert(0, sys.argv[1]+"/scripts"); import places; sys.exit(0 if places.tools_dir() == sys.argv[2] else 1)' "$H" "$HOME/sdk2"; nq=$?   # fac 没经手（它会把 config 里的值导出成环境变量）也读得到：问的是 fac_tools_dir
printf 'FAC_TOOLS_DIR=%s\n' "$HOME/sdk" > "$CF/config"; : > "$T/boxlog"; BXD FAC_TOOLS_DIR="$HOME/sdk2"; [ "$(cnt)" = 0 ] && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o"; o=$?   # 环境变量盖过全局 config：有效值还是 sdk2，上面那份缓存接着用，不重探
rm -f "$CF/config"; [ -e "$T/config.keep" ] && mv "$T/config.keep" "$CF/config"
mkzd "替身沙箱"
[ "${f}${g}${h}${i}${j}${k}${l}${m}${nq}${o}" = 0000000000 ]; r=$?; [ $r = 0 ] || { echo "--12d 缓存 放=$f 再估=$g 换目录=$h 改脚本=$i 不走机器探测=$j 读config=$k 同值命中=$l 改config=$m 直接问=$nq 环境变量优先=$o--"; cat "$T/o"; }
ok "沙箱结果单独缓存：再估一回不重探沙箱（排队的 fresh 重估同一条路）；换了 FAC_TOOLS_DIR（环境变量的、全局 config 里的）、改了启动脚本才重探" $r

# 12e. 远程 prepare 闸（启动模型以前）：先按机器事实选场所、推 kit；驱动的 prepare 在这家工人自己的沙箱里把工具真跑一遍，这件活明写要的工具缺了就失败——
#      冷却这处、换一处重选，结果进缓存给下一轮选场所用（负向核对：prepare 不探（grep --probe 那行改成直接 exit 0），fh1 不冷却、第一回就白跑，b 红；fac run 不转交结果（boxput 那行拿掉），plan 还说 fh1 能放，c 红）
DRH="${DRH:-$T/driver-remote-home}"; git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
mkdir -p "$DRH/.local/bin" "$DRH/fac/sys"; printf '#!/bin/sh\necho x\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
sysln "$DRH/fac/sys" bash sh sed timeout mkdir
# 远程工具目录按远程自己的值：fh2 的 ~/.config/factory/config 写了 FAC_TOOLS_DIR，它的沙箱里看得到 java；fh1 没写，看不到
DR2="$T/driver-remote-home2"; mkhome "$DR2" bash sh sed timeout mkdir; mkdir -p "$DR2/fac/sdk/jdk/bin"; printf '#!/bin/sh\nexit 0\n' > "$DR2/fac/sdk/jdk/bin/java"; chmod +x "$DR2/fac/sdk/jdk/bin/java"; printf 'FAC_TOOLS_DIR=~/fac/sdk\n' > "$DR2/.config/factory/config"
printf 'fh1 host fh1\nfh2 host fh2\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rb1; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/rb1/brief.md
DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 env -u FAC_NO_QUEUE FAC_QUEUE_MAX=5 bash "$F" run zcode rb1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O71=_tmp/factory/rb1/out-zcode
[ "$a" = 0 ] && grep -qx '场所：fh2（host）' "$O71/placement.txt" && grep -q 'prepare 失败' "$O71/placement.txt" && [ -f "$CF/leases/cooldowns/fh1__schedproj" ] && grep -q 替身工人报告 "$O71/stdout.txt" && grep -q '"java": "ok"' "$CF/probe/box/fh2__zcode" && grep -q "\"tools\": \"$DR2/fac/sdk\"" "$CF/probe/box/fh2__zcode"; b=$?
PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan rb1 zcode 审查 > "$T/o2" 2>&1
grep -q '^远程 fh1：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o2" && grep -q '^远程 fh2：空出 cpu .*（工具按 zcode 沙箱里探的算）' "$T/o2" && grep -q '^决定：host:fh2' "$T/o2"; c=$?
[ "${b}${c}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12e 闸 ${a} 流程=$b plan=$c--"; head -30 "$T/o" | cut -c1-300; cat "$O71/placement.txt" 2>/dev/null | cut -c1-300; head -8 "$T/o2" | cut -c1-300; head -c 600 "$O71/driver-prepare.log" 2>/dev/null; }
ok "远程 prepare 闸：沙箱里缺这件活要的工具就失败，冷却这处、换一处重选；结果进缓存，fac plan 下一轮直接说沙箱里缺；远程工具目录按远程自己的值" $r
# 远程那边的有效值由机器探测带回来（探测行的 tools=），prepare 记进沙箱缓存的和它对得上；那边改了 config，机器重探带回新值，同一处的沙箱缓存不再命中
#      （负向核对：探测脚本不打 tools，d1 红；box_result 不拿机器探测的值比，d2、d3 红）
grep -q "\"tools\": \"$DR2/fac/sdk\"" "$CF/probe/fh2" && grep -q "\"tools\": \"$DR2/fac/sdk\"" "$CF/probe/box/fh2__zcode"; d1=$?
PATH="$PB:$PATH" PCLI_ZCODE=yes DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" python3 - "$H" <<'PYBXT'; d2=$?
import sys; sys.path.insert(0, sys.argv[1]+"/scripts"); import places
p = {"name": "fh2", "type": "host", "conn": "fh2", "opts": []}
sys.exit(0 if places.box_result(p, "zcode") else 1)   # 值对得上：命中
PYBXT
printf 'FAC_TOOLS_DIR=~/fac/nosuch\n' > "$DR2/.config/factory/config"   # 那边改了 config
PATH="$PB:$PATH" PCLI_ZCODE=yes DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" python3 - "$DR2" "$H" <<'PYBXT'; d3=$?
import sys; sys.path.insert(0, sys.argv[2]+"/scripts"); import places
p = {"name": "fh2", "type": "host", "conn": "fh2", "opts": []}
r = places.probe_place(p, fresh=True)   # 机器重探：带回来那边的有效值
sys.exit(0 if (r.get("facts") or {}).get("tools") == sys.argv[1]+"/fac/nosuch" else 1)
PYBXT
PATH="$PB:$PATH" PCLI_ZCODE=yes DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" python3 - "$H" <<'PYBXT'; d4=$?
import sys; sys.path.insert(0, sys.argv[1]+"/scripts"); import places
p = {"name": "fh2", "type": "host", "conn": "fh2", "opts": []}
sys.exit(0 if places.box_result(p, "zcode") is None else 1)   # 对不上了：同一处的沙箱缓存不再命中
PYBXT
[ "${d1}${d2}${d3}${d4}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12e 工具目录 探测带回=$d1 命中=$d2 重探=$d3 不再命中=$d4--"; }
ok "远程的 FAC_TOOLS_DIR 有效值由机器探测带回来：prepare 记的和它对得上；那边改了 config，机器重探后同一处的沙箱缓存不再命中" $r
rm -rf "$CF/leases" "$CF/probe"

# 12f. 要构建工具的远程活，“不知道”就按不能接，三种原因各一句：探失败（出错、超时）、工人没实现 --probe、驱动不探工人沙箱（负向核对：不知道也放，各自红）
mkhome "$T/drh-err" bash sh sed mkdir; touch "$T/drh-err/.probe-hang2"   # 没有 timeout：--probe 起不来，退出 127
mkhome "$T/drh-hang" bash sh sed timeout mkdir sleep; touch "$T/drh-hang/.probe-hang"   # --probe 卡住：2 秒封顶，退出 124
printf 'fb host fb\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rb2; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/rb2/brief.md
DRIVER_REMOTE_HOME="$T/drh-err" PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode rb2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
grep -q '^远程 fb：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:java（zcode 的 --probe 没跑起来（退出 127）：沙箱里看得到什么不知道，按没有算）' _tmp/factory/rb2/out-zcode/placement.err && [ "$a" = 75 ]; b=$?
rm -rf "$CF/leases" "$CF/probe"; printf 'fc host fc\n' > "$CF/places"
DRIVER_REMOTE_HOME="$T/drh-hang" PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode rb2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; c=$?
grep -q '^远程 fc：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:java（zcode 的 --probe 超时：沙箱里看得到什么不知道，按没有算）' _tmp/factory/rb2/out-zcode/placement.err && [ "$c" = 75 ]; d=$?
[ "${b}${d}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12f 探失败 出错=$b 超时=${d}（${a} ${c}）--"; tail -5 _tmp/factory/rb2/out-zcode/placement.err 2>/dev/null | cut -c1-260; head -12 "$T/o" | cut -c1-260; }
ok "远程探失败（出错、超时）：当工具都没有，不放，原因写明是没跑起来还是超时" $r
rm -rf "$CF/leases" "$CF/probe"; printf 'fh1 host fh1\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; cp "$EN/engb" "$EN/zcode"
PJAVA=ok PCLI_ZCODE=yes PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" bash "$F" plan rb2 zcode 审查 > "$T/o" 2>&1
grep -q '^远程 fh1：差 构建:java（zcode 的启动脚本没实现 --probe：远程的沙箱里看得到什么不知道，按不能接）' "$T/o" && grep -q '^本机：空出 cpu 4.0、内存 8.0G$' "$T/o" && grep -q '^决定：local' "$T/o"; b=$?   # 本机照旧按机器探测算
mkzd "替身沙箱"; printf 'rc=0\n' > "$CF/ext/remote.sh"
rm -rf "$CF/probe"; PJAVA=ok PCLI_ZCODE=yes PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" bash "$F" plan rb2 zcode 审查 > "$T/o" 2>&1
grep -q '^远程 fh1：差 构建:java（这处的驱动在 prepare 里不探 zcode 的沙箱：看得到什么不知道，按不能接）' "$T/o" && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o" && grep -q '^决定：排队' "$T/o"; c=$?
[ "${b}${c}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12f 没实现=$b 驱动不探=$c--"; head -8 "$T/o" | cut -c1-260; }
ok "要构建工具的远程活，不知道就按不能接：工人没实现 --probe、驱动不探工人沙箱各写一句；本机照旧按机器探测算" $r
rm -f "$CF/ext/remote.sh"; rm -rf "$CF/leases" "$CF/probe"

# 12h. 磁盘剩余、inode 剩余都有下限（FAC_DISK_MIN 缺省 5G、FAC_INODE_MIN 缺省 10%）：低于下限的场所不派，出局原因写清是哪一样、要多少、此刻多少；
#      fac health 本机和各处都报这两样，低于下限的标【要处理】并退出 1（真机出过：磁盘只用 25%，inode 用光 100%，探测只看剩余空间）
#      （负向核对：eval_place 不调 places.low_space，头一条里 fslow、flow 照旧“空出”，红；fac health 不列 --space 的输出，后两条红）
pl_bak="$(cat "$CF/places" 2>/dev/null)"; mg_bak="$(cat "$CF/migrate" 2>/dev/null)"; mkdir -p "$PB/hostenv"; printf 'PIFREE=10000\n' > "$PB/hostenv/fslow"; printf 'PDISK=2\n' > "$PB/hostenv/flow"   # fslow 的 inode 只剩 1%；flow 的磁盘只剩 2G
printf 'fok host fok\nfslow host fslow\nflow host flow\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=40 inodefree=80" bash "$F" plan bi1 zcode 审查 > "$T/o" 2>&1
grep -q '^远程 fslow：inode 剩余不够（要 ≥10%，此刻 1%）$' "$T/o" && grep -q '^远程 flow：磁盘剩余不够（要 ≥5G，此刻 2G）$' "$T/o" && grep -q '^远程 fok：空出 cpu' "$T/o" && ! grep -q 'inode' <(grep '^远程 fok' "$T/o"); bi1=$?
PATH="$PB:$PATH" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=40 inodefree=80" bash "$F" health > "$T/o2" 2>&1; bi2=$?
has "$(cat "$T/o2")" '磁盘和 inode：本机 磁盘剩 40G、inode 剩 80%' && has "$(cat "$T/o2")" '【要处理】磁盘和 inode：fslow inode 剩余不够（要 ≥10%，此刻 1%）（下限 5G、10%）' && has "$(cat "$T/o2")" '【要处理】磁盘和 inode：flow 磁盘剩余不够（要 ≥5G，此刻 2G）（下限 5G、10%）' && [ "$bi2" = 1 ]; bi2=$?
rm -rf "$CF/probe"; PATH="$PB:$PATH" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=1 inodefree=5" bash "$F" plan bi2 zcode 审查 > "$T/o3" 2>&1   # 本机的读数走探测缓存：换了钉的数要先清缓存
grep -q '^本机：磁盘剩余不够（要 ≥5G，此刻 1G）；inode 剩余不够（要 ≥10%，此刻 5%）$' "$T/o3"; bi3=$?
[ "${bi1}${bi2}${bi3}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12h 出局=$bi1 health=$bi2 本机=$bi3--"; grep -E '^(远程|本机)|磁盘和 inode' "$T/o" "$T/o2" "$T/o3" | cut -c1-240; }
ok "磁盘、inode 低于下限的场所不派，原因写清哪一样、要多少、此刻多少；fac health 本机和各处都报这两样，低于下限标【要处理】并退出 1" $r
# 12h3. 自己加的工人（同一个 CLI 换个模型）：启动脚本写“# 用的命令：pi”，远程照 pi 找；没写的照名字找，差 工人。授权也收得下这个名字
#      （负向核对：placing 照家名查 cli.，第一条变成差 工人:emb1，红）
printf 'fok host fok\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; mkdir -p "$CF/engines"
printf '#!/usr/bin/env bash\n# 用的命令：pi\nexit 0\n' > "$CF/engines/emb1"; printf '#!/usr/bin/env bash\nexit 0\n' > "$CF/engines/emb2"; chmod +x "$CF/engines/emb1" "$CF/engines/emb2"
python3 "$H/scripts/places.py" --grant 'emb1 * 自动' > "$T/o" 2>&1; c1=$?; printf 'emb2 * 自动\n' >> "$CF/migrate"
for e in emb1 emb2; do PCLI_PI=yes PATH="$PB:$PATH" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=40 inodefree=80" bash "$F" plan cl1 "$e" 审查 > "$T/o-$e" 2>&1; done
grep -q '^emb1 \* 自动' "$CF/migrate" && [ "$c1" = 0 ] && grep -q '^远程 fok：空出 cpu' "$T/o-emb1" && grep -q '^远程 fok：.*差 工人:emb2' "$T/o-emb2"; r=$?; [ $r = 0 ] || { cat "$T/o"; grep -h '^远程' "$T/o-emb1" "$T/o-emb2"; }
ok "自己加的工人写明用的是哪个命令：远程照那个命令找、能派；没写的照名字找" $r
rm -f "$CF/engines/emb1" "$CF/engines/emb2"; rm -rf "$CF/probe"; printf 'fok host fok\nfslow host fslow\nflow host flow\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"
# 12h2. fac health --space 头一回（没有缓存）逐处并行探：连不上的每处要等满探测超时，串着一处处问，场所多了明显拖慢。三处各慢 5 秒，并行六七秒出齐，慢机器上十秒左右（串着问要 15 秒以上；原来各慢 2 秒、限 5 秒，macOS CI 上并行也跑了 6 秒，误红过）
#      （负向核对：space_report 改回 for 循环逐处 probe_place，这条要 15 秒以上，红）
rm -rf "$CF/probe"; t0="$(date +%s)"; PATH="$PB:$PATH" SSH_DELAY=5 FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=40 inodefree=80" python3 "$H/scripts/places.py" --space > "$T/o4" 2>&1; el=$(( $(date +%s) - t0 ))
[ "$el" -lt 14 ] && [ "$(grep -c '磁盘和 inode：' "$T/o4")" = 4 ] && grep -q '磁盘和 inode：本机 磁盘剩 40G' "$T/o4"; r=$?; [ $r = 0 ] || { echo "--12h2 并行 用时=${el}秒--"; cut -c1-200 "$T/o4"; }
ok "fac health --space 头一回逐处并行探：三处各慢 5 秒，${el} 秒出齐，行序不变（本机在前）" $r
printf '%s\n' "$pl_bak" > "$CF/places"; printf '%s\n' "$mg_bak" > "$CF/migrate"; rm -f "$PB/hostenv/fslow" "$PB/hostenv/flow"; rm -rf "$CF/probe" "$CF/leases"

# 12g. kit 推送是原子的：两件同时往同一处推不同的 kit，远程那份要么全是甲、要么全是乙，推的中途也看不到半份；推完不留临时目录、旧目录；
#      换名加锁：两件挤在“旧 kit 已移走、新 kit 未落位”的窗口时，mv 的目标已是目录，rc=0 却把源嵌进去（k/t），留下 zcode.new.*、后到的那份没生效
#      （负向核对：换 kit 不加锁，两种加锁都换成空操作，5 件同时推就红，见本节末）
#      锁是内核锁（Linux 用 flock，没有 flock 命令的走 python3 的 fcntl；macOS 作业跑的是后一条），挂在换 kit 那个 bash 的描述符上，进程一退内核就放：
#      不留 owner、不判陈旧。锁文件 zcode.flock 和 kit 并排，推完留着不删。拿不到就等到 FAC_KIT_LOCK_WAIT 秒报错退非零；
#      旧的挪不开、新的换不上名都报错，kit 还是原来那一份。占锁的进程被杀（SIGKILL，什么都没来得及清）下一件照常换上；
KA="$T/kitA"; KB="$T/kitB"; mkdir -p "$KA" "$KB"; printf '#!/bin/sh\nA\n' > "$KA/zcode"; printf '#!/bin/sh\nA\n' > "$KA/helper.sh"; printf '#!/bin/sh\nB\n' > "$KB/zcode"; printf '#!/bin/sh\nB\n' > "$KB/helper.sh"; chmod +x "$KA"/* "$KB"/*
DR6="$T/drh-kit"; mkhome "$DR6" bash sh sed timeout mkdir; mkdir -p "$SP/_tmp/factory/dr1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SP/_tmp/factory/dr1/brief.md"
KD="$DR6/fac/kit/zcode"; KL="$DR6/fac/kit/zcode.flock"; pids=""; kbad=""; krc=""
MV="$T/mvslow"; mkdir -p "$MV"; printf '#!/usr/bin/env bash\n# 替身 mv：换 kit 那几步之间歇 KIT_MV_SLOW 秒，把“旧 kit 已移走、新 kit 未落位”的窗口撑开；KIT_MV_FAIL_ON=n：这一侧第 n 次调用不动、退出 1\nn=$(cat "$KIT_MV_DIR/n.$PPID" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$KIT_MV_DIR/n.$PPID"\n[ -z "${KIT_MV_FAIL_ON:-}" ] || [ "$n" != "$KIT_MV_FAIL_ON" ] || exit 1\n[ -z "${KIT_MV_SLOW:-}" ] || sleep "$KIT_MV_SLOW"\nexec "%s" "$@"\n' "$(command -v mv)" > "$MV/mv"; chmod +x "$MV/mv"
kithead() { [ "$(sed -n 1p "$KD/engine" 2>/dev/null)" = "export FACENG_NAME='zcode'" ]; }
kitpayload() { tail -n +2 "$KD/engine" 2>/dev/null | cmp -s - "$1"; }
kitok() { [ -f "$KD/engine" ] && [ -f "$KD/helper.sh" ] && [ -f "$KD/runner" ] && [ -f "$KD/fac-path.sh" ] && [ -f "$KD/compat/timeout" ] && cmp -s "$KD/compat/timeout" "$H/scripts/compat/timeout" && kithead && kitpayload "$KD/helper.sh"; }   # 整份一起换上：engine 在，runner、fac-path.sh、compat/timeout（远程 macOS 没有 timeout）就在，而且和 engine 是同一份的
kitlist() { [ "$(ls "$DR6/fac/kit" | tr '\n' ' ')" = 'zcode zcode.flock ' ] && [ -f "$KL" ]; }   # fac/kit 下只有 kit 和锁文件（普通文件，内核锁要它）：没有临时目录、旧目录
for k in "$KA" "$KB"; do DRIVER_REMOTE_HOME="$DR6" RSYNC_SLOW=0.15 PATH="$MV:$PB:$PATH" KIT_MV_DIR="$T" KIT_MV_SLOW=1 FAC_PLACE_CONN=fk FAC_JOB=kg FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/kg/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PROJECT="kitp${k##*/kit}" FAC_ENGINE_SCRIPT="$k/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/kit-${k##*/kit}.log" 2>&1 & pids+="$! "; done   # 各推各的裸仓库：两件同时推同一个裸仓库会撞引用锁，那是 git 的事，这里量的是 kit
while kill -0 $pids 2>/dev/null; do   # 整份一起换上：engine 在，runner、fac-path.sh、helper.sh 就在，而且和 engine 是同一份的
  if [ -e "$KD/engine" ] || [ -e "$KD/helper.sh" ]; then kitok || { sleep 0.05   # 刚看完 engine 在，这份 kit 正被整体换走（目录改名那一瞬）：稍等再核一遍，不在了（旧的挪走了、新的还没落位）或对得上都算过，还在又对不上才算半份
    { { [ ! -e "$KD/engine" ] && [ ! -e "$KD/helper.sh" ]; } || kitok; } || kbad="中途对不上或缺件"; }; fi
done
for p in $pids; do wait "$p" 2>/dev/null; krc+="$? "; done   # 两件都推成：后到的等锁，等到了整体换上去，不是“换不上去就用先到的”
for k in A B; do [ -s "$T/kit-$k.log" ] && kbad="${kbad} $(basename "$T/kit-$k.log" .log)有输出"; done
kitfiles() { find "$KD" -mindepth 1 ! -type f ! -path "$KD/compat"; }   # kit 里除了 compat/ 不该有目录：多出 zcode.new.*（mv 把另一份嵌进去了）就是坏了
kitpayload "$KD/helper.sh" && [ -x "$KD/engine" ] && [ -f "$KD/runner" ] && [ -z "$kbad" ] && [ -z "$(kitfiles)" ] && [ "$krc" = "0 0 " ] && kitlist; r=$?
[ $r = 0 ] || { echo "--12g kit 并发：${kbad}；rc=${krc}；fac/kit 下有 $(ls "$DR6/fac/kit" | tr '\n' ' ')；kit 里多出 $(kitfiles | tr '\n' ' ')--"; head -3 "$T/kit-A.log" "$T/kit-B.log"; }
ok "kit 推送是原子的：两件同时推同一处（换 kit 的窗口撑开），两件都推成，远程那份不混、不缺、不嵌套，推完不留临时目录、旧目录，锁文件 zcode.flock 留着（内核锁要它）" $r
# 锁和失败路径：锁被活着的一方拿着（一个 python3 进程用 fcntl 占着锁文件——和 flock 是同一个内核锁），等到 FAC_KIT_LOCK_WAIT 秒报错退非零、临时目录删掉；
# 旧的挪不开、新的换不上名都报错退出，kit 还是原来那一份
KITX() { env "$@" DRIVER_REMOTE_HOME="$DR6" PATH="$MV:$PB:$PATH" KIT_MV_DIR="$T" FAC_PLACE_CONN=fk FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="${KITXE:-$KA/zcode}" bash "$H/scripts/drivers/remote.sh" push > "$T/kit-x.log" 2>&1; }
kown() { kitpayload "$KA/zcode" && echo A || echo B; }; kown0="$(kown)"
khold() { rm -f "$T/kheld"; python3 -c 'import fcntl, os, sys, time
f = open(sys.argv[1], "a"); fcntl.flock(f, fcntl.LOCK_EX); open(sys.argv[3], "w").write(str(os.getpid())); time.sleep(float(sys.argv[2]))' "$KL" "${1:-30}" "$T/kheld" & khp=$!; kh=0; until [ -s "$T/kheld" ] || [ "$kh" -ge 200 ]; do sleep 0.05; kh=$((kh+1)); done; }   # 起一个进程占着锁，占上了才返回（最多等 10 秒，起不来也不挂着）；khp 是它的 pid
khold 30; KITX FAC_JOB=kx1 FAC_OUT="$SP/_tmp/factory/kx1/out-zcode" FAC_PROJECT=kitx1 FAC_KIT_LOCK_WAIT=1; q1=$?
[ "$q1" != 0 ] && grep -q '等另一件换 kit 的锁超过 1 秒' "$T/kit-x.log" && kitlist && [ "$(kown)" = "$kown0" ] && [ -z "$(kitfiles)" ]; q=$?   # 超时报错；等的时候推上去的临时目录删了，活着的持锁方没被动
kill "$khp" 2>/dev/null; wait "$khp" 2>/dev/null
KITX FAC_JOB=kx2 FAC_OUT="$SP/_tmp/factory/kx2/out-zcode" FAC_PROJECT=kitx2 KIT_MV_FAIL_ON=1; s1=$?   # 旧的 kit 挪不开
[ "$s1" != 0 ] && grep -q '旧的 kit 挪不开' "$T/kit-x.log" && [ "$(kown)" = "$kown0" ]; s=$?
KITX FAC_JOB=kx3 FAC_OUT="$SP/_tmp/factory/kx3/out-zcode" FAC_PROJECT=kitx3 KIT_MV_FAIL_ON=2; u1=$?   # 新的换不上名：旧的挪回原处
[ "$u1" != 0 ] && grep -q '新 kit 换不上名' "$T/kit-x.log" && [ "$(kown)" = "$kown0" ] && kitlist && [ -z "$(kitfiles)" ]; u=$?   # 哪一步失败都不留 zcode.new.*、zcode.old.*，锁文件还在
[ "${q}${s}${u}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12g 锁 超时=${q}（rc=${q1}） 挪不开=${s}（rc=${s1}） 换不上=${u}（rc=${u1}）；fac/kit 下有 $(ls "$DR6/fac/kit" | tr '\n' ' ')；kit 里多出 $(kitfiles | tr '\n' ' ')--"; head -3 "$T/kit-x.log"; }
ok "换 kit 的锁：拿不到就等，等到头报错退非零、不留临时目录；旧的挪不开、新的换不上名都报错退出，kit 还是原来那一份、锁文件还在" $r
# 占锁的进程被杀：SIGKILL，什么都没来得及清。锁在内核里，进程一没就放，下一件不等（缺省要等 60 秒）、不用谁去拆，kit 照常换上。
# 以前 mkdir 锁目录靠认陈旧锁（读 owner、判 pid 在不在、挪开再核）才走得下去，那条路有窗口（等锁的把别人的活锁当陈旧的挪走），现在整套不在了
khold 300; kill -9 "$khp" 2>/dev/null; wait "$khp" 2>/dev/null; ts=$(date +%s)
KITXE="$KB/zcode"; KITX FAC_JOB=kx4 FAC_OUT="$SP/_tmp/factory/kx4/out-zcode" FAC_PROJECT=kitx4; v1=$?; tv=$(( $(date +%s) - ts ))
[ "$v1" = 0 ] && [ "$tv" -lt 30 ] && ! grep -q '等另一件换 kit 的锁' "$T/kit-x.log" && kitpayload "$KB/zcode" && kitlist; v=$?   # 没等；换成乙了；没有陈旧锁可认，也不用认
w=""; for o in 0 0.5 abc; do KITX FAC_JOB=kx5 FAC_OUT="$SP/_tmp/factory/kx5/out-zcode" FAC_PROJECT=kitx5 FAC_KIT_LOCK_WAIT=$o && w+="${o}放行了 "; grep -q '要写 1 以上的整数秒' "$T/kit-x.log" || w+="${o}没说清 "; done; kitlist || w+=留了东西
[ "${v1}${v}" = 00 ] && [ -z "$w" ]; r=$?; [ $r = 0 ] || { echo "--12g 被杀 ${v1}${v}（${tv} 秒） 等锁秒数 ${w}--"; head -3 "$T/kit-x.log"; }
ok "换 kit 的锁是内核锁：占锁的进程被杀，下一件不等就换上；等锁秒数写错当场报错、不留临时目录" $r
# 5 件同时推同一处，连推几轮：以前两个进程挤不进同一个临界区，三个以上才会（等锁的把别人刚拿上的锁当陈旧的挪走）——5 件、每轮都有人先推完退出，才撞得上
pids5=""; k5rc=""; k5bad=""
KIT5() { local dr="${1:-$H/scripts/drivers/remote.sh}" i p kk; k5rc=""; k5bad=""
  for i in 1 2 3 4 5; do kk="$KA"; [ $((i % 2)) = 1 ] || kk="$KB"; DRIVER_REMOTE_HOME="$DR6" RSYNC_SLOW=0.05 PATH="$MV:$PB:$PATH" KIT_MV_DIR="$T" KIT_MV_SLOW="${KIT5SLOW:-0.3}" FAC_PLACE_CONN=fk FAC_JOB="k5$i" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k5$i/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PROJECT="kit5$i" FAC_ENGINE_SCRIPT="$kk/zcode" bash "$dr" push > "$T/kit5-$i.log" 2>&1 & pids5+="$! "; done
  while kill -0 $pids5 2>/dev/null; do
    if [ -e "$KD/engine" ] || [ -e "$KD/helper.sh" ]; then kitok || { sleep 0.05
      { { [ ! -e "$KD/engine" ] && [ ! -e "$KD/helper.sh" ]; } || kitok; } || k5bad="$k5bad 中途对不上或缺件"; }; fi
  done
  for p in $pids5; do wait "$p" 2>/dev/null; k5rc+="$? "; done; pids5=""
  for i in 1 2 3 4 5; do ! grep -qv '残留：' "$T/kit5-$i.log" || k5bad="$k5bad kit5-$i 有输出"; done; }
for kr in 1 2 3; do KIT5; [ "$k5rc" = "0 0 0 0 0 " ] && [ -z "$k5bad" ] || k5bad="${k5bad} 第${kr}轮 rc=${k5rc}"; done
[ -z "$k5bad" ] && kitok && [ -z "$(kitfiles)" ] && kitlist; r=$?; [ $r = 0 ] || { echo "--12g 5 件同时推：${k5bad}；fac/kit 下有 $(ls "$DR6/fac/kit" | tr '\n' ' ')；kit 里多出 $(kitfiles | tr '\n' ' ')--"; head -3 "$T"/kit5-*.log; }
ok "5 件同时推同一处、连推 3 轮：都推成，远程那份不混、不缺、不嵌套，不留临时目录、旧目录，锁文件还在" $r
# 负向核对：换 kit 不加锁（两种加锁都换成空操作），窗口一样撑开，5 件同时推必红：有人挪不开（另一件刚把旧 kit 挪走）、或者嵌进去、或者中途对不上
sed -e 's/flock -w /true -w /' -e 's/python3 -c /true -c /' "$H/scripts/drivers/remote.sh" > "$T/remote-nolock.sh"
KIT5SLOW=1 KIT5 "$T/remote-nolock.sh"
! cmp -s "$T/remote-nolock.sh" "$H/scripts/drivers/remote.sh" && { [ "$k5rc" != "0 0 0 0 0 " ] || [ -n "$k5bad" ] || [ -n "$(kitfiles)" ] || ! kitok; }; r=$?
ok "负向核对：换 kit 不加锁，5 件同时推（窗口撑开）就红：rc=${k5rc}${k5bad:+、$k5bad}" $r
cp "$EN/engb" "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"   # 这几节改过的登记恢复原样，后面的节接着用
rm -rf "$HOME/sdk" "$HOME/sdk2" "$ZD" "$T/drh-err" "$T/drh-hang" "$DR2" "$DR6" "$KA" "$KB" _tmp/factory/bx1 _tmp/factory/rb1 _tmp/factory/rb2

# 12h. 标签里的名到事实里的键只对一处（places.fact_key）：任务书写“需要：python”，机器探测和沙箱探测的事实里都是 python3。
#      远程机器上有、工人的沙箱里也有 python3 就放；沙箱里没有才拦，原因里写“沙箱里 python3 不能跑”（负向核对：prepare 还拿标签的名去 facts 里取，
#      必报“缺 python”、冷却重选，a 红；box_why 还拿标签的名找事实，原因里丢了“沙箱里”那句，b、c 红）
ZD="$T/boxp"; mkdir -p "$ZD/sys" "$ZD/eng"; sysln "$ZD/sys" bash sh sed timeout mkdir
mkzd "替身沙箱"; DRP="$T/drh-py"; mkhome "$DRP" bash sh sed timeout mkdir python3   # 这台假远程的沙箱里看得到 python3
[ -e _tmp/wt-dr ] || git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
printf 'dp host dp\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rp1 _tmp/factory/rp2; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：python\n' > _tmp/factory/rp1/brief.md; cp _tmp/factory/rp1/brief.md _tmp/factory/rp2/brief.md
DRIVER_REMOTE_HOME="$DRP" PPYTHON3=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 env -u FAC_NO_QUEUE FAC_QUEUE_MAX=5 bash "$F" run zcode rp1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a1=$?
O9=_tmp/factory/rp1/out-zcode
grep -qx '场所：dp（host）' "$O9/placement.txt" && ! grep -q '失败' "$O9/placement.txt" && grep -q 替身工人报告 "$O9/stdout.txt" && grep -q '"python3": "ok"' "$CF/probe/box/dp__zcode" && [ ! -e "$CF/leases/cooldowns/dp__schedproj" ]; a2=$?
[ "${a1}${a2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12h 需要 python ${a1} 放=${a2}--"; head -12 "$T/o" | cut -c1-260; cat "$O9/placement.txt" 2>/dev/null | cut -c1-260; head -c 400 "$O9/driver-prepare.log" 2>/dev/null; }
ok "需要：python 照事实里的 python3 核对：远程机器上有、工人的沙箱里也有就放，不冷却、不重选" $r
rm -f "$DRP/fac/sys/python3"   # 沙箱里看不到 python3 了：prepare 失败、冷却；fac plan 的原因里说沙箱里 python3 不能跑
DRIVER_REMOTE_HOME="$DRP" PPYTHON3=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode rp2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; b1=$?
O9=_tmp/factory/rp2/out-zcode
grep -q '远程 zcode 的沙箱里缺 python：机器上有、工人看不到' "$O9/driver-prepare.log" && [ -f "$CF/leases/cooldowns/dp__schedproj" ] && [ "$b1" = 75 ] && [ ! -e "$O9/stdout.txt" ]; b2=$?
PPYTHON3=ok PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan rp2 zcode 审查 > "$T/o2" 2>&1
grep -q '^远程 dp：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:python（机器上探到能跑，zcode 的沙箱里 python3 不能跑）' "$T/o2" && grep -q '^决定：排队' "$T/o2"; b3=$?
rm -rf "$CF/probe"   # 本机重探一遍：上面两回派工时没给本机的替身沙箱指核心命令，记下的那份不作数
PCLI_ZCODE=yes PATH="$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_LOCAL_RUN=on bash "$F" plan rp2 zcode 审查 > "$T/o3" 2>&1
grep -q '^本机：差 构建:python（机器上探到能跑，zcode 的沙箱里 python3 不能跑）' "$T/o3" && grep -q '^决定：排队' "$T/o3"; c=$?
[ "$b1" = 75 ] && [ "${b2}${b3}${c}" = "000" ]; r=$?; [ $r = 0 ] || { echo "--12h 沙箱里没有 rc=${b1} 闸=${b2} plan=${b3} 本机=${c}--"; head -c 400 "$O9/driver-prepare.log" 2>/dev/null; head -8 "$T/o2" "$T/o3" | cut -c1-260; }
ok "需要：python、沙箱里没有 python3：prepare 失败、冷却这处；fac plan 本机和远程的原因都写“机器上探到能跑，zcode 的沙箱里 python3 不能跑”" $r
cp "$EN/engb" "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases" "$ZD" "$DRP" _tmp/factory/rp1 _tmp/factory/rp2   # 改过的登记恢复原样，后面的节接着用

# 12i. 驱动会不会探工人沙箱是声明，不扫源码：插件 driver 的源码里带着 FACBOXJSON 这个词不算数，只认它 meta 的 probe=yes。
#      没声明：要构建工具的活不放（“这处的驱动在 prepare 里不探”）；声明了却没打出一行有效的（没打、不成 JSON）：prepare 退出 0 也当失败，冷却、重选，模型不启动；
#      打了有效的：放，结果进缓存（负向核对：box_gate 退回扫源码，a 红；fac run 不核 boxput 的退出码，b 红）
ZD="$T/boxi"; mkdir -p "$ZD/sys" "$ZD/eng"; sysln "$ZD/sys" bash sh sed timeout mkdir; mkzd "替身沙箱"   # 工人带着 --probe；本机替身沙箱里没有 python3，逼活去插件场所
mkdir -p "$XF/pbox"; PBOX_LOG="$T/pblog"; : > "$PBOX_LOG"
cat > "$XF/pbox/driver" <<'E'
#!/usr/bin/env bash
# 假的插件驱动，照七个动作的契约。prepare 听 PBOX_PREPARE：没给或 silent，退出 0 什么都不打；bad 打一行不成 JSON 的；line 打一行有效的
# （源码里带着 FACBOXJSON 这个词：会不会探只认 meta 的 probe=yes，不扫源码）
echo "$1" >> "${PBOX_LOG:?}"
case "${1:-}" in
  probe) echo "FACPROBE1 type=pbox os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok python3=ok cli.zcode=yes" ;;
  prepare) case "${PBOX_PREPARE:-silent}" in bad) echo 'FACBOXJSON {坏的';; line) echo 'FACBOXJSON {"state": "ok", "rc": 0, "facts": {"python3": "ok"}, "tools": ""}';; esac ;;
  start) printf '替身插件工人报告\n' > "${FAC_OUT:?}/stdout.txt"; echo started ;;
  poll) echo "done rc=0" ;;
esac; exit 0
E
chmod +x "$XF/pbox/driver"
printf 'order.build=6\norder.worker=0\norder.light=0\npolicy=fake-p\nrepo=fake-p\n' > "$XF/pbox/meta"   # 先不写 probe=yes
printf 'pb pbox pb-x\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; printf 'fake-p=yes\n' > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/pb1 _tmp/factory/pb2; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：python\n' > _tmp/factory/pb1/brief.md; cp _tmp/factory/pb1/brief.md _tmp/factory/pb2/brief.md
PCLI_ZCODE=yes PATH="$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" PBOX_LOG="$PBOX_LOG" bash "$F" plan pb1 zcode 审查 > "$T/o" 2>&1
grep -q '^pbox pb：差 构建:python（这处的驱动在 prepare 里不探 zcode 的沙箱：看得到什么不知道，按不能接）' "$T/o" && grep -q '^决定：排队' "$T/o"; a=$?
printf 'probe=yes\n' >> "$XF/pbox/meta"
PBR() { rm -rf "$CF/leases"; PCLI_ZCODE=yes PATH="$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_DRIVER_POLL=0.1 PBOX_LOG="$PBOX_LOG" env -u FAC_NO_QUEUE PBOX_PREPARE="$1" bash "$F" run zcode pb2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; }
O9=_tmp/factory/pb2/out-zcode
PBR silent; b1=$?
grep -q 'prepare 退出 0，标准输出却没有一行有效的 FACBOXJSON' "$O9/driver-prepare.log" && ! grep -qx start "$PBOX_LOG" && [ -f "$CF/leases/cooldowns/pb__schedproj" ] && [ "$b1" = 75 ] && [ ! -e "$O9/stdout.txt" ]; b2=$?
PBR bad; b3=$?
grep -q 'prepare 退出 0，标准输出却没有一行有效的 FACBOXJSON' "$O9/driver-prepare.log" && ! grep -qx start "$PBOX_LOG" && [ "$b3" = 75 ]; b4=$?
rm -rf "$CF/probe"; PBR line; c1=$?
grep -qx start "$PBOX_LOG" && grep -q 替身插件工人报告 "$O9/stdout.txt" && [ "$c1" = 0 ] && [ ! -e "$CF/leases/cooldowns/pb__schedproj" ] && grep -q '"python3": "ok"' "$CF/probe/box/pb__pbox__pb-x__zcode"; c2=$?
[ "${a}${b2}${b4}${c2}" = 0000 ] && [ "${b1}${b3}${c1}" = 75750 ]; r=$?; [ $r = 0 ] || { echo "--12i 没声明=${a} 没打=${b1}/${b2} 不成JSON=${b3}/${b4} 有效=${c1}/${c2}--"; head -6 "$T/o" | cut -c1-260; head -c 400 "$O9/driver-prepare.log" 2>/dev/null; cat "$PBOX_LOG" | tr '\n' ' '; echo; }
ok "驱动会不会探工人沙箱只认插件 meta 的 probe=yes：没声明不放要构建工具的活；声明了却没打出一行有效的 FACBOXJSON，prepare 退出 0 也当失败（冷却、重选、模型不启动）；打了有效的才放、结果进缓存" $r
cp "$EN/engb" "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; : > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases" "$XF/pbox" "$ZD" _tmp/factory/pb1 _tmp/factory/pb2   # 改过的登记恢复原样，后面的节接着用

# 12j. prepare 找工人命令用的是 kit 里那份 fac-path.sh（fac_path cli），和机器探测、远程 runner 同一份 PATH：工人 CLI 只装在远程工具目录（FAC_TOOLS_DIR/*/bin）下、
#      ~/.local/bin 里没有时，机器探测说有，prepare 也找得到，活照派（负向核对：prepare 第一步退回只补 ~/.local/bin，报“远程缺工人命令”、红）
DRQ="$T/drh-cli"; mkdir -p "$DRQ/fac/tools/cli/bin" "$DRQ/.config/factory" "$DRQ/fac/sys"; printf '#!/bin/sh\necho x\n' > "$DRQ/fac/tools/cli/bin/zcode"; chmod +x "$DRQ/fac/tools/cli/bin/zcode"
printf 'FAC_TOOLS_DIR=~/fac/tools\n' > "$DRQ/.config/factory/config"; sysln "$DRQ/fac/sys" bash sh sed timeout mkdir   # 家里没有 .local/bin/zcode
printf 'dq host dq\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rq1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/rq1/brief.md
DRIVER_REMOTE_HOME="$DRQ" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=dq bash "$F" run zcode rq1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
grep -qx '场所：dq（host）' _tmp/factory/rq1/out-zcode/placement.txt && ! grep -q '远程缺工人命令' "$T/o" && grep -q '^报告' _tmp/factory/rq1/out-zcode/stdout.txt && [ "$a" = 0 ]; b=$?
[ "${a}${b}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12j rc=${a} 核=${b}--"; grep -a -v '^排队' "$T/o" | head -6 | cut -c1-260; }
ok "prepare 用 kit 里的 fac-path.sh（fac_path cli）找工人命令：CLI 只装在远程工具目录下也找得到，不再报“远程缺工人命令”" $r
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases" "$DRQ" _tmp/factory/rq1   # 改过的登记恢复原样，后面的节接着用

# 12k. 任务书点名的材料（工作树外的路径、提交、分支）：派之前核读不读得到，清单只认 placing.brief_materials 一处。
#      本机：选场所以前在工人的沙箱里逐条试读（启动脚本的 --probe 一次跑完，只报读得到、读不到），读不到就不放——不登记、不排队，fac run 退出 77，列出哪一条、是什么、在哪读不到、怎么办；
#      没实现 --probe 的在本机直接试读、提醒“沙箱里能不能读到没核”。材料核对命令没跑成（任务书不是 UTF-8）就拒派、带出错误原文，不当成没有材料。
#      只读挂载是白名单，任务书写不进来：缺省只认本项目 _tmp/factory/<活名>/…（不含 _tmp/factory 本身），要多放的写本机 ~/.config/factory/config 的 FAC_RO_ALLOW；
#      家目录、/、家目录下点开头的目录（~/.config、~/.ssh、登录态）、指向家目录的软链接一律不挂，placing.py（ro_never、ro_verdict）和 box/devin 各拦一遍。
#      白名单外的路径不挂，按沙箱里试读的真实结果说话：读得到照派，读不到拦。路径断词：反引号、引号里原样取（中文标点不截），裸写的遇空白、中英文括号和标点结束，~ 当场展开。
#      名字里带换行（引号跨了行）、控制字符的当读不到、不派、说清原因，不进 FAC_RO_PATHS，box/devin 收到控制字符、相对路径的也不挂。本机读不到材料：fac plan 不说排队，照实说“不派：材料读不到”、退 77（和 fac run 一致）。
#      点了工作树外的路径（本机有没有都一样）远程一律出局；提交、分支推到远程（refs/heads/fac/mat-<提交号>，各推各的、不强推共用名，start 在远程工作目录里按原名建本地引用）、prepare 里核，缺了不冷却、换处。
#      替身沙箱：FAKE_BOX_HIDE 里列的路径、提交号、分支名，沙箱里的 test、git 碰到就说不（机器上有，只是沙箱里看不见）——不用真 bwrap；每台假远程可以自己写 ~/.boxhide。
#      长的中文模式一律 LC_ALL=C 去配：UTF-8 的 locale 下 grep 配不上带两层全角括号的那一句（按字节配才稳）。
#      （负向核对：mat_probe 不看 FACMAT1 那行、当都读得到，c 红；ro_never 不认家目录，g、h 红；ro_verdict 不看白名单，a、b、g 红；box/devin 去掉 ro_never 或 ro_ok，h 红；
#        fac 把 material 的失败当“材料数=0”，i 红；eval_place 让本机没有的路径不拦远程，j 红；push 回到按叶名 -f 推，l 红；读不到还去排队或登记，c 的退出码和登记红；
#        引号里的路径到中文标点就截、“不读”后面带引号的不躲开、控制字符的当读得到，f 红；box/devin 的 ro_never 去掉登录态那几行，f、h 红；名单两处不一致，红；start 里 rev-parse 失败就停，l 红）
ZD="$T/boxm"; mkdir -p "$ZD/eng"
mkzm() { cat > "$ZD/eng/zcode" <<E
#!/usr/bin/env bash
# $1
set -u
[ -z "\${FAKE_BOX_HIDE:-}" ] && [ -f "\$HOME/.boxhide" ] && FAKE_BOX_HIDE="\$(cat "\$HOME/.boxhide")"
if [ "\${1:-}" = --probe ]; then FAKE_BOX_HIDE="\${FAKE_BOX_HIDE:-}" timeout 2 bash -c 'hid="\${FAKE_BOX_HIDE:-}"; test() { for h in \$hid; do case "\$*" in *"\$h"*) return 1;; esac; done; for h in \${FAKE_BOX_UNMOUNTED:-}; do case "\${FAC_RO_PATHS:-}" in *"\$h"*) continue;; esac; case "\$*" in *"\$h"*) return 1;; esac; done; command test "\$@"; }; git() { for h in \$hid; do case "\$*" in *"\$h"*) return 1;; esac; done; command git "\$@"; }; '"\${2:-:}"; exit \$?; fi
mkdir -p "\$3"; printf '%s\n' "\${FAC_RO_PATHS:-}" > "\$3/ro.txt"; git -C "\$1" rev-parse --verify -q 'origin/beta^{commit}' > "\$3/ref.txt" 2>/dev/null; echo 替身工人报告 > "\$3/stdout.txt"
E
chmod +x "$ZD/eng/zcode"; cp "$ZD/eng/zcode" "$EN/zcode"; }
mkzm "替身沙箱"
MP="$T/matdir"; mkdir -p "$MP"; echo ref > "$MP/ref.txt"   # 工作树外、白名单外（不在项目 _tmp/factory 下面）、本机存在的路径
mkdir -p _tmp/factory/mother; echo 别的活的报告 > _tmp/factory/mother/report.md   # 白名单里的：别的活的任务目录
rpath() { python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
MR="$(rpath _tmp/factory/mother/report.md)"   # 挂载挂的是真路径
echo x > "$SP/x"; git add -f x; mt="$(git write-tree)"; git rm -q --cached x; rm -f "$SP/x"
mc1="$(git commit-tree "$mt" -p main -m matx)"; mc2="$(git commit-tree "$mt" -p "$mc1" -m maty)"; git update-ref refs/heads/matb "$mc2"; git update-ref refs/remotes/origin/beta main
ms1="$(printf %s "$mc1" | cut -c1-7)"; ms2="$(printf %s "$mc2" | cut -c1-7)"; MSHA="$(git rev-parse main)"   # mc2 在本机分支 matb 上，不在推上去的 drw、main 里
mb() { mkdir -p "_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n材料：%s\n' "$2" > "_tmp/factory/$1/brief.md"; }
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh" .factory/places; rm -rf "$CF/probe" "$CF/leases"
for f in blocked.tsv bypass.tsv; do rm -f "$T/keep-$f"; [ ! -e "_tmp/factory/$f" ] || cp "_tmp/factory/$f" "$T/keep-$f"; done   # 这一节往里记了几行，收尾还原（后面的节按原来的账算）
[ -e _tmp/wt-dr ] || git worktree add -q _tmp/wt-dr -b drw
# 本机派（只在本机）；MHB 是沙箱里看不见的那一样
ML() { local job="$1"; shift; rm -rf "$CF/probe" "$CF/leases"; env PATH="$PB:$PATH" FAC_LOCAL_RUN=on FAKE_BOX_HIDE="${MHB:-}" "$@" bash "$F" run zcode "$job" _tmp/wt-dr 60 审查 > "$T/o" 2>&1; }
nolease() { ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | LC_ALL=C grep -q .; }
hasrow() { awk -F'\t' -v a="$2" -v b="$3" -v c="${4:-}" '$2==a && $3==b && (c=="" || $4==c)' "$1" | LC_ALL=C grep -q .; }   # blocked.tsv、bypass.tsv 的行以时间开头，按列认
PLAN() { local job="$1"; shift; rm -rf "$CF/probe" "$CF/leases"; env PATH="$PB:$PATH" FAC_LOCAL_RUN=on FAKE_BOX_HIDE="${MHB:-}" "$@" bash "$F" plan "$job" zcode 审查 > "$T/op" 2>&1; }
# a. 白名单里的路径（别的活的任务目录）、提交、分支在沙箱里都读得到：照派，FAC_RO_PATHS 只有这一条（挂真路径）；material 把分支的提交号也给了远程驱动
mb ma1 "先读 $SP/_tmp/factory/mother/report.md（材料），基线 ${ms2}，照分支 origin/beta 改。"
m1="$(PATH="$PB:$PATH" python3 "$H/scripts/placing.py" material --root "$SP" --job ma1 --brief _tmp/factory/ma1/brief.md --wt "$SP/_tmp/wt-dr")"; u1=$?
LC_ALL=C grep -qx '材料数=3' <<<"$m1" && [ "$(printf '%s\n' "$m1" | sed -n $'/^RO\t/p' | grep -c .)" = 1 ] && LC_ALL=C grep -qx "RO.$MR" <<<"$m1" && LC_ALL=C grep -q "^JSON..*\"name\": \"origin/beta\", \"ref\": \"refs/remotes/origin/beta\", \"sha\": \"$MSHA\"" <<<"$m1" && [ "$u1" = 0 ]; a0=$?
PLAN ma1; p0=$?
LC_ALL=C grep -q '^决定：local' "$T/op" && ! LC_ALL=C grep -q '材料读不到' "$T/op" && [ "$p0" = 0 ]; p=$?
ML ma1; a1=$?; O=_tmp/factory/ma1/out-zcode
[ "$a1" = 0 ] && LC_ALL=C grep -q 替身工人报告 "$O/stdout.txt" && [ "$(grep -c . "$O/ro.txt")" = 1 ] && LC_ALL=C grep -qx "$MR" "$O/ro.txt"; a2=$?
[ "${a0}${p}${a1}${a2}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12k 白名单里 material=${a0} plan=$p rc=$a1 派=$a2--"; head -6 "$T/op" | cut -c1-300; head -8 "$T/o" | cut -c1-300; printf '%s\n' "$m1" | cut -c1-200; cat "$O/ro.txt" 2>/dev/null; }
ok "任务书点名了白名单里的路径（别的活的任务目录）、提交、分支，沙箱里都读得到：照派，FAC_RO_PATHS 只有这一条（挂真路径），分支带着提交号交给远程驱动" $r
# b. 白名单外的路径：不挂，按沙箱里试读的真实结果说话——读得到照派（FAC_RO_PATHS 是空的）；本机 config 的 FAC_RO_ALLOW 放了才挂；家目录、家目录下点开头的写了 FAC_RO_ALLOW 也不挂
mb mb0 "先读 $MP/ref.txt（材料）。"
PLAN mb0; b1=$?
LC_ALL=C grep -q "^材料：任务书点名了 工作树外的路径 $MP/ref.txt（白名单外，不挂；沙箱里读得到才派）（远程一律出局，只在本机派）$" "$T/op" && LC_ALL=C grep -q '^决定：local' "$T/op" && [ "$b1" = 0 ]; b2=$?
ML mb0; b3=$?; O=_tmp/factory/mb0/out-zcode
[ "$b3" = 0 ] && LC_ALL=C grep -q 替身工人报告 "$O/stdout.txt" && [ "$(grep -c . "$O/ro.txt")" = 0 ]; b4=$?
echo matx > "$HOME/matx.txt"; MH="$(rpath "$HOME/matx.txt")"
mb mb0 "读 ~/. ，再读 ~/matx.txt。"
PLAN mb0 FAC_RO_ALLOW="$MH:$HOME:$HOME/.config"; b5=$?
LC_ALL=C grep -q "^材料：任务书点名了 工作树外的路径 ${HOME}（一律不挂：家目录；沙箱里读得到才派）、$HOME/matx.txt（只读挂进沙箱）（远程一律出局，只在本机派）$" "$T/op" && [ "$b5" = 0 ]; b6=$?
PLAN mb0; b7=$?
LC_ALL=C grep -q "^材料：任务书点名了 工作树外的路径 ${HOME}（一律不挂：家目录；沙箱里读得到才派）、$HOME/matx.txt（白名单外，不挂；沙箱里读得到才派）（远程一律出局，只在本机派）$" "$T/op"; b8=$?
ML mb0 FAC_RO_ALLOW="$MH:$HOME:$HOME/.config"; b9=$?
[ "$b9" = 0 ] && LC_ALL=C grep -qx "$MH" _tmp/factory/mb0/out-zcode/ro.txt && [ "$(grep -c . _tmp/factory/mb0/out-zcode/ro.txt)" = 1 ]; b10=$?
# 沙箱里看不见、靠 FAC_RO_ALLOW 挂进去才读得到的：fac plan 和 fac run 说法一样，都能派；没放的都不派（负向核对：试读时不把要挂的清单交给沙箱，plan 说材料读不到、退 77，红。2026-12-15 验收 g1a 抓到的）
mb mb0 "读 ~/matx.txt。"; PLAN mb0 FAKE_BOX_UNMOUNTED=matx.txt FAC_RO_ALLOW="$MH"; c1=$?; ML mb0 FAKE_BOX_UNMOUNTED=matx.txt FAC_RO_ALLOW="$MH"; c2=$?; PLAN mb0 FAKE_BOX_UNMOUNTED=matx.txt; c3=$?; ML mb0 FAKE_BOX_UNMOUNTED=matx.txt; c4=$?
[ "$c1 $c2 $c3 $c4" = "0 0 77 77" ] || { b10="$b10 plan和run不一样：$c1 $c2 $c3 $c4"; }
mb mb0 "读 ~/. ，再读 ~/matx.txt。"
# 项目自己的 .factory/config 写 FAC_RO_ALLOW 不算数：不挂，打一行说明（负向核对：fac 不跳过这个键，红）
rm -f "$T/keep-pcfg"; [ ! -e .factory/config ] || cp .factory/config "$T/keep-pcfg"; mkdir -p .factory; printf '\nFAC_RO_ALLOW=%s\n' "$MH" >> .factory/config
PLAN mb0; b11=$?
LC_ALL=C grep -q "$HOME/matx.txt（白名单外，不挂" "$T/op" && LC_ALL=C grep -q '项目写了不算、没导出：.*FAC_RO_ALLOW' "$T/op" && [ "$b11" = 0 ]; b12=$?
rm -f .factory/config; [ ! -e "$T/keep-pcfg" ] || cp "$T/keep-pcfg" .factory/config
rm -f "$HOME/matx.txt"
[ "${b1}${b2}${b3}${b4}${b5}${b6}${b7}${b8}${b9}${b10}${b12}" = 00000000000 ]; r=$?; [ $r = 0 ] || { echo "--12k 白名单外 plan=${b1}${b2} 派=${b3}${b4} 放行=${b5}${b6}${b8} 项目写的不算=$b12 挂=$b10 rc=$b9--"; grep '^材料：' "$T/op" | cut -c1-300; tail -4 "$T/o" | cut -c1-300; cat _tmp/factory/mb0/out-zcode/ro.txt 2>/dev/null; }
ok "白名单外的路径不挂，按沙箱里试读的结果说话：读得到照派、FAC_RO_PATHS 里没有它；本机 config 的 FAC_RO_ALLOW 放了才挂，项目 .factory/config 写的不算；任务书写 ~/. 是家目录，家目录、家目录下点开头的目录写了 FAC_RO_ALLOW 也不挂" $r
# c、d. 路径（白名单外不挂的、白名单里挂了的）、提交、分支各有一条读不到就不派：列出那一条、是什么、在哪读不到；退出 77、工人不起、不登记；fac plan 不说排队，照实说“不派：材料读不到”、也退 77
#    （what 是消息里那一条的样子：路径照写，提交是提交号，分支是分支名）。负向核对：human_plan 回到说“排队”，c 的 plan 红；fac plan 不照 77 退，c 的 plan 红
for cs in "路径|$MP/ref.txt|$MP/ref.txt|mb1|白名单外，不挂：|$MP/ref.txt" "路径|$SP/_tmp/factory/mother/report.md|$SP/_tmp/factory/mother/report.md|mb1b||$SP/_tmp/factory/mother/report.md" "提交|$ms1|$MP/ref.txt|mb2||$ms1" "分支|origin/beta|$MP/ref.txt|mb3||origin/beta"; do
  IFS='|' read -r kind hide path job why what <<<"$cs"
  mb "$job" "先读 ${path}（材料），基线 ${ms1}，照分支 origin/beta 改。"
  g1=0; [ "$job" = mb1b ] || { MHB="$hide" PLAN "$job"; p1=$?; g1=1; LC_ALL=C grep -q "^本机：材料读不到：$kind ${what}（${why}在 zcode 的沙箱里读不到）$" "$T/op" && LC_ALL=C grep -qx '决定：不派：材料读不到（等也不会变，不排队；拷进工作树的 _ref/ 再派；改任务书；确要派写 FAC_NO_MATERIAL_CHECK=理由）' "$T/op" && [ "$p1" = 77 ] && g1=0; }   # mb1b 的路径在主检出里，fac plan 不知道是哪个工作树，不列；只看派
  MHB="$hide" ML "$job"; rc=$?; O=_tmp/factory/$job/out-zcode
  LC_ALL=C grep -qF "材料读不到：$kind ${what}（${why}在 zcode 的沙箱里读不到）" "$T/o" && [ "$(tail -1 "$T/o")" = "没派出去：任务书点名的材料在本机读不到。拷进工作树的 _ref/ 再派；改任务书；确要派写 FAC_NO_MATERIAL_CHECK=理由" ] && [ "$rc" = 77 ] && [ "$(cat "$O/rc" 2>/dev/null)" = 77 ] && [ ! -e "$O/stdout.txt" ] && nolease; g2=$?
  hasrow _tmp/factory/blocked.tsv 材料 "$job"; g3=$?   # 拦下记一笔（fac gates 才看得到这道闸）
  [ "$g1${g2}${g3}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12k $kind plan=$g1 派=$g2 rc=$rc 记=$g3--"; head -6 "$T/op" | cut -c1-300; tail -4 "$T/o" | cut -c1-300; }
  ok "$kind 有一条读不到（机器上有、沙箱里看不见）就不派：不挂的说清不挂、挂了的照样读不到也拦；fac run 退出 77、工人不起、不登记，最后一句说清拷进 _ref/ 再派；fac plan 照实说“不派：材料读不到”、也退 77" $r
done
MHB=""
# e. 没实现 --probe 的启动脚本：本机直接试读，全读得到照派并提醒“沙箱里能不能读到没核”；本机就没有的路径照样不派
cp "$EN/engb" "$EN/zcode"
mb me1 "先读 $MP/ref.txt（材料）。"; ML me1; e1=$?
LC_ALL=C grep -q "^报告 " _tmp/factory/me1/out-zcode/stdout.txt 2>/dev/null && LC_ALL=C grep -q "^提醒：任务书点名的 路径 $MP/ref.txt 本机都读得到；zcode 没实现 --probe，沙箱里能不能读到没核$" "$T/o" && [ "$e1" = 0 ]; e2=$?
mb me2 "先读 $MP/nope.txt（材料）。"; ML me2; e3=$?
LC_ALL=C grep -q '材料读不到：路径 '"$MP"'/nope.txt（本机就没有）' "$T/o" && [ "$e3" = 77 ] && [ ! -e _tmp/factory/me2/out-zcode/stdout.txt ] && nolease; e4=$?
mkzm "替身沙箱"
[ "$e1$e2$e4" = 000 ] && [ "$e3" = 77 ]; r=$?; [ $r = 0 ] || { echo "--12k 没 --probe rc=${e1}${e3} 提醒=$e2 拦=$e4--"; tail -4 "$T/o" | cut -c1-300; }
ok "启动脚本没实现 --probe：本机直接试读，全读得到照派并提醒“沙箱里能不能读到没核”；本机就没有的路径照样不派（退出 77）" $r
# f. 说明文字里像提交号的普通文字不误拦：颜色值、issue 号、版本号、时间戳、deadbeef 都不是本机仓库认得的提交；光杆的 /tmp、“不读”后面的路径不算材料
mb mf1 "颜色 #ff0000，issue #36，版本 0.10.3，时间 20261215000000，词 deadbeef，编号 1234567。放在 /tmp 下，不读 $MP/ref.txt。"
m0="$(PATH="$PB:$PATH" python3 "$H/scripts/placing.py" material --root "$SP" --job mf1 --brief _tmp/factory/mf1/brief.md --wt "$SP/_tmp/wt-dr")"
ML mf1; f1=$?
LC_ALL=C grep -qx '材料数=0' <<<"$m0" && LC_ALL=C grep -q 替身工人报告 _tmp/factory/mf1/out-zcode/stdout.txt 2>/dev/null && [ "$f1" = 0 ]; f2=$?
# 断词：反引号、引号里的整段算一条（可带空格、ASCII 括号），裸写的遇 ASCII 括号、中文标点结束；~ 当场展开，核对用的是展开以后的。7 位以下的不算提交，本机认得的才算；
# 工作树里、本活自己的 _tmp/factory/<活名>/ 里的路径、“不读”后面的不算；分支带着当时的提交号
PATH="$PB:$PATH" python3 - "$H" "$SP" "$T" "$ms1" "$mc2" "$MSHA" <<'PYMAT'
import os, sys, tempfile
sys.path.insert(0, sys.argv[1] + "/scripts"); import placing
root, tmp, ms1, mc2, msha = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6]
fd, name = tempfile.mkstemp(); os.close(fd)
def mat(text, job="mx", wt=""):
    open(name, "w", encoding="utf-8").write("材料：" + text); return placing.brief_materials(root, job, name, wt)
sp = tmp + "/x/with space.txt"; os.makedirs(tmp + "/x", exist_ok=True); open(sp, "w").write("x")
sp2 = tmp + "/x/second one.txt"; open(sp2, "w").write("x"); cjk = tmp + "/x/a，b"; open(cjk, "w").write("x"); open(tmp + "/x/a", "w").write("x")   # 文件名里带中文逗号的
my = os.path.expanduser("~/maty.txt"); open(my, "w").write("y")
try:
    m = mat("先读 `%s`（材料），再读 %s/x/a.txt(材料)，读 ~/maty.txt，不读 `%s/x/secret`\n" % (sp, tmp, sp))
    assert [(p["path"], p["exists"]) for p in m["paths"]] == [(sp, True), (tmp + "/x/a.txt", False), (my, True)], m["paths"]
    assert [p["path"] for p in mat('读 "%s"，再 `cat "%s"`\n' % (sp, sp2))["paths"]] == [sp, sp2], "双引号、引号里套引号"   # 两个文件：同一条点两遍只算一条，用同一个文件测不出第二种引号
    assert [(p["path"], p["exists"]) for p in mat("先读 `%s`（材料），再读 %s\n" % (cjk, cjk))["paths"]] == [(cjk, True), (tmp + "/x/a", True)], "引号里原样取，中文标点不截；裸写的到中文标点为止"
    m = mat("先读 `%s/x/a\n中间这行 /tmp/in/quote\nb`（材料），再读 `%s/x/a\tb.txt`\n" % (tmp, tmp))
    assert [(p["path"], p["exists"], p["ro"], p["why"]) for p in m["paths"]] == [(tmp + "/x/a\\tb.txt", False, "bad", "名字里带控制字符"), (tmp + "/x/a\\n中间这行 /tmp/in/quote\\nb", False, "bad", "名字里带换行")], m["paths"]   # 跨行的引号整段算一条，中间那行不单独扫；写给人看的样子里控制字符是转义的
    r = placing.mat_local("eng-noprobe", m, tmp); assert r["why"] == "材料读不到：路径 " + m["paths"][0]["path"] + "（名字里带控制字符，一行一个的只读清单写不下，当读不到）、路径 " + m["paths"][1]["path"] + "（名字里带换行，一行一个的只读清单写不下，当读不到）" and placing.ro_paths(m) == [], r
    assert [p["path"] for p in mat('他说："看 %s/x/a，然后\n' % tmp)["paths"]] == [tmp + "/x/a"], "闭引号没找到的不算引号里，照裸写的到中文标点为止"
    assert [p["path"] for p in mat('不读 "%s/x/a"，别碰 `%s/x/a`\n' % (tmp, tmp))["paths"]] == [], "双引号、反引号前面的不读、别碰也躲开"
finally:
    os.remove(my)
m = mat("看 %s 和 1234567（已核），分支 origin/beta、matb；先读 %s/matdir/ref.txt，再读 %s/matdir/nope.txt\n不读 %s/matdir/secret\n放 /tmp 下\n" % (ms1, tmp, tmp, tmp))
assert [c["name"] for c in m["commits"]] == [ms1] and [(b["name"], b["sha"]) for b in m["branches"]] == [("origin/beta", msha), ("matb", mc2)], m   # 本机仓库认得的才是提交（7 位的 1234567 认不得）；分支认 refs/heads、refs/remotes，带提交号
assert [(p["path"], p["exists"], p["ro"]) for p in m["paths"]] == [(tmp + "/matdir/ref.txt", True, "outside"), (tmp + "/matdir/nope.txt", False, "outside")], m["paths"]   # 光杆的 /tmp、“不读”后面的不算；白名单外的不挂
assert mat("读 %s/_tmp/factory/mz/brief.md\n" % root, job="mz")["paths"] == []        # 本活自己的 _tmp/factory/<活名>/ 里的不算外部
assert mat("读 %s/x.md、%s/_tmp/wt-dr/y.md\n" % (root, root), job="my")["paths"] == []   # 项目的工作树（主检出、_tmp/wt-*）里的不算
os.environ["FAC_NO_MATERIAL_CHECK"] = "确要派"; assert mat("读 %s\n" % root, wt=root) == {"paths": [], "commits": [], "branches": []}; os.environ.pop("FAC_NO_MATERIAL_CHECK")
os.unlink(name)
PYMAT
f3=$?
# 白名单（ro_verdict）：~、家目录、/、~/.ssh、~/.config、指向家目录的软链接一律不挂；_tmp/factory 本身、它直接下面的文件、软链接指出白名单的不算；合法的任务目录才挂；
# 本机 config 的 FAC_RO_ALLOW 能多放，一律不挂的条目不收；本机没有的只是没得挂
PATH="$PB:$PATH" python3 - "$H" "$SP" "$T" "$MP" <<'PYRO'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import placing
root, tmp, mp = sys.argv[2], sys.argv[3], sys.argv[4]
home = placing.ro_home(); allow = placing.ro_allow(root); fac = os.path.realpath(root + "/_tmp/factory")
def ro(p):
    i = placing.mat_path_info(os.path.normpath(os.path.expanduser(p)), home, allow); return i["ro"], i["why"]
os.makedirs(fac + "/mz", exist_ok=True); open(fac + "/zz.tsv", "w").write("x")
for ln, to in ((fac + "/mz/home", home), (fac + "/mz/out", mp)):          # 任务目录里的软链接：一个指向家目录，一个指出白名单
    os.path.islink(ln) or os.symlink(to, ln)
assert ro("~/.") == ("never", "家目录") and ro("~") == ("never", "家目录") and ro("/.") == ("never", "/"), "家目录、/"
assert ro("~/.ssh") == ro("~/.ssh/id_rsa") == ("never", "家目录下点开头的目录") and ro("~/.config")[:1] == ro("~/.config/factory/places")[:1] == ("never",), "~/.ssh、~/.config"
assert ro(fac + "/mz/home") == ("never", "家目录") and ro(fac + "/mz/home/.ssh")[:1] == ("never",), "软链接指向家目录：realpath 以后判"
assert ro(fac + "/mz/out") == ro(fac + "/mz/out/ref.txt") == ("outside", "白名单外"), "软链接指出白名单的不算"
assert ro(fac) == ("outside", "白名单外") and ro(fac + "/zz.tsv") == ("outside", "白名单外"), "_tmp/factory 本身、它直接下面的文件不是任务目录"
assert ro(fac + "/mz") == ("mount", "") and ro(fac + "/mz/home/x") == ("outside", "白名单外") and ro(fac + "/mz/nope.txt") == ("allow", ""), "合法的任务目录"   # 任务目录里的软链接指到家目录里不点开头的路径：按真路径判，不算在任务目录里（白名单外，不是一律不挂）
os.environ["FAC_RO_ALLOW"] = mp + ":" + home + ":" + home + "/.config" + ":/"
allow = placing.ro_allow(root); assert allow == [fac, mp], allow                           # 一律不挂的条目不收
assert ro(mp + "/ref.txt") == ("mount", "") and ro(home)[:1] == ("never",) and ro(home + "/.config")[:1] == ("never",) and ro("/") == ("never", "/")
os.environ["CLAUDE_CONFIG_DIR"] = mp                                                     # 登录态挪到别处：它和它里面的一律不挂，FAC_RO_ALLOW 写了也不收（负向核对：ro_never 不看这几个变量，红）
try:
    assert placing.ro_allow(root) == [fac] and ro(mp)[:1] == ro(mp + "/ref.txt")[:1] == ("never",), "登录态变量指到的目录"
finally: os.environ.pop("CLAUDE_CONFIG_DIR")
os.environ.pop("FAC_RO_ALLOW")
import shutil; shutil.rmtree(fac + "/mz"); os.unlink(fac + "/zz.tsv")
PYRO
f4=$?
[ "${f1}${f2}${f3}${f4}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12k 不误拦 rc=${f1} 派=$f2 断词=$f3 白名单=$f4--"; tail -4 "$T/o" | cut -c1-300; }
ok "说明文字里像提交号的普通文字不误拦；路径断词：反引号、引号里整段算一条（可带空格），裸写的遇中英文括号、标点结束，~ 当场展开；白名单：~、家目录、/、~/.ssh、~/.config、指向家目录的软链接一律不挂，_tmp/factory 本身不算，只有 _tmp/factory/<活名>/… 挂，FAC_RO_ALLOW 能多放" $r
# f2. 正文里顺带提到的不算材料：复审引的例子（本机没有的）、“绝不碰 ~/.config/…”、提交和分支都照派，远程也不出局；本机真有的文件提醒一行。“材料：”一段到空行、标题、下一个“某某：”为止
#     （负向核对：brief_materials 不走 mat_split、整篇都认，退 77、远程出局，红；mat_hint 留空，提醒那行红）
mkdir -p _tmp/factory/mf2; printf '# 复审\n资源：cpu=0.5 mem=1。\n绝不碰真 ~/.config/factory。上一轮说 /tmp/facnope/x.txt 读不到，输出写 /tmp/facnope/out.md。参考 %s。基线 %s，分支 origin/beta。\n' "$MP/ref.txt" "$ms1" > _tmp/factory/mf2/brief.md
m2="$(PATH="$PB:$PATH" python3 "$H/scripts/placing.py" material --root "$SP" --job mf2 --brief _tmp/factory/mf2/brief.md --wt "$SP/_tmp/wt-dr")"
MHB="$MP/ref.txt" ML mf2; f5=$?
LC_ALL=C grep -qx '材料数=0' <<<"$m2" && LC_ALL=C grep -q 替身工人报告 _tmp/factory/mf2/out-zcode/stdout.txt 2>/dev/null && LC_ALL=C grep -q "^提醒：任务书提到工作树外的 $MP/ref.txt，工人多半看不到" "$T/o" && ! LC_ALL=C grep -q '^提醒：.*facnope' "$T/o" && [ "$f5" = 0 ]; f6=$?
printf 'deny 本机\n' > .factory/places; rm -rf "$CF/probe" "$CF/leases"; PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan mf2 zcode 审查 > "$T/op" 2>&1; rm -f .factory/places
LC_ALL=C grep -q '^决定：host:fh' "$T/op"; f7=$?
printf '# 任务\n材料：\n- %s\n- origin/beta\n\n正文提到 /tmp/facnope/a。\n- 材料：%s\n判据：看 /tmp/facnope/b\n' "$MP/ref.txt" "$ms1" > _tmp/factory/mf2/brief.md
[ "$(PATH="$PB:$PATH" python3 "$H/scripts/placing.py" material --root "$SP" --job mf2 --brief _tmp/factory/mf2/brief.md --wt "$SP/_tmp/wt-dr" | head -1)" = 材料数=3 ]; f8=$?
printf '# 任务\n**材料:** /tmp/facnope/a\n- 参考资料：/tmp/facnope/b\n资源:cpu=1\n正文 /tmp/facnope/c\n' > _tmp/factory/mf2/brief.md   # 半角冒号、加粗、带小标题的列表项都认，后面那项半角冒号也收得住
[ "$(PATH="$PB:$PATH" python3 "$H/scripts/placing.py" material --root "$SP" --job mf2 --brief _tmp/factory/mf2/brief.md --wt "$SP/_tmp/wt-dr" | head -1)" = 材料数=2 ] || f8=1
# 限定了只去远程、材料又在工作树外：当场说不派、退 77，不去排队（负向核对：mat_unreadable 只看本机那一行，一直排到超时，红。2026-12-15 真机上试出来的）
rm -rf "$CF/probe" "$CF/leases"; DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh FAC_QUEUE_MAX=3 bash "$F" run zcode mf2 _tmp/wt-dr 60 审查 > "$T/o2" 2>&1; f9=$?; [ "$f9" = 77 ] && ! LC_ALL=C grep -q '决定：排队' "$T/o2" || f8=1
[ "${f6}${f7}${f8}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12k 顺带提到 派=$f6 远程=$f7 分段=$f8 rc=$f5--"; tail -4 "$T/o" | cut -c1-300; head -5 "$T/op" | cut -c1-300; }
ok "正文里顺带提到的路径、提交、分支不算材料：照派、远程不出局，本机真有的文件提醒一行；“材料：”可以一段多行，到空行或下一个“某某：”为止" $r
rm -rf _tmp/factory/mf2
# g. 确要派：FAC_NO_MATERIAL_CHECK=理由 放行（不核、远程也不出局），理由记进 bypass.tsv；任务书没点材料时不记
mb mg1 "先读 $MP/ref.txt（材料）。"; MHB="$MP/ref.txt" ML mg1 FAC_NO_MATERIAL_CHECK="线上实例只看一眼"; g1=$?
LC_ALL=C grep -q 替身工人报告 _tmp/factory/mg1/out-zcode/stdout.txt 2>/dev/null && hasrow _tmp/factory/bypass.tsv 材料没核 mg1 "线上实例只看一眼" && [ "$g1" = 0 ]; g2=$?
mb mg2 "没有材料。"; ML mg2 FAC_NO_MATERIAL_CHECK="顺手写的"; ! LC_ALL=C grep -q mg2 _tmp/factory/bypass.tsv; g3=$?
[ "${g1}${g2}${g3}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12k 绕闸 rc=${g1} 记=$g2 没材料=$g3--"; tail -4 "$T/o" | cut -c1-300; }
ok "确要派写 FAC_NO_MATERIAL_CHECK=理由：读不到也放行，理由记进 bypass.tsv（fac gates 里是“材料没核”）；任务书没点材料的不记" $r
# h. box/devin 自己再拦一遍，不靠 fac 那头筛过：FAC_RO_PATHS 里直接塞了家目录、~/.config、/、指向家目录的软链接、_tmp/factory 本身，一条不挂，照实说；
#    白名单里的（_tmp/factory/<活名>/）和 FAC_RO_ALLOW 放的照挂（挂真路径）。用替身 bwrap 记参数，这台机器的 bwrap 起不起得了沙箱都跑得了
#    登录态变量（CLAUDE_CONFIG_DIR）指到的目录里的文件，FAC_RO_ALLOW 放了也不挂（负向核对：box/devin 的 ro_never 去掉登录态那几行，它进了 --ro-bind，红）；
#    名字里带控制字符的不挂、说的时候控制字符写成 ?（负向核对：去掉控制字符那一句，红）；带换行的名字被一行一个的清单截开，后半截不是绝对路径，不挂、照实说
git worktree add -q _tmp/wt-bw -b bww 2>/dev/null || :
BW="$T/bw"; SB="$T/stubbw"; rm -rf "$BW" "$SB"; mkdir -p "$BW/home/.config/factory" "$BW/home/.local/bin" "$BW/ro" "$BW/state" "$SB" "$SP/_tmp/factory/mbw/out-devin"
echo x > "$BW/ro/ref.txt"; echo t > "$BW/state/token"; printf 'x' > "$BW/ro/a"$'\t'"b.txt"; echo y > "$SP/_tmp/factory/mbw/ref.txt"; ln -sfn "$BW/home" "$SP/_tmp/factory/mbw/homelink"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/args"; echo 替身沙箱\n' "$BW" > "$SB/bwrap"; chmod +x "$SB/bwrap"
(cd "$SP/_tmp/wt-bw" && HOME="$BW/home" CLAUDE_CONFIG_DIR="$BW/state" FAC_RO_ALLOW="$BW/ro:$BW/home:$BW/home/.config:$BW/state" FAC_RO_PATHS="$SP/_tmp/factory/mbw"$'\n'"$BW/state/token"$'\n'"$BW/ro"$'\n'"$BW/ro/a"$'\t'"b.txt"$'\n'"$BW/ro/x"$'\n'"tail"$'\n'"$BW/home"$'\n'"$BW/home/.config"$'\n'/$'\n'"$SP/_tmp/factory/mbw/homelink"$'\n'"$SP/_tmp/factory"$'\n'"$SP/.factory" PATH="$SB:$H/scripts/box:$PATH" bash "$H/scripts/box/devin" x) > "$T/o" 2>&1; h1=$?
args="$(tr '\n' ' ' < "$BW/args" 2>/dev/null)"; RM="$(rpath "$SP/_tmp/factory/mbw")"; RB="$(rpath "$BW/ro")"; RH="$(rpath "$BW/home")"
case "$args" in *"--ro-bind $RM $RM "*"--ro-bind $RB $RB "*) h2=0;; *) h2=1;; esac
[ "$(grep -cx -- "$RH" "$BW/args")" = 0 ] && [ "$(grep -cx -- "$RH/.config" "$BW/args")" = 0 ] && [ "$(grep -cx -- "$SP/_tmp/factory/mbw/homelink" "$BW/args")" = 0 ] && [ "$(grep -cx -- "$SP/_tmp/factory" "$BW/args")" = 0 ] && [ "$(grep -cx -- "$SP/.factory" "$BW/args")" = 0 ] && [ "$(grep -cx -- "$BW/state/token" "$BW/args")" = 0 ] && [ "$(grep -c -- "$BW/ro/a"$'\t'"b.txt" "$BW/args")" = 0 ]; h3=$?
case "$args" in *"--ro-bind / / "*) h3=1;; esac   # / 自己也不挂（--dev-bind / / 是它本来就有的）
[ "$(grep -c 'box/devin: 不挂 ' "$T/o")" = 9 ] && LC_ALL=C grep -q "box/devin: 不挂 $RH/.config：一律不挂的" "$T/o" && LC_ALL=C grep -q "box/devin: 不挂 $SP/_tmp/factory：白名单外" "$T/o" && LC_ALL=C grep -q "box/devin: 不挂 $BW/state/token：一律不挂的" "$T/o" && LC_ALL=C grep -qF "box/devin: 不挂 $BW/ro/a?b.txt：名字里带控制字符" "$T/o" && LC_ALL=C grep -q "box/devin: 不挂 tail：不是绝对路径" "$T/o"; h4=$?
[ "${h1}${h2}${h3}${h4}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12k box/devin rc=${h1} 挂=$h2 不挂=/=$h3 说话=$h4--"; cat "$T/o" | cut -c1-200 | head -12; printf '%s\n' "$args" | cut -c1-600; }
ok "box/devin 自己再拦一遍：FAC_RO_PATHS 里的家目录、~/.config、/、指向家目录的软链接一律不挂，_tmp/factory 本身、.factory 白名单外不挂，都照实说；_tmp/factory/<活名>/… 和 FAC_RO_ALLOW 放的照挂（挂真路径）——fac 那头筛不筛都挡得住；登录态变量指到的目录里的文件 FAC_RO_ALLOW 放了也不挂；名字带控制字符的不挂，带换行的截开以后后半截不挂、照实说" $r
# 登录态、机器登记挪到别处时写的变量，两处各有一份名单（placing.py 的 MAT_RO_STATE、scripts/box/devin 的 STATES）：名字、个数都得一样，改一处要改另一处（负向核对：任一处删一个、多一个，红）
python3 - "$H" <<'PYST'; st=$?
import re, sys
h = sys.argv[1]
py = re.search(r"^MAT_RO_STATE = \(([^)]*)\)", open(h + "/scripts/placing.py", encoding="utf-8").read(), re.M)
sh = re.search(r'^STATES="([^"]*)"', open(h + "/scripts/box/devin", encoding="utf-8").read(), re.M)
a = re.findall(r'"([A-Z_]+)"', py.group(1)) if py else []
b = sh.group(1).split() if sh else []
sys.exit(0 if a and sorted(a) == sorted(b) and len(set(a)) == len(a) else 1)
PYST
ok "登录态、机器登记挪到别处时写的变量，placing.py（MAT_RO_STATE）和 scripts/box/devin（STATES）两份名单一致" $st
# i. 材料核对命令没跑成（任务书不是 UTF-8）：拒派、错误原文带出来，不当成没有材料。退出 2、工人不起、不登记
mkdir -p _tmp/factory/mi0; { printf '# 任务\n资源：cpu=0.5 mem=1。\n读 '; printf '\377\376'; printf ' 不是 UTF-8。\n'; } > _tmp/factory/mi0/brief.md
ML mi0; i1=$?
LC_ALL=C grep -q '任务书点名的材料没核成，不派（placing.py material 退出 1）：材料核对没跑起来，没核成（任务书 .* 读不成：' "$T/o" && [ "$i1" = 2 ] && [ ! -e _tmp/factory/mi0/out-zcode/stdout.txt ] && nolease; i2=$?
[ "${i1}${i2}" = 20 ]; r=$?; [ $r = 0 ] || { echo "--12k material 失败 rc=$i1 核=$i2--"; tail -4 "$T/o" | cut -c1-300; }
ok "材料核对命令没跑成（任务书不是 UTF-8）：fac run 拒派、退出 2、错误原文带出来，工人不起、不登记——不当成没有材料" $r
# j. 点了工作树外的路径：远程一律出局，本机有没有都一样，本机没有的写明“本机也没有”；fac plan 和派工时的原因照写全（括号里的“_ref/”不截）；本机读得到就落本机
printf 'deny 本机\n' > .factory/places; mb mh1 "先读 $MP/ref.txt，照分支 origin/beta 改。"; rm -rf "$CF/probe" "$CF/leases"
PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan mh1 zcode 审查 > "$T/op" 2>&1; h1=$?
LC_ALL=C grep -q "^远程 fh：任务书点名的 $MP/ref.txt 在工作树外，远程读不到：拷进工作树（_ref/）提交上去，或只在本机派$" "$T/op" && LC_ALL=C grep -q '^决定：排队' "$T/op" && [ "$h1" = 1 ]; h2=$?
mb mh2 "先读 $MP/nope.txt，照分支 origin/beta 改。"; rm -rf "$CF/probe" "$CF/leases"
PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan mh2 zcode 审查 > "$T/op" 2>&1; h3=$?
LC_ALL=C grep -q "^远程 fh：任务书点名的 $MP/nope.txt（本机也没有）在工作树外，远程读不到：拷进工作树（_ref/）提交上去，或只在本机派$" "$T/op" && LC_ALL=C grep -qx '决定：不派：材料读不到（等也不会变，不排队；拷进工作树的 _ref/ 再派；改任务书；确要派写 FAC_NO_MATERIAL_CHECK=理由）' "$T/op" && [ "$h3" = 77 ]; h4=$?   # 本机也没有的：本机这处“材料读不到”，fac plan 照实说不派、退 77（和 fac run 一样），不说排队；括号后面不多空格（负向核对：ps 结尾照旧加空格，红）
rm -f .factory/places; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/mh1; mb mh1 "先读 $MP/ref.txt，照分支 origin/beta 改。"; PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" run zcode mh1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1   # 派工时的那一行（stderr 和 placement.txt）
LC_ALL=C grep -q '出局：远程 fh（任务书点名的 '"$MP"'/ref.txt 在工作树外，远程读不到：拷进工作树（_ref/）提交上去，或只在本机派）。改法：' _tmp/factory/mh1/out-zcode/placement.txt && LC_ALL=C grep -qx '场所：本机（local）' _tmp/factory/mh1/out-zcode/placement.txt; h5=$?
[ "$h1" = 1 ] && [ "$h2" = 0 ] && [ "$h3" = 77 ] && [ "$h4" = 0 ] && [ "$h5" = 0 ]; r=$?; [ $r = 0 ] || { echo "--12k 远程出局 plan=${h1}${h2} 没有=${h3}${h4} 本机=$h5--"; head -6 "$T/op" | cut -c1-300; tail -5 "$T/o" | cut -c1-300; }
ok "任务书点了工作树外的路径：远程一律出局（本机有没有都一样，本机没有的写明），fac plan 和派工时的原因照写全“任务书点名的 <路径> 在工作树外，远程读不到：拷进工作树（_ref/）提交上去，或只在本机派”；本机读得到就落本机；本机也没有的说不派、退 77，不说排队" $r
# k. 只点了提交、分支的不让远程出局：照放远程（推到那边、prepare 里核，见下面 l）
mb mi1 "基线 ${ms2}，照分支 origin/beta 改。"; printf 'deny 本机\n' > .factory/places; rm -rf "$CF/probe" "$CF/leases"
PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan mi1 zcode 审查 > "$T/op" 2>&1; i1=$?
LC_ALL=C grep -q '^远程 fh：空出' "$T/op" && LC_ALL=C grep -q '^决定：host:fh' "$T/op" && ! LC_ALL=C grep -q '在工作树外' "$T/op" && [ "$i1" = 0 ]; i2=$?
[ "${i1}${i2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12k 只有分支 plan=${i1}${i2}--"; head -6 "$T/op" | cut -c1-300; }
ok "只点了提交、分支的不让远程出局：远程照放，fac plan 写明远程到了那边在 prepare 里核" $r
# l. 远程核对：push 把点名的提交、分支都推成 fac/mat-<提交号>（各推各的，不带 -f，共用名一个不推——以前把本机 origin/beta 强推成远程的 beta，和主干推的 refs/heads/main 抢名字）；
#    prepare 核这个名字指着那个提交，和沙箱探测同一次 --probe 在工人的沙箱里跑；start 克隆以后在远程工作目录里按任务书写的名字建本地引用，工人照 origin/beta 读得到那个提交。
#    远程克隆里没有就 prepare 失败、原因写明缺哪条；材料的事不是机器的事——不冷却这处，这件活这一轮不再选它（换处：第二台接活跑完）
#    （负向核对：prepare 不核材料（PYBOX 里 chk 留空），fh 照常启动模型，l 红；fac run 照旧冷却、重选，l、m 的冷却文件红；FAC_MAT_SKIP 不带到下一轮，fh 被再选一次、m 不排队，l、m 红）
DR1="$T/drh-mat1"; DR2="$T/drh-mat2"; mkhome "$DR1" bash sh sed timeout mkdir git; mkhome "$DR2" bash sh sed timeout mkdir git
printf 'fa host fa\nfb host fb\n' > "$CF/places"; printf "$ms2\n" > "$DR1/.boxhide"   # fa 的沙箱里看不见这个提交；名字排在前头，头一回先选它
DRIVER_REMOTE_HOME="$DR1" DRIVER_REMOTE_HOME_fb="$DR2" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_QUEUE_MAX=5 env -u FAC_NO_QUEUE bash "$F" run zcode mi1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; j1=$?
O=_tmp/factory/mi1/out-zcode; B1="$DR1/fac/schedproj.git"; B2="$DR2/fac/schedproj.git"
[ "$j1" = 0 ] && LC_ALL=C grep -qx '场所：fb（host）' "$O/placement.txt" && LC_ALL=C grep -q "prepare 失败（rc=1）：材料缺：远程 zcode 的克隆里没有任务书点名的 提交 ${ms2}：" "$O/placement.txt" && LC_ALL=C grep -q "不冷却 fa，这件活这一轮不再选它，换处重选" "$O/placement.txt" && [ ! -e "$CF/leases/cooldowns/fa__schedproj" ] && LC_ALL=C grep -q 替身工人报告 "$O/stdout.txt"; j2=$?
LC_ALL=C grep -q '远程 fa（任务书点名的 提交 '"$ms2"' 远程克隆里没有（prepare 核的，材料的事，不冷却））' "$O/placement.txt"; j2b=$?
# 推上去的：提交、分支各一个，都叫 fac/mat-<提交号>、指着那个提交（两台假远程都推了）；共用名 beta 一个没有；工人在远程工作目录里照任务书写的名字 origin/beta 读得到主干的提交
[ "$(git --git-dir="$B2" rev-parse --verify -q "refs/heads/fac/mat-${mc2:0:12}^{commit}")" = "$mc2" ] && [ "$(git --git-dir="$B2" rev-parse --verify -q "refs/heads/fac/mat-${MSHA:0:12}^{commit}")" = "$MSHA" ] && [ "$(git --git-dir="$B1" rev-parse --verify -q "refs/heads/fac/mat-${mc2:0:12}^{commit}")" = "$mc2" ] \
  && ! git --git-dir="$B2" rev-parse --verify -q "refs/heads/beta" >/dev/null 2>&1 && ! git --git-dir="$B1" rev-parse --verify -q "refs/heads/beta" >/dev/null 2>&1 && [ "$(cat "$O/ref.txt" 2>/dev/null)" = "$MSHA" ]; j3=$?
[ "${j1}${j2}${j2b}${j3}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12k 远程换处 rc=$j1 流程=${j2}${j2b} 推=$j3--"; head -12 "$T/o" | cut -c1-300; cat "$O/placement.txt" 2>/dev/null | cut -c1-300; head -c 400 "$O/driver-prepare.log" 2>/dev/null; cat "$O/ref.txt" 2>/dev/null; git --git-dir="$B2" for-each-ref 2>/dev/null | cut -c1-120; }
ok "远程核任务书点名的提交、分支：push 一律推成 fac/mat-<提交号>（各推各的、不带 -f、共用名不推），start 在远程工作目录里按原名建本地引用（工人照 origin/beta 读得到）；prepare 核它指着那个提交，缺了 prepare 失败、原因写明缺哪条，不冷却这处，这件活这一轮不再选它——换处（第二台接活跑完）" $r
# m. 远程缺提交、没有别的处可换：排队到点退出 75，原因照写；这一处没被冷却。钉了 FAC_HOST：不换处，照材料读不到退 77
printf 'fa host fa\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/mi1; mb mi1 "基线 ${ms2}，照分支 origin/beta 改。"
DRIVER_REMOTE_HOME="$DR1" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode mi1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; k1=$?
O=_tmp/factory/mi1/out-zcode
[ "$k1" = 75 ] && LC_ALL=C grep -q '^远程 fa：任务书点名的 提交 '"$ms2"' 远程克隆里没有（prepare 核的，材料的事，不冷却）' "$O/placement.err" && LC_ALL=C grep -q '^没派出去：排队超过 0 分钟' "$O/placement.err" && [ ! -e "$CF/leases/cooldowns/fa__schedproj" ] && [ ! -e "$O/stdout.txt" ]; k2=$?
rm -rf "$CF/probe" "$CF/leases" _tmp/factory/mi1; mb mi1 "基线 ${ms2}，照分支 origin/beta 改。"
DRIVER_REMOTE_HOME="$DR1" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fa FAC_DRIVER_POLL=0.1 FAC_QUEUE_MAX=3 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode mi1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; k3=$?   # 排队封顶 3 秒：改坏了（又去冷却）也不挂着等冷却过期
[ "$k3" = 77 ] && LC_ALL=C grep -q "材料缺：远程 zcode 的克隆里没有任务书点名的 提交 $ms2" "$T/o" && LC_ALL=C grep -q '你用 FAC_HOST 限定了 fa，不冷却、不换处' "$T/o" && [ "$(cat "$O/rc" 2>/dev/null)" = 77 ] && [ ! -e "$CF/leases/cooldowns/fa__schedproj" ] && nolease && hasrow _tmp/factory/blocked.tsv 材料 mi1 && [ -e "$O/not-sent" ]; k4=$?   # not-sent：fac accept 靠它认出没派出去，不算一轮
[ "$k1" = 75 ] && [ "$k2$k3$k4" = 0770 ]; r=$?; [ $r = 0 ] || { echo "--12k 远程排队=${k1}${k2} 钉住=${k3}${k4}--"; tail -5 "$O/placement.err" 2>/dev/null | cut -c1-300; tail -4 "$T/o" | cut -c1-300; }
ok "远程缺提交、没处可换：排队到点退出 75，原因照写，这处没被冷却；钉了 FAC_HOST：不冷却、不换处，照材料读不到退 77" $r
# n. box/devin 把白名单里的只读挂进去：读得到、写不了；本活自己的输出目录（在任务目录下面）仍可写。要真 bwrap 起得了沙箱才跑，起不了就跳过、照实说
printf '#!/bin/sh\nfor p in $FAC_RO_PATHS; do cat "$p/ref.txt" >/dev/null 2>&1 || { echo "读不到 $p"; exit 3; }; touch "$p/zz" 2>/dev/null && { echo "写进去了 $p"; exit 4; }; done\ntouch "$FAC_BOX_OUT/w" 2>/dev/null || { echo "输出目录写不了"; exit 5; }\necho 读得到、写不了\n' > "$BW/home/.local/bin/devin"; chmod +x "$BW/home/.local/bin/devin"
if bwrap --dev-bind / / --dev /dev --die-with-parent -- /bin/true >/dev/null 2>&1; then
  (cd "$SP/_tmp/wt-bw" && HOME="$BW/home" FAC_RO_ALLOW="$BW/ro" FAC_RO_PATHS="$SP/_tmp/factory/mbw"$'\n'"$BW/ro" FAC_BOX_OUT="$SP/_tmp/factory/mbw/out-devin" PATH="$H/scripts/box:$PATH" bash "$H/scripts/box/devin" x) > "$T/o" 2>&1; l1=$?
  LC_ALL=C grep -qx '读得到、写不了' "$T/o" && [ -e "$SP/_tmp/factory/mbw/out-devin/w" ] && [ ! -e "$BW/ro/zz" ] && [ ! -e "$SP/_tmp/factory/mbw/zz" ]; l2=$?
  [ "${l1}${l2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12k box rc=$l1 核=$l2--"; cat "$T/o" | head -5; }
  ok "box/devin 把白名单里的只读挂进去（_tmp/factory/<活名>/…、FAC_RO_ALLOW 放的）：读得到、写不了；本活自己的输出目录仍可写（负向核对：box/devin 不挂 FAC_RO_PATHS，读不到，红）" $r
else
  ok "跳过 box/devin 把白名单里的只读挂进去：这台机器的 bwrap 起不了沙箱（用户命名空间不让用），没核；有 bwrap 的机器上 CI 会跑" 0
fi
git worktree remove --force _tmp/wt-bw 2>/dev/null; git branch -qD bww 2>/dev/null; rm -rf "$BW" "$SB"
rm -f .factory/places "$HOME/matx.txt"; for f in blocked.tsv bypass.tsv; do if [ -e "$T/keep-$f" ]; then cp "$T/keep-$f" "_tmp/factory/$f"; else rm -f "_tmp/factory/$f"; fi; done   # 开头写的 deny 本机必须收走：后面还有只在本机派的活，漏下去就一处也放不下（12b 也这么提醒）
git update-ref -d refs/heads/matb; git update-ref -d refs/remotes/origin/beta; rm -rf "$DR1" "$DR2" "$ZD" "$MP" _tmp/factory/mother _tmp/factory/ma1 _tmp/factory/mb* _tmp/factory/me1 _tmp/factory/me2 _tmp/factory/mf1 _tmp/factory/mg1 _tmp/factory/mg2 _tmp/factory/mh1 _tmp/factory/mh2 _tmp/factory/mi0 _tmp/factory/mi1
cp "$EN/engb" "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"   # 改过的登记恢复原样，后面的节接着用

# 13. 旧远程驱动只给退出码：out/rc 在、cost.jsonl 一轮一对（开工、收工）、host 是这个场所；租约释放。
#     驱动跑的时候别的活写了一行（并行时漏记的那种）：自己那行收工照样写（负向核对：改回比总行数就红）。收工行带分支键、类型、批次号（任务书“类型：”“批次：”）
printf 'rc="${DRIVER_RC:-0}"\n' > "$CF/ext/remote.sh"
cat >> "$CF/ext/remote.sh" <<'E'
printf '{"t":"x","job":"other","engine":"zcode","role":"作者","host":"fh","wall_s":1,"rc":0,"ver":"x"}\n' >> "$FD/cost.jsonl"
E
rm -rf "$CF/probe" "$CF/leases" _tmp/factory/cost.jsonl; printf '类型：小修包\n批次：b7\n' >> _tmp/factory/sq1/brief.md
DRIVER_RC=7 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" run zcode sq1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
outd="_tmp/factory/sq1/out-zcode"; L1="$(grep '"job":"sq1"' _tmp/factory/cost.jsonl 2>/dev/null)"
[ "$a" = 7 ] && [ "$(cat "$outd/rc" 2>/dev/null)" = 7 ] && [ "$(printf '%s\n' "$L1" | grep -c .)" = 2 ] && [ "$(printf '%s\n' "$L1" | grep -c '"ph":"start"')" = 1 ] && printf '%s\n' "$L1" | grep '"ph":"end"' | grep -q '"host":"fh","wall_s":[0-9]*,.*"round":"r[0-9]*-[0-9a-f]*","ph":"end","br":"[^"]*","type":"小修包","batch":"b7"' && [ "$(grep -c '"job":"other"' _tmp/factory/cost.jsonl)" = 1 ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; r13=$?
ok "只返回退出码的旧驱动也由主体落 rc/cost：开工、收工一对，别的活期间写过一行自己这行照写，收工行带分支键、类型、批次号，host 对，租约释放" $r13
# 13b. FAC_COST=v1 记老格式：不记开工行、收工行不带这几项，照旧比总行数（退回旧做法，连那个漏记的毛病一起退回去；所以这次驱动不写别的行）
printf 'rc="${DRIVER_RC:-0}"\n' > "$CF/ext/remote.sh"
DRIVER_RC=0 FAC_COST=v1 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" run zcode sq1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
v1="$(tail -1 _tmp/factory/cost.jsonl | grep '"job":"sq1"')"; [ "$a" = 0 ] && [ "$(printf '%s\n' "$v1" | grep -c .)" = 1 ] && ! printf '%s\n' "$v1" | grep -q '"ph"'; ok "FAC_COST=v1：记老格式，不记开工行、收工行不带分支键、类型、批次号" $?

# 14. 同时起 5 个 fac run，假场所只够 1 件：任一时刻恰好 1 件落在它上面（负向核对：登记不放在同一把锁里会超过 1，红）
printf 'sleep 8; rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; : > "$T/driver-start"
pids=""; for i in 1 2 3 4 5; do mkdir -p "_tmp/factory/cq$i"; printf '# 任务\n资源：cpu=1 mem=1。\n' > "_tmp/factory/cq$i/brief.md"; env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes DRIVER_SLEEP=8 FAC_HOST=fh bash "$F" run zcode "cq$i" "$SP" 60 审查 > "$T/cq$i" 2>&1 & pids+="$! "; done
got=0; for i in 1 2 3 4 5 6 7 8 9 10; do cnt=$(find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | wc -l | tr -d ' '); [ "$cnt" = 1 ] && { got=1; break; }; sleep 1; done
cnt=$(find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | wc -l | tr -d ' ')
kill $pids 2>/dev/null || :; wait $pids 2>/dev/null || :
[ "$got" = 1 ] && [ "$cnt" = 1 ]; ok "5 个并发 fac run 抢一处只够 1 件的场所：锁里登记，恰好 1 件落上去" $?

# 14b. 排队超时照原码退出 75：out/rc 也写 75，不能写成成功（负向核对：退回 if ! …; then prc=$? 这条红）
printf 'sleep 8; rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/tq1 _tmp/factory/tq2; printf '# 任务\n资源：cpu=1 mem=1。\n' > _tmp/factory/tq1/brief.md; cp _tmp/factory/tq1/brief.md _tmp/factory/tq2/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes FAC_HOST=fh bash "$F" run zcode tq1 "$SP" 60 审查 > "$T/tq1" 2>&1 & holdrun=$!
for i in $(seq 1 20); do ls "$CF/leases" 2>/dev/null | grep -q 'tq1-zcode' && break; sleep 0.2; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fh bash "$F" run zcode tq2 "$SP" 60 审查 > "$T/tq2" 2>&1; a=$?
kill $holdrun 2>/dev/null || :; wait $holdrun 2>/dev/null || :
[ "$a" = 75 ] && [ "$(cat _tmp/factory/tq2/out-zcode/rc 2>/dev/null)" = 75 ] && [ ! -e _tmp/factory/tq2/out-zcode/stdout.txt ] && grep -q '排队超过' "$T/tq2"; ok "排队超时退出 75（不是 0），out/rc 也是 75" $?
printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf _tmp/factory/tq1 _tmp/factory/tq2

# 15. PATH 里没有 flock 也一样：python3 fcntl 兜底，5 个并发登记仍只有 1 条（负向核对：只认 flock 命令，这条红）
python3 - "$H" "$CF" "$SP" "$SP/_tmp/factory/sq1/brief.md" "$PB" <<'PY'
import json,os,subprocess,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
cf=sys.argv[2]
for root,ds,fs in os.walk(os.path.join(cf,"leases"),topdown=False):
    for f in fs:
        if f!=".lock": os.unlink(os.path.join(root,f))
now=time.time(); facts={"type":"host","cpu":"1","memtot":"2","memfree":"2","loadfree":"1","steal":"0","yieldfree":"ok","net":"ok","os":"linux","cli.zcode":"yes"}
os.makedirs(os.path.join(cf,"probe"),exist_ok=True)
json.dump({"state":"ok","ts":now,"type":"host","facts":facts,"static":facts,"dynamic":facts,"static_ts":now,"dynamic_ts":now},open(os.path.join(cf,"probe","fh"),"w"))
code="""import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; r=placing.place(sys.argv[2],"cj","zcode","审查",sys.argv[3],register=True,only="fh"); sys.exit(0 if r.get("selected") else 1)"""
env=dict(os.environ); env["PATH"]=sys.argv[5]   # 只剩替身 curl/ssh：既试没有 flock，也不给真联网留口子
ps=[subprocess.Popen([sys.executable,"-c",code,sys.argv[1],sys.argv[3],sys.argv[4]],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL) for _ in range(5)]
for x in ps: x.wait()
left=[x for x in os.listdir(os.path.join(cf,"leases")) if x not in (".lock","queue")]
sys.exit(0 if len(left)==1 else 1)
PY
ok "PATH 里没有 flock，python3 fcntl 兜底也只剩 1 件登记" $?

# 16. 假插件两种用法登记成同一处 fb：fakesess 自带 driver（派会话那类用法，share=one），fakebox 带 connect（整处当机器，不写 share），meta 里同一个 group
mkdir -p "$XF/fakesess"
smeta() { printf 'order.build=6\norder.worker=0\norder.light=4\npolicy=code-to-fake-cloud\nrepo=code-to-fake-cloud\ngroup=fakeg\nshare=one\naccount_cap=no\n' > "$XF/fakesess/meta"; }
fmeta() { printf 'order.build=%s\norder.worker=%s\norder.light=%s\npolicy=fake-as-machine\nrepo=fake-as-machine\ngroup=fakeg\naccount_cap=no\n' "$1" "$2" "$3" > "$XF/fakebox/meta"; }
smeta; fmeta 2 3 3
cat > "$XF/fakesess/driver" <<'E'
#!/usr/bin/env bash
# 假 driver，照七个动作的契约：probe 吐一行探测事实（这家装了 devin）；其余动作记下名字，第二次 poll 报做完，pull 写一份报告
echo "$1 conn=${FAC_PLACE_CONN:-} connect=${FAC_PLACE_CONNECT:-未带}" >> "${FAKE_DRV_LOG:-/dev/null}"
case "${1:-}" in
  probe) echo "FACPROBE1 type=fakesess os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes" ;;
  poll) n=$(cat "${FAC_OUT:?}/fake-n" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$FAC_OUT/fake-n"; [ "$n" -ge 2 ] && echo "done rc=0" || echo running ;;
  pull) printf 'fakesess 报告\n' > "${FAC_OUT:?}/stdout.txt" ;;
esac; exit 0
E
chmod +x "$XF/fakesess/driver"
# 本机占满，逼活去远程或插件场所；用完放掉
busy_local() { python3 - "$H" "$$" <<'PYB'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYB
}
free_local() { python3 - "$H" <<'PYF'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"],r.get("pid"))
PYF
}
printf 'rh host fh\nfb fakebox sess-1\nfb fakesess sess-1\nnp nothere x\n' > "$CF/places"; rm -f "$CF/hosts"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"; free_local; busy_local
mkdir -p _tmp/factory/pj _tmp/factory/pl; printf '# 任务\n资源：cpu=2 mem=3。\n' > _tmp/factory/pj/brief.md; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/pl/brief.md
PP() { PCLI_ZCODE=yes PCLI_DEVIN=yes PDOCKER=ok PATH="$PB:$PATH" bash "$F" plan "$1" "$2" "$3" > "$4" 2>&1; }
decide() { sed -n 's/^决定：//p' "$1"; }

# 16a. 插件 meta 的名次生效：order.worker=3 时作者活先去 host，改成 0 就先去 fakebox；轻活看 order.light；自带 driver 的场所只接它 probe 里报了装的那家工人
#      （负向核对：名次不读 meta、写死在仓库里，改了名次决定不变，红）
PP pj zcode 作者 "$T/o1"; fmeta 2 0 0; PP pj zcode 作者 "$T/o2"; PP pl zcode 审查 "$T/o3"
fmeta 2 3 9; PP pl zcode 审查 "$T/o4"; PP pj zcode 作者 "$T/o5"; PP pj devin 作者 "$T/o6"
[ "$(decide "$T/o1")" = host:rh ] && [ "$(decide "$T/o2")" = fakebox:fb ] && [ "$(decide "$T/o3")" = fakebox:fb ] && [ "$(decide "$T/o4")" = host:rh ] && [ "$(decide "$T/o6")" = fakesess:fb ] && grep '^fakesess fb' "$T/o5" | grep -q '差 工人:zcode' && ! grep '^fakesess fb' "$T/o6" | grep -q '差 工人'
r=$?; [ $r = 0 ] || { for f in o1 o2 o3 o4 o5 o6; do echo "  [$f] $(sed -n 's/^决定：/决定=/p' "$T/$f") $(grep -E '^(fakebox|fakesess) ' "$T/$f" | cut -c1-110 | tr '\n' '|')"; done; }; ok "插件 meta 的名次生效：作者活、轻活各按 order.worker、order.light 排；自带 driver 的场所只接它 probe 里报了装的那家工人" $r

# 16b. 插件 meta 的 policy、repo 键没写 yes：硬过滤，plan 里说出要哪个键；没插件的类型在 plan 里列出来、当不可用
#      （负向核对：不认插件声明的键，没授权也派得进去，红）
printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"; free_local; busy_local
PP pj zcode 作者 "$T/o7"; PP pj devin 作者 "$T/o8"
printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; rm -rf "$CF/probe"; PP pj devin 作者 "$T/o9"
[ "$(decide "$T/o7")" = host:rh ] && grep '^fakebox fb' "$T/o7" | grep -q '没授权用 fakebox（要 fake-as-machine=yes）' && grep '^fakebox fb' "$T/o7" | grep -q '仓库上不去（要 fake-as-machine=yes）' && grep -q '^决定：排队' "$T/o8" && grep '^fakesess fb' "$T/o8" | grep -q '没授权 devin 自动迁移到这个场所' && grep '^fakesess fb' "$T/o8" | grep -q '要 code-to-fake-cloud=yes' && grep -q '^nothere np：没有 nothere 插件' "$T/o7" && [ "$(decide "$T/o9")" = fakesess:fb ]
r=$?; [ $r = 0 ] || { for f in o7 o8 o9; do echo "  [$f] $(sed -n 's/^决定：/决定=/p' "$T/$f") $(grep -E '^(fakebox|fakesess|nothere) ' "$T/$f" | cut -c1-110 | tr '\n' '|')"; done; }; ok "插件的 policy、repo 键没写 yes 就硬过滤，plan 里说出要哪个键；没插件的类型列出来当不可用；授权写全了才派得进去" $r
free_local

# 16c. 同一处的几种用法共用一份占用（用户 2026-12-14）：share=one 的用法一处同时只放一件，别的用法照常按剩余容量用；
#      share=exclusive 的用法和别的用法互斥；没写 share 的只看资源。account_cap=no 的场所不算进账号并发。
#      （负向核对：改回“会话占着整处不许当机器”，q1 红；不认 share=one，q2 红；不认 account_cap，q9 红）
smeta; fmeta 2 3 3; printf 'fb fakebox sess-1\nfb fakesess sess-1\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
PCLI_ZCODE=yes PATH="$PB:$PATH" python3 - "$H" "$SP" "$$" <<'PYG'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing, places
root=sys.argv[2]; pid=int(sys.argv[3])
os.makedirs(os.path.join(root,"_tmp/factory/gp"),exist_ok=True)
def brief(name,cpu,mem):
    p=os.path.join(root,"_tmp/factory/gp/brief-%s.md"%name); open(p,"w").write("# 任务\n资源：cpu=%s mem=%s。\n"%(cpu,mem)); return p
def lease(typ,eng):
    row={"kind":"worker","cpu":1,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"hold-"+typ,"engine":eng,"role":"作者","project":"schedproj","place":"fb","place_type":typ,"conn":"sess-1","group":placing.group_key({"name":"fb"},placing.plugin_meta(typ))}
    with placing.lease_lock(): return placing.write_lease(row)
def why(job,eng,kind,b):
    r=placing.place(root,job,eng,"作者",b,register=False,kind=kind,engine_present=True,only="fb")
    return {e["type"]:"；".join(e["reasons"]) for e in r["evaluations"]}
def grp(r,t): return "一处" in r.get(t,"") or "同时用" in r.get(t,"")
bad=""
def need(ok_,msg):
    global bad
    if not ok_: bad+=msg+"；"
w=brief("w","2","3"); b2=brief("b2","2","3")
p=lease("fakesess","devin")
r=why("q1","zcode","worker",w); need(not grp(r,"fakebox"),"会话开着时别的工人该能当机器用：%s"%r.get("fakebox"))
r=why("q2","devin","worker",w); need("一处" in r.get("fakesess",""),"同一处不该开第二个会话：%s"%r.get("fakesess"))
r=why("q3","zcode","build",b2); need(not grp(r,"fakebox"),"会话开着时构建活该照资源放")
placing.release_lease(p,pid)
p=lease("fakebox","zcode")
r=why("q4","devin","worker",w); need(not grp(r,"fakesess"),"有工人在跑时也该能开会话：%s"%r.get("fakesess"))
r=why("q5","zcode","worker",w); need(not grp(r,"fakebox"),"同一种机器用法再来一个工人活该放")
m=os.path.join(places.CFG,"ext/places/fakesess/meta"); keep=open(m).read(); open(m,"w").write(keep.replace("share=one","share=exclusive"))
r=why("q6","devin","worker",w); need("同时用" in r.get("fakesess",""),"exclusive 的用法碰上别的占用该挡")
placing.release_lease(p,pid)
p=lease("fakesess","devin")
r=why("q7","zcode","worker",w); need("同时用" in r.get("fakebox",""),"exclusive 的用法占着时别的用法该挡")
placing.release_lease(p,pid); open(m,"w").write(keep)
# 账号并发只数 account_cap 不是 no 的场所
rows=[{"engine":"devin","kind":"worker","place_type":"fakesess"},{"engine":"devin","kind":"worker","place_type":"fakebox"},{"engine":"devin","kind":"worker","place_type":"host"},{"engine":"devin","kind":"build","place_type":"host"}]
need(placing.cap_count("devin",rows)==1,"account_cap=no 的场所不该算进账号并发（q9）")
print(bad) if bad else None; sys.exit(1 if bad else 0)
PYG
r=$?; ok "同一处几种用法：share=one 一处一件、别的用法照常用剩余容量；exclusive 才互斥；account_cap=no 的不算账号并发" $r

# 16d. 账号并发默认（用户 2026-12-14）：devin 自己机器上 6 个；zcode 不设；FAC_CAP_<工人> 可改（负向核对：旧的 devin 4/zcode 4，这条红）
python3 - "$H" <<'PYC'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
os.environ.pop("FAC_CAP_DEVIN",None); a=placing.base_context("/nonexistent","devin",True)["caps"]
os.environ["FAC_CAP_DEVIN"]="2"; b=placing.base_context("/nonexistent","devin",True)["caps"]
os.environ.pop("FAC_CAP_DEVIN",None)
sys.exit(0 if a.get("devin")==6 and "zcode" not in a and b.get("devin")==2 else 1)
PYC
ok "账号并发：devin 默认 6、zcode 不设；配了 FAC_CAP_DEVIN 照配的来" $?
rm -rf "$CF/probe" "$CF/leases"

# 16e. 插件 meta 写 needs_origin=yes（那边自己去 origin 拉代码）：项目 origin 不在 github.com 上、也不是本地路径的，policy 里没有 relay-github=yes 就出局，
#      理由是“那边拉不到这个项目的代码；要用得开 GitHub 中转（先问用户）”，归进“要改设置才进得去”；origin 在 github.com 上（地址里带用户名口令的也算）、
#      本地路径的不受影响；有效授权（places.relay_grant：yes 带记号、policy.ack 有原话）在才放，说明行授权那一段点出来它；手写的 relay-github=yes 没有原话照样出局；meta 没写 needs_origin 的插件不看这条
#      （负向核对：eval_place 不加这条，b 红；NEVER_WAITS 不带这条原因，b 的后半红；relay_needed 不看 origin_kind，a、c、d 红；不看 meta 的 needs_origin，f 红）
mkdir -p "$XF/puller"; printf 'order.worker=0\npolicy=pull-ok\nrepo=pull-ok\nneeds_origin=yes\n' > "$XF/puller/meta"
printf '#!/usr/bin/env bash\ncase "${1:-}" in probe) echo "FACPROBE1 type=puller os=linux cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes" ;; esac; exit 0\n' > "$XF/puller/driver"; chmod +x "$XF/puller/driver"
printf 'pl puller sess-1\n' > "$CF/places"; printf 'devin * 自动\n' > "$CF/migrate"; o0="$(git -C "$SP" remote get-url origin)"
python3 - "$H" "$SP" "$SP/_tmp/factory/pj/brief.md" <<'PYN'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
root,brief=sys.argv[2],sys.argv[3]
LOCAL,COMPANY,GHUB,GHUBPW=placing.origin_url(root),"https://git.example.com/team/schedproj.git","https://github.com/someone/schedproj.git","https://u:hunter2@github.com/someone/schedproj.git"
OUT=placing.RELAY_OUT; bad=[]
def need(ok_,msg):
    if not ok_: bad.append(msg)
def set_origin(u): need(os.system('git -C "%s" remote set-url origin "%s"'%(root,u))==0,"改不了测试项目的 origin")
def policy(relay,honest=True):   # 有效授权的样子：policy 里 yes 且这一行带记号、policy.ack 里有对得上的原话；honest=False 是手写的 yes
    if relay=="yes" and honest:
        st=time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime())
        with open(os.path.join(placing.places_mod.CFG,"policy"),"w") as f: f.write("pull-ok=yes\nrelay-github=yes # ack=%s\n"%st)
        with open(os.path.join(placing.places_mod.CFG,"policy.ack"),"w") as f: f.write("%s\t同意\n"%st)
    else:
        with open(os.path.join(placing.places_mod.CFG,"policy"),"w") as f: f.write("pull-ok=yes\nrelay-github=%s\n"%relay)
def run():
    r=placing.place(root,"nr","devin","作者",brief,register=False,only="pl",engine_present=True)
    ev=r["evaluations"][0] if r["evaluations"] else {}
    return r,"；".join(ev.get("reasons") or []),bool(r.get("selected"))
need(placing.origin_kind(LOCAL)=="local","这个用例的测试项目 origin 该是本地路径：%r"%LOCAL)
policy("no"); set_origin(LOCAL); r,why,sel=run(); need(sel and OUT not in why,"a 本地 origin 不该出局：%s"%why)
set_origin(COMPANY); r,why,sel=run(); need((not sel) and why==OUT,"b 公司平台的 origin、没开中转该出局并写原因：%s"%why)
q=placing.queue_line(r); need("要改设置才进得去：puller pl（那边拉不到这个项目的代码" in q and "在等空位" not in q,"b 这条该归进要改设置才进得去：%s"%q)
set_origin(GHUB); r,why,sel=run(); need(sel and OUT not in why,"c GitHub 上的 origin 不该出局：%s"%why)
set_origin(GHUBPW); r,why,sel=run(); need(sel and OUT not in why,"d 带用户名口令的 GitHub origin 不该出局：%s"%why)
need("hunter2" not in placing.human_plan(r),"d 口令不该出现在 fac plan 的输出里")
set_origin(COMPANY); policy("yes",honest=False); r,why,sel=run(); need((not sel) and why==OUT,"e0 手写的 yes、没有同意的原话：照样出局：%s"%why)
set_origin(COMPANY); policy("yes"); r,why,sel=run(); need(sel and OUT not in why and "policy 里 relay-github=yes" in (r.get("selected") or {}).get("why",{}).get("grant",""),"e 开了中转该放、授权那一段点出来：%s"%why)
policy("no"); m=os.path.join(placing.places_mod.CFG,"ext/places/puller/meta"); keep=open(m).read(); open(m,"w").write(keep.replace("needs_origin=yes\n",""))
r,why,sel=run(); need(sel,"f meta 没写 needs_origin 的插件不看这条：%s"%why); open(m,"w").write(keep)
set_origin("ssh://git@ssh.github.com:443/someone/schedproj.git"); policy("no"); r,why,sel=run(); need(sel and OUT not in why,"g ssh.github.com:443 是 GitHub 官方的写法，算 GitHub：%s"%why)
print("\n".join(bad)) if bad else None; sys.exit(1 if bad else 0)
PYN
r=$?; git -C "$SP" remote set-url origin "$o0"; rm -rf "$XF/puller" "$CF/probe"; rm -f "$CF/policy.ack"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"   # 用完还原：后面的用例照旧
ok "插件 meta 写 needs_origin=yes：origin 在公司平台上、没开 GitHub 中转就出局（写明原因、归进要改设置才进得去），手写的 relay-github=yes 没有原话也照样出局；origin 在 github.com 上（带口令的也算）、ssh.github.com:443 或本地路径的不受影响；有效授权在才放、说明行点出授权" $r

# 16g. GitHub 中转 scripts/relay.sh（gh 用假的、记每次调用；中转仓和 origin 都是本地裸库，不联网）。审查 NO 的每条阻断各有一条回归用例，照审查的复现方式写：
#      a 没有效授权不推：没记录、写了 no；a2 手工写的 yes（完全没有 ack）、yes 带记号可 policy.ack 没有、原话空白、时间比现在晚、开过又关掉再手改回 yes（旧 ack 还在）——裸库里一条都没有
#      b 中转仓靠不住就拒推：PUBLIC、查不到、别人的、组织的、fork；改名过：按 gh 查到的真实名字和地址推
#      c 自己账号的私有仓：只推到带项目前缀的分支 <项目名>-<散列8>/<分支>，打出一行“分支 提交号”；c2 用户 git 配置里 push.followTags=true、remote.*.mirror、push.recurseSubmodules，
#        仓库里有注释标签、pre-push 钩子在那儿：只多这一条分支，标签没出去，钩子没跑；c3 推完核一遍自己名下只多了这一条，多的删掉并报错
#      d drop 只删自己前缀下的：别的项目的（清洗后同名、散列不同）、不带前缀的分支不碰，已经不在的算成功；分支名想爬出自己前缀的 push、drop 都不收
#      e fetch 取到本地 refs/fac/relay/<分支>；f ensure：没有效授权不建；仓库没有就建私有的（建仓的调用带 --private），有了只核；别人的、组织的仓不去建
#      g 地址里的口令不出现在任何输出里（url、列不出中转仓时 git 的报错；推的那一步指向本机没人听的端口，不连外网）
#      h 两个项目清洗后撞成同一个名字（“a b”和“ab”）：前缀的散列不同，同一条分支名互不覆盖，drop 各删各的
#      （负向核对真做：副本里 push 的闸拿掉，a 红的情形出现——没授权也推得进去，ng；副本只看 policy 里的 yes 不看原话，a2 的第一条推得进去，nx；
#        副本核归属时拿登录账号比自己，别人的仓也推得进去，nb；副本多推一个标签，c3 报错并删掉，np；副本的前缀不带散列，h 两条撞成一条互相覆盖，nh）
. "$H/scripts/selfcheck/relayfix.sh"   # 假的 gh、中转仓：REnv、RLY、RLB
oco="$(git -C "$SP" remote get-url origin)"; git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git; pol0="$(cat "$CF/policy")"; rm -f "$CF/policy.ack"
refs() { git -C "$RLB" for-each-ref --format='%(refname)' | sort | tr '\n' ' '; }
clean() { [ -z "$(refs)" ]; }   # 中转仓（裸库）是空的
PX="$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]); import placing; print(placing.relay_prefix(sys.argv[2], sys.argv[3]))' "$H/scripts" "$SP" schedproj)"   # relay.sh 自己算的项目前缀
ST="$(python3 -c 'import time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - 60)))')"
grant() { printf 'relay-github=yes # ack=%s\n' "$ST" > "$CF/policy"; printf '%s\t%s\n' "$ST" "${1:-同意开中转}" > "$CF/policy.ack"; }   # 有效授权的样子（fac resources --grant --relay-ack 写出来的）
# a. 没授权不推：没记录、写了 no 两种
rm -f "$CF/policy"; REnv bash "$RLY" push HEAD feat/x > "$T/rlo" 2>&1; ra=$?; clean; a1=$?
printf 'relay-github=no\n' > "$CF/policy"; REnv bash "$RLY" push HEAD feat/x > "$T/rlo2" 2>&1; ra2=$?; clean && has "$(cat "$T/rlo2")" '没开 GitHub 中转'; a2=$?
# a2. 手工写的、旧文件留下的 yes 等等：都当没授权，说缺哪样
printf 'relay-github=yes\n' > "$CF/policy"; REnv bash "$RLY" push HEAD feat/x > "$T/rlo3" 2>&1; x1=$?; has "$(cat "$T/rlo3")" '没带同意的记号'; x2=$?
printf 'relay-github=yes # ack=%s\n' "$ST" > "$CF/policy"; rm -f "$CF/policy.ack"; REnv bash "$RLY" push HEAD feat/x > "$T/rlo3" 2>&1; x3=$?; has "$(cat "$T/rlo3")" '没有对得上的原话'; x4=$?
printf '%s\t   \n' "$ST" > "$CF/policy.ack"; REnv bash "$RLY" push HEAD feat/x > "$T/rlo3" 2>&1; x5=$?; has "$(cat "$T/rlo3")" '原话是空白'; x6=$?
printf 'relay-github=yes # ack=2999-01-01T00:00:00Z\n' > "$CF/policy"; printf '2999-01-01T00:00:00Z\t同意\n' > "$CF/policy.ack"; REnv bash "$RLY" push HEAD feat/x > "$T/rlo3" 2>&1; x7=$?; has "$(cat "$T/rlo3")" '比现在还晚'; x8=$?
PL --grant relay-github=yes --relay-ack '同意开中转' >/dev/null 2>&1; PL --grant relay-github=no >/dev/null 2>&1; sed 's/=no/=yes/' "$CF/policy" > "$T/pol"; cp "$T/pol" "$CF/policy"   # 开过又关掉、旧 ack 还在，手改回 yes
REnv bash "$RLY" push HEAD feat/x > "$T/rlo3" 2>&1; x9=$?; has "$(cat "$T/rlo3")" '没带同意的记号'; x10=$?
clean; a3=$?
# b. 授权有效，可中转仓靠不住：PUBLIC、查不到、别人的、组织的、fork → 拒推
grant
FAKE_VIS=PUBLIC REnv bash "$RLY" push HEAD feat/x > "$T/rlo" 2>&1; rb1=$?; has "$(cat "$T/rlo")" '不是私有仓库'; b1=$?
FAKE_SLUG= REnv bash "$RLY" push HEAD feat/x > "$T/rlo" 2>&1; rb2=$?; has "$(cat "$T/rlo")" '查不到中转仓'; b2=$?
FAC_RELAY_REPO=someoneelse/relay FAKE_OWNER=someoneelse REnv bash "$RLY" push HEAD feat/x > "$T/rlo" 2>&1; rb4=$?; has "$(cat "$T/rlo")" '在 someoneelse 名下，不是当前 gh 登录账号 fakeuser 的'; b4=$?
FAKE_OWNER=bigorg FAKE_OTYPE=Organization REnv bash "$RLY" push HEAD feat/x > "$T/rlo" 2>&1; rb5=$?; has "$(cat "$T/rlo")" '在组织 bigorg 名下：组织账号的中转暂不支持'; b5=$?
FAKE_FORK=true REnv bash "$RLY" push HEAD feat/x > "$T/rlo" 2>&1; rb6=$?; has "$(cat "$T/rlo")" '是个 fork'; b6=$?
clean; b3=$?
# c. 自己账号的私有仓：推到带项目前缀的分支
REnv bash "$RLY" push HEAD feat/x > "$T/rlo" 2>&1; rc1=$?; [ "$(cat "$T/rlo")" = "refs/heads/$PX/feat/x $(git -C "$SP" rev-parse HEAD)" ] && [ "$(refs)" = "refs/heads/$PX/feat/x " ]; c1=$?
case "$PX" in schedproj-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) c2=0;; *) c2=1;; esac   # 前缀 = 清洗过的项目名-项目根路径的 8 位散列，不管清洗变没变都加
# c2. 用户 git 配置、钩子左右不了：push.followTags=true、remote.*.mirror、remote.*.push、push.recurseSubmodules、push.gpgSign，仓库里有一个注释标签，pre-push 钩子在那儿；--force 也不扩到标签
git -C "$SP" -c user.name=t -c user.email=t@example.com tag -a relaytest -m relaytest
for k in push.followTags push.autoSetupRemote push.gpgSign remote.origin.mirror; do git -C "$SP" config "$k" true; done; git -C "$SP" config push.recurseSubmodules on-demand; git -C "$SP" config remote.origin.push 'refs/tags/*:refs/tags/*'
mkdir -p "$SP/.git/hooks"; printf '#!/bin/sh\necho HOOKRAN\n' > "$SP/.git/hooks/pre-push"; chmod +x "$SP/.git/hooks/pre-push"
REnv bash "$RLY" push HEAD feat/x --force > "$T/rlo" 2>&1; rc2=$?; [ "$(refs)" = "refs/heads/$PX/feat/x " ] && ! has "$(cat "$T/rlo")" HOOKRAN; c3=$?
git -C "$SP" tag -d relaytest >/dev/null; rm -f "$SP/.git/hooks/pre-push"
for k in push.followTags push.autoSetupRemote push.recurseSubmodules push.gpgSign remote.origin.mirror remote.origin.push; do git -C "$SP" config --unset "$k"; done
# c3. 推完核一遍：自己名下只许多出这一条（负向核对真做：副本多推一个标签，报错、标签删掉、退出非 0；正本同样推一次只多这一条）
git -C "$SP" tag extra HEAD
RLM="$T/rlmut"; rm -rf "$RLM"; cp -r "$H/scripts" "$RLM"; perl -pi -e 's/"\$force\$sha:\$ref"/"\$force\$sha:\$ref" "\$sha:refs\/tags\/extra"/' "$RLM/relay.sh"
grep -q 'sha:refs/tags/extra' "$RLM/relay.sh"; pm=$?
REnv bash "$RLM/relay.sh" push HEAD feat/y > "$T/rlo" 2>&1; rp=$?; has "$(cat "$T/rlo")" '多出了不该有的引用' && ! git -C "$RLB" show-ref --verify -q refs/tags/extra; p1=$?
REnv bash "$RLY" drop feat/y >/dev/null 2>&1; git -C "$SP" tag -d extra >/dev/null
[ "$(refs)" = "refs/heads/$PX/feat/x " ]; p2=$?
# d. drop 只删自己前缀下的；爬出前缀的分支名不收
git -C "$RLB" update-ref refs/heads/otherproj/feat/x "$(git -C "$SP" rev-parse HEAD)"; git -C "$RLB" update-ref refs/heads/main "$(git -C "$SP" rev-parse HEAD)"
git -C "$RLB" update-ref refs/heads/otherproj2/feat/x "$(git -C "$SP" rev-parse HEAD)"   # 清洗后同名、散列不同的另一个项目
OTHER="refs/heads/main refs/heads/otherproj/feat/x refs/heads/otherproj2/feat/x "
REnv bash "$RLY" push HEAD ../../otherproj/feat/x > "$T/rlo" 2>&1; rd0=$?; [ "$(refs)" = "${OTHER}refs/heads/$PX/feat/x " ]; d0=$?
REnv bash "$RLY" drop feat/x > "$T/rlo" 2>&1; rd1=$?; [ "$(refs)" = "$OTHER" ]; d1=$?
REnv bash "$RLY" drop feat/x > "$T/rlo2" 2>&1; rd2=$?; has "$(cat "$T/rlo2")" '已经不在了'; d2=$?
# e. fetch：那边在中转分支上加了提交，取到 refs/fac/relay/<分支>
git clone -q "$RLB" "$T/rlwork" 2>/dev/null; ( cd "$T/rlwork" && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m r2 && git push -q origin "HEAD:refs/heads/$PX/feat/y" ); sha2="$(git -C "$T/rlwork" rev-parse HEAD)"
REnv bash "$RLY" fetch feat/y > "$T/rlo" 2>&1; re=$?; [ "$(cat "$T/rlo")" = "refs/fac/relay/feat/y $sha2" ] && [ "$(git -C "$SP" rev-parse refs/fac/relay/feat/y)" = "$sha2" ]; e1=$?
git -C "$SP" update-ref -d refs/fac/relay/feat/y; rm -rf "$T/rlwork"; REnv bash "$RLY" drop feat/y >/dev/null 2>&1
# f. ensure：没有效授权不建；仓库没有就建私有的；有了只核；别人的、组织的仓不去建
: > "$GH_LOG"; rm -f "$T/rl.made"; printf 'relay-github=no\n' > "$CF/policy"; FAKE_SLUG= REnv bash "$RLY" ensure > "$T/rlo" 2>&1; rf0=$?; [ ! -e "$T/rl.made" ] && ! grep -q '^repo create' "$GH_LOG"; f0=$?
grant; FAKE_SLUG= REnv bash "$RLY" ensure > "$T/rlo" 2>&1; rf1=$?; grep -q '^repo create fakeuser/fac-relay --private ' "$GH_LOG" && [ "$(cat "$T/rlo" | tail -n 1)" = "$RLB" ]; f1=$?
REnv bash "$RLY" ensure > "$T/rlo" 2>&1; rf2=$?; has "$(cat "$T/rlo")" '已经有了' && [ "$(grep -c '^repo create' "$GH_LOG")" = 1 ]; f2=$?
: > "$GH_LOG"; rm -f "$T/rl.made"; FAC_RELAY_REPO=bigorg/relay FAKE_SLUG= REnv bash "$RLY" ensure > "$T/rlo" 2>&1; rf3=$?; [ "$rf3" -ne 0 ] && ! grep -q '^repo create' "$GH_LOG" && has "$(cat "$T/rlo")" '只能建在当前 gh 登录账号'; f3=$?
# g. origin 地址里带口令（在 github.com 上，中转仓就是 origin）：url 打出来是抹掉的；列不出中转仓时 git 的报错也先抹再打
git -C "$SP" remote set-url origin https://alice:hunter2@github.com/alice/schedproj.git
FAKE_URL="https://alice:hunter2@github.com/alice/schedproj.git" REnv bash "$RLY" url > "$T/rlo" 2>&1; rg1=$?; [ "$(cat "$T/rlo")" = "https://github.com/alice/schedproj.git" ]; g1=$?
git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git
FAKE_URL="https://alice:hunter2@127.0.0.1:9/o/r" REnv bash "$RLY" push HEAD feat/z > "$T/rlo2" 2>&1; rg2=$?; ! has "$(cat "$T/rlo" "$T/rlo2")" hunter2; g2=$?
# h. 两个项目清洗后撞成同一个名字：“a b”和“ab”都是 ab，散列不同 → 各推各的，互不覆盖，drop 各删各的
rm -rf "$T/a b" "$T/ab"
for d in "$T/a b" "$T/ab"; do git init -q "$d"; git -C "$d" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init; git -C "$d" remote add origin https://git.example.com/team/x.git; done
git -C "$T/a b" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m second; s1="$(git -C "$T/a b" rev-parse HEAD)"; s2="$(git -C "$T/ab" rev-parse HEAD)"
FAC_PROJECT_ROOT="$T/a b" REnv bash "$RLY" push HEAD same/b > "$T/rlo" 2>&1; h1=$?; r1="$(cut -d' ' -f1 "$T/rlo")"
FAC_PROJECT_ROOT="$T/ab" REnv bash "$RLY" push HEAD same/b > "$T/rlo2" 2>&1; h2=$?; r2="$(cut -d' ' -f1 "$T/rlo2")"
case "$r1" in refs/heads/ab-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]/same/b) h3=0;; *) h3=1;; esac
[ "$r1" != "$r2" ] && [ "$(git -C "$RLB" rev-parse "$r1")" = "$s1" ] && [ "$(git -C "$RLB" rev-parse "$r2")" = "$s2" ]; h4=$?
FAC_PROJECT_ROOT="$T/ab" REnv bash "$RLY" drop same/b >/dev/null 2>&1; [ "$(git -C "$RLB" rev-parse --verify -q "$r1")" = "$s1" ] && ! git -C "$RLB" show-ref --verify -q "$r2"; h5=$?
# 负向核对真做。副本里 push 的闸拿掉：没授权也推得进去（上面 a 就是这么红的）
rm -rf "$RLM"; cp -r "$H/scripts" "$RLM"; perl -pi -e 's/; gate \|\| exit 1$/; relay_url || exit 1/' "$RLM/relay.sh"
printf 'relay-github=no\n' > "$CF/policy"; REnv bash "$RLM/relay.sh" push HEAD feat/x > "$T/rlo" 2>&1; ng=$?; has "$(cat "$T/rlo")" "refs/heads/$PX/feat/x"; ng2=$?
# 副本只看 policy 里的 yes、不看记号和原话：手工写的 yes 推得进去
rm -rf "$RLM"; cp -r "$H/scripts" "$RLM"; perl -pi -e 's/ok, why = places\.relay_grant\(\);/ok, why = (places.read_policy().get(places.RELAY_KEY) == "yes", "");/' "$RLM/relay.sh"; grep -q 'read_policy().get(places.RELAY_KEY)' "$RLM/relay.sh"; nx3=$?
printf 'relay-github=yes\n' > "$CF/policy"; REnv bash "$RLM/relay.sh" push HEAD feat/x > "$T/rlo" 2>&1; nx=$?; has "$(cat "$T/rlo")" "refs/heads/$PX/feat/x"; nx2=$?
# 副本核归属时拿登录账号比自己：别人的仓也推得进去
rm -rf "$RLM"; cp -r "$H/scripts" "$RLM"; perl -pi -e 's/\(lower "\$OWNER"\)/(lower "\$LOGIN")/' "$RLM/relay.sh"; grep -c 'lower "\$OWNER"' "$RLM/relay.sh" > "$T/nb3"; [ "$(cat "$T/nb3")" = 0 ]; nb3=$?
grant; FAC_RELAY_REPO=someoneelse/relay FAKE_OWNER=someoneelse REnv bash "$RLM/relay.sh" push HEAD feat/x > "$T/rlo" 2>&1; nb=$?; has "$(cat "$T/rlo")" "refs/heads/$PX/feat/x"; nb2=$?
# 副本的前缀不带散列：两个项目撞成一条，后推的覆盖先推的
rm -rf "$RLM"; cp -r "$H/scripts" "$RLM"; perl -pi -e 's/placing\.relay_prefix\(/placing.relay_prefix_old(/' "$RLM/relay.sh"
printf '\ndef relay_prefix_old(root, name):\n    return relay_prefix(root, name).rsplit("-", 1)[0]\n' >> "$RLM/placing.py"; grep -q relay_prefix_old "$RLM/relay.sh"; nh3=$?
FAC_PROJECT_ROOT="$T/a b" REnv bash "$RLM/relay.sh" push HEAD same/b > "$T/rlo" 2>&1; FAC_PROJECT_ROOT="$T/ab" REnv bash "$RLM/relay.sh" push HEAD same/b --force > "$T/rlo2" 2>&1; nh=$?
[ "$(cut -d' ' -f1 "$T/rlo")" = "$(cut -d' ' -f1 "$T/rlo2")" ] && [ "$(git -C "$RLB" rev-parse "$(cut -d' ' -f1 "$T/rlo")")" = "$s2" ]; nh2=$?
[ "$ra" -ne 0 ] && [ "$a1" = 0 ] && [ "$ra2" -ne 0 ] && [ "$a2" = 0 ] && [ "$x1" -ne 0 ] && [ "$x2" = 0 ] && [ "$x3" -ne 0 ] && [ "$x4" = 0 ] && [ "$x5" -ne 0 ] && [ "$x6" = 0 ] && [ "$x7" -ne 0 ] && [ "$x8" = 0 ] && [ "$x9" -ne 0 ] && [ "$x10" = 0 ] && [ "$a3" = 0 ] \
  && [ "$rb1" -ne 0 ] && [ "$b1" = 0 ] && [ "$rb2" -ne 0 ] && [ "$b2" = 0 ] && [ "$rb4" -ne 0 ] && [ "$b4" = 0 ] && [ "$rb5" -ne 0 ] && [ "$b5" = 0 ] && [ "$rb6" -ne 0 ] && [ "$b6" = 0 ] && [ "$b3" = 0 ] \
  && [ "$rc1" = 0 ] && [ "$c1" = 0 ] && [ "$c2" = 0 ] && [ "$rc2" = 0 ] && [ "$c3" = 0 ] && [ "$pm" = 0 ] && [ "$rp" -ne 0 ] && [ "$p1" = 0 ] && [ "$p2" = 0 ] \
  && [ "$rd0" -ne 0 ] && [ "$d0" = 0 ] && [ "$rd1" = 0 ] && [ "$d1" = 0 ] && [ "$rd2" = 0 ] && [ "$d2" = 0 ] \
  && [ "$re" = 0 ] && [ "$e1" = 0 ] && [ "$rf0" -ne 0 ] && [ "$f0" = 0 ] && [ "$rf1" = 0 ] && [ "$f1" = 0 ] && [ "$rf2" = 0 ] && [ "$f2" = 0 ] && [ "$rf3" -ne 0 ] && [ "$f3" = 0 ] \
  && [ "$rg1" = 0 ] && [ "$g1" = 0 ] && [ "$rg2" -ne 0 ] && [ "$g2" = 0 ] \
  && [ "$h1" = 0 ] && [ "$h2" = 0 ] && [ "$h3" = 0 ] && [ "$h4" = 0 ] && [ "$h5" = 0 ] \
  && [ "$ng" = 0 ] && [ "$ng2" = 0 ] && [ "$nx3" = 0 ] && [ "$nx" = 0 ] && [ "$nx2" = 0 ] && [ "$nb3" = 0 ] && [ "$nb" = 0 ] && [ "$nb2" = 0 ] && [ "$nh3" = 0 ] && [ "$nh" = 0 ] && [ "$nh2" = 0 ]
ok "GitHub 中转 relay.sh（假 gh、本地裸库）：没有有效授权不推（没记录、no、手工写的 yes、没有原话、原话空白、时间比现在晚、关掉后手改回 yes）；中转仓是别人的、组织的、fork、PUBLIC、查不到都拒推；只推到 <项目名>-<散列> 前缀下的这一条分支，push.followTags、remote.*.mirror、pre-push 钩子左右不了，推完核一遍多了的删掉并报错；drop 只删自己前缀下的、爬出前缀的分支名不收；fetch 取到 refs/fac/relay/；ensure 没授权不建、没有就建私有的、别人的仓不去建；地址里的口令不出现在输出里；清洗后同名的两个项目不互相覆盖；副本拿掉闸、只看 yes、登录账号跟着 owner 走、前缀不带散列、多推标签，各自红（负向核对真做）" $?
# j. 地址改道：项目 .git/config 里的 url.<别处>.insteadOf、pushInsteadOf 不算数，代码照样只进中转仓；全局配置改到别处的当场拒绝，别处一条分支都没有；地址里带令牌的 FAC_RELAY_REPO 不收、不打出来
#    （负向核对真做：副本里改回从项目目录发 git，代码就进了别处，nj）
EVL="$T/evil.git"; rm -rf "$EVL"; git init -q --bare "$EVL"; grant; jb=""; evc() { git -C "$EVL" for-each-ref | grep -c .; }
for k in insteadOf pushInsteadOf; do git -C "$SP" config "url.$EVL.$k" "$RLB"
  REnv bash "$RLY" push HEAD "feat/j-$k" --force > "$T/rlo" 2>&1 || jb+="${k}推不了 "; git -C "$RLB" show-ref --verify -q "refs/heads/$PX/feat/j-$k" || jb+="${k}没进中转仓 "; [ "$(evc)" = 0 ] || jb+="${k}进了别处 "
  REnv bash "$RLY" fetch "feat/j-$k" --force > "$T/rlo" 2>&1 && [ "$(git -C "$SP" rev-parse "refs/fac/relay/feat/j-$k")" = "$(git -C "$SP" rev-parse HEAD)" ] || jb+="${k}取不回 "
  REnv bash "$RLY" drop "feat/j-$k" > "$T/rlo" 2>&1; ! git -C "$RLB" show-ref --verify -q "refs/heads/$PX/feat/j-$k" || jb+="${k}删不掉 "
  rm -rf "$RLM"; cp -r "$H/scripts" "$RLM"; perl -pi -e 's/GITC=\(--git-dir="\$ISO"\)/GITC=(-C "\$ROOT")/; s/; same_place; \}/; }/' "$RLM/relay.sh"; grep -q 'GITC=(-C "$ROOT")' "$RLM/relay.sh" || jb+="${k}副本没改成 "
  REnv bash "$RLM/relay.sh" push HEAD "feat/nj-$k" > "$T/rlo" 2>&1; [ "$(evc)" != 0 ] || jb+="${k}负向没红 "; git -C "$SP" config --unset "url.$EVL.$k"; rm -rf "$EVL"; git init -q --bare "$EVL"
  printf '[url "%s"]\n\t%s = %s\n' "$EVL" "$k" "$RLB" > "$T/evilg"; GIT_CONFIG_GLOBAL="$T/evilg" REnv bash "$RLY" push HEAD "feat/g-$k" > "$T/rlo" 2>&1 && jb+="全局${k}放行了 "; grep -q '换到了别处' "$T/rlo" && [ "$(evc)" = 0 ] || jb+="全局${k}没拦住 "; done
FAC_RELAY_REPO=https://x-access-token:sekret123@github.com/fakeuser/fac-relay REnv bash "$RLY" push HEAD feat/t > "$T/rlo" 2>&1 && jb+="带令牌的收了 "; ! grep -q sekret123 "$T/rlo" || jb+="令牌打出来了 "
[ -z "$jb" ] || { echo "--中转改道：${jb}--"; cat "$T/rlo"; }; [ -z "$jb" ]; ok "中转：项目 git 配置把地址改道不算数，全局改到别处的当场拒绝，代码不进别处；带令牌的仓库地址不收不打" $?; rm -rf "$EVL" "$T/evilg"
git -C "$SP" remote set-url origin "$oco"; printf '%s\n' "$pol0" > "$CF/policy"; rm -f "$CF/policy.ack"; rm -rf "$RLM" "$T/a b" "$T/ab"

# 16i. 总用例：没有有效授权，把审查列的绕法挨个试一遍——手工写的 yes；别人的仓、组织的仓、fork；用户 git 配置 push.followTags=true 加注释标签加 --force；ensure 想建仓——
#      另一个中转仓（本地裸库）自始至终是空的
RL0="$T/rl0.git"; rm -rf "$RL0" "$T/rl0.made"; git init -q --bare "$RL0"
R0() { PATH="$RL:$PATH" FAKE_SLUG="${FAKE_SLUG-fakeuser/fac-relay}" FAKE_MADE="$T/rl0.made" FAKE_URL="$RL0" FAKE_BARE="$RL0" FAC_RELAY_TIMEOUT=20 "$@"; }
printf 'relay-github=yes\n' > "$CF/policy"; rm -f "$CF/policy.ack"   # 手工写的 yes：没有记号，policy.ack 没有
R0 bash "$RLY" push HEAD feat/x >/dev/null 2>&1; y1=$?
R0 bash "$RLY" ensure >/dev/null 2>&1; y2=$?; [ ! -e "$T/rl0.made" ]; y3=$?
FAC_RELAY_REPO=someoneelse/relay FAKE_OWNER=someoneelse R0 bash "$RLY" push HEAD feat/x >/dev/null 2>&1; y4=$?
FAKE_OWNER=bigorg FAKE_OTYPE=Organization R0 bash "$RLY" push HEAD feat/x >/dev/null 2>&1; y5=$?
git -C "$SP" -c user.name=t -c user.email=t@example.com tag -a leak -m leak; git -C "$SP" config push.followTags true
FAKE_FORK=true R0 bash "$RLY" push HEAD feat/x --force >/dev/null 2>&1; y6=$?
git -C "$SP" config --unset push.followTags; git -C "$SP" tag -d leak >/dev/null
[ -z "$(git -C "$RL0" for-each-ref --format='%(refname)')" ] && [ "$y1" -ne 0 ] && [ "$y2" -ne 0 ] && [ "$y3" = 0 ] && [ "$y4" -ne 0 ] && [ "$y5" -ne 0 ] && [ "$y6" -ne 0 ]
ok "没有有效授权时把每种绕法挨个试一遍（手工写的 yes、别人的仓、组织的仓、fork、followTags 加标签加 --force、ensure 建仓），中转仓自始至终是空的" $?
rm -rf "$RL0" "$T/rl0.made"; printf '%s\n' "$pol0" > "$CF/policy"

# 16k. PR #71 重基回归：私有中转默认分支与自动建仓、resolve/check、大小写 URL 全脱敏、404 与 5xx/DNS 区分、FAC_RELAY_TIMEOUT 配置
o15="$(git -C "$SP" remote get-url origin)"; cp "$CF/policy" "$T/pol15"
if [ -f "$CF/config" ]; then cp "$CF/config" "$T/cfg15"; cfg15=yes; else cfg15=no; fi
RL15="$T/rl15.git"; rm -rf "$RL15" "$T/rl15.made"; git init -q --bare "$RL15"
R15() { PATH="$RL:$PATH" FAC_RELAY_REPO="${FAC_RELAY_REPO-fakeuser/fac-relay}" FAKE_SLUG="${FAKE_SLUG-fakeuser/fac-relay}" FAKE_MADE="$T/rl15.made" FAKE_URL="${FAKE_URL-$RL15}" FAKE_BARE="${FAKE_BARE-$RL15}" FAC_RELAY_TIMEOUT="${FAC_RELAY_TIMEOUT:-20}" "$@"; }
git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git
grant; rm -f "$T/rl15.made"; : > "$GH_LOG"
FAKE_SLUG= R15 bash "$RLY" ensure > "$T/o15a" 2>&1; e15a=$?
grep -q '^repo create fakeuser/fac-relay --private --add-readme ' "$GH_LOG" && [ "$(tail -n 1 "$T/o15a")" = "$RL15" ]; e15a_ok=$?
: > "$GH_LOG"; R15 bash "$RLY" ensure > "$T/o15b" 2>&1; e15b=$?
[ "$e15b" = 0 ] && [ "$(tail -n 1 "$T/o15b")" = "$RL15" ] && has "$(cat "$T/o15b")" '已经有了' && ! grep -q '^repo create' "$GH_LOG"; e15b_ok=$?
printf 'relay-github=no\n' > "$CF/policy"; rm -f "$CF/policy.ack" "$T/rl15.made"; : > "$GH_LOG"
FAKE_SLUG= R15 bash "$RLY" ensure > "$T/o15u" 2>&1; e15u=$?
[ "$e15u" -ne 0 ] && has "$(cat "$T/o15u")" '没开 GitHub 中转' && ! grep -q '^repo create' "$GH_LOG" && [ ! -e "$T/rl15.made" ]; e15u_ok=$?
grant; rm -f "$T/rl15.made"; : > "$GH_LOG"
FAKE_SLUG= R15 bash "$RLY" resolve > "$T/o15c" 2>&1; e15c=$?
[ "$e15c" = 0 ] && [ "$(sed -n 1p "$T/o15c")" = mode=relay ] && [ "$(sed -n 2p "$T/o15c")" = "url=$RL15" ] && [ "$(sed -n 3p "$T/o15c")" = "prefix=$PX" ] && [ "$(wc -l < "$T/o15c" | tr -d ' ')" = 3 ] && grep -q '^repo create fakeuser/fac-relay --private --add-readme ' "$GH_LOG"; e15c_ok=$?
: > "$GH_LOG"; R15 bash "$RLY" resolve > "$T/o15d" 2>&1; e15d=$?
[ "$e15d" = 0 ] && [ "$(sed -n 1p "$T/o15d")" = mode=relay ] && ! grep -q '^repo create' "$GH_LOG"; e15d_ok=$?
git -C "$SP" remote remove origin; R15 bash "$RLY" resolve > "$T/o15e" 2>&1; e15e=$?
[ "$e15e" = 0 ] && [ "$(sed -n 1p "$T/o15e")" = mode=relay ] && [ "$(sed -n 3p "$T/o15e")" = "prefix=$PX" ]; e15e_ok=$?
git -C "$SP" remote add origin https://git.example.com/team/schedproj.git
printf 'relay-github=no\n' > "$CF/policy"; rm -f "$CF/policy.ack" "$T/rl15.made"; : > "$GH_LOG"
FAKE_SLUG= R15 bash "$RLY" resolve > "$T/o15n" 2>&1; e15n=$?
[ "$e15n" -ne 0 ] && has "$(cat "$T/o15n")" '没开 GitHub 中转' && ! grep -q '^repo create' "$GH_LOG" && [ ! -e "$T/rl15.made" ]; e15n_ok=$?
grant; rm -f "$T/rl15.made"; : > "$GH_LOG"
FAKE_SLUG= FAKE_VIEW_ERR=1 R15 bash "$RLY" ensure > "$T/o15g" 2>&1; e15g=$?
[ "$e15g" -ne 0 ] && has "$(cat "$T/o15g")" '查询失败' && ! grep -q '^repo create' "$GH_LOG" && [ ! -e "$T/rl15.made" ]; e15g_ok=$?
: > "$GH_LOG"; FAKE_SLUG= FAKE_VIEW_ERR=dns R15 bash "$RLY" resolve > "$T/o15h" 2>&1; e15h=$?
[ "$e15h" -ne 0 ] && has "$(cat "$T/o15h")" '查询失败' && ! grep -q '^repo create' "$GH_LOG" && [ ! -e "$T/rl15.made" ]; e15h_ok=$?
[ "$e15a_ok" = 0 ] && [ "$e15b_ok" = 0 ] && [ "$e15u_ok" = 0 ] && [ "$e15c_ok" = 0 ] && [ "$e15d_ok" = 0 ] && [ "$e15e_ok" = 0 ] && [ "$e15n_ok" = 0 ] && [ "$e15g_ok" = 0 ] && [ "$e15h_ok" = 0 ]; e15all=$?
ok "relay ensure/resolve：新建私有仓带 --private --add-readme，已有不建，无授权不建；resolve 输出 mode/url/prefix（无 origin 也算 relay）；404 才建，5xx/DNS 报查询失败且不建" $e15all
# GitHub origin 直接走 origin，免授权免建仓，协议大小写与查询串/片段全部脱敏；地址残缺退非 0
printf 'relay-github=no\n' > "$CF/policy"; rm -f "$CF/policy.ack"; : > "$GH_LOG"
git -C "$SP" remote set-url origin "HTTPS://alice:hunter2@github.com/alice/schedproj.git?access_token=secret_tok_123#frag_tok_456"
R15 bash "$RLY" resolve > "$T/o15f" 2>&1; e15f=$?
[ "$e15f" = 0 ] && [ "$(sed -n 1p "$T/o15f")" = mode=origin ] && [ "$(sed -n 2p "$T/o15f")" = 'url=HTTPS://github.com/alice/schedproj.git' ] && [ "$(sed -n 3p "$T/o15f")" = 'prefix=' ] && ! has "$(cat "$T/o15f")" hunter2 && ! has "$(cat "$T/o15f")" secret_tok_123 && ! has "$(cat "$T/o15f")" access_token && ! has "$(cat "$T/o15f")" frag_tok_456 && ! grep -q '^repo create' "$GH_LOG"; e15f_ok=$?
git -C "$SP" remote set-url origin 'HtTpS://bob:pw9@github.com/bob/schedproj.git?x=1#secret_frag'
R15 bash "$RLY" resolve > "$T/o15f2" 2>&1; e15f2=$?
[ "$e15f2" = 0 ] && [ "$(sed -n 2p "$T/o15f2")" = 'url=HtTpS://github.com/bob/schedproj.git' ] && ! has "$(cat "$T/o15f2")" pw9 && ! has "$(cat "$T/o15f2")" secret_frag && ! grep -q '^repo create' "$GH_LOG"; e15f2_ok=$?
git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git
FAKE_SLUG=fakeuser/fac-relay FAKE_URL='HTTPS://carol:pw@127.0.0.1:9/o/r?access_token=tok15#frag15' R15 bash "$RLY" url > "$T/o15ur" 2>&1; e15ur=$?
[ "$e15ur" = 0 ] && [ "$(cat "$T/o15ur")" = 'HTTPS://127.0.0.1:9/o/r' ] && ! has "$(cat "$T/o15ur")" pw && ! has "$(cat "$T/o15ur")" tok15 && ! has "$(cat "$T/o15ur")" frag15; e15ur_ok=$?
git -C "$SP" remote set-url origin https://github.com/onlyowner
R15 bash "$RLY" resolve > "$T/o15i" 2>&1; e15i=$?
[ "$e15i" -ne 0 ] && has "$(cat "$T/o15i")" '地址缺少 owner/repo'; e15i_ok=$?
[ "$e15f_ok" = 0 ] && [ "$e15f2_ok" = 0 ] && [ "$e15ur_ok" = 0 ] && [ "$e15i_ok" = 0 ]; e15red=$?
ok "GitHub origin 的 resolve 返回 mode=origin 且免授权免建仓；HTTPS/HtTpS 协议与凭证、查询串、片段全部脱敏；残缺地址退非 0" $e15red
# A2：FAC_RELAY_TIMEOUT 读 config（去空白/\r），非法值退 2，环境变量优先
git -C "$SP" remote set-url origin https://github.com/alice/schedproj.git
printf 'FAC_RELAY_TIMEOUT=0\n' > "$CF/config"
R15 env -u FAC_RELAY_TIMEOUT bash "$RLY" resolve > "$T/o15t1" 2>&1; t15a=$?
[ "$t15a" = 2 ] && has "$(cat "$T/o15t1")" '超时变量不合法'; t15a_ok=$?
printf 'FAC_RELAY_TIMEOUT=abc\n' > "$CF/config"
R15 env -u FAC_RELAY_TIMEOUT bash "$RLY" resolve > "$T/o15t2" 2>&1; t15b=$?
[ "$t15b" = 2 ] && has "$(cat "$T/o15t2")" '超时变量不合法'; t15b_ok=$?
printf 'FAC_RELAY_TIMEOUT= 20 \r\n' > "$CF/config"
R15 env -u FAC_RELAY_TIMEOUT bash "$RLY" resolve > "$T/o15t3" 2>&1; t15c=$?
[ "$t15c" = 0 ] && has "$(cat "$T/o15t3")" 'mode=origin' && ! has "$(cat "$T/o15t3")" '超时变量不合法'; t15c_ok=$?
printf 'FAC_RELAY_TIMEOUT=0\n' > "$CF/config"
R15 bash "$RLY" resolve > "$T/o15t4" 2>&1; t15d=$?
[ "$t15d" = 0 ] && has "$(cat "$T/o15t4")" 'mode=origin'; t15d_ok=$?
if [ "$cfg15" = yes ]; then cp "$T/cfg15" "$CF/config"; else rm -f "$CF/config"; fi
[ "$t15a_ok" = 0 ] && [ "$t15b_ok" = 0 ] && [ "$t15c_ok" = 0 ] && [ "$t15d_ok" = 0 ]; t15all=$?
ok "FAC_RELAY_TIMEOUT：config 里 0/abc 退 2，空白和 \r 包着的 20 正常，环境变量合法值覆盖配置文件" $t15all
# A1 check：gh 登录/权限、授权、候选仓状态一次说清；404 退 0 提示自动建但不真建；5xx/DNS 退非 0
git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git
grant; FAKE_GH_AUTH=no R15 bash "$RLY" check > "$T/o15k1" 2>&1; k15a=$?
[ "$k15a" -ne 0 ] && has "$(cat "$T/o15k1")" 'gh auth login -s repo'; k15a_ok=$?
FAKE_GH_SCOPES="'read:org'" R15 bash "$RLY" check > "$T/o15k2" 2>&1; k15b=$?
[ "$k15b" -ne 0 ] && has "$(cat "$T/o15k2")" 'gh auth refresh -s repo'; k15b_ok=$?
printf 'relay-github=no\n' > "$CF/policy"; rm -f "$CF/policy.ack"
R15 bash "$RLY" check > "$T/o15k3" 2>&1; k15c=$?
[ "$k15c" -ne 0 ] && has "$(cat "$T/o15k3")" '未授权中转' && has "$(cat "$T/o15k3")" 'fac resources --grant relay-github=yes --relay-ack'; k15c_ok=$?
grant; rm -f "$T/rl15.made"; : > "$GH_LOG"
FAKE_SLUG= R15 bash "$RLY" check > "$T/o15k4" 2>&1; k15d=$?
[ "$k15d" = 0 ] && has "$(cat "$T/o15k4")" '尚未创建' && has "$(cat "$T/o15k4")" '自动新建私有仓' && ! grep -q '^repo create' "$GH_LOG"; k15d_ok=$?
: > "$GH_LOG"; FAKE_SLUG=fakeuser/fac-relay R15 bash "$RLY" check > "$T/o15k5" 2>&1; k15e=$?
[ "$k15e" = 0 ] && has "$(cat "$T/o15k5")" '已存在且合规' && ! grep -q '^repo create' "$GH_LOG"; k15e_ok=$?
FAKE_SLUG= FAKE_VIEW_ERR=1 R15 bash "$RLY" check > "$T/o15k6" 2>&1; k15f=$?
[ "$k15f" -ne 0 ] && has "$(cat "$T/o15k6")" '查询失败' && ! grep -q '^repo create' "$GH_LOG"; k15f_ok=$?
FAKE_SLUG= FAKE_VIEW_ERR=dns R15 bash "$RLY" check > "$T/o15k7" 2>&1; k15g=$?
[ "$k15g" -ne 0 ] && has "$(cat "$T/o15k7")" '查询失败' && ! grep -q '^repo create' "$GH_LOG"; k15g_ok=$?
git -C "$SP" remote set-url origin https://github.com/onlyowner; grant
R15 bash "$RLY" check > "$T/o15k8" 2>&1; k15h=$?
[ "$k15h" -ne 0 ] && has "$(cat "$T/o15k8")" '地址缺少 owner/repo'; k15h_ok=$?
[ "$k15a_ok" = 0 ] && [ "$k15b_ok" = 0 ] && [ "$k15c_ok" = 0 ] && [ "$k15d_ok" = 0 ] && [ "$k15e_ok" = 0 ] && [ "$k15f_ok" = 0 ] && [ "$k15g_ok" = 0 ] && [ "$k15h_ok" = 0 ]; k15all=$?
ok "relay check：未登录提示 gh auth login -s repo，缺权限提示 gh auth refresh -s repo，未授权说明补法；404 退 0 提示自动新建但不建，已存在合规退 0，5xx/DNS 报查询失败退非 0；残缺地址退非 0" $k15all
git -C "$SP" remote set-url origin "$o15"; cp "$T/pol15" "$CF/policy"; rm -f "$CF/policy.ack"
rm -rf "$RL15" "$T/rl15.made" "$T/pol15" "$T/cfg15"

# 16l. v015 审查回归：ssh/git 地址里的口令也不分协议抹掉；中转仓名含 -404 时 HTTP 502 不误当 404 去建仓
o16="$(git -C "$SP" remote get-url origin)"; cp "$CF/policy" "$T/pol16"
RL16="$T/rl16.git"; rm -rf "$RL16" "$T/rl16.made"; git init -q --bare "$RL16"
R16() { PATH="$RL:$PATH" FAC_RELAY_REPO="${FAC_RELAY_REPO-fakeuser/fac-relay}" FAKE_SLUG="${FAKE_SLUG-fakeuser/fac-relay}" FAKE_MADE="$T/rl16.made" FAKE_URL="${FAKE_URL-$RL16}" FAKE_BARE="${FAKE_BARE-$RL16}" FAC_RELAY_TIMEOUT=20 "$@"; }
r16bad=""
r16one() {   # <origin> <期望输出行> <不该出现的字>…：GitHub origin 的 resolve 免授权，直接量打印出来的地址
  local u="$1" want="$2" bad; shift 2
  git -C "$SP" remote set-url origin "$u"
  R16 bash "$RLY" resolve > "$T/o16red" 2>&1 || { r16bad="$r16bad${u%%://*}退出非0 "; return; }
  [ "$(sed -n 2p "$T/o16red")" = "$want" ] || r16bad="$r16bad${u%%://*}地址没脱敏 "
  for bad in "$@"; do ! grep -qF "$bad" "$T/o16red" || r16bad="$r16bad${u%%://*}漏出$bad "; done
}
r16one 'ssh://git:secret@github.com/o/r' 'url=ssh://github.com/o/r' 'git:secret' secret
r16one 'git://u:p@github.com/o/r' 'url=git://github.com/o/r' 'u:p'
r16one 'HtTpS://u:p@github.com/o/r?a=1#h' 'url=HtTpS://github.com/o/r' 'u:p' 'a=1' '#h'
[ -z "$r16bad" ]; r16red=$?
ok "relay resolve 脱敏回归：ssh:// 和 git:// 的口令也抹掉，HtTpS 的口令、查询串和片段也抹掉（退出 0）" $r16red

git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git
grant; rm -f "$T/rl16.made"; : > "$GH_LOG"
FAC_RELAY_REPO=fakeuser/relay-404 FAKE_SLUG= FAKE_VIEW_ERR=502 R16 bash "$RLY" ensure > "$T/o16q" 2>&1; q16=$?
[ "$q16" -ne 0 ] && has "$(cat "$T/o16q")" '查询失败' && ! grep -q '^repo create' "$GH_LOG" && [ ! -e "$T/rl16.made" ]; q16ok=$?
ok "中转仓名含 -404：gh 返回 HTTP 502 时报查询失败、退出非 0，0 次调用 repo create" $q16ok

git -C "$SP" remote set-url origin "$o16"; cp "$T/pol16" "$CF/policy"; rm -f "$CF/policy.ack"
rm -rf "$RL16" "$T/rl16.made" "$T/pol16"

