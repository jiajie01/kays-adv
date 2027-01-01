#!/usr/bin/env bash
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${PROJECT_DIR:-$SCRIPT_DIR}"
LOG_DIR="${LOG_DIR:-$PROJECT_DIR/logs}"

# Godot 发现：GODOT_BIN 显式指定（文件/目录/命令名）→ PATH → 常见安装位置（任意 4.x 版本）。
# shellcheck source=tools/find_godot.sh
source "$SCRIPT_DIR/tools/find_godot.sh"

if ! find_godot; then
  echo "[ERROR] Cannot find a Godot 4.x runtime. Install Godot 4, add it to PATH, or set GODOT_BIN=/path/to/godot (a directory also works)." >&2
  exit 127
fi
GODOT_BIN="$GODOT_RESOLVED"

mkdir -p "$LOG_DIR" "$PROJECT_DIR/data/skills"

# Git Bash / MSYS 环境下把项目路径转成 Windows 格式（其他平台 cygpath 不存在，无影响）
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -m "$PROJECT_DIR")"
  LOG_DIR="$(cygpath -m "$LOG_DIR")"
fi

# 0) 项目导入前置步骤：全新克隆/新机器上生成 .godot 缓存与全局类名（GridBoard 等 class_name 注册）。
#    失败计入 bit 1（import）。
echo ">>> [project_import] running ($GODOT_BIN --headless --import --path $PROJECT_DIR)"
import_project_start=$(date +%s)
"$GODOT_BIN" --headless --import --path "$PROJECT_DIR" >"$LOG_DIR/project_import.log" 2>&1
import_project_code=$?
import_project_end=$(date +%s)
if [ "$import_project_code" -eq 0 ]; then
  echo "<<< [project_import] PASS (exit=0, $((import_project_end - import_project_start))s) -> $LOG_DIR/project_import.log"
else
  echo "<<< [project_import] FAIL (exit=$import_project_code, $((import_project_end - import_project_start))s) -> $LOG_DIR/project_import.log"
fi

IMPORT_SCRIPT="res://tools/import_skills.gd"
COMBAT_TEST="res://tools/test_combat_headless.gd"
CYCLE_TEST="res://tools/test_cycle_quest_headless.gd"
DUNGEON_TEST="res://tools/test_dungeon_headless.gd"
SCENES_TEST="res://tools/test_scenes_headless.gd"
PLAYTHROUGH_TEST="res://tools/test_ui_playthrough_headless.gd"
SAVE_TEST="res://tools/test_save_headless.gd"
P1_FEEDBACK_TEST="res://tools/test_p1_feedback_headless.gd"
P2_COMPANIONS_TEST="res://tools/test_p2_companions_headless.gd"
T20_CONTENT_TEST="res://tools/test_t20_content_headless.gd"
O04_DESIGN_TEST="res://tools/test_o04_design_headless.gd"
O01_VISUAL_TEST="res://tools/test_o01_visual_headless.gd"
P0_WIRING_TEST="res://tools/test_p0_wiring_feedback_headless.gd"
V402_ENCOUNTERS_TEST="res://tools/test_v402_encounters_headless.gd"
V403_BALANCE_TEST="res://tools/test_v403_balance_headless.gd"
V404_ART_TEST="res://tools/test_v404_art_headless.gd"
V405_AUDIO_TEST="res://tools/test_v405_audio_headless.gd"
V406_DIALOGUE_TEST="res://tools/test_v406_camp_dialogue_headless.gd"
V407_REFACTOR_TEST="res://tools/test_v407_refactor_headless.gd"
V408_ROUTE_TEST="res://tools/test_v408_route_items_headless.gd"
V409_FULL_CYCLE_TEST="res://tools/test_v409_full_cycle_headless.gd"
V410_OBSERVATIONS_TEST="res://tools/test_v410_headless.gd"
V413_INTERCITY_TEST="res://tools/test_v413_intercity_headless.gd"
V416_MARKET_TEST="res://tools/test_v416_town_market_headless.gd"
V417_TOWN_MAP_TEST="res://tools/test_v417_town_map_headless.gd"
V433_SEEDED_MAP_TEST="res://tools/test_v433_seeded_map_headless.gd"
DUNGEON_STAGE_TEST="res://tools/test_dungeon_stage_headless.gd"

IMPORT_LOG="$LOG_DIR/import_skills.log"
COMBAT_LOG="$LOG_DIR/test_combat.log"
CYCLE_LOG="$LOG_DIR/test_cycle_quest.log"
DUNGEON_LOG="$LOG_DIR/test_dungeon.log"
SCENES_LOG="$LOG_DIR/test_scenes.log"
PLAYTHROUGH_LOG="$LOG_DIR/test_ui_playthrough.log"
SAVE_LOG="$LOG_DIR/test_save.log"
P1_FEEDBACK_LOG="$LOG_DIR/test_p1_feedback.log"
P2_COMPANIONS_LOG="$LOG_DIR/test_p2_companions.log"
T20_CONTENT_LOG="$LOG_DIR/test_t20_content.log"
O04_DESIGN_LOG="$LOG_DIR/test_o04_design.log"
O01_VISUAL_LOG="$LOG_DIR/test_o01_visual.log"
P0_WIRING_LOG="$LOG_DIR/test_p0_wiring_feedback.log"
V402_ENCOUNTERS_LOG="$LOG_DIR/test_v402_encounters.log"
V403_BALANCE_LOG="$LOG_DIR/test_v403_balance.log"
V404_ART_LOG="$LOG_DIR/test_v404_art.log"
V405_AUDIO_LOG="$LOG_DIR/test_v405_audio.log"
V406_DIALOGUE_LOG="$LOG_DIR/test_v406_camp_dialogue.log"
V407_REFACTOR_LOG="$LOG_DIR/test_v407_refactor.log"
V408_ROUTE_LOG="$LOG_DIR/test_v408_route_items.log"
V409_FULL_CYCLE_LOG="$LOG_DIR/test_v409_full_cycle.log"
V410_OBSERVATIONS_LOG="$LOG_DIR/test_v410_observations.log"
V413_INTERCITY_LOG="$LOG_DIR/test_v413_intercity.log"
V416_MARKET_LOG="$LOG_DIR/test_v416_town_market.log"
V417_TOWN_MAP_LOG="$LOG_DIR/test_v417_town_map.log"
V433_SEEDED_MAP_LOG="$LOG_DIR/test_v433_seeded_map.log"
DUNGEON_STAGE_LOG="$LOG_DIR/test_dungeon_stage.log"

run_step() {
  local name="$1"
  local script_res="$2"
  local log_file="$3"
  local start_ts end_ts elapsed code

  start_ts=$(date +%s)
  echo ">>> [$name] running ($GODOT_BIN --headless --path $PROJECT_DIR --script $script_res)"

  "$GODOT_BIN" --headless --path "$PROJECT_DIR" --script "$script_res" >"$log_file" 2>&1
  code=$?

  end_ts=$(date +%s)
  elapsed=$((end_ts - start_ts))

  if [ "$code" -eq 0 ]; then
    echo "<<< [$name] PASS (exit=0, ${elapsed}s) -> $log_file"
  else
    echo "<<< [$name] FAIL (exit=${code}, ${elapsed}s) -> $log_file"
  fi
  return "$code"
}

import_code=0
combat_code=0
cycle_code=0
dungeon_code=0
scenes_code=0
playthrough_code=0
save_code=0
p1_feedback_code=0
p2_companions_code=0
t20_content_code=0
o04_design_code=0
o01_visual_code=0
p0_wiring_code=0
v402_encounters_code=0
v403_balance_code=0
v404_art_code=0
v405_audio_code=0
v406_dialogue_code=0
v407_refactor_code=0
v408_route_code=0
v409_full_cycle_code=0
v410_observations_code=0
v413_intercity_code=0
v416_market_code=0
v417_town_map_code=0
v433_seeded_map_code=0
dungeon_stage_code=0

run_step "import_skills" "$IMPORT_SCRIPT" "$IMPORT_LOG" || import_code=$?
if [ "$import_project_code" -ne 0 ]; then import_code=$import_project_code; fi
run_step "test_combat" "$COMBAT_TEST" "$COMBAT_LOG" || combat_code=$?
run_step "test_cycle_quest" "$CYCLE_TEST" "$CYCLE_LOG" || cycle_code=$?
run_step "test_dungeon" "$DUNGEON_TEST" "$DUNGEON_LOG" || dungeon_code=$?
run_step "test_scenes" "$SCENES_TEST" "$SCENES_LOG" || scenes_code=$?
run_step "test_ui_playthrough" "$PLAYTHROUGH_TEST" "$PLAYTHROUGH_LOG" || playthrough_code=$?
run_step "test_save" "$SAVE_TEST" "$SAVE_LOG" || save_code=$?
run_step "test_p1_feedback" "$P1_FEEDBACK_TEST" "$P1_FEEDBACK_LOG" || p1_feedback_code=$?
run_step "test_p2_companions" "$P2_COMPANIONS_TEST" "$P2_COMPANIONS_LOG" || p2_companions_code=$?
run_step "test_t20_content" "$T20_CONTENT_TEST" "$T20_CONTENT_LOG" || t20_content_code=$?
run_step "test_o04_design" "$O04_DESIGN_TEST" "$O04_DESIGN_LOG" || o04_design_code=$?
run_step "test_o01_visual" "$O01_VISUAL_TEST" "$O01_VISUAL_LOG" || o01_visual_code=$?
run_step "test_p0_wiring_feedback" "$P0_WIRING_TEST" "$P0_WIRING_LOG" || p0_wiring_code=$?
run_step "test_v402_encounters" "$V402_ENCOUNTERS_TEST" "$V402_ENCOUNTERS_LOG" || v402_encounters_code=$?
run_step "test_v403_balance" "$V403_BALANCE_TEST" "$V403_BALANCE_LOG" || v403_balance_code=$?
run_step "test_v404_art" "$V404_ART_TEST" "$V404_ART_LOG" || v404_art_code=$?
run_step "test_v405_audio" "$V405_AUDIO_TEST" "$V405_AUDIO_LOG" || v405_audio_code=$?
run_step "test_v406_camp_dialogue" "$V406_DIALOGUE_TEST" "$V406_DIALOGUE_LOG" || v406_dialogue_code=$?
run_step "test_v407_refactor" "$V407_REFACTOR_TEST" "$V407_REFACTOR_LOG" || v407_refactor_code=$?
run_step "test_v408_route_items" "$V408_ROUTE_TEST" "$V408_ROUTE_LOG" || v408_route_code=$?
run_step "test_v409_full_cycle" "$V409_FULL_CYCLE_TEST" "$V409_FULL_CYCLE_LOG" || v409_full_cycle_code=$?
run_step "test_v410_observations" "$V410_OBSERVATIONS_TEST" "$V410_OBSERVATIONS_LOG" || v410_observations_code=$?
run_step "test_v413_intercity" "$V413_INTERCITY_TEST" "$V413_INTERCITY_LOG" || v413_intercity_code=$?
# Gate step 24: V4-16 town market and town backdrop check (bit 8388608 = 2^23).
run_step "test_v416_town_market" "$V416_MARKET_TEST" "$V416_MARKET_LOG" || v416_market_code=$?
# Gate step 25: V4-24 TownHub map rebuild (bit 16777216 = 2^24).
run_step "test_v417_town_map" "$V417_TOWN_MAP_TEST" "$V417_TOWN_MAP_LOG" || v417_town_map_code=$?
# Gate step 26: V4-33 seeded dungeon map variants (bit 33554432 = 2^25).
run_step "test_v433_seeded_map" "$V433_SEEDED_MAP_TEST" "$V433_SEEDED_MAP_LOG" || v433_seeded_map_code=$?
# Gate step 27: V4-37 seamless dungeon scroll stage (bit 67108864 = 2^26).
run_step "test_dungeon_stage" "$DUNGEON_STAGE_TEST" "$DUNGEON_STAGE_LOG" || dungeon_stage_code=$?

summary_code=0
if [ "$import_code" -ne 0 ]; then summary_code=$((summary_code | 1)); fi
if [ "$combat_code" -ne 0 ]; then summary_code=$((summary_code | 2)); fi
if [ "$cycle_code" -ne 0 ]; then summary_code=$((summary_code | 4)); fi
if [ "$dungeon_code" -ne 0 ]; then summary_code=$((summary_code | 8)); fi
if [ "$scenes_code" -ne 0 ]; then summary_code=$((summary_code | 16)); fi
if [ "$playthrough_code" -ne 0 ]; then summary_code=$((summary_code | 32)); fi
if [ "$save_code" -ne 0 ]; then summary_code=$((summary_code | 64)); fi
if [ "$p1_feedback_code" -ne 0 ]; then summary_code=$((summary_code | 128)); fi
if [ "$p2_companions_code" -ne 0 ]; then summary_code=$((summary_code | 256)); fi
if [ "$t20_content_code" -ne 0 ]; then summary_code=$((summary_code | 512)); fi
if [ "$o04_design_code" -ne 0 ]; then summary_code=$((summary_code | 1024)); fi
if [ "$o01_visual_code" -ne 0 ]; then summary_code=$((summary_code | 2048)); fi
if [ "$p0_wiring_code" -ne 0 ]; then summary_code=$((summary_code | 4096)); fi
if [ "$v402_encounters_code" -ne 0 ]; then summary_code=$((summary_code | 8192)); fi
if [ "$v403_balance_code" -ne 0 ]; then summary_code=$((summary_code | 16384)); fi
if [ "$v404_art_code" -ne 0 ]; then summary_code=$((summary_code | 32768)); fi
if [ "$v405_audio_code" -ne 0 ]; then summary_code=$((summary_code | 65536)); fi
if [ "$v406_dialogue_code" -ne 0 ]; then summary_code=$((summary_code | 131072)); fi
if [ "$v407_refactor_code" -ne 0 ]; then summary_code=$((summary_code | 262144)); fi
if [ "$v408_route_code" -ne 0 ]; then summary_code=$((summary_code | 524288)); fi
if [ "$v409_full_cycle_code" -ne 0 ]; then summary_code=$((summary_code | 1048576)); fi
if [ "$v410_observations_code" -ne 0 ]; then summary_code=$((summary_code | 2097152)); fi
if [ "$v413_intercity_code" -ne 0 ]; then summary_code=$((summary_code | 4194304)); fi
# Bitmask bit 23 (value 8388608) corresponds to gate step 24 (test_v416_town_market); step 1 is import_skills (bit 0).
if [ "$v416_market_code" -ne 0 ]; then summary_code=$((summary_code | 8388608)); fi
# Bitmask bit 24 (value 16777216) corresponds to gate step 25 (test_v417_town_map).
if [ "$v417_town_map_code" -ne 0 ]; then summary_code=$((summary_code | 16777216)); fi
# Bitmask bit 25 (value 33554432) corresponds to gate step 26 (test_v433_seeded_map).
if [ "$v433_seeded_map_code" -ne 0 ]; then summary_code=$((summary_code | 33554432)); fi
# Bitmask bit 26 (value 67108864) corresponds to gate step 27 (test_dungeon_stage).
if [ "$dungeon_stage_code" -ne 0 ]; then summary_code=$((summary_code | 67108864)); fi

echo ""
echo "=== Headless Checks Summary ==="
printf "  %-18s exit=%d  log=%s\n" "project_import" "$import_project_code" "$LOG_DIR/project_import.log"
printf "  %-18s exit=%d  log=%s\n" "import_skills" "$import_code" "$IMPORT_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_combat" "$combat_code" "$COMBAT_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_cycle_quest" "$cycle_code" "$CYCLE_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_dungeon" "$dungeon_code" "$DUNGEON_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_scenes" "$scenes_code" "$SCENES_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_ui_playthrough" "$playthrough_code" "$PLAYTHROUGH_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_save" "$save_code" "$SAVE_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_p1_feedback" "$p1_feedback_code" "$P1_FEEDBACK_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_p2_companions" "$p2_companions_code" "$P2_COMPANIONS_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_t20_content" "$t20_content_code" "$T20_CONTENT_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_o04_design" "$o04_design_code" "$O04_DESIGN_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_o01_visual" "$o01_visual_code" "$O01_VISUAL_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_p0_wiring" "$p0_wiring_code" "$P0_WIRING_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v402_encounters" "$v402_encounters_code" "$V402_ENCOUNTERS_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v403_balance" "$v403_balance_code" "$V403_BALANCE_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v404_art" "$v404_art_code" "$V404_ART_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v405_audio" "$v405_audio_code" "$V405_AUDIO_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v406_camp_dialogue" "$v406_dialogue_code" "$V406_DIALOGUE_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v407_refactor" "$v407_refactor_code" "$V407_REFACTOR_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v408_route_items" "$v408_route_code" "$V408_ROUTE_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v409_full_cycle" "$v409_full_cycle_code" "$V409_FULL_CYCLE_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v410_observations" "$v410_observations_code" "$V410_OBSERVATIONS_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v413_intercity" "$v413_intercity_code" "$V413_INTERCITY_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v416_town_market" "$v416_market_code" "$V416_MARKET_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v417_town_map" "$v417_town_map_code" "$V417_TOWN_MAP_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_v433_seeded_map" "$v433_seeded_map_code" "$V433_SEEDED_MAP_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_dungeon_stage" "$dungeon_stage_code" "$DUNGEON_STAGE_LOG"
echo "  combined_exit_code=$summary_code (bitmask: 1=import, 2=combat, 4=cycle_quest, 8=dungeon, 16=scenes, 32=ui_playthrough, 64=save, 128=p1_feedback, 256=p2_companions, 512=t20_content, 1024=o04_design, 2048=o01_visual, 4096=p0_wiring, 8192=v402_encounters, 16384=v403_balance, 32768=v404_art, 65536=v405_audio, 131072=v406_camp_dialogue, 262144=v407_refactor, 524288=v408_route_items, 1048576=v409_full_cycle, 2097152=v410_observations, 4194304=v413_intercity, 8388608=v416_town_market, 16777216=v417_town_map, 33554432=v433_seeded_map, 67108864=dungeon_stage)"

exit "$summary_code"
