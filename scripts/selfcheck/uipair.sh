echo "== 界面盲比"
# 界面盲比（scripts/ui/pair.py）：同页同状态同宽配对、左右对调两份、校准图、答案表不进给评的目录、计分。
# 本节只用标准库造假截图（手写 PNG）与假答卷，不联网、不启动真智能体；没有 Pillow 时验 html 那条路。
U="$T/uipair"; mkdir -p "$U"
# #141 盲比联动夹具：纯标准库 struct+zlib 生成真实双色非空白 PNG（黑底+左上小块白像素，仅数百字节）
cat > "$T/bin/uipng" <<'PYPNG'
#!/usr/bin/env python3
import struct, sys, zlib
path, w, h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
mode = sys.argv[4] if len(sys.argv) > 4 else "two"
def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
if mode == "white":
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    raw = b"".join(b"\x00" + b"\xff\xff\xff" * w for _ in range(h))
else:
    rb = (w + 7) // 8
    bw, bh = max(1, min(4, rb)), max(1, min(8, h))
    row1 = b"\xff" * bw + b"\x00" * (rb - bw)
    row0 = b"\x00" * rb
    ihdr = struct.pack(">IIBBBBB", w, h, 1, 0, 0, 0, 0)
    raw = b"".join(b"\x00" + (row1 if y < bh else row0) for y in range(h))
open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
                       + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
PYPNG
chmod +x "$T/bin/uipng"
ui_png() { "$T/bin/uipng" "$@"; }
python3 - "$U" <<'PYGEN'
import json, os, struct, sys, zlib
base = sys.argv[1]
def png(path, w, h, rgb):
    raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))
    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    body = (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
    open(path, "wb").write(body)
def pack(name, specs, chinese):
    d = os.path.join(base, name, "shots"); os.makedirs(d)
    man = []
    for page, state, width, rgb, size in specs:
        fn = "%s__%s__%s.png" % (page, state, width)
        png(os.path.join(d, fn), size[0], size[1], rgb)
        if chinese:
            man.append({"文件": "shots/" + fn, "页": page, "状态": state, "宽": width,
                        "提交号": "x", "时刻": "t", "出错": ""})
        else:
            man.append({"file": "shots/" + fn, "page": page, "state": state, "width": width,
                        "commit": "x", "time": "t", "error": ""})
    json.dump(man, open(os.path.join(base, name, "manifest.json"), "w", encoding="utf-8"),
              ensure_ascii=False)
pack("old", [("home", "normal", "1440", (200, 30, 30), (20, 30)),
             ("home", "empty", "1440", (30, 200, 30), (20, 20)),
             ("oldonly", "normal", "1440", (9, 9, 9), (10, 10))], False)
pack("new", [("home", "normal", "1440", (30, 30, 200), (20, 12)),
             ("home", "empty", "1440", (200, 200, 30), (20, 20)),
             ("newonly", "normal", "390", (9, 9, 9), (10, 10))], True)
open(os.path.join(base, "who.md"), "w", encoding="utf-8").write(
    "# 走查的人\n主管小王：早上打开，找出谁没跟进，要在一分钟内点到名单。\n")
print("gen_ok=1")
PYGEN
mkout="$(python3 "$H/scripts/ui/pair.py" make --old "$U/old" --new "$U/new" --out "$U/pair" --who "$U/who.md" --seed 42 2>&1)"; mkrc=$?
[ "$mkrc" = 0 ] && has "$mkout" '对不齐，只在旧包里：oldonly' && has "$mkout" '对不齐，只在新包里：newonly' && has "$mkout" '图片方式：'; ok "界面盲比·make 出包：对不齐的页列清楚，说清图片方式 $mkout" $?
[ -f "$U/pair/ask.md" ] && [ ! -e "$U/pair/key.json" ] && [ -f "$U/key.json" ]; ok "界面盲比·答案表单独放：默认在证据目录的上一级，不在给评的人的目录里" $?
has "$(cat "$U/pair/ask.md")" '这个人办这件事，哪版好，还是分不出' && has "$(cat "$U/pair/ask.md")" '找出谁没跟进' && has "$(cat "$U/pair/ask.md")" '"pick": "左|右|分不出"' && ! grep -qE '新版|旧版|更好看|多少分' "$U/pair/ask.md"; ok "界面盲比·ask.md 问办这件事哪版好还是分不出、附走查的人、答卷格式照接口，且不问好看不打分、不漏哪边是新版" $?
chk="$(python3 - "$U" "$H" <<'PYCHK'
import glob, json, os, re, sys
base, repo = sys.argv[1], sys.argv[2]
key = json.load(open(os.path.join(base, "key.json"), encoding="utf-8"))
items = key["items"]; by = {i["id"]: i for i in items}
ask = open(os.path.join(base, "pair", "ask.md"), encoding="utf-8").read()
print("ids_ok=%d" % (set(by) == set(re.findall(r"`(p[0-9a-f]+)`", ask)) and len(items) == 5))
print("calib_ok=%d" % (1 if sum(1 for i in items if i["kind"] == "calibration") == 1 else 0))
print("unmatched_ok=%d" % (1 if {u["side"] for u in key["unmatched"]} == {"old", "new"} else 0))
try:
    from PIL import Image
    have = 1
except Exception:
    have = 0
print("has_pillow=%d" % have)
outd = os.path.join(base, "pair")
mt = set()
swap = calib = pad = meta = 1
for dp, ds, fs in os.walk(outd):
    for f in fs:
        mt.add(int(os.stat(os.path.join(dp, f)).st_mtime))
if have and key["mode"] == "pillow":
    sys.path.insert(0, os.path.join(repo, "scripts", "ui"))
    import pair as pairmod
    for g in key["groups"]:
        ims = [Image.open(os.path.join(outd, v + ".png")).convert("RGB") for v in g["variants"]]
        blocks = []
        for im in ims:
            lw = (im.width - pairmod.GAP) // 2
            left = im.crop((0, pairmod.HEADER_H, lw, im.height))
            right = im.crop((lw + pairmod.GAP, pairmod.HEADER_H, im.width, im.height))
            blocks.append((left, right))
        if g["kind"] == "pair":
            if not (blocks[0][0].tobytes() == blocks[1][1].tobytes()
                    and blocks[0][1].tobytes() == blocks[1][0].tobytes()
                    and blocks[0][0].tobytes() != blocks[0][1].tobytes()):
                swap = 0
            if g["page"] == "home" and g["state"] == "normal":
                found = False
                for left, right in blocks:
                    for blk in (left, right):
                        if pairmod.PAD in set(blk.crop((0, 13, blk.width, blk.height)).getdata()):
                            found = True
                pad = 1 if found else 0
        else:
            if blocks[0][0].tobytes() != blocks[0][1].tobytes():
                calib = 0
    for p in glob.glob(os.path.join(outd, "*.png")):
        data = open(p, "rb").read()
        if b"tEXt" in data or b"iTXt" in data or b"zTXt" in data:
            meta = 0
        if "old" in os.path.basename(p) or "new" in os.path.basename(p):
            meta = 0
    print("swap_ok=%d calib_same_ok=%d pad_ok=%d meta_ok=%d png_count_ok=%d html_ok=0" % (
        swap, calib, pad, meta, 1 if len(glob.glob(os.path.join(outd, "*.png"))) == 5 else 0))
elif key["mode"] == "html":
    hp = os.path.join(outd, "pair.html")
    text = open(hp, encoding="utf-8").read() if os.path.isfile(hp) else ""
    assetmap = {}
    for m in re.finditer(r'<section id="([^"]+)">.*?<img src="assets/([^"]+)".*?<img src="assets/([^"]+)".*?</section>', text, re.S):
        assetmap[m.group(1)] = (m.group(2), m.group(3))
    def abytes(name):
        p = os.path.join(outd, "assets", name)
        return open(p, "rb").read() if os.path.isfile(p) else b""
    for g in key["groups"]:
        pair_assets = [assetmap.get(v) for v in g["variants"]]
        if g["kind"] == "pair":
            if len(pair_assets) != 2 or not all(pair_assets):
                swap = 0
            elif not (abytes(pair_assets[0][0]) == abytes(pair_assets[1][1])
                      and abytes(pair_assets[0][1]) == abytes(pair_assets[1][0])
                      and abytes(pair_assets[0][0]) != abytes(pair_assets[0][1])):
                swap = 0
        elif pair_assets and pair_assets[0]:
            if abytes(pair_assets[0][0]) != abytes(pair_assets[0][1]):
                calib = 0
    ok_html = (1 if text.count("<figcaption>左</figcaption>") == 5
               and text.count("<figcaption>右</figcaption>") == 5
               and "old" not in text and "new__" not in text
               and len(glob.glob(os.path.join(outd, "assets", "*"))) == 10 else 0)
    print("swap_ok=%d calib_same_ok=%d pad_ok=0 meta_ok=%d png_count_ok=0 html_ok=%d" % (swap, calib, meta, ok_html))
print("mtime_ok=%d" % (1 if len(mt) == 1 else 0))
PYCHK
)"; has "$chk" 'ids_ok=1' && has "$chk" 'calib_ok=1' && has "$chk" 'unmatched_ok=1'; ok "界面盲比·编号与题目对得上、校准图至少一张、对不齐的屏记进答案表 $chk" $?
has "$chk" 'swap_ok=1' && has "$chk" 'calib_same_ok=1'; ok "界面盲比·每一对第二份左右对调（像素对得上）、校准图左右一模一样（无 Pillow 时不报此条看下一条）$chk" $?
has "$chk" 'pad_ok=1' || has "$chk" 'has_pillow=0'; ok "界面盲比·高度不同的图补底色、不拉伸（html 方式无 Pillow 时跳过此条）$chk" $?
has "$chk" 'meta_ok=1' && has "$chk" 'mtime_ok=1'; ok "界面盲比·图片文件名和元数据不透露哪边是新的、修改时间都一样 $chk" $?
has "$chk" 'png_count_ok=1' || has "$chk" 'html_ok=1'; ok "界面盲比·有 Pillow 出并排图、没有出并排 html（两种都数得清份数）$chk" $?
# 同种子重跑一遍，编号和哪边是新要完全一样（随机可复现，不靠运气）
python3 "$H/scripts/ui/pair.py" make --old "$U/old" --new "$U/new" --out "$U/pair2" --key "$U/key2.json" --seed 42 >/dev/null 2>&1
det="$(python3 -c '
import json,sys
a=json.load(open(sys.argv[1])); b=json.load(open(sys.argv[2]))
f=lambda k: [(i["id"],i["kind"],i["left_is_new"]) for i in k["items"]]
print("det_ok=%d" % (1 if f(a)==f(b) else 0))' "$U/key.json" "$U/key2.json")"
has "$det" 'det_ok=1'; ok "界面盲比·同一种子重跑编号和左右安排不变 $det" $?
# 答案表放进给评目录要当场拒绝；两个包完全对不上也要说清、不崩
python3 "$H/scripts/ui/pair.py" make --old "$U/old" --new "$U/new" --out "$U/pair" --key "$U/pair/key.json" --seed 1 >/dev/null 2>&1; krc=$?
mkdir -p "$U/empty"
nmout="$(python3 "$H/scripts/ui/pair.py" make --old "$U/old" --new "$U/empty" --out "$U/pair3" --seed 1 2>&1)"; nmrc=$?
[ "$krc" != 0 ] && [ "$nmrc" != 0 ] && has "$nmout" '对不齐' && ! has "$nmout" 'Traceback'; ok "界面盲比·答案表拒放进给评目录、没有能配对的图说清对不齐且不崩" $?
# 没有 Pillow 的那条路：用替身挡住 PIL，强制走 html
mkdir -p "$U/nopil/PIL"; printf 'raise ImportError("blocked")\n' > "$U/nopil/PIL/__init__.py"
hout="$(PYTHONPATH="$U/nopil" python3 "$H/scripts/ui/pair.py" make --old "$U/old" --new "$U/new" --out "$U/pair-html" --key "$U/key-html.json" --seed 7 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$hout" '图片方式：html' && [ -f "$U/pair-html/pair.html" ] && [ "$(find "$U/pair-html/assets" -type f | wc -l | tr -d ' ')" = 10 ] && ! has "$hout" 'Traceback'; ok "界面盲比·没有 Pillow 时出并排 html 并说清是哪种 $hout" $?
# 计分：造两份答卷（alice 两屏都一致但一新一旧；bob 一屏正反不一致、一屏分不出、校准图分出高下）
python3 - "$U" <<'PYANS'
import json, os, sys
base = sys.argv[1]
key = json.load(open(os.path.join(base, "key.json"), encoding="utf-8"))
by = {i["id"]: i for i in key["items"]}
def pick(it, want):
    if want == "tie":
        return "分不出"
    if want == "left":
        return "左"
    if want == "new":
        return "左" if it["left_is_new"] else "右"
    return "右" if it["left_is_new"] else "左"
def rows(who, wants):
    out = []
    for g, want in zip(key["groups"], wants):
        for vid in g["variants"]:
            p = "左" if want == "flip" else pick(by[vid], want)
            out.append({"who": who, "id": vid, "pick": p, "why": "x"})
    return out
def dump(name, rs):
    open(os.path.join(base, name), "w", encoding="utf-8").write(
        "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rs))
# groups 顺序建包时定：前两组是两屏，末组校准；按页认更稳
want_map = {("home", "empty"): ("new", "old"), ("home", "normal"): ("old", "new")}
# alice: empty 新赢， normal 旧赢，校准分不出；bob: empty 正反都选左（不一致），normal 分不出，校准选左
alice, bob, allnew, allold = [], [], [], []
for g in key["groups"]:
    scr = (g["page"], g["state"])
    for vid in g["variants"]:
        it = by[vid]
        if g["kind"] == "calibration":
            alice.append({"who": "alice", "id": vid, "pick": "分不出", "why": "x"})
            bob.append({"who": "bob", "id": vid, "pick": "左", "why": "x"})
        else:
            a_new, a_old = want_map[scr]
            alice.append({"who": "alice", "id": vid, "pick": pick(it, a_new), "why": "x"})
            bob.append({"who": "bob", "id": vid,
                        "pick": "左" if scr == ("home", "empty") else "分不出", "why": "x"})
            allnew.append({"who": "alice", "id": vid, "pick": pick(it, "new"), "why": "x"})
            allold.append({"who": "alice", "id": vid, "pick": pick(it, "old"), "why": "x"})
for rs in (allnew, allold):
    for g in key["groups"]:
        if g["kind"] == "calibration":
            rs.append({"who": "alice", "id": g["variants"][0], "pick": "分不出", "why": "x"})
dump("ans-alice.jsonl", alice)
dump("ans-bob.jsonl", bob)
dump("ans-allnew.jsonl", allnew)
dump("ans-allold.jsonl", allold)
# 坏答卷：缺一屏、重复答、不认得的编号、pick 写错、一行不是 JSON
bad = list(alice[:2])
bad.append(dict(alice[0]))
bad.append({"who": "alice", "id": "pdeadbeef", "pick": "左", "why": "x"})
bad.append({"who": "alice", "id": alice[2]["id"], "pick": "好看", "why": "x"})
with open(os.path.join(base, "ans-bad.jsonl"), "w", encoding="utf-8") as f:
    f.write("这不是JSON\n")
    for r in bad:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
print("ans_ok=1")
PYANS
sout="$(python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-alice.jsonl" "$U/ans-bob.jsonl" 2>&1)"; src=$?
[ "$src" = 0 ] && has "$sout" 'home / empty / 宽 1440：新赢 1 平 0.5 旧赢 0' && has "$sout" 'home / normal / 宽 1440：新赢 0 平 0.5 旧赢 1'; ok "界面盲比·计分：正反一致才算赢、不一致算分不出、两家合起来算每屏赢平输 $sout" $?
has "$sout" '正反一致比例：3/4 = 75%' && has "$sout" '票减半的人：bob' && ! has "$sout" '票减半的人：bob、alice'; ok "界面盲比·打印正反一致比例、校准图分出高下的那家点名减半 $sout" $?
has "$sout" '结论：分不出' && has "$sout" '只在旧包：oldonly'; ok "界面盲比·（新旧各赢一屏时）结论分不出、对不齐的屏不算赢也不算输 $sout" $?
nout="$(python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-allnew.jsonl" 2>&1)"
oout="$(python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-allold.jsonl" 2>&1)"
has "$nout" '结论：留新版' && has "$oout" '结论：退回旧版'; ok "界面盲比·结论三选一：新全赢留新版、旧全赢退回旧版" $?
bout="$(python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-bad.jsonl" 2>&1)"; brc=$?
[ "$brc" = 0 ] && has "$bout" '编号不认得' && has "$bout" '重复答的' && has "$bout" 'pick 写得不对' && has "$bout" '不是一行 JSON' && has "$bout" '漏答' && ! has "$bout" 'Traceback'; ok "界面盲比·漏答、重复答、编号不认得、写错的行都说清且不崩 $bout" $?
# --out-json：写出的 pair.json 与 scripts/ui/gate.py verify --require-pair 联动（赢/平放行、输拦截、缺回执拦截）
jnew="$U/pair-new.json"; jold="$U/pair-old.json"; jtie="$U/pair-tie.json"
python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-allnew.jsonl" --out-json "$jnew" > "$U/score-new.out" 2>&1; jnrc=$?
python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-allold.jsonl" --out-json "$jold" > "$U/score-old.out" 2>&1; jorc=$?
python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-alice.jsonl" "$U/ans-bob.jsonl" --out-json "$jtie" > "$U/score-tie.out" 2>&1; jtrc=$?
jok="$(python3 - "$jnew" "$jold" "$jtie" "$U/score-new.out" "$U/score-old.out" "$U/score-tie.out" <<'PYJ'
import json, sys
a = json.load(open(sys.argv[1], encoding="utf-8"))
b = json.load(open(sys.argv[2], encoding="utf-8"))
c = json.load(open(sys.argv[3], encoding="utf-8"))
need = {"conclusion", "winner", "new", "tie", "old", "agree", "comparable", "per_screen"}
assert need <= set(a) and need <= set(b) and need <= set(c), "缺字段"
assert a["conclusion"] == "留新版" and a["winner"] == "new" and a["new"] > a["old"], a
assert b["conclusion"] == "退回旧版" and b["winner"] == "old" and b["old"] > b["new"], b
assert c["conclusion"] == "分不出" and c["winner"] == "tie" and c["new"] == c["old"], c
assert a["agree"] == 2 and a["comparable"] == 2 and c["agree"] == 3 and c["comparable"] == 4, (a, c)
assert isinstance(a["per_screen"], list) and len(a["per_screen"]) == 2, a["per_screen"]
for row in a["per_screen"]:
    assert {"page", "state", "width", "new", "tie", "old"} <= set(row), row
assert "结论：留新版" in open(sys.argv[4], encoding="utf-8").read()
assert "结论：退回旧版" in open(sys.argv[5], encoding="utf-8").read()
assert "结论：分不出" in open(sys.argv[6], encoding="utf-8").read()
print("outjson_ok=1")
PYJ
)"; has "$jok" 'outjson_ok=1' && [ "$jnrc$jorc$jtrc" = 000 ]; ok "界面盲比·--out-json 写出与 gate verify 兼容的 pair.json 回执（赢/平/输三种结论、per_screen、原终端输出不变）$jok" $?
# --out-json 父目录建不了（父路径是文件）时不得抛 UnboundLocalError/Traceback，干净报错退 2；文案“回执”不再写“收执”
printf 'blocker\n' > "$U/outjson-blocker"
bj="$(python3 "$H/scripts/ui/pair.py" score --key "$U/key.json" --answers "$U/ans-allnew.jsonl" --out-json "$U/outjson-blocker/pair.json" 2>&1)"; bjrc=$?
[ "$bjrc" = 2 ] && has "$bj" '回执 JSON 写不了' && ! has "$bj" 'Traceback' && ! has "$bj" 'UnboundLocalError' && ! has "$bj" '收执'
ok "界面盲比·--out-json 父目录建不了（父路径是文件）：干净报错退 2、不抛 Traceback，文案为回执 $bj" $?
uigroot="$U/uigroot"; mkdir -p "$uigroot/.factory" "$uigroot/ev/shots"
ui_png "$uigroot/ev/shots/home__normal__1440.png" 1440 900
ui_png "$uigroot/ev/shots/home__normal__390.png" 390 844
python3 - "$uigroot/ev/manifest.json" <<'PYMAN'
import json, sys
json.dump([{"file": "shots/home__normal__1440.png", "page": "home", "state": "normal", "width": 1440},
           {"file": "shots/home__normal__390.png", "page": "home", "state": "normal", "width": 390}],
          open(sys.argv[1], "w", encoding="utf-8"))
PYMAN
printf '[]\n' > "$uigroot/ev/measure.json"
cp "$jnew" "$uigroot/ev/pair.json"; vwin="$(python3 "$H/scripts/ui/gate.py" verify "$uigroot/ev" --root "$uigroot" --require-pair 2>&1)"; vwinrc=$?
cp "$jtie" "$uigroot/ev/pair.json"; vtie="$(python3 "$H/scripts/ui/gate.py" verify "$uigroot/ev" --root "$uigroot" --require-pair 2>&1)"; vtierc=$?
cp "$jold" "$uigroot/ev/pair.json"; vlose="$(python3 "$H/scripts/ui/gate.py" verify "$uigroot/ev" --root "$uigroot" --require-pair 2>&1)"; vloserc=$?
rm -f "$uigroot/ev/pair.json"
vmiss="$(python3 "$H/scripts/ui/gate.py" verify "$uigroot/ev" --root "$uigroot" --require-pair 2>&1)"; vmissrc=$?
[ "$vwinrc" = 0 ] && has "$vwin" '盲比回执为赢' && [ "$vtierc" = 0 ] && has "$vtie" '盲比回执为平' && [ "$vloserc" = 2 ] && has "$vlose" '结论为输' && [ "$vmissrc" = 2 ] && has "$vmiss" 'pair.json'
ok "界面盲比·pair.json 与 gate verify --require-pair 联动：留新版/分不出放行，退回旧版和缺回执拦下 $vwin | $vtie | $vlose | $vmiss" $?
