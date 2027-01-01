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
const BATTLE_CRIMSON_EDGE := Color(0.62, 0.24, 0.30, 0.88)
const BATTLE_COMMAND_EDGE := Color(0.34, 0.78, 0.92, 0.90)

# Scene mood palettes: warm amber stronghold / cold cyan abyss / crimson-cyan tactics.
const TONE_NEUTRAL := &"neutral"
const TONE_TOWN := &"town"
const TONE_DUNGEON := &"dungeon"
const TONE_BATTLE := &"battle"

const TOWN_HEADER_BG := Color(0.20, 0.135, 0.068, 0.98)
const TOWN_SECTION_BG := Color(0.128, 0.092, 0.066, 0.96)
const TOWN_BUTTON_BG := Color(0.17, 0.122, 0.078, 0.96)
const TOWN_EDGE := Color(0.80, 0.58, 0.25, 0.95)

const DUNGEON_HEADER_BG := Color(0.042, 0.16, 0.24, 0.98)
const DUNGEON_SECTION_BG := Color(0.044, 0.122, 0.188, 0.96)
const DUNGEON_BUTTON_BG := Color(0.052, 0.145, 0.212, 0.96)
const DUNGEON_EDGE := Color(0.26, 0.70, 0.86, 0.95)

## V4-23: town hub top-bar resource pills + mingyue status bubble styling.
const TOWN_PILL_BG := Color(0.105, 0.078, 0.052, 0.95)
const TOWN_BUBBLE_BG := Color(0.135, 0.098, 0.07, 0.96)

## V4-29: town hub top navigation bar — one flush band spanning the screen width,
## dark-gold frame over a warm-wood gradient, split into left/center/right zones.
const TOWN_NAV_HEIGHT := 60.0
const TOWN_NAV_TOP := Color(0.255, 0.173, 0.089, 0.99)
const TOWN_NAV_BOTTOM := Color(0.114, 0.079, 0.047, 0.99)
const TOWN_NAV_FRAME := Color(0.86, 0.63, 0.27, 1.0)
const TOWN_NAV_ZONE_BG := Color(0.086, 0.063, 0.044, 0.95)
const TOWN_NAV_PLAQUE_BG := Color(0.10, 0.073, 0.048, 0.98)
const TOWN_PORTRAIT_BG := Color(0.063, 0.047, 0.034, 1.0)


## Capsule style for iconized resource pills in the town header.
static func town_pill_box(accent: Color) -> StyleBoxFlat:
	return make_style(TOWN_PILL_BG, accent.darkened(0.35), 1, 9, 2)


## V4-29: hairline dark-gold frame of the flush nav bar; the gradient child
## paints the fill so the bar keeps its vertical warm-wood falloff.
static func town_nav_frame_box() -> StyleBoxFlat:
	return make_style(TOWN_NAV_BOTTOM, TOWN_NAV_FRAME, 2, 0, 0)


## V4-29: vertical two-stop gradient (dark gold -> warm wood) stretched over the bar.
static func town_nav_gradient_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, TOWN_NAV_TOP)
	gradient.set_color(1, TOWN_NAV_BOTTOM)
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 2
	tex.height = 64
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(0.0, 1.0)
	return tex


## V4-29: city nameplate plate (left zone of the nav bar).
static func town_plaque_box() -> StyleBoxFlat:
	return make_style(TOWN_NAV_PLAQUE_BG, TOWN_EDGE.darkened(0.2), 1, 8, 5)


## V4-29: shared backplate behind the four resource capsules and the quick nav.
static func town_resource_bar_box() -> StyleBoxFlat:
	var sb := make_style(TOWN_NAV_ZONE_BG, TOWN_EDGE.darkened(0.45), 1, 9, 3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	return sb


## V4-30: floating overflow dropdown anchored under the top-right nav buttons.
static func town_dropdown_box() -> StyleBoxFlat:
	return make_style(Color(0.115, 0.082, 0.053, 0.99), TOWN_NAV_FRAME, 2, 8, 7)


## V4-29: portrait frame of the right zone; the caller clips its art to this plate.
static func town_portrait_box(edge: Color = TOWN_EDGE) -> StyleBoxFlat:
	return make_style(TOWN_PORTRAIT_BG, edge, 2, 5, 2)


## V4-29: build the flush full-width nav bar. Returns the Panel; the caller
## anchors it to the screen's top edge. Children: the gradient fill plus
## `TownNavRow` -> `TownNavSections`, which the caller fills with the three zones.
static func make_town_nav_bar(parent: Control) -> Panel:
	var bar := Panel.new()
	bar.name = "TownNavBar"
	bar.mouse_filter = Control.MOUSE_FILTER_PASS
	bar.clip_contents = true
	bar.custom_minimum_size = Vector2(0.0, TOWN_NAV_HEIGHT)
	bar.add_theme_stylebox_override("panel", town_nav_frame_box())

	var gradient := TextureRect.new()
	gradient.name = "NavGradient"
	gradient.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gradient.stretch_mode = TextureRect.STRETCH_SCALE
	gradient.texture = town_nav_gradient_texture()
	gradient.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gradient.set_anchors_preset(Control.PRESET_FULL_RECT)
	gradient.offset_left = 2.0
	gradient.offset_top = 2.0
	gradient.offset_right = -2.0
	gradient.offset_bottom = -2.0
	bar.add_child(gradient)

	var pad := MarginContainer.new()
	pad.name = "TownNavRow"
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_top", 7)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_bottom", 7)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.name = "TownNavSections"
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(row)
	bar.add_child(pad)

	parent.add_child(bar)
	return bar


## V4-29: paint the screen backdrop frame in the town's warm-wood edge colour.
static func apply_town_backdrop_frame(node: Node) -> void:
	_apply_backdrop_tone(node, TONE_TOWN)


## Speech-bubble style for the mingyue status panel.
static func town_bubble_box() -> StyleBoxFlat:
	return make_style(TOWN_BUBBLE_BG, TOWN_EDGE.darkened(0.25), 1, 12, 8)


static func scene_tone_for(node: Node) -> StringName:
	var cur := node
	var hops := 0
	while cur != null and hops < 16:
		var scr := cur.get_script() as Script
		if scr != null:
			match scr.resource_path.get_file().to_lower():
				"townhub.gd":
					return TONE_TOWN
				"dungeonmap.gd":
					return TONE_DUNGEON
				"battlescene.gd":
					return TONE_BATTLE
				"campview.gd":
					return &"camp"
		cur = cur.get_parent()
		hops += 1
	return TONE_NEUTRAL


static func scene_tone_palette(tone: StringName) -> Dictionary:
	if tone == TONE_TOWN:
		return {
			"tone": TONE_TOWN,
			"accent": GOLD,
			"header_bg": TOWN_HEADER_BG,
			"section_bg": TOWN_SECTION_BG,
			"section_edge": TOWN_EDGE.darkened(0.35),
			"button_bg": TOWN_BUTTON_BG,
			"button_edge": TOWN_EDGE,
			"backdrop_border": TOWN_EDGE.darkened(0.35),
		}
	if tone == TONE_DUNGEON:
		return {
			"tone": TONE_DUNGEON,
			"accent": CYAN,
			"header_bg": DUNGEON_HEADER_BG,
			"section_bg": DUNGEON_SECTION_BG,
			"section_edge": DUNGEON_EDGE.darkened(0.3),
			"button_bg": DUNGEON_BUTTON_BG,
			"button_edge": DUNGEON_EDGE,
			"backdrop_border": DUNGEON_EDGE.darkened(0.4),
		}
	return {"tone": TONE_NEUTRAL, "accent": BORDER_LIGHT}


static func _apply_backdrop_tone(node: Node, tone: StringName) -> void:
	if tone != TONE_TOWN and tone != TONE_DUNGEON:
		return
	var wanted := "townhub.gd" if tone == TONE_TOWN else "dungeonmap.gd"
	var cur := node
	var hops := 0
	while cur != null and hops < 16:
		var scr := cur.get_script() as Script
		if scr != null and scr.resource_path.get_file().to_lower() == wanted:
			if cur.get_child_count() > 0 and cur.get_child(0) is PanelContainer:
				var backdrop := cur.get_child(0) as PanelContainer
				var sb := backdrop.get_theme_stylebox("panel") as StyleBoxFlat
				if sb != null and sb.bg_color == BG:
					var dup := sb.duplicate() as StyleBoxFlat
					dup.border_color = scene_tone_palette(tone)["backdrop_border"]
					backdrop.add_theme_stylebox_override("panel", dup)
			return
		cur = cur.get_parent()
		hops += 1


static func apply_scene_button_tone(button: Button, kind: String = "normal") -> void:
	if button == null:
		return
	var tone := scene_tone_for(button)
	button.set_meta("scene_tone", tone)
	if tone != TONE_TOWN and tone != TONE_DUNGEON:
		return
	var pal := scene_tone_palette(tone)
	_apply_backdrop_tone(button, tone)
	for st in ["normal", "hover", "pressed"]:
		var sb := button.get_theme_stylebox(st) as StyleBoxFlat
		if sb == null:
			continue
		var dup := sb.duplicate() as StyleBoxFlat
		if kind == "normal":
			dup.bg_color = (pal["button_bg"] as Color).lightened(0.06 if st == "hover" else 0.0)
			dup.border_color = (pal["button_edge"] as Color) if st != "hover" else (pal["button_edge"] as Color).lightened(0.2)
		else:
			dup.bg_color = sb.bg_color.lerp(pal["button_bg"], 0.28 if st == "normal" else 0.16)
		button.add_theme_stylebox_override(st, dup)


static func style_battle_backdrop(backdrop: PanelContainer) -> void:
	if backdrop == null:
		return
	var sb := backdrop.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null and sb.bg_color == BG:
		var dup := sb.duplicate() as StyleBoxFlat
		dup.border_color = BATTLE_CRIMSON_EDGE
		backdrop.add_theme_stylebox_override("panel", dup)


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


## Shared colour triple for button kinds (base plate / edge / accent text).
static func button_palette(kind: String = "normal") -> Dictionary:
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
	return {"base": base, "edge": edge, "accent": accent}


static func style_button(button: Button, kind: String = "normal", font_size: int = 14) -> void:
	var pal := button_palette(kind)
	var base: Color = pal["base"]
	var edge: Color = pal["edge"]
	var accent: Color = pal["accent"]

	button.add_theme_stylebox_override("normal", make_style(base, edge, 1, 7, 7))
	button.add_theme_stylebox_override("hover", make_style(base.lightened(0.12), edge.lightened(0.15), 2, 7, 7))
	button.add_theme_stylebox_override("pressed", make_style(base.darkened(0.12), edge, 2, 7, 7))
	button.add_theme_stylebox_override("disabled", make_style(PANEL_DARK, BORDER, 1, 7, 7))
	button.add_theme_color_override("font_color", accent if kind != "normal" else TEXT)
	button.add_theme_color_override("font_hover_color", accent.lightened(0.15) if kind != "normal" else GOLD)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_disabled_color", MUTED.darkened(0.2))
	button.add_theme_font_size_override("font_size", font_size)
	if not button.has_meta("ui_scene_tone_hook"):
		button.set_meta("ui_scene_tone_hook", true)
		button.tree_entered.connect(func() -> void:
			apply_scene_button_tone(button, kind)
		)
	if button.is_inside_tree():
		apply_scene_button_tone(button, kind)


## V4-29: tight variant of style_button for the nav bar (smaller padding, squarer
## corners, optional hard minimum so the segments stay vertically centred).
static func style_compact_button(
	button: Button,
	kind: String = "normal",
	font_size: int = 11,
	min_size: Vector2 = Vector2(0, 26)
) -> void:
	var pal := button_palette(kind)
	var base: Color = pal["base"]
	var edge: Color = pal["edge"]
	var accent: Color = pal["accent"]
	button.add_theme_stylebox_override("normal", make_style(base, edge, 1, 6, 2))
	button.add_theme_stylebox_override("hover", make_style(base.lightened(0.14), edge.lightened(0.18), 2, 6, 2))
	button.add_theme_stylebox_override("pressed", make_style(base.darkened(0.14), edge, 2, 6, 2))
	button.add_theme_stylebox_override("disabled", make_style(PANEL_DARK, BORDER, 1, 6, 2))
	button.add_theme_color_override("font_color", accent if kind != "normal" else TEXT)
	button.add_theme_color_override("font_hover_color", GOLD)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_disabled_color", MUTED.darkened(0.2))
	button.add_theme_font_size_override("font_size", font_size)
	if min_size != Vector2.ZERO:
		button.custom_minimum_size = min_size
	if not button.has_meta("ui_scene_tone_hook"):
		button.set_meta("ui_scene_tone_hook", true)
		button.tree_entered.connect(func() -> void:
			apply_scene_button_tone(button, kind)
		)
	if button.is_inside_tree():
		apply_scene_button_tone(button, kind)


static func style_label(label: Label, size: int = 15, color: Color = TEXT) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)


static func style_progress(bar: ProgressBar, fill: Color) -> void:
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", make_style(Color(0.05, 0.07, 0.12), BORDER, 1, 3, 1))
	bar.add_theme_stylebox_override("fill", make_style(fill, fill, 0, 3, 1))


static func make_header(parent: Control, title: String, accent: Color = GOLD, font_size: int = 19) -> PanelContainer:
	var tone := scene_tone_for(parent)
	var bg := Color(0.11, 0.15, 0.24, 0.98)
	var edge := accent
	if tone == TONE_TOWN:
		bg = TOWN_HEADER_BG
		edge = GOLD
	elif tone == TONE_DUNGEON:
		bg = DUNGEON_HEADER_BG
		edge = CYAN
	var panel := PanelContainer.new()
	panel.set_meta("scene_tone", tone)
	panel.add_theme_stylebox_override("panel", make_style(bg, edge, 2, 10, 9))
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style_label(label, font_size, accent)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(label)
	parent.add_child(panel)
	_apply_backdrop_tone(panel, tone)
	return panel


static func make_section(parent: Control, title: String, accent: Color = CYAN) -> VBoxContainer:
	var tone := scene_tone_for(parent)
	var panel := PanelContainer.new()
	panel.set_meta("scene_tone", tone)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if tone == TONE_TOWN or tone == TONE_DUNGEON:
		var pal := scene_tone_palette(tone)
		panel.add_theme_stylebox_override("panel", make_style(pal["section_bg"], pal["section_edge"], 1, 10, 8))
	else:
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

