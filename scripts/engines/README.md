# 工人怎么接

一家工人就是一个可执行脚本，文件名就是工人的名字。放 `~/.config/factory/engines/`（自己的）或本目录（随 skill 带的），前者优先。主控机上已有的旧启动目录怎么迁到这套做法，见 `scripts/engines/MIGRATE.md`。

同一个 CLI 换个模型、换个账号当另一家工人：启动脚本里写一行 `# 用的命令：pi`（独占一行，顶格，写在文件开头）。命令只能是工厂认得的那几家（`fac agents` 列的），只写名字，不写路径。`fac` 照它去各台机器上找命令，不写就照名字找，远程一律“差 工人”。两个名字背后是同一个模型的，合成一个工人，不然会互相验收：启动脚本开头再写一行 `# 同一家：pi`（独占一行、顶格，和 `# 用的命令：` 同一种读法；`fac` 的 `fam()` 和 `scripts/places.py` 的 `family()` 都认）。写了它，验收、审查、选人、返工避开、发版放行都按这家比；但额度冷却、并发上限、派过几件仍按各自的名字算，命令和登录也查自己的脚本（不拿 pi 的命令去远程找）。甲写乙、乙写丙会顺着链走，指向自己或转圈的不会卡死（圈里取名字最小的那个）。没写这一行的和以前一样（`<家>-<档>` 算本家）。仓库随带的 `opencode` 默认不写这一行：它用的 DeepSeek V4.1 Flash 是单独一个模型；你另接的包装如果和别家其实同一个模型（或同一份登录），就写上对应那家，免得两家互相验收。名字里带 `-` 的包装照旧算成前缀那家（如 `opencode-ember` 算 `opencode` 那家）；它背后换了另一个模型、要单独算一家时，写一行 `# 同一家：ember`（写什么就按什么算，不是已有工人名就是自己一家）就照写的来。

例：把 OpenCode 换成另一个免费模型 Muse Ember 1.1（`~/.config/factory/engines/opencode-ember`，记得 `chmod +x`；它是另一个模型，所以 `# 同一家：ember` 把它从 `opencode` 那家分出来，收费得自己再写一行，没写的按订阅；装的路径按实际那份 skill 改）：

```bash
#!/usr/bin/env bash
# 同一家：ember
# 收费：免费
# 用的命令：opencode
export FAC_OPENCODE_MODEL=opencode/muse-ember-1.1-free
exec "${FAC_SKILL_DIR:-$HOME/.claude/skills/factory}/scripts/engines/opencode" "$@"
```

## .kit 清单（远程打工用）
启动脚本若引用主控机上的外部文件（比如一行包装 `exec bash "$HOME/.../x-run.sh"`），在启动脚本旁边放一份 `<引擎>.kit`：每行一个要带上的目录或文件，允许 `$HOME/`、`${HOME}/`、`~/` 或绝对路径，`#` 注释和空行忽略。推远程时只拷清单里列的（进 `kit/refsN`），启动脚本和拷过去的文件里对这些路径的引用改写成远程 kit 路径；清单之外的路径一律不碰——登录态目录、缓存是远程机自己那份的事。清单项是整个 HOME、根目录、符号链接、或超过 50M 的目录会报错停下。

## 每机配置：`engines.d/<工人>.env`

机器专属的接法不写进公开仓库，也不写死在启动脚本里。放这台机器的 `~/.config/factory/engines.d/<工人>.env`（`FAC_HOME`/`XDG_CONFIG_HOME` 改了就跟着改）。格式是 `KEY=VALUE` 一行一条，`#` 开头是注释；只按文本读，不当 shell 执行。同一个键先环境变量、再变体配置、再本家配置。可重复写的只有 `ENGINE_LINE`、`ENGINE_ENV`、`ENGINE_HIDE`。

| 键 | 意思 |
|---|---|
| `ENGINE_CMD` | 真正调的命令；可以写绝对路径（安装位置）。缺省是本家名 |
| `ENGINE_CMD_PREFIX` | 放在命令前面的自定义前缀（shell 式引号，按词拆，不当 shell 跑）；企业版或本机包装用它 |
| `ENGINE_INSTALL` | 命令安装目录或文件。上沙箱时只读挂进去；命令在家目录下、没配它，只挂解开的命令本体，不够就配安装目录 |
| `ENGINE_MODEL`、`ENGINE_PROVIDER`、`ENGINE_THINKING`、`ENGINE_MODE`、`ENGINE_TOOLSEARCH` | 型号和各家自己的参数；不写就不带 |
| `ENGINE_DISPLAY_NAME` | 列表里显示的名字（`fac agents`、`fac proto` 的 `displayName`）；不写按“命令 · 型号”生成。`fac proto` 的改名只改这一项，不动 `engines/<工人>` 的文件名。`engine-lib.sh` 认这个键（不报“不认识的键”），只用于显示，不注入工人环境 |
| `ENGINE_KEY_REF` | 密钥路径引用 `<KEY>:<文件路径>`，可重复；`engine-lib.sh` 清环境后从 `0600` 文件读首行注入工人环境（变量名要符合 `^[A-Z][A-Z0-9_]*$`，`PATH`/`HOME`/`IFS`/`LD_*`/`DYLD_*`/`BASH_ENV`/`ENV`/`PYTHONPATH`/`FAC_*`/`YCP_*` 一律跳过），并在沙箱里隐藏密钥文件本体（含软链接的真路径）。明文不写进 `.env`，也不回显到日志或标准错误 |
| `ENGINE_EXTRA_ARGS` | 追加给命令的参数（shell 式引号） |
| `ENGINE_ENV` | 额外给工人的 `NAME=VALUE`，可重复；环境里的 `*KEY*`、`*TOKEN*`、`*SECRET*`、`*AUTH*` 启动前一律清掉，只有这里显式写的进去 |
| `ENGINE_HIDE` / `ENGINE_HIDDEN` | 要盖住的路径；前者可重复一行一个，后者冒号分隔。借用机器的令牌文件路径写本机 `~/.config/factory/box-hidden`，不进仓库 |
| `ENGINE_MEM_MB`、`ENGINE_CPU_LIMIT` | 资源上限：内存 MiB（`ulimit -v`）、CPU 秒（`ulimit -t`）；没配不加 |
| `ENGINE_SANDBOX` | `auto` 缺省；`off` 不上沙箱；`on` 时 bwrap 起不来就不启动 |
| `ENGINE_RATE_RETRIES`、`ENGINE_RATE_WAIT`、`ENGINE_COOLDOWN_SECONDS` | 限流后同一工作树重跑次数、间隔秒、额度用完缺省冷却秒 |
| `ENGINE_LEGACY=1` | 退回旧薄脚本的跑法（迁移期用） |

没有 bwrap、没有 systemd 的机器（macOS）照跑：没有沙箱时在标准错误说一句“没上沙箱”，退回直接跑；`--probe` 和正式跑仍走同一条 PATH、同一份清洗后的环境。有 bwrap 时家目录换成本活临时假家目录，真家目录里的密钥、登录态进不去；`~/.config/factory/box-hidden` 和配置里的路径再盖一层。

`fac proto`（Issue #150）的 `factory.worker.add` / `worker.rename` 用 `scripts/proto_store.py` 按这张表落盘：密钥写到 `~/.config/factory/keys/<工人>/<KEY>.key`（目录 `0700`、文件 `0600`），`engines.d/<工人>.env` 只写 `ENGINE_KEY_REF=<KEY>:<路径>`，包装脚本运行时读文件、并在 `exec` 前导出 `FACENG_NAME=<工人>`，`engine-lib.sh` 据此加载 `engines.d/<工人>.env`（即使输出目录不叫 `out-<工人>`）再把密钥注入工人环境；不经 `engine-lib.sh` 的 harness 仍由包装脚本直接读密钥文件导出。文件里和接口返回值都不出现密钥明文。

### 线路、密钥和型号白名单

密钥值不写配置、不进命令行。转发进程在沙箱外读密钥文件，工人只拿到 `127.0.0.1` 的转发地址。一条线路一行：

```
ENGINE_BASE_ENV=OPENAI_BASE_URL     # 工人命令用哪个环境变量收转发地址，按这家 CLI 填
ENGINE_TOKEN_ENV=OPENAI_API_KEY     # 需要令牌占位时填这个变量名；值只是 factory-relay
ENGINE_AUTH_HEADER=Authorization
ENGINE_AUTH_PREFIX=Bearer 
ENGINE_MODEL=free-small
ENGINE_MODELS=free-small,free-large
ENGINE_LINE=线路一|https://api.example.invalid/v1|~/keys/line-one
```

`ENGINE_LINE` 可重复，格式 `名字|上游地址|密钥文件`。上游限流/长额度（429）会换下一条；全线路都不行时，恢复/冷却时刻写进 `<输出目录>/cooldown`，`fac` 到点接着派。付费钱包/余额不足（402）属于账号/钱包故障而不是免费日额度：全线路 402 时转发状态标 `billing`，启动脚本写 `<输出目录>/engine-fault.txt`，由调度按 30 分钟工人故障冷却处理（不写 `<输出目录>/cooldown` 和 `quota-exhausted.txt`）。直连 `rc=0` 的短输出只有整份流是纯原始 402 错误响应，或前序非冒号汇报行后紧跟显式 HTTP/SDK 协议错误头+计费 JSON/dict 时，才改判 `上游故障`（`rc=1`）并写 `engine-fault.txt`。不对人类自然语言汇报/进度句猜词：`我修复了...：`、`I fixed ...:`、`已修复...`、`HTTP 402 wallet_required fixed` 或无错误头的裸 JSON 前有叙述句时保持 `rc=0`、判 `other`，不写 `engine-fault.txt` 和 `cooldown`。配了 `ENGINE_MODELS` 就必须配一个白名单里的 `ENGINE_MODEL`；转发进程还会检查 JSON 请求里的 `model`，白名单外直接 403。配错就不启动。单行旧写法 `ENGINE_UPSTREAM` + `ENGINE_KEY_FILE` 也认。密钥文件本身自动从沙箱里盖住；日志只写线路名、状态码和路径，不写密钥。

### 同一个 CLI 当另一个名字

不用再抄脚本。例：Pi 走免费线路叫 `pi-free`：

```
ln -s <工厂>/scripts/engines/pi ~/.config/factory/engines/pi-free
cat > ~/.config/factory/engines.d/pi-free.env <<'EOF'
ENGINE_MODEL=free-small
ENGINE_MODELS=free-small
ENGINE_BASE_ENV=OPENAI_BASE_URL
ENGINE_TOKEN_ENV=OPENAI_API_KEY
ENGINE_LINE=免费一|https://api.example.invalid/v1|~/keys/free-one
EOF
```

变体配置没有写的键回退读 `pi.env`。换一家验收仍按本家名算。远程派工会把符号链接解开的正文和共用层一起进 kit，`engine` 里带上这个变体名；远程读的是**远程机器自己的** `engines.d`，主控机的密钥和机器配置不推过去。`ENGINE_CMD_PREFIX` 或安装目录在启动脚本目录以外时，把所在路径写进 `<启动脚本所在目录>/<工人>.kit`（见上节）；不写就不拷。

## 约定
`fac` 这样叫它：

```
engines/<名字> <工作树> <任务书文件> <输出目录> <限时秒数>
```

脚本要做到四件事：
1. 在工作树里干活，读任务书，干完自己退出，不等人回答。
2. 最后的报告写进 `<输出目录>/stdout.txt`，出错信息写进 `<输出目录>/stderr.txt`。
3. 超过限时就停。照写 `timeout` 就行，macOS 上没有这个命令，`fac` 会补上。
4. 成功退出 0，失败退出别的数。

## 收费和额度
启动脚本开头再写一行 `# 收费：免费|订阅|按量`（独占一行、顶格，和 `# 用的命令：` 同一种读法）；没标按订阅。本机 `~/.config/factory/config` 的 `FAC_COST_<家>`（大写、`-` 换 `_`）可以盖过。随带的 `opencode` 是免费，其余订阅；自己接的按实际标。

查额度：启动脚本支持 `--quota`，20 秒内往标准输出打一行 JSON：

```
{"plan":"…","windows":[{"name":"5小时","used_pct":3.0,"resets_at":"ISO 时间"}],"left_usd":76.03}
```

`plan` 必须有，`windows` 可以空；每个窗口要有 `name`、`used_pct`（0 到 100）、`resets_at`（带时区的 ISO 时间）；`left_usd` 可省。查不了就退出 3，**不许打印密钥、邮箱或登录态**。泵每 10 分钟叫一次，把结果存 `~/.config/factory/quota/<家>.json`；超过 30 分钟不算数，查失败不影响派活。随带的 `opencode` 报免费套餐、空窗口；其余客户端没有离线的额度接口，退 3。

## 可选：明说是不是工人自己的毛病（engine-fault.txt）
工人背后模型下架、登录失效、上游 5xx/连不上、命令起不来、单次请求超时零产出时，启动脚本（或它包的执行器）可以往 `<输出目录>/engine-fault.txt` 写一行：

```
<种类> <原话>
```

种类只写这五个：`下架`、`登录失效`、`上游故障`、`起不来`、`timeout_zero`（单次请求超时零产出，连续 2 次触发短冷却熔断）；后面抄上游或命令的原文一行，不写凭据。泵先信这一行；没写才从 `stderr.txt`、`relay.log`、`raw.ndjson`、退出码和开工痕迹认常见的（404 model_not_found、401/403、5xx、连不上、一步没干就退、单次请求超时且零产出）。认成工人的毛病就按家换工人、记全厂冷却；认不出照旧当环境失败换场所。远程打工也要把这个文件拉回输出目录。额度用完不写它，照旧写 `cooldown`（见下面「额度用完，到点接着跑」）。`fac run` 每轮开工前会删掉上一轮留下的这个文件；启动脚本自己重跑同一个输出目录时也要先删。

## PATH 和工具目录

补 PATH 的写法只有一份：`scripts/engines/fac-path.sh`。启动脚本 source 它（`fac_path`），机器探测的远端脚本把它整个内嵌（`fac_path cli`），远程的 runner 也 source 它。别处再写一遍就是第二份，会对不上。

- 工具目录 `FAC_TOOLS_DIR`：环境变量给了用它的；没给看这台机器的 `~/.config/factory/config`（项目 `.factory/config` 里写了不算，那是机器级的键）；再没有用缺省 `~/fac/tools`。下面每个 `*/bin` 都加进 PATH。只认这一个变量。
- 远程打工机不转发主控机的值，用的是**远程自己的**（远程的环境变量、远程的 `~/.config/factory/config`、再没有才缺省）。远程的 `--probe` 结果记着那边工具目录的有效值，换了对不上就重探；机器探测也带回那边的有效值（探测行的 `tools=`，`places.py` 的机器探测和这里同一段编码），那边 config 改了，两分钟内沙箱缓存就对不上、重探。本机的有效值 `places.tools_dir()` 也是问这份 `fac_tools_dir` 算的，不另写一份。
- `fac_path` 只加工具目录；`fac_path cli` 连 `~/.local/bin` 也加（工人 CLI 多半装在那儿）。只有机器探测和远程 runner 要替 `fac` 找工人 CLI 才带 `cli`；启动脚本不带——工人看得到什么由启动脚本自己定。

## 可选：在自己的沙箱里探工具（`--probe`）
机器上有 Java，不等于工人看得到：启动脚本上了沙箱（bwrap、容器），家目录被遮住，`~/fac/tools`、`~/.m2`、`~/.local/bin` 里的工具工人就用不上。机器探测在沙箱外跑，说“能接”，工人去了却什么测试都跑不了。所以启动脚本可以多守一条约定：

```
engines/<名字> --probe <命令>
```

- 在**这家工人干活时的同一个环境**里跑这一条 shell 命令：同一个沙箱、同一条 PATH、同样的挂载。不调模型、不读任务书、不看登录态。
- 命令的标准输出、标准错误原样写到启动脚本的标准输出、标准错误；**退出码就是命令的退出码**。自己加超时：最多 `FAC_PROBE_TIMEOUT` 秒（缺省 20），超时退出 124。
- 命令是什么由 `fac` 定（查工具、打一行 `FACBOX1 键=值`；派前核任务书点名的材料、打一行 `FACMAT1 键=值`），启动脚本不用懂。**不放开沙箱里遮住的东西**：`--probe` 看得到什么，工人就看得到什么，不多给。
- 工具目录是 `FAC_TOOLS_DIR`，PATH 怎么补见下面「PATH 和工具目录」，别在启动脚本里自己写一遍。`--probe` 和正式干活走同一段 PATH，探到的就是工人用得到的。
- `fac` 怎么认哪家实现了：**只看脚本里有没有 `--probe` 这个词，不执行**。老启动脚本没有这个词，`fac` 不会拿 `--probe` 去叫它：本机派工照原来的机器探测走，和以前一样；**远程要构建工具的活不放**（沙箱里看得到什么不知道，`fac plan` 写“启动脚本没实现 --probe”）。
- 探到的结果怎么用（本机和远程都一样）：`fac` 判 `构建:…` 时以沙箱里探到的为准；探了没有，原因写“机器上探到能跑，某某的沙箱里 Java 不能跑”；探失败（超时、出错）当工具都没有，原因写明是没跑起来还是超时。结果缓存 10 分钟、跨活共用，排队的重估不重探。规则见 `scripts/places/README.md`「工人沙箱里看得到什么」。
- 远程打工机：选场所在推 kit 之前，探不了；所以探在驱动的 `prepare` 里（启动模型以前）：`push` 把 kit 推过去，`prepare` 叫 kit 里那份启动脚本的 `--probe`，这件活明写要的工具缺了就失败，`fac run` 冷却这处、换一处重选，并把结果记进缓存。

## 沙箱里只读挂进 FAC_RO_PATHS

`fac` 派工时导出 `FAC_RO_PATHS`（一行一个、都是真路径）：**白名单里的**任务书点名的路径——缺省只有一类，项目主检出的 `_tmp/factory/<活名>/…`（不含 `_tmp/factory` 本身）；要多放，写本机 `~/.config/factory/config` 的 `FAC_RO_ALLOW`（冒号分隔的绝对路径，带冒号的写不进），任务书写不进来。家目录、`/`、家目录下点开头的目录（`~/.config`、`~/.ssh`、各家的登录态）白名单怎么写都不挂。上了沙箱（bwrap、容器）的启动脚本要把它们**只读**挂进去，挂在工作树、git 目录、输出目录这些可写挂载**之前**（同一路径后挂的赢，本活自己的输出目录才仍是可写）；`--probe` 也要挂，不然核材料的 `--probe` 看到的和工人看到的不一样。启动脚本要像 `scripts/box/devin` 那样自己再按这份白名单拦一遍（两处都能单独挡住；控制字符、相对路径的也不挂）。白名单外的路径不挂，派前在工人的沙箱里逐条试读，读得到照派、读不到不派（规则见 `scripts/places/README.md`「任务书点名的材料」）。

随带的 `zcode` 是不设沙箱的写法；上了 bwrap 的启动脚本在起沙箱那几行之后、`exec bwrap` 之前照抄这一段（PATH 和挂载用的是同一个有效值）。推远程时 `push` 会把 `scripts/compat/`（现在只有 `timeout`）拷进 kit，放在 `fac-path.sh` 旁边，`--probe` 那一支在远程 macOS 上才封得住顶（本机没有 `timeout` 命令时找仓库里的 `scripts/compat`）：

```bash
# 这份脚本所在的目录：$0 经软链接叫的，自己是软链接就循环 readlink 逐级解开，目录里的软链接交给 cd 和 pwd -P。
# 不用 readlink -f：旧 macOS 没有。启动脚本远程也会跑，远程可能是 macOS（scripts/fac 开头、随带的 zcode 都是这两段）
self="$0"; n=0
while [ -L "$self" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$self")" && pwd -P)"; r="$(readlink "$self")"; case "$r" in /*) self="$r";; *) self="$d/$r";; esac; n=$((n+1)); done
here="$(cd "$(dirname "$self")" && pwd -P)"
fp="${FAC_PATH_SH:-$here/fac-path.sh}"; . "$fp"   # fac 调它时给了 FAC_PATH_SH；手动跑用同目录那份
fac_path
fac_tools_dir; [ -d "$FAC_TOOLS_DIR" ] && B+=(--ro-bind "$FAC_TOOLS_DIR" "$FAC_TOOLS_DIR")   # 工具目录挂进沙箱，只读就够
if [ "${1:-}" = --probe ]; then
  # macOS 没有 timeout 命令：fac 起工人时 PATH 里有 scripts/compat；没放时找 fac-path.sh 旁边的 compat（远程 kit 的布局），
  # 再找它上一级的 compat（仓库的布局：scripts/engines/fac-path.sh → scripts/compat/timeout）。只认旁边那份时，本机没有 timeout 就退出 127
  tmo=timeout
  if ! command -v timeout >/dev/null 2>&1; then
    for c in "$(dirname "$fp")/compat/timeout" "$(dirname "$fp")/../compat/timeout"; do [ -x "$c" ] && { tmo="$c"; break; }; done
  fi
  "$tmo" "${FAC_PROBE_TIMEOUT:-20}" bash -c "${2:-:}"; exit $?
fi
```

自己写的启动脚本放在 `~/.config/factory/engines/` 时，把 `fac-path.sh` 也拷一份到旁边（推远程时它跟着 kit 走）。

## 随带的
| 名字 | 用的命令 | 状态 |
|---|---|---|
| `claude` | Claude Code 的 `claude -p` | 实测过 |
| `devin` | Devin CLI 的 `devin -p` | 实测过 |
| `pi` | Pi Coding Agent 的 `pi -p`，要 Node.js 22.19 以上；指定 `FAC_PI_PROVIDER` 时要同时写 `FAC_PI_MODEL` | 实测过 |
| `zcode` | ZCode CLI 的 `zcode -p`；支持 `--probe`，把 `FAC_TOOLS_DIR` 放进 PATH | 实测过 |
| `dsh` | DeepSeek Harness 的 `dsh headless`，工作区沙箱，用 `--add-dir` 放开主仓库的 git 目录好提交 | **照文档写的，没实测** |
| `agy` | Google Antigravity 的 `agy acp`，每件活新开会话，权限请求自动放行，可设 `FAC_AGY_MODEL`；支持 `--probe` 并通过 `fac-path.sh` 把 `FAC_TOOLS_DIR` 放进 PATH；`agy-acp.py` 按 `FAC_AGY_HELPER`、同目录、上一级目录依次查找，远程推 kit 自动随带 | 实测过（写文件并提交） |
| `codex` | Codex CLI 的 `codex exec --ephemeral`，可设 `FAC_CODEX_MODEL`；支持 `--probe` 并通过 `fac-path.sh` 把 `FAC_TOOLS_DIR` 放进 PATH | 实测过 |
| `opencode` | OpenCode CLI 的 `opencode run --pure --auto -m opencode/deepseek-v4.1-flash-free --format json`，可设 `FAC_OPENCODE_MODEL`；每轮用 `OPENCODE_CONFIG_CONTENT` 把模型和压缩、起标题 agent 锁同一模型并只放行它的 provider；支持 `--probe` 和 `--quota`；429 短限流自动等一会儿用 `-s` 接上，撞过写 `ratelimit.txt`，一直限流写 `cooldown`+`quota-exhausted.txt` | 实测过（写文件并提交） |


### 免费工人怎么装
没有免费工人时 `fac init` / `fac agents` 会提示。OpenCode 一条命令装完，不用登录，默认模型 `opencode/deepseek-v4.1-flash-free`：

```bash
curl -fsSL https://opencode.ai/install | bash
```

数据留存的官方说法：OpenCode does not store any of your data（不存储你的任何数据）。免费模型会突然下架，建议至少装两个不同模型的免费工人；第二个模型照上面 `opencode-ember` 的写法加一个小脚本，标好 `# 同一家：ember` 和 `# 收费：免费`。

装了对应命令的自动算在内。第一次用工厂时，主幕僚会跑 `fac agents` 和 `fac resources`，把能用的工人和机器列给你看；你说用哪几家，它用 `fac agents use <名字…>` 记下（写进 `~/.config/factory/config` 的 `FAC_ENGINES`）。

> **工人没人看着，会自己执行命令**。先确认账号、费用、任务书内容和可操作范围。机器上有重要的东西，就放进容器或用 `scripts/box/` 上沙箱再跑。

## Codex、Antigravity 当主管
- 谁当主管：写了 `FAC_LEAD=codex|claude` 就听它；在 Claude Code 里跑的是 claude；从 `~/.agents/skills/factory` 这条路径叫的是 codex。不看文件实际放在哪：`npx skills add` 会把正本放进 `~/.agents`，再软链接给 Claude。
- Codex、Antigravity 当主管都实测走通过。从 `~/.agents/skills` 叫的都按 codex 那一套提示。它们不读会话历史，`fac said`、`fac skills` 用不了，巡园时在当前会话核对用户纠正，记进台账后 `fac said --reviewed`。
- 只在本机派工用 `FAC_LOCAL_RUN=on fac run …`：不走云端、远程机器，也不推备份。工人自己照样会联网、计费。

## 验收要换一家
`fac accept` 按引擎名拦同家自验。别名、换模型、原生子 Agent 都不能证明独立。审查用 `fac next 审查 --not <作者引擎>` 选人，主管再核对。原生子 Agent 不进 `fac watch`、派工统计或验收回执。

## 同一家的快速档
- 启动脚本起名 `<家>-fast`（如 `devin-fast`），就是这家的快速档：多半另外计费，所以不自动选，赶时间时 `fac next <角色> --fast` 或直接 `fac run devin-fast …`。
- 快速档和本家算同一家：不能互相验收；命令、迁移授权按本家查；账号并发各算各的，快速档缺省不设上限，要设写 `FAC_CAP_DEVIN_FAST=2`。

## 哪类活先给谁
`~/.config/factory/config` 写 `FAC_PREFER=小改=pi 验收=pi`：这类活先给点名的那家，它是作者、额度快用完或额度用完了、同时并发满了，或开着动态健康分时健康分落后/当前角色有效率跌破底线且有健康替代就让开（`FAC_DYN_PICK=off`、紧急单或无健康替代时照旧兜底），写在前面的先试。任务书头部可以写 `类型：小改`，FAC_PREFER 里的键角色名和类型名都认。后面带 `@主机名` 只对 origin 在那儿的项目生效：`调研=ember@github.com`。`FAC_AVOID=ember@代码平台的主机名`：那边的项目自动选人、点名和写死的都不选它（除了没别家）。带档的名字（`<家>-<档>`，如 `opencode-ember`）：有自己启动脚本的按脚本开头写的“同一家：”算那家；没有脚本的只按这个完整名字本身比，不退到前缀那家（`opencode-ember` 不会连累 `opencode` 和它写的同一家 `pi`）。只写家名照旧排全家（含各档），审查、验收避开作者那家也照旧。没点名的角色在候选里均着派，只数最近 24 件。

## 额度用完，到点接着跑
订阅有 5 小时、每周这类限额。启动脚本发现额度用完时，往 `<输出目录>/cooldown` 写一行 `<恢复时刻的 epoch 秒> <原因>`，非零退出。`fac` 接着做这几件：
- 记进 `~/.config/factory/cooldown/<工人>`，所有项目的 `fac next`、泵都先绕开这家，过点自动恢复。
- 中途撞过限流（输出目录留下 `ratelimit.txt`）也算“额度快用完”：记在 `~/.config/factory/near-limit/<工人>`，一段时间内新活先给别家，不等彻底用完才换（`FAC_NEAR_LIMIT_S` 可改，缺省半小时）。
- 被打断的活不丢：进度留在工作树，到点自己接着派（错开几十秒，免得一起挤上去）。等额度时不占机器。
- 不想等：换一家派同名活，原来等着的那份自己退出。
- 缺省最多等 6 小时（`FAC_QUOTA_WAIT_H`），同一件最多接 5 次；超过就退出 75，换一家。`fac health` 列着谁在等、到几点、哪件没人等了。

每分钟请求数这类短限流不归这里管，启动脚本自己等一两分钟续上就行。

## 可选：看得见步数
有的工人干完才写输出，`fac watch` 会误以为卡死。放一个可执行的 `~/.config/factory/ext/pulse-<名字>`：收到进程号，输出“`<走了几步> <最后一步的时间戳>`”。**只数真动手的步**（跑命令、读写文件）；请求模型、重试、空回复都不算，不然卡住了也看不出来。

## 可选：远程打工机
- 登记：`~/.config/factory/places` 一行一处，写法见 `scripts/places/README.md`（旧的 `hosts` 也认）。远程机只装工人 CLI 和登录态，不放代码平台凭据；非交互 ssh 不带 `~/.local/bin`，驱动和探测都会补它。
- 通用驱动在 `scripts/drivers/`：`remote.sh` 接 host/shared，也接只带 connect 的场所插件。它实现 `probe/push/prepare/start/poll/pull/destroy`；`run` 只是兼容组合命令。`push` 把整份 kit 推到临时目录、检查能执行了再整体换名，两件同时推同一处不互相覆盖；`prepare` 是闸：远程有这家工人的命令，启动脚本实现了 `--probe` 的在它的沙箱里把工具真跑一遍，这件活要的工具（`FAC_NEED_TOOLS`）缺了就失败；任务书点名的提交、分支（`FAC_MATERIAL`）都推成远程裸仓库的 `fac/mat-<提交号>`（各推各的，不强推共用名），克隆里缺了也失败，按材料报（不冷却，契约见 `remote.sh` 文件头）。`~/.config/factory/ext/remote.sh` 存在时优先，给还没搬完的本机接法留口；它没有单独的 `prepare` 这一步，当它不探，要构建工具的远程活不放（删掉旧接法就改用仓库的 `remote.sh`）。插件自带的 driver 会不会探，只在它 `meta` 的 `probe=yes` 里声明（不扫源码）；声明了就得在 `prepare` 的标准输出打一行 `FACBOXJSON {"state":…,"rc":…,"facts":…,"tools":…}`，`fac run` 记进缓存，要构建工具的活没有这一行有效的就当 `prepare` 失败。
- 契约写在驱动文件头：fac 传场所连接方式、工作树、任务书、输出目录和工人脚本；驱动不写 `out/rc` 和 `cost.jsonl`，都由 `fac run` 主体写。仓库不认识的场所类型由本机插件接，见 `scripts/places/README.md`「场所插件」。
- 远程机不用配提交署名：`remote.sh start` 把主控机作者工作树的 `user.name`、`user.email`（`git config` 的生效值）写进远程克隆的本地 config，不碰远程全局配置。主控机自己没配的不写，`fac run` 的输出里提示一行。
