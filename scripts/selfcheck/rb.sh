# 只搭状态、不报结果的一节（分片表里带 + 的）：泵那一片收尾那几条在 $T/rb 里跑 fac health。
# 整份里这个目录是安装和更新那一片跑发版时建的 git 仓库；这里建个空的 git 仓库顶上，health 只是要在一个仓库里跑
mkdir -p "$T/rb"; (cd "$T/rb" && git init -q)
