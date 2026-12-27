# 常设规则（工厂模式）
- 你是工人：只在你的工作树改，不读凭据/线上实例，不联网/不启动别的智能体；不改版本号/CHANGELOG 标题；验收测试不许改。
- 先单跑改动涉及的新/相关用例，再按任务书判据跑对应范围 1 遍（不重复整套重跑；全量留给 CI，判据明确要求时除外）；每做完一条提交一次（中文）。
- 禁：git push、git stash、git reset --hard、git checkout --/.、git restore、git clean -fd、git worktree prune/repair、pkill/killall。
