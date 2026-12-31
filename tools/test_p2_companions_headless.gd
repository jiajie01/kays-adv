extends SceneTree

## P2 party & companion contract self-test.
## Current roster is intentionally solo protagonist Kai (hero_1) while other characters
## are redesigned one by one. Verifies data-driven companion export, zero leftover
## assets from removed companions, Kai's kit, and roster-driven battle placement.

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
	_assert_eq(companions.size(), 1, "PARTY only 1 companion .tres exported (Kai hero_1)")
	_assert_eq(catalog.size(), 12, "PARTY catalog has 12 entries after removing old companion skills")

	# 1. Removed companions and their exclusive skills / art leave zero residue.
	for hid in ["hero_2", "hero_3", "hero_4"]:
		_assert_true(not FileAccess.file_exists("res://data/skills/companions/%s.tres" % hid),
			"PARTY removed companion .tres absent: %s" % hid)
		_assert_true(not FileAccess.file_exists("res://assets/battle/heroes/%s.png" % hid),
			"PARTY removed companion sprite PNG absent: %s.png" % hid)
	_assert_true(FileAccess.file_exists("res://assets/battle/heroes/hero_1.png"), "PARTY Kai hero_1 sprite PNG present")
	var removed_skill_ids := [
		"astral_nova_cast", "flare_line_arts", "lunar_stress_wave", "starfall_judgment_scraft",
		"bulwark_shove", "calm_chant", "mending_vow", "bulwark_sanctuary_scraft",
		"gale_hook_break", "pinning_arrow", "swift_reposition", "hunting_gale_scraft",
	]
	for sid in removed_skill_ids:
		var key := StringName(sid)
		_assert_true(not catalog.has(key) and not FileAccess.file_exists("res://data/skills/%s.tres" % sid),
			"PARTY removed skill .tres absent from catalog and disk: %s" % sid)

	# 2. Data-driven companion template contract (generic: holds for any future re-added companions).
	var used_s_crafts: Dictionary = {}
	var used_battle_skills: Dictionary = {}
	for c in companions:
		_assert_eq(c.id, &"hero_1", "COMPANION current exported companion is hero_1")
		_assert_eq(c.companion_name, "凯", "COMPANION exported companion name is 凯")
		_assert_eq(c.skill_ids.size(), 3, "COMPANION %s has exactly 3 battle skills" % String(c.id))
		_assert_true(c.s_craft_id != &"", "COMPANION %s has a dedicated S-Craft" % String(c.id))
		_assert_true(catalog.has(c.s_craft_id), "COMPANION %s S-Craft %s exported" % [String(c.id), String(c.s_craft_id)])
		_assert_true(not used_s_crafts.has(c.s_craft_id), "COMPANION %s S-Craft is exclusive" % String(c.id))
		used_s_crafts[c.s_craft_id] = true
		if catalog.has(c.s_craft_id):
			var sc: Dictionary = catalog[c.s_craft_id]
			_assert_eq(StringName(str(sc["kind"])), &"s_craft", "COMPANION %s S-Craft kind is s_craft" % String(c.id))
			_assert_eq(int(sc["cp_cost"]), 100, "COMPANION %s S-Craft costs 100 CP" % String(c.id))
			_assert_true(int(sc["overload_stress"]) > 0, "COMPANION %s S-Craft has overload stress" % String(c.id))
			_assert_true(bool(sc["allow_interrupt_queue"]), "COMPANION %s S-Craft can interrupt AT queue" % String(c.id))
		var entry: Dictionary = c.to_roster_entry()
		_assert_eq(StringName(str(entry["id"])), c.id, "COMPANION %s roster entry id" % String(c.id))
		_assert_eq(StringName(str(entry["s_craft_id"])), c.s_craft_id, "COMPANION %s roster entry carries S-Craft" % String(c.id))
		_assert_true(bool(entry["is_player"]), "COMPANION %s roster entry is player" % String(c.id))
		_assert_eq(int(entry["hp"]), int(entry["max_hp"]), "COMPANION %s starts at full HP" % String(c.id))
		for sid in c.skill_ids:
			var key := StringName(sid)
			_assert_true(catalog.has(key), "COMPANION %s references exported skill %s" % [String(c.id), sid])
			if catalog.has(key):
				var spec: Dictionary = catalog[key]
				_assert_true(StringName(str(spec["kind"])) != &"s_craft", "COMPANION %s skill is a battle skill, not S-Craft" % sid)
			_assert_true(not used_battle_skills.has(key), "COMPANION battle skill %s not duplicated across companions" % sid)
			used_battle_skills[key] = true

	# 3. Session roster & BattleScene load only Kai on the player side.
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = main.get("screens")[&"battle"]
	var session: GameSession = main.get("session")
	_assert_eq(session.roster.size(), 1, "PARTY session.roster has 1 member (solo Kai)")
	_assert_eq(StringName(str(session.roster[0].get("id", ""))), &"hero_1", "PARTY session.roster[0] is hero_1")
	_assert_eq(str(session.roster[0].get("name", "")), "凯", "PARTY protagonist name is 凯")
	var battle_catalog: Dictionary = battle.get("_skill_catalog")
	_assert_eq(battle_catalog.size(), 12, "PARTY battle scene loads 12-skill catalog")

	var live_states: Dictionary = battle.get("unit_states")
	_assert_eq(live_states.size(), 4, "PARTY battle unit_states has 4 units (Kai + 3 enemies)")
	_assert_true(live_states.has(&"hero_1") and not live_states.has(&"hero_2") and not live_states.has(&"hero_3") and not live_states.has(&"hero_4"),
		"PARTY battle unit_states contains Kai and no removed hero IDs")
	var live_board: GridBoard = battle.get("board")
	_assert_eq(live_board.get_unit_cell(&"hero_2"), Vector2i(-1, -1), "PARTY removed hero_2 is not placed on grid board")
	_assert_true(live_board.get_unit_cell(&"hero_1") != Vector2i(-1, -1), "PARTY Kai is placed on grid board")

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
		_assert_eq(actual_ids, expected_ids, "PARTY %s equips its own battle skills" % String(hero["id"]))
		var box: HBoxContainer = battle.get("_skill_box")
		_assert_eq(box.get_child_count(), 4, "PARTY basic attack + 3 skill slots for %s" % String(hero["id"]))
		var equipped_scraft: Dictionary = battle.get("s_craft")
		_assert_eq(StringName(str(equipped_scraft.get("id", ""))), StringName(str(hero["s_craft_id"])), "PARTY %s equips its S-Craft" % String(hero["id"]))
		var scraft_btn: Button = battle.get("_scraft_button")
		_assert_true(scraft_btn != null and scraft_btn.text.contains(str(equipped_scraft.get("name", "@@"))), "PARTY S-Craft button names equipped S-Craft")

	# ---- Pure CombatResolver mechanics using remaining exported skills ----
	var lab: Dictionary = _make_lab()
	var board: GridBoard = lab["board"]
	var at_queue: ATQueue = lab["at_queue"]
	var unit_states: Dictionary = lab["unit_states"]
	var resolver: CombatResolver = lab["resolver"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7

	# A. Breaker push + heavy AT delay (warrior skill retained by Kai).
	var at_before := float(at_queue.get_entry_snapshot(&"enemy")["at_progress"])
	var out1: Dictionary = resolver.resolve_action(&"hero", catalog[&"iron_wall_counter"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out1["ok"]), "MECH iron_wall_counter resolves")
	_assert_true(_has_event(out1["events"], &"displaced"), "MECH iron_wall_counter pushes target")
	_assert_true(float(at_queue.get_entry_snapshot(&"enemy")["at_progress"]) < at_before, "MECH iron_wall_counter applies heavy AT delay")

	# B. Archer tether: pull 2 interrupts casting target.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	at_queue.begin_cast(&"enemy", &"kai_mage_arc_bolt", Vector2i(1, 1), 40.0)
	var out2: Dictionary = resolver.resolve_action(&"hero", catalog[&"kai_archer_tether_shot"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(_has_event(out2["events"], &"cast_interrupted"), "MECH tether shot pull >=2 interrupts cast")
	_assert_eq(board.get_unit_cell(&"enemy"), Vector2i(3, 1), "MECH tether shot pulls enemy two tiles toward hero")

	# C. Mage frost ring: stress pressure on enemy.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	resolver.resolve_action(&"hero", catalog[&"kai_mage_frost_ring"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(int(unit_states[&"enemy"]["stress"]) >= 16, "MECH frost ring amplifies target stress")

	# D. Mage star ward: ally stress relief without damage.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	var out4: Dictionary = resolver.resolve_action(&"hero", catalog[&"kai_mage_star_ward"], Vector2i(1, 1), board, at_queue, unit_states, rng)
	_assert_eq(int(unit_states[&"ally"]["stress"]), 42, "MECH star ward relieves ally stress 60 -> 42")
	_assert_eq(int(unit_states[&"ally"]["hp"]), 30, "MECH star ward deals no HP damage to ally")
	_assert_true(not _has_event(out4["events"], &"damage"), "MECH star ward emits no damage event")

	# E. Archer swift draw: self haste progress.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	var hero_at := float(at_queue.get_entry_snapshot(&"hero")["at_progress"])
	var out5: Dictionary = resolver.resolve_action(&"hero", catalog[&"kai_archer_swift_draw"], Vector2i(0, 1), board, at_queue, unit_states, rng)
	_assert_eq(int(float(at_queue.get_entry_snapshot(&"hero")["at_progress"]) - hero_at), 25, "MECH swift draw grants +25 AT haste")
	_assert_true(not _has_event(out5["events"], &"damage"), "MECH swift draw deals no damage")

	# ---- S-Crafts from remaining catalog ----
	# 1) 凯 · 晓光断罪·S (also warrior job S-Craft).
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	at_queue.begin_cast(&"enemy", &"kai_mage_arc_bolt", Vector2i(1, 1), 40.0)
	var out_sc1: Dictionary = resolver.resolve_action(&"hero", catalog[&"dawn_judgment_scraft"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out_sc1["ok"]), "SCRAFT Kai dawn judgment resolves")
	_assert_true(_has_event(out_sc1["events"], &"cast_interrupted"), "SCRAFT Kai dawn judgment stuns and interrupts cast")
	_assert_true(int(unit_states[&"enemy"]["hp"]) < 50, "SCRAFT Kai dawn judgment deals heavy damage")
	_assert_eq(int(unit_states[&"enemy"]["stress"]), 28, "SCRAFT Kai dawn judgment applies expected stress")
	_assert_eq(int(unit_states[&"hero"]["cp"]), 10, "SCRAFT Kai dawn judgment spends 100 CP then refunds interrupt bonus")
	_assert_eq(int(unit_states[&"hero"]["stress"]), 12, "SCRAFT Kai dawn judgment adds 12 overload stress")

	# 2) 凯法师 · 天陨星爆·S: diamond r2 hits several enemies, no friendly fire.
	lab = _make_lab()
	board = lab["board"]
	at_queue = lab["at_queue"]
	unit_states = lab["unit_states"]
	resolver = lab["resolver"]
	unit_states[&"enemy_b"] = {"id": &"enemy_b", "name": "测试敌人B", "hp": 50, "max_hp": 50, "cp": 0, "stress": 0, "atk": 8, "speed": 10.0, "is_player": false}
	board.place_unit(&"enemy_b", Vector2i(5, 0))
	at_queue.register_unit(&"enemy_b", false, 10.0, 50.0)
	var out_sc2: Dictionary = resolver.resolve_action(&"hero", catalog[&"kai_mage_celestial_nova_scraft"], Vector2i(5, 1), board, at_queue, unit_states, rng)
	_assert_true(bool(out_sc2["ok"]), "SCRAFT Kai mage nova resolves")
	_assert_true(int(unit_states[&"enemy"]["hp"]) < 50, "SCRAFT Kai mage nova hits primary target")
	_assert_true(int(unit_states[&"enemy_b"]["hp"]) < 50, "SCRAFT Kai mage nova hits second enemy in diamond")
	_assert_eq(int(unit_states[&"ally"]["hp"]), 30, "SCRAFT Kai mage nova has no friendly fire")
	_assert_eq(int(unit_states[&"hero"]["stress"]), 12, "SCRAFT Kai mage nova adds 12 overload stress")

	# ---- BattleScene S-Craft button wiring ----
	battle.call("reset_battle")
	await process_frame
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")
	var states: Dictionary = battle.get("unit_states")
	var ui_scraft_btn: Button = battle.get("_scraft_button")
	_assert_true(ui_scraft_btn != null, "UI S-Craft button exists in battle UI")
	states[&"hero_1"]["cp"] = 40
	battle.call("_refresh_ui")
	_assert_true(ui_scraft_btn.disabled, "UI S-Craft button disabled below 100 CP")
	battle.call("_on_scraft_selected")
	_assert_true(int(battle.get("selected_skill_index")) != -2, "UI S-Craft cannot be selected below 100 CP")
	states[&"hero_1"]["cp"] = 100
	battle.call("_refresh_ui")
	_assert_true(not ui_scraft_btn.disabled, "UI S-Craft button enabled at 100 CP")
	battle.call("_on_scraft_selected")
	_assert_eq(int(battle.get("selected_skill_index")), -2, "UI S-Craft occupies dedicated selection slot")
	battle.call("_on_skill_hover", -2)
	await process_frame
	_assert_true(_tags_for(battle, &"hero_1").has("S-CRAFT"), "UI hovering S-Craft previews AT queue insertion")
	battle.call("_on_skill_unhover")
	var enemy_hp_before := int(states[&"enemy_1"]["hp"])
	battle.call("_on_cell_pressed", Vector2i(5, 0))
	await process_frame
	_assert_eq(int(states[&"hero_1"]["cp"]), 0, "UI executing S-Craft deducts 100 CP (no interrupt refund on non-casting target)")
	_assert_eq(int(states[&"hero_1"]["stress"]), 12, "UI executing S-Craft adds 12 overload stress")
	_assert_true(int(states[&"enemy_1"]["hp"]) < enemy_hp_before, "UI executing S-Craft damages enemy")

	# ---- Future extensibility: adding a new companion to session.roster places them in battle without code edits ----
	var synthetic := {
		"id": &"hero_99_test", "name": "未来新同伴", "role": &"test_role", "role_label": "测试",
		"hp": 30, "max_hp": 30, "cp": 0, "stress": 0, "atk": 10, "speed": 13.0, "is_player": true,
		"skill_ids": ["breaker_shield_bash", "piercing_lunge", "iron_wall_counter"],
		"s_craft_id": &"dawn_judgment_scraft",
	}
	session.roster.append(synthetic)
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	live_board = battle.get("board")
	_assert_eq(states.size(), 5, "EXT adding a roster entry spawns it on next battle setup (2 heroes + 3 enemies)")
	_assert_true(states.has(&"hero_99_test"), "EXT new roster member present in battle unit_states")
	_assert_true(live_board.get_unit_cell(&"hero_99_test") != Vector2i(-1, -1), "EXT new roster member placed on board")
	_assert_true(live_board.get_unit_cell(&"hero_99_test") != live_board.get_unit_cell(&"hero_1"), "EXT new roster member does not overlap Kai")
	# Clean teardown back to solo party.
	session.roster.pop_back()
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	_assert_eq(states.size(), 4, "EXT removing roster entry restores solo Kai + 3 enemies battle state")
	_assert_true(not states.has(&"hero_99_test"), "EXT removed roster entry no longer placed on board")

	print("=== P2 Party & Companion Contract Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
