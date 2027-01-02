extends Control

## V4-37 (dungeon forest scroll): compact top status, clipped horizontal forest
## stage and a two-column bottom console (actions/supplies/log left, branch fork
## graph right). Route, node, battle, retreat, camp, supply, day and save/load
## business all stay in this screen; `DungeonStage` is presentation only.

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested
signal route_changed(route_id: StringName)

const AMBUSH_BASE_CHANCE: float = 0.3
## V4-49: a step holding `_advancing` longer than this is treated as stale and
## the guard is force-released on the next press.
const ADVANCE_GUARD_STALE_MS: int = 2000
## V4-02: the camp-node ambush pulls this encounter from data/encounters/encounters.json.
const AMBUSH_ENCOUNTER_ID: StringName = &"crag_skirmishers"

## R-04: dungeon art hooks — node icons and the side-branch preview resolve
## through these prefixes and fail soft.
const BG_DIR: String = "res://assets/dungeon/backgrounds/"
const ICON_DIR: String = "res://assets/dungeon/icons/"

## V4-37: 1280x720 bands — compact top status, clipped scroll stage, two-column
## bottom console.
const TOP_BAR_MIN_HEIGHT: float = 68.0
const STAGE_MIN_HEIGHT: float = 240.0
const LOWER_BAND_MIN_HEIGHT: float = 196.0
const ACTION_CONSOLE_MIN_WIDTH: float = 430.0
const FORK_GRAPH_MIN_WIDTH: float = 520.0
## The dungeon bar reserves room for the global sound toggle, which sits inside
## it at the bar's right end.
const PARTY_STRIP_RESERVE: float = 390.0
const NODE_CARD_MIN_HEIGHT: float = 26.0
const MAP_Z_UI: int = 2

## V4-37: four-colour dungeon HUD palette shared by the top bar, the stage frame
## and both bottom panels.
const HUD_BG: Color = Color("#13222A")
const HUD_TEAL: Color = Color("#2A4A4F")
const HUD_BRASS: Color = Color("#D9A441")
const HUD_AMBER: Color = Color("#F29D38")

var session: GameSession
var _status_label: Label
## V4-54: the top bar splits its read-out into plaques — location, calendar day and
## the active bounty — so no single raw text block has to carry all three.
var _day_label: Label
var _bounty_label: Label
var _corridor_label: Label
var _log_label: Label
var _supply_label: Label
var _camp_button: Button
var _continue_battle_button: Button
var _load_button: Button
var _rng: RandomNumberGenerator = null
var _route_box: HBoxContainer
var _route_info_label: Label
var _route_picker: HBoxContainer
var _item_box: HBoxContainer
var _graph_links_label: Label
var _stage: DungeonStage
var _party_strip: PartySpriteStrip
var _node_cards: Dictionary = {}

## V4-21: crossroad choice row (main road vs cave detour) + main-road flag.
var _side_preview_row: HBoxContainer
var _side_preview: TextureRect
var _side_preview_label: Label
var _side_choice_row: HBoxContainer
var _main_road_chosen: bool = false
var _inspected_node_index: int = -1

## V4-52:明牌斥候 choice row (first contact vs grass bypass) + the stop state
## raised by the stage's scout_detected signal.
var _scout_choice_row: HBoxContainer
var _scout_hint_label: Label
var _scout_fight_button: Button
var _scout_bypass_button: Button
var _scout_stop_open: bool = false
var _scout_stop_node: int = -1

## V4-13: one march counter per committed business step plus one-line pause cues.
var _parallax_steps: int = 0
var _pause_bubble_count: int = 0
var _pause_bubble_text: String = ""
## V4-37: re-entrancy guard shared by the advance button and the stage encounter
## signal; a committed step always resets it, whatever early return ran.
var _advancing: bool = false
## V4-49: wall-clock stamp of the step currently holding `_advancing`; the guard
## is treated as stale if a step ever fails to release it.
var _advance_started_ms: int = 0


## V4-37: single place the four-colour HUD boxes are built from.
func _hud_style(bg: Color, border: Color, border_width: int = 1, radius: int = 6, margin: int = 4) -> StyleBoxFlat:
	return UiTheme.make_style(bg, border, border_width, radius, margin)


## Every interactive control inside the dungeon console paints from the four-colour
## HUD palette, so no button falls back to the engine's grey plate.
func _style_hud_button(btn: Button, role: String = "normal") -> void:
	if btn == null:
		return
	var ivory := HUD_BRASS.lightened(0.35)
	var normal_bg := HUD_BG
	var normal_edge := HUD_TEAL
	var hover_bg := HUD_TEAL
	var hover_edge := HUD_BRASS
	var pressed_bg := HUD_TEAL
	var pressed_edge := HUD_BRASS
	var font := HUD_BRASS
	var hover_font := HUD_BRASS
	if role == "primary":
		normal_edge = HUD_AMBER
		pressed_bg = HUD_BG
		pressed_edge = HUD_AMBER
		hover_font = HUD_AMBER
	elif role == "accent":
		normal_edge = HUD_BRASS
		hover_edge = HUD_AMBER
	btn.add_theme_stylebox_override("normal", _hud_style(normal_bg, normal_edge, 1, 6, 4))
	btn.add_theme_stylebox_override("hover", _hud_style(hover_bg, hover_edge, 1, 6, 4))
	btn.add_theme_stylebox_override("pressed", _hud_style(pressed_bg, pressed_edge, 1, 6, 4))
	btn.add_theme_stylebox_override("focus", _hud_style(normal_bg, normal_edge, 1, 6, 4))
	btn.add_theme_stylebox_override("disabled", _hud_style(normal_bg, HUD_TEAL, 1, 6, 4))
	btn.add_theme_color_override("font_color", font)
	btn.add_theme_color_override("font_focus_color", font)
	btn.add_theme_color_override("font_hover_color", hover_font)
	btn.add_theme_color_override("font_pressed_color", font)
	btn.add_theme_color_override("font_disabled_color", ivory)


## V4-54: one normalised top-bar plaque. The wrapping PanelContainer owns the HUD
## frame and the label inside clips, so route/bounty titles trim instead of
## stretching the bar. `expand` marks the primary (location) plaque.
func _add_stat_plaque(parent: Control, plate_name: String, label_name: String,
		expand: bool = false, accent: bool = false, font_size: int = 11) -> Label:
	var plate := PanelContainer.new()
	plate.name = plate_name
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_SHRINK_BEGIN
	plate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override("panel", _hud_style(HUD_BG, HUD_TEAL if not accent else HUD_BRASS, 1, 5, 3))
	parent.add_child(plate)
	var row := HBoxContainer.new()
	row.name = "%sRow" % label_name
	row.add_theme_constant_override("separation", 4)
	plate.add_child(row)
	if accent:
		var spine := ColorRect.new()
		spine.name = "%sSpine" % label_name
		spine.color = HUD_BRASS
		spine.custom_minimum_size = Vector2(3, 0)
		spine.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(spine)
	var label := Label.new()
	label.name = label_name
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", HUD_BRASS if accent else HUD_BRASS.lightened(0.28))
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	return label


func _ready() -> void:
	var root := UiBuilder.make_root(self, 6)

	# ---- compact top status: bounty / current location / day ----
	var header := UiTheme.make_header(root, "森林迷宫", UiTheme.GOLD, 15)
	header.name = "DungeonTopBar"
	header.custom_minimum_size = Vector2(0, TOP_BAR_MIN_HEIGHT)
	header.add_theme_stylebox_override("panel", _hud_style(HUD_BG, HUD_BRASS, 1, 6, 4))
	# V4-54: three normalised plaques instead of one raw text block — the current
	# node (with a brass spine), the calendar day and the active bounty. Every
	# plaque clips and ellipsises, so a long title can never push the compact audio
	# control off the bar's right end.
	var legacy_title := header.get_child(0)
	header.remove_child(legacy_title)
	legacy_title.queue_free()
	var header_row := HBoxContainer.new()
	header_row.name = "StatusRow"
	header_row.add_theme_constant_override("separation", 6)
	header.add_child(header_row)
	_status_label = _add_stat_plaque(header_row, "DungeonLocationPlate", "StatusLabel", true, true, 12)
	_day_label = _add_stat_plaque(header_row, "DungeonDayPlate", "DungeonDayLabel")
	_bounty_label = _add_stat_plaque(header_row, "DungeonBountyPlate", "DungeonBountyLabel")
	var strip_reserve := Control.new()
	strip_reserve.name = "PartyStripReserve"
	strip_reserve.custom_minimum_size = Vector2(PARTY_STRIP_RESERVE, 24)
	strip_reserve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(strip_reserve)
	header.z_index = MAP_Z_UI
	_party_strip = PartySpriteStrip.attach_to_header(self, header)

	# ---- centred clipped forest scroll stage ----
	var stage_frame := PanelContainer.new()
	stage_frame.name = "HorizontalStage"
	stage_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_frame.custom_minimum_size = Vector2(0, STAGE_MIN_HEIGHT)
	stage_frame.clip_contents = true
	stage_frame.add_theme_stylebox_override("panel", _hud_style(HUD_BG, HUD_TEAL, 1, 6, 0))
	root.add_child(stage_frame)
	_stage = DungeonStage.new()
	_stage.name = "StageViewport"
	stage_frame.add_child(_stage)
	if not _stage.encounter_reached.is_connected(_on_stage_encounter_reached):
		_stage.encounter_reached.connect(_on_stage_encounter_reached)
	if not _stage.scout_detected.is_connected(_on_stage_scout_detected):
		_stage.scout_detected.connect(_on_stage_scout_detected)
	_stage.resized.connect(_on_stage_resized)

	# ---- lower band: left action/supply/log console + right branch fork graph ----
	var lower := HBoxContainer.new()
	lower.name = "DungeonLowerBand"
	lower.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower.custom_minimum_size = Vector2(0, LOWER_BAND_MIN_HEIGHT)
	lower.add_theme_constant_override("separation", 8)
	lower.z_index = MAP_Z_UI
	root.add_child(lower)

	var console := PanelContainer.new()
	console.name = "ActionConsole"
	console.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	console.size_flags_vertical = Control.SIZE_EXPAND_FILL
	console.custom_minimum_size = Vector2(ACTION_CONSOLE_MIN_WIDTH, 0)
	console.add_theme_stylebox_override("panel", _hud_style(HUD_BG, HUD_BRASS, 1, 8, 6))
	lower.add_child(console)
	var column := VBoxContainer.new()
	column.name = "ActionColumn"
	column.add_theme_constant_override("separation", 5)
	console.add_child(column)

	var actions := HBoxContainer.new()
	actions.name = "ActionBar"
	actions.add_theme_constant_override("separation", 3)
	var advance_btn := UiBuilder.add_button(actions, "前进", Callable(self, "_on_advance"), "primary")
	advance_btn.name = "AdvanceButton"
	advance_btn.tooltip_text = "前进到下一节点（消耗节点补给并推进 1 天）"
	_camp_button = UiBuilder.add_button(actions, "营地", Callable(self, "_on_camp"), "craft")
	_camp_button.name = "CampButton"
	_camp_button.tooltip_text = "营地休整"
	var retreat_btn := UiBuilder.add_button(actions, "撤退", Callable(self, "_on_retreat"), "danger")
	retreat_btn.tooltip_text = "撤退（损失 20% 本趟收益）"
	column.add_child(actions)

	var resource_row := HBoxContainer.new()
	resource_row.name = "SupplyRow"
	resource_row.add_theme_constant_override("separation", 6)
	column.add_child(resource_row)
	_supply_label = UiBuilder.add_label(resource_row, "", 12, HUD_BRASS)
	_supply_label.name = "SupplyLabel"
	_supply_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_supply_label.custom_minimum_size = Vector2(66, 0)
	_supply_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_supply_label.tooltip_text = "补给决定营火休整、洞穴支线与途经节点的消耗"
	_item_box = HBoxContainer.new()
	_item_box.name = "InventorySlots"
	_item_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_box.add_theme_constant_override("separation", 4)
	resource_row.add_child(_item_box)

	var utility := HBoxContainer.new()
	utility.name = "ActionBarSecondary"
	utility.add_theme_constant_override("separation", 3)
	column.add_child(utility)
	_continue_battle_button = UiBuilder.add_button(utility, "继续战斗", Callable(self, "_on_continue_battle"), "craft")
	_continue_battle_button.name = "ContinueBattleButton"
	_continue_battle_button.tooltip_text = "返回尚未结束的战斗"
	var back_btn := UiBuilder.add_button(utility, "返回据点", Callable(self, "_on_back_town"), "normal")
	back_btn.tooltip_text = "返回据点"
	var save_btn := UiBuilder.add_button(utility, "保存", Callable(self, "_on_save_game"), "normal")
	save_btn.name = "SaveButton"
	save_btn.tooltip_text = "保存进度"
	_load_button = UiBuilder.add_button(utility, "读取", Callable(self, "_on_load_game"), "normal")
	_load_button.name = "LoadButton"
	_load_button.tooltip_text = "读取进度"
	for btn in [advance_btn, _camp_button, retreat_btn, _continue_battle_button, back_btn, save_btn, _load_button]:
		if btn is Button:
			var hud_btn := btn as Button
			hud_btn.add_theme_font_size_override("font_size", 12)
			# Restyled after add_child so the four-colour HUD palette survives the
			# dungeon scene tone hook.
			_style_hud_button(hud_btn, "primary" if hud_btn == advance_btn else "normal")
	advance_btn.button_down.connect(Callable(self, "_on_advance_button_down"))

	_side_preview_row = HBoxContainer.new()
	_side_preview_row.name = "SideBranchPreviewRow"
	_side_preview_row.add_theme_constant_override("separation", 8)
	_side_preview_row.visible = false
	column.add_child(_side_preview_row)
	_side_preview = TextureRect.new()
	_side_preview.name = "SideBranchPreview"
	_side_preview.custom_minimum_size = Vector2(96, 32)
	_side_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_side_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_side_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side_preview_row.add_child(_side_preview)
	_side_preview_label = Label.new()
	_side_preview_label.name = "SideBranchPreviewLabel"
	_side_preview_label.add_theme_font_size_override("font_size", 11)
	_side_preview_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_side_preview_label.clip_text = true
	_side_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_preview_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side_preview_label.add_theme_color_override("font_color", HUD_BRASS.lightened(0.35))
	_side_preview_row.add_child(_side_preview_label)
	# V4-21: choice buttons appear beside the preview on an open crossroad.
	_side_choice_row = HBoxContainer.new()
	_side_choice_row.name = "SideBranchChoiceRow"
	_side_choice_row.add_theme_constant_override("separation", 6)
	_side_choice_row.visible = false
	column.add_child(_side_choice_row)

	# V4-52:明牌斥候 stop choices — first contact (normal battle) or grass bypass.
	_scout_choice_row = HBoxContainer.new()
	_scout_choice_row.name = "ScoutChoiceRow"
	_scout_choice_row.add_theme_constant_override("separation", 4)
	_scout_choice_row.visible = false
	column.add_child(_scout_choice_row)
	_scout_hint_label = Label.new()
	_scout_hint_label.name = "ScoutHintLabel"
	_scout_hint_label.add_theme_font_size_override("font_size", 11)
	_scout_hint_label.add_theme_color_override("font_color", HUD_BRASS.lightened(0.35))
	_scout_hint_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_scout_hint_label.clip_text = true
	_scout_hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_scout_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scout_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scout_choice_row.add_child(_scout_hint_label)
	_scout_fight_button = Button.new()
	_scout_fight_button.name = "ScoutFightButton"
	_scout_fight_button.text = "先手接触"
	_scout_fight_button.add_theme_font_size_override("font_size", 11)
	_scout_fight_button.pressed.connect(_on_scout_contact_chosen)
	_scout_fight_button.focus_mode = Control.FOCUS_NONE
	_scout_choice_row.add_child(_scout_fight_button)
	_style_hud_button(_scout_fight_button, "primary")
	_scout_bypass_button = Button.new()
	_scout_bypass_button.name = "ScoutBypassButton"
	_scout_bypass_button.text = "绕草丛避战"
	_scout_bypass_button.add_theme_font_size_override("font_size", 11)
	_scout_bypass_button.pressed.connect(_on_scout_bypass_chosen)
	_scout_bypass_button.focus_mode = Control.FOCUS_NONE
	_scout_choice_row.add_child(_scout_bypass_button)
	_style_hud_button(_scout_bypass_button, "accent")

	_log_label = UiBuilder.add_label(column, "", 11, HUD_BRASS.lightened(0.35))
	_log_label.name = "ExploreLog"
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_label.max_lines_visible = 1
	_log_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_log_label.clip_text = true

	# ---- right: branching node graph + route switcher ----
	var minimap := PanelContainer.new()
	minimap.name = "BranchMiniMap"
	minimap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	minimap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	minimap.custom_minimum_size = Vector2(FORK_GRAPH_MIN_WIDTH, 0)
	minimap.add_theme_stylebox_override("panel", _hud_style(HUD_BG, HUD_BRASS, 1, 8, 6))
	lower.add_child(minimap)
	var mini_box := VBoxContainer.new()
	mini_box.add_theme_constant_override("separation", 3)
	minimap.add_child(mini_box)
	_route_info_label = UiBuilder.add_label(mini_box, "", 11, HUD_BRASS)
	_route_info_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_route_info_label.clip_text = true
	_route_info_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_route_picker = HBoxContainer.new()
	_route_picker.name = "RoutePicker"
	_route_picker.add_theme_constant_override("separation", 3)
	mini_box.add_child(_route_picker)
	_corridor_label = UiBuilder.add_label(mini_box, "", 11, HUD_BRASS.lightened(0.35))
	_corridor_label.name = "NodePreview"
	_corridor_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_corridor_label.clip_text = true
	_corridor_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_route_box = HBoxContainer.new()
	_route_box.name = "NodeMapRow"
	_route_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_route_box.add_theme_constant_override("separation", 2)
	mini_box.add_child(_route_box)
	_graph_links_label = UiBuilder.add_label(mini_box, "", 11, HUD_BRASS)
	_graph_links_label.name = "GraphLinks"
	_graph_links_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_graph_links_label.clip_text = true
	_graph_links_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	reset_march_feedback()
	refresh()


## Re-anchor the scroll stage whenever its panel changes size (first layout pass).
## A resize that lands mid-glide (the crossroad side rows appear while the party
## is still gliding in) must not re-bind the stage: `refresh_stage` cancels the
## animation and snaps the scroll onto the new rest, so a running glide only gets
## its cue text refreshed and keeps gliding to the waypoint it committed.
func _on_stage_resized() -> void:
	if session == null or _stage == null:
		return
	if bool(_stage.stage_state().get("animating", false)):
		_stage.set_encounter_text(_encounter_cue())
		return
	_stage.refresh_stage(session.roster, session.dungeon_nodes, session.current_node, _encounter_cue())


## V4-37: the stage only reports that the party walked onto a hostile encounter
## point; every business transition still goes through the committed march step.
## Stale, out-of-range and skip-ahead reports are ignored, and a step that could
## not commit re-anchors the stage instead of leaving the party parked forward.
func _on_stage_encounter_reached(node_index: int) -> void:
	if session == null or _advancing or not is_visible_in_tree():
		return
	if node_index < 0 or node_index >= session.dungeon_nodes.size():
		return
	if node_index != session.current_node + 1:
		return
	var before_node := session.current_node
	_on_advance()
	if session != null and session.current_node == before_node and _stage != null:
		_stage.refresh_stage(session.roster, session.dungeon_nodes, session.current_node, _encounter_cue())


## ---------- V4-52: encounter layer (modes / bypass / bounty / history) ----------


## Feeds the stage its scout context: current supplies (hint tone), the node ids
## already bypassed or cleared in this run (their tripwires never fire again)
## and the supply-aware hint line for the forward node.
func _sync_stage_scout_context() -> void:
	if _stage == null or session == null:
		return
	var hint := ""
	var idx := session.current_node + 1
	if idx >= 0 and idx < session.dungeon_nodes.size():
		var node: Dictionary = session.dungeon_nodes[idx]
		if RouteTemplates.node_encounter_mode(node) == RouteTemplates.ENCOUNTER_MODE_SCOUT_OPTIONAL:
			hint = RouteTemplates.scout_supply_hint(node, session.get_supplies())
	_stage.set_scout_context(session.get_supplies(), _consumed_node_ids(), hint)


## Stage stopped the party at a scout tripwire: raise the light choice prompt.
func _on_stage_scout_detected(node_index: int, hint: String) -> void:
	if session == null or not is_visible_in_tree():
		return
	if node_index != session.current_node + 1:
		return
	if not _node_index_bypassable(node_index):
		if _stage != null:
			_stage.release_scout_hold()
		return
	_scout_stop_open = true
	_scout_stop_node = node_index
	_trigger_pause_bubble("斥候停步：%s" % hint)
	_refresh_all(false)


func _current_cycle_number() -> int:
	var st: CycleStateData = GameState.get_cycle_state()
	return maxi(1, int(st.cycle_number)) if st != null else 1


func _encounter_history() -> Array:
	if session == null:
		return []
	var raw: Variant = session.get_meta("encounter_history", [])
	return raw as Array if raw is Array else []


func _encounter_entry_for(node_id: String) -> Dictionary:
	if session == null or node_id.is_empty():
		return {}
	var cycle := _current_cycle_number()
	var route := str(session.route_id)
	for entry in _encounter_history():
		if entry is Dictionary:
			var d := entry as Dictionary
			if int(d.get("cycle", 0)) == cycle and str(d.get("route", "")) == route \
					and str(d.get("node", "")) == node_id:
				return d
	return {}


func _node_consumed(node_id: String) -> bool:
	return not _encounter_entry_for(node_id).is_empty()


## Node ids already bypassed or cleared this cycle on the active route.
func _consumed_node_ids() -> Array:
	var out: Array = []
	if session == null:
		return out
	var cycle := _current_cycle_number()
	var route := str(session.route_id)
	for entry in _encounter_history():
		if entry is Dictionary:
			var d := entry as Dictionary
			if int(d.get("cycle", 0)) == cycle and str(d.get("route", "")) == route:
				var nid := str(d.get("node", ""))
				if not nid.is_empty() and not out.has(nid):
					out.append(nid)
	return out


## Records a bypassed / defeated encounter in the Cycle Local history carried by
## the session (serialized into the session.json sidecar by SaveManager).
func _record_encounter_resolution(node_id: String, action: String) -> bool:
	if session == null or node_id.is_empty():
		return false
	var cycle := _current_cycle_number()
	var route := str(session.route_id)
	var hist: Array = _encounter_history().duplicate(true)
	for entry in hist:
		if entry is Dictionary:
			var d := entry as Dictionary
			if int(d.get("cycle", 0)) == cycle and str(d.get("route", "")) == route \
					and str(d.get("node", "")) == node_id:
				if action == "bypassed" and str(d.get("action", "")) != "bypassed":
					d["action"] = "bypassed"
					session.set_meta("encounter_history", hist)
					session.set_meta("bypass_count", int(session.get_meta("bypass_count", 0)) + 1)
					return true
				return false
	hist.append({"cycle": cycle, "route": route, "node": node_id, "action": action})
	session.set_meta("encounter_history", hist)
	if action == "bypassed":
		session.set_meta("bypass_count", int(session.get_meta("bypass_count", 0)) + 1)
	return true


func _bypass_plan(node: Dictionary) -> Dictionary:
	var cost := RouteTemplates.node_bypass_cost(node)
	if cost <= 0:
		return {"ok": true, "kind": "free", "amount": 0, "supplies": 0, "gold": 0, "label": "免费绕行"}
	var supplies := session.get_supplies() if session != null else 0
	if supplies >= cost:
		return {"ok": true, "kind": "supplies", "amount": cost, "supplies": cost, "gold": 0,
			"label": "补给 -%d" % cost}
	var gold_cost := RouteTemplates.bypass_gold_cost(node)
	var st: CycleStateData = GameState.get_cycle_state()
	var gold := int(st.gold) if st != null else 0
	if gold_cost > 0 and gold >= gold_cost:
		return {"ok": true, "kind": "gold", "amount": gold_cost, "supplies": 0, "gold": gold_cost,
			"label": "金币 -%d" % gold_cost}
	return {"ok": false, "kind": "", "amount": 0, "supplies": 0, "gold": 0,
		"label": "补给不足（需 %d 或 %d 金币）" % [cost, gold_cost]}


func _apply_bypass_payment(plan: Dictionary) -> void:
	if session == null or not bool(plan.get("ok", false)):
		return
	var kind := str(plan.get("kind", ""))
	if kind == "supplies":
		session.set_supplies(session.get_supplies() - int(plan.get("amount", 0)))
	elif kind == "gold":
		var st: CycleStateData = GameState.get_cycle_state()
		if st != null:
			st.gold = maxi(0, int(st.gold) - int(plan.get("amount", 0)))


## A bypassable forward node: battle/boss, mode scout_optional, can_bypass, not
## already consumed this cycle.
func _node_index_bypassable(index: int) -> bool:
	if session == null or index < 0 or index >= session.dungeon_nodes.size():
		return false
	var node: Dictionary = session.dungeon_nodes[index]
	var kind := StringName(str(node.get("kind", node.get("type", ""))))
	if kind != &"battle" and kind != &"boss":
		return false
	if RouteTemplates.node_encounter_mode(node) != RouteTemplates.ENCOUNTER_MODE_SCOUT_OPTIONAL:
		return false
	if not RouteTemplates.node_can_bypass(node):
		return false
	return not _node_consumed(str(node.get("id", "")))


func _active_quest_ids() -> Dictionary:
	var out := {}
	var st: CycleStateData = GameState.get_cycle_state()
	if st == null:
		return out
	for key in st.quest_states.keys():
		var entry: Variant = st.quest_states[key]
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		if str(d.get("status", "")) != "active":
			continue
		var qid := str(d.get("quest_id", key))
		if not qid.is_empty():
			out[qid] = true
	return out


func _node_bounty_active(node: Dictionary) -> bool:
	var qid := RouteTemplates.node_bounty_quest(node)
	if qid == &"":
		return false
	return _active_quest_ids().has(String(qid))


## Read-only encounter-layer snapshot for a node (UI + headless assertions).
func _node_mode_state(index: int) -> Dictionary:
	if session == null or index < 0 or index >= session.dungeon_nodes.size():
		return {}
	var node: Dictionary = session.dungeon_nodes[index]
	var mode := RouteTemplates.node_encounter_mode(node)
	var kind := StringName(str(node.get("kind", "")))
	var hostile := kind == &"battle" or kind == &"boss"
	var nid := str(node.get("id", ""))
	var consumed := _node_consumed(nid)
	var bypassable := _node_index_bypassable(index)
	var plan := _bypass_plan(node) if bypassable else {"ok": false, "kind": "", "amount": 0, "label": ""}
	var supplies := session.get_supplies()
	var bounty_active := _node_bounty_active(node)
	var marker := ""
	if hostile and not consumed:
		if mode == RouteTemplates.ENCOUNTER_MODE_SCOUT_OPTIONAL and RouteTemplates.node_can_bypass(node):
			marker += "⚑"
		if mode == RouteTemplates.ENCOUNTER_MODE_BOUNTY_ONLY or bounty_active:
			marker += "委"
	return {
		"index": index,
		"id": nid,
		"label": str(node.get("label", "")),
		"omen": str(node.get("omen", "")),
		"kind": str(kind),
		"mode": str(mode),
		"mode_label": RouteTemplates.encounter_mode_label(mode),
		"encounter_id": str(node.get("encounter_id", "")),
		"can_bypass": bypassable,
		"bypass_cost": RouteTemplates.node_bypass_cost(node),
		"bypass_gold_cost": RouteTemplates.bypass_gold_cost(node),
		"bypass_affordable": bool(plan.get("ok", false)),
		"bypass_payment": str(plan.get("kind", "")),
		"bypass_payment_label": str(plan.get("label", "")),
		"ambush_chance": RouteTemplates.node_ambush_chance(node),
		"ambush_chance_effective": RouteTemplates.node_ambush_chance_for(node, supplies),
		"consumed": consumed,
		"bounty_quest": str(RouteTemplates.node_bounty_quest(node)),
		"bounty_active": bounty_active,
		"marker": marker,
		"hint": RouteTemplates.scout_supply_hint(node, supplies) if mode == RouteTemplates.ENCOUNTER_MODE_SCOUT_OPTIONAL else "",
	}


## Encounter-layer state for the forward node; headless tests use this seam.
func encounter_option_state() -> Dictionary:
	if session == null:
		return {}
	var idx := session.current_node + 1
	var state := _node_mode_state(idx)
	if state.is_empty():
		state = {"index": idx, "mode": "", "can_bypass": false, "bypass_affordable": false, "marker": ""}
	state["choice_visible"] = _scout_choice_row != null and _scout_choice_row.visible
	state["stop_open"] = _scout_stop_open
	state["bypass_count"] = int(session.get_meta("bypass_count", 0))
	state["encounter_history"] = _encounter_history().duplicate(true)
	return state


func _refresh_scout_choice() -> void:
	if _scout_choice_row == null or session == null:
		return
	# The choice row only belongs to the next exploit-able node; once it is
	# consumed (bypassed / defeated) or the party moved past it, hide it.
	var idx := session.current_node + 1
	var show := _node_index_bypassable(idx)
	_scout_choice_row.visible = show
	if not show:
		_scout_stop_open = false
		return
	var state := _node_mode_state(idx)
	_scout_hint_label.text = str(state.get("hint", ""))
	_scout_hint_label.tooltip_text = "%s\n伏击风险 %d%%（基础 %d%%）" % [
		str(state.get("hint", "")),
		roundi(float(state.get("ambush_chance_effective", 0.0)) * 100.0),
		roundi(float(state.get("ambush_chance", 0.0)) * 100.0),
	]
	var pay_label := str(state.get("bypass_payment_label", ""))
	_scout_fight_button.disabled = false
	_scout_fight_button.tooltip_text = "先手接触：正常进入战斗"
	_scout_bypass_button.disabled = not bool(state.get("bypass_affordable", false))
	if bool(state.get("bypass_affordable", false)):
		_scout_bypass_button.text = "绕草丛避战（%s）" % pay_label
		_scout_bypass_button.tooltip_text = "绕行避开「%s」：%s；伏击风险 %d%%（若被识破仍进入战斗）" % [
			str(state.get("label", "")), pay_label,
			roundi(float(state.get("ambush_chance_effective", 0.0)) * 100.0),
		]
	else:
		_scout_bypass_button.text = "绕草丛避战（补给/金币不足）"
		_scout_bypass_button.tooltip_text = pay_label


func _clear_scout_stop_state() -> void:
	_scout_stop_open = false
	_scout_stop_node = -1


## First contact choice: normal battle, no bypass deduction.
func _on_scout_contact_chosen() -> void:
	if session == null or _advancing:
		return
	var idx := session.current_node + 1
	if not _node_index_bypassable(idx):
		return
	if _stage != null:
		_stage.release_scout_hold()
	_clear_scout_stop_state()
	var label := str(session.dungeon_nodes[idx].get("label", ""))
	session.set_meta("last_contact_style", "first_strike")
	session.log_event("先手接触：队伍抢在斥候示警前逼近「%s」。" % label)
	_run_march_step(false)


## Grass bypass choice: pay supplies (or gold) to slip past; a small ambush
## roll may still pull the party into the encounter (never a lethal penalty).
func _on_scout_bypass_chosen() -> void:
	if session == null or _advancing:
		return
	var idx := session.current_node + 1
	if _node_index_bypassable(idx) and bool(_bypass_plan(session.dungeon_nodes[idx]).get("ok", false)):
		if _stage != null:
			_stage.release_scout_hold()
		_clear_scout_stop_state()
	if not _run_march_step(true):
		if idx >= 0 and idx < session.dungeon_nodes.size():
			var state := _node_mode_state(idx)
			_trigger_pause_bubble("无法绕行：%s。" % str(state.get("bypass_payment_label", "补给/金币不足")))
		refresh()


func _active_town_id() -> StringName:
	if session == null:
		return &""
	var cur := session.current_node_info()
	if StringName(str(cur.get("kind", ""))) == &"town":
		var node_town := StringName(str(cur.get("town_id", "")))
		if RouteTemplates.is_valid_town(node_town):
			return node_town
	if RouteTemplates.is_valid_town(session.current_town_id):
		return session.current_town_id
	return &""


func refresh() -> void:
	_refresh_all(true)


## Rebuilds every console read-out; `reanchor_stage` snaps the scroll onto the
## session node, while a committed advance keeps its waypoint animation running.
func _refresh_all(reanchor_stage: bool) -> void:
	if session == null:
		return
	var active_town := _active_town_id()
	# V4-54: one fact per plaque — location, calendar day, bounty — instead of a
	# three-part sentence glued into a single label.
	var day_now := int(GameState.get_cycle_state().current_day)
	var location_now := _location_text()
	var bounty_now := _active_bounty_title()
	_status_label.text = "当前 %s" % location_now
	_status_label.tooltip_text = "当前节点「%s」· 第 %d 天" % [location_now, day_now]
	if _day_label != null:
		_day_label.text = "第 %d 天" % day_now
		_day_label.tooltip_text = "轮回第 %d 天（推进节点会消耗 1 天）" % day_now
	if _bounty_label != null:
		_bounty_label.text = "悬赏 %s" % bounty_now
		_bounty_label.tooltip_text = "当前悬赏：%s" % bounty_now
	if _route_info_label != null:
		var tpl := RouteTemplates.get_template(session.route_id)
		var town_suffix := ""
		if RouteTemplates.is_valid_town(active_town):
			var town_phase := "当前城邦"
			var cur_node := session.current_node_info()
			if StringName(str(cur_node.get("kind", ""))) == &"town":
				if bool(cur_node.get("departure", false)) and session.expedition_active:
					town_phase = "出发城邦"
				elif bool(cur_node.get("arrival", false)) and not session.expedition_active:
					town_phase = "抵达城邦"
			town_suffix = " · %s %s" % [town_phase, RouteTemplates.town_label(active_town)]
		var rec_quest := StringName(str(tpl.get("recommended_quest", &"")))
		var quest_note := ("推荐委托 %s" % QuestManager.get_quest_title(rec_quest)) if rec_quest != &"" else "双城委托主线"
		_route_info_label.text = "当前路线：%s（%s）%s" % [
			str(tpl.get("name", session.route_id)), quest_note, town_suffix,
		]
		var tip := str(tpl.get("description", ""))
		if RouteTemplates.is_valid_town(active_town):
			var board_names: Array[String] = []
			for qid_var in (RouteTemplates.town_info(active_town).get("quest_ids", []) as Array):
				board_names.append(QuestManager.get_quest_title(StringName(str(qid_var))))
			tip += "\n本地委托板（%s）：%s" % [RouteTemplates.town_label(active_town), "、".join(board_names)]
		_route_info_label.tooltip_text = tip
	_refresh_route_picker()
	_refresh_supply_row()
	_refresh_item_box()
	_refresh_node_preview()
	_refresh_route_cards()
	_refresh_side_preview()
	_refresh_scout_choice()
	_update_action_state()
	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)

	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 1))
	_log_label.text = "记录：" + "\n".join(tail)
	if _stage != null:
		_sync_stage_scout_context()
		if reanchor_stage:
			_stage.refresh_stage(session.roster, session.dungeon_nodes, session.current_node, _encounter_cue())
		else:
			_stage.set_encounter_text(_encounter_cue())


## Current location reads as the node underfoot, then the town/route context.
func _location_text() -> String:
	if session.current_node >= 0 and session.current_node < session.dungeon_nodes.size():
		var node := session.current_node_info()
		var label := str(node.get("label", ""))
		if not label.is_empty():
			return label
	var active_town := _active_town_id()
	if RouteTemplates.is_valid_town(active_town):
		return RouteTemplates.town_label(active_town)
	return RouteTemplates.route_label(session.route_id)


## V4-32: first active bounty title for the compact top status strip.
func _active_bounty_title() -> String:
	var st: CycleStateData = GameState.get_cycle_state()
	if st == null:
		return "无"
	for entry in st.quest_states.values():
		if entry is Dictionary and str(entry.get("status", "")) == "active":
			var title := QuestManager.get_quest_title(StringName(str(entry.get("quest_id", ""))))
			if title != "":
				return title
	return "无"


func _refresh_supply_row() -> void:
	if _supply_label == null or session == null:
		return
	_supply_label.text = "补给 %d" % session.get_supplies()
	_supply_label.add_theme_color_override("font_color",
		HUD_BRASS if session.get_supplies() > 0 else HUD_AMBER)


func _update_action_state() -> void:
	if _camp_button != null:
		_camp_button.disabled = not session.camp_resolver.can_camp(StringName(str(session.current_node_info()["kind"])))
	if _continue_battle_button != null:
		_continue_battle_button.disabled = not session.battle_session_active
	if _load_button != null:
		_load_button.disabled = not SaveManager.has_save()


## V4-32: short node preview line for the bottom-right graph panel.
func _refresh_node_preview() -> void:
	if _corridor_label == null or session == null:
		return
	var count := session.dungeon_nodes.size()
	if _inspected_node_index >= 0 and _inspected_node_index < count:
		var n: Dictionary = session.dungeon_nodes[_inspected_node_index]
		var omen := str(n.get("omen", ""))
		if omen.length() > 26:
			omen = omen.substr(0, 26) + "…"
		_corridor_label.text = "预览 %d·%s %s" % [_inspected_node_index + 1, str(n.get("label", "")), omen]
	else:
		var branch_note := " · 洞穴支线已并入" if session.side_branch_taken else ""
		_corridor_label.text = "节点 1→%d%s · 点击预览/前进" % [count, branch_note]


## V4-08: manual route picker (locked while mid-expedition to prevent node rewind).
func _refresh_route_picker() -> void:
	if _route_picker == null or session == null:
		return
	UiBuilder.clear_children(_route_picker)
	var locked := session.expedition_active and session.current_node >= 0
	var route_prefix := UiBuilder.add_label(_route_picker, "路线：", 12, HUD_BRASS.lightened(0.35))
	route_prefix.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	route_prefix.custom_minimum_size = Vector2(46, 0)
	for rid in RouteTemplates.ROUTE_ORDER:
		var short_name := str(RouteTemplates.get_template(rid).get("name", rid)).trim_suffix("线")
		var btn := UiBuilder.add_button(_route_picker, ("▶" if rid == session.route_id else "") + short_name,
			Callable(self, "_on_select_route").bind(rid), "primary" if rid == session.route_id else "normal")
		btn.add_theme_font_size_override("font_size", 11)
		btn.disabled = locked and rid != session.route_id
		_style_hud_button(btn, "primary" if rid == session.route_id else "normal")


func _on_select_route(route_id: StringName) -> void:
	if session == null or not session.set_route(route_id):
		return
	_inspected_node_index = -1
	reset_march_feedback()
	route_changed.emit(route_id)
	refresh()


## V4-08: quick-use consumables carried in the Cycle Local session inventory.
func _refresh_item_box() -> void:
	if _item_box == null or session == null:
		return
	UiBuilder.clear_children(_item_box)
	var counts := session.inventory_counts()
	var item_prefix := UiBuilder.add_label(_item_box, "道具：", 12, HUD_BRASS.lightened(0.35))
	item_prefix.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	item_prefix.autowrap_mode = TextServer.AUTOWRAP_OFF
	item_prefix.custom_minimum_size = Vector2(46, 0)
	if counts.is_empty():
		var empty_hint := UiBuilder.add_label(_item_box, "无（密室可获得道具）", 12, HUD_BRASS.lightened(0.35))
		empty_hint.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		empty_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
		return
	for item_id in ItemCatalog.ITEM_ORDER:
		var count := int(counts.get(item_id, 0))
		if count <= 0:
			continue
		var def := ItemCatalog.get_definition(item_id)
		var btn := UiBuilder.add_button(_item_box, "%s ×%d" % [str(def.get("name", item_id)), count],
			Callable(self, "_on_use_item").bind(item_id), "ally")
		btn.add_theme_font_size_override("font_size", 11)
		btn.tooltip_text = str(def.get("description", ""))
		btn.name = "ItemButton_%s" % String(item_id)
		_style_hud_button(btn, "normal")


func _on_use_item(item_id: StringName) -> void:
	if session == null:
		return
	var res := session.use_consumable(item_id)
	if not bool(res.get("ok", false)):
		session.log_event("无法使用「%s」（%s）。" % [ItemCatalog.item_name(item_id), str(res.get("reason", &"unknown"))])
		refresh()
		return
	var summary: Array[String] = []
	for entry in res.get("results", []):
		summary.append("%s HP+%d 压-%d" % [
			str(entry["unit_id"]), int(entry["hp_gain"]), int(entry["stress_relief"])
		])
	session.log_event("使用「%s」：%s" % [ItemCatalog.item_name(item_id), "，".join(summary)])
	EventBus.item_used.emit(item_id, ItemCatalog.item_name(item_id))
	refresh()


## O-01: flat visual route cards with current/visited/upcoming accents.
## V4-13: cards carry kind icons and node omens; every card stays clickable so
## the next node marches the party forward and any other node previews it.
const NODE_ICONS: Dictionary = {
	&"town": "⌂", &"battle": "⚔", &"crossroad": "⑂", &"camp": "🔥",
	&"treasure": "◈", &"shrine": "✚", &"boss": "☠", &"exit": "➤",
}

## R-04: kind -> icon texture file under ICON_DIR (missing files fall back to text glyphs).
const NODE_ICON_FILES: Dictionary = {
	&"town": "node_town.png", &"battle": "node_battle.png", &"crossroad": "node_crossroad.png",
	&"camp": "node_camp.png", &"treasure": "node_treasure.png", &"shrine": "node_shrine.png",
	&"boss": "node_boss.png", &"exit": "node_exit.png",
}


func _node_icon_texture(kind: StringName) -> Texture2D:
	var file := str(NODE_ICON_FILES.get(kind, ""))
	if file.is_empty():
		return null
	var path := ICON_DIR + file
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## R-04: node background placeholder (soft fallback keeps the preview dark).
func _node_bg_texture(node: Dictionary) -> Texture2D:
	var key := RouteTemplates.node_bg_key(node)
	if key.is_empty():
		return null
	var path := BG_DIR + key + ".png"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## ---------- V4-37: branch fork graph ----------


## Graph columns: one node per column on the main line, while the spliced cave
## detour shares a single lane right after the crossroad it branches from.
func _graph_columns() -> Array:
	var columns: Array = []
	if session == null:
		return columns
	var branch_indices := _branch_indices()
	var lane: Array[int] = []
	for i in range(session.dungeon_nodes.size()):
		if branch_indices.has(i):
			if lane.is_empty():
				columns.append(lane)
			lane.append(i)
			continue
		var single: Array[int] = [i]
		columns.append(single)
	return columns


## Indices of the cave-detour nodes spliced into the active route (empty unless
## the party already took the branch).
func _branch_indices() -> Array[int]:
	var out: Array[int] = []
	if session == null or not bool(session.side_branch_taken):
		return out
	var cross := _crossroad_index()
	if cross < 0:
		return out
	var branch_ids: Array[String] = []
	for branch_node in RouteTemplates.side_branch_nodes(session.route_id, cross):
		branch_ids.append(str(branch_node.get("id", "")))
	for i in range(session.dungeon_nodes.size()):
		if branch_ids.has(str(session.dungeon_nodes[i].get("id", ""))):
			out.append(i)
	return out


func _crossroad_index() -> int:
	if session == null:
		return -1
	for i in range(session.dungeon_nodes.size()):
		if StringName(str(session.dungeon_nodes[i].get("kind", ""))) == &"crossroad":
			return i
	return -1


## Step-by-step link list in march order, e.g. ["1→2", "2→3", …].
func _graph_links() -> Array[String]:
	var out: Array[String] = []
	if session == null:
		return out
	for i in range(1, session.dungeon_nodes.size()):
		out.append("%d→%d" % [i, i + 1])
	return out


## Whole route as one readable line; a branch lane collapses into 〔… 支线〕.
## V4-53: the node cards already print their own "1·林间" numbers, so the plain
## 1→2→3 chain under the strip was a duplicate of the row above it. Only fork
## lanes still need a line of their own ("〔2→3 支线〕"); a straight road reports
## an empty summary and the label is hidden.
func _graph_links_text() -> String:
	var parts: Array[String] = []
	for column in _graph_columns():
		var indices := column as Array
		if indices.size() <= 1:
			continue
		var seq: Array[String] = []
		for idx in indices:
			seq.append(str(int(idx) + 1))
		parts.append("〔%s 支线〕" % "→".join(seq))
	return " ".join(parts)


## Open cave detour that is still off-route: the graph can only forecast the
## lane until `take_cave_detour()` splices the branch nodes into the node list.
func _pending_branch_forecast() -> Dictionary:
	if session == null or bool(session.side_branch_taken) or _main_road_chosen:
		return {}
	var cross := _crossroad_index()
	if cross < 0 or cross < session.current_node:
		return {}
	var node := session.dungeon_nodes[cross]
	if not (node.get("side_branch") is Dictionary):
		return {}
	var branch: Dictionary = node.get("side_branch", {})
	if branch.is_empty() or bool(branch.get("locked", true)):
		return {}
	var count := RouteTemplates.side_branch_nodes(session.route_id, cross).size()
	if count <= 0:
		return {}
	var seq: Array[String] = []
	for i in range(count):
		seq.append(str(cross + 2 + i))
	return {
		"labels": seq,
		"after_node": cross + 1,
		"summary": "支线未落：〔%s〕（岔路「%s」选择后并入）" % [
			"→".join(seq), str(branch.get("label", "洞穴支线")),
		],
	}


## Read-only fork-graph state for UI assertions.
func route_graph_state() -> Dictionary:
	var columns: Array[Array] = []
	for col in _graph_columns():
		var numbers: Array[int] = []
		for idx in (col as Array):
			numbers.append(int(idx) + 1)
		columns.append(numbers)
	return {
		"columns": columns,
		"links": _graph_links(),
		"summary": _graph_links_text(),
		"branch_indices": _branch_indices(),
		"pending_branch": _pending_branch_forecast(),
		"node_count": session.dungeon_nodes.size() if session != null else 0,
	}


func stage_state() -> Dictionary:
	if _stage == null:
		return {}
	return _stage.stage_state()


func _refresh_route_cards() -> void:
	if _route_box == null or session == null:
		return
	UiBuilder.clear_children(_route_box)
	_node_cards.clear()
	if _graph_links_label != null:
		var links_text := _graph_links_text()
		var forecast := _pending_branch_forecast()
		if not forecast.is_empty():
			links_text += " " + str(forecast.get("summary", ""))
		_graph_links_label.text = links_text
		_graph_links_label.visible = not links_text.is_empty()
		_graph_links_label.tooltip_text = links_text
	for index in range(session.dungeon_nodes.size()):
		if index > 0:
			var link := Label.new()
			link.name = "NodeLink_%d" % (index - 1)
			link.text = "→"
			link.custom_minimum_size = Vector2(12, 0)
			link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			link.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			link.autowrap_mode = TextServer.AUTOWRAP_OFF
			link.mouse_filter = Control.MOUSE_FILTER_IGNORE
			link.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			UiTheme.style_label(link, 11, HUD_BRASS)
			_route_box.add_child(link)
		_route_box.add_child(_make_node_card(index))


func _make_node_card(index: int) -> Button:
	var node: Dictionary = session.dungeon_nodes[index]
	var next_node := session.current_node + 1
	var is_current := index == session.current_node
	var is_visited := index < session.current_node
	var is_next := index == next_node
	var kind := StringName(str(node.get("kind", "")))
	var icon := str(NODE_ICONS.get(kind, "·"))
	var toll := RouteTemplates.node_supplies_cost(node)
	var card := Button.new()
	card.name = "NodeCard_%d" % index
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# V4-37: keep the flat node-card height instead of letting the graph row stretch it.
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.custom_minimum_size = Vector2(0, NODE_CARD_MIN_HEIGHT)
	card.clip_text = true
	var branch: Dictionary = node.get("side_branch", {})
	if kind == &"crossroad" and not branch.is_empty():
		var branch_bg := str(branch.get("preview_bg", branch.get("bg", "bg_cave")))
		var lock_tag := "暂锁" if bool(branch.get("locked", false)) else "可探索"
		card.tooltip_text = "%s\n支线预览：%s（%s）· 背景 %s · %s" % [
			str(node.get("omen", "")), str(branch.get("label", "支线")), lock_tag,
			branch_bg, str(branch.get("unlock_hint", ""))
		]
	elif kind == &"battle" and node.has("encounter_id"):
		card.tooltip_text = "%s\n林间轻度遇敌（%s）+ 补给消耗 -%d" % [
			str(node.get("omen", "")), str(node.get("encounter_id", "")), toll
		]
	else:
		card.tooltip_text = str(node.get("omen", ""))
	# V4-21: the toll stays in the tooltip so the compact graph row never overflows.
	if toll > 0:
		card.tooltip_text = "%s\n途经补给消耗 -%d" % [card.tooltip_text, toll]
	# V4-52:明牌遇敌/委托 marker — omen, mode label and bypass terms in the tooltip
	# and a compact glyph on the card itself.
	var mode_state := _node_mode_state(index)
	var mode := StringName(str(mode_state.get("mode", "")))
	var mode_tag := str(mode_state.get("marker", ""))
	var mode_line := str(mode_state.get("mode_label", ""))
	if mode == RouteTemplates.ENCOUNTER_MODE_SCOUT_OPTIONAL:
		if bool(mode_state.get("consumed", false)):
			mode_line += " · 本趟已绕行/清理"
		elif bool(mode_state.get("can_bypass", false)):
			mode_line += "（可绕行：%s）" % str(mode_state.get("bypass_payment_label", ""))
	if bool(mode_state.get("bounty_active", false)) or mode == RouteTemplates.ENCOUNTER_MODE_BOUNTY_ONLY:
		var qid := StringName(str(mode_state.get("bounty_quest", "")))
		if qid != &"":
			var active_note := "进行中" if bool(mode_state.get("bounty_active", false)) else "未接取"
			mode_line += " · 委托 %s（%s）" % [QuestManager.get_quest_title(qid), active_note]
	if not mode_line.is_empty():
		card.tooltip_text = "%s\n遇敌标记：%s" % [card.tooltip_text, mode_line]
	# R-04: texture icon on the card; the text glyph stays as fallback prefix.
	var icon_tex := _node_icon_texture(kind)
	if icon_tex != null:
		card.icon = icon_tex
		card.expand_icon = true
	# V4-37: the flat node cap is 24px whatever the icon source; NEAREST keeps
	# the pixel outline crisp at that small size.
	card.add_theme_constant_override("icon_max_width", 24)
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var short_word := String(str(node["label"])).substr(0, mini(2, String(str(node["label"])).length()))
	card.text = "%s%s%s%d·%s" % [
		"▶" if is_current else ("✓" if is_visited else ""), mode_tag, "" if icon_tex != null else icon, index + 1, short_word,
	]
	card.tooltip_text = "%d·%s\n%s" % [index + 1, str(node["label"]), card.tooltip_text]
	# V4-37: every card stays clickable so a click can preview a far node and
	# explain the only-next-node rule; the arrows must never steal focus.
	card.disabled = false
	card.focus_mode = Control.FOCUS_NONE
	var border_col := HUD_BRASS if is_current or is_next else HUD_TEAL
	if not (is_current or is_next) and index == _inspected_node_index:
		border_col = HUD_AMBER
	var bg_col := HUD_TEAL if is_current else HUD_BG
	var bw := 2 if is_current or is_next or index == _inspected_node_index else 1
	var font_col := HUD_BRASS.lightened(0.35)
	if is_current:
		font_col = HUD_BRASS
	elif is_next:
		font_col = HUD_AMBER
	card.add_theme_stylebox_override("normal", _hud_style(bg_col, border_col, bw, 7, 2))
	card.add_theme_stylebox_override("hover", _hud_style(HUD_TEAL, border_col, 2, 7, 2))
	card.add_theme_stylebox_override("pressed", _hud_style(HUD_BG, border_col, 2, 7, 2))
	card.add_theme_stylebox_override("focus", _hud_style(bg_col, border_col, bw, 7, 2))
	card.add_theme_stylebox_override("disabled", _hud_style(bg_col, border_col, bw, 7, 2))
	card.add_theme_color_override("font_color", font_col)
	card.add_theme_color_override("font_disabled_color", font_col)
	card.add_theme_color_override("font_hover_color", HUD_BRASS)
	card.add_theme_color_override("font_pressed_color", HUD_AMBER)
	card.add_theme_color_override("font_focus_color", font_col)
	card.add_theme_font_size_override("font_size", 11)
	card.pressed.connect(Callable(self, "_on_route_card_pressed").bind(index))
	_node_cards[index] = card
	return card


## Cave side-branch preview shown inside the left console.
func _refresh_side_preview() -> void:
	if _side_preview_row == null or _side_preview == null or _side_preview_label == null or session == null:
		return
	var node: Dictionary = {}
	if _inspected_node_index >= 0 and _inspected_node_index < session.dungeon_nodes.size():
		var inspected: Dictionary = session.dungeon_nodes[_inspected_node_index]
		if StringName(str(inspected.get("kind", ""))) == &"crossroad":
			node = inspected
	if node.is_empty():
		var cur := session.current_node_info()
		if StringName(str(cur.get("kind", ""))) == &"crossroad":
			node = cur
	var branch: Dictionary = {}
	if not node.is_empty():
		branch = node.get("side_branch", {})
	if branch.is_empty():
		_side_preview_row.visible = false
		_side_preview.texture = null
		_side_preview_label.text = ""
		if _side_choice_row != null:
			_side_choice_row.visible = false
			UiBuilder.clear_children(_side_choice_row)
		return
	var bg_key := str(branch.get("preview_bg", branch.get("bg", "bg_cave")))
	if bg_key.is_empty():
		bg_key = "bg_cave"
	_side_preview.texture = _node_bg_texture({"bg_key": bg_key})
	_side_preview.tooltip_text = "洞穴支线预览背景：%s" % bg_key
	var lock_tag := "已开放" if not bool(branch.get("locked", true)) else "暂锁"
	var preview: Dictionary = branch.get("cave_preview", {}) if branch.get("cave_preview") is Dictionary else {}
	var rec_sup := maxi(0, int(preview.get("recommended_supplies", 0)))
	_side_preview_label.text = "洞穴支线预览：%s（%s）· %s · 建议补给%d%s" % [
		str(branch.get("label", "洞穴支线")), lock_tag, str(branch.get("unlock_hint", "")), rec_sup,
		"" if not bool(branch.get("locked", true)) else "（暂未开放）",
	]
	_side_preview_label.tooltip_text = "%s\n遭遇预览：%s\n解锁条件：%s" % [
		_side_preview_label.text,
		str(preview.get("encounter_hint", "洞穴遭遇占位预览")),
		str(preview.get("unlock_condition", branch.get("unlock_hint", ""))),
	]
	_side_preview_row.visible = true
	_refresh_side_choice(branch)


## V4-21: crossroad choice buttons — main road vs cave detour. Hidden when the
## branch is locked, already taken, or the main road was already chosen.
func _refresh_side_choice(branch: Dictionary) -> void:
	if _side_choice_row == null or session == null:
		return
	UiBuilder.clear_children(_side_choice_row)
	var show := not branch.is_empty() and not bool(branch.get("locked", true)) \
		and not bool(session.side_branch_taken) and not _main_road_chosen
	_side_choice_row.visible = show
	if not show:
		return
	var preview: Dictionary = branch.get("cave_preview", {}) if branch.get("cave_preview") is Dictionary else {}
	var rec_sup := maxi(0, int(preview.get("recommended_supplies", 0)))
	var road_btn := Button.new()
	road_btn.name = "MainRoadButton"
	road_btn.text = "主路"
	road_btn.tooltip_text = "主路继续"
	road_btn.add_theme_font_size_override("font_size", 11)
	road_btn.pressed.connect(_on_main_road_chosen)
	_side_choice_row.add_child(road_btn)
	_style_hud_button(road_btn, "normal")
	var cave_btn := Button.new()
	cave_btn.name = "CaveDetourButton"
	cave_btn.text = "洞穴支线（补给%d）" % rec_sup
	cave_btn.tooltip_text = "探索洞穴支线（建议补给%d）" % rec_sup
	cave_btn.add_theme_font_size_override("font_size", 11)
	cave_btn.pressed.connect(_on_cave_detour_chosen)
	_side_choice_row.add_child(cave_btn)
	_style_hud_button(cave_btn, "accent")


func _on_main_road_chosen() -> void:
	_main_road_chosen = true
	if session != null:
		session.log_event("队伍选择沿主路继续官道。")
	refresh()


func _on_cave_detour_chosen() -> void:
	if session == null:
		return
	if not session.take_cave_detour():
		_trigger_pause_bubble("洞穴支线暂不可进入（需停留在岔路节点选择）。")
		refresh()
		return
	_main_road_chosen = false
	refresh()


## V4-13: click-to-march — only the immediately next node accepts the party.
func _on_route_card_pressed(index: int) -> void:
	if session == null:
		return
	_inspected_node_index = index
	if index != session.current_node + 1:
		_trigger_pause_bubble("只能从当前节点继续前进（下一节点为第 %d 格）。" % (session.current_node + 2))
		refresh()
		return
	_on_advance()


## ---------- march feedback & pause bubble ----------


func reset_march_feedback() -> void:
	_main_road_chosen = false
	_parallax_steps = 0
	_pause_bubble_count = 0
	_pause_bubble_text = ""
	_scout_stop_open = false
	_scout_stop_node = -1
	_advancing = false
	if _stage != null and session != null and session.current_node >= 0 \
			and int(_stage.stage_state().get("node_count", -1)) == session.dungeon_nodes.size():
		_stage.move_to_waypoint(maxi(session.current_node, 0), true)


func _trigger_pause_bubble(reason: String) -> void:
	_pause_bubble_count += 1
	_pause_bubble_text = "行军暂停 · " + reason
	if session != null:
		session.log_event(_pause_bubble_text)


func march_feedback_state() -> Dictionary:
	return {
		"parallax_steps": _parallax_steps,
		"pause_bubble_count": _pause_bubble_count,
		"pause_bubble_text": _pause_bubble_text,
		"log_label_text": _log_label.text if _log_label != null else "",
	}


## V4-13: brief march flash on the departed card (pure presentation tween).
func _play_party_move(card: Control) -> void:
	if card == null or not card.is_inside_tree():
		return
	card.modulate = Color(1.55, 1.55, 1.15, 1.0)
	var tw := card.create_tween()
	tw.tween_property(card, "modulate", Color.WHITE, 0.35)


## V4-37: one committed march step. Re-entrancy is guarded here so the advance
## button and the stage `encounter_reached` signal can never interleave.
## V4-49: the guard carries a wall-clock stamp so a step that somehow never
## releases it can no longer brick the advance button for good.
func _on_advance() -> void:
	_run_march_step(false)


## V4-52: shared guarded march step. `bypass = true` attempts the grass bypass
## on the next scout node (cost + ambush roll) and skips the encounter when it
## succeeds; `bypass = false` keeps the legacy direct-battle behaviour.
func _run_march_step(bypass: bool) -> bool:
	if session == null:
		return false
	if _advancing:
		var held_ms := Time.get_ticks_msec() - _advance_started_ms
		if held_ms < ADVANCE_GUARD_STALE_MS:
			print("[march] advance ignored: step in flight (%d ms)" % held_ms)
			return false
		print("[march] advance guard stale (%d ms) -> force release" % held_ms)
	_advancing = true
	_advance_started_ms = Time.get_ticks_msec()
	print("[march] advance start: node=%d day=%d%s" % [
		session.current_node, int(GameState.get_cycle_state().current_day),
		" bypass" if bypass else "",
	])
	var ok := _perform_advance(bypass)
	_advancing = false
	print("[march] advance done: node=%d day=%d visible=%s" % [
		session.current_node, int(GameState.get_cycle_state().current_day), str(is_visible_in_tree()),
	])
	return ok


func _on_advance_button_down() -> void:
	print("[march] AdvanceButton button_down (advancing=%s)" % str(_advancing))


## V4-49 temporary probe: records where map-screen clicks land so a silent
## "advance does nothing" report can be traced to what actually got clicked.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and session != null and is_visible_in_tree():
		var vp := get_viewport()
		print("[march] map click at %s -> hovered=%s" % [
			str((event as InputEventMouseButton).position),
			str(vp.gui_get_hovered_control() if vp != null else null),
		])


func _perform_advance(bypass: bool = false) -> bool:
	if session == null:
		return false
	# V4-52: leaving a fought battle/boss node records it as cleared in the
	# Cycle Local run history (already-bypassed nodes keep their bypass tag).
	if session.current_node >= 0 and session.current_node < session.dungeon_nodes.size():
		var cleared: Dictionary = session.dungeon_nodes[session.current_node]
		var cleared_kind := StringName(str(cleared.get("kind", "")))
		if (cleared_kind == &"battle" or cleared_kind == &"boss") \
				and not _node_consumed(str(cleared.get("id", ""))):
			_record_encounter_resolution(str(cleared.get("id", "")), "defeated")
	var next_index := session.current_node + 1
	var target_node: Dictionary = {}
	if next_index >= 0 and next_index < session.dungeon_nodes.size():
		target_node = session.dungeon_nodes[next_index]
	if bypass:
		if next_index < 0 or not _node_index_bypassable(next_index):
			return false
		var plan := _bypass_plan(target_node)
		if not bool(plan.get("ok", false)):
			return false
		var chance := RouteTemplates.node_ambush_chance_for(target_node, session.get_supplies())
		if chance > 0.0 and _roll_ambush(chance):
			# Spotted while slipping through the grass: the bypass fails without
			# charging the cost and the encounter still happens (no lethal penalty).
			bypass = false
			session.log_event("绕行失败：斥候发现了草丛里的动静（伏击风险 %d%% 成真），仍被卷入遭遇！" % roundi(chance * 100.0))
		else:
			_apply_bypass_payment(plan)
			_record_encounter_resolution(str(target_node.get("id", "")), "bypassed")
			session.set_meta("last_contact_style", "grass_bypass")
			session.log_event("绕草丛避战：避开「%s」，%s（伏击风险 %d%% 未触发）。" % [
				str(target_node.get("label", "")), str(plan.get("label", "")), roundi(chance * 100.0),
			])
	session.expedition_active = true
	GameState.advance_days(1)
	# V4-13: march-flash the card we are leaving.
	var departed_card := _node_cards.get(session.current_node) as Control
	session.current_node += 1
	_parallax_steps += 1
	if _stage != null and session.current_node < session.dungeon_nodes.size():
		# V4-48: committed march steps cross the map behind a fade curtain
		# instead of gliding the whole doubled NODE_SPACING on screen.
		_stage.transition_to_waypoint(session.current_node)
	if departed_card != null:
		_play_party_move(departed_card)
	session.log_event("前进至节点 %d。" % [session.current_node + 1])

	if session.current_node >= session.dungeon_nodes.size():
		session.expedition_active = false
		session.log_event("走出迷宫，返回据点。")
		_refresh_all(false)
		navigate.emit(&"town")
		return true

	# V4-13: data-driven per-node supply toll (town endpoints cost 0).
	var node := session.current_node_info()
	if bypass:
		# V4-52: the bypass payment replaces the node toll; the encounter is skipped.
		session.log_event("队伍从草丛绕过了「%s」，未惊动斥候（已记入绕行记录）。" % str(node.get("label", "")))
		_refresh_all(false)
		return true
	var toll := RouteTemplates.node_supplies_cost(node)
	if toll > 0:
		var before_supplies := session.get_supplies()
		session.set_supplies(before_supplies - toll)
		session.log_event("途经「%s」消耗补给 %d（%d → %d）。" % [
			str(node.get("label", "")), toll, before_supplies, session.get_supplies()
		])
		if before_supplies < toll:
			_trigger_pause_bubble("补给不足（需 %d，余 %d），队伍低速前行。" % [toll, before_supplies])

	match node["kind"]:
		&"town":
			# V4-13: intercity endpoint — departure logs, arrival hands over to TownHub.
			var town_id := StringName(str(node.get("town_id", "")))
			if RouteTemplates.is_valid_town(town_id):
				session.current_town_id = town_id
			if bool(node.get("departure", false)):
				session.log_event("从%s整备出发，踏上城际官道。" % RouteTemplates.town_label(session.current_town_id))
			else:
				session.expedition_active = false
				session.log_event("抵达%s，进城休整并查看当地委托。" % RouteTemplates.town_label(session.current_town_id))
				_trigger_pause_bubble("抵达%s，本段行军结束，进城整备。" % RouteTemplates.town_label(session.current_town_id))
				_refresh_all(false)
				navigate.emit(&"town")
				return true
		&"crossroad":
			# V4-21: the cave side branch is open — choosing happens via the
			# choice row; advancing keeps the party at the crossroad either way.
			var branch: Dictionary = node.get("side_branch", {})
			if bool(branch.get("locked", false)):
				session.log_event("岔路空地：「%s」暂未开放（%s）。" % [
					str(branch.get("label", "支线")), str(branch.get("unlock_hint", ""))
				])
				_trigger_pause_bubble("岔路「%s」暂未开放，队伍原地待命。" % str(branch.get("label", "洞穴支线")))
			elif bool(session.get("side_branch_taken")):
				session.log_event("洞穴支线已并入行程，沿岔路深入洞穴。")
			else:
				session.log_event("岔路空地：「%s」已开放，可继续主路或探索洞穴支线。" % [
					str(branch.get("label", "支线"))
				])
				_trigger_pause_bubble("岔路「%s」已开放：主路继续或探索洞穴支线。" % str(branch.get("label", "洞穴支线")))
		&"battle":
			# V4-52: a node already bypassed or defeated this run never re-triggers.
			if _node_consumed(str(node.get("id", ""))):
				session.log_event("「%s」本趟已绕行/击败，队伍直接通过，不再触发遇敌。" % str(node.get("label", "")))
				_refresh_all(false)
				return true
			session.pending_boss_id = &""
			session.pending_encounter_id = StringName(str(session.current_node_info().get("encounter_id", "")))
			session.battle_session_active = false
			session.log_event("遭遇敌军，进入战斗。")
			_refresh_all(false)
			navigate.emit(&"battle")
			return true
		&"boss":
			if _node_consumed(str(node.get("id", ""))):
				session.log_event("「%s」本趟已击败，队伍直接通过。" % str(node.get("label", "")))
				_refresh_all(false)
				return true
			session.pending_boss_id = &"boss_abyss_warden"
			session.pending_encounter_id = &""
			session.battle_session_active = false
			session.log_event("抵达迷宫深处，终末守望者苏醒！")
			_refresh_all(false)
			navigate.emit(&"battle")
			return true
		&"camp":
			# V4-02: stepping into the camp node can trigger a data-driven ambush
			# battle before the party gets to rest.
			if _roll_ambush(AMBUSH_BASE_CHANCE):
				session.pending_boss_id = &""
				session.pending_encounter_id = AMBUSH_ENCOUNTER_ID
				session.battle_session_active = false
				session.log_event("队伍在营地附近遭遇伏击！")
				_refresh_all(false)
				navigate.emit(&"battle")
				return true
			session.log_event("抵达营火节点，可生火休整。")
		&"treasure":
			var st: CycleStateData = GameState.get_cycle_state()
			var gold := session.claim_treasure_gold(session.current_node, int(st.cycle_number))
			st.gold += gold
			if gold > 0:
				session.log_event("在密室获得 %d 金币（本趟收益累计 %d）。" % [gold, session.run_gold_earned])
			else:
				session.log_event("密室已被搜刮过，没有额外金币。")
			var item_id := StringName(str(session.current_node_info().get("item_id", "")))
			if ItemCatalog.is_valid_item(item_id):
				var ires := session.claim_node_item(item_id, session.current_node, int(st.cycle_number), st)
				if bool(ires["ok"]):
					var storage := "跨轮回遗物栏（Meta）" if ItemCatalog.is_relic(item_id) else "本轮回道具栏"
					session.log_event("密室取得「%s」，已存入%s。" % [ItemCatalog.item_name(item_id), storage])
				elif StringName(str(ires["reason"])) == &"already_owned":
					session.log_event("遗迹护符「%s」已在跨轮回遗物栏中。" % ItemCatalog.item_name(item_id))
		&"shrine":
			# V4-08: one-time pre-boss recovery; no extra supplies/day, once per cycle.
			var res := session.claim_shrine_recovery(GameState.get_cycle_state())
			if bool(res["ok"]):
				var heal_pct := int(round(float(res["heal_ratio"]) * 100.0))
				session.log_event("战前恢复点：全队回复 %d%% 最大 HP、降低 %d 压力（不额外消耗补给与天数）。" % [
					heal_pct, CampResolver.PRE_BOSS_STRESS_RELIEF
				])
				EventBus.shrine_restored.emit(heal_pct)
			else:
				session.log_event("战前恢复点的余辉本轮回已用尽。")
		&"exit":
			session.expedition_active = false
			session.log_event("抵达出口，返回据点。")
			_refresh_all(false)
			navigate.emit(&"town")
			return true
	_refresh_all(false)
	return true

## V4-02: rolls the camp-node ambush against the plain base chance (read-only on
## AT/board); the dungeon UI no longer scales it with any light tier.
func _roll_ambush(base_chance: float) -> bool:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()
	return _rng.randf() < base_chance


## Deterministic seeding hook for headless tests only.
func set_ambush_seed(seed_value: int) -> void:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
	_rng.seed = seed_value


func _on_save_game() -> void:
	save_requested.emit()


func _on_load_game() -> void:
	load_requested.emit()


func _on_continue_battle() -> void:
	if session.battle_session_active:
		navigate.emit(&"battle")


func _on_back_town() -> void:
	navigate.emit(&"town")


func _on_camp() -> void:
	if session.camp_resolver.can_camp(session.current_node_info()["kind"]):
		navigate.emit(&"camp")


func _on_retreat() -> void:
	var st: CycleStateData = GameState.get_cycle_state()
	var res := session.apply_retreat_settlement(st)
	session.retreats += 1
	session.log_event("主动撤退：扣除本趟收益 20%% 税款 %d 金币（据点存款不受影响，当前 %d）。" % [
		int(res["tax"]), int(res["gold_after"])
	])
	navigate.emit(&"town")


## V4-37: forward encounter cue handed to the stage silhouette + hint.
func _encounter_cue() -> String:
	if session == null or session.dungeon_nodes.is_empty():
		return ""
	var idx := session.current_node + 1
	if idx < 0 or idx >= session.dungeon_nodes.size():
		return ""
	var node: Dictionary = session.dungeon_nodes[idx]
	var kind := StringName(str(node.get("kind", "")))
	var short := str(node.get("label", ""))
	var icon := str(NODE_ICONS.get(kind, "·"))
	match kind:
		&"battle":
			var eid := StringName(str(node.get("encounter_id", "")))
			var enc := EncounterTable.get_encounter(eid)
			short = str(enc.get("name", short))
		&"boss":
			short = "终末守望者"
		&"crossroad":
			var branch: Dictionary = node.get("side_branch", {})
			short = str(branch.get("label", "岔路"))
		&"town":
			var tid := StringName(str(node.get("town_id", "")))
			if RouteTemplates.is_valid_town(tid):
				short = RouteTemplates.town_label(tid)
	return "%s %s" % [icon, short]


## Forward encounter cue text the stage currently shows (read-only seam).
func encounter_cue_text() -> String:
	return _encounter_cue()
