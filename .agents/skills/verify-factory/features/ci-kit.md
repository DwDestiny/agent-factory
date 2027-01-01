# ci-kit：项目内 CI 资源清单、项目专属 CI Skill 与推送前预检

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `python3 scripts/ci_kit.py audit --root . [--days N] [--json]`：用 `gh` 统计各 workflow 排队/准备/运行三段耗时、矩阵分片失衡比、失败/取消重跑浪费 | 本文件覆盖（假 `gh` 验结构化输出） |
| 本机命令行 × `python3 scripts/ci_kit.py init --root . [--force] [--self-hosted <名=并发>...] [--json]`：写 `.factory/ci-budget.json` 与项目内 `.agents/skills/ci-<项目>/SKILL.md`，建 `.claude`/`.agent` 相对软链接 | 本文件覆盖 |
| 本机命令行 × `python3 scripts/ci_kit.py check --root . [--json]`：展开 workflow 矩阵，静态求值 `runs-on`/`matrix` 表达式，核对单次 push 总 job 与 macOS job 是否超过 `account_limits`；当 `scripts/pump.py` 顶层定义 `CI_WAIT_S` 时，无条件校验 `CI_WAIT_S >= 3600`，并在有相关 workflow job 时校验 `CI_WAIT_S > max(相关 workflow timeout-minutes)*60 + 600`（`FAC_CI_WORKFLOW` 按文件名或 `name` 匹配全部 workflow，含仅 `workflow_dispatch` 的 workflow，找不到对应 workflow 按 fail-closed 拦下；未写 timeout-minutes 按 GitHub 默认 360 分钟，空串/全空白或表达式求不出按 fail-closed 拦下；非 UTF-8/读不到/语法错误的 `scripts/pump.py` 也按 fail-closed 拦下） | 本文件覆盖 |
| 本机命令行 × `python3 scripts/ci_kit.py precheck --root . [--json]`：按顺序跑预算里的 `local_precheck`，任一失败立即停 | 本文件覆盖 |
| 表达式求值 × `runs-on` 静态表达式、大小写无关 `==`/`!=`、`format`、静态 `fromJSON` 矩阵展开与动态项 fail-closed | 本文件覆盖 |
| 入口现状 × `fac ci audit \| init \| precheck \| check` 薄接线到 `scripts/ci_kit.py`（也可直接 `python3 scripts/ci_kit.py ...`）；`fac ci <工作树>` 仍是推送工作树分支并等 CI 的旧入口 | 本文件覆盖 |
| 工作树安全守卫 × `fac ci <工作树>` 只放行 `git worktree list --porcelain` 已登记的关联工作树，并双向核 `.git` → 主仓 `.git/worktrees/<名>`、`gitdir` 回指本工作树；拒绝普通目录、主检出、`_tmp/..` 穿越、仓外伪造 `.git`、已登记树串改 `.git`，核验失败零推送 | 本文件覆盖 |
| Python 测试探测 × 标准库 `ast` 递归扫描 `tests/`：按语义识别 `unittest.TestCase`/别名继承、pytest 函数/类/标记、嵌套非包目录与解析失败；不再用正则猜测试风格 | 本文件覆盖 |
| 预检防假绿 × `unittest` 输出 `Ran 0 tests` 时无论退出码 0（旧 Python）还是 5（Python 3.12+）都按失败拦下；空 `local_precheck` 明确打“未配置本地预检项（0 条），未执行验证” | 本文件覆盖 |
| 快捷命令 × `assets/commands/factory-ci.md`（`/factory-ci`）：定位已安装的 `ci_kit.py` 并分派 audit/init/precheck/check | 本文件覆盖 |
| 项目内产物 × `.agents/skills/ci-<项目>/SKILL.md` 加 `.claude/skills/ci-<项目>`、`.agent/skills/ci-<项目>` 相对软链接（`--> ../../.agents/skills/ci-<项目>`），不写 `$HOME` | 本文件覆盖 |
| 真 GitHub 仓库上 `audit` 的 `gh` 认证与真实 CI 运行数据 | 假 `gh` 盖不住，需在有 `gh` 登录态的机器上复验 |

## 怎么到这里

用户要“给某个仓库生成它自己的 CI skill”，或推送前核对 CI 并发与本地预检时走这条线。命令入口是 `fac ci audit|init|precheck|check`（薄接线到 `scripts/ci_kit.py`，也可直接 `python3 scripts/ci_kit.py ...`）与快捷命令 `assets/commands/factory-ci.md`（先定位已安装工厂 skill 里的 `scripts/ci_kit.py`，找不到 `fac` 时回退 `$HOME/.claude/skills/factory/scripts/ci_kit.py`、`$HOME/.agents/skills/factory/scripts/ci_kit.py`、`$HOME/.agent/skills/factory/scripts/ci_kit.py`，本仓内回退 `scripts/ci_kit.py`）。`init` 渲染模板是 `assets/examples/ci-skill-template.md`；本仓试点产物是 `.factory/ci-budget.json` 与 `.agents/skills/ci-agent-factory/SKILL.md`；完整回归在 `scripts/ci_kit_test.py`，`fac ci` 接线与工作树安全守卫回归在 `scripts/selfcheck/dloop.sh`。模板与生成条约定的段落在 `assets/examples/ci-skill-template.md`，改字段要同步改 `scripts/ci_kit.py` 的 `render_skill`。

`check` 与 `init` 解析 `.github/workflows/*.yml`/`*.yaml`：支持开头 `---` 与结尾 `...` 文档标记、跨多行 `[...]`/`{...}` flow 集合、矩阵 `include`/`exclude`；环境装有 PyYAML 时直接用 `yaml.safe_load`，没有时用标准库兜底解析器。兜底解析器不支持的复杂语法（锚点 `&`、别名 `*`、合并键 `<<`、标签、闭合不全的 flow 集合、多文档等）会明确报 `解析失败` 并非零退出，不会静默少算 `on.push`、`matrix`、`include` 或 macOS job。

`runs-on` 与 `matrix` 里的 `${{ ... }}` 会做静态求值：点号/下标取 `matrix` 值、`||`/`&&`/`!`、按 GitHub Actions 语义忽略字符串大小写的 `==`/`!=`、三元式、`format(...)`、列表展平，以及 `fromJSON('...')` 解析静态 JSON（可用于展开矩阵轴/`include`）；求值不了的动态项（未知上下文/函数、非法 `fromJSON`、动态矩阵或非列表项等）按 fail-closed 记入 `violations`，`check` 对 push workflow 退 1 并写明作业与表达式，`init` 在预算 `notes` 里逐条提醒，不把算不出的 job 静默算 0。
仅当 `scripts/pump.py` 存在且顶层定义 `CI_WAIT_S`（兼容 `CI_WAIT_S: int = 2400` 类型注解；注释、字符串里的假赋值和 `FAC_CI_WAIT_S` 前缀变量不算定义）时，`check` 才会触发 `CI_WAIT_S` 联动硬查：取相关 workflow 的 job 中最大 `timeout-minutes`（配置了 `.factory/config` 或环境的 `FAC_CI_WORKFLOW` 时，按文件名或 `name` 在全部已解析 workflow 中匹配目标 workflow，含仅 `workflow_dispatch` 手动触发的工作流，并与 `on.push.branches` 放行 `FAC_CI_PREFIX` 临时分支的 push workflow 一起纳入；未配置时算所有 push workflow；指定了 `FAC_CI_WORKFLOW` 却在 `.github/workflows/` 找不到对应 workflow 时按 fail-closed 记 `violations` 退 1）。无论相关 workflow/job 是否为空、是否存在 `on.push` workflow，都无条件校验 `CI_WAIT_S >= 3600`；相关 job 存在时同时要求 `CI_WAIT_S > max(timeout-minutes)*60 + 600`（与 `scripts/selfcheck/pump_b.sh` 同一口径）。未写 `timeout-minutes` 按 GitHub 默认 360 分钟参与比较；显式写成空串或全空白字符串、以及写成 `${{ ... }}` 但静态求不出时，都按 fail-closed 记 `violations` 并退 1。不满足就追加 `violations`/`suggestions` 并退 1；顶层 `CI_WAIT_S` 赋值不是可静态求值的正整数，或读取/AST 解析 `scripts/pump.py` 遇到 `OSError`、`UnicodeDecodeError`、`SyntaxError`、`ValueError` 时也按 fail-closed 记 `violations` 退 1 且 `--json` 仍输出合法 JSON。`--json` 结果仅当 `scripts/pump.py` 存在且定义 `CI_WAIT_S` 时补充 `ci_wait_check` 字典（`ok`、`ci_wait_s`、`max_timeout_minutes`、`min_required_s`、`workflow`、`job`），无 `scripts/pump.py` 或 pump.py 未定义 `CI_WAIT_S` 时置 `None` 且完全跳过。

`init` 在写任何文件之前先预检 `.factory`、`.agents`、`.claude`、`.agent` 及各自的 `skills/` 子目录：已存在但不是目录（普通文件），或指向项目外部的软链接，都会立即报错并非零退出，不写预算、不写 skill、不建软链接；`--self-hosted gpu=4 --self-hosted highmem=2` 时 `runs-on: [self-hosted, gpu, highmem]` 的每个自定义标签都计入各自 runner 的 `jobs_in_workflows`。

`fac ci <工作树>` 与四子命令是两条入口：后者只转发 `ci_kit`；前者会先取真实路径，要求目标不是主检出、目录里 `.git` 是普通文件、路径出现在 `git worktree list --porcelain`，再用 git 自己算出的 common dir 双向核对 `.git/worktrees/<名>` 与 `gitdir` 回指。普通目录、`.`/`_tmp`、`_tmp/..` 或 `_tmp/sub/../..` 穿回主检出、仓外伪造 `.git`、已登记工作树改指主仓 `.git` 或别的 worktree 元数据，都在任何 push 前退 2 报用法。

`init` 的 Python 测试探测用标准库 `ast.parse` 递归扫 `tests/`，不靠正则：`unittest.TestCase`/`IsolatedAsyncioTestCase` 的直接、别名与同模块继承链认作 unittest；pytest 标记、`conftest.py`、顶层 pytest 导入或测试函数、非 TestCase 的 `Test*` 类、`*_test.py`、嵌套非包目录与解析失败都按 pytest/不确定处理。`precheck` 看到 unittest `Ran 0 tests` 时退出码 0 或 5 都失败；`local_precheck` 为 0 条时只明确提示未执行验证，不写“全过”。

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

`check` 对超限退 1 并给出压缩建议（总 job 与 macOS 分片分别核对）；缺 `.factory/ci-budget.json` 时 `check`/`precheck` 退 2 并提示先跑 `fac ci init --root .`；`init` 再次运行保留并去重手工加进 `local_precheck` 的命令，`--self-hosted` 只在 `init` 时生效，非 0 退出要带上 `.claude`/目录冲突或 YAML 解析报错原因。空 `local_precheck` 退出 0 但文本与 JSON 都写明 `skipped`/`未执行验证`，不能当已验证证据引用。

`fac ci audit|init|precheck|check` 是当前入口（参数同上，缺省补 `--root .`）；`fac ci <工作树>` 仍推送已登记工作树分支并等 CI，安全守卫不过就零推送。`assets/commands/factory-ci.md` 是快捷命令 `/factory-ci`；本仓内找不到已安装的 `ci_kit.py` 时回退 `scripts/ci_kit.py`，项目根不要假设它在 `scripts/`。

## 容易看错的地方

- workflow 文件开头有 `---`、结尾有 `...` 是合法 YAML，必须跳过文档标记；只认缩进、不折叠多行 flow 集合的解析会把 `on.push`、`matrix`、`include` 或 macOS job 少算成 0，所以本工具遇到不支持的语法会明确报错退非零，不会假装合规。
- `runs-on: [self-hosted, gpu, highmem]` 命中多个自定义标签时，`gpu` 和 `highmem` 两个 runner 的 `jobs_in_workflows` 都要各计一次；只取第一个自定义标签会让后面的标签永远是 0。
- `init` 只把产物写进项目内：`.factory/ci-budget.json`、`.agents/skills/ci-<项目>/SKILL.md`、`.claude/skills/ci-<项目>` 与 `.agent/skills/ci-<项目>` 的相对软链接；不写 `$HOME`，也不要把生成的 skill 复制到全局目录。
- `.claude`、`.agents`、`.claude/skills`、`.agent/skills` 等父路径若已是普通文件或外指软链接，`init` 在写任何文件前就报错退非零；不要绕开预检手工补半个 `.factory/ci-budget.json`，先删掉冲突文件或改回项目内目录。
- `check` 只统计 `on` 含 `push` 的 workflow；`audit` 只认 GitHub 远端且有 `gh`，假 `gh` 只能验解析与输出结构，真耗时与重跑结论要在有登录态的真仓库上看。
- 快捷命令 `assets/commands/factory-ci.md` 只负责定位 `ci_kit.py` 并分派四个子命令，不负责安装工厂；`ci_kit.py` 由已安装的工厂 skill 提供，在项目根不要假设它在本仓 `scripts/`。
- `runs-on` 与矩阵里的 `${{ ... }}` 不是原样当字符串：`matrix.os`/`matrix['os']`、`||`/`&&`/`!`、`==`/`!=`（字符串比较大小写无关）、三元式、`format`、列表展平与静态 `fromJSON` 都能静态求值；解析不了或动态项按 fail-closed 拦下，不要为了让 `check` 变绿改回写死字符串。
- YAML 锚点 `&`、别名 `*`、合并键 `<<`、标签与多文档在兜底解析器下明确报 `解析失败` 退非零；环境装了 PyYAML 时走 `yaml.safe_load`（支持锚点），不要把两种环境的解析结果当成一定一样。
- `CI_WAIT_S` 联动校验只认 `scripts/pump.py` 顶层赋值（忽略注释、字符串和 `FAC_CI_WAIT_S` 前缀变量），和 `scripts/selfcheck/pump_b.sh` 一样要求 `CI_WAIT_S >= 3600` 且严格大于 `max(timeout-minutes)*60 + 600`；即使没有 `on.push` workflow 或相关 job 为空也照样校验 `CI_WAIT_S >= 3600`。`FAC_CI_WORKFLOW` 在全部已解析 workflow 里按文件名或 `name` 匹配（包含仅 `workflow_dispatch` 的手动工作流），找不到就 fail-closed 退 1。workflow 没写 `timeout-minutes` 按 GitHub 默认 360 分钟算，显式空串/全空白或表达式求不出就 fail-closed 拦下，非 UTF-8/语法错误/读不到的 `scripts/pump.py` 同样 fail-closed；不要为了让 `check` 变绿把表达式写回被忽略。
- `fac ci audit|init|precheck|check` 与 `fac ci <工作树>` 是两条路：前者转 `ci_kit`，后者推分支等 CI。别把普通目录、主检出或 `_tmp/..` 当工作树；守卫必须双向核登记路径与 gitdir，少一边都可能把伪造 `.git` 放进来强推主线。
- Python 测试风格不能用正则猜：`unittest` 别名/继承链、pytest 纯类与嵌套目录要靠 `ast` 递归判定；`Ran 0 tests` 在退出码 0 或 5 下都不是全过，空 `local_precheck` 的“未执行验证”也不能写成“全过”。
