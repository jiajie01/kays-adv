extends SceneTree

## V4-13/V4-21 self-test: fixed twin-city intercity main line
## (城邦A → 林间小径 → 岔路空地[洞穴支线已开放] → 林间小径 → 城邦B):
## route template contract, per-node supply tolls, click-to-march DungeonMap,
## cave-detour splice choice + mid-branch sidecar persistence, town-aware
## TownHub quest board, and session sidecar persistence.

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_route_templates()
	_test_node_contract()
	_test_towns()
	_test_session_logic()
	_test_save_sync()
	_test_art_assets()
	await _test_live_ui()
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

	# ---- R-04: art hooks are wired into the live DungeonMap ----
	var banner := dungeon.get("_bg_banner") as TextureRect
	_assert_true(banner != null, "R-04 dungeon owns a bg banner")
	_assert_true(dungeon.has_method("_node_bg_texture") and dungeon.has_method("_node_icon_texture"),
		"R-04 dungeon exposes bg/icon resolvers")
	_assert_eq(banner.texture, null,
		"R-04 pre-expedition banner stays empty (current_node=-1 has no bg)")
	var card0 := route_box.get_child(0) as Button
	_assert_true(card0.icon != null, "R-04 town card shows a texture icon")
	var card1 := route_box.get_child(2) as Button
	_assert_true(card1.icon != null, "R-04 battle card shows a texture icon")
	var portraits: HBoxContainer = dungeon.get("_party_portrait_row")
	_assert_true(portraits != null, "R-04 dungeon owns a party portrait row")
	var portrait_count := 0
	var mingyue_portrait: TextureRect = null
	for child in portraits.get_children():
		if child is TextureRect:
			portrait_count += 1
			if str(child.name).contains("hero_2"):
				mingyue_portrait = child
	_assert_true(portrait_count >= 2, "R-04 portrait row renders the roster")
	_assert_true(mingyue_portrait != null, "R-04 mingyue portrait hooked into the dungeon strip")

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
	_assert_eq(session.get_supplies(), supplies_before - 1,
		"V4-13 departure step costs only the torch supply (town toll is 0)")
	# R-04: the bg banner follows the current node's placeholder background.
	var banner_path := str(banner.texture.resource_path) if banner.texture != null else ""
	_assert_true(banner_path.contains("bg_town_a"), "R-04 departure banner shows bg_town_a")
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
	_assert_eq(session.get_supplies(), supplies_before - 3, "V4-13 node 1 costs torch + 1 supply toll")
	var omen_tooltip := str((route_box.get_child(2) as Button).tooltip_text)
	_assert_false(omen_tooltip.is_empty(), "V4-13 upcoming node card carries an omen tooltip")
	# R-04: forest leg swaps the banner to the forest placeholder.
	banner_path = str(banner.texture.resource_path) if banner.texture != null else ""
	_assert_true(banner_path.contains("bg_forest_1"), "R-04 forest leg banner shows bg_forest_1")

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
	dungeon.call("_on_cave_detour_chosen")
	await process_frame
	_assert_true(bool(session.get("side_branch_taken")), "V4-21 detour choice sets side_branch_taken")
	_assert_eq(session.dungeon_nodes.size(), 8, "V4-21 detour splices 3 branch nodes")
	_assert_eq(str(session.dungeon_nodes[3].get("id", "")), "cave_gate", "V4-21 cave_gate sits at index 3")
	_assert_false(choice_row.visible, "V4-21 choice row hides after taking the detour")
	_assert_true(" ".join(session.event_log).contains("队伍转入"), "V4-21 detour decision is logged")
	session.set_supplies(8)

	# Cave node 3: entrance encounter under the cave banner.
	dungeon.call("_on_route_card_pressed", 3)
	await process_frame
	_assert_eq(session.current_node, 3, "V4-21 click-to-advance reaches cave_gate")
	_assert_eq(StringName(str(session.pending_encounter_id)), &"goblin_patrol", "V4-21 cave_gate routes goblin_patrol")
	banner_path = str(banner.texture.resource_path) if banner.texture != null else ""
	_assert_true(banner_path.contains("bg_cave"), "R-04 cave branch banner shows bg_cave")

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


## V4-20: light-tier darkness vignette + torch halo wiring (soft load, linear filter).
func _test_lighting_live() -> void:
	var map_src := _read_text("res://scripts/ui/DungeonMap.gd")
	_assert_true(map_src.contains("res://assets/dungeon/lighting/"),
		"V4-20 DungeonMap references the lighting asset directory")
	_assert_true(map_src.contains("_refresh_lighting_overlay"),
		"V4-20 DungeonMap refreshes lighting overlays by tier")

	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var screens: Dictionary = main.get("screens")
	var dungeon: Control = screens[&"dungeon"]
	main.call("show_screen", &"dungeon")
	await process_frame
	await process_frame

	var vignette: TextureRect = dungeon.get("_vignette_rect")
	_assert_true(vignette != null, "V4-20 dungeon screen owns the darkness vignette")
	if vignette == null:
		main.queue_free()
		return
	_assert_eq(String(vignette.name), "DarknessVignette", "V4-20 vignette node named DarknessVignette")
	_assert_true(vignette.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR,
		"V4-20 vignette uses linear texture filtering")
	_assert_true(vignette.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"V4-20 vignette never blocks dungeon clicks")
	var d_rect: Rect2 = dungeon.get_global_rect()
	var v_rect: Rect2 = vignette.get_global_rect()
	_assert_true(v_rect.size.x >= d_rect.size.x - 2.0 and v_rect.size.y >= d_rect.size.y - 2.0,
		"V4-20 vignette covers the whole dungeon screen")

	var ls: LightSystem = session.light_system
	var prev_light := int(ls.light)
	var prev_supplies := int(ls.supplies)
	var prev_torch := bool(ls.torch_lit)

	# bright tier: vignette fully transparent.
	ls.light = 90
	ls.torch_lit = false
	dungeon.call("refresh")
	await process_frame
	_assert_true(absf(vignette.modulate.a - 0.0) < 0.01, "V4-20 bright tier keeps the vignette invisible")

	# dim tier: mid vignette.
	ls.light = 50
	dungeon.call("refresh")
	await process_frame
	_assert_true(absf(vignette.modulate.a - 0.32) < 0.01, "V4-20 dim tier dims the screen by 0.32")

	# dark tier + lit torch: strong vignette and the halo glows over the banner.
	ls.light = 20
	ls.torch_lit = true
	dungeon.call("refresh")
	await process_frame
	_assert_true(absf(vignette.modulate.a - 0.62) < 0.01, "V4-20 dark tier dims the screen by 0.62")
	var halo: TextureRect = dungeon.get("_torch_halo_rect")
	_assert_true(halo != null and halo.visible, "V4-20 torch halo glows in a lit dark corridor")
	if halo != null:
		_assert_true(halo.material != null and (halo.material as CanvasItemMaterial).blend_mode == CanvasItemMaterial.BLEND_MODE_ADD,
			"V4-20 torch halo uses additive blending")
		_assert_true(halo.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR,
			"V4-20 torch halo uses linear texture filtering")

	# bright tier hides the halo even when the torch is lit.
	ls.light = 90
	dungeon.call("refresh")
	await process_frame
	_assert_true(halo == null or not halo.visible, "V4-20 torch halo hides in bright corridors")

	ls.light = prev_light
	ls.supplies = prev_supplies
	ls.torch_lit = prev_torch
	dungeon.call("refresh")
	main.queue_free()
	await process_frame
