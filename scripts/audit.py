#!/usr/bin/env python3
# Input: 会话记录、已装的 skill、派工流水。Output: 纯文本清单，过程打分并进 grades.tsv。Pos: 由 fac 的 said、skills、stats、sweep、swept 调用，不联网，不删别人的东西。
import glob, json, os, re, sys, time
from datetime import datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import forms  # noqa: E402
import metrics  # noqa: E402
try:   # scripts/report.py：统一复盘的验收行剔除口径；隔离夹具没拷它时用下面的同口径回退
    import report as report_mod  # noqa: E402
except ImportError:  # pragma: no cover
    report_mod = None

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


def jsonl(p):
    out = []
    try:
        for line in open(p, encoding="utf-8", errors="replace"):
            try:
                out.append(json.loads(line))
            except ValueError:
                pass
    except OSError:
        pass
    return out


def tsv(p):
    try:
        return [l.rstrip("\n").split("\t") for l in open(p, encoding="utf-8", errors="replace") if l.strip()]
    except OSError:
        return []


def sample(fd, n, grader):
    """抽几件干完、没打过分、不是打分那家做的活。没跑成的排前面；远程环境失败、额度耗尽、超时未起跑和空轮不抽。"""
    import random
    done = {(r[2], r[3], r[0]) for r in tsv(f"{fd}/grades.tsv") if len(r) > 3}
    last = {}
    for d in metrics.end_rows(f"{fd}/cost.jsonl"):
        last[(d.get("job"), d.get("engine"))] = d
    week, pool = time.time() - 7 * 86400, []
    for (job, eng), d in last.items():
        out = f"{fd}/{job}/out-{eng}"
        stdout = f"{out}/stdout.txt"
        if d.get("role") not in ("作者", "验收") or eng == grader or not os.path.exists(stdout):
            continue
        if stamp({"timestamp": d.get("t", "")}) < week or (job, eng, d.get("t")) in done:
            continue
        raw = f"{out}/raw.ndjson"
        empty_round = forms.blank_stdout_file(stdout) and (not os.path.isfile(raw) or os.path.getsize(raw) == 0)
        if d.get("rc") in (73, 75, 76, 124) or os.path.exists(f"{out}/quota-exhausted.txt") or empty_round:
            continue
        pool.append((d.get("rc") == 0, random.random(), d, out))
    for _, _, d, out in sorted(pool, key=lambda x: x[:2])[: int(n)]:
        full = f"{out}/brief.full.md"
        # 若该轮目录已有 brief.full.md（如外部派工盒留存的当轮全本）则优先用它，否则回退 brief.run.md。
        brief = full if os.path.isfile(full) and os.path.getsize(full) > 0 else f"{fd}/{d['job']}/brief.run.md"
        print("\t".join([d["job"], d["engine"], d["t"], d.get("ver") or "没记版本", brief, out]))


DIMS, MARKS = ("要求", "效率", "规矩"), ("过", "不过", "说不准")


def grades(fd, gd, ledger):
    """把这次巡园的过程打分并进总账。差评必须写清怎样能避免，并自动记进台账，等人拔根。"""
    info = {(r[0], r[1]): r for r in tsv(f"{gd}/sample.tsv") if len(r) > 3}
    rows, bad = [], []
    for r in tsv(f"{gd}/grades.tsv"):
        if r[0].strip() == "活名":
            continue
        r = [x.strip() for x in r] + [""] * (6 - len(r))
        k = info.get((r[0], r[1]))
        if not k or r[2] not in DIMS or r[3] not in MARKS:
            bad.append("看不懂这一行：" + " | ".join(r))
        elif r[3] == "不过" and not (r[4] and r[5]):
            bad.append(f"{r[0]}（{r[2]}）判了不过，没写证据或怎样能避免")
        else:
            rows.append([k[2], k[3], r[0], r[1], r[2], r[3], r[4], r[5]])
    if bad:
        print("\n".join(bad) + f"\n改好 {gd}/grades.tsv 再 fac swept", file=sys.stderr)
        sys.exit(1)
    with open(f"{fd}/grades.tsv", "a", encoding="utf-8") as f:
        f.writelines("\t".join(r) + "\n" for r in rows)
    os.rename(f"{gd}/grades.tsv", f"{gd}/grades.done.tsv")
    poor = [r for r in rows if r[5] == "不过"]
    if poor:
        cell = lambda s: s.replace("|", "／")
        new = "".join(f"| 过程差评·{r[4]}：{cell(r[7])} | {r[2]}（{r[3]}）{r[0][:10]}：{cell(r[6])} | 无 | 待拔根 |\n" for r in poor)
        s = open(ledger, encoding="utf-8").read() if os.path.exists(ledger) else ""
        h = "## 过程打分抓到的\n"
        sep = "|---|---|---|---|\n"
        if h in s:
            i = s.index(sep, s.index(h)) + len(sep)
            s = s[:i] + new + s[i:]
        else:
            s = s.rstrip() + "\n\n" + h + "| 怎样能避免 | 出现记录 | 当前拦法 | 状态 |\n" + sep + new
        with open(ledger, "w", encoding="utf-8") as f:
            f.write(s.lstrip())
    for r in poor:
        print(f"差评：{r[2]}（{r[3]}）{r[4]}。怎样能避免：{r[7]}")


def _int0(r, i):
    try:
        return int(r[i] or 0) if len(r) > i else 0
    except ValueError:
        return 0


def stats(fd):
    V, NO = {}, "没记版本"
    def at(v):
        return V.setdefault(v or NO, dict(run=0, fail=0, land=0, rev=0, au=0, acc=0, ok=0, byp=0, g=0, gok=0))
    for d in metrics.end_rows(f"{fd}/cost.jsonl"):
        x = at(d.get("ver"))
        x["run"] += 1
        x["fail"] += d.get("rc") != 0
    for r in tsv(f"{fd}/landed.tsv"):
        if len(r) < 3:
            continue
        x = at(r[1])
        x["land"] += 1
        x["rev"] += _int0(r, 3)
        x["au"] += _int0(r, 4)
        x["byp"] += _int0(r, 5)
    def skip_accept(r):
        if report_mod is not None:
            try:
                return report_mod.accept_skipped(r)
            except Exception:
                pass
        if len(r) < 5 or r[4] in ("环境失败", "没结论"):
            return True
        return len(r) > 5 and r[5] in ("环境失败", "没结论")

    first = set()
    for r in tsv(f"{fd}/accepts.tsv"):
        if skip_accept(r) or not r[2]:
            continue
        if r[2] not in first:          # 只看每件活的第一次验收（环境失败/没结论不算）
            first.add(r[2])
            x = at(r[1])
            x["acc"] += 1
            x["ok"] += r[4] == "VERIFIED"
    for r in tsv(f"{fd}/grades.tsv"):
        if len(r) < 6:
            continue
        if r[5] != "说不准":
            x = at(r[1])
            x["g"] += 1
            x["gok"] += r[5] == "过"
    if not V:
        print("还没有记录。")
        return
    per = lambda a, b: f"{a / b:.1f}" if b else "-"
    pct = lambda a, b: f"{a * 100 // b}%({a}/{b})" if b else "-"
    print("版本\t派工\t没跑成\t合并\t每件写几遍\t每件审几轮\t每件绕闸\t验收一次过\t过程打分过")
    for v in V:   # 按先后出现的顺序
        x = V[v]
        print("\t".join([v, str(x["run"]), pct(x["fail"], x["run"]), str(x["land"]), per(x["au"], x["land"]), per(x["rev"], x["land"]), per(x["byp"], x["land"]), pct(x["ok"], x["acc"]), pct(x["gok"], x["g"])]))
    small = [v for v in V if v != NO and V[v]["land"] < 10]
    if small:
        print(f"合并不到 10 件的版本（{'、'.join(small)}）数字还不稳，别急着下结论。活的难度不一样，也会影响数字。")


if __name__ == "__main__":
    cmd, a = sys.argv[1], sys.argv[2:]
    if cmd in ("said", "skills"):
        {"said": said, "skills": skills}[cmd](a[0], int(a[1]))
    else:
        {"sample": sample, "grades": grades, "stats": stats}[cmd](*a)
