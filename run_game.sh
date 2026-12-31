#!/usr/bin/env bash
# 一键启动 kays-adv（Godot 4 真机窗口，带音频）。
# 用法：
#   ./run_game.sh                 # 启动游戏
#   GODOT_BIN=/path/to/godot ./run_game.sh   # 手动指定 Godot
#   ./run_game.sh --headless --quit          # 透传任意额外参数给 Godot
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${PROJECT_DIR:-$SCRIPT_DIR}"

# 1) 优先使用环境变量 GODOT_BIN
GODOT_EXE="${GODOT_BIN:-}"
if [ -n "$GODOT_EXE" ] && [ ! -x "$GODOT_EXE" ] && ! command -v "$GODOT_EXE" >/dev/null 2>&1; then
  echo "[ERROR] GODOT_BIN=$GODOT_EXE 不可执行，请检查路径。" >&2
  exit 127
fi

# 2) 其次使用 PATH 中的 godot4 / godot
if [ -z "$GODOT_EXE" ]; then
  for candidate in godot4 godot; do
    if command -v "$candidate" >/dev/null 2>&1; then
      GODOT_EXE="$candidate"
      break
    fi
  done
fi

# 3) 最后回退到本机 WorkBuddy 自带的 Godot 4.7.2
if [ -z "$GODOT_EXE" ]; then
  LOCAL_APPDATA="${LOCALAPPDATA:-$HOME/AppData/Local}"
  for candidate in \
    "$LOCAL_APPDATA/WorkBuddy-Apps/Godot4.7.2/godot.cmd" \
    "$LOCAL_APPDATA/WorkBuddy-Apps/Godot4.7.2/Godot_v4.7.2-stable_win64_console.exe" \
    "$LOCAL_APPDATA/WorkBuddy-Apps/Godot4.7.2/Godot_v4.7.2-stable_win64.exe"; do
    if [ -f "$candidate" ]; then
      GODOT_EXE="$candidate"
      break
    fi
  done
fi

if [ -z "$GODOT_EXE" ]; then
  echo "[ERROR] 找不到 Godot 4.7.2。请安装后把 godot4/godot 加入 PATH，或设置 GODOT_BIN=/path/to/godot。" >&2
  exit 127
fi

if [ ! -f "$PROJECT_DIR/project.godot" ]; then
  echo "[ERROR] $PROJECT_DIR 下没有 project.godot，请在项目根目录运行本脚本。" >&2
  exit 1
fi

echo "[run_game] Godot: $GODOT_EXE"
echo "[run_game] 项目: $PROJECT_DIR （主场景 res://scenes/main/Main.tscn）"
exec "$GODOT_EXE" --path "$PROJECT_DIR" "$@"
