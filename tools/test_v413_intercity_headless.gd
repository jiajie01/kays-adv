extends SceneTree

## V4-13/V4-21 self-test: fixed twin-city intercity main line
## (城邦A → 林间小径 → 岔路空地[洞穴支线已开放] → 林间小径 → 城邦B):
## route template contract, per-node supply tolls, click-to-march DungeonMap,
## cave-detour splice choice + mid-branch sidecar persistence, town-aware
## TownHub quest board, and session sidecar persistence.

var _passed: int = 0
var _failures: Array[String] = []
var _live_scout_events: Array = []
var _live_reach_events: Array = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_route_templates()
	_test_node_contract()
	_test_encounter_modes()
	_test_towns()
	_test_session_logic()
	_test_save_sync()
	_test_art_assets()
	await _test_live_ui()
	await _test_encounter_choice_live()
	await _test_lighting_live()
	print("=== V4-13 Intercity Main Line Self-Test Summary ===")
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


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


func _test_route_templates() -> void:
	_assert_true(RouteTemplates.ROUTE_ORDER.has(RouteTemplates.TWIN_CITY_ROUTE_ID),
		"V4-13 ROUTE_ORDER contains twin_city_road")
	_assert_eq(StringName(str(RouteTemplates.DEFAULT_TOWN_ID)), &"city_a",
		"V4-13 default town is city_a")
	_assert_eq(RouteTemplates.validate(&"twin_city_road"), &"", "V4-13 intercity route validates")
	for rid in RouteTemplates.ROUTE_ORDER:
		_assert_eq(RouteTemplates.validate(rid), &"", "V4-13 route %s validates" % str(rid))
	var tpl := RouteTemplates.get_template(&"twin_city_road")
	_assert_eq(StringName(str(tpl.get("structure", ""))), &"intercity", "V4-13 template marked intercity")
	_assert_true(str(tpl.get("name", "")).contains("双城官道"), "V4-13 intercity route named 双城官道")
	var nodes := RouteTemplates.nodes_for(&"twin_city_road")
	_assert_eq(nodes.size(), 5, "V4-13 intercity route has 5 nodes (城A → 林1 → 岔 → 林2 → 城B)")

	var n0 := nodes[0]
	_assert_eq(StringName(str(n0.get("kind", ""))), &"town", "V4-13 node0 kind town")
	_assert_eq(StringName(str(n0.get("town_id", ""))), &"city_a", "V4-13 node0 is city_a departure")
	_assert_true(bool(n0.get("departure", false)), "V4-13 node0 marked departure")
	_assert_eq(str(n0.get("bg", "")), "bg_town_a", "V4-13 node0 carries bg key")
	_assert_eq(RouteTemplates.node_supplies_cost(n0), 0, "V4-13 town endpoint costs 0 supplies")
	_assert_false(str(n0.get("omen", "")).is_empty(), "V4-13 node0 has an omen line")

	var n1 := nodes[1]
	_assert_eq(StringName(str(n1.get("kind", ""))), &"battle", "V4-13 node1 is a forest battle")
	_assert_eq(StringName(str(n1.get("encounter_id", ""))), &"goblin_patrol", "V4-13 node1 encounter goblin_patrol")
	_assert_eq(RouteTemplates.node_supplies_cost(n1), 1, "V4-13 node1 costs 1 supply")
	_assert_false(str(n1.get("bg", "")).is_empty(), "V4-13 node1 carries bg key")

	var n2 := nodes[2]
	_assert_eq(StringName(str(n2.get("kind", ""))), &"crossroad", "V4-13 node2 is the crossroad")
	_assert_eq(RouteTemplates.node_supplies_cost(n2), 1, "V4-13 node2 costs 1 supply")
	var branch: Dictionary = n2.get("side_branch", {})
	_assert_true(branch is Dictionary, "V4-13 crossroad reserves side_branch data")
	if branch is Dictionary:
		_assert_eq(StringName(str((branch as Dictionary).get("id", ""))), &"cave_detour",
			"V4-13 reserved side branch id is cave_detour")
		# V4-21: the branch is now open and carries its own node sequence.
		_assert_false(bool((branch as Dictionary).get("locked", true)),
			"V4-21 cave side branch is unlocked (detour open)")
		_assert_true(((branch as Dictionary).get("branch_nodes", []) as Array).size() == 3,
			"V4-21 branch carries 3 cave nodes")
		_assert_true(str((branch as Dictionary).get("label", "")).contains("洞穴"),
			"V4-13 reserved branch is the cave detour")
		_assert_false(str((branch as Dictionary).get("unlock_hint", "")).is_empty(),
			"V4-13 branch explains the unlock hint")

	var n3 := nodes[3]
	_assert_eq(StringName(str(n3.get("kind", ""))), &"battle", "V4-13 node3 is a forest battle")
	_assert_eq(StringName(str(n3.get("encounter_id", ""))), &"crag_skirmishers", "V4-13 node3 encounter crag_skirmishers")

	var n4 := nodes[4]
	_assert_eq(StringName(str(n4.get("kind", ""))), &"town", "V4-13 node4 kind town")
	_assert_eq(StringName(str(n4.get("town_id", ""))), &"city_b", "V4-13 node4 is city_b arrival")
	_assert_true(bool(n4.get("arrival", false)), "V4-13 node4 marked arrival")

	var toll_sum := 0
	for node in nodes:
		toll_sum += RouteTemplates.node_supplies_cost(node)
		_assert_false(str(node.get("bg", "")).is_empty(), "V4-13 every node carries a bg key")
		_assert_false(str(node.get("omen", "")).is_empty(), "V4-13 every node carries an omen")
	_assert_eq(toll_sum, 3, "V4-13 forest leg consumes 3 supplies in total")

	_assert_true(EncounterTable.list_ids().has(&"goblin_patrol"), "V4-13 goblin_patrol exists in encounter table")
	_assert_true(EncounterTable.list_ids().has(&"crag_skirmishers"), "V4-13 crag_skirmishers exists in encounter table")
	nodes[0]["label"] = "MUTATED"
	_assert_eq(str(RouteTemplates.nodes_for(&"twin_city_road")[0]["label"]), "城邦A·晨风哨站",
		"V4-13 nodes_for returns deep copies")
	_assert_eq(RouteTemplates.validate(&"unknown_route"), &"unknown_route", "V4-13 unknown route rejected")


## R-01: canonical per-node contract — id / type / label / bg_key /
## supplies_cost / encounter_id — is normalized by nodes_for and exposed
## through the tolerant accessors.
func _test_node_contract() -> void:
	var expected_ids: Array[String] = [
		"city_a_depart", "forest_patrol_1", "crossroad_clearing", "forest_ambush_2", "city_b_arrive",
	]
	var expected_tolls := [0, 1, 1, 1, 0]
	var nodes := RouteTemplates.nodes_for(&"twin_city_road")
	_assert_eq(nodes.size(), expected_ids.size(), "R-01 five intercity nodes to contract-check")
	for i in range(nodes.size()):
		var node := nodes[i] as Dictionary
		_assert_eq(str(RouteTemplates.node_id(node)), expected_ids[i], "R-01 node %d id" % i)
		_assert_true(node.has("id"), "R-01 node %d carries id" % i)
		_assert_eq(str(node.get("type", "")), str(node.get("kind", "")), "R-01 node %d type mirrors kind" % i)
		_assert_eq(StringName(str(node.get("type", ""))), RouteTemplates.node_type(node),
			"R-01 node %d node_type accessor" % i)
		_assert_false(str(node.get("label", "")).is_empty(), "R-01 node %d carries label" % i)
		_assert_eq(str(node.get("bg_key", "")), str(node.get("bg", "")), "R-01 node %d bg_key mirrors bg" % i)
		_assert_eq(str(node.get("bg_key", "")), RouteTemplates.node_bg_key(node),
			"R-01 node %d node_bg_key accessor" % i)
		_assert_false(RouteTemplates.node_bg_key(node).is_empty(), "R-01 node %d bg_key non-empty" % i)
		_assert_true(node.has("supplies_cost"), "R-01 node %d carries supplies_cost" % i)
		_assert_eq(int(node.get("supplies_cost", -1)), expected_tolls[i], "R-01 node %d supplies_cost value" % i)
		_assert_eq(RouteTemplates.node_supplies_cost(node), expected_tolls[i],
			"R-01 node %d node_supplies_cost accessor" % i)
	# Forest legs keep their optional encounter ids under the canonical shape.
	_assert_eq(StringName(str(nodes[1].get("encounter_id", ""))), &"goblin_patrol", "R-01 node1 encounter_id")
	_assert_eq(StringName(str(nodes[3].get("encounter_id", ""))), &"crag_skirmishers", "R-01 node3 encounter_id")
	# Legacy routes also gain generated ids + aliases through nodes_for.
	for rid in [&"standard_patrol", &"ruin_survey", &"abyss_ascent"]:
		var legacy := RouteTemplates.nodes_for(rid)
		_assert_eq(legacy.size(), 7, "R-01 route %s keeps 7 nodes" % str(rid))
		for j in range(legacy.size()):
			_assert_false(str(RouteTemplates.node_id(legacy[j])).is_empty(),
				"R-01 route %s node %d has a generated id" % [str(rid), j])
			_assert_true((legacy[j] as Dictionary).has("type") and (legacy[j] as Dictionary).has("bg_key")
				and (legacy[j] as Dictionary).has("supplies_cost"),
				"R-01 route %s node %d carries canonical aliases" % [str(rid), j])
	# Validation keeps guarding the intercity line (id check included).
	_assert_eq(RouteTemplates.validate(&"twin_city_road"), &"", "R-01 intercity validation passes with node ids")
	# Deep copy contract still holds for the new template.
	nodes[0]["id"] = &"MUTATED"
	_assert_eq(str(RouteTemplates.nodes_for(&"twin_city_road")[0]["id"]), "city_a_depart",
		"R-01 nodes_for id stays a deep copy")


## V4-52: encounter layer data contract — JSON fields on encounters, normalized
## node fields (encounter_mode / can_bypass / bypass_supply_cost / ambush_chance /
## bounty_quest), supply-aware ambush chance + hints, and validation rejections.
func _test_encounter_modes() -> void:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/encounters/encounters.json"))
	_assert_true(raw is Dictionary, "V4-52 encounter JSON parses")
	var enc_by_id := {}
	if raw is Dictionary:
		for e in (raw as Dictionary).get("encounters", []):
			if e is Dictionary:
				enc_by_id[str(e.get("id", ""))] = e
	for eid in ["goblin_patrol", "shield_outpost", "crag_skirmishers", "abyss_cult"]:
		var ed: Dictionary = enc_by_id.get(eid, {})
		_assert_true(ed.has("encounter_mode") and ed.has("can_bypass")
			and ed.has("bypass_supply_cost") and ed.has("ambush_chance"),
			"V4-52 JSON encounter %s carries layer fields" % eid)
	var nodes := RouteTemplates.nodes_for(&"twin_city_road")
	for i in range(nodes.size()):
		var nd := nodes[i] as Dictionary
		_assert_true(nd.has("encounter_mode") and nd.has("can_bypass")
			and nd.has("bypass_supply_cost") and nd.has("ambush_chance"),
			"V4-52 twin_city node %d normalizes layer fields" % i)
		_assert_true(RouteTemplates.ENCOUNTER_MODES.has(str(nd.get("encounter_mode", ""))),
			"V4-52 twin_city node %d mode valid" % i)
		_assert_true(nd.get("can_bypass") is bool, "V4-52 twin_city node %d can_bypass bool" % i)
		_assert_true(RouteTemplates.node_bypass_cost(nd) >= 0, "V4-52 twin_city node %d bypass cost >= 0" % i)
		_assert_true(RouteTemplates.node_ambush_chance(nd) >= 0.0
			and RouteTemplates.node_ambush_chance(nd) <= RouteTemplates.AMBUSH_CHANCE_MAX,
			"V4-52 twin_city node %d ambush chance in range" % i)
	var n1 := nodes[1] as Dictionary
	_assert_eq(StringName(str(n1.get("encounter_mode", ""))), &"scout_optional", "V4-52 forest_patrol_1 is scout_optional")
	_assert_true(bool(n1.get("can_bypass", false)), "V4-52 forest_patrol_1 can be bypassed")
	_assert_eq(RouteTemplates.node_bypass_cost(n1), 1, "V4-52 forest_patrol_1 bypass costs 1 supply")
	_assert_true(absf(RouteTemplates.node_ambush_chance(n1) - 0.12) < 0.0001,
		"V4-52 forest_patrol_1 ambush chance 0.12")
	_assert_eq(str(RouteTemplates.node_bounty_quest(n1)), "bounty_goblin_chief",
		"V4-52 forest_patrol_1 binds to the goblin bounty quest")
	var n3 := nodes[3] as Dictionary
	_assert_eq(StringName(str(n3.get("encounter_mode", ""))), &"scout_optional", "V4-52 forest_ambush_2 is scout_optional")
	_assert_true(absf(RouteTemplates.node_ambush_chance(n3) - 0.15) < 0.0001,
		"V4-52 forest_ambush_2 ambush chance 0.15")
	_assert_eq(str(RouteTemplates.node_bounty_quest(n3)), "bounty_smuggler_ring",
		"V4-52 forest_ambush_2 binds to the smuggler bounty")
	for idx in [0, 2, 4]:
		_assert_eq(RouteTemplates.node_encounter_mode(nodes[idx] as Dictionary), &"fixed",
			"V4-52 non-encounter intercity node %d stays fixed" % idx)
		_assert_false(RouteTemplates.node_can_bypass(nodes[idx] as Dictionary),
			"V4-52 non-encounter intercity node %d is not bypassable" % idx)
	var cave := RouteTemplates.side_branch_nodes(&"twin_city_road", 2)
	_assert_eq(cave.size(), 3, "V4-52 cave branch still carries 3 nodes")
	_assert_eq(RouteTemplates.node_encounter_mode(cave[0]), &"scout_optional",
		"V4-52 cave_gate is scout_optional")
	_assert_true(RouteTemplates.node_can_bypass(cave[0]), "V4-52 cave_gate can be bypassed")
	_assert_eq(RouteTemplates.node_bypass_cost(cave[0]), 1, "V4-52 cave_gate bypass costs 1")
	_assert_eq(str(RouteTemplates.node_bounty_quest(cave[0])), "followup_ruin_echo",
		"V4-52 cave_gate binds to the ruin follow-up quest")
	_assert_eq(RouteTemplates.node_encounter_mode(cave[1]), &"fixed", "V4-52 cave_depth stays fixed")
	_assert_eq(RouteTemplates.node_encounter_mode(cave[2]), &"scout_optional",
		"V4-52 cave_exit is scout_optional")
	# Legacy routes normalize too: battles fixed, boss nodes bounty_only.
	for rid in [&"standard_patrol", &"ruin_survey", &"abyss_ascent"]:
		var legacy := RouteTemplates.nodes_for(rid)
		_assert_eq(RouteTemplates.node_encounter_mode(legacy[0]), &"fixed",
			"V4-52 %s opening battle stays fixed" % str(rid))
		_assert_eq(RouteTemplates.node_encounter_mode(legacy[5]), &"bounty_only",
			"V4-52 %s boss node is bounty_only" % str(rid))
		_assert_false(RouteTemplates.node_can_bypass(legacy[5]),
			"V4-52 %s boss cannot be bypassed" % str(rid))
		_assert_true(RouteTemplates.node_bounty_quest(legacy[5]) != &"",
			"V4-52 %s boss carries a bounty quest binding" % str(rid))
		for ln in legacy:
			_assert_true((ln as Dictionary).has("encounter_mode") and (ln as Dictionary).has("ambush_chance"),
				"V4-52 %s nodes normalize layer fields" % str(rid))
	# Supply-aware ambush chance: well-fed slightly lower, empty larder slightly higher, capped.
	_assert_true(absf(RouteTemplates.node_ambush_chance_for(n1, 2) - 0.08) < 0.0001,
		"V4-52 2+ supplies lower the ambush chance by the comfort relief")
	_assert_true(absf(RouteTemplates.node_ambush_chance_for(n1, 1) - 0.12) < 0.0001,
		"V4-52 1 supply keeps the base ambush chance")
	_assert_true(absf(RouteTemplates.node_ambush_chance_for(n1, 0) - 0.17) < 0.0001,
		"V4-52 empty supplies raise the ambush chance slightly")
	_assert_true(RouteTemplates.node_ambush_chance_for(n1, 0) <= RouteTemplates.AMBUSH_CHANCE_MAX,
		"V4-52 shortage-adjusted chance stays capped")
	_assert_true(RouteTemplates.node_ambush_chance_for(nodes[0] as Dictionary, 0) == 0.0,
		"V4-52 fixed nodes keep zero ambush chance")
	var hint_full := RouteTemplates.scout_supply_hint(n1, 2)
	var hint_mid := RouteTemplates.scout_supply_hint(n1, 1)
	var hint_low := RouteTemplates.scout_supply_hint(n1, 0)
	_assert_true(hint_full.contains("溟月") and hint_full.contains("绊线"),
		"V4-52 well-fed scout hint calls out the tripwire via Mingyue")
	_assert_true(hint_mid.contains("先手") and hint_mid.contains("绕草丛"),
		"V4-52 neutral hint offers first contact or grass bypass")
	_assert_true(hint_low.contains("漏看伏击风险小幅上升"),
		"V4-52 empty larder hint is the mild ambush-risk reminder")
	_assert_false(hint_low.contains("溟月"),
		"V4-52 empty larder hint no longer pinpoints scouts")
	# Validation rejects malformed layer fields.
	var t1 := RouteTemplates.get_template(&"twin_city_road")
	(t1["nodes"][1] as Dictionary)["encounter_mode"] = "weird"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", t1), &"invalid_encounter_mode",
		"V4-52 invalid encounter_mode rejected")
	var t2 := RouteTemplates.get_template(&"twin_city_road")
	(t2["nodes"][1] as Dictionary)["can_bypass"] = "yes"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", t2), &"invalid_can_bypass",
		"V4-52 non-bool can_bypass rejected")
	var t3 := RouteTemplates.get_template(&"twin_city_road")
	(t3["nodes"][1] as Dictionary)["bypass_supply_cost"] = -1
	_assert_eq(RouteTemplates.validate(&"twin_city_road", t3), &"invalid_bypass_cost",
		"V4-52 negative bypass_supply_cost rejected")
	var t4 := RouteTemplates.get_template(&"twin_city_road")
	(t4["nodes"][1] as Dictionary)["ambush_chance"] = 0.9
	_assert_eq(RouteTemplates.validate(&"twin_city_road", t4), &"invalid_ambush_chance",
		"V4-52 ambush_chance above cap rejected")
	var t5 := RouteTemplates.get_template(&"twin_city_road")
	(t5["nodes"][1] as Dictionary)["bounty_quest"] = "no_such_quest"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", t5), &"invalid_bounty_quest",
		"V4-52 unknown bounty_quest rejected")
	var t6 := RouteTemplates.get_template(&"twin_city_road")
	var sb: Dictionary = t6["nodes"][2]["side_branch"]
	(sb["branch_nodes"][0] as Dictionary)["encounter_mode"] = "weird"
	_assert_eq(RouteTemplates.validate(&"twin_city_road", t6), &"invalid_encounter_mode",
		"V4-52 invalid branch node encounter_mode rejected")
	_assert_eq(RouteTemplates.validate(&"twin_city_road"), &"", "V4-52 shipped template still validates")


func _test_towns() -> void:
	_assert_true(RouteTemplates.is_valid_town(&"city_a"), "V4-13 city_a registered")
	_assert_true(RouteTemplates.is_valid_town(&"city_b"), "V4-13 city_b registered")
	_assert_false(RouteTemplates.is_valid_town(&"city_nope"), "V4-13 unknown town rejected")
	var a := RouteTemplates.town_info(&"city_a")
	var b := RouteTemplates.town_info(&"city_b")
	_assert_true(str(a.get("name", "")).contains("城邦A") and str(a.get("name", "")).contains("晨风哨站"),
		"V4-13 city_a label names 城邦A·晨风哨站")
	_assert_true(str(b.get("name", "")).contains("城邦B") and str(b.get("name", "")).contains("灰岩城"),
		"V4-13 city_b label names 城邦B·灰岩城")
	_assert_eq(str(a.get("bg", "")), "bg_town_a", "V4-13 city_a bg key")
	_assert_eq(str(b.get("bg", "")), "bg_town_b", "V4-13 city_b bg key")
	_assert_false(str(a.get("description", "")).is_empty(), "V4-13 city_a description present")
	_assert_false(str(b.get("description", "")).is_empty(), "V4-13 city_b description present")
	var a_quests: Array = a.get("quest_ids", [])
	var b_quests: Array = b.get("quest_ids", [])
	_assert_true(a_quests.has(&"bounty_goblin_chief"), "V4-13 city_a accepts the goblin bounty")
	_assert_true(a_quests.has(&"survey_ruins"), "V4-13 city_a accepts the survey quest")
	_assert_true(a_quests.has(&"bond_campfire"), "V4-13 city_a accepts the bond quest")
	_assert_true(b_quests.has(&"bounty_smuggler_ring"), "V4-13 city_b accepts the smuggler bounty")
	_assert_true(b_quests.has(&"followup_ruin_echo"), "V4-13 city_b accepts the ruin follow-up")
	_assert_true(b_quests.has(&"main_abyss_gate"), "V4-13 city_b accepts the abyss gate main quest")
	_assert_true(String(RouteTemplates.town_label(&"city_a")) != "", "V4-13 town_label returns a name")
	# town_info is a defensive copy.
	a["name"] = "MUTATED"
	_assert_false(str(RouteTemplates.town_info(&"city_a").get("name", "")).contains("MUTATED"),
		"V4-13 town_info returns deep copies")


func _test_session_logic() -> void:
	var session := GameSession.new()
	_assert_eq(StringName(str(session.current_town_id)), &"city_a", "V4-13 session starts stationed at city_a")
	_assert_true(session.set_route(&"twin_city_road"), "V4-13 session can select the intercity route")
	_assert_eq(StringName(str(session.route_id)), &"twin_city_road", "V4-13 session route switched")
	_assert_eq(session.dungeon_nodes.size(), 5, "V4-13 session builds 5 intercity nodes")
	_assert_false(session.set_route(&"unknown_route"), "V4-13 session rejects unknown routes")
	session.current_town_id = &"city_b"
	session.reset_economy_for_cycle(3)
	_assert_eq(StringName(str(session.current_town_id)), &"city_a",
		"V4-13 new cycle redeploys the party at city_a")
	session.set_supplies(10)
	_assert_eq(session.get_supplies(), 10, "V4-13 supply setter clamps negatives only")


func _test_save_sync() -> void:
	var sm: Node = root.get_node_or_null("SaveManager")
	_assert_true(sm != null and sm.has_method("capture_session_snapshot"), "V4-13 SaveManager autoload available")
	if sm == null:
		return
	var session := GameSession.new()
	session.set_route(&"twin_city_road")
	session.current_town_id = &"city_b"
	session.current_node = 2
	session.set_supplies(3)
	var snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_eq(str(snap.get("route_id", "")), "twin_city_road", "V4-13 snapshot stores intercity route_id")
	_assert_eq(str(snap.get("current_town_id", "")), "city_b", "V4-13 snapshot stores current_town_id")
	_assert_eq(int(snap.get("current_node", -99)), 2, "V4-13 snapshot stores current_node")
	_assert_eq(int(snap.get("supplies", -1)), 3, "V4-13 snapshot stores supplies")

	# JSON sidecar round-trip keeps position, route and supplies consistent.
	var text := JSON.stringify(snap, "  ")
	var parser := JSON.new()
	_assert_eq(parser.parse(text), OK, "V4-13 sidecar JSON parses")
	var restored := GameSession.new()
	_assert_true(sm.call("apply_session_snapshot", restored, parser.data), "V4-13 snapshot applies cleanly")
	_assert_eq(StringName(str(restored.route_id)), &"twin_city_road", "V4-13 restore keeps intercity route")
	_assert_eq(StringName(str(restored.current_town_id)), &"city_b", "V4-13 restore keeps stationed town")
	_assert_eq(restored.current_node, 2, "V4-13 restore keeps node position")
	_assert_eq(restored.get_supplies(), 3, "V4-13 restore keeps supplies")

	# V4-21: mid-branch saves persist side_branch_taken and restore the splice.
	var branch_session := GameSession.new()
	branch_session.set_route(&"twin_city_road")
	branch_session.current_node = 2
	branch_session.take_cave_detour()
	branch_session.current_node = 3  # standing on cave_gate inside the branch
	branch_session.set_supplies(5)
	var branch_snap: Dictionary = sm.call("capture_session_snapshot", branch_session)
	_assert_eq(bool(branch_snap.get("side_branch_taken", false)), true, "V4-21 snapshot stores side_branch_taken")
	var branch_restored := GameSession.new()
	_assert_true(sm.call("apply_session_snapshot", branch_restored, branch_snap), "V4-21 mid-branch snapshot applies")
	_assert_true(bool(branch_restored.get("side_branch_taken")), "V4-21 restore keeps side_branch_taken")
	_assert_eq(branch_restored.dungeon_nodes.size(), 8, "V4-21 restore re-splices the branch nodes")
	_assert_eq(str(branch_restored.dungeon_nodes[3].get("id", "")), "cave_gate", "V4-21 restore realigns cave_gate by node id")
	_assert_eq(branch_restored.current_node, 3, "V4-21 restore keeps the in-branch node position")

	# V4-21: legacy sidecars without side_branch_taken keep the unspliced mainline.
	var legacy_branch: Dictionary = (branch_snap as Dictionary).duplicate(true)
	legacy_branch.erase("side_branch_taken")
	var restored_nb := GameSession.new()
	_assert_true(sm.call("apply_session_snapshot", restored_nb, legacy_branch), "V4-21 legacy no-branch sidecar applies")
	_assert_false(bool(restored_nb.get("side_branch_taken")), "V4-21 legacy sidecar defaults to unspliced mainline")
	_assert_eq(restored_nb.dungeon_nodes.size(), 5, "V4-21 legacy sidecar restores the 5-node mainline")

	# Legacy sidecars without current_town_id keep the city_a default.
	var legacy: Dictionary = (parser.data as Dictionary).duplicate(true)
	legacy.erase("current_town_id")
	var restored2 := GameSession.new()
	_assert_true(sm.call("apply_session_snapshot", restored2, legacy), "V4-13 legacy sidecar applies")
	_assert_eq(StringName(str(restored2.current_town_id)), &"city_a", "V4-13 legacy sidecar defaults to city_a")
	# Unknown town ids are ignored, never trusted.
	var bad: Dictionary = (parser.data as Dictionary).duplicate(true)
	bad["current_town_id"] = "city_mars"
	var restored3 := GameSession.new()
	sm.call("apply_session_snapshot", restored3, bad)
	_assert_eq(StringName(str(restored3.current_town_id)), &"city_a", "V4-13 invalid town id ignored on load")

	# V4-52: encounter_history / bypass_count round-trip through the JSON sidecar.
	var layer := GameSession.new()
	layer.set_route(&"twin_city_road")
	layer.set_meta("encounter_history", [
		{"cycle": 1, "route": "twin_city_road", "node": "forest_patrol_1", "action": "bypassed"},
		{"cycle": 1, "route": "twin_city_road", "node": "forest_ambush_2", "action": "defeated"},
	])
	layer.set_meta("bypass_count", 2)
	var layer_snap: Dictionary = sm.call("capture_session_snapshot", layer)
	_assert_true(layer_snap.has("encounter_history"), "V4-52 snapshot stores encounter_history")
	_assert_true(layer_snap.has("bypass_count"), "V4-52 snapshot stores bypass_count")
	_assert_eq((layer_snap.get("encounter_history", []) as Array).size(), 2,
		"V4-52 snapshot keeps both history entries")
	_assert_eq(int(layer_snap.get("bypass_count", 0)), 2, "V4-52 snapshot keeps bypass_count")
	_assert_true(sm.call("validate_sidecar_isolation", layer_snap) == &"",
		"V4-52 layer fields stay inside the sidecar isolation contract")
	var layer_parser := JSON.new()
	_assert_eq(layer_parser.parse(JSON.stringify(layer_snap, "  ")), OK, "V4-52 layer sidecar JSON parses")
	var layer_restored := GameSession.new()
	_assert_true(sm.call("apply_session_snapshot", layer_restored, layer_parser.data),
		"V4-52 layer sidecar applies cleanly")
	var restored_hist: Array = layer_restored.get_meta("encounter_history", [])
	_assert_eq(restored_hist.size(), 2, "V4-52 restore keeps encounter_history")
	_assert_eq(str((restored_hist[0] as Dictionary).get("node", "")), "forest_patrol_1",
		"V4-52 restore keeps the bypassed node id")
	_assert_eq(str((restored_hist[0] as Dictionary).get("action", "")), "bypassed",
		"V4-52 restore keeps the action tag")
	_assert_eq(int(layer_restored.get_meta("bypass_count", 0)), 2, "V4-52 restore keeps bypass_count")
	# Legacy sidecar without layer fields defaults to empty history and zero count.
	var legacy_layer: Dictionary = (layer_parser.data as Dictionary).duplicate(true)
	legacy_layer.erase("encounter_history")
	legacy_layer.erase("bypass_count")
	var legacy_layer_target := GameSession.new()
	legacy_layer_target.set_meta("encounter_history", [{"cycle": 1, "route": "x", "node": "y", "action": "bypassed"}])
	legacy_layer_target.set_meta("bypass_count", 5)
	_assert_true(sm.call("apply_session_snapshot", legacy_layer_target, legacy_layer),
		"V4-52 legacy sidecar without layer fields applies")
	_assert_eq((legacy_layer_target.get_meta("encounter_history", [0]) as Array).size(), 0,
		"V4-52 legacy sidecar defaults history to empty")
	_assert_eq(int(legacy_layer_target.get_meta("bypass_count", -1)), 0,
		"V4-52 legacy sidecar defaults bypass_count to 0")


## R-04: art hooks are actually on disk and importable (backgrounds, node
## icons, portraits — mingyue.png is the hero_2 portrait).
func _test_art_assets() -> void:
	var bg_keys := ["bg_town_a", "bg_town_b", "bg_forest_1", "bg_forest_2", "bg_crossroad", "bg_cave"]
	for key in bg_keys:
		var p := "res://assets/dungeon/backgrounds/%s.png" % key
		_assert_true(FileAccess.file_exists(p), "R-04 background placeholder exists: %s" % key)
		_assert_true(ResourceLoader.exists(p), "R-04 background importable: %s" % key)
	for file in ["node_town", "node_battle", "node_crossroad", "node_camp",
			"node_treasure", "node_shrine", "node_boss", "node_exit"]:
		var ip := "res://assets/dungeon/icons/%s.png" % file
		_assert_true(FileAccess.file_exists(ip), "R-04 node icon exists: %s" % file)
		_assert_true(ResourceLoader.exists(ip), "R-04 node icon importable: %s" % file)
	for pp in ["res://assets/dungeon/portraits/mingyue.png", "res://assets/dungeon/portraits/hero_1.png"]:
		_assert_true(FileAccess.file_exists(pp), "R-04 portrait exists: %s" % pp)
		_assert_true(ResourceLoader.exists(pp), "R-04 portrait importable: %s" % pp)
	var tex := load("res://assets/dungeon/portraits/mingyue.png") as Texture2D
	_assert_true(tex != null and tex.get_width() > 0, "R-04 mingyue.png loads as a texture")


func _test_live_ui() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var screens: Dictionary = main.get("screens")
	var dungeon: Control = screens[&"dungeon"]
	var town: Control = screens[&"town"]
	_assert_true(session != null and dungeon != null and town != null, "V4-13 live Main owns session + screens")
	if session == null or dungeon == null or town == null:
		return
	main.call("show_screen", &"dungeon")
	await process_frame

	# ---- route picker exposes the intercity line ----
	var picker: HBoxContainer = dungeon.get("_route_picker")
	var intercity_btn: Button = null
	for child in picker.get_children():
		if child is Button and str((child as Button).text).contains("双城官道"):
			intercity_btn = child
	_assert_true(intercity_btn != null, "V4-13 route picker exposes 双城官道")
	if intercity_btn != null:
		_assert_false(intercity_btn.disabled, "V4-13 intercity route selectable before an expedition")
		intercity_btn.emit_signal("pressed")
		await process_frame
	_assert_eq(StringName(str(session.route_id)), &"twin_city_road", "V4-13 picker switches to intercity route")
	_assert_eq(session.dungeon_nodes.size(), 5, "V4-13 live session builds 5 intercity nodes")
	var route_box: HBoxContainer = dungeon.get("_route_box")
	_assert_eq(route_box.get_child_count(), 9, "V4-13 live route renders 5 cards + 4 connector links")
	var info := str((dungeon.get("_route_info_label") as Label).text)
	_assert_true(info.contains("双城官道"), "V4-13 route info shows the intercity template")
	_assert_true(info.contains("城邦A"), "V4-13 route info shows the stationed town")

	# ---- V4-37: the scroll stage replaced the old banner/portrait overlays ----
	var stage_frame := dungeon.find_child("HorizontalStage", true, false) as Control
	_assert_true(stage_frame != null and dungeon.find_child("StageBaseBackdrop", true, false) != null,
		"V4-37 dungeon owns the horizontal scroll stage backdrop")
	_assert_true(dungeon.has_method("_node_bg_texture") and dungeon.has_method("_node_icon_texture"),
		"R-04 dungeon exposes bg/icon resolvers")
	var st_predepart := dungeon.call("stage_state") as Dictionary
	_assert_eq(int(st_predepart["waypoint_index"]), -1,
		"V4-37 pre-expedition stage waypoint stays before node 0 (-1)")
	_assert_eq(int(st_predepart["node_count"]), 5, "V4-37 pre-expedition stage binds the 5 intercity nodes")
	_assert_true(_stage_bg_ok(dungeon), "V4-37 pre-expedition stage renders real dungeon background plates")
	var card0 := route_box.get_child(0) as Button
	_assert_true(card0 != null and card0.icon != null, "R-04 town card shows a texture icon")
	var card1 := route_box.get_child(2) as Button
	_assert_true(card1 != null and card1.icon != null, "R-04 battle card shows a texture icon")
	var party_rig := dungeon.find_child("PartyStageRig", true, false) as Control
	_assert_true(party_rig != null, "V4-37 dungeon stage hosts PartyStageRig")
	var sprite_count := 0
	var mingyue_sprite: Node = null
	if party_rig != null:
		for child in party_rig.get_children():
			if child is PixelUnitSprite:
				sprite_count += 1
				if str(child.name).contains("hero_2"):
					mingyue_sprite = child
	_assert_true(sprite_count >= 2, "V4-37 stage party rig renders the roster sprites")
	_assert_true(mingyue_sprite != null, "V4-37 stage party rig includes mingyue sprite")

	# ---- march the whole line via click-to-advance ----
	town.call("_on_enter_dungeon")
	main.call("show_screen", &"dungeon")
	await process_frame
	_assert_eq(session.current_node, -1, "V4-13 expedition starts before node 0")
	_assert_true(dungeon.has_method("_on_route_card_pressed") and dungeon.has_method("_play_party_move"),
		"V4-13 DungeonMap exposes click-to-march handlers")

	var supplies_before := session.get_supplies()
	dungeon.call("_on_route_card_pressed", 0)
	await process_frame
	_assert_eq(session.current_node, 0, "V4-13 wrong-index click still marches to node 0 via guarded path")
	_assert_eq(StringName(str(session.current_town_id)), &"city_a", "V4-13 departure keeps city_a")
	var tail := " ".join(session.event_log)
	_assert_true(tail.contains("整备出发"), "V4-13 departure is logged")
	_assert_eq(session.get_supplies(), supplies_before, "V4-37 departure costs 0 supplies without torch step")
	# R-04 / V4-37: the live stage instance follows the business node, node by node.
	_assert_eq(RouteTemplates.node_bg_key(session.current_node_info()), "bg_town_a",
		"V4-37 departure node templates bg_town_a")
	var stage: DungeonStage = dungeon.get("_stage") as DungeonStage
	_assert_true(stage != null, "V4-37 dungeon owns a DungeonStage instance")
	stage.advance_transition(1.0)
	stage.advance_transition(1.0)
	stage.advance_scroll(5.0)
	var st0 := dungeon.call("stage_state") as Dictionary
	_assert_eq(int(st0["waypoint_index"]), 0, "V4-37 stage waypoint follows the party to node 0")
	_assert_eq(int(st0["node_count"]), 5, "V4-37 stage keeps the 5 intercity nodes at node 0")
	_assert_true(absf(float(st0["scroll_x"]) - float(st0["scroll_rest"])) < 0.5,
		"V4-37 stage glide settles on the node 0 rest position")
	_assert_true(_stage_bg_ok(dungeon), "V4-37 node 0 stage renders real dungeon background plates")
	var rest0 := float(st0["scroll_rest"])
	# Clicking the current card again is refused.
	dungeon.call("_on_route_card_pressed", 0)
	await process_frame
	_assert_eq(session.current_node, 0, "V4-13 clicking a non-next card does not advance")
	_assert_true(" ".join(session.event_log).contains("只能"), "V4-13 refused card click is logged")

	# Departure flash tween runs (pure presentation).
	var dep_card := route_box.get_child(0) as Control
	dungeon.call("_play_party_move", dep_card)
	_assert_true(dep_card.modulate != Color.WHITE, "V4-13 party march plays a presentation flash")

	# Forest node 1: encounter + supply toll.
	dungeon.call("_on_route_card_pressed", 1)
	await process_frame
	_assert_eq(session.current_node, 1, "V4-13 click-to-advance reaches forest node 1")
	_assert_eq(StringName(str(session.pending_encounter_id)), &"goblin_patrol", "V4-13 forest node 1 routes goblin_patrol")
	_assert_eq(session.get_supplies(), supplies_before - 1, "V4-37 node 1 costs only its 1 supply toll")
	var omen_tooltip := str((route_box.get_child(2) as Button).tooltip_text)
	_assert_false(omen_tooltip.is_empty(), "V4-13 upcoming node card carries an omen tooltip")
	# R-04 / V4-37: the forest leg glides the stage exactly one node spacing further.
	_assert_eq(RouteTemplates.node_bg_key(session.current_node_info()), "bg_forest_1",
		"V4-37 forest node templates bg_forest_1")
	stage.advance_transition(1.0)
	stage.advance_transition(1.0)
	stage.advance_scroll(5.0)
	var st1 := dungeon.call("stage_state") as Dictionary
	_assert_eq(int(st1["waypoint_index"]), 1, "V4-37 stage waypoint follows the party to node 1")
	_assert_eq(int(st1["node_count"]), 5, "V4-37 stage keeps the 5 intercity nodes at node 1")
	_assert_true(absf(float(st1["scroll_x"]) - float(st1["scroll_rest"])) < 0.5,
		"V4-37 stage glide settles on the node 1 rest position")
	_assert_true(absf((float(st1["scroll_rest"]) - rest0) - DungeonStage.NODE_SPACING) <= 1.0,
		"V4-37 node 1 rest position advances by exactly one NODE_SPACING")
	_assert_true(_stage_bg_ok(dungeon), "V4-37 node 1 stage renders real dungeon background plates")

	# Crossroad node 2: V4-21 open cave branch announcement + choice row.
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("_on_route_card_pressed", 2)
	await process_frame
	_assert_eq(session.current_node, 2, "V4-13 reaches the crossroad")
	_assert_true(" ".join(session.event_log).contains("已开放"), "V4-21 open cave branch is announced")
	_assert_true(" ".join(session.event_log).contains("洞穴支线"), "V4-13 branch name is logged")
	var choice_row := dungeon.get("_side_choice_row") as HBoxContainer
	_assert_true(choice_row != null and choice_row.visible, "V4-21 choice row is visible at the open crossroad")
	_assert_true(choice_row.get_node_or_null("CaveDetourButton") != null, "V4-21 CaveDetourButton exists")
	_assert_eq(session.dungeon_nodes.size(), 5, "V4-21 route still has 5 nodes before the choice")

	# V4-21: choose the cave detour — splice the branch and march it through.
	var strip_before := (dungeon.call("stage_state").get("strip_keys", []) as Array).duplicate()
	dungeon.call("_on_cave_detour_chosen")
	await process_frame
	_assert_true(bool(session.get("side_branch_taken")), "V4-21 detour choice sets side_branch_taken")
	_assert_eq(session.dungeon_nodes.size(), 8, "V4-21 detour splices 3 branch nodes")
	_assert_eq(str(session.dungeon_nodes[3].get("id", "")), "cave_gate", "V4-21 cave_gate sits at index 3")
	_assert_false(choice_row.visible, "V4-21 choice row hides after taking the detour")
	_assert_true(" ".join(session.event_log).contains("队伍转入"), "V4-21 detour decision is logged")
	session.set_supplies(8)

	# Cave node 3: entrance encounter under the cave plates.
	dungeon.call("_on_route_card_pressed", 3)
	await process_frame
	_assert_eq(session.current_node, 3, "V4-21 click-to-advance reaches cave_gate")
	_assert_eq(StringName(str(session.pending_encounter_id)), &"goblin_patrol", "V4-21 cave_gate routes goblin_patrol")
	_assert_eq(RouteTemplates.node_bg_key(session.current_node_info()), "bg_cave",
		"V4-37 cave_gate node templates bg_cave")
	stage.advance_transition(1.0)
	stage.advance_transition(1.0)
	stage.advance_scroll(5.0)
	var st_cave := dungeon.call("stage_state") as Dictionary
	_assert_eq(int(st_cave["node_count"]), 8, "V4-21 spliced route rebuilds the 8-node stage strip")
	_assert_eq(int(st_cave["waypoint_index"]), session.current_node,
		"V4-37 stage waypoint follows the party into the cave branch")
	_assert_true(absf(float(st_cave["scroll_x"]) - float(st_cave["scroll_rest"])) < 0.5,
		"V4-37 stage glide settles on the cave_gate rest position")
	_assert_true(strip_before != (st_cave["strip_keys"] as Array),
		"V4-37 cave splice rewrites the stage background strip")
	_assert_true(_stage_bg_ok(dungeon), "V4-37 cave_gate stage renders real dungeon background plates")

	# Cave node 4: treasure room inside the cave.
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("_on_route_card_pressed", 4)
	await process_frame
	_assert_eq(session.current_node, 4, "V4-21 reaches cave_depth treasure node")
	_assert_true(" ".join(session.event_log).contains("密室"), "V4-21 cave treasure claim is logged")

	# Cave node 5: exit skirmish, then rejoin the mainline at forest_2.
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("_on_route_card_pressed", 5)
	await process_frame
	_assert_eq(StringName(str(session.pending_encounter_id)), &"crag_skirmishers",
		"V4-21 cave_exit routes crag_skirmishers")
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("_on_route_card_pressed", 6)
	await process_frame
	_assert_eq(str(session.dungeon_nodes[6].get("id", "")), "forest_ambush_2",
		"V4-21 splice rejoins the mainline after the cave branch")

	# Arrival node 7: back to TownHub stationed at city_b.
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("_on_route_card_pressed", 7)
	await process_frame
	_assert_eq(StringName(str(session.current_town_id)), &"city_b", "V4-13 arrival stations the party at city_b")
	_assert_false(session.expedition_active, "V4-13 arrival ends the expedition")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"town", "V4-13 arrival switches to TownHub")
	_assert_true(" ".join(session.event_log).contains("灰岩城"), "V4-13 arrival is logged with the city name")

	# ---- TownHub distinguishes the stationed town ----
	var nameplate := str((town.get("_town_name_label") as Label).text)
	_assert_true(nameplate.contains("灰岩城"), "V4-13 town hub nameplate shows city_b title")
	_assert_true(nameplate.contains("据点"), "V4-13 town hub nameplate keeps the 据点 marker")
	var qbox: VBoxContainer = town.get("_quest_box")
	var bounty_row_btn: Button = null
	var bounty_row_lbl: Label = null
	var smuggler_btn: Button = null
	for row in qbox.get_children():
		var lbl := (row as HBoxContainer).get_child(0) as Label
		if lbl.text.contains("悬赏：哥布林头目"):
			bounty_row_lbl = lbl
			bounty_row_btn = (row as HBoxContainer).get_child(1) as Button
		if lbl.text.contains("悬赏：走私贩头目"):
			smuggler_btn = (row as HBoxContainer).get_child(1) as Button
	_assert_true(bounty_row_lbl != null and bounty_row_lbl.text.contains("（他城受理）"),
		"V4-13 city_b marks the goblin bounty as another-town quest")
	_assert_true(bounty_row_btn != null and bounty_row_btn.disabled,
		"V4-13 city_b cannot accept the city_a bounty")
	_assert_true(smuggler_btn != null and not smuggler_btn.disabled,
		"V4-13 city_b accepts the smuggler bounty locally")

	# Back at city_a the gating flips.
	session.current_town_id = &"city_a"
	town.call("refresh")
	nameplate = str((town.get("_town_name_label") as Label).text)
	_assert_true(nameplate.contains("晨风哨站"), "V4-13 town hub nameplate follows city_a again")
	bounty_row_btn = null
	smuggler_btn = null
	for row in qbox.get_children():
		var lbl2 := (row as HBoxContainer).get_child(0) as Label
		if lbl2.text.contains("悬赏：哥布林头目"):
			bounty_row_btn = (row as HBoxContainer).get_child(1) as Button
		if lbl2.text.contains("悬赏：走私贩头目"):
			smuggler_btn = (row as HBoxContainer).get_child(1) as Button
	_assert_true(bounty_row_btn != null and not bounty_row_btn.text.contains("他城"),
		"V4-13 city_a accepts its own bounty")
	_assert_true(bounty_row_btn != null and not bounty_row_btn.disabled, "V4-13 city_a bounty button enabled")
	_assert_true(smuggler_btn != null and smuggler_btn.disabled, "V4-13 city_a blocks the city_b bounty")

	main.queue_free()
	await process_frame


## V4-52: live encounter-layer pass over the intercity line —明牌斥候 choice
## row, stage tripwire stop, grass bypass (charged / spotted / unaffordable /
## gold fallback), first-strike contact, consumed-node skip and bounty highlight.
func _test_encounter_choice_live() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var screens: Dictionary = main.get("screens")
	var dungeon: Control = screens.get(&"dungeon") as Control
	_assert_true(session != null and dungeon != null, "V4-52 live Main owns session + dungeon")
	if session == null or dungeon == null:
		main.queue_free()
		return
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("_on_select_route", &"twin_city_road")
	await process_frame
	_assert_eq(StringName(str(session.route_id)), &"twin_city_road",
		"V4-52 live route switched to twin_city_road")
	var gs: Node = root.get_node_or_null("GameState")
	var st := gs.call("get_cycle_state") as CycleStateData if gs != null else null
	_assert_true(st != null, "V4-52 GameState autoload exposes the cycle state")
	if st == null:
		main.queue_free()
		return
	var saved_quests: Dictionary = st.quest_states.duplicate(true)
	var saved_gold := int(st.gold)
	st.quest_states = {}
	session.set_meta("encounter_history", [])
	session.set_meta("bypass_count", 0)
	session.set_meta("last_contact_style", "")
	session.set_supplies(4)
	dungeon.call("set_ambush_seed", 1)
	dungeon.call("refresh")
	await process_frame
	dungeon.call("reset_march_feedback")
	await process_frame
	var stage: DungeonStage = dungeon.get("_stage") as DungeonStage
	_assert_true(stage != null, "V4-52 dungeon still owns its DungeonStage")
	if stage == null:
		st.quest_states = saved_quests
		st.gold = saved_gold
		main.queue_free()
		return
	stage.scout_detected.connect(Callable(self, "_on_live_scout_signal"))
	stage.encounter_reached.connect(Callable(self, "_on_live_reach_signal"))

	# ---- pre-expedition: fixed nodes carry no markers, forward scout does ----
	var st_pre := dungeon.call("stage_state") as Dictionary
	_assert_false(bool(st_pre.get("scout_marker_visible", true)),
		"V4-52 no scout marker before the party departs")
	var opt0 := dungeon.call("encounter_option_state") as Dictionary
	_assert_eq(str(opt0.get("mode", "")), "fixed", "V4-52 live town node mode stays fixed")
	_assert_false(bool(opt0.get("can_bypass", true)), "V4-52 live town node cannot be bypassed")
	_assert_false(bool(opt0.get("choice_visible", true)), "V4-52 live choice row hidden before a scout node")
	_assert_eq(str(opt0.get("marker", "")), "", "V4-52 live town node carries no encounter marker")
	var s1 := dungeon.call("_node_mode_state", 1) as Dictionary
	_assert_eq(str(s1.get("mode", "")), "scout_optional", "V4-52 live forest node is scout_optional")
	_assert_eq(str(s1.get("encounter_id", "")), "goblin_patrol", "V4-52 live forest scout binds goblin_patrol")
	_assert_true(bool(s1.get("can_bypass", false)), "V4-52 live forest scout can be bypassed")
	_assert_true(bool(s1.get("bypass_affordable", false)), "V4-52 live bypass affordable with 4 supplies")
	_assert_eq(str(s1.get("bypass_payment", "")), "supplies", "V4-52 live bypass pays supplies first")
	_assert_eq(str(s1.get("bypass_payment_label", "")), "补给 -1", "V4-52 live bypass payment label")
	_assert_eq(int(s1.get("bypass_gold_cost", 0)), RouteTemplates.BYPASS_GOLD_PER_SUPPLY,
		"V4-52 live gold fallback equals 20 per supply")
	_assert_true(str(s1.get("marker", "")).contains("⚑"), "V4-52 live scout marker is ⚑")
	_assert_true(str(s1.get("hint", "")).contains("溟月"), "V4-52 live well-fed hint names Mingyue")
	_assert_true(str(s1.get("hint", "")).contains("绊线"), "V4-52 live well-fed hint calls out the tripwire")
	_assert_true(absf(float(s1.get("ambush_chance", 0.0)) - 0.12) < 0.0001,
		"V4-52 live base ambush chance 12%")
	_assert_true(absf(float(s1.get("ambush_chance_effective", 0.0)) - 0.08) < 0.0001,
		"V4-52 live well-fed ambush chance 8%")
	_assert_eq(str(s1.get("bounty_quest", "")), "bounty_goblin_chief",
		"V4-52 live forest scout binds the goblin bounty")
	_assert_false(bool(s1.get("bounty_active", true)), "V4-52 goblin bounty not active before acceptance")
	var route_box := dungeon.get("_route_box") as HBoxContainer
	var card_town := route_box.get_child(0) as Button
	var card_forest1 := route_box.get_child(2) as Button
	_assert_true(card_forest1 != null and card_forest1.text.contains("⚑"),
		"V4-52 live forest card shows the ⚑ omen glyph")
	_assert_false(card_town != null and card_town.text.contains("⚑"),
		"V4-52 live town card shows no scout glyph")
	_assert_true(card_forest1 != null and card_forest1.tooltip_text.contains("遇敌标记：明牌斥候"),
		"V4-52 live forest tooltip explains the明牌斥候 marker")
	_assert_true(card_forest1 != null and card_forest1.tooltip_text.contains("可绕行：补给 -1"),
		"V4-52 live forest tooltip lists the bypass terms")

	# ---- depart to node 0 and settle the stage on the scout stop ----
	dungeon.call("_on_route_card_pressed", 0)
	await process_frame
	_assert_eq(session.current_node, 0, "V4-52 live party departs to node 0")
	stage.advance_transition(1.0)
	stage.advance_transition(1.0)
	stage.advance_scroll(5.0)
	var st_after0 := dungeon.call("stage_state") as Dictionary
	_assert_eq(int(st_after0.get("waypoint_index", -9)), 0, "V4-52 stage settles on node 0")
	_assert_true(bool(st_after0.get("scout_marker_visible", false)),
		"V4-52 stage shows the scout tripwire marker ahead")
	_assert_true(str(st_after0.get("scout_marker_text", "")).contains("溟月已标出"),
		"V4-52 well-fed marker says Mingyue marked the tripwire")
	_assert_true(absf(float(st_after0.get("scout_stop_distance", 0.0)) - 120.0) < 0.01,
		"V4-52 scout stop distance is 120")
	_assert_true(str(st_after0.get("scout_hint", "")).contains("溟月"),
		"V4-52 well-fed stage hint names Mingyue")
	_assert_true(_stage_has_visible_marker(stage), "V4-52 ScoutMarker node is visible ahead of the scout")
	var opt1 := dungeon.call("encounter_option_state") as Dictionary
	_assert_true(bool(opt1.get("choice_visible", false)),
		"V4-52 choice row appears for the forward scout node")
	_assert_eq(str(opt1.get("mode", "")), "scout_optional", "V4-52 choice state exposes scout_optional")
	_assert_false(bool(opt1.get("stop_open", true)), "V4-52 choice prompt closed before the tripwire")
	var fight_btn := dungeon.get("_scout_fight_button") as Button
	var bypass_btn := dungeon.get("_scout_bypass_button") as Button
	_assert_true(fight_btn != null and not fight_btn.disabled, "V4-52 first-contact button enabled at the choice row")
	_assert_true(bypass_btn != null and not bypass_btn.disabled, "V4-52 bypass button enabled when affordable")
	_assert_true(bypass_btn != null and bypass_btn.text.contains("绕草丛避战") and bypass_btn.text.contains("补给 -1"),
		"V4-52 bypass button shows its supply cost")
	var hint_lbl := dungeon.get("_scout_hint_label") as Label
	_assert_true(hint_lbl != null and hint_lbl.text.contains("溟月"), "V4-52 choice row carries the scout hint line")

	# ---- walking forward: light stop at the tripwire, no encounter_reached ----
	_live_scout_events.clear()
	_live_reach_events.clear()
	_assert_true(_walk_until_scout_hold(stage), "V4-52 walking forward stops the party at the scout tripwire")
	_assert_true(stage.is_scout_hold(), "V4-52 stage reports scout hold")
	_assert_eq(_live_scout_events.size(), 1, "V4-52 scout_detected fires exactly once at the tripwire")
	_assert_eq(_live_reach_events.size(), 0, "V4-52 scout stop never emits encounter_reached")
	if _live_scout_events.size() == 1:
		var ev := _live_scout_events[0] as Dictionary
		_assert_eq(int(ev.get("index", -1)), 1, "V4-52 scout_detected points at the forward forest node")
		_assert_true(str(ev.get("hint", "")).contains("溟月"), "V4-52 scout_detected carries the well-fed hint")
	var st_hold := dungeon.call("stage_state") as Dictionary
	_assert_true(bool(st_hold.get("scout_hold", false)), "V4-52 stage_state exposes scout_hold")
	_assert_true(bool(st_hold.get("scout_latched", false)), "V4-52 stage_state exposes scout_latched")
	_assert_true(str(st_hold.get("scout_marker_text", "")).contains("停步"), "V4-52 held marker text announces the stop")
	var fb_hold := dungeon.call("march_feedback_state") as Dictionary
	_assert_true(str(fb_hold.get("pause_bubble_text", "")).contains("斥候停步"),
		"V4-52 scout stop raises a light pause bubble")
	var opt_stop := dungeon.call("encounter_option_state") as Dictionary
	_assert_true(bool(opt_stop.get("stop_open", false)), "V4-52 map opens the scout stop state")

	# ---- grass bypass spotted by the scouts: no fee, still fights ----
	var node1: Dictionary = session.dungeon_nodes[1]
	var eff_chance := RouteTemplates.node_ambush_chance_for(node1, session.get_supplies())
	var fail_seed := _find_ambush_seed(dungeon, eff_chance, true)
	_assert_true(fail_seed > 0, "V4-52 found a deterministic spotted-bypass seed")
	dungeon.call("set_ambush_seed", fail_seed)
	var supplies_pre_fail := session.get_supplies()
	dungeon.call("_on_scout_bypass_chosen")
	await process_frame
	_assert_eq(session.current_node, 1, "V4-52 spotted bypass still marches into the scout node")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"battle", "V4-52 spotted bypass drops into battle")
	_assert_eq(StringName(str(session.pending_encounter_id)), &"goblin_patrol",
		"V4-52 spotted bypass triggers the scout encounter")
	_assert_eq(session.get_supplies(), supplies_pre_fail - 1,
		"V4-52 spotted bypass charges no bypass fee (only the node toll)")
	_assert_eq(int(session.get_meta("bypass_count", 0)), 0, "V4-52 spotted bypass leaves the counter untouched")
	_assert_true(_live_history_entry(session, "forest_patrol_1").is_empty(),
		"V4-52 spotted bypass records no bypassed entry")
	_assert_true(" ".join(session.event_log).contains("绕行失败"), "V4-52 spotted bypass is logged as a failed slip")
	_assert_eq(StringName(str(session.get_meta("last_contact_style", ""))), &"",
		"V4-52 spotted bypass does not mark the grass-bypass style")

	# ---- grass bypass succeeds: fee charged, node skipped, history recorded ----
	main.call("show_screen", &"dungeon")
	await process_frame
	_reset_live_scout_run(session, dungeon, 4, true)
	await process_frame
	_live_scout_events.clear()
	_live_reach_events.clear()
	_assert_true(_walk_until_scout_hold(stage), "V4-52 second scout stop reached after the reset")
	_assert_eq(_live_reach_events.size(), 0, "V4-52 reset scout stop still avoids encounter_reached")
	var pass_seed := _find_ambush_seed(dungeon, eff_chance, false)
	_assert_true(pass_seed > 0, "V4-52 found a deterministic successful-bypass seed")
	dungeon.call("set_ambush_seed", pass_seed)
	var supplies_pre_pass := session.get_supplies()
	dungeon.call("_on_scout_bypass_chosen")
	await process_frame
	_assert_eq(session.current_node, 1, "V4-52 grass bypass advances the party onto the scout node")
	_assert_eq(session.get_supplies(), supplies_pre_pass - 1, "V4-52 grass bypass deducts the supply cost")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"dungeon",
		"V4-52 grass bypass keeps the party on the map screen")
	_assert_eq(StringName(str(session.pending_encounter_id)), &"", "V4-52 grass bypass queues no encounter")
	_assert_false(bool(session.battle_session_active), "V4-52 grass bypass enters no battle session")
	_assert_eq(int(session.get_meta("bypass_count", 0)), 1, "V4-52 grass bypass bumps the sidecar bypass_count")
	_assert_eq(StringName(str(session.get_meta("last_contact_style", ""))), &"grass_bypass",
		"V4-52 grass bypass marks last_contact_style")
	var hist_pass := _live_history_entry(session, "forest_patrol_1")
	_assert_eq(str(hist_pass.get("action", "")), "bypassed", "V4-52 grass bypass records a bypassed entry")
	_assert_eq(str(hist_pass.get("route", "")), "twin_city_road", "V4-52 history entry names the intercity route")
	_assert_eq(int(hist_pass.get("cycle", 0)), maxi(1, int(st.cycle_number)),
		"V4-52 history entry names the current cycle")
	_assert_eq(str(hist_pass.get("node", "")), "forest_patrol_1", "V4-52 history entry names the bypassed node")
	_assert_true(" ".join(session.event_log).contains("绕草丛避战"), "V4-52 grass bypass is logged")
	_assert_true(" ".join(session.event_log).contains("队伍从草丛绕过了"),
		"V4-52 bypassed node logs the skipped encounter")
	var opt_bypassed := dungeon.call("encounter_option_state") as Dictionary
	_assert_false(bool(opt_bypassed.get("choice_visible", true)),
		"V4-52 choice row hides once the scout node is bypassed")
	_assert_eq(int(opt_bypassed.get("bypass_count", 0)), 1,
		"V4-52 option state mirrors the sidecar bypass_count")

	# ---- a bypassed node never re-triggers when walked again (reloaded run) ----
	_reset_live_scout_run(session, dungeon, 4, false)
	await process_frame
	dungeon.call("_on_route_card_pressed", 1)
	await process_frame
	_assert_eq(session.current_node, 1, "V4-52 consumed scout node is still walkable")
	_assert_eq(session.get_supplies(), 3, "V4-52 consumed node keeps its walk toll (no bypass fee)")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"dungeon",
		"V4-52 consumed node never re-triggers the battle screen")
	_assert_eq(StringName(str(session.pending_encounter_id)), &"", "V4-52 consumed node queues no encounter again")
	_assert_true(" ".join(session.event_log).contains("本趟已绕行/击败"),
		"V4-52 consumed node logs the pass-through")
	_assert_eq(int(session.get_meta("bypass_count", 0)), 1,
		"V4-52 pass-through does not double count the bypass")
	_assert_eq(str(_live_history_entry(session, "forest_patrol_1").get("action", "")), "bypassed",
		"V4-52 bypassed tag survives walking through the node again")
	var box_consumed := dungeon.get("_route_box") as HBoxContainer
	var card1_consumed := box_consumed.get_child(2) as Button
	_assert_true(card1_consumed != null and card1_consumed.tooltip_text.contains("本趟已绕行/清理"),
		"V4-52 consumed scout card tooltip marks the node as cleared")
	_assert_false(card1_consumed != null and card1_consumed.text.contains("⚑"),
		"V4-52 consumed scout card drops the ⚑ marker")

	# ---- first-strike contact: normal battle, and leaving it records defeated ----
	_reset_live_scout_run(session, dungeon, 4, true)
	await process_frame
	_live_scout_events.clear()
	_live_reach_events.clear()
	_assert_true(_walk_until_scout_hold(stage), "V4-52 third scout stop reached for the first-contact test")
	dungeon.call("_on_scout_contact_chosen")
	await process_frame
	_assert_eq(session.current_node, 1, "V4-52 first contact marches into the scout node")
	_assert_eq(StringName(str(main.get("current_screen_id"))), &"battle", "V4-52 first contact drops into battle")
	_assert_eq(StringName(str(session.pending_encounter_id)), &"goblin_patrol",
		"V4-52 first contact keeps the normal encounter")
	_assert_eq(session.get_supplies(), 3, "V4-52 first contact charges only the node toll")
	_assert_eq(StringName(str(session.get_meta("last_contact_style", ""))), &"first_strike",
		"V4-52 first contact records the first_strike style")
	_assert_eq(int(session.get_meta("bypass_count", 0)), 0, "V4-52 first contact is not a bypass")
	_assert_true(_live_history_entry(session, "forest_patrol_1").is_empty(),
		"V4-52 first contact writes no history entry yet")
	_assert_true(" ".join(session.event_log).contains("先手接触"), "V4-52 first contact is logged")
	main.call("show_screen", &"dungeon")
	await process_frame
	dungeon.call("reset_march_feedback")
	dungeon.call("refresh")
	await process_frame
	dungeon.call("_on_route_card_pressed", 2)
	await process_frame
	_assert_eq(session.current_node, 2, "V4-52 leaving the fought scout node reaches the crossroad")
	var hist_def := _live_history_entry(session, "forest_patrol_1")
	_assert_eq(str(hist_def.get("action", "")), "defeated",
		"V4-52 leaving a fought scout node records it as defeated")
	_assert_eq(int(session.get_meta("bypass_count", 0)), 0, "V4-52 defeated tag does not bump the bypass counter")

	# ---- empty larder: mild warning, bypass unaffordable, gold fallback plan ----
	st.gold = 0
	st.quest_states = {}
	session.set_supplies(0)
	dungeon.call("refresh")
	await process_frame
	var s3 := dungeon.call("_node_mode_state", 3) as Dictionary
	_assert_eq(str(s3.get("mode", "")), "scout_optional", "V4-52 live second forest scout is scout_optional")
	_assert_eq(str(s3.get("bounty_quest", "")), "bounty_smuggler_ring",
		"V4-52 live second forest scout binds the smuggler bounty")
	_assert_true(bool(s3.get("can_bypass", false)), "V4-52 live second forest scout stays bypassable in principle")
	_assert_false(bool(s3.get("bypass_affordable", true)), "V4-52 live bypass unaffordable with 0 supplies and 0 gold")
	_assert_true(str(s3.get("bypass_payment_label", "")).contains("补给不足"),
		"V4-52 live unaffordable plan explains the shortage")
	_assert_true(absf(float(s3.get("ambush_chance_effective", 0.0)) - 0.20) < 0.0001,
		"V4-52 live empty larder raises the second scout ambush chance to 20%")
	var opt3 := dungeon.call("encounter_option_state") as Dictionary
	_assert_true(bool(opt3.get("choice_visible", false)), "V4-52 live choice row still appears without supplies")
	_assert_false(bool(opt3.get("bypass_affordable", true)), "V4-52 live option state reports the unaffordable bypass")
	_assert_true(str(opt3.get("hint", "")).contains("漏看伏击风险小幅上升"),
		"V4-52 live empty larder hint is the mild warning")
	_assert_false(str(opt3.get("hint", "")).contains("溟月"),
		"V4-52 live empty larder hint no longer pinpoints scouts")
	var bypass_btn2 := dungeon.get("_scout_bypass_button") as Button
	_assert_true(bypass_btn2 != null and bypass_btn2.disabled,
		"V4-52 live bypass button disabled when supplies and gold are short")
	_assert_true(bypass_btn2 != null and bypass_btn2.text.contains("补给/金币不足"),
		"V4-52 live disabled bypass button states the shortage")
	var st_short := dungeon.call("stage_state") as Dictionary
	_assert_true(str(st_short.get("scout_hint", "")).contains("漏看伏击风险小幅上升"),
		"V4-52 live stage hint switches to the mild shortage warning")
	_assert_true(str(st_short.get("scout_marker_text", "")).contains("缺粮：留意伏击"),
		"V4-52 live stage marker notes the empty larder")
	_assert_true(_stage_has_visible_marker(stage), "V4-52 live shortage still shows the scout marker")
	var fb_before := int((dungeon.call("march_feedback_state") as Dictionary).get("pause_bubble_count", 0))
	dungeon.call("_on_scout_bypass_chosen")
	await process_frame
	_assert_eq(session.current_node, 2, "V4-52 live unaffordable bypass leaves the party in place")
	_assert_eq(session.get_supplies(), 0, "V4-52 live unaffordable bypass charges no supplies")
	_assert_eq(int(st.gold), 0, "V4-52 live unaffordable bypass charges no gold")
	_assert_eq(int(session.get_meta("bypass_count", 0)), 0, "V4-52 live unaffordable bypass records no bypass")
	_assert_true(_live_history_entry(session, "forest_ambush_2").is_empty(),
		"V4-52 live unaffordable bypass leaves history empty")
	var fb_fail := dungeon.call("march_feedback_state") as Dictionary
	_assert_true(str(fb_fail.get("pause_bubble_text", "")).contains("无法绕行"),
		"V4-52 live unaffordable bypass raises a pause bubble")
	_assert_true(int(fb_fail.get("pause_bubble_count", 0)) > fb_before,
		"V4-52 live unaffordable bypass bumps the pause bubble counter")
	_assert_true(" ".join(session.event_log).contains("无法绕行"), "V4-52 live unaffordable bypass is logged")
	st.gold = 20
	dungeon.call("refresh")
	await process_frame
	var s3_gold := dungeon.call("_node_mode_state", 3) as Dictionary
	_assert_true(bool(s3_gold.get("bypass_affordable", false)),
		"V4-52 live gold fallback makes the bypass affordable")
	_assert_eq(str(s3_gold.get("bypass_payment", "")), "gold", "V4-52 live bypass plan falls back to gold")
	_assert_eq(str(s3_gold.get("bypass_payment_label", "")), "金币 -20",
		"V4-52 live gold fallback label names the coin cost")
	_assert_true(bypass_btn2 != null and not bypass_btn2.disabled,
		"V4-52 live bypass button re-enables with the gold fallback")
	_assert_true(bypass_btn2 != null and bypass_btn2.text.contains("金币 -20"),
		"V4-52 live bypass button shows the gold fallback")

	# ---- bounty highlight: active city guild quests light up bound nodes ----
	st.gold = 0
	st.quest_states = {}
	session.set_meta("encounter_history", [])
	session.set_supplies(4)
	dungeon.call("refresh")
	await process_frame
	var n1_plain := dungeon.call("_node_mode_state", 1) as Dictionary
	_assert_false(bool(n1_plain.get("bounty_active", true)), "V4-52 bounty highlight off before acceptance")
	_assert_eq(str(n1_plain.get("marker", "")), "⚑", "V4-52 scout marker alone before quest acceptance")
	var n3_plain := dungeon.call("_node_mode_state", 3) as Dictionary
	_assert_eq(str(n3_plain.get("marker", "")), "⚑", "V4-52 second scout marker alone before quest acceptance")
	st.quest_states["bounty_goblin_chief"] = {
		"quest_id": &"bounty_goblin_chief", "status": "active", "progress": 0, "days_left": 99,
		"accepted_on_day": int(st.current_day),
	}
	dungeon.call("refresh")
	await process_frame
	_assert_true((dungeon.call("_active_quest_ids") as Dictionary).has("bounty_goblin_chief"),
		"V4-52 active quest lookup reads GameState quest_states")
	var n1_active := dungeon.call("_node_mode_state", 1) as Dictionary
	_assert_true(bool(n1_active.get("bounty_active", false)),
		"V4-52 scout node lights up when its bounty is active")
	_assert_eq(str(n1_active.get("marker", "")), "⚑委", "V4-52 active bounty appends the 委 marker")
	var n3_quiet := dungeon.call("_node_mode_state", 3) as Dictionary
	_assert_false(bool(n3_quiet.get("bounty_active", false)), "V4-52 unrelated scout node stays unhighlighted")
	_assert_eq(str(n3_quiet.get("marker", "")), "⚑", "V4-52 unrelated scout marker unchanged")
	var box_q := dungeon.get("_route_box") as HBoxContainer
	var card1_q := box_q.get_child(2) as Button
	_assert_true(card1_q != null and card1_q.text.contains("委") and card1_q.text.contains("⚑"),
		"V4-52 active bounty card shows both scout and commission glyphs")
	_assert_true(card1_q != null and card1_q.tooltip_text.contains("委托") and card1_q.tooltip_text.contains("进行中"),
		"V4-52 active bounty tooltip notes the quest is in progress")
	st.quest_states["bounty_smuggler_ring"] = {
		"quest_id": &"bounty_smuggler_ring", "status": "active", "progress": 0, "days_left": 99,
		"accepted_on_day": int(st.current_day),
	}
	dungeon.call("refresh")
	await process_frame
	var n3_active := dungeon.call("_node_mode_state", 3) as Dictionary
	_assert_true(bool(n3_active.get("bounty_active", false)),
		"V4-52 smuggler bounty highlights forest_ambush_2")
	_assert_true(str(n3_active.get("marker", "")).contains("委"), "V4-52 smuggler bounty appends the 委 marker")
	var card3_q := (dungeon.get("_route_box") as HBoxContainer).get_child(6) as Button
	_assert_true(card3_q != null and card3_q.tooltip_text.contains("委托"),
		"V4-52 smuggler scout tooltip names its commission")

	# ---- legacy route boss nodes highlight as bounty_only ----
	_assert_true(session.set_route(&"standard_patrol", true), "V4-52 test switches to the legacy patrol route")
	dungeon.set("_inspected_node_index", -1)
	dungeon.call("reset_march_feedback")
	dungeon.call("refresh")
	await process_frame
	var boss_state := dungeon.call("_node_mode_state", 5) as Dictionary
	_assert_eq(str(boss_state.get("mode", "")), "bounty_only", "V4-52 legacy boss node is bounty_only")
	_assert_false(bool(boss_state.get("can_bypass", true)), "V4-52 legacy boss node cannot be bypassed")
	_assert_true(str(boss_state.get("marker", "")).contains("委"), "V4-52 bounty_only boss shows the 委 marker")
	_assert_eq(str(boss_state.get("bounty_quest", "")), "bounty_goblin_chief",
		"V4-52 legacy boss binds the goblin bounty quest")
	_assert_eq(str(boss_state.get("mode_label", "")), "委托目标", "V4-52 bounty_only label reads 委托目标")
	var box_boss := dungeon.get("_route_box") as HBoxContainer
	var card_boss := box_boss.get_child(10) as Button
	_assert_true(card_boss != null and card_boss.text.contains("委"), "V4-52 legacy boss card shows the 委 glyph")
	_assert_true(card_boss != null and card_boss.tooltip_text.contains("遇敌标记：委托目标"),
		"V4-52 legacy boss tooltip explains the bounty_only marker")

	st.quest_states = saved_quests
	st.gold = saved_gold
	main.queue_free()
	await process_frame


func _on_live_scout_signal(node_index: int, hint: String) -> void:
	_live_scout_events.append({"index": node_index, "hint": hint})


func _on_live_reach_signal(node_index: int) -> void:
	_live_reach_events.append(node_index)


func _walk_until_scout_hold(stage: DungeonStage, max_steps: int = 8) -> bool:
	for i in range(max_steps):
		if stage.is_scout_hold():
			return true
		stage.step_direction(1)
	return stage.is_scout_hold()


func _find_ambush_seed(dungeon: Control, chance: float, want_ambush: bool) -> int:
	for s in range(1, 600):
		dungeon.call("set_ambush_seed", s)
		if bool(dungeon.call("_roll_ambush", chance)) == want_ambush:
			return s
	return 0


func _live_history_entry(session: GameSession, node_id: String) -> Dictionary:
	var raw: Variant = session.get_meta("encounter_history", [])
	if not (raw is Array):
		return {}
	for entry in raw:
		if entry is Dictionary and str((entry as Dictionary).get("node", "")) == node_id:
			return entry as Dictionary
	return {}


func _stage_has_visible_marker(stage: DungeonStage) -> bool:
	var marker := stage.find_child("ScoutMarker", true, false) as Control
	return marker != null and marker.visible


## V4-52: puts the live party back at node 0 for another scout-choice branch.
func _reset_live_scout_run(session: GameSession, dungeon: Control, supplies: int,
		clear_history: bool = true) -> void:
	session.current_node = 0
	session.expedition_active = true
	session.pending_encounter_id = &""
	session.pending_boss_id = &""
	session.battle_session_active = false
	session.set_supplies(supplies)
	if clear_history:
		session.set_meta("encounter_history", [])
		session.set_meta("bypass_count", 0)
		session.set_meta("last_contact_style", "")
	dungeon.set("_inspected_node_index", -1)
	dungeon.call("reset_march_feedback")
	dungeon.call("refresh")


## V4-37: the dungeon UI owns no lighting overlay any more — the darkness vignette
## and the torch halo are gone, while the pure `LightSystem` logic stays intact
## and keeps working on its own (UI split, not deletion of the rule object).
func _test_lighting_live() -> void:
	var map_src := _read_text("res://scripts/ui/DungeonMap.gd")
	for gone in ["res://assets/dungeon/lighting/", "_refresh_lighting_overlay", "DarknessVignette",
			"_vignette_rect", "_torch_halo_rect", "advance_step(", "get_encounter_chance", "_on_torch"]:
		_assert_true(not map_src.contains(gone), "V4-37 DungeonMap source omits %s" % gone)

	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var screens: Dictionary = main.get("screens")
	var dungeon: Control = screens[&"dungeon"]
	_assert_true(dungeon != null, "V4-37 live Main still builds the dungeon screen")
	if dungeon == null:
		main.queue_free()
		return
	main.call("show_screen", &"dungeon")
	await process_frame
	await process_frame
	_assert_true(dungeon.find_child("DarknessVignette", true, false) == null,
		"V4-37 dungeon screen mounts no darkness vignette")
	_assert_true(dungeon.find_child("TorchHalo", true, false) == null,
		"V4-37 dungeon screen mounts no torch halo")
	_assert_true(dungeon.get("_vignette_rect") == null and dungeon.get("_torch_halo_rect") == null,
		"V4-37 dungeon drops the vignette/halo member hooks")

	var ls := LightSystem.new()
	_assert_true(ls != null, "V4-37 LightSystem pure logic still instantiates")
	ls.light = 20
	_assert_eq(int(ls.light), 20, "V4-37 LightSystem keeps its own light value independent of the UI")

	main.queue_free()
	await process_frame


## V4-37: the stage renders real background plates, so collect the resource paths
## of every live mid-layer tile instead of re-reading the strip keys the stage was
## built from (that was a pure template lookup).
func _stage_visible_bg_paths(dungeon: Control) -> Array[String]:
	var out: Array[String] = []
	var mid_rig := dungeon.find_child("MidScrollRig", true, false) as Control
	if mid_rig == null:
		return out
	for child in mid_rig.get_children():
		var tr := child as TextureRect
		if tr != null and tr.visible and tr.texture != null:
			out.append(str(tr.texture.resource_path))
	return out


func _stage_bg_ok(dungeon: Control) -> bool:
	var paths := _stage_visible_bg_paths(dungeon)
	if paths.is_empty():
		return false
	for path in paths:
		if not path.begins_with("res://assets/dungeon/backgrounds/"):
			return false
	return true
