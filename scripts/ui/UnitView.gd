extends Button

## Grid cell view (O-01: themed tile with HP gauge & terrain tint).
## Clicking selects the cell as an action target; preview decorations visualize
## AoE rings, push/pull arrows and wall impact.

signal cell_hovered(cell: Vector2i)
signal cell_unhovered(cell: Vector2i)

var cell: Vector2i = Vector2i.ZERO
var _base_text: String = ""
var _active: bool = false
var _is_player: bool = false
var _hp_ratio: float = 1.0
var _terrain: int = GridBoard.TerrainType.NORMAL
var hp_bar: ProgressBar


func _ready() -> void:
	custom_minimum_size = Vector2(120, 62)
	mouse_entered.connect(_emit_hover)
	mouse_exited.connect(_emit_unhover)
	add_theme_font_size_override("font_size", 12)
	add_theme_color_override("font_color", UiTheme.TEXT)

	hp_bar = ProgressBar.new()
	hp_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hp_bar.offset_left = 5.0
	hp_bar.offset_right = -5.0
	hp_bar.offset_top = -8.0
	hp_bar.offset_bottom = -4.0
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hp_bar)
	UiTheme.style_progress(hp_bar, UiTheme.GREEN)


func setup(
	p_cell: Vector2i,
	text: String,
	is_active: bool,
	is_player: bool,
	hp_ratio: float = 1.0,
	terrain: int = GridBoard.TerrainType.NORMAL
) -> void:
	cell = p_cell
	_base_text = text
	_active = is_active
	_is_player = is_player
	_hp_ratio = clampf(hp_ratio, 0.0, 1.0)
	_terrain = terrain
	if hp_bar != null:
		hp_bar.value = _hp_ratio * 100.0
		var fill := UiTheme.GREEN if is_player else UiTheme.RED
		if _hp_ratio < 0.3:
			fill = UiTheme.GOLD
		UiTheme.style_progress(hp_bar, fill)
	clear_preview()


func clear_preview() -> void:
	_apply_visual("", false, 0, false)


func apply_preview(aoe: bool = false, arrow: String = "", wall_damage: int = 0, destination: bool = false) -> void:
	_apply_visual(arrow, aoe, wall_damage, destination)


func _apply_visual(arrow: String, aoe: bool, wall_damage: int, destination: bool) -> void:
	var prefix := "◎ " if aoe else ""
	var suffix := ""
	if arrow != "":
		suffix += " " + arrow
	if wall_damage > 0:
		suffix += " 撞墙-%d" % wall_damage
	self.text = prefix + _base_text + suffix

	if _active:
		modulate = UiTheme.GOLD
	elif _is_player:
		modulate = UiTheme.CYAN
	else:
		modulate = UiTheme.RED

	var sb := StyleBoxFlat.new()
	sb.set_content_margin_all(4)
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	if aoe:
		sb.bg_color = Color(0.45, 0.10, 0.12, 0.62)
		sb.border_color = UiTheme.RED
		sb.border_width_left = 2
		sb.border_width_top = 2
		sb.border_width_right = 2
		sb.border_width_bottom = 2
	elif destination:
		sb.bg_color = Color(0.14, 0.26, 0.40, 0.62)
		sb.border_color = UiTheme.CYAN
		sb.border_width_left = 2
		sb.border_width_top = 2
		sb.border_width_right = 2
		sb.border_width_bottom = 2
	else:
		sb.bg_color = _terrain_bg()
		sb.border_color = _terrain_border()
		sb.border_width_left = 2 if _active else 1
		sb.border_width_top = 2 if _active else 1
		sb.border_width_right = 2 if _active else 1
		sb.border_width_bottom = 2 if _active else 1
	add_theme_stylebox_override("normal", sb)


func _terrain_bg() -> Color:
	match _terrain:
		GridBoard.TerrainType.WALL:
			return Color(0.17, 0.18, 0.22, 0.95)
		GridBoard.TerrainType.COVER:
			return Color(0.11, 0.20, 0.28, 0.92)
		GridBoard.TerrainType.HAZARD_FIRE, GridBoard.TerrainType.HAZARD_SPIKE:
			return Color(0.27, 0.13, 0.14, 0.92)
		_:
			return Color(0.09, 0.13, 0.21, 0.92)


func _terrain_border() -> Color:
	match _terrain:
		GridBoard.TerrainType.WALL:
			return Color(0.42, 0.44, 0.50, 0.95)
		GridBoard.TerrainType.COVER:
			return Color(0.32, 0.62, 0.78, 0.95)
		GridBoard.TerrainType.HAZARD_FIRE, GridBoard.TerrainType.HAZARD_SPIKE:
			return Color(0.82, 0.36, 0.32, 0.95)
		_:
			return UiTheme.BORDER_LIGHT


func _emit_hover() -> void:
	cell_hovered.emit(cell)


func _emit_unhover() -> void:
	cell_unhovered.emit(cell)
