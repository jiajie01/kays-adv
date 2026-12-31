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

# V4-12: battle HUD palette — deep blue-gray translucent plates with hairline strokes.
const BATTLE_PANEL := Color(0.086, 0.114, 0.176, 0.88)
const BATTLE_PANEL_ALT := Color(0.112, 0.146, 0.216, 0.90)
const BATTLE_PANEL_DEEP := Color(0.058, 0.078, 0.122, 0.84)
const BATTLE_EDGE := Color(0.33, 0.42, 0.57, 0.80)
const BATTLE_EDGE_SOFT := Color(0.25, 0.32, 0.44, 0.70)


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


## ---------- V4-12: unified battle HUD styling (deep blue-gray translucent + hairline stroke) ----------

static func battle_box(
	bg: Color = BATTLE_PANEL,
	edge: Color = BATTLE_EDGE_SOFT,
	width: int = 1,
	radius: int = 6,
	margin: int = 5,
	margin_h: int = -1
) -> StyleBoxFlat:
	var sb := make_style(bg, edge, width, radius, margin)
	if margin_h >= 0:
		sb.content_margin_left = margin_h
		sb.content_margin_right = margin_h
	return sb


static func battle_panel_box(accent: Color = BATTLE_EDGE_SOFT, alt: bool = false, width: int = 1) -> StyleBoxFlat:
	return battle_box(BATTLE_PANEL_ALT if alt else BATTLE_PANEL, accent, width, 7, 5, 9)


static func battle_slot_box(accent: Color, emphasis: bool = false) -> StyleBoxFlat:
	return battle_box(BATTLE_PANEL_ALT if emphasis else BATTLE_PANEL_DEEP, accent, 2 if emphasis else 1, 5, 2, 7)


static func style_battle_button(button: Button, kind: String = "normal", font_size: int = 13) -> void:
	var base := BATTLE_PANEL_ALT
	var edge := BATTLE_EDGE
	var accent := TEXT
	if kind == "primary":
		base = Color(0.24, 0.20, 0.12, 0.90)
		edge = GOLD
		accent = GOLD
	elif kind == "danger":
		base = Color(0.24, 0.13, 0.15, 0.90)
		edge = RED
		accent = RED
	elif kind == "craft":
		base = Color(0.19, 0.15, 0.30, 0.90)
		edge = PURPLE
		accent = PURPLE
	elif kind == "ally":
		base = Color(0.11, 0.20, 0.27, 0.90)
		edge = CYAN
		accent = CYAN
	button.add_theme_stylebox_override("normal", battle_box(base, edge, 1, 6, 4, 8))
	button.add_theme_stylebox_override("hover", battle_box(base.lightened(0.10), edge.lightened(0.2), 1, 6, 4, 8))
	button.add_theme_stylebox_override("pressed", battle_box(base.darkened(0.12), edge, 1, 6, 4, 8))
	button.add_theme_stylebox_override("disabled", battle_box(BATTLE_PANEL_DEEP, BATTLE_EDGE_SOFT, 1, 6, 4, 8))
	button.add_theme_stylebox_override("focus", battle_box(base, accent, 1, 6, 4, 8))
	button.add_theme_color_override("font_color", accent if kind != "normal" else TEXT)
	button.add_theme_color_override("font_hover_color", accent.lightened(0.15) if kind != "normal" else GOLD)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_focus_color", accent if kind != "normal" else TEXT)
	button.add_theme_color_override("font_disabled_color", MUTED.darkened(0.25))
	button.add_theme_font_size_override("font_size", font_size)


const LOCK_BADGE_CP := Color(1.0, 0.62, 0.34)
const LOCK_BADGE_SUPPLY := Color(0.50, 0.86, 1.0)


static func lock_badge_style(lock_kind: StringName = &"cp") -> StyleBoxFlat:
	var accent := LOCK_BADGE_CP if lock_kind == &"cp" else (LOCK_BADGE_SUPPLY if lock_kind == &"supply" else RED)
	var sb := make_style(Color(0.09, 0.06, 0.08, 0.96), accent, 1, 3, 0)
	return sb


static func apply_lock_badge(button: Button, lock_kind: StringName = &"") -> void:
	if button == null:
		return
	var badge := button.get_node_or_null("LockBadge") as Label
	if lock_kind == &"":
		if badge != null:
			badge.visible = false
		return
	if badge == null:
		badge = Label.new()
		badge.name = "LockBadge"
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.z_index = 2
		badge.anchor_left = 1.0
		badge.anchor_right = 1.0
		badge.anchor_top = 0.0
		badge.anchor_bottom = 0.0
		badge.offset_left = -42.0
		badge.offset_right = -3.0
		badge.offset_top = 1.0
		badge.offset_bottom = 12.0
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		button.add_child(badge)
	badge.visible = true
	badge.text = "缺CP" if lock_kind == &"cp" else ("缺补给" if lock_kind == &"supply" else "不可用")
	badge.add_theme_stylebox_override("normal", lock_badge_style(lock_kind))
	badge.add_theme_font_size_override("font_size", 9)
	badge.add_theme_color_override("font_color", LOCK_BADGE_CP if lock_kind == &"cp" else (LOCK_BADGE_SUPPLY if lock_kind == &"supply" else TEXT))
	badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	badge.add_theme_constant_override("outline_size", 2)
	var base_tip := button.tooltip_text.trim_prefix("⛔ ")
	button.tooltip_text = ("⛔ " + base_tip + "\n提示：补足 CP 后即可施放（普攻可回复 CP）。") if lock_kind == &"cp" else ("⛔ " + base_tip + "\n提示：补足队伍补给后即可施放。")


static func make_battle_section(parent: Control, title: String, accent: Color = CYAN) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", battle_panel_box(accent.darkened(0.55), false, 1))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var header := Label.new()
	header.text = "◆ " + title
	style_label(header, 12, accent)
	box.add_child(header)
	parent.add_child(panel)
	return box

