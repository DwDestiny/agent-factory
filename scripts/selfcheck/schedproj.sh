CF="$HOME/.config/factory"; mkdir -p "$CF/ext"

# 10. 占用登记只有 lease_name() 一个出处：登记能按同一函数查到，释放后目录空；now+1 CPU 与内存全扣，now+61 内存预留释放而 CPU 仍全扣（STARTING_MEM_S=60 / STARTING_CPU_S=90），now+91 工人活 CPU 打折到 0.3
rm -rf "$CF/leases"
python3 - "$H" <<'PY'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=os.getpid(); start=placing.process_start(pid); now=time.time()
row={"kind":"worker","cpu":1,"mem":3,"pid":pid,"proc_start":start,"ts":now,"remote_pid":"","job":"lj","engine":"zcode","role":"审查","project":"lp","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock():
    path=placing.write_lease(row)
assert os.path.basename(path)==placing.lease_name("本机","lp","lj","zcode")
assert placing.find_lease("本机","lp","lj","zcode")
facts={"cpu":"4","memtot":"8","memfree":"8","loadfree":"4"}
free1=placing.free_after_leases(facts,[row],now+1)
free2=placing.free_after_leases(facts,[row],now+61)
free3=placing.free_after_leases(facts,[row],now+91)
assert free1==(3.0,5.0),free1
assert free2==(3.0,8.0),free2   # 60 秒内存预留已释放，CPU 还在 90 秒起步窗内照登记全扣
assert free3==(3.7,8.0),free3   # 90 秒以后工人活 CPU 打 0.3 折，内存不重复扣
assert placing.release_lease(path,pid)
left=[x for x in os.listdir(placing.leases_dir()) if x not in (".lock","queue")]
assert not left,left
# 过期回收：进程号对但启动时间不对，也当不在；对上了就保留
row["ts"]=time.time()
with placing.lease_lock(): path=placing.write_lease(row)
placing.reap_leases([],{})
assert os.path.exists(path)
row["proc_start"]="不对"
with placing.lease_lock():
    os.unlink(path); path=placing.write_lease(row)
placing.reap_leases([],{})
assert not os.path.exists(path)
PY
ok "lease_name 唯一出处；now+1 CPU 与内存全扣、now+61 内存预留释放 CPU 仍全扣、now+91 工人 CPU 打折 0.3；过期按进程号加启动时间回收" $?
# 10b. 工人活跑稳以后 CPU 预留打折（起步窗缺省 90 秒 CPU / 60 秒内存）：登记 2 核的两件跑了 91 秒，4 核机器还放得下第三件；
#      刚起步 61 秒内存已放开但 CPU 仍全扣；构建活、没写登记时间的照登记全扣；机器实测更忙按实测；
#      FAC_STARTING_CPU_S / FAC_STARTING_MEM_S 只认机器级设置（环境变量 > 本机 config > 缺省），项目 config 写了不算，非法/负值回退缺省
#      （负向核对：SETTLED_CPU_SHARE 改成 1，91 秒断言红；实测不取大者，最后一条红；起步窗读项目 config，999 断言红；窗值改回旧 300/120，61 秒内存和 91 秒 CPU 断言红）
PYTHONPATH="$H/scripts" python3 - <<'PY'
import os, placing
now=10000.0; f={"cpu":"4","memfree":"8","loadfree":"4"}
def free(rows,facts=f,at=now): return placing.free_after_leases(facts,rows,at)
row={"cpu":2,"mem":1,"ts":now,"kind":"worker","job":"a"}
old=dict(row,ts=now-91)
assert free([row],at=now+1)==(2.0,7.0), free([row],at=now+1)   # now+1 CPU 与内存全扣
assert free([row],at=now+61)==(2.0,8.0), free([row],at=now+61) # now+61 内存预留释放，CPU 仍全扣
assert free([row],at=now+91)==(3.4,8.0), free([row],at=now+91) # now+91 工人活 CPU 打折到 0.3
assert free([old,old])==(2.8,8.0), free([old,old])             # 两件跑稳的 2 核活，4 核机器还放得下第三件
assert free([dict(old,kind="build")])==(2.0,8.0), free([dict(old,kind="build")])   # 构建活仍全扣
assert free([{"cpu":2,"mem":1}])[0]==2.0                       # 没写登记时间的照刚起步全扣
assert free([old,old],dict(f,loadfree="0.5"))[0]==0.5          # 机器实测更忙按实测取大者
machine_cfg=os.path.join(placing.CFG,"config"); proj_cfg=os.path.join(".factory","config")
def rd(p):
    try:
        with open(p,encoding="utf-8") as fh: return fh.read()
    except OSError:
        return None
def wr(p,text):
    d=os.path.dirname(p)
    if d: os.makedirs(d,exist_ok=True)
    with open(p,"w",encoding="utf-8") as fh: fh.write(text)
def restore(p,old_text):
    if old_text is None:
        try: os.remove(p)
        except OSError: pass
    else:
        wr(p,old_text)
m_old, p_old = rd(machine_cfg), rd(proj_cfg)
os.environ.pop("FAC_STARTING_CPU_S",None); os.environ.pop("FAC_STARTING_MEM_S",None)
try:
    # 项目 .factory/config 写了机器级键不算；本机 ~/.config/factory/config 生效
    wr(proj_cfg,"FAC_STARTING_CPU_S=999\nFAC_STARTING_MEM_S=999\n")
    wr(machine_cfg,"FAC_STARTING_CPU_S=10\nFAC_STARTING_MEM_S=5\n")
    assert placing.starting_cpu_s()==10 and placing.starting_mem_s()==5, (placing.starting_cpu_s(), placing.starting_mem_s())
    assert free([row],at=now+6)==(2.0,8.0), free([row],at=now+6)   # 6 秒：CPU 还在 10 秒窗内，内存已过 5 秒窗
    assert free([row],at=now+11)==(3.4,8.0), free([row],at=now+11)
    # 环境变量 > 本机 config
    os.environ["FAC_STARTING_CPU_S"]="100"; os.environ["FAC_STARTING_MEM_S"]="200"
    assert placing.starting_cpu_s()==100 and placing.starting_mem_s()==200
    assert free([row],at=now+11)==(2.0,7.0), free([row],at=now+11)
    # 非法/负值回退缺省 90/60，不回落到机器 config 里的旧值
    for bad in ("abc","-5"):
        os.environ["FAC_STARTING_CPU_S"]=bad; os.environ["FAC_STARTING_MEM_S"]=bad
        assert placing.starting_cpu_s()==90 and placing.starting_mem_s()==60, (bad, placing.starting_cpu_s(), placing.starting_mem_s())
        assert free([row],at=now+91)==(3.4,8.0), (bad, free([row],at=now+91))
    os.environ.pop("FAC_STARTING_CPU_S",None); os.environ.pop("FAC_STARTING_MEM_S",None)
    # 机器 config 里非法/负值也回退缺省
    wr(machine_cfg,"FAC_STARTING_CPU_S=abc\nFAC_STARTING_MEM_S=-1\n")
    assert placing.starting_cpu_s()==90 and placing.starting_mem_s()==60
    assert free([row],at=now+61)==(2.0,8.0), free([row],at=now+61)
finally:
    os.environ.pop("FAC_STARTING_CPU_S",None); os.environ.pop("FAC_STARTING_MEM_S",None)
    restore(machine_cfg,m_old); restore(proj_cfg,p_old)
PY
ok "工人活起步窗缺省 90/60 秒：now+1 全扣、now+61 内存放开 CPU 仍全扣、now+91 CPU 打折 0.3，构建活全扣、实测更忙按实测，FAC_STARTING_CPU_S/FAC_STARTING_MEM_S 机器级覆写与非法负值回退缺省" $?

# 11. 造一个调度专用项目：角色用审查，不碰目标/方案闸；zcode 是替身工人
SP="$T/schedproj"; git init -q --bare "$T/sp.git"; git clone -q "$T/sp.git" "$SP" 2>/dev/null; cd "$SP" || exit 2
echo a > a; echo _tmp/ > .gitignore; mkdir -p .agents/skills/verify-x/features; printf -- '---
name: verify-x
description: 验收 x
---
## 启动
x
## 体检
x
## 操作
x
## 证据
x
## 收尾
x
## 替身盖不住的
x
' > .agents/skills/verify-x/SKILL.md; printf '# 功能地图
- [下单](order.md)
' > .agents/skills/verify-x/features/README.md; printf '## 子功能
x
## 怎么到这里
x
## 怎么操作
x
## 容易看错的地方
x
' > .agents/skills/verify-x/features/order.md; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
cp "$EN/engb" "$EN/zcode"; chmod +x "$EN/zcode"
mkdir -p .factory _tmp/factory/sq1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md
if [ "${SC_SCHEDPROJ_SKIP_START:-}" = 1 ]; then : > _tmp/factory/.legacy-start; else legacy_start_ready --engines "${FAC_ENGINES:-enga engb}"; fi
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
