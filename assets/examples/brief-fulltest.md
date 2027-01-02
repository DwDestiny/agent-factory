角色：调研
类型：主活
资源：cpu=1 mem=2
时限：90 分钟
需要：{{UI_NEED}}
工作树：.
{{ENGINE_LINE}}

# 完整测试：{{VER}}（提交 {{SHA}}）

全量标记：FAC_INCR_ACCEPT=off（这是完整测试任务书，不按增量验收裁剪，功能地图全部走到）
待交付版本：{{VER}}
提交号（HEAD）：{{SHA}}
测试账户：{{ACCOUNT}}
必调项目验收 skill：{{SKILLS}}
验收档位：{{TIER}}
{{TIER_NOTE}}
远端沙箱里没有 `_tmp/factory/`（主清单不在）时，机器自检读工作树里的只读参考副本 `_ref/fulltest/must-walk.json`（主控生成清单时同步进来的，只认提交号对得上的那一份）；必走地图和机械断言照样机核。
必走清单（机器唯一真源，先读它）：`{{MUST_WALK_PATH}}`
命中的成品链路：
{{CHAINS}}
功能地图（L3 为全部，逐份走到；L1/L2 以 `{{MUST_WALK_PATH}}` 列出的必走地图为准）：
{{MAPS}}
机械断言（逐条实跑或在 verdict 写明实跑结果，不得跳过）：
{{ASSERTIONS}}
缺失兄弟仓提示：{{MISSING_PEERS_NOTE}}

## 这次要做什么
你是独立验收/测试工人，没写过这一版代码。只按项目验收 skill 和它下面的功能地图，用上面的专用测试账户走遍要交付版本的全流程，按下面四维逐项确认并留证。
- 只用测试账户和夹具/测试数据，不得使用生产账号、真实客户账号或线上真实数据。
- 先读上面那份项目验收 skill 的启动、体检、操作、证据、收尾；不自划范围，不跳过地图页。
- `{{MUST_WALK_PATH}}` 里的必走地图和机械断言不得跳过；跳过了，即使 verdict 首行写 `VERIFIED`，机器也会降级。
- 写 `_tmp/evidence/`：每场景留截图、录屏或命令加输出（口令密钥抹掉）；再写 `verdict`。

## 四类机械断言怎么留证
- `ui_hard`：关键界面元素真实可见、可点，空态/错态/加载态核对，留截图或录屏。
- `e2e_flow`：按真实用户路径从入口走到结果，记录每一步命令/操作与结果。
- `cli_exec`：逐条实跑命令，记录命令、退出码和输出末尾；退出码非 0 不得写成过。
- `restart_persist`：重启或重新进入后数据、配置和状态仍在，留前后对照证据。
断言可以写对应证据文件（文件名带 `ui_hard`/`e2e_flow`/`cli_exec`/`restart_persist` 或断言名），也可以在 verdict 里逐类写明“过/已实跑 + 结果”。两类都没有就算漏验。
- 文件名带 `ui_hard`/`e2e_flow`/`cli_exec`/`restart_persist`（或必走断言名）的文本证据按同名全量 fail-closed 机核，只放正向通过记录；验证非法输入、非 0 退出码等负向用例（归「好用」维）与浏览器诊断 `stderr` 请另存非断言前缀文件（如 `neg-cases.log`、`chrome-stderr.log`），或包装断言后只输出 `[PASS] ... EXIT=0`。
- 断言头声明的 verdict 行仍按严格默认拒绝核验；原始证据正文仅做闭合白名单窄清洗（CSS 布局/排版属性 0 值、真实 HTML 开标签内属性等），直接复用同一套否定与零通过判定；Chromium D-Bus 固定噪音按闭合全行放行；工具前缀退出码 0 只认闭合安全工具白名单（如 CHROME_EXIT=0/CLI_EXIT=0/APP_RC=0/UNITTEST_EXIT=0/PYTEST_RC=0），显式失败、未执行、零通过记录仍逐行拦截（同名多份全量 fail-closed，无法用 verdict 救回）。

## 四维必验清单（每维一行，必须明确写“过”或“不过”，并附简要证据/说明）
- 能通：过/不过 + 简要证据（主流程从头到尾走通，入口和关键操作都能到）
- 能用：过/不过 + 简要证据（按真实场景把功能真正办成，数据/副作用正确）
- 好用：过/不过 + 简要证据（提示、错误处理、边界和手滑用法是否顺手，不迷路）
- 好看：过/不过 + 简要证据（{{UI_NOTE}}）

## verdict 写法（机器核）
第一行只写 `VERIFIED`、`NOT_VERIFIED` 或 `INCONCLUSIVE`；后面一行一字段：
```
VERIFIED
轮次：<照抄任务书头部/动态段 fac 写的“轮次：r...”那一行，跑 fac run 后在本任务书 brief.run.md 的「这一轮的身份」里>
体检：0
测试账户：<实际使用的测试账户>
能通：过 + 证据/说明
能用：过 + 证据/说明
好用：过 + 证据/说明
好看：过 + 证据/说明
跳过的地图行：无
ui_hard：过 + 证据/实跑结果
e2e_flow：过 + 证据/实跑结果
cli_exec：过 + 命令与退出码
restart_persist：过 + 前后对照
```
四维缺任何一维或任一维写“不过”，即使首行写了 VERIFIED 也会被降级；体检退出码必须是 0；轮次必须匹配这一轮；至少留一份非空证据（verdict、load.txt、must-real.txt 不算证据）。有界面项目（非 FAC_UI=no/off/false/0）必须写清 `测试账户：<实际使用的测试账户>`，空值或 `<...>` 占位不算有效账户。
确实没走到的地图行写在 `跳过的地图行：` 后面，一行一条；但 `{{MUST_WALK_PATH}}` 里的必走地图一写跳过就降级。缺兄弟仓本地目录时，把要真机/对应仓复验的事项逐行写进 `_tmp/evidence/must-real.txt`，不得静默漏验。

## 成品体验对抗验收（环节 3）
体验标准与 JSON schema 用 `fac ui ux schema` 查（任意业务项目可直接运行）。
{{UX_ACCEPTANCE_NOTE}}

## 证据和落盘分工（远程执行也不丢记录）
- 工人一律把 `verdict` 和全部证据写进工作树 `_tmp/evidence/`（远程 pull 会完整带回）；不写别处，也不在远程临时目录写 `_tmp/factory/fulltest.tsv`。
- 工人本地只跑 `fac fulltest check _tmp/evidence --round <令牌>` 自检（不加 `--record`，不依赖在远程写台账）。在远端沙箱照这条原命令跑就行：没带 `--must-walk` 时机器自动核对工作树只读参考副本 `_ref/fulltest/must-walk.json`（提交号对得上才用）；也可以附 `--must-walk _tmp/factory/fulltest/must-walk.json`，这样参考副本被删、被换成别的提交或软链接也拦。
- 由主控在主检出拿到回传证据目录后运行 `fac fulltest check <证据目录> --round <令牌> --account <账号> --ver <版本> --engine <引擎> --record` 落盘 `_tmp/factory/fulltest.tsv`；本机主检出直接运行 `--record` 同样经 common-dir 落入同一台账。

## 照样要能用的
没有收紧
