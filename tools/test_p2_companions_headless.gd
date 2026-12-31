extends SceneTree

## P2 party & companion contract self-test.
## Roster now holds two companions: Kai (hero_1) and Mingyue (hero_2, tide sorceress).
## Verifies data-driven companion export, Mingyue's supply-linked kit & TideResonanceSystem
## rules, BattleScene / CampView / SaveManager wiring, and roster-driven battle placement.

var _passed: int = 0
var _failures: Array[String] = []

const HERO2_SKILLS := ["mingyue_tide_pull", "mingyue_tide_infusion", "mingyue_tide_stasis"]
const HERO2_SCRAFT := "mingyue_abyss_confluence_scraft"
const REMOVED_COMPANIONS := ["hero_3", "hero_4"]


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


func _approx(actual: float, expected: float, label: String) -> void:
	_assert_true(absf(actual - expected) < 0.001, "%s (expected≈%s, actual=%s)" % [label, str(expected), str(actual)])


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


## Mingyue lab: hero_2 at (1,1), Kai at (0,1), enemy at (5,1) facing left (no back-attack),
## enemy_b at (6,0) outside diamond r1 around (5,1) but inside the r2 S-Craft area.
func _make_tide_lab() -> Dictionary:
	var board := GridBoard.new(7, 3)
	var at_queue := ATQueue.new()
	var unit_states := {
		&"hero_2": {"id": &"hero_2", "name": "溟月", "role": &"tide_sorceress", "hp": 32, "max_hp": 32, "cp": 100, "stress": 10, "atk": 12, "speed": 12.5, "is_player": true, "facing": Vector2i(1, 0)},
		&"hero_1": {"id": &"hero_1", "name": "凯", "hp": 44, "max_hp": 44, "cp": 100, "stress": 20, "atk": 13, "speed": 11.0, "is_player": true, "facing": Vector2i(1, 0)},
		&"enemy": {"id": &"enemy", "name": "测试敌人", "hp": 80, "max_hp": 80, "cp": 0, "stress": 0, "atk": 8, "speed": 10.0, "is_player": false, "facing": Vector2i(-1, 0)},
		&"enemy_b": {"id": &"enemy_b", "name": "测试敌人B", "hp": 80, "max_hp": 80, "cp": 0, "stress": 0, "atk": 8, "speed": 10.0, "is_player": false, "facing": Vector2i(-1, 0)},
	}
	board.place_unit(&"hero_2", Vector2i(1, 1))
	board.place_unit(&"hero_1", Vector2i(0, 1))
	board.place_unit(&"enemy", Vector2i(5, 1))
	board.place_unit(&"enemy_b", Vector2i(6, 0))
	at_queue.register_unit(&"hero_2", true, 12.5, 20.0)
	at_queue.register_unit(&"hero_1", true, 11.0, 50.0)
	at_queue.register_unit(&"enemy", false, 10.0, 50.0)
	at_queue.register_unit(&"enemy_b", false, 10.0, 0.0)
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


func _has_float_text(battle: Control, needle: String) -> bool:
	var layer = battle.get("_fx_layer")
	if layer == null:
		return false
	for child in layer.get_children():
		if child is Label and (child as Label).text.contains(needle):
			return true
	return false


func _basic_attack_spec() -> Dictionary:
	return {
		"cp_cost": 0, "cp_gain_on_hit": 15, "damage_ratio": 1.0, "stress_delta": 0, "overload_stress": 0,
		"shape": &"single", "radius": 1, "push_distance": 0, "delay_at": 0.0, "stun": false, "friendly_fire": false,
	}


func _run_tests() -> void:
	var companions: Array[CompanionData] = _load_companions()
	var catalog: Dictionary = _catalog()
	_assert_eq(companions.size(), 2, "PARTY 2 companion .tres exported (hero_1 Kai + hero_2 Mingyue)")
	_assert_eq(catalog.size(), 16, "PARTY catalog has 16 entries (Kai 12 + Mingyue 4)")

	# 1. Removed companions and their exclusive skills / art leave zero residue.
	for hid in REMOVED_COMPANIONS:
		_assert_true(not FileAccess.file_exists("res://data/skills/companions/%s.tres" % hid),
			"PARTY removed companion .tres absent: %s" % hid)
		_assert_true(not FileAccess.file_exists("res://assets/battle/heroes/%s.png" % hid),
			"PARTY removed companion sprite PNG absent: %s.png" % hid)
	_assert_true(FileAccess.file_exists("res://assets/battle/heroes/hero_1.png"), "PARTY Kai hero_1 sprite PNG present")
	_assert_true(FileAccess.file_exists("res://data/skills/companions/hero_2.tres"), "PARTY Mingyue hero_2 companion .tres present")
	_assert_true(FileAccess.file_exists("res://assets/battle/heroes/hero_2.png"), "PARTY Mingyue hero_2 sprite PNG present")
	var removed_skill_ids := [
		"astral_nova_cast", "flare_line_arts", "lunar_stress_wave", "starfall_judgment_scraft",
		"bulwark_shove", "calm_chant", "mending_vow", "bulwark_sanctuary_scraft",
		"gale_hook_break", "pinning_arrow", "swift_reposition", "hunting_gale_scraft",
	]
	for sid in removed_skill_ids:
		var key := StringName(sid)
		_assert_true(not catalog.has(key) and not FileAccess.file_exists("res://data/skills/%s.tres" % sid),
			"PARTY removed skill .tres absent from catalog and disk: %s" % sid)

	# 2. Supply metadata schema exported for every skill; only Mingyue's kit spends supplies.
	var tide_ids := [
		&"mingyue_tide_pull", &"mingyue_tide_infusion", &"mingyue_tide_stasis", &"mingyue_abyss_confluence_scraft",
	]
	for key in catalog.keys():
		var meta_spec: Dictionary = catalog[key]
		_assert_true(meta_spec.has("supplies_cost") and meta_spec.has("supply_style") and meta_spec.has("supply_fallback") and meta_spec.has("ally_stress_relief"),
			"SUPPLY skill %s exports supply metadata fields" % String(key))
		var style := str(meta_spec.get("supply_style", ""))
		_assert_true(style in ["strict", "optional", "overdraft"], "SUPPLY skill %s supply_style valid (%s)" % [String(key), style])
		_assert_true(int(meta_spec.get("supplies_cost", -1)) >= 0, "SUPPLY skill %s supplies_cost non-negative" % String(key))
		_assert_true(int(meta_spec.get("supplies_cost", -1)) <= 2, "SUPPLY skill %s supplies_cost within 0..2" % String(key))
		if not tide_ids.has(StringName(str(key))):
			_assert_eq(int(meta_spec.get("supplies_cost", -1)), 0, "SUPPLY non-tide skill %s costs 0 supplies" % String(key))
			_assert_eq(style, "strict", "SUPPLY non-tide skill %s stays strict" % String(key))
			_assert_eq(int(meta_spec.get("ally_stress_relief", -1)), 0, "SUPPLY non-tide skill %s has no ally_stress_relief" % String(key))
	for tid in tide_ids:
		_assert_true(catalog.has(tid), "SUPPLY Mingyue skill exported: %s" % String(tid))

	# 3. Data-driven companion template contract (generic: holds for any companion).
	var by_id: Dictionary = {}
	var used_s_crafts: Dictionary = {}
	var used_battle_skills: Dictionary = {}
	for c in companions:
		by_id[c.id] = c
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
	_assert_true(by_id.has(&"hero_1") and by_id.has(&"hero_2"), "COMPANION exported companions are hero_1 and hero_2")
	_assert_true(by_id.has(&"hero_1") and used_battle_skills.size() == 6, "COMPANION 2 companions x 3 unique battle skills = 6")

	var kai: CompanionData = by_id.get(&"hero_1")
	var mingyue: CompanionData = by_id.get(&"hero_2")
	if kai != null and mingyue != null:
		_assert_eq(kai.companion_name, "凯", "COMPANION Kai hero_1 name is 凯")
		_assert_eq(kai.role, &"vanguard_breaker", "COMPANION Kai role is vanguard_breaker")
		_assert_eq(mingyue.companion_name, "溟月", "COMPANION Mingyue hero_2 name is 溟月")
		_assert_eq(mingyue.role, &"tide_sorceress", "COMPANION Mingyue role is tide_sorceress")
		_assert_true(mingyue.role_label.contains("海嗣术士"), "COMPANION Mingyue role_label names 海嗣术士")
		_assert_eq(mingyue.s_craft_id, &"mingyue_abyss_confluence_scraft", "COMPANION Mingyue S-Craft is 归墟合流·S")
		var mingyue_skill_ids: Array[String] = []
		for sid in mingyue.skill_ids:
			mingyue_skill_ids.append(str(sid))
		_assert_eq(mingyue_skill_ids, HERO2_SKILLS, "COMPANION Mingyue skill list matches design order")
		var entry2: Dictionary = mingyue.to_roster_entry()
		_assert_eq(int(entry2.get("max_hp", 0)), 32, "COMPANION Mingyue max HP 32")
		_assert_eq(int(entry2.get("cp", 0)), 20, "COMPANION Mingyue starts with 20 CP")
		_assert_eq(int(entry2.get("atk", 0)), 12, "COMPANION Mingyue ATK 12")
		_approx(float(entry2.get("speed", 0.0)), 12.5, "COMPANION Mingyue speed 12.5 (acts before Kai)")
		_assert_eq(StringName(str(entry2.get("role", ""))), &"tide_sorceress", "COMPANION Mingyue roster entry keeps tide role")
		# Weapon metadata (docs/CHARACTER_MINGYUE.md): exported to CompanionData only, never the roster entry.
		_assert_eq(str(mingyue.weapon.get("id", "")), "tidal_soup_ladle", "COMPANION Mingyue weapon id is tidal_soup_ladle")
		_assert_eq(str(mingyue.weapon.get("name", "")), "潮汐汤勺杖", "COMPANION Mingyue weapon name is 潮汐汤勺杖")
		_assert_eq(str(mingyue.weapon.get("category", "")), "staff", "COMPANION Mingyue weapon category is staff")
		_assert_eq(int(mingyue.weapon.get("glow_min_supplies", -1)), 3, "COMPANION Mingyue weapon glows from 3 supplies")
		_assert_eq(str(mingyue.weapon.get("apology_sheet", "")), "res://assets/battle/heroes/hero_2_apology.png", "COMPANION Mingyue weapon apology sheet path reserved")
		_assert_eq(mingyue.weapon.size(), 5, "COMPANION Mingyue weapon exports exactly the 5 contract keys")
		_assert_true(kai.weapon.is_empty(), "COMPANION Kai carries no weapon metadata (weapon follows job)")
		_assert_true(not entry2.has("weapon"), "COMPANION weapon metadata stays out of the runtime roster entry")

	# 4. Mingyue skill specs (driven by mvp_skills.json -> import_skills -> .tres).
	var pull: Dictionary = catalog.get(&"mingyue_tide_pull", {})
	var infusion: Dictionary = catalog.get(&"mingyue_tide_infusion", {})
	var stasis: Dictionary = catalog.get(&"mingyue_tide_stasis", {})
	var scraft: Dictionary = catalog.get(&"mingyue_abyss_confluence_scraft", {})
	_assert_eq(StringName(str(pull.get("kind", ""))), &"arts", "TIDE pull kind arts")
	_assert_eq(int(pull.get("cp_cost", 0)), 20, "TIDE pull costs 20 CP")
	_assert_eq(int(pull.get("supplies_cost", -1)), 0, "TIDE pull spends no supplies")
	_assert_eq(str(pull.get("supply_style", "")), "strict", "TIDE pull supply_style strict")
	_assert_eq(StringName(str(pull.get("shape", ""))), &"line", "TIDE pull shape line")
	_assert_eq(int(pull.get("radius", 0)), 2, "TIDE pull line length 2")
	_assert_eq(int(pull.get("push_distance", 0)), -2, "TIDE pull drags target 2 tiles toward caster")
	_approx(float(pull.get("delay_at", 0.0)), 20.0, "TIDE pull delays target 20 AT")
	_assert_eq(int(pull.get("stress_delta", 0)), 3, "TIDE pull stress delta 3")
	_approx(float(pull.get("damage_ratio", 0.0)), 0.85, "TIDE pull damage ratio 0.85")
	_assert_eq(int(pull.get("interrupt_on_knockback_tiles", 0)), 2, "TIDE pull interrupts cast at 2 tiles")
	_approx(float(pull.get("cast_time_at", -1.0)), 0.0, "TIDE pull is instant")

	_assert_eq(StringName(str(infusion.get("kind", ""))), &"arts", "TIDE infusion kind arts")
	_assert_eq(int(infusion.get("cp_cost", 0)), 25, "TIDE infusion costs 25 CP")
	_assert_eq(int(infusion.get("supplies_cost", -1)), 1, "TIDE infusion costs 1 supply")
	_assert_eq(str(infusion.get("supply_style", "")), "optional", "TIDE infusion supply_style optional")
	_assert_true(bool(infusion.get("ally_only", false)), "TIDE infusion is ally_only")
	_assert_true(bool(infusion.get("friendly_fire", false)), "TIDE infusion friendly_fire allows ally targeting")
	_assert_eq(StringName(str(infusion.get("shape", ""))), &"diamond", "TIDE infusion shape diamond")
	_assert_eq(int(infusion.get("radius", 0)), 1, "TIDE infusion diamond radius 1")
	_approx(float(infusion.get("damage_ratio", 1.0)), 0.0, "TIDE infusion deals no damage")
	_assert_eq(int(infusion.get("stress_delta", 0)), -14, "TIDE infusion relieves 14 stress")
	_approx(float(infusion.get("delay_at", 0.0)), -18.0, "TIDE infusion grants 18 AT haste")
	_approx(float(infusion.get("haste_speed_pct", 0.0)), 0.12, "TIDE infusion grants +12% speed")
	_assert_eq(int(infusion.get("haste_rounds", 0)), 1, "TIDE infusion speed buff lasts 1 round")
	var fb: Dictionary = infusion.get("supply_fallback", {})
	_assert_true(not fb.is_empty(), "TIDE infusion exports supply_fallback")
	_assert_eq(int(fb.get("cp_cost", 0)), 15, "TIDE infusion fallback CP cost 15")
	_assert_eq(int(fb.get("stress_delta", 0)), -6, "TIDE infusion fallback stress relief 6")
	_approx(float(fb.get("delay_at", 0.0)), -8.0, "TIDE infusion fallback haste 8 AT")
	_approx(float(fb.get("haste_speed_pct", -1.0)), 0.0, "TIDE infusion fallback drops speed buff")
	_assert_eq(int(fb.get("haste_rounds", -1)), 0, "TIDE infusion fallback drops haste rounds")
	_assert_eq(int(fb.get("supplies_cost", -1)), 0, "TIDE infusion fallback spends 0 supplies")
	var allowed_fb_keys := ["cp_cost", "stress_delta", "delay_at", "haste_speed_pct", "haste_rounds", "supplies_cost"]
	var fb_keys_ok := true
	for fk in fb.keys():
		if not (str(fk) in allowed_fb_keys):
			fb_keys_ok = false
	_assert_true(fb_keys_ok, "TIDE infusion fallback only uses whitelisted scalar override keys")

	_assert_eq(StringName(str(stasis.get("kind", ""))), &"arts", "TIDE stasis kind arts")
	_assert_eq(int(stasis.get("cp_cost", 0)), 30, "TIDE stasis costs 30 CP")
	_assert_eq(int(stasis.get("supplies_cost", -1)), 1, "TIDE stasis costs 1 supply")
	_assert_eq(str(stasis.get("supply_style", "")), "strict", "TIDE stasis supply_style strict")
	_approx(float(stasis.get("damage_ratio", 0.0)), 0.95, "TIDE stasis damage ratio 0.95")
	_assert_eq(int(stasis.get("stress_delta", 0)), 8, "TIDE stasis stress delta 8")
	_approx(float(stasis.get("delay_at", 0.0)), 35.0, "TIDE stasis delays target 35 AT")
	_approx(float(stasis.get("cast_time_at", 0.0)), 20.0, "TIDE stasis is a 20 AT cast-time skill")
	_assert_eq(StringName(str(stasis.get("shape", ""))), &"diamond", "TIDE stasis shape diamond")
	_assert_eq(int(stasis.get("radius", 0)), 1, "TIDE stasis diamond radius 1")

	_assert_eq(StringName(str(scraft.get("kind", ""))), &"s_craft", "TIDE S-Craft kind s_craft")
	_assert_eq(int(scraft.get("cp_cost", 0)), 100, "TIDE S-Craft costs 100 CP")
	_assert_eq(int(scraft.get("supplies_cost", -1)), 2, "TIDE S-Craft costs 2 supplies")
	_assert_eq(str(scraft.get("supply_style", "")), "overdraft", "TIDE S-Craft supply_style overdraft")
	_assert_eq(int(scraft.get("ally_stress_relief", 0)), 8, "TIDE S-Craft stabilises all allies for 8 stress")
	_assert_true(bool(scraft.get("allow_interrupt_queue", true)), "TIDE S-Craft supports AT queue insertion")
	_assert_eq(int(scraft.get("overload_stress", 0)), 12, "TIDE S-Craft adds 12 overload stress")
	_approx(float(scraft.get("damage_ratio", 0.0)), 2.2, "TIDE S-Craft damage ratio 2.2")
	_approx(float(scraft.get("delay_at", 0.0)), 35.0, "TIDE S-Craft delays target 35 AT")
	_assert_eq(StringName(str(scraft.get("shape", ""))), &"diamond", "TIDE S-Craft shape diamond")
	_assert_eq(int(scraft.get("radius", 0)), 2, "TIDE S-Craft diamond radius 2")

	# 5. Session roster & BattleScene load both heroes on the player side.
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = main.get("screens")[&"battle"]
	var session: GameSession = main.get("session")
	_assert_eq(session.roster.size(), 2, "PARTY session.roster has 2 members (Kai + Mingyue)")
	_assert_eq(StringName(str(session.roster[0].get("id", ""))), &"hero_1", "PARTY session.roster[0] is hero_1")
	_assert_eq(str(session.roster[0].get("name", "")), "凯", "PARTY protagonist name is 凯")
	_assert_eq(StringName(str(session.roster[1].get("id", ""))), &"hero_2", "PARTY session.roster[1] is hero_2")
	_assert_eq(str(session.roster[1].get("name", "")), "溟月", "PARTY companion name is 溟月")
	var battle_catalog: Dictionary = battle.get("_skill_catalog")
	_assert_eq(battle_catalog.size(), 16, "PARTY battle scene loads 16-skill catalog")

	var live_states: Dictionary = battle.get("unit_states")
	_assert_eq(live_states.size(), 5, "PARTY battle unit_states has 5 units (Kai + Mingyue + 3 enemies)")
	_assert_true(live_states.has(&"hero_1") and live_states.has(&"hero_2") and not live_states.has(&"hero_3") and not live_states.has(&"hero_4"),
		"PARTY battle unit_states contains Kai and Mingyue, no removed hero IDs")
	var live_board: GridBoard = battle.get("board")
	_assert_true(live_board.get_unit_cell(&"hero_1") != Vector2i(-1, -1), "PARTY Kai is placed on grid board")
	_assert_true(live_board.get_unit_cell(&"hero_2") != Vector2i(-1, -1), "PARTY Mingyue is placed on grid board")
	_assert_true(live_board.get_unit_cell(&"hero_2") != live_board.get_unit_cell(&"hero_1"), "PARTY Mingyue does not overlap Kai")
	_assert_eq(live_board.get_unit_cell(&"hero_3"), Vector2i(-1, -1), "PARTY removed hero_3 is not placed on grid board")
	_assert_eq(live_board.get_unit_cell(&"hero_4"), Vector2i(-1, -1), "PARTY removed hero_4 is not placed on grid board")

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
		if StringName(str(hero["id"])) == &"hero_2":
			_assert_true(scraft_btn.text.contains("粮2"), "PARTY Mingyue S-Craft button shows supply cost 粮2")

	# ---- Pure CombatResolver mechanics: Kai kit (core math untouched) ----
	var lab: Dictionary = _make_lab()
	var board: GridBoard = lab["board"]
	var at_queue: ATQueue = lab["at_queue"]
	var unit_states: Dictionary = lab["unit_states"]
	var resolver: CombatResolver = lab["resolver"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7

	# A. Breaker push + heavy AT delay.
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

	# ---- Kai S-Crafts from remaining catalog ----
	# 1) 凯 · 晓光断罪·S.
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

	# ---- Mingyue pure CombatResolver mechanics (core resolver never knows about supplies) ----
	# A. 溯流牵引: line pull 2 + 20 AT delay + interrupt.
	var tlab: Dictionary = _make_tide_lab()
	var tboard: GridBoard = tlab["board"]
	var tqueue: ATQueue = tlab["at_queue"]
	var tstates: Dictionary = tlab["unit_states"]
	var tresolver: CombatResolver = tlab["resolver"]
	tqueue.begin_cast(&"enemy", &"mingyue_tide_stasis", Vector2i(1, 1), 40.0)
	var out_pull: Dictionary = tresolver.resolve_action(&"hero_2", catalog[&"mingyue_tide_pull"], Vector2i(5, 1), tboard, tqueue, tstates, rng)
	_assert_true(bool(out_pull["ok"]), "TIDE pull resolves")
	_assert_true(_has_event(out_pull["events"], &"displaced"), "TIDE pull displaces target")
	_assert_true(_has_event(out_pull["events"], &"delay_applied"), "TIDE pull emits delay event")
	_assert_true(_has_event(out_pull["events"], &"cast_interrupted"), "TIDE pull 2 tiles interrupts target cast")
	_assert_eq(tboard.get_unit_cell(&"enemy"), Vector2i(3, 1), "TIDE pull drags enemy two tiles toward Mingyue")
	_assert_eq(int(tstates[&"enemy"]["hp"]), 70, "TIDE pull deals round(12*0.85)=10 damage to 80 HP enemy")
	_assert_eq(int(tstates[&"enemy"]["stress"]), 11, "TIDE pull applies 3 stress + 8 hostile = 11")
	_assert_eq(int(tstates[&"hero_2"]["cp"]), 95, "TIDE pull CP 100-20+5 hit+10 interrupt = 95")
	_assert_eq(int(tstates[&"hero_1"]["hp"]), 44, "TIDE pull leaves ally untouched")

	# B. 群潮灌注: diamond ally support (stress relief, AT haste, speed buff, no damage).
	tlab = _make_tide_lab()
	tboard = tlab["board"]
	tqueue = tlab["at_queue"]
	tstates = tlab["unit_states"]
	tresolver = tlab["resolver"]
	var out_inf: Dictionary = tresolver.resolve_action(&"hero_2", catalog[&"mingyue_tide_infusion"], Vector2i(1, 1), tboard, tqueue, tstates, rng)
	_assert_true(bool(out_inf["ok"]), "TIDE infusion resolves")
	_assert_eq(int(tstates[&"hero_1"]["stress"]), 6, "TIDE infusion relieves ally stress 20 -> 6 (-14)")
	_assert_eq(int(tstates[&"hero_2"]["stress"]), 0, "TIDE infusion relieves own stress 10 -> 0 (clamped)")
	_assert_true(not _has_event(out_inf["events"], &"damage"), "TIDE infusion emits no damage event")
	_assert_eq(int(tstates[&"hero_1"]["hp"]), 44, "TIDE infusion deals no HP damage to ally")
	_approx(float(tqueue.get_entry_snapshot(&"hero_1")["at_progress"]), 68.0, "TIDE infusion grants ally +18 AT progress (50 -> 68)")
	_approx(float(tqueue.get_entry_snapshot(&"hero_2")["at_progress"]), 38.0, "TIDE infusion grants self +18 AT progress (20 -> 38)")
	_approx(float(tqueue.get_entry_snapshot(&"hero_1")["haste_speed_bonus"]), 0.12, "TIDE infusion applies +12% speed buff to ally")
	_assert_eq(int(tqueue.get_entry_snapshot(&"hero_1")["haste_rounds_left"]), 1, "TIDE infusion speed buff lasts 1 round")
	_assert_true(_has_event(out_inf["events"], &"haste_speed") and _has_event(out_inf["events"], &"haste_progress"), "TIDE infusion emits haste progress + speed events")
	_assert_eq(int(tstates[&"enemy"]["stress"]), 0, "TIDE infusion does not hit enemies (ally_only)")
	_assert_eq(int(tstates[&"hero_2"]["cp"]), 87, "TIDE infusion CP 100-25+12 ally hit gain = 87")

	# C. 渊沫滞留: diamond r1 pressure + 35 AT delay.
	tlab = _make_tide_lab()
	tboard = tlab["board"]
	tqueue = tlab["at_queue"]
	tstates = tlab["unit_states"]
	tresolver = tlab["resolver"]
	var out_stasis: Dictionary = tresolver.resolve_action(&"hero_2", catalog[&"mingyue_tide_stasis"], Vector2i(5, 1), tboard, tqueue, tstates, rng)
	_assert_true(bool(out_stasis["ok"]), "TIDE stasis resolves")
	_assert_eq(int(tstates[&"enemy"]["hp"]), 69, "TIDE stasis deals round(12*0.95)=11 damage")
	_assert_eq(int(tstates[&"enemy"]["stress"]), 16, "TIDE stasis applies 8 stress + 8 hostile = 16")
	_assert_true(_has_event(out_stasis["events"], &"delay_applied"), "TIDE stasis emits delay event")
	_approx(float(tqueue.get_entry_snapshot(&"enemy")["at_progress"]), 15.0, "TIDE stasis delays enemy 35 AT (50 -> 15)")
	_assert_eq(int(tstates[&"enemy_b"]["hp"]), 80, "TIDE stasis diamond r1 misses enemy outside area")
	_assert_eq(int(tstates[&"hero_2"]["cp"]), 70, "TIDE stasis spends 30 CP (100 -> 70)")

	# D. 归墟合流·S: diamond r2 burst, full 100 CP, overload stress, no friendly fire.
	tlab = _make_tide_lab()
	tboard = tlab["board"]
	tqueue = tlab["at_queue"]
	tstates = tlab["unit_states"]
	tresolver = tlab["resolver"]
	var out_tsc: Dictionary = tresolver.resolve_action(&"hero_2", catalog[&"mingyue_abyss_confluence_scraft"], Vector2i(5, 1), tboard, tqueue, tstates, rng)
	_assert_true(bool(out_tsc["ok"]), "TIDE S-Craft resolves")
	_assert_eq(int(tstates[&"enemy"]["hp"]), 54, "TIDE S-Craft deals round(12*2.2)=26 to primary target")
	_assert_eq(int(tstates[&"enemy_b"]["hp"]), 63, "TIDE S-Craft splashes diamond r2 at 65% (17 damage)")
	_assert_eq(int(tstates[&"enemy_b"]["stress"]), 20, "TIDE S-Craft applies 12 stress + 8 hostile = 20 to splash target")
	_assert_eq(int(tstates[&"hero_1"]["hp"]), 44, "TIDE S-Craft has no friendly fire on Kai")
	_assert_eq(int(tstates[&"hero_2"]["cp"]), 0, "TIDE S-Craft spends full 100 CP")
	_assert_eq(int(tstates[&"hero_2"]["stress"]), 22, "TIDE S-Craft adds 12 overload stress (10 -> 22)")
	_assert_eq(int(tstates[&"enemy"]["stress"]), 20, "TIDE S-Craft applies 12 stress + 8 hostile = 20")
	_approx(float(tqueue.get_entry_snapshot(&"enemy")["at_progress"]), 15.0, "TIDE S-Craft delays primary target 35 AT (50 -> 15)")

	# ---- TideResonanceSystem pure rules ----
	var tideless_roster: Array = [{"id": &"hero_1", "role": &"vanguard_breaker"}]
	var tide_roster: Array = [{"id": &"hero_1", "role": &"vanguard_breaker"}, {"id": &"hero_2", "role": &"tide_sorceress"}]
	_assert_true(TideResonanceSystem.is_tide_sorceress(&"hero_2"), "TIDE is_tide_sorceress hero_2 by id")
	_assert_true(not TideResonanceSystem.is_tide_sorceress(&"hero_1"), "TIDE is_tide_sorceress hero_1 false")
	_assert_true(TideResonanceSystem.is_tide_sorceress(&"custom", {"role": &"tide_sorceress"}), "TIDE is_tide_sorceress detects tide role tag")
	_assert_true(TideResonanceSystem.roster_has_tide_sorceress(tide_roster), "TIDE roster_has_tide_sorceress true with Mingyue")
	_assert_true(not TideResonanceSystem.roster_has_tide_sorceress(tideless_roster), "TIDE roster_has_tide_sorceress false without Mingyue")
	_assert_true(TideResonanceSystem.is_supply_sufficient(3), "TIDE 3 supplies is sufficient")
	_assert_true(not TideResonanceSystem.is_supply_sufficient(2), "TIDE 2 supplies is not sufficient")
	_assert_true(TideResonanceSystem.is_supply_low(1), "TIDE 1 supply is low")
	_assert_true(TideResonanceSystem.is_supply_low(0), "TIDE 0 supplies is low")
	_assert_true(not TideResonanceSystem.is_supply_low(2), "TIDE 2 supplies is not low")

	# prepare_skill: free / strict / optional downgrade / overdraft.
	var prep_pull := TideResonanceSystem.prepare_skill(pull, 0)
	_assert_true(bool(prep_pull["allowed"]) and int(prep_pull["supplies_cost"]) == 0 and not bool(prep_pull["downgraded"]) and not bool(prep_pull["overdraft"]),
		"TIDE prepare free skill always allowed")
	var prep_block := TideResonanceSystem.prepare_skill(stasis, 0)
	_assert_true(not bool(prep_block["allowed"]), "TIDE strict stasis blocked at 0 supplies")
	_assert_eq(StringName(str(prep_block["reason"])), &"insufficient_supplies", "TIDE strict block reason")
	_assert_eq(int(prep_block["supplies_cost"]), 0, "TIDE blocked skill charges nothing")
	var prep_strict_ok := TideResonanceSystem.prepare_skill(stasis, 1)
	_assert_true(bool(prep_strict_ok["allowed"]) and int(prep_strict_ok["supplies_cost"]) == 1 and not bool(prep_strict_ok["overdraft"]),
		"TIDE strict stasis allowed with 1 supply")
	var prep_opt_ok := TideResonanceSystem.prepare_skill(infusion, 2)
	_assert_true(bool(prep_opt_ok["allowed"]) and not bool(prep_opt_ok["downgraded"]) and int(prep_opt_ok["supplies_cost"]) == 1,
		"TIDE optional infusion uses 1 supply when available")
	_assert_eq(int((prep_opt_ok["spec"] as Dictionary).get("cp_cost", 0)), 25, "TIDE optional full-power spec keeps 25 CP")
	var prep_opt_down := TideResonanceSystem.prepare_skill(infusion, 0)
	_assert_true(bool(prep_opt_down["allowed"]) and bool(prep_opt_down["downgraded"]) and int(prep_opt_down["supplies_cost"]) == 0,
		"TIDE optional infusion downgrades at 0 supplies")
	_assert_eq(StringName(str(prep_opt_down["reason"])), &"downgraded", "TIDE optional downgrade reason")
	var eff: Dictionary = prep_opt_down["spec"]
	_assert_eq(int(eff.get("cp_cost", 0)), 15, "TIDE fallback CP cost 15")
	_assert_eq(int(eff.get("stress_delta", 0)), -6, "TIDE fallback stress relief 6")
	_approx(float(eff.get("delay_at", 0.0)), -8.0, "TIDE fallback haste 8 AT")
	_assert_eq(int(eff.get("haste_rounds", -1)), 0, "TIDE fallback drops haste rounds")
	_approx(float(eff.get("haste_speed_pct", -1.0)), 0.0, "TIDE fallback drops speed buff")
	_assert_eq(int(eff.get("supplies_cost", -1)), 0, "TIDE fallback spends 0 supplies")
	_assert_eq(int(infusion.get("cp_cost", 0)), 25, "TIDE prepare_skill never mutates source spec cp_cost")
	_assert_eq(int((infusion.get("supply_fallback", {}) as Dictionary).get("cp_cost", 0)), 15, "TIDE source spec fallback intact")
	var prep_over_1 := TideResonanceSystem.prepare_skill(scraft, 1)
	_assert_true(bool(prep_over_1["allowed"]) and bool(prep_over_1["overdraft"]), "TIDE overdraft S-Craft allowed with 1 supply")
	_assert_eq(int(prep_over_1["supplies_cost"]), 1, "TIDE overdraft pays remaining 1 supply")
	_assert_eq(StringName(str(prep_over_1["reason"])), &"overdraft", "TIDE overdraft reason")
	var prep_over_0 := TideResonanceSystem.prepare_skill(scraft, 0)
	_assert_true(bool(prep_over_0["allowed"]) and bool(prep_over_0["overdraft"]) and int(prep_over_0["supplies_cost"]) == 0,
		"TIDE overdraft allowed at 0 supplies paying 0")
	var prep_over_ok := TideResonanceSystem.prepare_skill(scraft, 2)
	_assert_true(bool(prep_over_ok["allowed"]) and not bool(prep_over_ok["overdraft"]) and int(prep_over_ok["supplies_cost"]) == 2,
		"TIDE overdraft S-Craft consumes 2 supplies when stocked")

	# Passive: cast haste AT ascends once at bond Lv3 (resonance echo).
	_approx(TideResonanceSystem.cast_haste_at(1), 6.0, "TIDE bond Lv1 cast haste +6 AT")
	_approx(TideResonanceSystem.cast_haste_at(2), 6.0, "TIDE bond Lv2 cast haste +6 AT")
	_approx(TideResonanceSystem.cast_haste_at(3), 8.0, "TIDE bond Lv3 echo cast haste +8 AT")
	_approx(TideResonanceSystem.cast_haste_at(5), 8.0, "TIDE bond Lv5 echo cast haste +8 AT")

	# Passive: camp stress relief slightly amplified with sufficient supplies.
	var camp_tide_ok := TideResonanceSystem.camp_bonuses_for(tide_roster, 3, {"camp_stress_bonus": 25})
	_assert_eq(int(camp_tide_ok.get("camp_stress_bonus", 0)), 29, "TIDE camp bonus +4 with Mingyue and sufficient supplies")
	var camp_tide_low := TideResonanceSystem.camp_bonuses_for(tide_roster, 2, {"camp_stress_bonus": 25})
	_assert_eq(int(camp_tide_low.get("camp_stress_bonus", 0)), 25, "TIDE no camp bonus without sufficient supplies")
	var camp_no_tide := TideResonanceSystem.camp_bonuses_for(tideless_roster, 6, {"camp_stress_bonus": 25})
	_assert_eq(int(camp_no_tide.get("camp_stress_bonus", 0)), 25, "TIDE no camp bonus without Mingyue in party")
	_assert_eq(int(TideResonanceSystem.camp_bonuses_for(tide_roster, 3, {}).get("camp_stress_bonus", 0)), 4, "TIDE camp bonus works from empty base bonuses")
	var camp_other := TideResonanceSystem.camp_bonuses_for(tide_roster, 4, {"camp_heal_bonus": 0.1, "camp_stress_bonus": 25})
	_approx(float(camp_other.get("camp_heal_bonus", 0.0)), 0.25, "V4-03P TIDE camp heal bonus stacks with facility effects (+0.15)")
	_assert_eq(int(camp_other.get("camp_stress_bonus", 0)), 29, "V4-03P TIDE camp stress bonus still stacks (+4)")
	var camp_tide_base := TideResonanceSystem.camp_bonuses_for(tide_roster, 3, {})
	_approx(float(camp_tide_base.get("camp_heal_bonus", 0.0)), 0.15, "V4-03P TIDE camp heal bonus +15% with Mingyue and supplies >= 3")
	var camp_tide_low_heal := TideResonanceSystem.camp_bonuses_for(tide_roster, 2, {})
	_assert_true(not camp_tide_low_heal.has("camp_heal_bonus"), "V4-03P TIDE camp heal bonus withheld below 3 supplies")
	var camp_no_tide_heal := TideResonanceSystem.camp_bonuses_for(tideless_roster, 6, {})
	_assert_true(not camp_no_tide_heal.has("camp_heal_bonus"), "V4-03P TIDE camp heal bonus needs Mingyue in party")

	# Weak / apology state lifecycle.
	_assert_eq(TideResonanceSystem.weak_rounds_for(2, false), 0, "TIDE no weak state when supplies remain above low threshold")
	_assert_eq(TideResonanceSystem.weak_rounds_for(1, false), 2, "TIDE 2 weak rounds at low supplies (<=1)")
	_assert_eq(TideResonanceSystem.weak_rounds_for(0, false), 2, "TIDE 2 weak rounds at zero supplies")
	_assert_eq(TideResonanceSystem.weak_rounds_for(5, true), 2, "TIDE 2 weak rounds on overdraft even with supplies left")

	var tide_rng := RandomNumberGenerator.new()
	tide_rng.seed = 11
	var base_lines_seen: Dictionary = {}
	var base_outside_pool := false
	for _i in range(60):
		var line := TideResonanceSystem.apology_line(1, tide_rng)
		base_lines_seen[line] = true
		if not TideResonanceSystem.APOLOGY_LINES_BASE.has(line):
			base_outside_pool = true
	_assert_true(not base_outside_pool, "TIDE bond Lv1 apology lines never draw echo lines")
	_assert_true(base_lines_seen.size() >= 2, "TIDE bond Lv1 apology pool offers varied lines")
	_assert_eq(TideResonanceSystem.apology_line(2, null), TideResonanceSystem.APOLOGY_LINES_BASE[0], "TIDE null rng picks first base line")
	var echo_seen := false
	for _i in range(120):
		var line2 := TideResonanceSystem.apology_line(3, tide_rng)
		if TideResonanceSystem.APOLOGY_LINES_ECHO.has(line2):
			echo_seen = true
	_assert_true(echo_seen, "TIDE bond Lv3 unlocks echo apology lines")

	var weak_unit: Dictionary = {"id": &"hero_2", "name": "溟月", "hp": 32, "tide_weak_rounds": 0, "tide_apology_state": false}
	var ap := TideResonanceSystem.apply_apology(weak_unit, &"low_supplies", 1, tide_rng)
	_assert_eq(int(weak_unit["tide_weak_rounds"]), 2, "TIDE apply_apology sets 2 weak rounds")
	_assert_true(bool(weak_unit["tide_apology_state"]), "TIDE apply_apology flags apology state")
	_assert_eq(StringName(str(weak_unit["tide_apology_reason"])), &"low_supplies", "TIDE apply_apology records reason")
	_assert_true(str(ap.get("line", "")) != "", "TIDE apply_apology returns a line")
	_assert_true(not TideResonanceSystem.tick_weak_round(weak_unit), "TIDE tick 2->1 not expired yet")
	_assert_eq(int(weak_unit["tide_weak_rounds"]), 1, "TIDE weak rounds decremented to 1")
	_assert_true(bool(weak_unit["tide_apology_state"]), "TIDE still apologising at 1 round left")
	_assert_true(TideResonanceSystem.tick_weak_round(weak_unit), "TIDE tick 1->0 expires")
	_assert_eq(int(weak_unit["tide_weak_rounds"]), 0, "TIDE weak rounds 0 after expiry")
	_assert_true(not bool(weak_unit["tide_apology_state"]), "TIDE apology state cleared on expiry")
	_assert_true(not weak_unit.has("tide_apology_reason"), "TIDE apology reason cleared on expiry")
	_assert_true(not TideResonanceSystem.tick_weak_round(weak_unit), "TIDE tick on healthy unit is a no-op")
	weak_unit["tide_weak_rounds"] = 2
	weak_unit["tide_apology_state"] = true
	weak_unit["tide_apology_reason"] = &"overdraft"
	TideResonanceSystem.clear_weak_state(weak_unit)
	_assert_eq(int(weak_unit["tide_weak_rounds"]), 0, "TIDE clear_weak_state resets rounds")
	_assert_true(not bool(weak_unit["tide_apology_state"]) and not weak_unit.has("tide_apology_reason"), "TIDE clear_weak_state clears flags")

	# Weak state damage amplification (post-processes core events, no core math edits).
	var amp_states: Dictionary = {
		&"hero_2": {"id": &"hero_2", "hp": 22, "tide_weak_rounds": 2},
		&"hero_1": {"id": &"hero_1", "hp": 32, "tide_weak_rounds": 0},
	}
	var amp_events: Array[Dictionary] = [
		{"type": &"damage", "unit_id": &"hero_1", "amount": 8, "hp": 32},
		{"type": &"damage", "unit_id": &"hero_2", "amount": 8, "hp": 22},
	]
	var amplified := TideResonanceSystem.amplify_weak_damage(amp_events, amp_states, &"hero_2")
	_assert_eq(amplified.size(), 2, "TIDE amplify_weak_damage keeps event count")
	_assert_eq(int(amplified[0].get("amount", 0)), 8, "TIDE ally damage untouched by weak rule")
	_assert_eq(int(amplified[1].get("amount", 0)), 10, "TIDE weak damage amplified 8 -> 10 (+25%)")
	_assert_true(bool(amplified[1].get("weak_amplified", false)), "TIDE amplified event flagged weak_amplified")
	_assert_eq(int(amplified[1].get("hp", -1)), 20, "TIDE amplified event carries post-hit HP")
	_assert_eq(int(amp_states[&"hero_2"]["hp"]), 20, "TIDE weak unit HP reduced by amplified damage (22 -> 20)")
	_assert_true(not _has_event(amplified, &"downed"), "TIDE non-lethal amplified hit emits no downed")
	var calm_states: Dictionary = {&"hero_2": {"id": &"hero_2", "hp": 22, "tide_weak_rounds": 0}}
	var calm_events: Array[Dictionary] = [{"type": &"damage", "unit_id": &"hero_2", "amount": 8, "hp": 22}]
	var calm_out := TideResonanceSystem.amplify_weak_damage(calm_events, calm_states, &"hero_2")
	_assert_eq(int(calm_out[0].get("amount", 0)), 8, "TIDE no amplification when not weak")
	_assert_eq(int(calm_states[&"hero_2"]["hp"]), 22, "TIDE HP untouched when not weak")
	# Weak bonus finishes off a unit the core resolver left alive at 2 HP.
	var lethal_states: Dictionary = {&"hero_2": {"id": &"hero_2", "hp": 2, "tide_weak_rounds": 1}}
	var lethal_events: Array[Dictionary] = [{"type": &"damage", "unit_id": &"hero_2", "amount": 8, "hp": 2}]
	var lethal_out := TideResonanceSystem.amplify_weak_damage(lethal_events, lethal_states, &"hero_2")
	_assert_eq(int(lethal_states[&"hero_2"]["hp"]), 0, "TIDE amplified hit clamps HP to 0")
	_assert_eq(int(lethal_out[0].get("amount", 0)), 10, "TIDE finishing hit shows amplified amount (8 -> 10)")
	_assert_true(_has_event(lethal_out, &"downed"), "TIDE amplified finishing hit appends downed event")
	# Core resolver already killed the unit: amplify amount but never duplicate downed.
	var dead_states: Dictionary = {&"hero_2": {"id": &"hero_2", "hp": 0, "tide_weak_rounds": 1}}
	var dead_events: Array[Dictionary] = [
		{"type": &"damage", "unit_id": &"hero_2", "amount": 8, "hp": 0},
		{"type": &"downed", "unit_id": &"hero_2"},
	]
	var dead_out := TideResonanceSystem.amplify_weak_damage(dead_events, dead_states, &"hero_2")
	_assert_eq(int(dead_out[0].get("amount", 0)), 10, "TIDE lethal core hit still shows amplified amount")
	_assert_eq(dead_out.size(), 2, "TIDE lethal core hit does not duplicate resolver downed event")
	_assert_eq(int(dead_states[&"hero_2"]["hp"]), 0, "TIDE lethal core hit keeps HP at 0")
	var other_events: Array[Dictionary] = [{"type": &"damage", "unit_id": &"hero_1", "amount": 8, "hp": 24}]
	var weak_states2: Dictionary = {&"hero_2": {"id": &"hero_2", "hp": 30, "tide_weak_rounds": 2}}
	var other_out := TideResonanceSystem.amplify_weak_damage(other_events, weak_states2, &"hero_2")
	_assert_eq(int(other_out[0].get("amount", 0)), 8, "TIDE other-unit damage event not amplified")
	_assert_eq(int(weak_states2[&"hero_2"]["hp"]), 30, "TIDE weak unit HP untouched when not hit")

	# CP refunds: interrupt half returned, retreat stop-loss 30%.
	var cp_unit: Dictionary = {"cp": 10, "hp": 20}
	_assert_eq(TideResonanceSystem.refund_cp(cp_unit, 30, 0.5), 15, "TIDE interrupt refund returns 15 CP for 30 spent at 50%")
	_assert_eq(int(cp_unit["cp"]), 25, "TIDE CP after interrupt refund 10 -> 25")
	_assert_eq(TideResonanceSystem.refund_cp({"cp": 90, "hp": 10}, 30, 0.5), 10, "TIDE refund clamps at 100 CP")
	_assert_eq(TideResonanceSystem.refund_cp({"cp": 10, "hp": 0}, 30, 0.5), 0, "TIDE downed unit gets no refund")
	_assert_eq(TideResonanceSystem.refund_cp(cp_unit, 0, 0.5), 0, "TIDE zero CP spent refunds nothing")
	var retreat_unit: Dictionary = {"cp": 10, "hp": 20}
	_assert_eq(TideResonanceSystem.refund_cp(retreat_unit, 30, TideResonanceSystem.RETREAT_CP_REFUND_RATIO), 9, "TIDE retreat stop-loss refunds 30% (9 CP)")
	_assert_eq(int(retreat_unit["cp"]), 19, "TIDE CP after retreat refund 10 -> 19")

	# Meta (cross-cycle bond) vs Cycle Local (weak / apology / last CP).
	var st := CycleStateData.new()
	_assert_true(not st.hero_bond_levels.has("hero_2"), "META fresh cycle state has no Mingyue bond entry yet")
	TideResonanceSystem.ensure_meta(st)
	_assert_eq(int(st.hero_bond_levels.get("hero_2", 0)), 1, "META ensure_meta seeds Mingyue bond Lv1")
	_assert_eq(TideResonanceSystem.bond_level(st), 1, "META bond_level defaults to Lv1")
	_assert_true(not TideResonanceSystem.is_echo_unlocked(st), "META echo locked at bond Lv1")
	TideResonanceSystem.ensure_meta(st)
	_assert_eq(int(st.hero_bond_levels.get("hero_2", 0)), 1, "META ensure_meta idempotent")
	_assert_eq(TideResonanceSystem.register_camp_bond(st), 2, "META camp bond Lv1 -> Lv2")
	_assert_eq(TideResonanceSystem.register_camp_bond(st), 3, "META camp bond Lv2 -> Lv3")
	_assert_true(TideResonanceSystem.is_echo_unlocked(st), "META bond Lv3 unlocks resonance echo")
	_assert_eq(TideResonanceSystem.bond_level(st), 3, "META bond_level reads Lv3")
	for _i in range(5):
		TideResonanceSystem.register_camp_bond(st)
	_assert_eq(int(st.hero_bond_levels["hero_2"]), 5, "META bond level capped at Lv5")
	_assert_eq(TideResonanceSystem.town_bond_hint(tide_roster, st), "溟月羁绊 Lv.5", "META town bond hint text")
	_assert_eq(TideResonanceSystem.town_bond_hint(tideless_roster, st), "", "META town hint empty without Mingyue")
	_assert_eq(TideResonanceSystem.town_bond_hint(tide_roster, null), "", "META town hint empty without cycle state")
	var local_roster: Array = [
		{"id": &"hero_1"},
		{"id": &"hero_2", "tide_weak_rounds": 2, "tide_apology_state": true, "tide_apology_reason": &"overdraft", "tide_last_cp_spent": 30},
	]
	TideResonanceSystem.reset_cycle_local(local_roster)
	var local_tide: Dictionary = local_roster[1]
	_assert_eq(int(local_tide.get("tide_weak_rounds", -1)), 0, "CYCLE reset_cycle_local clears weak rounds")
	_assert_true(not bool(local_tide.get("tide_apology_state", true)), "CYCLE reset_cycle_local clears apology state")
	_assert_true(not local_tide.has("tide_apology_reason"), "CYCLE reset_cycle_local clears apology reason")
	_assert_true(not local_tide.has("tide_last_cp_spent"), "CYCLE reset_cycle_local clears tide_last_cp_spent")
	_assert_eq(int(st.hero_bond_levels.get("hero_2", 0)), 5, "CYCLE reset_cycle_local preserves Meta bond level")
	_assert_true(not (local_roster[0] as Dictionary).has("tide_apology_reason"), "CYCLE reset_cycle_local safe on non-tide member")

	# ---- Kai BattleScene S-Craft button wiring (unchanged contract on the 2-hero roster) ----
	battle.call("reset_battle")
	await process_frame
	session.set_supplies(6)
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	var states: Dictionary = battle.get("unit_states")
	states[&"hero_1"]["stress"] = 0
	battle.call("_refresh_ui")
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

	# ---- Mingyue BattleScene UI integration (supplies shown / gated / charged) ----
	# F1. Status bar + skill button supply labels.
	battle.call("reset_battle")
	await process_frame
	session.set_supplies(4)
	states = battle.get("unit_states")
	states[&"hero_2"]["cp"] = 100
	battle.set("active_actor", &"hero_2")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")
	var status_label: Label = battle.get("_status_label")
	_assert_true(status_label.text.contains("补给 4"), "UI status bar shows party supplies 4")
	var skill_btns: Array = battle.get("_skill_buttons")
	var btn_pull: Button = skill_btns[0]
	var btn_inf: Button = skill_btns[1]
	var btn_stasis: Button = skill_btns[2]
	var btn_scraft2: Button = battle.get("_scraft_button")
	_assert_true(btn_pull.text.contains("溯流牵引") and not btn_pull.text.contains("粮"), "UI pull button shows no supply cost")
	_assert_true(btn_inf.text.contains("群潮灌注") and btn_inf.text.contains("粮1") and not btn_inf.text.contains("应急降格"),
		"UI infusion button shows 粮1 at sufficient supplies")
	_assert_true(btn_inf.text.contains("CP 25"), "UI infusion button shows full 25 CP when supplies available")
	_assert_true(btn_stasis.text.contains("渊沫滞留") and btn_stasis.text.contains("粮1"), "UI stasis button shows 粮1")
	_assert_true(btn_scraft2.text.contains("归墟合流·S") and btn_scraft2.text.contains("粮2"), "UI Mingyue S-Craft button shows 粮2")
	_assert_true(not btn_inf.disabled and not btn_stasis.disabled and not btn_scraft2.disabled, "UI Mingyue skills enabled at 4 supplies / 100 CP")
	# At 0 supplies: stasis (strict) disabled, infusion downgraded to emergency resonance, S-Craft still overdraft-allowed.
	session.set_supplies(0)
	battle.call("_refresh_ui")
	_assert_true(status_label.text.contains("补给 0"), "UI status bar updates to 补给 0")
	_assert_true(btn_inf.text.contains("CP 15") and btn_inf.text.contains("粮1→应急降格"), "UI infusion button previews emergency downgrade (CP 15)")
	_assert_true(btn_inf.disabled == false, "UI downgraded infusion remains selectable at 0 supplies")
	_assert_true(btn_stasis.disabled, "UI strict stasis disabled at 0 supplies")
	_assert_true(btn_pull.disabled == false, "UI supply-free pull remains enabled at 0 supplies")
	_assert_true(btn_scraft2.disabled == false, "UI overdraft S-Craft remains enabled at 0 supplies / 100 CP")

	# F2. Strict refusal at selection, then execute downgraded optional skill with 0 supplies.
	battle.set("selected_skill_index", -1)
	states[&"hero_2"]["cp"] = 100
	states[&"hero_2"]["tide_weak_rounds"] = 0
	states[&"hero_2"]["tide_apology_state"] = false
	states[&"hero_2"].erase("tide_apology_reason")
	states[&"hero_1"]["stress"] = 50
	states[&"hero_2"]["stress"] = 30
	battle.call("_refresh_ui")
	battle.call("_on_skill_selected", 2)
	_assert_eq(int(battle.get("selected_skill_index")), -1, "UI strict stasis cannot be selected at 0 supplies")
	_assert_true(str(battle.get("_log_text")).contains("补给不足，无法施放「渊沫滞留」"), "UI logs supply refusal for strict stasis")
	battle.call("_on_skill_selected", 1)
	_assert_eq(int(battle.get("selected_skill_index")), 1, "UI downgraded infusion can be selected at 0 supplies")
	battle.call("_on_cell_pressed", Vector2i(1, 1))
	_assert_eq(session.get_supplies(), 0, "UI downgraded infusion spends 0 supplies")
	_assert_eq(int(states[&"hero_1"]["stress"]), 44, "UI downgraded infusion relieves Kai stress 50 -> 44 (-6)")
	_assert_eq(int(states[&"hero_2"]["stress"]), 24, "UI downgraded infusion relieves Mingyue stress 30 -> 24 (-6)")
	_assert_eq(int(states[&"hero_2"]["cp"]), 97, "UI downgraded infusion CP 100-15+12 ally hit gain = 97")
	_assert_true(str(battle.get("_log_text")).contains("自动降格为低耗应急共鸣"), "UI logs downgrade to emergency resonance")
	_assert_true(not str(battle.get("_log_text")).contains("潮汐共鸣"), "UI no tide haste log when supplies are not sufficient")
	_assert_eq(int(states[&"hero_2"].get("tide_weak_rounds", 0)), 2, "UI casting at 0 supplies triggers 2 weak rounds")
	_assert_true(bool(states[&"hero_2"].get("tide_apology_state", false)), "UI casting at 0 supplies triggers apology state")
	_assert_eq(StringName(str(states[&"hero_2"].get("tide_apology_reason", ""))), &"low_supplies", "UI apology reason low_supplies")
	_assert_true(_has_float_text(battle, "认错…"), "UI spawns 认错… float text on low-supply cast")
	_assert_true(status_label.text.contains("补给 0"), "UI status bar still shows 补给 0")

	# F3. 溯流牵引 with sufficient supplies: charges 0 supplies, applies +6 AT tide resonance at bond Lv1.
	battle.call("reset_battle")
	await process_frame
	session.set_supplies(4)
	states = battle.get("unit_states")
	states[&"hero_2"]["cp"] = 100
	battle.set("active_actor", &"hero_2")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")
	battle.call("_on_skill_selected", 0)
	_assert_eq(int(battle.get("selected_skill_index")), 0, "UI pull can be selected with 4 supplies")
	battle.call("_on_cell_pressed", Vector2i(5, 1))
	var fboard: GridBoard = battle.get("board")
	_assert_eq(session.get_supplies(), 4, "UI pull spends 0 supplies")
	_assert_true(int(states[&"enemy_2"]["hp"]) < 30 and int(states[&"enemy_2"]["hp"]) > 0, "UI pull damages 哥布林矛兵")
	_assert_eq(fboard.get_unit_cell(&"enemy_2"), Vector2i(3, 1), "UI pull drags 哥布林矛兵 from (5,1) to (3,1)")
	_assert_eq(int(states[&"hero_2"]["cp"]), 85, "UI pull CP 100-20+5 hit = 85")
	_assert_true(str(battle.get("_log_text")).contains("潮汐共鸣：补给充足，行动条推进 +6 AT"), "UI pull triggers +6 AT tide resonance at bond Lv1")
	_assert_true(not str(battle.get("_log_text")).contains("共鸣残响"), "UI bond Lv1 does not show resonance echo yet")

	# F4. 归墟合流·S overdraft at 1 supply: drains supplies, group stabilise, weak/apology state.
	battle.call("reset_battle")
	await process_frame
	session.set_supplies(1)
	states = battle.get("unit_states")
	# Pad enemy HP so light-based crits (random) can never kill them and change turn flow here.
	for eid in [&"enemy_1", &"enemy_2", &"enemy_3"]:
		states[eid]["hp"] = 100
		states[eid]["max_hp"] = 100
	states[&"hero_2"]["cp"] = 100
	states[&"hero_2"]["stress"] = 20
	states[&"hero_1"]["stress"] = 40
	battle.set("active_actor", &"hero_2")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")
	btn_scraft2 = battle.get("_scraft_button")
	_assert_true(btn_scraft2.text.contains("归墟合流·S") and btn_scraft2.text.contains("粮2"), "UI Mingyue S-Craft shows 粮2 at 1 supply")
	_assert_true(not btn_scraft2.disabled, "UI Mingyue S-Craft enabled for overdraft at 1 supply / 100 CP")
	battle.call("_on_scraft_selected")
	_assert_eq(int(battle.get("selected_skill_index")), -2, "UI Mingyue S-Craft occupies S-Craft selection slot")
	battle.call("_on_cell_pressed", Vector2i(5, 1))
	_assert_eq(session.get_supplies(), 0, "UI overdraft S-Craft drains remaining 1 supply")
	_assert_eq(int(states[&"hero_2"]["cp"]), 0, "UI overdraft S-Craft spends 100 CP")
	_assert_eq(int(states[&"hero_1"]["stress"]), 32, "UI S-Craft stabilises Kai stress 40 -> 32 (-8)")
	_assert_eq(int(states[&"hero_2"]["stress"]), 24, "UI S-Craft Mingyue stress 20+12 overload-8 relief = 24")
	_assert_true(int(states[&"enemy_1"]["hp"]) < 100 and int(states[&"enemy_1"]["hp"]) > 0, "UI S-Craft diamond r2 splashes 哥布林斥候")
	_assert_true(int(states[&"enemy_2"]["hp"]) < 100 and int(states[&"enemy_2"]["hp"]) > 0, "UI S-Craft hits 哥布林矛兵")
	_assert_true(int(states[&"enemy_3"]["hp"]) < 100 and int(states[&"enemy_3"]["hp"]) > 0, "UI S-Craft splashes 哥布林头目")
	_assert_eq(int(states[&"hero_2"].get("tide_weak_rounds", 0)), 2, "UI overdraft S-Craft triggers 2 weak rounds")
	_assert_true(bool(states[&"hero_2"].get("tide_apology_state", false)), "UI overdraft S-Craft triggers apology state")
	_assert_eq(StringName(str(states[&"hero_2"].get("tide_apology_reason", ""))), &"overdraft", "UI apology reason overdraft")
	var f4_log := str(battle.get("_log_text"))
	_assert_true(f4_log.contains("强开「归墟合流·S」透支补给"), "UI logs overdraft when supplies are short")
	_assert_true(f4_log.contains("进入示弱认错态（2 回合）"), "UI logs 2-round weak apology state")
	_assert_true(f4_log.contains("共鸣稳压：全队压力 -8"), "UI logs group stress stabilise -8")
	_assert_true(not f4_log.contains("潮汐共鸣"), "UI overdraft leaves 0 supplies so no tide haste")
	_assert_true(_has_float_text(battle, "认错…"), "UI overdraft S-Craft spawns 认错… float text")
	_assert_true(_has_float_text(battle, "稳压 -8"), "UI S-Craft spawns 稳压 -8 float texts")

	# F5. Weak state amplifies incoming damage by +25% in the presentation layer.
	var basic_spec := _basic_attack_spec()
	_assert_eq(int(states[&"hero_2"]["hp"]), 32, "UI Mingyue at full 32 HP before enemy strike")
	battle.call("_execute_action", &"enemy_1", basic_spec, (battle.get("board") as GridBoard).get_unit_cell(&"hero_2"))
	_assert_eq(int(states[&"hero_2"]["hp"]), 22, "UI weak Mingyue takes 8+2=10 from 哥布林斥候 basic attack (32 -> 22)")
	_assert_true(str(battle.get("_log_text")).contains("受到 10 点伤害（HP 22）（示弱承伤）"), "UI damage log flags 示弱承伤")
	_assert_true(_has_float_text(battle, "-10"), "UI amplified damage float shows -10")

	# F6. Weak rounds tick down on round reset (2 -> 1 -> 0) and clear apology on expiry.
	var round_acted: Dictionary = {}
	for uid in states.keys():
		if uid != &"hero_1" and int(states[uid].get("hp", 0)) > 0:
			round_acted[uid] = true
	battle.set("_active_turn_counts_in_round", true)
	battle.set("active_actor", &"hero_1")
	battle.set("_round_acted", round_acted)
	battle.call("_finish_turn_round_tracking")
	_assert_eq(int(states[&"hero_2"].get("tide_weak_rounds", 0)), 1, "UI weak rounds tick 2 -> 1 on round reset")
	_assert_true(not str(battle.get("_log_text")).contains("示弱认错态消退"), "UI no expiry log while 1 weak round remains")
	round_acted = {}
	for uid in states.keys():
		if uid != &"hero_1" and int(states[uid].get("hp", 0)) > 0:
			round_acted[uid] = true
	battle.set("_round_acted", round_acted)
	battle.call("_finish_turn_round_tracking")
	_assert_eq(int(states[&"hero_2"].get("tide_weak_rounds", 0)), 0, "UI weak rounds tick 1 -> 0 on next round reset")
	_assert_true(not bool(states[&"hero_2"].get("tide_apology_state", true)), "UI apology state cleared when weak expires")
	_assert_true(str(battle.get("_log_text")).contains("溟月 的示弱认错态消退"), "UI logs weak apology expiry")

	# F7. Cast interrupted -> apology + 50% CP refund handled in presentation layer.
	battle.call("reset_battle")
	await process_frame
	session.set_supplies(4)
	states = battle.get("unit_states")
	states[&"hero_2"]["cp"] = 40
	states[&"hero_2"]["hp"] = 32
	states[&"hero_1"]["cp"] = 100
	fboard = battle.get("board")
	_assert_true(fboard.place_unit(&"hero_1", Vector2i(4, 1)), "TEST setup repositions Kai to (4,1) for tether interrupt")
	battle.call("_sync_skills_for_actor")
	var bt_queue: ATQueue = battle.get("at_queue")
	bt_queue.begin_cast(&"hero_2", &"mingyue_tide_stasis", Vector2i(5, 1), 99.0)
	states[&"hero_2"]["tide_last_cp_spent"] = 30
	var tether: Dictionary = (catalog[&"kai_archer_tether_shot"] as Dictionary).duplicate(true)
	tether["friendly_fire"] = true
	tether["ally_only"] = true
	tether["delay_at"] = 0.0
	battle.call("_execute_action", &"hero_1", tether, fboard.get_unit_cell(&"hero_2"))
	_assert_eq(fboard.get_unit_cell(&"hero_2"), Vector2i(2, 1), "TEST tether pulls casting Mingyue from (0,1) to (2,1)")
	_assert_eq(int(states[&"hero_2"]["cp"]), 67, "UI interrupt refund: 40+12 hit+15 refund = 67 CP")
	_assert_eq(int(states[&"hero_2"].get("tide_weak_rounds", 0)), 2, "UI interrupted cast triggers 2 weak rounds")
	_assert_true(bool(states[&"hero_2"].get("tide_apology_state", false)), "UI interrupted cast triggers apology state")
	_assert_eq(StringName(str(states[&"hero_2"].get("tide_apology_reason", ""))), &"cast_interrupted", "UI interruption apology reason")
	_assert_eq(int(states[&"hero_2"].get("tide_last_cp_spent", -1)), 0, "UI interrupt consumes stored last CP spent")
	var f7_log := str(battle.get("_log_text"))
	_assert_true(f7_log.contains("读条被打断"), "UI logs interrupted cast")
	_assert_true(f7_log.contains("读条被断触发认错，返还 15 CP（现 67）"), "UI logs interrupt apology + 15 CP refund")
	_assert_true(_has_float_text(battle, "认错…"), "UI interrupted cast spawns 认错… float text")

	# F8. Stop-loss settlement (suspend / retreat path) refunds 30% once and clears weak state.
	states[&"hero_2"]["cp"] = 10
	states[&"hero_2"]["tide_weak_rounds"] = 2
	states[&"hero_2"]["tide_apology_state"] = true
	states[&"hero_2"]["tide_apology_reason"] = &"cast_interrupted"
	states[&"hero_2"]["tide_last_cp_spent"] = 30
	var settled: int = int(battle.call("_settle_tide_stop_loss"))
	_assert_eq(settled, 9, "STOPLOSS retreat settlement refunds 30% of 30 = 9 CP")
	_assert_eq(int(states[&"hero_2"]["cp"]), 19, "STOPLOSS CP 10 -> 19 after retreat settlement")
	_assert_eq(int(states[&"hero_2"].get("tide_weak_rounds", -1)), 0, "STOPLOSS clears weak rounds")
	_assert_true(not bool(states[&"hero_2"].get("tide_apology_state", true)), "STOPLOSS clears apology state")
	_assert_true(not states[&"hero_2"].has("tide_apology_reason"), "STOPLOSS clears apology reason")
	_assert_eq(int(states[&"hero_2"].get("tide_last_cp_spent", -1)), 0, "STOPLOSS clears last CP spent")
	_assert_true(str(battle.get("_log_text")).contains("撤离止损触发认错结算，返还 9 CP"), "STOPLOSS logs retreat refund")
	_assert_eq(int(battle.call("_settle_tide_stop_loss")), 0, "STOPLOSS second settlement is a no-op")
	_assert_eq(int(states[&"hero_2"]["cp"]), 19, "STOPLOSS no double refund")

	# ---- CampView: +4 stress relief with Mingyue, clears weak state, raises Meta bond ----
	var gs_node: Node = root.get_node_or_null("GameState")
	_assert_true(gs_node != null, "CAMP GameState autoload exists")
	if gs_node == null:
		print("=== P2 Party & Companion Contract Self-Test Summary ===")
		print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
		quit(1)
		return
	session.set_supplies(4)
	session.roster[0]["stress"] = 50
	session.roster[1]["stress"] = 70
	session.roster[1]["tide_weak_rounds"] = 2
	session.roster[1]["tide_apology_state"] = true
	session.roster[1]["tide_apology_reason"] = &"overdraft"
	main.call("show_screen", &"camp")
	await process_frame
	var camp: Control = main.get("screens")[&"camp"]
	var live_state: CycleStateData = gs_node.call("get_cycle_state")
	var base_camp_stress := int(FacilitySystem.get_effects(live_state).get("camp_stress_bonus", 0))
	var camp_eff: Dictionary = camp.call("_camp_bonuses")
	_assert_eq(int(camp_eff.get("camp_stress_bonus", 0)), base_camp_stress + 4, "CAMP Mingyue + sufficient supplies adds +4 stress relief")
	var party_rows: Dictionary = camp.get("_party_rows")
	var tide_row: Dictionary = party_rows.get(&"hero_2", {})
	_assert_true(not tide_row.is_empty() and (tide_row["stat"] as Label).text.contains("示弱认错"), "CAMP party row shows 示弱认错 before rest")
	var bond_before := TideResonanceSystem.bond_level(live_state)
	_assert_eq(bond_before, 1, "CAMP Mingyue bond starts Lv1")
	camp.call("_on_rest")
	var camp_dialogue: Label = camp.get("_dialogue_label")
	_assert_eq(session.get_supplies(), 3, "CAMP rest consumes 1 supply (4 -> 3)")
	_assert_true(camp_dialogue.text.contains("溟月：") and camp_dialogue.text.contains("收到，共鸣频道已经对齐啦"), "CAMP dialogue appends Mingyue line when supplies sufficient")
	var expected_relief := 20 + base_camp_stress + 4
	_assert_eq(int(session.roster[1]["stress"]), 70 - expected_relief, "CAMP Mingyue stress 70 minus (20+base+4) relief")
	_assert_eq(int(session.roster[1].get("tide_weak_rounds", -1)), 0, "CAMP rest clears weak rounds")
	_assert_true(not bool(session.roster[1].get("tide_apology_state", true)), "CAMP rest clears apology state")
	_assert_true(not session.roster[1].has("tide_apology_reason"), "CAMP rest clears apology reason")
	_assert_true(not (tide_row["stat"] as Label).text.contains("示弱认错"), "CAMP party row drops 示弱认错 after rest")
	_assert_eq(TideResonanceSystem.bond_level(live_state), 2, "CAMP rest raises Mingyue bond Lv1 -> Lv2")
	var bond_logged := false
	for entry in session.event_log:
		if str(entry).contains("溟月") and str(entry).contains("羁绊提升至 Lv.2"):
			bond_logged = true
	_assert_true(bond_logged, "CAMP rest logs Mingyue bond Lv.2")
	# Second rest with 1 supply -> 0 left: low-supply apology dialogue and bond Lv3 (echo unlock).
	session.set_supplies(1)
	camp.call("_on_rest")
	_assert_eq(session.get_supplies(), 0, "CAMP second rest consumes last supply (1 -> 0)")
	_assert_true(camp_dialogue.text.contains("对不起，白饭不够") and camp_dialogue.text.contains("潮汐要散掉啦"), "CAMP dialogue shows Mingyue apology line at low supplies")
	_assert_eq(TideResonanceSystem.bond_level(live_state), 3, "CAMP second rest raises Mingyue bond to Lv3")
	_assert_true(TideResonanceSystem.is_echo_unlocked(live_state), "CAMP bond Lv3 unlocks resonance echo")

	# F9. With bond Lv3, sufficient supplies tide resonance grants +8 AT and logs echo.
	battle.call("reset_battle")
	await process_frame
	session.set_supplies(4)
	states = battle.get("unit_states")
	states[&"hero_2"]["cp"] = 100
	battle.set("active_actor", &"hero_2")
	battle.call("_sync_skills_for_actor")
	battle.call("_refresh_ui")
	battle.call("_on_skill_selected", 0)
	battle.call("_on_cell_pressed", Vector2i(5, 1))
	_assert_true(str(battle.get("_log_text")).contains("潮汐共鸣：补给充足，行动条推进 +8 AT（共鸣残响）"), "UI bond Lv3 tide resonance grants +8 AT with 共鸣残响 log")
	_assert_eq(int(states[&"hero_2"]["cp"]), 85, "UI echo pull CP 100-20+5 = 85")
	_assert_eq(session.get_supplies(), 4, "UI pull still spends no supplies")

	# ---- SaveManager sidecar: Cycle Local weak/apology state round-trips ----
	var sm: Node = root.get_node_or_null("SaveManager")
	_assert_true(sm != null, "SAVE SaveManager autoload exists")
	if sm != null:
		var snap_session := GameSession.new()
		snap_session.set_supplies(2)
		snap_session.roster[0]["tide_weak_rounds"] = 0
		snap_session.roster[0]["tide_apology_state"] = false
		snap_session.roster[1]["tide_weak_rounds"] = 2
		snap_session.roster[1]["tide_apology_state"] = true
		snap_session.roster[1]["stress"] = 37
		var snap: Dictionary = sm.call("capture_session_snapshot", snap_session)
		var snap_rows: Array = snap.get("roster", [])
		_assert_eq(snap_rows.size(), 2, "SAVE sidecar snapshot has 2 roster rows")
		_assert_eq(int((snap_rows[1] as Dictionary).get("tide_weak_rounds", -1)), 2, "SAVE snapshot records tide_weak_rounds")
		_assert_true(bool((snap_rows[1] as Dictionary).get("tide_apology_state", false)), "SAVE snapshot records tide_apology_state")
		_assert_eq(int((snap_rows[0] as Dictionary).get("tide_weak_rounds", -1)), 0, "SAVE snapshot records non-tide hero weak 0")
		snap_session.roster[1]["tide_weak_rounds"] = 0
		snap_session.roster[1]["tide_apology_state"] = false
		snap_session.roster[1]["stress"] = 0
		snap_session.set_supplies(0)
		_assert_true(bool(sm.call("apply_session_snapshot", snap_session, snap)), "SAVE apply_session_snapshot restores sidecar")
		_assert_eq(int(snap_session.roster[1].get("tide_weak_rounds", -1)), 2, "SAVE sidecar restores tide_weak_rounds")
		_assert_true(bool(snap_session.roster[1].get("tide_apology_state", false)), "SAVE sidecar restores tide_apology_state")
		_assert_eq(int(snap_session.roster[1].get("stress", 0)), 37, "SAVE sidecar restores Mingyue stress")
		_assert_eq(int(snap_session.roster[0].get("tide_weak_rounds", -1)), 0, "SAVE sidecar keeps Kai weak 0")
		_assert_eq(snap_session.get_supplies(), 2, "SAVE sidecar restores shared party supplies 2")

	# ---- Future extensibility: adding a third roster entry spawns it in battle without code edits ----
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
	_assert_eq(states.size(), 6, "EXT adding a roster entry spawns it on next battle setup (3 heroes + 3 enemies)")
	_assert_true(states.has(&"hero_99_test"), "EXT new roster member present in battle unit_states")
	_assert_true(live_board.get_unit_cell(&"hero_99_test") != Vector2i(-1, -1), "EXT new roster member placed on board")
	_assert_true(live_board.get_unit_cell(&"hero_99_test") != live_board.get_unit_cell(&"hero_1"), "EXT new roster member does not overlap Kai")
	_assert_true(live_board.get_unit_cell(&"hero_99_test") != live_board.get_unit_cell(&"hero_2"), "EXT new roster member does not overlap Mingyue")
	# Clean teardown back to the 2-hero party.
	session.roster.pop_back()
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	_assert_eq(states.size(), 5, "EXT removing roster entry restores Kai + Mingyue + 3 enemies battle state")
	_assert_true(not states.has(&"hero_99_test") and states.has(&"hero_2"), "EXT removed roster entry no longer placed on board")

	print("=== P2 Party & Companion Contract Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)
