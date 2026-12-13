# 场所盘点接法（fac resources）

调度改造第 1 步：只盘点、探测、规则、登记和授权记录，不做派工决定（选机器逻辑第 2 步才接）。入口是 `fac resources`，探测和推标签在 `scripts/places.py`（python3 ≥3.9，只用标准库），规则表在 `scripts/places/rules`（纯文本，改判断就改它）。

## 登记：`~/.config/factory/places`

一行一处：`<名> <类型> <连接方式> [选项…]`。# 开头是注释。类型：

| 类型 | 是什么 | 连接方式 |
|---|---|---|
| local | 主控机（不写也自动有“本机”） | 空或 - |
| host | 普通远程打工机 | ssh 名 |
| shared | 共用的个人机器（有让路信号；选项写 `yield=<进程模式>`，模式有进程在跑就要让路） | ssh 名 |
| devin-box | 云端位当机器 | devin ssh 名 |
| devin-agent | 云端位派 Devin | 会话名 |
| batch | 批处理额度（colab、kaggle） | CLI 名 |
| ci | 只列不调度 | 任意 |

兼容旧文件：`hosts` 每行当一个 host，`cloud-slots` 每行当一个 devin-box 云端位，不用改它们。公开仓库的代码、文档、自检里不出现真实机器名、地址、账号。

## 探测

- 每处一次 ssh 拿全，远端脚本先补 PATH（`~/.local/bin`、`~/fac/tools/*/bin`——非交互 ssh 的 PATH 没有这些，不补会把装了的工人判成没装）。
- 远端只输出一行以 `FACPROBE1` 开头的 `键=值`；解析只认带标记的那一行，登录欢迎语混不进来；字段不对当连不上。
- ssh 一律经 `rsh()` 包装：`ssh -n -o BatchMode=yes -o ConnectTimeout=6`。`-n` 不能省：不带它会吃掉调用处 while-read 循环后面的登记行。
- 并行探测，每处 12 秒超时（ssh 握手也算在内；远端三个网址并行探，2 秒封顶）。连不上记进缓存、冷却 5 分钟不再探。缓存分两份（`~/.config/factory/probe/<场所>`）：空闲内存、磁盘、steal、网络、负载这些动态项 2 分钟；工具、核数、系统这些静态项 24 小时；表里“探测(动/静)”写两份各自的时间。`--fresh` 丢缓存重探。
- 工具要真能跑（`java -version` 退出 0），不只看命令在不在。探到远程有 `claude` 命令就报“要核对”（云端位上不该有）。
- macOS 没有 `/proc/meminfo`：内存用 `sysctl`/`vm_stat` 取；也没有 flock、timeout，超时用 python3 自己的超时，不用外部命令。

## 授权

- `migrate` 每行 `<工人> <场所类型或名字|*> <自动|先问|不许>`；几行都合用时任一“不许”先否掉，否则按名字 > 类型 > `*` 取最具体的一行。`policy` 每行 `<键>=<yes|no>`，键：code-to-devin-cloud、code-to-colab、code-to-kaggle、devin-box-as-machine。
- `fac resources` 末尾列出还没记录的授权项（一项一行带建议值）；`fac health` 发现有没问过的授权提示一行，退出码不变。没有记录的一律按“不许”。
- 用户答完用 `fac resources --grant` 写进：`fac resources --grant code-to-colab=no`（policy，只认表里四个键、值 yes/no）或 `fac resources --grant 'devin * 先问'`（migrate，决定只认 自动/先问/不许）；替换已有行时行尾注释保留。

## 规则表 `scripts/places/rules`

一行一条：`标签<TAB>条件`。条件里 `|` 分股（或），逗号分隔的检查都要过（与），检查是 `键<比较>值`；`+` 开头那股是“可装” fallback，不是已经能跑。键来自探测事实（os cpu memfree diskfree net node java docker chrome steal cli.devin …）加授权（perm.worker.<名>）。场所表“不能接”一列写差哪一条。全表和例子见文件里的注释。
