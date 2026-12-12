# Input: 一份 json（title, sub, legend, stages, lanes, cards, links, foot），格式见 example.json，出来是 example.png 的样子
# Output: SVG 泳道图；再用 Chrome 无头截 PNG：
#   python3 swim.py example.json out.svg  -> 打印 宽 高
#   google-chrome --headless=new --force-device-scale-factor=2 --window-size=宽,高 --screenshot=out.png file://$PWD/out.svg
# Pos: 工厂第 2 步“梳理业务”画泳道图用；横着是阶段，竖着是角色，每格写这个角色这一步用什么功能
import json, sys, html
spec = json.load(open(sys.argv[1], encoding='utf-8'))
out = sys.argv[2]
D64 = 'stroke-dasharray="6,4"'
D63 = 'stroke-dasharray="6,3"'
E = lambda s: html.escape(s, quote=True)
FONT = "'Noto Sans CJK SC','Noto Sans SC','Source Han Sans SC',sans-serif"
LANE_W, X0, COLW, GAP = 190, 24, 320, 26
CARDW = COLW - 20
LINE_H, HEAD_H = 19, 40
stages, lanes, cards, links = spec['stages'], spec['lanes'], spec['cards'], spec['links']
ns = len(stages)
colx = [X0 + LANE_W + 16 + i*(COLW+GAP) for i in range(ns)]
W = colx[-1] + COLW + 24
def ch(c): return HEAD_H + 8 + LINE_H*len(c['lines'])
# lane heights
cells = {}
for c in cards: cells.setdefault((c['lane'], c['stage']), []).append(c)
TOP = 150
lane_y, y = {}, TOP
for ln in lanes:
    hmax = 0
    for s in range(ns):
        cs = cells.get((ln['id'], s), [])
        h = sum(ch(c) for c in cs) + 34*max(0, len(cs)-1)
        hmax = max(hmax, h)
    lh = max(hmax + 40, 120)
    lane_y[ln['id']] = (y, lh); y += lh + 14
H = y + 70
pos = {}
for (lid, s), cs in cells.items():
    ly, lh = lane_y[lid]
    tot = sum(ch(c) for c in cs) + 34*(len(cs)-1)
    cy = ly + (lh - tot)/2
    for c in cs:
        pos[c['id']] = (colx[s]+10, cy, CARDW, ch(c), c)
        cy += ch(c) + 34
P = []
P.append(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="{FONT}">')
cols = {'blue':'#2563EB','purple':'#7C3AED','amber':'#D97706','green':'#059669','red':'#DC2626','slate':'#475569','teal':'#0D9488','pink':'#DB2777'}
P.append('<defs><filter id="sh" x="-4%" y="-6%" width="108%" height="116%"><feDropShadow dx="0" dy="2" stdDeviation="3" flood-color="#0F172A" flood-opacity="0.08"/></filter>')
for k,v in cols.items():
    P.append(f'<marker id="a-{k}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto"><path d="M0 1L10 5L0 9z" fill="{v}"/></marker>')
P.append('</defs>')
P.append(f'<rect width="{W}" height="{H}" fill="#F8FAFC"/>')
P.append(f'<rect x="24" y="16" width="{W-48}" height="66" rx="12" fill="#0F172A"/>')
P.append(f'<text x="48" y="46" font-size="23" font-weight="700" fill="#fff">{E(spec["title"])}</text>')
P.append(f'<text x="48" y="70" font-size="13.5" fill="#CBD5E1">{E(spec["sub"])}</text>')
lx = W - 560
for i,(lab,colr,dash) in enumerate(spec['legend']):
    xx = lx + i*180
    P.append(f'<line x1="{xx}" y1="49" x2="{xx+34}" y2="49" stroke="{cols[colr]}" stroke-width="2.5" {D64 if dash else ""}/>')
    P.append(f'<text x="{xx+42}" y="54" font-size="13" fill="#E2E8F0">{E(lab)}</text>')
P.append(f'<rect x="24" y="94" width="{LANE_W}" height="44" rx="8" fill="#E2E8F0"/><text x="{24+LANE_W/2}" y="122" text-anchor="middle" font-size="15" font-weight="700" fill="#334155">角色 \\ 阶段</text>')
for i,s in enumerate(stages):
    P.append(f'<rect x="{colx[i]}" y="94" width="{COLW}" height="44" rx="8" fill="#1E293B"/><text x="{colx[i]+COLW/2}" y="122" text-anchor="middle" font-size="15" font-weight="700" fill="#F8FAFC">{E(s)}</text>')
for ln in lanes:
    ly, lh = lane_y[ln['id']]; c = cols[ln['color']]
    P.append(f'<rect x="24" y="{ly}" width="{W-48}" height="{lh}" rx="10" fill="{ln["bg"]}" stroke="#CBD5E1"/>')
    P.append(f'<rect x="24" y="{ly}" width="8" height="{lh}" rx="4" fill="{c}"/>')
    P.append(f'<rect x="40" y="{ly+10}" width="{LANE_W-22}" height="{lh-20}" rx="8" fill="#fff" stroke="{c}" stroke-width="1.2"/>')
    P.append(f'<text x="{40+(LANE_W-22)/2}" y="{ly+lh/2-4}" text-anchor="middle" font-size="17" font-weight="700" fill="{c}">{E(ln["name"])}</text>')
    for j,sl in enumerate(ln.get('sub','').split('\n')):
        P.append(f'<text x="{40+(LANE_W-22)/2}" y="{ly+lh/2+20+j*17}" text-anchor="middle" font-size="12.5" fill="#64748B">{E(sl)}</text>')
for i in range(1, ns):
    vx = colx[i] - GAP/2
    P.append(f'<line x1="{vx}" y1="{TOP}" x2="{vx}" y2="{y-14}" stroke="#CBD5E1" stroke-dasharray="4,4"/>')
# links (drawn before cards so cards cover overlaps)
L = []
for k, lk in enumerate(links):
    a, b = pos[lk['from']], pos[lk['to']]
    c = cols[lk.get('color','slate')]; dash = 'stroke-dasharray="6,4"' if lk.get('dash') else ''
    ax, ay, aw, ah, ac = a; bx, by, bw, bh, bc = b
    off = lk.get('off', 0)
    if ac['stage'] == bc['stage']:
        x = ax + aw/2 + off
        if by > ay: pts = [(x, ay+ah), (x, by)]
        else: pts = [(x, ay), (x, by+bh)]
        mx, my = x, (pts[0][1]+pts[1][1])/2
    elif bc['stage'] > ac['stage']:
        gx = bx - 10 - GAP/2 + 10 + off if True else 0
        gx = colx[bc['stage']] - GAP/2 + off
        y1 = ay + ah/2 + lk.get('dy1',0); y2 = by + bh/2 + lk.get('dy2',0)
        pts = [(ax+aw, y1), (gx, y1), (gx, y2), (bx, y2)]
        mx, my = gx, (y1+y2)/2
    else:
        gx = colx[ac['stage']] - GAP/2 + off
        y1 = ay + ah/2 + lk.get('dy1',0); y2 = by + bh/2 + lk.get('dy2',0)
        pts = [(ax, y1), (gx, y1), (gx, y2), (bx+bw, y2)]
        mx, my = gx, (y1+y2)/2
    ps = ' '.join(f'{p[0]},{p[1]}' for p in pts)
    L.append(f'<polyline points="{ps}" fill="none" stroke="{c}" stroke-width="2.2" {dash} marker-end="url(#a-{lk.get("color","slate")})"/>')
    if lk.get('label'):
        tw = len(lk['label'])*12.5 + 14
        mx += lk.get('lx',0); my += lk.get('ly',0)
        if 'lyAbs' in lk: my = lane_y[lk['lyAbs']][0] + lane_y[lk['lyAbs']][1]/2
        L.append(f'<rect x="{mx-tw/2}" y="{my-11}" width="{tw}" height="21" rx="5" fill="#fff" stroke="{c}" stroke-width="1"/><text x="{mx}" y="{my+4.5}" text-anchor="middle" font-size="12" font-weight="600" fill="{c}">{E(lk["label"])}</text>')
P += [l for l in L if l.startswith('<polyline')]
for cid,(x,yy,w,h,c) in pos.items():
    lc = cols[c.get('color') or next(l['color'] for l in lanes if l['id']==c['lane'])]
    fill = '#FEF2F2' if c.get('gap') else '#FFFFFF'
    bd = '#DC2626' if c.get('gap') else lc
    P.append(f'<g filter="url(#sh)"><rect x="{x}" y="{yy}" width="{w}" height="{h}" rx="9" fill="{fill}" stroke="{bd}" stroke-width="1.6" {D63 if c.get("later") else ""}/>')
    bw = max(34, len(c['badge'])*8.5+14)
    P.append(f'<rect x="{x+10}" y="{yy+11}" width="{bw}" height="21" rx="5" fill="{bd}"/><text x="{x+10+bw/2}" y="{yy+26}" text-anchor="middle" font-size="11.5" font-weight="700" fill="#fff">{E(c["badge"])}</text>')
    P.append(f'<text x="{x+18+bw}" y="{yy+27}" font-size="14.5" font-weight="700" fill="#0F172A">{E(c["title"])}</text>')
    for j,line in enumerate(c['lines']):
        P.append(f'<text x="{x+13}" y="{yy+HEAD_H+13+j*LINE_H}" font-size="12.5" fill="#475569">{E(line)}</text>')
    P.append('</g>')
P += [l for l in L if not l.startswith('<polyline')]
fy = y + 4
P.append(f'<rect x="24" y="{fy}" width="{W-48}" height="48" rx="8" fill="#fff" stroke="#CBD5E1"/>')
P.append(f'<text x="44" y="{fy+30}" font-size="13.5" fill="#334155"><tspan font-weight="700" fill="#0F172A">{E(spec["foot"][0])}</tspan>{E(spec["foot"][1])}</text>')
P.append('</svg>')
open(out, 'w', encoding='utf-8').write('\n'.join(P))
print(W, H)
