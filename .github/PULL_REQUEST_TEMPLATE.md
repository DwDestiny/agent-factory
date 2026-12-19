## What changed / 改了什么

<!-- Explain what changed and why. Keep it short and factual. 简明写清改了什么、为什么。 -->

-

## Local verification / 本地验证

<!-- Run the checks that cover your change, and list the commands here. 跑与改动相关的检查，并贴出命令。 -->

- [ ] `fac selfcheck --only <节>` passes (`fac selfcheck --list` shows section names) / 只跑改动那一节通过
- [ ] `python3 scripts/portability.py` exits 0
- [ ] `python3 scripts/orphans.py .` exits 0

## Safety / 安全确认

- [ ] No credentials, API keys, private machine names, or internal project names are included. / 未包含凭据、私有机器名或内部项目名

## Documentation / 文档

- [ ] If documentation changed, the Chinese and English versions are in sync (for example `README.md` and `README.en.md`, or the current bilingual pair). / 若改了文档，已同步中英文
- [ ] Not a documentation change / 未改文档
