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
	await _test_dungeon_v437_hud_and_link()
	await _test_v450_walk_to_non_hostile_node()
	await _test_dungeon_inner_hud_palette()
	await _test_map_resize_during_glide()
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
	# V4-48: the march jump hides behind the fade curtain; flush it before
	# asserting stage geometry.
	var stage_walk := map_ctrl.get("_stage") as DungeonStage
	if stage_walk != null:
		stage_walk.advance_transition(1.0)
		stage_walk.advance_transition(1.0)
	var st_walk: Dictionary = map_ctrl.call("stage_state")
	_assert_eq(int(st_walk.get("waypoint_index", -99)), int(ui_session.current_node), "RouteV2 stage waypoint tracks marched node")
	_assert_eq(int(st_walk.get("node_count", 0)), ui_session.dungeon_nodes.size(), "RouteV2 stage bound to route node count")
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

	# V4-37: the torch action is gone; the low-supply pause bubble is exercised on
	# real node tolls further down the cave branch.
	_assert_true(not map_ctrl.has_method("_on_torch"), "V4-37 torch action removed from DungeonMap")

	# V4-21: choosing the cave detour splices the branch into the route.
	var stage_before: Dictionary = map_ctrl.call("stage_state")
	var strip_before: Array = (stage_before.get("strip_keys", []) as Array).duplicate()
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
	var stage_ctrl := map_ctrl.get("_stage") as DungeonStage
	_assert_true(stage_ctrl != null, "RouteV2 DungeonMap owns a live DungeonStage")
	if stage_ctrl != null:
		stage_ctrl.advance_transition(1.0)
	stage_ctrl.advance_transition(1.0)
	stage_ctrl.advance_scroll(5.0)
	var st_cave: Dictionary = map_ctrl.call("stage_state")
	_assert_eq(int(st_cave.get("node_count", -1)), ui_session.dungeon_nodes.size(),
		"RouteV2 cave branch rebuilds the stage strip for all 8 nodes")
	_assert_eq(int(st_cave.get("waypoint_index", -2)), ui_session.current_node,
		"RouteV2 stage waypoint follows the party into the cave branch")
	_assert_true(not bool(st_cave.get("animating", true))
			and absf(float(st_cave.get("scroll_x", 0.0)) - float(st_cave.get("scroll_rest", -1.0))) < 0.5,
		"RouteV2 stage glide settles on the cave_gate rest position")
	var strip_after: Array = st_cave.get("strip_keys", []) as Array
	_assert_true(strip_before != strip_after and strip_after.count("bg_cave") > strip_before.count("bg_cave"),
		"RouteV2 cave branch adds a cave plate to the stage strip")
	_assert_eq(RouteTemplates.node_bg_key(ui_session.dungeon_nodes[3]), "bg_cave", "RouteV2 cave_gate node carries bg_cave key")
	map_ctrl.call("_on_route_card_pressed", 4)
	await process_frame
	_assert_eq(ui_session.current_node, 4, "RouteV2 cave_depth treasure node is index 4")
	_assert_true(" ".join(ui_session.event_log).contains("密室"), "RouteV2 cave treasure claim is logged")
	# V4-37: supply shortage pause bubble via real node toll (no torch step cost).
	ui_session.set_supplies(0)
	map_ctrl.call("_on_route_card_pressed", 5)
	await process_frame
	_assert_true(str(map_ctrl.get("_pause_bubble_text")).contains("行军暂停") and str(map_ctrl.get("_pause_bubble_text")).contains("补给不足"),
		"RouteV2 toll with 0 supplies reports pause bubble with supply reason")
	_assert_eq(ui_session.get_supplies(), 0, "RouteV2 supply toll never drives supplies negative")
	_assert_eq(ui_session.current_node, 5, "RouteV2 low-supply step still reaches cave_exit node 5")
	ui_session.set_supplies(5)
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

	# Explicit reset & route switch reset counters and stage scroll.
	map_ctrl.call("reset_march_feedback")
	state = map_ctrl.call("march_feedback_state")
	_assert_eq(int(state.get("parallax_steps", -1)), 0, "RouteV2 reset_march_feedback clears parallax steps")
	_assert_eq(int(state.get("pause_bubble_count", -1)), 0, "RouteV2 reset_march_feedback clears pause bubble count")
	var st_reset: Dictionary = map_ctrl.call("stage_state")
	_assert_true(not bool(st_reset.get("animating", true)) and absf(float(st_reset.get("scroll_x", 0.0)) - float(st_reset.get("scroll_rest", -1.0))) < 0.5,
		"RouteV2 reset_march_feedback re-anchors stage scroll onto node rest")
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


## V4-37: long-form side-scrolling stage + bottom-right branching node graph.
## Covers the torch-free compact status strip, the layered scroll stage with
## party sprites and enemy silhouettes, flat 24px node cards, the four-colour HUD
## and the removal of every light/torch overlay node.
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
	_assert_true(status != null and status.text.contains("当前"),
		"V4-54 location plaque keeps the compact 当前 … caption")
	var day_lbl := map_ctrl.get("_day_label") as Label
	_assert_true(day_lbl != null and day_lbl.text.contains("第"),
		"V4-54 calendar plaque carries the day counter")
	var bounty_lbl := map_ctrl.get("_bounty_label") as Label
	_assert_true(bounty_lbl != null and bounty_lbl.text.contains("悬赏"),
		"V4-54 bounty plaque carries the active bounty")
	for forbidden in ["光照", "补给", "火把", "遇敌×"]:
		_assert_true(not status.text.contains(forbidden), "V4-37 compact status strip omits %s" % forbidden)
	# V4-54: every one of the three captions is framed by its own brass-accented plate
	# instead of sitting as loose text on the strip.
	for plaque: Label in [status, day_lbl, bounty_lbl]:
		_assert_true(plaque != null and plaque.get_parent() != null \
				and plaque.get_parent().get_parent() is PanelContainer,
			"V4-54 top bar caption is wrapped in a stat plaque")
	var supply_lbl := map_ctrl.get("_supply_label") as Label
	_assert_true(supply_lbl != null and supply_lbl.text.contains("补给"), "V4-37 supply count lives in lower-left console")

	for node_name in ["HorizontalStage", "StageBaseBackdrop", "FarScrollRig", "MidScrollRig",
			"GroundScrollRig", "PartyStageRig", "StageEncounterLayer", "EncounterGroup",
			"EncounterSilhouette", "EncounterBadge", "EncounterHint", "DungeonLowerBand",
			"ActionColumn", "ActionBar", "SupplyRow", "InventorySlots", "ActionBarSecondary",
			"SaveButton", "LoadButton", "ExploreLog", "BranchMiniMap", "RoutePicker",
			"NodePreview", "NodeMapRow", "GraphLinks"]:
		_assert_true(map_ctrl.find_child(node_name, true, false) != null,
			"V4-37 dungeon UI owns %s" % node_name)

	# V4-53: the cards already number themselves, so the plain 1→2→3 chain under
	# the strip was removed; only fork lanes keep a line of their own.
	var links := map_ctrl.get("_graph_links_label") as Label
	_assert_true(links != null, "V4-53 node strip still owns its fork summary label")
	if links != null:
		_assert_eq(links.text, "", "V4-53 a straight road prints no duplicate 1→2→3 chain")
		_assert_false(links.visible, "V4-53 the empty fork summary line stays hidden")
	var graph_state: Dictionary = map_ctrl.call("route_graph_state")
	_assert_eq(str(graph_state.get("summary", "x")), "",
		"V4-53 route_graph_state reports no chain for a straight road")
	var first_card := map_ctrl.find_child("NodeCard_0", true, false) as Button
	_assert_true(first_card != null and first_card.text.contains("1·"),
		"V4-53 the node cards keep their own step numbers")
	for old_name in ["BgBanner", "StageFog", "GroundFog", "StageOverlay", "StagePartySide",
			"StageEnemySide", "PartySilhouetteRow", "PartyPortraitRow", "EncounterShadow",
			"GaugeRow", "DarknessVignette", "TorchHalo"]:
		_assert_true(map_ctrl.find_child(old_name, true, false) == null,
			"V4-37 dungeon UI drops legacy node %s" % old_name)
	_assert_true(map_ctrl.get("_light_bar") == null, "V4-37 dungeon drops the light gauge")
	_assert_true(map_ctrl.get("_vignette_rect") == null, "V4-37 dungeon drops the darkness vignette")
	_assert_true(map_ctrl.get("_torch_halo_rect") == null, "V4-37 dungeon drops the torch halo")
	_assert_true(map_ctrl.get("_bg_banner") == null, "V4-37 dungeon drops the bg banner")

	var stage := map_ctrl.find_child("HorizontalStage", true, false) as Control
	var minimap := map_ctrl.find_child("BranchMiniMap", true, false) as Control
	var actions := map_ctrl.find_child("ActionBar", true, false) as Control
	_assert_true(stage.size.y >= 300.0, "V4-37 horizontal stage takes the main viewport height")
	_assert_true(minimap.get_global_rect().position.x > actions.get_global_rect().end.x - 2.0,
		"V4-37 branching minimap sits to the right of the action column")
	_assert_true(minimap.get_global_rect().end.y <= 720.5,
		"V4-37 branching minimap stays inside the viewport")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "V4-37 initial sideview fits 1280x720")

	# V4-37: the party stands on the scroll stage instead of a silhouette row.
	var rig := map_ctrl.find_child("PartyStageRig", true, false) as Control
	_assert_true(rig != null and rig.get_parent() == map_ctrl.find_child("GroundScrollRig", true, false),
		"V4-37 PartyStageRig rides the ground scroll rig")
	var sprite_count := 0
	if rig != null:
		for child in rig.get_children():
			var sprite := child as PixelUnitSprite
			if sprite == null:
				continue
			sprite_count += 1
			_assert_true(sprite.has_unit_sprite(), "V4-37 stage sprite %s carries a unit sheet" % str(sprite.name))
			_assert_eq(sprite.get_foot_anchor(), Vector2(64, 108),
				"V4-37 stage sprite %s foot anchor" % str(sprite.name))
	_assert_true(sprite_count >= 2, "V4-37 stage renders both roster sprites")
	var st0: Dictionary = map_ctrl.call("stage_state")
	var feet: Array = st0.get("party_foot_positions", [])
	_assert_true(feet.size() >= 2, "V4-37 stage reports a foot point per party sprite")
	for foot in feet:
		_assert_true(absf((foot as Vector2).y - float(st0.get("party_baseline_y", 0.0))) < 0.01,
			"V4-37 stage party feet share one baseline")
	var shadow := map_ctrl.find_child("EncounterSilhouette", true, false) as TextureRect
	_assert_true(shadow != null and shadow.texture != null, "V4-37 enemy silhouette renders the encounter art")
	var hint := map_ctrl.find_child("EncounterHint", true, false) as Label
	_assert_true(hint != null and hint.text.contains("哥布林"), "V4-37 stage cue names the upcoming encounter")

	# Compact node cards keep full labels in tooltips and show previews on click.
	var route_box := map_ctrl.get("_route_box") as HBoxContainer
	var card0 := route_box.get_child(0) as Button
	_assert_true(card0.text.length() <= 10 and card0.tooltip_text.contains("走廊·遭遇"),
		"V4-37 node card is compact with full label in tooltip")
	_assert_eq(route_box.get_child_count(), 13, "V4-37 flat node row keeps 7 cards + 6 arrow links")
	_assert_true(route_box.get_child(0) is Button and route_box.get_child(2) is Button,
		"V4-37 even node-row slots are cards")
	_assert_false(card0.disabled, "V4-37 node cards stay clickable for previews")
	_assert_eq(card0.focus_mode, Control.FOCUS_NONE, "V4-37 node cards never take keyboard focus")
	for child in route_box.get_children():
		var card := child as Button
		if card == null:
			continue
		_assert_eq(card.get_theme_constant("icon_max_width"), 24, "V4-37 card %s icon cap is 24px" % str(card.name))
		_assert_true(card.expand_icon, "V4-37 card %s expands its icon" % str(card.name))
		_assert_eq(card.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
			"V4-37 card %s keeps nearest-neighbour icons" % str(card.name))
		_assert_true(card.icon != null, "V4-37 card %s shows a texture icon" % str(card.name))
	var card_box := card0.get_theme_stylebox("normal") as StyleBoxFlat
	_assert_true(card_box != null and (card_box.bg_color.is_equal_approx(Color("#13222A"))
			or card_box.bg_color.is_equal_approx(Color("#2A4A4F")))
			and (card_box.border_color.is_equal_approx(Color("#D9A441"))
			or card_box.border_color.is_equal_approx(Color("#2A4A4F"))),
		"V4-37 node card normal box stays inside the four-colour palette")
	map_ctrl.call("_on_route_card_pressed", 3)
	await process_frame
	var preview := map_ctrl.get("_corridor_label") as Label
	_assert_true(preview.text.contains("预览 4·"), "V4-37 clicking a node card previews it")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "V4-37 preview state fits 1280x720")

	# V4-37: even a dark corridor with a lit torch never dims or lights the stage.
	ui_session.light_system.light = 20
	ui_session.light_system.torch_lit = true
	map_ctrl.call("refresh")
	await process_frame
	_assert_true(map_ctrl.find_child("DarknessVignette", true, false) == null,
		"V4-37 dark corridor keeps the stage free of a vignette mask")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "V4-37 dark lit stage fits 1280x720")

	# V4-37: four-colour HUD palette.
	_assert_true(_panel_style_ok(map_ctrl.find_child("DungeonTopBar", true, false), Color("#13222A"), Color("#D9A441")),
		"V4-37 top bar uses the #13222A / #D9A441 HUD pair")
	_assert_true(_panel_style_ok(map_ctrl.find_child("HorizontalStage", true, false), Color("#13222A"), Color("#2A4A4F")),
		"V4-37 stage frame uses the #13222A / #2A4A4F HUD pair")
	_assert_true(_panel_style_ok(map_ctrl.find_child("ActionConsole", true, false), Color("#13222A"), Color("#D9A441")),
		"V4-37 action console uses the #13222A / #D9A441 HUD pair")
	_assert_true(_panel_style_ok(map_ctrl.find_child("BranchMiniMap", true, false), Color("#13222A"), Color("#D9A441")),
		"V4-37 branch minimap uses the #13222A / #D9A441 HUD pair")
	# V4-37: the dungeon source carries no lighting/torch hook any more.
	var src := FileAccess.get_file_as_string("res://scripts/ui/DungeonMap.gd")
	for gone in ["res://assets/dungeon/lighting/", "_refresh_lighting_overlay", "advance_step(",
			"get_encounter_chance", "_vignette_rect", "_torch_halo_rect", "_on_torch"]:
		_assert_true(not src.contains(gone), "V4-37 DungeonMap source omits %s" % gone)

	map_ctrl.queue_free()
	await process_frame




func _panel_style_ok(ctrl: Node, want_bg: Color, want_border: Color) -> bool:
	var panel := ctrl as Control
	if panel == null:
		return false
	var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
	return sb != null and sb.bg_color.is_equal_approx(want_bg) and sb.border_color.is_equal_approx(want_border)


## V4-37: the long-form stage feeds the business loop end to end — a real
## presentation walk triggers `encounter_reached`, the committed step routes to
## battle, and the torch-free flow never spends supplies or drains light.
func _test_dungeon_v437_hud_and_link() -> void:
	var ui_session := GameSession.new()
	ui_session.set_route(&"standard_patrol", true)
	ui_session.set_supplies(6)
	var map_ctrl: Control = load("res://scripts/ui/DungeonMap.gd").new()
	map_ctrl.set("session", ui_session)
	root.add_child(map_ctrl)
	map_ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	map_ctrl.size = Vector2(1280, 720)
	await process_frame
	var st0: Dictionary = map_ctrl.call("stage_state")
	_assert_true(bool(st0.get("encounter_hostile", false)) and int(st0.get("next_node_index", -1)) == 0,
		"V4-37 pre-departure stage points at hostile node 0")
	var nav_targets: Array[StringName] = []
	map_ctrl.connect("navigate", func(id: StringName) -> void: nav_targets.append(id))
	var stage_ctrl := map_ctrl.get("_stage") as Control
	_assert_true(stage_ctrl != null, "V4-37 DungeonMap exposes internal stage control")
	var gs_node: Node = root.get_node_or_null("GameState")
	var day0 := int((gs_node.call("get_cycle_state") as CycleStateData).current_day)
	var sup0 := ui_session.get_supplies()
	var light0 := int(ui_session.light_system.light)
	var torch0 := bool(ui_session.light_system.torch_lit)
	var root_children := root.get_child_count()
	var map_children := map_ctrl.get_child_count()

	# 1) 前进按钮推进 node 0：只扣节点 toll（node 0 toll=0），不扣火把补给、不动光照、天数 +1。
	map_ctrl.call("_on_advance")
	await process_frame
	_assert_eq(ui_session.current_node, 0, "V4-37 advance reaches battle node 0")
	_assert_eq(int((gs_node.call("get_cycle_state") as CycleStateData).current_day), day0 + 1,
		"V4-37 advance still advances 1 day")
	_assert_eq(ui_session.get_supplies(), sup0, "V4-37 torchless step spends 0 extra supplies on toll-0 node")
	_assert_eq(int(ui_session.light_system.light), light0, "V4-37 advance never changes light value")
	_assert_eq(bool(ui_session.light_system.torch_lit), torch0, "V4-37 advance never toggles torch state")
	_assert_eq(nav_targets.count(&"battle"), 1, "V4-37 node 0 routes to battle once")
	var march_entries: Array[String] = []
	for entry in ui_session.event_log:
		if str(entry).contains("前进至节点"):
			march_entries.append(str(entry))
	_assert_eq(march_entries.size(), 1, "V4-37 one dedicated march log entry per committed step")
	var march_log := " ".join(march_entries)
	_assert_true(march_log.find("光照") == -1, "V4-37 the march log entry carries no light text")
	_assert_true(" ".join(ui_session.event_log).contains("前进至节点 1。"),
		"V4-37 march log announces the reached node")
	stage_ctrl.call("advance_transition", 1.0)
	stage_ctrl.call("advance_transition", 1.0)
	stage_ctrl.call("advance_scroll", 5.0)
	var st_land: Dictionary = map_ctrl.call("stage_state")
	_assert_true(not bool(st_land["animating"])
			and absf(float(st_land["scroll_x"]) - float(st_land["scroll_rest"])) < 0.5,
		"V4-37 waypoint glide settles onto node 0 anchor without teleport jump")

	# 2) 真实舞台向右行走触发 encounter_reached -> _on_advance -> 节点 2 战斗。
	ui_session.current_node = 1
	ui_session.set_supplies(5)
	map_ctrl.call("refresh")
	await process_frame
	_assert_eq(int((map_ctrl.call("stage_state"))["waypoint_index"]), 1, "V4-37 refresh re-anchors stage on node 1")
	var nav_before := nav_targets.size()
	for i in range(20):
		if nav_targets.size() > nav_before:
			break
		stage_ctrl.call("step_direction", 1)
	await process_frame
	_assert_eq(ui_session.current_node, 2, "V4-37 walking right into encounter advances to node 2")
	_assert_eq(StringName(str(ui_session.pending_encounter_id)), &"shield_outpost",
		"V4-37 encounter advance arms node 2 encounter")
	_assert_eq(nav_targets.count(&"battle"), 2, "V4-37 encounter path emits battle navigation exactly once")
	_assert_eq(ui_session.get_supplies(), 5, "V4-37 encounter advance spends no torch supply")

	# 3) 重复/越界/跳格信号被忽略；隐藏、重入与恢复可见后都不误推进。
	stage_ctrl.emit_signal("encounter_reached", 2)
	stage_ctrl.emit_signal("encounter_reached", 99)
	stage_ctrl.emit_signal("encounter_reached", -1)
	stage_ctrl.emit_signal("encounter_reached", 4)
	await process_frame
	_assert_eq(ui_session.current_node, 2, "V4-37 stale/out-of-range/skip encounter signals are ignored")
	map_ctrl.visible = false
	stage_ctrl.emit_signal("encounter_reached", 3)
	await process_frame
	_assert_eq(ui_session.current_node, 2, "V4-37 hidden DungeonMap ignores encounter signal")
	map_ctrl.visible = true
	await process_frame
	map_ctrl.set("_advancing", true)
	stage_ctrl.emit_signal("encounter_reached", 3)
	await process_frame
	_assert_eq(ui_session.current_node, 2, "V4-37 re-entrant encounter signal is ignored while a step commits")
	map_ctrl.set("_advancing", false)
	stage_ctrl.emit_signal("encounter_reached", 3)
	await process_frame
	_assert_eq(ui_session.current_node, 3, "V4-37 restored visibility accepts the next-node encounter signal")
	_assert_eq(root.get_child_count(), root_children, "V4-37 integration adds zero top-level scene nodes")
	_assert_eq(map_ctrl.get_child_count(), map_children, "V4-37 integration keeps DungeonMap child count unchanged")
	_assert_eq(_dungeon_overflow(map_ctrl), [] as Array[String], "V4-37 integration layout fits 1280x720")

	map_ctrl.queue_free()
	await process_frame


func _color_in_set(color: Color, allowed: Array[Color]) -> bool:
	for candidate in allowed:
		if color.is_equal_approx(candidate):
			return true
	return false


## Every button and label inside the two lower HUD panels stays inside the
## four-colour dungeon palette. Parameterised `UiBuilder`/`UiTheme` buttons get
## repainted by the dungeon tone hook, so this probe reads the live styleboxes of
## visible controls.
func _test_dungeon_inner_hud_palette() -> void:
	var ui_session := GameSession.new()
	ui_session.set_route(&"twin_city_road", true)
	ui_session.expedition_active = true
	ui_session.current_node = 2
	ui_session.side_branch_taken = false
	var map_ctrl: Control = load("res://scripts/ui/DungeonMap.gd").new()
	map_ctrl.set("session", ui_session)
	root.add_child(map_ctrl)
	map_ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	map_ctrl.size = Vector2(1280, 720)
	await process_frame
	await process_frame
	await process_frame
	var allowed_bg: Array[Color] = [Color("#13222A"), Color("#2A4A4F")]
	var allowed_border: Array[Color] = [Color("#2A4A4F"), Color("#D9A441"), Color("#F29D38")]
	var allowed_font: Array[Color] = [Color("#D9A441"), Color("#F29D38"), Color("#D9A441").lightened(0.35)]
	var choice_row := map_ctrl.get("_side_choice_row") as HBoxContainer
	_assert_true(choice_row != null and choice_row.visible,
		"V4-37 palette probe runs on the open crossroad with the choice row visible")
	var road_btn: Node = choice_row.get_node_or_null("MainRoadButton") if choice_row != null else null
	_assert_true(road_btn != null, "V4-37 palette probe sees MainRoadButton")
	_assert_true(choice_row != null and choice_row.get_node_or_null("CaveDetourButton") != null,
		"V4-37 palette probe sees CaveDetourButton")
	var console := map_ctrl.find_child("ActionConsole", true, false) as Control
	var minimap := map_ctrl.find_child("BranchMiniMap", true, false) as Control
	_assert_true(console != null and minimap != null, "V4-37 lower HUD panels are reachable")

	var buttons: Array[Button] = []
	var labels: Array[Label] = []
	for panel in [console, minimap]:
		if panel == null:
			continue
		for node in panel.find_children("*", "Button", true, false):
			var btn := node as Button
			if btn != null and btn.is_visible_in_tree():
				buttons.append(btn)
		for node in panel.find_children("*", "Label", true, false):
			var label := node as Label
			if label != null and label.is_visible_in_tree():
				labels.append(label)
	_assert_true(buttons.size() >= 12, "V4-37 lower HUD exposes at least 12 visible buttons (got %d)" % buttons.size())
	_assert_true(labels.size() >= 8, "V4-37 lower HUD exposes at least 8 visible labels (got %d)" % labels.size())

	for btn in buttons:
		var btn_name := str(btn.name)
		for state in ["normal", "hover", "disabled"]:
			var box := btn.get_theme_stylebox(state) as StyleBoxFlat
			_assert_true(box != null, "V4-37 button %s carries a flat %s stylebox" % [btn_name, state])
			if box == null:
				continue
			_assert_true(_color_in_set(box.bg_color, allowed_bg),
				"V4-37 button %s %s background stays in the HUD palette (got %s)" % [btn_name, state, str(box.bg_color)])
			_assert_true(_color_in_set(box.border_color, allowed_border),
				"V4-37 button %s %s border stays in the HUD palette (got %s)" % [btn_name, state, str(box.border_color)])
		var font_color := btn.get_theme_color("font_color")
		_assert_true(_color_in_set(font_color, allowed_font),
			"V4-37 button %s font colour stays in the HUD palette (got %s)" % [btn_name, str(font_color)])
		var font_disabled := btn.get_theme_color("font_disabled_color")
		_assert_true(_color_in_set(font_disabled, allowed_font),
			"V4-37 button %s disabled font colour stays in the HUD palette (got %s)" % [btn_name, str(font_disabled)])
	for label in labels:
		var font_color := label.get_theme_color("font_color")
		_assert_true(_color_in_set(font_color, allowed_font),
			"V4-37 label %s (%s) font colour stays in the HUD palette (got %s)" % [
				str(label.name), label.text.left(16), str(font_color)])

	# Node cards repaint their caption on hover / press / focus from the same
	# palette, whatever their state (current, visited or still ahead).
	var route_box := map_ctrl.get("_route_box") as HBoxContainer
	var cards: Array[Button] = []
	var current_cards := 0
	var visited_cards := 0
	var upcoming_cards := 0
	if route_box != null:
		for node in route_box.get_children():
			var card := node as Button
			if card == null or not str(card.name).begins_with("NodeCard_") or not card.is_visible_in_tree():
				continue
			cards.append(card)
			if card.text.begins_with("▶"):
				current_cards += 1
			elif card.text.begins_with("✓"):
				visited_cards += 1
			else:
				upcoming_cards += 1
	_assert_true(cards.size() >= 5, "V4-37 palette probe reaches the node cards (got %d)" % cards.size())
	_assert_true(current_cards >= 1 and visited_cards >= 1 and upcoming_cards >= 1,
		"V4-37 palette probe covers current / visited / upcoming cards (%d/%d/%d)" % [
			current_cards, visited_cards, upcoming_cards])
	for card in cards:
		for state in ["font_hover_color", "font_pressed_color", "font_focus_color"]:
			var tint := card.get_theme_color(state)
			_assert_true(_color_in_set(tint, allowed_font),
				"V4-37 node card %s %s stays in the HUD palette (got %s)" % [
					str(card.name), state, str(tint)])

	map_ctrl.queue_free()
	await process_frame


## Entering a crossroad toggles the side rows, which resizes the horizontal
## stage. The map handler wired to that resize must keep the waypoint glide
## running instead of re-binding the stage onto the new rest.
func _test_map_resize_during_glide() -> void:
	var ui_session := GameSession.new()
	ui_session.set_route(&"twin_city_road", true)
	ui_session.expedition_active = true
	ui_session.current_node = 2
	var map_ctrl: Control = load("res://scripts/ui/DungeonMap.gd").new()
	map_ctrl.set("session", ui_session)
	root.add_child(map_ctrl)
	map_ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	map_ctrl.size = Vector2(1280, 720)
	await process_frame
	await process_frame
	await process_frame
	var choice_row := map_ctrl.get("_side_choice_row") as HBoxContainer
	_assert_true(choice_row != null and choice_row.visible,
		"the resize probe runs on the crossroad with the side rows open")
	var stage := map_ctrl.get("_stage") as DungeonStage
	_assert_true(stage != null, "DungeonMap exposes the scroll stage for the glide probe")
	if stage == null:
		map_ctrl.queue_free()
		await process_frame
		return
	var start := float(stage.stage_state()["scroll_x"])
	stage.move_to_waypoint(3, false)
	var launched := stage.stage_state()
	_assert_true(bool(launched["animating"]), "the map survey glide starts animating")
	stage.advance_scroll(0.1)
	var mid := stage.stage_state()
	_assert_true(bool(mid["animating"]), "the map glide is still running mid-flight")
	var mid_scroll := float(mid["scroll_x"])
	# Real trigger: the side rows change the stage height while the party glides.
	var view_height := maxf(120.0, stage.size.y - 40.0)
	stage.size = Vector2(stage.size.x, view_height)
	var resized := stage.stage_state()
	_assert_true(bool(resized["animating"]),
		"a crossroad resize mid-glide keeps the waypoint animation running")
	_assert_true(absf(float(resized["scroll_x"]) - mid_scroll) < 0.001,
		"a crossroad resize mid-glide never snaps the scroll onto the rest")
	_assert_true(absf(mid_scroll - float(resized["scroll_rest"])) > 0.5,
		"the resize probe really fired mid-glide, short of the node rest")
	var frames := 0
	while bool(stage.stage_state()["animating"]) and frames < 200:
		stage.advance_scroll(0.05)
		frames += 1
	var landed := stage.stage_state()
	_assert_false(bool(landed["animating"]), "the map glide settles after the resize")
	_assert_true(frames > 0, "the map glide needed real frames after the resize")
	_assert_true(absf(float(landed["scroll_x"]) - float(landed["target_scroll_x"])) < 0.01,
		"the map glide lands on its committed target")
	_assert_true(absf(float(landed["scroll_x"]) - float(landed["scroll_rest"])) < 0.01,
		"the map glide lands on the node rest")
	_assert_true(start != mid_scroll, "the glide really moved before the resize")
	map_ctrl.queue_free()
	await process_frame


## V4-50: after winning the node-0 battle the next node is the non-hostile camp
## (营火·休整). Walking right must reach it at the end of the roam window, commit
## the regular march step (day +1, arrival log, no battle) and re-anchor the
## stage on the camp so the party never stares at an invisible dead stop.
func _test_v450_walk_to_non_hostile_node() -> void:
	var session := GameSession.new()
	session.set_route(&"standard_patrol", true)
	session.set_supplies(6)
	var map_ctrl: Control = load("res://scripts/ui/DungeonMap.gd").new()
	map_ctrl.set("session", session)
	root.add_child(map_ctrl)
	map_ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	map_ctrl.size = Vector2(1280, 720)
	await process_frame
	var nav_targets: Array[StringName] = []
	map_ctrl.connect("navigate", func(id: StringName) -> void: nav_targets.append(id))
	# Deterministic camp: pick an ambush seed whose first roll stays above 0.3.
	var probe := RandomNumberGenerator.new()
	var ambush_seed := 1
	for cand in range(1, 128):
		probe.seed = cand
		if probe.randf() >= 0.3:
			ambush_seed = cand
			break
	map_ctrl.call("set_ambush_seed", ambush_seed)
	# Post-battle state: the party stands on the cleared node-0 corridor.
	session.current_node = 0
	session.expedition_active = true
	map_ctrl.call("refresh")
	await process_frame
	var st_before: Dictionary = map_ctrl.call("stage_state")
	_assert_eq(int(st_before["waypoint_index"]), 0, "V4-50 post-battle stage anchors on node 0")
	_assert_false(bool(st_before["encounter_hostile"]), "V4-50 the camp ahead is not a hostile encounter")
	var gs_node: Node = root.get_node("GameState")
	var day_before := int((gs_node.call("get_cycle_state") as CycleStateData).current_day)
	var stage_ctrl := map_ctrl.get("_stage") as Control
	for _i in range(40):
		if session.current_node != 0:
			break
		stage_ctrl.call("step_direction", 1)
	await process_frame
	_assert_eq(session.current_node, 1, "V4-50 walking to the window edge arrives at the camp node")
	_assert_eq(StringName(str(session.current_node_info().get("kind", ""))), &"camp",
		"V4-50 the arrival node really is the camp")
	_assert_eq(int((gs_node.call("get_cycle_state") as CycleStateData).current_day), day_before + 1,
		"V4-50 the walked arrival advances the day like a march step")
	_assert_true(" ".join(session.event_log).contains("抵达营火节点"), "V4-50 the arrival writes its camp log")
	_assert_eq(nav_targets.count(&"battle"), 0, "V4-50 a camp arrival never opens a battle")
	_assert_true(str(map_ctrl.call("march_feedback_state").get("log_label_text", "")).contains("抵达营火节点"),
		"V4-50 the HUD record shows the camp arrival")
	_assert_true(bool(map_ctrl.call("stage_state").get("transitioning", false)),
		"V4-50 the walked arrival opens the fade curtain")
	stage_ctrl.call("advance_transition", 1.0)
	stage_ctrl.call("advance_transition", 1.0)
	var st_after: Dictionary = map_ctrl.call("stage_state")
	_assert_eq(int(st_after["waypoint_index"]), 1, "V4-50 the arrival curtain lands on the camp waypoint")
	_assert_true(is_equal_approx(float(st_after["scroll_x"]), float(st_after["scroll_rest"])),
		"V4-50 the camp anchor rest is restored after the curtain")
	map_ctrl.queue_free()
	await process_frame
