extends Node

var _templates: Dictionary = {}

func _ready() -> void:
	_ensure_bus_connected()

func _ensure_bus_connected() -> void:
	var bus := EventBus
	if bus != null and bus.has_signal("days_advanced"):
		var cb := Callable(self, "_on_days_advanced")
		if not bus.is_connected("days_advanced", cb):
			bus.connect("days_advanced", cb)

func register_quest_templates(quests: Array) -> void:
	_ensure_bus_connected()
	for item in quests:
		if item is QuestData and item.id != &"":
			_templates[item.id] = item

func can_accept(quest_id: StringName) -> bool:
	var tpl: QuestData = _templates.get(quest_id)
	var state := _get_state()
	if tpl == null or state == null:
		return false
	if state.quest_states.has(String(quest_id)):
		return false
	return _prerequisites_met(tpl, state)


func _prerequisites_met(tpl: QuestData, state: CycleStateData) -> bool:
	if tpl.min_cycle > state.cycle_number:
		return false
	for req in tpl.required_quests:
		var entry = state.quest_states.get(String(req))
		if not (entry is Dictionary) or String(entry.get("status", "")) != "completed":
			return false
	for flag in tpl.required_flags:
		if not state.world_flags.has(flag):
			return false
	return true


func get_quest_title(quest_id: StringName) -> String:
	var tpl: QuestData = _templates.get(quest_id)
	if tpl == null:
		return String(quest_id)
	return tpl.title


func accept_quest(quest_id: StringName) -> bool:
	var tpl: QuestData = _templates.get(quest_id)
	var state := _get_state()
	if tpl == null or state == null:
		return false
	if not can_accept(quest_id):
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
	var gs := GameState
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
		if accept_quest(tpl.evolve_to_quest_id) and EventBus != null:
			EventBus.quest_evolved.emit(qid, tpl.evolve_to_quest_id, get_quest_title(tpl.evolve_to_quest_id))

func complete_quest(quest_id: StringName) -> bool:
	var tpl: QuestData = _templates.get(quest_id)
	var state := _get_state()
	if tpl == null or state == null:
		return false
	var key := String(quest_id)
	var entry = state.quest_states.get(key)
	if not (entry is Dictionary) or String(entry.get("status", "")) != "active":
		return false
	entry["status"] = "completed"
	entry["progress"] = maxi(int(entry.get("progress", 0)), tpl.target_count)
	entry["days_left"] = 0
	state.quest_states[key] = entry
	# O-04: guild_board facility multiplies quest gold rewards (baseline Lv.1 = x1.0).
	state.gold += int(round(float(tpl.reward_gold) * FacilitySystem.get_quest_gold_mult(state)))
	state.reputation += tpl.reward_reputation
	# Job & Talent system: one-time talent point reward on active -> completed transition.
	JobTalentSystem.grant_for_quest_completion(state, tpl)
	for flag in tpl.reward_flags:
		if not state.world_flags.has(flag):
			state.world_flags.append(flag)
	if EventBus != null:
		EventBus.quest_completed.emit(quest_id, tpl.title)
	return true


## Called by the router when a battle ends. Winning a battle advances active quests
## whose target matches (any battle win, or the specific boss for clear_boss) and
## auto-completes them once target_count is reached. Returns completed quest ids.
func report_battle_result(result: Dictionary) -> Array[StringName]:
	var completed: Array[StringName] = []
	var state := _get_state()
	if state == null or not bool(result.get("victory", false)):
		return completed
	var boss_id := StringName(str(result.get("boss_id", "")))
	for key in state.quest_states.keys():
		var entry = state.quest_states[key]
		if not (entry is Dictionary) or String(entry.get("status", "")) != "active":
			continue
		var qid := StringName(String(entry.get("quest_id", key)))
		var tpl: QuestData = _templates.get(qid)
		if tpl == null or not _battle_matches_target(tpl, boss_id):
			continue
		entry["progress"] = int(entry.get("progress", 0)) + 1
		state.quest_states[key] = entry
		if int(entry["progress"]) >= maxi(1, tpl.target_count):
			if complete_quest(qid):
				completed.append(qid)
	return completed


func _battle_matches_target(tpl: QuestData, boss_id: StringName) -> bool:
	if tpl.target_type == &"battle_win":
		return true
	if tpl.target_type == &"clear_boss":
		return boss_id != &"" and (tpl.target_id == &"" or tpl.target_id == boss_id)
	return false


func _get_state() -> CycleStateData:
	var gs := GameState
	if gs == null or not gs.has_method("get_cycle_state"):
		return null
	return gs.call("get_cycle_state")
