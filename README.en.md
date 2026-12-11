<p align="center"><a href="README.md">简体中文</a> · <b>English</b></p>

<img src="assets/hero-en.webp" alt="Agent Factory: Your AI says it's done. Prove it before you merge." width="100%">

<p align="center">
  <a href="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml"><img src="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml/badge.svg" alt="Self-check"></a>
  <a href="https://github.com/DwDestiny/agent-factory/releases"><img src="https://img.shields.io/github/v/release/DwDestiny/agent-factory?color=1F2A44&label=version" alt="version"></a>
  <img src="https://img.shields.io/badge/license-MIT-1F2A44" alt="MIT license">
  <img src="https://img.shields.io/badge/platform-Linux-E8502E" alt="Platform: Linux">
</p>

**Agent Factory is a Claude Code skill.** Tell it what you want built, and it runs several AI coding tools to get there: one writes the code, a different one actually uses it, and only proven work gets merged.

It builds on [pstack](https://github.com/cursor/plugins/tree/main/pstack) by [Lauren Tan (@poteto)](https://x.com/poteto): **make one task trustworthy before you run many in parallel.**

[Watch it say no](#watch-it-say-no) · [Is it for you?](#is-it-for-you) · [Get started](#get-started) · [Updates](#updates) · [What we learned from pstack](#what-we-learned-from-pstack)

> [!NOTE]
> The skill's instructions and `fac` output are in Chinese. You can talk to Claude in English.

## Sound familiar?

<img src="assets/pain-en.webp" alt="Four-panel comic: work that is called done but breaks; endless reviews; branches stacked on branches; falling into the same hole twice" width="100%">

Getting one AI to write code is easy. Getting several to do it at once, and still sleeping at night, is not.

We hit all four of these ourselves. The rules here come from two real projects and nearly 500 dispatched tasks.

## How it works

<img src="assets/flow-en.webp" alt="Production line: set goal, build, cross-check, merge gate, learn. Work that fails goes back to build." width="100%">

1. **Set goal:** ask whether the feature is worth building, then define what "done" means.
2. **Build:** your Claude Code acts as the lead. It hands out work instead of writing code.
3. **Cross-check:** an AI that didn't write the code uses it like a real user and keeps the evidence.
4. **Merge gate:** a script decides. Unproven work, a broken main branch, or stacked branches won't get through.
5. **Learn:** a mistake that happens twice becomes an automatic check.

You decide three things: direction, boundaries, and spending.

## Watch it say no

This is from a real run. Devin wrote a small bill-splitting tool, and we tried to merge it right away:

```console
$ fac land wt-split "Split the bill" body.md
No acceptance receipt (any change means checking again).
Use fac accept to have a different AI check it…
```

**Blocked.** Could Devin check its own work?

```console
$ fac accept split-acc devin wt-split
devin is the author. Pick a different one.
```

**Also no.** So Claude checked it:

```console
$ fac accept split-acc claude wt-split
- Main case: 100 3 → 33.34 / 33.33 / 33.33, adds up exactly
- Bad input: zero people, text as the amount, negatives,
  missing arguments… all rejected
- Question for you: every error prints the same usage line and
  never says what went wrong. You asked for a message people can
  understand. Is this good enough?
== split-acc: VERIFIED (claude checked devin's work, 1 piece of evidence)
```

That last question is the valuable part. Passing tests would never tell you that users might be confused.

<sub>Real output, translated from Chinese and shortened.</sub>

## What you get

| AI coding as usual | With the factory |
|---|---|
| The author says "it's done" | **A different AI uses it** and shows evidence |
| Rules live in a prompt and get forgotten | **Rules live in a script** that won't let you past |
| Retesting after a change is a judgment call | Change one space and **the approval is void** |
| Reviews never end | **Two rounds at most**, then merge if nothing serious is left |
| "I'll test it before merging" gets forgotten | It becomes **a condition that blocks the merge** |
| An agent hangs and nobody notices | 20 quiet minutes **triggers an alert** |
| Dead branches pile up | Confirmed on main, then **cleaned up automatically** |

## Is it for you?

**Yes, if you:**
- want AI to finish a whole feature without being watched
- have two or more AI coding tools and want them to split the work
- run several lines of work alone, and merging is always a fight
- want agents to work overnight and not dread the morning

**No, if you:**
- just need a typo fixed or a throwaway script: asking an AI directly is faster
- only have one AI tool: it runs, but the cross-check loses much of its value
- work on macOS or Windows: it's Linux only for now

## Get started

**You need** Linux, [Claude Code](https://claude.com/claude-code), Git 2.39 or later, Node.js 18 or later, Python 3, and one more AI coding tool. [Devin CLI](https://devin.ai) is tested; Codex CLI is not. If your project is on GitHub, install `gh` and sign in.

> [!WARNING]
> **Workers run commands without asking you.** Use a machine or container with nothing important on it, and try a small project first.

**Step 1. Install it**

```bash
npx github:DwDestiny/agent-factory#stable
```

**Step 2. Open Claude Code in your project and type:**

```text
/factory I want to build…
```

It checks your machine and tools, confirms the goal with you, and gets going.

**Step 3. There isn't one.** It asks when it needs a decision from you.

<details>
<summary><b>Prefer to run the commands yourself?</b></summary>

<br>

`fac` is `~/.claude/skills/factory/fac`. Run it from your project directory.

| To do this | Run |
|---|---|
| See where things stand | `fac health` |
| Start a branch | `fac wt <name>` |
| Have an AI write it | `fac run <worker> <task> <worktree>` |
| Have another AI check it | `fac accept <task> <worker> <worktree>` |
| Approve the check | `fac receipt <worktree> <task>` |
| Merge | `fac land <worktree> <title> <body file>` |
| Set up checks for a project | `fac verifier <worker>` |
| Watch for stuck workers | `fac watch` |
| Clean up merged work | `fac tidy --yes` |
| See if a new version helps | `fac stats` |
| Find what you've had to say twice | `fac said` |
| Find skills nobody uses | `fac skills` |

Adding another AI tool takes one small script: see [engines/README.md](engines/README.md). Projects outside GitHub work too: see [templates/project-rules.md](templates/project-rules.md). Both are in Chinese.

</details>

## Updates

It looks for a new version once a day, tells you, and updates when you say yes. Or do it yourself:

```bash
~/.claude/skills/factory/fac update
```

If the new version won't start, it rolls back. Files you've edited are never overwritten.

| To get | Do this |
|---|---|
| Stable releases (default) | `fac update stable` |
| New features early | `fac update beta` |
| Updates without being asked | Add `FAC_AUTO_UPDATE=on` to `~/.config/factory/config` |
| No update checks | Add `FAC_UPDATE_CHECK=off` to the same file |

See [CHANGELOG.md](CHANGELOG.md) (in Chinese) for what's new.

## Never the same hole three times

<img src="assets/climb-en.webp" alt="Staircase: same mistake twice, move it up a step. Reminder, test, auto-block, can't happen." width="100%">

A busy AI will forget a written reminder. So when a mistake happens a second time, we move it up a step, ideally to the point where **it can't happen at all**. That includes anything you've had to say twice: you shouldn't have to say it a third time.

The skill follows its own rule. A lesson gets in only if it still holds with the project details removed, and has been seen in two places.

## Does it work?

To be upfront: **this version is brand new, and we have no before-and-after data yet.** Every task and merge records the version, so `fac stats` can compare them; we'll publish numbers once there are enough. Here's what we do have:

- **Why we changed it:** we audited 8 straight hours of two of our own projects. One sent out 14 code reviews and not a single hands-on check. Its automated tests ran 19 times and failed 8. One task went through 5 rounds of review, including an hour and a half after the serious problems were gone.
- **The gates hold:** a self-check tries to break through the gates. All 70 checks pass, and they rerun on every change.
- **It has done a real job:** the bill-splitting tool above went from dispatch to check to merge with real Devin and Claude.

## What we learned from pstack

Lauren Tan ([@poteto](https://x.com/poteto)), known to Chinese developers as "Sister Potato" (土豆姐), created pstack. It's the foundation of this project and well worth reading for yourself.

| From pstack | How we use it |
|---|---|
| Trust first, then parallelize | The first task goes all the way through before a second starts |
| Give each project its own verification skill | One command, `fac verifier`, has an AI build it |
| A verdict belongs to a specific change | Approvals are tied to the change's fingerprint: rebase is fine, edits are not |
| Turn lessons into checks, not documents | Repeated mistakes move up a step |
| Load instructions by situation | 9 playbooks, read only when needed |

| Where we differ | Why |
|---|---|
| Rules become scripts wherever possible | We didn't follow the written ones either |
| Author and checker must be different AIs | The same model tends to make the same mistakes |
| Reviews have a limit | Ask an AI to find problems and it always will |
| Written in Chinese | It's the language we work in |

The acceptance part is adapted from pstack's `create-verification-skill` and `maintain-verification-skill` (MIT). See [NOTICE.md](NOTICE.md). Grading how work gets done and comparing versions were inspired by Warp's [Open Factory Spec](https://github.com/warpdotdev/open-factory-spec). This is an independent project, not affiliated with pstack or Cursor.

## Current limits

- Tested only on Linux. Without systemd (in a container, say) it still runs, but can't cap how many resources workers use.
- Claude Code is the only lead we've tried.
- Running `gh pr merge` directly gets around the gates. To close that hole, protect your main branch on GitHub.
- Merging through GitHub hasn't been tried on a real repository yet. The run above used plain Git.

Something annoying? [Open an issue](https://github.com/DwDestiny/agent-factory/issues). What we'd most like to know: **which gate made you want to sneak around it?**

## License

[MIT](LICENSE). Illustrations are AI-generated. And the sprouting potato? That one's for @poteto.
