#!/usr/bin/env bash
# NOTE (V0.3 / V3-01): This is the historical M0 bootstrap snapshot (2026-12-30).
# Its embedded files have drifted from the current repository baseline and lack
# project.godot, scenes/, SaveManager.gd, scripts/ui/ and later test suites.
# Do NOT run it inside the live repository root: it only extracts into an empty
# directory by default (use FORCE_UNPACK=1 or --force as an explicit override).
# For the current project baseline, clone the git repository or use `git archive`.
set -euo pipefail

FORCE_UNPACK="${FORCE_UNPACK:-0}"
if [ "${2:-}" = "--force" ]; then
  FORCE_UNPACK=1
fi

OUT_ROOT="${1:-.}"
if [ -d "$OUT_ROOT" ] && [ -n "$(ls -A "$OUT_ROOT" 2>/dev/null)" ] && [ "$FORCE_UNPACK" != "1" ]; then
  echo "[ERROR] Target directory '$OUT_ROOT' is not empty." >&2
  echo "unpack_mvp_archive.sh is a historical M0 skeleton snapshot; running it on a non-empty repository would overwrite newer files and downgrade run_headless_checks.sh to a 3-step gate." >&2
  echo "Extract into a fresh empty directory (e.g. ./unpack_mvp_archive.sh /tmp/m0-skeleton), or pass --force / FORCE_UNPACK=1 if you really intend to overwrite." >&2
  exit 2
fi
mkdir -p "$OUT_ROOT"

write_file() {
  local rel="$1"
  local target="$OUT_ROOT/$rel"
  mkdir -p "$(dirname "$target")"
  cat > "$target"
}

write_file "AGENTS.md" <<'EOF'
# AGENTS.md — Godot 4 MVP Collaboration Spec

## 1. Project Identity & Scope
- Engine: **Godot 4.x** (GDScript 2.0, typed annotations required).
- Genre Loop: Darkest Dungeon-style node exploration + Trails-style AT grid combat + Pastelia Stories-style quests, time limits, and cycle resets.
- MVP Priority: Core combat loop -> single-region exploration & retreat -> quest/time/cycle state machine. Do NOT introduce multiplayer, 3D pipelines, or sprawling world-map editors in MVP.

## 2. Architecture & Dependency Rules
- **Layer Isolation**:
  - `autoload/`: `EventBus`, `GameState`, `CycleManager`, `QuestManager`. Signals and state mutations only; NO scene tree queries or animation calls.
  - `scripts/combat/` & `scripts/dungeon/`: Pure `RefCounted` logic (`ATQueue`, `GridBoard`, `CombatResolver`, `LightSystem`, `CampResolver`). Must remain runnable without rendering nodes.
  - `scenes/`: Presentation and input orchestration only. Subscribe to `EventBus` and pure-logic return dicts; never mutate `.tres` templates at runtime.
- **Static vs. Runtime Split**:
  - `data/` holds immutable templates (`QuestData`, skill/character specs).
  - `CycleStateData` separates `Meta Progression` (preserved across cycles) from `Cycle Local` (reset on cycle start).
- **Signal Flow**:
  - `BattleScene` emits outcome payloads via `EventBus.battle_ended(result)`.
  - Time progression goes through `GameState.advance_days(n)` -> `EventBus.days_advanced(n)` -> `QuestManager` countdown/evolution.

## 3. Coding & Naming Conventions
- Scripts: `PascalCase.gd` with `class_name` for reusable resources/logic; `snake_case` for functions, variables, and `StringName` IDs (`&"flame_lance"`).
- Grid Coordinates: `Vector2i(x, y)` with bounds checked via `GridBoard.is_in_bounds()`.
- Combat Events: `CombatResolver.resolve_action()` returns `{"ok": bool, "events": Array[Dictionary]}`. On `&"downed"`, callers must sync `GridBoard.remove_unit()` and `ATQueue.set_alive(id, false)`.
- S-Craft Guard: Check `cp >= 100` and per-round interrupt cap before calling `ATQueue.request_s_craft_interrupt()`.

## 4. AI Agent Guardrails
- Keep diffs scoped to the requested module; preserve existing signal names and dictionary keys unless explicitly updated here.
- When adding a new skill or quest field, update both the JSON schema example and the corresponding `Resource` script in the same change.
- Prefer deterministic RNG injection (`rng: RandomNumberGenerator`) in combat/resolution helpers for repeatable tests.
- Never hardcode magic terrain or AT thresholds when `GridBoard` / `ATQueue` constants already define them.

## 5. Verification Checklist
- Run headless/unit checks on `ATQueue`, `GridBoard`, and `CombatResolver` (knockback >= 2 cancels cast, wall/unit collision damage, CP cap 100, stress break at 100).
- Confirm cycle reset clears `world_flags` and `quest_states` while retaining `building_levels`, `hero_bond_levels`, and `permanent_flags`.

## 6. WorkBuddy Execution Rules
- **Headless Loop**: After editing `scripts/combat/` or `scripts/dungeon/`, run `./run_headless_checks.sh` and save output under `logs/` before reporting completion.
- **Asset Import**: Treat `data/skills/mvp_skills.json` as the authoring source for MVP skills; regenerate `data/skills/*.tres` via `tools/import_skills.gd` rather than hand-editing resource text.
- **Scene Safety**: Do not rewrite `.tscn` files wholesale; keep UI/scene changes minimal and verify `EventBus` signal connections.
- **Scope**: Work strictly inside the current Godot project directory; avoid touching unrelated repos or global configs.
EOF

write_file "data/skills/mvp_skills.json" <<'EOF'
{
  "skills": [
    {
      "id": "gale_hook_break",
      "name": "破阵钩锁",
      "kind": "skill",
      "role_tag": "displacement_interrupt",
      "cp_cost": 30,
      "cp_gain_on_hit": 10,
      "damage_ratio": 0.9,
      "stress_delta": 4,
      "overload_stress": 0,
      "shape": "line",
      "radius": 2,
      "push_distance": -2,
      "delay_at": 20.0,
      "stun": false,
      "friendly_fire": false,
      "cast_time_at": 0.0,
      "interrupt_on_knockback_tiles": 2,
      "allow_interrupt_queue": false,
      "notes": "负值表示拉拽（Pull）；拉动 >=2 格可打断敌方读条并触发撞墙/陷阱联动。"
    },
    {
      "id": "astral_nova_cast",
      "name": "星辉导力阵",
      "kind": "arts",
      "role_tag": "aoe_channeled_arts",
      "cp_cost": 20,
      "cp_gain_on_hit": 5,
      "damage_ratio": 1.65,
      "stress_delta": 0,
      "overload_stress": 0,
      "shape": "diamond",
      "radius": 1,
      "push_distance": 1,
      "delay_at": 15.0,
      "stun": false,
      "friendly_fire": true,
      "cast_time_at": 25.0,
      "interrupt_on_knockback_tiles": 2,
      "allow_interrupt_queue": false,
      "notes": "读条技：先在 AT 条显示菱形红圈与落地格；受击或被拉推 >=2 格会打断并返还部分耗能。"
    },
    {
      "id": "dawn_judgment_scraft",
      "name": "晓光断罪·S",
      "kind": "s_craft",
      "role_tag": "interrupt_s_craft",
      "cp_cost": 100,
      "cp_gain_on_hit": 0,
      "damage_ratio": 2.4,
      "stress_delta": 14,
      "overload_stress": 12,
      "shape": "cone",
      "radius": 2,
      "push_distance": 2,
      "delay_at": 35.0,
      "stun": true,
      "friendly_fire": false,
      "cast_time_at": 0.0,
      "interrupt_on_knockback_tiles": 1,
      "allow_interrupt_queue": true,
      "notes": "消耗 100 CP 插队抢拍，附带 12 点过载压力代价与每回合 1 次插队上限校验。"
    }
  ]
}
EOF

write_file "scripts/resources/QuestData.gd" <<'EOF'
class_name QuestData
extends Resource

enum QuestType { BOUNTY, SURVEY, CHARACTER, MAIN }
enum ExpireAction { FAIL, EVOLVE, PERSIST }

@export var id: StringName
@export var title: String
@export_multiline var description: String
@export var type: QuestType = QuestType.BOUNTY

@export_group("Unlock & Time")
@export var min_cycle: int = 1
@export var required_quests: Array[StringName] = []
@export var required_flags: Array[StringName] = []
@export var duration_days: int = 0
@export var expire_action: ExpireAction = ExpireAction.FAIL
@export var evolve_to_quest_id: StringName = &""

@export_group("Objectives")
@export var target_dungeon_id: StringName = &""
@export var target_type: StringName = &"clear_boss"
@export var target_id: StringName = &""
@export var target_count: int = 1

@export_group("Rewards & Consequences")
@export var reward_gold: int = 100
@export var reward_reputation: int = 20
@export var reward_flags: Array[StringName] = []
@export var fail_flags: Array[StringName] = []
EOF

write_file "scripts/resources/CycleStateData.gd" <<'EOF'
class_name CycleStateData
extends Resource

# 跨轮回继承区（Meta Progression）
@export var cycle_number: int = 1
@export var unlocked_endings: Array[StringName] = []
@export var permanent_flags: Array[StringName] = []
@export var building_levels: Dictionary = {
	"sanitarium": 1,
	"guild_board": 1,
	"forge": 1,
}
@export var hero_bond_levels: Dictionary = {}
@export var legacy_tokens: int = 0
@export var carried_item_ids: Array[StringName] = []

# 当前轮回状态区（Cycle Local）
@export var current_day: int = 1
@export var doom_day_limit: int = 30
@export var gold: int = 200
@export var reputation: int = 0
@export var world_flags: Array[StringName] = []
@export var roster_runtime: Dictionary = {}
@export var quest_states: Dictionary = {}
EOF

write_file "scripts/combat/ATQueue.gd" <<'EOF'
class_name ATQueue
extends RefCounted

signal queue_updated(order: Array[StringName])
signal interrupt_triggered(unit_id: StringName, reason: StringName)

class ATEntry:
	var unit_id: StringName
	var is_player: bool
	var speed: float = 10.0
	var at_progress: float = 0.0
	var is_casting: bool = false
	var cast_remaining: float = 0.0
	var cast_skill_id: StringName = &""
	var cast_target_cell: Vector2i = Vector2i(-1, -1)
	var s_craft_queued: bool = false
	var alive: bool = true

	func _init(p_id: StringName, p_is_player: bool, p_speed: float, p_initial_at: float = 0.0) -> void:
		unit_id = p_id
		is_player = p_is_player
		speed = maxf(1.0, p_speed)
		at_progress = clampf(p_initial_at, 0.0, 99.9)

var _entries: Dictionary = {}
var _turn_interrupt_used_this_round: bool = false
var _round_index: int = 1

func register_unit(unit_id: StringName, is_player: bool, speed: float, initial_at: float = 0.0) -> void:
	_entries[unit_id] = ATEntry.new(unit_id, is_player, speed, initial_at)
	_emit_order()

func set_alive(unit_id: StringName, alive: bool) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	e.alive = alive
	if not alive:
		e.is_casting = false
		e.s_craft_queued = false
	_emit_order()

func start_round_reset() -> void:
	_turn_interrupt_used_this_round = false
	_round_index += 1

func advance_to_next_actor(max_steps: int = 200) -> Dictionary:
	var queued_interrupt := _pop_queued_s_craft()
	if not queued_interrupt.is_empty():
		return queued_interrupt

	var steps := 0
	while steps < max_steps:
		steps += 1
		var ready_ids: Array[StringName] = []
		var min_gap := INF

		for id in _entries:
			var e: ATEntry = _entries[id]
			if not e.alive:
				continue
			if e.at_progress >= 100.0:
				ready_ids.append(id)
			else:
				var gap := (100.0 - e.at_progress) / e.speed
				if gap < min_gap:
					min_gap = gap

		if not ready_ids.is_empty():
			ready_ids.sort_custom(func(a: StringName, b: StringName) -> bool:
				var ea: ATEntry = _entries[a]
				var eb: ATEntry = _entries[b]
				if not is_equal_approx(ea.at_progress, eb.at_progress):
					return ea.at_progress > eb.at_progress
				if ea.is_player != eb.is_player:
					return ea.is_player
				return ea.speed > eb.speed
			)
			var chosen_id := ready_ids[0]
			var chosen: ATEntry = _entries[chosen_id]
			_emit_order()
			return {
				"unit_id": chosen_id,
				"type": "cast_resolve" if chosen.is_casting else "normal",
				"skill_id": chosen.cast_skill_id,
				"target_cell": chosen.cast_target_cell,
			}

		if is_inf(min_gap):
			break

		for id in _entries:
			var e: ATEntry = _entries[id]
			if e.alive:
				e.at_progress += e.speed * min_gap

	return {}

func consume_turn(unit_id: StringName, extra_delay_at: float = 0.0, keep_overflow_ratio: float = 0.15) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	var overflow := maxf(0.0, e.at_progress - 100.0) * keep_overflow_ratio
	e.at_progress = clampf(overflow - extra_delay_at, -50.0, 99.0)
	e.is_casting = false
	e.cast_skill_id = &""
	_emit_order()

func request_s_craft_interrupt(unit_id: StringName, is_boss_override: bool = false) -> bool:
	if not _entries.has(unit_id):
		return false
	var e: ATEntry = _entries[unit_id]
	if not e.alive:
		return false
	if _turn_interrupt_used_this_round and not is_boss_override:
		return false
	e.s_craft_queued = true
	_turn_interrupt_used_this_round = true
	_emit_order()
	return true

func modify_at(unit_id: StringName, delta_at: float) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	if not e.alive:
		return
	e.at_progress = clampf(e.at_progress + delta_at, -50.0, 150.0)
	_emit_order()

func begin_cast(unit_id: StringName, skill_id: StringName, target_cell: Vector2i, cast_start_at: float = 25.0) -> void:
	if not _entries.has(unit_id):
		return
	var e: ATEntry = _entries[unit_id]
	e.is_casting = true
	e.cast_skill_id = skill_id
	e.cast_target_cell = target_cell
	e.at_progress = clampf(cast_start_at, 0.0, 99.0)
	_emit_order()

func cancel_cast_if_needed(unit_id: StringName, knockback_tiles: int, is_stunned: bool, reason: StringName = &"disrupted") -> bool:
	if not _entries.has(unit_id):
		return false
	var e: ATEntry = _entries[unit_id]
	if not e.is_casting:
		return false
	if knockback_tiles >= 2 or is_stunned:
		e.is_casting = false
		e.cast_skill_id = &""
		e.at_progress = maxf(0.0, e.at_progress - 20.0)
		interrupt_triggered.emit(unit_id, reason)
		_emit_order()
		return true
	return false

func preview_order(slots: int = 8) -> Array[Dictionary]:
	var sim: Array[ATEntry] = []
	for id in _entries:
		var src: ATEntry = _entries[id]
		if not src.alive:
			continue
		var copy := ATEntry.new(src.unit_id, src.is_player, src.speed, src.at_progress)
		copy.is_casting = src.is_casting
		copy.s_craft_queued = src.s_craft_queued
		sim.append(copy)

	var result: Array[Dictionary] = []
	for i in range(sim.size() - 1, -1, -1):
		if sim[i].s_craft_queued:
			result.append({"unit_id": sim[i].unit_id, "is_player": sim[i].is_player, "tag": "S-CRAFT"})
			sim[i].s_craft_queued = false
			sim[i].at_progress = 0.0

	var guard := 0
	while result.size() < slots and guard < 400 and not sim.is_empty():
		guard += 1
		var ready: Array[ATEntry] = []
		var min_gap := INF
		for e in sim:
			if e.at_progress >= 100.0:
				ready.append(e)
			else:
				var gap := (100.0 - e.at_progress) / e.speed
				if gap < min_gap:
					min_gap = gap
		if ready.is_empty():
			for e in sim:
				e.at_progress += e.speed * min_gap
			continue
		ready.sort_custom(func(a: ATEntry, b: ATEntry) -> bool:
			if not is_equal_approx(a.at_progress, b.at_progress):
				return a.at_progress > b.at_progress
			if a.is_player != b.is_player:
				return a.is_player
			return a.speed > b.speed
		)
		var actor := ready[0]
		result.append({
			"unit_id": actor.unit_id,
			"is_player": actor.is_player,
			"tag": "CAST" if actor.is_casting else "NORMAL",
		})
		actor.is_casting = false
		actor.at_progress = 0.0
	return result

func _pop_queued_s_craft() -> Dictionary:
	for id in _entries:
		var e: ATEntry = _entries[id]
		if e.alive and e.s_craft_queued:
			e.s_craft_queued = false
			_emit_order()
			return {"unit_id": id, "type": "s_craft", "skill_id": &"", "target_cell": Vector2i(-1, -1)}
	return {}

func _emit_order() -> void:
	var order: Array[StringName] = []
	for item in preview_order(8):
		order.append(item["unit_id"])
	queue_updated.emit(order)
EOF

write_file "scripts/combat/GridBoard.gd" <<'EOF'
class_name GridBoard
extends RefCounted

enum TerrainType {
	NORMAL,
	WALL,
	COVER,
	HAZARD_FIRE,
	HAZARD_SPIKE,
}

var width: int = 7
var height: int = 3

var _terrain: Dictionary = {}
var _occupants: Dictionary = {}

func _init(p_width: int = 7, p_height: int = 3) -> void:
	width = maxi(1, p_width)
	height = maxi(1, p_height)
	clear_board()

func clear_board() -> void:
	_terrain.clear()
	_occupants.clear()
	for y in range(height):
		for x in range(width):
			_terrain[Vector2i(x, y)] = TerrainType.NORMAL

func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < width and cell.y >= 0 and cell.y < height

func set_terrain(cell: Vector2i, t: TerrainType) -> void:
	if is_in_bounds(cell):
		_terrain[cell] = t

func get_terrain(cell: Vector2i) -> TerrainType:
	if not is_in_bounds(cell):
		return TerrainType.WALL
	return _terrain.get(cell, TerrainType.NORMAL)

func place_unit(unit_id: StringName, cell: Vector2i) -> bool:
	if not is_in_bounds(cell) or get_terrain(cell) == TerrainType.WALL:
		return false
	if _occupants.has(cell) and _occupants[cell] != unit_id:
		return false
	remove_unit(unit_id)
	_occupants[cell] = unit_id
	return true

func remove_unit(unit_id: StringName) -> void:
	var to_erase: Array[Vector2i] = []
	for cell in _occupants:
		if _occupants[cell] == unit_id:
			to_erase.append(cell)
	for cell in to_erase:
		_occupants.erase(cell)

func get_unit_cell(unit_id: StringName) -> Vector2i:
	for cell in _occupants:
		if _occupants[cell] == unit_id:
			return cell
	return Vector2i(-1, -1)

func get_unit_at(cell: Vector2i) -> StringName:
	return _occupants.get(cell, &"")

func get_aoe_cells(origin: Vector2i, target: Vector2i, shape: StringName, radius: int = 1) -> Array[Dictionary]:
	var results: Dictionary = {}
	if not is_in_bounds(target):
		return []

	var dir := target - origin
	var step := Vector2i(signi(dir.x), signi(dir.y))
	if step == Vector2i.ZERO:
		step = Vector2i.RIGHT

	match shape:
		&"single":
			_add_weight(results, target, 1.0)
		&"line":
			var length := maxi(1, radius)
			for i in range(length):
				var c := target + step * i
				if is_in_bounds(c) and get_terrain(c) != TerrainType.WALL:
					_add_weight(results, c, 1.0 if i == 0 else 0.65)
		&"cross":
			_add_weight(results, target, 1.0)
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				for r in range(1, radius + 1):
					var c := target + d * r
					if is_in_bounds(c):
						_add_weight(results, c, 0.65)
		&"diamond":
			for y in range(maxi(0, target.y - radius), mini(height, target.y + radius + 1)):
				for x in range(maxi(0, target.x - radius), mini(width, target.x + radius + 1)):
					var c := Vector2i(x, y)
					var dist := absi(x - target.x) + absi(y - target.y)
					if dist <= radius:
						_add_weight(results, c, 1.0 if dist == 0 else 0.65)
		&"cone":
			var perp := Vector2i(-step.y, step.x)
			for dist in range(0, maxi(1, radius)):
				var center := target + step * dist
				if not is_in_bounds(center):
					continue
				_add_weight(results, center, 1.0 if dist == 0 else 0.65)
				for side in range(-dist, dist + 1):
					var c := center + perp * side
					if is_in_bounds(c):
						_add_weight(results, c, 0.65)
		_:
			_add_weight(results, target, 1.0)

	var out: Array[Dictionary] = []
	for c in results:
		out.append({"cell": c, "weight": results[c]})
	return out

func apply_displacement(unit_id: StringName, step_dir: Vector2i, distance: int, mode: StringName = &"push", swap_target_id: StringName = &"") -> Dictionary:
	var start_cell := get_unit_cell(unit_id)
	var report := {
		"unit_id": unit_id,
		"start_cell": start_cell,
		"final_cell": start_cell,
		"moved_tiles": 0,
		"hit_wall": false,
		"collided_with": &"",
		"triggered_hazards": [] as Array[StringName],
	}
	if start_cell == Vector2i(-1, -1):
		return report

	if mode == &"swap" and swap_target_id != &"":
		var other_cell := get_unit_cell(swap_target_id)
		if other_cell != Vector2i(-1, -1):
			_occupants[start_cell] = swap_target_id
			_occupants[other_cell] = unit_id
			report["final_cell"] = other_cell
			report["moved_tiles"] = absi(other_cell.x - start_cell.x) + absi(other_cell.y - start_cell.y)
			_append_hazard_if_any(report["triggered_hazards"], get_terrain(other_cell))
			return report

	var dir := Vector2i(signi(step_dir.x), signi(step_dir.y))
	if dir == Vector2i.ZERO or distance <= 0:
		return report

	var current := start_cell
	for _i in range(distance):
		var next_cell := current + dir
		if not is_in_bounds(next_cell) or get_terrain(next_cell) == TerrainType.WALL:
			report["hit_wall"] = true
			break
		var blocker := get_unit_at(next_cell)
		if blocker != &"" and blocker != unit_id:
			report["collided_with"] = blocker
			break

		_occupants.erase(current)
		_occupants[next_cell] = unit_id
		current = next_cell
		report["moved_tiles"] += 1
		_append_hazard_if_any(report["triggered_hazards"], get_terrain(current))

	report["final_cell"] = current
	return report

func _add_weight(dict: Dictionary, cell: Vector2i, weight: float) -> void:
	if not dict.has(cell) or weight > dict[cell]:
		dict[cell] = weight

func _append_hazard_if_any(list: Array[StringName], t: TerrainType) -> void:
	if t == TerrainType.HAZARD_FIRE:
		list.append(&"fire")
	elif t == TerrainType.HAZARD_SPIKE:
		list.append(&"spike")
EOF

write_file "scripts/combat/CombatResolver.gd" <<'EOF'
class_name CombatResolver
extends RefCounted

const MAX_CP := 100
const MAX_STRESS := 100
const COLLISION_DAMAGE_RATIO := 0.35

func resolve_action(
	attacker_id: StringName,
	skill_spec: Dictionary,
	target_cell: Vector2i,
	board: GridBoard,
	at_queue: ATQueue,
	unit_states: Dictionary,
	rng: RandomNumberGenerator = null
) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()

	var attacker: Dictionary = unit_states.get(attacker_id, {})
	var events: Array[Dictionary] = []
	if attacker.is_empty() or attacker.get("hp", 0) <= 0:
		return {"ok": false, "reason": &"invalid_attacker", "events": events}

	var cp_cost: int = int(skill_spec.get("cp_cost", 0))
	var current_cp: int = int(attacker.get("cp", 0))
	if current_cp < cp_cost:
		return {"ok": false, "reason": &"insufficient_cp", "events": events}

	attacker["cp"] = maxi(0, current_cp - cp_cost)
	var overload_stress: int = int(skill_spec.get("overload_stress", 0))
	if overload_stress > 0:
		_apply_stress(attacker_id, overload_stress, unit_states, events, rng)

	var origin := board.get_unit_cell(attacker_id)
	var shape: StringName = skill_spec.get("shape", &"single")
	var radius: int = int(skill_spec.get("radius", 1))
	var cells := board.get_aoe_cells(origin, target_cell, shape, radius)

	var attacker_is_player: bool = bool(attacker.get("is_player", true))
	var base_atk: float = float(attacker.get("atk", 10))
	var dmg_ratio: float = float(skill_spec.get("damage_ratio", 1.0))
	var cp_gain: int = int(skill_spec.get("cp_gain_on_hit", 0))
	var push_dist: int = int(skill_spec.get("push_distance", 0))
	var delay_at: float = float(skill_spec.get("delay_at", 0.0))
	var stun: bool = bool(skill_spec.get("stun", false))
	var friendly_fire: bool = bool(skill_spec.get("friendly_fire", false))

	var hit_any := false
	for entry in cells:
		var cell: Vector2i = entry["cell"]
		var weight: float = float(entry["weight"])
		var target_id := board.get_unit_at(cell)
		if target_id == &"" or not unit_states.has(target_id):
			continue

		var target: Dictionary = unit_states[target_id]
		if target.get("hp", 0) <= 0:
			continue
		var same_side := bool(target.get("is_player", false)) == attacker_is_player
		if same_side and not friendly_fire and target_id != attacker_id:
			continue

		hit_any = true
		var terrain := board.get_terrain(cell)
		var cover_mult := 0.75 if terrain == GridBoard.TerrainType.COVER else 1.0
		var dmg := int(round(base_atk * dmg_ratio * weight * cover_mult))
		_apply_damage(target_id, dmg, unit_states, events)

		_gain_cp(target_id, 12, unit_states, events)
		var stress_gain: int = int(skill_spec.get("stress_delta", 0)) + (8 if not same_side else 0)
		if stress_gain != 0:
			_apply_stress(target_id, stress_gain, unit_states, events, rng)

		if delay_at > 0.0:
			at_queue.modify_at(target_id, -delay_at)

		var moved_tiles := 0
		if push_dist != 0:
			var dir := Vector2i(signi(cell.x - origin.x), signi(cell.y - origin.y))
			if dir == Vector2i.ZERO:
				dir = Vector2i.RIGHT if attacker_is_player else Vector2i.LEFT
			var mode: StringName = &"push" if push_dist > 0 else &"pull"
			var disp := board.apply_displacement(target_id, dir, absi(push_dist), mode)
			moved_tiles = int(disp["moved_tiles"])
			events.append({"type": &"displaced", "target_id": target_id, "report": disp})

			var collision_dmg := int(round(base_atk * COLLISION_DAMAGE_RATIO))
			if disp["hit_wall"]:
				_apply_damage(target_id, collision_dmg, unit_states, events)
				_apply_stress(target_id, 6, unit_states, events, rng)
			if disp["collided_with"] != &"":
				var blocker_id: StringName = disp["collided_with"]
				_apply_damage(target_id, collision_dmg, unit_states, events)
				_apply_damage(blocker_id, collision_dmg, unit_states, events)

			for hazard in disp["triggered_hazards"]:
				if hazard == &"fire":
					_apply_damage(target_id, int(round(base_atk * 0.25)), unit_states, events)
				elif hazard == &"spike":
					_apply_damage(target_id, int(round(base_atk * 0.2)), unit_states, events)
					_apply_stress(target_id, 8, unit_states, events, rng)

		if at_queue.cancel_cast_if_needed(target_id, moved_tiles, stun, &"disrupted"):
			_gain_cp(attacker_id, 10, unit_states, events)
			events.append({"type": &"cast_interrupted", "target_id": target_id})

	if hit_any and cp_gain > 0:
		_gain_cp(attacker_id, cp_gain, unit_states, events)

	return {"ok": true, "events": events}

func _apply_damage(unit_id: StringName, amount: int, unit_states: Dictionary, events: Array[Dictionary]) -> void:
	if amount <= 0:
		return
	var u: Dictionary = unit_states[unit_id]
	var before := int(u.get("hp", 0))
	var after := maxi(0, before - amount)
	u["hp"] = after
	events.append({"type": &"damage", "unit_id": unit_id, "amount": amount, "hp": after})
	if after == 0 and before > 0:
		events.append({"type": &"downed", "unit_id": unit_id})

func _gain_cp(unit_id: StringName, amount: int, unit_states: Dictionary, events: Array[Dictionary]) -> void:
	var u: Dictionary = unit_states[unit_id]
	if int(u.get("hp", 0)) <= 0:
		return
	var next_cp := clampi(int(u.get("cp", 0)) + amount, 0, MAX_CP)
	u["cp"] = next_cp
	events.append({"type": &"cp_changed", "unit_id": unit_id, "cp": next_cp})

func _apply_stress(
	unit_id: StringName,
	delta: int,
	unit_states: Dictionary,
	events: Array[Dictionary],
	rng: RandomNumberGenerator
) -> void:
	var u: Dictionary = unit_states[unit_id]
	if int(u.get("hp", 0)) <= 0:
		return
	var next_stress := clampi(int(u.get("stress", 0)) + delta, 0, MAX_STRESS)
	u["stress"] = next_stress
	events.append({"type": &"stress_changed", "unit_id": unit_id, "stress": next_stress})

	if next_stress >= MAX_STRESS:
		if rng.randf() < 0.65:
			u["stress"] = 60
			u["cp"] = 0
			u["affliction"] = &"afflicted"
			events.append({"type": &"stress_break", "unit_id": unit_id, "state": &"afflicted"})
		else:
			u["stress"] = 40
			u["cp"] = mini(MAX_CP, int(u.get("cp", 0)) + 30)
			u["affliction"] = &"virtuous"
			events.append({"type": &"stress_break", "unit_id": unit_id, "state": &"virtuous"})
EOF

write_file "autoload/EventBus.gd" <<'EOF'
extends Node

signal days_advanced(days: int)
signal battle_ended(result: Dictionary)
signal cycle_started(cycle_number: int)
EOF

write_file "autoload/GameState.gd" <<'EOF'
extends Node

var _state: CycleStateData = CycleStateData.new()

func get_cycle_state() -> CycleStateData:
	return _state

func set_cycle_state(new_state: CycleStateData) -> void:
	_state = new_state if new_state != null else CycleStateData.new()

func reset_cycle_state(cycle_number: int = 1) -> void:
	if _state == null:
		_state = CycleStateData.new()
	_state.cycle_number = maxi(1, cycle_number)
	_state.current_day = 1
	_state.gold = 200
	_state.reputation = 0
	_state.world_flags.clear()
	_state.roster_runtime.clear()
	_state.quest_states.clear()

func advance_days(days: int) -> void:
	if days <= 0 or _state == null:
		return
	_state.current_day += days
	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("days_advanced"):
		bus.emit_signal("days_advanced", days)

func add_world_flag(flag: StringName) -> void:
	if _state == null or flag == &"":
		return
	if not _state.world_flags.has(flag):
		_state.world_flags.append(flag)

func has_world_flag(flag: StringName) -> bool:
	return _state != null and _state.world_flags.has(flag)

func get_world_flags() -> Array[StringName]:
	if _state == null:
		return []
	return _state.world_flags
EOF

write_file "autoload/QuestManager.gd" <<'EOF'
extends Node

var _templates: Dictionary = {}

func _ready() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("days_advanced"):
		var cb := Callable(self, "_on_days_advanced")
		if not bus.is_connected("days_advanced", cb):
			bus.connect("days_advanced", cb)

func register_quest_templates(quests: Array) -> void:
	for item in quests:
		if item is QuestData and item.id != &"":
			_templates[item.id] = item

func accept_quest(quest_id: StringName) -> bool:
	var tpl: QuestData = _templates.get(quest_id)
	var state := _get_state()
	if tpl == null or state == null:
		return false

	var key := String(quest_id)
	state.quest_states[key] = {
		"quest_id": quest_id,
		"status": "active",
		"progress": 0,
		"days_left": tpl.duration_days,
		"accepted_on_day": state.current_day,
	}
	return true

func get_quest_runtime(quest_id: StringName) -> Dictionary:
	var state := _get_state()
	if state == null:
		return {}
	var key := String(quest_id)
	if not state.quest_states.has(key):
		return {}
	var entry = state.quest_states[key]
	return entry if entry is Dictionary else {}

func _on_days_advanced(days: int) -> void:
	if days <= 0:
		return
	var state := _get_state()
	var gs := get_node_or_null("/root/GameState")
	if state == null:
		return

	var expired_ids: Array[StringName] = []
	for key in state.quest_states.keys():
		var entry = state.quest_states[key]
		if not (entry is Dictionary):
			continue
		if String(entry.get("status", "")) != "active":
			continue

		var qid := StringName(String(entry.get("quest_id", key)))
		var tpl: QuestData = _templates.get(qid)
		if tpl == null:
			continue
		if tpl.duration_days <= 0 or tpl.expire_action == QuestData.ExpireAction.PERSIST:
			continue

		var days_left := int(entry.get("days_left", 0)) - days
		entry["days_left"] = days_left
		state.quest_states[key] = entry

		if days_left <= 0:
			expired_ids.append(qid)

	for qid in expired_ids:
		_expire_quest(qid, state, gs)

func _expire_quest(qid: StringName, state: CycleStateData, gs: Node) -> void:
	var key := String(qid)
	var tpl: QuestData = _templates.get(qid)
	var entry: Dictionary = state.quest_states.get(key, {})
	if entry.is_empty() or tpl == null:
		return

	entry["days_left"] = maxi(0, int(entry.get("days_left", 0)))
	entry["status"] = "expired"
	state.quest_states[key] = entry

	for flag in tpl.fail_flags:
		if gs != null and gs.has_method("add_world_flag"):
			gs.call("add_world_flag", flag)
		elif not state.world_flags.has(flag):
			state.world_flags.append(flag)

	if tpl.expire_action == QuestData.ExpireAction.EVOLVE and tpl.evolve_to_quest_id != &"":
		accept_quest(tpl.evolve_to_quest_id)

func _get_state() -> CycleStateData:
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method("get_cycle_state"):
		return null
	return gs.call("get_cycle_state")
EOF

write_file "autoload/CycleManager.gd" <<'EOF'
extends Node

func start_next_cycle() -> CycleStateData:
	var gs := get_node_or_null("/root/GameState")
	if gs == null or not gs.has_method("get_cycle_state"):
		return null

	var current: CycleStateData = gs.call("get_cycle_state")
	if current == null:
		current = CycleStateData.new()

	var next_cycle := CycleStateData.new()
	next_cycle.cycle_number = maxi(1, current.cycle_number) + 1
	next_cycle.unlocked_endings = current.unlocked_endings.duplicate()
	next_cycle.permanent_flags = current.permanent_flags.duplicate()
	next_cycle.building_levels = current.building_levels.duplicate(true)
	next_cycle.hero_bond_levels = current.hero_bond_levels.duplicate(true)
	next_cycle.legacy_tokens = current.legacy_tokens
	next_cycle.carried_item_ids = current.carried_item_ids.duplicate()

	next_cycle.current_day = 1
	next_cycle.doom_day_limit = current.doom_day_limit
	next_cycle.gold = 200
	next_cycle.reputation = 0
	next_cycle.world_flags = []
	next_cycle.roster_runtime = {}
	next_cycle.quest_states = {}

	if gs.has_method("set_cycle_state"):
		gs.call("set_cycle_state", next_cycle)

	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("cycle_started"):
		bus.emit_signal("cycle_started", next_cycle.cycle_number)

	return next_cycle
EOF

write_file "tools/import_skills.gd" <<'EOF'
@tool
extends SceneTree

const JSON_PATH := "res://data/skills/mvp_skills.json"
const OUT_DIR := "res://data/skills/"

func _initialize() -> void:
	var exit_code := _run_import()
	quit(exit_code)

func _run_import() -> int:
	if not FileAccess.file_exists(JSON_PATH):
		push_error("Missing skills JSON: %s" % JSON_PATH)
		return 1

	var raw_text := FileAccess.get_file_as_string(JSON_PATH)
	var parsed = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("skills"):
		push_error("Invalid skills JSON format.")
		return 1

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	var skills: Array = parsed["skills"]
	var imported := 0
	for item in skills:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var skill_id := StringName(str(item.get("id", "")))
		if skill_id == &"":
			continue

		var res := Resource.new()
		var script_path := "res://scripts/resources/SkillData.gd"
		if ResourceLoader.exists(script_path):
			res.set_script(load(script_path))

		var props := {
			"id": skill_id,
			"kind": StringName(str(item.get("kind", "skill"))),
			"cp_cost": int(item.get("cp_cost", 0)),
			"cp_gain_on_hit": int(item.get("cp_gain_on_hit", 0)),
			"damage_ratio": float(item.get("damage_ratio", 1.0)),
			"stress_delta": int(item.get("stress_delta", 0)),
			"overload_stress": int(item.get("overload_stress", 0)),
			"shape": StringName(str(item.get("shape", "single"))),
			"radius": int(item.get("radius", 1)),
			"push_distance": int(item.get("push_distance", 0)),
			"delay_at": float(item.get("delay_at", 0.0)),
			"stun": bool(item.get("stun", false)),
			"friendly_fire": bool(item.get("friendly_fire", false)),
			"cast_time_at": float(item.get("cast_time_at", 0.0)),
			"interrupt_on_knockback_tiles": int(item.get("interrupt_on_knockback_tiles", 2)),
			"allow_interrupt_queue": bool(item.get("allow_interrupt_queue", false)),
		}
		for k in props:
			res.set(k, props[k])

		var out_path := OUT_DIR.path_join("%s.tres" % String(skill_id))
		var err := ResourceSaver.save(res, out_path)
		if err != OK:
			push_error("Failed saving %s (err=%d)" % [out_path, err])
			return 1
		imported += 1

	print("Imported %d skills into %s" % [imported, OUT_DIR])
	return 0
EOF

write_file "tools/test_combat_headless.gd" <<'EOF'
extends SceneTree

var _failures: Array[String] = []
var _passed: int = 0

func _initialize() -> void:
	_test_grid_wall_and_collision_damage()
	_test_at_queue_cast_interrupt_threshold()
	_test_combat_resolver_cp_cap_and_stress_break()
	_test_s_craft_per_round_interrupt_cap()

	print("=== Combat Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)

	quit(1 if not _failures.is_empty() else 0)

func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)

func _assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])

func _make_rng(seed_val: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	return rng

func _find_virtuous_seed() -> int:
	for s in range(1, 200):
		var rng := _make_rng(s)
		if rng.randf() >= 0.65:
			return s
	return 1

func _find_afflicted_seed() -> int:
	for s in range(1, 200):
		var rng := _make_rng(s)
		if rng.randf() < 0.65:
			return s
	return 42

func _test_grid_wall_and_collision_damage() -> void:
	var board := GridBoard.new(5, 3)
	var queue := ATQueue.new()
	var resolver := CombatResolver.new()

	board.set_terrain(Vector2i(3, 1), GridBoard.TerrainType.WALL)
	_assert_true(board.place_unit(&"hero", Vector2i(0, 1)), "place hero")
	_assert_true(board.place_unit(&"enemy", Vector2i(2, 1)), "place enemy next to wall")

	queue.register_unit(&"hero", true, 12.0, 100.0)
	queue.register_unit(&"enemy", false, 10.0, 0.0)

	var states := {
		&"hero": {"hp": 100, "max_hp": 100, "atk": 20, "cp": 40, "stress": 0, "is_player": true},
		&"enemy": {"hp": 100, "max_hp": 100, "atk": 10, "cp": 0, "stress": 0, "is_player": false},
	}

	var skill := {
		"id": &"shield_bash",
		"kind": &"skill",
		"cp_cost": 20,
		"cp_gain_on_hit": 10,
		"damage_ratio": 1.0,
		"stress_delta": 0,
		"overload_stress": 0,
		"shape": &"single",
		"radius": 1,
		"push_distance": 2,
		"delay_at": 0.0,
		"stun": false,
		"friendly_fire": false,
	}

	var res := resolver.resolve_action(&"hero", skill, Vector2i(2, 1), board, queue, states, _make_rng(7))
	_assert_true(bool(res.get("ok", false)), "wall bash should succeed")
	_assert_eq(board.get_unit_cell(&"enemy"), Vector2i(2, 1), "enemy stops before wall")

	var wall_dmg_events := 0
	for ev in res["events"]:
		if ev.get("type") == &"damage" and ev.get("unit_id") == &"enemy":
			wall_dmg_events += 1
	_assert_eq(wall_dmg_events, 2, "enemy receives base damage and wall collision damage")
	_assert_eq(int(states[&"enemy"][&"hp"]), 73, "enemy hp after 20 base + 7 collision")

func _test_at_queue_cast_interrupt_threshold() -> void:
	var board := GridBoard.new(7, 3)
	var queue := ATQueue.new()
	var resolver := CombatResolver.new()

	var fired_signals: Array = []
	queue.interrupt_triggered.connect(func(unit_id: StringName, reason: StringName) -> void:
		fired_signals.append([unit_id, reason])
	)

	board.place_unit(&"ranger", Vector2i(0, 1))
	board.place_unit(&"mage", Vector2i(4, 1))
	queue.register_unit(&"ranger", true, 12.0, 100.0)
	queue.register_unit(&"mage", false, 10.0, 0.0)
	queue.begin_cast(&"mage", &"astral_nova_cast", Vector2i(1, 1), 40.0)

	var states := {
		&"ranger": {"hp": 100, "max_hp": 100, "atk": 20, "cp": 50, "stress": 0, "is_player": true},
		&"mage": {"hp": 100, "max_hp": 100, "atk": 15, "cp": 0, "stress": 0, "is_player": false},
	}

	var pull_1 := {
		"id": &"light_tug",
		"cp_cost": 10,
		"cp_gain_on_hit": 5,
		"damage_ratio": 0.5,
		"stress_delta": 0,
		"shape": &"single",
		"push_distance": -1,
		"delay_at": 0.0,
	}
	resolver.resolve_action(&"ranger", pull_1, Vector2i(4, 1), board, queue, states, _make_rng(1))
	_assert_eq(fired_signals.size(), 0, "1-tile pull must NOT interrupt cast")
	_assert_eq(board.get_unit_cell(&"mage"), Vector2i(3, 1), "mage pulled 1 tile")

	var pull_2 := {
		"id": &"gale_hook_break",
		"cp_cost": 30,
		"cp_gain_on_hit": 10,
		"damage_ratio": 0.9,
		"stress_delta": 4,
		"shape": &"single",
		"push_distance": -2,
		"delay_at": 20.0,
	}
	var res2 := resolver.resolve_action(&"ranger", pull_2, Vector2i(3, 1), board, queue, states, _make_rng(1))
	_assert_true(bool(res2.get("ok", false)), "2-tile pull succeeds")
	_assert_eq(fired_signals.size(), 1, "2-tile pull triggers interrupt_triggered once")
	_assert_eq(fired_signals[0][0], &"mage", "interrupted unit is mage")
	_assert_eq(board.get_unit_cell(&"mage"), Vector2i(1, 1), "mage pulled 2 tiles")

	var next_actor := queue.advance_to_next_actor()
	_assert_true(next_actor.get("type") != &"cast_resolve", "interrupted cast will not resolve")

func _test_combat_resolver_cp_cap_and_stress_break() -> void:
	var board := GridBoard.new(5, 3)
	var queue := ATQueue.new()
	var resolver := CombatResolver.new()

	board.place_unit(&"attacker", Vector2i(0, 1))
	board.place_unit(&"target", Vector2i(2, 1))
	queue.register_unit(&"attacker", true, 10.0, 100.0)
	queue.register_unit(&"target", false, 10.0, 0.0)

	var cp_states := {
		&"attacker": {"hp": 100, "max_hp": 100, "atk": 10, "cp": 90, "stress": 0, "is_player": true},
		&"target": {"hp": 200, "max_hp": 200, "atk": 10, "cp": 0, "stress": 0, "is_player": false},
	}
	var cp_skill := {
		"id": &"over_charge",
		"cp_cost": 10,
		"cp_gain_on_hit": 30,
		"damage_ratio": 1.0,
		"stress_delta": 0,
		"shape": &"single",
	}
	resolver.resolve_action(&"attacker", cp_skill, Vector2i(2, 1), board, queue, cp_states, _make_rng(1))
	_assert_eq(int(cp_states[&"attacker"][&"cp"]), 100, "CP clamped to MAX_CP=100")

	var stress_states := {
		&"attacker": {"hp": 100, "max_hp": 100, "atk": 10, "cp": 0, "stress": 0, "is_player": true},
		&"target": {"hp": 200, "max_hp": 200, "atk": 10, "cp": 70, "stress": 95, "is_player": false},
	}
	var stress_skill := {
		"id": &"dread_pulse",
		"cp_cost": 0,
		"cp_gain_on_hit": 0,
		"damage_ratio": 0.5,
		"stress_delta": 10,
		"shape": &"single",
	}
	resolver.resolve_action(&"attacker", stress_skill, Vector2i(2, 1), board, queue, stress_states, _make_rng(_find_afflicted_seed()))
	_assert_eq(stress_states[&"target"][&"affliction"], &"afflicted", "stress 100 triggers afflicted")
	_assert_eq(int(stress_states[&"target"][&"stress"]), 60, "afflicted resets stress to 60")
	_assert_eq(int(stress_states[&"target"][&"cp"]), 0, "afflicted clears CP to 0")

	stress_states[&"target"][&"stress"] = 95
	stress_states[&"target"][&"cp"] = 20
	resolver.resolve_action(&"attacker", stress_skill, Vector2i(2, 1), board, queue, stress_states, _make_rng(_find_virtuous_seed()))
	_assert_eq(stress_states[&"target"][&"affliction"], &"virtuous", "stress 100 triggers virtuous")
	_assert_eq(int(stress_states[&"target"][&"stress"]), 40, "virtuous resets stress to 40")
	_assert_eq(int(stress_states[&"target"][&"cp"]), 62, "virtuous: 20 + 12(hit) + 30(virtue) = 62")

func _test_s_craft_per_round_interrupt_cap() -> void:
	var queue := ATQueue.new()
	queue.register_unit(&"a", true, 10.0, 0.0)
	queue.register_unit(&"b", true, 10.0, 0.0)

	_assert_true(queue.request_s_craft_interrupt(&"a"), "first S-craft interrupt allowed")
	_assert_true(not queue.request_s_craft_interrupt(&"b"), "second S-craft in same round blocked")

	queue.start_round_reset()
	_assert_true(queue.request_s_craft_interrupt(&"b"), "new round resets S-craft cap")
EOF

write_file "tools/test_cycle_quest_headless.gd" <<'EOF'
extends SceneTree

var _failures: Array[String] = []
var _passed: int = 0

func _initialize() -> void:
	_test_quest_countdown_and_evolution()
	_test_persistent_quest_not_expired()
	_test_cycle_reset_and_meta_isolation()
	_test_days_advanced_signal_no_double_tick()

	print("=== Cycle & Quest Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)

	quit(1 if not _failures.is_empty() else 0)

func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)

func _assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])

func _build_quest(
	id: StringName,
	duration_days: int,
	expire_action: int,
	evolve_to: StringName = &"",
	fail_flags: Array[StringName] = []
) -> QuestData:
	var q := QuestData.new()
	q.id = id
	q.title = String(id)
	q.duration_days = duration_days
	q.expire_action = expire_action
	q.evolve_to_quest_id = evolve_to
	q.fail_flags = fail_flags
	return q

func _get_autoload(name: String) -> Node:
	return root.get_node_or_null(name)

func _test_quest_countdown_and_evolution() -> void:
	var qm := _get_autoload("QuestManager")
	var gs := _get_autoload("GameState")
	_assert_true(qm != null and gs != null, "QuestManager and GameState autoloads exist")
	if qm == null or gs == null:
		return

	var q_bounty := _build_quest(
		&"bounty_goblin_chief",
		3,
		QuestData.ExpireAction.EVOLVE,
		&"crisis_village_siege",
		[&"goblin_chief_escaped"]
	)
	var q_siege := _build_quest(&"crisis_village_siege", 5, QuestData.ExpireAction.FAIL)

	qm.call("register_quest_templates", [q_bounty, q_siege])
	gs.call("reset_cycle_state", 1)
	qm.call("accept_quest", &"bounty_goblin_chief")

	gs.call("advance_days", 2)
	var rt_mid: Dictionary = qm.call("get_quest_runtime", &"bounty_goblin_chief")
	_assert_eq(int(rt_mid.get("days_left", -1)), 1, "days_left decremented from 3 to 1")
	_assert_eq(String(rt_mid.get("status", "")), "active", "still active before 0")

	gs.call("advance_days", 1)
	var rt_after: Dictionary = qm.call("get_quest_runtime", &"bounty_goblin_chief")
	var rt_evolved: Dictionary = qm.call("get_quest_runtime", &"crisis_village_siege")
	var world_flags: Array = gs.call("get_world_flags")

	_assert_eq(String(rt_after.get("status", "")), "expired", "bounty marked expired at 0 days")
	_assert_eq(String(rt_evolved.get("status", "")), "active", "evolved crisis quest activated")
	_assert_true(world_flags.has(&"goblin_chief_escaped"), "fail_flags written to world_flags")

func _test_persistent_quest_not_expired() -> void:
	var qm := _get_autoload("QuestManager")
	var gs := _get_autoload("GameState")
	if qm == null or gs == null:
		return

	var q_bond := _build_quest(&"bond_companion_a", 0, QuestData.ExpireAction.PERSIST)
	qm.call("register_quest_templates", [q_bond])
	gs.call("reset_cycle_state", 1)
	qm.call("accept_quest", &"bond_companion_a")

	gs.call("advance_days", 99)
	var rt: Dictionary = qm.call("get_quest_runtime", &"bond_companion_a")
	_assert_eq(String(rt.get("status", "")), "active", "PERSIST quest stays active")

func _test_cycle_reset_and_meta_isolation() -> void:
	var cm := _get_autoload("CycleManager")
	var gs := _get_autoload("GameState")
	var qm := _get_autoload("QuestManager")
	_assert_true(cm != null and gs != null and qm != null, "CycleManager/GameState/QuestManager exist")
	if cm == null or gs == null or qm == null:
		return

	var state: CycleStateData = gs.call("get_cycle_state")
	state.cycle_number = 1
	state.current_day = 24
	state.gold = 950
	state.world_flags = [&"npc_betrayed_this_run"]
	state.permanent_flags = [&"known_ruin_truth"]
	state.building_levels = {"sanitarium": 3, "guild_board": 2, "forge": 2}
	state.hero_bond_levels = {"hero_a": 4}
	state.carried_item_ids = [&"relic_compass"]
	state.quest_states = {"bounty_goblin_chief": {"status": "active", "days_left": 1}}

	cm.call("start_next_cycle")

	var next_state: CycleStateData = gs.call("get_cycle_state")
	_assert_eq(next_state.cycle_number, 2, "cycle_number incremented")
	_assert_eq(next_state.current_day, 1, "current_day reset to 1")
	_assert_eq(next_state.world_flags.size(), 0, "world_flags cleared on cycle reset")
	_assert_eq(next_state.quest_states.size(), 0, "quest_states cleared on cycle reset")

	_assert_true(next_state.permanent_flags.has(&"known_ruin_truth"), "permanent_flags preserved")
	_assert_eq(int(next_state.building_levels.get("sanitarium", 0)), 3, "sanitarium level preserved")
	_assert_eq(int(next_state.hero_bond_levels.get("hero_a", 0)), 4, "hero_bond_levels preserved")
	_assert_true(next_state.carried_item_ids.has(&"relic_compass"), "carried_item_ids preserved")
	_assert_true(qm.call("get_quest_runtime", &"bounty_goblin_chief").is_empty(), "old quest runtime purged")

func _test_days_advanced_signal_no_double_tick() -> void:
	var bus := _get_autoload("EventBus")
	var gs := _get_autoload("GameState")
	var qm := _get_autoload("QuestManager")
	if bus == null or gs == null or qm == null:
		return

	var q_timer := _build_quest(&"survey_ruins", 10, QuestData.ExpireAction.FAIL)
	qm.call("register_quest_templates", [q_timer])
	gs.call("reset_cycle_state", 1)
	qm.call("accept_quest", &"survey_ruins")

	var signal_count := 0
	var cb := func(_n: int) -> void:
		signal_count += 1
	bus.days_advanced.connect(cb)

	gs.call("advance_days", 2)
	bus.days_advanced.disconnect(cb)

	var rt: Dictionary = qm.call("get_quest_runtime", &"survey_ruins")
	_assert_eq(signal_count, 1, "days_advanced emitted once per advance_days call")
	_assert_eq(int(rt.get("days_left", -1)), 8, "no double countdown tick")
EOF

write_file "run_headless_checks.sh" <<'EOF'
#!/usr/bin/env bash
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${PROJECT_DIR:-$SCRIPT_DIR}"
LOG_DIR="${LOG_DIR:-$PROJECT_DIR/logs}"

GODOT_BIN="${GODOT_BIN:-}"
if [ -z "$GODOT_BIN" ]; then
  if command -v godot4 >/dev/null 2>&1; then
    GODOT_BIN="godot4"
  elif command -v godot >/dev/null 2>&1; then
    GODOT_BIN="godot"
  else
    echo "[ERROR] Cannot find godot4 or godot in PATH. Set GODOT_BIN=/path/to/godot4." >&2
    exit 127
  fi
fi

mkdir -p "$LOG_DIR" "$PROJECT_DIR/data/skills"

IMPORT_SCRIPT="res://tools/import_skills.gd"
COMBAT_TEST="res://tools/test_combat_headless.gd"
CYCLE_TEST="res://tools/test_cycle_quest_headless.gd"

IMPORT_LOG="$LOG_DIR/import_skills.log"
COMBAT_LOG="$LOG_DIR/test_combat.log"
CYCLE_LOG="$LOG_DIR/test_cycle_quest.log"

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

run_step "import_skills" "$IMPORT_SCRIPT" "$IMPORT_LOG" || import_code=$?
run_step "test_combat" "$COMBAT_TEST" "$COMBAT_LOG" || combat_code=$?
run_step "test_cycle_quest" "$CYCLE_TEST" "$CYCLE_LOG" || cycle_code=$?

summary_code=0
if [ "$import_code" -ne 0 ]; then summary_code=$((summary_code | 1)); fi
if [ "$combat_code" -ne 0 ]; then summary_code=$((summary_code | 2)); fi
if [ "$cycle_code" -ne 0 ]; then summary_code=$((summary_code | 4)); fi

echo ""
echo "=== Headless Checks Summary ==="
printf "  %-18s exit=%d  log=%s\n" "import_skills" "$import_code" "$IMPORT_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_combat" "$combat_code" "$COMBAT_LOG"
printf "  %-18s exit=%d  log=%s\n" "test_cycle_quest" "$cycle_code" "$CYCLE_LOG"
echo "  combined_exit_code=$summary_code (bitmask: 1=import, 2=combat, 4=cycle_quest)"

exit "$summary_code"
EOF

write_file "docs/WORKBUDDY_TASK_LEDGER.md" <<'EOF'
# WorkBuddy MVP Task Ledger

- Project: Godot 4 Turn-Based JRPG MVP
- Gate Command: `./run_headless_checks.sh`
- Log Dir: `logs/`

## Milestones
- M0: T-01 协作规范与目录骨架 | T-02 技能导表 | T-03 一键无头门禁
- M1: T-04 ATQueue | T-05 GridBoard | T-06 CombatResolver
- M2: T-07 QuestData/CycleStateData | T-08 Autoload 单例
- M3: T-09 光照与营地逻辑 | T-10 节点地图与撤退闭环
- M4: T-11 战斗场景表现 | T-12 据点委托板与轮回结算 UI
EOF

chmod +x "$OUT_ROOT/run_headless_checks.sh"

if command -v zip >/dev/null 2>&1; then
  (cd "$OUT_ROOT" && zip -qr "godot4-jrpg-mvp.zip" \
    AGENTS.md data scripts autoload tools docs run_headless_checks.sh)
  echo "Packed archive: $OUT_ROOT/godot4-jrpg-mvp.zip"
else
  echo "Unpacked files into: $OUT_ROOT (install zip to produce .zip)"
fi
