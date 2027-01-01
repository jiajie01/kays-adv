#!/usr/bin/env bash
# find_godot.sh — 机器无关的 Godot 4.x 发现逻辑（共享库，供 run_game.sh / run_headless_checks.sh source）。
# 用法：source 本文件后调用 find_godot；成功时返回 0 并把结果写入全局变量 GODOT_RESOLVED。
# 查找顺序：
#   1) 环境变量 GODOT_BIN（可执行文件、安装目录或 PATH 中的命令名）
#   2) PATH 中的 godot4 / godot / Godot
#   3) 常见安装位置（WorkBuddy-Apps、Program Files、scoop、chocolatey、/Applications、/opt 等，任意 4.x 版本）

_godot_accept() {
  # $1: 候选可执行文件。校验可运行且主版本为 4。
  [ -n "${1:-}" ] || return 1
  local v
  v="$("$1" --version 2>/dev/null | head -n1)" || return 1
  case "$v" in
    4.*) GODOT_RESOLVED="$1"; return 0 ;;
    *)   return 1 ;;
  esac
}

_godot_try_dir() {
  # $1: 疑似 Godot 安装目录。探测目录内常见可执行文件名。
  local d="$1" exe
  for exe in "$d"/{godot,godot4,Godot,godot.exe,godot4.exe,Godot.exe} \
             "$d"/godot*.cmd "$d"/godot*.exe "$d"/Godot*.exe; do
    if [ -f "$exe" ] && _godot_accept "$exe"; then return 0; fi
  done
  # macOS .app 包
  case "$d" in
    *.app) if _godot_accept "$d/Contents/MacOS/Godot"; then return 0; fi ;;
  esac
  # 目录本身不是安装目录时，向下找一层 godot* 子目录（如 GODOT_BIN 指向 WorkBuddy-Apps 父目录）
  local sub
  for sub in "$d"/*[Gg]odot*/; do
    if [ -d "$sub" ] && _godot_try_dir "${sub%/}"; then return 0; fi
  done
  return 1
}

find_godot() {
  GODOT_RESOLVED=""
  local candidate d

  # 1) GODOT_BIN 显式指定
  if [ -n "${GODOT_BIN:-}" ]; then
    if [ -d "$GODOT_BIN" ]; then
      if _godot_try_dir "$GODOT_BIN"; then return 0; fi
    elif [ -f "$GODOT_BIN" ]; then
      if _godot_accept "$GODOT_BIN"; then return 0; fi
    elif command -v "$GODOT_BIN" >/dev/null 2>&1; then
      if _godot_accept "$(command -v "$GODOT_BIN")"; then return 0; fi
    fi
    echo "[find_godot] GODOT_BIN=$GODOT_BIN 不是可用的 Godot 4.x 可执行文件/目录/命令。" >&2
    return 1
  fi

  # 2) PATH
  for candidate in godot4 godot Godot godot4.exe godot.exe Godot.exe; do
    if command -v "$candidate" >/dev/null 2>&1; then
      if _godot_accept "$(command -v "$candidate")"; then return 0; fi
    fi
  done

  # 3) 常见安装位置（Windows / macOS / Linux）
  local roots=()
  [ -n "${LOCALAPPDATA:-}" ] && roots+=("$LOCALAPPDATA/WorkBuddy-Apps" "$LOCALAPPDATA/Programs")
  roots+=("$HOME/AppData/Local/WorkBuddy-Apps" "$HOME/AppData/Local/Programs")
  [ -n "${PROGRAMFILES:-}" ] && roots+=("$PROGRAMFILES")
  roots+=("/c/Program Files" "/c/Program Files (x86)" "/c/ProgramData/chocolatey/lib" \
          "$HOME/scoop/apps" "/Applications" "$HOME/Applications" "/opt")
  local root
  for root in "${roots[@]}"; do
    [ -d "$root" ] || continue
    while IFS= read -r hit; do
      [ -n "$hit" ] || continue
      if [ -f "$hit" ]; then
        if _godot_accept "$hit"; then return 0; fi
      elif [ -d "$hit" ]; then
        if _godot_try_dir "$hit"; then return 0; fi
      fi
    done < <(find "$root" -maxdepth 4 -iname "*godot*" 2>/dev/null | head -n 64)
  done
  return 1
}
