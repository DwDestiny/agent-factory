# Contributing to Agent Factory

Thanks for helping improve Agent Factory. Bug reports, feature ideas, documentation fixes, and code contributions are welcome in English or Chinese. 欢迎用中文或英文参与贡献。

Please follow our [Code of Conduct](CODE_OF_CONDUCT.md). For security issues, do not open a public issue; follow [SECURITY.md](SECURITY.md) instead.

## Ground rules

- Keep contributions general-purpose. Rules, templates, and scripts in this repository must work for any user's machine and project; do not add project-specific names, machine names, credentials, or local paths. The bar for what belongs here is in [references/learn.md](references/learn.md).
- Keep machine-specific configuration and secrets out of Git. Personal settings belong under `~/.config/factory/`.
- Prefer small, focused changes. Reuse existing components and scripts before adding new abstractions.
- Update documentation together with behavior changes. When a document exists in both Chinese and English (currently [README.md](README.md) and [README.zh-CN.md](README.zh-CN.md)), keep both in sync.

## Development workflow

1. Start from the `beta` branch and create a focused branch.
2. Make the change, adding or updating self-checks when you change behavior.
3. Run the checks that cover your change while you work.
4. Commit in small, logical steps with a clear message.
5. Open a pull request against `beta` and fill in the pull request template.

## Local self-check commands

Use the narrow check first, then the full self-check before opening a pull request:

```bash
fac selfcheck --list                 # list available sections
fac selfcheck --only text            # run one section related to your change
python3 scripts/portability.py       # portable shell/Python/JS and bash 3.2 rules
python3 scripts/orphans.py .         # referenced-but-unreachable files
fac selfcheck                        # full self-check before submitting
```

If you change checks or scripts, also run the tests that directly cover that area. CI runs the full suite in parallel shards.

## Adding a new worker

Workers are small executable launcher scripts. The authoritative contract, sandbox/relay settings, quota probing, and examples are in [scripts/engines/README.md](scripts/engines/README.md).

- Put personal worker launchers in `~/.config/factory/engines/`; bundled general-purpose launchers live in `scripts/engines/`.
- Read [scripts/engines/README.md](scripts/engines/README.md) before adding a launcher, including the `# 用的命令：` / `# 同一家：` / `# 收费：` header lines and the `--probe` / `--quota` conventions.
- Never commit login state, API keys, or machine-specific engine configuration. Use `~/.config/factory/engines.d/<worker>.env` for per-machine settings.

## Pull request guidelines

- Describe what changed and why, and list the local commands you ran.
- Keep secrets, private machine names, and internal project names out of code, logs, screenshots, and commit messages.
- Confirm whether documentation changed; if it did, sync the Chinese and English versions.
- Do not edit acceptance tests to make a failing change pass.
- One pull request should cover one coherent change so it can be reviewed and reverted independently.

## Contributor wall

When your pull request is merged, we add you to the contributor wall in both [README.md](README.md) and [README.zh-CN.md](README.zh-CN.md), and thank you by name in the changelog. Each entry includes your avatar, name, what you contributed, and the pull request number. Mention in your pull request if you prefer a different display name or avatar link.
