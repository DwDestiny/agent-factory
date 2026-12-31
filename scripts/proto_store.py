#!/usr/bin/env python3
"""本机配置、工人三元组与 externalRef 的落盘层（Issue #150，`fac proto` 共用这一份状态）。
Input:  FAC_HOME/XDG_CONFIG_HOME 下的 factory 配置目录；项目根目录与活名；结构化任务书字典
Output: config 键原子增删、engines/<id> 包装脚本、engines.d/<id>.env、keys/<id>/*.key（0600）、
        .factory/queue/<活>/meta.json 与 _tmp/factory/<活>/meta.json 双写的 externalRef、Markdown 任务书文本
Pos:    纯标准库叶子模块：不 import placing/places 等调度层，fac proto 的 worker.*/place.*/task.dispatch 共用它，
        零平行状态机。对外错误一律 StoreError（YCP 标准错误码）。
"""
import datetime
import json
import os
import re
import shutil
import stat
import threading
from pathlib import Path
HERE, REPO = os.path.dirname(os.path.abspath(__file__)), os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ERR = {"NOT_FOUND": -32002, "CONFLICT": -32003, "POLICY_BLOCKED": -32004, "INVALID_PARAMS": -32602}
ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,47}$")
KEY_RE = re.compile(r"^[A-Z][A-Z0-9_]{1,63}$")
FAMILY_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")
RESERVED_IDS, BAD_KEYS = ("none", "engine"), {"PATH", "HOME", "IFS", "PYTHONPATH", "BASH_ENV", "ENV"}
BAD_PREFIXES, COSTS = ("LD_", "DYLD_", "FAC_", "YCP_"), ("免费", "订阅", "按量")
STEP_SUFFIX_RE, BRANCH_PREFIXES = re.compile(r"(?:-审查|-验收|-走查|-ci)+$"), ("factory-", "factory/")
KINDS = ("测试", "接口", "界面", "实机", "人看")
_cfg_lock = threading.RLock()   # 配置、工人文件、externalRef 的所有读改写都在这把进程内锁里
class StoreError(Exception):
    """code 收 YCP 名字（"NOT_FOUND"）或数字；dataCode 缺省跟名字，API 层原样转成 JSON-RPC error。"""
    def __init__(self, code, data_code=None, message="", extra=None):
        num = ERR.get(code) if isinstance(code, str) else code
        if num not in ERR.values():
            raise ValueError("不是标准 YCP 错误码：%r" % (code,))
        name = code if isinstance(code, str) else (data_code or next(k for k, v in ERR.items() if v == num))
        self.code, self.data_code, self.message = num, data_code or name, str(message or "")
        self.extra = dict(extra or {})
        super().__init__(self.message)
    def to_dict(self):
        d = {"code": self.code, "dataCode": self.data_code, "message": self.message}
        return dict(d, data=self.extra) if self.extra else d
def _fail(name, message, extra=None):
    raise StoreError(name, name, message, extra)

# ---- 路径与原子写：写前核目标不是软链接、父目录在受控根内；临时文件加 os.replace ----
def cfg_dir():
    """这台机器的 factory 配置目录：FAC_HOME > XDG_CONFIG_HOME/factory > ~/.config/factory（现算，env 改了跟着走）。"""
    return os.environ.get("FAC_HOME") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "factory")
def _real_under(root, path):
    rr, rp = os.path.realpath(root or "."), os.path.realpath(path or ".")
    return rp == rr or rp.startswith(rr.rstrip(os.sep) + os.sep)
def _guard_target(root, path):
    if os.path.islink(path):
        _fail("POLICY_BLOCKED", "目标是软链接，不写：%s" % path)
    if not _real_under(root, os.path.dirname(path)):
        _fail("POLICY_BLOCKED", "写的位置不在受控目录里：%s" % path)
def _ensure_dir(path, root=None):
    if os.path.islink(path):
        _fail("POLICY_BLOCKED", "配置目录是软链接，不写：%s" % path)
    try:
        os.makedirs(path, mode=0o700, exist_ok=True)
    except OSError as e:
        _fail("POLICY_BLOCKED", "建不了目录 %s：%s" % (path, e))
    if root is not None and not _real_under(root, path):
        _fail("POLICY_BLOCKED", "目录不在受控根里：%s" % path)
def _atomic_write(root, path, text, mode=0o600):
    """整份内容写同目录临时文件再 os.replace；软链接目标或越界父目录当场 POLICY_BLOCKED。"""
    _guard_target(root, path)
    _ensure_dir(os.path.dirname(path), root=root)
    tmp = path + ".tmp.%d" % os.getpid()
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(tmp, mode)
    os.replace(tmp, path)
def _lines(path):
    try: return Path(path).read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError: return []
def _single(value, what, allow_empty=False):
    s = "" if value is None else str(value).strip()
    if not s and not allow_empty:
        _fail("INVALID_PARAMS", "%s 不能为空" % what)
    if "\n" in s or "\r" in s or "\x00" in s or any(ord(c) < 32 or 0x7f <= ord(c) <= 0x9f for c in s):
        _fail("INVALID_PARAMS", "%s 只能是单行文字，不能带换行或控制字符" % what)
    return s
def _upsert(path, key, value):
    """只改这个键所在的非注释行（重复的只留一条），注释和别的行原样保留；返回整份文本。"""
    out, done = [], False
    for line in _lines(path):
        k = line.split("=", 1)[0].strip() if "=" in line and not line.lstrip().startswith("#") else ""
        if k != key: out.append(line)
        elif not done: out.append("%s=%s" % (key, value)); done = True
    if not done: out.append("%s=%s" % (key, value))
    return "\n".join(out) + "\n"

# ---- config：保留注释与无关行，只原子改指定的键 ----
def config_get(key):
    """本机 config 里这个键的值；没有返回 None（写了空值返回 ""）。"""
    with _cfg_lock:
        for line in _lines(os.path.join(cfg_dir(), "config")):
            if "=" in line and not line.lstrip().startswith("#") and line.split("=", 1)[0].strip() == key:
                return line.split("=", 1)[1].strip()
    return None
def _config_set(key, value):
    with _cfg_lock:
        root, path = cfg_dir(), os.path.join(cfg_dir(), "config")
        _guard_target(root, path)
        mode = stat.S_IMODE(os.stat(path).st_mode) if os.path.exists(path) else 0o600
        _atomic_write(root, path, _upsert(path, key, value), mode)
def _engines_raw():
    """FAC_ENGINES 的生效值：环境变量优先（和生产代码一致），否则本机 config；都没有返回 None。"""
    if "FAC_ENGINES" in os.environ:
        return os.environ.get("FAC_ENGINES") or ""
    return config_get("FAC_ENGINES")
def _split_engines(raw):
    out = []
    for x in re.split(r"[,\s]+", str(raw or "")):
        if x and x != "none" and x not in out:
            out.append(x)
    return out

# ---- 工人：启动脚本头、engines.d、engines 目录 ----
def _engine_dirs():
    return [os.path.join(cfg_dir(), "engines"), os.path.join(HERE, "engines")]
def _require_id(value):
    wid = str(value or "").strip()
    if not ID_RE.match(wid) or wid in RESERVED_IDS:
        _fail("INVALID_PARAMS", "工人名只能用 a-z0-9_-、以字母或数字开头、最长 48，且不能是 none/engine：%r" % (value,))
    return wid
def engine_script(worker_id):
    for d in _engine_dirs():
        p = os.path.join(d, worker_id)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return ""
def _worker_ids():
    names = []
    for d in _engine_dirs():
        try: names += sorted(os.listdir(d))
        except OSError: pass
    return [n for i, n in enumerate(names) if n not in names[:i] and ID_RE.match(n)
            and n not in RESERVED_IDS and engine_script(n)]
def _default_enabled_worker_ids():
    """FAC_ENGINES 没配时的默认启用集：本机 engines/* 可执行即算，仓库 engines/* 还要 PATH 里找得到同名命令（同 scripts/fac 的 engines()）。"""
    out = []
    for d, need_path in ((os.path.join(cfg_dir(), "engines"), False), (os.path.join(HERE, "engines"), True)):
        try: names = sorted(os.listdir(d))
        except OSError: names = []
        for n in names:
            if n.startswith("."): continue
            p = os.path.join(d, n)
            if not os.path.isfile(p) or not os.access(p, os.X_OK): continue   # 只认普通文件：engines/ 下的可执行目录（__pycache__）不算工人
            if need_path and not shutil.which(n): continue
            if n not in out: out.append(n)
    return out
def _enabled_ids(raw):
    """raw 是 FAC_ENGINES 的原值：None（哪都没配）按生产默认集算，写了就只按那份（none 为空集）。"""
    return set(_default_enabled_worker_ids()) if raw is None else set(_split_engines(raw))
def _enabled_list():
    """当前真实生效的启用集：环境变量 FAC_ENGINES 优先，其次 config，再其次默认集（与 list_workers 同口径）。"""
    raw = _engines_raw()
    return _default_enabled_worker_ids() if raw is None else _split_engines(raw)
def _materialize_engines(names):
    val = " ".join(names) if names else "none"
    _config_set("FAC_ENGINES", val)
    if "FAC_ENGINES" in os.environ: os.environ["FAC_ENGINES"] = val
    return val
def _header(path, label):
    """启动脚本开头的 `# 同一家：X` / `# 收费：X` / `# 用的命令：X`（顶格、前 4KB），中英文冒号都认。"""
    try: text = Path(path).read_text(encoding="utf-8", errors="replace")[:4096]
    except OSError: return ""
    m = re.search(r"^#[ \t]*%s[ \t]*[:：][ \t]*([^\s]+)[ \t]*$" % label, text, re.M)
    return m.group(1) if m else ""
def _env_path(worker_id):
    return os.path.join(cfg_dir(), "engines.d", worker_id + ".env")
def _read_env(worker_id):
    out = {}
    for line in _lines(_env_path(worker_id)):
        k, sep, v = line.partition("=")
        if sep and not k.strip().startswith("#"): out.setdefault(k.strip(), v.strip())
    return out
def _env_key_names(worker_id):
    """ENGINE_KEY_REF / ENGINE_ENV 可重复，按行全收（_read_env 只留每个键第一次，坑在这两处）。"""
    out = set()
    for line in _lines(_env_path(worker_id)):
        k, sep, v = line.partition("=")
        if not sep or k.strip().startswith("#"): continue
        k, v = k.strip(), v.strip()
        if k == "ENGINE_KEY_REF" and ":" in v: out.add(v.split(":", 1)[0].strip())
        elif k == "ENGINE_ENV" and "=" in v: out.add(v.split("=", 1)[0].strip())
    return out
def _worker_entry(worker_id, enabled):
    script = engine_script(worker_id)
    if not script: return None
    env, harness = _read_env(worker_id), _header(script, "用的命令") or worker_id
    model = env.get("ENGINE_MODEL", "")
    keys = _env_key_names(worker_id)
    return {"id": worker_id, "harness": harness, "family": _header(script, "同一家"), "model": model,
            "displayName": env.get("ENGINE_DISPLAY_NAME") or " · ".join(x for x in (harness, model) if x),
            "cost": _header(script, "收费") or "订阅", "enabled": bool(enabled),
            "configuredEnvKeys": sorted(x for x in keys if KEY_RE.match(x))}

def list_workers():
    """本机 engines/ 与仓库 engines/ 的工人；enabled 按 FAC_ENGINES（none 为全关空集，没配按 PATH 里真有的默认集），密钥只给键名。"""
    enabled = _enabled_ids(_engines_raw())
    return [e for e in (_worker_entry(w, w in enabled) for w in _worker_ids()) if e]
def _slug(harness, model):
    s = re.sub(r"[^a-z0-9_-]+", "-", ("%s-%s" % (harness, model) if model else str(harness)).lower())
    s = re.sub(r"-{2,}", "-", s.strip("-_"))[:48].strip("-_") or "worker"
    if not s[0].isalnum(): s = "w" + s
    return s + "-w" if s in RESERVED_IDS else s
def _check_keys(env_keys):
    if env_keys is None: return []
    if not isinstance(env_keys, dict):
        _fail("INVALID_PARAMS", "env_keys 要是 {键名: 值} 的字典")
    items = []
    for k, v in env_keys.items():
        k, v = str(k), "" if v is None else str(v)
        if not KEY_RE.match(k):
            _fail("INVALID_PARAMS", "密钥键名要符合 ^[A-Z][A-Z0-9_]{1,63}$：%r" % k)
        if k in BAD_KEYS or k.startswith(BAD_PREFIXES):
            _fail("POLICY_BLOCKED", "不许改这个系统变量：%s" % k, {"key": k})
        if not v or "\n" in v or "\r" in v or "\x00" in v:
            _fail("INVALID_PARAMS", "密钥 %s 的值要是单行非空文字" % k)
        items.append((k, v))
    return items
WRAPPER = '''#!/usr/bin/env bash
# 同一家：%(family)s
# 收费：%(cost)s
# 用的命令：%(harness)s
# 由 scripts/proto_store.py 生成；显示名改 engines.d/%(id)s.env 的 ENGINE_DISPLAY_NAME，别改这个文件。
set -u
self="$0"; n=0
while [ -L "$self" ] && [ "$n" -lt 40 ]; do
  d="$(cd "$(dirname "$self")" && pwd -P)" || break; r="$(readlink "$self")" || break
  case "$r" in /*) self="$r";; *) self="$d/$r";; esac
  n=$((n+1))
done
cfg="$(cd "$(dirname "$self")/.." && pwd -P)" || exit 2
envf="$cfg/engines.d/%(id)s.env"; model=""; cmd=""
[ -r "$envf" ] || { echo "读不到 $envf" >&2; exit 2; }
while IFS='=' read -r k v || [ -n "$k" ]; do
  case "$k" in
    ENGINE_MODEL) model="$v";;
    ENGINE_CMD) cmd="$v";;
  esac
done < "$envf"
[ -n "$model" ] && export FAC_%(env)s_MODEL="$model"
export FACENG_NAME="%(id)s"
%(keys)s
target=%(target)s
[ -n "$cmd" ] && target="$cmd"
%(extra)s
exec "$target" "$@"
'''
def _wrapper_text(worker_id, harness, family, cost, command, keys):
    target = ('"' + re.sub(r'([\\"$`])', r"\\\1", command) + '"') if command else \
        '"${FAC_SKILL_DIR:-%s}/scripts/engines/%s"' % (REPO, harness)
    keylines = "\n".join(
        'if [ -r "$cfg/keys/%s/%s.key" ]; then v="$(cat "$cfg/keys/%s/%s.key")"; export %s="$v"; unset v; fi'
        % (worker_id, k, worker_id, k, k) for k in keys)
    extra = ('# 自定义命令没有统一的额度/探针口：--quota 退 3，--probe 在当前环境跑那一条命令\n'
             'if [ "${1:-}" = --quota ]; then exit 3; fi\n'
             'if [ "${1:-}" = --probe ]; then bash -c "${2:-:}"; exit $?; fi') if command else \
        '# --quota 与 --probe 原样交给本家启动脚本：按 scripts/engines/README.md 的约定自己退 3 或跑探针'
    return WRAPPER % {"family": family, "cost": cost, "harness": harness, "id": worker_id,
                      "env": harness.upper().replace("-", "_"), "keys": keylines, "target": target, "extra": extra}

def worker_add(harness, model="", display_name="", worker_id="", family="", cost="订阅",
               command="", env_keys=None, enable=True):
    """登记一家工人：校验 → 0600 密钥 → engines.d（只写路径引用）→ 0700 包装脚本 → 默认启用。"""
    h = _single(harness, "harness")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,47}", h):
        _fail("INVALID_PARAMS", "harness 只能用字母数字和 ._-：%r" % harness)
    m, cmd = _single(model, "model", True), _single(command, "command", True)
    if cmd and re.search(r"\s", cmd):
        _fail("INVALID_PARAMS", "command 只写命令或绝对路径，参数放进 ENGINE_EXTRA_ARGS")
    fam = _single(family, "family", True)
    if fam and not FAMILY_RE.match(fam):
        _fail("INVALID_PARAMS", "family 只能用字母数字和 ._-：%r" % family)
    c = _single(cost, "cost") if cost else "订阅"
    if c not in COSTS:
        _fail("INVALID_PARAMS", "cost 只能是 %s：%r" % ("、".join(COSTS), cost))
    display = _single(display_name, "displayName", True) or " · ".join(x for x in (h, m) if x)
    keys = _check_keys(env_keys)
    wid = _require_id(worker_id) if str(worker_id or "").strip() else _require_id(_slug(h, m))
    fam = fam or (wid if m else h)
    with _cfg_lock:
        root, script = cfg_dir(), os.path.join(cfg_dir(), "engines", wid)
        if os.path.lexists(script) or os.path.lexists(_env_path(wid)):
            _fail("CONFLICT", "已经有同名工人：%s" % wid, {"id": wid})
        names = _enabled_list()
        if enable and wid not in names: names.append(wid)
        if not enable: names = [x for x in names if x != wid]
        _materialize_engines(names)
        if keys:
            kdir = os.path.join(root, "keys", wid)
            _ensure_dir(kdir, root); os.chmod(os.path.dirname(kdir), 0o700); os.chmod(kdir, 0o700)
            for k, v in keys:
                _atomic_write(root, os.path.join(kdir, k + ".key"), v + "\n", 0o600)
        env = (["ENGINE_MODEL=" + m] if m else []) + ["ENGINE_DISPLAY_NAME=" + display]
        env += (["ENGINE_CMD=" + cmd] if cmd else [])
        env += ["ENGINE_KEY_REF=%s:%s" % (k, os.path.join(root, "keys", wid, k + ".key")) for k, _v in keys]
        _atomic_write(root, _env_path(wid), "\n".join(env) + "\n", 0o600)
        _ensure_dir(os.path.dirname(script), root)
        _atomic_write(root, script, _wrapper_text(wid, h, fam, c, cmd, [k for k, _v in keys]), 0o700)
        return _worker_entry(wid, wid in _enabled_ids(_engines_raw()))

def worker_toggle(worker_id, enabled):
    """开/关一家工人；第一次改且 config 没有 FAC_ENGINES 时先物化当前全部启用工人，关光了写哨兵 none。"""
    wid = _require_id(worker_id)
    with _cfg_lock:
        if not engine_script(wid):
            _fail("NOT_FOUND", "没有这家工人：%s" % wid, {"id": wid})
        names = _enabled_list()
        if enabled: names = names if wid in names else names + [wid]
        else: names = [x for x in names if x != wid]
        _materialize_engines(names)
        return {"id": wid, "enabled": bool(enabled), "engines": names}
def worker_rename(worker_id, display_name):
    """只改 engines.d/<id>.env 的 ENGINE_DISPLAY_NAME；engines/<id> 文件名、inode 一概不碰。"""
    wid, disp = _require_id(worker_id), _single(display_name, "displayName")
    if len(disp) > 200: _fail("INVALID_PARAMS", "displayName 最长 200 字")
    with _cfg_lock:
        if not engine_script(wid):
            _fail("NOT_FOUND", "没有这家工人：%s" % wid, {"id": wid})
        path = _env_path(wid)
        _atomic_write(cfg_dir(), path, _upsert(path, "ENGINE_DISPLAY_NAME", disp), 0o600)
        return _worker_entry(wid, wid in _enabled_ids(config_get("FAC_ENGINES")))

def place_toggle(place_id, enabled):
    """开关场所：FAC_DISABLED_PLACES 原子增删，local/本机 规范到 local。"""
    pid = _single(place_id, "placeId")
    if pid in ("local", "本机"): pid = "local"
    elif not re.fullmatch(r"[^\s/\\]{1,64}", pid):
        _fail("INVALID_PARAMS", "场所名不能带空白、斜杠：%r" % place_id)
    with _cfg_lock:
        raw = config_get("FAC_DISABLED_PLACES") or ""
        names = sorted({"local" if x in ("local", "本机") else x for x in re.split(r"[,\s]+", raw) if x})
        names = [x for x in names if x != pid] if enabled else sorted(set(names) | {pid})
        _config_set("FAC_DISABLED_PLACES", ",".join(names))
        return {"placeId": pid, "enabled": bool(enabled)}

# ---- externalRef：项目里两处 meta.json 双写，回查时剥检查步后缀与分支前缀 ----
def _job_name(job_id):
    j = _single(job_id, "jobId")
    if j in (".", "..") or j.startswith(".") or len(j) > 128 or re.search(r"[/\\]", j):
        _fail("INVALID_PARAMS", "活名不能是 . 开头、不能带路径分隔符：%r" % job_id)
    return j
def _strip_job(job):
    j = STEP_SUFFIX_RE.sub("", job)
    for p in BRANCH_PREFIXES:
        if j.startswith(p) and len(j) > len(p): return j[len(p):]
    return j
def _read_meta(path):
    try: body = Path(path).read_text(encoding="utf-8")
    except OSError: return None
    if not body.strip(): return {}
    try: row = json.loads(body)
    except ValueError: return None
    return row if isinstance(row, dict) else None

def write_external_ref(root, job_id, external_ref):
    """externalRef 双写：<root>/.factory/queue/<活>/meta.json 与 <root>/_tmp/factory/<活>/meta.json。"""
    job, ref = _job_name(job_id), _single(external_ref, "externalRef")
    if len(ref) > 4096: _fail("INVALID_PARAMS", "externalRef 最长 4096 字")
    rr = os.path.realpath(os.path.abspath(root or "."))
    with _cfg_lock:
        for base in (".factory/queue", "_tmp/factory"):
            d = os.path.join(rr, base, job)
            if os.path.islink(d) or not _real_under(rr, d):
                _fail("POLICY_BLOCKED", "meta 目录越界或是软链接：%s" % d)
            _ensure_dir(d, rr)
            path = os.path.join(d, "meta.json")
            _guard_target(rr, path)
            row = _read_meta(path) or {}
            row.update({"jobId": job, "externalRef": ref,
                        "updatedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")})
            _atomic_write(rr, path, json.dumps(row, ensure_ascii=False, indent=2) + "\n", 0o600)
    return ref
def read_external_ref(root, job_id):
    """剥掉 -审查/-验收/-走查/-ci 与 factory-/factory 前缀后回查两处；没有或读不懂返回 None。"""
    job = _job_name(_strip_job(_single(job_id, "jobId")))
    rr = os.path.realpath(os.path.abspath(root or "."))
    for base in (".factory/queue", "_tmp/factory"):
        path = os.path.join(rr, base, job, "meta.json")
        if os.path.islink(path) or not _real_under(rr, path): continue
        row = _read_meta(path)
        ref = row.get("externalRef") if isinstance(row, dict) else None
        if isinstance(ref, str) and ref: return ref
    return None

# ---- 结构化任务书：全角冒号头部 + ## 判据 ----
def _spec_text(spec, *names, default=None):
    for n in names:
        if spec.get(n) is not None: return _single(spec[n], n, allow_empty=True)
    return default
def _spec_list(spec, *names):
    for n in names:
        v = spec.get(n)
        if isinstance(v, (list, tuple)): return [_single(x, n) for x in v]
        if isinstance(v, str) and v.strip(): return [x.strip() for x in v.splitlines() if x.strip()]
    return []
def _criterion(item, idx):
    if not isinstance(item, dict):
        text = _single(item, "criterion")
        how, sep, exp = text.partition("→")
        if not sep or not how.strip() or not exp.strip():
            _fail("INVALID_PARAMS", "criterion 字符串要写「做法 → 期望」，两边都不能空：%r" % text)
        if re.match(r"^(?:- )?A\d+ \[(?:%s)\] .+→.*\S" % "|".join(KINDS), text): return text
        return "- A%d [测试] %s → %s" % (idx, how.strip(), exp.strip())
    cid = _single(item.get("id") or "A%d" % idx, "criterion.id")
    kind = _single(item.get("method") or item.get("kind") or "测试", "criterion.method")
    if kind not in KINDS: _fail("INVALID_PARAMS", "criterion.method 只能是 %s：%r" % ("、".join(KINDS), kind))
    body = _single(item.get("do") or item.get("action") or item.get("cmd") or item.get("command") or item.get("text") or item.get("check"), "criterion.do")
    exp = _single(item.get("expect") if item.get("expect") is not None else item.get("expected"), "criterion.expect")
    return "- %s [%s] %s → %s" % (cid, kind, body, exp)

def render_structured_brief(spec):
    """把结构化字典渲染成工厂任务书：头部每行全角冒号，正文必须有 ## 判据（A1、A2…）。"""
    if not isinstance(spec, dict): _fail("INVALID_PARAMS", "任务书规格要是一个字典")
    title, criteria = _spec_text(spec, "title", "标题"), spec.get("criteria", spec.get("判据"))
    if not title: _fail("INVALID_PARAMS", "任务书缺 title")
    if not isinstance(criteria, (list, tuple)) or not criteria:
        _fail("INVALID_PARAMS", "任务书至少要有一条判据（criteria）")
    head = [("角色", _spec_text(spec, "role", "角色", default="作者")),
            ("时限", _spec_text(spec, "limit", "limitMinutes", "时限")),
            ("类型", _spec_text(spec, "kind", "type", "类型", default="主活")),
            ("地盘", " ".join(_spec_list(spec, "scope", "地盘"))),
            ("预估", _spec_text(spec, "estimate", "预估")),
            ("风险", _spec_text(spec, "risk", "风险", default="无")),
            ("急", _spec_text(spec, "urgent", "急", default="否")),
            ("批", _spec_text(spec, "batch", "批", default="自动"))]
    out = ["%s：%s" % (k, v) for k, v in head if v] + ["", "# 开发：%s" % title, ""]
    for heading, names in (("起因", ("cause", "reason", "起因")), ("要做", ("todo", "requirements", "要做")),
                           ("不做、不许碰", ("avoid", "不做")), ("情况表", ("table", "情况表"))):
        items = _spec_list(spec, *names)
        if items:
            body = ["%d. %s" % (i, x) for i, x in enumerate(items, 1)] if heading == "要做" else ["- " + x for x in items]
            out += ["## " + heading] + body + [""]
    out.append("## 判据")
    out += [_criterion(x, i) for i, x in enumerate(criteria, 1)]
    return "\n".join(out) + "\n"
