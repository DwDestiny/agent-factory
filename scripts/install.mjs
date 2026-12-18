#!/usr/bin/env node
// Input: --codex、--beta（可选）。Output: 装到对应主管的 skills/factory。Pos: npx 入口；已装过就交给 update.sh。不覆盖别人的目录。
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, lstatSync, readFileSync, mkdirSync, accessSync, constants } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

const REPO = process.env.FACTORY_REPO || "https://github.com/DwDestiny/agent-factory.git";
const beta = process.argv.includes("--beta");
const codex = process.argv.includes("--codex");
const root = codex ? join(homedir(), ".agents") : process.env.CLAUDE_CONFIG_DIR || join(homedir(), ".claude");
const dest = join(root, "skills", "factory");
const die = (m) => { console.error(m); process.exit(1); };
const env = { ...process.env, GIT_TERMINAL_PROMPT: "0" };
// 首次安装后的轻量 GitHub 权限引导：最多等 3 秒，缺 gh 或未登录都不影响安装退出码
function ghOnboardingHint() {
  const opt = { stdio: "ignore", timeout: 3000 };
  const ver = spawnSync("gh", ["--version"], opt);
  if (ver.error) {
    if (ver.error.code !== "ENOENT") return;
    console.log("\n提示：未检测到 GitHub CLI（gh）。如需 GitHub 私有中转仓、CI 或 PR，请先安装 gh（macOS：brew install gh；其他：https://cli.github.com/），再运行 gh auth login -s repo 授权，然后在项目中运行 fac resources。\nHint: GitHub CLI (gh) was not found. If you need the GitHub private relay, CI or PRs, install gh (macOS: brew install gh; others: https://cli.github.com/), run gh auth login -s repo, then run fac resources in your project.");
    return;
  }
  if (ver.status !== 0) return;
  const auth = spawnSync("gh", ["auth", "status"], opt);
  if (auth.error) return;
  if (auth.status !== 0) {
    console.log("\n提示：检测到 gh，但尚未登录 GitHub。请运行 gh auth login -s repo 完成首次 GitHub 权限授权，然后在项目中运行 fac resources。\nHint: gh is installed but not signed in. Run gh auth login -s repo to authorize GitHub, then run fac resources in your project.");
  }
}

if (process.platform !== "linux" && process.platform !== "darwin") die("目前只支持 Linux 和 macOS。 Linux and macOS only for now.");
for (const c of ["git", "bash", "python3"]) if (spawnSync(c, ["--version"], { stdio: "ignore" }).error) die("缺 " + c + "，先装上。 Please install " + c + " first.");

if (codex && lstatSync(dest, { throwIfNoEntry: false })?.isSymbolicLink())
  die(dest + " 是软链接，没动它。请在原目录管理版本。 Manage the linked checkout separately.");
if (existsSync(dest)) {
  if (codex) {
    let owned = false;
    try {
      owned = JSON.parse(readFileSync(join(dest, "package.json"), "utf8")).name === "agent-factory"
        && existsSync(join(dest, ".git"));
    } catch { /* 不能确认来源时保留原目录 */ }
    if (!owned) die(dest + " 已有其他安装，请用原方式更新。 Use the original installer to update.");
  }
  const up = [join(dest, "scripts", "update.sh"), join(dest, "update.sh")].find((p) => existsSync(p));
  if (!up) die(dest + " 已经有东西了，没有动它。先挪开再装。 Already exists and was left untouched; move it away first.");
  console.log("已经装过，检查更新…… Already installed, checking for updates…");
  process.exit(spawnSync("bash", [up, "update", ...(beta ? ["beta"] : [])], { stdio: "inherit" }).status ?? 1);
}

let refs = "";
try { refs = execFileSync("git", ["ls-remote", "--tags", "--refs", REPO], { encoding: "utf8", env, timeout: 30000 }); }
catch { die("连不上 " + REPO + "。 Cannot reach the repository."); }
// 0.6.0-beta.2 小于 0.6.0
const key = (t) => { const m = t.match(/^v(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?$/); return m && [+m[1], +m[2], +m[3], m[4] === undefined ? Infinity : +m[4]]; };
const cmp = (a, b) => { const x = key(a), y = key(b); for (let i = 0; i < 4; i++) if (x[i] !== y[i]) return x[i] - y[i]; return 0; };
const tag = refs.split("\n").map((l) => l.split("refs/tags/")[1]).filter((t) => t && key(t) && (beta || key(t)[3] === Infinity)).sort(cmp).pop();
if (!tag) die("没找到可装的版本。 No release found.");

try { mkdirSync(dirname(dest), { recursive: true }); accessSync(dirname(dest), constants.W_OK | constants.X_OK); }
catch (e) { die("建不了目录 " + dirname(dest) + "（" + e.code + "），看看有没有写权限。 Cannot create the folder; check write permission."); }
const r = spawnSync("git", ["-c", "advice.detachedHead=false", "clone", "--quiet", "--depth", "1", "--branch", tag, REPO, dest], { stdio: "inherit", env });
if (r.status !== 0) die("安装失败。 Install failed.");
if (beta) spawnSync("bash", [join(dest, "scripts", "update.sh"), "channel", "beta"], { stdio: "inherit" });
if (codex) {
  console.log("装好了 Installed: " + tag + "\n" + dest + "\n\n在项目里打开 Codex，说：开工厂。我想做一个……\nIn Codex CLI: $factory I want to build…");
} else {
  spawnSync("bash", [join(dest, "fac"), "commands"], { stdio: "ignore" });
  console.log("装好了 Installed: " + tag + "\n" + dest + "\n\n在你的项目里打开 Claude Code，说：开工厂。我想做一个……\nOpen Claude Code in your project and type: /factory I want to build…");
}
ghOnboardingHint();
