# fac split 拆活闭环与单项目质量沉淀

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac split` 读项目拆活 skill 并输出七步要点 | 本文件覆盖 |
| 项目 `.agents/skills/split-<项目>/SKILL.md` × 4 KB 体积告警、入队联动 | 本文件覆盖 |
| 项目 `.factory/brief-check.sh` × `fac add` 入队前硬检查、超时与报错透出 | 本文件覆盖 |
| 本机命令行 × `fac add` 拆活硬闸：缺省单活上限 600 行（`DEFAULT_SPLIT_MAX_LINES=600`，`FAC_SPLIT_MAX_LINES` 可配）与地盘 10 项（`FAC_SPLIT_MAX_SCOPES`），超额退 2 不进队列 | 本文件覆盖 |
| 园丁巡园模板 × 末尾固定「升硬拦 / 进拆活 / 进验收」三栏 | 本文件覆盖 |
| 质量信号 × 按 `accepts.tsv` 失败集合去重叫醒 | 本文件覆盖 |
| 真项目里由主控写出的项目专属拆活 skill 质量 | 替身盖不住，要真实项目复验 |

## 怎么到这里

`fac split [要点]` 由 `scripts/flow.py` 的 `split` 子命令提供；如果项目写了 `.agents/skills/split-<项目>/SKILL.md`（模板见 `assets/examples/split-skill.md`，整节重写、体积 ≤4 KB），`fac split` 会读它并提示超限。`fac add` 在把任务书放进 `.factory/queue/` 之前先调用项目根下的 `.factory/brief-check.sh`（参数：任务书路径、活名、角色；支持超时 `FAC_BRIEF_CHECK_TMO`），报错原样透出、不进队列。质量巡检模板在 `assets/templates/brief-garden-sweep.md`。

## 怎么操作

照 `../SKILL.md` 的“启动”建好夹具后，可以直接构造项目和任务书核对：

```bash
[ -n "${FACTORY_ROOT:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
# 项目自带拆活 skill：放一份超过 4 KB 的会告警；fac split 仍打印要点
mkdir -p .agents/skills/split-demo
printf '# 拆活\n%s\n' "$(head -c 5000 /dev/zero | tr '\0' x)" > .agents/skills/split-demo/SKILL.md
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" split > "$VF_EV/split.txt" 2>&1
grep -q '4 KB' "$VF_EV/split.txt"
# 入队前 hard check：写一份不合格的作者任务书，fac add 退 2 并点名原因，队列里不留
mkdir -p _tmp/factory/bad
cat > _tmp/factory/bad/brief.md <<'EOF'
角色：作者
资源：cpu=0.5 mem=1
地盘：scripts/fac
预估：10 分 10 行
# 任务
## 判据
- A1 验证通过
EOF
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" add bad > "$VF_EV/addbad.txt" 2>&1
# 应退出 2，输出里说明判据缺箭头/与项目 brief-check.sh 的拒绝原因一致
```

自检回归在 `scripts/selfcheck/projloop.sh` 与 `scripts/selfcheck/gates_hard.sh`：模板三栏、拆活 skill 4 KB 告警、质量信号按失败集合去重、入队硬检查拒绝并说明原因。

## 容易看错的地方

- `.factory/brief-check.sh` 是项目自己的检查脚本，没有 `+x` 时 `fac add` 会温和提示而不是静默跳过；检查脚本返回非 0 时不入队，输出是它的原话。
- 园丁巡园末尾必须有三栏（升硬拦 / 进拆活 / 进验收），不是可选的总结；三栏指向 `.factory/brief-check.sh` 或验收 `ctl`、`.agents/skills/split-<项目>/SKILL.md`、已有 `.agents/skills/verify-<项目>/`。
- `fac split` 只读不写；拆活 skill 是项目自己维护的文档，模板在 `assets/examples/split-skill.md`，不在工厂仓库里替项目生成第二套验收 skill。
- 质量叫醒只有在 `accepts.tsv` 里出现新的非 `VERIFIED` 失败集合才再叫，只新增 `VERIFIED` 或满 1 小时不重复刷屏。
- 拆活硬闸在 `.factory/brief-check.sh` 之前生效（`pump` 的入队流程调 `flow.split_gate_result`，只拦作者/设计角色）：`预估：` 行数超过上限或 `地盘：` 列超过 10 项都退 2 不进队列、不留空目录，提示按 `fac split --graph` 拆成零重叠并行子件；任务书头部写 `绕过：任务过大 <理由>` 且 `FAC_SPLIT_ALLOW_BYPASS` 未禁止时放行并记 `bypass.tsv`（绝不静默放行；`FAC_SPLIT_ALLOW_BYPASS` 只认未设或 on/1/true/yes，其余取值 fail-closed 禁止绕闸）。上限可配：`FAC_SPLIT_MAX_LINES`（缺省 `DEFAULT_SPLIT_MAX_LINES=600`）、`FAC_SPLIT_MAX_SCOPES`（缺省 10）；项目 `.factory/config` 写这两个键经 `places.PROJECT_KEYS` 生效。回归在 `./fac selfcheck --only flow`（E1 硬闸③④⑤、f24）。
