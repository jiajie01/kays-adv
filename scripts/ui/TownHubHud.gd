class_name TownHubHud
extends RefCounted

## V4-28: the town screen's top header and bottom action dock split out of
## TownHub. Owns the resource pills, town backdrop preview, party sprite strip,
## event-log strip and the collapsed "更多" menu. TownHub builds it through
## build_header() / build_footer() and reads the public fields afterwards;
## legacy underscore names stay reachable through TownHub._get().

var host: Control

var summary_label: Label
var party_strip: PartySpriteStrip
var gold_pill: Label
var rep_pill: Label
var legacy_pill: Label
var supply_pill: Label
var town_bg_preview: TextureRect
var log_label: Label
var save_button: Button
var load_button: Button
var resume_button: Button
var more_toggle: Button
var more_box: HBoxContainer
var more_open: bool = false
var sound_button: Button


## Slim top bar: city/day title · resource pills · town backdrop · avatar reserve.
func build_header(p_host: Control, header: PanelContainer, p_summary: Label) -> void:
	host = p_host
	summary_label = p_summary
	party_strip = PartySpriteStrip.attach_to_header(host, header)
	var header_row := HBoxContainer.new()
	header_row.name = "TownHeaderRow"
	header_row.add_theme_constant_override("separation", 8)
	header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.remove_child(summary_label)
	header.add_child(header_row)
	summary_label.size_flags_horizontal = Control.SIZE_FILL
	summary_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	header_row.add_child(summary_label)
	header_row.add_child(_build_resource_pills())
	town_bg_preview = TextureRect.new()
	town_bg_preview.name = "TownBgPreview"
	town_bg_preview.custom_minimum_size = Vector2(96, 22)
	town_bg_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	town_bg_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	town_bg_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(town_bg_preview)
	# Reserve the right zone for the party sprite strip so pills never slide under it.
	var avatar_reserve := Control.new()
	avatar_reserve.name = "AvatarReserve"
	avatar_reserve.custom_minimum_size = Vector2(200, 0)
	avatar_reserve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(avatar_reserve)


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
	more_toggle = UiBuilder.add_button(dock, "更多 ▾", Callable(host, "_on_toggle_more"), "normal")
	more_toggle.name = "MoreButton"
	more_box = HBoxContainer.new()
	more_box.name = "MoreMenu"
	more_box.add_theme_constant_override("separation", 6)
	more_box.visible = false
	save_button = UiBuilder.add_button(more_box, "保存进度", Callable(host, "_on_save_game"), "ally")
	save_button.name = "SaveButton"
	load_button = UiBuilder.add_button(more_box, "读取进度", Callable(host, "_on_load_game"), "normal")
	load_button.name = "LoadButton"
	UiBuilder.add_button(more_box, "轮回结算", Callable(host, "_on_cycle_summary"), "danger")
	# V4-24: the standalone header sound toggle moved into the "更多" menu so the
	# top-right corner stays clear for the party strip.
	sound_button = UiBuilder.add_button(more_box, "音效：开", Callable(host, "_on_toggle_sound"), "normal")
	sound_button.name = "TownSoundButton"
	sound_button.tooltip_text = "切换音效与背景音乐（设置保存在本机）"
	UiTheme.style_button(sound_button, "normal", 12)
	for child in more_box.get_children():
		(child as Control).visible = false
	dock.add_child(more_box)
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
		"_summary_label": summary_label,
		"_party_strip": party_strip,
		"_gold_pill": gold_pill,
		"_rep_pill": rep_pill,
		"_legacy_pill": legacy_pill,
		"_supply_pill": supply_pill,
		"_town_bg_preview": town_bg_preview,
		"_log_label": log_label,
		"_save_button": save_button,
		"_load_button": load_button,
		"_resume_button": resume_button,
		"_more_toggle": more_toggle,
		"_more_box": more_box,
		"_sound_button": sound_button,
	}


func toggle_more() -> void:
	more_open = not more_open
	more_box.visible = more_open
	for child in more_box.get_children():
		(child as Control).visible = more_open
	more_toggle.text = "更多 ▴" if more_open else "更多 ▾"


func toggle_sound() -> void:
	var am := host.get_node_or_null("/root/AudioManager")
	if am == null:
		return
	var muted := bool(am.call("toggle_mute"))
	sound_button.text = "音效：关" if muted else "音效：开"
	# Keep the global (per-screen) mute toggle's label in sync with this one.
	var global_btn := host.get_node_or_null("../MuteButton") as Button
	if global_btn != null:
		global_btn.text = "音效: 关" if muted else "音效: 开"
