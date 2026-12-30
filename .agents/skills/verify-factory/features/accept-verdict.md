# fac accept：verdict 由机器核，只认这一轮的结果

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × 带这一轮令牌、体检 0 的 VERIFIED | 本文件覆盖 |
| 本机命令行 × verdict 带别的轮的令牌、没带令牌 | 本文件覆盖 |
| 本机命令行 × VERIFIED 但体检退出码不是 0、没写 | 本文件覆盖 |
| 本机命令行 × verdict 写了没走到的地图行 | 本文件覆盖 |
| 本机命令行 × 没走到的地图行写着“与本改动无关”：并成一条；改动碰到了那一行里列着的文件 | `fac selfcheck` 的闸门（续）一节用替身验了，改了先补这里；验收人自查用 `ctl check-skip`（见下） |
| 本机命令行 × must-real.txt 在证据子目录里，结论是 NOT_VERIFIED | 本文件覆盖 |
| 本机命令行 × verdict 写在被验收的工作树 `_tmp/evidence/` | 本文件覆盖 |
| 本机命令行 × 必走清单机核降级：任务书或工作树里有 `must-walk.json`，而证据里缺机械断言实跑记录、或把必走地图标成跳过，VERIFIED 降 `INCONCLUSIVE` 且 `fac receipt` 拒开 | `scripts/selfcheck/gates2c.sh` 覆盖 |
| 本机命令行 × `must-walk.json` 损坏或读不了（不是合法 JSON） | 降 `INCONCLUSIVE`，并说“读不了或不是合法 JSON”；补齐后照旧放行 |
| #123 本机命令行 × 验收任务书写“需要：无界面”：`scripts/fac` 的 `uibrief_no_ui` 跳过 `scripts/ui/gate.py verify`（“需要：界面验收”、没写或非精确词照旧严格核） | `scripts/selfcheck/gates2b.sh` 覆盖 |
| #123 界面对照 × `scripts/fac` 的 `uigate_changed`：排除测试、类型声明与 `lib/ipc/server` 等非 UI 目录的 `.ts`/`.js`/`.mjs`/`.cjs`；`.tsx`/`.jsx`/`.css`/`.html` 及 `ui/pages/views/components/templates/static/styles/site/js` 照旧算界面改动 | `scripts/selfcheck/gates2b.sh` 覆盖 |
| #123 `fac verifier` 收尾 × `scripts/fac` 的 `skill_links_commit`：`skill_links` 覆盖 `.agents/skills/*` 全部技能目录，自动补齐并提交 `.claude/skills/` 与 `.agent/skills/` 的相对软链接，退出 0 后工作树干净；`skill_links_check` 接入 `fac ready` 与 `scripts/release` 硬闸，缺链接即拦；目录级 fail-closed：`.claude/skills`/`.agent/skills` 或其父目录缺失、断链、指向仓外绝对软链均退 1 拦截，合法相对软链放行 | `scripts/selfcheck/gates_hard.sh` 覆盖 |
| #226 老界面仓 × `scripts/fac` 的 `uigate_accept_strict`（不动 `uigate_land`）：未接入 `.factory/design/`/`.factory/ui.tsv`/`.factory/ui-host.json` 且未设 `FAC_UI_DESIGN=off` 时，`fac accept` 保留 `VERIFIED` 并打印迁移提示；`scripts/start.py` 同口径提示且 `--json` 走 stderr 保纯 JSON stdout，`FAC_UI=no` 不提示 | `scripts/selfcheck/gates2b.sh` 覆盖 |
| #226 界面验收任务书 × `scripts/pump.py`/`scripts/brief_context.py`：命中 `.factory/ui.tsv`（或 `.factory/design/`、`.factory/ui-host.json`）的界面仓验收/走查任务书自动注入 `fac ui shots --list ui.json --out _tmp/evidence` 双宽抓图交付要求 | `scripts/selfcheck/pump_b.sh` 覆盖 |
| 没有 verdict 文件、结论只写在报告正文里 | 判 INCONCLUSIVE，正文那句只带出来给人参考；`fac selfcheck` 用替身验了 |
| 远程、插件场所 × 证据没带回来 | 还没写，改了先补（要真远程，见“容易看错的地方”） |
| 结果表 × 工人没派出去：`worker_rc=75`（`--prose-verdict 判不了` 也拦）、`not-sent` 存在、`envfail` 写“没派出去/排队超时”：`collect` 强制 `source=none`、`valid=false`、`status=BLOCKED`、`commit=""`、`files=[]` 并把原因写进 `errors`；`mark-prose` 不翻案（合法 `form submit` 照旧豁免） | `scripts/selfcheck/forms.sh` 覆盖 |
| 结果表 × 散文结论带括号/标点附注：`**结论：PASS**（5/5 判据通过）`、`结论：YES (0 findings)`、`结论：VERIFIED，全过` 认成 PASS 且与表 PASS 零冲突；非结论词如 `结论：还要再看看` 仍判 `判不了`；表 PASS 对散文 `结论：NO`/`结论：FAIL`/`结论：NOT_VERIFIED` 照旧报冲突 | `scripts/selfcheck/forms.sh` 覆盖 |

## 怎么到这里

主幕僚把验收任务书 `fac add` 进队列，泵在内部派 `fac accept`（从外面敲 `fac accept` 只会转进队列）。`fac` 每派一次发一个新的轮次令牌，连同证据目录（工作树的相对路径 `_tmp/evidence/`）写进验收任务书头部，令牌另记在 `_tmp/factory/<活名>/round`。验收人照 `references/acceptance-verify.md`「交什么」写 `verdict`。收结果时只认带同一令牌的 verdict；体检退出码不是 0 或没写，VERIFIED 记成 INCONCLUSIVE；同一轮出现两种结论（同一份里写了两个词、顶层和证据子目录里不一样、报告正文里两处不一样）不放行，取最差的并说明结论冲突；没走到的地图行照收，挂成合并前条件：行尾写着“与本改动无关”的几行并成一条“验收人判定无关的地图行（N 行）：甲、乙”，主幕僚兑现这一条就行；没写原因的、写走不到的、地图里对不上这一行的照旧逐条挂；这份改动碰到的文件在地图那一行（`features/README.md` 那一行和它指向的说明）里列着却写成无关的，不并进汇总，单独挂并点名“改动碰到了 <文件>”（`hold_skips`）；`must-real.txt` 不论结论是什么都挂，行首标“发版前：”的挂发版前，没标按合并前。规则在 `references/acceptance.md`「fac accept 怎么核」，代码在 `scripts/fac` 的 `accept` 一节和 `round_result`。

## 怎么操作

先照 `../SKILL.md` 的“启动”建好夹具、`source` 了 `_tmp/verify-factory/env`，并跑过“证据”一节的 `fac accept acc1` 那块（作者工作树 `wt-authorx` 还在）。再放一个照环境变量写 verdict 的假工人。**走查分两层**：先跑「正向快走」三次（都是 VERIFIED 收口，不触发重派，是全量走查的主路径）；「负向用例」五次各自以 INCONCLUSIVE/NOT_VERIFIED 收口、触发泵的自动重跑，只在改动 verdict 解析/自动重跑路径时单跑。公共准备块、正向快走块（及按需执行的负向块）须依次贴进**同一个 shell 会话**运行，不能分三个 shell：后两块要沿用准备块定义的 `one`/`bad`/`n` 和当前目录。

公共准备（两层共用，先跑这一块）：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
[ -d "$VF_PROJECT/_tmp/wt-authorx" ] || { echo '先跑“证据”一节的 fac accept 命令块'; exit 1; }
cd "$VF_PROJECT"
mkdir -p "$VF_HOME/.config/factory/engines"; cat > "$VF_HOME/.config/factory/engines/fakeverdict" <<'E'
#!/usr/bin/env bash
# VERIFY_FACTORY_FAKE：验收活的替身，照 $FAKE_V 写 verdict（TOK 换成任务书头部的轮次令牌），不调任何真工人 CLI。
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
printf 'VERIFY_FACTORY_WORKER_OK\n' > "$3/stdout.txt"; echo 0 > "$3/rc"
[ -n "${FAKE_V:-}" ] || exit 0
d="$1/_tmp/evidence${FAKE_SUB:+/$FAKE_SUB}"; [ -z "${FAKE_WHERE:-}" ] || d="$FAKE_WHERE/_tmp/evidence"
mkdir -p "$d"; echo 步骤 > "$d/1.txt"; [ -z "${FAKE_REAL:-}" ] || echo "$FAKE_REAL" > "$d/must-real.txt"
printf '%b' "$FAKE_V" | sed "s/轮次：TOK/轮次：$tok/" > "$d/verdict"
E
chmod +x "$VF_HOME/.config/factory/engines/fakeverdict"
# 新加了一家工人，M2 记的工人指纹跟着变：先按下面 one() 里同一串环境、三家一起跑一次 fac start 重核（假工人回一句话就过，全离线），不然下面每次 fac add 都被 M2 闸拦（退出 78）
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta fakeverdict' FAC_NONINTERACTIVE=1 \
  env -u FAC_INTERNAL bash "$FACTORY_ROOT/scripts/fac" start > "$VF_EV/verdict-start.txt" 2>&1 < /dev/null
a=$?; echo "$a" > "$VF_EV/verdict-start.rc"; tail -3 "$VF_EV/verdict-start.txt"; [ "$a" = 0 ] || { echo "没过：fac start 退出 ${a}，新工人没核过（全文看 $VF_EV/verdict-start.txt）"; exit 1; }
bad=0; n=0
one() {  # one <输出里要有的一句> <变量设置…>：放进队列、让泵派一次验收，记泵日志（fac accept 的终端记录）
  n=$((n+1)); local want="$1"; shift
  vfac() { env "$@" HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta fakeverdict' bash "$FACTORY_ROOT/scripts/fac" $vcmd; }
  vcmd="add accv$n" vfac "$@" > "$VF_EV/verdict$n.add" 2>&1 || { cat "$VF_EV/verdict$n.add"; bad=$((bad+1)); }
  vcmd="pump 3" vfac "$@" > "$VF_EV/verdict$n.pump" 2>&1
  cp "$VF_PROJECT/.factory/pump/accv$n.log" "$VF_EV/verdict$n.txt" 2>/dev/null; tail -2 "$VF_EV/verdict$n.txt"
  grep -qF -- "$want" "$VF_EV/verdict$n.txt" || { echo "第 $n 次没看到：$want"; bad=$((bad+1)); }
}
mkdir -p "$VF_PROJECT/_tmp/factory"
brief() { mkdir -p "$VF_PROJECT/_tmp/factory/accv$1"; printf '角色：验收\n引擎：fakeverdict 示例点名\n作者工作树：%s\n时限：5 分钟\n\n# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n验证标记：VERIFY_FACTORY_BRIEF\nVERIFY_FACTORY_ACCEPT\n\n## 照样要能用的\n没有收紧\n' "$VF_PROJECT/_tmp/wt-authorx" > "$VF_PROJECT/_tmp/factory/accv$1/brief.md"
  printf '# 这几轮的共同前提\n夹具：同一条分支连派八次，验的是 verdict 怎么核，不是返工。这是第 %s 次派。\n' "$1" > "$VF_PROJECT/_tmp/factory/accv$1/premise.md"; }   # 同一分支两轮没过，第 3 次起 fac accept 先要共同前提（_tmp/factory/<活名>/premise.md）才派，而且每多一轮没过它必须换过（和上次放行时一个字不差就拦）：这里是夹具连派，每次写一份不一样的
for i in 1 2 3 4 5 6 7 8; do brief $i; done
grep -q '^轮次：r[0-9]*-' "$VF_PROJECT/_tmp/factory/accv1/brief.md" 2>/dev/null && { echo "没过：开派前任务书里已有令牌"; bad=$((bad+1)); }   # 没派过之前任务书里还没有令牌
rm -f "$VF_PROJECT/_tmp/factory/holds/factory-authorx"; rm -rf "$VF_PROJECT/_tmp/wt-authorx/_tmp/evidence"
```

### 正向快走（happy-path，全量走查的主路径）

三次都以 VERIFIED 一次收口，不触发泵重跑，耗时就是三件假工人活本身：

```bash
one '== 验收 accv1：VERIFIED' FAKE_V='VERIFIED\n轮次：TOK\n体检：0\n跳过的地图行：无\n'
grep -q '^轮次：r1-' "$VF_PROJECT/_tmp/factory/accv1/brief.run.md" && grep -qx '证据目录：_tmp/evidence/' "$VF_PROJECT/_tmp/factory/accv1/brief.run.md" && ! grep -v '^作者工作树：' "$VF_PROJECT/_tmp/factory/accv1/brief.run.md" | grep -q "$VF_PROJECT" || { echo "没过：accv1 任务书头部的令牌、证据目录不对"; bad=$((bad+1)); }   # 任务书头部：令牌、证据目录只写工作树相对路径
# 写了没走到的地图行：照收 VERIFIED，挂一条“没走到的功能地图行”
one '== 验收 accv2：VERIFIED' FAKE_V='VERIFIED\n轮次：TOK\n体检：0\n跳过的地图行：\n- 下单｜小程序入口\n'
grep -qx '没走到的功能地图行：下单｜小程序入口' "$VF_PROJECT/_tmp/factory/holds/factory-authorx" || { echo "没过：accv2 没走到的地图行没挂上"; bad=$((bad+1)); }
# verdict 写在被验收的工作树：搬进证据目录，照收 VERIFIED；这份 verdict 留给后面 accv8 当“上一轮的旧令牌”
one '已搬进证据目录' FAKE_V='VERIFIED\n轮次：TOK\n体检：0\n' FAKE_WHERE="$VF_PROJECT/_tmp/wt-authorx"
grep -q '== 验收 accv3：VERIFIED' "$VF_EV/verdict3.txt" || { echo "没过：accv3 没判 VERIFIED"; bad=$((bad+1)); }
[ "$bad" = 0 ] || { echo "正向快走没过：$bad 条检查失败"; false; }
```

### 负向用例（隔离单跑，别混进全量走查的主泵循环）

**仅在改动 verdict 解析/自动重跑路径时单跑这一节。**每条负例都判 INCONCLUSIVE/NOT_VERIFIED：泵按“没出结论”自动重派 2 次、第 3 次才收口，一条负例顶三次派工；巡园 #40 实测把负例混进主泵循环时本页全量实跑耗到 1075 秒。全量走查里跑完正向快走就停，负例留到改动相关路径时单独跑。这一节假定正向快走已跑过（accv8 拿 accv3 留在 `wt-authorx` 的旧令牌 verdict 当反例）。

```bash
# 带别的轮令牌：记 INCONCLUSIVE，原因“verdict 轮次不对”
one '记 INCONCLUSIVE：verdict 轮次不对' FAKE_V='VERIFIED\n轮次：r0-别的轮\n体检：0\n'
# VERIFIED 但体检退出码是 2，不是 0
one '体检退出码是 2，不是 0' FAKE_V='VERIFIED\n轮次：TOK\n体检：2\n'
# verdict 没写体检的退出码
one 'verdict 没写体检的退出码' FAKE_V='VERIFIED\n轮次：TOK\n'
# NOT_VERIFIED 加子目录里的 must-real.txt：照挂
one '== 验收 accv7：NOT_VERIFIED' FAKE_V='NOT_VERIFIED\n轮次：TOK\n体检：0\n' FAKE_SUB=sub FAKE_REAL='真机上点一次下单'
grep -qx '真机上点一次下单' "$VF_PROJECT/_tmp/factory/holds/factory-authorx" || { echo "没过：accv7 must-real 没挂上"; bad=$((bad+1)); }   # 结论不是 VERIFIED、must-real.txt 在子目录里：照挂
# 上一轮留在被验收的工作树里的 verdict（旧令牌）：这一轮没写 verdict，不能拿它顶
one '记 INCONCLUSIVE' FAKE_V=
grep -q 'verdict 轮次不对' "$VF_EV/verdict8.txt" || { echo "没过：accv8 没说轮次不对"; bad=$((bad+1)); }
for i in 4 5 6 8; do ! grep -q "== 验收 accv${i}：VERIFIED" "$VF_EV/verdict$i.txt" || { echo "第 $i 次不该判 VERIFIED"; bad=$((bad+1)); }; done
mkdir -p "$FACTORY_ROOT/_tmp/evidence"; cp "$VF_EV"/verdict*.txt "$VF_EV"/verdict*.pump "$FACTORY_ROOT/_tmp/evidence/"
[ "$bad" = 0 ] || echo "负向用例没过：$bad 条检查失败"
[ "$bad" = 0 ]
```

新加工人后必须先跑一次 `fac start` 刷新 M2 工人指纹（公共准备块里 `chmod` 之后那一步），否则 `fac add` 会被 M2 闸拦（退出 `78`，说“工人能用还没核过”）；`fac start` 带的 `FAC_ENGINES` 要和后面 `one()` 里的一致。正向快走三次依次是：照规矩写的 VERIFIED；写了没走到的地图行（照收 VERIFIED，挂一条“没走到的功能地图行”）；verdict 写在被验收的工作树（搬进证据目录，照收 VERIFIED）。负向用例五次依次是：带别的轮令牌的；体检退出码 2；没写体检；NOT_VERIFIED 加子目录里的 `must-real.txt`（照挂）；上一轮留在那里的 verdict 顶不了这一轮。正向快走块和负向块末尾的 `[ "$bad" = 0 ]` 通过才算过；失败时会打出错误计数并以非 0 收口。

## 容易看错的地方

- “记 INCONCLUSIVE”后面的原因才是这次验的依据（没带令牌、体检不是 0、没写体检），只看到 INCONCLUSIVE 不算分得清。
- 挂上的条件在 `_tmp/factory/holds/<分支名>`（合并前）和同目录的 `.release`（发版前）；一块跑完要再看一眼：逐条挂的地图行带“没走到的功能地图行：”前缀（改动碰到地图里列着的文件的，后面点着“改动碰到了 <文件>”），写着无关的只有一条“验收人判定无关的地图行（N 行）：…”，`must-real.txt` 的行原样。不兑现，`fac land` 不合合并前那类，`fac ready` 拦发版前那类。
- 证据一律写工作树 `_tmp/evidence/`（相对路径，不写主控机绝对路径）；本机、沙箱、远端、插件一样，拉回时带回，`fac accept` 收尾搬进证据目录。证据没拉回、拉回来了但没有这一轮的 verdict、verdict 轮次不对是三种结果。
- `--separate-git-dir` 仓（`.git` 是文件、指向外部 git 目录）下 `fulltest.project_root` 仍解析到真主工作树而不是 gitdir 上一级，所以验收收尾后看水位线的 `fac hook stop` 与 `fac health` 照常命中主工作树那份记录；这条由 `scripts/selfcheck/wakehook.sh` 23b 样本（真仓夹具）覆盖。
- #226 老界面仓（`.factory/design/`、`.factory/ui.tsv`、`.factory/ui-host.json` 三件都没有且未配 `FAC_UI_DESIGN`）`fac accept` 只打迁移提示、保留 `VERIFIED`，`uigate_land` 行为不变；只要命中三件之一就按严格闸判。
- 写“与本改动无关”前先过 `ctl check-skip`：`bash .agents/skills/verify-factory/ctl check-skip <factory 工作树> <verdict 文件> [基准提交]` 只读交叉核对——抽出 verdict「跳过的地图行：」段里标着“无关”的行，取行内点名的仓内相对路径（含 `./foo.txt` 和 `scripts/*.py` 这类通配）与任意扩展名裸文件名（按 basename 比对，`only.txt` 能命中 `sub/only.txt`）；行里写地图行名（如 `fac fulltest：…`）或地图文件名（如 `cli-health.md`）时，对照 `.agents/skills/verify-factory/features/README.md` 找到条目及 `features/<名>.md`，把地图页本身、地图行和说明正文点名的仓内脚本/文件一起核。对照 `git diff --name-only <基准>...HEAD`（缺省按 `.factory/config` 的 `FAC_BASE` 依次试 `origin/<FAC_BASE>`、`<FAC_BASE>`、`origin/beta`、`origin/main`、`beta`、`main`，取第一个存在基线与 HEAD 的 merge-base；无共同祖先或已在主线尖端回退 `HEAD^`，无父提交降级 `diff-tree --root`，工作区/索引/未跟踪的一并算进；输出写明本次范围和改动文件数）的改动文件列表；任一命中就点名冲突行、地图页和命中文件退 1，全不冲突退 0，“无”/空段直接退 0。命中了就把那条改成具体走法，别标无关。
