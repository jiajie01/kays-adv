extends SceneTree

## V4-24 self-test: TownHub map rebuild — map backdrop + 6 building anchors,
## hover/click wiring, walking leader (PixelUnitSprite run row + contact shadow),
## per-building side panels, badges, slim header sound merge and placeholder
## art accounting. No changes to scripts/combat/ math or save isolation.

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_building_defs()
	_test_asset_contract()
	await _test_live_town_map()
	print("=== V4-24 Town Map Self-Test Summary ===")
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


func _test_building_defs() -> void:
	var ids: Array[StringName] = []
	for def in TownMap.BUILDINGS:
		ids.append(def["id"])
		_assert_true(def.has("label") and str(def["label"]) != "", "V4-24 building %s has label" % str(def["id"]))
		_assert_true(def.has("glyph") and str(def["glyph"]) != "", "V4-24 building %s has placeholder glyph" % str(def["id"]))
		_assert_true(def.has("desc") and str(def["desc"]) != "", "V4-24 building %s has panel description" % str(def["id"]))
		_assert_true(def.has("icon") and str(def["icon"]).begins_with("res://assets/ui/buildings/"),
			"V4-24 building %s icon path under assets/ui/buildings/" % str(def["id"]))
		_assert_true(def.has("accent"), "V4-24 building %s has accent color" % str(def["id"]))
		var anchor: Vector2 = def["anchor"]
		var door: Vector2 = def["door"]
		_assert_true(anchor.x > 0.0 and anchor.x < 1.0 and anchor.y > 0.0 and anchor.y < 1.0,
			"V4-24 building %s anchor normalized" % str(def["id"]))
		_assert_true(door.y > anchor.y, "V4-24 building %s door sits below the anchor" % str(def["id"]))
	_assert_eq(ids.size(), 6, "V4-24 exactly 6 building anchors")
	for wanted: StringName in [&"guild", &"church", &"inn", &"shop", &"house", &"gate"]:
		_assert_true(ids.has(wanted), "V4-24 building ids contain %s" % str(wanted))
	for badge_id: StringName in [&"quest", &"upgrade", &"supply"]:
		_assert_true(TownMap.BADGE_PATHS.has(badge_id),
			"V4-24 badge paths register %s" % str(badge_id))
		_assert_true(str(TownMap.BADGE_PATHS[badge_id]).begins_with("res://assets/ui/icons/"),
			"V4-24 badge %s path under assets/ui/icons/" % str(badge_id))
	for town_id: StringName in [&"city_a", &"city_b"]:
		_assert_true(str(TownMap.MAP_TEX_PATHS[town_id]).begins_with("res://assets/env/"),
			"V4-24 town map %s prefers assets/env backdrop" % str(town_id))
		_assert_true(str(TownMap.MAP_FALLBACK_PATHS[town_id]).contains("bg_town"),
			"V4-24 town map %s falls back to existing bg_town art" % str(town_id))


func _test_asset_contract() -> void:
	var probe := TownMap.new()
	var missing := probe.missing_asset_paths()
	probe.free()
	var expected_missing: Array[String] = []
	var all_paths: Array[String] = []
	for def in TownMap.BUILDINGS:
		all_paths.append(str(def["icon"]))
	for badge_id in TownMap.BADGE_PATHS:
		all_paths.append(str(TownMap.BADGE_PATHS[badge_id]))
	for town_id in TownMap.MAP_TEX_PATHS:
		all_paths.append(str(TownMap.MAP_TEX_PATHS[town_id]))
	for path in all_paths:
		if not ResourceLoader.exists(path):
			expected_missing.append(path)
	_assert_eq(missing.size(), expected_missing.size(),
		"V4-24 missing_asset_paths mirrors files absent on disk")
	for path in expected_missing:
		_assert_true(missing.has(path), "V4-24 missing list contains %s" % path)


func _check_bounds(town: Control, label: String) -> void:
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
	_assert_true(over.is_empty(), "V4-24 TownHub bounds within 1280x720 (%s): %s" % [label, ", ".join(over)])


func _test_live_town_map() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	_assert_true(gs != null, "V4-24 GameState autoload present")
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var session: GameSession = main.get("session")
	var town: Control = (main.get("screens") as Dictionary)[&"town"]
	var st: CycleStateData = gs.call("get_cycle_state")
	main.call("show_screen", &"town")
	await process_frame
	var map: TownMap = town.get("_town_map") as TownMap
	_assert_true(map != null, "V4-24 TownHub owns a TownMap stage")
	if map == null:
		main.queue_free()
		return
	await process_frame

	# ---- backdrop wiring: dedicated map art when present, legacy bg otherwise ----
	var bg := map.get_map_background() as TextureRect
	_assert_true(bg != null, "V4-24 TownMap owns a MapBackground TextureRect")
	var dedicated := "res://assets/env/town_a_map.png"
	var expected_tail := "town_a_map.png" if ResourceLoader.exists(dedicated) else "bg_town_a.png"
	_assert_true(bg.texture != null and bg.texture.resource_path.ends_with(expected_tail),
		"V4-24 city_a backdrop loads %s (got %s)" % [expected_tail,
			str(bg.texture.resource_path) if bg.texture != null else "null"])
	_assert_eq(map.map_texture_is_placeholder(), not ResourceLoader.exists(dedicated),
		"V4-24 placeholder flag mirrors town_a_map.png presence")

	# ---- building anchors ----
	for def in TownMap.BUILDINGS:
		var node := map.get_node_or_null("Building_" + str(def["id"])) as Control
		_assert_true(node != null, "V4-24 building node %s exists" % str(def["id"]))
		if node != null:
			_assert_eq(str(node.get_meta("asset_path", "")), str(def["icon"]),
				"V4-24 building %s records its asset path" % str(def["id"]))
			var name_lbl := node.get_node_or_null("BuildingName") as Label
			_assert_true(name_lbl != null and str(name_lbl.text) == str(def["label"]),
				"V4-24 building %s shows its name label" % str(def["id"]))
			var icon_loaded := ResourceLoader.exists(str(def["icon"]))
			var glyph := node.get_node_or_null("IconPlaceholderGlyph") as Label
			_assert_eq(glyph != null, not icon_loaded,
				"V4-24 building %s placeholder glyph presence matches disk state" % str(def["id"]))

	# ---- walker reuses the shared sprite contract ----
	var walker := map.get_walker()
	_assert_true(walker != null, "V4-24 TownMap owns a PartyWalker")
	if walker != null:
		var sprite := walker.get_node_or_null("LeaderSprite") as PixelUnitSprite
		_assert_true(sprite != null, "V4-24 walker carries a PixelUnitSprite stage")
		if sprite != null:
			_assert_true(sprite.get_node_or_null("ContactShadow") != null,
				"V4-24 walker sprite keeps the contact shadow")
			_assert_eq(sprite.anim_state, &"idle", "V4-24 walker starts idle")
			_assert_eq(sprite.foot_anchor, Vector2(32.0, 54.0), "V4-24 walker foot anchor matches (32,54)")
			var roster_head := session.roster[0]
			_assert_eq(sprite.unit_id, StringName(str(roster_head.get("id", ""))),
				"V4-24 walker leader binds to roster head")
			_assert_eq(sprite.row_index, PixelUnitSprite.ROW_IDLE,
				"V4-24 idle leader uses the idle row")

	# ---- default panel: guild ----
	_assert_eq(StringName(str(town.get("_selected_building"))), &"guild",
		"V4-24 guild panel selected by default")
	_assert_true(str((town.get("_panel_title") as Label).text).contains("冒险者公会"),
		"V4-24 default panel title reads 冒险者公会")
	var stack := town.get("_panel_stack") as VBoxContainer
	_assert_true(stack != null and stack.get_child_count() == 6, "V4-24 panel stack hosts 6 building panels")

	# ---- quest board stays on the guild panel (V4-13/V4-16 contracts) ----
	var qbox := town.get("_quest_box") as VBoxContainer
	_assert_eq(qbox.get_child_count(), 10, "V4-24 _quest_box still renders 10 quest rows")
	_assert_true(qbox.get_child(0).get_child(0) is Label, "V4-24 quest row child 0 remains the quest Label")

	# ---- panel switching ----
	town.call("_open_building_panel", &"shop")
	await process_frame
	_assert_true(str((town.get("_panel_title") as Label).text).contains("商店"),
		"V4-24 shop panel opens with its title")
	var fbox := town.get("_facility_box") as VBoxContainer
	_assert_eq(fbox.get_child_count(), 3, "V4-24 shop panel renders exactly 3 facility rows")
	var mbox := town.get("_market_box") as HBoxContainer
	_assert_true(mbox.get_child_count() >= 2, "V4-24 shop panel renders the market strip")

	town.call("_open_building_panel", &"inn")
	await process_frame
	var rest_btn := stack.find_child("InnRestButton", true, false) as Button
	_assert_true(rest_btn != null, "V4-24 inn panel exposes the rest button")
	var bubble := town.get("_mingyue_bubble") as Label
	_assert_true(bubble != null and bubble.text != "", "V4-24 inn panel hosts the mingyue bubble")
	var supply_box := town.get("_supply_shop_box") as VBoxContainer
	_assert_true(supply_box != null and supply_box.get_child_count() >= 1,
		"V4-24 inn panel lists supply offers for city_a")
	var gold_before := int(st.gold)
	var supplies_before := session.get_supplies()
	var inn_btn := supply_box.get_child(0) as Button
	if inn_btn != null and not inn_btn.disabled:
		inn_btn.pressed.emit()
		await process_frame
		_assert_true(int(st.gold) < gold_before, "V4-24 inn quick-buy deducts gold")
		_assert_true(session.get_supplies() > supplies_before, "V4-24 inn quick-buy adds supplies")

	town.call("_open_building_panel", &"church")
	await process_frame
	var sanitarium_card := town.get("_sanitarium_card") as Label
	_assert_true(sanitarium_card != null and str(sanitarium_card.text).contains("疗养院"),
		"V4-24 church panel shows the sanitarium card")
	var church_btn := town.get("_church_upgrade_btn") as Button
	_assert_true(church_btn != null and str(church_btn.text).contains("升级疗养院"),
		"V4-24 church panel exposes the sanitarium upgrade")

	town.call("_open_building_panel", &"house")
	await process_frame
	var rumor_box := town.get("_rumor_box") as VBoxContainer
	_assert_true(rumor_box != null and rumor_box.get_child_count() >= 3,
		"V4-24 house panel lists rumors and other-town intel")

	town.call("_open_building_panel", &"gate")
	await process_frame
	var gate_hint := town.get("_gate_hint_label") as Label
	_assert_true(gate_hint != null and gate_hint.text != "", "V4-24 gate panel shows departure info")

	# ---- header: sound toggle merged into 更多 menu ----
	var pills := town.get("_gold_pill").get_parent().get_parent() as Control
	_assert_true(pills.find_child("TownSoundButton", true, false) == null,
		"V4-24 header pills no longer hold a standalone sound toggle")
	var sound_btn := town.get("_sound_button") as Button
	_assert_true(sound_btn != null and sound_btn.get_parent() == town.get("_more_box"),
		"V4-24 sound toggle lives in the 更多 menu")
	var am := root.get_node_or_null("AudioManager")
	if sound_btn != null and am != null:
		var muted0 := bool(am.call("is_muted"))
		sound_btn.pressed.emit()
		_assert_eq(bool(am.call("is_muted")), not muted0,
			"V4-24 menu sound toggle flips AudioManager")
		_assert_eq(sound_btn.text, "音效：关" if not muted0 else "音效：开",
			"V4-24 menu sound toggle label reflects state")
		sound_btn.pressed.emit()
		_assert_eq(bool(am.call("is_muted")), muted0, "V4-24 menu sound toggle restores state")
	# V4-24 supplement: the global corner MuteButton must not cover the party strip on town.
	var mute_btn := main.get_node_or_null("MuteButton") as Button
	_assert_true(mute_btn != null and not mute_btn.visible,
		"V4-24 global MuteButton hidden on town screen (no top-right overlap)")
	if mute_btn != null:
		main.call("show_screen", &"dungeon")
		_assert_true(mute_btn.visible, "V4-24 global MuteButton returns off-town")
		main.call("show_screen", &"town")
		_assert_false(mute_btn.visible, "V4-24 global MuteButton hidden again on town return")
		await process_frame

	# ---- badges ----
	var guild_badge := (map.get_node_or_null("Building_guild") as Control).get_node_or_null("StatusBadge") as Control
	_assert_true(guild_badge != null and guild_badge.visible,
		"V4-24 quest badge shows when local quests are acceptable")
	var gate_badge := (map.get_node_or_null("Building_gate") as Control).get_node_or_null("StatusBadge") as Control
	_assert_true(gate_badge != null and not gate_badge.visible,
		"V4-24 gate badge stays hidden without a matching state")

	# ---- V4-25R straight-line routing: one waypoint to the door, no plaza detour ----
	if walker != null:
		var start_pt := map.building_door(&"church")
		var target_pt := map.building_door(&"gate")
		walker.stop()
		walker.position = start_pt
		walker.speed_scale = 1.0
		map.walk_to_building(&"gate")
		var route: PackedVector2Array = walker.current_path()
		_assert_eq(route.size(), 1, "V4-25R route is a single straight-line waypoint")
		_assert_true(route.size() == 1 and route[0].distance_to(target_pt) < 0.01,
			"V4-25R waypoint is the gate door itself")
		await process_frame
		await process_frame
		var dir := (target_pt - start_pt).normalized()
		var rel := walker.position - start_pt
		var off_line := absf(rel.x * dir.y - rel.y * dir.x)
		_assert_true(rel.dot(dir) > 0.0 and off_line < 1.0,
			"V4-25R walker stays on the straight line to the door (off=%.2f)" % off_line)
		walker.stop()

	# ---- click-to-walk interaction reaches the door and opens the panel ----
	town.call("_open_building_panel", &"guild")
	await process_frame
	walker.speed_scale = 20.0
	town.call("_on_building_clicked", &"inn")
	var deadline := Time.get_ticks_msec() + 5000
	while (walker.is_walking or bool(town.get("_door_pause_active"))) and Time.get_ticks_msec() < deadline:
		await process_frame
	_assert_false(walker.is_walking, "V4-24 walker finishes the click-to-door walk")
	_assert_false(bool(town.get("_door_pause_active")), "V4-24 door pause finishes after ~0.2s")
	_assert_eq(StringName(str(town.get("_selected_building"))), &"inn",
		"V4-24 arrival opens the inn panel after the door pause")
	_assert_eq(StringName(str(town.get("_pending_building"))), &"inn",
		"V4-24 pending building matches the clicked target")
	_assert_true(walker.position.distance_to(map.building_door(&"inn")) < 2.0,
		"V4-24 walker stands on the inn door after arrival")
	await process_frame

	# ---- layout + save isolation ----
	_check_bounds(town, "after map interactions")
	var levels_before: Dictionary = (st.building_levels as Dictionary).duplicate()
	town.call("refresh")
	await process_frame
	_assert_eq(st.building_levels, levels_before,
		"V4-24 refresh never mutates meta building_levels (save isolation)")

	# ---- town switch updates backdrop fallback ----
	session.current_town_id = &"city_b"
	town.call("refresh")
	await process_frame
	var expected_tail_b := "town_b_map.png" if ResourceLoader.exists("res://assets/env/town_b_map.png") else "bg_town_b.png"
	_assert_true(bg.texture != null and bg.texture.resource_path.ends_with(expected_tail_b),
		"V4-24 city_b backdrop loads %s" % expected_tail_b)

	main.queue_free()
	await process_frame
