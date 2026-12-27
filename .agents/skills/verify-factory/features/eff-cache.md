# eff_cache：任务书静态前缀、同项目软亲和与效率基线

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × 同项目同角色两次派活，`brief.run.md` 静态前缀逐字节一致 | 本文件覆盖 |
| 本机命令行 × 15 分钟同项目平手软亲和、`FAC_AFFINITY_TTL=0` 关闭、忙/冷却/超 85% 不干等、机器级失衡让步与 `active_jobs` 次排序 | 本文件覆盖 |
| 本机命令行 × `metrics-cache.jsonl` 落盘与 `fac dispatch report --eff [--json]` 效率基线 | 本文件覆盖 |
| 真远程/真工人的前后缀缓存命中率 | 替身盖不住，要真机复验 |

## 怎么到这里

`scripts/fac` 拼 `brief.run.md` 时把安全规则头、角色规范、手艺短文、结果表说明等静态部分固定置顶，把本轮时限、轮次令牌、任务正文等动态部分放在 `## 结果表` 之后（`FAC_HALFWAY` / 恢复提示等也沉底）；`scripts/efficiency.py` 管同项目软亲和热表 `<FAC_HOME>/affinity.json`、缓存用量解析和 7 天效率报表。选择工人时 `scripts/quota.py` 与 `scripts/placing.py` 在硬约束全过、优先级同档的前提下，15 分钟内刚跑过同一项目的工人平手优先；它忙、冷却、额度超 85% 或过了窗口就不等，立刻派别家。

选机软亲和只在硬约束全过、同档同等可用附近才认热的那处：`FAC_AFFINITY_MAX_SKEW_CPU`（默认 `1.0` 核，机器级）是空余核数差上限，热的那处活跃件数比最空的差超过 1 件（即 `>1`）也自动失衡让步、按排序选最空的；同档机器 `free_cpu` 相同时按 `active_jobs` 少者优先，名字字典序只是最后一道。预留口径在 `scripts/placing.py` 的 `free_detail()`：AI 工人活起步窗默认 `STARTING_CPU_S=90` 秒、`STARTING_MEM_S=60` 秒（分别可由机器级 `FAC_STARTING_CPU_S` / `FAC_STARTING_MEM_S` 覆写，非法/负值回退缺省），过 CPU 起步窗后按 `SETTLED_CPU_SHARE=0.3` 打折，构建活（`kind="build"`）、未写 `ts` 的登记照登记全扣，机器实测更忙时按实测占用取大者，安全保留阈值照扣。

## 怎么操作

```bash
[ -n "${FACTORY_ROOT:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
export FAC_ENGINES='fakealpha fakebeta'
# 先写作者任务书（带 地盘、预估），再 fac add + fac pump，比 brief.run.md 静态前缀（到结果表说明结尾）逐字节一致
mkdir -p "$VF_PROJECT/_tmp/factory/pfx1"
cat > "$VF_PROJECT/_tmp/factory/pfx1/brief.md" <<'EOF'
角色：作者
资源：cpu=0.5 mem=1
地盘：scripts/fac
预估：10 分 10 行
# 任务
验证标记：VERIFY_FACTORY_BRIEF
## 判据
- A1 [测试] 核对夹具可运行 → true 退出 0
EOF
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" add pfx1
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off \
  FAC_ENGINES='fakealpha fakebeta' bash "$FACTORY_ROOT/scripts/fac" pump
# 静态前缀里不含本次正文；时限/轮次在 "## 结果表" 之后
grep -n '^## 结果表\|^时限：\|^# ' "$VF_PROJECT/_tmp/factory/pfx1/brief.run.md"
# 效率基线报表（5 项北极星指标，可 --json）
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" dispatch report --eff --json > "$VF_EV/eff.json"
python3 -m json.tool "$VF_EV/eff.json" >/dev/null
```

- 软亲和只用机器级键 `FAC_AFFINITY_TTL`（缺省 900 秒，`0`/负数关闭）与 `FAC_AFFINITY_MAX_SKEW_CPU`（缺省 `1.0` 核）；环境变量优先，其次本机 `~/.config/factory/config`，项目 `.factory/config` 写了不算、也不生效。同一项目里连派两次、把时限/正文/轮次都换掉，静态前缀仍一字不差；换成不同角色（作者 vs 验收）前缀本来就不同，不算回归。
- 热的那家忙、冷却、额度超 85%、过 15 分钟、或 `FAC_AFFINITY_TTL=0` 时立刻选别家，不能干等；放宽兜底里来的场所不加亲和分。选机时热的那处空余核差超过 `FAC_AFFINITY_MAX_SKEW_CPU` 或活跃件数差 `>1` 也立刻让步；同等 `free_cpu` 下 `active_jobs` 少者排在字典序前。
- 预留起步窗：`STARTING_CPU_S=90` / `STARTING_MEM_S=60`（机器级 `FAC_STARTING_CPU_S` / `FAC_STARTING_MEM_S` 可覆写，非法/负值回退缺省）；已跑稳工人活 CPU 按 `0.3` 折，构建活、没写 `ts` 全扣，实测更忙按实测。
- 缓存用量兼容 camelCase / snake_case，主控与 `engine-lib.sh` 统一记到 `metrics-cache.jsonl`，`FAC_CACHE_FROM_FAC=1` 防重复记行。

完整回归：`./fac selfcheck --only eff_cache`（以及 `cli_health` 的 `dispatch status` / `dispatch report` 相关断言）。负向核对：把本轮实际时限/正文挪回安全规则头后面前缀比较变红；去掉 `tied` 判断后忙/冷却/超 85%/过期/关闭五条都选回热的那家，红。

## 容易看错的地方

- 前缀缓存看的是逐字节相同，不是“看起来差不多”；改了空行、标点、角色规范顺序都会打破前缀。
- 软亲和是 0 等待平手加分，不是硬绑定：热的那家硬约束不过、空余核差超过阈值、或活跃件数差 `>1` 就照排序去别处，别为了命中亲和让工人空等。
- 这些配置都是机器级键（`places.MACHINE_KEYS`）：项目 `.factory/config` 写了不算、也不导出；要改放到本机 `~/.config/factory/config` 或命令行环境变量。
- `metrics-cache.jsonl` 只读缓存用量，不是费用账 `cost.jsonl`；效率报表的 5 项指标以 `scripts/efficiency.py` 的输出为准，别自己另算一套口径。
