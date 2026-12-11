# 工人怎么接

一家工人就是一个可执行脚本，文件名就是工人的名字。放 `~/.config/factory/engines/`（自己的）或本目录（随 skill 带的），前者优先。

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
| `pi` | Pi Coding Agent 的 `pi -p`，要 Node.js 22.19 以上；指定 `FAC_PI_PROVIDER` 时要同时写 `FAC_PI_MODEL` | 贡献者在 macOS 上实测过 |
| `zcode` | ZCode CLI 的 `zcode -p` | 贡献者在 macOS 上实测过 |
| `codex` | Codex CLI 的 `codex exec` | **照文档写的，没实测** |

装了对应命令的自动算在内。只想用其中几家，在 `~/.config/factory/config` 写 `FAC_ENGINES=claude devin`。

> **工人没人看着，会自己执行命令**。随带的脚本都跳过了权限确认。机器上有重要的东西，就放进容器或用 `scripts/box/` 上沙箱再跑。

## 验收要换一家
“换一家”看的是脚本名字。想省事，可以把同一个命令行配不同模型写成两个脚本，但同一家模型容易犯同样的错，效果打折。

## 可选：看得见步数
有的工人干完才写输出，`fac watch` 会误以为卡死。放一个可执行的 `~/.config/factory/ext/pulse-<名字>`：收到进程号，输出“`<走了几步> <最后一步的时间戳>`”。**只数真动手的步**（跑命令、读写文件）；请求模型、重试、空回复都不算，不然卡住了也看不出来。

## 可选：远程和云端
- `~/.config/factory/hosts`：一行一台，`<ssh 名字> <能跑的工人,用逗号隔开>`。同时要有 `ext/remote.sh`，由 `fac run` 读进来执行：把活送到 `$FAC_HOST`，干完取回来，退出码放进 `rc`。只读的活还要带上 `$nd`（工人边查边记的目录），干完带回来。
- `~/.config/factory/ext/cloud.sh`：云端工人，实现 `status`、`run`、`wait`、`free` 四个子命令。
