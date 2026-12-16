# 派工：主控和工厂

主控定目标、拆活、标准，看结果拍板返工、合并、发版；工厂选工人、机器，排队，额度用完换家，断了接着跑，收活。

## 一批活
拆成能分开验、合的各一件；标准照 `assets/templates/brief-author.md` 逐条编号、三问答不上不派；写时限、`资源：`、`需要：`，外部资料放 `_ref/`；`fac add` 进队列，后台 `fac pump`；叫醒后照末行做完再起泵。

## 收费、额度和选人
- 启动脚本开头 `# 收费：免费|订阅|按量`（同“# 用的命令：”读法），没标按订阅；`FAC_COST_<家>` 盖过；随带 `opencode` 免费。
- 启动脚本支持 `--quota`：20 秒内一行 JSON `{"plan":"…","windows":[{"name":"5小时","used_pct":3.0,"resets_at":"ISO 时间"}],"left_usd":76.03}`；查不了退 3，不打印密钥、邮箱。泵每 10 分钟查，存 `~/.config/factory/quota/<家>.json`，过期 30 分钟不算，失败不影响派活。
- 选人：避开作者组、在歇的、并发满的 → 免费先（轮着来，不同模型优先岔开）→ 订阅按“剩余比例 ÷ 离重置还剩的时间比例”最紧窗口从大到小（快重置还剩很多的先用）→ 按量最后。窗口过 85% 只留 `优先`/`最前`，95% 停派；查不到按最近派过件数排；`FAC_PREFER` 仍最先但过 85% 让开；免费做砸一次或验收没过，下次换订阅。
- 额度用完有别家能接马上换，不在 `fac run` 原地等；没别家才等。带理由点名最近限过流不换，真用完才换；“只有那家能做”等它恢复。作者记成一组：写过这条分支的都避开；`改动作者：` 可写几家，没写从 tally 和 `out-*` 查全。
- 没免费工人时 `fac init`/`fac agents` 建议装 OpenCode（`curl -fsSL https://opencode.ai/install | bash`，不用登录，默认模型 `opencode/deepseek-v4.1-flash-free`，官方说法 OpenCode does not store any of your data）；至少两个不同模型的免费工人。`fac agents`/`fac dispatch status` 每家一行：收费、窗口用量、重置时间、哪天用完。

## 主控不做
不指定工人和思考档；只点名、对照试验、只有那家能做才写 `引擎：<名> <理由>`。不嫌慢换人；工人在跑不动它的工作树。

工人见 `scripts/engines/README.md`，机器见 `scripts/places/README.md`，驱动在 `scripts/drivers/`；远程不放代码平台凭据。
