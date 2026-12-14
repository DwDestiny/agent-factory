# 工人的 PATH 怎么补，只在这一份（scripts/engines/README.md「PATH 和工具目录」）。启动脚本 source 它，机器探测的远端脚本把它整个内嵌，远程的 runner 也 source 它。
# 开放给工人的工具目录 FAC_TOOLS_DIR：环境变量给了用它的；没给看这台机器的 ~/.config/factory/config；再没有用缺省 ~/fac/tools（下面最后一行，别处要认缺省值就读这一行）。
# 远程打工机不转发主控机的值，用的是远程自己的。除了这里列的目录，不放开别的。
fac_tools_dir() {
  FAC_TOOLS_DIR="${FAC_TOOLS_DIR:-}"
  if [ -z "$FAC_TOOLS_DIR" ] && [ -f "$HOME/.config/factory/config" ]; then
    FAC_TOOLS_DIR="$(sed -n 's/^FAC_TOOLS_DIR=//p' "$HOME/.config/factory/config" | sed -n 1p | sed 's/[[:space:]]*#.*//; s/[[:space:]]*$//')"
  fi
  [ -n "$FAC_TOOLS_DIR" ] || FAC_TOOLS_DIR="$HOME/fac/tools"
  case "$FAC_TOOLS_DIR" in "~") FAC_TOOLS_DIR="$HOME";; "~/"*) FAC_TOOLS_DIR="$HOME/${FAC_TOOLS_DIR#\~/}";; esac
}
# fac_path [cli]：工具目录下每个 */bin 加进 PATH。带 cli 时连 ~/.local/bin 也加（工人 CLI 多半装在那儿）——
# 只有机器探测和远程的 runner 要替 fac 找工人 CLI 才带；启动脚本不带：工人看得到什么由启动脚本自己定，不多给
fac_path() {
  fac_tools_dir
  [ "${1:-}" = cli ] && PATH="$HOME/.local/bin:$PATH"
  for d in "$FAC_TOOLS_DIR"/*/bin; do [ -d "$d" ] && PATH="$d:$PATH"; done
  export PATH
}
