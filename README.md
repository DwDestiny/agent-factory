<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/hero-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/hero-light.svg">
  <img src="assets/images/hero-light.svg" alt="Agent Factory: One lead directs. Parallel workers build, cross-model QA proves it, scripts ship it." width="100%">
</picture>

<p align="center">
  <a href="#quick-start"><img src="https://img.shields.io/badge/npx-30s_zero--key_demo-FF5A1F?logo=npm&logoColor=white" alt="30s zero-key demo"></a>
  <a href="https://github.com/DwDestiny/agent-factory/releases"><img src="https://img.shields.io/github/v/release/DwDestiny/agent-factory?color=141922&label=release" alt="Release"></a>
  <a href="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml"><img src="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/DwDestiny/agent-factory/stargazers"><img src="https://img.shields.io/github/stars/DwDestiny/agent-factory?color=10B981&label=stars" alt="GitHub Stars"></a>
  <img src="https://img.shields.io/badge/license-MIT-141922" alt="MIT License">
  <img src="https://img.shields.io/badge/platform-Linux%20%7C%20macOS-141922" alt="Platform: Linux | macOS">
</p>

**Turn Claude Code, Codex, or Antigravity from a solo coder into a multi-agent software factory.** Your expensive model stays in the director's chair—specifying, splitting, reviewing evidence, and deciding merges—while parallel workers build in isolated `git worktrees`, an independent model family verifies every change hands-on, and deterministic scripts enforce every gate.

```bash
npx agent-factory --demo                  # 30s zero-API-key local sandbox demo
npx skills add DwDestiny/agent-factory -g # install for Claude Code / Codex / Antigravity
```

> [!NOTE]
> The skill's internal prompts and `fac` terminal output are in Chinese; you can talk to your lead agent in English.

[Interactive Site](https://dwdestiny.github.io/agent-factory/) · [Demo](#see-the-assembly-line-in-action) · [Why a Factory](#solo-ai-vs-agent-factory) · [Architecture](#6-station-architecture) · [Live Dashboard](#5-tier-live-dashboard) · [Quick Start](#quick-start) · [Commands](#essential-commands) · [Badge](#built-with-agent-factory) · [Contributors](#contributors-wall)

---

## See the Assembly Line in Action

<img src="assets/images/demo-pipeline.webp" alt="Animated mechanical blueprint of Agent Factory: split hard-gate, 3 parallel worktree arms, independent cross-model QA caliper catching a defect and routing it down the red rework rail, re-verifying green, incremental CI, and live 5-tier board." width="100%">

*One requirement enters the hopper → hard split gate checks zero-overlap scopes → 3 parallel worktree arms build simultaneously → a different model family clamps down in the QA caliper, catches a bug (`FAIL · F1`), bounces it back down the red rework rail, re-verifies `VERIFIED ✓` → incremental CI runs only impacted shards → batch land ships and updates the live 5-tier board.*

---

## Solo AI vs. Agent Factory

| Dimension | Solo Coding Agent | Agent Factory |
|---|---|---|
| **Lead quota burn** | Most expensive model edits every file & runs tests | **7% weekly Claude Max quota** across 4 parallel repos overnight |
| **Parallelism** | Serial 1-task-at-a-time loop | **3–6× DAG parallelism** enforced by `fac add` hard split gate (`≤ 600` lines, `≤ 10` scopes) |
| **Verification** | Author grades its own homework | **Different model family** runs hands-on acceptance + evidence receipt (`fac receipt`); same-family fresh session only when 1 worker exists |
| **CI & Merge Gates** | Written reminders agents forget under load | **Executable gates**: unverified work, wild UI color literals, broken main, or secret leaks cannot merge |
| **CI Cost & Flakes** | Full test matrix on every tiny edit | **Incremental CI** (`.factory/impact.json`) + auto **1× failed-shard rerun** before bisect + miss circuit breaker |
| **Operations** | Manual babysitting across terminals | **1 resident dispatcher + in-process cross-project patrol** (`fac dispatch`, `fac patrol`), live 5-tier `fac board`, and `fac adopt` upgrade sync |

---

## 6-Station Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/arch-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/arch-light.svg">
  <img src="assets/images/arch-light.svg" alt="Agent Factory 6-station architecture: Plan & Split Hard-Gate, Single-Instance Dispatch Pool, Parallel Worktree Arms, Cross-Model QA Gantry with Auto Rework Rail, Incremental CI Laser, and Batch Ship & Patrol." width="100%">
</picture>

- **Full delivery chain (start anywhere, skip anything)**: `/factory-define` (scope) → `/factory-worth` (ROI, optional) → `/factory-map` (roles & swimlanes) → `/factory-design` (architecture & version plan) → `/factory` (parallel build, cross-model QA, batch land) → `/factory-trial` (picky-user simulation) → `fac fulltest` (4-dimension test-account pass before major release).
- **Dual-track UI engineering** (`assets/design-team/dual-track.md`): Your strongest lead model + specialist design subagents freeze tokens, states, and golden mockups in `.factory/design/<module>/`; parallel workers implement; `fac ui gate` blocks hardcoded colors and missing dual-width screenshots before merge.
- **Zero-session cross-project patrol**: One resident dispatcher daemon per machine runs in-process `fac patrol` across every registered project—catching dead leases, stalled queues, and factory-owned bugs (strictly allowlist-redacted and rescanned by `scripts/sanitize.py` before drafting via `fac issue-report`).
- **Incremental upgrade sync**: When the factory updates and restarts, active project leads automatically receive an upgrade wake and run `fac adopt` to inspect the exact `CHANGELOG` delta and project gaps, then `fac adopt --done` to clear it.

---

## 5-Tier Live Dashboard

`fac board` builds a zero-dependency offline HTML dashboard; `fac board --serve` serves it locally on `127.0.0.1:8790` with light/dark themes, multi-window (`1d`/`7d`/`30d`), per-project filtering, version comparison, and one-click `.md` / JSON retrospective export (`fac report` shares the exact same `schema: 2` data contract).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/board-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/board-light.png">
  <img src="assets/images/board-light.png" alt="Agent Factory 5-tier live decision dashboard showing throughput, acceptance first-pass rate, delivery P50, failure waste, cache hit rate, machine pool, and active parallel jobs." width="100%">
</picture>

---

## Quick Start

### 1. Try the 30-second zero-API-key sandbox demo
No paid keys, no remote hosts, no changes to your real repositories:

```bash
npx agent-factory --demo
```

It spins up an isolated temporary git repository, runs 3 parallel worktree slices, catches & fixes a deliberate defect in cross-model QA, passes incremental CI, batch-merges, and outputs a live self-contained 5-tier `fac board` HTML report.

### 2. Install for your coding CLI (Linux & macOS)

| Host Lead CLI | Install Command | Start in Your Project |
|---|---|---|
| **Claude Code** | `npx skills add DwDestiny/agent-factory -g` (or `npx agent-factory`) | `/factory I want to build…` |
| **Codex CLI** | `npx agent-factory --codex` | `$factory I want to build…` |
| **Antigravity** | `npx agent-factory --antigravity` | Say: `start the factory. I want to build…` |
| **Beta channel** | Append `--beta` (e.g. `npx agent-factory --beta`) | Switch anytime with `fac update beta` |

Prerequisites: `git`, `bash`, `python3`, `node >= 18` (plus `gh` for GitHub PR/CI automation; Chrome/Chromium for `fac ui shots`).

### 3. First run in a repository
Run `~/.claude/skills/factory/fac` (or `~/.agents/skills/factory/fac`) from your repo root—referred to as `fac` below:

```bash
fac agents            # discover installed workers & billing/quota windows
fac resources         # probe local & optional remote worker machines
fac start             # guided step-by-step project onboarding
fac hook install      # install client Stop guard so active queues never go unattended
fac dispatch join && fac dispatch on   # join the single-instance machine dispatcher
```

> **Workers & free tier (optional)**: When queueing briefs, leave engine out by default—the dispatcher picks automatically by cost tier, quota, and health score. To add a free worker with no sign-in, install OpenCode (`curl -fsSL https://opencode.ai/install | bash`, default model `opencode/deepseek-v4.1-flash-free`; per official docs, *OpenCode does not store any of your data*). Free models can disappear without notice, so configure at least two free workers on different models (see [scripts/engines/README.md](scripts/engines/README.md)).

---

## Essential Commands

| Purpose | Command |
|---|---|
| 30s zero-API-key local sandbox demo | `fac demo [--fast] [--no-open] [--out <dir>] [--json]` |
| One-screen health check | `fac health [--holds] [--full] [--json]` |
| 5-tier live & offline dashboard | `fac board [--out <file>] [--serve [port]]` |
| One-command retrospective & version diff | `fac report [--all] [--days N\|--period day\|week\|month] [--ver <v>] [--compare prev\|vA..vB] [--md\|--json]` |
| Guided project onboarding | `fac start [--json] [--小活]` |
| Queue work with hard split gate & conflict warning | `fac add <task>` (`fac split --graph` / `--check-batch` analyzes DAG waves & hotspots) |
| Wait for combined review + acceptance + CI wakes | `fac pump` (`fac hook install` / `status` / `heartbeat` / `watchdog`) |
| Single-instance multi-project dispatcher & telemetry | `fac dispatch [status\|on\|off\|join\|share\|report --eff]` |
| Single-instance cross-project patrol & safe auto-heal | `fac patrol [--once\|--fix\|--json]` |
| Incremental rule & config sync after factory upgrade | `fac adopt [--done\|--json]` |
| Sanitized factory-bug drafting & reporting | `fac issue-report [list\|show\|send\|dismiss\|mode]` |
| Cleanly stop a local or remote job with WIP recovery | `fac stop <task> [--reason <note>] [--json]` |
| Record acceptance approval & merge (single or batch) | `fac receipt <wt> <task>` → `fac land <wt> <title> <body>` (`--batch` auto-reruns 1–2 flaky CI shards once before bisect) |
| UI capture, design token gate & blind A/B compare | `fac ui shots` · `fac ui gate freeze\|tokens\|verify` · `fac ui pair` |
| Repo checkup, architecture coupling & growth audit | `fac repo [--arch] [--json]` |
| Pre-release trial, 4D full test & release gate | `fac trial` · `fac fulltest` · `fac ready <review-task>` |
| Workers, places, cleanup & self-check | `fac agents` · `fac places init <host>` · `fac tidy` · `fac update` · `fac selfcheck` |

See `fac help`, [SKILL.md](SKILL.md), [scripts/places/README.md](scripts/places/README.md), and [scripts/engines/README.md](scripts/engines/README.md) for the complete reference and custom worker integration guide.

---

## Security, Sanitization & Current Limits

- **No secrets leave your machine**: Remote pushes and optional GitHub relays strip `.factory/no-ship` files into a single-commit snapshot and run `scripts/sanitize.py` before transfer (with `.factory/sanitize-allow` and `# fac-sanitize-ok` allowlists). Image generation keys stay behind a loopback token relay outside worker sandboxes.
- **Hard gates over prose**: Destructive worker commands (`git push`, `git reset --hard`, `git stash`, `pkill`/`killall`) are blocked inside sandboxes by `scripts/engines/git-guard.sh`; all deletions, file reads, and terminal sanitization go through `scripts/boundary.py`.
- **Current limits**: Linux & macOS only (Linux systemd provides resource limits & Linux sandbox isolation; macOS runs the dispatcher in foreground via `fac dispatch run`). `fac sweep` runs locally. `fac ui shots` requires Chrome or Chromium. Direct `gh pr merge` bypasses local gates unless protected by GitHub branch rules.

---

## Built with Agent Factory

Using Agent Factory to build your open-source project? Add the badge to your README:

```markdown
[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-FF5A1F?style=flat-square&logo=github)](https://github.com/DwDestiny/agent-factory)
```

[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-FF5A1F?style=flat-square&logo=github)](https://github.com/DwDestiny/agent-factory)

## Star History

<a href="https://star-history.com/#DwDestiny/agent-factory&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=DwDestiny/agent-factory&type=Date&theme=dark">
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=DwDestiny/agent-factory&type=Date">
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=DwDestiny/agent-factory&type=Date" width="100%">
  </picture>
</a>

---

## Credits & License

The verification skill workflow adapts ideas from Lauren Tan's ([@poteto](https://x.com/poteto)) [pstack](https://github.com/poteto/pstack) (`create-verification-skill` / `maintain-verification-skill`, MIT; see [NOTICE.md](NOTICE.md)). Process grading and version comparison were inspired by Warp's [Open Factory Spec](https://github.com/warpdotdev/open-factory-spec). Independent project, not affiliated with pstack or Cursor.

Released under the [MIT License](LICENSE). See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## Contributors Wall

**Get one pull request merged and you're on the wall** (and thanked by name in the release notes).

| Contributor | What they built |
|:---:|---|
| <a href="https://github.com/McBonB"><img src="https://avatars.githubusercontent.com/u/71627420?v=4&s=160" width="80" alt="McBonB avatar"><br><b>McBonB</b></a> | 🥇 **First contributor**<br>macOS support ([#2](https://github.com/DwDestiny/agent-factory/pull/2))<br>ZCode ([#2](https://github.com/DwDestiny/agent-factory/pull/2)) & Pi ([#3](https://github.com/DwDestiny/agent-factory/pull/3)) worker engines |
| <a href="https://github.com/Pidan0"><img src="https://avatars.githubusercontent.com/u/45560548?v=4&s=160" width="80" alt="Pidan0 avatar"><br><b>Pidan0</b></a> | Codex lead support ([#4](https://github.com/DwDestiny/agent-factory/pull/4))<br>Antigravity & DeepSeek worker engines ([#4](https://github.com/DwDestiny/agent-factory/pull/4))<br>`fac agents` worker discovery ([#4](https://github.com/DwDestiny/agent-factory/pull/4)) |
| **You next?** | Add a worker engine ([guide](scripts/engines/README.md)), Windows support, or a battle-tested lesson ([candidates](references/candidates.md)) |

<a href="https://github.com/DwDestiny/agent-factory/graphs/contributors"><img src="https://contrib.rocks/image?repo=DwDestiny/agent-factory" alt="All contributors"></a>
