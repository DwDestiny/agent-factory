# Security Policy

## Supported versions

Security fixes are provided for the latest stable release and the latest beta release. Older releases are not supported; please upgrade before reporting an issue.

| Version track | Security fixes |
|---|---|
| Latest stable | Yes |
| Latest beta | Yes |
| Older versions | No |

## Reporting a vulnerability

Please report security vulnerabilities privately through GitHub Security Advisories:

https://github.com/DwDestiny/agent-factory/security/advisories/new

Do **not** open a public issue, discussion, or pull request for a vulnerability. Public disclosure before a fix is available puts users at risk.

In your private report, include:

- The affected version and component or script.
- Steps to reproduce and the expected impact.
- Any sanitized logs or evidence needed to understand the issue.
- Do not include real credentials, tokens, private machine names, or internal project names; redact them first.

We will review the report, work on a fix, and coordinate disclosure with you through the advisory.

## Safety boundaries: sandboxing and redaction

Agent Factory is a coding agent workflow, so understand these boundaries before installing or reporting:

- **Workers run commands by design.** The factory can launch coding CLIs and run tests or shell commands without asking for each command. Review the project and the tools you connect it to.
- **Sandboxing depends on the host.** Where `bwrap` is available, workers run in a sandbox with a temporary home, filtered environment, and only explicitly allowed read-only paths mounted. On hosts without sandboxing (for example macOS without `bwrap`), the launcher reports that it is running without a sandbox and falls back to the host environment.
- **Credentials stay outside the repository.** Secret values belong in your local `~/.config/factory/` setup or provider environment, not in the repository, task briefs, logs, or issue reports. Sandboxed launchers strip common secret-looking environment variables and proxy API keys through a local relay.
- **Issue reports are redacted before sharing.** `fac issue-report` classifies factory bugs, sanitizes text, and fails closed to a local draft when it cannot verify that a report is safe to share. Automated redaction is a safety net, not a guarantee: review every report (and any screenshots or logs) before posting it publicly.
- **Local configuration is not published.** Machine registrations, host aliases, provider sessions, and authorization answers stay under `~/.config/factory/` and must never be committed.

See the warning in [README.md](README.md) and [README.zh-CN.md](README.zh-CN.md) for operational details. To report a vulnerability, use GitHub Security Advisories as described above.
