class_name TownHubInterior
extends RefCounted

## V4-28: the "enter?" prompt and the building interior view split out of
## TownHub. Owns the interior shell (header + illustration / placeholder +
## function-options stack) and the recursive show/hide helper that keeps the
## 1280x720 layout checkers honest. The six function panels themselves live in
## TownHubPanels and are mounted into this view's option stack.

var host: Control

var enter_prompt: PanelContainer
var enter_prompt_label: Label
var enter_prompt_desc: Label
var enter_confirm_button: Button
var enter_cancel_button: Button
var interior_panel: PanelContainer
var panel_title: Label
var panel_desc: Label
var leave_button: Button
var art_frame: PanelContainer
var illustration: TextureRect
var placeholder: CenterContainer
var placeholder_glyph: Label
var placeholder_path: Label
var panel_stack: VBoxContainer


## Bottom-center confirmation card: "是否进入【…】？" with 进入 / 暂不进入.
func build_prompt(p_host: Control, map_wrap: Control) -> void:
	host = p_host
	var layer := VBoxContainer.new()
	layer.name = "EnterPromptLayer"
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.alignment = BoxContainer.ALIGNMENT_END
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 30
	map_wrap.add_child(layer)

	var margin := MarginContainer.new()
	margin.name = "EnterPromptMargin"
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_bottom", 18)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	layer.add_child(margin)

	var center := CenterContainer.new()
	center.name = "EnterPromptCenter"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(center)

	enter_prompt = PanelContainer.new()
	enter_prompt.name = "EnterPrompt"
	enter_prompt.custom_minimum_size = Vector2(400, 0)
	enter_prompt.visible = false
	enter_prompt.add_theme_stylebox_override("panel",
		UiTheme.make_style(UiTheme.TOWN_BUBBLE_BG, UiTheme.TOWN_EDGE, 1, 10, 10))
	center.add_child(enter_prompt)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	enter_prompt.add_child(box)

	enter_prompt_label = Label.new()
	enter_prompt_label.name = "EnterPromptLabel"
	enter_prompt_label.text = "是否进入？"
	UiTheme.style_label(enter_prompt_label, 15, UiTheme.GOLD)
	enter_prompt_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	enter_prompt_label.clip_text = true
	box.add_child(enter_prompt_label)

	enter_prompt_desc = Label.new()
	enter_prompt_desc.name = "EnterPromptDesc"
	enter_prompt_desc.text = ""
	UiTheme.style_label(enter_prompt_desc, 11, UiTheme.MUTED)
	enter_prompt_desc.autowrap_mode = TextServer.AUTOWRAP_OFF
	enter_prompt_desc.clip_text = true
	box.add_child(enter_prompt_desc)

	var buttons := HBoxContainer.new()
	buttons.name = "EnterPromptButtons"
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	box.add_child(buttons)

	enter_cancel_button = UiBuilder.add_button(buttons, "暂不进入", Callable(host, "_on_enter_cancel"), "normal")
	enter_cancel_button.name = "EnterCancelButton"
	enter_cancel_button.custom_minimum_size = Vector2(96, 0)
	enter_confirm_button = UiBuilder.add_button(buttons, "进入", Callable(host, "_on_enter_confirm"), "primary")
	enter_confirm_button.name = "EnterConfirmButton"
	enter_confirm_button.custom_minimum_size = Vector2(96, 0)
	enter_confirm_button.tooltip_text = "进入建筑（Enter）"
	enter_cancel_button.tooltip_text = "留在城邦地图（Esc）"


## Building interior view: left = interior illustration (or a labeled placeholder
## until interior_<id>.png lands); right = function options + leave button.
func build_view(p_host: Control, content: Control) -> PanelContainer:
	host = p_host
	var panel := PanelContainer.new()
	panel.name = "BuildingInterior"
	panel.visible = false
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.TOWN_SECTION_BG, UiTheme.TOWN_EDGE.darkened(0.35), 1, 10, 8))
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	panel.add_child(outer)

	var header := HBoxContainer.new()
	header.name = "InteriorHeader"
	header.add_theme_constant_override("separation", 10)
	outer.add_child(header)

	panel_title = Label.new()
	panel_title.name = "BuildingPanelTitle"
	panel_title.text = ""
	UiTheme.style_label(panel_title, 16, UiTheme.GOLD)
	panel_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	header.add_child(panel_title)

	panel_desc = Label.new()
	panel_desc.name = "BuildingPanelDesc"
	panel_desc.text = ""
	panel_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_label(panel_desc, 11, UiTheme.MUTED)
	panel_desc.autowrap_mode = TextServer.AUTOWRAP_OFF
	panel_desc.clip_text = true
	header.add_child(panel_desc)

	leave_button = UiBuilder.add_button(header, "离开建筑", Callable(host, "_on_leave_building"), "normal")
	leave_button.name = "LeaveBuildingButton"
	leave_button.tooltip_text = "返回城邦地图（Esc）"

	var body := HBoxContainer.new()
	body.name = "InteriorBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	outer.add_child(body)

	# ---- left: interior illustration (立绘) ----
	art_frame = PanelContainer.new()
	art_frame.name = "InteriorArtFrame"
	art_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_frame.clip_contents = true
	art_frame.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.PANEL_DARK, UiTheme.TOWN_EDGE.darkened(0.5), 1, 8, 0))
	body.add_child(art_frame)

	illustration = TextureRect.new()
	illustration.name = "InteriorIllustration"
	illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	illustration.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	illustration.visible = false
	art_frame.add_child(illustration)

	placeholder = CenterContainer.new()
	placeholder.name = "InteriorArtPlaceholder"
	placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_child(placeholder)
	var placeholder_box := VBoxContainer.new()
	placeholder_box.alignment = BoxContainer.ALIGNMENT_CENTER
	placeholder_box.add_theme_constant_override("separation", 6)
	placeholder_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	placeholder.add_child(placeholder_box)

	placeholder_glyph = Label.new()
	placeholder_glyph.name = "InteriorPlaceholderGlyph"
	placeholder_glyph.text = "公"
	placeholder_glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiTheme.style_label(placeholder_glyph, 84, UiTheme.GOLD)
	placeholder_box.add_child(placeholder_glyph)

	var placeholder_title := Label.new()
	placeholder_title.name = "InteriorPlaceholderTitle"
	placeholder_title.text = "建筑内部立绘占位"
	placeholder_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiTheme.style_label(placeholder_title, 15, UiTheme.MUTED)
	placeholder_box.add_child(placeholder_title)

	placeholder_path = Label.new()
	placeholder_path.name = "InteriorPlaceholderPath"
	placeholder_path.text = ""
	placeholder_path.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	placeholder_path.autowrap_mode = TextServer.AUTOWRAP_OFF
	UiTheme.style_label(placeholder_path, 11, UiTheme.MUTED)
	placeholder_box.add_child(placeholder_path)

	var placeholder_hint := Label.new()
	placeholder_hint.name = "InteriorPlaceholderHint"
	placeholder_hint.text = "按 docs/ART_PROMPTS_V4-24_TOWN_MAP.md 交付 960×540 立绘后自动替换"
	placeholder_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	placeholder_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	UiTheme.style_label(placeholder_hint, 11, UiTheme.MUTED)
	placeholder_box.add_child(placeholder_hint)

	# ---- right: function options ----
	var options := PanelContainer.new()
	options.name = "InteriorOptionsPanel"
	options.custom_minimum_size = Vector2(400, 0)
	options.size_flags_vertical = Control.SIZE_EXPAND_FILL
	options.add_theme_stylebox_override("panel", UiTheme.make_style(
		UiTheme.TOWN_BUBBLE_BG, UiTheme.TOWN_EDGE.darkened(0.35), 1, 8, 8))
	body.add_child(options)

	var options_outer := VBoxContainer.new()
	options_outer.add_theme_constant_override("separation", 4)
	options.add_child(options_outer)

	var scroll := ScrollContainer.new()
	scroll.name = "BuildingPanelScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	options_outer.add_child(scroll)
	panel_stack = VBoxContainer.new()
	panel_stack.name = "BuildingPanelStack"
	panel_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_stack.add_theme_constant_override("separation", 4)
	scroll.add_child(panel_stack)

	interior_panel = panel
	content.add_child(panel)
	# Keep every interior descendant locally hidden while the interior is closed:
	# layout checkers only consult each control's own `visible` flag.
	set_panel_visible(panel, false)
	return panel


## Swap the interior illustration for the selected building. When the art file
## is missing the labeled placeholder (glyph + exact res:// path) is shown instead
## and TownMap.missing_asset_paths() reports it.
func refresh_art(def: Dictionary) -> void:
	var art_path := str(def.get("interior", ""))
	var building_id := StringName(str(def.get("id", "")))
	var accent: Color = def.get("accent", UiTheme.GOLD)
	var tex: Texture2D = null
	if art_path != "" and ResourceLoader.exists(art_path):
		tex = load(art_path) as Texture2D
	if art_frame != null:
		art_frame.set_meta("asset_path", art_path)
		art_frame.set_meta("building_id", building_id)
	if illustration != null:
		illustration.texture = tex
		illustration.visible = tex != null
	if placeholder != null:
		placeholder.visible = tex == null
	if placeholder_glyph != null:
		placeholder_glyph.text = str(def.get("glyph", ""))
		UiTheme.style_label(placeholder_glyph, 84, accent)
	if placeholder_path != null:
		placeholder_path.text = "占位路径：%s" % art_path
		placeholder_path.tooltip_text = art_path


## Hide/show a building panel together with every descendant control. Hidden
## container children otherwise keep stale rects (autowrap labels collapse to
## 1px wide and report absurd heights in the 1280x720 layout checkers).
func set_panel_visible(panel: Control, vis: bool) -> void:
	panel.visible = vis
	for child in panel.get_children():
		if child is Control:
			set_panel_visible(child as Control, vis)


## V4-28: legacy `_name` fields stay readable through TownHub._get(). The map is
## rebuilt per lookup so widgets replaced during refresh() never go stale.
func get_legacy(name: String) -> Variant:
	return _legacy_fields().get(name, null)


func _legacy_fields() -> Dictionary:
	return {
		"_enter_prompt": enter_prompt,
		"_enter_prompt_label": enter_prompt_label,
		"_enter_prompt_desc": enter_prompt_desc,
		"_enter_confirm_button": enter_confirm_button,
		"_enter_cancel_button": enter_cancel_button,
		"_interior_panel": interior_panel,
		"_interior_art_frame": art_frame,
		"_interior_illustration": illustration,
		"_interior_placeholder": placeholder,
		"_interior_placeholder_glyph": placeholder_glyph,
		"_interior_placeholder_path": placeholder_path,
		"_interior_leave_button": leave_button,
		"_panel_title": panel_title,
		"_panel_desc": panel_desc,
	}
