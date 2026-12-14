# 场所和调度接法

入口：`fac resources` 看场所盘点，`fac plan` 预演派工，`fac run` 真正登记并启动。盘点探测在 `scripts/places.py`，调度决定在 `scripts/placing.py`；两者都只用 python3 标准库。规则表在 `scripts/places/rules`，改“什么算能接”就改它。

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

- 每处一次连接拿全。远端脚本先补 PATH（`~/.local/bin`、`~/fac/tools/*/bin`）：非交互 ssh 不带这些，不补会把装了的工人判成没装。
- 远端只输出一行以 `FACPROBE1` 开头的 `键=值`；解析只认带标记的那一行，登录欢迎语混不进来；字段不对当连不上。只吐欢迎语也当连不上。
- ssh 一律经 `rsh()`：`ssh -n -o BatchMode=yes -o ConnectTimeout=6`。`-n` 不能省，否则会吃掉调用处 while-read 后面的登记行；要喂输入的另走 `rsh_in()`。带 connect 的插件类型：先由插件的 `connect` 备好通道、吐一行 ssh 选项和一行主机名，再照普通 ssh 探。通道多半包了一层 pty，输出按字节读再洗：`\r\n` 换回 `\n`，孤立的 `\r` 和 NUL 去掉（按文本读会把孤立的 `\r` 当换行，带标记的那一行被切断）。
- 并行探测，每处 12 秒超时，ssh 握手也算；远端三个网址并行探，2 秒封顶。本机三个网址也并行探。连不上写缓存并进 5 分钟冷却。
- 缓存分动态、静态两份时间：空闲内存、磁盘、steal、网络、负载 2 分钟；工具、核数、系统 24 小时。写缓存先写 `.tmp-<进程号>` 再 `os.replace` 换名，读者拿不到半份 JSON。插件类型的缓存键带类型和连接方式：同名位换了连接方式、同一处的几种用法，都不会读到别的缓存。`--fresh` 丢缓存重探。
- 工具要真能跑：Docker 认 `docker info` 退出 0，只有 `docker --version` 不算；Java、Python 同理真跑。探到远程有 `claude` 命令报“要核对”。
- macOS 远程内存用 `sysctl`/`vm_stat`，不读 `/proc/meminfo`。插件自带 driver 的类型不 ssh，探测问它的 `probe`。

## 授权

- `migrate` 每行 `<工人> <场所类型或名字|*> <自动|先问|不许>`；几行都合用时任一“不许”先否掉，否则按名字 > 类型 > `*`。`policy` 每行 `<键>=<yes|no>`，键：仓库自己的 code-to-colab、code-to-kaggle，加上装了的场所插件在 meta 里声明的（`policy=`、`repo=`），键名由插件定。
- `fac resources` 末尾列还没记录的授权项；`fac health` 提示一行但退出码不变。没有记录的一律按“不许”。
- 用户答完用 `fac resources --grant` 写进：policy 只认这些键和 yes/no；migrate 只认已知的工人和 `自动/先问/不许`。写错会明说认哪些值；替换已有行保留行尾注释。

## 场所插件：仓库不认识的类型

借用别家平台的机器当场所用（怎么连、怎么派活只有自己知道），不进公开仓库。放在本机 `~/.config/factory/ext/places/<类型>/`，是一个目录：

| 文件 | 要不要 | 做什么 |
|---|---|---|
| `meta` | 要 | 一行一键值。`order.build=`、`order.worker=`、`order.light=`：构建活、作者活和要 ≥2 核的活、轻活各排第几层，数字小的先。`policy=<键>`：policy 里这个键为 yes 才能用。`repo=<键>`：代码能不能去，同理。`group=<名>` 加 `share=one\|exclusive`：同一处的几种用法共用一份占用；one 是这种用法一处同时只放一件，exclusive 是和别的用法互斥，不写只看资源。`account_cap=no`：这里跑的活不算进工人账号并发（借来的别家机器） |
| `connect` | 可选，可执行 | `connect <连接方式>` 备好一条能用的 ssh 通道，标准输出一行 `ssh 选项…`、一行主机名（通道自己吐的东西写在前面也行，只认末尾两行）。驱动的 ssh、rsync（`RSYNC_RSH`）、git（`GIT_SSH_COMMAND`）都用它 |
| `driver` | 可选，可执行 | 完整七个动作的驱动，契约同 `scripts/drivers/remote.sh` 文件头。`probe` 的标准输出要有一行能解析的 `FACPROBE1 键=值`（至少 `os`、`cpu`；能跑哪家工人写 `cli.<工人>=yes`） |
| `status` | 可选，可执行 | `fac health` 对每处调一次 `status <连接方式>`，它打出的几行“空着/在用”原样列出 |

- 带 `connect` 没带 `driver` 的：仓库的 `remote.sh` 当普通远程机驱动它，探测也走这条通道。两个都没带：连接方式当普通 ssh 名，同样走 `remote.sh`（插件只用来改排序和授权）。带 `driver` 的：`fac run` 直接调它，不走 `remote.sh`。
- 调插件时带的环境变量：`FAC_HOME`（设了才有）、`FAC_PLACE_CONN`（连接方式）、`FAC_PLACE`（场所名）、`FAC_SCRIPTS`（仓库的 `scripts/`，`status` 要看占用账就从这里 `import placing`）；驱动用的其余变量见 `remote.sh` 文件头。
- 没有插件的类型也登记得下，只是当这处不可用：`fac resources` 写“没有 <类型> 插件”，`fac plan` 把它列出来。
- 插件声明过的 policy 键，`fac resources` 末尾列成还没记录的授权，`fac resources --grant <键>=yes|no` 写得进去。

## 这件活要什么

任务书写 `资源：cpu=<核> mem=<GB>`。可选再写一行 `需要：node java docker`。工具的硬过滤只认这一行和构建活（kind=build，缺省按项目工具猜）：明写 `需要：` 才硬拦。没写时按 `.factory/build-tools`、`FAC_BUILD_TOOLS` 或构建文件（`package.json` 要 node，Maven/Gradle 要 java，`Dockerfile` 要 docker，Python 项目文件要 python）猜出来的只是**排序偏好**——缺得多的场所往后靠，不拦（不然第 4 步自动装之前远程都没 node，什么活都派不出去）；审查、调研这类轻活完全不猜。规则表里 `+` 开头的“可装” fallback 在调度里不算已经有，自动装是第 4 步。

## 一个决定处：`scripts/placing.py`

`fac run` 只走一个循环：锁外探测 → 上锁读占用账、过滤、排序、登记 → 解锁启动。`fac plan` 调同一个 `place()` 但不登记；`fac go` 只是 `fac run` 的别名。落在本机、远程打工机、插件场所，`fac run` 都阻塞到结果回来；`out/rc` 和 `cost.jsonl` 由 `fac run` 主体补写，旧驱动只给退出码也不会丢账。`FAC_HOST=<名>` 只是限定这一处，仍走过滤和登记；`FAC_HOST=local` 强留本机；`FAC_LOCAL_RUN=on` 只看本机。自检用 `FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4"` 把本机这四项读数钉死（泵的试放和 `fac run` 都认），只给 `scripts/selfcheck.sh` 用，平时不设；四个键要给全，写错直接报错。

### 硬过滤

按顺序：连得上且不在冷却；有这家工人或这件活明写 `需要：` 的构建工具；仓库上得去；授权和项目排除允许；资源扣掉预留后够（要超过整机七成的活，整台空着才接）；账号并发没满；shared 让路信号没亮、steal 高的本机只收轻活；批处理余额高于保底线。每条出局原因都写进 `fac plan`；资源不够的会写清各项扣法（容量、此刻在用、登记预留）。插件场所（仓库不认识的类型）能不能用、代码能不能去、排第几，读它的插件 meta，见下面「场所插件」。

### 排序

分层比大小，不用权重。作者活和要 ≥2 核的活：host → shared → 本机。轻活：host/shared 优先；本机 steal 低时本机最前。构建活先看热工作区，再 shared、host，本机只在 steal 低时。插件场所插在哪一层由它的 meta 定（`order.worker`、`order.light`、`order.build`，数字小的先；没写的排在最后）。同层先热工作区，再空出核数多的。

### 占用账和锁

- 占用账在 `~/.config/factory/leases/`，一行一条 JSON。文件名只由 `lease_name()` 生成，登记、查询、释放都调它。内容有占用种类（只有 `build`、`worker` 两种，不按场所类型另起；泵替已起、还没登记的在途活代记的占用也是 `worker`，一处几种用法怎么互斥看行里的 `place_type` 和组）、预留 CPU/内存、fac 进程号、进程启动时间、登记时间、远端 pid 文件路径。
- 只有一把锁 `leases/.lock`：有 `flock` 用它，没有用 python3 `fcntl`。锁里不 ssh、不探测，只读账、算过滤排序、写登记。
- 预留口径只在 `free_after_leases()`：CPU 取实测占用和预留合计的大者；内存只扣登记不满 120 秒的预留，起来以后以实测可用为准，不重复扣。
- 过期回收要求进程号和启动时间都对上才算活着。fac 不在了，先在锁外问远端 poll；远端还在就标“失联”并保留，远端也不在再进锁核对登记没变后删除。登记里没有远端 pid 文件的问不了远端：属主不在了就直接释放（不然没人会来释放它，同一个活重派到同一处永远登记失败）。某一处登记不上（同键的登记文件还在）时按排序接着试下一处，不空等。
- 同一处的几种用法（同名不同类型）按插件 meta 的 `group` 共用一份占用：`share=one` 的用法一处同时只放一件（例：一处只开得了一个会话），别的用法照常按剩余容量用；`share=exclusive` 的用法这处有任何占用就不放，它占着时别的用法也不放；没写 share 的只看资源。

### 排队

放不下仍在同一个循环等，默认 30 秒一轮，每轮重新探测并重估全部场所。票写在 `leases/queue/`（时间加进程号），只在这一处排队；票里写本轮能过硬过滤的场所。更早期的票列了一处，后来的活不能抢，除非扣掉早票需求后仍放得下；早票的活自己在这处放不下（大活等大地方）时不挡后来放得下的小活。票主进程不在了票作废。默认排 60 分钟（`FAC_QUEUE_MAX` 秒），超时退出 75 并打印每处差什么，最后一行写明“没派出去”；`fac run` 照这个码退出，不会显示成成功。排队秒数记进 `cost.jsonl` 的 `queued_s`。

### 放哪、为什么、怎么改：`fac run` 的说明行

选定场所后、工人启动之前，`fac run`（`go`、`accept` 同）往 stderr 打一行，同一行记进 `out-<工人>/placement.txt`；`fac plan` 在“决定：”后面打同一行的规则、授权、改法。五段依次是：

- **放置**：落在哪一处。后面跟这次是谁把范围收窄的：`FAC_LOCAL_RUN=on` 最先（这时 `FAC_HOST` 不再生效），其次用户写的 `FAC_HOST`，最后是泵钉的 `FAC_PLACE_ONLY`。
- **规则**：这件活的档（构建活；作者活和要 2 核以上的；审查、验收、调研这类轻活）先去哪，和上面“排序”同一套；同一档里还有别的能放，写凭什么压过它（猜的工具缺得少、已有工作区、空出核多）。插件场所写它 meta 的 `order.*`。
- **授权**：本机不算迁移；其余写 `migrate` 里哪一行说“自动”（构建活不算迁移）；插件场所、批处理另写 `policy` 里哪个键要是 yes。
- **也能放、出局**：过得去、只是排在后面的只列名；出局的写原因摘要（括号里的数字明细只在 `fac plan` 里，要哪个键 `=yes` 的留着），最多 6 处。别处都能放就没有“出局”这段。
- **改法**：`FAC_LOCAL_RUN=on` 只在本机；`FAC_HOST=名` 限定一处；`FAC_PLACE_DENY=名,类型,*` 禁去（环境变量或 `.factory/config`，环境变量优先）。

排不上时每轮重估后打一行排队提示：第几位（活的票按来的先后）、共几件在等；“在等空位”是资源、占用、冷却、让路、先来后到这些等得到的原因，“要改设置才进得去”是差授权、差工人、项目排除这些等不来的。头一回和内容变了才打，不每 30 秒刷一行。它写进 `placement.err`（泵读它认“排队超过”），也从 `fac run` 的 stderr 实时打出来（`fac` 把自己的 stderr 存到 3 号描述符交给 `placing.py`）。设了 `FAC_NO_QUEUE` 不排队，直接退回本机，说明行里写明。

### 失败回退

驱动如果在 `fac_stage` 或 `FAC_STAGE` 里标明 `push`、`prepare`、`start` 失败，`fac run` 释放登记，把这个场所对当前项目冷却 10 分钟（`leases/cooldowns/`），最多自动重选 2 次，原因写进 `out/placement.txt`。这一步不换驱动的内部协议（仓库的 remote.sh、插件的 driver 一样）；旧驱动不标阶段时按工人失败处理。用户用 `FAC_HOST` 限定了场所时不冷却、不重选，直接报失败。重选来的那一轮接着写 `out/placement.txt`，上一处的失败原因留得住。工人非 0、超时仍照常收尾，不自动重派。
