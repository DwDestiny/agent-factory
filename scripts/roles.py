"""Personal job assignments. Preview is read-only; commit only the reviewed snapshot."""
import collections
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile

STANDARD = ("主力", "执行", "作者", "设计", "调研", "审查", "验收", "生图")
NAME = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}")
ROLE = re.compile(r"[一-鿿A-Za-z][一-鿿A-Za-z0-9_-]{0,15}")


def check(data):
    if not isinstance(data, dict):
        raise ValueError("岗位表格式错误")
    for role, group in data.items():
        if not ROLE.fullmatch(role) or role in ("重置", "取消"):
            raise ValueError("岗位名应为 1 至 16 个字，以汉字或字母开头")
        if not isinstance(group, list) or not group or any(
                not isinstance(g, str) or not NAME.fullmatch(g) for g in group):
            raise ValueError("岗位需要填写候选名单中的名称")
        if len(group) != len(set(group)) or (role == "主力" and len(group) != 1):
            raise ValueError("主力只能选一个，同一岗位不能重复选人")
    return data


def load(path):
    if path.is_symlink():
        raise ValueError("岗位表不能是软链接")
    if not path.exists():
        return {}
    return check(json.loads(path.read_text(encoding="utf8")))


def save(path, data):
    if not data:
        path.unlink()
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
        temp = Path(out.name)
        try:
            out.write((json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode())
            out.flush()
            os.fsync(out.fileno())
            os.replace(temp, path)
        finally:
            if temp.exists():
                temp.unlink()


def roster(available):
    labels = {"agy": "Antigravity / Gemini", "codex": "Codex",
              "dsh": "DeepSeek Harness", "zcode": "ZCode"}
    return "、".join(f"{labels[g]}（{g}）" if g in labels else g for g in available) or "暂无可用工人"


def describe(data, available):
    if not data:
        return "尚未调岗，沿用当前会话和原有轮换规则"
    def label(g):
        return g if g in available else g + "（不可用）"
    order = list(STANDARD) + sorted(set(data) - set(STANDARD))
    return "；".join(role + "：" + "、".join(map(label, data[role]))
                    for role in order if role in data)


def preview(old, args, available):
    if not args:
        raise ValueError("请指定岗位，例如 主力=codex 执行=zcode,dsh 生图=agy")
    new = old.copy()
    if args == ["重置"]:
        new.clear()
    else:
        seen = set()
        for item in args:
            role, sep, names = item.partition("=")
            if not sep or role in seen or not ROLE.fullmatch(role):
                raise ValueError("每个岗位只写一次，格式为 岗位=候选名,候选名")
            seen.add(role)
            if names == "-":
                if role not in new:
                    raise ValueError("这个岗位尚未设置")
                del new[role]
                continue
            group = re.split("[,，、]", names)
            new[role] = group
            check(new)
            if set(group) - set(available):
                raise ValueError("所选工人不可用，请检查候选名单或启动命令")
    if new == old:
        raise ValueError("岗位没有变化，保留原分工")
    snapshot = json.dumps([old, new, available], sort_keys=True)
    return new, hashlib.sha256(snapshot.encode()).hexdigest()[:16]


def show_change(old, new, available):
    print("原分工：" + describe(old, available))
    print("拟调整：" + describe(new, available))
    print("范围：本机各项目后续任务，项目候选限制仍有效。不会启动工人或更换聊天窗口。")
    if "生图" in new:
        print("生图岗位仅指定负责人，仍须核对工具能力、授权和图片成品。")
    if not new:
        return
    if len(new.get("执行", available)) == 1 and "验收" not in new:
        print("提醒：只有一名执行，建议另指定独立验收人。")
    for role in ("验收", "审查"):
        group = new.get(role, new.get("执行", available))
        if len(group) == 1 and group[0] in new.get("作者", new.get("执行", available)):
            print(f"提醒：{group[0]} 写的任务不能由它自己{role}。")


def edit(old, available):
    print("候选：" + roster(available))
    print("当前：" + describe(old, available))
    print("输入括号内的名称。回车保留，逗号多选，- 撤岗，首项可填“重置”，“取消”退出。")
    args = []
    for role in ("主力", "执行", "生图", "审查", "验收", "设计", "调研", "作者"):
        value = input(role + " > ").strip()
        if value == "重置" and role == "主力":
            return ["重置"]
        if value == "取消":
            return []
        if value:
            args.append(role + "=" + value)
    extra = input("其他岗位（如 配音=agy，空格分隔）> ").strip()
    return [] if extra == "取消" else args + extra.split()


def manage(path, available, args):
    old = load(path)
    if not args or args == ("show",):
        print("灵活调岗 · 本机个人偏好")
        print("候选：" + roster(available))
        print("当前：" + describe(old, available))
        print("可选主力、执行、作者、设计、调研、审查、验收、生图，或自定义岗位。")
        print("输入 fac roles edit 开始调整。仅检查入口，不使用账号。")
        return
    action, *items = args
    if action == "edit" and not items:
        items = edit(old, available)
        if not items:
            print("已取消，原分工不变")
            return
        new, token = preview(old, items, available)
        show_change(old, new, available)
        if input("输入“确认”保存，其他输入取消 > ").strip() != "确认":
            print("已取消，原分工不变")
            return
    elif action == "preview":
        new, token = preview(old, items, available)
        show_change(old, new, available)
        print("尚未保存。确认后执行：fac roles confirm", token, *items)
        return
    elif action == "confirm" and items:
        token, *items = items
    else:
        raise ValueError("用法：fac roles [show|edit|preview 岗位=名单|confirm 确认码 岗位=名单]")
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (path.parent / ".roles.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        new, expected = preview(load(path), items, available)
        if token != expected:
            raise ValueError("预览已变化，请重新预览并确认")
        save(path, new)
    print("已保存：" + describe(new, available))


def select(data, available, tally, role, skip, requested):
    if role not in STANDARD and role not in data:
        raise ValueError("没有这个角色，请先灵活调岗")
    if role in data:
        group = data[role]
    elif role in ("主力", "生图"):
        raise ValueError(f"未指定{role}，请先灵活调岗")
    else:
        group = data.get("执行", available)
    choices = [g for g in group if g in available and g != skip]
    if not choices:
        raise ValueError(f"{role}没有可选的工人，请检查安装、作者回避或灵活调岗")
    if requested != "auto":
        if requested not in choices:
            raise ValueError(f"{role}不能派给这家工人，请检查作者回避或灵活调岗")
        print(requested)
        return
    counts = collections.Counter()
    if tally.is_file():
        with tally.open(encoding="utf8") as history:
            for line in history:
                try:
                    row = json.loads(line)
                    g = row["engine"]
                    if g.endswith("-cloud"):
                        g = g[:-6]
                    counts[g, row["role"]] += 1
                    counts[g] += 1
                except (ValueError, TypeError, AttributeError, KeyError):
                    continue
    g = min(choices, key=lambda x: (counts[x, role], counts[x]))
    print(f"{g}   （{role} 派过 {counts[g, role]} 次，总共 {counts[g]} 次）")


def main(home, names, tally, action, *args):
    path = Path(home) / "roles.json"
    available = sorted({g for g in names.splitlines() if NAME.fullmatch(g) and g != "auto"})
    if action == "manage":
        manage(path, available, args)
    elif action == "status":
        data = load(path)
        if data:
            print("岗位：" + describe(data, available))
    elif action == "select":
        select(load(path), available, Path(tally), *args)


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (ValueError, OSError) as error:
        sys.exit(f"灵活调岗：{error}")
    except (EOFError, KeyboardInterrupt):
        sys.exit("已取消，原分工不变")
