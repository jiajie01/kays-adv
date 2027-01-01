extends SceneTree

## V4-16 self-test: town-specific market stock, pure purchase/ledger rules,
## Cycle Local isolation, sidecar persistence and live TownHub market + town bg.

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_market_catalog()
	_test_city_a_purchases()
	_test_city_b_purchases()
	_test_rejections_are_atomic()
	_test_cycle_reset_and_persistence()
	await _test_live_town_hub()
	print("=== V4-16 Town Market & Town Backdrop Self-Test Summary ===")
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


func _test_market_catalog() -> void:
	_assert_eq(ItemCatalog.ITEM_ORDER.size(), 3, "V4-16 ITEM_ORDER still has 3 legacy items")
	_assert_eq(ItemCatalog.ITEMS.size(), 3, "V4-16 ITEMS still has 3 legacy items (market offers separated)")
	_assert_true(ItemCatalog.MARKET_STOCK.has(&"city_a") and ItemCatalog.MARKET_STOCK.has(&"city_b"),
		"V4-16 MARKET_STOCK registers both city_a and city_b")
	var a_stock := ItemCatalog.market_stock_for(&"city_a")
	var b_stock := ItemCatalog.market_stock_for(&"city_b")
	_assert_eq(a_stock.size(), 2, "V4-16 city_a has 2 basic quartermaster offers")
	_assert_eq(b_stock.size(), 4, "V4-16 city_b has 4 merchant town offers")
	_assert_eq(ItemCatalog.market_stock_for(&"unknown_town").size(), 0, "V4-16 unknown town returns empty stock")

	var a_ids: Array[StringName] = []
	for o in a_stock:
		a_ids.append(StringName(str(o["id"])))
	for o in b_stock:
		_assert_false(a_ids.has(StringName(str(o["id"]))), "V4-16 city_a and city_b offer ids are disjoint")

	var rations_a := ItemCatalog.market_item_def(&"pack_rations")
	var rations_b := ItemCatalog.market_item_def(&"merchant_rations")
	_assert_eq(int(rations_a.get("price", 0)), 20, "V4-16 city_a rations cost 20 gold")
	_assert_eq(int(rations_a.get("supplies_bonus", 0)), 2, "V4-16 city_a rations give +2 supplies")
	_assert_eq(int(rations_b.get("price", 0)), 30, "V4-16 city_b rations cost 30 gold")
	_assert_eq(int(rations_b.get("supplies_bonus", 0)), 4, "V4-16 city_b rations give +4 supplies")
	_assert_true(int(rations_a["price"]) < int(rations_b["price"]), "V4-16 city_a supply pack is cheaper in gold")
	_assert_true(str(ItemCatalog.market_item_def(&"banquet_service").get("name", "")).contains("宴会"),
		"V4-16 banquet_service is the exclusive city_b feast")
	_assert_true(ItemCatalog.market_item_def(&"nonexistent_offer").is_empty(), "V4-16 unknown offer def is empty")

	a_stock[0]["price"] = 9999
	_assert_eq(int(ItemCatalog.market_stock_for(&"city_a")[0]["price"]), 20,
		"V4-16 market_stock_for returns deep-copied dictionaries")
	var def_copy := ItemCatalog.market_item_def(&"starlit_charm")
	def_copy["name"] = "MUTATED"
	_assert_eq(str(ItemCatalog.market_item_def(&"starlit_charm")["name"]), "星砂护符",
		"V4-16 market_item_def returns a defensive copy")


func _test_city_a_purchases() -> void:
	var session := GameSession.new()
	var st := CycleStateData.new()
	st.gold = 200
	var supplies0 := session.get_supplies()
	var r1 := ItemCatalog.buy_market_offer(&"pack_rations", &"city_a", session, st)
	_assert_true(bool(r1.get("ok", false)), "V4-16 city_a pack_rations purchase succeeds")
	_assert_eq(int(st.gold), 180, "V4-16 pack_rations deducts 20 gold")
	_assert_eq(session.get_supplies(), supplies0 + 2, "V4-16 pack_rations adds +2 supplies")
	_assert_eq(session.market_bought_count(&"pack_rations"), 1, "V4-16 ledger counts first pack_rations buy")
	_assert_true(ItemCatalog.buy_market_offer(&"pack_rations", &"city_a", session, st)["ok"],
		"V4-16 second pack_rations purchase succeeds")
	_assert_true(ItemCatalog.buy_market_offer(&"pack_rations", &"city_a", session, st)["ok"],
		"V4-16 third pack_rations purchase succeeds")
	_assert_eq(session.market_bought_count(&"pack_rations"), 3, "V4-16 ledger reaches limit 3")
	_assert_eq(session.get_supplies(), supplies0 + 6, "V4-16 three packs add +6 supplies")
	_assert_eq(int(st.gold), 140, "V4-16 three packs cost 60 gold total")
	var repeat := ItemCatalog.buy_market_offer(&"pack_rations", &"city_a", session, st)
	_assert_false(bool(repeat.get("ok", true)), "V4-16 fourth pack_rations blocked by per-cycle limit")
	_assert_eq(int(st.gold), 140, "V4-16 blocked limit purchase leaves gold unchanged")
	_assert_eq(session.get_supplies(), supplies0 + 6, "V4-16 blocked limit purchase leaves supplies unchanged")

	session.roster[0]["hp"] = int(session.roster[0]["max_hp"]) - 20
	var max_hp0 := int(session.roster[0]["max_hp"])
	var hp_before_bandage := int(session.roster[0]["hp"])
	var b1 := ItemCatalog.buy_market_offer(&"field_bandage", &"city_a", session, st)
	_assert_true(bool(b1.get("ok", false)), "V4-16 field_bandage purchase succeeds")
	var expected_heal := maxi(1, int(round(float(max_hp0) * 0.15)))
	_assert_eq(int(session.roster[0]["hp"]), mini(max_hp0, hp_before_bandage + expected_heal),
		"V4-16 field_bandage heals 15% of max HP")
	session.roster[0]["hp"] = max_hp0 - 1
	var b2 := ItemCatalog.buy_market_offer(&"field_bandage", &"city_a", session, st)
	_assert_true(bool(b2.get("ok", false)), "V4-16 second field_bandage succeeds")
	_assert_eq(int(session.roster[0]["hp"]), max_hp0, "V4-16 field_bandage HP clamps at max_hp")
	_assert_false(bool(ItemCatalog.buy_market_offer(&"field_bandage", &"city_a", session, st)["ok"]),
		"V4-16 third field_bandage blocked at limit 2")


func _test_city_b_purchases() -> void:
	var session := GameSession.new()
	session.current_town_id = &"city_b"
	var st := CycleStateData.new()
	st.gold = 1000
	var day0 := int(st.current_day)
	var flags0: Array = st.world_flags.duplicate()
	var relics0: Array = st.carried_item_ids.duplicate()

	var r := ItemCatalog.buy_market_offer(&"merchant_rations", &"city_b", session, st)
	_assert_true(bool(r.get("ok", false)), "V4-16 city_b merchant_rations succeeds")
	_assert_eq(int(st.gold), 970, "V4-16 merchant_rations costs 30 gold")
	_assert_eq(session.get_supplies(), GameSession.STARTING_SUPPLIES + 4, "V4-16 merchant_rations grants +4 supplies")
	_assert_true(bool(ItemCatalog.buy_market_offer(&"merchant_rations", &"city_b", session, st)["ok"]),
		"V4-16 second merchant_rations succeeds")
	_assert_false(bool(ItemCatalog.buy_market_offer(&"merchant_rations", &"city_b", session, st)["ok"]),
		"V4-16 merchant_rations capped at 2 per cycle")

	for u in session.roster:
		u["stress"] = 50
		u["hp"] = int(u["max_hp"]) - 30
	var hp0: int = int(session.roster[0]["hp"])
	var gold_pre_calm := int(st.gold)
	var calm := ItemCatalog.buy_market_offer(&"calm_draught_pack", &"city_b", session, st)
	_assert_true(bool(calm.get("ok", false)), "V4-16 calm_draught_pack succeeds")
	_assert_eq(int(st.gold), gold_pre_calm - 40, "V4-16 calm_draught_pack costs 40 gold")
	_assert_eq(int(session.roster[0]["stress"]), 20, "V4-16 calm_draught_pack relieves 30 stress (50 -> 20)")
	var max_hp0 := int(session.roster[0]["max_hp"])
	_assert_eq(int(session.roster[0]["hp"]), mini(max_hp0, hp0 + maxi(1, int(round(max_hp0 * 0.10)))),
		"V4-16 calm_draught_pack heals 10% max HP")
	session.roster[0]["stress"] = 12
	_assert_true(bool(ItemCatalog.buy_market_offer(&"calm_draught_pack", &"city_b", session, st)["ok"]),
		"V4-16 second calm_draught_pack succeeds")
	_assert_eq(int(session.roster[0]["stress"]), 0, "V4-16 stress relief clamps at 0")

	var feast_unit: Dictionary = session.roster[0]
	feast_unit["hp"] = 10
	feast_unit["stress"] = 60
	feast_unit["tide_weak_rounds"] = 2
	feast_unit["tide_apology_state"] = true
	feast_unit["tide_apology_reason"] = "test"
	var max_hp_feast := int(feast_unit["max_hp"])
	var gold_pre_feast := int(st.gold)
	var feast := ItemCatalog.buy_market_offer(&"banquet_service", &"city_b", session, st)
	_assert_true(bool(feast.get("ok", false)), "V4-16 banquet_service succeeds in city_b")
	_assert_eq(int(st.gold), gold_pre_feast - 60, "V4-16 banquet_service costs 60 gold")
	_assert_eq(int(feast_unit["hp"]), mini(max_hp_feast, 10 + maxi(1, int(round(max_hp_feast * 0.25)))),
		"V4-16 banquet_service heals 25% max HP")
	_assert_eq(int(feast_unit["stress"]), 40, "V4-16 banquet_service relieves 20 stress (60 -> 40)")
	_assert_eq(int(feast_unit["tide_weak_rounds"]), 0, "V4-16 banquet_service clears tide weak rounds")
	_assert_false(bool(feast_unit["tide_apology_state"]), "V4-16 banquet_service clears tide apology flag")
	_assert_false(feast_unit.has("tide_apology_reason"), "V4-16 banquet_service erases apology reason")
	_assert_false(bool(ItemCatalog.buy_market_offer(&"banquet_service", &"city_b", session, st)["ok"]),
		"V4-16 banquet_service capped at 1 per cycle")

	feast_unit["hp"] = 5
	var hp_pre_charm := int(feast_unit["hp"])
	var gold_pre_charm := int(st.gold)
	var charm := ItemCatalog.buy_market_offer(&"starlit_charm", &"city_b", session, st)
	_assert_true(bool(charm.get("ok", false)), "V4-16 starlit_charm service succeeds")
	_assert_eq(int(st.gold), gold_pre_charm - 120, "V4-16 starlit_charm costs 120 gold")
	_assert_eq(int(feast_unit["hp"]), mini(max_hp_feast, hp_pre_charm + maxi(1, int(round(max_hp_feast * 0.30)))),
		"V4-16 starlit_charm heals 30% max HP on purchase")
	_assert_false(bool(ItemCatalog.buy_market_offer(&"starlit_charm", &"city_b", session, st)["ok"]),
		"V4-16 starlit_charm capped at 1 per cycle")
	_assert_eq(st.carried_item_ids, relics0, "V4-16 starlit_charm never mutates Meta carried_item_ids")
	_assert_eq(session.inventory_ids.size(), 0, "V4-16 market purchases do not touch dungeon consumable inventory")
	_assert_eq(int(st.current_day), day0, "V4-16 market purchases never advance days")
	_assert_eq(st.world_flags, flags0, "V4-16 market purchases do not pollute Meta world_flags")


func _test_rejections_are_atomic() -> void:
	var session := GameSession.new()
	var st := CycleStateData.new()
	st.gold = 200

	var cross_offer := ItemCatalog.buy_market_offer(&"merchant_rations", &"city_a", session, st)
	_assert_false(bool(cross_offer.get("ok", true)), "V4-16 city_b offer rejected at city_a expected_town")
	var wrong_town := ItemCatalog.buy_market_offer(&"pack_rations", &"city_b", session, st)
	_assert_false(bool(wrong_town.get("ok", true)), "V4-16 pack_rations rejected when expected_town != current_town_id")

	session.current_town_id = &"city_b"
	var wrong_stock := ItemCatalog.buy_market_offer(&"pack_rations", &"city_b", session, st)
	_assert_false(bool(wrong_stock.get("ok", true)), "V4-16 city_a offer rejected from city_b stock even when stationed at city_b")

	var null_state := ItemCatalog.buy_market_offer(&"pack_rations", &"city_b", session, null)
	_assert_false(bool(null_state.get("ok", true)), "V4-16 null CycleStateData rejected")
	var unknown := ItemCatalog.buy_market_offer(&"ghost_offer", &"city_b", session, st)
	_assert_false(bool(unknown.get("ok", true)), "V4-16 unknown offer rejected")

	var poor_st := CycleStateData.new()
	poor_st.gold = 19
	session.current_town_id = &"city_a"
	var gold0 := int(poor_st.gold)
	var supplies0 := session.get_supplies()
	var hp0 := int(session.roster[0]["hp"])
	var poor := ItemCatalog.buy_market_offer(&"pack_rations", &"city_a", session, poor_st)
	_assert_false(bool(poor.get("ok", true)), "V4-16 insufficient gold rejected (19 < 20)")
	_assert_eq(int(poor_st.gold), gold0, "V4-16 insufficient gold leaves gold untouched")
	_assert_eq(session.get_supplies(), supplies0, "V4-16 insufficient gold leaves supplies untouched")
	_assert_eq(int(session.roster[0]["hp"]), hp0, "V4-16 insufficient gold leaves HP untouched")
	_assert_eq(session.market_bought_count(&"pack_rations"), 0, "V4-16 failed buys never write ledger counts")

	poor_st.gold = 20
	_assert_true(bool(ItemCatalog.buy_market_offer(&"pack_rations", &"city_a", session, poor_st)["ok"]),
		"V4-16 exact-gold purchase (20 == 20) succeeds")
	_assert_eq(int(poor_st.gold), 0, "V4-16 exact-gold purchase reduces gold to 0")


func _test_cycle_reset_and_persistence() -> void:
	var session := GameSession.new()
	var st := CycleStateData.new()
	st.gold = 300
	session.market_purchases["pack_rations"] = 2
	session.market_purchases["field_bandage"] = 1
	session.current_town_id = &"city_b"

	var sm: Node = root.get_node_or_null("SaveManager")
	_assert_true(sm != null, "V4-16 SaveManager autoload present")
	if sm == null:
		return
	var snap: Dictionary = sm.call("capture_session_snapshot", session)
	_assert_true(snap.has("market_purchases"), "V4-16 sidecar snapshot includes market_purchases")
	_assert_true(snap.has("current_route_id") and snap.has("current_node_id") and snap.has("current_town_id"),
		"V4-16 overnight route/node/town sidecar fields remain intact")
	_assert_eq(str(snap.get("current_town_id", "")), "city_b", "V4-16 sidecar keeps current_town_id city_b")

	var parsed = JSON.parse_string(JSON.stringify(snap))
	_assert_true(parsed is Dictionary, "V4-16 sidecar serializes and parses as JSON Dictionary")
	var restored := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", restored, parsed)), "V4-16 JSON sidecar applies cleanly")
	_assert_eq(restored.market_bought_count(&"pack_rations"), 2, "V4-16 JSON round-trip restores pack_rations count 2")
	_assert_eq(restored.market_bought_count(&"field_bandage"), 1, "V4-16 JSON round-trip restores field_bandage count 1")
	_assert_eq(StringName(str(restored.current_town_id)), &"city_b", "V4-16 JSON round-trip restores city_b town")

	var legacy: Dictionary = (parsed as Dictionary).duplicate(true)
	legacy.erase("market_purchases")
	var legacy_target := GameSession.new()
	legacy_target.market_purchases["pack_rations"] = 3
	_assert_true(bool(sm.call("apply_session_snapshot", legacy_target, legacy)), "V4-16 legacy sidecar without market_purchases applies")
	_assert_eq(legacy_target.market_purchases.size(), 0, "V4-16 legacy sidecar resets ledger to {} (no stale counts)")

	var bad_type: Dictionary = (parsed as Dictionary).duplicate(true)
	bad_type["market_purchases"] = "corrupt_string"
	var bad_type_target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", bad_type_target, bad_type)), "V4-16 non-Dictionary market_purchases tolerated")
	_assert_eq(bad_type_target.market_purchases.size(), 0, "V4-16 non-Dictionary market_purchases falls back to {}")

	var bad_vals: Dictionary = (parsed as Dictionary).duplicate(true)
	bad_vals["market_purchases"] = {"good": 2, "negative": -4, "str_bad": "abc", "float_val": 3.0}
	var bad_vals_target := GameSession.new()
	_assert_true(bool(sm.call("apply_session_snapshot", bad_vals_target, bad_vals)), "V4-16 mixed ledger values apply")
	_assert_eq(bad_vals_target.market_bought_count(&"good"), 2, "V4-16 valid positive count kept")
	_assert_eq(int(bad_vals_target.market_purchases.get("negative", -1)), 0, "V4-16 negative count clamped to non-negative")
	_assert_false(bad_vals_target.market_purchases.has("str_bad"), "V4-16 non-numeric ledger value filtered out")
	_assert_eq(int(bad_vals_target.market_purchases.get("float_val", 0)), 3, "V4-16 JSON float count normalized to int")

	session.market_purchases["pack_rations"] = 2
	session.reset_economy_for_cycle(4)
	_assert_eq(session.market_purchases.size(), 0, "V4-16 reset_economy_for_cycle clears market_purchases")
	_assert_eq(session.market_bought_count(&"pack_rations"), 0, "V4-16 new cycle market_bought_count resets to 0")
	_assert_eq(StringName(str(session.current_town_id)), &"city_a", "V4-16 new cycle resets stationed town to city_a")


func _find_offer_button(town: Control, offer_id: String) -> Button:
	var box := town.get("_market_box") as Node
	if box == null:
		return null
	for child in box.get_children():
		if child is Button and str((child as Button).get_meta("offer_id", "")) == offer_id:
			return child as Button
	return null


func _box_texts(box: Node) -> String:
	var parts: Array[String] = []
	for child in box.get_children():
		if child is Label:
			parts.append(str((child as Label).text))
		elif child is Button:
			parts.append(str((child as Button).text))
	return "|".join(parts)


func _check_town_bounds(town: Control, label: String) -> void:
	var rect := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var over: Array[String] = []
	var stack: Array[Node] = [town]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control and (n as Control).visible:
			var c := n as Control
			if c is Button or c is Label:
				var r := c.get_global_rect()
				if r.size.x > 0.0 and r.size.y > 0.0 and not rect.encloses(r):
					over.append("%s '%s' %s" % [c.get_class(), str(c.get("text")), str(r)])
			stack.append_array(n.get_children())
	_assert_true(over.is_empty(), "V4-16 TownHub bounds within 1280x720 (%s): %s" % [label, ", ".join(over)])


func _test_live_town_hub() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	_assert_true(gs != null, "V4-16 GameState autoload present")
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"town")
	await process_frame
	var session: GameSession = main.get("session")
	var town: Control = (main.get("screens") as Dictionary)[&"town"]
	var st: CycleStateData = gs.call("get_cycle_state")
	st.gold = 500
	session.current_town_id = &"city_a"
	session.set_supplies(6)
	town.call("refresh")
	await process_frame

	var mbox := town.get("_market_box") as HBoxContainer
	var map_bg := (town.get("_town_map") as Node).find_child("MapBackground", true, false) as TextureRect
	_assert_true(mbox != null, "V4-16 TownHub exposes independent _market_box HBoxContainer")
	_assert_true(map_bg != null, "V4-16 the town map backdrop follows the stationed city")
	if mbox == null or map_bg == null:
		main.queue_free()
		return
	_assert_eq(town.get("_quest_box").get_child_count(), 10, "V4-16 _quest_box still renders 10 quest rows")
	_assert_true((town.get("_quest_box") as Node).get_child(0).get_child(0) is Label,
		"V4-16 _quest_box row child 0 remains the quest Label")
	_assert_eq(town.get("_facility_box").get_child_count(), 3, "V4-16 _facility_box still has exactly 3 facility rows")

	var tex_a := map_bg.texture
	_assert_true(tex_a != null and tex_a.resource_path.ends_with("town_a_map.png"),
		"V4-16 city_a map backdrop loads town_a_map.png")
	_assert_true(str((town.get("_market_title_label") as Label).text).contains("基础整备所"),
		"V4-16 city_a market title shows 基础整备所")
	_assert_true(_box_texts(mbox).contains("便携干粮"), "V4-16 city_a market strip shows 便携干粮")
	_assert_false(_box_texts(mbox).contains("城邦宴会"), "V4-16 city_a market strip hides city_b banquet")
	var city_a_texts := _box_texts(mbox)

	var pack_btn := _find_offer_button(town, "pack_rations")
	_assert_true(pack_btn != null and not pack_btn.disabled, "V4-16 city_a pack_rations button enabled with gold")
	if pack_btn != null:
		pack_btn.pressed.emit()
		await process_frame
		_assert_eq(int(st.gold), 480, "V4-16 TownHub buy button deducts 20 gold via callback")
		_assert_eq(session.get_supplies(), 8, "V4-16 TownHub buy button adds +2 supplies")
		_assert_eq(session.market_bought_count(&"pack_rations"), 1, "V4-16 TownHub buy updates purchase count")
		_assert_true(str(session.event_log.back()).contains("便携干粮"), "V4-16 TownHub purchase writes event log")
		_assert_true(str((town.get("_log_label") as Label).text).contains("市集购买"), "V4-16 TownHub log label refreshes after buy")

	st.gold = 0
	town.call("refresh")
	pack_btn = _find_offer_button(town, "pack_rations")
	var bandage_btn := _find_offer_button(town, "field_bandage")
	_assert_true(pack_btn != null and pack_btn.disabled, "V4-16 TownHub disables offer button when gold insufficient")
	_assert_true(bandage_btn != null and bandage_btn.disabled, "V4-16 TownHub disables all offers at 0 gold")
	st.gold = 500
	town.call("refresh")
	_assert_false(_find_offer_button(town, "pack_rations").disabled, "V4-16 TownHub re-enables offer button once gold restored")

	# Reach limit 3 through repeated real button presses (re-fetch after each rebuild).
	for i in range(2):
		var b := _find_offer_button(town, "pack_rations")
		if b != null:
			b.pressed.emit()
			await process_frame
	_assert_eq(session.market_bought_count(&"pack_rations"), 3, "V4-16 TownHub limit counter reaches 3")
	_assert_true(_find_offer_button(town, "pack_rations").disabled,
		"V4-16 TownHub disables pack_rations button at per-cycle limit")
	_assert_false(_find_offer_button(town, "field_bandage").disabled,
		"V4-16 other offer button stays enabled when one hits limit")
	_check_town_bounds(town, "city_a after purchases")

	session.current_town_id = &"city_b"
	st.gold = 500
	town.call("refresh")
	await process_frame
	var tex_b := map_bg.texture
	_assert_true(tex_b != null and tex_b.resource_path.ends_with("town_b_map.png"),
		"V4-16 city_b map backdrop switches to town_b_map.png")
	_assert_true(tex_b != tex_a, "V4-16 map backdrop texture instance changes across towns")
	_assert_true(str((town.get("_market_title_label") as Label).text).contains("灰岩城·商旅市集"),
		"V4-16 city_b market title shows 灰岩城·商旅市集")
	var city_b_texts := _box_texts(mbox)
	_assert_true(city_b_texts != city_a_texts, "V4-16 _market_box texts differ between city_a and city_b")
	_assert_true(city_b_texts.contains("商队口粮") and city_b_texts.contains("清心薰香") and city_b_texts.contains("城邦宴会"),
		"V4-16 city_b market strip lists merchant rations, incense and banquet")
	_assert_true(_find_offer_button(town, "pack_rations") == null, "V4-16 city_a pack_rations button not shown in city_b")

	var feast_btn := _find_offer_button(town, "banquet_service")
	_assert_true(feast_btn != null and not feast_btn.disabled, "V4-16 city_b banquet_service button rendered enabled")
	session.roster[0]["tide_weak_rounds"] = 2
	session.roster[0]["hp"] = 10
	var gold_pre_feast := int(st.gold)
	if feast_btn != null:
		feast_btn.pressed.emit()
		await process_frame
	_assert_eq(int(st.gold), gold_pre_feast - 60, "V4-16 city_b banquet button callback deducts 60 gold")
	_assert_eq(int(session.roster[0]["tide_weak_rounds"]), 0, "V4-16 city_b banquet callback clears weak state")
	_assert_true(_find_offer_button(town, "banquet_service").disabled, "V4-16 banquet button disabled after limit-1 buy")
	_check_town_bounds(town, "city_b after purchases")
	var portraits := town.find_child("TownPortraitRow", true, false) as Control
	_assert_true(portraits != null and portraits.get_global_rect().position.x > 900.0,
		"V4-16 town portraits stay in the top-right nav corner unobstructed")

	main.queue_free()
	await process_frame
