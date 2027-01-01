#!/usr/bin/env bash
# 一键启动 kays-adv（Godot 4 真机窗口，带音频）。可在任何机器上自适应查找 Godot。
# 用法：
#   ./run_game.sh                            # 启动游戏
#   GODOT_BIN=/path/to/godot ./run_game.sh   # 手动指定 Godot（可执行文件、安装目录或命令名）
#   ./run_game.sh --headless --quit          # 透传任意额外参数给 Godot
#
# Godot 查找顺序（详见 tools/find_godot.sh）：
#   1) 环境变量 GODOT_BIN  2) PATH  3) 常见安装位置（任意 Godot 4.x 版本）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${PROJECT_DIR:-$SCRIPT_DIR}"

if [ ! -f "$PROJECT_DIR/project.godot" ]; then
  echo "[ERROR] $PROJECT_DIR 下没有 project.godot，请在项目根目录运行本脚本。" >&2
  exit 1
fi

# Git Bash / MSYS 环境下把项目路径转成 Windows 格式（其他平台 cygpath 不存在，无影响）
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -m "$PROJECT_DIR")"
fi

# shellcheck source=tools/find_godot.sh
source "$SCRIPT_DIR/tools/find_godot.sh"

GODOT_EXE=""
if find_godot; then
  GODOT_EXE="$GODOT_RESOLVED"
else
  echo "[ERROR] 未找到 Godot 4.x。请安装 Godot 4 并加入 PATH，或设置 GODOT_BIN=/path/to/godot（也接受安装目录）。" >&2
  exit 127
fi

echo "[run_game] Godot: $GODOT_EXE"
echo "[run_game] 项目: $PROJECT_DIR （主场景 res://scenes/main/Main.tscn）"

# 首次运行（新机器/新克隆）：先无头导入生成 .godot 缓存，否则 class_name 资源会加载失败
if [ ! -d "$PROJECT_DIR/.godot" ]; then
  echo "[run_game] 首次运行：正在导入项目资源（只需一次）..."
  if ! "$GODOT_EXE" --headless --import --path "$PROJECT_DIR"; then
    echo "[ERROR] 项目导入失败，请查看上方 Godot 输出。" >&2
    exit 1
  fi
fi

exec "$GODOT_EXE" --path "$PROJECT_DIR" "$@"
