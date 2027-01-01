extends Control

signal navigate(screen_id: StringName)
signal save_requested
signal load_requested
signal route_changed(route_id: StringName)

const AMBUSH_BASE_CHANCE: float = 0.3
## V4-02: light-caused camp ambush pulls this encounter from data/encounters/encounters.json.
const AMBUSH_ENCOUNTER_ID: StringName = &"crag_skirmishers"

## R-04: dungeon art hooks — placeholder backgrounds, node icons and party
## portraits all resolve through these prefixes and fail soft to text glyphs.
const BG_DIR: String = "res://assets/dungeon/backgrounds/"
const ICON_DIR: String = "res://assets/dungeon/icons/"
const PORTRAIT_DIR: String = "res://assets/dungeon/portraits/"
## R-04: unit-id -> portrait file. Mingyue (hero_2) lands as mingyue.png.
const PORTRAIT_FILES: Dictionary = {
	&"hero_1": "hero_1.png",
	&"hero_2": "mingyue.png",
}

var session: GameSession
var _status_label: Label
var _corridor_label: Label
var _log_label: Label
var _camp_button: Button
var _continue_battle_button: Button
var _load_button: Button
var _rng: RandomNumberGenerator = null
var _route_box: HBoxContainer
var _route_info_label: Label
var _route_picker: HBoxContainer
var _item_box: HBoxContainer
var _light_bar: ProgressBar
var _risk_label: Label
var _party_strip: PartySpriteStrip
var _bg_banner: TextureRect

## V4-20 batch2 art wiring: light-tier darkness vignette + torch halo (soft load, linear filter).
const LIGHTING_DIR := "res://assets/dungeon/lighting/"
const VIGNETTE_ALPHA := {"bright": 0.0, "dim": 0.32, "dark": 0.62}
var _vignette_rect: TextureRect
var _torch_halo_rect: TextureRect
var _party_portrait_row: HBoxContainer
var _side_preview_row: HBoxContainer
var _side_preview: TextureRect
var _side_preview_label: Label
## V4-21: crossroad choice row (main road vs cave detour) + main-road flag.
var _side_choice_row: HBoxContainer
var _main_road_chosen: bool = false
var _inspected_node_index: int = -1
## Pure presentation march/parallax feedback (no extra scene nodes).
const PARALLAX_SCALE_FROM: Vector2 = Vector2(1.06, 1.03)
const PARALLAX_DURATION: float = 0.32
const PARALLAX_OFFSET_CYCLE: PackedFloat32Array = [-6.0, -2.0, 2.0, 6.0]
var _parallax_steps: int = 0
var _parallax_offset_x: float = 0.0
var _pause_bubble_count: int = 0
var _pause_bubble_text: String = ""
var _parallax_tween: Tween = null


## V4-32: dark-dungeon horizontal exploration stage + bottom-right branching minimap.
## Layout (1280x720): slim top status strip, central side-scrolling stage (fog,
## party silhouettes left, enemy shadow right, torch light), bottom-left actions
## and compact inventory/log, bottom-right 1->7 node map with route switcher.
## Legacy field/node names stay intact for the existing headless contracts.
const STAGE_HERO_DIR := "res://assets/battle/heroes/"
const STAGE_ENEMY_DIR := "res://assets/battle/enemies/"
const MAP_Z_UI: int = 2
const STAGE_FRAME_RECT: Rect2 = Rect2(0, 0, 64, 64)
var _stage_overlay: Control
var _party_silhouette_row: HBoxContainer
var _encounter_shadow: TextureRect
var _encounter_hint_label: Label
var _node_preview_label: Label


func _ready() -> void:
	var root := UiBuilder.make_root(self, 6)

	# ---- top slim status bar: 光照 / 补给 / 火把 / 遇敌倍率 / 悬赏 / 当前位置 ----
	var header := UiTheme.make_header(root, "森林迷宫", UiTheme.GOLD, 15)
	_status_label = header.get_child(0)
	var header_row := HBoxContainer.new()
	header_row.name = "StatusRow"
	header_row.add_theme_constant_override("separation", 6)
	header.remove_child(_status_label)
	header.add_child(header_row)
	header_row.add_child(_status_label)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_status_label.clip_text = true
	UiTheme.style_label(_status_label, 12, UiTheme.TEXT)
	var strip_reserve := Control.new()
	strip_reserve.name = "PartyStripReserve"
	strip_reserve.custom_minimum_size = Vector2(140, 24)
	strip_reserve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(strip_reserve)
	header.z_index = MAP_Z_UI
	_party_strip = PartySpriteStrip.attach_to_header(self, header)

	# ---- central horizontal stage (about 66% height) ----
	var stage := PanelContainer.new()
	stage.name = "HorizontalStage"
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.clip_contents = true
	stage.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.PANEL_DARK, UiTheme.DUNGEON_EDGE.darkened(0.45), 1, 0, 0))
	root.add_child(stage)
	# V4-32: ambient forest silhouette fills the stage behind the current-node
	# banner, so the horizontal viewport is never an empty black canvas.
	var base_path := BG_DIR + "bg_forest_1.png"
	if ResourceLoader.exists(base_path):
		var base_backdrop := TextureRect.new()
		base_backdrop.name = "StageBaseBackdrop"
		base_backdrop.texture = load(base_path) as Texture2D
		base_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
		base_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		base_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		base_backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		base_backdrop.modulate = Color(0.34, 0.38, 0.46, 0.95)
		base_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(base_backdrop)
	# R-04: current-node background soft-loads with aspect-preserving nearest
	# sampling (480x120 art scales uniformly instead of distorting silhouettes).
	_bg_banner = TextureRect.new()
	_bg_banner.name = "BgBanner"
	_bg_banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg_banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_bg_banner.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_bg_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_bg_banner)

	_stage_overlay = Control.new()
	_stage_overlay.name = "StageOverlay"
	_stage_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_overlay.z_index = 2
	stage.add_child(_stage_overlay)
	# Vertical distance fog: dense at the horizon edges, clear near the party.
	var fog_grad := Gradient.new()
	fog_grad.set_color(0, Color(0.03, 0.05, 0.08, 0.62))
	fog_grad.add_point(0.32, Color(0.03, 0.05, 0.08, 0.06))
	fog_grad.add_point(0.70, Color(0.03, 0.05, 0.08, 0.14))
	fog_grad.set_color(1, Color(0.03, 0.05, 0.08, 0.34))
	var fog_tex := GradientTexture2D.new()
	fog_tex.gradient = fog_grad
	fog_tex.fill_from = Vector2.ZERO
	fog_tex.fill_to = Vector2(0, 1)
	var fog := TextureRect.new()
	fog.name = "StageFog"
	fog.texture = fog_tex
	fog.set_anchors_preset(Control.PRESET_FULL_RECT)
	fog.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fog.stretch_mode = TextureRect.STRETCH_SCALE
	fog.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_overlay.add_child(fog)
	var ground_fog := ColorRect.new()
	ground_fog.name = "GroundFog"
	ground_fog.color = Color(0.04, 0.06, 0.09, 0.28)
	ground_fog.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	ground_fog.offset_top = -54.0
	ground_fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_overlay.add_child(ground_fog)

	# Left: party pixel silhouettes + compact portraits (icon + short word).
	var party_side := VBoxContainer.new()
	party_side.name = "StagePartySide"
	party_side.set_anchors_preset(Control.PRESET_TOP_LEFT)
	party_side.offset_left = 14.0
	party_side.offset_top = 14.0
	party_side.add_theme_constant_override("separation", 4)
	party_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_overlay.add_child(party_side)
	var party_tag := Label.new()
	party_tag.text = "▸ 小队"
	UiTheme.style_label(party_tag, 11, UiTheme.GOLD)
	party_tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	party_tag.add_theme_constant_override("outline_size", 2)
	party_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	party_side.add_child(party_tag)
	_party_silhouette_row = HBoxContainer.new()
	_party_silhouette_row.name = "PartySilhouetteRow"
	_party_silhouette_row.add_theme_constant_override("separation", 2)
	_party_silhouette_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	party_side.add_child(_party_silhouette_row)
	_party_portrait_row = HBoxContainer.new()
	_party_portrait_row.name = "PartyPortraitRow"
	_party_portrait_row.add_theme_constant_override("separation", 3)
	_party_portrait_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	party_side.add_child(_party_portrait_row)

	# Right: enemy shadow silhouette + short encounter cue.
	var enemy_side := PanelContainer.new()
	enemy_side.name = "StageEnemySide"
	enemy_side.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	enemy_side.offset_left = -220.0
	enemy_side.offset_top = 30.0
	enemy_side.offset_right = -14.0
	enemy_side.custom_minimum_size = Vector2(206, 0)
	enemy_side.add_theme_stylebox_override("panel", UiTheme.make_style(
		Color(0.03, 0.04, 0.06, 0.78), UiTheme.RED.darkened(0.45), 1, 8, 6))
	enemy_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_overlay.add_child(enemy_side)
	var enemy_row := HBoxContainer.new()
	enemy_row.add_theme_constant_override("separation", 8)
	enemy_side.add_child(enemy_row)
	_encounter_shadow = TextureRect.new()
	_encounter_shadow.name = "EncounterShadow"
	_encounter_shadow.custom_minimum_size = Vector2(52, 68)
	_encounter_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_encounter_shadow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_encounter_shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_encounter_shadow.modulate = Color(0.18, 0.20, 0.25, 0.92)
	_encounter_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_row.add_child(_encounter_shadow)
	var enemy_text := VBoxContainer.new()
	enemy_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_text.add_theme_constant_override("separation", 2)
	enemy_row.add_child(enemy_text)
	var enemy_tag := Label.new()
	enemy_tag.text = "前方 · 遭遇"
	UiTheme.style_label(enemy_tag, 10, UiTheme.MUTED)
	enemy_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_text.add_child(enemy_tag)
	_encounter_hint_label = Label.new()
	_encounter_hint_label.name = "EncounterHint"
	_encounter_hint_label.text = "?"
	UiTheme.style_label(_encounter_hint_label, 13, UiTheme.GOLD)
	_encounter_hint_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_encounter_hint_label.clip_text = true
	_encounter_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_text.add_child(_encounter_hint_label)

	# ---- lower band: left actions/gauges/items/log + right branch minimap ----
	var lower := HBoxContainer.new()
	lower.name = "DungeonLowerBand"
	lower.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower.custom_minimum_size = Vector2(0, 216)
	lower.add_theme_constant_override("separation", 8)
	lower.z_index = MAP_Z_UI
	root.add_child(lower)

	var left_col := VBoxContainer.new()
	left_col.name = "ActionColumn"
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 4)
	lower.add_child(left_col)

	var actions := HBoxContainer.new()
	actions.name = "ActionBar"
	actions.add_theme_constant_override("separation", 3)
	var advance_btn := UiBuilder.add_button(actions, "前进", Callable(self, "_on_advance"), "primary")
	advance_btn.tooltip_text = "前进（消耗光照与 1 天）"
	UiBuilder.add_button(actions, "点火把", Callable(self, "_on_torch"), "ally").tooltip_text = "点火把（-1 补给 / +25 光照）"
	_camp_button = UiBuilder.add_button(actions, "营地", Callable(self, "_on_camp"), "craft")
	_camp_button.tooltip_text = "营地休整"
	UiBuilder.add_button(actions, "撤退", Callable(self, "_on_retreat"), "danger").tooltip_text = "撤退（损失 20% 本趟收益）"
	_continue_battle_button = UiBuilder.add_button(actions, "继续战斗", Callable(self, "_on_continue_battle"), "craft")
	_continue_battle_button.name = "ContinueBattleButton"
	UiBuilder.add_button(actions, "返回据点", Callable(self, "_on_back_town"), "normal")
	var save_btn := UiBuilder.add_button(actions, "保存", Callable(self, "_on_save_game"), "normal")
	save_btn.name = "SaveButton"
	save_btn.tooltip_text = "保存进度"
	_load_button = UiBuilder.add_button(actions, "读取", Callable(self, "_on_load_game"), "normal")
	_load_button.name = "LoadButton"
	_load_button.tooltip_text = "读取进度"
	for btn in actions.get_children():
		if btn is Button:
			btn.add_theme_font_size_override("font_size", 12)
	left_col.add_child(actions)

	var gauge_row := HBoxContainer.new()
	gauge_row.name = "GaugeRow"
	gauge_row.add_theme_constant_override("separation", 6)
	_light_bar = UiTheme.make_hp_bar(gauge_row, 1.0, true)
	_light_bar.custom_minimum_size = Vector2(130, 14)
	_light_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_risk_label = UiBuilder.add_label(gauge_row, "", 11, UiTheme.MUTED)
	_risk_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_risk_label.clip_text = true
	left_col.add_child(gauge_row)

	_item_box = HBoxContainer.new()
	_item_box.name = "InventorySlots"
	_item_box.add_theme_constant_override("separation", 4)
	left_col.add_child(_item_box)

	_side_preview_row = HBoxContainer.new()
	_side_preview_row.name = "SideBranchPreviewRow"
	_side_preview_row.add_theme_constant_override("separation", 8)
	_side_preview_row.visible = false
	left_col.add_child(_side_preview_row)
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
	_side_preview_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side_preview_row.add_child(_side_preview_label)
	# V4-21: choice buttons appear beside the preview on an open crossroad.
	_side_choice_row = HBoxContainer.new()
	_side_choice_row.name = "SideBranchChoiceRow"
	_side_choice_row.add_theme_constant_override("separation", 6)
	_side_choice_row.visible = false
	left_col.add_child(_side_choice_row)

	_log_label = UiBuilder.add_label(left_col, "", 11, UiTheme.MUTED)
	_log_label.name = "ExploreLog"
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_label.max_lines_visible = 2
	_log_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_log_label.clip_text = true

	# Bottom-right: branching node minimap (1 -> 7 + 4 route switcher).
	var minimap := PanelContainer.new()
	minimap.name = "BranchMiniMap"
	minimap.custom_minimum_size = Vector2(640, 0)
	minimap.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.DUNGEON_SECTION_BG, UiTheme.DUNGEON_EDGE, 1, 8, 6))
	lower.add_child(minimap)
	var mini_box := VBoxContainer.new()
	mini_box.add_theme_constant_override("separation", 3)
	minimap.add_child(mini_box)
	_route_info_label = UiBuilder.add_label(mini_box, "", 11, UiTheme.GOLD)
	_route_info_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_route_info_label.clip_text = true
	_route_picker = HBoxContainer.new()
	_route_picker.name = "RoutePicker"
	_route_picker.add_theme_constant_override("separation", 3)
	mini_box.add_child(_route_picker)
	_corridor_label = UiBuilder.add_label(mini_box, "", 11, UiTheme.MUTED)
	_corridor_label.name = "NodePreview"
	_corridor_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_corridor_label.clip_text = true
	_route_box = HBoxContainer.new()
	_route_box.name = "NodeMapRow"
	_route_box.add_theme_constant_override("separation", 2)
	mini_box.add_child(_route_box)

	_setup_lighting_overlays()
	reset_march_feedback()
	refresh()


## V4-20: full-screen darkness vignette above the whole dungeon screen; the torch halo
## overlays the node background banner. Both soft-load (missing files simply stay dark-free).
func _setup_lighting_overlays() -> void:
	var vignette_path := LIGHTING_DIR + "darkness_vignette.png"
	if ResourceLoader.exists(vignette_path):
		_vignette_rect = TextureRect.new()
		_vignette_rect.name = "DarknessVignette"
		_vignette_rect.texture = load(vignette_path) as Texture2D
		_vignette_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_vignette_rect.stretch_mode = TextureRect.STRETCH_SCALE
		_vignette_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_vignette_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_vignette_rect.modulate.a = 0.0
		# V4-32: darken the horizontal stage, not the HUD text/minimap above it.
		_vignette_rect.z_index = 1
		add_child(_vignette_rect)
	var halo_path := LIGHTING_DIR + "torch_halo.png"
	if ResourceLoader.exists(halo_path) and _bg_banner != null:
		_torch_halo_rect = TextureRect.new()
		_torch_halo_rect.name = "TorchHalo"
		_torch_halo_rect.texture = load(halo_path) as Texture2D
		_torch_halo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_torch_halo_rect.stretch_mode = TextureRect.STRETCH_SCALE
		_torch_halo_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_torch_halo_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var halo_mat := CanvasItemMaterial.new()
		halo_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_torch_halo_rect.material = halo_mat
		# Torch glow radiates from the party side of the horizontal stage.
		_torch_halo_rect.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_torch_halo_rect.offset_left = 30.0
		_torch_halo_rect.offset_top = 20.0
		_torch_halo_rect.custom_minimum_size = Vector2(380, 300)
		_torch_halo_rect.visible = false
		_bg_banner.add_child(_torch_halo_rect)


## Light tier drives the vignette alpha; a lit torch adds the halo glow in dim/dark corridors.
func _refresh_lighting_overlay(mods: Dictionary) -> void:
	if _vignette_rect == null:
		return
	var tier := str(mods.get("tier", "bright"))
	# Keep the exact VIGNETTE_ALPHA contract; tint it deep blue so the white
	# centre of darkness_vignette.png does not wash the stage out to tan.
	_vignette_rect.modulate = Color(0.05, 0.08, 0.13, float(VIGNETTE_ALPHA.get(tier, 0.0)))
	if _torch_halo_rect != null:
		_torch_halo_rect.visible = bool(session.light_system.torch_lit) and tier != "bright"


## Active town follows the town node underfoot first, then stationed town id.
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
	if session == null:
		return
	var ls: LightSystem = session.light_system
	var mods: Dictionary = ls.get_modifiers()
	var active_town := _active_town_id()
	var is_intercity := str(RouteTemplates.get_template(session.route_id).get("structure", "")) == "intercity"
	var status_town_suffix := ""
	if is_intercity and RouteTemplates.is_valid_town(active_town):
		status_town_suffix = " · 当前 %s" % RouteTemplates.town_label(active_town)
	elif not is_intercity:
		status_town_suffix = " · 当前 %s" % RouteTemplates.route_label(session.route_id)
	_status_label.text = ("光照 %d(%s) · 补给 %d · 火把 %s · 遇敌×%.2f · 悬赏 %s · 第%d天" % [
		ls.light, str(mods["tier"]), ls.supplies,
		"已点燃" if ls.torch_lit else "未点燃",
		float(mods["encounter_rate_mult"]),
		_active_bounty_title(),
		int(GameState.get_cycle_state().current_day),
	]) + status_town_suffix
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
	_refresh_item_box()
	_refresh_node_preview()
	_refresh_route_cards()
	_refresh_bg_banner()
	_refresh_side_preview()
	_refresh_party_portraits()
	_refresh_party_silhouettes()
	_refresh_stage_encounter()
	_light_bar.value = clampf(float(ls.light) / float(LightSystem.MAX_LIGHT), 0.0, 1.0) * 100.0
	UiTheme.style_progress(_light_bar,
		UiTheme.GREEN if str(mods["tier"]) == "bright" else (UiTheme.GOLD if str(mods["tier"]) == "dim" else UiTheme.RED))
	_refresh_lighting_overlay(mods)
	_risk_label.text = "光照 %d / %d · 档位 %s · 遇敌倍率 ×%.2f · 火把 %s" % [
		ls.light, LightSystem.MAX_LIGHT, str(mods["tier"]),
		float(mods["encounter_rate_mult"]),
		"已点燃" if ls.torch_lit else "未点燃",
	]
	if _party_strip != null:
		_party_strip.refresh_from_roster(session.roster)
	_camp_button.disabled = not session.camp_resolver.can_camp(session.current_node_info()["kind"])
	if _continue_battle_button != null:
		_continue_battle_button.disabled = not session.battle_session_active
	if _load_button != null:
		_load_button.disabled = not SaveManager.has_save()

	var tail := session.event_log.slice(maxi(0, session.event_log.size() - 4))
	_log_label.text = "记录：\n" + "\n".join(tail)
	if (_parallax_tween == null or not _parallax_tween.is_valid()) and _bg_banner != null:
		_bg_banner.scale = Vector2.ONE
		_bg_banner.modulate = Color.WHITE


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


## V4-32: short node preview line for the bottom-right minimap.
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


## V4-32: left-stage party pixel silhouettes (soft load from hero frame tables).
func _refresh_party_silhouettes() -> void:
	if _party_silhouette_row == null or session == null:
		return
	UiBuilder.clear_children(_party_silhouette_row)
	for hero in session.roster:
		var uid := StringName(str(hero.get("id", "")))
		if uid == &"":
			continue
		var path := STAGE_HERO_DIR + String(uid) + ".png"
		if not ResourceLoader.exists(path):
			continue
		var tr := TextureRect.new()
		tr.name = "Silhouette_" + String(uid)
		tr.texture = _stage_frame_atlas(load(path) as Texture2D)
		tr.custom_minimum_size = Vector2(48, 48)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.modulate = Color(0.16, 0.19, 0.25, 0.94)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.tooltip_text = str(hero.get("name", String(uid)))
		_party_silhouette_row.add_child(tr)


## V4-32: crop the first 64x64 idle frame from a 256x320 sprite sheet.
func _stage_frame_atlas(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = STAGE_FRAME_RECT
	return atlas


## V4-32: right-stage enemy shadow + icon/short-word encounter cue.
func _refresh_stage_encounter() -> void:
	if _encounter_hint_label == null or _encounter_shadow == null or session == null:
		return
	var nodes := session.dungeon_nodes
	if nodes.is_empty():
		_encounter_hint_label.text = "?"
		_encounter_shadow.texture = null
		return
	var idx := mini(session.current_node + 1, nodes.size() - 1)
	var node: Dictionary = nodes[idx]
	var kind := StringName(str(node.get("kind", "")))
	var icon := str(NODE_ICONS.get(kind, "·"))
	var short := str(node.get("label", ""))
	var tex_path := ""
	match kind:
		&"battle":
			var eid := StringName(str(node.get("encounter_id", "")))
			var enc := EncounterTable.get_encounter(eid)
			short = str(enc.get("name", short))
			tex_path = STAGE_ENEMY_DIR + "goblin.png"
		&"boss":
			short = "终末守望者"
			tex_path = STAGE_ENEMY_DIR + "boss_warden.png"
		&"crossroad":
			var branch: Dictionary = node.get("side_branch", {})
			short = str(branch.get("label", "岔路"))
		&"town":
			var tid := StringName(str(node.get("town_id", "")))
			if RouteTemplates.is_valid_town(tid):
				short = RouteTemplates.town_label(tid)
	_encounter_hint_label.text = "%s %s" % [icon, short]
	var tex: Texture2D = null
	if tex_path != "" and ResourceLoader.exists(tex_path):
		tex = load(tex_path) as Texture2D
	_encounter_shadow.texture = _stage_frame_atlas(tex)


## V4-08: manual route picker (locked while mid-expedition to prevent node rewind).
func _refresh_route_picker() -> void:
	if _route_picker == null or session == null:
		return
	UiBuilder.clear_children(_route_picker)
	var locked := session.expedition_active and session.current_node >= 0
	var route_prefix := UiBuilder.add_label(_route_picker, "路线：", 12, UiTheme.MUTED)
	route_prefix.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	route_prefix.custom_minimum_size = Vector2(46, 0)
	for rid in RouteTemplates.ROUTE_ORDER:
		var short_name := str(RouteTemplates.get_template(rid).get("name", rid)).trim_suffix("线")
		var btn := UiBuilder.add_button(_route_picker, ("▶" if rid == session.route_id else "") + short_name,
			Callable(self, "_on_select_route").bind(rid), "primary" if rid == session.route_id else "normal")
		btn.add_theme_font_size_override("font_size", 11)
		btn.disabled = locked and rid != session.route_id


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
	var item_prefix := UiBuilder.add_label(_item_box, "道具：", 12, UiTheme.MUTED)
	item_prefix.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	item_prefix.autowrap_mode = TextServer.AUTOWRAP_OFF
	item_prefix.custom_minimum_size = Vector2(46, 0)
	if counts.is_empty():
		var empty_hint := UiBuilder.add_label(_item_box, "无（密室可获得道具）", 12, UiTheme.MUTED)
		empty_hint.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		# V4-09: autowrap + shrink-begin collapsed this hint into a 1-char column.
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


## O-01: visual route cards with current/visited/upcoming accents.
## V4-13: cards render inline on a horizontal connector line with kind icons and
## node omens; the next node card is clickable to march the party forward.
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


## R-04: current-node background placeholder (soft fallback keeps the panel dark).
func _node_bg_texture(node: Dictionary) -> Texture2D:
	var key := RouteTemplates.node_bg_key(node)
	if key.is_empty():
		return null
	var path := BG_DIR + key + ".png"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func _refresh_bg_banner() -> void:
	if _bg_banner == null or session == null:
		return
	var node := session.current_node_info()
	var tex := _node_bg_texture(node)
	_bg_banner.texture = tex
	if tex != null:
		_bg_banner.tooltip_text = "当前场景：%s" % RouteTemplates.node_bg_key(node)
	else:
		_bg_banner.tooltip_text = ""
	if not _pause_bubble_text.is_empty():
		_bg_banner.tooltip_text = (_bg_banner.tooltip_text + "\n" if not _bg_banner.tooltip_text.is_empty() else "") + _pause_bubble_text


## R-04: static portrait strip (hero_1 + mingyue.png) beside the route info.
func _refresh_party_portraits() -> void:
	if _party_portrait_row == null or session == null:
		return
	UiBuilder.clear_children(_party_portrait_row)
	var hint := UiBuilder.add_label(_party_portrait_row, "小队：", 12, UiTheme.MUTED)
	hint.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hint.custom_minimum_size = Vector2(46, 0)
	for hero in session.roster:
		var uid := StringName(str(hero.get("id", "")))
		if uid == &"":
			continue
		var file := str(PORTRAIT_FILES.get(uid, ""))
		var path := PORTRAIT_DIR + (file if not file.is_empty() else (String(uid) + ".png"))
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
		if tex == null:
			continue
		var tr := TextureRect.new()
		tr.name = "Portrait_%s" % String(uid)
		tr.texture = tex
		tr.custom_minimum_size = Vector2(26, 26)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.tooltip_text = str(hero.get("name", String(uid)))
		_party_portrait_row.add_child(tr)


func _refresh_route_cards() -> void:
	if _route_box == null or session == null:
		return
	UiBuilder.clear_children(_route_box)
	var next_node := session.current_node + 1
	for i in range(session.dungeon_nodes.size()):
		var node: Dictionary = session.dungeon_nodes[i]
		if i > 0:
			var link := UiBuilder.add_label(_route_box, "·", 11, UiTheme.MUTED)
			link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			link.custom_minimum_size = Vector2(8, 0)
			link.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var is_current := i == session.current_node
		var is_visited := i < session.current_node
		var is_next := i == next_node
		var accent := UiTheme.GOLD if is_current else (UiTheme.MUTED if is_visited else UiTheme.CYAN)
		var kind := StringName(str(node.get("kind", "")))
		var icon := str(NODE_ICONS.get(kind, "·"))
		var toll := RouteTemplates.node_supplies_cost(node)
		var card := Button.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.name = "NodeCard_%d" % i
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
		# V4-21: the toll stays in the tooltip only — the 8-card spliced row
		# would otherwise overflow the 1280px layout contract.
		if toll > 0:
			card.tooltip_text = "%s\n途经补给消耗 -%d" % [card.tooltip_text, toll]
		# R-04: texture icon on the card; the text glyph stays as fallback prefix.
		var icon_tex := _node_icon_texture(kind)
		if icon_tex != null:
			card.icon = icon_tex
			card.expand_icon = true
			card.add_theme_constant_override("icon_max_width", 14)
		# V4-32: compact minimap card (icon + marker + number + 2-char short word);
		# full label / omen / toll remain in the tooltip and node preview line.
		var short_word := String(str(node["label"])).substr(0, mini(2, String(str(node["label"])).length()))
		card.text = "%s%s%d·%s" % [
			"▶" if is_current else ("✓" if is_visited else ""),
			"" if icon_tex != null else icon, i + 1, short_word,
		]
		card.tooltip_text = "%d·%s\n%s" % [i + 1, str(node["label"]), card.tooltip_text]
		card.disabled = not is_next
		card.add_theme_stylebox_override("normal", UiTheme.make_style(
			UiTheme.PANEL_ALT if is_current else UiTheme.PANEL_DARK,
			accent, 2 if is_current else 1, 7, 3
		))
		card.add_theme_stylebox_override("hover", UiTheme.make_style(
			UiTheme.PANEL_ALT, accent, 2, 7, 3
		))
		card.add_theme_stylebox_override("pressed", UiTheme.make_style(
			UiTheme.PANEL_ALT, accent, 2, 7, 3
		))
		card.add_theme_stylebox_override("disabled", UiTheme.make_style(
			UiTheme.PANEL_ALT if is_current else UiTheme.PANEL_DARK,
			accent, 2 if is_current else 1, 7, 3
		))
		card.add_theme_color_override("font_color", accent)
		card.add_theme_color_override("font_disabled_color", accent)
		card.add_theme_font_size_override("font_size", 12)
		card.pressed.connect(Callable(self, "_on_route_card_pressed").bind(i))
		_route_box.add_child(card)


## Cave side-branch preview shown beside the route info without touching _bg_banner.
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
	var bg_path := BG_DIR + bg_key + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(bg_path):
		tex = load(bg_path) as Texture2D
	_side_preview.texture = tex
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
	var cave_btn := Button.new()
	cave_btn.name = "CaveDetourButton"
	cave_btn.text = "洞穴支线（补给%d）" % rec_sup
	cave_btn.tooltip_text = "探索洞穴支线（建议补给%d）" % rec_sup
	cave_btn.add_theme_font_size_override("font_size", 11)
	cave_btn.pressed.connect(_on_cave_detour_chosen)
	_side_choice_row.add_child(cave_btn)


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


## ---------- Pure presentation march parallax & pause bubble feedback ----------


func reset_march_feedback() -> void:
	_main_road_chosen = false
	if _parallax_tween != null and _parallax_tween.is_valid():
		_parallax_tween.kill()
	_parallax_tween = null
	_parallax_steps = 0
	_parallax_offset_x = 0.0
	_pause_bubble_count = 0
	_pause_bubble_text = ""
	if _bg_banner != null:
		_bg_banner.scale = Vector2.ONE
		_bg_banner.modulate = Color.WHITE
		_bg_banner.pivot_offset = Vector2.ZERO


func _play_forest_parallax() -> void:
	if session == null or session.route_id != RouteTemplates.TWIN_CITY_ROUTE_ID:
		return
	_parallax_steps += 1
	_parallax_offset_x = PARALLAX_OFFSET_CYCLE[(_parallax_steps - 1) % PARALLAX_OFFSET_CYCLE.size()]
	if _bg_banner == null or not _bg_banner.is_inside_tree():
		return
	if _parallax_tween != null and _parallax_tween.is_valid():
		_parallax_tween.kill()
	_bg_banner.pivot_offset = Vector2(_bg_banner.size.x * 0.5, _bg_banner.size.y * 0.5)
	_bg_banner.scale = PARALLAX_SCALE_FROM
	_bg_banner.modulate = Color(1.12, 1.12, 1.02, 1.0)
	_parallax_tween = _bg_banner.create_tween().set_parallel(true)
	_parallax_tween.tween_property(_bg_banner, "scale", Vector2.ONE, PARALLAX_DURATION)
	_parallax_tween.tween_property(_bg_banner, "modulate", Color.WHITE, PARALLAX_DURATION)


func _trigger_pause_bubble(reason: String) -> void:
	_pause_bubble_count += 1
	_pause_bubble_text = "行军暂停 · " + reason
	if session != null:
		session.log_event(_pause_bubble_text)


func march_feedback_state() -> Dictionary:
	return {
		"parallax_steps": _parallax_steps,
		"parallax_offset_x": _parallax_offset_x,
		"pause_bubble_count": _pause_bubble_count,
		"pause_bubble_text": _pause_bubble_text,
		"log_label_text": _log_label.text if _log_label != null else "",
		"banner_scale": _bg_banner.scale if _bg_banner != null else Vector2.ONE,
	}


## V4-13: brief march flash on the departed card (pure presentation tween).
func _play_party_move(card: Control) -> void:
	if card == null or not card.is_inside_tree():
		return
	card.modulate = Color(1.55, 1.55, 1.15, 1.0)
	var tw := card.create_tween()
	tw.tween_property(card, "modulate", Color.WHITE, 0.35)


func _on_advance() -> void:
	session.expedition_active = true
	var step := session.light_system.advance_step(true)
	session.set_supplies(int(step["supplies"]))
	GameState.advance_days(1)
	# V4-13: march-flash the card we are leaving (cards sit at even indices, links odd).
	var departed_card: Control = null
	if _route_box != null and session.current_node >= 0:
		var card_idx := session.current_node * 2
		if card_idx >= 0 and card_idx < _route_box.get_child_count():
			departed_card = _route_box.get_child(card_idx) as Control
	session.current_node += 1
	_play_forest_parallax()
	if departed_card != null:
		_play_party_move(departed_card)
	session.log_event("前进至节点 %d，光照 %d（%s）。" % [
		session.current_node + 1, int(step["light"]), str(step["modifiers"]["tier"])
	])

	if session.current_node >= session.dungeon_nodes.size():
		session.expedition_active = false
		session.log_event("走出迷宫，返回据点。")
		navigate.emit(&"town")
		return

	# V4-13: data-driven per-node supply toll (town endpoints cost 0).
	var node := session.current_node_info()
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
				navigate.emit(&"town")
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
			session.pending_boss_id = &""
			session.pending_encounter_id = StringName(str(session.current_node_info().get("encounter_id", "")))
			session.battle_session_active = false
			session.log_event("遭遇敌军，进入战斗。")
			navigate.emit(&"battle")
		&"boss":
			session.pending_boss_id = &"boss_abyss_warden"
			session.pending_encounter_id = &""
			session.battle_session_active = false
			session.log_event("抵达迷宫深处，终末守望者苏醒！")
			navigate.emit(&"battle")
		&"camp":
			# O-04: low light raises the encounter rate; stepping into the camp node
			# can trigger an ambush battle before the party gets to rest.
			if _roll_ambush(AMBUSH_BASE_CHANCE):
				session.pending_boss_id = &""
				session.pending_encounter_id = AMBUSH_ENCOUNTER_ID
				session.battle_session_active = false
				session.log_event("昏暗光线下在营地附近遭遇伏击（遇敌 ×%.2f）！" % float(session.light_system.get_modifiers()["encounter_rate_mult"]))
				navigate.emit(&"battle")
				return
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
			# V4-08: one-time pre-boss recovery; zero supplies/day, once per cycle.
			var res := session.claim_shrine_recovery(GameState.get_cycle_state())
			if bool(res["ok"]):
				var heal_pct := int(round(float(res["heal_ratio"]) * 100.0))
				session.log_event("战前恢复点：全队回复 %d%% 最大 HP、降低 %d 压力（不消耗补给与天数）。" % [
					heal_pct, CampResolver.PRE_BOSS_STRESS_RELIEF
				])
				EventBus.shrine_restored.emit(heal_pct)
			else:
				session.log_event("战前恢复点的余辉本轮回已用尽。")
		&"exit":
			session.expedition_active = false
			session.log_event("抵达出口，返回据点。")
			navigate.emit(&"town")
	refresh()


## O-04: rolls an ambush against the light-scaled encounter chance (read-only on AT/board).
func _roll_ambush(base_chance: float) -> bool:
	if _rng == null:
		_rng = RandomNumberGenerator.new()
		_rng.randomize()
	return _rng.randf() < session.light_system.get_encounter_chance(base_chance)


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


func _on_torch() -> void:
	if session.light_system.light_torch():
		session.set_supplies(session.light_system.supplies)
		session.log_event("点燃火把，光照恢复至 %d。" % session.light_system.light)
	else:
		session.log_event("无法点火把（补给不足或光照已满）。")
		_trigger_pause_bubble("火把未点燃（补给不足或光照已满）。")
	refresh()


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
