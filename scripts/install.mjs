#!/usr/bin/env node
// Input: --codex、--antigravity、--beta、--demo、--help（可选）。Output: 装到对应主管的 skills/factory；--demo 本地试玩；--help 用法。Pos: npx 入口；已装过就交给 update.sh。不覆盖别人的目录。
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, lstatSync, readFileSync, mkdirSync, accessSync, constants, readSync, writeFileSync, renameSync, unlinkSync } from "node:fs";
import { homedir } from "node:os";
import { delimiter, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const REPO = process.env.FACTORY_REPO || "https://github.com/DwDestiny/agent-factory.git";
const args = process.argv.slice(2);
const die = (m) => { console.error(m); process.exit(1); };
const CODEGRAPH_INSTALL = "curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh";
const CODEGRAPH_NPM = "npm i -g @colbymchenry/codegraph";
function readLineFromStdin() {
  const bytes = [];
  const buf = Buffer.alloc(1);
  for (;;) {
    let n = 0;
    try { n = readSync(0, buf, 0, 1, null); }
    catch (e) { if (e && (e.code === "EAGAIN" || e.code === "EINTR")) continue; return ""; }
    if (!n) break;
    if (buf[0] === 10 || buf[0] === 13) break;
    bytes.push(buf[0]);
  }
  return Buffer.from(bytes).toString("utf8").trim();
}
function facHomeDir() {
  const env = process.env.FAC_HOME;
  if (env) return env;
  const xdg = process.env.XDG_CONFIG_HOME;
  if (xdg) return join(xdg, "factory");
  return join(homedir(), ".config", "factory");
}
function codegraphFallbackBins() {
  return [join(homedir(), ".local", "bin", "codegraph"), join(homedir(), ".codegraph", "bin", "codegraph")];
}
function codegraphInstalled() {
  const ver = spawnSync("codegraph", ["--version"], { stdio: "ignore", timeout: 3000 });
  if (!ver.error) return true;
  if (ver.error && ver.error.code !== "ENOENT") return true;
  for (const p of codegraphFallbackBins()) {
    try { accessSync(p, constants.X_OK); return true; } catch (e) { }
  }
  return false;
}
function findOnPath(name) {
  const dirs = (process.env.PATH || "").split(delimiter);
  for (const d of dirs) {
    if (!d) continue;
    const p = resolve(d, name);
    try { accessSync(p, constants.X_OK); return p; } catch (e) { }
  }
  return "";
}
function resolveCodegraphBin() {
  const onPath = findOnPath("codegraph");
  if (onPath) {
    const v = spawnSync(onPath, ["--version"], { encoding: "utf8", timeout: 3000 });
    if (!v.error) {
      const ver = (v.stdout || "").trim().split("\n")[0] || "unknown";
      return { bin: onPath, version: ver };
    }
  }
  for (const p of codegraphFallbackBins()) {
    try {
      accessSync(p, constants.X_OK);
      const r = spawnSync(p, ["--version"], { encoding: "utf8", timeout: 3000 });
      const ver = (!r.error && (r.stdout || "").trim().split("\n")[0]) || "unknown";
      return { bin: resolve(p), version: ver };
    } catch (e) { }
  }
  return { bin: "codegraph", version: "unknown" };
}
function codegraphOnboardingHint() {
  try {
    const declinedFile = join(facHomeDir(), "codegraph-declined");
    if (existsSync(declinedFile)) return;   // 本机已记全局免打扰：静默
    if (codegraphInstalled()) return;   // 已安装：静默
    const zh = "可选增强：CodeGraph 是 100% 本地免费开源（MIT）代码知识图谱，可给工人注入调用链简报、拆活符号耦合预警与增量测试扩面。";
    const en = "Optional enhancement: CodeGraph is a 100% local, free, open-source (MIT) code knowledge graph for call-chain briefs, symbol coupling warnings, and incremental test scoping.";
    const cmds = "安装 / Install: " + CODEGRAPH_INSTALL + " 或 / or " + CODEGRAPH_NPM;
    const off = "暂不启用 / Disable: FAC_CODEGRAPH=off";
    const interactive = process.stdin.isTTY && process.stdout.isTTY && process.env.FAC_NONINTERACTIVE !== "1" && process.env.FAC_INSTALL_CODEGRAPH !== "0";
    if (!interactive) {
      console.log("\n" + zh + "\n" + en + "\n" + cmds + "\n" + off + "\n本机全局配置 / Global setup: codegraph install -y（或装后运行 / or after install run: fac start --setup-codegraph）");
      return;
    }
    console.log("\n" + zh + "\n" + en);
    console.log(cmds + "\n" + off);
    process.stdout.write("是否现在完成本机全局 CodeGraph 配置（安装本地 CLI + 运行 codegraph install -y 接入全局 MCP + 原子写 " + join(facHomeDir(), "codegraph-configured") + "）？Complete global CodeGraph setup now? [y/N] ");
    const answer = readLineFromStdin().toLowerCase();
    if (answer === "y" || answer === "yes") {
      const curl = spawnSync("curl", ["--version"], { stdio: "ignore", timeout: 3000 });
      if (curl.error && curl.error.code === "ENOENT") {
        console.log("没找到 curl，请改用：" + CODEGRAPH_NPM);
        return;
      }
      const r = spawnSync("sh", ["-c", CODEGRAPH_INSTALL], { stdio: "inherit" });
      if (r.status !== 0) console.log("安装脚本退出 " + (r.status === null ? "异常" : r.status) + "；可改用：" + CODEGRAPH_NPM);
      else {
        const cg = resolveCodegraphBin();
        const r2 = spawnSync(cg.bin, ["install", "-y"], { stdio: "inherit" });
        if (r2.error || r2.status !== 0) {
          const why = r2.error ? r2.error.message : ("退出 " + (r2.status === null ? "异常" : r2.status));
          console.log("codegraph install -y 失败（" + why + "）；未写入 " + join(facHomeDir(), "codegraph-configured"));
          return;
        }
        try {
          mkdirSync(facHomeDir(), { recursive: true });
          const configured = join(facHomeDir(), "codegraph-configured");
          const tmp = configured + ".tmp." + process.pid + "." + Date.now();
          writeFileSync(tmp, "configured_at: " + new Date().toISOString() + "\nscope: global\ncli_version: " + cg.version + "\nmcp_installed: true\nbin: " + resolve(cg.bin) + "\n");
          renameSync(tmp, configured);
          try { unlinkSync(join(facHomeDir(), "codegraph-declined")); } catch (e) { }
          console.log("已写本机全局 CodeGraph 配置：" + configured + "（MCP ok）");
        } catch (e) { }
      }
    } else {
      console.log("未安装。以后要装可运行：\n  " + CODEGRAPH_INSTALL + "\n  " + CODEGRAPH_NPM);
    }
  } catch { }
}
function ghOnboardingHint() {
  try {
    const loginHint = "提示：缺 GitHub CLI（gh）或尚未登录；首次 GitHub 中转需要私有仓权限，请运行 gh auth login -s repo。Hint: GitHub CLI (gh) is missing or not signed in; run gh auth login -s repo so the first GitHub relay can create a private repo.";
    const ver = spawnSync("gh", ["--version"], { stdio: "ignore", timeout: 3000 });
    if (ver.error) {
      if (ver.error.code === "ENOENT") console.log("\n" + loginHint);
      return;
    }
    if (ver.status !== 0) return;
    const auth = spawnSync("gh", ["auth", "status"], { stdio: "ignore", timeout: 3000 });
    if (!auth.error && auth.status !== 0) console.log("\n" + loginHint);
  } catch { }
}
const HELP = `agent-factory 安装器 / installer

用法 / Usage:
  npx @destinydw/agent-factory                安装到 Claude Code (~/.claude/skills/factory) / install for Claude Code
  npx @destinydw/agent-factory --codex        安装到 Codex (~/.agents/skills/factory) / install for Codex
  npx @destinydw/agent-factory --antigravity  安装到 Antigravity (~/.agents/skills/factory) / install for Antigravity
  npx @destinydw/agent-factory --beta         使用测试版通道 / use beta channel
  npx @destinydw/agent-factory --demo [--fast] [--no-open] [--keep] [--out <dir>] [--json]
                                              30 秒零密钥本地试玩（不联网、不碰安装目录）
                                              30s zero-key local demo (no network, no install)
  npx @destinydw/agent-factory --help, -h     显示本用法 / show this help

默认装入 Claude Code。Default installs into Claude Code.
`;

if (args.includes("--demo")) {
  const demoScript = join(dirname(fileURLToPath(import.meta.url)), "demo.py");
  if (!existsSync(demoScript)) die("缺 scripts/demo.py，安装包不完整。 Missing scripts/demo.py in this package.");
  const extraArgs = args.filter((a) => a !== "--demo");
  const r = spawnSync("python3", [demoScript, ...extraArgs], { stdio: "inherit" });
  if (r.error) die("缺 python3，先装上。 Please install python3 first.");
  process.exit(r.status === null ? 1 : r.status);
}
if (args.includes("--help") || args.includes("-h")) {
  console.log(HELP);
  process.exit(0);
}
const known = new Set(["--codex", "--antigravity", "--beta", "--help", "-h"]);
const unknown = args.find((a) => !known.has(a));
if (unknown) {
  console.error("不认识的参数 / Unknown argument: " + unknown + "\n\n" + HELP);
  process.exit(2);
}

const beta = args.includes("--beta");
const codex = args.includes("--codex");
const antigravity = args.includes("--antigravity");
const shared = codex || antigravity;
const root = shared ? join(homedir(), ".agents") : process.env.CLAUDE_CONFIG_DIR || join(homedir(), ".claude");
const dest = join(root, "skills", "factory");
const env = { ...process.env, GIT_TERMINAL_PROMPT: "0" };

if (process.platform !== "linux" && process.platform !== "darwin") die("目前只支持 Linux 和 macOS。 Linux and macOS only for now.");
for (const c of ["git", "bash", "python3"]) if (spawnSync(c, ["--version"], { stdio: "ignore" }).error) die("缺 " + c + "，先装上。 Please install " + c + " first.");

if (shared && lstatSync(dest, { throwIfNoEntry: false })?.isSymbolicLink())
  die(dest + " 是软链接，没动它。请在原目录管理版本。 Manage the linked checkout separately.");
if (existsSync(dest)) {
  if (shared) {
    let owned = false;
    try {
      const pkgName = JSON.parse(readFileSync(join(dest, "package.json"), "utf8")).name;
      owned = (pkgName === "@destinydw/agent-factory" || pkgName === "agent-factory")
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
if (shared) {
  if (codex) {
    console.log("装好了 Installed: " + tag + "\n" + dest + "\n\n在项目里打开 Codex，说：开工厂。我想做一个……\nIn Codex CLI: $factory I want to build…");
  }
  if (antigravity) {
    console.log("装好了 Installed: " + tag + "\n" + dest + "\n\n在 Antigravity 里说“开工厂”。我想做一个……\nIn Antigravity, say: 开工厂 I want to build…");
  }
} else {
  spawnSync("bash", [join(dest, "fac"), "commands"], { stdio: "ignore" });
  console.log("装好了 Installed: " + tag + "\n" + dest + "\n\n在你的项目里打开 Claude Code，说：开工厂。我想做一个……\nOpen Claude Code in your project and type: /factory I want to build…");
}
ghOnboardingHint();
codegraphOnboardingHint();
