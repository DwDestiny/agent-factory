# fac report 与 fac board：同源复盘、版本对比与五层看板

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac report [--days N] [--period day\|week\|month] [--ver <版本号>] [--compare prev\|<vA>..<vB>] [--md] [--tz local\|utc] [--project <名>] [--all] [--root <目录>] [--json]` | 本文件覆盖 |
| `schema: 2`：缓存/增量/质量闭环/健康分/可选本机 `pricing.json`，`bypass_true` 与 `hold_resolved` 分离 | 本文件覆盖 |
| 本机命令行 × `fac board --out <文件>` 静态离线双模式（浅/深双主题五层看板、内嵌 `board-data`、`</script>` 转义） | 本文件覆盖 |
| 本机命令行 × `fac board --serve [端口] [--key-file <文件>]`：仅 127.0.0.1、`/api/data` 同 `/` 鉴权、`/health` 免钥匙、404/405、访问日志抹钥匙 | 本文件覆盖 |
| 真浏览器点击交互、截图量数与真公网隧道 | 替身盖不住；要看真浏览器和量数 |

## 怎么到这里

`scripts/fac` 顶层 `report)` 调 `scripts/report.py`，`board)` 调 `scripts/board.py`，看板视图层在 `scripts/board_ui.py`。两者共用 `report.snapshot()`（`schema: 2`）：`board.report_snapshot`、`/api/data` 与 `fac report --json` 的核心字段同源 100% 一致；`--serve` 每 30 秒最多重新生成一次页面，数据按看的人的浏览器时区显示。

报告读各项目 `_tmp/factory/` 的 `cost.jsonl`、`accepts.tsv`、`landed.tsv`、`bypass.tsv`、`metrics-cache.jsonl`、`metrics-incremental.jsonl`、`grades.tsv`、阻塞与待拔根记录，以及本机 `FAC_HOME` 的 `cooldown/`、`quota/`、可选 `pricing.json`（每百万 Token 单价，缺失时金额一律 `null`，仓库不写死价格）。`--period` 等价天数 1/7/30；`--ver` 只看该版本全历史；`--compare prev` 对比前一等长窗口，`--compare vA..vB` 做版本对比；`--md` 输出 Markdown，与 `--json` 互斥；`--tz` 只收 `local|utc`。`bypass.tsv` 中 `^条件` 开工/兑现行归 `hold_resolved`，其余才归 `bypass_true`（兼容字段 `bypass` 等于 `bypass_true`）。

看板 `--out` 默认写 `<FAC_HOME>/board/index.html`（不设时 `~/.config/factory/board/index.html`），原子替换并打印路径；静态页内嵌 `<script type="application/json" id="board-data">`，预置 1d/7d/30d、最近版本与项目快照，`</script>` 载荷严格转义，离线可切窗、版本对照、导出 `.md` 与复制 JSON。`--serve` 永远只监听 `127.0.0.1`：不给 `--key-file` 本机直接开；给了钥匙（文件权限必须 `600`、一行至少 24 字符）后 `/?k=<钥匙>` 正确则种 sha256 的 `fac_board` cookie（`HttpOnly; Secure; SameSite=Lax; Max-Age=一年`）并 302 到 `/`，之后认 cookie；没有或不对的 cookie（含 `/api/data`）一律 404，`/health` 免钥匙只回 `ok`，写方法在鉴权后回 405，响应带 `Referrer-Policy: no-referrer` 等安全头，访问日志把 `k=` 的值抹成 `***`。

## 怎么操作

照 `../SKILL.md` 的“启动”建好夹具后，用一个临时项目与临时 `FAC_HOME` 造账本，核同源与静态页：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
RB="$VF_PROJECT/_tmp/rb-proj"; RH="$VF_PROJECT/_tmp/rb-home"
rm -rf "$RB" "$RH"; mkdir -p "$RB/_tmp/factory" "$RH/dispatch"
printf '%s\n' "$RB" > "$RH/dispatch/projects"
python3 - "$RB" <<'PY'
import json, os, sys, time
rb = sys.argv[1]; fd = os.path.join(rb, "_tmp", "factory")
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
now = time.time()
rows = [
 {"t": iso(now-500), "job": "j1", "engine": "fakealpha", "role": "作者", "br": "factory-j1", "wall_s": 100, "rc": 0, "ph": "end", "fail_kind": "", "ver": "v1"},
 {"t": iso(now-400), "job": "j2", "engine": "fakebeta", "role": "作者", "br": "factory-j2", "wall_s": 50, "rc": 1, "ph": "end", "fail_kind": "quota", "ver": "v2"},
]
open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(x) for x in rows) + "\n")
open(os.path.join(fd, "landed.tsv"), "w", encoding="utf-8").write("%s\tv1\tfactory-j1\n" % iso(now - 300))
open(os.path.join(fd, "bypass.tsv"), "w", encoding="utf-8").write(
    "%s\t条件已兑现\tb1\tx\n%s\t目标\tb2\t急\n" % (iso(now - 200), iso(now - 100)))
PY
fenv() { env FAC_HOME="$RH" XDG_CONFIG_HOME="$RH" bash "$FACTORY_ROOT/scripts/fac" "$@"; }
fenv report --root "$RB" --days 7 --json > "$VF_EV/report.json" 2>&1
python3 - "$VF_EV/report.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8")); ov = d["overview"]
assert d["schema"] == 2, d.get("schema")
assert ov["bypass_true"] == 1 and ov["hold_resolved"] == 1, ov
PY
fenv report --root "$RB" --period week --tz utc --compare prev --md > "$VF_EV/report.md" 2>&1
grep -q 'UTC' "$VF_EV/report.md"
fenv report --root "$RB" --ver v2 --json > "$VF_EV/report-v2.json" 2>&1
fenv report --root "$RB" --compare v1..v2 --json > "$VF_EV/report-cmp.json" 2>&1
python3 -m json.tool "$VF_EV/report-v2.json" >/dev/null
python3 -m json.tool "$VF_EV/report-cmp.json" >/dev/null
# 静态离线看板：--out 写文件并打印路径，五层容器/双主题/内嵌数据齐全
fenv board --out "$VF_EV/board.html" > "$VF_EV/board.path" 2>&1
test -s "$VF_EV/board.html" && [ "$(cat "$VF_EV/board.path")" = "$VF_EV/board.html" ]
grep -q 'id="board-data"' "$VF_EV/board.html"
grep -q 'data-layer="5"' "$VF_EV/board.html"
grep -q 'prefers-color-scheme: dark' "$VF_EV/board.html"
```

`--serve` 鉴权与 `/api/data` 同源用 `./fac selfcheck --only board` 整节核对；手工试就起 `fac board --serve 0 --key-file <权限 600、≥24 字节的文件>`，记下打印的端口：`/health` 免钥匙 200 只回 `ok`，无 cookie 访问 `/` 与 `/api/data` 一律 404，`/?k=<钥匙>` 302 种 cookie 后 `/api/data` 200 且核心字段与 `fac report --json` 一致；测完 `kill <记下的 PID>`。

## 容易看错的地方

- `bypass` 保留兼容，等于 `bypass_true`，不等于 `hold_resolved`；`^条件` 是条件兑现不是绕闸，统计时别把两类相加。
- `--period` 与 `--days` 不能同写；`--md` 与 `--json` 互斥；`--ver` 不能与 `--compare prev` 同写（版本间对比用 `--compare vA..vB`）；`--tz` 只收 `local|utc`，认出别的值退 2。
- 没有本机 `pricing.json` 时费用参考字段是 `null` 不是 0；`metrics-cache.jsonl` 是缓存用量账，不是费用账 `cost.jsonl`，效率口径只在 `report.py` 一处算，别另抄一套。
- 看板默认输出路径跟着 `FAC_HOME`（`<FAC_HOME>/board/index.html`），打印的就是写的路径；`--key-file` 不带 `--serve` 退 2；钥匙文件权限不是 `600` 或短于 24 字符直接拒启。
- 开着钥匙时 `/health` 仍是免钥匙的，但 `/`、`/api/data`（以及任何页面静态资源）没有正确 cookie 或 `?k=` 一律 404 而不是 401/302；带正确 `?k=` 只在 `/` 种 cookie 并 302，不把钥匙留在跳转后的 URL 日志里。
- 静态 `--out` 是离线快照，切 1d/7d/30d、版本对照和导出都用内嵌 `board-data`，不依赖服务；`--serve` 才是实时 `/api/data`。两者共用 `schema: 2`，看板数字必须与 `fac report --json` 对得上。
