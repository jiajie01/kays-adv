extends SceneTree

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _assert_true(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)


func _run_tests() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame

	_assert_eq(StringName(main.get("current_screen_id")), &"town", "boots on TownHub")
	var screens: Dictionary = main.get("screens")
	_assert_eq(screens.size(), 6, "all six screens instantiated")

	for id in [&"dungeon", &"camp", &"battle", &"cycle", &"job", &"town"]:
		main.call("show_screen", id)
		await process_frame
		_assert_eq(StringName(main.get("current_screen_id")), id, "screen switch %s" % str(id))

	var session: GameSession = main.get("session")
	_assert_eq(session.quest_templates.size(), 10, "ten quest templates registered")
	var gs: Node = root.get_node_or_null("GameState")
	var st: CycleStateData = gs.call("get_cycle_state")
	_assert_eq(st.quest_states.size(), 0, "no quests accepted by default")

	# Accept a quest via TownHub button path.
	var town: Control = screens[&"town"]
	town.call("_on_accept_quest", &"bounty_goblin_chief")
	_assert_eq(st.quest_states.size(), 1, "quest accepted into cycle state")

	# Step through the dungeon corridor and camp.
	var dungeon: Control = screens[&"dungeon"]
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "first battle node enters combat")

	var battle: Control = screens[&"battle"]
	_assert_eq(int(battle.get("board").width), 7, "battle board width")
	_assert_eq(int(battle.get("board").height), 3, "battle board height")
	_assert_true(battle.get("skills").size() == 3, "three skills loaded from tres")

	battle.call("_on_skill_selected", 0)
	var states: Dictionary = battle.get("unit_states")
	states[battle.get("active_actor")]["cp"] = 100
	var cell_views: Dictionary = battle.get("_cell_views")
	var enemy_cell: Button = cell_views.get(Vector2i(5, 0))
	if enemy_cell != null:
		enemy_cell.emit_signal("pressed")
		await process_frame
		_assert_true(str(battle.get("_log_text")).contains("伤害"), "battle action resolved damage")

	# Retreat from battle, then camp rest.
	battle.call("_on_retreat")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "retreat returns to corridor")

	session.current_node = 1
	main.call("show_screen", &"camp")
	var camp: Control = screens[&"camp"]
	var supplies_before: int = session.get_supplies()
	camp.call("_on_rest")
	_assert_eq(session.get_supplies(), supplies_before - 1, "camp consumes one supply")

	# Cycle reset isolation via CycleSummary.
	main.call("show_screen", &"cycle")
	var cycle: Control = screens[&"cycle"]
	cycle.call("_on_start_next_cycle")
	await process_frame
	_assert_eq(int(gs.call("get_cycle_state").cycle_number), 2, "next cycle started")
	_assert_eq(int(gs.call("get_cycle_state").current_day), 1, "day reset on new cycle")

	print("=== Scene Integration Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
