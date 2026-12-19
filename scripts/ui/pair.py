#!/usr/bin/env python3
# 界面盲比：把新旧两份证据包按同页、同状态、同宽配对，左右随机并排成图，
# 每一对出正反两份，并掺入左右一模一样的校准图；计分时正反一致才算赢，
# 校准图分出高下的评者票减半。接口见 .factory/plan/ui-0.12.md 第 10 节。
import argparse
import glob
import html
import json
import os
import random
import shutil
import sys
import time

try:
    from PIL import Image, ImageDraw, ImageFont
except Exception:  # 没有 Pillow 时走 html，不算失败
    Image = None
    ImageDraw = None
    ImageFont = None

HEADER_H = 40
GAP = 16
PAD = (238, 238, 238)
TEXT_FG = (30, 30, 30)
PICKS = ("左", "右", "分不出")


def fmt_num(x):
    return "%g" % x


def width_key(w):
    s = str(w).strip()
    try:
        return (0, int(float(s)), "")
    except ValueError:
        return (1, 0, s)


def norm_width(w):
    s = str(w).strip()
    try:
        return str(int(float(s)))
    except ValueError:
        return s


def screen_of(key):
    page, state, width = key
    return (page, state, norm_width(width))


def screen_label(key):
    page, state, width = key
    return "%s / %s / 宽 %s" % (page, state or "（默认状态）", width)


def file_screen_label(key):
    page, state, width = key
    return "%s__%s__%s" % (page, state, width)


def entry_get(entry, *names):
    for n in names:
        if n in entry and entry[n] is not None and str(entry[n]).strip() != "":
            return str(entry[n]).strip()
    return ""


def parse_shot_name(path):
    stem = os.path.splitext(os.path.basename(path))[0]
    parts = stem.split("__")
    if len(parts) < 3:
        return None
    return screen_of((parts[0], "__".join(parts[1:-1]), parts[-1]))


def resolve_shot(pack, fname):
    if not fname:
        return None
    cands = []
    if os.path.isabs(fname):
        cands.append(fname)
    cands.append(os.path.join(pack, fname))
    cands.append(os.path.join(pack, "shots", fname))
    cands.append(os.path.join(pack, "shots", os.path.basename(fname)))
    cands.append(os.path.join(pack, os.path.basename(fname)))
    for c in cands:
        if os.path.isfile(c):
            return c
    return None


def load_pack(pack):
    """返回 (按屏的表, 重复的屏, 找不到文件的屏, 警告)。"""
    table = {}
    dups = []
    missing = []
    warnings = []
    manifests = [os.path.join(pack, "manifest.json"),
                 os.path.join(pack, "shots", "manifest.json")]
    man = None
    for m in manifests:
        if os.path.isfile(m):
            man = m
            break
    entries = []
    if man:
        try:
            with open(man, encoding="utf-8-sig") as f:
                data = json.load(f)
        except Exception as e:
            warnings.append("清单 %s 读不了（%s），改按文件名认图" % (man, e))
            data = None
        if isinstance(data, dict):
            for k in ("shots", "items", "files", "entries"):
                if isinstance(data.get(k), list):
                    entries = data[k]
                    break
        elif isinstance(data, list):
            entries = data
    if entries:
        for ent in entries:
            if not isinstance(ent, dict):
                continue
            fname = entry_get(ent, "file", "文件", "path", "文件名", "name")
            page = entry_get(ent, "page", "页", "页面", "id")
            state = entry_get(ent, "state", "状态", "step", "步骤")
            width = entry_get(ent, "width", "宽")
            parsed = parse_shot_name(fname) if fname else None
            if parsed:
                if not page:
                    page = parsed[0]
                if not width:
                    width = parsed[2]
                if not state and parsed[1]:
                    state = parsed[1]
            if not page:
                warnings.append("清单里有一条认不出页：%r" % (ent,))
                continue
            key = screen_of((page, state, width or ""))
            path = resolve_shot(pack, fname)
            if not path:
                missing.append("%s（清单文件 %s 找不到）" % (file_screen_label(key), fname))
                continue
            if key in table:
                dups.append(file_screen_label(key))
                continue
            table[key] = path
    else:
        found = []
        for pat in ("*.png", "*.jpg", "*.jpeg", "*.webp"):
            found.extend(glob.glob(os.path.join(pack, pat)))
            found.extend(glob.glob(os.path.join(pack, "shots", pat)))
        for path in sorted(set(found)):
            key = parse_shot_name(path)
            if not key:
                warnings.append("文件名认不出页/状态/宽，跳过：%s" % path)
                continue
            if key in table:
                dups.append(file_screen_label(key))
                continue
            table[key] = path
    return table, dups, missing, warnings


_FONT = False
_FONT_OBJ = None


def _font_ok(font):
    try:
        imgs = []
        for ch in ("左", "右"):
            im = Image.new("L", (48, 48), 0)
            d = ImageDraw.Draw(im)
            d.text((4, 4), ch, font=font, fill=255)
            imgs.append(im.tobytes())
        return imgs[0] != imgs[1] and any(imgs[0]) and any(imgs[1])
    except Exception:
        return False


def find_font(size):
    global _FONT, _FONT_OBJ
    if _FONT:
        return _FONT_OBJ
    _FONT = True
    patterns = [
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/System/Library/Fonts/Supplemental/*",
        "/System/Library/Fonts/*",
        "/usr/share/fonts/**/Noto*Sans*CJK*.ttc",
        "/usr/share/fonts/**/Noto*Serif*CJK*.ttc",
        "/usr/share/fonts/**/NotoSansCJK*.ttc",
        "/usr/share/fonts/**/wqy*.ttc",
        "/usr/share/fonts/**/wqy*.ttf",
        "/usr/share/fonts/**/*Han*.ttc",
        "/usr/share/fonts/**/*Han*.ttf",
        "/usr/share/fonts/**/*gothic*.ttf",
        "/usr/share/fonts/**/*Gothic*.ttf",
        "/usr/share/fonts/**/ukai*.ttc",
        "/usr/share/fonts/**/uming*.ttc",
        "/usr/share/fonts/**/ipag*.ttf",
        "/usr/share/fonts/**/DejaVuSans.ttf",
    ]
    for pat in patterns:
        for path in sorted(glob.glob(pat, recursive=True)):
            if os.path.isdir(path):
                continue
            try:
                font = ImageFont.truetype(path, size)
            except Exception:
                continue
            if _font_ok(font):
                _FONT_OBJ = font
                return font
    return None


def draw_label(draw, cx, cy, ch, size):
    font = find_font(size)
    if font is not None:
        draw.text((cx, cy), ch, font=font, fill=TEXT_FG, anchor="mm")
        return
    # 没有带中文字形的字库时按笔画画“左”“右”，保证评的人认得出左右。
    s = float(size)
    w = max(2, int(round(s / 9.0)))

    def pt(x, y):
        return (cx + x * s, cy + y * s)

    top = [pt(-0.38, -0.36), pt(0.42, -0.36)]
    draw.line(top, fill=TEXT_FG, width=w)
    if ch == "左":
        draw.line([pt(0.10, -0.36), pt(0.10, 0.34)], fill=TEXT_FG, width=w)
        draw.line([pt(0.10, -0.05), pt(-0.34, 0.30)], fill=TEXT_FG, width=w)
        draw.line([pt(0.10, 0.34), pt(-0.20, 0.34)], fill=TEXT_FG, width=w)
        draw.line([pt(0.10, 0.34), pt(0.42, 0.34)], fill=TEXT_FG, width=w)
    else:
        draw.line([pt(0.16, -0.36), pt(0.16, 0.16)], fill=TEXT_FG, width=w)
        draw.line([pt(0.16, -0.20), pt(-0.40, 0.38)], fill=TEXT_FG, width=w)
        draw.line([pt(0.16, 0.16), pt(-0.28, 0.38)], fill=TEXT_FG, width=w)


def prepare(im):
    if im.mode in ("RGBA", "LA") or (im.mode == "P" and "transparency" in im.info):
        rgba = im.convert("RGBA")
        bg = Image.new("RGBA", rgba.size, PAD + (255,))
        bg.alpha_composite(rgba)
        return bg.convert("RGB")
    return im.convert("RGB")


def compose(left_path, right_path, out_path):
    with Image.open(left_path) as a, Image.open(right_path) as b:
        left = prepare(a.copy())
        right = prepare(b.copy())
    canvas = Image.new("RGB", (left.width + GAP + right.width,
                               HEADER_H + max(left.height, right.height)), PAD)
    canvas.paste(left, (0, HEADER_H))
    canvas.paste(right, (left.width + GAP, HEADER_H))
    draw = ImageDraw.Draw(canvas)
    size = max(18, HEADER_H - 10)
    draw_label(draw, left.width / 2.0, HEADER_H / 2.0, "左", size)
    draw_label(draw, left.width + GAP + right.width / 2.0, HEADER_H / 2.0, "右", size)
    canvas.info.clear()
    canvas.save(out_path, format="PNG")


def new_ids(rng, count):
    out = []
    seen = set()
    while len(out) < count:
        v = "p%08x" % rng.getrandbits(32)
        if v in seen:
            continue
        seen.add(v)
        out.append(v)
    return out


def normalize_mtimes(root):
    t = int(time.time())
    dirs = []
    for dp, ds, fs in os.walk(root):
        dirs.append(dp)
        for f in fs:
            try:
                os.utime(os.path.join(dp, f), (t, t))
            except OSError:
                pass
    for d in dirs:
        try:
            os.utime(d, (t, t))
        except OSError:
            pass


def build_ask(items_shown, who_text, mode):
    lines = []
    lines.append("# 盲比")
    lines.append("")
    if mode == "pillow":
        lines.append("图片方式：Pillow 并排图。每张图上面只写了“左”和“右”，左边一张、右边一张，中间留缝。")
    else:
        lines.append("图片方式：html。没有 Pillow，改在同目录的 pair.html 里并排看，每张图左边标“左”、右边标“右”。")
    lines.append("")
    lines.append("请逐张回答：这个人办这件事，哪版好，还是分不出？")
    lines.append("分不出就是一种正经答案，不用硬选。")
    lines.append("")
    if who_text:
        lines.append("## 走查的人和要办的事")
        lines.append("")
        lines.append(who_text.rstrip())
        lines.append("")
    else:
        lines.append("## 走查的人和要办的事")
        lines.append("")
        lines.append("（这次没附走查的人和要办的事，就按每题的页、状态和宽判断。）")
        lines.append("")
    lines.append("## 题目")
    lines.append("")
    for it in items_shown:
        lines.append("- 编号 `%s`：页 %s，状态 %s，宽 %s" % (
            it["id"], it["page"], it["state"] or "（默认状态）", it["width"]))
    lines.append("")
    lines.append("## 答卷格式")
    lines.append("")
    lines.append("把答案写成 answers.jsonl，每行一个 JSON 对象：")
    lines.append("")
    lines.append('{"who": "评的人的名字", "id": "编号", "pick": "左|右|分不出", "why": "一句话理由"}')
    lines.append("")
    lines.append("pick 只能写 左、右 或 分不出。每个编号答一行。")
    lines.append("")
    return "\n".join(lines)


def cmd_make(args):
    if args.calib_every <= 0:
        print("pair：--calib-every 要写正整数", file=sys.stderr)
        return 2
    for label, pack in (("旧包", args.old), ("新包", args.new)):
        if not os.path.isdir(pack):
            print("pair：%s不是目录：%s" % (label, pack), file=sys.stderr)
            return 2
    who_text = ""
    if args.who:
        if not os.path.isfile(args.who):
            print("pair：走查的人和要办的事找不到：%s" % args.who, file=sys.stderr)
            return 2
        with open(args.who, encoding="utf-8-sig") as f:
            who_text = f.read()
    old_table, old_dups, old_missing, old_warn = load_pack(args.old)
    new_table, new_dups, new_missing, new_warn = load_pack(args.new)
    for w in old_warn + new_warn:
        print("提醒：%s" % w)
    matched = sorted(set(old_table) & set(new_table),
                     key=lambda k: (k[0], k[1], width_key(k[2])))
    old_only = sorted(set(old_table) - set(new_table),
                      key=lambda k: (k[0], k[1], width_key(k[2])))
    new_only = sorted(set(new_table) - set(old_table),
                      key=lambda k: (k[0], k[1], width_key(k[2])))
    for k in old_only:
        print("对不齐，只在旧包里：%s" % screen_label(k))
    for k in new_only:
        print("对不齐，只在新包里：%s" % screen_label(k))
    for label, miss in (("旧包", old_missing), ("新包", new_missing)):
        for m in miss:
            print("对不齐，%s清单里的图找不到：%s" % (label, m))
    for label, dups in (("旧包", old_dups), ("新包", new_dups)):
        for d in dups:
            print("提醒：%s里同一屏有两张，只认第一张：%s" % (label, d))
    if not matched:
        print("pair：没有同页同状态同宽能配对的图，对不齐的已列在上面", file=sys.stderr)
        return 2

    out_dir = os.path.abspath(args.out)
    if args.key:
        key_path = os.path.abspath(args.key)
    else:
        key_path = os.path.join(os.path.dirname(out_dir), "key.json")
    if key_path == out_dir or key_path.startswith(out_dir + os.sep):
        print("pair：key.json 不能放进给评的人的目录：%s" % key_path, file=sys.stderr)
        return 2

    rng = random.Random(args.seed) if args.seed is not None else random.Random()
    mode = "pillow" if Image is not None else "html"
    calib_count = max(1, (len(matched) + args.calib_every - 1) // args.calib_every)
    total = len(matched) * 2 + calib_count
    ids = new_ids(rng, total)
    items = []
    groups = []
    jobs = []  # (item, 左图路径, 右图路径)
    pos = 0
    for gi, key in enumerate(matched):
        gname = "g%08x" % rng.getrandbits(32)
        first_new_left = rng.choice([True, False])
        variants = []
        for swapped in (False, True):
            left_is_new = (not first_new_left) if swapped else first_new_left
            if left_is_new:
                lp, rp = new_table[key], old_table[key]
            else:
                lp, rp = old_table[key], new_table[key]
            item = {
                "id": ids[pos],
                "group": gname,
                "kind": "pair",
                "page": key[0], "state": key[1], "width": key[2],
                "left_is_new": left_is_new,
                "new_on_left": left_is_new,
                "new_side": "左" if left_is_new else "右",
                "file": "%s.png" % ids[pos] if mode == "pillow" else "pair.html",
            }
            pos += 1
            variants.append(item["id"])
            items.append(item)
            jobs.append((item, lp, rp))
        groups.append({
            "group": gname, "kind": "pair", "page": key[0],
            "state": key[1], "width": key[2], "variants": variants,
        })
    for _ in range(calib_count):
        key = rng.choice(matched)
        src = rng.choice([old_table[key], new_table[key]])
        gname = "g%08x" % rng.getrandbits(32)
        item = {
            "id": ids[pos],
            "group": gname,
            "kind": "calibration",
            "page": key[0], "state": key[1], "width": key[2],
            "left_is_new": False,
            "new_on_left": False,
            "new_side": None,
            "file": "%s.png" % ids[pos] if mode == "pillow" else "pair.html",
        }
        pos += 1
        items.append(item)
        groups.append({
            "group": gname, "kind": "calibration", "page": key[0],
            "state": key[1], "width": key[2], "variants": [item["id"]],
        })
        jobs.append((item, src, src))

    os.makedirs(out_dir, exist_ok=True)
    shown = list(items)
    rng.shuffle(shown)
    try:
        if mode == "pillow":
            for item, lp, rp in jobs:
                compose(lp, rp, os.path.join(out_dir, item["file"]))
        else:
            assets = os.path.join(out_dir, "assets")
            os.makedirs(assets, exist_ok=True)
            asset_of = {}
            for item, lp, rp in jobs:
                pair_names = []
                for src in (lp, rp):
                    ext = os.path.splitext(src)[1].lower()
                    if ext not in (".png", ".jpg", ".jpeg", ".webp", ".gif"):
                        ext = ".png"
                    while True:
                        name = "%012x%s" % (rng.getrandbits(48), ext)
                        if name not in asset_of.values():
                            break
                    shutil.copyfile(src, os.path.join(assets, name))
                    pair_names.append(name)
                asset_of[item["id"]] = pair_names
            parts = ["<!doctype html>",
                     "<html lang=\"zh-CN\"><head><meta charset=\"utf-8\">",
                     "<title>盲比</title></head><body>",
                     "<p>图片方式：html，并排看图。</p>"]
            for it in shown:
                a, b = asset_of[it["id"]]
                parts.append('<section id="%s">' % html.escape(it["id"]))
                parts.append("<h2>编号 %s</h2>" % html.escape(it["id"]))
                parts.append("<figure><figcaption>左</figcaption>"
                             "<img src=\"assets/%s\" alt=\"左边\"></figure>"
                             % html.escape(a))
                parts.append("<figure><figcaption>右</figcaption>"
                             "<img src=\"assets/%s\" alt=\"右边\"></figure>"
                             % html.escape(b))
                parts.append("</section>")
            parts.append("</body></html>")
            with open(os.path.join(out_dir, "pair.html"), "w", encoding="utf-8") as f:
                f.write("\n".join(parts) + "\n")
    except Exception as e:
        print("pair：并排图没做出来：%s" % e, file=sys.stderr)
        return 2
    with open(os.path.join(out_dir, "ask.md"), "w", encoding="utf-8") as f:
        f.write(build_ask(shown, who_text, mode))
    normalize_mtimes(out_dir)
    unmatched = []
    for k in old_only:
        unmatched.append({"side": "old", "page": k[0], "state": k[1], "width": k[2]})
    for k in new_only:
        unmatched.append({"side": "new", "page": k[0], "state": k[1], "width": k[2]})
    key_data = {
        "version": 1,
        "seed": args.seed,
        "mode": mode,
        "items": items,
        "groups": groups,
        "unmatched": unmatched,
    }
    parent = os.path.dirname(key_path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    with open(key_path, "w", encoding="utf-8") as f:
        json.dump(key_data, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    if mode == "pillow":
        print("图片方式：Pillow（左右并排图）")
    else:
        print("图片方式：html（没有 Pillow，pair.html 并排展示）")
    print("配对 %d 屏，每屏 2 份，共 %d 份；校准图 %d 份" % (len(matched), len(matched) * 2, calib_count))
    print("给评的人的目录：%s" % out_dir)
    print("答案表（不进给评的人的目录）：%s" % key_path)
    return 0


def version_of(pick, item):
    if pick == "分不出":
        return "tie"
    if item.get("kind") == "calibration":
        return "side"
    left_new = bool(item.get("left_is_new", item.get("new_on_left", False)))
    if pick == "左":
        return "new" if left_new else "old"
    return "old" if left_new else "new"


def cmd_score(args):
    if not os.path.isfile(args.key):
        print("pair：答案表找不到：%s" % args.key, file=sys.stderr)
        return 2
    try:
        with open(args.key, encoding="utf-8-sig") as f:
            key = json.load(f)
    except Exception as e:
        print("pair：答案表读不了：%s" % e, file=sys.stderr)
        return 2
    items = key.get("items") or []
    by_id = {}
    key_problems = []
    for it in items:
        if not isinstance(it, dict) or not it.get("id"):
            key_problems.append("答案表有一条没有编号，跳过")
            continue
        if it["id"] in by_id:
            key_problems.append("答案表里编号重复，只认第一条：%s" % it["id"])
            continue
        by_id[it["id"]] = it
    groups = {}
    raw_groups = key.get("groups")
    if isinstance(raw_groups, list):
        for g in raw_groups:
            if isinstance(g, dict) and g.get("group"):
                groups.setdefault(str(g["group"]), g)
    for it in by_id.values():
        gname = str(it.get("group") or it["id"])
        g = groups.get(gname)
        if g is None:
            g = {"group": gname, "kind": it.get("kind", "pair"),
                 "page": it.get("page", ""), "state": it.get("state", ""),
                 "width": str(it.get("width", "")), "variants": []}
            groups[gname] = g
        if it["id"] not in g.get("variants", []):
            g.setdefault("variants", []).append(it["id"])
    real_groups = [g for g in groups.values() if g.get("kind") != "calibration"]
    calib_groups = [g for g in groups.values() if g.get("kind") == "calibration"]
    real_groups.sort(key=lambda g: (str(g.get("page", "")), str(g.get("state", "")),
                                    width_key(g.get("width", ""))))
    calib_ids = []
    for g in calib_groups:
        calib_ids.extend(g.get("variants", []))

    valid = {}
    seen = set()
    dup_keys = set()
    whos = []
    problems = {"unknown": [], "duplicate": [], "malformed": [], "badpick": []}
    for path in args.answers:
        if not os.path.isfile(path):
            print("pair：答卷文件找不到：%s" % path, file=sys.stderr)
            return 2
        with open(path, encoding="utf-8-sig", errors="replace") as f:
            for lineno, line in enumerate(f, 1):
                s = line.strip()
                if not s:
                    continue
                where = "%s 第%d行" % (path, lineno)
                try:
                    obj = json.loads(s)
                except Exception:
                    problems["malformed"].append("%s：不是一行 JSON：%s" % (where, s[:80]))
                    continue
                if not isinstance(obj, dict):
                    problems["malformed"].append("%s：不是 JSON 对象：%s" % (where, s[:80]))
                    continue
                who = obj.get("who")
                aid = obj.get("id")
                pick = obj.get("pick")
                if who is None or str(who).strip() == "":
                    problems["malformed"].append("%s：没写 who" % where)
                    who = "（没写谁）"
                else:
                    who = str(who)
                if who not in whos:
                    whos.append(who)
                if aid is None or str(aid).strip() == "":
                    problems["malformed"].append("%s：没写 id（%s）" % (where, who))
                    continue
                aid = str(aid)
                if aid not in by_id:
                    problems["unknown"].append("%s（%s）" % (aid, who))
                    continue
                if pick not in PICKS:
                    problems["badpick"].append("%s（%s）：pick 写的是 %r" % (aid, who, pick))
                    seen.add((who, aid))
                    dup_keys.add((who, aid))
                    continue
                if (who, aid) in seen:
                    problems["duplicate"].append("%s（%s）" % (aid, who))
                    dup_keys.add((who, aid))
                    valid.pop((who, aid), None)
                    continue
                seen.add((who, aid))
                valid[(who, aid)] = pick

    half = []
    weight = {}
    for who in whos:
        discerned = any(valid.get((who, cid)) in ("左", "右") for cid in calib_ids)
        weight[who] = 0.5 if discerned else 1.0
        if discerned:
            half.append(who)

    agree = 0
    comparable = 0
    missing = []
    global_new = global_tie = global_old = 0.0
    per_screen = []
    for g in real_groups:
        s_new = s_tie = s_old = 0.0
        variants = [v for v in g.get("variants", []) if v in by_id]
        for who in whos:
            picks = []
            ok = True
            for vid in variants:
                p = valid.get((who, vid))
                if p is None:
                    ok = False
                    missing.append("%s 的 %s 没答到或答无效" % (who, vid))
                picks.append(p)
            if not ok or len(variants) != 2:
                if len(variants) != 2:
                    glabel = screen_label((str(g.get("page", "")), str(g.get("state", "")), str(g.get("width", ""))))
                    missing.append("%s 的这屏（%s）在答案表里只有 %d 份，不计" % (who, glabel, len(variants)))
                continue
            vs = [version_of(p, by_id[v]) for p, v in zip(picks, variants)]
            comparable += 1
            if vs[0] == vs[1]:
                agree += 1
            w = weight.get(who, 1.0)
            if vs[0] == "new" and vs[1] == "new":
                s_new += w
                global_new += w
            elif vs[0] == "old" and vs[1] == "old":
                s_old += w
                global_old += w
            else:
                s_tie += w
                global_tie += w
        per_screen.append((g, s_new, s_tie, s_old))

    if global_new > global_old:
        conclusion = "留新版"
        winner = "new"
    elif global_old > global_new:
        conclusion = "退回旧版"
        winner = "old"
    else:
        conclusion = "分不出"
        winner = "tie"
    if args.out_json:
        receipt = {
            "conclusion": conclusion,
            "winner": winner,
            "new": global_new,
            "tie": global_tie,
            "old": global_old,
            "agree": agree,
            "comparable": comparable,
            "per_screen": [
                {
                    "page": str(g.get("page", "")),
                    "state": str(g.get("state", "")),
                    "width": str(g.get("width", "")),
                    "new": s_new,
                    "tie": s_tie,
                    "old": s_old,
                }
                for g, s_new, s_tie, s_old in per_screen
            ],
        }
        out_path = os.path.abspath(args.out_json)
        parent = os.path.dirname(out_path)
        tmp_path = ""
        try:
            if parent:
                os.makedirs(parent, exist_ok=True)
            tmp_path = out_path + ".tmp.%d" % os.getpid()
            with open(tmp_path, "w", encoding="utf-8") as f:
                json.dump(receipt, f, ensure_ascii=False, indent=2, sort_keys=True)
                f.write("\n")
            os.replace(tmp_path, out_path)
        except OSError as e:
            try:
                if tmp_path and os.path.isfile(tmp_path):
                    os.unlink(tmp_path)
            except OSError:
                pass
            print("pair：回执 JSON 写不了：%s（%s）" % (out_path, e), file=sys.stderr)
            return 2
    print("每屏结果（新赢 / 平 / 旧赢，多家合起来，加权）：")
    for g, s_new, s_tie, s_old in per_screen:
        label = screen_label((str(g.get("page", "")), str(g.get("state", "")),
                              str(g.get("width", ""))))
        print("  %s：新赢 %s 平 %s 旧赢 %s" % (label, fmt_num(s_new), fmt_num(s_tie), fmt_num(s_old)))
    if not per_screen:
        print("  （答案表里没有可计的屏）")
    print("总计：新赢 %s 平 %s 旧赢 %s" % (fmt_num(global_new), fmt_num(global_tie), fmt_num(global_old)))
    if comparable:
        print("正反一致比例：%d/%d = %d%%" % (agree, comparable, int(round(100.0 * agree / comparable))))
    else:
        print("正反一致比例：无（没有正反都答了的屏）")
    if calib_groups:
        if half:
            print("校准图分出高下、票减半的人：%s" % "、".join(half))
        else:
            print("校准图：没有人分出高下")
    unmatched = key.get("unmatched") or []
    if unmatched:
        print("对不齐的屏（不算赢也不算输）：")
        for u in unmatched:
            if isinstance(u, dict):
                side = "只在旧包" if u.get("side") == "old" else "只在新包"
                print("  %s：%s" % (side, screen_label((str(u.get("page", "")), str(u.get("state", "")), str(u.get("width", ""))))))
    shown_problems = False
    for p in key_problems:
        print("答案表问题：%s" % p)
        shown_problems = True
    if problems["unknown"]:
        print("编号不认得的答卷（已跳过）：%s" % "；".join(problems["unknown"]))
        shown_problems = True
    if problems["duplicate"]:
        print("重复答的（那一条不计）：%s" % "；".join(problems["duplicate"]))
        shown_problems = True
    if problems["badpick"]:
        print("pick 写得不对的（那一条不计）：%s" % "；".join(problems["badpick"]))
        shown_problems = True
    if problems["malformed"]:
        print("没写对的行（已跳过）：")
        for m in problems["malformed"]:
            print("  %s" % m)
        shown_problems = True
    if missing:
        print("漏答（没答到或答无效，不计那一屏）：")
        for m in missing:
            print("  %s" % m)
        shown_problems = True
    if not whos:
        print("提醒：答卷里没有一位评的人")
        shown_problems = True
    if not shown_problems:
        print("答卷没有发现漏答、重复答或不认得的编号")
    print("结论：%s" % conclusion)
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(prog="pair.py", description="界面盲比配对与计分")
    sub = ap.add_subparsers(dest="cmd", required=True)
    mk = sub.add_parser("make", help="出盲比包")
    mk.add_argument("--old", required=True)
    mk.add_argument("--new", required=True)
    mk.add_argument("--out", required=True)
    mk.add_argument("--who")
    mk.add_argument("--seed", type=int)
    mk.add_argument("--key")
    mk.add_argument("--calib-every", type=int, default=8)
    mk.set_defaults(fn=cmd_make)
    sc = sub.add_parser("score", help="计分")
    sc.add_argument("--key", required=True)
    sc.add_argument("--answers", nargs="+", required=True)
    sc.add_argument("--out-json", metavar="<路径>", help="另写一份 fac ui gate verify 能核验的 pair.json 回执")
    sc.set_defaults(fn=cmd_score)
    args = ap.parse_args(argv)
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
