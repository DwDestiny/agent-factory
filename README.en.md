<p align="center"><a href="README.md">简体中文</a> · <b>English</b></p>

<img src="assets/images/hero-en.webp" alt="Agent Factory: from an idea to a release. Think it through, build it, prove it, ship it." width="100%">

<p align="center">
  <a href="#install"><img src="https://img.shields.io/badge/npx-install-CB3837?logo=npm&logoColor=white" alt="Install with npx"></a>
  <a href="https://github.com/DwDestiny/agent-factory/releases"><img src="https://img.shields.io/github/v/release/DwDestiny/agent-factory?color=1F2A44&label=version" alt="version"></a>
  <a href="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml"><img src="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml/badge.svg" alt="Self-check"></a>
  <img src="https://img.shields.io/badge/license-MIT-1F2A44" alt="MIT license">
  <img src="https://img.shields.io/badge/platform-Linux%20%7C%20macOS-E8502E" alt="Platform: Linux / macOS">
</p>

**Agent Factory is an AI coding skill that takes an idea all the way to a release. Claude Code, Codex or Antigravity can lead it, and all three have been tested.**

It does more than write code. First it helps you pin down the business, settle the design and plan the versions. Then it runs AI coding tools to build one version at a time: run `fac start` first, then one writes and a different one actually uses it (with only one tool installed, a fresh session of the same tool checks it and the receipt is marked "same family"); only proven work gets merged. Before each version ships, a crowd of "picky users" tries the finished build.

- **The whole chain:** define → map → design → plan versions → build & check → user trial → ship. Each step has its own command; start wherever you are.
- **Saves quota:** the lead directs, cheaper models write the code. 4 projects ran in parallel overnight on 7% of our weekly Claude Code quota (Max, $100 plan).
- **Rules live in scripts:** work that wasn't checked, tried or reviewed can't be merged or shipped.

**Install it with one command:**

```bash
npx skills add DwDestiny/agent-factory -g
```

Then open Claude Code in your project and type **`/factory I want to build…`** (using Codex or Antigravity? See [here](#codex-and-antigravity)).

> [!NOTE]
> The skill's instructions and `fac` output are in Chinese. You can talk to the lead in English.

[The problem](#the-problem) · [The whole chain](#one-line-from-idea-to-release) · [Save quota](#the-expensive-model-directs-cheap-ones-build) · [How building works](#how-building-works) · [User trial](#before-each-version-ships-picky-users-try-it) · [Install](#install) · [Commands](#commands) · [Contributors Wall](#contributors-wall)

## The problem

<img src="assets/images/pain-en.webp" alt="Four-panel comic: coding before the idea is clear; says it's done, breaks on first use; every piece passed, the whole doesn't work; quota gone, work unfinished" width="100%">

Getting one AI to write code is easy. The hard part: it starts coding before the idea is clear, calls the work done and it breaks on first use, every piece passes its check but the whole thing doesn't work, and the most expensive model does the grunt work until the quota runs dry.

We hit all four of these ourselves. The rules here come from several real projects and hundreds of dispatched tasks.

## One line, from idea to release

<img src="assets/images/chain-en.webp" alt="Production line: define, map, design, plan versions, build and check, user trial, ship; after shipping it loops back to plan the next version" width="100%">

If you know what you want, start building. If you don't yet, it walks you through from the start. **Each step has its own command. Start anywhere, skip anything:**

| Step | Type in Claude Code | What you end up with |
|---|---|---|
| Define the business | `/factory-define` | One page: what to achieve, how you'll know, what's out of scope |
| Is it worth it? (optional) | `/factory-worth` | Who pays, whether the numbers work, what competitors miss |
| Map the business | `/factory-map` | Roles, a swimlane chart, and each person's procedure, tested against real scenarios |
| Design the solution | `/factory-design` | Features, systems, screens, architecture, a build list and a version plan |
| **Build** | `/factory` | Run `fac start` first, then one version at a time; a different family checks when one is usable, otherwise a fresh same-family session |
| User trial, before each version ships | `/factory-trial` | Different kinds of user try the build; you get a list of problems, fixed before it ships |

- If someone has already decided it's happening, skip the worth-it step. For your own ideas, do the math first.
- Each planning step has a template and a pass bar, and nothing moves on until you agree. The version plan is the exception: it tells you the plan and **doesn't wait for your approval**.
- **When a requirement comes in, go back to the version plan:** an issue, something you ask for on the spot, a request from the business side. It gets a global review against the goal and the rules you've set. Anything that touches product direction, boundaries, supervision or your own data is first aligned with you in plain words and your exact words go into the review table; only then does each item get a verdict (adopt, adopt with changes, reject, later) before work is split up. In a project with a version plan, `fac run` refuses a brief that cites an issue number that hasn't been reviewed, and `fac health` lists the ones still waiting.
- A small feature you can describe in one sentence skips all this and goes straight to building.

## The expensive model directs, cheap ones build

<img src="assets/images/quota-en.webp" alt="A Claude robot with a megaphone directs from a platform while five cheaper robots write code, check and review; a gauge shows only 7% of the weekly quota used" width="100%">

Claude Code is the lead: it thinks things through, hands out work, reads the evidence and decides what merges. **It doesn't write the code itself.** The token-hungry parts (writing code, running tests, hands-on checks, reviews) go to workers such as Devin, ZCode (GLM), Pi, Antigravity and Codex, on their own quotas.

| Who | Does what | Whose quota |
|---|---|---|
| Claude Code (expensive) | Business, goals, dispatch, evidence, decisions | Your Claude plan |
| Devin, ZCode, Pi, Antigravity, Codex | Writing code, cross-checks, reviews | Their own |

**Measured:** on a Claude Code Max subscription ($100 a month), 4 projects ran in parallel overnight and used only 7% of the weekly quota. The lead reads conclusions and evidence, not the whole codebase, so its use grows slowly as you add projects.

## How building works

<img src="assets/images/flow-en.webp" alt="Production line: set goal, build, cross-check, merge gate, learn. Work that fails goes back to build." width="100%">

1. **Set goal:** ask whether the feature is worth building, then define what "done" means (copied from the design if you did the planning steps).
2. **Build:** your Claude Code (or Codex, or Antigravity) acts as the lead. It hands out work instead of writing code.
3. **Cross-check:** an AI that didn't write the code uses it like a real user and keeps the evidence. If a second family is usable it must be used; if it is resting on quota, wait for it; if only one family is installed, a fresh session of the same family checks it (marked "same family"). Work touching data, permissions, money or external APIs needs your exact words before merging.
4. **Merge gate:** a script decides. Unproven work, a broken main branch, or stacked branches won't get through.
5. **Learn:** a mistake that happens twice becomes an automatic check.

You decide three things: direction, boundaries, and spending.

## Before each version ships, picky users try it

<img src="assets/images/trial-en.webp" alt="Robots playing different users try a finished box: one on a phone, one in a hurry, one who skips the manual, one looking for loopholes; they stick problems on a board with columns fix now, fix later, you decide, won't fix" width="100%">

Every piece can pass its check and the whole thing can still be awkward for real people. So before each version ships, it runs a **user trial** (`/factory-trial`):

1. Each role is played by two or three kinds of user (one who skips the instructions, one in a hurry, one on a phone, one looking for loopholes), and each uses the finished build end to end.
2. Problems with the UI, the logic, missing functions and interactions go into one list, sorted into: fix now, fix later, you decide, checked and not fixing.
3. You see the list first. Then it fixes, rechecks and ships. Until every "fix now" item is rechecked, `fac trial` fails and the release gate stays shut.

We did this once on a real project: five kinds of user plus one architecture reviewer found more than thirty problems, most of which no green test would have caught.

## Three reviews, so the work isn't wasted

Fast work in the wrong direction is still wasted. So the factory stops at the three points that are hardest to undo:

| When | The question | It passes when |
|---|---|---|
| **Before starting** | Is it clear? Who it's for, how they'd use it, what success looks like | Nothing is a guess, and you've said yes |
| **Before building** | Is it the right design? Could it be simpler, will it be easy to change, will it hold up at scale | An AI that wasn't involved says YES. Only for designs that are hard to reverse |
| **Before publishing** | Is it presentable? Tidy folders, a working install, nothing internal leaking out | A script checks the repository, then an AI playing a first-time user installs it and uses it |

Every review follows one rulebook: did it solve the right problem, could it cause harm, and only then, is it well made. One serious finding means **NO**. None means **YES**. "Mostly fine" isn't an answer.

To use the same rules with another review bot, give it [references/review.md](references/review.md) (in Chinese). You don't need to install the factory. For Claude's code review, copy it to `REVIEW.md` at the root of your repository.

Small jobs skip all this. If you aren't sure what you want yet, it makes a rough version for you to react to.

## Watch it say no

This is from a real run (acceptance was still dispatched with `fac accept` back then; today the same thing is: write the acceptance brief header, `fac add <task>`, and wait with `fac pump`. The gates are unchanged). Devin wrote a small bill-splitting tool, and we tried to merge it right away:

```console
$ fac land wt-split "Split the bill" body.md
No acceptance receipt (any change means checking again).
Write the acceptance brief, fac add it to the queue, and a different AI checks it…
```

**Blocked.** Could Devin check its own work?

```console
$ fac add split-acc   # brief header names devin (with a reason)
devin is the author. Pick a different one.
```

**Also no.** So Claude checked it:

```console
$ fac add split-acc   # brief header now names claude (with a reason)
- Main case: 100 3 → 33.34 / 33.33 / 33.33, adds up exactly
- Bad input: zero people, text as the amount, negatives,
  missing arguments… all rejected
- Question for you: every error prints the same usage line and
  never says what went wrong. You asked for a message people can
  understand. Is this good enough?
== split-acc: VERIFIED (claude checked devin's work, 1 piece of evidence, _tmp/factory/split-acc/evidence-…)
Look at the evidence, then approve: fac receipt wt-split split-acc
```

That last question is the valuable part. Passing tests would never tell you that users might be confused.

<sub>Real output, translated from Chinese and shortened.</sub>

## What you get

| AI coding as usual | With the factory |
|---|---|
| The AI starts coding before the idea is clear | **Business first, then a design**, and nothing moves on until you agree |
| The most expensive model does everything, and the quota runs out in days | **The expensive model directs, cheap ones build**: 4 projects overnight cost 7% of a weekly quota |
| The author says "it's done" | **A different AI uses it** and shows evidence |
| Rules live in a prompt and get forgotten | **Rules live in a script** that won't let you past |
| Retesting after a change is a judgment call | Change one space and **the approval is void** |
| Reviews never end, or never commit | **Two rounds at most, and a plain YES or NO**; when the user adds scope midway, the new part starts again at round one |
| "I'll test it before merging" gets forgotten | It becomes **a condition that blocks the merge or the release** |
| An agent hangs and nobody notices | Remote work heartbeats every minute; no change in edits, output or commits for 20 minutes **triggers an alert** |
| A long review gets cut off and leaves nothing | **Findings are saved as they come** (for work run on this machine) |
| Work is stopped or times out midway | The worker is stopped cleanly, **uncommitted work becomes a WIP commit**, and a handover note says where to continue |
| A worker's model is retired, its login expires, or its server fails | **Another worker takes over automatically**, and nobody has to watch |
| A failed acceptance sits there until you hand out the rework | **Automatic rework**: the pump merges the acceptance and review findings into one rework brief and sends it back to the author |
| Several jobs edit the same folder and collide at merge time | **Dispatch by type**: briefs carry a type, a territory and an estimate; overlapping territories queue, with no default width cap (gated by free capacity minus reserve thresholds) |
| A worker builds a UI and you can't describe what you want | Workers can **generate images** for a concept first; `fac ui shots` captures every page and state with measurements for the evidence pack |
| Hours of work, and it isn't what you wanted | **Agree on the goal first**, or nobody starts coding |
| Every piece was checked, yet the whole thing is still awkward to use | **Different kinds of user try each version** before it ships, and you see the list first |
| You publish, then notice the mess | **A checkup before publishing**, plus a fresh install by someone new |
| Dead branches pile up | Confirmed on main, then **cleaned up automatically** |

## Does it work?

To be upfront: **we have no before-and-after data on the process changes yet.** Every task and merge records the version, so `fac stats` can compare them; we'll publish numbers once there are enough. Here's what we do have:

- **It saves quota:** 4 projects ran in parallel overnight and used only 7% of our weekly Claude Code quota (Max, $100 plan). Cheap workers wrote all the code.
- **Any of three can lead:** Codex and Antigravity have both led real runs. Five workers are tested: Devin, ZCode, Pi, Antigravity and Codex.

- **Why we changed it:** we audited 8 straight hours of two of our own projects. One sent out 14 code reviews and not a single hands-on check. Its automated tests ran 19 times and failed 8. One task went through 5 rounds of review, including an hour and a half after the serious problems were gone.
- **The gates hold:** a self-check tries to break through the gates. Nothing merges until every check passes, and they rerun on every change.
- **It has done a real job:** the bill-splitting tool above went from dispatch to check to merge with real Devin and Claude.

## Is it for you?

**Yes, if you:**
- want AI to finish a whole feature without being watched
- have AI coding tools and want them to split the work (one is enough to start; two let you cross-check across families)
- run several lines of work alone, and merging is always a fight
- want agents to work overnight and not dread the morning
- keep running out of Claude quota and want cheaper models to do more
- only have an idea and haven't worked out what it should be yet

**No, if you:**
- just need a typo fixed or a throwaway script: asking an AI directly is faster
- only have one AI tool: it runs; the check uses a fresh session of that family and the receipt says "same family"; work touching data, permissions, money or external APIs needs your go-ahead in your own words
- work on Windows: Linux and macOS only for now

## Install

**What you need:**

| Requirement | Notes |
|---|---|
| Linux / macOS | Windows isn't supported yet |
| A lead | [Claude Code](https://claude.com/claude-code), [Codex](https://developers.openai.com/codex/skills/) or Antigravity CLI, all tested |
| One AI coding tool as a worker (a second lets you cross-check families) | [Devin CLI](https://devin.ai), ZCode CLI, [Pi](https://pi.dev) (needs Node.js 22.19+), Antigravity CLI, Codex CLI and [OpenCode CLI](https://opencode.ai) (free models, no sign-in, a good first worker) are tested; DeepSeek Harness follows its docs and is not tested yet. One tool is enough to start: a fresh session of the same family checks it, marked "same family"; if a second family is only resting on quota, wait for it instead of downgrading. Once installed and signed in, it should show up in `fac agents`. When there is no free worker, `fac init`/`fac agents` suggest OpenCode (no sign-in, default model `opencode/deepseek-v4.1-flash-free`; official data statement: OpenCode does not store any of your data). Free models can disappear without notice, so install at least two free workers on different models |
| Git 2.39+, Node.js 18+, Python 3 | |
| A remote called `origin` | Every job branches from the main line on the remote. For a local-only project, a bare repository on the same machine will do |
| `gh`, signed in | Only for projects on GitHub |

When there is no free worker, `fac init` / `fac agents` suggest installing OpenCode (one command, no sign-in, default model `opencode/deepseek-v4.1-flash-free`):

```bash
curl -fsSL https://opencode.ai/install | bash
```

Official data statement: OpenCode does not store any of your data. Free models can disappear without notice, so install at least two free workers on different models; for the second model, add a small wrapper under `~/.config/factory/engines/` marked `# 同一家：` and `# 收费：免费`, see the [worker guide](scripts/engines/README.md).

> [!WARNING]
> **Workers run commands without asking you.** Use a machine or container with nothing important on it, and try a small project first.

### Claude Code

**1. Install**

```bash
npx skills add DwDestiny/agent-factory -g
```

It goes into `~/.claude/skills/factory`. Look for "Installed".

The extra commands, like `/factory-define`, are added the first time you start work and appear in your **next session**. To add them now, run `~/.claude/skills/factory/fac commands`.

**2. Use it.** Open Claude Code in your project and type:

```text
/factory I want to build…
```

The first time, it lists the AI tools and machines it found and asks which to use. Then it confirms the goal with you and gets going. It asks when it needs a decision from you.

To uninstall, run `~/.claude/skills/factory/fac commands --rm` to remove the extra commands, then delete `~/.claude/skills/factory`.

### Codex and Antigravity

Both have led real runs, and they work the same way: in a new session, ask the factory to map your business, or name any step.

**Antigravity:** install with the `npx skills add` command above, open Antigravity in your project and say “start the factory”.

**Codex:** pass `--codex` to the repository installer to install into `~/.agents/skills/factory`. After that, update with `~/.agents/skills/factory/fac update`. If that directory is a symlink you made yourself, the installer leaves it alone; update the checkout it points to.

```bash
npx github:DwDestiny/agent-factory --codex
```

In a new session, ask the factory to map your business, or type `$factory map the business` in the CLI. Use the step names in the table above. Codex skips Claude slash commands. Both installations share machine settings and the update channel. With this installer, update by running `~/.agents/skills/factory/fac update`.

| Role | What it does | Where to look |
|---|---|---|
| Codex (or Antigravity) lead | Sets goals, writes briefs, selects workers and checks evidence | Run `~/.agents/skills/factory/fac agents` in your project to list local candidates without calling a model |
| [Native subagents](https://developers.openai.com/codex/subagents/) | Ask two agents to inspect installation and tests separately, read-only, then collect both answers. Session permissions and concurrency limits apply | Lead conversation only, outside the factory job log |
| CLI workers | Put the brief header in order, `fac add` it to the queue, and the pump dispatches it. Give each job a distinct name and worktree | Check progress with `fac health` and reports under `_tmp/factory/<job>/out-<engine>/` |

Codex alone can plan, research and split tasks. Multiple Codex sessions or models count as one engine. For formal acceptance, name a different engine in the acceptance brief header, `fac add` it, and inspect the evidence before issuing a receipt. See the [worker guide](scripts/engines/README.md).

## Updates

It looks for a new version once a day, tells you, and updates when you say yes. Or do it yourself:

```bash
npx skills update factory -g
```

<details>
<summary><b>Want beta releases, or automatic rollback?</b></summary>

<br>

Use our own installer instead. If you've already installed, delete `~/.claude/skills/factory` first.

```bash
npx github:DwDestiny/agent-factory
```

What follows applies only to this way of installing. Update with `~/.claude/skills/factory/fac update`; if the dispatcher is on, add `--drain` to wait for running jobs first. If a new version won't start, it rolls back. Files you've edited are never overwritten.

| To get | Do this |
|---|---|
| New features early | `fac update beta` |
| Back to the stable channel | `fac update stable` |
| Updates without being asked | Add `FAC_AUTO_UPDATE=on` to `~/.config/factory/config` |

</details>

To turn off update checks, add `FAC_UPDATE_CHECK=off` to `~/.config/factory/config`. See [CHANGELOG.md](CHANGELOG.md) (in Chinese) for what's new.

## Commands

You rarely need to type these: say "start the factory" and the lead runs them. To do it by hand, run `fac start` first (it walks the startup steps one at a time), then write a brief from [assets/templates/](assets/templates/) and save it as `_tmp/factory/<task>/brief.md`. A "task" is the name you give a job, a "worktree" is the copy of the code that `fac wt` makes, and a "receipt" is the approval you record after a check.

Run `~/.claude/skills/factory/fac` or `~/.agents/skills/factory/fac` from your project directory. Below we call it `fac`.

| To do this | Run |
|---|---|
| See where things stand | `fac health` (one screen; `--holds` expands conditions, `--full` shows all details, `--json` for scripts) |
| See the factory at a glance (one page) | `fac board` writes a self-contained offline `~/.config/factory/board/index.html` (with embedded multi-window, per-project & version-compare snapshots); `fac board --serve` serves the 5-tier light/dark decision dashboard plus auth-protected `/api/data` on 127.0.0.1 only (port 8790 by default) and says at startup whether to open it directly or use a tunnel. On a remote machine the user's agent chooses ssh -L or an existing tunnel/reverse proxy; before public access, tell the user and require `--key-file <file>` (one line, at least 24 characters, mode 600), then open `/?k=<key>` once to get a cookie |
| One-command retrospective & comparison | `fac report [--all] [--days N|--period day|week|month] [--project <name>] [--ver <ver>] [--compare prev|vA..vB] [--md|--json] [--tz local|utc]` (`schema: 2`, same data contract as `fac board`) |
| Walk the startup flow, one step at a time | `fac start [--json] [--small]`; stops at the first missing step and says how to pass it |
| Create the folders, see what's missing | `fac init` |
| Start a branch | `fac wt <name>`, created in `_tmp/wt-<name>` |
| Have an AI write it | Put role and time limit in the first lines of the brief (leave engine out by default; name one only with a reason), then `fac add <task>` (runs executable `.factory/brief-check.sh` automatically before queueing; `fac run` is the old spelling: it now only queues the job, exit 64) |
| Queue jobs and fill free slots automatically | `fac pump`; run `fac hook install --target both` to install the client Stop hook so active jobs never run without a wake listener (`fac hook status` checks state; `fac hook heartbeat` / `fac hook watchdog` detect stalled leads) |
| Stop a running local or remote job cleanly | `fac stop <task> [--reason <note>] [--json]` (stops the whole process tree, pulls back WIP, marks user-stopped without counting as an environment failure) |
| Initialize and probe a remote worker machine | `fac places init <name> [--apply] [--json]` |
| See task types, split work & analyze DAG parallelism | `fac types`, `fac split [--graph|--check-batch] [--dir <dir>] [--json]` (loads project `.agents/skills/split-*/SKILL.md` notes, warns past 4 KB to promote checks into `.factory/brief-check.sh`; `--graph`/`--check-batch` flags dependency cycles, missing deps, hotspot contention and wave speedup) |
| Share one machine fairly between projects | `fac dispatch join` in each project, then `fac dispatch on`; `fac dispatch status` shows live queues/quotas, `fac dispatch report --eff` prints the 7-day efficiency, cache & diff-size baseline |
| Sync a project incrementally after a factory upgrade | `fac adopt [--done|--json]` (extracts the `old → new` `CHANGELOG` delta and audits concrete project gaps; `--done` stamps the synced version and expires the upgrade wake) |
| Have another AI check it | In the acceptance brief header write `角色：验收` and `作者工作树：<worktree>`, then `fac add <task>` |
| Check a few lines changed after approval | Add `短验收：是` to the acceptance brief header, then `fac add <task>` |
| Approve the check | `fac receipt <worktree> <task>` |
| Merge | `fac land <worktree> <title> <body file>`; `fac land --batch` merges several at once. If the remote copy is already safe locally, it is cleaned up after the merge |
| Put a condition on a branch | `fac hold <branch> <condition>` blocks the merge; `--release` blocks the release instead |
| Give up on a remote copy that can't be pulled back | `fac health --drop <task> <worker>` |
| See which planning steps are done | `fac stage` |
| Check whether the goal is clear | `fac goal` |
| Give the repository a checkup & coupling audit | `fac repo [--arch] [--json]` (`--arch` flags god-file hotspots, high-frequency co-change pairs and circular module imports) |
| Check the pre-release trial | `fac trial` |
| End-to-end full test with a test account | `fac fulltest [--ver <ver>] [--account <test account>]` (runs the project's test skill across the full flow and verifies four dimensions: reachable, usable, smooth, visual; enforced by `fac ready` before formal major releases) |
| UI screenshots, design gate & blind A/B compare | `fac ui shots` captures every page, state and width with measurements; `fac ui gate freeze|tokens|verify` enforces frozen design tokens, blocks raw color literals and requires visual evidence; `fac ui pair` outputs machine-readable blind-compare JSON; `fac ui` lists all UI tools |
| See which workers this machine has, record your choice | `fac agents` (aligned table of workers and billing/cooling state; `--json` for scripts), `fac agents use <names…>` |
| File an issue for the factory (preview by default) | `fac issue <draft> [--send]` |
| Clear a release for publishing | `fac ready <review task>` |
| Set up checks for a project | `fac verifier <worker>` |
| Watch for stuck workers | `fac watch` |
| Clean up merged work | `fac tidy` lists it, `--yes` deletes it |
| See which gates earn their keep | `fac gates` |
| See if a new version helps | `fac stats` |
| Find what you've had to say twice | `fac said` |
| Find skills nobody uses | `fac skills` |
| Every command and switch | `fac help` |

**Picking a worker and quota**: each engine script starts with `# 收费：免费|订阅|按量` (free / subscription / pay-per-use; override per family with `FAC_COST_<FAMILY>` in local config; unmarked means subscription). Startup scripts support `--quota`: within 20 seconds print one JSON line with `plan`, `windows` (`name`, `used_pct`, `resets_at`) and optional `left_usd`; if unavailable exit 3 and never print keys or email addresses. The pump queries every 10 minutes and stores `~/.config/factory/quota/<family>.json`; entries older than 30 minutes do not count and a failed query never blocks dispatch. Selection first skips the author group, resting workers and workers at their concurrency limit, then: free workers first (rotate among free ones, prefer a different model); subscription families are interleaved by family and normalized recent load (the most spacious account represents its family, weighted by the sum of remaining fractions across that family's accounts; healthy workers with no quota data are not starved); pay-per-use last. When the most spacious account in a subscription family reaches 70% used, the family is ranked after healthy subscription families with no `--quota` data; any window used 85% or more is reserved for work marked `优先`/`最前`; at 95% the worker takes no work. Workers with no quota data are ordered by recent job count as before. `FAC_PREFER` still wins first, but steps aside once a window is over 85%. A free worker that fails a job (not its own fault) or whose work fails acceptance is replaced by a subscription worker next time. When quota runs out and another family can take over, switch immediately instead of waiting inside `fac run`; wait only when no one else can. Every worker that wrote a branch counts as the author group, and review/acceptance avoid all of them: `改动作者：` accepts several space-separated names, and when omitted they are collected from tally records and `out-*` directories. A worker named with a reason is not replaced merely for a recent rate limit, only when quota is really exhausted; when a sibling account in the same family is at least 5 percentage points more spacious (or the named one is cooling down, near its rate limit, at its concurrency cap, over 85%, or both have no quota data but the sibling took fewer recent jobs), it switches automatically and explains `同家族均衡`; a reason containing `单账号`/`只用这个账号`/`仅此账号` keeps the named account; a reason of `只有那家能做` waits for that worker instead of switching. `fac agents` and `fac dispatch status` print one line per family with cost type, each window's usage, reset time (including date `MM-DD HH:MM` across days) and when it would run out at the current rate. Worker selection also scores recent health from rate-limit frequency, failures and rework rounds, dynamically scaling down effective concurrency on degraded workers and recovering automatically; when every other family is in long cooldown it falls back to a fresh same-family check session, and independent-quota accounts in the same family automatically switch to a healthy sibling on rate limits.

**The dispatcher**: with several projects open on one machine, each used to dispatch for itself and the quickest took every slot. With the dispatcher on, one resident loop hands out jobs for all of them. Shares are equal unless you change them with `fac dispatch share <project> <weight>`, a job that has waited too long goes first, and one broken project doesn't hold up the rest. `fac dispatch status` shows who is waiting, for what and for how long (`--full` full text, `--json` for scripts), and where each thing's checks stand ("changed → reviewed → acceptance running → CI green"); it also lists held remote leases (which job, which host, how long, when it will retry next); `fac dispatch off` stops it. `on` needs systemd on Linux; on a Mac, keep `fac dispatch run` open in a terminal. Held leases are collected again by the dispatcher at growing intervals (first after 5 minutes, then doubling; only when the machine is reachable, one at a time, never blocking other steps). After the author hands in work, the factory itself queues review, acceptance (plus a UI walk-through when interface files changed) and CI, and wakes the main session once with one combined conclusion when they all have results ("ready to merge", or "needs rework" with a ready-made rework brief draft; it does not rework on its own, unless `.factory/config` sets `FAC_AUTO_REWORK=on`, which queues one rework round and only wakes if the second round fails too). CI pushes a temporary check branch whose prefix comes from `FAC_CI_PREFIX` in `.factory/config` (default `fac-check/`); if no run shows up within 3 minutes it records "CI did not trigger". Projects that don't need CI skip it automatically, and `FAC_AUTO_CI=off` turns it off. Whenever a job finishes, gets a verdict or gets stuck, the main session is woken: keep `fac pump` running in the project to receive it, and a dispatcher restart does not break it; wakes that no longer matter (the job was re-dispatched, passed or merged since) collapse into one line, see them with `fac pump --expired`. A job gets the time its brief states (`时限：N 分钟`), or 30 minutes if it states none. A low acceptance first-pass rate no longer throttles width: below 30% sends a quality reminder, and below 20% with enough samples wakes the gardener sweep (deduplicated by failure set so no new failure means no hourly repeat; findings funnel into `.factory/brief-check.sh`, `split-*` and `verify-*`); factory-wide seat, per-project width and controller-backlog limits are gone in favor of per-machine reserve thresholds, stale suspended entries for jobs removed from the queue are pruned, deletion/copy-back, file-number reads and terminal output go through `scripts/boundary.py`, and destructive `git` (`push`/`stash`/`reset --hard`/`switch -f`/`checkout -f`) plus `pkill`/`killall` are blocked inside worker sandboxes by `scripts/engines/git-guard.sh`. Static brief prefixes are pinned at the top with 15-minute zero-wait tie-breaker soft affinity (`FAC_AFFINITY_TTL=0` to disable), plus same-job rework `--resume`, clean-base `--fork` and automatic 2-error circuit-breaking back to cold start (`FAC_SESSION_REUSE=off` to disable; cross-job warm slots `FAC_WARM_SLOT` remain off by default) and a 7-day baseline via `fac dispatch report --eff`; per-job CI (local incremental CI capped at 1800s and `FAC_INCR_CI_MAX=2`) and acceptance default to incremental impact scoping via `.factory/impact.json` with automatic full-run fallback and miss circuit-breaking (`FAC_INCR_CI=off`, `FAC_INCR_ACCEPT=off`; batch/release/mainline/core files always run 100% full), and review-capped branches auto-mark review `SKIP` straight into independent acceptance instead of stalling the queue. Remote pushes and relays run `scripts/sanitize.py` secret scanning plus `.factory/no-ship` single-commit snapshots (with `.factory/sanitize-allow` inherited by worktrees and `# fac-sanitize-ok` allowlists), waking immediately with exact `file:line` hits instead of retrying deterministic blocks; they also sync `_ref/` read-only materials and auto-reset genuinely diverged remote copies. The resident dispatcher runs a single-instance cross-project patrol in-process (`fac patrol [--once|--fix|--json]`, zero extra per-project processes): it monitors dispatcher liveness, disk/inodes, engine cooldowns, dead leases and cross-project stalls (filtering out self-emitted patrol/idle wakes), merges multi-project owner alerts into one digest (`FAC_NOTIFY_CMD` → `FAC_NOTIFY_WEBHOOK` → desktop notification) and surfaces them at the top of `fac dispatch status`, `fac health` and `fac board`; factory-owned faults can be drafted or filed via `fac issue-report` after strict allowlist redaction and `sanitize.py` fail-closed rescan (`ask` default / `auto` / `off`, configured during `fac start`). Multi-host placement adds affinity skew yield (`FAC_AFFINITY_MAX_SKEW_CPU`), `active_jobs` tie-breaking, a shorter 90s/60s startup reservation window, lightweight default judge resources (`0.5c/1G` review, `1c/2G` CLI acceptance, `1.5c/3G` UI check), and `-w "$FAC_CI_WORKFLOW"` filtering in `ciwait`. Batch merges (`fac land --batch`) automatically rerun failed shards once via `gh run rerun --failed` before bisecting when `1..FAC_BATCH_FLAKE_MAX` (default 2) matrix shards fail (`FAC_BATCH_FLAKE_RERUN=0` disables); author hand-ins automatically log diff size to `metrics-size.jsonl` (flagging `> 1200` lines or `> 12` files across `fac dispatch report --eff` and `fac report`); and when the dispatcher restarts onto a higher factory version it wakes active projects with an incremental upgrade notice (`FAC_UPGRADE_WAKE=off` disables; idle projects get a quiet `fac health` hint) resolved via `fac adopt --done`.

Where a job runs: when the pump dispatches a job from the queue it picks automatically among the places you have registered and authorized (this machine, remote worker machines, shared machines). Once placed it prints one line saying where the job went, by which rule, under which grant, why the other places were ruled out, and how to change it; while it waits in the queue it says what it is waiting for and which position it holds. To change: `FAC_LOCAL_RUN=on` keeps jobs on this machine, `FAC_HOST=<name>` pins one place, `FAC_PLACE_DENY=<name,type,*>` forbids places; a remote machine needs “自动” (auto) for that worker in `migrate`. Preview with `fac plan <task> <worker> <role>`.

**Dispatch by type**: a brief header can carry six more lines: type, territory, estimate, risk, urgent and batch (`fac types` shows the table, `fac split` walks the seven steps). `fac add` enforces a default split/parallel hard gate (`FAC_SPLIT_GATE=on`, rejecting author briefs missing `地盘：`/`预估：` lines or exceeding `FAC_SPLIT_MAX_LINES=600` lines / `FAC_SPLIT_MAX_SCOPES=10` scopes with exit 2 and `fac split --graph` guidance; explicit `绕过：任务过大 <reason>` logs to `bypass.tsv`, and overlapping undeclared territories trigger an enqueue conflict warning). Jobs with overlapping territories queue; there is no default global seat or per-project width cap (jobs dispatch whenever free machine capacity stays above reserve thresholds; set `FAC_WIDTH`/`FAC_SEATS` if you want an explicit cap), and author work estimated above 60 minutes is refused: send a scouting job first. A time limit written in the brief wins; only a missing one comes from the type. When checks fail, the pump merges findings into a ready-made rework draft (preserving the original territory/estimate headers, and auto-queuing one rework round if `.factory/config` sets `FAC_AUTO_REWORK=on`). `FAC_FLOW=off` restores the old behaviour.

**UI and images**: UI and interaction work supports a dual-track flow (see `assets/design-team/dual-track.md`): the lead and design subagents freeze design tokens and golden mockups under `.factory/design/`, workers implement in parallel, `fac ui gate` enforces the frozen contract, token scan and dual-width visual evidence before merge, and `fac ui pair` outputs machine-readable blind-compare JSON. `fac ui shots` captures every page, state and width from the page list and writes screenshots and measurements (`manifest.json`, `measure.json`) into the evidence pack. A brief that says `需要：生图` makes fac start a relay outside the lead machine's sandbox: the worker gets only a one-time token and a loopback address, and the image key never enters the sandbox.

When the project's origin is on a company-internal code platform and a place plugin fetches from origin itself (meta says `needs_origin=yes`), that side has no credentials and cannot fetch, so by default no job is sent there. To relay through a private repository under your own GitHub account you have to agree first: `fac resources --grant relay-github=yes --relay-ack "<what you said when you agreed>"` (the quote and the time go into `~/.config/factory/policy.ack`; a `yes` hand-edited into `policy` does not count as on); turn it off any time with `fac resources --grant relay-github=no`. The code leaves the company's code platform, so check that your company allows it before turning it on; branches are deleted when done, but deleting a branch is not the same as erasing it. `fac health` lists how many branches of this project are still in the relay repository and reminds you to clean up once they are 3 days old. See [`scripts/places/README.md`](scripts/places/README.md).

Cleanup after every job, so disk and inodes don't run out: each job's temporary files live in its own directory (`_tmp/factory/<job>/out-<worker>/tmp` on this machine, `~/fac/out/<job>/tmp` on a remote machine) and are deleted as soon as the job ends. On a remote machine, once the results are pulled back and checked, `~/fac/out/<job>` and `~/fac/work/<job>` go together; after a failed pull, or while a recovery is pending, they stay and go once the recovery succeeds. When the local worktree is already gone, recovery fetches the remote head into `refs/fac/<job>` and saves uncommitted changes as a patch in that job's out directory before releasing the slot; if the fetched commits are in neither local branches nor mainline it wakes the main session once and says which ref holds them. Remote leftover processes of a job that has an exit code and no master lease (cwd still under that job's `~/fac/work/<job>` or `~/fac/out/<job>`, or carrying its token) are reaped after 30 minutes with TERM then KILL and one log line; anything whose owner cannot be determined and any other directory is left alone. Before every dispatch to a remote machine it sweeps leftovers: only those untouched for days, not used by any process, with no lease on the controller, and with no uncommitted changes, no ignored files (dependency caches such as `node_modules` do not count) and no unpushed commits in the work directory are deleted; if anything is unclear it is kept and said. Only leftovers dispatched by this same controller are swept (the result directory records a random controller id); another controller's are left alone, and old directories without that mark wait 14 days. Expired `fac/mat-<commit>` material branches in the bare repository go too. Days to keep: `FAC_KEEP_DAYS` (default 3). A place whose free disk or free inodes are under the floor takes no jobs (`FAC_DISK_MIN` default 5G, `FAC_INODE_MIN` default 10%), and `fac health` lists both for this machine and every place, flagging anything under the floor.

`fac` reads `.factory` from the main checkout. If that checkout is on another branch, `.factory` has files not committed into the repository, or it differs from the main branch on `origin`, `fac health` reports it and author dispatch and merging stop. Only runtime state under `queue/` and `pump/` is exempt; other `.factory` files still count as uncommitted even when `.gitignore` excludes them. To bypass once, set `FAC_FACTORY_MISMATCH=<reason>`. For a queued job, put `绕过：项目配置 <reason>` in the brief header: it covers that job and that version of the brief only, and never opens the acceptance, review, merge or release gates. In a public repository where `.factory` stays local and out of Git, agree once and run `fac factory local --ack <your words>`: from then on it is not compared with the main branch, only checked for missing files. `fac factory` lists these projects and `fac factory rm` withdraws one.

Adding another AI tool takes one small script (the shared sandbox and relay parts live in `engine-lib.sh`): see [scripts/engines/README.md](scripts/engines/README.md). Projects outside GitHub work too: see [assets/templates/project-rules.md](assets/templates/project-rules.md). Both are in Chinese.

## Never the same hole three times

<img src="assets/images/climb-en.webp" alt="Staircase: same mistake twice, move it up a step. Reminder, test, auto-block, can't happen." width="100%">

A busy AI will forget a written reminder. So when a mistake happens a second time, we move it up a step, ideally to the point where **it can't happen at all**. That includes anything you've had to say twice: you shouldn't have to say it a third time.

The skill follows its own rule. A lesson gets in only if it still holds with the project details removed, and has been seen in two places.

## What we learned from pstack

Lauren Tan ([@poteto](https://x.com/poteto)), known to Chinese developers as "Sister Potato" (土豆姐), created pstack. It's the foundation of this project and well worth reading for yourself.

| From pstack | How we use it |
|---|---|
| Trust first, then parallelize | The first task goes all the way through before a second starts |
| Give each project its own verification skill | One command, `fac verifier`, has an AI build it |
| A verdict belongs to a specific change | Approvals are tied to the change's fingerprint: rebase is fine, edits or changed surrounding code are not |
| Turn lessons into checks, not documents | Repeated mistakes move up a step |
| Load instructions by situation | Small guides, each read only when needed |

| Where we differ | Why |
|---|---|
| Rules become scripts wherever possible | We didn't follow the written ones either |
| Author and checker should be different families | If a second family is usable it must be used; if it is resting on quota, wait for it; with only one installed, a fresh same-family session checks it and is marked "same family"; data, permission, money and external-API work needs the user's exact words |
| Reviews have a limit | Ask an AI to find problems and it always will |
| Written in Chinese | It's the language we work in |

The acceptance part is adapted from pstack's `create-verification-skill` and `maintain-verification-skill` (MIT). See [NOTICE.md](NOTICE.md). Grading how work gets done and comparing versions were inspired by Warp's [Open Factory Spec](https://github.com/warpdotdev/open-factory-spec). This is an independent project, not affiliated with pstack or Cursor.

## Current limits

- macOS support is new. The self-check runs on macOS every time; real jobs have only been run by a contributor on their own Mac.
- Without systemd (on macOS or in a container, say) it still runs, but can't cap how many resources workers use. The sandbox script is Linux only.
- The planning steps are new. No real project has gone through all of them yet.
- Version plans, the pre-release trial and the requirement review are new. We ran the trial by hand once on a real project; the command and the check arrive in this version. Dispatch by type, automatic rework, UI screenshots and image generation are new in this version too; screenshots need Chrome or Chromium on the machine.
- The sweep (`fac sweep`) runs on this machine only: it reads the local ledger and job records, and queues when the machine is busy. A sweep that produced no result does not count.
- With Codex or Antigravity as the lead, history-based skill usage is unavailable. During a sweep, review corrections in the current conversation, record them and confirm with `fac said --reviewed`.
- The three reviews are new. Before publishing, run `fac ready` yourself or put it in your release script; nothing stops a direct publish.
- The checkup only knows how to verify package entry points for npm.
- Dispatch puts work on this machine first when it fits; remote worker machines are used only once it is full. A remote machine needs the project's toolchain (Node, Java and so on) installed, or it cannot take work that builds. `fac resources` lists the tools on each remote machine, and `fac health` warns when the host takes back this machine's CPU (a burstable cloud instance out of credits).
- For a remote job whose worker sandbox hides `~/fac`, the temporary directory falls back to the system temp directory (one line in the remote `driver.log` says so), so that worker's temporary files are not collected. Leftovers are swept only when the next job is dispatched to that machine; with no dispatch they stay.
- Acceptance cannot be bypassed with a reason: merging and releasing both need a VERIFIED receipt for that change. Changes to ordinary documents or version numbers only are recognised by a script and merge directly; a few lines changed after approval get `短验收：是` in the brief header, which checks only the difference; if you looked at it yourself, use `fac receipt <worktree> --user <your words>`. The acceptance brief needs a section `照样要能用的` (what must still work); write `没有收紧` when no permission or guard was tightened.
- Before dispatching acceptance, the brief must pick one: `需要：界面验收` (clicks through real pages, so it only goes to a place that can open a browser) or `需要：无界面`. A command-line-only project declares `FAC_UI=no` once in `.factory/config` and can leave the line out. With neither, `fac add` does not take the brief and nothing is dispatched; `fac plan` says which line to write; when nowhere fits, `fac plan` says how many places can do UI acceptance.
- Running `gh pr merge` directly gets around the gates. To close that hole, protect your main branch on GitHub.
- Merging through GitHub hasn't been tried on a real repository yet. The run above used plain Git.
- The requirement review only knows numbers: a number counts only when a brief writes it as `issue #N` or `issue N` (any other `#number` counts only when `gh` is available and N is an open issue of that repo; numbers qualified by another repository, links to another repository's issue, or preceded by “upstream” don't count), while requests made in passing and briefs that cite no number aren't blocked. `fac health` only lists open issues on GitHub, and skips it when `gh` is unavailable.

Something annoying? [Open an issue](https://github.com/DwDestiny/agent-factory/issues). What we'd most like to know: **which gate made you want to sneak around it?** In Claude Code, type `/factory-issue what happened` (in Codex or Antigravity, ask it to file an issue for the factory). It works out whether a rule was skipped or the rule itself has a hole, strips private details, checks for duplicates, and shows you the draft before sending.

## Contributors Wall

<img src="assets/images/wall-en.webp" alt="Contributors Wall: the first frame holds a robot with a wrench, five empty frames with question marks, a tag saying You're next, and a robot holding a PRs welcome sign" width="100%">

**Get one pull request merged and you're on the wall.** Your name and avatar go up here with what you did, and the release notes thank you by name.

| Contributor | What they did |
|:---:|---|
| <a href="https://github.com/McBonB"><img src="https://avatars.githubusercontent.com/u/71627420?v=4&s=160" width="80" alt="Avatar of 腹肌凡"><br><b>腹肌凡</b></a> | 🥇 **First contributor**<br>Got the factory running on macOS ([#2](https://github.com/DwDestiny/agent-factory/pull/2))<br>Added two workers: ZCode ([#2](https://github.com/DwDestiny/agent-factory/pull/2)) and Pi ([#3](https://github.com/DwDestiny/agent-factory/pull/3)) |
| <a href="https://github.com/Pidan0"><img src="https://avatars.githubusercontent.com/u/45560548?v=4&s=160" width="80" alt="Avatar of 升哥"><br><b>升哥</b></a> | Let Codex run the factory as the lead ([#4](https://github.com/DwDestiny/agent-factory/pull/4))<br>Added two workers: Antigravity and DeepSeek ([#4](https://github.com/DwDestiny/agent-factory/pull/4))<br>`fac agents` lists the workers you can use ([#4](https://github.com/DwDestiny/agent-factory/pull/4)) |
| **You next?** | Pick something below and open a PR 👇 |

<a href="https://github.com/DwDestiny/agent-factory/graphs/contributors"><img src="https://contrib.rocks/image?repo=DwDestiny/agent-factory" alt="Avatars of all contributors"></a>

### Want a frame? Pick one

| Job | Difficulty | Where to start |
|---|---|---|
| **Add a new worker** (Gemini CLI, Kimi…) | ⭐ | Write one launch script as in [scripts/engines/README.md](scripts/engines/README.md); the self-check tells you if it follows the contract |
| **Share a lesson you learned the hard way** | ⭐ | Same mistake twice in your project? If it still holds without the project details, add it to [references/candidates.md](references/candidates.md) |
| **Make it run on Windows** | ⭐⭐⭐ | Linux and macOS only for now. A contributor built macOS support single-handed; Windows is waiting for you |
| **Build a real project with it and tell us what chafed** | ⭐⭐ | Go from `/factory-define` to a release, then [open an issue](https://github.com/DwDestiny/agent-factory/issues) about the gate you wanted to sneak around |
| **Translate and polish** | ⭐ | The skill itself is in Chinese; better English in the README and command output is welcome |

**How:** branch from `beta`, run `fac selfcheck` until it all passes, and open a PR against `beta`. Another AI reviews it first, then a human.

## fac check: keep heavy jobs off the controller

`fac check -- npm test` sends a full test suite or CI run to a worker machine with a free slot: picking, authorization and the occupancy ledger work exactly as for dispatched jobs. Only Git-tracked files plus uncommitted changes are sent; ignored files and secret-bearing ones such as `.env` stay home. Output streams back live, the exit code is passed through as is; a dropped connection moves to another machine, and 78 means no machine could run it. With no remote machine registered it runs locally; `--local` forces local (one at a time, lower priority). In `.factory/config`, `FAC_CHECK=远程：<command>` makes the pre-merge check in `fac land` take the same path; the old form still works. Run only single test files on the controller.

## License

[MIT](LICENSE). Illustrations are AI-generated. And the sprouting potato? That one's for @poteto.
