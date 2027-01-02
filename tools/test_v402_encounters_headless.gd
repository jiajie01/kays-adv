extends SceneTree

## V4-02 self-test: data-driven encounter table (schema validation, legacy baseline
## parity, archetype/terrain coverage, lookup fallback) + BattleScene / DungeonMap /
## SaveManager routing integration.

const ENCOUNTERS_PATH := "res://data/encounters/encounters.json"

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


func _assert_false(cond: bool, label: String) -> void:
	_assert_true(not cond, label)


func _raw_table() -> Dictionary:
	var text := FileAccess.get_file_as_string(ENCOUNTERS_PATH)
	var parsed = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


func _sig_of(enc: Dictionary) -> String:
	var parts: Array[String] = []
	for t in enc.get("terrain", []):
		var c: Vector2i = t["cell"]
		parts.append("%d,%d:%d" % [c.x, c.y, int(t["type"])])
	parts.sort()
	return ",".join(parts)


func _run_tests() -> void:
	_test_schema_and_content()
	_test_validation_rejections()
	_test_lookup_and_fallback()
	await _test_battle_scene_integration()
	await _test_dungeon_routing()
	_test_save_sidecar()

	print("=== V4-02 Encounter Table Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _test_schema_and_content() -> void:
	var loaded: Dictionary = EncounterTable.load_all()
	_assert_true(bool(loaded.get("ok", false)), "V4-02 encounter table loads and validates")
	_assert_eq((loaded.get("errors", []) as Array).size(), 0, "V4-02 encounter table has zero schema errors")
	_assert_true(not bool(loaded.get("using_fallback", true)), "V4-02 JSON table is used (not embedded fallback)")
	_assert_eq(StringName(str(loaded.get("default_id", ""))), &"goblin_patrol", "V4-02 default encounter is goblin_patrol")
	var order: Array = loaded.get("order", [])
	_assert_eq(order.size(), 4, "V4-02 four encounters exported")
	_assert_eq(EncounterTable.list_ids().size(), 4, "V4-02 list_ids returns all four")
	var encounters: Dictionary = loaded.get("encounters", {})
	for eid in [&"goblin_patrol", &"shield_outpost", &"crag_skirmishers", &"abyss_cult"]:
		_assert_true(encounters.has(eid), "V4-02 encounter exists: %s" % String(eid))

	# Every encounter is well-formed and enemy deployment is legal.
	var sigs := {}
	var arch_seen := {}
	var total_units := 0
	for eid in encounters:
		var enc: Dictionary = encounters[eid]
		_assert_eq(str(enc.get("kind", "")), "normal", "V4-02 %s kind normal" % String(eid))
		_assert_true(str(enc.get("name", "")) != "", "V4-02 %s has display name" % String(eid))
		var terrain: Array = enc.get("terrain", [])
		_assert_true(terrain.size() >= 3, "V4-02 %s has at least 3 terrain features" % String(eid))
		var terrain_cells := {}
		for t in terrain:
			terrain_cells[t["cell"]] = int(t["type"])
			_assert_true(int(t["type"]) != GridBoard.TerrainType.NORMAL, "V4-02 %s terrain entries are non-normal overrides" % String(eid))
		sigs[_sig_of(enc)] = true
		var units: Array = enc.get("units", [])
		_assert_true(units.size() >= 3 and units.size() <= EncounterTable.MAX_ENEMIES_PER_ENCOUNTER, "V4-02 %s has 3..5 enemies" % String(eid))
		total_units += units.size()
		var cells := {}
		var ids := {}
		for u in units:
			ids[u["id"]] = true
			cells[u["cell"]] = true
			arch_seen[u["archetype"]] = true
			_assert_true(StringName(str(u["archetype"])) in EncounterTable.ARCHETYPES, "V4-02 %s unit archetype registered: %s" % [String(eid), str(u["archetype"])])
			_assert_true(str(u.get("archetype_label", "")) != "", "V4-02 %s unit carries archetype label" % String(eid))
			_assert_eq(int(u["max_hp"]), int(u["hp"]), "V4-02 %s unit starts at full hp" % String(eid))
			_assert_true((u["cell"] as Vector2i).x >= EncounterTable.ENEMY_MIN_COLUMN, "V4-02 %s unit stays on enemy half" % String(eid))
			_assert_true(int(terrain_cells.get(u["cell"], GridBoard.TerrainType.NORMAL)) != GridBoard.TerrainType.WALL, "V4-02 %s unit does not stand on wall" % String(eid))
			_assert_eq(bool(u.get("is_player", true)), false, "V4-02 %s unit is enemy" % String(eid))
		_assert_eq(ids.size(), units.size(), "V4-02 %s unit ids unique" % String(eid))
		_assert_eq(cells.size(), units.size(), "V4-02 %s unit cells unique" % String(eid))
	_assert_true(sigs.size() >= 3, "V4-02 at least 3 distinct terrain layouts across encounters")
	_assert_true(arch_seen.has(&"shield") and arch_seen.has(&"ranged") and arch_seen.has(&"caster"), "V4-02 shield / ranged / caster archetypes all covered")
	_assert_eq(total_units, 12, "V4-02 twelve configured enemies total")

	# V4-52: encounter layer fields live alongside each encounter entry and the
	# schema validator keeps accepting the table (extra keys are ignored).
	var raw_root := _raw_table()
	var raw_by_id := {}
	for raw_entry in raw_root.get("encounters", []):
		if raw_entry is Dictionary:
			raw_by_id[str(raw_entry.get("id", ""))] = raw_entry
	for eid_raw in ["goblin_patrol", "shield_outpost", "crag_skirmishers", "abyss_cult"]:
		var entry_d: Dictionary = raw_by_id.get(eid_raw, {})
		_assert_true(entry_d.has("encounter_mode") and entry_d.has("can_bypass")
			and entry_d.has("bypass_supply_cost") and entry_d.has("ambush_chance"),
			"V4-52 %s carries encounter layer fields" % eid_raw)
		_assert_true(RouteTemplates.ENCOUNTER_MODES.has(str(entry_d.get("encounter_mode", ""))),
			"V4-52 %s encounter_mode is valid" % eid_raw)
		_assert_true(entry_d.get("can_bypass") is bool, "V4-52 %s can_bypass is bool" % eid_raw)
		_assert_true((entry_d.get("bypass_supply_cost") is int or entry_d.get("bypass_supply_cost") is float)
			and int(entry_d.get("bypass_supply_cost", -1)) >= 0, "V4-52 %s bypass_supply_cost non-negative" % eid_raw)
		_assert_true((entry_d.get("ambush_chance") is int or entry_d.get("ambush_chance") is float)
			and float(entry_d.get("ambush_chance", -1.0)) >= 0.0
			and float(entry_d.get("ambush_chance", 9.0)) <= RouteTemplates.AMBUSH_CHANCE_MAX,
			"V4-52 %s ambush_chance in 0..cap" % eid_raw)
	_assert_eq(str(raw_by_id.get("goblin_patrol", {}).get("encounter_mode", "")), "scout_optional",
		"V4-52 goblin_patrol is a scout_optional encounter")
	_assert_true(bool(raw_by_id.get("goblin_patrol", {}).get("can_bypass", false)),
		"V4-52 goblin_patrol can be bypassed")
	_assert_eq(int(raw_by_id.get("goblin_patrol", {}).get("bypass_supply_cost", 0)), 1,
		"V4-52 goblin_patrol bypass costs 1 supply")
	_assert_true(is_equal_approx(float(raw_by_id.get("goblin_patrol", {}).get("ambush_chance", 0.0)), 0.12),
		"V4-52 goblin_patrol ambush chance 0.12")
	_assert_eq(str(raw_by_id.get("crag_skirmishers", {}).get("encounter_mode", "")), "scout_optional",
		"V4-52 crag_skirmishers is scout_optional")
	_assert_true(is_equal_approx(float(raw_by_id.get("crag_skirmishers", {}).get("ambush_chance", 0.0)), 0.15),
		"V4-52 crag_skirmishers ambush chance 0.15")
	_assert_eq(str(raw_by_id.get("shield_outpost", {}).get("encounter_mode", "")), "fixed",
		"V4-52 shield_outpost stays fixed")
	_assert_eq(str(raw_by_id.get("abyss_cult", {}).get("encounter_mode", "")), "fixed",
		"V4-52 abyss_cult stays fixed")
	# The normalized lookup used by BattleScene stays byte-for-byte compatible
	# (encounter layer keys are stripped, combat fields untouched).
	_assert_false(EncounterTable.get_encounter(&"goblin_patrol").has("encounter_mode"),
		"V4-52 EncounterTable normalized output unchanged by layer keys")
	_assert_eq(int(EncounterTable.get_encounter(&"goblin_patrol")["units"][0]["hp"]), 24,
		"V4-52 goblin_patrol unit stats untouched")

	# Specific rosters.
	var shield_units: Array = (encounters[&"shield_outpost"] as Dictionary)["units"]
	var shield_count := 0
	var ranged_count := 0
	for u in shield_units:
		if StringName(str(u["archetype"])) == &"shield":
			shield_count += 1
		elif StringName(str(u["archetype"])) == &"ranged":
			ranged_count += 1
	_assert_eq(shield_count, 2, "V4-02 shield_outpost fields two shield frontliners")
	_assert_eq(ranged_count, 1, "V4-02 shield_outpost fields one ranged thrower")
	var cult_units: Array = (encounters[&"abyss_cult"] as Dictionary)["units"]
	var caster_count := 0
	for u in cult_units:
		if StringName(str(u["archetype"])) == &"caster":
			caster_count += 1
	_assert_eq(caster_count, 2, "V4-02 abyss_cult fields two caster channelers")
	var crag_units: Array = (encounters[&"crag_skirmishers"] as Dictionary)["units"]
	var crag_ranged := 0
	for u in crag_units:
		if StringName(str(u["archetype"])) == &"ranged":
			crag_ranged += 1
	_assert_eq(crag_ranged, 2, "V4-02 crag_skirmishers is ranged-heavy")

	# Legacy baseline parity: exact same enemies, stats, cells and terrain as the old hard-coded setup.
	var base := EncounterTable.get_encounter(&"goblin_patrol")
	_assert_eq(str(base.get("name", "")), "哥布林遭遇战", "V4-02 baseline banner name preserved")
	var base_terrain: Array = base["terrain"]
	_assert_eq(base_terrain.size(), 3, "V4-02 baseline keeps 3 terrain features")
	_assert_eq(base_terrain[0]["cell"], Vector2i(3, 0), "V4-02 baseline terrain[0] cell (3,0)")
	_assert_eq(int(base_terrain[0]["type"]), GridBoard.TerrainType.COVER, "V4-02 baseline (3,0) is COVER")
	_assert_eq(base_terrain[1]["cell"], Vector2i(4, 2), "V4-02 baseline terrain[1] cell (4,2)")
	_assert_eq(int(base_terrain[1]["type"]), GridBoard.TerrainType.HAZARD_SPIKE, "V4-02 baseline (4,2) is HAZARD_SPIKE")
	_assert_eq(base_terrain[2]["cell"], Vector2i(6, 0), "V4-02 baseline terrain[2] cell (6,0)")
	_assert_eq(int(base_terrain[2]["type"]), GridBoard.TerrainType.WALL, "V4-02 baseline (6,0) is WALL")
	var base_units: Array = base["units"]
	_assert_eq(base_units.size(), 3, "V4-02 baseline keeps 3 enemies")
	var expected := [
		{"id": &"enemy_1", "name": "哥布林斥候", "hp": 24, "atk": 8, "speed": 10.0, "cell": Vector2i(5, 0), "archetype": &"skirmisher"},
		{"id": &"enemy_2", "name": "哥布林矛兵", "hp": 30, "atk": 10, "speed": 9.0, "cell": Vector2i(5, 1), "archetype": &"shield"},
		{"id": &"enemy_3", "name": "哥布林头目", "hp": 42, "atk": 12, "speed": 8.0, "cell": Vector2i(6, 2), "archetype": &"bruiser"},
	]
	for i in range(expected.size()):
		var exp: Dictionary = expected[i]
		var got: Dictionary = base_units[i]
		_assert_eq(got["id"], exp["id"], "V4-02 baseline unit[%d] id" % i)
		_assert_eq(str(got["name"]), str(exp["name"]), "V4-02 baseline unit[%d] name" % i)
		_assert_eq(int(got["hp"]), int(exp["hp"]), "V4-02 baseline unit[%d] hp" % i)
		_assert_eq(int(got["max_hp"]), int(exp["hp"]), "V4-02 baseline unit[%d] max_hp" % i)
		_assert_eq(int(got["atk"]), int(exp["atk"]), "V4-02 baseline unit[%d] atk" % i)
		_assert_true(is_equal_approx(float(got["speed"]), float(exp["speed"])), "V4-02 baseline unit[%d] speed" % i)
		_assert_eq(got["cell"], exp["cell"], "V4-02 baseline unit[%d] cell" % i)
		_assert_eq(got["archetype"], exp["archetype"], "V4-02 baseline unit[%d] archetype" % i)
		_assert_eq(int(got["cp"]), 0, "V4-02 baseline unit[%d] cp 0" % i)
		_assert_eq(int(got["stress"]), 0, "V4-02 baseline unit[%d] stress 0" % i)
		_assert_eq(bool(got["is_player"]), false, "V4-02 baseline unit[%d] is_player false" % i)


func _test_validation_rejections() -> void:
	_assert_true(EncounterTable.validate(_raw_table()).is_empty(), "V4-02 raw JSON table passes validation")
	_assert_true(not EncounterTable.validate([1, 2, 3]).is_empty(), "V4-02 non-object root rejected")

	# version mismatch
	var t := _raw_table()
	t["version"] = 99
	_assert_true(_errors_contain(EncounterTable.validate(t), "version must be 1"), "V4-02 wrong schema version rejected")

	# duplicate encounter id
	t = _raw_table()
	t["encounters"][1]["id"] = "goblin_patrol"
	_assert_true(_errors_contain(EncounterTable.validate(t), "duplicate encounter id"), "V4-02 duplicate encounter id rejected")

	# too few encounters
	t = _raw_table()
	t["encounters"] = [t["encounters"][0], t["encounters"][1]]
	_assert_true(_errors_contain(EncounterTable.validate(t), "at least 3 encounters"), "V4-02 fewer than 3 encounters rejected")

	# missing default target
	t = _raw_table()
	t["default_id"] = "ghost_encounter"
	_assert_true(_errors_contain(EncounterTable.validate(t), "default_id"), "V4-02 dangling default_id rejected")

	# unknown archetype
	t = _raw_table()
	t["encounters"][2]["units"][0]["archetype"] = "dragon"
	_assert_true(_errors_contain(EncounterTable.validate(t), "unknown archetype"), "V4-02 unknown archetype rejected")

	# missing required archetype coverage
	t = _raw_table()
	for enc in t["encounters"]:
		for u in enc["units"]:
			if str(u["archetype"]) == "caster":
				u["archetype"] = "skirmisher"
	_assert_true(_errors_contain(EncounterTable.validate(t), "archetype coverage"), "V4-02 missing caster coverage rejected")

	# fewer than 3 distinct terrain layouts
	t = _raw_table()
	for i in range(1, (t["encounters"] as Array).size()):
		t["encounters"][i]["terrain"] = []
	_assert_true(_errors_contain(EncounterTable.validate(t), "distinct terrain"), "V4-02 fewer than 3 distinct terrain layouts rejected")

	# unit on a wall
	t = _raw_table()
	# abyss_cult has wall at (6,2); move caster there
	t["encounters"][3]["units"][2]["cell"] = [6, 2]
	_assert_true(_errors_contain(EncounterTable.validate(t), "stands on a wall"), "V4-02 unit standing on wall rejected")

	# unit in player half
	t = _raw_table()
	t["encounters"][1]["units"][0]["cell"] = [1, 0]
	_assert_true(_errors_contain(EncounterTable.validate(t), "player half"), "V4-02 unit deployed in player half rejected")

	# overlapping unit cells
	t = _raw_table()
	t["encounters"][1]["units"][1]["cell"] = t["encounters"][1]["units"][0]["cell"].duplicate()
	_assert_true(_errors_contain(EncounterTable.validate(t), "overlaps"), "V4-02 overlapping unit cells rejected")

	# unknown terrain type
	t = _raw_table()
	t["encounters"][0]["terrain"][0]["type"] = "lava"
	_assert_true(_errors_contain(EncounterTable.validate(t), "unknown type"), "V4-02 unknown terrain type rejected")

	# out-of-bounds terrain
	t = _raw_table()
	t["encounters"][0]["terrain"][0]["cell"] = [9, 0]
	_assert_true(_errors_contain(EncounterTable.validate(t), "out of bounds"), "V4-02 out-of-bounds terrain cell rejected")

	# duplicate terrain cell
	t = _raw_table()
	t["encounters"][0]["terrain"][1]["cell"] = t["encounters"][0]["terrain"][0]["cell"].duplicate()
	_assert_true(_errors_contain(EncounterTable.validate(t), "duplicate cell"), "V4-02 duplicate terrain cell rejected")

	# bad stats
	t = _raw_table()
	t["encounters"][0]["units"][0]["hp"] = 0
	_assert_true(_errors_contain(EncounterTable.validate(t), "invalid hp/max_hp"), "V4-02 non-positive hp rejected")
	t = _raw_table()
	t["encounters"][0]["units"][0]["speed"] = 0.0
	_assert_true(_errors_contain(EncounterTable.validate(t), "invalid speed"), "V4-02 non-positive speed rejected")
	t = _raw_table()
	t["encounters"][0]["units"][0]["atk"] = -3
	_assert_true(_errors_contain(EncounterTable.validate(t), "invalid atk"), "V4-02 negative atk rejected")

	# missing name and reserved id
	t = _raw_table()
	t["encounters"][0]["units"][0]["name"] = "  "
	_assert_true(_errors_contain(EncounterTable.validate(t), "missing name"), "V4-02 blank unit name rejected")
	t = _raw_table()
	t["encounters"][0]["units"][0]["id"] = "hero_9"
	_assert_true(_errors_contain(EncounterTable.validate(t), "reserved unit id"), "V4-02 reserved unit id rejected")
	t = _raw_table()
	t["encounters"][0]["units"][2]["id"] = "enemy_1"
	_assert_true(_errors_contain(EncounterTable.validate(t), "duplicate unit id"), "V4-02 duplicate unit id rejected")

	# too many enemies
	t = _raw_table()
	t["encounters"][0]["units"].append({"id": "enemy_4", "name": "哥布林杂兵", "archetype": "skirmisher", "hp": 10, "atk": 5, "speed": 9.0, "cell": [6, 1]})
	t["encounters"][0]["units"].append({"id": "enemy_5", "name": "哥布林杂兵", "archetype": "skirmisher", "hp": 10, "atk": 5, "speed": 9.0, "cell": [5, 2]})
	t["encounters"][0]["units"].append({"id": "enemy_6", "name": "哥布林杂兵", "archetype": "skirmisher", "hp": 10, "atk": 5, "speed": 9.0, "cell": [4, 1]})
	_assert_true(_errors_contain(EncounterTable.validate(t), "too many enemies"), "V4-02 more than 5 enemies rejected")


func _errors_contain(errors: Array, needle: String) -> bool:
	for e in errors:
		if str(e).contains(needle):
			return true
	return false


func _test_lookup_and_fallback() -> void:
	_assert_eq(EncounterTable.default_id(), &"goblin_patrol", "V4-02 default_id() reads default encounter")
	var shield := EncounterTable.get_encounter(&"shield_outpost")
	_assert_eq(shield["id"], &"shield_outpost", "V4-02 lookup shield_outpost by id")
	_assert_eq(str(shield["name"]), "哨所·盾卫阵", "V4-02 shield_outpost name")
	var first: Dictionary = shield["units"][0]
	_assert_eq(str(first["name"]), "哥布林盾卫", "V4-02 shield_outpost first unit name")
	_assert_eq(first["archetype"], &"shield", "V4-02 shield_outpost first unit archetype shield")
	_assert_eq(str(first["archetype_label"]), "前排盾", "V4-02 shield archetype label")
	_assert_eq(int(first["hp"]), 40, "V4-02 shield_outpost first unit hp 40")
	_assert_eq(int(first["atk"]), 9, "V4-02 shield_outpost first unit atk 9")
	_assert_true(is_equal_approx(float(first["speed"]), 8.0), "V4-02 shield_outpost first unit speed 8.0")
	_assert_eq(first["cell"], Vector2i(4, 1), "V4-02 shield_outpost first unit cell (4,1)")

	var cult := EncounterTable.get_encounter(&"abyss_cult")
	_assert_eq(cult["units"][1]["archetype"], &"caster", "V4-02 abyss_cult second unit archetype caster")
	_assert_eq(str(cult["units"][1]["archetype_label"]), "读条怪", "V4-02 caster archetype label")
	_assert_true(int(cult["units"][1]["atk"]) > int(cult["units"][0]["atk"]), "V4-02 caster out-hits the shield escort")

	var crag := EncounterTable.get_encounter(&"crag_skirmishers")
	_assert_eq(crag["units"][0]["archetype"], &"ranged", "V4-02 crag_skirmishers leads with ranged thrower")
	_assert_eq(str(crag["units"][0]["archetype_label"]), "远程", "V4-02 ranged archetype label")
	var crag_terrain: Array = crag["terrain"]
	var spike_cells := 0
	var fire_cells := 0
	for t in crag_terrain:
		if int(t["type"]) == GridBoard.TerrainType.HAZARD_SPIKE:
			spike_cells += 1
		elif int(t["type"]) == GridBoard.TerrainType.HAZARD_FIRE:
			fire_cells += 1
	_assert_eq(spike_cells, 2, "V4-02 crag_skirmishers has two spike hazards")
	_assert_eq(fire_cells, 1, "V4-02 crag_skirmishers has one fire hazard")

	# Empty / unknown ids fall back to default baseline.
	_assert_eq(EncounterTable.get_encounter(&"")["id"], &"goblin_patrol", "V4-02 empty id falls back to default baseline")
	_assert_eq(EncounterTable.get_encounter(&"does_not_exist")["id"], &"goblin_patrol", "V4-02 unknown id falls back to default baseline")

	# Missing file uses embedded legacy fallback without crashing.
	var loaded: Dictionary = EncounterTable.load_all("res://data/encounters/missing.json")
	_assert_true(not bool(loaded.get("ok", true)), "V4-02 missing file reports not ok")
	_assert_true(bool(loaded.get("using_fallback", false)), "V4-02 missing file flags embedded fallback")
	_assert_true((loaded.get("errors", []) as Array).size() > 0, "V4-02 missing file reports an error")
	_assert_eq(StringName(str(loaded.get("default_id", ""))), &"goblin_patrol", "V4-02 missing file fallback default id")
	var fallback := EncounterTable.get_encounter(&"shield_outpost", "res://data/encounters/missing.json")
	_assert_eq(str(fallback["name"]), "哥布林遭遇战", "V4-02 missing file lookup returns embedded baseline")
	_assert_eq((fallback["units"] as Array).size(), 3, "V4-02 embedded baseline has 3 units")

	# default_terrain mirrors baseline (used by boss battles).
	var dterrain := EncounterTable.default_terrain()
	_assert_eq(dterrain.size(), 3, "V4-02 default_terrain returns baseline terrain")
	_assert_eq(dterrain[0]["cell"], Vector2i(3, 0), "V4-02 default_terrain[0] cell (3,0)")


func _test_battle_scene_integration() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var screens: Dictionary = main.get("screens")
	var session: GameSession = main.get("session")
	var battle: Control = screens[&"battle"]
	var banner: Label = battle.get("_banner_label")

	# ---- default baseline (empty pending id) ----
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	battle.call("reset_battle")
	await process_frame
	_assert_eq(StringName(str(battle.get("encounter_id"))), &"goblin_patrol", "V4-02 empty pending id loads default baseline encounter")
	_assert_true(banner.text.contains("哥布林遭遇战"), "V4-02 baseline banner keeps 哥布林遭遇战 title")
	var states: Dictionary = battle.get("unit_states")
	_assert_eq(states.size(), 5, "V4-02 baseline battle has 5 units (2 heroes + 3 enemies)")
	_assert_eq(int(states[&"enemy_1"]["hp"]), 24, "V4-02 baseline enemy_1 hp 24")
	_assert_eq(int(states[&"enemy_2"]["hp"]), 30, "V4-02 baseline enemy_2 hp 30")
	_assert_eq(int(states[&"enemy_3"]["hp"]), 42, "V4-02 baseline enemy_3 hp 42")
	_assert_eq(states[&"enemy_1"]["archetype"], &"skirmisher", "V4-02 baseline enemy_1 archetype skirmisher")
	_assert_eq(states[&"enemy_2"]["archetype"], &"shield", "V4-02 baseline enemy_2 archetype shield")
	_assert_eq(states[&"enemy_3"]["archetype"], &"bruiser", "V4-02 baseline enemy_3 archetype bruiser")
	var board: GridBoard = battle.get("board")
	_assert_eq(board.get_terrain(Vector2i(3, 0)), GridBoard.TerrainType.COVER, "V4-02 baseline cover at (3,0)")
	_assert_eq(board.get_terrain(Vector2i(4, 2)), GridBoard.TerrainType.HAZARD_SPIKE, "V4-02 baseline spike at (4,2)")
	_assert_eq(board.get_terrain(Vector2i(6, 0)), GridBoard.TerrainType.WALL, "V4-02 baseline wall at (6,0)")
	_assert_eq(board.get_terrain(Vector2i(2, 2)), GridBoard.TerrainType.NORMAL, "V4-02 baseline normal at (2,2)")
	_assert_eq(board.get_unit_cell(&"enemy_1"), Vector2i(5, 0), "V4-02 baseline enemy_1 at (5,0)")
	_assert_eq(board.get_unit_cell(&"enemy_2"), Vector2i(5, 1), "V4-02 baseline enemy_2 at (5,1)")
	_assert_eq(board.get_unit_cell(&"enemy_3"), Vector2i(6, 2), "V4-02 baseline enemy_3 at (6,2)")

	# ---- shield_outpost: cover, wall and spike terrain replace the baseline layout ----
	session.pending_encounter_id = &"shield_outpost"
	battle.call("reset_battle")
	await process_frame
	_assert_eq(StringName(str(battle.get("encounter_id"))), &"shield_outpost", "V4-02 pending shield_outpost loads configured encounter")
	_assert_true(banner.text.contains("哨所·盾卫阵"), "V4-02 banner shows configured encounter name")
	states = battle.get("unit_states")
	_assert_eq(states.size(), 5, "V4-02 shield_outpost battle has 5 units")
	_assert_eq(str(states[&"enemy_1"]["name"]), "哥布林盾卫", "V4-02 shield_outpost enemy_1 name")
	_assert_eq(states[&"enemy_1"]["archetype"], &"shield", "V4-02 shield_outpost enemy_1 archetype")
	_assert_eq(str(states[&"enemy_1"]["archetype_label"]), "前排盾", "V4-02 shield_outpost enemy_1 label")
	_assert_eq(int(states[&"enemy_1"]["hp"]), 40, "V4-02 shield_outpost enemy_1 hp 40")
	_assert_eq(int(states[&"enemy_2"]["hp"]), 34, "V4-02 shield_outpost enemy_2 hp 34")
	_assert_eq(str(states[&"enemy_3"]["name"]), "哥布林投石手", "V4-02 shield_outpost enemy_3 name")
	_assert_eq(states[&"enemy_3"]["archetype"], &"ranged", "V4-02 shield_outpost enemy_3 archetype ranged")
	_assert_eq(int(states[&"enemy_3"]["atk"]), 12, "V4-02 shield_outpost enemy_3 atk 12")
	_assert_true(is_equal_approx(float(states[&"enemy_3"]["speed"]), 11.5), "V4-02 shield_outpost enemy_3 speed 11.5")
	_assert_eq(bool(states[&"enemy_1"].get("is_player", true)), false, "V4-02 config enemy marked is_player false")
	_assert_eq(int(states[&"enemy_1"].get("cp", -1)), 0, "V4-02 config enemy defaults cp 0")
	board = battle.get("board")
	_assert_eq(board.get_unit_cell(&"enemy_1"), Vector2i(4, 1), "V4-02 shield_outpost enemy_1 placed at (4,1)")
	_assert_eq(board.get_unit_cell(&"enemy_2"), Vector2i(4, 0), "V4-02 shield_outpost enemy_2 placed at (4,0)")
	_assert_eq(board.get_unit_cell(&"enemy_3"), Vector2i(6, 2), "V4-02 shield_outpost enemy_3 placed at (6,2)")
	_assert_eq(board.get_terrain(Vector2i(4, 0)), GridBoard.TerrainType.COVER, "V4-02 shield_outpost cover at (4,0)")
	_assert_eq(board.get_terrain(Vector2i(4, 1)), GridBoard.TerrainType.COVER, "V4-02 shield_outpost cover at (4,1)")
	_assert_eq(board.get_terrain(Vector2i(6, 1)), GridBoard.TerrainType.WALL, "V4-02 shield_outpost wall at (6,1)")
	_assert_eq(board.get_terrain(Vector2i(3, 2)), GridBoard.TerrainType.HAZARD_SPIKE, "V4-02 shield_outpost spike at (3,2)")
	_assert_eq(board.get_terrain(Vector2i(6, 0)), GridBoard.TerrainType.NORMAL, "V4-02 shield_outpost has no stale baseline wall at (6,0)")
	_assert_eq(board.get_terrain(Vector2i(3, 0)), GridBoard.TerrainType.NORMAL, "V4-02 shield_outpost has no stale baseline cover at (3,0)")
	_assert_eq(board.get_terrain(Vector2i(4, 2)), GridBoard.TerrainType.NORMAL, "V4-02 shield_outpost has no stale baseline spike at (4,2)")
	var at_queue: ATQueue = battle.get("at_queue")
	_assert_true(not at_queue.get_entry_snapshot(&"enemy_1").is_empty(), "V4-02 shield_outpost enemy_1 registered in AT queue")
	_assert_true(not at_queue.get_entry_snapshot(&"enemy_3").is_empty(), "V4-02 shield_outpost enemy_3 registered in AT queue")
	_assert_eq(int((board._occupants as Dictionary).size()), 5, "V4-02 shield_outpost board occupants 5")

	# ---- unknown pending id falls back to default baseline ----
	session.pending_encounter_id = &"ghost_encounter"
	battle.call("reset_battle")
	await process_frame
	_assert_eq(StringName(str(battle.get("encounter_id"))), &"goblin_patrol", "V4-02 unknown pending id falls back to baseline")
	_assert_true(banner.text.contains("哥布林遭遇战"), "V4-02 fallback banner shows baseline title")

	# ---- abyss_cult: caster channelers + fire hazard ----
	session.pending_encounter_id = &"abyss_cult"
	battle.call("reset_battle")
	await process_frame
	_assert_eq(StringName(str(battle.get("encounter_id"))), &"abyss_cult", "V4-02 pending abyss_cult loads configured encounter")
	states = battle.get("unit_states")
	_assert_eq(states[&"enemy_2"]["archetype"], &"caster", "V4-02 abyss_cult enemy_2 archetype caster")
	_assert_eq(str(states[&"enemy_2"]["archetype_label"]), "读条怪", "V4-02 abyss_cult enemy_2 label 读条怪")
	_assert_eq(int(states[&"enemy_2"]["atk"]), 15, "V4-02 abyss_cult enemy_2 atk 15")
	_assert_eq(int(states[&"enemy_1"]["hp"]), 36, "V4-02 abyss_cult shield escort hp 36")
	board = battle.get("board")
	_assert_eq(board.get_terrain(Vector2i(5, 1)), GridBoard.TerrainType.HAZARD_FIRE, "V4-02 abyss_cult fire hazard at (5,1)")
	_assert_eq(board.get_terrain(Vector2i(6, 2)), GridBoard.TerrainType.WALL, "V4-02 abyss_cult wall at (6,2)")

	# ---- boss battle keeps baseline terrain and ignores pending_encounter_id ----
	session.pending_encounter_id = &"shield_outpost"
	session.pending_boss_id = &"boss_abyss_warden"
	battle.call("reset_battle")
	await process_frame
	_assert_true(battle.get("boss_phase") != null, "V4-02 boss battle still attaches phase controller")
	_assert_eq(String(battle.get("encounter_id")), "", "V4-02 boss battle does not load a normal encounter")
	_assert_true(banner.text.contains("终末守望者"), "V4-02 boss banner keeps 终末守望者 title")
	states = battle.get("unit_states")
	_assert_true(states.has(&"boss_abyss_warden") and not states.has(&"enemy_1"), "V4-02 boss battle keeps boss + adds instead of encounter units")
	board = battle.get("board")
	_assert_eq(board.get_terrain(Vector2i(3, 0)), GridBoard.TerrainType.COVER, "V4-02 boss keeps baseline cover (3,0)")
	_assert_eq(board.get_terrain(Vector2i(4, 2)), GridBoard.TerrainType.HAZARD_SPIKE, "V4-02 boss keeps baseline spike (4,2)")
	_assert_eq(board.get_terrain(Vector2i(6, 0)), GridBoard.TerrainType.WALL, "V4-02 boss keeps baseline wall (6,0)")
	_assert_eq(board.get_terrain(Vector2i(4, 1)), GridBoard.TerrainType.NORMAL, "V4-02 boss terrain does not leak pending encounter cover")

	# Clean up: back to default baseline for any later test.
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	main.queue_free()
	await process_frame


func _test_dungeon_routing() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var screens: Dictionary = main.get("screens")
	var session: GameSession = main.get("session")
	var dungeon: Control = screens[&"dungeon"]
	var battle: Control = screens[&"battle"]

	# Node 0 battle node has no encounter_id -> routing clears stale id and baseline loads.
	session.battle_session_active = false
	session.pending_boss_id = &""
	session.pending_encounter_id = &"abyss_cult"
	session.current_node = -1
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), 0, "V4-02 advance reaches node 0 battle")
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "V4-02 node 0 opens battle screen")
	_assert_eq(String(session.pending_encounter_id), "", "V4-02 battle node without encounter_id clears stale pending id")
	_assert_true(session.pending_boss_id == &"", "V4-02 node 0 battle has no pending boss")
	_assert_eq(StringName(str(battle.get("encounter_id"))), &"goblin_patrol", "V4-02 node 0 battle uses baseline encounter")
	_assert_eq((battle.get("unit_states") as Dictionary).size(), 5, "V4-02 node 0 battle has 5 units")
	_assert_eq(str((battle.get("unit_states") as Dictionary)[&"enemy_1"]["name"]), "哥布林斥候", "V4-02 node 0 battle keeps baseline enemies")

	# Retreat clears the pending encounter id.
	battle.call("_on_retreat")
	await process_frame
	_assert_eq(String(session.pending_encounter_id), "", "V4-02 retreat clears pending encounter id")
	_assert_eq(StringName(main.get("current_screen_id")), &"dungeon", "V4-02 retreat returns to dungeon")

	# Node 2 (哨所·守卫) routes to shield_outpost.
	session.current_node = 1
	await process_frame
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), 2, "V4-02 advance reaches node 2 battle")
	_assert_eq(session.pending_encounter_id, &"shield_outpost", "V4-02 node 2 arms shield_outpost encounter")
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "V4-02 node 2 opens battle screen")
	_assert_eq(StringName(str(battle.get("encounter_id"))), &"shield_outpost", "V4-02 node 2 battle loads shield_outpost")
	var states: Dictionary = battle.get("unit_states")
	_assert_eq(states.size(), 5, "V4-02 node 2 battle has 5 units")
	_assert_eq(str(states[&"enemy_1"]["name"]), "哥布林盾卫", "V4-02 node 2 battle fields shield guards")
	_assert_eq(states[&"enemy_3"]["archetype"], &"ranged", "V4-02 node 2 battle fields ranged thrower")
	battle.call("_on_retreat")
	await process_frame
	_assert_eq(String(session.pending_encounter_id), "", "V4-02 second retreat clears pending encounter id")

	# Camp ambush routes to crag_skirmishers (flat base chance, no light scaling).
	var probe := RandomNumberGenerator.new()
	var ambush_seed := -1
	for s in range(1, 500):
		probe.seed = s
		if probe.randf() < 0.3:
			ambush_seed = s
			break
	_assert_true(ambush_seed > 0, "V4-02 found deterministic ambush seed")
	session.current_node = 0
	session.light_system.light = 10
	session.set_supplies(5)
	session.battle_session_active = false
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("set_ambush_seed", ambush_seed)
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), 1, "V4-02 ambush test enters camp node")
	_assert_eq(StringName(main.get("current_screen_id")), &"battle", "V4-02 camp ambush opens battle screen")
	_assert_eq(session.pending_encounter_id, &"crag_skirmishers", "V4-02 camp ambush arms crag_skirmishers encounter")
	_assert_eq(StringName(str(battle.get("encounter_id"))), &"crag_skirmishers", "V4-02 ambush battle loads crag_skirmishers")
	states = battle.get("unit_states")
	_assert_eq(states.size(), 5, "V4-02 ambush battle has 5 units")
	_assert_eq(states[&"enemy_1"]["archetype"], &"ranged", "V4-02 ambush battle fields ranged throwers")
	_assert_eq(str(states[&"enemy_2"]["name"]), "哥布林斥候", "V4-02 ambush battle fields skirmisher")
	var board: GridBoard = battle.get("board")
	_assert_eq(board.get_terrain(Vector2i(3, 0)), GridBoard.TerrainType.HAZARD_SPIKE, "V4-02 ambush terrain has spike at (3,0)")
	_assert_eq(board.get_terrain(Vector2i(2, 1)), GridBoard.TerrainType.COVER, "V4-02 ambush terrain has cover at (2,1)")
	battle.call("_on_retreat")
	await process_frame

	main.queue_free()
	await process_frame


func _test_save_sidecar() -> void:
	var sm: Node = root.get_node_or_null("SaveManager")
	_assert_true(sm != null, "V4-02 SaveManager autoload exists")
	if sm == null:
		return
	var session := GameSession.new()
	session.pending_encounter_id = &"abyss_cult"
	var snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_true(snap.has("pending_encounter_id"), "V4-02 sidecar snapshot stores pending_encounter_id")
	_assert_eq(str(snap.get("pending_encounter_id", "")), "abyss_cult", "V4-02 sidecar snapshot carries selected encounter id")
	var target := GameSession.new()
	target.pending_encounter_id = &"goblin_patrol"
	var ok: bool = bool(sm.call("apply_session_snapshot", target, snap))
	_assert_true(ok, "V4-02 sidecar snapshot applies cleanly")
	_assert_eq(target.pending_encounter_id, &"abyss_cult", "V4-02 sidecar restore returns pending_encounter_id")

	# Legacy sidecar without the new key restores empty (default baseline).
	var legacy := snap.duplicate(true)
	legacy.erase("pending_encounter_id")
	target.pending_encounter_id = &"shield_outpost"
	_assert_true(bool(sm.call("apply_session_snapshot", target, legacy)), "V4-02 legacy sidecar without key still applies")
	_assert_eq(String(target.pending_encounter_id), "", "V4-02 legacy sidecar resets pending encounter id to default")

	# V4-52: encounter history + bypass tally are Cycle Local sidecar fields.
	var layer_session := GameSession.new()
	layer_session.set_meta("encounter_history", [
		{"cycle": 1, "route": "twin_city_road", "node": "forest_patrol_1", "action": "bypassed"},
		{"cycle": 1, "route": "twin_city_road", "node": "forest_ambush_2", "action": "defeated"},
	])
	layer_session.set_meta("bypass_count", 3)
	var layer_snap: Dictionary = sm.call("capture_session_snapshot", layer_session)
	_assert_true(layer_snap.has("encounter_history"), "V4-52 sidecar snapshot stores encounter_history")
	_assert_true(layer_snap.has("bypass_count"), "V4-52 sidecar snapshot stores bypass_count")
	_assert_eq((layer_snap.get("encounter_history", []) as Array).size(), 2,
		"V4-52 encounter_history keeps both entries")
	_assert_eq(int(layer_snap.get("bypass_count", 0)), 3, "V4-52 bypass_count captured")
	_assert_true(sm.call("validate_sidecar_isolation", layer_snap) == &"",
		"V4-52 layer fields keep sidecar isolation valid")
	var layer_restored := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", layer_restored, layer_snap)),
		"V4-52 layer sidecar applies cleanly")
	_assert_eq((layer_restored.get_meta("encounter_history", []) as Array).size(), 2,
		"V4-52 encounter_history restored")
	_assert_eq(str((layer_restored.get_meta("encounter_history", []) as Array)[0].get("node", "")),
		"forest_patrol_1", "V4-52 restored history keeps node id")
	_assert_eq(int(layer_restored.get_meta("bypass_count", 0)), 3, "V4-52 bypass_count restored")
	# Damaged / legacy payloads sanitize to safe defaults instead of failing the load.
	var legacy_layer := layer_snap.duplicate(true)
	legacy_layer.erase("encounter_history")
	legacy_layer.erase("bypass_count")
	legacy_layer["bypass_count"] = "oops"
	legacy_layer["encounter_history"] = [{"action": "bogus", "route": "x", "node": "y"}, 42]
	var layer_legacy_target := GameSession.new()
	layer_legacy_target.set_meta("encounter_history", [{"cycle": 9, "route": "old", "node": "n", "action": "defeated"}])
	layer_legacy_target.set_meta("bypass_count", 7)
	_assert_true(bool(sm.call("apply_session_snapshot", layer_legacy_target, legacy_layer)),
		"V4-52 malformed layer fields never fail the load")
	_assert_eq((layer_legacy_target.get_meta("encounter_history", [1]) as Array).size(), 0,
		"V4-52 malformed history entries are dropped")
	_assert_eq(int(layer_legacy_target.get_meta("bypass_count", 7)), 0,
		"V4-52 malformed bypass_count falls back to 0")
