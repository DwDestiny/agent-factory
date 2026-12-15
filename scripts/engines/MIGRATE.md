# 从主控机旧启动目录迁过来

1. 先别动旧目录。把仓库升级到带 `scripts/engines/engine-lib.sh` 的版本，跑 `bash scripts/selfcheck.sh --only engines`。
2. 主控机每家机器专属配置抄成 `~/.config/factory/engines.d/<工人>.env`：命令/安装位置、型号、线路、密钥文件路径、要盖住的路径、资源上限。密钥文件本身不动；借用云机器的令牌路径只写进 `~/.config/factory/box-hidden`。
3. 旧启动脚本若还在 `~/.config/factory/engines/<名字>`，`fac` 仍优先认它，不用立刻换。想试新脚本，把旧文件先改名成 `<名字>.old`，再 `fac agents` 看仓库那份被认到；派一件最小的假活或真活验收。
4. 变体（换型号、换线路）不用抄脚本：`ln -s <仓库>/scripts/engines/pi ~/.config/factory/engines/pi-free`，再写 `engines.d/pi-free.env`。
5. 验证： `--probe 'echo ok'`；沙箱里读不到密钥文件；限流会换线；白名单外型号被拒；远程先看 `fac/kit/<工人>/` 里有 `engine`、`engine-lib.sh`、`engine-relay.py`。
6. 退回：把 `<名字>.old` 改回 `<名字>` 即可；`fac` 又优先用旧本机脚本。单个新脚本要临时退回薄跑法，在对应 env 里写 `ENGINE_LEGACY=1`。
7. 换完确认两三天没有异常，再删旧目录里自己的副本。删除前确认 `.kit` 里引用的外部文件已经改由 `ENGINE_CMD_PREFIX`、`ENGINE_INSTALL` 或 `.kit` 表达。
