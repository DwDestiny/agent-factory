#!/usr/bin/env python3
# 拿量数核对模型的意见。claim 写了能量的种类的，找同页、同状态、同宽的量数对：
#   对得上 → “量到了”，留着；这一屏量过了、同位置却没有 → “编造”，记到那一家名下，进 dropped.jsonl；
#   量不了 → “要人看”，不算编造：这一屏没有量数、这种量数脚本不产（控制台）、落在“没法量”的地方（背景是渐变或图片）、
#   点击区域写在宽屏（只在窄屏量）、没写位置对不上。脚本量到而没人提的，补成 who=measure 的意见。
# Input: --measure：measure.json，量出来的数组，或 {"items":[...],"screens":[{page,state,width},...]}——
#        screens 列出量过的屏；一屏一条毛病都没有时，靠它说明“量过了、没有”，不在里面的屏算没量过。
#        --opinions：opinions.jsonl，可以不存在或为空（没有值得提的是合格答卷）。--out：输出目录。
# Output: out/kept.jsonl（量到的、要人看的、没写能量种类的照留，补的意见也在里面）、out/dropped.jsonl（编造的）、
#         out/fabrications.json（每家编造几次，没编的写 0）；屏幕上一行汇总。意见或量数文件坏了退出 2。
import argparse, json, os, re, sys

KINDS = ("overlap", "clipped", "contrast", "misaligned", "overflow-x", "console", "tap-size", "broken-img", "placeholder")
NARROW = ("tap-size",)   # 只在窄屏量
NARROW_BELOW = 480        # 宽到这个数以内算窄屏
UNMEASURABLE = "没法量"    # 量数一条的 detail 以它起头：这块量不了，要人看
FIELDS = ("who", "page", "state", "width", "type", "claim", "selector", "box", "seen", "change", "gain", "cost", "evidence")


def fail(msg):
    print(msg, file=sys.stderr); sys.exit(2)


def num(x):
    """宽度、坐标写成数字或数字串都认；不是数字原样返回（None 当空）。"""
    if x is None or x == "":
        return None
    try:
        f = float(x)
    except (TypeError, ValueError):
        return x
    return int(f) if f == int(f) else f


def screen_of(d):
    return (str(d.get("page", "")), str(d.get("state", "")), num(d.get("width")))


def box_of(x):
    """[x,y,w,h] 四个数才是框；别的（None、长度不对、有非数字）返回 None。"""
    if not isinstance(x, (list, tuple)) or len(x) != 4:
        return None
    try:
        return [float(v) for v in x]
    except (TypeError, ValueError):
        return None


def overlap(a, b):
    """两个框交叠的面积占小的那个的多少（0 到 1）；面积是 0 的框看中心点在不在对方里。"""
    ax, ay, aw, ah = a; bx, by, bw, bh = b
    w = min(ax + aw, bx + bw) - max(ax, bx); h = min(ay + ah, by + bh) - max(ay, by)
    if w <= 0 or h <= 0:
        return 0.0
    small = min(aw * ah, bw * bh)
    if small <= 0:
        return 1.0 if w > 0 and h > 0 else 0.0
    return w * h / small


def load_measure(path):
    """量数文件：数组，或带 items 的对象（screens 另记）。返回 (每一条, 量过的屏的集合)。"""
    with open(path, encoding="utf-8") as f:
        try:
            data = json.load(f)
        except ValueError as e:
            fail("量数文件 %s 不是合法的 JSON：%s" % (path, e))
    screens = set()
    if isinstance(data, dict):
        items = data.get("items", [])
        for s in data.get("screens", []) or []:
            if isinstance(s, dict):
                screens.add(screen_of(s))
        if not isinstance(items, list):
            fail("量数文件 %s 的 items 不是数组" % path)
    elif isinstance(data, list):
        items = data
    else:
        fail("量数文件 %s 要是数组，或带 items 的对象" % path)
    items = [it for it in items if isinstance(it, dict) and it.get("kind") in KINDS]
    for it in items:
        screens.add(screen_of(it))
    return items, screens


def load_opinions(path):
    out = []
    if not os.path.exists(path):
        return out
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            if not line.strip():
                continue
            try:
                d = json.loads(line)
            except ValueError as e:
                fail("意见文件第 %d 行不是合法的 JSON：%s" % (n, e))
            if not isinstance(d, dict):
                fail("意见文件第 %d 行不是一个对象" % n)
            out.append(d)
    return out


def norm_sel(s):
    return re.sub(r"\s+", " ", str(s or "")).strip()


def locate(op, items):
    """意见的位置对得上哪几条量数：选择器一字不差，或框交叠到小的那个的三成。"""
    sel = norm_sel(op.get("selector")); box = box_of(op.get("box"))
    hits = []
    for it in items:
        if sel and sel == norm_sel(it.get("selector")):
            hits.append(it); continue
        ib = box_of(it.get("box"))
        if box and ib and overlap(box, ib) >= 0.3:
            hits.append(it)
    return hits


def judge(op, items, screens):
    """一条意见的结论。返回 (结论, 为什么, 对上的那条量数或 None)。"""
    claim = norm_sel(op.get("claim")).lower()
    if claim not in KINDS:
        return "", "", None   # 没写能量的种类（字体、配色、点子这类）：脚本管不着，照留
    key = screen_of(op)
    if key not in screens:
        return "要人看", "这一屏（%s／%s／%s）没有量数" % key, None
    same = [it for it in items if screen_of(it) == key]
    kindd = [it for it in same if it.get("kind") == claim]
    cand = [it for it in kindd if not str(it.get("detail", "")).startswith(UNMEASURABLE)]   # “没法量”的不是量到的毛病，只用来把编造改成要人看
    vague = [it for it in kindd if it not in cand]
    if claim in NARROW and not isinstance(key[2], (int, float)):
        return "要人看", "没写屏宽，点击区域只在窄屏量", None
    if claim in NARROW and key[2] > NARROW_BELOW:
        return "要人看", "点击区域只在窄屏（%d 以内）量，这条写在 %s" % (NARROW_BELOW, key[2]), None
    if claim == "console" and not cand:
        return "要人看", "控制台报错不归量数脚本量", None
    hit = locate(op, cand)
    if claim == "overflow-x":
        hit = hit or cand   # 整页横向溢出是整屏的事，不用对位置
    if hit:
        return "量到了", "", hit[0]
    if claim == "contrast":
        box = box_of(op.get("box")); sel = norm_sel(op.get("selector"))
        for it in vague:
            if sel and sel == norm_sel(it.get("selector")) or box and overlap(box, box_of(it.get("box"))) >= 0.3:
                return "要人看", "这里的对比度量不了（%s）" % it.get("detail"), it
    if claim == "overflow-x":
        return "编造", "这一屏量过了，没有整页横向溢出", None
    if norm_sel(op.get("selector")) or box_of(op.get("box")):
        return "编造", "这一屏量过了，这个位置没有%s" % claim, None
    return "要人看", "没写选择器也没写框，对不上位置", None


def write_jsonl(path, rows):
    with open(path, "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")


def main():
    ap = argparse.ArgumentParser(description="拿量数核对模型的意见")
    ap.add_argument("--measure", required=True); ap.add_argument("--opinions", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    items, screens = load_measure(a.measure)
    ops = load_opinions(a.opinions)
    os.makedirs(a.out, exist_ok=True)
    kept, dropped, fab, used, tally = [], [], {}, [], {"量到了": 0, "要人看": 0}
    for op in ops:
        verdict, why, hit = judge(op, items, screens)
        row = dict(op); row["check"] = verdict
        if verdict in tally:
            tally[verdict] += 1
        if why:
            row["check_why"] = why
        if hit:
            row["check_hit"] = {k: hit.get(k) for k in ("kind", "selector", "box", "detail", "level")}
            used.append(id(hit))
        who = str(op.get("who", ""))
        fab.setdefault(who, 0)
        if verdict == "编造":
            fab[who] += 1; dropped.append(row)
        else:
            kept.append(row)
    added = 0
    for it in items:   # 量到了、没人提的，补成意见；“没法量”的不补，它不是毛病
        if id(it) in used or str(it.get("detail", "")).startswith(UNMEASURABLE):
            continue
        level = it.get("level") if it.get("level") in ("卡点", "改善") else "改善"
        row = dict((k, it.get(k)) for k in ("page", "state", "width", "selector", "box"))
        row.update({"who": "measure", "type": "卡点" if level == "卡点" else "改善", "claim": it.get("kind"),
                    "seen": "%s：%s" % (it.get("kind"), it.get("detail", "")), "change": "", "gain": "", "cost": "",
                    "evidence": "量数脚本量到（measure.json）", "check": "量到了"})
        kept.append(row); added += 1
    write_jsonl(os.path.join(a.out, "kept.jsonl"), kept)
    write_jsonl(os.path.join(a.out, "dropped.jsonl"), dropped)
    with open(os.path.join(a.out, "fabrications.json"), "w", encoding="utf-8") as f:
        json.dump(fab, f, ensure_ascii=False, indent=1, sort_keys=True)
    print("量到 %d，要人看 %d，编造 %d，补 %d；每家编造：%s" % (
        tally["量到了"], tally["要人看"], len(dropped), added,
        "，".join("%s %d" % (w, c) for w, c in sorted(fab.items())) or "没收到意见"))


if __name__ == "__main__":
    main()
