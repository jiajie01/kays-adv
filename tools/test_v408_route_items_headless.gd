extends SceneTree

## V4-08 self-test: multi-route dungeon templates, pre-boss restoration shrine,
## minimal consumables/relics, save sync and Meta/Cycle Local isolation.

var _passed: int = 0
var _failures: Array[String] = []
var _captured_shrine: Array[int] = []
var _captured_items: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_route_templates()
	_test_item_catalog()
	_test_shrine_resolver()
	_test_session_logic()
	_test_save_sync()
	_test_v416_market_compat()
	await _test_live_ui()
	print("=== V4-08 Route & Pre-Boss Recovery Self-Test Summary ===")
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


func _on_shrine(heal_pct: int) -> void:
	_captured_shrine.append(heal_pct)


func _on_item(item_id: StringName, item_name: String) -> void:
	_captured_items.append("%s:%s" % [str(item_id), item_name])


func _test_route_templates() -> void:
	_assert_eq(RouteTemplates.ROUTE_ORDER.size(), 4, "V4-08 four route templates defined (V4-13 adds intercity)")
	for rid in [&"standard_patrol", &"ruin_survey", &"abyss_ascent"]:
		_assert_eq(RouteTemplates.validate(rid), &"", "V4-08 route %s validates" % str(rid))
		var nodes := RouteTemplates.nodes_for(rid)
		_assert_eq(nodes.size(), 7, "V4-08 route %s has 7 nodes" % str(rid))
		_assert_eq(StringName(str(nodes[RouteTemplates.SHRINE_NODE_INDEX]["kind"])), &"shrine",
			"V4-08 route %s has pre-boss shrine at index 4" % str(rid))
		_assert_eq(StringName(str(nodes[RouteTemplates.BOSS_NODE_INDEX]["kind"])), &"boss",
			"V4-08 route %s places boss immediately after shrine" % str(rid))
		_assert_eq(StringName(str(nodes[RouteTemplates.EXIT_NODE_INDEX]["kind"])), &"exit",
			"V4-08 route %s ends with exit" % str(rid))
		_assert_true(not str(RouteTemplates.get_template(rid).get("name", "")).is_empty(),
			"V4-08 route %s has display name" % str(rid))
		_assert_eq(StringName(str(nodes[1]["kind"])), &"camp", "V4-08 route %s keeps camp node" % str(rid))
	var copy_nodes := RouteTemplates.nodes_for(&"standard_patrol")
	copy_nodes[0]["label"] = "MUTATED"
	_assert_eq(StringName(str(RouteTemplates.nodes_for(&"standard_patrol")[0]["label"])), &"走廊·遭遇",
		"V4-08 nodes_for returns deep copy")
	_assert_eq(RouteTemplates.validate(&"unknown_route"), &"unknown_route", "V4-08 rejects unknown route")
	_assert_eq(RouteTemplates.nodes_for(&"unknown_route").size(), 0, "V4-08 unknown route yields no nodes")
	_assert_true(RouteTemplates.get_template(&"unknown_route").is_empty(), "V4-08 unknown template is empty")

	_assert_eq(StringName(str(RouteTemplates.nodes_for(&"standard_patrol")[2].get("encounter_id", ""))), &"shield_outpost",
		"V4-08 standard patrol keeps shield_outpost")
	_assert_eq(StringName(str(RouteTemplates.nodes_for(&"ruin_survey")[2].get("encounter_id", ""))), &"crag_skirmishers",
		"V4-08 ruin survey routes to crag_skirmishers")
	_assert_eq(StringName(str(RouteTemplates.nodes_for(&"abyss_ascent")[0].get("encounter_id", ""))), &"abyss_cult",
		"V4-08 abyss ascent opens with abyss_cult")
	_assert_eq(StringName(str(RouteTemplates.nodes_for(&"abyss_ascent")[3].get("item_id", ""))), &"abyss_amulet",
		"V4-08 abyss ascent treasure holds abyss_amulet relic")

	var st := CycleStateData.new()
	_assert_eq(RouteTemplates.select_for_state(st), &"standard_patrol", "V4-08 default quest selects standard patrol")
	st.quest_states["survey_ruins"] = {"status": "active", "days_left": 5}
	_assert_eq(RouteTemplates.select_for_state(st), &"ruin_survey", "V4-08 survey quest selects ruin survey")
	st.quest_states["crisis_village_siege"] = {"status": "active", "days_left": 4}
	_assert_eq(RouteTemplates.select_for_state(st), &"abyss_ascent", "V4-08 crisis overrides to abyss ascent")
	st.quest_states["main_warden_showdown"] = {"status": "active", "days_left": 5}
	_assert_eq(RouteTemplates.select_for_state(st), &"abyss_ascent", "V4-08 final quest selects abyss ascent")


func _test_item_catalog() -> void:
	_assert_eq(ItemCatalog.ITEM_ORDER.size(), 3, "V4-08 catalog has 3 items")
	for iid in ItemCatalog.ITEM_ORDER:
		_assert_true(ItemCatalog.is_valid_item(iid), "V4-08 item %s valid" % str(iid))
		_assert_false(str(ItemCatalog.item_name(iid)).is_empty(), "V4-08 item %s has name" % str(iid))
	_assert_false(ItemCatalog.is_valid_item(&"nonexistent_item"), "V4-08 unknown item rejected")
	_assert_true(ItemCatalog.is_consumable(&"healing_draught"), "V4-08 healing draught is consumable")
	_assert_true(ItemCatalog.is_consumable(&"calm_incense"), "V4-08 calm incense is consumable")
	_assert_true(ItemCatalog.is_relic(&"abyss_amulet"), "V4-08 abyss amulet is relic")
	_assert_false(ItemCatalog.is_relic(&"healing_draught"), "V4-08 healing draught is not relic")
	_assert_false(ItemCatalog.is_consumable(&"abyss_amulet"), "V4-08 relic is not consumable")

	var st := CycleStateData.new()
	_assert_true(is_equal_approx(float(ItemCatalog.shrine_bonuses(st)["shrine_heal_bonus"]), 0.0),
		"V4-08 no shrine bonus without relic")
	st.carried_item_ids.append(&"abyss_amulet")
	_assert_true(is_equal_approx(float(ItemCatalog.shrine_bonuses(st)["shrine_heal_bonus"]), 0.10),
		"V4-08 abyss amulet grants +10% shrine heal")

	var roster: Array[Dictionary] = [
		{"id": &"hero_1", "hp": 10, "max_hp": 44, "stress": 70},
		{"id": &"hero_2", "hp": 0, "max_hp": 40, "stress": 15},
	]
	var heal := ItemCatalog.apply_consumable(&"healing_draught", roster)
	_assert_true(bool(heal["ok"]), "V4-08 healing draught applies")
	_assert_eq(int(roster[0]["hp"]), 23, "V4-08 healing draught heals 30% of 44 -> +13")
	_assert_eq(int(roster[1]["hp"]), 12, "V4-08 healing draught revives downed hero to 30% of 40")
	_assert_eq(int(roster[0]["stress"]), 70, "V4-08 healing draught does not relieve stress")
	var incense := ItemCatalog.apply_consumable(&"calm_incense", roster)
	_assert_true(bool(incense["ok"]), "V4-08 calm incense applies")
	_assert_eq(int(roster[0]["stress"]), 45, "V4-08 calm incense relieves 25 stress")
	_assert_eq(int(roster[1]["stress"]), 0, "V4-08 calm incense clamps stress at zero")
	var before_hp := int(roster[0]["hp"])
	var relic_use := ItemCatalog.apply_consumable(&"abyss_amulet", roster)
	_assert_false(bool(relic_use["ok"]), "V4-08 relic cannot be used as consumable")
	_assert_eq(int(roster[0]["hp"]), before_hp, "V4-08 rejected relic does not mutate roster")
	var invalid_use := ItemCatalog.apply_consumable(&"unknown", roster)
	_assert_false(bool(invalid_use["ok"]), "V4-08 unknown item rejected by apply_consumable")


func _test_shrine_resolver() -> void:
	var resolver := CampResolver.new()
	_assert_true(CampResolver.can_use_shrine(&"shrine"), "V4-08 shrine recognized")
	_assert_false(CampResolver.can_use_shrine(&"camp"), "V4-08 camp is not shrine")
	_assert_false(resolver.can_camp(&"shrine"), "V4-08 shrine is not supply camp")

	var roster: Array[Dictionary] = [
		{"id": &"hero_1", "hp": 10, "max_hp": 44, "stress": 70},
		{"id": &"hero_2", "hp": 0, "max_hp": 40, "stress": 15, "tide_weak_rounds": 2, "tide_apology_state": true},
	]
	var res := CampResolver.resolve_pre_boss_recovery(roster)
	_assert_true(bool(res["ok"]), "V4-08 pre-boss recovery succeeds without supplies")
	_assert_true(is_equal_approx(float(res["heal_ratio"]), CampResolver.PRE_BOSS_HEAL_RATIO),
		"V4-08 shrine reports 30% heal ratio")
	_assert_eq(int(roster[0]["hp"]), 23, "V4-08 shrine heals 30% of 44 -> +13")
	_assert_eq(int(roster[1]["hp"]), 12, "V4-08 shrine revives downed hero to 30% of 40")
	_assert_eq(int(roster[0]["stress"]), 50, "V4-08 shrine relieves 20 stress")
	_assert_eq(int(roster[1]["tide_weak_rounds"]), 0, "V4-08 shrine clears tide weak state")
	_assert_false(bool(roster[1]["tide_apology_state"]), "V4-08 shrine clears apology state")
	var relic_roster: Array[Dictionary] = [{"id": &"hero_1", "hp": 0, "max_hp": 40, "stress": 30}]
	var relic_res := CampResolver.resolve_pre_boss_recovery(relic_roster, {"shrine_heal_bonus": 0.10})
	_assert_true(is_equal_approx(float(relic_res["heal_ratio"]), 0.40), "V4-08 relic shrine bonus raises ratio to 40%")
	_assert_eq(int(relic_roster[0]["hp"]), 16, "V4-08 relic shrine revives to 40% of 40")


func _test_session_logic() -> void:
	var session := GameSession.new()
	_assert_eq(session.route_id, &"standard_patrol", "V4-08 fresh session starts on standard patrol")
	_assert_eq(session.dungeon_nodes.size(), 7, "V4-08 fresh session has 7 route nodes")
	_assert_eq(StringName(str(session.dungeon_nodes[4]["kind"])), &"shrine", "V4-08 fresh session has shrine before boss")
	var st := CycleStateData.new()
	st.cycle_number = 1
	session.select_route(st, true)
	_assert_eq(session.route_id, &"standard_patrol", "V4-08 baseline quests keep standard patrol")

	st.quest_states["survey_ruins"] = {"status": "active", "days_left": 5}
	session.select_route(st, true)
	_assert_eq(session.route_id, &"ruin_survey", "V4-08 session selects survey route for survey quest")
	session.expedition_active = true
	session.current_node = 2
	_assert_false(session.set_route(&"abyss_ascent"), "V4-08 route change blocked mid-expedition")
	session.expedition_active = false
	session.current_node = -1
	_assert_true(session.set_route(&"abyss_ascent"), "V4-08 route change allowed outside expedition")
	_assert_eq(session.current_node, -1, "V4-08 route change resets node cursor")
	_assert_false(session.set_route(&"bad_route"), "V4-08 invalid route rejected")

	session.set_route(&"standard_patrol", true)
	session.roster[0]["hp"] = 5
	session.roster[0]["stress"] = 60
	var shrine := session.claim_shrine_recovery(st)
	_assert_true(bool(shrine["ok"]), "V4-08 shrine claim succeeds")
	_assert_eq(int(session.roster[0]["hp"]), 18, "V4-08 claim_shrine_recovery heals 30% of 46")
	_assert_eq(int(session.roster[0]["stress"]), 40, "V4-08 claim_shrine_recovery relieves 20 stress")
	_assert_false(session.can_claim_shrine(1), "V4-08 shrine marked claimed for cycle 1")
	assert_shrine_repeat(session, st)

	st.cycle_number = 2
	_assert_true(session.can_claim_shrine(2), "V4-08 shrine resets on new cycle")
	var shrine2 := session.claim_shrine_recovery(st)
	_assert_true(bool(shrine2["ok"]), "V4-08 shrine claim allowed on cycle 2")

	var item1 := session.claim_node_item(&"calm_incense", 3, 2, st)
	_assert_true(bool(item1["ok"]), "V4-08 consumable claim succeeds")
	_assert_eq(session.inventory_ids, [&"calm_incense"] as Array[StringName], "V4-08 consumable stored in session inventory")
	var item1_repeat := session.claim_node_item(&"calm_incense", 3, 2, st)
	_assert_false(bool(item1_repeat["ok"]), "V4-08 item node cannot be farmed twice in same cycle")
	_assert_eq(session.inventory_ids.size(), 1, "V4-08 repeat item claim does not duplicate inventory")

	var relic_res := session.claim_node_item(&"abyss_amulet", 4, 2, st)
	_assert_true(bool(relic_res["ok"]), "V4-08 relic claim succeeds")
	_assert_true(st.carried_item_ids.has(&"abyss_amulet"), "V4-08 relic stored in Meta carried_item_ids")
	var relic_repeat := session.claim_node_item(&"abyss_amulet", 3, 2, st)
	_assert_eq(StringName(str(relic_repeat["reason"])), &"already_claimed", "V4-08 relic node guarded by cycle claim")
	var invalid_item := session.claim_node_item(&"unknown", 3, 2, st)
	_assert_eq(StringName(str(invalid_item["reason"])), &"invalid_item", "V4-08 unknown item claim rejected")

	session.roster[0]["stress"] = 80
	var use := session.use_consumable(&"calm_incense")
	_assert_true(bool(use["ok"]), "V4-08 consumable use succeeds")
	_assert_eq(int(session.roster[0]["stress"]), 55, "V4-08 calm incense relieves 25 stress in live roster")
	_assert_eq(session.inventory_ids.size(), 0, "V4-08 used consumable removed from inventory")
	_assert_false(bool(session.use_consumable(&"calm_incense")["ok"]), "V4-08 using empty consumable fails")
	_assert_false(bool(session.use_consumable(&"abyss_amulet")["ok"]), "V4-08 relic cannot be consumed from inventory")
	st.cycle_number = 3
	var next_cycle_item := session.claim_node_item(&"healing_draught", 3, 3, st)
	_assert_true(bool(next_cycle_item["ok"]), "V4-08 item node refreshes on new cycle")


func assert_shrine_repeat(session: GameSession, st: CycleStateData) -> void:
	var hp_before := int(session.roster[0]["hp"])
	var repeat := session.claim_shrine_recovery(st)
	_assert_eq(StringName(str(repeat["reason"])), &"already_claimed", "V4-08 shrine cannot be farmed twice in one cycle")
	_assert_eq(int(session.roster[0]["hp"]), hp_before, "V4-08 repeated shrine does not change HP")


func _test_save_sync() -> void:
	var sm := root.get_node_or_null("SaveManager")
	var gs := root.get_node_or_null("GameState")
	var cm := root.get_node_or_null("CycleManager")
	_assert_true(sm != null and gs != null and cm != null, "V4-08 autoloads exist")
	if sm == null or gs == null or cm == null:
		return
	var session := GameSession.new()
	var st: CycleStateData = gs.call("get_cycle_state")
	var saved_items := st.carried_item_ids.duplicate()
	var saved_cycle := st.cycle_number
	st.cycle_number = 1
	session.set_route(&"ruin_survey", true)
	session.inventory_ids = [&"healing_draught", &"calm_incense"] as Array[StringName]
	session.claimed_shrines[session.shrine_key()] = true
	session.shrine_cycle_number = 1
	st.carried_item_ids = [&"abyss_amulet"] as Array[StringName]
	_assert_eq(sm.call("validate_state", st), &"", "V4-08 legacy + relic carried_item_ids pass validation")

	var snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_eq(str(snap.get("route_id", "")), "ruin_survey", "V4-08 sidecar captures route_id")
	_assert_eq(snap.get("inventory_ids", []), ["healing_draught", "calm_incense"], "V4-08 sidecar captures inventory_ids")
	_assert_true((snap.get("claimed_shrines") as Dictionary).has("ruin_survey:4"),
		"V4-08 sidecar captures claimed_shrines")
	_assert_eq(int(snap.get("shrine_cycle_number", 0)), 1, "V4-08 sidecar captures shrine_cycle_number")

	var restored := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", restored, snap)), "V4-08 apply_session_snapshot succeeds")
	_assert_eq(restored.route_id, &"ruin_survey", "V4-08 sidecar restores route_id")
	_assert_eq(restored.dungeon_nodes.size(), 7, "V4-08 sidecar rebuilds route nodes")
	_assert_eq(restored.inventory_ids, [&"healing_draught", &"calm_incense"] as Array[StringName],
		"V4-08 sidecar restores inventory_ids")
	_assert_false(restored.can_claim_shrine(1), "V4-08 sidecar restores shrine claim guard")
	_assert_true(restored.can_claim_shrine(2), "V4-08 shrine claim guard is cycle local")
	_assert_eq(sm.call("validate_state", st), &"", "V4-08 state remains valid with relic")

	var next_state: CycleStateData = cm.call("start_next_cycle")
	_assert_true(next_state != null, "V4-08 next cycle created")
	if next_state != null:
		_assert_true(next_state.carried_item_ids.has(&"abyss_amulet"),
			"V4-08 relic persists in Meta across cycles")
	st.carried_item_ids = saved_items
	st.cycle_number = saved_cycle
	gs.call("set_cycle_state", st)


func _test_live_ui() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var screens: Dictionary = main.get("screens")
	var dungeon: Control = screens[&"dungeon"]
	var town: Control = screens[&"town"]
	var cycle: Control = screens[&"cycle"]
	_assert_true(session != null, "V4-08 live Main owns session")
	if session == null:
		return
	var bus: Node = root.get_node_or_null("EventBus")
	_assert_true(bus != null, "V4-08 EventBus exists")
	if bus == null:
		return
	bus.connect("shrine_restored", Callable(self, "_on_shrine"))
	bus.connect("item_used", Callable(self, "_on_item"))

	main.call("show_screen", &"dungeon")
	await process_frame
	_assert_eq(session.route_id, &"standard_patrol", "V4-08 live session starts with standard patrol")
	_assert_eq((dungeon.get("_route_box") as HBoxContainer).get_child_count(), 13,
		"V4-08 live route renders 7 cards with 6 connector links (V4-13)")
	_assert_eq((dungeon.get("_route_picker") as HBoxContainer).get_child_count(), 5,
		"V4-08 live route picker renders label + 4 route buttons (V4-13 adds the intercity line)")
	_assert_true(str((dungeon.get("_route_info_label") as Label).text).contains("标准巡逻线"),
		"V4-08 live route info shows active template")
	_assert_true((dungeon.get("_item_box") as HBoxContainer) != null, "V4-08 live dungeon renders item quick-use box")

	# Quest-driven route switching via TownHub.
	town.call("_on_accept_quest", &"bounty_goblin_chief")
	await process_frame
	_assert_eq(session.route_id, &"standard_patrol", "V4-08 bounty quest keeps standard patrol")
	town.call("_on_accept_quest", &"survey_ruins")
	await process_frame
	_assert_eq(session.route_id, &"ruin_survey", "V4-08 accepting survey quest switches route template")

	# Manual route picker.
	var picker: HBoxContainer = dungeon.get("_route_picker")
	var abyss_btn: Button = null
	for child in picker.get_children():
		if child is Button and str(child.text).contains("深渊突入"):
			abyss_btn = child
	_assert_true(abyss_btn != null, "V4-08 route picker exposes abyss ascent button")
	if abyss_btn != null:
		abyss_btn.emit_signal("pressed")
		await process_frame
		_assert_eq(session.route_id, &"abyss_ascent", "V4-08 manual route picker switches route")
		_assert_eq(StringName(str(session.dungeon_nodes[3].get("item_id", ""))), &"abyss_amulet",
			"V4-08 abyss ascent route carries relic treasure")
		var info := str((dungeon.get("_route_info_label") as Label).text)
		_assert_true(info.contains("深渊突入线"), "V4-08 route info refreshes after manual switch")

	# Treasure item claim + quick-use UI.
	session.set_route(&"standard_patrol", true)
	session.current_node = 2
	session.expedition_active = true
	session.roster[0]["stress"] = 60
	var gs_live: Node = root.get_node_or_null("GameState")
	var st: CycleStateData = gs_live.call("get_cycle_state")
	var gold_before := int(st.gold)
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), 3, "V4-08 stepping from node 3 reaches treasure node")
	_assert_eq(int(st.gold) - gold_before, GameSession.CHEST_GOLD, "V4-08 treasure still grants one-time gold")
	_assert_eq(session.inventory_ids, [&"calm_incense"] as Array[StringName],
		"V4-08 treasure grants calm_incense to Cycle Local inventory")
	var item_btn: Button = null
	var item_box: HBoxContainer = dungeon.get("_item_box")
	for child in item_box.get_children():
		if child is Button and str(child.text).contains("降压香"):
			item_btn = child
	_assert_true(item_btn != null, "V4-08 item quick-use button rendered")
	if item_btn != null:
		item_btn.emit_signal("pressed")
		await process_frame
		_assert_eq(int(session.roster[0]["stress"]), 35, "V4-08 quick-use incense relieves 25 stress")
		_assert_eq(session.inventory_ids.size(), 0, "V4-08 quick-use consumes item")
		_assert_eq(_captured_items, ["calm_incense:降压香"], "V4-08 item_used cue emitted")
		_assert_true(str(main.get("_event_banner").text).contains("使用道具"), "V4-08 item banner displayed")

	# Pre-boss restoration shrine on stepping into node 4.
	_captured_shrine.clear()
	session.roster[0]["hp"] = 4
	session.roster[0]["stress"] = 50
	var supplies_before := session.get_supplies()
	var day_before := int(st.current_day)
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), RouteTemplates.SHRINE_NODE_INDEX, "V4-08 step reaches pre-boss shrine")
	_assert_eq(int(session.get_supplies()), supplies_before, "V4-37 shrine step costs 0 supplies without torch and node toll is 0")
	_assert_eq(int(st.current_day), day_before + 1, "V4-08 shrine adds no extra day cost beyond the step")
	var live_max_hp := maxi(1, int(session.roster[0]["max_hp"]))
	var expected_shrine_hp := 4 + maxi(1, int(round(float(live_max_hp) * CampResolver.PRE_BOSS_HEAL_RATIO)))
	_assert_eq(int(session.roster[0]["hp"]), expected_shrine_hp,
		"V4-08 shrine heals 30%% of %d max HP on live roster" % live_max_hp)
	_assert_eq(int(session.roster[0]["stress"]), 30, "V4-08 shrine relieves 20 stress on live roster")
	_assert_eq(_captured_shrine, [30], "V4-08 shrine_restored cue emitted with heal percent")
	_assert_true(str(main.get("_event_banner").text).contains("战前恢复点"), "V4-08 shrine banner displayed")
	_assert_true(session.claimed_shrines.has(session.shrine_key()), "V4-08 shrine claim recorded")
	_assert_true(str(session.event_log.back()).contains("战前恢复点"), "V4-08 shrine logged in event log")

	# Stepping from shrine into boss node still arms the final encounter.
	dungeon.call("_on_advance")
	await process_frame
	_assert_eq(int(session.current_node), RouteTemplates.BOSS_NODE_INDEX, "V4-08 shrine leads directly into boss")
	_assert_eq(session.pending_boss_id, &"boss_abyss_warden", "V4-08 boss node arms final encounter")

	# CycleSummary shows relic Meta vs consumable Cycle Local.
	main.call("show_screen", &"cycle")
	await process_frame
	_assert_true(str((cycle.get("_meta_label") as Label).text).contains("遗物"),
		"V4-08 cycle summary shows Meta relics")
	_assert_true(str((cycle.get("_local_label") as Label).text).contains("消耗品"),
		"V4-08 cycle summary shows Cycle Local consumables")

	bus.disconnect("shrine_restored", Callable(self, "_on_shrine"))
	bus.disconnect("item_used", Callable(self, "_on_item"))
	main.queue_free()


func _test_v416_market_compat() -> void:
	_assert_eq(ItemCatalog.ITEMS.size(), 3, "V4-16 town market does not expand legacy ITEMS catalog")
	_assert_eq(ItemCatalog.ITEM_ORDER.size(), 3, "V4-16 town market does not expand ITEM_ORDER")
	_assert_false(ItemCatalog.is_valid_item(&"pack_rations"), "V4-16 market offer ids stay out of legacy is_valid_item")
	_assert_false(ItemCatalog.is_valid_item(&"banquet_service"), "V4-16 city_b banquet is not a legacy relic/consumable")
	var stock_a := ItemCatalog.market_stock_for(&"city_a")
	var stock_b := ItemCatalog.market_stock_for(&"city_b")
	_assert_true(stock_a.size() > 0 and stock_b.size() > 0, "V4-16 both towns expose market stock")
	stock_a[0]["price"] = -1
	_assert_true(int(ItemCatalog.market_stock_for(&"city_a")[0]["price"]) > 0,
		"V4-16 market_stock_for deep-copy isolation")
	_assert_eq(ItemCatalog.market_stock_for(&"unknown_town"), [] as Array[Dictionary],
		"V4-16 unknown town market stock is empty Array[Dictionary]")
