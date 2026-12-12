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
| `dsh` | DeepSeek Harness 的 `dsh headless`，从标准输入读任务书，使用工作区沙箱 | 支持独立派工、工作区写入和报告检查 |
| `agy` | Google Antigravity 的 `agy acp --sandbox`，可设 `FAC_AGY_MODEL` | 支持独立会话，离线自检使用模拟回复 |
| `codex` | Codex CLI 的 `codex exec` | 支持独立工作树并行派工，离线自检使用模拟回复 |

装了对应命令的自动算在内。只想用其中几家，在 `~/.config/factory/config` 写 `FAC_ENGINES=claude devin`。

> **工人没人看着，会自己执行命令**。先确认账号、费用、任务书内容和可操作范围。机器上有重要的东西，就放进容器或用 `scripts/box/` 上沙箱再跑。

## 从 Orca 找到同一个工人

`orca agent installed --environment local --json` 只说明 Orca 能找到入口。Orca 的 `antigravity` 对应工厂的 `agy`，不等于独立的 `gemini` 命令。另三家的名字都是 `zcode`、`dsh`、`codex`。工厂直接调用本机的命令行工具，使用各自已有的配置，不读取 Orca 的托管账号。工具能启动不代表有模型权限。

DeepSeek 使用 `--permission-mode workspace-write --approval-policy never`，不会自动给共享 Git 目录加写权限。Antigravity 通过标准输入发送任务书，每次新建独立会话，拒绝自动批准权限请求。不要假设会继承 Orca 的登录和会话设置。任务书不要包含密钥。

## Codex 主管和工人

- 主管用 `~/.agents/skills/factory`，软链接也认。独立检出或两个入口共用一份目录时，显式指定 `FAC_LEAD=codex` 或 `FAC_LEAD=claude`。在项目里跑 `fac agents`，只查候选脚本和内置命令。设过 `FAC_ENGINES` 的，自动选人只在名单里选。显式派工仍可点名其他脚本。
- 工人要另装并配置 Codex CLI。用 [codex exec](https://developers.openai.com/codex/noninteractive/) 的 `--ephemeral --sandbox workspace-write`，可设 `FAC_CODEX_MODEL`。审查和验收也要写笔记、证据，只读要求靠任务书约束。临时会话仍有工厂报告和诊断日志。
- 写完却没提交（如沙箱保护 Git 元数据），作者任务返回失败，改动留在原工作树。主管检查差异和测试，再按授权本地提交。不要放宽整个沙箱。若由 Codex 在工厂外写代码，验收时显式传 `FAC_AUTHOR=codex`。
- 只在本机派工用 `FAC_LOCAL_RUN=on fac run codex <活名> <工作树> 900 调研`。这个开关让 `plan/go/run` 不走云端、远程机器或自动备份。模型本身仍可能联网计费，直接调用 `fac cloud`、`fac ci`、`fac land` 另需授权。

## 验收要换一家
`fac accept` 按引擎名拦同家自验。别名、换模型、原生子 Agent 都不能证明独立。审查用 `fac next 审查 --not <作者引擎>` 选人，主管再核对。原生子 Agent 不进 `fac watch`、派工统计或验收回执。

## 可选：看得见步数
有的工人干完才写输出，`fac watch` 会误以为卡死。放一个可执行的 `~/.config/factory/ext/pulse-<名字>`：收到进程号，输出“`<走了几步> <最后一步的时间戳>`”。**只数真动手的步**（跑命令、读写文件）；请求模型、重试、空回复都不算，不然卡住了也看不出来。

## 可选：远程和云端
- `~/.config/factory/hosts`：一行一台，`<ssh 名字> <能跑的工人,用逗号隔开>`。同时要有 `ext/remote.sh`，由 `fac run` 读进来执行：把活送到 `$FAC_HOST`，干完取回来，退出码放进 `rc`。只读的活还要带上 `$nd`（工人边查边记的目录），干完带回来。
- `~/.config/factory/ext/cloud.sh`：云端工人，实现 `status`、`run`、`wait`、`free` 四个子命令。
