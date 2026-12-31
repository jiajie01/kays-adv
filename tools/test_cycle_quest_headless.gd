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

	var signal_counter := {"count": 0}
	var cb := func(_n: int) -> void:
		signal_counter["count"] = int(signal_counter["count"]) + 1
	bus.days_advanced.connect(cb)

	gs.call("advance_days", 2)
	bus.days_advanced.disconnect(cb)

	var rt: Dictionary = qm.call("get_quest_runtime", &"survey_ruins")
	_assert_eq(int(signal_counter["count"]), 1, "days_advanced emitted once per advance_days call")
	_assert_eq(int(rt.get("days_left", -1)), 8, "no double countdown tick")
