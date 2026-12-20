<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/hero-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/hero-light.svg">
  <img src="assets/images/hero-light.svg" alt="智能体工厂：主幕僚只动嘴，多路并行工人写代码，异族模型真用一遍验过再合" width="100%">
</picture>

<p align="center">
  <a href="#快速上手"><img src="https://img.shields.io/badge/npx-30%E7%A7%92%E9%9B%B6%E5%AF%86%E9%92%A5%E8%AF%95%E7%8E%A9-FF5A1F?logo=npm&logoColor=white" alt="30 秒零密钥试玩"></a>
  <a href="https://github.com/DwDestiny/agent-factory/releases"><img src="https://img.shields.io/github/v/release/DwDestiny/agent-factory?color=141922&label=%E7%89%88%E6%9C%AC" alt="版本"></a>
  <a href="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml"><img src="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml/badge.svg" alt="自检"></a>
  <a href="https://github.com/DwDestiny/agent-factory/stargazers"><img src="https://img.shields.io/github/stars/DwDestiny/agent-factory?color=10B981&label=Stars" alt="GitHub Stars"></a>
  <img src="https://img.shields.io/badge/license-MIT-141922" alt="MIT 许可">
  <img src="https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-Linux%20%7C%20macOS-141922" alt="平台：Linux | macOS">
</p>

**把 Claude Code、Codex 或 Antigravity 从单兵写手升级成多智能体软件工厂。** 最贵的模型只坐指挥台——想清楚需求、拆并行任务、核验收证据、拍板合并；便宜且高速的并行工人在隔离 `git worktree` 里同时施工，另一家独立模型真用一遍验过才给合并，所有规矩全写进拦截脚本。

```bash
npx agent-factory --demo                  # 30 秒零密钥本地沙箱体验全流程
npx skills add DwDestiny/agent-factory -g # 一键安装（Claude Code / Codex / Antigravity）
```

[在线交互官网](https://dwdestiny.github.io/agent-factory/) · [动态演示](#流水线实景演示) · [单兵 vs 工厂](#单兵-ai-vs-智能体工厂) · [6 工位架构](#6-工位流水线架构) · [五层看板](#五层决策实时看板) · [快速上手](#快速上手) · [常用命令](#常用命令) · [项目徽章](#built-with-agent-factory) · [贡献者墙](#贡献者墙)

---

## 流水线实景演示

<img src="assets/images/demo-pipeline.webp" alt="智能体工厂极简机械线稿动态演示：拆活硬闸、3 路并行工作树机械臂、异族卡尺质检拦截缺陷并沿红轨弹回返工再过检、增量 CI 与五层看板" width="100%">

*一句需求落入进料斗 → `fac add` 拆活硬闸核零重叠地盘 → 3 条隔离工作树机械臂并行施工 → 异族模型在 QA 卡尺龙门实测抓出缺陷（`FAIL · F1`）并沿红色返工轨打回修复、复验亮绿灯（`VERIFIED ✓`）→ 增量 CI 只扫受影响分片 → 一次合批上主线并刷新五层看板。*

---

## 单兵 AI vs. 智能体工厂

| 维度 | 单兵编程 AI | 智能体工厂（Agent Factory） |
|---|---|---|
| **主控额度消耗** | 最贵的模型自己改每一行代码、跑测试 | **Claude Max 周额度仅用 7%**（实测 4 个项目并行跑一整夜） |
| **并行吞吐** | 串行一件接一件，大需求易滚成巨石改动 | **3–6× DAG 最大并行**，`fac add` 默认拆活硬闸（≤ 600 行、≤ 10 地盘）与入队冲突预警 |
| **质量与验收** | 作者自己给自己打分，一用就坏 | **异族模型独立审查 + 真用留证验收**（`fac receipt`）；仅装一家时用同家新会话并显式标注 |
| **规则执行力** | 写给 AI 看的散文提醒，忙起来必忘 | **全部落成可执行硬闸**：未验收、硬编码野色值、主线坏、涉密快照一律合不进去 |
| **CI 速度与抗抖** | 改两行也跑全量矩阵，单分片抖动白等 | **增量 CI**（`.factory/impact.json`）+ 少量分片失败自动 **1 次重跑再二分** + 漏检熔断 |
| **多项目运维** | 满屏开终端手动盯活、忘挂监听就停摆 | **全机唯一调度室 + 同进程跨项目巡检**（`fac dispatch` / `fac patrol`）、五层看板 `fac board` 与升级增量对齐 `fac adopt` |

---

## 6 工位流水线架构

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/arch-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/arch-light.svg">
  <img src="assets/images/arch-light.svg" alt="智能体工厂 6 工位架构图：规划与拆活硬闸、全机单实例调度池、多工作树并行机械臂、异族质检龙门与自动返工轨、增量 CI 激光通道、合批发版与自动巡检" width="100%">
</picture>

- **全链路一条龙（从哪步开始都行，想跳就跳）**：`/factory-define`（定义业务）→ `/factory-worth`（必要性，可选）→ `/factory-map`（角色与泳道图）→ `/factory-design`（架构与版本规划）→ `/factory`（并行开发、独立审验、合批）→ `/factory-trial`（挑剔用户发版前体验）→ `fac fulltest`（大版本前测试账户走遍能通/能用/好用/好看四维）。
- **双轨专业 UI 协作**（`assets/design-team/dual-track.md`）：主幕僚用最强模型带设计团队先在 `.factory/design/<模块>/` 冻结设计令牌、交互态与高保真样板；工厂工人并行实现；`fac ui gate` 在合并前硬核设计冻结、禁野色值与双宽截图量数。
- **零额外进程跨项目自巡检**：全机永远只跑 1 个常驻调度室，同进程内置 `fac patrol` 定时巡检所有在册项目（死租约清理、阻塞告警合并推送、工厂内部 Bug 经白名单脱敏与 `sanitize.py` 复扫后经 `fac issue-report` 按 `ask`/`auto`/`off` 上报）。
- **升级自动增量对齐**：工厂升级重启后自动唤醒正在运行的活跃项目主控，跑 `fac adopt` 一眼看清 `旧版 → 新版` `CHANGELOG` 增量与本项目缺失规范，补齐后 `fac adopt --done` 一键勾销过期。

---

## 五层决策实时看板

`fac board` 生成零依赖的离线自包含 HTML；`fac board --serve` 仅在 `127.0.0.1:8790` 起本地实时看板，内置浅/深双主题、多时间窗（`1d`/`7d`/`30d`）、按项目筛选、版本对比与一键导出复盘 `.md`/JSON（与 `fac report` 共用 `schema: 2` 同源口径）。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/board-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/board-light.png">
  <img src="assets/images/board-light.png" alt="智能体工厂五层决策看板：北极星 KPI 决策卡、验收一次过率、交付节拍、失败浪费与真绕闸、缓存命中与增量省时、实时机器池与并行在跑队列" width="100%">
</picture>

---

## 快速上手

### 1. 30 秒零密钥本地沙箱体验
不花 API 费用、不连远程机、不碰你的真实仓库：

```bash
npx agent-factory --demo
```

命令会在临时沙箱自动建一个真 Git 仓库，跑通 3 路并行工作树施工 → 独立验收抓出缺陷并返工过检 → 增量 CI → 一次合批 → 生成可直接在浏览器打开的五层看板 HTML。

### 2. 一键安装（支持 Linux 与 macOS）

| 主管 CLI | 安装命令 | 在项目里启动 |
|---|---|---|
| **Claude Code** | `npx skills add DwDestiny/agent-factory -g`（或 `npx agent-factory`） | `/factory 我想做一个……` |
| **Codex CLI** | `npx agent-factory --codex` | `$factory 我想做一个……` |
| **Antigravity** | `npx agent-factory --antigravity` | 直接说：`开工厂。我想做一个……` |
| **测试版通道** | 末尾加 `--beta`（如 `npx agent-factory --beta`） | 随时用 `fac update beta` 切换 |

环境依赖：`git`、`bash`、`python3`、`node >= 18`（GitHub PR/CI 自动化需 `gh`；界面截图需 Chrome/Chromium）。

### 3. 项目首次接入
在项目根目录运行 `~/.claude/skills/factory/fac`（或 `~/.agents/skills/factory/fac`，下简称 `fac`）：

```bash
fac agents            # 扫描已装工人、计费档位与各窗口额度
fac resources         # 探测本机与可选远程打工机工具链/资源
fac start             # 一次一步引导建齐项目目标、版本与验收 skill
fac hook install      # 装上客户端 Stop 钩子，防止有活在跑却漏挂监听
fac dispatch join && fac dispatch on   # 接入全机唯一常驻调度室
```

> **选人与免费工人（可选）**：派活任务书里引擎默认不写，由调度室按计费、额度与健康分自动挑。想零成本加免费工人，可装 OpenCode（`curl -fsSL https://opencode.ai/install | bash`，不用登录，默认 `opencode/deepseek-v4.1-flash-free`；官方说明 *OpenCode does not store any of your data*）。免费模型可能突然下架，建议至少装两个不同模型的免费工人（接法见 [scripts/engines/README.md](scripts/engines/README.md)）。

---

## 常用命令

| 要做什么 | 命令 |
|---|---|
| 30 秒零密钥本地试玩 | `fac demo [--fast] [--no-open] [--out <目录>] [--json]` |
| 一屏看全厂与项目体检 | `fac health [--holds] [--full] [--json]` |
| 五层实时 / 离线看板 | `fac board [--out <文件>] [--serve [端口]]` |
| 一键复盘与版本对比 | `fac report [--all] [--days N\|--period day\|week\|month] [--ver <版>] [--compare prev\|vA..vB] [--md\|--json]` |
| 开工流程引导 | `fac start [--json] [--小活]` |
| 入队派活（带拆活硬闸与冲突预警） | `fac add <活名>`（`fac split --graph` / `--check-batch` 做 DAG 波次与热点分析） |
| 挂监听收合并叫醒 | `fac pump`（`fac hook install` / `status` / `heartbeat` / `watchdog`） |
| 全机单实例调度与效率基线 | `fac dispatch [status\|on\|off\|join\|share\|report --eff]` |
| 全机跨项目自动巡检与安全自愈 | `fac patrol [--once\|--fix\|--json]` |
| 升级工厂后按增量补齐项目规范 | `fac adopt [--done\|--json]` |
| 工厂内部故障脱敏开单管理 | `fac issue-report [list\|show\|send\|dismiss\|mode]` |
| 安全停掉本机/远程活并收 WIP | `fac stop <活名> [--reason <说明>] [--json]` |
| 盖验收回执并合并（单件或攒批） | `fac receipt <工作树> <活名>` → `fac land <工作树> <标题> <正文>`（`--batch` 少量分片失败先自动重跑 1 次再二分） |
| 界面截图、设计门禁与盲比 | `fac ui shots` · `fac ui gate freeze\|tokens\|verify` · `fac ui pair` |
| 仓库体检、架构耦合与公开仓转化检查 | `fac repo [--arch] [--json]` |
| 发版前体验、四维完整测试与放行 | `fac trial` · `fac fulltest` · `fac ready <外人审活名>` |
| 工人、新机体检、清理、更新与自检 | `fac agents` · `fac places init <名>` · `fac tidy` · `fac update` · `fac selfcheck` |

完整开关和自定义工人接法见 `fac help`、[SKILL.md](SKILL.md)、[scripts/places/README.md](scripts/places/README.md) 与 [scripts/engines/README.md](scripts/engines/README.md)。

---

## 安全边界与目前限制

- **凭据不出本机**：远程推送与可选 GitHub 中转按 `.factory/no-ship` 生成单提交脱敏快照并经 `scripts/sanitize.py` 扫描拦截（支持 `.factory/sanitize-allow` 与 `# fac-sanitize-ok` 白名单）；生图密钥留在沙箱外本机回环转发中。
- **硬闸替代散文**：工人沙箱内破坏性命令（`git push`、`git reset --hard`、`git stash`、`pkill`/`killall`）由 `scripts/engines/git-guard.sh` 拦截；所有删除、读数与终端清洗统一走 `scripts/boundary.py`。
- **当前限制**：目前支持 Linux 与 macOS（Linux systemd 提供资源限制与沙箱隔离；macOS 通过 `fac dispatch run` 前台常驻调度室）；巡园 `fac sweep` 仅在本机跑；`fac ui shots` 需本机有 Chrome/Chromium；直接执行 `gh pr merge` 可绕过本地合并闸，建议配合 GitHub 主线保护规则。

---

## Built with Agent Factory

如果你的开源项目也在用智能体工厂推进，欢迎把徽章贴进你的 README：

```markdown
[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-FF5A1F?style=flat-square&logo=github)](https://github.com/DwDestiny/agent-factory)
```

[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-FF5A1F?style=flat-square&logo=github)](https://github.com/DwDestiny/agent-factory)

## Star 趋势

<a href="https://star-history.com/#DwDestiny/agent-factory&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=DwDestiny/agent-factory&type=Date&theme=dark">
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=DwDestiny/agent-factory&type=Date">
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=DwDestiny/agent-factory&type=Date" width="100%">
  </picture>
</a>

---

## 致谢与许可

验收体系受 Lauren Tan（[@poteto](https://x.com/poteto)）的 [pstack](https://github.com/poteto/pstack)（`create-verification-skill` / `maintain-verification-skill`，MIT 许可，见 [NOTICE.md](NOTICE.md)）启发；过程打分与版本对照受 Warp 的 [Open Factory Spec](https://github.com/warpdotdev/open-factory-spec) 启发。本项目独立维护，与 pstack、Cursor 无隶属关系。

遵循 [MIT License](LICENSE) 开源；协作与安全指引见 [CONTRIBUTING.md](CONTRIBUTING.md)、[SECURITY.md](SECURITY.md) 与 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。

## 贡献者墙

**合进来一个 PR，你就上墙**，发版说明里也会点名感谢。

| 贡献者 | 做了什么 |
|:---:|---|
| <a href="https://github.com/McBonB"><img src="https://avatars.githubusercontent.com/u/71627420?v=4&s=160" width="80" alt="腹肌凡的头像"><br><b>腹肌凡</b></a> | 🥇 **第一位贡献者**<br>让工厂能在 macOS 上跑（[#2](https://github.com/DwDestiny/agent-factory/pull/2)）<br>接入 ZCode（[#2](https://github.com/DwDestiny/agent-factory/pull/2)）和 Pi（[#3](https://github.com/DwDestiny/agent-factory/pull/3)）两家工人 |
| <a href="https://github.com/Pidan0"><img src="https://avatars.githubusercontent.com/u/45560548?v=4&s=160" width="80" alt="升哥的头像"><br><b>升哥</b></a> | 让 Codex 也能当主管（[#4](https://github.com/DwDestiny/agent-factory/pull/4)）<br>接入 Antigravity 和 DeepSeek 两家工人（[#4](https://github.com/DwDestiny/agent-factory/pull/4)）<br>`fac agents` 列出能用的工人（[#4](https://github.com/DwDestiny/agent-factory/pull/4)） |
| **下一个是你？** | 接入一家新工人（[指南](scripts/engines/README.md)）、支持 Windows，或贡献一条通用踩坑教训（[候选教训](references/candidates.md)） |

<a href="https://github.com/DwDestiny/agent-factory/graphs/contributors"><img src="https://contrib.rocks/image?repo=DwDestiny/agent-factory" alt="所有贡献者的头像"></a>
