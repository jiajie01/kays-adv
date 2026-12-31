extends Button

## Grid cell view (O-01 themed tile + HP gauge + V3-03 64px pixel unit sprite).
## Clicking selects the cell as an action target; preview decorations visualize
## AoE rings, push/pull arrows and wall impact. Sprite tint uses self_modulate so
## the child PixelUnitSprite never inherits button tinting.

signal cell_hovered(cell: Vector2i)
signal cell_unhovered(cell: Vector2i)

const SPRITE_LEFT_MARGIN: float = 68.0
const CELL_FOOT_ANCHOR: Vector2 = Vector2(32.0, 54.0)

var cell: Vector2i = Vector2i.ZERO
var _base_text: String = ""
var _active: bool = false
var _is_player: bool = false
var _hp_ratio: float = 1.0
var _terrain: int = GridBoard.TerrainType.NORMAL
var hp_bar: ProgressBar
var pixel_stage: PixelUnitSprite
var _bound_unit_id: StringName = &""
var _bound_archetype: StringName = &""
var _bound_apology: bool = false
var _run_return_tween: Tween
# V4-12: preview state exposed for hover-range tests (presentation only).
var _preview_range_hi: bool = false
var _preview_arrow_glyph: String = ""
var _preview_is_destination: bool = false


func _ready() -> void:
	custom_minimum_size = Vector2(120, 64)
	mouse_entered.connect(_emit_hover)
	mouse_exited.connect(_emit_unhover)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_font_size_override("font_size", 12)
	add_theme_color_override("font_color", UiTheme.TEXT)

	pixel_stage = get_node_or_null("PixelStage") as PixelUnitSprite
	if pixel_stage == null:
		pixel_stage = PixelUnitSprite.new()
		pixel_stage.name = "PixelStage"
		pixel_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(pixel_stage)
	pixel_stage.position = Vector2(2.0, 0.0)
	pixel_stage.size = Vector2(64.0, 64.0)
	pixel_stage.custom_minimum_size = Vector2(64.0, 64.0)
	pixel_stage.set_foot_anchor(CELL_FOOT_ANCHOR)

	hp_bar = ProgressBar.new()
	hp_bar.name = "HpBar"
	hp_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hp_bar.offset_left = SPRITE_LEFT_MARGIN
	hp_bar.offset_right = -6.0
	hp_bar.offset_top = -7.0
	hp_bar.offset_bottom = -3.0
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hp_bar)
	UiTheme.style_progress(hp_bar, UiTheme.GREEN)


func setup(
	p_cell: Vector2i,
	text: String,
	is_active: bool,
	is_player: bool,
	hp_ratio: float = 1.0,
	terrain: int = GridBoard.TerrainType.NORMAL,
	unit_id: StringName = &"",
	facing: Vector2i = Vector2i.ZERO,
	job_id: StringName = &"",
	archetype: StringName = &"",
	apology: bool = false
) -> void:
	cell = p_cell
	_base_text = text
	_active = is_active
	_is_player = is_player
	_hp_ratio = clampf(hp_ratio, 0.0, 1.0)
	_terrain = terrain
	if hp_bar != null:
		hp_bar.value = _hp_ratio * 100.0
		hp_bar.visible = unit_id != &""
		var fill := UiTheme.GREEN if is_player else UiTheme.RED
		if _hp_ratio < 0.3:
			fill = UiTheme.GOLD
		UiTheme.style_progress(hp_bar, fill)
	sync_unit_sprite(unit_id, facing, is_player, job_id, archetype, apology)
	clear_preview()


## Updates unit identity / facing without interrupting an in-flight animation.
func sync_unit_sprite(unit_id: StringName, facing: Vector2i, is_player: bool, p_job_id: StringName = &"", p_archetype: StringName = &"", p_apology: bool = false) -> void:
	if pixel_stage == null:
		return
	if unit_id == &"":
		# Keep playing an in-flight death animation on a just-cleared tile; once
		# PixelUnitSprite auto-hides it, subsequent refreshes reset cleanly.
		if pixel_stage.has_unit_sprite() and pixel_stage.anim_state == &"hurt-death":
			_bound_unit_id = &""
			return
		_bound_unit_id = &""
		_bound_archetype = &""
		_bound_apology = false
		pixel_stage.set_unit(&"", is_player, &"")
		return
	var eff_job := p_job_id if unit_id == &"hero_1" else &""
	var eff_arch := p_archetype if String(unit_id).begins_with("enemy_") else &""
	var eff_apology := unit_id == &"hero_2" and p_apology
	var changed := unit_id != _bound_unit_id or pixel_stage.job_id != eff_job or pixel_stage.archetype != eff_arch or pixel_stage.apology_mode != eff_apology or _bound_apology != eff_apology
	pixel_stage.set_unit(unit_id, is_player, p_job_id, p_archetype, eff_apology)
	pixel_stage.set_flip(facing.x < 0 if facing != Vector2i.ZERO else not is_player)
	pixel_stage.set_foot_anchor(CELL_FOOT_ANCHOR)
	pixel_stage.sync_shadow_to_ground()
	if changed and pixel_stage.anim_state != &"idle":
		pixel_stage.play_state(&"idle", true)
	_bound_unit_id = unit_id
	_bound_archetype = eff_arch
	_bound_apology = eff_apology


func foot_anchor_offset() -> Vector2:
	if pixel_stage == null:
		return CELL_FOOT_ANCHOR
	return pixel_stage.position + pixel_stage.get_foot_anchor()


func anchor_shadow_report() -> Dictionary:
	if pixel_stage == null:
		return {"has_sprite": false}
	var foot_local := foot_anchor_offset()
	var foot_global := pixel_stage.get_foot_global_position()
	var shadow_global := pixel_stage.get_shadow_global_position()
	var spr := pixel_stage.get_sprite_node()
	var center_to_foot := Vector2((PixelUnitSprite.FOOT_X - PixelUnitSprite.FRAME_W * 0.5) * pixel_stage.pixel_scale, (PixelUnitSprite.FEET_Y - PixelUnitSprite.FRAME_H * 0.5) * pixel_stage.pixel_scale)
	var spr_foot_local := (spr.position + center_to_foot) if spr != null else Vector2.ZERO
	return {
		"has_sprite": pixel_stage.has_unit_sprite(),
		"foot_local": foot_local,
		"foot_global": foot_global,
		"shadow_global": shadow_global,
		"foot_minus_expected_y": foot_local.y - (pixel_stage.position.y + CELL_FOOT_ANCHOR.y),
		"shadow_minus_foot_y": shadow_global.y - foot_global.y,
		"sprite_foot_minus_anchor_x": (spr_foot_local.x - pixel_stage.get_foot_anchor().x) if spr != null else 0.0,
		"sprite_foot_minus_anchor_y": (spr_foot_local.y - pixel_stage.get_foot_anchor().y) if spr != null else 0.0,
		"anim_state": pixel_stage.anim_state,
		"flip_h": pixel_stage.flip_h,
		"apology_mode": pixel_stage.apology_mode,
	}


func reset_unit_visual() -> void:
	if _run_return_tween != null and _run_return_tween.is_valid():
		_run_return_tween.kill()
	_run_return_tween = null
	_bound_unit_id = &""
	_bound_archetype = &""
	_bound_apology = false
	if pixel_stage != null:
		pixel_stage.set_unit(&"")


func play_unit_state(state: StringName, force_restart: bool = true, hide_after: bool = false) -> void:
	if pixel_stage == null or not pixel_stage.has_unit_sprite():
		return
	pixel_stage.play_state(state, force_restart, hide_after)
	pixel_stage.sync_shadow_to_ground()
	if _run_return_tween != null and _run_return_tween.is_valid():
		_run_return_tween.kill()
		_run_return_tween = null
	# Guard stance persists until the unit's next turn; run bursts settle back.
	if state == &"run" and is_inside_tree():
		_run_return_tween = create_tween()
		_run_return_tween.tween_interval(0.48)
		_run_return_tween.tween_callback(func() -> void:
			if pixel_stage != null and pixel_stage.has_unit_sprite() and pixel_stage.anim_state == &"run":
				pixel_stage.play_state(&"idle", true)
		)


func clear_preview() -> void:
	_apply_visual("", false, 0, false, false)


func apply_preview(aoe: bool = false, arrow: String = "", wall_damage: int = 0, destination: bool = false) -> void:
	_apply_visual(arrow, aoe, wall_damage, destination, false)


## V4-12: subtle skill-range highlight (no text prefix) with optional push/pull arrow.
func apply_range_preview(on: bool = true, arrow: String = "", wall_damage: int = 0, destination: bool = false) -> void:
	_apply_visual(arrow, false, wall_damage, destination, on)


func _apply_visual(arrow: String, aoe: bool, wall_damage: int, destination: bool, range_hi: bool = false) -> void:
	_preview_range_hi = range_hi
	_preview_arrow_glyph = arrow
	_preview_is_destination = destination
	var prefix := "◎ " if aoe else ""
	var suffix := ""
	if arrow != "":
		suffix += " " + arrow
	if wall_damage > 0:
		suffix += " 撞墙-%d" % wall_damage
	self.text = prefix + _base_text + suffix

	modulate = Color.WHITE
	var accent := UiTheme.BORDER_LIGHT
	if _active:
		self_modulate = Color(1.0, 0.96, 0.84)
		add_theme_color_override("font_color", UiTheme.GOLD)
		accent = UiTheme.GOLD
	elif _is_player:
		self_modulate = Color.WHITE
		add_theme_color_override("font_color", Color(0.78, 0.95, 1.0))
		accent = UiTheme.CYAN
	else:
		self_modulate = Color.WHITE
		add_theme_color_override("font_color", Color(1.0, 0.80, 0.78))
		accent = UiTheme.RED

	var sb := StyleBoxFlat.new()
	sb.set_content_margin_all(4)
	sb.content_margin_left = SPRITE_LEFT_MARGIN
	sb.content_margin_top = 2
	sb.content_margin_bottom = 8
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	if aoe:
		sb.bg_color = Color(0.45, 0.10, 0.12, 0.62)
		sb.border_color = UiTheme.RED
	elif destination:
		sb.bg_color = Color(0.14, 0.26, 0.40, 0.62)
		sb.border_color = UiTheme.CYAN
	elif range_hi:
		sb.bg_color = _terrain_bg().lightened(0.08)
		sb.border_color = UiTheme.CYAN.darkened(0.15)
	else:
		sb.bg_color = _terrain_bg()
		sb.border_color = accent if _active else _terrain_border().darkened(0.2)
	var bw := 3 if _active else (2 if (aoe or destination or range_hi) else 1)
	sb.border_width_left = bw
	sb.border_width_top = bw
	sb.border_width_right = bw
	sb.border_width_bottom = bw
	add_theme_stylebox_override("normal", sb)
	var hover_sb: StyleBoxFlat = sb.duplicate() as StyleBoxFlat
	hover_sb.border_color = accent
	hover_sb.bg_color = hover_sb.bg_color.lightened(0.06)
	add_theme_stylebox_override("hover", hover_sb)
	add_theme_stylebox_override("pressed", hover_sb)
	add_theme_stylebox_override("focus", hover_sb)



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
