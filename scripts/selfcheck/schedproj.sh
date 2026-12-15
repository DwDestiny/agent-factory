CF="$HOME/.config/factory"; mkdir -p "$CF/ext"

# 10. 占用登记只有 lease_name() 一个出处：登记能按同一函数查到，释放后目录空；内存预留只在 free_after_leases() 扣 120 秒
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
free1=placing.free_after_leases({"cpu":"4","memtot":"8","memfree":"8","loadfree":"4"},[row],now+1)
free2=placing.free_after_leases({"cpu":"4","memtot":"8","memfree":"8","loadfree":"4"},[row],now+121)
assert free1==(3.0,5.0),free1
assert free2==(3.0,8.0),free2   # CPU 仍按预留算；内存起来后以实测为准，不重复扣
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
ok "lease_name 唯一出处；内存预留 120 秒不重复扣；过期按进程号加启动时间回收" $?
# 10b. 工人活跑稳以后 CPU 预留打折：登记 2 核的两件跑了 5 分钟，4 核机器还放得下第三件；刚起步的、构建活、没写登记时间的照登记全扣；机器实测更忙按实测
#      （负向核对：SETTLED_CPU_SHARE 改成 1，第一条断言红；实测不取大者，最后一条红）
PYTHONPATH="$H/scripts" python3 - <<'PY'
import placing
now=10000.0; f={"cpu":"4","memfree":"8","loadfree":"4"}
def cpu(rows,facts=f): return placing.free_after_leases(facts,rows,now)[0]
old={"cpu":2,"mem":1,"ts":now-301,"kind":"worker","job":"a"}; new=dict(old,ts=now-10)
assert cpu([old,old])==2.2, cpu([old,old])
assert cpu([new,new])==0.0
assert cpu([dict(old,kind="build")])==2.0
assert cpu([{"cpu":2,"mem":1}])==2.0
assert cpu([old,old],dict(f,loadfree="0.5"))==0.5
PY
ok "工人活跑稳后 CPU 预留打折，刚起步的和构建活照登记全扣，机器实测更忙按实测" $?

# 11. 造一个调度专用项目：角色用审查，不碰目标/方案闸；zcode 是替身工人
SP="$T/schedproj"; git init -q --bare "$T/sp.git"; git clone -q "$T/sp.git" "$SP" 2>/dev/null; cd "$SP" || exit 2
echo a > a; echo _tmp/ > .gitignore; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
cp "$EN/engb" "$EN/zcode"; chmod +x "$EN/zcode"
mkdir -p .factory _tmp/factory/sq1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
