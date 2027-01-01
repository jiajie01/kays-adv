extends Control

## V4-24: TownHub rebuilt as "map backdrop + clickable building icons".
## V4-26: the persistent side panel is gone — the map fills the main area.
## Click a building -> the leader walks to its door -> an "enter?" prompt
## asks whether to go in -> entering swaps to the building interior view
## (interior illustration + the building's function options + leave button).
## V4-28: the header/action dock (TownHubHud), the enter prompt + interior shell
## (TownHubInterior) and the six function panels (TownHubPanels) moved into their
## own modules; this script keeps the map state machine, wiring and callbacks.
## scripts/combat/ math and the Meta/Cycle-Local save split are untouched.

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested

const MINGYUE_COMPANION_PATH := "res://data/skills/companions/hero_2.tres"
## V4-24: arrival pause before the enter prompt appears (spec: ~0.2s at the door).
const DOOR_PAUSE_SECONDS: float = 0.2
## V4-26: map stage keeps the 16:9 backdrop aspect inside the full-width main area.
const MAP_ASPECT_RATIO: float = 1280.0 / 720.0

var session: GameSession
# V4-28: split modules (header/dock, enter prompt + interior, function panels).
var _hud: TownHubHud
var _interior: TownHubInterior
var _panels: TownHubPanels
var _town_map: TownMap
var _map_wrap: Control
var _map_stage_frame: Panel
var _selected_building: StringName = &""
var _pending_building: StringName = &""
var _prompt_building: StringName = &""
var _inside_building: bool = false
var _door_pause_active: bool = false
var _map_missing_logged: bool = false
## V4-33: hint passed to GameSession.roll_new_map on each fresh expedition.
var _map_entry_nonce: int = 0


## V4-28: the split modules own the underscore state (resource pills, quest box,
## interior nodes...). Keep the old names readable for tests and callers through
## `get("_quest_box")` style access without re-duplicating the state here.
func _get(property: StringName) -> Variant:
	var key := String(property)
	if _hud != null:
		var hud_value: Variant = _hud.get_legacy(key)
		if hud_value != null:
			return hud_value
	if _interior != null:
		var interior_value: Variant = _interior.get_legacy(key)
		if interior_value != null:
			return interior_value
	if _panels != null:
		return _panels.get_legacy(key)
	return null


## V4-27: every time the town screen becomes visible again (returning from the
## dungeon / job screen), park the party leader on the gate station doorstep
## unless the player is currently inside a building interior.
func _notification(what: int) -> void:
	if what != NOTIFICATION_VISIBILITY_CHANGED:
		return
	if not is_node_ready() or not is_visible_in_tree():
		return
	if _town_map != null and not _inside_building:
		_town_map.reset_party_to_start()


func _ready() -> void:
	var root := UiBuilder.make_root(self, 6)

	# ---- V4-29 flush navigation bar: nameplate · resources + quick nav · portraits ----
	_hud = TownHubHud.new()
	_hud.build_header(self)
	UiTheme.apply_town_backdrop_frame(self)
	# The bar owns the screen's top edge, so the content margin starts below it.
	var margin := root.get_parent() as MarginContainer
	if margin != null:
		margin.add_theme_constant_override("margin_top", int(UiTheme.TOWN_NAV_HEIGHT) + 8)

	# ---- Main area (V4-26): full-width map stage OR building interior view ----
	# The old always-on side panel is removed; the map fills the content area
	# (16:9 stage centered inside the wrap) and buildings open only after the
	# player clicks them and confirms "进入".
	var content := HBoxContainer.new()
	content.name = "TownContent"
	content.add_theme_constant_override("separation", 10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(content)

	_map_wrap = Control.new()
	_map_wrap.name = "TownMapWrap"
	_map_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_wrap.clip_contents = true
	_map_wrap.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_child(_map_wrap)
	_map_wrap.resized.connect(Callable(self, "_layout_map_stage"))

	_map_stage_frame = Panel.new()
	_map_stage_frame.name = "MapStageFrame"
	_map_stage_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_stage_frame.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.TOWN_SECTION_BG, UiTheme.TOWN_EDGE.darkened(0.4), 1, 8, 0))
	_map_wrap.add_child(_map_stage_frame)

	# TownMap is declared in scenes/town/TownHub.tscn (V4-24); adopt it so the
	# scene tree carries the MapBackground stage, and fall back to building one
	# on the fly if the scene node was removed.
	var scene_map := get_node_or_null("TownMap") as TownMap
	if scene_map != null:
		scene_map.reparent(_map_wrap)
		scene_map.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_town_map = scene_map
	else:
		_town_map = TownMap.new()
		_town_map.name = "TownMap"
		_map_wrap.add_child(_town_map)
	_town_map.building_clicked.connect(Callable(self, "_on_building_clicked"))
	_town_map.get_walker().arrived.connect(Callable(self, "_on_walker_arrived"))

	_interior = TownHubInterior.new()
	_interior.build_prompt(self, _map_wrap)
	_interior.build_view(self, content)
	_panels = TownHubPanels.new()
	_panels.build(self, _interior.panel_stack)
	call_deferred("_layout_map_stage")

	# ---- Log strip + bottom action dock (primary actions + collapsed 更多 menu) ----
	_hud.build_footer(root)

	refresh()


## V4-26: map wrap fills the content area; keep the 16:9 art stage centered
## inside it so the backdrop and building anchors never stretch.
func _layout_map_stage() -> void:
	if _map_wrap == null or _town_map == null:
		return
	var w := _map_wrap.size.x
	var h := _map_wrap.size.y
	if w <= 0.0 or h <= 0.0:
		return
	var stage := Vector2(w, h)
	if w / h > MAP_ASPECT_RATIO:
		stage = Vector2(h * MAP_ASPECT_RATIO, h)
	else:
		stage = Vector2(w, w / MAP_ASPECT_RATIO)
	var origin := Vector2((w - stage.x) * 0.5, (h - stage.y) * 0.5)
	if _map_stage_frame != null:
		_map_stage_frame.position = origin
		_map_stage_frame.size = stage
	if _town_map.position != origin:
		_town_map.position = origin
	if _town_map.size != stage:
		_town_map.size = stage


func refresh() -> void:
	if session == null or _hud == null or _panels == null or _interior == null:
		return
	var st: CycleStateData = GameState.get_cycle_state()
	var tide_hint := TideResonanceSystem.town_bond_hint(session.roster, st)
	# V4-13: the stationed town (city A departure -> city B arrival) titles the hub
	# and gates which quest board rows are locally acceptable.
	var town_title := RouteTemplates.town_label(session.current_town_id) if RouteTemplates.is_valid_town(session.current_town_id) else ""
	# V4-29: nameplate line 1 = "城邦·据点", line 2 = the cycle/day readout.
	_hud.town_name_label.text = ("%s · 据点" % town_title) if town_title != "" else "据点"
	_hud.summary_label.text = "第 %d 轮回 · 第 %d 天" % [st.cycle_number, st.current_day]
	var town_quests: Array = []
	if RouteTemplates.is_valid_town(session.current_town_id):
		town_quests = (RouteTemplates.town_info(session.current_town_id) as Dictionary).get("quest_ids", [])
	# V4-23: iconized resource pills replace the slash-concatenated summary tail.
	var legacy_per := FacilitySystem.LEGACY_REP_PER_TOKEN
	_hud.gold_pill.text = "◆ 金币 %d" % st.gold
	_hud.rep_pill.text = "◆ 声望 %d" % st.reputation
	_hud.legacy_pill.text = "◆ 遗产 %d/%d" % [clampi(int(st.legacy_progress), 0, legacy_per - 1), legacy_per]
	_hud.supply_pill.text = "◆ 补给 %d" % session.get_supplies()
	_hud.load_button.disabled = not SaveManager.has_save()
	_hud.resume_button.text = "继续战斗" if session.battle_session_active else "返回迷宫"
	_hud.refresh_portraits(session.roster)
	if _town_map != null:
		_town_map.get_walker().refresh_leader(session.roster)

	var board := _panels.refresh_quest_board(session, st, town_quests)
	var upgrade_any := _panels.refresh_facilities(st)
	_sync_town_map_backdrop()
	_panels.refresh_market(session, st)
	_panels.refresh_church(st, tide_hint)
	_panels.refresh_inn(session, st)
	_panels.refresh_house(session, st, town_quests)
	_panels.refresh_gate(session, st)

	# V4-23: mingyue status bubble (weapon glow + tide bond hint).
	var bubble_lines := [_town_weapon_status_text()]
	if tide_hint != "":
		bubble_lines.append(tide_hint)
	_panels.mingyue_bubble.text = "\n".join(bubble_lines)
	_panels.mingyue_bubble.tooltip_text = _town_weapon_tooltip()

	# V4-24: building status badges (placeholder dots until icon art lands).
	var guild_badge := &""
	if bool(board.get("can_accept_any", false)) or bool(board.get("completed_any", false)):
		guild_badge = &"quest"
	_town_map.set_badge(&"guild", guild_badge)
	_town_map.set_badge(&"shop", &"upgrade" if upgrade_any else &"")
	var mingyue_unit := _mingyue_unit()
	var supply_badge := session.get_supplies() <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD \
		or bool(mingyue_unit.get("tide_apology_state", false)) or int(mingyue_unit.get("tide_weak_rounds", 0)) > 0
	_town_map.set_badge(&"inn", &"supply" if supply_badge else &"")

	# Keep the log strip to the latest 1-2 entries (full tail lives in the event log).
	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 2))
	_hud.log_label.text = "记录：%s" % ("\n".join(tail) if not tail.is_empty() else "（暂无）")

	if not _map_missing_logged:
		_map_missing_logged = true
		var missing := _town_map.missing_asset_paths()
		if not missing.is_empty():
			print("[TownHub] town art placeholders active, pending assets: %s" % ", ".join(missing))

	_apply_view_visibility()


## V4-29: the header no longer carries a shrunk city thumbnail; the stationed
## city now only swaps the map backdrop underneath the nav bar.
func _sync_town_map_backdrop() -> void:
	if session == null or _town_map == null:
		return
	_town_map.set_town(session.current_town_id)


func _mingyue_unit() -> Dictionary:
	if session == null:
		return {}
	for unit in session.roster:
		if unit is Dictionary:
			var d := unit as Dictionary
			if StringName(str(d.get("id", ""))) == TideResonanceSystem.TIDE_HERO_ID \
				or StringName(str(d.get("role", ""))) == TideResonanceSystem.TIDE_ROLE:
				return d
	return {}


func _town_weapon_status_text() -> String:
	var unit := _mingyue_unit()
	if unit.is_empty():
		return "溟月未随行 · 汤勺光效：熄灭"
	var weapon := {}
	var comp := load(MINGYUE_COMPANION_PATH) as CompanionData
	if comp != null:
		weapon = comp.weapon
	var glow_min := int(weapon.get("glow_min_supplies", TideResonanceSystem.SUPPLY_SUFFICIENT_THRESHOLD))
	if int(unit.get("tide_weak_rounds", 0)) > 0 or bool(unit.get("tide_apology_state", false)):
		return "汤勺光效：熄灭（抱勺认错）"
	if session.get_supplies() >= glow_min:
		return "汤勺光效：充盈"
	if session.get_supplies() <= TideResonanceSystem.SUPPLY_LOW_THRESHOLD:
		return "汤勺光效：熄灭"
	return "汤勺光效：微光"


func _town_weapon_tooltip() -> String:
	return "溟月武器：潮汐汤勺杖（补给 ≥%d 蓝潮微光充盈，≤%d 或示弱认错时熄灭抱勺）" % [
		TideResonanceSystem.SUPPLY_SUFFICIENT_THRESHOLD, TideResonanceSystem.SUPPLY_LOW_THRESHOLD
	]


# ---------- V4-24: town map interaction ----------
# ---------- V4-26: click map -> walk to door -> enter prompt -> interior ----------

func _building_def(building_id: StringName) -> Dictionary:
	for def in TownMap.BUILDINGS:
		if def["id"] == building_id:
			return def
	return {}


func _on_building_clicked(building_id: StringName) -> void:
	if _inside_building:
		return
	_hide_enter_prompt()
	_pending_building = building_id
	_town_map.walk_to_building(building_id)


func _on_walker_arrived() -> void:
	if _pending_building == &"" or _door_pause_active or _inside_building:
		return
	_door_pause_active = true
	# Spec: pause ~0.2s at the door, then ask whether to enter the building.
	await get_tree().create_timer(DOOR_PAUSE_SECONDS).timeout
	_door_pause_active = false
	if _pending_building != &"" and not _inside_building:
		_show_enter_prompt(_pending_building)


## Show the "是否进入【…】？" card for the building the leader just reached.
func _show_enter_prompt(building_id: StringName) -> void:
	var def := _building_def(building_id)
	if def.is_empty() or _interior == null or _interior.enter_prompt == null:
		return
	_prompt_building = building_id
	_interior.enter_prompt_label.text = "是否进入【%s】？" % str(def.get("label", building_id))
	_interior.enter_prompt_desc.text = str(def.get("desc", ""))
	_interior.enter_prompt.set_meta("building_id", building_id)
	_interior.enter_prompt.visible = true
	if _town_map != null:
		_town_map.highlight_building(building_id, true)


func _hide_enter_prompt() -> void:
	_prompt_building = &""
	if _interior != null and _interior.enter_prompt != null:
		_interior.enter_prompt.visible = false


func _on_enter_confirm() -> void:
	var bid := _prompt_building if _prompt_building != &"" else _pending_building
	if bid == &"":
		return
	_enter_building(bid)


func _on_enter_cancel() -> void:
	var was := _prompt_building if _prompt_building != &"" else _pending_building
	_hide_enter_prompt()
	_pending_building = &""
	if was != &"" and _town_map != null and was != _selected_building:
		_town_map.highlight_building(was, false)


## Enter a building: hide the map stage, show the interior view (illustration +
## function options). Direct jump used by tests and callers that skip the walk.
func _open_building_panel(building_id: StringName) -> void:
	_enter_building(building_id)


func _enter_building(building_id: StringName) -> void:
	var def := _building_def(building_id)
	if def.is_empty():
		return
	_hide_enter_prompt()
	_inside_building = true
	_pending_building = &""
	if _map_wrap != null:
		_map_wrap.visible = false
	_apply_selected_building(building_id, true)


## Leave the building interior and return to the town map.
func _on_leave_building() -> void:
	_leave_building()


func _leave_building() -> void:
	if not _inside_building:
		return
	_inside_building = false
	_pending_building = &""
	_hide_enter_prompt()
	if _selected_building != &"" and _town_map != null:
		_town_map.highlight_building(_selected_building, false)
	_selected_building = &""
	if _map_wrap != null:
		_map_wrap.visible = true
	_layout_map_stage()
	refresh()


## V4-30: left-clicking outside the top-right dropdown (and outside its two
## trigger buttons) closes it without swallowing the underlying button click.
func _input(event: InputEvent) -> void:
	if _hud == null or not _hud.more_open or not is_visible_in_tree():
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var pos := mb.position
	if _hud.more_dropdown != null and _hud.more_dropdown.get_global_rect().has_point(pos):
		return
	if _hud.nav_menu_button != null and _hud.nav_menu_button.get_global_rect().has_point(pos):
		return
	if _hud.nav_gear_button != null and _hud.nav_gear_button.get_global_rect().has_point(pos):
		return
	_hud.close_more()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	# Esc closes the open dropdown before touching enter prompts or interiors.
	if _hud != null and _hud.more_open:
		_hud.close_more()
		get_viewport().set_input_as_handled()
		return
	if _interior != null and _interior.enter_prompt != null and _interior.enter_prompt.visible:
		_on_enter_cancel()
		get_viewport().set_input_as_handled()
	elif _inside_building:
		_leave_building()
		get_viewport().set_input_as_handled()


func _apply_selected_building(building_id: StringName, refresh_after: bool = true) -> void:
	var def := _building_def(building_id)
	if def.is_empty():
		return
	if _town_map != null:
		if _selected_building != &"" and _selected_building != building_id:
			_town_map.highlight_building(_selected_building, false)
		_town_map.highlight_building(building_id, true)
	_selected_building = building_id
	_interior.panel_title.text = str(def.get("label", building_id))
	_interior.panel_desc.text = str(def.get("desc", ""))
	if refresh_after:
		refresh()
	else:
		_apply_view_visibility()


## V4-26: single source of truth for map/interior visibility. Handles the
## "layout checkers only read each control's own visible flag" rule by
## recursively hiding the whole interior subtree while on the map, and by
## restoring the dynamic fold/row bits after the recursive show indoors.
func _apply_view_visibility() -> void:
	if _interior == null or _interior.interior_panel == null:
		return
	if not _inside_building or _selected_building == &"":
		_interior.set_panel_visible(_interior.interior_panel, false)
		return
	_interior.set_panel_visible(_interior.interior_panel, true)
	for id in _panels.panels:
		if id != _selected_building:
			_interior.set_panel_visible(_panels.panels[id] as Control, false)
	if _selected_building == &"guild":
		if _panels.fold_toggle != null:
			_panels.fold_toggle.visible = _panels.fold_toggle_should_show
		for i in range(mini(_panels.quest_rows.size(), _panels.quest_row_visible.size())):
			TownHubPanels.set_row_visible(_panels.quest_rows[i], _panels.quest_row_visible[i])
	_interior.refresh_art(_building_def(_selected_building))


# ---------- panel / economy callbacks ----------

func _on_toggle_folded_quests() -> void:
	_panels.fold_open = not _panels.fold_open
	refresh()


func _on_toggle_more() -> void:
	if _hud != null:
		_hud.toggle_more()


# ---------- V4-29: quick nav callbacks (nav bar centre zone) ----------

## 地图: leave the building interior if we are inside one, otherwise just refresh.
func _on_nav_map() -> void:
	if _inside_building:
		_leave_building()
		return
	refresh()


func _on_nav_quests() -> void:
	_enter_building(&"guild")


func _on_nav_fit() -> void:
	_enter_building(&"shop")


func _on_toggle_sound() -> void:
	if _hud != null:
		_hud.toggle_sound()


func _on_buy_market_offer(offer_id: StringName) -> Dictionary:
	if session == null:
		return {"ok": false, "reason": &"null_session"}
	var st: CycleStateData = GameState.get_cycle_state()
	var res := ItemCatalog.buy_market_offer(offer_id, session.current_town_id, session, st)
	var offer_name := str(ItemCatalog.market_item_def(offer_id).get("name", offer_id))
	if bool(res.get("ok", false)):
		session.log_event("市集购买：%s（-%d 金）。" % [offer_name, int(res.get("price", 0))])
	else:
		session.log_event("市集购买失败：%s（%s）。" % [offer_name, str(res.get("reason", "unknown"))])
	refresh()
	return res


func _on_upgrade_facility(facility_id: StringName) -> void:
	var st: CycleStateData = GameState.get_cycle_state()
	var def: Dictionary = FacilitySystem.get_definition(facility_id)
	var cost := FacilitySystem.get_upgrade_cost(st, facility_id)
	if FacilitySystem.upgrade(st, facility_id):
		session.log_event("设施升级：%s → Lv.%d（花费 %d 金币）。" % [
			str(def.get("name", facility_id)), FacilitySystem.get_level(st, facility_id), cost
		])
	else:
		session.log_event("无法升级设施：%s（金币不足或已达上限）。" % str(def.get("name", facility_id)))
	refresh()


func _on_accept_quest(quest_id: StringName) -> void:
	if QuestManager.accept_quest(quest_id):
		session.log_event("接取委托：%s" % str(quest_id))
		# V4-08: route template follows the accepted quest when no run is underway.
		session.select_route(GameState.get_cycle_state())
	else:
		session.log_event("无法接取委托：%s" % str(quest_id))
	refresh()


func _on_advance_day() -> void:
	GameState.advance_days(1)
	session.log_event("在据点休整一天。")
	refresh()


func _on_enter_dungeon() -> void:
	# V3-06: returning from town mid-expedition resumes from current_node instead
	# of a free node rewind; only a fresh expedition starts before node 0.
	if not session.expedition_active:
		session.current_node = -1
		# V4-33: a fresh expedition rolls a new map seed; resuming mid-run or
		# restoring a save never re-rolls, so the map stays stable within a run.
		_map_entry_nonce += 1
		session.roll_new_map(_map_entry_nonce)
	session.expedition_active = true
	session.pending_boss_id = &""
	session.pending_encounter_id = &""
	session.log_event("进入迷宫，光照 %d，补给 %d。" % [session.light_system.light, session.get_supplies()])
	navigate.emit(&"dungeon")


func _on_cycle_summary() -> void:
	navigate.emit(&"cycle")


func _on_job_talents() -> void:
	navigate.emit(&"job")


func _on_save_game() -> void:
	if _hud != null:
		_hud.close_more()
	save_requested.emit()


func _on_load_game() -> void:
	if _hud != null:
		_hud.close_more()
	load_requested.emit()


func _on_resume_explore() -> void:
	navigate.emit(&"battle" if session.battle_session_active else &"dungeon")
