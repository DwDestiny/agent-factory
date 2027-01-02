# git-guard 沙箱与 brief-check 硬拦截

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 沙箱命令行 × `git-guard.sh` 与引擎 shim 硬拦禁用 git 命令、恢复已删跟踪文件 | 本文件覆盖 |
| 项目入队 × `.factory/brief-check.sh` 在 `fac add` 前硬检查任务书 | 本文件覆盖 |
| 任务书解析 × `parse_brief` 拦空话判据、缺 `材料：` 行、无理由点名警告 | 本文件覆盖 |
| 发版前体验清单 × `fac trial` 的 `trial_ancestors`：T01（`c3a8aa70`）核验 `## 这版修` 中紧跟 `提交`/`commit`（允许空白、冒号、反引号）的 7 位及以上十六进制提交号，含 `提交 deadbeef`、`commit abcdefa`、`commit: deadbeef` 这类纯字母串；仅英文 `commit` 后纯空白隔开的 `acceded`/`deceded`/`defaced`/`effaced`/`faceted` 豁免 | `scripts/selfcheck/gates2c.sh` 覆盖 |
| 自动返工护栏②/④ × T04（`c3a8aa70`）与 `67eedbb0`：`_in_territory` 先经 `_has_dotdot` 拒绝含 `..` 段的路径穿越并保留 `.factory/`/`.agents/` 前导点；`TEST_SKIP_RE` 放行独立全大写状态字 `SKIP` 与 `skipped`/`skip_check`/`skip_reason` 键名，仍严拦真实 skip/xfail 标记 | `scripts/selfcheck/gates_hard.sh`、`scripts/selfcheck/pump_b.sh` 覆盖 |
| 判据规则同源 × `scripts/forms.py` 与 `.factory/brief-check.sh`：判据节别名（`## 判据`/`## 完成判据`/`## 验收判据`/`## 完成/验收判据` 与 `## 验收标准`/`## 完成标准`/`## 交付标准`，带冒号/括号都认）、`→` 两侧 0 个或多个空白、空判据节必拒 | 本文件覆盖 |
| 验收 skill 结构 × `scripts/verify-check.sh` 拦绝对路径软链接、缺节、目录链接不存在 | 本文件覆盖 |
| 真沙箱资源限制（cgroup/bwrap）与真远程机器上的 shim | 替身盖不住，要真机复验 |

## 怎么到这里

工人启动脚本（`scripts/engines/engine-lib.sh`）在沙箱 PATH 前面放 `git` / `pkill` / `killall` 的 shim，`scripts/engines/git-guard.sh` 解析参数后在真正调用 git 前拦下危险命令；项目可以在自己的 `.factory/brief-check.sh` 里加入队前的项目专属硬检查，由 `fac add` 入队前调用（`queue_add`），泵扫队列不调用。`scripts/verify-check.sh <verify-skill目录>` 做验收 skill 的结构体检。

## 怎么操作

直接对着真命令和真 git 核行为（不只 grep 文案）：

```bash
[ -n "${FACTORY_ROOT:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
# 拦下：退 2 且说明替代做法；放行：原样转给真 git，退出码原样
bash "$FACTORY_ROOT/scripts/engines/git-guard.sh" --real "$(command -v git)" git push
bash "$FACTORY_ROOT/scripts/engines/git-guard.sh" --real "$(command -v git)" git status --short
# 任务书硬检查：缺箭头/依赖作者报告/两点 diff 的判据被拒，写清第几行
printf '%s\n' "角色：作者" "资源：cpu=1 mem=1" "## 判据" "- A1 验证通过" > "$VF_EV/bad.md"
bash "$FACTORY_ROOT/.factory/brief-check.sh" "$VF_EV/bad.md" 作者 作者   # 退出 2，打印原因
# 别名节 + 箭头紧贴：## 验收标准 下 - A1 [测试] true→退出 0 照常放行；空判据节退 2
printf '%s\n' "角色：作者" "资源：cpu=1 mem=1" "## 验收标准" "- A1 [测试] true→退出 0" > "$VF_EV/alias-ok.md"
bash "$FACTORY_ROOT/.factory/brief-check.sh" "$VF_EV/alias-ok.md" 作者 作者   # 退出 0
printf '%s\n' "角色：作者" "资源：cpu=1 mem=1" "## 验收标准" "- 一切正常" > "$VF_EV/alias-empty.md"
bash "$FACTORY_ROOT/.factory/brief-check.sh" "$VF_EV/alias-empty.md" 作者 作者   # 退出 2，报空判据
# 验收 skill 结构体检
bash "$FACTORY_ROOT/scripts/verify-check.sh" "$FACTORY_ROOT/.agents/skills/verify-factory"
```

完整回归：`./fac selfcheck --only gates_hard`（git-guard 对真 git、拦下后改动真没被丢、brief-check 与任务书材料/判据硬拦、verify-check 正反样本）与 `./fac selfcheck --only forms`（`scripts/forms.py` 判据别名节、箭头空格容错、空判据/非法验法必报）；`--only` 节名检查在 `./fac selfcheck --only pstep_b`；慢节估时提醒由 `./fac selfcheck --only cli_health` 按 `common.sh` 分片表实时估时核对（不写死秒数）；`brief-check.sh` 巡园新条的夹具在 `./fac selfcheck --only projloop`：第 13 组 origin diff、第 15–21 组新115/新113/新97/新68（祖先链、链接与连写提交号、围栏只跳过程序代码块、无判据节也照查）、第 22 组新118（恒退 0 判据，含反引号/单双引号/全角引号/圆括号/花括号整段包裹、bash/sh -c 内复合段、前后散文、timeout/nice/绝对路径、`$(...)` 非断言、管道末端非断言、同义词正反回归，以及第 5 轮 F1/F2 的 `bash -c`/`eval` 转义引号载荷、载荷外剩余正文、未闭合引号兜底、`(( ... ))` 算术断言与 `${S:-}`/`${#S}` 参数展开放行/拦截矩阵）。负向核对：去掉别名节、把 `A→B` 改回要求两侧空格、去掉空判据拦截或 `--only` 节名核验时对应断言变红。

发版前体验门禁的回归按落点跑：`scripts/fac` 的 `skill_links_check` 目录级 fail-closed（有 `.agents/skills/*` 时 `.claude/skills`/`.agent/skills` 缺失、断链、指向仓外绝对软链都退 1，合法相对软链放行）在 `./fac selfcheck --only gates_hard`；`scripts/fulltest.py` 的 `line_proves_pass` 严格否定与 ANSI 清洗（先剥颜色码，再拦无冒号 `exit code 1`、同行 `NOT_VERIFIED`/`INCONCLUSIVE`/`BLOCKED`/`判不了`、`not passed`、`0/10 tests passed`、前导零 `00 passed` 与整词 `zero passed`）与验收 F2 的零通过按数值认在 `./fac selfcheck --only gates2c`；`scripts/pump_rework.py` 五道自动返工护栏（空/半坏 `plan` fail-closed、正文「阻断」、伪造 `fail_signature`、整份文件逐行识别改写的 `assert (...)` 与早退 `return`、词界 `skip`）与验收 F1 在 `./fac selfcheck --only dloop`；`fac repo <dir>`/`fac agents` 的绝对路径提示与「0 家，不足两家」在 `./fac selfcheck --only cli_health`。

估时核对注意事项：`gates2c.sh` 这类合并续节实测耗时远高于分片表旧估时，`brief-check` 的「时限 ≥ 2× 估时」与「估时 ≥240 秒提醒」都按 `scripts/selfcheck/common.sh` 里的数字算，估时偏低时入队检查放行、验收 A1 却整节跑到超时。新增或扩写自检节先实测耗时，再同步校准 `common.sh` 的估时；验收 A1 写整节前先单跑新用例，整节只跑 1 遍。

## 容易看错的地方

- T01（`c3a8aa70`）的祖先链核验只扫 `## 这版修`：`提交`/`commit` 后面允许空白、冒号、反引号，7 位及以上十六进制串哪怕纯字母也照核；`commit acceded` 这类英文散文只在 `commit` 后纯空白、且词在 5 个白名单里才豁免，`commit: acceded`、中文 `提交 acceded`、`commit abcdefa` 都不豁免。不在 git 仓库里没处核不拦；点到名的提交不存在、不在 HEAD 祖先链或核验没跑成都算没过。回归在 `scripts/selfcheck/gates2c.sh`。
- T04（`c3a8aa70`）与 `67eedbb0` 的自动返工护栏：`_in_territory` 先问 `_has_dotdot`，`.github/../src/secret.py`、反斜杠写法、折叠前带 `..` 段的路径一律不算在地盘里；`_norm_rel_path` 只剥字面 `./` 与前导 `/`，不剥 `.factory/`/`.agents/`/`.github/` 的前导点。护栏④ `TEST_SKIP_RE` 放行独立全大写状态字 `SKIP` 和 `skipped`/`skip_check`/`skip_reason` 键名，仍拦 `pytest.skip`、`t.Skip`/`t.SkipNow`/`t.Skipf`、`@skip`、`skipif`/`skipUnless`/`skipTest`、`describe.skipIf`/`it.skipEach`、`importorskip`、`xfail`。回归分别在 `scripts/selfcheck/gates_hard.sh`、`scripts/selfcheck/pump_b.sh`。
- `git-guard.sh` 按真 git 的选项解析来判断 `-f` 和分支名：`-lf`、`-qlf`、`-tf` 里的 `f` 也是强制，`-b` / `-c` / `-C` 后面才是分支名；别只按字面参数列表写测试。
- 拦截默认算拦：`git checkout -- <文件>`、`git checkout <文件>`、`git restore`、`git clean -fd`、`git worktree prune/repair`、`pkill`、`killall` 都拦，放行的命令退出码必须和真命令一致。
- `.factory/brief-check.sh` 只在该项目里存在时才跑；不存在或有但没有 `+x` 时行为按 `fac add` 的提示来，不能悄悄当通过。检查带超时 `FAC_BRIEF_CHECK_TMO`，超时要透出。
- 判据节标题不只 `## 判据`：`## 完成判据`、`## 验收判据`、`## 完成/验收判据`（可带冒号/括号/说明后缀）以及 `## 验收标准`、`## 完成标准`、`## 交付标准` 都按判据节扫；只扫到下一个 `^## ` 标题为止，围栏代码块里的示例不算判据，也不报 `## 作者报告`/`## 作者交付摘要` 摘录里的 A1 行。
- `→` 两侧允许 0 个或多个水平空白（`A1 [测试] 做法→期望`、中文标点紧贴都认）；`->` 不算箭头；空做法（`→` 前没写怎么做）、空期望（`→` 后没写看到什么）、非法 `[验法]` 与缺箭头都会报。旧文案“`→` 两侧须留空格”已作废，不要再按它改任务书。
- 含判据节却没有任何一条有效 `- A<数字> [测试|接口|界面|实机|人看] ... → ...` 判据行（空判据，包含空标题或只写空话/空行）时，入队预检报错并拦下（`brief-check.sh` 退 2）；`scripts/forms.py` 对节内有实质条目却零条有效判据同样记 `parse_errors` 并拒收 `form submit PASS`。没有判据节的旧简短任务书照旧放行。`作者报告` 出现在判据节仍算依赖作者报告而被拒，出现在节外摘要里不算。
- 只读 `verify-check.sh` 的结构检查不能替代真跑；验收 skill 的节写空、功能地图目录里没链接到某个页、链接指向不存在的文件都会红。
- `.factory/brief-check.sh` 预警/硬检清单（巡园新26/新27/新92/新96/新97/新113/新115/新118）：地盘触及写共享目录的核心脚本（`scripts/pump.py`、`scripts/quota.py`、`scripts/fulltest.py`、`scripts/engines/`、`scripts/proto_store.py`）时，正文必须写清谁还扫/消费方/读取方与兼容同口径，否则提醒（新96）；判据点名估时 ≥240 秒的自检节只提醒先单跑新用例、整节只跑 1 遍（新27）；拆活硬闸上限必须与 `scripts/flow.py` 的 `DEFAULT_SPLIT_MAX_LINES`（当前 600）一致，写旧值（如 800）提醒（新92）；脚本 CLI 形态校验拦截 `portability.py a.sh b.sh`、把文件当仓库根、裸调 `orphans`/`boundary`/`repo-check`/`partition.py` 等错写（新92）；主桶（`SKILL.md` + `references/` + `assets/templates/`，38,000 B）与 `plan` 桶（`references/plan/` + `assets/templates/plan/`，16,000 B）余量 < 500 B 时只往 stderr 提醒不拦（新26）；发版/体验文档活（地盘含 `CHANGELOG.md` 或 `.factory/trial/`）正文（围栏代码块外）写了「提交 <sha>」「commit <sha>」或链接 `…/commit/<sha>` 时，每个提交都要在目标工作树 HEAD 祖先链里（`git merge-base --is-ancestor`），没合入、不存在、核验没跑成都退 2 硬拦（新115）；主桶余量提醒写明当前字节数与余量并指路先做零信息损失精简（新113）；地盘点名自检节脚本（`scripts/selfcheck/<节>.sh`，通配、整目录也算）只提醒：先实测耗时再校准 `common.sh` 分片表估时（新97）；`[测试]`/`[接口]` 判据的新118 闸门只看目标命令与真断言闭环，不看期望文案词表（详见下文「新118 边界与已知取舍」）：无断言的 `git status` 与无 `--exit-code`/`--quiet` 的任意 `git diff`（裸 diff、`--name-only`/`--stat`/`--summary`/`--patch-with-stat` 等都算）一律退 2 并指路；直接/间接 `git`（`/usr/bin/git`、`$(command -v git)`、反引号 `command -v git`、`${GIT:-git}`、`$GIT`）及段首无断言 `python3 -c` 列表调用、反引号/引号/括号/散文包裹、`bash -c`/`eval` 载荷按词法能还原的范围覆盖。只有真断言才放行：`test`/`[`/`[[` 包 `$(...)`、`python3` 含 `assert`/`sys.exit`/`raise` 或执行 `.py`、管道末段为 `grep`/`rg`（含 `egrep`/`fgrep`）或带明确非 0 退出语的 `jq -e`/`jq --exit-status`、`awk ... exit`、`python3 ... assert`、`perl`/`node`/`ruby ... exit|die|assert|throw|process.exit`；裸 `| test`/`| [` 不算断言（不读 stdin）。发版活（地盘含 `CHANGELOG.md`）正文反引号里点名的 `scripts/*.sh|py`、`.agents/skills/…` 路径必须真实存在或在 地盘： 里（新68）。新68/新115/新113 看的是正文和地盘、不是判据，任务书没有判据节也照查；主桶/`plan` 桶分类统一走 `_territory_buckets(territory)`，`references/plan`、`references/plan/...`、`references/plan*`、`assets/templates/plan*` 与纯目录 `references/`/`assets/templates/`（同时触及两桶）按同一口径判定。

## 闸门类改动的绕法核对清单

改 `brief-check.sh` 这类靠文字匹配的闸门时，历史返工几乎都是「只拦了报出来的那一种写法」。动手前逐项列出正反写法，每项都要有夹具：

- 围栏代码块：只跳过程序/命令语言的围栏（`sh`/`bash`/`python`/`json`…，语言标签不分大小写，```BASH 也算）；`markdown`、无语言标签、不认识的标签一律当正文照查，查不出算拦。
- 大小写：`Commit`/`COMMIT`、链接 `/COMMIT/` 同样核；提交号提取不分大小写。
- 复数/多值连写：`commits <a> <b>` 后面用空白、逗号、顿号、`and`/`&`、反引号连写的提交号逐个核，遇到别的文本就停；没有「提交/commit」前缀的裸词不碰。
- 链接写法：`…/commit/<sha>` 也算点名提交，别只认「提交 <sha>」。
- 无判据节：新68/新115/新113 看正文和地盘，任务书没有「## 判据」节也照查，别再包回 `if crit_body:` 里；新118 只看 `[测试]`/`[接口]` 判据行（`forms.py` 的 `CHECK_KINDS`，两种都走 `form check` 机器核退出码）。
- 日期样式：提交号跟在日期后面（`2026-12-13 提交 <sha>`）照样核得到；只写日期不写提交号的核不了，文档里别拿日期代替提交号。
- 无断言恒退 0 命令：`git status`、没带 `--exit-code`/`--quiet` 的任意 `git diff`（裸 diff、`--name-only`/`--stat`/`--summary`/`--patch-with-stat` 等；`--exit-code` 后接管道退出码被吞也算）脏树、越界也退 0，`form check` 会机械判 PASS；与期望文案无关一律拦，判据要写成真断言（`test -z "$(…)"`、`if [ -n "$(…)" ]; then …; exit 1; fi`、先存变量再 `[ -z "$S" ]`、`python3 -c "... assert ..."`、管道 `grep -q`/`cmp`）。
- 间接调用与 Python 列表：`$(command -v git)` / 反引号 `command -v git`、`${GIT:-git}` / `$GIT` 后跟 `status` 或 `diff` 同样算目标命令；段首 `python3 -c` 里以 `['git', 'status', ...]` 或 `['git', 'diff', '--name-only', ...]` 列表形式调 git 且不含 `assert`/`sys.exit`/`raise`、不执行 `.py`，也按无断言恒退 0 拦下；带 `assert`/`sys.exit`/`raise` 的照常放行。
- 引号与嵌套：按顶层 `&&`/`||`/`;`/`；` 切段时引号（含全角引号）、`$(...)` 里的分隔符不算；整段成对包裹（反引号/单双引号/圆括号/花括号）先递归剥壳、剥完再拆段，`bash -c "…"`（含 `-x`/`-eu` 等任意标志组合）与 `eval` 拆开按里面的载荷递归拆段看。载荷按真实引号语义读出（双引号里 `\"` 只转义引号、不截断载荷：`bash -c "echo \"==\" && git status --short"` 里的 `git status --short` 照样扫到；`cd \"$D\" && git status --short`、`eval "echo \"ok\"; git status --short"` 同理），未闭合引号不吞原段、回落整段扫描；载荷外剩下的文本（如 `bash -c "ok" $(git status --short)`）也照扫。带管道的段交给管道末端断言，末端不在真断言白名单（`grep`/`rg`/`cmp`、带 `-e`/`--exit-status` 的 `jq`、含 `assert`/`sys.exit`/`raise`/`.py` 的 `python3`、含显式非 0 退出的 `awk`/`perl`/`node`/`ruby`——裸 `exit`、`exit 0`、`exit(0)`、`exit if 0` 不算）就拦。
- 目标命令位置：`git` 不必在段首，前后带散文（`跑 \`git status --short\` 看输出`、`运行 git status --short 并确认无输出`）、外层包装（`timeout 5`、`nice -n 5`）、绝对路径 `/usr/bin/git`、全局选项（`-C`/`-c`/`--git-dir`/`--work-tree`）都照样认；`$(...)` 只有被 `test`/`[`/`[[` 当作断言动词（允许 `if`/`elif`、`!` 前导与「跑/运行/执行」散文）、或整段存进变量且同层后续段有断言 `$VAR` 的真断言、或由 `python3` 的 `assert`/`sys.exit`/`raise` 兜住才算真断言，裸 `echo`/`printf`/`cat <<<` 包住的命令替换不算。

## 新118 边界与已知取舍

新118 扫 `[测试]` 与 `[接口]` 两种判据行（`scripts/forms.py` 的 `CHECK_KINDS`：这两种都走 `form check` 机器核退出码；`[界面]`/`[实机]`/`[人看]` 是人看，不拦），覆盖箭头左侧（做法）里无断言的 `git status` 与无 `--exit-code`/`--quiet` 的任意 `git diff`：

- 拦什么：裸 `git status` 一律拦。任何不带有效 `--exit-code`/`--quiet` 的 `git diff`——裸 `git diff <范围>`、`--name-only`/`--name-status`/`--stat`/`--numstat`/`--shortstat`/`--raw`/`--dirstat`/`--summary`/`--patch-with-stat`/`--patch-with-raw`——没命中真断言白名单就与 `git status` 同口径退 2，不再列举展示选项子集，也不看期望文案。`git diff` 参数按切词顺序扫描，遇 `--` 立即停止（之后是 pathspec，不再认任何选项）；`--exit-code`/`--quiet` 置有效，`--no-exit-code`/`--no-quiet` 按出现顺序取反（如 `git diff --exit-code --no-exit-code`、`git diff -- --exit-code` 都不算有效）。带有效 `--exit-code`/`--quiet` 但后面又接了管道（`git diff --exit-code … | cat`，退出码被管道吞掉）同样拦。
- 约定形状硬拦：无断言命令段里出现 `git -c`/`--config-env`/`GIT_CONFIG*` 环境变量或 `git config ... alias.*` 写入别名，一律退 2 并指路；唯一窄豁免是全部 `-c` 都只写字面 `core.quotepath=false`（不含其它 `-c`、`--config-env`、`GIT_CONFIG*`），且执行的既不是 `status`，也不是不带有效 `--exit-code`/`--quiet` 的 `diff`。
- 写法覆盖：反引号/单双引号/全角引号/圆括号/花括号整段包裹、前后带散文、`bash -c`/`sh -c`/`zsh -c`/`eval` 载荷递归拆段、`/usr/bin/git` 等绝对路径与全局选项、`$(command -v git)` / 反引号 `command -v git`、`${GIT:-git}` / `$GIT` 后跟 `status` 或 `diff`，以及段首无断言 `python3 -c` 的列表调用（`['git', 'status', ...]`、`['git', 'diff', '--name-only', ...]`）。列表里的选项带引号和逗号（`['git','diff','--name-only',…]`、`[\"git\", \"diff\", \"--name-only\", …]`）照样认；列表里的 `diff` 选项同样按 `--` 终点与 `--no-exit-code`/`--no-quiet` 顺序扫描，带有效 `--exit-code`/`--quiet` 的与直接写同样放行。`git difftool`、`git diff-tree` 不是 `git diff`，不在此闸门内。
- 真断言闭环白名单（命中才放行）：
  - `test`/`[`/`[[` 包 `$(...)`，允许 `if`/`elif`、`!` 与散文「跑/运行/执行」前导：`test -z "$(git status --short)"`、`[ -z "$(git status --porcelain)" ]`、`if [ -n "$(git status --short)" ]; then echo dirty; exit 1; fi`、`! [ -n "$(git status --short)" ]`、`跑 test -z "$(git status --short)"`。`if` 后面直接跟 `git status`（`if git status --short; then …; fi`）不是断言，照拦。
  - `(( ... ))` 算术断言：`(( $(git status --short | wc -l) == 0 ))`、`((! $(git status --short | wc -l)))`、先存变量再 `(( S == 0 ))` 放行（`((` 作为断言动词，外层剥壳时不把 `((` 当圆括号壳剥坏）；`((git status --short))`（命令被当成算术表达式里的裸调用）、`(( 1 )) && git status --short`（算术段恒真，后面的裸 `git status` 照拦）退 2。
  - 同行先存变量再断言：整段就是 `VAR="$(…)"`/`VAR=$(…)`（可带 `local`/`export`/`declare`/`readonly`），且同一层后续段里有引用 `$VAR`/`${VAR}` 的真断言：`S="$(git status --short)"; [ -z "$S" ]`、`S="$(git status --short)" && test -z "$S"`、`F="$(git diff --name-only <sha>..HEAD)" && [ "$F" = <路径> ]`、`S="$(git status --porcelain)"; printf '%s' "$S" | grep -qx ""`。参数展开引用 `$VAR`/`${VAR}` 也认 `${S:-}`、`${#S}`、`${!S}` 等写法（`[ -z "${S:-}" ]`、`[ "${#S}" -eq 0 ]` 放行；断言的是别的变量 `[ -z "${S2:-}" ]` 仍拦）。后续段只有 `echo "$S"` 展示、或断言的是别的变量（`[ -z "$T" ]`），仍拦。
  - `python3`/`python` 含 `assert`/`sys.exit`/`raise` 或执行 `.py`。
  - 管道末段：`grep`/`egrep`/`fgrep`/`rg`/`cmp`（如 `git status --porcelain | cmp - /dev/null`）；`jq` 带 `-e`/`--exit-status`；`python3` 含 `assert`/`sys.exit`/`raise` 或 `.py`；`awk`/`perl`/`node`/`ruby` 要有显式非 0 退出——`exit 1`、`exit(1)`、`exit NR`、`exit $x`、`die`、`throw`、`process.exit(1)`、`assert`。裸 `exit`、`exit 0`、`exit(0)`、`process.exit(0)`、语句修饰式 `exit if 0` 都退 0，不算：`| awk 'END{exit}'`、`| perl -ne 'exit if 0'` 退 2，`| awk 'END{if(NR>0) exit 1}'` 放行。
  - 裸管道末 `test`/`[`/`[[` 不读 stdin，不算断言。不在管道里的 `git diff --exit-code`/`--quiet` 放行；`[界面]`/`[实机]`/`[人看]` 不放此闸门。
- 已知静态边界（不覆盖，别指望它兜底）：
  - 只扫箭头左侧（做法），不扫箭头右侧（期望文案）；不覆盖 `git show`/`git log`/`git ls-files` 等其它只读 git 命令；`git diff --check` 不在 `--exit-code`/`--quiet` 白名单里，会按普通 `git diff` 拦。
  - 当前覆盖（v0.18.0 T15 收口）：词法归一化与 Python AST 常量折叠（`1734a32a`）覆盖引号拆词、空引号、空命令替换、`echo`/`printf` 命令替换、反斜杠转义、变量间接与 Python 字符串常量拼接；无断言 `git -c`/`--config-env`/`GIT_CONFIG*`/`git config alias.*` 按约定形状直拦（仅豁免 `-c core.quotepath=false`）；`git diff` 识别 `--` 选项终点与 `--no-exit-code`/`--no-quiet` 取反；`ux.py` 子命令按 POSIX 引号上下文脱壳（未引用上下文反斜杠还原下一字符、单引号内全字面保留、双引号内只脱 `"`/`\`/`$`/`` ` ``）。
  - 诚实设计边界：新118 是面向主控/作者的**入队书写规范检查**（防误写恒退 0 的 `git status`/`git diff` 判据），**不是** Turing-complete shell/Python 解释器或恶意对抗沙箱；刻意使用复杂壳层控制流（`for`/`shift`/函数/数组/`xargs`/`bash -c` 位置参数）或非常规 Python 进程调用封装（`os.posix_spawn`/`pty`/`ctypes` 等）绕过属于入队静态检查的已知显式边界，由 `form check`、独立跨家验收与沙箱 `git-guard.sh` 分层防守。
  - 逐段判定，不判「整条的退出码会不会被末尾的展示命令盖掉」：`test -z "$S"; echo ok`、`S="$(git status --short)"; [ -z "$S" ]; echo ok` 过了闸门，实际仍恒退 0。
  - `if [ -n "$S" ]; then git diff; exit 1; fi` 里 `then` 分支的裸 `git diff` 照拦；先存进变量再 `echo "$S"`。
  - 白名单是词法级守卫，不是 shell/Python 运行时语义证明器：不分析 `assert True` 这类恒真断言，不分析 `printf 'git status'` 这类嵌套字面量——写进 `[测试]` 字面参数里的裸 `git status` 串会被当成目标命令拦下，造夹具时写进脚本或用变量拼。
- 拦下指路：`git status` 改写为 `test -z "$(git status --short)"` 或 `python3 -c "... assert ..."`；`git diff --name-only`/`--stat` 改用能证明「仅限」的写法，如 `python3 -c "... assert set(files) <= {...}"`，或 `[ "$(git diff --name-only <sha>..HEAD | wc -l)" = 1 ] && git diff --name-only <sha>..HEAD | grep -qx <路径>`（单条 `| grep -qx` 只证含有、不证仅限）；只核有没有差异就加 `--exit-code`。

## v0.18.0 同步（brief-check 已落地）

- **新118 词法归一化与 Python AST 常量折叠**：`n118_lex_normalize` 还原引号拆词/空引号/空命令替换/反斜杠转义/变量间接/`echo|printf` 命令替换/参数缺省展开；`n118_py_fold_str` 静态折叠 Python 字符串常量拼接（`"g" + "it" → "git"`）。
- **新97 多节求和硬拦**：单条判据串 ≥3 节，或 ≥2 节且估时和 >300s，硬拦退 2。
- **新117 符号/常量缺省值核对**：`scripts/<rel>.py::<标识符>` 符号存在性核对；常量缺省值（`scripts/pump.py` `CI_WAIT_S`/`FAC_CI_WAIT_S`、`scripts/pump_rework.py` `DEFAULT_AUTO_REWORK`/`FAC_AUTO_REWORK`、`scripts/flow.py` `DEFAULT_SPLIT_MAX_LINES`/`FAC_SPLIT_MAX_LINES`、`DEFAULT_SPLIT_MAX_SCOPES`/`FAC_SPLIT_MAX_SCOPES`）缺省值与源码实值比对。
- **ux.py 子命令实证硬拦**：任务书正文/判据里出现 `scripts/ui/ux.py <子命令>` 或 `fac ui ux <子命令>`，且子命令不是 `-h`/`--help` 或占位符 `<...>` 时，按 POSIX 引号上下文脱壳（`_ux_unquote`：未引用上下文反斜杠还原下一字符、单引号内全字面保留、双引号内只脱 `"`/`\`/`$`/`` ` ``），再对照 `scripts/ui/ux.py` 真实子命令集（`check`、`digest`、`validate-trace`、`init-trace`、`schema`）；命中不存在的子命令（如历史误写的 `trace`/`score`/`evaluate_review`，以及引号内保留反斜杠的 `'ch\eck'`/`"ch\eck"`）直接报错退 2 并列出合法子命令。
- **新118 T15 约定形状收口**：无断言命令段里的 `git -c`/`--config-env`/`GIT_CONFIG*`/`git config alias.*` 一律退 2（仅豁免全部 `-c` 为 `core.quotepath=false` 且不是 `status`、也不是缺有效 `--exit-code`/`--quiet` 的 `diff`）；`n118_diff_has_exit_flag` 顺序扫描 `git diff` 参数到 `--` 为止，并按出现顺序处理 `--exit-code`/`--no-exit-code`、`--quiet`/`--no-quiet`。
