extends SceneTree

## O-01 visual/layout verification: shared theme, HP gauges, tactical dashboard
## and 1280x720 bounds on every screen.

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run_tests")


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


func _collect(node: Node, out: Array[Control]) -> void:
	if node is Control and node.visible:
		out.append(node)
	for child in node.get_children():
		_collect(child, out)


func _check_bounds(screen: Control, screen_id: StringName) -> void:
	var rect := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var controls: Array[Control] = []
	_collect(screen, controls)
	var overflow: Array[String] = []
	for c in controls:
		if not (c is Button or c is Label):
			continue
		var r := c.get_global_rect()
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if not rect.encloses(r):
			overflow.append("%s '%s' rect=%s" % [c.get_class(), c.get("text"), str(r)])
	_assert_true(overflow.is_empty(), "O-01 layout %s within 1280x720: %s" % [str(screen_id), ", ".join(overflow)])


func _has_themed_backdrop(screen: Control) -> bool:
	if screen.get_child_count() == 0:
		return false
	var first := screen.get_child(0)
	if not (first is PanelContainer):
		return false
	var sb := (first as PanelContainer).get_theme_stylebox("panel")
	return sb is StyleBoxFlat and (sb as StyleBoxFlat).bg_color == UiTheme.BG


func _run_tests() -> void:
	_assert_eq(UiTheme.BG.a, 1.0, "O-01 theme background is opaque")
	_assert_true(UiTheme.GOLD != UiTheme.CYAN and UiTheme.GREEN != UiTheme.RED, "O-01 theme accent colors distinct")
	var sample := UiTheme.make_style(UiTheme.PANEL, UiTheme.GOLD, 2, 8, 6)
	_assert_eq(sample.border_width_left, 2, "O-01 make_style applies border width")
	_assert_eq(sample.corner_radius_top_left, 8, "O-01 make_style applies corner radius")

	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var screens: Dictionary = main.get("screens")

	for id in [&"town", &"dungeon", &"camp", &"battle", &"cycle"]:
		main.call("show_screen", id)
		await process_frame
		_check_bounds(screens[id], id)
		_assert_true(_has_themed_backdrop(screens[id]), "O-01 %s has themed backdrop" % str(id))

	# TownHub: header summary + styled action buttons + status color coding.
	var town: Control = screens[&"town"]
	_assert_true(str((town.get("_town_name_label") as Label).text).contains("据点"), "O-01 town nameplate keeps the 据点 marker")
	var enter_btn: Button = null
	var all_town: Array[Control] = []
	_collect(town, all_town)
	for c in all_town:
		if c is Button and str(c.text) == "出城":
			enter_btn = c
	_assert_true(enter_btn != null and enter_btn.get_theme_stylebox("normal") is StyleBoxFlat,
		"O-01 town primary button has themed stylebox")
	town.call("_on_accept_quest", &"bounty_goblin_chief")
	var qbox: VBoxContainer = town.get("_quest_box")
	var active_line: Label = null
	for row in qbox.get_children():
		var lbl: Label = row.get_child(0)
		if str(lbl.text).contains("悬赏：哥布林头目"):
			active_line = lbl
	_assert_true(active_line != null, "O-01 town shows accepted bounty quest")
	if active_line != null:
		_assert_eq(active_line.get_theme_color("font_color"), UiTheme.GOLD, "O-01 active quest row uses gold accent")

	# Dungeon: route cards fill the corridor screen; the light meter is gone.
	var dungeon: Control = screens[&"dungeon"]
	var route_box: HBoxContainer = dungeon.get("_route_box")
	_assert_eq(route_box.get_child_count(), 13,
		"O-01 dungeon route renders 7 node cards + 6 connector links (V4-08 shrine + V4-13 links)")
	_assert_true(dungeon.get("_light_bar") == null and dungeon.get("_risk_label") == null,
		"V4-37 dungeon omits light gauge and risk multiplier labels")
	var dstat := dungeon.get("_status_label") as Label
	_assert_true(dstat != null and dstat.text.contains("当前") and not dstat.text.contains("光照"),
		"V4-54 dungeon location plaque keeps 当前 without light")
	var dbounty := dungeon.get("_bounty_label") as Label
	_assert_true(dbounty != null and dbounty.text.contains("悬赏"),
		"V4-54 dungeon top bar splits the bounty onto its own plaque")
	var route_bottom := 0.0
	for card in route_box.get_children():
		route_bottom = maxf(route_bottom, (card as Control).get_global_rect().end.y)
	_assert_true(route_bottom <= 720.0, "O-01 dungeon route cards within viewport")

	# Camp & cycle: party gauges + section panels fill their screens.
	var camp: Control = screens[&"camp"]
	_assert_eq((camp.get("_party_box") as VBoxContainer).get_child_count(), 2, "O-01 camp shows 2 party rows (凯 + 溟月)")
	_assert_eq((camp.get("_dialogue_label") as Label).get_theme_color("font_color"), UiTheme.GOLD,
		"O-01 camp dialogue uses gold accent")
	var cycle: Control = screens[&"cycle"]
	_assert_true(str((cycle.get("_meta_label") as Label).text).contains("跨轮回继承"), "O-01 cycle meta section populated")
	_assert_true(str((cycle.get("_local_label") as Label).text).contains("当前轮回"), "O-01 cycle local section populated")

	# Battle: header banner, lower dashboard, HP gauges, terrain tints.
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = screens[&"battle"]
	_assert_true(str((battle.get("_banner_label") as Label).text).contains("战术指挥"), "O-01 battle banner rendered")
	_assert_true(str((battle.get("_banner_label") as Label).text).contains("第 1 轮"), "O-01 battle banner shows round")
	var roster_box: VBoxContainer = battle.get("_roster_box")
	_assert_eq(roster_box.get_child_count(), 5, "O-01 dashboard lists 2 allies + 3 enemies")
	var roster_rows: Dictionary = battle.get("_roster_rows")
	_assert_eq(roster_rows.size(), 5, "O-01 dashboard row cache populated")
	var grid_bottom := 0.0
	for cell in (battle.get("_cell_views") as Dictionary).keys():
		var view: Button = (battle.get("_cell_views") as Dictionary)[cell]
		grid_bottom = maxf(grid_bottom, view.get_global_rect().end.y)
	var roster_bottom := 0.0
	for row in roster_box.get_children():
		roster_bottom = maxf(roster_bottom, row.get_global_rect().end.y)
	_assert_true(roster_bottom > grid_bottom, "O-01 dashboard fills space below the grid")
	_assert_true(roster_bottom <= 720.0, "O-01 dashboard stays within viewport")
	_assert_true(roster_bottom >= 520.0, "O-01 dashboard uses lower half of the screen")

	var hero_row: Dictionary = roster_rows[&"hero_1"]
	_assert_true(str((hero_row["name"] as Label).text).contains("凯"), "O-01 dashboard shows protagonist Kai name")
	_assert_true(str((hero_row["stat"] as Label).text).contains("HP"), "O-01 dashboard shows HP/CP/stress")
	_assert_eq(int((hero_row["bar"] as ProgressBar).value), 100, "O-01 hero HP gauge starts full")
	var cell_views: Dictionary = battle.get("_cell_views")
	var hero_cell: Vector2i = (battle.get("board") as GridBoard).get_unit_cell(&"hero_1")
	var hero_tile: Button = cell_views[hero_cell]
	_assert_true(hero_tile.has_meta("hp_bar") or hero_tile.get_child_count() > 0, "O-01 grid tile has HP gauge child")
	var wall_tile: Button = cell_views[Vector2i(6, 0)]
	var cover_tile: Button = cell_views[Vector2i(3, 0)]
	var spike_tile: Button = cell_views[Vector2i(4, 2)]
	var wall_bg := (wall_tile.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
	var cover_bg := (cover_tile.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
	var spike_bg := (spike_tile.get_theme_stylebox("normal") as StyleBoxFlat).bg_color
	_assert_true(wall_bg != cover_bg and cover_bg != spike_bg and wall_bg != spike_bg,
		"O-01 terrain tiles use distinct background tints")
	var skill_btn: Button = (battle.get("_skill_buttons") as Array[Button])[0]
	_assert_true(skill_btn.get_theme_stylebox("normal") is StyleBoxFlat, "O-01 skill button themed")

	# Damage updates both tile gauge and dashboard gauge.
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	var states: Dictionary = battle.get("unit_states")
	states[&"hero_1"]["cp"] = 100
	var enemy_hp_before := int(states[&"enemy_1"]["hp"])
	battle.call("_on_skill_selected", 0)
	battle.call("_on_cell_pressed", Vector2i(5, 0))
	await process_frame
	var enemy_hp_after := int(states[&"enemy_1"]["hp"])
	_assert_true(enemy_hp_after < enemy_hp_before, "O-01 attack resolves damage for gauge check")
	var enemy_row: Dictionary = roster_rows[&"enemy_1"]
	var expected_pct := int(round(100.0 * float(enemy_hp_after) / float(states[&"enemy_1"]["max_hp"])))
	_assert_eq(int((enemy_row["bar"] as ProgressBar).value), expected_pct, "O-01 dashboard HP gauge tracks damage")
	var board: GridBoard = battle.get("board")
	var living_enemy_cell := Vector2i(-1, -1)
	for y in range(board.height):
		for x in range(board.width):
			var c := Vector2i(x, y)
			var uid := board.get_unit_at(c)
			if uid != &"" and uid != &"enemy_1" and int(states[uid].get("hp", 0)) > 0:
				living_enemy_cell = c
	_assert_true(living_enemy_cell.x >= 0, "O-01 surviving enemy tile found")
	if living_enemy_cell.x >= 0:
		var enemy_tile: Button = cell_views[living_enemy_cell]
		var tile_bar: ProgressBar = enemy_tile.get("hp_bar")
		var occupant := board.get_unit_at(living_enemy_cell)
		var want := int(round(100.0 * float(states[occupant]["hp"]) / float(states[occupant]["max_hp"])))
		_assert_true(tile_bar != null, "O-01 enemy tile HP gauge exists")
		if tile_bar != null:
			_assert_eq(int(tile_bar.value), want, "O-01 tile HP gauge tracks occupant HP")

	# Hover signal wiring no longer throws argument-count errors.
	battle.call("_on_cell_hover", Vector2i(5, 0))
	_assert_eq((battle.get("_hovered_cell") as Vector2i), Vector2i(5, 0), "O-01 cell hover handler accepts tile signal")

	# ---------- V3-03 / V3-04: pixel battle sprites, anchors and FX bounds ----------
	_assert_eq(int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter", -1)), 0,
		"V3-03 project default texture filter is Nearest (0)")
	_assert_true(battle.y_sort_enabled, "V3-04 BattleScene root has Y-Sort enabled")
	_assert_true(dungeon.y_sort_enabled, "V3-04 DungeonMap root has Y-Sort enabled")
	_assert_eq(PixelUnitSprite.FRAME_W * PixelUnitSprite.COLS, 256, "V3-03 frame width 64 yields 256px sheet")
	_assert_eq(PixelUnitSprite.FRAME_H * PixelUnitSprite.ROWS, 320, "V3-03 frame height 64 yields 320px sheet")
	for hid in [&"hero_1", &"enemy_goblin", &"boss_warden"]:
		var sheet_path := PixelUnitSprite.sheet_path_for(hid)
		var tex := load(sheet_path) as Texture2D
		_assert_true(tex != null and tex.get_width() == 256 and tex.get_height() == 320,
			"V3-03 %s sheet is 256x320 (4x5 of 64px)" % str(hid))
	var hero_stage := hero_tile.get("pixel_stage") as PixelUnitSprite
	_assert_true(hero_stage != null and hero_stage.has_unit_sprite(), "V3-03 hero tile hosts a live PixelUnitSprite")
	if hero_stage != null:
		var spr := hero_stage.get_sprite_node()
		var shd := hero_stage.get_shadow_node()
		_assert_true(spr != null and spr.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST and spr.hframes == 4 and spr.vframes == 5,
			"V3-03 hero Sprite2D uses Nearest and 4x5 hframes/vframes")
		_assert_true(shd != null and shd.visible and shd.texture != null, "V3-04 hero contact shadow is visible with texture")
		_assert_eq(hero_stage.pixel_scale, 1.0, "V3-03 hero sprite keeps integer pixel_scale 1.0 for normal proportions")
		_assert_true(hero_tile.size.x > 0.0 and hero_tile.get_global_rect().encloses(Rect2(hero_stage.get_foot_global_position() - Vector2(0, 1), Vector2(1, 1))),
			"V3-04 hero foot anchor is inside its grid tile")
		var srect: Rect2 = hero_stage.get_global_transform() * hero_stage.get_sprite_rect_local()
		_assert_true(hero_tile.get_global_rect().encloses(srect),
			"V3-04 full 64x64 sprite frame rect stays inside its grid tile")
	_assert_eq((cell_views[Vector2i(1, 0)] as Control).z_index, 0, "V3-04 row 0 tiles z_index 0")
	_assert_eq((cell_views[Vector2i(0, 2)] as Control).z_index, 2, "V3-04 row 2 tiles z_index 2 (Y order)")

	# Standalone deterministic state-machine walk: idle/run/attack|cast/defense/hurt-death.
	var probe := PixelUnitSprite.new()
	probe.custom_minimum_size = Vector2(64, 64)
	root.add_child(probe)
	probe.size = Vector2(64, 64)
	probe.set_unit(&"hero_1", true)
	probe.set_foot_anchor(Vector2(28, 54))
	probe.play_state(&"idle", true)
	_assert_eq(probe.row_index, 0, "V3-03 idle maps to row 0")
	probe.play_state(&"run", true)
	_assert_eq(probe.row_index, 1, "V3-03 run maps to row 1")
	probe.play_state(&"attack", true)
	_assert_eq(probe.row_index, 2, "V3-03 attack maps to row 2")
	probe.advance_frame(1.0)
	_assert_eq(probe.anim_state, &"idle", "V3-03 attack finishes back to idle")
	probe.play_state(&"cast", true)
	_assert_eq(probe.row_index, 2, "V3-03 cast shares row 2 attack/cast frames")
	_assert_eq(probe.anim_state, &"cast", "V3-03 cast logical state preserved")
	probe.play_state(&"defense", true)
	_assert_eq(probe.row_index, 3, "V3-03 defense maps to row 3")
	probe.play_state(&"hurt-death", true, false)
	_assert_eq(probe.row_index, 4, "V3-03 hurt-death maps to row 4")
	probe.advance_frame(3.0)
	_assert_true(probe.has_unit_sprite() and probe.frame_index == 3, "V3-03 hurt-death holds final frame without hide_after")
	probe.play_state(&"hurt-death", true, true)
	probe.advance_frame(3.0)
	_assert_true(not probe.has_unit_sprite(), "V3-03 hurt-death with hide_after clears sprite after hold")
	# Boundary clamp: extreme anchor stays inside the stage bounds.
	probe.set_unit(&"hero_1", true)
	probe.set_foot_anchor(Vector2(-999.0, 9999.0))
	_assert_true(probe.get_sprite_rect_local().position.y >= -0.01 and probe.get_foot_anchor().x >= 23.9,
		"V3-04 foot anchor clamped inside stage bounds")
	probe.queue_free()

	# FX placement: banner, float text and flash never overlap the AT bar.
	var at_bar_ctrl: Control = battle.get("_at_bar")
	var fx_layer_ctrl: Control = battle.get("_fx_layer")
	if at_bar_ctrl != null and fx_layer_ctrl != null:
		var at_bottom := at_bar_ctrl.get_global_rect().end.y
		battle.call("_spawn_banner", "INTERRUPT!")
		battle.call("_spawn_float_text", Vector2i(5, 0), "-12345", Color(1, 0.3, 0.3), 17)
		battle.call("_flash_target_cell", hero_cell)
		var found_banner_below_at := false
		var found_float_below_at := false
		for child in fx_layer_ctrl.get_children():
			if child is Label and (child as Label).text == "INTERRUPT!":
				var l := child as Label
				if l.get_global_rect().position.y >= at_bottom and absf(l.offset_left + 150.0) < 0.01:
					found_banner_below_at = true
			if child is Label and (child as Label).text == "-12345":
				if (child as Label).get_global_rect().position.y >= at_bottom:
					found_float_below_at = true
		_assert_true(found_banner_below_at, "V3-04 INTERRUPT! banner sits below AT bar without covering slots")
		_assert_true(found_float_below_at, "V3-04 float text starts below AT bar safe boundary")
		var flash_map: Dictionary = battle.get("_flash_overlays")
		_assert_true(flash_map.has(hero_cell), "V3-04 flash overlay spawned on target cell")
		if flash_map.has(hero_cell):
			var frect := (flash_map[hero_cell] as ColorRect).get_global_rect()
			var vrect := hero_tile.get_global_rect()
			_assert_true(vrect.encloses(frect) and frect.size.x < vrect.size.x, "V3-04 flash overlay restricted to unit sprite body")

	# Non-grid camp / dungeon share identical foot anchor and contact shadows.
	# V4-29: the town screen trades the 64px sprite strip for clipped portrait
	# frames inside the flush 60px nav bar, so it is checked separately below.
	var anchor_ys: Array[float] = []
	for screen_id in [&"camp", &"dungeon"]:
		var scr: Control = screens[screen_id]
		var strip := scr.get("_party_strip") as PartySpriteStrip
		_assert_true(strip != null and strip.get_stage(&"hero_1") != null, "V3-04 %s has party sprite strip" % str(screen_id))
		if strip != null:
			var st := strip.get_stage(&"hero_1")
			if st != null:
				anchor_ys.append(st.get_foot_global_position().y)
				_assert_true(st.get_shadow_node() != null and st.get_shadow_node().visible,
					"V3-04 %s hero contact shadow visible" % str(screen_id))
	if anchor_ys.size() >= 2:
		# Screens have identical top margin so their strip foot baselines match.
		_assert_true(absf(anchor_ys[0] - anchor_ys[1]) < 1.0, "V3-04 camp and dungeon foot baselines match")
	for screen_id in [&"camp", &"dungeon"]:
		var strip2 := (screens[screen_id] as Control).get("_party_strip") as PartySpriteStrip
		if strip2 != null:
			_assert_true(strip2.get_global_rect().position.x > 900.0 and strip2.get_global_rect().position.y >= 0.0,
				"V3-04 %s party strip sits inside top-right header (not off-screen)" % str(screen_id))
	# V4-29: town portrait frames live inside the flush nav bar, never spilling out.
	var town_nav := town.find_child("TownNavBar", true, false) as Control
	var town_portraits := town.find_child("TownPortraitRow", true, false) as Control
	_assert_true(town_nav != null and town_portraits != null, "V4-29 town nav bar keeps its portrait row")
	if town_nav != null and town_portraits != null:
		_assert_true(town_nav.get_global_rect().position.y <= 1.0, "V4-29 town nav bar is flush with the top edge")
		_assert_true(town_nav.get_global_rect().encloses(town_portraits.get_global_rect()),
			"V4-29 town portraits never spill out of the nav bar")
		_assert_true(town.find_child("PartySpriteStrip", true, false) == null,
			"V4-29 town screen no longer mounts the 64px party sprite strip")

	# Job-change sprite variants: warrior uses hero_1.png, mage/archer use dedicated sheets when present.
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_1", &"warrior"), "res://assets/battle/heroes/hero_1.png",
		"JOB hero_1 warrior uses default sheet")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_1", &""), "res://assets/battle/heroes/hero_1.png",
		"JOB hero_1 empty job falls back to default sheet")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_1", &"mage"), "res://assets/battle/heroes/hero_1_mage.png",
		"JOB hero_1 mage uses mage variant sheet")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_1", &"archer"), "res://assets/battle/heroes/hero_1_archer.png",
		"JOB hero_1 archer uses archer variant sheet")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_1", &"unknown_job"), "res://assets/battle/heroes/hero_1.png",
		"JOB unknown job variant falls back to default sheet")
	_assert_eq(PixelUnitSprite.sheet_path_for_unit(&"hero_9", &"mage"), PixelUnitSprite.sheet_path_for(&"hero_9"),
		"JOB non-protagonist ignores job variant path")
	for variant_job in [&"mage", &"archer"]:
		var vtex := load(PixelUnitSprite.sheet_path_for_unit(&"hero_1", variant_job)) as Texture2D
		_assert_true(vtex != null and vtex.get_width() == 256 and vtex.get_height() == 320,
			"JOB %s variant sheet exists and is 256x320" % String(variant_job))
	_assert_eq(PixelUnitSprite.sheet_path_for(&"hero_2"), "res://assets/battle/heroes/hero_2.png",
		"V4-01 companion hero_2 resolves to its own sprite sheet")

	for formal_path in [
		"res://assets/battle/heroes/hero_1.png",
		"res://assets/battle/heroes/hero_1_mage.png",
		"res://assets/battle/heroes/hero_1_archer.png",
		"res://assets/battle/heroes/hero_2.png",
	]:
		var ftex := load(formal_path) as Texture2D
		_assert_true(ftex != null, "JOB formal sheet loads: " + formal_path)
		if ftex != null:
			var fimg := ftex.get_image()
			_assert_true(fimg != null and fimg.get_width() == 256 and fimg.get_height() == 320,
				"JOB formal sheet is 256x320: " + formal_path)
			if fimg != null:
				var corners_clear := (
					fimg.get_pixel(2, 2).a < 0.05
					and fimg.get_pixel(61, 2).a < 0.05
					and fimg.get_pixel(2, 61).a < 0.05
					and fimg.get_pixel(61, 61).a < 0.05
				)
				_assert_true(corners_clear, "JOB formal sheet frame 0 corners are transparent (green screen removed): " + formal_path)
				var used := fimg.get_used_rect()
				_assert_true(used.size.y >= 40 and used.size.x >= 20, "JOB formal sheet contains visible sprite content: " + formal_path)

	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for f in _failures:
		print("FAIL: " + f)
	quit(1 if not _failures.is_empty() else 0)
