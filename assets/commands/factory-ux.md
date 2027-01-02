---
description: 体验标准：init-trace、validate-trace、digest、check、schema 等 UX 标准工具入口
argument-hint: "[init-trace|validate-trace|digest|check|schema] [--root <目录>] [--json]"
disable-model-invocation: true
---
<!-- agent-factory -->
先读 `<skill>/SKILL.md`。真源在 `<skill>/assets/ux-standard/README.md`、`<skill>/assets/ux-standard/goal-trace.md`、`<skill>/assets/ux-standard/adversarial.md`、`<skill>/assets/ux-standard/review-schema.md`，按需读取。本命令也可用快捷命令 `fac ui ux <子命令>` 调用（等价于 `python3 scripts/ui/ux.py <子命令>` / `python3 "$UX_PY" <子命令>`，两者转发同一实现）。

若当前尚未安装含 `scripts/ui/ux.py` 的工厂版本，请先升级 `agent-factory` 至 `0.18+`；在项目根先定位它（优先用已安装工厂命令 `fac` 的真实路径，等价于 `readlink -f "$(command -v fac)" 2>/dev/null || command -v fac`；找不到 `fac` 时回退标准安装目录 `$HOME/.claude/skills/factory/scripts/ui/ux.py`、`$HOME/.agents/skills/factory/scripts/ui/ux.py`、`$HOME/.agent/skills/factory/scripts/ui/ux.py`；在 agent-factory 仓内回退 `scripts/ui/ux.py`）：

```sh
fac_bin="$(command -v fac 2>/dev/null || true)"; n=0
while [ -n "$fac_bin" ] && [ -L "$fac_bin" ] && [ "$n" -lt 40 ]; do
  fac_dir="$(cd "$(dirname "$fac_bin")" && pwd -P)" || break
  fac_link="$(readlink "$fac_bin")" || break
  case "$fac_link" in /*) fac_bin="$fac_link";; *) fac_bin="$fac_dir/$fac_link";; esac
  n=$((n+1))
done
UX_PY=""
if [ -n "$fac_bin" ]; then
  fac_dir="$(cd "$(dirname "$fac_bin")" && pwd -P)"
  if [ -f "$fac_dir/ui/ux.py" ]; then UX_PY="$fac_dir/ui/ux.py"
  elif [ -f "$fac_dir/scripts/ui/ux.py" ]; then UX_PY="$fac_dir/scripts/ui/ux.py"; fi
fi
if [ -z "$UX_PY" ] && [ -n "${HOME:-}" ]; then
  for factory_dir in "$HOME/.claude/skills/factory" "$HOME/.agents/skills/factory" "$HOME/.agent/skills/factory"; do
    if [ -f "$factory_dir/scripts/ui/ux.py" ]; then UX_PY="$factory_dir/scripts/ui/ux.py"; break; fi
  done
fi
[ -n "$UX_PY" ] || UX_PY="scripts/ui/ux.py"
```

再按需操作（各子命令都没有 `--module` 选项，模块名/路径直接作为位置参数）：

- 初始化目标追踪：`python3 "$UX_PY" init-trace <模块名> --out .factory/design/<模块名>/goal-trace.json --source map.md --root .`（目标文件已存在默认拒绝覆盖退 2，需显式加 `--force` 才覆盖）
- 校验目标追踪：`python3 "$UX_PY" validate-trace .factory/design/<模块名>/goal-trace.json --root .`
- 计算设计冻结包摘要：`python3 "$UX_PY" digest .factory/design/<模块名> --root . --json`（或 `python3 "$UX_PY" digest --mod-dir .factory/design/<模块名> --root . --json`）——计算 `.factory/design/<模块>` 设计冻结包的防篡改 SHA256 摘要：覆盖整模块目录普通文件与内部软链（含 `tokens.json`/`tokens.css`/`states.md`/`goal-trace.json`/`host.json`、`golden/**` 与参考样板等），仅排除顶层 `ux-review.json`、`.git`、`__pycache__`、`.DS_Store`（软链断链或指向模块外判失败），填入 `ux-review.json` 的 `target_digest`
- 设计期体验检查：`python3 "$UX_PY" check .factory/design/<模块名>/ux-review.json --stage design --mod-dir .factory/design/<模块名> --root . --json`
- 交工期成品终验：`python3 "$UX_PY" check _tmp/evidence/ux-review.json --stage product --expect-sha <HEAD提交> --expect-round <轮次> --root . --json`（CLI/API 精简模式在命令末尾加 `--cli-mode`）
- 查看回执结构：`python3 "$UX_PY" schema --kind all --json`

用户说：$ARGUMENTS
