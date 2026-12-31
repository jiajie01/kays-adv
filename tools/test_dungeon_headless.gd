extends SceneTree

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	_test_light_decay_and_tiers()
	_test_torch_consumes_supply()
	_test_hidden_event_determinism()
	_test_camp_rest_and_supply_guard()
	_test_v306_facility_and_inheritance_curve()
	_test_route_sidecar_snapshot()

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
