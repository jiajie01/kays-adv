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
	_assert_true(str((town.get("_summary_label") as Label).text).contains("据点"), "O-01 town header summary shown")
	var enter_btn: Button = null
	var all_town: Array[Control] = []
	_collect(town, all_town)
	for c in all_town:
		if c is Button and str(c.text) == "进入迷宫":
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

	# Dungeon: route cards + light meter fill the corridor screen.
	var dungeon: Control = screens[&"dungeon"]
	var route_box: HBoxContainer = dungeon.get("_route_box")
	_assert_eq(route_box.get_child_count(), 6, "O-01 dungeon route renders 6 node cards")
	var light_bar: ProgressBar = dungeon.get("_light_bar")
	_assert_true(light_bar.value > 0.0, "O-01 dungeon light gauge populated")
	_assert_true(str((dungeon.get("_risk_label") as Label).text).contains("遇敌倍率"), "O-01 dungeon risk label shown")
	var route_bottom := 0.0
	for card in route_box.get_children():
		route_bottom = maxf(route_bottom, (card as Control).get_global_rect().end.y)
	_assert_true(route_bottom <= 720.0, "O-01 dungeon route cards within viewport")

	# Camp & cycle: party gauges + section panels fill their screens.
	var camp: Control = screens[&"camp"]
	_assert_eq((camp.get("_party_box") as VBoxContainer).get_child_count(), 4, "O-01 camp shows 4 companion rows")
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
	_assert_eq(roster_box.get_child_count(), 7, "O-01 dashboard lists 4 allies + 3 enemies")
	var roster_rows: Dictionary = battle.get("_roster_rows")
	_assert_eq(roster_rows.size(), 7, "O-01 dashboard row cache populated")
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
	_assert_true(str((hero_row["name"] as Label).text).contains("雷恩"), "O-01 dashboard shows hero name")
	_assert_true(str((hero_row["stat"] as Label).text).contains("HP"), "O-01 dashboard shows HP/CP/stress")
	_assert_eq(int((hero_row["bar"] as ProgressBar).value), 100, "O-01 hero HP gauge starts full")
	var cell_views: Dictionary = battle.get("_cell_views")
	var hero_tile: Button = cell_views[Vector2i(1, 0)]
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

	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for f in _failures:
		print("FAIL: " + f)
	quit(1 if not _failures.is_empty() else 0)
