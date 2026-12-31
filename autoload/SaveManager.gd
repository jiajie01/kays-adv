extends Node

## Autoload: persists CycleStateData to user://save_slot_1.tres.
## State-only responsibilities; no scene tree animation or presentation logic.

const SAVE_PATH: String = "user://save_slot_1.tres"
const CORRUPT_BACKUP_NAME: String = "save_slot_1.corrupt.bak"

signal save_finished(ok: bool, path: String, reason: StringName)
signal load_finished(ok: bool, reason: StringName)


func save_game(state: CycleStateData = null, path: String = SAVE_PATH) -> bool:
	var target: CycleStateData = state
	if target == null:
		var gs: Node = GameState
		if gs != null and gs.has_method("get_cycle_state"):
			target = gs.call("get_cycle_state") as CycleStateData

	var reason := validate_state(target)
	if reason != &"":
		save_finished.emit(false, path, reason)
		return false

	var err: int = ResourceSaver.save(target, path)
	var ok := err == OK
	save_finished.emit(ok, path, (reason if not ok else &""))
	return ok


func load_game(path: String = SAVE_PATH) -> Dictionary:
	var fallback := CycleStateData.new()
	if not FileAccess.file_exists(path):
		load_finished.emit(false, &"missing_file")
		return {"ok": false, "state": fallback, "reason": &"missing_file"}

	var res: Resource = ResourceLoader.load(path, "CycleStateData", ResourceLoader.CACHE_MODE_IGNORE)
	if not (res is CycleStateData):
		_quarantine_corrupt(path)
		load_finished.emit(false, &"unreadable_resource")
		return {"ok": false, "state": fallback, "reason": &"unreadable_resource"}

	var state := res as CycleStateData
	var reason := validate_state(state)
	if reason != &"":
		_quarantine_corrupt(path)
		load_finished.emit(false, reason)
		return {"ok": false, "state": fallback, "reason": reason}

	_apply_to_game_state(state)
	load_finished.emit(true, &"")
	return {"ok": true, "state": state, "reason": &""}


func has_save(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


func validate_state(state: CycleStateData) -> StringName:
	if state == null:
		return &"null_state"
	if state.cycle_number < 1:
		return &"invalid_cycle_number"
	if state.current_day < 1:
		return &"invalid_current_day"
	if state.doom_day_limit < 1:
		return &"invalid_doom_day_limit"
	if state.gold < 0:
		return &"invalid_gold"
	if state.legacy_tokens < 0:
		return &"invalid_legacy_tokens"
	if not (state.building_levels is Dictionary):
		return &"invalid_building_levels"
	if not (state.hero_bond_levels is Dictionary):
		return &"invalid_hero_bond_levels"
	if not (state.roster_runtime is Dictionary):
		return &"invalid_roster_runtime"
	if not (state.quest_states is Dictionary):
		return &"invalid_quest_states"
	if not (state.unlocked_endings is Array):
		return &"invalid_unlocked_endings"
	if not (state.permanent_flags is Array):
		return &"invalid_permanent_flags"
	if not (state.world_flags is Array):
		return &"invalid_world_flags"
	if not (state.carried_item_ids is Array):
		return &"invalid_carried_item_ids"
	for key in state.quest_states.keys():
		if not (state.quest_states[key] is Dictionary):
			return &"invalid_quest_runtime"
	return &""


func _apply_to_game_state(state: CycleStateData) -> void:
	var gs: Node = GameState
	if gs != null and gs.has_method("set_cycle_state"):
		gs.call("set_cycle_state", state)


func _quarantine_corrupt(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path.get_base_dir())
	if dir == null:
		return
	var file_name := path.get_file()
	if file_name.is_empty():
		return
	if dir.file_exists(CORRUPT_BACKUP_NAME):
		dir.remove(CORRUPT_BACKUP_NAME)
	if dir.file_exists(file_name):
		var err: int = dir.rename(file_name, CORRUPT_BACKUP_NAME)
		if err != OK:
			dir.remove(file_name)
