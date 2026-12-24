# 主检出 .factory 和主线一致

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 命令行 × `fac health` | 本文件覆盖 |
| 命令行 × `fac run/go` 作者 | 本文件覆盖 |
| 命令行 × `fac land`、`fac land --batch` | 本文件覆盖 |
| 没有 `.factory` 的项目 | 本文件覆盖 |

## 怎么到这里

在 `ctl setup` 造出的假项目里，把 `.factory/config` 提交进 `origin/main`；主检出就是 `$VF_PROJECT`。`fac` 读的是主检出的 `.factory`，不是作者工作树里的。

## 怎么操作

照 `../SKILL.md` 的“启动”先起夹具，再在 `$VF_PROJECT` 里分三种各验一遍：主检出切到别的分支；`.factory` 增加一个没提交的文件；另开克隆改 `.factory` 并推到本地假 origin。每种都要看到：

```bash
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off \
  bash "$FACTORY_ROOT/scripts/fac" health
```

- `health` 退出非 0，分别说清切回主线、提交 `.factory`、拉最新。
- 切到别的分支时，只有 `.factory/` 有改动才与主线不一致并触发“主检出现在 <分支>，不是 main”；分支不同但 `.factory` 未改动不算不一致。
- 命令行直派/合并用 `FAC_FACTORY_MISMATCH=理由` 绕过；队列派工在任务书头部写 `绕过：项目配置 <理由>` 才生效，两者入口不同。
- 派作者和 `fac land` 在不一致时被拦；带 `FAC_FACTORY_MISMATCH=理由` 能过，且 `_tmp/factory/bypass.tsv` 有 `项目配置不一致`。
- 一致时不报不拦；只有清单里的运行态 `.factory/queue/`、`.factory/pump/` 不算没入库。别的 `.factory` 文件即使被 `.gitignore` 排除也要报；`.factory` 整个被忽略且从没入库时同样要报、要拦。
- 主检出没有验收 skill 但 `origin/main` 上有时，`health` 说“主检出落后”，不说“没有验收 skill”。
- `fac health` 默认一屏四区块；需要逐条看合并前条件是 `fac health --holds`，完整展开用 `--full`，脚本读用 `--json`（见 [cli-health](cli-health.md)）。

## 容易看错的地方

- 只看作者工作树不算数：闸门看的是主检出。
- 远端连不上时，和远端一致这一项跳过，不算错；分支和本地没入库仍要报。
- 绕过不是放行一次以后都放行：每次都要带理由。
- 假 origin 是本机裸仓库；这证明不了真实托管平台的网络和权限。
