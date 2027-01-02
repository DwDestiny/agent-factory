<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a> · <a href="https://dwdestiny.github.io/agent-factory/">Interactive Site ↗</a> · <a href="https://dwdestiny.github.io/agent-factory/demo-board-en.html">Live Board ↗</a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/hero-dark.webp">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/hero-light.webp">
  <img src="assets/images/hero-light.webp" alt="Agent Factory — One lead architects. A precision line ships." width="100%">
</picture>

<p align="center">
  <a href="https://github.com/DwDestiny/agent-factory/releases"><img src="https://img.shields.io/github/v/release/DwDestiny/agent-factory?style=flat-square&label=release&labelColor=525258&color=161618" alt="Release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-161618?style=flat-square&labelColor=525258" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/platform-Linux%20%7C%20macOS-161618?style=flat-square&labelColor=525258" alt="Platform: Linux | macOS">
</p>

**One lead architects. A precision line ships.** Turn Claude Code, Codex, or Antigravity from a single chat thread into a governed multi-worktree software factory—isolated `git worktrees` build in parallel, an independent model family verifies hands-on, and executable gates enforce every rule.

```bash
npx @destinydw/agent-factory --demo        # 30s zero-key local sandbox
npx skills add DwDestiny/agent-factory -g  # install for Claude Code / Codex / Antigravity
```

<p align="center"><a href="#transfer-line">Transfer Line</a> · <a href="#solo-vs-factory">Solo vs. Factory</a> · <a href="#6-stations">6 Stations</a> · <a href="#live-board">Live Board</a> · <a href="#quick-start">Quick Start</a> · <a href="#commands">Commands</a> · <a href="#open-control-protocol">Protocol</a> · <a href="#contributors">Contributors</a></p>

---

## Transfer Line

Every requirement travels from raw spec to stamped release across six hard-gated stations. Explore the scroll-driven mechanical line on the [interactive website](https://dwdestiny.github.io/agent-factory/).

<img src="assets/images/demo-pipeline.webp" alt="Animated blueprint of the Agent Factory transfer line: split caliper hard gate, three parallel git worktree bays, cross-model QA comparator kicking a defect onto the rework rail, re-verification pass, incremental CI, and live 5-tier telemetry board." width="100%">

<sub>Intake caliper enforces zero-overlap scopes → 3 parallel worktree bays build simultaneously → an independent model family inspects under the QA comparator, rejects defects onto the rework rail (<code>FAIL · F1</code>), and re-verifies (<code>VERIFIED ✓</code>) → incremental CI runs only impacted shards → atomic batch merge updates the 5-tier board.</sub>

---

## Solo vs. Factory

| Dimension | Solo Coding Agent | Agent Factory |
|---|---|---|
| **Lead quota** | Top model writes every line and runs tests | **7% weekly Claude Max quota** across 4 parallel repos overnight |
| **Parallelism** | Serial single-task loop | **3–6× DAG parallelism** via `fac add` split gate (`≤ 600` LOC, `≤ 10` scopes) |
| **Verification** | Author grades its own output | **Different model family** verifies hands-on with `fac receipt`; `FAC_CROSS_FAMILY=prefer` (default) prefers an available other family and falls back in 0s to a healthy independent same-family session marked「同家验收」 when other families are cooling/stopped/capped/near-limit/trial-locked/unplaceable (named reviews never fall back to the author family; high-risk merges still require the user's original words; `FAC_CROSS_FAMILY=strict` restores strict waiting; same-family substitutes skip concurrency-full and quota-stopped engines) |
| **Merge discipline** | Prose reminders forgotten under load | **Executable gates**: unverified diffs, hardcoded UI colors, broken main, or leaked secrets cannot merge |
| **CI & flakes** | Full matrix on every small edit | **Incremental CI** (`.factory/impact.json`) plus **1× failed-shard rerun** before bisect |
| **Operations** | Manual babysitting across terminals | **One resident dispatcher + in-process `fac patrol`**, live `fac board`, and `fac adopt` upgrade sync |

---

## 6 Stations

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/arch-dark.webp">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/arch-light.webp">
  <img src="assets/images/arch-light.webp" alt="Agent Factory 6-station schematic: Intake & Split, Parallel Worktrees, Cross-Model QA with rework rail, Incremental CI & Batch, Self-Healing Patrol Governor, and Fulltest & Release." width="100%">
</picture>

| Station | Role | Mechanism |
|---|---|---|
| **ST-01 · Intake & Split** | Scope guard | Checks zero-overlap DAG file scopes for both author & design briefs (`≤ 600` LOC / `≤ 10` scopes; optional `FAC_SPLIT_ALLOW_BYPASS=off`) |
| **ST-02 · Parallel Bays** | Isolated build | Runs jobs in dedicated `git worktrees` routed by live CPU/RAM reserve and health score |
| **ST-03 · Cross-Model QA** | Independent proof | Blocks self-approval; defects trip the rework rail until signed round tokens turn green |
| **ST-04 · Incremental CI** | Fast verification | Maps diffs to impacted shards, reruns 1–2 flaky shards once, then merges atomically |
| **ST-05 · Patrol Governor** | Single-instance ops | One machine-wide dispatcher runs in-process patrol, quota cooldown tracking, and auto-resume |
| **ST-06 · Fulltest & Release** | Release stamp | Fresh-account 4-lens pass (Pass · Use · Delight · Craft), dual-OS CI, and synced docs |

<details>
<summary><b>Delivery chain, dual-track UI &amp; upgrade sync</b></summary>

<br>

- **Start anywhere, skip anything**: `/factory-define` (scope) → `/factory-worth` (ROI, optional) → `/factory-map` (roles & swimlanes) → `/factory-design` (architecture & version plan) → `/factory` (parallel build, cross-model QA, batch land) → `/factory-trial` (picky-user simulation) → `fac fulltest` (4-lens pass before major releases). Three-layer decision boundaries ([assets/examples/decision-boundaries.md](assets/examples/decision-boundaries.md)) separate factory services/scripts, lead AI, and the user; the dispatcher runs multi-dispatch steps with `FAC_DISPATCH_STEP_MAX=3` (1–8), the pump defaults to `FAC_AUTO_REWORK=2` (0|1|2, `0` disables) behind five hard guardrails in `scripts/pump_rework.py`, and `fac split --graph` prints Wave-0 contract-first guidance for serial chains of ≥3 steps ([assets/examples/split-parallel-contracts.md](assets/examples/split-parallel-contracts.md)).
- **Dual-track UI engineering** ([assets/design-team/dual-track.md](assets/design-team/dual-track.md)): Your lead and design subagents freeze tokens, states, and mockups in `.factory/design/<module>/` (supporting both `greenfield` and mature-host **`host-extend`** mode); parallel workers implement; `fac ui gate` blocks hardcoded colors, host-token overrides, hand-drawn brand SVGs, and missing dual-width screenshots.
- **Three-checkpoint UX standard &amp; adversarial scoring gate** ([assets/ux-standard/README.md](assets/ux-standard/README.md), [assets/commands/factory-ux.md](assets/commands/factory-ux.md)): The shared standard lives in `assets/ux-standard/` with a six-dimension 100-point rubric, V1–V10 vetoes, mandatory Q1–Q10 answers, and a general anti-AI-slop checklist; `/factory-ux` and `fac ui ux` expose it to any project. The default pass line is a total score ≥ 85 with every dimension ≥ 75%, and `FAC_UX_MIN_SCORE` can raise the threshold. It spans **checkpoint 1** design preflight (`goal-trace.json` plus the `fac ui gate freeze` hard gate, rejecting placeholder templates, 0-byte token/mockup assets, and symlink escapes), **checkpoint 2** frontend dispatch hard gating in `scripts/flow.py` plus `goal_trace_summary` injection into review/acceptance, and **checkpoint 3** product experiential adversarial gating in `scripts/fulltest.py` with the automatic `waterline_active` waterline, `fac fulltest check --cli-mode` for CLI repositories, plus the read-only `fac adopt` UX audit and UX score surfacing (with `design_invalid` isolation and Markdown/HTML escaping) in `fac report` and `fac board`.
- **Optional CodeGraph knowledge graph** ([assets/examples/codegraph-setup.md](assets/examples/codegraph-setup.md)): the pure-stdlib `codegraph` / `spannercg` provider picks `FAC_CODEGRAPH=auto|codegraph|spannercg|off` with 3-tier project-profile graceful degradation (zero extra dependency, never blocking). `fac repo --graph` audits cycles, `fac split --graph` warns on hidden 1-hop symbol coupling, and workers receive a sanitized ≤45-line call-chain brief (static-prefix SHA256 identical, `0 B` main-bucket growth). When the `codegraph` CLI is not installed, `install.mjs`, `fac start`, and `fac health` explicitly tell the user (never silently degrading or downloading behind their back). In interactive mode `install.mjs` asks for confirmation to run the machine-wide install/setup (answering `N` only skips this run and prints the install commands), while permanent opt-out is written to `<FAC_HOME>/codegraph-declined` by `fac start --decline-codegraph` (or by choosing opt-out in interactive `fac start`); `install.mjs` respects an existing `codegraph-declined` marker and removes it after configuration succeeds. `scripts/codegraph.py` is aligned with the real `colbymchenry/codegraph` v1.6.7 CLI contract. A machine-wide one-time authorization is written to `<FAC_HOME>/codegraph-configured` with mandatory absolute-path validation for `bin:`; `fac start --setup-codegraph` / `--decline-codegraph` configure or opt out directly, and post-sync briefs report freshness (default timeout 10s). Remote workers probe the remote `codegraph` version and, under `FAC_REMOTE_CODEGRAPH=auto|off`, keep a shared `~/fac/codegraph/<repo_key>` cache and copy an isolated snapshot into each worktree (missing CLI or timeout degrades silently). Tier 2 can fall back to local `codegraph` init with an independent `FAC_CODEGRAPH_INIT_TIMEOUT_S` (default 300s), and `/proc` dynamic-cwd semantic paths are strictly rejected. With that machine-wide authorization in place, Tier 1/2 projects build `.codegraph/` automatically by default (`should_auto_init()`, the single source that `impact`, `flow`, and the `fac run` tail all consult; an explicit `FAC_CODEGRAPH_AUTO_INIT=off` still blocks). After `fac land` / `fac land --batch`, `land_sync_codegraph` returns immediately without fast-forwarding or starting Python when `FAC_CODEGRAPH=off` (including `0`/`no`/`false`), or when the main checkout has neither `.codegraph/` nor `<FAC_HOME>/codegraph-configured` and `FAC_CODEGRAPH_AUTO_INIT` is not truthy; only when enabled and the clean main checkout is on the base branch and not ahead of `origin/<base>` (its HEAD is an ancestor of `origin/<base>`) does it silently fast-forward and run a non-blocking `sync-root` (a dirty tree or a non-base branch is left untouched and skipped). A half-built `.codegraph/` left behind by a killed `init` is healed by re-running `init`, while `database is locked` never triggers a rebuild.
- **Repo-scoped CI governance & remote dependency cache**: `fac ci init` audits available CI runners and writes `.factory/ci-budget.json` plus a repo-local `.agents/skills/ci-<project>/SKILL.md` (with relative `.claude`/`.agent` symlinks, never polluting `$HOME`); `fac ci check` statically verifies workflow matrix/shard budgets. Remote workers automatically sync `ui-shots` and share read-only lockfile-hashed `node_modules`/`.venv` caches inside `bwrap` (`FAC_REMOTE_DEPS=auto`). Remote CI failure logs automatically excerpt key failure lines into per-job buckets, and review/rework briefs embed a sanitized task summary and review/acceptance conclusions so remote sandboxes never lack context. Skip-check rules live in one stdlib module `scripts/skip_check.py`, and the dual-platform CI self-check shard `pstep` is split into two to cut macOS per-shard time. Remote dependency planning recursively scans subdirectory lockfiles and switches the remote Node major version from `FAC_NODE_MIN` / `.nvmrc` / `.node-version` / `package.json#engines.node` (picking the highest installed satisfying version); an explicit machine-local whitelist `FAC_REMOTE_SKILLS` sanitizes and syncs global skills into a read-only `_ref/skills` directory in the worktree (hard rejects `lark-*`/`wecomcli-*`/hidden files/`.env*`/over 256KB/binary/escaping symlinks, closed `sanitize` rescan, zero dirty tree via `info/exclude`; see [assets/examples/remote-skills.md](assets/examples/remote-skills.md)). Remote command transport in `scripts/drivers/remote.sh` `rsh_t()` sends each script as base64 over stdin wrapped in an outer `sh -c '...'` (a 102-byte command line), sidestepping the Linux 128 KB single-argument limit and non-POSIX login shells (`csh`/`tcsh`/`fish`), while `remote_deps_apply prepare` aligns with `fac_path cli` so non-interactive SSH gets the worker `PATH`, with duplicate-slash normalization and root/home/relative-path guards on tool directories.
- **In-process cross-project patrol**: One resident dispatcher runs `fac patrol` across every registered repo—clearing dead leases, flagging stalled queues, and drafting factory-owned bugs through allowlist redaction and `scripts/sanitize.py` via `fac issue-report`. Patrol also safely reclaims stale merged-clean worktrees and oversized inactive `raw.ndjson` logs; dirty trees, untracked files, and in-use jobs are always kept, and `fac tidy --yes` cleans up merged worktrees the same safe way. Security burst statistics exclude fresh-checkout test logs such as `gate-*.log` and inspect only the gate and note columns of `blocked.tsv`, so normal merges no longer trigger false alarms. Patrol also gives every registered repo that already has a `.codegraph/` a non-blocking incremental index sync on a per-repo cooldown (`FAC_PATROL_CG_SYNC_S`, default 900s): it never builds a new index, skips immediately without touching the cooldown while `root.lock` is held, accepts `.git`-file worktrees, and only logs a `codegraph_sync` line to `patrol.jsonl` (no alert).
- **Incremental upgrade sync &amp; idempotent patch migrations**: After `fac update` completes, it prints a read-only alignment summary of registered projects (`fac adopt --summary-all`) and points you to `fac adopt --patch --dry-run`; active leads also wake automatically on dispatcher restart to run `fac adopt` and review the exact `CHANGELOG` delta. `fac adopt --patch` runs versioned, idempotent, fail-closed safe migrations (such as syncing relative `.claude/.agent/skills/*` symlinks—including `.git/info/exclude` protection for `fac factory local` repos—and excluding `.codegraph/`), while surfacing read-only deep audit items (dormant switches/missing fields like `FAC_UI_DESIGN=off` or missing `impact.json` `chains`, custom engine script drift vs. bundled `scripts/engines/*`, and remote place capability gaps from cached probes) without ever flipping risky switches or overwriting user files. `fac adopt --done` blocks stamping `synced-version` while gaps remain (use `--force --reason <note>` only when intentionally deferring a gap). `fac commands [--rm]` syncs slash commands into Claude Code and, when `~/.gemini` (or `GEMINI_CONFIG_DIR`) already exists (or `FAC_LEAD=agy|gemini`), into Gemini's commands directory as well without creating missing directories or touching user-owned files.
- **Release hardening & guided onboarding**: All 5 local `info/exclude` writers now go through one fail-closed helper (`codegraph._exclude_target` / `codegraph.append_exclude`) that rejects `.git`/`.git/info`/`info/exclude` symlinks and writes outside the repo while still supporting real `git worktree` checkouts. Root-repo-only active jobs exempt `.factory/pump` (except when the target is the repo root or hits `out`), and pending-wake clearing verifies `guard_remove` before atomically falling back to `"[]\n"`, ending the `events.pending.json` wake loop. Trial fixes harden fake-SHA commit verification, wrapped-secret detection, `..` path-traversal rejection and rework `TEST_SKIP_RE`, scan only regular files as engines (never `__pycache__` directories), raise `CI_WAIT_S` to `3600`, and make `fac adopt --patch`, engine drift and `fac start` worker guidance point to the exact next step.
- **Quota stickiness &amp; fault isolation**: Rate-limit buckets and `effective_cap` are tracked per exact engine name so sibling accounts no longer penalize each other; upstream retryable errors and two consecutive zero-output timeouts trip a short circuit breaker and switch workers; healthy hot engines keep KV prefix-cache stickiness when neither side exposes `--quota`, and all-cooling fallbacks pick the earliest recovery time. SSH ControlMaster local multiplexing-socket failures are cleaned up and retried once without triggering a spurious 600-second cooldown on the remote place; free-quota engines (such as OpenCode) cool down on a UTC-day tiered ladder stored under `$FAC_HOME/free-streak/` instead of `cooldown/`, and the first job after thaw always runs as a synchronous atomic single-flight while concurrent work moves to a healthy sibling, an unlanded start automatically releases its own free-engine single-flight slot, and a cross-project shared first-trial pass marker prevents falling back to a long-cooldown engine just because of the short single-flight window; while waiting on quota, the scheduler periodically re-probes whether another family recovered (`FAC_QUOTA_ALT_CHECK_S`) and hands the job back to the pump for zero-penalty reassignment (at most one switch per job to prevent ping-pong). HTTP 402 wallet/insufficient-balance billing faults pass through four-layer structured parsing in `scripts/engines/engine-classify.py` and `scripts/engines/engine-relay.py` into a 30-minute upstream fault cooldown in `scripts/enginefault.py` (never polluting free daily quota cooldown); free engines tripping the same-UTC-day limit `FAC_FREE_DAY_TRIP` times fall behind healthy subscriptions, and wrapper engines keep separate counters; `#188` phase 2 adds same-role 24h net-duration tie-break `role_speed_tiebreak` (only inside the `< 8` health-score tie band) and independent 6h sliding-window single-point `(engine, host)` fault avoidance `place_fault_avoid`; transient unplaceable waits no longer stop the pump, `stuck_key` drops live load numbers, `quota_hold` records the actual selected engine, `scripts/brief_context.py` adds prior review excerpts and `fac accept` injects the `fac ui shots` command, and `fac stop` cleans `quota-wait` sleepers while remaining compatible with 7-column legacy records; `scripts/enginefault.py` classifies faults per line/block (404 response-header ordering, Anthropic single/multi-line pretty-JSON `not_found_error`, linear fence sanitization with bounded regexes against 200KB ReDoS, and isolated indented JSON state properties protected), `scripts/engines/engine-classify.py` tolerates non-dict state files and protects `rc=0` completion lines from tripping the HTTP 402 breaker, `scripts/quota.py` excludes non-quota cooldowns such as upstream faults from free-engine daily limits, and `scripts/remote_deps.py` skips `.venv`/`venv`/`.tox`/`.mypy_cache` when scanning dependencies. Under `FAC_CROSS_FAMILY=prefer`, same-family fallback tells `near`/`quota85` soft reminders apart from hard blocks: when every other family is cooling, capped, or excluded and the author's family carries only soft reminders, it falls back in 0s, while any underlying hard block (`cooling`/`trial`/`capped`/`solo`/`quota95`) still holds with its `until`. `pump_round` saves state right after closing out a round, so a dispatch-step timeout can no longer drop delivered papers or freshly launched CI; an account-cap-full result is tried only once per round (placements narrowed by a named place, `FAC_HOST`, or `FAC_LOCAL_RUN` are exempt); a hand-written review brief that only names the author worktree is resolved back to the author family, a hung CI process with no `rc` is closed out as `ENV` and retried, and a worker that exits with an empty stdout is judged by the verdict it already wrote. Rework guardrail ② strips only a literal `./`, so dot-directories such as `.factory/` and `.agents/` are no longer falsely flagged as out-of-scope, and out-of-range `FAC_DISPATCH_STEP_MAX` / `FAC_AUTO_REWORK` values are clamped with a one-line stderr hint.
- **Full architecture &amp; principles**: Read the [online documentation](https://dwdestiny.github.io/agent-factory/docs/index.html?lang=en).

</details>

---

## Live Board

`fac board` generates a zero-dependency offline HTML report; `fac board --serve` runs it live on `127.0.0.1:8790` with light/dark themes, `1d`/`7d`/`30d` windows, per-project filters, version diffs, and `.md`/JSON export sharing the `schema: 2` contract with `fac report`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/board-en-dark.webp">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/board-en-light.webp">
  <img src="assets/images/board-en-light.webp" alt="Agent Factory 5-tier chronometer telemetry board (English): North-Star KPIs, live machine pool, daily trend and 6-bucket waste breakdown, worker matrix, and version efficiency diff." width="100%">
</picture>

<p align="center"><a href="https://dwdestiny.github.io/agent-factory/demo-board-en.html"><b>Open the interactive English 5-tier board ↗</b></a></p>

---

## Quick Start

### 01 · Try the 30-second local sandbox

No API keys, no remote hosts, and zero changes to your repositories:

```bash
npx @destinydw/agent-factory --demo
```

It creates a temporary git repository, runs three parallel worktree slices, catches and fixes a deliberate defect in cross-model QA, runs incremental CI, batch-merges, and outputs a self-contained 5-tier `fac board` HTML report.

### 02 · Install globally (Linux & macOS)

| Lead CLI | Install Command | Start Inside a Project |
|---|---|---|
| **Claude Code** | `npx skills add DwDestiny/agent-factory -g` (or `npx @destinydw/agent-factory`) | `/factory I want to build…` |
| **Codex CLI** | `npx @destinydw/agent-factory --codex` | `$factory I want to build…` |
| **Antigravity** | `npx @destinydw/agent-factory --antigravity` | Say: `start the factory. I want to build…` |
| **Beta channel** | Append `--beta` (e.g. `npx @destinydw/agent-factory --beta`) | Switch anytime with `fac update beta` |

<sub>Requires <code>git</code>, <code>bash</code>, <code>python3</code>, and <code>node &gt;= 18</code> (optional: <code>gh</code> for GitHub PR/CI automation; Chrome/Chromium for <code>fac ui shots</code>).</sub>

### 03 · Initialize inside a repository

From your repo root, run `~/.claude/skills/factory/fac` (or `~/.agents/skills/factory/fac`), aliased as `fac` below:

```bash
fac agents                             # discover workers & quota windows
fac resources                          # probe local & optional remote hosts
fac start                              # guided project onboarding
fac hook install                       # install Stop guard for active queues
fac dispatch join && fac dispatch on   # join the single-instance dispatcher
```

> [!IMPORTANT]
> **One Project = One Lead Session** (1 项目 = 1 主控会话): keep one resident lead session in the repository's single main checkout and iterate all requirements there through the 4 steps (`/factory-define` → `/factory-map` → `/factory-design` → `/factory`). **No manual worktrees** and no duplicate clones or extra lead sessions—the factory creates, merges, and cleans parallel worktrees automatically. To inspect progress without changing anything, run `fac start --status`.

> [!NOTE]
> The skill's internal prompts and `fac` CLI output are in Chinese; you can talk to your lead agent in English.

<details>
<summary><b>Optional: worker selection &amp; zero-cost free tier</b></summary>

<br>

When queueing briefs, leave engine out by default—the dispatcher selects automatically by cost tier, live quota, and health score. To add a free worker with no sign-in, install OpenCode (`curl -fsSL https://opencode.ai/install | bash`, default model `opencode/deepseek-v4.1-flash-free`; per official docs, *OpenCode does not store any of your data*; the worker auto-detects and adapts to OpenCode v2.6+ and v1.x with no manual flag changes). Free models can disappear without notice, so configure at least two free workers on different models (see [scripts/engines/README.md](scripts/engines/README.md)).

</details>

---

## Commands

| Task | Command |
|---|---|
| 30s local sandbox demo | `fac demo [--fast] [--no-open] [--out <dir>] [--json]` |
| Guided project onboarding (one-time machine-wide CodeGraph setup via `--setup-codegraph` / `--decline-codegraph`, writing `<FAC_HOME>/codegraph-configured` with absolute `bin:` validation and post-sync freshness brief) | `fac start [--json] [--小活] [--status] [--setup-codegraph\|--decline-codegraph]` |
| Enqueue work (split gate + conflict check) | `fac add <task>` |
| Wait for review, acceptance & CI wakes | `fac pump` |
| Record acceptance receipt & batch merge | `fac receipt <wt> <task>` → `fac land <wt> <title> <body>` (`--batch`) |
| 5-tier live or offline dashboard | `fac board [--out <file>] [--serve [port]]` |
| Retrospective & version comparison | `fac report [--all] [--days N\|--period day\|week\|month] [--ver <v>] [--compare prev\|vA..vB] [--md\|--json]` |
| Open control protocol (YCP v1 over stdio NDJSON) | `fac proto` · `ssh -T -o BatchMode=yes host '~/.claude/skills/factory/fac proto'` |

<details>
<summary><b>Full command reference</b></summary>

<br>

| Purpose | Command |
|---|---|
| One-screen health check; discard an unpulled remote branch (re-verified before deletion) | `fac health [--holds] [--full] [--json]` · `fac health --drop <task> <worker>` |
| DAG waves & batch hotspot check | `fac split --graph` · `fac split --check-batch` |
| Stop guard, heartbeat & watchdog; bind it to the lead session | `fac hook install` / `status` / `heartbeat` / `watchdog` · `fac hook claim --session-id <id> [--force]` / `unclaim` |
| Machine-wide dispatcher & efficiency baseline | `fac dispatch [status\|on\|off\|join\|share\|report --eff]` |
| Cross-project patrol & safe auto-heal | `fac patrol [--once\|--fix\|--json]` |
| Incremental sync, deep audit, and safe idempotent migrations after upgrade | `fac adopt [--patch [--dry-run]\|--done [--force --reason <note>]\|--summary-all\|--json]` |
| Install or remove slash commands (Claude Code &amp; existing Gemini commands dir) | `fac commands [--rm]` |
| Sanitized factory-bug drafts & reporting | `fac issue-report [list\|show\|send\|dismiss\|mode]` |
| Stop local or remote job with WIP recovery (`--drop` permanently cancels, no requeue; cancelled check steps stay marked `DROPPED`, never mergeable) | `fac stop <task> [--drop] [--reason <note>] [--json]` |
| Repo-scoped CI audit, skill init & budget check | `fac ci [audit\|init\|precheck\|check]` |
| UI capture, token gate, UX standard & blind A/B compare | `fac ui shots` · `fac ui gate freeze\|tokens\|verify` · `fac ui ux [schema\|init-trace\|validate-trace\|digest\|check]` · `fac ui pair` |
| Repo checkup, architecture coupling & code graph audit | `fac repo [--arch] [--graph\|--graph-status\|--graph-init] [--json]` |
| Pre-release trial, 4-lens fulltest & release gate | `fac trial` · `fac fulltest [--tier auto\|L1\|L2\|L3]` · `fac fulltest check [--cli-mode]` · `fac ready <review-task>` |
| Workers, places, cleanup, updates & self-check | `fac agents` · `fac places init <host>` · `fac tidy` · `fac update` · `fac selfcheck` |

See `fac help`, [SKILL.md](SKILL.md), [scripts/places/README.md](scripts/places/README.md), and [scripts/engines/README.md](scripts/engines/README.md) for full flags and custom engine integration.

</details>

<details>
<summary><b>Security, sanitization &amp; current limits</b></summary>

<br>

- **No secrets leave your machine**: Remote pushes and optional GitHub relays strip `.factory/no-ship` paths into a single-commit snapshot and scan with [scripts/sanitize.py](scripts/sanitize.py) before transfer (`.factory/sanitize-allow` and `# fac-sanitize-ok` allowlists). Image generation keys stay behind a loopback token relay outside worker sandboxes.
- **Executable boundaries**: Destructive worker commands (`git push`, `git reset --hard`, `git stash`, `pkill`/`killall`) are blocked inside sandboxes by [scripts/engines/git-guard.sh](scripts/engines/git-guard.sh); deletions, integer reads, and terminal sanitization go through `scripts/boundary.py`; `fac ci <wt>` verifies bidirectional linked-worktree registration; `fac hook stop` blocks the lead session that owns the queue (`fac hook claim`) with zero grace on unread wakes, while a bystander session passes through instead of double-starting `fac pump`; remote dependency symlinks are isolated via `git rev-parse --git-path info/exclude`; and `fac ui gate` enforces project-root stylesheet boundaries for `host_tokens`, strict extension-to-magic and bitstream structure verification for PNG/JPEG/WebP, plus visual-blank detection for PNG.
- **Scheduling & review guardrails**: **Cross-family review defaults to `FAC_CROSS_FAMILY=prefer`**: an available other family is preferred; when other families are unavailable (short/long cooldown, 95% stop, concurrency full, near-limit, trial lock, or unplaceable) it falls back in 0s to a healthy independent same-family session marked「同家验收」, never for named reviews and never waiving the high-risk user-original-words merge red line, while `FAC_CROSS_FAMILY=strict` (project or global) restores strict waiting; same-family substitutes skip concurrency-full and quota-stopped engines. `fac stop --drop` marks cancelled check steps `DROPPED` and keeps them in the chain, so a half-checked task is never reported as mergeable; a worker that leaves only an auto-saved WIP rescue commit or a truncated tail counts as not delivered (one automatic re-dispatch at most, then the lead is woken instead of a three-way review), and a review returning from an earlier round is discarded instead of clearing the current commit; both `作者` (author) and `设计` (design) briefs go through the `fac add` split gate (with optional `FAC_SPLIT_ALLOW_BYPASS=off` to disallow header bypasses and a soft warning when `≥ 4` code scopes estimate `< 100` LOC), delivery blocks accidental tracked temp artifacts (`_tmp/`, `.factory/pump/`, `.factory/queue/`) before review/acceptance, `FAC_DIFF_SIZE_GATE=block` (default `warn`) blocks oversized diffs from spawning QA, and `metrics-size.jsonl` deduplicates multi-round reworks by unique branch; a 429 weekly/monthly/daily quota exhaustion writes the cooldown at once and exits `75`; and a same-family fallback picks stand-ins by cost tier, never moving a free or subscription worker to pay-as-you-go. Graded acceptance & release funnel: L1/L2/L3 impact tiers drive `fac fulltest --tier`, `must-walk.json` machine truth downgrades to `INCONCLUSIVE` when not fully walked, `fac ready --beta` applies a tier gate, and `fac health`/`fac hook stop` share the `waterline_active` audit for no-receipt pushes (workers on linked worktrees exempt; `--separate-git-dir` repos supported). Dual-track UI adds the "what is elegant" aesthetic grading acceptance with zero-false-positive mechanical hard guardrails. Efficiency-first scheduling: 85% (`FAC_QUOTA_WARN_PCT`) only warns and down-ranks within tier (95%/100% still hard-stop), `FAC_PICK_MODE=efficiency|cost` (default efficiency), per-role (author/judge) 24h efficiency floors, large-slice (>300 lines) and free-author redo promotion to a healthy subscription, pay-as-you-go strictly last, pure trailing-run burst detection (`TAIL_RUNS=8`), and rate-limit step rebound (1->2->3->6), and `FAC_PREFER` health/role-effectiveness guardrails (non-priority picks yield to healthier alternatives when dynamic health scoring is on, falling back cleanly under `FAC_DYN_PICK=off` or when no healthy alternative exists). Release closeout: local CLI blocks (`YCP_BLOCKED_HARNESSES`/`FAC_BLOCKED_CLIS`) normalize path entries to the basename and the symlink-resolved real name, so a symlink alias cannot bypass them, and `fac fulltest` fails closed on an empty, missing, or invalid-tier `must-walk.json` and on evidence whose "passed" is only part of a longer phrase (process, completion) rather than a machine record. Recent hardening: explicit rework engine reassignments with a reason are honored instead of overwritten back to the original author (and an unpinned rework after an `ENV` failure prefers another family while safely falling back when single-engine), and `scripts/ui/measure.js` clips painted/clickable elements by ancestor scroll overflow, checks real CSS stacking/document paint order, exempts transparent `aria-hidden` wireframe SVGs (keeping solid fills and thick opaque strokes blocked), and deduplicates overlaps by per-element ID. Held-lease recovery now writes a per-attempt separator into the recover log so zombie retained leases are closed by the latest round instead of being dragged down by stale pull logs; during the batch-land lock window, `fac hook stop` probes the lock with a non-blocking shared lock (`LOCK_SH | LOCK_NB`) so the Stop hook no longer false-blocks while a batch is waiting (`EACCES` fails closed); and the cross-platform gate rejects `$( ... <<TAG ... )` here-doc bodies containing `\'`, odd single quotes, or `${{` that break macOS bash 3.2 while excluding `<<<` here-strings from false positives. Gate hardening: `scripts/forms.py` recognizes prose verdicts with bracketed/punctuation notes and forces `valid=false` when no worker was dispatched or no result table exists; old UI repositories keep `VERIFIED` on `fac accept` with a migration hint (`uigate_accept_strict`, `uigate_land` unchanged, `fac start --json` writes the hint to stderr to keep stdout pure JSON); `skill_links_check` enforces relative `.claude`/`.agent` skill symlinks as a hard gate in `fac ready` and `scripts/release`; and `scripts/fulltest.py` `line_proves_pass` strips zero/empty error fields and Chinese scenario phrases, recognizes `核验通过`/`EXIT:0`, and rejects `0 failed, 0 passed` plus `不是`/`并非`/`绝非`/`EXIT:1`/plural `errors`/`failures`; `skill_links_check` fails closed at directory level when `.claude/skills`/`.agent/skills` or their parent is missing, broken, or points outside the repo via an absolute symlink (legal relative symlinks pass); `scripts/fulltest.py` `line_proves_pass` strips ANSI color codes and rejects `exit code 1`, same-line terminal negatives (`NOT_VERIFIED`/`INCONCLUSIVE`/`BLOCKED`/`判不了`), `not passed`, zero-numerator scores with leading zeros (`00 passed`, `tests passed: 00`, `00/10 tests passed`), and whole-word `zero passed`; `scripts/pump_rework.py` guardrails fail closed on empty/half-broken plans without an explicit `FAIL`, body `阻断`, and empty/forged `fail_sig`, and check long multi-line assertion rewrites, early test-function `return`, and word-boundary `skip` across the whole file. Enqueue gate: `fac add` rejects `[测试]`/`[接口]` criteria that rely on a bare `git status` or a `git diff` without `--exit-code`/`--quiet` (both exit 0 even when the tree is dirty or out-of-scope files changed), while real assertions and `[人看]`/`[界面]`/`[实机]` criteria pass as before; `fac trial` machine-checks that every fix commit named under「这版修」is an ancestor of the current `HEAD`, and `fac receipt` first verifies that the author worktree exists. v0.18.0 hardening: `scripts/fulltest.py` upgrades `line_proves_pass` to a two-stage default-deny architecture (`#269`), blocks conflicting multiple evidence files from being rescued by a `verdict` text, and aligns `UI_OFF_VALUES` (`no`/`off`/`false`/`0`); `scripts/forms.py` rejects `/dev/null` and `_tmp/evidence` symlink escapes and adds `form resolve` finding disposition; `scripts/pump_rework.py` hard-blocks zero-commit rework; `scripts/flow.py` gives environment variables priority, recognizes「需要：无界面」only in the brief header, and fails closed on broad territory; `ciwait` honors `FAC_CI_MIN > FAC_CI_WAIT_S > FAC_CI_WAIT > 30`; and `.factory/brief-check.sh` adds `新118` (including assertion-less `git -c`/`--config-env`/`GIT_CONFIG*`/`git config alias.*` and `git diff --`), multi-section `新97` estimate summation, `新117` symbol checks, and `ux.py` subcommand evidence verification.
- **Current limits**: Linux & macOS only (Linux systemd enforces resource limits and sandboxing; macOS runs the dispatcher in foreground via `fac dispatch run`). `npx @destinydw/agent-factory --demo` runs offline with zero keys, while global skill installation clones from GitHub and requires `git` + network access. `fac sweep` runs locally. `fac ui shots` requires Chrome or Chromium. Direct `gh pr merge` bypasses local gates unless protected by GitHub branch rules.

</details>

---

## Open Control Protocol

`fac proto` exposes the factory over a YCP v1 JSON-RPC 2.0 control channel: one newline-delimited JSON frame per line on stdio, no TTY required, so it also works directly over `ssh -T`:

```bash
fac proto
ssh -T -o BatchMode=yes host '~/.claude/skills/factory/fac proto'
```

- **Transports (Phase 2)**: besides stdio, `fac proto --unix <socket>` serves multi-connection NDJSON on a local Unix domain socket (0700 parent dir, 0600 socket), and `fac proto --http 127.0.0.1:<port>` exposes loopback-only HTTP JSON-RPC with SSE events behind a Bearer Token and Origin allowlist (`--token-file` / `--token-fd` / `YCP_PROTO_TOKEN`, `--allow-origin` / `YCP_ALLOW_ORIGINS`). In `--unix` multi-connection mode, `ycp/shutdown` closes only the current client connection; send `SIGINT`/`SIGTERM` to stop the whole UDS listener.
- **Handshake & lossless incremental events**: `initialize` negotiates YCP v1 and returns `bootId`, `domains`, and `capabilities` (including the `factory` capability list). `ycp/subscribe` streams 1s-polled lossless incremental events and replays from `sinceSeq`; pair it with `factory.snapshot` and resume from `event.seq > snapshot.seq` with no gaps or duplicates. `ycp/ping`, `$/cancelRequest`, and `clientRequestId` idempotency for mutating methods are built in.
- **Factory control**: `factory.snapshot` reads state and `factory.resources.scan` starts a resource scan; `factory.worker.add` / `factory.worker.toggle` / `factory.worker.rename` manage workers, `factory.place.toggle` manages places, `factory.task.dispatch` and `factory.task.action` dispatch and act on tasks, `factory.dispatch.toggle` pauses or resumes dispatch, and `factory.report.query` queries retrospectives.
- **Local policy guard**: `YCP_BLOCKED_HARNESSES` (plus `FAC_BLOCKED_CLIS`) blocks named local CLI harnesses on this machine while remote places stay available.
- **Resync & reference client**: when a client receives `resyncRequired: true` or a `ycp.stream.resync_required` event, it should fetch a fresh `factory.snapshot` and resubscribe before continuing; see `assets/examples/proto_client.py` for a working stdlib client.

**Request** (feed these lines to `fac proto`):

```json
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1.0"}}
{"jsonrpc":"2.0","id":2,"method":"ycp/subscribe","params":{}}
{"jsonrpc":"2.0","id":3,"method":"factory.snapshot","params":{}}
{"jsonrpc":"2.0","id":4,"method":"ycp/ping","params":{}}
{"jsonrpc":"2.0","id":5,"method":"ycp/shutdown","params":{}}
```

**Response** (sample values; boot IDs and lists vary per machine):

```json
{"jsonrpc":"2.0","method":"ycp/ready","params":{"bootId":"boot-1"}}
{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"1.0","bootId":"boot-1","serverInfo":{"name":"agent-factory","version":"x.y.z"},"domains":["factory"],"capabilities":{"factory":["snapshot","events","cursorReplay","resourcesScan","workerManage","placeManage","dispatch","taskAction","dispatchToggle","reportQuery"]},"deprecations":[]}}
{"jsonrpc":"2.0","id":2,"result":{"subscriptionId":"boot-1-1","bootId":"boot-1","seq":0,"resyncRequired":false,"replayed":0,"events":[]}}
{"jsonrpc":"2.0","id":3,"result":{"workers":[{"id":"pi","harness":"pi","model":"","displayName":"pi","family":"pi","enabled":true,"status":"idle","quota":null,"stats7d":{"done":0,"total":0,"merged":0,"rate":null,"medianS":null,"avgS":null,"firstPassPct":null,"byKind":{"arch":0,"dev":0,"review":0,"test":0,"debug":0}},"cost":"订阅"}],"places":[{"id":"local","name":"本机","type":"local","enabled":true,"status":"unknown","cpu":null,"mem":null,"load":null,"free":null,"stale":true,"tags":[]}],"ciPipelines":[],"projects":[],"idleWorkerIds":["pi"],"recentFeed":[],"dispatchPaused":false,"summary":{"workers":1,"workersEnabled":1,"workersBlocked":0,"places":1,"placesEnabled":1,"projects":0,"queued":0,"running":0,"waiting":0,"idleWorkers":1,"dispatchPaused":false,"recentFeed":0},"bootId":"boot-1","seq":0}}
{"jsonrpc":"2.0","id":4,"result":{"pong":true,"bootId":"boot-1","seq":0,"ts":1700000000.0}}
{"jsonrpc":"2.0","id":5,"result":{"ok":true}}
```

On start, stdout emits a `ycp/ready` frame; each request and response is then one line. stdout carries only protocol frames and diagnostics go to stderr.

---

## Contributors

**Get one pull request merged and you are on the wall** (and credited by name in the release notes).

| Contributor | Contributions |
|:---:|---|
| <a href="https://github.com/McBonB"><img src="https://avatars.githubusercontent.com/u/71627420?v=4&s=160" width="72" alt="McBonB avatar"><br><b>McBonB</b></a> | **First contributor** — macOS support ([#2](https://github.com/DwDestiny/agent-factory/pull/2)), ZCode ([#2](https://github.com/DwDestiny/agent-factory/pull/2)) &amp; Pi ([#3](https://github.com/DwDestiny/agent-factory/pull/3)) worker engines |
| <a href="https://github.com/Pidan0"><img src="https://avatars.githubusercontent.com/u/45560548?v=4&s=160" width="72" alt="Pidan0 avatar"><br><b>Pidan0</b></a> | Codex lead support ([#4](https://github.com/DwDestiny/agent-factory/pull/4)), Antigravity &amp; DeepSeek worker engines ([#4](https://github.com/DwDestiny/agent-factory/pull/4)), `fac agents` discovery ([#4](https://github.com/DwDestiny/agent-factory/pull/4)), split-gate hard guards, health guards &amp; upgrade alignment ([#189](https://github.com/DwDestiny/agent-factory/pull/189), [#190](https://github.com/DwDestiny/agent-factory/pull/190), [#191](https://github.com/DwDestiny/agent-factory/pull/191), [#192](https://github.com/DwDestiny/agent-factory/pull/192)), GitHub private relay design ([#71](https://github.com/DwDestiny/agent-factory/pull/71)), per-line enginefault classification ([#251](https://github.com/DwDestiny/agent-factory/pull/251)), remote stdin script transport &amp; PATH alignment ([#254](https://github.com/DwDestiny/agent-factory/pull/254)), versioned idempotent patch migrations &amp; deep upgrade audit ([#252](https://github.com/DwDestiny/agent-factory/pull/252)) |
| **You next?** | Add a worker engine ([guide](scripts/engines/README.md)), Windows support, or a reusable lesson ([candidates](references/candidates.md)) |

<p align="center"><a href="https://github.com/DwDestiny/agent-factory/graphs/contributors"><img src="https://contrib.rocks/image?repo=DwDestiny/agent-factory" alt="All contributors"></a></p>

---

<details>
<summary><b>Built with Agent Factory badge</b></summary>

<br>

```markdown
[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-161618?style=flat-square&labelColor=525258)](https://github.com/DwDestiny/agent-factory)
```

[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-161618?style=flat-square&labelColor=525258)](https://github.com/DwDestiny/agent-factory)

</details>

<sub>Verification workflows adapt ideas from Lauren Tan's (<a href="https://x.com/poteto">@poteto</a>) <a href="https://github.com/poteto/pstack">pstack</a> (MIT; see <a href="NOTICE.md">NOTICE.md</a>). Process grading and version comparison draw inspiration from Warp's <a href="https://github.com/warpdotdev/open-factory-spec">Open Factory Spec</a>. Independent project, not affiliated with pstack or Cursor.</sub>

<sub><a href="LICENSE">MIT License</a> · <a href="https://dwdestiny.github.io/agent-factory/docs/index.html?lang=en">Docs</a> · <a href="CONTRIBUTING.md">Contributing</a> · <a href="SECURITY.md">Security</a> · <a href="CODE_OF_CONDUCT.md">Code of Conduct</a></sub>
