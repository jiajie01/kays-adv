class_name TownHubHud
extends RefCounted

## V4-28: the town screen's top header and bottom action dock split out of
## TownHub. Owns the nav bar, resource pills, portrait frames, event-log strip
## and the collapsed "更多" menu. TownHub builds it through build_header() /
## build_footer() and reads the public fields afterwards; legacy underscore
## names stay reachable through TownHub._get().
##
## V4-29: the top bar is one flush, full-width band (about 60px) split into three
## zones — city nameplate + cycle/day on the left, uniform resource capsule
## plate + quick nav in the centre, clipped hero/mingyue portrait frames plus
## compact sound/gear buttons on the right. The old 64px party sprite strip and
## the squashed city thumbnail are gone from the town header.

const HUD_PORTRAIT_SIZE: float = 44.0
const HERO_PORTRAIT_DIR := "res://assets/battle/halfbody"
const HERO_PORTRAIT_PATH := "res://assets/battle/halfbody/hero_1.png"
const MINGYUE_PORTRAIT_PATH := "res://assets/battle/halfbody/hero_2.png"
## V4-34: per-character crop framing for the two 256x320 halfbody sheets.
## Their heads differ in size/vertical placement, so one shared offset would
## crop Mingyue's headdress at the top and cut off her chin.
const HERO_PORTRAIT_CROP_OFFSET := Vector2(-20.3, -3.4)
const HERO_PORTRAIT_CROP_SIZE := Vector2(86.7, 108.3)
const MINGYUE_PORTRAIT_CROP_OFFSET := Vector2(-14.2, -8.0)
const MINGYUE_PORTRAIT_CROP_SIZE := Vector2(66.0, 82.5)

var host: Control

var nav_bar: Panel
var town_name_label: Label
var summary_label: Label
var gold_pill: Label
var rep_pill: Label
var legacy_pill: Label
var supply_pill: Label
var portrait_hero1: Panel
var portrait_mingyue: Panel
var nav_map_button: Button
var nav_quest_button: Button
var nav_fit_button: Button
var nav_menu_button: Button
var nav_sound_button: Button
var nav_gear_button: Button
var log_label: Label
var save_button: Button
var load_button: Button
var resume_button: Button
var more_toggle: Button
var more_dropdown: PanelContainer
var more_box: VBoxContainer
var more_open: bool = false
var sound_button: Button


## V4-29: flush three-zone nav bar owns the screen's top edge.
func build_header(p_host: Control) -> void:
	host = p_host
	nav_bar = UiTheme.make_town_nav_bar(p_host)
	nav_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	nav_bar.offset_left = 0.0
	nav_bar.offset_top = 0.0
	nav_bar.offset_right = 0.0
	nav_bar.offset_bottom = UiTheme.TOWN_NAV_HEIGHT
	nav_bar.z_index = 20
	var row := nav_bar.find_child("TownNavSections", true, false) as HBoxContainer
	if row == null:
		return
	row.add_child(_build_nameplate())
	row.add_child(_nav_spacer("TownNavSpacerLeft"))
	row.add_child(_build_center_zone())
	row.add_child(_nav_spacer("TownNavSpacerRight"))
	row.add_child(_build_right_zone())
	build_more_dropdown()


## V4-30: the overflow menu is now a vertical dropdown anchored right below the
## top nav bar's gear button (outside the dock), toggled by 菜单 / 齿轮 and closed
## on outside click, Esc or after save/load.
func build_more_dropdown() -> void:
	if more_dropdown != null and is_instance_valid(more_dropdown):
		return
	var dd := PanelContainer.new()
	dd.name = "TownMoreDropdown"
	dd.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	dd.offset_left = -180.0
	dd.offset_right = -12.0
	dd.offset_top = UiTheme.TOWN_NAV_HEIGHT + 3.0
	dd.offset_bottom = UiTheme.TOWN_NAV_HEIGHT + 3.0
	dd.z_index = 40
	dd.mouse_filter = Control.MOUSE_FILTER_STOP
	dd.add_theme_stylebox_override("panel", UiTheme.town_dropdown_box())
	host.add_child(dd)
	more_dropdown = dd

	var box := VBoxContainer.new()
	box.name = "MoreMenu"
	box.add_theme_constant_override("separation", 5)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dd.add_child(box)
	more_box = box

	save_button = UiBuilder.add_button(box, "保存进度", Callable(host, "_on_save_game"), "ally")
	save_button.name = "SaveButton"
	load_button = UiBuilder.add_button(box, "读取进度", Callable(host, "_on_load_game"), "normal")
	load_button.name = "LoadButton"
	UiBuilder.add_button(box, "轮回结算", Callable(host, "_on_cycle_summary"), "danger")
	sound_button = UiBuilder.add_button(box, "音效：开", Callable(host, "_on_toggle_sound"), "normal")
	sound_button.name = "TownSoundButton"
	sound_button.tooltip_text = "切换音效与背景音乐（设置保存在本机）"
	UiTheme.style_button(sound_button, "normal", 12)
	for child in box.get_children():
		var btn := child as Button
		if btn == null:
			continue
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 28)
		UiTheme.style_compact_button(btn, "ally" if btn == save_button else ("danger" if btn.text == "轮回结算" else "normal"), 12, Vector2(0, 28))
	_set_more_open(false)


func _nav_spacer(node_name: String) -> Control:
	var spacer := Control.new()
	spacer.name = node_name
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


## Left zone: city nameplate with the cycle/day line underneath.
func _build_nameplate() -> PanelContainer:
	var plate := PanelContainer.new()
	plate.name = "TownNameplate"
	plate.custom_minimum_size = Vector2(132, 0)
	plate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	plate.tooltip_text = "当前据点：所属城邦与轮回进度"
	plate.add_theme_stylebox_override("panel", UiTheme.town_plaque_box())
	var col := VBoxContainer.new()
	col.name = "TownNameColumn"
	col.add_theme_constant_override("separation", 0)
	plate.add_child(col)
	town_name_label = Label.new()
	town_name_label.name = "TownNameLabel"
	town_name_label.text = "据点"
	town_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	town_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	UiTheme.style_label(town_name_label, 15, UiTheme.GOLD)
	col.add_child(town_name_label)
	summary_label = Label.new()
	summary_label.name = "TownSummaryLabel"
	summary_label.text = "第 0 轮回 · 第 0 天"
	summary_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	UiTheme.style_label(summary_label, 10, UiTheme.MUTED)
	col.add_child(summary_label)
	return plate


## Centre zone: one shared plate holding the four resource capsules then the quick nav.
func _build_center_zone() -> PanelContainer:
	var plate := PanelContainer.new()
	plate.name = "TownNavCenter"
	plate.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	plate.tooltip_text = "本轮回资源与快捷导航"
	plate.add_theme_stylebox_override("panel", UiTheme.town_resource_bar_box())
	var row := HBoxContainer.new()
	row.name = "TownNavCenterRow"
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	plate.add_child(row)
	row.add_child(_build_resource_pills())
	var divider := VSeparator.new()
	var divider_box := UiTheme.make_style(
		UiTheme.TOWN_EDGE.darkened(0.5), UiTheme.TOWN_EDGE.darkened(0.5), 0, 0, 0)
	divider_box.content_margin_left = 1
	divider_box.content_margin_right = 1
	divider.add_theme_stylebox_override("separator", divider_box)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.custom_minimum_size = Vector2(2, 18)
	row.add_child(divider)
	var quick := HBoxContainer.new()
	quick.name = "QuickNav"
	quick.add_theme_constant_override("separation", 4)
	row.add_child(quick)
	nav_map_button = _add_quick_nav(quick, "NavMapButton", "地图", "回到城镇地图", Callable(host, "_on_nav_map"))
	nav_quest_button = _add_quick_nav(quick, "NavQuestButton", "委托", "打开公会·委托板", Callable(host, "_on_nav_quests"))
	nav_fit_button = _add_quick_nav(quick, "NavFitButton", "整备", "打开整备所·补给与装备", Callable(host, "_on_nav_fit"))
	nav_menu_button = _add_quick_nav(quick, "NavMenuButton", "菜单", "展开更多菜单", Callable(host, "_on_toggle_more"), "ally")
	return plate


func _add_quick_nav(
	parent: Control, node_name: String, text: String, tip: String,
	callback: Callable, kind: String = "normal"
) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.tooltip_text = tip
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiTheme.style_compact_button(button, kind, 11, Vector2(36, 26))
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


## Right zone: clipped hero/mingyue portraits + compact sound and gear buttons.
func _build_right_zone() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "TownPortraitRow"
	row.add_theme_constant_override("separation", 6)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_hero1 = _build_portrait(row, "TownPortraitHero1", "凯", "主角 凯", HERO_PORTRAIT_PATH,
		HERO_PORTRAIT_CROP_OFFSET, HERO_PORTRAIT_CROP_SIZE)
	portrait_mingyue = _build_portrait(row, "TownPortraitMingyue", "溟", "溟月 · 潮汐汤勺杖", MINGYUE_PORTRAIT_PATH,
		MINGYUE_PORTRAIT_CROP_OFFSET, MINGYUE_PORTRAIT_CROP_SIZE)
	nav_sound_button = _add_quick_nav(row, "TownNavSoundButton", "♪ 开", "切换音效与背景音乐（设置保存在本机）",
		Callable(host, "_on_toggle_sound"))
	nav_sound_button.custom_minimum_size = Vector2(44, 26)
	nav_sound_button.add_theme_font_size_override("font_size", 11)
	nav_gear_button = _add_quick_nav(row, "TownNavGearButton", "≡", "打开更多菜单（保存 / 读取 / 轮回结算）",
		Callable(host, "_on_toggle_more"))
	nav_gear_button.custom_minimum_size = Vector2(30, 26)
	nav_gear_button.add_theme_font_size_override("font_size", 13)
	return row


func _build_portrait(
	parent: Control, node_name: String, glyph: String, tip: String, texture_path: String,
	crop_offset: Vector2, crop_size: Vector2
) -> Panel:
	# Plain Panel (not PanelContainer) so the art keeps its deliberate oversize
	# offsets inside the frame; clip_contents crops it to the 44x44 box.
	var frame := Panel.new()
	frame.name = node_name
	frame.clip_contents = true
	frame.custom_minimum_size = Vector2(HUD_PORTRAIT_SIZE, HUD_PORTRAIT_SIZE)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = Control.MOUSE_FILTER_PASS
	frame.tooltip_text = tip
	frame.add_theme_stylebox_override("panel", UiTheme.town_portrait_box())
	var art := TextureRect.new()
	art.name = "PortraitArt"
	art.position = crop_offset
	art.size = crop_size
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.texture = _portrait_texture(texture_path)
	frame.add_child(art)
	var fallback := Label.new()
	fallback.name = "PortraitFallback"
	fallback.text = glyph
	fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fallback.visible = art.texture == null
	UiTheme.style_label(fallback, 15, UiTheme.GOLD)
	frame.add_child(fallback)
	parent.add_child(frame)
	return frame


func _portrait_texture(path: String) -> Texture2D:
	if path == "" or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## V4-29: portraits dim when the unit is missing or downed instead of vanishing,
## so the right zone keeps a stable width.
func refresh_portraits(roster: Array) -> void:
	var leader_alive := false
	var leader_job := &""
	var mingyue_alive := false
	for unit in roster:
		if not (unit is Dictionary):
			continue
		var d := unit as Dictionary
		var uid := StringName(str(d.get("id", "")))
		if uid == &"":
			continue
		var alive := int(d.get("hp", 1)) > 0
		var is_mingyue := uid == TideResonanceSystem.TIDE_HERO_ID 			or StringName(str(d.get("role", ""))) == TideResonanceSystem.TIDE_ROLE
		if is_mingyue:
			mingyue_alive = mingyue_alive or alive
		else:
			leader_alive = leader_alive or alive
			if leader_job == &"":
				leader_job = StringName(str(d.get("job_id", "")))
	_set_portrait_state(portrait_hero1, leader_alive, _leader_portrait_path(leader_job))
	_set_portrait_state(portrait_mingyue, mingyue_alive, MINGYUE_PORTRAIT_PATH)


func _leader_portrait_path(job_id: StringName) -> String:
	if job_id != &"" and job_id != &"warrior":
		var variant := "%s/%s_%s.png" % [HERO_PORTRAIT_DIR, "hero_1", String(job_id)]
		if ResourceLoader.exists(variant):
			return variant
	return HERO_PORTRAIT_PATH


func _set_portrait_state(frame: Panel, alive: bool, texture_path: String) -> void:
	if frame == null:
		return
	frame.modulate = Color(1, 1, 1, 1) if alive else Color(0.74, 0.74, 0.80, 0.52)
	var art := frame.get_node_or_null("PortraitArt") as TextureRect
	if art == null or texture_path == "":
		return
	var tex := _portrait_texture(texture_path)
	if tex != null:
		art.texture = tex
		var fallback := frame.get_node_or_null("PortraitFallback") as Label
		if fallback != null:
			fallback.visible = false


## Log strip + primary action dock with the collapsed secondary "更多" menu.
func build_footer(root: Control) -> void:
	var log := UiBuilder.add_label(root, "", 11, UiTheme.MUTED)
	log.max_lines_visible = 2
	log.autowrap_mode = TextServer.AUTOWRAP_OFF
	log.clip_text = true
	log_label = log

	var dock := HBoxContainer.new()
	dock.name = "TownDock"
	dock.add_theme_constant_override("separation", 6)
	UiBuilder.add_button(dock, "推进一天", Callable(host, "_on_advance_day"), "ally")
	var job_btn := UiBuilder.add_button(dock, "转职·天赋", Callable(host, "_on_job_talents"), "normal")
	job_btn.name = "JobTalentButton"
	var enter_btn := UiBuilder.add_button(dock, "出城", Callable(host, "_on_enter_dungeon"), "primary")
	enter_btn.name = "EnterDungeonButton"
	resume_button = UiBuilder.add_button(dock, "返回迷宫", Callable(host, "_on_resume_explore"), "craft")
	resume_button.name = "ResumeExploreButton"
	var dock_spacer := Control.new()
	dock_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock.add_child(dock_spacer)
	# V4-30: secondary actions (save / load / cycle summary / sound) live in the
	# top-right dropdown built by build_more_dropdown(), no bottom "更多" button.
	root.add_child(dock)


func _build_resource_pills() -> HBoxContainer:
	var pills := HBoxContainer.new()
	pills.name = "ResourcePills"
	pills.add_theme_constant_override("separation", 6)
	pills.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gold_pill = _make_pill(pills, "◆ 金币 0", UiTheme.GOLD, "金币：设施升级与市集消费的通货。")
	rep_pill = _make_pill(pills, "◆ 声望 0", UiTheme.PURPLE, "声望：轮回结算评定依据。")
	legacy_pill = _make_pill(pills, "◆ 遗产 0/0", UiTheme.CYAN, "遗产令牌：跨轮回兑换永久强化。")
	supply_pill = _make_pill(pills, "◆ 补给 0", UiTheme.GREEN, "队伍补给：迷宫与战斗技能消耗。")
	return pills


func _make_pill(parent: Control, text: String, accent: Color, tip: String) -> Label:
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", UiTheme.town_pill_box(accent))
	pill.tooltip_text = tip
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiTheme.style_label(lbl, 12, accent)
	pill.add_child(lbl)
	parent.add_child(pill)
	return lbl


## V4-28: legacy `_name` fields stay readable through TownHub._get(). The map is
## rebuilt per lookup so widgets recreated during refresh() never go stale.
func get_legacy(name: String) -> Variant:
	return _legacy_fields().get(name, null)


func _legacy_fields() -> Dictionary:
	return {
		"_nav_bar": nav_bar,
		"_town_name_label": town_name_label,
		"_summary_label": summary_label,
		"_gold_pill": gold_pill,
		"_rep_pill": rep_pill,
		"_legacy_pill": legacy_pill,
		"_supply_pill": supply_pill,
		"_portrait_hero1": portrait_hero1,
		"_portrait_mingyue": portrait_mingyue,
		"_nav_map_button": nav_map_button,
		"_nav_quest_button": nav_quest_button,
		"_nav_fit_button": nav_fit_button,
		"_nav_menu_button": nav_menu_button,
		"_nav_sound_button": nav_sound_button,
		"_nav_gear_button": nav_gear_button,
		"_log_label": log_label,
		"_save_button": save_button,
		"_load_button": load_button,
		"_resume_button": resume_button,
		"_more_toggle": more_toggle,
		"_more_dropdown": more_dropdown,
		"_more_box": more_box,
		"_sound_button": sound_button,
	}


func toggle_more() -> void:
	_set_more_open(not more_open)


func close_more() -> void:
	_set_more_open(false)


func _set_more_open(open: bool) -> void:
	more_open = open
	if more_dropdown != null:
		more_dropdown.visible = open
	_apply_more_visibility(open)
	if more_toggle != null:
		more_toggle.text = "更多 ▴" if open else "更多 ▾"
	if nav_menu_button != null:
		nav_menu_button.text = "菜单 ▴" if open else "菜单 ▾"


func _apply_more_visibility(open: bool) -> void:
	if more_box == null:
		return
	more_box.visible = open
	for child in more_box.get_children():
		(child as Control).visible = open


func toggle_sound() -> void:
	var am := host.get_node_or_null("/root/AudioManager")
	if am == null:
		return
	var muted := bool(am.call("toggle_mute"))
	if sound_button != null:
		sound_button.text = "音效：关" if muted else "音效：开"
	if nav_sound_button != null:
		nav_sound_button.text = "♪ 关" if muted else "♪ 开"
	# Keep the global (per-screen) mute toggle's label in sync with this one.
	var global_btn := host.get_node_or_null("../MuteButton") as Button
	if global_btn != null:
		global_btn.text = "音效: 关" if muted else "音效: 开"
