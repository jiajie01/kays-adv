extends SceneTree

## P0 wiring + P1 feedback/preview integration self-test:
## 1) Save/session snapshot + UI save/load entry + battle screen-switch preservation
## 2) Hitstop (frozen float tweens + overlay flash) -> batched shake & release, restore origin
## 3) Real signal-chain AT hover preview (button mouse_entered -> cell mouse_entered -> AT tags & AoE)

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


func _clean_save_files() -> void:
	var base := ProjectSettings.globalize_path("user://")
	for rel in ["save_slot_1.tres", "save_slot_1.corrupt.bak", "save_slot_1.session.json"]:
		if FileAccess.file_exists(base + rel):
			DirAccess.remove_absolute(base + rel)


func _find_button_by_name(node: Node, btn_name: String) -> Button:
	if node is Button and node.name == btn_name:
		return node
	for ch in node.get_children():
		var found := _find_button_by_name(ch, btn_name)
		if found != null:
			return found
	return null


func _check_buttons_in_viewport(screen: Control, label: String) -> void:
	var stack: Array[Node] = [screen]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and n.visible:
			var r := (n as Button).get_global_rect()
			_assert_true(r.end.x <= 1280.5 and r.end.y <= 720.5, "%s button '%s' fits viewport" % [label, (n as Button).text])
		for ch in n.get_children():
			stack.append(ch)


func _run_tests() -> void:
	_clean_save_files()
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"town")
	await process_frame

	var sm: Node = root.get_node_or_null("SaveManager")
	var gs: Node = root.get_node_or_null("GameState")
	var bus: Node = root.get_node_or_null("EventBus")
	var session: GameSession = main.get("session")
	var screens: Dictionary = main.get("screens")
	var town: Control = screens[&"town"]
	var dungeon: Control = screens[&"dungeon"]

	# ---- 1. Save / load wiring ----
	var save_btn := _find_button_by_name(town, "SaveButton")
	var load_btn := _find_button_by_name(town, "LoadButton")
	_assert_true(save_btn != null, "TownHub exposes SaveButton")
	_assert_true(load_btn != null, "TownHub exposes LoadButton")
	_assert_true(_find_button_by_name(dungeon, "SaveButton") != null, "DungeonMap exposes SaveButton")
	if load_btn != null:
		_assert_true(load_btn.disabled, "LoadButton disabled before any save exists")
	_assert_true(not bool(main.call("load_progress")), "load_progress returns false when no save exists")
	_check_buttons_in_viewport(town, "town")
	_check_buttons_in_viewport(dungeon, "dungeon")

	town.call("_on_accept_quest", &"bounty_goblin_chief")
	GameStateAdvanceDay(gs)
	var st: CycleStateData = gs.call("get_cycle_state")
	st.gold = 555
	session.roster[0]["hp"] = 37
	session.roster[0]["cp"] = 45
	session.roster[0]["stress"] = 12
	session.light_system.light = 40
	session.light_system.supplies = 3
	session.light_system.torch_lit = true
	session.current_node = 2
	session.battles_won = 4
	town.call("refresh")

	save_btn.pressed.emit()
	await process_frame
	_assert_true(sm.has_method("has_save") and bool(sm.call("has_save")), "SaveButton saves main slot")
	var session_path := str(sm.call("session_snapshot_path"))
	_assert_true(FileAccess.file_exists(session_path), "session sidecar file created on save")
	if load_btn != null:
		_assert_true(not load_btn.disabled, "LoadButton enabled after saving")

	# Mutate state afterwards, then load via LoadButton signal.
	st.gold = 99
	session.roster[0]["hp"] = 10
	session.roster[0]["cp"] = 0
	session.light_system.light = 5
	session.current_node = -1
	town.call("refresh")
	load_btn.pressed.emit()
	await process_frame
	var st_after: CycleStateData = gs.call("get_cycle_state")
	_assert_eq(int(st_after.gold), 555, "load restores gold from save")
	_assert_eq(int(st_after.current_day), 2, "load restores current_day")
	_assert_true(st_after.quest_states.has("bounty_goblin_chief"), "load restores accepted quest state")
	_assert_eq(int(session.roster[0]["hp"]), 37, "load restores roster HP into session")
	_assert_eq(int(session.roster[0]["cp"]), 45, "load restores roster CP into session")
	_assert_eq(int(session.roster[0]["stress"]), 12, "load restores roster stress into session")
	_assert_eq(int(session.light_system.light), 40, "load restores dungeon light")
	_assert_eq(int(session.light_system.supplies), 3, "load restores supplies")
	_assert_eq(bool(session.light_system.torch_lit), true, "load restores torch flag")
	_assert_eq(int(session.current_node), 2, "load restores dungeon node progress")
	_assert_eq(int(session.battles_won), 4, "load restores battles_won")
	_assert_eq(StringName(main.get("current_screen_id")), &"town", "load returns to town screen")
	_assert_true(str((town.get("_gold_pill") as Label).text).contains("555"), "TownHub gold pill reflects restored gold")
	_check_buttons_in_viewport(town, "town after load")

	# Corrupt sidecar: main state still loads, session values preserved.
	var sf := FileAccess.open(session_path, FileAccess.WRITE)
	sf.store_string("{corrupt json")
	sf.close()
	st.gold = 777
	session.roster[0]["hp"] = 88
	var sidecar_ok: bool = main.call("load_progress")
	_assert_true(sidecar_ok, "load succeeds even when sidecar is corrupt")
	_assert_eq(int((gs.call("get_cycle_state") as CycleStateData).gold), 555, "corrupt sidecar still restores main state")
	_assert_eq(int(session.roster[0]["hp"]), 88, "corrupt sidecar leaves session roster untouched")

	# SaveManager header pre-check quarantines junk text without engine Parse Error.
	var junk := FileAccess.open(str(sm.get("SAVE_PATH")), FileAccess.WRITE)
	junk.store_string("not a valid godot resource\n")
	junk.close()
	var junk_res: Dictionary = sm.call("load_game")
	_assert_eq(bool(junk_res["ok"]), false, "pre-check rejects non-.tres text")
	_assert_eq(StringName(junk_res["reason"]), &"unreadable_resource", "pre-check reason matches unreadable_resource")
	_assert_true(not bool(sm.call("has_save")), "pre-check quarantines junk save out of slot")
	_clean_save_files()

	# ---- 2. Scene wiring: in-progress battle survives screen switch, ended battle resets ----
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = screens[&"battle"]
	_assert_eq(StringName(battle.get("active_actor")), &"hero_2", "battle starts with faster tide sorceress active in duo party")
	battle.set("skills", [(battle.get("_skill_catalog") as Dictionary)[&"piercing_lunge"] as Dictionary, {}, {}])
	battle.call("_refresh_ui")
	var unit_states: Dictionary = battle.get("unit_states")
	unit_states[&"enemy_1"]["hp"] = int(unit_states[&"enemy_1"]["hp"]) - 9
	var preserved_hp := int(unit_states[&"enemy_1"]["hp"])
	main.call("show_screen", &"camp")
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	_assert_eq(int((battle.get("unit_states") as Dictionary)[&"enemy_1"]["hp"]), preserved_hp, "mid-battle screen switch preserves enemy HP")
	_assert_true(bool(session.get("battle_session_active")), "battle_session_active stays true for ongoing fight")

	# Trigger damage event via EventBus -> hitstop freezes float tween, then batch shake.
	var pos_before: Vector2 = battle.position
	var hitstop_before: int = int(battle.get("_hitstop_count"))
	bus.emit_signal("combat_event", {"type": &"damage", "unit_id": &"enemy_1", "amount": 13, "hp": preserved_hp, "fx_cell": Vector2i(5, 0)})
	# The combat_event handler is synchronous: assert hitstop count / window /
	# flash overlay immediately. Awaiting frames first makes these flaky on slow
	# or loaded machines, where a few frames can outlast the hitstop duration.
	_assert_eq(int(battle.get("_hitstop_count")), hitstop_before + 1, "combat_event increments hitstop count")
	_assert_true(bool(battle.get("_hitstop_active")), "hitstop window is active right after damage event")
	_assert_true((battle.get("_flash_overlays") as Dictionary).has(Vector2i(5, 0)), "hitstop shows target flash overlay on struck tile")
	await process_frame
	var fx_layer: Control = battle.get("_fx_layer")
	var dmg_label: Label = null
	for child in fx_layer.get_children():
		if child is Label and child.text == "-13":
			dmg_label = child
	_assert_true(dmg_label != null, "damage float label spawned on _fx_layer")
	var fx_layer_rect: Rect2 = fx_layer.get_global_rect()
	var battle_rect: Rect2 = battle.get_global_rect()
	_assert_true(fx_layer_rect.size.is_equal_approx(battle_rect.size), "_fx_layer covers full battle screen (anchors applied)")
	var label_pos_frozen := Vector2.ZERO
	if dmg_label != null:
		label_pos_frozen = dmg_label.position
		await process_frame
		await process_frame
		_assert_eq(dmg_label.position, label_pos_frozen, "float text position stays frozen during hitstop window")

	# After hitstop window: flash released, tweens resume, position returns after shake.
	await create_timer(0.09).timeout
	_assert_true(not bool(battle.get("_hitstop_active")), "hitstop ends after its duration")
	_assert_eq((battle.get("_flash_overlays") as Dictionary).size(), 0, "target flash overlay cleared after hitstop")
	await create_timer(0.32).timeout
	_assert_true(battle.position.is_equal_approx(pos_before), "screen shake restores original position (not hardcoded zero)")
	_assert_true(not bool(battle.get("_shake_running")), "shake state flag cleared after animation")

	# INTERRUPT! banner is horizontally centered via symmetric offsets.
	bus.emit_signal("combat_event", {"type": &"cast_interrupted", "unit_id": &"enemy_1", "fx_cell": Vector2i(5, 0)})
	await process_frame
	var banner_ok := false
	for child in fx_layer.get_children():
		if child is Label and child.text == "INTERRUPT!":
			if absf(child.offset_left + 150.0) < 0.01 and absf(child.offset_right - 150.0) < 0.01:
				banner_ok = true
	_assert_true(banner_ok, "INTERRUPT! banner uses symmetric centering offsets")

	battle.call("reset_battle")
	await process_frame
	_assert_eq(battle.get("_fx_layer").get_child_count(), 0, "reset_battle clears leftover FX nodes")

	# Retreat ends battle session; next show_screen starts fresh battle.
	battle.call("_on_retreat")
	await process_frame
	_assert_true(not bool(session.get("battle_session_active")), "retreat clears battle_session_active")
	main.call("show_screen", &"battle")
	await process_frame
	battle = screens[&"battle"]
	unit_states = battle.get("unit_states")
	_assert_eq(int(unit_states[&"enemy_1"]["hp"]), 24, "new battle after retreat starts with full enemy HP")
	_assert_true(not bool(battle.get("finished")), "new battle after retreat is not finished")

	# ---- 3. AT hover preview integration through real control signals ----
	(battle.get("unit_states") as Dictionary)[battle.get("active_actor")]["cp"] = 100
	battle.call("_refresh_ui")
	var skill_buttons: Array = battle.get("_skill_buttons")
	var skill_btn0: Button = skill_buttons[0]
	_assert_true(skill_btn0 != null, "skill slot 0 button exists")
	skill_btn0.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(int(battle.get("_hovered_skill_index")), 0, "button mouse_entered drives _on_skill_hover")
	_assert_true(str(battle.get("_preview_label").text).contains("技能预览"), "hovering skill without cell shows coordinated skill preview hint")

	var target_view: Button = (battle.get("_cell_views") as Dictionary)[Vector2i(5, 1)]
	target_view.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(battle.get("_hovered_cell"), Vector2i(5, 1), "UnitView mouse_entered chain updates _hovered_cell")
	_assert_eq(battle.get("_preview_aoe_cells"), _expected_line_cells(battle, Vector2i(5, 1)), "cell hover computes AoE for hovered skill")
	_assert_true(str(target_view.text).contains("◎"), "hovered skill applies AoE ring marker to cell view")
	_assert_true(str(battle.get("_preview_label").text).contains("范围预览"), "cell hover replaces hint with range preview")
	# piercing_lunge has AT delay on affected cells: AT tags computed for affected cells.
	var tags: Dictionary = battle.get("_hover_at_tags")
	_assert_true(tags.size() > 0, "cell+skill hover produces AT preview tags")

	# Switching selection while hovering another skill keeps hover priority and clears cleanly on unhover.
	target_view.emit_signal("mouse_exited")
	skill_btn0.emit_signal("mouse_exited")
	await process_frame
	_assert_eq(str(battle.get("_preview_label").text), "", "mouse_exited signals clear preview label")
	_assert_eq((battle.get("_hover_at_tags") as Dictionary).size(), 0, "mouse_exited signals clear AT hover tags")

	# Leaving battle screen clears hover state even without mouse_exited, but keeps battle state.
	skill_btn0.emit_signal("mouse_entered")
	target_view.emit_signal("mouse_entered")
	await process_frame
	main.call("show_screen", &"town")
	await process_frame
	_assert_eq(int(battle.get("_hovered_skill_index")), -99, "hiding battle screen resets hovered skill index")
	_assert_eq(battle.get("_hovered_cell"), Vector2i(-1, -1), "hiding battle screen resets hovered cell")
	_assert_eq((battle.get("_hover_at_tags") as Dictionary).size(), 0, "hiding battle screen clears AT hover tags")

	# Core combat math files untouched check: resolver/atqueue still produce baseline order.
	_assert_eq((battle.get("at_queue") as ATQueue).preview_order(4).size(), 4, "live AT queue preview_order intact")

	# ---- V3-02 (O-02 real-machine findings): disabled-button HoverCatcher + sticky grid skill preview + suspend UI ----
	battle.call("_on_visibility_changed")
	main.call("show_screen", &"battle")
	await process_frame
	battle = screens[&"battle"]
	var actor_id: StringName = battle.get("active_actor")
	(battle.get("unit_states") as Dictionary)[actor_id]["cp"] = 0
	battle.call("_refresh_ui")
	await process_frame
	var low_btn: Button = (battle.get("_skill_buttons") as Array)[0]
	_assert_true(low_btn.disabled, "V3-02 skill button disabled when CP insufficient")
	var catcher: Control = low_btn.get_node_or_null("HoverCatcher") as Control
	_assert_true(catcher != null, "V3-02 disabled skill button has HoverCatcher child")
	_assert_true(catcher != null and catcher.mouse_filter == Control.MOUSE_FILTER_PASS, "V3-02 HoverCatcher passes clicks to enabled button")
	catcher.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(int(battle.get("_hovered_skill_index")), 0, "V3-02 HoverCatcher mouse_entered drives skill hover on disabled button")
	_assert_true(str(battle.get("_preview_label").text).contains("无 AT 变化预览"), "V3-02 CP-insufficient skill button hover explicitly shows no-AT-change hint")
	# Move cursor from button onto target grid cell without clicking: preview must stay on skill 0.
	low_btn.emit_signal("mouse_exited")
	var tv2: Button = (battle.get("_cell_views") as Dictionary)[Vector2i(5, 1)]
	tv2.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(int(battle.call("_current_preview_skill_index")), 0, "V3-02 sticky skill preview survives moving from skill button to target cell")
	_assert_true(str(battle.get("_preview_label").text).contains("CP 不足") and str(battle.get("_preview_label").text).contains("无 AT 变化预览"), "V3-02 target cell hover shows CP-shortfall no-AT-change message")
	_assert_eq((battle.get("_hover_at_tags") as Dictionary).size(), 0, "V3-02 CP-insufficient target hover emits no AT tags")
	tv2.emit_signal("mouse_exited")
	(battle.get("unit_states") as Dictionary)[actor_id]["cp"] = 60
	battle.call("_refresh_ui")

	# Suspend/resume UI buttons preserve battle_session_active and board state.
	var enemy_hp_snap := int((battle.get("unit_states") as Dictionary)[&"enemy_1"]["hp"])
	battle.call("_on_suspend_battle")
	await process_frame
	_assert_true(bool(session.get("battle_session_active")), "V3-02 suspend keeps battle_session_active true")
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "V3-02 suspend navigates to dungeon map")
	var dmap: Control = (main.get("screens") as Dictionary)[&"dungeon"]
	var cont_btn: Button = dmap.get("_continue_battle_button")
	_assert_true(cont_btn != null and not cont_btn.disabled, "V3-02 DungeonMap ContinueBattleButton enabled during suspended battle")
	var dmap_load: Button = dmap.get("_load_button")
	_assert_true(dmap_load != null and dmap_load.name == "LoadButton", "V3-02 DungeonMap has LoadButton entry")
	main.call("show_screen", &"town")
	await process_frame
	var town_view: Control = (main.get("screens") as Dictionary)[&"town"]
	_assert_eq((town_view.get("_resume_button") as Button).text, "继续战斗", "V3-02 TownHub resume button reads 继续战斗 while battle active")
	town_view.call("_on_resume_explore")
	await process_frame
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "V3-02 TownHub resume returns to battle")
	_assert_eq(int((battle.get("unit_states") as Dictionary)[&"enemy_1"]["hp"]), enemy_hp_snap, "V3-02 resumed battle preserves enemy HP")
	battle.call("_on_retreat")
	await process_frame
	main.call("show_screen", &"dungeon")
	await process_frame
	_assert_true(cont_btn.disabled, "V3-02 DungeonMap ContinueBattleButton disabled after retreat ends battle")

	_clean_save_files()
	print("=== P0 Wiring + Feedback Integration Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func GameStateAdvanceDay(gs: Node) -> void:
	gs.call("advance_days", 1)


func _expected_line_cells(battle: Control, target_cell: Vector2i) -> Array[Vector2i]:
	var board: GridBoard = battle.get("board")
	var origin := board.get_unit_cell(battle.get("active_actor"))
	var spec: Dictionary = battle.call("_spec_for_slot", battle.call("_current_preview_skill_index"))
	var out: Array[Vector2i] = []
	for entry in board.get_aoe_cells(origin, target_cell, spec.get("shape", &"single"), int(spec.get("radius", 1)), CombatResolver.get_facing(battle.get("unit_states")[battle.get("active_actor")])):
		out.append(entry["cell"])
	return out
