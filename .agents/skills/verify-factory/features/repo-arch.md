# fac repo --arch：大文件热点、共改耦合与循环依赖

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac repo --arch [--json]` 与 `python3 scripts/repo-check.py <仓库> --arch [--json]` | 本文件覆盖 |
| 大文件热点 × 超过 800 有效代码行报 warn、超过 1200 行报 high（空行/注释不算） | 本文件覆盖 |
| 高频共改耦合对 × 近 100 次提交跨目录共改 ≥5 次且条件共改率 ≥60% | 本文件覆盖 |
| 跨模块循环依赖 × Python/JS/TS（含包 `__init__.py`、相对导入、`require/import/export from`） | 本文件覆盖 |
| `.factory/repo-ok` 放行单条架构建议，JSON 的 `arch` 三列表同步过滤 | 本文件覆盖 |
| 真大型仓库的架构治理与长历史耦合判断 | 体检只给建议，治理取舍要人看 |

## 怎么到这里

`scripts/fac` 的 `repo)` 取 `git rev-parse --show-toplevel` 后执行 `python3 scripts/repo-check.py <仓库根> "$@"`。`--arch` 在原有体检后追加详细架构榜；`--json` 输出 `findings` 与 `arch` 两段；`fac repo` 默认（不带 `--arch`）也把架构发现以 `建议 [架构耦合] ...` 打出来，退出码不变。检查只读 git 跟踪文件（非 git 目录带 `--arch`/`--json` 时改走文件遍历），不联网、不执行项目脚本。

热点只统计源码文件（`.py .sh .ts .tsx .js .mjs .go .rs .java .kt .swift .rb .php` 或带对应 shebang 的无扩展名文件），跳过 `vendor/dist/build/node_modules/tests/fixtures/examples/.min.`、软链接、>1MB 和非文本；Python/shell 的 `#`、JS/C 的 `//` 与块注释不算代码行。共改对取近 100 次提交中同一提交修改的源码文件（单次 >30 个文件跳过、浅仓或提交数 <5 不报），排除同目录对，要求共改 ≥5 次且 `co / min(count_a, count_b) ≥ 0.6`。循环依赖用 AST/import 解析 Python（含 `from . import`、`from pkg import b`、包 `__init__.py`）和 JS/TS 相对导入，输出 `a.py -> b.py -> a.py`。`.factory/repo-ok` 每行 `架构耦合 <路径片段> <理由>`，同时过滤 `findings` 和 JSON 的 `arch.hotspots/cochange/cycles`。

## 怎么操作

照 `../SKILL.md` 的“启动”后，在 `_tmp` 建一个小 git 仓库触发三类架构发现：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
A="$VF_PROJECT/_tmp/archp"; rm -rf "$A"; mkdir -p "$A/src/mod1" "$A/src/mod2"
python3 - "$A" <<'PY'
import os, sys
A = sys.argv[1]
def w(rel, text):
    p = os.path.join(A, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w", encoding="utf-8").write(text)
w("README.md", "# archp\n```\necho hi\n```\n" + "a" * 200 + "\n")
w("src/big.py", "x=1\n" * 1300)
w("src/med.py", "x=1\n" * 900)
w("src/comment.py", "# 注释\n" * 900)
w("a.py", "import b\n")
w("b.py", "from a import x\n")
PY
git -C "$A" init -q
git -C "$A" config user.name vf; git -C "$A" config user.email vf@example.invalid; git -C "$A" config commit.gpgsign false
git -C "$A" add -A; git -C "$A" commit -qm init
i=0; while [ $i -lt 6 ]; do i=$((i+1)); echo "$i" >> "$A/src/mod1/one.py"; echo "$i" >> "$A/src/mod2/two.py"; git -C "$A" add -A; git -C "$A" commit -qm "c$i"; done
python3 "$FACTORY_ROOT/scripts/repo-check.py" "$A" --arch --json > "$VF_EV/arch.json" 2>&1
python3 - "$VF_EV/arch.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8")); a = d["arch"]
hot = {h["file"]: h for h in a["hotspots"]}
assert hot["src/big.py"]["level"] == "high" and hot["src/med.py"]["level"] == "warn", hot
assert "src/comment.py" not in hot, hot
assert any({c["a"], c["b"]} == {"src/mod1/one.py", "src/mod2/two.py"} and c["co"] >= 5 for c in a["cochange"]), a["cochange"]
assert any("a.py" in c and "b.py" in c for c in a["cycles"]), a["cycles"]
PY
(cd "$A" && bash "$FACTORY_ROOT/scripts/fac" repo --arch > "$VF_EV/arch.txt" 2>&1)
grep -q '热点大文件榜' "$VF_EV/arch.txt"
grep -q '高频共改耦合对' "$VF_EV/arch.txt"
grep -q '跨模块循环依赖' "$VF_EV/arch.txt" && grep -q 'a.py -> b.py -> a.py' "$VF_EV/arch.txt"
```

完整回归在 `./fac selfcheck --only repo`（含注释行不计、包相对环、JS `//` 带引号注释、干净/浅仓/非 git 空结果、`repo-ok` 单条放行）。

## 容易看错的地方

- 架构发现都是“建议 [架构耦合]”，默认 `fac repo` 退出码仍是 0（只有“必须”项才退 1）；别只凭退出码判断有没有架构问题，要看输出或 `--json` 的 `arch`。
- 热点阈值是有效代码行（空行、`#`、`//`、块注释都不算），不是文件物理行数；>800 warn、>1200 high，`tests/fixtures/examples` 等目录不算。
- 共改耦合只算跨目录源码文件、近 100 次提交、单次 ≤30 文件、浅仓或提交数 <5 不报；“条件共改率”是 `co / min(两个文件各自改动次数)`，不是占全部提交比例。
- 循环依赖按 Python AST + JS/TS 相对导入解析，包 `__init__.py` 的 `from pkg import b` / `from .sub import b` 也会连到子模块；非相对包名和动态字符串 require 不在覆盖内。
- `.factory/repo-ok` 的放行行同时过滤发现和 JSON `arch` 三列表，格式是 `架构耦合 <路径片段> <理由>`（路径片段匹配即可），别只改输出不改 `arch`。
- 非 git 目录带 `--arch`/`--json` 会遍历文件给出结果不崩；不带这两个参数的非 git 目录仍会报“不是 git 仓库”。
