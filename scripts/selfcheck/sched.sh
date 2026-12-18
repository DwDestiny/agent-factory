echo "== 调度（占用账、唯一循环、排队票；假场所不连真机器）"
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"   # 这节里有真跑的 timeout；各片开头（common.sh）已经补过，这里是按文件认的那一行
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
grant; FAKE_SLUG= REnv bash "$RLY" ensure > "$T/rlo" 2>&1; rf1=$?; grep -q '^repo create fakeuser/fac-relay --private ' "$GH_LOG" && grep -q '^repo create fakeuser/fac-relay --private --add-readme ' "$GH_LOG" && [ "$(cat "$T/rlo" | tail -n 1)" = "$RLB" ]; f1=$?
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
# i2. relay.sh 的 check / resolve 与 FAC_RELAY_TIMEOUT 读 $CF/config（本机通用：所有新电脑首次安装的权限体检和自动识别入口）
#     FAC_RELAY_TIMEOUT：环境变量没设时从 config 读（去空白和 \r），环境变量优先；resolve：origin 已在 GitHub 直接返回 mode=origin 不要求中转授权、不建仓，
#     无 origin 或原不在 GitHub 时校验授权并按需自动建带默认分支的私有中转仓，返回 mode=relay + url + prefix；check 覆盖未登录、缺 repo 权限、未授权、已就绪、已有 GitHub origin
gr_cfgbak="$T/rlcfgbak"; gr_cfghad=0
if [ -f "$CF/config" ]; then cp "$CF/config" "$gr_cfgbak"; gr_cfghad=1; else rm -f "$gr_cfgbak"; fi
printf 'FAC_RELAY_TIMEOUT=0\n' > "$CF/config"
REnv env -u FAC_RELAY_TIMEOUT bash "$RLY" url > "$T/rlo" 2>&1; gr_t1=$?; has "$(cat "$T/rlo")" '超时变量不合法'; gr_t1b=$?
REnv bash "$RLY" url > "$T/rlo2" 2>&1; gr_t2=$?; ! has "$(cat "$T/rlo2")" '超时变量不合法'; gr_t2b=$?
printf 'FAC_RELAY_TIMEOUT= 20 \r\n' > "$CF/config"
REnv env -u FAC_RELAY_TIMEOUT bash "$RLY" url > "$T/rlo3" 2>&1; gr_t3=$?
if [ "$gr_cfghad" = 1 ]; then cp "$gr_cfgbak" "$CF/config"; else rm -f "$CF/config"; fi
gr_t3b=1; [ "$gr_t3" = 0 ] && ! has "$(cat "$T/rlo3")" '超时变量不合法'; gr_t3c=$?
# check：未登录、缺 repo scope、未授权、已就绪、已有 GitHub origin、候选仓未建
FAKE_GH_AUTH=no REnv bash "$RLY" check > "$T/rlo" 2>&1; gr_c1=$?; has "$(cat "$T/rlo")" 'gh auth login -s repo'; gr_c1b=$?
FAKE_GH_SCOPES="'read:org'" REnv bash "$RLY" check > "$T/rlo" 2>&1; gr_c2=$?; has "$(cat "$T/rlo")" 'gh auth refresh -s repo'; gr_c2b=$?
printf 'relay-github=no\n' > "$CF/policy"; rm -f "$CF/policy.ack"
REnv bash "$RLY" check > "$T/rlo" 2>&1; gr_c3=$?; has "$(cat "$T/rlo")" 'fac resources --grant relay-github=yes --relay-ack'; gr_c3b=$?
grant; REnv bash "$RLY" check > "$T/rlo" 2>&1; gr_c4=$?; has "$(cat "$T/rlo")" '已存在且合规'; gr_c4b=$?
rm -f "$T/rl.made"; FAKE_SLUG= REnv bash "$RLY" check > "$T/rlo" 2>&1; gr_c4c=$?; has "$(cat "$T/rlo")" '尚未创建' && has "$(cat "$T/rlo")" '自动新建私有仓'; gr_c4cb=$?
: > "$T/rl.made"
# resolve：已有 GitHub origin（带口令也脱敏输出），不要求授权、不调 repo create
git -C "$SP" remote set-url origin "https://alice:hunter2@github.com/alice/schedproj.git"
printf 'relay-github=no\n' > "$CF/policy"; rm -f "$CF/policy.ack"; : > "$GH_LOG"
REnv bash "$RLY" resolve > "$T/rlo" 2>/dev/null; gr_r1=$?
gr_r1b=1
if [ "$(sed -n 1p "$T/rlo")" = "mode=origin" ] && [ "$(sed -n 2p "$T/rlo")" = "url=https://github.com/alice/schedproj.git" ] && [ "$(sed -n 3p "$T/rlo")" = "prefix=" ] && [ "$(wc -l < "$T/rlo" | tr -d ' ')" = 3 ]; then gr_r1b=0; fi
! grep -q '^repo create' "$GH_LOG"; gr_r1c=$?
# resolve：非 GitHub origin、无中转仓时自动建私有仓，返回 mode=relay + url + prefix
git -C "$SP" remote set-url origin "https://git.example.com/team/schedproj.git"; grant; : > "$GH_LOG"; rm -f "$T/rl.made"
FAKE_SLUG= REnv bash "$RLY" resolve > "$T/rlo" 2>/dev/null; gr_r2=$?
gr_r2b=1
if [ "$(sed -n 1p "$T/rlo")" = "mode=relay" ] && [ "$(sed -n 2p "$T/rlo")" = "url=$RLB" ] && [ "$(sed -n 3p "$T/rlo")" = "prefix=$PX" ] && [ "$(wc -l < "$T/rlo" | tr -d ' ')" = 3 ]; then gr_r2b=0; fi
grep -q '^repo create fakeuser/fac-relay --private --add-readme ' "$GH_LOG"; gr_r2c=$?
# resolve：项目完全没有 origin，仓库已存在时也不重复建仓，照样返回 mode=relay
git -C "$SP" remote remove origin; : > "$GH_LOG"
REnv bash "$RLY" resolve > "$T/rlo" 2>/dev/null; gr_r3=$?
gr_r3b=1
if [ "$(sed -n 1p "$T/rlo")" = "mode=relay" ] && [ "$(sed -n 2p "$T/rlo")" = "url=$RLB" ] && [ "$(sed -n 3p "$T/rlo")" = "prefix=$PX" ]; then gr_r3b=0; fi
! grep -q '^repo create' "$GH_LOG"; gr_r3c=$?
git -C "$SP" remote add origin "https://git.example.com/team/schedproj.git"
[ "$gr_t1" -ne 0 ] && [ "$gr_t1b" = 0 ] && [ "$gr_t2" = 0 ] && [ "$gr_t2b" = 0 ] && [ "$gr_t3" = 0 ] && [ "$gr_t3c" = 0 ] \
  && [ "$gr_c1" -ne 0 ] && [ "$gr_c1b" = 0 ] && [ "$gr_c2" -ne 0 ] && [ "$gr_c2b" = 0 ] && [ "$gr_c3" -ne 0 ] && [ "$gr_c3b" = 0 ] \
  && [ "$gr_c4" = 0 ] && [ "$gr_c4b" = 0 ] && [ "$gr_c4c" = 0 ] && [ "$gr_c4cb" = 0 ] \
  && [ "$gr_r1" = 0 ] && [ "$gr_r1b" = 0 ] && [ "$gr_r1c" = 0 ] && [ "$gr_r2" = 0 ] && [ "$gr_r2b" = 0 ] && [ "$gr_r2c" = 0 ] \
  && [ "$gr_r3" = 0 ] && [ "$gr_r3b" = 0 ] && [ "$gr_r3c" = 0 ]
ok "GitHub 中转 check/resolve/超时配置：FAC_RELAY_TIMEOUT 从 config 读且环境变量优先；check 覆盖未登录、缺 repo 权限、未授权、已就绪、已有 GitHub origin、候选仓未建；resolve 已有 GitHub origin 返回 mode=origin 脱敏 URL 且不要求授权不建仓，无 origin/非 GitHub origin 按需自动建带默认分支的私有仓返回 mode=relay+url+prefix；ensure 建仓带 --private --add-readme" $?

# i3. 上游 PR 边界回归：区分仓库不存在（404）与服务/网络错误（5xx）；GitHub origin 缺 owner/repo 不放过；fac resources 远端地址脱敏口令
#     （负向核对：lookup 失败不区分原因时，check 误报“尚未创建/全部就绪”，ensure/resolve 误调 repo create；origin 缺仓库名时 check 仍 exit 0；resources 直打 url）
: > "$GH_LOG"; FAKE_VIEW_ERR=1 REnv bash "$RLY" check > "$T/rlo" 2>&1; ge_c=$?
! has "$(cat "$T/rlo")" '全部就绪' && ! has "$(cat "$T/rlo")" '尚未创建' && has "$(cat "$T/rlo")" '查询失败'; ge_cb=$?
: > "$GH_LOG"; FAKE_VIEW_ERR=1 REnv bash "$RLY" ensure > "$T/rlo2" 2>&1; ge_e=$?
[ "$ge_e" -ne 0 ] && ! grep -q '^repo create' "$GH_LOG" && has "$(cat "$T/rlo2")" '查不到中转仓'; ge_eb=$?
: > "$GH_LOG"; FAKE_VIEW_ERR=1 REnv bash "$RLY" resolve > "$T/rlo3" 2>&1; ge_r=$?
[ "$ge_r" -ne 0 ] && ! grep -q '^repo create' "$GH_LOG" && has "$(cat "$T/rlo3")" '查不到中转仓'; ge_rb=$?
git -C "$SP" remote set-url origin https://github.com/onlyowner
REnv bash "$RLY" check > "$T/rlo" 2>&1; ge_i=$?
[ "$ge_i" -ne 0 ] && has "$(cat "$T/rlo")" '地址缺少 owner/repo，无法识别仓库'; ge_ib=$?
git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git
: > "$GH_LOG"; FAKE_VIEW_ERR=dns REnv bash "$RLY" check > "$T/rlo" 2>&1; ge_dc=$?
! has "$(cat "$T/rlo")" '全部就绪' && ! has "$(cat "$T/rlo")" '尚未创建' && has "$(cat "$T/rlo")" '查询失败'; ge_dcb=$?
: > "$GH_LOG"; FAKE_VIEW_ERR=dns REnv bash "$RLY" ensure > "$T/rlo2" 2>&1; ge_de=$?
[ "$ge_de" -ne 0 ] && ! grep -q '^repo create' "$GH_LOG" && has "$(cat "$T/rlo2")" '查不到中转仓'; ge_deb=$?
: > "$GH_LOG"; FAKE_VIEW_ERR=dns REnv bash "$RLY" resolve > "$T/rlo3" 2>&1; ge_dr=$?
[ "$ge_dr" -ne 0 ] && ! grep -q '^repo create' "$GH_LOG" && has "$(cat "$T/rlo3")" '查不到中转仓'; ge_drb=$?
git -C "$SP" remote set-url origin "https://alice:hunter2@github.com/alice/schedproj.git?access_token=secret_tok_123"
REnv bash "$RLY" resolve > "$T/rlo" 2>/dev/null; ge_qr=$?
! has "$(cat "$T/rlo")" 'secret_tok_123' && ! has "$(cat "$T/rlo")" 'access_token' && ! has "$(cat "$T/rlo")" hunter2 && has "$(cat "$T/rlo")" 'url=https://github.com/alice/schedproj.git'; ge_qrb=$?
if [ -f "$CF/places" ]; then cp "$CF/places" "$T/plsave"; fi; : > "$CF/places"
PATH="$RL:$PATH" bash "$F" resources > "$T/rlo" 2>&1; ge_f=$?
! has "$(cat "$T/rlo")" hunter2 && ! has "$(cat "$T/rlo")" 'secret_tok_123' && ! has "$(cat "$T/rlo")" 'access_token' && has "$(cat "$T/rlo")" 'https://github.com/alice/schedproj.git'; ge_fb=$?
git -C "$SP" remote set-url origin "HTTPS://alice:hunter2@github.com/alice/schedproj.git?access_token=secret_tok_123"
REnv bash "$RLY" resolve > "$T/rlo4" 2>/dev/null; ge_ur=$?
! has "$(cat "$T/rlo4")" 'secret_tok_123' && ! has "$(cat "$T/rlo4")" 'access_token' && ! has "$(cat "$T/rlo4")" hunter2 && has "$(cat "$T/rlo4")" 'HTTPS://github.com/alice/schedproj.git'; ge_urb=$?
PATH="$RL:$PATH" bash "$F" resources > "$T/rlo5" 2>&1; ge_uf=$?
! has "$(cat "$T/rlo5")" hunter2 && ! has "$(cat "$T/rlo5")" 'secret_tok_123' && ! has "$(cat "$T/rlo5")" 'access_token'; ge_ufb=$?
git -C "$SP" remote set-url origin "HtTpS://alice:hunter2@github.com/alice/schedproj.git#access_token=secret_tok_456"
REnv bash "$RLY" resolve > "$T/rlo6" 2>/dev/null; ge_vr=$?
! has "$(cat "$T/rlo6")" 'secret_tok_456' && ! has "$(cat "$T/rlo6")" 'access_token' && ! has "$(cat "$T/rlo6")" hunter2 && has "$(cat "$T/rlo6")" 'HtTpS://github.com/alice/schedproj.git'; ge_vrb=$?
PATH="$RL:$PATH" bash "$F" resources > "$T/rlo7" 2>&1; ge_vf=$?
! has "$(cat "$T/rlo7")" hunter2 && ! has "$(cat "$T/rlo7")" 'secret_tok_456' && ! has "$(cat "$T/rlo7")" 'access_token'; ge_vfb=$?
if [ -f "$T/plsave" ]; then cp "$T/plsave" "$CF/places"; rm -f "$T/plsave"; fi
git -C "$SP" remote set-url origin https://git.example.com/team/schedproj.git
[ "$ge_c" -ne 0 ] && [ "$ge_cb" = 0 ] && [ "$ge_e" -ne 0 ] && [ "$ge_eb" = 0 ] && [ "$ge_r" -ne 0 ] && [ "$ge_rb" = 0 ] \
  && [ "$ge_i" -ne 0 ] && [ "$ge_ib" = 0 ] && [ "$ge_dc" -ne 0 ] && [ "$ge_dcb" = 0 ] && [ "$ge_de" -ne 0 ] && [ "$ge_deb" = 0 ] \
  && [ "$ge_dr" -ne 0 ] && [ "$ge_drb" = 0 ] && [ "$ge_qr" = 0 ] && [ "$ge_qrb" = 0 ] && [ "$ge_fb" = 0 ] \
  && [ "$ge_ur" = 0 ] && [ "$ge_urb" = 0 ] && [ "$ge_ufb" = 0 ] && [ "$ge_vr" = 0 ] && [ "$ge_vrb" = 0 ] && [ "$ge_vfb" = 0 ]
ok "GitHub 中转边界：gh 服务错误（500/DNS 解析失败）时 check 不报全部就绪/尚未创建、ensure 和 resolve 不盲目建仓；GitHub origin 缺 owner/repo 时 check 报地址不完整并退出非 0；resolve 和 fac resources 远端地址脱敏口令与查询参数里的令牌（含大小写 scheme）、不打印 gh 账号和 Token" $?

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

# 18a. 仓库里的真 remote.sh 跑完整七个动作（只替 ssh/rsync）：相对 _tmp 工作树不重复前缀，note.sh 真到远程，输出/记账由主体收口
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
DRH="$T/driver-remote-home"; mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\necho remote-worker-report\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
mkdir -p _tmp/factory/dr1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr1/brief.md
rtmpd() { local p="$DRH/fac/out/$1/tmp"; [ "${#p}" -le 64 ] || p="/tmp/fac-$(id -u)/$1"; echo "$p"; }   # 这件活的远程临时目录该在哪：路径超过 64 字节换短目录（macOS 的家目录夹具就长）
cp "$EN/zcode" "$T/zcode-normal"
cat > "$EN/zcode" <<'EZT18'
#!/usr/bin/env bash
cd "$1" || exit 2
mkdir -p "$3"; echo 留下的临时文件 > "${TMPDIR:-/tmp}/fac-tmp-probe.txt"; printf '%s\n' "${TMPDIR:-}" > "$3/tmpdir.txt"   # 工人往 TMPDIR 留一个临时文件，记下 TMPDIR 是哪
[ -f "$(dirname "$3")/notes/note.sh" ] && : > "$HOME/note-reached"   # note.sh 真到了远程：结果目录跑完会删，记号留在外面
echo remote-worker-report > "$3/stdout.txt"
EZT18
chmod +x "$EN/zcode"
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
python3 -c 'import json,sys; f=json.load(open(sys.argv[1]))["facts"]; sys.exit(0 if (f.get("cpu"),f.get("memtot"),f.get("memfree"),f.get("loadfree")) == ("7","13","9","6.0") else 1)' "$CF/probe/fh"; pf=$?
# 干完自动清理：临时文件关进 ~/fac/out/<活名>/tmp（TMPDIR），拉回核过以后结果目录连临时目录、工作目录一起删（以前结果目录从不删，几十件堆到 GB 级）
[ "$a" = 0 ] && [ "$pf" = 0 ] && grep -q remote-worker-report _tmp/factory/dr1/out-zcode/stdout.txt && [ "$(cat _tmp/factory/dr1/out-zcode/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 2 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fh"' && [ -f "$DRH/note-reached" ] && [ "$(cat _tmp/factory/dr1/out-zcode/tmpdir.txt)" = "$(rtmpd dr1)" ] && [ ! -e "$(rtmpd dr1)" ] && [ ! -e "$DRH/fac/out/dr1" ] && [ ! -d "$DRH/fac/work/dr1" ]; rc18a=$?; [ $rc18a = 0 ] || { echo "--18a fac out--"; cat "$T/o"; cat "$CF/probe/fh" 2>/dev/null; ls "$DRH/fac/out/dr1" "$DRH/fac/kit/zcode" 2>&1 | head -20; cat "$DRH/fac/out/dr1/driver.log" 2>/dev/null | tail -5; }
ok "真 remote.sh 跑通七步：_tmp 相对工作树不重复，note.sh 带到远程，主体写 rc/cost，跑完 destroy 清克隆和结果目录（临时目录在里面）；探测吃注入的假资源" $rc18a
# 18a2. 活名带中文（“×-验收”是工厂自己起的名字）也要走完全程：证据拉得回来、远程删干净、占用放掉；0.11 写下的转义过的 tmpdir 认得出
#      （负向核对：start 里改回 "…/$(q "$JOB")"，tmpdir 记成 $'\\351…'，收尾不干净、占用留着，红；pull 改回 "\$HOME/$(q "$RW")/_tmp/evidence"，证据算没有，红）
cnj="dr-很长很长的中文活名-验收"; mkdir -p "_tmp/factory/$cnj"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$cnj/brief.md"; rm -rf "$CF/leases" _tmp/wt-dr/_tmp/evidence
printf '%s\n' 'mkdir -p _tmp/evidence _tmp/out; echo 证据 > _tmp/evidence/a.txt; echo 文档 > _tmp/out/d.md' >> "$EN/zcode"
DRIVER_REMOTE_HOME="$DRH" PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode "$cnj" _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
grep -q '^evidence-synced' "_tmp/factory/$cnj/out-zcode/evidence.sync" && [ "$(cat _tmp/wt-dr/_tmp/evidence/a.txt)" = 证据 ] && [ "$(cat "_tmp/factory/$cnj/out-zcode/deliver/d.md")" = 文档 ]; b=$?
[ "$(cat "_tmp/factory/$cnj/out-zcode/tmpdir.txt")" = "$(LC_ALL=C; rtmpd "$cnj")" ] && [ ! -e "$DRH/fac/out/$cnj" ] && [ ! -e "$DRH/fac/work/$cnj" ] && [ ! -e "/tmp/fac-$(id -u)/$cnj" ] && ! ls "$CF/leases" | grep -q dr-; c=$?
mkdir -p "$DRH/fac/out/$cnj" "/tmp/fac-$(id -u)/$cnj"; (export LC_ALL=C; printf '/tmp/fac-%s/%q\n' "$(id -u)" "$cnj") > "$DRH/fac/out/$cnj/tmpdir"
{ sed -n "/^IFS= read -r -d '' GUARD/,/^EOG$/p" "$H/scripts/drivers/remote.sh" | sed '1d;$d'; echo "rmtmp '$cnj' || { echo \"\$DELWHY\"; exit 3; }"; } | HOME="$DRH" bash > "$T/o2" 2>&1; d=$?; [ ! -e "/tmp/fac-$(id -u)/$cnj" ]; e=$?
[ "$a$b$c$d$e" = 00000 ]; r=$?; [ $r = 0 ] || { echo "--18a2 fac=$a 证据=$b 收干净=$c 老记录=$d$e--"; tail -20 "$T/o"; cat "$T/o2"; cat "_tmp/factory/$cnj/out-zcode/tmpdir.txt"; ls "$CF/leases"; }
ok "远程·活名带中文：证据和文档拉得回来，远程目录和短临时目录删干净，占用放掉；老版本写的转义 tmpdir 认得出" $r
rm -rf "_tmp/factory/$cnj" "$DRH/fac/out/$cnj" _tmp/wt-dr/_tmp/evidence _tmp/wt-dr/_tmp/out
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 18b. 远程验收的起止负载在远程那台读：runner 起止各记一行（机器写场所名），随输出带回，fac accept 写进证据目录的 load.txt；忙不忙、记不记环境失败只看远程那台。
#      远程忙（钉 9999）提醒、记环境失败；主控机忙（FAC_LOADAVG 钉 9999）、远程不忙（钉 0.1）不记，load.txt 里没有主控机的数
#      （负向核对：fac accept 拿主控机取的负载判忙，第三条红；runner 不记、或不随输出带回，第一、二条红）
git worktree add -q _tmp/wt-accr -b factory/accr 2>/dev/null || git worktree add -q _tmp/wt-accr
mkdir -p _tmp/wt-accr/.agents/skills; cp -r "$T/r/.agents/skills/verify-x" _tmp/wt-accr/.agents/skills/; echo acc > _tmp/wt-accr/acc.txt
git -C _tmp/wt-accr add -A; git -C _tmp/wt-accr commit -qm acc
mkdir -p _tmp/factory/racc; printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/racc/brief.md
RACC() { printf '%s\n' "$2" > "$DRH/loadavg"; rm -rf "$CF/leases"; FAKE_VERDICT=VERIFIED DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_AUTHOR=devin FAC_LOADAVG="$1" bash "$F" accept racc zcode _tmp/wt-accr 60 > "$T/o" 2>&1; }
RACC '0.1 0.1 0.1' '0.1 0.1 0.1'; a=$?; ev="$(ls -td _tmp/factory/racc/evidence-* | head -1)"
[ "$a" = 0 ] && has "$(cat "$T/o")" '== 验收 racc：VERIFIED' && [ "$(cut -f1,2 "$ev/load.txt" | tr '\n\t' '  ')" = "开始 fh 结束 fh " ] && { read -r badn _ < <(awk -F'\t' 'NF!=6||$4!="0.1 0.1 0.1"||$5!~/^[0-9]+$/' "$ev/load.txt" | wc -l); [ "$badn" -eq 0 ]; }; r1=$?
[ $(( a | r1 )) = 0 ] || { echo "--18b 一 fac=$a--"; cat "$T/o"; cat "$ev/load.txt" 2>&1; }
RACC '0.1 0.1 0.1' '9999 1 1'; b=$?; ev="$(ls -td _tmp/factory/racc/evidence-* | head -1)"
has "$(cat "$T/o")" '验收时机器忙，结果可能受影响：结束时负载 9999' && has "$(cat "$T/o")" '（fh）' && has "$(cat "$T/o")" '记了一笔环境失败' && LC_ALL=C awk -F'\t' '$3=="factory-accr"{l=$6}END{exit !(l=="环境失败")}' _tmp/factory/accepts.tsv; r2=$?
RACC '9999 1 1' '0.1 0.1 0.1'; c=$?; ev="$(ls -td _tmp/factory/racc/evidence-* | head -1)"
! has "$(cat "$T/o")" '验收时机器忙' && ! has "$(cat "$T/o")" '记了一笔环境失败' && awk -F'\t' '$3=="factory-accr"{l=$6}END{exit !(l=="")}' _tmp/factory/accepts.tsv && ! grep -q 9999 "$ev/load.txt"; r3=$?
[ $(( a | r1 | b | r2 | c | r3 )) = 0 ] || { echo "--18b 二 fac=${b} 三 fac=${c}--"; tail -5 "$T/o"; cat "$ev/load.txt" 2>&1; }
rm -f "$DRH/loadavg"; git worktree remove --force _tmp/wt-acc-racc 2>/dev/null; git worktree remove --force _tmp/wt-accr 2>/dev/null; git branch -qD acc/racc factory/accr 2>/dev/null; rm -rf _tmp/factory/racc
[ $(( a | r1 | b | r2 | c | r3 )) = 0 ]; ok "远程验收的起止负载在远程那台读（runner 起止各记一行，机器写场所名，随输出带回）；忙不忙、记不记环境失败只看远程那台：远程忙记，主控机忙远程不忙不记、不拿主控机的顶替" $?

# 19a. 远程活到点被掐断：先清本轮令牌标记的父子进程，再做 WIP、拉回核对，核对过才删远程目录
#     （负向核对：不清令牌、不做 WIP，或核对没过也删目录，这条红）
cp "$EN/zcode" "$T/zcode-normal"
git worktree add -q _tmp/wt-cut -b cutw 2>/dev/null || git worktree add -q _tmp/wt-cut
cat > "$EN/zcode" <<'EZCUT'
#!/usr/bin/env bash
cd "$1" || exit 2
printf '%s\n' "${FAC_RUN_TOKEN:-}" > "$HOME/saw-token"   # 结果目录跑完会删：本轮令牌另存一份在远程的家里，收尾后核对进程清干净了没有
echo wip-remote > wip.txt
python3 -c "import os,time; os.setsid(); time.sleep(90)" >/dev/null 2>&1 &
python3 -c "import subprocess,sys;
try: subprocess.run([\"sleep\",\"90\"],timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired: sys.exit(124)" "$4"
EZCUT
chmod +x "$EN/zcode"
mkdir -p _tmp/factory/dcut; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dcut/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dcut _tmp/wt-cut 2 审查 > "$T/o" 2>&1; a=$?
tok="$(cat "$DRH/saw-token" 2>/dev/null)"; wip="$(cat _tmp/factory/dcut/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$a" = 124 ] && [ -n "$wip" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$wip" HEAD 2>/dev/null && grep -q 'wip.txt' _tmp/factory/dcut/out-zcode/fac-wip-status.txt && grep -q 'fac 在被掐断时替工人保存' _tmp/factory/dcut/out-zcode/fac-wip-log.txt && [ -s _tmp/factory/dcut/out-zcode/handover.md ] && grep -q '交接清单' "$T/o" && token_gone "$tok" && [ ! -d "$DRH/fac/work/dcut" ] && [ ! -e "$DRH/fac/out/dcut" ]; rc19a=$?
[ "$rc19a" = 0 ] || { echo "--19a fac=$a tok=$tok wip=$wip--"; cat "$T/o"; ls -la _tmp/factory/dcut/out-zcode "$DRH/fac/out/dcut" 2>&1; }
ok "远程被掐断：WIP 和 handover 拉回，脱组孙进程清掉，核对过后才删远程目录" $rc19a

# 19b/19c. 主连接断在收尾中途：拉回核对失败要退出非 0、保远程目录并给一条恢复命令；没拉回前重派同名活在 push 前先拉回，拉不回就停下；占着保留的占用时不排队
#     （负向核对：pull 不核对、失败照删目录，这两条红；push 的两条见 19c，重派不空等见 19h）
cat > "$EN/zcode" <<'EZCOM'
#!/usr/bin/env bash
cd "$1" || exit 2
echo worker-change > committed.txt
git add committed.txt
git commit -qm worker-commit
echo remote-worker-report > "$3/stdout.txt"
EZCOM
chmod +x "$EN/zcode"; rm -f "$DRH/down"
mkdir -p _tmp/factory/dcut2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dcut2/brief.md
( i=0; while [ ! -f "$DRH/fac/out/dcut2/stop.pids" ] && [ $i -lt 1000 ]; do sleep 0.01; i=$((i+1)); done; [ -f "$DRH/fac/out/dcut2/stop.pids" ] && touch "$DRH/down" && echo "$(( $(date +%s)+900 )) 五小时额度" > _tmp/factory/dcut2/out-zcode/cooldown ) & wp=$!   # 同时额度用完：占用照样要留着（以前额度那段先把占用放了，远程的东西没人认得）
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dcut2 _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
kill "$wp" 2>/dev/null || :; rm -f "$CF/cooldown/zcode"
firstbad="$(cat "$T/o")"
rhead="$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)"
[ "$a" != 0 ] && has "$firstbad" '拉回失败' && has "$firstbad" '远程路径：fh:~/fac/work/dcut2' && has "$firstbad" '重连后一条命令拉回' && has "$firstbad" 'remote.sh pull' && has "$firstbad" 'FAC_RECOVER=1' && [ -d "$DRH/fac/work/dcut2" ] && [ -d "$DRH/fac/out/dcut2" ] && find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19b=$?
lf="$(python3 - "$H" <<'PYLF'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("fh","schedproj","dcut2","zcode")
print(r["file"] if r else "")
PYLF
)"
python3 - "$H" "$lf" <<'PYHELDTEST'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
path=sys.argv[2]
rows=placing.read_leases()
row=next((x for x in rows if x.get("file")==path),None)
assert row and row.get("held"), "拉回失败的占用没标保留"
placing.reap_leases([{"name":"fh","type":"host","conn":"fh"}], {})
assert os.path.exists(path), "标保留的占用被过期回收"
assert any(x.get("file")==path for x in placing.active_leases(placing.read_leases())), "标保留的占用不算在用"
PYHELDTEST
rc19hold=$?
# 19h. 同名活的占用标着保留时重派：属于这件活自己、又不会过期，排队等到超时也轮不到——当场退出 73、给出能照抄的恢复命令，不空等
#      （负向核对：fac run 不认这份保留占用，排队到 FAC_QUEUE_MAX（或 FAC_NO_QUEUE 退回本机），退出码不是 73、没有恢复命令，这条红）
t0=$(date +%s)
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_QUEUE_MAX=2 FAC_QUEUE_POLL=0.2 "$H/scripts/compat/timeout" 60 bash "$F" run zcode dcut2 _tmp/wt-cut 60 审查 > "$T/reheld" 2>&1; h=$?
hel=$(( $(date +%s) - t0 )); hrep="$(cat "$T/reheld")"
[ "$h" = 73 ] && [ "$hel" -lt 20 ] && has "$hrep" '这件活上次没收干净，不排队、不重派' && has "$hrep" '先恢复再重派' && has "$hrep" 'FAC_RECOVER=1' && has "$hrep" 'remote.sh pull' && has "$hrep" "FAC_LEASE_FILE=$lf " && [ -e "$lf" ] && [ -d "$DRH/fac/work/dcut2" ]; rc19h=$?
[ "$rc19h" = 0 ] || { echo "--19h fac=$h 用时=${hel}s--"; cat "$T/reheld"; }
ok "同名活的占用标保留时重派：当场退出 73、给出恢复命令，不排队空等（${hel} 秒）" $rc19h
# 19c. 没拉回的远程提交还在时重派同名活：push 前先把它拉回本机再派；拉不回（本机分支和它分叉）就停下，远程提交不被盖掉
#      （负向核对：push 不先拉回，前半退出非 0，红；不查远程头照 -f 推，后半的裸仓库头被换掉，红）
rm -f "$DRH/down"
penv="FAC_PLACE_CONN=fh FAC_JOB=dcut2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE=$SP/_tmp/wt-cut FAC_BRIEF=$SP/_tmp/factory/dcut2/brief.run.md FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT=$SP FAC_PROJECT=schedproj DRIVER_REMOTE_HOME=$DRH"
oldhead="$(git -C _tmp/wt-cut rev-parse HEAD)"; git -C _tmp/wt-cut commit -q --allow-empty -m 本机分叉
env $penv FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/repush" 2>&1; b=$?
rep="$(cat "$T/repush")"
[ "$b" != 0 ] && has "$rep" '重派保护' && has "$rep" "$rhead" && has "$rep" '不能快进' && has "$rep" '不能强推盖掉' && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rhead" ] && ! git -C _tmp/wt-cut merge-base --is-ancestor "$rhead" HEAD 2>/dev/null; rc19c=$?
git -C _tmp/wt-cut update-ref HEAD "$oldhead"
env $penv FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/repush2" 2>&1; c2=$?
[ "$c2" = 0 ] && has "$(cat "$T/repush2")" '已先拉回' && git -C _tmp/wt-cut merge-base --is-ancestor "$rhead" HEAD 2>/dev/null && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rhead" ]; rc19c2=$?
[ "$rc19c2" = 0 ] || { echo "--19c2 push=$c2--"; cat "$T/repush2"; }
# 19c3. runner 干完推不上裸仓库（push.rc）时重派同名活：远程工作目录的头比裸仓库的新——push 先在远程推上分支，再拉回本机，接着派
#      （负向核对：拿掉“先在远程推上分支”那一步，远程头和裸仓库对不上，报重派保护退出 1，这条红）
rw0="$(git -C "$DRH/fac/work/dcut2" rev-parse HEAD)"; echo runner-unpushed > "$DRH/fac/work/dcut2/runner-unpushed.txt"
git -C "$DRH/fac/work/dcut2" add runner-unpushed.txt; git -C "$DRH/fac/work/dcut2" commit -qm runner-unpushed; rw1="$(git -C "$DRH/fac/work/dcut2" rev-parse HEAD)"
git --git-dir="$DRH/fac/schedproj.git" update-ref refs/heads/cutw "$rw0"   # 照 runner 没推上：裸仓库的头停在上一轮
env $penv FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/repush3" 2>&1; c3=$?
[ "$c3" = 0 ] && has "$(cat "$T/repush3")" '已先拉回' && [ "$rw1" != "$rw0" ] && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rw1" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$rw1" HEAD 2>/dev/null; rc19c3=$?
[ "$rc19c3" = 0 ] || { echo "--19c3 push=$c3--"; cat "$T/repush3"; }
ok "runner 的提交没推上裸仓库时重派同名活：push 先在远程推上分支，再拉回本机分支，接着派" $rc19c3
FAC_PLACE_CONN=fh FAC_JOB=dcut2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-cut" FAC_BRIEF="$SP/_tmp/factory/dcut2/brief.run.md" FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PROJECT=schedproj FAC_NOTE_DIR="$SP/_tmp/wt-cut/_tmp/notes/dcut2-zcode" FAC_RECOVER=1 FAC_LEASE_FILE="$lf" DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" pull > "$T/repull" 2>&1; c=$?
[ "$c" = 0 ] && git -C _tmp/wt-cut merge-base --is-ancestor "$rhead" HEAD 2>/dev/null && [ ! -d "$DRH/fac/work/dcut2" ] && [ ! -e "$DRH/fac/out/dcut2" ] && [ ! -e "$lf" ]; rc19d=$?
[ "$rc19b" = 0 ] || { echo "--19b first fac=$a--"; cat "$T/o"; ls -la "$DRH/fac/work" "$CF/leases" 2>&1; }
[ "$rc19c" = 0 ] || { echo "--19c repush=$b--"; cat "$T/repush"; }
[ "$rc19d" = 0 ] || { echo "--19d repull=$c--"; cat "$T/repull"; }
ok "断主连接后拉回核对失败：退出非 0、保远程目录和占用，重连后一条命令拉回" $rc19b
ok "没拉回的远程提交还在、拉不回（本机分叉）：push 前停下报出提交号，远程提交不被盖掉" $rc19c
ok "没拉回的远程提交拉得回：push 前先拉回并进本机分支，再接着派" $rc19c2
ok "拉回失败留下的占用标保留：不被过期回收，仍算在用" $rc19hold
ok "重连后用给出的 remote.sh pull 命令能把远程提交拉回" $rc19d
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 20b. 远程：每件活的临时文件关进自己的目录（TMPDIR 是 ~/fac/out/<活名>/tmp），正常结束、失败、到点被掐断三种都不留——拉回核过以后结果目录连临时目录、工作目录一起删
#      （负向核对：runner 不导出 TMPDIR，三份 tmpdir.txt 里是空的，红；destroy files 只删工作目录不删结果目录，三处“结果目录不在了”红）
cat > "$EN/zcode" <<'EZT20'
#!/usr/bin/env bash
cd "$1" || exit 2
mkdir -p "$3"; echo 留下的临时文件 > "${TMPDIR:-/tmp}/fac-tmp-probe.txt"; printf '%s\n' "${TMPDIR:-}" > "$3/tmpdir.txt"
case "$FAC_JOB" in *-fail) echo 坏在这里 > "$3/stderr.txt"; exit 3;; *-cut) python3 -c "import subprocess,sys
try: subprocess.run(['sleep','90'],timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired: sys.exit(124)" "$4"; exit $?;; esac
echo remote-tmp-report > "$3/stdout.txt"
EZT20
chmod +x "$EN/zcode"; tmr=""
for st in ok fail cut; do job="tm-$st"; mkdir -p "_tmp/factory/$job"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$job/brief.md"
  tmo=60; [ "$st" != cut ] || tmo=2
  DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode "$job" _tmp/wt-cut "$tmo" 调研 > "$T/o" 2>&1; a=$?   # 用调研：审查按分支数轮数，成功一轮会让后面用这根工作树的复审闸错位
  case "$st" in ok) [ "$a" = 0 ];; fail) [ "$a" != 0 ] && [ "$a" != 124 ];; cut) [ "$a" = 124 ];; esac || tmr+=" ${st}:fac=$a"
  [ "$(cat "_tmp/factory/$job/out-zcode/tmpdir.txt" 2>/dev/null)" = "$(rtmpd "$job")" ] && [ ! -e "$(rtmpd "$job")" ] && [ ! -e "$DRH/fac/out/$job" ] && [ ! -e "$DRH/fac/work/$job" ] || tmr+=" ${st}:目录或 tmpdir.txt 不对（$(cat "_tmp/factory/$job/out-zcode/tmpdir.txt" 2>/dev/null)）"; done
[ -z "$tmr" ] || { echo "--20b $tmr--"; tail -12 "$T/o" | cut -c1-300; }
ok "远程：临时文件关进这件活自己的目录，正常结束、失败、到点被掐断三种都不留 tmp，结果目录、工作目录都删$([ -z "$tmr" ] || echo " --$tmr")" $([ -z "$tmr" ] && echo 0 || echo 1)
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 20a. 派工前顺手扫这台远程机（remote.sh push）：只看 ~/fac/out/<活名>、~/fac/work/<活名> 和这个项目裸仓库里的分支。四样都核过才删：超过 FAC_KEEP_DAYS 天没动、
#      没有进程在用、主控机上没有它的占用登记（在用、待恢复的都不删）、工作目录没有未提交的改动也没有没推上裸仓库的提交；材料分支 fac/mat-<提交号> 过期就删，
#      作者分支要没有对应的工作目录和结果目录、过期、提交在主控机仓库里都有才删。有一样说不准就留下并说一句；名字带空格的、软链接不碰
#      （负向核对：sweep_dirs 不问占用登记，“留 hel”没了、hel 被删，红；不等 git 核对就删，dir、unp 被删，红；okname 认带空格的名字，sp ace 被删，红；
#       候选分支不回主控机核提交，ghost 被删，红；rmjob/facroot 不验软链接，lnk 指向的目录被删，红）
ref="$T/oldref"; : > "$ref"; touch_rel -400000 "$ref"; mkdir -p "$T/elsewhere"; BG="$DRH/fac/schedproj.git"
mkout() { mkdir -p "$DRH/fac/out/$1/o"; echo x > "$DRH/fac/out/$1/o/stdout.txt"; printf 'FAC_CTL=%s\nFAC_AT=1\n' "$MYCTL" > "$DRH/fac/out/$1/fac-ctl"; }   # 这里的目录都打着自己这台主控机的标记（fac-ctl，主控机编号在 FAC_HOME/ctl-id，20c 核它），按 FAC_KEEP_DAYS 算过期；没有标记的、别的主控机派的在 20c
MYCTL=0123456789abcdef; printf '%s\n' "$MYCTL" > "$CF/ctl-id"   # 这台主控机的随机编号：和占用登记在同一个 FAC_HOME 里，不另指
mkwork() { git clone -q "$BG" "$DRH/fac/work/$1" -b cutw 2>/dev/null; }
age() { find "$1" -type f -exec touch -r "$ref" {} + 2>/dev/null; }
rm -rf "$DRH/fac/out" "$DRH/fac/work"; mkout old1; mkwork old1; age "$DRH/fac/out/old1"; age "$DRH/fac/work/old1"   # 过期、干净、提交都在裸仓库：删
# 有的云端机器自带的服务会往新克隆里放 git cat-file --batch… 助手：不算有人在用，照删，删前收掉它（负向核对：busy 不放过它，old1 留着，红）
mkfifo "$T/lfsin"; sleep 60 > "$T/lfsin" & lfs0=$!; (cd "$DRH/fac/work/old1" && exec git cat-file --batch-check < "$T/lfsin" > /dev/null 2>&1) & lfs1=$!
mkout rec   # 没过期：留
mkout use; sleep 60 & upid=$!; echo "$upid" > "$DRH/fac/out/use/worker.pid"; age "$DRH/fac/out/use"   # 工人进程还在：留
mkout hel; age "$DRH/fac/out/hel"   # 主控机上有保留的占用登记：留
mkout dir; mkwork dir; echo 改动 > "$DRH/fac/work/dir/dirty.txt"; age "$DRH/fac/out/dir"; age "$DRH/fac/work/dir"   # 有没提交的改动：留
mkout unp; mkwork unp; echo 没推 > "$DRH/fac/work/unp/unpushed.txt"; git -C "$DRH/fac/work/unp" add unpushed.txt; git -C "$DRH/fac/work/unp" commit -qm unpushed; git -C "$DRH/fac/work/unp" push -q "$BG" HEAD:refs/heads/ghost; age "$DRH/fac/out/unp"; age "$DRH/fac/work/unp"   # 提交没推上裸仓库的 cutw（只在 ghost 上）：留；ghost 的提交主控机仓库里没有
refw="$T/refw"; : > "$refw"; touch_rel -1728000 "$refw"; mkwork onlyw; find "$DRH/fac/work/onlyw" -type f -exec touch -r "$refw" {} + 2>/dev/null   # 只剩工作目录（没有标记的老目录要满 20 天），干净、都推上了：删
mkout lnk; rm -rf "$DRH/fac/out/lnk"; ln -s "$T/elsewhere" "$DRH/fac/out/lnk"   # 软链接：不碰
mkout "sp ace"; age "$DRH/fac/out/sp ace"; mkdir -p "$DRH/fac/out/-weird"; age "$DRH/fac/out/-weird"   # 名字带空格、- 开头：不像活名，留
lhel="$(python3 - "$H" <<'PYHL'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
row={"place":"fh","place_type":"host","conn":"fh","project":"schedproj","job":"hel","engine":"zcode","role":"审查","pid":os.getpid(),"proc_start":placing.process_start(os.getpid()),"held":"测试：待恢复","ts":int(time.time())}
with placing.lease_lock(): print(placing.write_lease(row))
PYHL
)"
csha="$(git -C _tmp/wt-cut rev-parse HEAD)"; gsha="$(git -C "$DRH/fac/work/unp" rev-parse HEAD)"
git --git-dir="$BG" update-ref refs/heads/fac/mat-old "$csha"; touch_rel -400000 "$BG/refs/heads/fac/mat-old"   # 过期的材料分支：删
git --git-dir="$BG" update-ref refs/heads/fac/mat-new "$csha"   # 没过期：留
git --git-dir="$BG" update-ref refs/heads/br2 "$csha"; touch_rel -400000 "$BG/refs/heads/br2"   # 作者分支：没有对应目录、过期、提交主控机仓库里有：删
git --git-dir="$BG" update-ref refs/heads/br1 "$csha"; touch_rel -400000 "$BG/refs/heads/br1"; mkdir -p "$DRH/fac/out/br1job"; printf 'BRANCH=br1\n' > "$DRH/fac/out/br1job/run.env"   # 还有结果目录记着它：留
touch_rel -400000 "$BG/refs/heads/ghost"   # 提交主控机仓库里没有（只在裸仓库的 ghost 上）：留
senv="FAC_PLACE_CONN=fh FAC_JOB=swp1 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE=$SP/_tmp/wt-cut FAC_BRIEF=$SP/_tmp/factory/dcut2/brief.run.md FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT=$SP FAC_PROJECT=schedproj DRIVER_REMOTE_HOME=$DRH"
rm -rf _tmp/factory/swp1; mkdir -p _tmp/factory/swp1/out-zcode   # fac run 会先建好这件活的 out 目录，扫描的说明写在这里
env $senv FAC_OUT="$SP/_tmp/factory/swp1/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/swpush" 2>&1; sw=$?
swtxt="$(cat _tmp/factory/swp1/out-zcode/remote-sweep.txt 2>/dev/null)"; swb=""
has "$swtxt" '远程 fh 残留：删 old1' && has "$swtxt" '留 rec：3 天内动过' && grep -q '留 use：工人进程 [0-9]* 还在' <<<"$swtxt" && has "$swtxt" '留 hel：主控机上有它的占用登记（在用，或待恢复）' && has "$swtxt" '留 dir：工作目录有没提交的改动' && has "$swtxt" '留 unp：工作目录的提交没推上裸仓库（或看不出）' && has "$swtxt" '删 onlyw' && grep -q '留 lnk：.*fac/out/lnk 是软链接，删下去会删到别处' <<<"$swtxt" && has "$swtxt" '留 sp ace：名字不像活名' && has "$swtxt" '删材料分支 fac/mat-old' && has "$swtxt" "删分支 br2（提交 $csha 主控机仓库里有）" && has "$swtxt" '留分支 br1：还有结果目录记着它' || swb="${swb} 第2处;"
[ ! -e "$DRH/fac/out/old1" ] && [ ! -e "$DRH/fac/work/old1" ] && [ ! -e "$DRH/fac/work/onlyw" ] || swb="${swb} 第3处;"
for d in out/rec out/use out/hel out/dir work/dir out/unp work/unp "out/sp ace" out/-weird out/br1job; do [ -d "$DRH/fac/$d" ] || swb="${swb} 第4处;"; done
[ -L "$DRH/fac/out/lnk" ] && [ -d "$T/elsewhere" ] || swb="${swb} 第5处;"
git --git-dir="$BG" rev-parse -q --verify refs/heads/fac/mat-old >/dev/null 2>&1 && swb="${swb} 第6处;"; git --git-dir="$BG" rev-parse -q --verify refs/heads/br2 >/dev/null 2>&1 && swb="${swb} 第6处;"
for b in main cutw fac/mat-new br1 ghost; do git --git-dir="$BG" rev-parse -q --verify "refs/heads/$b" >/dev/null 2>&1 || swb="${swb} 第7处;"; done
[ "$sw" = 0 ] || swb="${swb} 第8处;"
kill "$lfs0" 2>/dev/null; wait "$lfs1" 2>/dev/null; lfs2=$?; rm -f "$T/lfsin"; [ ! -d /proc ] || [ "$lfs2" = 143 ] || swb="${swb} 第9处;"   # 删前收掉了（没收，它等到输入关了才自己退，退出码是 0）
swd="$swb"; [ -n "$swb" ] && swb=1 || swb=0   # 哪处没对写进说明，退出码只看有没有
[ "$swb" = 0 ] || { echo "--20a push=$sw 哪处没对：$swd 助手退出码=$lfs2--"; cut -c1-300 "$T/swpush" | tail -15; ls "$DRH/fac/out" "$DRH/fac/work"; }
ok "派工前顺手扫远程：过期、没人在用、没占用登记、干净且都推上了的才删；没过期、在用、有占用、有改动、没推回、名字带空格、软链接的都留并说一句；过期材料分支删，作者分支没有对应目录、过期、提交主控机有才删 $swtxt" $swb
kill "$upid" 2>/dev/null; rm -f "$lhel"; rm -rf "$DRH/fac/out" "$DRH/fac/work" _tmp/factory/swp1 "$T/elsewhere"
for b in fac/mat-new br1 ghost; do git --git-dir="$BG" update-ref -d "refs/heads/$b"; done; true

# 一闪而过的进程正好停在目录里不算有人在用，一直在的算（负向核对：busy 看到就算、不隔一下再看，第一条红）；没有 /proc 就用 lsof，两样都没有算看不清、留着（负向核对：查不了当没人用，后两条红）
BTXT="$(sed -n "/^IFS= read -r -d '' GUARD/,/^EOG$/p" "$H/scripts/drivers/remote.sh" | sed '1d;$d')"; bw="$T/busyw"; mkdir -p "$bw"; ln -s "$bw" "$T/busyl"
bsy() { { printf '%s\n' "$BTXT" "${1:-}"; echo 'busy /nonexistent "$BW"'; } | BW="$T/busyl" bash; }   # 路径经过软链接（家目录是软链接的机器）也认得出
(cd "$bw" && exec sleep 0.5) & bp=$!; b1="$(bsy)"; r1=$?; wait "$bp"; (cd "$bw" && exec sleep 30) & bp=$!; sleep 0.1; b2="$(bsy)"; r2=$?; 
b3="$(bsy 'cwds() { return 1; }')"; r3=$?; r4=0
if command -v lsof >/dev/null 2>&1; then b4="$(bsy "$(printf '%s\n' "$BTXT" | sed -n '/^cwds() {/,/esac; }$/p' | sed 's#-d /proc/self#-d /no-proc#')")"; r4=$?; has "$b4" 'sleep 30' || r4=1; fi
kill "$bp"; wait "$bp" 2>/dev/null; rm -f "$T/busyl"
[ "$r3" = 0 ] && has "$b3" '看不清有没有进程在用' && [ "$r4" = 0 ] && [ "$r1" = 1 ] && [ -z "$b1" ] && [ "$r2" = 0 ] && has "$b2" '有进程的工作目录在里面（' && has "$b2" 'sleep 30'; r=$?; [ $r = 0 ] || echo "--20a2 路过=$r1 [$b1] 在用=$r2 [$b2] 看不清=$r3 [$b3] lsof=$r4 [${b4:-}]--"
ok "扫远程目录：一闪而过的进程不算有人在用，一直停在里面的算，报出是哪个进程；没有 /proc 用 lsof 查，查不了的留着" $r; rm -rf "$bw"

# 20c. 删远程活的目录只走一处核对（GUARD 里的 delok/rmdel/rmtmp/rmjob）+ 顺手扫的几样，审查 c3r 的五组复现各成一条：
#      ① 从 ~/fac 到目标哪一级是软链接都不删（以前 rmtmp 先删后验：out/<活名> 链到别处，别处的 tmp/KEEP 被删；rmjob 只验活名那一级：out 链到 ~/fac、活名叫 <项目>.git，
#      裸仓库被删）；② 工作目录里被忽略的文件也算没取回的：_tmp/evidence、非依赖缓存的都留并报出来，只有 node_modules、__pycache__ 这类才删；
#      ③ 候选分支的提交要被主控机的有效引用包含：commit-tree 造的游离提交推成裸仓库的分支，主控机对象库里有、没有引用包含，不删；
#      ④ 远程 out/<活名>/fac-ctl 记主控机编号（push 写，随机生成、不写机器名）：别的主控机派的不碰，没有标记的老目录不满 14 天不动；
#      ⑤ 结果目录记了短临时目录（路径太长时 /tmp/fac-<uid>/<活名>）的，destroy 连它一起清；记的不是这一种写法、那一级是软链接的都不删（只碰自己建的那一件活的目录）；
#      ⑥ 顺手扫的远程命令最长 60 秒（FAC_SSH_TIMEOUT 再大也是 60），装死超时也不影响派工
#      （负向核对：① delok 不逐级查软链接、rmtmp 不先验结果目录，两处 KEEP 被删，红；② sweep_dirs 不问 --ignored，evi、ign 被删，红；③ 候选还用 cat-file -e，ghost2 被删，红；
#       ④ sweep 不看 fac-ctl，oth、old4 被删，红；push 不写 fac-ctl，swp2 的标记核对红；⑤ rmjob 不先读 tmpdir，短目录还在，红；⑥ 两条命令还用 T_SSH，日志里是 timeout 300，红）
GTXT="$(sed -n "/^IFS= read -r -d '' GUARD/,/^EOG$/p" "$H/scripts/drivers/remote.sh" | sed '1d;$d')"   # GUARD 原样取出来，在假家目录里直接调（审查就是这么复现的）
gsh() { { printf '%s\n' "$GTXT" "$@"; } | HOME="$DRH" bash; }
dsh() { local da="$1"; shift; env $senv "$@" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" $da > "$T/c3out" 2>&1; }   # dsh <动作> 变量=值…：senv 后面的同名变量盖过它（换活名用）
X20="$T/x20c"; mkdir -p "$X20/tmp" "$DRH/fac/out" "$DRH/fac/schedproj.git"; echo KEEP > "$X20/tmp/KEEP"
ln -s "$X20" "$DRH/fac/out/symj"; gsh 'rmtmp symj; r=$?; echo "WHY=$DELWHY"; exit $r' > "$T/c1"; c1=$?
[ "$c1" != 0 ] && [ -f "$X20/tmp/KEEP" ] && has "$(cat "$T/c1")" 'fac/out/symj 是软链接'; wa=$?
rm "$DRH/fac/out/symj"; rmdir "$DRH/fac/out"; echo K > "$DRH/fac/schedproj.git/KEEP"; ln -s "$DRH/fac" "$DRH/fac/out"
gsh 'rmjob schedproj.git; r=$?; echo "WHY=$DELWHY"; exit $r' > "$T/c2"; c2=$?; [ "$c2" != 0 ] && [ -f "$DRH/fac/schedproj.git/KEEP" ] && has "$(cat "$T/c2")" 'fac/out 是软链接'; wb=$?
dsh "destroy files" FAC_JOB=schedproj.git FAC_OUT="$SP/_tmp/factory/swp2/out-zcode"; c3=$?; [ "$c3" != 0 ] && [ -f "$DRH/fac/schedproj.git/KEEP" ] && has "$(cat "$T/c3out")" '远程目录没删'; wc=$?
rm "$DRH/fac/out"; mkdir -p "$DRH/fac/out/race/o" "$X20/race"; echo KEEP > "$X20/race/KEEP"   # 核完到删之间 out 被换成链到别处的软链接：不删、说没删掉（负向核对：rmdel 还按整条路径 rm -rf，别处的 KEEP 被删，红）
gsh 'eval "delok0() $(declare -f delok | sed 1d)"; delok() { delok0 "$@" || return; mv "$HOME/fac/out" "$HOME/fac/out.real"; ln -s '"'$X20'"' "$HOME/fac/out"; }; rmdel out race; r=$?; echo "WHY=$DELWHY"; exit $r' > "$T/c4" 2>&1; c4=$?
[ "$c4" != 0 ] && [ -f "$X20/race/KEEP" ] && [ -d "$DRH/fac/out.real/race" ] && has "$(cat "$T/c4")" '核完以后目录被换过'; wr=$?
rm "$DRH/fac/out"; rm -rf "$DRH/fac/out.real"; mkdir -p "$DRH/fac/out"
LJ="tmplong-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"; SO="$DRH/fac/out/$LJ"; ST="/tmp/fac-$(id -u)/$LJ"; SWO="FAC_OUT=$SP/_tmp/factory/swp2/out-zcode"
hadst=0; [ -d "${ST%/*}" ] || hadst=1   # /tmp/fac-<uid> 本来没有的是这次建的，用完拆掉
mkdir -p "$SO/o" "$DRH/fac/work/$LJ" "$ST" 2>/dev/null && echo KEEP > "$ST/KEEP" && printf '%s\n' "$ST" > "$SO/tmpdir"; e0=$?
dsh "destroy files" FAC_JOB="$LJ" "$SWO"; e1=$?
[ "$e0" = 0 ] && [ "$e1" = 0 ] && [ ! -e "$SO" ] && [ ! -e "$DRH/fac/work/$LJ" ] && [ ! -e "$ST" ]; we=$?
mkdir -p "$SO/o" "$DRH/fac/work/$LJ" "$X20/else"; echo KEEP > "$X20/else/KEEP"; printf '%s\n' "$X20/else" > "$SO/tmpdir"   # 记的不是那一种写法：都不删
dsh "destroy files" FAC_JOB="$LJ" "$SWO"; e2=$?
[ "$e2" != 0 ] && [ -d "$SO" ] && [ -d "$DRH/fac/work/$LJ" ] && [ -f "$X20/else/KEEP" ] && has "$(cat "$T/c3out")" 'tmpdir 记的不是'; wf=$?
printf '%s\n' "$ST" > "$SO/tmpdir"; ln -sfn "$X20" "$ST"   # 短目录那一级是软链接：都不删
dsh "destroy files" FAC_JOB="$LJ" "$SWO"; e3=$?
[ "$e3" != 0 ] && [ -f "$X20/tmp/KEEP" ] && [ -d "$SO" ] && has "$(cat "$T/c3out")" '里有软链接'; wg=$?
rm -f "$ST"; [ "$hadst" = 1 ] && rmdir "${ST%/*}" 2>/dev/null; rm -rf "$SO" "$DRH/fac/work/$LJ"
[ "${wa}${wb}${wc}${we}${wf}${wg}${wr}" = 0000000 ]; r=$?; [ $r = 0 ] || { echo "--20c 删目录核对 活名级软链=$wa out链到fac=$wb destroy=$wc 短目录=$we 记错=$wf 短目录软链=$wg 中途换目录=$wr--"; cut -c1-260 "$T/c1" "$T/c2" "$T/c4" "$T/c3out"; }
ok "删远程活的目录只走一处核对：~/fac 到目标哪一级是软链接都不删、说清哪一级（rmtmp、rmjob、destroy files），核完到删之间被换掉也不删错；登记过短临时目录的一起清，记的不是那一种写法、那一级是软链接的都不删" $r

# 20d. 停远程活：活名带命令行记号的，直接调驱动也不收、不执行；老版本派的活没有令牌、又不理 TERM 的，停到真没了才算停干净；不沿用环境里别人的令牌
#      （负向核对：去掉驱动入口那条 case，inj 被建出来，红；leftpids 换回 scanpids，进程还在却退 0，红；去掉开头清空令牌那句，旁人的进程被停，红）
rm -f "$DRH/inj"; dsh poll FAC_JOB='x$(touch inj)' FAC_OUT="$T/injo"; a=$?; dsh "destroy stop" FAC_JOB='x$(touch inj)' FAC_OUT="$T/injo"; b=$?; [ "$a" = 2 ] && [ "$b" = 2 ] && [ ! -e "$DRH/inj" ] && [ ! -e inj ]; wa=$?
mkdir -p "$DRH/fac/out/notok"; bash -c 'trap "" TERM; while :; do sleep 0.2; done' & np=$!; echo $np > "$DRH/fac/out/notok/worker.pid"
FAC_RUN_TOKEN="sc20d-$$" sleep 120 & op=$!; sleep 0.3
dsh "destroy stop" FAC_JOB=notok FAC_RUN_TOKEN="sc20d-$$" FAC_OUT="$T/injo"; a=$?; np_st="$(ps -o stat= -p $np 2>/dev/null)"; case "$np_st" in ''|Z*) wb=0;; *) wb=1;; esac; [ "$a" = 0 ] || wb=2
kill -0 $op 2>/dev/null; wc=$?; kill -9 $np $op 2>/dev/null; wait $np $op 2>/dev/null; rm -rf "$DRH/fac/out/notok" "$T/injo"
[ "$wa$wb$wc" = 000 ]; r=$?; [ $r = 0 ] || { echo "--20d 活名=$wa 没令牌的停净=$wb 旁人的没动=$wc--"; cat "$T/c3out"; }
ok "停远程活：带命令行记号的活名驱动也不收；没令牌又不理 TERM 的停到真没了才算停；环境里别人的令牌不沿用" $r

# 20d2. 工人自己起的浏览器、服务不带令牌：停活时按工作目录认得出；目录已经删了还在跑的，删目录时、下次派活前停掉；别的活的不动（2026-12-15：一个无头浏览器留在删掉的目录里占了 6.5 个核一小时四十多分钟）
#       （负向核对：scanpids 去掉按目录认的那句，第一半红；reapgone 直接返回，第二半红；去掉“已删”的判断，别的活的进程被停，红）
for x in cwdj othj; do mkdir -p "$DRH/fac/work/$x/sub" "$DRH/fac/out/$x"; done
p1="$(cd "$DRH/fac/work/cwdj/sub" && { env -u FAC_RUN_TOKEN sleep 300 >/dev/null 2>&1 & echo $!; })"; p2="$(cd "$DRH/fac/work/othj" && { sleep 300 >/dev/null 2>&1 & echo $!; })"
dead() { local s; s="$(ps -o stat= -p "$1" 2>/dev/null)"; case "$s" in ''|Z*) return 0;; esac; return 1; }
dsh "destroy stop" FAC_JOB=cwdj FAC_OUT="$T/injo2"; a=$?; dead "$p1"; b=$?; dead "$p2" && c=1 || c=0
d=0; if [ -d /proc/self ]; then
  p3="$(cd "$DRH/fac/work/cwdj/sub" && { sleep 300 >/dev/null 2>&1 & echo $!; })"; rm -rf "$DRH/fac/work/cwdj"; gsh 'reapgone' > "$T/o"; dead "$p3" && has "$(cat "$T/o")" '停掉 1 个进程' || d=1; dead "$p2" && d=2; kill -9 "$p3" 2>/dev/null
  mkdir -p "$DRH/fac/work/othj/build"; p4="$(cd "$DRH/fac/work/othj/build" && { sleep 300 >/dev/null 2>&1 & echo $!; })"; rm -rf "$DRH/fac/work/othj/build"; mkdir "$DRH/fac/work/othj/build"; gsh 'reapgone' > "$T/o"; dead "$p4" && d=3; kill -9 "$p4" 2>/dev/null; fi   # 子目录重建过、活的目录还在：不动
kill -9 "$p1" "$p2" 2>/dev/null; rm -rf "$DRH/fac/work/cwdj" "$DRH/fac/work/othj" "$DRH/fac/out/cwdj" "$DRH/fac/out/othj" "$T/injo2"
[ "$a$b$c$d" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--20d2 停=$a 按目录认=$b 旁人的没动=$c 已删的=$d--"; cat "$T/c3out" "$T/o"; }
ok "工人自己起的、不带令牌的进程：停活时按工作目录停掉；工作目录已经删了还在跑的也停；别的活的不动" $r

ref4="$T/ref4"; : > "$ref4"; touch_rel -345600 "$ref4"; ref20="$T/ref20"; : > "$ref20"; touch_rel -1728000 "$ref20"   # 4 天前（过了 3 天、没过 14 天）、20 天前
OTHER=fedcba9876543210
mkout2() { mkdir -p "$DRH/fac/out/$1/o"; echo x > "$DRH/fac/out/$1/o/stdout.txt"; [ -z "${2:-}" ] || printf 'FAC_CTL=%s\nFAC_AT=1\n' "$2" > "$DRH/fac/out/$1/fac-ctl"; }
age2() { find "$1" -type f -exec touch -r "$2" {} + 2>/dev/null; }
rm -rf "$DRH/fac/out" "$DRH/fac/work"
mkout2 evi "$MYCTL"; mkwork evi; mkdir -p "$DRH/fac/work/evi/_tmp/evidence"; echo 重要 > "$DRH/fac/work/evi/_tmp/evidence/important.txt"; age2 "$DRH/fac/out/evi" "$ref4"; age2 "$DRH/fac/work/evi" "$ref4"   # 证据没取回：留
mkout2 ign "$MYCTL"; mkwork ign; echo 秘密 > "$DRH/fac/work/ign/secret.log"; printf 'secret.log\n' >> "$DRH/fac/work/ign/.git/info/exclude"; age2 "$DRH/fac/out/ign" "$ref4"; age2 "$DRH/fac/work/ign" "$ref4"   # 被忽略的非依赖缓存：留
mkout2 dep "$MYCTL"; mkwork dep; mkdir -p "$DRH/fac/work/dep/node_modules/x" "$DRH/fac/work/dep/__pycache__"; echo a > "$DRH/fac/work/dep/node_modules/x/a"; echo b > "$DRH/fac/work/dep/__pycache__/b.pyc"; printf 'node_modules/\n__pycache__/\n' >> "$DRH/fac/work/dep/.git/info/exclude"; age2 "$DRH/fac/out/dep" "$ref4"; age2 "$DRH/fac/work/dep" "$ref4"   # 只有依赖缓存：删
mkout2 oth "$OTHER"; mkwork oth; age2 "$DRH/fac/out/oth" "$ref20"; age2 "$DRH/fac/work/oth" "$ref20"   # 别的主控机派的：留
mkout2 old4; echo 任务 > "$DRH/fac/out/old4/brief.run.md"; mkwork old4; age2 "$DRH/fac/out/old4" "$ref4"; age2 "$DRH/fac/work/old4" "$ref4"   # 没有标记、4 天：留
mkout2 misc; age2 "$DRH/fac/out/misc" "$ref20"   # 没有标记、也没有派工留下的文件（别人自己放的）、20 天：留（负向核对：不问 ours，misc 被删，红）
mkout2 old20; echo 任务 > "$DRH/fac/out/old20/brief.run.md"; mkwork old20; age2 "$DRH/fac/out/old20" "$ref20"; age2 "$DRH/fac/work/old20" "$ref20"   # 没有标记、20 天、干净：删
mkout2 badm; mkwork badm; echo 乱写 > "$DRH/fac/out/badm/fac-ctl"; age2 "$DRH/fac/out/badm" "$ref20"; age2 "$DRH/fac/work/badm" "$ref20"   # 标记读不出：留
gsha3="$(git -C _tmp/wt-cut commit-tree "$csha^{tree}" -p "$csha" -m 游离提交 2>/dev/null)"   # 游离提交：主控机对象库里有，没有任何引用包含
git -C _tmp/wt-cut push -q "$BG" "$gsha3:refs/heads/ghost2" 2>/dev/null; touch_rel -400000 "$BG/refs/heads/ghost2"
git --git-dir="$BG" update-ref refs/heads/br3 "$csha"; touch_rel -400000 "$BG/refs/heads/br3"   # 正向对照：提交被主控机的分支包含，删
git --git-dir="$BG" update-ref refs/heads/br4 "$csha"; git --git-dir="$BG" worktree add -q "$T/extwt" br4 2>/dev/null; touch_rel -400000 "$BG/refs/heads/br4"   # 裸仓库挂在别处的工作树正检出它：留（负向核对：不问 worktree list，br4 被删，红）
rm -rf _tmp/factory/swp2; mkdir -p _tmp/factory/swp2/out-zcode
env $senv FAC_JOB=swp2 "$SWO" SSH_LOG_TIMEOUT="$T/swtmo" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/sw2push" 2>&1; sw2=$?
sw2txt="$(cat _tmp/factory/swp2/out-zcode/remote-sweep.txt 2>/dev/null)"
has "$sw2txt" '留 evi：工作目录里有 _tmp/evidence（证据没取回）' && [ -f "$DRH/fac/work/evi/_tmp/evidence/important.txt" ] && has "$sw2txt" '留 ign：工作目录里有被忽略的文件没取回：secret.log' && [ -f "$DRH/fac/work/ign/secret.log" ] && has "$sw2txt" '删 dep' && [ ! -e "$DRH/fac/out/dep" ] && [ ! -e "$DRH/fac/work/dep" ]; wh=$?
[ -n "$gsha3" ] && ! has "$sw2txt" '删分支 ghost2' && git --git-dir="$BG" rev-parse -q --verify refs/heads/ghost2 >/dev/null 2>&1 && has "$sw2txt" "删分支 br3（提交 $csha" && has "$sw2txt" '留分支 br4：裸仓库挂着的工作树正检出它' && git --git-dir="$BG" rev-parse -q --verify refs/heads/br4 >/dev/null 2>&1; wi=$?
has "$sw2txt" "留 oth：是别的主控机（${OTHER}）派的" && [ -d "$DRH/fac/out/oth" ] && has "$sw2txt" '留 old4：没有标记的老目录，14 天内动过' && [ -d "$DRH/fac/out/old4" ] && has "$sw2txt" '删 old20' && [ ! -e "$DRH/fac/out/old20" ] && ! has "$sw2txt" '删 badm' && has "$sw2txt" '留 misc：没有标记，也没有派工留下的文件' && [ -f "$DRH/fac/out/misc/o/stdout.txt" ]; wj=$?
[ "$sw2" = 0 ] && [ "$(head -1 "$DRH/fac/out/swp2/fac-ctl" 2>/dev/null)" = "FAC_CTL=$MYCTL" ] && grep -q '^FAC_AT=[0-9]' "$DRH/fac/out/swp2/fac-ctl"; wk=$?   # push 把自己这台主控机的标记写进了这件活的结果目录
[ "${wh}${wi}${wj}${wk}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--20c 扫残留 被忽略=$wh 游离提交=$wi 主控标记=$wj 写标记=$wk push=$sw2--"; cut -c1-260 "$T/sw2push" | tail -12; ls "$DRH/fac/out" "$DRH/fac/work"; }
ok "顺手扫：被忽略的文件也算没取回的（_tmp/evidence、非依赖缓存的留并报出来，只有 node_modules、__pycache__ 这类才删）；只删自己这台主控机派的（fac-ctl 标记，push 写），别的主控机派的不碰，没有标记的老目录不满 14 天不动、没有派工留下的文件的不动；候选分支的提交要被主控机的有效引用包含，游离提交不删，裸仓库挂着的工作树正检出的也不删。$sw2txt" $r
# 派工时说给人听的那份：删了的逐条说，留下的多于 3 个收成一行（一台机器常年躺着几十个老目录，每派一件都列一遍，要紧的话就被刷没了）
{ for i in 1 2 3 4; do echo "远程 fh 残留：留 o${i}：没有标记的老目录，14 天内动过"; done; echo "远程 fh 残留：删 old1"; echo "远程 fh 残留：留 use：工人进程 17 还在"; } > "$T/swsay"
( eval "$(sed -n '/^sweep_say() {/,/^  END/p' "$H/scripts/fac")"; sweep_say "$T/swsay"; echo ==; sed -n 1,2p "$T/swsay" > "$T/swsay2"; sweep_say "$T/swsay2" ) > "$T/swsayo" 2>&1
[ "$(cat "$T/swsayo")" = "远程 fh 残留：删 old1
远程 fh 残留：留着 5 个没删（没有标记的老目录 4、工人进程还在 1），明细在 driver-push.log
==
远程 fh 残留：留 o1：没有标记的老目录，14 天内动过
远程 fh 残留：留 o2：没有标记的老目录，14 天内动过" ]; r=$?; [ $r = 0 ] || cat "$T/swsayo"
ok "派工时说远程残留：删了的逐条说，留着的多于 3 个收成一行、写各种原因几个" $r
[ "$sw2" = 0 ] && grep -qE '(^|[/ ])timeout 60 ssh ' "$T/swtmo" && ! grep -qE '(^|[/ ])timeout 300 ' "$T/swtmo"; wm=$?
env $senv FAC_JOB=swp2 "$SWO" SSH_HANG_SWEEP=1 FAC_SSH_TIMEOUT=2 PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/sw3push" 2>&1; sw3=$?
[ "$sw3" = 0 ] && has "$(cat "$T/sw3push")" '顺手扫 fh 没扫成（2 秒内没返回（超时）），不影响派工' && [ -f "$DRH/fac/out/swp2/pushed" ]; wn=$?
[ "${wm}${wn}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--20c 扫描上限 60秒=${wm} 装死=${wn}（rc=${sw3}）--"; cat "$T/swtmo" | cut -c1-80; tail -5 "$T/sw3push" | cut -c1-240; }
ok "顺手扫的远程命令最长 60 秒（FAC_SSH_TIMEOUT 缺省 300 也是 60），装死到点算没扫成，不影响派工" $r
rm -rf "$DRH/fac/out" "$DRH/fac/work" _tmp/factory/swp2 "$X20"; rm -f "$CF/ctl-id"; git --git-dir="$BG" worktree remove --force "$T/extwt" 2>/dev/null; for b in ghost2 br3 br4; do git --git-dir="$BG" update-ref -d "refs/heads/$b" 2>/dev/null; done; true

# 19i. 拉回失败留下的保留占用，远端恢复后重派同名活：run 开头先自动再拉回一次（整段有总上限、带 WIP），核对过后删远程目录、释放占用，接着把活派完
#      （负向核对：fac run 见保留占用直接退 73、不自动拉回，这条红）
heldlease() { python3 - "$H" "${1:-}" <<'PYHL'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
mode=sys.argv[2]
if mode=="make":   # 照 19b 留下的样子造一条保留占用（属主早不在了，只有 held 撑着）
    with placing.lease_lock(): placing.write_lease({"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time(),"remote_pid":"","job":"drec","engine":"zcode","role":"审查","project":"schedproj","place":"fh","place_type":"host","conn":"fh","group":"","held":"拉回或清理失败，待恢复"})
    sys.exit(0)
rows=placing.own_held(placing.active_leases(placing.read_leases()),"schedproj","drec","zcode")
if mode=="release":
    for r in rows: placing.release_lease(r["file"])
    sys.exit(0)
sys.exit(0 if rows else 1)   # 不带参数：这件活还有没有保留着的占用
PYHL
}
remake_drec() { rm -rf "$DRH/fac/work/drec"; git clone -q "$DRH/fac/schedproj.git" "$DRH/fac/work/drec" -b cutw   # 远程工作目录里造一个本机没有的提交，推上裸仓库
  ( cd "$DRH/fac/work/drec" && echo "$1" > remote-only.txt && git add remote-only.txt && git -c user.name=t -c user.email=t@t commit -qm "$1" && git push -q origin HEAD:refs/heads/cutw ); git -C "$DRH/fac/work/drec" rev-parse HEAD; }
mkdir -p "$DRH/fac/out/drec/o" _tmp/factory/drec; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/drec/brief.md
rsha="$(remake_drec remote-only)"; heldlease make >/dev/null
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_QUEUE_MAX=2 FAC_QUEUE_POLL=0.2 "$H/scripts/compat/timeout" 90 bash "$F" run zcode drec _tmp/wt-cut 60 审查 > "$T/reauto" 2>&1; a=$?
[ "$a" = 0 ] && has "$(cat "$T/reauto")" '先自动再拉回一次' && has "$(cat "$T/reauto")" '自动再拉回成功' && has "$(cat _tmp/factory/drec/out-zcode/driver-recover.log 2>/dev/null)" '恢复完成' && git -C _tmp/wt-cut merge-base --is-ancestor "$rsha" HEAD 2>/dev/null && ! heldlease && [ ! -d "$DRH/fac/work/drec" ] && [ "$(grep -c '^场所：' _tmp/factory/drec/out-zcode/placement.txt)" = 1 ]; rc19i=$?
[ "$rc19i" = 0 ] || { echo "--19i fac=$a--"; cat "$T/reauto"; cat _tmp/factory/drec/out-zcode/driver-recover.log 2>&1; ls "$CF/leases" 2>&1; }
ok "拉回失败留下的保留占用，远端恢复后重派同名活：先自动再拉回，核对过后删远程目录、释放占用，接着派完" $rc19i
# 19j. 没钉场所时重派保护拦下 push（远程分支头不在本机分支里、内容也和本机不同，比过内容才拦的）：不冷却、不换处，照驱动的退出码非零退出，远程提交不被盖掉，
#      已取回、留在本机 refs/fac/活名。被拦的这一轮没启动过工人，它自己的占用释放（以前标保留又不过期，名额一直占着）；丢弃命令留在 out 目录
#      （负向核对：退回“push 失败就冷却、重选”，场所换了、有冷却记录，这条红；退回“被拦的占用标保留”，这条也红）
lhead="$(git -C _tmp/wt-cut rev-parse HEAD)"; git -C _tmp/wt-cut commit -q --allow-empty -m 本机分叉-19j   # 本机和远程各走一步，远程头拉不回
rsha2="$(remake_drec remote-only-2)"
printf 'fh host fh\nf2 host f2\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases/cooldowns"; busy_local
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_QUEUE_MAX=3 FAC_QUEUE_POLL=0.2 "$H/scripts/compat/timeout" 60 bash "$F" run zcode drec _tmp/wt-cut 60 审查 > "$T/reprot" 2>&1; b=$?
free_local
[ "$b" != 0 ] && [ "$b" != 75 ] && has "$(cat "$T/reprot")" '重派保护' && has "$(cat "$T/reprot")" '占用已释放；不冷却、不换处' && ! has "$(cat "$T/reprot")" '重选' && [ "$(grep -c '^场所：' _tmp/factory/drec/out-zcode/placement.txt)" = 1 ] && ! heldlease && ! find "$CF/leases/cooldowns" -type f 2>/dev/null | grep -q . && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rsha2" ] && [ "$(git -C _tmp/wt-cut rev-parse refs/fac/drec 2>/dev/null)" = "$rsha2" ] && [ -s _tmp/factory/drec/out-zcode/discard.env ]; rc19j=$?
[ "$rc19j" = 0 ] || { echo "--19j fac=$b--"; cat "$T/reprot"; cat _tmp/factory/drec/out-zcode/placement.txt 2>&1; ls "$CF/leases" "$CF/leases/cooldowns" 2>&1; }
ok "没钉场所时重派保护拦下 push（内容真不同）：不冷却、不换处，照实非零退出，远程提交不被盖掉、留在本机 refs/fac；这轮没启动过工人，占用释放" $rc19j
heldlease release; git -C _tmp/wt-cut update-ref HEAD "$lhead"; rm -rf "$DRH/fac/work/drec" "$DRH/fac/out/drec"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases/cooldowns"

# 19e. 停本机 fac run：它正连着的远程活也走同一套收尾（负向核对：只退出不 destroy/pull，这条红）
cat > "$EN/zcode" <<'EZSTOPR'
#!/usr/bin/env bash
cd "$1" || exit 2
echo wip-stop > wip.txt
python3 -c "import os,time; os.setsid(); time.sleep(90)" >/dev/null 2>&1 &
sleep 90
EZSTOPR
chmod +x "$EN/zcode"
mkdir -p _tmp/factory/dstop; printf '# 任务
资源：cpu=0.5 mem=1。
' > _tmp/factory/dstop/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dstop _tmp/wt-cut 60 审查 > "$T/o" 2>&1 & stopfac=$!
running="$PWD/_tmp/factory/running/dstop-zcode"; tokstop=""; i=0
while [ $i -lt 400 ]; do
  [ -f "$running" ] && [ -f "$DRH/fac/work/dstop/wip.txt" ] && { tokstop="$(cut -f7 "$running")"; break; }
  kill -0 "$stopfac" 2>/dev/null || break
  sleep 0.1; i=$((i+1))
done
[ -n "$tokstop" ] && kill "$stopfac" 2>/dev/null
wait "$stopfac"; a=$?
wipstop="$(cat _tmp/factory/dstop/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$a" = 143 ] && [ -n "$wipstop" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$wipstop" HEAD 2>/dev/null && grep -q 'wip.txt' _tmp/factory/dstop/out-zcode/fac-wip-status.txt && [ -s _tmp/factory/dstop/out-zcode/handover.md ] && token_gone "$tokstop" && [ ! -d "$DRH/fac/work/dstop" ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19e=$?
[ "$rc19e" = 0 ] || { echo "--19e stop=$a tok=$tokstop wip=$wipstop--"; cat "$T/o"; ls -la _tmp/factory/dstop/out-zcode "$DRH/fac/work" 2>&1; }
ok "停本机 fac run：连着的远程进程没了，WIP 和 handover 回本机，占用释放" $rc19e
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 19f. 拉回的 rsync 挂住不返回（真机：挂了 2 小时没有超时）：到点算拉回失败，fac 在时限内非零退出，远程目录还在、占用标保留
#      （负向核对：rsync 不套上限，fac 卡到外层 90 秒兜底被掐，退出码 124、用时也超，这条红）
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dpull; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dpull/brief.md
t0=$(date +%s)
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_XFER_TIMEOUT=2 RSYNC_HANG=/dpull/o/ "$H/scripts/compat/timeout" 90 bash "$F" run zcode dpull _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
el=$(( $(date +%s) - t0 )); rep="$(cat "$T/o")"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ "$el" -lt 60 ] && has "$rep" '拉回或清理失败' && has "$rep" '超时' && has "$rep" '没释放' && has "$rep" '重连后一条命令拉回' && [ -d "$DRH/fac/work/dpull" ] && find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19f=$?
[ "$rc19f" = 0 ] || { echo "--19f fac=$a 用时=${el}s--"; cat "$T/o"; ls -la "$DRH/fac/work" "$CF/leases" 2>&1; }
ok "拉回的 rsync 挂住不返回：${el} 秒内按拉回失败非零退出，远程目录还在、占用没释放" $rc19f
rm -rf "$CF/leases"

# 19f2. 拉回中途连接断：断两次第三次拉成，这件活照常做完；一直断就按拉回失败，原始报错带出来
#      （负向核对：pullrs 改回一次 rsync -a，前半红；报错照旧扔掉，后半红）
rcut() { echo "$2" > "$T/cut"; mkdir -p "_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$1/brief.md"
  DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh RSYNC_CUT="/$1/o/=$T/cut" "$H/scripts/compat/timeout" 90 bash "$F" run zcode "$1" _tmp/wt-cut 60 调研 > "$T/o" 2>&1; }   # 用调研：审查会占这条分支的审查轮数，后面的用例就被复审闸拦了
rcut dcutz 2; a=$?; n1="$(cat "$T/cut")"; rm -rf "$CF/leases"
rcut dcutx 99; b=$?; rep="$(cat "$T/o")"
[ "$a" = 0 ] && [ "$n1" = 0 ] && [ "$b" = 73 ] && [ "$(cat "$T/cut")" -le 96 ] && has "$rep" 'connection unexpectedly closed' && [ -d "$DRH/fac/work/dcutx" ]; rc19f2=$?
[ "$rc19f2" = 0 ] || { echo "--19f2 a=$a n1=$n1 b=$b--"; tail -20 "$T/o"; }
ok "拉回中途连接断：重试拉成；一直断按拉回失败，带原始报错，远程目录还在" $rc19f2
rm -rf "$CF/leases"

# 19g. 复用主连接失效：-O check 照样报活，每条 ssh 都卡在死连接上（真机出过）：动作开头用带超时的真命令验活，不活就 -O exit 重建，照常做完
#      （负向核对：验活拿掉或改成 -O check，push 的第一条 ssh 就卡死，外层 60 秒兜底把它掐掉，退出 124，这条红）
: > "$SSH_ARGS_LOG"; touch "$DRH/muxdead"; t0=$(date +%s)
FAC_PLACE_CONNECT="$XF/fakebox/connect" FAC_PLACE_CONN=sess-1 FAC_HOST=fh FAC_JOB=dmx FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-cut" FAC_BRIEF="$SP/_tmp/factory/dcut2/brief.run.md" FAC_OUT="$SP/_tmp/factory/dmx" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PROJECT=schedproj FAC_ALIVE_TIMEOUT=1 DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" "$H/scripts/compat/timeout" 60 bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
el=$(( $(date +%s) - t0 )); rm -f "$DRH/muxdead"
[ "$a" = 0 ] && [ "$el" -lt 40 ] && grep -q -- '-O exit fakehost' "$SSH_ARGS_LOG"; rc19g=$?
[ "$rc19g" = 0 ] || { echo "--19g push=$a 用时=${el}s--"; cat "$T/o"; grep -c . "$SSH_ARGS_LOG"; grep -- '-O exit' "$SSH_ARGS_LOG" | head -2; }
ok "复用主连接失效：带超时的真命令验出不来就 -O exit 重建，push 照常做完（${el} 秒）" $rc19g

# 19k. 事故重演：拉回的 rsync 超时后退 73、远程目录和保留占用都在（19f 已核）。照打出来的恢复命令原样执行：提交和没进提交的改动都要回本机，核对过了目录才删、占用才释放
#      （负向核对：恢复命令不带 FAC_SAVE_WIP，或照抄执行的 pull 不核远程工作目录——没进提交的 left.txt 随目录一起没了，却打“恢复完成”，这条红）
cat > "$EN/zcode" <<'EZK'
#!/usr/bin/env bash
cd "$1" || exit 2
for i in 1 2 3; do echo "c$i" > "c$i.txt"; git add "c$i.txt"; git commit -qm "c$i"; done
echo uncommitted > left.txt
echo done > "$3/stdout.txt"
EZK
chmod +x "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/drk; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/drk/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_XFER_TIMEOUT=2 RSYNC_HANG=/drk/o/ "$H/scripts/compat/timeout" 90 bash "$F" run zcode drk _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
lfk="$(python3 - "$H" <<'PYLFK'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("fh","schedproj","drk","zcode")
print(r["file"] if r else "")
PYLFK
)"
c3="$(git -C "$DRH/fac/work/drk" rev-parse HEAD 2>/dev/null)"
rcmd="$(grep '^  env FAC_.*remote\.sh pull$' "$T/o" | tail -1)"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ -d "$DRH/fac/work/drk" ] && [ -n "$lfk" ] && [ -n "$c3" ] && [ -n "$rcmd" ] && has "$rcmd" 'FAC_RECOVER=1' && has "$rcmd" 'FAC_SAVE_WIP=1' && has "$rcmd" "FAC_LEASE_FILE=$lfk"; rc19k1=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" > "$T/rk" 2>&1; r=$?
wipk="$(cat _tmp/factory/drk/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$r" = 0 ] && has "$(cat "$T/rk")" '恢复完成' && [ -n "$wipk" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$c3" HEAD 2>/dev/null && git -C _tmp/wt-cut merge-base --is-ancestor "$wipk" HEAD 2>/dev/null && [ "$(git -C _tmp/wt-cut show "HEAD:left.txt" 2>/dev/null)" = uncommitted ] && [ ! -d "$DRH/fac/work/drk" ] && [ ! -e "$lfk" ]; rc19k2=$?
[ "$rc19k2" = 0 ] || { echo "--19k fac=$a recover=$r c3=$c3 wip=$wipk--"; cat "$T/o" | tail -8; cat "$T/rk"; ls "$CF/leases" 2>&1; }
ok "拉回超时留下的保留占用：打的恢复命令带 FAC_RECOVER=1、FAC_SAVE_WIP=1 和登记文件；远程目录还在" $rc19k1
ok "照恢复命令原样执行：3 个提交和没进提交的改动都回本机，核对过了才删远程目录、释放占用" $rc19k2

# 19l. runner 干完推不上裸仓库、留下 push.rc=128（不制造卡顿）：以前 pull 只看裸仓库的分支头，fac run 照样退 0、删远程工作目录、释放占用，提交直接丢。
#      现在“能不能丢”只问 settle：push.rc 不是 0 就判不能丢——非零退出、远程目录还在、占用标保留、打恢复命令；照恢复命令执行（带 WIP 的那一轮重推）提交才回本机
#      （负向核对：settle 不看 push.rc，fac run 退 0、远程目录没了、占用释放了，前半红；恢复命令不重推，后半红）
cat > "$EN/zcode" <<'EZL'
#!/usr/bin/env bash
cd "$1" || exit 2
for i in 1 2 3; do echo "u$i" > "u$i.txt"; git add "u$i.txt"; git commit -qm "u$i"; done
echo 128 > "$(dirname "$3")/push.rc"
echo done > "$3/stdout.txt"
EZL
chmod +x "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/drl; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/drl/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh "$H/scripts/compat/timeout" 90 bash "$F" run zcode drl _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
lfl="$(python3 - "$H" <<'PYLFL'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
rows=[x for x in placing.read_leases() if x.get("job")=="drl" and x.get("held")]
print(rows[0]["file"] if rows else "")
PYLFL
)"
u3="$(git -C "$DRH/fac/work/drl" rev-parse HEAD 2>/dev/null)"
rcmd="$(grep '^  env FAC_.*remote\.sh pull$' "$T/o" | tail -1)"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ -d "$DRH/fac/work/drl" ] && [ -n "$lfl" ] && [ -n "$u3" ] && [ -n "$rcmd" ] && has "$rcmd" 'FAC_SAVE_WIP=1' && has "$(cat "$T/o")" 'push.rc=128' && has "$(cat "$T/o")" '重连后一条命令拉回' && ! git -C _tmp/wt-cut merge-base --is-ancestor "$u3" HEAD 2>/dev/null; rc19l1=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" > "$T/rl" 2>&1; r=$?
[ "$r" = 0 ] && has "$(cat "$T/rl")" '恢复完成' && git -C _tmp/wt-cut merge-base --is-ancestor "$u3" HEAD 2>/dev/null && [ ! -d "$DRH/fac/work/drl" ] && [ ! -e "$lfl" ]; rc19l2=$?
[ "$rc19l1" = 0 ] && [ "$rc19l2" = 0 ] || { echo "--19l fac=$a recover=$r u3=$u3--"; cat "$T/o" | tail -8; cat "$T/rl"; ls "$CF/leases" 2>&1; }
ok "runner 留下 push.rc=128：fac run 非零退出，远程目录还在、占用标保留、打恢复命令，提交没丢" $rc19l1
ok "照恢复命令执行：这一轮重推，3 个提交回本机，核对过了才删远程目录、释放占用" $rc19l2
# 19o. 正常收尾（这一轮没有 FAC_SAVE_WIP）时远程工作目录里还留着没进提交的改动：settle 的第②样照样管——先收成 WIP 拉回本机，核过了才删远程目录
#      （负向核对：settle 只在带 FAC_SAVE_WIP 时才看没进提交的东西，forgotten.txt 随目录一起没了、fac run 还退 0，这条红）。
#      参考资料 _ref/ 里有中文、带空格的文件名，也认得出是参考资料，不算没收干净（负向核对：grep 改回不认引号，远程目录和占用都留着，红）
cat > "$EN/zcode" <<'EZO'
#!/usr/bin/env bash
cd "$1" || exit 2
echo normal > committed.txt; git add committed.txt; git commit -qm normal-commit
echo left-behind > forgotten.txt
mkdir -p _ref; echo 参考 > "_ref/部署 说明.md"
echo done > "$3/stdout.txt"
EZO
chmod +x "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dro; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dro/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh "$H/scripts/compat/timeout" 90 bash "$F" run zcode dro _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && [ "$(git -C _tmp/wt-cut show HEAD:forgotten.txt 2>/dev/null)" = left-behind ] && has "$(git -C _tmp/wt-cut log -1 --format=%s)" '替工人保存' && [ ! -d "$DRH/fac/work/dro" ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19o=$?
[ "$rc19o" = 0 ] || { echo "--19o fac=$a--"; tail -6 "$T/o"; }
ok "正常收尾时远程还有没进提交的改动：也先收成 WIP 拉回本机，核过了才删远程目录、释放占用" $rc19o
# 19o2. 工人把 _ref/ 里的文件改名成产品文件、没提交：这是产品改动，不当参考资料放过，照样收回本机（负向核对：not_ref 不看改名那两格，远程目录删了、moved.txt 没回来，红）
cat > "$EN/zcode" <<'EZO2'
#!/usr/bin/env bash
cd "$1" || exit 2
mkdir -p _ref; echo 原来是参考 > _ref/old.txt; git add -f _ref/old.txt; git commit -qm ref-in; git mv _ref/old.txt moved.txt
echo done > "$3/stdout.txt"
EZO2
chmod +x "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dro2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dro2/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh "$H/scripts/compat/timeout" 90 bash "$F" run zcode dro2 _tmp/wt-cut 60 调研 > "$T/o" 2>&1; a=$?
[ "$(git -C _tmp/wt-cut show HEAD:moved.txt 2>/dev/null)" = 原来是参考 ] || [ "$(git -C "$DRH/fac/work/dro2" show :moved.txt 2>/dev/null)" = 原来是参考 ]; rc19o2=$?
[ "$rc19o2" = 0 ] || { echo "--19o2 fac=$a--"; tail -6 "$T/o"; git -C _tmp/wt-cut log --oneline -4; }
ok "从参考资料改名出来的产品文件没提交：不当参考资料丢掉，收回本机或留在远程" $rc19o2
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"; rm -rf "$CF/leases"

# 19m. 超时变量不听话的写法：0（timeout 当成不限时）、-1 和 abc（timeout 退 125，以前还误报成“重派保护”）一律报错退出，写明哪个变量、合法范围；
#      坏值不传给 timeout（一次 ssh 都没发），fac run 也不带着它去派（负向核对：拿掉 remote.sh 的 tmo_var，FAC_XFER_TIMEOUT=0 照旧派出去、-1 和 abc 报重派保护，前三条红；
#      拿掉 fac run 开头的校验，最后一条红）
rm -f "$DRH/down"; nssh0="$(wc -l < "$SSH_LOG")"
out="$(env $penv FAC_XFER_TIMEOUT=0 FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push 2>&1)"; r=$?
[ "$r" = 2 ] && has "$out" 'FAC_XFER_TIMEOUT=0' && has "$out" '1 到 86400' && ! has "$out" '重派保护'; a=$?
out="$(env $penv FAC_XFER_TIMEOUT=-1 FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push 2>&1)"; r=$?
[ "$r" = 2 ] && has "$out" 'FAC_XFER_TIMEOUT=-1' && has "$out" '1 到 86400' && ! has "$out" '重派保护'; b=$?
out="$(env $penv FAC_XFER_TIMEOUT=abc FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push 2>&1)"; r=$?
[ "$r" = 2 ] && has "$out" 'FAC_XFER_TIMEOUT=abc' && has "$out" '1 到 86400' && ! has "$out" '重派保护'; c=$?
d=0; for v in FAC_SSH_TIMEOUT FAC_ALIVE_TIMEOUT FAC_CONNECT_TIMEOUT; do out="$(env $penv "$v=0" FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" capabilities 2>&1)"; [ "$?" = 2 ] && has "$out" "$v=0" && has "$out" '1 到 86400' || d=1; done
[ "$(wc -l < "$SSH_LOG")" = "$nssh0" ] || d=1
e=0; for bv in 0 -1 abc; do out="$(DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh FAC_PULL_TIMEOUT=$bv bash "$F" run zcode drk _tmp/wt-cut 60 审查 2>&1)"; [ "$?" = 2 ] && has "$out" "FAC_PULL_TIMEOUT=$bv" && has "$out" '1 到 86400' || e=1; done
[ "$(wc -l < "$SSH_LOG")" = "$nssh0" ] || e=1
[ "$a" = 0 ] || { echo "--19m 0: rc=$r $out--"; }
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ] && [ "$e" = 0 ] || { echo "--19m abc: rc=$r d=$d e=$e $out--"; }
ok "超时变量写 0：报错退出，写明哪个变量、合法范围（四个驱动变量都查），不当不限时、不传给 timeout" $(( a + d ))
ok "超时变量写 -1：报错退出，不传给 timeout（退 125），不误报重派保护" $b
ok "超时变量写 abc：报错退出，不传给 timeout，不误报重派保护；fac run 的 FAC_PULL_TIMEOUT 三种坏值同样当场报错、不去派" $(( c + e ))

# 19n. fac health 列出保留着的占用：哪件活、哪处、多久了、恢复命令（和 fac run 打的是同一个出处）；释放后不再列，退出码不变
#      （负向核对：health 不列保留占用，前两条红）
bash "$F" health > "$T/h0" 2>&1; h0=$?
python3 - "$H" <<'PYHL2'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
base={"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time()-2400,"remote_pid":"","engine":"zcode","role":"审查","project":"schedproj","place":"fh","place_type":"host","conn":"fh","group":"","held":"拉回或清理失败，待恢复","held_ts":int(time.time())-1800}
with placing.lease_lock():
    placing.write_lease(dict(base,job="dhl",wt="/nowhere/wt-dhl",tmo="60"))
    placing.write_lease(dict(base,job="dhl2"))
PYHL2
bash "$F" health > "$T/h1" 2>&1; h1=$?; hh="$(cat "$T/h1")"
bash "$F" health --full > "$T/h1f" 2>&1; h1f=$?; hf="$(cat "$T/h1f")"
[ "$h1" = "$h0" ] && [ "$h1f" = "$h0" ] && has "$hh" '【要处理】保留的占用：dhl（zcode，审查）在 fh，保留了 30 分钟：拉回或清理失败，待恢复' && ! has "$hh" 'FAC_WORKTREE=' && has "$hf" 'FAC_WORKTREE=/nowhere/wt-dhl FAC_BRIEF=' && has "$hf" 'FAC_TMO=60 FAC_BASE=' && has "$hf" 'FAC_RECOVER=1 FAC_SAVE_WIP=1 FAC_LEASE_FILE=' && has "$hf" 'remote.sh pull' && has "$hf" 'release --path'; a=$?
[ "$h1" = "$h0" ] && has "$hh" '保留的占用：dhl2（zcode，审查）在 fh，保留了 30 分钟' && has "$hf" '没有现成的拉回命令' && [ "$(printf '%s\n' "$hh" | grep -c '保留的占用：')" = 2 ]; b=$?
python3 - "$H" <<'PYHL3'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
for x in placing.read_leases():
    if x.get("job") in ("dhl","dhl2"): placing.release_lease(x["file"])
PYHL3
bash "$F" health > "$T/h2" 2>&1; h2=$?; bash "$F" health --full > "$T/h2f" 2>&1; ! has "$(cat "$T/h2")" '保留的占用' && ! has "$(cat "$T/h2f")" '保留的占用' && [ "$h2" = "$h0" ]; c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] || { echo "--19n health rc=${h0}/${h1}--"; grep -A3 '保留的占用' "$T/h1"; }
ok "fac health 默认一行列保留占用（哪件活、哪处、多久了、为什么），--full 给恢复命令（带 WIP、带登记文件），退出码不变" $a
ok "登记里没记工作树的保留占用：说清没有现成命令，给出释放办法；释放后不再列" $(( b + c ))

# 19n2. 照 fac health 打的恢复命令原样用 bash -c 跑（角色、活名、路径带中文，路径还带空格）：命令前面加 env，照抄真能跑起来
#      （负向核对：恢复命令不带 env，中文/空格让 %q 整段引起来，shell 当成命令名报 command not found，跑不通、收不干净）
rm -f "$CF/ext/remote.sh"
WTCN="$SP/_tmp/wt-中文 空间"; JOBCN="恢复-中文活"
git -C "$SP" worktree add -q -b factory/hfcn "$WTCN" || { rm -rf "$WTCN"; git -C "$SP" worktree prune 2>/dev/null; git -C "$SP" branch -qD factory/hfcn 2>/dev/null; git -C "$SP" worktree add -q -b factory/hfcn "$WTCN"; }
git -C "$WTCN" push -q "$DRH/fac/schedproj.git" "HEAD:refs/heads/factory/hfcn"
rm -rf "$DRH/fac/work/$JOBCN" "$DRH/fac/out/$JOBCN"
git clone -q "$DRH/fac/schedproj.git" "$DRH/fac/work/$JOBCN" -b factory/hfcn
mkdir -p "$DRH/fac/out/$JOBCN/o"
( cd "$DRH/fac/work/$JOBCN" && echo cn > cn.txt && git add cn.txt && git -c user.name=t -c user.email=t@t commit -qm cn && git push -q origin HEAD:refs/heads/factory/hfcn && echo left-cn > left-cn.txt )
cnsha="$(git -C "$DRH/fac/work/$JOBCN" rev-parse HEAD)"
lcn="$(python3 - "$H" "$SP" "$WTCN" "$JOBCN" <<'PYCN'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
root,wt,job=sys.argv[2],sys.argv[3],sys.argv[4]
with placing.lease_lock():
    p=placing.write_lease({"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time()-600,"remote_pid":"","job":job,"engine":"zcode","role":"审查","project":"schedproj","root":root,"wt":wt,"tmo":"60","place":"fh","place_type":"host","conn":"fh","group":"","held":"拉回或清理失败，待恢复","held_ts":int(time.time())-300})
print(p)
PYCN
)"
rcmd="$(bash "$F" health --full 2>/dev/null | grep '^  env FAC_.*remote\.sh pull$' | tail -1)"
( cd "$SP" && DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" ) > "$T/rcn.out" 2>&1; crc=$?
[ -n "$rcmd" ] && has "$rcmd" 'env FAC_PLACE_CONN=' && [ "$crc" = 0 ] && has "$(cat "$T/rcn.out")" '恢复完成' && git -C "$WTCN" merge-base --is-ancestor "$cnsha" HEAD 2>/dev/null && [ "$(git -C "$WTCN" show HEAD:left-cn.txt 2>/dev/null)" = left-cn ] && [ ! -d "$DRH/fac/work/$JOBCN" ] && [ ! -e "$lcn" ]; a=$?
[ "$a" = 0 ] || { echo "--19n2 rc=$crc lcn=$lcn rcmd=$rcmd--"; tail -12 "$T/rcn.out"; cat "$T/rcn.out" | head -5; }
git -C "$SP" worktree remove --force "$WTCN" 2>/dev/null; git -C "$SP" branch -qD factory/hfcn 2>/dev/null; git --git-dir="$DRH/fac/schedproj.git" update-ref -d refs/heads/factory/hfcn 2>/dev/null; rm -rf "$DRH/fac/work/$JOBCN" "$DRH/fac/out/$JOBCN" "$SP/_tmp/factory/$JOBCN"
ok "照 fac health 打的恢复命令原样 bash -c 跑（角色、活名、路径带中文、路径带空格）：env 让赋值生效，提交和没提交的改动都收回、占用释放" $a

# 18b. “需要”只认行首：正文转述不硬过滤；行首才硬（负向核对：改回全文 re.search，前半红）
python3 - "$H" <<'PYUNIT'
import sys,tempfile,os
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
fd,name=tempfile.mkstemp(); os.close(fd)
open(name,"w").write("前文提到需要：node 只是转述。\n资源：cpu=1 mem=1。\n")
assert placing.brief_needs(name)[2]==[]
open(name,"w").write("资源：cpu=1 mem=1。\n需要：node docker\n")
assert placing.brief_needs(name)[2]==["node","docker"]
os.unlink(name)
PYUNIT
ok "需要行只认行首，正文转述不误当工具要求" $?

# 16d. 只带 connect 的插件场所由仓库的 remote.sh 驱动：connect 打的 ssh 选项，remote.sh 的 ssh、rsync（RSYNC_RSH）、git（GIT_SSH_COMMAND）都用上了
#      （假 ssh、假 rsync 记参数；负向核对：remote.sh 不理 connect，哪一处都看不到那串选项，红）
printf 'rh host fh\nfb fakebox sess-1\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; printf 'fake-as-machine=yes\n' > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
git worktree add -q _tmp/wt-pl -b plw 2>/dev/null || git worktree add -q _tmp/wt-pl
mkdir -p _tmp/factory/pd; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/pd/brief.md
: > "$SSH_ARGS_LOG"; : > "$T/rsyncrsh"; export RSYNC_RSH_LOG="$T/rsyncrsh"
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fb bash "$F" run zcode pd _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
OPT="-o ControlPath=$T/fake-sess-1 -o ControlMaster=no"
[ "$a" = 0 ] && grep -q 报告 _tmp/factory/pd/out-zcode/stdout.txt && [ "$(cat _tmp/factory/pd/out-zcode/rc 2>/dev/null)" = 0 ]; s1=$?
[ $((c1-c0)) = 2 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fakebox:fb"' && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; s2=$?
[ -s "$SSH_ARGS_LOG" ] && ! grep -vF -- "$OPT" "$SSH_ARGS_LOG" | grep -q . && ! grep -v ' fakehost ' "$SSH_ARGS_LOG" | grep -q . && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'git-receive-pack' && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'git-upload-pack' && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'base64'; s3=$?   # 每次调 ssh 都带这串选项、都连它给的主机名；git 推和取、驱动的 rsh 都在其中（git 自己还会加 -o SendEnv）
[ -s "$T/rsyncrsh" ] && ! grep -vF -- "$OPT" "$T/rsyncrsh" | grep -q . && ! grep -- ' -n ' "$T/rsyncrsh"; s4=$?
b=$([ "${s1}${s2}${s3}${s4}" = 0000 ]; echo $?)
[ "$a" = 0 ] && [ "$b" = 0 ]; rc16d=$?; [ $rc16d = 0 ] || { echo "--16d fac=$a 跑完=$s1 记账=$s2 ssh=$s3 rsync=$s4"; head -12 "$T/o"; tail -1 _tmp/factory/cost.jsonl | cut -c1-160; ls "$CF/leases"; echo "ssh 参数共 $(wc -l < "$SSH_ARGS_LOG" | tr -d ' ') 行，不带 connect 选项的："; grep -vnF -- "$OPT" "$SSH_ARGS_LOG" | cut -c1-200; echo "rsync："; head -3 "$T/rsyncrsh"; }
ok "只带 connect 的插件场所走仓库的 remote.sh：ssh、rsync、git 都用 connect 打的 ssh 选项；主体写 rc/cost（host 记 <类型>:<名>）并释放租约" $rc16d

# 16d2. 插件通道拉提交：打成一个包、限速取（几件活共用一条连接，直接取大包会冲断，同一台上别的活跟着掉线），包里只有本机没有的那截，取完两头都不留；
#       打不了包的退回直接取；怎么都取不回来的，说“还没取回本机”，不说“留在本机、没丢”（负向核对：pull_back 改回只有 git fetch，前半红；去掉 pbnone，后半红）
cp "$EN/zcode" "$T/zcode-16d2"; cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
cd "$1" || exit 2; echo "$3" > "big-$(basename "$(dirname "$3")").txt"; git add -A; git commit -qm 大截图
case "$3" in *bnd1*) b="$(git symbolic-ref --short HEAD)"; git checkout -q -b side; echo s > side.txt; git add side.txt; git commit -qm 旁支的活; git checkout -q "$b"; echo 暂存 > st.txt; git stash push -qu -m x; printf '.env\n' >> "$(git rev-parse --git-path info/exclude)"; echo k > .env;; esac
echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
E
chmod +x "$EN/zcode"; git worktree add -q _tmp/wt-bnd -b bndw 2>/dev/null
bnd() { mkdir -p "_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$1/brief.md"; : > "$T/rsargs"
  RSYNC_ARGS_LOG="$T/rsargs" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$2:$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fb bash "$F" run zcode "$1" _tmp/wt-bnd 60 调研 > "$T/o" 2>&1; }
bnd bnd1 "$PB"; a=$?; [ "$(git -C _tmp/wt-bnd log -1 --format=%s)" = 大截图 ] && grep -q -- '--bwlimit=1500.*bnd1/pull.bundle' "$T/rsargs"; b=$?; [ ! -e _tmp/factory/bnd1/out-zcode/pull.bundle ] && [ ! -e "$DRH/fac/out/bnd1" ]; c=$?
[ "$(git log -1 --format=%s refs/fac/bnd1-extra/side 2>/dev/null)" = 旁支的活 ] && git rev-parse -q --verify refs/fac/bnd1-extra/stash-2 >/dev/null && git show 'refs/fac/bnd1-extra/stash-2^3:st.txt' 2>/dev/null | grep -q 暂存 && grep -q 'side' _tmp/factory/bnd1/out-zcode/extra.txt && grep -q '没带回来：.env' _tmp/factory/bnd1/out-zcode/extra.txt && [ -z "$(git --git-dir="$DRH/fac/schedproj.git" for-each-ref refs/fac-extra)" ]; x=$?
ok "工人在远程另开的分支和 stash 删目录以前取回本机（refs/fac/<活名>-extra/），被 .gitignore 挡住的文件点名说一声" $x; [ $x = 0 ] || { echo "--16d2x--"; tail -15 "$T/o"; cat _tmp/factory/bnd1/out-zcode/extra.txt; git for-each-ref refs/fac; }
mkdir -p "$T/nofetch"; printf '#!/usr/bin/env bash\nfor x in "$@"; do case "$x" in fetch) exit 128;; esac; done\nexec %s "$@"\n' "$(command -v git)" > "$T/nofetch/git"; chmod +x "$T/nofetch/git"
h0="$(git -C _tmp/wt-bnd rev-parse HEAD)"; bnd bnd2 "$T/nofetch"; d=$?; has "$(cat "$T/o")" '还没取回本机' && ! has "$(cat "$T/o")" '没丢' && [ -d "$DRH/fac/work/bnd2" ] && [ "$(git -C _tmp/wt-bnd rev-parse HEAD)" = "$h0" ]; e=$?
[ "$a$b$c$e" = 0000 ] && [ "$d" != 0 ]; r=$?; [ $r = 0 ] || { echo "--16d2 跑=$a 打包限速=$b 不留包=$c 取不回=$d$e--"; tail -15 "$T/o"; cat "$T/rsargs"; }
ok "插件通道拉提交：打包、限速取回，两头不留包；取不回来照实说，远程那份留着" $r
cp "$T/zcode-16d2" "$EN/zcode"; chmod +x "$EN/zcode"; rm -rf "$CF/leases" "$DRH/fac/work/bnd2" "$DRH/fac/out/bnd2"; git worktree remove --force _tmp/wt-bnd 2>/dev/null; git branch -qD bndw 2>/dev/null

# 16e. 插件自带 driver：fac run 直接调它的七个动作，不走 remote.sh（一次 ssh、rsync 都不发）；主体照样写 rc/cost
#      （负向核对：有 driver 还走 remote.sh，ssh 参数日志会多出几行，红）
printf 'rh host fh\nfb fakesess sess-1\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/pe; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/pe/brief.md
: > "$SSH_ARGS_LOG"; : > "$T/rsyncrsh"; : > "$T/drvlog"; export FAKE_DRV_LOG="$T/drvlog"
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fb bash "$F" run devin pe _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
[ "$a" = 0 ] && grep -q fakesess _tmp/factory/pe/out-devin/stdout.txt && [ "$(cat _tmp/factory/pe/out-devin/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 2 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fakesess:fb"' && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q . && [ "$(grep -v '^probe ' "$T/drvlog" | sed 's/ conn=.*//' | tr '\n' ' ')" = 'push prepare start poll poll capabilities pull destroy ' ] && ! grep -q . "$SSH_ARGS_LOG" && ! grep -q . "$T/rsyncrsh"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; rc16e=$?; [ $rc16e = 0 ] || { echo "--16e fac=$a"; head -20 "$T/o"; cat "$T/drvlog"; }
ok "插件自带 driver：fac run 直接调它的七个动作，不走 remote.sh；主体写 rc/cost（host 记 <类型>:<名>）并释放租约" $rc16e
rm -rf "$CF/ext/places/fakesess"; printf 'rh host fh\n' > "$CF/places"

# 16e2. 心跳的进展数：往证据目录写、接着改已经改过的文件，都算在动（_tmp 被忽略、改动文件数不变）；什么都没写的不变
#       （负向核对：beat 不算证据目录，第二个数不变，红；不算 git diff，第三个数不变，红）
mkdir -p "$T/hb/wt/_tmp/evidence" "$T/hb/out/o"
(cd "$T/hb/wt" && git init -q && echo _tmp > .gitignore && echo a > f && git add -A && git -c user.name=t -c user.email=t@t commit -qm a && echo b >> f
  out="$T/hb/out"; eval "$(sed -n '/^beat() {/,/^}/p' "$H/scripts/drivers/remote-runner.sh")"
  beat; beat; echo 证据 > _tmp/evidence/e; beat; echo c >> f; beat)
read -r h1 h2 h3 h4 _ <<<"$(awk '{printf "%s ", $2 ":" $3}' "$T/hb/out/heartbeat")"
[ -n "$h4" ] && [ "$h1" = "$h2" ] && [ "$h2" != "$h3" ] && [ "$h3" != "$h4" ]; ok "心跳：往证据目录写、接着改同一个文件都算有进展，没动的不算（${h1} ${h2} ${h3} ${h4}）" $?

# 16f. 心跳卡住判据：三项进展都不变到阈值就写 stall.log 和台账；任一项变了不报
#     （负向核对：不解析 hb 第一条红；不看进展只要有 hb 就报，第二条红）
mkdir -p "$XF/fakestall"
printf 'order.worker=0\norder.light=0\npolicy=stall-ok\nrepo=stall-ok\naccount_cap=no\n' > "$XF/fakestall/meta"
cat > "$XF/fakestall/driver" <<'ESTALL'
#!/usr/bin/env bash
case "${1:-}" in
probe) echo "FACPROBE1 type=fakestall os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes";;
capabilities) echo destroy-split;;
poll) n=$(cat "${FAC_OUT:?}/fake-n" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$FAC_OUT/fake-n"
  case "$n" in
  1) echo "hb 100 1 10 abc"; echo running;;
  2) echo "hb 160 ${HBCHG:-1} 10 abc"; echo running;;
  *) echo "done rc=0";;
  esac;;
pull) echo fakestall-report > "${FAC_OUT:?}/stdout.txt";;
destroy) exit 0;;
esac
exit 0
ESTALL
chmod +x "$XF/fakestall/driver"
printf 'fs fakestall sess\n' > "$CF/places"; printf 'devin * 自动\n' > "$CF/migrate"; printf 'stall-ok=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
for j in st1 st2; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > "_tmp/factory/$j/brief.md"; done
PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_STALL_MIN=0 FAC_HOST=fs bash "$F" run devin st1 _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q '卡住：st1@fs' "$T/o" && grep -q '卡住：st1@fs' _tmp/factory/st1/out-devin/stall.log && grep '"job":"st1"' _tmp/factory/tally.jsonl | grep -q stall_min; rcst1=$?
HBCHG=2 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_STALL_MIN=0 FAC_HOST=fs bash "$F" run devin st2 _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && ! grep -q '卡住：st2' "$T/o" && [ ! -e _tmp/factory/st2/out-devin/stall.log ] && [ -z "$(grep '"job":"st2"' _tmp/factory/tally.jsonl 2>/dev/null | grep stall_min)" ]; rcst2=$?
[ "$rcst1" = 0 ] || { echo '--stall positive--'; cat "$T/o"; ls _tmp/factory/st1/out-devin; }
ok "心跳在追加但改动数、输出大小、HEAD 都不变到阈值：报卡住并记 stall.log、台账" $rcst1
ok "心跳三项里有进展：不报卡住" $rcst2

# 16g. poll 报 done rc=75 且带“没派出去”：没钉场所就冷却并换处重派一次；钉了 FAC_HOST 就不重选
#     （负向核对：不冷却重派第一条红；钉了 FAC_HOST 也重选第二条红；排队超时那条已有冷却断言）
mkdir -p "$XF/fake75"
printf 'order.worker=0\norder.light=0\npolicy=nd-ok\nrepo=nd-ok\naccount_cap=no\n' > "$XF/fake75/meta"
cat > "$XF/fake75/driver" <<'END75'
#!/usr/bin/env bash
case "${1:-}" in
probe) echo "FACPROBE1 type=fake75 os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes";;
capabilities) echo destroy-split;;
poll) n=$(cat "${NDSTATE:?}" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$NDSTATE"
  if [ "$n" = 1 ]; then echo '没派出去：会话一字未回'; echo 'done rc=75'; else echo 'done rc=0'; fi;;
pull) echo fake75-report > "${FAC_OUT:?}/stdout.txt";;
destroy) exit 0;;
esac
exit 0
END75
chmod +x "$XF/fake75/driver"
printf 'fa fake75 one\nfb fake75 two\n' > "$CF/places"; printf 'devin * 自动\n' > "$CF/migrate"; printf 'nd-ok=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/nd1 _tmp/factory/nd2; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/nd1/brief.md; cp _tmp/factory/nd1/brief.md _tmp/factory/nd2/
# 本机先占满：这件是轻活，本机空着时名次最前，会落到本机去跑真工人的启动脚本（机器上没装 devin 就退出 127，装了就真跑起来了）
busy_local
echo 0 > "$T/ndstate"
NDSTATE="$T/ndstate" PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run devin nd1 _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q 'poll 没派出去（rc=75）' "$T/o" && grep -q '换处重派一次' "$T/o" && grep -qx '场所：fb（fake75）' _tmp/factory/nd1/out-devin/placement.txt && [ -f "$CF/leases/cooldowns/fa__schedproj" ] && grep -q fake75-report _tmp/factory/nd1/out-devin/stdout.txt; rcnd1=$?
rm -rf "$CF/leases/cooldowns"; echo 0 > "$T/ndstate"
NDSTATE="$T/ndstate" PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fa bash "$F" run devin nd2 _tmp/wt-pl 60 审查 > "$T/o2" 2>&1; a=$?
free_local
[ "$a" = 75 ] && grep -q 'FAC_HOST 限定了 fa' "$T/o2" && grep -q '不冷却、不重选' "$T/o2" && [ ! -e "$CF/leases/cooldowns/fa__schedproj" ] && [ "$(cat "$T/ndstate")" = 1 ]; rcnd2=$?
[ "$rcnd2" = 0 ] || { echo '--nd pin--'; cat "$T/o2"; cat _tmp/factory/nd2/out-devin/placement.txt 2>&1; }
[ "$rcnd1" = 0 ] || { echo '--nd unpin--'; cat "$T/o"; cat _tmp/factory/nd1/out-devin/placement.txt 2>&1; ls "$CF/leases/cooldowns" 2>&1; }
ok "poll 报没派出去且没钉场所：冷却这处、换处重派一次并成功" $rcnd1
ok "poll 报没派出去但钉了 FAC_HOST：不冷却不重选，退出 75 报清楚" $rcnd2
rm -rf "$XF/fakestall" "$XF/fake75"; printf 'rh host fh\n' > "$CF/places"

# 18. 真机第三轮场景：远程有 zcode 没 node、项目有 package.json；本机被登记占满，审查活照样上没 node 的远程，plan 写出容量/在用/预留各项。
#     （负向核对：猜的工具升回硬过滤，前半红；明细不写，grep 容量/登记预留 红）
echo '{"name":"x"}' > package.json
printf 'rhost host fh\n' > "$CF/places"; rm -f "$CF/hosts"
printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"
printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PY'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PY
mkdir -p _tmp/factory/sq2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq2/brief.md
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan sq2 zcode 审查 > "$T/o" 2>&1
grep -q '^决定：host:rhost' "$T/o" && ! grep '^远程 rhost' "$T/o" | grep -q '差 构建' && ! grep '^远程 rhost' "$T/o" | grep -q '差 工人'; a=$?
grep '^本机' "$T/o" | grep -q '容量' && grep '^本机' "$T/o" | grep -q '登记预留' && grep '^本机' "$T/o" | grep -q '此刻在用'; b=$?
python3 - "$H" <<'PY'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"],r.get("pid"))
PY
rm package.json
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "远程有 zcode 没 node、项目有 package.json、本机被登记占满：审查活照样上没 node 的远程；plan 写清容量/在用/预留" $?

# 返工第 3 轮：审查 NO 的两条中 + 三条小的。mklease <场所> <类型> <连接> <活名> <工人> <种类> <cpu> <mem> <属主进程号|dead> [远端 pid 文件]
mklease() { python3 - "$H" "$SP" "$@" <<'PY'
import subprocess,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
place,typ,conn,job,eng,kind,cpu,mem,who=sys.argv[3:12]; rp=sys.argv[12] if len(sys.argv)>12 else ""
if who=="dead":
    p=subprocess.Popen(["sleep","30"]); pid=p.pid; start=placing.process_start(pid); p.kill(); p.wait()
else: pid=int(who); start=placing.process_start(pid)
row={"kind":kind,"cpu":float(cpu),"mem":float(mem),"pid":pid,"proc_start":start,"ts":time.time(),"remote_pid":rp,"job":job,"engine":eng,"role":"审查","project":"schedproj","place":place,"place_type":typ,"conn":conn,"group":conn or place}
with placing.lease_lock(): placing.write_lease(row)
PY
}
leases() { find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | sort | tr '\n' ' '; }

# 20. 排队超时照原码退出 75，最后一行写明没派出去（负向核对：退回 if ! …; then prc=$?，退出码成 0，红）
printf 'fq host fq\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mkdir -p _tmp/factory/to1; printf '# 任务\n资源：cpu=2 mem=3。\n' > _tmp/factory/to1/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode to1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 75 ] && [ "$(tail -1 "$T/o")" = '没派出去：排队超过 0 分钟，各处都放不下' ] && [ "$(cat _tmp/factory/to1/out-zcode/rc)" = 75 ] && [ ! -e _tmp/factory/to1/out-zcode/stdout.txt ] && [ ! -e "$CF/leases/cooldowns/fq__schedproj" ]; ok "排队超时退出 75（不是 0），最后一行写明没派出去，没启动工人，也不走 poll 的冷却重派 $a" $?

# 20-大. 没有一处整台装得下的：当场退 2、说清改哪一行，不排队空等；正文里引用的“资源：cpu=99”不算这件活的要求
#      （负向核对：拿掉 nowhere_fits，退 75 而且说的是排队超过，红；资源行不锚行首，plan 说要 99 核，红）
mkdir -p _tmp/factory/tb1 _tmp/factory/tb2; printf '# 任务\n资源：cpu=99 mem=3。\n' > _tmp/factory/tb1/brief.md
printf '# 复审\n上一轮的复现：`printf "资源：cpu=99 mem=1"`\n- 引用一句：资源：cpu=99 mem=1\n资源：cpu=1 mem=1。\n' > _tmp/factory/tb2/brief.md
rm -rf "$CF/probe" "$CF/leases"; env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=0 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode tb1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
has "$(tail -1 "$T/o")" '没有一处整台装得下' && has "$(cat "$T/o")" '整台都装不下（要 99 核、3G，整台 2 核、4G）'; b=$?
PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=0 PCLI_ZCODE=yes bash "$F" plan tb2 zcode 审查 > "$T/o2" 2>&1; has "$(cat "$T/o2")" '要 cpu 1.0 核、内存 1.0G'; c=$?
[ "$a" = 2 ] && [ "$b" = 0 ] && [ "$c" = 0 ] || { echo "--装不下 a=$a b=$b c=$c--"; cat "$T/o" "$T/o2"; }
[ "$a" = 2 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "没有一处整台装得下：当场退 2 说清改资源行，不排队；正文引用的资源不算数" $?

# 20a. 选定场所后打一行说明，placement.txt 也记一行：放哪、哪条规则、哪项授权、别处为什么出局、怎么改（issue #14：活放在哪说清楚）
#      本机被占满，审查活去远程 fq。负向核对：fac 不打这行，红；说明行里少了规则、授权、改法，红
#      lit 是定字符串匹配：期望串里的 *（“zcode * 自动”、名,类型,*）是字面的星号，当正则就匹配不上
lit() { grep -qF -- "$2" <<<"$1"; }
printf 'fq host fq\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mkdir -p _tmp/factory/wh1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/wh1/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes FAC_HOST=fq FAC_LOCAL_RUN=off bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o1" 2>&1; a=$?
L1="$(grep '^放置：' "$T/o1")"; P1="$(tr '\n' '|' < _tmp/factory/wh1/out-zcode/placement.txt 2>/dev/null)"
[ "$a" = 0 ] && [ "$(printf '%s\n' "$L1" | wc -l | tr -d ' ')" = 1 ] && lit "$L1" '放置：远程 fq。你用 FAC_HOST 限定了 fq，只看这一处。规则：审查、验收、调研这类轻活' && lit "$L1" '。授权：migrate 里“zcode * 自动”。' && lit "$L1" '出局：没有别的场所。改法：FAC_LOCAL_RUN=on 只在本机；FAC_HOST=名 限定一处；FAC_PLACE_DENY=名,类型,* 禁去' && lit "$L1" '细看 fac plan wh1 zcode 审查' && lit "$P1" "$L1"; b=$?
rm -rf "$CF/probe" "$CF/leases"; mklease 本机 local '' busy zcode worker 99 1 $$
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o2" 2>&1; c=$?
L2="$(grep '^放置：' "$T/o2")"; [ "$c" = 0 ] && lit "$L2" '放置：远程 fq。规则：' && lit "$L2" '空出核不够' && ! lit "$L2" 'FAC_HOST 限定'; d=$?
rm -rf "$CF/leases"; rm -f .factory/config
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes FAC_LOCAL_RUN=on bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o3" 2>&1; e=$?
L3="$(grep '^放置：' "$T/o3")"; [ "$e" = 0 ] && lit "$L3" '放置：本机。设了 FAC_LOCAL_RUN=on，只看本机。' && lit "$L3" '授权：本机不用授权。' && lit "$L3" '出局：没有别的场所'; f=$?
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes FAC_PLACE_DENY=fq bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o4" 2>&1; g=$?
L4="$(grep '^放置：' "$T/o4")"; [ "$g" = 0 ] && lit "$L4" '放置：本机。' && lit "$L4" '出局：远程 fq（项目排除了这个场所）'; h=$?
r=1; [ "${a}${b}${c}${d}${e}${f}${g}${h}" = 00000000 ] && r=0   # 八项合成一个退出码，先存下来再打诊断：诊断那组命令的退出码会冲掉它
[ "$r" = 0 ] || { echo "--20a 限定=${a}${b} 自动=${c}${d} 只本机=${e}${f} 禁去=${g}${h}"; for x in "$L1" "$L2" "$L3" "$L4" "$P1"; do printf '    %s\n' "${x:0:420}"; done; }
ok "fac run 选定后打一行：放哪、哪条规则、哪项授权、别处为什么出局、怎么改；收窄说清是 FAC_HOST 还是 FAC_LOCAL_RUN；FAC_PLACE_DENY 禁去写进出局原因；placement.txt 也记" $r

# 20b. 排队时打一行：第几位、在等什么。两件活抢一处只够一件的场所，后来的报第 2 位；
#      fac 的输出里实时有（fac 把 stderr 存到 3 号给 placing.py），placement.err 里也留档
#      （负向核对：wait 不打这行，红；不数前面的票，q3 报第 1 位，红；fac 不给实时通道，输出里找不到，红）
printf 'fq host fq\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; rm -f .factory/config
mklease 本机 local '' busy zcode worker 99 1 $$
for j in wh2 wh3; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=2 mem=3。\n' > "_tmp/factory/$j/brief.md"; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=120 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode wh2 "$SP" 60 审查 > "$T/wh2" 2>&1 & wh2pid=$!
for i in $(seq 1 40); do grep -q '排队：第 1 位（共 1 件在等）' "$T/wh2" 2>/dev/null && break; sleep 0.2; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode wh3 "$SP" 60 审查 > "$T/wh3" 2>&1; a=$?
kill -TERM $wh2pid 2>/dev/null; wait $wh2pid 2>/dev/null || :   # 前一件一直排到后一件看完再收掉：只等 4 秒的话，慢机器上后一件起来时它已经不排了（2026-12-16 macOS CI 红过）
grep -qF -- '排队：第 1 位（共 1 件在等）。在等空位：远程 fq（整台不够空）' "$T/wh2" && grep -qF -- '排队：第 2 位（共 2 件在等）。在等空位：远程 fq（整台不够空）' "$T/wh3" && [ "$a" = 75 ] && grep -qF -- '排队：第 2 位（共 2 件在等）' _tmp/factory/wh3/out-zcode/placement.err && [ "$(tail -1 "$T/wh3")" = '没派出去：排队超过 0 分钟，各处都放不下' ]; b=$?
[ "$b" = 0 ] || { echo "--20b wh3 rc=${a}"; cat "$T/wh3" | cut -c1-200; }
ok "排队时打一行：在等什么、排第几位；fac 的输出里实时有，placement.err 留档" $b
rm -rf "$CF/leases" _tmp/factory/wh1 _tmp/factory/wh2 _tmp/factory/wh3

# 21. 没限定 FAC_HOST，远程启动失败（替身驱动标 fac_stage=start，rc=3）：冷却这处、重选到下一处
#     （负向核对：判断改回看 FAC_HOST——远程分支已把它换成连接名——就只调 1 次、没有冷却、退出 3，红）
printf 'ra host ra\nrb host rb\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$   # 本机占满，逼它先去远程
for j in rs1 rs2; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$j/brief.md"; done
printf 'echo "${FAC_RETRY:-0}:$FAC_HOST" >> "$DRV_LOG"\n[ "${FAC_RETRY:-0}" = 0 ] && { fac_stage=start; rc=3; } || rc=0\n' > "$CF/ext/remote.sh"; : > "$T/drvlog"
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=5 DRV_LOG="$T/drvlog" bash "$F" run zcode rs1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && [ "$(tr '\n' ' ' < "$T/drvlog")" = '0:ra 1:rb ' ] && [ "$(ls "$CF/leases/cooldowns" 2>/dev/null | tr '\n' ' ')" = 'ra__schedproj ' ] && grep -q 'start 失败' _tmp/factory/rs1/out-zcode/placement.txt && [ "$(cat _tmp/factory/rs1/out-zcode/rc)" = 0 ]; r=$?; ok "没限定 FAC_HOST 时远程启动失败：冷却这处并重选到下一处（${a}：$(tr '\n' ' ' < "$T/drvlog")）" $r

# 22. 用户用 FAC_HOST 限定了这一处，远程启动失败：不冷却、不重选，照实报失败（负向核对：不管限定都重选，驱动会被调 3 次，红）
rm -rf "$CF/leases" "$CF/probe"; : > "$T/drvlog"
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=5 DRV_LOG="$T/drvlog" FAC_HOST=ra bash "$F" run zcode rs2 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 3 ] && [ "$(tr '\n' ' ' < "$T/drvlog")" = '0:ra ' ] && [ ! -d "$CF/leases/cooldowns" ] && has "$(cat "$T/o")" 'FAC_HOST 限定了 ra'; ok "限定了 FAC_HOST 时远程启动失败：不冷却、不重选，照实报失败" $?

# 23. fac run 被 SIGKILL 后留下的死登记没有 pid 文件（远程一条）：重派同名活，释放它并照样派出
#     （负向核对：没有 pid 文件改回“问不到、保守保留”，同名活登记失败、排满 FAC_QUEUE_MAX 退出 75，红）
printf 'ra host ra\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"
printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease ra host ra sk1 zcode worker 2 3 dead
mkdir -p _tmp/factory/sk1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sk1/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=3 FAC_HOST=ra bash "$F" run zcode sk1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -qx '场所：ra（host）' _tmp/factory/sk1/out-zcode/placement.txt && [ -z "$(leases)" ]; ok "被 SIGKILL 留下的无 pid 文件死登记（远程）：重派同名活能释放并派出（${a}）" $?

# 24. 这处登记不上（同键的登记文件还在，属主活着，互斥不许盖）：按排序接着试下一处，不空等
#     （负向核对：登记失败只标出来不换下一处，排满 FAC_QUEUE_MAX 退出 75，红）
printf 'ra host ra\nrb host rb\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mklease ra host ra reg zcode worker 0.1 0.1 $$
mkdir -p _tmp/factory/reg; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/reg/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=3 bash "$F" run zcode reg "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -qx '场所：rb（host）' _tmp/factory/reg/out-zcode/placement.txt && [ -f "$CF/leases/ra__schedproj__reg-zcode" ] && [ "$(leases | wc -w | tr -d " ")" = 2 ]; ok "登记失败（同键登记文件还在）接着试下一个场所，不空等；活着的那条登记没被盖（${a}）" $?

# 25. 插件场所（带 connect）的登记带 pid 文件、属主已不在：问远端走 connect 备的通道，远端结束了就释放，不误标失联；远端还在才标失联保留。
#     （负向核对：插件场所一律问不了、保守保留，前半红；不看远端在不在都释放，后半红）
printf 'dv fakebox dev-1\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; bads=""
echo 999999999 > "$T/gonepid"; echo $$ > "$T/livepid"
mklease dv fakebox dev-1 gone devin worker 2 3 dead "$T/gonepid"
mklease dv fakebox dev-1 live devin worker 2 3 dead "$T/livepid"
: > "$SSH_ARGS_LOG"
PATH="$PB:$PATH" DRIVER_REMOTE_HOME="$T" python3 - "$H" <<'PY' || bads="问了远端 "
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing, places
placing.reap_leases(places.read_places(),{})
gone=placing.find_lease("dv","schedproj","gone","devin"); kept=placing.find_lease("dv","schedproj","live","devin")
sys.exit(0 if not gone and kept and kept.get("lost") else 1)
PY
grep -q -- "-o ControlPath=$T/fake-dev-1 -o ControlMaster=no" "$SSH_ARGS_LOG" || bads+="没走 connect "
[ -z "$bads" ]; ok "插件场所的死登记：经 connect 问远端，远端已结束就释放、不误标失联；远端还在才标失联保留${bads:+（${bads}）}" $?

# 26. 先来的大活在这处放不下时不挡后来放得下的小活；早票自己放得下的照旧先来后到（负向核对：去掉“早票自己放得下才让”，前半红）
python3 - "$H" <<'PYQ'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
ev={"name":"fh","free_cpu":2.0,"free_mem":4.0}; req={"cpu":0.5,"mem":1.0}
big={"job":"big","pid":1,"created":1,"places":["fh"],"cpu":4,"mem":8}; small={"job":"small","pid":2,"created":2,"places":["fh"],"cpu":1.6,"mem":2}
a=placing.fair_reason(ev,req,[big],9)==""                    # 大活自己在这儿放不下：小活照上
b=placing.fair_reason(ev,req,[small],9)=="排在 small 后面"    # 早票放得下、扣掉它不够：照旧让
c=placing.fair_reason(dict(ev,free_cpu=8.0,free_mem=16.0),req,[big],9)==""   # 扣掉大活还够：上
d=placing.fair_reason(ev,req,[dict(big,pid=9)],9)==""         # 自己的票不算
e=placing.fair_reason(ev,req,[big,small],9)=="排在 small 后面"  # 一张放不下、一张放得下：只让放得下的那张
sys.exit(0 if a and b and c and d and e else 1)
PYQ
ok "先来的大活放不下时不挡后来能放下的小活；早票放得下的照旧先来后到" $?
# 20. kit 只用自己的副本：引擎目录整个推进去，写死的主控机绝对路径改写成远程 kit 路径，副本可执行
mkdir -p "$T/masterkit"
printf '#!/bin/sh\nbash %s/helper.sh "$@"\n' "$T/masterkit" > "$T/masterkit/zeng"; chmod +x "$T/masterkit/zeng"
printf '#!/bin/sh\necho helper-ran\n' > "$T/masterkit/helper.sh"; chmod +x "$T/masterkit/helper.sh"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k1 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k1/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit/zeng" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ -f "$DRH/fac/kit/zcode/helper.sh" ] && [ -x "$DRH/fac/kit/zcode/engine" ] && ! grep -q "$T/masterkit" "$DRH/fac/kit/zcode/engine" && grep -q 'fac/kit/zcode' "$DRH/fac/kit/zcode/engine"; ok "kit 只用自己的副本：引擎目录全推进去，主控机绝对路径改写成 kit 相对，不引主控机路径" $?

# 20b. 显式清单：替身启动脚本照真形状（$HOME 写法调另一个目录的脚本，该脚本还引用 $HOME/.gitconfig 和假登录态目录）。
#      有 .kit 列了那个目录 → 只那个目录进 kit、引用改写；.gitconfig 和登录态的引用原样不动、没被拷（凭据不出主控机）
mkdir -p "$HOME/legacy-dispatch"
printf '#!/usr/bin/env bash
grep x "$HOME/.gitconfig"
exec "$HOME/.local/share/zcode-auth/login.bin" "$@"
' > "$HOME/legacy-dispatch/zcode-run.sh"; chmod +x "$HOME/legacy-dispatch/zcode-run.sh"
printf '# 头部\n' > "$HOME/legacy-dispatch/brief-header.md"
printf 'fake-gitconfig\n' > "$HOME/.gitconfig"; mkdir -p "$HOME/.local/share/zcode-auth"; printf 'SECRET\n' > "$HOME/.local/share/zcode-auth/login.bin"
mkdir -p "$T/masterkit2"
printf '#!/usr/bin/env bash\nexport ZCODE_SLICED=1; exec bash "$HOME/legacy-dispatch/zcode-run.sh" "$1" "$2" "$3" "$4"\n' > "$T/masterkit2/zcode"; chmod +x "$T/masterkit2/zcode"
printf '$HOME/legacy-dispatch\n# 注释行\n\n' > "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k2/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ -f "$DRH/fac/kit/zcode/refs0/zcode-run.sh" ] && [ -f "$DRH/fac/kit/zcode/refs0/brief-header.md" ] && ! grep -q 'legacy-dispatch' "$DRH/fac/kit/zcode/engine" && grep -q 'fac/kit/zcode/refs0/zcode-run.sh' "$DRH/fac/kit/zcode/engine" && grep -q '\$HOME/.gitconfig' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && grep -q '\$HOME/.local/share/zcode-auth' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && ! find "$DRH/fac/kit" -name '.gitconfig' 2>/dev/null | grep -q . && ! find "$DRH/fac/kit" -name 'login.bin' 2>/dev/null | grep -q .; ok "清单列的目录进 kit 引用改写；清单外（.gitconfig、登录态）引用原样、没被拷" $?

# 20c. 没有 .kit → 什么都不额外拷：引擎目录照进，refs 一个都没有
rm -f "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k3 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k3/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
nd=$(find "$DRH/fac/kit/zcode" -maxdepth 1 -type d -name 'refs*' 2>/dev/null | wc -l | tr -d ' ')
[ $a = 0 ] && [ "$nd" = 0 ] && [ -f "$DRH/fac/kit/zcode/engine" ]; ok "没有 .kit 什么都不额外拷：refs 一个没有，引擎目录照进" $?
rm -rf "$HOME/legacy-dispatch" "$HOME/.local/share/zcode-auth"; rm -f "$HOME/.gitconfig"

# 20d. 清单项指向大目录 → 报错停下没拷；指向整个 $HOME 同样报错
mkdir -p "$HOME/bigref"; dd if=/dev/zero of="$HOME/bigref/blob" bs=1M count=60 2>/dev/null
printf '#!/usr/bin/env bash\nbash "$HOME/bigref/run.sh"\n' > "$T/masterkit2/zcode"; chmod +x "$T/masterkit2/zcode"
printf '$HOME/bigref\n' > "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k4 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k4/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a != 0 ] && grep -q '50M' "$T/o" && ! find "$DRH/fac/kit" -name blob 2>/dev/null | grep -q .; ok "清单项超 50M 报错停下说哪项，没拷进去" $?
# 整个 HOME 的五种写法都报错停下；光杆的 $HOME、${HOME}、~ 以前提示“不存在”，要提示写 $HOME/<子目录>（负向核对：去掉光杆那一拦，光杆的三种红）
c=0; for w in '$HOME/' '~/' '$HOME' '${HOME}' '~'; do printf '%s\n' "$w" > "$T/masterkit2/zcode.kit"; rm -rf "$DRH/fac/kit"
  DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k4b FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k4b/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
  { [ $a != 0 ] && grep -q '整个 HOME' "$T/o" && ! find "$DRH/fac/kit" -name blob 2>/dev/null | grep -q . && { case "$w" in '$HOME/'|'~/') ;; *) grep -qF '要写 ${HOME}/<子目录>' "$T/o";; esac; }; } || { c=1; echo "--20d [$w] rc=$a: $(head -3 "$T/o" | tr '\n' '|')"; }
done
[ "$c" = 0 ]; ok "清单项是整个 HOME（带斜杠的、光杆 \$HOME 与光杆 ~）报错停下，光杆的提示写 \$HOME/<子目录>" $?
rm -rf "$HOME/bigref"

# 20e. 副本里的符号链接不改写：改写跟链接会把主控机原文件写坏
printf 'x 文本\n' > "$T/victim.sh"
mkdir -p "$T/masterkit4"; printf '#!/bin/sh\necho z\n' > "$T/masterkit4/zcode"; chmod +x "$T/masterkit4/zcode"
printf '%s 引用\n' "$T/masterkit4" > "$T/victim-link-target"; ln -s "$T/victim-link-target" "$T/masterkit4/link.sh"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k5 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k5/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit4/zcode" bash "$H/scripts/drivers/remote.sh" push >/dev/null 2>&1
grep -q "$T/masterkit4" "$T/victim-link-target"; ok "副本里的符号链接不改写：主控机原文件没被写坏" $?

# 21. 同名活再派同一处：旧 rc 不挡新一轮（start 幂等只看 pid）；顺带核 run.env 不写空模型串、evidence 取回、destroy 清克隆
printf '#!/usr/bin/env bash\nmkdir -p "$1/_tmp/evidence"; echo ev > "$1/_tmp/evidence/1.txt"; echo remote-worker-report > "$3/stdout.txt"; cp "$(dirname "$3")/run.env" "$3/run.env.got"\n' > "$EN/zcode"; chmod +x "$EN/zcode"   # run.env 带回本机一份：远程的结果目录跑完会删
rm -rf "$DRH/fac/out/dr2" "$DRH/fac/work/dr2" "$SP/_tmp/wt-dr/_tmp/evidence"
mkdir -p "$DRH/fac/out/dr2"; echo 0 > "$DRH/fac/out/dr2/rc"   # 上一轮留的旧 rc：不该挡新一轮
printf 'fh host fh\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dr2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr2/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q remote-worker-report _tmp/factory/dr2/out-zcode/stdout.txt && [ -f "$SP/_tmp/wt-dr/_tmp/evidence/1.txt" ] && [ ! -d "$DRH/fac/work/dr2" ] && [ ! -e "$DRH/fac/out/dr2" ] && ! grep -q "FAC_DEVIN_MODEL=''" _tmp/factory/dr2/out-zcode/run.env.got; rc21=$?; [ $rc21 = 0 ] || { echo "--21 a=$a ev=$([ -f "$SP/_tmp/wt-dr/_tmp/evidence/1.txt" ] && echo y || echo n) work=$([ -d "$DRH/fac/work/dr2" ] && echo y || echo n)--"; cat "$DRH/fac/out/dr2/run.env" 2>/dev/null; echo "--21 fac out--"; cat "$T/o"; ls "$DRH/fac/out/dr2" "$DRH/fac/out/dr2/o" 2>&1 | head; cat "$DRH/fac/out/dr2/driver.log" 2>/dev/null | tail -5; ls "$DRH/fac/work" 2>&1; tail -1 _tmp/factory/cost.jsonl; }
ok "同名再派清旧状态重跑；evidence 取回本机；destroy 清远程克隆和结果目录；run.env 不写空模型串" $rc21

# 22. push/prepare/start 失败重选不带自动导出的 FAC_HOST：两台远程、头一台 push 失败、第二台接活
printf 'fh1 host fh1\nfh2 host fh2\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PYH'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYH
mkdir -p _tmp/factory/dr3; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr3/brief.md
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes RSYNC_FAIL_HOST=fh1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run zcode dr3 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
tail -3 _tmp/factory/cost.jsonl | grep '"job":"dr3"' | tail -1 | grep -q '"host":"fh2"'; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; rc22=$?; [ $rc22 = 0 ] || { echo "--22 fac out--"; cat "$T/o" | head -30; grep '"job":"dr3"' _tmp/factory/cost.jsonl; cat "$CF/cooldown" 2>/dev/null; }
ok "头一台 push 失败冷却重选：第二台接活跑完（重试不带自动导出的 FAC_HOST）" $rc22
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" <<'PYR'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PYR

# 26. 远程同名再派时上一轮工人还在跑：start 报错不悄悄接（记号比 pid 新=新一轮）；同一轮重试（pid 比记号新）照报 running
mkdir -p "$DRH/fac/out/dr9"
sleep 30 & hold9=$!; echo "$hold9" > "$DRH/fac/out/dr9/worker.pid"
python3 -c 'import os,sys,time; [(open(p,"a").close(), os.utime(p,(time.time()-int(s),)*2)) for p,s in zip(sys.argv[1::2],sys.argv[2::2])]' "$DRH/fac/out/dr9/pushed" 300 "$DRH/fac/out/dr9/worker.pid" 600   # macOS 的 touch 不认 -d '5 minutes ago'
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=dr9 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/dr9/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" bash "$H/scripts/drivers/remote.sh" start > "$T/o" 2>&1; a=$?
touch "$DRH/fac/out/dr9/worker.pid"   # pid 比 pushed 新=同一轮重试
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=dr9 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/dr9/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" bash "$H/scripts/drivers/remote.sh" start > "$T/o2" 2>&1; b=$?
kill $hold9 2>/dev/null || :
[ "$a" != 0 ] && grep -q '还在跑' "$T/o" && [ "$b" = 0 ] && grep -q running "$T/o2"; ok "远程接旧活报错说出怎么办；同一轮重试 start 照报 running" $?

# 29. 远程克隆带上提交署名：主控机作者工作树的 user.name、user.email（生效值）写进远程克隆的本地 config，引号、空格、中文原样过去，
#     远程工人第一次提交就用它，远程全局配置没碰（负向核对：start 里不写 config、写进全局、或值不经 q 转义，这条红）
#     假邮箱不带引号：git 提交时自己会吃掉署名里的引号，那是 git 的事，跟驱动无关；引号放在名字里比
# 30. 主控机没配署名：远程克隆不写、远程提交照旧失败，fac run 的输出里提示一行（负向核对：删掉驱动或 fac 里那行提示，这条红）
#     两头共用一份空的“全局配置”：主控机的署名只来自作者工作树的本地 config，远程机照真机没配署名；没署名那遍加 user.useConfigOnly，免得 git 用主机名自己拼一个
: > "$T/d6-gitconfig"
printf '#!/usr/bin/env bash
mkdir -p "$3"
git -C "$1" config --local --get user.name > "$3/local-name.txt" 2>/dev/null
git -C "$1" config --local --get user.email > "$3/local-email.txt" 2>/dev/null
git -C "$1" commit -q --allow-empty -m 替身提交; echo "$?" > "$3/commit.rc"
git -C "$1" log -1 --format="%%an%%n%%ae" > "$3/author.txt" 2>/dev/null
echo remote-worker-report > "$3/stdout.txt"
' > "$EN/zcode"; chmod +x "$EN/zcode"
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
git -C _tmp/wt-dr config user.name "替身 \"作者\" 张三 O'Neil"; git -C _tmp/wt-dr config user.email '替身 邮箱@example.invalid'
want_name="$(git -C _tmp/wt-dr config user.name)"; want_email="$(git -C _tmp/wt-dr config user.email)"
mkdir -p _tmp/factory/d61; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/d61/brief.md
GIT_CONFIG_GLOBAL="$T/d6-gitconfig" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode d61 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O61=_tmp/factory/d61/out-zcode
[ "$a" = 0 ] && [ "$(cat "$O61/commit.rc" 2>/dev/null)" = 0 ] && [ "$(cat "$O61/local-name.txt" 2>/dev/null)" = "$want_name" ] && [ "$(cat "$O61/local-email.txt" 2>/dev/null)" = "$want_email" ] && [ "$(cat "$O61/author.txt" 2>/dev/null)" = "$want_name
$want_email" ] && ! has "$(cat "$T/o")" 没配提交署名 && [ ! -s "$T/d6-gitconfig" ] && [ ! -e "$DRH/.gitconfig" ]; rc29=$?; [ $rc29 = 0 ] || { echo "--29 fac out--"; head -30 "$T/o"; for f in commit.rc local-name.txt local-email.txt author.txt; do echo "[$f] $(cat "$O61/$f" 2>&1 | tr '\n' '|')"; done; }
ok "远程克隆带上主控机的提交署名：引号、空格、中文原样，远程工人第一次提交就用它；远程全局配置没碰" $rc29
git -C _tmp/wt-dr config --unset user.name; git -C _tmp/wt-dr config --unset user.email
mkdir -p _tmp/factory/d62; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/d62/brief.md
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true GIT_CONFIG_GLOBAL="$T/d6-gitconfig" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode d62 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O62=_tmp/factory/d62/out-zcode
[ "$a" = 0 ] && grep -q '^提示：.*没配提交署名.*user.name、user.email' "$T/o" && [ ! -s "$O62/local-name.txt" ] && [ ! -s "$O62/local-email.txt" ] && [ "$(cat "$O62/commit.rc" 2>/dev/null)" != 0 ] && [ ! -s "$T/d6-gitconfig" ] && [ ! -e "$DRH/.gitconfig" ]; rc30=$?; [ $rc30 = 0 ] || { echo "--30 fac out--"; head -30 "$T/o"; for f in commit.rc local-name.txt local-email.txt; do echo "[$f] $(cat "$O62/$f" 2>&1 | tr '\n' '|')"; done; }
ok "主控机没配署名：远程克隆不写、远程提交照旧失败，fac run 输出提示一行" $rc30


# ===== B1：#34 同名分支、推送必败；#35 压提交后重派、比内容、丢弃 =====
DRH="$T/driver-remote-home"; mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\necho remote-worker-report\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
RUNJ() { (cd "$1" && FAC_HOST="${NOHOST:-fh}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 "$H/scripts/compat/timeout" 150 bash "$F" run zcode "${@:2}"); }
DROP() { (cd "$1" && FAC_HOST="${NOHOST:-fh}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" health --drop "$2" "${3:-zcode}") ; }
LEASE() { python3 - "$H" "$1" "$2" "$3" "$4" <<'PYL'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease(sys.argv[2],sys.argv[3],sys.argv[4],sys.argv[5])
print((r["file"]+" held="+str(bool(r.get("held")))) if r else "")
PYL
}
cat > "$EN/zcode" <<'EZB1'
#!/usr/bin/env bash
cd "$1" || exit 2
git rev-parse --abbrev-ref HEAD > "$3/branch.txt"; git rev-parse HEAD > "$3/start-head.txt"; git rev-parse origin/main > "$3/baseline.txt" 2>/dev/null
j="$(basename "$(dirname "$3")")"; echo "change-$j" > "committed-$j.txt"; git add "committed-$j.txt"; git commit -qm "工人提交 $j"
git rev-parse HEAD > "$3/end-head.txt"; echo remote-worker-report > "$3/stdout.txt"
[ -f "$HOME/slow" ] && { touch "$(dirname "$3")/committed"; sleep 10; }; exit 0
EZB1
chmod +x "$EN/zcode"
printf 'zcode * 自动\n' > "$CF/migrate"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases" "$DRH/fac"

# 34a. 主检出停在主线分支 main（和基线同名）派远程：只推工作树的 HEAD 一份，推得上、跑得完（负向核对：同名时照旧把 HEAD 和 origin 那份推到同一个目标，
#      或 wbranch 不改用活名分支，这条红：远程报 dst ref … more than one src，或者工人在 main 上提交）
SM="$T/sameproj"; git clone -q "$T/sp.git" "$SM" 2>/dev/null
echo local-ahead > "$SM/ahead.txt"; git -C "$SM" add -A; git -C "$SM" commit -qm 本机超前未推
mkdir -p "$SM/.factory" "$SM/_tmp/factory/sm1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SM/_tmp/factory/sm1/brief.md"
h0="$(git -C "$SM" rev-parse HEAD)"
RUNJ "$SM" sm1 "$SM" 60 调研 > "$T/o" 2>&1; a=$?
OM="$SM/_tmp/factory/sm1/out-zcode"; w1="$(git -C "$SM" rev-parse HEAD)"; BAR="--git-dir=$DRH/fac/sameproj.git"
[ "$a" = 0 ] && [ "$(cat "$OM/branch.txt" 2>/dev/null)" = fac/sm1 ] && [ "$(cat "$OM/baseline.txt" 2>/dev/null)" = "$h0" ] && [ "$(cat "$OM/start-head.txt" 2>/dev/null)" = "$h0" ] && [ "$(git -C "$SM" rev-parse HEAD~1)" = "$h0" ] && [ "$(git $BAR rev-parse main)" = "$h0" ] && [ "$(git $BAR rev-parse fac/sm1)" = "$w1" ] && [ "$(cat "$OM/end-head.txt" 2>/dev/null)" = "$w1" ] && [ ! -d "$DRH/fac/work/sm1" ] && ! has "$(cat "$T/o")" 'more than one src' && ! has "$(cat "$T/o")" 'dst ref'; rc34a=$?
[ "$rc34a" = 0 ] || { echo "--34a fac=$a branch=$(cat "$OM/branch.txt" 2>&1) base=$(cat "$OM/baseline.txt" 2>&1) h0=$h0--"; head -40 "$T/o"; git $BAR for-each-ref; }
ok "34a 主检出停在主线分支（和基线同名）派远程：只推工作树的 HEAD 一份，推得上、跑得完；工人在活名分支上，看到的基线是工作树的 HEAD，远程的 main 不被工人动" $rc34a

# 34b. 换哪处都一样失败的推送（这里用“工作树一个提交也没有”：refspec 类）：不冷却、不换处、当场停，git 原文带进失败原因，占用释放
#      （负向核对：fac run 不认“推送必败：”，冷却 fh、换到 fh2 重试，placement.txt 里有两处场所，这条红；结尾不带驱动 push 的输出，仍说“工人没留下错误信息”，也红）
#      RUNJ 里是 ${NOHOST:-fh}：NOHOST 写成空的照样落到 fh，FAC_HOST 一直限定着 fh。所以另外认两句只属于“推送必败”那条路的：换哪处都一样会失败；失败那一行不是“…限定了 fh，不冷却、不重选”（选场所的说明行里也有“你用 FAC_HOST 限定了 fh，只看这一处”，不能拿它认）
#      （负向核对 2026-12-16：fac run 不认“推送必败：”时，走的是“你用 FAC_HOST 限定了 fh，不冷却、不重选”，以前这两句没认，34b 照样绿）
UB="$T/unborn"; git init -q "$UB"; mkdir -p "$UB/_tmp/factory/ub1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$UB/_tmp/factory/ub1/brief.md"
NOHOST= DRIVER_REMOTE_HOME_fh2="$T/drh-fh2" RUNJ "$UB" ub1 "$UB" 60 调研 > "$T/o" 2>&1; a=$?
OU="$UB/_tmp/factory/ub1/out-zcode"; ubrep="$(cat "$T/o")"
[ "$a" != 0 ] && has "$ubrep" '推送必败' && has "$ubrep" 'src refspec' && has "$ubrep" '换哪处都一样会失败' && ! has "$ubrep" '限定了 fh，不冷却、不重选' && has "$ubrep" '不冷却、不重选' && has "$ubrep" '（驱动 push 的输出末尾）' && ! has "$ubrep" '工人没留下错误信息' && [ "$(grep -c '^场所：' "$OU/placement.txt" 2>/dev/null)" = 1 ] && ! grep -q fh2 "$OU/placement.txt" && [ -z "$(ls "$CF/leases/cooldowns" 2>/dev/null)" ] && [ -z "$(LEASE fh unborn ub1 zcode)" ]; rc34b=$?
[ "$rc34b" = 0 ] || { echo "--34b fac=$a--"; head -40 "$T/o"; echo "[placement]"; cat "$OU/placement.txt"; echo "[leases]"; LEASE fh unborn ub1 zcode; ls "$CF/leases" "$CF/leases/cooldowns" 2>&1; }
python3 - "$H" <<'PYR'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","unborn","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PYR
ok "34b 工作树一个提交也没有（refspec 类，换哪处都一样）：不冷却、不换处，当场停；git 原文带进失败原因；占用释放" $rc34b

# 35a. 作者活交回 → 压成一个提交 → 同一工作树另派新活名到同一台：树一样当已拉回，派得出去（负向核对：settle 不比内容，照旧报重派保护，这条红）
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
SQ="$T/sq35"; git clone -q "$T/sp.git" "$SQ" 2>/dev/null; git -C "$SQ" checkout -q -b sqw; mkdir -p "$SQ/.factory"
mkb35() { mkdir -p "$SQ/_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SQ/_tmp/factory/$1/brief.md"; }
BS="--git-dir=$DRH/fac/sq35.git"
mkb35 sq1; RUNJ "$SQ" sq1 "$SQ" 60 调研 > "$T/o" 2>&1; a1=$?; r1="$(git $BS rev-parse sqw)"   # 作者活交回：远程裸仓库的分支头 r1 已并进本机
git -C "$SQ" reset -q --soft origin/main; git -C "$SQ" commit -qm 压成一个; s1="$(git -C "$SQ" rev-parse HEAD)"
mkb35 sq2; RUNJ "$SQ" sq2 "$SQ" 60 调研 > "$T/o2" 2>&1; a2=$?; r2="$(cat "$T/o2")"
[ "$a1" = 0 ] && [ "$a2" = 0 ] && ! git -C "$SQ" merge-base --is-ancestor "$r1" HEAD && [ "$(git -C "$SQ" rev-parse "$s1^{tree}")" = "$(git -C "$SQ" rev-parse "${r1}^{tree}")" ] && has "$(cat "$SQ/_tmp/factory/sq2/out-zcode/driver-push.log" 2>/dev/null)" "当已拉回" && has "$(cat "$SQ/_tmp/factory/sq2/out-zcode/driver-push.log" 2>/dev/null)" "树和本机提交" && git -C "$SQ" merge-base --is-ancestor "$s1" HEAD && [ "$(git -C "$SQ" rev-parse "refs/fac/sq2-$(git -C "$SQ" rev-parse --short "$r1")" 2>/dev/null)" = "$r1" ] && has "$(cat "$SQ/_tmp/factory/sq2/out-zcode/driver-push.log" 2>/dev/null)" "refs/fac/sq2-"; rc35a=$?
[ "$rc35a" = 0 ] || { echo "--35a a1=$a1 a2=$a2--"; head -40 "$T/o2"; }
ok "35a 作者活交回、压成一个提交后，同一工作树另派新活名到同一台：树一样当已拉回，派得出去；放行前远程的提交另存进本机 refs/fac/活名-短提交号" $rc35a

# 35a2. 早先那轮在远程留下的旧目录：里面干净、头早在本机分支里（本机已经往前走了），同名活照样派得出去；目录里有没提交的东西，照样拦
#      （负向核对：settle 去掉 home 那一段，旧提交往回推、推不动，报重派保护退出 1，这条红；home 不看 rdirty，第二半红）
OD="$T/od35"; git clone -q "$T/sp.git" "$OD" 2>/dev/null; git -C "$OD" checkout -q -b odw; mkdir -p "$OD/.factory" "$OD/_tmp/factory/od1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$OD/_tmp/factory/od1/brief.md"; BO="$DRH/fac/od35.git"
RUNJ "$OD" od1 "$OD" 60 调研 > "$T/o" 2>&1; a=$?; od0="$(git -C "$OD" rev-parse HEAD)"
git -C "$OD" commit -q --allow-empty -m 本机往前走; git -C "$OD" push -q "$BO" HEAD:refs/heads/odw
odold() { rm -rf "$DRH/fac/work/od1" "$DRH/fac/out/od1"; git clone -q "$BO" "$DRH/fac/work/od1" 2>/dev/null; git -C "$DRH/fac/work/od1" checkout -q -B odw "$od0"; mkdir -p "$DRH/fac/out/od1"; echo 1 > "$DRH/fac/out/od1/push.rc"; }
odold; RUNJ "$OD" od1 "$OD" 60 调研 > "$T/o2" 2>&1; b=$?; [ ! -e "$DRH/fac/work/od1" ]; c=$?
git -C "$OD" push -qf "$BO" HEAD:refs/heads/odw; odold; echo 没提交的 > "$DRH/fac/work/od1/left.txt"; RUNJ "$OD" od1 "$OD" 60 调研 > "$T/o3" 2>&1; d=$?; has "$(cat "$T/o3")" 重派保护 && [ -e "$DRH/fac/work/od1/left.txt" ]; e=$?
[ "$a$b$c$e" = 0000 ] && [ "$d" != 0 ]; r=$?; [ $r = 0 ] || { echo "--35a2 头轮=$a 旧目录再派=$b 收干净=$c 有没提交的拦=$d$e--"; tail -25 "$T/o2"; echo ----; tail -25 "$T/o3"; }
ok "35a2 远程留着早先那轮的旧目录、里面的提交早在本机：同名活照样派得出去；目录里有没提交的东西照样拦、不删" $r
rm -rf "$DRH/fac/work/od1" "$DRH/fac/out/od1" "$CF/leases"

# 35b. 本机变基过（主线前进、树不一样，逐个提交 patch-id 对得上）：当已拉回，派得出去（负向核对：same_work 只认树、不比 patch-id，这条红）
# 主线前进一个带内容的提交（临时索引造，不动工作树），本机分支变基上去：提交的树和远程的不一样了，改动还是那些
echo base-moved > "$T/base.txt"; bi="$(git -C "$SQ" hash-object -w "$T/base.txt")"; export GIT_INDEX_FILE="$T/sq35.idx"
git -C "$SQ" read-tree origin/main; git -C "$SQ" update-index --add --cacheinfo "100644,$bi,base.txt"; nb="$(git -C "$SQ" commit-tree "$(git -C "$SQ" write-tree)" -p origin/main -m 主线前进)"; unset GIT_INDEX_FILE
git -C "$SQ" update-ref refs/remotes/origin/main "$nb"; git -C "$SQ" rebase -q origin/main
mkb35 sq3; r3pre="$(git $BS rev-parse sqw 2>/dev/null)"; RUNJ "$SQ" sq3 "$SQ" 60 调研 > "$T/o3" 2>&1; a3=$?; r3="$(cat "$T/o3")"; w3="$(git -C "$SQ" rev-parse HEAD)"
[ "$a3" = 0 ] && has "$(cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null)" "当已拉回" && has "$(cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null)" "patch-id" && [ "$(git -C "$SQ" rev-parse "$s1^{tree}")" != "$(git -C "$SQ" rev-parse "HEAD~1^{tree}")" ] && [ -n "$r3pre" ] && [ "$(git -C "$SQ" rev-parse "refs/fac/sq3-$(git -C "$SQ" rev-parse --short "$r3pre")" 2>/dev/null)" = "$r3pre" ] && has "$(cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null)" "refs/fac/sq3-"; rc35b=$?
[ "$rc35b" = 0 ] || { echo "--35b a3=$a3 r3pre=$r3pre--"; head -40 "$T/o3"; cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null; }
ok "35b 本机变基过（树不一样、逐个提交 patch-id 对得上）：当已拉回，派得出去；远程的提交另存进本机 refs/fac/活名-短提交号" $rc35b

# 35c. 真有差异才拦：报出远程提交号、差的文件、比较命令、丢弃命令；提交留在 refs/fac/活名；被拦的新活不留占用，原来保留的照旧
#      （负向核对：比内容不比就放行，退出 0、不报重派保护，红；fac run 把被拦这轮的占用标保留，“不留占用”红）
oh="$(python3 - "$H" "$$" <<'PYO'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":1,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"oldheld","engine":"zcode","role":"作者","project":"sq35","place":"fh","place_type":"host","conn":"fh","group":""}
with placing.lease_lock(): p=placing.write_lease(row)
print(p)
PYO
)"; python3 "$H/scripts/placing.py" hold --path "$oh" --why 测试保留 --wt "$SQ" --tmo 60 --role 作者 >/dev/null 2>&1
git -C "$SQ" reset -q --hard origin/main; echo other > "$SQ/other.txt"; git -C "$SQ" add other.txt; git -C "$SQ" commit -qm 本机另改   # 和远程分叉、内容也不同
mkb35 sq4; RUNJ "$SQ" sq4 "$SQ" 60 调研 > "$T/o4" 2>&1; a4=$?; r4="$(cat "$T/o4")"
[ "$a4" != 0 ] && has "$r4" "重派保护：远程提交 $w3" && has "$r4" '内容也不同' && has "$r4" 'committed-sq1.txt' && has "$r4" 'committed-sq3.txt' && has "$r4" '比较：git -C' && has "$r4" 'fac health --drop sq4' && [ "$(git -C "$SQ" rev-parse refs/fac/sq4)" = "$w3" ] && [ "$(git $BS rev-parse sqw)" = "$w3" ] && has "$r4" '占用已释放' && [ -z "$(LEASE fh sq35 sq4 zcode)" ] && [ -n "$oh" ] && [ -e "$oh" ] && [ -s "$SQ/_tmp/factory/sq4/out-zcode/discard.env" ] && ! has "$r4" '或照抄'; rc35c=$?
[ "$rc35c" = 0 ] || { echo "--35c a4=$a4 oh=$oh--"; head -40 "$T/o4"; echo "[lease sq4] $(LEASE fh sq35 sq4 zcode)"; ls "$CF/leases" 2>&1 | head; }
ok "35c 真有差异才拦：报出远程提交号、差的文件、比较命令、丢弃命令；提交留在 refs/fac/活名；被拦的新活不留占用，原来保留的照旧" $rc35c

# 35d. 丢弃命令：本机没有引用就拒绝、远程不动；有引用才删远程分支，别的活的保留不动（负向核对：discard 不核本机引用，前半红；核了却不删远程分支，后半红）
git -C "$SQ" update-ref -d refs/fac/sq4; DROP "$SQ" sq4 > "$T/od" 2>&1; d1=$?; rd="$(cat "$T/od")"
[ "$d1" != 0 ] && has "$rd" '不丢' && [ "$(git $BS rev-parse sqw)" = "$w3" ]; rc35d1=$?
git -C "$SQ" update-ref refs/fac/sq4 "$w3"; DROP "$SQ" sq4 > "$T/od2" 2>&1; d2=$?; rd2="$(cat "$T/od2")"
! git $BS rev-parse -q --verify refs/heads/sqw >/dev/null 2>&1 && has "$rd2" '丢弃完成' && [ -e "$oh" ]; rc35d2=$?
[ "$rc35d1" = 0 ] && [ "$rc35d2" = 0 ]; rc35d=$?
[ "$rc35d" = 0 ] || { echo "--35d d1=$d1 d2=$d2--"; cat "$T/od"; echo ---; cat "$T/od2"; }
ok "35d 丢弃命令：本机没有引用就拒绝、远程不动；有引用才删远程分支（别的活的保留不动）" $rc35d

# 35e. 收尾时拦下（fac run 退出 73）：占用标保留、留下丢弃命令；丢弃后远程分支、远程工作目录、占用一起清
#      （负向核对：收尾拦下的不标保留，或 discard 不删远程工作目录、不释放占用，这条红）
# 收尾时拦下的那轮：占用标保留、给丢弃命令；丢弃后远程工作目录和占用一起清
touch "$DRH/slow"; mkb35 sq5
RUNJ "$SQ" sq5 "$SQ" 60 调研 > "$T/o5" 2>&1 & p5=$!
i=0; while [ ! -f "$DRH/fac/out/sq5/committed" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done
git -C "$SQ" commit -q --allow-empty -m 本机分叉
wait "$p5" 2>/dev/null; a5=$?; rm -f "$DRH/slow"; r5="$(cat "$T/o5")"; w5="$(git $BS rev-parse sqw 2>/dev/null)"
lh="$(LEASE fh sq35 sq5 zcode)"
[ "$a5" = 73 ] && has "$r5" '内容也不同' && [ -d "$DRH/fac/work/sq5" ] && has "$lh" 'held=True' && [ -s "$SQ/_tmp/factory/sq5/out-zcode/discard.env" ] && [ -n "$w5" ]; rc35e=$?
# 35j. discard 删以前重核远程（审查：只核分支头，没核远程工作目录）：工人还在跑、工作目录有没跟踪的东西、头本机没有（看不出是不是要丢的提交的祖先）、连不上——
#      各自拒绝、说清哪条，远程分支、工作目录、占用、丢弃记录都还在（负向核对：不核就删，这几条各自把远程分支或工作目录删掉，红）
RW5="$DRH/fac/work/sq5"; sleep 30 & sp=$!
printf '%s\n' "$sp" > "$DRH/fac/out/sq5/worker.pid"; DROP "$SQ" sq5 > "$T/oj" 2>&1; j1=$?; rm -f "$DRH/fac/out/sq5/worker.pid"; kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null
f5="$(git -C "$RW5" ls-files | head -1)"; echo edit >> "$RW5/$f5"; DROP "$SQ" sq5 > "$T/ojm" 2>&1; jm=$?; git -C "$RW5" reset -q --hard HEAD
echo left-behind > "$RW5/untracked.txt"; DROP "$SQ" sq5 > "$T/oj2" 2>&1; j2=$?; rm -f "$RW5/untracked.txt"
git -C "$RW5" commit -q --allow-empty -m 远程多出的提交; DROP "$SQ" sq5 > "$T/oj3" 2>&1; j3=$?
git -C "$RW5" push -q "$DRH/fac/sq35.git" HEAD:refs/heads/fac-extra; git -C "$SQ" fetch -q "$DRH/fac/sq35.git" refs/heads/fac-extra; git --git-dir="$DRH/fac/sq35.git" update-ref -d refs/heads/fac-extra
DROP "$SQ" sq5 > "$T/oj3b" 2>&1; j3b=$?; git -C "$RW5" reset -q --hard HEAD~1
touch "$DRH/down"; DROP "$SQ" sq5 > "$T/oj4" 2>&1; j4=$?; rm -f "$DRH/down"
[ "$j1" != 0 ] && has "$(cat "$T/oj")" '还在跑' && [ "$jm" != 0 ] && has "$(cat "$T/ojm")" '没提交' && [ "$j2" != 0 ] && has "$(cat "$T/oj2")" '没跟踪' && [ "$j3" != 0 ] && has "$(cat "$T/oj3")" '本机没有' && [ "$j3b" != 0 ] && has "$(cat "$T/oj3b")" '也不是它的祖先' && [ "$j4" != 0 ] && has "$(cat "$T/oj4")" '取不到远程分支' && [ -d "$RW5" ] && [ "$(git $BS rev-parse sqw)" = "$w5" ] && [ -e "$SQ/_tmp/factory/sq5/out-zcode/discard.env" ] && [ -n "$(LEASE fh sq35 sq5 zcode)" ]; rc35j=$?
[ "$rc35j" = 0 ] || { echo "--35j j=$j1/$jm/$j2/$j3/$j3b/$j4--"; cat "$T/oj" "$T/ojm" "$T/oj2" "$T/oj3" "$T/oj3b" "$T/oj4"; }
ok "35j 丢弃前重核远程：工人还在跑、有没提交的改动、有没跟踪的东西、头本机没有（看不出是不是祖先）、头不是要丢的提交也不是祖先、连不上，各自拒绝并说清哪条，远程分支、工作目录、占用、记录都还在" $rc35j
DROP "$SQ" sq5 > "$T/od5" 2>&1; d5=$?; rd5="$(cat "$T/od5")"
[ "$d5" = 0 ] && has "$rd5" '丢弃完成' && [ ! -d "$DRH/fac/work/sq5" ] && [ -z "$(LEASE fh sq35 sq5 zcode)" ] && ! git $BS rev-parse -q --verify refs/heads/sqw >/dev/null 2>&1; rc35f=$?
[ "$rc35e" = 0 ] && [ "$rc35f" = 0 ]; rc35e=$?
[ "$rc35e" = 0 ] || { echo "--35e a5=$a5 d5=$d5 lh=$lh--"; tail -30 "$T/o5"; echo ---; cat "$T/od5"; }
ok "35e 收尾时拦下：占用标保留、留下丢弃命令；丢弃后远程分支、远程工作目录、占用一起清" $rc35e

# 35i. 审查复现：fac health --drop ../../evil 把活名拼进路径、bash -c 执行读到的 discard.cmd（项目里一个文件的内容被执行了）。
#      现在记录只是数据、不执行：活名过 okjob、工人名只许字母数字下划线减号、文件解开软链接要在本项目 _tmp/factory/<活名>/out-<工人>/ 里、
#      键要白名单、值不带控制字符、活名工人要对得上、工作树是本项目登记的（负向核对：改回 bash -c 执行记录，前三条各自留下标记文件，红）
mkdir -p "$SQ/evil/out-x" "$T/elsewhere"; printf 'touch %s\n' "$T/evil1" > "$SQ/evil/out-x/discard.cmd"
DROP "$SQ" ../../evil > "$T/oi" 2>&1; i1=$?
DROP "$SQ" sq5 "zcode;touch $T/evil2" > "$T/oi2" 2>&1; i2=$?
P="$SQ/_tmp/factory/sqpoison/out-zcode"; mkdir -p "$P"
printf 'FAC_PLACE_CONN=fh\nFAC_JOB=sqpoison\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\nFAC_EVIL=$(touch %s)\n' "$SQ" "$w3" "$T/evil3" > "$P/discard.env"
DROP "$SQ" sqpoison > "$T/oi3" 2>&1; i3=$?
printf 'FAC_PLACE_CONN=fh\r\nFAC_JOB=sqpoison\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n' "$SQ" "$w3" > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi4" 2>&1; i4=$?
printf 'FAC_PLACE_CONN=fh\nFAC_JOB=otherjob\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n' "$SQ" "$w3" > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi5" 2>&1; i5=$?
REC='FAC_PLACE_CONN=fh\nFAC_JOB=sqpoison\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n'
printf "$REC" "$T" "$w3" > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi6" 2>&1; i6=$?
printf "$REC" "$SQ" "$w3" > "$T/elsewhere/discard.env"; mkdir -p "$SQ/_tmp/factory/sqsym"; ln -s "$T/elsewhere" "$SQ/_tmp/factory/sqsym/out-zcode"
DROP "$SQ" sqsym > "$T/oi7" 2>&1; i7=$?; rm -rf "$SQ/_tmp/factory/sqsym"
printf 'FAC_PLACE_CONN=fh\000\n' > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi8" 2>&1; i8=$?
printf "$REC" "$SQ" "$w3" > "$P/discard.env"; { printf 'FAC_PLACE_CONN=fh\n'; cat "$P/discard.env"; } > "$P/d2"; mv "$P/d2" "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi9" 2>&1; i9=$?
printf 'touch %s\n' "$T/evil9" > "$P/discard.cmd"; rm -f "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi10" 2>&1; i10=$?
[ "$i1" != 0 ] && has "$(cat "$T/oi")" '活名不对' && [ "$i2" != 0 ] && has "$(cat "$T/oi2")" '工人名不对' && [ "$i3" != 0 ] && has "$(cat "$T/oi3")" '不在白名单里' && [ "$i4" != 0 ] && has "$(cat "$T/oi4")" '控制字符' && [ "$i5" != 0 ] && has "$(cat "$T/oi5")" '对不上' && [ "$i6" != 0 ] && has "$(cat "$T/oi6")" '不是本项目登记的工作树' && [ "$i7" != 0 ] && has "$(cat "$T/oi7")" '解开软链接' && [ "$i8" != 0 ] && has "$(cat "$T/oi8")" 'NUL' && [ "$i9" != 0 ] && has "$(cat "$T/oi9")" '出现了两次' && [ "$i10" != 0 ] && has "$(cat "$T/oi10")" '没有可丢的' && [ ! -e "$T/evil1" ] && [ ! -e "$T/evil2" ] && [ ! -e "$T/evil3" ] && [ ! -e "$T/evil9" ] && ! git $BS rev-parse -q --verify refs/heads/sqw >/dev/null 2>&1; rc35i=$?
[ "$rc35i" = 0 ] || { echo "--35i i=$i1/$i2/$i3/$i4/$i5/$i6/$i7/$i8/$i9/$i10--"; for f in "$T"/oi*; do echo "[$f]"; cat "$f"; done; }
ok "35i fac health --drop 不执行记录：../../evil 被拒、坏工人名被拒、白名单外的键、控制字符、活名对不上、别处的工作树、软链接指到别处、NUL、重复的键各自拒绝，远程没动" $rc35i
rm -rf "$SQ/evil" "$SQ/_tmp/factory/sqpoison" "$T/elsewhere"

# 35f. 审查阻断的复现：远程两个相同 patch-id 的提交（重复块里各改一处）、本机只有一个。以前查清单不消耗，两份都放行，push -f 盖掉远程独有的改动。
#      现在远程每个提交要对上本机一份还没用过的：第二份没有，算对不上，拦；丢弃后重派得出去（负向核对：改回 grep 查清单，退出 0、远程分支头被换掉，红）
cat > "$EN/zcode" <<'EZD'
#!/usr/bin/env bash
cd "$1" || exit 2
j="$(basename "$(dirname "$3")")"
dup() { { printf 'top\ntop2\ntop3\ntop4\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$1"; printf 's1\ns2\ns3\ns4\ns5\ns6\ns7\ns8\ns9\ns10\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$2"; printf 'end\nend2\nend3\n'; } > dup.txt; }
case "$j" in
dq1) dup 'x = 1' 'x = 1'; git add dup.txt; git commit -qm 加文件; dup 'x = 3' 'x = 1'; git commit -qam 改第一块; dup 'x = 3' 'x = 3'; git commit -qam 改第二块 ;;
dm1) echo a > a.txt; git add a.txt; git commit -qm 加a; m="$(git commit-tree 'HEAD^{tree}' -p HEAD -p HEAD~1 -m 空合并)"; git reset -q --hard "$m" ;;
bh1) printf 'x\000y\000X' > bin.dat; git add bin.dat; git commit -qm 二进制 ;;
bh3) printf 'm\n' > mode.txt; git add mode.txt; git commit -qm 加; chmod +x mode.txt; git commit -qam 改权限 ;;
bh5) echo old > old.txt; git add old.txt; git commit -qm 加; git mv old.txt new.txt; git commit -qm 改名 ;;
esac
echo remote-worker-report > "$3/stdout.txt"
EZD
chmod +x "$EN/zcode"
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
DQ="$T/dq35"; git clone -q "$T/sp.git" "$DQ" 2>/dev/null; git -C "$DQ" checkout -q -b dqw; mkdir -p "$DQ/.factory"; DB="--git-dir=$DRH/fac/dq35.git"
mkdq() { mkdir -p "$DQ/_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$DQ/_tmp/factory/$1/brief.md"; }
dup35() { { printf 'top\ntop2\ntop3\ntop4\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$1"; printf 's1\ns2\ns3\ns4\ns5\ns6\ns7\ns8\ns9\ns10\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$2"; printf 'end\nend2\nend3\n'; } > "$DQ/dup.txt"; }
mkdq dq1; RUNJ "$DQ" dq1 "$DQ" 60 调研 > "$T/o" 2>&1; a1=$?; rq="$(git $DB rev-parse dqw 2>/dev/null)"   # 远程三份提交（加文件、改第一块、改第二块），都并进了本机
pid35() { git -C "$DQ" diff-tree -p --no-color "$1" | git patch-id --stable | cut -d' ' -f1; }
samepid() { [ "$(pid35 "$rq^")" = "$(pid35 "$rq")" ]; }   # 前提：改第一块、改第二块两份提交的 patch-id 一样，不一样这条用例没考到东西
git -C "$DQ" reset -q --hard origin/main; dup35 'x = 1' 'x = 1'; git -C "$DQ" add dup.txt; git -C "$DQ" commit -qm 本机加文件; dup35 'x = 3' 'x = 1'; git -C "$DQ" commit -qam 本机改第一块; lq="$(git -C "$DQ" rev-parse HEAD)"   # 本机只留前两份
mkdq dq2; RUNJ "$DQ" dq2 "$DQ" 60 调研 > "$T/o6" 2>&1; a6=$?; r6="$(cat "$T/o6")"
[ "$a1" = 0 ] && samepid && [ "$a6" != 0 ] && [ "$a6" != 75 ] && has "$r6" "重派保护：远程提交 $rq" && has "$r6" '内容也不同' && has "$r6" 'dup.txt' && [ "$(git $DB rev-parse dqw)" = "$rq" ] && [ "$(git -C "$DQ" rev-parse HEAD)" = "$lq" ] && [ "$(git -C "$DQ" rev-parse refs/fac/dq2)" = "$rq" ] && ! git -C "$DQ" rev-parse -q --verify "refs/fac/dq2-$(git -C "$DQ" rev-parse --short "$rq")" >/dev/null 2>&1 && [ -s "$DQ/_tmp/factory/dq2/out-zcode/discard.env" ]; rc35f=$?
[ "$rc35f" = 0 ] || { samepid; sp=$?; echo "--35f a1=$a1 a6=$a6 samepid=$sp pidrq=$(pid35 "$rq") pidrqp=$(pid35 "$rq^")--"; head -40 "$T/o6"; }
ok "35f 远程两个相同 patch-id 的提交（重复块里各改一处）、本机只有一个：算对不上，拦下、不被 -f 盖掉；提交留在本机 refs/fac/活名，留下丢弃记录" $rc35f
DROP "$DQ" dq2 > "$T/od6" 2>&1; d6=$?; gone6=0; git $DB rev-parse -q --verify refs/heads/dqw >/dev/null 2>&1 || gone6=1
mkdq dq3; RUNJ "$DQ" dq3 "$DQ" 60 调研 > "$T/o7" 2>&1; a7=$?
[ "$d6" = 0 ] && has "$(cat "$T/od6")" '丢弃完成' && [ "$gone6" = 1 ] && [ "$a7" = 0 ] && [ "$(git $DB rev-parse dqw 2>/dev/null)" = "$lq" ] && [ ! -d "$DRH/fac/work/dq3" ]; rc35f2=$?
[ "$rc35f2" = 0 ] || { echo "--35f2 d6=$d6 gone6=$gone6 a7=$a7--"; cat "$T/od6"; head -40 "$T/o7"; }
ok "35f2 丢掉以后同名分支重派得出去：远程分支头就是本机的头，远程工作目录收尾后删掉" $rc35f2

# 35g. 远程带着合并提交（哪怕是空的：合并已经合过的分支）：一律算对不上，不放行（负向核对：空合并当没带改动跳过，放行、push -f 盖掉，红）
git $DB update-ref -d refs/heads/dqw; git -C "$DQ" reset -q --hard origin/main
mkdq dm1; RUNJ "$DQ" dm1 "$DQ" 60 调研 > "$T/o8" 2>&1; a8=$?; rm1="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; echo a > "$DQ/a.txt"; git -C "$DQ" add a.txt; GIT_COMMITTER_DATE='2026-01-02T00:00:00Z' git -C "$DQ" commit -qm 加a --date='2026-01-02T00:00:00Z'; lm="$(git -C "$DQ" rev-parse HEAD)"   # 本机只有加a那一份，没有那个合并
mkdq dm2; RUNJ "$DQ" dm2 "$DQ" 60 调研 > "$T/o9" 2>&1; a9=$?; r9="$(cat "$T/o9")"
[ "$a8" = 0 ] && [ "$a9" != 0 ] && [ "$a9" != 75 ] && has "$r9" "重派保护：远程提交 $rm1" && has "$r9" '内容也不同' && [ "$(git $DB rev-parse dqw)" = "$rm1" ] && [ "$(git -C "$DQ" rev-parse HEAD)" = "$lm" ]; rc35g=$?
[ "$rc35g" = 0 ] || { echo "--35g a8=$a8 a9=$a9--"; head -40 "$T/o9"; }
ok "35g 远程带着合并提交（空的也算）：算对不上，拦下、不被 -f 盖掉" $rc35g
DROP "$DQ" dm2 > "$T/od9" 2>&1; d9=$?
[ "$d9" = 0 ] && has "$(cat "$T/od9")" '丢弃完成' && [ -z "$(LEASE fh dq35 dm2 zcode)" ]; rc35g2=$?
ok "35g2 丢弃合并那份：丢弃完成、占用不留" $rc35g2

# 35h. 二进制、改权限、改名也要进比对：内容指纹另外带改动的路径/前后权限/增删改和二进制前后内容号，光凭 patch-id 不算对得上
#      （负向核对：pid_sig 只留 patch-id 时，同路径同大小二进制、纯改权限、改名各自当对不上这条红）
git -C "$DQ" reset -q --hard origin/main
mkdq bh1; RUNJ "$DQ" bh1 "$DQ" 60 调研 > "$T/oh1" 2>&1; h1=$?; rb="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; printf 'x\000y\000Y' > "$DQ/bin.dat"; git -C "$DQ" add bin.dat; git -C "$DQ" commit -qm 本机二进制; lb="$(git -C "$DQ" rev-parse HEAD)"
mkdq bh2; RUNJ "$DQ" bh2 "$DQ" 60 调研 > "$T/oh2" 2>&1; h2=$?; rh2="$(cat "$T/oh2")"; rb2="$(git $DB rev-parse dqw 2>/dev/null)"; lb2="$(git -C "$DQ" rev-parse HEAD)"
DROP "$DQ" bh2 >/dev/null 2>&1
git -C "$DQ" reset -q --hard origin/main
mkdq bh3; RUNJ "$DQ" bh3 "$DQ" 60 调研 > "$T/oh3" 2>&1; h3=$?; rmode="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; printf 'm\n' > "$DQ/mode.txt"; git -C "$DQ" add mode.txt; git -C "$DQ" commit -qm 本机加; lmode="$(git -C "$DQ" rev-parse HEAD)"
mkdq bh4; RUNJ "$DQ" bh4 "$DQ" 60 调研 > "$T/oh4" 2>&1; h4=$?; rh4="$(cat "$T/oh4")"; rm2="$(git $DB rev-parse dqw 2>/dev/null)"; lm2="$(git -C "$DQ" rev-parse HEAD)"
DROP "$DQ" bh4 >/dev/null 2>&1
git -C "$DQ" reset -q --hard origin/main
mkdq bh5; RUNJ "$DQ" bh5 "$DQ" 60 调研 > "$T/oh5" 2>&1; h5=$?; rren="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; echo old > "$DQ/old.txt"; git -C "$DQ" add old.txt; git -C "$DQ" commit -qm 本机加; lren="$(git -C "$DQ" rev-parse HEAD)"
mkdq bh6; RUNJ "$DQ" bh6 "$DQ" 60 调研 > "$T/oh6" 2>&1; h6=$?; rh6="$(cat "$T/oh6")"; rr2="$(git $DB rev-parse dqw 2>/dev/null)"; lr2="$(git -C "$DQ" rev-parse HEAD)"
DROP "$DQ" bh6 >/dev/null 2>&1
[ "$h1" = 0 ] && [ "$h2" != 0 ] && [ "$h2" != 75 ] && has "$rh2" '内容也不同' && [ "$rb2" = "$rb" ] && [ "$lb2" = "$lb" ] && [ "$h3" = 0 ] && [ "$h4" != 0 ] && has "$rh4" '内容也不同' && [ "$rm2" = "$rmode" ] && [ "$lm2" = "$lmode" ] && [ "$h5" = 0 ] && [ "$h6" != 0 ] && has "$rh6" '内容也不同' && [ "$rr2" = "$rren" ] && [ "$lr2" = "$lren" ]; rc35h=$?
[ "$rc35h" = 0 ] || { echo "--35h h=$h1/$h2/$h3/$h4/$h5/$h6 rb=[$rb/$rb2] rmode=[$rmode/$rm2] rren=[$rren/$rr2]--"; head -30 "$T/oh2" "$T/oh4" "$T/oh6"; }
ok "35h 二进制、改权限、改名：内容对不上算对不上，拦下不被 -f 盖掉" $rc35h
# 35k. 合成功以后收掉只剩文件的占用：作者活在远程交了提交，本机分支分叉拉不回来（占用标 held、idle，护着远程目录）；主幕僚把内容捡回来、合进主线以后，
#      远程那份提交还在本机 refs/fac/活名、对得上丢弃记录，fac land 就走 fac health --drop 收掉：占用没了、远程目录没了、refs/fac/活名 还在。
#      提交对不上的不收；连不上时合并照样成功、留着并说清怎么收（负向核对：land 里不调 land_held，占用和远程目录都还在，红）
LND() { (cd "$SQ" && FAC_FACTORY_MISMATCH=自检 FAC_HOST="${NOHOST:-fh}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" land "$1" 标题 "$T/lhbody"); }
LH="$SQ/_tmp/wt-lh"; git -C "$SQ" worktree add -q -b factory/lh "$LH" origin/main; mkb35 lh
# 假工人换成会提交、提交完等一会儿的那种：前面 35h 把 $EN/zcode 换掉了，不换回来工人不提交，分叉造不出来
cat > "$EN/zcode" <<'EZLH'
#!/usr/bin/env bash
cd "$1" || exit 2
echo change-lh > committed-lh.txt; git add committed-lh.txt; git commit -qm "工人提交 lh"
echo remote-worker-report > "$3/stdout.txt"; touch "$(dirname "$3")/committed"; sleep 10; exit 0
EZLH
chmod +x "$EN/zcode"
RUNJ "$SQ" lh _tmp/wt-lh 60 调研 > "$T/ok1" 2>&1 & pk=$!
i=0; while [ ! -f "$DRH/fac/out/lh/committed" ] && [ $i -lt 1500 ]; do sleep 0.1; i=$((i+1)); done   # 等到工人在远程落了提交再叫本机分叉；机器慢时派活走到工人要几十秒，上限照那次派活自己的时限（150 秒）
git -C "$LH" commit -q --allow-empty -m 本机分叉; wait "$pk" 2>/dev/null; k1=$?
wl="$(git -C "$SQ" rev-parse -q --verify refs/fac/lh 2>/dev/null)"; lhf="$(LEASE fh sq35 lh zcode)"
idle="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("idle"))' "${lhf%% *}" 2>/dev/null)"
# 合并要的：项目自己的远端（不动别的用例的裸仓库）、没有 CI 的项目要的全量检查和 land 脚本。派活以后才写：项目配置闸派活时也在看 .factory
git init -q --bare "$T/lho.git"; git -C "$SQ" push -q "$T/lho.git" refs/remotes/origin/main:refs/heads/main; git -C "$SQ" remote set-url origin "$T/lho.git"; git -C "$SQ" fetch -q origin
printf 'FAC_CHECK=true\n' > "$SQ/.factory/config"; printf '#!/usr/bin/env bash\ngit -C "$1" push -q origin "HEAD:main"\n' > "$SQ/.factory/land"; chmod +x "$SQ/.factory/land"
mkdir -p "$SQ/_tmp/factory"; date +%s > "$SQ/_tmp/factory/last-sweep"; printf '正文\n' > "$T/lhbody"
git -C "$LH" cherry-pick "refs/fac/lh" >/dev/null 2>&1; (cd "$SQ" && bash "$F" receipt _tmp/wt-lh --user 看过 >/dev/null 2>&1); kdw=0; [ -d "$DRH/fac/work/lh" ] && kdw=1
LND _tmp/wt-lh > "$T/ok2" 2>&1; k2=$?; rk2="$(cat "$T/ok2")"
[ "$k1" = 73 ] && [ -n "$wl" ] && has "$lhf" 'held=True' && [ "$idle" = True ] && [ "$kdw" = 1 ] && [ "$k2" = 0 ] && has "$rk2" '顺手收掉只剩文件的占用：lh（zcode）' && [ -z "$(LEASE fh sq35 lh zcode)" ] && [ ! -d "$DRH/fac/work/lh" ] && [ "$(git -C "$SQ" rev-parse refs/fac/lh)" = "$wl" ] && ! git --git-dir="$DRH/fac/sq35.git" rev-parse -q --verify refs/heads/factory/lh >/dev/null 2>&1; rk35k1=$?
# 手造一条只剩文件的占用和丢弃记录：lhmk <活名> <丢弃记录里写的提交号>。工作树在 factory/<活名> 上，带一个提交和用户原话的回执，合得进去
lhmk() { local w="$SQ/_tmp/wt-$1" lf; git -C "$SQ" worktree add -q -b "factory/$1" "$w" origin/main; echo "$1" > "$w/$1"; git -C "$w" add -A; git -C "$w" commit -qm "$1"
  mkdir -p "$SQ/_tmp/factory/$1/out-zcode"; printf 'FAC_PLACE_CONN=fh\nFAC_JOB=%s\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n' "$1" "$w" "$2" > "$SQ/_tmp/factory/$1/out-zcode/discard.env"
  (cd "$SQ" && bash "$F" receipt "_tmp/wt-$1" --user 看过 >/dev/null 2>&1)
  lf="$(python3 - "$H" "$1" <<'PYLH'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing
with placing.lease_lock(): print(placing.write_lease({"kind":"worker","cpu":1,"mem":1,"pid":999999999,"proc_start":"","ts":time.time()-600,"remote_pid":"","job":sys.argv[2],"engine":"zcode","role":"作者","project":"sq35","place":"fh","place_type":"host","conn":"fh","group":""}))
PYLH
)"
  python3 "$H/scripts/placing.py" hold --path "$lf" --why 测试保留 --idle --wt "$w" --tmo 60 --role 作者 >/dev/null 2>&1; echo "$lf"; }
lhmk lh2 "$(git -C "$SQ" rev-parse origin/main)"; LND _tmp/wt-lh2 > "$T/ok3" 2>&1; k3=$?; rk3="$(cat "$T/ok3")"; l2="$(LEASE fh sq35 lh2 zcode)"
[ "$k3" = 0 ] && has "$rk3" '对不上，远程没动' && [ -n "$l2" ]; rk35k2=$?
o3="$(git -C "$SQ" rev-parse origin/main)"; lhmk lh3 "$o3"; git -C "$SQ" update-ref refs/fac/lh3 "$o3"   # 对得上，可这时连不上
touch "$DRH/down"; LND _tmp/wt-lh3 > "$T/ok4" 2>&1; k4=$?; rm -f "$DRH/down"; rk4="$(cat "$T/ok4")"; l3="$(LEASE fh sq35 lh3 zcode)"
[ "$k4" = 0 ] && has "$rk4" '没收掉' && has "$rk4" '以后 fac health --drop 会拒绝' && [ -n "$l3" ] && [ "$(git -C "$SQ" rev-parse refs/fac/lh3)" = "$o3" ]; rk35k3=$?
python3 "$H/scripts/placing.py" release --path "${l2%% *}" >/dev/null 2>&1; python3 "$H/scripts/placing.py" release --path "${l3%% *}" >/dev/null 2>&1
[ "$rk35k1$rk35k2$rk35k3" = 000 ]; rc35k=$?
[ "$rc35k" = 0 ] || { echo "--35k ${rk35k1}${rk35k2}${rk35k3} k=$k1/$k2/$k3/$k4 wl=$wl idle=$idle lhf=[$lhf]--"; tail -n 12 "$T/ok1" "$T/ok2" "$T/ok3" "$T/ok4"; }
ok "35k 合成功以后收掉只剩文件的占用：占用没了、远程目录没了、refs/fac/活名 还在；提交对不上的不收；连不上时合并照样成功、留着并说清怎么收" $rc35k
python3 "$H/scripts/placing.py" release --path "$oh" >/dev/null 2>&1
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; cp "$EN/engb" "$EN/zcode"; chmod +x "$EN/zcode"; cd "$SP"

# 28. rc=0 也把“不能快进留在 refs/fac”打出来：fac 退出打印段读 driver-pull.log（负向核对：删掉就红）
grep -q '不能快进' "$H/scripts/fac"; ok "rc=0 也把不能快进留在 refs/fac 打出来" $?


# 31. 验收证据一律写工作树 _tmp/evidence（相对路径），远端真走 push/start/pull 拉回本机；任务书头部不出现主控机绝对路径。
#     负向核对真做：把 scripts/fac 副本改回写主控机绝对路径，同一条相对路径检查红
newacc() { local n="$1"; git worktree add -q "_tmp/wt-$n" -b "factory/$n" 2>/dev/null || git worktree add -q "_tmp/wt-$n" -b "factory/$n"; mkdir -p "_tmp/wt-$n/.agents/skills"; cp -r "$T/r/.agents/skills/verify-x" "_tmp/wt-$n/.agents/skills/"; echo "$n" > "_tmp/wt-$n/a-$n.txt"; git -C "_tmp/wt-$n" add -A; git -C "_tmp/wt-$n" commit -qm "$n"; }
evbrief() { mkdir -p "_tmp/factory/$1"; printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > "_tmp/factory/$1/brief.md"; }
EVACC() { local job="$1" wt="$2" fac="${3:-$F}"; DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' bash "$fac" accept "$job" zcode "$wt" 60 > "$T/o$job" 2>&1; }
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
cat > "$EN/zcode" <<'EZW1'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
cp "$2" "$3/got.md"; mkdir -p "$1/_tmp/evidence"
echo 截图 > "$1/_tmp/evidence/1.txt"
printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW1
chmod +x "$EN/zcode"
newacc ae1; evbrief ev1; EVACC ev1 _tmp/wt-ae1; a=$?; ev="$(ls -td _tmp/factory/ev1/evidence-* | head -1)"
hdr="$(sed -n 's/^证据目录：//p' _tmp/factory/ev1/out-zcode/got.md | head -1)"
[ "$a" = 0 ] && has "$(cat "$T/oev1")" '== 验收 ev1：VERIFIED' && [ "$hdr" = '_tmp/evidence/' ] && ! grep -q "^证据目录：/" _tmp/factory/ev1/out-zcode/got.md && [ -s "$ev/verdict" ] && [ -f "$ev/1.txt" ]; rc31=$?
[ "$rc31" = 0 ] || { echo "--31 fac=$a hdr=$hdr ev=$ev--"; cat "$T/oev1"; ls -la "$ev" 2>&1; }
ok "远端验收：任务书头部只写工作树的相对路径 _tmp/evidence/，不出现主控机绝对路径；远端 verdict 和证据随 pull 带回本机，结论 VERIFIED" $rc31
# 负向核对真做：改回写主控机绝对路径，同一条检查要红
MUT="$T/facmut"; mkdir -p "$MUT"; cp -R "$H/scripts" "$H/assets" "$H/references" "$H/agents" "$H/fac" "$MUT/"
python3 - "$MUT/scripts/fac" <<'PYMUT'
import sys
p=sys.argv[1]; s=open(p,encoding='utf-8').read()
old="printf '证据目录：_tmp/evidence/\\nverdict、must-real.txt 和证据都放这里（相对工作树的路径，不要写主控机绝对路径）。\\n'"
new="printf '证据目录：%s/_tmp/evidence/\\nverdict、must-real.txt 和证据都放这里。\\n' \"$ROOT\""
assert old in s
open(p,'w',encoding='utf-8').write(s.replace(old,new))
PYMUT
newacc ae1m; evbrief ev1m; EVACC ev1m _tmp/wt-ae1m "$MUT/fac"; a=$?; hdrm="$(sed -n 's/^证据目录：//p' _tmp/factory/ev1m/out-zcode/got.md | head -1)"
[ "$hdrm" != '_tmp/evidence/' ] && grep -q "^证据目录：/" _tmp/factory/ev1m/out-zcode/got.md; rc31n=$?
[ "$rc31n" = 0 ] || { echo "--31负向 a=$a hdrm=$hdrm--"; cat "$T/oev1m" 2>/dev/null; }
ok "负向核对：把证据目录改回写主控机绝对路径，任务书头部相对路径用例红（${hdrm}）" $rc31n
rm -rf "$MUT"

# 32. 派验收前清掉验收工作树的 _tmp/evidence，远端那份也不带着上一轮的（含被分支跟踪的旧 evidence 文件）
newacc ae2; mkdir -p "_tmp/wt-ae2/_tmp/evidence"; echo 上一轮 > "_tmp/wt-ae2/_tmp/evidence/old.txt"; git -C _tmp/wt-ae2 add -f _tmp/evidence/old.txt; git -C _tmp/wt-ae2 commit -qm 上一轮证据
evbrief ev2
cat > "$EN/zcode" <<'EZW2'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
cp "$2" "$3/got.md"; [ -e "$1/_tmp/evidence/old.txt" ] && echo old-present > "$3/old-check.txt"
mkdir -p "$1/_tmp/evidence"; echo 新的 > "$1/_tmp/evidence/new.txt"
printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW2
chmod +x "$EN/zcode"; EVACC ev2 _tmp/wt-ae2; a=$?; ev="$(ls -td _tmp/factory/ev2/evidence-* | head -1)"
[ "$a" = 0 ] && ! grep -q '验收人动过' "$T/oev2" && [ ! -e _tmp/factory/ev2/out-zcode/old-check.txt ] && [ ! -e "$ev/old.txt" ] && [ -f "$ev/new.txt" ] && has "$(cat "$T/oev2")" '== 验收 ev2：VERIFIED'; rc32=$?
[ "$rc32" = 0 ] || { echo "--32 a=$a--"; cat "$T/oev2"; ls -la "$ev" 2>&1; cat _tmp/factory/ev2/out-zcode/old-check.txt 2>&1; }
ok "派验收前清掉验收工作树和远端的 _tmp/evidence，上一轮留下的不混进来" $rc32
# 32b. 验收人改了产品文件、加了新文件：本机、远程都要报出来，证据目录里的不报（负向核对：排除证据目录的写法 git 不认，一条也报不出来，红。2026-12-15 验收 e1a 抓到的）
cat > "$EN/zcode" <<'EZW2B'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; for f in "$1"/a-*.txt; do echo 动了 >> "$f"; done; echo x > "$1/product-new.txt"
mkdir -p "$1/_tmp/evidence"; echo 新的 > "$1/_tmp/evidence/new.txt"; printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW2B
chmod +x "$EN/zcode"; newacc ae2b; w2=""; for j in ev2r ev2l; do evbrief $j; if [ $j = ev2r ]; then EVACC $j _tmp/wt-ae2b; else rm -rf "$CF/probe" "$CF/leases"; FAC_LOCAL_RUN=on FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' PATH="$PB:$PATH" bash "$F" accept $j zcode _tmp/wt-ae2b 60 > "$T/o$j" 2>&1; fi
  n2="$(sed -n '/^验收人动过这些文件/,/^==/p' "$T/o$j")"; has "$n2" a-ae2b.txt && has "$n2" product-new.txt && ! has "$n2" _tmp/evidence && ! has "$(cat "$T/o$j")" 'fatal:' || w2="$w2 $j"; done
[ -z "$w2" ]; r=$?; [ $r = 0 ] || { echo "--32b$w2--"; tail -12 "$T/oev2r"; tail -12 "$T/oev2l"; }
ok "验收人动了产品文件、加了新文件：本机、远程都报出来，证据目录里的不报" $r

# 33. 证据没拉回：写明哪台、失败原因、怎么再取一次，真的再取一次再下结论；没拉回不算工人没验完（退出码用工人的 0、记环境失败）
cat > "$EN/zcode" <<'EZW3'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
mkdir -p "$1/_tmp/evidence"; echo 截图 > "$1/_tmp/evidence/1.txt"
printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW3
chmod +x "$EN/zcode"; newacc ae3; evbrief ev3; echo 6 > "$T/evcut"
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' RSYNC_CUT='fac/work/ev3/_tmp/evidence/='"$T/evcut" bash "$F" accept ev3 zcode _tmp/wt-ae3 60 > "$T/oev3" 2>&1; a=$?
line3="$(grep '== 验收 ev3：' "$T/oev3")"; cmd3="$(printf '%s\n' "$line3" | sed 's/.*怎么再取一次：//')"
rrc3="$(cut -f5 _tmp/factory/ev3/accept.tsv)"; env3="$(LC_ALL=C awk -F'\t' '$3=="factory-ae3"{v=$6}END{print v}' _tmp/factory/accepts.tsv)"
[ "$a" = 1 ] && has "$line3" '== 验收 ev3：INCONCLUSIVE' && has "$line3" '证据没拉回' && has "$line3" 'fh' && has "$line3" '远程证据没取回本机' && has "$line3" '怎么再取一次' && has "$line3" 'remote.sh' && ! has "$line3" '没找到 verdict' && ! has "$line3" '拉回来了但没有' && [ "$rrc3" = 0 ] && [ "$env3" = 环境失败 ] && [ "$(cat "$T/evcut")" = 0 ]; rc33=$?
[ "$rc33" = 0 ] || { echo "--33 a=$a rrc=$rrc3 env=$env3 cut=$(cat "$T/evcut")--"; cat "$T/oev3"; cat _tmp/factory/ev3/accept.tsv 2>&1; }
ok "证据没拉回：写明哪台 fh、失败原因、怎么再取一次，并真的再取一次再下结论；不算工人没验完（验收记工人退出码 0，环境失败）" $rc33
# 照输出里的“怎么再取一次”真跑一次，证据和 verdict 取回来
eval "DRIVER_REMOTE_HOME=\$DRH PATH=\$PB:\$PATH $cmd3" > "$T/ev3rec" 2>&1; r3=$?; evw="_tmp/wt-acc-ev3/_tmp/evidence"
[ "$r3" = 0 ] && [ -s "$evw/verdict" ] && [ -f "$evw/1.txt" ]; rc33b=$?
[ "$rc33b" = 0 ] || { echo "--33b rc=$r3 cmd=$cmd3--"; cat "$T/ev3rec"; ls -la "$evw" 2>&1; }
ok "按“怎么再取一次”的命令照抄执行能把证据和 verdict 拉回来" $rc33b

# 34. 拉回来了但没有这一轮的 verdict（证据文件有，verdict 没有）：和“证据没拉回”“verdict 轮次不对”分开说
cat > "$EN/zcode" <<'EZW4'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/evidence"; echo 截图 > "$1/_tmp/evidence/pic.txt"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW4
chmod +x "$EN/zcode"; newacc ae4; evbrief ev4; EVACC ev4 _tmp/wt-ae4; a=$?; ev="$(ls -td _tmp/factory/ev4/evidence-* | head -1)"
line4="$(grep '== 验收 ev4：' "$T/oev4")"
[ "$a" = 1 ] && has "$line4" '== 验收 ev4：INCONCLUSIVE' && has "$line4" '拉回来了但没有这一轮的 verdict' && ! has "$line4" '证据没拉回' && [ "$(cut -f7 _tmp/factory/ev4/accept.tsv)" = 1 ] && [ -f "$ev/pic.txt" ]; rc34=$?
[ "$rc34" = 0 ] || { echo "--34 a=$a--"; cat "$T/oev4"; ls -la "$ev" 2>&1; cat _tmp/factory/ev4/accept.tsv 2>&1; }
ok "拉回来了但没有这一轮的 verdict：有证据文件、没有 verdict，记 INCONCLUSIVE 并这么说明" $rc34

# 35. verdict 有但轮次不对：和“拉回来了但没有这一轮的 verdict”分开说
cat > "$EN/zcode" <<'EZW5'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/evidence"; echo 截图 > "$1/_tmp/evidence/1.txt"
printf 'VERIFIED\n轮次：r0-别的轮\n体检：0\n' > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW5
chmod +x "$EN/zcode"; newacc ae5; evbrief ev5; EVACC ev5 _tmp/wt-ae5; a=$?; line5="$(grep '== 验收 ev5：' "$T/oev5")"
[ "$a" = 1 ] && has "$line5" '== 验收 ev5：INCONCLUSIVE' && has "$line5" 'verdict 轮次不对' && has "$line5" '没带这一轮的令牌' && ! has "$line5" '拉回来了但没有' && ! has "$line5" '证据没拉回'; rc35=$?
[ "$rc35" = 0 ] || { echo "--35 a=$a--"; cat "$T/oev5"; }
ok "verdict 有但轮次不对：记 INCONCLUSIVE，写明轮次不对（不是“没找到 verdict”）" $rc35

# 36. 工人退出 0、证据 0 份、场所不是本机：驱动有 pull 就再调一次 pull 再数；插件没带回来算证据没拉回
mkdir -p "$XF/evplug"; : > "$T/evpluglog"
printf 'order.worker=0\norder.light=0\npolicy=ev-ok\nrepo=ev-ok\naccount_cap=no\n' > "$XF/evplug/meta"
cat > "$XF/evplug/driver" <<'EVP'
#!/usr/bin/env bash
echo "$1" >> "${EVPLUG_LOG:?}"
case "${1:-}" in
  probe) echo "FACPROBE1 type=evplug os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.zcode=yes" ;;
  start) echo started ;;
  poll) echo "done rc=0" ;;
  pull) echo evplug-report > "${FAC_OUT:?}/stdout.txt" ;;
  capabilities) echo destroy-split ;;
  destroy) exit 0 ;;
esac
exit 0
EVP
chmod +x "$XF/evplug/driver"
printf 'ep evplug sess\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; printf 'ev-ok=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
newacc ae6; evbrief ev6
EVPLUG_LOG="$T/evpluglog" PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=ep FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' bash "$F" accept ev6 zcode _tmp/wt-ae6 60 > "$T/oev6" 2>&1; a=$?
line6="$(grep '== 验收 ev6：' "$T/oev6")"; npull="$(grep -c '^pull' "$T/evpluglog")"
[ "$a" = 1 ] && [ "$npull" = 2 ] && has "$line6" '== 验收 ev6：INCONCLUSIVE' && has "$line6" '证据没拉回' && has "$line6" '场所插件没带回来' && has "$line6" '怎么再取一次'; rc36=$?
[ "$rc36" = 0 ] || { echo "--36 a=$a pull=$npull--"; cat "$T/oev6"; cat "$T/evpluglog"; }
ok "工人退出 0、证据 0 份、场所不是本机：驱动有 pull 就再调一次再数（pull 调了 2 次）；插件没带回来算“证据没拉回：场所插件没带回来”" $rc36
rm -rf "$XF/evplug"; printf 'fh host fh\n' > "$CF/places"; : > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"

# 37. 额度恢复后接着跑（FAC_RESUME，同一轮）：干到一半的证据不清，本机、远程都接得上；新的一轮照清
#     （负向核对：清之前不看 FAC_RESUME，本机那条红；push 不带 evidence-prev，远程那条红）
cat > "$EN/zcode" <<'EZW7'
#!/usr/bin/env bash
if [ -f "$1/_tmp/evidence/half.txt" ]; then echo 接上了 > "$3/half.txt"; else echo 没有 > "$3/half.txt"; fi
mkdir -p "$1/_tmp/evidence" "$1/_tmp/out"; echo 后半 > "$1/_tmp/evidence/rest.txt"; echo 方案 > "$1/_tmp/out/plan.md"
echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW7
chmod +x "$EN/zcode"; newacc ae7; evbrief ev7; mkdir -p _tmp/wt-ae7/_tmp/evidence
ev7() { rm -rf "$CF/probe" "$CF/leases"; echo 前半 > _tmp/wt-ae7/_tmp/evidence/half.txt; env "$@" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run zcode ev7 _tmp/wt-ae7 60 验收 > "$T/oev7" 2>&1; cat _tmp/factory/ev7/out-zcode/half.txt 2>/dev/null; }
h1="$(ev7 FAC_LOCAL_RUN=on FAC_RESUME=1 FAC_ROUND=r1-fixed)"; h2="$(ev7 FAC_HOST=fh FAC_RESUME=1 FAC_ROUND=r1-fixed)"; o2="$(cat "$T/oev7")"
[ -f _tmp/wt-ae7/_tmp/evidence/half.txt ] && [ -f _tmp/wt-ae7/_tmp/evidence/rest.txt ]; e7=$?
h3="$(ev7 FAC_LOCAL_RUN=on)"; h4="$(ev7 FAC_HOST=fh)"
[ "$h1$h2$h3$h4" = 接上了接上了没有没有 ] && [ "$e7" = 0 ]; rc37=$?; [ "$rc37" = 0 ] || { echo "--37 本机续=$h1 远程续=$h2 本机新=$h3 远程新=$h4 拉回=$e7--"; printf '%s\n' "$o2" | tail -8; tail -5 "$T/oev7"; }
ok "额度恢复后接着跑的验收：干到一半的证据本机、远程都还在，跑完两段一起拉回；新的一轮照清" $rc37
# 远程工人写在 _tmp/out/ 的文档跟着拉回来（负向核对：pull 不取 _tmp/out，红。2026-12-15 一份方案就这么丢的）
[ "$(cat _tmp/factory/ev7/out-zcode/deliver/plan.md 2>/dev/null)" = 方案 ] && has "$(cat "$T/oev7")" '交付物（工人写在 _tmp/out/ 的）'; ok "远程工人写在 _tmp/out/ 的文档拉回 out 目录的 deliver/，fac run 说在哪" $?

# 38. _tmp 是软链接就不派，别处的文件一个不动（负向核对：tmp_real 空着，别处的 KEEP 没了、被盖掉，红）：工作树里是的（验收）、提交进分支的（哪个角色都不派）；
#     干到一半被换成软链接的，拉回时不写过去，算拉回失败、远程留着
mkdir -p "$T/victim/evidence"; echo KEEP > "$T/victim/evidence/1.txt"; newacc ae8; evbrief ev8; rm -rf _tmp/wt-ae8/_tmp; ln -s "$T/victim" _tmp/wt-ae8/_tmp
REV() { rm -rf "$CF/probe" "$CF/leases"; env "${@:4}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run zcode "$1" "_tmp/wt-$2" 60 "$3" > "$T/oev8" 2>&1; }
w8=""; for h in FAC_LOCAL_RUN=on FAC_HOST=fh; do REV ev8 ae8 验收 $h; [ $? != 0 ] && has "$(cat "$T/oev8")" '_tmp 是软链接' || w8="$w8 验收$h"; done
git -C _tmp/wt-ae8 add -f _tmp; git -C _tmp/wt-ae8 commit -qm 软链接进了分支
REV ev8 ae8 调研 FAC_HOST=fh; [ $? != 0 ] && has "$(cat "$T/oev8")" '分支里的 _tmp 是软链接' || w8="$w8 进分支"
cat > "$EN/zcode" <<'EZW8'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/evidence"; echo 远程的 > "$1/_tmp/evidence/1.txt"; rm -rf "$SWAP8/_tmp"; ln -s "$VIC8" "$SWAP8/_tmp"; echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW8
chmod +x "$EN/zcode"; newacc ae9; evbrief ev9; sed -i.bak "s#\$SWAP8#$SP/_tmp/wt-ae9#g; s#\$VIC8#$T/victim#g" "$EN/zcode"; rm -f "$EN/zcode.bak"
REV ev9 ae9 验收 FAC_HOST=fh; [ $? != 0 ] && has "$(cat "$T/oev8")" '_tmp 是软链接' && [ -f "$DRH/fac/work/ev9/_tmp/evidence/1.txt" ] || w8="$w8 中途换"
[ "$(cat "$T/victim/evidence/1.txt")" = KEEP ] && [ "$(ls "$T/victim/evidence")" = 1.txt ] || w8="$w8 别处被动过"
[ -z "$w8" ]; r=$?; [ $r = 0 ] || { echo "--38$w8--"; ls -R "$T/victim"; tail -6 "$T/oev8"; }
ok "_tmp 是软链接：验收不派、提交进分支的哪个角色都不派，中途换成软链接的不写过去、远程留着，别处的文件一个没动" $r

# 39. 远程写在 _tmp/out/ 的文档取不回：算拉回失败、远程留着，不说有交付物；没写文档的不说（负向核对：取不回只提醒一句，远程目录被删，红）
cat > "$EN/zcode" <<'EZW9'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/out"; [ "$FAC_JOB" = ev11 ] || echo 方案 > "$1/_tmp/out/plan.md"; echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW9
chmod +x "$EN/zcode"; newacc ae10; evbrief ev10; evbrief ev11; echo 9 > "$T/evcut"
REV ev10 ae10 调研 FAC_HOST=fh RSYNC_CUT="fac/work/ev10/_tmp/out/=$T/evcut"; a=$?; o10="$(cat "$T/oev8")"
[ "$a" != 0 ] && has "$o10" '_tmp/out 里的文档没取回本机' && ! has "$o10" '交付物（' && [ -f "$DRH/fac/work/ev10/_tmp/out/plan.md" ]; r1=$?
REV ev11 ae10 调研 FAC_HOST=fh; a=$?; [ "$a" = 0 ] && ! has "$(cat "$T/oev8")" '交付物（'; r2=$?
[ "${r1}${r2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--39 取不回=$r1 没写=$r2--"; printf '%s\n' "$o10" | tail -8; tail -5 "$T/oev8"; }
ok "远程 _tmp/out/ 里的文档取不回：算拉回失败、远程那份留着，不谎报有交付物；没写文档的也不报" $r
for x in ae7 ae8 ae9 ae10; do rm -f "_tmp/wt-$x/_tmp" 2>/dev/null; git worktree remove --force "_tmp/wt-$x" 2>/dev/null; done; rm -rf "$T/victim" "$CF/probe" "$CF/leases" "$DRH/fac/work/ev9" "$DRH/fac/work/ev10" "$DRH/fac/out/ev9" "$DRH/fac/out/ev10"


# ===== 巡园（#34 后半）：默认只放本机、本机放不下就排队；明写去远程先核台账带不带得过去；收尾核产出；fac swept 只认最近一次 =====
# 用自己的一份干净项目 swproj：台账在仓库里，一开始没有远程机。活名里的时间用替身 date 钉住（FAKE_SWEEP_STAMP）：几次巡园各是一个目录，不挤在同一分钟里
SWP="$T/swproj"; git clone -q "$T/o.git" "$SWP" 2>/dev/null; git init -q --bare "$T/sw.git"; git -C "$SWP" remote set-url origin "$T/sw.git"
mkdir -p "$SWP/.factory"; printf '# 台账\n| 类 | 出现 |\n|---|---|\n' > "$SWP/.factory/weeds.md"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > "$SWP/.factory/goal.md"   # 作者活有“目标没说清不派”的闸：照别的用例的写法填一份
 git -C "$SWP" add -A; git -C "$SWP" commit -qm 台账进仓库; git -C "$SWP" push -q origin HEAD:main; git -C "$SWP" fetch -q
cat > "$EN/sgp" <<'EZS'
#!/usr/bin/env bash
printf '巡园报告\n' > "$3/stdout.txt"; [ -n "${FAKE_SWEEP_OUT:-}" ] && printf '| 类 | 出现 |\n|---|---|\n| 甲 | 两次 |\n' > "$(dirname "$3")/weeds-new.md"; echo 0 > "$3/rc"; exit 0
EZS
chmod +x "$EN/sgp"; export FAC_ENGINES="enga engb sgp"
mkdir -p "$T/swbin"; swdate="$(command -v date)"; cat > "$T/swbin/date" <<EZSD   # 用 here-doc 写：printf 的格式串会把 +%m%d 当成格式符
#!/usr/bin/env bash
[ "\$*" = "+%m%d-%H%M" ] && [ -n "\${FAKE_SWEEP_STAMP:-}" ] && { echo "\$FAKE_SWEEP_STAMP"; exit 0; }
[ "\$*" = "+%m%d" ] && [ -n "\${FAKE_SWEEP_TODAY:-}" ] && { echo "\$FAKE_SWEEP_TODAY"; exit 0; }
exec $swdate "\$@"
EZSD
chmod +x "$T/swbin/date"
SW() { (cd "$SWP" && env -u FAC_NO_QUEUE -u FAC_LOCAL_RUN FAC_QUEUE_MAX="${SWQ:-1}" FAC_QUEUE_POLL=0.2 PATH="$T/swbin:$T/bin:$PATH" "$@" bash "$F" "${SWA[@]}"); }
SWD() { printf '%s\n' "$SWP/_tmp/factory/garden-sweep-$1"; }   # 某一次巡园的活目录
rm -rf "$CF/places" "$CF/probe" "$CF/leases"

# 34c. 没有远程机的项目巡园照跑：默认只放本机，替身写了 weeds-new.md 才退出 0
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1000 FAKE_SWEEP_OUT=1 SW > "$T/swc" 2>&1; a=$?
[ "$a" = 0 ] && has "$(cat "$T/swc")" '巡园只放本机' && grep -qx '场所：本机（local）' "$(SWD 1216-1000)/out-sgp/placement.txt" && [ -s "$(SWD 1216-1000)/weeds-new.md" ]; rc34c=$?
[ "$rc34c" = 0 ] || { echo "--34c fac=$a--"; head -20 "$T/swc"; }
ok "34c 没有远程机的项目巡园照跑：默认只放本机，交了 weeds-new.md 退出 0" $rc34c

# 34d. 有远程机、本机占满：巡园只在本机排队（退出 75），不去远程、不启动工人（负向核对：fac sweep 不带 FAC_LOCAL_RUN，本机满就派到 fh，这条红）
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PYBS'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"swproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYBS
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1001 FAKE_SWEEP_OUT=1 SW > "$T/swd" 2>&1; a=$?
[ "$a" = 75 ] && has "$(cat "$T/swd")" '巡园只放本机' && has "$(cat "$T/swd")" '没派出去：排队超过' && ! LC_ALL=C grep -q '^远程 ' "$(SWD 1216-1001)/out-sgp/placement.err" && [ ! -e "$(SWD 1216-1001)/out-sgp/driver-push.log" ] && [ ! -e "$DRH/fac/work/garden-sweep-1216-1001" ] && [ ! -e "$(SWD 1216-1001)/weeds-new.md" ]; rc34d=$?
[ "$rc34d" = 0 ] || { echo "--34d fac=$a--"; head -20 "$T/swd"; head -8 "$(SWD 1216-1001)/out-sgp/placement.err" 2>/dev/null; }
ok "34d 有远程机、本机占满：巡园只在本机排队（退出 75），不去远程、不启动工人" $rc34d
python3 - "$H" <<'PYBS2'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","swproj","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PYBS2

# 34e. 明写去远程（FAC_HOST=fh）：巡园要读的台账带不过去就不派，说缺什么，不留空的巡园目录（负向核对：不核材料，照派到 fh、活目录建出来，这条红）
n0="$(ls -d "$SWP"/_tmp/factory/garden-sweep-* 2>/dev/null | wc -l)"
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1002 FAC_HOST=fh SW > "$T/swe" 2>&1; a=$?
[ "$a" != 0 ] && has "$(cat "$T/swe")" '巡园不去 fh' && has "$(cat "$T/swe")" '带不过去' && has "$(cat "$T/swe")" 'cost.jsonl' && has "$(cat "$T/swe")" 'out-*' && ! has "$(cat "$T/swe")" 'weeds.md（' && [ ! -d "$(SWD 1216-1002)" ] && [ "$(ls -d "$SWP"/_tmp/factory/garden-sweep-* 2>/dev/null | wc -l)" = "$n0" ] && [ ! -e "$DRH/fac/work/garden-sweep-1216-1002" ]; rc34e=$?
[ "$rc34e" = 0 ] || { echo "--34e fac=$a--"; cat "$T/swe"; }
ok "34e 明写去远程：台账、费用记录、各活的 out-* 不在仓库里，带不过去就不派，说缺什么，也不留空的巡园目录" $rc34e
# 34e2. 明写去本机（FAC_HOST=local）：照跑
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1003 FAC_HOST=local FAKE_SWEEP_OUT=1 SW > "$T/swe2" 2>&1; a=$?
[ "$a" = 0 ] && grep -qx '场所：本机（local）' "$(SWD 1216-1003)/out-sgp/placement.txt" && [ -s "$(SWD 1216-1003)/weeds-new.md" ]; rc34e2=$?
ok "34e2 明写去本机（FAC_HOST=local）：巡园照跑" $rc34e2

# 34f. 工人退出 0 却没写 weeds-new.md：巡园不算做成，退出码不是 0，out/rc 也是 1（负向核对：fac run 收尾不核产出，退出 0，这条红）
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1004 SW > "$T/swf" 2>&1; a=$?
[ "$a" != 0 ] && has "$(cat "$T/swf")" '巡园没交产出' && [ "$(cat "$(SWD 1216-1004)/out-sgp/rc" 2>/dev/null)" = 1 ] && [ "$(cd "$SWP" && bash "$F" result garden-sweep-1216-1004 2>/dev/null | cut -f1)" = 1 ]; rc34f=$?
[ "$rc34f" = 0 ] || { echo "--34f fac=$a--"; tail -6 "$T/swf"; }
ok "34f 巡园的工人退出 0 却没交 weeds-new.md：不算做成（退出 1，out/rc 也是 1），说清缺哪个文件、怎么重跑" $rc34f

# 34g. fac swept 只认最近一次巡园目录里的产出：更早一次留着的 weeds-new.md 不捡（负向核对：fac swept 还按文件新旧捡 weeds-new.md，把更早那次记成巡过了，这条红）
mkdir -p "$(SWD 1215-0900)"; printf '| 类 |\n' > "$(SWD 1215-0900)/weeds-new.md"; touch_rel 9 "$SWP/.factory/weeds.md"; date +%s > "$SWP/_tmp/factory/last-said"
rm -f "$SWP/_tmp/factory/last-sweep"
SWA=(swept); SW > "$T/swg" 2>&1; a=$?
[ "$a" != 0 ] && has "$(cat "$T/swg")" '最近一次巡园 garden-sweep-1216-1004' && has "$(cat "$T/swg")" 'fac sweep' && [ ! -e "$SWP/_tmp/factory/last-sweep" ]; rc34g=$?
[ "$rc34g" = 0 ] || { echo "--34g fac=$a--"; cat "$T/swg"; }
ok "34g fac swept 只认最近一次巡园目录（garden-sweep-1216-1004）里的产出：那一次没交就拒，说清是哪一次、怎么重跑；更早一次留下的不捡，不记巡园时间" $rc34g
printf '| 类 |\n' > "$(SWD 1216-1004)/weeds-new.md"; SWA=(swept); SW > "$T/swg2" 2>&1; a=$?
[ "$a" = 0 ] && has "$(cat "$T/swg2")" '已记巡园时间' && [ -s "$SWP/_tmp/factory/last-sweep" ]; rc34g2=$?
ok "34g2 最近一次巡园交了产出：fac swept 照记" $rc34g2
# 34g3. 跨年也认：一月份看，去年 12-31 那次比今年 1 月的早（负向核对：sweep_last 只按名字排，去年 12 月那次被当成最近一次，这条红）
mkdir -p "$(SWD 0105-1010)" "$(SWD 1231-2359)"
SWA=(swept); FAKE_SWEEP_TODAY=0116 SW > "$T/swg3" 2>&1
has "$(cat "$T/swg3")" '最近一次巡园 garden-sweep-0105-1010'; rc34g3=$?
mkdir -p "$(SWD 1205-1010)"; FAKE_SWEEP_TODAY=1206 SW > "$T/swg3" 2>&1   # 年底看：比今天还晚的 12-31 是去年的，最近的是 12-05
has "$(cat "$T/swg3")" '最近一次巡园 garden-sweep-1205-1010'; rc34g3=$((rc34g3+$?))
rm -rf "$(SWD 0105-1010)" "$(SWD 1231-2359)" "$(SWD 1205-1010)"
ok "34g3 最近一次巡园按活名里的时间排，跨年也认：一月里看，去年 12-31 那次不算最近" $rc34g3

# 34h. 平时能用的不许坏：巡园改完，审查活、作者活照样派远程（FAC_HOST=fh）
cat > "$EN/zcode" <<'EZB1S'
#!/usr/bin/env bash
cd "$1" || exit 2
git rev-parse --abbrev-ref HEAD > "$3/branch.txt"; git rev-parse HEAD > "$3/start-head.txt"; git rev-parse origin/main > "$3/baseline.txt" 2>/dev/null
j="$(basename "$(dirname "$3")")"; echo "change-$j" > "committed-$j.txt"; git add "committed-$j.txt"; git commit -qm "工人提交 $j"
git rev-parse HEAD > "$3/end-head.txt"; echo remote-worker-report > "$3/stdout.txt"
[ -f "$HOME/slow" ] && { touch "$(dirname "$3")/committed"; sleep 10; }; exit 0
EZB1S
chmod +x "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
mksw() { mkdir -p "$SWP/_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SWP/_tmp/factory/$1/brief.md"; }
mksw swr1; RUNJ "$SWP" swr1 "$SWP" 60 审查 > "$T/swh1" 2>&1; a1=$?
mksw swa1; RUNJ "$SWP" swa1 "$SWP" 60 作者 > "$T/swh2" 2>&1; a2=$?
[ "$a1" = 0 ] && grep -qx '场所：fh（host）' "$SWP/_tmp/factory/swr1/out-zcode/placement.txt" && [ "$a2" = 0 ] && grep -qx '场所：fh（host）' "$SWP/_tmp/factory/swa1/out-zcode/placement.txt" && has "$(cat "$SWP/_tmp/factory/swa1/out-zcode/stdout.txt" 2>/dev/null)" remote-worker-report; rc34h=$?
[ "$rc34h" = 0 ] || { echo "--34h 审查=$a1 作者=$a2--"; tail -8 "$T/swh1"; tail -8 "$T/swh2"; }
ok "34h 平时能用的不许坏：审查活、作者活照样派远程（fh）" $rc34h
rm -rf "$DRH/fac/work/swr1" "$DRH/fac/work/swa1" "$DRH/fac/out/swr1" "$DRH/fac/out/swa1" "$SWP"

# ===== 35. 探测超时先看占用账里的心跳：这处上有活、心跳 1 分钟前更新过 → 不算连不上，照旧派得到，说明里带“探测超时，但上面的活还在动”，不再等两倍限时那一次；
#       心跳 10 分钟前 → 照次数冷却；冷却里排着的原因只说连不上和几秒后再试，不列差工人、差构建、核不够（从空结果推出来的假原因）
#       （负向核对：判连不上前不看心跳，前半排队；心跳旧的也算活着，中段派过去；原因照空事实接着推，最后一条红） =====
HBP="$T/hbproj"; git clone -q "$T/sp.git" "$HBP" 2>/dev/null; git init -q --bare "$T/hb.git"; git -C "$HBP" remote set-url origin "$T/hb.git"
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; : > "$SSH_LOG"
mkdir -p "$HBP/_tmp/factory/hb1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：无界面\n' > "$HBP/_tmp/factory/hb1/brief.md"
HBFH() { grep -c '^fh ' "$SSH_LOG"; }   # 这一轮对 fh 发了几次 ssh
hbage() { python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["dynamic_ts"]-=121; d["ts"]-=121; json.dump(d,open(p,"w"))' "$CF/probe/fh"; }   # 动态项拨过期：fac plan 不带 --fresh 照旧用缓存，逼它重探
HBSLOW() { (cd "$HBP" && FAC_HOST=fh SSH_DELAY=15 FAC_PROBE_TIMEOUT=1 PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan hb1 zcode 审查 > "$T/ohb" 2>&1); }   # 假 ssh 装死，探测 1 秒就超时
(cd "$HBP" && FAC_HOST=fh PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan hb1 zcode 审查 > "$T/ohb0" 2>&1)   # 先探通一次，留下这处的静态结果
hblease() { python3 - "$H" "$HBP" "$$" "$1" <<'PYHB'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
root,pid,ago=sys.argv[2],int(sys.argv[3]),float(sys.argv[4])   # fh 上登记一件活 hbjob，它的心跳文件最后一行是 ago 秒前
old=placing.find_lease("fh","hbproj","hbjob","zcode")
if old: placing.release_lease(old["file"])
row={"kind":"worker","cpu":1,"mem":2,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"hbjob","engine":"zcode","role":"审查","project":"hbproj","place":"fh","place_type":"host","conn":"fh","group":""}
with placing.lease_lock(): placing.write_lease(row)
d=os.path.join(root,"_tmp","factory","hbjob","out-zcode"); os.makedirs(d,exist_ok=True)
open(os.path.join(d,"heartbeat"),"w").write("%d 3 1200 abcdef\n" % int(time.time()-ago))
PYHB
}
hblease 60; hbage; : > "$SSH_LOG"; HBSLOW
grep -q '^决定：host:fh' "$T/ohb" && grep -q '探测超时，但上面的活还在动' "$T/ohb" && [ "$(HBFH)" = 1 ]; a=$?   # 还能派到这台；心跳顶用就不等两倍限时那一次
hblease 600; : > "$SSH_LOG"; HBSLOW
grep -q '^决定：排队' "$T/ohb" && grep -qx '远程 fh：连不上，60 秒后再试' "$T/ohb" && [ "$(HBFH)" = 2 ]; b=$?   # 心跳旧了：照次数冷却，第一次 60 秒
: > "$SSH_LOG"; HBSLOW
grep -q '^决定：排队' "$T/ohb" && grep -qE '^远程 fh：连不上，[0-9]+ 秒后再试$' "$T/ohb" && ! grep '^远程 fh' "$T/ohb" | grep -qE '差 工人|差 构建|核不够' && [ "$(HBFH)" = 0 ]; c=$?   # 冷却里：只说连不上和几秒后再试，不再探
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?; [ "$r" = 0 ] || { echo "--35 ${a}${b}${c}--"; cat "$T/ohb0" "$T/ohb"; }
ok "探测超时先看占用账：心跳 1 分钟前照旧派得到，10 分钟前照次数冷却；冷却里排队原因只说连不上和几秒后再试" "$r"
rm -rf "$HBP" "$T/hb.git" "$CF/leases"
