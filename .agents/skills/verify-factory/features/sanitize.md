# 脱敏：出门前扫描与无历史快照（sanitize）

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `python3 scripts/sanitize.py scan [--all] [--root <目录>] [--rev <提交>] [--repo <git目录>] [<文件或目录>]`：查私钥头、常见 token/API key 值、token/API key 赋值、带口令的 URL userinfo | 本文件覆盖 |
| 命中只打“路径:行号: 类别”，不打密钥原文；退出 0 通过、2 命中或 `--root`/显式路径不存在、1 参数/仓库/清单错误 | 本文件覆盖 |
| `snapshot --root <项目根> --rev <提交>`：按 `.factory/no-ship` 清单把命中的文件从该提交的树里剔掉，造一个没有父提交的单提交，新提交号打到标准输出 | 本文件覆盖 |
| `check-manifest --rev <提交>`：只读清单，列出命中的路径 | 本文件覆盖 |
| 白名单 `.factory/sanitize-allow` 与行内 `fac-sanitize-ok`；worktree 里合并当前工作树、`--rev` 提交、git 主检出与 `origin/<FAC_BASE>` 的白名单 | 本文件覆盖 |
| 仓库级扫描跳过测试/自检夹具路径；已知密钥前缀不因 fake/example 这类占位词放行 | 本文件覆盖 |
| 包壳值夹带密钥段 × T02（`c3a8aa70`）：`_secret_value` 拦截 `[[...]]`/`<...>` 壳内夹带已知密钥前缀、16 位以上十六进制或大小写/数字混合高熵段的值；`[[FAKE_API_KEY_9f8e…]]`、`[[PLACEHOLDER_Zx9Q…]]`、`[[EXAMPLE_sk_live_…]]` 拦，`<your-api-key>` 等低熵可读占位词放行 | 本文件覆盖（`scripts/selfcheck/check.sh`） |
| 仓库根枚举 × 根目录有 `.git`、没给显式路径、没加 `--all`：先核 `git rev-parse --show-toplevel` 和根目录一致，再按 `git ls-files --cached --others --exclude-standard` 列文件，遵循 `.gitignore`、`.git/info/exclude`、全局 `core.excludesFile`；已跟踪文件里完全没有顶层 `_tmp/` 时才跳过未跟踪的顶层 `_tmp/`，半跟踪的 `_tmp/` 仍必扫 | 本文件覆盖 |
| 全量扫描 × `--all` 或显式传路径：`os.walk` 不跳忽略文件和 `_tmp/`，跳过 `.git` 内部（对象库等），顶层和嵌套子仓的 `.git/config` 照扫 | 本文件覆盖 |
| 退回全目录 × git 枚举失败或 toplevel 与根目录不一致（空/损坏的 `.git`、大仓里自带空 `.git` 的子目录）：标准错误打“提示：git 枚举失败，已退回全目录扫描”，照全量扫，`_tmp/` 不漏 | 本文件覆盖 |
| 嵌套子 git 仓 × 清单里的目录条目递归全扫：跳它的 `.git` 内部、扫它的 `.git/config` | 本文件覆盖 |
| 非 UTF-8 文件名 × 工作区用 `os.fsdecode`（surrogateescape）还原磁盘名，`--rev` 的 `list_tree` 用 surrogateescape 解码，报错统一过 `_safe_display` 显示成 `\xff` 这样的转义：两边报出的路径一字不差，没有 U+FFFD | 本文件覆盖 |
| `remote.sh` 只读参考目录 `_ref` 双防 × `ref_ok()` 调 `scan --all --root <工作树>/_ref`（被忽略的 `.env`、`.git/config` 口令 URL 都拦，拦下就退 1、`REF_SRC` 留空不同步）；`ref_stage()` 的 rsync 带 `--exclude '.git' --delete-excluded`（本机的 `.git` 不出门，远程残留的旧 `.git` 一并清掉） | 本文件覆盖（取原函数离线跑，传输层换成就地执行） |
| 真 ssh/rsync 传输、远程那头的真路径 | 替身盖不住，见 `remote-lifecycle.md` |
| 真实历史上混进去的密钥、各家私有 token 格式 | 替身盖不住 |

## 怎么到这里

`scripts/relay.sh` 推中转前调用：先 `snapshot --repo <隔离目录> --rev <提交号>` 造快照，再 `scan --root <项目根> --rev <推送的提交号>`；命中退出 2 就不往外推。纯标准库，不依赖项目其它模块。

`scripts/drivers/remote.sh` 的 `push` 和 `start` 都先问 `ref_ok`：工作树的 `_ref` 要同步到远程，含密钥就打“工作树的 _ref 不能同步到远程：<原因>”退 1；过了 `start` 才 `ref_stage` 到 `~/fac/out/<活名>/ref`（已有远程工作目录时再同步一份到它的 `_ref`）。

扫描走哪条路由入口定：给 `--rev` 就读提交树（`git ls-tree` 加分批 `cat-file`）；根目录有 `.git`、没给显式路径、没加 `--all` 就走 git 清单枚举；其余（`--all`、显式路径、非 git 目录、枚举失败退回）都是 `os.walk` 全量。三条路最后过同一套规则和同一个报告函数 `report`，路径都经 `_safe_display`。

## 怎么操作

照 `../SKILL.md` 的“启动”后，在 `_tmp` 建一个一次性目录。全程离线：夹具仓库、假远程 HOME 都建在 `$VF_PROJECT/_tmp/san`，两段依次贴进同一个 shell，每段最后一行是这段的汇总（0 才算过）。

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
D="$VF_PROJECT/_tmp/san"; rm -rf "$D"; mkdir -p "$D"; S="$FACTORY_ROOT/scripts/sanitize.py"; bad=0
G() { git -c user.name=t -c user.email=t@e -c commit.gpgsign=false "$@"; }   # 夹具仓库的提交身份
# ① 仓库根按 git 清单枚举：.gitignore 忽略的 _tmp/、ignored/ 不扫；--all 和显式路径强制全量
mkdir -p "$D/ign/_tmp/wt-demo" "$D/ign/ignored"
git init -q "$D/ign"; printf '_tmp/\nignored/\n' > "$D/ign/.gitignore"; G -C "$D/ign" add .gitignore; G -C "$D/ign" commit -qm init
printf 'API_KEY=sk-live-DemoLeak0000000001\n' > "$D/ign/_tmp/wt-demo/leak.py"
printf 'API_KEY=sk-live-DemoLeak0000000002\n' > "$D/ign/ignored/leak.env"
python3 "$S" scan --root "$D/ign" > "$VF_EV/san-ign.o" 2> "$VF_EV/san-ign.e"; [ $? = 0 ] && [ ! -s "$VF_EV/san-ign.e" ] || bad=$((bad+1))
python3 "$S" scan --all --root "$D/ign" > "$VF_EV/san-all.o" 2> "$VF_EV/san-all.e"; [ $? = 2 ] || bad=$((bad+1))
grep -q '_tmp/wt-demo/leak.py:1: token/API key' "$VF_EV/san-all.e" && grep -q 'ignored/leak.env:1:' "$VF_EV/san-all.e" || bad=$((bad+1))
python3 "$S" scan --root "$D/ign" _tmp/wt-demo/leak.py > "$VF_EV/san-exp.o" 2> "$VF_EV/san-exp.e"; [ $? = 2 ] && grep -q '_tmp/wt-demo/leak.py:1:' "$VF_EV/san-exp.e" || bad=$((bad+1))
# ② 半跟踪的 _tmp/（已跟踪 _tmp/keep.txt）里新加的未跟踪文件必扫
mkdir -p "$D/half/_tmp"; git init -q "$D/half"; echo keep > "$D/half/_tmp/keep.txt"; git -C "$D/half" add _tmp/keep.txt
printf 'API_KEY=sk-live-DemoLeak0000000003\n' > "$D/half/_tmp/new_leak.py"
python3 "$S" scan --root "$D/half" > "$VF_EV/san-half.o" 2> "$VF_EV/san-half.e"; [ $? = 2 ] && grep -q '_tmp/new_leak.py:1:' "$VF_EV/san-half.e" || bad=$((bad+1))
# ③ --all 扫顶层和嵌套子仓的 .git/config 口令 URL，不扫 .git/objects；默认的根扫描不列顶层 .git/
mkdir -p "$D/cfg/sub"; echo ok > "$D/cfg/a.txt"; git init -q "$D/cfg"
git -C "$D/cfg" remote add origin 'https://user:DemoPass99!@git.example.com/org/repo.git'
git init -q "$D/cfg/sub"; git -C "$D/cfg/sub" remote add origin 'https://user:DemoPass98!@git.example.com/x.git'
printf 'API_KEY=sk-live-DemoLeak0000000004\n' > "$D/cfg/.git/objects/zz"; printf 'API_KEY=sk-live-DemoLeak0000000005\n' > "$D/cfg/sub/.git/objects/zz"
python3 "$S" scan --root "$D/cfg" > "$VF_EV/san-cfg.o" 2> "$VF_EV/san-cfg.e"; [ $? = 2 ] || bad=$((bad+1))
grep -Eq 'sub/\.git/config:[0-9]+: URL 里的口令' "$VF_EV/san-cfg.e" && ! grep -Eq '敏感内容：\.git/config:' "$VF_EV/san-cfg.e" || bad=$((bad+1))
python3 "$S" scan --all --root "$D/cfg" > "$VF_EV/san-cfgall.o" 2> "$VF_EV/san-cfgall.e"; [ $? = 2 ] || bad=$((bad+1))
grep -Eq '敏感内容：\.git/config:[0-9]+: URL 里的口令' "$VF_EV/san-cfgall.e" && grep -Eq 'sub/\.git/config:[0-9]+: URL 里的口令' "$VF_EV/san-cfgall.e" || bad=$((bad+1))
! grep -q 'objects/zz' "$VF_EV/san-cfgall.e" || bad=$((bad+1))
# ④ 显式传入不存在的路径：不算通过，退 2 并点名这个路径（--root 不存在的那句见下面“容易看错的地方”）
python3 "$S" scan --root "$D/ign" no_such_file.py > "$VF_EV/san-miss.o" 2> "$VF_EV/san-miss.e"; [ $? = 2 ] && [ ! -s "$VF_EV/san-miss.o" ] && grep -q '扫描路径不存在：no_such_file.py' "$VF_EV/san-miss.e" || bad=$((bad+1))
# ⑤ 非 UTF-8 文件名的含密文件：工作区和 --rev 报出的路径一字不差，显示成 \xff 转义；文件系统不收这种名字的机器（如 macOS APFS）跳过
U="$D/nu"; mkdir -p "$U"; git init -q "$U"
if python3 - "$U" <<'PY'
import os, sys
with open(os.path.join(sys.argv[1], os.fsdecode(b"bad\xff.py")), "w") as f:
    f.write('token = "ghp_DemoNonUtf8Token000000"\n')
PY
then
  git -C "$U" add -A; G -C "$U" commit -qm init
  python3 "$S" scan --root "$U" > "$VF_EV/san-nu-ws.o" 2> "$VF_EV/san-nu-ws.e"; [ $? = 2 ] || bad=$((bad+1))
  python3 "$S" scan --root "$U" --rev HEAD > "$VF_EV/san-nu-rev.o" 2> "$VF_EV/san-nu-rev.e"; [ $? = 2 ] || bad=$((bad+1))
  grep '^敏感内容：' "$VF_EV/san-nu-ws.e" > "$VF_EV/san-nu-ws.l"; grep '^敏感内容：' "$VF_EV/san-nu-rev.e" > "$VF_EV/san-nu-rev.l"
  cmp -s "$VF_EV/san-nu-ws.l" "$VF_EV/san-nu-rev.l" && grep -qF 'bad\xff.py:1: token/API key' "$VF_EV/san-nu-ws.l" || bad=$((bad+1))
  ! grep -qF "$(printf '\xef\xbf\xbd')" "$VF_EV/san-nu-ws.e" "$VF_EV/san-nu-rev.e" || bad=$((bad+1))
else
  echo '跳过 ⑤：这台机器的文件系统不收非 UTF-8 文件名'
fi
# ⑥ 空 .git、大仓里自带空 .git 的子目录：枚举不了或 toplevel 对不上，打提示并退回全目录，_tmp/ 照扫
B="$D/broken"; mkdir -p "$B/.git" "$B/_tmp"; printf 'API_KEY=sk-live-DemoLeak0000000006\n' > "$B/_tmp/x.env"
python3 "$S" scan --root "$B" > "$VF_EV/san-broken.o" 2> "$VF_EV/san-broken.e"; [ $? = 2 ] && grep -q '提示：git 枚举失败，已退回全目录扫描' "$VF_EV/san-broken.e" && grep -q '_tmp/x.env:1:' "$VF_EV/san-broken.e" || bad=$((bad+1))
mkdir -p "$D/ign/ignored/badrepo/.git" "$D/ign/ignored/badrepo/_tmp"; printf 'API_KEY=sk-live-DemoLeak0000000007\n' > "$D/ign/ignored/badrepo/_tmp/x.env"
python3 "$S" scan --root "$D/ign/ignored/badrepo" > "$VF_EV/san-bado.o" 2> "$VF_EV/san-bado.e"; [ $? = 2 ] && grep -q '提示：git 枚举失败，已退回全目录扫描' "$VF_EV/san-bado.e" && grep -q '_tmp/x.env:1:' "$VF_EV/san-bado.e" || bad=$((bad+1))
# 未跟踪的嵌套子 git 仓：目录条目递归全扫，连它的 .git/config 一起
N="$D/nest"; mkdir -p "$N"; git init -q "$N"; echo base > "$N/base.txt"; git -C "$N" add base.txt; G -C "$N" commit -qm init
git init -q "$N/inner"; git -C "$N/inner" remote add origin 'https://user:DemoPass97!@git.example.com/y.git'; printf 'API_KEY=sk-live-DemoLeak0000000008\n' > "$N/inner/leak.txt"
python3 "$S" scan --root "$N" > "$VF_EV/san-nest.o" 2> "$VF_EV/san-nest.e"; [ $? = 2 ] && grep -Eq 'inner/\.git/config:[0-9]+: URL 里的口令' "$VF_EV/san-nest.e" && grep -q 'inner/leak.txt:1:' "$VF_EV/san-nest.e" || bad=$((bad+1))
! grep -qE 'DemoPass9[789]|DemoLeak|DemoNonUtf8Token' "$VF_EV"/san-*.o "$VF_EV"/san-*.e || bad=$((bad+1))   # 哪一路都不回显原文
[ "$bad" = 0 ]
```

`remote.sh` 的双防离线验：`ref_ok`、`ref_check`、`ref_stage` 从 `remote.sh` 原样取出来跑，只把传输层换掉——`rsh` 就地执行（`HOME` 指向本机的假远程目录），`rsync` 用一支认 `--exclude`、`--delete`、`--delete-excluded` 的替身，把“主机:路径”落到假远程目录。整段在子 shell 里跑，函数和变量不留在当前 shell。

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
D="$VF_PROJECT/_tmp/san"; S="$FACTORY_ROOT/scripts/sanitize.py"
(
bad=0
G() { git -c user.name=t -c user.email=t@e -c commit.gpgsign=false "$@"; }
P="$D/proj"; RH="$D/rhome"; RF="fac/out/sanj/ref"; rm -rf "$P" "$RH" "$D/bin"; mkdir -p "$P/_tmp/wt-san/_ref" "$P/_tmp/factory/sanj" "$RH/rh/$RF" "$D/bin"
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$P/_tmp/factory/sanj/brief.md"
cat > "$D/bin/rsync" <<'PYR'
#!/usr/bin/env python3
import fnmatch, os, shutil, sys
ex, src, dele, dex = [], [], False, False
raw = sys.argv[1:]; i = 0
while i < len(raw):
    a = raw[i]
    if a == '--exclude': ex.append(raw[i + 1]); i += 2; continue
    dele = dele or a in ('--delete', '--delete-excluded'); dex = dex or a == '--delete-excluded'
    if not a.startswith('-'): src.append(a)
    i += 1
mp = lambda p: os.path.join(os.environ['RR_HOME'], *p.split(':', 1)) if ':' in p else p
hit = lambda r: any(fnmatch.fnmatchcase(x, e.rstrip('/')) for x in r.split('/') for e in ex)
rmv = lambda x: os.unlink(x) if os.path.islink(x) or not os.path.isdir(x) else shutil.rmtree(x)
src, dst = mp(src[0]), mp(src[-1])
def cp(a, b, rel=''):
    os.makedirs(b, exist_ok=True)
    for n in sorted(os.listdir(a)):
        if hit(rel + n): continue
        x, y = os.path.join(a, n), os.path.join(b, n)
        if os.path.isdir(x) and not os.path.islink(x): cp(x, y, rel + n + '/')
        else: shutil.copy2(x, y)
def rm(a, b, rel=''):
    if not dele: return
    for n in sorted(os.listdir(a)):
        x, y = os.path.join(a, n), os.path.join(b, n)
        if hit(rel + n):
            if dex: rmv(x)
        elif not os.path.lexists(y): rmv(x)
        elif os.path.isdir(x) and os.path.isdir(y): rm(x, y, rel + n + '/')
cp(src, dst); rm(dst, src)
PYR
chmod +x "$D/bin/rsync"
R="$FACTORY_ROOT/scripts/drivers/remote.sh"
eval "$(sed -n '/^guard_local() /p;/^q() /p' "$R")"             # 两个单行函数
eval "$(awk '/^(ref_ok|ref_check|ref_stage)\(\) /,/^}/' "$R")"   # 三个多行函数
WT="$P/_tmp/wt-san" ROOT="$P" FAC_PROJECT_ROOT="$P" HERE="$FACTORY_ROOT/scripts/drivers" H=rh T_SSH=60 T_XFER=60
export RR_HOME="$RH"
rsh() { HOME="$RH/$H" bash -c "$1" 2>&1; }
xfer() { PATH="$D/bin:$PATH" "$@"; }
twhy() { printf '退出 %s' "$1"; }
# ① 干净的 _ref：放行；远程原有的旧 .git 被清掉，本机 _ref 里的 .git 不带过去
mkdir -p "$RH/rh/$RF/.git"; echo stale > "$RH/rh/$RF/.git/config"   # 远程留着上一轮的旧 .git
git init -q "$WT/_ref"; echo cleanref > "$WT/_ref/note.txt"; git -C "$WT/_ref" add -A; G -C "$WT/_ref" commit -qm init
ref_ok && [ "$REF_SRC" = "$WT/_ref" ] && [ -z "$REF_WHY" ] || bad=$((bad+1))
ref_stage "$RF" && [ "$(cat "$RH/rh/$RF/note.txt" 2>/dev/null)" = cleanref ] && [ ! -e "$RH/rh/$RF/.git" ] || bad=$((bad+1))
# ② _ref 是忽略 .env 的 git 仓：不带 --all 扫不出来，ref_ok 靠 --all 拦下，REF_SRC 清空（后面的同步就不做）
printf '.env\n' > "$WT/_ref/.gitignore"; git -C "$WT/_ref" add -A; G -C "$WT/_ref" commit -qm ign
printf 'API_KEY=sk-live-DemoRefLeak00000001\n' > "$WT/_ref/.env"
python3 "$S" scan --root "$WT/_ref" > "$VF_EV/san-ref-plain.o" 2> "$VF_EV/san-ref-plain.e"; [ $? = 0 ] || bad=$((bad+1))
REF_SRC="$WT/_ref"; ref_ok; [ $? != 0 ] && [ -z "${REF_SRC:-}" ] && case "$REF_WHY" in '含密钥或敏感内容（'*) ;; *) false;; esac || bad=$((bad+1))
printf '%s\n' "$REF_WHY" > "$VF_EV/san-ref-why.txt"
# ③ .git/config 带口令 URL：同样拦下；原因里只有“路径:行号: 类别”
rm "$WT/_ref/.env"; git -C "$WT/_ref" remote add origin 'https://user:DemoPass99!@git.example.com/org/repo.git'
REF_SRC="$WT/_ref"; ref_ok; [ $? != 0 ] && [ -z "${REF_SRC:-}" ] && case "$REF_WHY" in *含密钥*) ;; *) false;; esac || bad=$((bad+1))
printf '%s\n' "$REF_WHY" >> "$VF_EV/san-ref-why.txt"
! grep -qE 'DemoPass99|DemoRefLeak' "$VF_EV/san-ref-why.txt" "$VF_EV/san-ref-plain.e" || bad=$((bad+1))
[ "$bad" = 0 ]
)
```

第二段的两份回执留在 `$VF_EV/san-ref-why.txt`：一次是 `.env:1: token/API key`，一次是 `.git/config:<行号>: URL 里的口令`。

## 容易看错的地方

- T02（`c3a8aa70`）的包壳夹带拦截先于通用占位词放行：`_secret_value` 对 `[[...]]`/`<...>` 包壳先看壳里有没有密钥段，命中已知前缀、16 位以上十六进制或像随机串的段就拦；`fake`/`placeholder`/`example` 这些字样不再能把夹带高熵段的包壳值放过去。`<your-api-key>`、`[[your_token_here]]`、`{{example_secret}}`、`[[YOUR_API_KEY]]` 这些样本照常放行。回归在 `scripts/selfcheck/check.sh`。
- 扫描结果走标准错误，不走标准输出；只看标准输出会以为干净。
- 仓库根扫描退出 0 只说明 git 清单里的文件干净：被忽略的 `.env`、没跟踪的 `_tmp/` 不在清单里，顶层 `.git/config` 也不列。要查它们就加 `--all`；`ref_ok` 固定用 `--all` 就是为了这个。嵌套的子仓是清单里的目录条目，默认扫描就会扫到它的 `.git/config`。
- 嵌套子仓、枚举失败退回这两种全量路只多扫一个 `.git/config`，`.git` 里别的（对象库、日志、钩子）不扫。
- 退出码要接在 `python3` 后面直接取，隔一道管道取到的是管道最后一个命令的退出码。
- 命中里同一行会报两类（值、赋值），条数比文件里实际的密钥个数多，不是重复泄露。
- `--root` 不存在和显式路径不存在都退 2，句子不同：前者“--root 指向的路径不存在”，后者“扫描路径不存在：<你传的那个>”。不带 `--root` 时第一个位置参数就是根，所以 `scan no_such_file.py` 报的是前一句。
- 报错里的 `bad\xff.py` 是转义显示，不是文件真叫这个名字；照它去 `ls` 找不到，要用 `os.fsdecode(b"bad\xff.py")` 这样的原始字节。
