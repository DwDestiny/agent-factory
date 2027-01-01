#!/usr/bin/env python3
# 界面硬闸：设计冻结核验（freeze）、令牌野色值静态扫描（tokens）、视觉证据完整性核验（verify）；FAC_UI=no 或 FAC_UI_DESIGN=off 自动放行。
# 辅助模块：scripts/ui/gate_lib/common.py、scripts/ui/gate_lib/freeze.py、scripts/ui/gate_lib/tokens.py、scripts/ui/gate_lib/verify.py
import sys
from pathlib import Path

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

from gate_lib import common, freeze, tokens, verify

TOP_HELP = """用法：fac ui gate <子命令> [参数…] [--json] [--root <目录>]

子命令：
  freeze <模块或工作树> [--module <名>] [--root <目录>] [--json]
      核验设计冻结包：tokens.json/tokens.css、states.md 6 态、参考样板、.factory/ui.tsv 定稿记录，以及 goal-trace.json 与设计期 ux-review.json 强核验。
  tokens <工作树或目录> [--base <提交>] [--mode strict|warn|host-extend] [--host-tokens <路径>]… [--brand-allow <路径>]… [--root <目录>] [--json]
      静态扫描新增/修改前端样式行里的硬编码野色值与写死超宽像素；传 --host-tokens、--mode host-extend 或配置 mode=host-extend 时启用宿主扩展校验（禁覆写宿主令牌、禁手画品牌 SVG；配置 module_dirs 非空时只扫这些模块目录）。
  verify <证据目录> [--require-pair] [--root <目录>] [--json]
      核验视觉证据：manifest.json/measure.json、桌面/移动双宽截图、0 卡点与可选盲比回执；顶层无 manifest 时逐个子场景目录核验。

FAC_UI=no（纯命令行项目）或 FAC_UI_DESIGN=off 时三子命令自动放行，退出 0。
退出码：0 通过/放行；2 缺项、违规或用法错误。"""
SUB_HELP = {
    "freeze": "用法：fac ui gate freeze <模块或工作树> [--module <名>] [--root <目录>] [--json]\n核验 .factory/design/<模块>/（tokens、states.md 6 态、参考样板、goal-trace.json、设计期 ux-review.json）与 .factory/ui.tsv 定稿记录。",
    "tokens": "用法：fac ui gate tokens <工作树或目录> [--base <提交>] [--mode strict|warn|host-extend] [--host-tokens <路径>]… [--brand-allow <路径>]… [--root <目录>] [--json]\n扫描新增/修改前端样式里的硬编码野色值（#hex/rgb()/hsl()）与写死超宽像素；宿主扩展模式（--host-tokens、--mode host-extend 或 .factory/ui-host.json / .factory/design/<模块>/host.json / .factory/ui.tsv 的 mode=host-extend）额外拦 host-token-override 与 hand-drawn-brand，配置 module_dirs 非空时只扫这些业务模块目录。",
    "verify": "用法：fac ui gate verify <证据目录> [--require-pair] [--root <目录>] [--json]\n核验 manifest.json/measure.json、桌面(>=1280)与移动(<=430)双宽截图、0 卡点，传 --require-pair 时核盲比回执 pair.json；顶层没有 manifest.json 时扫描子目录，逐个子场景核验。",
}


def main(argv):
    as_json_hint = any(a == "--json" for a in argv)
    if not argv:
        print(TOP_HELP)
        return 2
    if argv[0] in ("-h", "--help"):
        print(TOP_HELP)
        return 0
    sub, rest, lead, err, help_flag = common.split_command(argv, ("freeze", "tokens", "verify"))
    if help_flag:
        print(TOP_HELP)
        return 0
    if err:
        return common.usage_error(err, as_json_hint)
    if sub is None:
        print(TOP_HELP)
        return 2
    if any(a in ("-h", "--help") for a in rest):
        print(SUB_HELP[sub])
        return 0
    if sub == "freeze":
        opts, pos, perr = common.parse_args(rest, {"--json"}, {"--root", "--module"})
    elif sub == "tokens":
        opts, pos, perr = common.parse_args(rest, {"--json"}, {"--root", "--base", "--mode", "--host-tokens", "--brand-allow"},
                                           multi={"--host-tokens", "--brand-allow"})
    else:
        opts, pos, perr = common.parse_args(rest, {"--json", "--require-pair"}, {"--root"})
    if perr == "help":
        print(SUB_HELP[sub])
        return 0
    if perr:
        return common.usage_error(perr, as_json_hint or bool(lead.get("--json")))
    for k, v in lead.items():
        opts.setdefault(k, v)
    if sub == "freeze":
        return freeze.cmd_freeze(opts, pos)
    if sub == "tokens":
        return tokens.cmd_tokens(opts, pos)
    return verify.cmd_verify(opts, pos)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
