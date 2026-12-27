# fac split --graph/--check-batch：DAG 波次、热点与批次自检

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac split --graph [--dir <任务书目录>] [--json]`：依赖图、环/缺失依赖、波次与关键路径、热点、反事实提速 | 本文件覆盖 |
| 本机命令行 × `fac split --check-batch [--dir <目录>]`：批次入队前自检，正常退 0，有错退 2 | 本文件覆盖 |
| 本机命令行 × `fac split`（无参数或位置参数）照旧打拆活七步并扫队列 | 本文件覆盖 |
| 任务书目录缺省扫描 `.factory/queue/<名>/brief.md` 与 `_tmp/factory` 有真实 brief 的在跑作者活 | 本文件覆盖 |
| 真项目里任务书地盘写得对不对 | 替身盖不住；那是项目自己的拆活质量 |

## 怎么到这里

`scripts/fac` 的 `split)` 调 `scripts/flow.py cmd_split`（传出 `"$@"`）。`--graph`/`--check-batch` 走 `analyze_dag`，依赖与头部解析复用 `pump.parse_brief`，默认队列扫描复用 `pump.scan_queue` 口径（只认 `<活名>/brief.md`，跳过 `kind=ci`、检查角色和空目录/顶层散文件）。`--dir <目录>` 可指向一批 `<活名>/brief.md` 的父目录，也可直接指向单件任务书目录（任务名取目录名）。`--json` 输出结构化字段：`jobs/errors/header_errors/cycles/missing_deps/hotspots/waves/wave_plan/max_width/critical_path_min/total_min/speedup/suggestions`。

调度按依赖分波，再按 `地盘` 互斥决定同波并行宽度；相互独立却写同一文件/前缀的任务算热点争抢，模拟时被串行化（有传递依赖的同文件不算热点）。反事实建议对前三个热点尝试把共享入口剥成薄接线件，算出波次/关键路径节省并给出提速百分比。`依赖：` 只收英文逗号或空格分隔；全角标点、头部半角冒号、任务书头部写错都会拦（退出 2并指出修法）。缺失依赖会在本批任务、队列、`_tmp/factory/<依赖>`、已合/就绪/在跑记录里找，找不到就报“依赖写错”退 2。环依赖打印完整 `a -> b -> a` 环路并退 2。

## 怎么操作

照 `../SKILL.md` 的“启动”建好夹具后，在 `_tmp` 造三组任务书目录分别验环、并行波次与热点：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
S="$VF_PROJECT/_tmp/sg"; rm -rf "$S"
mkdir -p "$S/cyc/a" "$S/cyc/b" "$S/wide/j1" "$S/wide/j2" "$S/wide/j3" "$S/wide/j4" "$S/hot/p1" "$S/hot/p2" "$S/hot/p3" "$S/ghost/j1" "$S/ghost/j2"
printf '角色：作者\n类型：主活\n依赖：b\n地盘：sg/a/**\n预估：20 分 100 行\n# a\n' > "$S/cyc/a/brief.md"
printf '角色：作者\n类型：主活\n依赖：a\n地盘：sg/b/**\n预估：20 分 100 行\n# b\n' > "$S/cyc/b/brief.md"
for j in j1 j2 j3; do printf '角色：作者\n类型：主活\n地盘：sg/%s/**\n预估：20 分 100 行\n# %s\n' "$j" "$j" > "$S/wide/$j/brief.md"; done
printf '角色：作者\n类型：主活\n依赖：j1,j2,j3\n地盘：sg/j4/**\n预估：20 分 100 行\n# j4\n' > "$S/wide/j4/brief.md"
for j in p1 p2 p3; do printf '角色：作者\n类型：主活\n地盘：scripts/fac\n预估：30 分 100 行\n# %s\n' "$j" > "$S/hot/$j/brief.md"; done
printf '角色：作者\n类型：主活\n地盘：sg/gh1/**\n预估：20 分 100 行\n# j1\n' > "$S/ghost/j1/brief.md"
printf '角色：作者\n类型：主活\n地盘：sg/gh2/**\n依赖：ghost\n预估：20 分 100 行\n# j2\n' > "$S/ghost/j2/brief.md"
# 环依赖：--graph / --check-batch / --json 都拦，退 2 并打印完整环路
bash "$FACTORY_ROOT/scripts/fac" split --graph --dir "$S/cyc" > "$VF_EV/split-cyc.txt" 2>&1; [ $? = 2 ]
grep -q '环依赖：a -> b -> a' "$VF_EV/split-cyc.txt"
bash "$FACTORY_ROOT/scripts/fac" split --graph --json --dir "$S/cyc" > "$VF_EV/split-cyc.json" 2>&1; [ $? = 2 ]
# 并行波次：3 件互斥并行 + 1 件依赖收口 → 2 波、最大宽度 3
bash "$FACTORY_ROOT/scripts/fac" split --graph --json --dir "$S/wide" > "$VF_EV/split-wide.json" 2>&1
python3 - "$VF_EV/split-wide.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["waves"] == 2 and d["max_width"] == 3 and d["cycles"] == [] and d["hotspots"] == [], d
PY
# 3 件同占 scripts/fac：热点计数 3、串行 3 波，并给出剥离薄接线的正收益提速建议
bash "$FACTORY_ROOT/scripts/fac" split --graph --json --dir "$S/hot" > "$VF_EV/split-hot.json" 2>&1
python3 - "$VF_EV/split-hot.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert any(h["file"] == "scripts/fac" and h["count"] == 3 for h in d["hotspots"]), d["hotspots"]
assert d["waves"] == 3 and d["max_width"] == 1, (d["waves"], d["max_width"])
assert any(s.get("saved_min", 0) > 0 and s.get("pct", 0) > 0 for s in d["suggestions"]), d["suggestions"]
PY
# 缺失依赖与正常批次退出码
bash "$FACTORY_ROOT/scripts/fac" split --check-batch --dir "$S/ghost" > "$VF_EV/split-ghost.txt" 2>&1; [ $? = 2 ]
grep -q '依赖写错：ghost 不在本批任务、队列、在跑活或结果目录里' "$VF_EV/split-ghost.txt"
bash "$FACTORY_ROOT/scripts/fac" split --check-batch --dir "$S/wide" > "$VF_EV/split-ok.txt" 2>&1; [ $? = 0 ]
grep -q '批次自检：通过' "$VF_EV/split-ok.txt"
# 旧入口仍打七步
bash "$FACTORY_ROOT/scripts/fac" split > "$VF_EV/split-guide.txt" 2>&1
grep -q '拆活七步' "$VF_EV/split-guide.txt"
```

完整回归在 `./fac selfcheck --only flow`（f10～f22：环、依赖分隔符、缺失依赖、传递依赖热点、单件 `--dir`、头部错误与旧入口）。

## 容易看错的地方

- 依赖行要写全角冒号 `依赖：`，多个依赖用英文逗号或空格分隔；`、，；;` 会报 `依赖写法错误` 并退 2（否则 `fac pump` 会挂起），头部半角冒号 `依赖:` 报“全角冒号”同样退 2。
- 缺失依赖查本批、`.factory/queue/<名>/brief.md`、`_tmp/factory/<名>`、在跑/就绪/已合记录；空目录、顶层散文件不算队列任务，找不到就 `依赖写错` 退 2，整批先别入队。
- 热点只算无传递依赖关系、地盘重叠的独立任务；有传递依赖的同文件不误报。热点只是提醒，`--graph`/`--check-batch` 默认退出码仍是 0，有环、缺失依赖、依赖写法错或头部写错才退 2（`--json` 也一样退 2）。
- `--dir` 指向单件目录时任务名取目录名而不是 `brief`；不给 `--dir` 扫当前项目队列与真实 brief 的在跑作者活，`kind=ci` 的检查子道和审查/验收/走查角色会跳过。
- 旧入口 `fac split [要点]` 照旧打印拆活七步并扫队列，未知选项仍退 2；默认 `fac split` 里队列检查只是提示，不等于 `--check-batch` 的硬退 2。
- 拆活硬闸（`fac add` 入队时 `flow.split_gate_result`，只拦作者/设计角色）缺省单活上限 600 行（`DEFAULT_SPLIT_MAX_LINES=600`，`FAC_SPLIT_MAX_LINES` 可配）与地盘 10 项（`DEFAULT_SPLIT_MAX_SCOPES=10`，`FAC_SPLIT_MAX_SCOPES` 可配）：超额退 2 不进队列，提示按 `fac split --graph` 拆成零重叠并行子件——`--graph`/`--check-batch` 就是拆完后的自检入口；头部 `绕过：任务过大 <理由>` 只在 `FAC_SPLIT_ALLOW_BYPASS` 未设或为 on/1/true/yes 时放行并记 `bypass.tsv`，其余取值 fail-closed 禁止绕闸。豁免：急修、返工、开工自用、`fac run` 旧口转入。回归在 `./fac selfcheck --only flow`（E1 硬闸③④⑤、f24 项目配置键）。
