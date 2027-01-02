extends SceneTree

## V4-24 self-test: TownHub map rebuild — map backdrop + 6 building anchors,
## hover/click wiring, walking leader (PixelUnitSprite run row + contact shadow),
## per-building side panels, badges, slim header sound merge and placeholder
## art accounting. No changes to scripts/combat/ math or save isolation.
## V4-26: map fills the main area (no persistent side panel); clicking a
## building walks to its door, asks 是否进入 via the enter prompt, and only
## 进入 swaps to the building interior (illustration + function options +
## 离开建筑 / Esc back to the map).

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


func _mouse_click_at(pos: Vector2) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	return ev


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
		_assert_true(def.has("interior") and str(def["interior"]).begins_with("res://assets/ui/buildings/interior_")
			and str(def["interior"]).ends_with(".png"),
			"V4-26 building %s registers an interior illustration path" % str(def["id"]))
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

	# ---- V4-31 per-town anchor overrides (city_b grey citadel) ----
	_assert_true(TownMap.TOWN_ANCHORS.has(&"city_a") and TownMap.TOWN_ANCHORS.has(&"city_b"),
		"V4-31 both towns registered in TOWN_ANCHORS")
	var overrides: Dictionary = TownMap.TOWN_ANCHORS[&"city_b"]
	_assert_eq(overrides.size(), ids.size(), "V4-31 city_b overrides cover all 6 buildings")
	var b_anchors: Array[Vector2] = []
	for id in ids:
		_assert_true(overrides.has(id), "V4-31 city_b overrides %s" % str(id))
		var o: Dictionary = overrides[id]
		var a: Vector2 = o["anchor"]
		var d: Vector2 = o["door"]
		_assert_true(a.x > 0.0 and a.x < 1.0 and a.y > 0.0 and a.y < 1.0,
			"V4-31 city_b %s anchor normalized" % str(id))
		_assert_true(d.x > 0.0 and d.x < 1.0 and d.y > 0.0 and d.y < 1.0,
			"V4-31 city_b %s door normalized" % str(id))
		_assert_true(d.y > a.y, "V4-31 city_b %s door sits below the anchor" % str(id))
		for other in b_anchors:
			_assert_true(a.distance_to(other) > 0.12,
				"V4-31 city_b %s anchor does not overlap another building" % str(id))
		b_anchors.append(a)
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
		all_paths.append(str(def["interior"]))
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


func _count_visible_descendants(node: Node) -> int:
	var count := 0
	for child in node.get_children():
		if child is Control and (child as Control).visible:
			count += 1
		count += _count_visible_descendants(child)
	return count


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
			var icon_frame := node.get_node_or_null("IconFrame") as PanelContainer
			var idle_sb: StyleBoxFlat = null
			if icon_frame != null:
				idle_sb = icon_frame.get_theme_stylebox("panel") as StyleBoxFlat
			_assert_true(idle_sb != null and is_zero_approx(idle_sb.bg_color.a),
				"V4-36 building %s icon frame keeps a transparent idle background" % str(def["id"]))
			map.highlight_building(def["id"], true)
			var hover_sb: StyleBoxFlat = null
			if icon_frame != null:
				hover_sb = icon_frame.get_theme_stylebox("panel") as StyleBoxFlat
			_assert_true(hover_sb != null and hover_sb.bg_color.a > 0.0,
				"V4-36 building %s hover uses a translucent warm glow, not an opaque plate" % str(def["id"]))
			map.highlight_building(def["id"], false)
			var restored_sb: StyleBoxFlat = null
			if icon_frame != null:
				restored_sb = icon_frame.get_theme_stylebox("panel") as StyleBoxFlat
			_assert_true(restored_sb != null and is_zero_approx(restored_sb.bg_color.a),
				"V4-36 building %s restores transparent icon frame after hover" % str(def["id"]))

	var transparent_icons := 0
	for def in TownMap.BUILDINGS:
		var img := Image.load_from_file(ProjectSettings.globalize_path(str(def["icon"])))
		if img != null and img.detect_alpha() != Image.ALPHA_NONE \
			and is_zero_approx(img.get_pixel(0, 0).a) \
			and is_zero_approx(img.get_pixel(img.get_width() - 1, img.get_height() - 1).a):
			transparent_icons += 1
	_assert_eq(transparent_icons, TownMap.BUILDINGS.size(),
		"V4-36 all 48px building icon PNGs have transparent corners")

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
		# V4-53: one explicit pixel-art sampling + foot/shadow contract.
		_assert_eq(walker.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST,
			"V4-53 walker root samples NEAREST")
		_assert_true(sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST,
			"V4-53 walker leader stage samples NEAREST")
		var walker_shadow := sprite.get_shadow_node()
		_assert_true(walker_shadow != null
			and walker_shadow.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST,
			"V4-53 walker contact shadow samples NEAREST")
		_assert_true(walker.foot_anchor_local() == Vector2.ZERO,
			"V4-53 walker origin IS the foot contact point")
		_assert_true(walker_shadow != null and walker.shadow_ground_point().is_equal_approx(
			Vector2(0.0, PixelUnitSprite.SHADOW_GROUND_OFFSET.y)),
			"V4-53 walker shadow ground point sits on the control origin foot line")
		_assert_eq(TownMap.PARTY_START_BUILDING, &"gate",
			"V4-27 party start building is the gate station")
		_assert_true(walker.position.distance_to(map.building_door(&"gate")) < 2.0,
			"V4-27 party leader starts on the gate station doorstep (got %s, gate %s)" % [
				str(walker.position), str(map.building_door(&"gate"))])
		_assert_false(bool(map.get("_party_left_start")),
			"V4-27 party has not left the start point before any walk")

	# ---- V4-26: map fills the main area, no persistent side panel ----
	var map_wrap := town.get("_map_wrap") as Control
	var interior := town.get("_interior_panel") as PanelContainer
	_assert_true(map_wrap != null and map_wrap.visible, "V4-26 map stage visible on town entry")
	_assert_true(interior != null and not interior.visible, "V4-26 building interior hidden on town entry")
	_assert_true(town.find_child("BuildingSidePanel", true, false) == null,
		"V4-26 persistent BuildingSidePanel removed")
	_assert_eq(StringName(str(town.get("_selected_building"))), &"",
		"V4-26 no building selected before clicking the map")
	_assert_false(bool(town.get("_inside_building")), "V4-26 starts on the map, not inside a building")
	var enter_prompt := town.get("_enter_prompt") as PanelContainer
	_assert_true(enter_prompt != null and not enter_prompt.visible, "V4-26 enter prompt hidden on town entry")
	if map_wrap != null:
		_assert_true(map_wrap.size.x > 1000.0, "V4-26 map wrap spans the full content width (w=%.1f)" % map_wrap.size.x)
		var stage_ratio := map.size.x / maxf(1.0, map.size.y)
		_assert_true(absf(stage_ratio - 16.0 / 9.0) < 0.02,
			"V4-26 map stage keeps the 16:9 backdrop aspect (ratio=%.3f)" % stage_ratio)
		var wrap_center := map_wrap.size.x * 0.5
		var stage_center := map.position.x + map.size.x * 0.5
		_assert_true(absf(wrap_center - stage_center) < 1.0, "V4-26 map stage is centered inside the wrap")
	var stack := town.get("_panel_stack") as VBoxContainer
	_assert_true(stack != null and stack.get_child_count() == 6, "V4-24 panel stack hosts 6 building panels")

	# ---- quest board stays on the guild panel (V4-13/V4-16 contracts) ----
	var qbox := town.get("_quest_box") as VBoxContainer
	_assert_eq(qbox.get_child_count(), 10, "V4-24 _quest_box still renders 10 quest rows")
	_assert_true(qbox.get_child(0).get_child(0) is Label, "V4-24 quest row child 0 remains the quest Label")

	# ---- V4-26: entering a building swaps to the interior view ----
	town.call("_open_building_panel", &"shop")
	await process_frame
	_assert_true(bool(town.get("_inside_building")), "V4-26 shop panel enters the building interior")
	_assert_true(interior.visible and not map_wrap.visible, "V4-26 interior visible and map hidden while inside")
	_assert_true(str((town.get("_panel_title") as Label).text).contains("商店"),
		"V4-26 shop interior title shows 商店")
	_assert_true(str((town.get("_panel_title") as Label).text).contains("商店") and
		str((town.get("_panel_desc") as Label).text) != "", "V4-26 interior header shows title and description")
	var art_frame := town.get("_interior_art_frame") as PanelContainer
	_assert_eq(str(art_frame.get_meta("asset_path", "")), "res://assets/ui/buildings/interior_shop.png",
		"V4-26 interior art frame records the shop illustration path")
	var shop_has_art := ResourceLoader.exists("res://assets/ui/buildings/interior_shop.png")
	var shop_placeholder := town.get("_interior_placeholder") as CenterContainer
	var shop_illo := town.get("_interior_illustration") as TextureRect
	_assert_eq(shop_placeholder.visible, not shop_has_art,
		"V4-26 shop interior placeholder visible only while art missing")
	_assert_eq(shop_illo.visible, shop_has_art,
		"V4-26 shop interior illustration visible once art exists")
	if not shop_has_art:
		var ph_path := town.get("_interior_placeholder_path") as Label
		_assert_true(ph_path.text.contains("interior_shop.png"),
			"V4-26 shop placeholder labels interior_shop.png path")
		_assert_true(str((town.get("_interior_placeholder_glyph") as Label).text) == "铺",
			"V4-26 shop placeholder shows the building glyph")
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
	_check_bounds(town, "inside gate interior")
	await process_frame

	# ---- V4-26 leave button returns to the map ----
	var leave_btn := town.get("_interior_leave_button") as Button
	_assert_true(leave_btn != null and leave_btn.text == "离开建筑", "V4-26 interior exposes the leave button")
	if leave_btn != null:
		leave_btn.pressed.emit()
		await process_frame
	_assert_false(bool(town.get("_inside_building")), "V4-26 leave button returns to the map")
	_assert_eq(StringName(str(town.get("_selected_building"))), &"",
		"V4-26 leaving clears the selected building")
	_assert_true(map_wrap.visible and not interior.visible, "V4-26 leaving restores the map and hides the interior")
	town.call("refresh")
	await process_frame

	# ---- header: sound toggle merged into 更多 menu ----
	var pills := town.get("_gold_pill").get_parent().get_parent() as Control
	_assert_true(pills.find_child("TownSoundButton", true, false) == null,
		"V4-24 header pills no longer hold a standalone sound toggle")
	var sound_btn := town.get("_sound_button") as Button
	_assert_true(sound_btn != null and sound_btn.get_parent() == town.get("_more_box"),
		"V4-24 sound toggle lives in the top dropdown menu")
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

	# ---- V4-29: three-zone flush nav bar owns the top of the town screen ----
	var nav := town.find_child("TownNavBar", true, false) as Control
	_assert_true(nav != null, "V4-29 town hub top bar is a single flush nav bar")
	if nav != null:
		var nav_rect := nav.get_global_rect()
		_assert_true(nav_rect.position.y <= 1.0, "V4-29 nav bar sits flush against the top edge")
		_assert_true(nav_rect.size.y >= 56.0 and nav_rect.size.y <= 64.0, "V4-29 nav bar is about 60px tall")
		_assert_true(nav_rect.size.x >= 1260.0, "V4-29 nav bar spans the full screen width")
		_assert_true(nav.find_child("TownNameplate", true, false) != null,
			"V4-29 left zone holds the city nameplate")
		_assert_true(nav.find_child("TownNavCenter", true, false) != null,
			"V4-29 centre zone holds the resource capsules and quick nav")
		_assert_true(nav.find_child("TownPortraitRow", true, false) != null,
			"V4-29 right zone holds the portraits")
		_assert_true(nav.find_child("TownBgPreview", true, false) == null,
			"V4-29 squashed city silhouette placeholder removed")
		_assert_true(nav.find_child("TownNavSpacerLeft", true, false) is Control,
			"V4-29 segments are balanced by flexible spacers")
		for btn_name in ["NavMapButton", "NavQuestButton", "NavFitButton", "NavMenuButton"]:
			_assert_true(nav.find_child(btn_name, true, false) is Button, "V4-29 quick nav exposes %s" % btn_name)
		# Portrait art is clipped and stays inside the bar's own band.
		for portrait_name in ["TownPortraitHero1", "TownPortraitMingyue"]:
			var frame := nav.find_child(portrait_name, true, false) as Control
			_assert_true(frame != null and frame.clip_contents, "V4-29 %s clips its portrait art" % portrait_name)
			if frame != null:
				_assert_true(nav_rect.encloses(frame.get_global_rect()),
					"V4-29 %s never spills out of the nav bar" % portrait_name)
		# V4-34: per-character portrait framing keeps both heads inside the 44x44 frame.
		var hero_frame := nav.find_child("TownPortraitHero1", true, false) as Control
		var mingyue_frame := nav.find_child("TownPortraitMingyue", true, false) as Control
		if hero_frame != null and mingyue_frame != null:
			var hero_art := hero_frame.get_node_or_null("PortraitArt") as Control
			var mingyue_art := mingyue_frame.get_node_or_null("PortraitArt") as Control
			_assert_true(hero_art != null and mingyue_art != null,
				"V4-34 both town portrait arts exist")
			if hero_art != null and mingyue_art != null:
				_assert_false(hero_art.position == mingyue_art.position and hero_art.size == mingyue_art.size,
					"V4-34 hero and mingyue portraits use per-character crop framing")
				_assert_true(mingyue_art.size.x < hero_art.size.x,
					"V4-34 mingyue portrait scales down to fit her larger headdress")
				_assert_true(mingyue_art.position.x > hero_art.position.x,
					"V4-34 mingyue portrait crops further right to avoid the spoon staff")
		# Quick nav routing: 委托 opens the guild interior, 地图 walks back out.
		var nav_quest := nav.find_child("NavQuestButton", true, false) as Button
		if nav_quest != null:
			nav_quest.pressed.emit()
			await process_frame
			_assert_true(bool(town.get("_inside_building")) and StringName(str(town.get("_selected_building"))) == &"guild",
				"V4-29 委托 quick nav opens the guild interior")
			var nav_map := nav.find_child("NavMapButton", true, false) as Button
			nav_map.pressed.emit()
			await process_frame
			_assert_false(bool(town.get("_inside_building")), "V4-29 地图 quick nav returns to the town map")
		# Compact sound toggle mirrors the 更多 menu one.
		var nav_sound := nav.find_child("TownNavSoundButton", true, false) as Button
		_assert_true(nav_sound != null and nav_sound.text.begins_with("♪"),
			"V4-29 right zone carries the compact sound toggle")
		_assert_true(nav.find_child("TownNavGearButton", true, false) is Button,
			"V4-29 right zone carries the gear menu button")
		var am_nav := root.get_node_or_null("AudioManager")
		if nav_sound != null and am_nav != null:
			var muted_nav := bool(am_nav.call("is_muted"))
			nav_sound.pressed.emit()
			_assert_eq(nav_sound.text, "♪ 关" if not muted_nav else "♪ 开",
				"V4-29 compact sound toggle label reflects state")
			nav_sound.pressed.emit()
			_assert_eq(bool(am_nav.call("is_muted")), muted_nav, "V4-29 compact sound toggle restores state")

	# ---- V4-30: overflow menu is a dropdown under the nav bar's right side ----
	var more_dd := town.get("_more_dropdown") as Control
	_assert_true(more_dd != null and not more_dd.visible, "V4-30 dropdown exists and starts closed")
	_assert_true(town.find_child("MoreButton", true, false) == null,
		"V4-30 bottom dock no longer hosts the duplicate MoreButton")
	_assert_true(sound_btn != null and sound_btn.get_parent() == more_dd.get_child(0),
		"V4-30 sound toggle sits inside the dropdown menu column")
	_assert_true(nav.find_child("TownNavGearButton", true, false) == town.get("_nav_gear_button"),
		"V4-30 gear button lives in the nav bar")
	var gear_btn := town.get("_nav_gear_button") as Button
	var nav_menu := nav.find_child("NavMenuButton", true, false) as Button
	if more_dd != null and gear_btn != null and nav_menu != null:
		gear_btn.pressed.emit()
		await process_frame
		_assert_true(bool(town.get("_hud").get("more_open")) and more_dd.visible,
			"V4-30 gear button opens the dropdown")
		var dd_rect := more_dd.get_global_rect()
		_assert_true(dd_rect.position.y >= 60.0 and dd_rect.end.y <= 720.5 and dd_rect.end.x <= 1280.5,
			"V4-30 dropdown sits right below the top nav bar inside the viewport")
		_assert_true(dd_rect.size.x <= 200.0, "V4-30 dropdown is a compact column, not a full-width bar")
		# Left-click inside the menu keeps it open; clicking outside closes it.
		var inside_ev := InputEventMouseButton.new()
		inside_ev.button_index = MOUSE_BUTTON_LEFT
		inside_ev.pressed = true
		inside_ev.position = dd_rect.get_center()
		town.call("_input", inside_ev)
		_assert_true(more_dd.visible, "V4-30 clicking inside the dropdown keeps it open")
		var outside_ev := InputEventMouseButton.new()
		outside_ev.button_index = MOUSE_BUTTON_LEFT
		outside_ev.pressed = true
		outside_ev.position = Vector2(640, 420)
		town.call("_input", outside_ev)
		_assert_false(more_dd.visible, "V4-30 left-click outside the dropdown closes it")
		# Clicking the gear trigger itself must toggle (not close-then-reopen).
		gear_btn.pressed.emit()
		_assert_true(more_dd.visible, "V4-30 gear reopens dropdown before click-sequence check")
		town.call("_input", _mouse_click_at(gear_btn.get_global_rect().get_center()))
		gear_btn.pressed.emit()
		_assert_false(more_dd.visible, "V4-30 clicking gear while open closes the dropdown cleanly")
		town.call("_input", _mouse_click_at(gear_btn.get_global_rect().get_center()))
		gear_btn.pressed.emit()
		_assert_true(more_dd.visible, "V4-30 clicking gear while closed opens the dropdown cleanly")
		# Esc closes the menu first without navigating away.
		var esc_ev := InputEventAction.new()
		esc_ev.action = &"ui_cancel"
		esc_ev.pressed = true
		town.call("_unhandled_input", esc_ev)
		_assert_false(more_dd.visible, "V4-30 Esc closes the dropdown")
		# Nav 菜单 button toggles and reflects the arrow state.
		nav_menu.pressed.emit()
		_assert_true(more_dd.visible and nav_menu.text.contains("▴"), "V4-30 nav 菜单 button opens dropdown and shows ▴")
		nav_menu.pressed.emit()
		_assert_false(more_dd.visible, "V4-30 nav 菜单 button closes dropdown again")
		_assert_true(nav_menu.text == "菜单 ▾", "V4-30 nav 菜单 button label resets to ▾ when closed")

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

	# ---- V4-26 click-to-door: arrival asks whether to enter (no auto-open) ----
	walker.speed_scale = 20.0
	town.call("_on_building_clicked", &"inn")
	var deadline := Time.get_ticks_msec() + 5000
	while (walker.is_walking or bool(town.get("_door_pause_active"))) and Time.get_ticks_msec() < deadline:
		await process_frame
	_assert_false(walker.is_walking, "V4-24 walker finishes the click-to-door walk")
	_assert_false(bool(town.get("_door_pause_active")), "V4-24 door pause finishes after ~0.2s")
	_assert_true(enter_prompt.visible, "V4-26 arrival shows the enter prompt")
	var prompt_label := town.get("_enter_prompt_label") as Label
	_assert_true(prompt_label != null and prompt_label.text.contains("是否进入")
		and prompt_label.text.contains("酒店"), "V4-26 enter prompt asks whether to enter the inn")
	_assert_true(str((town.get("_enter_prompt_desc") as Label).text) != "",
		"V4-26 enter prompt shows the building description")
	_assert_eq(str(enter_prompt.get_meta("building_id", "")), "inn",
		"V4-26 enter prompt records its target building")
	_assert_eq(StringName(str(town.get("_pending_building"))), &"inn",
		"V4-24 pending building matches the clicked target")
	_assert_eq(StringName(str(town.get("_prompt_building"))), &"inn",
		"V4-26 prompt building matches the clicked target")
	_assert_eq(StringName(str(town.get("_selected_building"))), &"",
		"V4-26 arrival alone does not open the building")
	_assert_false(bool(town.get("_inside_building")), "V4-26 player stays on the map until confirming")
	_assert_false(interior.visible, "V4-26 interior stays hidden while the prompt is up")
	_assert_true(walker.position.distance_to(map.building_door(&"inn")) < 2.0,
		"V4-24 walker stands on the inn door after arrival")
	_check_bounds(town, "with enter prompt")
	await process_frame

	# cancel -> stays on the map
	town.call("_on_enter_cancel")
	await process_frame
	_assert_false(enter_prompt.visible, "V4-26 cancel hides the enter prompt")
	_assert_eq(StringName(str(town.get("_pending_building"))), &"",
		"V4-26 cancel clears the pending target")
	_assert_false(bool(town.get("_inside_building")), "V4-26 cancel keeps the player on the map")
	_assert_false(interior.visible, "V4-26 cancel never opens the interior")

	# click again -> confirm -> interior
	town.call("_on_building_clicked", &"inn")
	deadline = Time.get_ticks_msec() + 5000
	while (walker.is_walking or bool(town.get("_door_pause_active"))) and Time.get_ticks_msec() < deadline:
		await process_frame
	_assert_true(enter_prompt.visible, "V4-26 second arrival shows the enter prompt again")
	var confirm_btn := town.get("_enter_confirm_button") as Button
	var cancel_btn := town.get("_enter_cancel_button") as Button
	_assert_true(confirm_btn != null and confirm_btn.text == "进入", "V4-26 prompt exposes the 进入 button")
	_assert_true(cancel_btn != null and cancel_btn.text == "暂不进入", "V4-26 prompt exposes the 暂不进入 button")
	if confirm_btn != null:
		confirm_btn.pressed.emit()
	await process_frame
	_assert_true(bool(town.get("_inside_building")), "V4-26 confirm enters the building")
	_assert_eq(StringName(str(town.get("_selected_building"))), &"inn", "V4-26 confirm selects the inn")
	_assert_false(enter_prompt.visible, "V4-26 confirm hides the enter prompt")
	_assert_true(interior.visible and not map_wrap.visible, "V4-26 entering shows the interior and hides the map")
	_assert_true(str((town.get("_panel_title") as Label).text).contains("酒店"),
		"V4-26 inn interior title shows 酒店")
	var inn_has_art := ResourceLoader.exists("res://assets/ui/buildings/interior_inn.png")
	var inn_placeholder := town.get("_interior_placeholder") as CenterContainer
	var inn_illo := town.get("_interior_illustration") as TextureRect
	_assert_eq(inn_placeholder.visible, not inn_has_art,
		"V4-26 inn interior placeholder visible only while art missing")
	_assert_eq(inn_illo.visible, inn_has_art, "V4-26 inn interior illustration visible once art exists")
	_assert_eq(str(art_frame.get_meta("asset_path", "")), "res://assets/ui/buildings/interior_inn.png",
		"V4-26 interior art frame swaps to the inn illustration path")
	_assert_true(rest_btn != null and rest_btn.is_visible_in_tree(),
		"V4-26 inn function options are visible inside the interior")
	var panels := town.get("_building_panels") as Dictionary
	_assert_true(_count_visible_descendants(panels[&"shop"] as Node) == 0,
		"V4-26 non-selected building panels stay locally hidden inside the inn")
	_check_bounds(town, "inside inn interior")
	await process_frame

	# Esc inside the interior -> back to the map
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	town.call("_unhandled_input", esc)
	await process_frame
	_assert_false(bool(town.get("_inside_building")), "V4-26 Esc leaves the building interior")
	_assert_true(map_wrap.visible and not interior.visible, "V4-26 Esc restores the map view")
	_check_bounds(town, "back on map")
	await process_frame

	# Esc while the prompt is up -> cancels the prompt only
	town.call("_show_enter_prompt", &"shop")
	await process_frame
	_assert_true(enter_prompt.visible, "V4-26 prompt re-shown for Esc cancel check")
	town.call("_unhandled_input", esc)
	await process_frame
	_assert_false(enter_prompt.visible, "V4-26 Esc dismisses the enter prompt")
	_assert_false(bool(town.get("_inside_building")), "V4-26 Esc on the prompt does not enter the building")

	# ---- V4-26 guild interior keeps the quest board visible and in bounds ----
	town.call("_open_building_panel", &"guild")
	await process_frame
	_assert_true(bool(town.get("_inside_building")), "V4-26 guild interior opens")
	_assert_true(qbox.is_visible_in_tree(), "V4-26 guild quest board is visible inside the interior")
	var guild_has_art := ResourceLoader.exists("res://assets/ui/buildings/interior_guild.png")
	_assert_eq((town.get("_interior_placeholder") as CenterContainer).visible, not guild_has_art,
		"V4-26 guild interior placeholder matches disk state")
	_check_bounds(town, "inside guild interior")
	await process_frame
	town.call("_leave_building")
	await process_frame
	_assert_true(map_wrap.visible and not interior.visible, "V4-26 map restored after leaving the guild")
	_assert_eq(_count_visible_descendants(interior), 0,
		"V4-26 every interior descendant is locally hidden while on the map")
	_check_bounds(town, "after leaving guild interior")
	await process_frame

	# ---- V4-27: re-entering the town screen parks the leader back at the gate ----
	walker.position = map.building_door(&"inn")
	town.visible = false
	main.call("show_screen", &"town")
	await process_frame
	_assert_true(walker.position.distance_to(map.building_door(&"gate")) < 2.0,
		"V4-27 re-entering town restores the gate station start position (got %s)" % str(walker.position))
	map.reset_party_to_start()
	await process_frame
	_assert_true(walker.position.distance_to(map.building_door(&"gate")) < 2.0,
		"V4-27 reset_party_to_start parks the leader on the gate doorstep")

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

	# ---- V4-31: city_b anchors swap to the citadel landmarks and revert cleanly ----
	var b_overrides: Dictionary = TownMap.TOWN_ANCHORS[&"city_b"]
	for def in TownMap.BUILDINGS:
		var id: StringName = def["id"]
		var expected: Vector2 = b_overrides[id]["anchor"]
		_assert_true(map.building_anchor(id).distance_to(expected) < 0.001,
			"V4-31 city_b %s anchor applied at runtime" % str(id))
		var node := map.get_node_or_null("Building_" + str(id)) as Control
		_assert_true(node != null and node.position.distance_to(
			Vector2(expected.x * map.size.x, expected.y * map.size.y) - Vector2(24.0, 0.0)) < 1.0,
			"V4-31 city_b %s icon node follows its override" % str(id))
	map.reset_party_to_start()
	await process_frame
	_assert_true(walker.position.distance_to(map.building_door(&"gate")) < 2.0,
		"V4-31 city_b party start sits on the west gate tower doorstep")
	session.current_town_id = &"city_a"
	town.call("refresh")
	await process_frame
	var guild_default: Vector2 = TownMap.BUILDINGS[0]["anchor"]
	_assert_true(map.building_anchor(&"guild").distance_to(guild_default) < 0.001,
		"V4-31 switching back to city_a restores the village anchor table")

	main.queue_free()
	await process_frame
