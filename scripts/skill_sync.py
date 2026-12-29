#!/usr/bin/env python3
"""本机白名单全局 Skill 只读参考同步（远程派工前）。

Input:  本机 ~/.claude/skills/<技能>；白名单 FAC_REMOTE_SKILLS（本机 ~/.config/factory/config 或环境变量，逗号/空格分隔，默认空不启用）；
        任务书可选显式点名（行首“技能：/远程技能：/参考技能：”或正文出现白名单里的技能名，与白名单求交）；工作树 wt。
Output: wt/_ref/skills/<技能>/...（软链接解引用拷入，解到隐藏文件/目录的不拷；文件只读 0444），并把 _ref/ 写进
        `git -C "$wt" rev-parse --git-path info/exclude`（worktree 下 .git 是文件，按 git 给的路径写），保持工作树零脏树；
        被硬过滤或 scripts/sanitize.py 复扫命中（敏感词/机器名）时删除该技能目录并报错拦截（退出 2）；
        临时副本放 wt/_tmp、扫过才原子移入，半途中断不把 .tmp 带进 _ref；默认未设白名单时不写任何文件、不调用 git/sanitize，退出 0。
Pos:    scripts/fac 在远程 push 前按需调用；配置与安全边界见 assets/examples/remote-skills.md。
        纯标准库；脱敏复扫直接导入同仓 scripts/sanitize.py 做封闭扫描（不读项目 allow 清单、剥除行内 fac-sanitize-ok 标记）。
"""
import argparse
import contextlib
import os
import re
import socket
import stat
import subprocess
import sys
import tempfile

MAX_FILE_BYTES = 256 * 1024
FORBIDDEN_PREFIXES = ("lark-", "wecomcli-")
GENERIC_NAMES = {
    "local", "host", "shared", "batch", "ci", "devin", "zcode", "claude", "codex",
    "agy", "gemini", "pi", "ubuntu", "root", "localhost", "127.0.0.1", "none", "auto",
    "main", "master", "default",
}
BRIEF_SKILL_KEYS = ("远程技能", "参考技能", "技能", "skills", "skill")
HERE = os.path.dirname(os.path.abspath(__file__))


class Blocked(Exception):
    """安全过滤或脱敏复扫命中：删掉目标目录、报错拦截，绝不放行。"""


def cfg_dir():
    """和 scripts/fac 同一份本机配置目录：FAC_HOME > XDG_CONFIG_HOME > ~/.config。"""
    base = os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "factory")
    return os.path.expanduser(base)


def skills_root():
    return os.path.join(os.path.expanduser("~"), ".claude", "skills")


def parse_names(raw):
    out = []
    for tok in re.split(r"[\s,，、]+", raw or ""):
        tok = tok.strip().strip("`'\"")
        if tok and tok not in out:
            out.append(tok)
    return out


def read_whitelist():
    """只从环境变量或本机 ~/.config/factory/config 读 FAC_REMOTE_SKILLS；环境变量优先。"""
    env = (os.environ.get("FAC_REMOTE_SKILLS") or "").strip()
    if env:
        return parse_names(env)
    path = os.path.join(cfg_dir(), "config")
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, _, v = s.partition("=")
                if k.strip() == "FAC_REMOTE_SKILLS":
                    return parse_names(v)
    except (OSError, UnicodeDecodeError):
        pass
    return []


def name_reason(name):
    """技能名不合规的原因；空串是合规。"""
    if not name:
        return "技能名为空"
    if name.startswith("."):
        return "隐藏技能名（.*）"
    if "/" in name or "\\" in name or "\0" in name or name in (".", ".."):
        return "技能名带路径记号"
    low = name.lower()
    for pre in FORBIDDEN_PREFIXES:
        if low.startswith(pre):
            return "禁止同步 %s* 技能" % pre
    return ""


def brief_skills(text):
    """任务书显式点名的技能：只解析任务书头部行首键（“技能：/远程技能：/参考技能：/skills/skill：”，可带列表符号）；正文里出现的白名单技能名由 _select 另算。"""
    keys = []
    for raw in (text or "").splitlines():
        line = raw.strip()
        line = re.sub(r"^[-*+]\s+", "", line)
        for key in BRIEF_SKILL_KEYS:
            m = re.match(r"^%s\s*[:：]\s*(.+)$" % re.escape(key), line, re.I)
            if m:
                keys += parse_names(m.group(1))
                break
    return keys


def read_brief(path):
    if not path:
        return ""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def _inside(real, base):
    base = os.path.normpath(base)
    return real == base or real.startswith(base.rstrip(os.sep) + os.sep)


def _terms():
    """返回 (其他仓库专属名, 机器名)：project-terms 与 $HOME/work 仓名；places/hosts 登记名与连接、本机主机名。"""
    repo_terms, machine_terms = [], []
    def add(lst, v, minlen=2):
        v = (v or "").strip()
        if len(v) >= minlen and v.lower() not in GENERIC_NAMES and v not in lst:
            lst.append(v)
    cfg = cfg_dir()
    try:
        with open(os.path.join(cfg, "project-terms"), encoding="utf-8", errors="replace") as f:
            for line in f:
                s = line.strip()
                if s and not s.startswith("#"):
                    add(repo_terms, s, 2)
    except OSError:
        pass
    for fn in ("places", "hosts"):
        try:
            with open(os.path.join(cfg, fn), encoding="utf-8", errors="replace") as f:
                for line in f:
                    s = line.strip()
                    if not s or s.startswith("#"):
                        continue
                    parts = s.split()
                    if parts:
                        add(machine_terms, parts[0], 2)
                    if len(parts) >= 3 and fn == "places":
                        add(machine_terms, parts[2], 2)
        except OSError:
            pass
    home = os.path.expanduser("~")
    work = os.path.join(home, "work")
    if os.path.isdir(work):
        base_depth = work.rstrip(os.sep).count(os.sep)
        for dp, ds, _fs in os.walk(work):
            if dp.count(os.sep) - base_depth >= 3:
                ds[:] = []
                continue
            if ".factory" in ds:
                add(repo_terms, os.path.basename(dp), 3)
                ds[:] = [d for d in ds if d != ".factory"]
    try:
        add(machine_terms, socket.gethostname(), 2)
    except OSError:
        pass
    return repo_terms, machine_terms


def _term_hit(text, terms):
    low = text.lower()
    for t in terms:
        if re.search(r"(?<![A-Za-z0-9_])%s(?![A-Za-z0-9_])" % re.escape(t.lower()), low):
            return t
    return ""


def _is_text(data):
    if b"\0" in data[:8192]:
        return False
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return False
    for ch in text:
        if ord(ch) < 32 and ch not in "\n\r\t\f\b":
            return False
    return True


def _skip_reason(rel, data, repo_terms, machine_terms):
    """文件硬过滤：返回要跳过/拦截的原因；空串是放行。references 里机器名算拦截（Blocked），其他仓库专属名跳过该文件。"""
    parts = rel.split("/")
    base = parts[-1]
    if base.startswith(".env"):
        return ".env 文件"
    if any(p.startswith(".") for p in parts):
        return "隐藏文件/目录"
    if len(data) > MAX_FILE_BYTES:
        return "超过 256KB"
    if not _is_text(data):
        return "二进制非文本"
    text = data.decode("utf-8", "replace")
    if "references" in parts[:-1]:
        if _term_hit(text, machine_terms):
            raise Blocked("references 文件含机器名：%s" % rel)
        if _term_hit(text, repo_terms):
            return "references 文件含其他仓库专属名"
    return ""


def _read_skill(src, repo_terms, machine_terms):
    """遍历技能目录，返回 ([(rel, data, executable)], [跳过说明])；逃逸软链抛 Blocked，references 含机器名也抛 Blocked。"""
    files, skipped = [], []
    real_src = os.path.realpath(src)
    seen_dirs = set()

    def walk(abs_dir, rel_dir):
        real_dir = os.path.realpath(abs_dir)
        if real_dir in seen_dirs:
            raise Blocked("目录软链接成环：%s" % (rel_dir or "."))
        seen_dirs.add(real_dir)
        try:
            names = sorted(os.listdir(abs_dir))
        except OSError as e:
            raise Blocked("技能目录读不了：%s（%s）" % (rel_dir or ".", e))
        for name in names:
            rel = name if not rel_dir else rel_dir + "/" + name
            full = os.path.join(abs_dir, name)
            if os.path.islink(full):
                target = os.path.realpath(full)
                if not _inside(target, real_src):
                    raise Blocked("逃逸软链：%s -> %s" % (rel, target))
                trel = os.path.relpath(target, real_src).replace(os.sep, "/")
                if any(part.startswith(".") for part in trel.split("/")):
                    skipped.append("%s：解引用后是隐藏文件/目录" % rel)
                    continue
            try:
                st = os.stat(full)
            except OSError as e:
                skipped.append("%s：读不到（%s）" % (rel, e))
                continue
            if stat.S_ISDIR(st.st_mode):
                if name.startswith("."):
                    skipped.append("%s：隐藏目录" % rel)
                    continue
                walk(full, rel)
                continue
            if not stat.S_ISREG(st.st_mode):
                skipped.append("%s：不是普通文件" % rel)
                continue
            if name.startswith(".env"):
                skipped.append("%s：.env 文件" % rel)
                continue
            if name.startswith("."):
                skipped.append("%s：隐藏文件" % rel)
                continue
            if st.st_size > MAX_FILE_BYTES:
                skipped.append("%s：超过 256KB" % rel)
                continue
            try:
                with open(full, "rb") as f:
                    data = f.read(MAX_FILE_BYTES + 1)
            except OSError as e:
                skipped.append("%s：读不到（%s）" % (rel, e))
                continue
            try:
                why = _skip_reason(rel, data, repo_terms, machine_terms)
            except Blocked:
                raise
            if why:
                skipped.append("%s：%s" % (rel, why))
                continue
            files.append((rel, data, bool(st.st_mode & 0o111)))

    walk(src, "")
    return files, skipped


def _write_tree(base, files):
    for rel, data, executable in files:
        dest = os.path.join(base, rel.replace("/", os.sep))
        parent = os.path.dirname(dest)
        os.makedirs(parent, exist_ok=True)
        with open(dest, "wb") as f:
            f.write(data)
        os.chmod(dest, 0o555 if executable else 0o444)


def _rm_tree(base_real, target):
    """只删 base_real 里的路径，不跟随软链接；先恢复写权限再删。"""
    if not os.path.lexists(target):
        return
    p = os.path.abspath(target)
    if not _inside(os.path.realpath(os.path.dirname(p)), base_real):
        raise Blocked("拒绝删除越界路径：%s" % p)
    if os.path.islink(p):
        os.unlink(p)
        return
    if not os.path.isdir(p):
        with contextlib.suppress(OSError):
            os.chmod(p, 0o644)
        os.unlink(p)
        return
    for dp, ds, fs in os.walk(p, topdown=False, followlinks=False):
        for fn in fs:
            fp = os.path.join(dp, fn)
            if os.path.islink(fp):
                os.unlink(fp)
                continue
            with contextlib.suppress(OSError):
                os.chmod(fp, 0o644)
            os.unlink(fp)
        for dn in ds:
            dpth = os.path.join(dp, dn)
            if os.path.islink(dpth):
                os.unlink(dpth)
            else:
                with contextlib.suppress(OSError):
                    os.chmod(dpth, 0o755)
                os.rmdir(dpth)
    with contextlib.suppress(OSError):
        os.chmod(p, 0o755)
    os.rmdir(p)


def _write_exclude(wt):
    """经 git rev-parse --git-path info/exclude 写 _ref/（worktree 的 .git 是文件，不能直接拼 .git/info/exclude）。"""
    try:
        p = subprocess.run(
            ["git", "-C", wt, "rev-parse", "--git-path", "info/exclude"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise Blocked("查 git info/exclude 失败：%s" % e)
    out = p.stdout.decode("utf-8", "replace").splitlines()
    if p.returncode != 0 or not out or not out[0].strip():
        raise Blocked("不是可用的 git 工作树：%s" % wt)
    path = os.path.normpath(os.path.join(wt, out[0].strip()))
    if os.path.islink(path):
        raise Blocked("info/exclude 是软链接，拒绝写入：%s" % path)
    try:
        old = ""
        if os.path.isfile(path):
            with open(path, encoding="utf-8", errors="replace") as f:
                old = f.read()
        lines = [x.strip() for x in old.splitlines()]
        if not any(x in ("_ref/", "/_ref/", "_ref") for x in lines):
            data = old + ("" if not old or old.endswith("\n") else "\n") + "/_ref/\n"
            os.makedirs(os.path.dirname(path), exist_ok=True)
            fd, tmp = tempfile.mkstemp(prefix=".exclude-", dir=os.path.dirname(path))
            try:
                with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
                    f.write(data)
                os.replace(tmp, path)
            finally:
                if os.path.lexists(tmp):
                    os.unlink(tmp)
    except OSError as e:
        raise Blocked("info/exclude 写不了：%s" % e)


def _load_sanitize():
    """直接导入同仓 scripts/sanitize.py；导入失败按拦截处理（fail-closed）。"""
    if HERE not in sys.path:
        sys.path.insert(0, HERE)
    try:
        import sanitize
        return sanitize
    except Exception as e:
        raise Blocked("sanitize 模块导入失败：%s" % e)


def _sanitize_scan(skill_dir):
    """封闭复扫：不加载项目 .factory/sanitize-allow（allow 集合强制为空），逐行剥除 fac-sanitize-ok 标记后再扫。"""
    san = _load_sanitize()
    findings = []
    for dp, ds, fs in os.walk(skill_dir, followlinks=False):
        ds[:] = sorted(d for d in ds if not os.path.islink(os.path.join(dp, d)))
        for fn in sorted(fs):
            fp = os.path.join(dp, fn)
            if os.path.islink(fp) or not os.path.isfile(fp):
                continue
            rel = os.path.relpath(fp, skill_dir).replace(os.sep, "/")
            try:
                with open(fp, "rb") as f:
                    data = f.read()
            except OSError as e:
                raise Blocked("sanitize 复扫读不了 %s：%s" % (rel, e))
            if b"\0" in data[:8192]:
                continue
            raw = data.decode("utf-8", "replace")
            # 剥掉行内豁免标记再交给 sanitize 扫描，绝不因标记放行同一行的真实密钥
            cleaned = "\n".join(line.replace("fac-sanitize-ok", "") for line in raw.splitlines())
            san._scan_bytes(rel, cleaned.encode("utf-8"), findings)
    if findings:
        seen = set()
        msgs = []
        for path, line, kind in findings:
            key = (path, line, kind)
            if key in seen:
                continue
            seen.add(key)
            msgs.append("%s:%d: %s" % (path, line, kind))
            if len(msgs) >= 5:
                break
        raise Blocked("sanitize 复扫命中敏感内容（%s）" % "；".join(msgs))


def _check_terms_tree(base, terms):
    for dp, ds, fs in os.walk(base, followlinks=False):
        for fn in fs:
            fp = os.path.join(dp, fn)
            if os.path.islink(fp) or not os.path.isfile(fp):
                continue
            try:
                with open(fp, "rb") as f:
                    data = f.read(MAX_FILE_BYTES + 1)
            except OSError:
                continue
            if not _is_text(data):
                continue
            hit = _term_hit(data.decode("utf-8", "replace"), terms)
            if hit:
                rel = os.path.relpath(fp, base).replace(os.sep, "/")
                raise Blocked("命中机器名/项目专属词：%s" % rel)


def _git_dirty_ref(wt):
    try:
        p = subprocess.run(
            ["git", "-C", wt, "status", "--porcelain", "--", "_ref"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return True
    return p.returncode != 0 or bool(p.stdout.strip())


def _select(whitelist, brief_text, explicit):
    """返回 (要同步的技能名, 显式点名但不在白名单的列表)；硬拒的抛 Blocked。"""
    if not whitelist:
        return [], []
    for name in whitelist:
        why = name_reason(name)
        if why:
            raise Blocked("拒绝技能 %s：%s" % (name, why))
    header = brief_skills(brief_text)
    named = parse_names(explicit) + header
    mentioned = []
    for name in whitelist:
        if name and re.search(r"(?<![A-Za-z0-9._-])%s(?![A-Za-z0-9._-])" % re.escape(name), brief_text or ""):
            mentioned.append(name)
    for name in named:
        why = name_reason(name)
        if why:
            raise Blocked("拒绝技能 %s：%s" % (name, why))
    if named:
        bad = [n for n in named if n not in whitelist]
        if bad:
            raise Blocked("拒绝非白名单技能：%s" % "、".join(bad))
    picked = []
    for name in whitelist:
        if named or mentioned:
            if name in named or name in mentioned:
                picked.append(name)
        else:
            picked.append(name)
    return picked, []


def sync(root="", wt="", brief="", skills=""):
    """同步入口；返回 0 成功/未启用，2 被硬过滤或脱敏复扫拦截。"""
    whitelist = read_whitelist()
    if not whitelist:
        return 0
    if not wt or not os.path.isdir(wt):
        sys.stderr.write("skill_sync：工作树不存在：%s\n" % (wt or "（空）"))
        return 2
    brief_text = read_brief(brief)
    try:
        picked, _ = _select(whitelist, brief_text, skills)
    except Blocked as e:
        sys.stderr.write("skill_sync：%s；不派工\n" % e)
        return 2
    repo_terms, machine_terms = _terms()
    terms = repo_terms + machine_terms
    src_root = os.path.realpath(skills_root())
    wt_real = os.path.realpath(wt)
    ref_dir = os.path.join(wt_real, "_ref")
    skills_dir = os.path.join(ref_dir, "skills")
    if os.path.islink(ref_dir) or (os.path.lexists(ref_dir) and not os.path.isdir(ref_dir)):
        sys.stderr.write("skill_sync：工作树 _ref 是软链接或不是目录，拒绝写入\n")
        return 2
    if os.path.islink(skills_dir) or (os.path.lexists(skills_dir) and not os.path.isdir(skills_dir)):
        sys.stderr.write("skill_sync：_ref/skills 是软链接或不是目录，拒绝写入\n")
        return 2
    try:
        _write_exclude(wt)
    except Blocked as e:
        sys.stderr.write("skill_sync：%s\n" % e)
        return 2
    os.makedirs(skills_dir, exist_ok=True)
    tmp_base = os.path.join(wt_real, "_tmp")
    had_tmp_base = os.path.lexists(tmp_base)
    tmp_parent = ""
    def new_temp(name):
        nonlocal tmp_parent
        if not tmp_parent:
            if os.path.islink(tmp_base) or (os.path.lexists(tmp_base) and not os.path.isdir(tmp_base)):
                raise Blocked("工作树 _tmp 是软链接或不是目录，拒绝放临时副本")
            os.makedirs(tmp_base, exist_ok=True)
            tmp_parent = tempfile.mkdtemp(prefix="skill-sync-", dir=tmp_base)
        safe = re.sub(r"[^A-Za-z0-9_.-]", "_", name)
        return tempfile.mkdtemp(prefix=".tmp-%s-" % safe, dir=tmp_parent)

    def clean_temp():
        with contextlib.suppress(Exception):
            if tmp_parent:
                _rm_tree(os.path.realpath(tmp_base), tmp_parent)
            if not had_tmp_base:
                os.rmdir(tmp_base)
    temps = {}
    synced = []
    skipped_names = []
    had_skills_dir = os.path.lexists(skills_dir)
    had_ref_dir = os.path.lexists(ref_dir)
    try:
        for name in picked:
            src = os.path.join(src_root, name)
            if not os.path.lexists(src):
                sys.stderr.write("skill_sync：跳过 %s（本机没有这个技能）\n" % name)
                skipped_names.append(name)
                continue
            real = os.path.realpath(src)
            if not _inside(real, src_root):
                raise Blocked("拒绝技能 %s：源目录软链接逃逸出 skills 目录" % name)
            real_name = os.path.basename(real)
            why = name_reason(real_name)
            if why or any(p.startswith(".") for p in os.path.relpath(real, src_root).replace(os.sep, "/").split("/")):
                raise Blocked("拒绝技能 %s：源目录解引用到 %s（%s）" % (name, real_name, why or "隐藏路径"))
            if not os.path.isdir(real):
                sys.stderr.write("skill_sync：跳过 %s（不是目录）\n" % name)
                skipped_names.append(name)
                continue
            try:
                files, skipped = _read_skill(src, repo_terms, machine_terms)
            except Blocked as e:
                raise Blocked("拒绝技能 %s：%s" % (name, e))
            for s in skipped:
                sys.stderr.write("skill_sync：%s 跳过 %s\n" % (name, s))
            if not files:
                sys.stderr.write("skill_sync：跳过 %s（没有可同步的安全文件）\n" % name)
                skipped_names.append(name)
                continue
            tmp = new_temp(name)
            temps[name] = tmp
            try:
                _write_tree(tmp, files)
                _sanitize_scan(tmp)
                _check_terms_tree(tmp, terms)   # 机器名/主机配置脱敏词（places/hosts、主机名、project-terms）
            except Blocked:
                raise
            except OSError as e:
                raise Blocked("写入 %s 失败：%s" % (name, e))
        for name, tmp in temps.items():
            target = os.path.join(skills_dir, name)
            if os.path.islink(target):
                raise Blocked("目标 %s 是软链接，拒绝写入" % target)
            _rm_tree(skills_dir, target)
            try:
                os.replace(tmp, target)
            except OSError as e:
                raise Blocked("移入 %s 失败：%s" % (name, e))
            temps[name] = ""
            synced.append(name)
        for name in skipped_names:
            _rm_tree(skills_dir, os.path.join(skills_dir, name))
        keep = set(synced)
        try:
            entries = sorted(os.listdir(skills_dir))
        except OSError:
            entries = []
        for entry in entries:
            if entry in keep:
                continue
            _rm_tree(skills_dir, os.path.join(skills_dir, entry))
        if _git_dirty_ref(wt):
            raise Blocked("_ref 会让 git 工作树变脏（info/exclude 没生效），已撤回")
    except Blocked as e:
        for name in set(list(temps.keys()) + list(synced) + picked):
            with contextlib.suppress(Exception):
                _rm_tree(skills_dir, os.path.join(skills_dir, name))
        if not had_skills_dir:
            with contextlib.suppress(OSError):
                os.rmdir(skills_dir)
        if not had_ref_dir:
            with contextlib.suppress(OSError):
                os.rmdir(ref_dir)
        clean_temp()
        sys.stderr.write("skill_sync：%s；已删除并拦截，不放行\n" % e)
        return 2
    if not synced and not had_skills_dir:
        with contextlib.suppress(OSError):
            os.rmdir(skills_dir)
    if not synced and not had_ref_dir:
        with contextlib.suppress(OSError):
            os.rmdir(ref_dir)
    clean_temp()
    if synced:
        sys.stdout.write("同步只读参考技能：%s\n" % "、".join(synced))
    return 0


def main(argv=None):
    args_in = list(sys.argv[1:] if argv is None else argv)
    if args_in and args_in[0] not in ("sync", "check", "-h", "--help"):
        args_in.insert(0, "sync")
    ap = argparse.ArgumentParser(description="本机白名单全局 Skill 只读参考同步（配置见 assets/examples/remote-skills.md）")
    sub = ap.add_subparsers(dest="cmd")
    for name in ("sync", "check"):
        p = sub.add_parser(name)
        p.add_argument("--root", default="")
        p.add_argument("--wt", required=True)
        p.add_argument("--brief", default="")
        p.add_argument("--skills", default="")
    args = ap.parse_args(args_in)
    if not args.cmd:
        ap.print_help()
        return 1
    return sync(args.root, args.wt, args.brief, args.skills)


if __name__ == "__main__":
    sys.exit(main())
