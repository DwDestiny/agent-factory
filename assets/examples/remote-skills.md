# 远程只读参考技能（本机白名单全局 Skill 脱敏同步）

> `scripts/skill_sync.py` 在远程 `push` 前把本机 `~/.claude/skills/` 里显式白名单的通用方法 Skill 拷进工作树 `_ref/skills/<技能>/`；
> 现有 `scripts/drivers/remote.sh` 的 `ref_ok` 会二次校验（不是软链接、真路径在项目根内、`sanitize.py scan --all` 无命中）并随只读参考目录带进远程沙箱。
> 只同步白名单，绝不整目录同步 `~/.claude/skills/`。

## 白名单配置

只在**本机**配置或环境变量里显式写，默认空、不启用（不写任何文件、不调用 git/sanitize、零额外开销）：

```ini
# ~/.config/factory/config（也认 FAC_HOME / XDG_CONFIG_HOME；环境变量优先）
FAC_REMOTE_SKILLS=ste-writing, expression-rules, development-rules, testing-rules
```

- 逗号、空格、顿号都算分隔；技能名不能带 `/`、`\`，不能以 `.` 开头。
- 任务书可选显式点名：行首写 `技能：` / `远程技能：` / `参考技能：` / `Skills:`，或正文出现白名单里的技能名；点名与白名单求交（点名的技能不在白名单就硬拒，不派工）；任务书没点名时同步白名单全部。
- 默认没设 `FAC_REMOTE_SKILLS` 时不启用。

## 同步落点与零脏树

- 源：本机 `~/.claude/skills/<技能>/`；目标：`<工作树>/_ref/skills/<技能>/`，软链接解引用拷入，文件只读（`0444`，可执行文件 `0555`）。
- 通过 `git -C <工作树> rev-parse --git-path info/exclude` 写 `_ref/` 排除规则（linked worktree 下 `.git` 是文件，不能直接拼 `.git/info/exclude`），同步后 `git status` 对 `_ref` 必须干净，否则撤回并拦截。
- 每次同步会清掉 `_ref/skills/` 下不在本次命中集合里的旧目录，避免白名单收紧后旧技能还跟着走。

## 硬安全边界

- 技能名硬拒：`lark-*`、`wecomcli-*`、`.*` 隐藏名、带路径记号的名称；任务书点名非白名单技能也硬拒（退出 2，不派工）。
- 文件硬过滤（不拷入）：`.*` 隐藏文件/目录、`.env*`、超过 256KB 的文件、任何二进制非文本文件。
- `references/` 文件含机器名：拦截并删除该技能目录；含其他仓库专属名：只跳过该文件（不拷入该文件，技能其余文件照常同步，不删整目录）。
- 软链接：真路径越出技能目录（源技能根也必须在 `~/.claude/skills` 内）、目标位置是软链接，一律拒绝；内部软链接解引用后是隐藏文件/目录或隐藏技能的不拷入，不让 `.env` 换个链接名混过去。
- 每个技能先拷入工作树 `_tmp/` 下的临时目录，直接导入同仓 `scripts/sanitize.py` 做封闭复扫（不读项目 `.factory/sanitize-allow`，逐行剥除 `fac-sanitize-ok` 标记，绝不放行同一行的真实密钥），并再核机器名/主机配置脱敏词（本机 `project-terms`、`places`/`hosts` 登记名与连接，短机器名也算；`$HOME/work` 里带 `.factory` 的仓名、主机名）；扫过才原子移入 `_ref/skills/`，半途中断不把 `.tmp` 带进 `_ref`。命中任意敏感词或机器名立即删除该目录并报错拦截，绝不放行。
- 同步失败时 `scripts/fac` 在远程 `push` 前中止，不启动工人；成功时在 `brief.run.md` 尾段追加一行提示，告诉工人看 `_ref/skills/<技能>/SKILL.md`。

## 手动检查

```bash
FAC_REMOTE_SKILLS='ste-writing' python3 scripts/skill_sync.py sync \
  --root . --wt _tmp/wt-example --brief _tmp/factory/example/brief.md
```

退出 0 是同步完成或未启用；退出 2 是被白名单/硬过滤/脱敏复扫拦下。离线回归在 `scripts/selfcheck/sched_b.sh`（`fac selfcheck --only sched_b`）。
