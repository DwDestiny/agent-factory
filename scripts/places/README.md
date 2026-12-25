# 场所和调度接法

入口：`fac resources` 看场所盘点，`fac plan` 预演派工，`fac run` 真正登记并启动。盘点探测在 `scripts/places.py`，调度决定在 `scripts/placing.py`；两者都只用 python3 标准库。规则表在 `scripts/places/rules`，改“什么算能接”就改它；其中 `构建:<工具>` 这几条和工具名单由 `places.py` 的 `TOOLS` 一张表生成（机器探测、工人沙箱里的探测、规则、出局原因里的人话都从它出，加一样工具只加一行）。

## 登记：`~/.config/factory/places`

一行一处：`<名> <类型> <连接方式> [选项…]`。# 开头是注释。类型：

| 类型 | 是什么 | 连接方式 |
|---|---|---|
| local | 主控机（不写也自动有“本机”） | 空或 - |
| host | 普通远程打工机 | ssh 名 |
| shared | 共用的个人机器（选项写 `yield=<进程模式>`，模式有进程在跑就要让路） | ssh 名 |
| batch | 批处理额度（colab、kaggle） | CLI 名 |
| ci | 只列不调度 | 任意 |
| 别的 | 仓库不认识的类型，要有本机插件（见下面「场所插件」） | 由插件定 |

同一处有几种用法（比如既能整台当机器、又能派那家平台的会话）就写几行：名字相同、类型不同。占用怎么共由插件 meta 的 `group`、`share` 定。

兼容旧文件：`hosts` 每行当一个 host。公开仓库的代码、文档、自检里不出现真实机器名、地址、账号。

## 探测

- 每处一次连接拿全。远端脚本先补 PATH（内嵌 `scripts/engines/fac-path.sh`：`~/.local/bin`、工具目录 `FAC_TOOLS_DIR` 下每个 `*/bin`，按远程自己的值）：非交互 ssh 不带这些，不补会把装了的工人判成没装。
- 远端只输出一行以 `FACPROBE1` 开头的 `键=值`；解析只认带标记的那一行，登录欢迎语混不进来；字段不对当连不上。只吐欢迎语也当连不上。
- ssh 一律经 `rsh()`：`ssh -n -o BatchMode=yes -o ConnectTimeout=6`。`-n` 不能省，否则会吃掉调用处 while-read 后面的登记行；要喂输入的另走 `rsh_in()`。带 connect 的插件类型：先由插件的 `connect` 备好通道、吐一行 ssh 选项和一行主机名，再照普通 ssh 探。通道多半包了一层 pty，输出按字节读再洗：`\r\n` 换回 `\n`，孤立的 `\r` 和 NUL 去掉（按文本读会把孤立的 `\r` 当换行，带标记的那一行被切断）。
- 并行探测，每处默认 12 秒超时（`FAC_PROBE_TIMEOUT` 秒可改），ssh 握手也算；远端三个网址并行探，2 秒封顶。本机三个网址也并行探。连不上写缓存，默认进 5 分钟冷却（`FAC_PROBE_COOLDOWN` 秒可改；不大于探测超时时按超时的两倍算）。探不到先不算连不上：这处上占用账里有活、心跳在最近 3 分钟内更新过，就沿用上一份静态结果、动态按占用账算，写“探测超时，但上面的活还在动”。第一次探不到马上用两倍限时再探一次；连着第一、二次只冷却 60 秒，连着三次才进满冷却，探到一次重新数。同一轮两台以上同时超时、或主控机自己负载超过核数两倍、steal 高，按“主控机太忙，探测慢”处理：限时放宽一倍，不冷却。自检把超时放宽到 30 秒，冷却是否过期用拨缓存时间戳验，不靠真等。
- 缓存分动态、静态两份时间：空闲内存、磁盘、steal、网络、负载 2 分钟；工具、核数、系统 24 小时。写缓存先写 `.tmp-<进程号>` 再 `os.replace` 换名，读者拿不到半份 JSON。插件类型的缓存键带类型和连接方式：同名位换了连接方式、同一处的几种用法，都不会读到别的缓存。`--fresh` 丢缓存重探。
- 工具要真能跑：Docker 认 `docker info` 退出 0，只有 `docker --version` 不算；Java、Python 同理真跑。探到远程有 `claude` 命令报“要核对”。
- macOS 远程内存用 `sysctl`/`vm_stat`，不读 `/proc/meminfo`。插件自带 driver 的类型不 ssh，探测问它的 `probe`。

## 工人沙箱里看得到什么

机器探测答“这台机器能不能跑”，答不了“这家工人在这里看得到什么”：上了沙箱的工人（bwrap 把家目录遮住）里，`~/fac/tools`、`~/.m2`、`~/.local/bin` 都不在。所以启动脚本实现了 `--probe` 的（约定见 `scripts/engines/README.md`），另在它自己的沙箱里把工具真跑一遍；`--probe` 不放开沙箱里遮住的任何东西，探得到什么工人就看得到什么。

- **探到的结果单独缓存**（`~/.config/factory/probe/box/`），不和机器探测的缓存混：自己的有效期 10 分钟（`BOX_TTL`），跨活共用；键是这一处、这家工人、启动脚本的内容指纹、`FAC_TOOLS_DIR` 的有效值（环境变量 > 全局 config > 缺省，只由 `engines/fac-path.sh` 的 `fac_tools_dir` 算；远程的值由机器探测的 `tools=` 带回来，属于动态项、两分钟一刷）——哪个变了就重探。排队的每轮重估只重探机器（`fresh` 管不到它），不起沙箱：起一次约半秒，30 秒一轮地重探会放大。
- **本机**：缓存不作数就当场探（锁外），探到什么工具就按什么判。没实现 `--probe` 的照机器探测算，和以前一样。
- **远程**：选场所在推 kit 之前，探不了，只读缓存。所以探在驱动的 `prepare` 里（启动模型以前）：`push` 推 kit，`prepare` 叫 kit 里那份启动脚本的 `--probe`，这件活明写要的工具（`需要：` 行，经 `FAC_NEED_TOOLS` 带过去）沙箱里缺了就失败——走现成的“冷却 10 分钟、换一处重选”，结果由 `fac run` 记进缓存，下一轮选场所（别的活、别的项目、`fac plan` 都一样）直接知道这处接不接。
- **要构建工具的远程活，“不知道”就按不能接**，三种原因各一句：工人没实现 `--probe`（或这处的驱动不探工人沙箱）——机器上有也不放；探了没有——`差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）`；探失败——`…的 --probe 没跑起来（退出 3）…` 或 `…的 --probe 超时…`，当工具都没有。头一回派、还没探过的那处照放，`fac plan` 写“沙箱还没探过：到了那边启动模型以前先探，探不到就冷却、换一处”。
- `fac resources` 只盘机器，不探工人沙箱，表里不注沙箱里缺什么；要看某家工人在哪能干什么，用 `fac plan`。
- 坏了的方向都是“不放”：`--probe` 坏了只会少放；把脚本里 `--probe` 那段拿掉就回到老行为（本机照机器探测，远程不接要构建工具的活）。

## 远程打工机的工具包与项目依赖缓存

- 有效工具目录 `TOOLS_DIR`：远端统一用 kit 里的 `scripts/engines/fac-path.sh`（`fac_tools_dir`）解析——环境变量或远程 `~/.config/factory/config` 的 `FAC_TOOLS_DIR`，都没配就落 `$HOME/fac/tools`。`remote.sh start` 把 `FAC_TOOLS_DIR="$TOOLS_DIR"` 写进远程 `run.env` 导出给 runner 和工人；`scripts/engines/engine-lib.sh` 照它把整个工具目录 `--ro-bind` 只读挂进 `bwrap` 沙箱（默认 `ENGINE_SANDBOX=auto`），所以沙箱里能读到 `node_modules`、`.venv` 软链接的目标和 `ui-shots`，写不进。
- `ui-shots`：`scripts/drivers/remote.sh` 在 `push` 和 `prepare` 两处都按需把工厂仓库的 `scripts/ui/`（`shots.mjs`、`cdp.mjs`、`measure.js`、`gate.py`、`gate_lib/` 等，不含 `__pycache__`、`*.pyc` 这类临时产物）同步到远程 `"$TOOLS_DIR/ui-shots"`，版本指纹写在 `"$TOOLS_DIR/.ui-shots.sha"`；指纹没变且 `shots.mjs` 在就跳过（幂等，不重写现场），指纹变了才重同步。远程 `run.env` 导出 `FAC_UI_SHOTS_DIR="$TOOLS_DIR/ui-shots"`，带 Chrome 的工人可直接执行 `shots.mjs` / `measure.js`；本机仓库没有 `scripts/ui/` 时静默跳过，不报错。
- 项目依赖缓存：项目 `.factory/config` 可写 `FAC_REMOTE_DEPS=auto|off`（缺省 `auto`；也可写逗号/空格分隔的清单文件或 `node`/`py` 指定清单，`off` 一键关闭；环境变量 `FAC_REMOTE_DEPS` 优先，`FAC_REMOTE_DEPS=off` 同样生效）。`auto` 时 `remote.sh prepare`（进离线沙箱前）按工作树 `package-lock.json` 与 `requirements-dev.txt` / `requirements.txt` 的文件内容哈希，定位远程共享缓存 `"$TOOLS_DIR/deps/<repo-key>/node-<hash>"`、`"$TOOLS_DIR/deps/<repo-key>/py-<hash>"`（`<repo-key>` 是项目名只留字母数字 `.` `_` `-` 后的目录名，不同项目同哈希锁文件互不污染；旧的 `~/fac/cache/deps/` 不再使用、可手动清掉）：命中缓存（目录里带完成标记 `.ready`）就把 `node_modules` / `.venv` 以软链接连进远程工作树（指向 `"$TOOLS_DIR/deps/<repo-key>/..."`），并写进 `.git/info/exclude` 保持 `git status` 干净；未命中时只在远程有对应工具（`npm` / `python3`）且没设 `FAC_REMOTE_DEPS_INSTALL=off` 的情况下加锁构建共享缓存，`FAC_REMOTE_DEPS_LOCK_WAIT` 显式透传到远端备场命令环境，自定义 Node lockfile 名（`npm-shrinkwrap.json` 或 `node:<路径>` 指定的文件）拷进构建临时目录时统一命名为 `package-lock.json`；成功后写 `.ready` 并对最终缓存目录执行 `chmod -R a-w`（内核级只读挂载之外再加一层文件系统只读，非沙箱环境工人也改不了共享缓存；清理/重建前只对要删的目录补 `u+w`），失败只打清晰日志降级、不破坏原工作树。缺 `.ready` 的半截缓存永不复用；`pull`、`stop`、`sweep` 与清理只清工作树里的软链接，不把依赖当未提交改动提交，也不删共享缓存。自定义 `FAC_TOOLS_DIR` 时 `ui-shots` 和 `deps` 都落在该目录并被沙箱挂载。不含 lockfile 的纯脚本/文档项目不做任何依赖准备。
- 边界守卫：写、删或 `rsync -a --delete` 远端 `ui-shots` / `deps` 以前，`remote.sh` 用远端工具目录守卫逐级核对 `TOOLS_DIR` 和目标（含 `.ready`、锁文件、临时目录）：任何一级是软链接、不是目录/普通文件，或真路径解析出 `TOOLS_DIR` 根以外，立刻打印原因、拒绝操作并返回非零，绝不执行 `rsync --delete`、`rm -rf` 或写入（普通连接/安装失败照旧只警告降级）。

## 任务书点名的材料

工人非读不可的外部东西，在任务书里**单起一行“材料：…”**（可以一段多行，到空行、标题或下一个“某某：”为止），派之前核读不读得到（巡园台账新10：沙箱里拿不到分支和提交，作者手解 7 处冲突）。正文里顺带提到的不算：不拦、不影响放哪，本机真有的文件，派的时候提醒一行。这一段里认三样（只有 `placing.brief_materials` 一处认）：(a) 路径——`~`、`/home`、`/Users`、`/tmp` 开头的（反引号、引号里原样取，中文标点不截；带换行、控制字符的当读不到；裸写的遇空白、括号和标点结束；`~` 当场展开），本活工作树里、本活自己的 `_tmp/factory/<活名>/` 里的不算外部；(b) 提交——7–40 位十六进制、本机仓库认得的，认不得的当普通文字；(c) 分支——本机 `refs/heads`、`refs/remotes` 认得的名字（含 `origin/beta`）。

- **放场所**：点了工作树外的路径，远程一律出局（本机有没有都一样，本机没有的写明），`fac plan` 和派工时的原因写“任务书点名的 <路径> 在工作树外，远程读不到：拷进工作树（_ref/）提交上去，或只在本机派”。只有提交、分支的不出局：`push` 把它们都推成远程裸仓库的 `fac/mat-<提交号>`（各推各的，不推共用名），`start` 在远程工作目录里按任务书写的名字建本地引用，`prepare` 在工人的沙箱里核；缺了 prepare 失败、原因写明缺哪条——不冷却这处，这件活这一轮不再选它（换处或排队）。
- **本机**：选场所以前在工人的沙箱里逐条试读（启动脚本实现了 `--probe` 的，一次跑完；没实现的在本机直接试读，并提醒“沙箱里能不能读到没核”）。读不到就不放：不登记、不排队，`fac run` 退出 77，`fac plan` 说“不派：材料读不到”、也退 77；列出哪一条、在哪读不到、怎么办。材料核对命令没跑成（任务书不是 UTF-8）也拒派，退出 2，错误原文带出来。
- **确要派**：`FAC_NO_MATERIAL_CHECK=理由`，不核、远程也不出局，理由记进 `bypass.tsv`（`fac gates` 里是“材料没核”）。
- **只读挂载是白名单**：缺省只认项目主检出的 `_tmp/factory/<活名>/…`（不含 `_tmp/factory` 本身），要多放写本机 `~/.config/factory/config` 的 `FAC_RO_ALLOW`（冒号分隔；带冒号的写不进），任务书写不进来；家目录、`/`、家目录下点开头的目录（`~/.config`、`~/.ssh`、登录态）、指向家目录的软链接一律不挂（`placing.py` 和 `scripts/box/devin` 各拦一遍）。白名单外的路径不挂，按沙箱里试读的结果说话。约定见 `scripts/engines/README.md`「沙箱里只读挂进 FAC_RO_PATHS」。

## 授权

- `migrate` 每行 `<工人> <场所类型或名字|*> <自动|先问|不许>`；几行都合用时任一“不许”先否掉，否则按名字 > 类型 > `*`。`policy` 每行 `<键>=<yes|no>`，键：仓库自己的 code-to-colab、code-to-kaggle、relay-github（GitHub 中转，见下面那一节），加上装了的场所插件在 meta 里声明的（`policy=`、`repo=`），键名由插件定。
- `fac resources` 末尾列还没记录的授权项；`fac health` 提示一行但退出码不变。没有记录的一律按“不许”。
- 用户答完用 `fac resources --grant` 写进：policy 只认这些键和 yes/no；migrate 只认已知的工人和 `自动/先问/不许`。写错会明说认哪些值；替换已有行保留行尾注释。例外只有一个：`relay-github=yes` 必须同时带 `--relay-ack <用户同意时说的话>`（见下面「GitHub 中转」）。

## GitHub 中转（`relay-github`，缺省关）

有的场所不是主控机把代码推过去，而是那边自己去 origin 拉、把结果推回来（插件 meta 写 `needs_origin=yes`，给插件自带的 `driver` 用）。origin 在公司内部代码平台上时，那边没有凭据、拉不到代码，活派过去白占一个位。中转把要派的那一支推到用户自己 GitHub 账号下的一个私有仓库，那边从这儿拉、推回这儿，用完删分支。代码因此离开公司的代码平台，所以缺省关、用户同意才开：

- 开：`fac resources --grant relay-github=yes --relay-ack "<用户同意时说的话>"`。原话和时间记进 `~/.config/factory/policy.ack`，policy 这一行行尾同时记下这一次的时间；不带原话写不进去，会打出警告（全文在 `scripts/places.py` 的 `RELAY_WHY`，只有装了 needs_origin 插件的机器才在 `fac resources` 末尾列这一项，说明也是它）。有效授权只认它写出来的三样：policy 里 yes、这一行带记号、`policy.ack` 里有一行对得上的非空白原话和时间（判断只在 `relay_grant` 一处，`relay.sh`、`fac plan` 都问它）；手工写的 yes、关掉以后手改回 yes 的都当没开。关：`fac resources --grant relay-github=no`，随时，再开要新原话。
- 没开时这种场所在 `fac plan` 里出局，理由“那边拉不到这个项目的代码；要用得开 GitHub 中转（先问用户）”，归“要改设置才进得去”。项目 origin 在 github.com 上（地址里带用户名口令的、`ssh.github.com:443` 的也算）或是本地路径的不受影响，不用中转。
- `scripts/relay.sh`（给插件 driver 调，也能手动跑；动作和规矩写在它的文件头）：`url` 打中转仓地址；`resolve` 自动识别项目 origin：已在 github.com 上（地址带口令、`ssh.github.com:443` 也算）就输出 `mode=origin`、脱敏 `url`、空 `prefix`，不要求授权也不建仓；否则要求有效授权，按需建仓，输出 `mode=relay`、脱敏 `url`、项目前缀；`check` 一次说清 gh 装没装、登录没有、令牌有没有 `repo` 权限、`relay-github` 授权、候选私有中转仓状态（404 提示首次使用自动建并退 0，已存在且合规，5xx/DNS 报 `查询失败`，任一不行退非 0）；`ensure` 没有就用 gh 建私有的（`FAC_RELAY_REPO`，缺省 `<登录账号>/fac-relay`，只能是自己账号下的；新建带 `--private --add-readme` 生成默认分支），已经有了或 origin 本来就在 GitHub 上只核不放；`push <本地提交> <分支>`、`fetch <分支>`、`drop <分支>…` 的分支在中转仓里一律带项目前缀 `<项目名>-<散列>/`（散列取项目根的真实路径，清洗后撞成同一个名字的两个项目不会互相覆盖、取错、删错）。`push`、`ensure` 每次先核：有效授权；gh 查到的中转仓真是当前登录账号自己的（组织账号暂不支持）、PRIVATE、不是 fork，名字和地址以 gh 查到的为准。`push` 只推这一条分支（不带标签、不跑钩子、不理会 git 配置里的 `push.*`、`remote.*`），推完核一遍自己名下只多了这一条。`drop` 只删自己项目前缀下的。任何输出都不打地址里的用户名口令、查询串和片段。`FAC_RELAY_TIMEOUT`（环境变量优先，其次 `$CFG/config` 里的同名项；去掉首尾空白与 `\r`，只收 1 到 86400 的整数，非法值退 2，缺省 60）控制一条 gh/git 最多等多久。
- `fac health`：有效授权在就列这个项目在中转仓还剩几条分支、最老多少天，满 3 天提醒清掉；没开不出声。
- 首次安装（`scripts/install.mjs`）装好后给一次 `gh` 引导：3 秒超时、失败静默，缺 `gh` 或未登录时提示运行 `gh auth login -s repo`，不改变安装成功退出码；`--demo --fast --no-open --json` 的输出不受影响。
- 仓库自己的 `drivers/remote.sh` 不走中转：它是主控机经 ssh、rsync 把代码推到那边的，用不着。删分支不等于彻底抹掉：GitHub 可能保留一段时间的旧对象。

## 场所插件：仓库不认识的类型

借用别家平台的机器当场所用（怎么连、怎么派活只有自己知道），不进公开仓库。放在本机 `~/.config/factory/ext/places/<类型>/`，是一个目录：

| 文件 | 要不要 | 做什么 |
|---|---|---|
| `meta` | 要 | 一行一键值。`order.build=`、`order.worker=`、`order.light=`：构建活、作者活和要 ≥2 核的活、轻活各排第几层，数字小的先。`policy=<键>`：policy 里这个键为 yes 才能用。`repo=<键>`：代码能不能去，同理。`group=<名>` 加 `share=one\|exclusive`：同一处的几种用法共用一份占用；one 是这种用法一处同时只放一件，exclusive 是和别的用法互斥，不写只看资源。`account_cap=no`：这里跑的活不算进工人账号并发（借来的别家机器）。`probe=yes`：自带 `driver` 的 `prepare` 会在工人沙箱里探工具、打一行 `FACBOXJSON`（见 `driver` 一行）。`needs_origin=yes`：那边自己去 origin 拉代码，不是主控机推过去的。项目 origin 不在 github.com 上、又不是本地路径时那边没有凭据拉不到：policy 里 `relay-github=yes`（GitHub 中转，先问过用户）才放，不然出局、归进“要改设置才进得去”（见下面「GitHub 中转」） |
| `connect` | 可选，可执行 | `connect <连接方式>` 备好一条能用的 ssh 通道，标准输出一行 `ssh 选项…`、一行主机名（通道自己吐的东西写在前面也行，只认末尾两行）。驱动的 ssh、rsync（`RSYNC_RSH`）、git（`GIT_SSH_COMMAND`）都用它 |
| `driver` | 可选，可执行 | 完整七个动作的驱动，契约同 `scripts/drivers/remote.sh` 文件头。`probe` 的标准输出要有一行能解析的 `FACPROBE1 键=值`（至少 `os`、`cpu`；能跑哪家工人写 `cli.<工人>=yes`）。`prepare` 里在工人沙箱里探了工具的，要在 `meta` 里写 `probe=yes` 声明，标准输出再打一行 `FACBOXJSON {"state":"ok或fail","rc":退出码,"facts":{工具:ok或no},"tools":远程的FAC_TOOLS_DIR}`（探测行的 `tools=`、FACBOXJSON 的 `tools` 带空格时百分号编码；两处对不上，沙箱缓存就作数），`fac run` 转手记进缓存。会不会探只认这个声明，不扫源码（注释里带着这个词不算）；声明了却没打出一行有效的，要构建工具的活在 `prepare` 就失败（冷却、换处） |
| `status` | 可选，可执行 | `fac health` 对每处调一次 `status <连接方式>`，它打出的几行“空着/在用”原样列出 |

- 带 `connect` 没带 `driver` 的：仓库的 `remote.sh` 当普通远程机驱动它，探测也走这条通道。两个都没带：连接方式当普通 ssh 名，同样走 `remote.sh`（插件只用来改排序和授权）。带 `driver` 的：`fac run` 直接调它，不走 `remote.sh`。
- 调插件时带的环境变量：`FAC_HOME`（设了才有）、`FAC_PLACE_CONN`（连接方式）、`FAC_PLACE`（场所名）、`FAC_SCRIPTS`（仓库的 `scripts/`，`status` 要看占用账就从这里 `import placing`）；驱动用的其余变量见 `remote.sh` 文件头。
- 没有插件的类型也登记得下，只是当这处不可用：`fac resources` 写“没有 <类型> 插件”，`fac plan` 把它列出来。
- 插件声明过的 policy 键，`fac resources` 末尾列成还没记录的授权，`fac resources --grant <键>=yes|no` 写得进去。

## 这件活要什么

任务书写 `资源：cpu=<核> mem=<GB>`。可选再写 `需要：node java docker`：写在行首（前面有空白也认），写几行都算、词合并；看着像需要行却认不出的写法（半角冒号、前面带列表符号）不算数，`fac plan` 和派工时提示“这行没认出来”。`需要：` 里的词只认工具名单（`places.py` 的 `TOOLS`：node、npm、pnpm、mvn、uv、bwrap、java、docker、python、python3、sandbox-exec）、界面二选一（界面验收、无界面），以及配置里显式登记过的构建工具（`.factory/build-tools`、`FAC_BUILD_TOOLS`；按构建文件猜的不拦）；不认识的词 `fac add` 当场拒，直接放进队列的泵收活时挂起并叫醒主控，话里写清哪个词、认得的词和最像的。工具的硬过滤只认这一行和构建活（kind=build，缺省按项目工具猜）：明写 `需要：` 才硬拦。没写时按 `.factory/build-tools`、`FAC_BUILD_TOOLS` 或构建文件（`package.json` 要 node，Maven/Gradle 要 java，`Dockerfile` 要 docker，Python 项目文件要 python）猜出来的只是**排序偏好**——缺得多的场所往后靠，不拦（不然第 4 步自动装之前远程都没 node，什么活都派不出去）；审查、调研这类轻活完全不猜。规则表里 `+` 开头的“可装” fallback 在调度里不算已经有，自动装是第 4 步。

验收活（`fac accept`、复验，角色都是验收）要不要“界面验收”（在网页上真点）是**二选一**：任务书必须写 `需要：界面验收` 或 `需要：无界面` 其中之一；被验项目的 `.factory/config` 写了 `FAC_UI=yes` 或 `FAC_UI=no` 的可以不写（纯命令行项目写 `no`，一次就好），任务书写了以任务书为准。两样都没有：`fac accept` 不派，`fac plan` 提示写哪一行。不设默认，也不按依赖、`index.html`、功能地图猜（方案审：默认全要界面过保守，纯命令行项目会被无故卡住；猜错过——Java + 网页前端的项目写 `需要：java`，被当成不要，放到没浏览器的地方白跑）。判断只在 `placing.py` 的 `ui_need()` 一个函数里：

1. 任务书的 `需要：` 行里写了 `界面验收`：要，只去有能跑的 Chrome 或带桌面的 macOS 的场所；写了 `无界面`：不要。这两个词说的不是工具；两个都写时 `界面验收` 在前。
2. 任务书没写这两个词：看 `.factory/config` 的 `FAC_UI`，`yes` 要、`no` 不要。

`需要：` 行里的构建工具照这一行硬过滤，和界面这一项互不影响。工具写规则表标签里的名（`python` 不写 `python3`）：标签里的名到探测事实里的键只在 `places.py` 的 `fact_key()` 一处对上，远程 `prepare` 核对、出局原因里找事实都走它。要的场所硬过滤认规则表的 `界面验收`。没有的地方 `fac plan` 写“缺 界面验收（差什么）”，哪处都放不下就排队，并提示“只有 X 处能做界面验收”和怎么改（模板 `assets/templates/brief-acceptance.md`）。

## 一个决定处：`scripts/placing.py`

`fac run` 只走一个循环：锁外探测 → 上锁读占用账、过滤、排序、登记 → 解锁启动。`fac plan` 调同一个 `place()` 但不登记；`fac go` 只是 `fac run` 的别名。落在本机、远程打工机、插件场所，`fac run` 都阻塞到结果回来；`out/rc` 和 `cost.jsonl` 由 `fac run` 主体补写，旧驱动只给退出码也不会丢账。`FAC_HOST=<名>` 只是限定这一处，仍走过滤和登记；`FAC_HOST=local` 强留本机；`FAC_LOCAL_RUN=on` 只看本机。自检用 `FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4"` 把本机这四项读数钉死（泵的试放和 `fac run` 都认），只给 `scripts/selfcheck.sh` 用，平时不设；四个键要给全，写错直接报错。

磁盘剩余、inode 剩余都有下限，只由 `places.py` 的 `low_space` 判：探测带回 `diskfree`（G）和 `inodefree`（%；远端的 `df -i` 从右往左数末尾四列，macOS、Linux 一样，不按 inode 记的文件系统当不知道），低于 `FAC_DISK_MIN`（缺省 5）、`FAC_INODE_MIN`（缺省 10）的场所不派，出局原因写清是哪一样、要多少、此刻多少。`places.py --space` 给 `fac health` 把本机、各处的这两样各列一行，低于下限标【要处理】。

### 硬过滤

按顺序：连得上且不在冷却；有这家工人或这件活明写 `需要：` 的构建工具（工具按工人沙箱里探到的算，见上面「工人沙箱里看得到什么」；要构建工具的远程活，不知道就按不能接）；验收要界面时这处得有“界面验收”（见上）；仓库上得去；授权和项目排除允许；资源扣掉预留后够（要超过整机七成的活，整台空着才接）；账号并发没满；shared 让路信号没亮、steal 高的本机只收轻活；批处理余额高于保底线。每条出局原因都写进 `fac plan`；资源不够的会写清各项扣法（容量、此刻在用、登记预留）。插件场所（仓库不认识的类型）能不能用、代码能不能去、排第几，读它的插件 meta，见下面「场所插件」。

### 排序

分层比大小，不用权重。作者活和要 ≥2 核的活：host → shared → 本机。轻活：host/shared 优先；本机 steal 低时本机最前。构建活先看热工作区，再 shared、host，本机只在 steal 低时。插件场所插在哪一层由它的 meta 定（`order.worker`、`order.light`、`order.build`，数字小的先；没写的排在最后）。同层先热工作区，再空出核数多的，再在跑件数（`active_jobs`）少的；同项目软亲和仅在热机与最优机空核差 ≤ `FAC_AFFINITY_MAX_SKEW_CPU`（缺省 `1.0`）且在跑件数差 `< 2` 时平手优先，失衡即立刻让步。

### 占用账和锁

- 占用账在 `~/.config/factory/leases/`，一行一条 JSON。文件名只由 `lease_name()` 生成，登记、查询、释放都调它。内容有占用种类（只有 `build`、`worker` 两种，不按场所类型另起；泵替已起、还没登记的在途活代记的占用也是 `worker`，一处几种用法怎么互斥看行里的 `place_type` 和组）、预留 CPU/内存、fac 进程号、进程启动时间、登记时间、远端 pid 文件路径。
- 只有一把锁 `leases/.lock`：有 `flock` 用它，没有用 python3 `fcntl`。锁里不 ssh、不探测，只读账、算过滤排序、写登记。
- 预留口径只在 `free_after_leases()`：CPU 取实测占用和预留合计的大者，工人活起步 `FAC_STARTING_CPU_S`（缺省 90 秒）按登记全扣、之后按登记的 30%（`SETTLED_CPU_SHARE=0.3`）扣（构建活一直全扣）；内存只扣登记不满 `FAC_STARTING_MEM_S`（缺省 60 秒）的预留，起来以后以实测可用为准，不重复扣。
- 过期回收要求进程号和启动时间都对上才算活着。fac 不在了，先在锁外问远端 poll；远端还在就标“失联”并保留，远端也不在再进锁核对登记没变后删除。拉回或清理没完成而故意留下的登记带 held，永不被过期回收，只有恢复命令核对通过后释放。登记里没有远端 pid 文件的问不了远端：属主不在了就直接释放（不然没人会来释放它，同一个活重派到同一处永远登记失败）。某一处登记不上（同键的登记文件还在）时按排序接着试下一处，不空等。
- 同一处的几种用法（同名不同类型）按插件 meta 的 `group` 共用一份占用：`share=one` 的用法一处同时只放一件（例：一处只开得了一个会话），别的用法照常按剩余容量用；`share=exclusive` 的用法这处有任何占用就不放，它占着时别的用法也不放；没写 share 的只看资源。

### 排队

放不下仍在同一个循环等，默认 30 秒一轮，每轮重新探测并重估全部场所。票写在 `leases/queue/`（时间加进程号），只在这一处排队；票里写本轮能过硬过滤的场所。更早期的票列了一处，后来的活不能抢，除非扣掉早票需求后仍放得下；早票的活自己在这处放不下（大活等大地方）时不挡后来放得下的小活。票主进程不在了票作废。默认排 60 分钟（`FAC_QUEUE_MAX` 秒），超时退出 75 并打印每处差什么，最后一行写明“没派出去”；`fac run` 照这个码退出，不会显示成成功。排队秒数记进 `cost.jsonl` 的 `queued_s`。

### 放哪、为什么、怎么改：`fac run` 的说明行

选定场所后、工人启动之前，`fac run`（`go`、`accept` 同）往 stderr 打一行，同一行记进 `out-<工人>/placement.txt`；`fac plan` 在“决定：”后面打同一行的规则、授权、改法。五段依次是：

- **放置**：落在哪一处。后面跟这次是谁把范围收窄的：`FAC_LOCAL_RUN=on` 最先（这时 `FAC_HOST` 不再生效），其次用户写的 `FAC_HOST`，最后是泵钉的 `FAC_PLACE_ONLY`。
- **规则**：这件活的档（构建活；作者活和要 2 核以上的；审查、验收、调研这类轻活）先去哪，和上面“排序”同一套；同一档里还有别的能放，写凭什么压过它（猜的工具缺得少、已有工作区、空出核多、在跑件数少或亲和未失衡）。插件场所写它 meta 的 `order.*`。
- **授权**：本机不算迁移；其余写 `migrate` 里哪一行说“自动”（构建活不算迁移）；插件场所、批处理另写 `policy` 里哪个键要是 yes。
- **也能放、出局**：过得去、只是排在后面的只列名；出局的写原因摘要（括号里的数字明细只在 `fac plan` 里，要哪个键 `=yes` 的留着），最多 6 处。别处都能放就没有“出局”这段。
- **改法**：`FAC_LOCAL_RUN=on` 只在本机；`FAC_HOST=名` 限定一处；`FAC_PLACE_DENY=名,类型,*` 禁去（环境变量或 `.factory/config`，环境变量优先）。
- 项目 `.factory/config` 只许写项目自己的键，名单只一份：`scripts/places.py` 的 `PROJECT_KEYS`（`FAC_BASE`、`FAC_CHECK`、`FAC_CI_WORKFLOW`、`FAC_CI_PREFIX`、`FAC_AUTO_CI`、`FAC_AUTO_REWORK`、`FAC_BATCH_FLAKE_RERUN`、`FAC_BATCH_FLAKE_MAX`、`FAC_SPLIT_GATE`、`FAC_SPLIT_MAX_LINES`、`FAC_SPLIT_MAX_SCOPES`、`FAC_SPLIT_ALLOW_BYPASS`、`FAC_DIFF_SIZE_GATE`、`FAC_MAX_DIFF_LINES`、`FAC_MAX_DIFF_FILES`、`FAC_UI`、`FAC_SCOPE`、`FAC_PLACE_DENY` 这些）。指向本机路径、授权、账号、模型、场所及全机巡检/升级唤醒的机器级键（`FAC_HOME`、`FAC_RELAY_REPO`、`FAC_TOOLS_DIR`、`FAC_ENGINES`、`FAC_PATROL*`、`FAC_UPGRADE_WAKE` 这些，`MACHINE_KEYS`）项目写了不算、`fac` 提示一行，放到 `~/.config/factory/config` 或命令行上。

排不上时每轮重估后打一行排队提示：第几位（活的票按来的先后）、共几件在等；“在等空位”是资源、占用、冷却、让路、先来后到这些等得到的原因，“要改设置才进得去”是差授权、差工人、项目排除这些等不来的。头一回和内容变了才打，不每 30 秒刷一行。它写进 `placement.err`（泵读它认“排队超过”），也从 `fac run` 的 stderr 实时打出来（`fac` 把自己的 stderr 存到 3 号描述符交给 `placing.py`）。设了 `FAC_NO_QUEUE` 不排队，直接退回本机，说明行里写明。

### 失败回退

驱动如果在 `fac_stage` 或 `FAC_STAGE` 里标明 `push`、`prepare`、`start` 失败，`fac run` 释放登记，把这个场所对当前项目冷却 10 分钟（`leases/cooldowns/`），最多自动重选 2 次，原因写进 `out/placement.txt`。日志看着是连不上、超时的，先走和探测同一个判断：这处上有活、心跳在最近 3 分钟内，或主控机太忙，就不冷却这处、也不重选，直接报失败。`prepare` 是远程的闸：沙箱里缺这件活要的工具、探测没跑起来都在这儿失败，工人还没启动；`prepare` 打出的 `FACBOXJSON` 那一行不管成败都记进沙箱结果的缓存。这一步不换驱动的内部协议（仓库的 remote.sh、插件的 driver 一样）；旧驱动不标阶段时按工人失败处理。用户用 `FAC_HOST` 限定了场所时不冷却、不重选，直接报失败。重选来的那一轮接着写 `out/placement.txt`，上一处的失败原因留得住。工人非 0、超时仍照常收尾，不自动重派。

### 派出去以后没进展、没派出、要停

- 远程 runner 每分钟往输出目录的 `heartbeat` 追加一行：Unix 时间、工作树改动数、输出总字节、HEAD。驱动 `poll` 查询成功时把最后一行原样加成 `hb <那行>` 再打出来。本机连续 `FAC_STALL_MIN`（默认 20）分钟看到改动数、输出大小、HEAD 都没变，就打印“卡住：<活>@<场所> N 分钟没进展”，写本活的 `stall.log` 和台账一行；只提示，不停工人。heartbeat 断掉仍按 `missing`/连接丢失处理。
- “发出去后才发现没派出去”的信号写死：驱动 `poll` 输出 `done rc=75`，并另有一行 `没派出去：<原因>`。没钉 `FAC_HOST` 时冷却这个场所并自动换处重派一次；第二次仍是这个信号才退出。钉了 `FAC_HOST` 不冷却不重选，只报清楚。排队超时产生的 75 不走这条。
- `fac run` 收到 TERM/INT/HUP，或远程活到点被掐断，驱动收尾顺序固定：先停本轮工人并确认整棵进程树没了；拉回输出、笔记、证据；然后由驱动里的一个函数（`remote.sh` 的 `settle`，唯一出处）回答“远程这份能不能丢”，三样全核过才算：① 远程工作目录的 HEAD 按提交号已在本机仓库（不看分支名；能快进就并进本机分支）；② 远程工作目录没有未提交的改动（有就先收成 WIP、推上、拉回，再核一遍，`_ref/` 不进提交）；③ 本轮推回的退出码是 0（runner 留的 `push.rc` 不是 0 就判不能丢；只有带 WIP 的那一轮才重推）。全过才删远程工作目录、释放占用、报成功；任一不过就不删、占用标保留（`placing.py hold`，不会过期）、非零退出、打一条恢复命令。正常收尾、超时收尾、恢复命令、重派前拉回全走这一个函数，没有第二处判断。
- 恢复命令一律带 `FAC_RECOVER=1 FAC_SAVE_WIP=1`（不看出事那一轮有没有 WIP），照抄执行的还是同一个函数：提交和没进提交的改动都回本机、核对过了，才删远程目录、释放占用。带着保留占用的同名活重派：不排队，先自动跑一遍这条命令（整段限 `FAC_PULL_TIMEOUT` 秒）；拉回来就接着派，拉不回退 73 并再打一遍。`fac health` 列出每条保留着的占用：哪件活、哪处、多久了、恢复命令（和 `fac run` 打的由同一个函数拼），只列、不改退出码。
- 驱动里每条 ssh、rsync、走 ssh 的 git 都套上限（秒）：`FAC_SSH_TIMEOUT` 一条远程命令（默认 300）、`FAC_XFER_TIMEOUT` 一次传输（默认 1800）、`FAC_ALIVE_TIMEOUT` 验活那一条（默认 20）、`FAC_CONNECT_TIMEOUT` 调插件 `connect`（默认 60）；整段自动拉回的 `FAC_PULL_TIMEOUT`（默认 600）。只许 1 到 86400 的整数，空着用默认值；0、负数、非整数一律报错退出、写明哪个变量和范围（0 会被 `timeout` 当成不限时，-1、abc 让它退 125），`fac run` 开头就查，不带着坏值去派。到点算这条命令失败，拉回超时就是拉回失败。ssh 配置里有 `ControlPath` 的（多半是 `connect` 备的通道），驱动每个动作开头先用一条带超时的真命令验活，不活就 `-O exit` 拆掉旧主连接、再调一次 `connect` 重验；所以 `connect` 要经得起重连。
- 重派同名活时远程还有没回本机的东西，push 前先问同一个函数：远程工作目录的头比裸仓库新的先推上分支（不带 `-f`，推不上就是分叉），没进提交的先收成 WIP，取回来能快进就并进本机分支。拉不回就停下报出远程提交号，绝不强推盖掉；先比内容：压成一个提交、变基过的，内容一样就放行（放行前另存 `refs/fac/<活名>-<短提交号>`）；真不同才停。停下时 `fac run` 不冷却、不换处，把这件新活自己的占用还回去，说清差哪几个文件、怎么比、怎么丢（`fac health --drop <活名> <工人>`）。
- 工人在正常干活时只留快照（半程、七成各一份 `git status` 和 diff 统计），不碰它的暂存区和 HEAD。

## 厂况页从哪打开

- `fac board --serve` 只监听 127.0.0.1；谁也不许把监听改成 0.0.0.0。
- 智能体先判断工厂装在哪：就在用户面前的电脑，直接打开 `http://127.0.0.1:端口`；是远程 shell（有 `SSH_CONNECTION`、没有 `DISPLAY`/`WAYLAND_DISPLAY`/`XDG_CURRENT_DESKTOP`/`DESKTOP_SESSION` 这些桌面迹象）才需要穿透。
- 穿透不由仓库配，由用户自己的智能体按用户手上有什么选：只是自己看，用 `ssh -L <端口>:127.0.0.1:<端口> <这台机器的 ssh 名>` 后在本地开 `http://127.0.0.1:<端口>/`；要手机看、常看，用用户已有的隧道或反向代理。
- 出公网必须带 `--key-file`；页面里有项目名和活名，先跟用户说清、得到同意再开。仓库不带任何隧道或反向代理配置。
