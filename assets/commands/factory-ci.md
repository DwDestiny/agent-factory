---
description: 工厂 CI 资源清单：盘点仓库可用 CI 资源，生成项目内专属 CI Skill 与推送前预检
argument-hint: "[audit|init|precheck|check] [--root <目录>] [--json]"
disable-model-invocation: true
---
<!-- agent-factory -->
先读 `<skill>/SKILL.md`。`ci_kit.py` 由已安装的工厂 skill 提供（不在业务项目仓里）；在项目根先定位它（优先用已安装工厂命令 `fac` 的真实路径，等价于 `readlink -f "$(command -v fac)" 2>/dev/null || command -v fac`；找不到 `fac` 时回退标准安装目录 `$HOME/.claude/skills/factory/scripts/ci_kit.py`、`$HOME/.agents/skills/factory/scripts/ci_kit.py`、`$HOME/.agent/skills/factory/scripts/ci_kit.py`；在 agent-factory 仓内回退 `scripts/ci_kit.py`）：

```sh
fac_bin="$(command -v fac 2>/dev/null || true)"; n=0
while [ -n "$fac_bin" ] && [ -L "$fac_bin" ] && [ "$n" -lt 40 ]; do
  fac_dir="$(cd "$(dirname "$fac_bin")" && pwd -P)" || break
  fac_link="$(readlink "$fac_bin")" || break
  case "$fac_link" in /*) fac_bin="$fac_link";; *) fac_bin="$fac_dir/$fac_link";; esac
  n=$((n+1))
done
CI_KIT=""
if [ -n "$fac_bin" ]; then
  fac_dir="$(cd "$(dirname "$fac_bin")" && pwd -P)"
  if [ -f "$fac_dir/ci_kit.py" ]; then CI_KIT="$fac_dir/ci_kit.py"
  elif [ -f "$fac_dir/scripts/ci_kit.py" ]; then CI_KIT="$fac_dir/scripts/ci_kit.py"; fi
fi
if [ -z "$CI_KIT" ] && [ -n "${HOME:-}" ]; then
  for factory_dir in "$HOME/.claude/skills/factory" "$HOME/.agents/skills/factory" "$HOME/.agent/skills/factory"; do
    if [ -f "$factory_dir/scripts/ci_kit.py" ]; then CI_KIT="$factory_dir/scripts/ci_kit.py"; break; fi
  done
fi
[ -n "$CI_KIT" ] || CI_KIT="scripts/ci_kit.py"
```

再按需要操作本仓库的 CI 资源：

- 盘点在用的 CI 耗时、矩阵分片失衡比与重跑浪费：`python3 "$CI_KIT" audit --root . --days 7`
- 生成或刷新资源清单与项目内 CI Skill：`python3 "$CI_KIT" init --root .`
- 推送前跑本地预检清单：`python3 "$CI_KIT" precheck --root .`
- 推送前核对并发分片上限：`python3 "$CI_KIT" check --root .`

已安装 `fac` 时可直接用 `fac ci precheck/check/audit --root .`；没有 `fac` 时用上面定位出的 `python3 "$CI_KIT" ... --root .`。生成的预算写在 `.factory/ci-budget.json`，项目内 skill 写在 `.agents/skills/ci-<项目>/SKILL.md`，并在项目内建 `.claude/skills` 与 `.agent/skills` 的相对软链接；渲染模板是 `assets/examples/ci-skill-template.md`，回归测试是 `scripts/ci_kit_test.py`（`python3 -m unittest -v scripts/ci_kit_test.py`）。不要把生成的 skill 写到全局目录。

用户说：$ARGUMENTS
