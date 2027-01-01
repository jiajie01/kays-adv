extends SceneTree

## V4-33 self-test: seeded dungeon map variants across 3 expedition routes.
## Baseline (seed=0) must match RouteTemplates byte-for-byte; non-zero seeds
## vary only middle-leg scenery/place names/omens while keeping all gameplay
## contracts, save round-trips and the fixed intercity route intact.

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_baseline_unchanged()
	_test_seed_determinism_and_variety()
	_test_gameplay_contract_preserved()
	_test_intercity_route_fixed()
	_test_session_seed_api()
	_test_save_round_trip()
	_test_seed_sweep()
	print("=== V4-33 Seeded Dungeon Map Self-Test Summary ===")
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		print("  FAIL: %s" % msg)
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


func _assert_false(cond: bool, label: String) -> void:
	_assert_true(not cond, label)


func _routes() -> Array[StringName]:
	return [&"standard_patrol", &"ruin_survey", &"abyss_ascent"]


func _test_baseline_unchanged() -> void:
	for rid in _routes():
		var tpl := RouteTemplates.nodes_for(rid)
		var gen := DungeonGenerator.generate(rid, 0)
		_assert_eq(gen, tpl, "V4-33 seed=0 matches RouteTemplates exactly for %s" % rid)
		_assert_eq(DungeonGenerator.seed_from_nodes(gen), 0, "V4-33 seed=0 has no map_seed field for %s" % rid)
		_assert_false(gen[0].has(DungeonGenerator.SEED_FIELD), "V4-33 baseline avoids injecting seed key for %s" % rid)
	var intercity := DungeonGenerator.generate(&"twin_city_road", 0)
	_assert_eq(intercity, RouteTemplates.nodes_for(&"twin_city_road"), "V4-33 seed=0 matches intercity template")


func _test_seed_determinism_and_variety() -> void:
	for rid in _routes():
		var a := DungeonGenerator.generate(rid, 4242)
		var b := DungeonGenerator.generate(rid, 4242)
		_assert_eq(a, b, "V4-33 same seed is reproducible for %s" % rid)
		_assert_eq(DungeonGenerator.seed_from_nodes(a), 4242, "V4-33 generated nodes carry map_seed for %s" % rid)
	_assert_false(
		DungeonGenerator.generate(&"standard_patrol", 11) == DungeonGenerator.generate(&"standard_patrol", 99),
		"V4-33 different seeds produce different standard_patrol variants"
	)
	var signatures: Dictionary = {}
	for s in range(1, 25):
		var nodes := DungeonGenerator.generate(&"standard_patrol", s)
		var sig := "%s|%s|%s" % [nodes[1]["bg_key"], nodes[1]["label"], nodes[2]["bg_key"]]
		signatures[sig] = true
	_assert_true(signatures.size() >= 3, "V4-33 24 seeds yield multiple distinct map layouts")


func _test_gameplay_contract_preserved() -> void:
	var allowed := DungeonGenerator.valid_bg_keys()
	var all_bg_keys: Array[StringName] = [
		&"bg_town_a", &"bg_town_b", &"bg_forest_1", &"bg_forest_2", &"bg_crossroad", &"bg_cave",
		&"bg_forest_3", &"bg_forest_4", &"bg_ruins_1", &"bg_ruins_2", &"bg_cave_2", &"bg_swamp_1",
	]
	_assert_eq(allowed.size(), 10, "V4-33 variant background pool holds 10 keys")
	for key in all_bg_keys:
		_assert_true(ResourceLoader.exists("res://assets/dungeon/backgrounds/%s.png" % key),
			"V4-33 background asset landed: %s" % key)
	for rid in _routes():
		var tpl := RouteTemplates.nodes_for(rid)
		for s in [7, 123, 99991]:
			var nodes := DungeonGenerator.generate(rid, s)
			_assert_eq(nodes.size(), tpl.size(), "V4-33 seed %d keeps node count for %s" % [s, rid])
			for i in range(nodes.size()):
				var src: Dictionary = tpl[i]
				var cur: Dictionary = nodes[i]
				_assert_eq(str(cur.get("id", "")), str(src.get("id", "")),
					"V4-33 seed %d keeps node id %d for %s" % [s, i, rid])
				_assert_eq(StringName(str(cur.get("kind", ""))), StringName(str(src.get("kind", ""))),
					"V4-33 seed %d keeps node kind %d for %s" % [s, i, rid])
				_assert_eq(str(cur.get("encounter_id", "")), str(src.get("encounter_id", "")),
					"V4-33 seed %d keeps encounter_id %d for %s" % [s, i, rid])
				_assert_eq(str(cur.get("item_id", "")), str(src.get("item_id", "")),
					"V4-33 seed %d keeps item_id %d for %s" % [s, i, rid])
				_assert_eq(int(cur.get("supplies_cost", 0)), int(src.get("supplies_cost", 0)),
					"V4-33 seed %d keeps supplies_cost %d for %s" % [s, i, rid])
				var bg_key := StringName(str(cur.get("bg_key", "")))
				_assert_true(bg_key == StringName() or all_bg_keys.has(bg_key),
					"V4-33 seed %d bg_key in legal set at %d for %s" % [s, i, rid])
				if i > 0 and i < RouteTemplates.SHRINE_NODE_INDEX:
					_assert_true(allowed.has(bg_key), "V4-33 seed %d middle bg_key in variant pool at %d for %s" % [s, i, rid])
					_assert_false(str(cur.get("omen", "")).is_empty(),
						"V4-33 seed %d keeps non-empty omen at %d for %s" % [s, i, rid])
				_assert_eq(str(cur.get("bg", "")), str(cur.get("bg_key", "")),
					"V4-33 seed %d mirrors bg/bg_key at %d for %s" % [s, i, rid])
				_assert_false(str(cur.get("label", "")).is_empty(),
					"V4-33 seed %d keeps non-empty label at %d for %s" % [s, i, rid])
			_assert_eq(StringName(str(nodes[RouteTemplates.SHRINE_NODE_INDEX].get("kind", ""))), &"shrine",
				"V4-33 seed %d keeps pre-boss shrine for %s" % [s, rid])
			_assert_eq(StringName(str(nodes[RouteTemplates.BOSS_NODE_INDEX].get("kind", ""))), &"boss",
				"V4-33 seed %d keeps boss anchor for %s" % [s, rid])
			_assert_eq(StringName(str(nodes[RouteTemplates.EXIT_NODE_INDEX].get("kind", ""))), &"exit",
				"V4-33 seed %d keeps exit anchor for %s" % [s, rid])


func _test_intercity_route_fixed() -> void:
	var baseline := RouteTemplates.nodes_for(&"twin_city_road")
	for s in [1, 42, 2027]:
		_assert_false(DungeonGenerator.is_randomized_route(&"twin_city_road"),
			"V4-33 intercity route is excluded from randomization")
		_assert_eq(DungeonGenerator.generate(&"twin_city_road", s), baseline,
			"V4-33 seed %d leaves fixed intercity mainline intact" % s)
	_assert_false(DungeonGenerator.is_randomized_route(&"unknown_route"),
		"V4-33 unknown route is not randomized")
	_assert_eq(DungeonGenerator.generate(&"unknown_route", 42), [] as Array[Dictionary],
		"V4-33 unknown route yields empty node list")


func _test_session_seed_api() -> void:
	var session := GameSession.new()
	_assert_eq(session.map_seed, 0, "V4-33 fresh session starts on baseline seed=0")
	_assert_eq(session.dungeon_nodes, RouteTemplates.nodes_for(&"standard_patrol"),
		"V4-33 fresh session uses fixed template")
	session.set_map_seed(777)
	_assert_eq(session.map_seed, 777, "V4-33 set_map_seed updates field")
	_assert_eq(DungeonGenerator.seed_from_nodes(session.dungeon_nodes), 777,
		"V4-33 set_map_seed rebuilds nodes with seed")
	var first := session.roll_new_map(1)
	var second := session.roll_new_map(2)
	_assert_true(first > 0 and second > 0, "V4-33 roll_new_map returns non-zero seeds")
	_assert_false(first == second, "V4-33 consecutive roll_new_map calls differ")
	_assert_eq(DungeonGenerator.seed_from_nodes(session.dungeon_nodes), second,
		"V4-33 latest rolled seed matches live nodes")
	var before_route := session.dungeon_nodes.duplicate(true)
	_assert_true(session.set_route(&"ruin_survey", true), "V4-33 route switch keeps working")
	_assert_eq(DungeonGenerator.seed_from_nodes(session.dungeon_nodes), second,
		"V4-33 route switch preserves active seed")
	_assert_false(session.dungeon_nodes == before_route, "V4-33 route switch regenerates nodes")


func _test_save_round_trip() -> void:
	var owns_sm := false
	var sm: Node = root.get_node_or_null("SaveManager")
	if sm == null:
		sm = load("res://autoload/SaveManager.gd").new() as Node
		owns_sm = true
	_assert_true(sm != null, "V4-33 SaveManager available")
	if sm == null:
		return
	var session := GameSession.new()
	session.set_map_seed(31415)
	session.current_node = 2
	var snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_eq(int(snap.get("map_seed", -1)), 31415, "V4-33 sidecar snapshot persists map_seed")
	_assert_eq(str(snap.get("current_node_id", "")), str(session.dungeon_nodes[2].get("id", "")),
		"V4-33 seeded snapshot keeps current_node_id")
	var restored := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", restored, snap)),
		"V4-33 seeded snapshot applies cleanly")
	_assert_eq(restored.map_seed, 31415, "V4-33 restore recovers map_seed")
	_assert_eq(restored.dungeon_nodes, session.dungeon_nodes, "V4-33 restore rebuilds identical seeded nodes")
	_assert_eq(restored.current_node, 2, "V4-33 restore keeps node index")
	var legacy := snap.duplicate(true)
	legacy.erase("map_seed")
	var legacy_target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", legacy_target, legacy)),
		"V4-33 legacy sidecar without map_seed still applies")
	_assert_eq(legacy_target.map_seed, 0, "V4-33 legacy sidecar defaults to seed=0")
	_assert_eq(legacy_target.dungeon_nodes, RouteTemplates.nodes_for(&"standard_patrol"),
		"V4-33 legacy sidecar restores fixed template")
	if owns_sm:
		sm.free()


func _test_seed_sweep() -> void:
	for rid in _routes():
		for s in range(1, 13):
			var nodes := DungeonGenerator.generate(rid, s)
			_assert_eq(nodes.size(), 7, "V4-33 sweep seed %d keeps 7 nodes for %s" % [s, rid])
			_assert_eq(DungeonGenerator.seed_from_nodes(nodes), s,
				"V4-33 sweep seed %d round-trips from nodes for %s" % [s, rid])
