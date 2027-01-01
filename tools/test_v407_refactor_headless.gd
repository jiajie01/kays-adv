extends SceneTree

## V4-07 self-test: structural refactor of BattleScene into
## BattlePreviewController + BattleFXLayer. Locks the split boundary,
## legacy underscore property delegation, read-only preview guarantee,
## and exact hitstop / flash / shake / float-text / banner behaviour.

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


func _assert_false(cond: bool, label: String) -> void:
	if not cond:
		_passed += 1
	else:
		_failures.append(label)


func _run_tests() -> void:
	_test_module_boundaries()
	_test_v412_sources()
	await _test_live_contract()
	await _test_v412_ui_ux_live()
	await _test_v419_halfbody_live()
	print("Passed: %d | Failed: %d" % [_passed, _failures.size()])
	for msg in _failures:
		print("  FAIL: %s" % msg)
	quit(1 if not _failures.is_empty() else 0)


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _test_module_boundaries() -> void:
	var scene_src := _read_text("res://scripts/ui/BattleScene.gd")
	var preview_src := _read_text("res://scripts/ui/BattlePreviewController.gd")
	var fx_src := _read_text("res://scripts/ui/BattleFXLayer.gd")
	# V4-28: no line-count ceiling any more — a "1100..1450 lines" contract made
	# every battle feature a forced refactor. Assert responsibilities instead:
	# the delegate layer must route work into the modules and keep no preview
	# simulation or tween-driven FX algorithms of its own.
	_assert_false(scene_src.contains("create_tween("), "V4-28 BattleScene owns no tween-driven FX (BattleFXLayer does)")
	_assert_false(scene_src.contains("preview_order("), "V4-28 BattleScene owns no AT preview simulation (BattlePreviewController does)")
	_assert_true(fx_src.contains("create_tween("), "V4-28 BattleFXLayer owns tween-driven FX")
	_assert_true(preview_src.contains("preview_order("), "V4-28 BattlePreviewController owns AT preview simulation")
	_assert_true(scene_src.contains("BattlePreviewController.new(self)"), "V4-07 BattleScene owns preview controller")
	_assert_true(scene_src.contains("_fx_layer.set_script(BattleFXLayer)"), "V4-07 BattleScene reuses .tscn FxLayer node")
	_assert_true(preview_src.contains("class_name BattlePreviewController"), "V4-07 preview module declares global class")
	_assert_true(fx_src.contains("class_name BattleFXLayer"), "V4-07 FX module declares global class")
	# Neither presentation module may mutate combat math state.
	for forbidden in ["resolve_action(", "advance_to_next_actor(", "consume_turn(",
			"start_round_reset(", "place_unit(", "remove_unit(", "claim_battle_loot("]:
		_assert_false(preview_src.contains(forbidden), "V4-07 preview never calls %s" % forbidden)
		_assert_false(fx_src.contains(forbidden), "V4-07 FX never calls %s" % forbidden)
	for forbidden in ["on_skill_hover(", "compute_hover_at_tags(", "preview_displacement(",
			"apply_target_preview(", "build_preview_queue("]:
		_assert_true(preview_src.contains(forbidden), "V4-07 preview owns %s" % forbidden)
	for forbidden in ["on_combat_event(", "trigger_hitstop(", "spawn_float_text(",
			"spawn_banner(", "flash_target_cell(", "start_shake("]:
		_assert_true(fx_src.contains(forbidden), "V4-07 FX owns %s" % forbidden)


func _find_child_label(parent: Node, text: String) -> Label:
	for child in parent.get_children():
		if child is Label and child.text == text:
			return child as Label
	return null


## V4-12: battle interaction refactor — layout / unified battle theme / richer hover preview / typed float text.
func _test_v419_halfbody_live() -> void:
	# Source-level wiring contract.
	var scene_src := _read_text("res://scripts/ui/BattleScene.gd")
	_assert_true(scene_src.contains("res://assets/battle/halfbody/"),
		"V4-19 BattleScene references the halfbody asset directory")
	_assert_true(scene_src.contains("_halfbody_texture_for") and scene_src.contains("_refresh_halfbody"),
		"V4-19 BattleScene soft-loads the halfbody portrait by actor state")

	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	await process_frame
	var battle: Control = (main.get("screens") as Dictionary)[&"battle"]
	var session: GameSession = main.get("session")
	battle.call("reset_battle")

	var rect: TextureRect = battle.get("_halfbody_rect")
	_assert_true(rect != null, "V4-19 battle screen owns the halfbody TextureRect")
	if rect == null:
		main.queue_free()
		return
	var panel := rect.get_parent() as Control
	_assert_true(panel != null and String(panel.name) == "HalfbodyPanel",
		"V4-19 halfbody portrait sits in its own dashboard panel")
	var st: CycleStateData = (root.get_node_or_null("GameState") as Node).call("get_cycle_state")
	var prev_job := st.protagonist_job_id

	# Warrior default portrait.
	st.protagonist_job_id = &"warrior"
	session.apply_job_talents(st, false)
	battle.set("active_actor", &"hero_1")
	battle.call("_refresh_ui")
	await process_frame
	_assert_true(rect.visible and rect.texture != null, "V4-19 hero_1 warrior portrait is visible")
	_assert_true(rect.texture != null and str(rect.texture.resource_path).contains("halfbody/hero_1.png"),
		"V4-19 warrior job maps to hero_1.png")

	# Mage / archer weapon variants follow the protagonist job.
	st.protagonist_job_id = &"mage"
	session.apply_job_talents(st, false)
	battle.call("_refresh_ui")
	await process_frame
	_assert_true(rect.texture != null and str(rect.texture.resource_path).contains("hero_1_mage.png"),
		"V4-19 mage job maps to hero_1_mage.png")
	st.protagonist_job_id = &"archer"
	session.apply_job_talents(st, false)
	battle.call("_refresh_ui")
	await process_frame
	_assert_true(rect.texture != null and str(rect.texture.resource_path).contains("hero_1_archer.png"),
		"V4-19 archer job maps to hero_1_archer.png")

	# Mingyue normal vs apology state mirrors the battle sprite contract.
	battle.set("active_actor", &"hero_2")
	var states: Dictionary = battle.get("unit_states")
	states[&"hero_2"]["tide_apology_state"] = false
	states[&"hero_2"]["tide_weak_rounds"] = 0
	battle.call("_refresh_ui")
	await process_frame
	_assert_true(rect.texture != null and str(rect.texture.resource_path).contains("halfbody/hero_2.png"),
		"V4-19 hero_2 normal state maps to hero_2.png")
	states[&"hero_2"]["tide_apology_state"] = true
	battle.call("_refresh_ui")
	await process_frame
	_assert_true(rect.texture != null and str(rect.texture.resource_path).contains("hero_2_apology.png"),
		"V4-19 apology state maps to hero_2_apology.png")
	states[&"hero_2"]["tide_apology_state"] = false

	# Enemy turn falls back to the first player portrait; enemies resolve to null.
	battle.set("active_actor", &"enemy_1")
	battle.call("_refresh_ui")
	await process_frame
	_assert_true(rect.visible and rect.texture != null, "V4-19 enemy turn falls back to a player portrait")
	_assert_true(battle.call("_halfbody_texture_for", &"enemy_1") == null,
		"V4-19 enemy units have no halfbody texture")
	_assert_true(battle.call("_halfbody_texture_for", &"ghost_uid") == null,
		"V4-19 unknown unit ids resolve to null (soft load)")

	if panel != null:
		var p_rect: Rect2 = panel.get_global_rect()
		_assert_true(p_rect.size.y <= 132.0 and p_rect.position.y >= 480.0,
			"V4-19 portrait panel stays inside the bottom dashboard strip")

	# Restore the previous job so later screens see a clean state.
	st.protagonist_job_id = prev_job
	session.apply_job_talents(st, false)
	main.queue_free()
	await process_frame


func _test_v412_sources() -> void:
	var theme_src := _read_text("res://scripts/ui/UiTheme.gd")
	var bar_src := _read_text("res://scripts/ui/ATBar.gd")
	var scene_src := _read_text("res://scripts/ui/BattleScene.gd")
	var preview_src := _read_text("res://scripts/ui/BattlePreviewController.gd")
	var fx_src := _read_text("res://scripts/ui/BattleFXLayer.gd")
	for key in ["BATTLE_PANEL", "BATTLE_PANEL_ALT", "BATTLE_PANEL_DEEP", "BATTLE_EDGE",
			"battle_box(", "battle_panel_box(", "battle_slot_box(", "style_battle_button(", "make_battle_section("]:
		_assert_true(theme_src.contains(key), "V4-12 UiTheme exposes %s" % key)
	_assert_true(bar_src.contains("extends PanelContainer"), "V4-12 ATBar is a thin PanelContainer timeline")
	_assert_true(bar_src.contains("UiTheme.battle_panel_box("), "V4-12 ATBar uses shared battle panel StyleBoxFlat")
	_assert_true(bar_src.contains("UiTheme.battle_slot_box("), "V4-12 ATBar slot chips use shared battle slot StyleBoxFlat")
	_assert_true(scene_src.contains("UiTheme.style_battle_button("), "V4-12 BattleScene styles its controls with the battle theme")
	_assert_false(scene_src.contains("UiTheme.panel_box("), "V4-12 BattleScene no longer uses default panel_box")
	_assert_true(scene_src.contains("_on_toggle_log"), "V4-12 BattleScene collapses the battle log behind a toggle")
	_assert_true(scene_src.contains("lock_note"), "V4-12 BattleScene labels greyed-out reasons (CP / supplies)")
	_assert_true(preview_src.contains("preview_range_cells") and preview_src.contains("_apply_skill_range_preview"),
		"V4-12 preview module owns skill-range highlight")
	_assert_true(preview_src.contains("skill_hover_hint("), "V4-12 preview module explains hovered skill state")
	for kind in ["&\"damage\"", "&\"crit\"", "&\"back\"", "&\"wall\"", "&\"interrupt\"", "&\"supply\""]:
		_assert_true(fx_src.contains(kind), "V4-12 FX float palette defines %s kind" % kind)
	_assert_true(fx_src.contains("FLOAT_STAGGER"), "V4-12 FX float texts stagger per cell lane")
	_assert_true(fx_src.contains("_wall_pending"), "V4-12 FX tracks wall impacts from displaced events")


func _test_v412_ui_ux_live() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	await process_frame
	var battle: Control = (main.get("screens") as Dictionary)[&"battle"]
	var session: GameSession = main.get("session")
	var views: Dictionary = battle.get("_cell_views")
	var board: GridBoard = battle.get("board")
	var states: Dictionary = battle.get("unit_states")
	var at_bar: ATBar = battle.get("_at_bar")

	# ---- 1. layout: slim top HUD + thin AT timeline + enlarged grid + compact bottom ----
	var grid_top := INF
	var grid_bottom := 0.0
	var min_cell_height := INF
	for c in views:
		var r: Rect2 = (views[c] as Control).get_global_rect()
		grid_top = minf(grid_top, r.position.y)
		grid_bottom = maxf(grid_bottom, r.end.y)
		min_cell_height = minf(min_cell_height, r.size.y)
	var banner_l := battle.get("_banner_label") as Label
	var status_l := battle.get("_status_label") as Label
	_assert_true(at_bar.get_global_rect().end.y <= grid_top, "V4-12 AT timeline sits above the grid")
	_assert_true(at_bar.get_global_rect().size.y <= 36.0, "V4-12 AT timeline is thin (<= 36px tall)")
	_assert_true(min_cell_height >= 96.0, "V4-12 centre grid tiles are enlarged (>= 96px tall)")
	_assert_true(grid_bottom - grid_top >= 300.0, "V4-12 centre grid dominates the screen height")
	_assert_true(absf(status_l.get_global_rect().position.y - banner_l.get_global_rect().position.y) <= 6.0
		and status_l.get_global_rect().position.x > banner_l.get_global_rect().end.x - 1.0,
		"V4-12 banner + current-actor status share one slim top strip")
	_assert_true(status_l.text.contains("当前行动："), "V4-12 status strip highlights the current actor")
	var roster_box: VBoxContainer = battle.get("_roster_box")
	_assert_eq(roster_box.get_child_count(), 5, "V4-12 compact roster still lists 5 combatants")
	var roster_bottom := 0.0
	for row in roster_box.get_children():
		roster_bottom = maxf(roster_bottom, (row as Control).get_global_rect().end.y)
	_assert_true(roster_bottom > grid_bottom, "V4-12 roster sits below the enlarged grid")
	_assert_true(roster_bottom <= 708.5 and roster_bottom >= 520.0, "V4-12 bottom roster stays in the lower band")
	var log_label: Label = battle.get("_log_label")
	var log_toggle: Button = battle.get("_log_toggle")
	_assert_true(log_label != null and not log_label.visible, "V4-12 battle log starts collapsed")
	_assert_true(log_toggle != null and log_toggle.visible, "V4-12 battle log toggle is visible")
	if log_toggle != null and log_label != null:
		log_toggle.pressed.emit()
		_assert_true(log_label.visible, "V4-12 log toggle expands the battle log")
		log_toggle.pressed.emit()
		_assert_false(log_label.visible, "V4-12 log toggle collapses the battle log again")

	# ---- 2. unified battle StyleBoxFlat across every battle control ----
	var skill_buttons: Array = battle.get("_skill_buttons")
	var all_btns: Array = [battle.get("_attack_button"), battle.get("_guard_button"), battle.get("_scraft_button"), log_toggle]
	for b in skill_buttons:
		all_btns.append(b)
	var themed_btns := 0
	for btn in all_btns:
		var bb: Button = btn as Button
		if bb == null:
			continue
		var themed := true
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			if not (bb.get_theme_stylebox(st) is StyleBoxFlat):
				themed = false
		var norm := bb.get_theme_stylebox("normal") as StyleBoxFlat
		if themed and norm != null and norm.border_width_left == 1 and norm.bg_color.a < 1.0:
			themed_btns += 1
		else:
			_failures.append("V4-12 battle button '%s' not using translucent hairline battle style" % bb.text)
	_assert_eq(themed_btns, all_btns.size(), "V4-12 every battle button uses the unified translucent hairline StyleBoxFlat")
	var at_panel := at_bar.get_theme_stylebox("panel") as StyleBoxFlat
	_assert_true(at_panel != null and at_panel.bg_color == UiTheme.BATTLE_PANEL and at_panel.bg_color.a < 1.0
		and at_panel.border_width_left == 1, "V4-12 AT timeline uses UiTheme translucent battle panel box")
	var slot_panels: Array = at_bar.get("_slot_panels")
	_assert_true(not slot_panels.is_empty(), "V4-12 AT timeline renders slot chips")
	if not slot_panels.is_empty():
		var slot_sb: StyleBoxFlat = (slot_panels[0] as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
		_assert_true(slot_sb != null and (slot_sb.bg_color == UiTheme.BATTLE_PANEL_DEEP or slot_sb.bg_color == UiTheme.BATTLE_PANEL_ALT)
			and slot_sb.border_width_left <= 2, "V4-12 AT slot chips use shared battle slot style")

	# ---- 3. active actor emphasis (tile + AT slot + roster row) ----
	var active_uid: StringName = battle.get("active_actor")
	var active_cell: Vector2i = board.get_unit_cell(active_uid)
	var active_sb := (views[active_cell] as Button).get_theme_stylebox("normal") as StyleBoxFlat
	_assert_true(active_sb != null and active_sb.border_color == UiTheme.GOLD and active_sb.border_width_left == 3,
		"V4-12 active actor tile has thick gold border")
	var roster_rows: Dictionary = battle.get("_roster_rows")
	var active_row: Dictionary = roster_rows.get(active_uid, {})
	_assert_true(not active_row.is_empty() and str((active_row["name"] as Label).text).contains("▶"),
		"V4-12 active roster row is marked with ▶")
	if not active_row.is_empty():
		_assert_eq((active_row["name"] as Label).get_theme_color("font_color"), UiTheme.GOLD, "V4-12 active roster row name is gold")
		_assert_eq((active_row["stat"] as Label).get_theme_color("font_color"), UiTheme.TEXT, "V4-12 active roster row stats brighten")
	var other_uid: StringName = &"enemy_1" if active_uid != &"enemy_1" else &"enemy_2"
	if roster_rows.has(other_uid):
		_assert_true((roster_rows[other_uid]["name"] as Label).get_theme_color("font_color") != UiTheme.GOLD,
			"V4-12 inactive roster rows are not gold")
	var active_slot_gold := false
	for sp in slot_panels:
		var pc: PanelContainer = sp as PanelContainer
		var ssb := pc.get_theme_stylebox("panel") as StyleBoxFlat
		if bool(pc.get_meta("active", false)) and ssb != null and ssb.border_color == UiTheme.GOLD:
			active_slot_gold = true
	_assert_true(active_slot_gold, "V4-12 AT timeline marks the active actor slot in gold")

	# ---- 4. richer skill hover preview: range highlight + push arrows + AT slots ----
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	views = battle.get("_cell_views")
	var catalog: Dictionary = battle.get("_skill_catalog")
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	var v412_skills: Array[Dictionary] = [catalog[&"kai_archer_tether_shot"] as Dictionary, catalog[&"breaker_shield_bash"] as Dictionary, catalog[&"dawn_judgment_scraft"] as Dictionary]
	battle.set("skills", v412_skills)
	states[&"hero_1"]["cp"] = 100
	battle.call("_refresh_ui")
	await process_frame
	battle.call("_on_skill_hover", 1)
	await process_frame
	var range_cells: Array = battle.get("_preview_range_cells")
	_assert_true(range_cells.size() >= 10, "V4-12 skill hover highlights the reachable grid range")
	var ranged_views := 0
	var arrow_views := 0
	for c in range_cells:
		var rv: Button = views.get(c)
		if rv != null and (bool(rv.get("_preview_range_hi")) or bool(rv.get("_preview_is_destination"))):
			ranged_views += 1
		if rv != null and str(rv.get("_preview_arrow_glyph")) != "":
			arrow_views += 1
	_assert_eq(ranged_views, range_cells.size(), "V4-12 every range cell renders the range or destination highlight")
	_assert_true(arrow_views > 0, "V4-12 push skill hover draws displacement arrows on affected targets")
	var skill_hint := str((battle.get("_preview_label") as Label).text)
	_assert_true(skill_hint.contains("技能预览") and skill_hint.contains("推"), "V4-12 skill hover hint explains the push preview")
	_assert_true(not at_bar.get_highlighted_slots().is_empty(), "V4-12 skill hover marks affected AT slots")
	battle.call("_on_cell_hover", Vector2i(5, 1))
	await process_frame
	_assert_true(str((views[Vector2i(5, 1)] as Button).text).begins_with("◎"), "V4-12 cell hover marks exact AoE ring")
	_assert_true((battle.get("_preview_aoe_cells") as Array).size() > 0, "V4-12 cell hover keeps exact AoE cells")
	_assert_true((battle.get("_preview_range_cells") as Array).is_empty(), "V4-12 cell hover swaps range highlight for the exact AoE")
	_assert_true(str(battle.get("_preview_arrow")) != "", "V4-12 cell hover still shows the push/pull arrow")
	var cell_hint := str((battle.get("_preview_label") as Label).text)
	_assert_true(cell_hint.contains("范围预览") and cell_hint.contains("推") and cell_hint.contains("AoE"),
		"V4-12 cell hover hint keeps range + push details")
	battle.call("_on_skill_unhover")
	battle.call("_on_cell_unhover", Vector2i(5, 1))
	await process_frame
	var leftover_ranges := 0
	for c in views:
		if bool((views[c] as Button).get("_preview_range_hi")):
			leftover_ranges += 1
	_assert_eq(leftover_ranges, 0, "V4-12 unhover clears every range highlight")
	_assert_true((battle.get("_preview_range_cells") as Array).is_empty(), "V4-12 unhover clears preview_range_cells")
	_assert_eq(str((battle.get("_preview_label") as Label).text), "", "V4-12 unhover clears the preview hint")

	# ---- 5. grey-out reasons on skill chips (missing CP / supplies) ----
	battle.call("reset_battle")
	await process_frame
	states = battle.get("unit_states")
	battle.set("active_actor", &"hero_2")
	battle.call("_sync_skills_for_actor")
	states[&"hero_2"]["cp"] = 0
	battle.call("_refresh_ui")
	skill_buttons = battle.get("_skill_buttons")
	var cp_locked := false
	var cp_sample := ""
	for b in skill_buttons:
		var bb: Button = b as Button
		if bb.disabled and bb.text.contains("（CP 不足 0/"):
			cp_locked = true
			if bb.text.contains("溯流牵引"):
				cp_sample = bb.text
	_assert_true(cp_locked, "V4-12 CP-shortfall skill chip greys out with explicit CP reason")
	_assert_true(cp_sample.contains("溯流牵引") and cp_sample.contains("（CP 不足 0/20）"),
		"V4-12 greyed skill chip keeps its name and appends CP reason")
	states[&"hero_2"]["cp"] = 100
	session.set_supplies(0)
	battle.call("_refresh_ui")
	var supply_locked := ""
	for b in skill_buttons:
		var bb2: Button = b as Button
		if bb2.disabled and bb2.text.contains("（补给不足 0/"):
			supply_locked = bb2.text
	_assert_true(supply_locked.contains("渊沫滞留") and supply_locked.contains("（补给不足 0/1）"),
		"V4-12 supply-gated skill chip greys out with explicit supply reason")
	battle.set("active_actor", &"hero_1")
	battle.call("_sync_skills_for_actor")
	states[&"hero_1"]["cp"] = 40
	battle.call("_refresh_ui")
	var sc_btn: Button = battle.get("_scraft_button")
	_assert_true(sc_btn.disabled and sc_btn.text.contains("（CP 不足 40/100）"),
		"V4-12 S-Craft chip shows its CP shortfall reason")

	# ---- 6. typed floating text: colour + offset per kind, lane stagger ----
	battle.call("reset_battle")
	await process_frame
	var bus := root.get_node_or_null("EventBus")
	var fx_layer: Control = battle.get("_fx_layer")
	var fx: BattleFXLayer = battle.get("_fx")
	for child in fx_layer.get_children():
		fx_layer.remove_child(child)
		child.queue_free()
	var kinds := BattleFXLayer.FLOAT_KINDS
	var palette := {}
	for k in [&"damage", &"wall", &"interrupt", &"supply"]:
		_assert_true(kinds.has(k), "V4-12 float kind %s defined" % str(k))
		if kinds.has(k):
			palette[kinds[k]["color"]] = true
	_assert_eq(palette.size(), 4, "V4-12 damage / wall / interrupt / supply floats use distinct colours")
	var cell_probe := Vector2i(5, 0)
	bus.combat_event.emit({"type": &"damage", "unit_id": &"enemy_1", "amount": 7, "hp": 10, "fx_cell": cell_probe})
	bus.combat_event.emit({"type": &"displaced", "target_id": &"enemy_1", "report": {"hit_wall": true, "collided_with": &""}})
	bus.combat_event.emit({"type": &"damage", "unit_id": &"enemy_1", "amount": 4, "hp": 6, "fx_cell": cell_probe})
	bus.combat_event.emit({"type": &"cast_interrupted", "unit_id": &"enemy_1", "fx_cell": cell_probe})
	await process_frame
	var by_kind := {}
	for child in fx_layer.get_children():
		if child is Label and child.has_meta("float_kind"):
			by_kind[StringName(str(child.get_meta("float_kind")))] = child
	_assert_true(by_kind.has(&"damage"), "V4-12 damage float tagged as damage kind")
	_assert_true(by_kind.has(&"wall"), "V4-12 collision damage float tagged as wall kind")
	_assert_true(by_kind.has(&"interrupt"), "V4-12 INTERRUPT! float tagged as interrupt kind")
	var dmg_label := by_kind.get(&"damage", null) as Label
	var wall_label := by_kind.get(&"wall", null) as Label
	var int_label := by_kind.get(&"interrupt", null) as Label
	_assert_true(dmg_label != null and dmg_label.text == "-7", "V4-12 plain damage float keeps -N text")
	_assert_true(wall_label != null and wall_label.text.begins_with("撞墙 -4"), "V4-12 wall collision float reads 撞墙 -N")
	_assert_true(int_label != null and int_label.text == "INTERRUPT!", "V4-12 interrupt float text unchanged")
	if dmg_label != null and wall_label != null:
		_assert_eq(dmg_label.get_theme_color("font_color"), kinds[&"damage"]["color"], "V4-12 damage float uses damage colour")
		_assert_eq(wall_label.get_theme_color("font_color"), kinds[&"wall"]["color"], "V4-12 wall float uses wall colour")
		_assert_true(wall_label.position != dmg_label.position, "V4-12 wall float offset differs from damage float")
	if int_label != null:
		_assert_eq(int_label.get_theme_color("font_color"), kinds[&"interrupt"]["color"], "V4-12 INTERRUPT! float uses interrupt colour")
	battle.call("_spawn_float_text", cell_probe, "认错…", kinds[&"supply"]["color"], 14, &"supply")
	await process_frame
	var supply_label: Label = null
	for child in fx_layer.get_children():
		if child is Label and child.text == "认错…":
			supply_label = child as Label
	_assert_true(supply_label != null and StringName(str(supply_label.get_meta("float_kind"))) == &"supply",
		"V4-12 supply status float tagged as supply kind")
	if supply_label != null:
		_assert_eq(supply_label.get_theme_color("font_color"), kinds[&"supply"]["color"], "V4-12 supply float uses supply colour")
		if dmg_label != null:
			_assert_true(supply_label.position != dmg_label.position, "V4-12 supply float does not overlap damage float on the same cell")
	_assert_true(int((fx.float_kind_counts as Dictionary).get(&"wall", 0)) >= 1
		and int((fx.float_kind_counts as Dictionary).get(&"supply", 0)) >= 1,
		"V4-12 FX layer counts float kinds")
	bus.combat_event.emit({"type": &"damage", "unit_id": &"enemy_1", "amount": 3, "hp": 3, "fx_cell": cell_probe})
	await process_frame
	var second_dmg: Label = null
	for child in fx_layer.get_children():
		if child is Label and child.text == "-3":
			second_dmg = child as Label
	_assert_true(second_dmg != null, "V4-12 second damage float spawned on the same cell")
	if second_dmg != null and dmg_label != null:
		_assert_true(second_dmg.position != dmg_label.position, "V4-12 repeated same-kind floats stagger per-cell lanes")

	battle.call("reset_battle")
	await process_frame
	_assert_eq(fx_layer.get_child_count(), 0, "V4-12 reset_battle still clears all FX children")
	main.queue_free()
	await process_frame


func _test_live_contract() -> void:
	var main: Control = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.call("show_screen", &"battle")
	await process_frame
	var battle: Control = (main.get("screens") as Dictionary)[&"battle"]

	var preview = battle.get("_preview")
	var fx = battle.get("_fx")
	_assert_true(preview != null and preview is BattlePreviewController,
		"V4-07 battle hosts BattlePreviewController")
	_assert_true(fx != null and fx is BattleFXLayer, "V4-07 battle hosts BattleFXLayer")
	_assert_eq(battle.get("_fx_layer"), fx, "V4-07 _fx_layer delegates to BattleFXLayer")
	_assert_eq((battle.get("_fx_layer") as Control).name, "FxLayer", "V4-07 FxLayer node name preserved from .tscn")
	var battle_rect: Rect2 = battle.get_global_rect()
	_assert_true((battle.get("_fx_layer") as Control).get_global_rect().size.is_equal_approx(battle_rect.size),
		"V4-07 FxLayer still covers the full battle screen")

	# ---- legacy underscore property delegation (read/write both directions) ----
	var preview_cases := {
		"_hovered_skill_index": 0,
		"_last_hovered_skill_index": 2,
		"_hovered_cell": Vector2i(5, 1),
		"_preview_aoe_cells": [Vector2i(5, 1), Vector2i(5, 0)] as Array[Vector2i],
		"_preview_arrow": "→",
		"_preview_wall_damage": 7,
		"_preview_destination": Vector2i(6, 1),
	}
	for key in preview_cases:
		battle.set(key, preview_cases[key])
		_assert_eq(battle.get(key), preview_cases[key], "V4-07 legacy %s write/read via _set/_get" % key)
		_assert_eq(preview.get(key.trim_prefix("_")), preview_cases[key],
			"V4-07 legacy %s syncs into BattlePreviewController" % key)
	battle.set("_hover_at_tags", {"hero_1": ["DELAY"] as Array[String]})
	_assert_eq((battle.get("_hover_at_tags") as Dictionary).size(), 1,
		"V4-07 legacy _hover_at_tags write/read via _set/_get")
	_assert_eq((preview.get("hover_at_tags") as Dictionary).size(), 1,
		"V4-07 legacy _hover_at_tags syncs into BattlePreviewController")

	var fx_cases := {
		"_damage_fx_count": 11,
		"_interrupt_fx_count": 3,
		"_hitstop_count": 9,
		"_shake_count": 9,
		"_hitstop_batch_running": true,
		"_hitstop_active": true,
		"_hitstop_pending_duration": 0.06,
		"_hitstop_pending_amplitude": 3.0,
		"_last_hitstop_duration": 0.06,
		"_shake_origin": Vector2(4, 8),
		"_shake_running": true,
		"_float_text_spawn_count": 5,
		"_last_float_text_cell": Vector2i(5, 0),
		"_crit_fx_count": 2,
		"_back_attack_fx_count": 1,
	}
	for key in fx_cases:
		battle.set(key, fx_cases[key])
		_assert_eq(battle.get(key), fx_cases[key], "V4-07 legacy %s write/read via _set/_get" % key)
		_assert_eq(fx.get(key.trim_prefix("_")), fx_cases[key],
			"V4-07 legacy %s syncs into BattleFXLayer" % key)
	battle.set("_last_fx_event", {"type": &"damage"})
	_assert_eq((battle.get("_last_fx_event") as Dictionary).get("type"), &"damage",
		"V4-07 legacy _last_fx_event syncs into BattleFXLayer")
	fx.call("cancel_transients")
	_assert_false(bool(battle.get("_hitstop_active")), "V4-07 cancel_transients clears hitstop_active")
	_assert_false(bool(battle.get("_hitstop_batch_running")), "V4-07 cancel_transients clears hitstop batch")
	_assert_eq((battle.get("_flash_overlays") as Dictionary).size(), 0,
		"V4-07 cancel_transients clears delegated flash overlays")

	# ---- read-only preview behaviour unchanged ----
	battle.call("_clear_target_preview")
	var board: GridBoard = battle.get("board")
	var queue: ATQueue = battle.get("at_queue")
	(battle.get("unit_states") as Dictionary)[battle.get("active_actor")]["cp"] = 100
	battle.call("_refresh_ui")
	await process_frame
	var occupants_before := str(board._occupants)
	var at_before := str(queue.preview_order(8))
	var states_before := str(battle.get("unit_states"))
	var skill_btn: Button = (battle.get("_skill_buttons") as Array)[0]
	skill_btn.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(int(battle.get("_hovered_skill_index")), 0,
		"V4-07 skill hover drives delegated preview state")
	_assert_true(str((battle.get("_preview_label") as Label).text).contains("技能预览"),
		"V4-07 skill hover keeps coordinated skill preview hint")
	var target_view: Button = (battle.get("_cell_views") as Dictionary)[Vector2i(5, 1)]
	target_view.emit_signal("mouse_entered")
	await process_frame
	_assert_eq(battle.get("_hovered_cell"), Vector2i(5, 1), "V4-07 cell hover updates delegated hovered_cell")
	_assert_true((battle.get("_preview_aoe_cells") as Array).size() > 0, "V4-07 cell hover computes AoE ring")
	_assert_true((battle.get("_hover_at_tags") as Dictionary).size() > 0, "V4-07 cell hover computes AT preview tags")
	_assert_eq(str(board._occupants), occupants_before, "V4-07 preview never mutates board occupancy")
	_assert_eq(str(queue.preview_order(8)), at_before, "V4-07 preview never mutates live ATQueue")
	_assert_eq(str(battle.get("unit_states")), states_before, "V4-07 preview never mutates unit_states")
	target_view.emit_signal("mouse_exited")
	skill_btn.emit_signal("mouse_exited")
	await process_frame
	_assert_eq((battle.get("_hover_at_tags") as Dictionary).size(), 0, "V4-07 unhover clears AT tags")
	_assert_eq(str((battle.get("_preview_label") as Label).text), "", "V4-07 unhover clears preview label")

	# ---- FX behaviour unchanged ----
	var bus := root.get_node_or_null("EventBus")
	var fx_layer: Control = battle.get("_fx_layer")
	# Isolate visual children from earlier battle turns while preserving FX counters.
	for child in fx_layer.get_children():
		fx_layer.remove_child(child)
		child.queue_free()
	var hitstop_before := int(battle.get("_hitstop_count"))
	var damage_before := int(battle.get("_damage_fx_count"))
	var crit_before := int(battle.get("_crit_fx_count"))
	var back_before := int(battle.get("_back_attack_fx_count"))
	bus.combat_event.emit({"type": &"damage", "unit_id": &"enemy_1", "amount": 13,
		"hp": 11, "crit": true, "back_attack": true, "fx_cell": Vector2i(5, 0)})
	# on_combat_event is fully synchronous: assert the hitstop window / flash state
	# right away. Awaiting a frame first makes these assertions flaky on slow or
	# loaded machines, where one frame can outlast the 0.1s hitstop duration.
	_assert_true(bool(battle.get("_hitstop_active")), "V4-07 hitstop window active right after damage")
	_assert_true((battle.get("_flash_overlays") as Dictionary).has(Vector2i(5, 0)),
		"V4-07 target flash overlay present during hitstop")
	var dmg_label := _find_child_label(fx_layer, "-13")
	_assert_true(dmg_label != null, "V4-07 damage float text spawned on FxLayer")
	_assert_true(_find_child_label(fx_layer, "CRIT!") != null, "V4-07 CRIT! float text spawned")
	_assert_true(_find_child_label(fx_layer, "背击!") != null, "V4-07 背击! float text spawned")
	var frozen_pos := Vector2.ZERO
	if dmg_label != null:
		frozen_pos = dmg_label.position
	await process_frame
	_assert_eq(int(battle.get("_hitstop_count")), hitstop_before + 1, "V4-07 damage triggers hitstop")
	_assert_eq(int(battle.get("_damage_fx_count")), damage_before + 1, "V4-07 damage FX counted")
	_assert_eq(int(battle.get("_crit_fx_count")), crit_before + 1, "V4-07 crit FX counted")
	_assert_eq(int(battle.get("_back_attack_fx_count")), back_before + 1, "V4-07 back-attack FX counted")
	if dmg_label != null:
		_assert_eq(dmg_label.position, frozen_pos, "V4-07 float text frozen during hitstop")
	await create_timer(0.09).timeout
	_assert_false(bool(battle.get("_hitstop_active")), "V4-07 hitstop ends after duration")
	_assert_eq((battle.get("_flash_overlays") as Dictionary).size(), 0, "V4-07 flash cleared after hitstop")
	await create_timer(0.32).timeout
	_assert_false(bool(battle.get("_shake_running")), "V4-07 shake finishes cleanly")

	for child in fx_layer.get_children():
		fx_layer.remove_child(child)
		child.queue_free()
	var interrupt_before := int(battle.get("_interrupt_fx_count"))
	bus.combat_event.emit({"type": &"cast_interrupted", "unit_id": &"enemy_1", "fx_cell": Vector2i(5, 0)})
	await process_frame
	_assert_eq(int(battle.get("_interrupt_fx_count")), interrupt_before + 1, "V4-07 cast_interrupted counted")
	var banner_ok := false
	for child in fx_layer.get_children():
		if child is Label and child.text == "INTERRUPT!":
			if absf(child.offset_left + 150.0) < 0.01 and absf(child.offset_right - 150.0) < 0.01:
				banner_ok = true
	_assert_true(banner_ok, "V4-07 INTERRUPT! banner spawned with symmetric centering on FxLayer")

	battle.call("reset_battle")
	await process_frame
	_assert_eq(fx_layer.get_child_count(), 0, "V4-07 reset_battle clears leftover FX nodes")
	_assert_false(bool(battle.get("_hitstop_active")), "V4-07 reset_battle clears hitstop_active")
	main.queue_free()
	await process_frame
