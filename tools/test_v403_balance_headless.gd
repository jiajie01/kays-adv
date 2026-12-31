extends SceneTree

## V4-03 self-test: solo/duo party scaling + boss curve sanity. Verifies the
## `party_scaling` tiers (1-hero mercy tier, 2-hero neutral baseline), scaling
## math on normal encounters and boss + adds, schema rejections, the re-checked
## boss phase curve (100 HP / 8 ATK / 14 HP / 5 ATK adds, P2 1.08 / P3 1.18 /
## counter 1.2) and that BattleScene applies the right tier for 1-hero and
## 2-hero parties. Balance outcome evidence lives in docs (simulator report);
## this gate only locks the data contracts and low-party counter tolerance.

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


func _assert_almost(actual: float, expected: float, label: String) -> void:
	if absf(actual - expected) <= 0.0001:
		_passed += 1
	else:
		_failures.append("%s (expected=%s, actual=%s)" % [label, str(expected), str(actual)])


func _raw_table() -> Dictionary:
	var text := FileAccess.get_file_as_string(ENCOUNTERS_PATH)
	var parsed = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


func _errors_contain(errors: Array, needle: String) -> bool:
	for e in errors:
		if str(e).contains(needle):
			return true
	return false


func _run_tests() -> void:
	_test_scaling_tiers()
	_test_scaling_validation()
	_test_boss_curve_constants()
	await _test_battle_setup_by_party_size()

	print("=== V4-03 Balance Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _test_scaling_tiers() -> void:
	var tiers: Array = EncounterTable.party_scaling_table()
	_assert_eq(tiers.size(), 2, "V4-03 party_scaling defines two tiers (solo + duo baseline)")

	var solo: Dictionary = EncounterTable.scaling_for(1)
	_assert_eq(int(solo.get("party_size", 0)), 1, "V4-03 solo tier selected for party_size 1")
	_assert_almost(float(solo.get("enemy_hp_mult", 0.0)), 0.60, "V4-03 solo tier enemy HP x0.60")
	_assert_almost(float(solo.get("enemy_atk_mult", 0.0)), 0.60, "V4-03 solo tier enemy ATK x0.60")
	_assert_almost(float(solo.get("boss_hp_mult", 0.0)), 0.70, "V4-03 solo tier boss HP x0.70")
	_assert_almost(float(solo.get("boss_atk_mult", 0.0)), 0.60, "V4-03 solo tier boss ATK x0.60")
	_assert_eq(int(solo.get("boss_add_count", -1)), 1, "V4-03 solo boss fields one add")

	var duo: Dictionary = EncounterTable.scaling_for(2)
	_assert_eq(int(duo.get("party_size", 0)), 2, "V4-03 duo tier selected for party_size 2")
	_assert_almost(float(duo.get("enemy_hp_mult", 0.0)), 1.0, "V4-03 duo tier enemy HP is neutral x1.0")
	_assert_almost(float(duo.get("enemy_atk_mult", 0.0)), 1.0, "V4-03 duo tier enemy ATK is neutral x1.0")
	_assert_almost(float(duo.get("boss_hp_mult", 0.0)), 1.0, "V4-03 duo tier boss HP is neutral x1.0")
	_assert_almost(float(duo.get("boss_atk_mult", 0.0)), 1.0, "V4-03 duo tier boss ATK is neutral x1.0")
	_assert_eq(int(duo.get("boss_add_count", -1)), 2, "V4-03 duo boss keeps both adds")

	# Larger parties fall back to the largest tier not exceeding party_size (neutral 2-hero baseline).
	_assert_eq(int(EncounterTable.scaling_for(3).get("party_size", 0)), 2, "V4-03 3-hero party falls back to duo baseline tier")
	_assert_eq(int(EncounterTable.scaling_for(8).get("party_size", 0)), 2, "V4-03 8-hero party falls back to duo baseline tier")
	# Degenerate party_size 0 falls back to the smallest defined tier (solo mercy tier).
	_assert_eq(int(EncounterTable.scaling_for(0).get("party_size", 0)), 1, "V4-03 party_size 0 falls back to smallest tier")

	# scaling_for returns copies: mutating the result must not poison later lookups.
	solo["enemy_hp_mult"] = 9.0
	_assert_almost(float(EncounterTable.scaling_for(1).get("enemy_hp_mult", 0.0)), 0.60, "V4-03 scaling_for returns a defensive copy")

	# ---- normal encounter scaling: goblin_patrol (24/30/42 HP, 8/10/12 ATK) ----
	var patrol: Dictionary = EncounterTable.get_encounter(&"goblin_patrol")
	var raw_units: Array = patrol.get("units", [])
	var solo_units: Array = EncounterTable.apply_scaling_to_units(raw_units, 1)
	_assert_eq(solo_units.size(), 3, "V4-03 solo patrol keeps all three enemies")
	_assert_eq(int(solo_units[0]["hp"]), 14, "V4-03 solo goblin scout HP 24 -> 14")
	_assert_eq(int(solo_units[0]["max_hp"]), 14, "V4-03 solo goblin scout max_hp 14")
	_assert_eq(int(solo_units[1]["hp"]), 18, "V4-03 solo goblin spear HP 30 -> 18")
	_assert_eq(int(solo_units[2]["hp"]), 25, "V4-03 solo goblin chief HP 42 -> 25")
	_assert_eq(int(solo_units[0]["atk"]), 5, "V4-03 solo goblin scout ATK 8 -> 5")
	_assert_eq(int(solo_units[1]["atk"]), 6, "V4-03 solo goblin spear ATK 10 -> 6")
	_assert_eq(int(solo_units[2]["atk"]), 7, "V4-03 solo goblin chief ATK 12 -> 7")
	_assert_eq(int(solo_units[2]["hp"]) + int(solo_units[0]["hp"]) + int(solo_units[1]["hp"]), 57, "V4-03 solo patrol total HP 96 -> 57")
	_assert_eq(str(solo_units[0]["name"]), "哥布林斥候", "V4-03 solo scaling keeps unit name")
	_assert_eq(solo_units[0]["archetype"], &"skirmisher", "V4-03 solo scaling keeps archetype")
	_assert_eq(solo_units[0]["cell"], Vector2i(5, 0), "V4-03 solo scaling keeps deployment cell")
	_assert_eq(int(raw_units[0]["hp"]), 24, "V4-03 solo scaling does not mutate the source units")
	_assert_eq(int(raw_units[0]["atk"]), 8, "V4-03 solo scaling does not mutate source ATK")

	var duo_units: Array = EncounterTable.apply_scaling_to_units(raw_units, 2)
	_assert_eq(int(duo_units[0]["hp"]), 24, "V4-03 duo patrol enemy_1 HP stays baseline 24")
	_assert_eq(int(duo_units[1]["hp"]), 30, "V4-03 duo patrol enemy_2 HP stays baseline 30")
	_assert_eq(int(duo_units[2]["hp"]), 42, "V4-03 duo patrol enemy_3 HP stays baseline 42")
	_assert_eq(int(duo_units[0]["atk"]), 8, "V4-03 duo patrol enemy_1 ATK stays baseline 8")
	_assert_eq(int(duo_units[1]["atk"]), 10, "V4-03 duo patrol enemy_2 ATK stays baseline 10")
	_assert_eq(int(duo_units[2]["atk"]), 12, "V4-03 duo patrol enemy_3 ATK stays baseline 12")

	# Rounding spot checks on the other encounters at solo tier.
	var outpost_units: Array = EncounterTable.apply_scaling_to_units(EncounterTable.get_encounter(&"shield_outpost").get("units", []), 1)
	_assert_eq(int(outpost_units[0]["hp"]), 24, "V4-03 solo shield outpost unit1 HP 40 -> 24")
	_assert_eq(int(outpost_units[1]["hp"]), 20, "V4-03 solo shield outpost unit2 HP 34 -> 20")
	_assert_eq(int(outpost_units[2]["hp"]), 11, "V4-03 solo shield outpost thrower HP 18 -> 11")
	_assert_eq(int(outpost_units[0]["atk"]), 5, "V4-03 solo shield outpost unit1 ATK 9 -> 5")
	_assert_eq(int(outpost_units[2]["atk"]), 7, "V4-03 solo shield outpost thrower ATK 12 -> 7")
	var cult_units: Array = EncounterTable.apply_scaling_to_units(EncounterTable.get_encounter(&"abyss_cult").get("units", []), 1)
	_assert_eq(int(cult_units[1]["hp"]), 13, "V4-03 solo abyss cult caster HP 22 -> 13")
	_assert_eq(int(cult_units[1]["atk"]), 9, "V4-03 solo abyss cult caster1 ATK 15 -> 9")
	_assert_eq(int(cult_units[2]["atk"]), 8, "V4-03 solo abyss cult caster2 ATK 14 -> 8")

	# ---- boss + adds scaling against the V4-03 curve ----
	var boss_def: Dictionary = BossPhaseController.get_boss_definition(&"boss_abyss_warden")
	var add_defs: Array = BossPhaseController.get_boss_adds(&"boss_abyss_warden")
	var duo_boss: Dictionary = EncounterTable.apply_scaling_to_boss(boss_def, add_defs, 2)
	_assert_eq(int(duo_boss["boss"]["hp"]), 100, "V4-03 duo boss HP stays baseline 100")
	_assert_eq(int(duo_boss["boss"]["atk"]), 8, "V4-03 duo boss ATK stays baseline 8")
	_assert_eq((duo_boss["adds"] as Array).size(), 2, "V4-03 duo boss fields both adds")
	_assert_eq(int(duo_boss["adds"][0]["hp"]), 14, "V4-03 duo boss add1 HP 14")
	_assert_eq(int(duo_boss["adds"][0]["atk"]), 5, "V4-03 duo boss add1 ATK 5")

	var solo_boss: Dictionary = EncounterTable.apply_scaling_to_boss(boss_def, add_defs, 1)
	_assert_eq(int(solo_boss["boss"]["hp"]), 70, "V4-03 solo boss HP 100 -> 70")
	_assert_eq(int(solo_boss["boss"]["max_hp"]), 70, "V4-03 solo boss max_hp 70")
	_assert_eq(int(solo_boss["boss"]["atk"]), 5, "V4-03 solo boss ATK 8 -> 5")
	_assert_eq(solo_boss["boss"]["cell"], Vector2i(5, 1), "V4-03 solo boss keeps cell (5,1)")
	_assert_eq((solo_boss["adds"] as Array).size(), 1, "V4-03 solo boss fields exactly one add")
	_assert_eq(int(solo_boss["adds"][0]["hp"]), 10, "V4-03 solo boss add HP 14 -> 10")
	_assert_eq(int(solo_boss["adds"][0]["atk"]), 3, "V4-03 solo boss add ATK 5 -> 3")
	_assert_eq(solo_boss["adds"][0]["cell"], Vector2i(5, 0), "V4-03 solo boss add keeps cell (5,0)")
	_assert_eq(int((solo_boss["scaling"] as Dictionary).get("party_size", 0)), 1, "V4-03 apply_scaling_to_boss reports the applied tier")
	_assert_eq(int(boss_def["hp"]), 100, "V4-03 boss scaling does not mutate boss definition")
	_assert_eq((add_defs as Array).size(), 2, "V4-03 boss scaling does not mutate add definitions")


func _test_scaling_validation() -> void:
	_assert_true(EncounterTable.validate(_raw_table()).is_empty(), "V4-03 shipped JSON passes validation")

	var t := _raw_table()
	t.erase("party_scaling")
	_assert_true(_errors_contain(EncounterTable.validate(t), "party_scaling"), "V4-03 missing party_scaling rejected")

	t = _raw_table()
	t["party_scaling"] = []
	_assert_true(_errors_contain(EncounterTable.validate(t), "party_scaling"), "V4-03 empty party_scaling rejected")

	t = _raw_table()
	t["party_scaling"] = ["solo"]
	_assert_true(_errors_contain(EncounterTable.validate(t), "must be an object"), "V4-03 non-object scaling tier rejected")

	t = _raw_table()
	t["party_scaling"][1]["party_size"] = 1
	_assert_true(_errors_contain(EncounterTable.validate(t), "duplicate party_size"), "V4-03 duplicate party_size rejected")

	t = _raw_table()
	t["party_scaling"].pop_back()
	_assert_true(_errors_contain(EncounterTable.validate(t), "party_size=2"), "V4-03 table without 2-hero baseline rejected")

	t = _raw_table()
	t["party_scaling"][0]["party_size"] = 0
	_assert_true(_errors_contain(EncounterTable.validate(t), "invalid party_size"), "V4-03 non-positive party_size rejected")

	t = _raw_table()
	t["party_scaling"][1]["party_size"] = 99
	_assert_true(_errors_contain(EncounterTable.validate(t), "invalid party_size"), "V4-03 oversized party_size rejected")

	t = _raw_table()
	t.erase("party_scaling")
	_raw_set_scaling(t, [{"party_size": 1, "enemy_hp_mult": 0.6, "enemy_atk_mult": 0.6, "boss_hp_mult": 0.7}])
	_assert_true(_errors_contain(EncounterTable.validate(t), "missing boss_atk_mult"), "V4-03 missing scaling multiplier rejected")

	t = _raw_table()
	_raw_set_scaling(t, [{"party_size": 1, "enemy_hp_mult": 0.6, "enemy_atk_mult": 0.6, "boss_hp_mult": 0.7, "boss_atk_mult": 0.6, "boss_add_count": 1},
		{"party_size": 2, "enemy_hp_mult": 1.0, "enemy_atk_mult": 9.0, "boss_hp_mult": 1.0, "boss_atk_mult": 1.0, "boss_add_count": 2}])
	_assert_true(_errors_contain(EncounterTable.validate(t), "out of range"), "V4-03 scaling multiplier above 2.5 rejected")

	t = _raw_table()
	_raw_set_scaling(t, [{"party_size": 1, "enemy_hp_mult": 0.6, "enemy_atk_mult": 0.6, "boss_hp_mult": 0.7, "boss_atk_mult": 0.6, "boss_add_count": 1},
		{"party_size": 2, "enemy_hp_mult": 1.0, "enemy_atk_mult": 1.0, "boss_hp_mult": 1.0, "boss_atk_mult": 0.1, "boss_add_count": 2}])
	_assert_true(_errors_contain(EncounterTable.validate(t), "out of range"), "V4-03 scaling multiplier below 0.3 rejected")

	t = _raw_table()
	_raw_set_scaling(t, [{"party_size": 1, "enemy_hp_mult": 0.6, "enemy_atk_mult": 0.6, "boss_hp_mult": 0.7, "boss_atk_mult": 0.6, "boss_add_count": 4},
		{"party_size": 2, "enemy_hp_mult": 1.0, "enemy_atk_mult": 1.0, "boss_hp_mult": 1.0, "boss_atk_mult": 1.0, "boss_add_count": 2}])
	_assert_true(_errors_contain(EncounterTable.validate(t), "invalid boss_add_count"), "V4-03 boss_add_count above 3 rejected")

	t = _raw_table()
	_raw_set_scaling(t, [{"party_size": 1, "enemy_hp_mult": 0.6, "enemy_atk_mult": 0.6, "boss_hp_mult": 0.7, "boss_atk_mult": 0.6, "boss_add_count": -1},
		{"party_size": 2, "enemy_hp_mult": 1.0, "enemy_atk_mult": 1.0, "boss_hp_mult": 1.0, "boss_atk_mult": 1.0, "boss_add_count": 2}])
	_assert_true(_errors_contain(EncounterTable.validate(t), "invalid boss_add_count"), "V4-03 negative boss_add_count rejected")


func _raw_set_scaling(t: Dictionary, tiers: Array) -> void:
	t["party_scaling"] = tiers


func _test_boss_curve_constants() -> void:
	_assert_almost(BossPhaseController.PHASE_TWO_RATIO, 0.6, "V4-03 phase 2 threshold stays 60%")
	_assert_almost(BossPhaseController.PHASE_THREE_RATIO, 0.3, "V4-03 phase 3 threshold stays 30%")
	_assert_almost(BossPhaseController.ATK_MULTIPLIER_P1, 1.0, "V4-03 P1 ATK multiplier 1.0")
	_assert_almost(BossPhaseController.ATK_MULTIPLIER_P2, 1.08, "V4-03 P2 ATK multiplier 1.08")
	_assert_almost(BossPhaseController.ATK_MULTIPLIER_P3, 1.18, "V4-03 P3 ATK multiplier 1.18")
	_assert_almost(BossPhaseController.COUNTER_DAMAGE_RATIO, 1.2, "V4-03 counter damage ratio 1.2")

	var def: Dictionary = BossPhaseController.get_boss_definition(&"boss_abyss_warden")
	_assert_eq(int(def.get("hp", 0)), 100, "V4-03 boss baseline HP 100")
	_assert_eq(int(def.get("max_hp", 0)), 100, "V4-03 boss baseline max_hp 100")
	_assert_eq(int(def.get("atk", 0)), 8, "V4-03 boss baseline ATK 8")
	var adds: Array = BossPhaseController.get_boss_adds(&"boss_abyss_warden")
	_assert_eq(adds.size(), 2, "V4-03 boss definition still carries two add templates")
	_assert_eq(int(adds[0]["hp"]), 14, "V4-03 boss add template HP 14")
	_assert_eq(int(adds[0]["atk"]), 5, "V4-03 boss add template ATK 5")

	var ctrl := BossPhaseController.new()
	_assert_eq(ctrl.phase_for_hp(100, 100), 1, "V4-03 100 HP boss starts in phase 1")
	_assert_eq(ctrl.phase_for_hp(61, 100), 1, "V4-03 61 HP stays phase 1")
	_assert_eq(ctrl.phase_for_hp(60, 100), 2, "V4-03 60 HP enters phase 2")
	_assert_eq(ctrl.phase_for_hp(31, 100), 2, "V4-03 31 HP stays phase 2")
	_assert_eq(ctrl.phase_for_hp(30, 100), 3, "V4-03 30 HP enters phase 3")

	# Low-party counter tolerance: counter damage uses real CombatResolver rounding.
	var base := {"damage_ratio": 1.0, "shape": &"single"}
	# ---- 2-hero baseline: boss ATK 8 ----
	var duo_scaled: Dictionary = EncounterTable.apply_scaling_to_boss(
		BossPhaseController.get_boss_definition(&"boss_abyss_warden"),
		BossPhaseController.get_boss_adds(&"boss_abyss_warden"), 2)
	var duo_atk := int(duo_scaled["boss"]["atk"])
	var duo_p3 := BossPhaseController.new()
	duo_p3.evaluate_phase(30, 100)
	var duo_p3_counter := int(round(float(duo_atk) * float(duo_p3.boss_action_spec(base, true)["damage_ratio"])))
	var duo_p3_normal := int(round(float(duo_atk) * float(duo_p3.boss_action_spec(base, false)["damage_ratio"])))
	var duo_p2 := BossPhaseController.new()
	duo_p2.evaluate_phase(60, 100)
	var duo_p2_counter := int(round(float(duo_atk) * float(duo_p2.boss_action_spec(base, true)["damage_ratio"])))
	_assert_eq(duo_atk, 8, "V4-03 duo boss effective ATK 8")
	_assert_eq(duo_p2_counter, 10, "V4-03 duo P2 counter deals 10 (8 * 1.08 * 1.2)")
	_assert_eq(duo_p3_counter, 11, "V4-03 duo P3 counter deals 11 (8 * 1.18 * 1.2)")
	_assert_eq(duo_p3_normal, 9, "V4-03 duo P3 normal hit deals 9 (8 * 1.18)")
	# Squishiest 2-hero target is Mingyue (32 HP): a P3 counter must not one-shot nor exceed ~35%.
	_assert_true(duo_p3_counter < 32, "V4-03 duo P3 counter cannot one-shot Mingyue (32 HP)")
	_assert_true(float(duo_p3_counter) <= 32.0 * 0.35, "V4-03 duo P3 counter stays within 35% of Mingyue's 32 HP")

	# ---- solo tier: boss ATK 8 * 0.60 = 5 ----
	var solo_scaled: Dictionary = EncounterTable.apply_scaling_to_boss(
		BossPhaseController.get_boss_definition(&"boss_abyss_warden"),
		BossPhaseController.get_boss_adds(&"boss_abyss_warden"), 1)
	var solo_atk := int(solo_scaled["boss"]["atk"])
	var solo_p3 := BossPhaseController.new()
	solo_p3.evaluate_phase(30, 100)
	var solo_p3_counter := int(round(float(solo_atk) * float(solo_p3.boss_action_spec(base, true)["damage_ratio"])))
	var solo_p3_normal := int(round(float(solo_atk) * float(solo_p3.boss_action_spec(base, false)["damage_ratio"])))
	var solo_p2 := BossPhaseController.new()
	solo_p2.evaluate_phase(60, 100)
	var solo_p2_counter := int(round(float(solo_atk) * float(solo_p2.boss_action_spec(base, true)["damage_ratio"])))
	_assert_eq(solo_atk, 5, "V4-03 solo boss effective ATK 5")
	_assert_eq(solo_p2_counter, 6, "V4-03 solo P2 counter deals 6 (5 * 1.08 * 1.2)")
	_assert_eq(solo_p3_counter, 7, "V4-03 solo P3 counter deals 7 (5 * 1.18 * 1.2)")
	_assert_eq(solo_p3_normal, 6, "V4-03 solo P3 normal hit deals 6 (5 * 1.18)")
	# Squishiest solo job is mage (36 HP): P3 counter must stay <= 20% of max HP.
	_assert_true(solo_p3_counter < 36, "V4-03 solo P3 counter cannot one-shot the mage (36 HP)")
	_assert_true(float(solo_p3_counter) <= 36.0 * 0.20, "V4-03 solo P3 counter stays within 20% of the mage's 36 HP")
	# P3 entry still forces the interrupt + cross shockwave telegraph (unchanged contract).
	var p3_entry: Dictionary = BossPhaseController.new().evaluate_phase(30, 100)
	_assert_true(bool(p3_entry["force_interrupt"]), "V4-03 entering P3 still forces an interrupt")
	_assert_eq(StringName(solo_p3.boss_action_spec(base, true).get("shape", &"")), &"cross", "V4-03 P3 counter still uses cross shockwave")


func _test_battle_setup_by_party_size() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var screens: Dictionary = main.get("screens")
	var session: GameSession = main.get("session")
	var battle: Control = screens[&"battle"]
	_assert_eq(session.roster.size(), 2, "V4-03 fresh session carries the two-hero party baseline")
	if session.roster.size() != 2:
		main.queue_free()
		await process_frame
		return

	# ---- duo: baseline numbers untouched (V4-02 parity) ----
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	battle.call("reset_battle")
	await process_frame
	var states: Dictionary = battle.get("unit_states")
	_assert_eq(states.size(), 5, "V4-03 duo baseline battle has 5 units")
	_assert_eq(int(states[&"enemy_1"]["hp"]), 24, "V4-03 duo baseline enemy_1 HP stays 24")
	_assert_eq(int(states[&"enemy_2"]["hp"]), 30, "V4-03 duo baseline enemy_2 HP stays 30")
	_assert_eq(int(states[&"enemy_3"]["hp"]), 42, "V4-03 duo baseline enemy_3 HP stays 42")
	_assert_eq(int(states[&"enemy_3"]["atk"]), 12, "V4-03 duo baseline enemy_3 ATK stays 12")

	session.pending_boss_id = &"boss_abyss_warden"
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	var board: GridBoard = battle.get("board")
	_assert_eq(states.size(), 5, "V4-03 duo boss battle has 5 units (2 heroes + boss + 2 adds)")
	_assert_eq(int(states[&"boss_abyss_warden"]["hp"]), 100, "V4-03 duo battle spawns 100 HP boss")
	_assert_eq(int(states[&"boss_abyss_warden"]["max_hp"]), 100, "V4-03 duo battle boss max_hp 100")
	_assert_eq(int(states[&"boss_abyss_warden"]["atk"]), 8, "V4-03 duo battle boss ATK 8")
	_assert_true(states.has(&"boss_add_1") and states.has(&"boss_add_2"), "V4-03 duo battle spawns both adds")
	_assert_eq(int(states[&"boss_add_1"]["hp"]), 14, "V4-03 duo battle add1 HP 14")
	_assert_eq(int(states[&"boss_add_1"]["atk"]), 5, "V4-03 duo battle add1 ATK 5")
	_assert_eq(int(states[&"boss_add_2"]["hp"]), 14, "V4-03 duo battle add2 HP 14")
	_assert_eq((board._occupants as Dictionary).size(), 5, "V4-03 duo boss board holds 5 occupants")
	# V4-03: the combat-intel dashboard must not keep stale enemies from the previous battle.
	var roster_rows: Dictionary = battle.get("_roster_rows")
	_assert_eq(roster_rows.size(), 5, "V4-03 duo boss dashboard lists exactly the 5 combatants")
	_assert_true(not roster_rows.has(&"enemy_1") and not roster_rows.has(&"enemy_2") and not roster_rows.has(&"enemy_3"),
		"V4-03 duo boss dashboard prunes stale normal-enemy rows")

	# ---- solo: drop Mingyue from the roster, the solo tier must kick in ----
	var mingyue: Dictionary = session.roster.pop_at(1)
	_assert_eq(StringName(str(mingyue.get("id", ""))), &"hero_2", "V4-03 solo setup removes Mingyue (hero_2)")
	_assert_eq(session.roster.size(), 1, "V4-03 solo setup leaves a one-hero roster")

	session.pending_boss_id = &"boss_abyss_warden"
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	board = battle.get("board")
	_assert_eq(states.size(), 3, "V4-03 solo boss battle has 3 units (Kai + boss + 1 add)")
	_assert_eq(int(states[&"boss_abyss_warden"]["hp"]), 70, "V4-03 solo battle spawns 70 HP boss")
	_assert_eq(int(states[&"boss_abyss_warden"]["max_hp"]), 70, "V4-03 solo battle boss max_hp 70")
	_assert_eq(int(states[&"boss_abyss_warden"]["atk"]), 5, "V4-03 solo battle boss ATK 5")
	_assert_true(states.has(&"boss_add_1"), "V4-03 solo battle keeps boss_add_1")
	_assert_true(not states.has(&"boss_add_2"), "V4-03 solo battle drops boss_add_2")
	_assert_eq(int(states[&"boss_add_1"]["hp"]), 10, "V4-03 solo battle add1 HP 10")
	_assert_eq(int(states[&"boss_add_1"]["atk"]), 3, "V4-03 solo battle add1 ATK 3")
	_assert_true(states.has(&"hero_1") and not states.has(&"hero_2"), "V4-03 solo boss battle deploys only Kai")
	_assert_eq((board._occupants as Dictionary).size(), 3, "V4-03 solo boss board holds 3 occupants")
	_assert_true(battle.get("boss_phase") != null, "V4-03 solo boss battle still attaches the phase controller")
	roster_rows = battle.get("_roster_rows")
	_assert_eq(roster_rows.size(), 3, "V4-03 solo boss dashboard lists Kai + boss + 1 add")
	_assert_true(not roster_rows.has(&"boss_add_2") and not roster_rows.has(&"hero_2"),
		"V4-03 solo boss dashboard drops stale duo add and Mingyue rows")

	session.pending_boss_id = &""
	session.pending_encounter_id = &"shield_outpost"
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	_assert_eq(states.size(), 4, "V4-03 solo shield_outpost battle has 4 units (Kai + 3 enemies)")
	_assert_eq(int(states[&"enemy_1"]["hp"]), 24, "V4-03 solo battle shield frontliner HP 24")
	_assert_eq(int(states[&"enemy_1"]["atk"]), 5, "V4-03 solo battle shield frontliner ATK 5")
	_assert_eq(int(states[&"enemy_2"]["hp"]), 20, "V4-03 solo battle second shield HP 20")
	_assert_eq(int(states[&"enemy_3"]["hp"]), 11, "V4-03 solo battle thrower HP 11")
	_assert_eq(int(states[&"enemy_3"]["atk"]), 7, "V4-03 solo battle thrower ATK 7")
	_assert_eq(str(states[&"enemy_3"]["name"]), "哥布林投石手", "V4-03 solo battle keeps enemy names")

	session.pending_encounter_id = &""
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	_assert_eq(states.size(), 4, "V4-03 solo default battle has 4 units")
	_assert_eq(int(states[&"enemy_1"]["hp"]), 14, "V4-03 solo default enemy_1 HP 14")
	_assert_eq(int(states[&"enemy_2"]["hp"]), 18, "V4-03 solo default enemy_2 HP 18")
	_assert_eq(int(states[&"enemy_3"]["hp"]), 25, "V4-03 solo default enemy_3 HP 25")

	# ---- restore the duo roster and confirm the baseline comes back ----
	session.roster.append(mingyue)
	_assert_eq(session.roster.size(), 2, "V4-03 roster restored to two heroes")
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	_assert_eq(states.size(), 5, "V4-03 restored duo baseline battle has 5 units")
	_assert_eq(int(states[&"enemy_1"]["hp"]), 24, "V4-03 restored duo enemy_1 HP back to 24")
	_assert_eq(int(states[&"enemy_1"]["atk"]), 8, "V4-03 restored duo enemy_1 ATK back to 8")

	main.queue_free()
	await process_frame
