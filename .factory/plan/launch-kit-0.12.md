# 0.12 外部冷启动首发包（Launch Kit）

> v0.1 · 2026-12-20 · 维护：主控 · 配合 `v0.12.0` 正式版 + GitHub Pages 机械线稿官网上线使用（所有数据均为本仓实测与脱敏样本）

## 0. 发布前核对清单
- [ ] `v0.12.0` 正式版已推 `main`/`stable` 且 npm 包 `@destinydw/agent-factory` 可 `npx @destinydw/agent-factory --demo` 直跑；
- [ ] GitHub Pages 官网 `https://dwdestiny.github.io/agent-factory/` 已自动部署并填入仓库 `Homepage`；
- [ ] 仓库 Social Preview（1280×640 机械线稿）已生效；
- [ ] 准备好 16 秒高清演示视频（`_tmp/batch2-seed/demo-pipeline.mp4`）供 X / 掘金 / 少数派嵌入。

---

## 1. Show HN（Hacker News）

**Title**:
`Show HN: Agent Factory – Turn Claude Code / Codex into a parallel multi-agent software factory`

**Text**:
> Hi HN,
>
> I built **Agent Factory**, an open-source engineering workflow & CLI (`fac`) that turns a single coding agent (Claude Code, Codex, or Antigravity) into a parallel software factory:
>
> - **Hard-gated DAG splitting**: `fac add` blocks oversized briefs (>600 LOC or >10 scopes) and detects unchained file overlaps before dispatching workers into isolated git worktrees.
> - **Cross-model verification**: The model that writes code never approves its own merge. An independent model reviews the diff, runs acceptance tests, and bounces failures onto an automatic rework rail with machine-checked evidence receipts.
> - **Dual-Track UI**: Your strongest model + design subagents freeze `tokens.json` and 6 UI states before parallel workers build; `fac ui gate` blocks hard-coded colors.
> - **Incremental CI + Batch Land**: Per-branch impact mapping cuts branch CI time by 40–78%, while `fac land --batch` merges 3–5 verified branches in a single full dual-platform (Ubuntu + macOS) CI run.
> - **Single-instance patrol**: One lightweight daemon monitors all repos on the machine with fail-closed secret sanitization before any bug draft leaves the box.
>
> You can try the full pipeline locally in 30 seconds with **zero API keys** (it spins up a temp sandbox repo, runs 3 parallel worktrees, triggers a QA rejection & fix, runs incremental tests, batch-merges, and opens a 5-tier telemetry board):
>
> ```
> npx @destinydw/agent-factory --demo
> ```
>
> Live interactive 5-tier board & mechanical assembly-line tour: https://dwdestiny.github.io/agent-factory/
> GitHub (MIT): https://github.com/DwDestiny/agent-factory
>
> Happy to answer questions on worktree isolation, dynamic quota routing, or why we replaced prose prompt rules with hard CLI gates!

---

## 2. Reddit（`r/ClaudeAI` / `r/LocalLLaMA` / `r/vibecoding`）

**Title**:
`I got tired of Claude Code burning my weekly quota on serial grunt work and grading its own homework — so I open-sourced Agent Factory (30s zero-API-key demo)`

**Body要点**：
1. 痛点直击：单兵聊天模式烧光周额度、自己写自己说“测试通过”、多分支冲突不断；
2. 解法三板斧：主管只定目标与拆活（周额度降到 ~7%）+ 隔离 worktree 并行 + 跨模型审验回执 + 增量 CI 合批；
3. 30 秒零密钥试玩命令 `npx @destinydw/agent-factory --demo` + 在线可点五层看板链接 + 附上机械线稿动图/视频；
4. `r/LocalLLaMA` 版重点突出**免登录免费 OpenCode 工人**与跨模型混合调度（高智商模型把关 + 便宜/免费模型并行搬砖）。

---

## 3. X / Twitter Thread（配 `demo-pipeline.mp4`）

- **Tweet 1 (Hook + Video)**：
  `Single AI coding agents hit 3 walls fast: serial speed, self-graded bugs, and burned weekly quotas.`
  `We open-sourced Agent Factory: 1 lead directs, parallel workers build in isolated git worktrees, a different model verifies with machine receipts, and batch CI ships 3–5 branches in 1 pass.`
  `Try it in 30s with $0 / no API keys:`
  `npx @destinydw/agent-factory --demo`
  `https://dwdestiny.github.io/agent-factory/` [Attach `demo-pipeline.mp4`]
- **Tweet 2 (Architecture)**：拆活硬闸（≤600 LOC）+ 双轨 UI 冻结（`tokens.json`）+ 红色返工轨；
- **Tweet 3 (Live Board & Numbers)**：贴上实机五层决策看板截图与在线交互链接（`demo-board.html`）；
- **Tweet 4 (CTA)**：MIT 开源，`npx skills add DwDestiny/agent-factory -g`，欢迎提 PR 上贡献者墙！

---

## 4. 中文社区（V2EX / 掘金 / 少数派）

**标题**：
`开源了一个把 Claude Code / Codex 变成「软件工厂」的工具：隔离 worktree 并行开发 + 跨模型交叉验收 + 增量 CI + 五层看板（30 秒零密钥本地可试玩）`

**结构**：
1. **30 秒先看效果**：直接给 `npx @destinydw/agent-factory --demo` 和机械线稿官网/在线可点五层看板链接，不废话；
2. **真踩过的坑怎么变成硬护栏**：为什么「散文规则」拦不住 Agent → 升级成 `fac add` 拆活硬闸、独立 `fac accept` 回执、`fac ui gate` 令牌扫描、`fac land --batch` 合批与全机单实例巡检；
3. **成本与效率实测**：最强模型只做主幕僚把关（周额度压到 ~7%），重体力并行交给高性价比或免登录免费 OpenCode 工人；
4. **开源与安全红线**：MIT 协议、本地配置与公开仓严格隔离、失败关闭脱敏扫描；欢迎 Star / PR / 体验反馈。

---

## 5. 导航榜与目录提交通道
- `awesome-claude-code`（PR 提交至 Workflow / Multi-Agent 分类）
- `awesome-ai-agents` / `awesome-coding-agents`（强调 MIT + 30s zero-key demo + live board）
- Agent Skills 官方目录（`npx skills add DwDestiny/agent-factory -g`）
