extends SceneTree

## T-15: headless self-test for SaveManager (persistence, validation, corrupt fallback).

const SAVE_PATH: String = "user://save_slot_1.tres"
const CORRUPT_BACKUP_NAME: String = "save_slot_1.corrupt.bak"

var _passed: int = 0
var _failures: Array[String] = []
var sm: Node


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


func _clean_user_save() -> void:
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return
	for file_name in ["save_slot_1.tres", CORRUPT_BACKUP_NAME, "save_slot_1.session.json"]:
		if dir.file_exists(file_name):
			dir.remove(file_name)


func _make_sample_state() -> CycleStateData:
	var s := CycleStateData.new()
	s.cycle_number = 3
	s.unlocked_endings = [&"ending_dawn"]
	s.permanent_flags = [&"perm_guild_open"]
	s.building_levels = {"sanitarium": 2, "guild_board": 3, "forge": 4}
	s.hero_bond_levels = {"hero_1": 3, "hero_2": 2}
	s.legacy_tokens = 7
	s.carried_item_ids = [&"relic_compass"]
	s.current_day = 12
	s.doom_day_limit = 30
	s.gold = 555
	s.reputation = 42
	s.world_flags = [&"ruins_mapped"]
	s.roster_runtime = {"hero_1": {"hp": 20, "cp": 35}}
	s.quest_states = {"bounty_goblin_chief": {"status": "active", "days_left": 2}}
	return s


func _assert_state_equal(loaded: CycleStateData, expected: CycleStateData, prefix: String) -> void:
	_assert_eq(loaded.cycle_number, expected.cycle_number, prefix + " cycle_number")
	_assert_eq(loaded.unlocked_endings, expected.unlocked_endings, prefix + " unlocked_endings")
	_assert_eq(loaded.permanent_flags, expected.permanent_flags, prefix + " permanent_flags")
	_assert_eq(loaded.building_levels, expected.building_levels, prefix + " building_levels")
	_assert_eq(loaded.hero_bond_levels, expected.hero_bond_levels, prefix + " hero_bond_levels")
	_assert_eq(loaded.legacy_tokens, expected.legacy_tokens, prefix + " legacy_tokens")
	_assert_eq(loaded.carried_item_ids, expected.carried_item_ids, prefix + " carried_item_ids")
	_assert_eq(loaded.current_day, expected.current_day, prefix + " current_day")
	_assert_eq(loaded.doom_day_limit, expected.doom_day_limit, prefix + " doom_day_limit")
	_assert_eq(loaded.gold, expected.gold, prefix + " gold")
	_assert_eq(loaded.reputation, expected.reputation, prefix + " reputation")
	_assert_eq(loaded.world_flags, expected.world_flags, prefix + " world_flags")
	_assert_eq(loaded.roster_runtime, expected.roster_runtime, prefix + " roster_runtime")
	_assert_eq(loaded.quest_states, expected.quest_states, prefix + " quest_states")


func _run_tests() -> void:
	sm = root.get_node_or_null("SaveManager")
	_assert_true(sm != null, "SaveManager autoload registered")
	if sm == null:
		quit(1)
		return
	_clean_user_save()

	# Missing save returns a valid default fallback without touching GameState.
	_assert_true(not sm.has_save(), "no save file initially")
	var missing: Dictionary = sm.load_game()
	_assert_eq(bool(missing["ok"]), false, "missing save reports failure")
	_assert_eq(StringName(missing["reason"]), &"missing_file", "missing save reason")
	_assert_true(missing["state"] is CycleStateData, "missing save returns default CycleStateData")

	# Full round-trip of Meta + Cycle Local fields.
	var sample := _make_sample_state()
	_assert_eq(sm.validate_state(sample), &"", "valid sample passes validation")
	_assert_true(sm.save_game(sample), "save_game writes user://save_slot_1.tres")
	_assert_true(sm.has_save(), "save file exists after save")
	_assert_true(FileAccess.file_exists(SAVE_PATH), "save path is user://save_slot_1.tres")

	var gs: Node = root.get_node_or_null("GameState")
	gs.call("reset_cycle_state", 1)
	var loaded_result: Dictionary = sm.load_game()
	_assert_eq(bool(loaded_result["ok"]), true, "load_game succeeds")
	var loaded: CycleStateData = loaded_result["state"]
	_assert_state_equal(loaded, sample, "roundtrip")
	var live_state: CycleStateData = gs.call("get_cycle_state")
	_assert_state_equal(live_state, sample, "game_state synced")

	# Validation rejects malformed values and container types.
	var bad_cycle := _make_sample_state()
	bad_cycle.cycle_number = 0
	_assert_eq(sm.validate_state(bad_cycle), &"invalid_cycle_number", "reject cycle_number=0")
	var bad_day := _make_sample_state()
	bad_day.current_day = 0
	_assert_eq(sm.validate_state(bad_day), &"invalid_current_day", "reject current_day=0")
	var bad_doom := _make_sample_state()
	bad_doom.doom_day_limit = 0
	_assert_eq(sm.validate_state(bad_doom), &"invalid_doom_day_limit", "reject doom_day_limit=0")
	var bad_gold := _make_sample_state()
	bad_gold.gold = -5
	_assert_eq(sm.validate_state(bad_gold), &"invalid_gold", "reject negative gold")
	var bad_tokens := _make_sample_state()
	bad_tokens.legacy_tokens = -1
	_assert_eq(sm.validate_state(bad_tokens), &"invalid_legacy_tokens", "reject negative legacy_tokens")
	var bad_rt := _make_sample_state()
	bad_rt.quest_states = {"bounty_goblin_chief": "not_a_dictionary"}
	_assert_eq(sm.validate_state(bad_rt), &"invalid_quest_runtime", "reject bad quest runtime")
	_assert_eq(sm.validate_state(null), &"null_state", "reject null state")

	# Corrupt non-resource file: fallback state + quarantine of broken file.
	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string("not a valid godot resource\n")
	f.close()
	var corrupt_text: Dictionary = sm.load_game()
	_assert_eq(bool(corrupt_text["ok"]), false, "corrupt text fails to load")
	_assert_eq(StringName(corrupt_text["reason"]), &"unreadable_resource", "corrupt text reason")
	_assert_eq((corrupt_text["state"] as CycleStateData).cycle_number, 1, "corrupt text returns default state")
	_assert_true(not sm.has_save(), "corrupt text quarantined from save slot")
	_assert_true(FileAccess.file_exists(SAVE_PATH.get_base_dir().path_join(CORRUPT_BACKUP_NAME)), "corrupt backup created")

	# Corrupt but parseable resource with invalid fields: validation + quarantine.
	var invalid_state := _make_sample_state()
	invalid_state.gold = -99
	_assert_eq(ResourceSaver.save(invalid_state, SAVE_PATH), OK, "invalid state written directly")
	var corrupt_values: Dictionary = sm.load_game()
	_assert_eq(bool(corrupt_values["ok"]), false, "invalid fields fail load validation")
	_assert_eq(StringName(corrupt_values["reason"]), &"invalid_gold", "invalid fields reason")
	_assert_true(not sm.has_save(), "invalid resource quarantined")

	# Recovery: saving works again after quarantine.
	_assert_true(sm.save_game(sample), "save works after quarantine")
	_assert_eq(bool(sm.load_game()["ok"]), true, "load works after recovery")
	_assert_state_equal(gs.call("get_cycle_state") as CycleStateData, sample, "recovered")

	# Cycle inheritance isolation survives save/load.
	var cm: Node = root.get_node_or_null("CycleManager")
	var next_state: CycleStateData = cm.call("start_next_cycle")
	_assert_eq(next_state.cycle_number, 4, "next cycle number")
	_assert_eq(next_state.gold, 200, "cycle local gold reset")
	_assert_true(sm.save_game(), "save_game defaults to GameState state")
	var cycle_loaded: Dictionary = sm.load_game()
	_assert_eq(bool(cycle_loaded["ok"]), true, "post-cycle load succeeds")
	_assert_eq((cycle_loaded["state"] as CycleStateData).legacy_tokens, 7, "meta legacy_tokens preserved")
	_assert_eq((cycle_loaded["state"] as CycleStateData).current_day, 1, "cycle local day reset in save")
	_assert_eq((cycle_loaded["state"] as CycleStateData).quest_states.size(), 0, "cycle local quests cleared in save")

	_test_v306_antifarming_and_dual_save_consistency()
	_test_job_talent_persistence_and_cycle_meta()

	_clean_user_save()

	print("=== SaveManager Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


## V3-06: anti-farming rules + save_slot_1.tres / save_slot_1.session.json consistency.
func _test_v306_antifarming_and_dual_save_consistency() -> void:
	_clean_user_save()
	var gs: Node = root.get_node_or_null("GameState")
	var prev_state: CycleStateData = gs.call("get_cycle_state") if gs != null else null

	var st := CycleStateData.new()
	st.cycle_number = 1
	st.current_day = 3
	st.gold = 500
	st.reputation = 80
	st.building_levels = {"sanitarium": 3, "guild_board": 2, "forge": 1}
	if gs != null:
		gs.call("set_cycle_state", st)

	var session := GameSession.new()
	session.current_node = 3
	session.expedition_active = true
	session.set_supplies(4)
	session.light_system.light = 65
	session.roster[0]["hp"] = 31
	session.roster[0]["cp"] = 42
	session.roster[0]["stress"] = 28

	# Anti-farming: treasure once per cycle, repeat battle loot 0, defeat loot 0.
	_assert_eq(session.claim_treasure_gold(3, 1), 80, "V3-06 first treasure claim grants 80 gold")
	_assert_eq(session.claim_treasure_gold(3, 1), 0, "V3-06 second treasure claim grants 0 (no chest loop)")
	st.gold += 80
	_assert_eq(int(session.claim_battle_loot(true, &"", 3, 1)["gold"]), 60, "V3-06 first node win grants 60 loot")
	var repeat_loot: Dictionary = session.claim_battle_loot(true, &"", 3, 1)
	_assert_eq(int(repeat_loot["gold"]), 0, "V3-06 repeat win on same node grants 0 gold")
	_assert_true(bool(repeat_loot["repeat"]), "V3-06 repeat win flagged as repeat")
	_assert_eq(int(session.claim_battle_loot(false, &"", 2, 1)["gold"]), 0, "V3-06 battle defeat grants 0 gold")
	st.gold += 60
	_assert_eq(int(st.gold), 640, "V3-06 gold before save is 500+80+60=640")
	_assert_eq(int(session.run_gold_earned), 140, "V3-06 unbanked expedition loot tracked at 140")

	# Save both .tres and .session.json, then mutate and load back.
	var save_res: Dictionary = sm.call("save_session_game", session, st)
	_assert_true(bool(save_res["ok"]), "V3-06 save_session_game writes default slot")
	_assert_true(FileAccess.file_exists("user://save_slot_1.tres"), "V3-06 save_slot_1.tres exists")
	_assert_true(FileAccess.file_exists("user://save_slot_1.session.json"), "V3-06 session.json sidecar exists")

	st.gold = 15
	st.reputation = 0
	session.claimed_treasures.clear()
	session.cleared_battle_loot.clear()
	session.run_gold_earned = 0
	session.current_node = -1
	session.roster[0]["hp"] = 1

	var load_res: Dictionary = sm.call("load_session_game", session)
	_assert_true(bool(load_res["ok"]) and bool(load_res["session_restored"]), "V3-06 load_session_game restores .tres and sidecar")
	var loaded_res: Dictionary = sm.call("load_game")
	var loaded_state := loaded_res["state"] as CycleStateData
	var live_state: CycleStateData = gs.call("get_cycle_state") if gs != null else loaded_state
	_assert_eq(int(loaded_state.gold), 640, "V3-06 direct .tres load restores exact saved gold 640")
	_assert_eq(int(live_state.gold), 640, "V3-06 GameState gold matches .tres after session load")
	_assert_eq(int(live_state.reputation), 80, "V3-06 GameState reputation restored from .tres")
	_assert_eq(int(live_state.building_levels.get("sanitarium", 0)), 3, "V3-06 building levels restored from .tres")
	_assert_eq(int(session.current_node), 3, "V3-06 sidecar current_node restored to 3")
	_assert_eq(int(session.light_system.supplies), 4, "V3-06 sidecar supplies restored to 4")
	_assert_eq(int(session.light_system.light), 65, "V3-06 sidecar light restored to 65")
	_assert_eq(int(session.roster[0]["hp"]), 31, "V3-06 sidecar roster HP restored to 31")
	_assert_eq(int(session.roster[0]["cp"]), 42, "V3-06 sidecar roster CP restored to 42")
	_assert_eq(int(session.roster[0]["stress"]), 28, "V3-06 sidecar roster stress restored to 28")
	_assert_eq(int(session.run_gold_earned), 140, "V3-06 sidecar run_gold_earned restored to 140")
	_assert_true(bool(session.claimed_treasures.get("3", false)) and bool(session.cleared_battle_loot.get("node_3", false)),
		"V3-06 anti-farming claim flags survive save/load")
	_assert_eq(session.claim_treasure_gold(3, 1), 0, "V3-06 treasure remains unclaimable after reload (no reload exploit)")

	# Town entry mid-expedition does not reset node (no free rewind).
	session.current_node = 2
	session.expedition_active = true
	var town: Control = load("res://scenes/town/TownHub.tscn").instantiate()
	town.set("session", session)
	town.call("_on_enter_dungeon")
	_assert_eq(int(session.current_node), 2, "V3-06 town enter dungeon mid-expedition keeps node (no free rewind)")
	town.free()

	# Unified retreat tax only deducts 20% of unbanked run loot (town savings safe).
	session.run_gold_earned = 140
	var ret: Dictionary = session.apply_retreat_settlement(live_state)
	_assert_eq(int(ret["tax"]), 28, "V3-06 retreat tax is 28 (20% of 140 run loot, not 20% of 640 total gold)")
	_assert_eq(int(live_state.gold), 612, "V3-06 gold after retreat tax is 640-28=612 (town savings protected)")
	_assert_eq(int(session.current_node), -1, "V3-06 retreat resets current_node to -1")
	_assert_true(not session.expedition_active and not session.battle_session_active, "V3-06 retreat clears active flags")

	if gs != null and prev_state != null:
		gs.call("set_cycle_state", prev_state)
	_clean_user_save()


func _test_job_talent_persistence_and_cycle_meta() -> void:
	const JOB_PATH := "user://test_job_talent_slot.tres"
	const JOB_SIDE := "user://test_job_talent_slot.session.json"
	_clean_user_save()
	for fn in ["test_job_talent_slot.tres", "test_job_talent_slot.session.json"]:
		var d := DirAccess.open("user://")
		if d != null and d.file_exists(fn):
			d.remove(fn)

	var gs: Node = root.get_node_or_null("GameState")
	var prev_state: CycleStateData = gs.call("get_cycle_state") if gs != null else null

	var st := CycleStateData.new()
	st.cycle_number = 2
	st.current_day = 5
	st.protagonist_job_id = &"mage"
	st.talent_points = 3
	st.unlocked_talents = [&"tal_root_atk", &"tal_mag_atk"] as Array[StringName]
	if gs != null:
		gs.call("set_cycle_state", st)

	var session := GameSession.new()
	session.apply_job_talents(st, false)
	session.roster[0]["hp"] = 22
	session.roster[0]["cp"] = 66
	session.roster[0]["stress"] = 33
	_assert_eq(int(session.roster[0]["max_hp"]), 36, "JOB-SAVE mage Kai max_hp is 36 before save")
	_assert_eq(int(session.roster[0]["atk"]), 20, "JOB-SAVE mage Kai atk 15+2(root)+3(mage)=20 before save")

	var sres: Dictionary = sm.call("save_session_game", session, st, JOB_PATH)
	_assert_true(bool(sres.get("ok", false)), "JOB-SAVE save_session_game to custom path succeeds")
	_assert_true(FileAccess.file_exists(JOB_PATH) and FileAccess.file_exists(JOB_SIDE), "JOB-SAVE .tres and .session.json both written")

	# Mutate live state, then load into a fresh session.
	st.protagonist_job_id = &"warrior"
	st.talent_points = 0
	st.unlocked_talents.clear()
	var fresh := GameSession.new()
	fresh.roster[0]["hp"] = 1
	var lres: Dictionary = sm.call("load_session_game", fresh, JOB_PATH)
	_assert_true(bool(lres.get("ok", false)) and bool(lres.get("session_restored", false)), "JOB-SAVE dual load succeeds")
	var loaded := lres["state"] as CycleStateData
	_assert_eq(loaded.protagonist_job_id, &"mage", "JOB-SAVE .tres restores protagonist_job_id mage")
	_assert_eq(int(loaded.talent_points), 3, "JOB-SAVE .tres restores remaining talent_points 3")
	_assert_true(loaded.unlocked_talents.has(&"tal_root_atk") and loaded.unlocked_talents.has(&"tal_mag_atk"),
		"JOB-SAVE .tres restores unlocked_talents")
	_assert_true(int(fresh.roster[0]["hp"]) == 22 and int(fresh.roster[0]["cp"]) == 66 and int(fresh.roster[0]["stress"]) == 33,
		"JOB-SAVE .session.json restores exact Kai HP/CP/stress")
	_assert_true(int(fresh.roster[0]["max_hp"]) == 36 and StringName(str(fresh.roster[0]["s_craft_id"])) == &"kai_mage_celestial_nova_scraft",
		"JOB-SAVE loaded Kai max_hp and mage S-Craft synced before HP clamp")
	_assert_eq(str(fresh.roster[0]["name"]), "凯", "JOB-SAVE restored protagonist name stays 凯")

	# Delete sidecar: .tres Meta job/talents still recoverable.
	var ud := DirAccess.open("user://")
	if ud != null and ud.file_exists("test_job_talent_slot.session.json"):
		ud.remove("test_job_talent_slot.session.json")
	var no_side := sm.call("load_session_game", GameSession.new(), JOB_PATH) as Dictionary
	_assert_true(bool(no_side.get("ok", false)) and not bool(no_side.get("session_restored", true)),
		"JOB-SAVE missing sidecar falls back to .tres only")
	_assert_eq((no_side["state"] as CycleStateData).protagonist_job_id, &"mage",
		"JOB-SAVE .tres-only fallback retains mage job")

	# Anti-farming: completing the same quest twice only grants talent points once.
	var qm: Node = root.get_node_or_null("QuestManager")
	var cm: Node = root.get_node_or_null("CycleManager")
	_assert_true(qm != null and cm != null, "JOB-SAVE QuestManager and CycleManager exist")
	if qm != null and cm != null:
		var q_state := CycleStateData.new()
		q_state.talent_points = 0
		if gs != null:
			gs.call("set_cycle_state", q_state)
		qm.call("register_quest_templates", session.quest_templates)
		_assert_true(bool(qm.call("accept_quest", &"bounty_goblin_chief")), "JOB-SAVE quest accepted for reward test")
		_assert_true(bool(qm.call("complete_quest", &"bounty_goblin_chief")), "JOB-SAVE first quest completion succeeds")
		_assert_eq(int(q_state.talent_points), 1, "JOB-SAVE normal quest completion grants +1 talent point")
		_assert_true(not bool(qm.call("complete_quest", &"bounty_goblin_chief")), "JOB-SAVE duplicate quest completion rejected")
		_assert_eq(int(q_state.talent_points), 1, "JOB-SAVE duplicate completion does not farm talent points")

		# Cycle inheritance: job + unlocked talents + points carry over, cycle adds +2 points.
		q_state.protagonist_job_id = &"archer"
		q_state.unlocked_talents = [&"tal_root_hp", &"tal_arc_crit"] as Array[StringName]
		q_state.talent_points = 5
		if gs != null:
			gs.call("set_cycle_state", q_state)
		var next_state: CycleStateData = cm.call("start_next_cycle")
		_assert_eq(next_state.protagonist_job_id, &"archer", "JOB-SAVE next cycle inherits protagonist job")
		_assert_true(next_state.unlocked_talents.has(&"tal_root_hp") and next_state.unlocked_talents.has(&"tal_arc_crit"),
			"JOB-SAVE next cycle inherits unlocked talents")
		_assert_eq(int(next_state.talent_points), 7, "JOB-SAVE next cycle adds +2 talent points (5 -> 7)")
		_assert_eq(int(next_state.current_day), 1, "JOB-SAVE next cycle still resets day to 1")

	# Validation rejects illegal job and negative talent points without touching disk.
	var bad_job := CycleStateData.new()
	bad_job.protagonist_job_id = &"paladin"
	_assert_eq(StringName(sm.call("validate_state", bad_job)), &"invalid_protagonist_job_id", "JOB-SAVE validate_state rejects unknown job")
	var bad_pts := CycleStateData.new()
	bad_pts.talent_points = -1
	_assert_eq(StringName(sm.call("validate_state", bad_pts)), &"invalid_talent_points", "JOB-SAVE validate_state rejects negative points")

	for fn in ["test_job_talent_slot.tres", "test_job_talent_slot.session.json"]:
		if ud != null and ud.file_exists(fn):
			ud.remove(fn)
	if gs != null and prev_state != null:
		gs.call("set_cycle_state", prev_state)
