# 派一件审查活并取回结果

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × 审查活 | 本文件覆盖 |
| 远程/云端 × 审查活 | 还没写，改了先补 |
| 命令行 × 作者活 | 还没写，改了先补 |

## 怎么到这里

用户在装了 factory 的项目命令行里写好 `_tmp/factory/<活名>/brief.md`，运行 `fac run <工人> <活名> <工作树> [秒] 审查`。验收里不改用户项目：`ctl setup` 造一个本地假项目，两个工人是 shell 替身，origin 是本机裸仓库。

## 怎么操作

先照 `../SKILL.md` 的“启动”跑完，`source` 了 `_tmp/verify-factory/env`，并站在假项目 `$VF_PROJECT` 里。然后逐字执行：

```bash
mkdir -p "$VF_PROJECT/_tmp/factory/smoke"
cat > "$VF_PROJECT/_tmp/factory/smoke/brief.md" <<'EOF'
# 冒烟审查
资源：cpu=0.1 mem=0.1。
EOF
HOME="$VF_HOME" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" run fakealpha smoke "$VF_PROJECT" 60 审查 > "$VF_EV/run.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/run.rc"; cat "$VF_EV/run.txt"; test "$a" = 0
grep -q '== fakealpha smoke 退出 0' "$VF_EV/run.txt"
grep -q 'VERIFY_FACTORY_WORKER_OK' "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stdout.txt"
[ "$(cat "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/rc")" = 0 ]
grep -q '"job":"smoke"' "$VF_PROJECT/_tmp/factory/cost.jsonl"
grep -q '"host":"local"' "$VF_PROJECT/_tmp/factory/cost.jsonl"
cp "$VF_PROJECT/_tmp/factory/smoke/brief.md" "$VF_EV/brief.md"
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stdout.txt" "$VF_EV/worker-stdout.txt"
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/rc" "$VF_EV/worker-rc.txt"
cp "$VF_PROJECT/_tmp/factory/cost.jsonl" "$VF_EV/cost.jsonl"
```

看到什么才算对：每条检查都没有报错；`run.txt` 有 `== fakealpha smoke 退出 0`；`worker-stdout.txt` 只有固定标记 `VERIFY_FACTORY_WORKER_OK`；`worker-rc.txt` 是 `0`；`cost.jsonl` 同时有 `"job":"smoke"` 和 `"host":"local"`。

## 容易看错的地方

- `fac run` 返回 0 但报告为空不算过；必须看到固定标记。
- 把命令接成管道会吃掉 `fac` 的退出码，所以正文先写 `run.txt` 再单独看。
- `cost.jsonl` 是副作用，漏记也算失败。
- 假工人不调真 CLI；它只证明 `fac` 的派工入口、任务书传递、输出和记账，不证明哪家真工人能用。
- 同一份检出的夹具路径固定，两个验收同时跑会互相覆盖；换两份独立检出再并行。
