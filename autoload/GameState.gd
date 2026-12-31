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
	var bus: Node = EventBus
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
