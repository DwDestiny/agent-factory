#!/usr/bin/env python3
# 界面硬闸的公共工具：配置读取、放行开关、路径根定位、命令行解析与输出。
import json
import os
import sys
from pathlib import Path

DESKTOP_MIN = 1280
MOBILE_MAX = 430


def read_config(root):
    cfg = {}
    p = Path(root) / ".factory" / "config"
    try:
        lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return cfg
    for raw in lines:
        s = raw.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        k, v = k.strip(), v.strip()
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            v = v[1:-1]
        if k:
            cfg[k] = v
    return cfg


def setting(root, key):
    v = os.environ.get(key)
    if v is not None and v.strip() != "":
        return v.strip()
    return read_config(root).get(key, "").strip()


def bypass_reason(root):
    ui = setting(root, "FAC_UI").lower()
    if ui in ("no", "off", "false", "0"):
        return "FAC_UI=no（纯命令行项目，界面硬闸自动放行）"
    design = setting(root, "FAC_UI_DESIGN").lower()
    if design in ("off", "no", "false", "0"):
        return "FAC_UI_DESIGN=off（设计硬闸已关闭，自动放行）"
    return ""


def has_marker(d):
    return (d / ".factory").exists() or (d / ".git").exists()


def ancestor_root(start):
    p = Path(start).resolve()
    if p.is_file():
        p = p.parent
    for d in [p] + list(p.parents):
        if has_marker(d):
            return d
    return p


def emit(as_json, data, lines):
    if as_json:
        print(json.dumps(data, ensure_ascii=False, indent=2))
    else:
        for line in lines:
            print(line)


def parse_args(argv, flags, values):
    opts, pos, i = {}, [], 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            return None, None, "help"
        if a == "--":
            pos.extend(argv[i + 1:])
            break
        if a.startswith("--"):
            name, eq, val = a.partition("=")
            if name in flags:
                if eq:
                    return None, None, "参数不接受值：%s" % name
                opts[name] = True
            elif name in values:
                if not eq:
                    i += 1
                    if i >= len(argv):
                        return None, None, "%s 后面要写值" % name
                    val = argv[i]
                opts[name] = val
            else:
                return None, None, "不认识的参数：%s" % a
        elif a.startswith("-") and a != "-":
            return None, None, "不认识的参数：%s" % a
        else:
            pos.append(a)
        i += 1
    return opts, pos, None


def split_command(argv, subs):
    """返回 (sub, rest, lead, err, help_flag)。开头的 --json/--root 也认。"""
    i, lead = 0, {}
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            return None, None, lead, None, True
        if a == "--json":
            lead["--json"] = True
            i += 1
        elif a == "--root" or a.startswith("--root="):
            if a == "--root":
                if i + 1 >= len(argv):
                    return None, None, lead, "--root 后面要写值", False
                lead["--root"] = argv[i + 1]
                i += 2
            else:
                lead["--root"] = a.split("=", 1)[1]
                i += 1
        elif a.startswith("-"):
            return None, None, lead, "不认识的参数：%s" % a, False
        else:
            break
    if i >= len(argv):
        return None, None, lead, None, False
    sub = argv[i]
    if sub not in subs:
        return None, None, lead, "不认识的子命令：%s（有这些：%s）" % (sub, "、".join(subs)), False
    return sub, argv[i + 1:], lead, None, False


def usage_error(msg, as_json=False):
    if as_json:
        print(json.dumps({"ok": False, "error": msg}, ensure_ascii=False))
    else:
        print("fac ui gate：" + msg, file=sys.stderr)
    return 2
