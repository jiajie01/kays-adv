extends Node

func start_next_cycle() -> CycleStateData:
	var gs: Node = GameState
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
	# V4-10 (O-05): partial legacy progress is Meta and carries over between cycles.
	next_cycle.legacy_progress = clampi(int(current.legacy_progress), 0, FacilitySystem.LEGACY_REP_PER_TOKEN - 1)
	next_cycle.carried_item_ids = current.carried_item_ids.duplicate()
	next_cycle.protagonist_job_id = current.protagonist_job_id
	next_cycle.unlocked_talents = current.unlocked_talents.duplicate()
	next_cycle.talent_points = current.talent_points
	JobTalentSystem.grant_for_new_cycle(next_cycle)

	next_cycle.current_day = 1
	next_cycle.doom_day_limit = current.doom_day_limit
	next_cycle.gold = 200
	next_cycle.reputation = 0
	next_cycle.world_flags = []
	next_cycle.roster_runtime = {}
	next_cycle.quest_states = {}

	if gs.has_method("set_cycle_state"):
		gs.call("set_cycle_state", next_cycle)

	var bus: Node = EventBus
	if bus != null and bus.has_signal("cycle_started"):
		bus.emit_signal("cycle_started", next_cycle.cycle_number)

	return next_cycle
