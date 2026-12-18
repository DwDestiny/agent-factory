#!/usr/bin/env python3
"""Input: <工厂目录> [天数=30]，读 blocked.tsv（拦下）和 bypass.tsv（绕过）。Output: 每道闸拦了几件、照做几件、被绕几件、该不该改。Pos: fac gates 调用。
同一件活被同一道闸连拦几次算一件；拦过之后有绕过记录的算“被绕”，没有的算“照做”。"""
import calendar, sys, time
fd, days = sys.argv[1], sys.argv[2]
try: days = float(days)
except ValueError: sys.exit('用法：fac gates [天数]')
GATES = {'验收': '没验收就合', '审查': '驳回审查', '复审': '复审超轮', '共同前提': '没写共同前提', '目标': '目标没说清', '方案': '方案没过审', '需求': '需求没评审', '巡园': '跳过巡园',
         '完整测试': '完整测试', '主线红': '主线红时合并', '材料': '材料没核', '项目配置': '项目配置不一致', '条件': '', '署名': '', '叠分支': '', '全新检出': '', '体检': '', '放行': ''}
def rows(name):
    out = []
    try: raw = open(f'{fd}/{name}', encoding='utf-8', errors='replace').read().splitlines()
    except OSError: return out
    for l in raw:
        c = l.split('\t')
        try: out.append((calendar.timegm(time.strptime(c[0], '%Y-%m-%dT%H:%M:%SZ')), c[1], c[2]))
        except (ValueError, IndexError): pass
    return out
blocked, by, now = rows('blocked.tsv'), rows('bypass.tsv'), time.time()
if not blocked and not by: sys.exit('还没有记录，用一阵再看')
age = (now - min(r[0] for r in blocked or by)) / 86400
blocked, by = ([r for r in x if r[0] >= now - days * 86400] for x in (blocked, by))
print(f'最近 {days:g} 天，记录攒了 {age:.0f} 天\n闸门\t拦下\t照做\t被绕\t看法')
for g, b in GATES.items():
    k = {r[2] for r in blocked if r[1] == g}; w = {r[2] for r in by if b and r[1] == b}
    obey = len(k - w)
    note = '常被绕，看看它哪里难用' if len(w) >= 2 and len(w) >= obey else '管用' if obey else '还看不出来' if k or w or age < 30 else '一直没拦过，还要不要'
    print(g, len(k), obey, len(w), note, sep='\t')
print('没拦过不等于没用：护安全、护数据的留着，别的问用户。')
