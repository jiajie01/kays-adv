extends SceneTree

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_all_tests")


func _run_all_tests() -> void:
	_test_light_decay_and_tiers()
	_test_torch_consumes_supply()
	_test_hidden_event_determinism()
	_test_camp_rest_and_supply_guard()
	_test_v306_facility_and_inheritance_curve()
	_test_route_sidecar_snapshot()

	var baseline_passed := _passed
	_test_town_board_and_route_validation_v2()
	_test_side_branch_placeholder_v2()
	_test_sidecar_boundary_and_restore_v2()
	await _test_dungeon_map_march_feedback_v2()
	await _test_dungeon_sideview_minimap_v432()
	await _test_dungeon_stage_scroll_v437()
	print("RouteV2 additional assertions passed: %d" % (_passed - baseline_passed))

	print("=== Dungeon Headless Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		push_error("FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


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


func _test_light_decay_and_tiers() -> void:
	var ls := LightSystem.new(100, 0)
	_assert_eq(StringName(ls.get_modifiers()["tier"]), &"bright", "initial bright tier")
	var r1 := ls.advance_step(false)
	_assert_eq(int(r1["light"]), 100 - LightSystem.BASE_DECAY_PER_STEP, "decay without torch")
	_assert_eq(int(r1["supplies"]), 0, "no supply consumed without torch")
	_assert_false(bool(r1["torch_lit"]), "torch not lit")

	for _i in range(6):
		ls.advance_step(false)
	_assert_eq(StringName(ls.get_modifiers()["tier"]), &"dim", "dim tier after sustained steps")
	for _i in range(5):
		ls.advance_step(false)
	_assert_eq(int(ls.light), 0, "light clamped to zero")
	_assert_eq(StringName(ls.get_modifiers()["tier"]), &"dark", "dark tier at zero light")
	_assert_true(float(ls.get_modifiers()["enemy_stress_mult"]) > 1.0, "dark increases enemy stress")
	_assert_eq(int(ls.steps), 12, "step count tracked")


func _assert_false(cond: bool, label: String) -> void:
	_assert_true(not cond, label)


func _test_torch_consumes_supply() -> void:
	var ls := LightSystem.new(50, 2)
	var r := ls.advance_step(true)
	_assert_eq(int(r["supplies"]), 1, "torch consumes one supply")
	_assert_eq(int(r["light"]), 50 - LightSystem.BASE_DECAY_PER_STEP + LightSystem.TORCH_RESTORE, "torch offsets decay")
	_assert_true(bool(r["torch_lit"]), "torch lit flag")
	_assert_true(ls.light_torch(), "explicit light_torch succeeds")
	_assert_eq(int(ls.supplies), 0, "supplies exhausted")
	_assert_false(ls.light_torch(), "light_torch fails without supplies")


func _test_hidden_event_determinism() -> void:
	var a := LightSystem.new(20, 0)
	var b := LightSystem.new(20, 0)
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 4242
	rng_b.seed = 4242
	var hits_a := 0
	var hits_b := 0
	for _i in range(20):
		if a.roll_hidden_event(rng_a):
			hits_a += 1
		if b.roll_hidden_event(rng_b):
			hits_b += 1
	_assert_eq(hits_a, hits_b, "seeded hidden event rolls are deterministic")
	_assert_true(hits_a > 0, "darkness enables hidden events")


func _test_camp_rest_and_supply_guard() -> void:
	var resolver := CampResolver.new()
	_assert_false(resolver.can_camp(&"battle"), "cannot camp at battle node")
	_assert_true(resolver.can_camp(&"camp"), "can camp at camp node")

	var roster: Array[Dictionary] = [
		{"id": &"hero_1", "hp": 10, "max_hp": 40, "stress": 70},
		{"id": &"hero_2", "hp": 40, "max_hp": 40, "stress": 5},
	]
	var fail := resolver.resolve_rest(roster, 0)
	_assert_false(bool(fail["ok"]), "rest blocked without supplies")
	_assert_eq(int(roster[0]["hp"]), 10, "failed rest does not mutate roster")

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ok := resolver.resolve_rest(roster, 2, rng)
	_assert_true(bool(ok["ok"]), "rest succeeds with supplies")
	_assert_eq(int(ok["supplies_left"]), 1, "rest consumes one supply")
	_assert_eq(int(ok["days_spent"]), 1, "rest spends one day")
	_assert_eq(int(roster[0]["hp"]), 20, "heal 25% max_hp")
	_assert_eq(int(roster[0]["stress"]), 50, "stress relief 20")
	_assert_eq(int(roster[1]["hp"]), 40, "hp clamped to max_hp")
	_assert_eq(int(roster[1]["stress"]), 0, "stress clamped to zero")
	_assert_false(str(ok["dialogue"]).is_empty(), "companion dialogue provided")

## V3-06: sanitarium deep therapy curve (Lv3 only) and reputation legacy inheritance rate.
func _test_v306_facility_and_inheritance_curve() -> void:
	var st := CycleStateData.new()
	st.building_levels = {"sanitarium": 1, "guild_board": 1, "forge": 1}
	var eff1: Dictionary = FacilitySystem.get_effects(st)
	_assert_eq(float(eff1["camp_deep_stress_relief_pct"]), 0.0, "V3-06 Lv1 deep stress relief is 0")
	_assert_true(is_equal_approx(float(eff1["legacy_inherit_rate"]), 0.5), "V3-06 Lv1 guild legacy inherit rate is 50%")

	st.building_levels["sanitarium"] = 3
	st.building_levels["guild_board"] = 3
	var eff3: Dictionary = FacilitySystem.get_effects(st)
	_assert_true(is_equal_approx(float(eff3["camp_deep_stress_relief_pct"]), 0.10), "V3-06 Lv3 sanitarium grants 10% deep stress relief")
	_assert_true(is_equal_approx(float(eff3["quest_gold_mult"]), 1.2), "V3-06 guild Lv3 quest gold mult remains locked at 1.2")
	_assert_true(is_equal_approx(float(eff3["legacy_inherit_rate"]), 0.6), "V3-06 guild Lv3 raises legacy inherit rate to 60%")

	# CampResolver: Lv2 behavior unchanged, Lv3 applies extra deep relief.
	st.building_levels["sanitarium"] = 2
	var r2: Array[Dictionary] = [{"id": &"h1", "hp": 10, "max_hp": 40, "stress": 70}]
	CampResolver.new().resolve_rest(r2, 3, null, FacilitySystem.get_effects(st))
	_assert_eq(int(r2[0]["stress"]), 45, "V3-06 sanitarium Lv2 camp stress relief still exact (70 -> 45)")
	st.building_levels["sanitarium"] = 3
	var r3: Array[Dictionary] = [{"id": &"h1", "hp": 10, "max_hp": 40, "stress": 70}]
	CampResolver.new().resolve_rest(r3, 3, null, FacilitySystem.get_effects(st))
	# After flat 30 relief -> 40 remaining, 10% deep relief -> -4 -> 36 stress.
	_assert_eq(int(r3[0]["stress"]), 36, "V3-06 sanitarium Lv3 deep therapy reduces stress 70 -> 36")

	# Reputation -> legacy tokens settlement curve (50% base vs 60% guild Lv3).
	st.reputation = 200
	st.legacy_tokens = 7
	var plan1: Dictionary = FacilitySystem.compute_reputation_inheritance(st)
	_assert_eq(int(plan1["legacy_gain"]), 6, "V3-06 guild Lv3 converts 200 rep at 60% into 6 legacy tokens (120/20)")
	st.building_levels["guild_board"] = 1
	var plan_base: Dictionary = FacilitySystem.compute_reputation_inheritance(st)
	_assert_eq(int(plan_base["legacy_gain"]), 5, "V3-06 baseline guild converts 200 rep at 50% into 5 legacy tokens (100/20)")
	var gain := FacilitySystem.settle_reputation_inheritance(st)
	_assert_eq(gain, 5, "V3-06 settlement returns realized legacy gain")
	_assert_eq(st.legacy_tokens, 12, "V3-06 legacy tokens accumulated into permanent meta field")
	_assert_eq(st.reputation, 0, "V3-06 reputation consumed at cycle legacy settlement")


func _test_route_sidecar_snapshot() -> void:
	var owns_sm := false
	var sm: Node = root.get_node_or_null("SaveManager")
	if sm == null:
		sm = load("res://autoload/SaveManager.gd").new() as Node
		owns_sm = true
	_assert_true(sm != null, "SaveManager available for route sidecar tests")
	if sm == null:
		return

	var session := GameSession.new()
	_assert_true(session.set_route(&"twin_city_road"), "sidecar test session selects twin_city_road")
	session.current_node = 1
	session.current_town_id = &"city_b"
	session.set_supplies(5)
	var snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_true(snap is Dictionary and not snap.is_empty(), "capture_session_snapshot returns Dictionary")
	_assert_eq(str(snap.get("current_route_id", "")), "twin_city_road", "snapshot carries current_route_id alias")
	_assert_eq(str(snap.get("route_id", "")), "twin_city_road", "snapshot keeps legacy route_id key")
	_assert_eq(str(snap.get("current_node_id", "")), "forest_patrol_1", "snapshot current_node_id matches node index 1")
	_assert_eq(str(snap.get("current_town_id", "")), "city_b", "snapshot keeps current_town_id")

	session.current_node = -1
	var pre_snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_eq(str(pre_snap.get("current_node_id", "x")), "", "current_node=-1 writes empty current_node_id")
	session.current_node = 99
	var oob_snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_eq(str(oob_snap.get("current_node_id", "x")), "", "out-of-bounds current_node writes empty current_node_id")
	session.current_node = 1

	var parsed = JSON.parse_string(JSON.stringify(snap))
	_assert_true(parsed is Dictionary, "sidecar snapshot survives JSON serialization")
	var full_dict: Dictionary = (parsed as Dictionary).duplicate(true) if parsed is Dictionary else snap.duplicate(true)

	# Snapshot with only the new alias fields (route_id / current_node removed).
	var only_new: Dictionary = full_dict.duplicate(true)
	only_new.erase("route_id")
	only_new.erase("current_node")
	var target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", target, only_new)),
		"new-only sidecar (current_route_id + current_node_id) applies")
	_assert_eq(StringName(str(target.route_id)), &"twin_city_road", "new-only sidecar restores route_id")
	_assert_eq(target.current_node, 1, "new-only sidecar restores current_node index from node id")

	# Explicit current_node_id wins over a conflicting current_node integer.
	var conflict: Dictionary = full_dict.duplicate(true)
	conflict["current_node"] = 4
	conflict["current_node_id"] = "forest_patrol_1"
	var conflict_target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", conflict_target, conflict)), "conflicting sidecar applies")
	_assert_eq(conflict_target.current_node, 1, "explicit current_node_id takes priority over current_node int")

	# Unknown current_node_id falls back to current_node int and clamps as before.
	var bad_id: Dictionary = full_dict.duplicate(true)
	bad_id["current_node_id"] = "node_does_not_exist"
	bad_id["current_node"] = 99
	var bad_target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", bad_target, bad_id)), "bad current_node_id falls back cleanly")
	_assert_eq(bad_target.current_node, bad_target.dungeon_nodes.size() - 1,
		"bad current_node_id falls back to clamped current_node int")
	bad_id["current_node"] = -5
	_assert_true(bool(sm.call("apply_session_snapshot", bad_target, bad_id)), "negative fallback sidecar applies")
	_assert_eq(bad_target.current_node, -1, "bad current_node_id fallback clamps below -1 to -1")

	# Corrupt snapshot with neither position field is still rejected.
	var no_pos: Dictionary = full_dict.duplicate(true)
	no_pos.erase("current_node")
	no_pos.erase("current_node_id")
	_assert_false(bool(sm.call("apply_session_snapshot", GameSession.new(), no_pos)),
		"snapshot missing all node position fields is rejected")

	# Legacy sidecar (only route_id / current_node / current_town_id) round-trips unchanged.
	var legacy: Dictionary = full_dict.duplicate(true)
	legacy.erase("current_route_id")
	legacy.erase("current_node_id")
	var legacy_target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", legacy_target, legacy)), "legacy sidecar applies")
	_assert_eq(legacy_target.route_id, session.route_id, "legacy sidecar round-trip keeps route_id")
	_assert_eq(legacy_target.current_node, session.current_node, "legacy sidecar round-trip keeps current_node")
	_assert_eq(legacy_target.current_town_id, session.current_town_id, "legacy sidecar round-trip keeps current_town_id")
	var legacy_recap: Dictionary = sm.call("capture_session_snapshot", legacy_target)
	_assert_eq(str(legacy_recap.get("route_id", "")), str(snap.get("route_id", "")),
		"legacy re-capture matches original route_id")
	_assert_eq(int(legacy_recap.get("current_node", -99)), int(snap.get("current_node", -99)),
		"legacy re-capture matches original current_node")

	# Route state lives in the sidecar only, never inside CycleStateData main save fields.
	var st := CycleStateData.new()
	var wf_before: Array = st.world_flags.duplicate(true)
	var qs_before: Dictionary = st.quest_states.duplicate(true)
	var tmp_tres := "user://test_dungeon_route_sidecar_%d.tres" % OS.get_process_id()
	var tmp_json := str(sm.call("session_snapshot_path", tmp_tres))
	var save_res: Dictionary = sm.call("save_session_game", session, st, tmp_tres)
	_assert_true(bool(save_res.get("ok", false)), "save_session_game writes temp main file + route sidecar")
	_assert_eq(st.world_flags, wf_before, "sidecar save leaves Meta world_flags untouched")
	_assert_eq(st.quest_states, qs_before, "sidecar save leaves Meta quest_states untouched")
	_assert_false(st.world_flags.has("twin_city_road"), "route_id never written into Meta world_flags")
	var loaded_main := ResourceLoader.load(tmp_tres, "CycleStateData", ResourceLoader.CACHE_MODE_IGNORE)
	_assert_true(loaded_main is CycleStateData, "temp main save is a CycleStateData resource")
	if loaded_main != null:
		var prop_names: Array[String] = []
		for p in loaded_main.get_property_list():
			prop_names.append(str(p.get("name", "")))
		_assert_false(prop_names.has("route_id") or prop_names.has("current_route_id"),
			"main save resource carries no route_id fields")
		_assert_false(prop_names.has("supplies") or prop_names.has("current_node"),
			"main save resource carries no session supplies/node fields")
	if FileAccess.file_exists(tmp_json):
		var f := FileAccess.open(tmp_json, FileAccess.READ)
		var disk_snap = JSON.parse_string(f.get_as_text()) if f != null else null
		if f != null:
			f.close()
		_assert_true(disk_snap is Dictionary, "sidecar JSON file parses")
		if disk_snap is Dictionary:
			_assert_eq(str((disk_snap as Dictionary).get("current_node_id", "")), "forest_patrol_1",
				"sidecar JSON file persists current_node_id")
	for p in [tmp_tres, tmp_json]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	_assert_false(FileAccess.file_exists(tmp_tres) or FileAccess.file_exists(tmp_json),
		"temporary sidecar test save files cleaned up")

	if owns_sm:
		sm.free()


## ---------- RouteV2: town boards, validation, side branch & sidecar v2 boundaries ----------


func _test_town_board_and_route_validation_v2() -> void:
	var probe_session := GameSession.new()
	var template_ids: Array[String] = []
	for tpl in probe_session.quest_templates:
		template_ids.append(String(tpl.id))
	var catalog_ids := QuestCatalog.quest_ids()
	_assert_eq(template_ids.size(), catalog_ids.size(),
		"RouteV2 QuestCatalog id list matches GameSession QuestData template count")
	var known_all_match := true
	for tid in template_ids:
		if not catalog_ids.has(tid):
			known_all_match = false
	_assert_true(known_all_match, "RouteV2 QuestCatalog covers every QuestData template id")
	_assert_true(QuestCatalog.has_quest(&"main_abyss_gate"), "RouteV2 QuestCatalog has_quest resolves a shipped id")
	_assert_false(QuestCatalog.has_quest(&"no_such_quest"), "RouteV2 QuestCatalog rejects an unknown id")
	_assert_eq(RouteTemplates.validate_towns(RouteTemplates.TOWNS), &"", "RouteV2 default TOWNS pass validate_towns")
	_assert_eq(RouteTemplates.validate(&"twin_city_road"), &"", "RouteV2 twin_city_road passes enhanced validate")

	var seen_boards: Dictionary = {}
	for town_id in [&"city_a", &"city_b"]:
		var info := RouteTemplates.town_info(town_id)
		var qids: Array = info.get("quest_ids", [])
		_assert_true(qids.size() > 0, "RouteV2 %s quest board non-empty" % str(town_id))
		_assert_false(str(info.get("bg", "")).is_empty(), "RouteV2 %s bg non-empty" % str(town_id))
		_assert_true(ResourceLoader.exists("res://assets/dungeon/backgrounds/%s.png" % str(info.get("bg", ""))),
			"RouteV2 %s bg asset exists" % str(town_id))
		var local_seen: Dictionary = {}
		var all_registered := true
		for q_var in qids:
			var qid_str := str(q_var)
			if not template_ids.has(qid_str) or local_seen.has(qid_str):
				all_registered = false
			local_seen[qid_str] = true
		_assert_true(all_registered, "RouteV2 %s quest_ids all exist as unique QuestData templates" % str(town_id))
		seen_boards[town_id] = local_seen
	var disjoint := true
	for qid in (seen_boards[&"city_a"] as Dictionary).keys():
		if (seen_boards[&"city_b"] as Dictionary).has(qid):
			disjoint = false
	_assert_true(disjoint, "RouteV2 city_a and city_b quest boards have disjoint ownership")

	var base_tpl := RouteTemplates.get_template(&"twin_city_road")
	var bad_dep: Dictionary = base_tpl.duplicate(true)
	(bad_dep["nodes"] as Array)[0]["town_id"] = &"city_mars"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_dep), &"intercity_missing_departure_town",
		"RouteV2 unregistered departure town rejected on override copy")
	var bad_arr: Dictionary = base_tpl.duplicate(true)
	(bad_arr["nodes"] as Array)[4]["town_id"] = &"city_mars"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_arr), &"intercity_missing_arrival_town",
		"RouteV2 unregistered arrival town rejected on override copy")
	var bad_mid: Dictionary = base_tpl.duplicate(true)
	var extra_town: Dictionary = ((bad_mid["nodes"] as Array)[0] as Dictionary).duplicate(true)
	extra_town["id"] = &"rogue_town_node"
	extra_town["town_id"] = &"city_mars"
	extra_town.erase("departure")
	(bad_mid["nodes"] as Array).insert(2, extra_town)
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_mid), &"invalid_node_town",
		"RouteV2 interior town node with unknown town_id rejected")
	var dup_id: Dictionary = base_tpl.duplicate(true)
	(dup_id["nodes"] as Array)[1]["id"] = (dup_id["nodes"] as Array)[0]["id"]
	_assert_eq(RouteTemplates.validate(&"twin_city_road", dup_id), &"duplicate_node_id",
		"RouteV2 duplicate intercity node id rejected")

	var bad_sb_type: Dictionary = base_tpl.duplicate(true)
	(bad_sb_type["nodes"] as Array)[2]["side_branch"] = "not_a_dict"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_sb_type), &"invalid_side_branch",
		"RouteV2 non-dictionary side_branch rejected")
	var bad_sb_lock: Dictionary = base_tpl.duplicate(true)
	((bad_sb_lock["nodes"] as Array)[2]["side_branch"] as Dictionary)["locked"] = "true"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_sb_lock), &"invalid_side_branch",
		"RouteV2 non-bool side_branch.locked rejected")
	var missing_sb: Dictionary = base_tpl.duplicate(true)
	(missing_sb["nodes"] as Array)[2].erase("side_branch")
	_assert_eq(RouteTemplates.validate(&"twin_city_road", missing_sb), &"invalid_side_branch",
		"RouteV2 crossroad without side_branch rejected")
	var bad_preview: Dictionary = base_tpl.duplicate(true)
	((((bad_preview["nodes"] as Array)[2]) as Dictionary)["side_branch"] as Dictionary)["cave_preview"]["recommended_supplies"] = -3
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_preview), &"invalid_cave_preview",
		"RouteV2 negative cave_preview recommended_supplies rejected")
	var bad_preview_enc: Dictionary = base_tpl.duplicate(true)
	((((bad_preview_enc["nodes"] as Array)[2]) as Dictionary)["side_branch"] as Dictionary)["cave_preview"]["encounter_ids"] = ["no_such_encounter"]
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_preview_enc), &"invalid_cave_preview",
		"RouteV2 cave_preview unknown encounter id rejected")
	var wrong_id: Dictionary = base_tpl.duplicate(true)
	wrong_id["id"] = "wrong_route_id"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", wrong_id), &"route_id_mismatch",
		"RouteV2 override template id mismatch rejected")
	_assert_eq(RouteTemplates.validate(&"nonexistent_route_v2"), &"unknown_route",
		"RouteV2 unknown route still returns unknown_route")

	var towns_dup: Dictionary = RouteTemplates.TOWNS.duplicate(true)
	towns_dup["city_a"]["quest_ids"] = [&"bounty_goblin_chief", &"bounty_goblin_chief"]
	_assert_eq(RouteTemplates.validate_towns(towns_dup), &"duplicate_town_quest",
		"RouteV2 duplicate quest inside one town board rejected")
	var towns_empty_q: Dictionary = RouteTemplates.TOWNS.duplicate(true)
	towns_empty_q["city_b"]["quest_ids"] = []
	_assert_eq(RouteTemplates.validate_towns(towns_empty_q), &"invalid_town_quests",
		"RouteV2 empty town quest_ids rejected")
	var towns_unknown_q: Dictionary = RouteTemplates.TOWNS.duplicate(true)
	towns_unknown_q["city_a"]["quest_ids"] = [&"quest_does_not_exist"]
	_assert_eq(RouteTemplates.validate_towns(towns_unknown_q), &"unknown_town_quest",
		"RouteV2 unregistered quest_id rejected")
	var towns_overlap: Dictionary = RouteTemplates.TOWNS.duplicate(true)
	towns_overlap["city_b"]["quest_ids"] = [&"bounty_goblin_chief"]
	_assert_eq(RouteTemplates.validate_towns(towns_overlap), &"town_quest_overlap",
		"RouteV2 cross-town duplicate quest ownership rejected")
	var towns_bg: Dictionary = RouteTemplates.TOWNS.duplicate(true)
	towns_bg["city_a"]["bg"] = ""
	_assert_eq(RouteTemplates.validate_towns(towns_bg), &"invalid_town_bg",
		"RouteV2 blank town bg rejected")
	_assert_eq(RouteTemplates.validate(&"twin_city_road"), &"", "RouteV2 override tampering never mutates TEMPLATES")
	_assert_eq(RouteTemplates.validate_towns(RouteTemplates.TOWNS), &"", "RouteV2 TOWNS const untouched after tamper tests")


func _test_side_branch_placeholder_v2() -> void:
	var nodes := RouteTemplates.nodes_for(&"twin_city_road")
	_assert_eq(nodes.size(), 5, "RouteV2 twin_city_road still has 5 mainline nodes")
	_assert_eq(RouteTemplates.ROUTE_ORDER.size(), 4, "RouteV2 ROUTE_ORDER still has 4 routes")
	var raw_branch: Dictionary = nodes[2].get("side_branch", {})
	_assert_eq(StringName(str(raw_branch.get("id", ""))), &"cave_detour", "RouteV2 cave side branch id unchanged")
	# V4-21: the branch is now open and carries its own node sequence.
	_assert_false(bool(raw_branch.get("locked", true)), "RouteV2 side_branch is unlocked (V4-21 cave detour open)")

	var info := RouteTemplates.side_branch_info(&"twin_city_road")
	_assert_false(info.is_empty(), "RouteV2 side_branch_info default returns branch data")
	_assert_false(bool(info.get("locked", true)), "RouteV2 side_branch_info reports locked=false")
	_assert_eq(StringName(str(info.get("id", ""))), &"cave_detour", "RouteV2 side_branch_info id cave_detour")
	_assert_eq(StringName(str(info.get("route_id", ""))), &"twin_city_road", "RouteV2 side_branch_info stamps route_id")
	_assert_eq(int(info.get("node_index", -1)), 2, "RouteV2 side_branch_info stamps node_index 2")
	_assert_eq(str(info.get("node_id", "")), "crossroad_clearing", "RouteV2 side_branch_info stamps crossroad node_id")
	var preview: Dictionary = info.get("cave_preview", {})
	_assert_true(not preview.is_empty(), "RouteV2 cave_preview metadata present")
	_assert_true(int(preview.get("recommended_supplies", 0)) > 0, "RouteV2 cave_preview recommends positive supplies")
	_assert_false(str(preview.get("encounter_hint", "")).is_empty(), "RouteV2 cave_preview encounter hint non-empty")
	_assert_false(str(preview.get("unlock_condition", "")).is_empty(), "RouteV2 cave_preview unlock condition non-empty")
	var enc_ok := true
	for eid_var in (preview.get("encounter_ids", []) as Array):
		if not EncounterTable.list_ids().has(StringName(str(eid_var))):
			enc_ok = false
	_assert_true(enc_ok and (preview.get("encounter_ids", []) as Array).size() > 0,
		"RouteV2 cave_preview encounter ids all registered in EncounterTable")

	# V4-21: branch_nodes contract — battle/treasure/battle cave sequence.
	var branch_nodes := RouteTemplates.side_branch_nodes(&"twin_city_road")
	_assert_eq(branch_nodes.size(), 3, "RouteV2 cave branch carries 3 branch nodes")
	_assert_eq(str(branch_nodes[0].get("id", "")), "cave_gate", "RouteV2 branch node 0 is cave_gate")
	_assert_eq(str(branch_nodes[1].get("id", "")), "cave_depth", "RouteV2 branch node 1 is cave_depth")
	_assert_eq(str(branch_nodes[2].get("id", "")), "cave_exit", "RouteV2 branch node 2 is cave_exit")
	var kinds_ok := StringName(str(branch_nodes[0].get("type", ""))) == &"battle" \
		and StringName(str(branch_nodes[1].get("type", ""))) == &"treasure" \
		and StringName(str(branch_nodes[2].get("type", ""))) == &"battle"
	_assert_true(kinds_ok, "RouteV2 branch node kinds normalize to battle/treasure/battle")
	var contract_ok := true
	for bn in branch_nodes:
		if str(bn.get("type", "")).is_empty() or str(bn.get("bg_key", "")).is_empty() \
				or not bn.has("supplies_cost") or str(bn.get("id", "")).is_empty():
			contract_ok = false
	_assert_true(contract_ok, "RouteV2 branch nodes normalize id/type/bg_key/supplies_cost")
	_assert_eq(StringName(str(branch_nodes[0].get("bg_key", ""))), &"bg_cave", "RouteV2 branch nodes use the cave bg")
	var enc_branch_ok := true
	for bn in branch_nodes:
		var eid := StringName(str(bn.get("encounter_id", "")))
		if eid != &"" and not EncounterTable.list_ids().has(eid):
			enc_branch_ok = false
	_assert_true(enc_branch_ok, "RouteV2 branch encounter ids registered in EncounterTable")

	# V4-21: spliced_nodes — detour splices after the crossroad, main road does not.
	var spliced := RouteTemplates.spliced_nodes(&"twin_city_road", 2, true)
	_assert_eq(spliced.size(), 8, "RouteV2 spliced route has 8 nodes (5 mainline + 3 branch)")
	_assert_eq(str(spliced[2].get("id", "")), "crossroad_clearing", "RouteV2 splice keeps crossroad at index 2")
	_assert_eq(str(spliced[3].get("id", "")), "cave_gate", "RouteV2 splice inserts cave_gate right after crossroad")
	_assert_eq(str(spliced[5].get("id", "")), "cave_exit", "RouteV2 splice keeps cave_exit at index 5")
	_assert_eq(str(spliced[7].get("id", "")), "city_b_arrive", "RouteV2 splice keeps city_b arrival last")
	var unspliced := RouteTemplates.spliced_nodes(&"twin_city_road", 2, false)
	_assert_eq(unspliced.size(), 5, "RouteV2 take_branch=false keeps the 5-node mainline")
	_assert_eq(RouteTemplates.spliced_nodes(&"twin_city_road", 1, true).size(), 5,
		"RouteV2 splicing at a non-crossroad index is a no-op")
	_assert_eq(RouteTemplates.spliced_nodes(&"standard_patrol", 0, true).size(), 7,
		"RouteV2 routes without a crossroad never splice")

	# Template immutability under mutation.
	info["locked"] = true
	info["label"] = "MUTATED_BRANCH"
	preview["recommended_supplies"] = 999
	(preview["encounter_ids"] as Array).append(&"mutated_enc")
	var fresh := RouteTemplates.side_branch_info(&"twin_city_road", 2)
	_assert_false(bool(fresh.get("locked", true)), "RouteV2 mutating side_branch_info result never mutates template (stays unlocked)")
	_assert_eq(str(fresh.get("label", "")), "洞穴支线", "RouteV2 mutated label copy never touches the template label")
	_assert_eq(int((fresh.get("cave_preview", {}) as Dictionary).get("recommended_supplies", 0)), 4,
		"RouteV2 nested cave_preview is deep-copied")
	_assert_eq((fresh.get("cave_preview", {}) as Dictionary).get("encounter_ids", []).size(), 2,
		"RouteV2 nested cave_preview encounter_ids array is deep-copied")
	_assert_true(RouteTemplates.side_branch_info(&"twin_city_road", 1).is_empty(),
		"RouteV2 side_branch_info non-crossroad node returns empty dict")
	_assert_true(RouteTemplates.side_branch_info(&"twin_city_road", 99).is_empty(),
		"RouteV2 side_branch_info out-of-bounds index returns empty dict")
	_assert_true(RouteTemplates.side_branch_info(&"unknown_route", 2).is_empty(),
		"RouteV2 side_branch_info unknown route returns empty dict")

	# V4-21 validation: open branches must carry a valid branch_nodes sequence.
	var bad_nodes_type: Dictionary = RouteTemplates.get_template(&"twin_city_road")
	((bad_nodes_type["nodes"] as Array)[2]["side_branch"] as Dictionary)["branch_nodes"] = "not_an_array"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_nodes_type), &"invalid_branch_nodes",
		"RouteV2 non-array branch_nodes rejected")
	var bad_nodes_empty: Dictionary = RouteTemplates.get_template(&"twin_city_road")
	(bad_nodes_empty["nodes"] as Array)[2]["side_branch"].erase("branch_nodes")
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_nodes_empty), &"invalid_branch_nodes",
		"RouteV2 open branch without branch_nodes rejected")
	var bad_node_kind: Dictionary = RouteTemplates.get_template(&"twin_city_road")
	((bad_node_kind["nodes"] as Array)[2]["side_branch"] as Dictionary)["branch_nodes"][0]["kind"] = "nope"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_node_kind), &"invalid_branch_nodes",
		"RouteV2 branch node with unknown kind rejected")
	var bad_node_enc: Dictionary = RouteTemplates.get_template(&"twin_city_road")
	((bad_node_enc["nodes"] as Array)[2]["side_branch"] as Dictionary)["branch_nodes"][0]["encounter_id"] = "no_such_enc"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_node_enc), &"invalid_branch_nodes",
		"RouteV2 branch node with unknown encounter rejected")
	var bad_node_sup: Dictionary = RouteTemplates.get_template(&"twin_city_road")
	((bad_node_sup["nodes"] as Array)[2]["side_branch"] as Dictionary)["branch_nodes"][1]["supplies"] = 9
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_node_sup), &"invalid_branch_nodes",
		"RouteV2 branch node with out-of-range supplies rejected")
	var bad_node_item: Dictionary = RouteTemplates.get_template(&"twin_city_road")
	((bad_node_item["nodes"] as Array)[2]["side_branch"] as Dictionary)["branch_nodes"][1]["item_id"] = "no_such_item"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_node_item), &"invalid_branch_nodes",
		"RouteV2 branch node with unknown item rejected")
	var bad_node_dup: Dictionary = RouteTemplates.get_template(&"twin_city_road")
	((bad_node_dup["nodes"] as Array)[2]["side_branch"] as Dictionary)["branch_nodes"][2]["id"] = "cave_gate"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", bad_node_dup), &"invalid_branch_nodes",
		"RouteV2 duplicate branch node id rejected")
	_assert_eq(RouteTemplates.validate(&"twin_city_road"), &"", "RouteV2 real twin_city_road validates after branch tampering")
	_assert_true(bool(RouteTemplates.side_branch_info(&"twin_city_road").get("locked", true)) == false,
		"RouteV2 tampering never flips the template branch back to locked")


func _test_sidecar_boundary_and_restore_v2() -> void:
	var sm: Node = root.get_node_or_null("SaveManager")
	if sm == null:
		sm = load("res://autoload/SaveManager.gd").new() as Node
		root.add_child(sm)
	_assert_true(sm != null, "RouteV2 SaveManager available")
	if sm == null:
		return
	var gs: Node = root.get_node_or_null("GameState")
	var prev_state: CycleStateData = gs.call("get_cycle_state") if gs != null else null

	var session := GameSession.new()
	_assert_true(session.set_route(&"twin_city_road"), "RouteV2 sidecar session selects twin_city_road")
	session.current_node = 2
	session.current_town_id = &"city_b"
	session.set_supplies(11)
	session.light_system.light = 72
	session.roster[0]["hp"] = 21
	session.roster[0]["cp"] = 44
	session.roster[0]["stress"] = 17
	var snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_eq(int(snap.get("snapshot_version", 0)), 2, "RouteV2 snapshot exposes snapshot_version 2")
	_assert_eq(int(snap.get("version", 0)), 1, "RouteV2 snapshot keeps legacy version 1 for compatibility")
	_assert_eq(StringName(sm.call("validate_sidecar_isolation", snap)), &"",
		"RouteV2 canonical capture passes sidecar Meta isolation check")
	var summary: Dictionary = sm.call("sidecar_summary", snap)
	_assert_true(bool(summary.get("valid", false)), "RouteV2 sidecar_summary marks canonical snapshot valid")
	_assert_true((summary.get("forbidden_keys", []) as Array).is_empty(), "RouteV2 canonical summary has no forbidden Meta keys")
	for meta_key in ["talent_points", "unlocked_talents", "legacy_tokens", "legacy_progress", "building_levels",
			"hero_bond_levels", "carried_item_ids", "cycle_number", "gold", "world_flags", "quest_states", "current_day"]:
		_assert_false(snap.has(meta_key), "RouteV2 sidecar excludes Meta key %s" % meta_key)

	# Pure in-memory boundary & conflict cases.
	var neg_sup: Dictionary = snap.duplicate(true)
	neg_sup["supplies"] = -42
	var neg_target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", neg_target, neg_sup)), "RouteV2 negative supplies snapshot applies")
	_assert_eq(neg_target.get_supplies(), 0, "RouteV2 negative supplies clamped to 0")

	var high_sup: Dictionary = snap.duplicate(true)
	high_sup["supplies"] = 999
	var high_target := GameSession.new()
	sm.call("apply_session_snapshot", high_target, high_sup)
	_assert_eq(high_target.get_supplies(), 999, "RouteV2 supplies above STARTING_SUPPLIES not wrongly capped")

	var dark_snap: Dictionary = snap.duplicate(true)
	dark_snap["light"] = -25
	var dark_target := GameSession.new()
	sm.call("apply_session_snapshot", dark_target, dark_snap)
	_assert_eq(int(dark_target.light_system.light), 0, "RouteV2 negative light clamped to 0")
	dark_snap["light"] = 240
	sm.call("apply_session_snapshot", dark_target, dark_snap)
	_assert_eq(int(dark_target.light_system.light), 100, "RouteV2 over-max light clamped to LightSystem.MAX_LIGHT (100)")

	var route_conflict: Dictionary = snap.duplicate(true)
	route_conflict["route_id"] = "twin_city_road"
	route_conflict["current_route_id"] = "standard_patrol"
	_assert_eq(StringName(sm.call("resolve_snapshot_route_id", route_conflict)), &"twin_city_road",
		"RouteV2 route_id priority over current_route_id in conflict helper")
	var rc_target := GameSession.new()
	sm.call("apply_session_snapshot", rc_target, route_conflict)
	_assert_eq(rc_target.route_id, &"twin_city_road", "RouteV2 apply honors route_id on conflict")

	route_conflict["route_id"] = "standard_patrol"
	route_conflict["current_route_id"] = "twin_city_road"
	_assert_eq(StringName(sm.call("resolve_snapshot_route_id", route_conflict)), &"standard_patrol",
		"RouteV2 route_id priority holds for legacy route value too")
	var alias_only: Dictionary = snap.duplicate(true)
	alias_only["route_id"] = "broken_route"
	alias_only["current_route_id"] = "twin_city_road"
	_assert_eq(StringName(sm.call("resolve_snapshot_route_id", alias_only)), &"twin_city_road",
		"RouteV2 invalid route_id falls back to valid current_route_id")

	var huge_node: Dictionary = snap.duplicate(true)
	huge_node["current_node"] = 999
	huge_node["current_node_id"] = ""
	var huge_target := GameSession.new()
	sm.call("apply_session_snapshot", huge_target, huge_node)
	_assert_eq(huge_target.current_node, huge_target.dungeon_nodes.size() - 1,
		"RouteV2 oversized current_node clamps to last node when current_node_id empty")

	# Isolation checker negative cases (pure dictionary copies).
	var leak_meta: Dictionary = snap.duplicate(true)
	leak_meta["talent_points"] = 5
	_assert_eq(StringName(sm.call("validate_sidecar_isolation", leak_meta)), &"forbidden_meta_field",
		"RouteV2 isolation validator rejects talent_points leak")
	var leak_gold: Dictionary = snap.duplicate(true)
	leak_gold["gold"] = 100
	_assert_eq(StringName(sm.call("validate_sidecar_isolation", leak_gold)), &"forbidden_meta_field",
		"RouteV2 isolation validator rejects gold leak")
	var miss_sup: Dictionary = snap.duplicate(true)
	miss_sup.erase("supplies")
	_assert_eq(StringName(sm.call("validate_sidecar_isolation", miss_sup)), &"missing_supplies",
		"RouteV2 isolation validator flags missing supplies")
	leak_meta["supplies_missing_too"] = true
	miss_sup["talent_points"] = 1
	var miss_summary: Dictionary = sm.call("sidecar_summary", miss_sup)
	_assert_false(bool(miss_summary.get("valid", true)), "RouteV2 sidecar_summary invalid for missing supplies")
	_assert_true((miss_summary.get("missing_keys", []) as Array).has("supplies"),
		"RouteV2 sidecar_summary lists missing supplies key")
	var miss_light: Dictionary = snap.duplicate(true)
	miss_light.erase("light")
	_assert_eq(StringName(sm.call("validate_sidecar_isolation", miss_light)), &"missing_light",
		"RouteV2 isolation validator flags missing light")
	var miss_route: Dictionary = snap.duplicate(true)
	miss_route.erase("route_id")
	_assert_eq(StringName(sm.call("validate_sidecar_isolation", miss_route)), &"missing_route_id",
		"RouteV2 isolation validator flags missing route_id")
	var miss_pos: Dictionary = snap.duplicate(true)
	miss_pos["current_node"] = null
	miss_pos["current_node_id"] = ""
	_assert_eq(StringName(sm.call("validate_sidecar_isolation", miss_pos)), &"missing_position",
		"RouteV2 isolation validator flags missing position")

	# Dual-file save/load roundtrip on an isolated custom path.
	var st := CycleStateData.new()
	st.talent_points = 5
	st.legacy_tokens = 3
	st.gold = 777
	st.building_levels = {"sanitarium": 2, "guild_board": 2, "forge": 1}
	st.hero_bond_levels = {"hero_1": 4}
	st.carried_item_ids = [&"abyss_amulet"]
	var tmp_tres := "user://test_dungeon_route_sidecar_v2_%d.tres" % OS.get_process_id()
	var tmp_json := str(sm.call("session_snapshot_path", tmp_tres))
	var save_res: Dictionary = sm.call("save_session_game", session, st, tmp_tres)
	_assert_true(bool(save_res.get("ok", false)), "RouteV2 save_session_game writes custom .tres + sidecar")

	var tres_text := ""
	if FileAccess.file_exists(tmp_tres):
		var tf := FileAccess.open(tmp_tres, FileAccess.READ)
		if tf != null:
			tres_text = tf.get_as_text()
			tf.close()
	_assert_true(not tres_text.is_empty(), "RouteV2 custom main .tres file non-empty")
	_assert_false(tres_text.contains("\"supplies\"") or tres_text.contains("supplies ="),
		"RouteV2 main .tres text never serializes supplies")
	_assert_false(tres_text.contains("current_node") or tres_text.contains("current_route_id") or tres_text.contains("\"route_id\""),
		"RouteV2 main .tres text never serializes route/node sidecar fields")
	_assert_true(tres_text.contains("talent_points") and tres_text.contains("building_levels"),
		"RouteV2 main .tres text still carries CycleStateData Meta fields")

	var loaded_session := GameSession.new()
	loaded_session.set_route(&"standard_patrol", true)
	loaded_session.set_supplies(1)
	loaded_session.light_system.light = 12
	loaded_session.current_node = 5
	var load_res: Dictionary = sm.call("load_session_game", loaded_session, tmp_tres)
	_assert_true(bool(load_res.get("ok", false)) and bool(load_res.get("session_restored", false)),
		"RouteV2 load_session_game restores .tres and .session.json")
	_assert_eq(loaded_session.get_supplies(), 11, "RouteV2 disk roundtrip restores supplies 11")
	_assert_eq(int(loaded_session.light_system.light), 72, "RouteV2 disk roundtrip restores light 72")
	_assert_eq(loaded_session.route_id, &"twin_city_road", "RouteV2 disk roundtrip restores route_id")
	_assert_eq(loaded_session.current_node, 2, "RouteV2 disk roundtrip restores current_node")
	_assert_eq(loaded_session.current_town_id, &"city_b", "RouteV2 disk roundtrip restores current_town_id")
	var recapped: Dictionary = sm.call("capture_session_snapshot", loaded_session)
	_assert_eq(str(recapped.get("current_route_id", "")), "twin_city_road", "RouteV2 restored current_route_id alias consistent")
	_assert_eq(str(recapped.get("current_node_id", "")), "crossroad_clearing", "RouteV2 restored current_node_id consistent")

	# Corrupted sidecar JSON falls back to .tres-only success without partial apply.
	var corrupt_f := FileAccess.open(tmp_json, FileAccess.WRITE)
	corrupt_f.store_string("{broken_sidecar_json")
	corrupt_f.close()
	var fallback_session := GameSession.new()
	fallback_session.set_supplies(7)
	fallback_session.light_system.light = 55
	var corrupt_res: Dictionary = sm.call("load_session_game", fallback_session, tmp_tres)
	_assert_true(bool(corrupt_res.get("ok", false)), "RouteV2 corrupt sidecar never blocks valid .tres load")
	_assert_false(bool(corrupt_res.get("session_restored", true)), "RouteV2 corrupt sidecar reports session_restored=false")
	_assert_eq(StringName(corrupt_res.get("warning", &"")), &"invalid_sidecar", "RouteV2 corrupt sidecar warns invalid_sidecar")
	_assert_eq(fallback_session.get_supplies(), 7, "RouteV2 corrupt sidecar leaves session supplies unmutated")
	_assert_eq(int(fallback_session.light_system.light), 55, "RouteV2 corrupt sidecar leaves session light unmutated")

	# Malformed JSON types (string/object instead of numbers) never throw or poison fields.
	var type_bad: Dictionary = snap.duplicate(true)
	type_bad["light"] = {"bad": 1}
	type_bad["supplies"] = [1, 2]
	type_bad["current_node"] = {}
	var type_target := GameSession.new()
	var type_ok: bool = bool(sm.call("apply_session_snapshot", type_target, type_bad))
	_assert_true(type_ok and int(type_target.light_system.light) >= 0 and type_target.get_supplies() >= 0,
		"RouteV2 malformed non-numeric JSON field types fall back safely")

	for p in [tmp_tres, tmp_json]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	_assert_false(FileAccess.file_exists(tmp_tres) or FileAccess.file_exists(tmp_json),
		"RouteV2 custom sidecar test files cleaned up")
	if gs != null and prev_state != null:
		gs.call("set_cycle_state", prev_state)


func _collect_visible_controls(node: Node, out: Array[Control]) -> void:
	if node is Control and (node as Control).visible:
		out.append(node as Control)
	for child in node.get_children():
		_collect_visible_controls(child, out)


func _dungeon_overflow(map_ctrl: Control) -> Array[String]:
	var bounds := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var ctrls: Array[Control] = []
	_collect_visible_controls(map_ctrl, ctrls)
	var over: Array[String] = []
	for c in ctrls:
		if not (c is Button or c is Label):
			continue
		var r := c.get_global_rect()
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if not bounds.encloses(r):
			over.append("%s '%s' %s" % [c.get_class(), str(c.get("text")), str(r)])
	return over


func _test_dungeon_map_march_feedback_v2() -> void:
	var ui_session := GameSession.new()
	ui_session.set_route(&"twin_city_road", true)
	ui_session.current_town_id = &"city_a"
	ui_session.set_supplies(6)
	var map_ctrl: Control = load("res://scripts/ui/DungeonMap.gd").new()
	map_ctrl.set("session", ui_session)
	root.add_child(map_ctrl)
	map_ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	map_ctrl.size = Vector2(1280, 720)
	await process_frame

	var scene_child_count := root.get_child_count()
	var map_child_count := map_ctrl.get_child_count()
	_assert_true(map_child_count >= 1 and map_ctrl.get_child(0) is PanelContainer,
		"RouteV2 DungeonMap has UiBuilder backdrop as first child")
	var route_info := map_ctrl.get("_route_info_label") as Label
	_assert_true(route_info.text.contains("双城官道") and route_info.text.contains("城邦A·晨风哨站"),
		"RouteV2 pre-departure route info shows route and city_a name")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "RouteV2 DungeonMap initial layout fits 1280x720")

	map_ctrl.call("_on_route_card_pressed", 0)
	await process_frame
	var state: Dictionary = map_ctrl.call("march_feedback_state")
	_assert_eq(ui_session.current_node, 0, "RouteV2 march step 0 reaches departure node")
	_assert_eq(StringName(ui_session.current_town_id), &"city_a", "RouteV2 departure stays in city_a")
	_assert_true(route_info.text.contains("出发城邦") and route_info.text.contains("城邦A·晨风哨站"),
		"RouteV2 departure route info names departure town")
	_assert_eq(int(state.get("parallax_steps", 0)), 1, "RouteV2 intercity march increments parallax step counter")
	var banner := map_ctrl.get("_bg_banner") as TextureRect
	_assert_true(banner.scale.x >= 0.99 and banner.scale.x <= 1.2, "RouteV2 banner parallax scale stays subtle and bounded")
	_assert_eq(root.get_child_count(), scene_child_count, "RouteV2 march adds zero top-level scene nodes")

	# Refused non-next card click -> pause bubble, no advance.
	map_ctrl.call("_on_route_card_pressed", 0)
	await process_frame
	state = map_ctrl.call("march_feedback_state")
	var log_label := map_ctrl.get("_log_label") as Label
	_assert_eq(ui_session.current_node, 0, "RouteV2 non-next card click stays on current node")
	_assert_eq(int(state.get("pause_bubble_count", 0)), 1, "RouteV2 non-next card click records pause bubble")
	_assert_true(str(state.get("pause_bubble_text", "")).contains("行军暂停") and str(state.get("pause_bubble_text", "")).contains("只能"),
		"RouteV2 pause bubble text names pause and only-next rule")
	_assert_true(log_label.text.contains("行军暂停"), "RouteV2 existing _log_label surfaces pause bubble without new nodes")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "RouteV2 layout fits after pause bubble")

	map_ctrl.call("_on_route_card_pressed", 1)
	await process_frame
	_assert_eq(ui_session.current_node, 1, "RouteV2 march reaches forest battle node 1")
	_assert_eq(int(map_ctrl.get("_parallax_steps")), 2, "RouteV2 parallax counter tracks second march step")

	# V4-21 open crossroad arrival: stays at main-line node 2, logs 已开放 + shows choice buttons.
	map_ctrl.call("_on_route_card_pressed", 2)
	await process_frame
	_assert_eq(ui_session.current_node, 2, "RouteV2 crossroad arrival advances only to main-line crossroad")
	var joined_log := " ".join(ui_session.event_log)
	_assert_true(joined_log.contains("已开放") and joined_log.contains("洞穴支线"),
		"RouteV2 crossroad keeps 已开放 cave announcement contract")
	_assert_true(log_label.text.contains("行军暂停"), "RouteV2 crossroad pause bubble visible in existing log label")
	var side_row := map_ctrl.get("_side_preview_row") as HBoxContainer
	var side_label := map_ctrl.get("_side_preview_label") as Label
	_assert_true(side_row.visible, "RouteV2 side branch preview row visible at crossroad")
	_assert_true(side_label.text.contains("已开放") and side_label.text.contains("建议补给"),
		"RouteV2 side preview label carries open-branch details")
	var choice_row := map_ctrl.get("_side_choice_row") as HBoxContainer
	_assert_true(choice_row.visible, "RouteV2 choice row visible on the open crossroad")
	_assert_true(choice_row.get_node_or_null("MainRoadButton") != null, "RouteV2 MainRoadButton exists on the open crossroad")
	_assert_true(choice_row.get_node_or_null("CaveDetourButton") != null, "RouteV2 CaveDetourButton exists on the open crossroad")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "RouteV2 crossroad preview layout fits 1280x720")
	_assert_eq(map_ctrl.get("_route_box").get_child_count(), 9, "RouteV2 5-card intercity route keeps 9 card/link children")

	var pauses_before: int = int(map_ctrl.get("_pause_bubble_count"))
	map_ctrl.call("_on_route_card_pressed", 2)
	await process_frame
	_assert_eq(ui_session.current_node, 2, "RouteV2 clicking crossroad card while on crossroad does not detour/advance")
	_assert_eq(int(map_ctrl.get("_pause_bubble_count")), pauses_before + 1, "RouteV2 refused crossroad re-click increments pause count")

	# Supply shortage torch pause bubble.
	ui_session.set_supplies(0)
	map_ctrl.call("_on_torch")
	await process_frame
	_assert_true(str(map_ctrl.get("_pause_bubble_text")).contains("行军暂停") and str(map_ctrl.get("_pause_bubble_text")).contains("补给不足"),
		"RouteV2 torch with 0 supplies reports pause bubble with supply reason")
	_assert_eq(ui_session.get_supplies(), 0, "RouteV2 failed torch keeps supplies non-negative at 0")

	# V4-21: choosing the cave detour splices the branch into the route.
	map_ctrl.call("_on_cave_detour_chosen")
	await process_frame
	_assert_true(ui_session.side_branch_taken, "RouteV2 cave detour choice sets side_branch_taken")
	_assert_eq(ui_session.dungeon_nodes.size(), 8, "RouteV2 detour splices 3 branch nodes into the route")
	_assert_eq(str(ui_session.dungeon_nodes[3].get("id", "")), "cave_gate", "RouteV2 detour places cave_gate at index 3")
	_assert_false(choice_row.visible, "RouteV2 choice row hides after taking the detour")
	_assert_eq(map_ctrl.get("_route_box").get_child_count(), 15, "RouteV2 spliced route keeps 15 card/link children")
	_assert_true(" ".join(ui_session.event_log).contains("队伍转入"), "RouteV2 detour decision is logged")
	_assert_true(ui_session.take_cave_detour() == false, "RouteV2 taking the detour twice is refused")

	# March through the cave branch: battle -> treasure -> battle -> rejoined mainline.
	ui_session.set_supplies(5)
	map_ctrl.call("_on_route_card_pressed", 3)
	await process_frame
	_assert_eq(ui_session.current_node, 3, "RouteV2 cave_gate battle node is index 3 after splice")
	_assert_eq(StringName(str(ui_session.pending_encounter_id)), &"goblin_patrol",
		"RouteV2 cave_gate routes goblin_patrol")
	var cave_banner := map_ctrl.get("_bg_banner") as TextureRect
	var cave_banner_path := str(cave_banner.texture.resource_path) if cave_banner.texture != null else ""
	_assert_true(cave_banner_path.contains("bg_cave"), "RouteV2 cave branch banner shows bg_cave")
	map_ctrl.call("_on_route_card_pressed", 4)
	await process_frame
	_assert_eq(ui_session.current_node, 4, "RouteV2 cave_depth treasure node is index 4")
	_assert_true(" ".join(ui_session.event_log).contains("密室"), "RouteV2 cave treasure claim is logged")
	map_ctrl.call("_on_route_card_pressed", 5)
	await process_frame
	_assert_eq(StringName(str(ui_session.pending_encounter_id)), &"crag_skirmishers",
		"RouteV2 cave_exit routes crag_skirmishers")
	map_ctrl.call("_on_route_card_pressed", 6)
	await process_frame
	_assert_eq(StringName(str(ui_session.dungeon_nodes[6].get("id", ""))), "forest_ambush_2",
		"RouteV2 splice rejoins the mainline after the cave branch")
	map_ctrl.call("_on_route_card_pressed", 7)
	await process_frame
	_assert_eq(ui_session.current_node, 7, "RouteV2 reaches city_b arrival node 7")
	_assert_eq(StringName(ui_session.current_town_id), &"city_b", "RouteV2 arrival updates current_town_id to city_b")
	_assert_false(ui_session.expedition_active, "RouteV2 city_b arrival ends expedition_active")
	_assert_true(route_info.text.contains("抵达城邦") and route_info.text.contains("城邦B·灰岩城"),
		"RouteV2 arrival route info names city_b")
	map_ctrl.call("refresh")
	await process_frame
	_assert_true(route_info.text.contains("城邦B·灰岩城") and str(map_ctrl.get("_status_label").text).contains("灰岩城"),
		"RouteV2 returning/refreshing at city_b keeps header and info consistent with city_b")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "RouteV2 city_b arrival layout fits 1280x720")

	# Explicit reset & route switch reset counters and banner transform.
	map_ctrl.call("reset_march_feedback")
	state = map_ctrl.call("march_feedback_state")
	_assert_eq(int(state.get("parallax_steps", -1)), 0, "RouteV2 reset_march_feedback clears parallax steps")
	_assert_eq(int(state.get("pause_bubble_count", -1)), 0, "RouteV2 reset_march_feedback clears pause bubble count")
	_assert_eq(banner.scale, Vector2.ONE, "RouteV2 reset_march_feedback restores banner scale")
	ui_session.set_supplies(6)
	map_ctrl.call("_on_select_route", &"standard_patrol")
	await process_frame
	_assert_eq(ui_session.route_id, &"standard_patrol", "RouteV2 route switch after arrival succeeds")
	_assert_eq(int(map_ctrl.get("_parallax_steps")), 0, "RouteV2 route switch resets parallax counter")
	_assert_eq((map_ctrl.get("_route_box") as HBoxContainer).get_child_count(), 13,
		"RouteV2 standard route keeps 13 card/link children")
	_assert_eq(root.get_child_count(), scene_child_count, "RouteV2 full march lifecycle creates no stray root nodes")
	_assert_eq(map_ctrl.get_child_count(), map_child_count, "RouteV2 DungeonMap direct child count unchanged by feedback")

	map_ctrl.queue_free()
	await process_frame


## V4-32: dark-dungeon horizontal stage + bottom-right branching minimap.
## Covers compact status strip, party silhouettes / enemy shadow, torch halo,
## minimap geometry and node preview without disturbing legacy contracts.
func _test_dungeon_sideview_minimap_v432() -> void:
	var ui_session := GameSession.new()
	ui_session.set_route(&"standard_patrol", true)
	ui_session.set_supplies(6)
	var map_ctrl: Control = load("res://scripts/ui/DungeonMap.gd").new()
	map_ctrl.set("session", ui_session)
	root.add_child(map_ctrl)
	map_ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	map_ctrl.size = Vector2(1280, 720)
	await process_frame

	var status := map_ctrl.get("_status_label") as Label
	for key in ["光照", "补给", "火把", "遇敌×", "悬赏", "当前"]:
		_assert_true(status.text.contains(key), "V4-32 compact status strip shows %s" % key)
	for node_name in ["HorizontalStage", "StageBaseBackdrop", "BgBanner", "StageFog",
			"GroundFog", "StageOverlay", "StagePartySide", "StageEnemySide",
			"PartySilhouetteRow", "PartyPortraitRow", "EncounterShadow", "EncounterHint",
			"DungeonLowerBand", "ActionColumn", "ActionBar", "GaugeRow", "InventorySlots",
			"BranchMiniMap", "RoutePicker", "NodePreview", "NodeMapRow"]:
		_assert_true(map_ctrl.find_child(node_name, true, false) != null,
			"V4-32 dungeon UI owns %s" % node_name)

	var stage := map_ctrl.find_child("HorizontalStage", true, false) as Control
	var minimap := map_ctrl.find_child("BranchMiniMap", true, false) as Control
	var actions := map_ctrl.find_child("ActionBar", true, false) as Control
	_assert_true(stage.size.y >= 300.0, "V4-32 horizontal stage takes the main viewport height")
	_assert_true(minimap.get_global_rect().position.x > actions.get_global_rect().end.x - 2.0,
		"V4-32 branching minimap sits to the right of the action column")
	_assert_true(minimap.get_global_rect().end.y <= 720.5,
		"V4-32 branching minimap stays inside the viewport")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "V4-32 initial sideview fits 1280x720")

	var silhouettes := map_ctrl.get("_party_silhouette_row") as HBoxContainer
	_assert_eq(silhouettes.get_child_count(), 2, "V4-32 party silhouettes render both heroes")
	for c in silhouettes.get_children():
		var tr := c as TextureRect
		_assert_true(tr.texture is AtlasTexture and (tr.texture as AtlasTexture).region == Rect2(0, 0, 64, 64),
			"V4-32 hero silhouette crops the idle 64px frame")
		_assert_eq(tr.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
			"V4-32 hero silhouette uses nearest neighbour")
		_assert_true(tr.modulate.r < 0.3, "V4-32 hero silhouette is darkened")
	var portraits := map_ctrl.get("_party_portrait_row") as HBoxContainer
	_assert_true(portraits.get_child_count() >= 2, "V4-32 stage portrait strip keeps the roster portraits")

	var shadow := map_ctrl.get("_encounter_shadow") as TextureRect
	var hint := map_ctrl.get("_encounter_hint_label") as Label
	_assert_true(shadow.texture is AtlasTexture, "V4-32 enemy shadow crops the enemy idle frame")
	_assert_true(hint.text.contains("哥布林"), "V4-32 right-stage cue names the upcoming encounter")

	# Compact node cards keep full labels in tooltips and show previews on click.
	var route_box := map_ctrl.get("_route_box") as HBoxContainer
	var card0 := route_box.get_child(0) as Button
	_assert_true(card0.text.length() <= 10 and card0.tooltip_text.contains("走廊·遭遇"),
		"V4-32 minimap card is compact with full label in tooltip")
	map_ctrl.call("_on_route_card_pressed", 3)
	await process_frame
	var preview := map_ctrl.get("_corridor_label") as Label
	_assert_true(preview.text.contains("预览 4·"), "V4-32 clicking a minimap node previews it")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "V4-32 preview state fits 1280x720")

	# Dark corridor + lit torch shows the stage halo without breaking the vignette contract.
	ui_session.light_system.light = 20
	ui_session.light_system.torch_lit = true
	map_ctrl.call("refresh")
	await process_frame
	var halo := map_ctrl.get("_torch_halo_rect") as TextureRect
	_assert_true(halo != null and halo.visible, "V4-32 lit torch glows over the horizontal stage")
	_assert_true((map_ctrl.get("_vignette_rect") as TextureRect).modulate.r < 0.2,
		"V4-32 vignette is tinted deep blue instead of washing the stage tan")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "V4-32 dark lit stage fits 1280x720")

	map_ctrl.queue_free()
	await process_frame


## V4-37 (Task 1): clipped forest scroll stage component.
## Covers stage clipping, waypoint/roster reporting, the real keyboard event path
## (←/→ arrows and A/D) that never mutates session state, endpoint clamping,
## parallax layers, the forward encounter silhouette and short-route /
## empty-roster safety.
func _test_dungeon_stage_scroll_v437() -> void:
	var ui_session := GameSession.new()
	ui_session.set_route(&"standard_patrol", true)
	ui_session.set_supplies(6)
	var day_before := _current_cycle_day()

	var stage := _make_dungeon_stage(Vector2(1280, 320))
	stage.setup(ui_session.roster, ui_session.dungeon_nodes, 2, "哥布林巡逻")
	await process_frame

	_assert_true(stage.clip_contents, "V4-37 stage clips every child inside its own rect")
	for layer_name in ["FarScrollLayer", "MidScrollLayer", "GroundScrollLayer", "StagePartyLayer", "StageEncounterLayer"]:
		_assert_true(stage.find_child(layer_name, true, false) != null, "V4-37 stage owns %s" % layer_name)
	var far_layer := stage.find_child("FarScrollLayer", true, false) as Control
	var mid_layer := stage.find_child("MidScrollLayer", true, false) as Control
	var ground_layer := stage.find_child("GroundScrollLayer", true, false) as Control
	var party_layer := stage.find_child("StagePartyLayer", true, false) as Control
	var stage_layers: Array[Control] = [far_layer, mid_layer, ground_layer]
	for layer in stage_layers:
		_assert_true(layer.size.x > stage.size.x, "V4-37 %s panorama art is wider than the clipped stage" % layer.name)
		_assert_true(layer.get_child_count() >= 3, "V4-37 %s repeat-tiles the panorama" % layer.name)

	var state := stage.stage_state()
	_assert_eq(int(state["party_count"]), ui_session.roster.size(), "V4-37 stage state reports the roster party count")
	_assert_eq(int(state["waypoint_index"]), 2, "V4-37 stage state reports the current waypoint")
	_assert_eq(int(state["node_count"]), ui_session.dungeon_nodes.size(), "V4-37 stage state reports the route node count")
	_assert_true(is_equal_approx(float(state["scroll_x"]), float(state["scroll_rest"])),
		"V4-37 setup anchors the scroll on the current node")
	_assert_true(_stage_scroll_valid(state), "V4-37 anchored scroll stays inside the stage range")
	_assert_true(party_layer.get_child_count() == ui_session.roster.size(),
		"V4-37 party layer holds one standing sprite per roster entry")
	for child in party_layer.get_children():
		var sprite := child as PixelUnitSprite
		_assert_true(sprite != null and sprite.has_unit_sprite(), "V4-37 %s renders the hero sheet" % str(child.name))
		_assert_true(sprite.anim_state == &"idle", "V4-37 %s stands idle until input arrives" % str(child.name))
	var feet: Array = state["party_foot_positions"]
	_assert_eq(feet.size(), ui_session.roster.size(), "V4-37 stage reports one foot point per hero")
	for foot in feet:
		_assert_true(is_equal_approx((foot as Vector2).y, float(state["party_baseline_y"])),
			"V4-37 every hero stands on the same foot baseline")

	var silhouette := stage.find_child("EncounterSilhouette", true, false) as TextureRect
	var hint := stage.find_child("EncounterHint", true, false) as Label
	_assert_eq(hint.text, "哥布林巡逻", "V4-37 forward encounter hint shows the supplied encounter text")
	_assert_false(bool(state["encounter_hostile"]), "V4-37 a treasure ahead keeps the encounter cue non-hostile")
	_assert_true(silhouette.modulate.a < 0.5, "V4-37 non-hostile ahead fades to the low-contrast fog outline")

	stage.refresh_stage(ui_session.roster, ui_session.dungeon_nodes, 1, "哥布林·巡逻队")
	await process_frame
	state = stage.stage_state()
	_assert_eq(int(state["waypoint_index"]), 1, "V4-37 refresh_stage re-anchors from the session node index")
	_assert_true(is_equal_approx(float(state["scroll_x"]), float(state["scroll_rest"])),
		"V4-37 refresh_stage snaps the scroll back onto waypoint 1")
	_assert_true(bool(state["encounter_hostile"]), "V4-37 a battle ahead reports a hostile encounter")
	_assert_true(silhouette.texture is AtlasTexture and (silhouette.texture as AtlasTexture).region == Rect2(0, 0, 64, 64),
		"V4-37 hostile ahead draws the enemy idle frame as a forward silhouette")
	_assert_true(silhouette.modulate.a >= 0.9, "V4-37 hostile silhouette is fully opaque")
	_assert_true(hint.text.contains("哥布林"), "V4-37 hostile encounter hint carries the encounter text")

	# --- real keyboard event path: ←/→ and A/D move presentation only ---
	var scroll_before := float(stage.stage_state()["scroll_x"])
	var node_before := ui_session.current_node
	var supplies_before := ui_session.get_supplies()
	stage.call("_unhandled_key_input", _key_event(KEY_RIGHT, KEY_RIGHT))
	var right_state := stage.stage_state()
	_assert_true(float(right_state["scroll_x"]) > scroll_before, "V4-37 → key scrolls the stage rightwards")
	_assert_eq(int(right_state["party_facing"]), 1, "V4-37 → key faces the party right")
	_assert_eq(int(right_state["waypoint_index"]), 1, "V4-37 direction input never moves the business waypoint")
	stage.call("_unhandled_key_input", _key_event(KEY_LEFT, KEY_LEFT))
	stage.call("_unhandled_key_input", _key_event(KEY_LEFT, KEY_LEFT))
	var left_state := stage.stage_state()
	_assert_true(float(left_state["scroll_x"]) < float(right_state["scroll_x"]), "V4-37 ← key scrolls the stage leftwards")
	_assert_eq(int(left_state["party_facing"]), -1, "V4-37 ← key faces the party left")
	_assert_eq(int(stage.call("direction_for_key", _key_event(0, KEY_D))), 1, "V4-37 D physical key maps to a rightward step")
	_assert_eq(int(stage.call("direction_for_key", _key_event(0, KEY_A))), -1, "V4-37 A physical key maps to a leftward step")
	stage.call("_unhandled_key_input", _key_event(0, KEY_D))
	_assert_eq(int(stage.stage_state()["party_facing"]), 1, "V4-37 D key turns the party right")
	_assert_eq(ui_session.current_node, node_before, "V4-37 direction input leaves the session node untouched")
	_assert_eq(ui_session.get_supplies(), supplies_before, "V4-37 direction input never spends supplies")
	_assert_eq(_current_cycle_day(), day_before, "V4-37 direction input never advances the day")
	_assert_false(bool(stage.stage_state()["animating"]), "V4-37 direction input cancels the waypoint animation")

	# --- repeated input at the route start clamps without business side effects ---
	# Mirror the business commit DungeonMap performs before it re-anchors the stage.
	ui_session.current_node = 0
	ui_session.expedition_active = true
	stage.refresh_stage(ui_session.roster, ui_session.dungeon_nodes, 0, "雾林边缘")
	await process_frame
	var start_state := stage.stage_state()
	_assert_true(is_equal_approx(float(start_state["scroll_x"]), float(start_state["scroll_min"])),
		"V4-37 the first waypoint anchors at the left stage bound")
	for _i in range(24):
		stage.call("_unhandled_key_input", _key_event(KEY_LEFT, KEY_LEFT))
	var clamped_left := stage.stage_state()
	_assert_true(is_equal_approx(float(clamped_left["scroll_x"]), float(clamped_left["scroll_min"])),
		"V4-37 repeated ← at the route start clamps to the stage minimum")
	for _i in range(24):
		stage.call("_unhandled_key_input", _key_event(KEY_LEFT, KEY_LEFT))
	var still_left := stage.stage_state()
	_assert_true(is_equal_approx(float(still_left["scroll_x"]), float(clamped_left["scroll_x"])),
		"V4-37 clamped ← keeps the scroll pinned at the same bound")
	_assert_eq(ui_session.current_node, 0, "V4-37 clamped ← never advances the route")
	_assert_eq(ui_session.get_supplies(), supplies_before, "V4-37 clamped ← never spends supplies")
	_assert_eq(_current_cycle_day(), day_before, "V4-37 clamped ← never advances the day")
	for _i in range(24):
		stage.call("_unhandled_key_input", _key_event(KEY_RIGHT, KEY_RIGHT))
	var clamped_right := stage.stage_state()
	_assert_true(is_equal_approx(float(clamped_right["scroll_x"]), float(clamped_right["scroll_max"])),
		"V4-37 repeated → clamps at the stage maximum")
	_assert_eq(int(clamped_right["party_facing"]), 1, "V4-37 clamped → keeps the rightward facing")
	_assert_true(_stage_scroll_valid(clamped_right), "V4-37 clamped stage still reports a valid scroll window")
	var offsets: Dictionary = clamped_right["layer_offsets"]
	_assert_false(is_equal_approx(float(offsets["far"]), float(offsets["ground"])),
		"V4-37 far layer scrolls slower than the continuous ground strip")
	_assert_false(is_equal_approx(float(offsets["mid"]), float(offsets["ground"])),
		"V4-37 mid layer parallax differs from the ground strip")
	var stage_local := Rect2(Vector2.ZERO, stage.size)
	for child in party_layer.get_children():
		var sprite := child as Control
		_assert_true(stage_local.encloses(Rect2(sprite.position, sprite.size)),
			"V4-37 %s stays inside the clipped stage after clamping" % str(sprite.name))

	# --- waypoint animation after a committed business step ---
	stage.move_to_waypoint(3)
	await process_frame
	var animating_state := stage.stage_state()
	_assert_true(bool(animating_state["animating"]), "V4-37 move_to_waypoint animates towards the node anchor")
	_assert_eq(int(animating_state["waypoint_index"]), 3, "V4-37 move_to_waypoint commits the new waypoint")
	_assert_true(float(animating_state["scroll_x"]) != float(clamped_right["scroll_x"]),
		"V4-37 the waypoint animation actually moves the scroll")
	var scroll_before_cue := float(stage.stage_state()["scroll_x"])
	stage.set_encounter_text("雾中伏兵")
	_assert_eq(hint.text, "雾中伏兵", "V4-37 set_encounter_text refreshes the forward cue")
	_assert_true(is_equal_approx(float(stage.stage_state()["scroll_x"]), scroll_before_cue),
		"V4-37 set_encounter_text leaves the scroll untouched")
	stage.advance_scroll(5.0)
	var settled := stage.stage_state()
	_assert_false(bool(settled["animating"]), "V4-37 advance_scroll settles the waypoint animation deterministically")
	_assert_true(is_equal_approx(float(settled["scroll_x"]), float(settled["scroll_rest"])),
		"V4-37 settled scroll sits on the arrived node anchor")
	_assert_true(is_equal_approx(float(settled["scroll_x"]), float(settled["target_scroll_x"])),
		"V4-37 settled scroll equals the animation target")
	var mid_tiles := mid_layer.get_child(0) as TextureRect
	_assert_true(str(mid_tiles.texture.resource_path).contains("bg_"),
		"V4-37 mid scenery plate follows the arrived node bg_key")

	# --- short routes and malformed roster entries stay in bounds ---
	var short_nodes: Array[Dictionary] = [{"kind": &"battle", "label": "独行遭遇", "bg_key": "bg_cave"}]
	stage.setup([], short_nodes, 0, "")
	await process_frame
	var short_state := stage.stage_state()
	_assert_eq(int(short_state["party_count"]), 0, "V4-37 empty roster renders no party sprites")
	_assert_eq(int(short_state["waypoint_index"]), 0, "V4-37 empty roster still anchors the single-node route")
	_assert_true(_stage_scroll_valid(short_state), "V4-37 single-node route reports a valid scroll window")
	_assert_eq(party_layer.get_child_count(), 0, "V4-37 empty roster leaves the party layer empty")
	_assert_eq(hint.text, "", "V4-37 empty encounter text clears the forward cue")

	var mixed_roster: Array = [{"id": &""}, {"id": &"hero_1", "name": "凯"}, {"role": &"striker"}]
	stage.setup(mixed_roster, short_nodes, 0, "雾中敌影")
	await process_frame
	var mixed_state := stage.stage_state()
	_assert_eq(int(mixed_state["party_count"]), 1, "V4-37 roster entries without an id are skipped")
	_assert_eq(party_layer.get_child_count(), 1, "V4-37 only the identified hero gets a standing sprite")
	_assert_eq(hint.text, "雾中敌影", "V4-37 short route keeps the supplied forward cue")
	_assert_false(bool(mixed_state["encounter_hostile"]),
		"V4-37 a single-node route has no hostile node ahead")
	var short_scroll_before := float(mixed_state["scroll_x"])
	for _i in range(10):
		stage.call("_unhandled_key_input", _key_event(KEY_RIGHT, KEY_RIGHT))
	var short_scroll_after := stage.stage_state()
	_assert_true(float(short_scroll_after["scroll_x"]) > short_scroll_before,
		"V4-37 short route still walks the stage scroll")
	_assert_true(_stage_scroll_valid(short_scroll_after), "V4-37 short route scroll stays inside its own bounds")
	for child in party_layer.get_children():
		var sprite := child as Control
		_assert_true(stage_local.encloses(Rect2(sprite.position, sprite.size)),
			"V4-37 short-route hero sprite stays inside the stage")
	_assert_eq(_current_cycle_day(), day_before,
		"V4-37 short-route scrolling never advances the day")

	stage.queue_free()
	await process_frame


func _make_dungeon_stage(stage_size: Vector2) -> DungeonStage:
	var stage := DungeonStage.new()
	root.add_child(stage)
	stage.set_anchors_preset(Control.PRESET_TOP_LEFT)
	stage.size = stage_size
	return stage


func _key_event(keycode: int, physical_keycode: int = 0) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = physical_keycode
	ev.pressed = true
	return ev


func _stage_scroll_valid(state: Dictionary) -> bool:
	var scroll := float(state.get("scroll_x", 0.0))
	var lo := float(state.get("scroll_min", 0.0))
	var hi := float(state.get("scroll_max", 0.0))
	return is_finite(scroll) and is_finite(lo) and is_finite(hi) and lo <= scroll and scroll <= hi


## Autoload singletons are not compile-time identifiers in `--script` runs; resolve
## the active cycle day the same way the other dungeon tests reach GameState.
func _current_cycle_day() -> int:
	var gs: Node = root.get_node_or_null("GameState")
	if gs == null:
		return -1
	var st := gs.call("get_cycle_state") as CycleStateData
	if st == null:
		return -1
	return int(st.current_day)
