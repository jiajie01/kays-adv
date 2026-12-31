class_name UiTheme
extends RefCounted

## O-01: shared visual theme for the code-driven JRPG interface.
## Pure presentation helpers only; no gameplay state or logic lives here.

const BG := Color(0.043, 0.063, 0.125)
const PANEL := Color(0.078, 0.110, 0.180, 0.96)
const PANEL_ALT := Color(0.105, 0.145, 0.225, 0.96)
const PANEL_DARK := Color(0.055, 0.078, 0.135, 0.96)
const BORDER := Color(0.22, 0.28, 0.39, 0.95)
const BORDER_LIGHT := Color(0.34, 0.43, 0.58, 0.95)
const TEXT := Color(0.93, 0.95, 0.98)
const MUTED := Color(0.62, 0.69, 0.80)
const GOLD := Color(0.96, 0.79, 0.42)
const CYAN := Color(0.42, 0.84, 1.0)
const GREEN := Color(0.45, 0.88, 0.63)
const RED := Color(0.94, 0.46, 0.43)
const PURPLE := Color(0.72, 0.59, 1.0)


static func make_style(
	bg: Color,
	border: Color = BORDER,
	border_width: int = 1,
	radius: int = 8,
	margin: int = 8
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_width
	sb.border_width_top = border_width
	sb.border_width_right = border_width
	sb.border_width_bottom = border_width
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.set_content_margin_all(margin)
	return sb


static func panel_box(alt: bool = false, accent: Color = BORDER, border_width: int = 1) -> StyleBoxFlat:
	return make_style(PANEL_ALT if alt else PANEL, accent, border_width, 10, 8)


static func style_button(button: Button, kind: String = "normal", font_size: int = 14) -> void:
	var base := PANEL_ALT
	var edge := BORDER_LIGHT
	var accent := TEXT
	if kind == "primary":
		base = Color(0.32, 0.24, 0.11, 0.96)
		edge = GOLD
		accent = GOLD
	elif kind == "danger":
		base = Color(0.30, 0.13, 0.15, 0.96)
		edge = RED
		accent = RED
	elif kind == "craft":
		base = Color(0.24, 0.16, 0.36, 0.96)
		edge = PURPLE
		accent = PURPLE
	elif kind == "ally":
		base = Color(0.12, 0.25, 0.32, 0.96)
		edge = CYAN
		accent = CYAN

	button.add_theme_stylebox_override("normal", make_style(base, edge, 1, 7, 7))
	button.add_theme_stylebox_override("hover", make_style(base.lightened(0.12), edge.lightened(0.15), 2, 7, 7))
	button.add_theme_stylebox_override("pressed", make_style(base.darkened(0.12), edge, 2, 7, 7))
	button.add_theme_stylebox_override("disabled", make_style(PANEL_DARK, BORDER, 1, 7, 7))
	button.add_theme_color_override("font_color", accent if kind != "normal" else TEXT)
	button.add_theme_color_override("font_hover_color", accent.lightened(0.15) if kind != "normal" else GOLD)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_disabled_color", MUTED.darkened(0.2))
	button.add_theme_font_size_override("font_size", font_size)


static func style_label(label: Label, size: int = 15, color: Color = TEXT) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)


static func style_progress(bar: ProgressBar, fill: Color) -> void:
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", make_style(Color(0.05, 0.07, 0.12), BORDER, 1, 3, 1))
	bar.add_theme_stylebox_override("fill", make_style(fill, fill, 0, 3, 1))


static func make_header(parent: Control, title: String, accent: Color = GOLD, font_size: int = 19) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", make_style(
		Color(0.11, 0.15, 0.24, 0.98), accent, 2, 10, 9
	))
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_label(label, font_size, accent)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(label)
	parent.add_child(panel)
	return panel


static func make_section(parent: Control, title: String, accent: Color = CYAN) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", panel_box(false, BORDER))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)
	var header := Label.new()
	header.text = "◆ " + title
	style_label(header, 14, accent)
	box.add_child(header)
	parent.add_child(panel)
	return box


static func make_hp_bar(parent: Control, ratio: float, is_player: bool) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = clampf(ratio, 0.0, 1.0) * 100.0
	bar.custom_minimum_size = Vector2(0, 6)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := GREEN if is_player else RED
	if ratio < 0.3:
		fill = GOLD if is_player else RED
	style_progress(bar, fill)
	parent.add_child(bar)
	return bar
