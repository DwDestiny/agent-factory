# 场所和调度接法

入口：`fac resources` 看场所盘点，`fac plan` 预演派工，`fac run` 真正登记并启动。盘点探测在 `scripts/places.py`，调度决定在 `scripts/placing.py`；两者都只用 python3 标准库。规则表在 `scripts/places/rules`，改“什么算能接”就改它。

## 登记：`~/.config/factory/places`

一行一处：`<名> <类型> <连接方式> [选项…]`。# 开头是注释。类型：

| 类型 | 是什么 | 连接方式 |
|---|---|---|
| local | 主控机（不写也自动有“本机”） | 空或 - |
| host | 普通远程打工机 | ssh 名 |
| shared | 共用的个人机器（选项写 `yield=<进程模式>`，模式有进程在跑就要让路） | ssh 名 |
| devin-box | 云端位当机器 | devin ssh 名 |
| devin-agent | 云端位派 Devin | 会话名 |
| batch | 批处理额度（colab、kaggle） | CLI 名 |
| ci | 只列不调度 | 任意 |

兼容旧文件：`hosts` 每行当一个 host，`cloud-slots` 每行当一个 devin-box 云端位。公开仓库的代码、文档、自检里不出现真实机器名、地址、账号。

## 探测

- 每处一次连接拿全。远端脚本先补 PATH（`~/.local/bin`、`~/fac/tools/*/bin`）：非交互 ssh 不带这些，不补会把装了的工人判成没装。
- 远端只输出一行以 `FACPROBE1` 开头的 `键=值`；解析只认带标记的那一行，登录欢迎语混不进来；字段不对当连不上。只吐欢迎语也当连不上。
- ssh 一律经 `rsh()`：`ssh -n -o BatchMode=yes -o ConnectTimeout=6`。`-n` 不能省，否则会吃掉调用处 while-read 后面的登记行；要喂输入的另走 `rsh_in()`。devin-box 走 `script` + `devin ssh`（devin ssh 要 pty），输出里的 NUL 和 `\r` 先洗掉。linux 的 `script` 要带 `-e` 才带回子进程的退出码（不带一律 0），macOS 自带的本来就带回、也没有这个参数。
- 并行探测，每处 12 秒超时，ssh 握手也算；远端三个网址并行探，2 秒封顶。本机三个网址也并行探。连不上写缓存并进 5 分钟冷却。
- 缓存分动态、静态两份时间：空闲内存、磁盘、steal、网络、负载 2 分钟；工具、核数、系统 24 小时。写缓存先写 `.tmp-<进程号>` 再 `os.replace` 换名，读者拿不到半份 JSON。云端位缓存键带会话号，同名位换会话不接着用旧缓存。`--fresh` 丢缓存重探。
- 工具要真能跑：Docker 认 `docker info` 退出 0，只有 `docker --version` 不算；Java、Python 同理真跑。探到远程有 `claude` 命令报“要核对”。
- macOS 远程内存用 `sysctl`/`vm_stat`，不读 `/proc/meminfo`。devin-agent 是“派会话”的逻辑位，不是 ssh 地址，不按连接名 ssh 探测；能不能用由授权、云端驱动和占用账判断。

## 授权

- `migrate` 每行 `<工人> <场所类型或名字|*> <自动|先问|不许>`；几行都合用时任一“不许”先否掉，否则按名字 > 类型 > `*`。`policy` 每行 `<键>=<yes|no>`，键：code-to-devin-cloud、code-to-colab、code-to-kaggle、devin-box-as-machine。
- `fac resources` 末尾列还没记录的授权项；`fac health` 提示一行但退出码不变。没有记录的一律按“不许”。
- 用户答完用 `fac resources --grant` 写进：policy 只认四个键和 yes/no；migrate 只认已知的工人和 `自动/先问/不许`。写错会明说认哪些值；替换已有行保留行尾注释。

## 这件活要什么

任务书写 `资源：cpu=<核> mem=<GB>`。可选再写一行 `需要：node java docker`。工具的硬过滤只认这一行和构建活（kind=build，缺省按项目工具猜）：明写 `需要：` 才硬拦。没写时按 `.factory/build-tools`、`FAC_BUILD_TOOLS` 或构建文件（`package.json` 要 node，Maven/Gradle 要 java，`Dockerfile` 要 docker，Python 项目文件要 python）猜出来的只是**排序偏好**——缺得多的场所往后靠，不拦（不然第 4 步自动装之前远程都没 node，什么活都派不出去）；审查、调研这类轻活完全不猜。规则表里 `+` 开头的“可装” fallback 在调度里不算已经有，自动装是第 4 步。

## 一个决定处：`scripts/placing.py`

`fac run` 只走一个循环：锁外探测 → 上锁读占用账、过滤、排序、登记 → 解锁启动。`fac plan` 调同一个 `place()` 但不登记；`fac go` 只是 `fac run` 的别名。落在本机、远程打工机、云端位，`fac run` 都阻塞到结果回来；`out/rc` 和 `cost.jsonl` 由 `fac run` 主体补写，旧驱动只给退出码也不会丢账。`FAC_HOST=<名>` 只是限定这一处，仍走过滤和登记；`FAC_HOST=local` 强留本机；`FAC_LOCAL_RUN=on` 只看本机。自检用 `FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4"` 把本机这四项读数钉死（泵的试放和 `fac run` 都认），只给 `scripts/selfcheck.sh` 用，平时不设；四个键要给全，写错直接报错。

### 硬过滤

按顺序：连得上且不在冷却；有这家工人或这件活明写 `需要：` 的构建工具；仓库上得去；授权和项目排除允许；资源扣掉预留后够（要超过整机七成的活，整台空着才接）；账号并发没满；shared 让路信号没亮、steal 高的本机只收轻活；批处理余额高于保底线。每条出局原因都写进 `fac plan`；资源不够的会写清各项扣法（容量、此刻在用、登记预留）。云端位（cloud-slots 登记的或 places 里的 devin-box）一处同时提供两种用法：整位当机器和派 Devin 会话（devin-agent 影子行，不占 ssh 名、不用场所上装工人；两种用法的占用互斥按会话分组），Devin 的作者活排序第一层就是派到空云端位。

### 排序

分层比大小，不用权重。作者活和要 ≥2 核的活：Devin 云端位（工人是 Devin）→ host → shared → 云端位当机器 → 本机。轻活：host/shared 优先；本机 steal 低时本机最前；云端位最后，除非别处都放不下。构建活先看热工作区，再 shared、云端位当机器、host，本机只在 steal 低时。同层先热工作区，再空出核数多的。

### 占用账和锁

- 占用账在 `~/.config/factory/leases/`，一行一条 JSON。文件名只由 `lease_name()` 生成，登记、查询、释放都调它。内容有占用种类、预留 CPU/内存、fac 进程号、进程启动时间、登记时间、远端 pid 文件路径。
- 只有一把锁 `leases/.lock`：有 `flock` 用它，没有用 python3 `fcntl`。锁里不 ssh、不探测，只读账、算过滤排序、写登记。
- 预留口径只在 `free_after_leases()`：CPU 取实测占用和预留合计的大者；内存只扣登记不满 120 秒的预留，起来以后以实测可用为准，不重复扣。
- 过期回收要求进程号和启动时间都对上才算活着。fac 不在了，先在锁外问远端 poll；远端还在就标“失联”并保留，远端也不在再进锁核对登记没变后删除。登记里没有远端 pid 文件的问不了远端：属主不在了就直接释放（不然没人会来释放它，同一个活重派到同一处永远登记失败）。某一处登记不上（同键的登记文件还在）时按排序接着试下一处，不空等。
- 云端位按会话/连接分组：一位一个 Devin；位上有 Devin 时当机器最多再用一半，位上有构建时不派 Devin；别家工人整位当机器和派 Devin 互斥。

### 排队

放不下仍在同一个循环等，默认 30 秒一轮，每轮重新探测并重估全部场所。票写在 `leases/queue/`（时间加进程号），只在这一处排队；票里写本轮能过硬过滤的场所。更早期的票列了一处，后来的活不能抢，除非扣掉早票需求后仍放得下；早票的活自己在这处放不下（大活等大地方）时不挡后来放得下的小活。票主进程不在了票作废。默认排 60 分钟（`FAC_QUEUE_MAX` 秒），超时退出 75 并打印每处差什么，最后一行写明“没派出去”；`fac run` 照这个码退出，不会显示成成功。排队秒数记进 `cost.jsonl` 的 `queued_s`。

### 失败回退

驱动如果在 `fac_stage` 或 `FAC_STAGE` 里标明 `push`、`prepare`、`start` 失败，`fac run` 释放登记，把这个场所对当前项目冷却 10 分钟（`leases/cooldowns/`），最多自动重选 2 次，原因写进 `out/placement.txt`。这一步不换 remote.sh/cloud.sh 的内部协议；旧驱动不标阶段时按工人失败处理。用户用 `FAC_HOST` 限定了场所时不冷却、不重选，直接报失败。重选来的那一轮接着写 `out/placement.txt`，上一处的失败原因留得住。工人非 0、超时仍照常收尾，不自动重派。
