class_name PixelUnitSprite
extends Control

## V3-03 / V3-04: reusable 64px pixel-art unit sprite stage with a fixed foot
## anchor, contact shadow, nearest-neighbour sampling and explicit state machine.
## 64x64 frames (256x320 sheet) give normal-proportion sprites (~50px tall) room
## at integer pixel_scale = 1.0 without losing glasses / emblem details.
## Used by grid UnitView cells and by non-grid screens (camp/town/dungeon strips)
## so character anchor and shadow rules stay identical everywhere.

signal anim_state_changed(new_state: StringName)

const FRAME_W: int = 64
const FRAME_H: int = 64
const COLS: int = 4
const ROWS: int = 5

## Foot contact point inside every 64x64 frame (x centered so flip_h pivots on feet).
const FOOT_X: float = 32.0
const FEET_Y: float = 54.0
## Shadow stays on the ground plane relative to foot_anchor regardless of body bob / hurt pose.
const SHADOW_GROUND_OFFSET: Vector2 = Vector2(0.0, -2.0)

const SHADOW_TEX_PATH: String = "res://assets/battle/shadow.png"
const HERO_SHEET_PATH: String = "res://assets/battle/heroes/%s.png"
const HERO_2_APOLOGY_SHEET_PATH: String = "res://assets/battle/heroes/hero_2_apology.png"
const HERO_JOB_SHEET_PATH: String = "res://assets/battle/heroes/%s_%s.png"
const GOBLIN_SHEET_PATH: String = "res://assets/battle/enemies/goblin.png"
const BOSS_SHEET_PATH: String = "res://assets/battle/enemies/boss_warden.png"
const GOBLIN_SHIELD_SHEET_PATH: String = "res://assets/battle/enemies/goblin_shield.png"
const GOBLIN_SLINGER_SHEET_PATH: String = "res://assets/battle/enemies/goblin_slinger.png"
const GOBLIN_WARLOCK_SHEET_PATH: String = "res://assets/battle/enemies/goblin_warlock.png"
const GOBLIN_BRUTE_SHEET_PATH: String = "res://assets/battle/enemies/goblin_brute.png"
## V4-10 (O-08b): enemy archetype -> sheet. Every sheet shares the 256x320 4x5
## contract (64x64 frames, foot anchor 32,54), so swapping archetype art never
## changes anchors or animation timing.
const ENEMY_ARCH_SHEET_PATHS: Dictionary = {
	&"skirmisher": GOBLIN_SHEET_PATH,
	&"shield": GOBLIN_SHIELD_SHEET_PATH,
	&"ranged": GOBLIN_SLINGER_SHEET_PATH,
	&"caster": GOBLIN_WARLOCK_SHEET_PATH,
	&"bruiser": GOBLIN_BRUTE_SHEET_PATH,
}

const ROW_IDLE: int = 0
const ROW_RUN: int = 1
const ROW_ATTACK: int = 2
const ROW_DEFENSE: int = 3
const ROW_HURT_DEATH: int = 4

## Logical animation states -> row / frame duration (s) / finish mode.
const STATE_PROFILES: Dictionary = {
	&"idle": {"row": ROW_IDLE, "dur": 0.24, "mode": "loop", "frames": 4},
	&"run": {"row": ROW_RUN, "dur": 0.09, "mode": "loop", "frames": 4},
	&"attack": {"row": ROW_ATTACK, "dur": 0.10, "mode": "once_idle", "frames": 4},
	&"cast": {"row": ROW_ATTACK, "dur": 0.11, "mode": "once_idle", "frames": 4},
	&"defense": {"row": ROW_DEFENSE, "dur": 0.18, "mode": "loop", "frames": 4},
	&"hurt": {"row": ROW_HURT_DEATH, "dur": 0.09, "mode": "once_hurt", "frames": 2},
	&"hurt-death": {"row": ROW_HURT_DEATH, "dur": 0.13, "mode": "once_hold", "frames": 4},
	&"death": {"row": ROW_HURT_DEATH, "dur": 0.13, "mode": "once_hold", "frames": 4},
}

## Normalized states the controller accepts (table contract).
const VALID_STATES: Array[StringName] = [
	&"idle", &"run", &"attack", &"cast", &"defense", &"hurt-death", &"hurt", &"death",
]

var unit_id: StringName = &""
var job_id: StringName = &""
var archetype: StringName = &""
var anim_state: StringName = &"idle"
var row_index: int = ROW_IDLE
var frame_index: int = 0
## Local position of the foot contact point inside this Control.
var foot_anchor: Vector2 = Vector2(32.0, 54.0)
var pixel_scale: float = 1.0
var flip_h: bool = false
var apology_mode: bool = false

var _sprite: Sprite2D
var _shadow: Sprite2D
var _elapsed: float = 0.0
var _frame_pos: float = 0.0
var _has_unit: bool = false
var _hide_on_idle_return: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	clip_contents = true
	_ensure_nodes()
	_apply_transform()
	_apply_frame()


func _ensure_nodes() -> void:
	if _shadow == null or not is_instance_valid(_shadow):
		_shadow = Sprite2D.new()
		_shadow.name = "ContactShadow"
		_shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_shadow.z_index = 0
		_shadow.centered = true
		var stex: Texture2D = load(SHADOW_TEX_PATH)
		if stex != null:
			_shadow.texture = stex
		add_child(_shadow)
	if _sprite == null or not is_instance_valid(_sprite):
		_sprite = Sprite2D.new()
		_sprite.name = "Sprite"
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.z_index = 1
		_sprite.centered = true
		_sprite.hframes = COLS
		_sprite.vframes = ROWS
		add_child(_sprite)


## Static helper: resolve sheet texture path for a known unit id.
static func sheet_path_for(unit_id: StringName) -> String:
	var s := String(unit_id)
	if s.begins_with("hero_"):
		return HERO_SHEET_PATH % s
	if s.begins_with("boss_"):
		return BOSS_SHEET_PATH
	if s.begins_with("enemy_"):
		return GOBLIN_SHEET_PATH
	return ""


## V4-10 (O-08b): enemy archetype -> dedicated sheet; unknown archetypes keep
## the classic goblin sheet so legacy/untagged enemies still render.
static func enemy_sheet_path_for(archetype: StringName) -> String:
	if ENEMY_ARCH_SHEET_PATHS.has(archetype):
		return str(ENEMY_ARCH_SHEET_PATHS[archetype])
	return GOBLIN_SHEET_PATH


## Resolves job-specific sheet for protagonist Kai (hero_1) when present on disk,
## falling back to the default hero_1 sheet for warrior or missing art files.
## Enemy units additionally resolve their archetype sheet (V4-10 / O-08b).
static func sheet_path_for_unit(p_unit_id: StringName, p_job_id: StringName, p_archetype: StringName = &"") -> String:
	if String(p_unit_id).begins_with("enemy_") and p_archetype != &"":
		return enemy_sheet_path_for(p_archetype)
	if p_unit_id == &"hero_1" and p_job_id != &"" and JobTalentSystem.is_valid_job(p_job_id):
		var candidate := JobTalentSystem.get_job_sprite_path(p_job_id)
		if candidate != "" and ResourceLoader.exists(candidate):
			return candidate
		var fallback_candidate := HERO_JOB_SHEET_PATH % [String(p_unit_id), String(p_job_id)]
		if p_job_id != &"warrior" and ResourceLoader.exists(fallback_candidate):
			return fallback_candidate
	return sheet_path_for(p_unit_id)


## Configure which unit occupies this sprite stage. Clears sprite if unknown.
## `p_archetype` (enemy only) selects the per-archetype enemy sheet (O-08b).
static func apology_sheet_for_unit(unit_id: StringName) -> String:
	if unit_id == &"hero_2":
		return HERO_2_APOLOGY_SHEET_PATH
	return ""


func set_unit(p_unit_id: StringName, p_is_player: bool = true, p_job_id: StringName = &"", p_archetype: StringName = &"", p_apology: bool = false) -> void:
	_ensure_nodes()
	var eff_job := p_job_id if p_unit_id == &"hero_1" else &""
	var eff_arch := p_archetype if String(p_unit_id).begins_with("enemy_") else &""
	var eff_apology := p_unit_id == &"hero_2" and p_apology
	if _has_unit and unit_id == p_unit_id and job_id == eff_job and archetype == eff_arch and apology_mode == eff_apology and _sprite.texture != null:
		return
	unit_id = p_unit_id
	job_id = eff_job
	archetype = eff_arch
	apology_mode = eff_apology
	var path := sheet_path_for_unit(p_unit_id, eff_job, eff_arch)
	if eff_apology and ResourceLoader.exists(HERO_2_APOLOGY_SHEET_PATH):
		path = HERO_2_APOLOGY_SHEET_PATH
	var tex: Texture2D = null
	if path != "" and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_has_unit = tex != null and p_unit_id != &""
	if _sprite != null:
		_sprite.texture = tex
		_sprite.visible = _has_unit
	if _shadow != null:
		_shadow.visible = _has_unit
	_hide_on_idle_return = false
	_apply_transform()
	_apply_frame()


func has_unit_sprite() -> bool:
	return _has_unit


func get_sprite_node() -> Sprite2D:
	return _sprite


func get_shadow_node() -> Sprite2D:
	return _shadow


func set_flip(facing_left: bool) -> void:
	flip_h = facing_left
	if _sprite != null:
		_sprite.flip_h = flip_h


func is_facing_left() -> bool:
	return flip_h


## Set foot contact anchor in local control coordinates (clamped to bounds).
func set_foot_anchor(point: Vector2) -> void:
	foot_anchor = point
	_apply_transform()


func get_foot_anchor() -> Vector2:
	return foot_anchor


func get_foot_global_position() -> Vector2:
	return get_global_transform() * foot_anchor


func get_shadow_ground_offset() -> Vector2:
	return SHADOW_GROUND_OFFSET


func get_shadow_ground_point() -> Vector2:
	# V4-53: the ground offset scales with the body, so a 2x dungeon/camp stage
	# keeps the same visual contact as a 1x battle tile (2px -> 4px).
	return foot_anchor + SHADOW_GROUND_OFFSET * pixel_scale


func get_shadow_global_position() -> Vector2:
	if _shadow != null and is_instance_valid(_shadow):
		return _shadow.get_global_transform() * Vector2.ZERO
	return get_global_transform() * get_shadow_ground_point()


func sync_shadow_to_ground() -> void:
	_ensure_nodes()
	foot_anchor = _clamp_point(foot_anchor)
	_pin_shadow_ground()


func _pin_shadow_ground() -> void:
	if _shadow != null:
		_shadow.position = foot_anchor + SHADOW_GROUND_OFFSET * pixel_scale
		_shadow.rotation = 0.0
		_shadow.scale = Vector2(pixel_scale, pixel_scale)


func get_sprite_rect_local() -> Rect2:
	var scaled_w := float(FRAME_W) * pixel_scale
	var scaled_h := float(FRAME_H) * pixel_scale
	var center := Vector2(foot_anchor.x, foot_anchor.y - (FEET_Y - FRAME_H * 0.5) * pixel_scale)
	return Rect2(center - Vector2(scaled_w, scaled_h) * 0.5, Vector2(scaled_w, scaled_h))


## Transition to a logical animation state (`idle`, `run`, `attack`, `cast`,
## `defense`, `hurt`, `death`, or combined `hurt-death`).
func play_state(p_state: StringName, force_restart: bool = false, hide_after: bool = false) -> void:
	var normalized := normalize_state(p_state)
	if anim_state == normalized and not force_restart and _in_progress_for(normalized):
		_hide_on_idle_return = _hide_on_idle_return or hide_after
		return
	anim_state = normalized
	var prof: Dictionary = STATE_PROFILES.get(anim_state, STATE_PROFILES[&"idle"])
	row_index = int(prof["row"])
	_elapsed = 0.0
	_frame_pos = 0.0
	frame_index = 0
	_hide_on_idle_return = hide_after
	_apply_frame()
	anim_state_changed.emit(anim_state)


static func normalize_state(s: StringName) -> StringName:
	match s:
		&"hurt-death":
			return &"hurt-death"
		&"downed":
			return &"hurt-death"
		&"skill", &"battle_skill":
			return &"attack"
		&"arts":
			return &"cast"
		&"guard":
			return &"defense"
		_:
			return s if STATE_PROFILES.has(s) else &"idle"


func _in_progress_for(s: StringName) -> bool:
	var prof: Dictionary = STATE_PROFILES.get(s, {})
	return str(prof.get("mode", "loop")) == "loop" or _frame_pos < float(prof.get("frames", 4))


## Deterministic frame stepper (called by `_process`, also directly by tests).
func advance_frame(dt: float) -> void:
	if not _has_unit or dt <= 0.0:
		return
	var prof: Dictionary = STATE_PROFILES.get(anim_state, STATE_PROFILES[&"idle"])
	var dur := maxf(0.01, float(prof["dur"]))
	var max_frames := int(prof["frames"])
	var mode := str(prof["mode"])
	_elapsed += dt
	_frame_pos += dt / dur
	if _frame_pos >= float(max_frames):
		match mode:
			"loop":
				_frame_pos = fmod(_frame_pos, float(max_frames))
			"once_hold":
				if _hide_on_idle_return and _frame_pos >= float(max_frames) + 1.5:
					_clear_unit()
					return
				# Hold on the last frame index (clamped below) while letting _frame_pos
				# advance monotonically so the hide_after timeout above can fire.
				_frame_pos = maxf(_frame_pos, float(max_frames))
			"once_hurt":
				if _hide_on_idle_return:
					_clear_unit()
					return
				play_state(&"idle", true)
				return
			_: # once_idle (attack / cast)
				if _hide_on_idle_return:
					_clear_unit()
					return
				play_state(&"idle", true)
				return
	_elapsed = _frame_pos * dur
	frame_index = clampi(int(floor(_frame_pos)), 0, COLS - 1)
	_apply_frame()


func _process(delta: float) -> void:
	if is_visible_in_tree() and _has_unit:
		advance_frame(delta)


func _clear_unit() -> void:
	_has_unit = false
	_hide_on_idle_return = false
	unit_id = &""
	job_id = &""
	archetype = &""
	apology_mode = false
	if _sprite != null:
		_sprite.visible = false
	if _shadow != null:
		_shadow.visible = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_VISIBILITY_CHANGED:
		_apply_transform()


func _apply_transform() -> void:
	_ensure_nodes()
	foot_anchor = _clamp_point(foot_anchor)
	if _sprite != null:
		_sprite.scale = Vector2(pixel_scale, pixel_scale)
		_sprite.flip_h = flip_h
		# Sprite center is (32,32) in the 64x64 frame; foot is (32,54) -> 22px below center.
		_sprite.position = foot_anchor - Vector2(0.0, (FEET_Y - FRAME_H * 0.5) * pixel_scale)
	_pin_shadow_ground()


func _clamp_point(p: Vector2) -> Vector2:
	var w := maxf(size.x, custom_minimum_size.x)
	var h := maxf(size.y, custom_minimum_size.y)
	var half_w := (FRAME_W * 0.5) * pixel_scale
	var min_x := minf(half_w, w * 0.5)
	var max_x := maxf(min_x, w - half_w)
	var max_y := h - 1.0
	var min_y := minf(FEET_Y * pixel_scale, max_y)
	return Vector2(clampf(p.x, min_x, max_x), clampf(p.y, min_y, max_y))


func _apply_frame() -> void:
	if _sprite != null and _has_unit:
		_sprite.frame_coords = Vector2i(frame_index, row_index)
	_pin_shadow_ground()
