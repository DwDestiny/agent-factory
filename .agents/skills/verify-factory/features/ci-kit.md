# ci-kit：项目内 CI 资源清单、项目专属 CI Skill 与推送前预检

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `python3 scripts/ci_kit.py audit --root . [--days N] [--json]`：用 `gh` 统计各 workflow 排队/准备/运行三段耗时、矩阵分片失衡比、失败/取消重跑浪费 | 本文件覆盖（假 `gh` 验结构化输出） |
| 本机命令行 × `python3 scripts/ci_kit.py init --root . [--force] [--self-hosted <名=并发>...] [--json]`：写 `.factory/ci-budget.json` 与项目内 `.agents/skills/ci-<项目>/SKILL.md`，建 `.claude`/`.agent` 相对软链接 | 本文件覆盖 |
| 本机命令行 × `python3 scripts/ci_kit.py check --root . [--json]`：展开 workflow 矩阵，核对单次 push 总 job 与 macOS job 是否超过 `account_limits` | 本文件覆盖 |
| 本机命令行 × `python3 scripts/ci_kit.py precheck --root . [--json]`：按顺序跑预算里的 `local_precheck`，任一失败立即停 | 本文件覆盖 |
| 快捷命令 × `assets/commands/factory-ci.md`（`/factory-ci`）：定位已安装的 `ci_kit.py` 并分派 audit/init/precheck/check | 本文件覆盖 |
| 项目内产物 × `.agents/skills/ci-<项目>/SKILL.md` 加 `.claude/skills/ci-<项目>`、`.agent/skills/ci-<项目>` 相对软链接（`--> ../../.agents/skills/ci-<项目>`），不写 `$HOME` | 本文件覆盖 |
| 真 GitHub 仓库上 `audit` 的 `gh` 认证与真实 CI 运行数据 | 假 `gh` 盖不住，需在有 `gh` 登录态的机器上复验 |

## 怎么到这里

用户要“给某个仓库生成它自己的 CI skill”，或推送前核对 CI 并发与本地预检时走这条线。命令入口是 `assets/commands/factory-ci.md`（先定位已安装工厂 skill 里的 `scripts/ci_kit.py`，找不到 `fac` 时回退 `$HOME/.claude/skills/factory/scripts/ci_kit.py`、`$HOME/.agents/skills/factory/scripts/ci_kit.py`、`$HOME/.agent/skills/factory/scripts/ci_kit.py`，本仓内回退 `scripts/ci_kit.py`）。`init` 渲染模板是 `assets/examples/ci-skill-template.md`；本仓试点产物是 `.factory/ci-budget.json` 与 `.agents/skills/ci-agent-factory/SKILL.md`；完整回归在 `scripts/ci_kit_test.py`。模板与生成条约定的段落在 `assets/examples/ci-skill-template.md`，改字段要同步改 `scripts/ci_kit.py` 的 `render_skill`。

`check` 与 `init` 解析 `.github/workflows/*.yml`/`*.yaml`：支持开头 `---` 与结尾 `...` 文档标记、跨多行 `[...]`/`{...}` flow 集合、矩阵 `include`/`exclude`；环境装有 PyYAML 时直接用 `yaml.safe_load`，没有时用标准库兜底解析器。遇到兜底解析器不支持的复杂语法（锚点 `&`、别名 `*`、合并键 `<<`、标签、闭合不全的 flow 集合、多文档等）会明确报 `解析失败` 并非零退出，不会静默少算 `on.push`、`matrix`、`include` 或 macOS job。

`init` 在写任何文件之前先预检 `.factory`、`.agents`、`.claude`、`.agent` 及各自的 `skills/` 子目录：已存在但不是目录（普通文件），或指向项目外部的软链接，都会立即报错并非零退出，不写预算、不写 skill、不建软链接；`--self-hosted gpu=4 --self-hosted highmem=2` 时 `runs-on: [self-hosted, gpu, highmem]` 的每个自定义标签都计入各自 runner 的 `jobs_in_workflows`。

## 怎么操作

先照 `../SKILL.md` 的“启动”建好夹具并 `source` 夹具的 `env`，再在临时项目里真跑一遍（假 `gh` 只给可见性，`audit` 用空运行列表）：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
CI_KIT="$FACTORY_ROOT/scripts/ci_kit.py"
(cd "$FACTORY_ROOT" && python3 -m unittest -v scripts/ci_kit_test.py) > "$VF_EV/ci-kit-unit.txt" 2>&1
T="$(mktemp -d)"; P="$T/proj"; mkdir -p "$P/.github/workflows" "$T/bin"
cat > "$T/bin/gh" <<'SH'
#!/bin/sh
case "$1 $2" in
  "repo view") echo '{"visibility":"PUBLIC","isPrivate":false}' ;;
  "run list") echo '[]' ;;
  "run view") echo '{}' ;;
  *) exit 3 ;;
esac
SH
chmod +x "$T/bin/gh"
cat > "$P/.github/workflows/ci.yml" <<'YML'
---
name: ci
on: [
  push,
  pull_request
]
jobs:
  test:
    strategy:
      matrix: {
        include: [
          {os: ubuntu-latest, part: 1/2},
          {os: macos-latest, part: 2/2}
        ]
      }
    runs-on: ${{ matrix.os }}
    steps:
      - run: echo hi
  gpu:
    runs-on: [self-hosted, gpu, highmem]
    steps:
      - run: echo gpu
...
YML
git -C "$P" init -q
git -C "$P" remote add origin https://github.com/example/proj.git
PATH="$T/bin:$PATH" python3 "$CI_KIT" init --root "$P" --self-hosted gpu=4 --self-hosted highmem=2 --json > "$VF_EV/ci-kit-init.json" 2>&1
PATH="$T/bin:$PATH" python3 "$CI_KIT" check --root "$P" --json > "$VF_EV/ci-kit-check.json" 2>&1
PATH="$T/bin:$PATH" python3 "$CI_KIT" precheck --root "$P" --json > "$VF_EV/ci-kit-precheck.json" 2>&1
PATH="$T/bin:$PATH" python3 "$CI_KIT" audit --root "$P" --days 7 --json > "$VF_EV/ci-kit-audit.json" 2>&1
python3 - "$P" "$VF_EV" <<'PY'
import json, os, sys
p, ev = sys.argv[1], sys.argv[2]
b = json.load(open(os.path.join(p, ".factory", "ci-budget.json"), encoding="utf-8"))
runners = {r["label"]: r for r in b["runners"]}
assert runners["gpu"]["jobs_in_workflows"] == 1 and runners["gpu"]["max_concurrency"] == 4, runners
assert runners["highmem"]["jobs_in_workflows"] == 1 and runners["highmem"]["max_concurrency"] == 2, runners
assert b["workflow_totals"] == {"push_jobs": 3, "push_macos_jobs": 1}, b["workflow_totals"]
skill = os.path.join(p, ".agents", "skills", "ci-proj", "SKILL.md")
assert os.path.isfile(skill)
assert open(skill, encoding="utf-8").read().count("{{") == 0
for base in (".claude/skills", ".agent/skills"):
    link = os.path.join(p, base, "ci-proj")
    assert os.path.islink(link) and os.readlink(link) == "../../.agents/skills/ci-proj", link
chk = json.load(open(os.path.join(ev, "ci-kit-check.json"), encoding="utf-8"))
assert chk["ok"] is True and chk["totals"] == {"jobs": 3, "macos_jobs": 1}, chk
pre = json.load(open(os.path.join(ev, "ci-kit-precheck.json"), encoding="utf-8"))
assert pre["ok"] is True, pre
aud = json.load(open(os.path.join(ev, "ci-kit-audit.json"), encoding="utf-8"))
assert aud["ok"] is True and aud["workflows"] == {}, aud
PY
# 预检父路径：.claude 是普通文件时 init 必须非零、无 traceback、不写预算或 skill
Q="$T/bad"; mkdir -p "$Q"; printf 'x\n' > "$Q/.claude"
PATH="$T/bin:$PATH" python3 "$CI_KIT" init --root "$Q" --json > "$VF_EV/ci-kit-bad.json" 2>"$VF_EV/ci-kit-bad.err"; rc=$?
[ "$rc" != 0 ] && ! grep -q Traceback "$VF_EV/ci-kit-bad.err" && [ ! -e "$Q/.factory/ci-budget.json" ] && [ -z "$(ls -d "$Q"/.agents/skills/ci-* 2>/dev/null)" ]
rm -rf "$T"
```

`check` 对超限退 1 并给出压缩建议（总 job 与 macOS 分片分别核对）；缺 `.factory/ci-budget.json` 时 `check`/`precheck` 退 2 并提示先跑 `init`；`init` 再次运行保留并去重手工加进 `local_precheck` 的命令，`--self-hosted` 只在 `init` 时生效，非 0 退出要带上 `.claude`/目录冲突或 YAML 解析报错原因。

## 容易看错的地方

- workflow 文件开头有 `---`、结尾有 `...` 是合法 YAML，必须跳过文档标记；只认缩进、不折叠多行 flow 集合的解析会把 `on.push`、`matrix`、`include` 或 macOS job 少算成 0，所以本工具遇到不支持的语法会明确报错退非零，不会假装合规。
- `runs-on: [self-hosted, gpu, highmem]` 命中多个自定义标签时，`gpu` 和 `highmem` 两个 runner 的 `jobs_in_workflows` 都要各计一次；只取第一个自定义标签会让后面的标签永远是 0。
- `init` 只把产物写进项目内：`.factory/ci-budget.json`、`.agents/skills/ci-<项目>/SKILL.md`、`.claude/skills/ci-<项目>` 与 `.agent/skills/ci-<项目>` 的相对软链接；不写 `$HOME`，也不要把生成的 skill 复制到全局目录。
- `.claude`、`.agents`、`.claude/skills`、`.agent/skills` 等父路径若已是普通文件或外指软链接，`init` 在写任何文件前就报错退非零；不要绕开预检手工补半个 `.factory/ci-budget.json`，先删掉冲突文件或改回项目内目录。
- `check` 只统计 `on` 含 `push` 的 workflow；`audit` 只认 GitHub 远端且有 `gh`，假 `gh` 只能验解析与输出结构，真耗时与重跑结论要在有登录态的真仓库上看。
- 快捷命令 `assets/commands/factory-ci.md` 只负责定位 `ci_kit.py` 并分派四个子命令，不负责安装工厂；`ci_kit.py` 由已安装的工厂 skill 提供，在项目根不要假设它在本仓 `scripts/`。
