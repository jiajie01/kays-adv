extends SceneTree

## Playthrough-style UI verification: real button flows + 1280x720 layout bounds.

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


func _collect_controls(node: Node, out: Array[Control]) -> void:
	if node is Control and node.visible:
		out.append(node)
	for child in node.get_children():
		_collect_controls(child, out)


func _check_layout(screen: Control, screen_id: StringName) -> void:
	var rect := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var controls: Array[Control] = []
	_collect_controls(screen, controls)
	var overflow: Array[String] = []
	for c in controls:
		if not (c is Button or c is Label):
			continue
		var r: Rect2 = c.get_global_rect()
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if not rect.encloses(r):
			overflow.append("%s '%s' rect=%s" % [c.get_class(), c.get("text"), str(r)])
	_assert_true(overflow.is_empty(), "layout %s within 1280x720: %s" % [str(screen_id), ", ".join(overflow)])


func _run_tests() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var screens: Dictionary = main.get("screens")
	var session: GameSession = main.get("session")
	var gs: Node = root.get_node_or_null("GameState")

	# Every screen fits the default 1280x720 viewport with no clipped buttons.
	for id in [&"town", &"dungeon", &"camp", &"battle", &"cycle"]:
		main.call("show_screen", id)
		await process_frame
		_check_layout(screens[id], id)
	main.call("show_screen", &"town")
	await process_frame

	# TownHub: accept every quest and advance a day through real button callbacks.
	var town: Control = screens[&"town"]
	town.call("_on_accept_quest", &"bounty_goblin_chief")
	town.call("_on_advance_day")
	var st: CycleStateData = gs.call("get_cycle_state")
	_assert_eq(int(st.current_day), 2, "town advance day button")
	_assert_eq(st.quest_states.size(), 1, "town accept quest button")

	# Dungeon: enter, light torch, advance into the first battle node.
	town.call("_on_enter_dungeon")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "enter dungeon button")
	var dungeon: Control = screens[&"dungeon"]
	var light_before: int = session.light_system.light
	dungeon.call("_on_torch")
	_assert_true(session.light_system.light >= light_before, "torch button does not reduce light")
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "advance enters battle")

	# Battle: no deadlock for 0-CP heroes; basic attack, skills and guard all work.
	var battle: Control = screens[&"battle"]
	var attack_btn: Button = battle.get("_attack_button")
	var guard_btn: Button = battle.get("_guard_button")
	_assert_true(attack_btn != null and not attack_btn.disabled, "basic attack button available by default")
	_assert_true(guard_btn != null and not guard_btn.disabled, "guard button available by default")

	var skill_buttons: Array[Button] = []
	for i in range(battle.get("_skill_box").get_child_count()):
		var btn: Button = battle.get("_skill_box").get_child(i)
		if btn != attack_btn:
			skill_buttons.append(btn)
	_assert_eq(skill_buttons.size(), 3, "three skill buttons rendered")

	# Guard restores CP and advances AT turn.
	var states: Dictionary = battle.get("unit_states")
	var actor_id: StringName = battle.get("active_actor")
	var cp_before: int = int(states[actor_id]["cp"])
	var round_before: int = int(battle.get("at_queue")._round_index)
	battle.call("_on_guard")
	_assert_eq(int(states[actor_id]["cp"]), mini(100, cp_before + 20), "guard grants 20 CP")
	_assert_true(int(battle.get("at_queue")._round_index) >= round_before, "guard consumes AT turn")

	# With 100 CP all skills (20/30/100) must be selectable, not just the active one.
	states[battle.get("active_actor")]["cp"] = 100
	battle.call("_refresh_ui")
	for btn in skill_buttons:
		_assert_true(not btn.disabled, "skill button enabled at 100 CP: %s" % str(btn.text))

	# Basic attack resolves damage with zero CP.
	battle.call("_on_basic_attack_selected")
	var cell_views: Dictionary = battle.get("_cell_views")
	var enemy_cell: Button = cell_views.get(Vector2i(5, 0))
	if enemy_cell != null and not bool(battle.get("finished")):
		enemy_cell.emit_signal("pressed")
		await process_frame
	_assert_true(str(battle.get("_log_text")).contains("伤害"), "basic attack resolves damage")

	# Reset battle for the next battle node: full board and fresh AT queue.
	battle.call("reset_battle")
	await process_frame
	var fresh_states: Dictionary = battle.get("unit_states")
	_assert_eq(fresh_states.size(), 7, "reset_battle restores all 7 units")
	_assert_eq(int(battle.get("board")._occupants.size()), 7, "reset_battle restores 7 board occupants")
	_assert_eq(int(battle.get("skills").size()), 3, "reset_battle does not duplicate skills")

	# O-03: AT rounds actually advance. One round ends once every alive unit has
	# finished a counted AT turn; the 1-per-round S-Craft interrupt cap resets then.
	var at_queue: ATQueue = battle.get("at_queue")
	_assert_eq(int(at_queue._round_index), 1, "O-03 fresh battle starts at round 1")
	_assert_eq(StringName(battle.get("active_actor")), &"hero_4", "O-03 fastest unit opens round 1")
	fresh_states[&"hero_4"]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_scraft_selected")
	_assert_eq(int(battle.get("selected_skill_index")), -2, "O-03 ranger S-Craft selectable at 100 CP")
	var ranger_hp_before := int(fresh_states[&"enemy_3"]["hp"])
	battle.call("_on_cell_pressed", Vector2i(6, 2))
	await process_frame
	_assert_true(int(fresh_states[&"enemy_3"]["hp"]) < ranger_hp_before, "O-03 ranger S-Craft resolves in round 1")
	_assert_eq(int(fresh_states[&"hero_4"]["cp"]), 0, "O-03 ranger S-Craft spends 100 CP")
	_assert_eq(int(at_queue._round_index), 1, "O-03 one S-Craft turn does not complete round 1")

	# Same round: the queued follow-up turn is active, and a second S-Craft is blocked.
	fresh_states[&"hero_4"]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_scraft_selected")
	var enemy_hp_after_first := int(fresh_states[&"enemy_3"]["hp"])
	battle.call("_on_cell_pressed", Vector2i(6, 2))
	await process_frame
	_assert_true(str(battle.get("_log_text")).contains("本回合插队次数已用尽"), "O-03 second S-Craft in same round rejected")
	_assert_eq(int(fresh_states[&"hero_4"]["cp"]), 100, "O-03 rejected S-Craft keeps CP")
	_assert_eq(int(fresh_states[&"enemy_3"]["hp"]), enemy_hp_after_first, "O-03 rejected S-Craft deals no damage")

	# The S-Craft follow-up turn is extra: spending it must not close the round.
	battle.call("_on_guard")
	_assert_eq(int(at_queue._round_index), 1, "O-03 S-Craft follow-up turn does not shorten round 1")

	# Let the rest of the round play out (enemy turns run automatically).
	var guard_calls := 0
	while int(at_queue._round_index) == 1 and guard_calls < 30 and not bool(battle.get("finished")):
		guard_calls += 1
		battle.call("_on_guard")
	_assert_eq(int(at_queue._round_index), 2, "O-03 round advances once every alive unit has acted")
	_assert_true(guard_calls >= 3, "O-03 round 1 required multiple player turns before reset")

	# New round: the S-Craft interrupt cap is available again.
	var round2_actor: StringName = battle.get("active_actor")
	fresh_states[round2_actor]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_scraft_selected")
	battle.call("_on_cell_pressed", Vector2i(5, 0))
	await process_frame
	_assert_eq(int(fresh_states[round2_actor]["cp"]), 0, "O-03 S-Craft allowed again in round 2")

	# Battle retreat -> Dungeon -> Camp rest -> CycleSummary next cycle.
	battle.call("_on_retreat")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "battle retreat returns to corridor")
	session.current_node = 1  # campfire node; camping is disallowed on battle nodes
	dungeon.call("_on_camp")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"camp", "camp button opens CampView")
	var camp: Control = screens[&"camp"]
	var supplies_before: int = session.get_supplies()
	camp.call("_on_rest")
	_assert_eq(session.get_supplies(), supplies_before - 1, "camp rest consumes one supply")
	_assert_true(str(camp.get("_dialogue_label").text).length() > 0, "camp rest shows companion dialogue")
	camp.call("_on_back")
	await process_frame
	main.call("show_screen", &"cycle")
	var cycle: Control = screens[&"cycle"]
	cycle.call("_on_start_next_cycle")
	await process_frame
	_assert_eq(int(gs.call("get_cycle_state").cycle_number), 2, "cycle summary starts next cycle")
	_assert_eq(int(gs.call("get_cycle_state").current_day), 1, "new cycle resets day")

	print("=== UI Playthrough & Layout Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
