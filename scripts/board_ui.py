#!/usr/bin/env python3
"""看板视图层：CSS、五层 HTML 模板、纯 SVG 图表与前端交互 JS。

Input:  scripts/board.py 采好的统一快照（schema: 2）与实时段（live）。
Output: 单个自包含 HTML 页面（浅/深双主题、内联 SVG、无外部 CDN）、转义安全的 board-data JSON。
Pos:    scripts/board.py 的渲染层从 board.py 剥到这里；board.py 只负责采集、路由、鉴权、缓存与入口。
"""
import html
import json
import math
import time
import unicodedata

FAIL_KINDS = ("quota", "engine_fault", "time" + "out", "stopped", "env", "worker")
FAIL_LABEL = {
    "quota": "限流", "engine_fault": "引擎故障", "time" + "out": "超时",
    "stopped": "被停", "env": "环境", "worker": "工人",
}
EXTERNAL_KINDS = ("quota", "engine_fault", "env")
COLORS = ("var(--info)", "var(--ok)", "var(--warn)", "var(--muted)")


def _clean(value, limit=None):
    raw = "" if value is None else str(value)
    out = []
    for ch in raw:
        if ch in "\n\r\t":
            out.append(" ")
            continue
        if unicodedata.category(ch) in ("Cc", "Cf", "Cs"):
            continue
        out.append(ch)
    s = " ".join("".join(out).split())
    if limit and len(s) > limit:
        s = s[:limit] + "…"
    return s


def esc(value, limit=None):
    return html.escape(_clean(value, limit), quote=True)


def esc_attr(value):
    return esc(value)


def fmt_num(x, digits=2):
    try:
        v = float(x)
    except (TypeError, ValueError):
        return "0"
    if not math.isfinite(v):
        return "0"
    if abs(v - round(v)) < 1e-9:
        return str(int(round(v)))
    return ("%." + str(digits) + "f") % v


def fmt_pct(x, digits=1):
    try:
        v = float(x)
    except (TypeError, ValueError):
        return "—"
    if not math.isfinite(v):
        return "—"
    return ("%." + str(digits) + "f%%") % v


def fmt_sec(sec):
    if sec is None:
        return "—"
    try:
        v = float(sec)
    except (TypeError, ValueError):
        return "—"
    if not math.isfinite(v) or v < 0:
        return "—"
    if v < 60:
        return "{:g} 秒".format(round(v, 1))
    if v < 3600:
        return "{:g} 分".format(round(v / 60.0, 1))
    return "{:g} 小时 {:g} 分".format(int(v // 3600), int((v % 3600) // 60))


def fmt_duration(sec):
    if sec is None:
        return "—"
    try:
        v = float(sec)
    except (TypeError, ValueError):
        return "—"
    if not math.isfinite(v) or v < 0:
        return "—"
    sec_i = int(v)
    if sec_i < 60:
        return "{} 秒".format(sec_i)
    if sec_i < 3600:
        return "{} 分钟".format(sec_i // 60)
    if sec_i < 86400:
        h, m = sec_i // 3600, (sec_i % 3600) // 60
        return "{} 小时{}".format(h, " {} 分钟".format(m) if m else "")
    d, h = sec_i // 86400, (sec_i % 86400) // 3600
    return "{} 天{}".format(d, " {} 小时".format(h) if h else "")


def fmt_tokens(n):
    if n is None:
        return "—"
    try:
        v = float(n)
    except (TypeError, ValueError):
        return "—"
    if not math.isfinite(v):
        return "—"
    if abs(v) >= 1000:
        return "{:,.0f} Token".format(v)
    return "{:g} Token".format(v)


def iso_utc(ts):
    try:
        return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(float(ts)))
    except (TypeError, ValueError, OverflowError, OSError):
        return ""


def _time_el(ts, kind="time", text=None):
    if text is None:
        if kind == "hour":
            text = time.strftime("%H:%M UTC", time.gmtime(float(ts)))
        elif kind == "day":
            text = time.strftime("%m-%d %H:%M UTC", time.gmtime(float(ts)))
        else:
            text = time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(float(ts)))
    return '<time data-utc="{}" data-kind="{}">{}</time>'.format(
        esc(iso_utc(ts)), esc(kind), esc(text))


def json_for_script(value):
    """内嵌 JSON 安全转义：</ 变 <\\/，其余 < 变 \\u003c，防 </script> 与标签注入。"""
    raw = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    out = []
    i = 0
    n = len(raw)
    while i < n:
        ch = raw[i]
        if ch == "<":
            if i + 1 < n and raw[i + 1] == "/":
                out.append("<\\/")
                i += 2
            else:
                out.append("\\u003c")
                i += 1
            continue
        if ch in ("\u2028", "\u2029"):
            out.append("\\u2028" if ch == "\u2028" else "\\u2029")
            i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _delta_badge(value, unit="", good="up", digits=1):
    if value is None or value == "":
        return '<span class="delta neutral">对比 —</span>'
    s = str(value)
    try:
        v = float(s.replace("+", ""))
    except (TypeError, ValueError):
        v = None
    cls = "neutral"
    if v is not None:
        if abs(v) < 1e-9:
            cls = "neutral"
        elif (v > 0 and good == "up") or (v < 0 and good == "down"):
            cls = "pos"
        elif good in ("up", "down"):
            cls = "neg"
    txt = s
    if unit and not txt.endswith(unit):
        txt += unit
    return '<span class="delta {}">{}</span>'.format(cls, esc(txt))


def _safe_get(d, *keys, default=None):
    cur = d
    for k in keys:
        if not isinstance(cur, dict):
            return default
        cur = cur.get(k)
        if cur is None:
            return default
    return cur


def _waste_pct(ov):
    wall = _safe_get(ov, "wall", default={}) or {}
    waste = _safe_get(ov, "waste_wall_s", default={}) or {}
    total = _safe_get(waste, "total", default=None)
    wall_sum = _safe_get(wall, "sum_s", default=None)
    try:
        if wall_sum and float(wall_sum) > 0 and total is not None:
            return round(100.0 * float(total) / float(wall_sum), 1)
    except (TypeError, ValueError):
        pass
    return None


# ---------- CSS ----------

CSS = r"""
:root{color-scheme:light dark;--bg:#FAF9F7;--surface:#FFFFFF;--surface-2:#F3F2EE;--ink:#18181B;--muted:#646873;--line:#E6E4DF;--ok:#15803D;--ok-bg:#ECFDF3;--warn:#B45309;--warn-bg:#FEF3C7;--err:#B91C1C;--err-bg:#FEF2F2;--info:#1D4ED8;--info-bg:#EFF6FF;--bar-done:#1D4ED8;--bar-fail:#E6C7A8;--bar-ext:#B45309;--bar-qual:#B91C1C}
@media (prefers-color-scheme: dark){:root{--bg:#111214;--surface:#191B1F;--surface-2:#22252B;--ink:#F3F4F6;--muted:#9CA3AF;--line:#2A2E37;--ok:#4ADE80;--ok-bg:#0D2818;--warn:#FBBF24;--warn-bg:#2D220B;--err:#F87171;--err-bg:#311316;--info:#60A5FA;--info-bg:#13233E;--bar-done:#60A5FA;--bar-fail:#6B5B45;--bar-ext:#FBBF24;--bar-qual:#F87171}}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--ink);font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Hiragino Sans GB","Microsoft YaHei",sans-serif;font-size:15px;line-height:1.5;font-variant-numeric:tabular-nums}
button,select,input{font:inherit;color:inherit}
button{cursor:pointer}
[hidden]{display:none!important}
.topbar{position:sticky;top:0;z-index:20;background:var(--surface);border-bottom:1px solid var(--line)}
.topbar-inner{max-width:1240px;margin:0 auto;padding:8px 24px;min-height:56px;display:flex;align-items:center;gap:12px;flex-wrap:wrap}
.brand{display:flex;align-items:center;gap:8px;font-weight:650;letter-spacing:-.01em;white-space:nowrap}
.pulse{display:inline-block;width:9px;height:9px;border-radius:50%;background:var(--ok);box-shadow:0 0 0 4px var(--ok-bg)}
.pulse.off{background:var(--err);box-shadow:0 0 0 4px var(--err-bg)}
.pulse-label{font-size:.78rem;color:var(--muted);font-weight:500}
.controls{display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-left:auto}
.seg{display:inline-flex;background:var(--surface-2);border:1px solid var(--line);border-radius:9px;padding:2px;gap:2px}
.seg button{border:0;background:transparent;padding:5px 9px;border-radius:7px;font-size:.82rem;color:var(--muted);white-space:nowrap}
.seg button.on{background:var(--surface);color:var(--ink);font-weight:600;box-shadow:0 0 0 1px var(--line)}
select,.btn{border:1px solid var(--line);background:var(--surface);border-radius:8px;padding:5px 9px;font-size:.82rem;min-height:30px}
.btn:hover,.seg button:hover{background:var(--surface-2)}
.btn.primary{border-color:var(--info);color:var(--info);background:var(--info-bg)}
.toggle{display:inline-flex;align-items:center;gap:5px;font-size:.82rem;color:var(--muted);white-space:nowrap}
.updated{font-size:.75rem;color:var(--muted);white-space:nowrap}
main{max-width:1240px;margin:0 auto;padding:18px 24px 64px}
.layer{margin:0 0 22px}
.layer-head{display:flex;align-items:baseline;gap:10px;margin:0 0 10px}
.layer-head h2{font-size:1rem;font-weight:650;margin:0}
.layer-head .hint{font-size:.78rem;color:var(--muted)}
.card{background:var(--surface);border:1px solid var(--line);border-radius:12px;padding:14px 16px}
.muted{color:var(--muted)}
.small{font-size:.82rem}
.tiny{font-size:.75rem}
.why{color:var(--err)}
.ok-txt{color:var(--ok)}
.warn-txt{color:var(--warn)}
.info-txt{color:var(--info)}
.mono{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}
.kpis{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:12px}
.kpi{min-width:0;display:flex;flex-direction:column;gap:5px}
.kpi .label{font-size:.78rem;color:var(--muted);font-weight:550}
.kpi .value{font-size:1.65rem;line-height:1.2;font-weight:650;letter-spacing:-.02em}
.kpi .sub{font-size:.76rem;color:var(--muted);overflow-wrap:anywhere}
.delta{display:inline-block;border-radius:999px;padding:1px 7px;font-size:.72rem;line-height:1.5;background:var(--surface-2);color:var(--muted);white-space:nowrap}
.delta.pos{background:var(--ok-bg);color:var(--ok)}
.delta.neg{background:var(--err-bg);color:var(--err)}
.alert-bar{border:1px solid var(--line);border-radius:10px;padding:9px 13px;margin-bottom:12px;font-size:.86rem}
.alert-bar.ok{background:var(--ok-bg);color:var(--ok);border-color:var(--ok)}
.alert-bar.bad{background:var(--err-bg);border-color:var(--err);color:var(--err)}
.alert-list{margin:6px 0 0;padding:0;list-style:none;display:flex;flex-direction:column;gap:5px}
.alert-list li{display:flex;align-items:center;gap:8px;flex-wrap:wrap;overflow-wrap:anywhere}
.alert-list .why{color:var(--err);font-weight:600}
.btn-mini{border:1px solid var(--line);background:var(--surface);border-radius:6px;padding:2px 7px;font-size:.72rem;min-height:24px}
.live-grid{display:grid;grid-template-columns:40% minmax(0,60%);gap:14px;align-items:start}
.live-title{font-size:.86rem;font-weight:600;margin:0 0 8px;display:flex;justify-content:space-between;gap:8px}
.machine-row{padding:9px 0;border-top:1px solid var(--line)}
.machine-row:first-child{border-top:0;padding-top:0}
.machine-top{display:flex;justify-content:space-between;gap:8px;align-items:baseline;font-size:.85rem}
.machine-name{font-weight:600;overflow-wrap:anywhere}
.machine-nums{color:var(--muted);white-space:nowrap}
.bar{position:relative;height:8px;border-radius:5px;background:var(--surface-2);overflow:visible;margin-top:6px}
.bar-used{display:block;height:100%;border-radius:5px;background:var(--info)}
.bar.over .bar-used{background:var(--err)}
.bar .reserve-tick{position:absolute;top:-3px;bottom:-3px;width:0;border-left:2px dashed var(--warn)}
.bar.over .reserve-tick{border-left-color:var(--err)}
.live-headline{font-size:.86rem;margin:0 0 10px;font-weight:550}
.table-wrap{overflow-x:auto;max-width:100%}
table{width:100%;border-collapse:collapse;font-size:.86rem}
th{font-weight:550;color:var(--muted);text-align:left;padding:6px 8px 6px 0;white-space:nowrap;background:var(--surface-2)}
th:first-child,td:first-child{padding-left:8px}
td{text-align:left;vertical-align:top;padding:7px 8px 7px 0;overflow-wrap:anywhere}
tr+tr>td{border-top:1px solid var(--line)}
tr.group-row>td{border-top:1px solid var(--line);color:var(--muted);font-size:.78rem;padding-top:8px;background:var(--surface-2)}
td.time{white-space:nowrap;color:var(--muted);font-size:.78rem}
td.job{font-weight:600}
.badge{display:inline-block;border:1px solid var(--line);border-radius:999px;padding:0 6px;font-size:.7rem;line-height:1.55;background:var(--surface-2);color:var(--muted);white-space:nowrap}
.badge.role{background:var(--info-bg);color:var(--info);border-color:var(--info)}
.badge.warn{background:var(--warn-bg);color:var(--warn);border-color:var(--warn)}
.badge.err{background:var(--err-bg);color:var(--err);border-color:var(--err)}
.badge.ok{background:var(--ok-bg);color:var(--ok);border-color:var(--ok)}
.meter{display:inline-block;width:70px;height:5px;background:var(--surface-2);vertical-align:middle;border-radius:4px;overflow:hidden;margin-left:5px}
.meter span{display:block;height:100%;background:var(--ok)}
.meter.warn span{background:var(--warn)}
.meter.err span{background:var(--err)}
.trend-grid{display:grid;grid-template-columns:minmax(0,1.45fr) minmax(0,1fr);gap:14px;align-items:start}
.charts{max-width:100%}
.chart{margin:0 0 12px;max-width:100%}
.chart:last-child{margin-bottom:0}
.chart-title{font-size:.8rem;color:var(--muted);margin:0 0 4px;line-height:1.3}
.chart-body{display:flex;align-items:stretch;gap:6px}
.y-axis{position:relative;width:26px;height:118px;flex:0 0 26px;font-size:12px;color:var(--muted);line-height:1.2}
.y-axis span{position:absolute;right:0;white-space:nowrap}
.y-axis span.top{top:0}
.y-axis span.mid{top:50%;transform:translateY(-50%)}
.y-axis span.bottom{bottom:0}
.chart-plot{position:relative;flex:1;min-width:0;height:118px}
.chart svg{display:block;width:100%;height:118px;overflow:visible}
.chart .bar-done{fill:var(--bar-done)}
.chart .bar-fail{fill:var(--bar-fail)}
.chart .bar-ext{fill:var(--bar-ext)}
.chart .bar-qual{fill:var(--bar-qual)}
.chart .conc{fill:none;stroke:var(--info);stroke-width:2;vector-effect:non-scaling-stroke}
.chart .fp{fill:none;stroke:var(--ok);stroke-width:2;vector-effect:non-scaling-stroke}
.conc-dot{position:absolute;width:5px;height:5px;border-radius:50%;background:var(--info);transform:translate(-50%,-50%);pointer-events:none}
.chart .hit{fill:transparent;cursor:pointer}
.chart .hit:focus{outline:2px solid var(--info);outline-offset:-2px}
.chart .grid{stroke:var(--line);stroke-width:1;vector-effect:non-scaling-stroke}
.x-axis{position:relative;height:17px;margin-left:32px;font-size:12px;color:var(--muted);line-height:1.2}
.x-axis span{position:absolute;top:0;white-space:nowrap}
.tip{position:fixed;z-index:30;max-width:300px;padding:6px 8px;background:var(--surface);color:var(--ink);border:1px solid var(--line);border-radius:8px;font-size:.78rem;line-height:1.4;pointer-events:none;display:none;white-space:normal;overflow-wrap:anywhere}
.tip.show{display:block}
.subcard{margin-top:0}
.subcard h3,.wind h3{font-size:.84rem;font-weight:600;margin:0 0 8px}
.fail-row{display:grid;grid-template-columns:64px minmax(0,1fr) auto;align-items:center;gap:8px;padding:4px 0;font-size:.8rem}
.fail-track{height:9px;border-radius:5px;background:var(--surface-2);overflow:hidden}
.fail-fill{display:block;height:100%;min-width:1px}
.fail-fill.external{background:var(--bar-ext)}
.fail-fill.quality{background:var(--bar-qual)}
.quality-list{margin:0;padding-left:1.1rem;font-size:.8rem}
.quality-list li{margin:2px 0;overflow-wrap:anywhere}
.grades{display:flex;gap:8px;flex-wrap:wrap;margin-top:6px}
.sort-btn{border:0;background:transparent;padding:0;color:inherit;font:inherit;min-height:24px;text-align:left;white-space:nowrap}
.sort-btn:hover{color:var(--ink)}
.project-link{border:0;background:transparent;padding:0;color:var(--info);font:inherit;font-weight:600;text-align:left;min-height:24px;text-decoration:underline;text-underline-offset:2px}
.eff-grid{display:grid;gap:10px}
.eff-block{border-top:1px solid var(--line);padding-top:8px}
.eff-block:first-child{border-top:0;padding-top:0}
.eff-line{font-size:.82rem;margin:2px 0;overflow-wrap:anywhere}
.compare-panel{margin:0 0 20px;padding:14px 16px;background:var(--surface);border:1px solid var(--line);border-radius:12px}
.compare-head{display:flex;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:10px}
.verdict{display:inline-block;border-radius:999px;padding:2px 9px;font-size:.76rem;font-weight:600;background:var(--surface-2);color:var(--muted)}
.verdict.净提效{background:var(--ok-bg);color:var(--ok)}
.verdict.发现退化{background:var(--err-bg);color:var(--err)}
.verdict.样本不足{background:var(--warn-bg);color:var(--warn)}
.compare-cards{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px;margin-bottom:10px}
.compare-card{border:1px solid var(--line);border-radius:9px;padding:8px 10px;min-width:0}
.compare-card .label{font-size:.74rem;color:var(--muted)}
.compare-card .value{font-size:1.05rem;font-weight:650;overflow-wrap:anywhere}
.compare-selects{display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:10px;font-size:.82rem;color:var(--muted)}
.empty{padding:10px 0;color:var(--muted);font-size:.84rem}
.toast{position:fixed;right:16px;bottom:16px;z-index:40;background:var(--ink);color:var(--bg);padding:8px 12px;border-radius:8px;font-size:.8rem;opacity:0;transition:opacity .2s;pointer-events:none;max-width:280px}
.toast.show{opacity:1}
details{margin-top:8px}
summary{cursor:pointer;color:var(--muted);font-size:.82rem;min-height:24px}
ul.plain{margin:2px 0;padding-left:1.1rem}
@media (max-width:1099px){.kpis{grid-template-columns:repeat(3,minmax(0,1fr))}.kpi:nth-child(4),.kpi:nth-child(5){grid-column:span 1}.live-grid,.trend-grid{grid-template-columns:1fr}}
@media (max-width:759px){
 body{font-size:14px}
 .topbar-inner{padding:7px 14px;gap:7px;min-height:0}
 .controls{margin-left:0;width:100%}
 main{padding:14px 14px 48px}
 .kpis{grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}
 .kpi .value{font-size:1.35rem}
 .compare-cards{grid-template-columns:repeat(2,minmax(0,1fr))}
 .card{padding:12px}
 th{white-space:normal;font-size:.76rem;padding-right:5px}
 td{padding-right:5px;font-size:.8rem}
 .meter{width:52px}
 .y-axis{width:24px;flex-basis:24px}
 .x-axis{margin-left:30px}
 table.stack,table.stack tbody,table.stack tr,table.stack td{display:block;width:100%}
 table.stack thead{display:none}
 table.stack tr{padding:7px 0}
 table.stack tr+tr{border-top:1px solid var(--line)}
 table.stack td{border:0!important;padding:0;display:inline;margin-right:.65em}
 table.stack td::before{content:attr(data-label) "：";color:var(--muted)}
 table.stack td.empty{display:none}
 table.stack td.job{display:block;font-weight:600;margin:0 0 2px}
 table.stack td.job::before{content:none}
 table.stack tr.group-row{padding:6px 0 0}
 table.stack tr.group-row td{display:block;font-size:.78rem;color:var(--muted)}
 table.stack tr.group-row td::before{content:none}
 .fail-row{grid-template-columns:56px minmax(0,1fr) auto;font-size:.76rem}
}
"""


# ---------- server-side HTML sections ----------

def _kpis(snap):
    ov = snap.get("overview") or {}
    delta = snap.get("delta") or {}
    fp = ov.get("first_pass") or {}
    wall = ov.get("wall") or {}
    handoff = ov.get("handoff") or {}
    waste = ov.get("waste_wall_s") or {}
    cache = _safe_get(snap, "efficiency", "cache", default={}) or {}
    incr = _safe_get(snap, "efficiency", "incremental", default={}) or {}
    wp = _waste_pct(ov)
    cost = cache.get("est_cost_usd_avg")
    net = cache.get("avg_net_input")
    cache_main = fmt_pct(cache.get("hit_pct_weighted")) if cache.get("hit_pct_weighted") is not None else "—"
    if cost is not None:
        try:
            cost_txt = "${:.4f}/件".format(float(cost))
        except (TypeError, ValueError):
            cost_txt = "$—/件"
    else:
        cost_txt = "净输入 " + fmt_tokens(net)
    saved = incr.get("ci_saved_s")
    saved_txt = fmt_duration(saved) if saved is not None else "—"
    cards = [
        ("kpi-throughput", "吞吐与合并",
         "{} 件".format(ov.get("done", 0)),
         _delta_badge(delta.get("merged"), " 件", "up"),
         "总派工 {} · 合并 {} 件 · 完成率 {}".format(
             ov.get("total", 0), ov.get("merged", 0),
             fmt_pct(ov.get("completion_rate")) if ov.get("total") else "—")),
        ("kpi-first-pass", "验收一次过率",
         fmt_pct(fp.get("pct")) if fp.get("n") else "—",
         _delta_badge(delta.get("first_pass_pct"), " 个百分点", "up"),
         "{} / {} 件首轮通过 · 返工 {} 轮（剔除环境失败/没结论）".format(
             fp.get("passed", 0), fp.get("n", 0), fp.get("rework_rounds", 0))),
        ("kpi-pace", "交付节拍 P50",
         fmt_sec(wall.get("median_s")),
         _delta_badge(delta.get("median_wall_s"), " 秒", "down"),
         "交接等待 中位 {} / P80 {}（{} 次）· 审验工时比 {}".format(
             fmt_sec(handoff.get("median_s")), fmt_sec(handoff.get("p80_s")),
             handoff.get("n", 0),
             "—" if ov.get("review_ratio") is None else "{:.2f}".format(ov.get("review_ratio")))),
        ("kpi-waste", "失败浪费 & 真绕闸",
         "{} · 真绕闸 {} 次".format(fmt_pct(wp) if wp is not None else "—",
                                   ov.get("bypass_true", ov.get("bypass", 0))),
         _delta_badge(delta.get("waste_pct"), " 个百分点", "down"),
         "失败浪费 {} 秒（外部 {} / 质量 {}）· 条件兑现 {} 次".format(
             fmt_num(waste.get("total", 0)), fmt_num(waste.get("external", 0)),
             fmt_num(waste.get("quality", 0)), ov.get("hold_resolved", 0))),
        ("kpi-cache", "缓存命中 & 增量省时",
         cache_main,
         _delta_badge(delta.get("cache_hit_pct"), " 个百分点", "up"),
         "增量省时 {} · {}".format(saved_txt, cost_txt)),
    ]
    out = ['<div class="kpis">']
    for cid, label, value, delta_html, sub in cards:
        out.append(
            '<div class="card kpi" id="{}"><div class="label">{}</div>'
            '<div class="value">{}</div>{}<div class="sub">{}</div></div>'.format(
                cid, esc(label), esc(value), delta_html, esc(sub)))
    out.append("</div>")
    return "".join(out)


def _alerts(live):
    alerts = live.get("alerts") or []
    if not alerts:
        return ('<div id="alert-bar" class="alert-bar ok">没有要你处理的 · 0 条告警 · 工厂当前没有阻断项</div>')
    now = live.get("now") or time.time()
    out = ['<div id="alert-bar" class="alert-bar bad"><strong>要你处理（{} 条）</strong><ul class="alert-list">'.format(len(alerts))]
    for a in alerts:
        since = a.get("since")
        dur = fmt_duration(now - float(since)) if since else "时长未知"
        cmd = "fac health --full"
        why = a.get("why") or ""
        if "额度" in why:
            cmd = "fac dispatch status"
        out.append(
            '<li><span>[{} · {}]</span><span class="why">{}</span>'
            '<span>已停 {}</span>'
            '<button type="button" class="btn-mini" data-copy="{}">复制处置提示</button>'
            '<code class="mono tiny">{}</code></li>'.format(
                esc(a.get("project")), esc(a.get("job")), esc(why), esc(dur), esc_attr(cmd), esc(cmd)))
    out.append("</ul></div>")
    return "".join(out)


def _machines(live):
    machines = live.get("machines") or []
    if not machines:
        return '<div class="empty">还没有登记机器。</div>'
    out = []
    for m in machines:
        total = m.get("total")
        used = m.get("used", 0)
        name = m.get("display") or m.get("name")
        if total:
            ratio = min(100.0, max(0.0, float(used) * 100.0 / float(total)))
            over = float(used) > float(total) + 1e-9
            reserve = m.get("reserve")
            try:
                rpct = min(100.0, max(0.0, float(reserve) * 100.0 / float(total))) if reserve else 0.0
            except (TypeError, ValueError):
                rpct = 0.0
            tick = '<span class="reserve-tick" style="left:{:.1f}%" title="保留阈值 {} 核"></span>'.format(rpct, esc(fmt_num(reserve))) if rpct else ""
            nums = "{} / {} 核".format(fmt_num(used), fmt_num(total))
            bar = '<div class="bar{}"><span class="bar-used" style="width:{:.1f}%"></span>{}</div>'.format(
                " over" if over else "", ratio, tick)
        else:
            nums = "{} 核".format(fmt_num(used))
            bar = ""
        out.append(
            '<div class="machine-row" data-machine="{}"><div class="machine-top">'
            '<span class="machine-name">{}</span><span class="machine-nums">{} · 在跑 {} 件</span></div>{}</div>'.format(
                esc_attr(m.get("name") or name), esc(name), esc(nums), esc(m.get("running", 0)), bar))
    return "".join(out)


def _role_text(role):
    r = _clean(role, 30)
    if r == "作者":
        return "写代码"
    if "园" in r or "巡" in r:
        return "巡园"
    return r


def _role_badge(role):
    r = _clean(role, 30)
    if not r:
        return ""
    label = r
    if r == "作者":
        label = "作者"
    elif r == "审查":
        label = "审查"
    elif r == "验收":
        label = "验收"
    elif "园" in r or "巡" in r:
        label = "巡园"
    else:
        label = r
    return '<span class="badge role">{}</span>'.format(esc(label))


def _jobs(live):
    running = live.get("running") or []
    waiting = live.get("waiting") or []
    rows = []
    order = []
    by_proj = {}
    for r in running:
        by_proj.setdefault(r.get("project") or "—", []).append(("run", r))
        if (r.get("project") or "—") not in order:
            order.append(r.get("project") or "—")
    for r in waiting:
        by_proj.setdefault(r.get("project") or "—", []).append(("wait", r))
        if (r.get("project") or "—") not in order:
            order.append(r.get("project") or "—")
    now = live.get("now") or time.time()
    for pname in sorted(order):
        items = by_proj[pname]
        items.sort(key=lambda x: (0 if x[0] == "run" else 1,
                                  x[1].get("since") or 0 if x[0] == "run" else -(x[1].get("since") or 0)))
        for kind, r in items:
            role = r.get("role") or ""
            if kind == "run":
                when = fmt_duration(now - float(r.get("since") or now))
                place = "本机" if r.get("place") == "local" else (r.get("place") or "")
                rows.append({"project": pname, "job": r.get("job") or "—",
                             "role": role, "engine": r.get("engine") or "",
                             "place": place, "last": "已跑 " + when, "state": "run"})
            else:
                since = r.get("since")
                age = (now - float(since)) if since else None
                when = fmt_duration(age) if age is not None else "—"
                why = _clean(r.get("why") or "")
                if not why or why == "排着":
                    if age is not None and age > 300:
                        why = "排了 {} 分钟，原因没记".format(int(age // 60))
                    else:
                        why = "刚排上，马上派"
                prefix = "" if why.startswith("等") else "等："
                rows.append({"project": pname, "job": r.get("job") or "—",
                             "role": role, "engine": r.get("engine") or "",
                             "place": "", "last": "{}{} · 已等 {}".format(prefix, why, when),
                             "state": "wait"})
    if not rows:
        return '<div class="empty">没有在跑或等着的活。</div>'

    def cell(label, value, cls=""):
        value = value or ""
        if not value:
            return '<td class="empty{}" data-label=""></td>'.format((" " + cls) if cls else "")
        return '<td class="{}" data-label="{}">{}</td>'.format(
            cls.strip(), esc_attr(label), esc(value))

    def table_for(sub_rows, include_group=True):
        out = ['<table class="stack"><thead><tr><th>活</th><th>做什么</th>'
               '<th>谁在做</th><th>在哪台</th><th>多久了 / 等什么</th></tr></thead><tbody>']
        cur = None
        for r in sub_rows:
            if include_group and r["project"] != cur:
                cur = r["project"]
                n_run = sum(1 for x in rows if x["project"] == cur and x["state"] == "run")
                n_wait = sum(1 for x in rows if x["project"] == cur and x["state"] == "wait")
                out.append('<tr class="group-row"><td colspan="5">{} · {} 件在跑，{} 件在等</td></tr>'.format(
                    esc(cur), n_run, n_wait))
            role_txt = _role_text(r["role"])
            if r["role"]:
                role_td = '<td data-label="做什么">{} {}</td>'.format(_role_badge(r["role"]), esc(role_txt))
            else:
                role_td = '<td class="empty" data-label=""></td>'
            engine_td = ('<td data-label="谁在做">{}</td>'.format(esc(r["engine"]))
                         if r["engine"] else '<td class="empty" data-label=""></td>')
            place_td = ('<td data-label="在哪台">{}</td>'.format(esc(r["place"]))
                        if r["place"] else '<td class="empty" data-label=""></td>')
            out.append(
                '<tr><td class="job" data-label="活">{}</td>{}{}{}'
                '<td class="time" data-label="">{}</td></tr>'.format(
                    esc(r["job"]), role_td, engine_td, place_td, esc(r["last"])))
        out.append("</tbody></table>")
        return "".join(out)

    first, rest = rows[:20], rows[20:]
    out = [table_for(first)]
    if rest:
        out.append('<details><summary>还有 {} 行，点开看</summary>{}</details>'.format(
            len(rest), table_for(rest, include_group=False)))
    return "".join(out)


def _live_panel(live):
    s = live.get("summary") or {}
    headline = "现在 {} 件在跑，{} 件在等。近 24 小时做成 {} 件，合了 {} 件。".format(
        s.get("running", 0), s.get("waiting", 0), s.get("done24", 0), s.get("merged24", 0))
    mscope = "全机占用 · 占核 / 总核" if live.get("machines_full") else "占核 / 总核"
    return (
        _alerts(live)
        + '<p class="live-headline">{}</p>'.format(esc(headline))
        + '<div class="live-grid">'
        + '<div class="card"><div class="live-title"><span>机器资源池</span><span class="tiny muted">{}</span></div>{}</div>'.format(esc(mscope), _machines(live))
        + '<div class="card"><div class="live-title"><span>在跑与排队</span><span class="tiny muted">前 20 条展开，其余点开看</span></div>{}</div>'.format(_jobs(live))
        + '</div>'
    )


def _safe_float(v, default=0.0):
    try:
        x = float(v)
        return x if math.isfinite(x) else default
    except (TypeError, ValueError):
        return default


def _y_axis(ytop):
    def f(v):
        if abs(v - round(v)) < 1e-9:
            return str(int(round(v)))
        return fmt_num(v)
    return ('<div class="y-axis"><span class="top">{}</span><span class="mid">{}</span>'
            '<span class="bottom">0</span></div>').format(esc(f(ytop)), esc(f(ytop / 2.0)))


def _x_labels(buckets, gran, n=5):
    out = ['<div class="x-axis">']
    if not buckets:
        out.append("</div>")
        return "".join(out)
    total = len(buckets)
    if gran == "hour":
        idxs = sorted(set([0, total // 4, total // 2, (3 * total) // 4, total - 1]))
    else:
        idxs = sorted(set([0, total // 2, total - 1]))
    if total <= 5:
        idxs = list(range(total))
    for i in idxs:
        if i >= total:
            continue
        b = buckets[i]
        if total == 1:
            left, tr = 0.0, "translateX(0)"
        elif i == 0:
            left, tr = 0.0, "translateX(0)"
        elif i == total - 1:
            left, tr = 100.0, "translateX(-100%)"
        else:
            left, tr = (i + 0.5) * 100.0 / total, "translateX(-50%)"
        iso = iso_utc(b.get("t0"))
        fb = time.strftime("%H:%M UTC" if gran == "hour" else "%m-%d UTC",
                           time.gmtime(float(b.get("t0") or 0)))
        out.append('<span style="left:{:.2f}%;transform:{}" data-utc-label="{}" data-kind="{}">{}</span>'.format(
            left, tr, esc(iso), esc(gran), esc(fb)))
    out.append("</div>")
    return "".join(out)


def _trend_svg(snap):
    series = snap.get("series") or {}
    buckets = series.get("buckets") or []
    gran = series.get("granularity") or "day"
    is_hour = gran == "hour"
    max_bar = max([_safe_float(b.get("done")) + _safe_float(b.get("fail_ext")) + _safe_float(b.get("fail_work"))
                   for b in buckets] or [0])
    ytop = max(2.0, max_bar)
    line_vals = []
    for b in buckets:
        v = b.get("conc") if is_hour else b.get("first_pass_pct")
        if v is not None:
            line_vals.append(_safe_float(v))
    ytop_line = max(2.0, max(line_vals or [0]))
    if not is_hour:
        ytop_line = max(100.0, max(line_vals or [0]))
    n = max(1, len(buckets))
    W, H = 240.0, 100.0
    slot = W / float(n)
    bw = max(2.0, slot * 0.72)

    bars = ['<svg viewBox="0 0 240 100" preserveAspectRatio="none" role="img" aria-label="{}">'.format(
        "近 24 小时每小时产出" if is_hour else "日产出")]
    for frac in (0.0, 0.5, 1.0):
        y = H * frac
        bars.append('<line class="grid" x1="0" y1="{:.3f}" x2="240" y2="{:.3f}"/>'.format(y, y))
    for i, b in enumerate(buckets):
        done = _safe_float(b.get("done"))
        fext = _safe_float(b.get("fail_ext"))
        fqual = _safe_float(b.get("fail_work"))
        total = done + fext + fqual
        x = i * slot + (slot - bw) / 2.0
        ycur = H
        for cls, val in (("bar-fail", fqual), ("bar-ext", fext), ("bar-done", done)):
            if val:
                h = H * val / ytop
                ycur -= h
                bars.append('<rect class="{}" x="{:.3f}" y="{:.3f}" width="{:.3f}" height="{:.3f}"/>'.format(
                    cls, x, ycur, bw, h))
        iso = iso_utc(b.get("t0"))
        fb = "{} UTC 做完 {} 件，没做成 {} 件".format(
            time.strftime("%m-%d %H:%M" if is_hour else "%m-%d", time.gmtime(float(b.get("t0") or 0))),
            int(done), int(fext + fqual))
        bars.append(
            '<rect class="hit" data-measure="ignore" x="{:.3f}" y="0" width="{:.3f}" height="100" tabindex="0" '
            'data-kind="bar" data-utc="{}" data-done="{}" data-fail="{}"><title>{}</title></rect>'.format(
                i * slot, slot, esc(iso), int(done), int(fext + fqual), esc(fb)))
    bars.append("</svg>")

    lines = ['<svg viewBox="0 0 240 100" preserveAspectRatio="none" role="img" aria-label="{}">'.format(
        "近 24 小时同时在跑的件数" if is_hour else "日一次过率折线")]
    for frac in (0.0, 0.5, 1.0):
        y = H * frac
        lines.append('<line class="grid" x1="0" y1="{:.3f}" x2="240" y2="{:.3f}"/>'.format(y, y))

    def point(i, v):
        return ((i + 0.5) * slot, H * (1.0 - _safe_float(v) / ytop_line))

    segments, cur = [], []
    for i, b in enumerate(buckets):
        v = b.get("conc") if is_hour else b.get("first_pass_pct")
        if v is None:
            if cur:
                segments.append(cur)
                cur = []
            continue
        x, y = point(i, v)
        cur.append((i, x, y))
    if cur:
        segments.append(cur)
    for seg in segments:
        if len(seg) == 1:
            _i, x, y = seg[0]
            x0, x1 = max(0.0, x - slot * 0.25), min(W, x + slot * 0.25)
            lines.append('<line class="{}" x1="{:.3f}" y1="{:.3f}" x2="{:.3f}" y2="{:.3f}"/>'.format(
                "conc" if is_hour else "fp", x0, y, x1, y))
        else:
            pts = " ".join("{:.3f},{:.3f}".format(x, y) for _i, x, y in seg)
            lines.append('<polyline class="{}" points="{}"/>'.format("conc" if is_hour else "fp", pts))
    dot = ""
    for i in range(len(buckets) - 1, -1, -1):
        v = buckets[i].get("conc") if is_hour else buckets[i].get("first_pass_pct")
        if v is None:
            continue
        x, y = point(i, v)
        dot = '<span class="conc-dot" style="left:{:.4f}%;top:{:.4f}%"></span>'.format(x * 100.0 / W, y)
        break
    for i, b in enumerate(buckets):
        iso = iso_utc(b.get("t0"))
        v = b.get("conc") if is_hour else b.get("first_pass_pct")
        if v is None:
            fb = "{} UTC {}".format(
                time.strftime("%m-%d %H:%M" if is_hour else "%m-%d", time.gmtime(float(b.get("t0") or 0))),
                "没有采样记录" if is_hour else "一次过率没有记录")
            attr = ""
        else:
            fb = "{} UTC {} {} 件".format(
                time.strftime("%m-%d %H:%M" if is_hour else "%m-%d", time.gmtime(float(b.get("t0") or 0))),
                "同时在跑" if is_hour else "一次过率",
                _safe_float(v))
            attr = fmt_num(v)
        lines.append(
            '<rect class="hit" data-measure="ignore" x="{:.3f}" y="0" width="{:.3f}" height="100" tabindex="0" '
            'data-kind="{}" data-utc="{}" data-val="{}"><title>{}</title></rect>'.format(
                i * slot, slot, "line" if is_hour else "fp", esc(iso), esc(attr), esc(fb)))
    lines.append("</svg>")
    if dot:
        lines.append(dot)

    title1 = "每小时做完几件（浅色是没做成的）" if is_hour else "每日产出（柱：完成 / 外部失败 / 质量失败）"
    title2 = "同时在跑几件 · 按做完的算" if is_hour else "日一次过率折线"
    done_total = sum(_safe_float(b.get("done")) for b in buckets)
    merged_total = sum(_safe_float(b.get("merged")) for b in buckets)
    fail_total = sum(_safe_float(b.get("fail_ext")) + _safe_float(b.get("fail_work")) for b in buckets)
    max_conc = max([_safe_float(b.get("conc")) for b in buckets if b.get("conc") is not None] or [0])
    if is_hour:
        if done_total or fail_total or max_conc:
            concl = "近 24 小时做成 {} 件，合了 {} 件；最多同时有 {} 件在跑。".format(
                int(done_total), int(merged_total), fmt_num(max_conc))
        else:
            concl = "最近 24 小时还没有做完的记录。"
    else:
        days = snap.get("days") or 0
        if done_total or fail_total:
            concl = "近 {:g} 天做成 {} 件，合了 {} 件；最多同时有 {} 件在跑。".format(
                float(days), int(done_total), int(merged_total), fmt_num(max_conc))
        else:
            concl = "这段时间还没有做完的记录。"
    fail_line = "没做成 {} 件。".format(int(fail_total)) if not fail_total else "没做成 {} 件（外部 {} / 质量 {}）。".format(
        int(fail_total),
        int(sum(_safe_float(b.get("fail_ext")) for b in buckets)),
        int(sum(_safe_float(b.get("fail_work")) for b in buckets)))
    return (
        '<p class="small">{}</p>'
        '<div class="charts">'
        '<div class="chart"><div class="chart-title">{}</div>'
        '<div class="chart-body">{}<div class="chart-plot">{}</div></div>{}</div>'
        '<div class="chart"><div class="chart-title">{}</div>'
        '<div class="chart-body">{}<div class="chart-plot">{}</div></div>{}</div>'
        '</div><p class="small muted">{}</p>'
    ).format(
        esc(concl), esc(title1), _y_axis(ytop), "".join(bars), _x_labels(buckets, gran),
        esc(title2), _y_axis(ytop_line), "".join(lines), _x_labels(buckets, gran), esc(fail_line))


def _failures(snap):
    ov = snap.get("overview") or {}
    fk = ov.get("fail_kinds") or {}
    waste = ov.get("waste_wall_s") or {}
    by_kind = waste.get("by_kind") or {}
    counts = {k: int(_safe_float(fk.get(k))) for k in FAIL_KINDS}
    maxc = max([counts[k] for k in FAIL_KINDS] or [0]) or 1
    out = ['<div class="card subcard"><h3>失败浪费 6 桶（外部不可控 vs 质量/超时）</h3>']
    for k in FAIL_KINDS:
        n = counts[k]
        sec = _safe_float(by_kind.get(k))
        cls = "external" if k in EXTERNAL_KINDS else "quality"
        width = (n * 100.0 / maxc) if n else 0.0
        out.append(
            '<div class="fail-row"><span>{}</span><span class="fail-track">'
            '<span class="fail-fill {}" style="width:{:.1f}%"></span></span>'
            '<span class="muted">{} 次 · {}</span></div>'.format(
                esc(FAIL_LABEL[k]), cls, width, n, esc(fmt_sec(sec) if sec else "0 秒")))
    waste_total = _safe_float(waste.get("total"))
    out.append(
        '<p class="tiny muted">浪费工时合计 {}（外部 {} / 质量 {}）；真绕闸 {} 次，条件兑现 {} 次（不混算）。</p></div>'.format(
            esc(fmt_sec(waste_total)), esc(fmt_sec(_safe_float(waste.get("external")))),
            esc(fmt_sec(_safe_float(waste.get("quality")))),
            ov.get("bypass_true", ov.get("bypass", 0)), ov.get("hold_resolved", 0)))
    return "".join(out)


def _quality(snap):
    ql = snap.get("quality_loop") or {}
    out = ['<div class="card subcard"><h3>返工热点与质量闭环</h3>']
    top = ql.get("top_rework") or []
    if top:
        out.append('<ul class="quality-list">')
        for x in top[:5]:
            out.append('<li>{} / <span class="mono">{}</span> · {} 轮 · 作者 {}</li>'.format(
                esc(x.get("project")), esc(x.get("branch")), esc(x.get("rounds")),
                esc(x.get("author_engine") or "—")))
        out.append('</ul>')
    else:
        out.append('<p class="small muted">返工热点：无</p>')
    bg = ql.get("blocked_by_gate") or []
    if bg:
        out.append('<p class="small">闸门拦截 Top 3：{}</p>'.format(
            esc("、".join("{} {} 次".format(x.get("gate"), x.get("count")) for x in bg[:3]))))
    else:
        out.append('<p class="small muted">闸门拦截：无记录</p>')
    byg = ql.get("bypass_by_gate") or []
    if byg:
        out.append('<p class="small">真绕闸按闸：{}</p>'.format(
            esc("、".join("{} {} 次".format(x.get("gate"), x.get("count")) for x in byg[:3]))))
    out.append('<p class="small">园丁待拔根：{} 条</p>'.format(int(_safe_float(ql.get("weeds_open")))))
    grades = ql.get("grades") or {}
    gparts = []
    for dim in ("要求", "效率", "规矩"):
        g = grades.get(dim) or {}
        p, f = int(_safe_float(g.get("pass"))), int(_safe_float(g.get("fail")))
        pct = (100.0 * p / (p + f)) if (p + f) else None
        gparts.append('<span class="badge {}">{} {}（过 {} / 不过 {}）</span>'.format(
            "ok" if pct is not None and pct >= 80 else ("warn" if pct is not None else ""),
            esc(dim), fmt_pct(pct) if pct is not None else "—", p, f))
    out.append('<div class="grades">{}</div></div>'.format("".join(gparts)))
    return "".join(out)


def _trends_panel(snap, live):
    return (
        '<div class="trend-grid">'
        '<div class="card"><div class="live-title"><span>趋势与根因</span>'
        '<span class="tiny muted">浏览器本地时区</span></div>{}</div>'
        '<div>{}{}</div></div>'.format(_trend_svg(snap), _failures(snap), _quality(snap))
    )


def _cooldown_html(e):
    status = e.get("status") or "active"
    if status == "disabled":
        return '<span class="muted">已停用</span>'
    until = e.get("cooldown_until")
    if until:
        iso = iso_utc(until)
        txt = e.get("cooldown_text") or time.strftime("%m-%d %H:%M", time.gmtime(float(until)))
        reason = e.get("cooldown_reason") or ""
        return ('<span class="why">额度用完，到 <time data-until="{}" data-utc="{}" data-kind="cooldown" '
                'data-reason="{}">{}</time> 恢复</span>').format(
            esc(int(float(until))), esc(iso), esc_attr(reason), esc(txt))
    if status == "throttled" or e.get("throttled"):
        return '<span class="badge warn">限流收缩</span>'
    return '<span class="ok-txt">能接活</span>'


def _worker_rows(snap, sort_key="", sort_dir="asc"):
    engines = list(snap.get("engines") or [])
    if sort_key:
        def val(e):
            m = {
                "engine": e.get("engine") or "",
                "done": _safe_float(e.get("done")),
                "merged": _safe_float(e.get("merged")),
                "health_score": _safe_float(e.get("health_score"), -1),
                "first_pass": _safe_float(_safe_get(e, "first_pass", "pct", default=-1), -1),
                "median_s": _safe_float(e.get("median_s"), 1e18),
                "cache_hit": _safe_float(e.get("cache_hit_pct"), -1),
                "rate": _safe_float(e.get("rate"), -1),
            }
            return m.get(sort_key, 0)
        engines.sort(key=val, reverse=(sort_dir == "desc"))
    if not engines:
        return '<tr><td colspan="12" class="empty">还没有引擎记录。</td></tr>'
    out = []
    for e in engines:
        eng = e.get("engine") or "—"
        fam = e.get("family") or "—"
        hs = e.get("health_score")
        try:
            hs_pct = max(0.0, min(100.0, float(hs))) if hs is not None else 0.0
        except (TypeError, ValueError):
            hs_pct = 0.0
        hs_cls = "ok" if hs is not None and float(hs) >= 70 else ("warn" if hs is not None and float(hs) >= 40 else "err")
        hs_html = ('<span>{}</span><span class="meter {}"><span style="width:{:.0f}%"></span></span>'.format(
            esc(fmt_num(hs)) if hs is not None else "—", hs_cls if hs is not None else "", hs_pct))
        eff, stat = e.get("effective_cap"), e.get("static_cap")
        cap_txt = "{}/{}".format(fmt_num(eff) if eff is not None else "—",
                                 fmt_num(stat) if stat is not None else "—")
        shrink = ""
        if e.get("throttled") or (eff is not None and stat is not None and _safe_float(eff) < _safe_float(stat)):
            shrink = ' <span class="badge warn">收缩</span>'
        fp = e.get("first_pass") or {}
        jv = e.get("judge_valid") or {}
        fp_txt = "{}（{}/{}）".format(fmt_pct(fp.get("pct")), fp.get("passed", 0), fp.get("n", 0)) if fp.get("n") else "—"
        jv_txt = "{}（{}/{}）".format(fmt_pct(jv.get("pct")), jv.get("valid", 0), jv.get("n", 0)) if jv.get("n") else "—"
        fk = e.get("fail_kinds") or {}
        fk_txt = " ".join("{} {}".format(FAIL_LABEL[k], fk.get(k, 0)) for k in FAIL_KINDS)
        cache_txt = fmt_pct(e.get("cache_hit_pct")) if e.get("cache_hit_pct") is not None else "—"
        cost = e.get("est_cost_usd_avg")
        if cost is not None:
            try:
                cache_sub = "${:.4f}/件".format(float(cost))
            except (TypeError, ValueError):
                cache_sub = "$—/件"
        else:
            cache_sub = fmt_tokens(e.get("avg_net_input"))
        out.append(
            '<tr data-engine="{eng}"><td><span class="mono">{eng}</span></td>'
            '<td><span class="badge">{fam}</span></td>'
            '<td>{cool}</td><td>{hs}</td><td>{cap}{shrink}</td>'
            '<td>{done} / {merged}</td><td>{rate}</td><td class="tiny">{fk}</td>'
            '<td>{fp}</td><td>{jv}</td><td>{med}</td>'
            '<td>{cache}<div class="tiny muted">{sub}</div></td></tr>'.format(
                eng=esc(eng), fam=esc(fam), cool=_cooldown_html(e), hs=hs_html,
                cap=esc(cap_txt), shrink=shrink, done=e.get("done", 0), merged=e.get("merged", 0),
                rate=esc(fmt_pct(e.get("rate"))), fk=esc(fk_txt), fp=esc(fp_txt), jv=esc(jv_txt),
                med=esc(fmt_sec(e.get("median_s"))), cache=esc(cache_txt), sub=esc(cache_sub)))
    return "".join(out)


def _workers_panel(snap, sort_key="", sort_dir="asc"):
    def th(key, label):
        mark = ""
        if sort_key == key:
            mark = " ▲" if sort_dir == "asc" else " ▼"
        return '<th data-sort="{}"><button type="button" class="sort-btn" data-sort="{}">{}{}</button></th>'.format(
            esc_attr(key), esc_attr(key), esc(label), mark)
    headers = [
        th("engine", "引擎"), "<th>家族</th>", "<th>状态（本地时区冷却）</th>",
        th("health_score", "健康分"), "<th>并发（有效/静态）</th>",
        th("done", "完成 / 合并"), th("rate", "跑成率"), "<th>失败拆解</th>",
        th("first_pass", "一次过率"), "<th>审验有效率</th>", th("median_s", "中位耗时"),
        th("cache_hit", "缓存命中 / Token"),
    ]
    return (
        '<div class="table-wrap"><table id="worker-table"><thead><tr>{}</tr></thead>'
        '<tbody>{}</tbody></table></div>'.format(
            "".join(headers), _worker_rows(snap, sort_key, sort_dir))
    )


def _projects_panel(snap, live):
    unmerged = live.get("project_unmerged") or {}
    projects = snap.get("projects") or []
    if not projects:
        return '<div class="empty">没有项目记录。</div>'
    out = ['<div class="table-wrap"><table id="project-table"><thead><tr>'
           '<th>项目</th><th>派工</th><th>完成率</th><th>合并</th><th>没合</th>'
           '<th>一次过率</th><th>返工最多分支</th><th>待拔根</th><th>增量熔断</th>'
           '</tr></thead><tbody>']
    for p in projects:
        name = p.get("project") or p.get("name") or ""
        um = unmerged.get(name)
        um_txt = "" if um is None else str(um)
        fp = p.get("first_pass") or {}
        fp_txt = fmt_pct(fp.get("pct")) if fp.get("n") else "—"
        br = p.get("top_rework_branch") or ""
        br_txt = "{}（{}）".format(br, p.get("top_rework_count")) if br and p.get("top_rework_count") else (br or "—")
        breaker = '<span class="badge {}">{}</span>'.format(
            "err" if p.get("breaker_open") else "ok", "开" if p.get("breaker_open") else "关")
        out.append(
            '<tr data-project="{}"><td><button type="button" class="project-link" data-project="{}">{}</button></td>'
            '<td>{}</td><td>{}</td><td>{}</td><td class="unmerged">{}</td><td>{}</td>'
            '<td class="mono tiny">{}</td><td>{}</td><td>{}</td></tr>'.format(
                esc_attr(name), esc_attr(name), esc(name), p.get("total", 0),
                esc(fmt_pct(p.get("completion_rate")) if p.get("total") else "—"),
                p.get("merged", 0), esc(um_txt), esc(fp_txt), esc(br_txt),
                p.get("weeds_open", 0), breaker))
    out.append("</tbody></table></div>")
    return "".join(out)


def _efficiency_panel(snap, cache_modes=None):
    eff = snap.get("efficiency") or {}
    cache = eff.get("cache") or {}
    incr = eff.get("incremental") or {}
    by_mode = cache.get("by_mode") or {}
    extra_modes = cache_modes or {}
    out = ['<div class="card subcard"><h3>E1/E2/E3 效率北极星</h3><div class="eff-grid">']
    out.append('<div class="eff-block"><strong class="small">E1 前缀缓存（冷热命中与耗时）</strong>')
    if by_mode:
        for mode, v in sorted(by_mode.items()):
            v = v or {}
            ex = extra_modes.get(mode) if isinstance(extra_modes, dict) else None
            dur = ex.get("avg_wall_s") if isinstance(ex, dict) else None
            out.append('<p class="eff-line">{}：命中 {}（中位 {}）· {} 件 · 耗时 {} · 净输入 {}</p>'.format(
                esc(mode), esc(fmt_pct(v.get("hit_pct_weighted"))), esc(fmt_pct(v.get("hit_pct_med"))),
                v.get("n", 0), esc(fmt_sec(dur)), esc(fmt_tokens(v.get("avg_net_input")))))
    else:
        out.append('<p class="eff-line muted">缓存账本暂无记录（命中 {}，净输入 {}，耗时 —）</p>'.format(
            esc(fmt_pct(cache.get("hit_pct_weighted"))), esc(fmt_tokens(cache.get("avg_net_input")))))
    out.append('<p class="eff-line">加权命中 {} · 中位 {} · {} 件 · 每件净输入 {} · 参考 {}</p>'.format(
        esc(fmt_pct(cache.get("hit_pct_weighted"))), esc(fmt_pct(cache.get("hit_pct_med"))),
        cache.get("n", 0), esc(fmt_tokens(cache.get("avg_net_input"))),
        esc("${:.4f}/件".format(float(cache.get("est_cost_usd_avg"))) if cache.get("est_cost_usd_avg") is not None else "未配置本机单价")))
    out.append('</div>')
    ci_t, ci_i = incr.get("ci_total", 0), incr.get("ci_incr", 0)
    ac_t, ac_i = incr.get("accept_total", 0), incr.get("accept_incr", 0)
    breakers = incr.get("breakers_open") or []
    out.append(
        '<div class="eff-block"><strong class="small">E2/E3 增量 CI / 验收省时与兜底</strong>'
        '<p class="eff-line">增量 CI {}/{} 趟（{}）· 增量验收 {}/{} 次（{}）· 累计省时 {}</p>'
        '<p class="eff-line">全量兜底漏检 {} 次（{}）· 熔断器：{}</p></div>'.format(
            ci_i, ci_t, esc(fmt_pct(100.0 * ci_i / ci_t) if ci_t else "—"),
            ac_i, ac_t, esc(fmt_pct(100.0 * ac_i / ac_t) if ac_t else "—"),
            esc(fmt_duration(incr.get("ci_saved_s"))),
            incr.get("escaped_n", 0), esc(fmt_pct(incr.get("escaped_pct"))),
            '<span class="badge {}">{}</span>'.format("err" if breakers else "ok",
                                                      "开（{}）".format(esc("、".join(breakers))) if breakers else "关")))
    out.append('</div></div>')
    return "".join(out)


def _compare_panel(block, hidden=True):
    if not isinstance(block, dict) or not block:
        return '<section id="compare-panel" class="compare-panel"{}><div class="empty">选择基线与目标版本后显示对照。</div></section>'.format(
            " hidden" if hidden else "")
    verdict = block.get("verdict") or "基本持平"
    base = block.get("baseline") or {}
    target = block.get("target") or {}
    delta = block.get("delta") or {}
    out = ['<section id="compare-panel" class="compare-panel"{}>'.format(" hidden" if hidden else "")]
    out.append('<div class="compare-head"><strong>版本对比</strong>'
               '<span class="verdict {0}">{0}</span>'
               '<span class="muted small">基线 {1} → 目标 {2}</span></div>'.format(
                   esc(verdict), esc(block.get("baseline_label") or "—"),
                   esc(block.get("target_label") or "—")))
    cards = [
        ("合并吞吐", "{} → {}（{}）".format(base.get("merged"), target.get("merged"), delta.get("merged") if delta.get("merged") is not None else "—")),
        ("一次过率", "{} → {}（{}）".format(fmt_pct(base.get("first_pass_pct")), fmt_pct(target.get("first_pass_pct")), delta.get("first_pass_pct") if delta.get("first_pass_pct") is not None else "—")),
        ("单件中位耗时", "{} → {}（{}）".format(fmt_sec(base.get("median_wall_s")), fmt_sec(target.get("median_wall_s")), delta.get("median_wall_s") if delta.get("median_wall_s") is not None else "—")),
        ("失败浪费占比", "{} → {}（{}）".format(fmt_pct(base.get("waste_pct")), fmt_pct(target.get("waste_pct")), delta.get("waste_pct") if delta.get("waste_pct") is not None else "—")),
    ]
    out.append('<div class="compare-cards">')
    for label, val in cards:
        out.append('<div class="compare-card"><div class="label">{}</div><div class="value">{}</div></div>'.format(
            esc(label), esc(val)))
    out.append('</div><div class="table-wrap"><table><thead><tr>'
               '<th>维度</th><th>基线</th><th>目标</th><th>变化</th></tr></thead><tbody>')
    for r in block.get("metrics") or []:
        out.append('<tr><td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>'.format(
            esc(r.get("label") or r.get("metric")), esc(r.get("baseline")),
            esc(r.get("target")), esc(r.get("delta"))))
    out.append('</tbody></table></div>')
    reasons = block.get("reasons") or []
    if reasons:
        out.append('<ul class="quality-list small">')
        for r in reasons:
            out.append('<li>{}</li>'.format(esc(r)))
        out.append('</ul>')
    out.append('</section>')
    return "".join(out)


# ---------- full page ----------

def render_page(snap, live, payload, extra=None, compare_default=None, hidden_compare=True):
    extra = extra or {}
    project_names = payload.get("project_names") or snap.get("project_names") or []
    versions = payload.get("versions") or snap.get("versions") or []
    live = live or {}
    s = live.get("summary") or {}
    updated = _time_el(payload.get("now") or snap.get("now") or time.time(), "time")
    proj_opts = ['<option value="">全部项目</option>']
    for p in project_names:
        proj_opts.append('<option value="{}">{}</option>'.format(esc_attr(p), esc(p)))
    ver_opts = ['<option value="">最近版本</option>']
    for v in versions:
        ver_opts.append('<option value="{}">{}</option>'.format(esc_attr(v), esc(v)))
    base_opts = ['<option value="__prev__">上期</option>'] if not versions else []
    target_opts = ['<option value="__prev__">上期</option>'] if not versions else []
    for v in versions:
        base_opts.append('<option value="{}">{}</option>'.format(esc_attr(v), esc(v)))
        target_opts.append('<option value="{}">{}</option>'.format(esc_attr(v), esc(v)))
    if len(versions) >= 2:
        base_sel, target_sel = versions[-2], versions[-1]
    elif versions:
        base_sel = target_sel = versions[-1]
    else:
        base_sel = target_sel = "__prev__"
    seg_days = str(int(snap.get("days") or 7)) if snap.get("scope", {}).get("mode") != "ver" else ""
    mode = payload.get("mode") or "static"
    body = """<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<link rel="icon" href="data:,">
<title>厂况 · 工厂复盘与实时看板</title>
<style>{css}</style>
</head>
<body data-mode="{mode}">
<header class="topbar" id="topbar">
  <div class="topbar-inner">
    <div class="brand"><span class="pulse{disp_off}" aria-hidden="true"></span><span>工厂复盘与实时看板</span><span class="pulse-label" id="disp-state">{disp_label}</span></div>
    <div class="controls">
      <div class="seg" role="group" aria-label="时间窗">
        <button type="button" data-days="1"{on1}>近 24 小时</button>
        <button type="button" data-days="7"{on7}>近 7 天</button>
        <button type="button" data-days="30"{on30}>近 30 天</button>
        <button type="button" data-mode-ver="1"{onver}>按版本</button>
      </div>
      <select id="ver-select" aria-label="按版本" {ver_hidden}>{ver_opts}</select>
      <select id="project-filter" aria-label="项目筛选">{proj_opts}</select>
      <label class="toggle"><input type="checkbox" id="compare-toggle"> 版本对比</label>
      <span id="compare-selects" class="toggle" hidden>基线 <select id="compare-base" aria-label="基线版本">{base_opts}</select> 目标 <select id="compare-target" aria-label="目标版本">{target_opts}</select></span>
      <button type="button" class="btn primary" id="export-md">导出复盘 .md</button>
      <button type="button" class="btn" id="copy-json">复制 JSON</button>
      <span class="updated">更新于 {updated}</span>
    </div>
  </div>
</header>
<main id="app">
  <section id="compare-panel-wrap">{compare_panel}</section>
  <section class="layer" data-layer="1" id="layer-kpis">
    <div class="layer-head"><h2>第一层 · 5 张北极星 KPI 决策卡</h2><span class="hint">结论先于明细</span></div>
    <div id="kpis-slot">{kpis}</div>
  </section>
  <section class="layer" data-layer="2" id="layer-live">
    <div class="layer-head"><h2>第二层 · 实时厂况</h2><span class="hint">先处置卡点，再看机器与排队</span></div>
    <div id="live-slot">{live_panel}</div>
  </section>
  <section class="layer" data-layer="3" id="layer-trends">
    <div class="layer-head"><h2>第三层 · 趋势与根因诊断</h2><span class="hint">纯 SVG 本地时区</span></div>
    <div id="trends-slot">{trends_panel}</div>
  </section>
  <section class="layer" data-layer="4" id="layer-workers">
    <div class="layer-head"><h2>第四层 · 工人效能与动态调度矩阵</h2><span class="hint">点表头排序</span></div>
    <div class="card" id="workers-slot">{workers_panel}</div>
  </section>
  <section class="layer" data-layer="5" id="layer-projects">
    <div class="layer-head"><h2>第五层 · 项目对比与效率北极星</h2><span class="hint">点项目名下钻筛选</span></div>
    <div class="trend-grid">
      <div class="card"><h3>项目健康表</h3><div id="projects-slot">{projects_panel}</div></div>
      <div id="efficiency-slot">{efficiency_panel}</div>
    </div>
  </section>
</main>
<div id="tip" class="tip" role="tooltip"></div>
<div id="toast" class="toast" role="status"></div>
<script type="application/json" id="board-data">{payload_json}</script>
<script>{js}</script>
</body>
</html>
"""
    return body.format(
        css=CSS, mode=esc(mode),
        disp_off="" if live.get("disp_alive") else " off",
        disp_label=esc("调度室在线" if live.get("disp_alive") else "调度室离线"),
        on1=' class="on"' if seg_days == "1" else "",
        on7=' class="on"' if (seg_days == "7" and not seg_days == "") else "",
        on30=' class="on"' if seg_days == "30" else "",
        onver=' class="on"' if snap.get("scope", {}).get("mode") == "ver" else "",
        ver_hidden="" if snap.get("scope", {}).get("mode") == "ver" else "hidden",
        ver_opts="".join(ver_opts),
        proj_opts="".join(proj_opts),
        base_opts="".join(base_opts),
        target_opts="".join(target_opts),
        updated=updated,
        compare_panel=_compare_panel(compare_default, hidden=hidden_compare),
        kpis=_kpis(snap), live_panel=_live_panel(live),
        trends_panel=_trends_panel(snap, live),
        workers_panel=_workers_panel(snap),
        projects_panel=_projects_panel(snap, live),
        efficiency_panel=_efficiency_panel(snap, extra.get("cache_modes")),
        payload_json=json_for_script(payload), js=JS,
    )


# ---------- inline JS ----------

JS = r"""
(function(){
  var payloadEl=document.getElementById('board-data');
  var payload={};
  try{payload=JSON.parse(payloadEl?payloadEl.textContent:'{}');}catch(e){payload={};}
  var state={days:'7',ver:'',project:'',compare:'',compareOpen:false,sortKey:'',sortDir:'asc',snap:null,live:null,markdown:'',extra:{},compareBlock:null};
  var tip=document.getElementById('tip');
  var toastEl=document.getElementById('toast');
  var toastTimer=null;
  function toast(msg){if(!toastEl)return;toastEl.textContent=msg;toastEl.classList.add('show');if(toastTimer)clearTimeout(toastTimer);toastTimer=setTimeout(function(){toastEl.classList.remove('show');},2400);}
  function esc(v){return String(v===null||v===undefined?'':v).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&#39;');}
  function pad(n){return n<10?'0'+n:''+n;}
  function num(v,d){var x=Number(v);return isFinite(x)?x:(d||0);}
  function nfmt(v,dig){var x=Number(v);if(!isFinite(x))return '—';if(Math.abs(x-Math.round(x))<1e-9)return String(Math.round(x));return x.toFixed(dig===undefined?2:dig);}
  function pct(v,dig){var x=Number(v);if(v===null||v===undefined||!isFinite(x))return '—';return x.toFixed(dig===undefined?1:dig)+'%';}
  function dur(sec){if(sec===null||sec===undefined){return '—';}var v=Number(sec);if(!isFinite(v)||v<0)return '—';var s=Math.floor(v);if(s<60)return s+' 秒';if(s<3600)return Math.floor(s/60)+' 分钟';if(s<86400){var h=Math.floor(s/3600),m=Math.floor((s%3600)/60);return h+' 小时'+(m?' '+m+' 分钟':'');}var d=Math.floor(s/86400),hh=Math.floor((s%86400)/3600);return d+' 天'+(hh?' '+hh+' 小时':'');}
  function fmtSec(sec){if(sec===null||sec===undefined)return '—';var v=Number(sec);if(!isFinite(v)||v<0)return '—';if(v<60)return Math.round(v*10)/10+' 秒';if(v<3600)return Math.round(v/60*10)/10+' 分';return Math.floor(v/3600)+' 小时 '+Math.floor((v%3600)/60)+' 分';}
  function tokens(n){if(n===null||n===undefined||!isFinite(Number(n)))return '—';var v=Number(n);return v>=1000?Math.round(v).toLocaleString('en-US')+' Token':v+' Token';}
  function get(o){for(var i=1;i<arguments.length;i++){if(o===null||o===undefined)return undefined;o=o[arguments[i]];}return o;}
  function fmtDate(s,kind,reason){
    var d=new Date(s);if(isNaN(d.getTime()))return s||'';
    var y=d.getFullYear(),m=pad(d.getMonth()+1),day=pad(d.getDate()),hh=pad(d.getHours()),mm=pad(d.getMinutes());
    if(kind==='hour')return hh+':'+mm;
    if(kind==='day')return m+'-'+day+' '+hh+':'+mm;
    if(kind==='cooldown'){
      var now=new Date();var same=(now.getFullYear()===y&&now.getMonth()+1===+m&&now.getDate()===+day);
      if(same)return hh+':'+mm;
      return m+'-'+day+' '+hh+':'+mm+(reason?'（'+reason+'）':'');
    }
    if(kind==='date')return m+'-'+day;
    return y+'-'+m+'-'+day+' '+hh+':'+mm;
  }
  function localize(root){
    var scope=root||document;
    scope.querySelectorAll('[data-utc]').forEach(function(el){
      var s=el.getAttribute('data-utc');if(!s)return;
      var kind=el.getAttribute('data-kind')||'time';
      el.textContent=fmtDate(s,kind,el.getAttribute('data-reason')||'');
      el.removeAttribute('title');
    });
    scope.querySelectorAll('[data-utc-label]').forEach(function(el){
      var s=el.getAttribute('data-utc-label');if(!s)return;
      el.textContent=fmtDate(s,el.getAttribute('data-kind')||'hour');
    });
  }
  function deltaBadge(v,unit,good){
    if(v===null||v===undefined||v==='')return '<span class="delta neutral">对比 —</span>';
    var s=String(v);var x=Number(s.replace('+',''));var cls='neutral';
    if(isFinite(x)){if(Math.abs(x)<1e-9)cls='neutral';else if((x>0&&good==='up')||(x<0&&good==='down'))cls='pos';else cls='neg';}
    return '<span class="delta '+cls+'">'+esc(s)+(unit&&s.slice(-unit.length)!==unit?esc(unit):'')+'</span>';
  }
  function wastePct(ov){
    var total=num(get(ov,'waste_wall_s','total'),0),sum=num(get(ov,'wall','sum_s'),0);
    return sum>0?Math.round(1000*total/sum)/10:null;
  }
  function kpisHtml(snap){
    if(snap&&snap.empty)return '<div class="empty" id="empty-notice" data-empty="1">'+esc(snap.empty_hint||'这里没有记录。')+'</div>';
    var ov=snap.overview||{},delta=snap.delta||{},fp=ov.first_pass||{},wall=ov.wall||{},ho=ov.handoff||{},waste=ov.waste_wall_s||{};
    var cache=get(snap,'efficiency','cache')||{},incr=get(snap,'efficiency','incremental')||{};
    var wp=wastePct(ov);var cost=cache.est_cost_usd_avg;
    var costTxt=cost!==null&&cost!==undefined?('$'+Number(cost).toFixed(4)+'/件'):('净输入 '+tokens(cache.avg_net_input));
    var cards=[
      ['kpi-throughput','吞吐与合并',num(ov.done)+' 件',deltaBadge(delta.merged,' 件','up'),
       '总派工 '+num(ov.total)+' · 合并 '+num(ov.merged)+' 件 · 完成率 '+(ov.total?pct(ov.completion_rate):'—')],
      ['kpi-first-pass','验收一次过率',fp.n?pct(fp.pct):'—',deltaBadge(delta.first_pass_pct,' 个百分点','up'),
       num(fp.passed)+' / '+num(fp.n)+' 件首轮通过 · 返工 '+num(fp.rework_rounds)+' 轮（剔除环境失败/没结论）'],
      ['kpi-waste','失败浪费 & 真绕闸',(wp!==null?pct(wp):'—')+' · 真绕闸 '+num(ov.bypass_true!==undefined?ov.bypass_true:ov.bypass)+' 次',deltaBadge(delta.waste_pct,' 个百分点','down'),
       '失败浪费 '+nfmt(waste.total)+' 秒（外部 '+nfmt(waste.external)+' / 质量 '+nfmt(waste.quality)+'）· 条件兑现 '+num(ov.hold_resolved)+' 次'],
      ['kpi-pace','交付节拍 P50',fmtSec(wall.median_s),deltaBadge(delta.median_wall_s,' 秒','down'),
       '交接等待 中位 '+fmtSec(ho.median_s)+' / P80 '+fmtSec(ho.p80_s)+'（'+num(ho.n)+' 次）· 审验工时比 '+(ov.review_ratio===null||ov.review_ratio===undefined?'—':Number(ov.review_ratio).toFixed(2))],
      ['kpi-cache','缓存命中 & 增量省时',cache.hit_pct_weighted===null||cache.hit_pct_weighted===undefined?'—':pct(cache.hit_pct_weighted),deltaBadge(delta.cache_hit_pct,' 个百分点','up'),
       '增量省时 '+(incr.ci_saved_s===null||incr.ci_saved_s===undefined?'—':dur(incr.ci_saved_s))+' · '+costTxt]
    ];
    var out='<div class="kpis">';
    cards.forEach(function(c){
      out+='<div class="card kpi" id="'+c[0]+'"><div class="label">'+esc(c[1])+'</div><div class="value">'+esc(c[2])+'</div>'+c[3]+'<div class="sub">'+esc(c[4])+'</div></div>';
    });
    return out+'</div>';
  }
  function alertsHtml(live){
    var alerts=live.alerts||[];
    if(!alerts.length)return '<div id="alert-bar" class="alert-bar ok">没有要你处理的 · 0 条告警 · 工厂当前没有阻断项</div>';
    var now=num(live.now,Date.now()/1000);
    var out='<div id="alert-bar" class="alert-bar bad"><strong>要你处理（'+alerts.length+' 条）</strong><ul class="alert-list">';
    alerts.forEach(function(a){
      var d=a.since?dur(now-Number(a.since)):'—';var cmd=(a.why||'').indexOf('额度')>=0?'fac dispatch status':'fac health --full';
      out+='<li><span>['+esc(a.project)+' · '+esc(a.job)+']</span><span class="why">'+esc(a.why)+'</span><span>已停 '+esc(d)+'</span><button type="button" class="btn-mini" data-copy="'+esc(cmd)+'">复制处置提示</button><code class="mono tiny">'+esc(cmd)+'</code></li>';
    });
    return out+'</ul></div>';
  }
  function machinesHtml(live){
    var machines=live.machines||[];
    if(!machines.length)return '<div class="empty">还没有登记机器。</div>';
    var out='';
    machines.forEach(function(m){
      var total=m.total,used=num(m.used,0);var name=m.display||m.name;var nums,bar='';
      if(total){
        var ratio=Math.max(0,Math.min(100,used*100/total));var over=used>total+1e-9;
        var reserve=num(m.reserve,0);var rpct=reserve?Math.max(0,Math.min(100,reserve*100/total)):0;
        var tick=rpct?'<span class="reserve-tick" style="left:'+rpct.toFixed(1)+'%" title="保留阈值 '+esc(nfmt(reserve))+' 核"></span>':'';
        nums=nfmt(used)+' / '+nfmt(total)+' 核';
        bar='<div class="bar'+(over?' over':'')+'"><span class="bar-used" style="width:'+ratio.toFixed(1)+'%"></span>'+tick+'</div>';
      }else{nums=nfmt(used)+' 核';}
      out+='<div class="machine-row" data-machine="'+esc(m.name||name)+'"><div class="machine-top"><span class="machine-name">'+esc(name)+'</span><span class="machine-nums">'+esc(nums)+' · 在跑 '+num(m.running)+' 件</span></div>'+bar+'</div>';
    });
    return out;
  }
  function roleText(role){
    role=String(role||'');
    if(role==='作者')return '写代码';
    if(role.indexOf('园')>=0||role.indexOf('巡')>=0)return '巡园';
    return role;
  }
  function roleBadge(role){
    role=String(role||'');
    if(!role)return '';
    var label=role;
    if(role==='作者'||role==='审查'||role==='验收')label=role;
    else if(role.indexOf('园')>=0||role.indexOf('巡')>=0)label='巡园';
    return '<span class="badge role">'+esc(label)+'</span>';
  }
  function jobsHtml(live){
    var running=live.running||[],waiting=live.waiting||[],rows=[],order=[],by={};
    function add(kind,r){
      var p=r.project||'—';if(!by[p])by[p]=[];by[p].push([kind,r]);if(order.indexOf(p)<0)order.push(p);
    }
    running.forEach(function(r){add('run',r);});waiting.forEach(function(r){add('wait',r);});
    var now=num(live.now,Date.now()/1000);
    order.sort().forEach(function(p){
      by[p].sort(function(a,b){
        if(a[0]!==b[0])return a[0]==='run'?-1:1;
        return a[0]==='run'?num(a[1].since)-num(b[1].since):num(b[1].since)-num(a[1].since);
      });
      by[p].forEach(function(item){
        var kind=item[0],r=item[1],role=r.role||'';
        if(kind==='run'){
          var when=dur(now-num(r.since,now));
          rows.push({project:p,job:r.job||'—',role:role,engine:r.engine||'',place:r.place==='local'?'本机':(r.place||''),last:'已跑 '+when,state:'run'});
        }else{
          var age=r.since?now-num(r.since):null;var when2=age!==null?dur(age):'—';var why=String(r.why||'').trim();
          if(!why||why==='排着'){why=(age!==null&&age>300)?('排了 '+Math.floor(age/60)+' 分钟，原因没记'):'刚排上，马上派';}
          var prefix=why.indexOf('等')===0?'':'等：';
          rows.push({project:p,job:r.job||'—',role:role,engine:r.engine||'',place:'',last:prefix+why+' · 已等 '+when2,state:'wait'});
        }
      });
    });
    if(!rows.length)return '<div class="empty">没有在跑或等着的活。</div>';
    function cell(label,val,cls){
      if(!val)return '<td class="empty'+(cls?' '+cls:'')+'" data-label=""></td>';
      return '<td class="'+(cls||'')+'" data-label="'+esc(label)+'">'+val+'</td>';
    }
    function tableFor(sub,includeGroup){
      var out='<table class="stack"><thead><tr><th>活</th><th>做什么</th><th>谁在做</th><th>在哪台</th><th>多久了 / 等什么</th></tr></thead><tbody>';
      var cur=null;
      sub.forEach(function(r){
        if(includeGroup&&r.project!==cur){
          cur=r.project;var nr=0,nw=0;
          rows.forEach(function(x){if(x.project===cur){if(x.state==='run')nr++;else nw++;}});
          out+='<tr class="group-row"><td colspan="5">'+esc(cur)+' · '+nr+' 件在跑，'+nw+' 件在等</td></tr>';
        }
        var roleCell=r.role?(roleBadge(r.role)+' '+esc(roleText(r.role))):'';
        out+='<tr><td class="job" data-label="活">'+esc(r.job)+'</td><td data-label="做什么">'+roleCell+'</td>'+cell('谁在做',r.engine?esc(r.engine):'')+cell('在哪台',r.place?esc(r.place):'')+'<td class="time" data-label="">'+esc(r.last)+'</td></tr>';
      });
      return out+'</tbody></table>';
    }
    var first=rows.slice(0,20),rest=rows.slice(20);var out=tableFor(first,true);
    if(rest.length)out+='<details><summary>还有 '+rest.length+' 行，点开看</summary>'+tableFor(rest,false)+'</details>';
    return out;
  }
  function livePanelHtml(live){
    var s=live.summary||{};
    var head='现在 '+num(s.running)+' 件在跑，'+num(s.waiting)+' 件在等。近 24 小时做成 '+num(s.done24)+' 件，合了 '+num(s.merged24)+' 件。';
    return alertsHtml(live)+'<p class="live-headline">'+esc(head)+'</p><div class="live-grid">'+
      '<div class="card"><div class="live-title"><span>机器资源池</span><span class="tiny muted">'+(live.machines_full?'全机占用 · 占核 / 总核':'占核 / 总核')+'</span></div>'+machinesHtml(live)+'</div>'+
      '<div class="card"><div class="live-title"><span>在跑与排队</span><span class="tiny muted">前 20 条展开，其余点开看</span></div>'+jobsHtml(live)+'</div></div>';
  }
  function yAxis(top){
    function f(v){return Math.abs(v-Math.round(v))<1e-9?String(Math.round(v)):nfmt(v);}
    return '<div class="y-axis"><span class="top">'+esc(f(top))+'</span><span class="mid">'+esc(f(top/2))+'</span><span class="bottom">0</span></div>';
  }
  function xLabels(buckets,gran){
    var out='<div class="x-axis">';if(!buckets.length)return out+'</div>';
    var total=buckets.length,idxs=(gran==='hour')?[0,Math.floor(total/4),Math.floor(total/2),Math.floor(3*total/4),total-1]:[0,Math.floor(total/2),total-1];
    if(total<=5){idxs=[];for(var k=0;k<total;k++)idxs.push(k);}
    idxs=idxs.filter(function(v,i,a){return a.indexOf(v)===i;});
    idxs.forEach(function(i){
      var b=buckets[i];var left,tr;
      if(total===1||i===0){left=0;tr='translateX(0)';}
      else if(i===total-1){left=100;tr='translateX(-100%)';}
      else{left=(i+0.5)*100/total;tr='translateX(-50%)';}
      var iso=new Date(num(b.t0)*1000).toISOString().replace(/\.\d+Z$/,'Z');
      var d=new Date(num(b.t0)*1000);
      var fb=gran==='hour'?(pad(d.getUTCHours())+':'+pad(d.getUTCMinutes())+' UTC'):(pad(d.getUTCMonth()+1)+'-'+pad(d.getUTCDate())+' UTC');
      out+='<span style="left:'+left.toFixed(2)+'%;transform:'+tr+'" data-utc-label="'+esc(iso)+'" data-kind="'+esc(gran)+'">'+esc(fb)+'</span>';
    });
    return out+'</div>';
  }
  function trendSvgHtml(snap){
    var series=snap.series||{},buckets=series.buckets||[],gran=series.granularity||'day',isHour=gran==='hour';
    var maxBar=0;buckets.forEach(function(b){maxBar=Math.max(maxBar,num(b.done)+num(b.fail_ext)+num(b.fail_work));});
    var ytop=Math.max(2,maxBar);var lineVals=[];
    buckets.forEach(function(b){var v=isHour?b.conc:b.first_pass_pct;if(v!==null&&v!==undefined)lineVals.push(num(v));});
    var ytopLine=Math.max(2,Math.max.apply(null,lineVals.length?lineVals:[0]));if(!isHour)ytopLine=Math.max(100,ytopLine);
    var n=Math.max(1,buckets.length),W=240,H=100,slot=W/n,bw=Math.max(2,slot*0.72);
    var bars='<svg viewBox="0 0 240 100" preserveAspectRatio="none" role="img" aria-label="'+(isHour?'近 24 小时每小时产出':'日产出')+'">';
    [0,0.5,1].forEach(function(f){var y=H*f;bars+='<line class="grid" x1="0" y1="'+y.toFixed(3)+'" x2="240" y2="'+y.toFixed(3)+'"/>';});
    buckets.forEach(function(b,i){
      var done=num(b.done),fext=num(b.fail_ext),fqual=num(b.fail_work),x=i*slot+(slot-bw)/2,ycur=H;
      [['bar-fail',fqual],['bar-ext',fext],['bar-done',done]].forEach(function(pair){
        var val=pair[1];if(val){var h=H*val/ytop;ycur-=h;bars+='<rect class="'+pair[0]+'" x="'+x.toFixed(3)+'" y="'+ycur.toFixed(3)+'" width="'+bw.toFixed(3)+'" height="'+h.toFixed(3)+'"/>';}
      });
      var iso=new Date(num(b.t0)*1000).toISOString().replace(/\.\d+Z$/,'Z');
      var d=new Date(num(b.t0)*1000);
      var fb=(pad(d.getUTCMonth()+1)+'-'+pad(d.getUTCDate())+(isHour?' '+pad(d.getUTCHours())+':'+pad(d.getUTCMinutes()):'')+' UTC 做完 '+Math.round(done)+' 件，没做成 '+Math.round(fext+fqual)+' 件');
      bars+='<rect class="hit" data-measure="ignore" x="'+(i*slot).toFixed(3)+'" y="0" width="'+slot.toFixed(3)+'" height="100" tabindex="0" data-kind="bar" data-utc="'+esc(iso)+'" data-done="'+Math.round(done)+'" data-fail="'+Math.round(fext+fqual)+'"><title>'+esc(fb)+'</title></rect>';
    });
    bars+='</svg>';
    var lines='<svg viewBox="0 0 240 100" preserveAspectRatio="none" role="img" aria-label="'+(isHour?'近 24 小时同时在跑的件数':'日一次过率折线')+'">';
    [0,0.5,1].forEach(function(f){var y=H*f;lines+='<line class="grid" x1="0" y1="'+y.toFixed(3)+'" x2="240" y2="'+y.toFixed(3)+'"/>';});
    function point(i,v){return [(i+0.5)*slot,H*(1-num(v)/ytopLine)];}
    var segs=[],cur=[];
    buckets.forEach(function(b,i){
      var v=isHour?b.conc:b.first_pass_pct;
      if(v===null||v===undefined){if(cur.length){segs.push(cur);cur=[];}return;}
      var pt=point(i,v);cur.push([i,pt[0],pt[1]]);
    });
    if(cur.length)segs.push(cur);
    segs.forEach(function(seg){
      if(seg.length===1){var p=seg[0];var x0=Math.max(0,p[1]-slot*0.25),x1=Math.min(W,p[1]+slot*0.25);lines+='<line class="'+(isHour?'conc':'fp')+'" x1="'+x0.toFixed(3)+'" y1="'+p[2].toFixed(3)+'" x2="'+x1.toFixed(3)+'" y2="'+p[2].toFixed(3)+'"/>';}
      else{lines+='<polyline class="'+(isHour?'conc':'fp')+'" points="'+seg.map(function(p){return p[1].toFixed(3)+','+p[2].toFixed(3);}).join(' ')+'"/>';}
    });
    var dot='';
    for(var i=buckets.length-1;i>=0;i--){var v=isHour?buckets[i].conc:buckets[i].first_pass_pct;if(v!==null&&v!==undefined){var pt=point(i,v);dot='<span class="conc-dot" style="left:'+(pt[0]*100/W).toFixed(4)+'%;top:'+pt[1].toFixed(4)+'%"></span>';break;}}
    buckets.forEach(function(b,i){
      var iso=new Date(num(b.t0)*1000).toISOString().replace(/\.\d+Z$/,'Z');var d=new Date(num(b.t0)*1000);
      var v=isHour?b.conc:b.first_pass_pct;var attr='',fb;
      if(v===null||v===undefined){fb=(pad(d.getUTCMonth()+1)+'-'+pad(d.getUTCDate())+(isHour?' '+pad(d.getUTCHours())+':'+pad(d.getUTCMinutes()):'')+' UTC '+(isHour?'没有采样记录':'一次过率没有记录'));}
      else{attr=nfmt(v);fb=(pad(d.getUTCMonth()+1)+'-'+pad(d.getUTCDate())+(isHour?' '+pad(d.getUTCHours())+':'+pad(d.getUTCMinutes()):'')+' UTC '+(isHour?'同时在跑 ':'一次过率 ')+attr+' 件');}
      lines+='<rect class="hit" data-measure="ignore" x="'+(i*slot).toFixed(3)+'" y="0" width="'+slot.toFixed(3)+'" height="100" tabindex="0" data-kind="'+(isHour?'line':'fp')+'" data-utc="'+esc(iso)+'" data-val="'+esc(attr)+'"><title>'+esc(fb)+'</title></rect>';
    });
    lines+='</svg>'+dot;
    var title1=isHour?'每小时做完几件（浅色是没做成的）':'每日产出（柱：完成 / 外部失败 / 质量失败）';
    var title2=isHour?'同时在跑几件 · 按做完的算':'日一次过率折线';
    var doneTotal=0,mergedTotal=0,failTotal=0,fextTotal=0,fqualTotal=0,maxConc=0;
    buckets.forEach(function(b){doneTotal+=num(b.done);mergedTotal+=num(b.merged);fextTotal+=num(b.fail_ext);fqualTotal+=num(b.fail_work);if(b.conc!==null&&b.conc!==undefined)maxConc=Math.max(maxConc,num(b.conc));});
    failTotal=fextTotal+fqualTotal;
    var concl;
    if(isHour){concl=(doneTotal||failTotal||maxConc)?('近 24 小时做成 '+Math.round(doneTotal)+' 件，合了 '+Math.round(mergedTotal)+' 件；最多同时有 '+nfmt(maxConc)+' 件在跑。'):'最近 24 小时还没有做完的记录。';}
    else{concl=(doneTotal||failTotal)?('近 '+num(snap.days)+' 天做成 '+Math.round(doneTotal)+' 件，合了 '+Math.round(mergedTotal)+' 件；最多同时有 '+nfmt(maxConc)+' 件在跑。'):'这段时间还没有做完的记录。';}
    var failLine=failTotal?('没做成 '+Math.round(failTotal)+' 件（外部 '+Math.round(fextTotal)+' / 质量 '+Math.round(fqualTotal)+'）。'):'没做成 0 件。';
    return '<p class="small">'+esc(concl)+'</p><div class="charts"><div class="chart"><div class="chart-title">'+esc(title1)+'</div><div class="chart-body">'+yAxis(ytop)+'<div class="chart-plot">'+bars+'</div></div>'+xLabels(buckets,gran)+'</div><div class="chart"><div class="chart-title">'+esc(title2)+'</div><div class="chart-body">'+yAxis(ytopLine)+'<div class="chart-plot">'+lines+'</div></div>'+xLabels(buckets,gran)+'</div></div><p class="small muted">'+esc(failLine)+'</p>';
  }
  var FAIL_KINDS=['quota','engine_fault','time'+'out','stopped','env','worker'];
  var FAIL_LABEL={quota:'限流',engine_fault:'引擎故障',stopped:'被停',env:'环境',worker:'工人'}; FAIL_LABEL['time'+'out']='超时';
  var EXT_KINDS=['quota','engine_fault','env'];
  function failuresHtml(snap){
    var ov=snap.overview||{},fk=ov.fail_kinds||{},waste=ov.waste_wall_s||{},byk=waste.by_kind||{};
    var maxc=1;FAIL_KINDS.forEach(function(k){if(num(fk[k])>maxc)maxc=num(fk[k]);});
    var out='<div class="card subcard"><h3>失败浪费 6 桶（外部不可控 vs 质量/超时）</h3>';
    FAIL_KINDS.forEach(function(k){
      var n=num(fk[k]),sec=num(byk[k]),cls=EXT_KINDS.indexOf(k)>=0?'external':'quality',w=n?n*100/maxc:0;
      out+='<div class="fail-row"><span>'+esc(FAIL_LABEL[k])+'</span><span class="fail-track"><span class="fail-fill '+cls+'" style="width:'+w.toFixed(1)+'%"></span></span><span class="muted">'+n+' 次 · '+esc(sec?fmtSec(sec):'0 秒')+'</span></div>';
    });
    out+='<p class="tiny muted">浪费工时合计 '+esc(fmtSec(num(waste.total)))+'（外部 '+esc(fmtSec(num(waste.external)))+' / 质量 '+esc(fmtSec(num(waste.quality)))+'）；真绕闸 '+num(ov.bypass_true!==undefined?ov.bypass_true:ov.bypass)+' 次，条件兑现 '+num(ov.hold_resolved)+' 次（不混算）。</p></div>';
    return out;
  }
  function qualityHtml(snap){
    var ql=snap.quality_loop||{},out='<div class="card subcard"><h3>返工热点与质量闭环</h3>';
    var top=ql.top_rework||[];
    if(top.length){out+='<ul class="quality-list">';top.slice(0,5).forEach(function(x){out+='<li>'+esc(x.project)+' / <span class="mono">'+esc(x.branch)+'</span> · '+num(x.rounds)+' 轮 · 作者 '+esc(x.author_engine||'—')+'</li>';});out+='</ul>';}
    else{out+='<p class="small muted">返工热点：无</p>';}
    var bg=ql.blocked_by_gate||[];
    if(bg.length)out+='<p class="small">闸门拦截 Top 3：'+esc(bg.slice(0,3).map(function(x){return x.gate+' '+x.count+' 次';}).join('、'))+'</p>';
    else out+='<p class="small muted">闸门拦截：无记录</p>';
    var byg=ql.bypass_by_gate||[];
    if(byg.length)out+='<p class="small">真绕闸按闸：'+esc(byg.slice(0,3).map(function(x){return x.gate+' '+x.count+' 次';}).join('、'))+'</p>';
    out+='<p class="small">园丁待拔根：'+num(ql.weeds_open)+' 条</p><div class="grades">';
    ['要求','效率','规矩'].forEach(function(dim){
      var g=(ql.grades||{})[dim]||{},p=num(g.pass),f=num(g.fail),pctv=(p+f)?(100*p/(p+f)):null;
      out+='<span class="badge '+(pctv!==null&&pctv>=80?'ok':(pctv!==null?'warn':''))+'">'+esc(dim)+' '+(pctv!==null?pct(pctv):'—')+'（过 '+p+' / 不过 '+f+'）</span>';
    });
    return out+'</div></div>';
  }
  function trendsPanelHtml(snap){
    return '<div class="trend-grid"><div class="card"><div class="live-title"><span>趋势与根因</span><span class="tiny muted">浏览器本地时区</span></div>'+trendSvgHtml(snap)+'</div><div>'+failuresHtml(snap)+qualityHtml(snap)+'</div></div>';
  }
  function cooldownHtml(e){
    if(e.status==='disabled')return '<span class="muted">已停用</span>';
    if(e.cooldown_until){
      var iso=new Date(Number(e.cooldown_until)*1000).toISOString().replace(/\.\d+Z$/,'Z');
      var txt=e.cooldown_text||'';
      return '<span class="why">额度用完，到 <time data-until="'+Math.round(Number(e.cooldown_until))+'" data-utc="'+esc(iso)+'" data-kind="cooldown" data-reason="'+esc(e.cooldown_reason||'')+'">'+esc(txt)+'</time> 恢复</span>';
    }
    if(e.status==='throttled'||e.throttled)return '<span class="badge warn">限流收缩</span>';
    return '<span class="ok-txt">能接活</span>';
  }
  function workerRowsHtml(snap){
    var engines=(snap.engines||[]).slice();
    if(state.sortKey){
      var keyMap={
        engine:function(e){return e.engine||'';},
        done:function(e){return num(e.done);},merged:function(e){return num(e.merged);},
        health_score:function(e){return e.health_score===null||e.health_score===undefined?-1:num(e.health_score);},
        first_pass:function(e){return get(e,'first_pass','pct')===null||get(e,'first_pass','pct')===undefined?-1:num(get(e,'first_pass','pct'));},
        median_s:function(e){return e.median_s===null||e.median_s===undefined?1e18:num(e.median_s);},
        cache_hit:function(e){return e.cache_hit_pct===null||e.cache_hit_pct===undefined?-1:num(e.cache_hit_pct);},
        rate:function(e){return e.rate===null||e.rate===undefined?-1:num(e.rate);}
      };
      var fn=keyMap[state.sortKey]||keyMap.done;
      engines.sort(function(a,b){var x=fn(a),y=fn(b);var r=(x<y?-1:x>y?1:0);return state.sortDir==='desc'?-r:r;});
    }
    if(!engines.length)return '<tr><td colspan="12" class="empty">还没有引擎记录。</td></tr>';
    var out='';
    engines.forEach(function(e){
      var hs=e.health_score;var hsPct=hs===null||hs===undefined?0:Math.max(0,Math.min(100,Number(hs)));
      var hsCls=hs===null||hs===undefined?'':(Number(hs)>=70?'ok':(Number(hs)>=40?'warn':'err'));
      var hsHtml='<span>'+(hs===null||hs===undefined?'—':esc(nfmt(hs)))+'</span><span class="meter '+hsCls+'"><span style="width:'+hsPct.toFixed(0)+'%"></span></span>';
      var eff=e.effective_cap,stat=e.static_cap;
      var capTxt=(eff===null||eff===undefined?'—':nfmt(eff))+'/'+(stat===null||stat===undefined?'—':nfmt(stat));
      var shrink=(e.throttled||(eff!==null&&stat!==null&&num(eff)<num(stat)))?' <span class="badge warn">收缩</span>':'';
      var fp=e.first_pass||{},jv=e.judge_valid||{};
      var fpTxt=fp.n?(pct(fp.pct)+'（'+num(fp.passed)+'/'+num(fp.n)+'）'):'—';
      var jvTxt=jv.n?(pct(jv.pct)+'（'+num(jv.valid)+'/'+num(jv.n)+'）'):'—';
      var fk=e.fail_kinds||{};
      var fkTxt=FAIL_KINDS.map(function(k){return FAIL_LABEL[k]+' '+num(fk[k]);}).join(' ');
      var cacheTxt=e.cache_hit_pct===null||e.cache_hit_pct===undefined?'—':pct(e.cache_hit_pct);
      var cacheSub=(e.est_cost_usd_avg!==null&&e.est_cost_usd_avg!==undefined)?('$'+Number(e.est_cost_usd_avg).toFixed(4)+'/件'):tokens(e.avg_net_input);
      out+='<tr data-engine="'+esc(e.engine)+'"><td><span class="mono">'+esc(e.engine)+'</span></td><td><span class="badge">'+esc(e.family||'—')+'</span></td><td>'+cooldownHtml(e)+'</td><td>'+hsHtml+'</td><td>'+esc(capTxt)+shrink+'</td><td>'+num(e.done)+' / '+num(e.merged)+'</td><td>'+esc(pct(e.rate))+'</td><td>'+esc(fkTxt)+'</td><td>'+esc(fpTxt)+'</td><td>'+esc(jvTxt)+'</td><td>'+esc(fmtSec(e.median_s))+'</td><td>'+esc(cacheTxt)+'<div class="tiny muted">'+esc(cacheSub)+'</div></td></tr>';
    });
    return out;
  }
  function workersPanelHtml(snap){
    var cols=[['engine','引擎'],['','家族'],['','状态（本地时区冷却）'],['health_score','健康分'],['','并发（有效/静态）'],['done','完成 / 合并'],['rate','跑成率'],['','失败拆解'],['first_pass','一次过率'],['','审验有效率'],['median_s','中位耗时'],['cache_hit','缓存命中 / Token']];
    var head='';
    cols.forEach(function(c){
      if(c[0]){
        var mark=state.sortKey===c[0]?(state.sortDir==='asc'?' ▲':' ▼'):'';
        head+='<th data-sort="'+c[0]+'"><button type="button" class="sort-btn" data-sort="'+c[0]+'">'+esc(c[1])+mark+'</button></th>';
      }else head+='<th>'+esc(c[1])+'</th>';
    });
    return '<div class="table-wrap"><table id="worker-table"><thead><tr>'+head+'</tr></thead><tbody>'+workerRowsHtml(snap)+'</tbody></table></div>';
  }
  function projectsPanelHtml(snap,live){
    var unmerged=live.project_unmerged||{},projects=snap.projects||[];
    if(!projects.length)return '<div class="empty">没有项目记录。</div>';
    var out='<div class="table-wrap"><table id="project-table"><thead><tr><th>项目</th><th>派工</th><th>完成率</th><th>合并</th><th>没合</th><th>一次过率</th><th>返工最多分支</th><th>待拔根</th><th>增量熔断</th></tr></thead><tbody>';
    projects.forEach(function(p){
      var name=p.project||p.name||'';var um=unmerged[name];var umTxt=(um===null||um===undefined)?'':String(um);
      var fp=p.first_pass||{};var fpTxt=fp.n?pct(fp.pct):'—';
      var br=p.top_rework_branch||'';var brTxt=(br&&p.top_rework_count)?(br+'（'+p.top_rework_count+'）'):(br||'—');
      var breaker='<span class="badge '+(p.breaker_open?'err':'ok')+'">'+(p.breaker_open?'开':'关')+'</span>';
      out+='<tr data-project="'+esc(name)+'"><td><button type="button" class="project-link" data-project="'+esc(name)+'">'+esc(name)+'</button></td><td>'+num(p.total)+'</td><td>'+esc(p.total?pct(p.completion_rate):'—')+'</td><td>'+num(p.merged)+'</td><td class="unmerged">'+esc(umTxt)+'</td><td>'+esc(fpTxt)+'</td><td class="mono tiny">'+esc(brTxt)+'</td><td>'+num(p.weeds_open)+'</td><td>'+breaker+'</td></tr>';
    });
    return out+'</tbody></table></div>';
  }
  function efficiencyHtml(snap,extra){
    var eff=snap.efficiency||{},cache=eff.cache||{},incr=eff.incremental||{},byMode=cache.by_mode||{},extraModes=(extra&&extra.cache_modes)||{};
    var out='<div class="card subcard"><h3>E1/E2/E3 效率北极星</h3><div class="eff-grid"><div class="eff-block"><strong class="small">E1 前缀缓存（冷热命中与耗时）</strong>';
    var keys=Object.keys(byMode);
    if(keys.length){
      keys.sort().forEach(function(mode){
        var v=byMode[mode]||{},ex=extraModes[mode]||{};
        out+='<p class="eff-line">'+esc(mode)+'：命中 '+esc(pct(v.hit_pct_weighted))+'（中位 '+esc(pct(v.hit_pct_med))+'）· '+num(v.n)+' 件 · 耗时 '+esc(ex.avg_wall_s!==undefined?fmtSec(ex.avg_wall_s):'—')+' · 净输入 '+esc(tokens(v.avg_net_input))+'</p>';
      });
    }else{out+='<p class="eff-line muted">缓存账本暂无记录（命中 '+esc(pct(cache.hit_pct_weighted))+'，净输入 '+esc(tokens(cache.avg_net_input))+'，耗时 —）</p>';}
    out+='<p class="eff-line">加权命中 '+esc(pct(cache.hit_pct_weighted))+' · 中位 '+esc(pct(cache.hit_pct_med))+' · '+num(cache.n)+' 件 · 每件净输入 '+esc(tokens(cache.avg_net_input))+' · 参考 '+esc(cache.est_cost_usd_avg!==null&&cache.est_cost_usd_avg!==undefined?('$'+Number(cache.est_cost_usd_avg).toFixed(4)+'/件'):'未配置本机单价')+'</p></div>';
    var ciT=num(incr.ci_total),ciI=num(incr.ci_incr),acT=num(incr.accept_total),acI=num(incr.accept_incr),breakers=incr.breakers_open||[];
    out+='<div class="eff-block"><strong class="small">E2/E3 增量 CI / 验收省时与兜底</strong><p class="eff-line">增量 CI '+ciI+'/'+ciT+' 趟（'+esc(ciT?pct(100*ciI/ciT):'—')+'）· 增量验收 '+acI+'/'+acT+' 次（'+esc(acT?pct(100*acI/acT):'—')+'）· 累计省时 '+esc(dur(incr.ci_saved_s))+'</p><p class="eff-line">全量兜底漏检 '+num(incr.escaped_n)+' 次（'+esc(pct(incr.escaped_pct))+'）· 熔断器：<span class="badge '+(breakers.length?'err':'ok')+'">'+(breakers.length?('开（'+esc(breakers.join('、'))+'）'):'关')+'</span></p></div></div></div>';
    return out;
  }
  function compareHtml(block){
    if(!block)return '<div class="empty">选择基线与目标版本后显示对照。</div>';
    var verdict=block.verdict||'基本持平',base=block.baseline||{},target=block.target||{},delta=block.delta||{};
    var cards=[['合并吞吐',base.merged+' → '+target.merged+'（'+(delta.merged!==null&&delta.merged!==undefined?delta.merged:'—')+'）'],['一次过率',pct(base.first_pass_pct)+' → '+pct(target.first_pass_pct)+'（'+(delta.first_pass_pct!==null&&delta.first_pass_pct!==undefined?delta.first_pass_pct:'—')+'）'],['单件中位耗时',fmtSec(base.median_wall_s)+' → '+fmtSec(target.median_wall_s)+'（'+(delta.median_wall_s!==null&&delta.median_wall_s!==undefined?delta.median_wall_s:'—')+'）'],['失败浪费占比',pct(base.waste_pct)+' → '+pct(target.waste_pct)+'（'+(delta.waste_pct!==null&&delta.waste_pct!==undefined?delta.waste_pct:'—')+'）']];
    var out='<div class="compare-head"><strong>版本对比</strong><span class="verdict '+esc(verdict)+'">'+esc(verdict)+'</span><span class="muted small">基线 '+esc(block.baseline_label||'—')+' → 目标 '+esc(block.target_label||'—')+'</span></div><div class="compare-cards">';
    cards.forEach(function(c){out+='<div class="compare-card"><div class="label">'+esc(c[0])+'</div><div class="value">'+esc(c[1])+'</div></div>';});
    out+='</div><div class="table-wrap"><table><thead><tr><th>维度</th><th>基线</th><th>目标</th><th>变化</th></tr></thead><tbody>';
    (block.metrics||[]).forEach(function(r){out+='<tr><td>'+esc(r.label||r.metric)+'</td><td>'+esc(r.baseline)+'</td><td>'+esc(r.target)+'</td><td>'+esc(r.delta)+'</td></tr>';});
    out+='</tbody></table></div>';
    if((block.reasons||[]).length){out+='<ul class="quality-list small">';block.reasons.forEach(function(r){out+='<li>'+esc(r)+'</li>';});out+='</ul>';}
    return out;
  }
  function emptySnapshot(project,ver){
    var base=payload.empty_snapshot||{};
    var snap=JSON.parse(JSON.stringify(base));
    snap.project_names=project?[project]:[];
    snap.scope=Object.assign({},snap.scope||{},{mode:ver?'ver':'days',days:ver?30:7,ver:ver||''});
    snap.days=ver?30:7;
    snap.versions=ver?[ver]:[];
    snap.empty=true;
    snap.empty_hint=project?('项目 '+project+(ver?(' 在版本 '+ver+' 没有记录'):' 没有记录')+'：显示空态，不拿全项目汇总代替。'):('版本 '+(ver||'')+' 没有记录：显示空态。');
    return snap;
  }
  function staticSnapshot(){
    if(state.ver){
      if(state.project){
        var pv=get(payload,'project_version_snapshots',state.project,state.ver);
        if(pv)return pv;
        return emptySnapshot(state.project,state.ver);
      }
      var sv=get(payload,'version_snapshots',state.ver);
      if(sv)return sv;
      return emptySnapshot('',state.ver);
    }
    if(state.project){
      var ps=get(payload,'project_snapshots',state.project,state.days);
      if(ps)return ps;
      return emptySnapshot(state.project,'');
    }
    return get(payload,'snapshots',state.days)||get(payload,'snapshots','7')||get(payload,'snapshots','1')||{};
  }
  function staticLive(){
    var live=payload.live||{};
    if(!state.project)return live;
    var copy=JSON.parse(JSON.stringify(live));
    copy.machines_full=true;
    var pl=get(payload,'project_live',state.project);
    if(pl){
      copy.summary=Object.assign({},copy.summary||{},pl.summary||{});
      copy.alerts=pl.alerts||[];
      copy.running=pl.running||[];
      copy.waiting=pl.waiting||[];
      return copy;
    }
    ['alerts','running','waiting'].forEach(function(k){copy[k]=(copy[k]||[]).filter(function(x){return x.project===state.project;});});
    var s=copy.summary||{};
    s.running=(copy.running||[]).length;s.waiting=(copy.waiting||[]).length;
    s.done24=0;s.merged24=0;s.failed24=0;
    copy.summary=s;
    return copy;
  }
  function staticCompare(){
    if(!state.compare)return null;
    if(state.compare==='prev'){
      if(state.project)return get(payload,'project_compare_prev',state.project,state.days)||null;
      return get(payload,'compare_prev',state.days)||null;
    }
    if(state.project)return get(payload,'project_version_compares',state.project,state.compare)||null;
    return get(payload,'version_compares',state.compare)||null;
  }
  function markdownKey(){
    if(state.ver){
      if(state.project){
        var pk='proj:'+state.project+':ver:'+state.ver;
        return get(payload,'markdowns',pk)?pk:'';
      }
      return 'ver:'+state.ver;
    }
    if(state.project){
      var dk='proj:'+state.project+':'+state.days;
      return get(payload,'markdowns',dk)?dk:'';
    }
    return 'all:'+state.days;
  }
  function currentQuery(){
    var p=new URLSearchParams();
    if(state.ver)p.set('ver',state.ver);else p.set('days',state.days);
    if(state.project)p.set('project',state.project);
    if(state.compare)p.set('compare',state.compare);
    return p.toString();
  }
  function syncUrl(){
    try{var q=currentQuery();history.replaceState(null,'',location.pathname+(q?'?'+q:''));}catch(e){}
  }
  function openDetails(){var s=[];document.querySelectorAll('#live-slot details').forEach(function(d,i){if(d.open)s.push(i);});return s;}
  function restoreDetails(idx){document.querySelectorAll('#live-slot details').forEach(function(d,i){if(idx.indexOf(i)>=0)d.open=true;});}
  function updateTopbar(){
    document.querySelectorAll('[data-days]').forEach(function(b){b.classList.toggle('on',!state.ver&&b.getAttribute('data-days')===state.days);});
    var vb=document.querySelector('[data-mode-ver]');if(vb)vb.classList.toggle('on',!!state.ver);
    var vs=document.getElementById('ver-select');if(vs){vs.hidden=!state.ver;vs.value=state.ver||'';}
    var ps=document.getElementById('project-filter');if(ps)ps.value=state.project||'';
    var ct=document.getElementById('compare-toggle');if(ct)ct.checked=!!state.compareOpen;
    var cs=document.getElementById('compare-selects');if(cs)cs.hidden=!state.compareOpen;
    updateCompareSelects();
  }
  function renderAll(){
    var snap=state.snap||{};
    var live=state.live||{};
    document.getElementById('kpis-slot').innerHTML=kpisHtml(snap);
    document.getElementById('live-slot').innerHTML=livePanelHtml(live);
    document.getElementById('trends-slot').innerHTML=trendsPanelHtml(snap);
    document.getElementById('workers-slot').innerHTML=workersPanelHtml(snap);
    document.getElementById('projects-slot').innerHTML=projectsPanelHtml(snap,live);
    document.getElementById('efficiency-slot').innerHTML=efficiencyHtml(snap,state.extra||{});
    var panel=document.getElementById('compare-panel');
    if(panel){panel.innerHTML=compareHtml(state.compareBlock);panel.hidden=!state.compareOpen;}
    var ds=document.getElementById('disp-state');var pulse=document.querySelector('.brand .pulse');
    if(ds){ds.textContent=live.disp_alive?'调度室在线':'调度室离线';}
    if(pulse){pulse.classList.toggle('off',!live.disp_alive);}
    updateTopbar();localize(document);
  }
  function applyServerData(data){
    if(data.schema===2){
      var live={now:data.now,summary:data.summary,alerts:data.alerts,machines:data.machines,running:data.running,waiting:data.waiting,disp_alive:data.disp_alive,machines_full:!!data.machines_full,project_unmerged:data.project_unmerged||{}};
      state.snap=data;state.live=live;state.markdown=data.markdown||'';state.extra={cache_modes:data.cache_modes||{}};state.compareBlock=data.compare||null;
    }
  }
  function loadAndRender(){
    var details=openDetails();
    if(payload.mode==='serve'){
      var q=currentQuery();var url='/api/data'+(q?'?'+q:'');
      return fetch(url,{credentials:'same-origin',cache:'no-store'}).then(function(r){
        if(!r.ok)throw new Error('HTTP '+r.status);
        return r.json();
      }).then(function(data){
        applyServerData(data);renderAll();restoreDetails(details);syncUrl();
      }).catch(function(){renderAll();restoreDetails(details);});
    }
    state.snap=staticSnapshot();
    state.live=staticLive();
    state.compareBlock=state.compareOpen?staticCompare():null;
    state.markdown=(payload.markdowns||{})[markdownKey()]||'';
    state.extra={cache_modes:get(payload,'cache_modes',state.days)||{}};
    renderAll();restoreDetails(details);syncUrl();
  }
  function refreshStatic(){
    state.snap=staticSnapshot();state.live=staticLive();
    if(state.compareOpen)state.compareBlock=staticCompare();
    state.markdown=(payload.markdowns||{})[markdownKey()]||'';
    state.extra={cache_modes:get(payload,'cache_modes',state.days)||{}};
    renderAll();
  }
  function selectCompareDefault(){
    var versions=payload.versions||[];
    if(versions.length>=2)state.compare=versions[versions.length-2]+'..'+versions[versions.length-1];
    else if(versions.length===1&&state.days)state.compare='prev';
  }
  function updateCompareSelects(){
    var bs=document.getElementById('compare-base'),ts=document.getElementById('compare-target');
    if(!bs||!ts)return;
    if(state.compare==='prev'){
      if(!bs.querySelector('option[value="__prev__"]')){var o=document.createElement('option');o.value='__prev__';o.textContent='上期';bs.appendChild(o);}
      if(!ts.querySelector('option[value="__prev__"]')){var o2=document.createElement('option');o2.value='__prev__';o2.textContent='上期';ts.appendChild(o2);}
      bs.value='__prev__';ts.value='__prev__';return;
    }
    var parts=(state.compare||'').split('..');
    if(parts.length===2){bs.value=parts[0];ts.value=parts[1];}
  }
  function exportMarkdown(){
    var md=state.markdown||(payload.markdowns||{})[markdownKey()]||'';
    if(!md){toast('当前视图还没有复盘内容');return;}
    try{
      var blob=new Blob([md],{type:'text/markdown;charset=utf-8'});
      var a=document.createElement('a');var url=URL.createObjectURL(blob);
      a.href=url;a.download='factory-report-'+Date.now()+'.md';document.body.appendChild(a);a.click();
      setTimeout(function(){URL.revokeObjectURL(url);if(a.parentNode)a.parentNode.removeChild(a);},0);
      toast('已导出复盘 .md');
    }catch(e){copyText(md);toast('已复制复盘 Markdown');}
  }
  function copyText(text){
    if(navigator.clipboard&&navigator.clipboard.writeText){navigator.clipboard.writeText(text).catch(function(){});return;}
    var ta=document.createElement('textarea');ta.value=text;ta.style.position='fixed';ta.style.left='-9999px';document.body.appendChild(ta);ta.select();
    try{document.execCommand('copy');}catch(e){}
    document.body.removeChild(ta);
  }
  function copyJson(){
    var view=JSON.parse(JSON.stringify(state.snap||{}));
    if(state.live){view.live={summary:state.live.summary,alerts:state.live.alerts,machines:state.live.machines,running:state.live.running,waiting:state.live.waiting,disp_alive:state.live.disp_alive};}
    copyText(JSON.stringify(view,null,2));toast('已复制当前视图 JSON');
  }
  function showTip(el,x,y){
    if(!tip)return;
    var kind=el.getAttribute('data-kind');
    var s=el.getAttribute('data-utc')||'';
    var txt=s;
    if(kind==='bar'){txt=fmtDate(s,'day')+' 做完 '+el.getAttribute('data-done')+' 件，没做成 '+el.getAttribute('data-fail')+' 件';}
    else if(kind==='line'){var c=el.getAttribute('data-val');txt=fmtDate(s,'day')+' '+(c===''?'没有采样记录':'同时在跑 '+c+' 件');}
    else if(kind==='fp'){var v=el.getAttribute('data-val');txt=fmtDate(s,'day')+' '+(v===''?'一次过率没有记录':'一次过率 '+v+'%');}
    tip.textContent=txt;tip.classList.add('show');
    var w=tip.offsetWidth||220,h=tip.offsetHeight||40;
    var vw=window.innerWidth||390;
    var left=Math.max(8,Math.min(vw-w-8,x+10));
    var top=y-h-12;if(top<8)top=y+14;
    tip.style.left=left+'px';tip.style.top=top+'px';
  }
  function hideTip(){if(tip)tip.classList.remove('show');}
  function hitOf(ev){var t=ev.target;return t&&t.closest?t.closest('.chart .hit'):null;}
  document.addEventListener('mouseover',function(ev){var el=hitOf(ev);if(el)showTip(el,ev.clientX,ev.clientY);});
  document.addEventListener('mousemove',function(ev){var el=hitOf(ev);if(el)showTip(el,ev.clientX,ev.clientY);});
  document.addEventListener('mouseout',function(ev){if(hitOf(ev))hideTip();});
  document.addEventListener('focusin',function(ev){var el=hitOf(ev);if(el){var r=el.getBoundingClientRect();showTip(el,r.left,r.top);}});
  document.addEventListener('focusout',function(ev){if(hitOf(ev))hideTip();});
  document.addEventListener('keydown',function(ev){var el=hitOf(ev);if(el&&(ev.key==='Enter'||ev.key===' ')){ev.preventDefault();var r=el.getBoundingClientRect();showTip(el,r.left,r.top);}});
  document.addEventListener('click',function(ev){
    var t=ev.target;
    if(!t||!t.closest)return;
    var seg=t.closest('[data-days]');
    if(seg){state.ver='';state.days=seg.getAttribute('data-days');if(payload.mode==='serve')loadAndRender();else refreshStatic();syncUrl();return;}
    var vbtn=t.closest('[data-mode-ver]');
    if(vbtn){
      var versions=payload.versions||[];
      if(versions.length){state.ver=versions[versions.length-1];}else{state.ver='';toast('还没有版本记录');}
      state.days='7';
      if(payload.mode==='serve')loadAndRender();else refreshStatic();syncUrl();return;
    }
    var pl=t.closest('.project-link');
    if(pl){var name=pl.getAttribute('data-project')||'';state.project=(state.project===name?'':name);if(payload.mode==='serve')loadAndRender();else refreshStatic();syncUrl();return;}
    var cp=t.closest('[data-copy]');
    if(cp){copyText(cp.getAttribute('data-copy'));toast('已复制处置提示');return;}
    var sortEl=t.closest('[data-sort]');
    if(sortEl){
      var key=sortEl.getAttribute('data-sort');
      if(state.sortKey===key)state.sortDir=(state.sortDir==='asc'?'desc':'asc');else{state.sortKey=key;state.sortDir='asc';}
      document.getElementById('workers-slot').innerHTML=workersPanelHtml(state.snap||{});localize(document.getElementById('workers-slot'));return;
    }
  });
  document.addEventListener('change',function(ev){
    var t=ev.target;
    if(!t)return;
    if(t.id==='project-filter'){state.project=t.value||'';if(payload.mode==='serve')loadAndRender();else refreshStatic();syncUrl();return;}
    if(t.id==='ver-select'){state.ver=t.value||'';if(payload.mode==='serve')loadAndRender();else refreshStatic();syncUrl();return;}
    if(t.id==='compare-toggle'){
      state.compareOpen=!!t.checked;
      if(state.compareOpen&&!state.compare)selectCompareDefault();
      if(!state.compareOpen)state.compare='';
      if(payload.mode==='serve')loadAndRender();else{state.compareBlock=state.compareOpen?staticCompare():null;updateTopbar();var panel=document.getElementById('compare-panel');if(panel){panel.innerHTML=compareHtml(state.compareBlock);panel.hidden=!state.compareOpen;}localize(panel||document);}
      syncUrl();return;
    }
    if(t.id==='compare-base'||t.id==='compare-target'){
      var bs=document.getElementById('compare-base'),ts=document.getElementById('compare-target');
      if(bs&&ts&&state.compareOpen){
        if(ts.value==='__prev__'||bs.value==='__prev__')state.compare='prev';
        else if(bs.value&&ts.value)state.compare=bs.value+'..'+ts.value;
        if(payload.mode==='serve')loadAndRender();else{state.compareBlock=staticCompare();updateTopbar();var p2=document.getElementById('compare-panel');if(p2){p2.innerHTML=compareHtml(state.compareBlock);p2.hidden=!state.compareOpen;}localize(p2||document);}
        syncUrl();
      }
    }
  });
  document.getElementById('export-md').addEventListener('click',exportMarkdown);
  document.getElementById('copy-json').addEventListener('click',copyJson);
  function bindCompareSelects(){}
  function refreshTick(){
    if(document.visibilityState!=='visible')return;
    if(document.activeElement&&/INPUT|SELECT|TEXTAREA/.test(document.activeElement.tagName))return;
    if(payload.mode==='serve')loadAndRender();
  }
  var timer=null;
  function schedule(){
    if(timer){clearTimeout(timer);timer=null;}
    if(document.visibilityState==='visible'){timer=setTimeout(function(){refreshTick();schedule();},60000);}
  }
  document.addEventListener('visibilitychange',schedule);
  function boot(){
    var q=new URLSearchParams(location.search);
    var d=q.get('days');state.days=(d==='1'||d==='30')?d:'7';
    if(q.get('ver')){state.ver=q.get('ver');state.days='7';}
    if(q.get('project'))state.project=q.get('project');
    if(q.get('compare')){state.compare=q.get('compare');state.compareOpen=true;}
    if(payload.mode==='serve'){
      if(!payload.snapshots||!payload.snapshots['7']){loadAndRender();return;}
      state.snap=payload.snapshots['7'];state.live=payload.live||{};state.markdown=(payload.markdowns||{})['all:7']||'';
      state.extra={cache_modes:payload.cache_modes||{}};
      renderAll();syncUrl();
      if(q.toString()&&(q.get('days')&&q.get('days')!=='7'||q.get('ver')||q.get('project')||q.get('compare')))loadAndRender();
    }else{
      loadAndRender();
    }
    schedule();
  }
  boot();
})();
"""
