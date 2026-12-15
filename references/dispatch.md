# 派工

## 派之前
- **三问闸**，答不上一问就不派：完成条件列得全吗？每个事实标了出处（文件:行、命令输出）或“未核”吗？附了真环境的输出样子吗？
- 任务书照 `assets/templates/brief-author.md` 写，带上台账里同类的错。不写步骤和自己猜的病因。
- 时限和“资源：cpu=<核> mem=<GB>”各写一行。
- 沙箱工人只看得到自己的工作树：外部资料先拷进 `_ref/`（写进 `.git/info/exclude`）。
- 工人在跑时，不动它的工作树。

## 选谁、放哪
- `fac next <角色> --not <作者那家>` 选人；`fac run` 选场所、排队到结果，打一行放哪、怎么改（细看 `scripts/places/README.md`）；`go` 是别名，`plan` 同调不登记。
- “需要：node java docker”可省，省则按项目猜，猜的只排序不硬拦；轻活不猜。
- **并行**：互不相干的活默认一起派，放不下的由 `fac run` 排队。
## 派出去以后
- 起泵代替守着单件：任务书放 `.factory/queue/<活名>/`（格式见 `scripts/pump.py` 文件头），用宿主后台起 `fac pump`（不用 `&`、`nohup`）。泵先试放，等位不罚。退出就是有事：最后一行 `叫醒：<原因>：<要做什么>`，做完再起泵。
- **慢不等于卡死**：`fac health` 步数还涨就等着。确认卡死才换一家；再卡就拆小重派。报告只读结论和阻断、中等问题。额度尽了换一家。

## 机器和工人
- 工人每家一个启动脚本，至少两家；远程打工机、插件场所可选。接法在 `scripts/engines/README.md`（含 `--probe`）、`scripts/places/README.md`；驱动在 `scripts/drivers/`，远程机器不放代码平台凭据。
- 机器上还有别的仓库或凭据时，用 `scripts/box/devin` 包一层，派工前后用 `scripts/box/repos-check` 核别的仓库没动。
