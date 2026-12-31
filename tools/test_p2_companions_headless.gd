extends SceneTree

## P2 T-19 self-test: 4 differentiated companions x (3 battle skills + 1 dedicated S-Craft).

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


func _catalog() -> Dictionary:
	var out: Dictionary = {}
	var dir := DirAccess.open("res://data/skills")
	if dir == null:
		return out
	for file in dir.get_files():
		if not file.ends_with(".tres"):
			continue
		var res: SkillData = load("res://data/skills/%s" % file)
		if res != null and res.id != &"":
			out[res.id] = res.to_spec()
	return out


func _load_companions() -> Array[CompanionData]:
	var out: Array[CompanionData] = []
	var dir := DirAccess.open("res://data/skills/companions")
	if dir == null:
		return out
	for file in dir.get_files():
		if not file.ends_with(".tres"):
			continue
		var res: CompanionData = load("res://data/skills/companions/%s" % file)
		if res != null:
			out.append(res)
	return out


func _make_lab() -> Dictionary:
	var board := GridBoard.new(7, 3)
	var at_queue := ATQueue.new()
	var unit_states := {
		&"hero": {"id": &"hero", "name": "测试英雄", "hp": 40, "max_hp": 40, "cp": 100, "stress": 0, "atk": 12, "speed": 12.0, "is_player": true},
		&"ally": {"id": &"ally", "name": "测试同伴", "hp": 30, "max_hp": 30, "cp": 0, "stress": 60, "atk": 8, "speed": 10.0, "is_player": true},
		&"enemy": {"id": &"enemy", "name": "测试敌人", "hp": 50, "max_hp": 50, "cp": 0, "stress": 0, "atk": 8, "speed": 10.0, "is_player": false},
	}
	board.place_unit(&"hero", Vector2i(0, 1))
	board.place_unit(&"ally", Vector2i(1, 1))
	board.place_unit(&"enemy", Vector2i(5, 1))
	at_queue.register_unit(&"hero", true, 12.0, 50.0)
	at_queue.register_unit(&"ally", true, 10.0, 20.0)
	at_queue.register_unit(&"enemy", false, 10.0, 50.0)
	return {
		"board": board,
		"at_queue": at_queue,
		"unit_states": unit_states,
		"resolver": CombatResolver.new(),
	}


func _has_event(events: Array[Dictionary], ev_type: StringName) -> bool:
	for ev in events:
		if StringName(str(ev.get("type", ""))) == ev_type:
			return true
	return false


func _tags_for(battle: Control, uid: StringName) -> Array:
	var raw: Dictionary = battle.get("_hover_at_tags")
	if not raw.has(uid):
		return []
	return raw[uid]


func _run_tests() -> void:
	var companions: Array[CompanionData] = _load_companions()
	var catalog: Dictionary = _catalog()
	_assert_eq(companions.size(), 4, "T-19 four companion .tres exported")
	_assert_eq(catalog.size(), 24, "T-19 full catalog has 24 entries (18 battle skills + 6 S-Crafts)")

	var roles: Dictionary = {}
	var all_skill_ids: Dictionary = {}
	var used_s_crafts: Dictionary = {}
	for c in companions:
		roles[c.role] = true
		_assert_eq(c.skill_ids.size(), 3, "T-19 %s has exactly 3 battle skills" % String(c.id))
		_assert_true(c.s_craft_id != &"", "T-19 %s has a dedicated S-Craft" % String(c.id))
		_assert_true(catalog.has(c.s_craft_id), "T-19 %s S-Craft %s exported" % [String(c.id), String(c.s_craft_id)])
		_assert_true(not used_s_crafts.has(c.s_craft_id), "T-19 %s S-Craft is exclusive to this companion" % String(c.id))
		used_s_crafts[c.s_craft_id] = true
		if catalog.has(c.s_craft_id):
			var sc: Dictionary = catalog[c.s_craft_id]
			_assert_eq(StringName(str(sc["kind"])), &"s_craft", "T-19 %s S-Craft kind is s_craft" % String(c.id))
			_assert_eq(int(sc["cp_cost"]), 100, "T-19 %s S-Craft costs 100 CP" % String(c.id))
			_assert_eq(int(sc["overload_stress"]), 12, "T-19 %s S-Craft carries 12 overload stress" % String(c.id))
			_assert_true(bool(sc["allow_interrupt_queue"]), "T-19 %s S-Craft can interrupt AT queue" % String(c.id))
			_assert_true(is_zero_approx(float(sc["cast_time_at"])), "T-19 %s S-Craft resolves without cast bar" % String(c.id))
			_assert_eq(StringName(str(sc["role_tag"])), c.role, "T-19 %s S-Craft role tag matches companion role" % String(c.id))
		var entry: Dictionary = c.to_roster_entry()
		_assert_eq(StringName(str(entry["id"])), c.id, "T-19 %s roster entry id" % String(c.id))
		_assert_eq(StringName(str(entry["s_craft_id"])), c.s_craft_id, "T-19 %s roster entry carries S-Craft" % String(c.id))
		_assert_true(bool(entry["is_player"]), "T-19 %s roster entry is player" % String(c.id))
		_assert_eq(int(entry["hp"]), int(entry["max_hp"]), "T-19 %s starts at full HP" % String(c.id))
		for sid in c.skill_ids:
			var key := StringName(sid)
			_assert_true(catalog.has(key), "T-19 %s references exported skill %s" % [String(c.id), sid])
			var spec: Dictionary = catalog[key]
			_assert_true(StringName(str(spec["role_tag"])) != &"", "T-19 %s skill %s has role tag" % [String(c.id), sid])
			_assert_true(StringName(str(spec["kind"])) != &"s_craft", "T-19 %s is a battle skill, not S-Craft" % sid)
			_assert_true(not all_skill_ids.has(key), "T-19 skill %s unique to one companion" % sid)
			all_skill_ids[key] = true
	_assert_eq(roles.size(), 4, "T-19 four distinct companion roles")
	_assert_eq(all_skill_ids.size(), 12, "T-19 twelve unique battle skills total")
	_assert_eq(used_s_crafts.size(), 4, "T-19 four unique companion S-Crafts")
	_assert_true(bool(catalog[&"dawn_judgment_scraft"].get("allow_interrupt_queue", false)), "T-19 雷恩 S-Craft keeps interrupt queue flag")

	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = main.get("screens")[&"battle"]
	var session: GameSession = main.get("session")
	_assert_eq(session.roster.size(), 4, "T-19 session roster loads 4 companions")
	var battle_catalog: Dictionary = battle.get("_skill_catalog")
	_assert_eq(battle_catalog.size(), 24, "T-19 battle scene loads full 24-skill catalog")

	# Verify each companion sees its own 3 exported skills, dedicated S-Craft and matching button labels.
	for hero in session.roster:
		battle.set("active_actor", hero["id"])
		battle.call("_sync_skills_for_actor")
		battle.call("_refresh_ui")
		var expected_ids: Array[String] = []
		for sid in hero["skill_ids"]:
			expected_ids.append(str(sid))
		var actual_ids: Array[String] = []
		for spec in (battle.get("skills") as Array[Dictionary]):
			actual_ids.append(str(spec["id"]))
		_assert_eq(actual_ids, expected_ids, "T-19 %s equips its own 3 skills" % String(hero["id"]))
		var box: HBoxContainer = battle.get("_skill_box")
		_assert_eq(box.get_child_count(), 4, "T-19 fixed basic attack + 3 skill slots for %s" % String(hero["id"]))
		var first_skill_name := str((battle.get("skills") as Array[Dictionary])[0]["name"])
		_assert_true(str((box.get_child(1) as Button).text).contains(first_skill_name), "T-19 skill slot shows %s name" % String(hero["id"]))
		var equipped_scraft: Dictionary = battle.get("s_craft")
		_assert_eq(StringName(str(equipped_scraft.get("id", ""))), StringName(str(hero["s_craft_id"])), "T-19 %s equips dedicated S-Craft" % String(hero["id"]))
		var scraft_btn: Button = battle.get("_scraft_button")
		_assert_true(scraft_btn != null and scraft_btn.text.contains(str(equipped_scraft.get("name", "@@"))), "T-19 S-Craft button names %s S-Craft" % String(hero["id"]))

	# ---- Role differentiation via pure CombatResolver ----
	var lab: Dictionary = _make_lab()
	var board: GridBoard = lab["board"]
	var at_queue: ATQueue = lab["at_queue"]
	var unit_states: Dictionary = lab["unit_states"]
	var resolver: CombatResolver = lab["resolver"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7

	# 1. Vanguard breaker: cross push + heavy AT delay.
	var at_before := float(at_queue.get_entry_snapshot(&"enemy")["at_progress"])
	var out1: Dictionary = resolver.resolve_action(&"hero", catalog[&"iron_wall_counter"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out1["ok"]), "T-19 breaker iron_wall_counter resolves")
	_assert_true(_has_event(out1["events"], &"displaced"), "T-19 breaker pushes target")
	_assert_true(float(at_queue.get_entry_snapshot(&"enemy")["at_progress"]) < at_before, "T-19 breaker applies heavy AT delay")

	# 2. Ranger displacement: pull >=2 interrupts casting target.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	at_queue.begin_cast(&"enemy", &"astral_nova_cast", Vector2i(1, 1), 40.0)
	var out2: Dictionary = resolver.resolve_action(&"hero", catalog[&"gale_hook_break"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(_has_event(out2["events"], &"cast_interrupted"), "T-19 ranger pull >=2 interrupts cast")
	_assert_eq(board.get_unit_cell(&"enemy"), Vector2i(3, 1), "T-19 ranger pulls enemy two tiles toward party")

	# 3. Arts caster: stress pressure amp.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	var out3: Dictionary = resolver.resolve_action(&"hero", catalog[&"lunar_stress_wave"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(int(unit_states[&"enemy"]["stress"]) >= 18, "T-19 arts caster amplifies target stress")

	# 4. Stress support: ally stress relief without damage.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	var out4: Dictionary = resolver.resolve_action(&"hero", catalog[&"calm_chant"], Vector2i(1, 1), board, at_queue, unit_states, rng)
	_assert_eq(int(unit_states[&"ally"]["stress"]), 35, "T-19 support calms ally stress by 25")
	_assert_eq(int(unit_states[&"ally"]["hp"]), 30, "T-19 support calm deals no damage")
	_assert_true(not _has_event(out4["events"], &"damage"), "T-19 support emits no damage event")

	# 5. Haste (negative delay_at): raises ally AT progress.
	var ally_at := float(at_queue.get_entry_snapshot(&"ally")["at_progress"])
	var out5: Dictionary = resolver.resolve_action(&"hero", catalog[&"mending_vow"], Vector2i(1, 1), board, at_queue, unit_states, rng)
	_assert_eq(int(unit_states[&"ally"]["stress"]), 20, "T-19 support vow lowers stress by 15")
	_assert_eq(int(float(at_queue.get_entry_snapshot(&"ally")["at_progress"]) - ally_at), 20, "T-19 support vow grants +20 AT haste")
	_assert_true(not _has_event(out5["events"], &"damage"), "T-19 support vow deals no damage")

	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	var ranger_at := float(at_queue.get_entry_snapshot(&"hero")["at_progress"])
	var out6: Dictionary = resolver.resolve_action(&"hero", catalog[&"swift_reposition"], Vector2i(0, 1), board, at_queue, unit_states, rng)
	_assert_eq(int(float(at_queue.get_entry_snapshot(&"hero")["at_progress"]) - ranger_at), 35, "T-19 ranger swift_reposition grants +35 AT haste")
	_assert_true(not _has_event(out6["events"], &"damage"), "T-19 ranger swift_reposition deals no damage")

	# ---- T-19 (second batch): 4 dedicated companion S-Crafts ----
	# 1) 雷恩 · 晓光断罪·S: cone stun + heavy delay, overload stress 12.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	at_queue.begin_cast(&"enemy", &"astral_nova_cast", Vector2i(1, 1), 40.0)
	var out_sc1: Dictionary = resolver.resolve_action(&"hero", catalog[&"dawn_judgment_scraft"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out_sc1["ok"]), "T-19 雷恩 S 技 resolves")
	_assert_true(_has_event(out_sc1["events"], &"cast_interrupted"), "T-19 雷恩 S 技 stuns and interrupts cast")
	_assert_true(int(unit_states[&"enemy"]["hp"]) < 50, "T-19 雷恩 S 技 deals heavy damage")
	_assert_eq(int(unit_states[&"enemy"]["stress"]), 28, "T-19 雷恩 S 技 applies 14 + 8 threat + 6 wall stress")
	_assert_eq(int(unit_states[&"hero"]["cp"]), 10, "T-19 雷恩 S 技 spends 100 CP then refunds +10 CP for interrupting")
	_assert_eq(int(unit_states[&"hero"]["stress"]), 12, "T-19 雷恩 S 技 adds 12 overload stress")

	# 2) 艾拉 · 星陨天罚·S: radius-2 diamond hits several enemies, stress pressure, no friendly fire.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	unit_states[&"enemy_b"] = {"id": &"enemy_b", "name": "测试敌人B", "hp": 50, "max_hp": 50, "cp": 0, "stress": 0, "atk": 8, "speed": 10.0, "is_player": false}
	board.place_unit(&"enemy_b", Vector2i(5, 0))
	at_queue.register_unit(&"enemy_b", false, 10.0, 50.0)
	var out_sc2: Dictionary = resolver.resolve_action(&"hero", catalog[&"starfall_judgment_scraft"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out_sc2["ok"]), "T-19 艾拉 S 技 resolves")
	_assert_true(int(unit_states[&"enemy"]["hp"]) < 50, "T-19 艾拉 S 技 hits primary target")
	_assert_true(int(unit_states[&"enemy_b"]["hp"]) < 50, "T-19 艾拉 S 技 hits second enemy in radius-2 diamond")
	_assert_true(int(unit_states[&"enemy"]["stress"]) >= 16, "T-19 艾拉 S 技 amplifies enemy stress")
	_assert_eq(int(unit_states[&"ally"]["hp"]), 30, "T-19 艾拉 S 技 has no friendly fire")
	_assert_eq(int(unit_states[&"hero"]["stress"]), 12, "T-19 艾拉 S 技 adds 12 overload stress")

	# 3) 拜恩 · 不落壁垒·S: ally-only cross, -40 stress and +30 AT haste, enemies untouched.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	var ally_at_before := float(at_queue.get_entry_snapshot(&"ally")["at_progress"])
	var enemy_at_before := float(at_queue.get_entry_snapshot(&"enemy")["at_progress"])
	var out_sc3: Dictionary = resolver.resolve_action(&"hero", catalog[&"bulwark_sanctuary_scraft"], Vector2i(1, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out_sc3["ok"]), "T-19 拜恩 S 技 resolves")
	_assert_eq(int(unit_states[&"ally"]["stress"]), 20, "T-19 拜恩 S 技 lowers ally stress by 40 (60 -> 20)")
	_assert_eq(int(unit_states[&"hero"]["stress"]), 0, "T-19 拜恩 S 技 overload offset by ally relief stays at 0 stress")
	_assert_eq(int(float(at_queue.get_entry_snapshot(&"ally")["at_progress"]) - ally_at_before), 30, "T-19 拜恩 S 技 grants +30 AT haste to ally")
	_assert_true(not _has_event(out_sc3["events"], &"damage"), "T-19 拜恩 S 技 deals no damage")
	_assert_eq(int(unit_states[&"enemy"]["stress"]), 0, "T-19 拜恩 S 技 ally_only skips enemy stress")
	_assert_eq(int(unit_states[&"enemy"]["cp"]), 0, "T-19 拜恩 S 技 ally_only skips enemy CP")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"enemy")["at_progress"]), enemy_at_before), "T-19 拜恩 S 技 ally_only skips enemy AT")
	_assert_eq(int(unit_states[&"ally"]["hp"]), 30, "T-19 拜恩 S 技 keeps ally HP untouched")

	# 4) 希尔 · 猎风贯阵·S: 3-tile line pull, stun interrupt, 45 AT delay.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	at_queue.begin_cast(&"enemy", &"astral_nova_cast", Vector2i(1, 1), 80.0)
	var out_sc4: Dictionary = resolver.resolve_action(&"hero", catalog[&"hunting_gale_scraft"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out_sc4["ok"]), "T-19 希尔 S 技 resolves")
	_assert_true(_has_event(out_sc4["events"], &"cast_interrupted"), "T-19 希尔 S 技 pull + stun interrupts cast")
	_assert_eq(board.get_unit_cell(&"enemy"), Vector2i(3, 1), "T-19 希尔 S 技 pulls enemy two tiles")
	_assert_true(is_equal_approx(float(at_queue.get_entry_snapshot(&"enemy")["at_progress"]), 15.0), "T-19 希尔 S 技 -45 AT delay then -20 interrupt drop (80 -> 15)")
	_assert_eq(int(unit_states[&"hero"]["stress"]), 12, "T-19 希尔 S 技 adds 12 overload stress")

	# ---- BattleScene S-Craft button wiring: 100 CP gate, hover preview, resolution ----
	battle.call("reset_battle")
	await process_frame
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")
	var states: Dictionary = battle.get("unit_states")
	var ui_scraft_btn: Button = battle.get("_scraft_button")
	_assert_true(ui_scraft_btn != null, "T-19 S-Craft button exists in battle UI")
	_assert_true(ui_scraft_btn.text.contains("晓光断罪·S"), "T-19 S-Craft button names 雷恩 S-Craft")
	states[&"hero_1"]["cp"] = 40
	battle.call("_refresh_ui")
	_assert_true(ui_scraft_btn.disabled, "T-19 S-Craft button disabled below 100 CP")
	battle.call("_on_scraft_selected")
	_assert_true(int(battle.get("selected_skill_index")) != -2, "T-19 S-Craft cannot be selected below 100 CP")
	_assert_true(str(battle.get("_log_text")).contains("100 CP"), "T-19 CP gate message logged")
	states[&"hero_1"]["cp"] = 100
	battle.call("_refresh_ui")
	_assert_true(not ui_scraft_btn.disabled, "T-19 S-Craft button enabled at 100 CP")
	battle.call("_on_scraft_selected")
	_assert_eq(int(battle.get("selected_skill_index")), -2, "T-19 S-Craft occupies dedicated selection slot")
	_assert_true(ui_scraft_btn.text.begins_with("▶"), "T-19 selected S-Craft marked on button")
	battle.call("_on_skill_hover", -2)
	await process_frame
	_assert_true(_tags_for(battle, &"hero_1").has("S-CRAFT"), "T-19 hovering S-Craft previews AT queue insertion")
	battle.call("_on_skill_unhover")
	var enemy_hp_before := int(states[&"enemy_1"]["hp"])
	battle.call("_on_cell_pressed", Vector2i(5, 0))
	await process_frame
	_assert_eq(int(states[&"hero_1"]["cp"]), 0, "T-19 executing S-Craft deducts 100 CP")
	_assert_eq(int(states[&"hero_1"]["stress"]), 12, "T-19 executing S-Craft adds 12 overload stress")
	_assert_true(int(states[&"enemy_1"]["hp"]) < enemy_hp_before, "T-19 executing S-Craft damages enemy")

	print("=== P2 Companions & Battle Skills Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
