#!/usr/bin/env python3
"""Input: 草稿文件、项目名、项目专属词表文件（可不存在）。Output: 像没脱敏的行，有就退出 1。Pos: fac issue 发公开 issue 之前查。"""
import ipaddress, re, sys
from pathlib import Path

PATTERNS = [
    ("本机路径", r"/home/[^\s/]+|/Users/[^\s/]+|[A-Za-z]:\\Users\\"),
    ("邮箱", r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z.]{2,}"),
    ("密钥", r"github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{16,}|npm_[A-Za-z0-9]{20,}"
             r"|(AKIA|ASIA)[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30,}|xox[abpr]-[0-9A-Za-z-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    ("密钥", r"(?i)\b(password|passwd|secret|token|api[_-]?key)\b\s*[:=]\s*\S{6,}"),
    ("内网地址", r"\b10\.\d{1,3}\.\d{1,3}\.\d{1,3}\b|\b192\.168\.\d{1,3}\.\d{1,3}\b|\b172\.(1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3}\b"),
]

def private_v6(token):
    # 句末标点会被一起抠出来（fd00::1. 或 fd00:::），从结尾一个一个去掉，每去一个试一次
    t, ip = token, None
    while t and ip is None:
        try:
            ip = ipaddress.ip_address(t)
        except ValueError:
            if t[-1] not in ".:":
                return False
            t = t[:-1]
    if ip is None:
        return False
    # 只认内网（fc00::/7）和本机链路（fe80::/10）；文档示例 2001:db8:: 不算
    return ip.version == 6 and (ip in ipaddress.ip_network("fc00::/7") or ip in ipaddress.ip_network("fe80::/10"))


def main(draft, project, terms_file):
    words = [w.strip() for w in ([project] + (Path(terms_file).read_text(encoding="utf-8").splitlines() if Path(terms_file).is_file() else [])) if len(w.strip()) >= 2]
    bad = 0
    for n, line in enumerate(Path(draft).read_text(encoding="utf-8").splitlines(), 1):
        hits = [name for name, p in PATTERNS if re.search(p, line)]
        hits += ["内网地址" for t in re.findall(r"[0-9A-Fa-f:.]*:[0-9A-Fa-f:.]+", line) if private_v6(t)][:1]
        hits += ["项目名" for w in words if w.lower() in line.lower()][:1]
        if hits:
            bad = 1
            print(f"{n}: [{'、'.join(dict.fromkeys(hits))}] {line[:120]}")
    sys.exit(bad)

if __name__ == "__main__":
    main(*sys.argv[1:4])
