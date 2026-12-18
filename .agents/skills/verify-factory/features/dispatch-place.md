# 选场所的说明行和排队提示

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac run` 选定后打一行（放哪、规则、授权、出局、改法） | 本文件覆盖 |
| 本机命令行 × 排队提示（第几位、在等什么） | 本文件覆盖 |
| 远程/共享/插件场所 × 说明行里的 migrate、policy 授权 | 还没写，改了先补 |
| `fac plan` 的决定行和容量/在用/预留明细 | 还没写，改了先补 |

## 怎么到这里

`fac run`（`fac go` 是别名，`fac accept` 内部也走它）选定场所后，工人启动之前就打这一行；活排不上时每轮重估后打排队行。验收里不改用户项目：用 `ctl setup` 的假项目和假工人，只需要本机一处场所。

## 怎么操作

照 `../SKILL.md` 的“启动”“操作”“证据”三节逐字执行。本功能特有、要额外核对的（环境变量那串和“操作”一节相同）：

```bash
grep -q '^放置：本机' "$VF_EV/run.txt"
grep -q '规则：' "$VF_EV/run.txt" && grep -q '授权：本机不用授权' "$VF_EV/run.txt"
grep -q 'FAC_LOCAL_RUN=on 只在本机' "$VF_EV/run.txt" && grep -q 'FAC_HOST=名 限定一处' "$VF_EV/run.txt" && grep -qF 'FAC_PLACE_DENY=名,类型,* 禁去' "$VF_EV/run.txt"
grep -q '^放置：' "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/placement.txt"
FAC_LOCAL_RUN=on <同上那串环境> bash "$FACTORY_ROOT/scripts/fac" plan smoke fakealpha 审查 > "$VF_EV/plan.txt" 2>&1
grep -q '^放置：本机。设了 FAC_LOCAL_RUN=on，只看本机' "$VF_EV/plan.txt"
```

排队行要本机放不下才出现：往 `$VF_HOME/.config/factory/leases/` 写一条本机占满的登记（照 `scripts/placing.py` 的 `write_lease`，进程号用活着的一个），`FAC_QUEUE_MAX=2 FAC_QUEUE_POLL=0.2 fac run …` 再派一件，输出里要有 `排队：第 1 位` 和 `在等空位：本机（`，退出码 75。

## 容易看错的地方

- 说明行只有一行：`放置：` 放哪、收窄设置（`note` / `probe_note`）、规则、授权、也能放/出局、改法都在这行里（有交代时才出现对应字段）；只看到 `== <工人> <活名> 退出 0` 不算，它前面必须有 `放置：` 开头的那一行。
- 项目 `.factory/config` 写 `FAC_PLACE_DENY=本机/local` 时普通任务照旧被拦；只有 `类型：园丁` 且显式写 `场所：local` 或 `场所：本机` 的任务在本机放行，说明行里会注明「园丁任务读本机台账，豁免项目本机排除」。
- “也能放”是过得去、只是排在后面的场所；“出局”才带原因。别处都能放时没有“出局”这一段。
- 收窄是哪个设置起的作用写在“放置”后面：`FAC_LOCAL_RUN=on` 最先，其次用户写的 `FAC_HOST`。设了 `FAC_LOCAL_RUN=on` 时 `FAC_HOST` 不再生效。
- 排队行只在头一回和内容变了时打，不是每 30 秒一行；`placement.err` 里留档，泵靠它认“排队超过”。
- 自检环境设了 `FAC_NO_QUEUE`，放不下会直接退回本机，说明行写的是“设了 FAC_NO_QUEUE”，不是排队行。
