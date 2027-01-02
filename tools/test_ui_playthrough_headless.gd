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
	for id in [&"town", &"dungeon", &"camp", &"battle", &"cycle", &"job"]:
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

	# Dungeon: enter and advance into the first battle node (V4-37 removes torch action).
	town.call("_on_enter_dungeon")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "enter dungeon button")
	var dungeon: Control = screens[&"dungeon"]
	_assert_true(not dungeon.has_method("_on_torch"), "V4-37 dungeon screen has no torch action")
	var light_before: int = session.light_system.light
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "advance enters battle")
	_assert_eq(session.light_system.light, light_before, "V4-37 advancing into battle does not drain torch light")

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
	_assert_true(int(states[actor_id]["cp"]) > cp_before and str(battle.get("_log_text")).contains("防御蓄力"), "guard grants CP (solo guard is followed immediately by enemy turns)")
	_assert_true(int(battle.get("at_queue")._round_index) >= round_before, "guard consumes AT turn")

	# With 100 CP all skills (20/30/100) must be selectable, not just the active one.
	states[battle.get("active_actor")]["cp"] = 100
	battle.call("_refresh_ui")
	for btn in skill_buttons:
		_assert_true(not btn.disabled, "skill button enabled at 100 CP: %s" % str(btn.text))

	# Basic attack resolves damage with zero CP.
	states[&"hero_1"]["hp"] = int(states[&"hero_1"]["max_hp"])
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	battle.call("_on_basic_attack_selected")
	var cell_views: Dictionary = battle.get("_cell_views")
	var enemy_cell: Button = cell_views.get(Vector2i(5, 0))
	if enemy_cell != null and not bool(battle.get("finished")):
		enemy_cell.emit_signal("pressed")
		await process_frame
	_assert_true(str(battle.get("_log_text")).contains("伤害"), "basic attack resolves damage")

	# Reset battle for the next battle node: full board and fresh AT queue.
	session.roster[0]["hp"] = int(session.roster[0]["max_hp"])
	battle.call("reset_battle")
	await process_frame
	var fresh_states: Dictionary = battle.get("unit_states")
	_assert_eq(fresh_states.size(), 5, "reset_battle restores all 5 units (Kai + 溟月 + 3 enemies)")
	_assert_eq(int(battle.get("board")._occupants.size()), 5, "reset_battle restores 5 board occupants")
	_assert_eq(int(battle.get("skills").size()), 3, "reset_battle does not duplicate skills")

	# O-03: AT rounds actually advance. One round ends once every alive unit has
	# finished a counted AT turn; the 1-per-round S-Craft interrupt cap resets then.
	var at_queue: ATQueue = battle.get("at_queue")
	_assert_eq(int(at_queue._round_index), 1, "O-03 fresh battle starts at round 1")
	_assert_eq(StringName(battle.get("active_actor")), &"hero_2", "O-03 faster tide sorceress opens round 1 in duo party")
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	fresh_states[&"hero_1"]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_scraft_selected")
	_assert_eq(int(battle.get("selected_skill_index")), -2, "O-03 ranger S-Craft selectable at 100 CP")
	var ranger_hp_before := int(fresh_states[&"enemy_3"]["hp"])
	battle.call("_on_cell_pressed", Vector2i(6, 2))
	await process_frame
	_assert_true(int(fresh_states[&"enemy_3"]["hp"]) < ranger_hp_before, "O-03 ranger S-Craft resolves in round 1")
	_assert_eq(int(fresh_states[&"hero_1"]["cp"]), 0, "O-03 Kai S-Craft spends 100 CP")
	_assert_eq(int(at_queue._round_index), 1, "O-03 one S-Craft turn does not complete round 1")

	# Same round: second S-Craft attempt is blocked by the per-round interrupt cap.
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	fresh_states[&"hero_1"]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_scraft_selected")
	var enemy_hp_after_first := int(fresh_states[&"enemy_3"]["hp"])
	battle.call("_on_cell_pressed", Vector2i(6, 2))
	await process_frame
	_assert_true(str(battle.get("_log_text")).contains("本回合插队次数已用尽"), "O-03 second S-Craft in same round rejected")
	_assert_eq(int(fresh_states[&"hero_1"]["cp"]), 100, "O-03 rejected S-Craft keeps CP")
	_assert_eq(int(fresh_states[&"enemy_3"]["hp"]), enemy_hp_after_first, "O-03 rejected S-Craft deals no damage")

	# Fresh battle for clean duo round-advance check (enemy turns chain synchronously).
	session.roster[0]["hp"] = int(session.roster[0]["max_hp"])
	session.roster[1]["hp"] = int(session.roster[1]["max_hp"])
	battle.call("reset_battle")
	await process_frame
	fresh_states = battle.get("unit_states")
	at_queue = battle.get("at_queue")
	var guard_calls := 0
	while int(at_queue._round_index) == 1 and guard_calls < 20 and not bool(battle.get("finished")):
		guard_calls += 1
		var loop_actor := StringName(battle.get("active_actor"))
		if not bool(fresh_states.get(loop_actor, {}).get("is_player", false)):
			break
		fresh_states[loop_actor]["hp"] = int(fresh_states[loop_actor]["max_hp"])
		battle.call("_sync_skills_for_actor")
		battle.call("_on_guard")
		await process_frame
	_assert_eq(int(at_queue._round_index), 2, "O-03 round advances once every alive unit has acted")
	_assert_true(guard_calls >= 1, "O-03 round 1 advanced after player guard turn(s)")

	# New round: the S-Craft interrupt cap is available again.
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	var round2_actor: StringName = &"hero_1"
	fresh_states[round2_actor]["hp"] = int(fresh_states[round2_actor]["max_hp"])
	fresh_states[round2_actor]["cp"] = 100
	battle.call("_refresh_ui")
	battle.call("_on_scraft_selected")
	battle.call("_on_cell_pressed", Vector2i(5, 0))
	await process_frame
	_assert_true(int(fresh_states[round2_actor]["cp"]) < 100, "O-03 S-Craft allowed again in round 2")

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

	await _test_job_talent_ui(main, session, gs)
	await _test_one_click_kill(main, session, gs)

	print("=== UI Playthrough & Layout Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _find_named(node: Node, target_name: String) -> Node:
	if node.name == target_name:
		return node
	for child in node.get_children():
		var hit := _find_named(child, target_name)
		if hit != null:
			return hit
	return null


func _test_job_talent_ui(main: Control, session: GameSession, gs: Node) -> void:
	main.call("show_screen", &"town")
	await process_frame
	var screens: Dictionary = main.get("screens")
	var town: Control = screens[&"town"]
	var job_entry_btn := _find_named(town, "JobTalentButton") as Button
	_assert_true(job_entry_btn != null and job_entry_btn.text == "转职·天赋", "JOB-UI town hub shows 转职·天赋 button")
	if job_entry_btn == null:
		return

	var st: CycleStateData = gs.call("get_cycle_state")
	var prev_job := st.protagonist_job_id
	var prev_pts := int(st.talent_points)
	var prev_tals := st.unlocked_talents.duplicate()

	job_entry_btn.emit_signal("pressed")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"job", "JOB-UI JobTalentButton navigates to job screen")
	var job_view: Control = screens[&"job"]
	await process_frame
	_check_layout(job_view, &"job")

	var mage_btn := _find_named(job_view, "JobButton_mage") as Button
	_assert_true(mage_btn != null and not mage_btn.disabled, "JOB-UI JobButton_mage enabled while warrior")
	if mage_btn != null:
		mage_btn.emit_signal("pressed")
		await process_frame
	_assert_eq(JobTalentSystem.get_job_id(st), &"mage", "JOB-UI clicking mage button changes Kai to mage")
	var hero0: Dictionary = session.roster[0]
	_assert_true(str(hero0["name"]) == "凯" and int(hero0["max_hp"]) == 36
		and StringName(str(hero0["s_craft_id"])) == &"kai_mage_celestial_nova_scraft",
		"JOB-UI mage switch updates roster stats and S-Craft while keeping name 凯")

	st.talent_points = maxi(int(st.talent_points), 4)
	job_view.call("refresh")
	await process_frame
	var tal_btn := _find_named(job_view, "TalentButton_tal_mag_atk") as Button
	_assert_true(tal_btn != null and not tal_btn.disabled, "JOB-UI TalentButton_tal_mag_atk enabled with points")
	# Batch2 art wiring: talent buttons softly load icons by talent id.
	if tal_btn != null:
		_assert_true(tal_btn.icon != null and tal_btn.icon is Texture2D,
			"JOB-UI talent button carries the batch2 icon texture (tal_mag_atk)")
		_assert_true(int(tal_btn.get_theme_constant("icon_max_width")) == 24,
			"JOB-UI talent icon is capped at icon_max_width 24")
	_assert_true(job_view.call("_talent_icon_for", &"tal_war_master") is Texture2D,
		"JOB-UI talent icon path resolves for an existing talent id")
	_assert_true(job_view.call("_talent_icon_for", &"tal_missing_placeholder") == null,
		"JOB-UI unknown talent id falls back to null icon")
	var pts_before := int(st.talent_points)
	if tal_btn != null:
		tal_btn.emit_signal("pressed")
		await process_frame
	_assert_true(st.unlocked_talents.has(&"tal_mag_atk") and int(st.talent_points) == pts_before - 1,
		"JOB-UI clicking talent button learns talent and deducts 1 point")
	_assert_eq(int(hero0["atk"]), 18, "JOB-UI learned mage atk talent updates live roster atk 15->18")
	_check_layout(job_view, &"job")

	var respec_btn := _find_named(job_view, "RespecButton") as Button
	_assert_true(respec_btn != null and not respec_btn.disabled, "JOB-UI respec button enabled after learning")
	if respec_btn != null:
		respec_btn.emit_signal("pressed")
		await process_frame
	_assert_true(st.unlocked_talents.is_empty() and int(st.talent_points) == pts_before,
		"JOB-UI respec button refunds points and clears unlocked talents")

	job_view.call("_on_select_job", &"archer")
	await process_frame
	_assert_true(JobTalentSystem.get_job_id(st) == &"archer" and StringName(str(hero0["job_id"])) == &"archer",
		"JOB-UI archer switch updates job_id on roster")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_1", &"archer"), "res://assets/battle/heroes/hero_1_archer.png",
		"JOB-UI archer job maps to archer sprite sheet")

	job_view.call("_on_back")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"town", "JOB-UI back button returns to town")

	# Restore previous protagonist job/points/talents so subsequent checks see a clean state.
	st.protagonist_job_id = prev_job
	st.talent_points = prev_pts
	st.unlocked_talents = prev_tals as Array[StringName]
	session.apply_job_talents(st, true)


## V4-49: the test-only "一键杀敌" button must settle a real victory through the
## regular path: every enemy dies and leaves the board, the battle ends with
## victory, the party survives, loot/quest hooks fire, the corridor shows up
## again, and the next battle can still start from a fresh board.
func _test_one_click_kill(main: Control, session: GameSession, gs: Node) -> void:
	main.call("show_screen", &"town")
	await process_frame
	var screens: Dictionary = main.get("screens")
	session.battle_session_active = false
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = screens[&"battle"]
	var kill_btn: Button = battle.get("_debug_kill_button")
	_assert_true(kill_btn != null, "V4-49 battle screen builds the one-click kill button")
	_assert_true(kill_btn != null and kill_btn.visible == OS.is_debug_build(),
		"V4-49 kill button visibility follows the debug-build flag")
	var states: Dictionary = battle.get("unit_states")
	var enemies: Array[StringName] = []
	for uid in states:
		if not bool(states[uid].get("is_player", false)) and int(states[uid].get("hp", 0)) > 0:
			enemies.append(uid)
	_assert_true(enemies.size() > 0, "V4-49 fresh battle starts with living enemies")
	var board: GridBoard = battle.get("board")
	var won_before := session.battles_won
	var gold_before := int(gs.call("get_cycle_state").gold)
	if kill_btn != null:
		kill_btn.emit_signal("pressed")
		await process_frame
	_assert_true(bool(battle.get("finished")), "V4-49 one-click kill finishes the battle")
	var result: Dictionary = battle.get("battle_result")
	_assert_true(bool(result.get("victory", false)), "V4-49 one-click kill settles as a victory")
	_assert_true(str(battle.get("_log_text")).contains("一键杀敌"), "V4-49 battle log records the kill-all shortcut")
	for uid in enemies:
		_assert_eq(int(states[uid].get("hp", 0)), 0, "V4-49 enemy %s hp drops to 0" % str(uid))
		_assert_true(board.get_unit_cell(uid).x < 0, "V4-49 enemy %s is removed from the board" % str(uid))
	_assert_true(board._occupants.size() < 5, "V4-49 board keeps only the surviving party")
	_assert_eq(session.battles_won, won_before + 1, "V4-49 victory runs the regular battle_ended settlement")
	_assert_true(int(gs.call("get_cycle_state").gold) > gold_before, "V4-49 victory pays out battle loot")
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "V4-49 one-click kill returns to the corridor")
	var party_alive := 0
	for hero in session.roster:
		if int(hero.get("hp", 0)) > 0:
			party_alive += 1
	_assert_true(party_alive == session.roster.size(), "V4-49 one-click kill leaves the whole party standing")
	# The shortcut must not destroy the battle screen: a new encounter still works.
	main.call("show_screen", &"battle")
	await process_frame
	_assert_true(not bool(battle.get("finished")), "V4-49 next battle starts fresh after the shortcut")
	_assert_eq(int((battle.get("unit_states") as Dictionary).size()), 5, "V4-49 fresh board restores all 5 units")
	# Clicking the shortcut twice in one battle is a no-op (finished guard).
	var gold_after_fresh := int(gs.call("get_cycle_state").gold)
	battle.call("_on_debug_kill_all")
	battle.call("_on_debug_kill_all")
	_assert_true(bool(battle.get("finished")), "V4-49 shortcut still settles the fresh battle")
	_assert_true(int(gs.call("get_cycle_state").gold) >= gold_after_fresh, "V4-49 repeated shortcut never lowers gold")
	main.call("show_screen", &"town")
	await process_frame
