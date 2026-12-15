# 只搭状态、不报结果的一节（分片表里带 + 的）：开工前几步那一片开头要的——目标写全、进了主线。
# 整份里这是闸门那一片查目标闸时顺手建的（不重跑闸门：那一节要 50 多秒）；闸门那节改了目标怎么建，这里跟着改
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
