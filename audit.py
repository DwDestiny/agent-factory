#!/usr/bin/env python3
# Input: Claude Code 的会话记录和已装的 skill。Output: 纯文本清单。Pos: 由 fac said、fac skills 调用，只读，不联网，不删任何东西。
import glob, json, os, re, sys, time
from datetime import datetime

HOME = os.path.expanduser("~")
C = os.environ.get("CLAUDE_CONFIG_DIR") or HOME + "/.claude"


def logs(days, under="*"):
    cut = time.time() - days * 86400
    for f in glob.glob(f"{C}/projects/{under}/**/*.jsonl", recursive=True):
        try:
            if os.path.getmtime(f) >= cut:
                yield f
        except OSError:
            pass


def stamp(d):
    try:
        return datetime.fromisoformat(d["timestamp"].replace("Z", "+00:00")).timestamp()
    except Exception:
        return 0


def said(root, days):
    """用户在这个项目里亲手说过的话。"""
    cut, rows = time.time() - days * 86400, {}
    for f in logs(days, re.sub(r"[^A-Za-z0-9]", "-", root) + "*"):
        for line in open(f, "rb"):
            if b'"human"' not in line:
                continue
            try:
                d = json.loads(line)
            except ValueError:
                continue
            o, cwd = d.get("origin"), d.get("cwd") or ""
            if d.get("type") != "user" or not isinstance(o, dict) or o.get("kind") != "human" or stamp(d) < cut:
                continue
            if cwd != root and not cwd.startswith(root + "/"):
                continue
            m = d["message"]["content"]
            t = m if isinstance(m, str) else " ".join(b.get("text", "") for b in m if b.get("type") == "text")
            t = " ".join(re.sub(r"<pasted_content.*?</pasted_content[^>]*>", "（粘贴的内容略）", t, flags=re.S).split())
            if t:
                rows[(d.get("uuid"))] = (stamp(d), t)
    rows = sorted(set(rows.values()))
    for s, t in rows:
        print(time.strftime("%m-%d %H:%M", time.localtime(s)), t[:300])
    print(f"== 共 {len(rows)} 句，最近 {days} 天")


def head(path):
    s = open(path, encoding="utf-8", errors="replace").read()
    m = re.match(r"---\n(.*?)\n---", s, re.S)
    fm = m[1] if m else ""
    def key(k):
        x = re.search(rf"^{k}:[ \t]*(.*(?:\n[ \t]+.*)*)", fm, re.M)
        return " ".join(x[1].split()).strip("'\"") if x else ""
    return key("name"), key("description"), key("disable-model-invocation") == "true", s


def tokens(s):   # 粗估：中文一字一个，其余四个字符一个
    w = len(re.findall(r"[　-鿿＀-￯]", s))
    return w + (len(s) - w) // 4


def skills(root, days):
    """每个 skill 的常驻开销，和最近用没用过。"""
    items = {}
    def add(path, prefix="", where=""):
        n, desc, off, body = head(path)
        base = os.path.basename(os.path.dirname(path))
        full = prefix + (n or base)
        items.setdefault(full, dict(path=path, cost=0 if off else tokens(full + desc), off=off, body=body, dir=base, where=where))
    for p in sorted(glob.glob(f"{C}/skills/*/SKILL.md")):
        add(p)
    for p in sorted(glob.glob(f"{root}/.claude/skills/*/SKILL.md")):
        add(p, where="项目")
    try:
        for name, v in json.load(open(f"{C}/plugins/installed_plugins.json"))["plugins"].items():
            for p in glob.glob(v[0]["installPath"] + "/skills/*/SKILL.md"):
                add(p, name.split("@")[0] + ":", "插件")
    except (OSError, ValueError, KeyError, IndexError):
        pass
    short = {}
    for full, it in items.items():
        for k in {full, full.split(":")[-1], it["dir"]}:
            short.setdefault(k, set()).add(full)
    # 真读过、调用过、跑过它的文件才算用过；光提到名字不算，一条命令扫过五个以上（批量安装、盘点）也不算
    alt = "|".join(sorted(map(re.escape, short), key=len, reverse=True))
    pat = re.compile(rf"skills/({alt})(?=[/\"'\s\\;)])|/({alt})/(?:SKILL\.md|scripts/|references/)|\bskill[\\\"']*\s*:\s*[\\\"'`]+({alt})(?=[\\\"'`])") if short else None
    used, oldest, nlog, cut = {}, time.time(), 0, time.time() - days * 86400
    for f in logs(days) if pat else ():
        nlog += 1
        sess, first = f.split("/subagents/")[0].removesuffix(".jsonl"), True
        for line in open(f, "rb"):
            if not ((b'"tool_use"' in line and b"kill" in line) or b"<command-name>" in line):
                continue
            try:
                d = json.loads(line)
            except ValueError:
                continue
            t = stamp(d)
            if t < cut:
                continue
            if first:
                oldest, first = min(oldest, t), False
            c = d.get("message", {}).get("content")
            found = set()
            if d.get("type") == "assistant":
                for b in c if isinstance(c, list) else ():
                    if isinstance(b, dict) and b.get("type") == "tool_use":
                        one = {x or y or z for x, y, z in pat.findall(json.dumps(b.get("input"), ensure_ascii=False))}
                        if len(one) < 5:
                            found |= one
            else:
                s = c if isinstance(c, str) else json.dumps(c, ensure_ascii=False)
                found = {x.strip() for x in re.findall(r"<command-name>/?([^<]+)</command-name>", s)} & set(short)
            for m in found:
                for full in short[m]:
                    u = used.setdefault(full, [set(), 0])
                    u[0].add(sess)
                    u[1] = max(u[1], t)
    span = int((time.time() - oldest) / 86400 + 0.5)
    print(f"翻了 {nlog} 份会话记录，最近 {min(span, days)} 天。开销是粗估：每次对话都要带上的名字加简介，宿主可能会截短。")
    if nlog == 0:
        print("没有会话记录，判断不了哪些没用过。")
        return
    out = []
    for full, it in items.items():
        u = used.get(full, [set(), 0])
        by = [o for o, x in items.items() if o != full and used.get(o) and x["dir"] != it["dir"] and re.search(r"(?<![\w-])" + re.escape(it["dir"]) + r"(?![\w-])", x["body"])]
        if u[0]:
            v = "用过"
        elif it["off"]:
            v = "不占"
        elif time.time() - os.stat(it["path"]).st_mtime < 14 * 86400:
            v = "新装"
        elif by:
            v = "待查"
        else:
            v = "可删"
        out.append((["可删", "待查", "新装", "不占", "用过"].index(v), -it["cost"], v, it["cost"], len(u[0]), full, it["where"], by))
    print("\n判断\t开销\t用过的会话数\t名字")
    for _, _, v, cost, n, full, where, by in sorted(out):
        note = f"（{where}）" if where else ""
        if v == "待查":
            note += f"  没用过，但 {by[0]} 的正文提到它"
        if v == "新装":
            note += "  两周内装或改过，先不判"
        print(f"{v}\t{cost}\t{n}\t{full}{note}")
    total, cutok = sum(x[3] for x in out), sum(x[3] for x in out if x[2] == "可删")
    print(f"\n== 共 {len(out)} 个，常驻约 {total}；“可删”{sum(x[2] == '可删' for x in out)} 个，约 {cutok}")
    print("\n常驻的规矩文件：")
    seen = set()
    for p in [f"{C}/CLAUDE.md", f"{root}/CLAUDE.md", f"{root}/AGENTS.md", f"{root}/CLAUDE.local.md"]:
        if os.path.exists(p) and os.path.realpath(p) not in seen:
            seen.add(os.path.realpath(p))
            s = open(p, encoding="utf-8", errors="replace").read()
            print(f"  约 {tokens(s)}\t{len(s.splitlines())} 行\t{p}")


if __name__ == "__main__":
    {"said": said, "skills": skills}[sys.argv[1]](sys.argv[2], int(sys.argv[3]))
