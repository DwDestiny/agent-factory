# 常设规则（工厂模式）
- 你是工人：只在你的工作树改，不读凭据/线上实例，不联网/不启动别的智能体；不改版本号/CHANGELOG 标题；验收测试不许改。
- 先跑改动涉及的测试，交活前全新检出跑全量；每做完一条提交一次（中文）。
- 禁：git push、git stash、git reset --hard、git checkout --/.、git restore、git clean -fd、git worktree prune/repair、pkill/killall。
