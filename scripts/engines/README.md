# 工人怎么接

一家工人就是一个可执行脚本，文件名就是工人的名字。放 `~/.config/factory/engines/`（自己的）或本目录（随 skill 带的），前者优先。

## .kit 清单（远程打工用）
启动脚本若引用主控机上的外部文件（比如一行包装 `exec bash "$HOME/.../x-run.sh"`），在启动脚本旁边放一份 `<引擎>.kit`：每行一个要带上的目录或文件，允许 `$HOME/`、`${HOME}/`、`~/` 或绝对路径，`#` 注释和空行忽略。推远程时只拷清单里列的（进 `kit/refsN`），启动脚本和拷过去的文件里对这些路径的引用改写成远程 kit 路径；清单之外的路径一律不碰——登录态目录、缓存是远程机自己那份的事。清单项是整个 HOME、根目录、符号链接、或超过 50M 的目录会报错停下。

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

## 随带的
| 名字 | 用的命令 | 状态 |
|---|---|---|
| `claude` | Claude Code 的 `claude -p` | 实测过 |
| `devin` | Devin CLI 的 `devin -p` | 实测过 |
| `pi` | Pi Coding Agent 的 `pi -p`，要 Node.js 22.19 以上；指定 `FAC_PI_PROVIDER` 时要同时写 `FAC_PI_MODEL` | 实测过 |
| `zcode` | ZCode CLI 的 `zcode -p` | 实测过 |
| `dsh` | DeepSeek Harness 的 `dsh headless`，工作区沙箱，用 `--add-dir` 放开主仓库的 git 目录好提交 | **照文档写的，没实测** |
| `agy` | Google Antigravity 的 `agy acp`，每件活新开会话，权限请求自动放行，可设 `FAC_AGY_MODEL` | 实测过（写文件并提交） |
| `codex` | Codex CLI 的 `codex exec --ephemeral`，可设 `FAC_CODEX_MODEL` | 实测过 |

装了对应命令的自动算在内。第一次用工厂时，主幕僚会跑 `fac agents` 和 `fac resources`，把能用的工人和机器列给你看；你说用哪几家，它用 `fac agents use <名字…>` 记下（写进 `~/.config/factory/config` 的 `FAC_ENGINES`）。

> **工人没人看着，会自己执行命令**。先确认账号、费用、任务书内容和可操作范围。机器上有重要的东西，就放进容器或用 `scripts/box/` 上沙箱再跑。

## Codex、Antigravity 当主管
- 谁当主管：写了 `FAC_LEAD=codex|claude` 就听它；在 Claude Code 里跑的是 claude；从 `~/.agents/skills/factory` 这条路径叫的是 codex。不看文件实际放在哪：`npx skills add` 会把正本放进 `~/.agents`，再软链接给 Claude。
- Codex、Antigravity 当主管都实测走通过。从 `~/.agents/skills` 叫的都按 codex 那一套提示。它们不读会话历史，`fac said`、`fac skills` 用不了，巡园时在当前会话核对用户纠正，记进台账后 `fac said --reviewed`。
- 只在本机派工用 `FAC_LOCAL_RUN=on fac run …`：不走云端、远程机器，也不推备份。工人自己照样会联网、计费。

## 验收要换一家
`fac accept` 按引擎名拦同家自验。别名、换模型、原生子 Agent 都不能证明独立。审查用 `fac next 审查 --not <作者引擎>` 选人，主管再核对。原生子 Agent 不进 `fac watch`、派工统计或验收回执。

## 可选：看得见步数
有的工人干完才写输出，`fac watch` 会误以为卡死。放一个可执行的 `~/.config/factory/ext/pulse-<名字>`：收到进程号，输出“`<走了几步> <最后一步的时间戳>`”。**只数真动手的步**（跑命令、读写文件）；请求模型、重试、空回复都不算，不然卡住了也看不出来。

## 可选：远程和云端
- `~/.config/factory/hosts`：一行一台，`<ssh 名字> <能跑的工人,用逗号隔开>`。远程机只装工人 CLI 和登录态，不放代码平台凭据；非交互 ssh 不带 `~/.local/bin`，驱动和探测都会补它。
- 通用驱动在 `scripts/drivers/`：`remote.sh` 接 host/shared/devin-box，`cloud.sh` 接 devin-agent。它们实现 `probe/push/prepare/start/poll/pull/destroy`；`run/wait` 只是兼容组合命令。`~/.config/factory/ext/` 里同名文件存在时优先，给还没搬完的本机接法留口。
- 契约写在两个驱动文件头：fac 传场所连接方式、工作树、任务书、输出目录和工人脚本；驱动不写 `out/rc` 和 `cost.jsonl`，都由 `fac run` 主体写。云端位号和 `devin-` 会话号都认，真值只放 `~/.config/factory/cloud-slots`。
- 远程机不用配提交署名：`remote.sh start` 把主控机作者工作树的 `user.name`、`user.email`（`git config` 的生效值）写进远程克隆的本地 config，不碰远程全局配置。主控机自己没配的不写，`fac run` 的输出里提示一行。
